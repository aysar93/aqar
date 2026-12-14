import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/notification_navigation_service.dart';
import '../representatives/services/referral_context_service.dart';

enum DeepLinkType {
  property,
  office,
  booking,
  venue,
  referral,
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
    }
  }
}

/// خدمة معالجة Deep Links وApp Links وUniversal Links
///
/// الروابط المدعومة:
/// - https://aysar93.github.io/aqar-anbar/ref/?code=<CODE> (الرابط الرسمي الجديد للمندوبين)
/// - https://aysar93.github.io/aqar-pages/ref/?code=<CODE> (توافق خلفي)
/// - aqar://ref/<CODE> أو aqar://ref?code=<CODE>
/// - https://aysar93.github.io/aqar-pages/property/?id=<docId>  أو aqar://property/<docId>
/// - https://aysar93.github.io/aqar-pages/office/?id=<docId>    أو aqar://office/<docId>
/// - https://aysar93.github.io/aqar-pages/booking/?id=<docId>   أو aqar://booking/<docId>
/// - https://aysar93.github.io/aqar-pages/booking/venue/?id=<docId> أو aqar://venue/<docId>
class DeepLinkService {
  DeepLinkService._();

  static const _channel = MethodChannel('app/deeplink');
  static final _validDocId = RegExp(r'^[A-Za-z0-9_-]{1,128}$');
  static DeepLinkTarget? _pendingTarget;
  static bool _initialized = false;
  static String? _lastProcessedLink;
  static DateTime? _lastProcessedAt;
  static const Duration _linkDedupeWindow = Duration(seconds: 3);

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
        default:
          return null;
      }
    }

    // HTTPS Universal / App Links strictly on https://aysar93.github.io
    if (scheme == 'https' && host == 'aysar93.github.io') {
      if (segments.isEmpty) return null;

      // Official Smart Link path: https://aysar93.github.io/aqar-anbar/ref/?code=R-7K9P2
      if (segments.first == 'aqar-anbar') {
        if (segments.length < 2 || segments[1] != 'ref') return null;
        final code = cleanReferralCode(uri.queryParameters['code']) ??
            cleanReferralCode(uri.queryParameters['id']) ??
            (segments.length >= 3 ? cleanReferralCode(segments[2]) : null);
        return code == null
            ? null
            : DeepLinkTarget(type: DeepLinkType.referral, id: code);
      }

      // Legacy GitHub Pages paths: https://aysar93.github.io/aqar-pages/...
      if (segments.first != 'aqar-pages') return null;
      final rest = segments.sublist(1);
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
        _emitFeedback(
          'رابط الإحالة غير صالح أو لا يحتوي على كود مندوب صحيح.',
          isError: true,
        );
      }
      return false;
    }

    if (target.type == DeepLinkType.referral) {
      final captured = await ReferralContextService.captureReferralCode(
        target.id,
        source: 'deep_link',
        trackClick: true,
      );
      if (captured != null) {
        if (captured['verified'] == true) {
          final repName =
              (captured['representativeName'] ?? 'مندوب عقارات الانبار')
                  .toString();
          _emitFeedback(
            'تم حفظ كود الإحالة ${captured['referralCode']} ($repName) بنجاح.',
            isError: false,
          );
        } else {
          _emitFeedback(
            'بانتظار التحقق من كود الإحالة ${captured['referralCode']} عند توفر الاتصال.',
            isError: false,
          );
        }
        return true;
      } else {
        _emitFeedback(
          'كود الإحالة غير صحيح أو غير مفعّل حالياً.',
          isError: true,
        );
        return false;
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

  static void _emitFeedback(String message, {required bool isError}) {
    feedbackObserver?.call(message, isError: isError);
    final ctx = NotificationNavigationService.navigatorKey.currentContext;
    if (ctx == null || !ctx.mounted) return;
    ScaffoldMessenger.maybeOf(ctx)?.showSnackBar(
      SnackBar(
        content: Text(
          message,
          style: const TextStyle(fontFamily: 'Cairo'),
        ),
        backgroundColor:
            isError ? const Color(0xFFDC2626) : const Color(0xFF0F172A),
        behavior: SnackBarBehavior.floating,
      ),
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
    feedbackObserver = null;
  }
}
