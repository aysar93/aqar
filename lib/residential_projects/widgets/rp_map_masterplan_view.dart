import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:photo_view/photo_view.dart';
import 'package:url_launcher/url_launcher.dart';
import '../models/rp_models.dart';
import 'rp_crystal_theme.dart';

/// Interactive Map screen for a Residential Complex using real coordinates.
/// Never invents fake coordinates if latitude/longitude are unavailable.
class RpComplexMapScreen extends StatelessWidget {
  const RpComplexMapScreen({
    super.key,
    required this.project,
  });

  final RpProject project;

  bool get hasCoordinates =>
      project.latitude != null &&
      project.longitude != null &&
      project.latitude != 0 &&
      project.longitude != 0;

  Future<void> _openExternalMap(BuildContext context) async {
    final uri = hasCoordinates
        ? Uri.parse(
            'https://www.google.com/maps/search/?api=1&query=${project.latitude},${project.longitude}')
        : (project.mapUrl.isNotEmpty ? Uri.tryParse(project.mapUrl) : null);
    if (uri == null) return;
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    } else if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('تعذر فتح تطبيق الخرائط')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final iconColor = RpPalette.iconColor(context);
    final pos = hasCoordinates
        ? LatLng(project.latitude!, project.longitude!)
        : null;

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          backgroundColor: RpPalette.navy,
          foregroundColor: Colors.white,
          title: Text('موقع ${project.name}'),
        ),
        body: Column(
          children: [
            Expanded(
              child: pos == null
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const RpCrystalIcon(
                              icon: Icons.location_off_outlined,
                              boxSize: 56,
                              borderRadius: 16,
                            ),
                            const SizedBox(height: 12),
                            const Text(
                              'لم يتم تحديد إحداثيات الخريطة لهذا المجمع بعد.',
                              textAlign: TextAlign.center,
                              style: TextStyle(fontWeight: FontWeight.bold),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              '${project.city}${project.area.isNotEmpty ? ' - ${project.area}' : ''}',
                              style: TextStyle(color: iconColor),
                            ),
                          ],
                        ),
                      ),
                    )
                  : FlutterMap(
                      options: MapOptions(
                        initialCenter: pos,
                        initialZoom: 15,
                      ),
                      children: [
                        TileLayer(
                          urlTemplate:
                              'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                          userAgentPackageName: 'com.andalus.aqar',
                        ),
                        MarkerLayer(
                          markers: [
                            Marker(
                              point: pos,
                              width: 48,
                              height: 48,
                              child: const RpCrystalIcon(
                                icon: Icons.location_on_outlined,
                                boxSize: 44,
                                borderRadius: 22,
                                isActive: true,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
            ),
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      '${project.city}${project.district.isNotEmpty ? ' · ${project.district}' : ''}${project.area.isNotEmpty ? ' · ${project.area}' : ''}',
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                    if (project.nearestLandmark.isNotEmpty)
                      Text('أقرب معلم: ${project.nearestLandmark}'),
                    if (hasCoordinates || project.mapUrl.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: RpPalette.gold,
                          foregroundColor: RpPalette.navy,
                          padding: const EdgeInsets.symmetric(vertical: 12),
                        ),
                        onPressed: () => _openExternalMap(context),
                        icon: const Icon(Icons.map_outlined,
                            size: 18, color: RpPalette.navy),
                        label: const Text('فتح في تطبيق الخرائط'),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Dedicated Master Plan viewer supporting zoomable image & PDF links.
class RpMasterPlanViewerScreen extends StatelessWidget {
  const RpMasterPlanViewerScreen({
    super.key,
    required this.project,
  });

  final RpProject project;

  bool _isPdf(String url) =>
      project.masterPlanType == 'pdf' || url.toLowerCase().contains('.pdf');

  @override
  Widget build(BuildContext context) {
    final urls = project.masterPlanUrls;
    final iconColor = RpPalette.iconColor(context);

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          backgroundColor: RpPalette.navy,
          foregroundColor: Colors.white,
          title: Text('مخطط المجمع — ${project.name}'),
        ),
        body: urls.isEmpty
            ? Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const RpCrystalIcon(
                        icon: Icons.map_outlined,
                        boxSize: 56,
                        borderRadius: 16,
                      ),
                      const SizedBox(height: 12),
                      Text(
                        'لم يتم رفع مخطط الأرض لهذا المجمع بعد.',
                        style: TextStyle(color: iconColor),
                      ),
                    ],
                  ),
                ),
              )
            : _isPdf(urls.first)
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const RpCrystalIcon(
                            icon: Icons.picture_as_pdf_outlined,
                            boxSize: 64,
                            borderRadius: 18,
                          ),
                          const SizedBox(height: 12),
                          const Text(
                            'ملف مخطط الأرض (PDF)',
                            style: TextStyle(
                                fontSize: 16, fontWeight: FontWeight.bold),
                          ),
                          const SizedBox(height: 14),
                          ElevatedButton.icon(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: RpPalette.gold,
                              foregroundColor: RpPalette.navy,
                            ),
                            onPressed: () async {
                              final uri = Uri.tryParse(urls.first);
                              if (uri != null && await canLaunchUrl(uri)) {
                                await launchUrl(uri,
                                    mode: LaunchMode.externalApplication);
                              }
                            },
                            icon: const Icon(Icons.open_in_new_outlined,
                                size: 18, color: RpPalette.navy),
                            label: const Text('فتح المخطط بملء الشاشة'),
                          ),
                        ],
                      ),
                    ),
                  )
                : PageView.builder(
                    itemCount: urls.length,
                    itemBuilder: (_, i) => PhotoView(
                      imageProvider: CachedNetworkImageProvider(urls[i]),
                      minScale: PhotoViewComputedScale.contained,
                      maxScale: PhotoViewComputedScale.covered * 3.0,
                      loadingBuilder: (_, __) =>
                          const Center(child: CircularProgressIndicator()),
                      errorBuilder: (_, __, ___) => Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.broken_image_outlined,
                                size: 42, color: iconColor),
                            const SizedBox(height: 8),
                            const Text('تعذر تحميل صورة المخطط'),
                          ],
                        ),
                      ),
                    ),
                  ),
      ),
    );
  }
}
