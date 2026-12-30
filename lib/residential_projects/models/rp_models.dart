import 'package:flutter/material.dart';

class RpPalette {
  static const Color navy = Color(0xFF0F172A);
  static const Color gold = Color(0xFFC5A16B);
  static const Color pearl = Color(0xFFF8FAFC);

  // G61 Mandatory Neutral Gray Transparent Line Icon Palette
  static const Color iconLight = Color(0xFF64748B);
  static const Color iconDark = Color(0xFF94A3B8);
  static const Color iconOnDark = Color(0xFFCBD5E1);
  static const double iconSize = 20.0;

  static Color iconColor(BuildContext context) {
    return Theme.of(context).brightness == Brightness.dark
        ? iconDark
        : iconLight;
  }
}

class RpContactGuard {
  static String normalizeArabicDigits(String input) {
    final buf = StringBuffer();
    for (final code in input.runes) {
      if (code >= 0x0660 && code <= 0x0669) {
        buf.writeCharCode(0x30 + (code - 0x0660));
      } else if (code >= 0x06F0 && code <= 0x06F9) {
        buf.writeCharCode(0x30 + (code - 0x06F0));
      } else {
        buf.writeCharCode(code);
      }
    }
    return buf.toString();
  }

  static bool containsContactLeakage(String text, {String filename = ''}) {
    final cleaned = '$text $filename'
        .replaceAll(RegExp(r'[\u200B-\u200F\u202A-\u202E\uFEFF]'), '');
    final normalized = normalizeArabicDigits(cleaned);
    if (RegExp(r'[a-zA-Z0-9._%+-]+@[a-zA-Z0-9.-]+\.[a-zA-Z]{2,}',
            caseSensitive: false)
        .hasMatch(normalized)) {
      return true;
    }
    if (RegExp(
            r'(?:wa\.me|whatsapp\.com|api\.whatsapp|t\.me|telegram\.me|instagram\.com|facebook\.com|fb\.com|tiktok\.com|snapchat\.com|viber)',
            caseSensitive: false)
        .hasMatch(normalized)) {
      return true;
    }
    if (RegExp(
            r'(?:https?:\/\/|www\.)[^\s]+|\b[a-zA-Z0-9-]{2,}\.(?:com|net|org|iq|me|io|co|info|biz)\b',
            caseSensitive: false)
        .hasMatch(normalized)) {
      return true;
    }
    if (RegExp(r'(?:\+?964|00964|07)[0-9\s\-().*/•·—_|,]{7,18}')
        .hasMatch(normalized)) {
      return true;
    }
    if (RegExp(r'(?:صفر\s*سبع[ةه]|zero\s*seven)', caseSensitive: false)
        .hasMatch(normalized)) {
      return true;
    }
    return false;
  }
}

class RpLabels {
  static String projectStatus(String status) {
    switch (status) {
      case 'published':
        return 'منشور';
      case 'pending_review':
        return 'قيد المراجعة';
      case 'paused':
        return 'متوقف مؤقتاً';
      case 'hidden':
        return 'غير معروض';
      case 'archived':
        return 'مؤرشف';
      default:
        return 'مسودة';
    }
  }

  static String constructionStatus(String status) {
    switch (status) {
      case 'planning':
        return 'قيد التخطيط';
      case 'under_construction':
        return 'تحت الإنشاء';
      case 'available':
        return 'متاح للحجز أو الشراء';
      case 'completed':
        return 'مكتمل';
      case 'paused':
        return 'متوقف مؤقتاً';
      case 'hidden':
        return 'غير معروض';
      default:
        return 'تحت الإنشاء';
    }
  }

  static String unitStatus(String status) {
    switch (status) {
      case 'available':
        return 'متاحة';
      case 'requested':
        return 'عليها طلب';
      case 'temp_reserved':
        return 'محجوزة مؤقتاً';
      case 'pending_reservation_approval':
        return 'بانتظار اعتماد الحجز';
      case 'reserved':
        return 'محجوزة';
      case 'under_sale':
        return 'قيد البيع';
      case 'sold':
        return 'مباعة';
      case 'unlisted':
        return 'غير مطروحة';
      case 'paused':
        return 'متوقفة';
      default:
        return status;
    }
  }

