import 'dart:ui';
import 'package:flutter/material.dart';
import '../models/rp_models.dart';

/// Crystal Glass / Frosted Glass / Transparent Glassmorphism icon container
/// for the Residential Complexes system.
/// Keeps icons in elegant neutral gray by default while supporting active
/// Navy/Gold identity accents when highlighted.
class RpCrystalIcon extends StatelessWidget {
  const RpCrystalIcon({
    super.key,
    required this.icon,
    this.size = 16.0,
    this.boxSize = 32,
    this.borderRadius = 10,
    this.isActive = false,
    this.onDarkBackground = false,
    this.padding,
  });

  final IconData icon;
  final double size;
  final double boxSize;
  final double borderRadius;
  final bool isActive;
  final bool onDarkBackground;
  final EdgeInsetsGeometry? padding;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark || onDarkBackground;
    final iconColor = isActive
        ? (isDark ? RpPalette.gold : RpPalette.navy)
        : (onDarkBackground ? RpPalette.iconOnDark : RpPalette.iconColor(context));

    final bgGradient = isActive
        ? [
            RpPalette.gold.withValues(alpha: isDark ? 0.26 : 0.22),
            RpPalette.gold.withValues(alpha: isDark ? 0.08 : 0.06),
          ]
        : isDark
            ? [
                Colors.white.withValues(alpha: 0.16),
                Colors.white.withValues(alpha: 0.04),
              ]
            : [
                Colors.white.withValues(alpha: 0.88),
                RpPalette.pearl.withValues(alpha: 0.52),
              ];

    final borderColor = isActive
        ? RpPalette.gold.withValues(alpha: 0.62)
        : (isDark
            ? Colors.white.withValues(alpha: 0.22)
            : RpPalette.iconLight.withValues(alpha: 0.24));

    return ClipRRect(
      borderRadius: BorderRadius.circular(borderRadius),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 10, sigmaY: 10),
        child: Container(
          width: boxSize,
          height: boxSize,
          padding: padding,
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: bgGradient,
            ),
            borderRadius: BorderRadius.circular(borderRadius),
            border: Border.all(color: borderColor, width: 1),
            boxShadow: [
              BoxShadow(
                color: RpPalette.navy.withValues(alpha: isDark ? 0.24 : 0.07),
                blurRadius: 10,
                offset: const Offset(0, 3),
              ),
              BoxShadow(
                color: Colors.white.withValues(alpha: isDark ? 0.05 : 0.65),
                blurRadius: 2,
                offset: const Offset(0, -1),
              ),
            ],
          ),
          alignment: Alignment.center,
          child: Icon(icon, size: size, color: iconColor),
        ),
      ),
    );
  }
}

/// Shared Crystal Glass section header used across all Residential Projects screens.
class RpCrystalSectionHeader extends StatelessWidget {
  const RpCrystalSectionHeader({
    super.key,
    required this.title,
    required this.icon,
    this.subtitle,
    this.trailing,
    this.isActive = false,
    this.padding = const EdgeInsets.only(top: 18, bottom: 10),
  });

  final String title;
  final String? subtitle;
  final IconData icon;
  final Widget? trailing;
  final bool isActive;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Padding(
      padding: padding,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Icon(
            icon,
            size: 18,
            color: isActive ? RpPalette.gold : RpPalette.iconColor(context),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 15.5,
                    fontWeight: FontWeight.w800,
                    color: isDark ? RpPalette.pearl : RpPalette.navy,
                  ),
                ),
                if (subtitle != null && subtitle!.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    subtitle!,
                    style: TextStyle(
                      fontSize: 12,
                      color: RpPalette.iconColor(context),
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (trailing != null) ...[
            const SizedBox(width: 8),
            trailing!,
          ],
        ],
      ),
    );
  }
}

/// Uniform, responsive, non-truncating Crystal Glass Amenities Grid.
/// Supports both read-only display (Details) and interactive selection (Editor).
/// Each row uses [IntrinsicHeight] so cards in the same row match height while
/// expanding naturally for long Arabic names without clipping or ellipsis.
class RpAmenitiesGrid extends StatelessWidget {
  const RpAmenitiesGrid({
    super.key,
    required this.items,
    this.selectedNames = const <String>{},
    this.selectable = false,
    this.onToggle,
  });

