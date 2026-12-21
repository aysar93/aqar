import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

/// Typed exception thrown when a Property Reel video fails client validation
/// or server-side upload to R2.
class ReelUploadException implements Exception {
  const ReelUploadException({
    required this.code,
    required this.messageAr,
    this.actualSizeMb,
    this.maxSizeMb,
  });

  final String code;
  final String messageAr;
  final double? actualSizeMb;
  final int? maxSizeMb;

  @override
  String toString() => messageAr;
}

/// Persistent configuration loaded from Firestore `settings/reels` and shared
/// across the Admin settings tab, property video pickers, upload service, and player.
class ReelSettingsModel {
  const ReelSettingsModel({
    this.adminMaxSizeMb = defaultAdminMaxMb,
    this.propertyMaxSizeMb = defaultPropertyMaxMb,
    this.minSizeKb = defaultMinSizeKb,
    this.maxDurationSeconds = defaultMaxDurationSeconds,
    this.preloadCount = defaultPreloadCount,
    this.autoplay = true,
    this.defaultMuted = false,
    this.reportsEnabled = true,
    this.uploadsEnabled = true,
    this.allowedExtensions = workerAllowedExtensions,
  });

  /// Hard limits enforced by `cloudflare/reels-worker/src/index.js`
  /// (`LIMITS.adminMaxBytes = 100 MB`, `LIMITS.propertyMaxBytes = 50 MB`).
  static const int workerAdminMaxMb = 100;
  static const int workerPropertyMaxMb = 50;

  static const int defaultAdminMaxMb = 100;
  static const int defaultPropertyMaxMb = 50;
  static const int defaultMinSizeKb = 50;
  static const int defaultMaxDurationSeconds = 30;
  static const int defaultPreloadCount = 2;

  static const List<String> workerAllowedExtensions = <String>[
    'mp4',
    'mov',
    'm4v',
  ];

  final int adminMaxSizeMb;
  final int propertyMaxSizeMb;
  final int minSizeKb;
  final int maxDurationSeconds;
  final int preloadCount;
  final bool autoplay;
  final bool defaultMuted;
  final bool reportsEnabled;
  final bool uploadsEnabled;
  final List<String> allowedExtensions;

  static const defaults = ReelSettingsModel();

  factory ReelSettingsModel.fromMap(Map<String, dynamic>? data) {
    if (data == null || data.isEmpty) return defaults;

    final rawAdminMax =
        _toInt(data['adminMaxSizeMb'] ?? data['maxVideoSizeMb']) ??
            defaultAdminMaxMb;
    final rawPropertyMax =
        _toInt(data['propertyMaxSizeMb']) ?? defaultPropertyMaxMb;
    final rawMinKb = _toInt(data['minSizeKb']) ?? defaultMinSizeKb;
    final rawDuration =
        _toInt(data['maxDurationSeconds']) ?? defaultMaxDurationSeconds;
    final rawPreload = _toInt(data['preloadCount']) ?? defaultPreloadCount;

    final rawExtList = data['allowedExtensions'];
    final parsedExt = <String>[];
    if (rawExtList is Iterable) {
      for (final item in rawExtList) {
        final norm = normalizeExtension('$item');
        if (workerAllowedExtensions.contains(norm) &&
            !parsedExt.contains(norm)) {
          parsedExt.add(norm);
        }
      }
    }

    return ReelSettingsModel(
      adminMaxSizeMb: rawAdminMax.clamp(1, workerAdminMaxMb),
      propertyMaxSizeMb: rawPropertyMax.clamp(1, workerPropertyMaxMb),
      minSizeKb: rawMinKb.clamp(1, 1024),
      maxDurationSeconds: rawDuration.clamp(5, 300),
      preloadCount: rawPreload.clamp(1, 5),
      autoplay: data['autoplay'] != false,
      defaultMuted: data['defaultMuted'] == true,
      reportsEnabled: data['reportsEnabled'] != false,
      uploadsEnabled: data['uploadsEnabled'] != false,
      allowedExtensions:
          parsedExt.isEmpty ? workerAllowedExtensions : parsedExt,
    );
  }

