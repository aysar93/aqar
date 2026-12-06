import './trusted_inbox.dart';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'push_migration.dart';

class NotificationService {
  NotificationService._();

  static final FirebaseFirestore _firestore = FirebaseFirestore.instance;

  // =========================================================
  // إرسال إشعار
  // =========================================================

  static Future<void> sendNotification({
    required String title,
    required String message,
    required String type,
    String target = 'all',
    String userId = '',

    // الوجهة المرتبطة بالإشعار
    String propertyId = '',
    String officeId = '',
    String chatId = '',
    String deliveryType = 'external',
    Map<String, dynamic>? extraData,
  }) async {
    if (TrustedInbox.enabled) {
      await TrustedInbox.submit({
        'title': title,
        'message': message,
        'type': type,
        'target': target,
        'userId': userId,
        'propertyId': propertyId,
        'officeId': officeId,
        'chatId': chatId,
        'deliveryType': deliveryType,
        if (extraData != null) ...extraData,
      });
      return;
    }
    final normalizedDeliveryType =
        deliveryType.trim().toLowerCase() == 'internal'
            ? 'internal'
            : 'external';
    final notificationData = <String, dynamic>{
      'title': title,
      'message': message,
      'type': type,
      'target': 'user',
      'deliveryType': normalizedDeliveryType,
      'readBy': <String>[],
      'createdAt': FieldValue.serverTimestamp(),
      if (propertyId.isNotEmpty) 'propertyId': propertyId,
      if (officeId.isNotEmpty) 'officeId': officeId,
      if (chatId.isNotEmpty) 'chatId': chatId,
      if (extraData != null) ...extraData,
      ...PushMigration.fields,
    };

    // =======================================================
    // مستخدم واحد
    // =======================================================

    if (target == 'user') {
      if (userId.trim().isEmpty) {
        debugPrint(
          'NotificationService: userId is empty.',
        );
        return;
      }

      final notificationRef = _firestore.collection('notifications').doc();

      await notificationRef.set({
        ...notificationData,
        'notificationId': notificationRef.id,
        'userId': userId,
      });

      if (normalizedDeliveryType == 'external') {
        await sendPush(
          title: title,
          message: message,
          type: type,
          target: 'user',
          userId: userId,
          propertyId: propertyId,
          officeId: officeId,
          chatId: chatId,
          deliveryType: normalizedDeliveryType,
          notificationId: notificationRef.id,
          extraData: extraData,
        );
      }

      return;
    }

    // =======================================================
    // جميع المستخدمين
    // =======================================================

    final users = await _firestore.collection('users').get();

    WriteBatch batch = _firestore.batch();
    var operations = 0;
    final broadcastId = 'broadcast_${DateTime.now().microsecondsSinceEpoch}';

    Future<void> commitBatch() async {
      if (operations == 0) return;
      await batch.commit();
      batch = _firestore.batch();
      operations = 0;
    }

    for (final user in users.docs) {
      final doc = _firestore.collection('notifications').doc();

      batch.set(
        doc,
        {
          ...notificationData,
          'notificationId': doc.id,
          'broadcastId': broadcastId,
          'userId': user.id,
        },
      );

      operations++;

      if (operations >= 450) {
        await commitBatch();
      }
    }

    await commitBatch();

    if (normalizedDeliveryType == 'external') {
      await sendPush(
        title: title,
        message: message,
        type: type,
        target: 'all',
        propertyId: propertyId,
        officeId: officeId,
        chatId: chatId,
        deliveryType: normalizedDeliveryType,
        notificationId: broadcastId,
        extraData: extraData,
      );
    }
  }

  // =========================================================
  // إشعار داخلي لمتابعي مكتب عند نشر عقار
  // لا يستخدم FCM أو OneSignal أو أي Push خارجي.
  // =========================================================

  static Future<int> notifyOfficeFollowersOfNewProperty({
    required String officeId,
    required String propertyId,
    required String propertyTitle,
    String officeName = '',
  }) async {
    if (TrustedInbox.enabled) return 0; // Approved property source owns fanout.
    final normalizedOfficeId = officeId.trim();
    final normalizedPropertyId = propertyId.trim();

    if (normalizedOfficeId.isEmpty || normalizedPropertyId.isEmpty) {
      return 0;
    }

    final followersSnapshot = await _firestore
        .collection('office_followers')
        .where(
          'officeId',
          isEqualTo: normalizedOfficeId,
        )
        .where(
          'isActive',
          isEqualTo: true,
        )
        .get();

    if (followersSnapshot.docs.isEmpty) {
      return 0;
    }

    // نكتب كل إشعار متابع موثّق (بمعرف مركّب) بشكل مستقل حتى لا يؤدي
    // مستند legacy قديم أو فشل إشعار واحد إلى إلغاء بقية الإشعارات،
    // ولا نعدّ الإشعار ناجحاً إلا بعد نجاح كتابته فعلياً.
    var createdCount = 0;

    for (final followerDoc in followersSnapshot.docs) {
      final follower = followerDoc.data();
      final userId = (follower['userId'] ?? '').toString().trim();

      if (userId.isEmpty) continue;

      final expectedDocId = '${normalizedOfficeId}_$userId';
      if (followerDoc.id != expectedDocId) {
        debugPrint(
          'NotificationService: skipping legacy office_followers doc '
          '${followerDoc.id} (expected composite id $expectedDocId) for review.',
        );
        continue;
      }

      try {
        final notificationRef = _firestore.collection('notifications').doc();
        await notificationRef.set({
          'title': officeName.trim().isEmpty
              ? 'عقار جديد'
              : 'عقار جديد من $officeName',
          'message': propertyTitle.trim().isEmpty
              ? 'تم نشر عقار جديد من المكتب الذي تتابعه.'
              : 'تم نشر عقار جديد: ${propertyTitle.trim()}',
          'type': 'property',
          'target': 'user',
          'deliveryType': 'internal',
          'userId': userId,
          'propertyId': normalizedPropertyId,
          'officeId': normalizedOfficeId,
          'officeName': officeName.trim(),
          'readBy': <String>[],
          'createdAt': FieldValue.serverTimestamp(),
          'isOfficeFollowerNotification': true,
        });
        createdCount++;
      } catch (e) {
        debugPrint(
          'NotificationService: failed office follower notification for '
          '$userId on office $normalizedOfficeId: $e',
        );
      }
    }

    return createdCount;
  }

