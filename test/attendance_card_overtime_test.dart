import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:specterra_staff/core/theme/app_theme.dart';
import 'package:specterra_staff/data/models/models.dart';
import 'package:specterra_staff/data/staff_repository.dart';
import 'package:specterra_staff/features/dashboard/attendance_card.dart';
import 'package:specterra_staff/state/app_controller.dart';

class _Repository extends StaffRepository {
  _Repository(this.entries);
  final List<OvertimeEntry> entries;

  @override
  Future<List<OvertimeEntry>> fetchOvertime() async => entries;
}

OvertimeEntry _request(String status, {String date = '2026-12-16'}) =>
    OvertimeEntry.fromJson({
      'id': '$date-$status',
      'date': '${date}T00:00:00.000Z',
      'startTime': '17:30:00',
      'endTime': '18:00:00',
      'durationMinutes': 30,
      'status': status,
      'netOvertimeMinutes': status == 'REJECTED' ? 0 : 29,
      'overtimeUsedForShortfall': status == 'REJECTED' ? 0 : 1,
    });

final _record = AttendanceRecord.fromJson({
  'id': 'a-1',
  'date': '2026-12-16T00:00:00.000Z',
  'status': 'HALF_DAY',
  'checkInTime': '2026-12-16T03:30:13.000Z',
  'checkOutTime': '2026-12-16T12:00:00.000Z',
  'workingMinutes': 509,
  'netOvertimeMinutes': 29,
  'overtimeUsedForShortfall': 1,
});

Future<void> _pump(WidgetTester tester, List<OvertimeEntry> entries) async {
  tester.view.physicalSize = const Size(360, 420);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final controller = AppController(repository: _Repository(entries));
  addTearDown(controller.dispose);
  // Other requests fail offline and are ignored by refresh().
  await tester.runAsync(controller.refresh);
  await tester.pumpWidget(
    AppScope(
      controller: controller,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: AppTheme.light,
        home: Scaffold(
          body: Padding(
            padding: const EdgeInsets.all(16),
            child: AttendanceCard(
              record: _record,
              now: DateTime.utc(2026, 12, 16, 12, 23),
            ),
          ),
        ),
      ),
    ),
  );
}

void main() {
  // The default test font is far wider than the real one.
  setUpAll(() async {
    final bytes = File('assets/fonts/PlusJakartaSans.ttf').readAsBytesSync();
    await (FontLoader('Plus Jakarta Sans')
          ..addFont(Future.value(ByteData.sublistView(bytes))))
        .load();
  });

  testWidgets('shows the full overtime figure, time and approval', (
    tester,
  ) async {
    await _pump(tester, [_request('APPROVED')]);

    // It used to wrap to "00h" because dividers took up whole columns.
    final figure = tester.renderObject<RenderBox>(find.text('00h 29m'));
    expect(
      figure.size.width,
      greaterThanOrEqualTo(figure.getMaxIntrinsicWidth(double.infinity)),
    );
    expect(find.text('Overtime 5:30 PM – 6:00 PM'), findsOneWidget);
    expect(find.text('Approved'), findsOneWidget);
    expect(
      find.text('00h 29m overtime, 00h 01m makes up short hours'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('shows nothing extra without overtime today', (tester) async {
    await _pump(tester, [_request('APPROVED', date: '2026-12-14')]);
    expect(find.textContaining('Overtime 5:30'), findsNothing);
  });

  testWidgets('a new request wins over a rejected one', (tester) async {
    await _pump(tester, [_request('REJECTED'), _request('PENDING')]);
    expect(find.text('Waiting for approval'), findsOneWidget);
    expect(find.text('Rejected'), findsNothing);
  });
}
