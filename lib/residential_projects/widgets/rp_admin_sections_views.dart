import 'package:flutter/material.dart';
import '../models/rp_models.dart';
import 'rp_crystal_theme.dart';

/// Rich Admin Requests & Mediation View (Sections 4 & 6).
class RpAdminRequestsView extends StatefulWidget {
  const RpAdminRequestsView({
    super.key,
    required this.requests,
    required this.projects,
    required this.cardBg,
    required this.onSendMessage,
    required this.onCreateOffer,
    required this.onCreateSale,
  });

  final List<Map<String, dynamic>> requests;
  final List<RpProject> projects;
  final Color cardBg;
  final ValueChanged<Map<String, dynamic>> onSendMessage;
  final ValueChanged<Map<String, dynamic>> onCreateOffer;
  final ValueChanged<Map<String, dynamic>> onCreateSale;

  @override
  State<RpAdminRequestsView> createState() => _RpAdminRequestsViewState();
}

class _RpAdminRequestsViewState extends State<RpAdminRequestsView> {
  String _search = '';
  String _statusFilter = 'all';

  String _projectName(String projectId) {
    for (final p in widget.projects) {
      if (p.projectId == projectId) return p.name;
    }
    return projectId.isEmpty ? 'مجمع غير محدد' : projectId;
  }

  void _openDetails(Map<String, dynamic> item) {
    final code = (item['requestCode'] ?? item['requestId'] ?? '').toString();
    final pName = _projectName((item['projectId'] ?? '').toString());
    final status = (item['status'] ?? 'new').toString();
    final reqType = (item['requestType'] ?? '').toString();
    final customerName = (item['customerName'] ?? '').toString();
    final customerPhone = (item['customerPhone'] ?? '').toString();
    final payMethod = (item['paymentMethod'] ?? '').toString();
    final notes = (item['notes'] ?? '').toString();

    showDialog<void>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: Text('تفاصيل الطلب $code'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _DetailRow('المجمع', pName),
                _DetailRow('الحالة', status),
                if (reqType.isNotEmpty) _DetailRow('نوع الطلب', reqType),
                if (customerName.isNotEmpty) _DetailRow('اسم العميل', customerName),
                if (customerPhone.isNotEmpty) _DetailRow('هاتف العميل', customerPhone),
                if (payMethod.isNotEmpty) _DetailRow('طريقة الدفع', payMethod),
                if (notes.isNotEmpty) _DetailRow('الملاحظات', notes),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () {
                Navigator.pop(ctx);
                widget.onSendMessage(item);
              },
              child: const Text('إرسال رسالة'),
            ),
            TextButton(
              onPressed: () {
                Navigator.pop(ctx);
                widget.onCreateOffer(item);
              },
              child: const Text('عرض وساطة'),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: RpPalette.gold,
                foregroundColor: RpPalette.navy,
              ),
              onPressed: () {
                Navigator.pop(ctx);
                widget.onCreateSale(item);
              },
              child: const Text('تسجيل بيع'),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final iconColor = RpPalette.iconColor(context);
    final filtered = widget.requests.where((r) {
      final status = (r['status'] ?? '').toString();
      if (_statusFilter != 'all' && status != _statusFilter) return false;
      final q = _search.trim().toLowerCase();
      if (q.isNotEmpty) {
        final hay = [
          r['requestCode'],
          r['customerName'],
          r['notes'],
          _projectName((r['projectId'] ?? '').toString()),
        ].join(' ').toLowerCase();
        if (!hay.contains(q)) return false;
      }
      return true;
    }).toList();

    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        TextField(
          decoration: const InputDecoration(
            hintText: 'ابحث برقم الطلب أو اسم العميل أو المجمع...',
            prefixIcon: Icon(Icons.search_outlined),
            border: OutlineInputBorder(),
            isDense: true,
          ),
          onChanged: (v) => setState(() => _search = v),
        ),
        const SizedBox(height: 8),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (final st in const [
                ('all', 'الكل'),
                ('new', 'جديد'),
                ('in_progress', 'قيد المتابعة'),
                ('closed', 'مغلق'),
              ])
                Padding(
                  padding: const EdgeInsetsDirectional.only(end: 6),
                  child: ChoiceChip(
                    label: Text(st.$2),
                    selected: _statusFilter == st.$1,
                    onSelected: (_) => setState(() => _statusFilter = st.$1),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        if (filtered.isEmpty)
          const Card(
            child: Padding(
              padding: EdgeInsets.all(20),
              child: Center(child: Text('لا توجد طلبات مطابقة حالياً')),
            ),
          )
        else
          for (final item in filtered)
            Card(
              color: widget.cardBg,
              margin: const EdgeInsets.only(bottom: 8),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const RpCrystalIcon(icon: Icons.inbox_outlined, boxSize: 34),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '${item['requestCode'] ?? item['requestId'] ?? 'طلب'} · ${_projectName((item['projectId'] ?? '').toString())}',
                                style: const TextStyle(fontWeight: FontWeight.bold),
                              ),
                              Text(
                                'العميل: ${item['customerName'] ?? '—'} · الحالة: ${item['status'] ?? 'new'}',
                                style: TextStyle(fontSize: 12, color: iconColor),
                              ),
                            ],
                          ),
                        ),
                        TextButton(
                          onPressed: () => _openDetails(item),
                          child: const Text('التفاصيل'),
                        ),
                      ],
                    ),
                    if ((item['notes'] ?? '').toString().trim().isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Text(
                        item['notes'].toString(),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 12),
                      ),
                    ],
                  ],
                ),
              ),
            ),
      ],
    );
  }
}

