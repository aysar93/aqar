import 'dart:async';
import 'dart:io';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:share_plus/share_plus.dart';
import 'package:video_player/video_player.dart';

import '../providers/user_provider.dart';
import '../services/share_origin.dart';
import 'booking_filters.dart';
import 'booking_screen.dart';
import 'booking_video_resolver.dart';
import 'booking_widgets.dart';

String normalizeBookingCommentAuthor(dynamic raw) {
  final value = (raw ?? '').toString().trim();
  return value.isNotEmpty ? value : 'مستخدم';
}

bool isValidBookingAvatarUrl(String url) {
  final trimmed = url.trim();
  if (trimmed.isEmpty) return false;
  final uri = Uri.tryParse(trimmed);
  return uri != null &&
      (uri.scheme == 'https' || uri.scheme == 'http') &&
      uri.host.isNotEmpty;
}

({String userName, String userPhoto}) resolveBookingCommentAuthorIdentity({
  Map<String, dynamic>? userDoc,
  String? providerName,
  String? providerPhoto,
  String? authDisplayName,
  String? authPhotoUrl,
}) {
  String firstNonEmpty(List<dynamic> candidates) {
    for (final c in candidates) {
      final s = (c ?? '').toString().trim();
      if (s.isNotEmpty) return s;
    }
    return '';
  }

  String firstValidPhoto(List<dynamic> candidates) {
    for (final c in candidates) {
      final s = (c ?? '').toString().trim();
      if (isValidBookingAvatarUrl(s)) return s;
    }
    return '';
  }

  final name = firstNonEmpty([
    userDoc?['name'],
    providerName,
    authDisplayName,
  ]);
  final validPhoto = firstValidPhoto([
    userDoc?['photoUrl'],
    userDoc?['photo'],
    providerPhoto,
    authPhotoUrl,
  ]);

  return (
    userName: name.isNotEmpty ? name : 'مستخدم',
    userPhoto: validPhoto,
  );
}

/// Data model representing a single vertical reel item for a bookable venue
/// or a standalone promotional booking reel.
class BookingReelItem {
  final String id;
  final String venueId;
  final String ownerId;
  final String title;
  final String description;
  final String venueName;
  final String category;
  final String location;
  final int price;
  final int? deposit;
  final String videoUrl;
  final String? thumbnailUrl;
  final int likesCount;
  final int commentsCount;
  final int sharesCount;
  final int viewsCount;
  final DateTime createdAt;
  final Map<String, dynamic> rawVenue;
  final bool venueAvailable;

  const BookingReelItem({
    required this.id,
    required this.venueId,
    required this.ownerId,
    this.title = '',
    this.description = '',
    required this.venueName,
    required this.category,
    required this.location,
    required this.price,
    this.deposit,
    required this.videoUrl,
    this.thumbnailUrl,
    this.likesCount = 0,
    this.commentsCount = 0,
    this.sharesCount = 0,
    this.viewsCount = 0,
    required this.createdAt,
    this.rawVenue = const {},
    this.venueAvailable = true,
  });

  /// Returns true ONLY when this reel is linked to a valid, available venue ID.
  bool get hasLinkedVenue => venueId.trim().isNotEmpty && venueAvailable;

  /// Human-readable title displayed in the bottom overlay.
  String get displayTitle {
    if (hasLinkedVenue && venueName.trim().isNotEmpty) return venueName.trim();
    if (title.trim().isNotEmpty) return title.trim();
    if (venueName.trim().isNotEmpty) return venueName.trim();
    return 'إعلان عقارات الأنبار';
  }

  BookingReelItem copyWith({
    String? venueId,
    String? venueName,
    String? category,
    String? location,
    int? price,
    int? deposit,
    Map<String, dynamic>? rawVenue,
    bool? venueAvailable,
  }) {
    return BookingReelItem(
      id: id,
      venueId: venueId ?? this.venueId,
      ownerId: ownerId,
      title: title,
      description: description,
      venueName: venueName ?? this.venueName,
      category: category ?? this.category,
      location: location ?? this.location,
      price: price ?? this.price,
      deposit: deposit ?? this.deposit,
      videoUrl: videoUrl,
      thumbnailUrl: thumbnailUrl,
      likesCount: likesCount,
      commentsCount: commentsCount,
      sharesCount: sharesCount,
      viewsCount: viewsCount,
      createdAt: createdAt,
      rawVenue: rawVenue ?? this.rawVenue,
      venueAvailable: venueAvailable ?? this.venueAvailable,
    );
  }

  factory BookingReelItem.fromMap(String id, Map<String, dynamic> data) {
    final trimmedVenueId = (data['venueId'] ?? '').toString().trim();
    return BookingReelItem(
      id: id,
      venueId: trimmedVenueId,
      ownerId: data['ownerId']?.toString() ?? '',
      title: (data['title'] ?? '').toString().trim(),
      description: (data['description'] ?? '').toString().trim(),
      venueName: (data['venueName'] ?? '').toString().trim(),
      category: (data['category'] ?? '').toString().trim(),
      location: (data['location'] ?? '').toString().trim(),
      price: (data['price'] as num?)?.toInt() ?? 0,
      deposit: (data['deposit'] as num?)?.toInt(),
      videoUrl: data['videoUrl']?.toString() ?? '',
      thumbnailUrl: data['thumbnailUrl']?.toString(),
      likesCount: (data['likesCount'] as num?)?.toInt() ?? 0,
      commentsCount: (data['commentsCount'] as num?)?.toInt() ?? 0,
      sharesCount: (data['sharesCount'] as num?)?.toInt() ?? 0,
      viewsCount: (data['viewsCount'] as num?)?.toInt() ?? 0,
      createdAt: (data['createdAt'] as Timestamp?)?.toDate() ?? DateTime.now(),
      rawVenue: data['rawVenue'] is Map
          ? Map<String, dynamic>.from(data['rawVenue'] as Map)
          : const {},
      venueAvailable: trimmedVenueId.isNotEmpty,
    );
  }

  factory BookingReelItem.fromFirestore(
      DocumentSnapshot<Map<String, dynamic>> doc) {
    return BookingReelItem.fromMap(doc.id, doc.data() ?? const {});
  }

