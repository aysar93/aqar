import 'package:aqar/bookings/admin/tabs/booking_admin_media_reviews_tab.dart';
import 'package:aqar/bookings/booking_reels_screen.dart';
import 'package:aqar/moderation/content_policy.dart';
import 'package:aqar/providers/user_provider.dart';
import 'package:aqar/widgets/home/property_requests/property_requests_section.dart';
import 'package:aqar/widgets/media_image.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Phase 1 — ContentPolicy cached RegExp', () {
    test('normalizes Arabic diacritics/alef and rejects blocked words', () {
      expect(ContentPolicy.normalize('أحمد إسلام آمن'), 'احمد اسلام امن');
      expect(ContentPolicy.rejects('شقة جميلة للإيجار في الرمادي'), isFalse);
      expect(ContentPolicy.rejects('محتوى اباحي مرفوض'), isTrue);
    });
  });

  group('Phase 2 — Admin Media Approval error formatting & filtering', () {
    test('formats FirebaseFunctionsException without raw SDK prefix', () {
      final ex = FirebaseFunctionsException(
        code: 'failed-precondition',
        message:
            'مراجعة إدارية مستقلة مطلوبة: لا يمكن للمسؤول اعتماد وسائط مكان يملكه بنفسه',
      );
      final formatted = formatBookingMediaReviewError(ex);
      expect(formatted, contains('مراجعة إدارية مستقلة مطلوبة'));
      expect(formatted, isNot(contains('firebase_functions')));
      expect(formatted, isNot(contains('failed-precondition')));
    });

    test('maps network/auth codes to clean Arabic fallback', () {
      final netEx = FirebaseFunctionsException(code: 'unavailable', message: '');
      expect(formatBookingMediaReviewError(netEx), contains('تعذر الاتصال'));

      final authEx =
          FirebaseFunctionsException(code: 'permission-denied', message: '');
      expect(formatBookingMediaReviewError(authEx), contains('صلاحية الإدارة'));
    });

    test('filters out banner items from venue media reviews', () {
      expect(isVenueMediaReviewItem({'kind': 'venue'}), isTrue);
      expect(isVenueMediaReviewItem({'kind': 'banner'}), isFalse);
      expect(isVenueMediaReviewItem({'kind': 'BANNER'}), isFalse);
      expect(isVenueMediaReviewItem({}), isTrue);
    });

    testWidgets(
        'BookingAdminMediaReviewsTab hides banner items and shows clean Arabic SnackBar on SoD rejection',
        (tester) async {
      final reviews = <Map<String, dynamic>>[
        {
          '_id': 'banner_1',
          'kind': 'banner',
          'venueId': 'v1',
          'ownerUid': 'admin_1',
          'status': 'pending',
          'schemaVersion': 3,
          'path': '',
        },
        {
          '_id': 'media_1',
          'kind': 'venue',
          'venueId': 'v1',
          'ownerUid': 'owner_1',
          'status': 'pending',
          'schemaVersion': 3,
          'path': '',
        },
      ];
      final venues = <String, Map<String, dynamic>>{
        'v1': {'name': 'مزرعة الفرات', 'ownerName': 'أحمد'},
      };

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: BookingAdminMediaReviewsTab(
              testReviews: reviews,
              testVenuesById: venues,
              callHook: (name, data) async {
                expect(name, 'reviewBookingExternalMedia');
                expect(data['mediaId'], 'media_1');
                throw FirebaseFunctionsException(
                  code: 'failed-precondition',
                  message:
                      'مراجعة إدارية مستقلة مطلوبة: لا يمكن للمسؤول اعتماد وسائط مكان يملكه بنفسه',
                );
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Only 1 venue item should be counted (banner_1 excluded).
      expect(find.text('مزرعة الفرات'), findsOneWidget);
      expect(find.text('موافقة على التعديلات'), findsOneWidget);

      await tester.tap(find.text('موافقة على التعديلات'));
      await tester.pumpAndSettle();

      expect(
        find.textContaining('مراجعة إدارية مستقلة مطلوبة'),
        findsOneWidget,
      );
      expect(
        find.textContaining('firebase_functions'),
        findsNothing,
      );
    });
  });

  group('Phase 3 — Booking Reels comments author identity & privacy', () {
    test('1) user with name and photo in Firestore (Auth empty)', () {
      final id = resolveBookingCommentAuthorIdentity(
        userDoc: {
          'name': 'علي الحسني',
          'photoUrl': 'https://firebasestorage.googleapis.com/v0/b/a/o/u.jpg',
          'phone': '07700000000',
          'email': 'private@example.com',
          'fcmToken': 'secret-token',
        },
        authDisplayName: null,
        authPhotoUrl: null,
      );
      expect(id.userName, 'علي الحسني');
      expect(id.userPhoto,
          'https://firebasestorage.googleapis.com/v0/b/a/o/u.jpg');
    });

    test('2) user with name and no photo', () {
      final id = resolveBookingCommentAuthorIdentity(
        userDoc: {'name': 'سارة محمد', 'photoUrl': ''},
      );
      expect(id.userName, 'سارة محمد');
      expect(id.userPhoto, '');
    });

    test('3) user with photo and no name', () {
      final id = resolveBookingCommentAuthorIdentity(
        userDoc: {'name': '   ', 'photo': 'https://example.com/avatar.png'},
      );
      expect(id.userName, 'مستخدم');
      expect(id.userPhoto, 'https://example.com/avatar.png');
    });

    test('4) incomplete profile falls back cleanly', () {
      final id = resolveBookingCommentAuthorIdentity(
        userDoc: {},
        providerName: '  ',
        providerPhoto: 'not-a-url',
        authDisplayName: null,
        authPhotoUrl: '',
      );
      expect(id.userName, 'مستخدم');
      expect(id.userPhoto, '');
    });

    test('5) updated Firestore profile overrides stale Firebase Auth data', () {
      final id = resolveBookingCommentAuthorIdentity(
        userDoc: {
          'name': 'الاسم الجديد',
          'photoUrl': 'https://example.com/new.jpg',
        },
        authDisplayName: 'الاسم القديم',
        authPhotoUrl: 'https://example.com/old.jpg',
      );
      expect(id.userName, 'الاسم الجديد');
      expect(id.userPhoto, 'https://example.com/new.jpg');
    });

    test('normalizeBookingCommentAuthor handles empty/whitespace safely', () {
      expect(normalizeBookingCommentAuthor('  أحمد  '), 'أحمد');
      expect(normalizeBookingCommentAuthor('   '), 'مستخدم');
      expect(normalizeBookingCommentAuthor(null), 'مستخدم');
    });

    test('invalid primary photoUrl falls back to valid secondary photo', () {
      final id = resolveBookingCommentAuthorIdentity(
        userDoc: {
          'name': 'خالد',
          'photoUrl': 'invalid-url',
          'photo': 'https://example.com/valid.jpg',
        },
      );
      expect(id.userName, 'خالد');
      expect(id.userPhoto, 'https://example.com/valid.jpg');
    });
  });

  group('Phase 6 — Critical & High Fixes Verification', () {
    test('Fix #1: single-axis decode bounds never set both width and height', () {
      // Landscape
      final landscape = resolveSingleAxisDecodeBounds(
        width: 300,
        height: 150,
        devicePixelRatio: 2.0,
      );
      expect(landscape.width, 600);
      expect(landscape.height, isNull);

      // Portrait
      final portrait = resolveSingleAxisDecodeBounds(
        width: 150,
        height: 300,
        devicePixelRatio: 2.0,
      );
      expect(portrait.width, isNull);
      expect(portrait.height, 600);

      // Square
      final square = resolveSingleAxisDecodeBounds(
        width: 80,
        height: 80,
        devicePixelRatio: 3.0,
      );
      expect(square.width, 240);
      expect(square.height, isNull);

      // High-res capped
      final highRes = resolveSingleAxisDecodeBounds(
        width: 1200,
        height: 900,
        devicePixelRatio: 3.0,
        maxPx: 1400,
      );
      expect(highRes.width, 1400);
      expect(highRes.height, isNull);

      // Small-res clamped safely above zero
      final small = resolveSingleAxisDecodeBounds(
        width: 12,
        height: 12,
        devicePixelRatio: 2.0,
      );
      expect(small.width, 64);
      expect(small.height, isNull);

      // Unbounded dimensions use single-axis fallback
      final unbounded = resolveSingleAxisDecodeBounds(
        width: double.infinity,
        height: null,
        devicePixelRatio: 2.0,
        fallbackLogicalWidth: 500,
      );
      expect(unbounded.width, 1000);
      expect(unbounded.height, isNull);

      // Explicit null fallback stays null/null
      final noFallback = resolveSingleAxisDecodeBounds(
        width: null,
        height: null,
        devicePixelRatio: 2.0,
        fallbackLogicalWidth: null,
      );
      expect(noFallback.width, isNull);
      expect(noFallback.height, isNull);
    });

    test('Fix #2: paginatePropertyRequests preserves >20 items newest-first without duplicates', () {
      final base = DateTime(2026, 1, 1);
      final raw = <({String id, DateTime? createdAt})>[
        for (int i = 1; i <= 35; i++)
          (id: 'req_$i', createdAt: base.add(Duration(hours: i))),
        // Duplicate entry must be deduplicated
        (id: 'req_35', createdAt: base.add(const Duration(hours: 35))),
      ];

      final page1 = paginatePropertyRequests(
        allItems: raw,
        idOf: (e) => e.id,
        createdAtOf: (e) => e.createdAt,
        limit: 20,
      );
      expect(page1.items.length, 20);
      expect(page1.hasMore, isTrue);
      expect(page1.items.first.id, 'req_35');
      expect(page1.items.last.id, 'req_16');

      final page2 = paginatePropertyRequests(
        allItems: raw,
        idOf: (e) => e.id,
        createdAtOf: (e) => e.createdAt,
        limit: 40,
      );
      expect(page2.items.length, 35);
      expect(page2.hasMore, isFalse);
      expect(page2.items.first.id, 'req_35');
      expect(page2.items.last.id, 'req_1');
      expect(page2.items.map((e) => e.id).toSet().length, 35);
    });

    test('Fix #8: UserProvider isolates profile by UID across account switch', () {
      final provider = UserProvider();
      addTearDown(provider.dispose);

      // Account A signs in
      provider.applyLoadedProfile(
        targetUid: 'uid_A',
        data: {
          'name': 'أحمد المدير',
          'phone': '07701111111',
          'photoUrl': 'https://example.com/a.jpg',
          'isAdmin': true,
        },
      );
      expect(provider.uid, 'uid_A');
      expect(provider.name, 'أحمد المدير');
      expect(provider.isAdmin, isTrue);

      // Simulate stale provider while current user is already uid_B
      const currentUid = 'uid_B';
      final canUseProviderForB = provider.uid == currentUid;
      expect(canUseProviderForB, isFalse);

      final commentIdentityWhileStale = resolveBookingCommentAuthorIdentity(
        userDoc: null,
        providerName: canUseProviderForB ? provider.name : null,
        providerPhoto: canUseProviderForB ? provider.photoUrl : null,
        authDisplayName: 'سارة',
        authPhotoUrl: 'https://example.com/b.jpg',
      );
      expect(commentIdentityWhileStale.userName, 'سارة');
      expect(commentIdentityWhileStale.userPhoto, 'https://example.com/b.jpg');

      // Logout clears UID and all fields
      provider.clear();
      expect(provider.uid, isNull);
      expect(provider.name, '');
      expect(provider.photoUrl, '');
      expect(provider.isAdmin, isFalse);

      // Account B loads
      provider.applyLoadedProfile(
        targetUid: 'uid_B',
        data: {
          'name': 'سارة علي',
          'photoUrl': 'https://example.com/b2.jpg',
          'isAdmin': false,
        },
      );
      expect(provider.uid, 'uid_B');
      expect(provider.name, 'سارة علي');
      expect(provider.isAdmin, isFalse);
    });
  });
}