/// Rich Media & Content Management View (Section 14).
class RpAdminMediaOverviewView extends StatelessWidget {
  const RpAdminMediaOverviewView({
    super.key,
    required this.projects,
    required this.cardBg,
    required this.onEditProject,
  });

  final List<RpProject> projects;
  final Color cardBg;
  final ValueChanged<RpProject> onEditProject;

  @override
  Widget build(BuildContext context) {
    final iconColor = RpPalette.iconColor(context);
    if (projects.isEmpty) {
      return const Center(child: Text('لا توجد مشاريع لإدارة وسائطها حالياً'));
    }
    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        for (final p in projects)
          Card(
            color: cardBg,
            margin: const EdgeInsets.only(bottom: 10),
            child: ListTile(
              leading: const RpCrystalIcon(icon: Icons.perm_media_outlined, boxSize: 40),
              title: Text(p.name, style: const TextStyle(fontWeight: FontWeight.bold)),
              subtitle: Text(
                'الصور: ${p.mediaUrls.length} · الفيديوهات: ${p.videos.length} · المخططات: ${p.masterPlanUrls.length}',
                style: TextStyle(fontSize: 12, color: iconColor),
              ),
              trailing: ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: RpPalette.gold,
                  foregroundColor: RpPalette.navy,
                ),
                onPressed: () => onEditProject(p),
                child: const Text('إدارة الوسائط'),
              ),
            ),
          ),
      ],
    );
  }
}

/// Rich Reports & Audit View (Sections 10 & 17).
class RpAdminReportsAndAuditView extends StatelessWidget {
  const RpAdminReportsAndAuditView({
    super.key,
    required this.title,
    required this.metrics,
    required this.projects,
    required this.requests,
    required this.appointments,
    required this.sales,
    required this.commissions,
    required this.complaints,
    this.offersCount = 0,
    this.reservationsCount = 0,
    required this.cardBg,
  });

  final String title;
  final RpDashboardMetrics metrics;
  final List<RpProject> projects;
  final List<Map<String, dynamic>> requests;
  final List<Map<String, dynamic>> appointments;
  final List<Map<String, dynamic>> sales;
  final List<Map<String, dynamic>> commissions;
  final List<Map<String, dynamic>> complaints;
  final int offersCount;
  final int reservationsCount;
  final Color cardBg;

  @override
  Widget build(BuildContext context) {
    final iconColor = RpPalette.iconColor(context);
    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        Card(
          color: cardBg,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 10,
                  runSpacing: 8,
                  children: [
                    RpCrystalBadge(label: 'المشاريع: ${metrics.totalProjects}', isHighlighted: true),
                    RpCrystalBadge(label: 'المنشورة: ${metrics.publishedProjects}'),
                    RpCrystalBadge(label: 'الوحدات المتاحة: ${metrics.availableUnits}'),
                    RpCrystalBadge(label: 'الطلبات: ${requests.length}'),
                    RpCrystalBadge(label: 'المواعيد: ${appointments.length}'),
                    RpCrystalBadge(label: 'العروض: $offersCount'),
                    RpCrystalBadge(label: 'الحجوزات: $reservationsCount'),
                    RpCrystalBadge(label: 'المبيعات: ${sales.length}'),
                    RpCrystalBadge(label: 'العمولات: ${commissions.length}'),
                    RpCrystalBadge(label: 'الشكاوى: ${complaints.length}'),
                  ],
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 10),
        const Text('حالة المشاريع والمخزون', style: TextStyle(fontWeight: FontWeight.bold)),
        const SizedBox(height: 6),
        if (projects.isEmpty)
          const Card(
            child: Padding(
              padding: EdgeInsets.all(16),
              child: Text('لا توجد مشاريع لعرض تقاريرها حالياً.'),
            ),
          )
        else
          for (final p in projects)
            Card(
              color: cardBg,
              child: ListTile(
                leading: const RpCrystalIcon(icon: Icons.bar_chart_outlined, boxSize: 36),
                title: Text(p.name),
                subtitle: Text(
                  '${p.city} · ${RpLabels.projectStatus(p.status)} · وحدات متاحة: ${p.availableUnitsCount}',
                  style: TextStyle(fontSize: 12, color: iconColor),
                ),
              ),
            ),
      ],
    );
  }
}

class _DetailRow extends StatelessWidget {
  const _DetailRow(this.label, this.value);
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: RichText(
        text: TextSpan(
          style: DefaultTextStyle.of(context).style.copyWith(fontSize: 13),
          children: [
            TextSpan(text: '$label: ', style: const TextStyle(fontWeight: FontWeight.bold)),
            TextSpan(text: value),
          ],
        ),
      ),
    );
  }
}
