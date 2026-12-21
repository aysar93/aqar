import 'package:aqar/moderation/user_blocks.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart'
    show ChangeNotifier, debugPrint, visibleForTesting;
import 'package:flutter/services.dart' show appFlavor;
import 'package:http/http.dart' as http;

import '../../core/data/document_read_cache.dart';
import '../../core/data/paged_query.dart';
import '../models/reel_model.dart';
import '../models/reel_settings_model.dart';
export '../models/reel_settings_model.dart';

class ReelService {
  ReelService._();
  static final instance = ReelService._();
  FirebaseFirestore get _db => FirebaseFirestore.instance;
  ReelSettingsModel? _cachedSettings;
  DateTime? _settingsCachedAt;
  static const _settingsTtl = Duration(seconds: 60);

  static const String productionProjectId = 'aqar-9f3f9';
  static const String stagingProjectId = 'aqar-bookings-test-20261009';
  static const String productionApiBaseUrl =
      'https://aqar-reels-api.aysar-aliraqe.workers.dev';
  static const String _envApiBaseUrl = String.fromEnvironment('REELS_API_BASE_URL');
  static String? _configuredStagingApiBaseUrl;

  /// Registers the Staging Reels Worker URL exclusively from the Staging bootstrap.
  static void configureStagingEnvironment({
    required String apiBaseUrl,
    required String projectId,
  }) {
    if (projectId != stagingProjectId) {
      throw StateError(
          'Staging Reels API configuration requires staging project $stagingProjectId');
    }
    final normalized = _normalizeHttpsBase(apiBaseUrl);
    if (normalized == productionApiBaseUrl || normalized.contains('aqar-9f3f9')) {
      throw StateError('Staging environment cannot bind to Production Reels Worker');
    }
    _configuredStagingApiBaseUrl = normalized;
  }

  /// Resolves and strictly isolates Production vs Staging Reels API destinations.
  static String resolveApiBaseUrl({
    String? flavor,
    String? projectId,
    String? overrideUrl,
  }) {
    final effectiveFlavor = flavor ?? appFlavor;
    final effectiveProject = projectId ?? _activeFirebaseProjectId();
    final isStaging = effectiveFlavor == 'bookingsStaging' ||
        effectiveProject == stagingProjectId;

    if (isStaging) {
      final raw = (overrideUrl != null && overrideUrl.trim().isNotEmpty)
          ? overrideUrl.trim()
          : (_envApiBaseUrl.isNotEmpty
              ? _envApiBaseUrl.trim()
              : (_configuredStagingApiBaseUrl ?? ''));
      if (raw.isEmpty) {
        throw StateError('STAGING_REELS_API_URL must be configured for Staging');
      }
      final normalized = _normalizeHttpsBase(raw);
      if (normalized == productionApiBaseUrl ||
          normalized.contains(productionProjectId)) {
        throw StateError(
            'Staging build cannot direct Reels traffic to Production Worker');
      }
      return normalized;
    }

    final rawOverride = (overrideUrl ?? _envApiBaseUrl).trim();
    if (rawOverride.isNotEmpty) {
      final normalizedOverride = _normalizeHttpsBase(rawOverride);
      if (normalizedOverride != productionApiBaseUrl) {
        throw StateError(
            'Production build cannot override Reels API to non-production URL: $normalizedOverride');
      }
    }
    if (effectiveProject != null &&
        effectiveProject.isNotEmpty &&
        effectiveProject != productionProjectId) {
      throw StateError(
          'Production Reels resolution rejected non-production Firebase project: $effectiveProject');
    }
    return productionApiBaseUrl;
  }

  static String _normalizeHttpsBase(String url) {
    final trimmed = url.trim().replaceAll(RegExp(r'/+$'), '');
    final uri = Uri.tryParse(trimmed);
    if (uri == null ||
        uri.scheme != 'https' ||
        uri.host.isEmpty ||
        uri.hasQuery ||
        uri.fragment.isNotEmpty) {
      throw StateError('REELS_API_BASE_URL must be a clean HTTPS origin');
    }
    return trimmed;
  }

