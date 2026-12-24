import 'package:drift/drift.dart';
import 'package:finance_planner/core/database/app_database.dart';
import 'package:finance_planner/core/database/database_provider.dart';
import 'package:finance_planner/core/database/tables/common.dart';
import 'package:finance_planner/core/errors/result.dart';
import 'package:finance_planner/features/categories/domain/category.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class CategoryRepository {
  CategoryRepository(this._db);

  final AppDatabase _db;

  /// Every live category, ordered for display.
  Stream<List<FinanceCategory>> watchAll() {
    final query = _db.select(_db.categories)
      ..where((c) => c.deletedAt.isNull())
      ..orderBy([
        (c) => OrderingTerm.asc(c.sortOrder),
        (c) => OrderingTerm.asc(c.name),
      ]);
    return query.watch().map((rows) => rows.map(_fromRow).toList());
  }

  Future<List<FinanceCategory>> getAll() => watchAll().first;

  Future<Result<FinanceCategory>> create({
    required String name,
    required CategoryKind kind,
    String? parentId,
    int? colorValue,
    String? iconKey,
  }) async {
    final cleaned = name.trim();
    final failure = await _validate(
      name: cleaned,
      kind: kind,
      parentId: parentId,
      excludeId: null,
    );
    if (failure != null) return Result.err(failure);

    final id = newId();
    final order = await _nextSortOrder();
    await _db
        .into(_db.categories)
        .insert(
          CategoriesCompanion.insert(
            id: Value(id),
            name: cleaned,
            kind: kind.name,
            parentId: Value(parentId),
            colorValue: Value(colorValue),
            iconKey: Value(iconKey),
            sortOrder: Value(order),
          ),
        );
    return Result.ok(await _get(id));
  }

  /// Renames or restyles a category. The kind never changes after creation,
  /// because existing transactions were validated against it.
  Future<Result<FinanceCategory>> update(
    String id, {
    required String name,
    String? parentId,
    int? colorValue,
    String? iconKey,
  }) async {
    final existing = await _find(id);
    if (existing == null) {
      return const Result.err(
        NotFoundFailure('That category no longer exists'),
      );
    }
    final cleaned = name.trim();
    final failure = await _validate(
      name: cleaned,
      kind: CategoryKind.fromDb(existing.kind),
      parentId: parentId,
      excludeId: id,
    );
    if (failure != null) return Result.err(failure);

    await (_db.update(_db.categories)..where((c) => c.id.equals(id))).write(
      CategoriesCompanion(
        name: Value(cleaned),
        parentId: Value(parentId),
        colorValue: Value(colorValue),
        iconKey: Value(iconKey),
        updatedAt: Value(nowUtcMillis()),
        rev: Value(existing.rev + 1),
      ),
    );
    return Result.ok(await _get(id));
  }

  /// Removes a category that nothing refers to. A category that is in use is
  /// kept, so history never loses its labels.
  Future<Result<void>> delete(String id) async {
    final existing = await _find(id);
    if (existing == null) {
      return const Result.err(
        NotFoundFailure('That category no longer exists'),
      );
    }
    final usage = await _usageCount(id);
    if (usage > 0) {
      return const Result.err(
        ConflictFailure(
          'This category is still used by other records, so it cannot be '
          'deleted. You can rename it instead.',
        ),
      );
    }
    final now = nowUtcMillis();
    await (_db.update(_db.categories)..where((c) => c.id.equals(id))).write(
      CategoriesCompanion(
        deletedAt: Value(now),
        updatedAt: Value(now),
        rev: Value(existing.rev + 1),
      ),
    );
    return const Result.ok(null);
  }

  /// Number of live records (including subcategories) that use [id].
  Future<int> _usageCount(String id) async {
    final rows = await _db
        .customSelect(
          'SELECT '
          '(SELECT COUNT(*) FROM transactions WHERE category_id = ? '
          '  AND deleted_at IS NULL) + '
          '(SELECT COUNT(*) FROM transaction_items WHERE category_id = ? '
          '  AND deleted_at IS NULL) + '
          '(SELECT COUNT(*) FROM commitments WHERE category_id = ? '
          '  AND deleted_at IS NULL) + '
          '(SELECT COUNT(*) FROM budget_categories WHERE category_id = ? '
          '  AND deleted_at IS NULL) + '
          '(SELECT COUNT(*) FROM planned_expenses WHERE category_id = ? '
          '  AND deleted_at IS NULL) + '
          '(SELECT COUNT(*) FROM categories WHERE parent_id = ? '
          '  AND deleted_at IS NULL) AS used',
          variables: [for (var i = 0; i < 6; i++) Variable.withString(id)],
        )
        .get();
    return rows.single.data['used']! as int;
  }

  Future<Failure?> _validate({
    required String name,
    required CategoryKind kind,
    required String? parentId,
    required String? excludeId,
  }) async {
    if (name.isEmpty) return const ValidationFailure('Enter a category name');
    if (name.length > 80) {
      return const ValidationFailure('Use 80 characters or fewer');
    }
    if (parentId != null) {
      if (parentId == excludeId) {
        return const ValidationFailure('A category cannot be its own parent');
      }
      final parent = await _find(parentId);
      if (parent == null) {
        return const NotFoundFailure('The parent category no longer exists');
      }
      if (parent.kind != kind.name) {
        return const ValidationFailure(
          'A subcategory must have the same type as its parent',
        );
      }
      if (parent.parentId != null) {
        return const ValidationFailure(
          'Subcategories can only be one level deep',
        );
      }
      if (excludeId != null && await _hasChildren(excludeId)) {
        return const ValidationFailure(
          'A category with subcategories cannot become a subcategory',
        );
      }
    }
    final duplicates = await _db
        .customSelect(
          'SELECT COUNT(*) AS c FROM categories '
          'WHERE deleted_at IS NULL AND kind = ? AND LOWER(name) = LOWER(?) '
          "AND COALESCE(parent_id, '') = ? AND id <> ?",
          variables: [
            Variable.withString(kind.name),
            Variable.withString(name),
            Variable.withString(parentId ?? ''),
            Variable.withString(excludeId ?? ''),
          ],
        )
        .get();
    if ((duplicates.single.data['c']! as int) > 0) {
      return const ConflictFailure(
        'You already have a category with that name',
      );
    }
    return null;
  }

  Future<bool> _hasChildren(String id) async {
    final rows = await _db
        .customSelect(
          'SELECT COUNT(*) AS c FROM categories '
          'WHERE parent_id = ? AND deleted_at IS NULL',
          variables: [Variable.withString(id)],
        )
        .get();
    return (rows.single.data['c']! as int) > 0;
  }

  Future<int> _nextSortOrder() async {
    final rows = await _db
        .customSelect(
          'SELECT COALESCE(MAX(sort_order), 0) + 1 AS n FROM categories',
        )
        .get();
    return rows.single.data['n']! as int;
  }

  Future<Category?> _find(String id) {
    return (_db.select(
      _db.categories,
    )..where((c) => c.id.equals(id) & c.deletedAt.isNull())).getSingleOrNull();
  }

  Future<FinanceCategory> _get(String id) async {
    final row = await (_db.select(
      _db.categories,
    )..where((c) => c.id.equals(id))).getSingle();
    return _fromRow(row);
  }

  FinanceCategory _fromRow(Category row) => FinanceCategory(
    id: row.id,
    name: row.name,
    kind: CategoryKind.fromDb(row.kind),
    parentId: row.parentId,
    colorValue: row.colorValue,
    iconKey: row.iconKey,
    sortOrder: row.sortOrder,
    isDefault: row.isDefault,
  );
}

final categoryRepositoryProvider = Provider<CategoryRepository>(
  (ref) => CategoryRepository(ref.watch(appDatabaseProvider)),
);

final categoriesProvider = StreamProvider<List<FinanceCategory>>(
  (ref) => ref.watch(categoryRepositoryProvider).watchAll(),
);
