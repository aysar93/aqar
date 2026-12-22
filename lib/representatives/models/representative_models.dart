import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

/// Shared brand palette matching Aqarat Al-Anbar AppTheme.
class RepBrandColors {
  static const Color navy = Color(0xFF0F172A);
  static const Color cardDark = Color(0xFF1E293B);
  static const Color gold = Color(0xFFC5A16B);
  static const Color goldLight = Color(0xFFD8BD95);
  static const Color pearl = Color(0xFFF8FAFC);
  static const Color slate = Color(0xFF475569);
  static const Color borderLight = Color(0xFFE2E8F0);
  static const Color success = Color(0xFF16A34A);
  static const Color warning = Color(0xFFD97706);
  static const Color danger = Color(0xFFDC2626);
  static const Color info = Color(0xFF0284C7);
}

DateTime? parseRepDate(dynamic value) {
  if (value == null) return null;
  if (value is Timestamp) return value.toDate();
  if (value is DateTime) return value;
  if (value is int) {
    if (value <= 0) return null;
    return DateTime.fromMillisecondsSinceEpoch(value);
  }
  if (value is num) {
    if (!value.isFinite || value <= 0) return null;
    return DateTime.fromMillisecondsSinceEpoch(value.toInt());
  }
  if (value is String) {
    final s = value.trim();
    if (s.isEmpty) return null;
    final asInt = int.tryParse(s);
    if (asInt != null && asInt > 0) {
      return DateTime.fromMillisecondsSinceEpoch(asInt);
    }
    return DateTime.tryParse(s);
  }
  if (value is Map) {
    final sec = value['_seconds'] ?? value['seconds'];
    if (sec is num && sec.isFinite && sec > 0) {
      final nano = value['_nanoseconds'] ?? value['nanoseconds'] ?? 0;
      final nanoMs = (nano is num && nano.isFinite) ? (nano ~/ 1000000) : 0;
      return DateTime.fromMillisecondsSinceEpoch(sec.toInt() * 1000 + nanoMs);
    }
  }
  return null;
}

String formatIqd(num amount) {
  final n = amount.round().toString();
  final buf = StringBuffer();
  for (int i = 0; i < n.length; i++) {
    final rev = n.length - i;
    buf.write(n[i]);
    if (rev > 1 && rev % 3 == 1) buf.write(',');
  }
  return '${buf.toString()} د.ع';
}

String formatRepDate(DateTime? dt) {
  if (dt == null) return '—';
  final y = dt.year.toString();
  final m = dt.month.toString().padLeft(2, '0');
  final d = dt.day.toString().padLeft(2, '0');
  return '$y/$m/$d';
}

String formatRepDateValue(dynamic value, {String fallback = 'غير محدد'}) {
  final dt = parseRepDate(value);
  if (dt == null) return fallback;
  return formatRepDate(dt);
}

String activityTypeLabelAr(String? type) {
  switch ((type ?? '').toLowerCase()) {
    case 'office':
      return 'مكتب عقاري';
    case 'chalet':
      return 'شاليه';
    case 'farm':
      return 'مزرعة';
    case 'hall':
      return 'قاعة مناسبات';
    default:
      return type ?? 'غير محدد';
  }
}

String repStatusLabelAr(String? status) {
  switch ((status ?? '').toLowerCase()) {
    case 'active':
      return 'نشط';
    case 'suspended':
      return 'موقوف مؤقتاً';
    case 'inactive':
      return 'غير نشط';
    case 'terminated':
      return 'منتهي الصفة';
    case 'pending_activation':
      return 'بانتظار التفعيل';
    default:
      return status ?? 'غير محدد';
  }
}

String repInitials(String name) {
  final parts = name
      .trim()
      .split(RegExp(r'\s+'))
      .where((e) => e.isNotEmpty)
      .toList();
  if (parts.isEmpty) return 'م';
  if (parts.length == 1) {
    return parts.first.characters.take(2).toString().toUpperCase();
  }
  return '${parts.first.characters.first}${parts.last.characters.first}'
      .toUpperCase();
}

String attributionStatusLabelAr(String? status) {
  switch (status) {
    case 'pending':
      return 'بانتظار المراجعة';
    case 'owner_confirmed':
      return 'مؤكد من المالك';
    case 'admin_verified':
      return 'معتمد إدارياً';
    case 'needs_info':
      return 'يحتاج معلومات إضافية';
    case 'disputed':
      return 'متنازع عليه';
    case 'reassigned':
      return 'أُعيد الإسناد';
    case 'rejected':
      return 'مرفوض';
    case 'expired':
      return 'منتهي الصلاحية';
    default:
      return status ?? 'غير محدد';
  }
}