  static String verificationStatus(String status) {
    switch (status) {
      case 'draft':
        return 'مسودة';
      case 'under_review':
        return 'قيد المراجعة';
      case 'needs_documents':
        return 'يحتاج استكمال مستندات';
      case 'verified':
        return 'موثّق';
      case 'rejected':
        return 'مرفوض';
      case 'suspended':
        return 'موقوف';
      case 'expired':
        return 'منتهي الصلاحية';
      default:
        return 'غير مقدم';
    }
  }

  static String verificationSource(String source) {
    switch (source) {
      case 'admin_direct':
        return 'توثيق مباشر من الإدارة';
      case 'owner_request':
        return 'طلب مقدم من المالك';
      default:
        return 'غير محدد';
    }
  }

  static String verificationDocType(String type) {
    switch (type) {
      case 'owner_identity':
        return 'هوية مالك المشروع أو الشركة المالكة';
      case 'company_registration':
        return 'وثيقة تسجيل الشركة / إجازة التأسيس';
      case 'land_deed':
        return 'سند ملكية الأرض أو مستند التخصيص';
      case 'investment_license':
        return 'إجازة الاستثمار';
      case 'building_permit':
        return 'إجازة البناء / الموافقات البلدية والهندسية';
      case 'approved_master_plan':
        return 'المخطط الرئيسي المصادق عليه';
      case 'official_authorization':
        return 'الوكالة أو التخويل الرسمي لممثل المالك';
      case 'completion_certificate':
        return 'مستند إكمال البناء أو الإشغال';
      case 'additional_document':
        return 'مستند إضافي مطلوب من الإدارة';
      default:
        return type;
    }
  }

  static String unitType(String type) {
    switch (type) {
      case 'apartment':
        return 'شقة';
      case 'villa':
        return 'فيلا';
      case 'house':
        return 'منزل';
      case 'land':
        return 'أرض';
      case 'shop':
        return 'محل تجاري';
      case 'office':
        return 'مكتب';
      default:
        return 'أخرى';
    }
  }

  static String requestType(String type) {
    switch (type) {
      case 'buy':
        return 'طلب شراء';
      case 'reserve':
        return 'طلب موعد معاينة';
      case 'viewing':
        return 'طلب معاينة';
      case 'quote':
        return 'طلب عرض سعر';
      default:
        return 'استفسار';
    }
  }

  static String appointmentType(String type) {
    switch (type) {
      case 'unit_viewing':
        return 'معاينة وحدة محددة';
      case 'project_discussion':
        return 'لقاء لمناقشة تفاصيل المشروع';
      case 'offer_or_purchase_discussion':
        return 'لقاء لمناقشة عرض أو شراء';
      default:
        return 'معاينة المشروع';
    }
  }

  static String appointmentStatus(String status) {
    switch (status) {
      case 'pending_review':
        return 'بانتظار مراجعة الإدارة';
      case 'confirmed':
        return 'تم تأكيد الموعد';
      case 'alternative_proposed':
        return 'تم اقتراح موعد بديل';
      case 'customer_confirmation_pending':
        return 'بانتظار موافقتك على الموعد البديل';
      case 'rescheduled':
        return 'تمت إعادة الجدولة';
      case 'completed':
        return 'تم اللقاء';
      case 'cancelled_by_customer':
        return 'ملغى من العميل';
      case 'cancelled_by_admin':
        return 'ملغى من الإدارة';
      case 'rejected':
        return 'مرفوض';
      case 'no_show':
        return 'لم يحضر';
      default:
        return status;
    }
  }
}

class RpProject {
  final String projectId;
  final String name;
  final String nameEn;
  final String commercialName;
  final String shortDescription;
  final String city;
  final String district;
  final String area;
  final String neighborhood;
  final String detailedAddress;
  final String nearestLandmark;
  final String mapUrl;
  final String projectType;
  final String description;
  final String constructionStatus;
  final String constructionStartYear;
  final String deliveryDate;
  final int completionPercentage;
  final String licenseNumber;
  final String developerName;
  final String developerDescription;
  final String contractorName;
  final String additionalInfo;
  final double totalLandArea;
  final int towersCount;
  final String elevatorsInfo;
  final String parkingInfo;
  final String generatorsInfo;
  final String energySystem;
  final String waterSystem;
  final String securitySystems;
  final String sharedServices;
  final String ownershipTerms;
  final String maintenanceDetails;
  final double startingPrice;
  final bool priceApproved;
  final bool legalDocsVerified;
  final List<String> existingAmenities;
  final List<String> plannedAmenities;
  final List<Map<String, dynamic>> paymentPlans;
  final List<Map<String, dynamic>> milestones;
  final List<Map<String, dynamic>> faqs;
  final String logoUrl;
  final String homeImageUrl;
  final String coverImageUrl;
  final List<String> mediaUrls;
  final List<Map<String, dynamic>> mediaItems;
  final List<Map<String, dynamic>> videos;
  final List<String> masterPlanUrls;
  final String masterPlanType;
  final double? latitude;
  final double? longitude;
  final String status;
  final bool isVisible;
  final bool managedByPlatformOnly;
  final int availableUnitsCount;
  final String verificationStatus;
  final String verificationNote;
  final String verificationSource;
  final String verificationReviewedByUid;
  final String verificationReviewedByName;
  final int? verificationReviewedAtMs;
  final int? verificationExpiresAtMs;

