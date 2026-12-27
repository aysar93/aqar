import 'trusted_inbox.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'notification_route_coordinator.dart';
import 'push_migration.dart';
import '../bookings/booking_screen.dart';
import '../bookings/booking_notification.dart';

import '../chat/chat_screen.dart';
import '../screens/notifications_screen.dart';
import '../screens/property_details.dart';
import '../office/screens/office_profile_screen.dart';
import 'package:firebase_auth/firebase_auth.dart';

import '../screens/admin/admin_chat_screen.dart';
import '../residential_projects/models/rp_models.dart';
import '../residential_projects/screens/rp_admin_dashboard_screen.dart';
import '../residential_projects/screens/rp_appointments_screens.dart';
import '../residential_projects/screens/rp_manager_portal_screen.dart';
import '../residential_projects/screens/rp_owner_portal_screen.dart';
import '../residential_projects/screens/rp_project_details_screen.dart';
import '../residential_projects/services/rp_service.dart';
import '../residential_projects/widgets/rp_notifications_center.dart';

enum NotificationDestinationKind {
  booking,
  bookingVenue,
  property,
  office,
  residentialProject,
  chat,
  notificationsInbox,
}

class NotificationDestination {
  const NotificationDestination({
    required this.kind,
    this.targetId = '',
  });

  final NotificationDestinationKind kind;
  final String targetId;
}

class NotificationNavigationService {
  NotificationNavigationService._();

  static final GlobalKey<NavigatorState> navigatorKey =
      GlobalKey<NavigatorState>();

  static final routes = NotificationRouteCoordinator(navigatorKey);

  /// Builder wired to BookingDetailsScreen (overridable in unit tests if needed).
  static Widget Function(String bookingId)? bookingDetailsScreenBuilder =
      (bookingId) => BookingDetailsScreen(bookingId: bookingId);

  static final FirebaseFirestore _firestore = FirebaseFirestore.instance;

  // يمنع تراكم الصفحات عند الضغط المتكرر على نفس الإشعار.
  static bool _navigationInProgress = false;
  static String _lastHandledKey = '';
  static DateTime? _lastHandledAt;

  static Map<String, dynamic> _normalizePayload(
    Map<String, dynamic> raw,
  ) {
    final normalized = <String, dynamic>{...raw};
    final nested = raw['data'];

    if (nested is Map) {
      for (final entry in nested.entries) {
        normalized.putIfAbsent(
          entry.key.toString(),
          () => entry.value,
        );
      }
    }

    return normalized;
  }

  /// Resolves a normalized notification payload into a concrete destination
  /// screen across all roles (user, property owner, office owner, venue owner, admin).
  static NotificationDestination resolveDestination(Map<String, dynamic> raw) {
    final data = _normalizePayload(raw);
    final bookingId = bookingNotificationId(data);
    if (bookingId != null) {
      return NotificationDestination(
        kind: NotificationDestinationKind.booking,
        targetId: bookingId,
      );
    }

    final type = (data['type'] ?? 'general').toString().trim();
    final propertyId = (data['propertyId'] ?? '').toString().trim();
    final officeId = (data['officeId'] ?? '').toString().trim();
    final projectId = (data['projectId'] ?? '').toString().trim();
    final chatId = (data['chatId'] ?? '').toString().trim();
    final venueId = (data['venueId'] ?? '').toString().trim();

    if (type.startsWith('rp_')) {
      return NotificationDestination(
        kind: NotificationDestinationKind.residentialProject,
        targetId: projectId.isNotEmpty ? projectId : type,
      );
    }

    switch (type) {
      case 'booking_venue':
      case 'venue':
        if (venueId.isNotEmpty) {
          return NotificationDestination(
            kind: NotificationDestinationKind.bookingVenue,
            targetId: venueId,
          );
        }
        return const NotificationDestination(
          kind: NotificationDestinationKind.notificationsInbox,
        );
      case 'property':
      case 'property_approved':
      case 'property_rejected':
      case 'comment':
      case 'reply':
        if (propertyId.isNotEmpty) {
          return NotificationDestination(
            kind: NotificationDestinationKind.property,
            targetId: propertyId,
          );
        }
        return const NotificationDestination(
          kind: NotificationDestinationKind.notificationsInbox,
        );
      case 'office':
      case 'office_notification':
      case 'office_approved':
      case 'office_rejected':
      case 'office_subscription':
        if (officeId.isNotEmpty) {
          return NotificationDestination(
            kind: NotificationDestinationKind.office,
            targetId: officeId,
          );
        }
        return const NotificationDestination(
          kind: NotificationDestinationKind.notificationsInbox,
        );
      case 'rp_project':
        if (projectId.isNotEmpty) {
          return NotificationDestination(
            kind: NotificationDestinationKind.residentialProject,
            targetId: projectId,
          );
        }
        return const NotificationDestination(
          kind: NotificationDestinationKind.notificationsInbox,
        );
      case 'chat':
      case 'chat_message':
        if (chatId.isNotEmpty) {
          return NotificationDestination(
            kind: NotificationDestinationKind.chat,
            targetId: chatId,
          );
        }
        return const NotificationDestination(
          kind: NotificationDestinationKind.notificationsInbox,
        );
      default:
        // Fallback by explicit ID when a general notification carries a target.
        if (propertyId.isNotEmpty) {
          return NotificationDestination(
            kind: NotificationDestinationKind.property,
            targetId: propertyId,
          );
        }
        if (officeId.isNotEmpty) {
          return NotificationDestination(
            kind: NotificationDestinationKind.office,
            targetId: officeId,
          );
        }
        if (venueId.isNotEmpty) {
          return NotificationDestination(
            kind: NotificationDestinationKind.bookingVenue,
            targetId: venueId,
          );
        }
        if (chatId.isNotEmpty) {
          return NotificationDestination(
            kind: NotificationDestinationKind.chat,
            targetId: chatId,
          );
        }
        return const NotificationDestination(
          kind: NotificationDestinationKind.notificationsInbox,
        );
    }
  }

