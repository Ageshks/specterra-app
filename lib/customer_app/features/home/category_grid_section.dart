import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/app_theme.dart';
import '../../data/models/service_category.dart';
import '../../state/app_state.dart';
import '../../widgets/common_widgets.dart';
import '../../widgets/filter_widgets.dart';
import '../services/category_services_screen.dart';

/// Grid of service categories on the dashboard: tap one to pick a service.
class CategoryGridSection extends StatelessWidget {
  const CategoryGridSection({super.key});

  @override
  Widget build(BuildContext context) {
    final categories = CustomerScope.of(context).data.bookableCategories;
    if (categories.isEmpty) return const SizedBox.shrink();

    return Padding(
      padding: const EdgeInsets.only(top: 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SectionHeader(
            title: 'Book by Category',
            subtitle: 'Choose what you need help with',
          ),
          LayoutBuilder(
            builder: (context, constraints) => GridView.builder(
              shrinkWrap: true,
              padding: EdgeInsets.zero,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: categories.length,
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: constraints.maxWidth >= 560
                    ? 5
                    // Large font settings need wider cards to keep words whole.
                    : MediaQuery.textScalerOf(context).scale(10) > 13
                    ? 2
                    : 3,
                crossAxisSpacing: 10,
                mainAxisSpacing: 10,
                // Icon and padding, plus two lines that grow with font size.
                mainAxisExtent: 84 + MediaQuery.textScalerOf(context).scale(36),
              ),
              itemBuilder: (context, index) =>
                  _CategoryCard(category: categories[index]),
            ),
          ),
        ],
      ),
    );
  }
}

class _CategoryCard extends StatelessWidget {
  const _CategoryCard({required this.category});

  final ServiceCategory category;

  @override
  Widget build(BuildContext context) {
    final icon = IconTile(icon: category.icon, size: 48, iconSize: 24);
    return AppCard(
      radius: AppTheme.radiusMd,
      padding: const EdgeInsets.fromLTRB(6, 14, 6, 8),
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => CategoryServicesScreen(categoryId: category.id),
        ),
      ),
      child: SizedBox(
        width: double.infinity,
        child: Column(
          children: [
            if (category.imageUrl == null)
              icon
            else
              ClipRRect(
                borderRadius: BorderRadius.circular(14),
                child: Image.network(
                  category.imageUrl!,
                  width: 48,
                  height: 48,
                  fit: BoxFit.cover,
                  errorBuilder: (_, _, _) => icon,
                ),
              ),
            const SizedBox(height: 8),
            Expanded(
              child: Text(
                category.name,
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  height: 1.25,
                  fontWeight: FontWeight.w600,
                  color: AppColors.ink,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
