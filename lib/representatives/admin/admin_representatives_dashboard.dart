import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import '../../core/widgets/admin_section_nav_bar.dart';
import '../../screens/admin/users_management_screen.dart';
import '../models/representative_models.dart';
import '../services/representative_export_service.dart';
import '../services/representative_service.dart';
import '../widgets/rep_ui_kit.dart';
import 'admin_audit_logs_tab.dart';
import 'admin_join_requests_tab.dart';
import 'admin_rep_detail_screen.dart';
import 'admin_tariff_tab.dart';

/// Premium Editorial Admin Representatives Management Console ("إدارة المندوبين").
/// Full adaptive Light & Dark mode contrast, 6 live tabs covering KPIs & Reports,
/// Reps List, Leads & Method B Attribution Verification, Commissions & Payouts,
/// Areas / Tariff / Disputes, and Immutable Audit Logs.
class AdminRepresentativesDashboard extends StatefulWidget {
  const AdminRepresentativesDashboard({super.key});

  /// Client-side pre-check matching `adminVerifyAttribution` evidence & self-action rules.
  static String? validateManualAttributionDecision({
    required String activityId,
    required String decision,
    required String reason,
    required String evidenceSummary,
    String? representativeId,
    String? currentActorUid,
  }) {
    if (activityId.trim().isEmpty) {
      return 'يرجى إدخال معرّف النشاط (ID).';
    }
    if (reason.trim().isEmpty) {
      return 'السبب الإداري إلزامي قبل تنفيذ القرار.';
    }
    if (decision == 'approve' || decision == 'reassign') {
      final rep = (representativeId ?? '').trim();
      if (rep.isEmpty) {
        return 'يرجى إدخال معرّف المندوب المستهدف (UID).';
      }
      if (currentActorUid != null && rep == currentActorUid) {
        return 'لا يمكن للمدير اعتماد أو إسناد استقطاب لحسابه الشخصي.';
      }
      if (evidenceSummary.trim().length < 10) {
        return 'يجب كتابة ملخص دليل استقطاب واضح (10 أحرف على الأقل) قبل اعتماد أو إعادة إسناد الإحالة.';
      }
    }
    return null;
  }

  @override
  State<AdminRepresentativesDashboard> createState() =>
      _AdminRepresentativesDashboardState();
}

