import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/foundation.dart' show debugPrint;

import '../booking_storage_resolver.dart';

/// نتيجة التحقق من صلاحية رفع ريلز الحجوزات لحساب الإدارة.
class BookingReelUploadAccessResult {
  final bool allowed;
  final String? errorMessage;

  const BookingReelUploadAccessResult.allowed()
      : allowed = true,
        errorMessage = null;

  const BookingReelUploadAccessResult.denied(this.errorMessage)
      : allowed = false;
}

/// نتيجة التحقق من ملف الفيديو قبل رفعه.
class BookingReelVideoValidation {
  final bool isValid;
  final String? errorMessage;

  const BookingReelVideoValidation.valid()
      : isValid = true,
        errorMessage = null;

  const BookingReelVideoValidation.invalid(this.errorMessage) : isValid = false;
}

/// نتيجة رفع فيديو ريل الحجوزات إلى Firebase Storage.
class BookingReelUploadResult {
  final String downloadUrl;
  final String storagePath;
  final String fileName;
  final int sizeBytes;

  const BookingReelUploadResult({
    required this.downloadUrl,
    required this.storagePath,
    required this.fileName,
    required this.sizeBytes,
  });
}

/// خدمة معزولة تماماً لإدارة رفع وحذف فيديوهات ريلز الحجوزات.
/// تستخدم مسار Firebase Storage المخصص:
/// `booking_reels_media/{venueId}/{authorUid}/{fileName}`
/// ولا تلمس مساحة تخزين ريلز العقارات (Cloudflare R2) بأي شكل.
class BookingReelMediaService {
  /// الحد الأقصى لحجم الفيديو وفق قواعد Storage (50 ميجابايت).
  static const int maxVideoBytes = 50 * 1024 * 1024;

  /// الصيغ المدعومة وفق قواعد Storage (`video/mp4`).
  static const Set<String> allowedExtensions = {'mp4'};

  /// التحقق من اسم الملف وصيغته وحجمه قبل بدء الرفع.
  static BookingReelVideoValidation validateVideoFile({
    required String fileName,
    required int sizeBytes,
  }) {
    if (sizeBytes <= 0) {
      return const BookingReelVideoValidation.invalid(
        'الملف المختار فارغ أو تالف ولا يمكن رفعه.',
      );
    }
    if (sizeBytes > maxVideoBytes) {
      return const BookingReelVideoValidation.invalid(
        'حجم الفيديو يتجاوز الحد المسموح (50 ميجابايت كحد أقصى).',
      );
    }
    final ext = fileExtension(fileName);
    if (!allowedExtensions.contains(ext)) {
      return const BookingReelVideoValidation.invalid(
        'صيغة الفيديو غير مدعومة؛ يرجى اختيار ملف MP4.',
      );
    }
    return const BookingReelVideoValidation.valid();
  }

  /// التحقق من أن الرابط الخارجي رابط ويب صالح وليس مساراً محلياً على الجهاز.
  static String? validateExternalVideoUrl(String? raw) {
    final value = raw?.trim() ?? '';
    if (value.isEmpty) {
      return 'رابط الفيديو مطلوب';
    }
    final uri = Uri.tryParse(value);
    if (uri == null ||
        !uri.hasScheme ||
        (uri.scheme != 'https' && uri.scheme != 'http') ||
        uri.host.isEmpty) {
      return 'الرابط غير صحيح — يجب أن يبدأ بـ https://';
    }
    return null;
  }

  /// بناء مسار تخزين معزول متوافق مع `storage.rules`:
  /// `booking_reels_media/{venueId}/{authorUid}/{fileName}`
  static String buildStoragePath({
    required String venueId,
    required String authorUid,
    int? timestampMs,
  }) {
    final safeVenue = venueId.trim().isEmpty
        ? 'admin_reels'
        : venueId.trim().replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');
    final safeUid = authorUid.trim().isEmpty
        ? 'admin'
        : authorUid.trim().replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');
    final ts = timestampMs ?? DateTime.now().millisecondsSinceEpoch;
    return 'booking_reels_media/$safeVenue/$safeUid/reel_$ts.mp4';
  }

  /// استخراج اسم الملف من المسار دون الاعتماد على حزمة خارجية.
  static String fileBaseName(String filePath) {
    final parts = filePath.split(RegExp(r'[/\\]')).where((e) => e.isNotEmpty);
    return parts.isEmpty ? filePath : parts.last;
  }