  factory BookingReelItem.fromVenueDoc(
      DocumentSnapshot<Map<String, dynamic>> doc, String videoUrl) {
    final data = doc.data() ?? {};
    return BookingReelItem(
      id: 'venue_${doc.id}',
      venueId: doc.id,
      ownerId: data['ownerId']?.toString() ?? '',
      title: data['name']?.toString() ?? '',
      description: data['description']?.toString() ?? '',
      venueName: data['name']?.toString() ?? 'مكان للإيجار',
      category: data['category']?.toString() ?? 'chalet',
      location: data['location']?.toString() ?? 'الأنبار',
      price: (data['price'] as num?)?.toInt() ?? 0,
      deposit: (data['deposit'] as num?)?.toInt(),
      videoUrl: videoUrl,
      thumbnailUrl: (data['mediaPaths'] as List?)?.isNotEmpty == true
          ? data['mediaPaths'][0]?.toString()
          : null,
      likesCount: (data['likesCount'] as num?)?.toInt() ?? 0,
      commentsCount: 0,
      sharesCount: 0,
      viewsCount: 0,
      createdAt: (data['updatedAt'] as Timestamp?)?.toDate() ?? DateTime.now(),
      rawVenue: data,
      venueAvailable: isPubliclyEligibleBookingVenue(data),
    );
  }

  /// Resolves live venue availability for a list of reel items.
  /// Reels whose linked venue was deleted or unpublished remain playable
  /// safely with [venueAvailable] = false so the «احجز» button is hidden.
  static Future<List<BookingReelItem>> resolveLinkedVenues(
    List<BookingReelItem> items, {
    required Future<Map<String, dynamic>?> Function(String venueId) loadVenue,
  }) async {
    final uniqueVenueIds = <String>{
      for (final item in items)
        if (item.venueId.trim().isNotEmpty) item.venueId.trim(),
    };
    if (uniqueVenueIds.isEmpty) return items;

    final liveVenues = <String, Map<String, dynamic>?>{};
    await Future.wait(uniqueVenueIds.map((vid) async {
      try {
        liveVenues[vid] = await loadVenue(vid);
      } catch (_) {
        liveVenues[vid] = null;
      }
    }));

    return items.map((item) {
      final vid = item.venueId.trim();
      if (vid.isEmpty) {
        return item.copyWith(venueAvailable: false, rawVenue: const {});
      }
      final live = liveVenues[vid];
      if (live == null || !isPubliclyEligibleBookingVenue(live)) {
        return item.copyWith(venueAvailable: false, rawVenue: const {});
      }
      final fullVenue = <String, dynamic>{...live, 'id': vid};
      return item.copyWith(
        venueName: (live['name'] ?? item.venueName).toString().trim(),
        category: (live['category'] ?? item.category).toString().trim(),
        location: (live['location'] ?? item.location).toString().trim(),
        price: bookingStartingPrice(fullVenue).toInt(),
        deposit: (live['deposit'] as num?)?.toInt() ?? item.deposit,
        rawVenue: fullVenue,
        venueAvailable: true,
      );
    }).toList();
  }
  static List<BookingReelItem> extractEligibleVenueReels(
    Iterable<DocumentSnapshot<Map<String, dynamic>>> docs,
  ) {
    final items = <BookingReelItem>[];
    for (final vDoc in docs) {
      final data = vDoc.data();
      if (data == null || !isPubliclyEligibleBookingVenue(data)) continue;
      final media = (data['mediaPaths'] as List?) ?? [];
      for (final path in media) {
        final pStr = path.toString();
        final lower = pStr.toLowerCase();
        final basePath = lower.split('?').first;
        if (basePath.endsWith('.mp4') ||
            basePath.endsWith('.mov') ||
            basePath.endsWith('.m4v') ||
            basePath.endsWith('.webm') ||
            lower.contains('/videos/')) {
          items.add(BookingReelItem.fromVenueDoc(vDoc, pStr));
          break;
        }
      }
    }
    return items;
  }
}

/// Recommendation and Feed Ranking service for booking reels.
/// Prioritizes user category affinity, engagement, freshness, and venue diversity.
class BookingReelRecommendationService {
  static const String _prefCatKey = 'booking_reels_fav_category';

  static Future<void> recordCategoryEngagement(String category) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_prefCatKey, category);
    } catch (_) {}
  }

  static Future<List<BookingReelItem>> rankFeed(List<BookingReelItem> rawList) async {
    if (rawList.isEmpty) return [];
    String favCat = '';
    try {
      final prefs = await SharedPreferences.getInstance();
      favCat = prefs.getString(_prefCatKey) ?? '';
    } catch (_) {}
    final now = DateTime.now();

    final scored = rawList.map((item) {
      double score = 0;
      // Engagement weight
      score += item.likesCount * 3.0;
      score += item.commentsCount * 2.5;
      score += item.sharesCount * 4.0;
      score += item.viewsCount * 0.5;

      // Category affinity bonus
      if (favCat.isNotEmpty && item.category == favCat) {
        score += 20.0;
      }

      // Freshness bonus (decays after 7 days)
      final ageHours = now.difference(item.createdAt).inHours;
      if (ageHours < 24) {
        score += 30.0;
      } else if (ageHours < 168) {
        score += 15.0;
      }

      return MapEntry(item, score);
    }).toList();

    scored.sort((a, b) => b.value.compareTo(a.value));

    // Enforce diversity: avoid 2 consecutive reels from same venue or owner
    final diverse = <BookingReelItem>[];
    final remaining = scored.map((e) => e.key).toList();

    while (remaining.isNotEmpty) {
      int nextIdx = 0;
      if (diverse.isNotEmpty) {
        final last = diverse.last;
        final candidate = remaining.indexWhere((r) {
          final sameVenue = r.venueId.isNotEmpty &&
              last.venueId.isNotEmpty &&
              r.venueId == last.venueId;
          final sameOwner = r.ownerId.isNotEmpty &&
              last.ownerId.isNotEmpty &&
              r.ownerId == last.ownerId;
          return !sameVenue && !sameOwner;
        });
        if (candidate != -1) nextIdx = candidate;
      }
      diverse.add(remaining.removeAt(nextIdx));
    }

    return diverse;
  }
}

