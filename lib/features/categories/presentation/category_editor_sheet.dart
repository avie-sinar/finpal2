import 'package:finance_planner/core/errors/result.dart';
import 'package:finance_planner/core/widgets/category_icons.dart';
import 'package:finance_planner/core/widgets/feedback.dart';
import 'package:finance_planner/features/categories/data/category_repository.dart';
import 'package:finance_planner/features/categories/domain/category.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// Creates a category of [kind], or edits [category].
class CategoryEditorSheet extends ConsumerStatefulWidget {
  const CategoryEditorSheet({required this.kind, this.category, super.key});

  final CategoryKind kind;
  final FinanceCategory? category;

  @override
  ConsumerState<CategoryEditorSheet> createState() =>
      _CategoryEditorSheetState();
}

class _CategoryEditorSheetState extends ConsumerState<CategoryEditorSheet> {
  late final TextEditingController _name;
  String? _parentId;
  String? _iconKey;
  int? _color;
  String? _error;
  String? _nameError;
  String? _parentError;
  bool _busy = false;

  bool get _editing => widget.category != null;

  @override
  void initState() {
    super.initState();
    final category = widget.category;
    _name = TextEditingController(text: category?.name ?? '');
    _parentId = category?.parentId;
    _iconKey = category?.iconKey;
    _color = category?.colorValue;
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  /// Puts a failure under the field it is about, or at the bottom if it is
  /// not about one.
  void _showFailure(Failure failure) {
    _busy = false;
    final message = failure.message;
    final lower = message.toLowerCase();
    if (failure is ValidationFailure || failure is ConflictFailure) {
      if (lower.contains('parent') || lower.contains('subcategor')) {
        _parentError = message;
      } else {
        _nameError = message;
      }
    } else if (failure is NotFoundFailure && lower.contains('parent')) {
      _parentError = message;
    } else {
      _error = message;
    }
  }

  Future<void> _save() async {
    setState(() {
      _busy = true;
      _error = null;
      _nameError = null;
      _parentError = null;
    });
    final repository = ref.read(categoryRepositoryProvider);
    final result = _editing
        ? await repository.update(
            widget.category!.id,
            name: _name.text,
            parentId: _parentId,
            colorValue: _color,
            iconKey: _iconKey,
          )
        : await repository.create(
            name: _name.text,
            kind: widget.kind,
            parentId: _parentId,
            colorValue: _color,
            iconKey: _iconKey,
          );
    if (!mounted) return;
    result.when(
      ok: (_) => Navigator.of(context).pop(),
      err: (failure) => setState(() => _showFailure(failure)),
    );
  }

  Future<void> _delete() async {
    final confirmed = await confirmAction(
      context,
      title: 'Delete category?',
      message: 'This removes the category from your list.',
      confirmLabel: 'Delete',
    );
    if (!confirmed || !mounted) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final result = await ref
        .read(categoryRepositoryProvider)
        .delete(widget.category!.id);
    if (!mounted) return;
    result.when(
      ok: (_) => Navigator.of(context).pop(),
      err: (failure) => setState(() {
        _busy = false;
        _error = failure.message;
      }),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final all = ref.watch(categoriesProvider).value ?? const [];
    final parents = [
      for (final candidate in all)
        if (candidate.kind == widget.kind &&
            !candidate.isSubcategory &&
            candidate.id != widget.category?.id)
          candidate,
    ];
    final hasChildren =
        _editing &&
        all.any((candidate) => candidate.parentId == widget.category!.id);

    return Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(context).viewInsets.bottom,
      ),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              _editing
                  ? 'Edit ${widget.kind.label.toLowerCase()} category'
                  : 'New ${widget.kind.label.toLowerCase()} category',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _name,
              autofocus: !_editing,
              textCapitalization: TextCapitalization.sentences,
              maxLength: 80,
              onChanged: (_) => setState(() => _nameError = null),
              decoration: InputDecoration(
                errorText: _nameError,
                labelText: 'Name',
              ),
            ),
            if (!hasChildren && parents.isNotEmpty) ...[
              const SizedBox(height: 8),
              DropdownButtonFormField<String?>(
                key: ValueKey('parent-$_parentId'),
                initialValue: _parentId,
                decoration: InputDecoration(
                  labelText: 'Inside',
                  errorText: _parentError,
                ),
                items: [
                  const DropdownMenuItem<String?>(
                    value: null,
                    child: Text('Nothing (top level)'),
                  ),
                  for (final parent in parents)
                    DropdownMenuItem<String?>(
                      value: parent.id,
                      child: Text(parent.name),
                    ),
                ],
                onChanged: (value) => setState(() {
                  _parentId = value;
                  _parentError = null;
                }),
              ),
            ],
            const SizedBox(height: 16),
            Text('Icon', style: Theme.of(context).textTheme.labelLarge),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final entry in categoryIconOptions.entries)
                  Semantics(
                    label: entry.key.replaceAll('_', ' '),
                    selected: _iconKey == entry.key,
                    button: true,
                    child: InkResponse(
                      onTap: () => setState(() => _iconKey = entry.key),
                      child: Container(
                        width: 44,
                        height: 44,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: _iconKey == entry.key
                              ? scheme.primaryContainer
                              : scheme.surfaceContainerHighest,
                        ),
                        child: Icon(entry.value, size: 22),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 16),
            Text('Colour', style: Theme.of(context).textTheme.labelLarge),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final value in categoryColorOptions)
                  Semantics(
                    label: 'Colour option',
                    selected: _color == value,
                    button: true,
                    child: InkResponse(
                      onTap: () => setState(() => _color = value),
                      child: Container(
                        width: 36,
                        height: 36,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: Color(value),
                          border: _color == value
                              ? Border.all(color: scheme.onSurface, width: 3)
                              : null,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            if (_error != null) ...[
              const SizedBox(height: 12),
              Text(_error!, style: TextStyle(color: scheme.error)),
            ],
            const SizedBox(height: 20),
            Row(
              children: [
                if (_editing)
                  TextButton(
                    onPressed: _busy ? null : _delete,
                    child: Text(
                      'Delete',
                      style: TextStyle(color: scheme.error),
                    ),
                  ),
                const Spacer(),
                TextButton(
                  onPressed: _busy ? null : () => Navigator.of(context).pop(),
                  child: const Text('Cancel'),
                ),
                const SizedBox(width: 8),
                FilledButton(
                  onPressed: _busy ? null : _save,
                  child: const Text('Save'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
