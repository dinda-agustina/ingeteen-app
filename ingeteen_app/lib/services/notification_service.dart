import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:timezone/data/latest_all.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

import '../core/notifications/reminder_plan.dart';

/// Konstanta yang hanya digunakan oleh lapisan NotificationService.
/// Semua ID/string channel dan notifikasi percobaan dikumpulkan di sini.
abstract final class NotificationServiceConstants {
  static const String channelId = 'ingeteen_deadline_reminders';
  static const String channelName = 'IngeTeen Task Reminders';
  static const String channelDescription =
      'Deadline reminders for your academic tasks.';

  /// Reserved notification ID for testing.
  static const int testNotificationId = 999999999;

  static const String testTitle = 'IngeTeen Notification Test';
  static const String testBody =
      'Your IngeTeen notification is working properly.';

  static const String testPayload = '{"type":"test"}';

  static const String smallIconResource = 'ic_notification';

  static const String timezoneFallbackLog =
      'Failed to initialize the device timezone.';
}

/// Data sederhana agar lapisan di luar service tidak perlu mengenal tipe
/// PendingNotificationRequest dari plugin.
class PendingNotificationInfo {
  final int id;
  final String? title;
  final String? body;
  final String? payload;

  const PendingNotificationInfo({
    required this.id,
    this.title,
    this.body,
    this.payload,
  });
}

/// Informasi ketukan notifikasi yang aman diteruskan ke coordinator/router.
class NotificationTapInfo {
  final int? id;
  final String? payload;
  final String? actionId;
  final String? input;

  const NotificationTapInfo({
    this.id,
    this.payload,
    this.actionId,
    this.input,
  });
}

/// Informasi notifikasi yang menyebabkan aplikasi dibuka dari kondisi mati.
class NotificationLaunchInfo {
  final bool didNotificationLaunchApp;
  final int? notificationId;
  final String? payload;

  const NotificationLaunchInfo({
    required this.didNotificationLaunchApp,
    this.notificationId,
    this.payload,
  });
}

typedef NotificationTapHandler = void Function(NotificationTapInfo info);

/// Satu-satunya kelas di aplikasi yang boleh berkomunikasi dengan
/// flutter_local_notifications.
///
/// Service tidak meminta izin saat initialize(). Permission hanya diminta
/// ketika UI memanggil requestNotificationPermission() setelah tindakan user.
class NotificationService {
  NotificationService({FlutterLocalNotificationsPlugin? plugin})
      : _plugin = plugin ?? FlutterLocalNotificationsPlugin();

  final FlutterLocalNotificationsPlugin _plugin;

  bool _initialized = false;
  bool _timezoneReady = false;
  String? _timezoneIdentifier;
  Future<bool>? _initializationFuture;

  bool get isInitialized => _initialized;
  bool get isTimezoneReady => _timezoneReady;
  String? get timezoneIdentifier => _timezoneIdentifier;

  static const AndroidNotificationChannel _androidChannel =
      AndroidNotificationChannel(
    NotificationServiceConstants.channelId,
    NotificationServiceConstants.channelName,
    description: NotificationServiceConstants.channelDescription,
    importance: Importance.high,
  );

  static const NotificationDetails _notificationDetails = NotificationDetails(
    android: AndroidNotificationDetails(
      NotificationServiceConstants.channelId,
      NotificationServiceConstants.channelName,
      channelDescription: NotificationServiceConstants.channelDescription,
      icon: NotificationServiceConstants.smallIconResource,
      importance: Importance.high,
      priority: Priority.high,
      visibility: NotificationVisibility.private,
    ),
  );

  /// Inisialisasi timezone, plugin, dan channel.
  /// Tidak menampilkan dialog izin.
  Future<bool> initialize({
    NotificationTapHandler? onNotificationTap,
    DidReceiveBackgroundNotificationResponseCallback?
        onBackgroundNotificationTap,
  }) {
    if (_initialized) return Future<bool>.value(true);
    final existingInitialization = _initializationFuture;
    if (existingInitialization != null) return existingInitialization;

    final initialization = _initializeInternal(
      onNotificationTap: onNotificationTap,
      onBackgroundNotificationTap: onBackgroundNotificationTap,
    );
    _initializationFuture = initialization;
    initialization.then((_) {
      _initializationFuture = null;
    });
    return initialization;
  }

  /// Memeriksa apakah Android mengizinkan penjadwalan alarm tepat.
  Future<bool> canScheduleExactNotifications() async {
    try {
      if (!_initialized) return false;

      final androidPlugin = _plugin
          .resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin>();

      // Pada platform selain Android, tidak ada izin exact alarm Android.
      if (androidPlugin == null) return true;

      return await androidPlugin.canScheduleExactNotifications() ?? false;
    } catch (error, stackTrace) {
      debugPrint('Gagal memeriksa exact alarm permission: $error');
      debugPrintStack(stackTrace: stackTrace);
      return false;
    }
  }

