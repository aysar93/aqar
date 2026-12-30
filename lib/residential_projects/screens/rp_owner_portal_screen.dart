import 'package:flutter/material.dart';
import '../models/rp_models.dart';
import '../services/rp_service.dart';
import '../widgets/rp_design_system.dart';
import '../widgets/rp_notifications_center.dart';
import '../widgets/rp_mediation_dialogs.dart';
import '../widgets/rp_portal_drawer.dart';
import '../widgets/rp_structure_management_view.dart';
import 'rp_verification_screen.dart';

class RpOwnerPortalScreen extends StatefulWidget {
  const RpOwnerPortalScreen({
    super.key,
    this.service,
    this.initialMetrics,
    this.initialProjects,
    this.initialRequests,
  });

  final RpService? service;
  final RpDashboardMetrics? initialMetrics;
  final List<RpProject>? initialProjects;
  final List<Map<String, dynamic>>? initialRequests;

  @override
  State<RpOwnerPortalScreen> createState() => _RpOwnerPortalScreenState();
}

class _RpOwnerPortalScreenState extends State<RpOwnerPortalScreen> {
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();
  late final RpService _service = widget.service ?? RpService();
  RpDashboardMetrics _metrics = const RpDashboardMetrics();
  List<RpProject> _projects = [];
  List<Map<String, dynamic>> _sanitizedRequests = [];
  List<Map<String, dynamic>> _offers = [];
  List<Map<String, dynamic>> _reservations = [];
  List<Map<String, dynamic>> _sales = [];
  List<Map<String, dynamic>> _documents = [];
  bool _loading = true;
  String? _error;
  int _selectedIdx = 0;

  static const List<RpPortalSection> _sections = [
    RpPortalSection(group: 'نظرة عامة', title: 'الرئيسية', icon: Icons.home_outlined),
    RpPortalSection(group: 'مشاريعي السكنية', title: 'بيانات المشروع', icon: Icons.apartment_outlined),
    RpPortalSection(group: 'مشاريعي السكنية', title: 'المباني والطوابق', icon: Icons.layers_outlined),
    RpPortalSection(group: 'مشاريعي السكنية', title: 'الوحدات', icon: Icons.meeting_room_outlined),
    RpPortalSection(group: 'مشاريعي السكنية', title: 'المخططات والأسعار', icon: Icons.price_change_outlined),
    RpPortalSection(group: 'مشاريعي السكنية', title: 'مراحل الإنشاء', icon: Icons.construction_outlined),
    RpPortalSection(group: 'طلبات المنصة', title: 'طلبات المنصة', icon: Icons.inbox_outlined),
    RpPortalSection(group: 'طلبات المنصة', title: 'الردود والعروض', icon: Icons.request_quote_outlined),
    RpPortalSection(group: 'طلبات المنصة', title: 'المواعيد والمبيعات', icon: Icons.handshake_outlined),
    RpPortalSection(group: 'المستندات والتقارير', title: 'المستندات', icon: Icons.folder_shared_outlined),
    RpPortalSection(group: 'المستندات والتقارير', title: 'توثيق المجمع السكني', icon: Icons.verified_user_outlined),
    RpPortalSection(group: 'المستندات والتقارير', title: 'التقارير', icon: Icons.bar_chart_outlined),
  ];

