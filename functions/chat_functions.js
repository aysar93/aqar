const { onCall, HttpsError } = require("firebase-functions/v2/https");
const { onDocumentCreated, onDocumentWritten } = require("firebase-functions/v2/firestore");
const { getFirestore, FieldValue } = require("firebase-admin/firestore");
const { bookingStorageBucket } = require("./booking_storage_bucket");
const { canDeleteMessage, isOfficeOpen } = require("./chat_policy");

async function removeAttachments(chatId, paths, options = {}) {
  function isDirectChatAttachmentPath(targetChatId, path) {
    if (typeof targetChatId !== "string" || !targetChatId || targetChatId.includes("/") || targetChatId.includes("..")) {
      return false;
    }
    if (typeof path !== "string" || !path || path.includes("..") || path.includes("://")) {
      return false;
    }
    const parts = path.split("/");
    if (parts.length !== 4 || parts[1] !== targetChatId || !parts[2]) return false;
    if (parts[0] === "chat_audio") return /^[0-9]+\.m4a$/.test(parts[3]);
    if (parts[0] === "chat_images") return /^[0-9]+\.(jpg|png)$/.test(parts[3]);
    return false;
  }

  async function hasLiveAttachmentReference(messagesRef, path) {
    for (const field of ["audioPath", "imagePath"]) {
      const snapshot = await messagesRef.where(field, "==", path).get();
      if (snapshot.docs.some((doc) => !doc.data()?.deletedAt)) {
        return true;
      }
    }
    return false;
  }

  const unique = [...new Set((paths || []).filter((p) => typeof p === "string" && p.length > 0))];
  const retainedPaths = [];
  const directPaths = [];

  for (const path of unique) {
    if (isDirectChatAttachmentPath(chatId, path)) {
      directPaths.push(path);
    } else {
      // Preserve broker-managed private media (`uploads/private/chat_*`),
      // archives, external URLs, and foreign/invalid paths; private media
      // reclamation stays separated under media_cleanup_policy.js.
      retainedPaths.push(path);
    }
  }

  if (!directPaths.length) {
    return { deleted: 0, retained: true, retainedPaths };
  }

  const bucket = options.bucket || bookingStorageBucket();
  const messagesRef = getFirestore().collection("chats").doc(chatId).collection("messages");
  let deleted = 0;

  for (const path of directPaths) {
    const file = bucket.file(path);
    let metadata = null;
    if (typeof file.getMetadata === "function") {
      try {
        [metadata] = await file.getMetadata();
      } catch (error) {
        if (Number(error?.code) === 404 || error?.code === "storage/object-not-found") {
          continue;
        }
        throw error;
      }
    }
    const stillReferenced = await hasLiveAttachmentReference(messagesRef, path);
    if (stillReferenced) {
      retainedPaths.push(path);
      continue;
    }
    const generation = metadata?.generation;
    try {
      await file.delete({
        ignoreNotFound: true,
        ...(generation != null ? { ifGenerationMatch: generation } : {}),
      });
      deleted++;
    } catch (error) {
      const code = Number(error?.code);
      if (code === 404 || error?.code === "storage/object-not-found") {
        continue;
      }
      if (code === 412) {
        retainedPaths.push(path);
        continue;
      }
      throw error;
    }
  }

  return {
    deleted,
    retained: retainedPaths.length > 0,
    retainedPaths,
  };
}