  static String? _activeFirebaseProjectId() {
    try {
      return Firebase.apps.isEmpty ? null : Firebase.app().options.projectId;
    } catch (_) {
      return null;
    }
  }

  static String get _apiBaseUrl => resolveApiBaseUrl();
  String get apiBaseUrl => _apiBaseUrl;

  @visibleForTesting
  static ReelSettingsModel? testSettingsOverride;

  @visibleForTesting
  static String? testAuthTokenOverride;

  @visibleForTesting
  static String? testApiBaseUrlOverride;

  /// Loads `settings/reels` from Firestore with a short in-memory TTL cache.
  Future<ReelSettingsModel> getSettings({bool forceRefresh = false}) async {
    if (testSettingsOverride != null) {
      return testSettingsOverride!;
    }
    final now = DateTime.now();
    if (!forceRefresh &&
        _cachedSettings != null &&
        _settingsCachedAt != null &&
        now.difference(_settingsCachedAt!) < _settingsTtl) {
      return _cachedSettings!;
    }
    try {
      final doc = await _db.collection('settings').doc('reels').get();
      final model = ReelSettingsModel.fromMap(doc.data());
      _cachedSettings = model;
      _settingsCachedAt = now;
      return model;
    } catch (_) {
      return _cachedSettings ?? ReelSettingsModel.defaults;
    }
  }

  /// Watches `settings/reels` live and refreshes the service cache.
  Stream<ReelSettingsModel> watchSettings() {
    return _db
        .collection('settings')
        .doc('reels')
        .snapshots()
        .map((snap) {
      final model = ReelSettingsModel.fromMap(snap.data());
      _cachedSettings = model;
      _settingsCachedAt = DateTime.now();
      return model;
    });
  }

  /// Persists validated reel settings to `settings/reels` and updates cache.
  Future<ReelSettingsModel> saveSettings(ReelSettingsModel settings) async {
    final payload = settings.toFirestoreMap();
    await _db.collection('settings').doc('reels').set({
      ...payload,
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
    final normalized = ReelSettingsModel.fromMap(payload);
    _cachedSettings = normalized;
    _settingsCachedAt = DateTime.now();
    return normalized;
  }

  Query<Map<String, dynamic>> get publicQuery => _db
      .collection('reels')
      .where('status', whereIn: ['published', 'scheduled'])
      .orderBy('isPinned', descending: true)
      .orderBy('sortOrder')
      .orderBy('publishAt', descending: true);

  ReelFeedController createFeed() => ReelFeedController(this);

  Future<bool> _visibleToViewer(ReelModel reel) async {
    if (!reel.isCurrentlyVisible) return false;
    try {
      for (final entry in {
        'properties': reel.propertyId,
        'offices': reel.officeId
      }.entries) {
        if (entry.value == null || entry.value!.isEmpty) continue;
        final doc =
            await DocumentReadCache.instance.get('${entry.key}/${entry.value}');
        if (!doc.exists) return false;
        UserBlocks.instance.rememberTarget(doc.reference.path, doc.data()!);
        if (UserBlocks.instance.hides(doc.data()!)) return false;
        if (entry.key == 'properties' && doc.data()?['status'] != 'approved') {
          return false;
        }
        if (entry.key == 'offices' && doc.data()?['status'] != 'active') {
          return false;
        }
      }
      return !UserBlocks.instance.hides({
        'propertySnapshot': reel.propertySnapshot,
        'officeSnapshot': reel.officeSnapshot
      });
    } catch (_) {
      return false;
    }
  }

  Stream<List<ReelModel>> adminReels() => _db
      .collection('reels')
      .orderBy('updatedAt', descending: true)
      .snapshots()
      .map((snapshot) => snapshot.docs.map(ReelModel.fromDocument).toList());

  Future<void> track(String reelId, String event,
      {Map<String, dynamic>? data}) async {
    if (_apiBaseUrl.isEmpty || reelId.isEmpty || reelId.startsWith('banner_')) {
      return;
    }
    try {
      await _post(
          '/event',
          {
            'reelId': reelId,
            'event': event,
            'data': data ?? const <String, dynamic>{}
          },
          authenticated: false);
    } catch (_) {
      // Analytics tracking must never crash playback or UI interaction.
    }
  }

  String _interactionId(String reelId) {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) throw StateError('AUTH_REQUIRED');
    return '${uid}_$reelId';
  }

  Stream<bool> liked(String reelId) {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) return Stream.value(false);
    return _db
        .collection('reel_likes')
        .doc('${uid}_$reelId')
        .snapshots()
        .map((d) => d.exists);
  }

