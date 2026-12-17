import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:specterra_staff/core/network/api_client.dart';
import 'package:specterra_staff/data/models/models.dart';
import 'package:specterra_staff/data/staff_repository.dart';

void main() {
  test('loads assigned office tasks and advances their status', () async {
    final requests = <http.Request>[];
    final repository = StaffRepository(
      api: ApiClient(
        baseUrl: 'https://example.test/api/v1',
        httpClient: MockClient((request) async {
          requests.add(request);
          if (request.url.path == '/api/v1/office-tasks' &&
              request.method == 'GET') {
            return http.Response(
              jsonEncode({
                'success': true,
                'data': [
                  {
                    'id': 'task-1',
                    'title': 'Prepare inventory report',
                    'status': 'STARTED',
                    'description': 'Count parts',
                    'assigneeId': 'user-2',
                    'assignee': {
                      'id': 'user-2',
                      'firstName': 'Asha',
                      'lastName': 'K',
                    },
                    'dueDate': '2026-12-10T00:00:00.000Z',
                    'createdBy': {'firstName': 'Ravi', 'lastName': 'Manager'},
                  },
                ],
              }),
              200,
            );
          }
          if (request.url.path == '/api/v1/office-tasks/task-1/status') {
            expect(request.method, 'PATCH');
            expect(jsonDecode(request.body), {'status': 'IN_PROGRESS'});
            return http.Response(
              jsonEncode({
                'success': true,
                'data': {
                  'id': 'task-1',
                  'title': 'Prepare inventory report',
                  'status': 'IN_PROGRESS',
                  'createdBy': {'firstName': 'Ravi', 'lastName': 'Manager'},
                },
              }),
              200,
            );
          }
          return http.Response('{}', 404);
        }),
      ),
    );

    final tasks = await repository.fetchOfficeTasks();

    expect(tasks, hasLength(1));
    expect(tasks.single.createdBy, 'Ravi Manager');
    expect(tasks.single.assigneeId, 'user-2');
    expect(tasks.single.assigneeName, 'Asha K');
    expect(tasks.single.nextStatus, 'IN_PROGRESS');
    final result = await repository.advanceOfficeTask(tasks.single);

    expect(result, isA<Success<OfficeTask>>());
    expect((result as Success<OfficeTask>).value.status, 'IN_PROGRESS');
    expect(requests.map((request) => request.method), ['GET', 'PATCH']);
  });
}
