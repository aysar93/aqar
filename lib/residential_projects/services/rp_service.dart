import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:share_plus/share_plus.dart';
import '../../services/favorites_service.dart';
import '../models/rp_models.dart';

typedef RpCallableFn = Future<Map<String, dynamic>> Function(
    String name, Map<String, dynamic> payload);
typedef RpBuildingsFetchFn = Future<List<RpBuilding>> Function(
    String projectId);
typedef RpFloorsFetchFn = Future<List<RpFloor>> Function(
    String projectId, String buildingId);
typedef RpUnitsFetchFn = Future<List<RpUnit>> Function(
    String projectId, String? buildingId, String? floorId);
typedef RpMessagesFetchFn = Future<List<RpMediationMessage>> Function({
  required String requestId,
  String? channel,
  bool onlyApprovedNonInternal,
  int limit,
  int? beforeCreatedAtMs,
});

typedef RpBannersFetchFn = Future<List<RpBanner>> Function(bool includeInactive);
typedef RpSalesCenterFetchFn = Future<RpSalesCenterSettings> Function(
    String? projectId);
typedef RpFavoriteToggleFn = Future<bool> Function(String projectId);
typedef RpFavoriteCheckFn = Future<bool> Function(String projectId);
typedef RpShareFn = Future<void> Function(String text, String? subject);

class RpService {
  RpService({
    RpCallableFn? callOverride,
    RpBuildingsFetchFn? fetchBuildingsOverride,
    RpFloorsFetchFn? fetchFloorsOverride,
    RpUnitsFetchFn? fetchUnitsOverride,
    RpMessagesFetchFn? fetchMessagesOverride,
    RpBannersFetchFn? fetchBannersOverride,
    RpSalesCenterFetchFn? fetchSalesCenterOverride,
    RpFavoriteToggleFn? toggleFavoriteOverride,
    RpFavoriteCheckFn? isFavoriteOverride,
    RpShareFn? shareOverride,
  })  : _callOverride = callOverride,
        _fetchBuildingsOverride = fetchBuildingsOverride,
        _fetchFloorsOverride = fetchFloorsOverride,
        _fetchUnitsOverride = fetchUnitsOverride,
        _fetchMessagesOverride = fetchMessagesOverride,
        _fetchBannersOverride = fetchBannersOverride,
        _fetchSalesCenterOverride = fetchSalesCenterOverride,
        _toggleFavoriteOverride = toggleFavoriteOverride,
        _isFavoriteOverride = isFavoriteOverride,
        _shareOverride = shareOverride;

  final RpCallableFn? _callOverride;
  final RpBuildingsFetchFn? _fetchBuildingsOverride;
  final RpFloorsFetchFn? _fetchFloorsOverride;
  final RpUnitsFetchFn? _fetchUnitsOverride;
  final RpMessagesFetchFn? _fetchMessagesOverride;
  final RpBannersFetchFn? _fetchBannersOverride;
  final RpSalesCenterFetchFn? _fetchSalesCenterOverride;
  final RpFavoriteToggleFn? _toggleFavoriteOverride;
  final RpFavoriteCheckFn? _isFavoriteOverride;
  final RpShareFn? _shareOverride;

  Future<Map<String, dynamic>> _call(
      String name, Map<String, dynamic> payload) async {
    final override = _callOverride;
    if (override != null) {
      return override(name, payload);
    }
    final callable = FirebaseFunctions.instance.httpsCallable(name);
    final res = await callable.call(payload);
    if (res.data is Map) {
      return Map<String, dynamic>.from(res.data as Map);
    }
    return {};
  }

  /// Paginated query of published projects only (never loads unbounded collections).
  Future<List<RpProject>> fetchPublishedProjects({
    int limit = 20,
    DocumentSnapshot? startAfter,
  }) async {
    Query<Map<String, dynamic>> q = FirebaseFirestore.instance
        .collection('rp_projects')
        .where('status', isEqualTo: 'published')
        .where('isVisible', isEqualTo: true)
        .limit(limit);
    if (startAfter != null) {
      q = q.startAfterDocument(startAfter);
    }
    final snap = await q.get();
    return snap.docs.map((d) => RpProject.fromMap(d.data())).toList();
  }

