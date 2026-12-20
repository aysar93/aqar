import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:aqar/bookings_staging_main.dart';
import 'package:aqar/moderation/user_blocks.dart';
import 'package:aqar/reels/models/reel_model.dart';
import 'package:aqar/reels/services/reel_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

void main() {
  group('G16 — ReelSettingsModel & upload validation', () {
    test('defaults reflect Worker hard limits cleanly', () {
      const s = ReelSettingsModel.defaults;
      expect(s.adminMaxSizeMb, 100);
      expect(s.propertyMaxSizeMb, 50);
      expect(s.minSizeKb, 50);
      expect(s.maxDurationSeconds, 30);
      expect(s.preloadCount, 2);
      expect(s.uploadsEnabled, isTrue);
      expect(s.autoplay, isTrue);
      expect(s.defaultMuted, isFalse);
      expect(s.reportsEnabled, isTrue);
      expect(s.allowedExtensions, ['mp4', 'mov', 'm4v']);
    });

    test('fromMap clamps values above Cloudflare Worker limits and round-trips cleanly', () {
      final oversized = ReelSettingsModel.fromMap({
        'adminMaxSizeMb': 999,
        'propertyMaxSizeMb': 120,
        'minSizeKb': 0,
        'maxDurationSeconds': 1000,
        'preloadCount': 99,
        'allowedExtensions': ['mp4', 'exe', 'mov'],
        'uploadsEnabled': false,
        'autoplay': false,
        'defaultMuted': true,
        'reportsEnabled': false,
      });

      expect(oversized.adminMaxSizeMb, ReelSettingsModel.workerAdminMaxMb);
      expect(oversized.propertyMaxSizeMb, ReelSettingsModel.workerPropertyMaxMb);
      expect(oversized.minSizeKb, 1);
      expect(oversized.maxDurationSeconds, 300);
      expect(oversized.preloadCount, 5);
      expect(oversized.allowedExtensions, ['mp4', 'mov']);
      expect(oversized.uploadsEnabled, isFalse);
      expect(oversized.autoplay, isFalse);
      expect(oversized.defaultMuted, isTrue);
      expect(oversized.reportsEnabled, isFalse);

      final roundTrip = ReelSettingsModel.fromMap(oversized.toFirestoreMap());
      expect(roundTrip.adminMaxSizeMb, oversized.adminMaxSizeMb);
      expect(roundTrip.propertyMaxSizeMb, oversized.propertyMaxSizeMb);
      expect(roundTrip.allowedExtensions, ['mp4', 'mov']);
      expect(roundTrip.uploadsEnabled, isFalse);
      expect(roundTrip.defaultMuted, isTrue);

      // G20: WEBM must be stripped cleanly when reading legacy settings docs
      final legacyWithWebm = ReelSettingsModel.fromMap({
        'allowedExtensions': ['mp4', 'webm', 'mov', 'm4v'],
      });
      expect(legacyWithWebm.allowedExtensions, ['mp4', 'mov', 'm4v']);
      expect(
        () => legacyWithWebm.assertValidVideo(
          byteLength: 1024 * 1024,
          fileName: 'clip.webm',
          scope: 'property',
        ),
        throwsA(
          isA<ReelUploadException>()
              .having((e) => e.code, 'code', 'unsupported_video_type'),
        ),
      );
    });

    test('assertValidVideo rejects oversized property video with actual MB and limit MB', () {
      const settings = ReelSettingsModel(
        adminMaxSizeMb: 80,
        propertyMaxSizeMb: 25,
        minSizeKb: 50,
      );

      final tooBigBytes = (32.4 * 1024 * 1024).round();
      expect(
        () => settings.assertValidVideo(
          byteLength: tooBigBytes,
          fileName: 'villa_tour.mp4',
          scope: 'property',
        ),
        throwsA(
          isA<ReelUploadException>()
              .having((e) => e.code, 'code', 'video_too_large')
              .having((e) => e.maxSizeMb, 'maxSizeMb', 25)
              .having((e) => e.messageAr, 'messageAr',
                  allOf(contains('32.4 MB'), contains('25 MB'))),
        ),
      );

      // Same size passes under Admin limit (80 MB) when scope is null/admin reel.
      expect(
        () => settings.assertValidVideo(
          byteLength: tooBigBytes,
          fileName: 'villa_tour.mp4',
        ),
        returnsNormally,
      );
    });

    test('assertValidVideo rejects unsupported extension, small files, and disabled uploads', () {
      const settings = ReelSettingsModel(
        allowedExtensions: ['mp4', 'mov'],
        minSizeKb: 100,
      );

      expect(
        () => settings.assertValidVideo(
          byteLength: 5 * 1024 * 1024,
          fileName: 'clip.mkv',
          scope: 'property',
        ),
        throwsA(
          isA<ReelUploadException>()
              .having((e) => e.code, 'code', 'unsupported_video_type')
              .having((e) => e.messageAr, 'messageAr',
                  allOf(contains('MKV'), contains('MP4'))),
        ),
      );

      expect(
        () => settings.assertValidVideo(
          byteLength: 20 * 1024,
          fileName: 'tiny.mp4',
        ),
        throwsA(
          isA<ReelUploadException>()
              .having((e) => e.code, 'code', 'video_too_small')
              .having((e) => e.messageAr, 'messageAr', contains('100 KB')),
        ),
      );

      const disabled = ReelSettingsModel(uploadsEnabled: false);
      expect(
        () => disabled.assertValidVideo(
          byteLength: 5 * 1024 * 1024,
          fileName: 'ok.mp4',
        ),
        throwsA(
          isA<ReelUploadException>()
              .having((e) => e.code, 'code', 'uploads_disabled'),
        ),
      );
    });

    test('resolveVideoContentType maps extensions to Worker-accepted MIME types', () {
      expect(ReelSettingsModel.resolveVideoContentType('a.mp4'), 'video/mp4');
      expect(ReelSettingsModel.resolveVideoContentType('a.MOV'), 'video/quicktime');
      expect(ReelSettingsModel.resolveVideoContentType('a.webm'), 'video/webm');
      expect(ReelSettingsModel.resolveVideoContentType('a.m4v'), 'video/x-m4v');
    });

    test('validateAdminForm enforces Worker ceilings and positive numeric bounds', () {
      expect(
        ReelSettingsModel.validateAdminForm(
          adminMaxMbText: '150',
          propertyMaxMbText: '50',
          minSizeKbText: '50',
          maxDurationText: '30',
          preloadCountText: '2',
          allowedExtensions: const ['mp4'],
        ),
        contains('100 MB'),
      );

      expect(
        ReelSettingsModel.validateAdminForm(
          adminMaxMbText: '100',
          propertyMaxMbText: '75',
          minSizeKbText: '50',
          maxDurationText: '30',
          preloadCountText: '2',
          allowedExtensions: const ['mp4'],
        ),
        contains('50 MB'),
      );

      expect(
        ReelSettingsModel.validateAdminForm(
          adminMaxMbText: '80',
          propertyMaxMbText: '35',
          minSizeKbText: '50',
          maxDurationText: '45',
          preloadCountText: '3',
          allowedExtensions: const ['mp4', 'mov'],
        ),
        isNull,
      );
    });

    test('translateWorkerError maps HTTP 413 & 429 cleanly in Arabic', () {
      final e413 = ReelSettingsModel.translateWorkerError(
        statusCode: 413,
        errorCode: 'video_too_large',
        byteLength: (61.2 * 1024 * 1024).round(),
        settings: const ReelSettingsModel(propertyMaxSizeMb: 50),
        scope: 'property',
      );
      expect(e413.messageAr, allOf(contains('61.2 MB'), contains('50 MB')));

      final e429 = ReelSettingsModel.translateWorkerError(
        statusCode: 429,
        errorCode: 'daily_upload_quota_exceeded',
        settings: ReelSettingsModel.defaults,
        scope: 'property',
      );
      expect(e429.messageAr, contains('الحد اليومي'));
    });
  });

  group('G17 — Production & Staging Reels API Environment Isolation', () {
    test('Production flavor resolves strictly to Production Worker and rejects Staging overrides', () {
      expect(
        ReelService.resolveApiBaseUrl(
          flavor: 'production',
          projectId: ReelService.productionProjectId,
        ),
        ReelService.productionApiBaseUrl,
      );

      // Cannot accidentally point Production build to Staging Worker
      expect(
        () => ReelService.resolveApiBaseUrl(
          flavor: 'production',
          projectId: ReelService.productionProjectId,
          overrideUrl: 'https://aqar-reels-staging-api.aysar-aliraqe.workers.dev',
        ),
        throwsStateError,
      );

      // Cannot initialize Production API against Staging Firebase project
      expect(
        () => ReelService.resolveApiBaseUrl(
          flavor: 'production',
          projectId: 'aqar-media-test-20261018',
        ),
        throwsStateError,
      );
    });

    test('bookingsStaging resolves strictly to Staging Worker and rejects Production fallback', () {
      expect(
        stagingReelsApiBaseUrl,
        'https://aqar-reels-staging-api.aysar-aliraqe.workers.dev',
      );
      expect(
        ReelService.resolveApiBaseUrl(
          flavor: 'bookingsStaging',
          projectId: ReelService.stagingProjectId,
          overrideUrl: stagingReelsApiBaseUrl,
        ),
        'https://aqar-reels-staging-api.aysar-aliraqe.workers.dev',
      );

      // Staging cannot direct traffic to Production Worker
      expect(
        () => ReelService.resolveApiBaseUrl(
          flavor: 'bookingsStaging',
          projectId: ReelService.stagingProjectId,
          overrideUrl: ReelService.productionApiBaseUrl,
        ),
        throwsStateError,
      );

      expect(
        () => ReelService.configureStagingEnvironment(
          apiBaseUrl: ReelService.productionApiBaseUrl,
          projectId: ReelService.stagingProjectId,
        ),
        throwsStateError,
      );

      expect(
        () => ReelService.configureStagingEnvironment(
          apiBaseUrl: stagingReelsApiBaseUrl,
          projectId: ReelService.productionProjectId,
        ),
        throwsStateError,
      );
    });

    test('G19 translateWorkerError maps uploads_disabled, account_blocked, and video_too_small', () {
      const settings = ReelSettingsModel(minSizeKb: 50);
      final disabled = ReelSettingsModel.translateWorkerError(
        statusCode: 403,
        errorCode: 'uploads_disabled',
        settings: settings,
      );
      expect(disabled.messageAr, contains('إيقاف رفع الفيديوهات'));

      final blocked = ReelSettingsModel.translateWorkerError(
        statusCode: 403,
        errorCode: 'account_blocked',
        settings: settings,
      );
      expect(blocked.messageAr, contains('حسابك مقيد'));

      final tooSmall = ReelSettingsModel.translateWorkerError(
        statusCode: 400,
        errorCode: 'video_too_small',
        settings: settings,
      );
      expect(tooSmall.messageAr, contains('50 KB'));

      final durationExceeded = ReelSettingsModel.translateWorkerError(
        statusCode: 400,
        errorCode: 'video_duration_exceeded',
        settings: const ReelSettingsModel(maxDurationSeconds: 30),
      );
      expect(durationExceeded.code, 'video_duration_exceeded');
      expect(durationExceeded.messageAr, contains('30 ثانية'));

      final unreadableDuration = ReelSettingsModel.translateWorkerError(
        statusCode: 400,
        errorCode: 'unreadable_video_duration',
        settings: settings,
      );
      expect(unreadableDuration.code, 'unreadable_video_duration');
      expect(unreadableDuration.messageAr, contains('MP4'));

      final badType = ReelSettingsModel.translateWorkerError(
        statusCode: 400,
        errorCode: 'unsupported_video_type',
        settings: settings,
      );
      expect(badType.messageAr, isNot(contains('WEBM')));
      expect(badType.messageAr, contains('Android وiOS'));
    });
  });

  group('G20 — Streamed upload, pending upload confirm, cleanup & owner lookup',
      () {
    tearDown(() {
      ReelService.testHttpSender = null;
      ReelService.testSettingsOverride = null;
      ReelService.testAuthTokenOverride = null;
      ReelService.testApiBaseUrlOverride = null;
    });

    test(
        'uploadVideoFile streams file payload and confirms uploadId after save',
        () async {
      final tempDir = await Directory.systemTemp.createTemp('aqar_g20_test_');
      final videoFile = File('${tempDir.path}${Platform.pathSeparator}tour.mp4');
      final sampleBytes = List<int>.filled(80 * 1024, 0x41);
      await videoFile.writeAsBytes(sampleBytes);

      final calls = <Map<String, dynamic>>[];
      ReelService.testSettingsOverride = ReelSettingsModel.defaults;
      ReelService.testAuthTokenOverride = 'test-firebase-jwt';
      ReelService.testApiBaseUrlOverride =
          'https://aqar-reels-staging-api.aysar-aliraqe.workers.dev';
      ReelService.testHttpSender = (request) async {
        final bodyBytes = await request.finalize().toBytes();
        calls.add({
          'path': request.url.path,
          'query': request.url.queryParameters,
          'contentLength': request.contentLength,
          'bodyBytesLen': bodyBytes.length,
          'bodyText': utf8.decode(bodyBytes, allowMalformed: true),
        });
        if (request.url.path == '/upload') {
          return http.StreamedResponse(
            Stream.value(utf8.encode(jsonEncode({
              'uploadId': 'u_prop1_123',
              'publicUrl':
                  'https://pub-c5af6f3edd504d9397eeb6921056b9f8.r2.dev/properties/prop-1/u1/v.mp4',
            }))),
            201,
          );
        }
        return http.StreamedResponse(
          Stream.value(utf8.encode(jsonEncode({'ok': true, 'confirmed': true}))),
          200,
        );
      };

      try {
        final url = await ReelService.instance.uploadVideoFile(
          file: videoFile,
          scope: 'property',
          propertyId: 'prop-1',
        );
        expect(
          url,
          'https://pub-c5af6f3edd504d9397eeb6921056b9f8.r2.dev/properties/prop-1/u1/v.mp4',
        );
        expect(calls.length, 1);
        expect(calls[0]['path'], '/upload');
        expect(calls[0]['contentLength'], sampleBytes.length);
        expect(calls[0]['bodyBytesLen'], sampleBytes.length);

        await ReelService.instance.confirmUploadForUrl(url);
        expect(calls.length, 2);
        expect(calls[1]['path'], '/confirm-upload');
        expect(jsonDecode(calls[1]['bodyText'] as String),
            {'uploadId': 'u_prop1_123'});

        await ReelService.cleanupTempVideoFile(videoFile);
        expect(await videoFile.exists(), isFalse);
      } finally {
        if (await tempDir.exists()) {
          await tempDir.delete(recursive: true);
        }
      }
    });

    test('UserBlocks.targetOwnerUid resolves UID from cached targets or snapshots', () {
      UserBlocks.instance.rememberTarget(
        'properties/p-owner-1',
        {'ownerId': 'uid-owner-99'},
      );
      expect(
        UserBlocks.instance.targetOwnerUid({'propertyId': 'p-owner-1'}),
        'uid-owner-99',
      );
      expect(
        UserBlocks.instance.targetOwnerUid({
          'officeSnapshot': {'ownerId': 'uid-office-owner'},
        }),
        'uid-office-owner',
      );
    });
  });

  group('G23-A / G23-C / G23-D — Ad Filtering, Duration Validation & Cleanup', () {
    tearDown(() {
      ReelService.testHttpSender = null;
      ReelService.testSettingsOverride = null;
      ReelService.testAuthTokenOverride = null;
      ReelService.testApiBaseUrlOverride = null;
      ReelService.enforceStrictPreUploadCheckInTests = false;
    });

    Uint8List buildSyntheticMp4({
      required int durationSeconds,
      int totalBytes = 60 * 1024,
    }) {
      final out = Uint8List(totalBytes);
      // ftyp box (20 bytes)
      out.setRange(0, 8, [0x00, 0x00, 0x00, 0x14, 0x66, 0x74, 0x79, 0x70]);
      out.setRange(8, 12, 'isom'.codeUnits);
      // moov box (40 bytes) -> mvhd v0 (32 bytes, timescale=1000, duration=durationSeconds*1000)
      out.setRange(20, 28, [0x00, 0x00, 0x00, 0x28, 0x6D, 0x6F, 0x6F, 0x76]);
      out.setRange(28, 36, [0x00, 0x00, 0x00, 0x20, 0x6D, 0x76, 0x68, 0x64]);
      final bd = ByteData.sublistView(out);
      bd.setUint32(48, 1000);
      bd.setUint32(52, durationSeconds * 1000);
      // free box padding
      final freeSize = totalBytes - 60;
      bd.setUint32(60, freeSize);
      out.setRange(64, 68, 'free'.codeUnits);
      return out;
    }

    test('G23-A filterVisibleAds blocks unpublished/blocked advertisers/targets & strips pagination suffixes', () async {
      final candidates = [
        (
          rawData: {'isActive': true, 'type': 'property', 'targetId': 'prop_ok', 'ownerId': 'u_good'},
          ad: ReelModel.fromBanner({'isActive': true, 'type': 'property', 'targetId': 'prop_ok', 'ownerId': 'u_good'}, 'ad_ok'),
        ),
        (
          rawData: {'isActive': true, 'type': 'external', 'targetId': 'https://example.com', 'ownerId': 'u_blocked'},
          ad: ReelModel.fromBanner({'isActive': true, 'type': 'external', 'targetId': 'https://example.com', 'ownerId': 'u_blocked'}, 'ad_blocked_owner'),
        ),
        (
          rawData: {'isActive': false, 'type': 'property', 'targetId': 'prop_ok'},
          ad: ReelModel.fromBanner({'isActive': false, 'type': 'property', 'targetId': 'prop_ok'}, 'ad_inactive'),
        ),
        (
          rawData: {'isActive': true, 'type': 'property', 'targetId': 'prop_draft'},
          ad: ReelModel.fromBanner({'isActive': true, 'type': 'property', 'targetId': 'prop_draft'}, 'ad_unpub_target'),
        ),
        (
          rawData: {'isActive': true, 'type': 'general', 'expiresAt': DateTime.now().subtract(const Duration(hours: 1))},
          ad: ReelModel.fromBanner({'isActive': true, 'type': 'general', 'expiresAt': DateTime.now().subtract(const Duration(hours: 1))}, 'ad_expired'),
        ),
      ];

      final visible = await ReelFeedController.filterVisibleAds(
        candidates,
        hidesRawData: (d) => d['ownerId'] == 'u_blocked',
        isVisible: (ad) async => ad.propertyId != 'prop_draft',
      );
      expect(visible.map((e) => e.id).toList(), ['banner_ad_ok']);
      expect(ReelFeedController.baseSponsoredAdId('banner_ad_ok_12'), 'banner_ad_ok');
    });

    test('G23-C assertValidVideoFile rejects over-duration & corrupted MP4 pre-upload and deleteUnlinkedVideo sends uploadId retryably', () async {
      final tempDir = await Directory.systemTemp.createTemp('aqar_g23_vid_');
      try {
        final okFile = File('${tempDir.path}${Platform.pathSeparator}ok_10s.mp4');
        await okFile.writeAsBytes(buildSyntheticMp4(durationSeconds: 10));
        final dur = await ReelSettingsModel.defaults.assertValidVideoFile(
          file: okFile,
          scope: 'property',
        );
        expect(dur, 10.0);

        final longFile = File('${tempDir.path}${Platform.pathSeparator}long_45s.mp4');
        await longFile.writeAsBytes(buildSyntheticMp4(durationSeconds: 45));
        await expectLater(
          ReelSettingsModel.defaults.assertValidVideoFile(
            file: longFile,
            scope: 'property',
          ),
          throwsA(isA<ReelUploadException>().having((e) => e.code, 'code', 'video_duration_exceeded')),
        );

        final badFile = File('${tempDir.path}${Platform.pathSeparator}fake.mp4');
        await badFile.writeAsBytes(List<int>.filled(60 * 1024, 0x20));
        await expectLater(
          ReelSettingsModel.defaults.assertValidVideoFile(
            file: badFile,
            scope: 'property',
          ),
          throwsA(isA<ReelUploadException>().having((e) => e.code, 'code', 'unsupported_video_type')),
        );

        // Retryable deleteUnlinkedVideo preserves uploadId on 503 then clears on 200
        ReelService.testSettingsOverride = ReelSettingsModel.defaults;
        ReelService.testAuthTokenOverride = 'jwt-token';
        ReelService.testApiBaseUrlOverride = 'https://aqar-reels-staging-api.aysar-aliraqe.workers.dev';
        ReelService.enforceStrictPreUploadCheckInTests = true;
        int unlinkedAttempts = 0;
        String? sentUploadIdOnRetry;
        ReelService.testHttpSender = (request) async {
          final bodyBytes = await request.finalize().toBytes();
          if (request.url.path == '/upload') {
            return http.StreamedResponse(
              Stream.value(utf8.encode(jsonEncode({
                'uploadId': 'u_g23_retry_1',
                'publicUrl': 'https://pub-c5af6f3edd504d9397eeb6921056b9f8.r2.dev/properties/p1/u1/v.mp4',
              }))),
              201,
            );
          }
          final body = utf8.decode(bodyBytes, allowMalformed: true);
          if (request.url.path == '/delete-unlinked-video') {
            unlinkedAttempts++;
            if (unlinkedAttempts == 1) {
              return http.StreamedResponse(Stream.value(utf8.encode('{"error":"busy"}')), 503);
            }
            sentUploadIdOnRetry = jsonDecode(body)['uploadId'] as String?;
            return http.StreamedResponse(
              Stream.value(utf8.encode('{"ok":true,"deletedObjects":1,"quotaRefunded":true}')),
              200,
            );
          }
          return http.StreamedResponse(
            Stream.value(utf8.encode('{"ok":true,"scanned":2,"deleted":1,"retained":1,"activeSkipped":0,"errors":0}')),
            200,
          );
        };

        final url = await ReelService.instance.uploadVideoFile(
          file: okFile,
          scope: 'property',
          propertyId: 'p1',
        );
        await expectLater(
          ReelService.instance.deleteUnlinkedVideo(url, propertyId: 'p1'),
          throwsStateError,
        );
        await ReelService.instance.deleteUnlinkedVideo(url, propertyId: 'p1');
        expect(sentUploadIdOnRetry, 'u_g23_retry_1');

        final cleanupStats = await ReelService.instance.cleanupOrphanedVideos();
        expect(cleanupStats['scanned'], 2);
        expect(cleanupStats['deleted'], 1);
      } finally {
        if (await tempDir.exists()) {
          await tempDir.delete(recursive: true);
        }
      }
    });
  });
}
