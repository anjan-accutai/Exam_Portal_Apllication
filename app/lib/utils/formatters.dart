import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

String formatLocalDt(String? isoStr) {
  if (isoStr == null || isoStr.trim().isEmpty) return '-';
  try {
    final dt = DateTime.parse(isoStr).toLocal();
    return DateFormat('dd MMM yyyy, hh:mm:ss a').format(dt);
  } catch (_) {
    return isoStr;
  }
}

String formatDuration(int? seconds) {
  if (seconds == null) return '-';
  final safe = seconds < 0 ? 0 : seconds;
  final mins = safe ~/ 60;
  final secs = safe % 60;
  return '${mins}m ${secs.toString().padLeft(2, '0')}s';
}

String formatMMSS(int seconds) {
  final safe = seconds < 0 ? 0 : seconds;
  final mins = safe ~/ 60;
  final secs = safe % 60;
  return '${mins.toString().padLeft(2, '0')}:${secs.toString().padLeft(2, '0')}';
}

int compareNatural(String a, String b) {
  final reg = RegExp(r'(\d+|\D+)');
  final ma = reg.allMatches(a.toLowerCase()).map((m) => m.group(0)!).toList();
  final mb = reg.allMatches(b.toLowerCase()).map((m) => m.group(0)!).toList();
  final len = ma.length < mb.length ? ma.length : mb.length;
  for (var i = 0; i < len; i++) {
    final pa = ma[i];
    final pb = mb[i];
    final na = int.tryParse(pa);
    final nb = int.tryParse(pb);
    if (na != null && nb != null) {
      if (na != nb) return na.compareTo(nb);
    } else {
      final cmp = pa.compareTo(pb);
      if (cmp != 0) return cmp;
    }
  }
  return ma.length.compareTo(mb.length);
}

List<String> extractSortedClasses(Iterable<dynamic> items, [String Function(dynamic)? getter]) {
  final unique = <String>{};
  for (final item in items) {
    final raw = getter != null
        ? getter(item)
        : (item is Map ? (item['class_name']?.toString() ?? '') : '');
    final clean = raw.trim();
    if (clean.isNotEmpty) unique.add(clean);
  }
  final list = unique.toList()..sort(compareNatural);
  return list;
}

bool matchesNameOrId(Map<String, dynamic> item, String query) {
  final tokens = query
      .trim()
      .toLowerCase()
      .split(RegExp(r'\s+'))
      .where((t) => t.isNotEmpty)
      .toList();
  if (tokens.isEmpty) return true;
  final fullName = (item['name']?.toString() ?? '').toLowerCase();
  final studentId = (item['student_id']?.toString() ?? '').toLowerCase();
  return tokens.every((t) => fullName.contains(t) || studentId.contains(t));
}

bool matchesStudentQuery(Map<String, dynamic> item, String query) {
  final tokens = query
      .trim()
      .toLowerCase()
      .split(RegExp(r'\s+'))
      .where((t) => t.isNotEmpty)
      .toList();
  if (tokens.isEmpty) return true;
  final fullName = (item['name']?.toString() ?? '').toLowerCase();
  final studentId = (item['student_id']?.toString() ?? '').toLowerCase();
  final phone = (item['phone']?.toString() ?? '').toLowerCase();
  final email = (item['email']?.toString() ?? '').toLowerCase();
  return tokens.every(
    (t) =>
        fullName.contains(t) ||
        studentId.contains(t) ||
        phone.contains(t) ||
        email.contains(t),
  );
}

bool matchesStudentFilter(Map<String, dynamic> item, String nameQuery, String phoneQuery) {
  if (!matchesNameOrId(item, nameQuery)) return false;
  final cleanPhone = phoneQuery.trim().toLowerCase();
  if (cleanPhone.isNotEmpty) {
    final phoneDigits = cleanPhone.replaceAll(RegExp(r'\D'), '');
    final itemPhoneRaw = (item['phone']?.toString() ?? '').toLowerCase();
    final itemPhoneDigits = itemPhoneRaw.replaceAll(RegExp(r'\D'), '');
    if (phoneDigits.isNotEmpty) {
      if (!itemPhoneDigits.contains(phoneDigits)) return false;
    } else if (!itemPhoneRaw.contains(cleanPhone)) {
      return false;
    }
  }
  return true;
}