  static String _notificationKey(
    Map<String, dynamic> data,
  ) {
    final notificationId = (data['notificationId'] ?? '').toString().trim();

    if (notificationId.isNotEmpty) {
      return 'notification:$notificationId';
    }

    return [
      (data['type'] ?? 'general').toString(),
      (data['bookingId'] ?? '').toString(),
      (data['propertyId'] ?? '').toString(),
      (data['officeId'] ?? '').toString(),
      (data['chatId'] ?? '').toString(),
      (data['title'] ?? '').toString(),
    ].join('|');
  }

  /// تستخدم عندما نملك BuildContext، مثل الضغط على إشعار
  /// من داخل NotificationsScreen.
  static Future<void> handleNotification(
    BuildContext context,
    Map<String, dynamic> data,
  ) async {
    await _navigate(
      context: context,
      data: _normalizePayload(data),
    );
  }

  /// تستخدم عند الضغط على Push Notification.
  /// لا تحتاج BuildContext لأننا نستخدم navigatorKey.
  static Future<void> handlePushNotification(
    Map<String, dynamic> data,
  ) async {
    final normalized = _normalizePayload(data);
    final payloadUserId = (normalized['userId'] ?? '').toString().trim();
    final activeUid = FirebaseAuth.instance.currentUser?.uid;
    if (payloadUserId.isNotEmpty &&
        activeUid != null &&
        payloadUserId != activeUid) {
      return;
    }
    final notificationKey = _notificationKey(normalized);
    final now = DateTime.now();
    if (_lastHandledKey == notificationKey &&
        _lastHandledAt != null &&
        now.difference(_lastHandledAt!) < const Duration(milliseconds: 1500)) {
      return;
    }
    _lastHandledKey = notificationKey;
    _lastHandledAt = now;
    final destination = resolveDestination(normalized);
    await routes.open((context) async {
      final currentUid = FirebaseAuth.instance.currentUser?.uid;
      if (payloadUserId.isNotEmpty &&
          currentUid != null &&
          payloadUserId != currentUid) {
        return;
      }
      if (PushMigration.enabled || TrustedInbox.enabled) {
        await TrustedInbox.markEventRead(normalized);
        if (!context.mounted) return;
      }
      if (destination.kind == NotificationDestinationKind.booking) {
        final builder = bookingDetailsScreenBuilder;
        if (builder != null) {
          await Navigator.of(context).push(
            MaterialPageRoute(builder: (_) => builder(destination.targetId)),
          );
        } else {
          await _openNotifications(context);
        }
        return;
      }
      if (destination.kind == NotificationDestinationKind.notificationsInbox) {
        await _openNotifications(context);
        return;
      }
      await _navigate(context: context, data: normalized);
    });
  }

