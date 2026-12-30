import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'bookings/booking_screen.dart';
import 'bookings/admin/booking_admin_dashboard_screen.dart';
import 'bookings/booking_management.dart';
import 'screens/admin/admin_dashboard.dart';
import 'screens/main_shell.dart';
import 'screens/settings_screen.dart';
import 'providers/app_settings_provider.dart';
import 'providers/user_provider.dart';
import 'package:provider/provider.dart';
import 'theme/app_theme.dart';
import 'services/deep_link_service.dart';
import 'services/notification_navigation_service.dart';
import 'moderation/user_blocks.dart';
import 'representatives/services/referral_context_service.dart';
import 'reels/services/reel_service.dart';

const bookingStagingProject = 'aqar-bookings-test-20261009';
const stagingReelsApiBaseUrl = String.fromEnvironment(
  'REELS_API_BASE_URL',
  defaultValue: 'https://aqar-reels-staging-api.aysar-aliraqe.workers.dev',
);
String _decodeEnv(String raw, String b64) {
  if (b64.isNotEmpty) {
    try {
      return utf8.decode(base64.decode(b64));
    } catch (_) {}
  }
  return raw;
}

final uatAdminPw = _decodeEnv(
  const String.fromEnvironment('UAT_ADMIN_PW'),
  const String.fromEnvironment('UAT_ADMIN_PW_B64'),
);
final uatCustomerPw = _decodeEnv(
  const String.fromEnvironment('UAT_CUSTOMER_PW'),
  const String.fromEnvironment('UAT_CUSTOMER_PW_B64'),
);
final uatOwnerPw = _decodeEnv(
  const String.fromEnvironment('UAT_OWNER_PW'),
  const String.fromEnvironment('UAT_OWNER_PW_B64'),
);
final uatReviewerPw = _decodeEnv(
  const String.fromEnvironment('UAT_REVIEWER_PW'),
  const String.fromEnvironment('UAT_REVIEWER_PW_B64'),
);
bool bookingStagingAllowed(String? flavor, String project) {
  if (project != bookingStagingProject) return false;
  const envFlavor = String.fromEnvironment('BOOKINGS_APP_FLAVOR');
  final effective = flavor ?? (envFlavor.isNotEmpty ? envFlavor : null);
  return effective == 'bookingsStaging';
}

Future<void> endBookingStagingSession({
  required Future<void> Function() detachNotifications,
  required Future<void> Function() signOut,
}) async {
  try {
    await detachNotifications().timeout(const Duration(seconds: 3));
  } catch (_) {
    // Notification cleanup must not prevent local logout while offline.
  } finally {
    await signOut();
  }
}

final _stagingNavigator = NotificationNavigationService.navigatorKey;
RemoteMessage? _pendingNotification;
bool _stagingSessionReady = false;
String? _lastNotificationKey;
DateTime? _lastNotificationHandledAt;
StreamSubscription<RemoteMessage>? _openedAppSub;
StreamSubscription<RemoteMessage>? _foregroundSub;

String? _extractBookingId(Map<String, dynamic>? data) {
  if (data == null) return null;
  final raw = data['bookingId'] ?? data['id'];
  if (raw == null) return null;
  final idStr = raw.toString().trim();
  if (idStr.isEmpty || idStr.contains('/') || idStr.length > 200) return null;
  if (!RegExp(r'^[A-Za-z0-9_-]+$').hasMatch(idStr)) return null;
  return idStr;
}