exports.deleteChatMessage = onCall(async (request) => {
  const uid = request.auth?.uid;
  if (!uid || request.auth?.token?.firebase?.sign_in_provider === "anonymous") {
    throw new HttpsError("unauthenticated", "سجّل الدخول أولاً");
  }
  const { chatId, messageId } = request.data || {};
  if (
    typeof chatId !== "string" ||
    typeof messageId !== "string" ||
    !chatId ||
    !messageId ||
    chatId.trim() !== chatId ||
    messageId.trim() !== messageId ||
    chatId.length > 128 ||
    messageId.length > 128 ||
    chatId.includes("/") ||
    messageId.includes("/") ||
    chatId.includes("..") ||
    messageId.includes("..")
  ) {
    throw new HttpsError("invalid-argument", "معرّف الرسالة غير صالح");
  }
  const db = getFirestore();
  const userSnapshot = await db.collection("users").doc(uid).get();
  if (!userSnapshot.exists) throw new HttpsError("permission-denied", "الحساب غير متاح");
  const user = userSnapshot.data();
  const admin = user.isAdmin === true;
  if ((!admin && chatId !== uid) || (user.isBlocked !== undefined && user.isBlocked !== false)) {
    throw new HttpsError("permission-denied", "غير مسموح");
  }
  const settings = (await db.doc("settings/app_settings").get()).data() || {};
  const chatReference = db.collection("chats").doc(chatId);
  const messageReference = chatReference.collection("messages").doc(messageId);
  let audioPath = "";
  let imagePath = "";
  let alreadyDeleted = false;

  await db.runTransaction(async (transaction) => {
    const [chat, snapshot] = await Promise.all([
      transaction.get(chatReference),
      transaction.get(messageReference),
    ]);
    if (!snapshot.exists || !chat.exists) {
      throw new HttpsError("not-found", "الرسالة غير متاحة");
    }
    const message = snapshot.data();
    if (!canDeleteMessage({ message, uid, admin, now: Date.now(), preferences: settings.chatPreferences })) {
      throw new HttpsError("permission-denied", "انتهت مهلة الحذف أو الرسالة ليست لك");
    }
    // Keep the storage path privately in the audit entry so a retry can clean up
    // a direct legacy attachment even after the visible message becomes a tombstone.
    const auditReference = chatReference.collection("deletionAudit").doc(messageId);
    const recipients = [
      ...new Set(
        [chatId, settings.adminUid].filter(
          (value) => typeof value === "string" && value && !value.includes("/")
        )
      ),
    ];
    const awayDayMatch = /^away_(\d{4}-\d{2}-\d{2})$/.exec(messageId);
    const previewRefs = recipients.map((recipient) =>
      db.collection("notifications").doc(`chat_${chatId}_${recipient}`)
    );
    if (awayDayMatch) {
      previewRefs.push(
        db.collection("notifications").doc(`away_${chatId}_${awayDayMatch[1]}`)
      );
    }

    const [audit, ...previews] = await Promise.all([
      transaction.get(auditReference),
      ...previewRefs.map((ref) => transaction.get(ref)),
    ]);

    audioPath = message.audioPath || audit.data()?.audioPath || "";
    imagePath = message.imagePath || audit.data()?.imagePath || "";
    if (message.deletedAt) {
      alreadyDeleted = true;
      return;
    }

    const chatData = chat.data() || {};
    const senderType = message.senderType;
    const wasUnread = message.isRead !== true && message.status !== "read";
    const chatUpdates = {};

    if (wasUnread) {
      if (senderType === "user" && typeof chatData.unreadAdmin === "number" && chatData.unreadAdmin > 0) {
        chatUpdates.unreadAdmin = Math.max(0, chatData.unreadAdmin - 1);
      } else if (
        (senderType === "admin" || senderType === "system") &&
        typeof chatData.unreadUser === "number" &&
        chatData.unreadUser > 0
      ) {
        chatUpdates.unreadUser = Math.max(0, chatData.unreadUser - 1);
      }
    }

    if (chatData.lastMessageId === messageId) {
      chatUpdates.lastMessage = "تم حذف هذه الرسالة";
      chatUpdates.updatedAt = FieldValue.serverTimestamp();
    }

    transaction.set(messageReference, {
      senderId: message.senderId,
      senderType: message.senderType,
      authorUid: message.authorUid || "",
      createdAt: message.createdAt,
      status: message.status || "sent",
      isRead: message.isRead === true,
      deletedAt: FieldValue.serverTimestamp(),
      deletedBy: uid,
      type: "deleted",
      message: "",
      imageUrl: "",
      audioUrl: "",
      replyToId: "",
    });
    transaction.set(auditReference, {
      messageId,
      deletedBy: uid,
      deletedAt: FieldValue.serverTimestamp(),
      reason: admin ? "moderation" : "sender",
      audioPath,
      imagePath,
    });
    if (Object.keys(chatUpdates).length > 0) {
      transaction.update(chatReference, chatUpdates);
    }

    const expectedRecipient = senderType === "user" ? settings.adminUid : chatId;
    for (const preview of previews) {
      if (!preview.exists) continue;
      const previewData = preview.data() || {};
      const matchesMessage = previewData.messageId === messageId;
      const isExpectedRecipient =
        typeof expectedRecipient === "string" &&
        expectedRecipient.length > 0 &&
        previewData.userId === expectedRecipient;
      const shouldDecrementUnread =
        wasUnread &&
        isExpectedRecipient &&
        typeof previewData.unreadCount === "number" &&
        previewData.unreadCount > 0;
      if (!matchesMessage && !shouldDecrementUnread) continue;
      const previewUpdate = { updatedAt: FieldValue.serverTimestamp() };
      if (matchesMessage) {
        previewUpdate.message = "تم حذف هذه الرسالة";
      }
      if (shouldDecrementUnread) {
        previewUpdate.unreadCount = Math.max(0, previewData.unreadCount - 1);
      }
      transaction.update(preview.ref, previewUpdate);
    }
  });

  let cleanup = { deleted: 0, retained: false, retainedPaths: [] };
  try {
    cleanup = await removeAttachments(chatId, [audioPath, imagePath]);
  } catch (error) {
    console.error("Attachment cleanup deferred to retrying trigger", {
      chatId,
      messageId,
      error: error.message,
    });
  }
  return {
    deleted: true,
    ...(alreadyDeleted ? { alreadyDeleted: true } : {}),
    attachmentsDeleted: cleanup.deleted,
    attachmentsRetained: cleanup.retained,
  };
});

