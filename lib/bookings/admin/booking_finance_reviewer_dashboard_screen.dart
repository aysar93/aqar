import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart' hide TextDirection;
import 'booking_admin_theme.dart';
import '../booking_error_messages.dart';
import '../booking_widgets.dart' show bookingMoney;

const _kFinanceRed = Color(0xFFEF4444);
const _kFinanceGreen = Color(0xFF22C55E);
const _kFinanceAmber = Color(0xFFF59E0B);
const _kFinanceBlue = Color(0xFF3B82F6);

Future<Map<String, dynamic>> _defaultFinanceCall(
  String name,
  Map<String, dynamic> payload,
) async {
  final res = await FirebaseFunctions.instance.httpsCallable(name).call(payload);
  return res.data is Map ? Map<String, dynamic>.from(res.data as Map) : const <String, dynamic>{};
}

typedef FinanceCallableFn = Future<Map<String, dynamic>> Function(
  String name,
  Map<String, dynamic> payload,
);

/// Dedicated Financial Reviewer dashboard for bookings (`canReviewBookingPayments`).
/// Exposes strictly scoped financial review, verification, settlement, and audit
/// workflows while keeping all general admin controls hidden and server-blocked.
class BookingFinanceReviewerDashboardScreen extends StatefulWidget {
  final Stream<QuerySnapshot<Map<String, dynamic>>>? bookingsStream;
  final Stream<QuerySnapshot<Map<String, dynamic>>>? ledgerStream;
  final String? currentUid;
  final FinanceCallableFn? callFn;

  const BookingFinanceReviewerDashboardScreen({
    super.key,
    this.bookingsStream,
    this.ledgerStream,
    this.currentUid,
    this.callFn,
  });

  @override
  State<BookingFinanceReviewerDashboardScreen> createState() =>
      _BookingFinanceReviewerDashboardScreenState();
}

