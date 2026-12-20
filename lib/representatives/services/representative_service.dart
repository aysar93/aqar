import 'dart:convert';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Unified Cloud Functions & Firestore data service for the Representatives
/// Management System, including an Offline Draft Queue for leads & visits.
class RepresentativeService {
  static const _offlineQueueKey = 'aqar_rep_offline_drafts_v1';

  final FirebaseFirestore _db;
  final FirebaseFunctions _fn;

  RepresentativeService({FirebaseFirestore? db, FirebaseFunctions? fn})
    : _db = db ?? FirebaseFirestore.instance,
      _fn = fn ?? FirebaseFunctions.instance;

  Future<Map<String, dynamic>> _call(
    String name,
    Map<String, dynamic> data,
  ) async {
    final res = await _fn
        .httpsCallable(
          name,
          options: HttpsCallableOptions(timeout: const Duration(seconds: 60)),
        )
        .call(data);
    return Map<String, dynamic>.from((res.data as Map?) ?? const {});
  }

  // ---- Admin Role & Lifecycle ----
  Future<Map<String, dynamic>> promoteUserToRepresentative({
    required String userId,
    required List<String> assignedAreas,
    int monthlyTarget = 30,
    String commissionPlan = 'standard_v1',
    String notes = '',
    bool fromJoinRequest = false,
  }) => _call('promoteUserToRepresentative', {
    'userId': userId,
    'assignedAreas': assignedAreas,
    'monthlyTarget': monthlyTarget,
    'commissionPlan': commissionPlan,
    'notes': notes,
    if (fromJoinRequest) 'fromJoinRequest': true,
  });

  Future<Map<String, dynamic>> rejectJoinApplication({
    required String userId,
    String reason = '',
  }) => _call('rejectRepresentativeApplication', {
    'userId': userId,
    'reason': reason,
  });

  Future<Map<String, dynamic>> updateRepresentative({
    required String representativeId,
    String? status,
    String? displayName,
    String? phone,
    String? email,
    String? photoUrl,
    String? governorate,
    String? primaryArea,
    List<String>? secondaryAreas,
    List<String>? assignedAreas,
    String? workScope,
    int? monthlyTarget,
    String? commissionPlan,
    String? notes,
    String? reason,
  }) => _call('updateRepresentative', {
    'representativeId': representativeId,
    if (status != null) 'status': status,
    if (displayName != null) 'displayName': displayName,
    if (phone != null) 'phone': phone,
    if (email != null) 'email': email,
    if (photoUrl != null) 'photoUrl': photoUrl,
    if (governorate != null) 'governorate': governorate,
    if (primaryArea != null) 'primaryArea': primaryArea,
    if (secondaryAreas != null) 'secondaryAreas': secondaryAreas,
    if (assignedAreas != null) 'assignedAreas': assignedAreas,
    if (workScope != null) 'workScope': workScope,
    if (monthlyTarget != null) 'monthlyTarget': monthlyTarget,
    if (commissionPlan != null) 'commissionPlan': commissionPlan,
    if (notes != null) 'notes': notes,
    if (reason != null) 'reason': reason,
  });

  Future<Map<String, dynamic>> manageArea({
    required String action,
    required String areaId,
    String? nameAr,
    String? nameEn,
    String? governorate,
    bool? active,
    String? primaryRepId,
    List<String>? assignedRepIds,
    String? reason,
  }) => _call('manageRepresentativeArea', {
    'action': action,
    'areaId': areaId,
    if (nameAr != null) 'nameAr': nameAr,
    if (nameEn != null) 'nameEn': nameEn,
    if (governorate != null) 'governorate': governorate,
    if (active != null) 'active': active,
    if (primaryRepId != null) 'primaryRepId': primaryRepId,
    if (assignedRepIds != null) 'assignedRepIds': assignedRepIds,
    if (reason != null) 'reason': reason,
  });

  Future<Map<String, dynamic>> updateSettings(Map<String, dynamic> payload) =>
      _call('updateRepresentativeSettings', payload);

