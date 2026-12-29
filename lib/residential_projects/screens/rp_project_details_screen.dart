import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import '../models/rp_models.dart';
import '../services/rp_service.dart';
import '../widgets/rp_crystal_theme.dart';
import '../widgets/rp_design_system.dart';
import '../widgets/rp_map_masterplan_view.dart';
import '../widgets/rp_media_gallery.dart';
import '../widgets/rp_verified_badge.dart';
import 'rp_appointments_screens.dart';
import 'rp_unit_details_screen.dart';

class RpProjectDetailsScreen extends StatefulWidget {
  const RpProjectDetailsScreen({
    super.key,
    required this.project,
    this.service,
    this.initialUnits,
  });

  final RpProject project;
  final RpService? service;
  final List<RpUnit>? initialUnits;

  @override
  State<RpProjectDetailsScreen> createState() => _RpProjectDetailsScreenState();
}

class _RpProjectDetailsScreenState extends State<RpProjectDetailsScreen> {
  late final RpService _service = widget.service ?? RpService();

  List<RpUnit> _units = [];
  RpSalesCenterSettings _salesCenter = const RpSalesCenterSettings();
  bool _loadingUnits = true;
  bool _isFavorite = false;
  bool _descExpanded = false;

  String _selectedUnitType = 'all';
  int? _selectedBedrooms; // null = all, 6 = 5+

  @override
  void initState() {
    super.initState();
    _loadExtras();
    if (widget.initialUnits != null) {
      _units = widget.initialUnits!;
      _loadingUnits = false;
    } else {
      _loadUnits();
    }
  }

  Future<void> _loadExtras() async {
    try {
      final results = await Future.wait([
        _service
            .isProjectFavorite(widget.project.projectId)
            .catchError((_) => false),
        _service
            .fetchSalesCenterSettings(projectId: widget.project.projectId)
            .catchError((_) => const RpSalesCenterSettings()),
      ]);
      if (!mounted) return;
      setState(() {
        _isFavorite = results[0] as bool;
        _salesCenter = results[1] as RpSalesCenterSettings;
      });
    } catch (_) {}
  }

  Future<void> _toggleFavorite() async {
    try {
      final nowFav =
          await _service.toggleProjectFavorite(widget.project.projectId);
      if (mounted) setState(() => _isFavorite = nowFav);
    } catch (e) {
      if (mounted) {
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
  }

  Future<void> _loadUnits() async {
    try {
      final u = await _service.fetchProjectUnits(widget.project.projectId);
      if (mounted) {
        setState(() {
          _units = u;
          _loadingUnits = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _loadingUnits = false);
    }
  }

  List<String> get _heroImages {
    final list = <String>[];
    if (widget.project.coverImageUrl.isNotEmpty) {
      list.add(widget.project.coverImageUrl);
    }
    for (final u in widget.project.mediaUrls) {
      if (u.isNotEmpty && !list.contains(u)) list.add(u);
    }
    return list;
  }

  List<RpUnit> get _filteredUnits {
    return _units.where((u) {
      if (_selectedUnitType != 'all' && u.unitType != _selectedUnitType) {
        return false;
      }
      if (_selectedBedrooms != null) {
        if (_selectedBedrooms == 6) {
          if (u.bedrooms <= 5) return false;
        } else if (u.bedrooms != _selectedBedrooms) {
          return false;
        }
      }
      return true;
    }).toList();
  }

  String _computedPriceRange() {
    final prices =
        _units.where((u) => u.price > 0).map((u) => u.price).toList();
    if (prices.isEmpty) {
      if (widget.project.startingPrice > 0) {
        return 'من ${_fmtPrice(widget.project.startingPrice)}';
      }
      return 'حسب الوحدة';
    }
    prices.sort();
    if (prices.first == prices.last) return _fmtPrice(prices.first);
    return '${_fmtPrice(prices.first)} - ${_fmtPrice(prices.last)}';
  }

  String _computedAreaRange() {
    final areas =
        _units.where((u) => u.grossArea > 0).map((u) => u.grossArea).toList();
    if (areas.isEmpty) {
      if (widget.project.totalLandArea > 0) {
        return '${widget.project.totalLandArea.toStringAsFixed(0)} م²';
      }
      return 'متنوعة';
    }
    areas.sort();
    if (areas.first == areas.last) {
      return '${areas.first.toStringAsFixed(0)} م²';
    }
    return '${areas.first.toStringAsFixed(0)} - ${areas.last.toStringAsFixed(0)} م²';
  }

  String _fmtPrice(double v) {
    if (v >= 1000000) {
      return '${(v / 1000000).toStringAsFixed(1)} م.د';
    }
    return '${v.toStringAsFixed(0)} د.ع';
  }

  void _openMap() {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => RpComplexMapScreen(project: widget.project),
      ),
    );
  }

  void _openMasterPlan() {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => RpMasterPlanViewerScreen(project: widget.project),
      ),
    );
  }

