import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/notifications/reminder_settings.dart';

/// Penyimpanan lokal pengaturan notifikasi, terisolasi berdasarkan userId.
///
/// Key yang dipakai:
/// - notif_u{userId}_global
/// - notif_u{userId}_task_{taskId}
///
/// Preferensi tidak pernah dihapus saat logout. Preferensi tugas hanya dihapus
/// ketika tugas benar-benar dihapus melalui Delete Forever.
class NotificationPreferencesService {
  static const String _keyPrefix = 'notif_u';
  static const String _globalKeySuffix = '_global';
  static const String _taskKeySegment = '_task_';

  String _globalKey(int userId) =>
      '$_keyPrefix$userId$_globalKeySuffix';

  String _taskKey(int userId, int taskId) =>
      '$_keyPrefix$userId$_taskKeySegment$taskId';

  Future<GlobalNotificationSettings> loadGlobalSettings(
    int userId,
  ) async {
    try {
      final preferences = await SharedPreferences.getInstance();
      final encoded = preferences.getString(_globalKey(userId));
      if (encoded == null || encoded.isEmpty) {
        return const GlobalNotificationSettings();
      }

      final decoded = jsonDecode(encoded);
      if (decoded is! Map<String, dynamic>) {
        return const GlobalNotificationSettings();
      }

      return GlobalNotificationSettings.fromJson(decoded);
    } catch (error, stackTrace) {
      debugPrint('Gagal membaca pengaturan notifikasi global: $error');
      debugPrintStack(stackTrace: stackTrace);
      return const GlobalNotificationSettings();
    }
  }

  Future<bool> saveGlobalSettings({
    required int userId,
    required GlobalNotificationSettings settings,
  }) async {
    try {
      final preferences = await SharedPreferences.getInstance();
      return await preferences.setString(
        _globalKey(userId),
        jsonEncode(settings.toJson()),
      );
    } catch (error, stackTrace) {
      debugPrint('Gagal menyimpan pengaturan notifikasi global: $error');
      debugPrintStack(stackTrace: stackTrace);
      return false;
    }
  }

  Future<TaskReminderSettings> loadTaskSettings({
    required int userId,
    required int taskId,
  }) async {
    try {
      final preferences = await SharedPreferences.getInstance();
      final encoded = preferences.getString(_taskKey(userId, taskId));
      if (encoded == null || encoded.isEmpty) {
        return const TaskReminderSettings();
      }

      final decoded = jsonDecode(encoded);
      if (decoded is! Map<String, dynamic>) {
        return const TaskReminderSettings();
      }

      return TaskReminderSettings.fromJson(decoded);
    } catch (error, stackTrace) {
      debugPrint(
        'Gagal membaca pengaturan reminder task $taskId: $error',
      );
      debugPrintStack(stackTrace: stackTrace);
      return const TaskReminderSettings();
    }
  }

  Future<Map<int, TaskReminderSettings>> loadTaskSettingsForTasks({
    required int userId,
    required Iterable<int> taskIds,
  }) async {
    final result = <int, TaskReminderSettings>{};

    for (final taskId in taskIds.toSet()) {
      final settings = await loadTaskSettings(
        userId: userId,
        taskId: taskId,
      );
      if (settings.hasOverrides) {
        result[taskId] = settings;
      }
    }

    return Map<int, TaskReminderSettings>.unmodifiable(result);
  }

  Future<bool> saveTaskSettings({
    required int userId,
    required int taskId,
    required TaskReminderSettings settings,
  }) async {
    try {
      final preferences = await SharedPreferences.getInstance();

      // Jika seluruh jenis kembali mengikuti global, hapus key agar storage
      // tidak menyimpan JSON kosong yang tidak lagi diperlukan.
      if (!settings.hasOverrides) {
        return await preferences.remove(_taskKey(userId, taskId));
      }

      return await preferences.setString(
        _taskKey(userId, taskId),
        jsonEncode(settings.toJson()),
      );
    } catch (error, stackTrace) {
      debugPrint(
        'Gagal menyimpan pengaturan reminder task $taskId: $error',
      );
      debugPrintStack(stackTrace: stackTrace);
      return false;
    }
  }

  /// Menghapus override tugas hanya untuk Delete Forever.
  Future<bool> removeTaskSettings({
    required int userId,
    required int taskId,
  }) async {
    try {
      final preferences = await SharedPreferences.getInstance();
      return await preferences.remove(_taskKey(userId, taskId));
    } catch (error, stackTrace) {
      debugPrint(
        'Gagal menghapus pengaturan reminder task $taskId: $error',
      );
      debugPrintStack(stackTrace: stackTrace);
      return false;
    }
  }
}
