import 'package:finance_planner/core/widgets/list_widgets.dart';
import 'package:finance_planner/core/widgets/menu_group.dart';
import 'package:finance_planner/features/categories/data/category_repository.dart';
import 'package:finance_planner/features/categories/domain/category.dart';
import 'package:finance_planner/features/categories/presentation/category_editor_sheet.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

class CategoriesScreen extends ConsumerStatefulWidget {
  const CategoriesScreen({super.key});

  @override
  ConsumerState<CategoriesScreen> createState() => _CategoriesScreenState();
}

class _CategoriesScreenState extends ConsumerState<CategoriesScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabs;

  @override
  void initState() {
    super.initState();
    _tabs = TabController(length: CategoryKind.values.length, vsync: this);
  }

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  CategoryKind get _currentKind => CategoryKind.values[_tabs.index];

  Future<void> _openEditor(CategoryKind kind, [FinanceCategory? category]) {
    return showModalBottomSheet<void>(
      useRootNavigator: true,
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => CategoryEditorSheet(kind: kind, category: category),
    );
  }

  @override
  Widget build(BuildContext context) {
    final categories = ref.watch(categoriesProvider);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Categories'),
        bottom: TabBar(
          controller: _tabs,
          tabs: [for (final kind in CategoryKind.values) Tab(text: kind.label)],
        ),
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _openEditor(_currentKind),
        icon: const Icon(Icons.add),
        label: const Text('New category'),
      ),
      body: categories.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, stack) =>
            const Center(child: Text('Categories could not be loaded.')),
        data: (all) => TabBarView(
          controller: _tabs,
          children: [
            for (final kind in CategoryKind.values)
              _KindList(
                kind: kind,
                all: all,
                onTap: (category) => _openEditor(kind, category),
              ),
          ],
        ),
      ),
    );
  }
}

class _KindList extends StatelessWidget {
  const _KindList({required this.kind, required this.all, required this.onTap});

  final CategoryKind kind;
  final List<FinanceCategory> all;
  final void Function(FinanceCategory category) onTap;

  @override
  Widget build(BuildContext context) {
    final ofKind = [
      for (final c in all)
        if (c.kind == kind) c,
    ];
    final topLevel = [
      for (final c in ofKind)
        if (!c.isSubcategory) c,
    ];
    if (topLevel.isEmpty) {
      return EmptyState(
        icon: Icons.category_outlined,
        title: 'No ${kind.label.toLowerCase()} categories yet.',
      );
    }
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
      children: [
        for (final parent in topLevel)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: MenuGroup(
              dividerIndent: RowTile.dividerIndent,
              children: [
                _tile(context, parent, indent: false),
                for (final child in ofKind.where(
                  (c) => c.parentId == parent.id,
                ))
                  _tile(context, child, indent: true),
              ],
            ),
          ),
      ],
    );
  }

  Widget _tile(
    BuildContext context,
    FinanceCategory category, {
    required bool indent,
  }) {
    return RowTile(
      leftPadding: indent ? 40 : 16,
      leading: CategoryTile(
        colorValue: category.colorValue,
        iconKey: category.iconKey,
        size: indent ? 32 : 40,
      ),
      title: category.name,
      onTap: () => onTap(category),
    );
  }
}
