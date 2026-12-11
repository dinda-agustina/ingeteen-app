import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:ingeteen_app/core/notifications/reminder_settings.dart';
import 'package:ingeteen_app/services/notification_preferences_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late NotificationPreferencesService preferencesService;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    preferencesService = NotificationPreferencesService();
  });

  group('NotificationPreferencesService', () {
    test('pengaturan global terisolasi antar userId', () async {
      await preferencesService.saveGlobalSettings(
        userId: 10,
        settings: const GlobalNotificationSettings(
          enabled: true,
          d3Enabled: false,
          d1Enabled: true,
          dueDayEnabled: false,
          reminderHour: 8,
          reminderMinute: 30,
        ),
      );

      final user10 = await preferencesService.loadGlobalSettings(10);
      final user20 = await preferencesService.loadGlobalSettings(20);

      expect(user10.enabled, isTrue);
      expect(user10.d3Enabled, isFalse);
      expect(user10.reminderHour, 8);
      expect(user10.reminderMinute, 30);
      expect(user20.enabled, isFalse);
      expect(user20.reminderHour, ReminderConstants.defaultReminderHour);
    });

    test('override task tersimpan khusus untuk akun pemilik', () async {
      const settings = TaskReminderSettings(
        d3Enabled: true,
        d1Enabled: false,
      );

      await preferencesService.saveTaskSettings(
        userId: 10,
        taskId: 123,
        settings: settings,
      );

      final user10 = await preferencesService.loadTaskSettings(
        userId: 10,
        taskId: 123,
      );
      final user20 = await preferencesService.loadTaskSettings(
        userId: 20,
        taskId: 123,
      );

      expect(user10.d3Enabled, isTrue);
      expect(user10.d1Enabled, isFalse);
      expect(user10.dueDayEnabled, isNull);
      expect(user20.hasOverrides, isFalse);
    });

    test('menghapus override task saat Delete Forever', () async {
      await preferencesService.saveTaskSettings(
        userId: 10,
        taskId: 123,
        settings: const TaskReminderSettings(d3Enabled: false),
      );

      await preferencesService.removeTaskSettings(
        userId: 10,
        taskId: 123,
      );

      final restored = await preferencesService.loadTaskSettings(
        userId: 10,
        taskId: 123,
      );
      expect(restored.hasOverrides, isFalse);
    });

    test('settings tanpa override menghapus key task', () async {
      await preferencesService.saveTaskSettings(
        userId: 10,
        taskId: 123,
        settings: const TaskReminderSettings(d3Enabled: false),
      );
      await preferencesService.saveTaskSettings(
        userId: 10,
        taskId: 123,
        settings: const TaskReminderSettings(),
      );

      final restored = await preferencesService.loadTaskSettings(
        userId: 10,
        taskId: 123,
      );
      expect(restored.hasOverrides, isFalse);
    });
  });
}
