import 'dart:convert';

import 'package:timezone/timezone.dart' as tz;

import '../../models/task_model.dart';
import 'reminder_plan.dart';
import 'reminder_settings.dart';

/// Logika murni untuk menentukan pengingat yang seharusnya dimiliki aplikasi.
///
/// Kelas ini tidak menginisialisasi atau memanggil plugin notifikasi dan tidak
/// membaca SharedPreferences. Sebelum dipakai, lapisan inisialisasi aplikasi
/// harus mengatur `tz.local` ke zona waktu perangkat.
class ReminderPlanner {
  const ReminderPlanner();

  /// Menghasilkan seluruh rencana pengingat yang masih berada di masa depan.
  ///
  /// [userId] wajib diberikan agar task milik akun lain tidak ikut direncanakan.
  /// [taskSettings] berisi override per task; field null berarti mengikuti
  /// pengaturan global untuk jenis tersebut.
  List<ReminderPlan> buildPlans({
    required Iterable<TaskModel> tasks,
    required int userId,
    required GlobalNotificationSettings globalSettings,
    required Map<int, TaskReminderSettings> taskSettings,
    required DateTime now,
  }) {
    if (!globalSettings.enabled) return const [];

    final nowLocal = tz.TZDateTime.from(now, tz.local);
    final candidates = <_ReminderCandidate>[];
    final seenTaskIds = <int>{};

    for (final task in tasks) {
      if (task.userId != userId) continue;
      if (!seenTaskIds.add(task.id)) continue;
      if (task.isCompleted) continue;
      if (task.archivedAt != null || task.deletedAt != null) continue;

      final deadlineLocal = tz.TZDateTime.from(task.deadline, tz.local);

      // Deadline yang sudah tercapai dianggap overdue dan tidak diberi reminder.
      if (!deadlineLocal.isAfter(nowLocal)) continue;

      final overrides = taskSettings[task.id] ?? const TaskReminderSettings();

      for (final type in ReminderType.values) {
        // Saklar utama selalu menang. Jika ON, override true/false per task
        // menang terhadap pilihan jenis pengingat global.
        if (!overrides.isTypeEnabled(type, globalSettings)) continue;

        final scheduledAt = _scheduledTime(
          type: type,
          deadline: deadlineLocal,
          globalSettings: globalSettings,
        );

        if (scheduledAt == null || !scheduledAt.isAfter(nowLocal)) continue;

        candidates.add(
          _ReminderCandidate(
            task: task,
            type: type,
            scheduledAt: scheduledAt,
            deadline: deadlineLocal,
          ),
        );
      }
    }

    // Urutan tetap membuat alokasi ID collision-resolution konsisten meskipun
    // urutan task yang diterima dari API berubah.
    candidates.sort((a, b) {
      final taskComparison = a.task.id.compareTo(b.task.id);
      if (taskComparison != 0) return taskComparison;
      return a.type.code.compareTo(b.type.code);
    });

    final usedIds = <int>{};
    final plans = <ReminderPlan>[];
    for (final candidate in candidates) {
      final task = candidate.task;
      final type = candidate.type;
      plans.add(
        ReminderPlan(
          notificationId: _allocateUniqueId(task.id, type, usedIds),
          taskId: task.id,
          type: type,
          scheduledAt: candidate.scheduledAt,
          title: task.judul.isEmpty
              ? ReminderConstants.notificationTitleFallback
              : task.judul,
          body: _bodyFor(type, candidate.deadline),
          payload: jsonEncode({
            ReminderConstants.payloadTaskIdKey: task.id,
            ReminderConstants.payloadReminderTypeKey: type.payloadValue,
          }),
        ),
      );
    }

    plans.sort((a, b) {
      final timeComparison = a.scheduledAt.compareTo(b.scheduledAt);
      if (timeComparison != 0) return timeComparison;
      return a.notificationId.compareTo(b.notificationId);
    });

    return List<ReminderPlan>.unmodifiable(plans);
  }

