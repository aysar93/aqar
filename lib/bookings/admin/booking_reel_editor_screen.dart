import 'dart:async';
import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:video_player/video_player.dart';

import '../booking_filters.dart';
import '../booking_media_image.dart';
import '../booking_widgets.dart' show bookingMoney, venueCategory;
import 'booking_admin_theme.dart';
import 'booking_reel_media_service.dart';

enum _VideoSourceMode { studio, externalUrl }

/// شاشة إنشاء/تعديل ريل حجوزات — منفصلة تماماً عن ريلز العقارات.
/// تكتب فقط في مجموعة [booking_reels] وترفع الفيديو إلى
/// `booking_reels_media/{venueId}/{authorUid}/{fileName}` ولا تلمس [reels].
class BookingReelEditorScreen extends StatefulWidget {
  /// معرّف الريل لتعديله — null في حالة الإنشاء الجديد.
  final String? reelId;

  /// بيانات الريل الحالية (عند التعديل).
  final Map<String, dynamic>? existing;

  /// دالة اختبارية اختيارية للتحقق من صلاحية الرفع.
  final Future<BookingReelUploadAccessResult> Function()? checkUploadAccess;

  /// دالة اختيارية لجلب الأماكن المنشورة (تُستخدم للاختبارات أو التخصيص).
  final Future<List<Map<String, dynamic>>> Function()? loadPublishedVenues;

  /// دالة اختيارية لحفظ بيانات الريل (تُستخدم للاختبارات أو التخصيص).
  final Future<void> Function(Map<String, dynamic> payload, {String? reelId})?
      onSaveReel;

  const BookingReelEditorScreen({
    super.key,
    this.reelId,
    this.existing,
    this.checkUploadAccess,
    this.loadPublishedVenues,
    this.onSaveReel,
  });

  @override
  State<BookingReelEditorScreen> createState() =>
      _BookingReelEditorScreenState();
}

class _BookingReelEditorScreenState extends State<BookingReelEditorScreen> {
  final _formKey = GlobalKey<FormState>();

  late final TextEditingController _titleCtrl;
  late final TextEditingController _descCtrl;
  late final TextEditingController _videoUrlCtrl;
  late final TextEditingController _thumbnailCtrl;

  String _linkedVenueId = '';
  Map<String, dynamic>? _linkedVenueData;
  List<Map<String, dynamic>> _publishedVenues = const [];
  bool _loadingVenues = false;
  String? _venuesLoadError;
  bool _linkedVenueUnavailable = false;

  bool _active = true;
  bool _saving = false;
  String? _errorMsg;

  late _VideoSourceMode _sourceMode;
  String? _initialStoragePath;
  String? _initialVideoUrl;
  String? _initialFileName;
  int? _initialFileSize;

  File? _selectedFile;
  String? _selectedFileName;
  int? _selectedFileSize;
  Duration? _videoDuration;
  VideoPlayerController? _previewController;
  bool _previewReady = false;
  bool _previewError = false;

  bool _uploading = false;
  double _uploadProgress = 0;
  String? _uploadError;
  String? _uploadedVideoUrl;
  String? _uploadedStoragePath;
  UploadTask? _activeUploadTask;
  StreamSubscription<TaskSnapshot>? _uploadSub;
  bool _savedSuccessfully = false;

  bool get _isEdit => widget.reelId != null;

  @override
  void initState() {
    super.initState();
    final e = widget.existing ?? {};
    _titleCtrl = TextEditingController(text: e['title']?.toString() ?? '');
    _descCtrl = TextEditingController(text: e['description']?.toString() ?? '');
    _initialVideoUrl = e['videoUrl']?.toString().trim();
    _initialStoragePath = e['videoStoragePath']?.toString().trim();
    _initialFileName = e['videoFileName']?.toString().trim();
    final rawSize = e['videoSizeBytes'];
    _initialFileSize = rawSize is num ? rawSize.toInt() : null;

    _videoUrlCtrl = TextEditingController(
      text: (_initialStoragePath == null || _initialStoragePath!.isEmpty)
          ? (_initialVideoUrl ?? '')
          : '',
    );
    _thumbnailCtrl =
        TextEditingController(text: e['thumbnailUrl']?.toString() ?? '');
    _active = e['active'] != false;

    final existingVenueId = (e['venueId'] ?? '').toString().trim();
    if (existingVenueId.isNotEmpty) {
      _linkedVenueId = existingVenueId;
      final existingRaw = e['rawVenue'] is Map
          ? Map<String, dynamic>.from(e['rawVenue'] as Map)
          : <String, dynamic>{};
      _linkedVenueData = {
        ...existingRaw,
        'id': existingVenueId,
        'name': (e['venueName'] ?? existingRaw['name'] ?? '').toString().trim(),
        'category':
            (e['category'] ?? existingRaw['category'] ?? '').toString().trim(),
        'location':
            (e['location'] ?? existingRaw['location'] ?? '').toString().trim(),
        'price': e['price'] ?? existingRaw['price'] ?? 0,
        if (e['deposit'] != null || existingRaw['deposit'] != null)
          'deposit': e['deposit'] ?? existingRaw['deposit'],
      };
    }

    if (widget.loadPublishedVenues != null || Firebase.apps.isNotEmpty) {
      _loadPublishedVenues();
    }

    if (_initialStoragePath != null && _initialStoragePath!.isNotEmpty) {
      _sourceMode = _VideoSourceMode.studio;
      _uploadedVideoUrl = _initialVideoUrl;
      _uploadedStoragePath = _initialStoragePath;
      _selectedFileName = (_initialFileName?.isNotEmpty ?? false)
          ? _initialFileName
          : BookingReelMediaService.fileBaseName(_initialStoragePath!);
      _selectedFileSize = _initialFileSize;
      if (_initialVideoUrl != null && _initialVideoUrl!.isNotEmpty) {
        _initNetworkPreview(_initialVideoUrl!);
      }
    } else if (_isEdit &&
        _initialVideoUrl != null &&
        _initialVideoUrl!.isNotEmpty) {
      _sourceMode = _VideoSourceMode.externalUrl;
    } else {
      _sourceMode = _VideoSourceMode.studio;
    }
  }

  @override
  void dispose() {
    _uploadSub?.cancel();
    _activeUploadTask?.cancel();
    _previewController?.dispose();
    if (!_savedSuccessfully &&
        _uploadedStoragePath != null &&
        _uploadedStoragePath != _initialStoragePath) {
      BookingReelMediaService.deleteStorageObjectIfOwned(_uploadedStoragePath);
    }
    _titleCtrl.dispose();
    _descCtrl.dispose();
    _videoUrlCtrl.dispose();
    _thumbnailCtrl.dispose();
    super.dispose();
  }

