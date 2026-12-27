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
