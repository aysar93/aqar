import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import '../booking_admin_theme.dart';
import '../../booking_screen.dart' show bookingCall;
import '../../booking_widgets.dart' show BookingMediaGallery, isBookingVideoPath;

const Set<String> kBookingMediaPendingStatuses = {
  'pending',
  'under_review',
  'review',
  'مراجعة الادارة',
  'مراجعة الإدارة',
};

bool isBookingMediaPendingStatus(dynamic status) {
  final normalized = (status ?? '').toString().trim();
  return kBookingMediaPendingStatuses.contains(normalized) ||
      kBookingMediaPendingStatuses.contains(normalized.toLowerCase());
}

bool isVenueMediaReviewItem(Map<String, dynamic> item) {
  final kind = (item['kind'] ?? '').toString().trim().toLowerCase();
  return kind != 'banner';
}

String formatBookingMediaReviewError(Object error) {
  if (error is FirebaseFunctionsException) {
    final msg = (error.message ?? '').trim();
    if (msg.isNotEmpty) return msg;
    switch (error.code) {
      case 'unauthenticated':
        return 'يرجى تسجيل الدخول بحساب إداري مخول.';
      case 'permission-denied':
        return 'صلاحية الإدارة مطلوبة لتنفيذ هذا القرار.';
      case 'unavailable':
      case 'deadline-exceeded':
        return 'تعذر الاتصال بالخادم، يرجى المحاولة مرة أخرى.';
      default:
        return 'تعذر تنفيذ القرار في الوقت الحالي.';
    }
  }
  if (error is FirebaseException) {
    final msg = (error.message ?? '').trim();
    if (msg.isNotEmpty && !msg.startsWith('[')) return msg;
    if (error.code == 'permission-denied') {
      return 'صلاحية الإدارة مطلوبة للوصول إلى هذا الطلب.';
    }
    return 'تعذر الاتصال بخدمة البيانات، يرجى المحاولة لاحقاً.';
  }
  final raw = error.toString().trim();
  final stripped = raw
      .replaceFirst(RegExp(r'^\[[a-zA-Z0-9_\-/]+\]\s*'), '')
      .replaceFirst(RegExp(r'^Exception:\s*'), '')
      .trim();
  if (stripped.isEmpty ||
      stripped.contains('FirebaseFunctionsException') ||
      stripped.contains('PlatformException')) {
    return 'تعذر تنفيذ القرار، يرجى المحاولة مرة أخرى.';
  }
  return stripped;
}

class BookingAdminMediaReviewsTab extends StatefulWidget {
  final Stream<QuerySnapshot<Map<String, dynamic>>>? reviewsStream;
  final Stream<QuerySnapshot<Map<String, dynamic>>>? venuesStream;
  final List<Map<String, dynamic>>? testReviews;
  final Map<String, Map<String, dynamic>>? testVenuesById;
  final Future<dynamic> Function(String name, Map<String, dynamic> data)?
      callHook;

  const BookingAdminMediaReviewsTab({
    super.key,
    this.reviewsStream,
    this.venuesStream,
    this.testReviews,
    this.testVenuesById,
    this.callHook,
  });

  @override
  State<BookingAdminMediaReviewsTab> createState() =>
      _BookingAdminMediaReviewsTabState();
}

