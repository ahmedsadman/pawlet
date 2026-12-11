# Matching

Two different questions, both answered by deterministic rules rather than the model:

- **Card-digit matching** — *which account owns this record?* Runs during processing, in
  `lib/services/classification/sender_matcher.dart`.
- **Relationship matchers** — *which records belong together?* Runs after the queue drains,
  in `lib/services/finance/finance_matcher.dart`.

Neither involves the LLM. The model classifies each SMS in isolation and extracts its
numbers; everything about *ownership* and *linkage* is decided in Dart afterwards.

## Card-digit matching

A credit card is stored with its number as two four-digit groups — the first four and the
last four — in the `card_digits` column, entered as two separate fields when you add the
card (`lib/ui/banks_page.dart`). Deposit accounts have none.

This matters more than it looks, because **a credit card is stored with no sender
matchers at all**. That is deliberate: if a card also matched on sender, an ordinary
non-card SMS from that bank would match both the card and the same bank's deposit account
and resolve as ambiguous. The consequence is that **finding the digits in the message body
is a credit card's only route through the layer-1 gate**. A card whose digits are never
found is invisible to the pipeline and its messages are discarded unread.

### Three matchers

**Exact card.** Both stored groups must appear in the body in full, separated by at most a
short run of mask characters, digits, spaces or hyphens. This covers the common printed
forms — `4238****3241`, `4238 12 3241`, `4238-XXXX-XXXX-3241`, and the bare number.

**Last four.** For banks flagged in the catalog (`lib/data/bank_catalog.dart`), a
suffix-only card ending in the stored last four, with no visible first group, in one of two
forms: masked — mask characters, then the four digits (e.g. `Card#***0000`,
`XXXX-XXXX-XXXX-0000`), with at least two mask characters — or labelled — a `Card#` label,
then the bare four digits (e.g. `Card# 0000`, `Card#0000`). Either way the sender must
contain one of that bank's catalog matchers. Currently applies to BRAC Bank and UCB.

**Loose card.** Some banks expose only *three* digits per side (`000***111`). The loose matcher
handles those by pairing up the digit runs in the message and testing each pair:

- the leading run must be a prefix of the stored first four, or vice versa (so a six-digit
  BIN also fits);
- the trailing run must be a suffix of the stored last four;
- the gap between them must stay inside the window and must contain at least one mask
  character (`*`, `X`, `x`).

The mask requirement is what stops amounts and reference numbers from reading as cards —
without it, `Bal 1000 111.50` would look like a card to an account stored `1000|4111`.
Requiring a genuine prefix and suffix, rather than merely overlapping digits, is what
stops a card that differs only at the fourth digit from being claimed by its neighbour.

Pairing whole digit runs, rather than searching for one card-shaped pattern, is a
deliberate choice. A single pattern is scanned left to right and non-overlapping, so an
unrelated number sitting next to the card consumes the card's own digits and the real card
is never reconsidered — `Trx 500 000***111` would pair `500` with `000` and then give up.
Working from whole runs also means a leading group can never be read out of the middle of
a longer number.

### Ranked matching

Matching is ranked by tier (`BankMatchTier` in `lib/services/classification/sender_matcher.dart`),
strongest first: exact card → last four → sender → loose card.

| Caller | Tiers | Tie rule |
|---|---|---|
| Layer-1 gate (`processing_service.dart`, `bulk_import/bulk_gate.dart`) | all four | no tie rule; any tier wins |
| Transaction (`finance_writer.dart`) | all four | exact takes first match; others must be unique |
| Bill (`finance_writer.dart`) | exact, last four, loose (no sender) | exact takes first match; others must be unique |

Under **exact card** the first matching bank wins: eight digits make a collision
implausible. Every weaker tier must land on exactly one bank; a tie falls through to the
next tier rather than guessing. The consequence differs by row type: a transaction is
stored with no account linked, while a bill with no identified card is **dropped**,
because a bill that belongs to no card is meaningless.

