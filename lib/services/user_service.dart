import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'fcm_service.dart';
import 'password_auth_service.dart';
import '../analytics/services/app_activity_service.dart';

class UserService {
  static final _users = FirebaseFirestore.instance.collection('users');

  static const Set<String> restrictedAccountStatuses = {
    'blocked',
    'suspended',
    'under_review',
    'pending_review',
    'disabled',
  };

  /// Matches Backend `evaluateAccountRestriction` so client gates consistently
  /// block temporary bans, disabled flags, and moderation holds before entering UI.
  static bool isAccountRestrictedData(
    Map<String, dynamic>? data, {
    DateTime? now,
  }) {
    if (data == null) return false;
    if (data['isBlocked'] == true || data['disabled'] == true) return true;
    final status = (data['accountStatus'] ??
            data['moderationStatus'] ??
            data['status'] ??
            '')
        .toString()
        .trim()
        .toLowerCase();
    if (status.isNotEmpty && restrictedAccountStatuses.contains(status)) {
      return true;
    }
    final nowMs = (now ?? DateTime.now()).millisecondsSinceEpoch;
    final untilMs = data['blockedUntilMs'];
    if (untilMs is num && untilMs.isFinite && untilMs.toInt() > nowMs) {
      return true;
    }
    final untilTs = data['blockedUntil'];
    if (untilTs is Timestamp && untilTs.millisecondsSinceEpoch > nowMs) {
      return true;
    }
    if (untilTs is DateTime && untilTs.millisecondsSinceEpoch > nowMs) {
      return true;
    }
    return false;
  }

  static Future<void> createUserIfNotExists(
    User user, {
    Future<void> Function()? completeFederatedFn,
  }) async {
    await createOrUpdateSocialUser(
      user,
      completeFederatedFn: completeFederatedFn,
    );
  }

  static Future<void> createOrUpdateSocialUser(
    User user, {
    Future<void> Function()? completeFederatedFn,
  }) async {
    try {
      if (completeFederatedFn != null) {
        await completeFederatedFn();
        return;
      }
      await FirebaseFunctions.instance
          .httpsCallable('completeFederatedSignIn')
          .call();
    } on FirebaseFunctionsException catch (e) {
      if (e.code == 'permission-denied') {
        throw AuthFailure(
          e.message?.trim().isNotEmpty == true
              ? e.message!
              : 'لا يمكن إنشاء الحساب أو الدخول بهذه البيانات بسبب قيد حظر فعال',
        );
      }
      if (e.code == 'already-exists') {
        throw AuthFailure(
          e.message?.trim().isNotEmpty == true
              ? e.message!
              : 'رقم الهاتف أو البريد الإلكتروني مستخدم بحساب آخر',
        );
      }
      throw AuthFailure(
        e.message?.trim().isNotEmpty == true
            ? e.message!
            : 'تعذر التحقق من الحساب في الخادم، يرجى المحاولة مجدداً',
      );
    }
  }

  static Future<void> completeSignIn(User user) async {
    final doc = await _users.doc(user.uid).get();
    if (!doc.exists || isAccountRestrictedData(doc.data())) {
      await AppActivityService.instance.signOut();
      throw const AuthFailure('تم إيقاف أو تقييد هذا الحساب، يرجى التواصل مع الإدارة');
    }
    await _users.doc(user.uid).set({
      'lastLogin': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
    await FCMService.saveTokens();
  }
}
