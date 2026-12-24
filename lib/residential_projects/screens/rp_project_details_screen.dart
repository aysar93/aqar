import 'package:flutter/material.dart';
import '../models/rp_models.dart';
import '../services/rp_service.dart';
import 'rp_appointments_screens.dart';

class RpProjectDetailsScreen extends StatefulWidget {
  const RpProjectDetailsScreen({
    super.key,
    required this.project,
    this.service,
    this.initialUnits,
  });

  final RpProject project;
  final RpService? service;
  final List<RpUnit>? initialUnits;

  @override
  State<RpProjectDetailsScreen> createState() => _RpProjectDetailsScreenState();
}

class _RpProjectDetailsScreenState extends State<RpProjectDetailsScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabCtrl = TabController(length: 9, vsync: this);
  late final RpService _service = widget.service ?? RpService();

  List<RpUnit> _units = [];
  bool _loadingUnits = true;
  String? _selectedUnitId;
  String _requestType = 'buy';
  String _paymentMethod = 'cash';
  final _nameCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  final _budgetCtrl = TextEditingController();
  final _notesCtrl = TextEditingController();
  bool _submitting = false;
  String? _feedback;

  @override
  void initState() {
    super.initState();
    if (widget.initialUnits != null) {
      _units = widget.initialUnits!;
      _loadingUnits = false;
    } else {
      _loadUnits();
    }
  }

  Future<void> _loadUnits() async {
    try {
      final u = await _service.fetchProjectUnits(widget.project.projectId);
      if (mounted) {
        setState(() {
          _units = u;
          _loadingUnits = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _loadingUnits = false);
    }
  }

  Future<void> _submitRequest() async {
    if (_nameCtrl.text.trim().isEmpty || _phoneCtrl.text.trim().isEmpty) {
      setState(() => _feedback = 'يرجى إدخال الاسم ورقم الهاتف');
      return;
    }
    setState(() {
      _submitting = true;
      _feedback = null;
    });
    try {
      final res = await _service.submitMediationRequest({
        'projectId': widget.project.projectId,
        'unitId': _selectedUnitId,
        'requestType': _requestType,
        'customerName': _nameCtrl.text.trim(),
        'customerPhone': _phoneCtrl.text.trim(),
        'budget': double.tryParse(_budgetCtrl.text.trim()) ?? 0,
        'paymentMethod': _paymentMethod,
        'notes': _notesCtrl.text.trim(),
      });
      if (mounted) {
        setState(() {
          _submitting = false;
          _feedback =
              'تم استلام طلبك عبر وساطة عقارات الأنبار بنجاح (رقم الطلب: ${res['requestCode'] ?? ''})';
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _submitting = false;
          _feedback = 'تعذر إرسال الطلب: $e';
        });
      }
    }
  }

  @override
  void dispose() {
    _tabCtrl.dispose();
    _nameCtrl.dispose();
    _phoneCtrl.dispose();
    _budgetCtrl.dispose();
    _notesCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.project;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark ? RpPalette.navy : RpPalette.pearl;

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: bg,
        appBar: AppBar(
          backgroundColor: RpPalette.navy,
          foregroundColor: Colors.white,
          title: Text(p.name),
          bottom: TabBar(
            controller: _tabCtrl,
            isScrollable: true,
            indicatorColor: RpPalette.gold,
            labelColor: RpPalette.gold,
            unselectedLabelColor: Colors.white70,
            tabs: const [
              Tab(text: 'نظرة عامة'),
              Tab(text: 'الوحدات'),
              Tab(text: 'المخطط العام'),
              Tab(text: 'المرافق والخدمات'),
              Tab(text: 'الموقع'),
              Tab(text: 'المعرض'),
              Tab(text: 'مراحل الإنشاء'),
              Tab(text: 'الأسئلة الشائعة'),
              Tab(text: 'طلب شراء أو حجز'),
            ],
          ),
        ),
        body: TabBarView(
          controller: _tabCtrl,
          children: [
            // 1. Overview (NEVER shows direct owner contact info!)
            ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Text(p.description.isEmpty ? 'لا يوجد وصف مضاف بعد.' : p.description),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: RpPalette.gold,
                      foregroundColor: RpPalette.navy,
                      padding: const EdgeInsets.symmetric(vertical: 12),
                    ),
                    onPressed: () {
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => RpRequestAppointmentScreen(
                            project: p,
                            service: _service,
                          ),
                        ),
                      );
                    },
                    icon: const Icon(Icons.calendar_month_outlined,
                        size: RpPalette.iconSize, color: RpPalette.iconLight),
                    label: const Text('طلب موعد معاينة'),
                  ),
                ),
                const SizedBox(height: 12),
                ListTile(
                  leading: Icon(Icons.verified_user_outlined,
                      size: RpPalette.iconSize,
                      color: RpPalette.iconColor(context)),
                  title: const Text('الوساطة الرسمية عبر عقارات الأنبار'),
                  subtitle: const Text(
                    'جميع الاستفسارات والمواعيد والمفاوضات تتم حصراً عبر إدارة المنصة مجاناً دون أي عربون للمعاينة.',
                  ),
                ),
                if (p.legalDocsVerified)
                  ListTile(
                    leading: Icon(Icons.fact_check_outlined,
                        size: RpPalette.iconSize,
                        color: RpPalette.iconColor(context)),
                    title: const Text('تم التحقق من الوثائق القانونية للمشروع'),
                  ),
                if (p.deliveryDate.isNotEmpty)
                  ListTile(
                    leading: Icon(Icons.calendar_month_outlined,
                        size: RpPalette.iconSize,
                        color: RpPalette.iconColor(context)),
                    title: const Text('موعد التسليم المتوقع'),
                    subtitle: Text(p.deliveryDate),
                  ),
              ],
            ),
            // 2. Units
            _loadingUnits
                ? const Center(child: CircularProgressIndicator())
                : _units.isEmpty
                    ? const Center(child: Text('لا توجد وحدات مطروحة حالياً'))
                    : ListView.builder(
                        padding: const EdgeInsets.all(12),
                        itemCount: _units.length,
                        itemBuilder: (_, i) {
                          final u = _units[i];
                          return Card(
                            child: ListTile(
                              leading: Icon(Icons.apartment_outlined,
                                  size: RpPalette.iconSize,
                                  color: RpPalette.iconColor(context)),
                              title: Text(
                                  '${RpLabels.unitType(u.unitType)} رقم ${u.unitNumber}'),
                              subtitle: Text(
                                  'المساحة: ${u.grossArea} م² · الغرف: ${u.bedrooms} · الحالة: ${RpLabels.unitStatus(u.status)}'),
                              trailing: u.price > 0
                                  ? Text('${u.price.toStringAsFixed(0)} د.ع',
                                      style: const TextStyle(
                                          color: RpPalette.gold,
                                          fontWeight: FontWeight.bold))
                                  : null,
                              onTap: u.status == 'available'
                                  ? () {
                                      Navigator.push(
                                        context,
                                        MaterialPageRoute(
                                          builder: (_) =>
                                              RpRequestAppointmentScreen(
                                            project: p,
                                            unit: u,
                                            service: _service,
                                          ),
                                        ),
                                      );
                                    }
                                  : null,
                            ),
                          );
                        },
                      ),
            // 3. Master Plan
            ListView(
              padding: const EdgeInsets.all(16),
              children: p.masterPlanUrls.isEmpty
                  ? const [Text('سيتم إضافة المخطط العام قريباً')]
                  : p.masterPlanUrls
                      .map((u) => ListTile(
                            leading: Icon(Icons.map_outlined,
                                size: RpPalette.iconSize,
                                color: RpPalette.iconColor(context)),
                            title: Text(u),
                          ))
                      .toList(),
            ),
            // 4. Amenities (STRICTLY separates existing vs planned!)
            ListView(
              padding: const EdgeInsets.all(16),
              children: [
                const Text('المرافق المتوفرة فعلياً',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
                const SizedBox(height: 6),
                if (p.existingAmenities.isEmpty)
                  const Text('لم تُضف مرافق منفذة بعد')
                else
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: p.existingAmenities
                        .map((a) => Chip(
                              avatar: Icon(Icons.check_circle_outline,
                                  size: 16,
                                  color: RpPalette.iconColor(context)),
                              label: Text(a),
                            ))
                        .toList(),
                  ),
                const SizedBox(height: 16),
                const Text('المرافق المخطط لها مستقبلاً',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
                const SizedBox(height: 6),
                if (p.plannedAmenities.isEmpty)
                  const Text('لا توجد مرافق مخططة مضافة')
                else
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: p.plannedAmenities
                        .map((a) => Chip(
                              avatar: Icon(Icons.schedule_outlined,
                                  size: 16,
                                  color: RpPalette.iconColor(context)),
                              label: Text(a),
                            ))
                        .toList(),
                  ),
              ],
            ),
            // 5. Location
            Center(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.location_on_outlined,
                        size: 36, color: RpPalette.iconColor(context)),
                    const SizedBox(height: 8),
                    Text('${p.city} - ${p.area}'),
                    if (p.latitude != null && p.longitude != null)
                      Text('الإحداثيات: ${p.latitude}, ${p.longitude}'),
                  ],
                ),
              ),
            ),
            // 6. Gallery
            ListView(
              padding: const EdgeInsets.all(16),
              children: p.mediaUrls.isEmpty
                  ? const [Text('لا توجد صور أو فيديوهات مضافة حالياً')]
                  : p.mediaUrls
                      .map((m) => ListTile(
                            leading: Icon(Icons.photo_library_outlined,
                                size: RpPalette.iconSize,
                                color: RpPalette.iconColor(context)),
                            title: Text(m),
                          ))
                      .toList(),
            ),
            // 7. Construction Milestones
            ListView(
              padding: const EdgeInsets.all(16),
              children: p.milestones.isEmpty
                  ? const [Text('لم تُسجَّل مراحل إنشاء بعد')]
                  : p.milestones
                      .map((m) => ListTile(
                            leading: Icon(Icons.construction_outlined,
                                size: RpPalette.iconSize,
                                color: RpPalette.iconColor(context)),
                            title: Text((m['title'] ?? '').toString()),
                            subtitle: Text((m['percent'] ?? '').toString()),
                          ))
                      .toList(),
            ),
            // 8. FAQ
            ListView(
              padding: const EdgeInsets.all(16),
              children: p.faqs.isEmpty
                  ? const [Text('لا توجد أسئلة شائعة مضافة حالياً')]
                  : p.faqs
                      .map((f) => ExpansionTile(
                            title: Text((f['q'] ?? '').toString()),
                            children: [
                              Padding(
                                padding: const EdgeInsets.all(12),
                                child: Text((f['a'] ?? '').toString()),
                              )
                            ],
                          ))
                      .toList(),
            ),
            // 9. Mediation Request Form (Protected — PII goes only to rp_customers_private)
            ListView(
              padding: const EdgeInsets.all(16),
              children: [
                const Text(
                  'تقديم طلب عبر وساطة عقارات الأنبار',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  initialValue: _requestType,
                  decoration: const InputDecoration(labelText: 'نوع الطلب'),
                  items: const [
                    DropdownMenuItem(value: 'buy', child: Text('طلب شراء')),
                    DropdownMenuItem(value: 'reserve', child: Text('طلب موعد معاينة')),
                    DropdownMenuItem(value: 'viewing', child: Text('طلب معاينة')),
                    DropdownMenuItem(value: 'quote', child: Text('طلب عرض سعر')),
                    DropdownMenuItem(value: 'inquiry', child: Text('استفسار')),
                  ],
                  onChanged: (v) {
                    if (v != null) setState(() => _requestType = v);
                  },
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _nameCtrl,
                  decoration: const InputDecoration(labelText: 'الاسم الكامل'),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _phoneCtrl,
                  keyboardType: TextInputType.phone,
                  decoration: const InputDecoration(
                    labelText: 'رقم الهاتف (محمي للإدارة والمشرف فقط)',
                  ),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _budgetCtrl,
                  keyboardType: TextInputType.number,
                  decoration:
                      const InputDecoration(labelText: 'الميزانية التقديرية'),
                ),
                const SizedBox(height: 8),
                DropdownButtonFormField<String>(
                  initialValue: _paymentMethod,
                  decoration: const InputDecoration(labelText: 'طريقة الدفع'),
                  items: const [
                    DropdownMenuItem(value: 'cash', child: Text('نقداً')),
                    DropdownMenuItem(
                        value: 'installments', child: Text('أقساط')),
                    DropdownMenuItem(
                        value: 'mortgage', child: Text('تمويل عقاري')),
                  ],
                  onChanged: (v) {
                    if (v != null) setState(() => _paymentMethod = v);
                  },
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _notesCtrl,
                  maxLines: 3,
                  decoration: const InputDecoration(labelText: 'ملاحظات إضافية'),
                ),
                const SizedBox(height: 14),
                ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: RpPalette.gold,
                    foregroundColor: RpPalette.navy,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                  ),
                  onPressed: _submitting ? null : _submitRequest,
                  icon: const Icon(Icons.send_outlined,
                      size: RpPalette.iconSize, color: RpPalette.iconLight),
                  label: Text(_submitting ? 'جارٍ الإرسال...' : 'إرسال الطلب'),
                ),
                if (_feedback != null) ...[
                  const SizedBox(height: 10),
                  Text(_feedback!,
                      style: const TextStyle(fontWeight: FontWeight.w600)),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }
}