  final List<RpAmenityItem> items;
  final Set<String> selectedNames;
  final bool selectable;
  final ValueChanged<String>? onToggle;

  @override
  Widget build(BuildContext context) {
    if (items.isEmpty) return const SizedBox.shrink();
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return LayoutBuilder(
      builder: (context, constraints) {
        final w = constraints.maxWidth;
        final cols = w >= 680 ? 4 : (w >= 340 ? 3 : 2);
        final rows = <Widget>[];

        for (var i = 0; i < items.length; i += cols) {
          final rowItems = items.sublist(
            i,
            (i + cols) > items.length ? items.length : (i + cols),
          );
          rows.add(
            Padding(
              padding: EdgeInsets.only(bottom: i + cols < items.length ? 8 : 0),
              child: IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (var c = 0; c < cols; c++) ...[
                      if (c > 0) const SizedBox(width: 8),
                      Expanded(
                        child: c < rowItems.length
                            ? _buildCard(context, rowItems[c], isDark)
                            : const SizedBox.shrink(),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          );
        }

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: rows,
        );
      },
    );
  }

  Widget _buildCard(BuildContext context, RpAmenityItem item, bool isDark) {
    final selected = selectable ? selectedNames.contains(item.name) : false;
    final bgColor = selected
        ? RpPalette.gold.withValues(alpha: isDark ? 0.16 : 0.12)
        : (isDark ? const Color(0xFF1E293B) : Colors.white);
    final borderColor = selected
        ? RpPalette.gold.withValues(alpha: 0.78)
        : (isDark
            ? Colors.white.withValues(alpha: 0.14)
            : RpPalette.iconLight.withValues(alpha: 0.22));
    final textColor = isDark ? RpPalette.pearl : RpPalette.navy;

    final card = Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: borderColor, width: selected ? 1.4 : 1),
        boxShadow: [
          BoxShadow(
            color: RpPalette.navy.withValues(alpha: isDark ? 0.18 : 0.04),
            blurRadius: 6,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        mainAxisSize: MainAxisSize.min,
        children: [
          RpCrystalIcon(
            icon: item.icon,
            boxSize: 36,
            borderRadius: 11,
            size: 19,
            isActive: selected,
          ),
          const SizedBox(height: 7),
          Text(
            item.name,
            textAlign: TextAlign.center,
            softWrap: true,
            style: TextStyle(
              fontSize: 12,
              height: 1.35,
              fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
              color: textColor,
            ),
          ),
        ],
      ),
    );

    if (!selectable || onToggle == null) return card;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () => onToggle!(item.name),
        child: card,
      ),
    );
  }
}

/// Frosted glass pill badge for overlays (Map, Media Count, Status).
class RpCrystalBadge extends StatelessWidget {
  const RpCrystalBadge({
    super.key,
    required this.label,
    this.icon,
    this.onTap,
    this.isHighlighted = false,
  });

  final String label;
  final IconData? icon;
  final VoidCallback? onTap;
  final bool isHighlighted;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final fg = isHighlighted
        ? (isDark ? RpPalette.gold : RpPalette.navy)
        : (isDark ? Colors.white : RpPalette.navy);
    final iconColor = isHighlighted
        ? RpPalette.navy
        : RpPalette.iconColor(context);

    final child = ClipRRect(
      borderRadius: BorderRadius.circular(20),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 10, sigmaY: 10),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          decoration: BoxDecoration(
            color: isHighlighted
                ? RpPalette.gold.withValues(alpha: 0.92)
                : (isDark
                    ? RpPalette.navy.withValues(alpha: 0.72)
                    : Colors.white.withValues(alpha: 0.86)),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: isHighlighted
                  ? RpPalette.gold
                  : Colors.white.withValues(alpha: isDark ? 0.22 : 0.65),
            ),
            boxShadow: [
              BoxShadow(
                color: RpPalette.navy.withValues(alpha: 0.10),
                blurRadius: 8,
                offset: const Offset(0, 2),
              ),
            ],
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[
                Icon(icon, size: 16, color: iconColor),
                const SizedBox(width: 5),
              ],
              Text(
                label,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: isHighlighted ? RpPalette.navy : fg,
                ),
              ),
            ],
          ),
        ),
      ),
    );

    if (onTap == null) return child;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: onTap,
        child: child,
      ),
    );
  }
}

