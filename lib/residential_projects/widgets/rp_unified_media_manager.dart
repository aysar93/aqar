import 'dart:async';
import 'dart:io';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import '../../../services/media_location.dart';
import '../../../services/media_store.dart';
import '../models/rp_models.dart';
import 'rp_crystal_theme.dart';
import 'rp_design_system.dart';

/// Independent Complex Identity Images section:
/// 1) شعار المجمع (logoUrl)
/// 2) صورة الصفحة الرئيسية (homeImageUrl)
/// 3) صورة الغلاف (coverImageUrl)
/// Changing one never mutates the others.
class RpComplexIdentitySection extends StatelessWidget {
  const RpComplexIdentitySection({
    super.key,
    required this.logoUrl,
    required this.homeImageUrl,
    required this.coverImageUrl,
    required this.isUploading,
    required this.onPickLogo,
    required this.onRemoveLogo,
    required this.onPickHomeImage,
    required this.onRemoveHomeImage,
    required this.onPickCoverImage,
    required this.onRemoveCoverImage,
  });

  final String logoUrl;
  final String homeImageUrl;
  final String coverImageUrl;
  final bool isUploading;
  final VoidCallback onPickLogo;
  final VoidCallback onRemoveLogo;
  final VoidCallback onPickHomeImage;
  final VoidCallback onRemoveHomeImage;
  final VoidCallback onPickCoverImage;
  final VoidCallback onRemoveCoverImage;

  @override
  Widget build(BuildContext context) {
    return RpSectionCard(
      title: 'هوية وصور المجمع',
      subtitle: 'كل صورة مستقلة تماماً ولا تستبدل الصور الأخرى',
      icon: Icons.badge_outlined,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _IdentityImageRow(
            title: 'شعار المجمع',
            hint: 'يظهر في البطاقة التعريفية وملف المطور (نسبة 1:1)',
            url: logoUrl,
            aspectRatio: 1,
            previewWidth: 84,
            isUploading: isUploading,
            onPick: onPickLogo,
            onRemove: onRemoveLogo,
          ),
          const SizedBox(height: 12),
          _IdentityImageRow(
            title: 'صورة الصفحة الرئيسية',
            hint: 'تظهر في بطاقة المجمع داخل قائمة المشاريع (16:9)',
            url: homeImageUrl,
            aspectRatio: 16 / 9,
            previewWidth: 124,
            isUploading: isUploading,
            onPick: onPickHomeImage,
            onRemove: onRemoveHomeImage,
          ),
          const SizedBox(height: 12),
          _IdentityImageRow(
            title: 'صورة الغلاف',
            hint: 'تظهر في أعلى صفحة تفاصيل المجمع (Hero Cover)',
            url: coverImageUrl,
            aspectRatio: 16 / 9,
            previewWidth: 124,
            isUploading: isUploading,
            onPick: onPickCoverImage,
            onRemove: onRemoveCoverImage,
          ),
        ],
      ),
    );
  }
}

class _IdentityImageRow extends StatelessWidget {
  const _IdentityImageRow({
    required this.title,
    required this.hint,
    required this.url,
    required this.aspectRatio,
    required this.previewWidth,
    required this.isUploading,
    required this.onPick,
    required this.onRemove,
  });

