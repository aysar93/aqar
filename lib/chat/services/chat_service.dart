import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import '../../analytics/services/app_activity_service.dart';
import '../../services/notification_service.dart';
import 'package:flutter/foundation.dart';

class ChatDeletionException implements Exception {
  final String code;
  final String message;

  const ChatDeletionException(
    this.message, {
    this.code = 'unknown',
  });

  @override
  String toString() => message;
}

class ChatService {
  static const String functionsRegion = 'us-central1';

  final FirebaseFirestore? _injectedFirestore;
  final FirebaseAuth? _injectedAuth;
  final FirebaseFunctions? _injectedFunctions;

  ChatService({
    FirebaseFirestore? firestore,
    FirebaseAuth? auth,
    FirebaseFunctions? functions,
  })  : _injectedFirestore = firestore,
        _injectedAuth = auth,
        _injectedFunctions = functions;

  FirebaseFirestore get _firestore =>
      _injectedFirestore ?? FirebaseFirestore.instance;

  FirebaseAuth get _auth => _injectedAuth ?? FirebaseAuth.instance;

  FirebaseFunctions get _functions =>
      _injectedFunctions ??
      FirebaseFunctions.instanceFor(region: functionsRegion);

  /// إنشاء أو الحصول على المحادثة
  Future<String> getOrCreateChat(User user) async {
    final uid = user.uid;
    try {
      final cached = await _firestore
          .collection('chats')
          .doc(uid)
          .get(const GetOptions(source: Source.cache));
      if (cached.exists) return uid;
    } catch (_) {/* No cached conversation yet. */}

    final doc = await _firestore.collection("chats").doc(uid).get();

    if (doc.exists) {
      return uid;
    }

    await _firestore.collection("chats").doc(uid).set({
      "userId": uid,
      "userName": user.displayName ?? "",
      "userPhone": user.phoneNumber ?? "",
      "lastMessage": "",
      "lastSender": "",
      "unreadAdmin": 0,
      "unreadUser": 0,
      "isClosed": false,
      "isPinned": false,
      "isArchived": false,
      "isMuted": false,
      "isBlocked": false,
      "createdAt": FieldValue.serverTimestamp(),
      "updatedAt": FieldValue.serverTimestamp(),
    });

    return uid;
  }

  /// إرسال رسالة (للمستخدم والأدمن)
  Future<void> sendMessage({
    required String chatId,
    String message = "",
    String imageUrl = "",
    String imagePath = '',
    String type = "text",
    double? latitude,
    double? longitude,
    required String senderType,
    String replyToId = '',
    Map<String, dynamic>? property,
    String audioUrl = '',
    String audioPath = '',
    int audioSeconds = 0,
  }) async {
    final currentUser = _auth.currentUser;

    if (senderType != "admin" && currentUser == null) {
      throw StateError('سجّل الدخول لإرسال رسالة');
    }

    final senderId = senderType == "admin" ? "admin" : currentUser!.uid;

    if (senderType == "user") {
      final chatDoc = await _firestore.collection("chats").doc(chatId).get();
      if (chatDoc.data()?["isBlocked"] == true) {
        throw StateError('الحساب محظور من المحادثة');
      }
    }

    final messageReference =
        _firestore.collection("chats").doc(chatId).collection("messages").doc();
    final batch = _firestore.batch();
    batch.set(messageReference, {
      "senderId": senderId,
      "senderType": senderType,
      "message": message,
      "imageUrl": imageUrl,
      'imagePath': imagePath,
      "type": type,
      "latitude": latitude,
      "longitude": longitude,
      'replyToId': replyToId,
      if (property != null) 'property': property,
      'audioUrl': audioUrl,
      'audioPath': audioPath,
      'audioSeconds': audioSeconds,
      'authorUid': currentUser?.uid ?? '',
      "isRead": false,
      "status": "sent",
      "createdAt": FieldValue.serverTimestamp(),
      "deliveredAt": null,
      "readAt": null,
    });

    batch.update(_firestore.collection("chats").doc(chatId), {
      'lastMessageId': messageReference.id,
      "lastMessage": type == 'audio'
          ? 'رسالة صوتية'
          : type == 'property'
              ? 'عقار: ${property?['title'] ?? ''}'
              : type == "image"
                  ? "📷 صورة"
                  : type == "location"
                      ? "📍 الموقع"
                      : message,
      "lastSender": senderType,
      "updatedAt": FieldValue.serverTimestamp(),
      "unreadAdmin": senderType == "user"
          ? FieldValue.increment(1)
          : FieldValue.increment(0),
      "unreadUser": senderType == "admin"
          ? FieldValue.increment(1)
          : FieldValue.increment(0),
    });
    await AppActivityService.instance
        .recordSuccessfulAction(batch.commit, actorUid: currentUser?.uid);
    unawaited(_notify(
        chatId: chatId,
        messageId: messageReference.id,
        type: type,
        message: message,
        senderType: senderType,
        currentUser: currentUser));
  }

