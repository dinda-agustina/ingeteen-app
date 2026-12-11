import 'package:flutter/material.dart';
import 'package:flutter_native_splash/flutter_native_splash.dart';
import 'package:provider/provider.dart';

import 'core/notifications/notification_tap_router.dart';
import 'core/routes/app_routes.dart';
import 'core/theme/app_theme.dart';
import 'providers/auth_provider.dart';
import 'providers/label_provider.dart';
import 'providers/task_provider.dart';
import 'services/notification_service.dart';
import 'services/reminder_coordinator.dart';

Future<void> main() async {
  final widgetsBinding = WidgetsFlutterBinding.ensureInitialized();

  // Tahan native splash sampai pemeriksaan sesi selesai di SplashScreen.
  FlutterNativeSplash.preserve(widgetsBinding: widgetsBinding);

  // Inisialisasi notifikasi tidak meminta izin Android secara otomatis.
  final notificationService = NotificationService();

  try {
    final initialized = await notificationService.initialize(
      onNotificationTap: NotificationTapRouter.handleNotificationTap,
    );

    if (!initialized) {
      debugPrint('NotificationService belum berhasil diinisialisasi.');
    }

    final launchInfo =
        await notificationService.getNotificationAppLaunchDetails();
    NotificationTapRouter.captureColdStartLaunch(launchInfo);
  } catch (error, stackTrace) {
    // Kegagalan notifikasi tidak boleh menghentikan startup aplikasi.
    debugPrint('Inisialisasi notifikasi saat startup gagal: $error');
    debugPrintStack(stackTrace: stackTrace);
  }

  runApp(IngeTeenApp(notificationService: notificationService));
}

class IngeTeenApp extends StatelessWidget {
  final NotificationService? notificationService;

  const IngeTeenApp({
    super.key,
    this.notificationService,
  });

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        Provider<NotificationService>(
          create: (_) => notificationService ?? NotificationService(),
        ),
        ChangeNotifierProvider<ReminderCoordinator>(
          create: (context) => ReminderCoordinator(
            notificationService: context.read<NotificationService>(),
          ),
        ),
        ChangeNotifierProvider<AuthProvider>(
          create: (context) => AuthProvider(
            reminderCoordinator: context.read<ReminderCoordinator>(),
          ),
        ),
        ChangeNotifierProvider<TaskProvider>(
          create: (context) => TaskProvider(
            reminderCoordinator: context.read<ReminderCoordinator>(),
          ),
        ),
        ChangeNotifierProvider<LabelProvider>(
          create: (_) => LabelProvider(),
        ),
      ],
      child: MaterialApp(
        navigatorKey: NotificationTapRouter.navigatorKey,
        title: 'IngeTeen',
        debugShowCheckedModeBanner: false,
        theme: AppTheme.light,
        initialRoute: AppRoutes.splash,
        routes: AppRoutes.routes,
      ),
    );
  }
}
