/// Display formatting for stored ISO calendar days and Karachi instants.
String readableDate(String isoDay, {bool includeWeekday = false}) {
  final date = DateTime.parse(isoDay);
  const months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];
  const weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
  final prefix = includeWeekday ? '${weekdays[date.weekday - 1]}, ' : '';
  return '$prefix${date.day} ${months[date.month - 1]} ${date.year}';
}

/// ISO calendar day at the app's fixed UTC+05:00 offset.
String karachiDay(DateTime instant) => instant
    .toUtc()
    .add(const Duration(hours: 5))
    .toIso8601String()
    .substring(0, 10);

/// Posting time at the app's fixed UTC+05:00 offset.
String postingTime(String utc) {
  final t = DateTime.parse(utc).toUtc().add(const Duration(hours: 5));
  return '${t.hour % 12 == 0 ? 12 : t.hour % 12}:${t.minute.toString().padLeft(2, '0')} ${t.hour < 12 ? 'AM' : 'PM'}';
}

/// Human-readable backup timestamp, independent of the host time zone.
String readableTimestamp(DateTime instant) =>
    '${readableDate(karachiDay(instant))} · ${postingTime(instant.toUtc().toIso8601String())}';
