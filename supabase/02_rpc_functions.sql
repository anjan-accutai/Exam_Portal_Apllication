-- Accutai Exam Portal: PostgreSQL Helper & RPC Functions
-- Updated for Board-specific Exam Configuration, Board column in Question Bank,
-- and Multi-Exam Assignment per Student.
-- Run this script SECOND in Supabase Dashboard -> SQL Editor (after 01_schema_and_rls.sql).

-- Drop old function signatures cleanly if upgrading from an earlier version
DROP FUNCTION IF EXISTS public.accept_guidelines_and_start(TEXT, BOOLEAN);
DROP FUNCTION IF EXISTS public.admin_create_student(TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, BOOLEAN);
DROP FUNCTION IF EXISTS public.admin_toggle_student_exam(TEXT, TEXT, BOOLEAN);
DROP FUNCTION IF EXISTS public.admin_bulk_toggle_exams(TEXT, TEXT[], BOOLEAN);
DROP FUNCTION IF EXISTS public.admin_upsert_exam_config(TEXT, TEXT, TEXT, TEXT[], TEXT[], INTEGER);
DROP FUNCTION IF EXISTS public.admin_update_question(TEXT, INTEGER, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, BOOLEAN);

-- ===========================================================================
-- 1. PRIVATE HELPER FUNCTIONS (Not exposed via PostgREST)
-- ===========================================================================

