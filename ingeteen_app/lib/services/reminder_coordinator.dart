import 'dart:async';

import 'package:flutter/foundation.dart';

import '../core/notifications/reminder_plan.dart';
import '../core/notifications/reminder_planner.dart';
import '../core/notifications/reminder_settings.dart';
import '../models/task_model.dart';
import 'notification_preferences_service.dart';
import 'notification_service.dart';

/// Orkestrator yang menghubungkan data task, pengaturan lokal, planner,
/// dan NotificationService.
///
/// UI dan provider tidak berkomunikasi langsung dengan plugin notifikasi.
class ReminderCoordinator extends ChangeNotifier {
  bool _exactAlarmPermissionGranted = false;

  bool get exactAlarmPermissionGranted => _exactAlarmPermissionGranted;
  ReminderCoordinator({
    required NotificationService notificationService,
    NotificationPreferencesService? preferencesService,
    ReminderPlanner planner = const ReminderPlanner(),
    this.debounceDuration = const Duration(milliseconds: 250),
  })  : // Parameter publik dipetakan ke field privat.
        // ignore: prefer_initializing_formals
        _notificationService = notificationService,
        _preferencesService =
            preferencesService ?? NotificationPreferencesService(),
        // Parameter planner tetap publik, field dijaga privat.
        // ignore: prefer_initializing_formals
        _planner = planner;

  final NotificationService _notificationService;
  final NotificationPreferencesService _preferencesService;
  final ReminderPlanner _planner;
  final Duration debounceDuration;

  GlobalNotificationSettings _globalSettings =
      const GlobalNotificationSettings();
  Map<int, TaskReminderSettings> _taskSettings = const {};
  int? _activeUserId;
  bool _permissionGranted = false;
  bool _isInitialized = false;

  Timer? _debounceTimer;
  Completer<void>? _pendingSyncCompleter;
  Future<void> _syncQueue = Future<void>.value();
  List<TaskModel> _latestTasks = const [];
  int? _latestUserId;

  GlobalNotificationSettings get globalSettings => _globalSettings;
  /// True only when both notification and exact-alarm permissions are granted.
  bool get permissionGranted =>
      _permissionGranted && _exactAlarmPermissionGranted;
  bool get notificationPermissionGranted => _permissionGranted;
  bool get isInitialized => _isInitialized;
  int? get activeUserId => _activeUserId;

  TaskReminderSettings taskSettingsFor(int taskId) =>
      _taskSettings[taskId] ?? const TaskReminderSettings();

  Map<int, TaskReminderSettings> get taskSettings =>
      Map<int, TaskReminderSettings>.unmodifiable(_taskSettings);

  /// Menjadwalkan ulang semua reminder secara idempoten.
  ///
  /// Panggilan yang berdekatan digabung dengan debounce. Operasi plugin tetap
  /// berjalan satu per satu melalui _syncQueue agar tidak saling bertabrakan.
  Future<void> syncAll({
    required Iterable<TaskModel> tasks,
    required int userId,
  }) {
    _latestTasks = List<TaskModel>.unmodifiable(tasks);
    _latestUserId = userId;

    _debounceTimer?.cancel();
    final completer = _pendingSyncCompleter ??= Completer<void>();

    _debounceTimer = Timer(debounceDuration, () {
      final currentCompleter = _pendingSyncCompleter;
      _pendingSyncCompleter = null;
      final currentUserId = _latestUserId;
      final currentTasks = List<TaskModel>.unmodifiable(_latestTasks);

      if (currentCompleter == null || currentUserId == null) {
        return;
      }

      final operation = _syncQueue.then<void>((_) async {
        await _performSyncAll(
          tasks: currentTasks,
          userId: currentUserId,
        );
      });

      // Queue tetap berjalan meskipun ada satu kegagalan sinkronisasi.
      _syncQueue = operation.then<void>(
        (_) {},
        onError: (Object error, StackTrace stackTrace) {
          debugPrint('Reminder sync queue gagal: $error');
          debugPrintStack(stackTrace: stackTrace);
        },
      );

      operation.then<void>(
        (_) {
          if (!currentCompleter.isCompleted) currentCompleter.complete();
        },
        onError: (Object error, StackTrace stackTrace) {
          debugPrint('Reminder syncAll gagal: $error');
          debugPrintStack(stackTrace: stackTrace);
          if (!currentCompleter.isCompleted) currentCompleter.complete();
        },
      );
    });

    return completer.future;
  }

