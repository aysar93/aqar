import 'package:cloud_firestore/cloud_firestore.dart';
import 'booking_filters.dart';
import 'booking_reels_screen.dart';

enum BookingFavoriteResolveStatus {
  available,
  unavailable,
  error,
}

class BookingFavoriteVenueResult {
  final BookingFavoriteResolveStatus status;
  final String venueId;
  final Map<String, dynamic>? venueData;
  final Object? error;

  const BookingFavoriteVenueResult({
    required this.status,
    required this.venueId,
    this.venueData,
    this.error,
  });
}

class BookingFavoriteReelResult {
  final BookingFavoriteResolveStatus status;
  final String reelId;
  final BookingReelItem? reel;
  final Object? error;

  const BookingFavoriteReelResult({
    required this.status,
    required this.reelId,
    this.reel,
    this.error,
  });
}

/// Abstract persistence adapter for Booking Favorites so production uses
/// Cloud Firestore (`users/{uid}/saved_booking_reels`) while tests can verify
/// full persistence, retrieval, error handling, and isolation without network.
abstract class BookingFavoritesStore {
  Future<Map<String, dynamic>?> getFavorite(String uid, String docId);
  Future<void> setFavorite(String uid, String docId, Map<String, dynamic> data);
  Future<void> deleteFavorite(String uid, String docId);
  Future<Map<String, dynamic>?> getVenue(String venueId);
  Future<Map<String, dynamic>?> getReel(String reelId);
}

class FirestoreBookingFavoritesStore implements BookingFavoritesStore {
  final FirebaseFirestore firestore;
  const FirestoreBookingFavoritesStore(this.firestore);

  @override
  Future<Map<String, dynamic>?> getFavorite(String uid, String docId) async {
    final snap = await BookingFavoritesService.userFavoritesRef(firestore, uid)
        .doc(docId)
        .get();
    return snap.exists ? snap.data() : null;
  }

  @override
  Future<void> setFavorite(
    String uid,
    String docId,
    Map<String, dynamic> data,
  ) async {
    await BookingFavoritesService.userFavoritesRef(firestore, uid)
        .doc(docId)
        .set({
      ...data,
      'savedAt': FieldValue.serverTimestamp(),
    });
  }

  @override
  Future<void> deleteFavorite(String uid, String docId) async {
    await BookingFavoritesService.userFavoritesRef(firestore, uid)
        .doc(docId)
        .delete();
  }

  @override
  Future<Map<String, dynamic>?> getVenue(String venueId) async {
    final doc = await firestore.collection('booking_venues').doc(venueId).get();
    return doc.exists ? doc.data() : null;
  }

  @override
  Future<Map<String, dynamic>?> getReel(String reelId) async {
    final doc = await firestore.collection('booking_reels').doc(reelId).get();
    return doc.exists ? doc.data() : null;
  }
}

/// Manages Booking Favorites (Saved Reels and Saved Venues) with strict logical
/// separation under the user's authorized `users/{uid}/saved_booking_reels`
/// subcollection.
///
/// - Saved Reels use document ID `reelId` and `itemType: 'reel'`.
/// - Saved Venues use document ID `venue_fav_{venueId}` and `itemType: 'venue'`.
///   They never share IDs or overwrite each other.
class BookingFavoritesService {
  static const String collectionName = 'saved_booking_reels';
  static const String venueDocPrefix = 'venue_fav_';

  static CollectionReference<Map<String, dynamic>> userFavoritesRef(
    FirebaseFirestore firestore,
    String uid,
  ) {
    return firestore.collection('users').doc(uid).collection(collectionName);
  }

  static String venueFavoriteDocId(String venueId) =>
      '$venueDocPrefix${venueId.trim()}';

  static bool isSavedVenueRecord(String docId, Map<String, dynamic> data) {
    final itemType = (data['itemType'] ?? '').toString().trim().toLowerCase();
    if (itemType == 'venue') return true;
    if (itemType == 'reel') return false;
    return docId.startsWith(venueDocPrefix);
  }

  static bool isSavedReelRecord(String docId, Map<String, dynamic> data) {
    return !isSavedVenueRecord(docId, data);
  }

  static String resolveSavedVenueId(String docId, Map<String, dynamic> data) {
    final stored = (data['venueId'] ?? '').toString().trim();
    if (stored.isNotEmpty) return stored;
    if (docId.startsWith(venueDocPrefix)) {
      return docId.substring(venueDocPrefix.length).trim();
    }
    return '';
  }

  static String resolveSavedReelId(String docId, Map<String, dynamic> data) {
    final stored = (data['reelId'] ?? '').toString().trim();
    if (stored.isNotEmpty) return stored;
    return docId.trim();
  }

