import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

/// Extensible campaign categories supported by Aqar Al-Anbar Stories & Campaigns.
enum CampaignType {
  officeInvite('office_invite', 'دعوة مكاتب عقارية', Icons.storefront_rounded),
  venueBookingInvite(
    'venue_booking_invite',
    'دعوة أماكن وحجوزات',
    Icons.villa_rounded,
  ),
  joinRepresentative(
    'join_representative',
    'انضمام كمندوب عقاري',
    Icons.badge_rounded,
  ),
  joinOffice('join_office', 'انضمام كمكتب عقاري', Icons.business_rounded),
  joinMarketerFuture(
    'join_marketer_future',
    'انضمام كمسوّق عقاري (مستقبلي)',
    Icons.campaign_rounded,
  ),
  commercialAd(
    'commercial_ad',
    'إعلان تجاري / استثماري',
    Icons.apartment_rounded,
  ),
  appGuidance(
    'app_guidance',
    'دعوة توجيهية داخل التطبيق',
    Icons.explore_rounded,
  ),
  seasonalAlert(
    'seasonal_alert',
    'حملة موسمية / تنبيه',
    Icons.celebration_rounded,
  ),
  custom('custom', 'نوع مخصص', Icons.auto_awesome_rounded);

  const CampaignType(this.key, this.labelAr, this.icon);
  final String key;
  final String labelAr;
  final IconData icon;

  static CampaignType fromKey(String? raw) {
    final normalized = (raw ?? '').trim().toLowerCase();
    for (final v in values) {
      if (v.key == normalized) return v;
    }
    return CampaignType.custom;
  }
}

/// Lifecycle status of a campaign.
enum CampaignStatus {
  draft('draft', 'مسودة', Color(0xFF64748B)),
  scheduled('scheduled', 'مجدولة', Color(0xFF2563EB)),
  published('published', 'منشورة', Color(0xFF16A34A)),
  paused('paused', 'متوقفة', Color(0xFFD97706)),
  ended('ended', 'منتهية', Color(0xFF7C3AED)),
  archived('archived', 'مؤرشفة', Color(0xFF475569));

  const CampaignStatus(this.key, this.labelAr, this.color);
  final String key;
  final String labelAr;
  final Color color;

  static CampaignStatus fromKey(String? raw) {
    final normalized = (raw ?? '').trim().toLowerCase();
    for (final v in values) {
      if (v.key == normalized) return v;
    }
    return CampaignStatus.draft;
  }
}

/// Admin-selectable placement slots across the app (starting with HomeScreen).
enum CampaignPlacement {
  afterCategories('after_categories', 'بعد قسم التصنيفات'),
  afterBanners('after_banners', 'بعد البنرات الرئيسية'),
  afterFeaturedProperties(
    'after_featured_properties',
    'بعد العقارات المميزة',
  ),
  afterLatestProperties('after_latest_properties', 'بعد أحدث العقارات'),
  afterMostViewed('after_most_viewed', 'بعد الأكثر مشاهدة'),
  afterPropertyRequests('after_property_requests', 'بعد طلبات العقارات'),
  afterFeaturedOffices('after_featured_offices', 'بعد المكاتب المميزة'),
  beforeWhyAqar('before_why_aqar', 'قبل قسم لماذا عقارات الانبار'),
  dedicatedSection('dedicated_section', 'قسم الحملات المخصص');

  const CampaignPlacement(this.key, this.labelAr);
  final String key;
  final String labelAr;

  static CampaignPlacement fromKey(String? raw) {
    final normalized = (raw ?? '').trim().toLowerCase();
    for (final v in values) {
      if (v.key == normalized) return v;
    }
    return CampaignPlacement.afterFeaturedProperties;
  }
}

/// Audience targeting segments grounded in real app user states.
enum CampaignAudience {
  all('all', 'جميع المستخدمين'),
  guestsOnly('guests_only', 'الزوار غير المسجلين'),
  signedInOnly('signed_in_only', 'المستخدمون المسجلون'),
  officeOwners('office_owners', 'أصحاب المكاتب العقارية'),
  venueOwners('venue_owners', 'أصحاب الأماكن والحجوزات'),
  representatives('representatives', 'المندوبون العقاريون');