  Stream<bool> saved(String reelId) {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) return Stream.value(false);
    return _db
        .collection('reel_saves')
        .doc('${uid}_$reelId')
        .snapshots()
        .map((d) => d.exists);
  }

  Stream<List<ReelModel>> savedReels() {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) return Stream.value(const []);
    return _db
        .collection('reel_saves')
        .where('userId', isEqualTo: uid)
        .safeSnapshots()
        .asyncMap((snapshot) async {
      final reels = await Future.wait(snapshot.docs.map((save) async {
        final reelId = (save.data()['reelId'] ?? '').toString();
        if (reelId.isEmpty) return null;
        try {
          final reel = await _db.collection('reels').doc(reelId).get();
          if (!reel.exists) return null;
          final model = ReelModel.fromDocument(reel);
          return await _visibleToViewer(model) ? model : null;
        } catch (_) {
          return null;
        }
      }));
      return reels
          .whereType<ReelModel>()
          .where((reel) => reel.isCurrentlyVisible)
          .toList();
    });
  }

  Future<void> toggleLike(String reelId) => _toggle('like', reelId);
  Future<void> toggleSave(String reelId) => _toggle('save', reelId);

  Future<void> deleteReel(String reelId) async {
    await _post('/delete', {'reelId': reelId});
  }

  Future<void> _toggle(String type, String reelId) async {
    _interactionId(reelId);
    await _post('/interaction', {'reelId': reelId, 'type': type});
  }

  Future<void> report(ReelModel reel, String reason, String details) async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) throw StateError('AUTH_REQUIRED');
    await _post('/report', {
      'reelId': reel.id,
      'reelTitle': reel.title,
      'thumbnailUrl': reel.thumbnailUrl,
      'reason': reason,
      'details': details.trim()
    });
  }

  @visibleForTesting
  static Future<http.StreamedResponse> Function(http.BaseRequest request)?
      testHttpSender;

  @visibleForTesting
  static bool enforceStrictPreUploadCheckInTests = false;

  final Map<String, String> _pendingUploadIdsByUrl = <String, String>{};

  /// Removes a temporary picker/cache video file after upload or cancellation,
  /// without ever touching files outside the app's temp/cache directories.
  static Future<void> cleanupTempVideoFile(File? file) async {
    if (file == null) return;
    try {
      final path = file.path.trim();
      if (path.isEmpty) return;
      final normalized = path.replaceAll('\\', '/').toLowerCase();
      final sysTemp =
          Directory.systemTemp.path.replaceAll('\\', '/').toLowerCase();
      final inTempOrCache =
          normalized.startsWith(sysTemp) || normalized.contains('/cache/');
      if (!inTempOrCache) return;
      if (await file.exists()) {
        await file.delete();
      }
    } catch (_) {}
  }

  /// Streams a [File] from disk to the Reels Cloudflare Worker without buffering
  /// the entire payload in memory.
  Future<String> uploadVideoFile({
    required File file,
    String? fileName,
    String? contentType,
    String? propertyId,
    String? scope,
  }) async {
    if (!await file.exists()) {
      throw const ReelUploadException(
        code: 'empty_video',
        messageAr: 'ملف الفيديو المختار غير موجود أو تم نقله. أعد اختياره.',
      );
    }
    final byteLength = await file.length();
    final settings = await getSettings(forceRefresh: true);
    final effectiveName = (fileName != null && fileName.trim().isNotEmpty)
        ? fileName.trim()
        : file.path.split(RegExp(r'[\\/]')).last;
    if (testHttpSender == null || enforceStrictPreUploadCheckInTests) {
      await settings.assertValidVideoFile(
        file: file,
        fileName: effectiveName,
        scope: scope,
      );
    }
    return _uploadFromStream(
      byteLength: byteLength,
      openStream: file.openRead,
      fileName: effectiveName,
      contentType: contentType ?? '',
      propertyId: propertyId,
      scope: scope,
    );
  }

  Future<String> uploadVideo({
    required Uint8List bytes,
    required String fileName,
    required String contentType,
    String? propertyId,
    String? scope,
  }) {
    return _uploadFromStream(
      byteLength: bytes.length,
      openStream: () => Stream<List<int>>.value(bytes),
      fileName: fileName,
      contentType: contentType,
      propertyId: propertyId,
      scope: scope,
    );
  }

  Future<String> _uploadFromStream({
    required int byteLength,
    required Stream<List<int>> Function() openStream,
    required String fileName,
    required String contentType,
    String? propertyId,
    String? scope,
  }) async {
    final settings = await getSettings(forceRefresh: true);
    settings.assertValidVideo(
      byteLength: byteLength,
      fileName: fileName,
      scope: scope,
    );
    final effectiveBaseUrl = testApiBaseUrlOverride ?? _apiBaseUrl;
    if (effectiveBaseUrl.isEmpty) {
      throw const ReelUploadException(
        code: 'REELS_API_NOT_CONFIGURED',
        messageAr: 'خدمة رفع الفيديوهات غير مهيأة حالياً في التطبيق.',
      );
    }
    final token = testAuthTokenOverride ??
        await FirebaseAuth.instance.currentUser?.getIdToken();
    if (token == null) {
      throw const ReelUploadException(
        code: 'AUTH_REQUIRED',
        messageAr: 'يرجى تسجيل الدخول مجدداً قبل رفع الفيديو.',
      );
    }
    final resolvedType = ReelSettingsModel.resolveVideoContentType(
      fileName,
      fallbackMime: contentType,
    );
    final query = <String, String>{
      'fileName': fileName,
      if (scope != null && scope.trim().isNotEmpty) 'scope': scope.trim(),
      if (propertyId != null && propertyId.trim().isNotEmpty)
        'propertyId': propertyId.trim(),
    };
    final uri =
        Uri.parse('$effectiveBaseUrl/upload').replace(queryParameters: query);

    final int statusCode;
    final String responseBody;
    final client = testHttpSender == null ? http.Client() : null;
    try {
      final request = http.StreamedRequest('POST', uri)
        ..contentLength = byteLength
        ..headers['Content-Type'] = resolvedType
        ..headers['Authorization'] = 'Bearer $token';

      final Future<http.StreamedResponse> sendFuture =
          (testHttpSender ?? client!.send)(request);
      final Future<void> feedFuture = () async {
        try {
          await request.sink.addStream(openStream());
        } finally {
          await request.sink.close();
        }
      }().catchError((Object e) {
        debugPrint('Video stream feed ended early: $e');
      });

      final streamed = await sendFuture.timeout(const Duration(minutes: 3));
      statusCode = streamed.statusCode;
      responseBody = await streamed.stream.bytesToString();
      await feedFuture;
    } on TimeoutException {
      throw const ReelUploadException(
        code: 'upload_timeout',
        messageAr:
            'انتهت مهلة رفع الفيديو. تحقق من سرعة الاتصال بالإنترنت وحاول مجدداً.',
      );
    } catch (e) {
      if (e is ReelUploadException) rethrow;
      throw const ReelUploadException(
        code: 'network_error',
        messageAr:
            'تعذر الاتصال بخادم رفع الفيديو. تحقق من اتصال الإنترنت وحاول مجدداً.',
      );
    } finally {
      client?.close();
    }

    if (statusCode < 200 || statusCode >= 300) {
      String code = 'UPLOAD_FAILED_$statusCode';
      try {
        final err = jsonDecode(responseBody);
        if (err is Map && err['error'] is String) {
          code = '${err['error']}';
        }
      } catch (_) {}
      throw ReelSettingsModel.translateWorkerError(
        statusCode: statusCode,
        errorCode: code,
        byteLength: byteLength,
        settings: settings,
        scope: scope,
      );
    }
    final payload = jsonDecode(responseBody) as Map<String, dynamic>;
    final publicUrl = payload['publicUrl'] as String;
    final uploadId = payload['uploadId']?.toString().trim() ?? '';
    if (uploadId.isNotEmpty) {
      _pendingUploadIdsByUrl[publicUrl] = uploadId;
    }
    return publicUrl;
  }

  /// Marks a previously uploaded R2 object session as confirmed after Firestore
  /// persistence succeeds so `pending_video_uploads/{uploadId}` is cleared.
  Future<void> confirmUploadForUrl(String publicUrl) async {
    final effectiveBaseUrl = testApiBaseUrlOverride ?? _apiBaseUrl;
    final uploadId = _pendingUploadIdsByUrl.remove(publicUrl.trim());
    if (uploadId == null || uploadId.isEmpty || effectiveBaseUrl.isEmpty) {
      return;
    }
    try {
      await _post('/confirm-upload', {'uploadId': uploadId});
    } catch (e) {
      debugPrint('confirmUploadForUrl skipped: $e');
    }
  }

  Future<void> deletePropertyVideo({
    required String propertyId,
    required String videoUrl,
  }) async {
    if (_apiBaseUrl.isEmpty ||
        propertyId.trim().isEmpty ||
        videoUrl.trim().isEmpty) {
      return;
    }
    await _post('/delete-property-video', {
      'propertyId': propertyId.trim(),
      'videoUrl': videoUrl.trim(),
    });
  }

  /// Invokes the admin-only `/cleanup-orphans` Worker endpoint and returns
  /// bounded scan/deletion statistics.
  Future<Map<String, dynamic>> cleanupOrphanedVideos({int limit = 20}) async {
    return _post('/cleanup-orphans', {'limit': limit});
  }

  /// Removes an unlinked R2 video uploaded in the current flow if Firestore
  /// persistence fails or the user cancels, passing `uploadId` so the Worker
  /// atomically & idempotently rolls back the reserved daily upload quota.
  Future<void> deleteUnlinkedVideo(
    String videoUrl, {
    String? uploadId,
    String? propertyId,
  }) async {
    final cleaned = videoUrl.trim();
    final effectiveBaseUrl = testApiBaseUrlOverride ?? _apiBaseUrl;
    if (effectiveBaseUrl.isEmpty || cleaned.isEmpty) return;
    final resolvedUploadId = (uploadId?.trim().isNotEmpty == true)
        ? uploadId!.trim()
        : _pendingUploadIdsByUrl[cleaned];
    await _post('/delete-unlinked-video', {
      'videoUrl': cleaned,
      if (resolvedUploadId != null && resolvedUploadId.isNotEmpty)
        'uploadId': resolvedUploadId,
      if (propertyId != null && propertyId.trim().isNotEmpty)
        'propertyId': propertyId.trim(),
    });
    _pendingUploadIdsByUrl.remove(cleaned);
  }

  /// Deletes a property document from Firestore and performs best-effort cleanup
  /// of its R2 video file when no other property or reel references it.
  Future<void> deletePropertyWithVideoCleanup({
    required DocumentReference<Map<String, dynamic>> propertyRef,
    String? videoUrl,
  }) async {
    var resolvedVideoUrl =
        videoUrl != null && videoUrl.trim().isNotEmpty ? videoUrl.trim() : null;
    if (resolvedVideoUrl == null) {
      try {
        final snap = await propertyRef.get();
        final raw = (snap.data()?['videoUrl'] ?? '').toString().trim();
        if (raw.isNotEmpty) resolvedVideoUrl = raw;
      } catch (_) {}
    }
    await propertyRef.delete();
    if (resolvedVideoUrl != null) {
      try {
        await deletePropertyVideo(
          propertyId: propertyRef.id,
          videoUrl: resolvedVideoUrl,
        );
      } catch (_) {
        // Best-effort R2 cleanup; Firestore deletion succeeded.
      }
    }
  }

  Future<Map<String, dynamic>> _post(String path, Map<String, dynamic> body,
      {bool authenticated = true}) async {
    final effectiveBaseUrl = testApiBaseUrlOverride ?? _apiBaseUrl;
    if (effectiveBaseUrl.isEmpty) throw StateError('REELS_API_NOT_CONFIGURED');
    final headers = <String, String>{'Content-Type': 'application/json'};
    if (authenticated) {
      final token = testAuthTokenOverride ??
          await FirebaseAuth.instance.currentUser?.getIdToken();
      if (token == null) throw StateError('AUTH_REQUIRED');
      headers['Authorization'] = 'Bearer $token';
    }
    if (testHttpSender != null) {
      final req = http.Request('POST', Uri.parse('$effectiveBaseUrl$path'))
        ..headers.addAll(headers)
        ..body = jsonEncode(body);
      final streamed = await testHttpSender!(req);
      final resBody = await streamed.stream.bytesToString();
      if (streamed.statusCode < 200 || streamed.statusCode >= 300) {
        throw StateError('REELS_API_FAILED_${streamed.statusCode}');
      }
      return jsonDecode(resBody) as Map<String, dynamic>;
    }
    final response = await http.post(Uri.parse('$effectiveBaseUrl$path'),
        headers: headers, body: jsonEncode(body));
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw StateError('REELS_API_FAILED_${response.statusCode}');
    }
    return jsonDecode(response.body) as Map<String, dynamic>;
  }
}

