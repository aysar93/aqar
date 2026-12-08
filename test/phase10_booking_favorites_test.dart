import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:aqar/bookings/booking_favorites_service.dart';
import 'package:aqar/bookings/booking_reels_screen.dart';
import 'package:aqar/bookings/booking_venue_details.dart';
import 'package:aqar/bookings/booking_widgets.dart';

class _InMemoryBookingFavoritesStore implements BookingFavoritesStore {
  final Map<String, Map<String, Map<String, dynamic>>> favoritesByUser = {};
  final Map<String, Map<String, dynamic>> venues = {};
  final Map<String, Map<String, dynamic>> reels = {};
  final Map<String, Map<String, dynamic>> generalPropertyFavorites = {};
  bool simulateNetworkError = false;

  @override
  Future<Map<String, dynamic>?> getFavorite(String uid, String docId) async {
    if (simulateNetworkError) throw Exception('Simulated network error');
    final map = favoritesByUser[uid]?[docId];
    return map == null ? null : Map<String, dynamic>.from(map);
  }

  @override
  Future<void> setFavorite(
    String uid,
    String docId,
    Map<String, dynamic> data,
  ) async {
    if (simulateNetworkError) throw Exception('Simulated network error');
    favoritesByUser.putIfAbsent(uid, () => {})[docId] =
        Map<String, dynamic>.from(data);
  }

  @override
  Future<void> deleteFavorite(String uid, String docId) async {
    if (simulateNetworkError) throw Exception('Simulated network error');
    favoritesByUser[uid]?.remove(docId);
  }

  @override
  Future<Map<String, dynamic>?> getVenue(String venueId) async {
    if (simulateNetworkError) throw Exception('Simulated network error');
    final map = venues[venueId];
    return map == null ? null : Map<String, dynamic>.from(map);
  }

  @override
  Future<Map<String, dynamic>?> getReel(String reelId) async {
    if (simulateNetworkError) throw Exception('Simulated network error');
    final map = reels[reelId];
    return map == null ? null : Map<String, dynamic>.from(map);
  }
}