Color repStatusColor(String? status) {
  switch ((status ?? '').toLowerCase()) {
    case 'active':
      return RepBrandColors.success;
    case 'suspended':
      return RepBrandColors.warning;
    case 'inactive':
      return RepBrandColors.slate;
    case 'terminated':
      return RepBrandColors.danger;
    default:
      return RepBrandColors.slate;
  }
}

String leadStatusLabelAr(String? status) {
  switch ((status ?? '').toLowerCase()) {
    case 'new':
      return 'جديد';
    case 'awaiting_contact':
      return 'بانتظار التواصل';
    case 'awaiting_owner_confirmation':
      return 'بانتظار تأكيد المالك';
    case 'awaiting_data_completion':
      return 'بانتظار استكمال البيانات';
    case 'completed':
      return 'مكتمل';
    case 'under_admin_review':
      return 'قيد مراجعة الإدارة';
    case 'approved':
      return 'مقبول';
    case 'published':
      return 'منشور';
    case 'rejected':
      return 'مرفوض';
    case 'cancelled':
      return 'ملغى';
    default:
      return status ?? 'جديد';
  }
}

Color leadStatusColor(String? status) {
  switch ((status ?? '').toLowerCase()) {
    case 'published':
      return RepBrandColors.success;
    case 'approved':
    case 'completed':
      return RepBrandColors.info;
    case 'under_admin_review':
    case 'awaiting_owner_confirmation':
    case 'awaiting_data_completion':
      return RepBrandColors.warning;
    case 'rejected':
    case 'cancelled':
      return RepBrandColors.danger;
    default:
      return RepBrandColors.gold;
  }
}

String commissionStatusLabelAr(String? status) {
  switch (status) {
    case 'NotEligible':
      return 'غير مؤهلة';
    case 'PendingAttributionVerification':
      return 'بانتظار التحقق من الإسناد';
    case 'Eligible':
      return 'مستحقة';
    case 'UnderReview':
      return 'قيد المراجعة';
    case 'Approved':
      return 'معتمدة';
    case 'Rejected':
      return 'مرفوضة';
    case 'Paid':
      return 'مدفوعة';
    default:
      return status ?? 'غير محدد';
  }
}

Color commissionStatusColor(String? status) {
  switch (status) {
    case 'Paid':
      return RepBrandColors.success;
    case 'Approved':
      return RepBrandColors.info;
    case 'Eligible':
    case 'UnderReview':
    case 'PendingAttributionVerification':
      return RepBrandColors.warning;
    case 'Rejected':
    case 'NotEligible':
      return RepBrandColors.danger;
    default:
      return RepBrandColors.slate;
  }
}

String disputeStatusLabelAr(String? status) {
  switch (status) {
    case 'open':
      return 'مفتوح';
    case 'under_review':
      return 'قيد التحقيق';
    case 'resolved_original':
      return 'حُسم لصالح المندوب الأصلي';
    case 'resolved_reassigned':
      return 'أُعيد الإسناد';
    case 'resolved_split':
      return 'تسوية مشتركة';
    case 'rejected':
      return 'مرفوض';
    default:
      return status ?? 'مفتوح';
  }
}

/// Helper widget to render LTR technical tokens (phones, referral codes, URLs)
/// safely inside RTL Arabic layouts without flipping surrounding text.
class LtrTokenText extends StatelessWidget {
  final String text;
  final TextStyle? style;
  final int? maxLines;
  final TextOverflow? overflow;

  const LtrTokenText(
    this.text, {
    super.key,
    this.style,
    this.maxLines,
    this.overflow,
  });

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.ltr,
      child: Text(
        text,
        style: style,
        maxLines: maxLines,
        overflow: overflow,
        textAlign: TextAlign.left,
      ),
    );
  }
}

class RepresentativeProfile {
  final String uid;
  final String displayName;
  final String phone;
  final String email;
  final String photoUrl;
  final String shortId;
  final String representativeCode;
  final List<String> legacyCodes;
  final String referralLink;
  final String status;
  final String governorate;
  final String primaryArea;
  final List<String> secondaryAreas;
  final List<String> assignedAreas;
  final String workScope;
  final int monthlyTarget;
  final String commissionPlan;
  final String notes;
  final DateTime? startedAt;
  final int linkClicks;
  final int referralSignups;
  final int leadsCount;
  final int visitsCount;
  final int publishedCount;

  const RepresentativeProfile({
    required this.uid,
    required this.displayName,
    required this.phone,
    this.email = '',
    required this.photoUrl,
    this.shortId = '',
    required this.representativeCode,
    this.legacyCodes = const [],
    required this.referralLink,
    required this.status,
    this.governorate = 'الأنبار',
    this.primaryArea = '',
    this.secondaryAreas = const [],
    required this.assignedAreas,
    this.workScope = '',
    required this.monthlyTarget,
    required this.commissionPlan,
    required this.notes,
    required this.startedAt,
    required this.linkClicks,
    required this.referralSignups,
    required this.leadsCount,
    required this.visitsCount,
    required this.publishedCount,
  });