  /// استخراج الامتداد بالأحرف الصغيرة دون النقطة.
  static String fileExtension(String fileName) {
    final base = fileBaseName(fileName);
    final dot = base.lastIndexOf('.');
    if (dot < 0 || dot == base.length - 1) return '';
    return base.substring(dot + 1).toLowerCase();
  }

  /// تنسيق حجم الملف للعرض للمستخدم.
  static String formatBytes(int bytes) {
    if (bytes <= 0) return '0 KB';
    final mb = bytes / (1024 * 1024);
    if (mb >= 1) return '${mb.toStringAsFixed(1)} MB';
    final kb = bytes / 1024;
    return '${kb.toStringAsFixed(0)} KB';
  }

  /// تنسيق مدة الفيديو للعرض للمستخدم.
  static String formatDuration(Duration? duration) {
    if (duration == null || duration <= Duration.zero) return '--:--';
    final minutes = duration.inMinutes.remainder(60).toString().padLeft(2, '0');
    final seconds = duration.inSeconds.remainder(60).toString().padLeft(2, '0');
    if (duration.inHours > 0) {
      return '${duration.inHours}:$minutes:$seconds';
    }
    return '$minutes:$seconds';
  }

  /// تحديد الـ Bucket الفعلي الصالح للرفع حسب المشروع.
  /// في مشروع الإنتاج aqar-9f3f9 الـ Bucket الفعلي المفعّل هو MediaLocation.defaultBucket
  /// لأن aqar-9f3f9.firebasestorage.app و aqar-9f3f9.appspot.com غير مفعّلين (404).
  static String effectiveBucketFor(String projectId, String? configuredBucket) =>
      BookingStorageResolver.effectiveBucketFor(projectId, configuredBucket);

  /// الحصول على نسخة FirebaseStorage المرتبطة بنفس التطبيق والـ Bucket الفعلي المفعّل.
  static FirebaseStorage resolveStorage() =>
      BookingStorageResolver.resolveStorage();

  /// التحقق الموحد من صلاحية الإدارة لرفع ريلز الحجوزات وفق مصدر الحقيقة في Firestore (`users/{uid}.isAdmin == true`).
  static Future<BookingReelUploadAccessResult> verifyAdminUploadAccess({
    FirebaseAuth? auth,
    FirebaseFirestore? firestore,
  }) async {
    final authClient = auth ?? FirebaseAuth.instance;
    final user = authClient.currentUser;
    if (user == null || user.isAnonymous) {
      return const BookingReelUploadAccessResult.denied(
        'انتهت جلسة الدخول؛ يرجى تسجيل الدخول بحساب إداري قبل رفع الفيديو.',
      );
    }

    try {
      final token = await user.getIdToken(true);
      if (token == null || token.isEmpty) {
        return const BookingReelUploadAccessResult.denied(
          'تعذر التحقق من جلسة الدخول؛ يرجى إعادة تسجيل الدخول.',
        );
      }
    } catch (_) {
      return const BookingReelUploadAccessResult.denied(
        'انتهت صلاحية جلسة الدخول؛ يرجى إعادة تسجيل الدخول ثم المحاولة.',
      );
    }

    try {
      final fs = firestore ?? FirebaseFirestore.instance;
      final userDoc = await fs.collection('users').doc(user.uid).get();
      final data = userDoc.data();
      if (!userDoc.exists || data == null) {
        return const BookingReelUploadAccessResult.denied(
          'ليست لديك صلاحية رفع فيديو ريلز الحجوزات؛ سجل المستخدم غير موجود.',
        );
      }
      if (data['isBlocked'] == true) {
        return const BookingReelUploadAccessResult.denied(
          'الحساب محظور ولا يمكنه رفع ريلز الحجوزات.',
        );
      }
      if (data['isAdmin'] != true) {
        return const BookingReelUploadAccessResult.denied(
          'ليست لديك صلاحية رفع فيديو ريلز الحجوزات؛ يجب أن يملك الحساب صلاحية الإدارة (isAdmin) في قاعدة البيانات.',
        );
      }
      return const BookingReelUploadAccessResult.allowed();
    } on FirebaseException catch (e) {
      if (e.code == 'permission-denied' || e.code == 'unauthenticated') {
        return const BookingReelUploadAccessResult.denied(
          'ليست لديك صلاحية رفع فيديو ريلز الحجوزات؛ تعذر التحقق من صلاحية الإدارة.',
        );
      }
      return BookingReelUploadAccessResult.denied(
        'تعذر التحقق من صلاحية الإدارة (${e.code}): تحقق من اتصال الشبكة.',
      );
    } catch (_) {
      return const BookingReelUploadAccessResult.denied(
        'تعذر التحقق من صلاحية الإدارة؛ تحقق من اتصال الشبكة ثم أعد المحاولة.',
      );
    }
  }

