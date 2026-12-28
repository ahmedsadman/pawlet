# Expense categories, Stats and manual entry

Pawlet tracks money from SMS, and this feature adds *what it was spent on*. Categories apply to
expenses only; income never has one.

## Tabs

The bottom bar is Home (formerly Finance), Stats, Messages, Settings.

## Categories

- Eight defaults ship with every install; they can be renamed, recolored, re-iconed and deleted like
  any other.
- Every category has a name, a colour and an icon. The icon catalogue (64 icons, grouped for the
  picker) lives in `lib/theme/category_icons.dart`; a category with no chosen or an unrecognised
  icon shows the fallback icon. Icons appear on the category grid, transaction rows, the spending
  donut and its list, and pairing cards.
- Manage them in Settings → Expense Categories (`lib/ui/settings/expense_categories_page.dart`):
  add, rename, recolor (theme colors or a full picker with a hex field), pick an icon and delete.
  Deleting unlinks the category from its transactions, which become uncategorized, and forgets the
  learned rules that pointed at it.
- Storage and rules live in `lib/data/categories_repository.dart`; the seed colors and icons and
  the accent pool are in `lib/theme/category_palette.dart`. The upgrade to schema 13 adds the icon
  column and gives each default category (matched by name, ignoring case) its icon unless it
  already has a non-fallback one. The upgrade to schema 14 adds Restaurants and Shopping for existing
  installs (skipping any name already present) and gives only those two their icons.
- Long-press a transaction on Home to open the edit sheet
  (`lib/ui/widgets/finance/edit_transaction_sheet.dart`). Like the add sheet it has two steps:
  amount, type, day and note first (the note is editable on every row, SMS ones included), then, for rows that can carry a category, a category grid (tap the
  selected cell to clear it; "+ New" creates one on the spot).
  The amount opens as a card; tapping it shows the same calculator keypad as the add sheet. The
  first digit typed replaces the saved amount, while an operator continues from it (`+ 40` on 350
  gives 390). An amount that ends up as the same number is saved unchanged. The note is a pill,
  like on the add sheet, and the bank (when there is one) is a read-only line above the amount.
  The day sits in a pill beside the note, shared with the add sheet
  (`lib/ui/widgets/finance/date_pill.dart`). Manual entries can move to another day (the time of
  day is kept); SMS rows show their day greyed out, since it comes from the message.
- A row can carry a category only if it is an expense, or a manual entry with no bank marked as a
  transfer. Anything that stops being categorizable loses its category in the same write:
  changing it to income, changing an SMS row to transfer, automatic pairing and an accepted
  pairing review (see [Matching](matching.md), [Pairing Review](pairing-review.md)).
  SMS rows with no known bank show the sender on the edit sheet's bank line.

## Automatic categories

Pawlet learns from the categories you pick on SMS expenses and applies them to later messages.

- **Key.** `lib/services/categorization/category_key.dart` turns a message body into a key: it is
  lowercased, then URLs, dates, am/pm and every word containing a digit are dropped, so messages
  from the same merchant share a key. A message with no words left has no key and is never learned
  from or auto-categorized.
- **Applying.** When a new SMS expense is written (`lib/services/finance/finance_writer.dart`) its
  key is looked up in the learned rules (`lib/data/category_rules.dart`, table `category_rules`).
  A hit sets the category and marks the row as automatic. Income, transfers and rows with no rule
  stay uncategorized. A rule whose category no longer exists is ignored. The writer reads the
  Auto-categorize switch (below) on every write: when it is off nothing is filled in.
- **Learning.** Saving an SMS expense in the edit sheet (`FinanceRepository.updateTransaction` in
  `lib/data/finance_repository.dart`) takes ownership of the row, clearing the automatic mark. The
  rule for its key is set to the saved category when you changed the category, or when you saved an
  automatic row as it was (confirming it). Clearing the category removes the rule if it still points
  at the old category. Manual entries never teach. A blocked key (below) never teaches either.
- **Startup pass.** `lib/services/categorization/category_learning.dart` runs once after the update
  (started from `lib/main.dart`): for each key, the category you used most on existing SMS expenses
  wins, ties going to the newest transaction. Rules already present are kept. It runs again if
  `kCategoryKeyVersion` changed, discarding the old rules first. It skips blocked keys, and on a key
  version change it first recomputes each block's key from its stored message. A failure is retried
  next launch.