  String get effectiveShortId =>
      shortId.isNotEmpty ? shortId : representativeCode;

  /// Canonical official referral link using the new GitHub User Site URL:
  /// `https://aysar93.github.io/aqar-anbar/ref/?code=<CODE>`
  /// Preserves both new `R-XXXXX` and legacy `REP-XXXXXX` codes without
  /// modifying representative IDs or stored codes.
  String get effectiveReferralLink {
    final code = effectiveShortId.trim().toUpperCase();
    if (code.isNotEmpty) {
      return 'https://aysar93.github.io/aqar-anbar/ref/?code=${Uri.encodeQueryComponent(code)}';
    }
    return referralLink.isNotEmpty
        ? referralLink
        : 'https://aysar93.github.io/aqar-anbar/ref/';
  }

  double get conversionRate =>
      leadsCount > 0 ? (publishedCount / leadsCount) * 100.0 : 0.0;

  factory RepresentativeProfile.fromMap(String id, Map<String, dynamic> d) {
    final stats = d['stats'] is Map
        ? Map<String, dynamic>.from(d['stats'] as Map)
        : const <String, dynamic>{};
    final areas = (d['assignedAreas'] is List)
        ? (d['assignedAreas'] as List).map((e) => e.toString()).toList()
        : const <String>[];
    final pArea = (d['primaryArea'] ?? (areas.isNotEmpty ? areas.first : ''))
        .toString();
    final sAreas = (d['secondaryAreas'] is List)
        ? (d['secondaryAreas'] as List).map((e) => e.toString()).toList()
        : areas.where((a) => a != pArea).toList();
    final repCode = (d['representativeCode'] ?? '').toString();
    return RepresentativeProfile(
      uid: (d['uid'] ?? id).toString(),
      displayName: (d['displayName'] ?? 'مندوب').toString(),
      phone: (d['phone'] ?? '').toString(),
      email: (d['email'] ?? '').toString(),
      photoUrl: (d['photoUrl'] ?? '').toString(),
      shortId: (d['shortId'] ?? repCode).toString(),
      representativeCode: repCode,
      legacyCodes: (d['legacyCodes'] is List)
          ? (d['legacyCodes'] as List).map((e) => e.toString()).toList()
          : const [],
      referralLink: (d['referralLink'] ?? '').toString(),
      status: (d['status'] ?? 'active').toString(),
      governorate: (d['governorate'] ?? 'الأنبار').toString(),
      primaryArea: pArea,
      secondaryAreas: sAreas,
      assignedAreas: areas,
      workScope: (d['workScope'] ?? '').toString(),
      monthlyTarget: (d['monthlyTarget'] is num)
          ? (d['monthlyTarget'] as num).toInt()
          : 30,
      commissionPlan: (d['commissionPlan'] ?? 'standard_v1').toString(),
      notes: (d['notes'] ?? '').toString(),
      startedAt: parseRepDate(d['startedAt'] ?? d['startedAtMs']),
      linkClicks: (stats['linkClicks'] is num)
          ? (stats['linkClicks'] as num).toInt()
          : 0,
      referralSignups: (stats['referralSignups'] is num)
          ? (stats['referralSignups'] as num).toInt()
          : 0,
      leadsCount: (stats['leadsCount'] is num)
          ? (stats['leadsCount'] as num).toInt()
          : 0,
      visitsCount: (stats['visitsCount'] is num)
          ? (stats['visitsCount'] as num).toInt()
          : 0,
      publishedCount: (stats['publishedCount'] is num)
          ? (stats['publishedCount'] as num).toInt()
          : 0,
    );
  }
}

class RepresentativeLead {
  final String leadId;
  final String representativeId;
  final String activityName;
  final String activityType;
  final String ownerName;
  final String phone;
  final String areaId;
  final String address;
  final String locationDescription;
  final String visitNotes;
  final String visitResult;
  final String ownerInterest;
  final String leadStatus;
  final String attributionStatus;
  final String referralCode;
  final String? linkedOwnerUid;
  final String? linkedActivityId;
  final DateTime? visitDate;
  final DateTime? createdAt;
  final DateTime? lastFollowUpAt;
  final DateTime? nextFollowUpAt;
  final List<String> fraudFlags;

