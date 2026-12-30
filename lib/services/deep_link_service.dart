import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/notification_navigation_service.dart';
import '../representatives/services/referral_context_service.dart';
import '../representatives/widgets/referral_status_overlay.dart';

enum DeepLinkType {
  property,
  office,
  booking,
  venue,
  referral,
  residentialProject,
}

class DeepLinkTarget {
  const DeepLinkTarget({
    required this.type,
    required this.id,
  });

  final DeepLinkType type;
  final String id;

  Map<String, dynamic> toNotificationPayload() {
    switch (type) {
      case DeepLinkType.property:
        return {'type': 'property', 'propertyId': id};
      case DeepLinkType.office:
        return {'type': 'office', 'officeId': id};
      case DeepLinkType.booking:
        return {'type': 'booking', 'bookingId': id};
      case DeepLinkType.venue:
        return {'type': 'booking_venue', 'venueId': id};
      case DeepLinkType.referral:
        return {'type': 'referral', 'referralCode': id};
      case DeepLinkType.residentialProject:
        return {'type': 'rp_project', 'projectId': id};
    }
  }
}

/// خدمة معالجة Deep Links وApp Links وUniversal Links
///
/// الروابط المدعومة:
/// - https://aqarat-alanbar.web.app/ref/?code=<CODE> (الموقع الرسمي الجديد)
/// - https://aqarat-alanbar.web.app/property/?id=<docId>
/// - https://aqarat-alanbar.web.app/office/?id=<docId>
/// - https://aqarat-alanbar.web.app/project/?id=<docId>
/// - https://aqarat-alanbar.web.app/booking/?id=<docId>
/// - https://aqarat-alanbar.web.app/booking/venue/?id=<docId>
/// - https://aysar93.github.io/aqar-anbar/ref/?code=<CODE> (توافق خلفي)
/// - https://aysar93.github.io/aqar-pages/... (توافق خلفي)
/// - aqar://ref/<CODE> أو aqar://property/<docId> أو aqar://office/<docId> أو aqar://project/<docId> أو aqar://booking/<docId> أو aqar://venue/<docId>
class DeepLinkService {
  DeepLinkService._();

  static const _channel = MethodChannel('app/deeplink');
  static final _validDocId = RegExp(r'^[A-Za-z0-9_-]{1,128}$');
  static DeepLinkTarget? _pendingTarget;
  static bool _initialized = false;
  static String? _lastProcessedLink;
  static DateTime? _lastProcessedAt;
  static const Duration _linkDedupeWindow = Duration(seconds: 3);
  static int _activeReferralOpId = 0;

  /// Optional callback for tests or custom feedback observers.
  @visibleForTesting
  static void Function(String message, {bool isError})? feedbackObserver;

  /// تُستدعى مرة واحدة عند بدء التطبيق (آمنة للاستدعاء المتكرر)
  static void initialize() {
    if (_initialized) return;
    _initialized = true;
    _channel.setMethodCallHandler(_handleMethod);
    // محاولة قراءة أي رابط كان منتظراً عند الإطلاق (Cold Start)
    _channel.invokeMethod<String?>('getInitialLink').then((link) {
      if (link != null && link.trim().isNotEmpty) {
        _processLink(link);
      }
    }).catchError((_) {
      // المنصة لا تدعم القناة — لا يؤثر على بقية التطبيق
    });
  }

  /// يُستدعى عند وصول رابط والتطبيق نشط (Warm Start)
  static Future<dynamic> _handleMethod(MethodCall call) async {
    if (call.method == 'onLink') {
      final link = call.arguments as String?;
      if (link != null && link.trim().isNotEmpty) {
        _processLink(link);
      }
    }
  }

