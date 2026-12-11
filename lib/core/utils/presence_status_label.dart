import 'package:intl/intl.dart';

DateTime? parseLastSeenAt(dynamic unixValue, {dynamic value}) {
  final parsedUnix = num.tryParse(unixValue?.toString() ?? '');
  if (parsedUnix != null && parsedUnix > 0) {
    final milliseconds = parsedUnix > 99999999999
        ? parsedUnix.toInt()
        : (parsedUnix * 1000).round();
    return DateTime.fromMillisecondsSinceEpoch(milliseconds, isUtc: true);
  }
  if (value is DateTime) return value;
  final raw = value?.toString().trim() ?? '';
  if (raw.isEmpty) return null;
  return DateTime.tryParse(raw);
}

String presenceStatusLabel({
  required bool isOnline,
  DateTime? lastSeenAt,
  DateTime? now,
}) {
  if (isOnline) return 'online';
  if (lastSeenAt == null) return 'offline';

  final localNow = (now ?? DateTime.now()).toLocal();
  final localSeen = lastSeenAt.toLocal();
  final elapsed = localNow.difference(localSeen);
  if (elapsed.isNegative) return 'offline';

  final time = DateFormat.jm().format(localSeen).replaceAll('\u202f', ' ');
  final sameDay = localNow.year == localSeen.year &&
      localNow.month == localSeen.month &&
      localNow.day == localSeen.day;
  if (sameDay) return 'last seen at $time';
  if (elapsed.inDays < 7) {
    return 'last seen on ${DateFormat('EEE').format(localSeen)} at $time';
  }
  return 'last seen on ${DateFormat('MMM d, yyyy').format(localSeen)}';
}