Sender deliberately outranks loose card for transactions: a deposit SMS printing a masked
account number (`A/C 123***678 debited`) can resemble a card, and attributing it to a
credit card would silently stop that deposit's balance from updating. Last four
outranks sender because card rows carry no matchers — a sender match on a card SMS can
only reach the deposit, which would take the card's balance.

## Relationship matchers

Once the queue is empty, `FinanceMatcher.runPending` sweeps *recently-created,
still-unmatched* rows and stitches related credit-card money movements together. These
reconstruct the links *between* records that were each classified in isolation.

They are **event-driven, not scheduled**: they run at the tail of every drain pass that
processed at least one message (on any trigger, resume included), replacing what used to be
periodic daemon threads. A pass that processed nothing skips them. There is no matcher timer — the
only time values involved are the **matching windows** (how far apart two records may sit
and still count as the same money movement), not polling intervals.

Rows with neither an SMS nor a bank (manual entries) are skipped by transfer pairing, both as the transfer and as the candidate expense, so a manual cash entry is never paired with a real card transaction. The flip to `transfer` also clears the expense's category.

Three passes run — bill linking runs in both directions — each match committed in **its own
DB transaction**, so a two- or three-row link is all-or-nothing. Any **ambiguous tie is
skipped** and left unpaired.

- **Transfer pairing** — a credit-card `transfer` (the bill payment the issuer received) is
  paired with the bank `expense` debit that funded it. The closest-in-time candidate wins.
  The debit is retyped to `transfer` and both rows point at each other via `paired_with_id`.
  Ties are never auto-paired. If one leg already carries a `bill_id` — the card payment was
  linked to its bill before the funding debit arrived — pairing copies it onto the other
  leg.
- **Bill linking** — a credit-card `transfer` is linked to the matching `bill` on that same
  card (credit accounts only), preferring a bill *received before* the payment and then
  closest in time. It sets `bill_id` on the transfer and its paired debit, and stamps
  `paid_at` on the bill. Running from **both** directions — payment→bill and bill→payment —
  means a late-arriving counterpart still links to whichever record showed up first.
- **User overrides** — a bill the user marked paid or unpaid from its long-press sheet
  (`lib/services/finance/bill_actions.dart`) carries `status_overridden = 1` and is
  skipped by bill linking from both directions, including the pairing review's accept.
  Marking a bill unpaid also clears `bill_id` on its linked payment legs; those legs can
  then link to another bill on the card if one matches.
- **Bill-link repair** — a last step gives any paired leg its partner's `bill_id` when it
  has none. It heals pairs written before pairing copied the link, and rows a backup
  restore brings back. It is not look-back bounded, and is a no-op once every pair agrees.

The matching passes are **look-back bounded to the bill window**: older rows can no longer
acquire a new counterpart, so they are skipped.

Transactions left unpaired by this automatic matching — because they fell outside the
15-minute window, or tied inside it — are offered to the user for manual confirmation in
[Pairing Review](pairing-review.md). That also covers internal transfers (money moved
between the user's own deposit accounts), which are never auto-paired.

## Constants

Snapshot — verify against the named source.

| Value | Setting | Source |
|---|---|---|
| 4 digits | each stored card group, first and last | `sender_matcher.dart`, `banks_page.dart` |
| 2 masks | fewest mask characters before a last-four group | `sender_matcher.dart` |
| 3–6 digits | leading run the loose matcher accepts | `sender_matcher.dart` |
| 3–4 digits | trailing run the loose matcher accepts | `sender_matcher.dart` |
| 16 chars | widest gap between a card's two visible groups | `sender_matcher.dart` |
| ±1.00 | amount tolerance, both relationship passes | `finance_matcher.dart` |
| ±15 minutes | transfer pairing window | `finance_matcher.dart` |
| ±45 days | bill linking window, and the matching passes' look-back bound | `finance_matcher.dart` |
