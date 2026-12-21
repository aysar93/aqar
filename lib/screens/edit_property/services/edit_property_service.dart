import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import '../../../analytics/services/app_activity_service.dart';
import '../../../reels/services/reel_service.dart';

import '../../../services/media_store.dart';
import '../models/edit_property_data.dart';

class EditPropertyService {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;

  // =========================
  // حفظ تعديلات العقار
  // =========================

  Future<void> updateProperty(
    EditPropertyData property,
  ) =>
      AppActivityService.instance.recordSuccessfulAction(() async {
        // =========================
        // 1. الاحتفاظ بالصور القديمة
        // =========================

        final List<String> finalImages =
            List<String>.from(property.existingImages);

        // =========================
        // 2. رفع الصور الجديدة فقط
        // =========================

        for (final image in property.newImages) {
          final uploadedUrl = await uploadMediaImage(image, purpose: MediaPurpose.property);

          if (uploadedUrl == null || uploadedUrl.isEmpty) {
            throw Exception(
              'تعذر رفع إحدى الصور الجديدة',
            );
          }

          finalImages.add(uploadedUrl);
        }

        // =========================
        // 2.2 رفع فيديو جديد إن وجد
        // =========================

        final String? previousVideoUrl =
            (property.initialVideoUrl?.trim().isNotEmpty == true)
                ? property.initialVideoUrl!.trim()
                : (property.videoUrl?.trim().isNotEmpty == true
                    ? property.videoUrl!.trim()
                    : null);
        final bool hadPreviousRemove = property.removeVideo;
        final bool shouldDeletePreviousVideo =
            previousVideoUrl != null &&
            (property.removeVideo || property.newVideo != null);
        String? uploadedNewVideoUrl;

        if (property.newVideo != null) {
          final file = property.newVideo!;
          final ext = ReelSettingsModel.extractExtension(file.path);
          final safeExt = ext.isNotEmpty ? ext : 'mp4';
          final fileName =
              'prop_edit_${DateTime.now().millisecondsSinceEpoch}.$safeExt';
          final url = await ReelService.instance.uploadVideoFile(
            file: file,
            fileName: fileName,
            contentType: ReelSettingsModel.resolveVideoContentType(fileName),
            scope: 'property',
            propertyId: property.docId,
          );
          uploadedNewVideoUrl = url;
          property.videoUrl = url;
          property.removeVideo = false;
        }

        // =========================
        // 3. تجهيز بيانات التحديث
        // =========================

        final updateData = prepareUpdatePayload(property, finalImages);

        // وقت آخر تعديل
        updateData['updatedAt'] = FieldValue.serverTimestamp();

        // =========================
        // 4. تحديث العقار الحالي (مع فحص تزامن الفيديو عند التغيير/الحذف)
        // =========================

        try {
          final propRef =
              _firestore.collection('properties').doc(property.docId);
          if (property.newVideo != null || property.removeVideo) {
            await _firestore.runTransaction((tx) async {
              final snap = await tx.get(propRef);
              if (!snap.exists) {
                throw StateError('property_not_found');
              }
              final remoteRaw =
                  (snap.data()?['videoUrl'] ?? '').toString().trim();
              final remoteVideo = remoteRaw.isEmpty ? null : remoteRaw;
              final expectedInitial =
                  (property.initialVideoUrl ?? '').trim().isEmpty
                      ? null
                      : property.initialVideoUrl!.trim();
              if (remoteVideo != expectedInitial) {
                throw StateError('concurrent_video_modified');
              }
              tx.update(propRef, updateData);
            });
          } else {
            await propRef.update(updateData);
          }
        } catch (e) {
          property.videoUrl = previousVideoUrl;
          property.removeVideo = hadPreviousRemove;
          if (uploadedNewVideoUrl != null) {
            try {
              await ReelService.instance.deleteUnlinkedVideo(
                uploadedNewVideoUrl,
                propertyId: property.docId,
              );
            } catch (_) {}
          }
          rethrow;
        }

        if (uploadedNewVideoUrl != null) {
          await ReelService.instance.confirmUploadForUrl(uploadedNewVideoUrl);
        }
        await ReelService.cleanupTempVideoFile(property.newVideo);

        if (shouldDeletePreviousVideo &&
            previousVideoUrl != uploadedNewVideoUrl) {
          try {
            await ReelService.instance.deletePropertyVideo(
              propertyId: property.docId,
              videoUrl: previousVideoUrl,
            );
          } catch (e) {
            debugPrint('Previous property video cleanup skipped: $e');
          }
        }

        // =========================
        // 5. تحديث البيانات المحلية
        // =========================

        property.existingImages
          ..clear()
          ..addAll(finalImages);

        property.newImages.clear();
        property.newVideo = null;
        property.removeVideo = false;
      });

  @visibleForTesting
  static Map<String, dynamic> prepareUpdatePayload(
    EditPropertyData property,
    List<String> finalImages,
  ) {
    final updateData = property.toUpdateMap(finalImages: finalImages);
    if (property.newVideo == null && !property.removeVideo) {
      updateData.remove('videoUrl');
      updateData.remove('videoThumbnailUrl');
    } else if (property.newVideo != null && property.videoUrl != null) {
      updateData['videoUrl'] = property.videoUrl;
      updateData['videoThumbnailUrl'] =
          (property.initialVideoUrl != null &&
                  property.videoUrl != property.initialVideoUrl)
              ? null
              : property.videoThumbnailUrl;
    }
    return updateData;
  }
}