  @override
  void initState() {
    super.initState();
    if (widget.initialMetrics != null || widget.initialProjects != null) {
      _metrics = widget.initialMetrics ?? const RpDashboardMetrics();
      _projects = widget.initialProjects ?? [];
      _sanitizedRequests = widget.initialRequests ?? [];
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
      final res = await _service.getDashboardMetricsAndReports();
      if (mounted) {
        List<Map<String, dynamic>> listOf(String key) =>
            (res[key] as List? ?? [])
                .whereType<Map>()
                .map((e) => Map<String, dynamic>.from(e))
                .toList();
        setState(() {
          _metrics = RpDashboardMetrics.fromMap(
              Map<String, dynamic>.from(res['metrics'] as Map? ?? {}));
          _projects = listOf('projects').map(RpProject.fromMap).toList();
          _sanitizedRequests = listOf('requests');
          _offers = listOf('offers');
          _reservations = listOf('reservations');
          _sales = listOf('sales');
          _documents = listOf('documents');
          _loading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = 'تعذر تحميل بيانات بوابة المالك: $e';
          _loading = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark ? RpPalette.navy : RpPalette.pearl;
    final cardBg = isDark ? const Color(0xFF1E293B) : Colors.white;

    return Theme(
      data: RpDesignSystem.theme(context),
      child: Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        key: _scaffoldKey,
        backgroundColor: bg,
        drawer: RpPortalDrawer(
          headerTitle: 'أقسام المالك',
          sections: _sections,
          selectedIndex: _selectedIdx,
          onSelect: (idx) => setState(() => _selectedIdx = idx),
        ),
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
          title: const Text(
            'بوابة مالك المشروع السكني',
            style: TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.bold,
              color: Colors.white,
            ),
          ),
          actions: [
            const RpNotificationBellButton(roleFilter: 'owner'),
            IconButton(
              tooltip: 'تحديث',
              icon: const Icon(Icons.refresh_outlined,
                  size: RpPalette.iconSize, color: RpPalette.iconOnDark),
              onPressed: _load,
            ),
          ],
        ),
        body: RpSafeBody(
          child: Column(
            children: [
              RpPortalSectionBar(
                section: _sections[_selectedIdx],
                cardBg: cardBg,
                menuTooltip: 'قائمة أقسام المالك',
                onOpenMenu: () => _scaffoldKey.currentState?.openDrawer(),
              ),
              Expanded(
                child: _loading
                    ? const Center(child: CircularProgressIndicator())
                    : _buildSectionBody(),
              ),
            ],
          ),
        ),
      ),
    ),
    );
  }

