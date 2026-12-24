import 'package:flutter/material.dart';
import '../models/rp_models.dart';
import '../services/rp_service.dart';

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
  late final RpService _service = widget.service ?? RpService();
  RpDashboardMetrics _metrics = const RpDashboardMetrics();
  List<RpProject> _projects = [];
  List<Map<String, dynamic>> _requests = [];
  List<Map<String, dynamic>> _offers = [];
  List<Map<String, dynamic>> _sales = [];
  List<Map<String, dynamic>> _complaints = [];
  List<Map<String, dynamic>> _appointments = [];
  bool _loading = true;
  String? _error;
  int _selectedIdx = 0;

  static const List<Map<String, dynamic>> _sections = [
    {'title': 'الرئيسية', 'icon': Icons.home_work_outlined},
    {'title': 'مشاريعي', 'icon': Icons.apartment_outlined},
    {'title': 'مواعيدي ومعايناتي', 'icon': Icons.calendar_month_outlined},
    {'title': 'طلبات العملاء', 'icon': Icons.inbox_outlined},
    {'title': 'الطلبات الجديدة', 'icon': Icons.fiber_new_outlined},
    {'title': 'مركز الوساطة', 'icon': Icons.hub_outlined},
    {'title': 'التواصل مع العملاء', 'icon': Icons.support_agent_outlined},
    {'title': 'التواصل مع الملاك', 'icon': Icons.business_outlined},
    {'title': 'المفاوضات', 'icon': Icons.swap_horiz_outlined},
    {'title': 'عروض الأسعار', 'icon': Icons.request_quote_outlined},
    {'title': 'المواعيد واللقاءات', 'icon': Icons.event_available_outlined},
    {'title': 'تجهيز المبيعات', 'icon': Icons.handshake_outlined},
    {'title': 'الوحدات والتوفر', 'icon': Icons.meeting_room_outlined},
    {'title': 'الشكاوى', 'icon': Icons.report_problem_outlined},
    {'title': 'التقارير', 'icon': Icons.assessment_outlined},
    {'title': 'سجل الإجراءات', 'icon': Icons.history_outlined},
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

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: bg,
        appBar: AppBar(
          backgroundColor: RpPalette.navy,
          foregroundColor: Colors.white,
          iconTheme: const IconThemeData(color: RpPalette.iconOnDark),
          title: const Text('بوابة مشرف المشاريع السكنية'),
          actions: [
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
            SizedBox(
              height: 50,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                itemCount: _sections.length,
                separatorBuilder: (_, __) => const SizedBox(width: 6),
                itemBuilder: (_, i) => ChoiceChip(
                  avatar: Icon(_sections[i]['icon'] as IconData,
                      size: 16,
                      color: RpPalette.iconColor(context)),
                  label: Text(_sections[i]['title'] as String),
                  selected: _selectedIdx == i,
                  selectedColor: RpPalette.gold,
                  onSelected: (_) => setState(() => _selectedIdx = i),
                ),
              ),
            ),
            Expanded(
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : _buildSectionBody(),
            ),
          ],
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
    if (_selectedIdx == 2 || _selectedIdx == 10) {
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
                      onPressed: () async {
                        await _service.manageAppointment({
                          'action': 'complete',
                          'appointmentId': id,
                          'meetingOutcome': 'تمت المعاينة بنجاح',
                        });
                        await _load();
                      },
                      child: const Text('تسجيل اللقاء'),
                    )
                  : null,
            ),
          );
        },
      );
    }
    if (_selectedIdx == 1 || _selectedIdx == 12) {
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
    List<Map<String, dynamic>> rows;
    final label = _sections[_selectedIdx]['title'] as String;
    if (_selectedIdx == 9) {
      rows = _offers;
    } else if (_selectedIdx == 11) {
      rows = _sales;
    } else if (_selectedIdx == 13) {
      rows = _complaints;
    } else {
      rows = _selectedIdx == 4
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
          ),
        );
      },
    );
  }
}
