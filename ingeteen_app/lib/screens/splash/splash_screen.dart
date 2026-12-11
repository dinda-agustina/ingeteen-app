import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_native_splash/flutter_native_splash.dart';
import 'package:provider/provider.dart';

import '../../core/notifications/notification_tap_router.dart';
import '../../core/routes/app_routes.dart';
import '../../providers/auth_provider.dart';

class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen> {
  @override
  void initState() {
    super.initState();
    _initializeApp();
  }

  Future<void> _initializeApp() async {
    final authProvider = context.read<AuthProvider>();

    try {
      await authProvider.checkAuth();
    } catch (error, stackTrace) {
      debugPrint('Pemeriksaan autentikasi saat startup gagal: $error');
      debugPrintStack(stackTrace: stackTrace);
    }

    if (!mounted) {
      FlutterNativeSplash.remove();
      return;
    }

    final isLoggedIn = authProvider.isLoggedIn;

    if (isLoggedIn) {
      Navigator.pushReplacementNamed(context, AppRoutes.home);

      // Lepas native splash setelah frame halaman tujuan siap.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        FlutterNativeSplash.remove();
        // Router akan memuat ulang task dan memverifikasi kepemilikan user.
        unawaited(NotificationTapRouter.processPendingTap());
      });
    } else {
      NotificationTapRouter.clearPendingTap();
      Navigator.pushReplacementNamed(context, AppRoutes.login);

      WidgetsBinding.instance.addPostFrameCallback((_) {
        FlutterNativeSplash.remove();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    // Tampilan Flutter splash sengaja dihilangkan.
    // Selama autentikasi berjalan, native splash tetap terlihat.
    return const SizedBox.shrink();
  }
}