  Future<void> _notify(
      {required String chatId,
      required String messageId,
      required String type,
      required String message,
      required String senderType,
      User? currentUser}) async {
// =======================================================
// إرسال إشعار للطرف الآخر
// =======================================================

    try {
      // نقرأ المحادثة بعد زيادة العداد.
      final chatDoc = await _firestore.collection("chats").doc(chatId).get();

      if (!chatDoc.exists) {
        return;
      }

      final chatData = chatDoc.data() ?? <String, dynamic>{};
      final original = await _firestore
          .collection('chats')
          .doc(chatId)
          .collection('messages')
          .doc(messageId)
          .get();
      if (!original.exists || original.data()?['deletedAt'] != null) return;

      final notificationMessage = type == 'audio'
          ? 'رسالة صوتية'
          : type == 'property'
              ? 'بطاقة عقار'
              : type == "image"
                  ? "📷 صورة"
                  : type == "location"
                      ? "📍 تم إرسال موقع"
                      : message;

      // =====================================================
// الأدمن أرسل -> الإشعار للمستخدم صاحب المحادثة
// =====================================================

      if (senderType == "admin") {
        final unreadCount = (chatData["unreadUser"] as num?)?.toInt() ?? 1;

        final title = unreadCount <= 1
            ? "رسالة جديدة من الإدارة"
            : "$unreadCount رسائل جديدة من الإدارة";

        await NotificationService.sendChatNotification(
          userId: chatId,
          chatId: chatId,
          title: title,
          message: notificationMessage,
          unreadCount: unreadCount,
          messageId: messageId,
        );

        return;
      }

      // =====================================================
      // المستخدم أرسل -> الإشعار لكل حساب إداري
      // =====================================================

      if (senderType == "user") {
        final unreadCount = (chatData["unreadAdmin"] as num?)?.toInt() ?? 1;

        final userName = (chatData["userName"] ?? "").toString().trim();

        final title = unreadCount <= 1
            ? userName.isNotEmpty
                ? "رسالة جديدة من $userName"
                : "رسالة جديدة من مستخدم"
            : userName.isNotEmpty
                ? "$unreadCount رسائل جديدة من $userName"
                : "$unreadCount رسائل جديدة";

        final settings =
            await _firestore.collection("settings").doc("app_settings").get();

        final adminUid = (settings.data()?["adminUid"] ?? "").toString().trim();

        if (adminUid.isEmpty) {
          debugPrint("adminUid not configured.");
          return;
        }

// لا نرسل إذا كان المرسل هو الأدمن نفسه
        if (adminUid == currentUser?.uid) {
          return;
        }

        await NotificationService.sendChatNotification(
          userId: adminUid,
          chatId: chatId,
          title: title,
          message: notificationMessage,
          unreadCount: unreadCount,
          messageId: messageId,
        );
      }
    } catch (e, stackTrace) {
      // فشل Push لا يجب أن يفشل إرسال الرسالة نفسها.
      debugPrint(
        "Chat notification error: $e",
      );

      debugPrintStack(
        stackTrace: stackTrace,
      );
    }
  }

  /// تحويل الرسائل إلى مستلمة
  Future<void> markDelivered({
    required String chatId,
    required String currentUserId,
  }) async {
    final snapshot = await _firestore
        .collection("chats")
        .doc(chatId)
        .collection("messages")
        .get();

    final batch = _firestore.batch();

    for (final doc in snapshot.docs) {
      final data = doc.data();

      final senderId = data["senderId"];

      final status = data["status"] ?? "sent";

      if (senderId != currentUserId && status == "sent") {
        batch.update(
          doc.reference,
          {
            "status": "delivered",
            "deliveredAt": FieldValue.serverTimestamp(),
          },
        );
      }
    }

    await batch.commit();
  }

  /// تحويل الرسائل إلى مقروءة
  Future<void> markRead({
    required String chatId,
    required String currentUserId,
  }) async {
    final snapshot = await _firestore
        .collection("chats")
        .doc(chatId)
        .collection("messages")
        .get();

    final batch = _firestore.batch();

    for (final doc in snapshot.docs) {
      final data = doc.data();

      final senderId = data["senderId"];

      final status = data["status"] ?? "sent";

      if (senderId != currentUserId && status != "read") {
        batch.update(
          doc.reference,
          {
            "status": "read",
            "isRead": true,
            "readAt": FieldValue.serverTimestamp(),
            "deliveredAt": FieldValue.serverTimestamp(),
          },
        );
      }
    }

    await batch.commit();
  }

  /// بث الرسائل
  Stream<QuerySnapshot> messages(String chatId,
      {int? limit, DocumentSnapshot? from}) {
    final query = _firestore
        .collection('chats')
        .doc(chatId)
        .collection('messages')
        .orderBy('createdAt');
    return (from != null
            ? query.startAtDocument(from)
            : limit == null
                ? query
                : query.limitToLast(limit))
        .snapshots();
  }

