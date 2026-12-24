import 'package:flutter/material.dart';
import '../models/rp_models.dart';
import '../services/rp_service.dart';
import 'rp_appointments_screens.dart';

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
  String? _error;
  int _selectedSection = 0;

  static const List<Map<String, dynamic>> _sections = [
    {'title': 'لوحة المؤشرات', 'icon': Icons.dashboard_outlined},
    {'title': 'إدارة المشاريع', 'icon': Icons.apartment_outlined},
    {'title': 'إدارة مواعيد المشاريع السكنية', 'icon': Icons.calendar_month_outlined},
    {'title': 'الملاك والمطورون', 'icon': Icons.business_center_outlined},
    {'title': 'المشرفون', 'icon': Icons.supervisor_account_outlined},
    {'title': 'المباني والطوابق', 'icon': Icons.layers_outlined},
    {'title': 'الوحدات', 'icon': Icons.meeting_room_outlined},
    {'title': 'الطلبات', 'icon': Icons.inbox_outlined},
    {'title': 'مركز الوساطة والتفاوض', 'icon': Icons.forum_outlined},
    {'title': 'المواعيد واللقاءات', 'icon': Icons.event_available_outlined},
    {'title': 'المبيعات', 'icon': Icons.handshake_outlined},
    {'title': 'العمولات', 'icon': Icons.payments_outlined},
    {'title': 'الوثائق والعقود', 'icon': Icons.description_outlined},
    {'title': 'المحتوى والوسائط', 'icon': Icons.perm_media_outlined},
    {'title': 'الشكاوى والنزاعات', 'icon': Icons.gavel_outlined},
    {'title': 'التقارير', 'icon': Icons.bar_chart_outlined},
    {'title': 'سجل التدقيق', 'icon': Icons.history_outlined},
    {'title': 'الإعدادات', 'icon': Icons.settings_outlined},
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

  Future<void> _openCreateProjectDialog() async {
    final nameCtrl = TextEditingController();
    final areaCtrl = TextEditingController();
    final ownerCtrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: const Text('إنشاء مشروع سكني جديد'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                    controller: nameCtrl,
                    decoration: const InputDecoration(labelText: 'اسم المشروع')),
                TextField(
                    controller: areaCtrl,
                    decoration: const InputDecoration(labelText: 'المنطقة')),
                TextField(
                    controller: ownerCtrl,
                    decoration: const InputDecoration(
                        labelText: 'معرف المالك UID (اختياري — يمكن الربط لاحقاً)')),
              ],
            ),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('إلغاء')),
            ElevatedButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('حفظ المشروع'),
            ),
          ],
        ),
      ),
    );
    if (ok == true && nameCtrl.text.trim().isNotEmpty) {
      await _service.saveProject({
        'name': nameCtrl.text.trim(),
        'area': areaCtrl.text.trim(),
        'ownerUid': ownerCtrl.text.trim(),
        'status': 'draft',
      });
      await _load();
    }
    nameCtrl.dispose();
    areaCtrl.dispose();
    ownerCtrl.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark ? RpPalette.navy : RpPalette.pearl;
    final cardBg = isDark ? const Color(0xFF1E293B) : Colors.white;

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: bg,
        appBar: AppBar(
          backgroundColor: RpPalette.navy,
          foregroundColor: Colors.white,
          iconTheme: const IconThemeData(color: RpPalette.iconOnDark),
          title: const Text('إدارة المشاريع السكنية'),
          actions: [
            IconButton(
              tooltip: 'إنشاء مشروع',
              icon: const Icon(Icons.add_business_outlined,
                  size: RpPalette.iconSize, color: RpPalette.iconOnDark),
              onPressed: _openCreateProjectDialog,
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
            SizedBox(
              height: 52,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                itemCount: _sections.length,
                separatorBuilder: (_, __) => const SizedBox(width: 6),
                itemBuilder: (_, idx) {
                  final s = _sections[idx];
                  final selected = _selectedSection == idx;
                  return ChoiceChip(
                    avatar: Icon(s['icon'] as IconData,
                        size: 16,
                        color: RpPalette.iconColor(context)),
                    label: Text(s['title'] as String),
                    selected: selected,
                    selectedColor: RpPalette.gold,
                    onSelected: (_) => setState(() => _selectedSection = idx),
                  );
                },
              ),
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
    final title = _sections[_selectedSection]['title'] as String;
    final iconColor = RpPalette.iconColor(context);
    if (_selectedSection == 2 || _selectedSection == 9) {
      return RpAdminAppointmentsCalendarView(
        appointments: _appointments,
        service: _service,
        onRefresh: _load,
      );
    }
    if (_selectedSection == 1) {
      if (_projects.isEmpty) {
        return const Center(child: Text('لا توجد مشاريع مسجلة بعد'));
      }
      return ListView.builder(
        padding: const EdgeInsets.all(12),
        itemCount: _projects.length,
        itemBuilder: (_, i) {
          final p = _projects[i];
          return Card(
            color: cardBg,
            child: ListTile(
              leading: Icon(Icons.apartment_outlined,
                  size: RpPalette.iconSize, color: iconColor),
              title: Text(p.name),
              subtitle: Text(
                  '${p.city} · ${RpLabels.projectStatus(p.status)} · ${p.managedByPlatformOnly ? 'إدارة المنصة بالكامل' : 'مرتبط بمالك'}'),
            ),
          );
        },
      );
    }

    List<Map<String, dynamic>> rows;
    String emptyMsg;
    if (_selectedSection == 7 || _selectedSection == 8) {
      rows = _requests;
      emptyMsg = 'لا توجد طلبات وساطة حالياً';
    } else if (_selectedSection == 10) {
      rows = _sales;
      emptyMsg = 'لا توجد مبيعات مسجلة حالياً';
    } else if (_selectedSection == 11) {
      rows = _commissions;
      emptyMsg = 'لا توجد عمولات مسجلة حالياً';
    } else if (_selectedSection == 12) {
      rows = _documents;
      emptyMsg = 'لا توجد مستندات للمراجعة حالياً';
    } else if (_selectedSection == 14) {
      rows = _complaints;
      emptyMsg = 'لا توجد شكاوى مفتوحة حالياً';
    } else {
      return ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            color: cardBg,
            child: ListTile(
              leading: Icon(Icons.admin_panel_settings_outlined,
                  size: RpPalette.iconSize, color: iconColor),
              title: Text('$title — ملخص حي'),
              subtitle: Text(
                  'المشاريع: ${_metrics.totalProjects} · المباني: ${_metrics.buildings} · الوحدات: ${_metrics.units} · المواعيد: ${_appointments.length} · العروض: ${_offers.length} · الحجوزات: ${_reservations.length}'),
            ),
          ),
        ],
      );
    }

    if (rows.isEmpty) {
      return Center(child: Text(emptyMsg));
    }
    return ListView.builder(
      padding: const EdgeInsets.all(12),
      itemCount: rows.length,
      itemBuilder: (_, i) {
        final item = rows[i];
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
        return Card(
          color: cardBg,
          child: ListTile(
            leading: Icon(Icons.fact_check_outlined,
                size: RpPalette.iconSize, color: iconColor),
            title: Text('$title · $id'),
            subtitle: Text('الحالة: $status'),
          ),
        );
      },
    );
  }
}
