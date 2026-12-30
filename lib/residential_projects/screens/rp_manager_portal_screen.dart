import 'package:flutter/material.dart';
import '../models/rp_models.dart';
import '../services/rp_service.dart';
import '../widgets/rp_design_system.dart';
import '../widgets/rp_notifications_center.dart';
import '../widgets/rp_mediation_dialogs.dart';
import '../widgets/rp_portal_drawer.dart';

class RpManagerPortalScreen extends StatefulWidget {
  const RpManagerPortalScreen({
    super.key,
    this.service,
    this.initialMetrics,
    this.initialProjects,
  });

  final RpService? service;
  final RpDashboardMetrics? initialMetrics;
  final List<RpProject>? initialProjects;

  @override
  State<RpManagerPortalScreen> createState() => _RpManagerPortalScreenState();
}

class _RpManagerPortalScreenState extends State<RpManagerPortalScreen> {
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();
  late final RpService _service = widget.service ?? RpService();
  RpDashboardMetrics _metrics = const RpDashboardMetrics();
  List<RpProject> _projects = [];
  List<Map<String, dynamic>> _requests = [];
  List<Map<String, dynamic>> _offers = [];
  List<Map<String, dynamic>> _sales = [];
  List<Map<String, dynamic>> _complaints = [];
  List<Map<String, dynamic>> _appointments = [];
  bool _loading = true;
  bool _saving = false;
  String? _error;
  int _selectedIdx = 0;

