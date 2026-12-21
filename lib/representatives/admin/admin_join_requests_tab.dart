import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/material.dart';

import '../models/representative_models.dart';
import '../services/representative_service.dart';
import '../widgets/rep_ui_kit.dart';

/// Admin tab: "طلبات الانضمام" — reviews user applications submitted via
/// `RepresentativeJoinRequestScreen` (from promotional campaigns or direct entry)
/// and promotes approved applicants through the existing `promoteUserToRepresentative`
/// Cloud Function without duplicating representative creation logic.
class AdminJoinRequestsTab extends StatefulWidget {
  const AdminJoinRequestsTab({
    super.key,
    required this.service,
  });

  final RepresentativeService service;

  @override
  State<AdminJoinRequestsTab> createState() => _AdminJoinRequestsTabState();
}

class _AdminJoinRequestsTabState extends State<AdminJoinRequestsTab> {
  String _statusFilter = 'pending';
  String? _busyUid;

  static const Map<String, String> _cityToAreaId = {
    'الرمادي': 'ramadi',
    'الفلوجة': 'fallujah',
    'هيت': 'hit',
    'حديثة': 'haditha',
    'الحبانية': 'habbaniyah',
    'الخالدية': 'khaldiyah',
  };

  Future<void> _approveApplicant(
    String uid,
    Map<String, dynamic> data,
  ) async {
    if (_busyUid != null) return;
    setState(() => _busyUid = uid);
    try {
      final rawCity = (data['city'] ?? '').toString().trim();
      final mappedArea = _cityToAreaId[rawCity] ?? rawCity;
      final notes = (data['experienceNotes'] ?? '').toString().trim();
      bool serverUpdatedApp = true;
      try {
        await widget.service.promoteUserToRepresentative(
          userId: uid,
          assignedAreas: [if (mappedArea.isNotEmpty) mappedArea],
          notes: notes,
          fromJoinRequest: true,
        );
      } on FirebaseFunctionsException catch (fe) {
        // Recover cleanly ONLY if a previous partial approval already promoted this UID.
        final msg = (fe.message ?? '').toString();
        final alreadyActive = fe.code == 'failed-precondition' &&
            (msg.contains('مندوب نشط بالفعل') ||
                msg.contains('مفعّل كمندوب بالفعل'));
        if (!alreadyActive) rethrow;
        serverUpdatedApp = false;
      }
      if (!serverUpdatedApp) {
        await FirebaseFirestore.instance
            .collection('representative_applications')
            .doc(uid)
            .update({
          'status': 'approved',
          'reviewedAt': FieldValue.serverTimestamp(),
          'updatedAt': FieldValue.serverTimestamp(),
        });
      }
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          backgroundColor: Color(0xFF16A34A),
          content: Text(
            'تمت الموافقة وترقية المتقدم إلى مندوب بنجاح.',
            style: TextStyle(fontFamily: 'Cairo'),
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: const Color(0xFFDC2626),
          content: Text(
            'تعذّرت الموافقة على الطلب: $e',
            style: const TextStyle(fontFamily: 'Cairo'),
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _busyUid = null);
    }
  }

  Future<void> _rejectApplicant(String uid) async {
    if (_busyUid != null) return;
    final reasonCtrl = TextEditingController();
    String reason = '';
    final confirmed = await showRepDialog<bool>(
      context: context,
      controllers: [reasonCtrl],
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: const Text(
            'رفض طلب الانضمام',
            style: TextStyle(fontFamily: 'Cairo', fontWeight: FontWeight.w800),
          ),
          content: TextField(
            controller: reasonCtrl,
            maxLines: 2,
            maxLength: 500,
            decoration: const InputDecoration(
              labelText: 'سبب الرفض (اختياري)',
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('إلغاء', style: TextStyle(fontFamily: 'Cairo')),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFFDC2626),
                foregroundColor: Colors.white,
              ),
              onPressed: () {
                reason = reasonCtrl.text.trim();
                Navigator.pop(ctx, true);
              },
              child: const Text('تأكيد الرفض',
                  style: TextStyle(fontFamily: 'Cairo')),
            ),
          ],
        ),
      ),
    );
    if (confirmed != true) return;

    setState(() => _busyUid = uid);
    try {
      await widget.service.rejectJoinApplication(
        userId: uid,
        reason: reason,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'تم رفض طلب الانضمام وتسجيله في سجل التدقيق.',
            style: TextStyle(fontFamily: 'Cairo'),
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: const Color(0xFFDC2626),
          content: Text(
            'تعذّر تحديث الطلب: $e',
            style: const TextStyle(fontFamily: 'Cairo'),
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _busyUid = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = RepPalette.of(context);
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 6),
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                _filterChip('pending', 'قيد المراجعة'),
                const SizedBox(width: 8),
                _filterChip('approved', 'المقبولة'),
                const SizedBox(width: 8),
                _filterChip('rejected', 'المرفوضة'),
                const SizedBox(width: 8),
                _filterChip('all', 'الكل'),
              ],
            ),
          ),
        ),
        Expanded(
          child: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
            stream: FirebaseFirestore.instance
                .collection('representative_applications')
                .snapshots(),
            builder: (context, snapshot) {
              if (snapshot.connectionState == ConnectionState.waiting &&
                  !snapshot.hasData) {
                return const Center(child: CircularProgressIndicator());
              }
              if (snapshot.hasError) {
                return const Center(
                  child: Text(
                    'تعذر تحميل طلبات الانضمام حالياً.',
                    style: TextStyle(
                      fontFamily: 'Cairo',
                      fontWeight: FontWeight.w700,
                      color: Color(0xFFDC2626),
                    ),
                  ),
                );
              }
              final docs = (snapshot.data?.docs ?? []).where((d) {
                if (_statusFilter == 'all') return true;
                return (d.data()['status'] ?? 'pending').toString() ==
                    _statusFilter;
              }).toList()
                ..sort((a, b) {
                  DateTime? parseTs(Map<String, dynamic> m) {
                    final raw = m['createdAt'] ?? m['updatedAt'];
                    if (raw is Timestamp) return raw.toDate();
                    return null;
                  }

                  final ta = parseTs(a.data());
                  final tb = parseTs(b.data());
                  if (ta == null && tb == null) return 0;
                  if (ta == null) return 1;
                  if (tb == null) return -1;
                  return tb.compareTo(ta);
                });

              if (docs.isEmpty) {
                return Center(
                  child: Text(
                    'لا توجد طلبات انضمام في هذا التصنيف حالياً.',
                    style: TextStyle(
                      fontFamily: 'Cairo',
                      color: p.textSecondary,
                    ),
                  ),
                );
              }

              return ListView.builder(
                padding: const EdgeInsets.all(14),
                itemCount: docs.length,
                itemBuilder: (_, i) {
                  final doc = docs[i];
                  final data = doc.data();
                  final status = (data['status'] ?? 'pending').toString();
                  final isBusy = _busyUid == doc.id;
                  return RepCard(
                    margin: const EdgeInsets.only(bottom: 12),
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Expanded(
                              child: Text(
                                (data['fullName'] ?? 'متقدم جديد').toString(),
                                style: TextStyle(
                                  fontFamily: 'Cairo',
                                  fontWeight: FontWeight.w800,
                                  fontSize: 15,
                                  color: p.textPrimary,
                                ),
                              ),
                            ),
                            _statusPill(status),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text(
                          'الهاتف: ${(data['phone'] ?? '—')} • المنطقة: ${(data['city'] ?? '—')}',
                          style: TextStyle(
                            fontFamily: 'Cairo',
                            fontSize: 12.5,
                            color: p.textSecondary,
                          ),
                        ),
                        if (data['createdAt'] is Timestamp) ...[
                          const SizedBox(height: 4),
                          Builder(builder: (_) {
                            final dt = (data['createdAt'] as Timestamp).toDate();
                            final dStr =
                                '${dt.year}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')}';
                            return Text(
                              'تاريخ التقديم: $dStr',
                              style: TextStyle(
                                fontFamily: 'Cairo',
                                fontSize: 11.5,
                                color: p.textMuted,
                              ),
                            );
                          }),
                        ],
                        if (status == 'rejected' &&
                            (data['rejectionReason'] ?? '')
                                .toString()
                                .trim()
                                .isNotEmpty) ...[
                          const SizedBox(height: 6),
                          Text(
                            'سبب الرفض: ${(data['rejectionReason'] ?? '').toString().trim()}',
                            style: const TextStyle(
                              fontFamily: 'Cairo',
                              fontSize: 12,
                              color: Color(0xFFDC2626),
                            ),
                          ),
                        ],
                        if ((data['experienceNotes'] ?? '')
                            .toString()
                            .trim()
                            .isNotEmpty) ...[
                          const SizedBox(height: 6),
                          Text(
                            (data['experienceNotes'] ?? '').toString(),
                            style: TextStyle(
                              fontFamily: 'Cairo',
                              fontSize: 12.5,
                              color: p.textPrimary,
                            ),
                          ),
                        ],
                        if (status == 'pending') ...[
                          const SizedBox(height: 12),
                          Row(
                            children: [
                              Expanded(
                                child: ElevatedButton.icon(
                                  onPressed: isBusy
                                      ? null
                                      : () => _approveApplicant(doc.id, data),
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: const Color(0xFF16A34A),
                                    foregroundColor: Colors.white,
                                  ),
                                  icon: const Icon(Icons.check_rounded, size: 18),
                                  label: Text(
                                    isBusy ? 'جارٍ الترقية...' : 'موافقة وترقية',
                                    style: const TextStyle(
                                      fontFamily: 'Cairo',
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              OutlinedButton.icon(
                                onPressed: isBusy
                                    ? null
                                    : () => _rejectApplicant(doc.id),
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: const Color(0xFFDC2626),
                                ),
                                icon: const Icon(Icons.close_rounded, size: 18),
                                label: const Text(
                                  'رفض',
                                  style: TextStyle(
                                    fontFamily: 'Cairo',
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ],
                    ),
                  );
                },
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _filterChip(String value, String label) {
    final selected = _statusFilter == value;
    return ChoiceChip(
      selected: selected,
      selectedColor: RepBrandColors.gold,
      label: Text(
        label,
        style: TextStyle(
          fontFamily: 'Cairo',
          fontSize: 12,
          fontWeight: FontWeight.w700,
          color: selected ? RepBrandColors.navy : null,
        ),
      ),
      onSelected: (_) => setState(() => _statusFilter = value),
    );
  }

  Widget _statusPill(String status) {
    final p = RepPalette.of(context);
    final (label, color) = switch (status) {
      'approved' => ('مقبول', const Color(0xFF16A34A)),
      'rejected' => ('مرفوض', const Color(0xFFDC2626)),
      _ => ('قيد المراجعة', p.goldText),
    };
    return RepStatusBadge(label: label, color: color);
  }
}
