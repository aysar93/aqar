import 'dart:async';

import 'package:flutter/foundation.dart';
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

/// خدمة معالجة Deep Links القادمة من مسح QR أو فتح روابط العقارات والمكاتب والحجوزات
///
/// الروابط المدعومة:
/// - https://aysar93.github.io/aqar-pages/property/?id=<docId>  أو aqar://property/<docId>
/// - https://aysar93.github.io/aqar-pages/office/?id=<docId>    أو aqar://office/<docId>
/// - https://aysar93.github.io/aqar-pages/booking/?id=<docId>   أو aqar://booking/<docId>
/// - https://aysar93.github.io/aqar-pages/booking/venue/?id=<docId> أو aqar://venue/<docId>
class DeepLinkService {
  DeepLinkService._();

  static const _channel = MethodChannel('app/deeplink');
  static final _validDocId = RegExp(r'^[A-Za-z0-9_-]{1,128}$');
  static DeepLinkTarget? _pendingTarget;

  /// تُستدعى مرة واحدة عند بدء التطبيق
  static void initialize() {
    _channel.setMethodCallHandler(_handleMethod);
    // محاولة قراءة أي رابط كان منتظراً عند الإطلاق
    _channel.invokeMethod<String?>('getInitialLink').then((link) {
      if (link != null && link.trim().isNotEmpty) {
        _processLink(link);
      }
    }).catchError((_) {
      // المنصة لا تدعم القناة — لا يؤثر على بقية التطبيق
    });
  }

  /// يُستدعى عند وصول رابط والتطبيق نشط
  static Future<dynamic> _handleMethod(MethodCall call) async {
    if (call.method == 'onLink') {
      final link = call.arguments as String?;
      if (link != null && link.trim().isNotEmpty) {
        _processLink(link);
      }
    }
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

    final scheme = uri.scheme.toLowerCase();
    final host = uri.host.toLowerCase();
    final segments =
        uri.pathSegments.where((s) => s.trim().isNotEmpty).toList();
    final queryId = cleanId(uri.queryParameters['id']);

    // Custom scheme: aqar://property/<id>, aqar://office?id=<id>, aqar://booking/<id>, aqar://venue/<id>
    if (scheme == 'aqar') {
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
        case 'ref':
        case 'referral':
          final code = cleanId(uri.queryParameters['code']) ?? id;
          return DeepLinkTarget(type: DeepLinkType.referral, id: code.toUpperCase());
        default:
          return null;
      }
    }

    // HTTPS Universal / App Links on https://aysar93.github.io/aqar-pages/...
    if (scheme == 'https' && host == 'aysar93.github.io') {
      if (segments.isEmpty || segments.first != 'aqar-pages') return null;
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
        final code = cleanId(uri.queryParameters['code']) ??
            queryId ??
            (rest.length >= 2 ? cleanId(rest[1]) : null);
        return code == null
            ? null
            : DeepLinkTarget(type: DeepLinkType.referral, id: code.toUpperCase());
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

  /// تحليل الرابط وتوجيهه عبر منسّق المسارات لضمان عمل الإطلاق البارد والنشط
  static void _processLink(String link) {
    try {
      final target = parseLink(link);
      if (target == null) return;
      _pendingTarget = target;
      _dispatchTarget();
    } catch (e) {
      debugPrint('DeepLinkService._processLink error: $e');
    }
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
    if (target.type == DeepLinkType.referral) {
      unawaited(
        ReferralContextService.captureReferralCode(
          target.id,
          source: 'deep_link',
          trackClick: true,
        ),
      );
      return;
    }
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
}