  bool get isVerified => verificationStatus == 'verified';

  const RpProject({
    required this.projectId,
    required this.name,
    this.nameEn = '',
    this.commercialName = '',
    this.shortDescription = '',
    this.city = 'الأنبار',
    this.district = '',
    this.area = '',
    this.neighborhood = '',
    this.detailedAddress = '',
    this.nearestLandmark = '',
    this.mapUrl = '',
    this.projectType = 'residential_complex',
    this.description = '',
    this.constructionStatus = 'under_construction',
    this.constructionStartYear = '',
    this.deliveryDate = '',
    this.completionPercentage = 0,
    this.licenseNumber = '',
    this.developerName = '',
    this.developerDescription = '',
    this.contractorName = '',
    this.additionalInfo = '',
    this.totalLandArea = 0,
    this.towersCount = 0,
    this.elevatorsInfo = '',
    this.parkingInfo = '',
    this.generatorsInfo = '',
    this.energySystem = '',
    this.waterSystem = '',
    this.securitySystems = '',
    this.sharedServices = '',
    this.ownershipTerms = '',
    this.maintenanceDetails = '',
    this.startingPrice = 0,
    this.priceApproved = false,
    this.legalDocsVerified = false,
    this.existingAmenities = const [],
    this.plannedAmenities = const [],
    this.paymentPlans = const [],
    this.milestones = const [],
    this.faqs = const [],
    this.logoUrl = '',
    this.homeImageUrl = '',
    this.coverImageUrl = '',
    this.mediaUrls = const [],
    this.mediaItems = const [],
    this.videos = const [],
    this.masterPlanUrls = const [],
    this.masterPlanType = 'image',
    this.latitude,
    this.longitude,
    this.status = 'draft',
    this.isVisible = false,
    this.managedByPlatformOnly = true,
    this.availableUnitsCount = 0,
    this.verificationStatus = 'not_submitted',
    this.verificationNote = '',
    this.verificationSource = '',
    this.verificationReviewedByUid = '',
    this.verificationReviewedByName = '',
    this.verificationReviewedAtMs,
    this.verificationExpiresAtMs,
  });