  static Future<void> _navigate({
    required BuildContext context,
    required Map<String, dynamic> data,
  }) async {
    if (_navigationInProgress) {
      return;
    }

    _navigationInProgress = true;

    try {
      final type = (data['type'] ?? 'general').toString().trim();

      final propertyId = (data['propertyId'] ?? '').toString().trim();

      final officeId = (data['officeId'] ?? '').toString().trim();

      final chatId = (data['chatId'] ?? '').toString().trim();

      debugPrint(
        'Notification clicked: '
        'type=$type, '
        'propertyId=$propertyId, '
        'officeId=$officeId, '
        'chatId=$chatId',
      );

      if (type.startsWith('rp_') && type != 'rp_project') {
        final targetRole = (data['targetRole'] ?? '').toString().trim();
        final projectId = (data['projectId'] ?? '').toString().trim();
        final allowedRole = await _canOpenResidentialRoleTarget(targetRole);
        if (!context.mounted) return;
        if (targetRole == 'admin' && allowedRole) {
          await Navigator.of(context).push(
            MaterialPageRoute(builder: (_) => const RpAdminDashboardScreen()),
          );
        } else if (targetRole == 'manager' && allowedRole) {
          await Navigator.of(context).push(
            MaterialPageRoute(builder: (_) => const RpManagerPortalScreen()),
          );
        } else if (targetRole == 'owner' && allowedRole) {
          await Navigator.of(context).push(
            MaterialPageRoute(builder: (_) => const RpOwnerPortalScreen()),
          );
        } else if (type.contains('appointment') && targetRole != 'admin' && targetRole != 'manager' && targetRole != 'owner') {
          await Navigator.of(context).push(
            MaterialPageRoute(
              builder: (_) =>
                  RpCustomerAppointmentsScreen(service: RpService()),
            ),
          );
        } else if (projectId.isNotEmpty && !projectId.contains('/')) {
          await _openResidentialProject(context, projectId);
        } else {
          await Navigator.of(context).push(
            MaterialPageRoute(
                builder: (_) => const RpNotificationsCenterScreen()),
          );
        }
        return;
      }

      switch (type) {
        case 'booking':
          final bookingId = bookingNotificationId(data);
          final builder = bookingDetailsScreenBuilder;
          if (bookingId != null && builder != null && context.mounted) {
            await Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => builder(bookingId)));
          }
          break;
        case 'booking_venue':
        case 'venue':
          final venueId = (data['venueId'] ?? '').toString().trim();
          if (venueId.isNotEmpty) {
            await _openBookingVenue(context, venueId);
          } else {
            _showMessage(context, 'تعذر تحديد مكان الحجز');
          }
          break;
        // ============================
        // عقار تمت الموافقة عليه
        // ============================
        case 'property_approved':
          if (propertyId.isNotEmpty) {
            await _openProperty(
              context,
              propertyId,
            );
          } else {
            _showMessage(
              context,
              'تعذر تحديد العقار',
            );
          }
          break;

        // ============================
        // عقار تم رفضه
        // ============================
        case 'property_rejected':
          if (propertyId.isNotEmpty) {
            await _openProperty(
              context,
              propertyId,
            );
          } else {
            _showMessage(
              context,
              'تعذر تحديد العقار',
            );
          }
          break;

        // ============================
        // النوع القديم
        // ============================
        case 'property':
          if (propertyId.isNotEmpty) {
            await _openProperty(
              context,
              propertyId,
            );
          } else {
            _showMessage(
              context,
              'هذا إشعار قديم ولا يحتوي على معرف العقار',
            );
          }
          break;

        // ============================
        // تعليق جديد
        // ============================
        case 'comment':
          if (propertyId.isNotEmpty) {
            await _openProperty(
              context,
              propertyId,
            );
          } else {
            _showMessage(
              context,
              'تعذر تحديد العقار المرتبط بالتعليق',
            );
          }
          break;

        // ============================
        // رد على تعليق
        // ============================
        case 'reply':
          if (propertyId.isNotEmpty) {
            await _openProperty(
              context,
              propertyId,
            );
          } else {
            _showMessage(
              context,
              'تعذر تحديد العقار المرتبط بالرد',
            );
          }
          break;

        // ============================
        // مكتب محدد
        // ============================
        case 'office':
        case 'office_notification':
        case 'office_approved':
        case 'office_rejected':
        case 'office_subscription':
          if (officeId.isNotEmpty) {
            await _openOffice(context, officeId);
          } else {
            _showMessage(
              context,
              'تعذر تحديد المكتب',
            );
          }
          break;
        case 'rp_project':
          final projectId = (data['projectId'] ?? '').toString().trim();
          if (projectId.isNotEmpty) {
            await _openResidentialProject(context, projectId);
          }
          break;

        // ============================
        // رسالة محادثة
        // ============================
        case 'chat_message':
        case 'chat':
          if (chatId.isNotEmpty) {
            await _openChat(
              context,
              chatId: chatId,
            );
          } else {
            _showMessage(
              context,
              'تعذر تحديد المحادثة',
            );
          }
          break;

        // ============================
        // إشعار عام
        // ============================
        case 'general':
        default:
          // General items are already displayed in NotificationsScreen.
          break;
      }
    } finally {
      _navigationInProgress = false;
    }
  }

  /// Validates that a deep-link `targetRole` matches the signed-in user's
  /// server-stored role/assignments before opening a privileged portal.
  static Future<bool> _canOpenResidentialRoleTarget(String targetRole) async {
    if (targetRole != 'admin' &&
        targetRole != 'manager' &&
        targetRole != 'owner') {
      return true;
    }
    try {
      final uid = FirebaseAuth.instance.currentUser?.uid;
      if (uid == null || uid.isEmpty) return false;
      final db = FirebaseFirestore.instance;
      final userSnap = await db.collection('users').doc(uid).get();
      final userData = userSnap.data() ?? const <String, dynamic>{};
      final isAdmin =
          userData['isAdmin'] == true || userData['role'] == 'admin';
      if (targetRole == 'admin') return isAdmin;
      if (isAdmin) return true;
      if (targetRole == 'manager') {
        return userData['canManageResidentialProjects'] == true ||
            (userData['assignedResidentialProjectIds'] is List &&
                (userData['assignedResidentialProjectIds'] as List).isNotEmpty);
      }
      if (targetRole == 'owner') {
        return userData['isResidentialProjectOwner'] == true ||
            (userData['ownedResidentialProjectIds'] is List &&
                (userData['ownedResidentialProjectIds'] as List).isNotEmpty);
      }
      return false;
    } catch (_) {
      return false;
    }
  }

  // =========================================================
  // فتح العقار
  // =========================================================

  static Future<void> _openProperty(
    BuildContext context,
    String propertyId,
  ) async {
    final actorUid = FirebaseAuth.instance.currentUser?.uid;
    try {
      final snapshot =
          await _firestore.collection('properties').doc(propertyId).get();

      if (!snapshot.exists) {
        if (context.mounted) {
          _showMessage(
            context,
            'العقار غير موجود أو تم حذفه',
          );
        }
        return;
      }

      final data = snapshot.data();

      if (data == null) {
        if (context.mounted) {
          _showMessage(
            context,
            'تعذر تحميل بيانات العقار',
          );
        }
        return;
      }

      if (!context.mounted ||
          FirebaseAuth.instance.currentUser?.uid != actorUid) {
        return;
      }

      final images = _asList(data['images']);

      final imageUrl = (data['imageUrl'] ?? '').toString();

      final mainImage = imageUrl.isNotEmpty
          ? imageUrl
          : images.isNotEmpty
              ? images.first.toString()
              : '';

      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => PropertyDetails(
            docId: snapshot.id,
            imageUrl: mainImage,
            title: (data['title'] ?? '').toString(),
            location: (data['location'] ?? '').toString(),
            price: (data['price'] ?? 0).toString(),
            negotiable: data['negotiable'] == true,
            rooms: _asInt(data['rooms']),
            bathrooms: _asInt(data['bathrooms']),
            area: _asInt(data['area']),
            frontage: (data['frontage'] as num?)?.toDouble(),
            depth: (data['depth'] as num?)?.toDouble(),
            floors: (data['floors'] as num?)?.toInt(),
            apartmentFloor: (data['apartmentFloor'] as num?)?.toInt(),
            unitsCount: (data['unitsCount'] as num?)?.toInt(),
            livingRooms: _asInt(data['livingRooms']),
            parking: _asInt(data['parking']),
            description: (data['description'] ?? '').toString(),
            ownerPhone: (data['ownerPhone'] ?? '').toString(),
            ownerWhatsapp: (data['ownerWhatsapp'] ?? '').toString(),
            publisherUid:
                (data['publisherUid'] ?? data['userId'] ?? '').toString(),
            publisherName: (data['publisherName'] ?? '').toString(),
            publisherEmail: (data['publisherEmail'] ?? '').toString(),
            publisherPhone: (data['publisherPhone'] ?? '').toString(),
            publisherWhatsapp: (data['publisherWhatsapp'] ?? '').toString(),
            images: images,
            features: _asList(data['features']),
            documentType: (data['documentType'] ?? '').toString(),
            furnitureStatus: (data['furnitureStatus'] ?? '').toString(),
            propertyType: (data['propertyType'] ?? '').toString(),
            adType: (data['adType'] ?? '').toString(),
            city: (data['city'] ?? '').toString(),
            areaName: (data['areaName'] ?? '').toString(),
            landmark: (data['landmark'] ?? '').toString(),
            latitude: _asDouble(
              data['latitude'] ??
                  _nestedValue(
                    data['locationData'],
                    'latitude',
                  ),
            ),
            longitude: _asDouble(
              data['longitude'] ??
                  _nestedValue(
                    data['locationData'],
                    'longitude',
                  ),
            ),
            isVerified: data['isVerified'] == true,
            isFeatured: data['isFeatured'] == true,
            availabilityStatus:
                (data['availabilityStatus'] ?? 'available').toString(),
            views: _asInt(data['views']),
            createdAt: data['createdAt'] is Timestamp
                ? data['createdAt'] as Timestamp
                : null,
            buildYear: _asInt(data['buildYear']),
            propertyNumber: _asInt(data['adNumber'] ?? data['propertyNumber']),
            isFavorite: false,
          ),
        ),
      );
    } on FirebaseException catch (e) {
      debugPrint(
        'Open property Firebase error: '
        '${e.code} - ${e.message}',
      );

      if (context.mounted) {
        _showMessage(
          context,
          'حدث خطأ أثناء تحميل العقار',
        );
      }
    } catch (e, stackTrace) {
      debugPrint(
        'Open property error: $e',
      );

      debugPrintStack(
        stackTrace: stackTrace,
      );

      if (context.mounted) {
        _showMessage(
          context,
          'تعذر فتح العقار',
        );
      }
    }
  }

  // =========================================================
  // فتح مكان الحجز
  // =========================================================

  static Future<void> _openBookingVenue(
    BuildContext context,
    String venueId,
  ) async {
    final actorUid = FirebaseAuth.instance.currentUser?.uid;
    try {
      final snapshot =
          await _firestore.collection('booking_venues').doc(venueId).get();
      if (!snapshot.exists || snapshot.data() == null) {
        if (context.mounted) {
          _showMessage(context, 'مكان الحجز غير موجود أو غير متاح');
        }
        return;
      }
      if (!context.mounted ||
          FirebaseAuth.instance.currentUser?.uid != actorUid) {
        return;
      }
      final venue = <String, dynamic>{
        ...snapshot.data()!,
        'id': snapshot.id,
      };
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => BookingRequestScreen(
            venueId: snapshot.id,
            venue: venue,
          ),
        ),
      );
    } catch (e, stackTrace) {
      debugPrint('Open booking venue error: $e');
      debugPrintStack(stackTrace: stackTrace);
      if (context.mounted) {
        _showMessage(context, 'تعذر فتح مكان الحجز');
      }
    }
  }

  // =========================================================
  // فتح المكتب المرتبط بالإشعار
  // =========================================================

  static Future<void> _openOffice(
    BuildContext context,
    String officeId,
  ) async {
    final actorUid = FirebaseAuth.instance.currentUser?.uid;
    try {
      final snapshot =
          await _firestore.collection('offices').doc(officeId).get();

      if (!snapshot.exists) {
        if (context.mounted) {
          _showMessage(
            context,
            'المكتب غير موجود أو تم حذفه',
          );
        }
        return;
      }

      if (!context.mounted ||
          FirebaseAuth.instance.currentUser?.uid != actorUid) {
        return;
      }

      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => OfficeProfileScreen(
            officeId: snapshot.id,
          ),
        ),
      );
    } on FirebaseException catch (e) {
      debugPrint(
        'Open office Firebase error: '
        '${e.code} - ${e.message}',
      );

      if (context.mounted) {
        _showMessage(
          context,
          'حدث خطأ أثناء تحميل المكتب',
        );
      }
    } catch (e, stackTrace) {
      debugPrint('Open office error: $e');
      debugPrintStack(stackTrace: stackTrace);

      if (context.mounted) {
        _showMessage(
          context,
          'تعذر فتح المكتب',
        );
      }
    }
  }

  static Future<void> _openResidentialProject(
    BuildContext context,
    String projectId,
  ) async {
    try {
      final snap =
          await _firestore.collection('rp_projects').doc(projectId).get();
      if (!snap.exists || snap.data() == null) {
        if (context.mounted) {
          _showMessage(context, 'المجمع السكني غير موجود أو غير متاح');
        }
        return;
      }
      final project = RpProject.fromMap({...snap.data()!, 'projectId': snap.id});
      if (project.status != 'published' || !project.isVisible) {
        if (context.mounted) {
          _showMessage(context, 'المجمع غير متاح للعرض حالياً');
        }
        return;
      }
      if (!context.mounted) return;
      await Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => RpProjectDetailsScreen(project: project),
        ),
      );
    } catch (_) {
      if (context.mounted) {
        _showMessage(context, 'تعذر فتح المجمع السكني');
      }
    }
  }

  // =========================================================
  // فتح المحادثة
  // =========================================================

  static Future<void> _openChat(
    BuildContext context, {
    required String chatId,
  }) async {
    if (!context.mounted) {
      return;
    }

    final currentUser = FirebaseAuth.instance.currentUser;

    if (currentUser == null) {
      return;
    }

    try {
      // معرفة هل الحساب الحالي أدمن
      final userDoc = await FirebaseFirestore.instance
          .collection('users')
          .doc(currentUser.uid)
          .get();

      final isAdmin = userDoc.data()?['isAdmin'] == true;

      if (!context.mounted ||
          FirebaseAuth.instance.currentUser?.uid != currentUser.uid) {
        return;
      }

      // المستخدم العادي
      if (!isAdmin) {
        Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => const ChatScreen(),
          ),
        );

        return;
      }

      // الأدمن يحتاج chatId لتحديد المحادثة
      if (chatId.trim().isEmpty) {
        _showMessage(
          context,
          'تعذر تحديد المحادثة',
        );
        return;
      }

      final chatDoc = await FirebaseFirestore.instance
          .collection('chats')
          .doc(chatId)
          .get();

      if (!chatDoc.exists) {
        if (context.mounted) {
          _showMessage(
            context,
            'المحادثة غير موجودة',
          );
        }
        return;
      }

      final chatData = chatDoc.data() ?? <String, dynamic>{};

      if (!context.mounted ||
          FirebaseAuth.instance.currentUser?.uid != currentUser.uid) {
        return;
      }

      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => AdminChatScreen(
            userId: chatId,
            chatData: chatData,
          ),
        ),
      );
    } catch (e, stackTrace) {
      debugPrint(
        'Open chat error: $e',
      );

      debugPrintStack(
        stackTrace: stackTrace,
      );

      if (context.mounted) {
        _showMessage(
          context,
          'تعذر فتح المحادثة',
        );
      }
    }
  }

  // =========================================================
  // فتح شاشة الإشعارات
  // =========================================================

  static Future<void> _openNotifications(
    BuildContext context,
  ) async {
    if (!context.mounted) {
      return;
    }

    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => const NotificationsScreen(),
      ),
    );
  }

  // =========================================================
  // Helpers
  // =========================================================

  static List<dynamic> _asList(
    dynamic value,
  ) {
    if (value is List) {
      return List<dynamic>.from(value);
    }

    return <dynamic>[];
  }

  static int _asInt(
    dynamic value,
  ) {
    if (value == null) {
      return 0;
    }

    if (value is int) {
      return value;
    }

    if (value is num) {
      return value.toInt();
    }

    return int.tryParse(
          value.toString(),
        ) ??
        0;
  }

  static double _asDouble(
    dynamic value,
  ) {
    if (value == null) {
      return 0.0;
    }

    if (value is double) {
      return value;
    }

    if (value is num) {
      return value.toDouble();
    }

    return double.tryParse(
          value.toString(),
        ) ??
        0.0;
  }

  static dynamic _nestedValue(
    dynamic value,
    String key,
  ) {
    if (value is Map<String, dynamic>) {
      return value[key];
    }

    if (value is Map) {
      return value[key];
    }

    return null;
  }

  static void _showMessage(
    BuildContext context,
    String message,
  ) {
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      SnackBar(
        content: Text(message),
      ),
    );
  }
}
