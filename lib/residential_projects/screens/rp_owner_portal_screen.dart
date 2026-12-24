import 'package:flutter/material.dart';
import '../models/rp_models.dart';
import '../services/rp_service.dart';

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

  static const List<Map<String, dynamic>> _sections = [
    {'title': 'الرئيسية', 'icon': Icons.home_outlined},
    {'title': 'بيانات المشروع', 'icon': Icons.apartment_outlined},
    {'title': 'المباني والطوابق', 'icon': Icons.layers_outlined},
    {'title': 'الوحدات', 'icon': Icons.meeting_room_outlined},
    {'title': 'المخططات والأسعار', 'icon': Icons.price_change_outlined},
    {'title': 'طلبات المنصة', 'icon': Icons.inbox_outlined},
    {'title': 'الردود والعروض', 'icon': Icons.request_quote_outlined},
    {'title': 'المواعيد والمبيعات', 'icon': Icons.handshake_outlined},
    {'title': 'مراحل الإنشاء', 'icon': Icons.construction_outlined},
    {'title': 'المستندات', 'icon': Icons.folder_shared_outlined},
    {'title': 'التقارير', 'icon': Icons.bar_chart_outlined},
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

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: bg,
        appBar: AppBar(
          backgroundColor: RpPalette.navy,
          foregroundColor: Colors.white,
          iconTheme: const IconThemeData(color: RpPalette.iconOnDark),
          title: const Text('بوابة مالك المشروع السكني'),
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
    if (_selectedIdx == 0 || _selectedIdx == 5) {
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
              ),
            ),
        ],
      );
    }
    if (_selectedIdx == 1 || _selectedIdx == 2 || _selectedIdx == 3 || _selectedIdx == 4 || _selectedIdx == 8) {
      if (_projects.isEmpty) {
        return const Center(child: Text('لا توجد مشاريع مرتبطة بحسابك حالياً'));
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
              subtitle: Text(
                  '${p.city} · ${RpLabels.projectStatus(p.status)} · ${p.constructionStatus}'),
            ),
          );
        },
      );
    }
    final label = _sections[_selectedIdx]['title'] as String;
    final rows = _selectedIdx == 6
        ? _offers
        : _selectedIdx == 7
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
          ),
        );
      },
    );
  }
}