  const CampaignAudience(this.key, this.labelAr);
  final String key;
  final String labelAr;

  static CampaignAudience fromKey(String? raw) {
    final normalized = (raw ?? '').trim().toLowerCase();
    for (final v in values) {
      if (v.key == normalized) return v;
    }
    return CampaignAudience.all;
  }
}

/// Real navigable actions wired to actual screens in Aqar Al-Anbar.
enum CampaignActionType {
  joinRepresentative(
    'join_representative',
    'فتح نموذج الانضمام كمندوب',
    needsTarget: false,
  ),
  joinOffice('join_office', 'فتح نموذج الانضمام كمكتب عقاري', needsTarget: false),
  addProperty('add_property', 'فتح صفحة إضافة عقار', needsTarget: false),
  propertyRequest(
    'property_request',
    'فتح صفحة طلب عقار',
    needsTarget: false,
  ),
  bookings('bookings', 'فتح قسم الحجوزات والأماكن', needsTarget: false),
  addVenue('add_venue', 'فتح نموذج إضافة مكان (شاليه/مزرعة/قاعة)', needsTarget: false),
  myVenues('my_venues', 'فتح أماكني في الحجوزات', needsTarget: false),
  propertyReels('property_reels', 'فتح قسم الريلز العقارية', needsTarget: false),
  bookingReels('booking_reels', 'فتح ريلز الحجوزات', needsTarget: false),
  officesDirectory(
    'offices_directory',
    'فتح دليل المكاتب العقارية',
    needsTarget: false,
  ),
  favorites('favorites', 'فتح المفضلة', needsTarget: false),
  allProperties('all_properties', 'فتح جميع العقارات', needsTarget: false),
  propertyDetails(
    'property_details',
    'فتح تفاصيل عقار محدد (ID)',
    needsTarget: true,
    targetHint: 'معرّف العقار (Property ID)',
  ),
  officeProfile(
    'office_profile',
    'فتح صفحة مكتب عقاري محدد (ID)',
    needsTarget: true,
    targetHint: 'معرّف المكتب (Office ID)',
  ),
  venueDetails(
    'venue_details',
    'فتح تفاصيل مكان حجز محدد (ID)',
    needsTarget: true,
    targetHint: 'معرّف المكان (Venue ID)',
  ),
  externalUrl(
    'external_url',
    'فتح رابط خارجي (HTTPS)',
    needsTarget: true,
    targetHint: 'https://example.com',
  ),
  whatsapp(
    'whatsapp',
    'التواصل عبر واتساب',
    needsTarget: true,
    targetHint: '9647XXXXXXXXX',
  ),
  futureComingSoon(
    'future_coming_soon',
    'صفحة مستقبلية (قريباً)',
    needsTarget: false,
  );

  const CampaignActionType(
    this.key,
    this.labelAr, {
    required this.needsTarget,
    this.targetHint,
  });

  final String key;
  final String labelAr;
  final bool needsTarget;
  final String? targetHint;

  static CampaignActionType fromKey(String? raw) {
    final normalized = (raw ?? '').trim().toLowerCase();
    for (final v in values) {
      if (v.key == normalized) return v;
    }
    return CampaignActionType.allProperties;
  }
}

/// Curated luxury gradient palettes harmonizing with Aqar Al-Anbar (#0F172A / #C5A16B / #F8FAFC).
enum CampaignThemePreset {
  navyGold(
    'navy_gold',
    'كحلي ملكي وذهبي (هوية التطبيق)',
    [Color(0xFF0F172A), Color(0xFF1E293B), Color(0xFF2B2418)],
    Color(0xFFC5A16B),
  ),
  royalSapphire(
    'royal_sapphire',
    'أزرق ياقوتي فاخر',
    [Color(0xFF0B2545), Color(0xFF134E8E), Color(0xFF1B6CA8)],
    Color(0xFFE2C28B),
  ),
  emeraldEstate(
    'emerald_estate',
    'زمردي عقاري',
    [Color(0xFF0B2E26), Color(0xFF124E3F), Color(0xFF1C6B56)],
    Color(0xFFD6B57C),
  ),
  warmBronze(
    'warm_bronze',
    'برونزي دافئ فاخر',
    [Color(0xFF2B1B12), Color(0xFF5A341C), Color(0xFF8C5327)],
    Color(0xFFF3D5A5),
  ),
  deepPlum(
    'deep_plum',
    'أرجواني داكن راقٍ',
    [Color(0xFF241136), Color(0xFF4A1D6B), Color(0xFF6B2A8F)],
    Color(0xFFE7C790),
  ),
  midnightTeal(
    'midnight_teal',
    'تركوازي ليلي',
    [Color(0xFF0D2833), Color(0xFF154A5E), Color(0xFF1E6E85)],
    Color(0xFFD9BC86),
  );

