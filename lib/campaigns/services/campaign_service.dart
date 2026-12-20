import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../bookings/booking_storage_resolver.dart';
import '../../reels/models/reel_settings_model.dart';
import '../../services/media_store.dart';
import '../models/campaign_model.dart';

/// Pure eligibility & frequency-cap evaluator for promotional campaigns.
class CampaignEligibilityEngine {
  CampaignEligibilityEngine._();

  static bool isEligibleForViewer(
    CampaignModel campaign,
    CampaignViewerContext viewer, {
    DateTime? now,
    int localImpressionCount = 0,
    DateTime? lastSeenAt,
  }) {
    final currentNow = now ?? DateTime.now();
    if (campaign.effectiveStatus(currentNow) != CampaignStatus.published) {
      return false;
    }

    switch (campaign.audience) {
      case CampaignAudience.all:
        break;
      case CampaignAudience.guestsOnly:
        if (viewer.isSignedIn) return false;
        break;
      case CampaignAudience.signedInOnly:
        if (!viewer.isSignedIn) return false;
        break;
      case CampaignAudience.officeOwners:
        if (!viewer.isOfficeOwner) return false;
        break;
      case CampaignAudience.venueOwners:
        if (!viewer.isVenueOwner) return false;
        break;
      case CampaignAudience.representatives:
        if (!viewer.isRepresentative) return false;
        break;
    }

    final regionFilter = campaign.targetRegion.trim();
    if (regionFilter.isNotEmpty &&
        viewer.region.trim().isNotEmpty &&
        viewer.region.trim() != regionFilter) {
      return false;
    }

    if (campaign.maxImpressionsPerUser > 0 &&
        localImpressionCount >= campaign.maxImpressionsPerUser) {
      return false;
    }

    if (campaign.cooldownHours > 0 && lastSeenAt != null) {
      final elapsed = currentNow.difference(lastSeenAt);
      if (elapsed < Duration(hours: campaign.cooldownHours)) {
        return false;
      }
    }

    return true;
  }

  static List<CampaignModel> filterForPlacement(
    List<CampaignModel> allCampaigns, {
    required CampaignPlacement placement,
    required CampaignViewerContext viewer,
    DateTime? now,
    Map<String, int> impressionCounts = const {},
    Map<String, DateTime> lastSeenMap = const {},
  }) {
    final matched = allCampaigns.where((c) {
      if (c.placement != placement) return false;
      return isEligibleForViewer(
        c,
        viewer,
        now: now,
        localImpressionCount: impressionCounts[c.id] ?? 0,
        lastSeenAt: lastSeenMap[c.id],
      );
    }).toList();

    matched.sort((a, b) {
      final byPriority = a.priority.compareTo(b.priority);
      if (byPriority != 0) return byPriority;
      final aTime = a.updatedAt ?? a.createdAt ?? DateTime(2000);
      final bTime = b.updatedAt ?? b.createdAt ?? DateTime(2000);
      return bTime.compareTo(aTime);
    });
    return matched;
  }
}

/// Manages Firestore CRUD, media uploads, and anti-inflation analytics for `promo_campaigns`.
class CampaignService {
  CampaignService({
    FirebaseFirestore? firestore,
    FirebaseAuth? auth,
    FirebaseFunctions? functions,
  })  : _firestore = firestore,
        _auth = auth,
        _functions = functions;

  static const String collectionName = 'promo_campaigns';
  static const int maxImageBytes = 10 * 1024 * 1024;
  static const int maxVideoBytes = 50 * 1024 * 1024;

  static const String _prefsCountPrefix = 'promo_campaign_imp_count_';
  static const String _prefsLastSeenPrefix = 'promo_campaign_last_seen_';

  /// Session-scoped dedupe sets so widget rebuilds never inflate impressions/opens.
  static final Set<String> _sessionImpressions = <String>{};
  static final Set<String> _sessionOpens = <String>{};
  static final Map<String, DateTime> _lastClickByCampaign =
      <String, DateTime>{};

  /// Optional test stream override for isolated widget/unit testing.
  @visibleForTesting
  static Stream<List<CampaignModel>>? publishedStreamOverride;