  Widget _buildSectionBody() {
    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(_error!, textAlign: TextAlign.center),
              const SizedBox(height: 10),
              ElevatedButton(onPressed: _load, child: const Text('إعادة المحاولة')),
            ],
          ),
        ),
      );
    }
    final iconColor = RpPalette.iconColor(context);
    if (_selectedIdx == 0 || _selectedIdx == 6) {
      return ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            child: ListTile(
              leading: Icon(Icons.shield_outlined,
                  size: RpPalette.iconSize, color: iconColor),
              title: Text(
                  'مشاريعي: ${_projects.length} · الوحدات المتاحة: ${_metrics.availableUnits} · المباعة: ${_metrics.soldUnits}'),
              subtitle: const Text(
                'تتم جميع طلبات التفاوض والعروض عبر إدارة المنصة ومشرف المشروع دون عرض بيانات العميل الشخصية.',
              ),
            ),
          ),
          const SizedBox(height: 10),
          for (final r in _sanitizedRequests)
            Card(
              child: ListTile(
                leading: Icon(Icons.assignment_outlined,
                    size: RpPalette.iconSize, color: iconColor),
                title: Text(
                    'طلب ${r['requestCode'] ?? ''} — ${r['customerAlias'] ?? 'عميل عبر المنصة'}'),
                subtitle: Text(
                    'النوع: ${RpLabels.requestType((r['requestType'] ?? '').toString())} · الدفع: ${r['paymentMethod'] ?? ''}'),
                trailing: (r['requestId'] ?? '').toString().isNotEmpty
                    ? Wrap(
                        spacing: 4,
                        children: [
                          IconButton(
                            tooltip: 'محادثة الوساطة',
                            icon: Icon(Icons.chat_bubble_outline,
                                size: RpPalette.iconSize, color: iconColor),
                            onPressed: () async {
                              final reqId = (r['requestId'] ?? '').toString();
                              await showDialog<void>(
                                context: context,
                                builder: (_) => RpMediationMessageDialog(
                                  requestId: reqId,
                                  defaultChannel: 'owner',
                                  allowChannelSwitch: false,
                                  allowInternalNote: false,
                                  service: _service,
                                  onlyApprovedNonInternal: true,
                                ),
                              );
                            },
                          ),
                          IconButton(
                            tooltip: 'تقديم عرض',
                            icon: Icon(Icons.request_quote_outlined,
                                size: RpPalette.iconSize, color: iconColor),
                            onPressed: () async {
                              final reqId = (r['requestId'] ?? '').toString();
                              final offer =
                                  await showDialog<Map<String, dynamic>>(
                                context: context,
                                builder: (_) =>
                                    RpCreateOfferDialog(requestId: reqId),
                              );
                              if (offer != null) {
                                try {
                                  await _service.manageOffer(offer);
                                  if (mounted) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      const SnackBar(
                                          content:
                                              Text('تم إرسال العرض للإدارة')),
                                    );
                                  }
                                  await _load();
                                } catch (_) {
                                  if (mounted) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      const SnackBar(
                                          content: Text('تعذر إرسال العرض.')),
                                    );
                                  }
                                }
                              }
                            },
                          ),
                        ],
                      )
                    : null,
              ),
            ),
        ],
      );
    }
    if (_selectedIdx == 2 || _selectedIdx == 3) {
      return RpStructureManagementView(
        projects: _projects,
        service: _service,
        initialMode: _selectedIdx == 2 ? 'buildings_floors' : 'units',
        onRefreshParent: _load,
        metrics: _metrics,
      );
    }
    if (_selectedIdx == 1 || _selectedIdx == 4 || _selectedIdx == 5) {
      if (_projects.isEmpty) {
        return const Center(child: Text('لا توجد مشاريع مرتبطة بحسابك حالياً'));
      }
      return ListView.builder(
        padding: const EdgeInsets.all(12),
        itemCount: _projects.length,
        itemBuilder: (_, i) {
          final p = _projects[i];
          final stageLabel = p.constructionStatus == 'completed'
              ? 'مكتمل'
              : p.constructionStatus == 'under_construction'
                  ? 'تحت الإنشاء'
                  : 'قيد التجهيز';
          return Card(
            child: ListTile(
              leading: Icon(Icons.apartment_outlined,
                  size: RpPalette.iconSize, color: iconColor),
              title: Text(p.name),
              subtitle: Text(
                  '${p.city} · ${RpLabels.projectStatus(p.status)} · $stageLabel'),
            ),
          );
        },
      );
    }
    if (_selectedIdx == 10) {
      return RpComplexVerificationView(
        projects: _projects,
        service: _service,
        onRefreshParent: _load,
      );
    }
    final label = _sections[_selectedIdx].title;
    final rows = _selectedIdx == 7
        ? _offers
        : _selectedIdx == 8
            ? [..._reservations, ..._sales]
            : _selectedIdx == 9
                ? _documents
                : _sanitizedRequests;
    if (rows.isEmpty) {
      return Center(child: Text('لا توجد سجلات في قسم $label حالياً'));
    }
    return ListView.builder(
      padding: const EdgeInsets.all(12),
      itemCount: rows.length,
      itemBuilder: (_, i) {
        final item = rows[i];
        final id = (item['offerId'] ??
                item['reservationId'] ??
                item['saleId'] ??
                item['documentId'] ??
                item['requestCode'] ??
                '')
            .toString();
        return Card(
          child: ListTile(
            leading: Icon(Icons.folder_outlined,
                size: RpPalette.iconSize, color: iconColor),
            title: Text('$label · $id'),
            subtitle: Text('الحالة: ${item['status'] ?? ''}'),
            trailing: (_selectedIdx == 7 &&
                    (item['offerId'] ?? '').toString().isNotEmpty &&
                    (item['requestId'] ?? '').toString().isNotEmpty)
                ? TextButton(
                    onPressed: () async {
                      final resp = await showDialog<Map<String, dynamic>>(
                        context: context,
                        builder: (_) => RpRespondOfferDialog(
                          requestId: (item['requestId'] ?? '').toString(),
                          offerId: (item['offerId'] ?? '').toString(),
                        ),
                      );
                      if (resp != null) {
                        try {
                          await _service.manageOffer(resp);
                          if (mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(content: Text('تم تسجيل ردك بنجاح')),
                            );
                          }
                          await _load();
                        } catch (_) {
                          if (mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(content: Text('تعذر تسجيل الرد.')),
                            );
                          }
                        }
                      }
                    },
                    child: const Text('رد'),
                  )
                : null,
          ),
        );
      },
    );
  }
}
