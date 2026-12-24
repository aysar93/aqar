import 'package:cached_network_image/cached_network_image.dart';
import '../utils/property_default_images.dart';
import '../widgets/media_image.dart';
import '../widgets/property_video_fullscreen_screen.dart';
import '../services/trusted_inbox.dart';
import '../core/data/shared_stream.dart';
import '../moderation/content_policy.dart';
import 'package:provider/provider.dart';
import '../providers/user_provider.dart';
import 'package:aqar/moderation/user_blocks.dart';
import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:carousel_slider/carousel_slider.dart';
import 'package:smooth_page_indicator/smooth_page_indicator.dart';
import 'package:share_plus/share_plus.dart';
import 'package:aqar/services/share_origin.dart';
import 'package:firebase_auth/firebase_auth.dart';
import '../utils/currency.dart';
import 'package:photo_view/photo_view_gallery.dart';
import 'package:photo_view/photo_view.dart';
import '../models/property_model.dart';
import '../services/favorites_service.dart';
import '../services/push_migration.dart';
import '../core/data/document_read_cache.dart';

import '../features/property_map/models/property_location.dart';
import '../features/property_map/screens/property_location_screen.dart';
import 'publisher_properties_screen.dart';
import '../core/design/aqar_sizes.dart';
import '../core/design/aqar_text.dart';
import '../office/screens/office_profile_screen.dart';
import '../features/property_card/property_card_data.dart';
import '../features/property_card/property_card_preview_screen.dart';
import 'dart:async';
import 'package:video_player/video_player.dart';
import '../reports/report_dialog.dart';
import '../chat/chat_screen.dart';

class PropertyDetails extends StatefulWidget {
  final PropertyModel? property;
  final String imageUrl;
  final String title;
  final String location;
  final String price;
  final bool negotiable;
  final int rooms;
  final int bathrooms;

  final int area;
  final double? frontage;
  final double? depth;
  final int? floors;
  final int? apartmentFloor;
  final int? unitsCount;
  final int livingRooms;
  final int parking;

  final String description;
  final String ownerPhone;
  final String ownerWhatsapp;
  final String publisherPhone;
  final String publisherWhatsapp;
  final String publisherUid;
  final String publisherName;
  final String publisherEmail;
  final List<dynamic> images;
  final List<dynamic> features;
  final String documentType;
  final String furnitureStatus;
  final String propertyType;
  final String adType;

  final String city;
  final String areaName;
  final String landmark;

  final double latitude;
  final double longitude;

  final bool isVerified;
  final bool isFeatured;

  final String availabilityStatus;

  final int views;

  final Timestamp? createdAt;

  final int buildYear;
  final int propertyNumber;
  final String? docId;
  final bool isFavorite;
  final String? videoUrl;
  final String? videoThumbnailUrl;

  const PropertyDetails({
    super.key,
    this.property,
    required this.imageUrl,
    required this.title,
    required this.location,
    required this.price,
    this.negotiable = false,
    required this.rooms,
    required this.bathrooms,
    required this.area,
    this.frontage,
    this.depth,
    this.floors,
    this.apartmentFloor,
    this.unitsCount,
    required this.livingRooms,
    required this.parking,
    required this.description,
    required this.ownerPhone,
    required this.ownerWhatsapp,
    required this.publisherUid,
    required this.publisherName,
    required this.publisherEmail,
    required this.publisherPhone,
    required this.publisherWhatsapp,
    required this.images,
    required this.features,
    required this.documentType,
    required this.furnitureStatus,
    required this.propertyType,
    required this.adType,
    required this.city,
    required this.areaName,
    required this.landmark,
    required this.latitude,
    required this.longitude,
    required this.isVerified,
    required this.isFeatured,
    required this.availabilityStatus,
    required this.views,
    required this.createdAt,
    required this.buildYear,
    required this.propertyNumber,
    this.docId,
    this.isFavorite = false,
    this.videoUrl,
    this.videoThumbnailUrl,
  });

  @override
  State<PropertyDetails> createState() => _PropertyDetailsState();
}

class _PropertyMediaSlide {
  final bool isVideo;
  final String url;
  final String? thumbnailUrl;
  final int photoIndex;

  const _PropertyMediaSlide.photo({required this.url, required this.photoIndex})
      : isVideo = false,
        thumbnailUrl = null;

  const _PropertyMediaSlide.video({required this.url, this.thumbnailUrl})
      : isVideo = true,
        photoIndex = -1;
}

class PropertyGalleryVideoItem extends StatefulWidget {
  final String videoUrl;
  final String? thumbnailUrl;
  final bool isCurrentSlide;

  const PropertyGalleryVideoItem({
    super.key,
    required this.videoUrl,
    this.thumbnailUrl,
    required this.isCurrentSlide,
  });

  @override
  State<PropertyGalleryVideoItem> createState() =>
      _PropertyGalleryVideoItemState();
}

