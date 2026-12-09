/// Attendance timing rules, mirrored from the backend
/// (`src/modules/attendance/attendance-policy.ts`). The server enforces them;
/// the app uses them to disable actions and explain why.
///
/// All times are India Standard Time regardless of the device timezone.
abstract final class AttendanceTiming {
  static const Duration _istOffset = Duration(hours: 5, minutes: 30);

  /// Check-in windows in minutes since IST midnight (inclusive).
  static const List<({int start, int end})> checkInWindows = [
    (start: 9 * 60, end: 9 * 60 + 30), // 9:00 – 9:30 AM
    (start: 13 * 60 + 30, end: 14 * 60 + 15), // 1:30 – 2:15 PM
  ];

  static const int workdayStartMinutes = 9 * 60;
  static const int workdayEndMinutes = 17 * 60 + 30;
  static const int requiredDailyMinutes = workdayEndMinutes - workdayStartMinutes;

  static const String checkInWindowsText = '9:00–9:30 AM and 1:30–2:15 PM';

  static int minutesOfDayIst(DateTime instant) {
    final ist = instant.toUtc().add(_istOffset);
    return ist.hour * 60 + ist.minute;
  }

  static bool isCheckInOpen(DateTime now) {
    final minute = minutesOfDayIst(now);
    return checkInWindows.any((w) => minute >= w.start && minute <= w.end);
  }

  /// Label of the next window opening today, e.g. `1:30 PM`, or null when
  /// there is no further window today.
  static String? nextCheckInOpening(DateTime now) {
    final minute = minutesOfDayIst(now);
    for (final window in checkInWindows) {
      if (window.start > minute) return clockLabel(window.start);
    }
    return null;
  }

  /// User-facing reason check-in is unavailable right now.
  static String checkInClosedMessage(DateTime now) {
    final next = nextCheckInOpening(now);
    return next == null
        ? 'Check-in is closed for today. Check-in is open $checkInWindowsText.'
        : 'Check-in is closed. It opens again at $next '
              '(check-in is open $checkInWindowsText).';
  }

  /// 17:30 IST on the IST calendar day of [day], as a local DateTime.
  static DateTime workdayEndOn(DateTime day) => atIstMinutes(day, workdayEndMinutes);

  static DateTime atIstMinutes(DateTime day, int minutes) {
    final ist = day.toUtc().add(_istOffset);
    final midnightUtc = DateTime.utc(ist.year, ist.month, ist.day).subtract(_istOffset);
    return midnightUtc.add(Duration(minutes: minutes)).toLocal();
  }

  static String clockLabel(int minutes) {
    final hours24 = minutes ~/ 60;
    final mins = minutes % 60;
    final suffix = hours24 >= 12 ? 'PM' : 'AM';
    final hours12 = hours24 % 12 == 0 ? 12 : hours24 % 12;
    return '$hours12:${mins.toString().padLeft(2, '0')} $suffix';
  }

  /// `HH:mm` for the API.
  static String hhmm(int minutes) =>
      '${(minutes ~/ 60).toString().padLeft(2, '0')}:'
      '${(minutes % 60).toString().padLeft(2, '0')}';
}