void main() {
  group('PHASE 10.2 — Booking Favorites Integrity (Reels & Venues)', () {
    late _InMemoryBookingFavoritesStore store;
    const uid = 'user_fav_test';
    const venueId = 'venue_anbar_01';
    const autoReelId = 'venue_venue_anbar_01_media_abc123';

    setUp(() {
      store = _InMemoryBookingFavoritesStore();
      store.venues[venueId] = {
        'ownerId': 'owner_1',
        'name': 'مزرعة النخيل',
        'location': 'الرمادي',
        'category': 'farm',
        'price': 150000,
        'active': true,
        'verificationStatus': 'verified',
        'mediaPaths': [
          'booking_media_v3/$venueId/owner_1/photo1.jpg',
          'booking_media_v3/$venueId/owner_1/media_abc123.mp4',
        ],
      };
      store.reels[autoReelId] = {
        'venueId': venueId,
        'ownerId': 'owner_1',
        'title': 'مزرعة النخيل',
        'venueName': 'مزرعة النخيل',
        'location': 'الرمادي',
        'category': 'farm',
        'price': 150000,
        'videoUrl': 'booking_media_v3/$venueId/owner_1/media_abc123.mp4',
        'thumbnailUrl': 'booking_media_v3/$venueId/owner_1/photo1.jpg',
        'mediaPath': 'booking_media_v3/$venueId/owner_1/media_abc123.mp4',
        'mediaId': 'media_abc123',
        'active': true,
        'source': 'venue_media_auto',
        'autoManaged': true,
      };
    });

    test('1-4) Save, retrieve, open by exact reelId, and remove Booking Reel', () async {
      final reel = BookingReelItem(
        id: autoReelId,
        venueId: venueId,
        ownerId: 'owner_1',
        title: 'مزرعة النخيل',
        venueName: 'مزرعة النخيل',
        category: 'farm',
        location: 'الرمادي',
        price: 150000,
        videoUrl: 'booking_media_v3/$venueId/owner_1/media_abc123.mp4',
        thumbnailUrl: 'booking_media_v3/$venueId/owner_1/photo1.jpg',
        createdAt: DateTime(2026, 12, 8),
      );

      await BookingFavoritesService.saveReel(store: store, uid: uid, reel: reel);

      final savedData = await store.getFavorite(uid, autoReelId);
      expect(savedData, isNotNull);
      expect(BookingFavoritesService.isSavedReelRecord(autoReelId, savedData!), isTrue);
      expect(BookingFavoritesService.isSavedVenueRecord(autoReelId, savedData), isFalse);
      expect(savedData['reelId'], autoReelId);
      expect(savedData['venueId'], venueId);

      // Reopen after restart: resolves live reel by exact reelId
      final resolved = await BookingFavoritesService.resolveSavedReel(
        store: store,
        docId: autoReelId,
        savedData: savedData,
      );
      expect(resolved.status, BookingFavoriteResolveStatus.available);
      expect(resolved.reelId, autoReelId);
      expect(resolved.reel, isNotNull);
      expect(resolved.reel!.id, autoReelId);
      expect(resolved.reel!.venueId, venueId);
      expect(resolved.reel!.venueAvailable, isTrue);

      // Remove saved reel -> removes favorite only, live reel untouched
      await BookingFavoritesService.removeReel(store: store, uid: uid, reelId: autoReelId);
      expect(await store.getFavorite(uid, autoReelId), isNull);
      expect(await store.getReel(autoReelId), isNotNull);
    });

    test('5-8) Save, retrieve, and open approved Booking Venue using live venueId', () async {
      await BookingFavoritesService.saveVenue(
        store: store,
        uid: uid,
        venueId: venueId,
        venue: store.venues[venueId],
      );

      expect(
        await BookingFavoritesService.isVenueSaved(store: store, uid: uid, venueId: venueId),
        isTrue,
      );

      // Update live venue name to prove live fetch (not stale snapshot)
      store.venues[venueId]!['name'] = 'مزرعة النخيل المحدثة';

      final favDocId = BookingFavoritesService.venueFavoriteDocId(venueId);
      final savedData = await store.getFavorite(uid, favDocId);
      expect(savedData, isNotNull);
      expect(BookingFavoritesService.isSavedVenueRecord(favDocId, savedData!), isTrue);
      expect(BookingFavoritesService.isSavedReelRecord(favDocId, savedData), isFalse);

      final result = await BookingFavoritesService.resolveSavedVenue(
        store: store,
        docId: favDocId,
        savedData: savedData,
      );
      expect(result.status, BookingFavoriteResolveStatus.available);
      expect(result.venueId, venueId);
      expect(result.venueData?['id'], venueId);
      expect(result.venueData?['name'], 'مزرعة النخيل المحدثة');
    });

    test('9) Genuinely deleted or inactive venue returns unavailable', () async {
      await BookingFavoritesService.saveVenue(store: store, uid: uid, venueId: venueId);
      store.venues.remove(venueId);

      final favDocId = BookingFavoritesService.venueFavoriteDocId(venueId);
      final savedData = (await store.getFavorite(uid, favDocId))!;
      final result = await BookingFavoritesService.resolveSavedVenue(
        store: store,
        docId: favDocId,
        savedData: savedData,
      );
      expect(result.status, BookingFavoriteResolveStatus.unavailable);
    });

    test('10) Network/Firestore error is distinguished from unavailable venue or reel', () async {
      store.simulateNetworkError = true;
      final venueRes = await BookingFavoritesService.resolveSavedVenue(
        store: store,
        docId: BookingFavoritesService.venueFavoriteDocId(venueId),
        savedData: const {'itemType': 'venue', 'venueId': venueId},
      );
      expect(venueRes.status, BookingFavoriteResolveStatus.error);

      final reelRes = await BookingFavoritesService.resolveSavedReel(
        store: store,
        docId: autoReelId,
        savedData: const {'itemType': 'reel', 'reelId': autoReelId, 'venueId': venueId},
      );
      expect(reelRes.status, BookingFavoriteResolveStatus.error);
    });

    test('11-12) Strict separation between Saved Reels, Saved Venues, and General Real Estate Favorites', () async {
      store.generalPropertyFavorites['prop_1'] = {'propertyId': 'prop_1'};

      await BookingFavoritesService.saveVenue(
        store: store,
        uid: uid,
        venueId: venueId,
        venue: store.venues[venueId],
      );
      await BookingFavoritesService.saveReel(
        store: store,
        uid: uid,
        reel: BookingReelItem(
          id: autoReelId,
          venueId: venueId,
          ownerId: 'owner_1',
          venueName: 'مزرعة النخيل',
          category: 'farm',
          location: 'الرمادي',
          price: 150000,
          videoUrl: 'booking_media_v3/$venueId/owner_1/media_abc123.mp4',
          createdAt: DateTime(2026, 12, 8),
        ),
      );

      // Deactivate reel -> saved reel becomes unavailable, saved venue stays available!
      store.reels[autoReelId]!['active'] = false;

      final reelRes = await BookingFavoritesService.resolveSavedReel(
        store: store,
        docId: autoReelId,
        savedData: const {'itemType': 'reel', 'reelId': autoReelId, 'venueId': venueId},
      );
      expect(reelRes.status, BookingFavoriteResolveStatus.unavailable);

      final venueRes = await BookingFavoritesService.resolveSavedVenue(
        store: store,
        docId: BookingFavoritesService.venueFavoriteDocId(venueId),
        savedData: const {'itemType': 'venue', 'venueId': venueId},
      );
      expect(venueRes.status, BookingFavoriteResolveStatus.available);

      // Removing saved venue must NOT affect saved reel or real estate favorites
      await BookingFavoritesService.removeVenue(store: store, uid: uid, venueId: venueId);
      expect(await store.getFavorite(uid, autoReelId), isNotNull);
      expect(store.generalPropertyFavorites['prop_1'], isNotNull);
    });

    testWidgets('BookingMediaGallery heart button persists venue favorite across widget rebuilds', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: BookingMediaGallery(
                paths: const ['https://example.com/photo1.jpg'],
                venueId: venueId,
                venue: const {
                  'id': venueId,
                  'name': 'مزرعة النخيل',
                  'location': 'الرمادي',
                  'category': 'farm',
                  'price': 150000,
                },
                favoritesStore: store,
                currentUid: uid,
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      expect(find.byIcon(Icons.favorite_border), findsOneWidget);
      await tester.tap(find.byIcon(Icons.favorite_border));
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.favorite), findsOneWidget);
      expect(
        await BookingFavoritesService.isVenueSaved(store: store, uid: uid, venueId: venueId),
        isTrue,
      );

      // Rebuild fresh widget instance (simulates app restart) -> heart stays filled
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: BookingMediaGallery(
                paths: const ['https://example.com/photo1.jpg'],
                venueId: venueId,
                favoritesStore: store,
                currentUid: uid,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.favorite), findsOneWidget);
    });

    testWidgets(
      'PHASE 10.4: BookingVenueDetails with explicit venueId and raw venue map (no id key) shows heart and saves venue',
      (tester) async {
        const rawVenueId = 'venue_from_list_01';
        final rawFirestoreVenueMap = <String, dynamic>{
          'name': 'شاليه الأنبار',
          'location': 'الرمادي',
          'category': 'chalet',
          'price': 120000,
          'mediaPaths': ['https://example.com/chalet1.jpg'],
        };
        expect(rawFirestoreVenueMap.containsKey('id'), isFalse);

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                child: BookingVenueDetails(
                  venueId: rawVenueId,
                  venue: rawFirestoreVenueMap,
                  showTabBar: false,
                  favoritesStore: store,
                  currentUid: uid,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byIcon(Icons.favorite_border), findsOneWidget);
        await tester.tap(find.byIcon(Icons.favorite_border));
        await tester.pumpAndSettle();

        expect(find.byIcon(Icons.favorite), findsOneWidget);
        final favDocId = BookingFavoritesService.venueFavoriteDocId(rawVenueId);
        final saved = await store.getFavorite(uid, favDocId);
        expect(saved, isNotNull);
        expect(saved!['itemType'], 'venue');
        expect(saved['venueId'], rawVenueId);
        expect(saved['venueName'], 'شاليه الأنبار');
      },
    );

    testWidgets(
      'PHASE 10.4: BookingVenueDetails without explicit venueId falls back to venue[id] and saves venue',
      (tester) async {
        const fallbackVenueId = 'venue_from_map_02';
        final venueWithEmbeddedId = <String, dynamic>{
          'id': fallbackVenueId,
          'name': 'قاعة الفلوجة',
          'location': 'الفلوجة',
          'category': 'hall',
          'price': 300000,
          'mediaPaths': ['https://example.com/hall1.jpg'],
        };

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                child: BookingVenueDetails(
                  venue: venueWithEmbeddedId,
                  showTabBar: false,
                  favoritesStore: store,
                  currentUid: uid,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byIcon(Icons.favorite_border), findsOneWidget);
        await tester.tap(find.byIcon(Icons.favorite_border));
        await tester.pumpAndSettle();

        expect(find.byIcon(Icons.favorite), findsOneWidget);
        final favDocId =
            BookingFavoritesService.venueFavoriteDocId(fallbackVenueId);
        final saved = await store.getFavorite(uid, favDocId);
        expect(saved, isNotNull);
        expect(saved!['itemType'], 'venue');
        expect(saved['venueId'], fallbackVenueId);
      },
    );
  });
}
