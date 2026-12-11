/// Jenis pengingat yang didukung IngeTeen.
enum ReminderType {
  d3,
  d1,
  dueDay,
}

extension ReminderTypeDetails on ReminderType {
  /// Kode stabil yang dipakai dalam pemetaan ID dan payload.
  int get code {
    switch (this) {
      case ReminderType.d3:
        return ReminderConstants.typeCodeD3;
      case ReminderType.d1:
        return ReminderConstants.typeCodeD1;
      case ReminderType.dueDay:
        return ReminderConstants.typeCodeDueDay;
    }
  }

  String get payloadValue {
    switch (this) {
      case ReminderType.d3:
        return ReminderConstants.payloadTypeD3;
      case ReminderType.d1:
        return ReminderConstants.payloadTypeD1;
      case ReminderType.dueDay:
        return ReminderConstants.payloadTypeDueDay;
    }
  }

  String get preferenceSuffix {
    switch (this) {
      case ReminderType.d3:
        return ReminderConstants.preferenceSuffixD3;
      case ReminderType.d1:
        return ReminderConstants.preferenceSuffixD1;
      case ReminderType.dueDay:
        return ReminderConstants.preferenceSuffixDueDay;
    }
  }
}

/// Seluruh konstanta notifikasi diletakkan di satu tempat agar tidak tersebar.
abstract final class ReminderConstants {
  static const int defaultReminderHour = 9;
  static const int defaultReminderMinute = 0;

  static const int typeCodeD3 = 1;
  static const int typeCodeD1 = 2;
  static const int typeCodeDueDay = 3;

  static const String payloadTaskIdKey = 'taskId';
  static const String payloadReminderTypeKey = 'type';
  static const String idHashSeparator = ':';

  static const String jsonEnabledKey = 'enabled';
  static const String jsonD3EnabledKey = 'd3Enabled';
  static const String jsonD1EnabledKey = 'd1Enabled';
  static const String jsonDueDayEnabledKey = 'dueDayEnabled';
  static const String jsonReminderHourKey = 'reminderHour';
  static const String jsonReminderMinuteKey = 'reminderMinute';
  static const String payloadTypeD3 = 'd3';
  static const String payloadTypeD1 = 'd1';
  static const String payloadTypeDueDay = 'due_day';

  static const String preferenceSuffixD3 = 'd3';
  static const String preferenceSuffixD1 = 'd1';
  static const String preferenceSuffixDueDay = 'due_day';

  static const String notificationTitleFallback = 'Pengingat IngeTeen';
  static const String bodyD3 = 'Deadline 3 hari lagi';
  static const String bodyD1 = 'Deadline besok';
  static const String bodyDueDayPrefix = 'Deadline hari ini pukul ';

  static const int maxScheduledReminders = 50;

  /// Rentang ID yang dicadangkan khusus untuk notifikasi IngeTeen.
  /// Nilai maksimum tetap berada dalam signed 32-bit integer.
  static const int notificationIdStart = 1000000000;
  static const int notificationIdEnd = 2147483647;
  static const int notificationIdRangeSize =
      notificationIdEnd - notificationIdStart + 1;
}

/// Pengaturan global perangkat untuk akun yang sedang aktif.
///
/// Saklar utama default OFF supaya notifikasi baru aktif setelah persetujuan
/// pengguna. Tiga jenis pengingat default ON dan mengikuti saklar utama.
class GlobalNotificationSettings {
  final bool enabled;
  final bool d3Enabled;
  final bool d1Enabled;
  final bool dueDayEnabled;
  final int reminderHour;
  final int reminderMinute;

  const GlobalNotificationSettings({
    this.enabled = false,
    this.d3Enabled = true,
    this.d1Enabled = true,
    this.dueDayEnabled = true,
    this.reminderHour = ReminderConstants.defaultReminderHour,
    this.reminderMinute = ReminderConstants.defaultReminderMinute,
  })  : assert(reminderHour >= 0 && reminderHour <= 23),
        assert(reminderMinute >= 0 && reminderMinute <= 59);

  bool isTypeEnabled(ReminderType type) {
    switch (type) {
      case ReminderType.d3:
        return d3Enabled;
      case ReminderType.d1:
        return d1Enabled;
      case ReminderType.dueDay:
        return dueDayEnabled;
    }
  }

  GlobalNotificationSettings copyWith({
    bool? enabled,
    bool? d3Enabled,
    bool? d1Enabled,
    bool? dueDayEnabled,
    int? reminderHour,
    int? reminderMinute,
  }) {
    return GlobalNotificationSettings(
      enabled: enabled ?? this.enabled,
      d3Enabled: d3Enabled ?? this.d3Enabled,
      d1Enabled: d1Enabled ?? this.d1Enabled,
      dueDayEnabled: dueDayEnabled ?? this.dueDayEnabled,
      reminderHour: reminderHour ?? this.reminderHour,
      reminderMinute: reminderMinute ?? this.reminderMinute,
    );
  }

