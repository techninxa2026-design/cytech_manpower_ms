import 'package:flutter/material.dart';
import 'package:get/get.dart';

import 'core/app_store.dart';
import 'core/production_app_store.dart';
import 'core/workforce_controller.dart';
import 'core/cytech_theme.dart';
import 'core/push_notification_service.dart';
import 'screens/entry_flow.dart';
import 'screens/main_shell.dart';
import 'screens/system_notifications.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final store = ProductionAppStore();
  await store.initialize();
  runApp(MyApp(store: store));
}

/// One GetX controller for the app lifecycle, disposed with the app widget.
/// The existing AppStore stays the source of truth for the real REST API.
class MyApp extends StatefulWidget {
  const MyApp({super.key, required this.store});
  final AppStore store;
  @override
  State<MyApp> createState() => _MyAppState();
}

class _MyAppState extends State<MyApp> {
  late final WorkforceController controller;

  @override
  void initState() {
    super.initState();
    // Widget tests may replace the whole app with another AppStore.
    if (Get.isRegistered<WorkforceController>()) {
      Get.delete<WorkforceController>(force: true);
    }
    controller = Get.put(WorkforceController(widget.store), permanent: true);
    PushNotificationService.instance.setInboxTapHandler((notificationId) {
      if (!widget.store.signedIn) return;
      Get.to<void>(() => Scaffold(
        appBar: AppBar(title: const Text('Notifications')),
        body: SafeArea(child: SystemNotificationsCenter(
          store: widget.store,initialNotificationId:notificationId)),
      ), routeName: '/push-notifications');
    });
  }

  @override
  void dispose() {
    if (Get.isRegistered<WorkforceController>() &&
        identical(Get.find<WorkforceController>(), controller)) {
      Get.delete<WorkforceController>(force: true);
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => GetMaterialApp(
    debugShowCheckedModeBanner: false,
    title: 'Cytech Manpower',
    theme: cytechTheme(),
    home: Obx(() {
      // Rebuild the root only for login/logout; each role screen observes
      // reactive data revisions independently through GetX.
      return controller.signedIn.value
          ? MainShell(store: widget.store, controller: controller)
          : EntryFlow(store: widget.store);
    }),
  );
}
