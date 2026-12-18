/// Attendance timing rules, mirrored from the backend
/// (`src/modules/attendance/attendance-policy.ts`). The server enforces them;
/// the app uses them to disable actions and explain why.
///
/// All times are India Standard Time regardless of the device timezone.
///
/// With an approved early check-in (6:00–8:30) the day starts earlier:
/// check-in also opens at that time for 30 minutes, and the 8 h 30 min day,
/// the check-out window and the overtime window move with it. The app learns
/// today's start from the server (setTodayShift) and every "today" helper
/// below uses it.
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

  /// Length of the early check-in window and of the windows around the end.
  static const int earlyWindowMinutes = 30;
  static const int checkOutGraceMinutes = 15;

  static String? _shiftDay;
  static int? _shiftStart;

  /// Records today's start from the server: an approved early start, or
  /// null for the regular 9:00 day.
  static void setTodayShift(DateTime now, int? startMinutes) {
    _shiftDay = _istDay(now);
    _shiftStart = startMinutes;
  }

  /// Today's approved early start, or null (also on any other day).
  static int? earlyStartOn(DateTime now) =>
      _shiftDay == _istDay(now) ? _shiftStart : null;

  /// Today's regular hours in minutes since IST midnight.
  static int shiftStartOn(DateTime now) => earlyStartOn(now) ?? workdayStartMinutes;
  static int shiftEndOn(DateTime now) => shiftStartOn(now) + requiredDailyMinutes;

  /// Last minute to check out without overtime (end + 15 min).
  static int checkOutByOn(DateTime now) => shiftEndOn(now) + checkOutGraceMinutes;

  /// Overtime can be applied for from 15 minutes before the end to 15 after.
  static int overtimeApplyFromOn(DateTime now) => shiftEndOn(now) - checkOutGraceMinutes;

  static String _istDay(DateTime instant) {
    final ist = instant.toUtc().add(_istOffset);
    return '${ist.year}-${ist.month}-${ist.day}';
  }

  static int minutesOfDayIst(DateTime instant) {
    final ist = instant.toUtc().add(_istOffset);
    return ist.hour * 60 + ist.minute;
  }

  /// Today's check-in windows, with the early one first when approved.
  static List<({int start, int end})> windowsOn(DateTime now) {
    final early = earlyStartOn(now);
    return [
      if (early != null) (start: early, end: early + earlyWindowMinutes),
      ...checkInWindows,
    ];
  }

  static String windowsTextOn(DateTime now) {
    final early = earlyStartOn(now);
    if (early == null) return checkInWindowsText;
    return '${clockLabel(early)}–${clockLabel(early + earlyWindowMinutes)}, '
        '$checkInWindowsText';
  }

  static bool isCheckInOpen(DateTime now) {
    final minute = minutesOfDayIst(now);
    return windowsOn(now).any((w) => minute >= w.start && minute <= w.end);
  }

  /// Label of the next window opening today, e.g. `1:30 PM`, or null when
  /// there is no further window today.
  static String? nextCheckInOpening(DateTime now) {
    final minute = minutesOfDayIst(now);
    for (final window in windowsOn(now)) {
      if (window.start > minute) return clockLabel(window.start);
    }
    return null;
  }

  /// User-facing reason check-in is unavailable right now.
  static String checkInClosedMessage(DateTime now) {
    final next = nextCheckInOpening(now);
    final text = windowsTextOn(now);
    return next == null
        ? 'Check-in is closed for today. Check-in is open $text.'
        : 'Check-in is closed. It opens again at $next '
              '(check-in is open $text).';
  }

  /// End of regular hours (17:30, or 8 h 30 min after [shiftStart]) on the
  /// IST calendar day of [day], as a local DateTime.
  static DateTime workdayEndOn(DateTime day, [int? shiftStart]) =>
      atIstMinutes(day, (shiftStart ?? workdayStartMinutes) + requiredDailyMinutes);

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