  /// Returns true if the URL targets a referral endpoint (even if code is missing/invalid)
  /// so we can display a clear Arabic error instead of silently ignoring a malformed invite.
  static bool isReferralEndpoint(String rawLink) {
    final uri = Uri.tryParse(rawLink.trim());
    if (uri == null) return false;
    final scheme = uri.scheme.toLowerCase();
    final host = uri.host.toLowerCase();
    final segments =
        uri.pathSegments.where((s) => s.trim().isNotEmpty).toList();
    if (scheme == 'aqar' && (host == 'ref' || host == 'referral')) {
      return true;
    }
    if (scheme == 'https' && host == 'aqarat-alanbar.web.app') {
      if (segments.isNotEmpty &&
          (segments[0] == 'ref' || segments[0] == 'referral')) {
        return true;
      }
    }
    if (scheme == 'https' && host == 'aysar93.github.io') {
      if (segments.length >= 2 &&
          segments[0] == 'aqar-anbar' &&
          segments[1] == 'ref') {
        return true;
      }
      if (segments.length >= 2 &&
          segments[0] == 'aqar-pages' &&
          (segments[1] == 'ref' || segments[1] == 'referral')) {
        return true;
      }
    }
    return false;
  }

  /// تحليل الرابط إلى هدف صالح، مع تجاهل الروابط العادية أو غير المدعومة بأمان
  static DeepLinkTarget? parseLink(String rawLink) {
    final uri = Uri.tryParse(rawLink.trim());
    if (uri == null) return null;

    String? cleanId(String? candidate) {
      if (candidate == null) return null;
      final trimmed = candidate.trim();
      return _validDocId.hasMatch(trimmed) ? trimmed : null;
    }

    String? cleanReferralCode(String? candidate) {
      if (candidate == null) return null;
      final normalized = ReferralContextService.normalizeCode(candidate);
      return ReferralContextService.isValidReferralCodeFormat(normalized)
          ? normalized
          : null;
    }

    final scheme = uri.scheme.toLowerCase();
    final host = uri.host.toLowerCase();
    final segments =
        uri.pathSegments.where((s) => s.trim().isNotEmpty).toList();
    final queryId = cleanId(uri.queryParameters['id']);

    // Custom scheme: aqar://property/<id>, aqar://office?id=<id>, aqar://booking/<id>, aqar://venue/<id>, aqar://ref/<code|?code=>
    if (scheme == 'aqar') {
      if (host == 'ref' || host == 'referral') {
        final code = cleanReferralCode(uri.queryParameters['code']) ??
            cleanReferralCode(uri.queryParameters['id']) ??
            (segments.isNotEmpty ? cleanReferralCode(segments.first) : null);
        return code == null
            ? null
            : DeepLinkTarget(type: DeepLinkType.referral, id: code);
      }

      final segmentId = segments.isNotEmpty ? cleanId(segments.first) : null;
      final id = queryId ?? segmentId;
      if (id == null) return null;
      switch (host) {
        case 'property':
          return DeepLinkTarget(type: DeepLinkType.property, id: id);
        case 'office':
          return DeepLinkTarget(type: DeepLinkType.office, id: id);
        case 'booking':
          if (segments.length >= 2 && segments[0] == 'venue') {
            final venueId = cleanId(segments[1]) ?? queryId;
            if (venueId != null) {
              return DeepLinkTarget(type: DeepLinkType.venue, id: venueId);
            }
          }
          return DeepLinkTarget(type: DeepLinkType.booking, id: id);
        case 'venue':
          return DeepLinkTarget(type: DeepLinkType.venue, id: id);
        case 'project':
          return DeepLinkTarget(type: DeepLinkType.residentialProject, id: id);
        default:
          return null;
      }
    }

    // HTTPS Universal / App Links on the official host https://aqarat-alanbar.web.app
    // and legacy host https://aysar93.github.io (backward compatibility)
    if (scheme == 'https' &&
        (host == 'aqarat-alanbar.web.app' || host == 'aysar93.github.io')) {
      if (segments.isEmpty) return null;

      List<String> rest;
      if (host == 'aqarat-alanbar.web.app') {
        rest = segments;
      } else if (segments.first == 'aqar-anbar') {
        // Legacy Smart Link path: https://aysar93.github.io/aqar-anbar/ref/?code=R-7K9P2
        if (segments.length < 2 || segments[1] != 'ref') return null;
        final code = cleanReferralCode(uri.queryParameters['code']) ??
            cleanReferralCode(uri.queryParameters['id']) ??
            (segments.length >= 3 ? cleanReferralCode(segments[2]) : null);
        return code == null
            ? null
            : DeepLinkTarget(type: DeepLinkType.referral, id: code);
      } else {
        // Legacy GitHub Pages paths: https://aysar93.github.io/aqar-pages/...
        if (segments.first != 'aqar-pages') return null;
        rest = segments.sublist(1);
      }
      if (rest.isEmpty) return null;

      if (rest[0] == 'property') {
        final id = queryId ?? (rest.length >= 2 ? cleanId(rest[1]) : null);
        return id == null
            ? null
            : DeepLinkTarget(type: DeepLinkType.property, id: id);
      }
      if (rest[0] == 'office') {
        final id = queryId ?? (rest.length >= 2 ? cleanId(rest[1]) : null);
        return id == null
            ? null
            : DeepLinkTarget(type: DeepLinkType.office, id: id);
      }
      if (rest[0] == 'project') {
        final id = queryId ?? (rest.length >= 2 ? cleanId(rest[1]) : null);
        return id == null
            ? null
            : DeepLinkTarget(type: DeepLinkType.residentialProject, id: id);
      }
      if (rest[0] == 'ref' || rest[0] == 'referral') {
        final code = cleanReferralCode(uri.queryParameters['code']) ??
            cleanReferralCode(uri.queryParameters['id']) ??
            (rest.length >= 2 ? cleanReferralCode(rest[1]) : null);
        return code == null
            ? null
            : DeepLinkTarget(type: DeepLinkType.referral, id: code);
      }
      if (rest[0] == 'booking') {
        if (rest.length >= 2 && rest[1] == 'venue') {
          final id = queryId ?? (rest.length >= 3 ? cleanId(rest[2]) : null);
          return id == null
              ? null
              : DeepLinkTarget(type: DeepLinkType.venue, id: id);
        }
        final id = queryId ?? (rest.length >= 2 ? cleanId(rest[1]) : null);
        return id == null
            ? null
            : DeepLinkTarget(type: DeepLinkType.booking, id: id);
      }
    }

    return null;
  }