  static String? extractPrimaryThumbnail(Map<String, dynamic>? venue) {
    if (venue == null) return null;
    final cover = (venue['coverUrl'] ?? '').toString().trim();
    if (cover.isNotEmpty && !_isVideoPath(cover)) return cover;
    final media = venue['mediaPaths'];
    if (media is Iterable) {
      for (final item in media) {
        final s = (item ?? '').toString().trim();
        if (s.isNotEmpty && !_isVideoPath(s)) return s;
      }
    }
    return null;
  }

  static bool _isVideoPath(String path) {
    final lower = path.split('?').first.toLowerCase();
    return lower.endsWith('.mp4') ||
        lower.endsWith('.mov') ||
        lower.endsWith('.m4v') ||
        lower.endsWith('.webm') ||
        lower.contains('/videos/');
  }

  static BookingFavoritesStore _resolveStore({
    FirebaseFirestore? firestore,
    BookingFavoritesStore? store,
  }) {
    if (store != null) return store;
    return FirestoreBookingFavoritesStore(
        firestore ?? FirebaseFirestore.instance);
  }

  static Future<bool> isVenueSaved({
    FirebaseFirestore? firestore,
    BookingFavoritesStore? store,
    required String uid,
    required String venueId,
  }) async {
    final cleanVenueId = venueId.trim();
    if (uid.trim().isEmpty || cleanVenueId.isEmpty) return false;
    final s = _resolveStore(firestore: firestore, store: store);
    final doc = await s.getFavorite(uid, venueFavoriteDocId(cleanVenueId));
    return doc != null;
  }

  static Future<void> saveVenue({
    FirebaseFirestore? firestore,
    BookingFavoritesStore? store,
    required String uid,
    required String venueId,
    Map<String, dynamic>? venue,
  }) async {
    final cleanVenueId = venueId.trim();
    if (uid.trim().isEmpty || cleanVenueId.isEmpty) return;
    final s = _resolveStore(firestore: firestore, store: store);
    await s.setFavorite(uid, venueFavoriteDocId(cleanVenueId), {
      'itemType': 'venue',
      'venueId': cleanVenueId,
      'venueName': (venue?['name'] ?? '').toString().trim(),
      'location': (venue?['location'] ?? '').toString().trim(),
      'category': (venue?['category'] ?? '').toString().trim(),
      'price': venue != null ? bookingStartingPrice(venue).toInt() : 0,
      'thumbnailUrl': extractPrimaryThumbnail(venue),
    });
  }

  static Future<void> removeVenue({
    FirebaseFirestore? firestore,
    BookingFavoritesStore? store,
    required String uid,
    required String venueId,
  }) async {
    final cleanVenueId = venueId.trim();
    if (uid.trim().isEmpty || cleanVenueId.isEmpty) return;
    final s = _resolveStore(firestore: firestore, store: store);
    await s.deleteFavorite(uid, venueFavoriteDocId(cleanVenueId));
  }

  static Future<void> saveReel({
    FirebaseFirestore? firestore,
    BookingFavoritesStore? store,
    required String uid,
    required BookingReelItem reel,
  }) async {
    final cleanReelId = reel.id.trim();
    if (uid.trim().isEmpty || cleanReelId.isEmpty) return;
    final s = _resolveStore(firestore: firestore, store: store);
    await s.setFavorite(uid, cleanReelId, {
      'itemType': 'reel',
      'reelId': cleanReelId,
      'venueId': reel.venueId.trim(),
      'title': reel.title.trim(),
      'venueName': reel.venueName.trim(),
      'location': reel.location.trim(),
      'videoUrl': reel.videoUrl.trim(),
      'thumbnailUrl': reel.thumbnailUrl,
    });
  }

  static Future<void> removeReel({
    FirebaseFirestore? firestore,
    BookingFavoritesStore? store,
    required String uid,
    required String reelId,
  }) async {
    final cleanReelId = reelId.trim();
    if (uid.trim().isEmpty || cleanReelId.isEmpty) return;
    final s = _resolveStore(firestore: firestore, store: store);
    await s.deleteFavorite(uid, cleanReelId);
  }