class _BookingAdminMediaReviewsTabState
    extends State<BookingAdminMediaReviewsTab>
    with AutomaticKeepAliveClientMixin {
  String _filter = 'pending'; // pending | history
  final Set<String> _busyIds = <String>{};

  @override
  bool get wantKeepAlive => true;

  Future<dynamic> _invoke(String name, Map<String, dynamic> data) {
    if (widget.callHook != null) return widget.callHook!(name, data);
    return bookingCall(name, data);
  }

  Future<void> _handleDecision(
    Map<String, dynamic> item, {
    required bool approved,
  }) async {
    final mediaId = (item['_id'] ?? '').toString().trim();
    if (mediaId.isEmpty || _busyIds.contains(mediaId)) return;

    String reason = '';
    if (!approved) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dCtx) => Directionality(
          textDirection: TextDirection.rtl,
          child: AlertDialog(
            title: const Text(
              'رفض تعديل الوسائط',
              style: TextStyle(fontFamily: 'Cairo', fontWeight: FontWeight.bold),
            ),
            content: TextField(
              maxLines: 3,
              onChanged: (v) => reason = v.trim(),
              decoration: const InputDecoration(
                labelText: 'سبب الرفض (يظهر لصاحب المكان)',
                hintText: 'مثال: الصورة غير واضحة أو لا تطابق المكان',
                border: OutlineInputBorder(),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dCtx, false),
                child: const Text('إلغاء', style: TextStyle(fontFamily: 'Cairo')),
              ),
              FilledButton(
                style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFFDC2626)),
                onPressed: () => Navigator.pop(dCtx, true),
                child: const Text('تأكيد الرفض',
                    style: TextStyle(fontFamily: 'Cairo')),
              ),
            ],
          ),
        ),
      );
      if (confirmed != true) return;
    }

    setState(() => _busyIds.add(mediaId));
    try {
      final fnName = [2, 3].contains(item['schemaVersion'])
          ? 'reviewBookingExternalMedia'
          : 'reviewBookingMedia';
      await _invoke(fnName, {
        'mediaId': mediaId,
        'approved': approved,
        if (!approved && reason.isNotEmpty) 'reason': reason,
      });
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              approved
                  ? 'تمت الموافقة على التعديلات ونشر الوسائط بنجاح.'
                  : 'تم رفض التعديلات وإشعار صاحب المكان.',
              style: const TextStyle(fontFamily: 'Cairo'),
            ),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        final friendlyError = formatBookingMediaReviewError(e);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: const Color(0xFFDC2626),
            content: Text(
              'تعذر تنفيذ القرار: $friendlyError',
              style: const TextStyle(fontFamily: 'Cairo'),
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busyIds.remove(mediaId));
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    if (widget.testReviews != null) {
      return _buildContent(
        context,
        widget.testReviews!,
        widget.testVenuesById ?? const {},
      );
    }

    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: widget.venuesStream ??
          FirebaseFirestore.instance.collection('booking_venues').snapshots(),
      builder: (context, venuesSnap) {
        final venuesById = <String, Map<String, dynamic>>{};
        for (final doc in venuesSnap.data?.docs ?? const []) {
          venuesById[doc.id] = doc.data();
        }
        return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
          stream: widget.reviewsStream ??
              FirebaseFirestore.instance
                  .collection('booking_media_reviews')
                  .snapshots(includeMetadataChanges: true),
          builder: (context, reviewsSnap) {
            if (reviewsSnap.hasError) {
              return Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text(
                    'تعذر تحميل طلبات الوسائط: ${formatBookingMediaReviewError(reviewsSnap.error!)}',
                    style: const TextStyle(fontFamily: 'Cairo'),
                  ),
                ),
              );
            }
            if (!reviewsSnap.hasData) {
              return const Center(
                child: CircularProgressIndicator(color: BookingAdminTheme.gold),
              );
            }
            final items = reviewsSnap.data!.docs.map((d) {
              final map = Map<String, dynamic>.from(d.data());
              map['_id'] = d.id;
              return map;
            }).toList();
            return _buildContent(context, items, venuesById);
          },
        );
      },
    );
  }

  Widget _buildContent(
    BuildContext context,
    List<Map<String, dynamic>> allReviews,
    Map<String, Map<String, dynamic>> venuesById,
  ) {
    final dark = BookingAdminTheme.isDark(context);

    final venueReviews = allReviews.where(isVenueMediaReviewItem).toList();
    final pending = venueReviews
        .where((r) => isBookingMediaPendingStatus(r['status']))
        .toList();
    final history = venueReviews.where((r) {
      final st = (r['status'] ?? '').toString().trim().toLowerCase();
      final dec = (r['reviewDecision'] ?? '').toString().trim().toLowerCase();
      return st == 'approved' ||
          st == 'rejected' ||
          dec == 'approved' ||
          dec == 'rejected';
    }).toList();

    final visible = _filter == 'pending' ? pending : history;

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          child: Row(
            children: [
              ChoiceChip(
                label: Text(
                  'بانتظار المراجعة (${pending.length})',
                  style: const TextStyle(fontFamily: 'Cairo'),
                ),
                selected: _filter == 'pending',
                selectedColor: BookingAdminTheme.gold.withValues(alpha: 0.25),
                onSelected: (_) => setState(() => _filter = 'pending'),
              ),
              const SizedBox(width: 8),
              ChoiceChip(
                label: Text(
                  'سجل المراجعات (${history.length})',
                  style: const TextStyle(fontFamily: 'Cairo'),
                ),
                selected: _filter == 'history',
                selectedColor: BookingAdminTheme.gold.withValues(alpha: 0.25),
                onSelected: (_) => setState(() => _filter = 'history'),
              ),
            ],
          ),
        ),
        Expanded(
          child: visible.isEmpty
              ? Center(
                  child: Text(
                    _filter == 'pending'
                        ? 'لا توجد طلبات تعديل وسائط معلقة حالياً.'
                        : 'سجل مراجعات الوسائط فارغ حالياً.',
                    style: TextStyle(
                      fontFamily: 'Cairo',
                      color: dark
                          ? BookingAdminTheme.textMuted
                          : const Color(0xFF64748B),
                    ),
                  ),
                )
              : ListView.separated(
                  padding: const EdgeInsets.all(16),
                  itemCount: visible.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 12),
                  itemBuilder: (context, index) => _buildReviewCard(
                    context,
                    visible[index],
                    venuesById,
                    dark,
                  ),
                ),
        ),
      ],
    );
  }

  Widget _buildReviewCard(
    BuildContext context,
    Map<String, dynamic> item,
    Map<String, Map<String, dynamic>> venuesById,
    bool dark,
  ) {
    final mediaId = (item['_id'] ?? '').toString();
    final venueId = (item['venueId'] ?? '').toString();
    final venue = venuesById[venueId];
    final venueName = (venue?['name'] ?? 'مكان #$venueId').toString();
    final ownerName = (venue?['ownerName'] ??
            item['ownerName'] ??
            item['ownerUid'] ??
            item['ownerId'] ??
            'غير معروف')
        .toString();
    final path = (item['path'] ?? '').toString();
    final typeStr = (item['type'] ?? '').toString().toLowerCase();
    final isVideo = typeStr.contains('video') || isBookingVideoPath(path);
    final isPending = isBookingMediaPendingStatus(item['status']);
    final decision = (item['reviewDecision'] ?? item['status'] ?? '')
        .toString()
        .toLowerCase();
    final isApproved = decision == 'approved';
    final rejectionReason = (item['rejectionReason'] ?? '').toString().trim();
    final isBusy = _busyIds.contains(mediaId);

    String dateLabel = '—';
    final created = item['createdAt'];
    if (created is Timestamp) {
      final dt = created.toDate();
      dateLabel =
          '${dt.year}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')} ${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
    } else if (created is String && created.isNotEmpty) {
      dateLabel = created;
    }

    return Card(
      color: dark ? BookingAdminTheme.surfaceCard : Colors.white,
      elevation: 1.5,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(
          color: BookingAdminTheme.gold.withValues(alpha: 0.3),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  isVideo ? Icons.videocam_rounded : Icons.photo_library_rounded,
                  color: BookingAdminTheme.gold,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    venueName,
                    style: const TextStyle(
                      fontFamily: 'Cairo',
                      fontWeight: FontWeight.bold,
                      fontSize: 15,
                    ),
                  ),
                ),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: isPending
                        ? const Color(0xFFF59E0B).withValues(alpha: 0.16)
                        : isApproved
                            ? const Color(0xFF10B981).withValues(alpha: 0.16)
                            : const Color(0xFFEF4444).withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    isPending
                        ? 'بانتظار مراجعة الإدارة'
                        : isApproved
                            ? 'تمت الموافقة'
                            : 'مرفوض',
                    style: TextStyle(
                      fontFamily: 'Cairo',
                      fontSize: 11.5,
                      fontWeight: FontWeight.bold,
                      color: isPending
                          ? const Color(0xFFB45309)
                          : isApproved
                              ? const Color(0xFF047857)
                              : const Color(0xFFB91C1C),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 12,
              runSpacing: 4,
              children: [
                Text('معرّف المكان: $venueId',
                    style: const TextStyle(fontFamily: 'Cairo', fontSize: 12)),
                Text('المالك: $ownerName',
                    style: const TextStyle(fontFamily: 'Cairo', fontSize: 12)),
                Text('التاريخ: $dateLabel',
                    style: const TextStyle(fontFamily: 'Cairo', fontSize: 12)),
                Text(
                  isVideo ? 'فيديوهات جديدة: 1 | صور: 0' : 'صور جديدة: 1 | فيديو: 0',
                  style: const TextStyle(
                    fontFamily: 'Cairo',
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
            if (path.isNotEmpty) ...[
              const SizedBox(height: 10),
              BookingMediaGallery(paths: [path]),
            ],
            if (!isPending && !isApproved && rejectionReason.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(
                'سبب الرفض: $rejectionReason',
                style: const TextStyle(
                  fontFamily: 'Cairo',
                  fontSize: 12.5,
                  color: Color(0xFFB91C1C),
                ),
              ),
            ],
            if (isPending) ...[
              Builder(builder: (context) {
                final currentUid = Firebase.apps.isNotEmpty
                    ? FirebaseAuth.instance.currentUser?.uid
                    : null;
                final mediaOwnerUid =
                    (item['ownerUid'] ?? item['ownerId'] ?? '')
                        .toString()
                        .trim();
                final isSelfOwned = currentUid != null &&
                    mediaOwnerUid.isNotEmpty &&
                    currentUid == mediaOwnerUid;
                if (!isSelfOwned) return const SizedBox.shrink();
                return Container(
                  margin: const EdgeInsets.only(top: 10),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFEF3C7),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: const Color(0xFFF59E0B)),
                  ),
                  child: const Row(
                    children: [
                      Icon(Icons.info_outline,
                          size: 16, color: Color(0xFFB45309)),
                      SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'مراجعة إدارية مستقلة مطلوبة: لا يمكن لصاحب المكان اعتماد وسائطه بنفسه، يلزم مسؤول إداري آخر.',
                          style: TextStyle(
                            fontFamily: 'Cairo',
                            fontSize: 11.5,
                            color: Color(0xFF92400E),
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              }),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: const Color(0xFF0F172A),
                      ),
                      onPressed: isBusy
                          ? null
                          : () => _handleDecision(item, approved: true),
                      icon: const Icon(Icons.check_circle_outline, size: 18),
                      label: const Text(
                        'موافقة على التعديلات',
                        style: TextStyle(fontFamily: 'Cairo'),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: const Color(0xFFDC2626),
                        side: const BorderSide(color: Color(0xFFDC2626)),
                      ),
                      onPressed: isBusy
                          ? null
                          : () => _handleDecision(item, approved: false),
                      icon: const Icon(Icons.cancel_outlined, size: 18),
                      label: const Text(
                        'رفض التعديلات',
                        style: TextStyle(fontFamily: 'Cairo'),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}
