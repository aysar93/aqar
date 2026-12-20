import 'package:cached_network_image/cached_network_image.dart';
import '../analytics/services/app_activity_service.dart';
import '../moderation/blocked_users_screen.dart';
import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:path_provider/path_provider.dart';
import 'package:provider/provider.dart';
import '../providers/user_provider.dart';
import '../services/media_store.dart';
import '../services/fcm_service.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  //---------------------------------------
  // Controllers
  //---------------------------------------
  final _formKey = GlobalKey<FormState>();
  final nameController = TextEditingController();
  final phoneController = TextEditingController();
  String contactEmail = "";

  //---------------------------------------
  // State
  //---------------------------------------

  bool loading = true;
  bool saving = false;
  bool uploadingImage = false;
  double uploadProgress = 0;

  bool notificationsEnabled = true;

  File? selectedImage;

  String photoUrl = "";

  final picker = ImagePicker();

  User? get currentUser => FirebaseAuth.instance.currentUser;

  bool get canEditPhone {
    return phoneController.text.trim().isEmpty;
  }

  @override
  void initState() {
    super.initState();
    loadUserData();
  }

  @override
  void dispose() {
    nameController.dispose();
    phoneController.dispose();
    super.dispose();
  }
  //-----------------------------------------------------
  // Load User Data
  //-----------------------------------------------------

  Future<void> loadUserData() async {
    final user = currentUser;

    if (user == null) {
      setState(() => loading = false);
      return;
    }

    try {
      final doc = await FirebaseFirestore.instance
          .collection("users")
          .doc(user.uid)
          .get();

      if (doc.exists) {
        final data = doc.data()!;

        nameController.text = data["name"] ?? "";

        phoneController.text = data["phone"] ?? "";
        contactEmail = data["email"] ?? "";

        photoUrl = data["photoUrl"] ?? "";

        notificationsEnabled = data["notificationsEnabled"] ?? true;
      }
    } catch (e) {
      debugPrint("Load User Error: $e");
    }

    if (mounted) {
      setState(() {
        loading = false;
      });
    }
  }
  //-----------------------------------------------------
  // Pick Profile Image
  //-----------------------------------------------------

  Future<void> pickImage(ImageSource source) async {
    try {
      final image = await picker.pickImage(source: source, imageQuality: 85);

      if (image == null) return;

      final compressedImage = await compressImage(File(image.path));

      setState(() {
        selectedImage = compressedImage;
      });
    } catch (e) {
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text("حدث خطأ أثناء اختيار الصورة\n$e")),
      );
    }
  }
  //-----------------------------------------------------
  // Compress Image
  //-----------------------------------------------------

  Future<File> compressImage(File file) async {
    final dir = await getTemporaryDirectory();

    final targetPath =
        "${dir.path}/${DateTime.now().millisecondsSinceEpoch}.jpg";

    final compressed = await FlutterImageCompress.compressAndGetFile(
      file.absolute.path,
      targetPath,
      quality: 80,
      minWidth: 1080,
      minHeight: 1080,
    );

    if (compressed == null) {
      return file;
    }

    return File(compressed.path);
  }
  //-----------------------------------------------------
  // Select Image Source
  //-----------------------------------------------------

  Future<void> showImageSourceDialog() async {
    await showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xff1E293B),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(25)),
      ),
      builder: (context) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text(
                  "تغيير الصورة الشخصية",
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                    color: Colors.white,
                  ),
                ),
                const SizedBox(height: 20),
                ListTile(
                  leading: const Icon(
                    Icons.camera_alt,
                    color: Color(0xffC5A16B),
                  ),
                  title: const Text(
                    "التقاط صورة",
                    style: TextStyle(color: Colors.white),
                  ),
                  onTap: () {
                    Navigator.pop(context);
                    pickImage(ImageSource.camera);
                  },
                ),
                ListTile(
                  leading: const Icon(
                    Icons.photo_library,
                    color: Color(0xffC5A16B),
                  ),
                  title: const Text(
                    "اختيار من المعرض",
                    style: TextStyle(color: Colors.white),
                  ),
                  onTap: () {
                    Navigator.pop(context);
                    pickImage(ImageSource.gallery);
                  },
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _toggleNotifications(bool value) async {
    if (saving) return;

    final previousValue = notificationsEnabled;

    setState(() {
      notificationsEnabled = value;
    });

    bool success = false;

    if (value) {
      success = await FCMService.enableNotifications();
    } else {
      success = await FCMService.disableNotifications();
    }

    if (!mounted) return;

    if (!success) {
      setState(() {
        notificationsEnabled = previousValue;
      });

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            value
                ? "لم يتم تفعيل الإشعارات. تحقق من صلاحية الإشعارات في إعدادات الهاتف."
                : "تعذر إيقاف الإشعارات. حاول مرة أخرى",
          ),
        ),
      );

      return;
    }

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(value ? "تم تشغيل الإشعارات" : "تم إيقاف الإشعارات"),
      ),
    );
  }
  //-----------------------------------------------------
  // Save Changes
  //-----------------------------------------------------

  Future<void> saveChanges() async {
    final user = currentUser;

    if (user == null) return;

    if (!_formKey.currentState!.validate()) {
      return;
    }

    setState(() {
      saving = true;
    });

    try {
      String imageUrl = photoUrl;

      //-------------------------------------------------
      // Upload new image if selected
      //-------------------------------------------------

      if (selectedImage != null) {
        setState(() {
          uploadingImage = true;
        });

        final uploadedUrl = await uploadMediaImage(selectedImage!, purpose: MediaPurpose.avatar);

        if (uploadedUrl != null) {
          imageUrl = uploadedUrl;
        }

        if (mounted) {
          setState(() {
            uploadingImage = false;
          });
        }
      }

      //-------------------------------------------------
      // Save user data
      //-------------------------------------------------

      await FirebaseFirestore.instance.collection("users").doc(user.uid).set({
        "name": nameController.text.trim(),
        "phone": phoneController.text.trim(),
        "photoUrl": imageUrl,
        "notificationsEnabled": notificationsEnabled,
        "updatedAt": FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));

      try {
        final trimmedName = nameController.text.trim();
        if (trimmedName.isNotEmpty) {
          await user.updateDisplayName(trimmedName);
        }
        if (imageUrl.trim().isNotEmpty) {
          await user.updatePhotoURL(imageUrl.trim());
        }
      } catch (_) {}

      photoUrl = imageUrl;

      if (!mounted) return;

      await context.read<UserProvider>().refresh();

      if (!mounted) return;

      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text("تم حفظ التغييرات بنجاح ✅")));
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text("حدث خطأ أثناء الحفظ\n$e")));
      }
    }

    if (mounted) {
      setState(() {
        saving = false;
      });
    }
  }

  //-----------------------------------------------------
  // Change Password
  //-----------------------------------------------------

  Future<void> changePassword() async {
    final user = currentUser;
    if (user == null) return;

    final supportsPassword = user.providerData.any(
      (provider) => provider.providerId == EmailAuthProvider.PROVIDER_ID,
    );

    if (!supportsPassword || user.email == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            "هذا الحساب لا يستخدم كلمة مرور محلية. استخدم طريقة تسجيل الدخول الأصلية.",
          ),
        ),
      );
      return;
    }

    final changed = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _ChangePasswordDialog(user: user),
    );

    if (!mounted) return;

    if (changed == true) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text("تم تغيير كلمة المرور بنجاح ✅"),
        ),
      );
    }
  }

  Future<String?> askPassword() async {
    final controller = TextEditingController();

    return await showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (context) {
        return AlertDialog(
          title: const Text("تأكيد حذف الحساب"),
          content: TextField(
            controller: controller,
            obscureText: true,
            decoration: const InputDecoration(
              labelText: "كلمة المرور",
              border: OutlineInputBorder(),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () {
                Navigator.pop(context);
              },
              child: const Text("إلغاء"),
            ),
            ElevatedButton(
              onPressed: () {
                Navigator.pop(context, controller.text.trim());
              },
              child: const Text("متابعة"),
            ),
          ],
        );
      },
    );
  }
  //-----------------------------------------------------
  // Delete Account
  //-----------------------------------------------------

  Future<void> deleteAccount() async {
    final user = currentUser;

    if (user == null) return;

    final userEmail = user.email?.trim() ?? '';
    final hasPasswordProvider =
        user.providerData.any((p) => p.providerId == 'password');

    if (hasPasswordProvider && userEmail.isNotEmpty) {
      final password = await askPassword();
      if (password == null || password.isEmpty) {
        return;
      }
      try {
        final credential = EmailAuthProvider.credential(
          email: userEmail,
          password: password,
        );
        await user.reauthenticateWithCredential(credential);
      } on FirebaseAuthException catch (e) {
        if (!mounted) return;
        String message = "حدث خطأ.";
        switch (e.code) {
          case "wrong-password":
          case "invalid-credential":
            message = "كلمة المرور غير صحيحة.";
            break;
          case "requires-recent-login":
            message = "يرجى تسجيل الدخول مرة أخرى ثم إعادة المحاولة.";
            break;
          default:
            message = e.message ?? "تعذر التحقق من كلمة المرور.";
        }
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(message)));
        return;
      }
    }

    try {
      await AppActivityService.instance.beginSignIn();

      // Authoritative server-side cleanup: safely deletes owned phone/email login indexes
      // inside transactions, cleans user subcollections & push tokens, and deletes Auth.
      await FirebaseFunctions.instance.httpsCallable('deleteUserAccount').call({
        'requireRecentLogin': true,
      });

      await FirebaseAuth.instance.signOut();

      if (!mounted) return;

      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text("تم حذف الحساب بنجاح")));

      Navigator.of(context).popUntil((route) => route.isFirst);
    } on FirebaseFunctionsException catch (e) {
      if (!mounted) return;
      final message = e.message?.trim().isNotEmpty == true
          ? e.message!
          : "تعذر حذف الحساب حالياً، يمكنك إعادة المحاولة.";
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(message)));
    } on FirebaseAuthException catch (e) {
      if (!mounted) return;

      String message = "حدث خطأ.";

      switch (e.code) {
        case "wrong-password":
        case "invalid-credential":
          message = "كلمة المرور غير صحيحة.";
          break;

        case "requires-recent-login":
          message = "يرجى تسجيل الدخول مرة أخرى ثم إعادة المحاولة.";
          break;

        default:
          message = e.message ?? "حدث خطأ.";
      }

      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(message)));
    } catch (e) {
      if (!mounted) return;

      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text("حدث خطأ:\n$e")));
    } finally {
      await AppActivityService.instance.finishSignIn();
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final scaffoldBg =
        isDark ? const Color(0xff0F172A) : const Color(0xFFF8FAFC);
    final cardBg = isDark ? const Color(0xff1E293B) : Colors.white;
    final textColor = isDark ? Colors.white : const Color(0xFF0F172A);
    final subTextColor = isDark ? Colors.white60 : const Color(0xFF64748B);
    final fieldFillColor = isDark ? const Color(0xff1E293B) : Colors.white;
    final readOnlyFieldFill =
        isDark ? const Color(0xff26354D) : const Color(0xFFF1F5F9);
    final borderColor = isDark ? Colors.white12 : const Color(0xFFE2E8F0);
    const goldColor = Color(0xffC5A16B);

    if (loading) {
      return Scaffold(
        backgroundColor: scaffoldBg,
        body: const Center(
          child: CircularProgressIndicator(color: goldColor),
        ),
      );
    }

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: scaffoldBg,

        appBar: AppBar(
          backgroundColor: scaffoldBg,
          foregroundColor: textColor,
          elevation: 0,
          centerTitle: true,
          title: Text(
            "الملف الشخصي",
            style: TextStyle(
              fontWeight: FontWeight.bold,
              color: textColor,
            ),
          ),
        ),

        body: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: Form(
              key: _formKey,
              child: Column(
                children: [
                  //--------------------------------
                  // Profile Image
                  //--------------------------------
                  Stack(
                    alignment: Alignment.bottomRight,
                    children: [
                      GestureDetector(
                        onTap: showImageSourceDialog,
                        child: Container(
                        padding: const EdgeInsets.all(4),
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: cardBg,
                          border: Border.all(
                            color: goldColor,
                            width: 2.5,
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: goldColor.withValues(alpha: .22),
                              blurRadius: 18,
                              spreadRadius: 1,
                            ),
                            BoxShadow(
                              color: Colors.black.withValues(alpha: .15),
                              blurRadius: 14,
                              offset: const Offset(0, 6),
                            ),
                          ],
                        ),
                        child: CircleAvatar(
                          radius: 55,
                          backgroundColor: fieldFillColor,
                          backgroundImage: selectedImage != null
                              ? FileImage(selectedImage!)
                                  as ImageProvider<Object>
                              : photoUrl.isNotEmpty
                                  ? CachedNetworkImageProvider(photoUrl)
                                  : null,
                          child: selectedImage == null && photoUrl.isEmpty
                              ? const Icon(
                                  Icons.person_rounded,
                                  size: 55,
                                  color: goldColor,
                                )
                              : null,
                        ),
                      ),
                      ),
                      if (uploadingImage)
                        Positioned.fill(
                          child: Container(
                            decoration: BoxDecoration(
                              color: Colors.black54,
                              borderRadius: BorderRadius.circular(60),
                            ),
                            child: Center(
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  CircularProgressIndicator(
                                    value: uploadProgress,
                                    color: goldColor,
                                  ),
                                  const SizedBox(height: 12),
                                  Text(
                                    "${(uploadProgress * 100).toStringAsFixed(0)}%",
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      InkWell(
                        onTap: showImageSourceDialog,
                        borderRadius: BorderRadius.circular(30),
                        child: Container(
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: goldColor,
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: scaffoldBg,
                              width: 3,
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withValues(alpha: .20),
                                blurRadius: 8,
                                offset: const Offset(0, 3),
                              ),
                            ],
                          ),
                          child: const Icon(
                            Icons.camera_alt,
                            size: 20,
                            color: Colors.black,
                          ),
                        ),
                      ),
                    ],
                  ),

                  const SizedBox(height: 30),

                  //--------------------------------
                  // Name
                  //--------------------------------
                  TextFormField(
                    controller: nameController,
                    validator: (value) {
                      if (value == null || value.trim().isEmpty) {
                        return "الرجاء إدخال الاسم";
                      }

                      if (value.trim().length < 3) {
                        return "الاسم قصير جداً";
                      }

                      return null;
                    },
                    style: TextStyle(color: textColor),
                    decoration: InputDecoration(
                      labelText: "الاسم",
                      labelStyle: TextStyle(color: subTextColor),
                      prefixIcon: const Icon(Icons.person, color: goldColor),
                      filled: true,
                      fillColor: fieldFillColor,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                        borderSide: BorderSide(color: borderColor),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                        borderSide: BorderSide(color: borderColor),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                        borderSide: const BorderSide(color: goldColor, width: 1.5),
                      ),
                    ),
                  ),

                  const SizedBox(height: 18),

                  //--------------------------------
                  // Phone
                  //--------------------------------
                  TextFormField(
                    controller: phoneController,
                    readOnly: !canEditPhone,
                    validator: (value) {
                      if (value == null || value.isEmpty) {
                        return "أدخل رقم الهاتف";
                      }

                      if (value.length < 11) {
                        return "رقم الهاتف غير صحيح";
                      }

                      return null;
                    },
                    keyboardType: TextInputType.phone,
                    style: TextStyle(color: textColor),
                    decoration: InputDecoration(
                      labelText: "رقم الهاتف",
                      labelStyle: TextStyle(color: subTextColor),
                      helperText: canEditPhone
                          ? "أدخل رقم الهاتف لإكمال بيانات الحساب"
                          : "لتغيير رقم تسجيل الدخول تواصل مع الإدارة",
                      helperStyle: TextStyle(color: subTextColor),
                      prefixIcon: const Icon(Icons.phone, color: goldColor),
                      filled: true,
                      fillColor: canEditPhone ? fieldFillColor : readOnlyFieldFill,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                        borderSide: BorderSide(color: borderColor),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                        borderSide: BorderSide(color: borderColor),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                        borderSide: const BorderSide(color: goldColor, width: 1.5),
                      ),
                    ),
                  ),

                  const SizedBox(height: 18),

                  //--------------------------------
                  // Email
                  //--------------------------------
                  TextFormField(
                    initialValue: contactEmail,
                    enabled: false,
                    style: TextStyle(color: subTextColor),
                    decoration: InputDecoration(
                      labelText: "البريد الإلكتروني",
                      labelStyle: TextStyle(color: subTextColor),
                      prefixIcon: const Icon(Icons.email, color: goldColor),
                      filled: true,
                      fillColor: readOnlyFieldFill,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                        borderSide: BorderSide(color: borderColor),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                        borderSide: BorderSide(color: borderColor),
                      ),
                    ),
                  ),

                  const SizedBox(height: 25),

                  Card(
                    color: cardBg,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                      side: BorderSide(color: borderColor),
                    ),
                    child: ListTile(
                      leading:
                          const Icon(Icons.block, color: goldColor),
                      title: Text(
                        'المستخدمون المحظورون',
                        style: TextStyle(color: textColor, fontWeight: FontWeight.bold),
                      ),
                      trailing:
                          Icon(Icons.chevron_left, color: subTextColor),
                      onTap: () => Navigator.of(context).push(MaterialPageRoute(
                          builder: (_) => const BlockedUsersScreen())),
                    ),
                  ),
                  const SizedBox(height: 20),

                  //--------------------------------
                  // Notifications
                  //--------------------------------
                  Card(
                    color: cardBg,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                      side: BorderSide(color: borderColor),
                    ),
                    child: SwitchListTile(
                      value: notificationsEnabled,
                      activeThumbColor: goldColor,
                      activeTrackColor: goldColor.withValues(alpha: 0.35),
                      title: Text(
                        "الإشعارات",
                        style: TextStyle(color: textColor, fontWeight: FontWeight.bold),
                      ),
                      subtitle: Text(
                        "تشغيل أو إيقاف إشعارات التطبيق",
                        style: TextStyle(color: subTextColor),
                      ),
                      onChanged: _toggleNotifications,
                    ),
                  ),

                  const SizedBox(height: 20),

                  //--------------------------------
                  // Change Password
                  //--------------------------------
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      icon: const Icon(Icons.lock_outline),
                      label: const Text("تغيير كلمة المرور"),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: const Color(0xffC5A16B),
                        side: const BorderSide(color: Color(0xffC5A16B)),
                        padding: const EdgeInsets.symmetric(vertical: 16),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      onPressed: changePassword,
                    ),
                  ),

                  const SizedBox(height: 15),

                  //--------------------------------
                  // Save Button
                  //--------------------------------
                  SizedBox(
                    width: double.infinity,
                    height: 55,
                    child: ElevatedButton.icon(
                      icon: saving
                          ? const SizedBox(
                              width: 22,
                              height: 22,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.black,
                              ),
                            )
                          : const Icon(Icons.save),
                      label: Text(saving ? "جاري الحفظ..." : "حفظ التغييرات"),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xffC5A16B),
                        foregroundColor: Colors.black,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      onPressed: saving ? null : saveChanges,
                    ),
                  ),

                  const SizedBox(height: 30),

                  //--------------------------------
                  // Delete Account
                  //--------------------------------
                  SizedBox(
                    width: double.infinity,
                    child: TextButton.icon(
                      icon: const Icon(
                        Icons.delete_forever_rounded,
                        color: Colors.redAccent,
                      ),
                      label: const Text(
                        "حذف الحساب",
                        style: TextStyle(
                          color: Colors.redAccent,
                          fontWeight: FontWeight.bold,
                          fontSize: 16,
                        ),
                      ),
                      onPressed: () async {
                        final result = await showModalBottomSheet<bool>(
                          context: context,
                          isScrollControlled: true,
                          backgroundColor: cardBg,
                          shape: const RoundedRectangleBorder(
                            borderRadius: BorderRadius.vertical(
                              top: Radius.circular(30),
                            ),
                          ),
                          builder: (context) {
                            return SafeArea(
                              child: Padding(
                                padding: const EdgeInsets.fromLTRB(
                                  24,
                                  28,
                                  24,
                                  24,
                                ),
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    CircleAvatar(
                                      radius: 34,
                                      backgroundColor: isDark
                                          ? const Color(0xff3A1D1D)
                                          : const Color(0xffFEE2E2),
                                      child: const Icon(
                                        Icons.delete_forever_rounded,
                                        color: Colors.redAccent,
                                        size: 38,
                                      ),
                                    ),
                                    const SizedBox(height: 20),
                                    Text(
                                      "حذف الحساب",
                                      style: TextStyle(
                                        color: textColor,
                                        fontSize: 24,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                    const SizedBox(height: 12),
                                    Text(
                                      "سيتم حذف حسابك نهائياً مع جميع البيانات المرتبطة به",
                                      textAlign: TextAlign.center,
                                      style: TextStyle(
                                        color: subTextColor,
                                        height: 1.6,
                                      ),
                                    ),
                                    const SizedBox(height: 18),
                                    Container(
                                      width: double.infinity,
                                      padding: const EdgeInsets.all(16),
                                      decoration: BoxDecoration(
                                        color:
                                            Colors.red.withValues(alpha: .08),
                                        borderRadius: BorderRadius.circular(16),
                                        border: Border.all(
                                          color:
                                              Colors.red.withValues(alpha: .25),
                                        ),
                                      ),
                                      child: Row(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          const Icon(
                                            Icons.warning_amber_rounded,
                                            color: Colors.redAccent,
                                          ),
                                          const SizedBox(width: 10),
                                          Expanded(
                                            child: Text(
                                              "لا يمكن استعادة الحساب أو البيانات بعد تنفيذ عملية الحذف",
                                              style: TextStyle(
                                                color: subTextColor,
                                                height: 1.5,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    const SizedBox(height: 28),
                                    SizedBox(
                                      width: double.infinity,
                                      height: 55,
                                      child: ElevatedButton.icon(
                                        style: ElevatedButton.styleFrom(
                                          backgroundColor: const Color(
                                            0xffB71C1C,
                                          ),
                                          shape: RoundedRectangleBorder(
                                            borderRadius: BorderRadius.circular(
                                              16,
                                            ),
                                          ),
                                        ),
                                        icon: const Icon(
                                          Icons.delete_forever_rounded,
                                        ),
                                        label: const Text(
                                          "حذف الحساب نهائياً",
                                          style: TextStyle(
                                            fontSize: 17,
                                            fontWeight: FontWeight.bold,
                                          ),
                                        ),
                                        onPressed: () {
                                          Navigator.pop(context, true);
                                        },
                                      ),
                                    ),
                                    const SizedBox(height: 10),
                                    TextButton(
                                      onPressed: () {
                                        Navigator.pop(context, false);
                                      },
                                      child: const Text(
                                        "إلغاء",
                                        style: TextStyle(
                                          color: goldColor,
                                          fontWeight: FontWeight.bold,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            );
                          },
                        );

                        if (result == true) {
                          await deleteAccount();
                        }
                      },
                    ),
                  ),

                  const SizedBox(height: 25),
                ],
              ), // Column
            ), // Form
          ), // SingleChildScrollView
        ), // SafeArea
      ), // Scaffold
    ); // Directionality
  }
}

class _ChangePasswordDialog extends StatefulWidget {
  final User user;

  const _ChangePasswordDialog({
    required this.user,
  });

  @override
  State<_ChangePasswordDialog> createState() => _ChangePasswordDialogState();
}

class _ChangePasswordDialogState extends State<_ChangePasswordDialog> {
  final _formKey = GlobalKey<FormState>();

  final _oldPasswordController = TextEditingController();
  final _newPasswordController = TextEditingController();
  final _confirmPasswordController = TextEditingController();

  bool _obscureOld = true;
  bool _obscureNew = true;
  bool _obscureConfirm = true;
  bool _submitting = false;

  @override
  void dispose() {
    _oldPasswordController.dispose();
    _newPasswordController.dispose();
    _confirmPasswordController.dispose();
    super.dispose();
  }

  InputDecoration _fieldDecoration({
    required String label,
    required IconData icon,
    required bool obscure,
    required VoidCallback toggle,
    required Color fieldFill,
    required Color subTextColor,
    required Color goldColor,
    required Color borderColor,
    double labelFontSize = 12,
  }) {
    return InputDecoration(
      labelText: label,
      labelStyle: TextStyle(
        fontSize: labelFontSize,
        color: subTextColor,
      ),
      floatingLabelStyle: TextStyle(
        fontSize: labelFontSize,
        color: goldColor,
      ),
      prefixIcon: Icon(
        icon,
        color: goldColor,
        size: 21,
      ),
      suffixIcon: IconButton(
        onPressed: toggle,
        icon: Icon(
          obscure ? Icons.visibility_off_rounded : Icons.visibility_rounded,
          size: 21,
          color: subTextColor,
        ),
      ),
      filled: true,
      fillColor: fieldFill,
      contentPadding: const EdgeInsets.symmetric(
        horizontal: 14,
        vertical: 14,
      ),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(
          color: borderColor,
        ),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(
          color: goldColor,
          width: 1.5,
        ),
      ),
    );
  }

  Future<void> _submit() async {
    if (_submitting) return;

    if (!(_formKey.currentState?.validate() ?? false)) {
      return;
    }

    setState(() {
      _submitting = true;
    });

    try {
      final credential = EmailAuthProvider.credential(
        email: widget.user.email!,
        password: _oldPasswordController.text,
      );

      await widget.user.reauthenticateWithCredential(credential);
      await widget.user.updatePassword(_newPasswordController.text);

      if (!mounted) return;

      // نغلق النافذة فقط، ورسالة النجاح تظهر من الصفحة الأم
      // بعد انتهاء إغلاق الـ Dialog بالكامل.
      Navigator.of(context).pop(true);
    } on FirebaseAuthException catch (e) {
      String message;

      switch (e.code) {
        case "wrong-password":
        case "invalid-credential":
          message = "كلمة المرور القديمة غير صحيحة.";
          break;
        case "weak-password":
          message = "كلمة المرور الجديدة ضعيفة.";
          break;
        case "requires-recent-login":
          message = "يرجى تسجيل الدخول مجددًا ثم إعادة المحاولة.";
          break;
        case "too-many-requests":
          message = "محاولات كثيرة. حاول بعد قليل.";
          break;
        default:
          message = e.message ?? "تعذر تغيير كلمة المرور.";
      }

      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(message)),
      );

      setState(() {
        _submitting = false;
      });
    } catch (e) {
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text("تعذر تغيير كلمة المرور\n$e"),
        ),
      );

      setState(() {
        _submitting = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final dialogBg = isDark ? const Color(0xff1E293B) : Colors.white;
    final textColor = isDark ? Colors.white : const Color(0xFF0F172A);
    final subTextColor = isDark ? Colors.white60 : const Color(0xFF64748B);
    final fieldFill = isDark ? const Color(0xff0F172A) : const Color(0xFFF1F5F9);
    final borderColor = isDark ? Colors.white12 : const Color(0xFFE2E8F0);
    const goldColor = Color(0xffC5A16B);

    return Directionality(
      textDirection: TextDirection.rtl,
      child: AlertDialog(
        backgroundColor: dialogBg,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(24),
          side: BorderSide(
            color: goldColor.withValues(alpha: .35),
          ),
        ),
        titlePadding: const EdgeInsets.fromLTRB(22, 22, 22, 8),
        contentPadding: const EdgeInsets.fromLTRB(22, 8, 22, 14),
        actionsPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        title: Row(
          children: [
            CircleAvatar(
              radius: 22,
              backgroundColor: isDark ? const Color(0xff0F172A) : const Color(0xFFF1F5F9),
              child: const Icon(
                Icons.lock_reset_rounded,
                color: goldColor,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                "تغيير كلمة المرور",
                style: TextStyle(
                  color: textColor,
                  fontWeight: FontWeight.bold,
                  fontSize: 20,
                ),
              ),
            ),
          ],
        ),
        content: Form(
          key: _formKey,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Align(
                  alignment: Alignment.centerRight,
                  child: Text(
                    "أدخل كلمة المرور الحالية ثم كلمة المرور الجديدة.",
                    style: TextStyle(
                      color: subTextColor,
                      height: 1.5,
                      fontSize: 13,
                    ),
                  ),
                ),
                const SizedBox(height: 18),
                TextFormField(
                  controller: _oldPasswordController,
                  obscureText: _obscureOld,
                  enableSuggestions: false,
                  autocorrect: false,
                  style: TextStyle(
                    color: textColor,
                    fontSize: 13,
                  ),
                  decoration: _fieldDecoration(
                    label: "كلمة المرور القديمة",
                    labelFontSize: 12,
                    icon: Icons.lock_outline_rounded,
                    obscure: _obscureOld,
                    fieldFill: fieldFill,
                    subTextColor: subTextColor,
                    goldColor: goldColor,
                    borderColor: borderColor,
                    toggle: () {
                      setState(() {
                        _obscureOld = !_obscureOld;
                      });
                    },
                  ),
                  validator: (value) {
                    if (value == null || value.isEmpty) {
                      return "يرجى إدخال كلمة المرور القديمة";
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 14),
                TextFormField(
                  controller: _newPasswordController,
                  obscureText: _obscureNew,
                  enableSuggestions: false,
                  autocorrect: false,
                  style: TextStyle(
                    color: textColor,
                    fontSize: 13,
                  ),
                  decoration: _fieldDecoration(
                    label: "كلمة المرور الجديدة",
                    labelFontSize: 12,
                    icon: Icons.password_rounded,
                    obscure: _obscureNew,
                    fieldFill: fieldFill,
                    subTextColor: subTextColor,
                    goldColor: goldColor,
                    borderColor: borderColor,
                    toggle: () {
                      setState(() {
                        _obscureNew = !_obscureNew;
                      });
                    },
                  ),
                  validator: (value) {
                    if (value == null || value.isEmpty) {
                      return "يرجى إدخال كلمة المرور الجديدة";
                    }

                    if (value.length < 6) {
                      return "يجب أن تكون 6 أحرف على الأقل";
                    }

                    if (value == _oldPasswordController.text) {
                      return "اختر كلمة مرور مختلفة عن القديمة";
                    }

                    return null;
                  },
                ),
                const SizedBox(height: 14),
                TextFormField(
                  controller: _confirmPasswordController,
                  obscureText: _obscureConfirm,
                  enableSuggestions: false,
                  autocorrect: false,
                  style: TextStyle(
                    color: textColor,
                    fontSize: 13,
                  ),
                  decoration: _fieldDecoration(
                    label: "تأكيد كلمة المرور الجديدة",
                    labelFontSize: 12,
                    icon: Icons.verified_user_outlined,
                    obscure: _obscureConfirm,
                    fieldFill: fieldFill,
                    subTextColor: subTextColor,
                    goldColor: goldColor,
                    borderColor: borderColor,
                    toggle: () {
                      setState(() {
                        _obscureConfirm = !_obscureConfirm;
                      });
                    },
                  ),
                  validator: (value) {
                    if (value == null || value.isEmpty) {
                      return "يرجى تأكيد كلمة المرور الجديدة";
                    }

                    if (value != _newPasswordController.text) {
                      return "كلمتا المرور غير متطابقتين";
                    }

                    return null;
                  },
                  onFieldSubmitted: (_) => _submit(),
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed:
                _submitting ? null : () => Navigator.of(context).pop(false),
            child: Text(
              "إلغاء",
              style: TextStyle(color: subTextColor),
            ),
          ),
          ElevatedButton.icon(
            onPressed: _submitting ? null : _submit,
            style: ElevatedButton.styleFrom(
              backgroundColor: goldColor,
              foregroundColor: Colors.black,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            icon: _submitting
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.black,
                    ),
                  )
                : const Icon(Icons.check_rounded),
            label: Text(
              _submitting ? "جاري الحفظ..." : "حفظ كلمة المرور",
              style: const TextStyle(
                fontWeight: FontWeight.bold,
                fontSize: 13,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