  static String? _venueThumbnail(Map<String, dynamic> v) {
    final cover = v['coverUrl']?.toString().trim();
    if (cover != null &&
        cover.isNotEmpty &&
        !cover.toLowerCase().endsWith('.mp4')) {
      return cover;
    }
    for (final key in const ['mediaPaths', 'images', 'photos']) {
      final list = v[key];
      if (list is Iterable) {
        for (final item in list) {
          final url = item?.toString().trim() ?? '';
          if (url.isNotEmpty &&
              !url.toLowerCase().split('?').first.endsWith('.mp4') &&
              !url.toLowerCase().split('?').first.endsWith('.mov')) {
            return url;
          }
        }
      }
    }
    return null;
  }

  static Map<String, dynamic> _sanitizeVenueSnapshot(Map<String, dynamic> v) {
    final out = <String, dynamic>{};
    for (final key in const [
      'id',
      'name',
      'ownerId',
      'ownerName',
      'location',
      'category',
      'guestType',
      'pricingMode',
      'price',
      'hourlyPrice',
      'deposit',
      'terms',
      'description',
      'capacity',
      'bedrooms',
      'bathrooms',
      'pools',
      'parkingSpots',
      'area',
      'latitude',
      'longitude',
      'coverUrl',
      'active',
      'verificationStatus',
    ]) {
      if (v.containsKey(key) && v[key] != null) {
        out[key] = v[key];
      }
    }
    if (v['mediaPaths'] is List) {
      out['mediaPaths'] = List<String>.from(
        (v['mediaPaths'] as List).map((e) => e.toString()),
      );
    }
    if (v['amenities'] is List) {
      out['amenities'] = List<String>.from(
        (v['amenities'] as List).map((e) => e.toString()),
      );
    }
    if (v['shifts'] is List) {
      out['shifts'] = [
        for (final s in v['shifts'] as List)
          if (s is Map) Map<String, dynamic>.from(s)
      ];
    }
    if (v['cancellationPolicy'] is Map) {
      out['cancellationPolicy'] =
          Map<String, dynamic>.from(v['cancellationPolicy'] as Map);
    }
    return out;
  }

  Future<void> _loadPublishedVenues() async {
    setState(() {
      _loadingVenues = true;
      _venuesLoadError = null;
    });
    try {
      List<Map<String, dynamic>> rawList;
      if (widget.loadPublishedVenues != null) {
        rawList = await widget.loadPublishedVenues!();
      } else {
        final snap = await publicBookingVenuesQuery().get();
        rawList = snap.docs
            .map((d) => <String, dynamic>{...d.data(), 'id': d.id})
            .toList();
      }
      final eligible = rawList
          .where(isPubliclyEligibleBookingVenue)
          .map((v) => Map<String, dynamic>.from(v))
          .toList()
        ..sort((a, b) => bookingNormalize('${a['name'] ?? ''}')
            .compareTo(bookingNormalize('${b['name'] ?? ''}')));
      if (!mounted) return;
      Map<String, dynamic>? matched;
      if (_linkedVenueId.isNotEmpty) {
        matched = eligible
            .where((v) => (v['id'] ?? '').toString() == _linkedVenueId)
            .firstOrNull;
      }
      setState(() {
        _publishedVenues = eligible;
        _loadingVenues = false;
        if (_linkedVenueId.isNotEmpty) {
          if (matched != null) {
            _linkedVenueData = matched;
            _linkedVenueUnavailable = false;
          } else {
            _linkedVenueUnavailable = true;
          }
        }
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loadingVenues = false;
        _venuesLoadError = 'تعذر تحميل قائمة الأماكن المنشورة حالياً.';
      });
    }
  }

