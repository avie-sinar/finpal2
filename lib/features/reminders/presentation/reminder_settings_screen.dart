import 'package:finance_planner/features/reminders/data/notification_settings_repository.dart';
import 'package:finance_planner/features/reminders/data/reminder_scheduler.dart';
import 'package:finance_planner/features/reminders/data/reminder_service.dart';
import 'package:finance_planner/features/reminders/domain/reminder_models.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// Whether the system currently lets this app show notifications.
final notificationsAllowedProvider = FutureProvider.autoDispose<bool>((
  ref,
) async {
  try {
    return await ref.watch(reminderSchedulerProvider).notificationsAllowed();
  } on Object {
    return false;
  }
});

const List<int> _leadChoices = [1, 2, 3, 5, 7, 10, 14];

/// Settings > Reminders: permission, and when each kind of reminder arrives.
class ReminderSettingsScreen extends ConsumerWidget {
  const ReminderSettingsScreen({super.key});

  Future<void> _save(WidgetRef ref, KindSetting setting) =>
      ref.read(notificationSettingsRepositoryProvider).save(setting);

  Future<void> _allow(WidgetRef ref) async {
    await ref.read(reminderServiceProvider).ensurePermission();
    ref.invalidate(notificationsAllowedProvider);
    await ref.read(reminderServiceProvider).replan();
  }

  Future<void> _pickTime(
    BuildContext context,
    WidgetRef ref,
    KindSetting setting,
  ) async {
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(
        hour: setting.time.hour,
        minute: setting.time.minute,
      ),
    );
    if (picked == null) return;
    await _save(
      ref,
      setting.copyWith(time: ReminderTime(picked.hour, picked.minute)),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings =
        ref.watch(reminderSettingsProvider).value ??
        ReminderSettings.defaults();
    final allowed = ref.watch(notificationsAllowedProvider);
    final scheme = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(title: const Text('Reminders')),
      body: ListView(
        children: [
          allowed.when(
            loading: () =>
                const ListTile(title: Text('Checking permission...')),
            error: (error, stack) => const ListTile(
              title: Text('Could not check notification permission'),
            ),
            data: (isAllowed) => isAllowed
                ? const ListTile(
                    leading: Icon(Icons.notifications_active_outlined),
                    title: Text('Notifications are allowed'),
                  )
                : ListTile(
                    leading: Icon(
                      Icons.notifications_off_outlined,
                      color: scheme.error,
                    ),
                    title: const Text('Notifications are off for this app'),
                    subtitle: const Text(
                      'Allow them to receive reminders. If the system does '
                      'not ask, turn them on in the phone settings.',
                    ),
                    trailing: FilledButton(
                      onPressed: () => _allow(ref),
                      child: const Text('Allow'),
                    ),
                  ),
          ),
          const Divider(),
          for (final kind in NotificationKind.commitmentKinds)
            _KindSection(
              setting: settings.of(kind),
              onChanged: (value) => _save(ref, value),
              onPickTime: () => _pickTime(context, ref, settings.of(kind)),
            ),
          const Divider(),
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: Text('Budget alerts'),
          ),
          for (final kind in NotificationKind.budgetKinds)
            SwitchListTile(
              title: Text(kind.label),
              subtitle: Text(
                kind == NotificationKind.budgetNearLimit
                    ? 'At 80% of the limit'
                    : 'When spending passes the limit',
              ),
              value: settings.of(kind).enabled,
              onChanged: (value) =>
                  _save(ref, settings.of(kind).copyWith(enabled: value)),
            ),
          const Divider(),
          const Padding(
            padding: EdgeInsets.all(16),
            child: Text(
              'Budget alerts are shown when you add or change a transaction '
              'that crosses a line, once per category and level each month, '
              'and show only the category name. '
              'Reminders show the commitment name and date, never amounts. '
              'Dates that are paid or skipped are not reminded. Android may '
              'deliver a reminder a few minutes late to save battery. You can '
              'mute one commitment, or change its early reminder, when you '
              'edit it.',
            ),
          ),
        ],
      ),
    );
  }
}

class _KindSection extends StatelessWidget {
  const _KindSection({
    required this.setting,
    required this.onChanged,
    required this.onPickTime,
  });

  final KindSetting setting;
  final ValueChanged<KindSetting> onChanged;
  final VoidCallback onPickTime;

  @override
  Widget build(BuildContext context) {
    final upcoming = setting.kind == NotificationKind.commitmentUpcoming;
    final lead = _leadChoices.contains(setting.leadDays)
        ? setting.leadDays
        : _leadChoices.first;
    return Column(
      children: [
        SwitchListTile(
          title: Text(setting.kind.label),
          subtitle: Text(
            upcoming
                ? '$lead day${lead == 1 ? '' : 's'} before, at '
                      '${setting.time.format()}'
                : 'At ${setting.time.format()}',
          ),
          value: setting.enabled,
          onChanged: (value) => onChanged(setting.copyWith(enabled: value)),
        ),
        if (setting.enabled) ...[
          ListTile(
            contentPadding: const EdgeInsets.only(left: 32, right: 16),
            leading: const Icon(Icons.schedule_outlined),
            title: const Text('Time'),
            trailing: Text(setting.time.format()),
            onTap: onPickTime,
          ),
          if (upcoming)
            ListTile(
              contentPadding: const EdgeInsets.only(left: 32, right: 16),
              leading: const Icon(Icons.event_outlined),
              title: const Text('Days before'),
              trailing: DropdownButton<int>(
                value: lead,
                items: [
                  for (final days in _leadChoices)
                    DropdownMenuItem(value: days, child: Text('$days')),
                ],
                onChanged: (value) {
                  if (value != null) {
                    onChanged(setting.copyWith(leadDays: value));
                  }
                },
              ),
            ),
        ],
      ],
    );
  }
}
