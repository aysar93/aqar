import 'package:flutter/material.dart';
import '../models/rp_models.dart';
import '../services/rp_service.dart';
import '../widgets/rp_design_system.dart';

/// G61 Customer Calendar Appointment Booking Screen (100% Free, Zero Deposit).
class RpRequestAppointmentScreen extends StatefulWidget {
  const RpRequestAppointmentScreen({
    super.key,
    required this.project,
    this.unit,
    this.service,
  });

  final RpProject project;
  final RpUnit? unit;
  final RpService? service;

  @override
  State<RpRequestAppointmentScreen> createState() =>
      _RpRequestAppointmentScreenState();
}

class _RpRequestAppointmentScreenState
    extends State<RpRequestAppointmentScreen> {
  late final RpService _service = widget.service ?? RpService();
  final TextEditingController _notesCtrl = TextEditingController();

  DateTime _selectedDate = DateTime.now().add(const Duration(days: 1));
  String _selectedTime = '10:00';
  late String _appointmentType =
      widget.unit != null ? 'unit_viewing' : 'project_viewing';
  bool _submitting = false;
  String? _statusMessage;
  bool _submitted = false;

  static const List<String> _suggestedTimes = [
    '09:30',
    '10:00',
    '11:30',
    '13:00',
    '15:00',
    '16:30',
    '18:00',
  ];

  String _formatDate(DateTime dt) {
    final y = dt.year.toString().padLeft(4, '0');
    final m = dt.month.toString().padLeft(2, '0');
    final d = dt.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  Future<void> _submit() async {
    final notes = _notesCtrl.text.trim();
    if (RpContactGuard.containsContactLeakage(notes)) {
      setState(() {
        _statusMessage =
            'يُمنع تضمين أرقام الهواتف أو روابط التواصل المباشر؛ تتم جميع الترتيبات عبر إدارة عقارات الأنبار.';
      });
      return;
    }
    setState(() {
      _submitting = true;
      _statusMessage = null;
    });
    try {
      final dateStr = _formatDate(_selectedDate);
      await _service.manageAppointment({
        'action': 'request',
        'projectId': widget.project.projectId,
        if (widget.unit != null) 'unitId': widget.unit!.unitId,
        'requestedDate': dateStr,
        'requestedTime': _selectedTime,
        'appointmentType': _appointmentType,
        'customerNotes': notes,
      });
      if (mounted) {
        setState(() {
          _submitted = true;
          _submitting = false;
          _statusMessage =
              'تم إرسال طلب موعدك إلى الإدارة، وسيتم إشعارك بعد مراجعة الموعد وتأكيده.';
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _submitting = false;
          _statusMessage = 'تعذر إرسال طلب الموعد: $e';
        });
      }
    }
  }

  @override
  void dispose() {
    _notesCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark ? RpPalette.navy : RpPalette.pearl;
    final cardBg = isDark ? const Color(0xFF1E293B) : Colors.white;
    final iconColor = RpPalette.iconColor(context);
    final now = DateTime.now();

    return Theme(
      data: RpDesignSystem.theme(context),
      child: Directionality(
        textDirection: TextDirection.rtl,
        child: Scaffold(
          backgroundColor: bg,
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
            title: const Text('طلب موعد معاينة'),
          ),
        body: RpSafeBody(
          child: ListView(
          padding: rpSafeScrollPadding(context, horizontal: 16, top: 16, bottom: 32),
          children: [
            Card(
              color: cardBg,
              child: ListTile(
                leading: Icon(Icons.apartment_outlined,
                    size: RpPalette.iconSize, color: iconColor),
                title: Text(widget.project.name),
                subtitle: Text(
                  widget.unit != null
                      ? 'الوحدة: ${widget.unit!.unitNumber} · مجاني بالكامل بدون عربون أو دفع مالي'
                      : '${widget.project.city} · مجاني بالكامل بدون عربون أو دفع مالي',
                ),
              ),
            ),
            const SizedBox(height: 12),
            Card(
              color: cardBg,
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(Icons.calendar_month_outlined,
                            size: RpPalette.iconSize, color: iconColor),
                        const SizedBox(width: 8),
                        const Expanded(
                          child: Text(
                            'اختر اليوم المقترح للقاء',
                            style: TextStyle(fontWeight: FontWeight.bold),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    const Text(
                      'الموعد غير مؤكد حتى مراجعة الإدارة وتأكيده رسمياً.',
                      style: TextStyle(fontSize: 12),
                    ),
                    CalendarDatePicker(
                      initialDate: _selectedDate,
                      firstDate: DateTime(now.year, now.month, now.day),
                      lastDate: now.add(const Duration(days: 90)),
                      onDateChanged: (dt) => setState(() => _selectedDate = dt),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            Card(
              color: cardBg,
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(Icons.schedule_outlined,
                            size: RpPalette.iconSize, color: iconColor),
                        const SizedBox(width: 8),
                        const Expanded(
                          child: Text(
                            'الأوقات المقترحة',
                            style: TextStyle(fontWeight: FontWeight.bold),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: _suggestedTimes
                          .map(
                            (t) => ChoiceChip(
                              label: Text(t),
                              selected: _selectedTime == t,
                              selectedColor: RpPalette.gold,
                              onSelected: (_) =>
                                  setState(() => _selectedTime = t),
                            ),
                          )
                          .toList(),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            Card(
              color: cardBg,
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(Icons.handshake_outlined,
                            size: RpPalette.iconSize, color: iconColor),
                        const SizedBox(width: 8),
                        const Expanded(
                          child: Text(
                            'نوع اللقاء',
                            style: TextStyle(fontWeight: FontWeight.bold),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    DropdownButtonFormField<String>(
                      initialValue: _appointmentType,
                      items: const [
                        DropdownMenuItem(
                            value: 'project_viewing',
                            child: Text('معاينة المشروع')),
                        DropdownMenuItem(
                            value: 'unit_viewing',
                            child: Text('معاينة وحدة محددة')),
                        DropdownMenuItem(
                            value: 'project_discussion',
                            child: Text('لقاء لمناقشة تفاصيل المشروع')),
                        DropdownMenuItem(
                            value: 'offer_or_purchase_discussion',
                            child: Text('لقاء لمناقشة عرض أو شراء')),
                      ],
                      onChanged: (v) {
                        if (v != null) setState(() => _appointmentType = v);
                      },
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: _notesCtrl,
                      maxLines: 2,
                      decoration: const InputDecoration(
                        labelText: 'ملاحظات اختيارية للإدارة',
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            Card(
              color: cardBg,
              child: ListTile(
                leading: Icon(Icons.fact_check_outlined,
                    size: RpPalette.iconSize, color: iconColor),
                title: const Text('ملخص طلب الموعد'),
                subtitle: Text(
                  'التاريخ: ${_formatDate(_selectedDate)} · الوقت: $_selectedTime\n'
                  'النوع: ${RpLabels.appointmentType(_appointmentType)}\n'
                  'التكلفة: مجاني بالكامل (بدون عربون أو دفع)',
                ),
              ),
            ),
            if (_statusMessage != null) ...[
              const SizedBox(height: 10),
              Card(
                color: cardBg,
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Text(
                    _statusMessage!,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
              ),
            ],
            const SizedBox(height: 14),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: RpPalette.gold,
                  foregroundColor: RpPalette.navy,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                ),
                onPressed: (_submitting || _submitted) ? null : _submit,
                icon: const Icon(Icons.event_available_outlined,
                    size: RpPalette.iconSize, color: RpPalette.iconLight),
                label: Text(_submitting
                    ? 'جارٍ إرسال الطلب...'
                    : _submitted
                        ? 'تم إرسال الطلب للإدارة'
                        : 'إرسال طلب الموعد'),
              ),
            ),
          ],
        ),
        ),
      ),
    ),
    );
  }
}

/// G61 Customer "مواعيدي" screen.
class RpCustomerAppointmentsScreen extends StatefulWidget {
  const RpCustomerAppointmentsScreen({
    super.key,
    this.service,
    this.initialAppointments,
  });

  final RpService? service;
  final List<Map<String, dynamic>>? initialAppointments;

  @override
  State<RpCustomerAppointmentsScreen> createState() =>
      _RpCustomerAppointmentsScreenState();
}

class _RpCustomerAppointmentsScreenState
    extends State<RpCustomerAppointmentsScreen> {
  late final RpService _service = widget.service ?? RpService();
  List<Map<String, dynamic>> _items = [];
  bool _loading = true;
  String? _busyId;
  String? _error;

  @override
  void initState() {
    super.initState();
    if (widget.initialAppointments != null) {
      _items = widget.initialAppointments!;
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
      final res = await _service.manageAppointment({'action': 'list'});
      if (mounted) {
        setState(() {
          _items = (res['appointments'] as List? ?? [])
              .whereType<Map>()
              .map((e) => Map<String, dynamic>.from(e))
              .toList();
          _loading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = 'تعذر تحميل مواعيدك: $e';
          _loading = false;
        });
      }
    }
  }

  Future<void> _runCustomerAction(
      String id, Map<String, dynamic> payload) async {
    if (_busyId != null) return;
    setState(() => _busyId = id);
    try {
      await _service.manageAppointment(payload);
      await _load();
    } finally {
      if (mounted) setState(() => _busyId = null);
    }
  }

  Future<void> _acceptAlternative(String appointmentId) => _runCustomerAction(
        appointmentId,
        {
          'action': 'customer_accept_alternative',
          'appointmentId': appointmentId,
        },
      );

  Future<void> _rejectAlternative(String appointmentId) => _runCustomerAction(
        appointmentId,
        {
          'action': 'customer_reject_alternative',
          'appointmentId': appointmentId,
          'reason': 'الوقت البديل غير مناسب',
        },
      );

  Future<void> _cancelAppointment(String appointmentId) => _runCustomerAction(
        appointmentId,
        {
          'action': 'cancel',
          'appointmentId': appointmentId,
          'reason': 'إلغاء من العميل',
        },
      );

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark ? RpPalette.navy : RpPalette.pearl;
    final cardBg = isDark ? const Color(0xFF1E293B) : Colors.white;
    final iconColor = RpPalette.iconColor(context);

    return Theme(
      data: RpDesignSystem.theme(context),
      child: Directionality(
        textDirection: TextDirection.rtl,
        child: Scaffold(
          backgroundColor: bg,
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
            title: const Text('مواعيدي'),
          actions: [
            IconButton(
              tooltip: 'تحديث',
              icon: const Icon(Icons.refresh_outlined,
                  size: RpPalette.iconSize, color: RpPalette.iconOnDark),
              onPressed: _load,
            ),
          ],
        ),
        body: RpSafeBody(
          child: _loading
            ? const Center(child: CircularProgressIndicator())
            : _error != null
                ? Center(child: Text(_error!))
                : _items.isEmpty
                    ? const Center(child: Text('لا توجد مواعيد مسجلة حالياً'))
                    : ListView.builder(
                        padding: rpSafeScrollPadding(context, horizontal: 12, top: 12, bottom: 28),
                        itemCount: _items.length,
                        itemBuilder: (_, i) {
                          final a = _items[i];
                          final id = (a['appointmentId'] ?? '').toString();
                          final status = (a['status'] ?? '').toString();
                          final date = (a['confirmedDate'] ??
                                  a['alternativeDate'] ??
                                  a['requestedDate'] ??
                                  '')
                              .toString();
                          final time = (a['confirmedTime'] ??
                                  a['alternativeTime'] ??
                                  a['requestedTime'] ??
                                  '')
                              .toString();
                          return Card(
                            color: cardBg,
                            child: Padding(
                              padding: const EdgeInsets.all(12),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Icon(Icons.event_note_outlined,
                                          size: RpPalette.iconSize,
                                          color: iconColor),
                                      const SizedBox(width: 8),
                                      Expanded(
                                        child: Text(
                                          '${a['projectName'] ?? 'مشروع سكني'} · ${a['referenceCode'] ?? id}',
                                          style: const TextStyle(
                                              fontWeight: FontWeight.bold),
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 6),
                                  Text(
                                      'الحالة: ${RpLabels.appointmentStatus(status)}'),
                                  Text('التاريخ: $date · الوقت: $time'),
                                  Text(
                                      'النوع: ${RpLabels.appointmentType((a['appointmentType'] ?? '').toString())}'),
                                  if (status ==
                                      'customer_confirmation_pending') ...[
                                    const SizedBox(height: 8),
                                    Wrap(
                                      spacing: 8,
                                      children: [
                                        ElevatedButton(
                                          onPressed: () =>
                                              _acceptAlternative(id),
                                          child:
                                              const Text('قبول الموعد البديل'),
                                        ),
                                        OutlinedButton(
                                          onPressed: () =>
                                              _rejectAlternative(id),
                                          child:
                                              const Text('رفض الموعد البديل'),
                                        ),
                                        OutlinedButton(
                                          onPressed: () =>
                                              _cancelAppointment(id),
                                          child: const Text('إلغاء الطلب'),
                                        ),
                                      ],
                                    ),
                                  ] else if (status == 'pending_review' ||
                                      status == 'confirmed') ...[
                                    const SizedBox(height: 8),
                                    OutlinedButton(
                                      onPressed: () => _cancelAppointment(id),
                                      child: const Text('إلغاء الموعد'),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          );
                        },
                      ),
        ),
      ),
    ),
    );
  }
}

/// G61 Admin Calendar & Appointment Management View (Daily/Weekly/Monthly + Filters).
class RpAdminAppointmentsCalendarView extends StatefulWidget {
  const RpAdminAppointmentsCalendarView({
    super.key,
    required this.appointments,
    required this.service,
    required this.onRefresh,
  });

  final List<Map<String, dynamic>> appointments;
  final RpService service;
  final Future<void> Function() onRefresh;

  @override
  State<RpAdminAppointmentsCalendarView> createState() =>
      _RpAdminAppointmentsCalendarViewState();
}

class _RpAdminAppointmentsCalendarViewState
    extends State<RpAdminAppointmentsCalendarView> {
  String _calendarMode = 'daily'; // daily | weekly | monthly
  String _statusFilter = 'all';
  String? _busyId;
  final TextEditingController _searchCtrl = TextEditingController();

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  String _reminderLabel(String status) {
    switch (status) {
      case 'sent':
        return 'التذكير: تم الإرسال';
      case 'pending':
        return 'التذكير: مجدول قبل الموعد';
      case 'claimed':
        return 'التذكير: جارٍ الإرسال';
      case 'failed_retryable':
        return 'التذكير: بانتظار إعادة المحاولة';
      case 'cancelled':
        return 'التذكير: ملغى';
      default:
        return 'التذكير: غير مجدول';
    }
  }

  Future<void> _runAdminAction(String id, Map<String, dynamic> payload) async {
    if (_busyId != null) return;
    setState(() => _busyId = id);
    try {
      await widget.service.manageAppointment(payload);
      await widget.onRefresh();
    } finally {
      if (mounted) setState(() => _busyId = null);
    }
  }

  Future<void> _confirm(String id) => _runAdminAction(id, {
        'action': 'admin_confirm',
        'appointmentId': id,
      });

  Future<void> _reject(String id) => _runAdminAction(id, {
        'action': 'admin_reject',
        'appointmentId': id,
        'reason': 'الوقت المطلوب غير متاح حالياً',
      });

  Future<void> _complete(String id) => _runAdminAction(id, {
        'action': 'complete',
        'appointmentId': id,
        'meetingOutcome': 'تم اللقاء بنجاح',
      });

  Future<void> _markNoShow(String id) => _runAdminAction(id, {
        'action': 'no_show',
        'appointmentId': id,
        'meetingOutcome': 'لم يحضر العميل في الموعد المحدد',
      });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBg = isDark ? const Color(0xFF1E293B) : Colors.white;
    final iconColor = RpPalette.iconColor(context);
    final q = _searchCtrl.text.trim().toLowerCase();

    final filtered = widget.appointments.where((a) {
      if (_statusFilter != 'all' && a['status'] != _statusFilter) return false;
      if (q.isNotEmpty) {
        final hay =
            '${a['projectName'] ?? ''} ${a['referenceCode'] ?? ''} ${a['customerName'] ?? ''}'
                .toLowerCase();
        if (!hay.contains(q)) return false;
      }
      return true;
    }).toList();

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
          child: TextField(
            controller: _searchCtrl,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              hintText: 'ابحث بالمشروع أو رقم الموعد...',
              prefixIcon: Icon(Icons.search_outlined,
                  size: RpPalette.iconSize, color: iconColor),
              isDense: true,
              border:
                  OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              ChoiceChip(
                label: const Text('يومي'),
                selected: _calendarMode == 'daily',
                onSelected: (_) => setState(() => _calendarMode = 'daily'),
              ),
              ChoiceChip(
                label: const Text('أسبوعي'),
                selected: _calendarMode == 'weekly',
                onSelected: (_) => setState(() => _calendarMode = 'weekly'),
              ),
              ChoiceChip(
                label: const Text('شهري'),
                selected: _calendarMode == 'monthly',
                onSelected: (_) => setState(() => _calendarMode = 'monthly'),
              ),
              ChoiceChip(
                label: const Text('الكل'),
                selected: _statusFilter == 'all',
                onSelected: (_) => setState(() => _statusFilter = 'all'),
              ),
              ChoiceChip(
                label: const Text('جديدة'),
                selected: _statusFilter == 'pending_review',
                onSelected: (_) =>
                    setState(() => _statusFilter = 'pending_review'),
              ),
              ChoiceChip(
                label: const Text('مؤكدة'),
                selected: _statusFilter == 'confirmed',
                onSelected: (_) => setState(() => _statusFilter = 'confirmed'),
              ),
            ],
          ),
        ),
        Expanded(
          child: filtered.isEmpty
              ? const Center(child: Text('لا توجد مواعيد ضمن التصفية الحالية'))
              : ListView.builder(
                  padding: const EdgeInsets.all(12),
                  itemCount: filtered.length,
                  itemBuilder: (_, i) {
                    final a = filtered[i];
                    final id = (a['appointmentId'] ?? '').toString();
                    final status = (a['status'] ?? '').toString();
                    final date =
                        (a['confirmedDate'] ?? a['requestedDate'] ?? '')
                            .toString();
                    final time =
                        (a['confirmedTime'] ?? a['requestedTime'] ?? '')
                            .toString();
                    return Card(
                      color: cardBg,
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Icon(Icons.calendar_today_outlined,
                                    size: RpPalette.iconSize, color: iconColor),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    '${a['projectName'] ?? ''} · ${a['referenceCode'] ?? id}',
                                    style: const TextStyle(
                                        fontWeight: FontWeight.bold),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 4),
                            Text(
                                'العميل: ${a['customerName'] ?? a['customerAlias'] ?? ''} · $date · $time'),
                            Text(
                                'الحالة: ${RpLabels.appointmentStatus(status)} · ${RpLabels.appointmentType((a['appointmentType'] ?? '').toString())}'),
                            Text(
                              _reminderLabel(
                                  (a['reminderStatus'] ?? '').toString()),
                              style: const TextStyle(fontSize: 12),
                            ),
                            const SizedBox(height: 8),
                            Wrap(
                              spacing: 8,
                              runSpacing: 6,
                              children: [
                                if (status == 'pending_review') ...[
                                  ElevatedButton(
                                    onPressed: () => _confirm(id),
                                    child: const Text('تأكيد الموعد'),
                                  ),
                                  OutlinedButton(
                                    onPressed: () => _reject(id),
                                    child: const Text('رفض'),
                                  ),
                                ],
                                if (status == 'confirmed' ||
                                    status == 'rescheduled') ...[
                                  ElevatedButton(
                                    onPressed: () => _complete(id),
                                    child: const Text('تسجيل اكتمال اللقاء'),
                                  ),
                                  OutlinedButton(
                                    onPressed: () => _markNoShow(id),
                                    child: const Text('لم يحضر'),
                                  ),
                                ],
                              ],
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }
}