  Future<void> _performSyncAll({
    required List<TaskModel> tasks,
    required int userId,
  }) async {
    try {
      // Jika user aktif berganti tanpa melalui alur logout normal, jangan
      // biarkan reminder dari akun sebelumnya tetap tertinggal.
      if (_activeUserId != null && _activeUserId != userId) {
        await _ensureInitialized();
        await _notificationService.cancelAll();
      }

      _activeUserId = userId;
      if (!await _ensureInitialized()) return;

      _globalSettings =
          await _preferencesService.loadGlobalSettings(userId);
      _taskSettings = await _preferencesService.loadTaskSettingsForTasks(
        userId: userId,
        taskIds: tasks
            .where((task) => task.userId == userId)
            .map((task) => task.id),
      );
      notifyListeners();

      // Reminder deadline membutuhkan kedua izin Android:
      // izin menampilkan notifikasi dan izin exact alarm.
      _permissionGranted =
          await _notificationService.areNotificationsEnabled();
      _exactAlarmPermissionGranted =
          await _notificationService.canScheduleExactNotifications();
      notifyListeners();

      final plans = permissionGranted
          ? _planner.buildPlans(
              tasks: tasks,
              userId: userId,
              globalSettings: _globalSettings,
              taskSettings: _taskSettings,
              now: DateTime.now(),
            )
          : const <ReminderPlan>[];

      final desiredPlans = _planner.takeNearest(plans);
      final desiredIds = desiredPlans
          .map((plan) => plan.notificationId)
          .toSet();

      final pending = await _notificationService.getPendingNotifications();

      // Batalkan ID milik IngeTeen yang sudah tidak diinginkan. Reminder yang
      // ID-nya tetap diinginkan akan diganti jadwalnya oleh zonedSchedule.
      for (final notification in pending) {
        if (ReminderPlanner.isInIngeTeenIdRange(notification.id) &&
            !desiredIds.contains(notification.id)) {
          await _notificationService.cancelNotification(notification.id);
        }
      }

      debugPrint(
        '[ReminderSync] '
        'userId=$userId, '
        'tasks=${tasks.length}, '
        'master=${_globalSettings.enabled}, '
        'notificationPermission=$_permissionGranted, '
        'exactAlarmPermission=$_exactAlarmPermissionGranted, '
        'plans=${desiredPlans.length}',
      );

      var scheduledCount = 0;

      for (final plan in desiredPlans) {
        debugPrint(
          '[ReminderSync] '
          'Task=${plan.taskId}, '
          'type=${plan.type.name}, '
          'time=${plan.scheduledAt}',
        );

        final success = await _notificationService.scheduleReminder(plan);

        if (success) {
          scheduledCount++;
        }

        debugPrint(
          '[ReminderSync] '
          'Notification ID=${plan.notificationId}, '
          'scheduled=$success',
        );
      }

      final pendingAfterSchedule =
          await _notificationService.getPendingNotifications();

      final ingeteenPending = pendingAfterSchedule
          .where(
            (notification) =>
                ReminderPlanner.isInIngeTeenIdRange(notification.id),
          )
          .toList();

      debugPrint(
        '[ReminderSync] '
        'scheduled=$scheduledCount/${desiredPlans.length}, '
        'pending=${ingeteenPending.length}, '
        'IDs=${ingeteenPending.map((item) => item.id).join(', ')}',
      );
    } catch (error, stackTrace) {
      // Error notifikasi tidak boleh menggagalkan create/update task maupun
      // permintaan API yang sudah berhasil.
      debugPrint('ReminderCoordinator.syncAll gagal: $error');
      debugPrintStack(stackTrace: stackTrace);
    }
  }

  Future<bool> _ensureInitialized() async {
    if (_isInitialized) return true;
    final initialized = await _notificationService.initialize();
    _isInitialized = initialized;
    return initialized;
  }