  Map<String, dynamic> toFirestoreMap() {
    return <String, dynamic>{
      'adminMaxSizeMb': adminMaxSizeMb.clamp(1, workerAdminMaxMb),
      // Keep legacy alias aligned with admin max size for backwards compatibility.
      'maxVideoSizeMb': adminMaxSizeMb.clamp(1, workerAdminMaxMb),
      'propertyMaxSizeMb': propertyMaxSizeMb.clamp(1, workerPropertyMaxMb),
      'minSizeKb': minSizeKb.clamp(1, 1024),
      'maxDurationSeconds': maxDurationSeconds.clamp(5, 300),
      'preloadCount': preloadCount.clamp(1, 5),
      'autoplay': autoplay,
      'defaultMuted': defaultMuted,
      'reportsEnabled': reportsEnabled,
      'uploadsEnabled': uploadsEnabled,
      'allowedExtensions': allowedExtensions
          .map(normalizeExtension)
          .where((e) => workerAllowedExtensions.contains(e))
          .toList(),
      'qualities': const ['auto', '360p', '720p', '1080p'],
    };
  }

  int maxSizeMbFor({String? scope, bool isProperty = false}) {
    final propertyScope = isProperty || scope?.trim().toLowerCase() == 'property';
    return propertyScope ? propertyMaxSizeMb : adminMaxSizeMb;
  }

  int maxSizeBytesFor({String? scope, bool isProperty = false}) =>
      maxSizeMbFor(scope: scope, isProperty: isProperty) * 1024 * 1024;

  String get allowedExtensionsLabel =>
      allowedExtensions.map((e) => e.toUpperCase()).join('، ');

  /// Validates a candidate video against configured rules and server hard limits.
  /// Throws [ReelUploadException] with an informative Arabic message if invalid.
  void assertValidVideo({
    required int byteLength,
    required String fileName,
    String? scope,
    bool isProperty = false,
  }) {
    if (!uploadsEnabled) {
      throw const ReelUploadException(
        code: 'uploads_disabled',
        messageAr:
            'تم إيقاف رفع فيديوهات الريلز مؤقتاً من لوحة إدارة التطبيق.',
      );
    }

    if (byteLength <= 0) {
      throw const ReelUploadException(
        code: 'empty_video',
        messageAr: 'ملف الفيديو المختار فارغ أو تالف. اختر ملف فيديو صالحاً.',
      );
    }

    final ext = extractExtension(fileName);
    if (ext.isEmpty || !allowedExtensions.contains(ext)) {
      throw ReelUploadException(
        code: 'unsupported_video_type',
        messageAr:
            'صيغة الفيديو غير مدعومة (${ext.isEmpty ? 'غير معروفة' : ext.toUpperCase()}). الصيغ المسموحة: $allowedExtensionsLabel.',
      );
    }

    final minBytes = minSizeKb * 1024;
    if (byteLength < minBytes) {
      final sizeKb = (byteLength / 1024).toStringAsFixed(0);
      throw ReelUploadException(
        code: 'video_too_small',
        messageAr:
            'حجم الفيديو صغير جداً ($sizeKb KB). الحد الأدنى المسموح هو $minSizeKb KB.',
      );
    }

    final maxMb = maxSizeMbFor(scope: scope, isProperty: isProperty);
    final maxBytes = maxMb * 1024 * 1024;
    if (byteLength > maxBytes) {
      final actualMb = byteLength / (1024 * 1024);
      throw ReelUploadException(
        code: 'video_too_large',
        actualSizeMb: actualMb,
        maxSizeMb: maxMb,
        messageAr:
            'حجم الفيديو (${actualMb.toStringAsFixed(1)} MB) يتجاوز الحد الأقصى المسموح ($maxMb MB). يرجى تقليل دقة الفيديو أو تقصير مدته ثم إعادة المحاولة.',
      );
    }
  }

