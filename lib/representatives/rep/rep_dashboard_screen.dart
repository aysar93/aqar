import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:share_plus/share_plus.dart';
import '../models/representative_models.dart';
import '../services/representative_service.dart';
import '../widgets/rep_ui_kit.dart';

/// Premium Editorial Mobile-First Representative Dashboard.
/// Adapts seamlessly to BOTH Light Mode (Pearl #F8FAFC) and Dark Mode (Navy #0B1220)
/// with WCAG-verified contrast, real Firestore bindings, full Lead/Visit/Referral/Commission
/// workflows, offline draft sync, and zero admin privileges exposed to regular reps.
class RepresentativeDashboardScreen extends StatefulWidget {
  final String? overrideUid;
  const RepresentativeDashboardScreen({super.key, this.overrideUid});

  @override
  State<RepresentativeDashboardScreen> createState() =>
      _RepresentativeDashboardScreenState();
}

class _RepresentativeDashboardScreenState
    extends State<RepresentativeDashboardScreen> {
  final _service = RepresentativeService();
  int _tab = 0;
  int _offlineDraftCount = 0;
  bool _syncing = false;
  String _leadSearch = '';
  String _leadStatusFilter = 'all';

  String? get _uid =>
      widget.overrideUid ?? FirebaseAuth.instance.currentUser?.uid;

  @override
  void initState() {
    super.initState();
    _refreshOfflineCount();
  }

  Future<void> _refreshOfflineCount() async {
    final drafts = await RepresentativeService.getOfflineDrafts();
    if (mounted) setState(() => _offlineDraftCount = drafts.length);
  }

  Future<void> _syncNow() async {
    setState(() => _syncing = true);
    try {
      final res = await _service.syncOfflineDrafts();
      await _refreshOfflineCount();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'تمت المزامنة: ${res.synced} ناجح، ${res.failed} بحاجة لمراجعة',
              style: const TextStyle(fontFamily: 'Cairo'),
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _syncing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = RepPalette.of(context);
    final uid = _uid;
    if (uid == null) {
      return RepThemeScope(
        child: Directionality(
          textDirection: TextDirection.rtl,
          child: Scaffold(
            backgroundColor: p.scaffoldBg,
            appBar: AppBar(
              backgroundColor: RepBrandColors.navy,
              foregroundColor: RepBrandColors.pearl,
              title: const Text(
                'لوحة المندوب',
                style: TextStyle(fontFamily: 'Cairo', fontWeight: FontWeight.bold),
              ),
            ),
            body: const RepEmptyState(
              icon: Icons.lock_outline_rounded,
              title: 'يرجى تسجيل الدخول',
              description: 'سجّل الدخول بحساب المندوب المعتمد للوصول إلى لوحتك.',
            ),
          ),
        ),
      );
    }

    return RepThemeScope(
      child: Directionality(
        textDirection: TextDirection.rtl,
        child: StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
        stream: _service.streamRepresentative(uid),
        builder: (context, repSnap) {
          if (repSnap.connectionState == ConnectionState.waiting &&
              !repSnap.hasData) {
            return Scaffold(
              backgroundColor: p.scaffoldBg,
              appBar: AppBar(
                backgroundColor: RepBrandColors.navy,
                foregroundColor: RepBrandColors.pearl,
                title: const Text(
                  'لوحة المندوب',
                  style: TextStyle(
                    fontFamily: 'Cairo',
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              body: const RepLoadingState(label: 'جارٍ تحميل بيانات المندوب...'),
            );
          }
          if (repSnap.hasError) {
            return Scaffold(
              backgroundColor: p.scaffoldBg,
              appBar: AppBar(
                backgroundColor: RepBrandColors.navy,
                foregroundColor: RepBrandColors.pearl,
                title: const Text(
                  'لوحة المندوب',
                  style: TextStyle(
                    fontFamily: 'Cairo',
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              body: RepErrorState(
                message: 'تعذّر تحميل بيانات المندوب: ${repSnap.error}',
                onRetry: () => setState(() {}),
              ),
            );
          }
          final repData = repSnap.data?.data();
          if (repData == null || repData['status'] == 'terminated') {
            return Scaffold(
              backgroundColor: p.scaffoldBg,
              appBar: AppBar(
                backgroundColor: RepBrandColors.navy,
                foregroundColor: RepBrandColors.pearl,
                title: const Text(
                  'لوحة المندوب',
                  style: TextStyle(
                    fontFamily: 'Cairo',
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              body: const RepEmptyState(
                icon: Icons.verified_user_outlined,
                title: 'حسابك لا يملك صفة مندوب مفعّلة',
                description:
                    'تظهر لوحة المندوب حصراً للمستخدمين الذين تمت ترقيتهم من الإدارة.',
              ),
            );
          }

          final rep = RepresentativeProfile.fromMap(uid, repData);
          final isSuspended = rep.status != 'active';

          return Scaffold(
            backgroundColor: p.scaffoldBg,
            appBar: AppBar(
              backgroundColor: RepBrandColors.navy,
              foregroundColor: RepBrandColors.pearl,
              elevation: 0,
              title: const Text(
                'لوحة المندوب — عقارات الانبار',
                style: TextStyle(
                  fontFamily: 'Cairo',
                  fontWeight: FontWeight.bold,
                  fontSize: 16,
                ),
              ),
              actions: [
                if (_offlineDraftCount > 0)
                  TextButton.icon(
                    onPressed: _syncing ? null : _syncNow,
                    icon: _syncing
                        ? const SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: RepBrandColors.gold,
                            ),
                          )
                        : const Icon(
                            Icons.sync,
                            color: RepBrandColors.gold,
                            size: 18,
                          ),
                    label: Text(
                      'مزامنة ($_offlineDraftCount)',
                      style: const TextStyle(
                        fontFamily: 'Cairo',
                        color: RepBrandColors.gold,
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
              ],
            ),
            body: Column(
              children: [
                if (isSuspended)
                  Container(
                    width: double.infinity,
                    color: RepBrandColors.warning.withValues(
                      alpha: p.isDark ? 0.24 : 0.16,
                    ),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 10,
                    ),
                    child: Row(
                      children: [
                        Icon(
                          Icons.pause_circle_outline,
                          color: p.statusForeground(RepBrandColors.warning),
                          size: 20,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'حسابك كمندوب في حالة «${repStatusLabelAr(rep.status)}». يمكنك استعراض سجلاتك وعمولاتك فقط ولا يمكن تسجيل عملاء أو زيارات جديدة.',
                            style: TextStyle(
                              fontFamily: 'Cairo',
                              fontSize: 12,
                              color: p.textPrimary,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                Expanded(
                  child: IndexedStack(
                    index: _tab,
                    children: [
                      _buildHomeTab(rep),
                      _buildLeadsTab(rep),
                      _buildVisitsTab(rep),
                      _buildReferralsTab(rep),
                      _buildCommissionsTab(rep),
                      _buildProfileTab(rep),
                    ],
                  ),
                ),
              ],
            ),
            floatingActionButton: (!isSuspended && (_tab == 0 || _tab == 1))
                ? FloatingActionButton.extended(
                    backgroundColor: RepBrandColors.navy,
                    foregroundColor: RepBrandColors.pearl,
                    icon: const Icon(
                      Icons.add_business_outlined,
                      color: RepBrandColors.gold,
                    ),
                    label: const Text(
                      'إضافة عميل محتمل',
                      style: TextStyle(
                        fontFamily: 'Cairo',
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    onPressed: () => _openAddLeadSheet(rep),
                  )
                : null,
            bottomNavigationBar: NavigationBarTheme(
              data: NavigationBarThemeData(
                backgroundColor: p.surface,
                indicatorColor: p.goldSoftBg,
                labelTextStyle: WidgetStateProperty.resolveWith((states) {
                  final sel = states.contains(WidgetState.selected);
                  return TextStyle(
                    fontFamily: 'Cairo',
                    fontSize: 10.5,
                    fontWeight: sel ? FontWeight.bold : FontWeight.w600,
                    color: sel ? p.goldText : p.textSecondary,
                  );
                }),
                iconTheme: WidgetStateProperty.resolveWith((states) {
                  final sel = states.contains(WidgetState.selected);
                  return IconThemeData(
                    size: 22,
                    color: sel ? p.goldText : p.textSecondary,
                  );
                }),
              ),
              child: NavigationBar(
                selectedIndex: _tab,
                onDestinationSelected: (i) => setState(() => _tab = i),
                destinations: const [
                  NavigationDestination(
                    icon: Icon(Icons.dashboard_outlined),
                    selectedIcon: Icon(Icons.dashboard_rounded),
                    label: 'الرئيسية',
                  ),
                  NavigationDestination(
                    icon: Icon(Icons.people_outline_rounded),
                    selectedIcon: Icon(Icons.people_rounded),
                    label: 'العملاء',
                  ),
                  NavigationDestination(
                    icon: Icon(Icons.location_on_outlined),
                    selectedIcon: Icon(Icons.location_on_rounded),
                    label: 'الزيارات',
                  ),
                  NavigationDestination(
                    icon: Icon(Icons.qr_code_2_outlined),
                    selectedIcon: Icon(Icons.qr_code_2_rounded),
                    label: 'الإحالات',
                  ),
                  NavigationDestination(
                    icon: Icon(Icons.account_balance_wallet_outlined),
                    selectedIcon: Icon(Icons.account_balance_wallet_rounded),
                    label: 'العمولات',
                  ),
                  NavigationDestination(
                    icon: Icon(Icons.person_outline_rounded),
                    selectedIcon: Icon(Icons.person_rounded),
                    label: 'ملفي',
                  ),
                ],
              ),
            ),
          );
        },
      ),
      ),
    );
  }

  // ==========================================================================
  // TAB 1: HOME — FULL REAL METRICS, FOLLOW-UPS, ACTIVITY & TARIFF
  // ==========================================================================
  Widget _buildHomeTab(RepresentativeProfile rep) {
    final p = RepPalette.of(context);
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: _service.streamLeads(repId: rep.uid),
      builder: (context, leadsSnap) {
        return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
          stream: _service.streamCommissions(repId: rep.uid),
          builder: (context, commSnap) {
            return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
              stream: _service.streamVisits(repId: rep.uid),
              builder: (context, visitsSnap) {
                if ((leadsSnap.connectionState == ConnectionState.waiting &&
                        !leadsSnap.hasData) ||
                    (commSnap.connectionState == ConnectionState.waiting &&
                        !commSnap.hasData)) {
                  return const RepLoadingState();
                }
                if (leadsSnap.hasError || commSnap.hasError) {
                  return RepErrorState(
                    message: '${leadsSnap.error ?? commSnap.error}',
                    onRetry: () => setState(() {}),
                  );
                }

                final leads = (leadsSnap.data?.docs ?? [])
                    .map((d) => RepresentativeLead.fromMap(d.id, d.data()))
                    .toList();
                final comms = (commSnap.data?.docs ?? [])
                    .map(
                      (d) => RepresentativeCommission.fromMap(d.id, d.data()),
                    )
                    .toList();
                final visitsCount =
                    visitsSnap.data?.docs.length ?? rep.visitsCount;

                final newLeads = leads
                    .where((l) => l.leadStatus == 'new')
                    .length;
                final followUpLeads = leads
                    .where(
                      (l) => [
                        'awaiting_contact',
                        'awaiting_owner_confirmation',
                        'awaiting_data_completion',
                        'under_admin_review',
                      ].contains(l.leadStatus),
                    )
                    .length;
                final publishedLeads = leads
                    .where((l) => l.leadStatus == 'published')
                    .length;
                final effectivePublished = publishedLeads > rep.publishedCount
                    ? publishedLeads
                    : rep.publishedCount;

                final eligibleSum = comms
                    .where((c) => c.status == 'Eligible')
                    .fold<int>(0, (s, c) => s + c.commissionAmount);
                final reviewSum = comms
                    .where(
                      (c) =>
                          c.status == 'UnderReview' ||
                          c.status == 'PendingAttributionVerification',
                    )
                    .fold<int>(0, (s, c) => s + c.commissionAmount);
                final approvedSum = comms
                    .where((c) => c.status == 'Approved')
                    .fold<int>(0, (s, c) => s + c.commissionAmount);
                final paidSum = comms
                    .where((c) => c.status == 'Paid')
                    .fold<int>(0, (s, c) => s + c.commissionAmount);

                final upcomingFollowUps =
                    leads.where((l) => l.nextFollowUpAt != null).toList()
                      ..sort(
                        (a, b) =>
                            a.nextFollowUpAt!.compareTo(b.nextFollowUpAt!),
                      );

                final progress = rep.monthlyTarget > 0
                    ? (effectivePublished / rep.monthlyTarget).clamp(0.0, 1.0)
                    : 0.0;

                return ListView(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 92),
                  children: [
                    // Editorial Hero Banner
                    RepHeroCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              CircleAvatar(
                                radius: 22,
                                backgroundColor: RepBrandColors.gold.withValues(
                                  alpha: 0.2,
                                ),
                                child: const Icon(
                                  Icons.badge_rounded,
                                  color: RepBrandColors.gold,
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      'أهلاً ${rep.displayName}',
                                      style: const TextStyle(
                                        fontFamily: 'Cairo',
                                        color: RepBrandColors.pearl,
                                        fontSize: 16.5,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                    Row(
                                      children: [
                                        const Text(
                                          'كود الإحالة: ',
                                          style: TextStyle(
                                            fontFamily: 'Cairo',
                                            color: Color(0xFFCBD5E1),
                                            fontSize: 12,
                                          ),
                                        ),
                                        LtrTokenText(
                                          rep.representativeCode,
                                          style: const TextStyle(
                                            fontFamily: 'Cairo',
                                            color: RepBrandColors.goldLight,
                                            fontSize: 12.5,
                                            fontWeight: FontWeight.bold,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                              RepStatusBadge(
                                label: repStatusLabelAr(rep.status),
                                color: repStatusColor(rep.status),
                              ),
                            ],
                          ),
                          const SizedBox(height: 16),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              const Text(
                                'تقدم الهدف الشهري (الأنشطة المنشورة)',
                                style: TextStyle(
                                  fontFamily: 'Cairo',
                                  color: Color(0xFFCBD5E1),
                                  fontSize: 12,
                                ),
                              ),
                              Text(
                                '$effectivePublished / ${rep.monthlyTarget}',
                                style: const TextStyle(
                                  fontFamily: 'Cairo',
                                  color: RepBrandColors.goldLight,
                                  fontSize: 13,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          ClipRRect(
                            borderRadius: BorderRadius.circular(8),
                            child: LinearProgressIndicator(
                              value: progress,
                              minHeight: 8,
                              backgroundColor: Colors.white.withValues(
                                alpha: 0.14,
                              ),
                              valueColor: const AlwaysStoppedAnimation(
                                RepBrandColors.gold,
                              ),
                            ),
                          ),
                          const SizedBox(height: 14),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              if (rep.status == 'active')
                                ElevatedButton.icon(
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: RepBrandColors.gold,
                                    foregroundColor: RepBrandColors.navy,
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(10),
                                    ),
                                  ),
                                  icon: const Icon(
                                    Icons.add_business_outlined,
                                    size: 18,
                                  ),
                                  label: const Text(
                                    'إضافة عميل محتمل',
                                    style: TextStyle(
                                      fontFamily: 'Cairo',
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                  onPressed: () => _openAddLeadSheet(rep),
                                ),
                              OutlinedButton.icon(
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: RepBrandColors.pearl,
                                  side: BorderSide(
                                    color: RepBrandColors.gold.withValues(
                                      alpha: 0.6,
                                    ),
                                  ),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                ),
                                icon: const Icon(
                                  Icons.qr_code_2,
                                  size: 18,
                                  color: RepBrandColors.goldLight,
                                ),
                                label: const Text(
                                  'رابط ورمز الإحالة',
                                  style: TextStyle(
                                    fontFamily: 'Cairo',
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                onPressed: () => setState(() => _tab = 3),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 18),

                    const RepSectionHeader(
                      title: 'ملخص الأداء والعمولات',
                      subtitle:
                          'أرقام فورية من قاعدة البيانات لعملائك، زياراتك، وعمولاتك.',
                    ),
                    LayoutBuilder(
                      builder: (context, c) {
                        final cols = c.maxWidth > 600 ? 4 : 2;
                        return GridView.count(
                          crossAxisCount: cols,
                          shrinkWrap: true,
                          physics: const NeverScrollableScrollPhysics(),
                          mainAxisSpacing: 10,
                          crossAxisSpacing: 10,
                          childAspectRatio: cols == 4 ? 1.35 : 1.45,
                          children: [
                            RepKpiTile(
                              label: 'إجمالي العملاء المحتملين',
                              value: '${leads.length}',
                              icon: Icons.people_outline_rounded,
                              accent: RepBrandColors.info,
                              caption: 'جدد: $newLeads | متابعة: $followUpLeads',
                            ),
                            RepKpiTile(
                              label: 'الأنشطة المنشورة',
                              value: '$effectivePublished',
                              icon: Icons.verified_outlined,
                              accent: RepBrandColors.success,
                              caption: 'الزيارات المسجلة: $visitsCount',
                            ),
                            RepKpiTile(
                              label: 'العمولات المستحقة',
                              value: formatIqd(eligibleSum),
                              icon: Icons.monetization_on_outlined,
                              accent: RepBrandColors.gold,
                              caption: 'قيد المراجعة: ${formatIqd(reviewSum)}',
                            ),
                            RepKpiTile(
                              label: 'المعتمدة والمصروفة',
                              value: formatIqd(paidSum),
                              icon: Icons.account_balance_wallet_outlined,
                              accent: RepBrandColors.success,
                              caption: 'معتمدة للصرف: ${formatIqd(approvedSum)}',
                            ),
                          ],
                        );
                      },
                    ),
                    const SizedBox(height: 16),

                    // Official Tariff Card
                    const RepTariffCard(),
                    const SizedBox(height: 18),

                    // Upcoming Follow-Ups
                    RepSectionHeader(
                      title: 'مواعيد المتابعة القادمة',
                      subtitle:
                          'العملاء الذين حدّدت لهم موعد تواصل أو زيارة قادمة.',
                      trailing: TextButton(
                        onPressed: () => setState(() => _tab = 1),
                        child: Text(
                          'عرض الكل',
                          style: TextStyle(
                            fontFamily: 'Cairo',
                            fontWeight: FontWeight.bold,
                            color: p.goldText,
                          ),
                        ),
                      ),
                    ),
                    if (upcomingFollowUps.isEmpty)
                      RepCard(
                        child: Row(
                          children: [
                            Icon(
                              Icons.event_available_outlined,
                              color: p.goldText,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                'لا توجد مواعيد متابعة مجدولة حالياً. يمكنك تحديد موعد متابعة من تفاصيل أي عميل محتمل.',
                                style: TextStyle(
                                  fontFamily: 'Cairo',
                                  fontSize: 12.5,
                                  color: p.textSecondary,
                                ),
                              ),
                            ),
                          ],
                        ),
                      )
                    else
                      ...upcomingFollowUps.take(3).map(
                        (l) => RepCard(
                          margin: const EdgeInsets.only(bottom: 8),
                          onTap: () => _openLeadDetailSheet(rep, l),
                          child: Row(
                            children: [
                              Container(
                                padding: const EdgeInsets.all(9),
                                decoration: BoxDecoration(
                                  color: p.goldSoftBg,
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: Icon(
                                  Icons.schedule_rounded,
                                  color: p.goldText,
                                  size: 20,
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      l.activityName,
                                      style: TextStyle(
                                        fontFamily: 'Cairo',
                                        fontWeight: FontWeight.bold,
                                        color: p.textPrimary,
                                      ),
                                    ),
                                    Text(
                                      '${activityTypeLabelAr(l.activityType)} • الموعد: ${formatRepDate(l.nextFollowUpAt)}',
                                      style: TextStyle(
                                        fontFamily: 'Cairo',
                                        fontSize: 12,
                                        color: p.textSecondary,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              RepStatusBadge(
                                label: leadStatusLabelAr(l.leadStatus),
                                color: leadStatusColor(l.leadStatus),
                              ),
                            ],
                          ),
                        ),
                      ),
                    const SizedBox(height: 18),

                    // Recent Notifications / Activity Feed
                    const RepSectionHeader(
                      title: 'آخر النشاطات والإشعارات',
                      subtitle:
                          'تحديثات فورية من النظام حول الإحالات والعمولات.',
                    ),
                    StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
                      stream: _service.streamUserNotifications(rep.uid),
                      builder: (context, notifSnap) {
                        final docs = notifSnap.data?.docs ?? [];
                        if (docs.isEmpty) {
                          return RepCard(
                            child: Row(
                              children: [
                                Icon(
                                  Icons.notifications_none_rounded,
                                  color: p.textMuted,
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Text(
                                    'لا توجد إشعارات حديثة بعد. ستصلك التنبيهات هنا عند تأكيد الإحالات أو اعتماد العمولات.',
                                    style: TextStyle(
                                      fontFamily: 'Cairo',
                                      fontSize: 12.5,
                                      color: p.textSecondary,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          );
                        }
                        return Column(
                          children: docs.take(5).map((d) {
                            final m = d.data();
                            return RepCard(
                              margin: const EdgeInsets.only(bottom: 8),
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Icon(
                                    Icons.notifications_active_outlined,
                                    color: p.goldText,
                                    size: 20,
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          (m['title'] ?? 'إشعار النظام')
                                              .toString(),
                                          style: TextStyle(
                                            fontFamily: 'Cairo',
                                            fontWeight: FontWeight.bold,
                                            fontSize: 13,
                                            color: p.textPrimary,
                                          ),
                                        ),
                                        if ((m['message'] ?? '')
                                            .toString()
                                            .isNotEmpty)
                                          Text(
                                            m['message'].toString(),
                                            style: TextStyle(
                                              fontFamily: 'Cairo',
                                              fontSize: 12,
                                              color: p.textSecondary,
                                            ),
                                          ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            );
                          }).toList(),
                        );
                      },
                    ),
                  ],
                );
              },
            );
          },
        );
      },
    );
  }

  final Map<String, Stream<QuerySnapshot<Map<String, dynamic>>>>
      _cachedRepLeadsStreams = {};

  // ==========================================================================
  // TAB 2: LEADS — SEARCH, FILTER, TIMELINE, DETAIL & UPDATE
  // ==========================================================================
  Widget _buildLeadsTab(RepresentativeProfile rep) {
    final p = RepPalette.of(context);
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: _cachedRepLeadsStreams.putIfAbsent(
        rep.uid,
        () => _service.streamLeads(repId: rep.uid),
      ),
      builder: (context, snap) {
        if (snap.connectionState == ConnectionState.waiting && !snap.hasData) {
          return const RepLoadingState(label: 'جارٍ تحميل قائمة العملاء...');
        }
        if (snap.hasError) {
          return RepErrorState(
            message: '${snap.error}',
            onRetry: () => setState(() {}),
          );
        }
        final all = (snap.data?.docs ?? [])
            .map((d) => RepresentativeLead.fromMap(d.id, d.data()))
            .toList()
          ..sort(
            (a, b) => (b.createdAt ?? DateTime(2000)).compareTo(
              a.createdAt ?? DateTime(2000),
            ),
          );

        final filtered = all.where((l) {
          if (_leadStatusFilter != 'all' && l.leadStatus != _leadStatusFilter) {
            return false;
          }
          final q = _leadSearch.trim().toLowerCase();
          if (q.isEmpty) return true;
          return l.activityName.toLowerCase().contains(q) ||
              l.ownerName.toLowerCase().contains(q) ||
              l.phone.contains(q) ||
              l.areaId.toLowerCase().contains(q);
        }).toList();

        return Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const RepSectionHeader(
                    title: 'إدارة العملاء المحتملين',
                    subtitle:
                        'سجّل المكاتب والشاليهات والمزارع والقاعات، وتابع حالتها ومواعيد التواصل.',
                  ),
                  TextField(
                    style: TextStyle(fontFamily: 'Cairo', color: p.textPrimary),
                    decoration: p.inputDecoration(
                      label: 'بحث بالاسم أو الهاتف أو المنطقة',
                      prefixIcon: Icons.search_rounded,
                    ),
                    onChanged: (v) => setState(() => _leadSearch = v),
                  ),
                  const SizedBox(height: 10),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        for (final f in const [
                          ('all', 'الكل'),
                          ('new', 'جديد'),
                          ('awaiting_owner_confirmation', 'تأكيد المالك'),
                          ('under_admin_review', 'مراجعة الإدارة'),
                          ('published', 'منشور'),
                          ('rejected', 'مرفوض'),
                        ])
                          Padding(
                            padding: const EdgeInsets.only(left: 6),
                            child: ChoiceChip(
                              label: Text(
                                f.$2,
                                style: TextStyle(
                                  fontFamily: 'Cairo',
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w600,
                                  color: _leadStatusFilter == f.$1
                                      ? RepBrandColors.navy
                                      : p.textPrimary,
                                ),
                              ),
                              selected: _leadStatusFilter == f.$1,
                              selectedColor: RepBrandColors.gold,
                              backgroundColor: p.surface,
                              side: BorderSide(color: p.border),
                              onSelected: (_) =>
                                  setState(() => _leadStatusFilter = f.$1),
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: filtered.isEmpty
                  ? RepEmptyState(
                      icon: Icons.storefront_outlined,
                      title: all.isEmpty
                          ? 'لا يوجد عملاء محتملون بعد'
                          : 'لا توجد نتائج مطابقة للبحث',
                      description: all.isEmpty
                          ? 'ابدأ بتسجيل أول مكتب عقاري أو شاليه أو مزرعة أو قاعة لمتابعتها وحماية استقطابك.'
                          : 'جرّب تغيير نص البحث أو اختيار تصنيف حالة آخر.',
                      actionLabel: (all.isEmpty && rep.status == 'active')
                          ? 'إضافة عميل محتمل'
                          : null,
                      onAction: (all.isEmpty && rep.status == 'active')
                          ? () => _openAddLeadSheet(rep)
                          : null,
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.fromLTRB(16, 6, 16, 92),
                      itemCount: filtered.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 10),
                      itemBuilder: (_, i) {
                        final l = filtered[i];
                        return RepCard(
                          onTap: () => _openLeadDetailSheet(rep, l),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      l.activityName,
                                      style: TextStyle(
                                        fontFamily: 'Cairo',
                                        fontWeight: FontWeight.bold,
                                        fontSize: 15,
                                        color: p.textPrimary,
                                      ),
                                    ),
                                  ),
                                  RepStatusBadge(
                                    label: leadStatusLabelAr(l.leadStatus),
                                    color: leadStatusColor(l.leadStatus),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 6),
                              Wrap(
                                spacing: 12,
                                runSpacing: 4,
                                children: [
                                  Text(
                                    '${activityTypeLabelAr(l.activityType)} • ${l.areaId}',
                                    style: TextStyle(
                                      fontFamily: 'Cairo',
                                      fontSize: 12,
                                      color: p.textSecondary,
                                    ),
                                  ),
                                  LtrTokenText(
                                    l.phone,
                                    style: TextStyle(
                                      fontFamily: 'Cairo',
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                      color: p.goldText,
                                    ),
                                  ),
                                  Text(
                                    'أُضيف: ${formatRepDate(l.createdAt)}',
                                    style: TextStyle(
                                      fontFamily: 'Cairo',
                                      fontSize: 11.5,
                                      color: p.textMuted,
                                    ),
                                  ),
                                ],
                              ),
                              if (l.visitNotes.isNotEmpty) ...[
                                const SizedBox(height: 6),
                                Text(
                                  l.visitNotes,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontFamily: 'Cairo',
                                    fontSize: 12,
                                    color: p.textSecondary,
                                  ),
                                ),
                              ],
                              const SizedBox(height: 10),
                              _buildLeadTimeline(l.leadStatus, p),
                            ],
                          ),
                        );
                      },
                    ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildLeadTimeline(String currentStatus, RepPalette p) {
    const stages = [
      ('new', 'جديد'),
      ('awaiting_owner_confirmation', 'تأكيد المالك'),
      ('under_admin_review', 'مراجعة الإدارة'),
      ('published', 'منشور'),
    ];
    int activeIdx = 0;
    if (currentStatus == 'published') {
      activeIdx = 3;
    } else if ([
      'under_admin_review',
      'approved',
      'completed',
    ].contains(currentStatus)) {
      activeIdx = 2;
    } else if ([
      'awaiting_owner_confirmation',
      'awaiting_data_completion',
      'awaiting_contact',
    ].contains(currentStatus)) {
      activeIdx = 1;
    }

    return Row(
      children: [
        for (int i = 0; i < stages.length; i++) ...[
          Expanded(
            child: Column(
              children: [
                CircleAvatar(
                  radius: 10,
                  backgroundColor: i <= activeIdx
                      ? RepBrandColors.gold
                      : p.border,
                  child: Icon(
                    i <= activeIdx ? Icons.check : Icons.circle,
                    size: 11,
                    color: i <= activeIdx ? RepBrandColors.navy : p.textMuted,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  stages[i].$2,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontFamily: 'Cairo',
                    fontSize: 10,
                    fontWeight: i <= activeIdx
                        ? FontWeight.bold
                        : FontWeight.w500,
                    color: i <= activeIdx ? p.textPrimary : p.textMuted,
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  // ==========================================================================
  // TAB 3: VISITS — REAL FIELD VISITS LOG
  // ==========================================================================
  Widget _buildVisitsTab(RepresentativeProfile rep) {
    final p = RepPalette.of(context);
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: _service.streamVisits(repId: rep.uid),
      builder: (context, snap) {
        if (snap.connectionState == ConnectionState.waiting && !snap.hasData) {
          return const RepLoadingState(label: 'جارٍ تحميل سجل الزيارات...');
        }
        if (snap.hasError) {
          return RepErrorState(
            message: '${snap.error}',
            onRetry: () => setState(() {}),
          );
        }
        final docs = (snap.data?.docs ?? []).toList()
          ..sort((a, b) {
            final am = (a.data()['createdAtMs'] as num?)?.toInt() ?? 0;
            final bm = (b.data()['createdAtMs'] as num?)?.toInt() ?? 0;
            return bm.compareTo(am);
          });

        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            RepSectionHeader(
              title: 'الزيارات الميدانية',
              subtitle:
                  'توثيق الزيارات يمدّد نافذة حماية الاستقطاب من 48 ساعة إلى 14 يوماً.',
              trailing: rep.status == 'active'
                  ? ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: RepBrandColors.navy,
                        foregroundColor: RepBrandColors.pearl,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                      icon: const Icon(
                        Icons.add_location_alt_outlined,
                        size: 18,
                        color: RepBrandColors.gold,
                      ),
                      label: const Text(
                        'تسجيل زيارة',
                        style: TextStyle(
                          fontFamily: 'Cairo',
                          fontWeight: FontWeight.bold,
                          fontSize: 12,
                        ),
                      ),
                      onPressed: () => _openAddVisitDialog(rep),
                    )
                  : null,
            ),
            if (docs.isEmpty)
              RepEmptyState(
                icon: Icons.location_on_outlined,
                title: 'لا توجد زيارات ميدانية مسجلة بعد',
                description:
                    'سجّل زياراتك للمكاتب والشاليهات والمزارع والقاعات لتوثيق تواصلك ومواعيد المتابعة.',
                actionLabel: rep.status == 'active' ? 'تسجيل أول زيارة' : null,
                onAction: rep.status == 'active'
                    ? () => _openAddVisitDialog(rep)
                    : null,
              )
            else
              ...docs.map((d) {
                final v = d.data();
                final dt = parseRepDate(
                  v['visitDateMs'] ?? v['visitDate'] ?? v['createdAtMs'],
                );
                final result = (v['result'] ?? 'زيارة ميدانية').toString();
                final notes = (v['notes'] ?? '').toString();
                final nextDt = parseRepDate(
                  v['nextFollowUpAtMs'] ?? v['nextFollowUpAt'],
                );
                return RepCard(
                  margin: const EdgeInsets.only(bottom: 10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(
                            Icons.place_rounded,
                            color: p.goldText,
                            size: 20,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              result,
                              style: TextStyle(
                                fontFamily: 'Cairo',
                                fontWeight: FontWeight.bold,
                                fontSize: 14,
                                color: p.textPrimary,
                              ),
                            ),
                          ),
                          Text(
                            formatRepDate(dt),
                            style: TextStyle(
                              fontFamily: 'Cairo',
                              fontSize: 11.5,
                              color: p.textMuted,
                            ),
                          ),
                        ],
                      ),
                      if (notes.isNotEmpty) ...[
                        const SizedBox(height: 6),
                        Text(
                          notes,
                          style: TextStyle(
                            fontFamily: 'Cairo',
                            fontSize: 12.5,
                            color: p.textSecondary,
                          ),
                        ),
                      ],
                      if (nextDt != null) ...[
                        const SizedBox(height: 6),
                        RepStatusBadge(
                          label: 'المتابعة القادمة: ${formatRepDate(nextDt)}',
                          color: RepBrandColors.info,
                          icon: Icons.schedule_rounded,
                        ),
                      ],
                    ],
                  ),
                );
              }),
          ],
        );
      },
    );
  }

  // ==========================================================================
  // TAB 4: REFERRALS — QR, COPY/SHARE, PROOF GUIDE & LIVE ATTRIBUTIONS LIST
  // ==========================================================================
  Widget _buildReferralsTab(RepresentativeProfile rep) {
    final p = RepPalette.of(context);
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        const RepSectionHeader(
          title: 'الإحالات ورمز QR',
          subtitle:
              'شارك رابطك أو كودك مع صاحب النشاط ليُنشئ حسابه ويقدّم طلبه بنفسه ويُربط بك تلقائياً.',
        ),
        RepHeroCard(
          child: Column(
            children: [
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: QrImageView(
                  data: rep.effectiveReferralLink,
                  size: 165,
                  eyeStyle: const QrEyeStyle(
                    eyeShape: QrEyeShape.square,
                    color: RepBrandColors.navy,
                  ),
                  dataModuleStyle: const QrDataModuleStyle(
                    dataModuleShape: QrDataModuleShape.square,
                    color: RepBrandColors.navy,
                  ),
                ),
              ),
              const SizedBox(height: 14),
              const Text(
                'كود الإحالة الخاص بك',
                style: TextStyle(
                  fontFamily: 'Cairo',
                  color: Color(0xFFCBD5E1),
                  fontSize: 12,
                ),
              ),
              const SizedBox(height: 4),
              LtrTokenText(
                rep.effectiveShortId,
                style: const TextStyle(
                  fontFamily: 'Cairo',
                  color: RepBrandColors.goldLight,
                  fontSize: 22,
                  fontWeight: FontWeight.bold,
                  letterSpacing: 1.5,
                ),
              ),
              const SizedBox(height: 6),
              LtrTokenText(
                rep.effectiveReferralLink,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontFamily: 'Cairo',
                  color: Color(0xFF94A3B8),
                  fontSize: 11.5,
                ),
              ),
              const SizedBox(height: 14),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                alignment: WrapAlignment.center,
                children: [
                  ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: RepBrandColors.gold,
                      foregroundColor: RepBrandColors.navy,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    icon: const Icon(Icons.copy_rounded, size: 17),
                    label: const Text(
                      'نسخ الكود',
                      style: TextStyle(
                        fontFamily: 'Cairo',
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    onPressed: () {
                      Clipboard.setData(
                        ClipboardData(text: rep.effectiveShortId),
                      );
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text(
                            'تم نسخ كود الإحالة بنجاح',
                            style: TextStyle(fontFamily: 'Cairo'),
                          ),
                        ),
                      );
                    },
                  ),
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: RepBrandColors.pearl,
                      side: BorderSide(
                        color: RepBrandColors.gold.withValues(alpha: 0.6),
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    icon: const Icon(
                      Icons.link_rounded,
                      size: 17,
                      color: RepBrandColors.goldLight,
                    ),
                    label: const Text(
                      'نسخ الرابط',
                      style: TextStyle(
                        fontFamily: 'Cairo',
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    onPressed: () {
                      Clipboard.setData(
                        ClipboardData(text: rep.effectiveReferralLink),
                      );
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text(
                            'تم نسخ رابط الإحالة بنجاح',
                            style: TextStyle(fontFamily: 'Cairo'),
                          ),
                        ),
                      );
                    },
                  ),
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: RepBrandColors.pearl,
                      side: BorderSide(
                        color: RepBrandColors.gold.withValues(alpha: 0.6),
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    icon: const Icon(
                      Icons.share_rounded,
                      size: 17,
                      color: RepBrandColors.goldLight,
                    ),
                    label: const Text(
                      'مشاركة',
                      style: TextStyle(
                        fontFamily: 'Cairo',
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    onPressed: () => Share.share(
                      'انضم إلى منصة عقارات الانبار عبر رابط الإحالة الرسمي:\n${rep.effectiveReferralLink}\nكود المندوب: ${rep.effectiveShortId}',
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        RepCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(Icons.info_outline_rounded, color: p.goldText, size: 19),
                  const SizedBox(width: 8),
                  Text(
                    'كيف يتم إثبات الاستقطاب؟',
                    style: TextStyle(
                      fontFamily: 'Cairo',
                      fontWeight: FontWeight.bold,
                      fontSize: 13.5,
                      color: p.textPrimary,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                '1. الطريقة التلقائية: يفتح صاحب النشاط رابطك أو يُدخل كودك أثناء تقديم طلبه بنفسه.\n'
                '2. التحقق الإداري: إذا قدّم المالك طلبه بدون الكود، تراجع الإدارة الأدلة وتوثّق النسب.\n'
                '3. تُمنع الإحالات المكررة والإحالة الذاتية تلقائياً لحماية حقوق جميع المندوبين.',
                style: TextStyle(
                  fontFamily: 'Cairo',
                  fontSize: 12,
                  color: p.textSecondary,
                  height: 1.5,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),
        const RepSectionHeader(
          title: 'سجل الإحالات والإسناد',
          subtitle:
              'متابعة حالة تأكيد المالك والتحقق الإداري لكل نشاط مرتبط بك.',
        ),
        StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
          stream: _service.streamAttributions(repId: rep.uid),
          builder: (context, snap) {
            if (snap.connectionState == ConnectionState.waiting &&
                !snap.hasData) {
              return const RepLoadingState(label: 'جارٍ تحميل الإحالات...');
            }
            if (snap.hasError) {
              return RepErrorState(
                message: '${snap.error}',
                onRetry: () => setState(() {}),
              );
            }
            final docs = snap.data?.docs ?? [];
            if (docs.isEmpty) {
              return const RepEmptyState(
                icon: Icons.link_off_rounded,
                title: 'لا توجد إحالات مسجلة بعد',
                description:
                    'عندما يقدّم صاحب نشاط طلبه باستخدام رابطك أو كودك، ستظهر حالة الإحالة والتوثيق هنا مباشرةً.',
              );
            }
            return Column(
              children: docs.map((d) {
                final a = d.data();
                final status = (a['attributionStatus'] ?? 'pending').toString();
                final type = (a['activityType'] ?? '').toString();
                final actId = (a['activityId'] ?? d.id).toString();
                final reason = (a['verificationReason'] ??
                        a['adminReason'] ??
                        a['rejectionReason'] ??
                        '')
                    .toString();
                final statusLabel = switch (status) {
                  'owner_confirmed' => 'مؤكدة من المالك',
                  'admin_verified' => 'موثقة من الإدارة',
                  'reassigned' => 'معاد إسنادها',
                  'rejected' => 'مرفوضة',
                  _ => 'قيد المراجعة',
                };
                final statusCol = switch (status) {
                  'owner_confirmed' || 'admin_verified' =>
                    RepBrandColors.success,
                  'rejected' => RepBrandColors.danger,
                  _ => RepBrandColors.warning,
                };
                return RepCard(
                  margin: const EdgeInsets.only(bottom: 10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              '${activityTypeLabelAr(type)} — $actId',
                              style: TextStyle(
                                fontFamily: 'Cairo',
                                fontWeight: FontWeight.bold,
                                fontSize: 13.5,
                                color: p.textPrimary,
                              ),
                            ),
                          ),
                          RepStatusBadge(label: statusLabel, color: statusCol),
                        ],
                      ),
                      if (reason.isNotEmpty) ...[
                        const SizedBox(height: 6),
                        Text(
                          'ملاحظة الإدارة: $reason',
                          style: TextStyle(
                            fontFamily: 'Cairo',
                            fontSize: 12,
                            color: p.textSecondary,
                          ),
                        ),
                      ],
                    ],
                  ),
                );
              }).toList(),
            );
          },
        ),
      ],
    );
  }

  // ==========================================================================
  // TAB 5: COMMISSIONS (STRICTLY READ-ONLY FOR REP)
  // ==========================================================================
  Widget _buildCommissionsTab(RepresentativeProfile rep) {
    final p = RepPalette.of(context);
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: _service.streamCommissions(repId: rep.uid),
      builder: (context, snap) {
        if (snap.connectionState == ConnectionState.waiting && !snap.hasData) {
          return const RepLoadingState(label: 'جارٍ تحميل كشف العمولات...');
        }
        if (snap.hasError) {
          return RepErrorState(
            message: '${snap.error}',
            onRetry: () => setState(() {}),
          );
        }
        final comms = (snap.data?.docs ?? [])
            .map((d) => RepresentativeCommission.fromMap(d.id, d.data()))
            .toList()
          ..sort(
            (a, b) => (b.eligibleAt ?? DateTime(2000)).compareTo(
              a.eligibleAt ?? DateTime(2000),
            ),
          );

        final eligible = comms
            .where((c) => c.status == 'Eligible')
            .fold<int>(0, (s, c) => s + c.commissionAmount);
        final review = comms
            .where(
              (c) =>
                  c.status == 'UnderReview' ||
                  c.status == 'PendingAttributionVerification',
            )
            .fold<int>(0, (s, c) => s + c.commissionAmount);
        final approved = comms
            .where((c) => c.status == 'Approved')
            .fold<int>(0, (s, c) => s + c.commissionAmount);
        final paid = comms
            .where((c) => c.status == 'Paid')
            .fold<int>(0, (s, c) => s + c.commissionAmount);

        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            const RepSectionHeader(
              title: 'كشف العمولات والمستحقات',
              subtitle:
                  'عرض شفاف لعمولاتك المستحقة والمعتمدة والمصروفة (الاعتماد والصرف من اختصاص الإدارة فقط).',
            ),
            GridView.count(
              crossAxisCount: 2,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              mainAxisSpacing: 10,
              crossAxisSpacing: 10,
              childAspectRatio: 1.55,
              children: [
                RepKpiTile(
                  label: 'مستحقة / متوقعة',
                  value: formatIqd(eligible),
                  icon: Icons.hourglass_bottom_rounded,
                  accent: RepBrandColors.gold,
                ),
                RepKpiTile(
                  label: 'قيد المراجعة',
                  value: formatIqd(review),
                  icon: Icons.manage_search_rounded,
                  accent: RepBrandColors.warning,
                ),
                RepKpiTile(
                  label: 'معتمدة للصرف',
                  value: formatIqd(approved),
                  icon: Icons.check_circle_outline_rounded,
                  accent: RepBrandColors.info,
                ),
                RepKpiTile(
                  label: 'مصروفة بالكامل',
                  value: formatIqd(paid),
                  icon: Icons.payments_outlined,
                  accent: RepBrandColors.success,
                ),
              ],
            ),
            const SizedBox(height: 14),
            const RepTariffCard(),
            const SizedBox(height: 16),
            if (comms.isEmpty)
              const RepEmptyState(
                icon: Icons.account_balance_wallet_outlined,
                title: 'لا توجد عمولات مسجلة بعد',
                description:
                    'تُنشأ العمولة تلقائياً فور موافقة الإدارة ونشر النشاط المستقطب فعلياً في التطبيق.',
              )
            else
              ...comms.map(
                (c) => RepCard(
                  margin: const EdgeInsets.only(bottom: 10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              c.activityName,
                              style: TextStyle(
                                fontFamily: 'Cairo',
                                fontWeight: FontWeight.bold,
                                fontSize: 14.5,
                                color: p.textPrimary,
                              ),
                            ),
                          ),
                          RepStatusBadge(
                            label: commissionStatusLabelAr(c.status),
                            color: commissionStatusColor(c.status),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            '${activityTypeLabelAr(c.activityType)} • تاريخ الاستحقاق: ${formatRepDate(c.eligibleAt)}',
                            style: TextStyle(
                              fontFamily: 'Cairo',
                              fontSize: 12,
                              color: p.textSecondary,
                            ),
                          ),
                          Text(
                            formatIqd(c.commissionAmount),
                            style: TextStyle(
                              fontFamily: 'Cairo',
                              fontSize: 14,
                              fontWeight: FontWeight.bold,
                              color: p.goldText,
                            ),
                          ),
                        ],
                      ),
                      if (c.disputeHeld) ...[
                        const SizedBox(height: 6),
                        const RepStatusBadge(
                          label: 'مجمّدة مؤقتاً لوجود نزاع قيد مراجعة الإدارة',
                          color: RepBrandColors.danger,
                          icon: Icons.gavel_rounded,
                        ),
                      ],
                    ],
                  ),
                ),
              ),
          ],
        );
      },
    );
  }

  // ==========================================================================
  // TAB 6: PROFILE — CLEAR IDENTITY, AREAS & ROLE BOUNDARIES
  // ==========================================================================
  Widget _buildProfileTab(RepresentativeProfile rep) {
    final p = RepPalette.of(context);
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        const RepSectionHeader(
          title: 'ملف المندوب الشخصي',
          subtitle: 'بياناتك المعتمدة ومناطق العمل وحدود الصلاحيات.',
        ),
        RepCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _infoRow(p, 'الاسم الكامل', rep.displayName),
              _infoRow(p, 'حالة الحساب', repStatusLabelAr(rep.status)),
              _infoRow(p, 'كود الإحالة', rep.representativeCode, isLtr: true),
              _infoRow(
                p,
                'رقم الهاتف',
                rep.phone.isEmpty ? 'غير مسجل' : rep.phone,
                isLtr: true,
              ),
              _infoRow(
                p,
                'المناطق المسندة',
                rep.assignedAreas.isEmpty
                    ? 'غير محددة'
                    : rep.assignedAreas.join('، '),
              ),
              _infoRow(
                p,
                'الهدف الشهري',
                '${rep.monthlyTarget} نشاط منشور',
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        RepCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(Icons.shield_outlined, color: p.goldText, size: 19),
                  const SizedBox(width: 8),
                  Text(
                    'ضوابط عمل المندوب',
                    style: TextStyle(
                      fontFamily: 'Cairo',
                      fontWeight: FontWeight.bold,
                      color: p.textPrimary,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                '• صاحب النشاط وحده ينشئ حسابه ويقدّم طلب نشاطه ويديره.\n'
                '• لا يمكن للمندوب اعتماد أو نشر الأنشطة أو اعتماد/صرف عمولاته.\n'
                '• جميع بياناتك معزولة بالكامل ولا يمكن لأي مندوب آخر الاطلاع عليها.',
                style: TextStyle(
                  fontFamily: 'Cairo',
                  fontSize: 12,
                  color: p.textSecondary,
                  height: 1.5,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _infoRow(
    RepPalette p,
    String label,
    String value, {
    bool isLtr = false,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            label,
            style: TextStyle(
              fontFamily: 'Cairo',
              fontSize: 12.5,
              color: p.textSecondary,
            ),
          ),
          const SizedBox(width: 12),
          Flexible(
            child: isLtr
                ? LtrTokenText(
                    value,
                    style: TextStyle(
                      fontFamily: 'Cairo',
                      fontSize: 13,
                      fontWeight: FontWeight.bold,
                      color: p.textPrimary,
                    ),
                  )
                : Text(
                    value,
                    textAlign: TextAlign.left,
                    style: TextStyle(
                      fontFamily: 'Cairo',
                      fontSize: 13,
                      fontWeight: FontWeight.bold,
                      color: p.textPrimary,
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  // ==========================================================================
  // INTERACTIVE SHEETS & DIALOGS (REAL BACKEND ACTIONS)
  // ==========================================================================
  Future<void> _openLeadDetailSheet(
    RepresentativeProfile rep,
    RepresentativeLead lead,
  ) async {
    final p = RepPalette.of(context);
    final notesCtrl = TextEditingController(text: lead.visitNotes);
    DateTime? nextFollowUp = lead.nextFollowUpAt;
    bool saving = false;

    await showRepModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: p.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => Directionality(
          textDirection: TextDirection.rtl,
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              18,
              18,
              18,
              MediaQuery.of(ctx).viewInsets.bottom + 20,
            ),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          lead.activityName,
                          style: TextStyle(
                            fontFamily: 'Cairo',
                            fontSize: 16.5,
                            fontWeight: FontWeight.bold,
                            color: p.textPrimary,
                          ),
                        ),
                      ),
                      RepStatusBadge(
                        label: leadStatusLabelAr(lead.leadStatus),
                        color: leadStatusColor(lead.leadStatus),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'المالك: ${lead.ownerName} • ${activityTypeLabelAr(lead.activityType)} • ${lead.areaId}',
                    style: TextStyle(
                      fontFamily: 'Cairo',
                      fontSize: 12.5,
                      color: p.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 4),
                  LtrTokenText(
                    lead.phone,
                    style: TextStyle(
                      fontFamily: 'Cairo',
                      fontSize: 13,
                      fontWeight: FontWeight.bold,
                      color: p.goldText,
                    ),
                  ),
                  const SizedBox(height: 14),
                  _buildLeadTimeline(lead.leadStatus, p),
                  const SizedBox(height: 16),
                  TextField(
                    controller: notesCtrl,
                    maxLines: 3,
                    style: TextStyle(fontFamily: 'Cairo', color: p.textPrimary),
                    decoration: p.inputDecoration(label: 'ملاحظات المتابعة'),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () async {
                            final picked = await showDatePicker(
                              context: ctx,
                              initialDate:
                                  nextFollowUp ??
                                  DateTime.now().add(const Duration(days: 2)),
                              firstDate: DateTime.now(),
                              lastDate: DateTime.now().add(
                                const Duration(days: 90),
                              ),
                            );
                            if (picked != null) {
                              setS(() => nextFollowUp = picked);
                            }
                          },
                          icon: Icon(
                            Icons.calendar_today_outlined,
                            size: 16,
                            color: p.goldText,
                          ),
                          label: Text(
                            nextFollowUp == null
                                ? 'تحديد موعد متابعة'
                                : 'المتابعة: ${formatRepDate(nextFollowUp)}',
                            style: TextStyle(
                              fontFamily: 'Cairo',
                              fontSize: 12,
                              color: p.textPrimary,
                            ),
                          ),
                        ),
                      ),
                      if (rep.status == 'active') ...[
                        const SizedBox(width: 8),
                        OutlinedButton.icon(
                          onPressed: () {
                            Navigator.pop(ctx);
                            _openAddVisitDialog(rep, leadId: lead.leadId);
                          },
                          icon: Icon(
                            Icons.add_location_alt_outlined,
                            size: 16,
                            color: p.goldText,
                          ),
                          label: Text(
                            'تسجيل زيارة',
                            style: TextStyle(
                              fontFamily: 'Cairo',
                              fontSize: 12,
                              color: p.textPrimary,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 14),
                  if (rep.status == 'active')
                    SizedBox(
                      width: double.infinity,
                      child: ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: RepBrandColors.navy,
                          foregroundColor: RepBrandColors.pearl,
                          padding: const EdgeInsets.symmetric(vertical: 13),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        onPressed: saving
                            ? null
                            : () async {
                                setS(() => saving = true);
                                try {
                                  await _service.updateLead({
                                    'leadId': lead.leadId,
                                    'visitNotes': notesCtrl.text.trim(),
                                    if (nextFollowUp != null)
                                      'nextFollowUpAtMs':
                                          nextFollowUp!.millisecondsSinceEpoch,
                                  });
                                  if (ctx.mounted) Navigator.pop(ctx);
                                  if (mounted) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      const SnackBar(
                                        content: Text(
                                          'تم تحديث بيانات العميل بنجاح',
                                          style: TextStyle(fontFamily: 'Cairo'),
                                        ),
                                      ),
                                    );
                                  }
                                } catch (e) {
                                  setS(() => saving = false);
                                  if (mounted) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(
                                        content: Text(
                                          'تعذّر التحديث: $e',
                                          style: const TextStyle(
                                            fontFamily: 'Cairo',
                                          ),
                                        ),
                                      ),
                                    );
                                  }
                                }
                              },
                        child: Text(
                          saving ? 'جارٍ الحفظ...' : 'حفظ التحديثات',
                          style: const TextStyle(
                            fontFamily: 'Cairo',
                            fontWeight: FontWeight.bold,
                            color: RepBrandColors.gold,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    notesCtrl.dispose();
  }

  Future<void> _openAddLeadSheet(RepresentativeProfile rep) async {
    final p = RepPalette.of(context);
    final formKey = GlobalKey<FormState>();
    final nameCtrl = TextEditingController();
    final ownerCtrl = TextEditingController();
    final phoneCtrl = TextEditingController();
    final addressCtrl = TextEditingController();
    final notesCtrl = TextEditingController();
    String activityType = 'office';
    String areaId = rep.assignedAreas.isNotEmpty
        ? rep.assignedAreas.first
        : 'ramadi';
    bool saving = false;

    await showRepModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: p.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => Directionality(
          textDirection: TextDirection.rtl,
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              18,
              18,
              18,
              MediaQuery.of(ctx).viewInsets.bottom + 20,
            ),
            child: Form(
              key: formKey,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'إضافة عميل محتمل جديد',
                      style: TextStyle(
                        fontFamily: 'Cairo',
                        fontSize: 16.5,
                        fontWeight: FontWeight.bold,
                        color: p.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<String>(
                      initialValue: activityType,
                      dropdownColor: p.surface,
                      style: TextStyle(
                        fontFamily: 'Cairo',
                        color: p.textPrimary,
                      ),
                      decoration: p.inputDecoration(label: 'نوع النشاط'),
                      items: const [
                        DropdownMenuItem(
                          value: 'office',
                          child: Text('مكتب عقاري (5,000 د.ع)'),
                        ),
                        DropdownMenuItem(
                          value: 'chalet',
                          child: Text('شاليه (7,500 د.ع)'),
                        ),
                        DropdownMenuItem(
                          value: 'farm',
                          child: Text('مزرعة (7,500 د.ع)'),
                        ),
                        DropdownMenuItem(
                          value: 'hall',
                          child: Text('قاعة مناسبات (10,000 د.ع)'),
                        ),
                      ],
                      onChanged: (v) =>
                          setS(() => activityType = v ?? 'office'),
                    ),
                    const SizedBox(height: 10),
                    TextFormField(
                      controller: nameCtrl,
                      style: TextStyle(
                        fontFamily: 'Cairo',
                        color: p.textPrimary,
                      ),
                      decoration: p.inputDecoration(label: 'اسم النشاط'),
                      validator: (v) =>
                          (v == null || v.trim().isEmpty) ? 'مطلوب' : null,
                    ),
                    const SizedBox(height: 10),
                    TextFormField(
                      controller: ownerCtrl,
                      style: TextStyle(
                        fontFamily: 'Cairo',
                        color: p.textPrimary,
                      ),
                      decoration: p.inputDecoration(label: 'اسم المالك'),
                      validator: (v) =>
                          (v == null || v.trim().isEmpty) ? 'مطلوب' : null,
                    ),
                    const SizedBox(height: 10),
                    Directionality(
                      textDirection: TextDirection.ltr,
                      child: TextFormField(
                        controller: phoneCtrl,
                        keyboardType: TextInputType.phone,
                        style: TextStyle(
                          fontFamily: 'Cairo',
                          color: p.textPrimary,
                        ),
                        decoration: p.inputDecoration(
                          label: 'رقم الهاتف العراقي',
                          hint: '078XXXXXXXX',
                        ),
                        validator: (v) =>
                            (v == null || v.trim().length < 10) ? 'مطلوب' : null,
                      ),
                    ),
                    const SizedBox(height: 10),
                    if (rep.assignedAreas.isNotEmpty) ...[
                      DropdownButtonFormField<String>(
                        initialValue: rep.assignedAreas.contains(areaId)
                            ? areaId
                            : rep.assignedAreas.first,
                        dropdownColor: p.surface,
                        style: TextStyle(
                          fontFamily: 'Cairo',
                          color: p.textPrimary,
                        ),
                        decoration: p.inputDecoration(label: 'المنطقة'),
                        items: rep.assignedAreas
                            .map(
                              (a) => DropdownMenuItem(
                                value: a,
                                child: Text(a),
                              ),
                            )
                            .toList(),
                        onChanged: (v) {
                          if (v != null && v.isNotEmpty) {
                            setS(() => areaId = v);
                          }
                        },
                      ),
                      const SizedBox(height: 10),
                    ],
                    TextFormField(
                      controller: addressCtrl,
                      style: TextStyle(
                        fontFamily: 'Cairo',
                        color: p.textPrimary,
                      ),
                      decoration: p.inputDecoration(label: 'العنوان / المنطقة'),
                      validator: (v) =>
                          (v == null || v.trim().isEmpty) ? 'العنوان مطلوب' : null,
                    ),
                    const SizedBox(height: 10),
                    TextFormField(
                      controller: notesCtrl,
                      maxLines: 2,
                      style: TextStyle(
                        fontFamily: 'Cairo',
                        color: p.textPrimary,
                      ),
                      decoration: p.inputDecoration(label: 'ملاحظات (اختياري)'),
                    ),
                    const SizedBox(height: 14),
                    SizedBox(
                      width: double.infinity,
                      child: ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: RepBrandColors.navy,
                          foregroundColor: RepBrandColors.pearl,
                          padding: const EdgeInsets.symmetric(vertical: 13),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        onPressed: saving
                            ? null
                            : () async {
                                if (!formKey.currentState!.validate()) return;
                                setS(() => saving = true);
                                final draftId =
                                    'lead_${DateTime.now().millisecondsSinceEpoch}';
                                final payload = {
                                  'activityName': nameCtrl.text.trim(),
                                  'activityType': activityType,
                                  'ownerName': ownerCtrl.text.trim(),
                                  'phone': phoneCtrl.text.trim(),
                                  'areaId': areaId,
                                  'address': addressCtrl.text.trim(),
                                  'visitNotes': notesCtrl.text.trim(),
                                  'clientDraftId': draftId,
                                };
                                try {
                                  await _service.createLead(payload);
                                  if (ctx.mounted) Navigator.pop(ctx);
                                  if (mounted) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      const SnackBar(
                                        content: Text(
                                          'تم تسجيل العميل المحتمل بنجاح',
                                          style: TextStyle(fontFamily: 'Cairo'),
                                        ),
                                      ),
                                    );
                                  }
                                } catch (e) {
                                  final isNonRetryable = e is FirebaseFunctionsException &&
                                      const [
                                        'invalid-argument',
                                        'already-exists',
                                        'failed-precondition',
                                        'permission-denied',
                                        'resource-exhausted',
                                        'unauthenticated',
                                      ].contains(e.code);
                                  if (isNonRetryable) {
                                    setS(() => saving = false);
                                    if (mounted) {
                                      ScaffoldMessenger.of(context).showSnackBar(
                                        SnackBar(
                                          backgroundColor: const Color(0xFFDC2626),
                                          content: Text(
                                            e.message ?? 'تعذر حفظ العميل المحتمل',
                                            style: const TextStyle(fontFamily: 'Cairo'),
                                          ),
                                        ),
                                      );
                                    }
                                    return;
                                  }
                                  await RepresentativeService.saveOfflineDraft(
                                    kind: 'lead',
                                    payload: payload,
                                  );
                                  await _refreshOfflineCount();
                                  if (ctx.mounted) Navigator.pop(ctx);
                                  if (mounted) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      const SnackBar(
                                        content: Text(
                                          'حُفظت الفرصة كمسودة محلية وستتم مزامنتها تلقائياً.',
                                          style: TextStyle(fontFamily: 'Cairo'),
                                        ),
                                      ),
                                    );
                                  }
                                }
                              },
                        child: Text(
                          saving ? 'جارٍ الحفظ...' : 'حفظ العميل المحتمل',
                          style: const TextStyle(
                            fontFamily: 'Cairo',
                            fontWeight: FontWeight.bold,
                            color: RepBrandColors.gold,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
    nameCtrl.dispose();
    ownerCtrl.dispose();
    phoneCtrl.dispose();
    addressCtrl.dispose();
    notesCtrl.dispose();
  }

  Future<void> _openAddVisitDialog(
    RepresentativeProfile rep, {
    String? leadId,
  }) async {
    final p = RepPalette.of(context);
    final resultCtrl = TextEditingController(text: 'مهتم بالتسجيل');
    final notesCtrl = TextEditingController();
    bool saving = false;

    await showRepDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => Directionality(
          textDirection: TextDirection.rtl,
          child: AlertDialog(
            backgroundColor: p.surface,
            title: Text(
              'تسجيل زيارة ميدانية',
              style: TextStyle(
                fontFamily: 'Cairo',
                fontWeight: FontWeight.bold,
                color: p.textPrimary,
              ),
            ),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: resultCtrl,
                    style: TextStyle(fontFamily: 'Cairo', color: p.textPrimary),
                    decoration: p.inputDecoration(label: 'نتيجة الزيارة'),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: notesCtrl,
                    maxLines: 3,
                    style: TextStyle(fontFamily: 'Cairo', color: p.textPrimary),
                    decoration: p.inputDecoration(label: 'تفاصيل وملاحظات'),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: saving ? null : () => Navigator.pop(ctx),
                child: Text(
                  'إلغاء',
                  style: TextStyle(
                    fontFamily: 'Cairo',
                    color: p.textSecondary,
                  ),
                ),
              ),
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: RepBrandColors.navy,
                  foregroundColor: RepBrandColors.gold,
                ),
                onPressed: saving
                    ? null
                    : () async {
                        if (resultCtrl.text.trim().isEmpty) return;
                        setS(() => saving = true);
                        try {
                          await _service.addVisit({
                            if (leadId != null) 'leadId': leadId,
                            'result': resultCtrl.text.trim(),
                            'notes': notesCtrl.text.trim(),
                            'clientDraftId':
                                'visit_${DateTime.now().millisecondsSinceEpoch}',
                          });
                          if (ctx.mounted) Navigator.pop(ctx);
                          if (mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text(
                                  'تم تسجيل الزيارة الميدانية بنجاح',
                                  style: TextStyle(fontFamily: 'Cairo'),
                                ),
                              ),
                            );
                          }
                        } catch (e) {
                          setS(() => saving = false);
                          if (mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text(
                                  'تعذّر تسجيل الزيارة: $e',
                                  style: const TextStyle(fontFamily: 'Cairo'),
                                ),
                              ),
                            );
                          }
                        }
                      },
                child: Text(
                  saving ? 'جارٍ الحفظ...' : 'حفظ الزيارة',
                  style: const TextStyle(
                    fontFamily: 'Cairo',
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    resultCtrl.dispose();
    notesCtrl.dispose();
  }
}