/// Main vertical reels viewer dedicated exclusively to booking venues.
class BookingReelsScreen extends StatefulWidget {
  final List<BookingReelItem>? initialReels;
  final VoidCallback? onBack;
  final bool admin;
  final Future<Map<String, dynamic>?> Function(String venueId)? loadVenue;
  final Widget Function(String venueId, Map<String, dynamic> venue)?
      bookingPageBuilder;

  const BookingReelsScreen({
    super.key,
    this.initialReels,
    this.onBack,
    this.admin = false,
    this.loadVenue,
    this.bookingPageBuilder,
  });

  @override
  State<BookingReelsScreen> createState() => _BookingReelsScreenState();
}

class _BookingReelsScreenState extends State<BookingReelsScreen> {
  final PageController _pageController = PageController();
  List<BookingReelItem> _reels = [];
  bool _loading = true;
  int _currentIndex = 0;
  bool _isMuted = false;

  @override
  void initState() {
    super.initState();
    _loadMutePreference();
    if (widget.initialReels != null) {
      _reels = widget.initialReels!;
      _loading = false;
    } else {
      _fetchBookingReels();
    }
  }

  Future<void> _loadMutePreference() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (mounted) {
        setState(() => _isMuted = prefs.getBool('booking_reels_muted') ?? false);
      }
    } catch (_) {}
  }

  Future<void> _toggleMute() async {
    final next = !_isMuted;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool('booking_reels_muted', next);
    } catch (_) {}
    if (mounted) setState(() => _isMuted = next);
  }

  Future<Map<String, dynamic>?> _fetchLiveVenue(String venueId) async {
    final trimmed = venueId.trim();
    if (trimmed.isEmpty) return null;
    if (widget.loadVenue != null) {
      return widget.loadVenue!(trimmed);
    }
    try {
      final doc = await FirebaseFirestore.instance
          .collection('booking_venues')
          .doc(trimmed)
          .get();
      if (!doc.exists) return null;
      final data = doc.data();
      if (data == null) return null;
      return <String, dynamic>{...data, 'id': doc.id};
    } catch (_) {
      return null;
    }
  }

  Future<void> _fetchBookingReels() async {
    try {
      final items = <BookingReelItem>[];

      // 1. Fetch from booking_reels collection
      final snap = await FirebaseFirestore.instance
          .collection('booking_reels')
          .where('active', isEqualTo: true)
          .limit(25)
          .get();

      for (final doc in snap.docs) {
        items.add(BookingReelItem.fromFirestore(doc));
      }

      // 2. Fetch venues that have video in media
      if (items.isEmpty) {
        final venuesSnap = await publicBookingVenuesQuery().limit(15).get();
        items.addAll(BookingReelItem.extractEligibleVenueReels(venuesSnap.docs));
      }

      final resolved = await BookingReelItem.resolveLinkedVenues(
        items,
        loadVenue: _fetchLiveVenue,
      );
      final ranked = await BookingReelRecommendationService.rankFeed(resolved);
      if (mounted) {
        setState(() {
          _reels = ranked;
          _loading = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final scaffoldBg = isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC);
    final textColor = isDark ? Colors.white : const Color(0xFF0F172A);
    final subTextColor = isDark ? Colors.white70 : const Color(0xFF475569);

    if (_loading) {
      return Scaffold(
        backgroundColor: scaffoldBg,
        body: const Center(
          child: CircularProgressIndicator(color: bookingGold),
        ),
      );
    }

    if (_reels.isEmpty) {
      return Scaffold(
        backgroundColor: scaffoldBg,
        appBar: AppBar(
          title: const Text('ريلز الحجوزات'),
          backgroundColor: Colors.transparent,
          foregroundColor: textColor,
          elevation: 0,
        ),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.video_collection_outlined, size: 64, color: bookingGold.withValues(alpha: .6)),
                const SizedBox(height: 10),
                Text(
                  'لا توجد مقاطع ريلز للحجوزات حالياً',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: textColor),
                ),
                const SizedBox(height: 8),
                Text(
                  'ستظهر هنا مقاطع الفيديو الخاصة بالشاليهات والمزارع والقاعات فور نشرها من الملاك.',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 14, color: subTextColor, height: 1.5),
                ),
                const SizedBox(height: 24),
                FilledButton.icon(
                  onPressed: _fetchBookingReels,
                  icon: const Icon(Icons.refresh),
                  label: const Text('إعادة المحاولة'),
                  style: FilledButton.styleFrom(backgroundColor: bookingGold, foregroundColor: bookingNavy),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Scaffold(
      backgroundColor: scaffoldBg,
      body: Stack(
        children: [
          PageView.builder(
            controller: _pageController,
            scrollDirection: Axis.vertical,
            itemCount: _reels.length,
            onPageChanged: (index) {
              setState(() => _currentIndex = index);
              BookingReelRecommendationService.recordCategoryEngagement(_reels[index].category);
            },
            itemBuilder: (context, index) {
              final isCurrent = index == _currentIndex;
              final isNextAdjacent = index == _currentIndex + 1;
              return BookingReelCard(
                key: ValueKey(_reels[index].id),
                reel: _reels[index],
                isActive: isCurrent,
                preload: isNextAdjacent,
                isMuted: _isMuted,
                onToggleMute: _toggleMute,
                loadVenue: _fetchLiveVenue,
                bookingPageBuilder: widget.bookingPageBuilder,
              );
            },
          ),
          // Top Bar Overlay — explicit SafeArea + extra clearance below status bar / dynamic island
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: Padding(
              padding: EdgeInsets.only(
                top: MediaQuery.viewPaddingOf(context).top + 14,
                left: 16,
                right: 16,
                bottom: 8,
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  if (widget.onBack != null)
                    IconButton(
                      onPressed: widget.onBack,
                      icon: const Icon(Icons.close, color: Colors.white),
                      style: IconButton.styleFrom(backgroundColor: Colors.black45),
                    )
                  else
                    const SizedBox.shrink(),
                  IconButton(
                    onPressed: _toggleMute,
                    tooltip: _isMuted ? 'تشغيل الصوت' : 'كتم الصوت',
                    icon: Icon(_isMuted ? Icons.volume_off : Icons.volume_up, color: Colors.white),
                    style: IconButton.styleFrom(backgroundColor: Colors.black45),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Single vertical video card component.
class BookingReelCard extends StatefulWidget {
  final BookingReelItem reel;
  final bool isActive;
  final bool preload;
  final bool isMuted;
  final VoidCallback onToggleMute;
  final Future<({VideoPlayerController controller, File? localFile})> Function(
    String rawPathOrUrl,
    bool Function() isCancelled,
  )? videoLoader;
  final Future<Map<String, dynamic>?> Function(String venueId)? loadVenue;
  final Widget Function(String venueId, Map<String, dynamic> venue)?
      bookingPageBuilder;

  const BookingReelCard({
    super.key,
    required this.reel,
    required this.isActive,
    this.preload = false,
    required this.isMuted,
    required this.onToggleMute,
    this.videoLoader,
    this.loadVenue,
    this.bookingPageBuilder,
  });

  @override
  State<BookingReelCard> createState() => _BookingReelCardState();
}

class _BookingReelCardState extends State<BookingReelCard> with WidgetsBindingObserver {
  VideoPlayerController? _controller;
  File? _localFile;
  int _loadGeneration = 0;
  bool _disposed = false;
  bool _initialized = false;
  bool _hasError = false;
  String _errorMessage = '';
  bool _isPlaying = false;
  bool _isLiked = false;
  bool _isSaved = false;
  bool _isLikeInProgress = false;
  bool _isSaveInProgress = false;
  int _likesCount = 0;
  bool _showHeartAnimation = false;
  bool _venueInvalidated = false;
  bool _openingVenue = false;

  bool get _canShowBookButton =>
      widget.reel.hasLinkedVenue && !_venueInvalidated;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _likesCount = widget.reel.likesCount;
    _checkUserInteractions();
    if (widget.isActive || widget.preload) {
      _initializeVideo();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused || state == AppLifecycleState.inactive) {
      if (_controller != null && _controller!.value.isInitialized && _isPlaying) {
        _controller!.pause();
        if (mounted) setState(() => _isPlaying = false);
      }
    } else if (state == AppLifecycleState.resumed && widget.isActive) {
      if (_controller != null && _controller!.value.isInitialized && !_isPlaying) {
        _controller!.play();
        if (mounted) setState(() => _isPlaying = true);
      }
    }
  }

  void _checkUserInteractions() {
    String? uid;
    try {
      uid = FirebaseAuth.instance.currentUser?.uid;
    } catch (_) {
      return;
    }
    if (uid == null) return;

    // Check like
    FirebaseFirestore.instance
        .collection('booking_reels')
        .doc(widget.reel.id)
        .collection('likes')
        .doc(uid)
        .get()
        .then((doc) {
      if (mounted && doc.exists) setState(() => _isLiked = true);
    }).catchError((_) {});

    // Check save
    FirebaseFirestore.instance
        .collection('users')
        .doc(uid)
        .collection('saved_booking_reels')
        .doc(widget.reel.id)
        .get()
        .then((doc) {
      if (mounted && doc.exists) setState(() => _isSaved = true);
    }).catchError((_) {});
  }

  Future<void> _initializeVideo() async {
    final gen = ++_loadGeneration;
    final previousController = _controller;
    final previousFile = _localFile;
    _controller = null;
    _localFile = null;
    if (previousController != null || previousFile != null) {
      unawaited(BookingVideoResolver.disposeControllerAndFile(
          previousController, previousFile));
    }

    if (mounted) {
      setState(() {
        _hasError = false;
        _errorMessage = '';
        _initialized = false;
        _isPlaying = false;
      });
    }
    try {
      final url = widget.reel.videoUrl.trim();
      if (url.isEmpty) {
        if (mounted && gen == _loadGeneration) {
          setState(() {
            _hasError = true;
            _errorMessage = 'رابط الفيديو غير متوفر';
          });
        }
        return;
      }

      bool isCancelled() => _disposed || !mounted || gen != _loadGeneration;
      final loaded = await (widget.videoLoader != null
          ? widget.videoLoader!(url, isCancelled)
          : BookingVideoResolver.openInitializedController(
              url,
              isCancelled: isCancelled,
            ));

      if (isCancelled()) {
        await BookingVideoResolver.disposeControllerAndFile(
            loaded.controller, loaded.localFile);
        return;
      }

      final controller = loaded.controller;
      _controller = controller;
      _localFile = loaded.localFile;
      await controller.setLooping(true);
      await controller.setVolume(widget.isMuted ? 0 : 1);

      if (isCancelled()) {
        _controller = null;
        _localFile = null;
        await BookingVideoResolver.disposeControllerAndFile(
            controller, loaded.localFile);
        return;
      }

      if (mounted) {
        setState(() {
          _initialized = true;
          _hasError = false;
          _isPlaying = widget.isActive;
        });
        if (widget.isActive) {
          await controller.play();
        }
      }
    } catch (e) {
      if (_disposed || !mounted || gen != _loadGeneration) return;
      setState(() {
        _initialized = false;
        _hasError = true;
        _errorMessage = BookingVideoResolver.describePlaybackError(e);
      });
    }
  }

  @override
  void didUpdateWidget(covariant BookingReelCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.reel.videoUrl != widget.reel.videoUrl ||
        oldWidget.reel.id != widget.reel.id) {
      if (widget.isActive || widget.preload) {
        _initializeVideo();
      }
      return;
    }
    if ((widget.isActive || widget.preload) && _controller == null && !_hasError) {
      _initializeVideo();
      return;
    }
    if (_controller == null || !_controller!.value.isInitialized) return;

    if (widget.isActive && !oldWidget.isActive) {
      _controller!.play();
      setState(() => _isPlaying = true);
    } else if (!widget.isActive && oldWidget.isActive) {
      _controller!.pause();
      setState(() => _isPlaying = false);
    }

    if (widget.isMuted != oldWidget.isMuted) {
      _controller!.setVolume(widget.isMuted ? 0 : 1);
    }
  }

  void _togglePlayPause() {
    if (_controller == null || !_controller!.value.isInitialized) return;
    if (_controller!.value.isPlaying) {
      _controller!.pause();
      setState(() => _isPlaying = false);
    } else {
      _controller!.play();
      setState(() => _isPlaying = true);
    }
  }

  Future<void> _toggleLike() async {
    if (_isLikeInProgress) return;
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('يرجى تسجيل الدخول للإعجاب بالمقطع')),
      );
      return;
    }

    _isLikeInProgress = true;
    final newLiked = !_isLiked;
    setState(() {
      _isLiked = newLiked;
      _likesCount += newLiked ? 1 : -1;
      if (newLiked) _showHeartAnimation = true;
    });

    if (newLiked) {
      Future.delayed(const Duration(milliseconds: 700), () {
        if (mounted) setState(() => _showHeartAnimation = false);
      });
    }

    final likeRef = FirebaseFirestore.instance
        .collection('booking_reels')
        .doc(widget.reel.id)
        .collection('likes')
        .doc(uid);

    final reelRef = FirebaseFirestore.instance.collection('booking_reels').doc(widget.reel.id);

    try {
      if (newLiked) {
        await likeRef.set({'likedAt': FieldValue.serverTimestamp(), 'userId': uid});
        await reelRef.update({'likesCount': FieldValue.increment(1)}).catchError((_) {});
      } else {
        await likeRef.delete();
        await reelRef.update({'likesCount': FieldValue.increment(-1)}).catchError((_) {});
      }
    } catch (_) {
      // Revert if error occurs
      if (mounted) {
        setState(() {
          _isLiked = !newLiked;
          _likesCount += !newLiked ? 1 : -1;
        });
      }
    } finally {
      _isLikeInProgress = false;
    }
  }

  Future<void> _toggleSave() async {
    if (_isSaveInProgress) return;
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('يرجى تسجيل الدخول لحفظ المقطع')),
      );
      return;
    }

    _isSaveInProgress = true;
    final newSaved = !_isSaved;
    setState(() => _isSaved = newSaved);

    final saveRef = FirebaseFirestore.instance
        .collection('users')
        .doc(uid)
        .collection('saved_booking_reels')
        .doc(widget.reel.id);

    try {
      if (newSaved) {
        await saveRef.set({
          'itemType': 'reel',
          'savedAt': FieldValue.serverTimestamp(),
          'reelId': widget.reel.id,
          'venueId': widget.reel.venueId,
          'title': widget.reel.title,
          'venueName': widget.reel.venueName,
          'location': widget.reel.location,
          'videoUrl': widget.reel.videoUrl,
          'thumbnailUrl': widget.reel.thumbnailUrl,
        });
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('تمت إضافة المقطع إلى المحفوظات')),
          );
        }
      } else {
        await saveRef.delete();
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('تمت إزالة المقطع من المحفوظات')),
          );
        }
      }
    } catch (_) {
      if (mounted) setState(() => _isSaved = !newSaved);
    } finally {
      _isSaveInProgress = false;
    }
  }

  void _shareReel() {
    if (_canShowBookButton) {
      final shareUrl =
          'https://aysar93.github.io/aqar-pages/booking/venue/?id=${widget.reel.venueId}';
      Share.share(
        'شاهد هذا المكان المميز في عقارات الأنبار:\n${widget.reel.displayTitle}${widget.reel.location.isNotEmpty ? ' — ${widget.reel.location}' : ''}${widget.reel.price > 0 ? '\nالسعر: ${widget.reel.price} د.ع' : ''}\n\nاحجز الآن عبر الرابط:\n$shareUrl',
        subject: widget.reel.displayTitle,
        sharePositionOrigin: shareOrigin(context),
      );
    } else {
      final desc = widget.reel.description.isNotEmpty
          ? '\n${widget.reel.description}'
          : '';
      Share.share(
        '${widget.reel.displayTitle}$desc\n\nعقارات الأنبار:\nhttps://aysar93.github.io/aqar-pages/',
        subject: widget.reel.displayTitle,
        sharePositionOrigin: shareOrigin(context),
      );
    }
  }

  void _openComments() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => BookingReelCommentsSheet(reelId: widget.reel.id),
    );
  }

  void _openReportDialog() {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('الإبلاغ عن المحتوى'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final r in ['محتوى مضلل أو غير دقيق', 'انتهاك حقوق الملكية', 'محتوى غير لائق', 'مكان غير موجود'])
              ListTile(
                title: Text(r, style: const TextStyle(fontSize: 14)),
                onTap: () async {
                  Navigator.pop(ctx);
                  final uid = FirebaseAuth.instance.currentUser?.uid;
                  if (uid != null) {
                    try {
                      await FirebaseFirestore.instance.collection('booking_reel_reports').add({
                        'reelId': widget.reel.id,
                        'venueId': widget.reel.venueId,
                        'reporterId': uid,
                        'reason': r,
                        'status': 'open',
                        'createdAt': FieldValue.serverTimestamp(),
                      });
                    } catch (_) {}
                    if (mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('شكراً لمساعدتنا، تم إرسال البلاغ للإدارة.')),
                      );
                    }
                  }
                },
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _navigateToBooking() async {
    if (!_canShowBookButton || _openingVenue) return;
    final venueId = widget.reel.venueId.trim();
    if (venueId.isEmpty) return;

    setState(() => _openingVenue = true);
    Map<String, dynamic>? freshVenue;
    try {
      if (widget.loadVenue != null) {
        freshVenue = await widget.loadVenue!(venueId);
      } else {
        final doc = await FirebaseFirestore.instance
            .collection('booking_venues')
            .doc(venueId)
            .get();
        if (doc.exists && doc.data() != null) {
          freshVenue = <String, dynamic>{...doc.data()!, 'id': doc.id};
        }
      }
    } catch (_) {
      freshVenue = null;
    }

    if (!mounted) return;
    setState(() => _openingVenue = false);

    if (freshVenue == null || !isPubliclyEligibleBookingVenue(freshVenue)) {
      setState(() => _venueInvalidated = true);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'عذراً، هذا المكان غير متاح للحجز حالياً.',
            style: TextStyle(fontFamily: 'Cairo'),
          ),
        ),
      );
      return;
    }

    final resolvedVenue = <String, dynamic>{...freshVenue, 'id': venueId};

    if (_controller != null && _controller!.value.isInitialized) {
      _controller!.pause();
      setState(() => _isPlaying = false);
    }

    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) =>
            widget.bookingPageBuilder?.call(venueId, resolvedVenue) ??
            BookingRequestScreen(
              venueId: venueId,
              venue: resolvedVenue,
            ),
      ),
    );

    if (mounted &&
        widget.isActive &&
        _controller != null &&
        _controller!.value.isInitialized) {
      _controller!.play();
      setState(() => _isPlaying = true);
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _loadGeneration++;
    WidgetsBinding.instance.removeObserver(this);
    final controller = _controller;
    final localFile = _localFile;
    _controller = null;
    _localFile = null;
    unawaited(BookingVideoResolver.disposeControllerAndFile(controller, localFile));
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isLandscape =
        MediaQuery.sizeOf(context).width > MediaQuery.sizeOf(context).height;
    final fallbackBg = isDark ? const Color(0xFF131B2E) : const Color(0xFFF1F5F9);
    final fallbackTextColor = isDark ? Colors.white70 : const Color(0xFF64748B);
    final fallbackIconColor = isDark ? Colors.white54 : const Color(0xFF94A3B8);
    final rawRatio = _controller?.value.aspectRatio ?? (9 / 16);
    final safeRatio = (rawRatio.isFinite && rawRatio > 0) ? rawRatio : (9 / 16);
    return GestureDetector(
      onTap: _togglePlayPause,
      onDoubleTap: _toggleLike,
      child: Stack(
        fit: StackFit.expand,
        children: [
          // Video Player or Loading / Error Fallback
          if (_initialized && _controller != null)
            Center(
              child: AspectRatio(
                aspectRatio: safeRatio,
                child: VideoPlayer(_controller!),
              ),
            )
          else if (_hasError)
            Container(
              color: fallbackBg,
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.videocam_off_outlined, color: fallbackIconColor, size: 54),
                      const SizedBox(height: 12),
                      Text(
                        _errorMessage.isNotEmpty ? _errorMessage : 'تعذر تشغيل المقطع',
                        style: TextStyle(color: fallbackTextColor, fontSize: 15),
                      ),
                      const SizedBox(height: 10),
                      OutlinedButton.icon(
                        onPressed: _initializeVideo,
                        icon: const Icon(Icons.refresh, size: 18),
                        label: const Text('إعادة المحاولة'),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: bookingGold,
                          side: const BorderSide(color: bookingGold),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            )
          else
            Container(
              color: fallbackBg,
              child: const Center(
                child: CircularProgressIndicator(color: bookingGold),
              ),
            ),

          // Subtle Dark Gradient Vignette for bottom third only
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            height: 320,
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Colors.transparent,
                      Colors.black.withValues(alpha: .75),
                    ],
                  ),
                ),
              ),
            ),
          ),

          // Animated Play/Pause indicator
          if (!_isPlaying && _initialized)
            Center(
              child: Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: Colors.black45,
                  shape: BoxShape.circle,
                  border: Border.all(color: Colors.white30, width: 2),
                ),
                child: const Icon(Icons.play_arrow, size: 54, color: Colors.white),
              ),
            ),

          // Double Tap Big Heart Animation
          if (_showHeartAnimation)
            const Center(
              child: Icon(Icons.favorite, size: 100, color: Colors.redAccent),
            ),

          // Right Side Action Bar (Likes, Comments, Share, Save, Report)
          Positioned(
            left: 16,
            bottom: isLandscape ? 10 : 40,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // Like Button
                _actionButton(
                  icon: _isLiked ? Icons.favorite : Icons.favorite_border,
                  iconColor: _isLiked ? Colors.redAccent : Colors.white,
                  label: _likesCount > 0 ? '$_likesCount' : '',
                  onTap: _toggleLike,
                  isLandscape: isLandscape,
                ),
                SizedBox(height: isLandscape ? 5 : 10),
                // Comments Button
                _actionButton(
                  icon: Icons.chat_bubble_outline,
                  iconColor: Colors.white,
                  label: widget.reel.commentsCount > 0 ? '${widget.reel.commentsCount}' : '',
                  onTap: _openComments,
                  isLandscape: isLandscape,
                ),
                SizedBox(height: isLandscape ? 5 : 10),
                // Share Button (Clean icon without text label)
                _actionButton(
                  icon: Icons.share_outlined,
                  iconColor: Colors.white,
                  label: '',
                  onTap: _shareReel,
                  isLandscape: isLandscape,
                ),
                SizedBox(height: isLandscape ? 5 : 10),
                // Save / Bookmark (Clean icon without text label)
                _actionButton(
                  icon: _isSaved ? Icons.bookmark : Icons.bookmark_border,
                  iconColor: _isSaved ? bookingGold : Colors.white,
                  label: '',
                  onTap: _toggleSave,
                  isLandscape: isLandscape,
                ),
                SizedBox(height: isLandscape ? 5 : 10),
                // Report (Clean icon without text label)
                _actionButton(
                  icon: Icons.flag_outlined,
                  iconColor: Colors.white70,
                  label: '',
                  onTap: _openReportDialog,
                  isLandscape: isLandscape,
                ),
              ],
            ),
          ),

          // Bottom Left Venue/Ad Information & Conditional «احجز» Button
          Positioned(
            right: 16,
            left: 76,
            bottom: isLandscape ? 12 : 32,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        widget.reel.displayTitle,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                          color: Colors.white,
                          height: 1.3,
                          shadows: [
                            Shadow(color: Colors.black87, blurRadius: 8),
                          ],
                        ),
                      ),
                      if (widget.reel.description.isNotEmpty &&
                          widget.reel.description != widget.reel.displayTitle)
                        Padding(
                          padding: const EdgeInsets.only(top: 3),
                          child: Text(
                            widget.reel.description,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 12.5,
                              color: Colors.white70,
                              height: 1.3,
                              shadows: [
                                Shadow(color: Colors.black87, blurRadius: 6),
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                if (_canShowBookButton) ...[
                  const SizedBox(width: 10),
                  FilledButton.icon(
                    key: ValueKey('booking-reel-book-btn-${widget.reel.id}'),
                    onPressed: _openingVenue ? null : _navigateToBooking,
                    icon: _openingVenue
                        ? const SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: bookingNavy,
                            ),
                          )
                        : const Icon(Icons.calendar_month, size: 15),
                    label: const Text(
                      'احجز',
                      style: TextStyle(
                        fontFamily: 'Cairo',
                        fontSize: 13,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    style: FilledButton.styleFrom(
                      backgroundColor: bookingGold,
                      foregroundColor: bookingNavy,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 14, vertical: 8),
                      minimumSize: const Size(80, 36),
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12)),
                      elevation: 3,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _actionButton({
    required IconData icon,
    required Color iconColor,
    required String label,
    required VoidCallback onTap,
    bool isLandscape = false,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            padding: EdgeInsets.all(isLandscape ? 5 : 7),
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: .45),
              shape: BoxShape.circle,
            ),
            child: Icon(icon, color: iconColor, size: isLandscape ? 18 : 22),
          ),
          if (label.isNotEmpty) ...[
            SizedBox(height: isLandscape ? 1 : 4),
            Text(
              label,
              style: TextStyle(
                color: Colors.white,
                fontSize: isLandscape ? 10 : 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ],
      ),
    );
  }

}

