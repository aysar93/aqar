import 'dart:io';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../../reels/services/reel_service.dart';
import '../../models/add_property_data.dart';
import '../../widgets/property_video_preview_dialog.dart';

class Step6Images extends StatefulWidget {
  final AddPropertyData property;
  final VoidCallback onChanged;

  const Step6Images({
    super.key,
    required this.property,
    required this.onChanged,
  });

  @override
  State<Step6Images> createState() => _Step6ImagesState();
}

class _Step6ImagesState extends State<Step6Images> {
  final ImagePicker picker = ImagePicker();
  ReelSettingsModel _settings = ReelSettingsModel.defaults;

  @override
  void initState() {
    super.initState();
    _loadReelSettings();
  }

  Future<void> _loadReelSettings() async {
    final s = await ReelService.instance.getSettings();
    if (mounted) setState(() => _settings = s);
  }

  Future<void> pickImages() async {
    final images = await picker.pickMultiImage();

    if (images.isEmpty) return;

    if (images.length > 10) {
      images.removeRange(
        10,
        images.length,
      );
    }

    setState(() {
      widget.property.selectedImages = images
          .map(
            (e) => File(e.path),
          )
          .toList();
    });

    widget.onChanged();
  }

  Future<void> pickVideo() async {
    try {
      final settings =
          await ReelService.instance.getSettings(forceRefresh: true);
      if (mounted) setState(() => _settings = settings);
      if (!settings.uploadsEnabled) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          backgroundColor: Color(0xFFDC2626),
          content:
              Text('تم إيقاف رفع الفيديوهات مؤقتاً من لوحة إدارة التطبيق.'),
        ));
        return;
      }
      final picked = await picker.pickVideo(
        source: ImageSource.gallery,
        maxDuration: Duration(seconds: settings.maxDurationSeconds),
      );
      if (picked == null) return;
      final file = File(picked.path);
      final candidateName =
          picked.name.isNotEmpty ? picked.name : picked.path;
      try {
        await settings.assertValidVideoFile(
          file: file,
          fileName: candidateName,
          scope: 'property',
        );
      } catch (_) {
        await ReelService.cleanupTempVideoFile(file);
        rethrow;
      }
      final previous = widget.property.selectedVideo;
      if (!mounted) {
        await ReelService.cleanupTempVideoFile(file);
        return;
      }
      setState(() {
        widget.property.selectedVideo = file;
      });
      widget.onChanged();
      if (previous != null && previous.path != file.path) {
        await ReelService.cleanupTempVideoFile(previous);
      }
    } on ReelUploadException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).hideCurrentSnackBar();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: const Color(0xFFDC2626),
          duration: const Duration(seconds: 5),
          content: Text(e.messageAr),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: const Color(0xFFDC2626),
          content: Text("تعذر اختيار الفيديو: $e"),
        ),
      );
    }
  }

  void removeVideo() {
    final removed = widget.property.selectedVideo;
    setState(() {
      widget.property.selectedVideo = null;
      widget.property.videoUrl = null;
    });
    widget.onChanged();
    ReelService.cleanupTempVideoFile(removed);
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final onSurface = isDark ? Colors.white : const Color(0xFF0F172A);
    return Padding(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            "صور العقار",
            style: TextStyle(
              color: onSurface,
              fontSize: 26,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 10),
          Text(
            "يمكنك إضافة حتى 10 صور",
            style: TextStyle(
              color: onSurface.withValues(alpha: 0.60),
            ),
          ),
          const SizedBox(height: 30),
          SizedBox(
            width: double.infinity,
            height: 55,
            child: ElevatedButton.icon(
              onPressed: pickImages,
              icon: const Icon(
                Icons.photo_library,
              ),
              label: const Text(
                "اختيار الصور",
              ),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(
                  0xffC5A16B,
                ),
                foregroundColor: const Color(0xFF0F172A),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(
                    18,
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 14),
          // زر وواجهة اختيار فيديو العقار (اختياري)
          if (widget.property.selectedVideo == null) ...[
            SizedBox(
              width: double.infinity,
              height: 48,
              child: OutlinedButton.icon(
                onPressed: pickVideo,
                icon: const Icon(
                  Icons.videocam_outlined,
                  color: Color(0xffC5A16B),
                ),
                label: const Text(
                  "إضافة فيديو للعقار (اختياري)",
                  style: TextStyle(
                    color: Color(0xffC5A16B),
                    fontWeight: FontWeight.w600,
                  ),
                ),
                style: OutlinedButton.styleFrom(
                  side: const BorderSide(
                    color: Color(0xffC5A16B),
                    width: 1.5,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              _settings.uploadsEnabled
                  ? 'الحد الأقصى ${_settings.propertyMaxSizeMb} MB • المدة حتى ${_settings.maxDurationSeconds} ثانية • الصيغ: ${_settings.allowedExtensionsLabel}'
                  : 'رفع الفيديوهات متوقف مؤقتاً من الإدارة',
              style: TextStyle(
                color: onSurface.withValues(alpha: 0.65),
                fontSize: 11.5,
              ),
            ),
          ] else
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              decoration: BoxDecoration(
                color: const Color(0xffC5A16B).withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: const Color(0xffC5A16B)),
              ),
              child: Row(
                children: [
                  const Icon(Icons.videocam_rounded, color: Color(0xffC5A16B)),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      "تم اختيار فيديو للعقار (${_safeVideoSizeMb(widget.property.selectedVideo!)})",
                      style: TextStyle(
                        color: onSurface,
                        fontSize: 13,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  TextButton.icon(
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      minimumSize: Size.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    onPressed: () => showPropertyVideoPreviewDialog(
                      context,
                      file: widget.property.selectedVideo,
                    ),
                    icon: const Icon(
                      Icons.play_arrow_rounded,
                      color: Color(0xffC5A16B),
                      size: 20,
                    ),
                    label: const Text(
                      'معاينة',
                      style: TextStyle(
                        color: Color(0xffC5A16B),
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close_rounded, color: Colors.red),
                    onPressed: removeVideo,
                    tooltip: "إلغاء الفيديو",
                  ),
                ],
              ),
            ),
          const SizedBox(height: 25),
          Expanded(
            child: widget.property.selectedImages.isEmpty
                ? Center(
                    child: Text(
                      "لم يتم اختيار صور بعد",
                      style: TextStyle(
                        color: onSurface.withValues(alpha: 0.54),
                      ),
                    ),
                  )
                : GridView.builder(
                    itemCount: widget.property.selectedImages.length,
                    gridDelegate:
                        const SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: 3,
                      crossAxisSpacing: 10,
                      mainAxisSpacing: 10,
                    ),
                    itemBuilder: (context, index) {
                      return ClipRRect(
                        borderRadius: BorderRadius.circular(
                          15,
                        ),
                        child: Image.file(
                          widget.property.selectedImages[index],
                          fit: BoxFit.cover,
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }

  String _safeVideoSizeMb(File file) {
    try {
      return '${(file.lengthSync() / (1024 * 1024)).toStringAsFixed(1)} ميغابايت';
    } catch (_) {
      return 'جاهز';
    }
  }
}
