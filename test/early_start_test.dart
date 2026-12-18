import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:specterra_staff/core/attendance_policy.dart';
import 'package:specterra_staff/core/network/api_client.dart';
import 'package:specterra_staff/data/staff_repository.dart';
import 'package:specterra_staff/features/attendance/early_start_screen.dart';
import 'package:specterra_staff/state/app_controller.dart';

DateTime ist(int hour, int minute) => DateTime.utc(
  2026,
  12,
  21,
  hour,
  minute,
).subtract(const Duration(hours: 5, minutes: 30));

void main() {
  tearDown(() => AttendanceTiming.setTodayShift(ist(12, 0), null));

  test('an approved 7:00 start opens check-in and moves the day', () {
    AttendanceTiming.setTodayShift(ist(6, 0), 7 * 60);
    expect(AttendanceTiming.isCheckInOpen(ist(6, 59)), isFalse);
    expect(AttendanceTiming.isCheckInOpen(ist(7, 0)), isTrue);
    expect(AttendanceTiming.isCheckInOpen(ist(7, 30)), isTrue);
    expect(AttendanceTiming.isCheckInOpen(ist(7, 31)), isFalse);
    expect(AttendanceTiming.nextCheckInOpening(ist(7, 31)), '9:00 AM');
    expect(AttendanceTiming.shiftEndOn(ist(12, 0)), 15 * 60 + 30);
    expect(AttendanceTiming.checkOutByOn(ist(12, 0)), 15 * 60 + 45);
    // Only today: the next day is the regular one again.
    expect(
      AttendanceTiming.earlyStartOn(ist(12, 0).add(const Duration(days: 1))),
      isNull,
    );
  });

  test('without an early start the regular windows stay', () {
    AttendanceTiming.setTodayShift(ist(6, 0), null);
    expect(AttendanceTiming.isCheckInOpen(ist(7, 0)), isFalse);
    expect(AttendanceTiming.isCheckInOpen(ist(9, 0)), isTrue);
    expect(AttendanceTiming.shiftEndOn(ist(12, 0)), 17 * 60 + 30);
  });

  testWidgets('staff send a request with a date and start time', (
    tester,
  ) async {
    final posted = <Map<String, dynamic>>[];
    final controller = AppController(
      repository: StaffRepository(
        api: ApiClient(
          baseUrl: 'https://example.test/api/v1',
          httpClient: MockClient((request) async {
            if (request.method == 'POST') {
              posted.add(jsonDecode(request.body) as Map<String, dynamic>);
              return http.Response(
                jsonEncode({
                  'success': true,
                  'data': {
                    'id': 'r1',
                    'date': posted.last['date'],
                    'startTime': '08:00',
                    'status': 'PENDING',
                  },
                }),
                201,
              );
            }
            return http.Response(
              jsonEncode({'success': true, 'data': []}),
              200,
            );
          }),
        ),
      ),
    );
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      AppScope(
        controller: controller,
        child: const MaterialApp(home: EarlyStartScreen()),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('No early check-ins yet'), findsOneWidget);

    await tester.tap(find.text('Request early check-in'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Send request'));
    await tester.pumpAndSettle();
    expect(find.text('Choose the date.'), findsOneWidget);

    await tester.tap(find.text('Choose date'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Send request'));
    await tester.pumpAndSettle();
    expect(find.text('Choose your start time.'), findsOneWidget);

    // The picker opens at 7:00 AM; accept it.
    await tester.tap(find.text('Choose start time (before 9:00 AM)'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(find.text('Start at 7:00 AM'), findsOneWidget);
    expect(find.textContaining('ends at 3:30 PM'), findsOneWidget);
    expect(isEarlyStart(const TimeOfDay(hour: 8, minute: 59)), isTrue);
    expect(isEarlyStart(const TimeOfDay(hour: 9, minute: 0)), isFalse);
    await tester.tap(find.text('Send request'));
    await tester.pumpAndSettle();
    expect(posted.single['startTime'], '07:00');
    expect(posted.single['date'], isA<String>());
  });
}