  // =========================================================
// إشعار المحادثة - وثيقة واحدة لكل محادثة ولكل مستلم
// =========================================================

  static Future<void> sendChatNotification({
    String messageId = '',
    required String userId,
    required String chatId,
    required String title,
    required String message,
    required int unreadCount,
  }) async {
    if (TrustedInbox.enabled) return; // Message source owns publication.
    if (userId.trim().isEmpty || chatId.trim().isEmpty) {
      debugPrint(
        'NotificationService: '
        'Cannot send chat notification - userId/chatId is empty.',
      );
      return;
    }

    // وثيقة ثابتة لنفس المحادثة ونفس المستلم.
    // الرسائل الجديدة تحدثها بدل إنشاء إشعار جديد.
    final notificationId = 'chat_${chatId}_$userId';

    final notificationRef =
        _firestore.collection('notifications').doc(notificationId);

    try {
      await notificationRef.set({
        'title': title,
        'message': message,
        'type': 'chat_message',
        'target': 'user',
        'userId': userId,
        'chatId': chatId,
        'unreadCount': unreadCount,
        'deliveryType': 'external',
        ...PushMigration.fields,
        if (messageId.isNotEmpty) 'messageId': messageId,
        'readBy': <String>[],
        'createdAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
    } catch (e) {
      debugPrint('NotificationService: chat notification doc write failed: $e');
    }

    await sendPush(
      title: title,
      message: message,
      type: 'chat_message',
      target: 'user',
      userId: userId,
      chatId: chatId,
      deliveryType: 'external',
      notificationId: notificationId,
      extraData: {
        'unreadCount': unreadCount,
        'collapseId': 'chat_$chatId',
      },
    );
  }

// =========================================================
// تعليم إشعار المحادثة كمقروء
// =========================================================

  static Future<void> markChatNotificationRead({
    required String userId,
    required String chatId,
  }) async {
    if (userId.trim().isEmpty || chatId.trim().isEmpty) {
      return;
    }

    // Includes both the collapsed human-message notification and daily away replies.
    final snapshot = await _firestore
        .collection(TrustedInbox.visibleCollection)
        .where('userId', isEqualTo: userId)
        .where('chatId', isEqualTo: chatId)
        .where('type', isEqualTo: 'chat_message')
        .get();
    final unread = snapshot.docs.where((doc) {
      final data = doc.data();
      return !(data['readBy'] is List &&
              (data['readBy'] as List).contains(userId)) ||
          data['unreadCount'] != 0;
    }).toList();
    for (var start = 0; start < unread.length; start += 400) {
      final batch = _firestore.batch();
      for (final doc in unread.skip(start).take(400)) {
        batch.update(doc.reference, {
          'unreadCount': 0,
          'readBy': FieldValue.arrayUnion([userId]),
          'updatedAt': FieldValue.serverTimestamp(),
        });
      }
      await batch.commit();
    }
  }

  // =========================================================
  // إرسال Push عبر Firebase Cloud Functions (FCM v1)
  // تم إيقاف خادم Vercel الخارجي غير الموثّق نهائياً؛
  // أي وثيقة في notifications/{id} بـ deliveryType=='external'
  // يتم تسليمها حصرياً وبلا تكرار عبر deliverAqarPushNotification.
  // =========================================================

  static Future<void> sendPush({
    required String title,
    required String message,
    required String type,
    required String target,
    String userId = '',
    String propertyId = '',
    String officeId = '',
    String chatId = '',
    String deliveryType = 'external',
    String notificationId = '',
    Map<String, dynamic>? extraData,
  }) async {
    // Firestore `notifications/{notificationId}` owns authoritative FCM v1
    // delivery via `deliverAqarPushNotification`. Never invoke the retired,
    // unauthenticated Vercel endpoint or duplicate push providers.
    if (kDebugMode) {
      debugPrint(
        'NotificationService.sendPush: delegated to Firebase FCM v1 '
        '(type=$type, target=$target, deliveryType=$deliveryType, '
        'notificationId=$notificationId)',
      );
    }
  }

  // =========================================================
  // إشعارات المستخدم
  // =========================================================

  static Stream<QuerySnapshot<Map<String, dynamic>>> userNotifications(
    String uid,
  ) {
    return TrustedInbox.forUser(uid)
        .orderBy(
          'createdAt',
          descending: true,
        )
        .snapshots();
  }
}
