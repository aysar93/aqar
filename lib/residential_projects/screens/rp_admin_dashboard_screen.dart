import 'package:flutter/material.dart';
import '../models/rp_models.dart';
import '../services/rp_service.dart';
import '../widgets/rp_admin_banners_sales_views.dart';
import '../widgets/rp_admin_sections_views.dart';
import 'rp_verification_screen.dart';
import '../widgets/rp_crystal_theme.dart';
import '../widgets/rp_design_system.dart';
import '../widgets/rp_notifications_center.dart';
import '../widgets/rp_mediation_dialogs.dart';
import '../widgets/rp_portal_drawer.dart';
import '../widgets/rp_structure_management_view.dart';
import 'rp_appointments_screens.dart';
import 'rp_complex_edit_screen.dart';
import 'rp_project_details_screen.dart';

class RpAdminDashboardScreen extends StatefulWidget {
  const RpAdminDashboardScreen({
    super.key,
    this.service,
    this.initialMetrics,
    this.initialProjects,
  });

  final RpService? service;
  final RpDashboardMetrics? initialMetrics;
  final List<RpProject>? initialProjects;

  @override
  State<RpAdminDashboardScreen> createState() => _RpAdminDashboardScreenState();
}

class _RpAdminDashboardScreenState extends State<RpAdminDashboardScreen> {
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();
  late final RpService _service = widget.service ?? RpService();
  RpDashboardMetrics _metrics = const RpDashboardMetrics();
  List<RpProject> _projects = [];
  List<Map<String, dynamic>> _requests = [];
  List<Map<String, dynamic>> _offers = [];
  List<Map<String, dynamic>> _reservations = [];
  List<Map<String, dynamic>> _sales = [];
  List<Map<String, dynamic>> _documents = [];
  List<Map<String, dynamic>> _complaints = [];
  List<Map<String, dynamic>> _commissions = [];
  List<Map<String, dynamic>> _appointments = [];
  bool _loading = true;
  bool _saving = false;
  String? _error;
  int _selectedSection = 0;
  String _projectSearch = '';
  String _projectStatusFilter = 'all';

  static const List<RpPortalSection> _sections = [
    RpPortalSection(group: 'نظرة عامة', title: 'لوحة المؤشرات', icon: Icons.dashboard_outlined),
    RpPortalSection(group: 'إدارة المشاريع', title: 'إدارة المشاريع', icon: Icons.apartment_outlined),
    RpPortalSection(group: 'إدارة المشاريع', title: 'المباني والطوابق', icon: Icons.layers_outlined),
    RpPortalSection(group: 'إدارة المشاريع', title: 'الوحدات', icon: Icons.meeting_room_outlined),
    RpPortalSection(group: 'إدارة العملاء والطلبات', title: 'الطلبات', icon: Icons.inbox_outlined),
    RpPortalSection(group: 'إدارة العملاء والطلبات', title: 'إدارة مواعيد المشاريع السكنية', icon: Icons.calendar_month_outlined),
    RpPortalSection(group: 'إدارة العملاء والطلبات', title: 'مركز الوساطة والتفاوض', icon: Icons.forum_outlined),
    RpPortalSection(group: 'إدارة العملاء والطلبات', title: 'المواعيد واللقاءات', icon: Icons.event_available_outlined),
    RpPortalSection(group: 'العمليات المالية', title: 'المبيعات', icon: Icons.handshake_outlined),
    RpPortalSection(group: 'العمليات المالية', title: 'العمولات', icon: Icons.payments_outlined),
    RpPortalSection(group: 'العمليات المالية', title: 'التقارير', icon: Icons.bar_chart_outlined),
    RpPortalSection(group: 'الإدارة والمحتوى', title: 'الملاك والمطورون', icon: Icons.business_center_outlined),
    RpPortalSection(group: 'الإدارة والمحتوى', title: 'المشرفون', icon: Icons.supervisor_account_outlined),
    RpPortalSection(group: 'الإدارة والمحتوى', title: 'الوثائق والعقود', icon: Icons.description_outlined),
    RpPortalSection(group: 'الإدارة والمحتوى', title: 'المحتوى والوسائط', icon: Icons.perm_media_outlined),
    RpPortalSection(group: 'الإدارة والمحتوى', title: 'بنرات المشاريع', icon: Icons.view_carousel_outlined),
    RpPortalSection(group: 'الإدارة والمحتوى', title: 'الشكاوى والنزاعات', icon: Icons.gavel_outlined),
    RpPortalSection(group: 'الإدارة والمحتوى', title: 'سجل التدقيق', icon: Icons.history_outlined),
    RpPortalSection(group: 'الإدارة والمحتوى', title: 'إعدادات مركز المبيعات', icon: Icons.support_agent_outlined),
    RpPortalSection(group: 'الإدارة والمحتوى', title: 'توثيق المجمعات', icon: Icons.verified_user_outlined),
  ];