  /// نقطة دخول عامة لمعالجة الرابط (تدعم الاختبارات وCold/Warm Start)
  @visibleForTesting
  static Future<bool> handleIncomingLink(String link) async {
    final trimmed = link.trim();
    if (trimmed.isEmpty) return false;
    final now = DateTime.now();
    if (_lastProcessedLink == trimmed &&
        _lastProcessedAt != null &&
        now.difference(_lastProcessedAt!) < _linkDedupeWindow) {
      return false;
    }
    _lastProcessedLink = trimmed;
    _lastProcessedAt = now;

    final target = parseLink(trimmed);
    if (target == null) {
      if (isReferralEndpoint(trimmed)) {
        _emitReferralFeedback(
          payload: ReferralStatusPayload.info(),
          legacyMessage:
              'رابط الإحالة غير صالح أو لا يحتوي على كود مندوب صحيح.',
          isError: true,
        );
      }
      return false;
    }

    if (target.type == DeepLinkType.referral) {
      final opId = ++_activeReferralOpId;
      final normalizedTarget = ReferralContextService.normalizeCode(target.id);

      // If this exact referral code is already verified and bound for the current
      // session, do NOT restart a loading spinner or repeat server verification.
      final existing = await ReferralContextService.getPendingReferral();
      if (opId != _activeReferralOpId) {
        return false;
      }
      if (existing != null && existing['verified'] == true) {
        final existingCode = ReferralContextService.normalizeCode(
          (existing['referralCode'] ?? '').toString(),
        );
        final existingInput = ReferralContextService.normalizeCode(
          (existing['inputCode'] ?? '').toString(),
        );
        if (existingCode == normalizedTarget ||
            existingInput == normalizedTarget) {
          ReferralStatusOverlay.dismissIfLoading();
          final repName =
              (existing['representativeName'] ?? 'مندوب عقارات الانبار')
                  .toString();
          _emitReferralFeedback(
            payload: ReferralStatusPayload.alreadyLinked(
              referralCode: (existing['referralCode'] ?? target.id).toString(),
              representativeName: repName,
            ),
            legacyMessage:
                'كود الإحالة ${existing['referralCode']} ($repName) مسجّل مسبقاً على حسابك.',
            isError: false,
          );
          return true;
        }
      }

      final navOverlay =
          NotificationNavigationService.navigatorKey.currentState?.overlay;
      if (navOverlay != null && navOverlay.mounted) {
        ReferralStatusOverlay.show(
          payload: ReferralStatusPayload.loading(referralCode: target.id),
          overlayState: navOverlay,
        );
      }

      var resolvedUi = false;
      try {
        final captured = await ReferralContextService.captureReferralCode(
          target.id,
          source: 'deep_link',
          trackClick: true,
        );
        // Ignore stale callback if a newer referral operation started in the meantime.
        if (opId != _activeReferralOpId) {
          return false;
        }
        if (captured != null) {
          if (captured['verified'] == true) {
            final repName =
                (captured['representativeName'] ?? 'مندوب عقارات الانبار')
                    .toString();
            _emitReferralFeedback(
              payload: ReferralStatusPayload.success(
                referralCode:
                    (captured['referralCode'] ?? target.id).toString(),
                representativeName: repName,
              ),
              legacyMessage:
                  'تم حفظ كود الإحالة ${captured['referralCode']} ($repName) بنجاح.',
              isError: false,
            );
          } else {
            _emitReferralFeedback(
              payload: ReferralStatusPayload.pending(
                referralCode:
                    (captured['referralCode'] ?? target.id).toString(),
              ),
              legacyMessage:
                  'بانتظار التحقق من كود الإحالة ${captured['referralCode']} عند توفر الاتصال.',
              isError: false,
            );
          }
          resolvedUi = true;
          return true;
        } else {
          _emitReferralFeedback(
            payload: ReferralStatusPayload.error(referralCode: target.id),
            legacyMessage: 'كود الإحالة غير صحيح أو غير مفعّل حالياً.',
            isError: true,
          );
          resolvedUi = true;
          return false;
        }
      } catch (_) {
        if (opId == _activeReferralOpId) {
          _emitReferralFeedback(
            payload: ReferralStatusPayload.error(referralCode: target.id),
            legacyMessage: 'تعذّر التحقق من كود الإحالة حالياً.',
            isError: true,
          );
          resolvedUi = true;
        }
        return false;
      } finally {
        if (opId == _activeReferralOpId && !resolvedUi) {
          ReferralStatusOverlay.dismissIfLoading();
        }
      }
    }

    _pendingTarget = target;
    _dispatchTarget();
    return true;
  }

