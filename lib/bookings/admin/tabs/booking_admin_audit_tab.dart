import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import '../booking_admin_theme.dart';
import '../../booking_error_messages.dart';

class BookingAdminAuditTab extends StatefulWidget {
  final Stream<QuerySnapshot<Map<String, dynamic>>>? auditStream;

  const BookingAdminAuditTab({super.key, this.auditStream});

  @override
  State<BookingAdminAuditTab> createState() => _BookingAdminAuditTabState();
}

class _BookingAdminAuditTabState extends State<BookingAdminAuditTab>
    with AutomaticKeepAliveClientMixin {
  String _auditType = 'all'; // all, venues, bookings, payments
  String _searchQuery = '';
  final TextEditingController _searchController = TextEditingController();

  @override
  bool get wantKeepAlive => true;

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final uid = Firebase.apps.isNotEmpty
        ? FirebaseAuth.instance.currentUser?.uid
        : null;

    return ListView(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
      children: [
        // بطاقة صلاحيات المستخدم الحالي (SaaS Current Admin Identity)
        _buildUserPermissionsCard(uid),
        const SizedBox(height: 16),

        // إدارة تعيين وإلغاء تعيين المراجعين الماليين (للإدارة فقط)
        _buildFinancialReviewersManagementCard(uid),
        const SizedBox(height: 16),

        // ضوابط وقواعد الأمان المشددة (Security Controls)
        _buildSecurityGuardsCard(),
        const SizedBox(height: 16),

        // شريط تصفية سجل العمليات
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BookingAdminTheme.cardDecoration(context: context),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(
                    Icons.security_update_good_outlined,
                    size: 20,
                    color: BookingAdminTheme.gold,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'سجل التدقيق والعمليات الإدارية في النظام (Audit Trail)',
                      style: TextStyle(
                        color: BookingAdminTheme.text(context),
                        fontSize: 14,
                        fontWeight: FontWeight.bold,
                        fontFamily: 'Cairo',
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _searchController,
                onChanged: (val) => setState(() => _searchQuery = val),
                style: TextStyle(
                  color: BookingAdminTheme.text(context),
                  fontSize: 12,
                  fontFamily: 'Cairo',
                ),
                decoration: InputDecoration(
                  hintText: 'بحث برقم الحجز، المكان، المشرف، أو نوع الإجراء...',
                  hintStyle: TextStyle(
                    color: BookingAdminTheme.textMute(context),
                    fontSize: 11,
                    fontFamily: 'Cairo',
                  ),
                  prefixIcon: const Icon(
                    Icons.search,
                    size: 18,
                    color: BookingAdminTheme.gold,
                  ),
                  suffixIcon: _searchQuery.isNotEmpty
                      ? IconButton(
                          icon: const Icon(Icons.clear, size: 16),
                          onPressed: () {
                            _searchController.clear();
                            setState(() => _searchQuery = '');
                          },
                        )
                      : null,
                  filled: true,
                  fillColor: BookingAdminTheme.surfaceSecondary(context),
                  contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide: BorderSide(color: BookingAdminTheme.border(context)),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    _chip('كل السجلات', 'all'),
                    _chip('عمليات الأماكن', 'venues'),
                    _chip('إجراءات الحجوزات', 'bookings'),
                    _chip('تعديلات الحسابات المالية', 'payments'),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),

        // سجل العمليات المباشر
        _buildAuditLogsList(),
      ],
    );
  }

  Widget _chip(String label, String value) {
    final selected = _auditType == value;
    return Padding(
      padding: const EdgeInsets.only(left: 6),
      child: ChoiceChip(
        label: Text(label),
        selected: selected,
        onSelected: (s) {
          if (s) setState(() => _auditType = value);
        },
        selectedColor: BookingAdminTheme.goldSubtle,
        backgroundColor: BookingAdminTheme.surfaceSecondary(context),
        labelStyle: TextStyle(
          color: selected
              ? BookingAdminTheme.gold
              : BookingAdminTheme.textMute(context),
          fontSize: 12,
          fontWeight: selected ? FontWeight.bold : FontWeight.normal,
          fontFamily: 'Cairo',
        ),
        side: BorderSide(
          color: selected
              ? BookingAdminTheme.gold
              : BookingAdminTheme.border(context),
        ),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      ),
    );
  }

  Widget _buildUserPermissionsCard(String? uid) {
    if (uid == null) {
      return Container(
        padding: const EdgeInsets.all(16),
        decoration: BookingAdminTheme.cardDecoration(context: context),
        child: Text(
          'المستخدم غير مسجل الدخول حالياً',
          style: TextStyle(
            color: BookingAdminTheme.textMute(context),
            fontFamily: 'Cairo',
          ),
        ),
      );
    }

    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: FirebaseFirestore.instance
          .collection('users')
          .doc(uid)
          .snapshots(),
      builder: (context, snap) {
        final data = snap.data?.data() ?? {};
        final isAdmin = data['isAdmin'] == true;
        final canReviewPayments = data['canReviewBookingPayments'] == true;
        final canManageAccounts = data['canManagePaymentAccounts'] == true;

        return Container(
          padding: const EdgeInsets.all(18),
          decoration: BookingAdminTheme.cardDecoration(
            context: context,
            borderColor: BookingAdminTheme.gold.withValues(alpha: 0.35),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(6),
                    decoration: BoxDecoration(
                      color: BookingAdminTheme.goldSubtle,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: const Icon(
                      Icons.verified_user,
                      size: 20,
                      color: BookingAdminTheme.gold,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'صلاحيات الحساب الحالي',
                          style: TextStyle(
                            color: BookingAdminTheme.text(context),
                            fontSize: 13,
                            fontWeight: FontWeight.bold,
                            fontFamily: 'Cairo',
                          ),
                        ),
                        Text(
                          '${data['name'] ?? data['email'] ?? uid}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: BookingAdminTheme.textMute(context),
                            fontSize: 11,
                            fontFamily: 'Cairo',
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  BookingAdminStatusBadge(
                    status: isAdmin ? 'approved' : 'pending',
                    label: isAdmin
                        ? 'مدير نظام معتمد'
                        : 'مستخدم محدود الصلاحية',
                  ),
                ],
              ),
              const SizedBox(height: 14),
              FutureBuilder<IdTokenResult?>(
                future: FirebaseAuth.instance.currentUser?.getIdTokenResult(),
                builder: (context, tokenSnap) {
                  final hasPaymentClaim =
                      tokenSnap.data?.claims?['canManagePaymentAccounts'] == true;
                  return Column(
                    children: [
                      _permItem('صلاحية إدارة عامة للنظام (isAdmin)', isAdmin),
                      const SizedBox(height: 8),
                      _permItem(
                        'مراجعة وتدقيق العربون والعمليات المالية',
                        canReviewPayments || isAdmin,
                      ),
                      const SizedBox(height: 8),
                      _permItem(
                        'تعديل وإدارة حسابات الدفع اليدوي (Qi Card & Zain Cash)',
                        isAdmin && (hasPaymentClaim || canManageAccounts),
                      ),
                    ],
                  );
                },
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildFinancialReviewersManagementCard(String? currentUid) {
    if (Firebase.apps.isEmpty || currentUid == null) {
      return const SizedBox.shrink();
    }
    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: FirebaseFirestore.instance.collection('users').doc(currentUid).snapshots(),
      builder: (context, actorSnap) {
        if (actorSnap.data?.data()?['isAdmin'] != true) {
          return const SizedBox.shrink();
        }
        return Container(
          padding: const EdgeInsets.all(16),
          decoration: BookingAdminTheme.cardDecoration(
            context: context,
            borderColor: BookingAdminTheme.gold.withValues(alpha: 0.35),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(Icons.account_balance_outlined, size: 20, color: BookingAdminTheme.gold),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'إدارة المراجعين الماليين للحجوزات',
                      style: TextStyle(
                        color: BookingAdminTheme.text(context),
                        fontSize: 14,
                        fontWeight: FontWeight.bold,
                        fontFamily: 'Cairo',
                      ),
                    ),
                  ),
                  TextButton.icon(
                    onPressed: () => _openAssignReviewerDialog(currentUid),
                    icon: const Icon(Icons.person_add_alt_1_rounded, size: 16, color: BookingAdminTheme.gold),
                    label: const Text(
                      'تعيين مراجع',
                      style: TextStyle(color: BookingAdminTheme.gold, fontFamily: 'Cairo', fontWeight: FontWeight.bold, fontSize: 12),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
                stream: FirebaseFirestore.instance
                    .collection('users')
                    .where('canReviewBookingPayments', isEqualTo: true)
                    .limit(30)
                    .snapshots(),
                builder: (context, revSnap) {
                  final reviewers = revSnap.data?.docs ?? const [];
                  if (reviewers.isEmpty) {
                    return Text(
                      'لا يوجد مراجعون ماليون معينون حالياً.',
                      style: TextStyle(
                        color: BookingAdminTheme.textMute(context),
                        fontSize: 12,
                        fontFamily: 'Cairo',
                      ),
                    );
                  }
                  return Column(
                    children: reviewers.map((doc) {
                      final d = doc.data();
                      final isSelf = doc.id == currentUid;
                      final grantedBy = (d['bookingFinanceGrantedBy'] ?? '—').toString();
                      return Container(
                        margin: const EdgeInsets.only(bottom: 8),
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                        decoration: BoxDecoration(
                          color: BookingAdminTheme.surfaceSecondary(context),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    '${d['name'] ?? d['email'] ?? doc.id}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: BookingAdminTheme.text(context),
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.bold,
                                      fontFamily: 'Cairo',
                                    ),
                                  ),
                                  Text(
                                    '${d['phone'] ?? d['email'] ?? doc.id} · بواسطة: $grantedBy',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: BookingAdminTheme.textMute(context),
                                      fontSize: 11,
                                      fontFamily: 'Cairo',
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            if (!isSelf)
                              TextButton(
                                onPressed: () => _toggleFinanceReviewer(doc.id, false),
                                child: const Text(
                                  'إلغاء التعيين',
                                  style: TextStyle(
                                    color: Color(0xFFEF4444),
                                    fontFamily: 'Cairo',
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      );
                    }).toList(),
                  );
                },
              ),
              const SizedBox(height: 6),
              StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
                stream: FirebaseFirestore.instance
                    .collection('booking_finance_audit')
                    .orderBy('createdAt', descending: true)
                    .limit(5)
                    .snapshots(),
                builder: (context, auditSnap) {
                  final logs = auditSnap.data?.docs ?? const [];
                  if (logs.isEmpty) return const SizedBox.shrink();
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'آخر تعديلات دور المراجع المالي:',
                        style: TextStyle(
                          color: BookingAdminTheme.textMute(context),
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                          fontFamily: 'Cairo',
                        ),
                      ),
                      const SizedBox(height: 4),
                      ...logs.map((l) {
                        final ld = l.data();
                        final action = ld['after'] == true ? 'تعيين' : 'إلغاء';
                        return Text(
                          '• $action للمستخدم ${ld['targetUid'] ?? '—'} بواسطة ${ld['actorUid'] ?? '—'}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: BookingAdminTheme.textMute(context),
                            fontSize: 11,
                            fontFamily: 'Cairo',
                          ),
                        );
                      }),
                    ],
                  );
                },
              ),
            ],
          ),
        );
      },
    );
  }

  Future<void> _toggleFinanceReviewer(String targetUid, bool enabled) async {
    try {
      await FirebaseFunctions.instance
          .httpsCallable('setBookingPaymentReviewer')
          .call({
        'userId': targetUid,
        'enabled': enabled,
      });
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            enabled ? 'تم تعيين المراجع المالي بنجاح' : 'تم إلغاء تعيين المراجع المالي بنجاح',
            style: const TextStyle(fontFamily: 'Cairo'),
          ),
        ),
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
    }
  }

  Future<void> _openAssignReviewerDialog(String currentUid) async {
    final queryCtrl = TextEditingController();
    String? errorMsg;
    bool busy = false;
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => Directionality(
          textDirection: TextDirection.rtl,
          child: AlertDialog(
            backgroundColor: BookingAdminTheme.surface(context),
            title: const Text(
              'تعيين مراجع مالي موجود',
              style: TextStyle(fontFamily: 'Cairo', fontWeight: FontWeight.bold, fontSize: 15),
            ),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'أدخل معرّف المستخدم (UID) أو رقم الهاتف أو البريد الإلكتروني لحساب موجود مسبقاً (دون إنشاء UID جديد):',
                  style: TextStyle(fontFamily: 'Cairo', fontSize: 12, color: BookingAdminTheme.textMute(context)),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: queryCtrl,
                  decoration: const InputDecoration(
                    hintText: 'UID أو البريد أو رقم الهاتف...',
                  ),
                ),
                if (errorMsg != null) ...[
                  const SizedBox(height: 8),
                  Text(errorMsg!, style: const TextStyle(fontFamily: 'Cairo', fontSize: 11.5, color: Color(0xFFEF4444))),
                ],
              ],
            ),
            actions: [
              TextButton(onPressed: busy ? null : () => Navigator.pop(ctx), child: const Text('إلغاء')),
              ElevatedButton(
                onPressed: busy
                    ? null
                    : () async {
                        final raw = queryCtrl.text.trim();
                        if (raw.isEmpty) return;
                        setDlg(() {
                          busy = true;
                          errorMsg = null;
                        });
                        try {
                          String? foundUid;
                          final direct = await FirebaseFirestore.instance.collection('users').doc(raw).get();
                          if (direct.exists) {
                            foundUid = direct.id;
                          } else {
                            final byEmail = await FirebaseFirestore.instance
                                .collection('users')
                                .where('email', isEqualTo: raw.toLowerCase())
                                .limit(1)
                                .get();
                            if (byEmail.docs.isNotEmpty) {
                              foundUid = byEmail.docs.first.id;
                            } else {
                              final byPhone = await FirebaseFirestore.instance
                                  .collection('users')
                                  .where('phone', isEqualTo: raw)
                                  .limit(1)
                                  .get();
                              if (byPhone.docs.isNotEmpty) foundUid = byPhone.docs.first.id;
                            }
                          }
                          if (foundUid == null) {
                            setDlg(() {
                              busy = false;
                              errorMsg = 'لم يتم العثور على مستخدم مطابق.';
                            });
                            return;
                          }
                          if (foundUid == currentUid) {
                            setDlg(() {
                              busy = false;
                              errorMsg = 'لا يمكنك تعيين نفسك مراجعاً مالياً.';
                            });
                            return;
                          }
                          await FirebaseFunctions.instance
                              .httpsCallable('setBookingPaymentReviewer')
                              .call({
                            'userId': foundUid,
                            'enabled': true,
                          });
                          if (ctx.mounted) Navigator.pop(ctx);
                          if (mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text('تم تعيين المراجع المالي بنجاح', style: TextStyle(fontFamily: 'Cairo')),
                              ),
                            );
                          }
                        } catch (e) {
                          setDlg(() {
                            busy = false;
                            errorMsg = bookingActionErrorMessage(e);
                          });
                        }
                      },
                child: const Text('تعيين'),
              ),
            ],
          ),
        ),
      ),
    );
    queryCtrl.dispose();
  }

  Widget _permItem(String label, bool granted) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 12),
      decoration: BoxDecoration(
        color: BookingAdminTheme.surfaceSecondary(context),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: granted
              ? const Color(0xFF22C55E).withValues(alpha: 0.3)
              : BookingAdminTheme.border(context),
        ),
      ),
      child: Row(
        children: [
          Icon(
            granted ? Icons.check_circle_outline : Icons.cancel_outlined,
            size: 16,
            color: granted ? const Color(0xFF4ADE80) : const Color(0xFFFCA5A5),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              label,
              softWrap: true,
              style: TextStyle(
                color: granted
                    ? BookingAdminTheme.text(context)
                    : BookingAdminTheme.textMute(context),
                fontSize: 12,
                fontWeight: granted ? FontWeight.w600 : FontWeight.normal,
                fontFamily: 'Cairo',
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSecurityGuardsCard() {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BookingAdminTheme.cardDecoration(context: context),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.shield_outlined,
                size: 18,
                color: BookingAdminTheme.icon(context),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'الضوابط الأمنية المحققة على مستوى الخادم وقواعد البيانات:',
                  style: TextStyle(
                    color: BookingAdminTheme.text(context),
                    fontSize: 13,
                    fontWeight: FontWeight.bold,
                    fontFamily: 'Cairo',
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            '• منع المالك من اعتماد مكانه أو تعديل بيانات أماكن الآخرين (فحص إلزامي بالخادم).\n'
            '• منع نشر أي مكان للعامة قبل موافقة الإدارة وتوثيق الملكية الرسمية.\n'
            '• اعتماد ومراجعة الإيصالات المالية مقصورة على المديرين والمراجعين الماليين فقط.\n'
            '• تسجيل كل عملية إدارية بتوقيع زمني وUID الفاعل في مجموعات التدقيق المحمية.',
            style: TextStyle(
              color: BookingAdminTheme.textMute(context),
              fontSize: 12,
              height: 1.6,
              fontFamily: 'Cairo',
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAuditLogsList() {
    final actionAuditStream =
        widget.auditStream ??
        (Firebase.apps.isEmpty
            ? const Stream<QuerySnapshot<Map<String, dynamic>>>.empty()
            : FirebaseFirestore.instance
                  .collection('booking_action_audit')
                  .limit(30)
                  .snapshots());

    final venueAuditStream = widget.auditStream != null || Firebase.apps.isEmpty
        ? const Stream<QuerySnapshot<Map<String, dynamic>>>.empty()
        : FirebaseFirestore.instance
              .collection('booking_venue_audit')
              .limit(30)
              .snapshots();

    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: actionAuditStream,
      builder: (context, actionSnap) {
        return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
          stream: venueAuditStream,
          builder: (context, venueSnap) {
            final actionDocs =
                actionSnap.data?.docs.map((d) {
                  final map = d.data();
                  map['_type'] = 'action';
                  map['_id'] = d.id;
                  return map;
                }).toList() ??
                [];

            final venueDocs =
                venueSnap.data?.docs.map((d) {
                  final map = d.data();
                  map['_type'] = 'venue';
                  map['_id'] = d.id;
                  return map;
                }).toList() ??
                [];

            final allLogs = [...actionDocs, ...venueDocs];

            final filteredLogs = allLogs.where((log) {
              final type = log['_type'] as String;
              final action = (log['action'] ?? '').toString().toLowerCase();

              if (_auditType == 'venues') {
                if (!(type == 'venue' || action.contains('venue'))) return false;
              } else if (_auditType == 'bookings') {
                if (!(type == 'action' && !action.contains('payment') && !action.contains('refund') && !action.contains('settle'))) return false;
              } else if (_auditType == 'payments') {
                if (!(action.contains('payment') || action.contains('deposit') || action.contains('refund') || action.contains('settle'))) return false;
              }

              if (_searchQuery.trim().isNotEmpty) {
                final q = _searchQuery.trim().toLowerCase();
                final targetId = (log['bookingId'] ?? log['venueId'] ?? log['_id'] ?? '').toString().toLowerCase();
                final actor = (log['actorUid'] ?? log['adminUid'] ?? log['adminEmail'] ?? '').toString().toLowerCase();
                final reason = (log['reason'] ?? '').toString().toLowerCase();
                final actionName = _actionLabel(log['action']).toLowerCase();
                if (!targetId.contains(q) && !actor.contains(q) && !reason.contains(q) && !actionName.contains(q)) {
                  return false;
                }
              }

              return true;
            }).toList();

            if (filteredLogs.isEmpty) {
              return BookingAdminEmptyState(
                icon: Icons.history_edu_outlined,
                title: 'سجل العمليات فارغ',
                description:
                    'لم تسجل أي عمليات إدارية تطابق الفلتر المختار حالياً.',
                actionLabel: _auditType != 'all' || _searchQuery.isNotEmpty ? 'عرض كل السجلات' : null,
                onAction: () {
                  _searchController.clear();
                  setState(() {
                    _auditType = 'all';
                    _searchQuery = '';
                  });
                },
              );
            }

            return Column(
              children: [
                for (final log in filteredLogs) ...[
                  InkWell(
                    onTap: () => _showLogDiffDetails(log),
                    borderRadius: BorderRadius.circular(12),
                    child: Container(
                      margin: const EdgeInsets.only(bottom: 10),
                      padding: const EdgeInsets.all(14),
                      decoration: BookingAdminTheme.cardDecoration(
                        context: context,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Container(
                                padding: const EdgeInsets.all(6),
                                decoration: BoxDecoration(
                                  color: BookingAdminTheme.surfaceSecondary(
                                    context,
                                  ),
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Icon(
                                  log['_type'] == 'venue'
                                      ? Icons.villa_outlined
                                      : Icons.bookmark_outline_rounded,
                                  size: 16,
                                  color: BookingAdminTheme.gold,
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  _actionLabel(log['action']),
                                  softWrap: true,
                                  style: TextStyle(
                                    color: BookingAdminTheme.text(context),
                                    fontSize: 13,
                                    fontWeight: FontWeight.bold,
                                    fontFamily: 'Cairo',
                                  ),
                                ),
                              ),
                              const Icon(
                                Icons.info_outline,
                                size: 16,
                                color: BookingAdminTheme.gold,
                              ),
                              const SizedBox(width: 4),
                              Text(
                                _formatTime(log['createdAt'] ?? log['timestamp']),
                                style: TextStyle(
                                  color: BookingAdminTheme.textMute(context),
                                  fontSize: 11,
                                  fontFamily: 'Cairo',
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Text(
                            'المعرف المستهدف: ${log['bookingId'] ?? log['venueId'] ?? log['_id'] ?? 'غير محدد'}',
                            style: TextStyle(
                              color: BookingAdminTheme.textMute(context),
                              fontSize: 11,
                              fontFamily: 'monospace',
                            ),
                          ),
                          if (log['adminUid'] != null ||
                              log['actorUid'] != null) ...[
                            const SizedBox(height: 2),
                            Text(
                              'المشرف الفاعل: ${log['adminEmail'] ?? log['adminUid'] ?? log['actorUid']}',
                              style: TextStyle(
                                color: BookingAdminTheme.textSub(context),
                                fontSize: 11,
                                fontFamily: 'Cairo',
                              ),
                            ),
                          ],
                          if (log['reason'] != null &&
                              log['reason'].toString().isNotEmpty) ...[
                            const SizedBox(height: 6),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 6,
                              ),
                              decoration: BoxDecoration(
                                color: BookingAdminTheme.surfaceSecondary(
                                  context,
                                ),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                'السبب المسجل: ${log['reason']}',
                                style: TextStyle(
                                  color: BookingAdminTheme.textSub(context),
                                  fontSize: 11,
                                  fontFamily: 'Cairo',
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ],
              ],
            );
          },
        );
      },
    );
  }

  void _showLogDiffDetails(Map<String, dynamic> log) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: BookingAdminTheme.surface(context),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: ListView(
            shrinkWrap: true,
            children: [
              Row(
                children: [
                  const Icon(Icons.history_edu, color: BookingAdminTheme.gold, size: 22),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'تفاصيل العملية: ${_actionLabel(log['action'])}',
                      style: TextStyle(
                        color: BookingAdminTheme.text(context),
                        fontSize: 15,
                        fontWeight: FontWeight.bold,
                        fontFamily: 'Cairo',
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Text(
                'المعرف المستهدف: ${log['bookingId'] ?? log['venueId'] ?? log['_id']}',
                style: TextStyle(color: BookingAdminTheme.textMute(context), fontSize: 12, fontFamily: 'monospace'),
              ),
              const SizedBox(height: 4),
              Text(
                'المشرف الفاعل: ${log['adminEmail'] ?? log['adminUid'] ?? log['actorUid']}',
                style: TextStyle(color: BookingAdminTheme.textSub(context), fontSize: 12, fontFamily: 'Cairo'),
              ),
              if (log['reason'] != null) ...[
                const SizedBox(height: 6),
                Text(
                  'السبب: ${log['reason']}',
                  style: TextStyle(color: BookingAdminTheme.text(context), fontSize: 12, fontFamily: 'Cairo'),
                ),
              ],
              const Divider(height: 24),
              if (log['before'] != null) ...[
                Text(
                  'الحالة قبل الإجراء (Before):',
                  style: TextStyle(color: Colors.redAccent.shade100, fontWeight: FontWeight.bold, fontSize: 13, fontFamily: 'Cairo'),
                ),
                const SizedBox(height: 6),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: BookingAdminTheme.surfaceSecondary(context),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    log['before'].toString(),
                    style: TextStyle(color: BookingAdminTheme.textMute(context), fontSize: 11, fontFamily: 'monospace'),
                  ),
                ),
                const SizedBox(height: 12),
              ],
              if (log['after'] != null) ...[
                Text(
                  'الحالة بعد الإجراء (After):',
                  style: TextStyle(color: Colors.greenAccent.shade400, fontWeight: FontWeight.bold, fontSize: 13, fontFamily: 'Cairo'),
                ),
                const SizedBox(height: 6),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: BookingAdminTheme.surfaceSecondary(context),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    log['after'].toString(),
                    style: TextStyle(color: BookingAdminTheme.text(context), fontSize: 11, fontFamily: 'monospace'),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  static String _actionLabel(dynamic act) {
    final a = (act ?? '').toString().toLowerCase();
    switch (a) {
      case 'approve':
        return 'الموافقة على طلب الحجز';
      case 'reject':
        return 'رفض طلب الحجز';
      case 'arrive':
        return 'تسجيل وصول الضيف (Check-in)';
      case 'complete':
        return 'إكمال الحجز وتسوية المدة';
      case 'cancel':
        return 'إلغاء الحجز من قبل الإدارة';
      case 'confirmpayment':
        return 'اعتماد الإيصال وتأكيد العربون';
      case 'rejectpayment':
        return 'رفض الإيصال المالي';
      case 'settlerefund':
        return 'تسوية استرداد المبلغ';
      case 'settleowner':
        return 'تسوية مستحقات المالك';
      case 'savebookingvenue':
        return 'حفظ وتحديث بيانات المكان';
      case 'approvevenue':
        return 'اعتماد المكان وتفعيل نشره سحابياً';
      case 'activatevenue':
        return 'تفعيل نشر المكان للجمهور';
      case 'deactivatevenue':
        return 'إيقاف نشر المكان مؤقتاً';
      case 'featurevenue':
        return 'تمييز المكان في البحث ⭐';
      case 'unfeaturevenue':
        return 'إلغاء تمييز المكان';
      case 'reschedule':
        return 'إعادة جدولة موعد الحجز';
      case 'adminnote':
        return 'إضافة ملاحظة إدارية داخلية';
      case 'reviewreport':
        return 'معالجة بلاغ إدارياً';
      case 'reviewmedia':
        return 'مراجعة وسائط المكان';
      case 'staff':
        return 'تعديل صلاحيات طاقم المكان';
      case 'qrcheckin':
        return 'تسجيل وصول برمز QR';
      case 'reviewbookingownershipproof':
        return 'مراجعة وتوثيق إثبات الملكية';
      default:
        return act?.toString() ?? 'إجراء إداري';
    }
  }

  static String _formatTime(dynamic val) {
    if (val == null) return 'غير محدد';
    DateTime? dt;
    if (val is Timestamp) dt = val.toDate();
    if (val is num) dt = DateTime.fromMillisecondsSinceEpoch(val.toInt());
    if (val is String) dt = DateTime.tryParse(val);
    if (dt == null) return val.toString();
    return '${dt.month}/${dt.day} ${dt.hour}:${dt.minute.toString().padLeft(2, '0')}';
  }
}
