import 'package:flutter/material.dart';
import '../models/rp_models.dart';
import '../services/rp_service.dart';
import '../widgets/rp_crystal_theme.dart';
import '../widgets/rp_media_gallery.dart';
import 'rp_appointments_screens.dart';

/// Independent Residential Unit details screen showing swipeable unit photos,
/// complete architectural specs, description, features, and viewing request CTA.
class RpUnitDetailsScreen extends StatelessWidget {
  const RpUnitDetailsScreen({
    super.key,
    required this.project,
    required this.unit,
    required this.service,
    required this.fmtPrice,
    this.onRequestViewing,
  });

  final RpProject project;
  final RpUnit unit;
  final RpService service;
  final String Function(double) fmtPrice;
  final VoidCallback? onRequestViewing;

  void _handleRequestViewing(BuildContext context) {
    if (onRequestViewing != null) {
      onRequestViewing!();
      return;
    }
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => RpRequestAppointmentScreen(
          project: project,
          unit: unit,
          service: service,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark ? const Color(0xFF0F172A) : RpPalette.pearl;
    final cardBg = isDark ? const Color(0xFF1E293B) : Colors.white;
    final iconColor = RpPalette.iconColor(context);
    final unitTitle =
        '${RpLabels.unitType(unit.unitType)}${unit.unitNumber.isNotEmpty ? ' · ${unit.unitNumber}' : ''}';

    final specs = <({IconData icon, String label, String value})>[
      (
        icon: Icons.apartment_outlined,
        label: 'نوع الوحدة',
        value: RpLabels.unitType(unit.unitType),
      ),
      if (unit.grossArea > 0)
        (
          icon: Icons.square_foot_outlined,
          label: 'المساحة الإجمالية',
          value: '${unit.grossArea.toStringAsFixed(0)} م²',
        ),
      if (unit.netArea > 0)
        (
          icon: Icons.straighten_outlined,
          label: 'المساحة الصافية',
          value: '${unit.netArea.toStringAsFixed(0)} م²',
        ),
      (
        icon: Icons.bed_outlined,
        label: 'غرف النوم',
        value: '${unit.bedrooms}',
      ),
      (
        icon: Icons.bathtub_outlined,
        label: 'الحمامات',
        value: '${unit.bathrooms}',
      ),
      if (unit.livingRooms > 0)
        (
          icon: Icons.weekend_outlined,
          label: 'الصالات',
          value: '${unit.livingRooms}',
        ),
      if (unit.kitchens > 0)
        (
          icon: Icons.kitchen_outlined,
          label: 'المطابخ',
          value: '${unit.kitchens}',
        ),
      if (unit.buildingId.isNotEmpty)
        (
          icon: Icons.domain_outlined,
          label: 'المبنى',
          value: unit.buildingId,
        ),
      if (unit.floorId.isNotEmpty)
        (
          icon: Icons.layers_outlined,
          label: 'الطابق',
          value: unit.floorId,
        ),
    ];

    final features = <String>[
      if (unit.balcony) 'شرفة (بلكونة)',
      if (unit.parking) 'موقف سيارة خاص',
      if (unit.orientation.trim().isNotEmpty) 'الواجهة: ${unit.orientation}',
      if (unit.paymentPlan.trim().isNotEmpty) 'خطة الدفع: ${unit.paymentPlan}',
      if (unit.deliveryDate.trim().isNotEmpty) 'التسليم: ${unit.deliveryDate}',
    ];

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: bg,
        appBar: AppBar(
          title: Text(
            unitTitle,
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
          ),
        ),
        body: ListView(
          padding: const EdgeInsets.only(bottom: 24),
          children: [
            RpHeroGallery(
              images: unit.images,
              totalMediaCount: unit.images.length,
              isFavorite: false,
              showTopActions: false,
              onBack: () => Navigator.pop(context),
              onShare: () {},
              onToggleFavorite: () {},
              onOpenMap: () {},
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      RpCrystalBadge(label: RpLabels.unitStatus(unit.status)),
                      const Spacer(),
                      Text(
                        unit.price > 0
                            ? fmtPrice(unit.price)
                            : 'السعر عند الاستفسار',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                          color: isDark ? RpPalette.gold : RpPalette.navy,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    '${project.name} — $unitTitle',
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 14),
                  const Text(
                    'المواصفات والتفاصيل',
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 8),
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final cols = constraints.maxWidth >= 520 ? 3 : 2;
                      const spacing = 8.0;
                      final tileWidth =
                          (constraints.maxWidth - (cols - 1) * spacing) / cols;
                      return Wrap(
                        spacing: spacing,
                        runSpacing: spacing,
                        children: [
                          for (final s in specs)
                            SizedBox(
                              width: tileWidth,
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 10, vertical: 10),
                                decoration: BoxDecoration(
                                  color: cardBg,
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(
                                    color: iconColor.withValues(alpha: 0.14),
                                  ),
                                ),
                                child: Row(
                                  children: [
                                    Icon(s.icon, size: 17, color: iconColor),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            s.label,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              fontSize: 11,
                                              color: iconColor,
                                            ),
                                          ),
                                          const SizedBox(height: 2),
                                          Text(
                                            s.value,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                              fontSize: 12.5,
                                              fontWeight: FontWeight.w700,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                        ],
                      );
                    },
                  ),
                  if (unit.description.trim().isNotEmpty) ...[
                    const SizedBox(height: 16),
                    const Text(
                      'وصف الوحدة',
                      style:
                          TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 6),
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: cardBg,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: iconColor.withValues(alpha: 0.12),
                        ),
                      ),
                      child: Text(
                        unit.description.trim(),
                        style: const TextStyle(height: 1.5),
                      ),
                    ),
                  ],
                  if (features.isNotEmpty) ...[
                    const SizedBox(height: 16),
                    const Text(
                      'المميزات الإضافية',
                      style:
                          TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        for (final f in features)
                          Chip(
                            avatar: Icon(Icons.check_circle_outline,
                                size: 16, color: iconColor),
                            label: Text(f, style: const TextStyle(fontSize: 12)),
                          ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
        bottomNavigationBar: unit.status == 'available'
            ? SafeArea(
                top: false,
                child: Container(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 10),
                  decoration: BoxDecoration(
                    color: cardBg.withValues(alpha: 0.96),
                    border: Border(
                      top: BorderSide(color: iconColor.withValues(alpha: 0.12)),
                    ),
                  ),
                  child: SizedBox(
                    height: 44,
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor:
                            isDark ? Colors.white : RpPalette.navy,
                        side: BorderSide(
                          color: iconColor.withValues(alpha: 0.28),
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      onPressed: () => _handleRequestViewing(context),
                      icon: Icon(Icons.calendar_today_outlined,
                          size: 16, color: iconColor),
                      label: const Text(
                        'طلب موعد معاينة',
                        style: TextStyle(
                            fontWeight: FontWeight.w700, fontSize: 13.5),
                      ),
                    ),
                  ),
                ),
              )
            : null,
      ),
    );
  }
}
