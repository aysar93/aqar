import 'dart:async';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import '../models/rp_models.dart';
import '../services/rp_service.dart';
import '../widgets/rp_crystal_theme.dart';
import '../widgets/rp_design_system.dart';
import '../widgets/rp_notifications_center.dart';
import 'rp_appointments_screens.dart';
import 'rp_project_details_screen.dart';

class RpProjectsListScreen extends StatefulWidget {
  const RpProjectsListScreen({
    super.key,
    this.service,
    this.initialProjects,
    this.initialBanners,
  });

  final RpService? service;
  final List<RpProject>? initialProjects;
  final List<RpBanner>? initialBanners;

  @override
  State<RpProjectsListScreen> createState() => _RpProjectsListScreenState();
}

class _RpProjectsListScreenState extends State<RpProjectsListScreen> {
  late final RpService _service = widget.service ?? RpService();
  final TextEditingController _searchCtrl = TextEditingController();
  final Set<String> _favoriteIds = <String>{};

  List<RpProject> _projects = [];
  List<RpBanner> _banners = [];
  bool _loading = true;
  String? _error;

  // Filters & Sort
  String _selectedCity = 'الكل';
  String _selectedDistrict = 'الكل';
  String _selectedArea = 'الكل';
  String _selectedType = 'الكل';
  String _selectedConstructionStatus = 'الكل';
  double? _minPrice;
  double? _maxPrice;
  double? _minArea;
  double? _maxArea;
  int? _minAvailableUnits;
  final Set<String> _selectedAmenities = <String>{};
  bool _onlyFavorites = false;
  String _sortBy = 'newest';

  Timer? _debounce;

  @override
  void initState() {
    super.initState();
    if (widget.initialProjects != null) {
      _projects = widget.initialProjects!
          .where((p) => p.status == 'published' && p.isVisible)
          .toList();
      _banners = widget.initialBanners ?? const [];
      _loading = false;
      _syncFavorites();
    } else {
      _load();
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final results = await Future.wait([
        _service.fetchPublishedProjects(limit: 40),
        _service.fetchBanners().catchError((_) => <RpBanner>[]),
      ]);
      if (!mounted) return;
      setState(() {
        _projects = results[0] as List<RpProject>;
        _banners = results[1] as List<RpBanner>;
        _loading = false;
      });
      await _syncFavorites();
    } catch (_) {
      if (mounted) {
        setState(() {
          _error = 'تعذر تحميل المشاريع السكنية حالياً';
          _loading = false;
        });
      }
    }
  }

  Future<void> _syncFavorites() async {
    final favs = <String>{};
    for (final p in _projects) {
      try {
        if (await _service.isProjectFavorite(p.projectId)) {
          favs.add(p.projectId);
        }
      } catch (_) {}
    }
    if (mounted) {
      setState(() {
        _favoriteIds
          ..clear()
          ..addAll(favs);
      });
    }
  }

