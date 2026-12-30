import 'package:flutter_test/flutter_test.dart';
import 'package:aqar/bookings/booking_receipt_service.dart';
import 'package:aqar/services/deep_link_service.dart';
import 'package:aqar/services/iraqi_phone_service.dart';
import 'package:aqar/services/notification_navigation_service.dart';
import 'package:aqar/services/password_auth_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('DeepLinkService.parseLink', () {
    test('parses HTTPS and custom scheme links for property, office, booking, and venue', () {
      final p1 = DeepLinkService.parseLink(
          'https://aqarat-alanbar.web.app/property/?id=prop_Abc123');
      expect(p1?.type, DeepLinkType.property);
      expect(p1?.id, 'prop_Abc123');

      final pLegacy = DeepLinkService.parseLink(
          'https://aysar93.github.io/aqar-pages/property/?id=prop_Abc123');
      expect(pLegacy?.type, DeepLinkType.property);
      expect(pLegacy?.id, 'prop_Abc123');

      final pr1 = DeepLinkService.parseLink(
          'https://aqarat-alanbar.web.app/project/?id=proj_101');
      expect(pr1?.type, DeepLinkType.residentialProject);
      expect(pr1?.id, 'proj_101');

      final oNew = DeepLinkService.parseLink(
          'https://aqarat-alanbar.web.app/office/?id=off_45');
      expect(oNew?.type, DeepLinkType.office);
      expect(oNew?.id, 'off_45');

      final bNew = DeepLinkService.parseLink(
          'https://aqarat-alanbar.web.app/booking/?id=bk_2026');
      expect(bNew?.type, DeepLinkType.booking);
      expect(bNew?.id, 'bk_2026');

      final vNew = DeepLinkService.parseLink(
          'https://aqarat-alanbar.web.app/booking/venue/?id=vn_88');
      expect(vNew?.type, DeepLinkType.venue);
      expect(vNew?.id, 'vn_88');

      final rNew = DeepLinkService.parseLink(
          'https://aqarat-alanbar.web.app/ref/?code=R-7K9P2');
      expect(rNew?.type, DeepLinkType.referral);
      expect(rNew?.id, 'R-7K9P2');

      final p2 = DeepLinkService.parseLink('aqar://property/prop_99');
      expect(p2?.type, DeepLinkType.property);
      expect(p2?.id, 'prop_99');

      final o1 = DeepLinkService.parseLink(
          'https://aysar93.github.io/aqar-pages/office/?id=off_45');
      expect(o1?.type, DeepLinkType.office);
      expect(o1?.id, 'off_45');

      final o2 = DeepLinkService.parseLink('aqar://office?id=off_77');
      expect(o2?.type, DeepLinkType.office);
      expect(o2?.id, 'off_77');

      final b1 = DeepLinkService.parseLink(
          'https://aysar93.github.io/aqar-pages/booking/?id=bk_2026');
      expect(b1?.type, DeepLinkType.booking);
      expect(b1?.id, 'bk_2026');

      final v1 = DeepLinkService.parseLink(
          'https://aysar93.github.io/aqar-pages/booking/venue/?id=vn_88');
      expect(v1?.type, DeepLinkType.venue);
      expect(v1?.id, 'vn_88');

      final v2 = DeepLinkService.parseLink('aqar://venue/vn_99');
      expect(v2?.type, DeepLinkType.venue);
      expect(v2?.id, 'vn_99');
    });

    test('ignores normal web links, OAuth redirects, and invalid IDs', () {
      expect(DeepLinkService.parseLink('https://google.com/search?q=aqar'), isNull);
      expect(DeepLinkService.parseLink('fb1745018726927685://authorize'), isNull);
      expect(
        DeepLinkService.parseLink(
            'https://aysar93.github.io/aqar-pages/property/?id=../etc/passwd'),
        isNull,
      );
      expect(
        DeepLinkService.parseLink(
            'https://aysar93.github.io/aqar-pages/property/'),
        isNull,
      );
    });
  });

  group('NotificationNavigationService.resolveDestination', () {
    test('routes every role notification to its exact screen instead of home', () {
      expect(
        NotificationNavigationService.resolveDestination({
          'type': 'booking',
          'bookingId': 'bk_100',
        }).kind,
        NotificationDestinationKind.booking,
      );
      expect(
        NotificationNavigationService.resolveDestination({
          'type': 'booking_venue',
          'venueId': 'vn_55',
        }).kind,
        NotificationDestinationKind.bookingVenue,
      );
      for (final t in ['property', 'property_approved', 'property_rejected', 'comment', 'reply']) {
        final d = NotificationNavigationService.resolveDestination({
          'type': t,
          'propertyId': 'prop_1',
        });
        expect(d.kind, NotificationDestinationKind.property);
        expect(d.targetId, 'prop_1');
      }
      for (final t in ['office', 'office_notification', 'office_approved', 'office_rejected', 'office_subscription']) {
        final d = NotificationNavigationService.resolveDestination({
          'type': t,
          'officeId': 'off_1',
        });
        expect(d.kind, NotificationDestinationKind.office);
        expect(d.targetId, 'off_1');
      }
      for (final t in ['chat', 'chat_message']) {
        final d = NotificationNavigationService.resolveDestination({
          'type': t,
          'chatId': 'u_chat_1',
        });
        expect(d.kind, NotificationDestinationKind.chat);
        expect(d.targetId, 'u_chat_1');
      }
      expect(
        NotificationNavigationService.resolveDestination({'type': 'general'}).kind,
        NotificationDestinationKind.notificationsInbox,
      );
      // Supports nested data payloads from FCM/push envelopes
      final nested = NotificationNavigationService.resolveDestination({
        'data': {'type': 'property_approved', 'propertyId': 'prop_nested'},
      });
      expect(nested.kind, NotificationDestinationKind.property);
      expect(nested.targetId, 'prop_nested');
    });
  });

  group('BookingReceiptService QR Check-In Compatibility', () {
    final validHex64 = List.filled(64, 'a').join();

    test('embeds server-issued single-use check-in code when bound to same booking', () async {
      final code = 'aqar-booking:bk_77:$validHex64';
      final info = BookingReceiptService.resolveQrInfo(
        bookingId: 'bk_77',
        secureCheckInCode: code,
        checkInExpiresAt: 1794670000000,
      );
      expect(info.isSecureCheckIn, isTrue);
      expect(info.payload, code);

      final pdf = await BookingReceiptService.generateReceiptPdf(
        booking: {
          'total': 100000,
          'deposit': 50000,
          'status': 'confirmed',
          'start': 1794669200000,
          'end': 1794699200000,
        },
        bookingId: 'bk_77',
        secureCheckInCode: code,
        checkInExpiresAt: 1794670000000,
      );
      expect(pdf.length, greaterThan(1000));
    });

    test('rejects mismatched booking check-in code and falls back to real booking deep link', () {
      final wrongBooking = BookingReceiptService.resolveQrInfo(
        bookingId: 'bk_77',
        secureCheckInCode: 'aqar-booking:bk_OTHER:$validHex64',
      );
      expect(wrongBooking.isSecureCheckIn, isFalse);
      expect(
        wrongBooking.payload,
        'https://aqarat-alanbar.web.app/booking/?id=bk_77',
      );
      expect(wrongBooking.payload.contains('aqar-anbar.iq'), isFalse);

      final archival = BookingReceiptService.resolveQrInfo(bookingId: 'bk_88');
      expect(archival.isSecureCheckIn, isFalse);
      expect(
        archival.payload,
        'https://aqarat-alanbar.web.app/booking/?id=bk_88',
      );
    });
  });

  group('PasswordAuthService & IraqiPhoneService Backward Compatibility', () {
    test('preserves base64Url login index format and Iraqi phone normalization', () {
      expect(IraqiPhoneService.normalize('07801234567'), '+9647801234567');
      expect(IraqiPhoneService.normalize('٠٧٧١٢٣٤٥٦٧٨'), '+9647712345678');
      expect(IraqiPhoneService.normalize('009647901234567'), '+9647901234567');
      expect(IraqiPhoneService.normalize('12345'), isNull);

      expect(
        PasswordAuthService.internalEmailForPhone('07801234567'),
        'phone-9647801234567@login.aqar.invalid',
      );
      // Must remain base64Url without '=' padding to match live Firestore login indexes
      final idx = PasswordAuthService.indexId('+9647801234567');
      expect(idx.contains('='), isFalse);
      expect(idx, 'Kzk2NDc4MDEyMzQ1Njc');
    });
  });
}