  final String title;
  final String hint;
  final String url;
  final double aspectRatio;
  final double previewWidth;
  final bool isUploading;
  final VoidCallback onPick;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final icColor = RpPalette.iconColor(context);
    final hasImage = url.trim().isNotEmpty;

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: isDark
            ? Colors.white.withValues(alpha: 0.04)
            : RpPalette.pearl,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: isDark
              ? Colors.white.withValues(alpha: 0.12)
              : RpPalette.iconLight.withValues(alpha: 0.2),
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: SizedBox(
              width: previewWidth,
              child: AspectRatio(
                aspectRatio: aspectRatio,
                child: hasImage
                    ? CachedNetworkImage(
                        imageUrl: url,
                        fit: BoxFit.cover,
                        placeholder: (_, __) => Container(
                          color: icColor.withValues(alpha: 0.1),
                          child: Icon(Icons.image_outlined,
                              color: icColor, size: 22),
                        ),
                        errorWidget: (_, __, ___) => Container(
                          color: icColor.withValues(alpha: 0.1),
                          child: Icon(Icons.broken_image_outlined,
                              color: icColor, size: 22),
                        ),
                      )
                    : Container(
                        color: icColor.withValues(alpha: 0.08),
                        child: Icon(Icons.add_photo_alternate_outlined,
                            color: icColor, size: 24),
                      ),
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 13.5,
                    color: isDark ? RpPalette.pearl : RpPalette.navy,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  hint,
                  style: TextStyle(fontSize: 11.5, color: icColor),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(0, 36),
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 6),
                      ),
                      onPressed: isUploading ? null : onPick,
                      icon: Icon(
                        hasImage
                            ? Icons.swap_horiz_rounded
                            : Icons.upload_outlined,
                        size: 16,
                        color: icColor,
                      ),
                      label: Text(
                        hasImage ? 'استبدال' : 'اختيار',
                        style: const TextStyle(fontSize: 12.5),
                      ),
                    ),
                    if (hasImage)
                      TextButton.icon(
                        style: TextButton.styleFrom(
                          minimumSize: const Size(0, 36),
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 6),
                          foregroundColor: Colors.redAccent,
                        ),
                        onPressed: isUploading ? null : onRemove,
                        icon: const Icon(Icons.delete_outline, size: 16),
                        label: const Text('حذف', style: TextStyle(fontSize: 12.5)),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

enum _QueueItemType { image, video }

enum _QueueUploadState { queued, uploading, done, failed, cancelled }

class _MediaQueueItem {
  _MediaQueueItem({
    required this.id,
    required this.type,
    required this.file,
    required this.name,
    required this.sizeBytes,
    this.title,
  });

  final String id;
  final _QueueItemType type;
  final File file;
  final String name;
  final int sizeBytes;
  String? title;
  _QueueUploadState state = _QueueUploadState.queued;
  double progress = 0;
  String? uploadedUrl;
  String? errorMessage;
  UploadTask? activeTask;

  String get sizeLabel =>
      '${(sizeBytes / (1024 * 1024)).toStringAsFixed(1)} MB';
}

/// Unified Gallery & Video picker + upload queue.
/// Presents ONE unified button: "إضافة الصور والفيديوهات"
class RpUnifiedMediaManager extends StatefulWidget {
  const RpUnifiedMediaManager({
    super.key,
    required this.projectId,
    required this.images,
    required this.videos,
    required this.coverImageUrl,
    required this.onImagesChanged,
    required this.onVideosChanged,
    required this.onSetCoverImage,
    required this.onConfirmDelete,
  });

  final String projectId;
  final List<String> images;
  final List<Map<String, dynamic>> videos;
  final String coverImageUrl;
  final ValueChanged<List<String>> onImagesChanged;
  final ValueChanged<List<Map<String, dynamic>>> onVideosChanged;
  final ValueChanged<String> onSetCoverImage;
  final Future<bool> Function(String label) onConfirmDelete;

  @override
  State<RpUnifiedMediaManager> createState() => _RpUnifiedMediaManagerState();
}

class _RpUnifiedMediaManagerState extends State<RpUnifiedMediaManager> {
  final _picker = ImagePicker();
  final List<_MediaQueueItem> _queue = [];
  bool _isUploadingQueue = false;

