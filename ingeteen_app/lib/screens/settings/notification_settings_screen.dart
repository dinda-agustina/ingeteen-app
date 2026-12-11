import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/notifications/reminder_settings.dart';
import '../../providers/auth_provider.dart';
import '../../providers/task_provider.dart';
import '../../services/reminder_coordinator.dart';

class NotificationSettingsScreen extends StatefulWidget {
  const NotificationSettingsScreen({super.key});

  @override
  State<NotificationSettingsScreen> createState() =>
      _NotificationSettingsScreenState();
}

class _NotificationSettingsScreenState
    extends State<NotificationSettingsScreen> with WidgetsBindingObserver {
  static const Color navy = Color(0xFF26364D);
  static const Color cream = Color(0xFFF9F5E9);
  static const Color orange = Color(0xFFFFB31A);
  static const Color muted = Color(0xFF888888);
  static const Color border = Color(0xFFE8E2D4);
  static const Color paleOrange = Color(0xFFFFF4D9);

  bool _isLoading = true;
  bool _isUpdating = false;
  bool _isTesting = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(_loadSettings());
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && mounted) {
      unawaited(
        context.read<ReminderCoordinator>().refreshPermissionStatus(),
      );
    }
  }

  Future<void> _loadSettings() async {
    final userId = context.read<AuthProvider>().user?.id;
    if (userId == null) {
      if (mounted) setState(() => _isLoading = false);
      return;
    }

    final tasks = context.read<TaskProvider>().tasks;
    final coordinator = context.read<ReminderCoordinator>();
    await coordinator.reloadSettings(userId: userId, tasks: tasks);
    await coordinator.refreshPermissionStatus();

    if (mounted) setState(() => _isLoading = false);
  }

  Future<void> _saveGlobalSettings(
    GlobalNotificationSettings settings,
  ) async {
    final user = context.read<AuthProvider>().user;
    if (user == null || _isUpdating) return;

    setState(() => _isUpdating = true);
    try {
      await context.read<ReminderCoordinator>().updateGlobalSettings(
            userId: user.id,
            tasks: context.read<TaskProvider>().tasks,
            settings: settings,
          );
    } catch (error) {
      _showMessage('Could not save notification settings. Please try again.');
    } finally {
      if (mounted) setState(() => _isUpdating = false);
    }
  }

  Future<void> _onMasterSwitchChanged(bool enabled) async {
    final coordinator = context.read<ReminderCoordinator>();

    if (enabled) {
      var granted = await coordinator.refreshPermissionStatus();
      if (!granted) {
        granted = await coordinator.requestNotificationPermission();
      }

      if (!granted) {
        if (mounted) {
          setState(() {});
          _showMessage(
            'Notification permission is not enabled. You can allow it in system settings.',
          );
        }
        return;
      }
    }

    final updated = coordinator.globalSettings.copyWith(enabled: enabled);
    await _saveGlobalSettings(updated);
  }

  Future<void> _onPermissionButtonPressed() async {
    final granted = await context
        .read<ReminderCoordinator>()
        .requestNotificationPermission();

    if (!mounted) return;
    setState(() {});
    _showMessage(
      granted
          ? 'Notification permission granted.'
          : 'Permission was not granted. You can open system settings.',
    );
  }

  Future<void> _openSystemNotificationSettings() async {
    final opened = await context
        .read<ReminderCoordinator>()
        .openAppNotificationSettings();

    if (!opened && mounted) {
      _showMessage('Could not open notification settings on this device.');
    }
  }

  Future<void> _onReminderTypeChanged(
    ReminderType type,
    bool enabled,
  ) async {
    final current = context.read<ReminderCoordinator>().globalSettings;
    final updated = switch (type) {
      ReminderType.d3 => current.copyWith(d3Enabled: enabled),
      ReminderType.d1 => current.copyWith(d1Enabled: enabled),
      ReminderType.dueDay => current.copyWith(dueDayEnabled: enabled),
    };
    await _saveGlobalSettings(updated);
  }

  Future<void> _selectReminderTime() async {
    final current = context.read<ReminderCoordinator>().globalSettings;
    final selected = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(
        hour: current.reminderHour,
        minute: current.reminderMinute,
      ),
      helpText: 'Choose reminder time',
      builder: (context, child) {
        return Theme(
          data: Theme.of(context).copyWith(
            colorScheme: const ColorScheme.light(
              primary: navy,
              onPrimary: Colors.white,
              surface: cream,
              onSurface: navy,
            ),
          ),
          child: child!,
        );
      },
    );

    if (selected == null) return;
    await _saveGlobalSettings(
      current.copyWith(
        reminderHour: selected.hour,
        reminderMinute: selected.minute,
      ),
    );
  }

  Future<void> _sendTestNotification() async {
    if (_isTesting) return;

    setState(() => _isTesting = true);
    try {
      final coordinator = context.read<ReminderCoordinator>();
      var granted = await coordinator.refreshPermissionStatus();
      if (!granted) {
        granted = await coordinator.requestNotificationPermission();
      }

      if (!granted) {
        if (mounted) {
          _showMessage('Allow notification permission before testing.');
        }
        return;
      }

      final sent = await coordinator.showTestNotification();
      if (!mounted) return;
      _showMessage(
        sent
            ? 'Test notification sent. Check your notification tray.'
            : 'Could not display the test notification.',
      );
    } catch (error) {
      if (mounted) _showMessage('Test notification failed: $error');
    } finally {
      if (mounted) setState(() => _isTesting = false);
    }
  }

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(message),
          behavior: SnackBarBehavior.floating,
        ),
      );
  }

  String _formatTime(GlobalNotificationSettings settings) {
    final hour = settings.reminderHour.toString().padLeft(2, '0');
    final minute = settings.reminderMinute.toString().padLeft(2, '0');
    return '$hour:$minute';
  }

  @override
  Widget build(BuildContext context) {
    final user = context.watch<AuthProvider>().user;
    final coordinator = context.watch<ReminderCoordinator>();
    final settings = coordinator.globalSettings;
    final permissionGranted = coordinator.permissionGranted;

    return Scaffold(
      backgroundColor: cream,
      appBar: AppBar(
        backgroundColor: cream,
        foregroundColor: navy,
        elevation: 0,
        scrolledUnderElevation: 0,
        title: const Text(
          'Notification Settings',
          style: TextStyle(
            color: navy,
            fontSize: 17,
            fontWeight: FontWeight.bold,
          ),
        ),
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator(color: navy))
          : user == null
              ? const Center(
                  child: Text(
                    'Please log in to manage notifications.',
                    style: TextStyle(color: navy),
                  ),
                )
              : ListView(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                  children: [
                    _sectionCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              const Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      'Task reminders',
                                      style: TextStyle(
                                        color: navy,
                                        fontSize: 14,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                    SizedBox(height: 4),
                                    Text(
                                      'Manage deadline reminders on this device.',
                                      style: TextStyle(
                                        color: muted,
                                        fontSize: 10,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              Switch(
                                value: settings.enabled,
                                onChanged: _isUpdating
                                    ? null
                                    : _onMasterSwitchChanged,
                                activeThumbColor: Colors.white,
                                activeTrackColor: navy,
                                inactiveThumbColor: Colors.white,
                                inactiveTrackColor: const Color(0xFFD5D5D5),
                                trackOutlineColor:
                                    WidgetStateProperty.all(Colors.transparent),
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          _permissionStatus(permissionGranted),
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),
                    _sectionCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Reminder types',
                            style: TextStyle(
                              color: navy,
                              fontSize: 13,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          const SizedBox(height: 5),
                          const Text(
                            'Choose which deadline reminders are enabled by default for new and non-customized tasks.',
                            style: TextStyle(
                              color: muted,
                              fontSize: 9,
                              height: 1.4,
                            ),
                          ),
                          const SizedBox(height: 12),
                          _settingSwitch(
                            title: 'D-3',
                            subtitle: 'Three calendar days before the deadline',
                            value: settings.d3Enabled,
                            onChanged: (value) => _onReminderTypeChanged(
                              ReminderType.d3,
                              value,
                            ),
                          ),
                          const Divider(color: border, height: 14),
                          _settingSwitch(
                            title: 'D-1',
                            subtitle: 'One calendar day before the deadline',
                            value: settings.d1Enabled,
                            onChanged: (value) => _onReminderTypeChanged(
                              ReminderType.d1,
                              value,
                            ),
                          ),
                          const Divider(color: border, height: 14),
                          _settingSwitch(
                            title: 'Due Day',
                            subtitle: 'On the deadline date',
                            value: settings.dueDayEnabled,
                            onChanged: (value) => _onReminderTypeChanged(
                              ReminderType.dueDay,
                              value,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),
                    _sectionCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Reminder time',
                            style: TextStyle(
                              color: navy,
                              fontSize: 13,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          const SizedBox(height: 5),
                          const Text(
                            'Default time for D-3 and D-1 reminders. Due Day may move earlier if the task deadline is before this time.',
                            style: TextStyle(
                              color: muted,
                              fontSize: 9,
                              height: 1.4,
                            ),
                          ),
                          const SizedBox(height: 12),
                          InkWell(
                            borderRadius: BorderRadius.circular(10),
                            onTap: _isUpdating ? null : _selectReminderTime,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 13,
                                vertical: 12,
                              ),
                              decoration: BoxDecoration(
                                color: cream,
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(color: border),
                              ),
                              child: Row(
                                children: [
                                  const Icon(
                                    Icons.access_time_rounded,
                                    color: navy,
                                    size: 19,
                                  ),
                                  const SizedBox(width: 10),
                                  const Expanded(
                                    child: Text(
                                      'Daily reminder time',
                                      style: TextStyle(
                                        color: navy,
                                        fontSize: 11,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                  Text(
                                    _formatTime(settings),
                                    style: const TextStyle(
                                      color: navy,
                                      fontSize: 13,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                  const SizedBox(width: 5),
                                  const Icon(
                                    Icons.chevron_right_rounded,
                                    color: muted,
                                    size: 19,
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),
                    _sectionCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Test notification',
                            style: TextStyle(
                              color: navy,
                              fontSize: 13,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          const SizedBox(height: 5),
                          const Text(
                            'Send a test notification immediately to check whether IngeTeen can display notifications on this device.',
                            style: TextStyle(
                              color: muted,
                              fontSize: 9,
                              height: 1.4,
                            ),
                          ),
                          const SizedBox(height: 12),
                          SizedBox(
                            width: double.infinity,
                            height: 40,
                            child: ElevatedButton.icon(
                              onPressed: _isTesting ? null : _sendTestNotification,
                              icon: _isTesting
                                  ? const SizedBox(
                                      width: 15,
                                      height: 15,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        color: navy,
                                      ),
                                    )
                                  : const Icon(
                                      Icons.notifications_active_outlined,
                                      size: 17,
                                    ),
                              label: Text(
                                _isTesting ? 'Sending...' : 'Send test notification',
                                style: const TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: orange,
                                foregroundColor: navy,
                                elevation: 0,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(9),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                    const Padding(
                      padding: EdgeInsets.symmetric(horizontal: 3),
                      child: Text(
                        'These preferences are stored locally for the signed-in account on this device. They are not synchronized to the Laravel server.',
                        style: TextStyle(
                          color: muted,
                          fontSize: 9,
                          height: 1.4,
                        ),
                      ),
                    ),
                  ],
                ),
    );
  }

  Widget _permissionStatus(bool permissionGranted) {
    final title = permissionGranted
        ? 'System permission enabled'
        : 'System permission not enabled';
    final description = permissionGranted
        ? 'IngeTeen is allowed to show notifications on this device.'
        : 'Allow notifications so IngeTeen can show deadline reminders.';

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: permissionGranted ? const Color(0xFFEAF4EC) : paleOrange,
        borderRadius: BorderRadius.circular(9),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                permissionGranted
                    ? Icons.check_circle_outline_rounded
                    : Icons.info_outline_rounded,
                color: permissionGranted ? const Color(0xFF4C9B63) : navy,
                size: 17,
              ),
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(
                    color: navy,
                    fontSize: 10,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 5),
          Text(
            description,
            style: const TextStyle(
              color: navy,
              fontSize: 9,
              height: 1.35,
            ),
          ),
          if (!permissionGranted) ...[
            const SizedBox(height: 9),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                OutlinedButton(
                  onPressed: _onPermissionButtonPressed,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: navy,
                    side: const BorderSide(color: navy),
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                  ),
                  child: const Text(
                    'Allow notifications',
                    style: TextStyle(fontSize: 9, fontWeight: FontWeight.bold),
                  ),
                ),
                TextButton(
                  onPressed: _openSystemNotificationSettings,
                  style: TextButton.styleFrom(
                    foregroundColor: navy,
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                  ),
                  child: const Text(
                    'Open system settings',
                    style: TextStyle(fontSize: 9, fontWeight: FontWeight.bold),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _settingSwitch({
    required String title,
    required String subtitle,
    required bool value,
    required ValueChanged<bool> onChanged,
  }) {
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: const TextStyle(
                  color: navy,
                  fontSize: 11,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                subtitle,
                style: const TextStyle(
                  color: muted,
                  fontSize: 9,
                  height: 1.3,
                ),
              ),
            ],
          ),
        ),
        Switch(
          value: value,
          onChanged: _isUpdating ? null : onChanged,
          activeThumbColor: Colors.white,
          activeTrackColor: navy,
          inactiveThumbColor: Colors.white,
          inactiveTrackColor: const Color(0xFFD5D5D5),
          trackOutlineColor: WidgetStateProperty.all(Colors.transparent),
        ),
      ],
    );
  }

  Widget _sectionCard({required Widget child}) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(13),
        border: Border.all(color: border.withValues(alpha: 0.8)),
      ),
      child: child,
    );
  }
}
