# Expense categories, Stats and manual entry

Pawlet tracks money from SMS, and this feature adds *what it was spent on*. Categories apply to
expenses only; income never has one.

## Tabs

The bottom bar is Home (formerly Finance), Stats, Messages, Settings.

## Categories

- Six defaults ship with every install; they can be renamed, recolored and deleted like any other.
- Manage them in Settings → Expense Categories (`lib/ui/settings/expense_categories_page.dart`):
  add, rename, recolor (theme colors or a full picker with a hex field) and delete. Deleting
  unlinks the category from its transactions, which become uncategorized.
- Storage and rules live in `lib/data/categories_repository.dart`; the seed colors and the
  accent pool are in `lib/theme/category_palette.dart`.
- Long-press a transaction on Home to open the edit sheet. A scrolling chip row sets the category
  (tap the selected chip to clear it; "+ New" creates one on the spot). The sheet is in
  `lib/ui/widgets/finance/transactions_section.dart`.
- A row can carry a category only if it is an expense, or a manual entry with no bank marked as a
  transfer. Anything that stops being categorizable loses its category in the same write:
  changing it to income, changing an SMS row to transfer, automatic pairing and an accepted
  pairing review (see [Matching](matching.md), [Pairing Review](pairing-review.md)).
  SMS rows with no known bank still show the sender as "Bank" in the edit sheet.

## Stats tab

`lib/ui/stats_page.dart` shows two cards, each with its own remembered date range:

1. **Summary Graph** (`lib/ui/widgets/finance/summary_graph_card.dart`): monthly income vs expense.
   Holding a point shows that month and both amounts.
2. **Spending Behavior**: a donut of categorized spending. Tapping a slice or list row highlights
   it; the list below shows share and amount per category. Only categorized expenses count, so
   leave a cash withdrawal uncategorized and log what you spend with that cash as manual entries.

## Manual entry

The + button on Home opens a two-step sheet (`lib/ui/widgets/finance/transaction_entry_sheet.dart`).
No bank is needed.

1. Income or Expense, amount, optional note, date. Income saves right here.
2. For expenses: pick a category, and optionally switch on **Mark as transfer**, which keeps the
   entry out of income and expense totals. Use it for spending cash that an ATM withdrawal
   already counted. The switch remembers its last position.

Manual entries show a pencil icon on Home. Their title is the note, else the category name, else
"Manual entry". They are never auto-paired as transfers.

## Reminder and popup

- When the app is unlocked and Home is on screen (launch, switching to Home, unlock, resume),
  Pawlet counts SMS expenses that arrived since the last Home visit and are still uncategorized.
  If there are any, a snackbar offers **Categorize**, which scrolls to the transactions list,
  widens the date range if needed and clears a type filter that hides expenses. On resume the
  check first waits for the re-lock decision, and nothing is recorded if Home leaves the screen
  mid-check. While the "What's new" dialog is pending nothing is recorded or shown; once it
  closes the check runs again and, with no earlier visit stored, only records this one. Manual
  entries never trigger it.
- Upgrading users see a one-time "What's new" dialog (`lib/ui/feature_popup.dart`), flagged by the
  database upgrade. Fresh installs never see it.

## Backup

Categories and each transaction's category and note are backed up; see
[Backup & Restore](backup-restore.md).

## Constants (snapshot, verify in source)

| Constant | Value | Source |
|---|---|---|
| Schema version | 12 | `lib/data/database.dart` |
| Popup flag | `app_meta` key `feature_popup_pending` | `lib/data/database.dart` |
| Default categories | Grocery, Bills & Fees, Transportation, Entertainment, Health, Donation | `lib/theme/category_palette.dart` |
| Category name max length | 24 | `lib/data/categories_repository.dart` |
| Note max length | 100 | `lib/models/finance/transaction.dart` |
| Reminder date window for new rows | 3 days before the last visit | `lib/data/finance_repository.dart` |