  /// Optional analytics test observer.
  @visibleForTesting
  static void Function(String campaignId, String event)? analyticsObserver;

  final FirebaseFirestore? _firestore;
  final FirebaseAuth? _auth;
  final FirebaseFunctions? _functions;

  FirebaseFirestore get _db => _firestore ?? FirebaseFirestore.instance;
  FirebaseAuth get _firebaseAuth => _auth ?? FirebaseAuth.instance;
  FirebaseFunctions get _cloudFunctions =>
      _functions ?? FirebaseFunctions.instance;

  CollectionReference<Map<String, dynamic>> get _col =>
      _db.collection(collectionName);

  /// Public stream of published campaigns (sorted client-side by priority to avoid extra composite indexes).
  Stream<List<CampaignModel>> watchPublishedCampaigns() {
    if (publishedStreamOverride != null) return publishedStreamOverride!;
    return _col
        .where('status', isEqualTo: CampaignStatus.published.key)
        .snapshots()
        .map((snap) {
      final list = snap.docs
          .map((d) => CampaignModel.fromMap(d.id, d.data()))
          .toList();
      list.sort((a, b) => a.priority.compareTo(b.priority));
      return list;
    });
  }

  /// Admin stream of all campaigns regardless of status.
  Stream<List<CampaignModel>> watchAllCampaigns() {
    return _col.snapshots().map((snap) {
      final list = snap.docs
          .map((d) => CampaignModel.fromMap(d.id, d.data()))
          .toList();
      list.sort((a, b) {
        final byPriority = a.priority.compareTo(b.priority);
        if (byPriority != 0) return byPriority;
        final aDate = a.updatedAt ?? a.createdAt ?? DateTime(2000);
        final bDate = b.updatedAt ?? b.createdAt ?? DateTime(2000);
        return bDate.compareTo(aDate);
      });
      return list;
    });
  }

  Future<String> createCampaign(CampaignModel campaign) async {
    final uid = _firebaseAuth.currentUser?.uid;
    final payload = campaign.toMap()
      ..['createdByUid'] = uid
      ..['createdAt'] = FieldValue.serverTimestamp()
      ..['updatedAt'] = FieldValue.serverTimestamp();
    final ref = await _col.add(payload);
    return ref.id;
  }

  Future<void> updateCampaign(CampaignModel campaign) async {
    final payload = campaign.toMap()
      ..['updatedAt'] = FieldValue.serverTimestamp();
    // Preserve server-tracked counters unless explicitly changed.
    payload.remove('impressionsCount');
    payload.remove('opensCount');
    payload.remove('clicksCount');
    payload.remove('submissionsCount');
    await _col.doc(campaign.id).update(payload);
  }

  Future<String> duplicateCampaign(CampaignModel source) async {
    final copy = source.copyWith(
      id: '',
      internalName: '${source.internalName} (نسخة)',
      status: CampaignStatus.draft,
      impressionsCount: 0,
      opensCount: 0,
      clicksCount: 0,
      submissionsCount: 0,
    );
    return createCampaign(copy);
  }