  Future<void> _showVenuePickerSheet() async {
    if (_publishedVenues.isEmpty && !_loadingVenues) {
      await _loadPublishedVenues();
    }
    if (!mounted) return;
    final result = await showModalBottomSheet<Map<String, dynamic>?>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => _VenuePickerSheet(
        venues: _publishedVenues,
        loading: _loadingVenues,
        loadError: _venuesLoadError,
        selectedVenueId: _linkedVenueId,
        thumbnailOf: _venueThumbnail,
      ),
    );
    if (!mounted || result == null) return;
    final pickedId = (result['__clear__'] == true)
        ? ''
        : (result['id'] ?? '').toString().trim();
    setState(() {
      if (pickedId.isEmpty) {
        _linkedVenueId = '';
        _linkedVenueData = null;
        _linkedVenueUnavailable = false;
      } else {
        _linkedVenueId = pickedId;
        _linkedVenueData = result;
        _linkedVenueUnavailable = false;
      }
    });
  }

  Future<void> _initFilePreview(File file) async {
    await _disposePreview();
    final controller = VideoPlayerController.file(file);
    _previewController = controller;
    try {
      await controller.initialize();
      await controller.setLooping(true);
      if (!mounted) {
        await controller.dispose();
        return;
      }
      setState(() {
        _previewReady = true;
        _previewError = false;
        _videoDuration = controller.value.duration;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _previewReady = false;
        _previewError = true;
      });
    }
  }

  Future<void> _initNetworkPreview(String url) async {
    final uri = Uri.tryParse(url);
    if (uri == null || !uri.hasScheme) return;
    await _disposePreview();
    final controller = VideoPlayerController.networkUrl(uri);
    _previewController = controller;
    try {
      await controller.initialize();
      await controller.setLooping(true);
      if (!mounted) {
        await controller.dispose();
        return;
      }
      setState(() {
        _previewReady = true;
        _previewError = false;
        _videoDuration = controller.value.duration;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _previewReady = false;
        _previewError = true;
      });
    }
  }

  Future<void> _disposePreview() async {
    final old = _previewController;
    _previewController = null;
    _previewReady = false;
    _previewError = false;
    _videoDuration = null;
    await old?.dispose();
  }

  Future<void> _pickVideoFromStudio() async {
    if (_uploading || _saving) return;
    XFile? picked;
    try {
      picked = await ImagePicker().pickVideo(source: ImageSource.gallery);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _uploadError = 'تعذر فتح استديو الفيديو: $e';
      });
      return;
    }

    // إلغاء المستخدم لاختيار الفيديو لا يُعد خطأً.
    if (picked == null || !mounted) return;

    final file = File(picked.path);
    final fileName = picked.name.isNotEmpty
        ? picked.name
        : BookingReelMediaService.fileBaseName(file.path);
    int sizeBytes = 0;
    try {
      sizeBytes = await file.length();
    } catch (_) {
      sizeBytes = 0;
    }

    final validation = BookingReelMediaService.validateVideoFile(
      fileName: fileName,
      sizeBytes: sizeBytes,
    );
    debugPrint(
      'BookingReelUpload picked: name=$fileName, ext=${BookingReelMediaService.fileExtension(fileName)}, bytes=$sizeBytes, valid=${validation.isValid}',
    );
    if (!validation.isValid) {
      setState(() {
        _uploadError = validation.errorMessage;
      });
      return;
    }

    // تنظيف أي ملف مرفوع حديثاً لم يُحفظ بعد قبل استبداله بملف جديد.
    final previousUnsavedPath = _uploadedStoragePath;
    await _cancelActiveUpload();
    if (previousUnsavedPath != null &&
        previousUnsavedPath != _initialStoragePath) {
      await BookingReelMediaService.deleteStorageObjectIfOwned(
          previousUnsavedPath);
    }

    setState(() {
      _sourceMode = _VideoSourceMode.studio;
      _selectedFile = file;
      _selectedFileName = fileName;
      _selectedFileSize = sizeBytes;
      _uploadedVideoUrl = null;
      _uploadedStoragePath = null;
      _uploadError = null;
      _errorMsg = null;
      _uploadProgress = 0;
    });

    await _initFilePreview(file);
    await _uploadSelectedFile(file);
  }

  Future<void> _uploadSelectedFile(File file) async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      setState(() {
        _uploading = false;
        _uploadError =
            'انتهت جلسة الدخول؛ يرجى تسجيل الدخول بحساب إداري لرفع الفيديو.';
      });
      return;
    }

    if (!file.existsSync() || await file.length() <= 0) {
      if (!mounted) return;
      setState(() {
        _uploading = false;
        _uploadError =
            'تعذر قراءة ملف الفيديو المختار من الجهاز؛ اختره مجدداً.';
      });
      return;
    }

    setState(() {
      _uploading = true;
      _uploadProgress = 0;
      _uploadError = null;
    });

    final access = await (widget.checkUploadAccess?.call() ??
        BookingReelMediaService.verifyAdminUploadAccess());
    if (!mounted) return;
    if (!access.allowed) {
      setState(() {
        _uploading = false;
        _uploadError = access.errorMessage ??
            'ليست لديك صلاحية رفع فيديو ريلز الحجوزات؛ تأكد من تسجيل الدخول بحساب إداري.';
      });
      return;
    }

    final venueId = _linkedVenueId;
    final storagePath = BookingReelMediaService.buildStoragePath(
      venueId: venueId,
      authorUid: user.uid,
    );

    final task = BookingReelMediaService.startUploadTask(
      file: file,
      storagePath: storagePath,
    );
    _activeUploadTask = task;

    _uploadSub?.cancel();
    var lastLoggedBucket = -1;
    _uploadSub = task.snapshotEvents.listen(
      (snap) {
        if (!mounted) return;
        final total = snap.totalBytes;
        final progress =
            total > 0 ? (snap.bytesTransferred / total).clamp(0.0, 1.0) : 0.0;
        final pctBucket = (progress * 100) ~/ 25;
        if (pctBucket > lastLoggedBucket) {
          lastLoggedBucket = pctBucket;
          debugPrint(
            'BookingReelUpload progress: ${(progress * 100).toInt()}% (${snap.bytesTransferred}/$total)',
          );
        }
        setState(() => _uploadProgress = progress);
      },
      onError: (_) {},
    );

    try {
      final snap = await task;
      debugPrint(
        'BookingReelUpload task finished: state=${snap.state.name}, bytes=${snap.bytesTransferred}/${snap.totalBytes}',
      );
      if (snap.state != TaskState.success) {
        throw FirebaseException(
          plugin: 'firebase_storage',
          code: 'upload-incomplete',
          message: 'لم يكتمل رفع الفيديو (${snap.state.name}).',
        );
      }
      final url =
          await BookingReelMediaService.fetchDownloadUrlWithRetry(snap.ref);
      if (!mounted) return;
      setState(() {
        _uploading = false;
        _uploadProgress = 1.0;
        _uploadedVideoUrl = url;
        _uploadedStoragePath = storagePath;
        _uploadError = null;
        _activeUploadTask = null;
      });
    } on FirebaseException catch (e) {
      if (!mounted) return;
      if (e.code == 'canceled') {
        setState(() {
          _uploading = false;
          _uploadProgress = 0;
          _activeUploadTask = null;
        });
        return;
      }
      setState(() {
        _uploading = false;
        _uploadError = BookingReelMediaService.friendlyUploadError(
          e,
          verifiedAdmin: true,
        );
        _activeUploadTask = null;
      });
    } catch (e) {
      if (!mounted) return;
      debugPrint('BookingReelUpload unexpected error: $e');
      setState(() {
        _uploading = false;
        _uploadError =
            'تعذر رفع الفيديو؛ تحقق من اتصال الإنترنت ثم أعد المحاولة.';
        _activeUploadTask = null;
      });
    }
  }

  Future<void> _cancelActiveUpload() async {
    await _uploadSub?.cancel();
    _uploadSub = null;
    final task = _activeUploadTask;
    _activeUploadTask = null;
    if (task != null) {
      try {
        await task.cancel();
      } catch (_) {}
    }
  }

  Future<void> _clearSelectedVideo() async {
    if (_saving) return;
    await _cancelActiveUpload();
    final unsavedPath = _uploadedStoragePath;
    if (unsavedPath != null && unsavedPath != _initialStoragePath) {
      await BookingReelMediaService.deleteStorageObjectIfOwned(unsavedPath);
    }
    await _disposePreview();
    if (!mounted) return;
    setState(() {
      _selectedFile = null;
      _selectedFileName = null;
      _selectedFileSize = null;
      _uploadedVideoUrl = null;
      _uploadedStoragePath = null;
      _uploading = false;
      _uploadProgress = 0;
      _uploadError = null;
    });
  }

  Future<void> _save() async {
    if (_uploading || _saving) return;
    if (!_formKey.currentState!.validate()) return;

    late final String finalVideoUrl;
    late final String finalStoragePath;
    late final String finalSource;

    if (_sourceMode == _VideoSourceMode.studio) {
      if (_uploadedVideoUrl == null || _uploadedVideoUrl!.trim().isEmpty) {
        setState(() {
          _errorMsg =
              'يرجى اختيار فيديو من الاستديو وانتظار اكتمال رفعه قبل الحفظ.';
        });
        return;
      }
      finalVideoUrl = _uploadedVideoUrl!.trim();
      finalStoragePath = _uploadedStoragePath ?? '';
      finalSource = 'storage';
    } else {
      final urlErr =
          BookingReelMediaService.validateExternalVideoUrl(_videoUrlCtrl.text);
      if (urlErr != null) {
        setState(() => _errorMsg = urlErr);
        return;
      }
      finalVideoUrl = _videoUrlCtrl.text.trim();
      finalStoragePath = '';
      finalSource = 'external';
    }

    setState(() {
      _saving = true;
      _errorMsg = null;
    });

    try {
      final uid = Firebase.apps.isNotEmpty
          ? (FirebaseAuth.instance.currentUser?.uid ?? 'admin')
          : 'admin';

      final hasLinkedVenue = _linkedVenueId.trim().isNotEmpty;
      final linkedData = hasLinkedVenue ? (_linkedVenueData ?? const {}) : const {};
      final linkedName = hasLinkedVenue
          ? (linkedData['name'] ?? '').toString().trim()
          : '';
      final linkedCategory = hasLinkedVenue
          ? (linkedData['category'] ?? '').toString().trim()
          : '';
      final linkedLocation = hasLinkedVenue
          ? (linkedData['location'] ?? '').toString().trim()
          : '';
      final linkedPrice = hasLinkedVenue
          ? bookingStartingPrice(Map<String, dynamic>.from(linkedData)).toInt()
          : 0;
      final linkedDeposit = hasLinkedVenue
          ? ((linkedData['deposit'] as num?)?.toInt() ?? 0)
          : 0;

      final payload = <String, dynamic>{
        'title': _titleCtrl.text.trim(),
        'description': _descCtrl.text.trim(),
        'videoUrl': finalVideoUrl,
        'videoSource': finalSource,
        'videoStoragePath': finalStoragePath,
        'videoFileName':
            finalSource == 'storage' ? (_selectedFileName ?? '') : '',
        'videoSizeBytes':
            finalSource == 'storage' ? (_selectedFileSize ?? 0) : 0,
        'thumbnailUrl': _thumbnailCtrl.text.trim(),
        'venueId': hasLinkedVenue ? _linkedVenueId.trim() : '',
        'venueName': linkedName,
        'category': linkedCategory,
        'location': linkedLocation,
        'price': linkedPrice,
        'deposit': linkedDeposit,
        'rawVenue': hasLinkedVenue
            ? _sanitizeVenueSnapshot(Map<String, dynamic>.from(linkedData))
            : <String, dynamic>{},
        'active': _active,
        'updatedAt': FieldValue.serverTimestamp(),
      };

      if (widget.onSaveReel != null) {
        await widget.onSaveReel!(payload, reelId: widget.reelId);
      } else {
        final col = FirebaseFirestore.instance.collection('booking_reels');
        if (_isEdit) {
          await col.doc(widget.reelId).update(payload);
        } else {
          payload.addAll({
            'ownerId': uid,
            'likesCount': 0,
            'commentsCount': 0,
            'sharesCount': 0,
            'viewsCount': 0,
            'createdAt': FieldValue.serverTimestamp(),
          });
          await col.add(payload);
        }
      }

      // حذف الفيديو القديم فقط بعد نجاح الحفظ في Firestore.
      if (_initialStoragePath != null &&
          _initialStoragePath!.isNotEmpty &&
          _initialStoragePath != finalStoragePath) {
        await BookingReelMediaService.deleteStorageObjectIfOwned(
            _initialStoragePath);
      }

      _savedSuccessfully = true;
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _errorMsg = 'حدث خطأ أثناء الحفظ: ${e.toString()}';
        _saving = false;
      });
    }
  }

  InputDecoration _inputDec(String label, {String? hint, IconData? icon}) {
    return InputDecoration(
      labelText: label,
      hintText: hint,
      labelStyle: TextStyle(
          color: BookingAdminTheme.textMute(context),
          fontFamily: 'Cairo',
          fontSize: 13),
      hintStyle: TextStyle(
          color: BookingAdminTheme.textMute(context).withValues(alpha: 0.6),
          fontFamily: 'Cairo',
          fontSize: 12),
      prefixIcon: icon != null
          ? Icon(icon, color: BookingAdminTheme.icon(context), size: 18)
          : null,
      filled: true,
      fillColor: BookingAdminTheme.surfaceSecondary(context),
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: BorderSide(color: BookingAdminTheme.border(context)),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: BorderSide(color: BookingAdminTheme.border(context)),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: const BorderSide(color: BookingAdminTheme.gold, width: 1.5),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: const BorderSide(color: Color(0xFFEF4444), width: 1.2),
      ),
      focusedErrorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: const BorderSide(color: Color(0xFFEF4444), width: 1.5),
      ),
      errorStyle: const TextStyle(fontFamily: 'Cairo', fontSize: 11),
    );
  }

  @override
  Widget build(BuildContext context) {
    final dark = BookingAdminTheme.isDark(context);

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor:
            dark ? BookingAdminTheme.bgPrimary : const Color(0xFFF1F5F9),
        appBar: AppBar(
          backgroundColor: dark ? BookingAdminTheme.surfaceCard : Colors.white,
          elevation: 0,
          centerTitle: true,
          title: Text(
            _isEdit ? 'تعديل ريل الحجوزات' : 'إضافة ريل جديد',
            style: TextStyle(
              fontFamily: 'Cairo',
              fontWeight: FontWeight.bold,
              fontSize: 16,
              color: BookingAdminTheme.text(context),
            ),
          ),
          leading: IconButton(
            icon: Icon(Icons.arrow_back_ios_rounded,
                color: BookingAdminTheme.icon(context), size: 20),
            onPressed: _saving ? null : () => Navigator.pop(context),
            tooltip: 'رجوع',
          ),
          actions: [
            if (!_saving)
              TextButton.icon(
                icon: const Icon(Icons.save_rounded,
                    color: BookingAdminTheme.gold, size: 18),
                label: const Text(
                  'حفظ',
                  style: TextStyle(
                    fontFamily: 'Cairo',
                    fontWeight: FontWeight.bold,
                    color: BookingAdminTheme.gold,
                    fontSize: 14,
                  ),
                ),
                onPressed: _uploading ? null : _save,
              ),
            if (_saving)
              const Padding(
                padding: EdgeInsets.all(16),
                child: SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: BookingAdminTheme.gold,
                  ),
                ),
              ),
          ],
        ),
        body: Form(
          key: _formKey,
          child: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              if (_errorMsg != null) ...[
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: const Color(0x1FEF4444),
                    border: Border.all(color: const Color(0xFFEF4444)),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    _errorMsg!,
                    style: const TextStyle(
                      color: Color(0xFFEF4444),
                      fontFamily: 'Cairo',
                      fontSize: 13,
                    ),
                    textDirection: TextDirection.rtl,
                  ),
                ),
                const SizedBox(height: 16),
              ],

              // ─── بطاقة البيانات الأساسية ──────────────────────────────
              _SectionCard(
                dark: dark,
                title: 'البيانات الأساسية',
                icon: Icons.info_outline_rounded,
                children: [
                  TextFormField(
                    controller: _titleCtrl,
                    textDirection: TextDirection.rtl,
                    style: TextStyle(
                        color: BookingAdminTheme.text(context),
                        fontFamily: 'Cairo',
                        fontSize: 14),
                    decoration: _inputDec('عنوان الريل *',
                        hint: 'مثال: جولة في شاليه الرافدين',
                        icon: Icons.title_rounded),
                    validator: (v) => (v == null || v.trim().isEmpty)
                        ? 'العنوان مطلوب'
                        : null,
                  ),
                  const SizedBox(height: 14),
                  TextFormField(
                    controller: _descCtrl,
                    textDirection: TextDirection.rtl,
                    maxLines: 3,
                    style: TextStyle(
                        color: BookingAdminTheme.text(context),
                        fontFamily: 'Cairo',
                        fontSize: 13),
                    decoration: _inputDec('الوصف (اختياري)',
                        hint: 'وصف مختصر للفيديو…',
                        icon: Icons.description_outlined),
                  ),
                ],
              ),

              const SizedBox(height: 16),

              // ─── بطاقة الفيديو والوسائط ───────────────────────────────
              _SectionCard(
                dark: dark,
                title: 'مصدر الفيديو والوسائط',
                icon: Icons.video_library_outlined,
                children: [
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      ChoiceChip(
                        avatar: Icon(
                          Icons.video_library_rounded,
                          size: 16,
                          color: _sourceMode == _VideoSourceMode.studio
                              ? BookingAdminTheme.gold
                              : BookingAdminTheme.icon(context),
                        ),
                        label: const Text(
                          'رفع من الاستديو',
                          style: TextStyle(fontFamily: 'Cairo', fontSize: 12),
                        ),
                        selected: _sourceMode == _VideoSourceMode.studio,
                        selectedColor:
                            BookingAdminTheme.gold.withValues(alpha: 0.18),
                        onSelected: _uploading || _saving
                            ? null
                            : (_) => setState(
                                () => _sourceMode = _VideoSourceMode.studio),
                      ),
                      ChoiceChip(
                        avatar: Icon(
                          Icons.link_rounded,
                          size: 16,
                          color: _sourceMode == _VideoSourceMode.externalUrl
                              ? BookingAdminTheme.gold
                              : BookingAdminTheme.icon(context),
                        ),
                        label: const Text(
                          'رابط فيديو خارجي',
                          style: TextStyle(fontFamily: 'Cairo', fontSize: 12),
                        ),
                        selected: _sourceMode == _VideoSourceMode.externalUrl,
                        selectedColor:
                            BookingAdminTheme.gold.withValues(alpha: 0.18),
                        onSelected: _uploading || _saving
                            ? null
                            : (_) => setState(() =>
                                _sourceMode = _VideoSourceMode.externalUrl),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  if (_sourceMode == _VideoSourceMode.studio) ...[
                    SizedBox(
                      width: double.infinity,
                      child: OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: BookingAdminTheme.gold,
                          side: const BorderSide(color: BookingAdminTheme.gold),
                          padding: const EdgeInsets.symmetric(
                              horizontal: 14, vertical: 12),
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12)),
                        ),
                        icon: const Icon(Icons.video_library_rounded, size: 20),
                        label: Text(
                          _selectedFileName == null
                              ? 'اختيار فيديو من الاستديو'
                              : 'اختيار فيديو آخر من الاستديو',
                          style: const TextStyle(
                            fontFamily: 'Cairo',
                            fontWeight: FontWeight.bold,
                            fontSize: 13,
                          ),
                        ),
                        onPressed: (_uploading || _saving)
                            ? null
                            : _pickVideoFromStudio,
                      ),
                    ),
                    const SizedBox(height: 8),
                    const _HintText(
                      'الصيغة المدعومة: MP4 بحد أقصى 50 ميجابايت. يُرفع الفيديو مباشرةً إلى مساحة ريلز الحجوزات المعزولة.',
                    ),
                    if (_uploadError != null) ...[
                      const SizedBox(height: 10),
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: const Color(0x1FEF4444),
                          border: Border.all(color: const Color(0xFFEF4444)),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Text(
                              _uploadError!,
                              style: const TextStyle(
                                color: Color(0xFFEF4444),
                                fontFamily: 'Cairo',
                                fontSize: 12,
                              ),
                            ),
                            if (_selectedFile != null && !_uploading) ...[
                              const SizedBox(height: 8),
                              Align(
                                alignment: Alignment.centerLeft,
                                child: TextButton.icon(
                                  icon: const Icon(Icons.refresh_rounded,
                                      size: 16),
                                  label: const Text('إعادة محاولة الرفع',
                                      style: TextStyle(
                                          fontFamily: 'Cairo', fontSize: 12)),
                                  onPressed: () =>
                                      _uploadSelectedFile(_selectedFile!),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ],
                    if (_selectedFileName != null || _uploading) ...[
                      const SizedBox(height: 12),
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: BookingAdminTheme.surfaceSecondary(context),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                              color: BookingAdminTheme.border(context)),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (_previewController != null &&
                                _previewReady) ...[
                              ClipRRect(
                                borderRadius: BorderRadius.circular(10),
                                child: ConstrainedBox(
                                  constraints:
                                      const BoxConstraints(maxHeight: 220),
                                  child: Stack(
                                    alignment: Alignment.center,
                                    children: [
                                      AspectRatio(
                                        aspectRatio: _previewController!
                                            .value.aspectRatio,
                                        child: VideoPlayer(_previewController!),
                                      ),
                                      GestureDetector(
                                        onTap: () {
                                          setState(() {
                                            _previewController!.value.isPlaying
                                                ? _previewController!.pause()
                                                : _previewController!.play();
                                          });
                                        },
                                        child: Container(
                                          padding: const EdgeInsets.all(10),
                                          decoration: const BoxDecoration(
                                            color: Colors.black54,
                                            shape: BoxShape.circle,
                                          ),
                                          child: Icon(
                                            _previewController!.value.isPlaying
                                                ? Icons.pause_rounded
                                                : Icons.play_arrow_rounded,
                                            color: Colors.white,
                                            size: 32,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                              const SizedBox(height: 10),
                            ] else if (_previewError) ...[
                              Text(
                                'تعذرت معاينة الفيديو محلياً، لكن يمكنك متابعة الرفع إذا كان الملف صالحاً.',
                                style: TextStyle(
                                  color: BookingAdminTheme.textMute(context),
                                  fontFamily: 'Cairo',
                                  fontSize: 11,
                                ),
                              ),
                              const SizedBox(height: 8),
                            ],
                            if (_selectedFileName != null)
                              Text(
                                'الملف: $_selectedFileName',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: BookingAdminTheme.text(context),
                                  fontFamily: 'Cairo',
                                  fontWeight: FontWeight.bold,
                                  fontSize: 12,
                                ),
                              ),
                            const SizedBox(height: 4),
                            Wrap(
                              spacing: 12,
                              runSpacing: 4,
                              children: [
                                if (_selectedFileSize != null)
                                  Text(
                                    'الحجم: ${BookingReelMediaService.formatBytes(_selectedFileSize!)}',
                                    style: TextStyle(
                                      color:
                                          BookingAdminTheme.textMute(context),
                                      fontFamily: 'Cairo',
                                      fontSize: 11,
                                    ),
                                  ),
                                if (_videoDuration != null)
                                  Text(
                                    'المدة: ${BookingReelMediaService.formatDuration(_videoDuration)}',
                                    style: TextStyle(
                                      color:
                                          BookingAdminTheme.textMute(context),
                                      fontFamily: 'Cairo',
                                      fontSize: 11,
                                    ),
                                  ),
                              ],
                            ),
                            if (_uploading) ...[
                              const SizedBox(height: 10),
                              LinearProgressIndicator(
                                value: _uploadProgress > 0
                                    ? _uploadProgress
                                    : null,
                                color: BookingAdminTheme.gold,
                              ),
                              const SizedBox(height: 6),
                              Text(
                                'جارٍ رفع الفيديو… ${(_uploadProgress * 100).toStringAsFixed(0)}٪',
                                style: const TextStyle(
                                  color: BookingAdminTheme.gold,
                                  fontFamily: 'Cairo',
                                  fontSize: 12,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ] else if (_uploadedVideoUrl != null) ...[
                              const SizedBox(height: 8),
                              const Row(
                                children: [
                                  Icon(Icons.check_circle_rounded,
                                      color: Color(0xFF4ADE80), size: 16),
                                  SizedBox(width: 6),
                                  Text(
                                    'الفيديو جاهز للحفظ',
                                    style: TextStyle(
                                      color: Color(0xFF4ADE80),
                                      fontFamily: 'Cairo',
                                      fontSize: 12,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ],
                              ),
                            ],
                            const SizedBox(height: 8),
                            Align(
                              alignment: Alignment.centerLeft,
                              child: TextButton.icon(
                                icon: const Icon(Icons.close_rounded,
                                    color: Color(0xFFEF4444), size: 16),
                                label: const Text(
                                  'إلغاء الفيديو المختار',
                                  style: TextStyle(
                                    color: Color(0xFFEF4444),
                                    fontFamily: 'Cairo',
                                    fontSize: 12,
                                  ),
                                ),
                                onPressed: _saving ? null : _clearSelectedVideo,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ] else ...[
                    TextFormField(
                      controller: _videoUrlCtrl,
                      textDirection: TextDirection.ltr,
                      style: TextStyle(
                          color: BookingAdminTheme.text(context),
                          fontFamily: 'Cairo',
                          fontSize: 12),
                      decoration: _inputDec('رابط الفيديو الخارجي *',
                          hint: 'https://…',
                          icon: Icons.play_circle_outline_rounded),
                      validator: (v) {
                        if (_sourceMode != _VideoSourceMode.externalUrl) {
                          return null;
                        }
                        return BookingReelMediaService.validateExternalVideoUrl(
                            v);
                      },
                    ),
                    const SizedBox(height: 8),
                    const _HintText(
                      'أدخل رابط فيديو مباشر يبدأ بـ https:// (غير محلي).',
                    ),
                  ],
                  const SizedBox(height: 14),
                  TextFormField(
                    controller: _thumbnailCtrl,
                    textDirection: TextDirection.ltr,
                    style: TextStyle(
                        color: BookingAdminTheme.text(context),
                        fontFamily: 'Cairo',
                        fontSize: 12),
                    decoration: _inputDec('رابط الصورة المصغرة (اختياري)',
                        hint: 'https://…', icon: Icons.image_outlined),
                  ),
                ],
              ),

              const SizedBox(height: 16),

              // ─── بطاقة ربط الريل بمكان حجز منشور (اختياري) ────────────
              _SectionCard(
                dark: dark,
                title: 'ربط بمكان حجز (اختياري)',
                icon: Icons.link_rounded,
                children: [
                  const _HintText(
                    'اختيار المكان اختياري تماماً: عند ربط الريل بمكان منشور يظهر زر «احجز» للمستخدم ويفتح المكان مباشرة، وعند تركه بدون ربط يُنشر كإعلان مستقل دون زر «احجز».',
                  ),
                  const SizedBox(height: 12),
                  if (_linkedVenueId.isNotEmpty) ...[
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: BookingAdminTheme.gold.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: _linkedVenueUnavailable
                              ? const Color(0xFFF59E0B)
                              : BookingAdminTheme.gold.withValues(alpha: 0.6),
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              ClipRRect(
                                borderRadius: BorderRadius.circular(10),
                                child: SizedBox(
                                  width: 48,
                                  height: 48,
                                  child: (_linkedVenueData != null &&
                                          _venueThumbnail(_linkedVenueData!) !=
                                              null)
                                      ? BookingMediaImage(
                                          url: _venueThumbnail(
                                              _linkedVenueData!)!,
                                          width: 48,
                                          height: 48,
                                        )
                                      : Container(
                                          color: BookingAdminTheme.goldSubtle,
                                          child: const Icon(
                                            Icons.holiday_village_outlined,
                                            color: BookingAdminTheme.gold,
                                          ),
                                        ),
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      (_linkedVenueData?['name'] ?? '')
                                              .toString()
                                              .trim()
                                              .isNotEmpty
                                          ? _linkedVenueData!['name'].toString()
                                          : 'مكان مرتبط ($_linkedVenueId)',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontFamily: 'Cairo',
                                        fontWeight: FontWeight.bold,
                                        fontSize: 13.5,
                                        color: BookingAdminTheme.text(context),
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      '${venueCategory(_linkedVenueData?['category'])}${(_linkedVenueData?['location'] ?? '').toString().trim().isNotEmpty ? ' · ${_linkedVenueData!['location']}' : ''}',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontFamily: 'Cairo',
                                        fontSize: 11.5,
                                        color:
                                            BookingAdminTheme.textMute(context),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                          if (_linkedVenueUnavailable) ...[
                            const SizedBox(height: 8),
                            const Text(
                              'تنبيه: المكان المرتبط سابقاً غير منشور أو محذوف حالياً؛ لن يظهر زر «احجز» حتى تختار مكاناً منشوراً أو تزيل الربط.',
                              style: TextStyle(
                                fontFamily: 'Cairo',
                                fontSize: 11.5,
                                color: Color(0xFFD97706),
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                          const SizedBox(height: 10),
                          Wrap(
                            spacing: 8,
                            runSpacing: 6,
                            children: [
                              OutlinedButton.icon(
                                key: const ValueKey('reel-change-venue-btn'),
                                onPressed:
                                    _saving ? null : _showVenuePickerSheet,
                                icon: const Icon(Icons.swap_horiz_rounded,
                                    size: 16),
                                label: const Text(
                                  'تغيير المكان',
                                  style: TextStyle(
                                      fontFamily: 'Cairo', fontSize: 12),
                                ),
                              ),
                              TextButton.icon(
                                key: const ValueKey('reel-unlink-venue-btn'),
                                style: TextButton.styleFrom(
                                  foregroundColor: const Color(0xFFEF4444),
                                ),
                                onPressed: _saving
                                    ? null
                                    : () => setState(() {
                                          _linkedVenueId = '';
                                          _linkedVenueData = null;
                                          _linkedVenueUnavailable = false;
                                        }),
                                icon: const Icon(Icons.link_off_rounded,
                                    size: 16),
                                label: const Text(
                                  'إزالة الربط',
                                  style: TextStyle(
                                      fontFamily: 'Cairo', fontSize: 12),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ] else ...[
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 10),
                      decoration: BoxDecoration(
                        color: BookingAdminTheme.surfaceSecondary(context),
                        borderRadius: BorderRadius.circular(10),
                        border:
                            Border.all(color: BookingAdminTheme.border(context)),
                      ),
                      child: Row(
                        children: [
                          Icon(Icons.campaign_outlined,
                              size: 18,
                              color: BookingAdminTheme.textMute(context)),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'إعلان مستقل (غير مرتبط بمكان حجز)',
                              style: TextStyle(
                                fontFamily: 'Cairo',
                                fontSize: 12.5,
                                color: BookingAdminTheme.textMute(context),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 10),
                    SizedBox(
                      width: double.infinity,
                      child: OutlinedButton.icon(
                        key: const ValueKey('reel-pick-venue-btn'),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: BookingAdminTheme.gold,
                          side: const BorderSide(color: BookingAdminTheme.gold),
                          padding: const EdgeInsets.symmetric(
                              horizontal: 14, vertical: 11),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        onPressed: _saving ? null : _showVenuePickerSheet,
                        icon: _loadingVenues
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: BookingAdminTheme.gold,
                                ),
                              )
                            : const Icon(Icons.storefront_outlined, size: 18),
                        label: const Text(
                          'اختيار مكان حجز منشور (اختياري)',
                          style: TextStyle(
                            fontFamily: 'Cairo',
                            fontWeight: FontWeight.bold,
                            fontSize: 13,
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),

              const SizedBox(height: 16),

              // ─── بطاقة الحالة ─────────────────────────────────────────
              _SectionCard(
                dark: dark,
                title: 'حالة النشر',
                icon: Icons.toggle_on_outlined,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'نشر الريل فوراً',
                              style: TextStyle(
                                color: BookingAdminTheme.text(context),
                                fontFamily: 'Cairo',
                                fontSize: 14,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              _active
                                  ? 'الريل سيظهر للجمهور بعد الحفظ مباشرةً.'
                                  : 'الريل مخفي ولن يظهر للمستخدمين.',
                              style: TextStyle(
                                color: BookingAdminTheme.textMute(context),
                                fontFamily: 'Cairo',
                                fontSize: 12,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Switch.adaptive(
                        value: _active,
                        onChanged: (v) => setState(() => _active = v),
                        activeThumbColor: BookingAdminTheme.gold,
                      ),
                    ],
                  ),
                ],
              ),

              const SizedBox(height: 28),

              // ─── زر الحفظ الرئيسي ────────────────────────────────────
              SizedBox(
                width: double.infinity,
                height: 50,
                child: ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: BookingAdminTheme.gold,
                    foregroundColor: Colors.black87,
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  icon: _saving
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.black54,
                          ),
                        )
                      : Icon(
                          _isEdit
                              ? Icons.save_rounded
                              : Icons.add_circle_outline_rounded,
                          size: 20),
                  label: Text(
                    _uploading
                        ? 'انتظر اكتمال رفع الفيديو…'
                        : _saving
                            ? 'جارٍ الحفظ…'
                            : (_isEdit ? 'حفظ التعديلات' : 'نشر الريل الجديد'),
                    style: const TextStyle(
                      fontFamily: 'Cairo',
                      fontWeight: FontWeight.bold,
                      fontSize: 15,
                    ),
                  ),
                  onPressed: (_saving || _uploading) ? null : _save,
                ),
              ),

              const SizedBox(height: 40),
            ],
          ),
        ),
      ),
    );
  }
}

// ─── Helpers ─────────────────────────────────────────────────────────────────

class _SectionCard extends StatelessWidget {
  final bool dark;
  final String title;
  final IconData icon;
  final List<Widget> children;

  const _SectionCard({
    required this.dark,
    required this.title,
    required this.icon,
    required this.children,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: dark ? BookingAdminTheme.surfaceCard : Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: BookingAdminTheme.border(context)),
        boxShadow: dark
            ? null
            : [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.04),
                  blurRadius: 8,
                  offset: const Offset(0, 2),
                ),
              ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(icon, size: 18, color: BookingAdminTheme.gold),
              const SizedBox(width: 8),
              Text(
                title,
                style: TextStyle(
                  color: BookingAdminTheme.text(context),
                  fontFamily: 'Cairo',
                  fontWeight: FontWeight.bold,
                  fontSize: 13,
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Divider(height: 1, color: BookingAdminTheme.border(context)),
          const SizedBox(height: 14),
          ...children,
        ],
      ),
    );
  }
}

class _HintText extends StatelessWidget {
  final String text;
  const _HintText(this.text);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(right: 4),
      child: Text(
        text,
        textDirection: TextDirection.rtl,
        style: TextStyle(
          color: BookingAdminTheme.textMute(context).withValues(alpha: 0.7),
          fontFamily: 'Cairo',
          fontSize: 11,
        ),
      ),
    );
  }
}

class _VenuePickerSheet extends StatefulWidget {
  final List<Map<String, dynamic>> venues;
  final bool loading;
  final String? loadError;
  final String selectedVenueId;
  final String? Function(Map<String, dynamic>) thumbnailOf;

  const _VenuePickerSheet({
    required this.venues,
    required this.loading,
    required this.loadError,
    required this.selectedVenueId,
    required this.thumbnailOf,
  });

  @override
  State<_VenuePickerSheet> createState() => _VenuePickerSheetState();
}

class _VenuePickerSheetState extends State<_VenuePickerSheet> {
  final TextEditingController _searchCtrl = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final dark = BookingAdminTheme.isDark(context);
    final normQ = bookingNormalize(_query.trim());
    final filtered = widget.venues.where((v) {
      if (normQ.isEmpty) return true;
      final hay = bookingNormalize(
          '${v['name'] ?? ''} ${v['location'] ?? ''} ${venueCategory(v['category'])}');
      return hay.contains(normQ);
    }).toList();

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Container(
        height: MediaQuery.sizeOf(context).height * 0.78,
        decoration: BoxDecoration(
          color: dark ? BookingAdminTheme.surfaceCard : Colors.white,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(22)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                margin: const EdgeInsets.only(top: 10, bottom: 8),
                width: 42,
                height: 4,
                decoration: BoxDecoration(
                  color: Colors.grey.withValues(alpha: 0.4),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
              child: Row(
                children: [
                  const Icon(Icons.storefront_outlined,
                      color: BookingAdminTheme.gold, size: 22),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'اختيار مكان حجز منشور (اختياري)',
                      style: TextStyle(
                        fontFamily: 'Cairo',
                        fontWeight: FontWeight.bold,
                        fontSize: 15,
                        color: BookingAdminTheme.text(context),
                      ),
                    ),
                  ),
                  IconButton(
                    icon: Icon(Icons.close_rounded,
                        color: BookingAdminTheme.icon(context)),
                    onPressed: () => Navigator.pop(context),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
              child: TextField(
                key: const ValueKey('reel-venue-picker-search'),
                controller: _searchCtrl,
                onChanged: (val) => setState(() => _query = val),
                textDirection: TextDirection.rtl,
                style: TextStyle(
                  color: BookingAdminTheme.text(context),
                  fontFamily: 'Cairo',
                  fontSize: 13,
                ),
                decoration: InputDecoration(
                  hintText: 'ابحث باسم المكان أو المدينة…',
                  hintStyle: TextStyle(
                    color: BookingAdminTheme.textMute(context),
                    fontFamily: 'Cairo',
                    fontSize: 12,
                  ),
                  prefixIcon: Icon(Icons.search_rounded,
                      color: BookingAdminTheme.icon(context), size: 20),
                  suffixIcon: _query.isNotEmpty
                      ? IconButton(
                          icon: const Icon(Icons.clear, size: 18),
                          onPressed: () {
                            _searchCtrl.clear();
                            setState(() => _query = '');
                          },
                        )
                      : null,
                  filled: true,
                  fillColor: BookingAdminTheme.surfaceSecondary(context),
                  contentPadding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide:
                        BorderSide(color: BookingAdminTheme.border(context)),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide:
                        BorderSide(color: BookingAdminTheme.border(context)),
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: () => Navigator.pop(context, const {'__clear__': true}),
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  decoration: BoxDecoration(
                    color: widget.selectedVenueId.isEmpty
                        ? BookingAdminTheme.gold.withValues(alpha: 0.14)
                        : BookingAdminTheme.surfaceSecondary(context),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: widget.selectedVenueId.isEmpty
                          ? BookingAdminTheme.gold
                          : BookingAdminTheme.border(context),
                    ),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.campaign_outlined,
                          color: BookingAdminTheme.gold, size: 20),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'بدون ربط بمكان (إعلان مستقل)',
                              style: TextStyle(
                                fontFamily: 'Cairo',
                                fontWeight: FontWeight.bold,
                                fontSize: 13,
                                color: BookingAdminTheme.text(context),
                              ),
                            ),
                            Text(
                              'يُنشر الريل كإعلان عام دون إظهار زر «احجز»',
                              style: TextStyle(
                                fontFamily: 'Cairo',
                                fontSize: 11,
                                color: BookingAdminTheme.textMute(context),
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (widget.selectedVenueId.isEmpty)
                        const Icon(Icons.check_circle_rounded,
                            color: BookingAdminTheme.gold, size: 20),
                    ],
                  ),
                ),
              ),
            ),
            Divider(height: 1, color: BookingAdminTheme.border(context)),
            Expanded(
              child: widget.loading
                  ? const Center(
                      child: CircularProgressIndicator(
                          color: BookingAdminTheme.gold),
                    )
                  : filtered.isEmpty
                      ? Center(
                          child: Padding(
                            padding: const EdgeInsets.all(24),
                            child: Text(
                              widget.loadError ??
                                  'لا توجد أماكن حجز منشورة مطابقة للبحث حالياً.',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontFamily: 'Cairo',
                                color: BookingAdminTheme.textMute(context),
                                fontSize: 13,
                              ),
                            ),
                          ),
                        )
                      : ListView.separated(
                          padding: const EdgeInsets.all(16),
                          itemCount: filtered.length,
                          separatorBuilder: (_, __) =>
                              const SizedBox(height: 8),
                          itemBuilder: (_, idx) {
                            final v = filtered[idx];
                            final vid = (v['id'] ?? '').toString();
                            final vName =
                                (v['name'] ?? 'مكان بدون اسم').toString();
                            final vLoc = (v['location'] ?? '').toString();
                            final vCat = venueCategory(v['category']);
                            final vPrice = bookingStartingPrice(v);
                            final thumb = widget.thumbnailOf(v);
                            final selected = vid == widget.selectedVenueId;

                            return InkWell(
                              borderRadius: BorderRadius.circular(12),
                              onTap: () => Navigator.pop(context, v),
                              child: Container(
                                padding: const EdgeInsets.all(10),
                                decoration: BoxDecoration(
                                  color: selected
                                      ? BookingAdminTheme.gold
                                          .withValues(alpha: 0.14)
                                      : BookingAdminTheme.surfaceSecondary(
                                          context),
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(
                                    color: selected
                                        ? BookingAdminTheme.gold
                                        : BookingAdminTheme.border(context),
                                    width: selected ? 1.4 : 1.0,
                                  ),
                                ),
                                child: Row(
                                  children: [
                                    ClipRRect(
                                      borderRadius: BorderRadius.circular(10),
                                      child: SizedBox(
                                        width: 52,
                                        height: 52,
                                        child: thumb != null
                                            ? BookingMediaImage(
                                                url: thumb,
                                                width: 52,
                                                height: 52,
                                              )
                                            : Container(
                                                color:
                                                    BookingAdminTheme.goldSubtle,
                                                child: const Icon(
                                                  Icons
                                                      .holiday_village_outlined,
                                                  color: BookingAdminTheme.gold,
                                                ),
                                              ),
                                      ),
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            vName,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              fontFamily: 'Cairo',
                                              fontWeight: FontWeight.bold,
                                              fontSize: 13.5,
                                              color: BookingAdminTheme.text(
                                                  context),
                                            ),
                                          ),
                                          const SizedBox(height: 2),
                                          Text(
                                            '$vCat${vLoc.isNotEmpty ? ' · $vLoc' : ''}',
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              fontFamily: 'Cairo',
                                              fontSize: 11.5,
                                              color: BookingAdminTheme.textMute(
                                                  context),
                                            ),
                                          ),
                                          if (vPrice > 0)
                                            Text(
                                              'يبدأ من ${bookingMoney(vPrice)}',
                                              style: const TextStyle(
                                                fontFamily: 'Cairo',
                                                fontSize: 11,
                                                fontWeight: FontWeight.w600,
                                                color: BookingAdminTheme.gold,
                                              ),
                                            ),
                                        ],
                                      ),
                                    ),
                                    if (selected)
                                      const Icon(
                                        Icons.check_circle_rounded,
                                        color: BookingAdminTheme.gold,
                                        size: 22,
                                      ),
                                  ],
                                ),
                              ),
                            );
                          },
                        ),
            ),
          ],
        ),
      ),
    );
  }
}
