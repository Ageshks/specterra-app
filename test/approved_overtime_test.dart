import 'package:flutter_test/flutter_test.dart';
import 'package:specterra_staff/core/utils/attendance_calc.dart';
import 'package:specterra_staff/data/models/enums.dart';
import 'package:specterra_staff/data/models/models.dart';

OvertimeEntry entry(String date, double hours, String status) => OvertimeEntry(
  id: '$date-$status',
  date: DateTime.parse(date),
  hours: hours,
  status: status,
);

AttendanceRecord day(String date) => AttendanceRecord(
  id: 'att-$date',
  date: DateTime.parse(date),
  status: AttendanceStatus.checkedOut,
  // Server caps check-out at 17:30 IST, so time-based overtime is zero.
  checkIn: DateTime.parse('${date.substring(0, 10)}T03:30:00.000Z'),
  checkOut: DateTime.parse('${date.substring(0, 10)}T12:00:00.000Z'),
);

void main() {
  // Same shape as GET /overtime: date-only values at UTC midnight.
  final overtime = [
    entry('2026-12-10T00:00:00.000Z', 0.5, 'APPROVED'),
    entry('2026-12-10T00:00:00.000Z', 1, 'PENDING'),
    entry('2026-12-11T00:00:00.000Z', 2, 'REJECTED'),
    entry('2026-11-21T00:00:00.000Z', 1, 'APPROVED'),
  ];

  test('counts only approved overtime on the same day', () {
    expect(
      AttendanceCalc.approvedOvertimeHours(
        overtime,
        DateTime.parse('2026-12-10T00:00:00.000Z'),
      ),
      0.5,
    );
    expect(
      AttendanceCalc.approvedOvertimeHours(
        overtime,
        DateTime.parse('2026-12-11T00:00:00.000Z'),
      ),
      0,
    );
  });

  test('shows approved overtime although check-out is capped at 5:30', () {
    final records = [
      day('2026-12-10T00:00:00.000Z'),
      day('2026-12-11T00:00:00.000Z'),
      day('2026-11-21T00:00:00.000Z'),
    ];
    expect(records.first.overtimeHours(), 0);
    expect(AttendanceCalc.totalApprovedOvertimeHours(records, overtime), 1.5);
    expect(
      AttendanceCalc.withOvertime(records, overtime).map((r) => r.id),
      ['att-2026-12-10T00:00:00.000Z', 'att-2026-11-21T00:00:00.000Z'],
    );
  });

  test('monthly summary uses the approved overtime it is given', () {
    final summary = AttendanceSummary.fromRecords(
      [day('2026-12-10T00:00:00.000Z')],
      approvedOvertimeHours: 0.5,
    );
    expect(summary.overtimeHours, 0.5);
  });
}
