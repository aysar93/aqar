import 'package:flutter/material.dart';
import '../models/rp_models.dart';
import '../services/rp_service.dart';
import 'rp_appointments_screens.dart';
import 'rp_project_details_screen.dart';

class RpProjectsListScreen extends StatefulWidget {
  const RpProjectsListScreen({
    super.key,
    this.service,
    this.initialProjects,
  });

  final RpService? service;
  final List<RpProject>? initialProjects;

  @override
  State<RpProjectsListScreen> createState() => _RpProjectsListScreenState();
}

class _RpProjectsListScreenState extends State<RpProjectsListScreen> {
  late final RpService _service = widget.service ?? RpService();
  final TextEditingController _searchCtrl = TextEditingController();
  final Set<String> _favorites = <String>{};

  List<RpProject> _projects = [];
  bool _loading = true;
  String? _error;
  String _selectedArea = 'الكل';
  final String _selectedType = 'الكل';
  String _sortBy = 'newest';

  @override
  void initState() {
    super.initState();
    if (widget.initialProjects != null) {
      _projects = widget.initialProjects!
          .where((p) => p.status == 'published' && p.isVisible)
          .toList();
      _loading = false;
    } else {
      _load();
    }
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final list = await _service.fetchPublishedProjects(limit: 20);
      if (mounted) {
        setState(() {
          _projects = list;
          _loading = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _error = 'تعذر تحميل المشاريع السكنية حالياً';
          _loading = false;
        });
      }
    }
  }

  List<RpProject> get _filtered {
    final q = _searchCtrl.text.trim().toLowerCase();
    final res = _projects.where((p) {
      if (q.isNotEmpty &&
          !p.name.toLowerCase().contains(q) &&
          !p.area.toLowerCase().contains(q) &&
          !p.city.toLowerCase().contains(q)) {
        return false;
      }
      if (_selectedArea != 'الكل' && p.area != _selectedArea) return false;
      if (_selectedType != 'الكل' && p.projectType != _selectedType) {
        return false;
      }
      return true;
    }).toList();
    if (_sortBy == 'price_asc') {
      res.sort((a, b) => a.startingPrice.compareTo(b.startingPrice));
    } else if (_sortBy == 'price_desc') {
      res.sort((a, b) => b.startingPrice.compareTo(a.startingPrice));
    }
    return res;
  }

  void _clearFilters() {
    setState(() {
      _searchCtrl.clear();
      _selectedArea = 'الكل';
      _sortBy = 'newest';
    });
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Widget _buildHeroHeader(Color cardBg, Color textColor, Color iconColor) {
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 12, 12, 6),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: RpPalette.navy,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: RpPalette.gold.withValues(alpha: 0.35)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(12),
            ),
            child: const Icon(
              Icons.apartment_outlined,
              size: 22,
              color: RpPalette.iconOnDark,
            ),
          ),
          const SizedBox(width: 12),
          const Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'مجمعات ومشاريع سكنية موثقة',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 15,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                SizedBox(height: 4),
                Text(
                  'تصفح المشاريع وطلب معاينة مجانية عبر وساطة عقارات الأنبار بدون عربون.',
                  style: TextStyle(
                    color: Color(0xFFCBD5E1),
                    fontSize: 12,
                    height: 1.4,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStateCard({
    required IconData icon,
    required String title,
    required String subtitle,
    required Color cardBg,
    required Color textColor,
    required Color iconColor,
    String? primaryLabel,
    VoidCallback? onPrimary,
    String? secondaryLabel,
    VoidCallback? onSecondary,
  }) {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Container(
          constraints: const BoxConstraints(maxWidth: 420),
          padding: const EdgeInsets.all(24),
          decoration: BoxDecoration(
            color: cardBg,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: textColor.withValues(alpha: 0.08)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 64,
                height: 64,
                decoration: BoxDecoration(
                  color: iconColor.withValues(alpha: 0.12),
                  shape: BoxShape.circle,
                ),
                child: Icon(icon, size: 30, color: iconColor),
              ),
              const SizedBox(height: 16),
              Text(
                title,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: textColor,
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                subtitle,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: textColor.withValues(alpha: 0.72),
                  fontSize: 13,
                  height: 1.5,
                ),
              ),
              if (onPrimary != null && primaryLabel != null) ...[
                const SizedBox(height: 18),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: RpPalette.gold,
                      foregroundColor: RpPalette.navy,
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    onPressed: onPrimary,
                    icon: const Icon(Icons.refresh_outlined,
                        size: 18, color: RpPalette.navy),
                    label: Text(
                      primaryLabel,
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                  ),
                ),
              ],
              if (onSecondary != null && secondaryLabel != null) ...[
                const SizedBox(height: 8),
                TextButton(
                  onPressed: onSecondary,
                  child: Text(
                    secondaryLabel,
                    style: TextStyle(color: textColor.withValues(alpha: 0.85)),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark ? RpPalette.navy : RpPalette.pearl;
    final cardBg = isDark ? const Color(0xFF1E293B) : Colors.white;
    final textColor = isDark ? Colors.white : RpPalette.navy;
    final iconColor = RpPalette.iconColor(context);
    final areas = <String>{'الكل', ..._projects.map((e) => e.area).where((e) => e.isNotEmpty)};

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: bg,
        appBar: AppBar(
          backgroundColor: RpPalette.navy,
          foregroundColor: Colors.white,
          iconTheme: const IconThemeData(color: RpPalette.iconOnDark),
          title: const Text('المشاريع السكنية'),
          actions: [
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
        body: Column(
          children: [
            _buildHeroHeader(cardBg, textColor, iconColor),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 6, 12, 6),
              child: TextField(
                controller: _searchCtrl,
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  hintText: 'ابحث باسم المشروع أو المنطقة أو المدينة...',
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
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
            ),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
              child: Row(
                children: [
                  for (final area in areas)
                    Padding(
                      padding: const EdgeInsets.only(left: 6),
                      child: ChoiceChip(
                        label: Text(area),
                        selected: _selectedArea == area,
                        selectedColor: RpPalette.gold,
                        onSelected: (_) => setState(() => _selectedArea = area),
                      ),
                    ),
                  const SizedBox(width: 8),
                  DropdownButton<String>(
                    value: _sortBy,
                    underline: const SizedBox.shrink(),
                    items: const [
                      DropdownMenuItem(value: 'newest', child: Text('الأحدث')),
                      DropdownMenuItem(
                          value: 'price_asc', child: Text('الأقل سعراً')),
                      DropdownMenuItem(
                          value: 'price_desc', child: Text('الأعلى سعراً')),
                    ],
                    onChanged: (v) {
                      if (v != null) setState(() => _sortBy = v);
                    },
                  ),
                ],
              ),
            ),
            Expanded(
              child: _loading
                  ? const Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          CircularProgressIndicator(),
                          SizedBox(height: 12),
                          Text('جارٍ تحميل المشاريع السكنية...'),
                        ],
                      ),
                    )
                  : _error != null
                      ? _buildStateCard(
                          icon: Icons.wifi_off_outlined,
                          title: 'تعذر تحميل المشاريع السكنية',
                          subtitle:
                              'تحقق من اتصالك بالإنترنت ثم أعد المحاولة لتحميل أحدث المشاريع.',
                          cardBg: cardBg,
                          textColor: textColor,
                          iconColor: iconColor,
                          primaryLabel: 'إعادة المحاولة',
                          onPrimary: _load,
                        )
                      : _projects.isEmpty
                          ? _buildStateCard(
                              icon: Icons.apartment_outlined,
                              title: 'لا توجد مشاريع سكنية منشورة حالياً',
                              subtitle:
                                  'ستظهر المشاريع الجديدة والموثقة هنا فور نشرها من قبل الإدارة.',
                              cardBg: cardBg,
                              textColor: textColor,
                              iconColor: iconColor,
                              primaryLabel: 'تحديث القائمة',
                              onPrimary: _load,
                              secondaryLabel: 'استكشاف العقارات الأخرى',
                              onSecondary: () => Navigator.of(context).maybePop(),
                            )
                          : _filtered.isEmpty
                              ? _buildStateCard(
                                  icon: Icons.filter_alt_off_outlined,
                                  title: 'لا توجد مشاريع مطابقة للبحث أو الفلاتر',
                                  subtitle:
                                      'جرّب تعديل كلمة البحث أو مسح الفلاتر لإظهار جميع المشاريع المنشورة.',
                                  cardBg: cardBg,
                                  textColor: textColor,
                                  iconColor: iconColor,
                                  primaryLabel: 'مسح الفلاتر',
                                  onPrimary: _clearFilters,
                                )
                              : ListView.builder(
                              padding: const EdgeInsets.all(12),
                              itemCount: _filtered.length,
                              itemBuilder: (ctx, i) {
                                final p = _filtered[i];
                                final isFav = _favorites.contains(p.projectId);
                                return Card(
                                  color: cardBg,
                                  margin: const EdgeInsets.only(bottom: 12),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(14),
                                  ),
                                  child: InkWell(
                                    borderRadius: BorderRadius.circular(14),
                                    onTap: () {
                                      Navigator.of(context).push(
                                        MaterialPageRoute(
                                          builder: (_) =>
                                              RpProjectDetailsScreen(
                                            project: p,
                                            service: _service,
                                          ),
                                        ),
                                      );
                                    },
                                    child: Padding(
                                      padding: const EdgeInsets.all(14),
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Row(
                                            children: [
                                              Container(
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                        horizontal: 10,
                                                        vertical: 4),
                                                decoration: BoxDecoration(
                                                  color: RpPalette.gold
                                                      .withValues(alpha: 0.18),
                                                  borderRadius:
                                                      BorderRadius.circular(8),
                                                ),
                                                child: Text(
                                                  RpLabels.projectStatus(
                                                      p.status),
                                                  style: const TextStyle(
                                                    color: RpPalette.gold,
                                                    fontWeight: FontWeight.w700,
                                                    fontSize: 12,
                                                  ),
                                                ),
                                              ),
                                              const Spacer(),
                                              IconButton(
                                                tooltip: 'المفضلة',
                                                icon: Icon(
                                                  isFav
                                                      ? Icons.bookmark_outlined
                                                      : Icons
                                                          .bookmark_border_outlined,
                                                  size: RpPalette.iconSize,
                                                  color: iconColor,
                                                ),
                                                onPressed: () {
                                                  setState(() {
                                                    if (isFav) {
                                                      _favorites
                                                          .remove(p.projectId);
                                                    } else {
                                                      _favorites
                                                          .add(p.projectId);
                                                    }
                                                  });
                                                },
                                              ),
                                            ],
                                          ),
                                          Text(
                                            p.name,
                                            style: TextStyle(
                                              color: textColor,
                                              fontSize: 16,
                                              fontWeight: FontWeight.bold,
                                            ),
                                          ),
                                          const SizedBox(height: 4),
                                          Row(
                                            children: [
                                              Icon(
                                                  Icons.location_on_outlined,
                                                  size: 16,
                                                  color: iconColor),
                                              const SizedBox(width: 4),
                                              Expanded(
                                                child: Text(
                                                  '${p.city}${p.area.isNotEmpty ? ' - ${p.area}' : ''}',
                                                  style: TextStyle(
                                                    color: textColor.withValues(
                                                        alpha: 0.75),
                                                    fontSize: 13,
                                                  ),
                                                ),
                                              ),
                                            ],
                                          ),
                                          const SizedBox(height: 8),
                                          Wrap(
                                            spacing: 12,
                                            runSpacing: 6,
                                            children: [
                                              if (p.priceApproved &&
                                                  p.startingPrice > 0)
                                                Text(
                                                  'يبدأ من ${p.startingPrice.toStringAsFixed(0)} د.ع',
                                                  style: const TextStyle(
                                                    color: RpPalette.gold,
                                                    fontWeight: FontWeight.w700,
                                                  ),
                                                ),
                                              if (p.availableUnitsCount > 0)
                                                Text(
                                                  'وحدات متاحة: ${p.availableUnitsCount}',
                                                  style: TextStyle(
                                                    color: textColor.withValues(
                                                        alpha: 0.8),
                                                    fontSize: 12,
                                                  ),
                                                ),
                                            ],
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                );
                              },
                            ),
            ),
          ],
        ),
      ),
    );
  }
}