Future<void> _openNotification(RemoteMessage message) async {
  final msgType = (message.data['type'] ?? '').toString().trim();
  if (msgType.startsWith('rp_')) {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null ||
        !_stagingSessionReady ||
        _stagingNavigator.currentState == null) {
      _pendingNotification = message;
      return;
    }
    await NotificationNavigationService.handlePushNotification(
      Map<String, dynamic>.from(message.data),
    );
    return;
  }

  final bookingId = _extractBookingId(message.data);
  if (bookingId == null) {
    final context = _stagingNavigator.currentContext;
    if (context != null && context.mounted) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        const SnackBar(content: Text('بيانات إشعار الحجز غير صالحة')),
      );
    }
    return;
  }

  final key = '${message.messageId ?? ''}:$bookingId';
  final now = DateTime.now();
  if (_lastNotificationKey == key &&
      _lastNotificationHandledAt != null &&
      now.difference(_lastNotificationHandledAt!) <
          const Duration(milliseconds: 2000)) {
    return;
  }
  _lastNotificationKey = key;
  _lastNotificationHandledAt = now;

  final user = FirebaseAuth.instance.currentUser;
  if (user == null ||
      !_stagingSessionReady ||
      _stagingNavigator.currentState == null) {
    _pendingNotification = message;
    final context = _stagingNavigator.currentContext;
    if (context != null && context.mounted && user == null) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        const SnackBar(
            content:
                Text('يرجى تسجيل الدخول أولاً للوصول إلى تفاصيل الحجز.')),
      );
    }
    return;
  }

  try {
    final snap =
        await FirebaseFirestore.instance.doc('bookings/$bookingId').get();
    if (!snap.exists) {
      final context = _stagingNavigator.currentContext;
      if (context != null && context.mounted) {
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          const SnackBar(content: Text('الحجز المطلوب لم يعد متاحاً أو تم حذفه.')),
        );
      }
      return;
    }
    final b = snap.data();
    final uid = user.uid;
    final isOwner = b?['ownerId'] == uid;
    final isCustomer = b?['customerId'] == uid;
    final userDoc =
        await FirebaseFirestore.instance.doc('users/$uid').get();
    final isAdmin = userDoc.data()?['isAdmin'] == true;
    final canReview = userDoc.data()?['canReviewBookingPayments'] == true;
    if (!isOwner && !isCustomer && !isAdmin && !canReview) {
      final context = _stagingNavigator.currentContext;
      if (context != null && context.mounted) {
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          const SnackBar(content: Text('لا تملك صلاحية عرض هذا الحجز.')),
        );
      }
      return;
    }
  } catch (_) {}

  if (_stagingNavigator.currentState != null) {
    _stagingNavigator.currentState!.push(MaterialPageRoute(
        builder: (_) => BookingDetailsScreen(bookingId: bookingId)));
  }
}

void _handleForegroundMessage(RemoteMessage message) {
  final title = message.notification?.title ??
      message.data['title']?.toString() ??
      'إشعار جديد';
  final body =
      message.notification?.body ?? message.data['body']?.toString() ?? '';
  final bookingId = _extractBookingId(message.data);
  final isRp = (message.data['type'] ?? '').toString().trim().startsWith('rp_');
  final context = _stagingNavigator.currentContext;
  if (context == null || !context.mounted) return;

  ScaffoldMessenger.maybeOf(context)?.showSnackBar(
    SnackBar(
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title,
              style: const TextStyle(
                  fontWeight: FontWeight.bold, fontFamily: 'Cairo')),
          if (body.isNotEmpty)
            Text(body,
                style: const TextStyle(fontSize: 12, fontFamily: 'Cairo')),
        ],
      ),
      action: (bookingId != null || isRp)
          ? SnackBarAction(
              label: isRp ? 'عرض' : 'عرض الحجز',
              textColor: const Color(0xFFC5A16B),
              onPressed: () => _openNotification(message),
            )
          : null,
      duration: const Duration(seconds: 5),
      behavior: SnackBarBehavior.floating,
    ),
  );
}

Future<void> main() => runBookingStaging();

Future<void> runBookingStaging({FirebaseOptions? options}) async {
  WidgetsFlutterBinding.ensureInitialized();
  if (!bookingStagingAllowed(appFlavor, bookingStagingProject)) {
    throw StateError('Dedicated staging flavor required');
  }
  if (options != null && options.projectId != bookingStagingProject) {
    throw StateError('Staging options must identify the Staging project');
  }
  final app = await Firebase.initializeApp(options: options);
  if (!bookingStagingAllowed(appFlavor, app.options.projectId)) {
    await app.delete();
    throw StateError('Staging cannot connect to any other Firebase project');
  }
  ReelService.configureStagingEnvironment(
    apiBaseUrl: stagingReelsApiBaseUrl,
    projectId: app.options.projectId,
  );
  _openedAppSub?.cancel();
  _openedAppSub =
      FirebaseMessaging.onMessageOpenedApp.listen(_openNotification);
  _foregroundSub?.cancel();
  _foregroundSub =
      FirebaseMessaging.onMessage.listen(_handleForegroundMessage);
  DeepLinkService.initialize();
  UserBlocks.instance.initialize();
  FirebaseMessaging.instance.getInitialMessage().then((message) {
    if (message != null) {
      if (_stagingSessionReady && FirebaseAuth.instance.currentUser != null) {
        _openNotification(message);
      } else {
        _pendingNotification = message;
      }
    }
  }).catchError((_) {});
  runApp(MultiProvider(
      providers: [
        ChangeNotifierProvider(
            create: (_) => AppSettingsProvider()..loadSettings()),
        ChangeNotifierProvider(create: (_) => UserProvider()),
      ],
      child: Consumer<AppSettingsProvider>(
        builder: (context, settings, _) => MaterialApp(
            navigatorKey: _stagingNavigator,
            locale: const Locale('ar'),
            supportedLocales: const [Locale('ar'), Locale('en')],
            localizationsDelegates: GlobalMaterialLocalizations.delegates,
            theme: AppTheme.lightTheme,
            darkTheme: AppTheme.darkTheme,
            themeMode: settings.themeMode,
            debugShowCheckedModeBanner: false,
            builder: (context, child) => Listener(
                behavior: HitTestBehavior.translucent,
                onPointerDown: (event) {
                  final currentFocus = FocusManager.instance.primaryFocus;
                  if (currentFocus == null) return;
                  final focusContext = currentFocus.context;
                  if (focusContext != null) {
                    final renderObject = focusContext.findRenderObject();
                    if (renderObject is RenderBox && renderObject.hasSize) {
                      final topLeft = renderObject.localToGlobal(Offset.zero);
                      final rect = topLeft & renderObject.size;
                      if (rect.contains(event.position)) return;
                    }
                  }
                  currentFocus.unfocus();
                },
                child: Directionality(
                    textDirection: TextDirection.rtl,
                    child: Column(children: [
                      const Material(
                          color: Colors.amber,
                          child: SafeArea(
                              bottom: false,
                              child: Padding(
                                  padding: EdgeInsets.all(8),
                                  child: Text(
                                      'STAGING — اختبار فقط — لا تحوّل أموالًا',
                                      style: TextStyle(color: Colors.black))))),
                      Expanded(child: BlockScope(child: child!))
                    ]))),
            home: const _StagingLogin()),
      )));
}