  /// Mengambil ulang pengaturan global akun yang aktif.
  Future<void> reloadSettings({
    required int userId,
    required Iterable<TaskModel> tasks,
  }) async {
    await syncAll(tasks: tasks, userId: userId);
  }

  Future<void> updateGlobalSettings({
    required int userId,
    required Iterable<TaskModel> tasks,
    required GlobalNotificationSettings settings,
  }) async {
    _globalSettings = settings;
    await _preferencesService.saveGlobalSettings(
      userId: userId,
      settings: settings,
    );
    notifyListeners();
    await syncAll(tasks: tasks, userId: userId);
  }

  Future<void> updateTaskSettings({
    required int userId,
    required int taskId,
    required Iterable<TaskModel> tasks,
    required TaskReminderSettings settings,
  }) async {
    final updated = Map<int, TaskReminderSettings>.from(_taskSettings);
    if (settings.hasOverrides) {
      updated[taskId] = settings;
    } else {
      updated.remove(taskId);
    }
    _taskSettings = Map<int, TaskReminderSettings>.unmodifiable(updated);

    await _preferencesService.saveTaskSettings(
      userId: userId,
      taskId: taskId,
      settings: settings,
    );
    notifyListeners();
    await syncAll(tasks: tasks, userId: userId);
  }

  Future<void> resetTaskReminderTypeToGlobal({
    required int userId,
    required int taskId,
    required ReminderType type,
    required Iterable<TaskModel> tasks,
  }) async {
    final current = _taskSettings[taskId] ??
        await _preferencesService.loadTaskSettings(
          userId: userId,
          taskId: taskId,
        );
    final updated = current.resetTypeToGlobal(type);
    await updateTaskSettings(
      userId: userId,
      taskId: taskId,
      tasks: tasks,
      settings: updated,
    );
  }

  Future<void> resetAllTaskRemindersToGlobal({
    required int userId,
    required int taskId,
    required Iterable<TaskModel> tasks,
  }) async {
    await updateTaskSettings(
      userId: userId,
      taskId: taskId,
      tasks: tasks,
      settings: const TaskReminderSettings(),
    );
  }

  /// Menghapus preferensi per tugas saat Delete Forever. Tidak menghapus
  /// preferensi global akun dan tidak menghapusnya saat logout/archive/trash.
  Future<void> removeTaskSettings({
    required int userId,
    required int taskId,
  }) async {
    await _preferencesService.removeTaskSettings(
      userId: userId,
      taskId: taskId,
    );
    final updated = Map<int, TaskReminderSettings>.from(_taskSettings)
      ..remove(taskId);
    _taskSettings = Map<int, TaskReminderSettings>.unmodifiable(updated);
    notifyListeners();
  }

  /// Dipanggil dari tindakan eksplisit pengguna di halaman Settings.
  ///
  /// Memastikan dua akses tersedia:
  /// 1. Izin menampilkan notifikasi.
  /// 2. Izin Alarms & reminders untuk exactAllowWhileIdle.
  Future<bool> requestNotificationPermission() async {
    try {
      if (!await _ensureInitialized()) return false;

      // Minta izin notifikasi hanya bila memang belum diberikan.
      _permissionGranted =
          await _notificationService.areNotificationsEnabled();

      if (!_permissionGranted) {
        await _notificationService.requestNotificationPermission();
        _permissionGranted =
            await _notificationService.areNotificationsEnabled();
      }

      // Izin exact alarm diminta melalui halaman pengaturan Android.
      // Ini tetap dijalankan saat izin notifikasi sudah aktif, tetapi
      // exact alarm belum diizinkan.
      if (_permissionGranted) {
        _exactAlarmPermissionGranted =
            await _notificationService.canScheduleExactNotifications();

        if (!_exactAlarmPermissionGranted) {
          await _notificationService.requestExactAlarmsPermission();
          _exactAlarmPermissionGranted =
              await _notificationService.canScheduleExactNotifications();
        }
      } else {
        _exactAlarmPermissionGranted =
            await _notificationService.canScheduleExactNotifications();
      }

      notifyListeners();

      final userId = _activeUserId;
      if (permissionGranted && userId != null) {
        await syncAll(tasks: _latestTasks, userId: userId);
      }

      return permissionGranted;
    } catch (error, stackTrace) {
      debugPrint('Coordinator gagal meminta izin reminder: $error');
      debugPrintStack(stackTrace: stackTrace);
      return false;
    }
  }

