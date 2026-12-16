import 'package:flutter_test/flutter_test.dart';
import 'package:specterra_staff/core/utils/attendance_calc.dart';
import 'package:specterra_staff/data/models/models.dart';

/// Same shape as `GET /attendance`; the server makes the split.
AttendanceRecord day(String date, {int net = 0, int makesUp = 0}) =>
    AttendanceRecord.fromJson({
      'id': date,
      'date': '${date}T00:00:00.000Z',
      'status': 'PRESENT',
      'checkInTime': '${date}T04:30:00.000Z',
      'checkOutTime': '${date}T12:00:00.000Z',
      'workingMinutes': 450,
      'netOvertimeMinutes': net,
      'overtimeUsedForShortfall': makesUp,
    });

void main() {
  test('overtime is what is left after short hours are made up', () {
    final records = [
      day('2026-12-10', net: 90, makesUp: 60),
      day('2026-12-11', makesUp: 45),
      day('2026-12-12'),
    ];
    expect(records.first.overtimeHours(), 1.5);
    expect(records.first.copyWith(note: 'x').overtimeUsedForShortfall, 60);
    expect(AttendanceCalc.totalOvertimeHours(records), 1.5);
    expect(AttendanceSummary.fromRecords(records).overtimeHours, 1.5);
    // A day whose overtime only made up short hours is still listed.
    expect(AttendanceCalc.withOvertime(records).map((r) => r.id), [
      '2026-12-11',
      '2026-12-10',
    ]);
  });

  test('reads the split and planned finish of an overtime request', () {
    final entry = OvertimeEntry.fromJson({
      'id': 'ot-1',
      'date': '2026-12-10T00:00:00.000Z',
      'startTime': '17:30:00',
      'endTime': '20:00:00',
      'durationMinutes': 150,
      'status': 'PENDING',
      'overtimeUsedForShortfall': 60,
      'netOvertimeMinutes': 90,
    });
    expect(entry.endLabel, '8:00 PM');
    expect(entry.overtimeUsedForShortfall, 60);
    expect(entry.netOvertimeMinutes, 90);
  });

  test('reads when to check out, and tells automatic check-outs apart', () {
    AttendanceRecord parse(Map<String, dynamic> extra) =>
        AttendanceRecord.fromJson({
          'id': 'a-1',
          'date': '2026-12-16T00:00:00.000Z',
          'status': 'PRESENT',
          'checkInTime': '2026-12-16T03:30:00.000Z',
          ...extra,
        });
    final open = parse({
      'overtimeEndsAt': '2026-12-16T14:00:00.000Z',
      'checkOutBy': '2026-12-16T14:15:00.000Z',
    });
    expect(open.overtimeEndsAt, DateTime.utc(2026, 12, 16, 14));
    expect(open.copyWith().checkOutBy, DateTime.utc(2026, 12, 16, 14, 15));

    const regularEnd = '2026-12-16T12:00:00.000Z';
    expect(
      parse({'checkOutTime': regularEnd, 'checkOutLocationSource': 'DEVICE'})
          .isAutoCheckedOut,
      isFalse,
    );
    expect(
      parse({
        'checkOutTime': '2026-12-16T14:00:00.000Z',
        'checkOutLocationSource': 'LAST_KNOWN',
      }).isAutoCheckedOut,
      isTrue,
    );
  });
}