  factory RpProject.fromMap(Map<String, dynamic> m) {
    List<String> strList(dynamic v) =>
        v is List ? v.map((e) => e.toString()).toList() : const [];
    List<Map<String, dynamic>> mapList(dynamic v) => v is List
        ? v
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList()
        : const [];

    return RpProject(
      projectId: (m['projectId'] ?? '').toString(),
      name: (m['name'] ?? '').toString(),
      nameEn: (m['nameEn'] ?? '').toString(),
      commercialName: (m['commercialName'] ?? '').toString(),
      shortDescription: (m['shortDescription'] ?? '').toString(),
      city: (m['city'] ?? 'الأنبار').toString(),
      district: (m['district'] ?? '').toString(),
      area: (m['area'] ?? '').toString(),
      neighborhood: (m['neighborhood'] ?? '').toString(),
      detailedAddress: (m['detailedAddress'] ?? '').toString(),
      nearestLandmark: (m['nearestLandmark'] ?? '').toString(),
      mapUrl: (m['mapUrl'] ?? '').toString(),
      projectType: (m['projectType'] ?? 'residential_complex').toString(),
      description: (m['description'] ?? '').toString(),
      constructionStatus:
          (m['constructionStatus'] ?? 'under_construction').toString(),
      constructionStartYear: (m['constructionStartYear'] ?? '').toString(),
      deliveryDate: (m['deliveryDate'] ?? '').toString(),
      completionPercentage: (m['completionPercentage'] is num)
          ? (m['completionPercentage'] as num).toInt()
          : 0,
      licenseNumber: (m['licenseNumber'] ?? '').toString(),
      developerName: (m['developerName'] ?? '').toString(),
      developerDescription: (m['developerDescription'] ?? '').toString(),
      contractorName: (m['contractorName'] ?? '').toString(),
      additionalInfo: (m['additionalInfo'] ?? '').toString(),
      totalLandArea: (m['totalLandArea'] is num)
          ? (m['totalLandArea'] as num).toDouble()
          : 0,
      towersCount:
          (m['towersCount'] is num) ? (m['towersCount'] as num).toInt() : 0,
      elevatorsInfo: (m['elevatorsInfo'] ?? '').toString(),
      parkingInfo: (m['parkingInfo'] ?? '').toString(),
      generatorsInfo: (m['generatorsInfo'] ?? '').toString(),
      energySystem: (m['energySystem'] ?? '').toString(),
      waterSystem: (m['waterSystem'] ?? '').toString(),
      securitySystems: (m['securitySystems'] ?? '').toString(),
      sharedServices: (m['sharedServices'] ?? '').toString(),
      ownershipTerms: (m['ownershipTerms'] ?? '').toString(),
      maintenanceDetails: (m['maintenanceDetails'] ?? '').toString(),
      startingPrice: (m['startingPrice'] is num)
          ? (m['startingPrice'] as num).toDouble()
          : 0,
      priceApproved: m['priceApproved'] == true,
      legalDocsVerified: m['legalDocsVerified'] == true,
      existingAmenities: strList(m['existingAmenities']),
      plannedAmenities: strList(m['plannedAmenities']),
      paymentPlans: mapList(m['paymentPlans']),
      milestones: mapList(m['milestones']),
      faqs: mapList(m['faqs']),
      logoUrl: (m['logoUrl'] ?? '').toString(),
      homeImageUrl: (m['homeImageUrl'] ?? '').toString(),
      coverImageUrl: (m['coverImageUrl'] ?? '').toString(),
      mediaUrls: strList(m['mediaUrls']),
      mediaItems: mapList(m['mediaItems']),
      videos: mapList(m['videos']),
      masterPlanUrls: strList(m['masterPlanUrls']),
      masterPlanType: (m['masterPlanType'] ?? 'image').toString(),
      latitude: (m['latitude'] is num) ? (m['latitude'] as num).toDouble() : null,
      longitude:
          (m['longitude'] is num) ? (m['longitude'] as num).toDouble() : null,
      status: (m['status'] ?? 'draft').toString(),
      isVisible: m['isVisible'] == true,
      managedByPlatformOnly: m['managedByPlatformOnly'] == true,
      availableUnitsCount: (m['availableUnitsCount'] is num)
          ? (m['availableUnitsCount'] as num).toInt()
          : 0,
      verificationStatus: (m['verificationStatus'] ??
              (m['isVerified'] == true ? 'verified' : 'not_submitted'))
          .toString(),
      verificationNote: (m['verificationNote'] ?? '').toString(),
      verificationSource: (m['verificationSource'] ?? '').toString(),
      verificationReviewedByUid:
          (m['verificationReviewedByUid'] ?? '').toString(),
      verificationReviewedByName:
          (m['verificationReviewedByName'] ?? '').toString(),
      verificationReviewedAtMs: (m['verificationReviewedAtMs'] is num)
          ? (m['verificationReviewedAtMs'] as num).toInt()
          : null,
      verificationExpiresAtMs: (m['verificationExpiresAtMs'] is num)
          ? (m['verificationExpiresAtMs'] as num).toInt()
          : null,
    );
  }
}

class RpBuilding {
  final String buildingId;
  final String projectId;
  final String name;
  final int floorsCount;
  final String status;
  final int? updatedAtMs;

  const RpBuilding({
    required this.buildingId,
    required this.projectId,
    required this.name,
    this.floorsCount = 0,
    this.status = 'active',
    this.updatedAtMs,
  });

  factory RpBuilding.fromMap(Map<String, dynamic> m) {
    return RpBuilding(
      buildingId: (m['buildingId'] ?? '').toString(),
      projectId: (m['projectId'] ?? '').toString(),
      name: (m['name'] ?? '').toString(),
      floorsCount:
          (m['floorsCount'] is num) ? (m['floorsCount'] as num).toInt() : 0,
      status: (m['status'] ?? 'active').toString(),
      updatedAtMs: _rpExtractMillis(m['updatedAt']) ??
          (m['updatedAtMs'] is num ? (m['updatedAtMs'] as num).toInt() : null),
    );
  }
}