/// Auto-formats numeric input as DD/MM/YYYY, inserting '/' automatically.
class DobInputFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final isDeleting = newValue.text.length < oldValue.text.length;
    final rawDigits = newValue.text.replaceAll(RegExp(r'\D'), '');
    final digits = rawDigits.length > 8 ? rawDigits.substring(0, 8) : rawDigits;

    // Count how many digits appeared before the user's cursor in newValue.
    final selEnd = newValue.selection.end.clamp(0, newValue.text.length);
    final digitsBeforeCursor =
        newValue.text.substring(0, selEnd).replaceAll(RegExp(r'\D'), '').length;

    final buf = StringBuffer();
    for (var i = 0; i < digits.length; i++) {
      if (i == 2 || i == 4) {
        buf.write('/');
      }
      buf.write(digits[i]);
    }
    if (!isDeleting && (digits.length == 2 || digits.length == 4)) {
      buf.write('/');
    }
    final formatted = buf.toString();

    var cursor = 0;
    var seenDigits = 0;
    while (cursor < formatted.length && seenDigits < digitsBeforeCursor) {
      if (formatted[cursor] != '/') {
        seenDigits++;
      }
      cursor++;
    }
    if (!isDeleting &&
        cursor < formatted.length &&
        formatted[cursor] == '/' &&
        digitsBeforeCursor == seenDigits) {
      cursor++;
    }

    return TextEditingValue(
      text: formatted,
      selection: TextSelection.collapsed(offset: cursor.clamp(0, formatted.length)),
    );
  }
}

String formatDateAsDdMmYyyy(DateTime dt) {
  return '${dt.day.toString().padLeft(2, '0')}/${dt.month.toString().padLeft(2, '0')}/${dt.year.toString().padLeft(4, '0')}';
}

/// Parses DD/MM/YYYY into ISO YYYY-MM-DD for database storage/login, or null if invalid.
String? parseDobToIso(String? raw) {
  final clean = (raw ?? '').trim();
  final match = RegExp(r'^(\d{2})/(\d{2})/(\d{4})$').firstMatch(clean);
  if (match == null) return null;
  final day = int.parse(match.group(1)!);
  final month = int.parse(match.group(2)!);
  final year = int.parse(match.group(3)!);
  if (year < 1900 || month < 1 || month > 12 || day < 1 || day > 31) return null;
  final dt = DateTime(year, month, day);
  if (dt.year != year || dt.month != month || dt.day != day) return null;
  if (dt.isAfter(DateTime.now())) return null;
  return '${year.toString().padLeft(4, '0')}-${month.toString().padLeft(2, '0')}-${day.toString().padLeft(2, '0')}';
}

/// Parses strictly 8-digit DDMMYYYY (no spaces, '/', '.', or '-') into ISO YYYY-MM-DD.
String? parseCompactDobToIso(String? raw) {
  final clean = raw ?? '';
  final match = RegExp(r'^(\d{2})(\d{2})(\d{4})$').firstMatch(clean);
  if (match == null) return null;
  return parseDobToIso('${match.group(1)}/${match.group(2)}/${match.group(3)}');
}

/// Formats stored ISO YYYY-MM-DD DOB as DD/MM/YYYY for UI display.
String formatDobDisplay(String? raw) {
  final clean = (raw ?? '').trim();
  if (clean.isEmpty) return '-';
  final match = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$').firstMatch(clean);
  if (match != null) {
    return '${match.group(3)}/${match.group(2)}/${match.group(1)}';
  }
  return clean;
}