  const CampaignThemePreset(
    this.key,
    this.labelAr,
    this.gradientColors,
    this.accentColor,
  );

  final String key;
  final String labelAr;
  final List<Color> gradientColors;
  final Color accentColor;

  static CampaignThemePreset fromKey(String? raw) {
    final normalized = (raw ?? '').trim().toLowerCase();
    for (final v in values) {
      if (v.key == normalized) return v;
    }
    return CampaignThemePreset.navyGold;
  }
}

enum CampaignMediaType {
  image('image', 'صورة'),
  video('video', 'فيديو');

  const CampaignMediaType(this.key, this.labelAr);
  final String key;
  final String labelAr;

  static CampaignMediaType fromKey(String? raw) {
    return (raw ?? '').trim().toLowerCase() == 'video'
        ? CampaignMediaType.video
        : CampaignMediaType.image;
  }
}

/// Single slide inside a story campaign (supports image, video, or 3-image collage).
class CampaignSlide {
  const CampaignSlide({
    required this.id,
    required this.mediaType,
    required this.mediaUrl,
    this.thumbnailUrl,
    this.title,
    this.subtitle,
    this.badge,
    this.durationSeconds = 5,
    this.extraImageUrls = const [],
  });

  final String id;
  final CampaignMediaType mediaType;
  final String mediaUrl;
  final String? thumbnailUrl;
  final String? title;
  final String? subtitle;
  final String? badge;
  final int durationSeconds;
  final List<String> extraImageUrls;

  CampaignSlide copyWith({
    String? id,
    CampaignMediaType? mediaType,
    String? mediaUrl,
    String? thumbnailUrl,
    String? title,
    String? subtitle,
    String? badge,
    int? durationSeconds,
    List<String>? extraImageUrls,
  }) {
    return CampaignSlide(
      id: id ?? this.id,
      mediaType: mediaType ?? this.mediaType,
      mediaUrl: mediaUrl ?? this.mediaUrl,
      thumbnailUrl: thumbnailUrl ?? this.thumbnailUrl,
      title: title ?? this.title,
      subtitle: subtitle ?? this.subtitle,
      badge: badge ?? this.badge,
      durationSeconds: durationSeconds ?? this.durationSeconds,
      extraImageUrls: extraImageUrls ?? this.extraImageUrls,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'mediaType': mediaType.key,
      'mediaUrl': mediaUrl.trim(),
      if (thumbnailUrl != null && thumbnailUrl!.trim().isNotEmpty)
        'thumbnailUrl': thumbnailUrl!.trim(),
      if (title != null && title!.trim().isNotEmpty) 'title': title!.trim(),
      if (subtitle != null && subtitle!.trim().isNotEmpty)
        'subtitle': subtitle!.trim(),
      if (badge != null && badge!.trim().isNotEmpty) 'badge': badge!.trim(),
      'durationSeconds': durationSeconds.clamp(2, 30),
      if (extraImageUrls.isNotEmpty)
        'extraImageUrls': extraImageUrls
            .map((e) => e.trim())
            .where((e) => e.isNotEmpty)
            .toList(),
    };
  }