class _PropertyGalleryVideoItemState extends State<PropertyGalleryVideoItem>
    with WidgetsBindingObserver {
  VideoPlayerController? _controller;
  int _initGen = 0;
  bool _isInitializing = false;
  bool _isInitialized = false;
  bool _hasError = false;
  bool _showControls = true;
  Timer? _hideControlsTimer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (widget.isCurrentSlide) {
      _initController();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive ||
        state == AppLifecycleState.detached) {
      if (_controller?.value.isPlaying ?? false) {
        _controller?.pause();
        if (mounted) {
          setState(() => _showControls = true);
        }
      }
    }
  }

  void _disposeVideoController() {
    _initGen++;
    _isInitializing = false;
    _hideControlsTimer?.cancel();
    final old = _controller;
    _controller = null;
    old?.dispose();
  }

  Future<void> _initController() async {
    if (_isInitializing || _isInitialized) return;
    final old = _controller;
    _controller = null;
    old?.dispose();
    final gen = ++_initGen;
    _isInitializing = true;
    if (mounted && _hasError) {
      setState(() {
        _hasError = false;
      });
    } else {
      _hasError = false;
    }
    VideoPlayerController? controller;
    try {
      final uri = Uri.parse(widget.videoUrl);
      controller = VideoPlayerController.networkUrl(uri);
      await controller.initialize();
      if (!mounted || gen != _initGen) {
        await controller.dispose();
        return;
      }
      await controller.setLooping(true);
      if (!mounted || gen != _initGen) {
        await controller.dispose();
        return;
      }
      _controller = controller;
      _isInitializing = false;
      setState(() {
        _isInitialized = true;
        _hasError = false;
      });
    } catch (e) {
      debugPrint('Error initializing property gallery video: $e');
      await controller?.dispose();
      if (mounted && gen == _initGen) {
        setState(() {
          _controller = null;
          _isInitializing = false;
          _isInitialized = false;
          _hasError = true;
        });
      }
    }
  }

  @override
  void didUpdateWidget(PropertyGalleryVideoItem oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.videoUrl != widget.videoUrl) {
      _disposeVideoController();
      _isInitialized = false;
      _hasError = false;
      if (widget.isCurrentSlide) {
        _initController();
      }
      return;
    }
    if (!widget.isCurrentSlide && (_controller?.value.isPlaying ?? false)) {
      _controller?.pause();
      if (mounted) setState(() {});
    } else if (widget.isCurrentSlide &&
        _controller == null &&
        !_isInitializing &&
        !_hasError) {
      _initController();
    }
  }

  void _togglePlayPause() {
    if (_controller == null || !_isInitialized) return;
    setState(() {
      if (_controller!.value.isPlaying) {
        _controller!.pause();
        _showControls = true;
        _hideControlsTimer?.cancel();
      } else {
        _controller!.play();
        _showControls = true;
        _startHideControlsTimer();
      }
    });
  }

  void _startHideControlsTimer() {
    _hideControlsTimer?.cancel();
    _hideControlsTimer = Timer(const Duration(seconds: 3), () {
      if (mounted && (_controller?.value.isPlaying ?? false)) {
        setState(() {
          _showControls = false;
        });
      }
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _disposeVideoController();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {
        if (_controller != null && _isInitialized) {
          if (_controller!.value.isPlaying) {
            if (_showControls) {
              _togglePlayPause();
            } else {
              setState(() {
                _showControls = true;
              });
              _startHideControlsTimer();
            }
          } else {
            _togglePlayPause();
          }
        } else if (_hasError) {
          _initController();
        }
      },
      child: Container(
        color: Colors.black,
        width: double.infinity,
        height: double.infinity,
        child: Stack(
          alignment: Alignment.center,
          children: [
            if (_isInitialized && _controller != null)
              Center(
                child: AspectRatio(
                  aspectRatio: _controller!.value.aspectRatio,
                  child: VideoPlayer(_controller!),
                ),
              )
            else if (widget.thumbnailUrl != null &&
                widget.thumbnailUrl!.isNotEmpty)
              widget.thumbnailUrl!.startsWith('assets/')
                  ? Image.asset(
                      widget.thumbnailUrl!,
                      width: double.infinity,
                      fit: BoxFit.cover,
                    )
                  : MediaImage(
                      widget.thumbnailUrl!,
                      width: double.infinity,
                      fit: BoxFit.cover,
                    )
            else
              Container(color: Colors.black),
            if (!_isInitialized && !_hasError)
              const Center(
                child: CircularProgressIndicator(
                  color: Color(0xffC5A16B),
                  strokeWidth: 2.5,
                ),
              ),
            if (_hasError)
              Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.error_outline_rounded,
                      color: Colors.white70,
                      size: 40,
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'تعذر تحميل الفيديو',
                      style: TextStyle(color: Colors.white70, fontSize: 13),
                    ),
                    const SizedBox(height: 8),
                    ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xffC5A16B),
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 6,
                        ),
                      ),
                      onPressed: _initController,
                      icon: const Icon(Icons.refresh, size: 16),
                      label: const Text(
                        'إعادة المحاولة',
                        style: TextStyle(fontSize: 12),
                      ),
                    ),
                  ],
                ),
              ),
            if (_isInitialized &&
                _controller != null &&
                (_showControls || !_controller!.value.isPlaying))
              Container(
                width: 60,
                height: 60,
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.55),
                  shape: BoxShape.circle,
                  border: Border.all(color: Colors.white30, width: 1.5),
                ),
                child: Icon(
                  _controller!.value.isPlaying
                      ? Icons.pause_rounded
                      : Icons.play_arrow_rounded,
                  color: Colors.white,
                  size: 36,
                ),
              ),
            Positioned(
              top: 20,
              left: 20,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.black54,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: Colors.white24, width: 0.5),
                    ),
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.videocam_rounded,
                          color: Color(0xffC5A16B),
                          size: 14,
                        ),
                        SizedBox(width: 4),
                        Text(
                          'فيديو',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 11,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Material(
                    color: Colors.black54,
                    borderRadius: BorderRadius.circular(20),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(20),
                      onTap: () async {
                        if (_controller?.value.isPlaying ?? false) {
                          await _controller?.pause();
                        }
                        if (!mounted) return;
                        await openPropertyVideoFullScreen(
                          context,
                          videoUrl: widget.videoUrl,
                        );
                        if (mounted) setState(() => _showControls = true);
                      },
                      child: const Padding(
                        padding: EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 5,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.fullscreen_rounded,
                              color: Colors.white,
                              size: 16,
                            ),
                            SizedBox(width: 4),
                            Text(
                              'مشاهدة كاملة',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 11.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PropertyDetailsState extends State<PropertyDetails> {
  late bool favorite;
  StreamSubscription<bool>? _favoriteSubscription;

  // بيانات الناشر
  Map<String, dynamic>? publisherData;
  bool publisherLoading = true;

  // بيانات جهة التواصل مع الإعلان (مكتب أو ناشر شخصي)
  bool contactLoading = true;
  bool isOfficeProperty = false;
  String contactName = '';
  String contactPhone = '';
  String contactWhatsapp = '';
  String contactLogo = '';
  String? contactOfficeId;

  final ValueNotifier<int> _activeImageNotifier = ValueNotifier<int>(0);
  int _commentsLimit = 30;
  bool expandedDescription = false;
  int currentViews = 0;

  late Stream<QuerySnapshot<Map<String, dynamic>>> _comments;
  late final Stream<DocumentSnapshot<Map<String, dynamic>>> _liveProperty;
  final _replies = <String, Stream<QuerySnapshot<Map<String, dynamic>>>>{};
  Stream<QuerySnapshot<Map<String, dynamic>>> _repliesFor(String id) =>
      _replies.putIfAbsent(
          id,
          () => FirebaseFirestore.instance
              .collection('properties')
              .doc(widget.docId)
              .collection('comments')
              .doc(id)
              .collection('replies')
              .orderBy('createdAt', descending: true)
              .limit(30)
              .safeSnapshots());

  Stream<QuerySnapshot<Map<String, dynamic>>> _buildCommentsStream() =>
      SharedStream(FirebaseFirestore.instance
              .collection('properties')
              .doc(widget.docId)
              .collection('comments')
              .orderBy('createdAt', descending: true)
              .limit(_commentsLimit)
              .safeSnapshots())
          .stream;
  bool showComments = false;
  bool allowComments = true;
  StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>?
      _commentsSettingsSubscription;

  final TextEditingController commentController = TextEditingController();

  String? replyingToCommentId;

  final TextEditingController replyController = TextEditingController();

  final CarouselSliderController carouselController =
      CarouselSliderController();

  final Map<String, bool> expandedReplies = {};
  bool isRepliesExpanded(String commentId) {
    return expandedReplies[commentId] ?? false;
  }

  @override
  void initState() {
    super.initState();

    _comments = _buildCommentsStream();
    _liveProperty = (widget.docId?.isNotEmpty ?? false)
        ? SharedStream(FirebaseFirestore.instance
                .collection('properties')
                .doc(widget.docId)
                .snapshots())
            .stream
        : const Stream.empty();
    favorite = false;
    currentViews = widget.views;

    if (widget.docId?.isNotEmpty ?? false) {
      _favoriteSubscription =
          FavoritesService.favoriteStream(widget.docId!).listen((value) {
        if (mounted) setState(() => favorite = value);
      }, onError: (Object error) => debugPrint('Favorite state: $error'));
    }
    increaseViews();
    _loadPublisherData();
    _loadContactData();
    _commentsSettingsSubscription = FirebaseFirestore.instance
        .collection("settings")
        .doc("app_settings")
        .snapshots()
        .listen((doc) {
      if (!mounted) return;

      setState(() {
        allowComments = doc.data()?["allowComments"] ?? true;

        if (!allowComments) {
          replyingToCommentId = null;
        }
      });
    });
  }

  @override
  void dispose() {
    _favoriteSubscription?.cancel();
    _activeImageNotifier.dispose();
    commentController.dispose();
    replyController.dispose();
    _commentsSettingsSubscription?.cancel();
    super.dispose();
  }

  // جلب بيانات ناشر الإعلان من مجموعة users
  Future<void> _loadPublisherData() async {
    final String uid = widget.publisherUid.trim();

    // في حال لم يكن للإعلان ناشر مسجل
    if (uid.isEmpty) {
      if (!mounted) return;

      setState(() {
        publisherData = null;
        publisherLoading = false;
      });

      return;
    }

    try {
      final doc =
          await FirebaseFirestore.instance.collection('users').doc(uid).get();

      if (!mounted) return;

      setState(() {
        publisherData = doc.exists ? doc.data() : null;
        publisherLoading = false;
      });
    } catch (e) {
      debugPrint("LOAD PUBLISHER ERROR: $e");

      if (!mounted) return;

      setState(() {
        publisherData = null;
        publisherLoading = false;
      });
    }
  }

  Future<void> _loadContactData() async {
    try {
      Map<String, dynamic> propertyData = {};

      if (widget.docId != null && widget.docId!.trim().isNotEmpty) {
        final propertyDoc = await FirebaseFirestore.instance
            .collection('properties')
            .doc(widget.docId)
            .get();
        propertyData = propertyDoc.data() ?? {};
      }

      final officeId = (propertyData['officeId'] ?? '').toString().trim();
      final officeFlag = propertyData['isOfficeProperty'] == true;
      final officeName = (propertyData['officeName'] ?? '').toString().trim();
      final officePhone = (propertyData['officePhone'] ?? '').toString().trim();
      final officeWhatsapp =
          (propertyData['officeWhatsapp'] ?? '').toString().trim();
      final officeLogo =
          (propertyData['officeLogo'] ?? propertyData['officeLogoUrl'] ?? '')
              .toString()
              .trim();

      Map<String, dynamic> officeData = {};
      if (officeId.isNotEmpty) {
        final officeDoc = await FirebaseFirestore.instance
            .collection('offices')
            .doc(officeId)
            .get();
        officeData = officeDoc.data() ?? {};
      }

      final resolvedIsOffice =
          officeFlag || officeId.isNotEmpty || officeName.isNotEmpty;

      final resolvedName = resolvedIsOffice
          ? ((officeData['name'] ?? officeData['officeName'] ?? officeName)
              .toString()
              .trim())
          : widget.publisherName.trim().isNotEmpty
              ? widget.publisherName.trim()
              : (publisherData?['name'] ?? 'صاحب العقار').toString().trim();

      final resolvedPhone = resolvedIsOffice
          ? ((officeData['phone'] ?? officeData['phoneNumber'] ?? officePhone)
              .toString()
              .trim())
          : (widget.ownerPhone.trim().isNotEmpty
              ? widget.ownerPhone.trim()
              : widget.publisherPhone.trim());

      final resolvedWhatsapp = resolvedIsOffice
          ? ((officeData['whatsapp'] ??
                  officeData['whatsappNumber'] ??
                  officeWhatsapp)
              .toString()
              .trim())
          : (widget.ownerWhatsapp.trim().isNotEmpty
              ? widget.ownerWhatsapp.trim()
              : widget.publisherWhatsapp.trim());

      final resolvedLogo = resolvedIsOffice
          ? ((officeData['logoUrl'] ?? officeData['logo'] ?? officeLogo)
              .toString()
              .trim())
          : (publisherData?['photoUrl'] ?? '').toString().trim();

      if (!mounted) return;

      setState(() {
        isOfficeProperty = resolvedIsOffice;
        contactOfficeId = officeId.isEmpty ? null : officeId;
        contactName = resolvedName.isEmpty
            ? (resolvedIsOffice ? 'المكتب العقاري' : 'صاحب العقار')
            : resolvedName;
        contactPhone = resolvedPhone;
        contactWhatsapp = resolvedWhatsapp;
        contactLogo = resolvedLogo;
        contactLoading = false;
      });
    } catch (e) {
      debugPrint('LOAD CONTACT ERROR: $e');

      if (!mounted) return;

      setState(() {
        isOfficeProperty = false;
        contactName = widget.publisherName.trim().isNotEmpty
            ? widget.publisherName.trim()
            : 'صاحب العقار';
        contactPhone = widget.ownerPhone.trim().isNotEmpty
            ? widget.ownerPhone.trim()
            : widget.publisherPhone.trim();
        contactWhatsapp = widget.ownerWhatsapp.trim().isNotEmpty
            ? widget.ownerWhatsapp.trim()
            : widget.publisherWhatsapp.trim();
        contactLogo = (publisherData?['photoUrl'] ?? '').toString().trim();
        contactLoading = false;
      });
    }
  }

  String _contactPhoneForCall() {
    return contactPhone.trim();
  }

  Future<void> callContact() async {
    final phone = _contactPhoneForCall();
    if (phone.isEmpty) return;
    await callNumber(phone);
  }

  Future<void> whatsappContact() async {
    final phone = contactWhatsapp.trim().isNotEmpty
        ? contactWhatsapp.trim()
        : contactPhone.trim();
    if (phone.isEmpty) return;
    await openWhatsapp(phone);
  }

  String _publisherJoinDate() {
    final value = publisherData?['createdAt'];

    if (value is! Timestamp) {
      return '';
    }

    final date = value.toDate();

    const months = [
      'يناير',
      'فبراير',
      'مارس',
      'أبريل',
      'مايو',
      'يونيو',
      'يوليو',
      'أغسطس',
      'سبتمبر',
      'أكتوبر',
      'نوفمبر',
      'ديسمبر',
    ];

    return 'عضو منذ ${months[date.month - 1]} ${date.year}';
  }

  Widget _buildPublisherCard() {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    const gold = Color(0xffC5A16B);
    final cardColor = isDark ? const Color(0xff1E293B) : Colors.white;

    // أثناء تحميل بيانات الناشر
    if (publisherLoading) {
      return Container(
        width: double.infinity,
        height: 96,
        decoration: BoxDecoration(
          color: cardColor,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: gold.withValues(alpha: .25)),
        ),
        child: const Center(
          child: CircularProgressIndicator(color: gold, strokeWidth: 2.5),
        ),
      );
    }

    final data = publisherData;

    // =====================================================
    // تحديد بيانات الناشر حسب نوع العقار
    // =====================================================

    final bool isOffice = isOfficeProperty;

    // إذا كان العقار تابعًا لمكتب:
    // نستخدم اسم المكتب وصورته التي تم تحميلها في contactName/contactLogo.
    //
    // إذا كان العقار تابعًا لمستخدم عادي:
    // نستخدم بيانات حساب المستخدم publisherData،
    // ثم نرجع إلى البيانات المحفوظة داخل الإعلان عند الحاجة.

    final String name = isOffice
        ? (contactName.trim().isNotEmpty ? contactName.trim() : 'مكتب عقاري')
        : ((data?['name'] ?? '').toString().trim().isNotEmpty
            ? (data?['name'] ?? '').toString().trim()
            : (widget.publisherName.trim().isNotEmpty
                ? widget.publisherName.trim()
                : 'ناشر العقار'));

    final String photoUrl = isOffice
        ? contactLogo.trim()
        : ((data?['photoUrl'] ?? '').toString().trim().isNotEmpty
            ? (data?['photoUrl'] ?? '').toString().trim()
            : (data?['photo'] ?? '').toString().trim());

    final bool verified = data?['isVerified'] == true;

    final String accountLabel = isOffice ? 'مكتب عقاري' : 'ناشر العقار';

    final String joinDate = _publisherJoinDate();

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
        decoration: BoxDecoration(
          color: cardColor,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: gold.withValues(alpha: .28)),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: isDark ? .12 : .05),
              blurRadius: 14,
              offset: const Offset(0, 5),
            ),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                // صورة الناشر
                Container(
                  width: 62,
                  height: 62,
                  padding: const EdgeInsets.all(2),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(color: gold, width: 1.5),
                  ),
                  child: CircleAvatar(
                    backgroundColor: isDark
                        ? const Color(0xff0F172A)
                        : const Color(0xFFF1F5F9),
                    backgroundImage: photoUrl.isNotEmpty
                        ? CachedNetworkImageProvider(photoUrl)
                        : null,
                    child: photoUrl.isEmpty
                        ? Icon(
                            isOffice
                                ? Icons.business_rounded
                                : Icons.person_rounded,
                            color: gold,
                            size: 32,
                          )
                        : null,
                  ),
                ),

                const SizedBox(width: 14),

                // الاسم ونوع الحساب
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: isDark
                                    ? Colors.white
                                    : const Color(0xFF0F172A),
                                fontSize:
                                    MediaQuery.of(context).size.width < 380
                                        ? 14
                                        : 16,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                          if (verified) ...[
                            const SizedBox(width: 6),
                            const Icon(
                              Icons.verified_rounded,
                              color: gold,
                              size: 19,
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          Icon(
                            isOffice
                                ? Icons.business_center_rounded
                                : Icons.campaign_rounded,
                            size: 15,
                            color: isDark
                                ? Colors.white54
                                : const Color(0xFF64748B),
                          ),
                          const SizedBox(width: 5),
                          Flexible(
                            child: Text(
                              joinDate.isNotEmpty
                                  ? '$accountLabel  •  $joinDate'
                                  : accountLabel,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: isDark
                                    ? Colors.white60
                                    : const Color(0xFF64748B),
                                fontSize:
                                    MediaQuery.of(context).size.width < 380
                                        ? 9
                                        : 11,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),

            const SizedBox(height: 12),

            // زر مستقل حتى يبقى اسم الناشر ظاهرًا بعرض البطاقة الكامل
            SizedBox(
              width: double.infinity,
              child: TextButton(
                style: TextButton.styleFrom(
                  foregroundColor: gold,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 9,
                  ),
                  minimumSize: const Size(0, 40),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                    side: BorderSide(color: gold.withValues(alpha: .28)),
                  ),
                  backgroundColor: gold.withValues(alpha: .10),
                ),
                onPressed: () {
                  // إذا كان العقار تابعًا لمكتب
                  if (isOfficeProperty &&
                      contactOfficeId != null &&
                      contactOfficeId!.trim().isNotEmpty) {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => OfficeProfileScreen(
                          officeId: contactOfficeId!.trim(),
                        ),
                      ),
                    );

                    return;
                  }

                  // إذا كان العقار تابعًا لمستخدم عادي
                  if (widget.publisherUid.trim().isEmpty) {
                    return;
                  }

                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => PublisherPropertiesScreen(
                        publisherUid: widget.publisherUid.trim(),
                        publisherName: name,
                        publisherPhotoUrl: photoUrl,
                        isVerified: verified,
                      ),
                    ),
                  );
                },
                child: Text(
                  isOffice ? 'عرض عقارات المكتب' : 'عرض عقارات الناشر',
                  maxLines: 1,
                  textAlign: TextAlign.center,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ),

            const SizedBox(height: 14),

            Container(
              height: 1,
              color: isDark
                  ? Colors.white.withValues(alpha: .07)
                  : const Color(0xFFE2E8F0),
            ),

            const SizedBox(height: 14),

            // =================================================
            // أزرار التواصل - تظهر لجميع المستخدمين
            // =================================================
            Row(
              children: [
                // زر الاتصال
                Expanded(
                  child: SizedBox(
                    height: 46,
                    child: OutlinedButton.icon(
                      onPressed: contactPhone.trim().isEmpty
                          ? null
                          : () {
                              callContact();
                            },
                      icon: const Icon(Icons.phone_rounded, size: 19),
                      label: const Text(
                        'اتصال',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 14,
                        ),
                      ),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: gold,
                        disabledForegroundColor:
                            isDark ? Colors.white24 : const Color(0xFF94A3B8),
                        side: BorderSide(
                          color: contactPhone.trim().isNotEmpty
                              ? gold.withValues(alpha: .45)
                              : (isDark
                                  ? Colors.white12
                                  : const Color(0xFFE2E8F0)),
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(13),
                        ),
                      ),
                    ),
                  ),
                ),

                const SizedBox(width: 10),

                // زر واتساب
                Expanded(
                  child: SizedBox(
                    height: 46,
                    child: ElevatedButton.icon(
                      onPressed: contactWhatsapp.trim().isEmpty
                          ? null
                          : () {
                              openWhatsapp(contactWhatsapp);
                            },
                      icon: const Icon(Icons.chat_rounded, size: 19),
                      label: const Text(
                        'واتساب',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 14,
                        ),
                      ),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: gold,
                        foregroundColor: Colors.black,
                        disabledBackgroundColor:
                            isDark ? Colors.white10 : const Color(0xFFF1F5F9),
                        disabledForegroundColor:
                            isDark ? Colors.white24 : const Color(0xFF94A3B8),
                        elevation: 0,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(13),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
            SizedBox(
                width: double.infinity,
                child: TextButton(
                  onPressed: () {
                    if (FirebaseAuth.instance.currentUser == null) {
                      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                          content:
                              Text('سجّل الدخول للاستفسار عن هذا العقار')));
                      return;
                    }
                    final id = widget.docId ?? widget.property?.id;
                    if (id == null || id.isEmpty) return;
                    Navigator.push(
                        context,
                        MaterialPageRoute(
                            builder: (_) => ChatScreen(initialProperty: {
                                  'id': id,
                                  'title': widget.title,
                                  'imageUrl': widget.imageUrl,
                                  'price': widget.property?.price ??
                                      num.tryParse(
                                          widget.price.replaceAll(',', '')) ??
                                      0,
                                  'location': widget.location,
                                  'adType': widget.adType,
                                  'number': widget.propertyNumber,
                                })));
                  },
                  style: TextButton.styleFrom(
                      foregroundColor:
                          isDark ? Colors.white : const Color(0xFF0F172A),
                      padding: const EdgeInsets.symmetric(vertical: 12)),
                  child: const Text('استفسر عن هذا العقار مع الإدارة'),
                )),
            const SizedBox(height: 10),
          ],
        ),
      ),
    );
  }

  Future<void> loadFavorite() async {
    final user = FirebaseAuth.instance.currentUser;

    // الضيف لا يملك مفضلة
    if (user == null) {
      if (mounted) {
        setState(() {
          favorite = false;
        });
      }
      return;
    }

    if (widget.docId == null || widget.docId!.isEmpty) return;

    try {
      final isFav = await FavoritesService.isFavorite(widget.docId!);

      if (mounted) {
        setState(() {
          favorite = isFav;
        });
      }
    } catch (e) {
      debugPrint("LOAD FAVORITE ERROR: $e");

      if (mounted) {
        setState(() {
          favorite = false;
        });
      }
    }
  }

  Future<void> toggleFavorite() async {
    final user = FirebaseAuth.instance.currentUser;

    // الضيف
    if (user == null) {
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            "يجب تسجيل الدخول لإضافة العقار إلى المفضلة",
            textAlign: TextAlign.right,
          ),
          backgroundColor: Color(0xff1E293B),
        ),
      );

      return;
    }

    if (widget.docId == null || widget.docId!.isEmpty) return;

    try {
      await FavoritesService.toggleFavorite(widget.docId!);
    } catch (e) {
      debugPrint("TOGGLE FAVORITE ERROR: $e");
    }
  }

  void openGallery(int initialIndex) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => _PropertyPhotoGalleryScreen(
          images: widget.images,
          imageUrl: widget.imageUrl,
          propertyType: widget.propertyType,
          initialIndex: initialIndex,
        ),
      ),
    );
  }

  Future<void> increaseViews() async {
    final docId = widget.docId?.trim();

    if (docId == null || docId.isEmpty) {
      debugPrint('INCREASE VIEWS: docId is empty');
      return;
    }

    try {
      final propertyRef =
          FirebaseFirestore.instance.collection('properties').doc(docId);

      await propertyRef.update({'views': FieldValue.increment(1)});

      if (mounted) {
        setState(() {
          currentViews++;
        });
      }

      debugPrint('INCREASE VIEWS: success for $docId');
    } catch (e) {
      debugPrint('INCREASE VIEWS ERROR: $e');
    }
  }

  Future<void> callNumber(String phone) async {
    final cleanedPhone = phone.replaceAll(RegExp(r'[^0-9+]'), '');

    if (cleanedPhone.isEmpty) return;

    await launchUrl(
      Uri.parse('tel:$cleanedPhone'),
      mode: LaunchMode.externalApplication,
    );
  }

  Future<void> openWhatsapp(String phone) async {
    String cleanedPhone = phone.replaceAll(RegExp(r'[^0-9]'), '');

    if (cleanedPhone.isEmpty) return;

    // 078xxxxxxxx -> 96478xxxxxxxx
    if (cleanedPhone.startsWith('0')) {
      cleanedPhone = '964${cleanedPhone.substring(1)}';
    }

    final message = Uri.encodeComponent(
      'مرحباً، أريد الاستفسار عن العقار: ${widget.title}\n'
      'رقم الإعلان: ${widget.propertyNumber}',
    );

    final url = Uri.parse('https://wa.me/$cleanedPhone?text=$message');

    await launchUrl(url, mode: LaunchMode.externalApplication);
  }

  Future<void> shareProperty() async {
    final name = contactName.trim().isNotEmpty
        ? contactName.trim()
        : (widget.publisherName.trim().isNotEmpty
            ? widget.publisherName.trim()
            : 'صاحب العقار');
    final phone = contactPhone.trim().isNotEmpty
        ? contactPhone.trim()
        : (widget.ownerPhone.trim().isNotEmpty
            ? widget.ownerPhone.trim()
            : widget.publisherPhone.trim());

    await Share.share('''
🏡 ${widget.title}

📍 الموقع: ${widget.location}

💰 السعر: ${iqd(widget.price)}

🛏 عدد الغرف: ${widget.rooms}
🚿 عدد الحمامات: ${widget.bathrooms}

📞 للاستفسار:
$phone

${isOfficeProperty ? '🏢 المكتب: ' : '👤 الناشر: '}$name
''', sharePositionOrigin: shareOrigin(context));
  }

  void openPropertyCard() {
    final propertyId = widget.docId?.trim() ?? '';
    if (propertyId.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
            content: Text('لا يمكن إنشاء البطاقة لأن معرف العقار غير متوفر.')),
      );
      return;
    }

    // بناء قائمة الصور: الصورة الرئيسية أولاً ثم باقي الصور
    final allImages = <String>[];
    final mainImg = widget.images.isNotEmpty
        ? widget.images.first.toString()
        : widget.imageUrl;
    if (mainImg.isNotEmpty) allImages.add(mainImg);
    for (int i = 1; i < widget.images.length; i++) {
      final url = widget.images[i].toString();
      if (url.isNotEmpty && !allImages.contains(url)) allImages.add(url);
    }

    // السعر الرقمي
    final priceNum = double.tryParse(
          widget.price.replaceAll(RegExp(r'[^0-9.]'), ''),
        ) ??
        0;

    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => PropertyCardPreviewScreen(
          data: PropertyCardData(
            id: propertyId,
            number: widget.propertyNumber,
            title: widget.title,
            imageUrl: mainImg,
            images: allImages,
            propertyType: widget.propertyType,
            adType: widget.adType,
            price: priceNum,
            negotiable: widget.negotiable,
            location: widget.location,
            city: widget.city,
            areaName: widget.areaName,
            landmark: widget.landmark,
            rooms: widget.rooms,
            bathrooms: widget.bathrooms,
            livingRooms: widget.livingRooms,
            parking: widget.parking,
            area: widget.area,
            frontage: widget.frontage,
            depth: widget.depth,
            floors: widget.floors,
            apartmentFloor: widget.apartmentFloor,
            unitsCount: widget.unitsCount,
            buildYear: widget.buildYear,
            documentType: widget.documentType,
            furnitureStatus: widget.furnitureStatus,
            availabilityStatus: widget.availabilityStatus,
            features: widget.features,
            description: widget.description,
            contactName:
                contactName.isEmpty ? widget.publisherName : contactName,
            contactPhone: contactPhone,
            contactWhatsapp: contactWhatsapp.trim().isNotEmpty
                ? contactWhatsapp.trim()
                : contactPhone.trim(),
            isOffice: isOfficeProperty,
            isVerified: widget.isVerified,
            isFeatured: widget.isFeatured,
            cardDate: DateTime.now(),
          ),
        ),
      ),
    );
  }

  Widget infoTile(IconData icon, String title, String value) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
          child: Row(
            textDirection: TextDirection.rtl,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Icon(icon, color: const Color(0xffC5A16B), size: 21),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  title,
                  textAlign: TextAlign.right,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: isDark ? Colors.white70 : const Color(0xFF64748B),
                    fontSize: AqarText.detailsLabel(context),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Flexible(
                child: Text(
                  value,
                  textAlign: TextAlign.left,
                  style: TextStyle(
                    color: isDark ? Colors.white : const Color(0xFF0F172A),
                    fontSize: AqarText.detailsValue(context),
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ),
        ),
        Divider(
          height: 1,
          thickness: 1,
          indent: 14,
          endIndent: 14,
          color: isDark
              ? Colors.white.withValues(alpha: .08)
              : const Color(0xFFE2E8F0),
        ),
      ],
    );
  }

  Widget infoChip(IconData icon, String text) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 160),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: isDark ? const Color(0xff1E293B) : const Color(0xFFF8FAFC),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: const Color(0xffC5A16B).withValues(alpha: 0.35),
          ),
          boxShadow: [
            BoxShadow(
              color: isDark
                  ? Colors.black26
                  : Colors.black.withValues(alpha: 0.04),
              blurRadius: 6,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          textDirection: TextDirection.rtl,
          children: [
            Icon(icon, size: 16, color: const Color(0xffC5A16B)),
            const SizedBox(width: 8),
            Flexible(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerRight,
                child: Text(
                  text,
                  maxLines: 1,
                  style: TextStyle(
                    color: isDark ? Colors.white : const Color(0xFF0F172A),
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget locationChip(IconData icon, String text) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xff1E293B) : const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: const Color(0xffC5A16B).withValues(alpha: 0.35),
        ),
        boxShadow: [
          BoxShadow(
            color:
                isDark ? Colors.black26 : Colors.black.withValues(alpha: 0.04),
            blurRadius: 6,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Row(
        textDirection: TextDirection.rtl,
        children: [
          Icon(icon, size: 16, color: const Color(0xffC5A16B)),
          const SizedBox(width: 6),
          Expanded(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerRight,
              child: Text(
                text,
                maxLines: 1,
                softWrap: false,
                style: TextStyle(
                  color: isDark ? Colors.white : const Color(0xFF0F172A),
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> sendComment() async {
    if (!allowComments) {
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            "التعليقات متوقفة حاليًا من إدارة التطبيق",
            textAlign: TextAlign.right,
          ),
          backgroundColor: Color(0xff1E293B),
        ),
      );

      return;
    }
    final user = FirebaseAuth.instance.currentUser;

    if (user == null) {
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            "يجب تسجيل الدخول لإضافة تعليق",
            textAlign: TextAlign.right,
          ),
          backgroundColor: Color(0xff1E293B),
        ),
      );

      return;
    }

    if (commentController.text.trim().isEmpty) return;
    if (ContentPolicy.rejects(commentController.text)) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('يتضمن النص محتوى غير مسموح. يرجى تعديله.')));
      return;
    }
    final userDoc = await FirebaseFirestore.instance
        .collection("users")
        .doc(user.uid)
        .get();

    final userData = userDoc.data() ?? {};

    final commentRef = await FirebaseFirestore.instance
        .collection("properties")
        .doc(widget.docId)
        .collection("comments")
        .add({
      "text": commentController.text.trim(),
      "userId": user.uid,
      "userName": userData["name"] ?? "مستخدم",
      "userPhoto": userData["photoUrl"] ?? "",
      "userEmail": user.email ?? "",
      "createdAt": FieldValue.serverTimestamp(),
      "isHidden": false,
      "isPinned": false,
    });

    // إرسال إشعار لصاحب العقار فقط إذا كان المعلّق شخصًا آخر

    if (!TrustedInbox.enabled &&
        widget.publisherUid.isNotEmpty &&
        widget.publisherUid != user.uid) {
      await FirebaseFirestore.instance.collection("notifications").add({
        ...PushMigration.fields,
        'commentId': commentRef.id,
        "userId": widget.publisherUid,
        "title": "تعليق جديد على عقارك",
        "message": "${userData["name"] ?? "مستخدم"} أضاف تعليقاً على عقارك",
        "propertyId": widget.docId,
        "type": "comment",
        "createdAt": FieldValue.serverTimestamp(),
        "isRead": false,
      });
    }

    if (mounted)
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('تم نشر التعليق')));
    commentController.clear();
  }

  Future<void> sendReply(String commentId) async {
    if (!allowComments) {
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            "الردود متوقفة حاليًا من إدارة التطبيق",
            textAlign: TextAlign.right,
          ),
          backgroundColor: Color(0xff1E293B),
        ),
      );

      return;
    }
    final user = FirebaseAuth.instance.currentUser;

    if (user == null) {
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            "يجب تسجيل الدخول للرد على التعليقات",
            textAlign: TextAlign.right,
          ),
          backgroundColor: Color(0xff1E293B),
        ),
      );

      return;
    }

    final userDoc = await FirebaseFirestore.instance
        .collection("users")
        .doc(user.uid)
        .get();

    final userData = userDoc.data() ?? {};

    if (replyController.text.trim().isEmpty) {
      return;
    }

    final commentSnapshot = await FirebaseFirestore.instance
        .collection("properties")
        .doc(widget.docId)
        .collection("comments")
        .doc(commentId)
        .get();

    final commentData = commentSnapshot.data();

    final replyRef = await FirebaseFirestore.instance
        .collection("properties")
        .doc(widget.docId)
        .collection("comments")
        .doc(commentId)
        .collection("replies")
        .add({
      "text": replyController.text.trim(),
      "isHidden": false,
      "userId": user.uid,
      "userName": userData["name"] ?? "مستخدم",
      "userPhoto": userData["photoUrl"] ?? "",
      "userEmail": user.email ?? "",
      "createdAt": FieldValue.serverTimestamp(),
    });

    if (!TrustedInbox.enabled &&
        commentData != null &&
        commentData["userId"] != user.uid) {
      await FirebaseFirestore.instance.collection("notifications").add({
        ...PushMigration.fields,
        'commentId': commentId,
        'replyId': replyRef.id,
        "userId": commentData["userId"],
        "title": "تم الرد على تعليقك",
        "message": "${userData["name"] ?? "مستخدم"} رد على تعليقك",
        "propertyId": widget.docId,
        "type": "reply",
        "createdAt": FieldValue.serverTimestamp(),
        "isRead": false,
      });
    }

    if (mounted)
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('تم نشر الرد')));
    replyController.clear();

    setState(() {
      replyingToCommentId = null;
    });
  }

  Widget commentItem(Map<String, dynamic> data, String commentId) {
    if (hiddenForViewer(context, data)) return const SizedBox.shrink();
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 250),
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xff1E293B) : Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: data["isPinned"] == true
              ? const Color(0xffC5A16B)
              : (isDark
                  ? Colors.white.withValues(alpha: .05)
                  : const Color(0xFFE2E8F0)),
          width: data["isPinned"] == true ? 1.5 : 1,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? .18 : .04),
            blurRadius: 12,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CircleAvatar(
            radius: 24,
            backgroundColor: const Color(0xffC5A16B),
            backgroundImage: (data["userPhoto"] ?? "").toString().isNotEmpty
                ? CachedNetworkImageProvider(data["userPhoto"])
                : null,
            child: (data["userPhoto"] ?? "").toString().isEmpty
                ? const Icon(Icons.person, color: Colors.black)
                : null,
          ),
          IconButton(
              tooltip: 'الإبلاغ عن التعليق',
              icon: const Icon(Icons.flag_outlined),
              onPressed: () => showUserContentReportDialog(
                  context, (data['userId'] ?? '').toString(),
                  targetPath:
                      'properties/${widget.docId}/comments/$commentId')),
          const SizedBox(width: 14),
          if (FirebaseAuth.instance.currentUser?.email ==
              "aysar.aliraqe@gmail.com")
            PopupMenuButton(
              icon: Icon(
                Icons.more_vert,
                color: isDark ? Colors.white : const Color(0xFF0F172A),
              ),
              itemBuilder: (context) => [
                const PopupMenuItem(
                  value: "hide",
                  child: Text("إخفاء التعليق"),
                ),
                PopupMenuItem(
                  value: "pin",
                  child: Text(
                    data["isPinned"] == true
                        ? "إلغاء تثبيت التعليق"
                        : "تثبيت التعليق",
                  ),
                ),
                const PopupMenuItem(
                  value: "delete",
                  child: Text("حذف التعليق"),
                ),
              ],
              onSelected: (value) async {
                final ref = FirebaseFirestore.instance
                    .collection("properties")
                    .doc(widget.docId)
                    .collection("comments")
                    .doc(commentId);

                if (value == "pin") {
                  await ref.update({"isPinned": !(data["isPinned"] ?? false)});
                }

                if (value == "hide") {
                  await ref.update({"isHidden": true});
                }

                if (value == "delete") {
                  await ref.delete();
                }
              },
            ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      data["userName"] ?? "مستخدم",
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: isDark ? Colors.white : const Color(0xFF0F172A),
                        fontWeight: FontWeight.bold,
                        fontSize: 15,
                      ),
                    ),
                    const SizedBox(height: 5),
                    Wrap(
                      spacing: 6,
                      runSpacing: 5,
                      children: [
                        if ((data["userId"] ?? "") == widget.publisherUid)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.green,
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: const Text(
                              "مالك العقار",
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 11,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                        if ((data["userEmail"] ?? "") ==
                            "aysar.aliraqe@gmail.com")
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0xffC5A16B),
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: const Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.verified,
                                  size: 12,
                                  color: Colors.black,
                                ),
                                SizedBox(width: 4),
                                Text(
                                  "مشرف",
                                  style: TextStyle(
                                    color: Colors.black,
                                    fontSize: 11,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
                if (data["isPinned"] == true)
                  const Text(
                    "📌 تعليق مثبت",
                    style: TextStyle(
                      color: Color(0xffC5A16B),
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                const SizedBox(height: 6),
                Text(
                  data["text"] ?? "",
                  style: TextStyle(
                    color: isDark ? Colors.white70 : const Color(0xFF334155),
                    fontSize: 15,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  timeAgo(data["createdAt"]),
                  style: const TextStyle(color: Colors.grey, fontSize: 12),
                ),
                const SizedBox(height: 8),
                if (allowComments)
                  TextButton.icon(
                    onPressed: () {
                      setState(() {
                        replyingToCommentId = commentId;
                      });
                    },
                    icon: const Icon(
                      Icons.reply,
                      size: 18,
                      color: Color(0xffC5A16B),
                    ),
                    label: const Text(
                      "رد",
                      style: TextStyle(color: Color(0xffC5A16B)),
                    ),
                  ),
                if (replyingToCommentId == commentId)
                  Container(
                    margin: const EdgeInsets.only(top: 12),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: isDark
                          ? const Color(0xff0F172A)
                          : const Color(0xFFF8FAFC),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: const Color(0xffC5A16B).withValues(alpha: .20),
                      ),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: replyController,
                            style: TextStyle(
                              color: isDark
                                  ? Colors.white
                                  : const Color(0xFF0F172A),
                            ),
                            decoration: InputDecoration(
                              hintText: "اكتب ردك...",
                              hintStyle: TextStyle(
                                color: isDark
                                    ? Colors.white54
                                    : const Color(0xFF94A3B8),
                              ),
                              border: InputBorder.none,
                            ),
                          ),
                        ),
                        Container(
                          margin: const EdgeInsets.all(4),
                          decoration: const BoxDecoration(
                            color: Color(0xffC5A16B),
                            shape: BoxShape.circle,
                          ),
                          child: IconButton(
                            onPressed: () {
                              sendReply(commentId);
                            },
                            icon: const Icon(
                              Icons.send_rounded,
                              color: Colors.black,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                Builder(builder: (context) {
                  final expanded = expandedReplies[commentId] ?? false;
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const SizedBox(height: 4),
                      InkWell(
                        borderRadius: BorderRadius.circular(12),
                        onTap: () {
                          setState(() {
                            expandedReplies[commentId] = !expanded;
                          });
                        },
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 6),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                expanded
                                    ? Icons.keyboard_arrow_up
                                    : Icons.keyboard_arrow_down,
                                color: const Color(0xffC5A16B),
                              ),
                              const SizedBox(width: 6),
                              Text(
                                expanded ? "إخفاء الردود" : "عرض الردود",
                                style: const TextStyle(
                                  color: Color(0xffC5A16B),
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      if (expanded)
                        StreamBuilder<QuerySnapshot>(
                          stream: _repliesFor(commentId),
                          builder: (context, snapshot) {
                            if (!snapshot.hasData) {
                              return const Padding(
                                padding: EdgeInsets.symmetric(vertical: 8),
                                child: SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Color(0xffC5A16B),
                                  ),
                                ),
                              );
                            }
                            final replies = snapshot.data!.docs;
                            if (replies.isEmpty) {
                              return const Padding(
                                padding: EdgeInsets.symmetric(vertical: 6),
                                child: Text(
                                  "لا توجد ردود",
                                  style: TextStyle(
                                    color: Colors.grey,
                                    fontSize: 12,
                                  ),
                                ),
                              );
                            }
                            return Column(
                              children: replies.map((doc) {
                                final reply =
                                    doc.data() as Map<String, dynamic>;

                                if (hiddenForViewer(context, reply))
                                  return const SizedBox.shrink();
                                return Column(children: [
                                  TextButton.icon(
                                      onPressed: () =>
                                          showUserContentReportDialog(
                                              context,
                                              (reply['userId'] ?? '')
                                                  .toString(),
                                              targetPath:
                                                  'properties/${widget.docId}/comments/$commentId/replies/${doc.id}'),
                                      icon: const Icon(Icons.flag_outlined),
                                          label: const Text('الإبلاغ عن الرد')),
                                      Container(
                                        margin: const EdgeInsets.only(
                                          top: 10,
                                          right: 28,
                                          left: 6,
                                        ),
                                        padding: const EdgeInsets.all(14),
                                        decoration: BoxDecoration(
                                          color: isDark
                                              ? const Color(0xff0F172A)
                                              : const Color(0xFFF8FAFC),
                                          borderRadius:
                                              BorderRadius.circular(16),
                                          border: Border.all(
                                            color: const Color(
                                              0xffC5A16B,
                                            ).withValues(alpha: .15),
                                          ),
                                        ),
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Row(
                                              children: [
                                                CircleAvatar(
                                                  radius: 12,
                                                  backgroundColor: const Color(
                                                    0xffC5A16B,
                                                  ),
                                                  backgroundImage: (reply[
                                                                  "userPhoto"] ??
                                                              "")
                                                          .toString()
                                                          .isNotEmpty
                                                      ? CachedNetworkImageProvider(
                                                          reply["userPhoto"],
                                                        )
                                                      : null,
                                                  child: (reply["userPhoto"] ??
                                                              "")
                                                          .toString()
                                                          .isEmpty
                                                      ? const Icon(
                                                          Icons.person,
                                                          size: 14,
                                                          color: Colors.black,
                                                        )
                                                      : null,
                                                ),
                                                const SizedBox(width: 8),
                                                Expanded(
                                                  child: Text(
                                                    reply["userName"] ??
                                                        "مستخدم",
                                                    style: const TextStyle(
                                                      color: Color(0xffC5A16B),
                                                      fontWeight:
                                                          FontWeight.bold,
                                                      fontSize: 13,
                                                    ),
                                                  ),
                                                ),
                                              ],
                                            ),
                                            const SizedBox(height: 4),
                                            Text(
                                              reply["text"] ?? "",
                                              style: TextStyle(
                                                color: isDark
                                                    ? Colors.white70
                                                    : const Color(0xFF334155),
                                                fontSize: 14,
                                              ),
                                            ),
                                          ],
                                        ),
                                      )
                                    ]);
                                  }).toList(),
                                );
                              },
                            ),
                      ],
                    );
                  },
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  String timeAgo(dynamic timestamp) {
    if (timestamp == null) {
      return "الآن";
    }

    final date = timestamp.toDate();
    final now = DateTime.now();

    final difference = now.difference(date);

    if (difference.inMinutes < 1) {
      return "الآن";
    } else if (difference.inMinutes < 60) {
      return "قبل ${difference.inMinutes} دقيقة";
    } else if (difference.inHours < 24) {
      return "قبل ${difference.inHours} ساعة";
    } else if (difference.inDays < 7) {
      return "قبل ${difference.inDays} يوم";
    } else {
      return "${date.day}/${date.month}/${date.year}";
    }
  }

  @override
  Widget build(BuildContext context) {
    if (widget.docId == null || widget.docId!.isEmpty) {
      return _buildContent(context);
    }
    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: _liveProperty,
      builder: (context, snapshot) {
        if (!snapshot.hasData) {
          return Scaffold(
            appBar: AppBar(),
            body: Center(
              child: Text(
                snapshot.hasError ? 'تعذر تحميل المحتوى' : 'جارٍ التحميل…',
              ),
            ),
          );
        }
        final data = snapshot.data!.data();
        final uid = FirebaseAuth.instance.currentUser?.uid;
        final admin = context.watch<UserProvider>().isAdmin;
        if (data == null ||
            hiddenForViewer(context, data) ||
            (data['status'] != 'approved' && data['userId'] != uid && !admin)) {
          return blockedContentPage();
        }
        return _buildContent(context, data);
      },
    );
  }

  Widget _buildContent(BuildContext context, [Map<String, dynamic>? liveData]) {
    if (hiddenForViewer(context, {
      "publisherUid": widget.publisherUid,
      "officeId": (widget.property?.officeId ?? '')
    })) return blockedContentPage();
    debugPrint("PROPERTY DETAILS SCREEN OPENED");

    debugPrint("IMAGES = ${widget.images}");
    debugPrint("COUNT = ${widget.images.length}");
    debugPrint("TYPE = ${widget.images.runtimeType}");

    final isAdmin =
        FirebaseAuth.instance.currentUser?.email == "aysar.aliraqe@gmail.com";

    final bool showRooms = widget.propertyType == "بيت" ||
        widget.propertyType == "شقة" ||
        widget.propertyType == "مزرعة";

    final bool showArea = widget.area > 0;

    final bool showLiving = widget.propertyType == "بيت" ||
        widget.propertyType == "شقة" ||
        widget.propertyType == "مزرعة";

    final bool showParking = widget.propertyType != "أرض" && widget.parking > 0;

    final bool showFrontage = widget.propertyType != "شقة" &&
        widget.frontage != null &&
        widget.frontage! > 0;

    final bool showDepth = widget.propertyType != "شقة" &&
        widget.depth != null &&
        widget.depth! > 0;

    final bool showFloors = (widget.propertyType == "بيت" ||
            widget.propertyType == "محل" ||
            widget.propertyType == "عمارة" ||
            widget.propertyType == "مزرعة") &&
        widget.floors != null &&
        widget.floors! > 0;

    final bool showApartmentFloor = widget.propertyType == "شقة" &&
        widget.apartmentFloor != null &&
        widget.apartmentFloor! > 0;

    final bool showUnitsCount = widget.propertyType == "عمارة" &&
        widget.unitsCount != null &&
        widget.unitsCount! > 0;

    final String? effectiveVideoUrl =
        (liveData?['videoUrl'] as String?)?.isNotEmpty == true
            ? (liveData!['videoUrl'] as String)
            : ((widget.property?.videoUrl?.isNotEmpty == true)
                ? widget.property!.videoUrl
                : (widget.videoUrl?.isNotEmpty == true
                    ? widget.videoUrl
                    : null));

    final String? effectiveVideoThumb =
        (liveData?['videoThumbnailUrl'] as String?)?.isNotEmpty == true
            ? (liveData!['videoThumbnailUrl'] as String)
            : ((widget.property?.videoThumbnailUrl?.isNotEmpty == true)
                ? widget.property!.videoThumbnailUrl
                : (widget.videoThumbnailUrl?.isNotEmpty == true
                    ? widget.videoThumbnailUrl
                    : null));

    final bool hasVideo =
        effectiveVideoUrl != null && effectiveVideoUrl.isNotEmpty;

    final List<_PropertyMediaSlide> mediaSlides = [];
    final List<dynamic> rawImages = widget.images.isNotEmpty
        ? widget.images
        : (widget.imageUrl.isNotEmpty ? [widget.imageUrl] : []);

    final int? customVideoIndex = (liveData?['videoIndex'] as num?)?.toInt() ??
        (liveData?['mediaOrder'] is List &&
                (liveData!['mediaOrder'] as List).contains('video')
            ? (liveData['mediaOrder'] as List).indexOf('video')
            : null);

    if (rawImages.isNotEmpty) {
      final int targetIndex = customVideoIndex != null
          ? customVideoIndex.clamp(0, rawImages.length)
          : (rawImages.length > 1 ? 1 : 1);

      if (hasVideo && targetIndex == 0) {
        mediaSlides.add(_PropertyMediaSlide.video(
          url: effectiveVideoUrl,
          thumbnailUrl: effectiveVideoThumb,
        ));
      }

      for (int i = 0; i < rawImages.length; i++) {
        mediaSlides.add(_PropertyMediaSlide.photo(
          url: rawImages[i].toString(),
          photoIndex: i,
        ));
        if (hasVideo && i + 1 == targetIndex) {
          mediaSlides.add(_PropertyMediaSlide.video(
            url: effectiveVideoUrl,
            thumbnailUrl: effectiveVideoThumb,
          ));
        }
      }

      if (hasVideo && targetIndex > rawImages.length) {
        mediaSlides.add(_PropertyMediaSlide.video(
          url: effectiveVideoUrl,
          thumbnailUrl: effectiveVideoThumb,
        ));
      }
    } else if (hasVideo) {
      mediaSlides.add(_PropertyMediaSlide.video(
        url: effectiveVideoUrl,
        thumbnailUrl: effectiveVideoThumb,
      ));
    } else {
      mediaSlides.add(_PropertyMediaSlide.photo(
        url: PropertyDefaultImages.resolveDisplayImage(
          images: widget.images,
          imageUrl: widget.imageUrl,
          propertyType: widget.propertyType,
        ),
        photoIndex: 0,
      ));
    }

    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      body: SingleChildScrollView(
        child: Column(
          children: [
            Stack(
              children: [
                ClipRRect(
                  borderRadius: const BorderRadius.only(
                    bottomLeft: Radius.circular(34),
                    bottomRight: Radius.circular(34),
                  ),
                  child: CarouselSlider.builder(
                    carouselController: carouselController,
                    itemCount: mediaSlides.length,
                    options: CarouselOptions(
                      height: AqarSizes.detailsImageHeight(context),
                      viewportFraction: 1.0,
                      enableInfiniteScroll: mediaSlides.length > 1,
                      enlargeCenterPage: false,
                      autoPlay: !hasVideo && mediaSlides.length > 1,
                      autoPlayInterval: const Duration(seconds: 4),
                      autoPlayAnimationDuration: const Duration(
                        milliseconds: 800,
                      ),
                      autoPlayCurve: Curves.fastOutSlowIn,
                      pauseAutoPlayOnTouch: true,
                      pauseAutoPlayOnManualNavigate: true,
                      onPageChanged: (index, reason) {
                        _activeImageNotifier.value = index;
                      },
                    ),
                    itemBuilder: (_, index, __) {
                      final slide = mediaSlides[index];
                      if (slide.isVideo) {
                        return ValueListenableBuilder<int>(
                          valueListenable: _activeImageNotifier,
                          builder: (_, currentIdx, __) =>
                              PropertyGalleryVideoItem(
                            videoUrl: slide.url,
                            thumbnailUrl: slide.thumbnailUrl,
                            isCurrentSlide: currentIdx == index,
                          ),
                        );
                      }
                      return GestureDetector(
                        onTap: () => openGallery(slide.photoIndex),
                        child: index == 0
                            ? Hero(
                                tag: 'property_${widget.docId}',
                                child: slide.url.startsWith('assets/')
                                    ? Image.asset(
                                        slide.url,
                                        width: double.infinity,
                                        fit: BoxFit.cover,
                                      )
                                    : MediaImage(
                                        slide.url,
                                        width: double.infinity,
                                        fit: BoxFit.cover,
                                        errorBuilder: (_, __, ___) => Container(
                                          color: Colors.grey,
                                          child: const Icon(
                                            Icons.home,
                                            size: 80,
                                          ),
                                        ),
                                      ),
                              )
                            : (slide.url.startsWith('assets/')
                                ? Image.asset(
                                    slide.url,
                                    width: double.infinity,
                                    fit: BoxFit.cover,
                                  )
                                : MediaImage(
                                    slide.url,
                                    width: double.infinity,
                                    fit: BoxFit.cover,
                                    errorBuilder: (_, __, ___) => Container(
                                      color: Colors.grey,
                                      child: const Icon(Icons.home, size: 80),
                                    ),
                                  )),
                      );
                    },
                  ),
                ),
                Positioned(
                  top: MediaQuery.paddingOf(context).top + 12,
                  right: 70,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.black54,
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: ValueListenableBuilder<int>(
                      valueListenable: _activeImageNotifier,
                      builder: (_, currentIdx, __) => Text(
                        "${currentIdx + 1}/${mediaSlides.length}",
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ),
                ),
                IgnorePointer(
                  child: ClipRRect(
                    borderRadius: const BorderRadius.only(
                      bottomLeft: Radius.circular(34),
                      bottomRight: Radius.circular(34),
                    ),
                    child: Container(
                      height: AqarSizes.detailsImageHeight(context),
                      decoration: const BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.bottomCenter,
                          end: Alignment.topCenter,
                          colors: [Colors.black54, Colors.transparent],
                        ),
                      ),
                    ),
                  ),
                ),
                Positioned(
                  bottom: 12,
                  left: 16,
                  child: ValueListenableBuilder<int>(
                    valueListenable: _activeImageNotifier,
                    builder: (_, currentIdx, __) => AnimatedSmoothIndicator(
                      activeIndex: currentIdx.clamp(0, mediaSlides.length - 1),
                      count: mediaSlides.length,
                      effect: ExpandingDotsEffect(
                        dotHeight: AqarSizes.detailsDot(context),
                        dotWidth: AqarSizes.detailsDot(context),
                        expansionFactor: 3,
                      ),
                    ),
                  ),
                ),
                SafeArea(
                  child: Padding(
                    padding: const EdgeInsets.all(15),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        // زر الرجوع
                        Container(
                          width: AqarSizes.detailsTopButton(context),
                          height: AqarSizes.detailsTopButton(context),
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: 0.35),
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(
                              color: Colors.white.withValues(alpha: 0.15),
                            ),
                          ),
                          child: IconButton(
                            icon: Directionality(
                              textDirection: TextDirection.ltr,
                              child: Icon(
                                Icons.arrow_forward_ios_rounded,
                                color: Colors.white,
                                size: AqarSizes.detailsTopIcon(context),
                              ),
                            ),
                            onPressed: () {
                              Navigator.pop(context);
                            },
                          ),
                        ),

                        Row(
                          children: [
                            Container(
                              width: AqarSizes.detailsTopButton(context),
                              height: AqarSizes.detailsTopButton(context),
                              decoration: BoxDecoration(
                                color: Colors.black.withValues(alpha: 0.35),
                                borderRadius: BorderRadius.circular(16),
                                border: Border.all(
                                    color:
                                        Colors.white.withValues(alpha: 0.15)),
                              ),
                              child: IconButton(
                                tooltip: 'الإبلاغ عن العقار',
                                icon: Icon(Icons.flag_outlined,
                                    color: Colors.white,
                                    size: AqarSizes.detailsTopIcon(context)),
                                onPressed: () => showContentReportDialog(
                                    context,
                                    isOffice: false,
                                    targetId: widget.docId ?? '',
                                    title: widget.title,
                                    targetUid: widget.publisherUid),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Container(
                              width: AqarSizes.detailsTopButton(context),
                              height: AqarSizes.detailsTopButton(context),
                              decoration: BoxDecoration(
                                color: Colors.black.withValues(alpha: 0.35),
                                borderRadius: BorderRadius.circular(16),
                                border: Border.all(
                                    color:
                                        Colors.white.withValues(alpha: 0.15)),
                              ),
                              child: IconButton(
                                tooltip: 'طباعة بطاقة العقار',
                                icon: Icon(Icons.print_outlined,
                                    color: Colors.white,
                                    size: AqarSizes.detailsTopIcon(context)),
                                onPressed: openPropertyCard,
                              ),
                            ),
                            const SizedBox(width: 12),
                            // زر المشاركة
                            Container(
                              width: AqarSizes.detailsTopButton(context),
                              height: AqarSizes.detailsTopButton(context),
                              decoration: BoxDecoration(
                                color: Colors.black.withValues(alpha: 0.35),
                                borderRadius: BorderRadius.circular(16),
                                border: Border.all(
                                  color: Colors.white.withValues(alpha: 0.15),
                                ),
                              ),
                              child: IconButton(
                                icon: Icon(
                                  Icons.share_rounded,
                                  color: Colors.white,
                                  size: AqarSizes.detailsTopIcon(context),
                                ),
                                onPressed: shareProperty,
                              ),
                            ),

                            const SizedBox(width: 12),

                            // زر المفضلة
                            Container(
                              width: AqarSizes.detailsTopButton(context),
                              height: AqarSizes.detailsTopButton(context),
                              decoration: BoxDecoration(
                                color: Colors.black.withValues(alpha: 0.35),
                                borderRadius: BorderRadius.circular(16),
                                border: Border.all(
                                  color: Colors.white.withValues(alpha: 0.15),
                                ),
                              ),
                              child: IconButton(
                                icon: Icon(
                                  favorite
                                      ? Icons.favorite
                                      : Icons.favorite_border_rounded,
                                  color: favorite
                                      ? Colors.redAccent
                                      : Colors.white,
                                  size: AqarSizes.detailsTopIcon(context),
                                ),
                                onPressed: toggleFavorite,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
                Positioned(
                  bottom: 12,
                  right: 12,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(
                      minWidth: 92,
                      maxWidth: 156,
                    ),
                    child: Container(
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.45),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: Colors.white.withValues(alpha: 0.15),
                        ),
                      ),
                      child: Directionality(
                        textDirection: TextDirection.rtl,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            // =========================
                            // السعر
                            // =========================
                            Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 7,
                                vertical: 5,
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                textDirection: TextDirection.rtl,
                                children: [
                                  const Icon(
                                    Icons.payments_rounded,
                                    color: Color(0xffC5A16B),
                                    size: 13,
                                  ),
                                  const SizedBox(width: 5),
                                  Flexible(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        FittedBox(
                                          fit: BoxFit.scaleDown,
                                          alignment: Alignment.centerRight,
                                          child: Text(
                                            widget.price,
                                            textAlign: TextAlign.right,
                                            textDirection: TextDirection.rtl,
                                            maxLines: 1,
                                            style: const TextStyle(
                                              color: Colors.white,
                                              fontWeight: FontWeight.bold,
                                              fontSize: 12.0,
                                            ),
                                          ),
                                        ),
                                        if (widget.negotiable) ...[
                                          const SizedBox(height: 2),
                                          const Text(
                                            "قابل للتفاوض",
                                            textAlign: TextAlign.right,
                                            style: TextStyle(
                                              color: Color(0xffC5A16B),
                                              fontSize: 9,
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                        ],
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),

                            const Divider(height: 1, color: Colors.white24),

                            // =========================
                            // حالة التوفر
                            // =========================
                            StreamBuilder<
                                DocumentSnapshot<Map<String, dynamic>>>(
                              stream: _liveProperty,
                              builder: (context, snapshot) {
                                final data = snapshot.data?.data();

                                final status =
                                    (data?['status'] ?? 'approved').toString();

                                final availabilityStatus =
                                    (data?['availabilityStatus'] ??
                                            widget.availabilityStatus)
                                        .toString();

                                late final IconData statusIcon;
                                late final Color statusColor;
                                late final String statusText;

                                if (status == 'rejected') {
                                  statusIcon = Icons.cancel_rounded;
                                  statusColor = const Color(0xFFE35D5D);
                                  statusText = 'مرفوض';
                                } else if (status == 'pending') {
                                  statusIcon = Icons.hourglass_top_rounded;
                                  statusColor = const Color(0xFFF4B042);
                                  statusText = 'قيد المراجعة';
                                } else {
                                  switch (availabilityStatus) {
                                    case 'reserved':
                                      statusIcon = Icons.schedule_rounded;
                                      statusColor = const Color(0xFFF4B042);
                                      statusText = 'محجوز';
                                      break;

                                    case 'sold':
                                      statusIcon = Icons.gpp_bad_rounded;
                                      statusColor = const Color(0xFFE35D5D);
                                      statusText = 'تم البيع';
                                      break;

                                    case 'rented':
                                      statusIcon = Icons.key_rounded;
                                      statusColor = const Color(0xFF64B5F6);
                                      statusText = 'تم التأجير';
                                      break;

                                    case 'available':
                                    default:
                                      statusIcon = Icons.verified_rounded;
                                      statusColor = const Color(0xFF35C76F);
                                      statusText = 'متوفر';
                                      break;
                                  }
                                }

                                return Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 7,
                                    vertical: 5,
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    textDirection: TextDirection.rtl,
                                    children: [
                                      Icon(
                                        statusIcon,
                                        color: statusColor,
                                        size: 13,
                                      ),
                                      const SizedBox(width: 5),
                                      Flexible(
                                        child: Text(
                                          statusText,
                                          textAlign: TextAlign.right,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            color: statusColor,
                                            fontSize: 10.5,
                                            fontWeight: FontWeight.bold,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                );
                              },
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
            Container(
              width: double.infinity,
              margin: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: Theme.of(context).brightness == Brightness.dark
                    ? const Color(0xff1E293B)
                    : Colors.white,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: const Color(0xffC5A16B).withValues(alpha: .20),
                ),
              ),
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                physics: const BouncingScrollPhysics(),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  textDirection: TextDirection.rtl,
                  children: [
                    if (widget.isVerified) ...[
                      infoChip(Icons.verified, "موثق"),
                      const SizedBox(width: 8),
                    ],
                    if (widget.isFeatured) ...[
                      infoChip(Icons.star, "مميز"),
                      const SizedBox(width: 8),
                    ],
                    infoChip(Icons.remove_red_eye, "$currentViews مشاهدة"),
                    const SizedBox(width: 8),
                    infoChip(
                      Icons.calendar_month,
                      widget.createdAt == null
                          ? "بدون تاريخ"
                          : "${widget.createdAt!.toDate().day}/${widget.createdAt!.toDate().month}/${widget.createdAt!.toDate().year}",
                    ),
                    const SizedBox(width: 8),
                    infoChip(Icons.tag_rounded, "رقم ${widget.propertyNumber}"),
                  ],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    widget.title,
                    textAlign: TextAlign.right,
                    style: const TextStyle(
                      fontSize: 30,
                      fontWeight: FontWeight.w800,
                      height: 1.3,
                      letterSpacing: .2,
                    ),
                  ),

                  const SizedBox(height: 10),

                  Row(
                    textDirection: TextDirection.rtl,
                    children: [
                      const Icon(
                        Icons.location_on_rounded,
                        color: Color(0xffC5A16B),
                        size: 18,
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          widget.city,
                          textAlign: TextAlign.right,
                          style: TextStyle(
                            fontSize: 15,
                            color:
                                Theme.of(context).brightness == Brightness.dark
                                    ? Colors.white70
                                    : const Color(0xFF475569),
                          ),
                        ),
                      ),
                    ],
                  ),

                  const SizedBox(height: 18),

                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 9,
                    ),
                    decoration: BoxDecoration(
                      color: Theme.of(context).brightness == Brightness.dark
                          ? const Color(0xff162033)
                          : Colors.white,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: const Color(0xffC5A16B).withValues(alpha: .25),
                      ),
                    ),
                    child: Row(
                      textDirection: TextDirection.rtl,
                      children: [
                        const Icon(
                          Icons.payments_rounded,
                          color: Color(0xffC5A16B),
                          size: 19,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                "السعر",
                                textAlign: TextAlign.right,
                                style: TextStyle(
                                  color: Theme.of(context).brightness ==
                                          Brightness.dark
                                      ? Colors.white60
                                      : const Color(0xFF64748B),
                                  fontSize: 11,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                iqd(widget.price),
                                textAlign: TextAlign.right,
                                style: TextStyle(
                                  fontSize: AqarText.detailsPrice(context),
                                  fontWeight: FontWeight.bold,
                                  color: const Color(0xffC5A16B),
                                ),
                              ),
                              if (widget.negotiable) ...[
                                const SizedBox(height: 2),
                                Text(
                                  "قابل للتفاوض",
                                  textAlign: TextAlign.right,
                                  style: TextStyle(
                                    color: Theme.of(context).brightness ==
                                            Brightness.dark
                                        ? Colors.white70
                                        : const Color(0xFF475569),
                                    fontSize: AqarText.detailsStatus(context),
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),

                  const SizedBox(height: 20),

                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      color: Theme.of(context).brightness == Brightness.dark
                          ? const Color(0xff1E293B)
                          : Colors.white,
                      borderRadius: BorderRadius.circular(22),
                      border: Border.all(
                        color: const Color(0xffC5A16B).withValues(alpha: .20),
                      ),
                    ),
                    child: Column(
                      children: [
                        Row(
                          textDirection: TextDirection.rtl,
                          children: [
                            Expanded(
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 16,
                                ),
                                decoration: BoxDecoration(
                                  color: Theme.of(context).brightness ==
                                          Brightness.dark
                                      ? const Color(0xff162033)
                                      : const Color(0xFFF8FAFC),
                                  borderRadius: BorderRadius.circular(18),
                                  border: Border.all(
                                    color: const Color(
                                      0xffC5A16B,
                                    ).withValues(alpha: .25),
                                  ),
                                ),
                                child: Column(
                                  children: [
                                    const Icon(
                                      Icons.home_work_rounded,
                                      color: Color(0xffC5A16B),
                                      size: 28,
                                    ),
                                    const SizedBox(height: 8),
                                    Text(
                                      "نوع العقار",
                                      style: TextStyle(
                                        color: Theme.of(context).brightness ==
                                                Brightness.dark
                                            ? Colors.white60
                                            : const Color(0xFF64748B),
                                        fontSize: 13,
                                      ),
                                    ),
                                    Text(
                                      widget.propertyType,
                                      style: TextStyle(
                                        color: Theme.of(context).brightness ==
                                                Brightness.dark
                                            ? Colors.white
                                            : const Color(0xFF0F172A),
                                        fontSize: 18,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            const SizedBox(width: 14),
                            Expanded(
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 16,
                                ),
                                decoration: BoxDecoration(
                                  color: const Color(0xffC5A16B),
                                  borderRadius: BorderRadius.circular(18),
                                ),
                                child: Column(
                                  children: [
                                    const Icon(
                                      Icons.sell_rounded,
                                      color: Colors.black,
                                      size: 28,
                                    ),
                                    const SizedBox(height: 8),
                                    const Text(
                                      "نوع الإعلان",
                                      style: TextStyle(
                                        color: Colors.black54,
                                        fontSize: 13,
                                      ),
                                    ),
                                    Text(
                                      widget.adType,
                                      style: const TextStyle(
                                        color: Colors.black,
                                        fontSize: 18,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 20),
                        Row(
                          textDirection: TextDirection.rtl,
                          children: [
                            if (widget.city.isNotEmpty)
                              Expanded(
                                child: locationChip(
                                  Icons.location_city_rounded,
                                  "المدينة | ${widget.city}",
                                ),
                              ),
                            if (widget.city.isNotEmpty &&
                                widget.areaName.isNotEmpty)
                              const SizedBox(width: 8),
                            if (widget.areaName.isNotEmpty)
                              Expanded(
                                child: locationChip(
                                  Icons.map_rounded,
                                  "المنطقة | ${widget.areaName}",
                                ),
                              ),
                            if (widget.areaName.isNotEmpty &&
                                widget.landmark.isNotEmpty)
                              const SizedBox(width: 8),
                            if (widget.landmark.isNotEmpty)
                              Expanded(
                                child: locationChip(
                                  Icons.place_rounded,
                                  "أقرب نقطة | ${widget.landmark}",
                                ),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),

                  const SizedBox(height: 25),

                  // تفاصيل العقار بشكل عمودي
                  const Align(
                    alignment: Alignment.centerRight,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      textDirection: TextDirection.rtl,
                      children: [
                        Icon(
                          Icons.home_work_rounded,
                          color: Color(0xffC5A16B),
                          size: 24,
                        ),
                        SizedBox(width: 10),
                        Text(
                          "تفاصيل العقار",
                          style: TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ],
                    ),
                  ),

                  const SizedBox(height: 16),
                  Container(
                    width: double.infinity,
                    clipBehavior: Clip.antiAlias,
                    decoration: BoxDecoration(
                      color: Theme.of(context).brightness == Brightness.dark
                          ? const Color(0xff1E293B)
                          : Colors.white,
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(
                        color: const Color(0xffC5A16B).withValues(alpha: .20),
                      ),
                    ),
                    child: Column(
                      children: [
                        if (showRooms)
                          infoTile(
                            Icons.bed_rounded,
                            "عدد الغرف",
                            widget.rooms.toString(),
                          ),
                        if (showRooms)
                          infoTile(
                            Icons.bathtub_rounded,
                            "عدد الحمامات",
                            widget.bathrooms.toString(),
                          ),
                        if (showArea)
                          infoTile(
                            Icons.square_foot_rounded,
                            "المساحة",
                            "${widget.area} م²",
                          ),
                        if (showFrontage)
                          infoTile(
                            Icons.swap_horiz_rounded,
                            "الواجهة",
                            "${widget.frontage} م",
                          ),
                        if (showDepth)
                          infoTile(
                            Icons.straighten_rounded,
                            "النزال / العمق",
                            "${widget.depth} م",
                          ),
                        if (showFloors)
                          infoTile(
                            Icons.layers_rounded,
                            widget.propertyType == "عمارة"
                                ? "عدد طوابق العمارة"
                                : widget.propertyType == "مزرعة"
                                    ? "عدد طوابق البناء"
                                    : "عدد الطوابق",
                            widget.floors.toString(),
                          ),
                        if (showApartmentFloor)
                          infoTile(
                            Icons.stairs_rounded,
                            "الطابق الذي تقع فيه الشقة",
                            widget.apartmentFloor.toString(),
                          ),
                        if (showUnitsCount)
                          infoTile(
                            Icons.apartment_rounded,
                            "عدد الشقق / الوحدات",
                            widget.unitsCount.toString(),
                          ),
                        if (showLiving)
                          infoTile(
                            Icons.weekend_rounded,
                            "عدد المجالس",
                            widget.livingRooms.toString(),
                          ),
                        if (showParking)
                          infoTile(
                            Icons.directions_car_rounded,
                            "مواقف السيارات",
                            widget.parking.toString(),
                          ),
                      ],
                    ),
                  ),

                  const SizedBox(height: 30),

                  const Align(
                    alignment: Alignment.centerRight,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      textDirection: TextDirection.rtl,
                      children: [
                        Icon(
                          Icons.info_outline_rounded,
                          color: Color(0xffC5A16B),
                          size: 24,
                        ),
                        SizedBox(width: 10),
                        Text(
                          "معلومات إضافية",
                          style: TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ],
                    ),
                  ),

                  const SizedBox(height: 18),

                  Container(
                    width: double.infinity,
                    clipBehavior: Clip.antiAlias,
                    decoration: BoxDecoration(
                      color: Theme.of(context).brightness == Brightness.dark
                          ? const Color(0xff1E293B)
                          : Colors.white,
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(
                        color: const Color(0xffC5A16B).withValues(alpha: .20),
                      ),
                    ),
                    child: Column(
                      children: [
                        if (widget.buildYear > 0)
                          infoTile(
                            Icons.calendar_month_rounded,
                            "سنة البناء",
                            widget.buildYear.toString(),
                          ),
                        if (widget.documentType.isNotEmpty)
                          infoTile(
                            Icons.description_rounded,
                            "نوع السند",
                            widget.documentType,
                          ),
                        if (widget.furnitureStatus.isNotEmpty)
                          infoTile(
                            Icons.chair_rounded,
                            "حالة التأثيث",
                            widget.furnitureStatus,
                          ),
                      ],
                    ),
                  ),

                  const SizedBox(height: 30),

                  Align(
                    alignment: Alignment.centerRight,
                    child: Text(
                      "وصف العقار",
                      textAlign: TextAlign.right,
                      style: TextStyle(
                        fontSize: AqarText.detailsSectionTitle(context),
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),

                  const SizedBox(height: 15),

                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(22),
                    decoration: BoxDecoration(
                      color: Theme.of(context).brightness == Brightness.dark
                          ? const Color(0xff1A2434)
                          : Colors.white,
                      borderRadius: BorderRadius.circular(22),
                      border: Border.all(
                        color: const Color(0xffC5A16B).withValues(alpha: .20),
                      ),
                    ),
                    child: Row(
                      textDirection: TextDirection.rtl,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                          width: 5,
                          height: expandedDescription ? 180 : 120,
                          decoration: BoxDecoration(
                            color: const Color(0xffC5A16B),
                            borderRadius: BorderRadius.circular(20),
                          ),
                        ),
                        const SizedBox(width: 18),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                textDirection: TextDirection.rtl,
                                children: [
                                  Icon(
                                    Icons.description_rounded,
                                    color: Color(0xffC5A16B),
                                    size: AqarSizes.detailsTopIcon(context),
                                  ),
                                  SizedBox(width: 8),
                                  Text(
                                    "تفاصيل العقار",
                                    style: TextStyle(
                                      color: Color(0xffC5A16B),
                                      fontSize: AqarText.detailsSubTitle(
                                        context,
                                      ),
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 18),
                              Text(
                                widget.description.isEmpty
                                    ? "لا يوجد وصف لهذا العقار."
                                    : widget.description,
                                textAlign: TextAlign.right,
                                style: TextStyle(
                                  color: Theme.of(context).brightness ==
                                          Brightness.dark
                                      ? Colors.white
                                      : const Color(0xFF0F172A),
                                  fontSize: AqarText.detailsBody(context),
                                  height: 1.9,
                                ),
                                maxLines: expandedDescription ? null : 5,
                                overflow: expandedDescription
                                    ? null
                                    : TextOverflow.ellipsis,
                              ),
                              if (widget.description.length > 150)
                                Align(
                                  alignment: Alignment.centerLeft,
                                  child: TextButton.icon(
                                    onPressed: () {
                                      setState(() {
                                        expandedDescription =
                                            !expandedDescription;
                                      });
                                    },
                                    icon: Icon(
                                      expandedDescription
                                          ? Icons.keyboard_arrow_up_rounded
                                          : Icons.keyboard_arrow_down_rounded,
                                      color: const Color(0xffC5A16B),
                                    ),
                                    label: Text(
                                      expandedDescription
                                          ? "إخفاء"
                                          : "عرض المزيد",
                                      style: const TextStyle(
                                        color: Color(0xffC5A16B),
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),

                  const SizedBox(height: 20),

                  Align(
                    alignment: Alignment.centerRight,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      textDirection: TextDirection.rtl,
                      children: [
                        Icon(
                          Icons.workspace_premium_rounded,
                          color: Color(0xffC5A16B),
                          size: AqarSizes.detailsTopIcon(context),
                        ),
                        SizedBox(width: 10),
                        Text(
                          "المميزات",
                          style: TextStyle(
                            fontSize: AqarText.detailsSectionTitle(context),
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ],
                    ),
                  ),

                  const SizedBox(height: 18),

                  Container(
                    width: double.infinity,
                    clipBehavior: Clip.antiAlias,
                    decoration: BoxDecoration(
                      color: Theme.of(context).brightness == Brightness.dark
                          ? const Color(0xff1E293B)
                          : Colors.white,
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(
                        color: const Color(0xffC5A16B).withValues(alpha: .20),
                      ),
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: widget.features.asMap().entries.map((entry) {
                        IconData icon = Icons.check_circle_outline;
                        final text = entry.value.toString();

                        if (text.contains("مسبح")) {
                          icon = Icons.pool_rounded;
                        } else if (text.contains("حديقة")) {
                          icon = Icons.park_rounded;
                        } else if (text.contains("مصعد")) {
                          icon = Icons.elevator_rounded;
                        } else if (text.contains("كراج")) {
                          icon = Icons.garage_rounded;
                        } else if (text.contains("مطبخ")) {
                          icon = Icons.kitchen_rounded;
                        } else if (text.contains("كاميرا")) {
                          icon = Icons.videocam_rounded;
                        } else if (text.contains("مكيف")) {
                          icon = Icons.ac_unit_rounded;
                        } else if (text.contains("شرفة")) {
                          icon = Icons.balcony_rounded;
                        } else if (text.contains("أمن")) {
                          icon = Icons.security_rounded;
                        }

                        return Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 10,
                              ),
                              child: Row(
                                textDirection: TextDirection.rtl,
                                children: [
                                  Icon(
                                    icon,
                                    color: const Color(0xffC5A16B),
                                    size: 18,
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Text(
                                      text,
                                      textAlign: TextAlign.right,
                                      style: TextStyle(
                                        color: Theme.of(context).brightness ==
                                                Brightness.dark
                                            ? Colors.white
                                            : const Color(0xFF0F172A),
                                        fontSize: AqarText.featureText(context),
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                  Icon(
                                    Icons.check_rounded,
                                    color: Theme.of(context).brightness ==
                                            Brightness.dark
                                        ? Colors.white38
                                        : const Color(0xFF94A3B8),
                                    size: 16,
                                  ),
                                ],
                              ),
                            ),
                            if (entry.key < widget.features.length - 1)
                              Divider(
                                height: 1,
                                thickness: 1,
                                indent: 14,
                                endIndent: 14,
                                color: Theme.of(context).brightness ==
                                        Brightness.dark
                                    ? Colors.white.withValues(alpha: .08)
                                    : const Color(0xFFE2E8F0),
                              ),
                          ],
                        );
                      }).toList(),
                    ),
                  ),

                  const SizedBox(height: 30),

                  // ===============================
                  // 📍 موقع العقار
                  // ===============================
                  if (widget.latitude >= -90 &&
                      widget.latitude <= 90 &&
                      widget.longitude >= -180 &&
                      widget.longitude <= 180 &&
                      !(widget.latitude == 0 && widget.longitude == 0)) ...[
                    Align(
                      alignment: Alignment.centerRight,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        textDirection: TextDirection.rtl,
                        children: [
                          Icon(
                            Icons.location_on_rounded,
                            color: Color(0xffC5A16B),
                            size: AqarSizes.detailsTopIcon(context),
                          ),
                          SizedBox(width: 10),
                          Text(
                            "موقع العقار على الخريطة",
                            style: TextStyle(
                              fontSize: AqarText.detailsSectionTitle(context),
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 18),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 16,
                      ),
                      decoration: BoxDecoration(
                        color: Theme.of(context).brightness == Brightness.dark
                            ? const Color(0xff1E293B)
                            : Colors.white,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(
                          color: const Color(0xffC5A16B).withValues(alpha: .20),
                        ),
                      ),
                      child: Column(
                        children: [
                          // المدينة
                          _PropertyLocationRow(
                            icon: Icons.location_city_rounded,
                            label: "المدينة",
                            value: widget.city.trim().isNotEmpty
                                ? widget.city
                                : "غير محدد",
                          ),

                          if (widget.areaName.trim().isNotEmpty) ...[
                            const SizedBox(height: 12),

                            Divider(
                              height: 1,
                              color: Theme.of(context).brightness ==
                                      Brightness.dark
                                  ? Colors.white.withValues(alpha: .06)
                                  : const Color(0xFFE2E8F0),
                            ),

                            const SizedBox(height: 12),

                            // المنطقة
                            _PropertyLocationRow(
                              icon: Icons.holiday_village_rounded,
                              label: "المنطقة",
                              value: widget.areaName,
                            ),
                          ],

                          if (widget.landmark.trim().isNotEmpty) ...[
                            const SizedBox(height: 12),

                            Divider(
                              height: 1,
                              color: Theme.of(context).brightness ==
                                      Brightness.dark
                                  ? Colors.white.withValues(alpha: .06)
                                  : const Color(0xFFE2E8F0),
                            ),

                            const SizedBox(height: 12),

                            // أقرب نقطة دالة
                            _PropertyLocationRow(
                              icon: Icons.near_me_rounded,
                              label: "أقرب نقطة دالة",
                              value: widget.landmark,
                            ),
                          ],

                          const SizedBox(height: 16),

                          SizedBox(
                            width: double.infinity,
                            height: 48,
                            child: OutlinedButton.icon(
                              onPressed: () {
                                final location = PropertyLocation(
                                  city: widget.city,
                                  district: widget.areaName,
                                  landmark: widget.landmark,
                                  latitude: widget.latitude,
                                  longitude: widget.longitude,
                                );

                                Navigator.of(context).push(
                                  MaterialPageRoute(
                                    builder: (_) => PropertyLocationScreen(
                                      location: location,
                                      propertyTitle: widget.title,
                                    ),
                                  ),
                                );
                              },
                              icon: Icon(
                                Icons.map_rounded,
                                size: AqarSizes.propertyPriceIcon(context),
                              ),
                              label: Text(
                                "عرض الموقع على الخريطة",
                                style: TextStyle(
                                  fontSize: AqarText.mapButton(context),
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              style: OutlinedButton.styleFrom(
                                foregroundColor: const Color(0xffC5A16B),
                                side: BorderSide(
                                  color: const Color(
                                    0xffC5A16B,
                                  ).withValues(alpha: .45),
                                ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(
                                    AqarSizes.featureRadius(context),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 30),
                  ],

                  // =====================================================
                  // معلومات الناشر - تظهر لجميع المستخدمين
                  // =====================================================
                  Align(
                    alignment: Alignment.centerRight,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      textDirection: TextDirection.rtl,
                      children: [
                        Icon(
                          Icons.account_circle_rounded,
                          color: Color(0xffC5A16B),
                          size: AqarSizes.detailsTopIcon(context),
                        ),
                        SizedBox(width: 10),
                        Text(
                          "معلومات الناشر",
                          style: TextStyle(
                            color:
                                Theme.of(context).brightness == Brightness.dark
                                    ? Colors.white
                                    : const Color(0xFF0F172A),
                            fontSize: AqarText.detailsSectionTitle(context),
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ],
                    ),
                  ),

                  const SizedBox(height: 12),

                  _buildPublisherCard(),

                  // =====================================================
                  // معلومات إضافية خاصة بالأدمن فقط
                  // =====================================================
                  if (isAdmin) ...[
                    const SizedBox(height: 14),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 14,
                      ),
                      decoration: BoxDecoration(
                        color: Theme.of(context).brightness == Brightness.dark
                            ? const Color(0xff1E293B)
                            : Colors.white,
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(
                          color: const Color(0xffC5A16B).withValues(alpha: .18),
                        ),
                      ),
                      child: Column(
                        children: [
                          const Row(
                            textDirection: TextDirection.rtl,
                            children: [
                              Icon(
                                Icons.admin_panel_settings_rounded,
                                color: Color(0xffC5A16B),
                                size: 18,
                              ),
                              SizedBox(width: 7),
                              Text(
                                "معلومات الإدارة",
                                style: TextStyle(
                                  color: Color(0xffC5A16B),
                                  fontSize: 14,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          infoTile(
                            Icons.email_rounded,
                            "البريد الإلكتروني",
                            widget.publisherEmail,
                          ),
                          infoTile(
                            Icons.badge_rounded,
                            "UID",
                            widget.publisherUid,
                          ),
                        ],
                      ),
                    ),
                  ],

                  const SizedBox(height: 30),

                  StreamBuilder<QuerySnapshot>(
                    stream: _comments,
                    builder: (context, snapshot) {
                      final isDark =
                          Theme.of(context).brightness == Brightness.dark;
                      int count = 0;

                      if (snapshot.hasData) {
                        count = snapshot.data!.docs.where((doc) {
                          final data = doc.data() as Map<String, dynamic>;

                          return data["isHidden"] != true;
                        }).length;
                      }

                      return GestureDetector(
                        onTap: () {
                          setState(() {
                            showComments = !showComments;
                          });
                        },
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              textDirection: TextDirection.rtl,
                              children: [
                                const Icon(
                                  Icons.forum_rounded,
                                  color: Color(0xffC5A16B),
                                  size: 28,
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Text(
                                    "التعليقات",
                                    textAlign: TextAlign.right,
                                    style: TextStyle(
                                      fontSize: AqarText.detailsSectionTitle(
                                        context,
                                      ),
                                      fontWeight: FontWeight.bold,
                                      color: isDark
                                          ? Colors.white
                                          : const Color(0xFF0F172A),
                                    ),
                                  ),
                                ),
                                AnimatedRotation(
                                  turns: showComments ? .5 : 0,
                                  duration: const Duration(milliseconds: 250),
                                  child: const Icon(
                                    Icons.keyboard_arrow_down_rounded,
                                    color: Color(0xffC5A16B),
                                    size: 30,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            Container(
                              width: double.infinity,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 10,
                              ),
                              decoration: BoxDecoration(
                                color: isDark
                                    ? const Color(0xff1E293B)
                                    : Colors.white,
                                borderRadius: BorderRadius.circular(12),
                                border: isDark
                                    ? null
                                    : Border.all(
                                        color: const Color(0xFFE2E8F0)),
                              ),
                              child: Row(
                                textDirection: TextDirection.rtl,
                                children: [
                                  Expanded(
                                    child: Text(
                                      "$count ${count == 1 ? "تعليق" : "تعليقات"}",
                                      textAlign: TextAlign.right,
                                      style: TextStyle(
                                        color: isDark
                                            ? Colors.white70
                                            : const Color(0xFF475569),
                                        fontSize: AqarText.body(context),
                                        fontWeight: FontWeight.w500,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  Text(
                                    showComments
                                        ? "إخفاء التعليقات"
                                        : "عرض التعليقات",
                                    style: const TextStyle(
                                      color: Color(0xffC5A16B),
                                      fontSize: 15,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 12),
                            Container(
                              width: double.infinity,
                              height: 1,
                              color: isDark
                                  ? Colors.white12
                                  : const Color(0xFFE2E8F0),
                            ),
                          ],
                        ),
                      );
                    },
                  ),

                  const SizedBox(height: 15),
                  if (allowComments)
                    Container(
                      padding: EdgeInsets.all(
                        MediaQuery.of(context).size.width < 360 ? 8 : 12,
                      ),
                      decoration: BoxDecoration(
                        color: Theme.of(context).brightness == Brightness.dark
                            ? const Color(0xff1E293B)
                            : Colors.white,
                        borderRadius: BorderRadius.circular(24),
                        border: Border.all(
                          color: const Color(0xffC5A16B).withValues(alpha: .25),
                        ),
                        boxShadow: [
                          BoxShadow(
                            color:
                                Theme.of(context).brightness == Brightness.dark
                                    ? Colors.black26
                                    : Colors.black.withValues(alpha: .05),
                            blurRadius: 16,
                            offset: const Offset(0, 6),
                          ),
                        ],
                      ),
                      child: Row(
                        textDirection: TextDirection.rtl,
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          // صورة المستخدم
                          Builder(
                            builder: (context) {
                              final user = FirebaseAuth.instance.currentUser;

                              // المستخدم ضيف
                              if (user == null) {
                                return CircleAvatar(
                                  radius:
                                      MediaQuery.of(context).size.width < 360
                                          ? 18
                                          : 22,
                                  backgroundColor: Color(0xffC5A16B),
                                  child: Icon(
                                    Icons.person_outline_rounded,
                                    color: Colors.black,
                                  ),
                                );
                              }

                              // المستخدم مسجل الدخول
                              return FutureBuilder<DocumentSnapshot>(
                                future: DocumentReadCache.instance
                                    .get('users/${user.uid}'),
                                builder: (context, snapshot) {
                                  String photo = "";

                                  if (snapshot.hasData &&
                                      snapshot.data!.exists) {
                                    final data = snapshot.data!.data()
                                        as Map<String, dynamic>?;

                                    photo =
                                        (data?["photoUrl"] ?? "").toString();
                                  }

                                  return CircleAvatar(
                                    radius:
                                        MediaQuery.of(context).size.width < 360
                                            ? 18
                                            : 22,
                                    backgroundColor: const Color(0xffC5A16B),
                                    backgroundImage: photo.isNotEmpty
                                        ? CachedNetworkImageProvider(photo)
                                        : null,
                                    child: photo.isEmpty
                                        ? const Icon(
                                            Icons.person,
                                            color: Colors.black,
                                          )
                                        : null,
                                  );
                                },
                              );
                            },
                          ),

                          SizedBox(
                            width: MediaQuery.of(context).size.width < 360
                                ? 8
                                : 12,
                          ),

                          // حقل الكتابة
                          Expanded(
                            child: Container(
                              decoration: BoxDecoration(
                                color: Theme.of(context).brightness ==
                                        Brightness.dark
                                    ? const Color(0xff0F172A)
                                    : const Color(0xFFF8FAFC),
                                borderRadius: BorderRadius.circular(20),
                              ),
                              child: TextField(
                                controller: commentController,
                                minLines: 1,
                                maxLines: 4,
                                textDirection: TextDirection.rtl,
                                textAlign: TextAlign.right,
                                textInputAction: TextInputAction.newline,
                                style: TextStyle(
                                  color: Theme.of(context).brightness ==
                                          Brightness.dark
                                      ? Colors.white
                                      : const Color(0xFF0F172A),
                                  fontSize: 15,
                                ),
                                decoration: InputDecoration(
                                  hintText: "شارك رأيك حول هذا العقار",
                                  hintStyle: TextStyle(
                                    color: Theme.of(context).brightness ==
                                            Brightness.dark
                                        ? Colors.white.withValues(alpha: .45)
                                        : const Color(0xFF94A3B8),
                                  ),
                                  border: InputBorder.none,
                                  contentPadding: const EdgeInsets.symmetric(
                                    horizontal: 18,
                                    vertical: 16,
                                  ),
                                  prefixIcon:
                                      MediaQuery.of(context).size.width < 380
                                          ? null
                                          : const Icon(
                                              Icons.mode_comment_outlined,
                                              color: Color(0xffC5A16B),
                                            ),
                                ),
                              ),
                            ),
                          ),

                          SizedBox(
                            width: MediaQuery.of(context).size.width < 360
                                ? 8
                                : 12,
                          ),

                          // زر الإرسال
                          Container(
                            width: AqarSizes.detailsTopButton(context),
                            height: AqarSizes.detailsTopButton(context),
                            decoration: const BoxDecoration(
                              color: Color(0xffC5A16B),
                              shape: BoxShape.circle,
                            ),
                            child: Material(
                              color: Colors.transparent,
                              child: InkWell(
                                customBorder: const CircleBorder(),
                                onTap: sendComment,
                                child: Icon(
                                  Icons.send_rounded,
                                  color: Colors.black,
                                  size: AqarSizes.detailsTopIcon(context),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    )
                  else
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 16,
                      ),
                      decoration: BoxDecoration(
                        color: Theme.of(context).brightness == Brightness.dark
                            ? const Color(0xff1E293B)
                            : Colors.white,
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(
                          color: Theme.of(context).brightness == Brightness.dark
                              ? Colors.white.withValues(alpha: .08)
                              : const Color(0xFFE2E8F0),
                        ),
                      ),
                      child: Row(
                        textDirection: TextDirection.rtl,
                        children: [
                          Icon(
                            Icons.comments_disabled_rounded,
                            color:
                                Theme.of(context).brightness == Brightness.dark
                                    ? Colors.white54
                                    : const Color(0xFF94A3B8),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              "التعليقات متوقفة حاليًا من إدارة التطبيق",
                              textAlign: TextAlign.right,
                              style: TextStyle(
                                color: Theme.of(context).brightness ==
                                        Brightness.dark
                                    ? Colors.white60
                                    : const Color(0xFF64748B),
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),

                  const SizedBox(height: 20),

                  StreamBuilder<QuerySnapshot>(
                    stream: _comments,
                    builder: (context, snapshot) {
                      if (!snapshot.hasData) {
                        return const Center(child: CircularProgressIndicator());
                      }

                      final docs = snapshot.data!.docs
                          .where((d) => (d.data() as Map<String, dynamic>)
                              .containsKey('createdAt'))
                          .toList();
                      docs.sort((a, b) {
                        final x =
                            (a.data() as Map<String, dynamic>)['createdAt'];
                        final y =
                            (b.data() as Map<String, dynamic>)['createdAt'];
                        if (x is Timestamp && y is Timestamp) {
                          final c = y.compareTo(x);
                          if (c != 0) return c;
                        } else if (x == null && y != null) {
                          return 1;
                        } else if (x != null && y == null) {
                          return -1;
                        }
                        return b.id.compareTo(a.id);
                      });

                      if (docs.isEmpty) {
                        return const Center(
                          child: Padding(
                            padding: EdgeInsets.all(20),
                            child: Text(
                              "لا توجد تعليقات حتى الآن",
                              style: TextStyle(color: Colors.grey),
                            ),
                          ),
                        );
                      }

                      if (!showComments) {
                        return const SizedBox();
                      }

                      return Column(
                        children: [
                          ListView.builder(
                            shrinkWrap: true,
                            physics: const NeverScrollableScrollPhysics(),
                            itemCount: docs.length,
                            itemBuilder: (context, index) {
                              final data =
                                  docs[index].data() as Map<String, dynamic>;

                              if (data["isHidden"] == true) {
                                return const SizedBox();
                              }

                              return commentItem(data, docs[index].id);
                            },
                          ),
                          if (docs.length >= _commentsLimit)
                            Padding(
                              padding: const EdgeInsets.only(top: 8),
                              child: TextButton(
                                onPressed: () {
                                  setState(() {
                                    _commentsLimit += 30;
                                    _comments = _buildCommentsStream();
                                  });
                                },
                                child: const Text(
                                  'عرض المزيد من التعليقات',
                                  style: TextStyle(
                                    color: Color(0xffC5A16B),
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ),
                            ),
                        ],
                      );
                    },
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget detailRow(IconData icon, String title, String value) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Row(
      children: [
        Icon(
          icon,
          color: const Color(0xffC5A16B),
          size: AqarSizes.detailsTopIcon(context),
        ),
        const SizedBox(width: 15),
        Expanded(
          child: Text(
            title,
            style: TextStyle(
              color: isDark ? Colors.white70 : Colors.black54,
              fontSize: AqarText.body(context),
            ),
          ),
        ),
        Text(
          value,
          style: TextStyle(
            color: isDark ? Colors.white : const Color(0xFF0F172A),
            fontSize: 16,
            fontWeight: FontWeight.bold,
          ),
        ),
      ],
    );
  }

  Widget detailDivider() {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child:
          Divider(color: isDark ? Colors.white24 : Colors.black12, height: 1),
    );
  }
}

class _PropertyLocationRow extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;

  const _PropertyLocationRow({
    required this.icon,
    required this.label,
    required this.value,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Row(
      textDirection: TextDirection.rtl,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Container(
          width: 42,
          height: 42,
          decoration: BoxDecoration(
            color: isDark ? const Color(0xff0F172A) : const Color(0xFFF1F5F9),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: const Color(0xffC5A16B).withValues(alpha: .15),
            ),
          ),
          child: Icon(icon, color: const Color(0xffC5A16B), size: 20),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                textAlign: TextAlign.right,
                style: TextStyle(
                  color: isDark ? Colors.white54 : Colors.black54,
                  fontSize: 11,
                  fontWeight: FontWeight.w500,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                value,
                textAlign: TextAlign.right,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: isDark ? Colors.white : const Color(0xFF0F172A),
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _PropertyPhotoGalleryScreen extends StatefulWidget {
  final List images;
  final String imageUrl;
  final String propertyType;
  final int initialIndex;

  const _PropertyPhotoGalleryScreen({
    required this.images,
    required this.imageUrl,
    required this.propertyType,
    required this.initialIndex,
  });

  @override
  State<_PropertyPhotoGalleryScreen> createState() =>
      _PropertyPhotoGalleryScreenState();
}

class _PropertyPhotoGalleryScreenState
    extends State<_PropertyPhotoGalleryScreen> {
  late final PageController _pageController;

  @override
  void initState() {
    super.initState();
    _pageController = PageController(initialPage: widget.initialIndex);
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        children: [
          PhotoViewGallery.builder(
            itemCount: widget.images.isEmpty ? 1 : widget.images.length,
            pageController: _pageController,
            builder: (context, index) {
              final galleryUrl = widget.images.isEmpty
                  ? PropertyDefaultImages.resolveDisplayImage(
                      images: widget.images,
                      imageUrl: widget.imageUrl,
                      propertyType: widget.propertyType,
                    )
                  : widget.images[index].toString();
              return PhotoViewGalleryPageOptions(
                imageProvider: galleryUrl.startsWith('assets/')
                    ? AssetImage(galleryUrl)
                    : CachedNetworkImageProvider(
                        galleryUrl,
                        maxWidth: 1600,
                      ) as ImageProvider,
                minScale: PhotoViewComputedScale.contained,
                maxScale: PhotoViewComputedScale.covered * 3,
              );
            },
            backgroundDecoration: const BoxDecoration(color: Colors.black),
          ),
          SafeArea(
            child: Align(
              alignment: Alignment.topLeft,
              child: IconButton(
                icon: const Icon(
                  Icons.close,
                  color: Colors.white,
                  size: 30,
                ),
                onPressed: () {
                  Navigator.pop(context);
                },
              ),
            ),
          ),
        ],
      ),
    );
  }
}
