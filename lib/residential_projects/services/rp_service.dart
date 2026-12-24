import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import '../models/rp_models.dart';

typedef RpCallableFn = Future<Map<String, dynamic>> Function(
    String name, Map<String, dynamic> payload);

class RpService {
  RpService({RpCallableFn? callOverride}) : _callOverride = callOverride;

  final RpCallableFn? _callOverride;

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