  // ---- Leads & Visits (with Offline Queue Support) ----
  Future<Map<String, dynamic>> createLead(Map<String, dynamic> payload) =>
      _call('createRepresentativeLead', payload);

  Future<Map<String, dynamic>> updateLead(Map<String, dynamic> payload) =>
      _call('updateRepresentativeLead', payload);

  Future<Map<String, dynamic>> addVisit(Map<String, dynamic> payload) =>
      _call('addRepresentativeVisit', payload);

  // ---- Attributions, Disputes, Commissions & Payouts ----
  Future<Map<String, dynamic>> adminVerifyAttribution({
    required String activityType,
    required String activityId,
    required String decision,
    required String reason,
    String? representativeId,
    String? leadId,
    String? evidenceSummary,
    String? adminNotes,
  }) => _call('adminVerifyAttribution', {
    'activityType': activityType,
    'activityId': activityId,
    'decision': decision,
    'reason': reason,
    if (representativeId != null) 'representativeId': representativeId,
    if (leadId != null) 'leadId': leadId,
    if (evidenceSummary != null) 'evidenceSummary': evidenceSummary,
    if (adminNotes != null) 'adminNotes': adminNotes,
  });

  Future<Map<String, dynamic>> openDispute({
    required String activityType,
    required String activityId,
    required String reason,
    String disputeType = 'attribution_claim',
  }) => _call('openRepresentativeDispute', {
    'activityType': activityType,
    'activityId': activityId,
    'reason': reason,
    'disputeType': disputeType,
  });

  Future<Map<String, dynamic>> resolveDispute({
    required String disputeId,
    required String decision,
    required String reason,
    String? newRepresentativeId,
  }) => _call('resolveRepresentativeDispute', {
    'disputeId': disputeId,
    'decision': decision,
    'reason': reason,
    if (newRepresentativeId != null) 'newRepresentativeId': newRepresentativeId,
  });

  Future<Map<String, dynamic>> reviewCommission({
    required String commissionId,
    required String status,
    String reason = '',
  }) => _call('reviewRepresentativeCommission', {
    'commissionId': commissionId,
    'status': status,
    'reason': reason,
  });

  Future<Map<String, dynamic>> recordPayout({
    required String representativeId,
    required List<String> commissionIds,
    required String paymentReference,
    String paymentMethod = 'manual_transfer',
    String receiptUrl = '',
    String notes = '',
  }) => _call('recordRepresentativePayout', {
    'representativeId': representativeId,
    'commissionIds': commissionIds,
    'paymentReference': paymentReference,
    'paymentMethod': paymentMethod,
    'receiptUrl': receiptUrl,
    'notes': notes,
  });

  // ---- Firestore Streams ----
  Stream<QuerySnapshot<Map<String, dynamic>>> streamRepresentatives() => _db
      .collection('representatives')
      .orderBy('createdAt', descending: true)
      .snapshots();

  Stream<DocumentSnapshot<Map<String, dynamic>>> streamRepresentative(
    String uid,
  ) => _db.collection('representatives').doc(uid).snapshots();

  Stream<QuerySnapshot<Map<String, dynamic>>> streamLeads({String? repId}) {
    final q = _db.collection('representative_leads');
    return repId != null
        ? q.where('representativeId', isEqualTo: repId).snapshots()
        : q.orderBy('createdAtMs', descending: true).snapshots();
  }

  Stream<QuerySnapshot<Map<String, dynamic>>> streamVisits({String? repId}) {
    final q = _db.collection('representative_visits');
    return repId != null
        ? q.where('representativeId', isEqualTo: repId).snapshots()
        : q.orderBy('createdAtMs', descending: true).snapshots();
  }

  Stream<QuerySnapshot<Map<String, dynamic>>> streamCommissions({
    String? repId,
  }) {
    final q = _db.collection('representative_commissions');
    return repId != null
        ? q.where('representativeId', isEqualTo: repId).snapshots()
        : q.orderBy('eligibleAtMs', descending: true).snapshots();
  }