class RpAmenityItem {
  final String name;
  final IconData icon;

  const RpAmenityItem(this.name, this.icon);
}

/// Standard Arabic amenities catalog for Residential Complexes (zero emojis).
class RpAmenityCatalog {
  static const List<RpAmenityItem> presets = [
    RpAmenityItem('صالة رياضية للنساء', Icons.fitness_center_outlined),
    RpAmenityItem('صالة رياضية للرجال', Icons.sports_gymnastics_outlined),
    RpAmenityItem('مسبح', Icons.pool_outlined),
    RpAmenityItem('مسبح نسائي', Icons.water_outlined),
    RpAmenityItem('حديقة', Icons.park_outlined),
    RpAmenityItem('ألعاب أطفال', Icons.toys_outlined),
    RpAmenityItem('حضانة', Icons.child_care_outlined),
    RpAmenityItem('مدرسة', Icons.school_outlined),
    RpAmenityItem('مركز صحي', Icons.local_hospital_outlined),
    RpAmenityItem('صيدلية', Icons.local_pharmacy_outlined),
    RpAmenityItem('جامع', Icons.mosque_outlined),
    RpAmenityItem('مصلى', Icons.auto_awesome_mosaic_outlined),
    RpAmenityItem('مركز صيانة', Icons.build_outlined),
    RpAmenityItem('صالون نسائي', Icons.content_cut_outlined),
    RpAmenityItem('صالون رجالي', Icons.face_retouching_natural_outlined),
    RpAmenityItem('استعلامات', Icons.support_agent_outlined),
    RpAmenityItem('أمن وحراسة', Icons.security_outlined),
    RpAmenityItem('كاميرات مراقبة', Icons.videocam_outlined),
    RpAmenityItem('مواقف سيارات', Icons.local_parking_outlined),
    RpAmenityItem('مصاعد', Icons.elevator_outlined),
    RpAmenityItem('مول تجاري', Icons.storefront_outlined),
    RpAmenityItem('مطاعم', Icons.restaurant_outlined),
    RpAmenityItem('مقاهٍ', Icons.local_cafe_outlined),
    RpAmenityItem('مساحات خضراء', Icons.eco_outlined),
    RpAmenityItem('مسارات للمشي', Icons.directions_walk_outlined),
    RpAmenityItem('مناطق ترفيه', Icons.celebration_outlined),
    RpAmenityItem('خدمات تنظيف', Icons.cleaning_services_outlined),
    RpAmenityItem('خدمة إنترنت', Icons.wifi_outlined),
    RpAmenityItem('كهرباء مستقرة', Icons.bolt_outlined),
  ];

  static const List<IconData> customIconChoices = [
    Icons.verified_outlined,
    Icons.apartment_outlined,
    Icons.local_convenience_store_outlined,
    Icons.ev_station_outlined,
    Icons.solar_power_outlined,
    Icons.water_drop_outlined,
    Icons.local_laundry_service_outlined,
    Icons.meeting_room_outlined,
  ];