  @override
  void initState() {
    super.initState();
    if (widget.initialMetrics != null || widget.initialProjects != null) {
      _metrics = widget.initialMetrics ?? const RpDashboardMetrics();
      _projects = widget.initialProjects ?? [];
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
          _requests = listOf('requests');
          _offers = listOf('offers');
          _reservations = listOf('reservations');
          _sales = listOf('sales');
          _documents = listOf('documents');
          _complaints = listOf('complaints');
          _commissions = listOf('commissions');
          _appointments = listOf('appointments');
          _loading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = 'تعذر تحميل بيانات لوحة الإدارة: $e';
          _loading = false;
        });
      }
    }
  }

  Future<void> _openProjectFormDialog({RpProject? existing}) async {
    final saved = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => RpComplexEditScreen(
          service: _service,
          project: existing,
          metrics: _metrics,
        ),
      ),
    );
    if (saved == true && mounted) {
      await _load();
    }
  }

  Future<void> _runMutation(
    Future<dynamic> Function() action, {
    required String successMessage,
  }) async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      await action();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(successMessage)),
        );
      }
      await _load();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
                'تعذر تنفيذ العملية حالياً، يرجى التحقق من البيانات والمحاولة لاحقاً.'),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _openAssignRoleDialog(String role) async {
    final payload = await showDialog<Map<String, dynamic>>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _RpAssignRoleDialog(
        role: role,
        projects: _projects,
      ),
    );
    if (payload != null) {
      await _runMutation(
        () => _service.assignProjectRole(
          targetUid: payload['targetUid'] as String,
          role: payload['role'] as String,
          projectIds: payload['projectIds'] as List<String>,
          enabled: payload['enabled'] as bool,
        ),
        successMessage: role == 'owner'
            ? 'تم تحديث ربط المالك بالمشروع'
            : 'تم تحديث إسناد المشرف للمشروع',
      );
    }
  }

  Future<void> _openCommissionDialog() async {
    final payload = await showDialog<Map<String, dynamic>>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _RpCommissionAgreementDialog(projects: _projects),
    );
    if (payload != null) {
      await _runMutation(
        () => _service.manageSaleAndCommission(payload),
        successMessage: 'تم حفظ اتفاقية العمولة بنجاح',
      );
    }
  }

  Future<void> _openDocumentReviewDialog(Map<String, dynamic> docItem) async {
    final docId = (docItem['documentId'] ?? '').toString();
    if (docId.isEmpty) return;
    final result = await showDialog<Map<String, String>>(
      context: context,
      builder: (_) => const _RpDocumentReviewDialog(),
    );
    if (result != null) {
      await _runMutation(
        () => _service.manageDocumentAndComplaint({
          'mode': 'review_doc',
          'documentId': docId,
          'status': result['status'],
          'reviewNote': result['reviewNote'],
        }),
        successMessage: 'تم تحديث حالة المستند بنجاح',
      );
    }
  }

  Future<void> _openComplaintResolveDialog(Map<String, dynamic> comp) async {
    final compId = (comp['complaintId'] ?? '').toString();
    if (compId.isEmpty) return;
    final resolution = await showDialog<String>(
      context: context,
      builder: (_) => const _RpComplaintResolveDialog(),
    );
    if (resolution != null) {
      await _runMutation(
        () => _service.manageDocumentAndComplaint({
          'mode': 'resolve_complaint',
          'complaintId': compId,
          'resolution': resolution,
        }),
        successMessage: 'تم إغلاق الشكوى وتسجيل القرار',
      );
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
          headerTitle: 'أقسام المشاريع السكنية',
          sections: _sections,
          selectedIndex: _selectedSection,
          onSelect: (idx) => setState(() => _selectedSection = idx),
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
          titleSpacing: 0,
          title: const Text(
            'إدارة المشاريع السكنية',
            style: TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.bold,
              color: Colors.white,
            ),
          ),
          actions: [
            const RpNotificationBellButton(roleFilter: 'admin'),
            IconButton(
              tooltip: 'إنشاء مشروع',
              icon: const Icon(Icons.add_business_outlined,
                  size: RpPalette.iconSize, color: RpPalette.iconOnDark),
              onPressed: () => _openProjectFormDialog(),
            ),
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
                section: _sections[_selectedSection],
                cardBg: cardBg,
                menuTooltip: 'قائمة الأقسام',
                onOpenMenu: () => _scaffoldKey.currentState?.openDrawer(),
              ),
              Expanded(
                child: _loading
                    ? const Center(child: CircularProgressIndicator())
                    : _selectedSection == 0
                        ? _buildKpisView(cardBg)
                        : _buildSectionList(cardBg),
              ),
            ],
          ),
        ),
      ),
    ),
    );
  }

  Widget _buildKpisView(Color cardBg) {
    final items = <Map<String, String>>[
      {'label': 'إجمالي المشاريع', 'val': '${_metrics.totalProjects}'},
      {'label': 'المنشورة', 'val': '${_metrics.publishedProjects}'},
      {'label': 'قيد المراجعة', 'val': '${_metrics.pendingReviewProjects}'},
      {'label': 'المتوقفة', 'val': '${_metrics.pausedProjects}'},
      {'label': 'المباني', 'val': '${_metrics.buildings}'},
      {'label': 'الطوابق', 'val': '${_metrics.floors}'},
      {'label': 'إجمالي الوحدات', 'val': '${_metrics.units}'},
      {'label': 'المتاحة', 'val': '${_metrics.availableUnits}'},
      {'label': 'المحجوزة', 'val': '${_metrics.reservedUnits}'},
      {'label': 'المباعة', 'val': '${_metrics.soldUnits}'},
      {'label': 'الطلبات الجديدة', 'val': '${_metrics.newRequests}'},
      {'label': 'الحجوزات', 'val': '${_metrics.reservations}'},
      {'label': 'المبيعات', 'val': '${_metrics.sales}'},
      {
        'label': 'عمولات متوقعة',
        'val': _metrics.expectedCommissions.toStringAsFixed(0)
      },
      {
        'label': 'عمولات مستحقة',
        'val': _metrics.dueCommissions.toStringAsFixed(0)
      },
      {
        'label': 'عمولات محصلة',
        'val': _metrics.collectedCommissions.toStringAsFixed(0)
      },
      {
        'label': 'عمولات متأخرة',
        'val': _metrics.overdueCommissions.toStringAsFixed(0)
      },
    ];
    return GridView.builder(
      padding: const EdgeInsets.all(12),
      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: 190,
        childAspectRatio: 1.65,
        crossAxisSpacing: 10,
        mainAxisSpacing: 10,
      ),
      itemCount: items.length,
      itemBuilder: (_, i) => Card(
        color: cardBg,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(items[i]['val']!,
                  style: const TextStyle(
                      color: RpPalette.gold,
                      fontWeight: FontWeight.bold,
                      fontSize: 18)),
              const SizedBox(height: 4),
              Text(items[i]['label']!,
                  textAlign: TextAlign.center,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 12)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSectionList(Color cardBg) {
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
    final title = _sections[_selectedSection].title;
    final iconColor = RpPalette.iconColor(context);
    if (_selectedSection == 19) {
      return RpAdminVerificationReviewView(
        service: _service,
        projects: _projects,
        onRefreshParent: _load,
      );
    }
    if (_selectedSection == 2 || _selectedSection == 3) {
      return RpStructureManagementView(
        projects: _projects,
        service: _service,
        initialMode: _selectedSection == 2 ? 'buildings_floors' : 'units',
        onRefreshParent: _load,
        metrics: _metrics,
      );
    }
    if (_selectedSection == 11 || _selectedSection == 12) {
      final isOwnerSection = _selectedSection == 11;
      return ListView(
        padding: const EdgeInsets.all(14),
        children: [
          Card(
            color: cardBg,
            child: ListTile(
              leading: Icon(
                  isOwnerSection
                      ? Icons.business_center_outlined
                      : Icons.supervisor_account_outlined,
                  size: RpPalette.iconSize,
                  color: iconColor),
              title: Text(isOwnerSection
                  ? 'ربط الملاك بالمشاريع السكنية'
                  : 'إسناد المشرفين للمشاريع السكنية'),
              subtitle: Text(isOwnerSection
                  ? 'يربط حساباً موجوداً (UID) كمالك دون إنشاء حساب جديد.'
                  : 'يقيّد المشرف بالمشاريع المسندة إليه فقط دون صلاحية البيع النهائي أو العمولات.'),
            ),
          ),
          const SizedBox(height: 10),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                backgroundColor: RpPalette.gold,
                foregroundColor: RpPalette.navy,
              ),
              onPressed: _projects.isEmpty
                  ? null
                  : () => _openAssignRoleDialog(
                        isOwnerSection ? 'owner' : 'manager',
                      ),
              icon: const Icon(Icons.person_add_outlined,
                  size: 18, color: RpPalette.navy),
              label: Text(
                  isOwnerSection ? 'ربط مالك بمشروع' : 'تعيين مشرف لمشروع'),
            ),
          ),
        ],
      );
    }
    if (_selectedSection == 5 || _selectedSection == 7) {
      return RpAdminAppointmentsCalendarView(
        appointments: _appointments,
        service: _service,
        onRefresh: _load,
      );
    }
    if (_selectedSection == 1) {
      if (_projects.isEmpty) {
        return Center(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.apartment_outlined, size: 42, color: iconColor),
                const SizedBox(height: 10),
                const Text('لا توجد مشاريع مسجلة بعد'),
                const SizedBox(height: 12),
                ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: RpPalette.gold,
                    foregroundColor: RpPalette.navy,
                  ),
                  onPressed: () => _openProjectFormDialog(),
                  icon: const Icon(Icons.add_business_outlined,
                      size: 18, color: RpPalette.navy),
                  label: const Text('إنشاء مشروع جديد'),
                ),
              ],
            ),
          ),
        );
      }
      final filteredProjects = _projects.where((p) {
        final q = _projectSearch.trim().toLowerCase();
        if (q.isNotEmpty &&
            !p.name.toLowerCase().contains(q) &&
            !p.city.toLowerCase().contains(q) &&
            !p.area.toLowerCase().contains(q)) {
          return false;
        }
        if (_projectStatusFilter != 'all' && p.status != _projectStatusFilter) {
          return false;
        }
        return true;
      }).toList();

      return ListView(
        padding: const EdgeInsets.all(12),
        children: [
          TextField(
            decoration: const InputDecoration(
              hintText: 'ابحث باسم المجمع أو المدينة أو المنطقة...',
              prefixIcon: Icon(Icons.search_outlined),
              border: OutlineInputBorder(),
              isDense: true,
            ),
            onChanged: (v) => setState(() => _projectSearch = v),
          ),
          const SizedBox(height: 8),
          DropdownButtonFormField<String>(
            isExpanded: true,
            initialValue: _projectStatusFilter,
            decoration: const InputDecoration(
              labelText: 'تصفية حسب الحالة',
              border: OutlineInputBorder(),
              isDense: true,
            ),
            items: const [
              DropdownMenuItem(value: 'all', child: Text('جميع الحالات')),
              DropdownMenuItem(value: 'published', child: Text('منشور')),
              DropdownMenuItem(value: 'draft', child: Text('مسودة')),
              DropdownMenuItem(value: 'pending_review', child: Text('قيد المراجعة')),
              DropdownMenuItem(value: 'paused', child: Text('متوقف مؤقتاً')),
              DropdownMenuItem(value: 'hidden', child: Text('غير معروض')),
            ],
            onChanged: (v) {
              if (v != null) setState(() => _projectStatusFilter = v);
            },
          ),
          const SizedBox(height: 10),
          if (filteredProjects.isEmpty)
            const Padding(
              padding: EdgeInsets.all(20),
              child: Center(child: Text('لا توجد مجمعات مطابقة للبحث')),
            )
          else
            for (final p in filteredProjects)
              Card(
                color: cardBg,
                child: ListTile(
                  leading: const RpCrystalIcon(
                      icon: Icons.apartment_outlined, boxSize: 38),
                  title: Text(p.name),
                  subtitle: Text(
                      '${p.city}${p.area.isNotEmpty ? ' · ${p.area}' : ''} · ${RpLabels.projectStatus(p.status)} · ${p.managedByPlatformOnly ? 'إدارة المنصة بالكامل' : 'مرتبط بمالك'}'),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        tooltip: 'معاينة المجمع',
                        icon: Icon(Icons.visibility_outlined,
                            size: RpPalette.iconSize, color: iconColor),
                        onPressed: () {
                          Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => RpProjectDetailsScreen(
                                project: p,
                                service: _service,
                              ),
                            ),
                          );
                        },
                      ),
                      IconButton(
                        tooltip: p.isVerified
                            ? 'إدارة توثيق المجمع (موثّق)'
                            : 'توثيق المجمع مباشرة',
                        icon: Icon(
                          p.isVerified
                              ? Icons.verified
                              : Icons.verified_user_outlined,
                          size: RpPalette.iconSize,
                          color: p.isVerified
                              ? const Color(0xFF16A34A)
                              : iconColor,
                        ),
                        onPressed: () {
                          Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => Scaffold(
                                appBar: AppBar(
                                  title: Text('توثيق المجمع · ${p.name}'),
                                ),
                                body: SafeArea(
                                  top: false,
                                  child: RpAdminVerificationReviewView(
                                    service: _service,
                                    projects: [p],
                                    initialProjectId: p.projectId,
                                    onRefreshParent: _load,
                                  ),
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                      IconButton(
                        tooltip: 'تعديل بيانات المجمع',
                        icon: Icon(Icons.edit_outlined,
                            size: RpPalette.iconSize, color: iconColor),
                        onPressed: () => _openProjectFormDialog(existing: p),
                      ),
                    ],
                  ),
                  onTap: () => _openProjectFormDialog(existing: p),
                ),
              ),
        ],
      );
    }

    if (_selectedSection == 6) {
      return RpMediationLogView(
        projects: _projects,
        requests: _requests,
        service: _service,
        cardBg: cardBg,
      );
    }

    if (_selectedSection == 4) {
      return RpAdminRequestsView(
        requests: _requests,
        projects: _projects,
        cardBg: cardBg,
        onSendMessage: (item) async {
          final reqId = (item['requestId'] ?? '').toString();
          if (reqId.isEmpty) return;
          final msg = await showDialog<Map<String, dynamic>>(
            context: context,
            builder: (_) => RpMediationMessageDialog(
              requestId: reqId,
              defaultChannel: 'customer',
              allowChannelSwitch: true,
              allowInternalNote: true,
              service: _service,
            ),
          );
          if (msg != null) {
            await _runMutation(
              () => _service.sendMediationMessage(
                requestId: msg['requestId'] as String,
                channel: msg['channel'] as String,
                text: msg['text'] as String,
                isInternalNote: msg['isInternalNote'] as bool,
              ),
              successMessage: 'تم إرسال الرسالة بنجاح',
            );
          }
        },
        onCreateOffer: (item) async {
          final reqId = (item['requestId'] ?? '').toString();
          if (reqId.isEmpty) return;
          final offer = await showDialog<Map<String, dynamic>>(
            context: context,
            builder: (_) => RpCreateOfferDialog(requestId: reqId),
          );
          if (offer != null) {
            await _runMutation(
              () => _service.manageOffer(offer),
              successMessage: 'تم إنشاء العرض بنجاح',
            );
          }
        },
        onCreateSale: (item) async {
          final projId = (item['projectId'] ?? '').toString();
          final reqId = (item['requestId'] ?? '').toString();
          final unitId = (item['unitId'] ?? '').toString();
          final agreedPrice =
              num.tryParse((item['agreedPrice'] ?? '0').toString()) ?? 0;
          if (projId.isEmpty || reqId.isEmpty || unitId.isEmpty || agreedPrice <= 0) {
            if (mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  content: Text(
                    'لإعداد صفقة بيع يجب تحديد الوحدة والسعر المتفق عليه من شاشة العروض.',
                  ),
                ),
              );
            }
            return;
          }
          await _runMutation(
            () => _service.manageSaleAndCommission({
              'action': 'prepare_sale',
              'projectId': projId,
              'unitId': unitId,
              'requestId': reqId,
              'agreedPrice': agreedPrice,
            }),
            successMessage: 'تم تجهيز ملف الصفقة للمراجعة النهائية',
          );
        },
      );
    }
    if (_selectedSection == 14) {
      return RpAdminMediaOverviewView(
        projects: _projects,
        cardBg: cardBg,
        onEditProject: (p) => _openProjectFormDialog(existing: p),
      );
    }
    if (_selectedSection == 15) {
      return RpAdminBannersView(projects: _projects, service: _service);
    }
    if (_selectedSection == 18) {
      return RpAdminSalesCenterView(projects: _projects, service: _service);
    }
    if (_selectedSection == 10 || _selectedSection == 17) {
      return RpAdminReportsAndAuditView(
        title: title,
        metrics: _metrics,
        projects: _projects,
        requests: _requests,
        appointments: _appointments,
        sales: _sales,
        commissions: _commissions,
        complaints: _complaints,
        offersCount: _offers.length,
        reservationsCount: _reservations.length,
        cardBg: cardBg,
      );
    }
    List<Map<String, dynamic>> rows;
    String emptyMsg;
    if (_selectedSection == 8) {
      rows = _sales;
      emptyMsg = 'لا توجد مبيعات مسجلة حالياً';
    } else if (_selectedSection == 9) {
      rows = _commissions;
      emptyMsg = 'لا توجد عمولات مسجلة حالياً';
    } else if (_selectedSection == 13) {
      rows = _documents;
      emptyMsg = 'لا توجد مستندات للمراجعة حالياً';
    } else if (_selectedSection == 16) {
      rows = _complaints;
      emptyMsg = 'لا توجد شكاوى مفتوحة حالياً';
    } else {
      return RpAdminReportsAndAuditView(
        title: title,
        metrics: _metrics,
        projects: _projects,
        requests: _requests,
        appointments: _appointments,
        sales: _sales,
        commissions: _commissions,
        complaints: _complaints,
        offersCount: _offers.length,
        reservationsCount: _reservations.length,
        cardBg: cardBg,
      );
    }

    if (rows.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(emptyMsg),
              if (_selectedSection == 9 && _projects.isNotEmpty) ...[
                const SizedBox(height: 12),
                ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: RpPalette.gold,
                    foregroundColor: RpPalette.navy,
                  ),
                  onPressed: _openCommissionDialog,
                  icon: const Icon(Icons.add_outlined,
                      size: 18, color: RpPalette.navy),
                  label: const Text('إضافة اتفاقية عمولة'),
                ),
              ],
            ],
          ),
        ),
      );
    }
    return ListView.builder(
      padding: const EdgeInsets.all(12),
      itemCount:
          rows.length + (_selectedSection == 9 && _projects.isNotEmpty ? 1 : 0),
      itemBuilder: (_, i) {
        if (_selectedSection == 9 && _projects.isNotEmpty && i == 0) {
          return Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: RpPalette.gold,
                  foregroundColor: RpPalette.navy,
                ),
                onPressed: _openCommissionDialog,
                icon: const Icon(Icons.add_outlined,
                    size: 18, color: RpPalette.navy),
                label: const Text('إضافة اتفاقية عمولة'),
              ),
            ),
          );
        }
        final item =
            rows[_selectedSection == 9 && _projects.isNotEmpty ? i - 1 : i];
        final id = (item['requestCode'] ??
                item['offerId'] ??
                item['reservationId'] ??
                item['saleId'] ??
                item['commissionId'] ??
                item['documentId'] ??
                item['complaintId'] ??
                '')
            .toString();
        final status = (item['status'] ?? '').toString();
        final projId = (item['projectId'] ?? '').toString();
        final projName = _projects
            .where((p) => p.projectId == projId)
            .map((p) => p.name)
            .firstOrNull;
        final itemTitle = (item['title'] ?? '').toString().trim();
        final amount = item['salePrice'] ?? item['amount'] ?? item['commissionAmount'];
        final rate = item['commissionRate'] ?? item['rate'];
        final displayTitle = itemTitle.isNotEmpty
            ? itemTitle
            : (projName != null ? '$title · $projName ($id)' : '$title · $id');
        final subParts = <String>[
          'الحالة: ${status.isEmpty ? 'جديد' : status}',
          if (projName != null && itemTitle.isNotEmpty) 'المجمع: $projName',
          if (amount != null) 'المبلغ: $amount',
          if (rate != null) 'النسبة: $rate%',
        ];
        return Card(
          color: cardBg,
          child: ListTile(
            leading: Icon(Icons.fact_check_outlined,
                size: RpPalette.iconSize, color: iconColor),
            title: Text(displayTitle),
            subtitle: Text(subParts.join(' · ')),
            trailing: _selectedSection == 8 &&
                    status != 'approved' &&
                    status != 'completed' &&
                    id.isNotEmpty
                ? TextButton(
                    onPressed: _saving
                        ? null
                        : () {
                            final agId =
                                (item['agreementId'] ?? '').toString().trim();
                            if (agId.isEmpty) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                  content: Text(
                                    'يرجى ربط اتفاقية عمولة معتمدة بالصفقة قبل الاعتماد النهائي.',
                                  ),
                                ),
                              );
                              return;
                            }
                            _runMutation(
                              () => _service.manageSaleAndCommission({
                                'action': 'admin_complete_sale',
                                'saleId': id,
                                'agreementId': agId,
                              }),
                              successMessage: 'تم اعتماد البيع النهائي بنجاح',
                            );
                          },
                    child: const Text('اعتماد البيع'),
                  )
                : _selectedSection == 13
                ? TextButton(
                    onPressed: () => _openDocumentReviewDialog(item),
                    child: const Text('مراجعة'),
                  )
                : _selectedSection == 16
                    ? TextButton(
                        onPressed: () => _openComplaintResolveDialog(item),
                        child: const Text('معالجة'),
                      )
                    : ((_selectedSection == 4 || _selectedSection == 6) &&
                            (item['requestId'] ?? '').toString().isNotEmpty)
                        ? Wrap(
                            spacing: 4,
                            children: [
                              IconButton(
                                tooltip: 'إرسال رسالة وساطة',
                                icon: Icon(Icons.chat_bubble_outline,
                                    size: RpPalette.iconSize, color: iconColor),
                                onPressed: () async {
                                  final reqId =
                                      (item['requestId'] ?? '').toString();
                                  final msg =
                                      await showDialog<Map<String, dynamic>>(
                                    context: context,
                                    builder: (_) => RpMediationMessageDialog(
                                      requestId: reqId,
                                      defaultChannel: 'customer',
                                      allowChannelSwitch: true,
                                      allowInternalNote: true,
                                      service: _service,
                                    ),
                                  );
                                  if (msg != null) {
                                    await _runMutation(
                                      () => _service.sendMediationMessage(
                                        requestId: msg['requestId'] as String,
                                        channel: msg['channel'] as String,
                                        text: msg['text'] as String,
                                        isInternalNote:
                                            msg['isInternalNote'] as bool,
                                      ),
                                      successMessage: 'تم إرسال الرسالة بنجاح',
                                    );
                                  }
                                },
                              ),
                              IconButton(
                                tooltip: 'إنشاء عرض سعر',
                                icon: Icon(Icons.request_quote_outlined,
                                    size: RpPalette.iconSize, color: iconColor),
                                onPressed: () async {
                                  final reqId =
                                      (item['requestId'] ?? '').toString();
                                  final offer =
                                      await showDialog<Map<String, dynamic>>(
                                    context: context,
                                    builder: (_) =>
                                        RpCreateOfferDialog(requestId: reqId),
                                  );
                                  if (offer != null) {
                                    await _runMutation(
                                      () => _service.manageOffer(offer),
                                      successMessage: 'تم إنشاء العرض بنجاح',
                                    );
                                  }
                                },
                              ),
                            ],
                          )
                        : null,
          ),
        );
      },
    );
  }
}

