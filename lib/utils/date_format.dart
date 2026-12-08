import 'package:intl/intl.dart';

final _dateFormat = DateFormat('MMM dd, yyyy - h:mm a');
final _dateFormatShort = DateFormat('MMM dd, yyyy');

String formatDate(String iso8601) {
  final dt = DateTime.tryParse(iso8601);
  if (dt == null) return 'Unknown date';
  return _dateFormat.format(dt);
}

String formatDateShort(String iso8601) {
  final dt = DateTime.tryParse(iso8601);
  if (dt == null) return 'Unknown date';
  return _dateFormatShort.format(dt);
}

/// Single source of truth for the overdue threshold (calendar days).
const int kOverdueDays = 14;

/// Calendar-day truncation: overdue math is by whole local days everywhere
/// (DB string compare, provider totals, and tiles) so all layers agree.
DateTime dateOnly(DateTime d) => DateTime(d.year, d.month, d.day);

/// Midnight at the start of the cutoff day: a receipt dated before this
/// instant (by calendar day) is overdue.
DateTime overdueCutoffDay({int days = kOverdueDays, DateTime? now}) =>
    dateOnly(now ?? DateTime.now()).subtract(Duration(days: days));

bool isOverdueIso(String iso8601, {int days = kOverdueDays}) {
  final dt = DateTime.tryParse(iso8601);
  if (dt == null) return false;
  return dateOnly(dt).isBefore(overdueCutoffDay(days: days));
}

/// Whole calendar days between [iso8601]'s day and today (never negative).
int calendarDaysAgoIso(String iso8601) {
  final dt = DateTime.tryParse(iso8601);
  if (dt == null) return 0;
  return dateOnly(
    DateTime.now(),
  ).difference(dateOnly(dt)).inDays.clamp(0, 100000);
}