  factory CampaignSlide.fromMap(Map<String, dynamic> map, {int index = 0}) {
    final extras = <String>[];
    final rawExtras = map['extraImageUrls'];
    if (rawExtras is List) {
      for (final item in rawExtras) {
        final s = item?.toString().trim() ?? '';
        if (s.isNotEmpty) extras.add(s);
      }
    }
    return CampaignSlide(
      id: (map['id'] ?? 'slide_$index').toString(),
      mediaType: CampaignMediaType.fromKey(map['mediaType']?.toString()),
      mediaUrl: (map['mediaUrl'] ?? '').toString().trim(),
      thumbnailUrl: map['thumbnailUrl']?.toString().trim(),
      title: map['title']?.toString().trim(),
      subtitle: map['subtitle']?.toString().trim(),
      badge: map['badge']?.toString().trim(),
      durationSeconds:
          ((map['durationSeconds'] as num?)?.toInt() ?? 5).clamp(2, 30),
      extraImageUrls: extras,
    );
  }
}

/// Playback & visual settings for a campaign story card.
class CampaignPlaybackConfig {
  const CampaignPlaybackConfig({
    this.autoAdvance = true,
    this.pauseOnInteraction = true,
    this.showProgressBar = true,
    this.allowDismiss = false,
    this.tiltedCollage = false,
    this.defaultImageDurationSeconds = 5,
    this.maxVideoDurationSeconds = 15,
  });

  final bool autoAdvance;
  final bool pauseOnInteraction;
  final bool showProgressBar;
  final bool allowDismiss;
  final bool tiltedCollage;
  final int defaultImageDurationSeconds;
  final int maxVideoDurationSeconds;

  CampaignPlaybackConfig copyWith({
    bool? autoAdvance,
    bool? pauseOnInteraction,
    bool? showProgressBar,
    bool? allowDismiss,
    bool? tiltedCollage,
    int? defaultImageDurationSeconds,
    int? maxVideoDurationSeconds,
  }) {
    return CampaignPlaybackConfig(
      autoAdvance: autoAdvance ?? this.autoAdvance,
      pauseOnInteraction: pauseOnInteraction ?? this.pauseOnInteraction,
      showProgressBar: showProgressBar ?? this.showProgressBar,
      allowDismiss: allowDismiss ?? this.allowDismiss,
      tiltedCollage: tiltedCollage ?? this.tiltedCollage,
      defaultImageDurationSeconds:
          defaultImageDurationSeconds ?? this.defaultImageDurationSeconds,
      maxVideoDurationSeconds:
          maxVideoDurationSeconds ?? this.maxVideoDurationSeconds,
    );
  }

  Map<String, dynamic> toMap() => {
        'autoAdvance': autoAdvance,
        'pauseOnInteraction': pauseOnInteraction,
        'showProgressBar': showProgressBar,
        'allowDismiss': allowDismiss,
        'tiltedCollage': tiltedCollage,
        'defaultImageDurationSeconds': defaultImageDurationSeconds.clamp(2, 20),
        'maxVideoDurationSeconds': maxVideoDurationSeconds.clamp(3, 60),
      };

  factory CampaignPlaybackConfig.fromMap(Map<String, dynamic>? map) {
    if (map == null) return const CampaignPlaybackConfig();
    return CampaignPlaybackConfig(
      autoAdvance: map['autoAdvance'] != false,
      pauseOnInteraction: map['pauseOnInteraction'] != false,
      showProgressBar: map['showProgressBar'] != false,
      allowDismiss: map['allowDismiss'] == true,
      tiltedCollage: map['tiltedCollage'] != false,
      defaultImageDurationSeconds:
          ((map['defaultImageDurationSeconds'] as num?)?.toInt() ?? 5)
              .clamp(2, 20),
      maxVideoDurationSeconds:
          ((map['maxVideoDurationSeconds'] as num?)?.toInt() ?? 15)
              .clamp(3, 60),
    );
  }
}

/// Complete Promotional Story Campaign document stored in Firestore `promo_campaigns`.
class CampaignModel {
  const CampaignModel({
    required this.id,
    required this.internalName,
    required this.type,
    required this.title,
    this.subtitle = '',
    this.description = '',
    this.eyebrow = '',
    this.ctaText = 'اكتشف الآن',
    this.coverImageUrl = '',
    this.themePreset = CampaignThemePreset.navyGold,
    this.customTypeLabel = '',
    this.status = CampaignStatus.draft,
    this.placement = CampaignPlacement.afterFeaturedProperties,
    this.audience = CampaignAudience.all,
    this.targetRegion = '',
    this.priority = 10,
    this.actionType = CampaignActionType.allProperties,
    this.actionTarget = '',
    this.slides = const [],
    this.playback = const CampaignPlaybackConfig(),
    this.startAt,
    this.endAt,
    this.cooldownHours = 0,
    this.maxImpressionsPerUser = 0,
    this.impressionsCount = 0,
    this.opensCount = 0,
    this.clicksCount = 0,
    this.submissionsCount = 0,
    this.createdAt,
    this.updatedAt,
    this.createdByUid,
  });