  static String extractExtension(String fileName) {
    final trimmed = fileName.trim().toLowerCase();
    final dotIndex = trimmed.lastIndexOf('.');
    if (dotIndex < 0 || dotIndex == trimmed.length - 1) return '';
    return normalizeExtension(trimmed.substring(dotIndex + 1));
  }

  static String normalizeExtension(String raw) =>
      raw.trim().toLowerCase().replaceFirst(RegExp(r'^\.+'), '');

  /// Maps file extension / picker MIME type to a MIME type accepted by the
  /// Cloudflare Worker (`video/mp4`, `video/quicktime`, `video/x-m4v`).
  /// `.webm` is mapped to `video/webm` so both client and server reject it
  /// explicitly instead of mislabeling it as `video/mp4`.
  static String resolveVideoContentType(
    String fileName, {
    String? fallbackMime,
  }) {
    final ext = extractExtension(fileName);
    switch (ext) {
      case 'mov':
        return 'video/quicktime';
      case 'webm':
        return 'video/webm';
      case 'm4v':
        return 'video/x-m4v';
      case 'mp4':
        return 'video/mp4';
    }
    final clean = (fallbackMime ?? '').split(';').first.trim().toLowerCase();
    if (clean == 'video/mp4' ||
        clean == 'video/quicktime' ||
        clean == 'video/webm' ||
        clean == 'video/x-m4v') {
      return clean;
    }
    return 'video/mp4';
  }

  /// Validates admin form inputs before writing to Firestore `settings/reels`.
  static String? validateAdminForm({
    required String adminMaxMbText,
    required String propertyMaxMbText,
    required String minSizeKbText,
    required String maxDurationText,
    required String preloadCountText,
    required List<String> allowedExtensions,
  }) {
    final adminMax = int.tryParse(adminMaxMbText.trim());
    if (adminMax == null || adminMax < 1 || adminMax > workerAdminMaxMb) {
      return 'الحد الأقصى لفيديو الإدارة يجب أن يكون بين 1 و$workerAdminMaxMb MB (سقف الخادم الفعلي).';
    }
    final propMax = int.tryParse(propertyMaxMbText.trim());
    if (propMax == null || propMax < 1 || propMax > workerPropertyMaxMb) {
      return 'الحد الأقصى لفيديو العقار يجب أن يكون بين 1 و$workerPropertyMaxMb MB (سقف الخادم الفعلي).';
    }
    final minKb = int.tryParse(minSizeKbText.trim());
    if (minKb == null || minKb < 1 || minKb > 1024) {
      return 'الحد الأدنى لحجم الفيديو يجب أن يكون بين 1 و1024 KB.';
    }
    final duration = int.tryParse(maxDurationText.trim());
    if (duration == null || duration < 5 || duration > 300) {
      return 'المدة القصوى للفيديو يجب أن تكون بين 5 و300 ثانية.';
    }
    final preload = int.tryParse(preloadCountText.trim());
    if (preload == null || preload < 1 || preload > 5) {
      return 'عدد الفيديوهات المحملة مسبقاً يجب أن يكون بين 1 و5.';
    }
    if (allowedExtensions.isEmpty) {
      return 'يجب اختيار صيغة فيديو واحدة على الأقل.';
    }
    return null;
  }

