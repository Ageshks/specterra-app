import 'package:flutter_test/flutter_test.dart';
import 'package:specterra_staff/core/attendance_policy.dart';

DateTime ist(int hour, int minute) =>
    DateTime.utc(2026, 12, 8, hour, minute).subtract(const Duration(hours: 5, minutes: 30));

void main() {
  test('check-in is open only 9:00–9:30 AM and 1:30–2:15 PM IST', () {
    expect(AttendanceTiming.isCheckInOpen(ist(8, 59)), isFalse);
    expect(AttendanceTiming.isCheckInOpen(ist(9, 0)), isTrue);
    expect(AttendanceTiming.isCheckInOpen(ist(9, 30)), isTrue);
    expect(AttendanceTiming.isCheckInOpen(ist(9, 31)), isFalse);
    expect(AttendanceTiming.isCheckInOpen(ist(13, 30)), isTrue);
    expect(AttendanceTiming.isCheckInOpen(ist(14, 15)), isTrue);
    expect(AttendanceTiming.isCheckInOpen(ist(14, 16)), isFalse);
  });

  test('names the next opening', () {
    expect(AttendanceTiming.nextCheckInOpening(ist(10, 0)), '1:30 PM');
    expect(AttendanceTiming.nextCheckInOpening(ist(15, 0)), isNull);
  });
}