  const RepresentativeLead({
    required this.leadId,
    required this.representativeId,
    required this.activityName,
    required this.activityType,
    required this.ownerName,
    required this.phone,
    required this.areaId,
    required this.address,
    required this.locationDescription,
    required this.visitNotes,
    required this.visitResult,
    required this.ownerInterest,
    required this.leadStatus,
    required this.attributionStatus,
    required this.referralCode,
    required this.linkedOwnerUid,
    required this.linkedActivityId,
    required this.visitDate,
    required this.createdAt,
    required this.lastFollowUpAt,
    required this.nextFollowUpAt,
    required this.fraudFlags,
  });

  factory RepresentativeLead.fromMap(String id, Map<String, dynamic> d) {
    return RepresentativeLead(
      leadId: (d['leadId'] ?? id).toString(),
      representativeId: (d['representativeId'] ?? '').toString(),
      activityName: (d['activityName'] ?? '').toString(),
      activityType: (d['activityType'] ?? 'office').toString(),
      ownerName: (d['ownerName'] ?? '').toString(),
      phone: (d['phone'] ?? '').toString(),
      areaId: (d['areaId'] ?? '').toString(),
      address: (d['address'] ?? '').toString(),
      locationDescription: (d['locationDescription'] ?? '').toString(),
      visitNotes: (d['visitNotes'] ?? '').toString(),
      visitResult: (d['visitResult'] ?? '').toString(),
      ownerInterest: (d['ownerInterest'] ?? '').toString(),
      leadStatus: (d['leadStatus'] ?? 'new').toString(),
      attributionStatus: (d['attributionStatus'] ?? 'pending').toString(),
      referralCode: (d['referralCode'] ?? '').toString(),
      linkedOwnerUid: d['linkedOwnerUid']?.toString(),
      linkedActivityId: d['linkedActivityId']?.toString(),
      visitDate: parseRepDate(d['visitDateMs'] ?? d['visitDate']),
      createdAt: parseRepDate(d['createdAt'] ?? d['createdAtMs']),
      lastFollowUpAt: parseRepDate(
        d['lastFollowUpAtMs'] ?? d['lastFollowUpAt'],
      ),
      nextFollowUpAt: parseRepDate(
        d['nextFollowUpAtMs'] ?? d['nextFollowUpAt'],
      ),
      fraudFlags: (d['fraudFlags'] is List)
          ? (d['fraudFlags'] as List).map((e) => e.toString()).toList()
          : const [],
    );
  }
}

class RepresentativeCommission {
  final String commissionId;
  final String representativeId;
  final String activityId;
  final String activityName;
  final String activityType;
  final int commissionAmount;
  final String currency;
  final int commissionRateVersion;
  final String status;
  final bool disputeHeld;
  final DateTime? eligibleAt;
  final DateTime? approvedAt;
  final DateTime? paidAt;
  final String? payoutId;
  final String? paymentReference;
  final String? receiptUrl;
  final String? rejectionReason;

  const RepresentativeCommission({
    required this.commissionId,
    required this.representativeId,
    required this.activityId,
    required this.activityName,
    required this.activityType,
    required this.commissionAmount,
    required this.currency,
    required this.commissionRateVersion,
    required this.status,
    required this.disputeHeld,
    required this.eligibleAt,
    required this.approvedAt,
    required this.paidAt,
    required this.payoutId,
    required this.paymentReference,
    required this.receiptUrl,
    required this.rejectionReason,
  });

  factory RepresentativeCommission.fromMap(String id, Map<String, dynamic> d) {
    return RepresentativeCommission(
      commissionId: (d['commissionId'] ?? id).toString(),
      representativeId: (d['representativeId'] ?? '').toString(),
      activityId: (d['activityId'] ?? '').toString(),
      activityName: (d['activityName'] ?? d['activityId'] ?? '').toString(),
      activityType: (d['activityType'] ?? 'office').toString(),
      commissionAmount: (d['commissionAmount'] is num)
          ? (d['commissionAmount'] as num).toInt()
          : 0,
      currency: (d['currency'] ?? 'IQD').toString(),
      commissionRateVersion: (d['commissionRateVersion'] is num)
          ? (d['commissionRateVersion'] as num).toInt()
          : 1,
      status: (d['status'] ?? 'NotEligible').toString(),
      disputeHeld: d['disputeHeld'] == true,
      eligibleAt: parseRepDate(d['eligibleAt'] ?? d['eligibleAtMs']),
      approvedAt: parseRepDate(d['approvedAt'] ?? d['approvedAtMs']),
      paidAt: parseRepDate(d['paidAt'] ?? d['paidAtMs']),
      payoutId: d['payoutId']?.toString(),
      paymentReference: d['paymentReference']?.toString(),
      receiptUrl: d['receiptUrl']?.toString(),
      rejectionReason: d['rejectionReason']?.toString(),
    );
  }
}