class RpFloor {
  final String floorId;
  final String projectId;
  final String buildingId;
  final int floorNumber;
  final String label;
  final int? updatedAtMs;

  const RpFloor({
    required this.floorId,
    required this.projectId,
    required this.buildingId,
    this.floorNumber = 0,
    this.label = '',
    this.updatedAtMs,
  });

  factory RpFloor.fromMap(Map<String, dynamic> m) {
    final floorNum =
        (m['floorNumber'] is num) ? (m['floorNumber'] as num).toInt() : 0;
    return RpFloor(
      floorId: (m['floorId'] ?? '').toString(),
      projectId: (m['projectId'] ?? '').toString(),
      buildingId: (m['buildingId'] ?? '').toString(),
      floorNumber: floorNum,
      label: (m['label'] ?? 'الطابق $floorNum').toString(),
      updatedAtMs: _rpExtractMillis(m['updatedAt']) ??
          (m['updatedAtMs'] is num ? (m['updatedAtMs'] as num).toInt() : null),
    );
  }
}

class RpMediationMessage {
  final String messageId;
  final String requestId;
  final String requestCode;
  final String projectId;
  final String? unitId;
  final String channel;
  final String senderRole;
  final String senderName;
  final String eventType;
  final String deliveryStatus;
  final String text;
  final bool isInternalNote;
  final String moderationStatus;
  final String? attachmentName;
  final int? createdAtMs;

  const RpMediationMessage({
    required this.messageId,
    required this.requestId,
    this.requestCode = '',
    required this.projectId,
    this.unitId,
    required this.channel,
    required this.senderRole,
    this.senderName = '',
    this.eventType = 'message',
    this.deliveryStatus = 'delivered',
    required this.text,
    this.isInternalNote = false,
    this.moderationStatus = 'approved',
    this.attachmentName,
    this.createdAtMs,
  });

  factory RpMediationMessage.fromMap(Map<String, dynamic> m) {
    return RpMediationMessage(
      messageId: (m['messageId'] ?? '').toString(),
      requestId: (m['requestId'] ?? '').toString(),
      requestCode: (m['requestCode'] ?? '').toString(),
      projectId: (m['projectId'] ?? '').toString(),
      unitId: m['unitId']?.toString(),
      channel: (m['channel'] ?? 'customer').toString(),
      senderRole: (m['senderRole'] ?? 'admin').toString(),
      senderName: (m['senderName'] ?? '').toString(),
      eventType: (m['eventType'] ?? 'message').toString(),
      deliveryStatus: (m['deliveryStatus'] ?? 'delivered').toString(),
      text: (m['text'] ?? '').toString(),
      isInternalNote: m['isInternalNote'] == true,
      moderationStatus: (m['moderationStatus'] ?? 'approved').toString(),
      attachmentName: m['attachmentName']?.toString(),
      createdAtMs: _rpExtractMillis(m['createdAt']) ??
          (m['createdAtMs'] is num ? (m['createdAtMs'] as num).toInt() : null),
    );
  }
}

int? _rpExtractMillis(dynamic ts) {
  if (ts == null) return null;
  if (ts is int) return ts;
  if (ts is DateTime) return ts.millisecondsSinceEpoch;
  try {
    final dynamic res = (ts as dynamic).millisecondsSinceEpoch;
    if (res is int) return res;
  } catch (_) {}
  return null;
}

class RpUnit {
  final String unitId;
  final String projectId;
  final String buildingId;
  final String floorId;
  final String unitNumber;
  final String unitType;
  final String description;
  final double grossArea;
  final double netArea;
  final int bedrooms;
  final int bathrooms;
  final int livingRooms;
  final int kitchens;
  final bool balcony;
  final bool parking;
  final String orientation;
  final String floorPlanUrl;
  final List<String> images;
  final double price;
  final String paymentPlan;
  final String deliveryDate;
  final String status;
  final int? updatedAtMs;