  static bool _isValidDocumentId(String value) =>
      value.isNotEmpty &&
      value.trim() == value &&
      value.length <= 128 &&
      !value.contains('/') &&
      !value.contains('..');

  static String _mapCallableError(FirebaseFunctionsException error) {
    const safeServerMessages = <String>{
      'سجّل الدخول أولاً',
      'معرّف الرسالة غير صالح',
      'الحساب غير متاح',
      'غير مسموح',
      'الرسالة غير متاحة',
      'انتهت مهلة الحذف أو الرسالة ليست لك',
    };
    final rawMessage = error.message?.trim() ?? '';
    if (safeServerMessages.contains(rawMessage)) {
      return rawMessage;
    }
    return _mapErrorCode(error.code);
  }

  static String _mapErrorCode(String rawCode) {
    final code = rawCode.trim().toLowerCase().replaceAll('_', '-');
    switch (code) {
      case 'unauthenticated':
        return 'سجّل الدخول أولاً لإتمام الحذف';
      case 'invalid-argument':
        return 'معرّف الرسالة أو المحادثة غير صالح';
      case 'permission-denied':
        return 'انتهت مهلة الحذف أو لا تملك صلاحية حذف هذه الرسالة';
      case 'not-found':
        return 'الرسالة أو المحادثة غير متاحة حالياً';
      case 'resource-exhausted':
        return 'محاولات كثيرة، حاول لاحقاً';
      case 'deadline-exceeded':
      case 'unavailable':
      case 'aborted':
        return 'تعذر الاتصال بالخادم حالياً. أعد المحاولة';
      default:
        return 'تعذر حذف الرسالة لدى الجميع. قد تكون المهلة انتهت أو الاتصال غير متاح';
    }
  }

  Future<void> deleteForEveryone(String chatId, String messageId) async {
    final uid = _auth.currentUser?.uid;
    if (uid == null || uid.trim().isEmpty) {
      throw const ChatDeletionException(
        'سجّل الدخول أولاً لإتمام الحذف',
        code: 'unauthenticated',
      );
    }
    if (!_isValidDocumentId(chatId) || !_isValidDocumentId(messageId)) {
      throw const ChatDeletionException(
        'معرّف الرسالة أو المحادثة غير صالح',
        code: 'invalid-argument',
      );
    }
    try {
      final callable = _functions.httpsCallable(
        'deleteChatMessage',
        options: HttpsCallableOptions(timeout: const Duration(seconds: 30)),
      );
      await callable.call(<String, dynamic>{
        'chatId': chatId,
        'messageId': messageId,
      });
    } on ChatDeletionException {
      rethrow;
    } on FirebaseFunctionsException catch (error) {
      throw ChatDeletionException(
        _mapCallableError(error),
        code: error.code,
      );
    } on TimeoutException {
      throw const ChatDeletionException(
        'انتهت مهلة الاتصال بالخادم. تحقق من الإنترنت وأعد المحاولة',
        code: 'deadline-exceeded',
      );
    } on FirebaseException catch (error) {
      throw ChatDeletionException(
        _mapErrorCode(error.code),
        code: error.code,
      );
    } catch (_) {
      throw const ChatDeletionException(
        'تعذر حذف الرسالة لدى الجميع. قد تكون المهلة انتهت أو الاتصال غير متاح',
        code: 'unknown',
      );
    }
  }

  Future<void> setTyping(String chatId, bool admin, bool typing) async {
    await _firestore.collection('chats').doc(chatId).update({
      admin ? 'adminTypingAt' : 'userTypingAt':
          typing ? FieldValue.serverTimestamp() : null,
    });
  }

  /// بث المحادثات للأدمن
  Stream<QuerySnapshot> chats() {
    return _firestore
        .collection("chats")
        .orderBy(
          "updatedAt",
          descending: true,
        )
        .snapshots();
  }

  /// تصفير عداد المستخدم
  Future<void> markUserRead(
    String chatId,
  ) async {
    await _firestore.collection("chats").doc(chatId).update({
      "unreadUser": 0,
    });

    final currentUser = _auth.currentUser;

    if (currentUser == null) {
      return;
    }

    await NotificationService.markChatNotificationRead(
      userId: currentUser.uid,
      chatId: chatId,
    );
  }

  /// تصفير عداد الأدمن
  Future<void> markAdminRead(
    String chatId,
  ) async {
    await _firestore.collection("chats").doc(chatId).update({
      "unreadAdmin": 0,
    });

    final currentAdmin = _auth.currentUser;

    if (currentAdmin == null) {
      return;
    }

    await NotificationService.markChatNotificationRead(
      userId: currentAdmin.uid,
      chatId: chatId,
    );
  }

  /// إغلاق أو فتح المحادثة
  Future<void> setClosed(
    String chatId,
    bool value,
  ) async {
    await _firestore.collection("chats").doc(chatId).update({
      "isClosed": value,
    });
  }

  /// حذف المحادثة
  Future<void> deleteChat(String chatId) async {
    await _firestore.collection("chats").doc(chatId).delete();
  }
}
