import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:specterra_staff/core/network/api_client.dart';
import 'package:specterra_staff/data/staff_repository.dart';
import 'package:specterra_staff/features/dashboard/office_tasks_screen.dart';
import 'package:specterra_staff/state/app_controller.dart';

void main() {
  testWidgets('a double tap starts a task without completing it', (
    tester,
  ) async {
    var status = 'STARTED';
    final sent = <String>[];
    Map<String, dynamic> task() => {
      'id': 't1',
      'title': 'File GST',
      'status': status,
    };
    final controller = AppController(
      repository: StaffRepository(
        api: ApiClient(
          baseUrl: 'https://example.test/api/v1',
          httpClient: MockClient((request) async {
            if (request.method == 'PATCH') {
              status = (jsonDecode(request.body) as Map)['status'] as String;
              sent.add(status);
              return http.Response(
                jsonEncode({'success': true, 'data': task()}),
                200,
              );
            }
            return http.Response(
              jsonEncode({
                'success': true,
                'data': [task()],
              }),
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
        child: const MaterialApp(home: OfficeTasksScreen()),
      ),
    );
    await tester.pumpAndSettle();

    final spot = tester.getCenter(find.text('Start task'));
    await tester.tapAt(spot);
    await tester.pumpAndSettle();
    await tester.tapAt(spot);
    await tester.pumpAndSettle();
    expect(sent, ['IN_PROGRESS']);
    expect(find.text('Mark as complete?'), findsOneWidget);

    await tester.tap(find.text('Not yet'));
    await tester.pumpAndSettle();
    expect(sent, ['IN_PROGRESS']);

    await tester.tap(find.text('Mark complete'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Yes, complete'));
    await tester.pumpAndSettle();
    expect(sent, ['IN_PROGRESS', 'COMPLETED']);
    expect(find.text('Mark complete'), findsNothing);
  });
}
