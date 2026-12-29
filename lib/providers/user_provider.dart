import 'dart:async';

import 'package:flutter/material.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import '../representatives/services/referral_context_service.dart';

class UserProvider extends ChangeNotifier {
  String? uid;
  String name = "";
  String phone = "";
  String photoUrl = "";
  bool isAdmin = false;
  bool canReviewBookingPayments = false;
  bool canManageResidentialProjects = false;
  bool isResidentialProjectOwner = false;
  List<String> assignedResidentialProjectIds = const [];
  List<String> ownedResidentialProjectIds = const [];
  bool isRepresentative = false;
  String representativeCode = "";
  String representativeStatus = "";
  int _loadGen = 0;
  StreamSubscription<User?>? _authSubscription;

  UserProvider() {
    if (Firebase.apps.isNotEmpty) {
      _authSubscription = FirebaseAuth.instance.authStateChanges().listen((user) {
        unawaited(ReferralContextService.handleAuthUidChanged(user?.uid));
        loadUser();
      });
    }
  }

  /// Applies profile fields bound to [targetUid] (used by loadUser and tests).
  void applyLoadedProfile({
    required String targetUid,
    Map<String, dynamic>? data,
  }) {
    uid = targetUid;
    if (data != null) {
      name = (data["name"] ?? "").toString();
      phone = (data["phone"] ?? "").toString();
      photoUrl = (data["photoUrl"] ?? data["photo"] ?? "").toString();
      isAdmin = data["isAdmin"] == true;
      canReviewBookingPayments = data["canReviewBookingPayments"] == true;
      canManageResidentialProjects =
          data["canManageResidentialProjects"] == true;
      isResidentialProjectOwner = data["isResidentialProjectOwner"] == true;
      assignedResidentialProjectIds =
          data["assignedResidentialProjectIds"] is List
              ? (data["assignedResidentialProjectIds"] as List)
                  .map((e) => e.toString())
                  .toList()
              : const [];
      ownedResidentialProjectIds = data["ownedResidentialProjectIds"] is List
          ? (data["ownedResidentialProjectIds"] as List)
              .map((e) => e.toString())
              .toList()
          : const [];
      isRepresentative = data["isRepresentative"] == true;
      representativeCode = (data["representativeCode"] ?? "").toString();
      representativeStatus = (data["representativeStatus"] ?? "").toString();
    } else {
      name = "";
      phone = "";
      photoUrl = "";
      isAdmin = false;
      canReviewBookingPayments = false;
      canManageResidentialProjects = false;
      isResidentialProjectOwner = false;
      assignedResidentialProjectIds = const [];
      ownedResidentialProjectIds = const [];
      isRepresentative = false;
      representativeCode = "";
      representativeStatus = "";
    }
    notifyListeners();
  }

  Future<void> loadUser() async {
    final user = FirebaseAuth.instance.currentUser;

    if (user == null) {
      _loadGen++;
      clear();
      return;
    }

    final targetUid = user.uid;
    final gen = ++_loadGen;

    // Never retain a previous user's identity/admin state across account switch.
    if (uid != targetUid) {
      clear(notify: false);
    }

    try {
      final doc = await FirebaseFirestore.instance
          .collection("users")
          .doc(targetUid)
          .get();

      if (gen != _loadGen ||
          FirebaseAuth.instance.currentUser?.uid != targetUid) {
        return;
      }

      if (doc.exists) {
        applyLoadedProfile(targetUid: targetUid, data: doc.data());
      } else {
        applyLoadedProfile(targetUid: targetUid, data: null);
      }
      return;
    } catch (_) {
      if (gen != _loadGen ||
          FirebaseAuth.instance.currentUser?.uid != targetUid) {
        return;
      }
      // Preserve last known state ONLY if it already belongs to targetUid.
      if (uid != targetUid) {
        clear(notify: false);
      }
    }

    notifyListeners();
  }

  void clear({bool notify = true}) {
    uid = null;
    name = "";
    phone = "";
    photoUrl = "";
    isAdmin = false;
    canReviewBookingPayments = false;
    isRepresentative = false;
    representativeCode = "";
    representativeStatus = "";

    if (notify) {
      notifyListeners();
    }
  }

  Future<void> refresh() async {
    await loadUser();
  }

  @override
  void dispose() {
    _authSubscription?.cancel();
    super.dispose();
  }
}