  /// بدء مهمة رفع الفيديو إلى Firebase Storage مع متابعة التقدم.
  static UploadTask startUploadTask({
    required File file,
    required String storagePath,
    FirebaseStorage? storage,
  }) {
    final client = storage ?? resolveStorage();
    String projectId = 'unknown';
    try {
      projectId = client.app.options.projectId;
    } catch (_) {}
    debugPrint(
      'BookingReelUpload start: project=$projectId, bucket=${client.bucket}, path=$storagePath',
    );
    final ref = client.ref(storagePath);
    return ref.putFile(
      file,
      SettableMetadata(contentType: 'video/mp4'),
    );
  }

  /// جلب رابط التنزيل من نفس المرجع مع إعادة محاولة سريعة عند التأخر اللحظي.
  static Future<String> fetchDownloadUrlWithRetry(Reference ref) async {
    const delays = [
      Duration(milliseconds: 500),
      Duration(milliseconds: 1000),
    ];
    for (var attempt = 0; attempt <= delays.length; attempt++) {
      try {
        final url = await ref.getDownloadURL();
        final host = Uri.tryParse(url)?.host ?? '';
        debugPrint(
          'BookingReelUpload getDownloadURL ok: bucket=${ref.bucket}, path=${ref.fullPath}, host=$host',
        );
        return url;
      } on FirebaseException catch (e) {
        if (e.code == 'object-not-found' && attempt < delays.length) {
          debugPrint(
            'BookingReelUpload getDownloadURL retry #${attempt + 1}: bucket=${ref.bucket}, path=${ref.fullPath}',
          );
          await Future<void>.delayed(delays[attempt]);
          continue;
        }
        rethrow;
      }
    }
    throw FirebaseException(
      plugin: 'firebase_storage',
      code: 'object-not-found',
      message: 'تعذر جلب رابط التنزيل بعد عدة محاولات.',
    );
  }

  /// تحويل أخطاء Firebase Storage إلى رسالة عربية واضحة مع إبقاء التفاصيل التقنية في السجل.
  static String friendlyUploadError(
    FirebaseException e, {
    bool verifiedAdmin = false,
  }) {
    debugPrint(
      'BookingReelUpload error: code=${e.code}, message=${e.message}, verifiedAdmin=$verifiedAdmin',
    );
    switch (e.code) {
      case 'object-not-found':
        return 'تعذر العثور على ملف الفيديو في مساحة التخزين (object-not-found). تحقق من صلاحيات حساب الإدارة واتصال الشبكة ثم أعد المحاولة.';
      case 'unauthorized':
      case 'permission-denied':
        if (verifiedAdmin) {
          return 'تم التحقق من أن الحساب إداري في قاعدة البيانات، لكن قواعد Firebase Storage على مساحة التخزين رفضت الرفع (unauthorized). يرجى التأكد من نشر قواعد storage.rules على الـ Bucket الفعلي.';
        }
        return 'ليست لديك صلاحية رفع فيديو ريلز الحجوزات؛ تأكد من تسجيل الدخول بحساب إداري.';
      case 'unauthenticated':
        return 'انتهت جلسة الدخول؛ يرجى إعادة تسجيل الدخول ثم المحاولة.';
      case 'retry-limit-exceeded':
      case 'network-request-failed':
        return 'انقطع الاتصال أثناء رفع الفيديو؛ تحقق من الإنترنت وأعد المحاولة.';
      default:
        return 'فشل رفع الفيديو (${e.code}): ${e.message ?? "خطأ غير متوقع"}';
    }
  }

  /// حذف ملف فيديو سابق من مساحة `booking_reels_media/` فقط.
  /// لا يمس أي مسارات أخرى ولا يفشل العملية الرئيسية عند تعذر الحذف.
  static Future<void> deleteStorageObjectIfOwned(String? storagePath) async {
    final path = storagePath?.trim() ?? '';
    if (path.isEmpty || !path.startsWith('booking_reels_media/')) {
      return;
    }
    try {
      await resolveStorage().ref(path).delete();
    } catch (_) {
      // تجاهل أخطاء الحذف غير الحرجة (مثل عدم وجود الملف مسبقاً)
    }
  }
}