/// Comments Sheet for a booking reel.
class BookingReelCommentsSheet extends StatefulWidget {
  final String reelId;
  final bool admin;
  final Stream<QuerySnapshot<Map<String, dynamic>>>? commentsStream;
  final String? Function()? currentUserId;
  const BookingReelCommentsSheet({
    super.key,
    required this.reelId,
    this.admin = false,
    this.commentsStream,
    this.currentUserId,
  });

  @override
  State<BookingReelCommentsSheet> createState() => _BookingReelCommentsSheetState();
}

class _BookingReelCommentsSheetState extends State<BookingReelCommentsSheet> {
  final TextEditingController _commentController = TextEditingController();
  final FocusNode _commentFocusNode = FocusNode();
  Map<String, String>? _replyingTo;
  bool _submitting = false;

  void _setReply(String commentId, String author) {
    setState(() {
      _replyingTo = {'id': commentId, 'author': author};
    });
    _commentFocusNode.requestFocus();
  }

  void _editComment(DocumentSnapshot<Map<String, dynamic>> doc) {
    final controller = TextEditingController(text: doc.data()?['text'] ?? '');
    showDialog(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          title: const Text('تعديل التعليق', style: TextStyle(fontFamily: 'Cairo', fontWeight: FontWeight.bold, fontSize: 16)),
          content: TextField(
            controller: controller,
            maxLines: 3,
            decoration: const InputDecoration(border: OutlineInputBorder(), hintText: 'اكتب تعديلك هنا...'),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('إلغاء'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: bookingGold, foregroundColor: bookingNavy),
              onPressed: () async {
                final newText = controller.text.trim();
                if (newText.isNotEmpty) {
                  await doc.reference.update({
                    'text': newText,
                    'updatedAt': FieldValue.serverTimestamp(),
                  });
                }
                if (ctx.mounted) Navigator.pop(ctx);
              },
              child: const Text('حفظ التعديل'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _submitComment() async {
    final text = _commentController.text.trim();
    if (text.isEmpty || _submitting) return;

    final user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('يرجى تسجيل الدخول لكتابة تعليق')),
      );
      return;
    }

    setState(() => _submitting = true);
    try {
      String? providerName;
      String? providerPhoto;
      try {
        final userProvider = context.read<UserProvider>();
        if (userProvider.uid == user.uid) {
          providerName = userProvider.name;
          providerPhoto = userProvider.photoUrl;
        }
      } catch (_) {}

      Map<String, dynamic>? userDoc;
      try {
        final snap = await FirebaseFirestore.instance
            .collection('users')
            .doc(user.uid)
            .get();
        userDoc = snap.data();
      } catch (_) {}

      final identity = resolveBookingCommentAuthorIdentity(
        userDoc: userDoc,
        providerName: providerName,
        providerPhoto: providerPhoto,
        authDisplayName: user.displayName,
        authPhotoUrl: user.photoURL,
      );

      final payload = <String, dynamic>{
        'userId': user.uid,
        'userName': identity.userName,
        'userPhoto': identity.userPhoto,
        'text': text,
        'createdAt': FieldValue.serverTimestamp(),
      };
      if (_replyingTo != null) {
        payload['parentId'] = _replyingTo!['id'];
        payload['replyToAuthor'] = _replyingTo!['author'];
      }

      await FirebaseFirestore.instance
          .collection('booking_reels')
          .doc(widget.reelId)
          .collection('comments')
          .add(payload);

      await FirebaseFirestore.instance
          .collection('booking_reels')
          .doc(widget.reelId)
          .update({'commentsCount': FieldValue.increment(1)}).catchError((_) {});

      _commentController.clear();
      _replyingTo = null;
    } catch (_) {}
    if (mounted) setState(() => _submitting = false);
  }

  @override
  void dispose() {
    _commentController.dispose();
    _commentFocusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;

    return Container(
      height: MediaQuery.of(context).size.height * 0.70,
      decoration: BoxDecoration(
        color: dark ? const Color(0xFF1E2638) : Colors.white,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: Column(
        children: [
          // Drag handle & Header
          Container(
            width: 40,
            height: 4,
            margin: const EdgeInsets.symmetric(vertical: 12),
            decoration: BoxDecoration(
              color: Colors.grey.withValues(alpha: .4),
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            child: Row(
              children: [
                const Text(
                  'التعليقات والردود',
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold, fontFamily: 'Cairo'),
                ),
                const Spacer(),
                IconButton(
                  icon: const Icon(Icons.close),
                  onPressed: () => Navigator.pop(context),
                ),
              ],
            ),
          ),
          const Divider(height: 1),

          // Comments List
          Expanded(
            child: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
              stream: widget.commentsStream ??
                  FirebaseFirestore.instance
                      .collection('booking_reels')
                      .doc(widget.reelId)
                      .collection('comments')
                      .orderBy('createdAt', descending: true)
                      .snapshots(),
              builder: (context, snapshot) {
                if (snapshot.hasError) {
                  return const Center(child: Text('تعذر تحميل التعليقات'));
                }
                if (!snapshot.hasData) {
                  return const Center(child: CircularProgressIndicator(color: bookingGold));
                }

                final docs = snapshot.data!.docs;
                if (docs.isEmpty) {
                  return const Center(
                    child: Text('كن أول من يكتب تعليقاً على هذا المكان!'),
                  );
                }

                return ListView.separated(
                  padding: const EdgeInsets.all(16),
                  itemCount: docs.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 12),
                  itemBuilder: (context, index) {
                    final data = docs[index].data();
                    final author =
                        normalizeBookingCommentAuthor(data['userName']);
                    final rawPhoto = (data['userPhoto'] ?? '').toString().trim();
                    final userPhoto =
                        isValidBookingAvatarUrl(rawPhoto) ? rawPhoto : '';
                    final comment = data['text']?.toString() ?? '';
                    final isReply = data['parentId'] != null;
                    final replyToAuthor = data['replyToAuthor']?.toString();
                    String? currentUid;
                    try {
                      currentUid = widget.currentUserId?.call() ?? FirebaseAuth.instance.currentUser?.uid;
                    } catch (_) {}
                    final isAuthor = currentUid != null && currentUid == data['userId'];
                    final canDelete = isAuthor || widget.admin;

                    return Padding(
                      padding: EdgeInsets.only(right: isReply ? 28 : 0),
                      child: Container(
                        padding: isReply ? const EdgeInsets.all(8) : EdgeInsets.zero,
                        decoration: isReply
                            ? BoxDecoration(
                                color: (dark ? Colors.white : Colors.black).withValues(alpha: 0.03),
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(color: (dark ? Colors.white10 : Colors.black12)),
                              )
                            : null,
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            _BookingCommentAvatar(
                              photoUrl: userPhoto,
                              author: author,
                              radius: isReply ? 14 : 18,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Wrap(
                                    spacing: 6,
                                    crossAxisAlignment: WrapCrossAlignment.center,
                                    children: [
                                      Text(author, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13, fontFamily: 'Cairo')),
                                      if (isReply && replyToAuthor != null)
                                        Text(
                                          'رد على @$replyToAuthor',
                                          style: const TextStyle(fontSize: 11, color: bookingGold, fontFamily: 'Cairo', fontWeight: FontWeight.bold),
                                        ),
                                    ],
                                  ),
                                  const SizedBox(height: 2),
                                  Text(comment, style: const TextStyle(fontSize: 13.5, height: 1.4, fontFamily: 'Cairo')),
                                  const SizedBox(height: 4),
                                  // Reply action button
                                  InkWell(
                                    onTap: () => _setReply(docs[index].id, author),
                                    borderRadius: BorderRadius.circular(6),
                                    child: const Padding(
                                      padding: EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Icon(Icons.reply_rounded, size: 14, color: bookingGold),
                                          SizedBox(width: 4),
                                          Text(
                                            'رد',
                                            style: TextStyle(fontSize: 11.5, color: bookingGold, fontWeight: FontWeight.bold, fontFamily: 'Cairo'),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            if (isAuthor)
                              IconButton(
                                icon: const Icon(Icons.edit_outlined, size: 16, color: bookingGold),
                                onPressed: () => _editComment(docs[index]),
                              ),
                            if (canDelete)
                              IconButton(
                                icon: const Icon(Icons.delete_outline, size: 16, color: Colors.redAccent),
                                onPressed: () async {
                                  await docs[index].reference.delete();
                                  try {
                                    await FirebaseFirestore.instance
                                        .collection('booking_reels')
                                        .doc(widget.reelId)
                                        .update({'commentsCount': FieldValue.increment(-1)}).catchError((_) {});
                                  } catch (_) {}
                                },
                              ),
                          ],
                        ),
                      ),
                    );
                  },
                );
              },
            ),
          ),

          // New Comment / Reply Input
          Padding(
            padding: EdgeInsets.fromLTRB(16, 8, 16, MediaQuery.of(context).viewInsets.bottom + 12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (_replyingTo != null)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                    margin: const EdgeInsets.only(bottom: 6),
                    decoration: BoxDecoration(
                      color: bookingGold.withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: bookingGold.withValues(alpha: 0.3)),
                    ),
                    child: Row(
                      children: [
                        const Icon(Icons.reply_rounded, size: 16, color: bookingGold),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            'الرد على ${_replyingTo!['author']}',
                            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: bookingGold, fontFamily: 'Cairo'),
                          ),
                        ),
                        InkWell(
                          onTap: () => setState(() => _replyingTo = null),
                          child: const Icon(Icons.close_rounded, size: 16, color: Colors.grey),
                        ),
                      ],
                    ),
                  ),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _commentController,
                        focusNode: _commentFocusNode,
                        decoration: InputDecoration(
                          hintText: _replyingTo != null ? 'اكتب ردك على ${_replyingTo!['author']}...' : 'اكتب تعليقك...',
                          filled: true,
                          fillColor: dark ? const Color(0xFF131B2E) : const Color(0xFFF0F4F8),
                          contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(24),
                            borderSide: BorderSide.none,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    IconButton.filled(
                      onPressed: _submitting ? null : _submitComment,
                      icon: _submitting
                          ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                          : const Icon(Icons.send),
                      style: IconButton.styleFrom(backgroundColor: bookingGold, foregroundColor: bookingNavy),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _BookingCommentAvatar extends StatelessWidget {
  final String photoUrl;
  final String author;
  final double radius;

  const _BookingCommentAvatar({
    required this.photoUrl,
    required this.author,
    required this.radius,
  });

  Widget _fallback() {
    final initial = author.trim().isNotEmpty ? author.trim()[0] : '';
    return Container(
      width: radius * 2,
      height: radius * 2,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: bookingGold.withValues(alpha: .2),
      ),
      alignment: Alignment.center,
      child: initial.isNotEmpty
          ? Text(
              initial,
              style: TextStyle(
                fontWeight: FontWeight.bold,
                color: bookingGold,
                fontSize: radius <= 14 ? 11 : 13,
              ),
            )
          : Icon(
              Icons.person_rounded,
              color: bookingGold,
              size: radius <= 14 ? 14 : 18,
            ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (photoUrl.isEmpty) return _fallback();
    final dpr = MediaQuery.maybeDevicePixelRatioOf(context) ?? 2.0;
    final cachePx = (radius * 2 * dpr).round().clamp(48, 160);
    return ClipOval(
      child: CachedNetworkImage(
        imageUrl: photoUrl,
        width: radius * 2,
        height: radius * 2,
        memCacheWidth: cachePx,
        fit: BoxFit.cover,
        placeholder: (_, __) => _fallback(),
        errorWidget: (_, __, ___) => _fallback(),
      ),
    );
  }
}