  Future<void> _shareProject() async {
    try {
      await _service.shareProject(widget.project);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('تعذر مشاركة رابط المجمع حالياً')),
        );
      }
    }
  }

  void _openReportProblemSheet() {
    final ctrl = TextEditingController();
    var submitting = false;
    showModalBottomSheet<void>(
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
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'الإبلاغ عن مشكلة في بيانات المجمع',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: ctrl,
                  maxLines: 3,
                  decoration: const InputDecoration(
                    labelText: 'تفاصيل الملاحظة أو المشكلة *',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: RpPalette.gold,
                    foregroundColor: RpPalette.navy,
                  ),
                  onPressed: submitting
                      ? null
                      : () async {
                          final txt = ctrl.text.trim();
                          if (txt.isEmpty) return;
                          setS(() => submitting = true);
                          try {
                            await _service.manageDocumentAndComplaint({
                              'action': 'file_complaint',
                              'projectId': widget.project.projectId,
                              'title': 'بلاغ عميل حول بيانات المجمع',
                              'description': txt,
                            });
                            if (ctx.mounted) Navigator.pop(ctx);
                            if (mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                    content: Text('تم استلام بلاغك بنجاح')),
                              );
                            }
                          } catch (_) {
                            if (ctx.mounted) setS(() => submitting = false);
                          }
                        },
                  child: Text(submitting ? 'جاري الإرسال...' : 'إرسال البلاغ'),
                ),
              ],
            ),
          ),
        ),
      ),
    ).whenComplete(ctrl.dispose);
  }

  void _openSalesCenterSheet({RpUnit? unit}) {
    showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  _salesCenter.centerName,
                  style: const TextStyle(
                      fontSize: 16, fontWeight: FontWeight.bold),
                ),
                if (_salesCenter.shortDescription.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Text(
                    _salesCenter.shortDescription,
                    style: const TextStyle(fontSize: 12),
                  ),
                ],
                if (_salesCenter.workingHours.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(
                    'ساعات العمل: ${_salesCenter.workingHours}',
                    style: const TextStyle(fontSize: 12),
                  ),
                ],
                if (_salesCenter.contactMessage.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(
                    _salesCenter.contactMessage,
                    style: const TextStyle(fontSize: 12),
                  ),
                ],
                const SizedBox(height: 14),
                if (!_salesCenter.isEnabled)
                  const Padding(
                    padding: EdgeInsets.only(bottom: 10),
                    child: Text(
                      'التواصل المباشر غير متاح حالياً؛ يمكنك تقديم طلب معاينة أو وساطة عبر المنصة.',
                      style: TextStyle(fontSize: 12),
                    ),
                  ),
                if (_salesCenter.isEnabled &&
                    _salesCenter.officialPhone.isNotEmpty) ...[
                  ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: RpPalette.navy,
                      foregroundColor: Colors.white,
                      minimumSize: const Size.fromHeight(44),
                      padding: const EdgeInsets.symmetric(vertical: 12),
                    ),
                    onPressed: () async {
                      final uri = Uri.parse(
                          'tel:${_salesCenter.officialPhone.trim()}');
                      if (await canLaunchUrl(uri)) {
                        await launchUrl(uri);
                      }
                    },
                    icon: const Icon(Icons.phone_outlined,
                        size: 18, color: RpPalette.iconOnDark),
                    label: Text(
                        'الاتصال بمركز المبيعات (${_salesCenter.officialPhone})'),
                  ),
                  const SizedBox(height: 8),
                ],
                if (_salesCenter.isEnabled &&
                    _salesCenter.officialWhatsapp.isNotEmpty) ...[
                  OutlinedButton.icon(
                    onPressed: () async {
                      final clean = _salesCenter.officialWhatsapp
                          .replaceAll(RegExp(r'[^0-9+]'), '');
                      final uri = Uri.parse('https://wa.me/$clean');
                      if (await canLaunchUrl(uri)) {
                        await launchUrl(uri,
                            mode: LaunchMode.externalApplication);
                      }
                    },
                    icon: Icon(Icons.chat_outlined,
                        size: 18, color: RpPalette.iconColor(context)),
                    label: const Text('واتساب مركز المبيعات الرسمي'),
                  ),
                  const SizedBox(height: 8),
                ],
                ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: RpPalette.gold,
                    foregroundColor: RpPalette.navy,
                    minimumSize: const Size.fromHeight(44),
                    padding: const EdgeInsets.symmetric(vertical: 12),
                  ),
                  onPressed: () {
                    Navigator.pop(ctx);
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => RpRequestAppointmentScreen(
                          project: widget.project,
                          unit: unit,
                          service: _service,
                        ),
                      ),
                    );
                  },
                  icon: const Icon(Icons.calendar_month_outlined,
                      size: 18, color: RpPalette.navy),
                  label: const Text('طلب موعد معاينة'),
                ),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  onPressed: () {
                    Navigator.pop(ctx);
                    _openMediationRequestSheet(unit: unit);
                  },
                  icon: Icon(Icons.support_agent_outlined,
                      size: 18, color: RpPalette.iconColor(context)),
                  label: const Text('تقديم طلب شراء أو استفسار'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _openMediationRequestSheet({RpUnit? unit}) {
    final nameCtrl = TextEditingController();
    final phoneCtrl = TextEditingController();
    final notesCtrl = TextEditingController();
    var reqType = 'buy';
    var payMethod = 'cash';
    var submitting = false;
    String? feedback;

    showModalBottomSheet<void>(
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
                  Text(
                    unit == null
                        ? 'طلب عبر وساطة عقارات الأنبار'
                        : 'طلب للوحدة ${unit.unitNumber}',
                    style: const TextStyle(
                        fontSize: 16, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<String>(
                    isExpanded: true,
                    initialValue: reqType,
                    decoration: const InputDecoration(labelText: 'نوع الطلب'),
                    items: const [
                      DropdownMenuItem(value: 'buy', child: Text('طلب شراء')),
                      DropdownMenuItem(
                          value: 'quote', child: Text('طلب عرض سعر')),
                      DropdownMenuItem(value: 'inquiry', child: Text('استفسار')),
                    ],
                    onChanged: (v) {
                      if (v != null) setS(() => reqType = v);
                    },
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: nameCtrl,
                    decoration: const InputDecoration(labelText: 'الاسم الكامل *'),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: phoneCtrl,
                    keyboardType: TextInputType.phone,
                    decoration: const InputDecoration(
                      labelText: 'رقم الهاتف (محمي للإدارة فقط) *',
                    ),
                  ),
                  const SizedBox(height: 8),
                  DropdownButtonFormField<String>(
                    isExpanded: true,
                    initialValue: payMethod,
                    decoration: const InputDecoration(labelText: 'طريقة الدفع'),
                    items: const [
                      DropdownMenuItem(value: 'cash', child: Text('نقداً')),
                      DropdownMenuItem(
                          value: 'installments', child: Text('أقساط')),
                      DropdownMenuItem(
                          value: 'mortgage', child: Text('تمويل عقاري')),
                    ],
                    onChanged: (v) {
                      if (v != null) setS(() => payMethod = v);
                    },
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: notesCtrl,
                    maxLines: 2,
                    decoration: const InputDecoration(labelText: 'ملاحظات'),
                  ),
                  if (feedback != null) ...[
                    const SizedBox(height: 8),
                    Text(feedback!,
                        style: const TextStyle(
                            color: Colors.redAccent, fontSize: 12)),
                  ],
                  const SizedBox(height: 12),
                  ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: RpPalette.gold,
                      foregroundColor: RpPalette.navy,
                    ),
                    onPressed: submitting
                        ? null
                        : () async {
                            if (nameCtrl.text.trim().isEmpty ||
                                phoneCtrl.text.trim().isEmpty) {
                              setS(() =>
                                  feedback = 'يرجى إدخال الاسم ورقم الهاتف');
                              return;
                            }
                            setS(() {
                              submitting = true;
                              feedback = null;
                            });
                            try {
                              final res = await _service.submitMediationRequest({
                                'projectId': widget.project.projectId,
                                'unitId': unit?.unitId,
                                'requestType': reqType,
                                'customerName': nameCtrl.text.trim(),
                                'customerPhone': phoneCtrl.text.trim(),
                                'paymentMethod': payMethod,
                                'notes': notesCtrl.text.trim(),
                              });
                              if (ctx.mounted) Navigator.pop(ctx);
                              if (mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                    content: Text(
                                      'تم استلام طلبك بنجاح (رقم: ${res['requestCode'] ?? ''})',
                                    ),
                                  ),
                                );
                              }
                            } catch (e) {
                              if (ctx.mounted) {
                                setS(() {
                                  submitting = false;
                                  feedback = 'تعذر إرسال الطلب: $e';
                                });
                              }
                            }
                          },
                    child: Text(submitting ? 'جاري الإرسال...' : 'إرسال الطلب'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    ).whenComplete(() {
      nameCtrl.dispose();
      phoneCtrl.dispose();
      notesCtrl.dispose();
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.project;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark ? RpPalette.navy : RpPalette.pearl;
    final cardBg = isDark ? const Color(0xFF1E293B) : Colors.white;
    final iconColor = RpPalette.iconColor(context);
    final totalUnits =
        _units.isNotEmpty ? _units.length : p.availableUnitsCount;
    final uniqueAmenities = p.existingAmenities
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toSet()
        .toList();
    final filteredUnits = _filteredUnits;

    final galleryEntries = <RpMediaGalleryEntry>[
      for (var i = 0; i < _heroImages.length; i++)
        RpMediaGalleryEntry(
          categoryKey: 'photos',
          title: i == 0 ? 'الصورة الرئيسية' : 'صورة #$i',
          url: _heroImages[i],
        ),
      for (final v in p.videos)
        RpMediaGalleryEntry(
          categoryKey: 'videos',
          title: (v['title'] ?? 'فيديو المجمع').toString(),
          url: (v['url'] ?? '').toString(),
          isVideo: true,
        ),
      for (var i = 0; i < p.masterPlanUrls.length; i++)
        RpMediaGalleryEntry(
          categoryKey: 'plans',
          title: 'مخطط الأرض #${i + 1}',
          url: p.masterPlanUrls[i],
          isPlan: true,
        ),
      for (final m in p.milestones)
        if ((m['imageUrl'] ?? '').toString().isNotEmpty)
          RpMediaGalleryEntry(
            categoryKey: 'milestones',
            title: (m['title'] ?? 'مرحلة إنشاء').toString(),
            url: (m['imageUrl'] ?? '').toString(),
          ),
    ];

    return Theme(
      data: RpDesignSystem.theme(context),
      child: Directionality(
        textDirection: TextDirection.rtl,
        child: Scaffold(
          backgroundColor: bg,
          body: CustomScrollView(
          key: const ValueKey('rp_details_list'),
          slivers: [
            // 1–4. Collapsing SliverAppBar Hero Gallery + Persistent Back / Share / Favorite
            SliverAppBar(
              expandedHeight: p.logoUrl.trim().isNotEmpty ? 342 : 310,
              pinned: true,
              backgroundColor: RpPalette.navy,
              foregroundColor: Colors.white,
              leading: Padding(
                padding: const EdgeInsets.all(6),
                child: InkWell(
                  customBorder: const CircleBorder(),
                  onTap: () => Navigator.maybePop(context),
                  child: const Tooltip(
                    message: 'رجوع',
                    child: RpCrystalIcon(
                      icon: Icons.arrow_back_rounded,
                      boxSize: 36,
                      borderRadius: 18,
                    ),
                  ),
                ),
              ),
              actions: [
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: InkWell(
                    customBorder: const CircleBorder(),
                    onTap: _shareProject,
                    child: const Tooltip(
                      message: 'مشاركة المجمع',
                      child: RpCrystalIcon(
                        icon: Icons.share_outlined,
                        boxSize: 36,
                        borderRadius: 18,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                Padding(
                  padding: const EdgeInsetsDirectional.only(end: 10, top: 6, bottom: 6),
                  child: InkWell(
                    customBorder: const CircleBorder(),
                    onTap: _toggleFavorite,
                    child: Tooltip(
                      message: 'المفضلة',
                      child: RpCrystalIcon(
                        icon: _isFavorite
                            ? Icons.favorite_outlined
                            : Icons.favorite_border_outlined,
                        boxSize: 36,
                        borderRadius: 18,
                        isActive: _isFavorite,
                      ),
                    ),
                  ),
                ),
              ],
              flexibleSpace: FlexibleSpaceBar(
                background: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Column(
                      children: [
                        Expanded(
                          child: RpHeroGallery(
                            images: _heroImages,
                            totalMediaCount:
                                _heroImages.length + p.videos.length,
                            isFavorite: _isFavorite,
                            showTopActions: false,
                            onBack: () => Navigator.maybePop(context),
                            onShare: _shareProject,
                            onToggleFavorite: _toggleFavorite,
                            onOpenMap: _openMap,
                          ),
                        ),
                        if (p.logoUrl.trim().isNotEmpty)
                          Container(height: 32, color: bg),
                      ],
                    ),
                    if (p.logoUrl.trim().isNotEmpty)
                      Positioned(
                        key: const ValueKey('rp_hero_complex_logo'),
                        bottom: 0,
                        right: 16,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            RpComplexCircularLogo(
                              logoUrl: p.logoUrl,
                              size: 64,
                            ),
                            if (p.isVerified) ...[
                              const SizedBox(width: 6),
                              const Padding(
                                padding: EdgeInsets.only(bottom: 4),
                                child: RpVerifiedBadge(size: 22),
                              ),
                            ],
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ),

            SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                  16,
                  p.logoUrl.trim().isNotEmpty ? 10 : 14,
                  16,
                  92,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                      // 5–7. Name, Status Badge & Location
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Wrap(
                                  spacing: 6,
                                  runSpacing: 4,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    Text(
                                      p.name,
                                      style: const TextStyle(
                                        fontSize: 20,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                    if (p.isVerified &&
                                        p.logoUrl.trim().isEmpty)
                                      const RpVerifiedBadge(size: 20),
                                  ],
                                ),
                            if (p.nameEn.isNotEmpty || p.commercialName.isNotEmpty)
                              Text(
                                p.commercialName.isNotEmpty
                                    ? p.commercialName
                                    : p.nameEn,
                                style: TextStyle(fontSize: 12, color: iconColor),
                              ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      RpCrystalBadge(
                        label: RpLabels.constructionStatus(p.constructionStatus),
                        isHighlighted: true,
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Icon(Icons.location_on_outlined,
                          size: 16, color: iconColor),
                      const SizedBox(width: 4),
                      Expanded(
                        child: Text(
                          '${p.city}${p.area.isNotEmpty ? ' - ${p.area}' : ''}${p.nearestLandmark.isNotEmpty ? ' · ${p.nearestLandmark}' : ''}',
                          style: TextStyle(fontSize: 13, color: iconColor),
                        ),
                      ),
                    ],
                  ),

                  const SizedBox(height: 14),
                  // 8–11. Editorial 3-Column Summary Strip (Units, Price Range, Area Range)
                  Container(
                    key: const ValueKey('rp_summary_single_row'),
                    padding: const EdgeInsets.symmetric(
                        horizontal: 6, vertical: 10),
                    decoration: BoxDecoration(
                      color: cardBg,
                      borderRadius: BorderRadius.circular(14),
                      border:
                          Border.all(color: iconColor.withValues(alpha: 0.10)),
                    ),
                    child: IntrinsicHeight(
                      child: Row(
                        children: [
                          Expanded(
                            flex: 2,
                            child: _StatCrystalCard(
                              icon: Icons.apartment_outlined,
                              value: '$totalUnits وحدات',
                              label: 'الوحدات',
                              cardBg: cardBg,
                            ),
                          ),
                          VerticalDivider(
                            width: 8,
                            thickness: 1,
                            color: iconColor.withValues(alpha: 0.14),
                          ),
                          Expanded(
                            flex: 4,
                            child: _StatCrystalCard(
                              icon: Icons.payments_outlined,
                              value: _computedPriceRange(),
                              label: 'الأسعار',
                              cardBg: cardBg,
                            ),
                          ),
                          VerticalDivider(
                            width: 8,
                            thickness: 1,
                            color: iconColor.withValues(alpha: 0.14),
                          ),
                          Expanded(
                            flex: 3,
                            child: _StatCrystalCard(
                              icon: Icons.square_foot_outlined,
                              value: _computedAreaRange(),
                              label: 'المساحات',
                              cardBg: cardBg,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),

                  const SizedBox(height: 12),
                  // 12. Master Plan Editorial Action Strip
                  Material(
                    color: RpPalette.gold.withValues(alpha: isDark ? 0.12 : 0.09),
                    borderRadius: BorderRadius.circular(12),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(12),
                      onTap: _openMasterPlan,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 14, vertical: 11),
                        child: Row(
                          children: [
                            Icon(Icons.map_outlined,
                                size: 17, color: iconColor),
                            const SizedBox(width: 10),
                            const Expanded(
                              child: Text(
                                'عرض مخطط المجمع',
                                style: TextStyle(
                                    fontWeight: FontWeight.w700, fontSize: 14),
                              ),
                            ),
                            Flexible(
                              child: Text(
                                p.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style:
                                    TextStyle(fontSize: 11.5, color: iconColor),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),

                  const SizedBox(height: 16),
                  // 13–14. About Project + Show More
                  const Text(
                    'حول المشروع',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    p.description.isEmpty
                        ? (p.shortDescription.isEmpty
                            ? 'مشروع سكني متكامل عبر وساطة عقارات الأنبار.'
                            : p.shortDescription)
                        : p.description,
                    maxLines: _descExpanded ? null : 4,
                    overflow:
                        _descExpanded ? TextOverflow.visible : TextOverflow.ellipsis,
                    style: const TextStyle(height: 1.5),
                  ),
                  if (p.description.length > 140)
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: TextButton(
                        onPressed: () =>
                            setState(() => _descExpanded = !_descExpanded),
                        child: Text(_descExpanded ? 'عرض أقل' : 'عرض المزيد'),
                      ),
                    ),

                  const RpCrystalSectionHeader(
                    title: 'وسائل الراحة',
                    icon: Icons.grid_view_outlined,
                    padding: EdgeInsets.only(top: 14, bottom: 8),
                  ),
                  if (uniqueAmenities.isEmpty)
                    Text('لم تُضف خدمات أو مرافق متوفرة بعد.',
                        style: TextStyle(color: iconColor))
                  else
                    SingleChildScrollView(
                      key: const ValueKey('rp_amenities_horizontal_strip'),
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          for (var i = 0; i < uniqueAmenities.length; i++) ...[
                            if (i > 0) const SizedBox(width: 18),
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 4),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    RpAmenityCatalog.iconFor(uniqueAmenities[i]),
                                    size: 17,
                                    color: iconColor,
                                  ),
                                  const SizedBox(width: 6),
                                  Text(
                                    RpAmenityCatalog.displayLabel(
                                        uniqueAmenities[i]),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),

                  if (p.plannedAmenities.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    const Text(
                      'المرافق المخطط لها مستقبلاً',
                      style:
                          TextStyle(fontSize: 14, fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        for (final a in p.plannedAmenities)
                          Chip(
                            avatar: Icon(Icons.schedule_outlined,
                                size: 16, color: iconColor),
                            label: Text(a, style: const TextStyle(fontSize: 12)),
                          ),
                      ],
                    ),
                  ],

                  const SizedBox(height: 14),
                  // 16. Complex Map Button Card
                  Card(
                    color: cardBg,
                    child: ListTile(
                      dense: true,
                      onTap: _openMap,
                      leading: Icon(Icons.location_on_outlined,
                          size: 17, color: iconColor),
                      title: const Text(
                        'عرض موقع المجمع على الخريطة',
                        style: TextStyle(
                            fontSize: 13, fontWeight: FontWeight.w700),
                      ),
                      subtitle: Text(
                        '${p.city}${p.area.isNotEmpty ? ' - ${p.area}' : ''}',
                        style: const TextStyle(fontSize: 11.5),
                      ),
                      trailing: Icon(Icons.open_in_new_outlined,
                          size: 15, color: iconColor),
                    ),
                  ),

                  // 17. Categorized Gallery & Videos
                  if (galleryEntries.isNotEmpty) ...[
                    const SizedBox(height: 14),
                    RpCategorizedMediaGallery(
                      entries: galleryEntries,
                      onOpenPlan: _openMasterPlan,
                    ),
                  ],

                  // 18. Construction Milestones (if available)
                  if (p.milestones.isNotEmpty) ...[
                    const SizedBox(height: 14),
                    const Text(
                      'مراحل الإنشاء',
                      style:
                          TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 6),
                    for (final m in p.milestones)
                      Card(
                        color: cardBg,
                        child: ListTile(
                          leading: Icon(Icons.construction_outlined,
                              size: 18, color: iconColor),
                          title: Text((m['title'] ?? '').toString()),
                          subtitle: Text((m['percent'] ?? '').toString()),
                        ),
                      ),
                  ],

                  const SizedBox(height: 14),
                  // 18b. Buildings & Floor Plans (real project/unit data only)
                  if (p.towersCount > 0 ||
                      p.masterPlanUrls.isNotEmpty ||
                      _units.any((u) => u.buildingId.trim().isNotEmpty)) ...[
                    Builder(
                      builder: (context) {
                        final buildingIds = _units
                            .map((u) => u.buildingId.trim())
                            .where((b) => b.isNotEmpty)
                            .toSet()
                            .toList();
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            const RpCrystalSectionHeader(
                              title: 'المباني والمخططات',
                              icon: Icons.domain_outlined,
                              padding: EdgeInsets.only(top: 4, bottom: 8),
                            ),
                            if (buildingIds.isEmpty)
                              Card(
                                color: cardBg,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(14),
                                  side: BorderSide(
                                    color: iconColor.withValues(alpha: 0.16),
                                  ),
                                ),
                                child: ListTile(
                                  onTap: p.masterPlanUrls.isNotEmpty
                                      ? _openMasterPlan
                                      : null,
                                  leading: Icon(Icons.apartment_outlined,
                                      size: 20, color: iconColor),
                                  title: Text(
                                    p.towersCount > 0
                                        ? 'عدد المباني: ${p.towersCount}'
                                        : 'مخطط المشروع العام',
                                    style: const TextStyle(
                                        fontWeight: FontWeight.w700,
                                        fontSize: 14),
                                  ),
                                  subtitle: p.masterPlanUrls.isNotEmpty
                                      ? const Text('اضغط لعرض المخطط')
                                      : null,
                                ),
                              )
                            else
                              for (final bId in buildingIds)
                                Card(
                                  color: cardBg,
                                  margin: const EdgeInsets.only(bottom: 8),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(14),
                                    side: BorderSide(
                                      color: iconColor.withValues(alpha: 0.16),
                                    ),
                                  ),
                                  child: ListTile(
                                    onTap: p.masterPlanUrls.isNotEmpty
                                        ? _openMasterPlan
                                        : null,
                                    leading: Icon(Icons.apartment_outlined,
                                        size: 20, color: iconColor),
                                    title: Text(
                                      'المبنى $bId',
                                      style: const TextStyle(
                                          fontWeight: FontWeight.w700,
                                          fontSize: 14),
                                    ),
                                    subtitle: Text(
                                      '${_units.where((u) => u.buildingId.trim() == bId).length} وحدات مسجلة',
                                      style: TextStyle(
                                          fontSize: 12, color: iconColor),
                                    ),
                                  ),
                                ),
                          ],
                        );
                      },
                    ),
                  ],

                  const SizedBox(height: 16),
                  // 19. Residential Units Section + Type & Bedroom Filters
                  Text(
                    'الوحدات السكنية (${filteredUnits.length})',
                    style: const TextStyle(
                        fontSize: 16, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 10),
                  Builder(
                    builder: (context) {
                      const baseTypes = [
                        MapEntry('all', 'كل الأنواع'),
                        MapEntry('apartment', 'شقة'),
                        MapEntry('house', 'بيت'),
                        MapEntry('villa', 'فيلا'),
                        MapEntry('land', 'أرض'),
                        MapEntry('shop', 'محل'),
                        MapEntry('office', 'مكتب'),
                      ];
                      final knownKeys = baseTypes.map((e) => e.key).toSet();
                      final customTypes = _units
                          .map((u) => u.unitType.trim())
                          .where((t) => t.isNotEmpty && !knownKeys.contains(t))
                          .toSet()
                          .map((t) => MapEntry(t, RpLabels.unitType(t)))
                          .toList();
                      final allTypeEntries = [...baseTypes, ...customTypes];

                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          SizedBox(
                            height: 36,
                            child: ListView.separated(
                              key: const ValueKey('rp_unit_type_filters'),
                              scrollDirection: Axis.horizontal,
                              itemCount: allTypeEntries.length,
                              separatorBuilder: (_, __) =>
                                  const SizedBox(width: 6),
                              itemBuilder: (_, i) {
                                final entry = allTypeEntries[i];
                                final selected = _selectedUnitType == entry.key;
                                return _CompactFilterPill(
                                  label: entry.value,
                                  selected: selected,
                                  cardBg: cardBg,
                                  iconColor: iconColor,
                                  onTap: () => setState(
                                      () => _selectedUnitType = entry.key),
                                );
                              },
                            ),
                          ),
                          const SizedBox(height: 8),
                          SizedBox(
                            height: 34,
                            child: ListView.separated(
                              key: const ValueKey('rp_unit_bedroom_filters'),
                              scrollDirection: Axis.horizontal,
                              itemCount: 7,
                              separatorBuilder: (_, __) =>
                                  const SizedBox(width: 6),
                              itemBuilder: (_, i) {
                                const entries = [
                                  MapEntry<int?, String>(null, 'جميع الغرف'),
                                  MapEntry<int?, String>(1, '1 غرفة'),
                                  MapEntry<int?, String>(2, '2 غرف'),
                                  MapEntry<int?, String>(3, '3 غرف'),
                                  MapEntry<int?, String>(4, '4 غرف'),
                                  MapEntry<int?, String>(5, '5 غرف'),
                                  MapEntry<int?, String>(6, '+5 غرف'),
                                ];
                                final entry = entries[i];
                                final selected = _selectedBedrooms == entry.key;
                                return _CompactFilterPill(
                                  label: entry.value,
                                  selected: selected,
                                  cardBg: cardBg,
                                  iconColor: iconColor,
                                  onTap: () => setState(
                                      () => _selectedBedrooms = entry.key),
                                );
                              },
                            ),
                          ),
                        ],
                      );
                    },
                  ),
                  const SizedBox(height: 10),
                  if (_loadingUnits)
                    const Center(child: CircularProgressIndicator())
                  else if (filteredUnits.isEmpty)
                    Card(
                      color: cardBg,
                      child: const Padding(
                        padding: EdgeInsets.all(16),
                        child: Text('لا توجد وحدات مطابقة للتصنيف المحدد حالياً.'),
                      ),
                    )
                  else
                    for (final u in filteredUnits)
                      _UnitCard(
                        unit: u,
                        cardBg: cardBg,
                        fmtPrice: _fmtPrice,
                        onTap: () {
                          Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => RpUnitDetailsScreen(
                                project: p,
                                unit: u,
                                service: _service,
                                fmtPrice: _fmtPrice,
                                onRequestViewing: () =>
                                    _openSalesCenterSheet(unit: u),
                              ),
                            ),
                          );
                        },
                        onRequestViewing: () => _openSalesCenterSheet(unit: u),
                      ),

                  // 20. FAQs
                  if (p.faqs.isNotEmpty) ...[
                    const SizedBox(height: 16),
                    const Text(
                      'الأسئلة الشائعة',
                      style:
                          TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 6),
                    for (final f in p.faqs)
                      Card(
                        color: cardBg,
                        child: ExpansionTile(
                          title: Text((f['q'] ?? '').toString()),
                          children: [
                            Padding(
                              padding: const EdgeInsets.all(12),
                              child: Text((f['a'] ?? '').toString()),
                            ),
                          ],
                        ),
                      ),
                  ],

                  const SizedBox(height: 14),
                  // 21. Report a problem card
                  Card(
                    color: RpPalette.gold.withValues(alpha: 0.10),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                      side: BorderSide(
                        color: RpPalette.gold.withValues(alpha: 0.28),
                      ),
                    ),
                    child: ListTile(
                      onTap: _openReportProblemSheet,
                      leading: Icon(
                        Icons.report_problem_outlined,
                        size: 20,
                        color: iconColor,
                      ),
                      title: const Text(
                        'أبلغ عن مشكلة',
                        style: TextStyle(fontWeight: FontWeight.bold),
                      ),
                      subtitle: const Text(
                        'سعر أو صور أو موقع غير صحيح؟ ملاحظاتك تساعدنا على التحسين.',
                      ),
                    ),
                  ),
                  ],
                ),
              ),
            ),
          ],
        ),
        // 22. Fixed bottom CTA — Platform Sales Center ONLY (no direct owner phone)
        bottomNavigationBar: SafeArea(
          top: false,
          child: Container(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 10),
            decoration: BoxDecoration(
              color: cardBg.withValues(alpha: 0.96),
              border: Border(
                top: BorderSide(color: iconColor.withValues(alpha: 0.12)),
              ),
            ),
            child: Center(
              heightFactor: 1,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 340),
                child: SizedBox(
                  width: double.infinity,
                  height: 44,
                  child: ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: RpPalette.gold,
                      foregroundColor: RpPalette.navy,
                      elevation: 0,
                      padding: const EdgeInsets.symmetric(horizontal: 18),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(22),
                      ),
                    ),
                    onPressed: () => _openSalesCenterSheet(),
                    icon: const Icon(Icons.support_agent_outlined,
                        size: 17, color: RpPalette.navy),
                    label: const Text(
                      'التواصل مع مركز المبيعات',
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 13.5,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
    );
  }
}

class _StatCrystalCard extends StatelessWidget {
  const _StatCrystalCard({
    required this.icon,
    required this.value,
    required this.label,
    required this.cardBg,
  });

  final IconData icon;
  final String value;
  final String label;
  final Color cardBg;

  @override
  Widget build(BuildContext context) {
    final iconColor = RpPalette.iconColor(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 16, color: iconColor),
          const SizedBox(height: 5),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              value,
              maxLines: 1,
              softWrap: false,
              textAlign: TextAlign.center,
              style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 12),
            ),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            style: TextStyle(
              fontSize: 11,
              color: iconColor,
            ),
          ),
        ],
      ),
    );
  }
}