  Future<void> setStatus(String campaignId, CampaignStatus status) async {
    await _col.doc(campaignId).update({
      'status': status.key,
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }

  Future<void> deleteCampaign(String campaignId) async {
    final docRef = _col.doc(campaignId);
    final snap = await docRef.get();
    final data = snap.data();
    await docRef.delete();

    if (data == null) return;
    final candidateUrls = <String>{};
    final cover = (data['coverImageUrl'] ?? '').toString().trim();
    if (cover.contains('promo_campaigns_media')) candidateUrls.add(cover);
    final rawSlides = data['slides'];
    if (rawSlides is List) {
      for (final item in rawSlides) {
        if (item is Map) {
          final url = (item['mediaUrl'] ?? '').toString().trim();
          final thumb = (item['thumbnailUrl'] ?? '').toString().trim();
          if (url.contains('promo_campaigns_media')) candidateUrls.add(url);
          if (thumb.contains('promo_campaigns_media')) candidateUrls.add(thumb);
        }
      }
    }
    if (candidateUrls.isEmpty) return;

    // Preserve media still referenced by duplicated or sibling campaigns.
    final remainingSnap = await _col.get();
    final referencedElsewhere = <String>{};
    for (final doc in remainingSnap.docs) {
      final d = doc.data();
      final c = (d['coverImageUrl'] ?? '').toString().trim();
      if (c.isNotEmpty) referencedElsewhere.add(c);
      final sList = d['slides'];
      if (sList is List) {
        for (final s in sList) {
          if (s is Map) {
            final u = (s['mediaUrl'] ?? '').toString().trim();
            final t = (s['thumbnailUrl'] ?? '').toString().trim();
            if (u.isNotEmpty) referencedElsewhere.add(u);
            if (t.isNotEmpty) referencedElsewhere.add(t);
          }
        }
      }
    }

    final storage = BookingStorageResolver.resolveStorage();
    for (final url in candidateUrls) {
      if (referencedElsewhere.contains(url)) continue;
      try {
        await storage.refFromURL(url).delete();
      } catch (_) {}
    }
  }

  /// Uploads a campaign image using the app's official authenticated MediaStore broker.
  Future<String> uploadCampaignImage(File file) async {
    final len = await file.length();
    if (len <= 0) {
      throw Exception('ملف الصورة فارغ أو غير صالح.');
    }
    if (len > maxImageBytes) {
      throw Exception('حجم الصورة يتجاوز الحد المسموح (10 ميجابايت).');
    }
    final lowerPath = file.path.toLowerCase();
    const allowedExt = ['.jpg', '.jpeg', '.png', '.webp'];
    if (!allowedExt.any(lowerPath.endsWith)) {
      throw Exception('صيغة الصورة غير مدعومة (المسموح: JPG, PNG, WEBP).');
    }
    final uploaded = await uploadMediaImage(file, purpose: MediaPurpose.banner);
    if (uploaded == null || uploaded.trim().isEmpty) {
      throw Exception('تعذر رفع الصورة. يرجى المحاولة مرة أخرى.');
    }
    return uploaded.trim();
  }

  /// Uploads a campaign MP4 video to the active production bucket (`aqar-9f3f9-media-canary`).
  Future<String> uploadCampaignVideo(
    File file, {
    required String campaignKey,
    int? maxDurationSeconds,
  }) async {
    final len = await file.length();
    if (len <= 0) {
      throw Exception('ملف الفيديو فارغ أو غير صالح.');
    }
    if (len > maxVideoBytes) {
      throw Exception('حجم الفيديو يتجاوز الحد المسموح (50 ميجابايت).');
    }
    if (!file.path.toLowerCase().endsWith('.mp4')) {
      throw Exception('صيغة الفيديو غير مدعومة؛ يرجى اختيار ملف MP4.');
    }
    final inspection = await ReelSettingsModel.inspectIsoBmffFile(file);
    if (!inspection.validSignature) {
      throw Exception(
        'محتوى الفيديو غير صالح أو تالف؛ يرجى اختيار ملف MP4 قياسي.',
      );
    }
    final duration = inspection.durationSeconds;
    if (duration == null || !duration.isFinite || duration <= 0) {
      throw Exception(
        'تعذر قراءة مدة الفيديو من بياناته؛ يرجى تصديره بصيغة MP4 قياسية.',
      );
    }
    final effectiveMaxDur = maxDurationSeconds ?? 60;
    if (duration > effectiveMaxDur) {
      throw Exception(
        'مدة الفيديو (${duration.ceil()} ثانية) تتجاوز الحد الأقصى المسموح ($effectiveMaxDur ثانية).',
      );
    }
    final uid = _firebaseAuth.currentUser?.uid;
    if (uid == null || uid.isEmpty) {
      throw Exception('يجب تسجيل الدخول بحساب الإدارة لرفع الفيديو.');
    }
    final storage = BookingStorageResolver.resolveStorage();
    final rawSafe =
        campaignKey.trim().replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
    final safeKey = rawSafe.isEmpty ? 'draft' : rawSafe;
    final ts = DateTime.now().millisecondsSinceEpoch;
    final ref = storage.ref(
      'promo_campaigns_media/$safeKey/$uid/video_$ts.mp4',
    );
    await ref.putFile(
      file,
      SettableMetadata(contentType: 'video/mp4'),
    );
    return ref.getDownloadURL();
  }

  Future<void> _sendServerAnalytics({
    required String campaignId,
    required String eventType,
    String? sourceEntityId,
  }) async {
    if (publishedStreamOverride != null) return;
    try {
      if (_firebaseAuth.currentUser == null) return;
      await _cloudFunctions.httpsCallable('recordCampaignAnalytics').call({
        'campaignId': campaignId.trim(),
        'eventType': eventType,
        if (sourceEntityId != null && sourceEntityId.trim().isNotEmpty)
          'sourceEntityId': sourceEntityId.trim(),
      });
    } catch (_) {
      // Non-fatal: server-side validation/dedup must never block UI navigation.
    }
  }

  /// Records a deduplicated impression once per session and updates local frequency cap.
  Future<void> recordImpression(String campaignId) async {
    if (campaignId.trim().isEmpty || _sessionImpressions.contains(campaignId)) {
      return;
    }
    _sessionImpressions.add(campaignId);
    analyticsObserver?.call(campaignId, 'impression');
    try {
      final prefs = await SharedPreferences.getInstance();
      final countKey = '$_prefsCountPrefix$campaignId';
      final lastKey = '$_prefsLastSeenPrefix$campaignId';
      final prev = prefs.getInt(countKey) ?? 0;
      await prefs.setInt(countKey, prev + 1);
      await prefs.setInt(lastKey, DateTime.now().millisecondsSinceEpoch);
    } catch (_) {}

    await _sendServerAnalytics(
      campaignId: campaignId,
      eventType: 'impression',
    );
  }

  Future<void> recordOpen(String campaignId) async {
    if (campaignId.trim().isEmpty || _sessionOpens.contains(campaignId)) return;
    _sessionOpens.add(campaignId);
    analyticsObserver?.call(campaignId, 'open');
    await _sendServerAnalytics(
      campaignId: campaignId,
      eventType: 'open',
    );
  }

  Future<void> recordClick(String campaignId) async {
    if (campaignId.trim().isEmpty) return;
    final now = DateTime.now();
    final prev = _lastClickByCampaign[campaignId];
    if (prev != null && now.difference(prev).inMilliseconds < 2000) {
      return;
    }
    _lastClickByCampaign[campaignId] = now;
    analyticsObserver?.call(campaignId, 'click');
    await _sendServerAnalytics(
      campaignId: campaignId,
      eventType: 'click',
    );
  }

  Future<void> recordSubmission(
    String campaignId, {
    String? sourceEntityId,
  }) async {
    if (campaignId.trim().isEmpty) return;
    analyticsObserver?.call(campaignId, 'submission');
    await _sendServerAnalytics(
      campaignId: campaignId,
      eventType: 'submission',
      sourceEntityId: sourceEntityId,
    );
  }

  Future<({Map<String, int> counts, Map<String, DateTime> lastSeen})>
      readLocalFrequencyCaps(Iterable<String> campaignIds) async {
    final counts = <String, int>{};
    final lastSeen = <String, DateTime>{};
    try {
      final prefs = await SharedPreferences.getInstance();
      for (final id in campaignIds) {
        final c = prefs.getInt('$_prefsCountPrefix$id');
        if (c != null) counts[id] = c;
        final ms = prefs.getInt('$_prefsLastSeenPrefix$id');
        if (ms != null) {
          lastSeen[id] = DateTime.fromMillisecondsSinceEpoch(ms);
        }
      }
    } catch (_) {}
    return (counts: counts, lastSeen: lastSeen);
  }

  @visibleForTesting
  static void resetForTesting() {
    _sessionImpressions.clear();
    _sessionOpens.clear();
    _lastClickByCampaign.clear();
    publishedStreamOverride = null;
    analyticsObserver = null;
  }
}