class _RpProjectFormDialog extends StatefulWidget {
  const _RpProjectFormDialog();
  final RpProject? existing = null;

  @override
  State<_RpProjectFormDialog> createState() => _RpProjectFormDialogState();
}

class _RpProjectFormDialogState extends State<_RpProjectFormDialog> {
  late final TextEditingController _nameCtrl;
  late final TextEditingController _cityCtrl;
  late final TextEditingController _areaCtrl;
  late final TextEditingController _descCtrl;
  late final TextEditingController _priceCtrl;
  late final TextEditingController _deliveryCtrl;
  late final TextEditingController _coverCtrl;
  late final TextEditingController _existingAmenitiesCtrl;
  late final TextEditingController _plannedAmenitiesCtrl;
  final TextEditingController _ownerCtrl = TextEditingController();

  late String _projectType;
  late String _constructionStatus;
  late String _status;
  int _step = 0;
  String? _formError;

  bool get _isEdit => widget.existing != null;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    _nameCtrl = TextEditingController(text: e?.name ?? '');
    _cityCtrl = TextEditingController(text: e?.city ?? 'الأنبار');
    _areaCtrl = TextEditingController(text: e?.area ?? '');
    _descCtrl = TextEditingController(text: e?.description ?? '');
    _priceCtrl = TextEditingController(
      text: (e != null && e.startingPrice > 0)
          ? e.startingPrice.toStringAsFixed(0)
          : '',
    );
    _deliveryCtrl = TextEditingController(text: e?.deliveryDate ?? '');
    _coverCtrl = TextEditingController(text: e?.coverImageUrl ?? '');
    _existingAmenitiesCtrl =
        TextEditingController(text: e?.existingAmenities.join('، ') ?? '');
    _plannedAmenitiesCtrl =
        TextEditingController(text: e?.plannedAmenities.join('، ') ?? '');
    _projectType = e?.projectType ?? 'residential_complex';
    _constructionStatus = e?.constructionStatus ?? 'under_construction';
    _status = e?.status ?? 'draft';
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _cityCtrl.dispose();
    _areaCtrl.dispose();
    _descCtrl.dispose();
    _priceCtrl.dispose();
    _deliveryCtrl.dispose();
    _coverCtrl.dispose();
    _existingAmenitiesCtrl.dispose();
    _plannedAmenitiesCtrl.dispose();
    _ownerCtrl.dispose();
    super.dispose();
  }

  List<String> _splitCsv(String raw) => raw
      .split(RegExp(r'[,،\n]'))
      .map((e) => e.trim())
      .where((e) => e.isNotEmpty)
      .toList();

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: AlertDialog(
        title: Text(
          _isEdit ? 'تعديل المشروع السكني' : 'إنشاء مشروع سكني جديد',
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
        ),
        content: SizedBox(
          width: 460,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    for (int i = 0; i < 3; i++)
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 2),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(8),
                            onTap: () => setState(() => _step = i),
                            child: Container(
                              padding: const EdgeInsets.symmetric(vertical: 8),
                              decoration: BoxDecoration(
                                color: _step == i
                                    ? RpPalette.gold
                                    : Colors.grey.withValues(alpha: 0.16),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Text(
                                i == 0
                                    ? '1. أساسي'
                                    : i == 1
                                        ? '2. السعر والمالك'
                                        : '3. المحتوى',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.bold,
                                  color: _step == i ? RpPalette.navy : null,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                if (_step == 0) ...[
                  TextField(
                    controller: _nameCtrl,
                    decoration:
                        const InputDecoration(labelText: 'اسم المشروع *'),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _cityCtrl,
                    decoration: const InputDecoration(labelText: 'المدينة'),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _areaCtrl,
                    decoration: const InputDecoration(labelText: 'المنطقة'),
                  ),
                  const SizedBox(height: 8),
                  DropdownButtonFormField<String>(
                    isExpanded: true,
                    initialValue: _projectType,
                    decoration: const InputDecoration(labelText: 'نوع المشروع'),
                    items: const [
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
                      if (v != null) setState(() => _projectType = v);
                    },
                  ),
                  const SizedBox(height: 8),
                  DropdownButtonFormField<String>(
                    isExpanded: true,
                    initialValue: _constructionStatus,
                    decoration: const InputDecoration(labelText: 'حالة البناء'),
                    items: const [
                      DropdownMenuItem(
                          value: 'under_construction',
                          child: Text('قيد الإنشاء')),
                      DropdownMenuItem(
                          value: 'ready', child: Text('جاهز للتسليم')),
                      DropdownMenuItem(
                          value: 'planned', child: Text('قيد التخطيط')),
                    ],
                    onChanged: (v) {
                      if (v != null) setState(() => _constructionStatus = v);
                    },
                  ),
                ] else if (_step == 1) ...[
                  TextField(
                    controller: _priceCtrl,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                        labelText: 'السعر الابتدائي (د.ع — اختياري)'),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _deliveryCtrl,
                    decoration: const InputDecoration(
                        labelText: 'موعد التسليم المتوقع (اختياري)'),
                  ),
                  const SizedBox(height: 8),
                  if (!_isEdit)
                    TextField(
                      controller: _ownerCtrl,
                      decoration: const InputDecoration(
                          labelText:
                              'معرف المالك UID (اختياري — يمكن الربط لاحقاً)'),
                    ),
                  const SizedBox(height: 8),
                  DropdownButtonFormField<String>(
                    isExpanded: true,
                    initialValue: _status,
                    decoration: const InputDecoration(labelText: 'حالة النشر'),
                    items: const [
                      DropdownMenuItem(value: 'draft', child: Text('مسودة')),
                      DropdownMenuItem(
                          value: 'pending_review', child: Text('قيد المراجعة')),
                      DropdownMenuItem(
                          value: 'published', child: Text('منشور')),
                      DropdownMenuItem(
                          value: 'paused', child: Text('متوقف مؤقتاً')),
                      DropdownMenuItem(
                          value: 'archived', child: Text('مؤرشف')),
                    ],
                    onChanged: (v) {
                      if (v != null) setState(() => _status = v);
                    },
                  ),
                ] else ...[
                  TextField(
                    controller: _descCtrl,
                    maxLines: 3,
                    decoration: const InputDecoration(
                        labelText: 'وصف المشروع (اختياري)'),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _coverCtrl,
                    decoration: const InputDecoration(
                        labelText: 'رابط صورة الغلاف (اختياري)'),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _existingAmenitiesCtrl,
                    decoration: const InputDecoration(
                        labelText: 'المرافق المتوفرة فعلياً (مفصولة بفاصلة)'),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _plannedAmenitiesCtrl,
                    decoration: const InputDecoration(
                        labelText:
                            'المرافق المخطط لها مستقبلاً (مفصولة بفاصلة)'),
                  ),
                ],
                if (_formError != null) ...[
                  const SizedBox(height: 10),
                  Text(
                    _formError!,
                    style:
                        const TextStyle(color: Colors.redAccent, fontSize: 12),
                  ),
                ],
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('إلغاء'),
          ),
          if (_step > 0)
            TextButton(
              onPressed: () => setState(() => _step--),
              child: const Text('السابق'),
            ),
          if (_step < 2)
            ElevatedButton(
              onPressed: () {
                if (_step == 0 && _nameCtrl.text.trim().isEmpty) {
                  setState(() => _formError = 'يرجى إدخال اسم المشروع أولاً.');
                  return;
                }
                setState(() {
                  _formError = null;
                  _step++;
                });
              },
              child: const Text('التالي'),
            )
          else
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: RpPalette.gold,
                foregroundColor: RpPalette.navy,
              ),
              onPressed: () {
                if (_nameCtrl.text.trim().isEmpty) {
                  setState(() {
                    _step = 0;
                    _formError = 'يرجى إدخال اسم المشروع أولاً.';
                  });
                  return;
                }
                final parsedPrice = double.tryParse(_priceCtrl.text.trim()) ?? 0;
                Navigator.pop<Map<String, dynamic>>(context, {
                  if (_isEdit) 'projectId': widget.existing!.projectId,
                  'name': _nameCtrl.text.trim(),
                  'city': _cityCtrl.text.trim().isEmpty
                      ? 'الأنبار'
                      : _cityCtrl.text.trim(),
                  'area': _areaCtrl.text.trim(),
                  'projectType': _projectType,
                  'constructionStatus': _constructionStatus,
                  'description': _descCtrl.text.trim(),
                  'startingPrice': parsedPrice,
                  'deliveryDate': _deliveryCtrl.text.trim(),
                  'coverImageUrl': _coverCtrl.text.trim(),
                  'existingAmenities': _splitCsv(_existingAmenitiesCtrl.text),
                  'plannedAmenities': _splitCsv(_plannedAmenitiesCtrl.text),
                  if (!_isEdit && _ownerCtrl.text.trim().isNotEmpty)
                    'ownerUid': _ownerCtrl.text.trim(),
                  'status': _status,
                });
              },
              child: Text(_isEdit ? 'حفظ التعديلات' : 'حفظ المشروع'),
            ),
        ],
      ),
    );
  }
}

