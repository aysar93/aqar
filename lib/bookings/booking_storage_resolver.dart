import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_storage/firebase_storage.dart';

import '../services/media_location.dart';

/// مرجع مركزي لتحديد Bucket ونسخة [FirebaseStorage] الصحيحة لخدمات الحجوزات.
///
/// في مشروع الإنتاج `aqar-9f3f9` يكون الـ Bucket الفعلي المفعّل هو
/// [MediaLocation.defaultBucket] (`aqar-9f3f9-media-canary`) وليس
/// `aqar-9f3f9.firebasestorage.app` أو `aqar-9f3f9.appspot.com`.
class BookingStorageResolver {
  /// تحديد اسم الـ Bucket الفعلي الصالح للرفع والقراءة حسب المشروع.
  static String effectiveBucketFor(String projectId, String? configuredBucket) {
    final pid = projectId.trim();
    final configured = configuredBucket?.trim() ?? '';
    if (pid == 'aqar-9f3f9' && MediaLocation.defaultBucket.isNotEmpty) {
      return MediaLocation.defaultBucket;
    }
    return configured;
  }

  /// استخراج اسم الـ Bucket الفعلي للتطبيق الحالي.
  static String currentBucket() {
    try {
      final app = Firebase.app();
      final effective = effectiveBucketFor(
        app.options.projectId,
        app.options.storageBucket,
      );
      if (effective.isNotEmpty) return effective;
    } catch (_) {}
    try {
      return FirebaseStorage.instance.bucket;
    } catch (_) {
      return '';
    }
  }

  /// إرجاع نسخة [FirebaseStorage] مرتبطة بالـ Bucket الفعلي المفعّل.
  static FirebaseStorage resolveStorage([FirebaseStorage? override]) {
    if (override != null) return override;
    try {
      final app = Firebase.app();
      final effectiveBucket = effectiveBucketFor(
        app.options.projectId,
        app.options.storageBucket,
      );
      if (effectiveBucket.isNotEmpty) {
        return FirebaseStorage.instanceFor(
          app: app,
          bucket: effectiveBucket.startsWith('gs://')
              ? effectiveBucket
              : 'gs://$effectiveBucket',
        );
      }
    } catch (_) {}
    return FirebaseStorage.instance;
  }

  /// إنشاء [Reference] من مسار نسبي أو رابط `gs://` / `https://` على الـ Bucket الصحيح.
  static Reference refFor(String pathOrUrl, [FirebaseStorage? override]) {
    final trimmed = pathOrUrl.trim();
    final client = resolveStorage(override);
    if (trimmed.startsWith('gs://') ||
        trimmed.startsWith('https://') ||
        trimmed.startsWith('http://')) {
      return client.refFromURL(trimmed);
    }
    return client.ref(trimmed);
  }
}