  Future<List<RpUnit>> fetchProjectUnits(String projectId,
      {int limit = 50}) async {
    final snap = await FirebaseFirestore.instance
        .collection('rp_units')
        .where('projectId', isEqualTo: projectId)
        .where('status',
            whereIn: const ['available', 'reserved', 'under_sale', 'sold'])
        .limit(limit)
        .get();
    return snap.docs.map((d) => RpUnit.fromMap(d.data())).toList();
  }

  Future<List<RpBuilding>> fetchProjectBuildings(String projectId,
      {int limit = 50}) async {
    final override = _fetchBuildingsOverride;
    if (override != null) {
      return override(projectId);
    }
    if (_callOverride != null) {
      return const [];
    }
    final snap = await FirebaseFirestore.instance
        .collection('rp_buildings')
        .where('projectId', isEqualTo: projectId)
        .limit(limit)
        .get();
    return snap.docs.map((d) => RpBuilding.fromMap(d.data())).toList();
  }

  Future<List<RpFloor>> fetchBuildingFloors(String projectId, String buildingId,
      {int limit = 100}) async {
    final override = _fetchFloorsOverride;
    if (override != null) {
      return override(projectId, buildingId);
    }
    if (_callOverride != null) {
      return const [];
    }
    final snap = await FirebaseFirestore.instance
        .collection('rp_floors')
        .where('projectId', isEqualTo: projectId)
        .where('buildingId', isEqualTo: buildingId)
        .limit(limit)
        .get();
    final list = snap.docs.map((d) => RpFloor.fromMap(d.data())).toList();
    list.sort((a, b) => a.floorNumber.compareTo(b.floorNumber));
    return list;
  }

  Future<List<RpUnit>> fetchProjectUnitsForManagement(
    String projectId, {
    String? buildingId,
    String? floorId,
    int limit = 100,
  }) async {
    final override = _fetchUnitsOverride;
    if (override != null) {
      return override(projectId, buildingId, floorId);
    }
    if (_callOverride != null) {
      return const [];
    }
    Query<Map<String, dynamic>> q = FirebaseFirestore.instance
        .collection('rp_units')
        .where('projectId', isEqualTo: projectId);
    if (buildingId != null && buildingId.isNotEmpty) {
      q = q.where('buildingId', isEqualTo: buildingId);
    }
    if (floorId != null && floorId.isNotEmpty) {
      q = q.where('floorId', isEqualTo: floorId);
    }
    final snap = await q.limit(limit).get();
    return snap.docs.map((d) => RpUnit.fromMap(d.data())).toList();
  }

  Future<List<RpMediationMessage>> fetchMediationMessages({
    required String requestId,
    String? channel,
    bool onlyApprovedNonInternal = false,
    int limit = 30,
    int? beforeCreatedAtMs,
  }) async {
    final override = _fetchMessagesOverride;
    if (override != null) {
      return override(
        requestId: requestId,
        channel: channel,
        onlyApprovedNonInternal: onlyApprovedNonInternal,
        limit: limit,
        beforeCreatedAtMs: beforeCreatedAtMs,
      );
    }
    if (_callOverride != null) {
      return const [];
    }
    Query<Map<String, dynamic>> q = FirebaseFirestore.instance
        .collection('rp_messages')
        .where('requestId', isEqualTo: requestId);
    if (channel != null && channel.isNotEmpty) {
      q = q.where('channel', isEqualTo: channel);
    }
    if (onlyApprovedNonInternal) {
      q = q
          .where('isInternalNote', isEqualTo: false)
          .where('moderationStatus', isEqualTo: 'approved');
    }
    final snap = await q.limit(limit * 2).get();
    var list = snap.docs.map((d) => RpMediationMessage.fromMap(d.data())).toList();
    if (beforeCreatedAtMs != null) {
      list = list
          .where((m) =>
              m.createdAtMs != null && m.createdAtMs! < beforeCreatedAtMs)
          .toList();
    }
    list.sort((a, b) => (a.createdAtMs ?? 0).compareTo(b.createdAtMs ?? 0));
    if (list.length > limit) {
      list = list.sublist(list.length - limit);
    }
    return list;
  }