  const RpUnit({
    required this.unitId,
    required this.projectId,
    required this.buildingId,
    required this.floorId,
    required this.unitNumber,
    this.unitType = 'apartment',
    this.description = '',
    this.grossArea = 0,
    this.netArea = 0,
    this.bedrooms = 0,
    this.bathrooms = 0,
    this.livingRooms = 1,
    this.kitchens = 1,
    this.balcony = false,
    this.parking = false,
    this.orientation = '',
    this.floorPlanUrl = '',
    this.images = const [],
    this.price = 0,
    this.paymentPlan = '',
    this.deliveryDate = '',
    this.status = 'available',
    this.updatedAtMs,
  });

  factory RpUnit.fromMap(Map<String, dynamic> m) {
    final imgs = m['images'] is List
        ? (m['images'] as List).map((e) => e.toString()).toList()
        : const <String>[];
    return RpUnit(
      unitId: (m['unitId'] ?? '').toString(),
      projectId: (m['projectId'] ?? '').toString(),
      buildingId: (m['buildingId'] ?? '').toString(),
      floorId: (m['floorId'] ?? '').toString(),
      unitNumber: (m['unitNumber'] ?? '').toString(),
      unitType: (m['unitType'] ?? 'apartment').toString(),
      description: (m['description'] ?? '').toString(),
      grossArea: (m['grossArea'] is num) ? (m['grossArea'] as num).toDouble() : 0,
      netArea: (m['netArea'] is num) ? (m['netArea'] as num).toDouble() : 0,
      bedrooms: (m['bedrooms'] is num) ? (m['bedrooms'] as num).toInt() : 0,
      bathrooms: (m['bathrooms'] is num) ? (m['bathrooms'] as num).toInt() : 0,
      livingRooms:
          (m['livingRooms'] is num) ? (m['livingRooms'] as num).toInt() : 1,
      kitchens: (m['kitchens'] is num) ? (m['kitchens'] as num).toInt() : 1,
      balcony: m['balcony'] == true,
      parking: m['parking'] == true,
      orientation: (m['orientation'] ?? '').toString(),
      floorPlanUrl: (m['floorPlanUrl'] ?? '').toString(),
      images: imgs,
      price: (m['price'] is num) ? (m['price'] as num).toDouble() : 0,
      paymentPlan: (m['paymentPlan'] ?? '').toString(),
      deliveryDate: (m['deliveryDate'] ?? '').toString(),
      status: (m['status'] ?? 'available').toString(),
      updatedAtMs: _rpExtractMillis(m['updatedAt']) ??
          (m['updatedAtMs'] is num ? (m['updatedAtMs'] as num).toInt() : null),
    );
  }
}

class RpDashboardMetrics {
  final int totalProjects;
  final int publishedProjects;
  final int pendingReviewProjects;
  final int pausedProjects;
  final int buildings;
  final int floors;
  final int units;
  final int availableUnits;
  final int reservedUnits;
  final int soldUnits;
  final int newRequests;
  final int reservations;
  final int sales;
  final double expectedCommissions;
  final double dueCommissions;
  final double collectedCommissions;
  final double overdueCommissions;

  const RpDashboardMetrics({
    this.totalProjects = 0,
    this.publishedProjects = 0,
    this.pendingReviewProjects = 0,
    this.pausedProjects = 0,
    this.buildings = 0,
    this.floors = 0,
    this.units = 0,
    this.availableUnits = 0,
    this.reservedUnits = 0,
    this.soldUnits = 0,
    this.newRequests = 0,
    this.reservations = 0,
    this.sales = 0,
    this.expectedCommissions = 0,
    this.dueCommissions = 0,
    this.collectedCommissions = 0,
    this.overdueCommissions = 0,
  });

  factory RpDashboardMetrics.fromMap(Map<String, dynamic> m) {
    int i(String k) => (m[k] is num) ? (m[k] as num).toInt() : 0;
    double d(String k) => (m[k] is num) ? (m[k] as num).toDouble() : 0;
    return RpDashboardMetrics(
      totalProjects: i('totalProjects'),
      publishedProjects: i('publishedProjects'),
      pendingReviewProjects: i('pendingReviewProjects'),
      pausedProjects: i('pausedProjects'),
      buildings: i('buildings'),
      floors: i('floors'),
      units: i('units'),
      availableUnits: i('availableUnits'),
      reservedUnits: i('reservedUnits'),
      soldUnits: i('soldUnits'),
      newRequests: i('newRequests'),
      reservations: i('reservations'),
      sales: i('sales'),
      expectedCommissions: d('expectedCommissions'),
      dueCommissions: d('dueCommissions'),
      collectedCommissions: d('collectedCommissions'),
      overdueCommissions: d('overdueCommissions'),
    );
  }
}

