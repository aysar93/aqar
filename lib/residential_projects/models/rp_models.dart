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
        return 'متوقف';
      case 'hidden':
        return 'مخفي';
      case 'archived':
        return 'مؤرشف';
      default:
        return 'مسودة';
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
  final String city;
  final String area;
  final String projectType;
  final String description;
  final String constructionStatus;
  final String deliveryDate;
  final double startingPrice;
  final bool priceApproved;
  final bool legalDocsVerified;
  final List<String> existingAmenities;
  final List<String> plannedAmenities;
  final List<Map<String, dynamic>> paymentPlans;
  final List<Map<String, dynamic>> milestones;
  final List<Map<String, dynamic>> faqs;
  final String coverImageUrl;
  final List<String> mediaUrls;
  final List<String> masterPlanUrls;
  final double? latitude;
  final double? longitude;
  final String status;
  final bool isVisible;
  final bool managedByPlatformOnly;
  final int availableUnitsCount;

  const RpProject({
    required this.projectId,
    required this.name,
    this.city = 'الأنبار',
    this.area = '',
    this.projectType = 'residential_complex',
    this.description = '',
    this.constructionStatus = 'under_construction',
    this.deliveryDate = '',
    this.startingPrice = 0,
    this.priceApproved = false,
    this.legalDocsVerified = false,
    this.existingAmenities = const [],
    this.plannedAmenities = const [],
    this.paymentPlans = const [],
    this.milestones = const [],
    this.faqs = const [],
    this.coverImageUrl = '',
    this.mediaUrls = const [],
    this.masterPlanUrls = const [],
    this.latitude,
    this.longitude,
    this.status = 'draft',
    this.isVisible = false,
    this.managedByPlatformOnly = true,
    this.availableUnitsCount = 0,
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
      city: (m['city'] ?? 'الأنبار').toString(),
      area: (m['area'] ?? '').toString(),
      projectType: (m['projectType'] ?? 'residential_complex').toString(),
      description: (m['description'] ?? '').toString(),
      constructionStatus:
          (m['constructionStatus'] ?? 'under_construction').toString(),
      deliveryDate: (m['deliveryDate'] ?? '').toString(),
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
      coverImageUrl: (m['coverImageUrl'] ?? '').toString(),
      mediaUrls: strList(m['mediaUrls']),
      masterPlanUrls: strList(m['masterPlanUrls']),
      latitude: (m['latitude'] is num) ? (m['latitude'] as num).toDouble() : null,
      longitude:
          (m['longitude'] is num) ? (m['longitude'] as num).toDouble() : null,
      status: (m['status'] ?? 'draft').toString(),
      isVisible: m['isVisible'] == true,
      managedByPlatformOnly: m['managedByPlatformOnly'] == true,
      availableUnitsCount: (m['availableUnitsCount'] is num)
          ? (m['availableUnitsCount'] as num).toInt()
          : 0,
    );
  }
}

class RpUnit {
  final String unitId;
  final String projectId;
  final String buildingId;
  final String floorId;
  final String unitNumber;
  final String unitType;
  final double grossArea;
  final double netArea;
  final int bedrooms;
  final int bathrooms;
  final double price;
  final String paymentPlan;
  final String deliveryDate;
  final String status;

  const RpUnit({
    required this.unitId,
    required this.projectId,
    required this.buildingId,
    required this.floorId,
    required this.unitNumber,
    this.unitType = 'apartment',
    this.grossArea = 0,
    this.netArea = 0,
    this.bedrooms = 0,
    this.bathrooms = 0,
    this.price = 0,
    this.paymentPlan = '',
    this.deliveryDate = '',
    this.status = 'available',
  });

  factory RpUnit.fromMap(Map<String, dynamic> m) {
    return RpUnit(
      unitId: (m['unitId'] ?? '').toString(),
      projectId: (m['projectId'] ?? '').toString(),
      buildingId: (m['buildingId'] ?? '').toString(),
      floorId: (m['floorId'] ?? '').toString(),
      unitNumber: (m['unitNumber'] ?? '').toString(),
      unitType: (m['unitType'] ?? 'apartment').toString(),
      grossArea: (m['grossArea'] is num) ? (m['grossArea'] as num).toDouble() : 0,
      netArea: (m['netArea'] is num) ? (m['netArea'] as num).toDouble() : 0,
      bedrooms: (m['bedrooms'] is num) ? (m['bedrooms'] as num).toInt() : 0,
      bathrooms: (m['bathrooms'] is num) ? (m['bathrooms'] as num).toInt() : 0,
      price: (m['price'] is num) ? (m['price'] as num).toDouble() : 0,
      paymentPlan: (m['paymentPlan'] ?? '').toString(),
      deliveryDate: (m['deliveryDate'] ?? '').toString(),
      status: (m['status'] ?? 'available').toString(),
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
