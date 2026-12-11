import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/task_model.dart';
import '../../providers/auth_provider.dart';
import '../../providers/task_provider.dart';
import '../../screens/task/task_detail_screen.dart';
import '../../services/notification_service.dart';
import 'reminder_settings.dart';
import '../routes/app_routes.dart';

/// Memvalidasi payload notifikasi dan menavigasikan pengguna ke Task Detail.
///
/// Kelas ini tidak memanggil plugin. Semua interaksi plugin tetap berada di
/// NotificationService, sedangkan router hanya memakai DTO yang disediakan.
abstract final class NotificationTapRouter {
  static final GlobalKey<NavigatorState> navigatorKey =
      GlobalKey<NavigatorState>();

  static NotificationTapInfo? _pendingTap;
  static bool _isProcessing = false;

  /// Callback untuk ketukan notifikasi saat aplikasi sedang berjalan.
  static void handleNotificationTap(NotificationTapInfo info) {
    _pendingTap = info;
    unawaited(processPendingTap());
  }

  /// Menyimpan informasi cold-start yang dibaca melalui
  /// getNotificationAppLaunchDetails() saat main() dijalankan.
  static void captureColdStartLaunch(NotificationLaunchInfo? launchInfo) {
    if (launchInfo == null ||
        !launchInfo.didNotificationLaunchApp ||
        launchInfo.payload == null ||
        launchInfo.payload!.isEmpty) {
      return;
    }

    _pendingTap = NotificationTapInfo(
      id: launchInfo.notificationId,
      payload: launchInfo.payload,
    );
  }

  /// Membuang ketukan tertunda ketika Splash mengarahkan pengguna ke Login.
  static void clearPendingTap() {
    _pendingTap = null;
  }

  /// Dipanggil setelah autentikasi selesai dan Navigator sudah tersedia.
  static Future<void> processPendingTap() async {
    if (_isProcessing) return;

    final info = _pendingTap;
    if (info == null) return;

    final taskId = _readTaskId(info.payload);
    if (taskId == null) {
      // Notifikasi percobaan atau payload yang tidak dikenal tidak membuka task.
      _pendingTap = null;
      return;
    }

    final context = navigatorKey.currentContext;
    final navigator = navigatorKey.currentState;
    if (context == null || navigator == null) return;

    final authProvider = context.read<AuthProvider>();
    // Jika Splash masih memeriksa token, biarkan payload menunggu.
    if (!authProvider.isInitialized) return;

    _pendingTap = null;
    _isProcessing = true;

    try {
      final user = authProvider.user;
      if (!authProvider.isLoggedIn || user == null) {
        if (navigator.mounted) {
          navigator.pushNamedAndRemoveUntil(
            AppRoutes.login,
            (route) => false,
          );
        }
        return;
      }

      final userId = user.id;
      final taskProvider = context.read<TaskProvider>();

      // Ambil ulang data dari API agar task yang sudah dihapus, dipindahkan
      // ke Trash, atau bukan milik akun aktif tidak dibuka dari payload lama.
      await taskProvider.refreshTasks(userId: userId);

      if (!navigator.mounted ||
          !authProvider.isLoggedIn ||
          authProvider.user?.id != userId) {
        return;
      }

      // Jangan memakai daftar task lama apabila refresh API gagal.
      if (taskProvider.errorMessage != null) {
        _goHome(navigator);
        return;
      }

      final TaskModel? task = taskProvider.getTaskById(
        taskId,
        userId: userId,
      );

      if (task == null ||
          task.userId != userId ||
          task.archivedAt != null ||
          task.deletedAt != null) {
        _goHome(navigator);
        return;
      }

      unawaited(
        navigator.push<void>(
          MaterialPageRoute<void>(
            builder: (_) => TaskDetailScreen(task: task),
          ),
        ),
      );
    } catch (error, stackTrace) {
      debugPrint('Gagal membuka Task Detail dari notifikasi: $error');
      debugPrintStack(stackTrace: stackTrace);
      if (navigator.mounted) _goHome(navigator);
    } finally {
      _isProcessing = false;
      // Bila ketukan baru masuk selama refresh API berlangsung, proses setelah
      // operasi pertama selesai.
      if (_pendingTap != null) {
        unawaited(processPendingTap());
      }
    }
  }

  static void _goHome(NavigatorState navigator) {
    navigator.pushNamedAndRemoveUntil(
      AppRoutes.home,
      (route) => false,
    );
  }

  static int? _readTaskId(String? payload) {
    if (payload == null || payload.isEmpty) return null;

    try {
      final decoded = jsonDecode(payload);
      if (decoded is! Map<String, dynamic>) return null;

      final rawTaskId = decoded[ReminderConstants.payloadTaskIdKey];
      final reminderType =
          decoded[ReminderConstants.payloadReminderTypeKey];

      const validReminderTypes = {
        ReminderConstants.payloadTypeD3,
        ReminderConstants.payloadTypeD1,
        ReminderConstants.payloadTypeDueDay,
      };

      if (reminderType is! String ||
          !validReminderTypes.contains(reminderType)) {
        return null;
      }

      if (rawTaskId is int && rawTaskId > 0) return rawTaskId;
      if (rawTaskId is num &&
          rawTaskId > 0 &&
          rawTaskId == rawTaskId.toInt()) {
        return rawTaskId.toInt();
      }

      return null;
    } catch (error, stackTrace) {
      debugPrint('Payload notifikasi tidak valid: $error');
      debugPrintStack(stackTrace: stackTrace);
      return null;
    }
  }
}