  /// تحليل الرابط وتوجيهه عبر منسّق المسارات لضمان عمل الإطلاق البارد والنشط
  static void _processLink(String link) {
    unawaited(
      handleIncomingLink(link).catchError((Object e) {
        debugPrint('DeepLinkService._processLink error: $e');
        return false;
      }),
    );
  }

  static void _emitReferralFeedback({
    required ReferralStatusPayload payload,
    required String legacyMessage,
    required bool isError,
  }) {
    feedbackObserver?.call(legacyMessage, isError: isError);
    final navOverlay =
        NotificationNavigationService.navigatorKey.currentState?.overlay;
    if (navOverlay == null || !navOverlay.mounted) return;
    ReferralStatusOverlay.show(
      payload: payload,
      overlayState: navOverlay,
    );
  }

  /// يُستدعى من SplashScreen أو الشاشة الرئيسية لتنفيذ الانتقال المعلّق
  static void tryHandlePendingLink() {
    if (_pendingTarget != null) {
      _dispatchTarget();
    }
  }

  static void _dispatchTarget() {
    final target = _pendingTarget;
    if (target == null) return;
    _pendingTarget = null;
    unawaited(
      NotificationNavigationService.routes.open((context) async {
        if (!context.mounted) return;
        await NotificationNavigationService.handleNotification(
          context,
          target.toNotificationPayload(),
        );
      }),
    );
  }

  @visibleForTesting
  static void resetForTesting() {
    _pendingTarget = null;
    _initialized = false;
    _lastProcessedLink = null;
    _lastProcessedAt = null;
    _activeReferralOpId = 0;
    feedbackObserver = null;
    ReferralStatusOverlay.resetState();
  }
}
