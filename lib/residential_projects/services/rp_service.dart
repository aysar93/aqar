import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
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

class RpService {
  RpService({
    RpCallableFn? callOverride,
    RpBuildingsFetchFn? fetchBuildingsOverride,
    RpFloorsFetchFn? fetchFloorsOverride,
    RpUnitsFetchFn? fetchUnitsOverride,
    RpMessagesFetchFn? fetchMessagesOverride,
  })  : _callOverride = callOverride,
        _fetchBuildingsOverride = fetchBuildingsOverride,
        _fetchFloorsOverride = fetchFloorsOverride,
        _fetchUnitsOverride = fetchUnitsOverride,
        _fetchMessagesOverride = fetchMessagesOverride;

  final RpCallableFn? _callOverride;
  final RpBuildingsFetchFn? _fetchBuildingsOverride;
  final RpFloorsFetchFn? _fetchFloorsOverride;
  final RpUnitsFetchFn? _fetchUnitsOverride;
  final RpMessagesFetchFn? _fetchMessagesOverride;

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
        .limit(limit)
        .get();
    return snap.docs
        .map((d) => RpUnit.fromMap(d.data()))
        .where((u) => u.status != 'unlisted')
        .toList();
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
  }) =>
      _call('rpSendMediationMessage', {
        'requestId': requestId,
        'channel': channel,
        'text': text,
        'isInternalNote': isInternalNote,
        if (attachmentName != null) 'attachmentName': attachmentName,
        if (attachmentPath != null) 'attachmentPath': attachmentPath,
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
}