class _RpAssignRoleDialog extends StatefulWidget {
  const _RpAssignRoleDialog({
    required this.role,
    required this.projects,
  });

  final String role;
  final List<RpProject> projects;

  @override
  State<_RpAssignRoleDialog> createState() => _RpAssignRoleDialogState();
}

class _RpAssignRoleDialogState extends State<_RpAssignRoleDialog> {
  final TextEditingController _uidCtrl = TextEditingController();
  late String _projectId = widget.projects.first.projectId;
  bool _enabled = true;
  String? _error;

  @override
  void dispose() {
    _uidCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isOwner = widget.role == 'owner';
    return Directionality(
      textDirection: TextDirection.rtl,
      child: AlertDialog(
        title: Text(isOwner ? 'ربط مالك بمشروع' : 'تعيين مشرف لمشروع'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: _uidCtrl,
              decoration:
                  const InputDecoration(labelText: 'معرف المستخدم UID *'),
            ),
            const SizedBox(height: 8),
            DropdownButtonFormField<String>(
              isExpanded: true,
              initialValue: _projectId,
              decoration: const InputDecoration(labelText: 'المشروع *'),
              items: [
                for (final p in widget.projects)
                  DropdownMenuItem(value: p.projectId, child: Text(p.name)),
              ],
              onChanged: (v) {
                if (v != null) setState(() => _projectId = v);
              },
            ),
            const SizedBox(height: 8),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(_enabled ? 'تفعيل الصلاحية' : 'سحب الصلاحية'),
              value: _enabled,
              onChanged: (v) => setState(() => _enabled = v),
            ),
            if (_error != null)
              Text(_error!,
                  style:
                      const TextStyle(color: Colors.redAccent, fontSize: 12)),
          ],
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('إلغاء')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: RpPalette.gold,
              foregroundColor: RpPalette.navy,
            ),
            onPressed: () {
              if (_uidCtrl.text.trim().isEmpty) {
                setState(() => _error = 'يرجى إدخال معرف المستخدم UID.');
                return;
              }
              Navigator.pop<Map<String, dynamic>>(context, {
                'targetUid': _uidCtrl.text.trim(),
                'role': widget.role,
                'projectIds': [_projectId],
                'enabled': _enabled,
              });
            },
            child: const Text('تأكيد'),
          ),
        ],
      ),
    );
  }
}