/// One bounded subscription survives swipes. More pages are explicit cursor
/// reads, and related-document reads share a short actor-scoped TTL cache.
class ReelFeedController extends ChangeNotifier {
  ReelFeedController(this.service) {
    pages = PagedQueryController(service.publicQuery, pageSize: 20, safe: true);
    pages.addListener(_validate);
    UserBlocks.instance.addListener(_onUserBlocksChanged);
    pages.start();
  }
  void _onUserBlocksChanged() {
    if (_disposed) return;
    _validate();
  }
  final ReelService service;
  late final PagedQueryController<Map<String, dynamic>> pages;
  List<ReelModel> reels = [];
  bool loaded = false;
  Object? error;
  ReelModel? _initial;

  final int _sessionSeed = DateTime.now().millisecondsSinceEpoch;
  List<({Map<String, dynamic> rawData, ReelModel ad})> _rawAdCandidates = [];
  List<ReelModel> _activeAds = [];
  bool _adsLoaded = false;

  @visibleForTesting
  Future<List<({String id, Map<String, dynamic> data})>> Function()?
      testBannersLoader;

  @visibleForTesting
  Future<bool> Function(ReelModel reel)? testVisibilityChecker;

  static String baseSponsoredAdId(String id) =>
      id.replaceFirst(RegExp(r'_\d+$'), '');

