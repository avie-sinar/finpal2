enum CategoryKind {
  income,
  expense,
  commitment;

  String get label => switch (this) {
        CategoryKind.income => 'Income',
        CategoryKind.expense => 'Expense',
        CategoryKind.commitment => 'Commitment',
      };

  static CategoryKind fromDb(String value) =>
      CategoryKind.values.firstWhere((kind) => kind.name == value);
}

/// A way of grouping transactions. Subcategories are one level deep.
class FinanceCategory {
  const FinanceCategory({
    required this.id,
    required this.name,
    required this.kind,
    required this.sortOrder,
    required this.isDefault,
    this.parentId,
    this.colorValue,
    this.iconKey,
  });

  final String id;
  final String name;
  final CategoryKind kind;
  final String? parentId;
  final int? colorValue;
  final String? iconKey;
  final int sortOrder;
  final bool isDefault;

  bool get isSubcategory => parentId != null;
}