class _AdminRepresentativesDashboardState
    extends State<AdminRepresentativesDashboard>
    with SingleTickerProviderStateMixin {
  final _service = RepresentativeService();
  late final TabController _tabCtrl;

  String _periodFilter = 'all';
  String _typeFilter = 'all';
  String _repSearch = '';
  String _repStatusFilter = 'all';
  String _leadSearch = '';
  String _commStatusFilter = 'all';

  @override
  void initState() {
    super.initState();
    _tabCtrl = TabController(length: 8, vsync: this);
    _tabCtrl.addListener(() {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _tabCtrl.dispose();
    super.dispose();
  }

  bool _matchesPeriod(DateTime? dt) {
    if (_periodFilter == 'all' || dt == null) return true;
    final now = DateTime.now();
    switch (_periodFilter) {
      case 'today':
        return dt.year == now.year &&
            dt.month == now.month &&
            dt.day == now.day;
      case 'week':
        return now.difference(dt).inDays <= 7;
      case 'month':
        return dt.year == now.year && dt.month == now.month;
      case 'year':
        return dt.year == now.year;
      default:
        return true;
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = RepPalette.of(context);
    return RepThemeScope(
      child: Directionality(
        textDirection: TextDirection.rtl,
        child: Scaffold(
        backgroundColor: p.scaffoldBg,
        appBar: AppBar(
          backgroundColor: RepBrandColors.navy,
          foregroundColor: RepBrandColors.pearl,
          elevation: 0,
          title: const Text(
            'إدارة المندوبين — عقارات الانبار',
            style: TextStyle(
              fontFamily: 'Cairo',
              fontWeight: FontWeight.bold,
              fontSize: 15.5,
              color: Colors.white,
            ),
          ),
        ),
        body: Column(
          children: [
            _buildSectionsNavBar(),
            Expanded(
              child: TabBarView(
                controller: _tabCtrl,
                children: [
                  _buildOverviewTab(),
                  AdminJoinRequestsTab(service: _service),
                  _buildRepsListTab(),
                  _buildLeadsTab(),
                  _buildCommissionsTab(),
                  AdminTariffTab(service: _service),
                  _buildAreasAndDisputesTab(),
                  AdminAuditLogsTab(service: _service),
                ],
              ),
            ),
          ],
        ),
      ),
      ),
    );
  }

  Widget _buildSectionsNavBar() {
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: FirebaseFirestore.instance
          .collection('representative_applications')
          .where('status', isEqualTo: 'pending')
          .snapshots(),
      builder: (context, pendingSnap) {
        final pendingCount = pendingSnap.data?.docs.length ?? 0;
        final items = <AdminSectionNavItem>[
          const AdminSectionNavItem(
            id: '0',
            itemKey: Key('rep_admin_nav_0'),
            icon: Icons.insights_outlined,
            activeIcon: Icons.insights_rounded,
            title: 'المؤشرات',
          ),
          AdminSectionNavItem(
            id: '1',
            itemKey: const Key('rep_admin_nav_1'),
            icon: Icons.person_add_alt_1_outlined,
            activeIcon: Icons.person_add_alt_1_rounded,
            title: 'طلبات الانضمام',
            badgeCount: pendingCount,
            alertBadge: pendingCount > 0,
          ),
          const AdminSectionNavItem(
            id: '2',
            itemKey: Key('rep_admin_nav_2'),
            icon: Icons.groups_outlined,
            activeIcon: Icons.groups_rounded,
            title: 'المندوبون',
          ),
          const AdminSectionNavItem(
            id: '3',
            itemKey: Key('rep_admin_nav_3'),
            icon: Icons.handshake_outlined,
            activeIcon: Icons.handshake_rounded,
            title: 'العملاء والإسناد',
          ),
          const AdminSectionNavItem(
            id: '4',
            itemKey: Key('rep_admin_nav_4'),
            icon: Icons.account_balance_wallet_outlined,
            activeIcon: Icons.account_balance_wallet_rounded,
            title: 'العمولات والمالية',
          ),
          const AdminSectionNavItem(
            id: '5',
            itemKey: Key('rep_admin_nav_5'),
            icon: Icons.tune_outlined,
            activeIcon: Icons.tune_rounded,
            title: 'التعرفة',
          ),
          const AdminSectionNavItem(
            id: '6',
            itemKey: Key('rep_admin_nav_6'),
            icon: Icons.map_outlined,
            activeIcon: Icons.map_rounded,
            title: 'المناطق والنزاعات',
          ),
          const AdminSectionNavItem(
            id: '7',
            itemKey: Key('rep_admin_nav_7'),
            icon: Icons.history_outlined,
            activeIcon: Icons.history_rounded,
            title: 'سجل العمليات',
          ),
        ];

        return AdminSectionNavBar(
          key: const Key('reps_section_nav_bar'),
          items: items,
          selectedId: '${_tabCtrl.index}',
          onSelected: (id) {
            final idx = int.tryParse(id);
            if (idx != null && idx >= 0 && idx < 8) {
              _tabCtrl.animateTo(idx);
            }
          },
        );
      },
    );
  }

  // ==========================================================================
  // TAB 1: OVERVIEW KPIs, FILTERS & EXPORT REPORTS
  // ==========================================================================
  Widget _buildOverviewTab() {
    final p = RepPalette.of(context);
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: _service.streamRepresentatives(),
      builder: (context, repsSnap) {
        return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
          stream: _cachedLeadsStream,
          builder: (context, leadsSnap) {
            return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
              stream: _service.streamCommissions(),
              builder: (context, commSnap) {
                if (repsSnap.hasError ||
                    leadsSnap.hasError ||
                    commSnap.hasError) {
                  return RepErrorState(
                    message:
                        '${repsSnap.error ?? leadsSnap.error ?? commSnap.error}',
                    onRetry: () => setState(() {}),
                  );
                }
                if (repsSnap.connectionState == ConnectionState.waiting &&
                    !repsSnap.hasData) {
                  return const RepLoadingState(
                    label: 'جارٍ تحميل مؤشرات نظام المندوبين...',
                  );
                }

                final reps = (repsSnap.data?.docs ?? [])
                    .map((d) => RepresentativeProfile.fromMap(d.id, d.data()))
                    .toList();
                final leads = (leadsSnap.data?.docs ?? [])
                    .map((d) => RepresentativeLead.fromMap(d.id, d.data()))
                    .where(
                      (l) =>
                          _matchesPeriod(l.createdAt) &&
                          (_typeFilter == 'all' ||
                              l.activityType == _typeFilter),
                    )
                    .toList();
                final comms = (commSnap.data?.docs ?? [])
                    .map(
                      (d) => RepresentativeCommission.fromMap(d.id, d.data()),
                    )
                    .where(
                      (c) =>
                          _matchesPeriod(c.eligibleAt) &&
                          (_typeFilter == 'all' ||
                              c.activityType == _typeFilter),
                    )
                    .toList();

                final activeReps = reps
                    .where((r) => r.status == 'active')
                    .length;
                final suspendedReps = reps
                    .where((r) => r.status == 'suspended')
                    .length;
                final publishedCount = leads
                    .where((l) => l.leadStatus == 'published')
                    .length;
                final eligibleSum = comms
                    .where(
                      (c) =>
                          c.status == 'Eligible' || c.status == 'UnderReview',
                    )
                    .fold<int>(0, (s, c) => s + c.commissionAmount);
                final approvedSum = comms
                    .where((c) => c.status == 'Approved')
                    .fold<int>(0, (s, c) => s + c.commissionAmount);
                final paidSum = comms
                    .where((c) => c.status == 'Paid')
                    .fold<int>(0, (s, c) => s + c.commissionAmount);

                final typeCounts = <String, int>{
                  'office': 0,
                  'chalet': 0,
                  'farm': 0,
                  'hall': 0,
                };
                for (final l in leads) {
                  typeCounts[l.activityType] =
                      (typeCounts[l.activityType] ?? 0) + 1;
                }

                return ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    RepHeroCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'لوحة تحكم إدارة المندوبين',
                            style: TextStyle(
                              fontFamily: 'Cairo',
                              fontSize: 17,
                              fontWeight: FontWeight.bold,
                              color: RepBrandColors.pearl,
                            ),
                          ),
                          const SizedBox(height: 4),
                          const Text(
                            'متابعة فورية لأداء المندوبين، التحقق من الإحالات، اعتماد العمولات، وسجل التدقيق.',
                            style: TextStyle(
                              fontFamily: 'Cairo',
                              fontSize: 12.5,
                              color: Color(0xFFCBD5E1),
                            ),
                          ),
                          const SizedBox(height: 14),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              ElevatedButton.icon(
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: RepBrandColors.gold,
                                  foregroundColor: RepBrandColors.navy,
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                ),
                                icon: const Icon(
                                  Icons.table_chart_outlined,
                                  size: 17,
                                ),
                                label: const Text(
                                  'تصدير CSV (Excel)',
                                  style: TextStyle(
                                    fontFamily: 'Cairo',
                                    fontWeight: FontWeight.bold,
                                    fontSize: 12,
                                  ),
                                ),
                                onPressed: () =>
                                    _exportRepsCsv(reps, comms),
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
                                  Icons.picture_as_pdf_outlined,
                                  size: 17,
                                  color: RepBrandColors.goldLight,
                                ),
                                label: const Text(
                                  'تقرير PDF عربي',
                                  style: TextStyle(
                                    fontFamily: 'Cairo',
                                    fontWeight: FontWeight.bold,
                                    fontSize: 12,
                                  ),
                                ),
                                onPressed: () =>
                                    _exportOverviewPdf(reps, comms),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),

                    // Period & Activity Type Filters
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final f in const [
                          ('all', 'كل الفترات'),
                          ('today', 'اليوم'),
                          ('week', 'الأسبوع'),
                          ('month', 'الشهر'),
                          ('year', 'السنة'),
                        ])
                          ChoiceChip(
                            label: Text(
                              f.$2,
                              style: TextStyle(
                                fontFamily: 'Cairo',
                                fontSize: 11.5,
                                fontWeight: FontWeight.w600,
                                color: _periodFilter == f.$1
                                    ? RepBrandColors.navy
                                    : p.textPrimary,
                              ),
                            ),
                            selected: _periodFilter == f.$1,
                            selectedColor: RepBrandColors.gold,
                            backgroundColor: p.surface,
                            side: BorderSide(color: p.border),
                            onSelected: (_) =>
                                setState(() => _periodFilter = f.$1),
                          ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final t in const [
                          ('all', 'كل الأنشطة'),
                          ('office', 'مكاتب'),
                          ('chalet', 'شاليهات'),
                          ('farm', 'مزارع'),
                          ('hall', 'قاعات'),
                        ])
                          ChoiceChip(
                            label: Text(
                              t.$2,
                              style: TextStyle(
                                fontFamily: 'Cairo',
                                fontSize: 11.5,
                                fontWeight: FontWeight.w600,
                                color: _typeFilter == t.$1
                                    ? RepBrandColors.navy
                                    : p.textPrimary,
                              ),
                            ),
                            selected: _typeFilter == t.$1,
                            selectedColor: RepBrandColors.gold,
                            backgroundColor: p.surface,
                            side: BorderSide(color: p.border),
                            onSelected: (_) =>
                                setState(() => _typeFilter = t.$1),
                          ),
                      ],
                    ),
                    const SizedBox(height: 16),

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
                              label: 'المندوبون النشطون',
                              value: '$activeReps',
                              icon: Icons.badge_outlined,
                              accent: RepBrandColors.success,
                              caption:
                                  'الإجمالي: ${reps.length} | موقوف: $suspendedReps',
                            ),
                            RepKpiTile(
                              label: 'العملاء والأنشطة',
                              value: '${leads.length}',
                              icon: Icons.storefront_outlined,
                              accent: RepBrandColors.info,
                              caption: 'منشورة فعلياً: $publishedCount',
                            ),
                            RepKpiTile(
                              label: 'عمولات مستحقة ومراجعة',
                              value: formatIqd(eligibleSum),
                              icon: Icons.pending_actions_rounded,
                              accent: RepBrandColors.warning,
                              caption: 'معتمدة للصرف: ${formatIqd(approvedSum)}',
                            ),
                            RepKpiTile(
                              label: 'العمولات المصروفة',
                              value: formatIqd(paidSum),
                              icon: Icons.payments_outlined,
                              accent: RepBrandColors.success,
                              caption: 'عدد العمولات: ${comms.length}',
                            ),
                          ],
                        );
                      },
                    ),
                    const SizedBox(height: 16),
                    RepCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'توزيع العملاء حسب نوع النشاط',
                            style: TextStyle(
                              fontFamily: 'Cairo',
                              fontWeight: FontWeight.bold,
                              fontSize: 13.5,
                              color: p.textPrimary,
                            ),
                          ),
                          const SizedBox(height: 10),
                          for (final entry in typeCounts.entries)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 8),
                              child: Row(
                                children: [
                                  SizedBox(
                                    width: 96,
                                    child: Text(
                                      activityTypeLabelAr(entry.key),
                                      style: TextStyle(
                                        fontFamily: 'Cairo',
                                        fontSize: 12.5,
                                        color: p.textSecondary,
                                      ),
                                    ),
                                  ),
                                  Expanded(
                                    child: ClipRRect(
                                      borderRadius: BorderRadius.circular(6),
                                      child: LinearProgressIndicator(
                                        value: leads.isEmpty
                                            ? 0
                                            : entry.value / leads.length,
                                        minHeight: 8,
                                        backgroundColor: p.surfaceElevated,
                                        valueColor:
                                            const AlwaysStoppedAnimation(
                                              RepBrandColors.gold,
                                            ),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  Text(
                                    '${entry.value}',
                                    style: TextStyle(
                                      fontFamily: 'Cairo',
                                      fontWeight: FontWeight.bold,
                                      color: p.textPrimary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),
                    const RepTariffCard(),
                  ],
                );
              },
            );
          },
        );
      },
    );
  }

  late final Stream<QuerySnapshot<Map<String, dynamic>>> _cachedRepsStream =
      _service.streamRepresentatives();
  late final Stream<QuerySnapshot<Map<String, dynamic>>> _cachedLeadsStream =
      _service.streamLeads();

  // ==========================================================================
  // TAB 2: REPRESENTATIVES LIST + DIRECT PROMOTE LINK
  // ==========================================================================
  Widget _buildRepsListTab() {
    final p = RepPalette.of(context);
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: _cachedRepsStream,
      builder: (context, snap) {
        if (snap.connectionState == ConnectionState.waiting && !snap.hasData) {
          return const RepLoadingState(label: 'جارٍ تحميل قائمة المندوبين...');
        }
        if (snap.hasError) {
          return RepErrorState(
            message: '${snap.error}',
            onRetry: () => setState(() {}),
          );
        }
        final all = (snap.data?.docs ?? [])
            .map((d) => RepresentativeProfile.fromMap(d.id, d.data()))
            .toList();
        final filtered = all.where((r) {
          if (_repStatusFilter != 'all' && r.status != _repStatusFilter) {
            return false;
          }
          final q = _repSearch.trim().toLowerCase();
          if (q.isEmpty) return true;
          return r.displayName.toLowerCase().contains(q) ||
              r.representativeCode.toLowerCase().contains(q) ||
              r.phone.contains(q);
        }).toList();

        return Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
              child: Column(
                children: [
                  RepSectionHeader(
                    title: 'قائمة المندوبين',
                    subtitle:
                        'إدارة المندوبين، تعديل المناطق، الإيقاف/التفعيل، أو ترقية مستخدم قائم بنفس UID.',
                    trailing: ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: RepBrandColors.navy,
                        foregroundColor: RepBrandColors.pearl,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                      icon: const Icon(
                        Icons.person_add_alt_1_outlined,
                        size: 17,
                        color: RepBrandColors.gold,
                      ),
                      label: const Text(
                        'ترقية مستخدم',
                        style: TextStyle(
                          fontFamily: 'Cairo',
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      onPressed: () => Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => const UsersManagementScreen(),
                        ),
                      ),
                    ),
                  ),
                  TextField(
                    style: TextStyle(fontFamily: 'Cairo', color: p.textPrimary),
                    decoration: p.inputDecoration(
                      label: 'بحث بالاسم أو الكود أو الهاتف',
                      prefixIcon: Icons.search_rounded,
                    ),
                    onChanged: (v) => setState(() => _repSearch = v),
                  ),
                  const SizedBox(height: 8),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        for (final f in const [
                          ('all', 'الكل'),
                          ('active', 'نشط'),
                          ('suspended', 'موقوف'),
                          ('inactive', 'غير نشط'),
                          ('terminated', 'منتهي'),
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
                                  color: _repStatusFilter == f.$1
                                      ? RepBrandColors.navy
                                      : p.textPrimary,
                                ),
                              ),
                              selected: _repStatusFilter == f.$1,
                              selectedColor: RepBrandColors.gold,
                              backgroundColor: p.surface,
                              side: BorderSide(color: p.border),
                              onSelected: (_) =>
                                  setState(() => _repStatusFilter = f.$1),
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
                      icon: Icons.badge_outlined,
                      title: 'لا يوجد مندوبون في هذه القائمة',
                      description:
                          'يمكنك ترقية أي مستخدم قائم في التطبيق إلى مندوب من شاشة إدارة المستخدمين مع الحفاظ على نفس المعرّف (UID).',
                      actionLabel: 'الذهاب إلى إدارة المستخدمين',
                      onAction: () => Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => const UsersManagementScreen(),
                        ),
                      ),
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.fromLTRB(16, 6, 16, 20),
                      itemCount: filtered.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 10),
                      itemBuilder: (_, i) {
                        final r = filtered[i];
                        return RepCard(
                          onTap: () => Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => AdminRepDetailScreen(rep: r),
                            ),
                          ),
                          child: Row(
                            children: [
                              CircleAvatar(
                                radius: 22,
                                backgroundColor: p.goldSoftBg,
                                child: Icon(
                                  Icons.badge_rounded,
                                  color: p.goldText,
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        Expanded(
                                          child: Text(
                                            r.displayName,
                                            style: TextStyle(
                                              fontFamily: 'Cairo',
                                              fontWeight: FontWeight.bold,
                                              fontSize: 14.5,
                                              color: p.textPrimary,
                                            ),
                                          ),
                                        ),
                                        RepStatusBadge(
                                          label: repStatusLabelAr(r.status),
                                          color: repStatusColor(r.status),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 4),
                                    Wrap(
                                      spacing: 10,
                                      children: [
                                        LtrTokenText(
                                          r.representativeCode,
                                          style: TextStyle(
                                            fontFamily: 'Cairo',
                                            fontSize: 12,
                                            fontWeight: FontWeight.bold,
                                            color: p.goldText,
                                          ),
                                        ),
                                        Text(
                                          'المنشورة: ${r.publishedCount}/${r.monthlyTarget}',
                                          style: TextStyle(
                                            fontFamily: 'Cairo',
                                            fontSize: 12,
                                            color: p.textSecondary,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                              Icon(
                                Icons.chevron_left_rounded,
                                color: p.textMuted,
                              ),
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

  // ==========================================================================
  // TAB 3: LEADS & METHOD B ADMIN ATTRIBUTION VERIFICATION
  // ==========================================================================
  Widget _buildLeadsTab() {
    final p = RepPalette.of(context);
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: _cachedLeadsStream,
      builder: (context, snap) {
        if (snap.connectionState == ConnectionState.waiting && !snap.hasData) {
          return const RepLoadingState(label: 'جارٍ تحميل العملاء والإحالات...');
        }
        if (snap.hasError) {
          return RepErrorState(
            message: '${snap.error}',
            onRetry: () => setState(() {}),
          );
        }
        final all = (snap.data?.docs ?? [])
            .map((d) => RepresentativeLead.fromMap(d.id, d.data()))
            .toList();
        final filtered = all.where((l) {
          final q = _leadSearch.trim().toLowerCase();
          if (q.isEmpty) return true;
          return l.activityName.toLowerCase().contains(q) ||
              l.ownerName.toLowerCase().contains(q) ||
              l.phone.contains(q);
        }).toList();

        return Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
              child: Column(
                children: [
                  const RepSectionHeader(
                    title: 'العملاء والتحقق الإداري من الإحالات (Method B)',
                    subtitle:
                        'مراجعة طلبات الاستقطاب وتوثيق أو إعادة إسناد أو رفض النسب مع سبب إلزامي مسجّل في سجل التدقيق.',
                  ),
                  TextField(
                    style: TextStyle(fontFamily: 'Cairo', color: p.textPrimary),
                    decoration: p.inputDecoration(
                      label: 'بحث في العملاء المحتملين',
                      prefixIcon: Icons.search_rounded,
                    ),
                    onChanged: (v) => setState(() => _leadSearch = v),
                  ),
                ],
              ),
            ),
            Expanded(
              child: filtered.isEmpty
                  ? const RepEmptyState(
                      icon: Icons.fact_check_outlined,
                      title: 'لا توجد طلبات استقطاب مسجلة',
                      description:
                          'عند تسجيل المندوبين لعملاء محتملين أو إحالات، ستظهر هنا للمراجعة والتوثيق الإداري.',
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.fromLTRB(16, 6, 16, 20),
                      itemCount: filtered.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 10),
                      itemBuilder: (_, i) {
                        final l = filtered[i];
                        return RepCard(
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
                                        fontSize: 14.5,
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
                              Text(
                                'المالك: ${l.ownerName} • ${activityTypeLabelAr(l.activityType)} • ${l.areaId}',
                                style: TextStyle(
                                  fontFamily: 'Cairo',
                                  fontSize: 12,
                                  color: p.textSecondary,
                                ),
                              ),
                              const SizedBox(height: 8),
                              Align(
                                alignment: Alignment.centerLeft,
                                child: OutlinedButton.icon(
                                  onPressed: () =>
                                      _openVerifyAttributionDialog(l),
                                  icon: Icon(
                                    Icons.verified_user_outlined,
                                    size: 16,
                                    color: p.goldText,
                                  ),
                                  label: Text(
                                    'توثيق / تعديل الإسناد (Method B)',
                                    style: TextStyle(
                                      fontFamily: 'Cairo',
                                      fontSize: 12,
                                      fontWeight: FontWeight.bold,
                                      color: p.textPrimary,
                                    ),
                                  ),
                                ),
                              ),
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

  // ==========================================================================
  // TAB 4: COMMISSIONS & PAYOUTS FINANCE CONSOLE
  // ==========================================================================
  Widget _buildCommissionsTab() {
    final p = RepPalette.of(context);
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: _service.streamCommissions(),
      builder: (context, snap) {
        if (snap.connectionState == ConnectionState.waiting && !snap.hasData) {
          return const RepLoadingState(label: 'جارٍ تحميل العمولات...');
        }
        if (snap.hasError) {
          return RepErrorState(
            message: '${snap.error}',
            onRetry: () => setState(() {}),
          );
        }
        final all = (snap.data?.docs ?? [])
            .map((d) => RepresentativeCommission.fromMap(d.id, d.data()))
            .toList();
        final filtered = all
            .where(
              (c) =>
                  _commStatusFilter == 'all' || c.status == _commStatusFilter,
            )
            .toList();

        return Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
              child: Column(
                children: [
                  const RepSectionHeader(
                    title: 'مراجعة العمولات وصرف المستحقات',
                    subtitle:
                        'اعتماد أو رفض العمولات المستحقة وتسجيل دفعات الصرف برقم مرجعي موثق.',
                  ),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        for (final f in const [
                          ('all', 'الكل'),
                          ('Eligible', 'مستحقة'),
                          ('UnderReview', 'قيد المراجعة'),
                          ('Approved', 'معتمدة'),
                          ('Paid', 'مدفوعة'),
                          ('Rejected', 'مرفوضة'),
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
                                  color: _commStatusFilter == f.$1
                                      ? RepBrandColors.navy
                                      : p.textPrimary,
                                ),
                              ),
                              selected: _commStatusFilter == f.$1,
                              selectedColor: RepBrandColors.gold,
                              backgroundColor: p.surface,
                              side: BorderSide(color: p.border),
                              onSelected: (_) =>
                                  setState(() => _commStatusFilter = f.$1),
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
                  ? const RepEmptyState(
                      icon: Icons.payments_outlined,
                      title: 'لا توجد عمولات في هذا التصنيف',
                      description:
                          'تُنشأ العمولات تلقائياً فور موافقة الإدارة ونشر الأنشطة المرتبطة بإحالات المندوبين.',
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.fromLTRB(16, 6, 16, 20),
                      itemCount: filtered.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 10),
                      itemBuilder: (_, i) {
                        final c = filtered[i];
                        return RepCard(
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
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  Text(
                                    '${activityTypeLabelAr(c.activityType)} • ${formatRepDate(c.eligibleAt)}',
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
                                      fontSize: 14.5,
                                      fontWeight: FontWeight.bold,
                                      color: p.goldText,
                                    ),
                                  ),
                                ],
                              ),
                              if (c.disputeHeld) ...[
                                const SizedBox(height: 6),
                                const RepStatusBadge(
                                  label: 'مجمّدة بسبب نزاع مفتوح',
                                  color: RepBrandColors.danger,
                                  icon: Icons.gavel_rounded,
                                ),
                              ],
                              const SizedBox(height: 10),
                              Wrap(
                                spacing: 8,
                                runSpacing: 8,
                                children: [
                                  if (c.status == 'Eligible' ||
                                      c.status == 'UnderReview') ...[
                                    ElevatedButton(
                                      style: ElevatedButton.styleFrom(
                                        backgroundColor: RepBrandColors.navy,
                                        foregroundColor: RepBrandColors.gold,
                                      ),
                                      onPressed: c.disputeHeld
                                          ? null
                                          : () => _reviewCommission(
                                              c,
                                              'Approved',
                                            ),
                                      child: const Text(
                                        'اعتماد العمولة',
                                        style: TextStyle(
                                          fontFamily: 'Cairo',
                                          fontWeight: FontWeight.bold,
                                        ),
                                      ),
                                    ),
                                    OutlinedButton(
                                      onPressed: c.disputeHeld
                                          ? null
                                          : () => _rejectCommissionDialog(c),
                                      child: Text(
                                        'رفض مع سبب',
                                        style: TextStyle(
                                          fontFamily: 'Cairo',
                                          fontWeight: FontWeight.bold,
                                          color: p.statusForeground(
                                            RepBrandColors.danger,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                  if (c.status == 'Approved')
                                    ElevatedButton.icon(
                                      style: ElevatedButton.styleFrom(
                                        backgroundColor: RepBrandColors.success,
                                        foregroundColor: Colors.white,
                                      ),
                                      icon: const Icon(
                                        Icons.check_circle_outline,
                                        size: 17,
                                      ),
                                      label: const Text(
                                        'تسجيل الصرف',
                                        style: TextStyle(
                                          fontFamily: 'Cairo',
                                          fontWeight: FontWeight.bold,
                                        ),
                                      ),
                                      onPressed: () => _recordPayoutDialog(c),
                                    ),
                                ],
                              ),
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

  // ==========================================================================
  // TAB 5: AREAS, TARIFF & DISPUTES
  // ==========================================================================
  Widget _buildAreasAndDisputesTab() {
    final p = RepPalette.of(context);
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        RepSectionHeader(
          title: 'إدارة المناطق الجغرافية',
          subtitle: 'إضافة وتنظيم مناطق عمل المندوبين في محافظة الأنبار.',
          trailing: ElevatedButton.icon(
            style: ElevatedButton.styleFrom(
              backgroundColor: RepBrandColors.navy,
              foregroundColor: RepBrandColors.gold,
            ),
            icon: const Icon(Icons.add_location_alt_outlined, size: 17),
            label: const Text(
              'إضافة منطقة',
              style: TextStyle(
                fontFamily: 'Cairo',
                fontWeight: FontWeight.bold,
                fontSize: 12,
              ),
            ),
            onPressed: _addAreaDialog,
          ),
        ),
        StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
          stream: _service.streamAreas(),
          builder: (context, snap) {
            if (snap.hasError) {
              return RepErrorState(
                message: 'تعذر تحميل المناطق الجغرافية: ${snap.error}',
                onRetry: () => setState(() {}),
              );
            }
            if (snap.connectionState == ConnectionState.waiting &&
                !snap.hasData) {
              return const RepLoadingState(label: 'جارٍ تحميل المناطق...');
            }
            final docs = snap.data?.docs ?? [];
            if (docs.isEmpty) {
              return const RepEmptyState(
                icon: Icons.map_outlined,
                title: 'لا توجد مناطق مسجلة بعد',
                description:
                    'أضف مناطق المحافظة (الرمادي، الفلوجة، هيت...) لتوزيع المندوبين عليها.',
              );
            }
            return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
              stream: _service.streamRepresentatives(),
              builder: (context, repSnap) {
                final reps = (repSnap.data?.docs ?? [])
                    .map((d) => RepresentativeProfile.fromMap(d.id, d.data()))
                    .toList();
                final repByUid = {for (final r in reps) r.uid: r};
                int coveredCount = 0;
                for (final d in docs) {
                  final ids = (d.data()['assignedRepIds'] is List)
                      ? (d.data()['assignedRepIds'] as List)
                      : const [];
                  if (ids.isNotEmpty) coveredCount++;
                }
                final uncoveredCount = docs.length - coveredCount;

                return Column(
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: RepKpiTile(
                            label: 'مناطق مغطاة',
                            value: '$coveredCount',
                            caption: 'من أصل ${docs.length} منطقة',
                            icon: Icons.verified_user_outlined,
                            accent: RepBrandColors.success,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: RepKpiTile(
                            label: 'بدون مندوب',
                            value: '$uncoveredCount',
                            caption: 'تحتاج توزيع تغطية',
                            icon: Icons.warning_amber_rounded,
                            accent: RepBrandColors.warning,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    ...docs.map((d) {
                      final m = d.data();
                      final isActive = m['active'] != false;
                      final gov = (m['governorate'] ?? 'الأنبار').toString();
                      final assignedIds = (m['assignedRepIds'] is List)
                          ? (m['assignedRepIds'] as List)
                              .map((e) => e.toString())
                              .toList()
                          : <String>[];
                      final primaryId = (m['primaryRepId'] ?? '').toString();
                      final assignedNames = assignedIds
                          .map((uid) => repByUid[uid]?.displayName ?? uid)
                          .toList();
                      return RepCard(
                        margin: const EdgeInsets.only(bottom: 10),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Icon(
                                  Icons.location_city_rounded,
                                  color: p.goldText,
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        '${m['nameAr'] ?? d.id} ($gov)',
                                        style: TextStyle(
                                          fontFamily: 'Cairo',
                                          fontWeight: FontWeight.bold,
                                          color: p.textPrimary,
                                        ),
                                      ),
                                      LtrTokenText(
                                        d.id,
                                        style: TextStyle(
                                          fontFamily: 'Cairo',
                                          fontSize: 11.5,
                                          color: p.textMuted,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                RepStatusBadge(
                                  label: assignedIds.isEmpty
                                      ? 'غير مغطاة'
                                      : 'مغطاة (${assignedIds.length})',
                                  color: assignedIds.isEmpty
                                      ? RepBrandColors.warning
                                      : RepBrandColors.info,
                                ),
                                const SizedBox(width: 6),
                                RepStatusBadge(
                                  label: isActive ? 'مفعلة' : 'موقوفة',
                                  color: isActive
                                      ? RepBrandColors.success
                                      : RepBrandColors.slate,
                                ),
                              ],
                            ),
                            if (assignedNames.isNotEmpty) ...[
                              const SizedBox(height: 8),
                              Text(
                                'المندوبون: ${assignedNames.join(' • ')}',
                                style: TextStyle(
                                  fontFamily: 'Cairo',
                                  fontSize: 12,
                                  color: p.textSecondary,
                                ),
                              ),
                            ],
                            const SizedBox(height: 10),
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: [
                                ElevatedButton.icon(
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: RepBrandColors.navy,
                                    foregroundColor: RepBrandColors.gold,
                                  ),
                                  icon: const Icon(
                                    Icons.person_pin_circle_outlined,
                                    size: 16,
                                  ),
                                  label: Text(
                                    assignedIds.isEmpty
                                        ? 'إسناد مندوب'
                                        : 'تغيير التوزيع',
                                    style: const TextStyle(
                                      fontFamily: 'Cairo',
                                      fontWeight: FontWeight.bold,
                                      fontSize: 12,
                                    ),
                                  ),
                                  onPressed: () => _assignAreaRepsDialog(
                                    areaId: d.id,
                                    areaName: (m['nameAr'] ?? d.id).toString(),
                                    reps: reps,
                                    currentPrimary: primaryId,
                                    currentAssigned: assignedIds,
                                  ),
                                ),
                                OutlinedButton.icon(
                                  style: OutlinedButton.styleFrom(
                                    foregroundColor: p.textPrimary,
                                    side: BorderSide(color: p.border),
                                  ),
                                  icon: Icon(
                                    isActive
                                        ? Icons.pause_circle_outline
                                        : Icons.play_circle_outline,
                                    size: 16,
                                  ),
                                  label: Text(
                                    isActive ? 'إيقاف' : 'تفعيل',
                                    style: const TextStyle(
                                      fontFamily: 'Cairo',
                                      fontSize: 12,
                                    ),
                                  ),
                                  onPressed: () => _service.manageArea(
                                    action: 'toggle',
                                    areaId: d.id,
                                    active: !isActive,
                                    reason: isActive
                                        ? 'إيقاف المنطقة مؤقتاً'
                                        : 'إعادة تفعيل المنطقة',
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      );
                    }),
                  ],
                );
              },
            );
          },
        ),
        const SizedBox(height: 18),
        const RepSectionHeader(
          title: 'إدارة النزاعات على الإحالات',
          subtitle:
              'النزاعات المفتوحة تجمّد اعتماد العمولة تلقائياً حتى البت الإداري فيها.',
        ),
        StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
          stream: _service.streamDisputes(),
          builder: (context, snap) {
            if (snap.hasError) {
              return RepErrorState(
                message: 'تعذر تحميل النزاعات: ${snap.error}',
                onRetry: () => setState(() {}),
              );
            }
            if (snap.connectionState == ConnectionState.waiting &&
                !snap.hasData) {
              return const RepLoadingState();
            }
            final docs = snap.data?.docs ?? [];
            if (docs.isEmpty) {
              return const RepEmptyState(
                icon: Icons.gavel_rounded,
                title: 'لا توجد نزاعات مفتوحة',
                description: 'ستظهر هنا أي اعتراضات أو نزاعات على نسب الأنشطة لمراجعتها وحسمها.',
              );
            }
            return Column(
              children: docs.map((d) {
                final m = d.data();
                final status = (m['status'] ?? 'open').toString();
                final open = status == 'open' || status == 'under_review';
                return RepCard(
                  margin: const EdgeInsets.only(bottom: 10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              '${activityTypeLabelAr(m['activityType']?.toString())} — ${m['activityId'] ?? d.id}',
                              style: TextStyle(
                                fontFamily: 'Cairo',
                                fontWeight: FontWeight.bold,
                                color: p.textPrimary,
                              ),
                            ),
                          ),
                          RepStatusBadge(
                            label: disputeStatusLabelAr(status),
                            color: open
                                ? RepBrandColors.danger
                                : RepBrandColors.success,
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(
                        (m['reason'] ?? '').toString(),
                        style: TextStyle(
                          fontFamily: 'Cairo',
                          fontSize: 12.5,
                          color: p.textSecondary,
                        ),
                      ),
                      if (open) ...[
                        const SizedBox(height: 8),
                        ElevatedButton(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: RepBrandColors.navy,
                            foregroundColor: RepBrandColors.gold,
                          ),
                          onPressed: () => _resolveDisputeDialog(d.id),
                          child: const Text(
                            'البت في النزاع',
                            style: TextStyle(
                              fontFamily: 'Cairo',
                              fontWeight: FontWeight.bold,
                            ),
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
  // ADMIN ACTION DIALOGS & EXPORTS (100% REAL BACKEND CALLS)
  // ==========================================================================
  Future<void> _reviewCommission(
    RepresentativeCommission c,
    String status, {
    String reason = '',
  }) async {
    try {
      await _service.reviewCommission(
        commissionId: c.commissionId,
        status: status,
        reason: reason,
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              status == 'Approved'
                  ? 'تم اعتماد العمولة بنجاح'
                  : 'تم رفض العمولة وتسجيل السبب',
              style: const TextStyle(fontFamily: 'Cairo'),
            ),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'تعذّر تنفيذ الإجراء: $e',
              style: const TextStyle(fontFamily: 'Cairo'),
            ),
          ),
        );
      }
    }
  }

  Future<void> _rejectCommissionDialog(RepresentativeCommission c) async {
    final p = RepPalette.of(context);
    final reasonCtrl = TextEditingController();
    String reason = '';
    final ok = await showRepDialog<bool>(
      context: context,
      controllers: [reasonCtrl],
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          backgroundColor: p.surface,
          title: Text(
            'رفض العمولة',
            style: TextStyle(
              fontFamily: 'Cairo',
              fontWeight: FontWeight.bold,
              color: p.textPrimary,
            ),
          ),
          content: TextField(
            controller: reasonCtrl,
            style: TextStyle(fontFamily: 'Cairo', color: p.textPrimary),
            decoration: p.inputDecoration(label: 'سبب الرفض (إلزامي)'),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(
                'إلغاء',
                style: TextStyle(fontFamily: 'Cairo', color: p.textSecondary),
              ),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: RepBrandColors.danger,
                foregroundColor: Colors.white,
              ),
              onPressed: () {
                reason = reasonCtrl.text.trim();
                Navigator.pop(ctx, true);
              },
              child: const Text(
                'تأكيد الرفض',
                style: TextStyle(fontFamily: 'Cairo'),
              ),
            ),
          ],
        ),
      ),
    );
    if (ok == true && reason.isNotEmpty) {
      await _reviewCommission(c, 'Rejected', reason: reason);
    }
  }

  Future<void> _recordPayoutDialog(RepresentativeCommission c) async {
    final p = RepPalette.of(context);
    final refCtrl = TextEditingController();
    final notesCtrl = TextEditingController();
    String refText = '';
    String notesText = '';
    final ok = await showRepDialog<bool>(
      context: context,
      controllers: [refCtrl, notesCtrl],
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          backgroundColor: p.surface,
          title: Text(
            'تسجيل صرف العمولة (${formatIqd(c.commissionAmount)})',
            style: TextStyle(
              fontFamily: 'Cairo',
              fontWeight: FontWeight.bold,
              fontSize: 15,
              color: p.textPrimary,
            ),
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: refCtrl,
                style: TextStyle(fontFamily: 'Cairo', color: p.textPrimary),
                decoration: p.inputDecoration(label: 'رقم المرجع / الوصل'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: notesCtrl,
                style: TextStyle(fontFamily: 'Cairo', color: p.textPrimary),
                decoration: p.inputDecoration(label: 'ملاحظات (اختياري)'),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(
                'إلغاء',
                style: TextStyle(fontFamily: 'Cairo', color: p.textSecondary),
              ),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: RepBrandColors.success,
                foregroundColor: Colors.white,
              ),
              onPressed: () {
                refText = refCtrl.text.trim();
                notesText = notesCtrl.text.trim();
                Navigator.pop(ctx, true);
              },
              child: const Text(
                'تأكيد الصرف',
                style: TextStyle(
                  fontFamily: 'Cairo',
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ],
        ),
      ),
    );
    if (ok != true || refText.isEmpty) return;
    try {
      await _service.recordPayout(
        representativeId: c.representativeId,
        commissionIds: [c.commissionId],
        paymentReference: refText,
        notes: notesText,
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'تم تسجيل الصرف بنجاح',
              style: TextStyle(fontFamily: 'Cairo'),
            ),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'تعذّر تسجيل الصرف: $e',
              style: const TextStyle(fontFamily: 'Cairo'),
            ),
          ),
        );
      }
    }
  }

  Future<void> _assignAreaRepsDialog({
    required String areaId,
    required String areaName,
    required List<RepresentativeProfile> reps,
    required String currentPrimary,
    required List<String> currentAssigned,
  }) async {
    final p = RepPalette.of(context);
    final selected = <String>{...currentAssigned};
    String primary = currentPrimary;
    final reasonCtrl = TextEditingController();

    final ok = await showRepDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => Directionality(
          textDirection: TextDirection.rtl,
          child: AlertDialog(
            backgroundColor: p.surface,
            title: Text(
              'توزيع المندوبين — $areaName',
              style: TextStyle(
                fontFamily: 'Cairo',
                fontWeight: FontWeight.bold,
                color: p.textPrimary,
              ),
            ),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'تغيير التوزيع لا ينقل الإحالات أو العمولات التاريخية من مندوب لآخر.',
                    style: TextStyle(
                      fontFamily: 'Cairo',
                      fontSize: 12,
                      color: p.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 10),
                  if (reps.isEmpty)
                    Text(
                      'لا يوجد مندوبون مسجلون حالياً.',
                      style: TextStyle(fontFamily: 'Cairo', color: p.textMuted),
                    )
                  else
                    ...reps.map((r) {
                      final isSel = selected.contains(r.uid);
                      return CheckboxListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        value: isSel,
                        activeColor: RepBrandColors.gold,
                        title: Text(
                          '${r.displayName} (${r.effectiveShortId})',
                          style: TextStyle(
                            fontFamily: 'Cairo',
                            fontSize: 13,
                            color: p.textPrimary,
                          ),
                        ),
                        subtitle: primary == r.uid
                            ? Text(
                                'مندوب أساسي للمنطقة',
                                style: TextStyle(
                                  fontFamily: 'Cairo',
                                  fontSize: 11,
                                  color: p.goldText,
                                ),
                              )
                            : null,
                        onChanged: (v) {
                          setS(() {
                            if (v == true) {
                              selected.add(r.uid);
                              if (primary.isEmpty) primary = r.uid;
                            } else {
                              selected.remove(r.uid);
                              if (primary == r.uid) {
                                primary =
                                    selected.isNotEmpty ? selected.first : '';
                              }
                            }
                          });
                        },
                      );
                    }),
                  const SizedBox(height: 8),
                  TextField(
                    controller: reasonCtrl,
                    style: TextStyle(fontFamily: 'Cairo', color: p.textPrimary),
                    decoration: p.inputDecoration(
                      label: 'سبب التغيير (يوثّق في سجل التدقيق)',
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: Text(
                  'إلغاء',
                  style: TextStyle(fontFamily: 'Cairo', color: p.textSecondary),
                ),
              ),
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: RepBrandColors.navy,
                  foregroundColor: RepBrandColors.gold,
                ),
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text(
                  'حفظ التوزيع',
                  style: TextStyle(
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
    if (ok != true) return;
    await _service.manageArea(
      action: 'assign',
      areaId: areaId,
      primaryRepId: primary,
      assignedRepIds: selected.toList(),
      reason: reasonCtrl.text.trim().isEmpty
          ? 'تحديث توزيع المندوبين في $areaName'
          : reasonCtrl.text.trim(),
    );
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'تم حفظ توزيع المندوبين وتوثيقه في سجل التدقيق',
            style: TextStyle(fontFamily: 'Cairo'),
          ),
        ),
      );
    }
  }

  Future<void> _openVerifyAttributionDialog(RepresentativeLead lead) async {
    final p = RepPalette.of(context);
    final actCtrl = TextEditingController(text: lead.linkedActivityId ?? '');
    final repCtrl = TextEditingController(text: lead.representativeId);
    final evidenceCtrl = TextEditingController();
    final notesCtrl = TextEditingController();
    final reasonCtrl = TextEditingController();
    String decision = 'approve';
    String actId = '';
    String repId = '';
    String evidence = '';
    String adminNotes = '';
    String reason = '';

    final ok = await showRepDialog<bool>(
      context: context,
      controllers: [actCtrl, repCtrl, evidenceCtrl, notesCtrl, reasonCtrl],
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => Directionality(
          textDirection: TextDirection.rtl,
          child: AlertDialog(
            backgroundColor: p.surface,
            title: Text(
              'مراجعة الإسناد الإداري (Method B)',
              style: TextStyle(
                fontFamily: 'Cairo',
                fontWeight: FontWeight.bold,
                color: p.textPrimary,
              ),
            ),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'يُستخدم هذا المسار فقط عند عدم استخدام رابط الدعوة أو وجود مطالبة/نزاع. يجب مراجعة دليل الاستقطاب قبل الاعتماد.',
                    style: TextStyle(
                      fontFamily: 'Cairo',
                      fontSize: 11.5,
                      color: p.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<String>(
                    initialValue: decision,
                    dropdownColor: p.surface,
                    style: TextStyle(fontFamily: 'Cairo', color: p.textPrimary),
                    decoration: p.inputDecoration(label: 'القرار الإداري'),
                    items: const [
                      DropdownMenuItem(
                        value: 'approve',
                        child: Text('اعتماد الإسناد للمندوب'),
                      ),
                      DropdownMenuItem(
                        value: 'reassign',
                        child: Text('إعادة إسناد لمندوب آخر'),
                      ),
                      DropdownMenuItem(
                        value: 'needs_info',
                        child: Text('يحتاج معلومات إضافية'),
                      ),
                      DropdownMenuItem(
                        value: 'dispute',
                        child: Text('متنازع عليه (تجميد العمولة)'),
                      ),
                      DropdownMenuItem(
                        value: 'reject',
                        child: Text('رفض الإسناد'),
                      ),
                    ],
                    onChanged: (v) => setS(() => decision = v ?? 'approve'),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: actCtrl,
                    style: TextStyle(fontFamily: 'Cairo', color: p.textPrimary),
                    decoration: p.inputDecoration(label: 'معرّف النشاط (ID)'),
                  ),
                  const SizedBox(height: 10),
                  if (decision == 'approve' || decision == 'reassign')
                    TextField(
                      controller: repCtrl,
                      style: TextStyle(
                        fontFamily: 'Cairo',
                        color: p.textPrimary,
                      ),
                      decoration: p.inputDecoration(label: 'معرّف المندوب UID'),
                    ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: evidenceCtrl,
                    style: TextStyle(fontFamily: 'Cairo', color: p.textPrimary),
                    decoration: p.inputDecoration(
                      label:
                          'ملخص دليل الاستقطاب (إلزامي للاعتماد: زيارة/متابعة/موافقة مالك)',
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'ملاحظة: يجب توفر سجل استقطاب (Lead) بزيارة/متابعة موثقة أو تأكيد المالك، مع كتابة دليل واضح لا يقل عن 10 أحرف قبل الاعتماد.',
                    style: TextStyle(
                      fontFamily: 'Cairo',
                      fontSize: 11,
                      color: p.textMuted,
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: notesCtrl,
                    style: TextStyle(fontFamily: 'Cairo', color: p.textPrimary),
                    decoration: p.inputDecoration(label: 'ملاحظات الإدارة'),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: reasonCtrl,
                    style: TextStyle(fontFamily: 'Cairo', color: p.textPrimary),
                    decoration: p.inputDecoration(
                      label: 'السبب الإداري (إلزامي)',
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: Text(
                  'إلغاء',
                  style: TextStyle(fontFamily: 'Cairo', color: p.textSecondary),
                ),
              ),
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: RepBrandColors.navy,
                  foregroundColor: RepBrandColors.gold,
                ),
                onPressed: () {
                  actId = actCtrl.text.trim();
                  repId = repCtrl.text.trim();
                  evidence = evidenceCtrl.text.trim();
                  adminNotes = notesCtrl.text.trim();
                  reason = reasonCtrl.text.trim();
                  Navigator.pop(ctx, true);
                },
                child: const Text(
                  'تنفيذ القرار',
                  style: TextStyle(fontFamily: 'Cairo'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (ok != true) return;
    final validationError =
        AdminRepresentativesDashboard.validateManualAttributionDecision(
      activityId: actId,
      decision: decision,
      reason: reason,
      evidenceSummary: evidence,
      representativeId: repId,
      currentActorUid: FirebaseAuth.instance.currentUser?.uid,
    );
    if (validationError != null) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              validationError,
              style: const TextStyle(fontFamily: 'Cairo'),
            ),
          ),
        );
      }
      return;
    }
    try {
      await _service.adminVerifyAttribution(
        activityType: lead.activityType,
        activityId: actId,
        decision: decision,
        reason: reason,
        representativeId:
            (decision == 'approve' || decision == 'reassign') ? repId : null,
        leadId: lead.leadId,
        evidenceSummary: evidence,
        adminNotes: adminNotes,
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'تم تنفيذ قرار التحقق الإداري وتسجيله في سجل التدقيق',
              style: TextStyle(fontFamily: 'Cairo'),
            ),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'تعذّر التنفيذ: $e',
              style: const TextStyle(fontFamily: 'Cairo'),
            ),
          ),
        );
      }
    }
  }

  Future<void> _addAreaDialog() async {
    final p = RepPalette.of(context);
    final idCtrl = TextEditingController();
    final arCtrl = TextEditingController();
    String idVal = '';
    String arVal = '';
    final ok = await showRepDialog<bool>(
      context: context,
      controllers: [idCtrl, arCtrl],
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          backgroundColor: p.surface,
          title: Text(
            'إضافة منطقة عمل',
            style: TextStyle(
              fontFamily: 'Cairo',
              fontWeight: FontWeight.bold,
              color: p.textPrimary,
            ),
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: idCtrl,
                style: TextStyle(fontFamily: 'Cairo', color: p.textPrimary),
                decoration: p.inputDecoration(
                  label: 'رمز المنطقة بالإنجليزية',
                  hint: 'ramadi',
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: arCtrl,
                style: TextStyle(fontFamily: 'Cairo', color: p.textPrimary),
                decoration: p.inputDecoration(
                  label: 'اسم المنطقة بالعربية',
                  hint: 'الرمادي',
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(
                'إلغاء',
                style: TextStyle(fontFamily: 'Cairo', color: p.textSecondary),
              ),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: RepBrandColors.navy,
                foregroundColor: RepBrandColors.gold,
              ),
              onPressed: () {
                idVal = idCtrl.text.trim().toLowerCase();
                arVal = arCtrl.text.trim();
                Navigator.pop(ctx, true);
              },
              child: const Text('حفظ', style: TextStyle(fontFamily: 'Cairo')),
            ),
          ],
        ),
      ),
    );
    if (ok != true || idVal.isEmpty || arVal.isEmpty) return;
    await _service.manageArea(
      action: 'upsert',
      areaId: idVal,
      nameAr: arVal,
      active: true,
    );
  }

  Future<void> _resolveDisputeDialog(String disputeId) async {
    final p = RepPalette.of(context);
    final reasonCtrl = TextEditingController();
    final newRepCtrl = TextEditingController();
    String decision = 'resolved_original';
    String reason = '';
    String newRep = '';
    final ok = await showRepDialog<bool>(
      context: context,
      controllers: [reasonCtrl, newRepCtrl],
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => Directionality(
          textDirection: TextDirection.rtl,
          child: AlertDialog(
            backgroundColor: p.surface,
            title: Text(
              'البت في النزاع',
              style: TextStyle(
                fontFamily: 'Cairo',
                fontWeight: FontWeight.bold,
                color: p.textPrimary,
              ),
            ),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<String>(
                  initialValue: decision,
                  dropdownColor: p.surface,
                  style: TextStyle(fontFamily: 'Cairo', color: p.textPrimary),
                  decoration: p.inputDecoration(label: 'قرار النزاع'),
                  items: const [
                    DropdownMenuItem(
                      value: 'resolved_original',
                      child: Text('تأييد المندوب الأصلي'),
                    ),
                    DropdownMenuItem(
                      value: 'resolved_reassigned',
                      child: Text('إعادة الإسناد لمندوب آخر'),
                    ),
                    DropdownMenuItem(
                      value: 'rejected',
                      child: Text('رفض النزاع'),
                    ),
                  ],
                  onChanged: (v) =>
                      setS(() => decision = v ?? 'resolved_original'),
                ),
                if (decision == 'resolved_reassigned') ...[
                  const SizedBox(height: 10),
                  TextField(
                    controller: newRepCtrl,
                    style: TextStyle(fontFamily: 'Cairo', color: p.textPrimary),
                    decoration: p.inputDecoration(
                      label: 'معرّف المندوب الجديد UID',
                    ),
                  ),
                ],
                const SizedBox(height: 10),
                TextField(
                  controller: reasonCtrl,
                  style: TextStyle(fontFamily: 'Cairo', color: p.textPrimary),
                  decoration: p.inputDecoration(label: 'سبب القرار (إلزامي)'),
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: Text(
                  'إلغاء',
                  style: TextStyle(fontFamily: 'Cairo', color: p.textSecondary),
                ),
              ),
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: RepBrandColors.navy,
                  foregroundColor: RepBrandColors.gold,
                ),
                onPressed: () {
                  reason = reasonCtrl.text.trim();
                  newRep = newRepCtrl.text.trim();
                  Navigator.pop(ctx, true);
                },
                child: const Text(
                  'اعتماد القرار',
                  style: TextStyle(fontFamily: 'Cairo'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (ok != true || reason.isEmpty) return;
    await _service.resolveDispute(
      disputeId: disputeId,
      decision: decision,
      reason: reason,
      newRepresentativeId: decision == 'resolved_reassigned' ? newRep : null,
    );
  }

  Future<void> _exportRepsCsv(
    List<RepresentativeProfile> reps,
    List<RepresentativeCommission> comms,
  ) async {
    await RepresentativeExportService.exportExcelCsv(
      context: context,
      fileName: 'aqar_representatives_report.csv',
      shareTitle: 'تقرير المندوبين — عقارات الانبار',
      headers: const [
        'الاسم',
        'كود الإحالة',
        'الحالة',
        'المنشورة',
        'الهدف الشهري',
      ],
      rows: reps
          .map(
            (r) => [
              r.displayName,
              r.representativeCode,
              repStatusLabelAr(r.status),
              '${r.publishedCount}',
              '${r.monthlyTarget}',
            ],
          )
          .toList(),
    );
  }

  Future<void> _exportOverviewPdf(
    List<RepresentativeProfile> reps,
    List<RepresentativeCommission> comms,
  ) async {
    await RepresentativeExportService.exportArabicPdf(
      context: context,
      fileName: 'aqar_representatives_summary.pdf',
      reportTitle: 'تقرير أداء المندوبين والعمولات',
      subtitle: 'تاريخ التصدير: ${formatRepDate(DateTime.now())}',
      summaryMetrics: {
        'إجمالي المندوبين': '${reps.length}',
        'إجمالي العمولات': '${comms.length}',
      },
      headers: const ['المندوب', 'الكود', 'الحالة', 'المنشورة'],
      rows: reps
          .map(
            (r) => [
              r.displayName,
              r.representativeCode,
              repStatusLabelAr(r.status),
              '${r.publishedCount}',
            ],
          )
          .toList(),
    );
  }
}