  /// Filters candidate sponsored banner ads using the exact same visibility,
  /// block, publication status, and schedule rules as organic reels.
  @visibleForTesting
  static Future<List<ReelModel>> filterVisibleAds(
    List<({Map<String, dynamic> rawData, ReelModel ad})> candidates, {
    required Future<bool> Function(ReelModel ad) isVisible,
    bool Function(Map<String, dynamic> rawData)? hidesRawData,
  }) async {
    if (candidates.isEmpty) return const [];
    final rawHideCheck = hidesRawData ?? UserBlocks.instance.hides;
    final checks = await Future.wait(candidates.map((candidate) async {
      if (!candidate.ad.isCurrentlyVisible) return null;
      if (rawHideCheck(candidate.rawData)) return null;
      try {
        return await isVisible(candidate.ad) ? candidate.ad : null;
      } catch (_) {
        return null;
      }
    }));
    return checks.whereType<ReelModel>().toList();
  }

  Future<void> _loadAds() async {
    if (_disposed || !UserBlocks.instance.ready) return;
    if (!_adsLoaded) {
      try {
        final rawDocs = testBannersLoader != null
            ? await testBannersLoader!()
            : (await FirebaseFirestore.instance
                    .collection('banners')
                    .where('isActive', isEqualTo: true)
                    .get())
                .docs
                .map((d) => (id: d.id, data: d.data()))
                .toList();
        if (_disposed) return;
        _rawAdCandidates = rawDocs
            .map((entry) => (
                  rawData: entry.data,
                  ad: ReelModel.fromBanner(entry.data, entry.id),
                ))
            .toList();
        _adsLoaded = true;
      } catch (_) {
        // Fail closed: do not expose unfiltered ads if banner loading fails.
        _activeAds = [];
        return;
      }
    }

    final checker = testVisibilityChecker ?? service._visibleToViewer;
    final filtered = await filterVisibleAds(
      _rawAdCandidates,
      isVisible: checker,
    );
    if (!_disposed) {
      _activeAds = filtered;
    }
  }