  Map<String, Object> toJson() => {
        ReminderConstants.jsonEnabledKey: enabled,
        ReminderConstants.jsonD3EnabledKey: d3Enabled,
        ReminderConstants.jsonD1EnabledKey: d1Enabled,
        ReminderConstants.jsonDueDayEnabledKey: dueDayEnabled,
        ReminderConstants.jsonReminderHourKey: reminderHour,
        ReminderConstants.jsonReminderMinuteKey: reminderMinute,
      };

  factory GlobalNotificationSettings.fromJson(Map<String, dynamic> json) {
    return GlobalNotificationSettings(
      enabled: json[ReminderConstants.jsonEnabledKey] as bool? ?? false,
      d3Enabled: json[ReminderConstants.jsonD3EnabledKey] as bool? ?? true,
      d1Enabled: json[ReminderConstants.jsonD1EnabledKey] as bool? ?? true,
      dueDayEnabled:
          json[ReminderConstants.jsonDueDayEnabledKey] as bool? ?? true,
      reminderHour: json[ReminderConstants.jsonReminderHourKey] as int? ??
          ReminderConstants.defaultReminderHour,
      reminderMinute: json[ReminderConstants.jsonReminderMinuteKey] as int? ??
          ReminderConstants.defaultReminderMinute,
    );
  }
}

/// Pengaturan per jenis untuk satu tugas.
///
/// Nilai null berarti mengikuti pengaturan global. Nilai true/false merupakan
/// override khusus dan tetap berlaku saat jenis tersebut OFF secara global,
/// selama saklar utama global masih ON.
class TaskReminderSettings {
  final bool? d3Enabled;
  final bool? d1Enabled;
  final bool? dueDayEnabled;

  const TaskReminderSettings({
    this.d3Enabled,
    this.d1Enabled,
    this.dueDayEnabled,
  });

  bool isTypeEnabled(
    ReminderType type,
    GlobalNotificationSettings globalSettings,
  ) {
    switch (type) {
      case ReminderType.d3:
        return d3Enabled ?? globalSettings.d3Enabled;
      case ReminderType.d1:
        return d1Enabled ?? globalSettings.d1Enabled;
      case ReminderType.dueDay:
        return dueDayEnabled ?? globalSettings.dueDayEnabled;
    }
  }

  bool get hasOverrides =>
      d3Enabled != null || d1Enabled != null || dueDayEnabled != null;

  bool isTypeOverridden(ReminderType type) {
    switch (type) {
      case ReminderType.d3:
        return d3Enabled != null;
      case ReminderType.d1:
        return d1Enabled != null;
      case ReminderType.dueDay:
        return dueDayEnabled != null;
    }
  }

  /// Menghapus override satu jenis agar kembali mengikuti pengaturan global.
  TaskReminderSettings resetTypeToGlobal(ReminderType type) {
    switch (type) {
      case ReminderType.d3:
        return copyWith(clearD3Override: true);
      case ReminderType.d1:
        return copyWith(clearD1Override: true);
      case ReminderType.dueDay:
        return copyWith(clearDueDayOverride: true);
    }
  }

  /// Menghapus seluruh override untuk tugas ini.
  TaskReminderSettings resetAllToGlobal() =>
      const TaskReminderSettings();

  TaskReminderSettings copyWith({
    bool? d3Enabled,
    bool? d1Enabled,
    bool? dueDayEnabled,
    bool clearD3Override = false,
    bool clearD1Override = false,
    bool clearDueDayOverride = false,
  }) {
    return TaskReminderSettings(
      d3Enabled: clearD3Override ? null : (d3Enabled ?? this.d3Enabled),
      d1Enabled: clearD1Override ? null : (d1Enabled ?? this.d1Enabled),
      dueDayEnabled:
          clearDueDayOverride ? null : (dueDayEnabled ?? this.dueDayEnabled),
    );
  }

  Map<String, Object?> toJson() => {
        ReminderConstants.jsonD3EnabledKey: d3Enabled,
        ReminderConstants.jsonD1EnabledKey: d1Enabled,
        ReminderConstants.jsonDueDayEnabledKey: dueDayEnabled,
      };

  factory TaskReminderSettings.fromJson(Map<String, dynamic> json) {
    return TaskReminderSettings(
      d3Enabled: json[ReminderConstants.jsonD3EnabledKey] as bool?,
      d1Enabled: json[ReminderConstants.jsonD1EnabledKey] as bool?,
      dueDayEnabled: json[ReminderConstants.jsonDueDayEnabledKey] as bool?,
    );
  }
}
