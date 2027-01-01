import 'package:flutter_test/flutter_test.dart';
import 'package:ingeteen_app/core/notifications/reminder_plan.dart';
import 'package:ingeteen_app/core/notifications/reminder_planner.dart';
import 'package:ingeteen_app/core/notifications/reminder_settings.dart';
import 'package:ingeteen_app/models/task_model.dart';
import 'package:timezone/data/latest.dart' as timezone_data;
import 'package:timezone/timezone.dart' as tz;

void main() {
  const planner = ReminderPlanner();
  const testUserId = 7;

  setUpAll(() {
    timezone_data.initializeTimeZones();
    tz.setLocalLocation(tz.getLocation('Asia/Jakarta'));
  });

  tz.TZDateTime localDateTime(
    int year,
    int month,
    int day, [
    int hour = 0,
    int minute = 0,
  ]) {
    return tz.TZDateTime(tz.local, year, month, day, hour, minute);
  }

  TaskModel makeTask({
    int id = 100,
    int userId = testUserId,
    DateTime? deadline,
    bool isCompleted = false,
    DateTime? archivedAt,
    DateTime? deletedAt,
    String judul = 'Tugas Matematika',
  }) {
    final createdAt = localDateTime(2026, 11, 1);
    return TaskModel(
      id: id,
      userId: userId,
      judul: judul,
      deskripsi: 'Deskripsi tugas',
      deadline: deadline ?? localDateTime(2026, 12, 5, 17),
      isCompleted: isCompleted,
      createdAt: createdAt,
      updatedAt: createdAt,
      archivedAt: archivedAt,
      deletedAt: deletedAt,
    );
  }

  GlobalNotificationSettings settings({
    bool enabled = true,
    bool d3 = false,
    bool d1 = false,
    bool dueDay = false,
    int hour = 9,
    int minute = 0,
  }) {
    return GlobalNotificationSettings(
      enabled: enabled,
      d3Enabled: d3,
      d1Enabled: d1,
      dueDayEnabled: dueDay,
      reminderHour: hour,
      reminderMinute: minute,
    );
  }

  List<ReminderPlan> planFor(
    TaskModel task, {
    required DateTime now,
    required GlobalNotificationSettings global,
    Map<int, TaskReminderSettings> taskSettings = const {},
    int userId = testUserId,
  }) {
    return planner.buildPlans(
      tasks: [task],
      userId: userId,
      globalSettings: global,
      taskSettings: taskSettings,
      now: now,
    );
  }

  group('ReminderPlanner', () {
    test('tidak membuat pengingat jika waktu pengingat sudah lewat', () {
      final task = makeTask(deadline: localDateTime(2026, 12, 2, 8));

      // D-1 seharusnya jatuh 1 Desember pukul 09.00, tetapi sekarang 10.00.
      final plans = planFor(
        task,
        now: localDateTime(2026, 12, 1, 10),
        global: settings(d1: true),
      );

      expect(plans, isEmpty);
    });

    test(
      'Due Day digeser satu jam sebelum deadline jika jam 09.00 terlambat',
      () {
        final task = makeTask(deadline: localDateTime(2026, 12, 2, 8, 30));

        final plans = planFor(
          task,
          now: localDateTime(2026, 12, 1, 10),
          global: settings(dueDay: true, hour: 9),
        );

        expect(plans, hasLength(1));
        expect(plans.single.type, ReminderType.dueDay);
        expect(plans.single.scheduledAt.year, 2026);
        expect(plans.single.scheduledAt.month, 12);
        expect(plans.single.scheduledAt.day, 2);
        expect(plans.single.scheduledAt.hour, 7);
        expect(plans.single.scheduledAt.minute, 30);
        expect(plans.single.body, 'Deadline hari ini pukul 08.30');
      },
    );

    test('melewati tugas yang deadline-nya sudah overdue', () {
      final task = makeTask(deadline: localDateTime(2026, 12, 1, 7, 59));

      final plans = planFor(
        task,
        now: localDateTime(2026, 12, 1, 8),
        global: settings(d3: true, d1: true, dueDay: true),
      );

      expect(plans, isEmpty);
    });

    test('melewati tugas yang sudah selesai', () {
      final task = makeTask(isCompleted: true);

      final plans = planFor(
        task,
        now: localDateTime(2026, 12, 1, 8),
        global: settings(d3: true, d1: true, dueDay: true),
      );

      expect(plans, isEmpty);
    });

    test('melewati tugas yang sudah diarsipkan', () {
      final task = makeTask(archivedAt: localDateTime(2026, 11, 30, 12));

      final plans = planFor(
        task,
        now: localDateTime(2026, 12, 1, 8),
        global: settings(d3: true, d1: true, dueDay: true),
      );

      expect(plans, isEmpty);
    });

    test(
      'deadline yang berubah menghasilkan waktu baru dengan ID yang sama',
      () {
        final oldTask = makeTask(
          id: 12345,
          deadline: localDateTime(2026, 12, 5, 17),
        );
        final newTask = oldTask.copyWith(
          deadline: localDateTime(2026, 12, 6, 17),
        );
        final global = settings(d3: true);
        final now = localDateTime(2026, 12, 1, 8);

        final oldPlans = planFor(oldTask, now: now, global: global);
        final newPlans = planFor(newTask, now: now, global: global);

        expect(oldPlans, hasLength(1));
        expect(newPlans, hasLength(1));
        expect(newPlans.single.notificationId, oldPlans.single.notificationId);
        expect(
          newPlans.single.scheduledAt.isAtSameMomentAs(
            oldPlans.single.scheduledAt,
          ),
          isFalse,
        );
        expect(oldPlans.single.scheduledAt.day, 2);
        expect(newPlans.single.scheduledAt.day, 3);
      },
    );

    test('override true per tugas menang walau jenis OFF secara global', () {
      final task = makeTask(deadline: localDateTime(2026, 12, 5, 17));

      final plans = planFor(
        task,
        now: localDateTime(2026, 12, 1, 8),
        global: settings(d3: false),
        taskSettings: const {100: TaskReminderSettings(d3Enabled: true)},
      );

      expect(plans, hasLength(1));
      expect(plans.single.type, ReminderType.d3);
    });

    test(
      'reset override mengembalikan jenis pengingat ke pengaturan global',
      () {
        const overrides = TaskReminderSettings(
          d3Enabled: true,
          d1Enabled: false,
          dueDayEnabled: true,
        );

        final resetOne = overrides.resetTypeToGlobal(ReminderType.d1);
        expect(resetOne.isTypeOverridden(ReminderType.d1), isFalse);
        expect(resetOne.isTypeOverridden(ReminderType.d3), isTrue);

        final resetAll = overrides.resetAllToGlobal();
        expect(resetAll.hasOverrides, isFalse);
      },
    );

    test('saklar utama OFF tetap mematikan seluruh override per tugas', () {
      final task = makeTask();

      final plans = planFor(
        task,
        now: localDateTime(2026, 12, 1, 8),
        global: settings(enabled: false, d3: true, d1: true, dueDay: true),
        taskSettings: const {
          100: TaskReminderSettings(
            d3Enabled: true,
            d1Enabled: true,
            dueDayEnabled: true,
          ),
        },
      );

      expect(plans, isEmpty);
    });

    test(
      'tidak membuat pengingat untuk task milik akun lain atau di Trash',
      () {
        final otherUserTask = makeTask(userId: testUserId + 1);
        final trashedTask = makeTask(
          id: 101,
          deletedAt: localDateTime(2026, 11, 30, 12),
        );

        final plans = planner.buildPlans(
          tasks: [otherUserTask, trashedTask],
          userId: testUserId,
          globalSettings: settings(d3: true, d1: true, dueDay: true),
          taskSettings: const {},
          now: localDateTime(2026, 12, 1, 8),
        );

        expect(plans, isEmpty);
      },
    );

    test('ID notifikasi deterministik dan berada di rentang signed 32-bit IngeTeen', () {
      final first = ReminderPlanner.notificationIdFor(
        9876543210123,
        ReminderType.d1,
      );
      final second = ReminderPlanner.notificationIdFor(
        9876543210123,
        ReminderType.d1,
      );

      expect(first, second);
      expect(ReminderPlanner.isInIngeTeenIdRange(first), isTrue);
      expect(first, lessThanOrEqualTo(2147483647));
    });

    test('takeNearest hanya mengambil 50 rencana terdekat', () {
      final tasks = List.generate(
        20,
        (index) => makeTask(
          id: index + 1,
          deadline: localDateTime(2026, 12, 10 + index, 17),
        ),
      );

      final plans = planner.buildPlans(
        tasks: tasks,
        userId: testUserId,
        globalSettings: settings(d3: true, d1: true, dueDay: true),
        taskSettings: const {},
        now: localDateTime(2026, 12, 1, 8),
      );

      final scheduled = planner.takeNearest(plans);
      expect(plans.length, greaterThan(50));
      expect(scheduled, hasLength(50));
      // Beberapa reminder dapat memiliki waktu tampil yang sama (misalnya
      // D-1 dari satu task bertepatan dengan D-3 task lain). Karena itu,
      // urutan ke-50 dan ke-51 boleh memiliki scheduledAt yang sama.
      // Pastikan takeNearest mengembalikan tepat 50 item pertama setelah
      // planner mengurutkan seluruh rencana berdasarkan waktu tampil.
      expect(
        scheduled.map((plan) => plan.notificationId).toList(),
        plans
            .take(ReminderConstants.maxScheduledReminders)
            .map((plan) => plan.notificationId)
            .toList(),
      );
    });
  });
}
