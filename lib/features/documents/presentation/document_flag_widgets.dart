import 'package:finance_planner/core/dates/local_date.dart';
import 'package:finance_planner/core/widgets/date_field.dart';
import 'package:finance_planner/features/documents/domain/document_models.dart';
import 'package:material_ui/material_ui.dart';

IconData documentFlagIcon(DocumentFlag flag) => switch (flag) {
  DocumentFlag.tax => Icons.account_balance_outlined,
  DocumentFlag.returnPolicy => Icons.assignment_return_outlined,
  DocumentFlag.warranty => Icons.verified_user_outlined,
  DocumentFlag.split => Icons.call_split,
  DocumentFlag.statement => Icons.article_outlined,
  DocumentFlag.favourite => Icons.star_outline,
  DocumentFlag.reimbursable => Icons.price_check_outlined,
};

Color documentFlagColor(DocumentFlag flag) => switch (flag) {
  DocumentFlag.tax => const Color(0xFF3B82F6),
  DocumentFlag.returnPolicy => const Color(0xFFF59E0B),
  DocumentFlag.warranty => const Color(0xFF22C55E),
  DocumentFlag.split => const Color(0xFFA855F7),
  DocumentFlag.statement => const Color(0xFF64748B),
  DocumentFlag.favourite => const Color(0xFFEAB308),
  DocumentFlag.reimbursable => const Color(0xFF14B8A6),
};

IconData documentKindIcon(DocumentKind kind) => switch (kind) {
  DocumentKind.receipt => Icons.receipt_long_outlined,
  DocumentKind.invoice => Icons.description_outlined,
  DocumentKind.bill => Icons.request_quote_outlined,
  DocumentKind.other => Icons.insert_drive_file_outlined,
};

Color documentKindColor(DocumentKind kind) => switch (kind) {
  DocumentKind.receipt => const Color(0xFFEF4444),
  DocumentKind.invoice => const Color(0xFF6366F1),
  DocumentKind.bill => const Color(0xFFF97316),
  DocumentKind.other => const Color(0xFF94A3B8),
};

/// One chip to pick a document type (or "All" when [kind] is null), in the
/// same style as the label chips.
class DocumentKindChip extends StatelessWidget {
  const DocumentKindChip({
    required this.kind,
    required this.selected,
    required this.onSelected,
    super.key,
  });

  final DocumentKind? kind;
  final bool selected;
  final VoidCallback onSelected;

  @override
  Widget build(BuildContext context) {
    final kind = this.kind;
    return FilterChip(
      avatar: Icon(
        kind == null ? Icons.apps : documentKindIcon(kind),
        size: 18,
        color: kind == null
            ? Theme.of(context).colorScheme.primary
            : documentKindColor(kind),
      ),
      label: Text(kind?.label ?? 'All'),
      selected: selected,
      onSelected: (_) => onSelected(),
    );
  }
}

/// Chips to switch flags on and off, for a form.
class DocumentFlagPicker extends StatelessWidget {
  const DocumentFlagPicker({
    required this.flags,
    required this.onChanged,
    super.key,
  });

  final Set<DocumentFlag> flags;
  final ValueChanged<Set<DocumentFlag>> onChanged;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final flag in DocumentFlag.values)
          Tooltip(
            message: flag.hint,
            child: FilterChip(
              avatar: Icon(
                documentFlagIcon(flag),
                size: 18,
                color: documentFlagColor(flag),
              ),
              label: Text(flag.label),
              selected: flags.contains(flag),
              onSelected: (on) =>
                  onChanged(on ? {...flags, flag} : ({...flags}..remove(flag))),
            ),
          ),
      ],
    );
  }
}

/// Small icons for the flags a document has, for list rows.
class DocumentFlagIcons extends StatelessWidget {
  const DocumentFlagIcons(this.flags, {super.key});

  final Set<DocumentFlag> flags;

  @override
  Widget build(BuildContext context) {
    if (flags.isEmpty) return const SizedBox.shrink();
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final flag in DocumentFlag.values)
          if (flags.contains(flag))
            Padding(
              padding: const EdgeInsets.only(left: 4),
              child: Icon(
                flag == DocumentFlag.favourite
                    ? Icons.star
                    : documentFlagIcon(flag),
                size: 15,
                color: documentFlagColor(flag),
              ),
            ),
      ],
    );
  }
}

/// Colour of a deadline's status: calm, soon, or passed.
Color deadlineColor(BuildContext context, DeadlineStatus status) =>
    switch (status) {
      DeadlineStatus.later => Theme.of(context).colorScheme.onSurfaceVariant,
      DeadlineStatus.soon => const Color(0xFFF59E0B),
      DeadlineStatus.passed => Theme.of(context).colorScheme.error,
    };

/// "Warranty until 12 Mar 2027", "Return by 5 Jan" or "Warranty ended ...".
String deadlineText(DocumentDeadline deadline, DateTime today) {
  final date = formatShortDate(deadline.date);
  final passed = deadline.statusOn(today) == DeadlineStatus.passed;
  return switch (deadline.flag) {
    DocumentFlag.warranty =>
      passed ? 'Warranty ended $date' : 'Warranty until $date',
    _ => passed ? 'Return period ended $date' : 'Return by $date',
  };
}

/// The warranty and return dates, shown only for the labels that are on.
class DocumentDeadlineFields extends StatelessWidget {
  const DocumentDeadlineFields({
    required this.flags,
    required this.warrantyUntil,
    required this.returnBy,
    required this.onWarrantyChanged,
    required this.onReturnByChanged,
    super.key,
  });

  final Set<DocumentFlag> flags;
  final DateTime? warrantyUntil;
  final DateTime? returnBy;
  final ValueChanged<DateTime?> onWarrantyChanged;
  final ValueChanged<DateTime?> onReturnByChanged;

  Future<void> _pick(
    BuildContext context,
    DateTime? current,
    ValueChanged<DateTime?> onChanged,
  ) async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: current ?? now,
      firstDate: DateTime(2000),
      lastDate: DateTime(now.year + 30, 12, 31),
    );
    if (picked != null) onChanged(dateOnly(picked));
  }

  @override
  Widget build(BuildContext context) {
    final warranty = flags.contains(DocumentFlag.warranty);
    final returns = flags.contains(DocumentFlag.returnPolicy);
    if (!warranty && !returns) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Column(
        children: [
          if (warranty)
            DateField(
              label: 'Warranty until',
              value: warrantyUntil,
              placeholder: 'Not set',
              icon: documentFlagIcon(DocumentFlag.warranty),
              onTap: () => _pick(context, warrantyUntil, onWarrantyChanged),
              onClear: () => onWarrantyChanged(null),
            ),
          if (warranty && returns) const SizedBox(height: 12),
          if (returns)
            DateField(
              label: 'Return by',
              value: returnBy,
              placeholder: 'Not set',
              icon: documentFlagIcon(DocumentFlag.returnPolicy),
              onTap: () => _pick(context, returnBy, onReturnByChanged),
              onClear: () => onReturnByChanged(null),
            ),
        ],
      ),
    );
  }
}