class _StagingLogin extends StatefulWidget {
  const _StagingLogin();
  @override
  State<_StagingLogin> createState() => _LoginState();
}

class _LoginState extends State<_StagingLogin> {
  final email = TextEditingController(), password = TextEditingController();
  bool busy = false;
  String? error;
  StreamSubscription<String>? tokenUpdates;
  String _currentRole = 'admin';

  Future<void> _selectRole(String role) async {
    try {
      await FirebaseAuth.instance.signOut();
    } catch (_) {}
    if (!mounted) return;
    setState(() {
      _currentRole = role;
      error = null;
      if (role == 'admin') {
        email.text = 'staging.admin.20261010@test.invalid';
        if (uatAdminPw.isNotEmpty) password.text = uatAdminPw;
      } else if (role == 'customer') {
        email.text = 'customer.uat.test2026@test.invalid';
        if (uatCustomerPw.isNotEmpty) password.text = uatCustomerPw;
      } else if (role == 'owner') {
        email.text = 'owner.uat.test2026@test.invalid';
        if (uatOwnerPw.isNotEmpty) password.text = uatOwnerPw;
      } else if (role == 'reviewer') {
        email.text = 'staging.reviewer.20261010@test.invalid';
        if (uatReviewerPw.isNotEmpty) password.text = uatReviewerPw;
      }
    });
  }

  @override
  void initState() {
    super.initState();
    final existing = FirebaseAuth.instance.currentUser;
    if (existing?.email != null && existing!.email!.isNotEmpty) {
      email.text = existing.email!;
    } else {
      email.text = 'staging.admin.20261010@test.invalid';
      if (uatAdminPw.isNotEmpty) password.text = uatAdminPw;
    }
    _restoreSession();
  }

  Future<void> _restoreSession() async {
    await FirebaseAuth.instance.authStateChanges().first;
    if (!mounted) return;
    setState(() => busy = false);
    if (_pendingNotification != null &&
        FirebaseAuth.instance.currentUser != null) {
      _enterBookings(restore: true);
    }
  }

