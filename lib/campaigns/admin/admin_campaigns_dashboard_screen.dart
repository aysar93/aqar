import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../../core/widgets/admin_section_nav_bar.dart';
import '../models/campaign_model.dart';
import '../services/campaign_service.dart';
import '../widgets/interactive_story_campaign_card.dart';
import 'admin_campaign_editor_screen.dart';

/// Admin Management Hub: "إدارة القصص والحملات"
class AdminCampaignsDashboardScreen extends StatefulWidget {
  const AdminCampaignsDashboardScreen({
    super.key,
    this.service,
    this.campaignsStreamOverride,
  });

  final CampaignService? service;
  final Stream<List<CampaignModel>>? campaignsStreamOverride;

  @override
  State<AdminCampaignsDashboardScreen> createState() =>
      _AdminCampaignsDashboardScreenState();
}

class _AdminCampaignsDashboardScreenState
    extends State<AdminCampaignsDashboardScreen> {
  static const Color _navy = Color(0xFF0F172A);
  static const Color _gold = Color(0xFFC5A16B);

  late final CampaignService _service;
  String _activeSection = 'all'; // all, published, scheduled, draft, paused, ended, archived, analytics
  final Set<String> _busyIds = <String>{};

  Future<void> _runCampaignAction(
    String campaignId,
    Future<void> Function() action, {
    required String successMessage,
  }) async {
    if (_busyIds.contains(campaignId)) return;
    setState(() => _busyIds.add(campaignId));
    try {
      await action();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: const Color(0xFF16A34A),
          content: Text(successMessage,
              style: const TextStyle(fontFamily: 'Cairo')),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: const Color(0xFFDC2626),
          content: Text('تعذر تنفيذ الإجراء: $e',
              style: const TextStyle(fontFamily: 'Cairo')),
        ),
      );
    } finally {
      if (mounted) setState(() => _busyIds.remove(campaignId));
    }
  }

  @override
  void initState() {
    super.initState();
    _service = widget.service ?? CampaignService();
  }

  List<CampaignModel> _applyFilter(List<CampaignModel> all) {
    final now = DateTime.now();
    switch (_activeSection) {
      case 'published':
        return all
            .where((c) => c.effectiveStatus(now) == CampaignStatus.published)
            .toList();
      case 'scheduled':
        return all
            .where((c) => c.effectiveStatus(now) == CampaignStatus.scheduled)
            .toList();
      case 'draft':
        return all
            .where((c) => c.effectiveStatus(now) == CampaignStatus.draft)
            .toList();
      case 'paused':
        return all
            .where((c) => c.effectiveStatus(now) == CampaignStatus.paused)
            .toList();
      case 'ended':
        return all
            .where((c) => c.effectiveStatus(now) == CampaignStatus.ended)
            .toList();
      case 'archived':
        return all
            .where((c) => c.effectiveStatus(now) == CampaignStatus.archived)
            .toList();
      case 'all':
      default:
        return all
            .where((c) => c.effectiveStatus(now) != CampaignStatus.archived)
            .toList();
    }
  }

  /// Pre-built starter templates covering all Aqar Al-Anbar campaign types.
  List<CampaignModel> _starterTemplates() => const [
        CampaignModel(
          id: '',
          internalName: 'دعوة الانضمام كمندوب عقاري',
          type: CampaignType.joinRepresentative,
          eyebrow: 'فرصة دخل مرنة',
          title: 'انضم إلينا كمندوب عقاري',
          subtitle: 'أضف المكاتب والشاليهات والمزارع واحصل على عمولات موثّقة',
          ctaText: 'انضم إلينا كمندوب',
          actionType: CampaignActionType.joinRepresentative,
          placement: CampaignPlacement.afterFeaturedProperties,
          themePreset: CampaignThemePreset.navyGold,
        ),
        CampaignModel(
          id: '',
          internalName: 'دعوة انضمام المكاتب العقارية',
          type: CampaignType.officeInvite,
          eyebrow: 'للمكاتب العقارية',
          title: 'أنشئ صفحة مكتبك العقاري',
          subtitle: 'اعرض عقاراتك لآلاف الباحثين في الأنبار باحترافية',
          ctaText: 'سجّل مكتبك الآن',
          actionType: CampaignActionType.joinOffice,
          placement: CampaignPlacement.afterLatestProperties,
          themePreset: CampaignThemePreset.royalSapphire,
        ),
        CampaignModel(
          id: '',
          internalName: 'دعوة أصحاب الشاليهات والمزارع والقاعات',
          type: CampaignType.venueBookingInvite,
          eyebrow: 'نظام الحجوزات',
          title: 'سجّل شاليهك أو مزرعتك معنا',
          subtitle: 'استقبل الحجوزات الموثقة مباشرة عبر تطبيق عقارات الانبار',
          ctaText: 'أضف مكانك الآن',
          actionType: CampaignActionType.addVenue,
          placement: CampaignPlacement.afterMostViewed,
          themePreset: CampaignThemePreset.emeraldEstate,
        ),
        CampaignModel(
          id: '',
          internalName: 'مسودة مستقبلية — انضم كمسوّق عقاري',
          type: CampaignType.joinMarketerFuture,
          eyebrow: 'قريباً',
          title: 'انضم كمسوّق عقاري',
          subtitle: 'برنامج التسويق العقاري المستقل قريباً في عقارات الانبار',
          ctaText: 'قريباً',
          status: CampaignStatus.draft,
          actionType: CampaignActionType.futureComingSoon,
          placement: CampaignPlacement.dedicatedSection,
          themePreset: CampaignThemePreset.deepPlum,
        ),
        CampaignModel(
          id: '',
          internalName: 'إعلان تجاري / مشروع استثماري',
          type: CampaignType.commercialAd,
          eyebrow: 'شريك استثماري',
          title: 'أعلن عن مشروعك العقاري',
          subtitle: 'مساحة قصصية مميزة للمجمعات السكنية وشركات التطوير',
          ctaText: 'تواصل معنا',
          actionType: CampaignActionType.whatsapp,
          placement: CampaignPlacement.afterBanners,
          themePreset: CampaignThemePreset.warmBronze,
        ),
      ];

  Future<void> _openCreateChooser() async {
    final chosen = await showModalBottomSheet<CampaignModel?>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'اختر قالباً جاهزاً أو ابدأ من الصفر',
                  style: TextStyle(
                    fontFamily: 'Cairo',
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 10),
                ListTile(
                  leading: const CircleAvatar(
                    backgroundColor: _navy,
                    child: Icon(Icons.add_rounded, color: _gold),
                  ),
                  title: const Text(
                    'حملة فارغة مخصصة',
                    style: TextStyle(
                      fontFamily: 'Cairo',
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  onTap: () => Navigator.pop(
                    ctx,
                    const CampaignModel(
                      id: '',
                      internalName: '',
                      type: CampaignType.appGuidance,
                      title: '',
                    ),
                  ),
                ),
                const Divider(),
                ..._starterTemplates().map(
                  (tpl) => ListTile(
                    leading: CircleAvatar(
                      backgroundColor:
                          tpl.themePreset.gradientColors.first,
                      child: Icon(tpl.type.icon,
                          color: tpl.themePreset.accentColor, size: 20),
                    ),
                    title: Text(
                      tpl.internalName,
                      style: const TextStyle(
                        fontFamily: 'Cairo',
                        fontWeight: FontWeight.w700,
                        fontSize: 13.5,
                      ),
                    ),
                    subtitle: Text(
                      tpl.subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontFamily: 'Cairo', fontSize: 12),
                    ),
                    onTap: () => Navigator.pop(ctx, tpl),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    if (chosen == null || !mounted) return;
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => AdminCampaignEditorScreen(
          initialTemplate: chosen,
          service: _service,
        ),
      ),
    );
  }

  void _openPreview(CampaignModel campaign) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: Container(
          decoration: BoxDecoration(
            color: Theme.of(ctx).scaffoldBackgroundColor,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
          ),
          padding: const EdgeInsets.fromLTRB(8, 12, 8, 24),
          child: SafeArea(
            top: false,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'معاينة: ${campaign.internalName}',
                  style: const TextStyle(
                    fontFamily: 'Cairo',
                    fontWeight: FontWeight.w800,
                    fontSize: 15,
                  ),
                ),
                const SizedBox(height: 8),
                InteractiveStoryCampaignCard(
                  campaign: campaign,
                  isPreview: true,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _confirmDelete(CampaignModel campaign) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: const Text(
            'تأكيد الحذف النهائي',
            style: TextStyle(fontFamily: 'Cairo', fontWeight: FontWeight.w800),
          ),
          content: Text(
            'هل تريد حذف الحملة «${campaign.internalName}» نهائياً؟ يُفضّل استخدام الأرشفة للاحتفاظ بالإحصائيات.',
            style: const TextStyle(fontFamily: 'Cairo'),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('إلغاء', style: TextStyle(fontFamily: 'Cairo')),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFFDC2626),
                foregroundColor: Colors.white,
              ),
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('حذف نهائي',
                  style: TextStyle(fontFamily: 'Cairo')),
            ),
          ],
        ),
      ),
    );
    if (ok == true) {
      await _runCampaignAction(
        campaign.id,
        () => _service.deleteCampaign(campaign.id),
        successMessage: 'تم حذف الحملة بنجاح.',
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final stream =
        widget.campaignsStreamOverride ?? _service.watchAllCampaigns();

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          backgroundColor: _navy,
          foregroundColor: Colors.white,
          iconTheme: const IconThemeData(color: Colors.white),
          title: const Text(
            'إدارة القصص والحملات',
            style: TextStyle(
              fontFamily: 'Cairo',
              fontWeight: FontWeight.w800,
              fontSize: 16,
              color: Colors.white,
            ),
          ),
        ),
        floatingActionButton: FloatingActionButton.extended(
          key: const Key('admin_add_campaign_fab'),
          backgroundColor: _navy,
          foregroundColor: _gold,
          onPressed: _openCreateChooser,
          icon: const Icon(Icons.add_rounded),
          label: const Text(
            'حملة جديدة',
            style: TextStyle(fontFamily: 'Cairo', fontWeight: FontWeight.w800),
          ),
        ),
        body: StreamBuilder<List<CampaignModel>>(
          stream: stream,
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting &&
                !snapshot.hasData) {
              return const Center(child: CircularProgressIndicator());
            }
            if (snapshot.hasError) {
              return const Center(
                child: Padding(
                  padding: EdgeInsets.all(24),
                  child: Text(
                    'تعذر تحميل الحملات حالياً. تحقق من الاتصال أو الصلاحيات.',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontFamily: 'Cairo',
                      fontWeight: FontWeight.w700,
                      color: Color(0xFFDC2626),
                    ),
                  ),
                ),
              );
            }
            final all = snapshot.data ?? const <CampaignModel>[];
            final filtered = _applyFilter(all);
            final now = DateTime.now();

            return Column(
              children: [
                _buildSectionNavBar(all, now),
                Expanded(
                  child: _activeSection == 'analytics'
                      ? ListView(
                          padding: const EdgeInsets.fromLTRB(0, 10, 0, 96),
                          children: [_buildAnalyticsSection(all, now)],
                        )
                      : filtered.isEmpty
                          ? _buildEmptyState()
                          : ListView.builder(
                              padding:
                                  const EdgeInsets.fromLTRB(14, 10, 14, 96),
                              itemCount: filtered.length,
                              itemBuilder: (_, i) =>
                                  _buildCampaignCard(filtered[i], now),
                            ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildSectionNavBar(List<CampaignModel> all, DateTime now) {
    int countFor(CampaignStatus? status) {
      if (status == null) {
        return all
            .where((c) => c.effectiveStatus(now) != CampaignStatus.archived)
            .length;
      }
      return all.where((c) => c.effectiveStatus(now) == status).length;
    }

    final items = <AdminSectionNavItem>[
      AdminSectionNavItem(
        id: 'all',
        itemKey: const Key('campaigns_nav_all'),
        icon: Icons.auto_stories_outlined,
        activeIcon: Icons.auto_stories_rounded,
        title: 'الحملات والقصص',
        badgeCount: countFor(null),
      ),
      const AdminSectionNavItem(
        id: 'create',
        itemKey: Key('campaigns_nav_create'),
        icon: Icons.add_box_outlined,
        activeIcon: Icons.add_box_rounded,
        title: 'إنشاء حملة',
      ),
      AdminSectionNavItem(
        id: 'published',
        itemKey: const Key('campaigns_nav_published'),
        icon: Icons.campaign_outlined,
        activeIcon: Icons.campaign_rounded,
        title: 'المنشورة',
        badgeCount: countFor(CampaignStatus.published),
      ),
      AdminSectionNavItem(
        id: 'scheduled',
        itemKey: const Key('campaigns_nav_scheduled'),
        icon: Icons.schedule_outlined,
        activeIcon: Icons.schedule_rounded,
        title: 'المجدولة',
        badgeCount: countFor(CampaignStatus.scheduled),
      ),
      AdminSectionNavItem(
        id: 'draft',
        itemKey: const Key('campaigns_nav_draft'),
        icon: Icons.edit_note_outlined,
        activeIcon: Icons.edit_note_rounded,
        title: 'المسودات',
        badgeCount: countFor(CampaignStatus.draft),
      ),
      AdminSectionNavItem(
        id: 'paused',
        itemKey: const Key('campaigns_nav_paused'),
        icon: Icons.pause_circle_outline_rounded,
        activeIcon: Icons.pause_circle_rounded,
        title: 'المتوقفة',
        badgeCount: countFor(CampaignStatus.paused),
      ),
      AdminSectionNavItem(
        id: 'ended',
        itemKey: const Key('campaigns_nav_ended'),
        icon: Icons.event_busy_outlined,
        activeIcon: Icons.event_busy_rounded,
        title: 'المنتهية',
        badgeCount: countFor(CampaignStatus.ended),
      ),
      AdminSectionNavItem(
        id: 'archived',
        itemKey: const Key('campaigns_nav_archived'),
        icon: Icons.inventory_2_outlined,
        activeIcon: Icons.inventory_2_rounded,
        title: 'الأرشيف',
        badgeCount: countFor(CampaignStatus.archived),
      ),
      const AdminSectionNavItem(
        id: 'analytics',
        itemKey: Key('campaigns_nav_analytics'),
        icon: Icons.insights_outlined,
        activeIcon: Icons.insights_rounded,
        title: 'الإحصائيات',
      ),
    ];

    return AdminSectionNavBar(
      key: const Key('campaigns_section_nav_bar'),
      items: items,
      selectedId: _activeSection,
      onSelected: (id) {
        if (id == 'create') {
          _openCreateChooser();
          return;
        }
        setState(() => _activeSection = id);
      },
    );
  }

  Widget _buildAnalyticsSection(List<CampaignModel> all, DateTime now) {
    final totalImpressions =
        all.fold<int>(0, (sum, c) => sum + c.impressionsCount);
    final totalClicks = all.fold<int>(0, (sum, c) => sum + c.clicksCount);
    final totalSubmissions =
        all.fold<int>(0, (sum, c) => sum + c.submissionsCount);
    final ctr = totalImpressions > 0
        ? (totalClicks / totalImpressions) * 100
        : 0.0;
    final top = List<CampaignModel>.from(all)
      ..sort((a, b) => b.impressionsCount.compareTo(a.impressionsCount));

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Card(
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'ملخص الأداء الفعلي للحملات',
                    style: TextStyle(
                      fontFamily: 'Cairo',
                      fontWeight: FontWeight.w800,
                      fontSize: 15,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceAround,
                    children: [
                      _statItem('المشاهدات', '$totalImpressions'),
                      _statItem('النقرات', '$totalClicks'),
                      _statItem('CTR', '${ctr.toStringAsFixed(1)}%'),
                      _statItem('الطلبات', '$totalSubmissions'),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 10),
          if (top.isEmpty)
            _buildEmptyState()
          else
            ...top.take(10).map((c) => _buildCampaignCard(c, now)),
        ],
      ),
    );
  }

  Widget _buildEmptyState() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.auto_stories_rounded, size: 58, color: _gold),
            const SizedBox(height: 12),
            const Text(
              'لا توجد حملات في هذا القسم حالياً',
              style: TextStyle(
                fontFamily: 'Cairo',
                fontSize: 16,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 6),
            const Text(
              'أنشئ قصة ترويجية جديدة بصور متعددة أو فيديو وتحكّم بمكان ظهورها وجمهورها بسهولة.',
              textAlign: TextAlign.center,
              style: TextStyle(fontFamily: 'Cairo', color: Colors.grey),
            ),
            const SizedBox(height: 16),
            ElevatedButton.icon(
              onPressed: _openCreateChooser,
              style: ElevatedButton.styleFrom(
                backgroundColor: _navy,
                foregroundColor: _gold,
              ),
              icon: const Icon(Icons.add_rounded),
              label: const Text('إنشاء أول حملة',
                  style: TextStyle(fontFamily: 'Cairo')),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCampaignCard(CampaignModel campaign, DateTime now) {
    final effStatus = campaign.effectiveStatus(now);
    String cover = campaign.coverImageUrl.trim();
    if (cover.isEmpty) {
      for (final s in campaign.slides) {
        if (s.mediaType == CampaignMediaType.image &&
            s.mediaUrl.trim().isNotEmpty) {
          cover = s.mediaUrl.trim();
          break;
        }
        if (s.thumbnailUrl != null && s.thumbnailUrl!.trim().isNotEmpty) {
          cover = s.thumbnailUrl!.trim();
          break;
        }
      }
    }

    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(14),
                  child: Container(
                    width: 72,
                    height: 72,
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: campaign.themePreset.gradientColors,
                      ),
                    ),
                    child: cover.isNotEmpty
                        ? CachedNetworkImage(
                            imageUrl: cover,
                            fit: BoxFit.cover,
                            errorWidget: (_, __, ___) => Icon(
                              campaign.type.icon,
                              color: _gold,
                            ),
                          )
                        : Icon(campaign.type.icon, color: _gold),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: effStatus.color.withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(99),
                            ),
                            child: Text(
                              effStatus.labelAr,
                              style: TextStyle(
                                fontFamily: 'Cairo',
                                fontSize: 11,
                                fontWeight: FontWeight.w800,
                                color: effStatus.color,
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              campaign.displayTypeLabel,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontFamily: 'Cairo',
                                fontSize: 11.5,
                                color: Colors.grey,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        campaign.internalName.isNotEmpty
                            ? campaign.internalName
                            : campaign.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontFamily: 'Cairo',
                          fontWeight: FontWeight.w800,
                          fontSize: 15,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'الموضع: ${campaign.placement.labelAr} • الأولوية: ${campaign.priority} • الشرائح: ${campaign.effectiveSlides.length}',
                        style: const TextStyle(
                          fontFamily: 'Cairo',
                          fontSize: 11.5,
                          color: Colors.grey,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            // Real tracked metrics strip
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: Theme.of(context)
                    .colorScheme
                    .surfaceContainerHighest
                    .withValues(alpha: 0.45),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceAround,
                children: [
                  _statItem('مشاهدات', '${campaign.impressionsCount}'),
                  _statItem('نقرات', '${campaign.clicksCount}'),
                  _statItem(
                    'التفاعل',
                    '${campaign.ctrPercent.toStringAsFixed(1)}%',
                  ),
                  _statItem('طلبات', '${campaign.submissionsCount}'),
                ],
              ),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                _actionChip(
                  icon: Icons.edit_rounded,
                  label: 'تعديل',
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => AdminCampaignEditorScreen(
                        existing: campaign,
                        service: _service,
                      ),
                    ),
                  ),
                ),
                _actionChip(
                  icon: Icons.visibility_rounded,
                  label: 'معاينة',
                  onTap: () => _openPreview(campaign),
                ),
                _actionChip(
                  icon: Icons.copy_rounded,
                  label: 'نسخ',
                  onTap: () => _runCampaignAction(
                    campaign.id,
                    () => _service.duplicateCampaign(campaign),
                    successMessage: 'تم نسخ الحملة كمسودة.',
                  ),
                ),
                if (effStatus == CampaignStatus.published)
                  _actionChip(
                    icon: Icons.pause_circle_outline_rounded,
                    label: 'إيقاف',
                    color: const Color(0xFFD97706),
                    onTap: () => _runCampaignAction(
                      campaign.id,
                      () => _service.setStatus(
                          campaign.id, CampaignStatus.paused),
                      successMessage: 'تم إيقاف الحملة مؤقتاً.',
                    ),
                  )
                else if (effStatus == CampaignStatus.ended)
                  _actionChip(
                    icon: Icons.update_rounded,
                    label: 'تمديد ونشر',
                    color: const Color(0xFF2563EB),
                    onTap: () {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text(
                            'هذه الحملة منتهية؛ حدّث تاريخ النهاية ثم اضغط نشر.',
                            style: TextStyle(fontFamily: 'Cairo'),
                          ),
                        ),
                      );
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => AdminCampaignEditorScreen(
                            existing: campaign,
                            service: _service,
                          ),
                        ),
                      );
                    },
                  )
                else if (effStatus != CampaignStatus.archived)
                  _actionChip(
                    icon: Icons.publish_rounded,
                    label: 'نشر',
                    color: const Color(0xFF16A34A),
                    onTap: () {
                      final errs = campaign.validateForPublish();
                      if (errs.isNotEmpty) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            backgroundColor: const Color(0xFFDC2626),
                            content: Text(errs.first,
                                style: const TextStyle(fontFamily: 'Cairo')),
                          ),
                        );
                        return;
                      }
                      _runCampaignAction(
                        campaign.id,
                        () => _service.setStatus(
                            campaign.id, CampaignStatus.published),
                        successMessage: 'تم نشر الحملة بنجاح.',
                      );
                    },
                  ),
                if (effStatus != CampaignStatus.archived)
                  _actionChip(
                    icon: Icons.archive_outlined,
                    label: 'أرشفة',
                    onTap: () => _runCampaignAction(
                      campaign.id,
                      () => _service.setStatus(
                        campaign.id,
                        CampaignStatus.archived,
                      ),
                      successMessage: 'تمت أرشفة الحملة.',
                    ),
                  ),
                _actionChip(
                  icon: Icons.delete_outline_rounded,
                  label: 'حذف',
                  color: const Color(0xFFDC2626),
                  onTap: () => _confirmDelete(campaign),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _statItem(String label, String value) {
    return Column(
      children: [
        Text(
          value,
          style: const TextStyle(
            fontFamily: 'Cairo',
            fontWeight: FontWeight.w800,
            fontSize: 13.5,
          ),
        ),
        Text(
          label,
          style: const TextStyle(
            fontFamily: 'Cairo',
            fontSize: 11,
            color: Colors.grey,
          ),
        ),
      ],
    );
  }

  Widget _actionChip({
    required IconData icon,
    required String label,
    required VoidCallback onTap,
    Color? color,
  }) {
    return ActionChip(
      avatar: Icon(icon, size: 16, color: color),
      label: Text(
        label,
        style: TextStyle(
          fontFamily: 'Cairo',
          fontSize: 12,
          fontWeight: FontWeight.w700,
          color: color,
        ),
      ),
      onPressed: onTap,
    );
  }
}