  /// Translates Cloudflare Worker HTTP error codes into clear Arabic messages.
  static ReelUploadException translateWorkerError({
    required int statusCode,
    required String errorCode,
    int? byteLength,
    required ReelSettingsModel settings,
    String? scope,
  }) {
    final actualMb = byteLength != null ? byteLength / (1024 * 1024) : null;
    final maxMb = settings.maxSizeMbFor(scope: scope);

    switch (errorCode) {
      case 'video_too_large':
        final sizePart = actualMb != null
            ? 'حجم الفيديو (${actualMb.toStringAsFixed(1)} MB)'
            : 'حجم الفيديو';
        return ReelUploadException(
          code: errorCode,
          actualSizeMb: actualMb,
          maxSizeMb: maxMb,
          messageAr:
              '$sizePart يتجاوز الحد الأقصى المسموح على الخادم ($maxMb MB). يرجى تقليل حجم الفيديو أو جودته وإعادة المحاولة.',
        );
      case 'unsupported_video_type':
      case 'invalid_video_content':
        return const ReelUploadException(
          code: 'unsupported_video_type',
          messageAr:
              'صيغة أو محتوى الفيديو غير مدعوم. يرجى استخدام ملف MP4 أو MOV أو M4V صالح متوافق مع Android وiOS.',
        );
      case 'video_duration_exceeded':
        return ReelUploadException(
          code: errorCode,
          messageAr:
              'مدة الفيديو تتجاوز الحد الأقصى المسموح (${settings.maxDurationSeconds} ثانية). يرجى تقصير الفيديو وإعادة المحاولة.',
        );
      case 'unreadable_video_duration':
        return const ReelUploadException(
          code: 'unreadable_video_duration',
          messageAr:
              'تعذر قراءة مدة ملف الفيديو من بياناته. يرجى تصدير الفيديو بصيغة MP4 أو MOV قياسية وإعادة المحاولة.',
        );
      case 'empty_video':
        return const ReelUploadException(
          code: 'empty_video',
          messageAr: 'ملف الفيديو فارغ أو لم يكتمل إرساله.',
        );
      case 'video_too_small':
        return ReelUploadException(
          code: 'video_too_small',
          messageAr:
              'حجم الفيديو أصغر من الحد الأدنى المسموح (${settings.minSizeKb} KB).',
        );
      case 'uploads_disabled':
        return const ReelUploadException(
          code: 'uploads_disabled',
          messageAr: 'تم إيقاف رفع الفيديوهات مؤقتاً من قبل الإدارة.',
        );
      case 'account_blocked':
        return const ReelUploadException(
          code: 'account_blocked',
          messageAr: 'حسابك مقيد حالياً ولا يمكنه رفع أو تعديل الفيديوهات.',
        );
      case 'daily_upload_quota_exceeded':
        return const ReelUploadException(
          code: 'daily_upload_quota_exceeded',
          messageAr:
              'تم تجاوز الحد اليومي المسموح لرفع الفيديوهات (5 فيديوهات أو 200 MB يومياً). حاول غداً.',
        );
      case 'upload_rate_limited':
        return const ReelUploadException(
          code: 'upload_rate_limited',
          messageAr:
              'يرجى الانتظار 15 ثانية قبل رفع فيديو آخر.',
        );
      case 'admin_required':
        return const ReelUploadException(
          code: 'admin_required',
          messageAr: 'هذه العملية متاحة لحسابات الإدارة فقط.',
        );
      case 'property_ownership_required':
      case 'property_not_found':
        return ReelUploadException(
          code: errorCode,
          messageAr:
              'تعذر التحقق من ملكية العقار على الخادم. تأكد من حفظ العقار وحسابك ثم حاول مجدداً.',
        );
      case 'AUTH_REQUIRED':
      case 'invalid_token':
        return ReelUploadException(
          code: errorCode,
          messageAr:
              'تعذر التحقق من جلسة الحساب لدى الخادم ($errorCode). يرجى تسجيل الدخول مجدداً والمحاولة في البيئة الصحيحة.',
        );
      default:
        return ReelUploadException(
          code: errorCode,
          messageAr:
              'تعذر رفع الفيديو (رمز $statusCode: $errorCode). تحقق من اتصال الإنترنت وحجم الفيديو ثم أعد المحاولة.',
        );
    }
  }

