import 'package:finance_planner/core/widgets/menu_group.dart';
import 'package:finance_planner/core/widgets/picker_field.dart';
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
const List<int> _dayChoices = [1, 5, 10, 15, 20, 25, 28];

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
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          allowed.when(
            loading: () => const SectionCard(
              icon: Icons.notifications_outlined,
              color: Color(0xFF64748B),
              title: 'Checking permission...',
            ),
            error: (error, stack) => const SectionCard(
              icon: Icons.notifications_outlined,
              color: Color(0xFF64748B),
              title: 'Could not check notification permission',
            ),
            data: (isAllowed) => isAllowed
                ? const SectionCard(
                    icon: Icons.notifications_active_outlined,
                    color: Color(0xFF22C55E),
                    title: 'Notifications are allowed',
                  )
                : SectionCard(
                    icon: Icons.notifications_off_outlined,
                    color: scheme.error,
                    title: 'Notifications are off for this app',
                    subtitle:
                        'Allow them to receive reminders. If the system '
                        'does not ask, turn them on in the phone settings.',
                    child: Align(
                      alignment: Alignment.centerRight,
                      child: FilledButton(
                        onPressed: () => _allow(ref),
                        child: const Text('Allow'),
                      ),
                    ),
                  ),
          ),
          const SizedBox(height: 16),
          for (final kind in [
            ...NotificationKind.commitmentKinds,
            NotificationKind.documentExpiry,
            NotificationKind.savingsTopup,
          ]) ...[
            _KindSection(
              setting: settings.of(kind),
              onChanged: (value) => _save(ref, value),
              onPickTime: () => _pickTime(context, ref, settings.of(kind)),
            ),
            const SizedBox(height: 16),
          ],
          SectionCard(
            icon: Icons.pie_chart_outline,
            color: const Color(0xFFA855F7),
            title: 'Budget alerts',
            child: Column(
              children: [
                for (final kind in NotificationKind.budgetKinds)
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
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
              ],
            ),
          ),
          const SizedBox(height: 16),
          const SectionCard(
            icon: Icons.info_outline,
            color: Color(0xFF64748B),
            title: 'How reminders work',
            child: Text(
              'Budget alerts are shown when you add or change a transaction '
              'that crosses a line, once per category and level each month, '
              'and show only the category name. '
              'Reminders show the commitment or document name and date, never '
              'amounts. The monthly savings reminder only appears while a goal '
              'is still being saved for. '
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

  (IconData, Color) get _look => switch (setting.kind) {
    NotificationKind.commitmentUpcoming => (
      Icons.event_outlined,
      const Color(0xFF3B82F6),
    ),
    NotificationKind.commitmentDue => (Icons.alarm, const Color(0xFFF59E0B)),
    NotificationKind.documentExpiry => (
      Icons.verified_user_outlined,
      const Color(0xFF22C55E),
    ),
    NotificationKind.savingsTopup => (
      Icons.flag_outlined,
      const Color(0xFF14B8A6),
    ),
    _ => (Icons.warning_amber_rounded, const Color(0xFFEF4444)),
  };

  @override
  Widget build(BuildContext context) {
    final upcoming = setting.kind.hasLeadDays;
    final monthly = setting.kind.hasDayOfMonth;
    final day = _dayChoices.contains(setting.leadDays) ? setting.leadDays : 1;
    final lead = _leadChoices.contains(setting.leadDays)
        ? setting.leadDays
        : _leadChoices.first;
    final (icon, color) = _look;
    return SectionCard(
      icon: icon,
      color: color,
      title: setting.kind.label,
      subtitle: monthly
          ? 'On day $day of each month, at ${setting.time.format()}'
          : upcoming
          ? '$lead day${lead == 1 ? '' : 's'} before, at '
                '${setting.time.format()}'
          : 'At ${setting.time.format()}',
      trailing: Switch(
        value: setting.enabled,
        onChanged: (value) => onChanged(setting.copyWith(enabled: value)),
      ),
      child: setting.enabled
          ? Column(
              children: [
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.schedule_outlined),
                  title: const Text('Time'),
                  trailing: Text(setting.time.format()),
                  onTap: onPickTime,
                ),
                if (monthly)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: PickerField<int>(
                      label: 'Day of the month',
                      value: day,
                      options: [
                        for (final d in _dayChoices)
                          PickerOption(
                            value: d,
                            label: 'Day $d',
                            icon: Icons.event_outlined,
                            color: const Color(0xFF14B8A6),
                          ),
                      ],
                      onChanged: (value) {
                        if (value != null) {
                          onChanged(setting.copyWith(leadDays: value));
                        }
                      },
                    ),
                  ),
                if (upcoming)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: PickerField<int>(
                      label: 'Days before',
                      value: lead,
                      options: [
                        for (final days in _leadChoices)
                          PickerOption(
                            value: days,
                            label: '$days day${days == 1 ? '' : 's'}',
                            icon: Icons.event_outlined,
                            color: const Color(0xFF3B82F6),
                          ),
                      ],
                      onChanged: (value) {
                        if (value != null) {
                          onChanged(setting.copyWith(leadDays: value));
                        }
                      },
                    ),
                  ),
              ],
            )
          : null,
    );
  }
}