  static const List<RpPortalSection> _sections = [
    RpPortalSection(group: 'نظرة عامة', title: 'الرئيسية', icon: Icons.home_work_outlined),
    RpPortalSection(group: 'المشاريع والوحدات', title: 'مشاريعي', icon: Icons.apartment_outlined),
    RpPortalSection(group: 'المشاريع والوحدات', title: 'الوحدات والتوفر', icon: Icons.meeting_room_outlined),
    RpPortalSection(group: 'المعاينات والعملاء', title: 'مواعيدي ومعايناتي', icon: Icons.calendar_month_outlined),
    RpPortalSection(group: 'المعاينات والعملاء', title: 'المواعيد واللقاءات', icon: Icons.event_available_outlined),
    RpPortalSection(group: 'المعاينات والعملاء', title: 'طلبات العملاء', icon: Icons.inbox_outlined),
    RpPortalSection(group: 'المعاينات والعملاء', title: 'الطلبات الجديدة', icon: Icons.fiber_new_outlined),
    RpPortalSection(group: 'الوساطة والتفاوض', title: 'مركز الوساطة', icon: Icons.hub_outlined),
    RpPortalSection(group: 'الوساطة والتفاوض', title: 'التواصل مع العملاء', icon: Icons.support_agent_outlined),
    RpPortalSection(group: 'الوساطة والتفاوض', title: 'التواصل مع الملاك', icon: Icons.business_outlined),
    RpPortalSection(group: 'الوساطة والتفاوض', title: 'المفاوضات', icon: Icons.swap_horiz_outlined),
    RpPortalSection(group: 'الوساطة والتفاوض', title: 'عروض الأسعار', icon: Icons.request_quote_outlined),
    RpPortalSection(group: 'المتابعة والتقارير', title: 'تجهيز المبيعات', icon: Icons.handshake_outlined),
    RpPortalSection(group: 'المتابعة والتقارير', title: 'الشكاوى', icon: Icons.report_problem_outlined),
    RpPortalSection(group: 'المتابعة والتقارير', title: 'التقارير', icon: Icons.assessment_outlined),
    RpPortalSection(group: 'المتابعة والتقارير', title: 'سجل الإجراءات', icon: Icons.history_outlined),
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
          _sales = listOf('sales');
          _complaints = listOf('complaints');
          _appointments = listOf('appointments');
          _loading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = 'تعذر تحميل بيانات بوابة المشرف: $e';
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
          headerTitle: 'أقسام المشرف',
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
            'بوابة مشرف المشاريع السكنية',
            style: TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.bold,
              color: Colors.white,
            ),
          ),
          actions: [
            const RpNotificationBellButton(roleFilter: 'manager'),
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
                menuTooltip: 'قائمة أقسام المشرف',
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
    if (_selectedIdx == 0) {
      return ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            child: ListTile(
              leading: Icon(Icons.verified_user_outlined,
                  size: RpPalette.iconSize, color: iconColor),
              title: Text(
                  'نطاق المشرف: ${_projects.length} مشاريع مسندة · ${_appointments.length} مواعيد · ${_metrics.newRequests} طلبات جديدة'),
              subtitle: const Text(
                'المشرف يدير المعاينات المسندة إليه وقنوات التفاوض المعزولة، دون صلاحية اعتماد البيع النهائي أو تعديل العمولات.',
              ),
            ),
          ),
        ],
      );
    }
    if (_selectedIdx == 3 || _selectedIdx == 4) {
      if (_appointments.isEmpty) {
        return const Center(child: Text('لا توجد مواعيد معاينة مسندة حالياً'));
      }
      return ListView.builder(
        padding: const EdgeInsets.all(12),
        itemCount: _appointments.length,
        itemBuilder: (_, i) {
          final a = _appointments[i];
          final id = (a['appointmentId'] ?? '').toString();
          final status = (a['status'] ?? '').toString();
          return Card(
            child: ListTile(
              leading: Icon(Icons.calendar_today_outlined,
                  size: RpPalette.iconSize, color: iconColor),
              title: Text(
                  '${a['projectName'] ?? ''} · ${a['referenceCode'] ?? id}'),
              subtitle: Text(
                  '${a['confirmedDate'] ?? a['requestedDate'] ?? ''} · ${a['confirmedTime'] ?? a['requestedTime'] ?? ''} · ${RpLabels.appointmentStatus(status)}'),
              trailing: (status == 'confirmed' || status == 'rescheduled')
                  ? TextButton(
                      onPressed: _saving
                          ? null
                          : () async {
                              setState(() => _saving = true);
                              try {
                                await _service.manageAppointment({
                                  'action': 'complete',
                                  'appointmentId': id,
                                  'meetingOutcome': 'تمت المعاينة بنجاح',
                                });
                                if (mounted) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    const SnackBar(
                                        content:
                                            Text('تم تسجيل إتمام اللقاء بنجاح')),
                                  );
                                }
                                await _load();
                              } catch (_) {
                                if (mounted) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    const SnackBar(
                                        content: Text(
                                            'تعذر تسجيل اللقاء حالياً، حاول مجدداً.')),
                                  );
                                }
                              } finally {
                                if (mounted) setState(() => _saving = false);
                              }
                            },
                      child: const Text('تسجيل اللقاء'),
                    )
                  : null,
            ),
          );
        },
      );
    }
    if (_selectedIdx == 1 || _selectedIdx == 2) {
      if (_projects.isEmpty) {
        return const Center(child: Text('لا توجد مشاريع مسندة حالياً'));
      }
      return ListView.builder(
        padding: const EdgeInsets.all(12),
        itemCount: _projects.length,
        itemBuilder: (_, i) {
          final p = _projects[i];
          return Card(
            child: ListTile(
              leading: Icon(Icons.apartment_outlined,
                  size: RpPalette.iconSize, color: iconColor),
              title: Text(p.name),
              subtitle: Text('${p.city} · ${RpLabels.projectStatus(p.status)}'),
            ),
          );
        },
      );
    }
    if (_selectedIdx == 7) {
      final isDark = Theme.of(context).brightness == Brightness.dark;
      final cardBg = isDark ? const Color(0xFF1E293B) : Colors.white;
      return RpMediationLogView(
        projects: _projects,
        requests: _requests,
        service: _service,
        cardBg: cardBg,
        initialProjectId:
            _projects.isNotEmpty ? _projects.first.projectId : null,
      );
    }
    List<Map<String, dynamic>> rows;
    final label = _sections[_selectedIdx].title;
    if (_selectedIdx == 11) {
      rows = _offers;
    } else if (_selectedIdx == 12) {
      rows = _sales;
    } else if (_selectedIdx == 13) {
      rows = _complaints;
    } else {
      rows = _selectedIdx == 6
          ? _requests.where((r) => r['status'] == 'new').toList()
          : _requests;
    }
    if (rows.isEmpty) {
      return Center(child: Text('لا توجد سجلات في قسم $label حالياً'));
    }
    return ListView.builder(
      padding: const EdgeInsets.all(12),
      itemCount: rows.length,
      itemBuilder: (_, i) {
        final r = rows[i];
        final code = (r['requestCode'] ??
                r['offerId'] ??
                r['reservationId'] ??
                r['saleId'] ??
                r['complaintId'] ??
                '')
            .toString();
        return Card(
          child: ListTile(
            leading: Icon(Icons.assignment_ind_outlined,
                size: RpPalette.iconSize, color: iconColor),
            title: Text('$label · $code'),
            subtitle: Text('الحالة: ${r['status'] ?? ''}'),
            trailing: (_selectedIdx == 11 && r['offerId'] != null)
                ? TextButton(
                    onPressed: () async {
                      final reqId = (r['requestId'] ?? '').toString();
                      final offId = (r['offerId'] ?? '').toString();
                      if (reqId.isEmpty || offId.isEmpty) return;
                      try {
                        await _service.manageOffer({
                          'action': 'forward',
                          'requestId': reqId,
                          'offerId': offId,
                        });
                        if (mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(content: Text('تم إرسال العرض للعميل')),
                          );
                        }
                        await _load();
                      } catch (_) {
                        if (mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(content: Text('تعذر إرسال العرض حالياً.')),
                          );
                        }
                      }
                    },
                    child: const Text('إرسال'),
                  )
                : (r['requestId'] != null &&
                        (_selectedIdx == 5 ||
                            _selectedIdx == 6 ||
                            _selectedIdx == 7 ||
                            _selectedIdx == 8 ||
                            _selectedIdx == 9 ||
                            _selectedIdx == 10))
                    ? Wrap(
                        spacing: 4,
                        children: [
                          IconButton(
                            tooltip: 'إرسال رسالة',
                            icon: Icon(Icons.chat_bubble_outline,
                                size: RpPalette.iconSize, color: iconColor),
                            onPressed: () async {
                              final reqId = (r['requestId'] ?? '').toString();
                              final msg = await showDialog<Map<String, dynamic>>(
                                context: context,
                                builder: (_) => RpMediationMessageDialog(
                                  requestId: reqId,
                                  defaultChannel:
                                      _selectedIdx == 9 ? 'owner' : 'customer',
                                  allowChannelSwitch: true,
                                  allowInternalNote: true,
                                  service: _service,
                                ),
                              );
                              if (msg != null) {
                                try {
                                  await _service.sendMediationMessage(
                                    requestId: msg['requestId'] as String,
                                    channel: msg['channel'] as String,
                                    text: msg['text'] as String,
                                    isInternalNote:
                                        msg['isInternalNote'] as bool,
                                  );
                                  if (mounted) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      const SnackBar(
                                          content: Text('تم إرسال الرسالة بنجاح')),
                                    );
                                  }
                                } catch (_) {
                                  if (mounted) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      const SnackBar(
                                          content: Text('تعذر إرسال الرسالة.')),
                                    );
                                  }
                                }
                              }
                            },
                          ),
                          IconButton(
                            tooltip: 'إنشاء عرض',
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
                                          content: Text('تم إنشاء العرض بنجاح')),
                                    );
                                  }
                                  await _load();
                                } catch (_) {
                                  if (mounted) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      const SnackBar(
                                          content: Text('تعذر إنشاء العرض.')),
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
        );
      },
    );
  }
}