  Future<void> _toggleFavorite(RpProject project) async {
    try {
      final nowFav = await _service.toggleProjectFavorite(project.projectId);
      if (!mounted) return;
      setState(() {
        if (nowFav) {
          _favoriteIds.add(project.projectId);
        } else {
          _favoriteIds.remove(project.projectId);
        }
      });
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            e is StateError
                ? e.message.toString()
                : 'تعذر تحديث المفضلة حالياً.',
          ),
        ),
      );
    }
  }

  List<RpBanner> get _activeProjectBanners {
    final publishedMap = {for (final p in _projects) p.projectId: p};
    return _banners.where((b) {
      if (!b.isCurrentlyScheduled()) return false;
      final p = publishedMap[b.projectId];
      return p != null && p.status == 'published' && p.isVisible;
    }).toList();
  }

  List<RpProject> get _filtered {
    final q = RpService.normalizeArabic(_searchCtrl.text);
    final res = _projects.where((p) {
      if (_onlyFavorites && !_favoriteIds.contains(p.projectId)) return false;
      if (q.isNotEmpty) {
        final hay = RpService.normalizeArabic(
          '${p.name} ${p.nameEn} ${p.commercialName} ${p.developerName} '
          '${p.city} ${p.district} ${p.area} ${p.neighborhood} '
          '${p.detailedAddress} ${p.description} ${p.shortDescription}',
        );
        if (!hay.contains(q)) return false;
      }
      if (_selectedCity != 'الكل' && p.city != _selectedCity) return false;
      if (_selectedDistrict != 'الكل' && p.district != _selectedDistrict) {
        return false;
      }
      if (_selectedArea != 'الكل' && p.area != _selectedArea) return false;
      if (_selectedType != 'الكل' && p.projectType != _selectedType) {
        return false;
      }
      if (_selectedConstructionStatus != 'الكل' &&
          p.constructionStatus != _selectedConstructionStatus) {
        return false;
      }
      if (_minPrice != null && p.startingPrice < _minPrice!) return false;
      if (_maxPrice != null && p.startingPrice > _maxPrice!) return false;
      if (_minArea != null && p.totalLandArea < _minArea!) return false;
      if (_maxArea != null && p.totalLandArea > _maxArea!) return false;
      if (_minAvailableUnits != null &&
          p.availableUnitsCount < _minAvailableUnits!) {
        return false;
      }
      if (_selectedAmenities.isNotEmpty) {
        for (final a in _selectedAmenities) {
          if (!p.existingAmenities.contains(a)) return false;
        }
      }
      return true;
    }).toList();

    switch (_sortBy) {
      case 'oldest':
        return res.reversed.toList();
      case 'price_asc':
        res.sort((a, b) => a.startingPrice.compareTo(b.startingPrice));
        break;
      case 'price_desc':
        res.sort((a, b) => b.startingPrice.compareTo(a.startingPrice));
        break;
      case 'area_desc':
        res.sort((a, b) => b.totalLandArea.compareTo(a.totalLandArea));
        break;
      case 'units_desc':
        res.sort(
            (a, b) => b.availableUnitsCount.compareTo(a.availableUnitsCount));
        break;
      case 'completed_first':
        res.sort((a, b) => (a.constructionStatus == 'completed' ? 0 : 1)
            .compareTo(b.constructionStatus == 'completed' ? 0 : 1));
        break;
      case 'under_construction_first':
        res.sort((a, b) =>
            (a.constructionStatus == 'under_construction' ? 0 : 1).compareTo(
                b.constructionStatus == 'under_construction' ? 0 : 1));
        break;
      default:
        break;
    }
    return res;
  }

  bool get _hasActiveFilters =>
      _searchCtrl.text.trim().isNotEmpty ||
      _selectedCity != 'الكل' ||
      _selectedDistrict != 'الكل' ||
      _selectedArea != 'الكل' ||
      _selectedType != 'الكل' ||
      _selectedConstructionStatus != 'الكل' ||
      _minPrice != null ||
      _maxPrice != null ||
      _minArea != null ||
      _maxArea != null ||
      _minAvailableUnits != null ||
      _selectedAmenities.isNotEmpty ||
      _onlyFavorites;

  void _clearFilters() {
    setState(() {
      _searchCtrl.clear();
      _selectedCity = 'الكل';
      _selectedDistrict = 'الكل';
      _selectedArea = 'الكل';
      _selectedType = 'الكل';
      _selectedConstructionStatus = 'الكل';
      _minPrice = null;
      _maxPrice = null;
      _minArea = null;
      _maxArea = null;
      _minAvailableUnits = null;
      _selectedAmenities.clear();
      _onlyFavorites = false;
      _sortBy = 'newest';
    });
  }

  Future<void> _openFilterSheet() async {
    final cities = <String>{
      'الكل',
      ..._projects.map((e) => e.city).where((e) => e.isNotEmpty),
    };
    final districts = <String>{
      'الكل',
      ..._projects.map((e) => e.district).where((e) => e.isNotEmpty),
    };
    final areas = <String>{
      'الكل',
      ..._projects.map((e) => e.area).where((e) => e.isNotEmpty),
    };
    final allAmenities = <String>{
      for (final p in _projects) ...p.existingAmenities,
    };

    var city = _selectedCity;
    var district = _selectedDistrict;
    var area = _selectedArea;
    var type = _selectedType;
    var cStatus = _selectedConstructionStatus;
    final minPriceCtrl = TextEditingController(
      text: _minPrice != null ? _minPrice!.toStringAsFixed(0) : '',
    );
    final maxPriceCtrl = TextEditingController(
      text: _maxPrice != null ? _maxPrice!.toStringAsFixed(0) : '',
    );
    final minAreaCtrl = TextEditingController(
      text: _minArea != null ? _minArea!.toStringAsFixed(0) : '',
    );
    final minUnitsCtrl = TextEditingController(
      text: _minAvailableUnits != null ? '$_minAvailableUnits' : '',
    );
    final amenities = Set<String>.from(_selectedAmenities);

    final apply = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => Directionality(
          textDirection: TextDirection.rtl,
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              16,
              16,
              16,
              MediaQuery.of(ctx).viewInsets.bottom + 16,
            ),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text(
                    'تصفية المجمعات السكنية',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    isExpanded: true,
                    initialValue: cities.contains(city) ? city : 'الكل',
                    decoration: const InputDecoration(
                      labelText: 'المحافظة / المدينة',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                    items: [
                      for (final c in cities)
                        DropdownMenuItem(value: c, child: Text(c)),
                    ],
                    onChanged: (v) {
                      if (v != null) setS(() => city = v);
                    },
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          isExpanded: true,
                          initialValue:
                              districts.contains(district) ? district : 'الكل',
                          decoration: const InputDecoration(
                            labelText: 'القضاء',
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                          items: [
                            for (final d in districts)
                              DropdownMenuItem(value: d, child: Text(d)),
                          ],
                          onChanged: (v) {
                            if (v != null) setS(() => district = v);
                          },
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          isExpanded: true,
                          initialValue: areas.contains(area) ? area : 'الكل',
                          decoration: const InputDecoration(
                            labelText: 'المنطقة',
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                          items: [
                            for (final a in areas)
                              DropdownMenuItem(value: a, child: Text(a)),
                          ],
                          onChanged: (v) {
                            if (v != null) setS(() => area = v);
                          },
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          isExpanded: true,
                          initialValue: cStatus,
                          decoration: const InputDecoration(
                            labelText: 'حالة المشروع',
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                          items: const [
                            DropdownMenuItem(value: 'الكل', child: Text('الكل')),
                            DropdownMenuItem(
                                value: 'completed', child: Text('مكتمل')),
                            DropdownMenuItem(
                                value: 'under_construction',
                                child: Text('تحت الإنشاء')),
                            DropdownMenuItem(
                                value: 'planning', child: Text('قيد التخطيط')),
                            DropdownMenuItem(
                                value: 'available', child: Text('متاح للبيع')),
                            DropdownMenuItem(
                                value: 'paused', child: Text('متوقف مؤقتاً')),
                          ],
                          onChanged: (v) {
                            if (v != null) setS(() => cStatus = v);
                          },
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          isExpanded: true,
                          initialValue: type,
                          decoration: const InputDecoration(
                            labelText: 'نوع المشروع',
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                          items: const [
                            DropdownMenuItem(value: 'الكل', child: Text('الكل')),
                            DropdownMenuItem(
                                value: 'residential_complex',
                                child: Text('مجمع سكني')),
                            DropdownMenuItem(
                                value: 'towers', child: Text('أبراج سكنية')),
                            DropdownMenuItem(
                                value: 'villas', child: Text('مجمع فلل')),
                            DropdownMenuItem(
                                value: 'mixed_use', child: Text('متعدد الاستخدام')),
                          ],
                          onChanged: (v) {
                            if (v != null) setS(() => type = v);
                          },
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: minPriceCtrl,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                            labelText: 'أقل سعر (د.ع)',
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: maxPriceCtrl,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                            labelText: 'أعلى سعر (د.ع)',
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: minAreaCtrl,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                            labelText: 'أقل مساحة (م²)',
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: minUnitsCtrl,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                            labelText: 'أقل عدد وحدات متاحة',
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (allAmenities.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    const Text('الخدمات ووسائل الراحة:',
                        style: TextStyle(fontWeight: FontWeight.bold)),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final a in allAmenities)
                          FilterChip(
                            label: Text(a, style: const TextStyle(fontSize: 12)),
                            selected: amenities.contains(a),
                            onSelected: (sel) => setS(() {
                              if (sel) {
                                amenities.add(a);
                              } else {
                                amenities.remove(a);
                              }
                            }),
                          ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      TextButton(
                        onPressed: () {
                          Navigator.pop(ctx, false);
                          _clearFilters();
                        },
                        child: const Text('إعادة تعيين'),
                      ),
                      TextButton(
                        onPressed: () => Navigator.pop(ctx, false),
                        child: const Text('إلغاء'),
                      ),
                      const Spacer(),
                      ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: RpPalette.gold,
                          foregroundColor: RpPalette.navy,
                        ),
                        onPressed: () => Navigator.pop(ctx, true),
                        child: const Text('تطبيق الفلاتر'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );

    if (apply == true && mounted) {
      setState(() {
        _selectedCity = city;
        _selectedDistrict = district;
        _selectedArea = area;
        _selectedType = type;
        _selectedConstructionStatus = cStatus;
        _minPrice = double.tryParse(minPriceCtrl.text.trim());
        _maxPrice = double.tryParse(maxPriceCtrl.text.trim());
        _minArea = double.tryParse(minAreaCtrl.text.trim());
        _minAvailableUnits = int.tryParse(minUnitsCtrl.text.trim());
        _selectedAmenities
          ..clear()
          ..addAll(amenities);
      });
    }
    minPriceCtrl.dispose();
    maxPriceCtrl.dispose();
    minAreaCtrl.dispose();
    minUnitsCtrl.dispose();
  }

  void _openDetails(RpProject project) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => RpProjectDetailsScreen(
          project: project,
          service: _service,
        ),
      ),
    ).then((_) => _syncFavorites());
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark ? RpPalette.navy : RpPalette.pearl;
    final cardBg = isDark ? const Color(0xFF1E293B) : Colors.white;
    final textColor = isDark ? Colors.white : RpPalette.navy;
    final iconColor = RpPalette.iconColor(context);
    final filtered = _filtered;
    final banners = _activeProjectBanners;

    return Theme(
      data: RpDesignSystem.theme(context),
      child: Directionality(
        textDirection: TextDirection.rtl,
        child: Scaffold(
          backgroundColor: bg,
          appBar: AppBar(
            backgroundColor: RpPalette.navy,
            foregroundColor: Colors.white,
            iconTheme: const IconThemeData(color: RpPalette.iconOnDark),
            leading: IconButton(
              tooltip: 'رجوع',
              icon: const Icon(Icons.arrow_back_rounded,
                  size: 22, color: RpPalette.iconOnDark),
              onPressed: () => Navigator.maybePop(context),
            ),
            titleSpacing: 0,
            title: const Text(
              'المشاريع العقارية',
              style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
          ),
          actions: [
            const RpNotificationBellButton(roleFilter: 'customer'),
            IconButton(
              tooltip: 'المفضلة',
              icon: Icon(
                _onlyFavorites
                    ? Icons.favorite_outlined
                    : Icons.favorite_border_outlined,
                size: RpPalette.iconSize,
                color: _onlyFavorites ? RpPalette.gold : RpPalette.iconOnDark,
              ),
              onPressed: () => setState(() => _onlyFavorites = !_onlyFavorites),
            ),
            IconButton(
              tooltip: 'مواعيدي',
              icon: const Icon(Icons.calendar_month_outlined,
                  size: RpPalette.iconSize, color: RpPalette.iconOnDark),
              onPressed: () {
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) =>
                        RpCustomerAppointmentsScreen(service: _service),
                  ),
                );
              },
            ),
            IconButton(
              tooltip: 'تحديث',
              icon: const Icon(Icons.refresh_outlined,
                  size: RpPalette.iconSize, color: RpPalette.iconOnDark),
              onPressed: _load,
            ),
          ],
        ),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : _error != null
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const RpCrystalIcon(
                            icon: Icons.cloud_off_outlined,
                            boxSize: 56,
                            borderRadius: 16,
                          ),
                          const SizedBox(height: 12),
                          Text(_error!, textAlign: TextAlign.center),
                          const SizedBox(height: 12),
                          ElevatedButton.icon(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: RpPalette.gold,
                              foregroundColor: RpPalette.navy,
                            ),
                            onPressed: _load,
                            icon: const Icon(Icons.refresh_outlined,
                                size: 18, color: RpPalette.navy),
                            label: const Text('إعادة المحاولة'),
                          ),
                        ],
                      ),
                    ),
                  )
                : ListView(
                    padding: const EdgeInsets.fromLTRB(12, 12, 12, 24),
                    children: [
                      // Editorial Header + Dynamic Count
                      Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: RpPalette.navy,
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(
                            color: RpPalette.gold.withValues(alpha: 0.35),
                          ),
                        ),
                        child: Row(
                          children: [
                            const RpCrystalIcon(
                              icon: Icons.apartment_outlined,
                              boxSize: 44,
                              onDarkBackground: true,
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Text(
                                    'المشاريع السكنية',
                                    style: TextStyle(
                                      color: Colors.white,
                                      fontWeight: FontWeight.bold,
                                      fontSize: 15,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    'اكتشف ${filtered.length} مشروعاً سكنياً موثقاً عبر وساطة عقارات الأنبار',
                                    style: const TextStyle(
                                      color: Color(0xFFCBD5E1),
                                      fontSize: 12,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 10),

                      // Search + Filter + Sort Row
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: _searchCtrl,
                              onChanged: (_) {
                                _debounce?.cancel();
                                _debounce = Timer(
                                  const Duration(milliseconds: 150),
                                  () {
                                    if (mounted) setState(() {});
                                  },
                                );
                              },
                              decoration: InputDecoration(
                                hintText: 'ابحث عن مجمع سكني...',
                                prefixIcon: Icon(Icons.search_outlined,
                                    size: RpPalette.iconSize, color: iconColor),
                                suffixIcon: _searchCtrl.text.isNotEmpty
                                    ? IconButton(
                                        tooltip: 'مسح البحث',
                                        icon: Icon(Icons.close_outlined,
                                            size: 18, color: iconColor),
                                        onPressed: () {
                                          _searchCtrl.clear();
                                          setState(() {});
                                        },
                                      )
                                    : null,
                                filled: true,
                                fillColor: cardBg,
                                isDense: true,
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(12),
                                  borderSide: BorderSide.none,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          InkWell(
                            borderRadius: BorderRadius.circular(12),
                            onTap: _openFilterSheet,
                            child: Tooltip(
                              message: 'تصفية النتائج',
                              child: RpCrystalIcon(
                                icon: Icons.tune_outlined,
                                boxSize: 44,
                                isActive: _hasActiveFilters,
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                          PopupMenuButton<String>(
                            tooltip: 'فرز المشاريع',
                            onSelected: (v) => setState(() => _sortBy = v),
                            itemBuilder: (_) => const [
                              PopupMenuItem(
                                  value: 'newest', child: Text('الأحدث')),
                              PopupMenuItem(
                                  value: 'oldest', child: Text('الأقدم')),
                              PopupMenuItem(
                                  value: 'price_asc',
                                  child: Text('الأقل سعراً')),
                              PopupMenuItem(
                                  value: 'price_desc',
                                  child: Text('الأعلى سعراً')),
                              PopupMenuItem(
                                  value: 'area_desc',
                                  child: Text('الأكبر مساحة')),
                              PopupMenuItem(
                                  value: 'units_desc',
                                  child: Text('الأكثر وحدات')),
                              PopupMenuItem(
                                  value: 'completed_first',
                                  child: Text('المشاريع المكتملة أولاً')),
                              PopupMenuItem(
                                  value: 'under_construction_first',
                                  child: Text('تحت الإنشاء أولاً')),
                            ],
                            child: const RpCrystalIcon(
                              icon: Icons.swap_vert_outlined,
                              boxSize: 44,
                            ),
                          ),
                        ],
                      ),

                      // Active Residential Banners
                      if (banners.isNotEmpty) ...[
                        const SizedBox(height: 12),
                        _RpBannersSlider(
                          banners: banners,
                          onOpenBanner: (banner) {
                            final match = _projects.where(
                              (p) => p.projectId == banner.projectId,
                            );
                            if (match.isNotEmpty) _openDetails(match.first);
                          },
                        ),
                      ],

                      const SizedBox(height: 12),
                      if (_projects.isNotEmpty) ...[
                        Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  'المجمعات السكنية (${filtered.length})',
                                  style: TextStyle(
                                    color: textColor,
                                    fontWeight: FontWeight.bold,
                                    fontSize: 16,
                                  ),
                                ),
                              ),
                              if (_hasActiveFilters && filtered.isNotEmpty)
                                TextButton(
                                  onPressed: _clearFilters,
                                  child: const Text('مسح الفلاتر'),
                                ),
                            ],
                          ),
                        ),
                      ],
                      if (_projects.isEmpty)
                        Card(
                          color: cardBg,
                          child: Padding(
                            padding: const EdgeInsets.all(24),
                            child: Column(
                              children: [
                                Icon(Icons.apartment_outlined,
                                    size: 42, color: iconColor),
                                const SizedBox(height: 10),
                                const Text(
                                  'لا توجد مشاريع سكنية منشورة حالياً',
                                  style: TextStyle(fontWeight: FontWeight.bold),
                                ),
                                const SizedBox(height: 12),
                                ElevatedButton.icon(
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: RpPalette.gold,
                                    foregroundColor: RpPalette.navy,
                                  ),
                                  onPressed: _load,
                                  icon: const Icon(Icons.refresh_outlined,
                                      size: 18, color: RpPalette.navy),
                                  label: const Text('تحديث القائمة'),
                                ),
                                const SizedBox(height: 6),
                                TextButton(
                                  onPressed: () => Navigator.maybePop(context),
                                  child: const Text('استكشاف العقارات الأخرى'),
                                ),
                              ],
                            ),
                          ),
                        )
                      else if (filtered.isEmpty)
                        Card(
                          color: cardBg,
                          child: Padding(
                            padding: const EdgeInsets.all(24),
                            child: Column(
                              children: [
                                Icon(Icons.search_off_outlined,
                                    size: 42, color: iconColor),
                                const SizedBox(height: 10),
                                const Text(
                                  'لا توجد مشاريع مطابقة للبحث أو الفلاتر',
                                  style: TextStyle(fontWeight: FontWeight.bold),
                                ),
                                const SizedBox(height: 12),
                                ElevatedButton(
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: RpPalette.gold,
                                    foregroundColor: RpPalette.navy,
                                  ),
                                  onPressed: _clearFilters,
                                  child: const Text('مسح الفلاتر'),
                                ),
                              ],
                            ),
                          ),
                        )
                      else
                        for (final p in filtered)
                          _RpComplexCard(
                            project: p,
                            cardBg: cardBg,
                            textColor: textColor,
                            iconColor: iconColor,
                            isFavorite: _favoriteIds.contains(p.projectId),
                            onToggleFavorite: () => _toggleFavorite(p),
                            onShare: () => _service.shareProject(p),
                            onOpenDetails: () => _openDetails(p),
                          ),
                    ],
                  ),
      ),
    ),
    );
  }
}

