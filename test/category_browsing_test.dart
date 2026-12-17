import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:specterra_staff/core/network/api_client.dart';
import 'package:specterra_staff/customer_app/data/models/water_service.dart';
import 'package:specterra_staff/customer_app/data/specterra_repository.dart';
import 'package:specterra_staff/customer_app/features/booking/booking_screen.dart';
import 'package:specterra_staff/customer_app/features/home/category_grid_section.dart';
import 'package:specterra_staff/customer_app/state/app_state.dart';

Map<String, dynamic> _service(String id, String name, Map<String, dynamic> cat) =>
    {
      'id': id,
      'name': name,
      'description': 'About $name',
      'basePrice': '500',
      'estimatedDuration': 60,
      'isActive': true,
      'categoryId': cat['id'],
      'category': cat,
    };

const _water = {'id': 'main', 'name': 'Water Treatment'};
final _services = [
  _service('s1', 'RO Check', {'id': 'ro', 'name': 'RO', 'parent': _water}),
  _service('s2', 'Softener Refill', {
    'id': 'soft',
    'name': 'Softener',
    'parent': _water,
  }),
];
final _tree = [
  {
    ..._water,
    '_count': {'services': 0},
    'subcategories': [
      {'id': 'ro', 'name': 'RO', '_count': {'services': 1}},
      {'id': 'soft', 'name': 'Softener', '_count': {'services': 1}},
    ],
  },
  {
    'id': 'empty',
    'name': 'Nothing Yet',
    '_count': {'services': 0},
    'subcategories': <dynamic>[],
  },
];

SpecterraRepository _repository(List<Uri> requests) => SpecterraRepository(
  api: ApiClient(
    baseUrl: 'http://example.com/api/v1',
    httpClient: MockClient((request) async {
      requests.add(request.url);
      final path = request.url.path;
      final data = path.endsWith('/service-categories/tree')
          ? _tree
          : path.endsWith('/services')
          ? _services
          : <dynamic>[];
      return http.Response(
        jsonEncode({'success': true, 'data': data}),
        200,
        headers: {'content-type': 'application/json'},
      );
    }),
  ),
);

void main() {
  test('reads the subcategory and its main category', () {
    final service = WaterService.fromJson(_services.first);
    expect(service.categoryName, 'RO');
    expect(service.mainCategoryId, 'main');
    expect(service.mainCategoryName, 'Water Treatment');
  });

  test('loads every page of services', () async {
    final pages = <String?>[];
    final repository = SpecterraRepository(
      api: ApiClient(
        baseUrl: 'http://example.com/api/v1',
        httpClient: MockClient((request) async {
          final page = request.url.queryParameters['page'];
          pages.add(page);
          final count = page == '1' ? 100 : 5;
          return http.Response(
            jsonEncode({
              'data': [
                for (var i = 0; i < count; i++)
                  _service('$page-$i', 'Service', const {'id': 'ro'}),
              ],
            }),
            200,
          );
        }),
      ),
    );
    expect(await repository.fetchServices(), hasLength(105));
    expect(pages, ['1', '2']);
  });

  testWidgets('dashboard category -> subcategory -> book', (tester) async {
    final controller = AppController(repository: _repository([]));
    addTearDown(controller.dispose);
    await tester.runAsync(controller.loadAll);
    await tester.pumpWidget(
      CustomerScope(
        controller: controller,
        child: const MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(child: CategoryGridSection()),
          ),
        ),
      ),
    );

    expect(find.text('Water Treatment'), findsOneWidget);
    expect(find.text('Nothing Yet'), findsNothing);

    await tester.tap(find.text('Water Treatment'));
    await tester.pumpAndSettle();
    expect(find.text('RO Check'), findsOneWidget);
    expect(find.text('Softener Refill'), findsOneWidget);

    await tester.tap(find.text('Softener').first);
    await tester.pumpAndSettle();
    expect(find.text('RO Check'), findsNothing);

    await tester.tap(find.text('Book'));
    await tester.pumpAndSettle();
    final booking = tester.widget<BookingScreen>(find.byType(BookingScreen));
    expect(booking.preselectedServiceId, 's2');
    expect(tester.takeException(), isNull);
  });
}