  final String id;
  final String internalName;
  final CampaignType type;
  final String title;
  final String subtitle;
  final String description;
  final String eyebrow;
  final String ctaText;
  final String coverImageUrl;
  final CampaignThemePreset themePreset;
  final String customTypeLabel;
  final CampaignStatus status;
  final CampaignPlacement placement;
  final CampaignAudience audience;
  final String targetRegion;
  final int priority;
  final CampaignActionType actionType;
  final String actionTarget;
  final List<CampaignSlide> slides;
  final CampaignPlaybackConfig playback;
  final DateTime? startAt;
  final DateTime? endAt;
  final int cooldownHours;
  final int maxImpressionsPerUser;

  // Real tracked analytics (never fabricated)
  final int impressionsCount;
  final int opensCount;
  final int clicksCount;
  final int submissionsCount;

  final DateTime? createdAt;
  final DateTime? updatedAt;
  final String? createdByUid;

  String get displayTypeLabel =>
      type == CampaignType.custom && customTypeLabel.trim().isNotEmpty
          ? customTypeLabel.trim()
          : type.labelAr;

  double get ctrPercent =>
      impressionsCount > 0 ? (clicksCount / impressionsCount) * 100.0 : 0.0;

  /// Effective runtime status taking scheduling window into account.
  CampaignStatus effectiveStatus([DateTime? referenceNow]) {
    final now = referenceNow ?? DateTime.now();
    if (status == CampaignStatus.draft ||
        status == CampaignStatus.paused ||
        status == CampaignStatus.archived) {
      return status;
    }
    if (endAt != null && now.isAfter(endAt!)) {
      return CampaignStatus.ended;
    }
    if (startAt != null && now.isBefore(startAt!)) {
      return CampaignStatus.scheduled;
    }
    return status == CampaignStatus.scheduled
        ? CampaignStatus.published
        : status;
  }

  /// Validates campaign integrity before allowing Admin to publish.
  List<String> validateForPublish() {
    final errors = <String>[];
    if (internalName.trim().isEmpty) {
      errors.add('يرجى إدخال اسم داخلي للحملة.');
    }
    if (title.trim().isEmpty) {
      errors.add('يرجى إدخال عنوان العرض الرئيسي.');
    }
    if (ctaText.trim().isEmpty) {
      errors.add('يرجى إدخال نص الزر الرئيسي.');
    }
    if (slides.isEmpty && coverImageUrl.trim().isEmpty) {
      errors.add('يرجى إضافة شريحة واحدة على الأقل (صورة أو فيديو) أو صورة غلاف.');
    }
    for (int i = 0; i < slides.length; i++) {
      final url = slides[i].mediaUrl.trim();
      final uri = Uri.tryParse(url);
      if (url.isEmpty ||
          uri == null ||
          uri.scheme != 'https' ||
          uri.host.isEmpty) {
        errors.add('رابط الوسائط في الشريحة ${i + 1} غير صالح.');
      }
    }
    if (startAt != null && endAt != null && !endAt!.isAfter(startAt!)) {
      errors.add('تاريخ النهاية يجب أن يكون بعد تاريخ البداية.');
    }
    if (actionType.needsTarget) {
      final target = actionTarget.trim();
      if (target.isEmpty) {
        errors.add('يرجى تحديد الهدف المطلوب للإجراء (${actionType.labelAr}).');
      } else if (actionType == CampaignActionType.externalUrl) {
        final uri = Uri.tryParse(target);
        if (uri == null || uri.scheme != 'https' || uri.host.isEmpty) {
          errors.add('الرابط الخارجي غير صالح؛ يجب أن يبدأ بـ https://');
        }
      } else if (actionType == CampaignActionType.whatsapp) {
        final digits = target.replaceAll(RegExp(r'[^0-9]'), '');
        if (digits.length < 8) {
          errors.add('رقم واتساب غير صالح.');
        }
      }
    }
    return errors;
  }