class _RpBannersSlider extends StatefulWidget {
  const _RpBannersSlider({
    required this.banners,
    required this.onOpenBanner,
  });

  final List<RpBanner> banners;
  final ValueChanged<RpBanner> onOpenBanner;

  @override
  State<_RpBannersSlider> createState() => _RpBannersSliderState();
}

class _RpBannersSliderState extends State<_RpBannersSlider> {
  final PageController _ctrl = PageController();
  Timer? _autoTimer;
  int _idx = 0;

  @override
  void initState() {
    super.initState();
    if (widget.banners.length > 1) {
      _autoTimer = Timer.periodic(const Duration(seconds: 5), (_) {
        if (!mounted || !_ctrl.hasClients) return;
        final next = (_idx + 1) % widget.banners.length;
        _ctrl.animateToPage(
          next,
          duration: const Duration(milliseconds: 350),
          curve: Curves.easeInOut,
        );
      });
    }
  }

  @override
  void dispose() {
    _autoTimer?.cancel();
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        SizedBox(
          height: 158,
          child: PageView.builder(
            controller: _ctrl,
            itemCount: widget.banners.length,
            onPageChanged: (i) => setState(() => _idx = i),
            itemBuilder: (_, i) {
              final b = widget.banners[i];
              return Card(
                clipBehavior: Clip.antiAlias,
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16)),
                child: InkWell(
                  onTap: () => widget.onOpenBanner(b),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      if (b.imageUrl.isNotEmpty)
                        CachedNetworkImage(
                          imageUrl: b.imageUrl,
                          fit: BoxFit.cover,
                          errorWidget: (_, __, ___) =>
                              Container(color: RpPalette.navy),
                        )
                      else
                        Container(color: RpPalette.navy),
                      DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.bottomCenter,
                            end: Alignment.topCenter,
                            colors: [
                              RpPalette.navy.withValues(alpha: 0.85),
                              RpPalette.navy.withValues(alpha: 0.25),
                            ],
                          ),
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.all(14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            Text(
                              b.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.bold,
                                fontSize: 15,
                              ),
                            ),
                            if (b.subtitle.isNotEmpty)
                              Text(
                                b.subtitle,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: Color(0xFFCBD5E1),
                                  fontSize: 12,
                                ),
                              ),
                            const SizedBox(height: 6),
                            RpCrystalBadge(
                              label: b.ctaText,
                              isHighlighted: true,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
        if (widget.banners.length > 1) ...[
          const SizedBox(height: 6),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              for (var i = 0; i < widget.banners.length; i++)
                Container(
                  width: i == _idx ? 16 : 6,
                  height: 6,
                  margin: const EdgeInsets.symmetric(horizontal: 2),
                  decoration: BoxDecoration(
                    color: i == _idx
                        ? RpPalette.gold
                        : Colors.grey.withValues(alpha: 0.4),
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
            ],
          ),
        ],
      ],
    );
  }
}