  Future<void> _openUnifiedPickerSheet() async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          final isDark = Theme.of(ctx).brightness == Brightness.dark;
          final icColor = RpPalette.iconColor(ctx);
          return Directionality(
            textDirection: TextDirection.rtl,
            child: DefaultTabController(
              length: 2,
              child: SafeArea(
                child: Padding(
                  padding: EdgeInsets.fromLTRB(
                    16,
                    14,
                    16,
                    MediaQuery.of(ctx).viewInsets.bottom + 16,
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          const RpCrystalIcon(
                              icon: Icons.perm_media_outlined, boxSize: 38),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              'إضافة الصور والفيديوهات',
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w800,
                                color: isDark ? RpPalette.pearl : RpPalette.navy,
                              ),
                            ),
                          ),
                          IconButton(
                            tooltip: 'إغلاق',
                            icon: Icon(Icons.close_rounded, color: icColor),
                            onPressed: () => Navigator.pop(ctx),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      TabBar(
                        labelColor: isDark ? RpPalette.gold : RpPalette.navy,
                        unselectedLabelColor: icColor,
                        indicatorColor: RpPalette.gold,
                        labelPadding: const EdgeInsets.symmetric(horizontal: 6),
                        tabs: const [
                          Tab(
                            icon: Icon(Icons.photo_library_outlined, size: 18),
                            text: 'الصور',
                          ),
                          Tab(
                            icon: Icon(Icons.videocam_outlined, size: 18),
                            text: 'الفيديو (150MB)',
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      SizedBox(
                        height: 176,
                        child: TabBarView(
                          children: [
                            _PickerTabBody(
                              icon: Icons.add_photo_alternate_outlined,
                              description:
                                  'اختر صورة واحدة أو عدة صور معاً من الاستوديو مع معاينة وترتيب قبل الرفع.',
                              buttonLabel: 'اختيار صور من الاستوديو',
                              onTap: () async {
                                await _pickMultipleImages(setSheetState);
                              },
                            ),
                            _PickerTabBody(
                              icon: Icons.video_call_outlined,
                              description:
                                  'اختر فيديو من الاستوديو (الحد الأقصى 150 MB لكل فيديو).',
                              buttonLabel: 'اختيار فيديو من الاستوديو',
                              onTap: () async {
                                await _pickVideo(setSheetState);
                              },
                            ),
                          ],
                        ),
                      ),
                      if (_queue.isNotEmpty) ...[
                        const Divider(height: 20),
                        Text(
                          'العناصر المحددة (${_queue.length})',
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w700,
                            color: isDark ? RpPalette.pearl : RpPalette.navy,
                          ),
                        ),
                        const SizedBox(height: 8),
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxHeight: 210),
                          child: ListView.separated(
                            shrinkWrap: true,
                            itemCount: _queue.length,
                            separatorBuilder: (_, __) =>
                                const SizedBox(height: 8),
                            itemBuilder: (_, i) => _buildQueueTile(
                              _queue[i],
                              () => setSheetState(() {}),
                            ),
                          ),
                        ),
                        const SizedBox(height: 12),
                        RpPrimaryButton(
                          label: _isUploadingQueue
                              ? 'جاري الرفع...'
                              : 'رفع العناصر المحددة (${_queue.where((e) => e.state == _QueueUploadState.queued || e.state == _QueueUploadState.failed).length})',
                          icon: Icons.cloud_upload_outlined,
                          isLoading: _isUploadingQueue,
                          onPressed: _isUploadingQueue
                              ? null
                              : () async {
                                  await _uploadQueuedItems(setSheetState);
                                },
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Future<void> _pickMultipleImages(StateSetter setSheetState) async {
    try {
      final picked = await _picker.pickMultiImage(imageQuality: 85);
      if (picked.isEmpty) return;
      var dupCount = 0;
      for (final x in picked) {
        final file = File(x.path);
        final size = await file.length();
        final dup = _queue.any(
          (q) => q.name == x.name && q.sizeBytes == size,
        );
        if (dup) {
          dupCount++;
          continue;
        }
        _queue.add(
          _MediaQueueItem(
            id: '${DateTime.now().microsecondsSinceEpoch}_${x.name}',
            type: _QueueItemType.image,
            file: file,
            name: x.name,
            sizeBytes: size,
          ),
        );
      }
      if (dupCount > 0 && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('تم تجاهل $dupCount ملف مكرر في قائمة الانتظار.')),
        );
      }
      if (mounted) {
        setState(() {});
        setSheetState(() {});
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('تعذر فتح منتقي الصور.')),
        );
      }
    }
  }

  Future<void> _pickVideo(StateSetter setSheetState) async {
    try {
      final picked = await _picker.pickVideo(
        source: ImageSource.gallery,
        maxDuration: const Duration(minutes: 5),
      );
      if (picked == null) return;
      final file = File(picked.path);
      final size = await file.length();
      if (size > 150 * 1024 * 1024) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
                content: Text('حجم الفيديو يتجاوز الحد الأقصى المسموح (150 MB).')),
          );
        }
        return;
      }
      final dup = _queue.any(
        (q) => q.name == picked.name && q.sizeBytes == size,
      );
      if (dup) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('هذا الفيديو مضاف مسبقاً إلى قائمة الرفع.')),
          );
        }
        return;
      }
      _queue.add(
        _MediaQueueItem(
          id: '${DateTime.now().microsecondsSinceEpoch}_${picked.name}',
          type: _QueueItemType.video,
          file: file,
          name: picked.name,
          sizeBytes: size,
          title: picked.name.replaceAll(RegExp(r'\.[^.]+$'), ''),
        ),
      );
      if (mounted) {
        setState(() {});
        setSheetState(() {});
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('تعذر فتح منتقي الفيديو.')),
        );
      }
    }
  }

  Future<void> _uploadQueuedItems(StateSetter setSheetState) async {
    setState(() => _isUploadingQueue = true);
    setSheetState(() {});
    final updatedImages = List<String>.from(widget.images);
    final updatedVideos = List<Map<String, dynamic>>.from(widget.videos);

    for (final item in _queue) {
      if (item.state == _QueueUploadState.done ||
          item.state == _QueueUploadState.cancelled) {
        continue;
      }
      await _uploadSingleItem(
        item,
        updatedImages,
        updatedVideos,
        setSheetState,
      );
    }

    if (mounted) {
      setState(() => _isUploadingQueue = false);
      setSheetState(() {});
    }
  }

  Future<void> _uploadSingleItem(
    _MediaQueueItem item,
    List<String> updatedImages,
    List<Map<String, dynamic>> updatedVideos,
    StateSetter setSheetState,
  ) async {
    try {
      item.state = _QueueUploadState.uploading;
      item.progress = 0.05;
      item.errorMessage = null;
      if (mounted) setSheetState(() {});

      if (item.type == _QueueItemType.image) {
        final url = await uploadMediaImage(
          item.file,
          purpose: MediaPurpose.property,
        );
        if (url == null || url.trim().isEmpty) {
          throw StateError('تعذر رفع الصورة');
        }
        item.uploadedUrl = url;
        item.progress = 1.0;
        item.state = _QueueUploadState.done;
        if (!updatedImages.contains(url)) {
          updatedImages.add(url);
          widget.onImagesChanged(List<String>.from(updatedImages));
        }
      } else {
        final projId = widget.projectId.isNotEmpty
            ? widget.projectId
            : 'draft_${DateTime.now().millisecondsSinceEpoch}';
        const bucket = MediaLocation.defaultBucket;
        final storage = bucket.isNotEmpty
            ? FirebaseStorage.instanceFor(bucket: 'gs://$bucket')
            : FirebaseStorage.instance;
        final safeName = item.name.replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '_');
        final ref = storage.ref(
            'rp_media/$projId/videos/${DateTime.now().millisecondsSinceEpoch}_$safeName');
        final task = ref.putFile(item.file);
        item.activeTask = task;
        final sub = task.snapshotEvents.listen((snap) {
          if (snap.totalBytes > 0 && mounted) {
            item.progress = snap.bytesTransferred / snap.totalBytes;
            setSheetState(() {});
          }
        });
        await task;
        await sub.cancel();
        final url = await ref.getDownloadURL();
        item.uploadedUrl = url;
        item.progress = 1.0;
        item.state = _QueueUploadState.done;
        updatedVideos.add({
          'title': (item.title ?? '').trim().isEmpty
              ? 'فيديو المجمع'
              : item.title!.trim(),
          'url': url,
          'category': 'فيديو المشروع',
          'fileName': item.name,
          'sizeMb': (item.sizeBytes / (1024 * 1024)).toStringAsFixed(1),
          'uploadedAtMs': DateTime.now().millisecondsSinceEpoch,
        });
        widget.onVideosChanged(List<Map<String, dynamic>>.from(updatedVideos));
      }
    } catch (e) {
      if (item.state != _QueueUploadState.cancelled) {
        item.state = _QueueUploadState.failed;
        item.errorMessage = 'فشل الرفع — اضغط إعادة المحاولة';
      }
    } finally {
      item.activeTask = null;
      if (mounted) setSheetState(() {});
    }
  }

  Widget _buildQueueTile(_MediaQueueItem item, VoidCallback refresh) {
    final icColor = RpPalette.iconColor(context);
    return Container(
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: icColor.withValues(alpha: 0.2)),
      ),
      child: Row(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: SizedBox(
              width: 52,
              height: 52,
              child: item.type == _QueueItemType.image
                  ? Image.file(item.file, fit: BoxFit.cover)
                  : Container(
                      color: RpPalette.navy.withValues(alpha: 0.1),
                      child: Icon(Icons.videocam_outlined, color: icColor),
                    ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item.name,
                  maxLines: 2,
                  softWrap: true,
                  style: const TextStyle(
                      fontSize: 12.5, fontWeight: FontWeight.w700),
                ),
                Text(
                  '${item.type == _QueueItemType.image ? "صورة" : "فيديو"} · ${item.sizeLabel}',
                  style: TextStyle(fontSize: 11, color: icColor),
                ),
                if (item.state == _QueueUploadState.uploading)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: LinearProgressIndicator(value: item.progress),
                  ),
                if (item.state == _QueueUploadState.failed)
                  Text(
                    item.errorMessage ?? 'فشل الرفع',
                    style: const TextStyle(
                        fontSize: 11, color: Colors.redAccent),
                  ),
                if (item.state == _QueueUploadState.done)
                  const Text(
                    'تم الرفع بنجاح',
                    style: TextStyle(
                        fontSize: 11,
                        color: Colors.green,
                        fontWeight: FontWeight.w700),
                  ),
              ],
            ),
          ),
          if (item.state == _QueueUploadState.uploading &&
              item.activeTask != null)
            IconButton(
              tooltip: 'إلغاء الرفع',
              icon: const Icon(Icons.cancel_outlined,
                  size: 19, color: Colors.redAccent),
              onPressed: () {
                item.state = _QueueUploadState.cancelled;
                item.activeTask?.cancel();
                refresh();
              },
            )
          else if (item.state == _QueueUploadState.failed)
            IconButton(
              tooltip: 'إعادة المحاولة',
              icon: const Icon(Icons.refresh_rounded,
                  size: 19, color: RpPalette.gold),
              onPressed: () async {
                final imgs = List<String>.from(widget.images);
                final vids = List<Map<String, dynamic>>.from(widget.videos);
                await _uploadSingleItem(item, imgs, vids, (_) => refresh());
              },
            )
          else if (item.state != _QueueUploadState.uploading)
            IconButton(
              tooltip: 'حذف من القائمة',
              icon: Icon(Icons.delete_outline, size: 19, color: icColor),
              onPressed: () {
                _queue.remove(item);
                refresh();
              },
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final icColor = RpPalette.iconColor(context);
    return RpSectionCard(
      title: 'معرض الصور والفيديوهات',
      subtitle:
          '${widget.images.length} صورة · ${widget.videos.length} فيديو',
      icon: Icons.collections_outlined,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          RpPrimaryButton(
            label: 'إضافة الصور والفيديوهات',
            icon: Icons.add_photo_alternate_outlined,
            onPressed: _openUnifiedPickerSheet,
          ),
          if (widget.images.isNotEmpty) ...[
            const SizedBox(height: 14),
            Text(
              'الصور المرفوعة (${widget.images.length})',
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 8),
            SizedBox(
              height: 122,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: widget.images.length,
                separatorBuilder: (_, __) => const SizedBox(width: 10),
                itemBuilder: (_, i) {
                  final url = widget.images[i];
                  final isCover = url == widget.coverImageUrl;
                  return SizedBox(
                    width: 118,
                    child: Stack(
                      children: [
                        Positioned.fill(
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(12),
                            child: CachedNetworkImage(
                              imageUrl: url,
                              fit: BoxFit.cover,
                              errorWidget: (_, __, ___) => Container(
                                color: icColor.withValues(alpha: 0.1),
                                child: Icon(Icons.broken_image_outlined,
                                    color: icColor),
                              ),
                            ),
                          ),
                        ),
                        Positioned(
                          top: 4,
                          right: 4,
                          child: InkWell(
                            onTap: () => widget.onSetCoverImage(url),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 6, vertical: 3),
                              decoration: BoxDecoration(
                                color: isCover
                                    ? RpPalette.gold
                                    : RpPalette.navy.withValues(alpha: 0.78),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Text(
                                isCover ? 'غلاف' : 'تعيين غلاف',
                                style: TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.bold,
                                  color: isCover ? RpPalette.navy : Colors.white,
                                ),
                              ),
                            ),
                          ),
                        ),
                        Positioned(
                          bottom: 4,
                          right: 4,
                          left: 4,
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              if (i > 0)
                                _MiniOverlayIcon(
                                  icon: Icons.arrow_back_ios_new_rounded,
                                  onTap: () {
                                    final next =
                                        List<String>.from(widget.images);
                                    final tmp = next[i - 1];
                                    next[i - 1] = next[i];
                                    next[i] = tmp;
                                    widget.onImagesChanged(next);
                                  },
                                )
                              else
                                const SizedBox(width: 24),
                              _MiniOverlayIcon(
                                icon: Icons.delete_outline,
                                color: Colors.redAccent,
                                onTap: () async {
                                  if (await widget.onConfirmDelete('هذه الصورة')) {
                                    final next =
                                        List<String>.from(widget.images)
                                          ..removeAt(i);
                                    widget.onImagesChanged(next);
                                  }
                                },
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
          ],
          if (widget.videos.isNotEmpty) ...[
            const SizedBox(height: 14),
            Text(
              'الفيديوهات المرفوعة (${widget.videos.length})',
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 8),
            ...widget.videos.asMap().entries.map((entry) {
              final idx = entry.key;
              final v = entry.value;
              return ListTile(
                dense: true,
                contentPadding: const EdgeInsets.symmetric(horizontal: 8),
                leading: const RpCrystalIcon(
                    icon: Icons.play_circle_outline, boxSize: 36),
                title: Text(
                  (v['title'] ?? 'فيديو المجمع').toString(),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                subtitle: Text(
                  '${v['category'] ?? 'فيديو'}${v['sizeMb'] != null ? ' · ${v['sizeMb']} MB' : ''}',
                  style: TextStyle(fontSize: 11.5, color: icColor),
                ),
                trailing: IconButton(
                  tooltip: 'حذف الفيديو',
                  icon: const Icon(Icons.delete_outline,
                      size: 19, color: Colors.redAccent),
                  onPressed: () async {
                    if (await widget.onConfirmDelete('هذا الفيديو')) {
                      final next =
                          List<Map<String, dynamic>>.from(widget.videos)
                            ..removeAt(idx);
                      widget.onVideosChanged(next);
                    }
                  },
                ),
              );
            }),
          ],
        ],
      ),
    );
  }
}

class _PickerTabBody extends StatelessWidget {
  const _PickerTabBody({
    required this.icon,
    required this.description,
    required this.buttonLabel,
    required this.onTap,
  });

  final IconData icon;
  final String description;
  final String buttonLabel;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final icColor = RpPalette.iconColor(context);
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Icon(icon, size: 32, color: icColor),
        const SizedBox(height: 8),
        Text(
          description,
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 12.5, color: icColor),
        ),
        const SizedBox(height: 12),
        OutlinedButton.icon(
          onPressed: onTap,
          icon: Icon(icon, size: 18, color: icColor),
          label: Text(buttonLabel),
        ),
      ],
    );
  }
}

class _MiniOverlayIcon extends StatelessWidget {
  const _MiniOverlayIcon({
    required this.icon,
    required this.onTap,
    this.color = Colors.white,
  });

  final IconData icon;
  final VoidCallback onTap;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(4),
        decoration: BoxDecoration(
          color: RpPalette.navy.withValues(alpha: 0.78),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Icon(icon, size: 15, color: color),
      ),
    );
  }
}