  /// Returns effective slides list (falls back to coverImageUrl if slides is empty).
  List<CampaignSlide> get effectiveSlides {
    if (slides.isNotEmpty) return slides;
    if (coverImageUrl.trim().isNotEmpty) {
      return [
        CampaignSlide(
          id: 'cover_fallback',
          mediaType: CampaignMediaType.image,
          mediaUrl: coverImageUrl.trim(),
          title: title,
          subtitle: subtitle,
          durationSeconds: playback.defaultImageDurationSeconds,
        ),
      ];
    }
    return const [];
  }

  CampaignModel copyWith({
    String? id,
    String? internalName,
    CampaignType? type,
    String? title,
    String? subtitle,
    String? description,
    String? eyebrow,
    String? ctaText,
    String? coverImageUrl,
    CampaignThemePreset? themePreset,
    String? customTypeLabel,
    CampaignStatus? status,
    CampaignPlacement? placement,
    CampaignAudience? audience,
    String? targetRegion,
    int? priority,
    CampaignActionType? actionType,
    String? actionTarget,
    List<CampaignSlide>? slides,
    CampaignPlaybackConfig? playback,
    DateTime? startAt,
    DateTime? endAt,
    bool clearStartAt = false,
    bool clearEndAt = false,
    int? cooldownHours,
    int? maxImpressionsPerUser,
    int? impressionsCount,
    int? opensCount,
    int? clicksCount,
    int? submissionsCount,
    DateTime? createdAt,
    DateTime? updatedAt,
    String? createdByUid,
  }) {
    return CampaignModel(
      id: id ?? this.id,
      internalName: internalName ?? this.internalName,
      type: type ?? this.type,
      title: title ?? this.title,
      subtitle: subtitle ?? this.subtitle,
      description: description ?? this.description,
      eyebrow: eyebrow ?? this.eyebrow,
      ctaText: ctaText ?? this.ctaText,
      coverImageUrl: coverImageUrl ?? this.coverImageUrl,
      themePreset: themePreset ?? this.themePreset,
      customTypeLabel: customTypeLabel ?? this.customTypeLabel,
      status: status ?? this.status,
      placement: placement ?? this.placement,
      audience: audience ?? this.audience,
      targetRegion: targetRegion ?? this.targetRegion,
      priority: priority ?? this.priority,
      actionType: actionType ?? this.actionType,
      actionTarget: actionTarget ?? this.actionTarget,
      slides: slides ?? this.slides,
      playback: playback ?? this.playback,
      startAt: clearStartAt ? null : (startAt ?? this.startAt),
      endAt: clearEndAt ? null : (endAt ?? this.endAt),
      cooldownHours: cooldownHours ?? this.cooldownHours,
      maxImpressionsPerUser:
          maxImpressionsPerUser ?? this.maxImpressionsPerUser,
      impressionsCount: impressionsCount ?? this.impressionsCount,
      opensCount: opensCount ?? this.opensCount,
      clicksCount: clicksCount ?? this.clicksCount,
      submissionsCount: submissionsCount ?? this.submissionsCount,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      createdByUid: createdByUid ?? this.createdByUid,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'internalName': internalName.trim(),
      'type': type.key,
      'customTypeLabel': customTypeLabel.trim(),
      'title': title.trim(),
      'subtitle': subtitle.trim(),
      'description': description.trim(),
      'eyebrow': eyebrow.trim(),
      'ctaText': ctaText.trim(),
      'coverImageUrl': coverImageUrl.trim(),
      'themePreset': themePreset.key,
      'status': status.key,
      'placement': placement.key,
      'audience': audience.key,
      'targetRegion': targetRegion.trim(),
      'priority': priority,
      'actionType': actionType.key,
      'actionTarget': actionTarget.trim(),
      'slides': slides.map((s) => s.toMap()).toList(),
      'playback': playback.toMap(),
      'startAt': startAt != null ? Timestamp.fromDate(startAt!) : null,
      'endAt': endAt != null ? Timestamp.fromDate(endAt!) : null,
      'cooldownHours': cooldownHours.clamp(0, 720),
      'maxImpressionsPerUser': maxImpressionsPerUser.clamp(0, 1000),
      'impressionsCount': impressionsCount,
      'opensCount': opensCount,
      'clicksCount': clicksCount,
      'submissionsCount': submissionsCount,
      if (createdByUid != null) 'createdByUid': createdByUid,
    };
  }