class _RpComplexCard extends StatefulWidget {
  const _RpComplexCard({
    required this.project,
    required this.cardBg,
    required this.textColor,
    required this.iconColor,
    required this.isFavorite,
    required this.onToggleFavorite,
    required this.onShare,
    required this.onOpenDetails,
  });

  final RpProject project;
  final Color cardBg;
  final Color textColor;
  final Color iconColor;
  final bool isFavorite;
  final VoidCallback onToggleFavorite;
  final VoidCallback onShare;
  final VoidCallback onOpenDetails;

  @override
  State<_RpComplexCard> createState() => _RpComplexCardState();
}

class _RpComplexCardState extends State<_RpComplexCard> {
  final PageController _pageCtrl = PageController();
  int _imgIndex = 0;

  @override
  void dispose() {
    _pageCtrl.dispose();
    super.dispose();
  }

  List<String> get _cardImages {
    final imgs = <String>[];
    if (widget.project.homeImageUrl.isNotEmpty) {
      imgs.add(widget.project.homeImageUrl);
    }
    if (widget.project.coverImageUrl.isNotEmpty &&
        !imgs.contains(widget.project.coverImageUrl)) {
      imgs.add(widget.project.coverImageUrl);
    }
    for (final u in widget.project.mediaUrls) {
      if (u.isNotEmpty && !imgs.contains(u) && imgs.length < 5) {
        imgs.add(u);
      }
    }
    return imgs;
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.project;
    final imgs = _cardImages;

    return Card(
      color: widget.cardBg,
      margin: const EdgeInsets.only(bottom: 14),
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: Colors.grey.withValues(alpha: 0.16)),
      ),
      child: InkWell(
        onTap: widget.onOpenDetails,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              height: 190,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (imgs.isEmpty)
                    Container(
                      color: RpPalette.navy.withValues(alpha: 0.88),
                      child: const Center(
                        child: Icon(
                          Icons.apartment_outlined,
                          size: 46,
                          color: RpPalette.iconOnDark,
                        ),
                      ),
                    )
                  else
                    PageView.builder(
                      controller: _pageCtrl,
                      itemCount: imgs.length,
                      onPageChanged: (i) => setState(() => _imgIndex = i),
                      itemBuilder: (_, i) => CachedNetworkImage(
                        imageUrl: imgs[i],
                        fit: BoxFit.cover,
                        placeholder: (_, __) => Container(
                          color: RpPalette.navy.withValues(alpha: 0.2),
                          child:
                              const Center(child: CircularProgressIndicator()),
                        ),
                        errorWidget: (_, __, ___) => Container(
                          color: RpPalette.navy.withValues(alpha: 0.85),
                          child: const Center(
                            child: Icon(
                              Icons.broken_image_outlined,
                              size: 40,
                              color: RpPalette.iconOnDark,
                            ),
                          ),
                        ),
                      ),
                    ),
                  if (imgs.length > 1) ...[
                    Positioned(
                      right: 8,
                      top: 0,
                      bottom: 0,
                      child: Center(
                        child: InkWell(
                          onTap: () {
                            final prev = (_imgIndex - 1 + imgs.length) % imgs.length;
                            _pageCtrl.animateToPage(
                              prev,
                              duration: const Duration(milliseconds: 250),
                              curve: Curves.easeOut,
                            );
                          },
                          child: Container(
                            width: 30,
                            height: 30,
                            decoration: BoxDecoration(
                              color: Colors.black.withValues(alpha: 0.42),
                              shape: BoxShape.circle,
                            ),
                            child: const Icon(
                              Icons.chevron_right_rounded,
                              size: 20,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ),
                    ),
                    Positioned(
                      left: 8,
                      top: 0,
                      bottom: 0,
                      child: Center(
                        child: InkWell(
                          onTap: () {
                            final next = (_imgIndex + 1) % imgs.length;
                            _pageCtrl.animateToPage(
                              next,
                              duration: const Duration(milliseconds: 250),
                              curve: Curves.easeOut,
                            );
                          },
                          child: Container(
                            width: 30,
                            height: 30,
                            decoration: BoxDecoration(
                              color: Colors.black.withValues(alpha: 0.42),
                              shape: BoxShape.circle,
                            ),
                            child: const Icon(
                              Icons.chevron_left_rounded,
                              size: 20,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                  Positioned(
                    top: 10,
                    right: 10,
                    child: RpCrystalBadge(
                      label: RpLabels.constructionStatus(p.constructionStatus),
                      isHighlighted: true,
                    ),
                  ),
                  Positioned(
                    top: 10,
                    left: 10,
                    child: Row(
                      children: [
                        InkWell(
                          onTap: widget.onShare,
                          child: const Tooltip(
                            message: 'مشاركة المجمع',
                            child: RpCrystalIcon(
                              icon: Icons.share_outlined,
                              boxSize: 34,
                              borderRadius: 17,
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        InkWell(
                          onTap: widget.onToggleFavorite,
                          child: Tooltip(
                            message: 'المفضلة',
                            child: RpCrystalIcon(
                              icon: widget.isFavorite
                                  ? Icons.favorite_outlined
                                  : Icons.favorite_border_outlined,
                              boxSize: 34,
                              borderRadius: 17,
                              isActive: widget.isFavorite,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (imgs.length > 1)
                    Positioned(
                      bottom: 8,
                      left: 0,
                      right: 0,
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          for (var i = 0; i < imgs.length; i++)
                            Container(
                              width: i == _imgIndex ? 14 : 6,
                              height: 6,
                              margin: const EdgeInsets.symmetric(horizontal: 2),
                              decoration: BoxDecoration(
                                color: i == _imgIndex
                                    ? RpPalette.gold
                                    : Colors.white.withValues(alpha: 0.7),
                                borderRadius: BorderRadius.circular(4),
                              ),
                            ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    p.name,
                    style: TextStyle(
                      color: widget.textColor,
                      fontSize: 17,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      Icon(Icons.location_on_outlined,
                          size: 16, color: widget.iconColor),
                      const SizedBox(width: 4),
                      Expanded(
                        child: Text(
                          '${p.city}${p.area.isNotEmpty ? ' - ${p.area}' : ''}${p.detailedAddress.isNotEmpty ? ' · ${p.detailedAddress}' : ''}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style:
                              TextStyle(fontSize: 12, color: widget.iconColor),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 12,
                    runSpacing: 6,
                    children: [
                      if (p.startingPrice > 0)
                        Text(
                          'السعر: من ${p.startingPrice.toStringAsFixed(0)} د.ع',
                          style: const TextStyle(
                            color: RpPalette.gold,
                            fontWeight: FontWeight.bold,
                            fontSize: 13,
                          ),
                        ),
                      if (p.availableUnitsCount > 0)
                        Text(
                          'الوحدات المتاحة: ${p.availableUnitsCount} وحدة',
                          style: TextStyle(
                            fontSize: 12,
                            color: widget.textColor.withValues(alpha: 0.8),
                          ),
                        ),
                      if (p.totalLandArea > 0)
                        Text(
                          'المساحة: ${p.totalLandArea.toStringAsFixed(0)} م²',
                          style: TextStyle(
                            fontSize: 12,
                            color: widget.textColor.withValues(alpha: 0.8),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: RpPalette.gold,
                        foregroundColor: RpPalette.navy,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      onPressed: widget.onOpenDetails,
                      child: const Text(
                        'عرض تفاصيل المجمع',
                        style: TextStyle(fontWeight: FontWeight.bold),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
