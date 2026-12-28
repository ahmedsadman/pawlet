# Backup & Restore

Pawlet keeps everything on-device. **Backup & Restore** (Settings → Data) lets you
move that data off the phone as a single JSON file and load it back later — onto the
same device or a fresh install.

- **Backup** opens the Android "save to" dialog, so you pick the folder and file
  name (Downloads, an SD card, or a cloud provider such as Drive). Nothing is
  written until you confirm; cancelling saves nothing.
- **Restore** reads a JSON file you pick, **replaces everything** currently on the
  device with the file's contents, then asks you to restart.

Implementation lives in `lib/services/backup_service.dart` (serialize + validate +
restore), `lib/data/settings_repository.dart` (the settings half), and
`lib/ui/backup_restore_page.dart` (the screen).

## Importing existing messages

Pawlet only sees SMS that arrive while it is installed, so a fresh install starts
empty. **Import existing messages** reads the device inbox once and back-fills
from it — offered on first unlock, and permanently under Settings → Data. It
reports how many messages it walked against how many records came out; the gap is
mostly messages that were never bank messages. Stopping mid-run keeps whatever
already landed. Implementation is in `lib/services/bulk_import/` and
`lib/ui/bulk_import_flow.dart`.

It bypasses the queue: messages are read, classified and written one at a time
behind a blocking progress window, and imported rows go straight to a finished
state so a background catch-up never picks them up.

- **On-device model only** — never the LLM. Where the live pipeline would fall
  back to the cloud, this drops the message instead.
- **Non-bank senders cost nothing.** A sender matching neither your accounts nor
  the built-in catalog is skipped with no database write.
- **Banks are created for you, cards are not** — a card is identified only by
  digits in the body, so Pawlet would be guessing. A message mentioning a *card*
  therefore creates nothing. Masking can't be the test: local deposit alerts mask
  the account in exactly a card's shape (`AC 123***456 is credited`).
- **Oldest first**, so a deposit's stored balance lands on the newest figure.
- **Matching runs once at the end**, with its usual 45-day look-back floored at
  the oldest imported record so it can reach historical rows. The ±45 day and
  ±15 min match windows themselves are unchanged.

Re-running is safe and useful. A message already captured is recognised by
sender and body within a 15-second window — wide enough to absorb the clock
difference between the live listener and the inbox — so nothing imports twice;
meanwhile anything that produced no record is retried, and records left attached
to no account are re-checked against the accounts that exist now. So the fix for
a missing card is to add it and import again with **Scan only new messages**
turned off (below). Only messages a model already judged non-financial are
skipped. Balances are the exception — the figure is not stored on the record, so a
late-attached account only picks one up from later messages.

