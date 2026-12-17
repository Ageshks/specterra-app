import 'package:material_ui/material_ui.dart';

import 'service_category.dart';

/// A service offering that a customer can book.
@immutable
class WaterService {
  const WaterService({
    required this.id,
    required this.name,
    required this.description,
    required this.icon,
    required this.price,
    required this.durationMinutes,
    this.categoryId = '',
    this.categoryName = '',
    this.mainCategoryId = '',
    this.mainCategoryName = '',
    this.imageUrl,
    this.isActive = true,
    this.isPopular = false,
    this.includes = const <String>[],
  });

  final String id;
  final String name;
  final String description;
  final IconData icon;
  final String? imageUrl;
  final int price;
  final int durationMinutes;

  /// The subcategory the service is filed under, and its main category. Both
  /// are the same when a service sits directly on a main category.
  final String categoryId;
  final String categoryName;
  final String mainCategoryId;
  final String mainCategoryName;
  final bool isActive;
  final bool isPopular;
  final List<String> includes;

  String get durationLabel {
    if (durationMinutes < 60) return '$durationMinutes min';
    final hours = durationMinutes ~/ 60;
    final minutes = durationMinutes % 60;
    return minutes == 0 ? '$hours hr' : '$hours hr $minutes min';
  }

  String get priceLabel => '₹${_formatPrice(price)}';

  static String _formatPrice(int value) {
    final parts = value.toString();
    final buffer = StringBuffer();
    for (var i = 0; i < parts.length; i++) {
      if (i > 0 && (parts.length - i) % 3 == 0) buffer.write(',');
      buffer.write(parts[i]);
    }
    return buffer.toString();
  }

  factory WaterService.fromJson(Map<String, dynamic> json) {
    String pick(List<String> keys, [String fallback = '']) {
      for (final key in keys) {
        final value = json[key];
        if (value != null && value.toString().trim().isNotEmpty) {
          return value.toString();
        }
      }
      return fallback;
    }

    int pickInt(List<String> keys, [int fallback = 0]) {
      for (final key in keys) {
        final value = json[key];
        if (value is int) return value;
        if (value is num) return value.round();
        if (value is String) {
          final parsed = double.tryParse(value.replaceAll(RegExp(r'[^0-9.]'), ''));
          if (parsed != null) return parsed.round();
        }
      }
      return fallback;
    }

    final rawCategory = json['category'];
    final category = rawCategory is Map ? rawCategory : const {};
    final parent = category['parent'] is Map ? category['parent'] as Map : category;
    final categoryId = (category['id'] ?? json['categoryId'] ?? '').toString();
    final categoryName = (category['name'] ?? '').toString();
    final name = pick(['name', 'title', 'serviceName'], 'Service');

    final rawIncludes = json['includes'] ?? json['features'];
    final includes = rawIncludes is List
        ? rawIncludes.map((e) => e.toString()).toList()
        : const <String>[];

    final rawImage = json['image'] ?? json['imageUrl'] ?? json['image_url'];
    final imageUrl = (rawImage is String && rawImage.trim().isNotEmpty) ? rawImage.trim() : null;

    return WaterService(
      id: pick(['id', '_id', 'serviceId', 'slug'], 'svc_unknown'),
      name: name,
      description: pick(['description', 'details', 'summary']),
      icon: serviceIconFor('$name $categoryName'),
      imageUrl: imageUrl,
      price: pickInt(['basePrice', 'base_price', 'price', 'amount', 'cost', 'rate']),
      durationMinutes: pickInt(['estimatedDuration', 'estimated_duration', 'durationMinutes', 'duration', 'durationMin'], 60),
      categoryId: categoryId,
      categoryName: categoryName,
      mainCategoryId: (parent['id'] ?? categoryId).toString(),
      mainCategoryName: (parent['name'] ?? categoryName).toString(),
      isActive: json['isActive'] == null ? true : json['isActive'] == true,
      isPopular: json['isPopular'] == true || json['popular'] == true,
      includes: includes,
    );
  }
}
