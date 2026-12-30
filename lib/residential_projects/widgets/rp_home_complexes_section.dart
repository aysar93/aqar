import 'package:cached_network_image/cached_network_image.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import '../../core/design/aqar_breakpoints.dart';
import '../../core/design/aqar_sizes.dart';
import '../../core/design/aqar_spacing.dart';
import '../models/rp_models.dart';
import '../screens/rp_project_details_screen.dart';
import '../screens/rp_projects_list_screen.dart';
import '../services/rp_service.dart';
import 'rp_crystal_theme.dart';

/// Home Page "المجمعات السكنية" section placed directly below "طلبات العقارات".
/// Matches [HorizontalPropertiesSection] exactly in frame, header, vertical gold
/// bar, subtitle, "عرض الكل" pill, PageView cards, and sliding page indicator.
/// Strictly hides itself completely (renders SizedBox.shrink()) whenever there are
/// zero published & visible complexes — zero title, zero empty card, zero gap.
class HomeResidentialComplexesSection extends StatefulWidget {
  const HomeResidentialComplexesSection({
    super.key,
    this.overrideProjectsStream,
    this.serviceOverride,
  });

  final Stream<List<RpProject>>? overrideProjectsStream;
  final RpService? serviceOverride;

  @override
  State<HomeResidentialComplexesSection> createState() =>
      _HomeResidentialComplexesSectionState();
}