class _RpCommissionAgreementDialog extends StatefulWidget {
  const _RpCommissionAgreementDialog({required this.projects});
  final List<RpProject> projects;

  @override
  State<_RpCommissionAgreementDialog> createState() =>
      _RpCommissionAgreementDialogState();
}

class _RpCommissionAgreementDialogState
    extends State<_RpCommissionAgreementDialog> {
  late String _projectId = widget.projects.first.projectId;
  String _type = 'percentage';
  final TextEditingController _valueCtrl = TextEditingController();
  final TextEditingController _reasonCtrl = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _valueCtrl.dispose();
    _reasonCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: AlertDialog(
        title: const Text('اتفاقية عمولة المشروع'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            DropdownButtonFormField<String>(
              isExpanded: true,
              initialValue: _projectId,
              decoration: const InputDecoration(labelText: 'المشروع *'),
              items: [
                for (final p in widget.projects)
                  DropdownMenuItem(value: p.projectId, child: Text(p.name)),
              ],
              onChanged: (v) {
                if (v != null) setState(() => _projectId = v);
              },
            ),
            const SizedBox(height: 8),
            DropdownButtonFormField<String>(
              isExpanded: true,
              initialValue: _type,
              decoration: const InputDecoration(labelText: 'نوع العمولة'),
              items: const [
                DropdownMenuItem(
                    value: 'percentage', child: Text('نسبة مئوية %')),
                DropdownMenuItem(
                    value: 'fixed', child: Text('مبلغ ثابت (د.ع)')),
              ],
              onChanged: (v) {
                if (v != null) setState(() => _type = v);
              },
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _valueCtrl,
              keyboardType: TextInputType.number,
              decoration: InputDecoration(
                labelText: _type == 'percentage'
                    ? 'النسبة % *'
                    : 'المبلغ الثابت (د.ع) *',
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _reasonCtrl,
              decoration:
                  const InputDecoration(labelText: 'سبب التعديل (اختياري)'),
            ),
            if (_error != null)
              Text(_error!,
                  style:
                      const TextStyle(color: Colors.redAccent, fontSize: 12)),
          ],
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('إلغاء')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: RpPalette.gold,
              foregroundColor: RpPalette.navy,
            ),
            onPressed: () {
              final numVal = double.tryParse(_valueCtrl.text.trim());
              if (numVal == null || numVal < 0) {
                setState(() => _error = 'يرجى إدخال قيمة صحيحة.');
                return;
              }
              Navigator.pop<Map<String, dynamic>>(context, {
                'action': 'save_agreement',
                'projectId': _projectId,
                'commissionType': _type,
                if (_type == 'percentage') 'ratePercent': numVal,
                if (_type == 'fixed') 'fixedAmount': numVal,
                if (_reasonCtrl.text.trim().isNotEmpty)
                  'overrideReason': _reasonCtrl.text.trim(),
              });
            },
            child: const Text('حفظ الاتفاقية'),
          ),
        ],
      ),
    );
  }
}

