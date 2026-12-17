import 'package:material_ui/material_ui.dart';

/// A catalogue category managed by the admin. Main categories carry their
/// [subcategories]; services belong to a subcategory.
@immutable
class ServiceCategory {
  const ServiceCategory({
    required this.id,
    required this.name,
    this.imageUrl,
    this.directServices = 0,
    this.subcategories = const <ServiceCategory>[],
  });

  final String id;
  final String name;
  final String? imageUrl;

  /// Active services filed on this category itself, not on a subcategory.
  final int directServices;
  final List<ServiceCategory> subcategories;

  int get serviceCount => subcategories.fold(
    directServices,
    (total, subcategory) => total + subcategory.serviceCount,
  );

  IconData get icon => serviceIconFor(name);

  factory ServiceCategory.fromJson(Map<String, dynamic> json) {
    final count = json['_count'];
    final image = json['image']?.toString().trim() ?? '';
    final children = json['subcategories'];
    return ServiceCategory(
      id: json['id'].toString(),
      name: json['name'].toString(),
      imageUrl: image.startsWith('http') ? image : null,
      directServices: count is Map
          ? int.tryParse('${count['services']}') ?? 0
          : 0,
      subcategories: children is List
          ? children
                .whereType<Map<String, dynamic>>()
                .map(ServiceCategory.fromJson)
                .toList()
          : const <ServiceCategory>[],
    );
  }
}

/// Picks an icon from the words in a category or service name, since the
/// admin types these freely.
IconData serviceIconFor(String name) {
  final words = name.toLowerCase();
  bool has(String pattern) => RegExp(pattern).hasMatch(words);

  if (has(r'\bamc\b|annual|contract')) return Icons.workspace_premium_outlined;
  if (has('laborator|test|analysis|sampl')) return Icons.science_outlined;
  if (has('softener')) return Icons.opacity_outlined;
  if (has(r'\buv\b|ultraviolet')) return Icons.light_mode_outlined;
  if (has(r'\bro\b|purif|filter|membrane')) return Icons.filter_alt_outlined;
  if (has(r'treatment|plant|\bstp\b|\betp\b|\bwtp\b|sewage|waste')) {
    return Icons.water_damage_outlined;
  }
  if (has('electric|wiring|power')) return Icons.electrical_services_outlined;
  if (has('electronic|sensor|automation')) return Icons.memory_outlined;
  if (has('install|fitting')) return Icons.handyman_outlined;
  if (has('maint|repair|service')) return Icons.build_outlined;
  if (has('consult|advice')) return Icons.support_agent_outlined;
  if (has('visit|survey|inspect')) return Icons.location_on_outlined;
  if (has('clean')) return Icons.cleaning_services_outlined;
  if (has('pump|tank|pipe|plumb')) return Icons.plumbing_outlined;
  if (has('product|bacteria|chemical|powder')) {
    return Icons.inventory_2_outlined;
  }
  return Icons.water_drop_outlined;
}
