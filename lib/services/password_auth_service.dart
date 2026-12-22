import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';

import 'fcm_service.dart';
import 'iraqi_phone_service.dart';
import 'user_service.dart';
import '../analytics/services/app_activity_service.dart';

class AuthFailure implements Exception {
  const AuthFailure(this.message);
  final String message;
  @override
  String toString() => message;
}

class PasswordAuthService {
  PasswordAuthService._();

  static final FirebaseAuth _auth = FirebaseAuth.instance;
  static final FirebaseFirestore _firestore = FirebaseFirestore.instance;

  static String internalEmailForPhone(String phone) {
    final normalized = IraqiPhoneService.normalize(phone);
    if (normalized == null) {
      throw const AuthFailure('رقم الهاتف العراقي غير صحيح');
    }
    return 'phone-${normalized.substring(1)}@login.aqar.invalid';
  }

  static String indexId(String value) {
    return base64Url
        .encode(utf8.encode(value.trim().toLowerCase()))
        .replaceAll('=', '');
  }

  /// Registers a password account strictly via Backend `createPasswordAccount`
  /// so `blocked_identity_hashes` and login indexes are enforced server-side
  /// before any user document or Firebase Auth record becomes active.
  static Future<UserCredential> register({
    required String name,
    required String phone,
    required String password,
    String? email,
    Future<String> Function({
      required String name,
      required String phone,
      required String email,
      required String password,
    })? createAccountFn,
    Future<UserCredential> Function(String authEmail, String password)? signInFn,
    Future<void> Function(User? user)? afterSignInFn,
  }) async {
    final cleanName = name.trim();
    if (cleanName.length < 3) {
      throw const AuthFailure('يرجى إدخال الاسم الكامل (3 أحرف على الأقل)');
    }
    final normalizedPhone = IraqiPhoneService.normalize(phone);
    if (normalizedPhone == null) {
      throw const AuthFailure('يرجى إدخال رقم هاتف عراقي صحيح');
    }
    final contactEmail = email?.trim().toLowerCase() ?? '';
    if (contactEmail.isNotEmpty && !_isValidEmail(contactEmail)) {
      throw const AuthFailure('البريد الإلكتروني غير صحيح');
    }
    if (password.length < 6) {
      throw const AuthFailure('كلمة المرور يجب أن تتضمن 6 أحرف على الأقل');
    }

    try {
      final authEmail = createAccountFn != null
          ? await createAccountFn(
              name: cleanName,
              phone: normalizedPhone,
              email: contactEmail,
              password: password,
            )
          : await _callCreatePasswordAccount(
              name: cleanName,
              phone: normalizedPhone,
              email: contactEmail,
              password: password,
            );

      final credential = signInFn != null
          ? await signInFn(authEmail, password)
          : await _auth.signInWithEmailAndPassword(
              email: authEmail,
              password: password,
            );

      if (afterSignInFn != null) {
        await afterSignInFn(credential.user);
      } else {
        await _afterSignIn(credential.user);
      }
      return credential;
    } on AuthFailure {
      rethrow;
    } on FirebaseFunctionsException catch (error) {
      throw AuthFailure(_functionsMessage(error));
    } on FirebaseAuthException catch (error) {
      throw AuthFailure(_authMessage(error));
    } catch (_) {
      throw const AuthFailure('تعذر إنشاء الحساب، يرجى المحاولة مجددًا');
    }
  }

  static Future<String> _callCreatePasswordAccount({
    required String name,
    required String phone,
    required String email,
    required String password,
  }) async {
    final res = await FirebaseFunctions.instance
        .httpsCallable('createPasswordAccount')
        .call({
      'name': name,
      'phone': phone,
      'email': email,
      'password': password,
    });
    final data = res.data is Map ? Map<String, dynamic>.from(res.data as Map) : const <String, dynamic>{};
    final authEmail = (data['authEmail'] ?? '').toString().trim();
    if (authEmail.isEmpty) {
      return internalEmailForPhone(phone);
    }
    return authEmail;
  }

  static String _functionsMessage(FirebaseFunctionsException error) {
    final msg = error.message?.trim() ?? '';
    switch (error.code) {
      case 'permission-denied':
        return msg.isNotEmpty
            ? msg
            : 'لا يمكن إنشاء الحساب أو إعادة التسجيل بهذه البيانات بسبب قيد حظر سابق';
      case 'already-exists':
        return msg.isNotEmpty ? msg : 'رقم الهاتف أو البريد الإلكتروني مستخدم مسبقًا';
      case 'invalid-argument':
        return msg.isNotEmpty ? msg : 'البيانات المدخلة غير صحيحة';
      case 'resource-exhausted':
        return msg.isNotEmpty ? msg : 'محاولات كثيرة، يرجى الانتظار والمحاولة لاحقًا';
      case 'failed-precondition':
        return msg.isNotEmpty ? msg : 'يتعذر إكمال التسجيل حالياً';
      default:
        return msg.isNotEmpty ? msg : 'تعذر إنشاء الحساب، يرجى المحاولة مجددًا';
    }
  }