CREATE OR REPLACE FUNCTION private_portal._utc_iso(p_ts TIMESTAMPTZ DEFAULT clock_timestamp())
RETURNS TEXT
LANGUAGE sql
IMMUTABLE
AS $$
    SELECT to_char(p_ts AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.US"+00:00"');
$$;

CREATE OR REPLACE FUNCTION private_portal._setting(p_key TEXT, p_default TEXT DEFAULT '')
RETURNS TEXT
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = private_portal
AS $$
    SELECT COALESCE((SELECT value FROM private_portal.portal_settings WHERE key = p_key), p_default);
$$;

CREATE OR REPLACE FUNCTION private_portal._cleanup_expired_sessions()
RETURNS VOID
LANGUAGE sql
SECURITY DEFINER
SET search_path = private_portal
AS $$
    DELETE FROM private_portal.portal_sessions WHERE expires_at < now();
$$;

CREATE OR REPLACE FUNCTION private_portal._require_student(p_token TEXT)
RETURNS public.students
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, private_portal
AS $$
DECLARE
    v_sess private_portal.portal_sessions;
    v_student public.students;
BEGIN
    IF COALESCE(trim(p_token), '') = '' THEN
        RAISE EXCEPTION 'AUTH_REQUIRED: Please sign in first.' USING ERRCODE = 'P0001';
    END IF;

    SELECT * INTO v_sess
    FROM private_portal.portal_sessions
    WHERE token = trim(p_token) AND role = 'student' AND expires_at > now();

    IF NOT FOUND OR v_sess.student_id IS NULL THEN
        RAISE EXCEPTION 'AUTH_EXPIRED: Session expired. Please sign in again.' USING ERRCODE = 'P0001';
    END IF;

    SELECT * INTO v_student
    FROM public.students
    WHERE student_id = v_sess.student_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'AUTH_FORBIDDEN: Student profile not found.' USING ERRCODE = 'P0001';
    END IF;

    IF COALESCE(v_student.is_active, 0) = 0 THEN
        RAISE EXCEPTION 'AUTH_FORBIDDEN: Your student account is marked as having left the institute. Contact the administrator.' USING ERRCODE = 'P0001';
    END IF;

    RETURN v_student;
END;
$$;

CREATE OR REPLACE FUNCTION private_portal._require_admin(p_token TEXT)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = private_portal
AS $$
DECLARE
    v_exists BOOLEAN;
BEGIN
    IF COALESCE(trim(p_token), '') = '' THEN
        RAISE EXCEPTION 'ADMIN_AUTH_REQUIRED: Admin sign in required.' USING ERRCODE = 'P0001';
    END IF;

    SELECT EXISTS (
        SELECT 1
        FROM private_portal.portal_sessions
        WHERE token = trim(p_token) AND role = 'admin' AND expires_at > now()
    ) INTO v_exists;

    IF NOT v_exists THEN
        RAISE EXCEPTION 'ADMIN_AUTH_EXPIRED: Admin session expired. Please sign in again.' USING ERRCODE = 'P0001';
    END IF;
END;
$$;

CREATE OR REPLACE FUNCTION private_portal._sync_student_exam_flag(p_student_id TEXT)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
    UPDATE public.students s
    SET exam_enabled = CASE
        WHEN s.is_active = 1 AND EXISTS (
            SELECT 1 FROM public.student_exams se WHERE se.student_id = s.student_id
        ) THEN 1 ELSE 0
    END
    WHERE s.student_id = p_student_id;
END;
$$;

CREATE OR REPLACE FUNCTION private_portal._finalize_attempt(p_attempt_id INTEGER, p_reason TEXT)
RETURNS public.exam_attempts
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, private_portal
AS $$
DECLARE
    v_attempt public.exam_attempts;
    v_now TIMESTAMPTZ := clock_timestamp();
    v_deadline TIMESTAMPTZ;
    v_reason TEXT := p_reason;
    v_end_dt TIMESTAMPTZ;
    v_score INTEGER := 0;
BEGIN
    SELECT * INTO v_attempt
    FROM public.exam_attempts
    WHERE id = p_attempt_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Attempt not found.' USING ERRCODE = 'P0001';
    END IF;

    IF v_attempt.status = 'submitted' THEN
        RETURN v_attempt;
    END IF;

    v_deadline := v_attempt.deadline::timestamptz;
    IF v_reason = 'manual' AND v_now >= v_deadline THEN
        v_reason := 'time_up';
    END IF;

    IF v_reason = 'time_up' THEN
        v_end_dt := LEAST(v_now, v_deadline);
    ELSE
        v_end_dt := v_now;
    END IF;

    SELECT COALESCE(SUM(
        CASE
            WHEN selected_option IS NOT NULL AND selected_option = correct_option_snapshot
            THEN 1 ELSE 0
        END
    ), 0)::INTEGER INTO v_score
    FROM public.answers
    WHERE attempt_id = p_attempt_id;

    UPDATE public.exam_attempts
    SET status = 'submitted',
        submission_reason = v_reason,
        end_time = private_portal._utc_iso(v_end_dt),
        score = v_score
    WHERE id = p_attempt_id AND status = 'in_progress';

    UPDATE public.exam_attempts
    SET result_json = private_portal._build_result_summary_from_answers(p_attempt_id, TRUE)
    WHERE id = p_attempt_id AND status = 'submitted';

    DELETE FROM public.answers WHERE attempt_id = p_attempt_id;

    -- Remove only this completed exam assignment so remaining assigned exams stay pending
    IF v_attempt.exam_config_id IS NOT NULL THEN
        DELETE FROM public.student_exams
        WHERE student_id = v_attempt.student_id
          AND exam_config_id = v_attempt.exam_config_id;
    ELSE
        DELETE FROM public.student_exams
        WHERE student_id = v_attempt.student_id;
    END IF;

    PERFORM private_portal._sync_student_exam_flag(v_attempt.student_id);

    SELECT * INTO v_attempt FROM public.exam_attempts WHERE id = p_attempt_id;
    RETURN v_attempt;
END;
$$;

CREATE OR REPLACE FUNCTION private_portal._sync_attempt_expiry(p_attempt_id INTEGER)
RETURNS public.exam_attempts
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, private_portal
AS $$
DECLARE
    v_attempt public.exam_attempts;
BEGIN
    SELECT * INTO v_attempt FROM public.exam_attempts WHERE id = p_attempt_id;
    IF NOT FOUND OR v_attempt.status = 'submitted' THEN
        RETURN v_attempt;
    END IF;
    IF clock_timestamp() >= v_attempt.deadline::timestamptz THEN
        RETURN private_portal._finalize_attempt(p_attempt_id, 'time_up');
    END IF;
    RETURN v_attempt;
END;
$$;

CREATE OR REPLACE FUNCTION private_portal._sync_all_in_progress()
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, private_portal
AS $$
DECLARE
    v_id INTEGER;
BEGIN
    FOR v_id IN
        SELECT id FROM public.exam_attempts WHERE status = 'in_progress'
    LOOP
        PERFORM private_portal._sync_attempt_expiry(v_id);
    END LOOP;
END;
$$;

CREATE OR REPLACE FUNCTION private_portal._reason_label(p_reason TEXT)
RETURNS TEXT
LANGUAGE sql
IMMUTABLE
AS $$
    SELECT CASE p_reason
        WHEN 'manual' THEN 'Manual submission'
        WHEN 'time_up' THEN 'Time up'
        WHEN 'tab_violations' THEN 'Tab violations'
        ELSE COALESCE(p_reason, '-')
    END;
$$;

CREATE OR REPLACE FUNCTION private_portal._option_display(
    p_letter TEXT, p_a TEXT, p_b TEXT, p_c TEXT, p_d TEXT
)
RETURNS TEXT
LANGUAGE sql
IMMUTABLE
AS $$
    SELECT CASE p_letter
        WHEN 'A' THEN 'A. ' || COALESCE(p_a, '')
        WHEN 'B' THEN 'B. ' || COALESCE(p_b, '')
        WHEN 'C' THEN 'C. ' || COALESCE(p_c, '')
        WHEN 'D' THEN 'D. ' || COALESCE(p_d, '')
        ELSE 'Skipped'
    END;
$$;

CREATE OR REPLACE FUNCTION private_portal._build_guidelines(p_question_count INTEGER)
RETURNS JSONB
LANGUAGE sql
IMMUTABLE
AS $$
    SELECT jsonb_build_array(
        format('This exam has %s multiple-choice questions. Choose one answer for each question.', p_question_count),
        'You have 20 minutes. The timer is at the top of the screen. It keeps running if you close or reopen the app.',
        'Your answers are saved as you choose them. You can change an answer until you submit.',
        'Stay inside the exam screen. Do not switch apps, minimize the window, or switch to another window.',
        'If you leave the exam screen, you will get a warning. You can receive two warnings. The third time you leave, your exam will be submitted automatically.',
        'When the 20 minutes end, your exam will be submitted automatically.',
        'Press Submit exam when you finish. You cannot change your answers after you submit.',
        'Work on your own. Do not take help from other people, books, phones, or the internet.',
        'You can take each assigned exam only once.',
        'After you submit, you can download your result PDF.'
    );
$$;

CREATE OR REPLACE FUNCTION private_portal._build_result_summary_from_answers(
    p_attempt_id INTEGER,
    p_include_paper BOOLEAN DEFAULT FALSE
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, private_portal
AS $$
DECLARE
    v_attempt public.exam_attempts;
    v_student public.students;
    v_total_q INTEGER;
    v_score INTEGER;
    v_pct NUMERIC;
    v_pct_display TEXT;
    v_time_sec INTEGER;
    v_correct INTEGER := 0;
    v_wrong INTEGER := 0;
    v_skipped INTEGER := 0;
    v_questions JSONB := '[]'::jsonb;
    v_exam_title TEXT := private_portal._setting('exam_title', 'General Assessment Exam');
BEGIN
    SELECT * INTO v_attempt FROM public.exam_attempts WHERE id = p_attempt_id;
    IF NOT FOUND OR v_attempt.status <> 'submitted' THEN
        RETURN NULL;
    END IF;

    SELECT * INTO v_student FROM public.students WHERE student_id = v_attempt.student_id;
    IF NOT FOUND THEN
        RETURN NULL;
    END IF;

    SELECT COUNT(*) INTO v_total_q FROM public.answers WHERE attempt_id = v_attempt.id;
    v_total_q := GREATEST(1, COALESCE(NULLIF(v_attempt.total_questions, 0), v_total_q, 10));
    v_score := COALESCE(v_attempt.score, 0);
    v_pct := ROUND((v_score::numeric / v_total_q::numeric) * 100.0, 1);
    IF v_pct = trunc(v_pct) THEN
        v_pct_display := trunc(v_pct)::text || '%';
    ELSE
        v_pct_display := v_pct::text || '%';
    END IF;

    v_time_sec := GREATEST(
        0,
        FLOOR(EXTRACT(EPOCH FROM (
            COALESCE(NULLIF(v_attempt.end_time, ''), v_attempt.start_time)::timestamptz
            - v_attempt.start_time::timestamptz
        )))::INTEGER
    );

    SELECT
        COALESCE(SUM(CASE WHEN selected_option IS NOT NULL AND selected_option = correct_option_snapshot THEN 1 ELSE 0 END), 0),
        COALESCE(SUM(CASE WHEN selected_option IS NOT NULL AND selected_option <> correct_option_snapshot THEN 1 ELSE 0 END), 0),
        COALESCE(SUM(CASE WHEN selected_option IS NULL THEN 1 ELSE 0 END), 0),
        COALESCE(
            jsonb_agg(
                (
                    jsonb_build_object(
                        'question_order', a.question_order,
                        'question_text', a.question_text_snapshot,
                        'selected_option', a.selected_option,
                        'selected_answer_display', private_portal._option_display(
                            a.selected_option, a.option_a_snapshot, a.option_b_snapshot, a.option_c_snapshot, a.option_d_snapshot
                        ),
                        'outcome', CASE
                            WHEN a.selected_option IS NULL THEN 'Skipped'
                            WHEN a.selected_option = a.correct_option_snapshot THEN 'Correct'
                            ELSE 'Wrong'
                        END
                    )
                    || CASE
                        WHEN p_include_paper THEN jsonb_build_object(
                            'option_a', a.option_a_snapshot,
                            'option_b', a.option_b_snapshot,
                            'option_c', a.option_c_snapshot,
                            'option_d', a.option_d_snapshot,
                            'correct_option', a.correct_option_snapshot,
                            'correct_answer_display', private_portal._option_display(
                                a.correct_option_snapshot, a.option_a_snapshot, a.option_b_snapshot, a.option_c_snapshot, a.option_d_snapshot
                            )
                        )
                        ELSE '{}'::jsonb
                    END
                )
                ORDER BY a.question_order ASC, a.id ASC
            ),
            '[]'::jsonb
        )
    INTO v_correct, v_wrong, v_skipped, v_questions
    FROM public.answers a
    WHERE a.attempt_id = v_attempt.id;

    RETURN jsonb_build_object(
        'student_id', v_student.student_id,
        'student_name', v_student.name,
        'email', v_student.email,
        'phone', v_student.phone,
        'class_name', v_student.class_name,
        'board', v_student.board,
        'attempt_id', v_attempt.id,
        'attempt_number', COALESCE(v_attempt.attempt_number, 1),
        'exam_name', COALESCE(NULLIF(v_attempt.exam_name, ''), v_exam_title),
        'status', v_attempt.status,
        'score', v_score,
        'total_questions', v_total_q,
        'percentage', v_pct,
        'percentage_display', v_pct_display,
        'start_time', v_attempt.start_time,
        'end_time', v_attempt.end_time,
        'time_taken_seconds', v_time_sec,
        'submission_reason', COALESCE(v_attempt.submission_reason, 'manual'),
        'submission_reason_label', private_portal._reason_label(COALESCE(v_attempt.submission_reason, 'manual')),
        'violation_count', COALESCE(v_attempt.violation_count, 0),
        'correct_count', v_correct,
        'wrong_count', v_wrong,
        'skipped_count', v_skipped,
        'questions', v_questions
    );
END;
$$;

CREATE OR REPLACE FUNCTION private_portal._backfill_submitted_results_json()
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, private_portal
AS $$
DECLARE
    v_aid INTEGER;
BEGIN
    FOR v_aid IN
        SELECT id FROM public.exam_attempts
        WHERE status = 'submitted' AND result_json IS NULL
    LOOP
        UPDATE public.exam_attempts
        SET result_json = private_portal._build_result_summary_from_answers(v_aid, TRUE)
        WHERE id = v_aid;
        DELETE FROM public.answers WHERE attempt_id = v_aid;
    END LOOP;
END;
$$;

CREATE OR REPLACE FUNCTION private_portal._build_result_summary(
    p_attempt_id INTEGER,
    p_include_paper BOOLEAN DEFAULT FALSE
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, private_portal
AS $$
DECLARE
    v_attempt public.exam_attempts;
    v_student public.students;
    v_res JSONB;
    v_questions JSONB;
BEGIN
    v_attempt := private_portal._sync_attempt_expiry(p_attempt_id);
    IF v_attempt.id IS NULL OR v_attempt.status <> 'submitted' THEN
        RETURN NULL;
    END IF;

    SELECT * INTO v_student FROM public.students WHERE student_id = v_attempt.student_id;
    IF NOT FOUND THEN
        RETURN NULL;
    END IF;

    IF v_attempt.result_json IS NOT NULL THEN
        v_res := v_attempt.result_json || jsonb_build_object(
            'student_name', v_student.name,
            'email', v_student.email,
            'phone', v_student.phone,
            'class_name', v_student.class_name,
            'board', v_student.board
        );
        IF NOT p_include_paper THEN
            SELECT COALESCE(
                jsonb_agg(
                    jsonb_build_object(
                        'question_order', q->'question_order',
                        'question_text', q->'question_text',
                        'selected_option', q->'selected_option',
                        'selected_answer_display', q->'selected_answer_display',
                        'outcome', q->'outcome'
                    )
                    ORDER BY COALESCE((q->>'question_order')::INTEGER, 0) ASC
                ),
                '[]'::jsonb
            )
            INTO v_questions
            FROM jsonb_array_elements(COALESCE(v_res->'questions', '[]'::jsonb)) AS q;
            v_res := jsonb_set(v_res, '{questions}', v_questions);
        END IF;
        RETURN v_res;
    END IF;

    RETURN private_portal._build_result_summary_from_answers(p_attempt_id, p_include_paper);
END;
$$;

CREATE OR REPLACE FUNCTION private_portal._get_submitted_attempts(p_student_id TEXT)
RETURNS JSONB
LANGUAGE sql
SECURITY DEFINER
SET search_path = public, private_portal
AS $$
    SELECT COALESCE(
        jsonb_agg(
            jsonb_build_object(
                'attempt_id', a.id,
                'attempt_number', COALESCE(a.attempt_number, 1),
                'exam_name', COALESCE(NULLIF(a.exam_name, ''), private_portal._setting('exam_title', 'General Assessment Exam')),
                'score', COALESCE(a.score, 0),
                'total_questions', GREATEST(1, COALESCE(a.total_questions, 10)),
                'percentage_display', CASE
                    WHEN ROUND((COALESCE(a.score, 0)::numeric / GREATEST(1, COALESCE(a.total_questions, 10))::numeric) * 100.0, 1)
                       = trunc(ROUND((COALESCE(a.score, 0)::numeric / GREATEST(1, COALESCE(a.total_questions, 10))::numeric) * 100.0, 1))
                    THEN trunc(ROUND((COALESCE(a.score, 0)::numeric / GREATEST(1, COALESCE(a.total_questions, 10))::numeric) * 100.0, 1))::text || '%'
                    ELSE ROUND((COALESCE(a.score, 0)::numeric / GREATEST(1, COALESCE(a.total_questions, 10))::numeric) * 100.0, 1)::text || '%'
                END,
                'start_time', a.start_time,
                'end_time', a.end_time,
                'time_taken_seconds', GREATEST(0, FLOOR(EXTRACT(EPOCH FROM (
                    COALESCE(NULLIF(a.end_time, ''), a.start_time)::timestamptz - a.start_time::timestamptz
                )))::INTEGER),
                'submission_reason_label', private_portal._reason_label(COALESCE(a.submission_reason, 'manual')),
                'violation_count', COALESCE(a.violation_count, 0)
            )
            ORDER BY a.id DESC
        ),
        '[]'::jsonb
    )
    FROM public.exam_attempts a
    WHERE a.student_id = upper(trim(p_student_id)) AND a.status = 'submitted';
$$;

CREATE OR REPLACE FUNCTION private_portal._matching_pool_count(
    p_class_name TEXT,
    p_board TEXT,
    p_chapters TEXT[],
    p_sub_topics TEXT[]
)
RETURNS INTEGER
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
    SELECT COUNT(*)::INTEGER
    FROM public.questions
    WHERE is_active = 1
      AND lower(trim(class_name)) = lower(trim(COALESCE(p_class_name, '')))
      AND lower(trim(board)) = lower(trim(COALESCE(p_board, '')))
      AND (coalesce(array_length(p_chapters, 1), 0) = 0 OR lower(trim(chapter)) = ANY(p_chapters))
      AND (coalesce(array_length(p_sub_topics, 1), 0) = 0 OR lower(trim(sub_topic)) = ANY(p_sub_topics));
$$;

CREATE OR REPLACE FUNCTION private_portal._build_student_session_state(p_student public.students)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, private_portal
AS $$
DECLARE
    v_exam_title TEXT := private_portal._setting('exam_title', 'General Assessment Exam');
    v_duration_sec INTEGER := private_portal._setting('exam_duration_seconds', '1200')::INTEGER;
    v_max_violations INTEGER := private_portal._setting('max_violations', '3')::INTEGER;
    v_past_results JSONB := private_portal._get_submitted_attempts(p_student.student_id);
    v_assigned_exams JSONB := '[]'::jsonb;
    v_active public.exam_attempts;
    v_questions JSONB;
    v_answered_count INTEGER := 0;
    v_total_q INTEGER := 0;
    v_remaining INTEGER := 0;
    v_student_json JSONB;
BEGIN
    v_student_json := jsonb_build_object(
        'student_id', p_student.student_id,
        'name', p_student.name,
        'email', p_student.email,
        'phone', p_student.phone,
        'class_name', p_student.class_name,
        'board', p_student.board,
        'is_active', (COALESCE(p_student.is_active, 0) = 1)
    );

    SELECT COALESCE(jsonb_agg(
        jsonb_build_object(
            'exam_config_id', ec.id,
            'exam_name', COALESCE(NULLIF(trim(ec.exam_name), ''), v_exam_title),
            'class_name', ec.class_name,
            'board', ec.board,
            'question_count', GREATEST(1, COALESCE(ec.question_count, 10)),
            'duration_minutes', v_duration_sec / 60,
            'assigned_at', se.assigned_at,
            'guidelines', private_portal._build_guidelines(GREATEST(1, COALESCE(ec.question_count, 10)))
        )
        ORDER BY se.id ASC
    ), '[]'::jsonb)
    INTO v_assigned_exams
    FROM public.student_exams se
    JOIN public.exam_configs ec ON ec.id = se.exam_config_id
    WHERE se.student_id = p_student.student_id
      AND lower(trim(ec.board)) = lower(trim(p_student.board));

    -- Check for active attempt and sync expiry
    SELECT * INTO v_active
    FROM public.exam_attempts
    WHERE student_id = p_student.student_id AND status = 'in_progress'
    ORDER BY id DESC
    LIMIT 1;

    IF FOUND THEN
        v_active := private_portal._sync_attempt_expiry(v_active.id);
        IF v_active.status = 'in_progress' THEN
            SELECT
                COALESCE(jsonb_agg(
                    jsonb_build_object(
                        'question_id', a.question_id,
                        'question_order', a.question_order,
                        'question_text', a.question_text_snapshot,
                        'option_a', a.option_a_snapshot,
                        'option_b', a.option_b_snapshot,
                        'option_c', a.option_c_snapshot,
                        'option_d', a.option_d_snapshot,
                        'selected_option', a.selected_option
                    )
                    ORDER BY a.question_order ASC, a.id ASC
                ), '[]'::jsonb),
                COALESCE(SUM(CASE WHEN a.selected_option IS NOT NULL THEN 1 ELSE 0 END), 0),
                COUNT(*)
            INTO v_questions, v_answered_count, v_total_q
            FROM public.answers a
            WHERE a.attempt_id = v_active.id;

            v_remaining := GREATEST(0, CEIL(EXTRACT(EPOCH FROM (v_active.deadline::timestamptz - clock_timestamp())))::INTEGER);

            RETURN jsonb_build_object(
                'authenticated', TRUE,
                'state', 'in_progress',
                'exam_title', v_exam_title,
                'exam_name', COALESCE(NULLIF(v_active.exam_name, ''), v_exam_title),
                'duration_minutes', v_duration_sec / 60,
                'max_violations', v_max_violations,
                'student', v_student_json,
                'assigned_exams', v_assigned_exams,
                'past_results', private_portal._get_submitted_attempts(p_student.student_id),
                'attempt', jsonb_build_object(
                    'attempt_id', v_active.id,
                    'exam_config_id', v_active.exam_config_id,
                    'attempt_number', COALESCE(v_active.attempt_number, 1),
                    'exam_name', COALESCE(NULLIF(v_active.exam_name, ''), v_exam_title),
                    'remaining_seconds', v_remaining,
                    'violation_count', COALESCE(v_active.violation_count, 0),
                    'max_violations', v_max_violations,
                    'answered_count', v_answered_count,
                    'total_questions', v_total_q
                ),
                'questions', v_questions
            );
        END IF;
    END IF;

    -- Re-read assigned_exams & past_results in case _sync_attempt_expiry just finalized an expired exam
    SELECT COALESCE(jsonb_agg(
        jsonb_build_object(
            'exam_config_id', ec.id,
            'exam_name', COALESCE(NULLIF(trim(ec.exam_name), ''), v_exam_title),
            'class_name', ec.class_name,
            'board', ec.board,
            'question_count', GREATEST(1, COALESCE(ec.question_count, 10)),
            'duration_minutes', v_duration_sec / 60,
            'assigned_at', se.assigned_at,
            'guidelines', private_portal._build_guidelines(GREATEST(1, COALESCE(ec.question_count, 10)))
        )
        ORDER BY se.id ASC
    ), '[]'::jsonb)
    INTO v_assigned_exams
    FROM public.student_exams se
    JOIN public.exam_configs ec ON ec.id = se.exam_config_id
    WHERE se.student_id = p_student.student_id
      AND lower(trim(ec.board)) = lower(trim(p_student.board));

    v_past_results := private_portal._get_submitted_attempts(p_student.student_id);

    RETURN jsonb_build_object(
        'authenticated', TRUE,
        'state', CASE WHEN jsonb_array_length(v_assigned_exams) > 0 THEN 'pending' ELSE 'no_exam' END,
        'exam_title', v_exam_title,
        'duration_minutes', v_duration_sec / 60,
        'max_violations', v_max_violations,
        'student', v_student_json,
        'assigned_exams', v_assigned_exams,
        'past_results', v_past_results
    );
END;
$$;

-- ===========================================================================
-- 2. PUBLIC PORTAL CONFIG & AUTH RPCs
-- ===========================================================================

CREATE OR REPLACE FUNCTION public.get_portal_config()
RETURNS JSONB
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = private_portal
AS $$
    SELECT jsonb_build_object(
        'exam_title', private_portal._setting('exam_title', 'General Assessment Exam'),
        'question_count', private_portal._setting('default_question_count', '10')::INTEGER,
        'duration_minutes', private_portal._setting('exam_duration_seconds', '1200')::INTEGER / 60,
        'max_violations', private_portal._setting('max_violations', '3')::INTEGER
    );
$$;

CREATE OR REPLACE FUNCTION public.student_login(p_student_id TEXT, p_dob TEXT)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, private_portal, extensions
AS $$
DECLARE
    v_clean_id TEXT := upper(trim(COALESCE(p_student_id, '')));
    v_clean_dob TEXT := trim(COALESCE(p_dob, ''));
    v_compact_digits TEXT;
    v_iso_from_compact TEXT := '';
    v_student public.students;
    v_token TEXT;
BEGIN
    PERFORM private_portal._cleanup_expired_sessions();

    IF v_clean_id = '' OR v_clean_dob = '' THEN
        RAISE EXCEPTION 'Student ID and Password are required.' USING ERRCODE = 'P0001';
    END IF;

    IF v_clean_dob ~ '^\d{8}$' THEN
        v_compact_digits := v_clean_dob;
        v_iso_from_compact := substr(v_compact_digits, 5, 4) || '-' || substr(v_compact_digits, 3, 2) || '-' || substr(v_compact_digits, 1, 2);
    END IF;

    SELECT * INTO v_student
    FROM public.students
    WHERE student_id = v_clean_id
      AND (dob = v_clean_dob OR (v_iso_from_compact <> '' AND dob = v_iso_from_compact));

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Invalid Student ID or Password.' USING ERRCODE = 'P0001';
    END IF;

    IF COALESCE(v_student.is_active, 0) = 0 THEN
        RAISE EXCEPTION 'Your student account is marked as having left the institute. Contact the administrator.' USING ERRCODE = 'P0001';
    END IF;

    v_token := encode(gen_random_bytes(32), 'hex');
    INSERT INTO private_portal.portal_sessions (token, role, student_id, expires_at)
    VALUES (v_token, 'student', v_student.student_id, now() + interval '24 hours');

    RETURN jsonb_build_object(
        'ok', TRUE,
        'token', v_token,
        'session', private_portal._build_student_session_state(v_student)
    );
END;
$$;

CREATE OR REPLACE FUNCTION public.admin_login(p_passcode TEXT)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = private_portal, extensions
AS $$
DECLARE
    v_hash TEXT := private_portal._setting('admin_passcode_hash', '');
    v_token TEXT;
BEGIN
    PERFORM private_portal._cleanup_expired_sessions();

    IF COALESCE(trim(p_passcode), '') = '' OR v_hash = '' THEN
        RAISE EXCEPTION 'Invalid admin passcode.' USING ERRCODE = 'P0001';
    END IF;

    IF crypt(p_passcode, v_hash) <> v_hash THEN
        RAISE EXCEPTION 'Invalid admin passcode.' USING ERRCODE = 'P0001';
    END IF;

    v_token := encode(gen_random_bytes(32), 'hex');
    INSERT INTO private_portal.portal_sessions (token, role, student_id, expires_at)
    VALUES (v_token, 'admin', NULL, now() + interval '24 hours');

    RETURN jsonb_build_object('ok', TRUE, 'token', v_token);
END;
$$;

CREATE OR REPLACE FUNCTION public.portal_logout(p_token TEXT)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = private_portal
AS $$
BEGIN
    DELETE FROM private_portal.portal_sessions WHERE token = trim(COALESCE(p_token, ''));
    RETURN jsonb_build_object('ok', TRUE);
END;
$$;

-- ===========================================================================
-- 3. STUDENT EXAM RPCs
-- ===========================================================================

CREATE OR REPLACE FUNCTION public.get_student_session(p_token TEXT)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, private_portal
AS $$
DECLARE
    v_student public.students;
BEGIN
    v_student := private_portal._require_student(p_token);
    RETURN private_portal._build_student_session_state(v_student);
END;
$$;

CREATE OR REPLACE FUNCTION public.accept_guidelines_and_start(
    p_token TEXT,
    p_accepted BOOLEAN,
    p_exam_config_id INTEGER DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, private_portal
AS $$
DECLARE
    v_student public.students;
    v_active public.exam_attempts;
    v_ec public.exam_configs;
    v_needed INTEGER;
    v_exam_name TEXT;
    v_chapters TEXT[];
    v_sub_topics TEXT[];
    v_pool_ids INTEGER[];
    v_now TIMESTAMPTZ := clock_timestamp();
    v_duration_sec INTEGER := private_portal._setting('exam_duration_seconds', '1200')::INTEGER;
    v_deadline TIMESTAMPTZ := v_now + make_interval(secs => v_duration_sec);
    v_attempt_num INTEGER;
    v_attempt_id INTEGER;
BEGIN
    v_student := private_portal._require_student(p_token);

    -- Lock student row to serialize concurrent start requests
    SELECT * INTO v_student
    FROM public.students
    WHERE student_id = v_student.student_id
    FOR UPDATE;

    SELECT * INTO v_active
    FROM public.exam_attempts
    WHERE student_id = v_student.student_id AND status = 'in_progress'
    ORDER BY id DESC
    LIMIT 1;

    IF FOUND THEN
        v_active := private_portal._sync_attempt_expiry(v_active.id);
        IF v_active.status = 'in_progress' THEN
            RETURN private_portal._build_student_session_state(v_student);
        END IF;
    END IF;

    IF NOT COALESCE(p_accepted, FALSE) THEN
        RAISE EXCEPTION 'Please tick ''I have read and understood the guidelines'' before starting.' USING ERRCODE = 'P0001';
    END IF;

    IF p_exam_config_id IS NOT NULL THEN
        SELECT ec.* INTO v_ec
        FROM public.student_exams se
        JOIN public.exam_configs ec ON ec.id = se.exam_config_id
        WHERE se.student_id = v_student.student_id AND ec.id = p_exam_config_id
        LIMIT 1;
    ELSE
        SELECT ec.* INTO v_ec
        FROM public.student_exams se
        JOIN public.exam_configs ec ON ec.id = se.exam_config_id
        WHERE se.student_id = v_student.student_id
        ORDER BY se.id ASC
        LIMIT 1;
    END IF;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'This exam is not assigned to you.' USING ERRCODE = 'P0001';
    END IF;

    IF lower(trim(COALESCE(v_ec.board, ''))) <> lower(trim(COALESCE(v_student.board, ''))) THEN
        RAISE EXCEPTION 'Board mismatch: % students cannot take % board exams or questions.',
            COALESCE(NULLIF(trim(v_student.board), ''), 'Unknown'),
            COALESCE(NULLIF(trim(v_ec.board), ''), 'Unknown')
            USING ERRCODE = 'P0001';
    END IF;

    v_needed := GREATEST(1, COALESCE(v_ec.question_count, 10));
    v_exam_name := COALESCE(NULLIF(trim(v_ec.exam_name), ''), private_portal._setting('exam_title', 'General Assessment Exam'));

    SELECT COALESCE(array_agg(lower(trim(x))), ARRAY[]::TEXT[])
    INTO v_chapters
    FROM jsonb_array_elements_text(COALESCE(NULLIF(v_ec.chapters_json, '')::jsonb, '[]'::jsonb)) AS x
    WHERE trim(x) <> '';

    SELECT COALESCE(array_agg(lower(trim(x))), ARRAY[]::TEXT[])
    INTO v_sub_topics
    FROM jsonb_array_elements_text(COALESCE(NULLIF(v_ec.sub_topics_json, '')::jsonb, '[]'::jsonb)) AS x
    WHERE trim(x) <> '';

    SELECT COALESCE(array_agg(id), ARRAY[]::INTEGER[])
    INTO v_pool_ids
    FROM (
        SELECT id
        FROM public.questions
        WHERE is_active = 1
          AND lower(trim(class_name)) = lower(trim(v_ec.class_name))
          AND lower(trim(board)) = lower(trim(v_student.board))
          AND (coalesce(array_length(v_chapters, 1), 0) = 0 OR lower(trim(chapter)) = ANY(v_chapters))
          AND (coalesce(array_length(v_sub_topics, 1), 0) = 0 OR lower(trim(sub_topic)) = ANY(v_sub_topics))
        ORDER BY random()
    ) sub;

    IF COALESCE(array_length(v_pool_ids, 1), 0) < v_needed THEN
        RAISE EXCEPTION 'Not enough active questions for % (% board) matching the configured chapters/sub-topics (found %, need %).',
            v_ec.class_name, CASE WHEN trim(v_ec.board) = '' THEN 'General' ELSE v_ec.board END,
            COALESCE(array_length(v_pool_ids, 1), 0), v_needed
            USING ERRCODE = 'P0001';
    END IF;

    SELECT COALESCE(MAX(attempt_number), 0) + 1
    INTO v_attempt_num
    FROM public.exam_attempts
    WHERE student_id = v_student.student_id;

    INSERT INTO public.exam_attempts (
        student_id, exam_config_id, exam_name, attempt_number, start_time, deadline,
        status, total_questions, violation_count, guidelines_accepted_at
    )
    VALUES (
        v_student.student_id, v_ec.id, v_exam_name, v_attempt_num,
        private_portal._utc_iso(v_now), private_portal._utc_iso(v_deadline),
        'in_progress', v_needed, 0, private_portal._utc_iso(v_now)
    )
    RETURNING id INTO v_attempt_id;

    INSERT INTO public.answers (
        attempt_id, question_id, question_order,
        question_text_snapshot, option_a_snapshot, option_b_snapshot,
        option_c_snapshot, option_d_snapshot, correct_option_snapshot,
        selected_option, is_correct, updated_at
    )
    SELECT
        v_attempt_id, q.id, s.ord,
        q.question_text, q.option_a, q.option_b, q.option_c, q.option_d, q.correct_option,
        NULL, 0, NULL
    FROM unnest(v_pool_ids[1:v_needed]) WITH ORDINALITY AS s(qid, ord)
    JOIN public.questions q ON q.id = s.qid;

    RETURN private_portal._build_student_session_state(v_student);
END;
$$;

CREATE OR REPLACE FUNCTION public.save_exam_answer(
    p_token TEXT, p_question_id INTEGER, p_selected_option TEXT
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, private_portal
AS $$
DECLARE
    v_student public.students;
    v_attempt public.exam_attempts;
    v_option TEXT := upper(trim(COALESCE(p_selected_option, '')));
    v_ans public.answers;
    v_answered INTEGER;
    v_total INTEGER;
    v_remaining INTEGER;
BEGIN
    v_student := private_portal._require_student(p_token);

    IF v_option NOT IN ('A', 'B', 'C', 'D') THEN
        RAISE EXCEPTION 'Invalid option. Must be A, B, C, or D.' USING ERRCODE = 'P0001';
    END IF;

    SELECT * INTO v_attempt
    FROM public.exam_attempts
    WHERE student_id = v_student.student_id
    ORDER BY id DESC
    LIMIT 1;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'No active exam attempt.' USING ERRCODE = 'P0001';
    END IF;

    v_attempt := private_portal._sync_attempt_expiry(v_attempt.id);
    IF v_attempt.status = 'submitted' THEN
        RETURN jsonb_build_object(
            'ok', FALSE,
            'submitted', TRUE,
            'detail', 'Exam time expired or exam already submitted.',
            'result', private_portal._build_result_summary(v_attempt.id, FALSE),
            'past_results', private_portal._get_submitted_attempts(v_student.student_id)
        );
    END IF;

    SELECT * INTO v_ans
    FROM public.answers
    WHERE attempt_id = v_attempt.id AND question_id = p_question_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Question does not belong to this exam attempt.' USING ERRCODE = 'P0001';
    END IF;

    UPDATE public.answers
    SET selected_option = v_option,
        is_correct = CASE WHEN v_option = correct_option_snapshot THEN 1 ELSE 0 END,
        updated_at = private_portal._utc_iso(clock_timestamp())
    WHERE id = v_ans.id;

    SELECT
        COALESCE(SUM(CASE WHEN selected_option IS NOT NULL THEN 1 ELSE 0 END), 0),
        COUNT(*)
    INTO v_answered, v_total
    FROM public.answers
    WHERE attempt_id = v_attempt.id;

    v_remaining := GREATEST(0, CEIL(EXTRACT(EPOCH FROM (v_attempt.deadline::timestamptz - clock_timestamp())))::INTEGER);

    RETURN jsonb_build_object(
        'ok', TRUE,
        'answered_count', v_answered,
        'total_questions', v_total,
        'remaining_seconds', v_remaining
    );
END;
$$;

CREATE OR REPLACE FUNCTION public.record_exam_violation(
    p_token TEXT, p_event_type TEXT DEFAULT 'tab_switch'
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, private_portal
AS $$
DECLARE
    v_student public.students;
    v_attempt public.exam_attempts;
    v_max_violations INTEGER := private_portal._setting('max_violations', '3')::INTEGER;
    v_new_count INTEGER;
    v_auto_submitted BOOLEAN := FALSE;
    v_remaining INTEGER;
BEGIN
    v_student := private_portal._require_student(p_token);

    SELECT * INTO v_attempt
    FROM public.exam_attempts
    WHERE student_id = v_student.student_id
    ORDER BY id DESC
    LIMIT 1
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'No active exam attempt.' USING ERRCODE = 'P0001';
    END IF;

    v_attempt := private_portal._sync_attempt_expiry(v_attempt.id);
    IF v_attempt.status = 'submitted' THEN
        RETURN jsonb_build_object(
            'ok', TRUE,
            'violation_count', COALESCE(v_attempt.violation_count, 0),
            'max_violations', v_max_violations,
            'auto_submitted', FALSE,
            'already_submitted', TRUE,
            'submitted', TRUE,
            'remaining_seconds', 0,
            'result', private_portal._build_result_summary(v_attempt.id, FALSE),
            'past_results', private_portal._get_submitted_attempts(v_student.student_id)
        );
    END IF;

    INSERT INTO public.tab_violations (attempt_id, student_id, event_type, violated_at)
    VALUES (
        v_attempt.id,
        v_student.student_id,
        left(COALESCE(NULLIF(trim(p_event_type), ''), 'tab_switch'), 50),
        private_portal._utc_iso(clock_timestamp())
    );

    v_new_count := COALESCE(v_attempt.violation_count, 0) + 1;
    UPDATE public.exam_attempts
    SET violation_count = v_new_count
    WHERE id = v_attempt.id;

    IF v_new_count >= v_max_violations THEN
        v_attempt := private_portal._finalize_attempt(v_attempt.id, 'tab_violations');
        v_auto_submitted := TRUE;
    ELSE
        SELECT * INTO v_attempt FROM public.exam_attempts WHERE id = v_attempt.id;
    END IF;

    v_remaining := CASE
        WHEN v_attempt.status = 'submitted' THEN 0
        ELSE GREATEST(0, CEIL(EXTRACT(EPOCH FROM (v_attempt.deadline::timestamptz - clock_timestamp())))::INTEGER)
    END;

    RETURN jsonb_build_object(
        'ok', TRUE,
        'violation_count', v_new_count,
        'max_violations', v_max_violations,
        'auto_submitted', v_auto_submitted,
        'already_submitted', FALSE,
        'submitted', (v_attempt.status = 'submitted'),
        'remaining_seconds', v_remaining,
        'result', CASE WHEN v_attempt.status = 'submitted' THEN private_portal._build_result_summary(v_attempt.id, FALSE) ELSE NULL END,
        'past_results', CASE WHEN v_attempt.status = 'submitted' THEN private_portal._get_submitted_attempts(v_student.student_id) ELSE NULL END
    );
END;
$$;

CREATE OR REPLACE FUNCTION public.get_exam_status(p_token TEXT)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, private_portal
AS $$
DECLARE
    v_student public.students;
    v_attempt public.exam_attempts;
    v_remaining INTEGER;
BEGIN
    v_student := private_portal._require_student(p_token);

    SELECT * INTO v_attempt
    FROM public.exam_attempts
    WHERE student_id = v_student.student_id
    ORDER BY id DESC
    LIMIT 1;

    IF NOT FOUND THEN
        RETURN jsonb_build_object('ok', TRUE, 'status', 'pending');
    END IF;

    v_attempt := private_portal._sync_attempt_expiry(v_attempt.id);
    v_remaining := CASE
        WHEN v_attempt.status = 'submitted' THEN 0
        ELSE GREATEST(0, CEIL(EXTRACT(EPOCH FROM (v_attempt.deadline::timestamptz - clock_timestamp())))::INTEGER)
    END;

    RETURN jsonb_build_object(
        'ok', TRUE,
        'status', v_attempt.status,
        'remaining_seconds', v_remaining,
        'violation_count', COALESCE(v_attempt.violation_count, 0),
        'result', CASE WHEN v_attempt.status = 'submitted' THEN private_portal._build_result_summary(v_attempt.id, FALSE) ELSE NULL END,
        'past_results', CASE WHEN v_attempt.status = 'submitted' THEN private_portal._get_submitted_attempts(v_student.student_id) ELSE NULL END
    );
END;
$$;

CREATE OR REPLACE FUNCTION public.submit_exam(p_token TEXT, p_reason TEXT DEFAULT 'manual')
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, private_portal
AS $$
DECLARE
    v_student public.students;
    v_attempt public.exam_attempts;
    v_clean_reason TEXT := CASE WHEN p_reason IN ('manual', 'time_up') THEN p_reason ELSE 'manual' END;
BEGIN
    v_student := private_portal._require_student(p_token);

    SELECT * INTO v_attempt
    FROM public.exam_attempts
    WHERE student_id = v_student.student_id AND status = 'in_progress'
    ORDER BY id DESC
    LIMIT 1;

    IF NOT FOUND THEN
        SELECT * INTO v_attempt
        FROM public.exam_attempts
        WHERE student_id = v_student.student_id
        ORDER BY id DESC
        LIMIT 1;

        IF FOUND AND v_attempt.status = 'submitted' THEN
            RETURN jsonb_build_object(
                'ok', TRUE,
                'state', 'submitted',
                'result', private_portal._build_result_summary(v_attempt.id, FALSE),
                'past_results', private_portal._get_submitted_attempts(v_student.student_id),
                'session', private_portal._build_student_session_state(v_student)
            );
        END IF;

        RAISE EXCEPTION 'No exam attempt found.' USING ERRCODE = 'P0001';
    END IF;

    v_attempt := private_portal._finalize_attempt(v_attempt.id, v_clean_reason);

    RETURN jsonb_build_object(
        'ok', TRUE,
        'state', 'submitted',
        'result', private_portal._build_result_summary(v_attempt.id, FALSE),
        'past_results', private_portal._get_submitted_attempts(v_student.student_id),
        'session', private_portal._build_student_session_state(v_student)
    );
END;
$$;

CREATE OR REPLACE FUNCTION public.get_student_result(p_token TEXT, p_attempt_id INTEGER DEFAULT NULL)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, private_portal
AS $$
DECLARE
    v_student public.students;
    v_attempt public.exam_attempts;
    v_summary JSONB;
BEGIN
    v_student := private_portal._require_student(p_token);

    IF p_attempt_id IS NOT NULL THEN
        SELECT * INTO v_attempt
        FROM public.exam_attempts
        WHERE id = p_attempt_id AND student_id = v_student.student_id;
    ELSE
        SELECT * INTO v_attempt
        FROM public.exam_attempts
        WHERE student_id = v_student.student_id AND status = 'submitted'
        ORDER BY id DESC
        LIMIT 1;
    END IF;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Result is not available yet.' USING ERRCODE = 'P0001';
    END IF;

    v_summary := private_portal._build_result_summary(v_attempt.id, FALSE);
    IF v_summary IS NULL THEN
        RAISE EXCEPTION 'Result is not available yet.' USING ERRCODE = 'P0001';
    END IF;

    RETURN jsonb_build_object(
        'result', v_summary,
        'past_results', private_portal._get_submitted_attempts(v_student.student_id)
    );
END;
$$;

-- ===========================================================================
-- 4. ADMIN RPCs
-- ===========================================================================

CREATE OR REPLACE FUNCTION public.admin_get_session(p_token TEXT)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = private_portal
AS $$
DECLARE
    v_valid BOOLEAN;
BEGIN
    SELECT EXISTS (
        SELECT 1 FROM private_portal.portal_sessions
        WHERE token = trim(COALESCE(p_token, '')) AND role = 'admin' AND expires_at > now()
    ) INTO v_valid;
    RETURN jsonb_build_object('authenticated', v_valid);
END;
$$;

CREATE OR REPLACE FUNCTION public.admin_update_passcode(p_token TEXT, p_new_passcode TEXT)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = private_portal, extensions
AS $$
DECLARE
    v_clean TEXT := trim(COALESCE(p_new_passcode, ''));
BEGIN
    PERFORM private_portal._require_admin(p_token);
    IF length(v_clean) < 4 THEN
        RAISE EXCEPTION 'Passcode must be at least 4 characters.' USING ERRCODE = 'P0001';
    END IF;

    INSERT INTO private_portal.portal_settings (key, value, updated_at)
    VALUES ('admin_passcode_hash', crypt(v_clean, gen_salt('bf')), now())
    ON CONFLICT (key) DO UPDATE SET value = EXCLUDED.value, updated_at = now();

    RETURN jsonb_build_object('ok', TRUE);
END;
$$;

CREATE OR REPLACE FUNCTION public.admin_get_dashboard(p_token TEXT)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, private_portal
AS $$
DECLARE
    v_exam_title TEXT := private_portal._setting('exam_title', 'General Assessment Exam');
    v_req_q INTEGER := private_portal._setting('default_question_count', '10')::INTEGER;
    v_attempts JSONB := '[]'::jsonb;
    v_records JSONB := '[]'::jsonb;
    v_violations JSONB := '[]'::jsonb;
    v_exam_names JSONB := '[]'::jsonb;
    v_total_students INTEGER := 0;
    v_submitted_cnt INTEGER := 0;
    v_in_progress_cnt INTEGER := 0;
    v_pending_cnt INTEGER := 0;
    v_avg_score NUMERIC := 0.0;
    v_active_questions INTEGER := 0;
BEGIN
    PERFORM private_portal._require_admin(p_token);
    PERFORM private_portal._sync_all_in_progress();

    SELECT COALESCE(jsonb_agg(
        jsonb_build_object(
            'attempt_id', a.id,
            'attempt_number', COALESCE(a.attempt_number, 1),
            'exam_name', COALESCE(NULLIF(a.exam_name, ''), v_exam_title),
            'student_id', a.student_id,
            'name', s.name,
            'email', s.email,
            'phone', s.phone,
            'class_name', s.class_name,
            'board', s.board,
            'student_is_active', (COALESCE(s.is_active, 0) = 1),
            'status', a.status,
            'score', a.score,
            'total_questions', GREATEST(1, COALESCE(a.total_questions, 10)),
            'score_display', CASE WHEN a.status = 'submitted' THEN COALESCE(a.score, 0)::text || ' / ' || COALESCE(a.total_questions, 10)::text ELSE '-' END,
            'percentage_display', CASE
                WHEN a.status <> 'submitted' THEN '-'
                WHEN ROUND((COALESCE(a.score, 0)::numeric / GREATEST(1, COALESCE(a.total_questions, 10))::numeric) * 100.0, 1)
                   = trunc(ROUND((COALESCE(a.score, 0)::numeric / GREATEST(1, COALESCE(a.total_questions, 10))::numeric) * 100.0, 1))
                THEN trunc(ROUND((COALESCE(a.score, 0)::numeric / GREATEST(1, COALESCE(a.total_questions, 10))::numeric) * 100.0, 1))::text || '%'
                ELSE ROUND((COALESCE(a.score, 0)::numeric / GREATEST(1, COALESCE(a.total_questions, 10))::numeric) * 100.0, 1)::text || '%'
            END,
            'start_time', a.start_time,
            'end_time', a.end_time,
            'time_taken_seconds', CASE
                WHEN a.status = 'submitted' AND a.start_time IS NOT NULL AND a.end_time IS NOT NULL
                THEN GREATEST(0, FLOOR(EXTRACT(EPOCH FROM (a.end_time::timestamptz - a.start_time::timestamptz)))::INTEGER)
                ELSE NULL
            END,
            'submission_reason', a.submission_reason,
            'reason_label', CASE WHEN a.submission_reason IS NOT NULL THEN private_portal._reason_label(a.submission_reason) ELSE '-' END,
            'violation_count', COALESCE(a.violation_count, 0)
        )
        ORDER BY a.id DESC
    ), '[]'::jsonb)
    INTO v_attempts
    FROM public.exam_attempts a
    JOIN public.students s ON s.student_id = a.student_id;

    SELECT COALESCE(jsonb_agg(DISTINCT COALESCE(NULLIF(exam_name, ''), v_exam_title)), '[]'::jsonb)
    INTO v_exam_names
    FROM public.exam_attempts;

    WITH latest_attempt AS (
        SELECT DISTINCT ON (student_id) *
        FROM public.exam_attempts
        ORDER BY student_id, id DESC
    ),
    attempt_agg AS (
        SELECT
            student_id,
            SUM(CASE WHEN status = 'submitted' THEN 1 ELSE 0 END) AS completed_count,
            MAX(CASE WHEN status = 'in_progress' THEN 1 ELSE 0 END) AS has_in_progress
        FROM public.exam_attempts
        GROUP BY student_id
    ),
    assigned_agg AS (
        SELECT
            se.student_id,
            COUNT(*) AS assigned_count
        FROM public.student_exams se
        GROUP BY se.student_id
    )
    SELECT COALESCE(jsonb_agg(
        jsonb_build_object(
            'student_id', s.student_id,
            'name', s.name,
            'email', s.email,
            'phone', s.phone,
            'class_name', s.class_name,
            'board', s.board,
            'is_active', (COALESCE(s.is_active, 0) = 1),
            'exam_enabled', (COALESCE(aa.assigned_count, 0) > 0),
            'assigned_count', COALESCE(aa.assigned_count, 0),
            'completed_count', COALESCE(ag.completed_count, 0),
            'attempt_id', la.id,
            'status', CASE
                WHEN COALESCE(ag.has_in_progress, 0) = 1 THEN 'in_progress'
                WHEN COALESCE(aa.assigned_count, 0) > 0 AND COALESCE(s.is_active, 0) = 1 THEN 'pending'
                WHEN COALESCE(ag.completed_count, 0) > 0 THEN 'submitted'
                ELSE 'no_exam'
            END,
            'score_display', CASE WHEN la.status = 'submitted' THEN COALESCE(la.score, 0)::text || ' / ' || COALESCE(la.total_questions, 10)::text ELSE '-' END,
            'percentage_display', CASE
                WHEN la.status <> 'submitted' OR la.id IS NULL THEN '-'
                WHEN ROUND((COALESCE(la.score, 0)::numeric / GREATEST(1, COALESCE(la.total_questions, 10))::numeric) * 100.0, 1)
                   = trunc(ROUND((COALESCE(la.score, 0)::numeric / GREATEST(1, COALESCE(la.total_questions, 10))::numeric) * 100.0, 1))
                THEN trunc(ROUND((COALESCE(la.score, 0)::numeric / GREATEST(1, COALESCE(la.total_questions, 10))::numeric) * 100.0, 1))::text || '%'
                ELSE ROUND((COALESCE(la.score, 0)::numeric / GREATEST(1, COALESCE(la.total_questions, 10))::numeric) * 100.0, 1)::text || '%'
            END,
            'start_time', la.start_time,
            'end_time', la.end_time,
            'time_taken_seconds', CASE
                WHEN la.status = 'submitted' AND la.start_time IS NOT NULL AND la.end_time IS NOT NULL
                THEN GREATEST(0, FLOOR(EXTRACT(EPOCH FROM (la.end_time::timestamptz - la.start_time::timestamptz)))::INTEGER)
                ELSE NULL
            END,
            'reason_label', CASE WHEN la.status = 'submitted' THEN private_portal._reason_label(la.submission_reason) ELSE '-' END,
            'violation_count', COALESCE(la.violation_count, 0)
        )
        ORDER BY s.id DESC
    ), '[]'::jsonb)
    INTO v_records
    FROM public.students s
    LEFT JOIN latest_attempt la ON la.student_id = s.student_id
    LEFT JOIN attempt_agg ag ON ag.student_id = s.student_id
    LEFT JOIN assigned_agg aa ON aa.student_id = s.student_id;

    SELECT COALESCE(jsonb_agg(
        jsonb_build_object(
            'id', v.id,
            'attempt_id', v.attempt_id,
            'exam_name', COALESCE(NULLIF(a.exam_name, ''), v_exam_title),
            'student_id', v.student_id,
            'name', s.name,
            'phone', s.phone,
            'class_name', s.class_name,
            'event_type', v.event_type,
            'violated_at', v.violated_at
        )
        ORDER BY v.violated_at DESC
    ), '[]'::jsonb)
    INTO v_violations
    FROM (
        SELECT * FROM public.tab_violations ORDER BY violated_at DESC LIMIT 100
    ) v
    JOIN public.students s ON s.student_id = v.student_id
    LEFT JOIN public.exam_attempts a ON a.id = v.attempt_id;

    SELECT COUNT(*) INTO v_total_students FROM public.students;
    SELECT COUNT(*), COALESCE(ROUND(AVG(COALESCE(score, 0))::numeric, 1), 0.0)
    INTO v_submitted_cnt, v_avg_score
    FROM public.exam_attempts WHERE status = 'submitted';
    SELECT COUNT(DISTINCT student_id) INTO v_in_progress_cnt FROM public.exam_attempts WHERE status = 'in_progress';
    SELECT COUNT(*) INTO v_pending_cnt
    FROM public.students s
    WHERE s.is_active = 1
      AND EXISTS (SELECT 1 FROM public.student_exams se WHERE se.student_id = s.student_id)
      AND NOT EXISTS (SELECT 1 FROM public.exam_attempts a WHERE a.student_id = s.student_id AND a.status = 'in_progress');
    SELECT COUNT(*) INTO v_active_questions FROM public.questions WHERE is_active = 1;

    RETURN jsonb_build_object(
        'stats', jsonb_build_object(
            'total_students', v_total_students,
            'submitted', v_submitted_cnt,
            'in_progress', v_in_progress_cnt,
            'pending', v_pending_cnt,
            'avg_score', v_avg_score,
            'active_questions', v_active_questions,
            'required_questions', v_req_q
        ),
        'exam_names', v_exam_names,
        'attempts', v_attempts,
        'records', v_records,
        'violation_logs', v_violations
    );
END;
$$;

CREATE OR REPLACE FUNCTION public.admin_get_attempt_detail(p_token TEXT, p_attempt_id INTEGER)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, private_portal
AS $$
DECLARE
    v_summary JSONB;
BEGIN
    PERFORM private_portal._require_admin(p_token);
    v_summary := private_portal._build_result_summary(p_attempt_id, TRUE);
    IF v_summary IS NULL THEN
        RAISE EXCEPTION 'Submitted attempt not found.' USING ERRCODE = 'P0001';
    END IF;
    RETURN jsonb_build_object('result', v_summary);
END;
$$;

CREATE OR REPLACE FUNCTION public.admin_get_student_history(p_token TEXT, p_student_id TEXT)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, private_portal
AS $$
DECLARE
    v_clean_id TEXT := upper(trim(COALESCE(p_student_id, '')));
    v_student public.students;
    v_exam_title TEXT := private_portal._setting('exam_title', 'General Assessment Exam');
    v_attempt public.exam_attempts;
    v_attempts JSONB := '[]'::jsonb;
    v_item JSONB;
    v_q_rows JSONB;
    v_submitted_cnt INTEGER := 0;
    v_in_progress_cnt INTEGER := 0;
    v_sum_score INTEGER := 0;
    v_sum_pct NUMERIC := 0.0;
    v_best_pct NUMERIC := -1.0;
    v_best_display TEXT := '-';
    v_total_violations INTEGER := 0;
    v_violations JSONB := '[]'::jsonb;
BEGIN
    PERFORM private_portal._require_admin(p_token);

    SELECT * INTO v_student FROM public.students WHERE student_id = v_clean_id;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Student % not found.', v_clean_id USING ERRCODE = 'P0001';
    END IF;

    FOR v_attempt IN
        SELECT * FROM public.exam_attempts WHERE student_id = v_student.student_id ORDER BY id DESC
    LOOP
        v_attempt := private_portal._sync_attempt_expiry(v_attempt.id);
        v_total_violations := v_total_violations + COALESCE(v_attempt.violation_count, 0);

        IF v_attempt.status = 'submitted' THEN
            v_item := private_portal._build_result_summary(v_attempt.id, TRUE);
            v_attempts := v_attempts || jsonb_build_array(v_item);
            v_submitted_cnt := v_submitted_cnt + 1;
            v_sum_score := v_sum_score + COALESCE((v_item->>'score')::INTEGER, 0);
            v_sum_pct := v_sum_pct + COALESCE((v_item->>'percentage')::NUMERIC, 0.0);
            IF (v_item->>'percentage')::NUMERIC > v_best_pct THEN
                v_best_pct := (v_item->>'percentage')::NUMERIC;
                v_best_display := format('%s / %s (%s)', v_item->>'score', v_item->>'total_questions', v_item->>'percentage_display');
            END IF;
        ELSE
            v_in_progress_cnt := v_in_progress_cnt + 1;
            SELECT COALESCE(jsonb_agg(
                jsonb_build_object(
                    'question_order', a.question_order,
                    'question_text', a.question_text_snapshot,
                    'option_a', a.option_a_snapshot,
                    'option_b', a.option_b_snapshot,
                    'option_c', a.option_c_snapshot,
                    'option_d', a.option_d_snapshot,
                    'selected_option', a.selected_option,
                    'selected_answer_display', private_portal._option_display(
                        a.selected_option, a.option_a_snapshot, a.option_b_snapshot, a.option_c_snapshot, a.option_d_snapshot
                    ),
                    'correct_option', a.correct_option_snapshot,
                    'correct_answer_display', private_portal._option_display(
                        a.correct_option_snapshot, a.option_a_snapshot, a.option_b_snapshot, a.option_c_snapshot, a.option_d_snapshot
                    ),
                    'outcome', 'In Progress'
                )
                ORDER BY a.question_order ASC, a.id ASC
            ), '[]'::jsonb)
            INTO v_q_rows
            FROM public.answers a WHERE a.attempt_id = v_attempt.id;

            v_attempts := v_attempts || jsonb_build_array(jsonb_build_object(
                'student_id', v_student.student_id,
                'student_name', v_student.name,
                'email', v_student.email,
                'phone', v_student.phone,
                'class_name', v_student.class_name,
                'board', v_student.board,
                'attempt_id', v_attempt.id,
                'attempt_number', COALESCE(v_attempt.attempt_number, 1),
                'exam_name', COALESCE(NULLIF(v_attempt.exam_name, ''), v_exam_title),
                'status', 'in_progress',
                'score', NULL,
                'total_questions', GREATEST(1, COALESCE(v_attempt.total_questions, 10)),
                'percentage', NULL,
                'percentage_display', '-',
                'start_time', v_attempt.start_time,
                'end_time', NULL,
                'submission_reason_label', 'In Progress',
                'violation_count', COALESCE(v_attempt.violation_count, 0),
                'correct_count', 0,
                'wrong_count', 0,
                'skipped_count', 0,
                'questions', v_q_rows
            ));
        END IF;
    END LOOP;

    SELECT COALESCE(jsonb_agg(
        jsonb_build_object(
            'id', v.id,
            'attempt_id', v.attempt_id,
            'exam_name', COALESCE(NULLIF(a.exam_name, ''), v_exam_title),
            'event_type', v.event_type,
            'violated_at', v.violated_at
        )
        ORDER BY v.violated_at DESC
    ), '[]'::jsonb)
    INTO v_violations
    FROM public.tab_violations v
    LEFT JOIN public.exam_attempts a ON a.id = v.attempt_id
    WHERE v.student_id = v_student.student_id;

    RETURN jsonb_build_object(
        'student', jsonb_build_object(
            'student_id', v_student.student_id,
            'name', v_student.name,
            'email', v_student.email,
            'phone', v_student.phone,
            'dob', v_student.dob,
            'class_name', v_student.class_name,
            'board', v_student.board,
            'is_active', (COALESCE(v_student.is_active, 0) = 1),
            'exam_enabled', (COALESCE(v_student.exam_enabled, 0) = 1)
        ),
        'summary', jsonb_build_object(
            'total_attempts', jsonb_array_length(v_attempts),
            'submitted_count', v_submitted_cnt,
            'in_progress_count', v_in_progress_cnt,
            'avg_score', CASE WHEN v_submitted_cnt > 0 THEN ROUND(v_sum_score::numeric / v_submitted_cnt, 1) ELSE 0.0 END,
            'avg_percentage_display', CASE
                WHEN v_submitted_cnt = 0 THEN '-'
                WHEN ROUND(v_sum_pct / v_submitted_cnt, 1) = trunc(ROUND(v_sum_pct / v_submitted_cnt, 1))
                THEN trunc(ROUND(v_sum_pct / v_submitted_cnt, 1))::text || '%'
                ELSE ROUND(v_sum_pct / v_submitted_cnt, 1)::text || '%'
            END,
            'best_score_display', v_best_display,
            'total_violations', v_total_violations
        ),
        'attempts', v_attempts,
        'violations', v_violations
    );
END;
$$;

CREATE OR REPLACE FUNCTION public.admin_reset_attempt(p_token TEXT, p_attempt_id INTEGER)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, private_portal
AS $$
BEGIN
    PERFORM private_portal._require_admin(p_token);
    DELETE FROM public.exam_attempts WHERE id = p_attempt_id;
    RETURN jsonb_build_object('ok', TRUE);
END;
$$;

CREATE OR REPLACE FUNCTION public.admin_list_students(p_token TEXT)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, private_portal
AS $$
DECLARE
    v_students JSONB := '[]'::jsonb;
BEGIN
    PERFORM private_portal._require_admin(p_token);

    WITH attempt_stats AS (
        SELECT
            student_id,
            SUM(CASE WHEN status = 'submitted' THEN 1 ELSE 0 END) AS completed_count,
            MAX(CASE WHEN status = 'in_progress' THEN 1 ELSE 0 END) AS has_in_progress
        FROM public.exam_attempts
        GROUP BY student_id
    ),
    assigned_stats AS (
        SELECT
            se.student_id,
            jsonb_agg(
                jsonb_build_object(
                    'exam_config_id', ec.id,
                    'exam_name', ec.exam_name,
                    'class_name', ec.class_name,
                    'board', ec.board
                )
                ORDER BY se.id ASC
            ) AS assigned_exams
        FROM public.student_exams se
        JOIN public.exam_configs ec ON ec.id = se.exam_config_id
        GROUP BY se.student_id
    )
    SELECT COALESCE(jsonb_agg(
        jsonb_build_object(
            'id', s.id,
            'student_id', s.student_id,
            'name', s.name,
            'email', s.email,
            'phone', s.phone,
            'dob', s.dob,
            'class_name', s.class_name,
            'board', s.board,
            'is_active', (COALESCE(s.is_active, 0) = 1),
            'exam_enabled', (COALESCE(jsonb_array_length(asg.assigned_exams), 0) > 0),
            'assigned_exams', COALESCE(asg.assigned_exams, '[]'::jsonb),
            'completed_count', COALESCE(att.completed_count, 0),
            'attempt_status', CASE
                WHEN COALESCE(att.has_in_progress, 0) = 1 THEN 'in_progress'
                WHEN COALESCE(att.completed_count, 0) > 0 THEN 'submitted'
                ELSE 'pending'
            END
        )
        ORDER BY s.id DESC
    ), '[]'::jsonb)
    INTO v_students
    FROM public.students s
    LEFT JOIN attempt_stats att ON att.student_id = s.student_id
    LEFT JOIN assigned_stats asg ON asg.student_id = s.student_id;

    RETURN jsonb_build_object('students', v_students);
END;
$$;

CREATE OR REPLACE FUNCTION public.admin_create_student(
    p_token TEXT,
    p_name TEXT,
    p_email TEXT,
    p_phone TEXT,
    p_dob TEXT,
    p_class_name TEXT,
    p_board TEXT,
    p_student_id TEXT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, private_portal
AS $$
DECLARE
    v_name TEXT := trim(COALESCE(p_name, ''));
    v_email TEXT := trim(COALESCE(p_email, ''));
    v_phone TEXT := trim(COALESCE(p_phone, ''));
    v_dob TEXT := trim(COALESCE(p_dob, ''));
    v_class TEXT := trim(COALESCE(p_class_name, ''));
    v_board TEXT := trim(COALESCE(p_board, ''));
    v_digits TEXT;
    v_id TEXT := upper(trim(COALESCE(p_student_id, '')));
    v_tries INTEGER := 0;
BEGIN
    PERFORM private_portal._require_admin(p_token);

    IF v_name = '' OR v_email = '' OR v_phone = '' OR v_dob = '' OR v_class = '' OR v_board = '' THEN
        RAISE EXCEPTION 'Name, Email, Number, DOB, Class, and Board are all required.' USING ERRCODE = 'P0001';
    END IF;

    IF v_email !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' THEN
        RAISE EXCEPTION 'Please enter a valid email address.' USING ERRCODE = 'P0001';
    END IF;

    v_digits := regexp_replace(v_phone, '\D', '', 'g');
    IF length(v_digits) < 7 OR length(v_digits) > 15 THEN
        RAISE EXCEPTION 'Please enter a valid phone number (7 to 15 digits).' USING ERRCODE = 'P0001';
    END IF;

    IF v_id = '' THEN
        LOOP
            v_tries := v_tries + 1;
            v_id := '1050' || (floor(random() * 900000)::int + 100000)::text;
            EXIT WHEN NOT EXISTS (SELECT 1 FROM public.students WHERE student_id = v_id);
            IF v_tries > 100 THEN
                RAISE EXCEPTION 'Failed to generate a unique Student ID.' USING ERRCODE = 'P0001';
            END IF;
        END LOOP;
    END IF;

    BEGIN
        INSERT INTO public.students (
            student_id, name, email, phone, dob, class_name, board, exam_enabled, created_at
        )
        VALUES (
            v_id, v_name, v_email, v_phone, v_dob, v_class, v_board, 0,
            private_portal._utc_iso(clock_timestamp())
        );
    EXCEPTION WHEN unique_violation THEN
        RAISE EXCEPTION 'Student ID % already exists.', v_id USING ERRCODE = 'P0001';
    END;

    RETURN jsonb_build_object(
        'ok', TRUE,
        'student_id', v_id,
        'student', jsonb_build_object(
            'student_id', v_id,
            'name', v_name,
            'email', v_email,
            'phone', v_phone,
            'dob', v_dob,
            'class_name', v_class,
            'board', v_board,
            'is_active', TRUE,
            'exam_enabled', FALSE
        )
    );
END;
$$;

CREATE OR REPLACE FUNCTION public.admin_delete_student(p_token TEXT, p_student_id TEXT)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, private_portal
AS $$
BEGIN
    PERFORM private_portal._require_admin(p_token);
    DELETE FROM public.students WHERE student_id = upper(trim(COALESCE(p_student_id, '')));
    RETURN jsonb_build_object('ok', TRUE);
END;
$$;

CREATE OR REPLACE FUNCTION public.admin_toggle_student_status(
    p_token TEXT, p_student_id TEXT, p_is_active BOOLEAN
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, private_portal
AS $$
DECLARE
    v_clean_id TEXT := upper(trim(COALESCE(p_student_id, '')));
    v_cnt INTEGER;
BEGIN
    PERFORM private_portal._require_admin(p_token);

    IF COALESCE(p_is_active, FALSE) THEN
        UPDATE public.students SET is_active = 1 WHERE student_id = v_clean_id;
        GET DIAGNOSTICS v_cnt = ROW_COUNT;
    ELSE
        UPDATE public.students SET is_active = 0, exam_enabled = 0 WHERE student_id = v_clean_id;
        GET DIAGNOSTICS v_cnt = ROW_COUNT;
        IF v_cnt > 0 THEN
            DELETE FROM public.student_exams WHERE student_id = v_clean_id;
        END IF;
    END IF;
    IF v_cnt = 0 THEN
        RAISE EXCEPTION 'Student % not found.', v_clean_id USING ERRCODE = 'P0001';
    END IF;

    RETURN jsonb_build_object('ok', TRUE, 'student_id', v_clean_id, 'is_active', COALESCE(p_is_active, FALSE));
END;
$$;

CREATE OR REPLACE FUNCTION public.admin_toggle_student_exam(
    p_token TEXT,
    p_student_id TEXT,
    p_exam_config_id INTEGER,
    p_exam_enabled BOOLEAN
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, private_portal
AS $$
DECLARE
    v_clean_id TEXT := upper(trim(COALESCE(p_student_id, '')));
    v_is_active INTEGER;
    v_student_board TEXT;
    v_ec_board TEXT;
BEGIN
    PERFORM private_portal._require_admin(p_token);

    SELECT is_active, board INTO v_is_active, v_student_board FROM public.students WHERE student_id = v_clean_id;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Student % not found.', v_clean_id USING ERRCODE = 'P0001';
    END IF;

    SELECT board INTO v_ec_board FROM public.exam_configs WHERE id = p_exam_config_id;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Exam configuration not found.' USING ERRCODE = 'P0001';
    END IF;

    IF COALESCE(p_exam_enabled, FALSE) AND COALESCE(v_is_active, 0) = 0 THEN
        RAISE EXCEPTION 'Cannot assign an exam to a student who has left the institute.' USING ERRCODE = 'P0001';
    END IF;

    IF COALESCE(p_exam_enabled, FALSE) AND lower(trim(COALESCE(v_student_board, ''))) <> lower(trim(COALESCE(v_ec_board, ''))) THEN
        RAISE EXCEPTION 'Board mismatch: cannot assign a % exam to a % student.',
            COALESCE(NULLIF(trim(v_ec_board), ''), 'Unknown'),
            COALESCE(NULLIF(trim(v_student_board), ''), 'Unknown')
            USING ERRCODE = 'P0001';
    END IF;

    IF COALESCE(p_exam_enabled, FALSE) THEN
        INSERT INTO public.student_exams (student_id, exam_config_id, assigned_at)
        VALUES (v_clean_id, p_exam_config_id, private_portal._utc_iso(clock_timestamp()))
        ON CONFLICT (student_id, exam_config_id) DO NOTHING;
    ELSE
        DELETE FROM public.student_exams
        WHERE student_id = v_clean_id AND exam_config_id = p_exam_config_id;
    END IF;

    PERFORM private_portal._sync_student_exam_flag(v_clean_id);

    RETURN jsonb_build_object(
        'ok', TRUE,
        'student_id', v_clean_id,
        'exam_config_id', p_exam_config_id,
        'exam_enabled', COALESCE(p_exam_enabled, FALSE)
    );
END;
$$;

CREATE OR REPLACE FUNCTION public.admin_bulk_toggle_exams(
    p_token TEXT,
    p_student_ids TEXT[],
    p_exam_config_id INTEGER,
    p_exam_enabled BOOLEAN
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, private_portal
AS $$
DECLARE
    v_ids TEXT[];
    v_cnt INTEGER := 0;
    v_now TEXT := private_portal._utc_iso(clock_timestamp());
    v_sid TEXT;
    v_ec_board TEXT;
BEGIN
    PERFORM private_portal._require_admin(p_token);

    SELECT board INTO v_ec_board FROM public.exam_configs WHERE id = p_exam_config_id;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Exam configuration not found.' USING ERRCODE = 'P0001';
    END IF;

    SELECT COALESCE(array_agg(upper(trim(x))), ARRAY[]::TEXT[])
    INTO v_ids
    FROM unnest(COALESCE(p_student_ids, ARRAY[]::TEXT[])) AS x
    WHERE trim(x) <> '';

    IF COALESCE(array_length(v_ids, 1), 0) = 0 THEN
        RETURN jsonb_build_object('ok', TRUE, 'updated', 0);
    END IF;

    IF COALESCE(p_exam_enabled, FALSE) THEN
        INSERT INTO public.student_exams (student_id, exam_config_id, assigned_at)
        SELECT s.student_id, p_exam_config_id, v_now
        FROM public.students s
        WHERE s.student_id = ANY(v_ids)
          AND s.is_active = 1
          AND lower(trim(COALESCE(s.board, ''))) = lower(trim(COALESCE(v_ec_board, '')))
        ON CONFLICT (student_id, exam_config_id) DO NOTHING;
        GET DIAGNOSTICS v_cnt = ROW_COUNT;
    ELSE
        DELETE FROM public.student_exams
        WHERE student_id = ANY(v_ids) AND exam_config_id = p_exam_config_id;
        GET DIAGNOSTICS v_cnt = ROW_COUNT;
    END IF;

    FOREACH v_sid IN ARRAY v_ids LOOP
        PERFORM private_portal._sync_student_exam_flag(v_sid);
    END LOOP;

    RETURN jsonb_build_object('ok', TRUE, 'updated', v_cnt, 'exam_enabled', COALESCE(p_exam_enabled, FALSE));
END;
$$;

CREATE OR REPLACE FUNCTION public.admin_get_exam_configs(p_token TEXT)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, private_portal
AS $$
DECLARE
    v_classes TEXT[];
    v_boards TEXT[];
    v_pair RECORD;
    v_topics JSONB := '{}'::jsonb;
    v_configs JSONB := '[]'::jsonb;
    v_ec RECORD;
    v_chapters JSONB;
    v_all_subs JSONB;
    v_sub_by_ch JSONB;
    v_total_active INTEGER;
    v_ch_arr TEXT[];
    v_sub_arr TEXT[];
    v_pool_cnt INTEGER;
    v_duration_sec INTEGER := private_portal._setting('exam_duration_seconds', '1200')::INTEGER;
    v_key TEXT;
BEGIN
    PERFORM private_portal._require_admin(p_token);

    SELECT COALESCE(array_agg(cls ORDER BY cls), ARRAY[]::TEXT[])
    INTO v_classes
    FROM (
        SELECT DISTINCT trim(class_name) AS cls FROM public.students WHERE trim(class_name) <> ''
        UNION
        SELECT DISTINCT trim(class_name) AS cls FROM public.questions WHERE is_active = 1 AND trim(class_name) <> ''
        UNION
        SELECT DISTINCT trim(class_name) AS cls FROM public.exam_configs WHERE trim(class_name) <> ''
    ) c;

    SELECT COALESCE(array_agg(brd ORDER BY brd), ARRAY[]::TEXT[])
    INTO v_boards
    FROM (
        SELECT DISTINCT trim(board) AS brd FROM public.students WHERE trim(board) <> ''
        UNION
        SELECT DISTINCT trim(board) AS brd FROM public.questions WHERE is_active = 1 AND trim(board) <> ''
        UNION
        SELECT DISTINCT trim(board) AS brd FROM public.exam_configs WHERE trim(board) <> ''
    ) b;

    FOR v_pair IN
        SELECT DISTINCT trim(class_name) AS cls, trim(board) AS brd FROM public.students WHERE trim(class_name) <> ''
        UNION
        SELECT DISTINCT trim(class_name) AS cls, trim(board) AS brd FROM public.questions WHERE is_active = 1 AND trim(class_name) <> ''
        UNION
        SELECT DISTINCT trim(class_name) AS cls, trim(board) AS brd FROM public.exam_configs WHERE trim(class_name) <> ''
    LOOP
        v_key := lower(trim(v_pair.cls)) || '||' || lower(trim(v_pair.brd));

        SELECT
            COALESCE((
                SELECT jsonb_agg(DISTINCT trim(chapter) ORDER BY trim(chapter))
                FROM public.questions
                WHERE is_active = 1
                  AND lower(trim(class_name)) = lower(v_pair.cls)
                  AND lower(trim(board)) = lower(v_pair.brd)
                  AND trim(chapter) <> ''
            ), '[]'::jsonb),
            COALESCE((
                SELECT jsonb_agg(DISTINCT trim(sub_topic) ORDER BY trim(sub_topic))
                FROM public.questions
                WHERE is_active = 1
                  AND lower(trim(class_name)) = lower(v_pair.cls)
                  AND lower(trim(board)) = lower(v_pair.brd)
                  AND trim(sub_topic) <> ''
            ), '[]'::jsonb),
            COALESCE((
                SELECT jsonb_object_agg(ch, subs)
                FROM (
                    SELECT trim(chapter) AS ch, jsonb_agg(DISTINCT trim(sub_topic) ORDER BY trim(sub_topic)) AS subs
                    FROM public.questions
                    WHERE is_active = 1
                      AND lower(trim(class_name)) = lower(v_pair.cls)
                      AND lower(trim(board)) = lower(v_pair.brd)
                      AND trim(chapter) <> ''
                      AND trim(sub_topic) <> ''
                    GROUP BY trim(chapter)
                ) t
            ), '{}'::jsonb),
            (
                SELECT COUNT(*) FROM public.questions
                WHERE is_active = 1
                  AND lower(trim(class_name)) = lower(v_pair.cls)
                  AND lower(trim(board)) = lower(v_pair.brd)
            )
        INTO v_chapters, v_all_subs, v_sub_by_ch, v_total_active;

        v_topics := v_topics || jsonb_build_object(
            v_key,
            jsonb_build_object(
                'class_name', v_pair.cls,
                'board', v_pair.brd,
                'chapters', v_chapters,
                'sub_topics_by_chapter', v_sub_by_ch,
                'all_sub_topics', v_all_subs,
                'total_active', v_total_active
            )
        );
    END LOOP;

    FOR v_ec IN
        SELECT * FROM public.exam_configs ORDER BY class_name ASC, board ASC, id ASC
    LOOP
        SELECT COALESCE(array_agg(lower(trim(x))), ARRAY[]::TEXT[]) INTO v_ch_arr
        FROM jsonb_array_elements_text(COALESCE(NULLIF(v_ec.chapters_json, '')::jsonb, '[]'::jsonb)) AS x
        WHERE trim(x) <> '';

        SELECT COALESCE(array_agg(lower(trim(x))), ARRAY[]::TEXT[]) INTO v_sub_arr
        FROM jsonb_array_elements_text(COALESCE(NULLIF(v_ec.sub_topics_json, '')::jsonb, '[]'::jsonb)) AS x
        WHERE trim(x) <> '';

        v_pool_cnt := private_portal._matching_pool_count(v_ec.class_name, v_ec.board, v_ch_arr, v_sub_arr);

        v_configs := v_configs || jsonb_build_array(
            jsonb_build_object(
                'id', v_ec.id,
                'class_name', v_ec.class_name,
                'board', v_ec.board,
                'exam_name', v_ec.exam_name,
                'chapters', COALESCE(NULLIF(v_ec.chapters_json, '')::jsonb, '[]'::jsonb),
                'sub_topics', COALESCE(NULLIF(v_ec.sub_topics_json, '')::jsonb, '[]'::jsonb),
                'question_count', GREATEST(1, COALESCE(v_ec.question_count, 10)),
                'matching_pool_count', v_pool_cnt,
                'updated_at', v_ec.updated_at
            )
        );
    END LOOP;

    RETURN jsonb_build_object(
        'duration_minutes', v_duration_sec / 60,
        'classes', to_jsonb(v_classes),
        'boards', to_jsonb(v_boards),
        'exam_configs', v_configs,
        'topics_by_class_board', v_topics
    );
END;
$$;

CREATE OR REPLACE FUNCTION public.admin_upsert_exam_config(
    p_token TEXT,
    p_exam_config_id INTEGER,
    p_class_name TEXT,
    p_board TEXT,
    p_exam_name TEXT,
    p_chapters TEXT[],
    p_sub_topics TEXT[],
    p_question_count INTEGER
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, private_portal
AS $$
DECLARE
    v_cls TEXT := trim(COALESCE(p_class_name, ''));
    v_brd TEXT := trim(COALESCE(p_board, ''));
    v_exam_title TEXT := private_portal._setting('exam_title', 'General Assessment Exam');
    v_exam_name TEXT := COALESCE(NULLIF(trim(COALESCE(p_exam_name, '')), ''), v_exam_title);
    v_ch_arr TEXT[];
    v_sub_arr TEXT[];
    v_ch_lower TEXT[];
    v_sub_lower TEXT[];
    v_ch_json TEXT;
    v_sub_json TEXT;
    v_now TEXT := private_portal._utc_iso(clock_timestamp());
    v_saved_id INTEGER;
    v_pool_cnt INTEGER;
BEGIN
    PERFORM private_portal._require_admin(p_token);

    IF v_cls = '' THEN
        RAISE EXCEPTION 'Class name is required.' USING ERRCODE = 'P0001';
    END IF;
    IF v_brd = '' THEN
        RAISE EXCEPTION 'Board is required (e.g., ICSE, CBSE, State Board).' USING ERRCODE = 'P0001';
    END IF;
    IF COALESCE(p_question_count, 0) < 1 THEN
        RAISE EXCEPTION 'Number of questions must be at least 1.' USING ERRCODE = 'P0001';
    END IF;

    SELECT COALESCE(array_agg(DISTINCT trim(x) ORDER BY trim(x)), ARRAY[]::TEXT[])
    INTO v_ch_arr
    FROM unnest(COALESCE(p_chapters, ARRAY[]::TEXT[])) AS x WHERE trim(x) <> '';

    SELECT COALESCE(array_agg(DISTINCT trim(x) ORDER BY trim(x)), ARRAY[]::TEXT[])
    INTO v_sub_arr
    FROM unnest(COALESCE(p_sub_topics, ARRAY[]::TEXT[])) AS x WHERE trim(x) <> '';

    v_ch_json := COALESCE(to_jsonb(v_ch_arr)::text, '[]');
    v_sub_json := COALESCE(to_jsonb(v_sub_arr)::text, '[]');

    BEGIN
        IF p_exam_config_id IS NOT NULL THEN
            UPDATE public.exam_configs
            SET class_name = v_cls,
                board = v_brd,
                exam_name = v_exam_name,
                chapters_json = v_ch_json,
                sub_topics_json = v_sub_json,
                question_count = p_question_count,
                updated_at = v_now
            WHERE id = p_exam_config_id
            RETURNING id INTO v_saved_id;

            IF v_saved_id IS NULL THEN
                RAISE EXCEPTION 'Exam configuration not found.' USING ERRCODE = 'P0001';
            END IF;
        ELSE
            INSERT INTO public.exam_configs (
                class_name, board, exam_name, chapters_json, sub_topics_json, question_count, updated_at
            )
            VALUES (
                v_cls, v_brd, v_exam_name, v_ch_json, v_sub_json, p_question_count, v_now
            )
            RETURNING id INTO v_saved_id;
        END IF;
    EXCEPTION WHEN unique_violation THEN
        RAISE EXCEPTION 'An exam named "%" already exists for % (%). Choose a unique exam name.', v_exam_name, v_cls, v_brd
            USING ERRCODE = 'P0001';
    END;

    SELECT COALESCE(array_agg(lower(x)), ARRAY[]::TEXT[]) INTO v_ch_lower FROM unnest(v_ch_arr) AS x;
    SELECT COALESCE(array_agg(lower(x)), ARRAY[]::TEXT[]) INTO v_sub_lower FROM unnest(v_sub_arr) AS x;
    v_pool_cnt := private_portal._matching_pool_count(v_cls, v_brd, v_ch_lower, v_sub_lower);

    RETURN jsonb_build_object(
        'ok', TRUE,
        'config', jsonb_build_object(
            'id', v_saved_id,
            'class_name', v_cls,
            'board', v_brd,
            'exam_name', v_exam_name,
            'chapters', to_jsonb(v_ch_arr),
            'sub_topics', to_jsonb(v_sub_arr),
            'question_count', p_question_count,
            'matching_pool_count', v_pool_cnt,
            'updated_at', v_now
        )
    );
END;
$$;

CREATE OR REPLACE FUNCTION public.admin_delete_exam_config(p_token TEXT, p_exam_config_id INTEGER)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, private_portal
AS $$
DECLARE
    v_sid TEXT;
    v_affected_students TEXT[];
    v_ec public.exam_configs;
    v_chapters TEXT[] := ARRAY[]::TEXT[];
    v_subs TEXT[] := ARRAY[]::TEXT[];
    v_deleted_q INTEGER := 0;
BEGIN
    PERFORM private_portal._require_admin(p_token);
    PERFORM private_portal._backfill_submitted_results_json();

    SELECT * INTO v_ec
    FROM public.exam_configs
    WHERE id = p_exam_config_id;

    SELECT COALESCE(array_agg(DISTINCT student_id), ARRAY[]::TEXT[])
    INTO v_affected_students
    FROM public.student_exams
    WHERE exam_config_id = p_exam_config_id;

    DELETE FROM public.exam_configs WHERE id = p_exam_config_id;

    IF v_ec.id IS NOT NULL THEN
        SELECT COALESCE(array_agg(lower(trim(value))), ARRAY[]::TEXT[])
        INTO v_chapters
        FROM jsonb_array_elements_text(COALESCE(NULLIF(v_ec.chapters_json, '')::jsonb, '[]'::jsonb));

        SELECT COALESCE(array_agg(lower(trim(value))), ARRAY[]::TEXT[])
        INTO v_subs
        FROM jsonb_array_elements_text(COALESCE(NULLIF(v_ec.sub_topics_json, '')::jsonb, '[]'::jsonb));

        DELETE FROM public.questions
        WHERE lower(trim(class_name)) = lower(trim(v_ec.class_name))
          AND lower(trim(board)) = lower(trim(v_ec.board))
          AND (cardinality(v_chapters) = 0 OR lower(trim(chapter)) = ANY(v_chapters))
          AND (cardinality(v_subs) = 0 OR lower(trim(sub_topic)) = ANY(v_subs));
        GET DIAGNOSTICS v_deleted_q = ROW_COUNT;

        IF (SELECT COUNT(*) FROM public.questions) = 0 THEN
            PERFORM setval(pg_get_serial_sequence('public.questions', 'id'), 1, FALSE);
        END IF;
    END IF;

    FOREACH v_sid IN ARRAY v_affected_students LOOP
        PERFORM private_portal._sync_student_exam_flag(v_sid);
    END LOOP;

    RETURN jsonb_build_object('ok', TRUE, 'deleted_questions', v_deleted_q);
END;
$$;

CREATE OR REPLACE FUNCTION public.admin_list_questions(p_token TEXT)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, private_portal
AS $$
DECLARE
    v_questions JSONB := '[]'::jsonb;
    v_active_cnt INTEGER := 0;
BEGIN
    PERFORM private_portal._require_admin(p_token);

    SELECT COALESCE(jsonb_agg(
        jsonb_build_object(
            'id', q.id,
            'question_text', q.question_text,
            'option_a', q.option_a,
            'option_b', q.option_b,
            'option_c', q.option_c,
            'option_d', q.option_d,
            'correct_option', q.correct_option,
            'class_name', q.class_name,
            'board', q.board,
            'chapter', q.chapter,
            'sub_topic', q.sub_topic,
            'is_active', (COALESCE(q.is_active, 0) = 1)
        )
        ORDER BY q.class_name ASC, q.board ASC, q.chapter ASC, q.sub_topic ASC, q.id ASC
    ), '[]'::jsonb)
    INTO v_questions
    FROM public.questions q;

    SELECT COUNT(*) INTO v_active_cnt FROM public.questions WHERE is_active = 1;

    RETURN jsonb_build_object('questions', v_questions, 'active_count', v_active_cnt);
END;
$$;

CREATE OR REPLACE FUNCTION public.admin_upload_questions(
    p_token TEXT, p_questions JSONB, p_replace_existing BOOLEAN DEFAULT FALSE
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, private_portal
AS $$
DECLARE
    v_now TEXT := private_portal._utc_iso(clock_timestamp());
    v_max_order INTEGER := 0;
    v_imported INTEGER := 0;
    v_skipped INTEGER := 0;
    v_item JSONB;
    v_cls TEXT;
    v_brd TEXT;
    v_ch TEXT;
    v_sub TEXT;
    v_q TEXT;
    v_a TEXT;
    v_b TEXT;
    v_c TEXT;
    v_d TEXT;
    v_ans TEXT;
    v_idx INTEGER := 0;
BEGIN
    PERFORM private_portal._require_admin(p_token);

    IF p_questions IS NULL OR jsonb_typeof(p_questions) <> 'array' OR jsonb_array_length(p_questions) = 0 THEN
        RAISE EXCEPTION 'No valid questions provided.' USING ERRCODE = 'P0001';
    END IF;

    IF COALESCE(p_replace_existing, FALSE) THEN
        PERFORM private_portal._backfill_submitted_results_json();
        DELETE FROM public.questions;
        PERFORM setval(pg_get_serial_sequence('public.questions', 'id'), 1, FALSE);
    END IF;

    SELECT COALESCE(MAX(display_order), 0) INTO v_max_order FROM public.questions;

    FOR v_item IN SELECT value FROM jsonb_array_elements(p_questions) LOOP
        v_idx := v_idx + 1;
        v_cls := trim(COALESCE(v_item->>'class_name', ''));
        v_brd := trim(COALESCE(v_item->>'board', ''));
        v_ch := trim(COALESCE(v_item->>'chapter', ''));
        v_sub := trim(COALESCE(v_item->>'sub_topic', ''));
        v_q := trim(COALESCE(v_item->>'question_text', ''));
        v_a := trim(COALESCE(v_item->>'option_a', ''));
        v_b := trim(COALESCE(v_item->>'option_b', ''));
        v_c := trim(COALESCE(v_item->>'option_c', ''));
        v_d := trim(COALESCE(v_item->>'option_d', ''));
        v_ans := upper(trim(COALESCE(v_item->>'correct_option', '')));

        IF v_cls = '' OR v_brd = '' OR v_ch = '' OR v_sub = '' OR v_q = ''
           OR v_a = '' OR v_b = '' OR v_c = '' OR v_d = ''
           OR v_ans NOT IN ('A', 'B', 'C', 'D') THEN
            v_skipped := v_skipped + 1;
            CONTINUE;
        END IF;

        INSERT INTO public.questions (
            question_text, option_a, option_b, option_c, option_d,
            correct_option, class_name, board, chapter, sub_topic,
            display_order, is_active, created_at
        )
        VALUES (
            v_q, v_a, v_b, v_c, v_d, v_ans,
            v_cls, v_brd, v_ch, v_sub,
            v_max_order + v_idx, 1, v_now
        );
        v_imported := v_imported + 1;
    END LOOP;

    RETURN jsonb_build_object(
        'ok', TRUE,
        'imported_count', v_imported,
        'skipped_count', v_skipped,
        'replace_existing', COALESCE(p_replace_existing, FALSE)
    );
END;
$$;

CREATE OR REPLACE FUNCTION public.admin_update_question(
    p_token TEXT,
    p_question_id INTEGER,
    p_question_text TEXT,
    p_option_a TEXT,
    p_option_b TEXT,
    p_option_c TEXT,
    p_option_d TEXT,
    p_correct_option TEXT,
    p_class_name TEXT,
    p_board TEXT,
    p_chapter TEXT,
    p_sub_topic TEXT,
    p_is_active BOOLEAN
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, private_portal
AS $$
DECLARE
    v_ans TEXT := upper(trim(COALESCE(p_correct_option, '')));
    v_cnt INTEGER := 0;
BEGIN
    PERFORM private_portal._require_admin(p_token);

    IF trim(COALESCE(p_class_name, '')) = ''
       OR trim(COALESCE(p_board, '')) = ''
       OR trim(COALESCE(p_chapter, '')) = ''
       OR trim(COALESCE(p_sub_topic, '')) = ''
       OR trim(COALESCE(p_question_text, '')) = ''
       OR trim(COALESCE(p_option_a, '')) = ''
       OR trim(COALESCE(p_option_b, '')) = ''
       OR trim(COALESCE(p_option_c, '')) = ''
       OR trim(COALESCE(p_option_d, '')) = ''
       OR v_ans NOT IN ('A', 'B', 'C', 'D') THEN
        RAISE EXCEPTION 'All fields (Class, Board, Chapter, Sub Topic, Question, Options A-D, Correct Answer A-D) are required.' USING ERRCODE = 'P0001';
    END IF;

    UPDATE public.questions
    SET question_text = trim(p_question_text),
        option_a = trim(p_option_a),
        option_b = trim(p_option_b),
        option_c = trim(p_option_c),
        option_d = trim(p_option_d),
        correct_option = v_ans,
        class_name = trim(p_class_name),
        board = trim(p_board),
        chapter = trim(p_chapter),
        sub_topic = trim(p_sub_topic),
        is_active = CASE WHEN COALESCE(p_is_active, TRUE) THEN 1 ELSE 0 END
    WHERE id = p_question_id;

    GET DIAGNOSTICS v_cnt = ROW_COUNT;
    IF v_cnt = 0 THEN
        RAISE EXCEPTION 'Question not found.' USING ERRCODE = 'P0001';
    END IF;

    RETURN jsonb_build_object('ok', TRUE);
END;
$$;

CREATE OR REPLACE FUNCTION public.admin_delete_question(p_token TEXT, p_question_id INTEGER)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, private_portal
AS $$
BEGIN
    PERFORM private_portal._require_admin(p_token);
    PERFORM private_portal._backfill_submitted_results_json();

    DELETE FROM public.questions WHERE id = p_question_id;

    IF (SELECT COUNT(*) FROM public.questions) = 0 THEN
        PERFORM setval(pg_get_serial_sequence('public.questions', 'id'), 1, FALSE);
    END IF;

    RETURN jsonb_build_object('ok', TRUE);
END;
$$;

CREATE OR REPLACE FUNCTION public.admin_clear_questions(p_token TEXT)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, private_portal
AS $$
DECLARE
    v_deleted INTEGER := 0;
BEGIN
    PERFORM private_portal._require_admin(p_token);
    PERFORM private_portal._backfill_submitted_results_json();

    DELETE FROM public.questions;
    GET DIAGNOSTICS v_deleted = ROW_COUNT;

    PERFORM setval(pg_get_serial_sequence('public.questions', 'id'), 1, FALSE);

    RETURN jsonb_build_object(
        'ok', TRUE,
        'deleted', v_deleted,
        'deactivated_referenced', 0
    );
END;
$$;

-- ===========================================================================
-- 5. RPC PERMISSIONS
-- ===========================================================================

REVOKE ALL ON FUNCTION
    public.get_portal_config(),
    public.student_login(TEXT, TEXT),
    public.admin_login(TEXT),
    public.portal_logout(TEXT),
    public.get_student_session(TEXT),
    public.accept_guidelines_and_start(TEXT, BOOLEAN, INTEGER),
    public.save_exam_answer(TEXT, INTEGER, TEXT),
    public.record_exam_violation(TEXT, TEXT),
    public.get_exam_status(TEXT),
    public.submit_exam(TEXT, TEXT),
    public.get_student_result(TEXT, INTEGER),
    public.admin_get_session(TEXT),
    public.admin_update_passcode(TEXT, TEXT),
    public.admin_get_dashboard(TEXT),
    public.admin_get_attempt_detail(TEXT, INTEGER),
    public.admin_get_student_history(TEXT, TEXT),
    public.admin_reset_attempt(TEXT, INTEGER),
    public.admin_list_students(TEXT),
    public.admin_create_student(TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT),
    public.admin_delete_student(TEXT, TEXT),
    public.admin_toggle_student_status(TEXT, TEXT, BOOLEAN),
    public.admin_toggle_student_exam(TEXT, TEXT, INTEGER, BOOLEAN),
    public.admin_bulk_toggle_exams(TEXT, TEXT[], INTEGER, BOOLEAN),
    public.admin_get_exam_configs(TEXT),
    public.admin_upsert_exam_config(TEXT, INTEGER, TEXT, TEXT, TEXT, TEXT[], TEXT[], INTEGER),
    public.admin_delete_exam_config(TEXT, INTEGER),
    public.admin_list_questions(TEXT),
    public.admin_upload_questions(TEXT, JSONB, BOOLEAN),
    public.admin_update_question(TEXT, INTEGER, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, BOOLEAN),
    public.admin_delete_question(TEXT, INTEGER),
    public.admin_clear_questions(TEXT)
FROM PUBLIC;

GRANT EXECUTE ON FUNCTION
    public.get_portal_config(),
    public.student_login(TEXT, TEXT),
    public.admin_login(TEXT),
    public.portal_logout(TEXT),
    public.get_student_session(TEXT),
    public.accept_guidelines_and_start(TEXT, BOOLEAN, INTEGER),
    public.save_exam_answer(TEXT, INTEGER, TEXT),
    public.record_exam_violation(TEXT, TEXT),
    public.get_exam_status(TEXT),
    public.submit_exam(TEXT, TEXT),
    public.get_student_result(TEXT, INTEGER),
    public.admin_get_session(TEXT),
    public.admin_update_passcode(TEXT, TEXT),
    public.admin_get_dashboard(TEXT),
    public.admin_get_attempt_detail(TEXT, INTEGER),
    public.admin_get_student_history(TEXT, TEXT),
    public.admin_reset_attempt(TEXT, INTEGER),
    public.admin_list_students(TEXT),
    public.admin_create_student(TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT),
    public.admin_delete_student(TEXT, TEXT),
    public.admin_toggle_student_status(TEXT, TEXT, BOOLEAN),
    public.admin_toggle_student_exam(TEXT, TEXT, INTEGER, BOOLEAN),
    public.admin_bulk_toggle_exams(TEXT, TEXT[], INTEGER, BOOLEAN),
    public.admin_get_exam_configs(TEXT),
    public.admin_upsert_exam_config(TEXT, INTEGER, TEXT, TEXT, TEXT, TEXT[], TEXT[], INTEGER),
    public.admin_delete_exam_config(TEXT, INTEGER),
    public.admin_list_questions(TEXT),
    public.admin_upload_questions(TEXT, JSONB, BOOLEAN),
    public.admin_update_question(TEXT, INTEGER, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, BOOLEAN),
    public.admin_delete_question(TEXT, INTEGER),
    public.admin_clear_questions(TEXT)
TO anon, authenticated;

-- Refresh PostgREST schema cache so all new RPCs are immediately callable
NOTIFY pgrst, 'reload schema';