  /// Resolves a saved venue live from `booking_venues/{venueId}`.
  /// Distinguishes real network/Firestore failures (`error`) from genuinely
  /// missing/inactive/unapproved venues (`unavailable`).
  static Future<BookingFavoriteVenueResult> resolveSavedVenue({
    FirebaseFirestore? firestore,
    BookingFavoritesStore? store,
    required String docId,
    required Map<String, dynamic> savedData,
  }) async {
    final venueId = resolveSavedVenueId(docId, savedData);
    if (venueId.isEmpty) {
      return const BookingFavoriteVenueResult(
        status: BookingFavoriteResolveStatus.unavailable,
        venueId: '',
      );
    }
    try {
      final s = _resolveStore(firestore: firestore, store: store);
      final data = await s.getVenue(venueId);
      if (data == null || !isPubliclyEligibleBookingVenue(data)) {
        return BookingFavoriteVenueResult(
          status: BookingFavoriteResolveStatus.unavailable,
          venueId: venueId,
        );
      }
      return BookingFavoriteVenueResult(
        status: BookingFavoriteResolveStatus.available,
        venueId: venueId,
        venueData: <String, dynamic>{'id': venueId, ...data},
      );
    } catch (e) {
      return BookingFavoriteVenueResult(
        status: BookingFavoriteResolveStatus.error,
        venueId: venueId,
        error: e,
      );
    }
  }

  /// Resolves a saved reel live from `booking_reels/{reelId}` (with safe
  /// legacy `venue_{venueId}` fallback). Never opens an inactive/deactivated
  /// or deleted reel.
  static Future<BookingFavoriteReelResult> resolveSavedReel({
    FirebaseFirestore? firestore,
    BookingFavoritesStore? store,
    required String docId,
    required Map<String, dynamic> savedData,
  }) async {
    final reelId = resolveSavedReelId(docId, savedData);
    if (reelId.isEmpty) {
      return const BookingFavoriteReelResult(
        status: BookingFavoriteResolveStatus.unavailable,
        reelId: '',
      );
    }
    try {
      final s = _resolveStore(firestore: firestore, store: store);
      final data = await s.getReel(reelId);
      if (data != null) {
        final videoUrl = (data['videoUrl'] ?? '').toString().trim();
        if (data['active'] != true || videoUrl.isEmpty) {
          return BookingFavoriteReelResult(
            status: BookingFavoriteResolveStatus.unavailable,
            reelId: reelId,
          );
        }
        final baseItem = BookingReelItem.fromMap(reelId, data);
        final resolvedList = await BookingReelItem.resolveLinkedVenues(
          [baseItem],
          loadVenue: (vid) async {
            final vData = await s.getVenue(vid);
            return vData == null ? null : <String, dynamic>{'id': vid, ...vData};
          },
        );
        return BookingFavoriteReelResult(
          status: BookingFavoriteResolveStatus.available,
          reelId: reelId,
          reel: resolvedList.first,
        );
      }

      // Legacy fallback: reels saved before Phase 10 from venue fallback
      // (`venue_{venueId}`) without a booking_reels doc yet.
      final venueId = (savedData['venueId'] ?? '').toString().trim();
      final savedVideoUrl = (savedData['videoUrl'] ?? '').toString().trim();
      if (venueId.isNotEmpty &&
          reelId == 'venue_$venueId' &&
          savedVideoUrl.isNotEmpty) {
        final venueData = await s.getVenue(venueId);
        final mediaPaths = (venueData?['mediaPaths'] as List?)
                ?.map((e) => e.toString().trim())
                .toList() ??
            const <String>[];
        if (venueData != null &&
            isPubliclyEligibleBookingVenue(venueData) &&
            mediaPaths.contains(savedVideoUrl)) {
          return BookingFavoriteReelResult(
            status: BookingFavoriteResolveStatus.available,
            reelId: reelId,
            reel: BookingReelItem(
              id: reelId,
              venueId: venueId,
              ownerId: (venueData['ownerId'] ?? '').toString(),
              title: (venueData['name'] ?? '').toString(),
              description: (venueData['description'] ?? '').toString(),
              venueName: (venueData['name'] ?? 'مكان للإيجار').toString(),
              category: (venueData['category'] ?? 'chalet').toString(),
              location: (venueData['location'] ?? 'الأنبار').toString(),
              price: bookingStartingPrice(venueData).toInt(),
              deposit: (venueData['deposit'] as num?)?.toInt(),
              videoUrl: savedVideoUrl,
              thumbnailUrl: extractPrimaryThumbnail(venueData),
              createdAt: DateTime.now(),
              rawVenue: <String, dynamic>{'id': venueId, ...venueData},
              venueAvailable: true,
            ),
          );
        }
      }

      return BookingFavoriteReelResult(
        status: BookingFavoriteResolveStatus.unavailable,
        reelId: reelId,
      );
    } catch (e) {
      return BookingFavoriteReelResult(
        status: BookingFavoriteResolveStatus.error,
        reelId: reelId,
        error: e,
      );
    }
  }
}
