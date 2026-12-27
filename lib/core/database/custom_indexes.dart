/// Indexes that Drift's table DSL cannot express (partial unique indexes) plus
/// the query indexes from the architecture proposal.
///
/// Partial unique indexes use `WHERE deleted_at IS NULL` so a soft-deleted
/// row does not block re-creating the same logical record.
const List<String> customIndexStatements = [
  'CREATE UNIQUE INDEX uq_app_files_path ON app_files (relative_path)',
  'CREATE UNIQUE INDEX uq_commitment_schedules_due '
      'ON commitment_schedules (commitment_id, due_date) '
      'WHERE deleted_at IS NULL',
  'CREATE UNIQUE INDEX uq_commitment_payments_transaction '
      'ON commitment_payments (transaction_id) WHERE deleted_at IS NULL',
  'CREATE UNIQUE INDEX uq_income_schedules_due '
      'ON income_schedules (income_id, due_date) WHERE deleted_at IS NULL',
  'CREATE UNIQUE INDEX uq_income_schedules_transaction '
      'ON income_schedules (transaction_id) '
      'WHERE transaction_id IS NOT NULL AND deleted_at IS NULL',
  'CREATE UNIQUE INDEX uq_budget_categories_pair '
      'ON budget_categories (budget_id, category_id) WHERE deleted_at IS NULL',
  'CREATE UNIQUE INDEX uq_monthly_plans_month '
      'ON monthly_plans (month) WHERE deleted_at IS NULL',
  'CREATE UNIQUE INDEX uq_transaction_documents_pair '
      'ON transaction_documents (transaction_id, document_id) '
      'WHERE deleted_at IS NULL',
  'CREATE UNIQUE INDEX uq_document_labels_name '
      'ON document_labels (name COLLATE NOCASE) WHERE deleted_at IS NULL',
  'CREATE UNIQUE INDEX uq_document_label_links_pair '
      'ON document_label_links (document_id, label_id) '
      'WHERE deleted_at IS NULL',
  'CREATE UNIQUE INDEX uq_application_preferences_key '
      'ON application_preferences ("key") WHERE deleted_at IS NULL',
  'CREATE UNIQUE INDEX uq_notification_settings_kind '
      'ON notification_settings (kind) WHERE deleted_at IS NULL',
  'CREATE INDEX idx_transactions_date ON transactions (occurred_on)',
  'CREATE INDEX idx_transactions_category_date '
      'ON transactions (category_id, occurred_on)',
  'CREATE INDEX idx_transactions_account_date '
      'ON transactions (account_id, occurred_on)',
  'CREATE INDEX idx_transaction_items_parent '
      'ON transaction_items (transaction_id, position)',
  'CREATE INDEX idx_documents_number ON documents (document_number)',
  'CREATE INDEX idx_documents_hash ON documents (content_hash)',
  'CREATE INDEX idx_commitment_schedules_due '
      'ON commitment_schedules (due_date)',
  'CREATE INDEX idx_income_schedules_due ON income_schedules (due_date)',
  'CREATE INDEX idx_change_log_unsynced ON change_log (synced_at, created_at)',
];