class RpBanner {
  final String bannerId;
  final String projectId;
  final String title;
  final String subtitle;
  final String ctaText;
  final String imageUrl;
  final bool isActive;
  final int order;
  final int? startDateMs;
  final int? endDateMs;

  const RpBanner({
    required this.bannerId,
    required this.projectId,
    required this.title,
    this.subtitle = '',
    this.ctaText = 'عرض المشروع',
    this.imageUrl = '',
    this.isActive = true,
    this.order = 0,
    this.startDateMs,
    this.endDateMs,
  });

  bool isCurrentlyScheduled([int? nowMs]) {
    if (!isActive) return false;
    final now = nowMs ?? DateTime.now().millisecondsSinceEpoch;
    if (startDateMs != null && now < startDateMs!) return false;
    if (endDateMs != null && now > endDateMs!) return false;
    return true;
  }

  factory RpBanner.fromMap(Map<String, dynamic> m) {
    return RpBanner(
      bannerId: (m['bannerId'] ?? m['id'] ?? '').toString(),
      projectId: (m['projectId'] ?? m['targetId'] ?? '').toString(),
      title: (m['title'] ?? '').toString(),
      subtitle: (m['subtitle'] ?? '').toString(),
      ctaText: (m['ctaText'] ?? 'عرض المشروع').toString().trim().isEmpty
          ? 'عرض المشروع'
          : (m['ctaText'] ?? 'عرض المشروع').toString(),
      imageUrl: (m['imageUrl'] ?? '').toString(),
      isActive: m['isActive'] != false,
      order: (m['order'] is num) ? (m['order'] as num).toInt() : 0,
      startDateMs:
          m['startDateMs'] is num ? (m['startDateMs'] as num).toInt() : null,
      endDateMs: m['endDateMs'] is num ? (m['endDateMs'] as num).toInt() : null,
    );
  }
}

class RpSalesCenterSettings {
  final String docId;
  final String? projectId;
  final String centerName;
  final String officialPhone;
  final String officialWhatsapp;
  final String workingHours;
  final String shortDescription;
  final String contactMessage;
  final bool isEnabled;
  final List<String> channelOrder;

  const RpSalesCenterSettings({
    this.docId = 'sales_center',
    this.projectId,
    this.centerName = 'مركز مبيعات عقارات الأنبار',
    this.officialPhone = '',
    this.officialWhatsapp = '',
    this.workingHours = '',
    this.shortDescription =
        'تتم جميع المعاينات والطلبات حصراً عبر منصة عقارات الأنبار لحماية حقوق الطرفين.',
    this.contactMessage = '',
    this.isEnabled = true,
    this.channelOrder = const ['appointment', 'mediation', 'phone', 'whatsapp'],
  });

  bool get hasDirectChannel =>
      officialPhone.trim().isNotEmpty || officialWhatsapp.trim().isNotEmpty;

  factory RpSalesCenterSettings.fromMap(Map<String, dynamic> m) {
    final orderList = m['channelOrder'] is List
        ? (m['channelOrder'] as List).map((e) => e.toString()).toList()
        : const ['appointment', 'mediation', 'phone', 'whatsapp'];
    return RpSalesCenterSettings(
      docId: (m['docId'] ?? 'sales_center').toString(),
      projectId: m['projectId']?.toString(),
      centerName: (m['centerName'] ?? 'مركز مبيعات عقارات الأنبار')
              .toString()
              .trim()
              .isEmpty
          ? 'مركز مبيعات عقارات الأنبار'
          : (m['centerName'] ?? 'مركز مبيعات عقارات الأنبار').toString(),
      officialPhone: (m['officialPhone'] ?? '').toString(),
      officialWhatsapp: (m['officialWhatsapp'] ?? '').toString(),
      workingHours: (m['workingHours'] ?? '').toString(),
      shortDescription: (m['shortDescription'] ??
              'تتم جميع المعاينات والطلبات حصراً عبر منصة عقارات الأنبار لحماية حقوق الطرفين.')
          .toString(),
      contactMessage: (m['contactMessage'] ?? '').toString(),
      isEnabled: m['isEnabled'] != false,
      channelOrder: orderList.isEmpty
          ? const ['appointment', 'mediation', 'phone', 'whatsapp']
          : orderList,
    );
  }
}
