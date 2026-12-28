import 'package:finance_planner/app/router/app_router.dart';
import 'package:finance_planner/core/dates/local_date.dart';
import 'package:finance_planner/core/money/money.dart';
import 'package:finance_planner/core/theme/app_style.dart';
import 'package:finance_planner/core/widgets/list_widgets.dart';
import 'package:finance_planner/core/widgets/menu_group.dart';
import 'package:finance_planner/core/widgets/money_text.dart';
import 'package:finance_planner/core/widgets/month_switcher.dart';
import 'package:finance_planner/features/calendar/data/calendar_repository.dart';
import 'package:finance_planner/features/calendar/domain/calendar_models.dart';
import 'package:finance_planner/features/commitments/domain/schedule_status.dart';
import 'package:finance_planner/features/transactions/domain/ledger_transaction.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

const Color _commitmentColor = Color(0xFFF59E0B);

/// A month grid of what is due, expected and spent, with the chosen day's
/// items listed underneath.
class CalendarScreen extends ConsumerStatefulWidget {
  const CalendarScreen({this.today, super.key});

  /// For tests; the real clock is used when null.
  final DateTime? today;

  @override
  ConsumerState<CalendarScreen> createState() => _CalendarScreenState();
}

class _CalendarScreenState extends ConsumerState<CalendarScreen> {
  late DateTime _today;
  late DateTime _month;
  late DateTime _selected;
  final Set<CalendarTrack> _shown = {...CalendarTrack.values};

  @override
  void initState() {
    super.initState();
    _today = dateOnly(widget.today ?? DateTime.now());
    _month = firstOfMonth(_today);
    _selected = _today;
  }

  void _goToMonth(DateTime month) {
    setState(() {
      _month = firstOfMonth(month);
      _selected = _month.year == _today.year && _month.month == _today.month
          ? _today
          : _month;
    });
  }

  void _step(int months) =>
      _goToMonth(DateTime(_month.year, _month.month + months));

  bool _visible(CalendarEvent event) =>
      event.track == null || _shown.contains(event.track);

  void _open(CalendarEvent event) {
    final route = switch (event.kind) {
      CalendarEventKind.commitmentDue => AppRoutes.commitment(event.refId),
      CalendarEventKind.incomeExpected => AppRoutes.income(event.refId),
      CalendarEventKind.transaction => AppRoutes.editTransaction(event.refId),
    };
    context.push(route);
  }

  @override
  Widget build(BuildContext context) {
    final events = ref.watch(calendarEventsProvider(_month));
    final all = events.asData?.value ?? const <CalendarEvent>[];
    final byDay = groupEventsByDay(all.where(_visible));
    final dayEvents = byDay[_selected] ?? const <CalendarEvent>[];
    final isCurrent =
        _month.year == _today.year &&
        _month.month == _today.month &&
        _selected == _today;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Financial calendar'),
        actions: [
          IconButton(
            tooltip: 'Today',
            icon: const Icon(Icons.today_outlined),
            onPressed: isCurrent ? null : () => _goToMonth(_today),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          MonthSwitcher(
            month: _month,
            onPrevious: () => _step(-1),
            onNext: () => _step(1),
          ),
          _TrackChips(
            shown: _shown,
            onToggle: (track) => setState(() {
              if (!_shown.remove(track)) _shown.add(track);
            }),
          ),
          const SizedBox(height: 8),
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onHorizontalDragEnd: (details) {
              final velocity = details.primaryVelocity ?? 0;
              if (velocity.abs() < 300) return;
              _step(velocity < 0 ? 1 : -1);
            },
            child: _MonthGrid(
              month: _month,
              today: _today,
              selected: _selected,
              byDay: byDay,
              onSelect: (day) => setState(() => _selected = day),
            ),
          ),
          const SizedBox(height: 16),
          SectionHeader(
            title: formatDayHeading(_selected, today: _today),
            padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
          ),
          if (events.hasError)
            const EmptyState(
              icon: Icons.error_outline,
              title: 'Could not load the calendar',
            )
          else if (dayEvents.isEmpty)
            const EmptyState(
              icon: Icons.event_available_outlined,
              title: 'Nothing on this day',
            )
          else
            MenuGroup(
              dividerIndent: RowTile.dividerIndent,
              children: [
                for (final event in dayEvents)
                  _EventTile(event: event, onTap: () => _open(event)),
              ],
            ),
        ],
      ),
    );
  }
}

class _TrackChips extends StatelessWidget {
  const _TrackChips({required this.shown, required this.onToggle});

  final Set<CalendarTrack> shown;
  final ValueChanged<CalendarTrack> onToggle;

  @override
  Widget build(BuildContext context) {
    final colors = context.financeColors;
    Color colorOf(CalendarTrack track) => switch (track) {
      CalendarTrack.commitments => _commitmentColor,
      CalendarTrack.income => colors.income,
      CalendarTrack.spending => colors.expense,
    };
    return Wrap(
      spacing: 8,
      children: [
        for (final track in CalendarTrack.values)
          FilterChip(
            avatar: Icon(Icons.circle, size: 12, color: colorOf(track)),
            label: Text(track.label),
            selected: shown.contains(track),
            onSelected: (_) => onToggle(track),
          ),
      ],
    );
  }
}