class _BookingFinanceReviewerDashboardScreenState
    extends State<BookingFinanceReviewerDashboardScreen> {
  final _searchCtrl = TextEditingController();
  String _statusFilter = 'all';
  String _methodFilter = 'all';
  String _categoryFilter = 'all';
  String _periodFilter = 'all';

  String? get _actorUid =>
      widget.currentUid ??
      (Firebase.apps.isNotEmpty ? FirebaseAuth.instance.currentUser?.uid : null);

  FinanceCallableFn get _call => widget.callFn ?? _defaultFinanceCall;

  late final Stream<QuerySnapshot<Map<String, dynamic>>>? _cachedBookingsStream =
      widget.bookingsStream ??
          (Firebase.apps.isEmpty
              ? null
              : FirebaseFirestore.instance
                  .collection('bookings')
                  .orderBy('updatedAt', descending: true)
                  .limit(120)
                  .snapshots());

  Stream<QuerySnapshot<Map<String, dynamic>>>? get _bookingsStream =>
      _cachedBookingsStream;

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  bool _matchesPeriod(Map<String, dynamic> b) {
    if (_periodFilter == 'all') return true;
    final days = _periodFilter == '7d' ? 7 : 30;
    final cutoff = DateTime.now().subtract(Duration(days: days)).millisecondsSinceEpoch;
    final raw = b['submittedAt'] ?? b['updatedAt'] ?? b['createdAt'];
    int ms = 0;
    if (raw is Timestamp) {
      ms = raw.millisecondsSinceEpoch;
    } else if (raw is int) {
      ms = raw;
    } else if (b['start'] is num) {
      ms = (b['start'] as num).toInt();
    }
    return ms >= cutoff;
  }

  List<QueryDocumentSnapshot<Map<String, dynamic>>> _applyFilters(
    List<QueryDocumentSnapshot<Map<String, dynamic>>> docs,
  ) {
    final q = _searchCtrl.text.trim().toLowerCase();
    return docs.where((doc) {
      final d = doc.data();
      final status = (d['status'] ?? '').toString();
      final refundStatus = (d['refundStatus'] ?? '').toString();
      final settlementStatus = (d['ownerSettlementStatus'] ?? '').toString();
      final method = (d['paymentMethod'] ?? '').toString().toLowerCase();
      final category = (d['category'] ?? '').toString().toLowerCase();

      if (_statusFilter == 'payment_review' && status != 'payment_review') return false;
      if (_statusFilter == 'confirmed' && !['confirmed', 'arrived', 'completed'].contains(status)) {
        return false;
      }
      if (_statusFilter == 'payment_rejected' && status != 'payment_rejected') return false;
      if (_statusFilter == 'refund_pending' && refundStatus != 'pending') return false;
      if (_statusFilter == 'settlement_pending' &&
          !(status == 'completed' && settlementStatus != 'settled')) {
        return false;
      }
      if (_statusFilter == 'credit_due' && ((d['rescheduleCreditDue'] as num?)?.toInt() ?? 0) <= 0) {
        return false;
      }
      if (_methodFilter != 'all' && method != _methodFilter) return false;
      if (_categoryFilter != 'all' && category != _categoryFilter) return false;
      if (!_matchesPeriod(d)) return false;

      if (q.isNotEmpty) {
        final hay = [
          doc.id,
          d['customerName'],
          d['venueName'],
          d['transactionNumber'],
        ].map((e) => (e ?? '').toString().toLowerCase()).join(' ');
        if (!hay.contains(q)) return false;
      }
      return true;
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    final stream = _bookingsStream;
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: BookingAdminTheme.bg(context),
        appBar: AppBar(
          backgroundColor: BookingAdminTheme.header(context),
          foregroundColor: BookingAdminTheme.text(context),
          elevation: 0,
          title: const Text(
            'بوابة المراجع المالي للحجوزات',
            style: TextStyle(fontFamily: 'Cairo', fontWeight: FontWeight.bold, fontSize: 16),
          ),
        ),
        body: stream == null
            ? Center(
                child: Text(
                  'خدمة البيانات غير مهيأة حالياً',
                  style: TextStyle(
                    fontFamily: 'Cairo',
                    color: BookingAdminTheme.textMute(context),
                  ),
                ),
              )
            : StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
                stream: stream,
                builder: (context, snap) {
                  if (snap.connectionState == ConnectionState.waiting && !snap.hasData) {
                    return const Center(
                      child: CircularProgressIndicator(color: BookingAdminTheme.gold),
                    );
                  }
                  if (snap.hasError) {
                    return Center(
                      child: Padding(
                        padding: const EdgeInsets.all(20),
                        child: Text(
                          'تعذر تحميل المعاملات المالية: ${snap.error}',
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            fontFamily: 'Cairo',
                            color: _kFinanceRed,
                          ),
                        ),
                      ),
                    );
                  }
                  final allDocs = snap.data?.docs ?? const [];
                  final filtered = _applyFilters(allDocs);
                  return ListView(
                    padding: const EdgeInsets.all(14),
                    children: [
                      _buildRoleScopeBanner(context),
                      const SizedBox(height: 12),
                      _buildKpiGrid(context, allDocs),
                      const SizedBox(height: 14),
                      _buildSearchAndFilters(context),
                      const SizedBox(height: 12),
                      if (filtered.isEmpty)
                        Container(
                          padding: const EdgeInsets.all(24),
                          decoration: BookingAdminTheme.cardDecoration(context: context),
                          child: Center(
                            child: Text(
                              'لا توجد معاملات مالية مطابقة للتصفية الحالية',
                              style: TextStyle(
                                fontFamily: 'Cairo',
                                color: BookingAdminTheme.textMute(context),
                              ),
                            ),
                          ),
                        )
                      else
                        ...filtered.map((doc) => _buildBookingFinanceCard(context, doc.id, doc.data())),
                    ],
                  );
                },
              ),
      ),
    );
  }

  Widget _buildRoleScopeBanner(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BookingAdminTheme.cardDecoration(
        context: context,
        borderColor: BookingAdminTheme.gold.withValues(alpha: 0.4),
      ),
      child: Row(
        children: [
          const Icon(Icons.verified_user_outlined, color: BookingAdminTheme.gold, size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              'صلاحية مراجع مالي مستقل: مراجعة إثباتات الدفع، اعتماد أو رفض العربون، متابعة الاستردادات والتسويات، وإضافة ملاحظات مالية موثّقة.',
              style: TextStyle(
                fontFamily: 'Cairo',
                fontSize: 12,
                color: BookingAdminTheme.textSub(context),
                height: 1.45,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildKpiGrid(
    BuildContext context,
    List<QueryDocumentSnapshot<Map<String, dynamic>>> docs,
  ) {
    int awaitingReview = 0;
    int submittedProofs = 0;
    int approved = 0;
    int rejected = 0;
    int needsBalance = 0;
    int pendingRefunds = 0;
    int pendingSettlements = 0;
    int totalReviewedPaid = 0;

    for (final doc in docs) {
      final d = doc.data();
      final st = (d['status'] ?? '').toString();
      final paid = (d['paid'] as num?)?.toInt() ?? 0;
      final remaining = (d['remaining'] as num?)?.toInt() ?? 0;
      final hasReceipt = (d['receiptPath'] ?? '').toString().trim().isNotEmpty;

      if (st == 'payment_review') awaitingReview++;
      if (st == 'payment_review' && hasReceipt) submittedProofs++;
      if (['confirmed', 'arrived', 'completed'].contains(st)) {
        approved++;
        totalReviewedPaid += paid;
      }
      if (st == 'payment_rejected') rejected++;
      if (st == 'confirmed' && remaining > 0) needsBalance++;
      if ((d['refundStatus'] ?? '') == 'pending') pendingRefunds++;
      if (st == 'completed' && (d['ownerSettlementStatus'] ?? '') != 'settled') {
        pendingSettlements++;
      }
    }

    final items = [
      ('بانتظار المراجعة', '$awaitingReview', Icons.pending_actions_rounded, _kFinanceAmber),
      ('إثباتات مرسلة', '$submittedProofs', Icons.receipt_long_rounded, _kFinanceBlue),
      ('دفعات مقبولة', '$approved', Icons.check_circle_outline_rounded, _kFinanceGreen),
      ('دفعات مرفوضة', '$rejected', Icons.cancel_outlined, _kFinanceRed),
      ('تحتاج استكمال', '$needsBalance', Icons.account_balance_wallet_outlined, BookingAdminTheme.gold),
      ('استردادات معلقة', '$pendingRefunds', Icons.currency_exchange_rounded, _kFinanceRed),
      ('تسويات معلقة', '$pendingSettlements', Icons.handshake_outlined, _kFinanceAmber),
      ('المبالغ المراجعة', bookingMoney(totalReviewedPaid), Icons.payments_outlined, _kFinanceGreen),
    ];

    return LayoutBuilder(
      builder: (context, constraints) {
        final cols = constraints.maxWidth >= 680 ? 4 : 2;
        return GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          itemCount: items.length,
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: cols,
            mainAxisSpacing: 8,
            crossAxisSpacing: 8,
            childAspectRatio: cols == 4 ? 1.9 : 1.75,
          ),
          itemBuilder: (context, i) {
            final (label, val, icon, color) = items[i];
            return Container(
              padding: const EdgeInsets.all(10),
              decoration: BookingAdminTheme.cardDecoration(context: context),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Row(
                    children: [
                      Icon(icon, size: 16, color: color),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontFamily: 'Cairo',
                            fontSize: 11,
                            color: BookingAdminTheme.textMute(context),
                          ),
                        ),
                      ),
                    ],
                  ),
                  Text(
                    val,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: 'Cairo',
                      fontSize: 14,
                      fontWeight: FontWeight.bold,
                      color: BookingAdminTheme.text(context),
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  Widget _buildSearchAndFilters(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BookingAdminTheme.cardDecoration(context: context),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextField(
            controller: _searchCtrl,
            onChanged: (_) => setState(() {}),
            style: TextStyle(fontFamily: 'Cairo', fontSize: 13, color: BookingAdminTheme.text(context)),
            decoration: InputDecoration(
              hintText: 'ابحث برقم الحجز أو اسم العميل أو المنشأة أو مرجع التحويل...',
              hintStyle: TextStyle(fontFamily: 'Cairo', fontSize: 12, color: BookingAdminTheme.textMute(context)),
              prefixIcon: const Icon(Icons.search, size: 18, color: BookingAdminTheme.gold),
              isDense: true,
              filled: true,
              fillColor: BookingAdminTheme.surfaceSecondary(context),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
                borderSide: BorderSide.none,
              ),
            ),
          ),
          const SizedBox(height: 10),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                _chip('الكل', _statusFilter == 'all', () => setState(() => _statusFilter = 'all')),
                _chip('بانتظار المراجعة', _statusFilter == 'payment_review',
                    () => setState(() => _statusFilter = 'payment_review')),
                _chip('مقبولة', _statusFilter == 'confirmed',
                    () => setState(() => _statusFilter = 'confirmed')),
                _chip('مرفوضة', _statusFilter == 'payment_rejected',
                    () => setState(() => _statusFilter = 'payment_rejected')),
                _chip('استرداد معلق', _statusFilter == 'refund_pending',
                    () => setState(() => _statusFilter = 'refund_pending')),
                _chip('تسوية مالك', _statusFilter == 'settlement_pending',
                    () => setState(() => _statusFilter = 'settlement_pending')),
                _chip('رصيد إعادة جدولة', _statusFilter == 'credit_due',
                    () => setState(() => _statusFilter = 'credit_due')),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              _miniDropdown(
                context,
                value: _methodFilter,
                items: const {
                  'all': 'كل الوسائل',
                  'zaincash': 'زين كاش',
                  'qicard': 'كي كارد',
                },
                onChanged: (v) => setState(() => _methodFilter = v),
              ),
              _miniDropdown(
                context,
                value: _categoryFilter,
                items: const {
                  'all': 'كل الأنشطة',
                  'chalet': 'شاليه',
                  'farm': 'مزرعة',
                  'hall': 'قاعة',
                  'other': 'أخرى',
                },
                onChanged: (v) => setState(() => _categoryFilter = v),
              ),
              _miniDropdown(
                context,
                value: _periodFilter,
                items: const {
                  'all': 'كل الفترات',
                  '7d': 'آخر 7 أيام',
                  '30d': 'آخر 30 يوماً',
                },
                onChanged: (v) => setState(() => _periodFilter = v),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _chip(String label, bool active, VoidCallback onTap) {
    return Padding(
      padding: const EdgeInsets.only(left: 6),
      child: ChoiceChip(
        label: Text(
          label,
          style: TextStyle(
            fontFamily: 'Cairo',
            fontSize: 11,
            fontWeight: active ? FontWeight.bold : FontWeight.normal,
            color: active ? Colors.black : BookingAdminTheme.textSub(context),
          ),
        ),
        selected: active,
        selectedColor: BookingAdminTheme.gold,
        backgroundColor: BookingAdminTheme.surfaceSecondary(context),
        onSelected: (_) => onTap(),
      ),
    );
  }

  Widget _miniDropdown(
    BuildContext context, {
    required String value,
    required Map<String, String> items,
    required ValueChanged<String> onChanged,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(
        color: BookingAdminTheme.surfaceSecondary(context),
        borderRadius: BorderRadius.circular(8),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<String>(
          value: value,
          isDense: true,
          dropdownColor: BookingAdminTheme.surface(context),
          style: TextStyle(fontFamily: 'Cairo', fontSize: 11, color: BookingAdminTheme.text(context)),
          items: items.entries
              .map((e) => DropdownMenuItem(value: e.key, child: Text(e.value)))
              .toList(),
          onChanged: (v) {
            if (v != null) onChanged(v);
          },
        ),
      ),
    );
  }

  Widget _buildBookingFinanceCard(
    BuildContext context,
    String bookingId,
    Map<String, dynamic> d,
  ) {
    final status = (d['status'] ?? '').toString();
    final total = (d['total'] as num?)?.toInt() ?? 0;
    final deposit = (d['deposit'] as num?)?.toInt() ?? 0;
    final paid = (d['paid'] as num?)?.toInt() ?? 0;
    final remaining = (d['remaining'] as num?)?.toInt() ?? 0;
    final creditDue = (d['rescheduleCreditDue'] as num?)?.toInt() ?? 0;
    final method = (d['paymentMethod'] ?? '—').toString();

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BookingAdminTheme.cardDecoration(context: context),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () => _openFinanceDetailSheet(context, bookingId, d),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      '${d['venueName'] ?? 'منشأة'} · #${bookingId.length > 10 ? bookingId.substring(0, 10) : bookingId}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: 'Cairo',
                        fontWeight: FontWeight.bold,
                        fontSize: 13,
                        color: BookingAdminTheme.text(context),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  BookingAdminStatusBadge(status: status),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                'العميل: ${d['customerName'] ?? '—'} · الوسيلة: $method',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontFamily: 'Cairo',
                  fontSize: 12,
                  color: BookingAdminTheme.textMute(context),
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 12,
                runSpacing: 4,
                children: [
                  _kv(context, 'الإجمالي', bookingMoney(total)),
                  _kv(context, 'العربون', bookingMoney(deposit)),
                  _kv(context, 'المدفوع', bookingMoney(paid)),
                  _kv(context, 'المتبقي', bookingMoney(remaining)),
                ],
              ),
              if (creditDue > 0) ...[
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                    color: _kFinanceAmber.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    'تنبيه مالي: يوجد رصيد مستحق من إعادة الجدولة (${bookingMoney(creditDue)}) بانتظار سياسة التسوية الإدارية',
                    style: const TextStyle(
                      fontFamily: 'Cairo',
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: _kFinanceAmber,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _kv(BuildContext context, String k, String v) {
    return RichText(
      text: TextSpan(
        style: TextStyle(fontFamily: 'Cairo', fontSize: 11.5, color: BookingAdminTheme.textSub(context)),
        children: [
          TextSpan(text: '$k: ', style: TextStyle(color: BookingAdminTheme.textMute(context))),
          TextSpan(text: v, style: const TextStyle(fontWeight: FontWeight.bold)),
        ],
      ),
    );
  }

  void _openFinanceDetailSheet(
    BuildContext context,
    String bookingId,
    Map<String, dynamic> data,
  ) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: BookingAdminTheme.surface(context),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => _BookingFinanceReviewSheet(
        bookingId: bookingId,
        data: data,
        actorUid: _actorUid,
        callFn: _call,
      ),
    );
  }
}

class _BookingFinanceReviewSheet extends StatefulWidget {
  final String bookingId;
  final Map<String, dynamic> data;
  final String? actorUid;
  final FinanceCallableFn callFn;

  const _BookingFinanceReviewSheet({
    required this.bookingId,
    required this.data,
    required this.actorUid,
    required this.callFn,
  });

  @override
  State<_BookingFinanceReviewSheet> createState() => _BookingFinanceReviewSheetState();
}

class _BookingFinanceReviewSheetState extends State<_BookingFinanceReviewSheet> {
  final _noteCtrl = TextEditingController();
  bool _busy = false;
  bool _isSuperAdmin = false;

  @override
  void initState() {
    super.initState();
    _loadSuperAdmin();
  }

  Future<void> _loadSuperAdmin() async {
    final uid = widget.actorUid;
    if (uid == null || uid.isEmpty) return;
    try {
      final doc = await FirebaseFirestore.instance.doc('users/$uid').get();
      final d = doc.data();
      final isSuper = d?['isBlocked'] != true &&
          d?['isAdmin'] == true &&
          d?['isSuperAdmin'] == true;
      if (mounted && isSuper != _isSuperAdmin) {
        setState(() => _isSuperAdmin = isSuper);
      }
    } catch (_) {}
  }

  @override
  void dispose() {
    _noteCtrl.dispose();
    super.dispose();
  }

  bool get _isParty {
    if (_isSuperAdmin) return false;
    final uid = widget.actorUid;
    if (uid == null || uid.isEmpty) return false;
    return uid == widget.data['ownerId'] || uid == widget.data['customerId'];
  }

  Future<void> _executeFinanceAction(String action, Map<String, dynamic> extra) async {
    setState(() => _busy = true);
    try {
      await widget.callFn('actOnBooking', {
        'bookingId': widget.bookingId,
        'action': action,
        ...extra,
      });
      if (!mounted) return;
      Navigator.pop(context);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('تم تنفيذ الإجراء المالي بنجاح', style: TextStyle(fontFamily: 'Cairo'))),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            bookingActionErrorMessage(e),
            style: const TextStyle(fontFamily: 'Cairo'),
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _promptRejectPayment() async {
    final reasonCtrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          backgroundColor: BookingAdminTheme.surface(context),
          title: const Text('رفض إثبات الدفع', style: TextStyle(fontFamily: 'Cairo', fontWeight: FontWeight.bold)),
          content: TextField(
            controller: reasonCtrl,
            maxLines: 3,
            decoration: const InputDecoration(
              hintText: 'سبب الرفض (مطلوب وواضح للعميل والتدقيق)...',
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
            ElevatedButton(
              onPressed: () {
                if (reasonCtrl.text.trim().length < 3) return;
                Navigator.pop(ctx, true);
              },
              child: const Text('تأكيد الرفض'),
            ),
          ],
        ),
      ),
    );
    if (ok == true && reasonCtrl.text.trim().isNotEmpty) {
      await _executeFinanceAction('rejectPayment', {'reason': reasonCtrl.text.trim()});
    }
    reasonCtrl.dispose();
  }

  Future<void> _promptSettlement(String action, String title) async {
    final refCtrl = TextEditingController();
    Map<String, dynamic>? preview;
    try {
      preview = await widget.callFn('getBookingFinancePreview', {
        'bookingId': widget.bookingId,
        'action': action,
      });
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(bookingActionErrorMessage(e), style: const TextStyle(fontFamily: 'Cairo'))),
      );
      refCtrl.dispose();
      return;
    }
    if (!mounted) {
      refCtrl.dispose();
      return;
    }
    final amount = (preview['amount'] as num?)?.toInt() ?? 0;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          backgroundColor: BookingAdminTheme.surface(context),
          title: Text(title, style: const TextStyle(fontFamily: 'Cairo', fontWeight: FontWeight.bold)),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('المبلغ المعتمد من الخادم: ${bookingMoney(amount)}',
                  style: const TextStyle(fontFamily: 'Cairo', fontWeight: FontWeight.bold)),
              const SizedBox(height: 10),
              TextField(
                controller: refCtrl,
                decoration: const InputDecoration(hintText: 'رقم مرجع الحوالة / التسوية (مطلوب)...'),
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
            ElevatedButton(
              onPressed: () {
                if (refCtrl.text.trim().isEmpty) return;
                Navigator.pop(ctx, true);
              },
              child: const Text('تأكيد التسوية'),
            ),
          ],
        ),
      ),
    );
    if (ok == true && refCtrl.text.trim().isNotEmpty) {
      final key = action == 'settleRefund' ? 'refundReference' : 'settlementReference';
      await _executeFinanceAction(action, {key: refCtrl.text.trim()});
    }
    refCtrl.dispose();
  }

  Future<void> _submitFinanceNote() async {
    final txt = _noteCtrl.text.trim();
    if (txt.isEmpty) return;
    setState(() => _busy = true);
    try {
      await widget.callFn('addBookingFinanceNote', {
        'bookingId': widget.bookingId,
        'note': txt,
      });
      _noteCtrl.clear();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('تم حفظ الملاحظة المالية الموثّقة', style: TextStyle(fontFamily: 'Cairo'))),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(bookingActionErrorMessage(e), style: const TextStyle(fontFamily: 'Cairo'))),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.data;
    final status = (d['status'] ?? '').toString();
    final refundStatus = (d['refundStatus'] ?? '').toString();
    final ownerSettlementStatus = (d['ownerSettlementStatus'] ?? '').toString();
    final canReviewPayment = !_isParty && ['payment_review', 'cancel_requested'].contains(status);
    final canSettleRefund = !_isParty && status == 'cancelled' && refundStatus == 'pending';
    final canSettleOwner = !_isParty && status == 'completed' && ownerSettlementStatus != 'settled' && refundStatus != 'pending';
    final creditDue = (d['rescheduleCreditDue'] as num?)?.toInt() ?? 0;

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Padding(
        padding: EdgeInsets.fromLTRB(16, 16, 16, MediaQuery.of(context).viewInsets.bottom + 16),
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'تفاصيل المراجعة المالية · ${d['venueName'] ?? ''}',
                      style: TextStyle(
                        fontFamily: 'Cairo',
                        fontWeight: FontWeight.bold,
                        fontSize: 15,
                        color: BookingAdminTheme.text(context),
                      ),
                    ),
                  ),
                  BookingAdminStatusBadge(status: status),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                'رقم الحجز: ${widget.bookingId}\n'
                'العميل: ${d['customerName'] ?? '—'} · المالك: ${d['ownerName'] ?? '—'}\n'
                'الإجمالي: ${bookingMoney((d['total'] as num?)?.toInt() ?? 0)} · العربون: ${bookingMoney((d['deposit'] as num?)?.toInt() ?? 0)}\n'
                'المدفوع: ${bookingMoney((d['paid'] as num?)?.toInt() ?? 0)} · المتبقي: ${bookingMoney((d['remaining'] as num?)?.toInt() ?? 0)}\n'
                'وسيلة الدفع: ${d['paymentMethod'] ?? '—'} · مرجع الحوالة: ${d['transactionNumber'] ?? '—'}',
                style: TextStyle(
                  fontFamily: 'Cairo',
                  fontSize: 12.5,
                  height: 1.6,
                  color: BookingAdminTheme.textSub(context),
                ),
              ),
              if ((d['reason'] ?? '').toString().trim().isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(
                  'السبب المسجل سابقاً: ${d['reason']}',
                  style: const TextStyle(fontFamily: 'Cairo', fontSize: 12, color: _kFinanceRed),
                ),
              ],
              if (creditDue > 0) ...[
                const SizedBox(height: 8),
                Text(
                  'رصيد إعادة جدولة مستحق للمراجعة (للقراءة فقط): ${bookingMoney(creditDue)}',
                  style: const TextStyle(
                    fontFamily: 'Cairo',
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                    color: _kFinanceAmber,
                  ),
                ),
              ],
              if (_isParty) ...[
                const SizedBox(height: 10),
                const Text(
                  'لا يمكنك تنفيذ مراجعة أو تسوية مالية على حجز أنت طرف فيه.',
                  style: TextStyle(fontFamily: 'Cairo', fontSize: 12, color: _kFinanceRed),
                ),
              ],
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  if (canReviewPayment)
                    ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: _kFinanceGreen,
                        foregroundColor: Colors.white,
                      ),
                      onPressed: _busy ? null : () => _executeFinanceAction('confirmPayment', {}),
                      icon: const Icon(Icons.check_circle_outline, size: 18),
                      label: const Text('قبول إثبات الدفع', style: TextStyle(fontFamily: 'Cairo')),
                    ),
                  if (canReviewPayment)
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(foregroundColor: _kFinanceRed),
                      onPressed: _busy ? null : _promptRejectPayment,
                      icon: const Icon(Icons.cancel_outlined, size: 18),
                      label: const Text('رفض الإثبات بسبب', style: TextStyle(fontFamily: 'Cairo')),
                    ),
                  if (canSettleRefund)
                    ElevatedButton.icon(
                      onPressed: _busy ? null : () => _promptSettlement('settleRefund', 'تسوية الاسترداد'),
                      icon: const Icon(Icons.currency_exchange_rounded, size: 18),
                      label: const Text('تسوية الاسترداد', style: TextStyle(fontFamily: 'Cairo')),
                    ),
                  if (canSettleOwner)
                    ElevatedButton.icon(
                      onPressed: _busy ? null : () => _promptSettlement('settleOwner', 'تسوية المالك'),
                      icon: const Icon(Icons.handshake_outlined, size: 18),
                      label: const Text('تسوية المالك', style: TextStyle(fontFamily: 'Cairo')),
                    ),
                ],
              ),
              if (!_isParty) ...[
                const Divider(height: 24),
                Text(
                  'ملاحظة مالية داخلية موثّقة',
                  style: TextStyle(
                    fontFamily: 'Cairo',
                    fontWeight: FontWeight.bold,
                    fontSize: 13,
                    color: BookingAdminTheme.text(context),
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _noteCtrl,
                        style: TextStyle(fontFamily: 'Cairo', fontSize: 12.5, color: BookingAdminTheme.text(context)),
                        decoration: InputDecoration(
                          hintText: 'أضف ملاحظة مالية للتدقيق...',
                          isDense: true,
                          filled: true,
                          fillColor: BookingAdminTheme.surfaceSecondary(context),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(10),
                            borderSide: BorderSide.none,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    IconButton(
                      onPressed: _busy ? null : _submitFinanceNote,
                      icon: const Icon(Icons.send_rounded, color: BookingAdminTheme.gold),
                      tooltip: 'حفظ الملاحظة',
                    ),
                  ],
                ),
              ],
              if (Firebase.apps.isNotEmpty) ...[
                const SizedBox(height: 12),
                StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
                  stream: FirebaseFirestore.instance
                      .collection('bookings/${widget.bookingId}/finance_notes')
                      .orderBy('createdAt', descending: true)
                      .limit(10)
                      .snapshots(),
                  builder: (context, noteSnap) {
                    final notes = noteSnap.data?.docs ?? const [];
                    if (notes.isEmpty) return const SizedBox.shrink();
                    final fmt = DateFormat('yyyy/MM/dd HH:mm');
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: notes.map((n) {
                        final nd = n.data();
                        final ts = (nd['createdAt'] as num?)?.toInt();
                        final timeStr = ts != null ? fmt.format(DateTime.fromMillisecondsSinceEpoch(ts)) : '';
                        return Padding(
                          padding: const EdgeInsets.only(bottom: 6),
                          child: Text(
                            '• ${nd['reviewerName'] ?? 'مراجع'} ($timeStr): ${nd['note'] ?? ''}',
                            style: TextStyle(
                              fontFamily: 'Cairo',
                              fontSize: 11.5,
                              color: BookingAdminTheme.textMute(context),
                            ),
                          ),
                        );
                      }).toList(),
                    );
                  },
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