class _HomeResidentialComplexesSectionState
    extends State<HomeResidentialComplexesSection> {
  late PageController _pageController;
  bool _controllerInitialized = false;
  double _lastWidth = 0;
  int _currentPage = 0;
  List<RpProject> _lastProjects = const [];

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();

    final width = MediaQuery.sizeOf(context).width;
    if (_controllerInitialized && (width - _lastWidth).abs() < 2) return;
    _lastWidth = width;

    final viewportFraction = width < 360
        ? 0.82
        : width < 600
            ? 0.65
            : width < 900
                ? 0.48
                : 0.34;

    final initialPage = _controllerInitialized && _pageController.hasClients
        ? (_pageController.page?.round() ?? _currentPage)
        : _currentPage;

    if (_controllerInitialized) {
      final old = _pageController;
      _pageController = PageController(
        viewportFraction: viewportFraction,
        initialPage: initialPage,
        keepPage: true,
      );
      WidgetsBinding.instance.addPostFrameCallback((_) => old.dispose());
    } else {
      _pageController = PageController(
        viewportFraction: viewportFraction,
        initialPage: initialPage,
        keepPage: true,
      );
      _controllerInitialized = true;
    }
  }

  Stream<List<RpProject>> _projectsStream() {
    if (widget.overrideProjectsStream != null) {
      return widget.overrideProjectsStream!;
    }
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
  void dispose() {
    if (_controllerInitialized) {
      _pageController.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final icColor = RpPalette.iconColor(context);

    return StreamBuilder<List<RpProject>>(
      stream: _projectsStream(),
      builder: (context, snap) {
        if (snap.hasData && !snap.hasError) {
          _lastProjects = snap.data!;
        } else if (snap.hasError) {
          _lastProjects = const [];
        }
        final projects = _lastProjects;
        if (projects.isEmpty) {
          return const SizedBox.shrink();
        }
        if (_currentPage >= projects.length) {
          _currentPage = 0;
        }

        return Container(
          margin: EdgeInsets.only(
            bottom: AqarSpacing.lg(context),
          ),
          padding: EdgeInsets.only(
            top: AqarSpacing.sm(context),
            bottom: AqarSpacing.xs(context),
          ),
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF0F172A) : Colors.white,
            borderRadius: BorderRadius.circular(22),
            border: Border.all(
              color: isDark
                  ? const Color(0xFFC5A16B).withValues(alpha: 0.10)
                  : const Color(0xFFE2E8F0),
              width: 1,
            ),
            boxShadow: [
              BoxShadow(
                color: isDark
                    ? Colors.black26
                    : Colors.black.withValues(alpha: .04),
                blurRadius: 14,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: SizedBox(
            height: AqarSizes.horizontalSectionHeight(context) + 18,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Directionality(
                  textDirection: TextDirection.rtl,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Row(
                      children: [
                        Container(
                          width: 4,
                          height: 27,
                          decoration: BoxDecoration(
                            gradient: const LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [
                                Color(0xffD8BD95),
                                Color(0xffC5A16B),
                              ],
                            ),
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                'المجمعات السكنية',
                                textAlign: TextAlign.right,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: isDark
                                      ? Colors.white
                                      : const Color(0xFF0F172A),
                                  fontSize: 22,
                                  fontWeight: FontWeight.bold,
                                  letterSpacing: .3,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                'اكتشف المجمعات ووحداتها',
                                textAlign: TextAlign.right,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: isDark
                                      ? Colors.white54
                                      : const Color(0xFF64748B),
                                  fontSize: 12,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Transform.translate(
                          offset: const Offset(12, 0),
                          child: Material(
                            color: Colors.transparent,
                            child: InkWell(
                              borderRadius: BorderRadius.circular(12),
                              onTap: () {
                                Navigator.push(
                                  context,
                                  MaterialPageRoute(
                                    builder: (_) =>
                                        const RpProjectsListScreen(),
                                  ),
                                );
                              },
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 8,
                                ),
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(
                                    color: const Color(0xffC5A16B)
                                        .withValues(alpha: 0.35),
                                    width: 1,
                                  ),
                                ),
                                child: const Text(
                                  'عرض الكل',
                                  style: TextStyle(
                                    color: Color(0xffC5A16B),
                                    fontSize: 12,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                SizedBox(height: AqarSpacing.xs(context)),
                SizedBox(
                  height: AqarSizes.horizontalCardsHeight(context),
                  child: Directionality(
                    textDirection: TextDirection.rtl,
                    child: PageView.builder(
                      controller: _pageController,
                      reverse: false,
                      allowImplicitScrolling: true,
                      physics: const BouncingScrollPhysics(),
                      pageSnapping: true,
                      padEnds: false,
                      itemCount: projects.length,
                      findChildIndexCallback: (key) {
                        if (key is! ValueKey<String>) return null;
                        final index = projects
                            .indexWhere((item) => item.projectId == key.value);
                        return index < 0 ? null : index;
                      },
                      onPageChanged: (index) {
                        setState(() => _currentPage = index);
                      },
                      itemBuilder: (context, index) {
                        final project = projects[index];
                        return Padding(
                          key: ValueKey(project.projectId),
                          padding: const EdgeInsets.only(right: 8),
                          child: SizedBox(
                            width: double.infinity,
                            child: _HomeComplexCard(
                              project: project,
                              isDark: isDark,
                              icColor: icColor,
                              onTap: () {
                                Navigator.push(
                                  context,
                                  MaterialPageRoute(
                                    builder: (_) => RpProjectDetailsScreen(
                                      project: project,
                                      service:
                                          widget.serviceOverride ?? RpService(),
                                    ),
                                  ),
                                );
                              },
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ),
                if (projects.length > 1) ...[
                  SizedBox(height: AqarSpacing.sm(context)),
                  Center(
                    child: SizedBox(
                      width: 46,
                      height: 6,
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(20),
                        child: Stack(
                          children: [
                            Container(
                              decoration: BoxDecoration(
                                color: isDark
                                    ? Colors.white.withValues(alpha: 0.18)
                                    : const Color(0xFFCBD5E1),
                                borderRadius: BorderRadius.circular(20),
                              ),
                            ),
                            AnimatedBuilder(
                              animation: _pageController,
                              builder: (context, child) {
                                final hasDims = _pageController.hasClients &&
                                    _pageController.position.haveDimensions;
                                final page = hasDims
                                    ? (_pageController.page ??
                                        _currentPage.toDouble())
                                    : _currentPage.toDouble();
                                const maxOffset = 46.0 - 16.0;
                                final maxPage = projects.length <= 1
                                    ? 1.0
                                    : (projects.length -
                                            (1.0 /
                                                _pageController
                                                    .viewportFraction))
                                        .clamp(
                                            1.0,
                                            (projects.length - 1).toDouble());
                                final progress = projects.length <= 1
                                    ? 0.0
                                    : (page / maxPage).clamp(0.0, 1.0);
                                final offset = progress * maxOffset;

                                return Transform.translate(
                                  offset: Offset(-offset, 0),
                                  child: Align(
                                    alignment: Alignment.centerRight,
                                    child: Container(
                                      width: 16,
                                      height: 6,
                                      decoration: BoxDecoration(
                                        color: const Color(0xffC5A16B),
                                        borderRadius: BorderRadius.circular(20),
                                      ),
                                    ),
                                  ),
                                );
                              },
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
                SizedBox(height: AqarSpacing.sm(context)),
              ],
            ),
          ),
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
    final imageHeight = AqarBreakpoints.isTablet(context) ? 152.0 : 126.0;

    return Material(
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
                  height: imageHeight,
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
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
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
    );
  }
}
