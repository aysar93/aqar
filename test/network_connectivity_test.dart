import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'package:aqar/services/network_connectivity_service.dart';
import 'package:aqar/widgets/connectivity_banner_overlay.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const offlineMsg =
      'لا يوجد اتصال بالإنترنت — بعض الخدمات قد لا تعمل حالياً';
  const onlineMsg = 'تمت استعادة الاتصال بالإنترنت';

  Widget buildApp(NetworkConnectivityService service) {
    return ChangeNotifierProvider<NetworkConnectivityService>.value(
      value: service,
      child: MaterialApp(
        builder: (context, child) => Directionality(
          textDirection: TextDirection.rtl,
          child: ConnectivityBannerOverlay(child: child!),
        ),
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: ElevatedButton(
                onPressed: () {
                  Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => Scaffold(
                        appBar: AppBar(title: const Text('صفحة ثانية')),
                        body: const Center(child: Text('محتوى محلي')),
                      ),
                    ),
                  );
                },
                child: const Text('فتح صفحة جديدة'),
              ),
            ),
          ),
        ),
      ),
    );
  }

  testWidgets('1. اتصال متوفر عند تشغيل التطبيق لا يظهر أي تنبيه أو إشعار عودة',
      (tester) async {
    final service = NetworkConnectivityService(
      probe: () async => true,
      autoStart: false,
      debounceDuration: Duration.zero,
    );
    addTearDown(service.dispose);

    await service.checkNow();
    await tester.pumpWidget(buildApp(service));
    await tester.pumpAndSettle();

    expect(service.isOnline, isTrue);
    expect(find.text(offlineMsg), findsNothing);
    expect(find.text(onlineMsg), findsNothing);
  });

  testWidgets('2-5. انقطاع الإنترنت يظهر التنبيه الثابت ثم عودته تظهر الإشعار المؤقت وتخفيه تلقائياً',
      (tester) async {
    bool online = true;
    final service = NetworkConnectivityService(
      probe: () async => online,
      autoStart: false,
      debounceDuration: Duration.zero,
      reconnectedNoticeDuration: const Duration(seconds: 2),
    );
    addTearDown(service.dispose);

    await service.checkNow();
    await tester.pumpWidget(buildApp(service));
    await tester.pumpAndSettle();

    // قطع الاتصال (Wi-Fi / Mobile Data / Wi-Fi بدون إنترنت فعلي)
    online = false;
    await service.checkNow();
    await tester.pumpAndSettle();

    expect(service.isOffline, isTrue);
    expect(find.text(offlineMsg), findsOneWidget);
    expect(find.text(onlineMsg), findsNothing);

    // عودة الاتصال
    online = true;
    await service.checkNow();
    await tester.pumpAndSettle();

    expect(service.isOnline, isTrue);
    expect(find.text(offlineMsg), findsNothing);
    expect(find.text(onlineMsg), findsOneWidget);

    // يختفي الإشعار المؤقت تلقائياً بعد المدة المحددة
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    expect(find.text(onlineMsg), findsNothing);
  });

  testWidgets('6. الشبكة المتذبذبة السريعة تُعالج بالـ Debounce دون تنبيهات مكررة',
      (tester) async {
    final service = NetworkConnectivityService(
      probe: () async => true,
      autoStart: false,
      debounceDuration: const Duration(milliseconds: 800),
    );
    addTearDown(service.dispose);

    await service.checkNow();
    await tester.pumpWidget(buildApp(service));
    await tester.pumpAndSettle();

    // تذبذب سريع: انقطاع ثم عودة قبل انتهاء مهلة debounce
    service.reportStatus(false);
    await tester.pump(const Duration(milliseconds: 300));
    service.reportStatus(true);
    await tester.pump(const Duration(milliseconds: 900));

    expect(service.isOnline, isTrue);
    expect(find.text(offlineMsg), findsNothing);
    expect(find.text(onlineMsg), findsNothing);
  });

  testWidgets('7-10. التنقل بين الصفحات وفتح صفحة جديدة والرجوع أثناء الانقطاع يحافظ على التنبيه والتفاعل المحلي',
      (tester) async {
    bool online = true;
    final service = NetworkConnectivityService(
      probe: () async => online,
      autoStart: false,
      debounceDuration: Duration.zero,
    );
    addTearDown(service.dispose);

    await service.checkNow();
    await tester.pumpWidget(buildApp(service));
    await tester.pumpAndSettle();

    online = false;
    await service.checkNow();
    await tester.pumpAndSettle();
    expect(find.text(offlineMsg), findsOneWidget);

    // فتح صفحة جديدة أثناء الانقطاع (المحتوى المحلي والتنقل يعملان دون تغطية)
    await tester.tap(find.text('فتح صفحة جديدة'));
    await tester.pumpAndSettle();
    expect(find.text('صفحة ثانية'), findsOneWidget);
    expect(find.text('محتوى محلي'), findsOneWidget);
    expect(find.text(offlineMsg), findsOneWidget);

    // الرجوع إلى الصفحة السابقة
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('فتح صفحة جديدة'), findsOneWidget);
    expect(find.text(offlineMsg), findsOneWidget);
  });
}
