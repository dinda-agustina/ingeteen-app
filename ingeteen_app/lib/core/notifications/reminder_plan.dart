import 'package:timezone/timezone.dart' as tz;

import 'reminder_settings.dart';

/// Hasil murni dari ReminderPlanner; belum berinteraksi dengan plugin.
class ReminderPlan {
  final int notificationId;
  final int taskId;
  final ReminderType type;
  final tz.TZDateTime scheduledAt;
  final String title;
  final String body;
  final String payload;

  const ReminderPlan({
    required this.notificationId,
    required this.taskId,
    required this.type,
    required this.scheduledAt,
    required this.title,
    required this.body,
    required this.payload,
  });
}