  /// Meminta pengguna mengaktifkan akses Alarms & reminders Android.
  /// Dipanggil hanya setelah tindakan eksplisit pengguna di UI.
  Future<bool> requestExactAlarmsPermission() async {
    try {
      if (!_initialized) return false;

      final androidPlugin = _plugin
          .resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin>();

      if (androidPlugin == null) return true;

      final alreadyGranted =
          await androidPlugin.canScheduleExactNotifications();

      if (alreadyGranted == true) return true;

      await androidPlugin.requestExactAlarmsPermission();

      // Periksa ulang setelah pengguna kembali dari pengaturan Android.
      return await canScheduleExactNotifications();
    } catch (error, stackTrace) {
      debugPrint('Gagal meminta exact alarm permission: $error');
      debugPrintStack(stackTrace: stackTrace);
      return false;
    }
  }

  Future<bool> _initializeInternal({
    NotificationTapHandler? onNotificationTap,
    DidReceiveBackgroundNotificationResponseCallback?
        onBackgroundNotificationTap,
  }) async {
    try {
      _timezoneReady = await _initializeDeviceTimezone();
      if (!_timezoneReady) return false;

      const initializationSettings = InitializationSettings(
        android: AndroidInitializationSettings(
          NotificationServiceConstants.smallIconResource,
        ),
        iOS: DarwinInitializationSettings(
          requestAlertPermission: false,
          requestBadgePermission: false,
          requestSoundPermission: false,
        ),
        macOS: DarwinInitializationSettings(
          requestAlertPermission: false,
          requestBadgePermission: false,
          requestSoundPermission: false,
        ),
      );

      final initialized = await _plugin.initialize(
        settings: initializationSettings,
        onDidReceiveNotificationResponse: (response) {
          try {
            onNotificationTap?.call(
              NotificationTapInfo(
                id: response.id,
                payload: response.payload,
                actionId: response.actionId,
                input: response.input,
              ),
            );
          } catch (error, stackTrace) {
            debugPrint('Notification tap callback gagal: $error');
            debugPrintStack(stackTrace: stackTrace);
          }
        },
        onDidReceiveBackgroundNotificationResponse:
            onBackgroundNotificationTap,
      );

      if (initialized != true) {
        debugPrint('Notification plugin gagal diinisialisasi.');
        return false;
      }

      await _createAndroidChannel();
      _initialized = true;
      return true;
    } catch (error, stackTrace) {
      debugPrint('NotificationService.initialize gagal: $error');
      debugPrintStack(stackTrace: stackTrace);
      _initialized = false;
      return false;
    }
  }

  Future<bool> _initializeDeviceTimezone() async {
    try {
      tz_data.initializeTimeZones();
      final timezoneInfo = await FlutterTimezone.getLocalTimezone();
      final location = tz.getLocation(timezoneInfo.identifier);
      tz.setLocalLocation(location);
      _timezoneIdentifier = timezoneInfo.identifier;
      return true;
    } catch (error, stackTrace) {
      debugPrint(
        '${NotificationServiceConstants.timezoneFallbackLog} $error',
      );
      debugPrintStack(stackTrace: stackTrace);
      _timezoneIdentifier = null;
      return false;
    }
  }

  Future<void> _createAndroidChannel() async {
    try {
      final androidPlugin = _plugin
          .resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin>();
      await androidPlugin?.createNotificationChannel(_androidChannel);
    } catch (error, stackTrace) {
      debugPrint('Gagal membuat notification channel: $error');
      debugPrintStack(stackTrace: stackTrace);
      rethrow;
    }
  }

  /// Membuka halaman pengaturan notifikasi khusus aplikasi di Android.
  /// UI memanggilnya melalui ReminderCoordinator, bukan langsung ke plugin.
  Future<bool> openAppNotificationSettings() async {
    try {
      if (!_initialized) return false;
      final androidPlugin = _plugin.resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>();
      final opened = await androidPlugin?.openAppNotificationSettings();
      return opened ?? false;
    } catch (error, stackTrace) {
      debugPrint('Gagal membuka pengaturan notifikasi Android: $error');
      debugPrintStack(stackTrace: stackTrace);
      return false;
    }
  }

  /// Memeriksa apakah Android mengizinkan aplikasi menampilkan notifikasi.
  /// Nilai false/null berarti coordinator tidak boleh menjadwalkan reminder.
  Future<bool> areNotificationsEnabled() async {
    try {
      if (!_initialized) return false;
      final androidPlugin = _plugin
          .resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin>();
      final enabled = await androidPlugin?.areNotificationsEnabled();
      return enabled ?? false;
    } catch (error, stackTrace) {
      debugPrint('Gagal memeriksa izin notifikasi: $error');
      debugPrintStack(stackTrace: stackTrace);
      return false;
    }
  }