class _UnitCard extends StatelessWidget {
  const _UnitCard({
    required this.unit,
    required this.cardBg,
    required this.fmtPrice,
    required this.onTap,
    required this.onRequestViewing,
  });

  final RpUnit unit;
  final Color cardBg;
  final String Function(double) fmtPrice;
  final VoidCallback onTap;
  final VoidCallback onRequestViewing;

  @override
  Widget build(BuildContext context) {
    final iconColor = RpPalette.iconColor(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: iconColor.withValues(alpha: 0.16)),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  RpCrystalBadge(label: RpLabels.unitStatus(unit.status)),
                  if (unit.images.isNotEmpty) ...[
                    const SizedBox(width: 6),
                    Icon(Icons.photo_library_outlined,
                        size: 14, color: iconColor),
                    const SizedBox(width: 3),
                    Text(
                      '${unit.images.length}',
                      style: TextStyle(fontSize: 11, color: iconColor),
                    ),
                  ],
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      unit.price > 0
                          ? fmtPrice(unit.price)
                          : 'السعر عند الاستفسار',
                      textAlign: TextAlign.end,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: isDark ? RpPalette.gold : RpPalette.navy,
                        fontWeight: FontWeight.w800,
                        fontSize: 15,
                      ),
                    ),
                  ),
                ],
              ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: _UnitSpec(
                  icon: Icons.apartment_outlined,
                  text: RpLabels.unitType(unit.unitType),
                  color: iconColor,
                ),
              ),
              Expanded(
                child: _UnitSpec(
                  icon: Icons.square_foot_outlined,
                  text: '${unit.grossArea.toStringAsFixed(0)} م²',
                  color: iconColor,
                ),
              ),
              Expanded(
                child: _UnitSpec(
                  icon: Icons.bed_outlined,
                  text: '${unit.bedrooms} غرف',
                  color: iconColor,
                ),
              ),
              Expanded(
                child: _UnitSpec(
                  icon: Icons.bathtub_outlined,
                  text: '${unit.bathrooms} حمام',
                  color: iconColor,
                ),
              ),
            ],
          ),
          if (unit.unitNumber.isNotEmpty || unit.buildingId.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              'رقم ${unit.unitNumber}${unit.buildingId.isNotEmpty ? ' · المبنى ${unit.buildingId}' : ''}${unit.floorId.isNotEmpty ? ' · الطابق ${unit.floorId}' : ''}',
              style: TextStyle(fontSize: 12, color: iconColor),
            ),
          ],
          if (unit.status == 'available') ...[
            const SizedBox(height: 10),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: SizedBox(
                height: 36,
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: isDark ? Colors.white : RpPalette.navy,
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    side: BorderSide(color: iconColor.withValues(alpha: 0.28)),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  onPressed: onRequestViewing,
                  icon: Icon(Icons.calendar_today_outlined,
                      size: 14, color: iconColor),
                  label: const Text(
                    'طلب موعد معاينة',
                    style:
                        TextStyle(fontWeight: FontWeight.w600, fontSize: 12.5),
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
        ),
      ),
    );
  }
}

class _UnitSpec extends StatelessWidget {
  const _UnitSpec({
    required this.icon,
    required this.text,
    required this.color,
  });

  final IconData icon;
  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 2),
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withValues(alpha: 0.14)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 16, color: color),
          const SizedBox(height: 4),
          Text(
            text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600),
          ),
        ],
      ),
    );
  }
}

class _CompactFilterPill extends StatelessWidget {
  const _CompactFilterPill({
    required this.label,
    required this.selected,
    required this.cardBg,
    required this.iconColor,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final Color cardBg;
  final Color iconColor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = selected
        ? RpPalette.gold.withValues(alpha: isDark ? 0.18 : 0.14)
        : Colors.transparent;
    final textColor = selected
        ? (isDark ? RpPalette.gold : RpPalette.navy)
        : iconColor;

    return Material(
      color: bg,
      borderRadius: BorderRadius.circular(8),
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          decoration: BoxDecoration(
            border: selected
                ? const Border(
                    bottom: BorderSide(color: RpPalette.gold, width: 2),
                  )
                : null,
          ),
          alignment: Alignment.center,
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
              color: textColor,
            ),
          ),
        ),
      ),
    );
  }
}