  /// Validates a local video file before upload: extension, size bounds,
  /// ISO BMFF (`ftyp`) container signature, and container duration (`moov`).
  Future<double> assertValidVideoFile({
    required File file,
    String? fileName,
    String? scope,
    bool isProperty = false,
  }) async {
    if (!await file.exists()) {
      throw const ReelUploadException(
        code: 'empty_video',
        messageAr: 'ملف الفيديو المختار غير موجود أو تم نقله. أعد اختياره.',
      );
    }
    final byteLength = await file.length();
    final effectiveName = (fileName != null && fileName.trim().isNotEmpty)
        ? fileName.trim()
        : file.path.split(RegExp(r'[\\/]')).last;
    assertValidVideo(
      byteLength: byteLength,
      fileName: effectiveName,
      scope: scope,
      isProperty: isProperty,
    );

    final inspection = await inspectIsoBmffFile(file);
    if (!inspection.validSignature) {
      throw const ReelUploadException(
        code: 'unsupported_video_type',
        messageAr:
            'صيغة أو محتوى الفيديو غير مدعوم. يرجى استخدام ملف MP4 أو MOV أو M4V صالح متوافق مع Android وiOS.',
      );
    }
    final duration = inspection.durationSeconds;
    if (duration == null || !duration.isFinite || duration <= 0) {
      throw const ReelUploadException(
        code: 'unreadable_video_duration',
        messageAr:
            'تعذر قراءة مدة ملف الفيديو من بياناته. يرجى تصدير الفيديو بصيغة MP4 أو MOV قياسية وإعادة المحاولة.',
      );
    }
    if (duration > maxDurationSeconds) {
      throw ReelUploadException(
        code: 'video_duration_exceeded',
        messageAr:
            'مدة الفيديو (${duration.ceil()} ثانية) تتجاوز الحد الأقصى المسموح ($maxDurationSeconds ثانية). يرجى تقصير الفيديو وإعادة المحاولة.',
      );
    }
    return duration;
  }

  /// Inspects an MP4/MOV/M4V file via bounded box seeking without buffering
  /// the entire media payload in memory.
  static Future<({bool validSignature, double? durationSeconds})>
      inspectIsoBmffFile(File file) async {
    final length = await file.length();
    if (length < 16) return (validSignature: false, durationSeconds: null);
    final raf = await file.open();
    try {
      final head = await raf.read(12);
      if (head.length < 12) {
        return (validSignature: false, durationSeconds: null);
      }
      final hasFtyp = head[4] == 0x66 &&
          head[5] == 0x74 &&
          head[6] == 0x79 &&
          head[7] == 0x70;
      if (!hasFtyp) return (validSignature: false, durationSeconds: null);

      var offset = 0;
      const maxMoovReadBytes = 8 * 1024 * 1024;
      while (offset + 8 <= length) {
        await raf.setPosition(offset);
        final hdr = await raf.read(16);
        if (hdr.length < 8) break;
        var boxSize = _readU32(hdr, 0);
        final type = String.fromCharCodes(hdr.sublist(4, 8));
        var headerSize = 8;
        if (boxSize == 1) {
          if (hdr.length < 16) break;
          boxSize = _readU64(hdr, 8);
          headerSize = 16;
        } else if (boxSize == 0) {
          boxSize = length - offset;
        }
        if (boxSize < headerSize || offset + boxSize > length) break;
        if (type == 'moov') {
          if (boxSize > maxMoovReadBytes) {
            return (validSignature: true, durationSeconds: null);
          }
          await raf.setPosition(offset);
          final moovWithHeader = await raf.read(boxSize);
          final duration = parseIsoBmffDurationSeconds(moovWithHeader);
          return (validSignature: true, durationSeconds: duration);
        }
        offset += boxSize;
      }
      return (validSignature: true, durationSeconds: null);
    } finally {
      await raf.close();
    }
  }

