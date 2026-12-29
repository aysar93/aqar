import 'moderation/user_blocks.dart';
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:provider/provider.dart';
import 'analytics/services/app_activity_service.dart';
import 'providers/app_settings_provider.dart';
import 'providers/user_provider.dart';
import 'services/deep_link_service.dart';
import 'reels/services/reel_service.dart';
import 'main.dart' show AqarApp;

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  
  const stagingProject = String.fromEnvironment('STAGING_PROJECT_ID');
  const mediaBucket = String.fromEnvironment('MEDIA_STORAGE_BUCKET');
  const apiKey = String.fromEnvironment('STAGING_API_KEY');
  const appId = String.fromEnvironment('STAGING_APP_ID');
  const sender = String.fromEnvironment('STAGING_SENDER_ID');

  // Strict Fail-Closed Check
  if (stagingProject != 'aqar-bookings-test-20261009' ||
      sender != '463930605039' ||
      apiKey.isEmpty ||
      appId.isEmpty) {
    throw StateError(
      'FATAL: Unauthorized staging project configuration! Must attach strictly to aqar-bookings-test-20261009.',
    );
  }

  FirebaseApp app;
  try {
    app = await Firebase.initializeApp(
      options: FirebaseOptions(
        apiKey: apiKey,
        appId: appId,
        messagingSenderId: sender,
        projectId: stagingProject,
        storageBucket: mediaBucket.isNotEmpty ? mediaBucket : 'aqar-bookings-test-20261009.firebasestorage.app',
      ),
    );
  } on FirebaseException catch (e) {
    if (e.code == 'duplicate-app') {
      app = Firebase.app();
    } else {
      rethrow;
    }
  }

  // Double-verify loaded options
  if (app.options.projectId != 'aqar-bookings-test-20261009' ||
      app.options.messagingSenderId != '463930605039') {
    throw StateError(
      'FATAL: Firebase [DEFAULT] app attached to ${app.options.projectId} which is NOT aqar-bookings-test-20261009! Aborting.',
    );
  }

  const stagingReelsApiBaseUrl = String.fromEnvironment(
    'REELS_API_BASE_URL',
    defaultValue: 'https://aqar-reels-staging-api.aysar-aliraqe.workers.dev',
  );
  ReelService.configureStagingEnvironment(
    apiBaseUrl: stagingReelsApiBaseUrl,
    projectId: app.options.projectId,
  );

  if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
    await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    SystemChrome.setSystemUIOverlayStyle(
      const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.light,
        systemNavigationBarColor: Colors.transparent,
        systemNavigationBarDividerColor: Colors.transparent,
        systemNavigationBarIconBrightness: Brightness.light,
        systemNavigationBarContrastEnforced: false,
      ),
    );
  }

  // Clear anonymous sessions from older versions; retain authenticated users
  final currentUser = FirebaseAuth.instance.currentUser;
  if (currentUser?.isAnonymous ?? false) {
    await FirebaseAuth.instance.signOut();
  }

  UserBlocks.instance.initialize();
  
  runApp(
    MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => AppSettingsProvider()..loadSettings()),
        ChangeNotifierProvider(create: (_) => UserProvider()),
      ],
      child: const AqarApp(),
    ),
  );

  unawaited(AppActivityService.instance.initialize());
  
  // Safe background initialization (No production FCM/OneSignal attachment)
  try {
    DeepLinkService.initialize();
  } catch (e) {
    debugPrint('DeepLinkService staging initialization: $e');
  }
}