  /// Fetch chronological correspondence log across a project, unit, or request.
  Future<List<RpMediationMessage>> fetchCorrespondenceLog({
    String? projectId,
    String? unitId,
    String? requestId,
    String? channel,
    bool onlyApprovedNonInternal = false,
    int limit = 60,
  }) async {
    final override = _fetchMessagesOverride;
    if (override != null) {
      return override(
        requestId: requestId ?? '',
        channel: channel,
        onlyApprovedNonInternal: onlyApprovedNonInternal,
        limit: limit,
      );
    }
    if (_callOverride != null) {
      return const [];
    }
    Query<Map<String, dynamic>> q =
        FirebaseFirestore.instance.collection('rp_messages');
    if (requestId != null && requestId.isNotEmpty) {
      q = q.where('requestId', isEqualTo: requestId);
    } else if (projectId != null && projectId.isNotEmpty) {
      q = q.where('projectId', isEqualTo: projectId);
    }
    if (channel != null && channel.isNotEmpty) {
      q = q.where('channel', isEqualTo: channel);
    }
    if (onlyApprovedNonInternal) {
      q = q
          .where('isInternalNote', isEqualTo: false)
          .where('moderationStatus', isEqualTo: 'approved');
    }
    final snap = await q.limit(limit * 2).get();
    var list =
        snap.docs.map((d) => RpMediationMessage.fromMap(d.data())).toList();
    if (unitId != null && unitId.isNotEmpty) {
      list = list.where((m) => m.unitId == unitId).toList();
    }
    list.sort((a, b) => (b.createdAtMs ?? 0).compareTo(a.createdAtMs ?? 0));
    if (list.length > limit) {
      list = list.sublist(0, limit);
    }
    return list;
  }

  Future<Map<String, dynamic>> saveProject(Map<String, dynamic> data) =>
      _call('rpSaveProject', data);

  Future<Map<String, dynamic>> assignProjectRole({
    required String targetUid,
    required String role,
    required List<String> projectIds,
    bool enabled = true,
  }) =>
      _call('rpAssignProjectRole', {
        'targetUid': targetUid,
        'role': role,
        'projectIds': projectIds,
        'enabled': enabled,
      });

  Future<Map<String, dynamic>> saveStructure(Map<String, dynamic> data) =>
      _call('rpSaveStructure', data);

  Future<Map<String, dynamic>> manageVerification(Map<String, dynamic> data) =>
      _call('rpManageVerification', data);

  Future<Map<String, dynamic>> submitMediationRequest(
          Map<String, dynamic> data) =>
      _call('rpSubmitMediationRequest', data);

  Future<Map<String, dynamic>> sendMediationMessage({
    required String requestId,
    required String channel,
    required String text,
    bool isInternalNote = false,
    String? attachmentName,
    String? attachmentPath,
    String eventType = 'message',
    String? clientEventId,
  }) =>
      _call('rpSendMediationMessage', {
        'requestId': requestId,
        'channel': channel,
        'text': text,
        'isInternalNote': isInternalNote,
        if (attachmentName != null) 'attachmentName': attachmentName,
        if (attachmentPath != null) 'attachmentPath': attachmentPath,
        'eventType': eventType,
        if (clientEventId != null && clientEventId.isNotEmpty)
          'clientEventId': clientEventId,
      });

  Future<Map<String, dynamic>> manageOffer(Map<String, dynamic> data) =>
      _call('rpManageOffer', data);

  Future<Map<String, dynamic>> manageReservation(Map<String, dynamic> data) =>
      _call('rpManageReservation', data);

  Future<Map<String, dynamic>> manageSaleAndCommission(
          Map<String, dynamic> data) =>
      _call('rpManageSaleAndCommission', data);

  Future<Map<String, dynamic>> manageDocumentAndComplaint(
          Map<String, dynamic> data) =>
      _call('rpManageDocumentAndComplaint', data);