- **In the UI.** Automatic rows show a sparkle marker on their meta line
  (`lib/ui/widgets/finance/transaction_row.dart`). The edit sheet says "Set automatically" and
  explains the pick while the category is unchanged. Changing a row's type to a non-categorizable
  one, pairing it as a transfer, deleting its category or restoring it into a missing category
  clears both the category and the automatic mark.
- **Blocking a template.** On an automatic row the edit sheet offers "Don't auto-categorize messages
  like this". It is applied when you tap Save (Undo before that cancels it). Tapping it clears the
  selection in the sheet; a category you pick before saving is saved as your own choice. The key goes into the `category_blocks` table
  (`lib/data/category_blocks.dart`) together with the message it came from, and the key's learned
  rule is deleted; a blocked key never has a rule and is never learned from. The edit sheet of a
  row whose template is blocked says "Messages like this aren't auto-categorized" with a link to the
  Blocked templates page.
- **Settings → Auto-categorize** (`lib/ui/settings_page.dart`) holds the **Auto-categorize
  expenses** switch (on by default). Off stops new messages being filled in automatically; learning
  from your edits continues, so turning it back on uses what you taught meanwhile. Below it,
  **Blocked templates** (`lib/ui/settings/blocked_templates_page.dart`) lists each blocked template
  with its sample message and an Unblock button (with a short Undo). Unblocking lets the template be
  learned from your next edit; it does not restore the deleted rule.
- Automatically categorized rows count as categorized, so they do not trigger the Home reminder.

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
   The amount is typed on a calculator keypad (`lib/ui/widgets/finance/amount_keypad.dart`), not
   the phone keyboard: `+ − × ÷` work with the usual precedence, the expression shows above its
   live result, and the result is what gets saved (rules in `lib/utils/amount_expression.dart`).
   Date and note sit under the keypad as small pills. Tapping the note pill hides the keypad and
   opens the phone keyboard for the note; the keyboard's done key, or tapping the amount (which stays as it was above the keypad),
   brings the keypad back.
2. For expenses: pick a category from the grid, and optionally switch on **Mark as transfer**,
   which keeps the entry out of income and expense totals. Use it for spending cash that an ATM withdrawal
   already counted. The switch remembers its last position.

Rows on Home lead with the category icon, or a source icon when uncategorized (a pencil for
manual entries). Their title is the note, else the category name, else "Manual entry". They are
never auto-paired as transfers. An SMS row with a note is titled by it, with the sender on the second line.
When sorted by date, the list is grouped by day (`lib/ui/widgets/finance/transactions_section.dart`,
`lib/ui/widgets/finance/day_header.dart`), each header showing a quiet net for that day. Amount sorts
are a flat list. Rows have no dividers.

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

These are backed up (see [Backup & Restore](backup-restore.md)):

- categories
- each transaction's category, note and automatic mark
- the learned rules
- the blocked templates
- the Auto-categorize switch

## Constants (snapshot, verify in source)

| Constant | Value | Source |
|---|---|---|
| Schema version | 16 | `lib/data/database.dart` |
| Category key version (`kCategoryKeyVersion`) | 1 | `lib/services/categorization/category_key.dart` |
| Auto-categorize preference | `auto_categorize_enabled` (default on) | `lib/data/settings_repository.dart` |
| Blocked templates table | `category_blocks` | `lib/data/database.dart` |
| Popup flag | `app_meta` key `feature_popup_pending` | `lib/data/database.dart` |
| Default categories (icon key) | Grocery (`shopping_cart`), Restaurants (`restaurant`), Shopping (`shopping_bag`), Bills & Fees (`receipt_long`), Transportation (`directions_car`), Entertainment (`movie`), Health (`local_hospital`), Donation (`volunteer_activism`) | `lib/theme/category_palette.dart` |
| Fallback icon key | `category` | `lib/theme/category_palette.dart` |
| Category name max length | 24 | `lib/data/categories_repository.dart` |
| Note max length | 100 | `lib/models/finance/transaction.dart` |
| Reminder date window for new rows | 3 days before the last visit | `lib/data/finance_repository.dart` |