class _MonthGrid extends StatelessWidget {
  const _MonthGrid({
    required this.month,
    required this.today,
    required this.selected,
    required this.byDay,
    required this.onSelect,
  });

  final DateTime month;
  final DateTime today;
  final DateTime selected;
  final Map<DateTime, List<CalendarEvent>> byDay;
  final ValueChanged<DateTime> onSelect;

  static const _weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

  @override
  Widget build(BuildContext context) {
    final days = calendarGridDays(month);
    final scheme = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Padding(
        padding: const EdgeInsets.all(8),
        child: Column(
          children: [
            Row(
              children: [
                for (final name in _weekdays)
                  Expanded(
                    child: Center(
                      child: Text(
                        name,
                        style: Theme.of(context).textTheme.labelSmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 4),
            for (var week = 0; week < days.length ~/ 7; week++)
              Row(
                children: [
                  for (final day in days.sublist(week * 7, week * 7 + 7))
                    Expanded(
                      child: _DayCell(
                        day: day,
                        inMonth: day.month == month.month,
                        isToday: day == today,
                        isSelected: day == selected,
                        events: byDay[day] ?? const [],
                        onTap: () => onSelect(day),
                      ),
                    ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

class _DayCell extends StatelessWidget {
  const _DayCell({
    required this.day,
    required this.inMonth,
    required this.isToday,
    required this.isSelected,
    required this.events,
    required this.onTap,
  });

  final DateTime day;
  final bool inMonth;
  final bool isToday;
  final bool isSelected;
  final List<CalendarEvent> events;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final colors = context.financeColors;

    final overdue = events.any(
      (e) =>
          e.kind == CalendarEventKind.commitmentDue &&
          e.status == ScheduleStatus.overdue,
    );
    final dots = <Color>[
      if (events.any((e) => e.track == CalendarTrack.commitments))
        overdue ? scheme.error : _commitmentColor,
      if (events.any((e) => e.track == CalendarTrack.income)) colors.income,
      if (events.any((e) => e.track == CalendarTrack.spending)) colors.expense,
    ];

    final textColor = isSelected
        ? scheme.onPrimary
        : inMonth
        ? scheme.onSurface
        : scheme.onSurfaceVariant.withValues(alpha: 0.5);
    return Semantics(
      label: formatShortDate(day),
      button: true,
      selected: isSelected,
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: SizedBox(
          height: 54,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                width: 30,
                height: 30,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: isSelected ? scheme.primary : Colors.transparent,
                  border: isToday && !isSelected
                      ? Border.all(color: scheme.primary, width: 1.5)
                      : null,
                ),
                child: Text(
                  '${day.day}',
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: textColor,
                    fontWeight: isToday ? FontWeight.w700 : null,
                  ),
                ),
              ),
              const SizedBox(height: 3),
              SizedBox(
                height: 6,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (final color in dots)
                      Container(
                        width: 6,
                        height: 6,
                        margin: const EdgeInsets.symmetric(horizontal: 1.5),
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: color,
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _EventTile extends StatelessWidget {
  const _EventTile({required this.event, required this.onTap});

  final CalendarEvent event;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.financeColors;
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    Widget money(Money value, MoneyTone tone) => MoneyText(
      value,
      tone: tone,
      style: textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600),
    );

    switch (event.kind) {
      case CalendarEventKind.commitmentDue:
        final overdue = event.status == ScheduleStatus.overdue;
        return RowTile(
          leading: IconTile(
            icon: Icons.event_repeat,
            color: overdue ? scheme.error : _commitmentColor,
          ),
          title: event.title,
          subtitle: 'Commitment · ${event.status?.label ?? 'Due'}',
          subtitleColor: overdue ? scheme.error : null,
          trailing: money(-event.outstanding, MoneyTone.expense),
          onTap: onTap,
        );
      case CalendarEventKind.incomeExpected:
        final overdue = event.status == ScheduleStatus.overdue;
        return RowTile(
          leading: IconTile(icon: Icons.savings_outlined, color: colors.income),
          title: event.title,
          subtitle: overdue
              ? 'Expected income · Not received yet'
              : 'Expected income',
          subtitleColor: overdue ? scheme.error : null,
          trailing: money(event.amount, MoneyTone.income),
          onTap: onTap,
        );
      case CalendarEventKind.transaction:
        final type = event.txType ?? TxType.expense;
        final (shown, tone) = switch (type) {
          TxType.income => (event.amount, MoneyTone.income),
          TxType.expense => (-event.amount, MoneyTone.expense),
          TxType.transfer => (event.amount, MoneyTone.transfer),
        };
        return RowTile(
          leading: type == TxType.transfer
              ? IconTile(icon: Icons.swap_horiz, color: colors.transfer)
              : CategoryTile(
                  colorValue: event.categoryColor,
                  iconKey: event.categoryIconKey,
                ),
          title: event.title,
          subtitle: type == TxType.transfer
              ? 'Transfer'
              : (event.categoryName ?? 'Uncategorised'),
          trailing: money(shown, tone),
          onTap: onTap,
        );
    }
  }
}