  Future<Map<String, dynamic>> manageAppointment(Map<String, dynamic> data) =>
      _call('rpManageAppointment', data);

  Future<Map<String, dynamic>> getDashboardMetricsAndReports() =>
      _call('rpGetDashboardMetricsAndReports', {});

  Future<List<RpBanner>> fetchBanners({bool includeInactive = false}) async {
    final override = _fetchBannersOverride;
    if (override != null) return override(includeInactive);
    if (_callOverride != null) return const [];
    Query<Map<String, dynamic>> q =
        FirebaseFirestore.instance.collection('rp_banners');
    if (!includeInactive) {
      q = q.where('isActive', isEqualTo: true);
    }
    final snap = await q.limit(30).get();
    final list = snap.docs
        .map((d) => RpBanner.fromMap({...d.data(), 'bannerId': d.id}))
        .toList();
    list.sort((a, b) => a.order.compareTo(b.order));
    return list;
  }

  Future<Map<String, dynamic>> manageBanner(Map<String, dynamic> data) =>
      _call('rpManageBanner', data);

  Future<RpSalesCenterSettings> fetchSalesCenterSettings({
    String? projectId,
  }) async {
    final override = _fetchSalesCenterOverride;
    if (override != null) return override(projectId);
    if (_callOverride != null) return const RpSalesCenterSettings();
    final col = FirebaseFirestore.instance.collection('rp_settings');
    if (projectId != null && projectId.isNotEmpty) {
      final specific = await col.doc('sales_center_$projectId').get();
      if (specific.exists && specific.data() != null) {
        return RpSalesCenterSettings.fromMap(specific.data()!);
      }
    }
    final global = await col.doc('sales_center').get();
    if (global.exists && global.data() != null) {
      return RpSalesCenterSettings.fromMap(global.data()!);
    }
    return const RpSalesCenterSettings();
  }

  Future<Map<String, dynamic>> saveSalesCenterSettings(
          Map<String, dynamic> data) =>
      _call('rpSaveSalesCenterSettings', data);

  String projectShareUrl(String projectId) =>
      'https://aqarat-alanbar.web.app/project/?id=${Uri.encodeComponent(projectId)}';

  Future<void> shareProject(RpProject project) async {
    final url = projectShareUrl(project.projectId);
    final loc =
        '${project.city}${project.area.isNotEmpty ? ' - ${project.area}' : ''}';
    final text = '${project.name}\n$loc\n\nاكتشف التفاصيل على عقارات الأنبار:\n$url';
    final override = _shareOverride;
    if (override != null) {
      await override(text, project.name);
      return;
    }
    await Share.share(text, subject: project.name);
  }

  static String favoriteDocId(String projectId) => 'rp_$projectId';

  Future<bool> isProjectFavorite(String projectId) async {
    final override = _isFavoriteOverride;
    if (override != null) return override(projectId);
    if (_callOverride != null) return false;
    return FavoritesService.isFavorite(favoriteDocId(projectId));
  }

  /// Toggles favorite in Firestore `users/{uid}/favorites/rp_{projectId}`.
  /// Throws [StateError] when user is not signed in.
  Future<bool> toggleProjectFavorite(String projectId) async {
    final override = _toggleFavoriteOverride;
    if (override != null) return override(projectId);
    if (FirebaseAuth.instance.currentUser == null) {
      throw StateError('يرجى تسجيل الدخول أولاً لحفظ المفضلة');
    }
    final docId = favoriteDocId(projectId);
    await FavoritesService.toggleFavorite(docId);
    return FavoritesService.isFavorite(docId);
  }

  static String normalizeArabic(String input) {
    return RpContactGuard.normalizeArabicDigits(input)
        .toLowerCase()
        .replaceAll(RegExp(r'[\u064B-\u065F\u0670]'), '')
        .replaceAll('أ', 'ا')
        .replaceAll('إ', 'ا')
        .replaceAll('آ', 'ا')
        .replaceAll('ة', 'ه')
        .replaceAll('ى', 'ي')
        .trim();
  }
}
