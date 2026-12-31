# Incidents — past bugs and their root causes (append via /bugfix)

## 2026-11-11 — CSV import truncated comma amounts (#189)
**Symptom:** CSV amounts like `12,50` or `1,234.56` imported as 12 or 1, with no error; the row's `importHash` was built from the wrong amount.
**Root cause:** `Decimal(string:)` parses the longest valid prefix and silently drops the rest.
**Fix:** `CSVImportService.parseAmount` validates the whole string; `decimalSeparator(amounts:fallback:)` picks one separator per file.
**Search terms:** Decimal(string:), decimal comma, thousands separator, truncated amount, wrong amount, EU bank CSV, importHash mismatch

## 2026-11-11 — CSV delimiter switched by a stray semicolon (#190)
**Symptom:** A comma CSV with `;` in any field (payee `Smith; Co`) was split on `;`; rows were dropped or mapped to the wrong columns. Quoted fields with the delimiter split in the middle.
**Root cause:** Delimiter chosen by `csv.contains(";")` over the whole file, and lines split with `components(separatedBy:)`, which ignores quoting. `ImportViewModel.loadCSV` had a copy of the same logic.
**Fix:** `CSVImportService.detectDelimiter` (most records with the same field count over the first 10, one-field lines ignored; ties go to more date fields, then `;`) and the RFC 4180 `rows(from:)` tokenizer, shared by `parse` and `loadCSV`.
**Search terms:** delimiter detection, semicolon, quoted field, RFC 4180, column mapping preview, wrong columns, rows dropped

## 2026-12-30 — Crash reading a transfer whose destination account was deleted
**Symptom:** `EXC_BREAKPOINT` in the `Account.name` getter (SwiftData `_assertionFailure`) when reading `transaction.toAccount` after that account was deleted.
**Root cause:** `Transaction.toAccount` has no inverse relationship, so SwiftData doesn't nullify it on delete and the link dangles.
**Fix:** `SwiftDataAccountRepository.delete` clears `toAccount` on matching transactions first. No inverse was added, because that changes `SchemaV1` for existing stores. `clearLinksToDeletedAccounts()` runs at launch for stores that already hold a dangling link: every property read on it traps, `id` included, and only `persistentModelID` is safe.
**Search terms:** toAccount, dangling relationship, deleted account, transfer, inverse, nullify, _assertionFailure, EXC_BREAKPOINT

## 2026-12-30 — Dashboard net worth ignored incoming transfers
**Symptom:** After a transfer between two accounts, Dashboard net worth dropped by the amount while the Accounts tab was right.
**Root cause:** `DashboardViewModel.load()` had its own per-account filter that matched only `account`, not `toAccount`, unlike `TransactionRepository.fetch(for:)`.
**Fix:** The filter in `DashboardViewModel.load()` also matches `toAccount`.
**Search terms:** net worth mismatch, dashboard, transfer, toAccount

## 2026-12-30 — Typed amounts truncated at a decimal comma, and card debt stored as an asset
**Symptom:** `12,50` typed on a comma-locale keypad saved as 12. A credit card opening balance of 500 raised net worth.
**Root cause:** `Decimal(string:)` keeps the longest valid prefix (same as #189, fixed there for CSV only). `.decimalPad` has no minus key and nothing negated a liability's opening balance.
**Fix:** `AmountInput.decimal(from:locale:)` in the three add sheets; `AccountType.openingBalance(entered:)` negates for liabilities.
**Search terms:** Decimal(string:), decimalPad, decimal comma, locale, opening balance, credit card, liability sign, amount owed

## 2026-12-30 — CSV import saved income as spending
**Symptom:** Every imported row was saved as spending, so deposits, refunds and card payments lowered balances and raised spending totals.
**Root cause:** `CSVImportService.parse` dropped the amount's sign and its CR/DR suffix, and `TransactionImportActor` created every row as `.debit`.
**Fix:** `ParsedTransaction.type` comes from the sign and `ColumnMapping.spendingSign` (a picker preselected by `guessSpendingSign`: Negative for a non-card account, the sign most rows use for a credit card; a majority vote alone reversed deposit-heavy savings files, caught in PR #237's code-review); a CR/DR suffix decides the type by itself. `importHash` is unchanged, so earlier imports keep their type.
**Search terms:** CSV import, sign, negative amount, income as expense, credit, debit, CR DR suffix, spending sign, TransactionImportActor, .debit hard-coded

## 2026-12-30 — Transactions list empty after deleting the filtered account
**Symptom:** With the Transactions tab filtered to one account, deleting that account on the Accounts tab left the Transactions list empty ("No Transactions") until the filter was changed by hand.
**Root cause:** `TransactionViewModel.load()` refreshed `accounts` but kept `selectedAccount` pointing at the deleted account, so `filteredTransactions` matched nothing.
**Fix:** `load()` clears `selectedAccount` when it is no longer among the fetched accounts (identity check, as in `ImportViewModel.load()`).
**Search terms:** Transactions filter, account picker, selectedAccount, deleted account, empty list, No Transactions, stale selection

## 2026-12-31 — Deleting an account with transactions crashed the app
**Symptom:** Swipe-deleting any account that had transactions crashed the app (EXC_BREAKPOINT in the `Transaction.type` getter), on demo data and on user-created data. An open transaction detail crashed the same way when its account was deleted on another tab.
**Root cause:** The account's cascade delete removed its transactions, but the kept-alive Dashboard and Transactions list rows (and a pushed `TransactionDetailView`) still held them and redrew; a persisted property read on a deleted-and-saved model traps. Reloading the view models did not help: each row observes its own model and redraws before the list drops it.
**Fix:** `Transaction.isRemovedFromStore` (`modelContext == nil`; `isDeleted` is false again after save) checked first in `TransactionRow` (draws nothing) and `TransactionDetailView` ("Transaction Deleted" empty state), plus `AccountViewModel.onAccountDeleted` reloading the transaction, dashboard, budget and import view models (without it the list kept blank, tappable rows for removed transactions until its next load; caught by code-review on #238).
**Search terms:** EXC_BREAKPOINT, SIGTRAP, Transaction.type getter, cascade delete, deleted model, modelContext nil, isDeleted, TransactionRow, TransactionDetailView, account delete crash