  /// Parses MP4/MOV/M4V container duration from `moov -> mvhd / trak -> tkhd / mdia -> mdhd`.
  static double? parseIsoBmffDurationSeconds(Uint8List bytes) {
    if (bytes.length < 16) return null;
    var mvhdTimescale = 0;
    double? mvhdSeconds;
    var maxTrackSeconds = 0.0;

    void walkBoxes(
      int start,
      int end,
      void Function(String type, int bodyStart, int boxEnd) visitor,
    ) {
      var offset = start;
      while (offset + 8 <= end) {
        var size = _readU32(bytes, offset);
        final type = String.fromCharCodes(bytes.sublist(offset + 4, offset + 8));
        var headerSize = 8;
        if (size == 1) {
          if (offset + 16 > end) break;
          size = _readU64(bytes, offset + 8);
          headerSize = 16;
        } else if (size == 0) {
          size = end - offset;
        }
        if (size < headerSize || offset + size > end) break;
        visitor(type, offset + headerSize, offset + size);
        offset += size;
      }
    }

    walkBoxes(0, bytes.length, (topType, mStart, mEnd) {
      if (topType != 'moov') return;
      final rawTkhdDurations = <int>[];
      walkBoxes(mStart, mEnd, (childType, cStart, cEnd) {
        if (childType == 'mvhd' && cStart + 4 <= cEnd) {
          final version = bytes[cStart];
          if (version == 0 && cStart + 20 <= cEnd) {
            final ts = _readU32(bytes, cStart + 12);
            final dur = _readU32(bytes, cStart + 16);
            if (ts > 0 && dur > 0) {
              mvhdTimescale = ts;
              mvhdSeconds = dur / ts;
            }
          } else if (version == 1 && cStart + 32 <= cEnd) {
            final ts = _readU32(bytes, cStart + 20);
            final dur = _readU64(bytes, cStart + 24);
            if (ts > 0 && dur > 0) {
              mvhdTimescale = ts;
              mvhdSeconds = dur / ts;
            }
          }
        } else if (childType == 'trak') {
          walkBoxes(cStart, cEnd, (tType, tStart, tEnd) {
            if (tType == 'tkhd' && tStart + 4 <= tEnd) {
              final version = bytes[tStart];
              if (version == 0 && tStart + 24 <= tEnd) {
                rawTkhdDurations.add(_readU32(bytes, tStart + 20));
              } else if (version == 1 && tStart + 36 <= tEnd) {
                rawTkhdDurations.add(_readU64(bytes, tStart + 28));
              }
            } else if (tType == 'mdia') {
              walkBoxes(tStart, tEnd, (mdType, mdStart, mdEnd) {
                if (mdType != 'mdhd' || mdStart + 4 > mdEnd) return;
                final version = bytes[mdStart];
                if (version == 0 && mdStart + 20 <= mdEnd) {
                  final ts = _readU32(bytes, mdStart + 12);
                  final dur = _readU32(bytes, mdStart + 16);
                  if (ts > 0 && dur > 0) {
                    maxTrackSeconds = math.max(maxTrackSeconds, dur / ts);
                  }
                } else if (version == 1 && mdStart + 32 <= mdEnd) {
                  final ts = _readU32(bytes, mdStart + 20);
                  final dur = _readU64(bytes, mdStart + 24);
                  if (ts > 0 && dur > 0) {
                    maxTrackSeconds = math.max(maxTrackSeconds, dur / ts);
                  }
                }
              });
            }
          });
        }
      });
      if (mvhdTimescale > 0) {
        for (final tkDur in rawTkhdDurations) {
          if (tkDur > 0) {
            maxTrackSeconds = math.max(maxTrackSeconds, tkDur / mvhdTimescale);
          }
        }
      }
    });

    if (mvhdSeconds == null || !mvhdSeconds!.isFinite || mvhdSeconds! <= 0) {
      return null;
    }
    final effective = math.max(mvhdSeconds!, maxTrackSeconds);
    return effective.isFinite && effective > 0 ? effective : null;
  }

  static int _readU32(Uint8List bytes, int off) =>
      ((bytes[off] << 24) |
          (bytes[off + 1] << 16) |
          (bytes[off + 2] << 8) |
          bytes[off + 3]) &
      0xFFFFFFFF;

  static int _readU64(Uint8List bytes, int off) {
    final hi = _readU32(bytes, off);
    final lo = _readU32(bytes, off + 4);
    return hi * 4294967296 + lo;
  }

  static int? _toInt(dynamic value) {
    if (value is int) return value;
    if (value is num) return value.round();
    if (value is String) return int.tryParse(value.trim());
    return null;
  }
}