  /// Dipanggil hanya dari tindakan eksplisit pengguna di halaman Settings.
  Future<bool> requestNotificationPermission() async {
    try {
      if (!_initialized) return false;
      final androidPlugin = _plugin
          .resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin>();
      if (androidPlugin == null) return false;

      final granted = await androidPlugin.requestNotificationsPermission();
      if (granted != null) return granted;
      return await areNotificationsEnabled();
    } catch (error, stackTrace) {
      debugPrint('Permintaan izin notifikasi gagal: $error');
      debugPrintStack(stackTrace: stackTrace);
      return false;
    }
  }

  /// Menjadwalkan satu rencana reminder yang telah dihasilkan ReminderPlanner.
  /// Android memakai exactAllowWhileIdle agar alarm dijalankan pada waktu target,
  /// termasuk saat perangkat berada dalam mode idle.
  Future<bool> scheduleReminder(ReminderPlan plan) async {
    try {
      if (!_initialized || !_timezoneReady) return false;
      if (!await areNotificationsEnabled()) return false;
      if (!await canScheduleExactNotifications()) return false;
      if (!plan.scheduledAt.isAfter(tz.TZDateTime.now(tz.local))) {
        return false;
      }

      await _plugin.zonedSchedule(
        id: plan.notificationId,
        title: plan.title,
        body: plan.body,
        scheduledDate: plan.scheduledAt,
        notificationDetails: _notificationDetails,
        androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
        payload: plan.payload,
      );
      return true;
    } catch (error, stackTrace) {
      debugPrint(
        'Gagal menjadwalkan reminder ${plan.notificationId}: $error',
      );
      debugPrintStack(stackTrace: stackTrace);
      return false;
    }
  }

  /// Menjadwalkan notifikasi percobaan sekitar satu menit dari sekarang.
  /// Durasi relatif hanya digunakan untuk tombol tes, bukan jadwal deadline.
  Future<bool> showTestNotification() async {
    try {
      if (!_initialized) return false;
      if (!await areNotificationsEnabled()) return false;

      await _plugin.show(
        id: NotificationServiceConstants.testNotificationId,
        title: NotificationServiceConstants.testTitle,
        body: NotificationServiceConstants.testBody,
        notificationDetails: _notificationDetails,
        payload: NotificationServiceConstants.testPayload,
      );

      return true;
    } catch (error, stackTrace) {
      debugPrint('Gagal menampilkan notifikasi percobaan: $error');
      debugPrintStack(stackTrace: stackTrace);
      return false;
    }
  }

  Future<void> cancelNotification(int notificationId) async {
    try {
      if (!_initialized) return;
      await _plugin.cancel(id: notificationId);
    } catch (error, stackTrace) {
      debugPrint('Gagal membatalkan notifikasi $notificationId: $error');
      debugPrintStack(stackTrace: stackTrace);
    }
  }

  /// Membatalkan semua notifikasi aplikasi, sesuai kebutuhan saat logout.
  /// Preferensi per akun tidak disentuh oleh method ini.
  Future<void> cancelAll() async {
    try {
      if (!_initialized) return;
      await _plugin.cancelAll();
    } catch (error, stackTrace) {
      debugPrint('Gagal membatalkan seluruh notifikasi: $error');
      debugPrintStack(stackTrace: stackTrace);
    }
  }

  Future<List<PendingNotificationInfo>> getPendingNotifications() async {
    try {
      if (!_initialized) return const [];
      final pending = await _plugin.pendingNotificationRequests();
      return List<PendingNotificationInfo>.unmodifiable(
        pending.map(
          (request) => PendingNotificationInfo(
            id: request.id,
            title: request.title,
            body: request.body,
            payload: request.payload,
          ),
        ),
      );
    } catch (error, stackTrace) {
      debugPrint('Gagal membaca pending notifications: $error');
      debugPrintStack(stackTrace: stackTrace);
      return const [];
    }
  }

  /// Membaca informasi cold-start ketika aplikasi dibuka dari notifikasi.
  Future<NotificationLaunchInfo?> getNotificationAppLaunchDetails() async {
    try {
      if (!_initialized) return null;
      final launchDetails = await _plugin.getNotificationAppLaunchDetails();
      if (launchDetails == null) return null;

      final response = launchDetails.notificationResponse;
      return NotificationLaunchInfo(
        didNotificationLaunchApp: launchDetails.didNotificationLaunchApp,
        notificationId: response?.id,
        payload: response?.payload,
      );
    } catch (error, stackTrace) {
      debugPrint('Gagal membaca notification launch details: $error');
      debugPrintStack(stackTrace: stackTrace);
      return null;
    }
  }
}
