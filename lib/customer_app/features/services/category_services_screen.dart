import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_theme.dart';
import '../../data/models/water_service.dart';
import '../../state/app_state.dart';
import '../../widgets/feedback_views.dart';
import '../../widgets/filter_widgets.dart';
import '../../widgets/service_tile.dart';
import '../booking/booking_screen.dart';
import 'service_detail_screen.dart';

/// Services of one category, grouped by subcategory, each bookable from here.
class CategoryServicesScreen extends StatefulWidget {
  const CategoryServicesScreen({super.key, required this.categoryId});

  final String categoryId;

  @override
  State<CategoryServicesScreen> createState() => _CategoryServicesScreenState();
}

class _CategoryServicesScreenState extends State<CategoryServicesScreen> {
  String? _subcategoryId;

  void _open(Widget screen) => Navigator.of(
    context,
  ).push(MaterialPageRoute<void>(builder: (_) => screen));

  @override
  Widget build(BuildContext context) {
    final data = CustomerScope.of(context).data;
    final category = data.categories
        .where((item) => item.id == widget.categoryId)
        .firstOrNull;
    final services = data.services
        .where((service) => service.mainCategoryId == widget.categoryId)
        .toList();

    // Subcategories in the admin's order, then anything filed on the category
    // itself.
    final groups = <({String id, String name, List<WaterService> services})>[
      for (final sub in [...?category?.subcategories, ?category])
        (
          id: sub.id,
          name: sub.id == widget.categoryId ? 'Other services' : sub.name,
          services: services.where((s) => s.categoryId == sub.id).toList(),
        ),
    ].where((group) => group.services.isNotEmpty).toList();
    final visible = groups
        .where((g) => _subcategoryId == null || g.id == _subcategoryId)
        .toList();

    return Scaffold(
      appBar: AppBar(title: Text(category?.name ?? 'Services')),
      body: groups.isEmpty
          ? EmptyState(
              icon: Icons.grid_view_outlined,
              title: 'No services here yet',
              message: 'Please choose another category.',
              actionLabel: 'Go back',
              onAction: () => Navigator.of(context).maybePop(),
            )
          : Column(
              children: [
                if (groups.length > 1) ...[
                  const SizedBox(height: 12),
                  FilterPillRow(
                    labels: ['All', ...groups.map((group) => group.name)],
                    selectedIndex:
                        groups.indexWhere((g) => g.id == _subcategoryId) + 1,
                    onSelected: (index) => setState(
                      () => _subcategoryId = index == 0
                          ? null
                          : groups[index - 1].id,
                    ),
                  ),
                ],
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(
                      AppTheme.gutter,
                      4,
                      AppTheme.gutter,
                      28,
                    ),
                    children: [
                      for (final group in visible) ...[
                        Padding(
                          padding: const EdgeInsets.only(top: 16, bottom: 10),
                          child: Text(
                            group.name,
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                        ),
                        for (final service in group.services)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 10),
                            child: ServiceTile(
                              title: service.name,
                              subtitle: service.description,
                              icon: service.icon,
                              priceLabel:
                                  '${service.priceLabel} • ${service.durationLabel}',
                              onTap: () => _open(
                                ServiceDetailScreen(serviceId: service.id),
                              ),
                              trailing: FilledButton(
                                style: FilledButton.styleFrom(
                                  minimumSize: const Size(64, 40),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 14,
                                  ),
                                ),
                                onPressed: () => _open(
                                  BookingScreen(
                                    preselectedServiceId: service.id,
                                  ),
                                ),
                                child: const Text('Book'),
                              ),
                            ),
                          ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
    );
  }
}