  static Future<UserCredential> signIn({
    required String identifier,
    required String password,
    Future<String?> Function(String phone)? resolvePhoneFn,
    Future<String?> Function(String email)? resolveEmailFn,
    Future<UserCredential> Function(String authEmail, String password)? signInFn,
    Future<void> Function(User? user)? afterSignInFn,
  }) async {
    final input = identifier.trim();
    String authEmail;

    if (IraqiPhoneService.looksLikePhone(input)) {
      final phone = IraqiPhoneService.normalize(input);
      if (phone == null) {
        throw const AuthFailure('يرجى إدخال رقم هاتف عراقي صحيح');
      }
      final resolved = resolvePhoneFn != null
          ? await resolvePhoneFn(phone)
          : await _resolveServerIdentifier('resolvePhoneLogin', {'phone': phone});
      authEmail = (resolved != null && resolved.trim().isNotEmpty)
          ? resolved.trim()
          : internalEmailForPhone(phone);
      return _signInAndComplete(
        authEmail,
        password,
        signInFn: signInFn,
        afterSignInFn: afterSignInFn,
      );
    }

    final email = input.toLowerCase();
    if (!_isValidEmail(email)) {
      throw const AuthFailure(
          'أدخل رقم هاتف عراقي أو بريدًا إلكترونيًا صحيحًا');
    }
    final resolved = resolveEmailFn != null
        ? await resolveEmailFn(email)
        : await _resolveServerIdentifier('resolveEmailLogin', {'email': email});
    authEmail = (resolved != null && resolved.trim().isNotEmpty)
        ? resolved.trim()
        : email;
    return _signInAndComplete(
      authEmail,
      password,
      signInFn: signInFn,
      afterSignInFn: afterSignInFn,
    );
  }

  static Future<String?> _resolveServerIdentifier(
    String callableName,
    Map<String, dynamic> payload,
  ) async {
    try {
      final res = await FirebaseFunctions.instance
          .httpsCallable(callableName)
          .call(payload);
      final data = res.data is Map ? Map<String, dynamic>.from(res.data as Map) : const <String, dynamic>{};
      final authEmail = (data['authEmail'] ?? '').toString().trim();
      return authEmail.isNotEmpty ? authEmail : null;
    } on FirebaseFunctionsException catch (error) {
      if (error.code == 'resource-exhausted') {
        throw AuthFailure(_functionsMessage(error));
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  static Future<UserCredential> _signInAndComplete(
    String email,
    String password, {
    Future<UserCredential> Function(String authEmail, String password)? signInFn,
    Future<void> Function(User? user)? afterSignInFn,
  }) async {
    try {
      final credential = signInFn != null
          ? await signInFn(email, password)
          : await _auth.signInWithEmailAndPassword(
              email: email,
              password: password,
            );
      if (afterSignInFn != null) {
        await afterSignInFn(credential.user);
      } else {
        await _afterSignIn(credential.user);
      }
      return credential;
    } on AuthFailure {
      rethrow;
    } on FirebaseAuthException catch (error) {
      throw AuthFailure(_authMessage(error));
    }
  }

  static Future<void> _afterSignIn(User? user) async {
    if (user == null) return;
    final reference = _firestore.collection('users').doc(user.uid);
    final snapshot = await reference.get();
    if (!snapshot.exists || UserService.isAccountRestrictedData(snapshot.data())) {
      await AppActivityService.instance.signOut();
      throw const AuthFailure('تم إيقاف أو تقييد هذا الحساب، يرجى التواصل مع الإدارة');
    }
    await reference.set(
      {'lastLogin': FieldValue.serverTimestamp()},
      SetOptions(merge: true),
    );
    await FCMService.saveTokens();
  }

  static bool _isValidEmail(String value) {
    return RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(value);
  }

  static String _authMessage(FirebaseAuthException error) {
    switch (error.code) {
      case 'email-already-in-use':
        return 'رقم الهاتف مستخدم مسبقًا';
      case 'invalid-credential':
      case 'wrong-password':
      case 'user-not-found':
      case 'invalid-email':
        return 'رقم الهاتف أو البريد الإلكتروني أو كلمة المرور غير صحيحة';
      case 'weak-password':
        return 'كلمة المرور ضعيفة';
      case 'user-disabled':
        return 'تم إيقاف هذا الحساب، يرجى التواصل مع الإدارة';
      case 'too-many-requests':
        return 'محاولات كثيرة، يرجى الانتظار ثم المحاولة مجددًا';
      case 'network-request-failed':
        return 'تحقق من اتصال الإنترنت ثم حاول مجددًا';
      default:
        return 'تعذر تنفيذ العملية، يرجى المحاولة مجددًا';
    }
  }
}