exports.chatDeletedAttachmentCleanup = onDocumentWritten(
  { document: "chats/{chatId}/messages/{messageId}", retry: true },
  async (event) => {
    const afterData = event.data?.after?.exists ? event.data.after.data() : null;
    if (!afterData || !afterData.deletedAt) return;

    // First-transition-only: ignore subsequent writes to an already-deleted message.
    const beforeData = event.data?.before?.exists ? event.data.before.data() : null;
    if (beforeData?.deletedAt) return;

    const audit = await getFirestore()
      .doc(`chats/${event.params.chatId}/deletionAudit/${event.params.messageId}`)
      .get();
    const auditData = audit.data() || {};

    await removeAttachments(event.params.chatId, [
      auditData.audioPath,
      auditData.imagePath,
      beforeData?.audioPath,
      beforeData?.imagePath,
    ]);
  }
);

exports.chatAwayReply = onDocumentCreated("chats/{chatId}/messages/{messageId}", async (event) => {
  const message = event.data?.data();
  if (!message || message.senderType !== "user" || message.deletedAt) return;
  const db = getFirestore();
  const settings = (await db.doc("settings/app_settings").get()).data() || {};
  const preferences = settings.chatPreferences || {};
  const receivedAt = message.createdAt?.toDate() || new Date();
  if (settings.allowChat === false || !preferences.hoursEnabled || isOfficeOpen(preferences, receivedAt)) return;
  const text = String(preferences.awayMessage || "").trim().slice(0, 1000);
  if (!text) return;
  const day = new Date(receivedAt.getTime() + 3 * 3600000).toISOString().slice(0, 10);
  const chatReference = db.collection("chats").doc(event.params.chatId);
  const replyReference = chatReference.collection("messages").doc(`away_${day}`);
  const notificationReference = db.collection("notifications").doc(`away_${event.params.chatId}_${day}`);
  await db.runTransaction(async (transaction) => {
    const [chat, reply, source] = await Promise.all([transaction.get(chatReference), transaction.get(replyReference), transaction.get(event.data.ref)]);
    if (!chat.exists || !source.exists || chat.data().isBlocked || chat.data().isClosed || reply.exists || source.data()?.deletedAt) return;
    transaction.set(replyReference, {
      senderId: "admin", senderType: "system", authorUid: "system", type: "text", message: text,
      createdAt: FieldValue.serverTimestamp(), isRead: false, status: "sent", replyToId: "",
    });
    const update = { unreadUser: FieldValue.increment(1) };
    // Avoid replacing the preview of a newer human message when a trigger is delayed.
    if (chat.data().lastMessageId === event.params.messageId) Object.assign(update, { lastMessage: text, lastMessageId: replyReference.id, lastSender: "admin", updatedAt: FieldValue.serverTimestamp() });
    transaction.update(chatReference, update);
    transaction.set(notificationReference, { ...(process.env.FCM_MIGRATION_ENABLED === 'true' ? { pushTransport: 'fcm_v1' } : {}), messageId: replyReference.id, title: "عقارات الأنبار", message: text, type: "chat_message", userId: event.params.chatId, chatId: event.params.chatId, target: "user", readBy: [], createdAt: FieldValue.serverTimestamp() });
  });
});

exports._removeAttachments = removeAttachments;