class _RpDocumentReviewDialog extends StatefulWidget {
  const _RpDocumentReviewDialog();

  @override
  State<_RpDocumentReviewDialog> createState() =>
      _RpDocumentReviewDialogState();
}

class _RpDocumentReviewDialogState extends State<_RpDocumentReviewDialog> {
  final TextEditingController _noteCtrl = TextEditingController();
  String _status = 'approved';

  @override
  void dispose() {
    _noteCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: AlertDialog(
        title: const Text('مراجعة المستند'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            DropdownButtonFormField<String>(
              isExpanded: true,
              initialValue: _status,
              decoration: const InputDecoration(labelText: 'قرار المراجعة'),
              items: const [
                DropdownMenuItem(value: 'approved', child: Text('معتمد')),
                DropdownMenuItem(
                    value: 'needs_completion', child: Text('بحاجة لاستكمال')),
                DropdownMenuItem(value: 'rejected', child: Text('مرفوض')),
              ],
              onChanged: (v) {
                if (v != null) setState(() => _status = v);
              },
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _noteCtrl,
              maxLines: 2,
              decoration: const InputDecoration(
                labelText: 'ملاحظة المراجعة (مطلوبة للرفض أو الاستكمال)',
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('إلغاء')),
          ElevatedButton(
            onPressed: () => Navigator.pop<Map<String, String>>(context, {
              'status': _status,
              'reviewNote': _noteCtrl.text.trim(),
            }),
            child: const Text('حفظ القرار'),
          ),
        ],
      ),
    );
  }
}

class _RpComplaintResolveDialog extends StatefulWidget {
  const _RpComplaintResolveDialog();

  @override
  State<_RpComplaintResolveDialog> createState() =>
      _RpComplaintResolveDialogState();
}

class _RpComplaintResolveDialogState extends State<_RpComplaintResolveDialog> {
  final TextEditingController _resCtrl = TextEditingController();

  @override
  void dispose() {
    _resCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: AlertDialog(
        title: const Text('إغلاق ومعالجة الشكوى'),
        content: TextField(
          controller: _resCtrl,
          maxLines: 3,
          decoration: const InputDecoration(labelText: 'قرار الحل والملاحظات *'),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('إلغاء')),
          ElevatedButton(
            onPressed: () {
              if (_resCtrl.text.trim().isNotEmpty) {
                Navigator.pop<String>(context, _resCtrl.text.trim());
              }
            },
            child: const Text('إغلاق الشكوى'),
          ),
        ],
      ),
    );
  }
}