**Scan only new messages.** Once an import has run to the end, the Settings offer
adds this switch, on by default, showing when that import started. With it on,
only inbox messages received since then are read — Android filters them, so the
rest of the inbox is never loaded — which keeps a frequent manual re-scan short.
The trade-off is that older messages left without a record are not retried. A
stopped or failed import doesn't count as the last scan, and the first-launch offer
never shows the switch. The time is kept on the device only: it is not in a backup,
and a restore clears it (see [After a restore](#after-a-restore)).

## What is and isn't included

Included:

- The four core SQLite tables — `sms_records`, `banks`, `transactions`, `bills`.
- The optional `pairing_rejections` table (exported always; restored when present;
  backups from before this table existed restore fine). See [Pairing Review](pairing-review.md).
- The `categories` table (expense categories). Exported always; on restore it is replaced only when
  the backup contains it. An older backup without it leaves the current categories untouched
  (deliberately not wiped, otherwise the user would end up with none). A backup whose category rows
  lack the `icon` column restores them with the fallback icon, then the default categories (by
  name, ignoring case) get their icons back. See
  [Expense categories](expense-categories.md).
- The `category_rules` table (learned message-key rules) and `category_key_version`, the key
  algorithm version at export. On restore the rules are used only if the backup carries them and its
  `category_key_version` equals the current one (rules whose category is missing are dropped).
  Otherwise they are discarded and rebuilt from the restored transactions. The `category_auto`
  column on `transactions` is backed up with the rows. See
  [Expense categories](expense-categories.md).
- The `category_blocks` table (templates blocked from auto-categorizing). Exported always; on restore
  it replaces the device's blocks only when the backup contains it, so an older backup keeps the
  device's current blocks. If the backup's `category_key_version` differs from the current one, the
  blocks are re-keyed from their stored messages. Afterwards any rule whose key is blocked is
  deleted.
- User settings (the Home and Stats view preferences, including the Stats range and the manual-transfer switch).

Deliberately excluded:

- **Secrets** — the app PIN and the OpenRouter API key (when using bring-your-own-key
  mode). They live in encrypted storage (`SecureStore`), never in the JSON. After
  restoring onto a fresh device you re-set the PIN and re-enter the key in Settings.
- **Install-scoped flags** — `installed_from_play` and `attestation_ineligible`. These
  describe how THIS install was delivered and whether THIS device passed attestation,
  so restoring onto another phone must not import them. The new install resolves its
  own values. See [LLM modes](llm-modes.md).
- **Operational metadata** — the `app_meta` table (e.g. the last-prune timestamp; a restore that
  discards the backup's rules clears the category-learning marker so they are rebuilt) and
  notification bookkeeping prefs. These are device-local runtime state, not user data.

## Restore is replace-all

Restore is **not** a merge. It wipes every row in the four core tables and the
`pairing_rejections` and `category_rules` tables (always, even when the backup has none; `category_blocks` is wiped only when the backup has it), then re-inserts the file's rows
**with their original IDs preserved**, all inside one database transaction. Preserving IDs
is what keeps cross-table references valid — a transaction points at its backing message
and bank, a bill at its message, a transfer at its paired transaction. Settings are
replaced too: any managed key absent from the file is reset to its default.

Because the whole DB rewrite is one transaction, a failure part-way rolls back cleanly
— you never end up with half-restored data. Settings are applied *after* that
transaction commits (SharedPreferences has no shared transaction); they're
non-referential, so this ordering is safe.

## Validation before anything is touched

A picked file is **fully validated before a single row is written**, so a bad file is
a harmless no-op — your current data is untouched. Restore rejects, with a clear
error, any file that:

- isn't valid JSON,
- isn't a JSON object at the top level,
- carries a `pawlet_backup_version` other than the supported one,
- has no `database` object, or
- is missing any of the four tables, or has a non-list where a table's rows belong.

The validation is **structural**, not a deep schema check. Once the shape is valid,
rows are inserted as-is; a row with the wrong columns or types is caught by SQLite's
own constraints inside the transaction (which then rolls back), surfacing as a generic
"restore failed" rather than a format error.

## File format

The file is a UTF-8 JSON object with this shape:

```jsonc
{
  "pawlet_backup_version": 1,            // must match the supported version
  "exported_at": 1750000000000,          // epoch ms, informational only
  "category_key_version": 1,             // optional; rules restore only if it matches the app's
  "database": {
    "sms_records":        [ /* row objects */ ],
    "banks":              [ /* row objects */ ],
    "transactions":       [ /* row objects */ ],
    "bills":              [ /* row objects */ ],
    "pairing_rejections": [ /* row objects */ ], // optional; omit or empty is fine
    "category_rules":     [ /* row objects */ ], // optional; see below
    "category_blocks":    [ /* row objects */ ]  // optional; omitted keeps the device's blocks
  },
  "settings": {                          // optional; omit to reset all settings
    "tx_type_hint_seen": true,
    "tx_sort": "amount"
  }
}
```

Rules that matter when reading or producing this file:

- The four core `database` tables must be present, each an array (empty array is fine).
  `pairing_rejections` is optional; when omitted, it is cleared on restore.
- Each row is a JSON object mapping **exact column name → value**. Column names must
  match the schema exactly; unknown columns are not tolerated (they'll fail the insert
  at restore time).
- Types follow SQLite affinity: `INTEGER` columns → JSON numbers, `TEXT` columns →
  JSON strings, nullable columns → `null` or omitted. `NOT NULL` columns must carry a
  value.
- `id` is included on every row and preserved verbatim. Cross-table references
  (`message_id`, `bank_id`, `paired_with_id`, `bill_id`) must line up with those IDs.
- The `settings` object accepts only the managed keys below; unknown keys and
  type-mismatched values are ignored, and a missing key resets to its default.
- `exported_at` and any extra top-level keys are ignored on restore.

### Table columns (snapshot)

Authoritative schema is `lib/data/database.dart` (`AppDatabase.createSchema`); this
table is a snapshot — verify there if precision matters.

**`sms_records`** — captured messages; doubles as the processing queue.

| Column | Type | Notes |
|---|---|---|
| `id` | INTEGER | primary key, preserved |
| `sender` | TEXT | required |
| `contact_name` | TEXT | nullable; legacy/unused — always null on new rows |
| `content` | TEXT | required; the message body |
| `timestamp` | INTEGER | required; received time, epoch ms |
| `status` | TEXT | required; one of `queued`, `processing`, `sending`, `success`, `ignored`, `failure` |
| `attempts` | INTEGER | default 0 |
| `last_error` | TEXT | nullable |
| `updated_at` | INTEGER | default 0 |
| `next_attempt_at` | INTEGER | nullable |
| `category` | TEXT | nullable; `transaction` or `bill`, only on `success` rows |
| `processed_at` | INTEGER | nullable |
| `ignore_reason` | TEXT | nullable; internal |
| `failure_reason` | TEXT | nullable; internal |
| `parse_source` | TEXT | nullable; `local` or `llm` — which engine parsed the row |
| `needs_llm` | INTEGER | required; default 0 — 1 once only the LLM can resolve the row (set only when an LLM exists) |
| `local_verdict` | TEXT | nullable; `accepted`, `declined` or `unavailable` — the on-device model's first verdict on a live message, see [Local-model stats](model-stats.md) |

**`banks`** — user's banks and cards.

| Column | Type | Notes |
|---|---|---|
| `id` | INTEGER | primary key, preserved |
| `name` | TEXT | required |
| `account_type` | TEXT | required; `deposit` or `credit` (default `deposit`) |
| `card_digits` | TEXT | nullable; set for credit cards |
| `last_balance` | TEXT | nullable |
| `last_balance_at` | INTEGER | nullable |
| `created_at` | INTEGER | required, epoch ms |
| `matchers` | TEXT | nullable; sender matchers, newline-joined |

**`transactions`** — one per financial message classified as a transaction,
plus user-entered manual transactions (which have no backing SMS).

| Column | Type | Notes |
|---|---|---|
| `id` | INTEGER | primary key, preserved |
| `message_id` | INTEGER | nullable; → `sms_records.id`; null for manual entries |
| `bank_id` | INTEGER | nullable; → `banks.id` |
| `paired_with_id` | INTEGER | nullable; → `transactions.id` (transfer pairing) |
| `bill_id` | INTEGER | nullable; → `bills.id` (card-payment ↔ bill) |
| `normalized_amount` | TEXT | required |
| `normalized_currency` | TEXT | required |
| `original_amount` | TEXT | nullable |
| `original_currency` | TEXT | nullable |
| `type` | TEXT | required |
| `date` | INTEGER | required, epoch ms |
| `created_at` | INTEGER | required, epoch ms |
| `category_id` | INTEGER | nullable; → `categories.id`. Optional on restore (older backups omit it). A value pointing at a category that does not exist after restore is reset to null |
| `note` | TEXT | nullable; free text, editable on any transaction. Optional on restore |
| `category_auto` | INTEGER | `0`/`1`, default `0`; `1` = category set by a learned rule. Optional on restore (older backups omit it); reset to `0` when the category is reset |

**`bills`** — one per message classified as a bill/statement.

| Column | Type | Notes |
|---|---|---|
| `id` | INTEGER | primary key, preserved |
| `message_id` | INTEGER | required; → `sms_records.id` |
| `bank_id` | INTEGER | nullable; → `banks.id` |
| `normalized_total_due` | TEXT | required |
| `normalized_currency` | TEXT | required |
| `original_amount` | TEXT | nullable |
| `original_currency` | TEXT | nullable |
| `statement_period` | INTEGER | nullable, epoch ms |
| `paid_at` | INTEGER | nullable, epoch ms |
| `created_at` | INTEGER | required, epoch ms |
| `status_overridden` | INTEGER | `0`/`1`, default `0`; `1` = paid/unpaid set by the user. Optional on restore (older backups omit it) |

**`categories`** — optional on restore; see [Expense categories](expense-categories.md).

| Column | Type | Notes |
|---|---|---|
| `id` | INTEGER | primary key, preserved |
| `name` | TEXT | required; unique ignoring case |
| `color` | INTEGER | required; ARGB |
| `sort_order` | INTEGER | required |
| `created_at` | INTEGER | required, epoch ms |
| `icon` | TEXT | icon key, default `category`. Optional on restore (older backups omit it) |

**`category_rules`** — optional; learned message-key rules. See
[Expense categories](expense-categories.md).

| Column | Type | Notes |
|---|---|---|
| `key` | TEXT | primary key; the normalised message key |
| `category_id` | INTEGER | required; → `categories.id` |
| `updated_at` | INTEGER | required, epoch ms |

**`category_blocks`** — optional; templates blocked from auto-categorizing. See
[Expense categories](expense-categories.md).

| Column | Type | Notes |
|---|---|---|
| `key` | TEXT | primary key; the normalised message key |
| `sender` | TEXT | required; sender of the sample message |
| `content` | TEXT | required; the sample message body |
| `message_date` | INTEGER | required; sample message date, epoch ms |
| `created_at` | INTEGER | required; when blocked, epoch ms |

**`pairing_rejections`** — optional; user's "No" answers in pairing review. See
[Pairing Review](pairing-review.md).

| Column | Type | Notes |
|---|---|---|
| `tx_low` | INTEGER | required; → `transactions.id` (the lower of the two) |
| `tx_high` | INTEGER | required; → `transactions.id` (the higher of the two) |
| `expires_at` | INTEGER | required; epoch ms; pruned when reached |
| (Primary key) | | `(tx_low, tx_high)` |

### Settings keys (snapshot)

Authoritative list is `lib/data/settings_repository.dart`. Only these keys are backed
up; anything else in `settings` is ignored.

| Key | Type | Meaning |
|---|---|---|
| `summary_range` | string | saved Summary Graph range (Stats tab) |
| `tx_range` | string | saved transactions range |
| `tx_types` | string | comma-joined transaction-type filter |
| `tx_sort` | string | transactions sort key |
| `llm_enabled` | bool | "Use LLM for unknown messages" switch (default true); visible and effective only in proxy/opted-out modes |
| `tx_type_hint_seen` | bool | one-time hint dismissed |
| `bill_actions_hint_seen` | bool | one-time bill long-press hint dismissed |
| `stats_range` | string | saved Spending Behavior range (Stats tab) |
| `auto_categorize_enabled` | bool | "Auto-categorize expenses" switch (default true) |
| `manual_transfer_default` | bool | last position of the "Mark as transfer" switch in manual entry |
| `history_hint_seen_v2` | bool | one-time History hint dismissed (the older `history_hint_seen` key is no longer read, so it is ignored on restore) |

Older backups may carry `hide_balance`. It is ignored on restore: balance visibility is no longer a setting (balances start hidden on every launch and resume).

## After a restore

Visible finance/messages data is refreshed immediately, but some settings-derived
caches only fully re-read on launch — hence the "restart Pawlet" prompt. A message
that happened to be mid-send when the backup was taken restores as `sending`; the
queue's stale-reclaim returns it to `queued` on the next drain, so it isn't stuck.

A restore also clears the time of the last inbox import, so the next **Import
existing messages** from Settings reads the whole inbox. The restored records are
an older snapshot, and a "new messages only" scan from the old time would skip
everything in between.