  List<ReelModel> _applySmartFeed(List<ReelModel> source) {
    if (source.isEmpty) return source;

    // 1. استخراج الريلز المثبتة للحفاظ على أولوية الإدارة بالأعلى
    final pinned = source.where((r) => r.isPinned).toList()
      ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));

    final nonPinned = source.where((r) => !r.isPinned).toList();

    // 2. التجميع الذكي حسب تصنيف العقار لتفادي التكرار الرتيب
    final Map<String, List<ReelModel>> groups = {};
    for (final reel in nonPinned) {
      final key = reel.category.isNotEmpty ? reel.category : 'عام';
      groups.putIfAbsent(key, () => []).add(reel);
    }

    // خلط محتوى كل فئة ببذرة الجلسة لضمان تنوع غير ثابت ومستقر أثناء التمرير
    final rng = Random(_sessionSeed);
    for (final group in groups.values) {
      group.shuffle(rng);
    }

    // 3. التوزيع التناوبي بين الفئات (Interleaving)
    final List<ReelModel> diverse = [];
    final keys = groups.keys.toList()..shuffle(rng);
    bool hasMore = true;
    int cycle = 0;
    while (hasMore) {
      hasMore = false;
      for (final key in keys) {
        final list = groups[key]!;
        if (cycle < list.length) {
          diverse.add(list[cycle]);
          hasMore = true;
        }
      }
      cycle++;
    }

    // 4. دمج الإعلانات الإدارية كل 4 ريلز مع منع التكرار
    final List<ReelModel> finalFeed = [];
    final seen = <String>{};

    void addReel(ReelModel r) {
      if (seen.add(r.id)) {
        finalFeed.add(r);
      }
    }

    for (final p in pinned) {
      addReel(p);
    }

    int adIndex = 0;
    int itemsSinceAd = 0;
    const int adInterval = 4;

    for (final item in diverse) {
      addReel(item);
      itemsSinceAd++;

      if (_activeAds.isNotEmpty && itemsSinceAd >= adInterval) {
        final ad = _activeAds[adIndex % _activeAds.length];
        final adInstance = ReelModel(
          id: '${ad.id}_${finalFeed.length}',
          title: ad.title,
          description: ad.description,
          videoUrl: ad.videoUrl,
          thumbnailUrl: ad.thumbnailUrl,
          qualityUrls: ad.qualityUrls,
          status: ad.status,
          targetType: ad.targetType,
          propertyId: ad.propertyId,
          officeId: ad.officeId,
          category: ad.category,
          tags: ad.tags,
          externalUrl: ad.externalUrl,
          ctaLabel: ad.ctaLabel,
          isPinned: false,
          isFeatured: false,
          isSponsored: true,
          publishAt: ad.publishAt,
          expiresAt: ad.expiresAt,
          sortOrder: ad.sortOrder,
          views: ad.views,
          completions: ad.completions,
          likes: ad.likes,
          saves: ad.saves,
          shares: ad.shares,
          propertyClicks: ad.propertyClicks,
          externalClicks: ad.externalClicks,
          reports: ad.reports,
          propertySnapshot: ad.propertySnapshot,
          officeSnapshot: ad.officeSnapshot,
        );
        addReel(adInstance);
        adIndex++;
        itemsSinceAd = 0;
      }
    }

    return finalFeed;
  }

  Future<void> includeInitial(String id) async {
    try {
      final doc = await DocumentReadCache.instance.get('reels/$id');
      if (!doc.exists || _disposed) return;
      final model = ReelModel.fromDocument(doc);
      if (await service._visibleToViewer(model) && !_disposed) {
        _initial = model;
        await _validate();
      }
    } catch (_) {/* Deleted/inaccessible deep links never widen the feed. */}
  }

  bool _disposed = false;
  int _revision = 0;
  Timer? _blocksTimeout;
  final Set<String> _orderedRealIds = <String>{};

  Future<void> _validate() async {
    final revision = ++_revision;
    error = pages.error;
    if (!UserBlocks.instance.ready) {
      _blocksTimeout ??= Timer(const Duration(seconds: 4), () {
        if (!_disposed && !UserBlocks.instance.ready && !loaded) {
          error = StateError('blocks_unavailable');
          loaded = true;
          notifyListeners();
        }
      });
      if (!_disposed) notifyListeners();
      return;
    }
    _blocksTimeout?.cancel();
    _blocksTimeout = null;
    if (pages.snapshot.hasData) {
      await _loadAds();
      final result = await Future.wait(pages.documents.map((doc) async {
        final reel = ReelModel.fromDocument(doc);
        final checker = testVisibilityChecker ?? service._visibleToViewer;
        return await checker(reel) ? reel : null;
      }));
      if (_disposed || revision != _revision) return;
      final visibleList = result.whereType<ReelModel>().toList();
      final visibleById = {for (final r in visibleList) r.id: r};
      final activeAdBaseIds = _activeAds.map((a) => a.id).toSet();

      if (reels.isEmpty) {
        reels = _applySmartFeed(visibleList);
        _orderedRealIds
          ..clear()
          ..addAll(visibleList.map((r) => r.id));
      } else {
        // Preserve already-rendered reel order during pagination/updates while
        // still purging any sponsored ads whose target/advertiser became blocked or inactive.
        final preserved = <ReelModel>[];
        for (final existing in reels) {
          if (existing.isSponsored) {
            if (activeAdBaseIds.contains(baseSponsoredAdId(existing.id))) {
              preserved.add(existing);
            }
          } else {
            final updated = visibleById[existing.id];
            if (updated != null) preserved.add(updated);
          }
        }
        final newlyAdded = visibleList
            .where((r) => !_orderedRealIds.contains(r.id))
            .toList();
        if (newlyAdded.isNotEmpty) {
          final appended = _applySmartFeed(newlyAdded);
          for (final r in appended) {
            if (r.isPinned) {
              preserved.insert(0, r);
            } else {
              preserved.add(r);
            }
          }
          _orderedRealIds.addAll(newlyAdded.map((r) => r.id));
        }
        reels = preserved;
      }

      if (_initial != null &&
          !reels.any((r) => r.id == _initial!.id) &&
          await service._visibleToViewer(_initial!) &&
          !_disposed &&
          revision == _revision) {
        reels.insert(0, _initial!);
        _orderedRealIds.add(_initial!.id);
      }
      if (_disposed || revision != _revision) return;
      loaded = true;
    }
    if (!_disposed) notifyListeners();
  }

  Future<void> loadMore() => pages.loadMore();
  Future<void> checkCurrent(ReelModel reel) async {
    // Recheck on activation; the short shared cache avoids repeated reads.
    // No timer, and deleted/blocked targets cannot remain playable forever.
    final visible = await service._visibleToViewer(reel);
    if (!_disposed && !visible) {
      reels.removeWhere((candidate) => candidate.id == reel.id);
      notifyListeners();
    }
  }

  Future<void> loadCategoryCatalog() async {
    // Preserve the old 100-record category catalogue, on demand only.
    for (var i = 0; i < 20 && !_disposed && pages.loadingMore; i++) {
      await Future.delayed(const Duration(milliseconds: 100));
    }
    while (!_disposed && pages.hasMore && pages.documents.length < 100) {
      if (pages.loadingMore) {
        await Future.delayed(const Duration(milliseconds: 100));
        continue;
      }
      await pages.loadMore();
      if (pages.error != null) return;
    }
    await _validate();
  }

  @override
  void dispose() {
    _disposed = true;
    _revision++;
    _blocksTimeout?.cancel();
    UserBlocks.instance.removeListener(_onUserBlocksChanged);
    pages.dispose();
    super.dispose();
  }
}