  /// Ambil maksimal [limit] pengingat terdekat untuk dijadwalkan di perangkat.
  /// Rencana sisanya tetap bisa dihitung ulang pada syncAll berikutnya.
  List<ReminderPlan> takeNearest(
    List<ReminderPlan> plans, {
    int limit = ReminderConstants.maxScheduledReminders,
  }) {
    if (limit <= 0 || plans.isEmpty) return const [];
    if (plans.length <= limit) return List<ReminderPlan>.unmodifiable(plans);
    return List<ReminderPlan>.unmodifiable(plans.take(limit));
  }

  /// ID deterministik di dalam namespace IngeTeen dan signed 32-bit.
  ///
  /// ID task Laravel tidak diasumsikan kecil. Karena itu pasangan taskId +
  /// jenis pengingat dipetakan memakai FNV-1a 32-bit ke rentang ID khusus
  /// IngeTeen. Pemetaan ini stabil antar proses dan dapat dibatalkan tanpa
  /// menyimpan daftar ID. Secara matematis, hash ke ruang 32-bit memiliki
  /// kemungkinan collision yang sangat kecil tetapi tidak nol.
  static int notificationIdFor(int taskId, ReminderType type) {
    if (taskId <= 0) {
      throw ArgumentError.value(taskId, 'taskId', 'Harus berupa ID positif.');
    }

    final key = '$taskId${ReminderConstants.idHashSeparator}${type.code}';
    var hash = 0x811c9dc5;
    for (final codeUnit in key.codeUnits) {
      hash ^= codeUnit;
      hash = (hash * 0x01000193) & 0xffffffff;
    }

    return ReminderConstants.notificationIdStart +
        (hash % ReminderConstants.notificationIdRangeSize);
  }

  static bool isInIngeTeenIdRange(int id) {
    return id >= ReminderConstants.notificationIdStart &&
        id <= ReminderConstants.notificationIdEnd;
  }

  int _allocateUniqueId(int taskId, ReminderType type, Set<int> usedIds) {
    var candidate = notificationIdFor(taskId, type);

    // Hash collision diselesaikan dengan linear probing di namespace IngeTeen.
    // Dengan begitu ID dalam satu kumpulan rencana selalu unik.
    while (usedIds.contains(candidate)) {
      candidate = candidate == ReminderConstants.notificationIdEnd
          ? ReminderConstants.notificationIdStart
          : candidate + 1;
    }

    usedIds.add(candidate);
    return candidate;
  }

  tz.TZDateTime? _scheduledTime({
    required ReminderType type,
    required tz.TZDateTime deadline,
    required GlobalNotificationSettings globalSettings,
  }) {
    final scheduledDay = switch (type) {
      ReminderType.d3 => deadline.day - 3,
      ReminderType.d1 => deadline.day - 1,
      ReminderType.dueDay => deadline.day,
    };

    var candidate = tz.TZDateTime(
      tz.local,
      deadline.year,
      deadline.month,
      scheduledDay,
      globalSettings.reminderHour,
      globalSettings.reminderMinute,
    );

    if (type == ReminderType.dueDay && !candidate.isBefore(deadline)) {
      // Untuk Due Day, fallback satu jam sebelum deadline sebenarnya.
      candidate = deadline.subtract(const Duration(hours: 1));
    }

    return candidate;
  }

  String _bodyFor(ReminderType type, tz.TZDateTime deadline) {
    switch (type) {
      case ReminderType.d3:
        return ReminderConstants.bodyD3;
      case ReminderType.d1:
        return ReminderConstants.bodyD1;
      case ReminderType.dueDay:
        final hour = deadline.hour % 12 == 0
            ? 12
            : deadline.hour % 12;
        final minute = _twoDigits(deadline.minute);
        final period = deadline.hour >= 12 ? 'PM' : 'AM';

        return '${ReminderConstants.bodyDueDayPrefix}'
            '$hour:$minute $period';
    }
  }

  String _twoDigits(int value) => value.toString().padLeft(2, '0');
}

class _ReminderCandidate {
  final TaskModel task;
  final ReminderType type;
  final tz.TZDateTime scheduledAt;
  final tz.TZDateTime deadline;

  const _ReminderCandidate({
    required this.task,
    required this.type,
    required this.scheduledAt,
    required this.deadline,
  });
}
