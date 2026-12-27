import 'package:cached_network_image/cached_network_image.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import '../models/rp_models.dart';
import '../screens/rp_project_details_screen.dart';
import '../screens/rp_projects_list_screen.dart';
import '../services/rp_service.dart';
import 'rp_crystal_theme.dart';

/// Home Page "المجمعات السكنية" section placed directly below "طلبات العقارات".
/// Strictly hides itself completely (renders SizedBox.shrink()) whenever there are
/// zero published & visible complexes — zero title, zero empty card, zero gap.
class HomeResidentialComplexesSection extends StatelessWidget {
  const HomeResidentialComplexesSection({
    super.key,
    this.overrideProjectsStream,
    this.serviceOverride,
  });

  final Stream<List<RpProject>>? overrideProjectsStream;
  final RpService? serviceOverride;

  Stream<List<RpProject>> _projectsStream() {
    if (overrideProjectsStream != null) return overrideProjectsStream!;
    return FirebaseFirestore.instance
        .collection('rp_projects')
        .where('status', isEqualTo: 'published')
        .where('isVisible', isEqualTo: true)
        .limit(10)
        .snapshots()
        .map(
          (snap) => snap.docs
              .map((d) => RpProject.fromMap({...d.data(), 'projectId': d.id}))
              .where((p) => p.status == 'published' && p.isVisible)
              .toList(),
        );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final icColor = RpPalette.iconColor(context);

    return StreamBuilder<List<RpProject>>(
      stream: _projectsStream(),
      builder: (context, snap) {
        if (snap.hasError || !snap.hasData) {
          return const SizedBox.shrink();
        }
        final projects = snap.data!;
        if (projects.isEmpty) {
          return const SizedBox.shrink();
        }

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 14, bottom: 10),
              child: Row(
                children: [
                  const RpCrystalIcon(
                    icon: Icons.apartment_outlined,
                    boxSize: 34,
                    borderRadius: 10,
                    size: 18,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'المجمعات السكنية',
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w800,
                        color: isDark ? RpPalette.pearl : RpPalette.navy,
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: () {
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => const RpProjectsListScreen(),
                        ),
                      );
                    },
                    child: const Text(
                      'عرض الكل',
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        color: RpPalette.gold,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            SizedBox(
              height: 256,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: projects.length,
                separatorBuilder: (_, __) => const SizedBox(width: 12),
                itemBuilder: (context, i) => _HomeComplexCard(
                  project: projects[i],
                  isDark: isDark,
                  icColor: icColor,
                  onTap: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => RpProjectDetailsScreen(
                          project: projects[i],
                          service: serviceOverride ?? RpService(),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _HomeComplexCard extends StatelessWidget {
  const _HomeComplexCard({
    required this.project,
    required this.isDark,
    required this.icColor,
    required this.onTap,
  });

  final RpProject project;
  final bool isDark;
  final Color icColor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final primaryImage = project.homeImageUrl.isNotEmpty
        ? project.homeImageUrl
        : project.coverImageUrl;
    final photoCount = {
      if (project.homeImageUrl.isNotEmpty) project.homeImageUrl,
      if (project.coverImageUrl.isNotEmpty) project.coverImageUrl,
      ...project.mediaUrls.where((e) => e.isNotEmpty),
    }.length;
    final locParts = [
      if (project.city.isNotEmpty) project.city,
      if (project.area.isNotEmpty) project.area,
    ];
    final locLabel = locParts.isEmpty ? 'الأنبار' : locParts.join(' - ');

    return SizedBox(
      width: 248,
      child: Material(
        color: isDark ? const Color(0xFF111C33) : Colors.white,
        borderRadius: BorderRadius.circular(18),
        elevation: 0,
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: onTap,
          child: Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(18),
              border: Border.all(
                color: isDark
                    ? Colors.white.withValues(alpha: 0.14)
                    : RpPalette.iconLight.withValues(alpha: 0.18),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ClipRRect(
                  borderRadius:
                      const BorderRadius.vertical(top: Radius.circular(17)),
                  child: SizedBox(
                    height: 132,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        if (primaryImage.isNotEmpty)
                          CachedNetworkImage(
                            imageUrl: primaryImage,
                            fit: BoxFit.cover,
                            placeholder: (_, __) => Container(
                              color: icColor.withValues(alpha: 0.1),
                              child: Icon(Icons.apartment_outlined,
                                  size: 32, color: icColor),
                            ),
                            errorWidget: (_, __, ___) => Container(
                              color: icColor.withValues(alpha: 0.1),
                              child: Icon(Icons.apartment_outlined,
                                  size: 32, color: icColor),
                            ),
                          )
                        else
                          Container(
                            color: icColor.withValues(alpha: 0.1),
                            child: Icon(Icons.apartment_outlined,
                                size: 32, color: icColor),
                          ),
                        Positioned(
                          top: 8,
                          right: 8,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 9, vertical: 4),
                            decoration: BoxDecoration(
                              color: RpPalette.gold,
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Text(
                              RpLabels.constructionStatus(
                                  project.constructionStatus),
                              style: const TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w800,
                                color: RpPalette.navy,
                              ),
                            ),
                          ),
                        ),
                        if (photoCount > 1)
                          Positioned(
                            bottom: 8,
                            left: 8,
                            child: RpCrystalBadge(
                              label: '$photoCount',
                              icon: Icons.photo_library_outlined,
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          project.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w800,
                            color: isDark ? RpPalette.pearl : RpPalette.navy,
                          ),
                        ),
                        Row(
                          children: [
                            Icon(Icons.location_on_outlined,
                                size: 14, color: icColor),
                            const SizedBox(width: 4),
                            Expanded(
                              child: Text(
                                locLabel,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(fontSize: 12, color: icColor),
                              ),
                            ),
                          ],
                        ),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            if (project.startingPrice > 0)
                              Expanded(
                                child: Text(
                                  'من ${(project.startingPrice / 1000000).toStringAsFixed(1)} م.د',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w800,
                                    color: isDark
                                        ? RpPalette.gold
                                        : RpPalette.navy,
                                  ),
                                ),
                              )
                            else
                              const SizedBox.shrink(),
                            if (project.availableUnitsCount > 0)
                              Text(
                                '${project.availableUnitsCount} وحدات',
                                style: TextStyle(fontSize: 11.5, color: icColor),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