  Future<void> _enterBookings({bool restore = false}) async {
    setState(() {
      busy = true;
      error = null;
    });
    bool opened = false;
    bool inactive = false;
    try {
      if (FirebaseAuth.instance.currentUser == null ||
          FirebaseAuth.instance.currentUser!.email?.toLowerCase() !=
              email.text.trim().toLowerCase()) {
        await FirebaseAuth.instance.signOut();
        await FirebaseAuth.instance.signInWithEmailAndPassword(
            email: email.text.trim(), password: password.text);
      } else {
        // Validate the persisted session before showing protected screens.
        await FirebaseAuth.instance.currentUser!.getIdToken(true);
      }
      final uid = FirebaseAuth.instance.currentUser!.uid;
      final user = await FirebaseFirestore.instance
          .doc('users/$uid')
          .get(const GetOptions(source: Source.server));
      inactive = !user.exists || user.data()?['isBlocked'] == true;
      if (inactive) throw StateError('Inactive test account');
      try {
        await FirebaseMessaging.instance.requestPermission();
        final token = await FirebaseMessaging.instance.getToken();
        if (token != null) {
          await FirebaseFirestore.instance
              .doc('users/$uid')
              .update({'fcmToken': token});
        }
        tokenUpdates =
            FirebaseMessaging.instance.onTokenRefresh.listen((token) {
          FirebaseFirestore.instance
              .doc('users/$uid')
              .update({'fcmToken': token}).catchError((_) {});
        });
      } catch (_) {}
      if (!mounted) return;
      opened = true;
      _stagingSessionReady = true;
      final navigation = Navigator.push(context,
          MaterialPageRoute(builder: (_) => const BookingScreen(admin: false)));
      final notification = _pendingNotification;
      _pendingNotification = null;
      if (notification != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (FirebaseAuth.instance.currentUser != null) {
            _openNotification(notification);
          }
        });
      }
      await navigation;
    } catch (e, st) {
      debugPrint('STAGING_LOGIN_ERROR: $e\n$st');
      if (e is FirebaseAuthException &&
          const {
            'user-disabled',
            'user-not-found',
            'user-token-expired',
            'invalid-user-token'
          }.contains(e.code)) {
        inactive = true;
      }
      if (mounted) {
        setState(() => error = 'تعذر الدخول: $e');
      }
    } finally {
      _stagingSessionReady = false;
      await tokenUpdates?.cancel();
      tokenUpdates = null;
      // Returning from bookings remains an explicit end of this staging session.
      // Transient restore failures must not delete a valid persisted session.
      if (opened || inactive || !restore) {
        final uid = FirebaseAuth.instance.currentUser?.uid;
        await endBookingStagingSession(
          detachNotifications: () async {
            if (uid == null) return;
            await FirebaseFirestore.instance
                .doc('users/$uid')
                .update({'fcmToken': FieldValue.delete()});
          },
          signOut: () => FirebaseAuth.instance.signOut(),
        );
      }
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _enterBookingAdminDashboard() async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      if (FirebaseAuth.instance.currentUser == null ||
          FirebaseAuth.instance.currentUser!.email?.toLowerCase() !=
              email.text.trim().toLowerCase()) {
        await FirebaseAuth.instance.signOut();
        await FirebaseAuth.instance.signInWithEmailAndPassword(
            email: email.text.trim(), password: password.text);
      } else {
        await FirebaseAuth.instance.currentUser!.getIdToken(true);
      }
      if (!mounted) return;
      await Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => const BookingAdminDashboardScreen()),
      );
    } catch (e) {
      if (mounted) {
        setState(() => error = 'تعذر الدخول للوحة الإدارة: $e');
      }
    } finally {
      await FirebaseAuth.instance.signOut();
      if (mounted) setState(() => busy = false);
    }
  }

  Future<bool> _ensureSignedIn({bool requireAdmin = false}) async {
    final targetEmail = email.text.trim();
    final current = FirebaseAuth.instance.currentUser;
    if (current == null ||
        (targetEmail.isNotEmpty &&
            current.email?.toLowerCase() != targetEmail.toLowerCase())) {
      if (targetEmail.isEmpty || password.text.isEmpty) {
        if (mounted) {
          setState(() => error = 'يرجى إدخال البريد الإلكتروني وكلمة المرور');
        }
        return false;
      }
      await FirebaseAuth.instance.signOut();
      await FirebaseAuth.instance.signInWithEmailAndPassword(
        email: targetEmail,
        password: password.text,
      );
    } else {
      await current.getIdToken(true);
    }
    final uid = FirebaseAuth.instance.currentUser!.uid;
    final snap = await FirebaseFirestore.instance
        .doc('users/$uid')
        .get(const GetOptions(source: Source.server));
    final inactive = !snap.exists || snap.data()?['isBlocked'] == true;
    if (inactive) throw StateError('Inactive test account');
    if (requireAdmin && snap.data()?['isAdmin'] != true) {
      throw StateError('يتطلب صلاحية مشرف (Admin)');
    }
    if (!mounted) return false;
    await context.read<UserProvider>().loadUser();
    return mounted;
  }

  Future<void> _enterAuthenticatedScreen(
    WidgetBuilder builder, {
    bool requireAdmin = false,
    bool allowGuest = false,
  }) async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      if (!allowGuest ||
          FirebaseAuth.instance.currentUser != null ||
          password.text.isNotEmpty) {
        final ok = await _ensureSignedIn(requireAdmin: requireAdmin);
        if (!ok) return;
      }
      if (!mounted) return;
      _stagingSessionReady = true;
      final navigation =
          Navigator.push(context, MaterialPageRoute(builder: builder));
      final notification = _pendingNotification;
      _pendingNotification = null;
      if (notification != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (FirebaseAuth.instance.currentUser != null) {
            _openNotification(notification);
          }
        });
      }
      await navigation;
    } catch (e) {
      if (mounted) {
        setState(() => error = 'تعذر الدخول: $e');
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _enterLedger() =>
      _enterAuthenticatedScreen((_) => const BookingLedgerScreen(),
          requireAdmin: true);

  Future<void> _enterAdminDashboard() =>
      _enterAuthenticatedScreen((_) => const AdminDashboard(),
          requireAdmin: true);

  Future<void> _enterUnifiedApp() =>
      _enterAuthenticatedScreen((_) => const MainShell(), allowGuest: true);

  Future<void> _enterSettings() =>
      _enterAuthenticatedScreen((_) => const SettingsScreen(),
          allowGuest: true);

  @override
  void dispose() {
    tokenUpdates?.cancel();
    email.dispose();
    password.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
      appBar: AppBar(title: const Text('حساب اختبار staging')),
      body: ListView(padding: const EdgeInsets.all(24), children: [
        const ReferralAttributionBanner(),
        const Text(
            'يتطلب تشغيل خدمات مشروع الاختبار المنفصل وتوفير حساب اختبار من الإدارة. حسابات المحاكيات المحلية لا تعمل هنا.'),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          children: [
            ChoiceChip(
              label: const Text('مشرف (Admin)'),
              selected: _currentRole == 'admin',
              onSelected: (_) => _selectRole('admin'),
            ),
            ChoiceChip(
              label: const Text('مالك (Owner)'),
              selected: _currentRole == 'owner',
              onSelected: (_) => _selectRole('owner'),
            ),
            ChoiceChip(
              label: const Text('زبون (Customer)'),
              selected: _currentRole == 'customer',
              onSelected: (_) => _selectRole('customer'),
            ),
            ChoiceChip(
              label: const Text('مراجع مالي (Reviewer)'),
              selected: _currentRole == 'reviewer',
              onSelected: (_) => _selectRole('reviewer'),
            ),
          ],
        ),
        const SizedBox(height: 12),
        TextField(
            controller: email,
            keyboardType: TextInputType.emailAddress,
            textDirection: TextDirection.ltr,
            decoration: const InputDecoration(labelText: 'البريد الإلكتروني')),
        TextField(
            controller: password,
            obscureText: true,
            decoration: const InputDecoration(labelText: 'كلمة المرور')),
        if (error != null) Text(error!),
        const SizedBox(height: 16),
        FilledButton(
            onPressed: busy ? null : () => _enterBookings(),
            child: Text(busy
                ? 'جاري الدخول...'
                : 'دخول لتطبيق الحجوزات (واجهة المستخدم)')),
        const SizedBox(height: 12),
        OutlinedButton.icon(
          icon: const Icon(Icons.home_work_outlined),
          label:
              const Text('دخول التطبيق الرئيسي الموحد (الشريط السفلي 5 أزرار)'),
          onPressed: busy ? null : () => _enterUnifiedApp(),
        ),
        const SizedBox(height: 12),
        OutlinedButton.icon(
          icon: const Icon(Icons.palette_outlined),
          label: const Text('إعدادات المظهر والثيم (Settings Screen)'),
          onPressed: busy ? null : () => _enterSettings(),
        ),
        const SizedBox(height: 12),
        OutlinedButton.icon(
          icon: const Icon(Icons.dashboard_customize_outlined),
          label: const Text('لوحة إدارة الحجوزات (9 تبويبات)'),
          onPressed: busy ? null : () => _enterBookingAdminDashboard(),
        ),
        const SizedBox(height: 12),
        OutlinedButton.icon(
          icon: const Icon(Icons.account_balance_wallet_outlined),
          label: const Text('المراجعة المالية (دفتر الأستاذ)'),
          onPressed: busy ? null : () => _enterLedger(),
        ),
        const SizedBox(height: 12),
        OutlinedButton.icon(
          icon: const Icon(Icons.admin_panel_settings_outlined),
          label: const Text('لوحة الإدارة العامة (Admin Dashboard)'),
          onPressed: busy ? null : () => _enterAdminDashboard(),
        ),
        if (!busy && FirebaseAuth.instance.currentUser != null)
          TextButton(
              onPressed: _restoreSession,
              child: const Text('إعادة محاولة استعادة الجلسة'))
      ]));
}