  /// Memperbarui status izin setelah aplikasi dibuka atau kembali dari
  /// pengaturan Android. Tidak membuka halaman izin secara otomatis.
  Future<bool> refreshPermissionStatus() async {
    try {
      if (!await _ensureInitialized()) return false;

      _permissionGranted =
          await _notificationService.areNotificationsEnabled();
      _exactAlarmPermissionGranted =
          await _notificationService.canScheduleExactNotifications();

      notifyListeners();

      final userId = _activeUserId;
      if (userId != null) {
        await syncAll(tasks: _latestTasks, userId: userId);
      }

      return permissionGranted;
    } catch (error, stackTrace) {
      debugPrint('Coordinator gagal memeriksa izin reminder: $error');
      debugPrintStack(stackTrace: stackTrace);
      return false;
    }
  }

  /// Membuka pengaturan izin notifikasi Android melalui NotificationService.
  Future<bool> openAppNotificationSettings() async {
    try {
      if (!await _ensureInitialized()) return false;
      return await _notificationService.openAppNotificationSettings();
    } catch (error, stackTrace) {
      debugPrint('Coordinator gagal membuka pengaturan notifikasi: $error');
      debugPrintStack(stackTrace: stackTrace);
      return false;
    }
  }

  /// Alias untuk versi NotificationSettingsScreen yang memakai nama lama.
  Future<bool> scheduleTestNotification() => showTestNotification();

  Future<bool> showTestNotification() async {
    try {
      if (!await _ensureInitialized()) return false;

      _permissionGranted =
          await _notificationService.areNotificationsEnabled();

      notifyListeners();

      if (!_permissionGranted) return false;

      return await _notificationService.showTestNotification();
    } catch (error, stackTrace) {
      debugPrint('Coordinator gagal menampilkan notifikasi tes: $error');
      debugPrintStack(stackTrace: stackTrace);
      return false;
    }
  }

  /// Logout memanggil ini sebelum AuthService menghapus token lokal.
  /// Preferensi akun sengaja dibiarkan tersimpan untuk login berikutnya.
  Future<void> cancelAllNotifications() async {
    // Hentikan sinkronisasi yang masih menunggu debounce. Jika ada sync yang
    // sedang berjalan, cleanup akan masuk antrean setelah sync tersebut selesai.
    _debounceTimer?.cancel();
    _debounceTimer = null;
    final pendingCompleter = _pendingSyncCompleter;
    _pendingSyncCompleter = null;
    if (pendingCompleter != null && !pendingCompleter.isCompleted) {
      pendingCompleter.complete();
    }
    _latestTasks = const [];
    _latestUserId = null;

    final cleanup = _syncQueue.then<void>((_) async {
      try {
        await _ensureInitialized();
        await _notificationService.cancelAll();
      } catch (error, stackTrace) {
        debugPrint('Coordinator gagal membersihkan notifikasi: $error');
        debugPrintStack(stackTrace: stackTrace);
      }
    });

    _syncQueue = cleanup.then<void>((_) {});
    await cleanup;

    _activeUserId = null;
    _globalSettings = const GlobalNotificationSettings();
    _taskSettings = const {};
    try {
      _permissionGranted =
          await _notificationService.areNotificationsEnabled();
      _exactAlarmPermissionGranted =
          await _notificationService.canScheduleExactNotifications();
    } catch (error, stackTrace) {
      debugPrint('Gagal memperbarui status izin setelah logout: $error');
      debugPrintStack(stackTrace: stackTrace);
      _permissionGranted = false;
      _exactAlarmPermissionGranted = false;
    }
    notifyListeners();
  }

  @override
  void dispose() {
    _debounceTimer?.cancel();
    final completer = _pendingSyncCompleter;
    if (completer != null && !completer.isCompleted) {
      completer.complete();
    }
    super.dispose();
  }
}
