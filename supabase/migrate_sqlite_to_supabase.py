r"""One-time migration script: copy local Exam portal SQLite data into Supabase PostgreSQL.

Usage:
    python migrate_sqlite_to_supabase.py --pg-url "postgresql://postgres.<ref>:<PASSWORD>@aws-0-<region>.pooler.supabase.com:5432/postgres"

    # Or using the workspace's existing build venv (which already has psycopg installed):
    "..\Exam portal\.venv-build\Scripts\python.exe" migrate_sqlite_to_supabase.py --pg-url "YOUR_URI"

    # Verify reading local SQLite without connecting to Postgres:
    python migrate_sqlite_to_supabase.py --dry-run

Prerequisites:
    Run 01_schema_and_rls.sql and 02_rpc_functions.sql in Supabase SQL Editor first.
"""

import argparse
import os
import sqlite3
import sys
from typing import Any, List, Optional, Set, Tuple

try:
    import psycopg  # type: ignore[import-not-found]
except ImportError:
    psycopg = None  # Checked at runtime when connecting to PostgreSQL

DEFAULT_SQLITE_PATH = os.path.abspath(
    os.path.join(
        os.path.dirname(__file__),
        "..",
        "..",
        "Exam portal",
        "backend",
        "exam_portal.db",
    )
)


def _sqlite_columns(conn: sqlite3.Connection, table: str) -> Set[str]:
    return {r[1] for r in conn.execute(f"PRAGMA table_info({table})").fetchall()}


def _build_rows(
    src: sqlite3.Connection,
    table: str,
    dst_cols: List[str],
    defaults: Optional[dict[str, Any]] = None,
) -> List[Tuple[Any, ...]]:
    src_cols = _sqlite_columns(src, table)
    if not src_cols:
        return []
    select_cols = [c for c in dst_cols if c in src_cols]
    if not select_cols:
        return []

    rows = src.execute(f"SELECT {', '.join(select_cols)} FROM {table}").fetchall()
    defaults = defaults or {}
    out: List[Tuple[Any, ...]] = []
    for r in rows:
        out.append(tuple(r[c] if c in src_cols else defaults.get(c) for c in dst_cols))
    return out


def _ensure_ssl_dsn(pg_url: str) -> str:
    clean = pg_url.strip()
    if "sslmode=" in clean.lower():
        return clean
    sep = "&" if "?" in clean else "?"
    return f"{clean}{sep}sslmode=require"