  Stream<QuerySnapshot<Map<String, dynamic>>> streamPayouts({String? repId}) {
    final q = _db.collection('representative_payouts');
    return repId != null
        ? q.where('representativeId', isEqualTo: repId).snapshots()
        : q.orderBy('paidAtMs', descending: true).snapshots();
  }

  Stream<QuerySnapshot<Map<String, dynamic>>> streamAreas() =>
      _db.collection('representative_areas').snapshots();

  Stream<QuerySnapshot<Map<String, dynamic>>> streamDisputes() => _db
      .collection('representative_disputes')
      .orderBy('createdAt', descending: true)
      .snapshots();

  Stream<QuerySnapshot<Map<String, dynamic>>> streamAuditLogs({
    int limit = 100,
  }) => _db
      .collection('representative_audit_logs')
      .orderBy('timestampMs', descending: true)
      .limit(limit)
      .snapshots();

  Stream<DocumentSnapshot<Map<String, dynamic>>> streamSettings() =>
      _db.collection('representative_settings').doc('config').snapshots();

  Stream<QuerySnapshot<Map<String, dynamic>>> streamReferrals({String? repId}) {
    final q = _db.collection('representative_referrals');
    return repId != null
        ? q.where('representativeId', isEqualTo: repId).snapshots()
        : q.limit(150).snapshots();
  }

  Stream<QuerySnapshot<Map<String, dynamic>>> streamAttributions({
    String? repId,
  }) {
    final q = _db.collection('representative_attributions');
    return repId != null
        ? q.where('representativeId', isEqualTo: repId).snapshots()
        : q.limit(150).snapshots();
  }

  Stream<QuerySnapshot<Map<String, dynamic>>> streamUserNotifications(
    String uid, {
    int limit = 20,
  }) => _db
      .collection('notifications')
      .where('userId', isEqualTo: uid)
      .limit(limit)
      .snapshots();

  // ---- Offline Draft Queue (idempotent via unique clientDraftId) ----
  static Future<List<Map<String, dynamic>>> getOfflineDrafts() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_offlineQueueKey);
      if (raw == null || raw.isEmpty) return [];
      final list = jsonDecode(raw) as List;
      return list.map((e) => Map<String, dynamic>.from(e as Map)).toList();
    } catch (_) {
      return [];
    }
  }

  static Future<void> saveOfflineDraft({
    required String kind, // 'lead' | 'visit'
    required Map<String, dynamic> payload,
  }) async {
    final drafts = await getOfflineDrafts();
    final draftId =
        payload['clientDraftId']?.toString() ??
        'draft_${DateTime.now().millisecondsSinceEpoch}_${drafts.length}';
    drafts.add({
      'kind': kind,
      'clientDraftId': draftId,
      'payload': {...payload, 'clientDraftId': draftId},
      'savedAtMs': DateTime.now().millisecondsSinceEpoch,
      'syncStatus': 'pending',
    });
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_offlineQueueKey, jsonEncode(drafts));
  }

  Future<({int synced, int failed})> syncOfflineDrafts() async {
    final drafts = await getOfflineDrafts();
    if (drafts.isEmpty) return (synced: 0, failed: 0);
    int synced = 0;
    int failed = 0;
    final remaining = <Map<String, dynamic>>[];

    for (final item in drafts) {
      try {
        final kind = item['kind']?.toString();
        final payload = Map<String, dynamic>.from(item['payload'] as Map);
        if (kind == 'lead') {
          await createLead(payload);
        } else if (kind == 'visit') {
          await addVisit(payload);
        }
        synced++;
      } catch (e) {
        // Keep in queue unless it's a permanent validation/duplicate rejection
        final msg = e.toString();
        if (msg.contains('already-exists')) {
          failed++;
        } else {
          item['syncStatus'] = 'retry';
          item['lastError'] = msg;
          remaining.add(item);
          failed++;
        }
      }
    }

    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_offlineQueueKey, jsonEncode(remaining));
    return (synced: synced, failed: failed);
  }
}