  static DateTime? _parseDate(dynamic raw) {
    if (raw == null) return null;
    if (raw is Timestamp) return raw.toDate();
    if (raw is DateTime) return raw;
    if (raw is int) return DateTime.fromMillisecondsSinceEpoch(raw);
    if (raw is String) return DateTime.tryParse(raw);
    return null;
  }

  factory CampaignModel.fromMap(String id, Map<String, dynamic> map) {
    final parsedSlides = <CampaignSlide>[];
    final rawSlides = map['slides'];
    if (rawSlides is List) {
      for (var i = 0; i < rawSlides.length; i++) {
        final item = rawSlides[i];
        if (item is Map) {
          parsedSlides.add(
            CampaignSlide.fromMap(
              Map<String, dynamic>.from(item),
              index: i,
            ),
          );
        }
      }
    }
    return CampaignModel(
      id: id,
      internalName: (map['internalName'] ?? map['title'] ?? '').toString(),
      type: CampaignType.fromKey(map['type']?.toString()),
      customTypeLabel: (map['customTypeLabel'] ?? '').toString(),
      title: (map['title'] ?? '').toString(),
      subtitle: (map['subtitle'] ?? '').toString(),
      description: (map['description'] ?? '').toString(),
      eyebrow: (map['eyebrow'] ?? '').toString(),
      ctaText: ((map['ctaText'] ?? '').toString().trim().isEmpty)
          ? 'اكتشف الآن'
          : map['ctaText'].toString().trim(),
      coverImageUrl: (map['coverImageUrl'] ?? '').toString(),
      themePreset: CampaignThemePreset.fromKey(map['themePreset']?.toString()),
      status: CampaignStatus.fromKey(map['status']?.toString()),
      placement: CampaignPlacement.fromKey(map['placement']?.toString()),
      audience: CampaignAudience.fromKey(map['audience']?.toString()),
      targetRegion: (map['targetRegion'] ?? '').toString(),
      priority: (map['priority'] as num?)?.toInt() ?? 10,
      actionType: CampaignActionType.fromKey(map['actionType']?.toString()),
      actionTarget: (map['actionTarget'] ?? '').toString(),
      slides: parsedSlides,
      playback: CampaignPlaybackConfig.fromMap(
        map['playback'] is Map
            ? Map<String, dynamic>.from(map['playback'] as Map)
            : null,
      ),
      startAt: _parseDate(map['startAt']),
      endAt: _parseDate(map['endAt']),
      cooldownHours: (map['cooldownHours'] as num?)?.toInt() ?? 0,
      maxImpressionsPerUser:
          (map['maxImpressionsPerUser'] as num?)?.toInt() ?? 0,
      impressionsCount: (map['impressionsCount'] as num?)?.toInt() ?? 0,
      opensCount: (map['opensCount'] as num?)?.toInt() ?? 0,
      clicksCount: (map['clicksCount'] as num?)?.toInt() ?? 0,
      submissionsCount: (map['submissionsCount'] as num?)?.toInt() ?? 0,
      createdAt: _parseDate(map['createdAt']),
      updatedAt: _parseDate(map['updatedAt']),
      createdByUid: map['createdByUid']?.toString(),
    );
  }
}

/// Snapshot of current viewer profile used for audience eligibility filtering.
class CampaignViewerContext {
  const CampaignViewerContext({
    this.uid,
    this.isOfficeOwner = false,
    this.isVenueOwner = false,
    this.isRepresentative = false,
    this.region = '',
  });

  final String? uid;
  final bool isOfficeOwner;
  final bool isVenueOwner;
  final bool isRepresentative;
  final String region;

  bool get isSignedIn => uid != null && uid!.trim().isNotEmpty;
}