def migrate(
    sqlite_path: str,
    pg_url: str,
    default_board: str = "",
    dry_run: bool = False,
) -> None:
    if not os.path.isfile(sqlite_path):
        raise FileNotFoundError(f"SQLite file not found: {sqlite_path}")

    src: Optional[sqlite3.Connection] = None
    dst: Any = None

    try:
        src = sqlite3.connect(sqlite_path)
        src.row_factory = sqlite3.Row

        students_cols = [
            "id", "student_id", "name", "email", "phone", "dob",
            "class_name", "board", "is_active", "exam_enabled",
            "supabase_user_id", "created_at",
        ]
        students_data = _build_rows(
            src,
            "students",
            students_cols,
            defaults={"email": "", "phone": "", "class_name": "", "board": "", "is_active": 1, "exam_enabled": 0, "supabase_user_id": None},
        )

        questions_cols = [
            "id", "question_text", "option_a", "option_b", "option_c", "option_d",
            "correct_option", "class_name", "board", "chapter", "sub_topic",
            "display_order", "is_active", "created_at",
        ]
        questions_data = _build_rows(
            src,
            "questions",
            questions_cols,
            defaults={"board": default_board, "chapter": "", "sub_topic": "", "display_order": 0, "is_active": 1},
        )

        exam_configs_cols = [
            "id", "class_name", "board", "exam_name",
            "chapters_json", "sub_topics_json", "question_count", "updated_at",
        ]
        exam_configs_data = _build_rows(
            src,
            "exam_configs",
            exam_configs_cols,
            defaults={"board": default_board, "exam_name": "Assessment Exam", "chapters_json": "[]", "sub_topics_json": "[]", "question_count": 10},
        )

        exam_attempts_cols = [
            "id", "student_id", "exam_config_id", "exam_name", "attempt_number",
            "start_time", "deadline", "end_time", "status", "submission_reason",
            "score", "total_questions", "violation_count", "guidelines_accepted_at",
        ]
        exam_attempts_data = _build_rows(
            src,
            "exam_attempts",
            exam_attempts_cols,
            defaults={"exam_config_id": None, "exam_name": "Assessment Exam", "attempt_number": 1, "total_questions": 10, "violation_count": 0},
        )

        answers_cols = [
            "id", "attempt_id", "question_id", "question_order",
            "question_text_snapshot", "option_a_snapshot", "option_b_snapshot",
            "option_c_snapshot", "option_d_snapshot", "correct_option_snapshot",
            "selected_option", "is_correct", "updated_at",
        ]
        answers_data = _build_rows(src, "answers", answers_cols)

        violations_cols = ["id", "attempt_id", "student_id", "event_type", "violated_at"]
        violations_data = _build_rows(src, "tab_violations", violations_cols)

        print(
            "SQLite source summary -> "
            f"students: {len(students_data)}, "
            f"questions: {len(questions_data)}, "
            f"exam_configs: {len(exam_configs_data)}, "
            f"exam_attempts: {len(exam_attempts_data)}, "
            f"answers: {len(answers_data)}, "
            f"tab_violations: {len(violations_data)}"
        )

        if dry_run:
            print("Dry run finished successfully (no changes written to Supabase).")
            return

        if psycopg is None:
            raise RuntimeError(
                "psycopg is not installed in this Python interpreter. "
                'Install with: pip install "psycopg[binary]" '
                'or run with "..\\Exam portal\\.venv-build\\Scripts\\python.exe".'
            )

        dst = psycopg.connect(_ensure_ssl_dsn(pg_url), connect_timeout=10)

        with dst.cursor() as cur:
            table_batches = [
                ("students", students_cols, students_data),
                ("questions", questions_cols, questions_data),
                ("exam_configs", exam_configs_cols, exam_configs_data),
                ("exam_attempts", exam_attempts_cols, exam_attempts_data),
                ("answers", answers_cols, answers_data),
                ("tab_violations", violations_cols, violations_data),
            ]

            for table, cols, data in table_batches:
                if not data:
                    continue
                placeholders = ", ".join("%s" for _ in cols)
                sql = (
                    f"INSERT INTO public.{table} ({', '.join(cols)}) "
                    f"VALUES ({placeholders}) ON CONFLICT DO NOTHING"
                )
                for i in range(0, len(data), 500):
                    cur.executemany(sql, data[i : i + 500])

            # Preserve active assignments from legacy exam_enabled=1 students where a matching config exists
            cur.execute(
                """
                INSERT INTO public.student_exams (student_id, exam_config_id, assigned_at)
                SELECT s.student_id, ec.id, s.created_at
                FROM public.students s
                JOIN public.exam_configs ec
                  ON lower(trim(ec.class_name)) = lower(trim(s.class_name))
                 AND (trim(ec.board) = '' OR lower(trim(ec.board)) = lower(trim(s.board)))
                WHERE s.exam_enabled = 1 AND s.is_active = 1
                ON CONFLICT (student_id, exam_config_id) DO NOTHING
                """
            )

            for table in (
                "students",
                "questions",
                "exam_configs",
                "student_exams",
                "exam_attempts",
                "answers",
                "tab_violations",
            ):
                cur.execute(f"SELECT COALESCE(MAX(id), 0) FROM public.{table}")
                row = cur.fetchone()
                max_id = int(row[0]) if row is not None else 0
                if max_id > 0:
                    cur.execute(
                        f"SELECT setval(pg_get_serial_sequence('public.{table}', 'id'), %s, true)",
                        (max_id,),
                    )

        dst.commit()
        print("Migration complete!")
    except Exception:
        if dst is not None:
            dst.rollback()
        raise
    finally:
        if src is not None:
            src.close()
        if dst is not None:
            dst.close()


def main() -> None:
    parser = argparse.ArgumentParser(description="Migrate exam_portal.db to Supabase PostgreSQL")
    parser.add_argument("--sqlite", default=DEFAULT_SQLITE_PATH, help="Path to exam_portal.db")
    parser.add_argument(
        "--pg-url",
        default=os.environ.get("SUPABASE_DB_URL", ""),
        help="Supabase PostgreSQL connection URI (or set SUPABASE_DB_URL)",
    )
    parser.add_argument(
        "--default-question-board",
        default="",
        help="Optional default Board label (e.g., ICSE or CBSE) for legacy questions lacking a Board column",
    )
    parser.add_argument(
        "--dry-run",
        action="store_true",
        help="Read and validate local SQLite data without connecting to Supabase",
    )
    args = parser.parse_args()
    if not args.dry_run and not args.pg_url:
        print("Error: Provide --pg-url or set SUPABASE_DB_URL (or pass --dry-run).")
        sys.exit(1)
    migrate(
        args.sqlite,
        args.pg_url,
        default_board=args.default_question_board,
        dry_run=args.dry_run,
    )


if __name__ == "__main__":
    main()