  static IconData iconFor(String label) {
    final trimmed = label.trim();
    for (final p in presets) {
      if (p.name == trimmed) return p.icon;
    }
    final lower = trimmed.toLowerCase();
    if (lower.contains('أمن') ||
        lower.contains('حراسة') ||
        lower.contains('security') ||
        lower.contains('guard')) {
      return Icons.security_outlined;
    }
    if (lower.contains('كاميرا') ||
        lower.contains('مراقب') ||
        lower.contains('camera') ||
        lower.contains('cctv')) {
      return Icons.videocam_outlined;
    }
    if (lower.contains('مسبح') ||
        lower.contains('pool') ||
        lower.contains('swim')) {
      return Icons.pool_outlined;
    }
    if (lower.contains('رياض') ||
        lower.contains('جيم') ||
        lower.contains('gym') ||
        lower.contains('fitness')) {
      return Icons.fitness_center_outlined;
    }
    if (lower.contains('حديقة') ||
        lower.contains('خضراء') ||
        lower.contains('park') ||
        lower.contains('garden')) {
      return Icons.park_outlined;
    }
    if (lower.contains('مدرسة') || lower.contains('school')) {
      return Icons.school_outlined;
    }
    if (lower.contains('حضانة') ||
        lower.contains('أطفال') ||
        lower.contains('kids') ||
        lower.contains('child')) {
      return Icons.child_care_outlined;
    }
    if (lower.contains('صحي') ||
        lower.contains('عيادة') ||
        lower.contains('hospital') ||
        lower.contains('health') ||
        lower.contains('clinic')) {
      return Icons.local_hospital_outlined;
    }
    if (lower.contains('صيدلية') || lower.contains('pharmacy')) {
      return Icons.local_pharmacy_outlined;
    }
    if (lower.contains('جامع') ||
        lower.contains('مسجد') ||
        lower.contains('مصلى') ||
        lower.contains('mosque') ||
        lower.contains('prayer')) {
      return Icons.mosque_outlined;
    }
    if (lower.contains('موقف') ||
        lower.contains('مواقف') ||
        lower.contains('كراج') ||
        lower.contains('parking') ||
        lower.contains('garage')) {
      return Icons.local_parking_outlined;
    }
    if (lower.contains('مصعد') ||
        lower.contains('elevator') ||
        lower.contains('lift')) {
      return Icons.elevator_outlined;
    }
    if (lower.contains('كهرباء') ||
        lower.contains('مولد') ||
        lower.contains('طاقة') ||
        lower.contains('power') ||
        lower.contains('electric') ||
        lower.contains('generator')) {
      return Icons.bolt_outlined;
    }
    if (lower.contains('مول') ||
        lower.contains('تجاري') ||
        lower.contains('mall') ||
        lower.contains('shop') ||
        lower.contains('store')) {
      return Icons.storefront_outlined;
    }
    if (lower.contains('مطعم') || lower.contains('restaurant')) {
      return Icons.restaurant_outlined;
    }
    if (lower.contains('مقهى') ||
        lower.contains('كافيه') ||
        lower.contains('cafe') ||
        lower.contains('coffee')) {
      return Icons.local_cafe_outlined;
    }
    if (lower.contains('إنترنت') ||
        lower.contains('نت') ||
        lower.contains('wifi') ||
        lower.contains('internet')) {
      return Icons.wifi_outlined;
    }
    if (lower.contains('صيانة') ||
        lower.contains('maintenance') ||
        lower.contains('repair')) {
      return Icons.build_outlined;
    }
    if (lower.contains('نظافة') || lower.contains('clean')) {
      return Icons.cleaning_services_outlined;
    }
    if (lower.contains('صالون') || lower.contains('salon')) {
      return Icons.content_cut_outlined;
    }
    if (lower.contains('استعلام') || lower.contains('reception')) {
      return Icons.support_agent_outlined;
    }
    return Icons.check_circle_outline;
  }

  static String displayLabel(String raw) {
    final trimmed = raw.trim();
    final lower = trimmed.toLowerCase();
    switch (lower) {
      case 'security_24_7':
      case 'security':
        return 'أمن وحراسة 24/7';
      case 'mosque':
        return 'جامع';
      case 'parking':
        return 'مواقف سيارات';
      case 'kids_area':
        return 'منطقة ألعاب أطفال';
      case 'swimming_pool':
      case 'pool':
        return 'مسبح';
      case 'gym':
      case 'fitness':
        return 'نادي رياضي';
      case 'garden':
      case 'park':
        return 'حدائق ومساحات خضراء';
      case 'school':
        return 'مدرسة';
      case 'clinic':
      case 'health_center':
        return 'مركز صحي';
      case 'pharmacy':
        return 'صيدلية';
      case 'elevator':
        return 'مصاعد';
      case 'power_generator':
      case 'generator':
        return 'كهرباء مستمرة';
      case 'mall':
      case 'shopping_mall':
        return 'مول تجاري';
      case 'wifi':
      case 'internet':
        return 'إنترنت';
      case 'maintenance':
        return 'مركز صيانة';
      default:
        return trimmed;
    }
  }
}
