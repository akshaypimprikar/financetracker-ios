# Review Rejection Log

<!-- Append one entry per violation per PR. Never edit past entries. -->

## 2026-08-18 — PR#99 — New junk-detection hooks self-matched their own stored command text
**What was wrong:** The `PreToolUse`/`SessionEnd` hooks added to detect leftover session-specific junk in `.claude/settings.json` grepped the *entire raw file* for the exact literal pattern (`/private/tmp/claude-`, `"pid":[0-9]`, etc.) that the hook's own `command` string — itself stored inside that same file — also contains verbatim. The hooks matched themselves on every single run, reporting "junk detected" unconditionally, including immediately after a clean prune, making the feature permanently useless. `/review` approved the PR before this was caught, since it only confirms gates/design/code-quality checks, not runtime behavior of new hook logic.
**Rule violated:** No formal rule — caught by `code-review:code-review`, independently across its shallow-bug-scan and code-comment-compliance passes.
**File:** `.claude/settings.json:170,180` (fixed by scoping the grep to `jq -r '.permissions.allow[]'` instead of the raw file, so the hooks' own command text under `.hooks` is never part of what gets scanned)
**Caught by:** code-review:code-review

## 2026-08-18 — PR#98 — DashboardViewModel.categorySpending duplicated a filter pass and reimplemented debit-summation instead of reusing BudgetCalculationService
**What was wrong:** The first draft of `categorySpending`'s aggregation re-scanned `allTransactions` with a near-duplicate predicate to `spendingThisMonth`'s existing filter (only adding `$0.category != nil`), and summed each category group's transactions with an inline `.reduce(Decimal.zero) { $0 + $1.amount }` instead of calling `BudgetCalculationService.totalSpent(transactions:)`, which the same class already holds as `budgetCalcService` and uses for `budgetProgresses` two lines later. Left as-is, "what counts as spending" would have lived in 3 places in one file, able to silently diverge.
**Rule violated:** No formal rule — caught pre-review by `/simplify`'s reuse, simplification, efficiency, and altitude agents (all 4 independently flagged variants of the same duplication).
**File:** `FinanceTracker/ViewModels/DashboardViewModel.swift:61-73` (now filters `allTransactions` once into `thisMonthDebits` and calls `budgetCalcService.totalSpent` for both `spendingThisMonth` and each category group)
**Caught by:** /simplify

## 2026-08-18 — PR#98 — DashboardView's two Glass Cards hand-rolled the same background+shadow recipe twice
**What was wrong:** `netWorthCard` and `spendingCard` each inlined an identical 5-statement `RoundedRectangle.fill(cardMaterial).overlay(RoundedRectangle.fill(tint))` + `.shadow(...)` block, differing only in corner-radius and tint tokens — duplication introduced by the diff itself (the file had no prior `.background(` shape composition to follow). All 4 `/simplify` agents flagged it as a reuse/simplification/altitude issue: a third glass card anywhere in the app would likely become a third copy-paste rather than a call into shared infrastructure.
**Rule violated:** No formal rule — caught pre-review by `/simplify`'s reuse, simplification, efficiency, and altitude agents (efficiency's specific shadow-rasterization suggestion was evaluated and skipped as speculative/unverified without profiling; the duplication finding was fixed).
**File:** `FinanceTracker/Views/Dashboard/DashboardView.swift` (extracted a private `View.glassCardBackground(cornerRadius:tint:)` modifier, both cards now call it)
**Caught by:** /simplify

## 2026-08-16 — PR#91 — @Observable stored cache/counter fields not marked @ObservationIgnored
**What was wrong:** `TransactionViewModel.filteredTransactions`'s new memoization added `cachedFilteredTransactions` and `filterComputeCount` as plain stored properties on an `@Observable` class. `filteredTransactions` reads `cachedFilteredTransactions` (registering it as an observation dependency) then writes to both it and `filterComputeCount` within the same call — a read-then-write of a tracked property in one call is a known `@Observable` footgun that can schedule a redundant re-render right after the one that just ran, partially defeating the point of memoizing.
**Rule violated:** No formal rule — caught pre-review by `/simplify`'s efficiency-angle agent.
**File:** `FinanceTracker/ViewModels/TransactionViewModel.swift:18-19` (now with `@ObservationIgnored`)
**Caught by:** /simplify

## 2026-08-16 — PR#91 — .task(id:) suggested by all 4 /simplify agents, would have introduced a double-load regression
**What was wrong:** `/simplify`'s 4 parallel review agents unanimously recommended replacing `BudgetListView`'s hand-rolled `@State Task`/cancel debounce with SwiftUI's `.task(id: viewModel.selectedMonth)`. Applied first, then caught before commit: `.task(id:)` also fires on initial view appearance, and this view already has a separate `.onAppear { viewModel.load() }` for the first load — combining both would double-load every time the screen opens. None of the 4 review agents could see this, since each was shown only the diff hunk, not the full file (the `.onAppear` line was outside the diff). Reverted to `.onChange` (which correctly does not fire on initial appearance) but kept the real bug the agents did catch: nothing cancelled the in-flight debounce `Task` on view disappear. Added `.onDisappear { loadTask?.cancel() }`.
**Rule violated:** No formal rule — caught via manual verification against the full file before committing, not by any review pass.
**File:** `FinanceTracker/Views/Budgets/BudgetListView.swift:9-27`
**Caught by:** manual verification

## 2026-08-16 — PR#82 — git log triple-dot used for a gating decision
**What was wrong:** `scripts/check_tdd_commit_order.py` used `git log develop...HEAD` (triple-dot) to build the commit list its RED-before-GREEN violation detection depends on. For `git log` (unlike `git diff`), triple-dot is symmetric difference, not "commits unique to HEAD" — once `develop` advances past the branch's fork point, `develop`-only commits leak into the list and corrupt the ordering check. Also: `/gates` Gate 5's CHANGELOG-repair fallback text still assumed one commit per task, stale against this same PR's new two-commit RED/GREEN structure.
**Rule violated:** No formal rule — caught pre-review by `code-review:code-review` (3 independent review passes converged on the git-log issue; one flagged the stale Gate 5 text).
**File:** `scripts/check_tdd_commit_order.py:29` (now `:35`); `.claude/commands/gates.md:61`
**Caught by:** code-review:code-review

## 2026-08-16 — PR#85 — feature-log.md entry ambiguous about which gate was ported to pragma
**What was wrong:** The v1.2.1 entry listed Gate 10 and Gate 11 together, then added a dangling clause "ported as a generic gate to the pragma template repo" with no clear subject. Read as applying to Gate 10, it's backwards: Gate 10 (duplication/abstraction-bloat heuristic) originated in pragma and was restored into FinanceTracker, the opposite direction. Only Gate 11 was actually ported to pragma.
**Rule violated:** No formal rule — caught pre-review by `code-review:code-review` (scored 75/100 confidence; below the auto-post threshold but confirmed real).
**File:** `.claude/context/feature-log.md:6`
**Caught by:** code-review:code-review

## 2026-08-16 — PR#83 — Gate-check false positive from an unhandled special case
**What was wrong:** The new `/sync-workflow` gate-numbering checklist assumed gate headings in `gates.md` are sequential starting at 1. It flagged `### Gate 0` (an intentional pre-check both FinanceTracker's and pragma's `gates.md` already exclude from their "N gates" count) as "non-sequential," a false positive on its first real run.
**Rule violated:** No formal rule — caught pre-review, during dogfooding against pragma PR #42, before this PR was opened.
**File:** `.claude/commands/sync-workflow.md` (checklist step 5c)
**Caught by:** manual verification (ran the checklist against a real diff before trusting it)

## 2026-08-16 — PR#83 — Self-review checklist referenced staging before it happened, and one check was case-sensitive
**What was wrong:** Step 5's self-review checklist claimed to run "against the staged diff," but `git add` only happened in the later step 6 — so step 5a's `git diff --cached` ran against nothing staged on first use. Separately, step 5c's gate-count consistency grep was case-sensitive and missed the capitalized `All N gates` line in `gates.md`'s "Done when" section — the exact line that's historically gone stale (commits `ddb58f0`, `1137aea`) — while step 5a in the same PR already used case-insensitive matching, making it an internal inconsistency.
**Rule violated:** No formal rule — caught pre-review by `code-review:code-review` (both issues scored 100/100 confidence).
**File:** `.claude/commands/sync-workflow.md` (step 5 intro; step 5c)
**Caught by:** code-review:code-review

## 2026-08-19 — PR#100 — permissions.ask wildcards missing word boundary, one caused a real collision
**What was wrong:** The 9 new `permissions.ask` entries gating Agent Reach write actions (LinkedIn/Reddit/Twitter) all glued the trailing `*` directly onto the command with no space, breaking this file's unanimous existing convention (`Bash(<command> *)`, e.g. `Bash(gh pr *)`, `Bash(git merge *)`). One instance was a real, verified collision, not just a stylistic gap: `Bash(twitter follow*)` matched any command starting with the literal text "twitter follow", which includes the unrelated read-only commands `twitter followers` and `twitter following` — forcing an unnecessary approval prompt on reads, contradicting the PR's own claim that read-only calls are unaffected. `/review` approved the PR before this was caught, since it only checks architecture/design/code-quality against CLAUDE.md, not runtime prefix-match behavior of new permission rules.
**Rule violated:** No formal rule — caught by `code-review:code-review`, independently by two of five review agents (historical-context/rejections.md-history angle and code-comment/file-convention angle), converging on the same root cause from different directions.
**File:** `.claude/settings.json:135-144` and `~/.claude/settings.json` (global copy) — fixed by adding a space before the wildcard on all 9 entries, commit 88e6ce2
**Caught by:** code-review:code-review

## 2026-09-08 — PR#105 — Round 1: overclaim about Gate 9's diff scope
**What was wrong:** `parallel-review.md`'s Check 1, while porting pragma's converged fix, said Gate 9's commands "already use `git diff develop...HEAD`, the same scope this command needs," with no exception noted. Gate 9's UI-selector-listing command (`.claude/commands/gates.md:121-122`) actually scans all of `FinanceTrackerUITests/*.swift` unconditionally, not the branch diff like every other Gate 9 command — the framing gave no warning of that one exception.
**Rule violated:** No formal rule — pure docs/process content not covered by an actual CLAUDE.md architecture rule; caught on correctness grounds.
**File:** `.claude/commands/parallel-review.md`
**Caught by:** code-review pass (round 1, documented in PR#105 body — mirrors pragma PR#56's identical Round 1 entry, the upstream source of this fix)

## 2026-09-08 — PR#105 — Round 2: run-on sentence, ambiguous wording
**What was wrong:** Two more wording issues surfaced in the same file while porting: Check 1 was a single long run-on sentence covering three different checks and scoping rules in one breath, and `Done when`'s "combined verdict from the three above" was ambiguous — unclear whether it meant three checks or three possible verdict strings.
**Rule violated:** No formal rule — pure docs/process content not covered by an actual CLAUDE.md architecture rule; caught on correctness grounds.
**File:** `.claude/commands/parallel-review.md`
**Caught by:** code-review pass (round 2, documented in PR#105 body — mirrors pragma PR#56's identical Round 2 entry, the upstream source of this fix)

## 2026-09-08 — PR#105 — Round 3: duplication regression in the fallback wording
**What was wrong:** Round 2's own fix restated `/pr-followup`'s fallback warning string as an independently-authored copy with one word swapped, instead of referencing it — the exact duplication-drift pattern pragma's own rejections.md had already flagged as a repeat-violation risk on this same file (see pragma PR#55 Round 2/3/5, and pragma PR#56 Round 3). Fixed by replacing it with an explicit, mechanical substitution rule (take `/pr-followup`'s canonical string, swap `before merging` → `before /gates`), so there is no independently-maintained copy left to drift.
**Rule violated:** No formal rule — pure docs/process content not covered by an actual CLAUDE.md architecture rule; caught on correctness grounds. (Repeats a duplication pattern named in pragma's own rejections.md; caught and fixed pre-merge this time.)
**File:** `.claude/commands/parallel-review.md`
**Caught by:** code-review pass (round 3, documented in PR#105 body — mirrors pragma PR#56's identical Round 3 entry, the upstream source of this fix)

## 2026-09-25 — PR#126 — Incomplete instruction contract
**What was wrong:** Moving /review's judgment checks into a fresh-context subagent left two rules behind: only checklist FAILs had to reach the verdict (so the subagent's other defects could be dropped silently, contradicting the Isolated review block and CHANGELOG), and the subagent was never told that repeats of rejections.md/incidents.md entries are HIGH severity.
**Rule violated:** no formal rule, caught pre-merge
**File:** .claude/skills/review/SKILL.md:94-106
**Caught by:** this review (isolated subagent) and code-review:code-review, independently

## 2026-09-25 — PR#126 — Ambiguous subagent input scope
**What was wrong:** "Give it only" listed the diff and rule files but didn't say whether repo source beyond diff hunks is allowed, which checklist items like "functions do one thing" need.
**Rule violated:** no formal rule, caught pre-merge
**File:** .claude/skills/review/SKILL.md:90-99
**Caught by:** this review (isolated subagent)

## 2026-09-26 — PR#127 — Repeat: ambiguous subagent input scope (HIGH)
**What was wrong:** Allowed the isolated reviewer to read any repo source file but left "give it **only**" (review/SKILL.md:90) and the Context isolation section's "sees only the diff…" (:170) unchanged, so the file contradicts itself on the reviewer's inputs.
**Rule violated:** repeats 2026-09-25 — PR#126 — Ambiguous subagent input scope
**File:** .claude/skills/review/SKILL.md:90, :170
**Caught by:** this review (isolated subagent) and code-review:code-review, independently

## 2026-09-26 — PR#127 — Incomplete blocking and visibility rules
**What was wrong:** APPROVED still required "all checks pass" despite the new advisory exemption (and the NOT-isolated fallback had none); no severity floor, so accepted LOW nits block; the subagent's raw report is never posted, so a finding omitted outright is invisible; "PASS or FAIL" has no N/A; the PR body is withheld but only git log/show are forbidden (gh pr view, git blame still expose narrative); the HIGH repeat rule exists in two differently worded copies.
**Rule violated:** no formal rule, caught pre-review
**File:** .claude/skills/review/SKILL.md:20-21, :98-113, :145, :172
**Caught by:** this review (isolated subagent) and code-review:code-review

## 2026-09-26 — PR#127 — Inaccurate cross-skill claims
**What was wrong:** feature/SKILL.md:27 called /parallel-review "the one pre-PR review" (the doubt-driven review is also pre-PR) and said it runs "in the implementer's own session" (not stated in parallel-review/SKILL.md); the PR#126 rejections entries used "caught pre-merge" instead of the template's "caught pre-review".
**Rule violated:** no formal rule, caught pre-review
**File:** .claude/skills/feature/SKILL.md:27; .claude/context/rejections.md:85,91
**Caught by:** this review (isolated subagent) and code-review:code-review

## 2026-09-27 — PR#130 — Edited past log entries against the file's own rule
**What was wrong:** Changed "caught pre-merge" to "caught pre-review" in two PR#126 entries, although this file's header says "Never edit past entries", and "pre-merge" was accurate for issues a review found. The real gap was the template, which only worded case 2.
**Rule violated:** no formal rule, caught in review
**File:** .claude/context/rejections.md:85,91
**Caught by:** this review (isolated subagent)

## 2026-09-27 — PR#130 — False claim about another skill
**What was wrong:** feature/SKILL.md:27 said /parallel-review "gives its checks to no fresh-context subagent", but its Check 2 runs code-review:code-review, which uses separate review agents.
**Rule violated:** no formal rule, caught in review
**File:** .claude/skills/feature/SKILL.md:27
**Caught by:** this review (isolated subagent)

## 2026-09-27 — PR#130 — Round 2: blocking rule still ambiguous for advisory items
**What was wrong:** The round 1 fix ("a HIGH finding blocks even on an advisory item") left a MEDIUM finding on an advisory item with opposite answers, and the APPROVED line still said "advisory FAILs do not" block with no exception.
**Rule violated:** no formal rule, caught in review
**File:** .claude/skills/review/SKILL.md:118-119, :155
**Caught by:** this review (isolated subagent, round 2)

## 2026-09-27 — PR#130 — Round 3: severity tiers undefined, so a required FAIL could stop blocking
**What was wrong:** Blocking depended only on HIGH/MEDIUM/LOW, but the tiers were never defined and a required checklist FAIL had no minimum severity. A FAIL rated LOW would not block, a regression from the old rule, where any non-advisory FAIL blocked.
**Rule violated:** no formal rule, caught in review
**File:** .claude/skills/review/SKILL.md:104, :119-122, :157
**Caught by:** this review (isolated subagent, round 3)

## 2026-09-27 — PR#130 — Round 4: the HIGH floor was implied, not stated
**What was wrong:** "Never below the floors in the severity scale" stated only the MEDIUM floor for required FAILs, so a HIGH repeat could be lowered to MEDIUM with a reason and stop blocking on an advisory item. That undid "HIGH always blocks".
**Rule violated:** no formal rule, caught in review
**File:** .claude/skills/review/SKILL.md:125-126
**Caught by:** this review (isolated subagent, round 4)

## 2026-09-27 — PR#130 — Case 2 logging would duplicate earlier review rounds
**What was wrong:** Once a PR's body listed fixes under "Found in review and fixed", a final APPROVED /review would log them again under case 2, labeled "caught pre-review". But earlier /review rounds had already logged them under case 1 ("caught in review"). The duplicates would inflate the history that repeat detection reads.
**Rule violated:** no formal rule, caught before this review
**File:** .claude/skills/review/SKILL.md:163-165
**Caught by:** code-review pass (code-review:code-review on PR#130)

## 2026-09-27 — PR#130 — Round 6: the case-2 skip rule was too narrow, and its label was timing-dependent
**What was wrong:** The skip rule only covered items logged by earlier /review rounds, so a fix logged by a code-review round would still be logged twice (a follow-up to this PR's "Case 2 logging would duplicate" entry). The case-2 label "caught pre-review" was wrong for code-review rounds that run after /review.
**Rule violated:** no formal rule, caught in review
**File:** .claude/skills/review/SKILL.md:170, :175
**Caught by:** this review (isolated subagent, round 6)

## 2026-09-27 — PR#130 — Round 8: the skip rule covered only case 2
**What was wrong:** The "already has an entry" skip applied only to case 2, so a later CHANGES REQUESTED round that found a still-unfixed issue would log it again under case 1.
**Rule violated:** no formal rule, caught in review
**File:** .claude/skills/review/SKILL.md:168-169, :179
**Caught by:** this review (isolated subagent, round 8)

## 2026-09-27 — PR#130 — Round 9: skip condition out of step, and regressions could be skipped
**What was wrong:** After round 8 extended the skip to case 1, the "skip this step only if" line still required logging any CHANGES REQUESTED issue, which contradicted the skip. "Already has an entry" also didn't separate an unfixed issue (skip it) from a regression of a fixed one (log it).
**Rule violated:** no formal rule, caught in review
**File:** .claude/skills/review/SKILL.md:171-173, :183
**Caught by:** this review (isolated subagent, round 9)

## 2026-09-27 — PR#130 — Round 10: the skip condition's wording inverted its intent
**What was wrong:** "Skip an item that already has an entry and has not been fixed since" can never skip a case-2 item, because those are fixes by definition. A final APPROVED review would log every earlier-round finding again.
**Rule violated:** no formal rule, caught in review
**File:** .claude/skills/review/SKILL.md:171-172
**Caught by:** this review (isolated subagent, round 10)

## 2026-09-27 — PR#130 — Round 11: the skip line required logging that no case asks for
**What was wrong:** "Skip this step only if every issue this review found … already has an entry" ignored that case 1 logs only on CHANGES REQUESTED. An APPROVED review with only non-blocking findings could never skip, which invited logging no case requires.
**Rule violated:** no formal rule, caught in review
**File:** .claude/skills/review/SKILL.md:184-185
**Caught by:** this review (isolated subagent, round 11)

## 2026-09-27 — PR#130 — Repeat rule and case-1 logging turned non-blocking findings into blocking HIGHs
**What was wrong:** The repeat rule counted this PR's own earlier-round entries, so an unfixed LOW logged in one round became a HIGH repeat the next round and blocked. Case 1 logged every finding, including non-blocking and dismissed ones, which filled repeat history with non-violations.
**Rule violated:** no formal rule, caught before this review
**File:** .claude/skills/review/SKILL.md:102-104, :168
**Caught by:** code-review pass (code-review:code-review on PR#130)

## 2026-09-27 — PR#130 — Round 13: case 1 stopped logging gate-verification failures
**What was wrong:** Narrowing case 1 to "accepted findings that block" (a code-review fix) dropped CHANGES REQUESTED verdicts caused only by gate-verification failures (a stale SHA, a TODO hit, a missing CHANGELOG entry, TDD order), which the old "log each issue found here" covered.
**Rule violated:** no formal rule, caught in review
**File:** .claude/skills/review/SKILL.md:170-172
**Caught by:** this review (isolated subagent, round 13)

## 2026-09-27 — PR#130 — Round 14: the regression half of the repeat rule had no enforcer
**What was wrong:** The subagent can't see the PR body, and code-review or non-blocking fixes aren't in rejections.md until case 2 runs. So a mid-PR regression of such a fix looked new, and nothing told the session (the only party that sees the body) to check. The regression exception also pointed at an entry that might not exist yet.
**Rule violated:** no formal rule, caught in review
**File:** .claude/skills/review/SKILL.md:102-104, :175-178
**Caught by:** this review (isolated subagent, round 14)

## 2026-09-27 — PR#130 — Round 15: the subagent was asked to rate regressions it couldn't see
**What was wrong:** The subagent's repeat rule included "comes back after being fixed earlier in this PR", but without the PR body or history it couldn't tell a regression from a still-unfixed item. The session's backstop checked only the PR body, not this PR's own rejections.md entries.
**Rule violated:** no formal rule, caught in review
**File:** .claude/skills/review/SKILL.md:102-105, :129-131
**Caught by:** this review (isolated subagent, round 15)

## 2026-09-27 — PR#130 — Round 16: the subagent couldn't tell which entries were this PR's
**What was wrong:** The subagent was told "Entries for this PR are not repeats" but was never given the PR number, and it is barred from gh pr view and gh api.
**Rule violated:** no formal rule, caught in review
**File:** .claude/skills/review/SKILL.md (subagent inputs)
**Caught by:** this review (isolated subagent, round 16)

## 2026-09-27 — PR#130 — Round 17: the same-PR exemption missed incidents.md
**What was wrong:** "Entries for this PR are not repeats" could only be applied to rejections.md, which carries PR numbers. incidents.md entries carry none, and /feature writes them during the PR, so an unfixed doubt-driven finding would be rated a blocking HIGH repeat.
**Rule violated:** no formal rule, caught in review
**File:** .claude/skills/review/SKILL.md:103-105
**Caught by:** this review (isolated subagent, round 17)

## 2026-09-27 — PR#130 — Case 2 logged non-blocking fixes into repeat history
**What was wrong:** Case 2 logged every fix the PR body listed, whatever its severity, so a fixed LOW (for example a wrap-width nit) would enter rejections.md and make the same slip in a later PR a blocking HIGH repeat.
**Rule violated:** no formal rule, caught before this review
**File:** .claude/skills/review/SKILL.md:180; .claude/context/rejections.md (this PR's entries)
**Caught by:** code-review pass (code-review:code-review on PR#130)

## 2026-09-27 — PR#130 — Round 19: regressions of LOW fixes were still raised to a blocking HIGH
**What was wrong:** The session's regression check and the HIGH floor covered any fix that came back, including a fixed LOW, so a returning style nit would block APPROVED and enter repeat history. That contradicted case 2 and the CHANGELOG. Now only a regression of a blocking fix is raised.
**Rule violated:** no formal rule, caught in review
**File:** .claude/skills/review/SKILL.md:128, :131-135
**Caught by:** this review (isolated subagent, round 19)

## 2026-09-27 — PR#130 — Round 25: incidents.md entries had no severity for the regression check
**What was wrong:** The session's regression check compared findings with this PR's incidents.md entries but raised only returning "blocking" fixes, and incidents.md entries carry no severity, so the check could never fire or had to guess. incidents.md records real bugs, so its entries now count as blocking fixes.
**Rule violated:** no formal rule, caught in review
**File:** .claude/skills/review/SKILL.md:132-135
**Caught by:** this review (isolated subagent, round 25)

## 2026-09-27 — PR#130 — Round 26: PR-body fixes had no severity for the regression check or case 2
**What was wrong:** The regression check and case 2 act only on blocking fixes, but a fix listed in the PR body carries no severity, and nothing told the session how to rate one. Whether a returning fix was raised, or a fix was logged, depended on a guess.
**Rule violated:** no formal rule, caught in review
**File:** .claude/skills/review/SKILL.md:115-119, :176
**Caught by:** this review (isolated subagent, round 26)

## 2026-09-27 — PR#130 — Older style-only entries still made repeats blocking HIGHs
**What was wrong:** This PR stops logging LOW items, but rejections.md already holds style-only entries from earlier PRs (for example "run-on sentence"). The repeat rule rated any match HIGH with no way to lower it, so a later style slip would still block and be logged again. A repeat of a wording- or style-only entry now keeps its own severity.
**Rule violated:** no formal rule, caught before this review
**File:** .claude/skills/review/SKILL.md:103
**Caught by:** code-review pass (code-review:code-review on PR#130)

## 2026-09-27 — PR#130 — Round 28: the HIGH floor overrode the style-only repeat exception
**What was wrong:** The floors sentence said "a repeat … stays HIGH" with no exception, which contradicted the new rule that a repeat of a wording- or style-only entry keeps its own severity. A session applying the floor could raise a style repeat to a blocking HIGH.
**Rule violated:** no formal rule, caught in review
**File:** .claude/skills/review/SKILL.md (severity floors)
**Caught by:** this review (isolated subagent, round 28)

## 2026-09-27 — PR#130 — Regression check ignored this PR's incidents.md entries
**What was wrong:** The session's regression check compared findings only with the PR body and this PR's rejections.md entries. A regression of a fix recorded in an incidents.md entry that this PR added (for example by /feature's doubt-driven review) was never raised to HIGH.
**Rule violated:** no formal rule, caught before this review
**File:** .claude/skills/review/SKILL.md:131
**Caught by:** code-review pass (code-review:code-review on PR#130, after round 24)

## 2026-09-27 — PR#130 — APPROVED unreachable when a gate is NOT VERIFIED
**What was wrong:** APPROVED required "every gate-verification check passes", but a NOT VERIFIED script or an unconfigured gates CI job is never a pass and was not listed as CHANGES REQUESTED either, so the reviewer had to guess. They are now visible notes that do not block on their own.
**Rule violated:** no formal rule, caught before this review
**File:** .claude/skills/review/SKILL.md:178
**Caught by:** code-review pass (code-review:code-review on PR#130, after round 29)

## 2026-09-27 — PR#130 — The isolated reviewer could read this PR's own log entries
**What was wrong:** The subagent read the PR branch's rejections.md and got the PR number, so it could find this PR's round-by-round entries, which retell the implementer's account of the change. The PR's diff carried the same entries. It now gets the base branch's rejections.md and a diff without it, and the session checks that the log only appends.
**Rule violated:** no formal rule, caught before this review
**File:** .claude/skills/review/SKILL.md:95-100
**Caught by:** code-review pass (code-review:code-review on PR#130, after round 31)

## 2026-09-27 — PR#130 — Round 32: the new append-only check had no failure outcome
**What was wrong:** The session's check that rejections.md only appends did not say what a failure meant: it was not a gate-verification check, a subagent finding or a case-1 item, so a PR that edits past log entries could still be APPROVED. A failure is now a failed gate-verification check (CHANGES REQUESTED).
**Rule violated:** no formal rule, caught in review
**File:** .claude/skills/review/SKILL.md:125-126
**Caught by:** this review (isolated subagent, round 32)

## 2026-09-27 — PR#130 — Round 33: this PR's incidents.md entries still reached the isolated reviewer
**What was wrong:** Only this PR's rejections.md entries were withheld. Its incidents.md entries, which /feature writes during the PR, still reached the subagent through the diff and the branch copy, which leaked the implementer's account. Both logs are now given as base-branch copies, with a diff that leaves both out.
**Rule violated:** no formal rule, caught in review
**File:** .claude/skills/review/SKILL.md:93-106
**Caught by:** this review (isolated subagent, round 33)

## 2026-09-27 — PR#130 — Log withholding could be bypassed or silently emptied
**What was wrong:** The subagent could still open the working-tree copies of both logs under "read any source file". Its diff and base-log commands used `${BASE}`, which is set only inside step 2's shell block, so an empty BASE gave an empty diff (nothing reviewed) and made `git show` read the PR's own log. The commands now set BASE themselves, and the working-tree logs are off-limits.
**Rule violated:** no formal rule, caught before this review
**File:** .claude/skills/review/SKILL.md:96-101, :114
**Caught by:** code-review pass (code-review:code-review on PR#130, after round 34)

## 2026-09-27 — PR#130 — Round 35: append check could run with an empty BASE; unfinished CI could be logged
**What was wrong:** The session's append-only log check used `${BASE}` without setting it, so in a fresh shell it diffed HEAD against itself and always passed. And a CHANGES REQUESTED for CI still pending after 30 minutes could be logged under case 1 as a failed check, although it is not a violation.
**Rule violated:** no formal rule, caught in review
**File:** .claude/skills/review/SKILL.md:86-88, :128
**Caught by:** this review (isolated subagent, round 35)

## 2026-09-27 — PR#130 — Round 36: CI-pending verdict could drop results; base-log copies had no location
**What was wrong:** "Post CHANGES REQUESTED noting only that CI has not finished" could be read as dropping failures already found, and skipping the judgment checks. "Save … to a file" named no location, so a copy inside the repo would fail the next run's clean-tree check.
**Rule violated:** no formal rule, caught in review
**File:** .claude/skills/review/SKILL.md:86-88, :104
**Caught by:** this review (isolated subagent, round 36)

## 2026-09-27 — PR#130 — Round 37: CHANGELOG described the CI-pending verdict wrongly
**What was wrong:** The CHANGELOG still said a CI-pending CHANGES REQUESTED "notes only the unfinished CI", after round 36 changed the skill to keep every other result.
**Rule violated:** no formal rule, caught in review
**File:** CHANGELOG.md:15
**Caught by:** this review (isolated subagent, round 37)

## 2026-09-27 — PR#130 — Round 38: inline commands broke across lines; the copy loop used an unguarded rm
**What was wrong:** The subagent-input and append-check commands were inline code wrapped at unsafe points, so copied into a shell they ran the wrong diff and set BASE wrong. Moving them into fenced blocks also showed that the base-log copy loop's `rm -f "$T/$f.md"` is blocked by Claude Code's safety check, so /review would have failed there. The loop now writes a copy only when the file exists on the base branch.
**Rule violated:** no formal rule, caught in review
**File:** .claude/skills/review/SKILL.md:99-100, :157-159
**Caught by:** this review (isolated subagent, round 38) and the session's dry run

## 2026-09-27 — PR#130 — Round 39: the append-only check missed insertions into earlier entries
**What was wrong:** The check grepped the diff for removed lines, so a line inserted into an earlier log entry (shown only as "+") or a removed blank separator got through, and "must only append" was not enforced. It now checks that the base file is an exact prefix of the PR's copy (dry-run: a real append passes and an insertion is caught). `gh pr diff` was also missing from the subagent's barred list, although it shows the withheld log entries.
**Rule violated:** no formal rule, caught in review
**File:** .claude/skills/review/SKILL.md:110, :141-142
**Caught by:** this review (isolated subagent, round 39)

## 2026-09-27 — PR#130 — Round 40: the prep block never printed its temp directory
**What was wrong:** The prep block set `T=$(mktemp -d)` but never printed it, and shell variables do not carry over between calls, so the session could not tell the subagent where its diff and log copies were.
**Rule violated:** no formal rule, caught in review
**File:** .claude/skills/review/SKILL.md:102, :112
**Caught by:** this review (isolated subagent, round 40)

## 2026-09-27 — PR#130 — Append-only check compared against the base tip instead of the merge-base
**What was wrong:** The prefix check compared the PR's log with the base branch's current tip. Once another PR merged its own log entries, which case-2 logging makes common, the tip was no longer a prefix of an open PR's copy, and a PR that only appended got a false EDITED, a CHANGES REQUESTED and a logged violation. It now compares against the merge-base (a simulated merged entry reproduced the false flag under the old check).
**Rule violated:** no formal rule, caught before this review
**File:** .claude/skills/review/SKILL.md (append-only check)
**Caught by:** code-review pass (code-review:code-review on PR#130, after round 41)

## 2026-09-27 — PR#130 — CHANGELOG entry carried review history into the isolated reviewer's diff
**What was wrong:** CHANGELOG.md stays in the subagent's diff as part of the change, but this PR's entry included review history ("which merged with them open", a finding's HIGH-repeat rating), which is part of the implementer's account. The entry now describes only what changed, and the skill says CHANGELOG entries must do so.
**Rule violated:** no formal rule, caught before this review
**File:** CHANGELOG.md:15; .claude/skills/review/SKILL.md (subagent inputs)
**Caught by:** code-review pass (code-review:code-review on PR#130, after round 42)

## 2026-09-27 — PR#130 — Round 44: Context isolation restated the subagent's inputs and dropped a limit
**What was wrong:** The Context isolation bullet restated the subagent's inputs as "any repo source file it needs", without the rule that the working-tree logs are off-limits, so the inputs were stated twice and the two lists differed. It now points to the single list under "Judgment checks".
**Rule violated:** no formal rule, caught in review
**File:** .claude/skills/review/SKILL.md:247
**Caught by:** this review (isolated subagent, round 44)

## 2026-09-27 — PR#130 — Round 45: quoting edited log lines needed BASE; the fallback read this PR's own entries
**What was wrong:** The command for quoting edited log lines used BASE from a separate shell call, so it printed nothing. The NOT-isolated fallback applied the repeat rule to the working-tree logs, which hold this PR's own entries, so a match to one of them could become a false HIGH repeat. The check block now prints the edited diff itself, and the fallback rates repeats only against the base-branch copies.
**Rule violated:** no formal rule, caught in review
**File:** .claude/skills/review/SKILL.md:157, :181-183
**Caught by:** this review (isolated subagent, round 45)

## 2026-09-27 — PR#130 — Command blocks passed silently when BASE came back empty
**What was wrong:** If `gh pr view` or `git merge-base` failed, BASE was empty or just `origin/`. The log check then compared the log with itself and passed, so edited entries would get through (reproduced on the branch). The prep block produced an empty diff but still reported its directory, so the subagent reviewed nothing. Both blocks now print STOP and exit, and a STOP means re-run before any verdict (each failure mode tested).
**Rule violated:** no formal rule, caught before this review
**File:** .claude/skills/review/SKILL.md:101, :147
**Caught by:** code-review pass (code-review:code-review on PR#130, after round 47)

## 2026-09-27 — PR#130 — /parallel-review claimed /review's repeat rule without its earlier-PRs-only scope
**What was wrong:** parallel-review/SKILL.md said it used "the same rule as /review" for repeats, but it still read the working-tree rejections.md with nothing excluding the current PR's own entries. Re-run during rework, a match to one of those entries would become a blocking HIGH repeat, the behavior this PR removed from /review.
**Rule violated:** no formal rule, caught before this review
**File:** .claude/skills/parallel-review/SKILL.md:22
**Caught by:** code-review pass (code-review:code-review on PR#130, after round 48)

## 2026-09-27 — PR#130 — Round 49: a log-only PR could never get a verdict
**What was wrong:** For a PR that changes only rejections.md and/or incidents.md, the log-free diff is empty, so the prep block always printed STOP and the skill forbids a verdict on a stopped block. Such a PR (for example PR#129) could never be reviewed. A log-only PR now prints LOG-ONLY, skips the subagent, and still gets the log check (PR#129 verified as detected).
**Rule violated:** no formal rule, caught in review
**File:** .claude/skills/review/SKILL.md:105, :114
**Caught by:** this review (isolated subagent, round 49)

## 2026-09-27 — PR#130 — Round 50: a failing git diff was read as a log-only PR
**What was wrong:** If `git diff "${BASE}...HEAD"` itself errored (for example with no merge-base on a shallow fetch), it left pr.diff empty, and `git diff --quiet` exited 128, which the block read as "has changes". It printed LOG-ONLY and skipped the subagent silently. The block now checks the diff's exit status and treats anything but 0 or 1 as STOP (tested: a bad range stops, #130 is normal, #129 is log-only).
**Rule violated:** no formal rule, caught in review
**File:** .claude/skills/review/SKILL.md:105-107
**Caught by:** this review (isolated subagent, round 50)

## 2026-09-27 — PR#130 — Round 51: an empty PR could never get a verdict; a failed log copy was silent
**What was wrong:** An empty PR made the prep block print STOP, and the skill forbids a verdict on a stopped block while no fix exists for an empty PR. The base-log copy (`git show … > file`) also had no failure check, so a failed copy left the subagent with no log and no error. An empty PR now prints EMPTY (post CHANGES REQUESTED saying so), and a failed copy prints STOP.
**Rule violated:** no formal rule, caught in review
**File:** .claude/skills/review/SKILL.md:78, :84, :89-90
**Caught by:** this review (isolated subagent, round 51)

## 2026-09-27 — PR#130 — Round 52: the regression check could not tell whether a log entry was blocking
**What was wrong:** The session's regression check raises only a returning blocking fix to HIGH and reads this PR's own rejections.md entries, but the entry template carries no severity, so nothing said whether an entry was blocking. Only blocking items are ever logged, so every entry in either log now counts as a blocking fix.
**Rule violated:** no formal rule, caught in review
**File:** .claude/skills/review/SKILL.md:184-186
**Caught by:** this review (isolated subagent, round 52)

## 2026-09-27 — PR#130 — Round 53: "only blocking items are logged" was not a rule for every writer
**What was wrong:** The regression check treats any log entry as a blocking fix because "only blocking items are ever logged", but the logging section still allowed code-review rounds and people to log entries of any severity. A returning LOW could then become a HIGH regression. The rule now covers everyone who writes to rejections.md.
**Rule violated:** no formal rule, caught in review
**File:** .claude/skills/review/SKILL.md:186-188, :242-244
**Caught by:** this review (isolated subagent, round 53)

## 2026-09-27 — PR#130 — Round 55: every incidents.md entry was treated as a blocking fix
**What was wrong:** The regression check treated any entry in either log as a blocking fix, but /feature's doubt-driven review can log non-blocking findings to incidents.md, so a returning LOW would be raised to HIGH. Only this PR's own rejections.md entries are now treated as blocking, and an incidents.md entry is rated from what it describes.
**Rule violated:** no formal rule, caught in review
**File:** .claude/skills/review/SKILL.md:186-192
**Caught by:** this review (isolated subagent, round 55)

## 2026-09-28 — PR#131 — Round 1: overclaim that Gate 3 covers the TODO/FIXME checklist item
**What was wrong:** The spec removed /review's TODO/FIXME checklist item because "Gate 3's grep covers it", but Gate 3 greps only `*.swift` files and has no "unless tracked in an issue" allowance, so non-Swift code (including the spec's own new Python scripts) would lose the check. Repeats PR#105's overclaim about a gate's scope.
**Rule violated:** no formal rule, caught in review
**File:** docs/superpowers/specs/2026-09-28-review-simplification.md:34
**Caught by:** this review (isolated subagent, round 1)

## 2026-09-28 — PR#131 — Round 1: false claim that nothing else writes the violation logs
**What was wrong:** The spec said nothing but /review writes the logs, but /bugfix appends to incidents.md and code-review rounds or a person may append to rejections.md. Repeats PR#130's false claim about another skill.
**Rule violated:** no formal rule, caught in review
**File:** docs/superpowers/specs/2026-09-28-review-simplification.md:22
**Caught by:** this review (isolated subagent, round 1)

## 2026-09-28 — PR#131 — Round 1: log migration could never pass the append-only check
**What was wrong:** The spec moves entries out of rejections.md, a non-append edit that the append-only check reports as EDITED (CHANGES REQUESTED), and gave no rule for that PR to reach APPROVED.
**Rule violated:** no formal rule, caught in review
**File:** docs/superpowers/specs/2026-09-28-review-simplification.md:70-72
**Caught by:** this review (isolated subagent, round 1)

## 2026-09-28 — PR#131 — Round 1: pipeline-path rule left multi-path entries unclassified
**What was wrong:** The split rule classified entries by their **File:** path but did not say how an entry naming several paths is classified; the PR#130 Round 44 entry names both CHANGELOG.md and a skill file, contradicting the stated 59/4/2 split.
**Rule violated:** no formal rule, caught in review
**File:** docs/superpowers/specs/2026-09-28-review-simplification.md:38
**Caught by:** this review (isolated subagent, round 1)

## 2026-09-28 — PR#131 — Round 2: move-check commands used an unset BASE (regression of this PR's round 1 fix)
**What was wrong:** The round-1 move-check block used $BASE, which nothing sets; git diff "" fails with no stdout, so the "prints nothing" test passes on a failed command, and base tip vs merge-base was unstated. Repeats PR#130 Round 35 and the merge-base entry.
**Rule violated:** no formal rule, caught in review
**File:** docs/superpowers/specs/2026-09-28-review-simplification.md (rejections.md migration bullet)
**Caught by:** this review (isolated subagent, round 2)

## 2026-09-28 — PR#131 — Round 2: new guarded paths miss the hook prefilter
**What was wrong:** The spec adds scripts/gate_exceptions.txt and scripts/prep_review.py to both glob lists, but guard_protected_paths.py's _PROTECTED_FRAGMENTS prefilter matches neither, so the live guard would skip them.
**Rule violated:** no formal rule, caught in review
**File:** docs/superpowers/specs/2026-09-28-review-simplification.md (guard_protected_paths.py bullet)
**Caught by:** this review (isolated subagent, round 2)

## 2026-09-28 — PR#131 — Round 2: acceptance criterion could not fail
**What was wrong:** "check_grep_gates.py against origin/develop reports no hits" is vacuous: every rule is scoped to BASE...HEAD, which is empty on develop.
**Rule violated:** no formal rule, caught in review
**File:** docs/superpowers/specs/2026-09-28-review-simplification.md (Testing Strategy)
**Caught by:** this review (isolated subagent, round 2)

## 2026-09-28 — PR#131 — Round 2: pragma port described as a config edit
**What was wrong:** Pragma's Gate 8 is abstraction bloat, it has no CSV-concurrency gate, and architecture is Gate 10, so a script hardcoding FinanceTracker's gate set needs more than renumbering.
**Rule violated:** no formal rule, caught in review
**File:** docs/superpowers/specs/2026-09-28-review-simplification.md (Future Extension Points)
**Caught by:** this review (isolated subagent, round 2)

## 2026-09-28 — PR#131 — Round 2: regression and logging rules changed behavior silently
**What was wrong:** The one-line regression rule raises returning advisory MEDIUMs and non-blocking incidents.md items to HIGH without saying so, and the logging row drops manual-verification fixes, contradicting the spec's own kept-jobs table.
**Rule violated:** no formal rule, caught in review
**File:** docs/superpowers/specs/2026-09-28-review-simplification.md (Decisions: Regressions, Logging rows)
**Caught by:** this review (isolated subagent, round 2)

## 2026-09-28 — PR#131 — Round 3: overclaim that all Gate 9 greps are diff-scoped
**What was wrong:** The spec moved the Gate 9 greps into a BASE...HEAD script, but the UI-selector grep scans all of FinanceTrackerUITests/; 9 of 25 selectors match by label, not accessibilityIdentifier, so a mechanical check would fail every run. Repeats PR#105's Gate 9 scope overclaim.
**Rule violated:** no formal rule, caught in review
**File:** docs/superpowers/specs/2026-09-28-review-simplification.md:32, :45-47
**Caught by:** this review (isolated subagent, round 3)

## 2026-09-28 — PR#131 — Round 3: log-move PR ordered before the tooling it depends on
**What was wrong:** The move PR was to land first, but its EDITED exception needs prep_review.py --verify-move and a new /review rule that would not yet be on base; no bootstrap rule for prep_review.py was stated.
**Rule violated:** no formal rule, caught in review
**File:** docs/superpowers/specs/2026-09-28-review-simplification.md (rejections.md migration bullet)
**Caught by:** this review (isolated subagent, round 3)

## 2026-09-28 — PR#131 — Round 4: false claim that /review already requires the gates CI job
**What was wrong:** The spec justified removing /review's gate re-runs with "/review already requires gates to pass", but a missing gates check is a non-blocking note (review/SKILL.md:88-90, :230) and the job skips PRs outside pr-checks.yml's paths filter, so those PRs would get no gate checks at all. Repeats PR#130 and PR#127 false cross-skill claims.
**Rule violated:** no formal rule, caught in review
**File:** docs/superpowers/specs/2026-09-28-review-simplification.md:29-30
**Caught by:** this review (isolated subagent, round 4)

## 2026-09-28 — PR#131 — Round 4: .claude/context/ classified two ways
**What was wrong:** The move rule sends entries whose first path is under .claude/ (including .claude/context/) to pipeline-rejections.md, while the read trigger says .claude/context/ does not count, so those entries would never be loaded for the files they are about.
**Rule violated:** no formal rule, caught in review
**File:** docs/superpowers/specs/2026-09-28-review-simplification.md:38-39
**Caught by:** this review (isolated subagent, round 4)

## 2026-09-28 — PR#131 — Round 4: log split dropped pipeline history from /feature and /bugfix
**What was wrong:** /feature and /bugfix read only rejections.md; the spec moves 59 pipeline entries out of it without updating either skill, so pipeline work would start without its history.
**Rule violated:** no formal rule, caught in review
**File:** docs/superpowers/specs/2026-09-28-review-simplification.md (Architecture)
**Caught by:** this review (isolated subagent, round 4)

## 2026-09-28 — PR#131 — Round 5: decisions.md contradicted the spec on the TODO item
**What was wrong:** The decisions.md entry said option (1) cuts the TODO checklist item; the spec (after round 1) keeps it.
**Rule violated:** no formal rule, caught in review
**File:** .claude/context/decisions.md:52
**Caught by:** this review (isolated subagent, round 5)

## 2026-09-28 — PR#131 — Round 5: pipeline specs logged to pipeline-rejections.md but never read it
**What was wrong:** New findings on pipeline specs under docs/superpowers/ go to pipeline-rejections.md, but that path does not trigger reading the file, so repeat detection is lost for them.
**Rule violated:** no formal rule, caught in review
**File:** docs/superpowers/specs/2026-09-28-review-simplification.md:38-39
**Caught by:** this review (isolated subagent, round 5)

## 2026-09-28 — PR#131 — Round 5: reviewer's copy of pipeline-rejections.md unscoped
**What was wrong:** The spec did not require the isolated reviewer and /parallel-review to get only the base-branch copy of pipeline-rejections.md, as they do for rejections.md; built as written it would reintroduce the PR#130 own-log-entries leak.
**Rule violated:** no formal rule, caught in review
**File:** docs/superpowers/specs/2026-09-28-review-simplification.md (prep_review.py and parallel-review bullets)
**Caught by:** this review (isolated subagent, round 5)

## 2026-09-28 — PR#131 — Round 5: clean-tree check not updated for the new log
**What was wrong:** review/SKILL.md:44 exempts only rejections.md from git status; /review writing pipeline-rejections.md would fail the SHA-pin clean-tree check on the next round.
**Rule violated:** no formal rule, caught in review
**File:** docs/superpowers/specs/2026-09-28-review-simplification.md (Architecture)
**Caught by:** this review (isolated subagent, round 5)

## 2026-09-28 — PR#132 — Round 1: head-SHA evidence plus round cap could block a PR forever
**What was wrong:** Any head move after the last allowed round (code-review fixes, log commits, rebases) left no way to get evidence at the new head.
**Rule violated:** no formal rule, caught in review
**File:** docs/superpowers/specs/2026-09-28-pipeline-lanes.md
**Caught by:** this review (isolated subagent, design mode, round 1)

## 2026-09-28 — PR#132 — Round 1: pragma lanes required evidence pragma cannot produce
**What was wrong:** Pragma has no Xcode project for /gates and sync PRs carry no verdict, so required checks would block every pragma PR.
**Rule violated:** no formal rule, caught in review
**File:** docs/superpowers/specs/2026-09-28-pipeline-lanes.md
**Caught by:** this review (isolated subagent, design mode, round 1)

## 2026-09-28 — PR#132 — Round 1: pr_lane.py missed the hook prefilter
**What was wrong:** The new script's name matched none of _PROTECTED_FRAGMENTS, so the live guard would skip it. Repeats PR#131 round 2.
**Rule violated:** no formal rule, caught in review
**File:** docs/superpowers/specs/2026-09-28-pipeline-lanes.md
**Caught by:** this review (isolated subagent, design mode, round 1)

## 2026-09-28 — PR#132 — Round 1: false claim that setup.sh copies scripts/ wholesale
**What was wrong:** setup.sh copies six named scripts (pragma/scripts/setup.sh:117-124); new scripts would not reach adopters.
**Rule violated:** no formal rule, caught in review
**File:** docs/superpowers/specs/2026-09-28-pipeline-lanes.md
**Caught by:** this review (isolated subagent, design mode, round 1)

## 2026-09-28 — PR#132 — Round 1: /sync-workflow cannot carry the pragma port
**What was wrong:** It stages only .claude/skills/ and scaffold/, leaving root scripts, workflows and setup.sh changes behind.
**Rule violated:** no formal rule, caught in review
**File:** docs/superpowers/specs/2026-09-28-pipeline-lanes.md
**Caught by:** this review (isolated subagent, design mode, round 1)

## 2026-09-28 — PR#132 — Round 1: base_ref and head_ref empty on review events
**What was wrong:** The moved gates job would check out the default branch when triggered by pull_request_review.
**Rule violated:** no formal rule, caught in review
**File:** docs/superpowers/specs/2026-09-28-pipeline-lanes.md
**Caught by:** this review (isolated subagent, design mode, round 1)

## 2026-09-28 — PR#132 — Round 1: bootstrap rule did not cover the missing lane config
**What was wrong:** The first PRs could not be laned because the base branch has no config.
**Rule violated:** no formal rule, caught in review
**File:** docs/superpowers/specs/2026-09-28-pipeline-lanes.md
**Caught by:** this review (isolated subagent, design mode, round 1)

## 2026-09-28 — PR#132 — Round 1: a PR could edit its own workflow to pass review-evidence
**What was wrong:** The check ran from the PR's own pull_request workflow, which .github/** was not guarded against.
**Rule violated:** no formal rule, caught in review
**File:** docs/superpowers/specs/2026-09-28-pipeline-lanes.md
**Caught by:** this review (isolated subagent, design mode, round 1)

## 2026-09-28 — PR#132 — Round 1: release lane decided by branch name alone
**What was wrong:** Any release/* head skipped all review evidence; the path limit existed only in /release prose.
**Rule violated:** no formal rule, caught in review
**File:** docs/superpowers/specs/2026-09-28-pipeline-lanes.md
**Caught by:** this review (isolated subagent, design mode, round 1)

## 2026-09-28 — PR#132 — Round 1: release back-merge not handled
**What was wrong:** /release pushes develop directly, which the existing develop protection already forbids, and the spec did not lane the back-merge.
**Rule violated:** no formal rule, caught in review
**File:** docs/superpowers/specs/2026-09-28-pipeline-lanes.md
**Caught by:** this review (isolated subagent, design mode, round 1)

## 2026-09-28 — PR#132 — Round 2: release lane checked paths against the whole release delta
**What was wrong:** The round-1 fix checked release_paths against the PR's diff to main, which holds every change since the last release, so no release PR would get the release lane; /release checks develop...HEAD instead.
**Rule violated:** no formal rule, caught in review
**File:** docs/superpowers/specs/2026-09-28-pipeline-lanes.md
**Caught by:** this review (isolated subagent, design mode, round 2)

## 2026-09-28 — PR#132 — Round 2: gates would run TDD and integrity scripts over the release delta
**What was wrong:** Round 1's release-lane exit was dropped, so a required check could fail on a release PR with no waiver path.
**Rule violated:** no formal rule, caught in review
**File:** docs/superpowers/specs/2026-09-28-pipeline-lanes.md
**Caught by:** this review (isolated subagent, design mode, round 2)

## 2026-09-28 — PR#132 — Round 2: sync lane decided by branch name alone
**What was wrong:** Any sync/* head skipped review whatever it changed; the same flaw round 1 fixed for the release lane.
**Rule violated:** no formal rule, caught in review
**File:** docs/superpowers/specs/2026-09-28-pipeline-lanes.md
**Caught by:** this review (isolated subagent, design mode, round 2)

## 2026-09-29 — PR#133 — Round 1: release lane fails open when develop has moved on
**What was wrong:** check_review_evidence.py turned a None compare result (diverged or 404) into an empty list, and lane_for's all() over an empty list returned the release lane, so a release/* PR with app or pipeline commits needed no evidence. Repeats PR#132 Round 1, "release lane decided by branch name alone".
**Rule violated:** no formal rule, caught in review
**File:** scripts/check_review_evidence.py:159, scripts/check_pr_lane.py:105
**Caught by:** this review (isolated subagent)

## 2026-09-29 — PR#133 — Round 1: overclaim that Gate 11 enforces RED before GREEN for every task
**What was wrong:** test/SKILL.md said /feature's test-first order is "enforced by Gate 11", but Gate 11 checks only new ViewModel/Service/Repository files with a matching test file. Repeats PR#131 Round 1 and PR#105 Round 1 (overclaiming a gate's scope).
**Rule violated:** no formal rule, caught in review
**File:** .claude/skills/test/SKILL.md:12
**Caught by:** this review (isolated subagent)

## 2026-09-29 — PR#133 — Round 1: any account could post the verdict review-evidence reads
**What was wrong:** _latest_verdict accepted any review starting with the verdict header, without checking its author, so a third party could satisfy or block review_verdict.
**Rule violated:** no formal rule, caught in review
**File:** scripts/check_review_evidence.py:49
**Caught by:** this review (isolated subagent)

## 2026-09-29 — PR#133 — Round 1: release and sync lanes trusted a fork's branch name
**What was wrong:** lane_for received pr.head.ref without checking the head repo, so a fork branch named release/* or sync/* touching only lane paths could get an evidence-free lane.
**Rule violated:** no formal rule, caught in review
**File:** scripts/check_review_evidence.py:151
**Caught by:** this review (isolated subagent)

## 2026-09-29 — PR#133 — Round 1: renamed files skipped the citation check
**What was wrong:** check_citations.py listed files with --diff-filter=AM, so a renamed and edited spec or skill file (status R) had its added citations unchecked.
**Rule violated:** no formal rule, caught in review
**File:** scripts/check_citations.py:48
**Caught by:** this review (isolated subagent)

## 2026-09-29 — PR#137 — Round 1: re-cited a false claim about where the unit tests run
**What was wrong:** The spec's gates.yml bullet says every script "and the unit tests" run from the base checkout, and this PR re-cited it to gates.yml:70-96, which stops before the unit-test step; that step runs on the PR head (gates.yml:97-100).
**Rule violated:** no formal rule, caught in review
**File:** docs/superpowers/specs/2026-09-28-pipeline-lanes.md:88-90
**Caught by:** this review (isolated subagent)

## 2026-09-29 — PR#137 — Round 1: lane command base wrong for a hotfix's second PR
**What was wrong:** The new /gates Lane command said <base> is main for hotfix/*, but a hotfix's second PR targets develop (gates/SKILL.md:428, AGENTS.md), so its Lane line would diff against main.
**Rule violated:** AGENTS.md PR creation rule (a hotfix's second PR to develop passes --base develop)
**File:** .claude/skills/gates/SKILL.md:238
**Caught by:** this review (isolated subagent)

## 2026-09-29 — PR#142 — Round 1: /release told the agent to paste a gate summary without running /gates
**What was wrong:** The new feature-log step said to put `Gates run at <sha from git rev-parse HEAD>` in the docs-lane PR body "or review-evidence fails", never saying to run `/gates`, so an agent would write a gate-summary claim no gate run produced; Gate 5 would also fail on the absent `[Unreleased]` right after a release.
**Rule violated:** no formal rule, caught in review (contradicts gates/SKILL.md "Report every gate before opening the PR" and review/SKILL.md's rule that a pasted summary is a claim to verify)
**File:** .claude/skills/release/SKILL.md:125
**Caught by:** this review (isolated subagent)

## 2026-09-30 — PR#146 — Round 1: corrected claim left in one spec sentence
**What was wrong:** The PR corrected "review-evidence uses the base branch's workflow" at spec :30 and :150 but left the same claim at :172-173 ("`pull_request_target` has no workflow until the base has one"), so the spec still contradicted itself.
**Rule violated:** no formal rule, caught in review
**File:** docs/superpowers/specs/2026-09-28-pipeline-lanes.md:172
**Caught by:** this review (isolated subagent)

## 2026-09-30 — PR#152 — Round 1: stale citation left in the re-cited spec bullet
**What was wrong:** The PR re-pointed two `gates.yml` citations in the spec's gates bullet (`:70-96`→`:71-97`, `:97-100`→`:99-102`) but left `.github/workflows/gates.yml:70-71` for the release-lane skip, which is now a blank line and the step name (the `if` is `:72`); the CHANGELOG line claimed the spec cites the current lines. Repeats PR#146's "corrected claim left in one spec sentence".
**Rule violated:** no formal rule, caught in review
**File:** docs/superpowers/specs/2026-09-28-pipeline-lanes.md:93
**Caught by:** this review (isolated subagent)

## 2026-09-30 — PR#153 — Round 1: comment left describing the removed wait
**What was wrong:** The PR replaced `waitUntil` with `waitForImport()` but left the comment beside it saying "the `defer { isImporting = false }` this waitUntil is gated on": it named the removed helper and a `defer` that does not exist (the real one is `defer { importTask = nil }`). Repeats PR#146's "corrected claim left in one spec sentence".
**Rule violated:** no formal rule, caught in review
**File:** FinanceTrackerTests/ViewModels/ImportViewModelTests.swift:163
**Caught by:** this review (isolated subagent)

## 2026-09-30 — PR#153 — Round 1: CHANGELOG called #136 both open and fixed
**What was wrong:** The PR's new `[Unreleased]` Fixed bullet says the ThreadSanitizer crash (#136) is fixed, while the Changed bullet above it still said Concurrency Advisory stays optional "while its ThreadSanitizer crash (#136) is open".
**Rule violated:** no formal rule, caught in review
**File:** CHANGELOG.md:10
**Caught by:** this review (isolated subagent)

## 2026-09-30 — PR#153 — Round 1: test wait with no timeout could hang the suite
**What was wrong:** The new `FakeCategorySuggesting.waitUntilCalled(1)` suspends on a continuation with no timeout, and the test using it had no time limit, so a regression that skipped the suggester would hang the test run instead of failing it.
**Rule violated:** no formal rule, caught in review
**File:** FinanceTrackerTests/ViewModels/ImportViewModelTests.swift:876
**Caught by:** this review (isolated subagent)

## 2026-09-30 — PR#154 — Round 1: parallel-review still claimed its warning is derived
**What was wrong:** The PR gave `/parallel-review` Check 2 its own invocation-error warning (`:37`), but left `:11` ("derives its own by one documented substitution, not an independent copy") and `:52` (`/pr-followup`'s string with `before merging` → `before /gates`) saying it is derived from `/pr-followup`'s, so the file contradicted itself. Repeats "2026-09-08 — PR#105 — Round 3: duplication regression in the fallback wording".
**Rule violated:** no formal rule, caught in review
**File:** .claude/skills/parallel-review/SKILL.md:11
**Caught by:** this review (isolated subagent)

## 2026-09-30 — PR#154 — Round 1: review named only the plugin as the code-review source
**What was wrong:** After the PR moved `/pr-followup` to the built-in `code-review`, `/review`'s logging rule still said "code-review round" PR-body sections come "from `code-review:code-review`", which misleads about where that content comes from.
**Rule violated:** no formal rule, caught in review
**File:** .claude/skills/review/SKILL.md:268
**Caught by:** this review (isolated subagent)

## 2026-10-05 — PR#160 — Round 1: Gate 0 filter left as two copies
**What was wrong:** Issue #158 asked for one copy of the build-relevance pathspec, but Gate 0 and the importHash golden-test skip each kept a literal copy; the new test only caught them drifting apart, and the CHANGELOG and SKILL.md presented the two copies as intended.
**Rule violated:** no formal rule, caught in review
**File:** .claude/skills/gates/SKILL.md:36,212
**Caught by:** this review (isolated subagent)

## 2026-10-05 — PR#160 — Round 1: pathspec test matched only one exact spelling
**What was wrong:** `test_gate0_pathspec.py` extracted the pathspec only from `git diff develop...HEAD --name-only -- '*.swift' …`, so a copy written with other flags or ordering would not be checked.
**Rule violated:** no formal rule, caught in review
**File:** scripts/tests/test_gate0_pathspec.py
**Caught by:** this review (isolated subagent)

## 2026-10-07 — PR#163 — Round 1: stale citation left in the re-cited spec bullet
**What was wrong:** `docs/superpowers/specs/2026-09-28-pipeline-lanes.md:128` still cited `sync-workflow/SKILL.md:65` after this PR's own edit moved the cited line to `:67`. `check_citations.py` only checks that the line exists.
**Rule violated:** no formal rule, caught in review (repeats "2026-09-30 — PR#152 — Round 1: stale citation left in the re-cited spec bullet")
**File:** docs/superpowers/specs/2026-09-28-pipeline-lanes.md:128
**Caught by:** this review

## 2026-10-07 — PR#163 — Round 1: a new header claims the file restates no rules
**What was wrong:** `gates/reference.md:3` said nothing in it is a gate command, threshold or pass rule, while the file restates Gate 2's pass/fail reasoning, Gate 12's `[i]` status and the `/loop` stop condition.
**Rule violated:** no formal rule, caught in review
**File:** .claude/skills/gates/reference.md:3
**Caught by:** this review

## 2026-10-07 — PR#163 — Round 1: CHANGELOG states the blocking rule without its two exceptions
**What was wrong:** `CHANGELOG.md:12` said a MEDIUM blocks only as a defect in lines the PR changes, leaving out the unchanged-code-dependency and guard-bypass exceptions that `review/SKILL.md` keeps.
**Rule violated:** no formal rule, caught in review
**File:** CHANGELOG.md:12
**Caught by:** this review

## 2026-10-07 — PR#164 — Round 1: citation regex drops the leading dot
**What was wrong:** `scripts/check_finding_lines.py` parsed `.claude/skills/review/SKILL.md:40` as path `claude/skills/...`, so every `.claude/` finding was classed OUTSIDE and a real MEDIUM would be lowered to LOW.
**Rule violated:** no formal rule, caught in review
**File:** scripts/check_finding_lines.py
**Caught by:** this review

## 2026-10-07 — PR#164 — Round 1: round cap counts confirm verdicts
**What was wrong:** `check_review_evidence.py` counted `Round confirm` verdicts toward the two-round cap, contradicting `review/SKILL.md`, which says a confirm is not a round.
**Rule violated:** no formal rule, caught in review
**File:** scripts/check_review_evidence.py
**Caught by:** this review

## 2026-10-07 — PR#165 — Round 1: script verdict could override a failed gate
**What was wrong:** `review/SKILL.md:209-216` said `review_verdict.py` "prints the verdict", but it returns APPROVED whenever no finding blocks and never sees the gate-verification failures that force CHANGES REQUESTED.
**Rule violated:** no formal rule, caught in review
**File:** .claude/skills/review/SKILL.md
**Caught by:** this review

## 2026-10-07 — PR#165 — Round 1: dangling "two exceptions above" reference
**What was wrong:** `review/SKILL.md:224` referred to "the two exceptions above" after this PR deleted the text that defined them.
**Rule violated:** no formal rule, caught in review
**File:** .claude/skills/review/SKILL.md:224
**Caught by:** this review

## 2026-10-07 — PR#165 — Round 1: flags not type-checked
**What was wrong:** `review_verdict.py` accepted non-bool flags, so `"advisory": "false"` (a truthy string) turned a blocking MEDIUM into APPROVED.
**Rule violated:** no formal rule, caught in review
**File:** scripts/review_verdict.py
**Caught by:** this review

## 2026-10-07 — PR#178 — Round 1: review SKILL.md contradicts review_verdict.py
**What was wrong:** `review/SKILL.md:210` said the verdict flags "default false", but this PR makes `review_verdict.py` exit 2 on a non-advisory MEDIUM with none of `in_diff`, `depends_on_unchanged` or `guard_bypass` set.
**Rule violated:** no formal rule, caught in review
**File:** .claude/skills/review/SKILL.md:210
**Caught by:** this review

## 2026-10-07 — PR#181 — Round 1: gates SKILL.md contradicts check_tdd_commit_order.py
**What was wrong:** `gates/SKILL.md:299` said the mvvm preset scopes `Repositories/`, but `ARCHITECTURE_PRESETS["mvvm"]` scopes only `/Repositories/SwiftData/`, so a reader would think protocol files are gated.
**Rule violated:** no formal rule, caught in review
**File:** .claude/skills/gates/SKILL.md:299
**Caught by:** this review

## 2026-10-26 — PR#186 — Misleading isolation claim in doc comment
**What was wrong:** The rewritten `CategoryCandidate` doc said `CategorySuggesting`'s async requirement "runs off the caller's actor". With `SWIFT_APPROACHABLE_CONCURRENCY = YES` (`NonisolatedNonsendingByDefault`) it runs on the caller's actor, so the stated reason for the projection was wrong.
**Rule violated:** no formal rule, caught in review
**File:** FinanceTracker/Services/CategorySuggesting.swift:4
**Caught by:** this review

## 2026-10-28 — PR#191 — Wrong magnitude in a CHANGELOG known-issue entry
**What was wrong:** The Known issues entry for FB23627448 said precision loss starts at "100 trillion or more with cents". 16 significant digits with cents is a 14-digit integer part, so it starts at 10 trillion, and the PR's own test value `12345678901234.56` (about 12.3 trillion) rounds. Readers would have taken 10 to 100 trillion as safe.
**Rule violated:** no formal rule, caught in review
**File:** CHANGELOG.md:34
**Caught by:** this review

## 2026-11-02 — PR#197 — Round 1: stale citation left in the re-cited spec bullet
**What was wrong:** Inserting 7 lines into `.claude/skills/sync-workflow/SKILL.md` moved the `git add .claude/skills/ scaffold/` line from 67 to 74, but `docs/superpowers/specs/2026-09-28-pipeline-lanes.md:130` still cited `:67`. `check_citations.py` only checks the line exists.
**Rule violated:** no formal rule, caught in review (repeats PR#163 and PR#152 entries of the same name)
**File:** docs/superpowers/specs/2026-09-28-pipeline-lanes.md:130
**Caught by:** this review

## 2026-11-02 — PR#198 — Round 1: shell-run apply_patch with no inline heredoc headers bypasses the guard hook
**What was wrong:** `PATCH_TARGET` only matches `*** Update File:` headers at real line starts in the command text. On a `feature/*` branch, `printf '*** Begin Patch\n*** Update File: CLAUDE.md\n...' | apply_patch` (literal `\n`) and `apply_patch "$(cat p.patch)"` both exit 0, while the CHANGELOG and the `evaluate` comment read as if shell-run patches are covered. Ported unchanged from pragma #136, which has the same gap.
**Rule violated:** no formal rule, caught in review
**File:** .claude/hooks/guard_protected_paths.py:80
**Caught by:** this review

## 2026-11-11 — PR#201 — Round 1: Gate 5 passes on an empty [Unreleased] section
**What was wrong:** `scripts/check_gates.sh` Gate 5 runs `grep -A 10 "## \[Unreleased\]" CHANGELOG.md | grep -v "^##" | grep -v "^$"`. The 10-line window runs past an empty `[Unreleased]` section into the previous release's bullets, so `## [Unreleased]`, blank, `## [1.5.1]`, `### Fixed`, `- old thing` prints `- old thing` and the gate reports `[✓] CHANGELOG`. Ported unchanged from the old hand-run grep and from pragma #155, which has the same line.
**Rule violated:** no formal rule, caught in review
**File:** scripts/check_gates.sh:183
**Caught by:** this review

## 2026-11-11 — PR#201 — Round 1: Gate 14 golden test silently skips when $OUT does not survive
**What was wrong:** `.claude/skills/gates/SKILL.md` sets `OUT=$(mktemp -t check-gates)` in the check_gates.sh block, and Gate 14 later reads `"$OUT"` for the Build row. Shell variables do not carry across Bash tool calls, so with an empty `$OUT` both greps fail and the block prints `GOLDEN SKIP: Gate 1 did not pass`, reported as `[–]`: the `importHash` golden test is skipped after a passing build instead of failing closed.
**Rule violated:** no formal rule, caught in review
**File:** .claude/skills/gates/SKILL.md:194
**Caught by:** this review

## 2026-11-11 — PR#214 — Round 1: CHANGELOG states the delimiter and decimal-fallback rules without their exceptions
**What was wrong:** `CHANGELOG.md:27-28` (and the comment at `CSVImportService.swift:127`) said a delimiter tie goes to `;` and the decimal fallback applies when no amount is unambiguous; the code broke equal agreement by field count and also fell back on tied votes, dropping amounts written the other way. Repeats 2026-10-07 PR#163.
**Rule violated:** no formal rule, caught in review
**File:** CHANGELOG.md:27
**Caught by:** this review

## 2026-11-11 — PR#214 — Round 1: delimiter field-count tie-break regressed headerless `;` files
**What was wrong:** `detectDelimiter` compared `(agreeing, fields)`, so a headerless `;` file whose payees hold two commas (`2026-05-01;12,50;Doe, John, Jr`) split into more fields on `,` and was read as comma-delimited; every row failed to parse. The old `contains(";")` rule imported it.
**Rule violated:** no formal rule, caught in review
**File:** FinanceTracker/Services/CSVImportService.swift:139
**Caught by:** this review

## 2026-11-12 — PR#214 — code-review at 731f9da: delimiter detection failed on a one-field preamble line
**What was wrong:** `score` returned `(false, 0)` for both delimiters whenever the first record had one field, so a `;` bank export with a title line fell back to the tie rule. Fixed in e47842f.
**Rule violated:** no formal rule, caught in review
**File:** FinanceTracker/Services/CSVImportService.swift:109
**Caught by:** code-review

## 2026-11-12 — PR#214 — code-review at 731f9da: headerless `;` file read as comma-delimited on a tie
**What was wrong:** When both delimiters gave the same consistent field count, `,` won, so a headerless `2026-05-01;12,50;Bakery` file split on the decimal comma. Fixed in e47842f.
**Rule violated:** no formal rule, caught in review
**File:** FinanceTracker/Services/CSVImportService.swift:114
**Caught by:** code-review

## 2026-11-12 — PR#214 — code-review at 731f9da: an unclosed opening quote swallowed the rest of the file
**What was wrong:** A payee starting with `"` and never closed (`"Weird Al Tribute,12.50`) left `inQuotes` set to EOF, so every later row became one field and was dropped without warning. Fixed in e47842f.
**Rule violated:** no formal rule, caught in review
**File:** FinanceTracker/Services/CSVImportService.swift:87
**Caught by:** code-review

## 2026-11-12 — PR#214 — code-review at 731f9da: trailing-sign and currency-suffix amounts dropped
**What was wrong:** `12.50-` and `12.50 USD` parsed before the fix (as a prefix, then `abs`); the new full-match parser rejected them, so those rows were skipped silently. Fixed in e47842f.
**Rule violated:** no formal rule, caught in review
**File:** FinanceTracker/Services/CSVImportService.swift:144
**Caught by:** code-review

## 2026-11-12 — PR#214 — code-review at 731f9da: a leading `0` group was read as a thousands group
**What was wrong:** With `.` as the decimal separator, `"0,123"` was grouped as `0|123` and imported as 123. Fixed in e47842f.
**Rule violated:** no formal rule, caught in review
**File:** FinanceTracker/Services/CSVImportService.swift:154
**Caught by:** code-review

## 2026-11-12 — PR#214 — code-review at 731f9da: malformed amounts voted on the decimal separator
**What was wrong:** `1.2.3` passed the character filter and voted `,`, so a few malformed values could flip the separator for the whole file. Fixed in e47842f.
**Rule violated:** no formal rule, caught in review
**File:** FinanceTracker/Services/CSVImportService.swift:128
**Caught by:** code-review

## 2026-11-12 — PR#214 — code-review at 83a7bc1: a later quote closed a stray opening quote and swallowed rows
**What was wrong:** Unclosed-quote recovery only ran at EOF, so any later `"` closed the runaway field and every row in between was merged into one field and dropped. Fixed in ff6eca7.
**Rule violated:** no formal rule, caught in review
**File:** FinanceTracker/Services/CSVImportService.swift:102
**Caught by:** code-review

## 2026-11-12 — PR#214 — code-review at 83a7bc1: footer and summary rows voted on the decimal separator
**What was wrong:** Rows whose date did not parse (`Summe;1.234,56`, a second header) still voted, so a non-transaction line could flip the separator for the whole file. Fixed in ff6eca7.
**Rule violated:** no formal rule, caught in review
**File:** FinanceTracker/Services/CSVImportService.swift:148
**Caught by:** code-review

## 2026-11-12 — PR#214 — code-review at 83a7bc1: VT, FF, U+0085, U+2028 and U+2029 ended records
**What was wrong:** `char.isNewline` split unquoted fields on those characters, where the old code split only on `\n`, so a payee with a U+2028 broke its row. Fixed in ff6eca7.
**Rule violated:** no formal rule, caught in review
**File:** FinanceTracker/Services/CSVImportService.swift:115
**Caught by:** code-review

## 2026-11-12 — PR#214 — code-review at ff6eca7: letter currency markers dropped the row
**What was wrong:** The amount regex allowed only `\p{Sc}` or uppercase listed codes, so `R$ 10,00`, `10,00 kr` and `12.50 usd` were skipped silently. Fixed in 1acaafc.
**Rule violated:** no formal rule, caught in review
**File:** FinanceTracker/Services/CSVImportService.swift:184
**Caught by:** code-review

## 2026-11-12 — PR#214 — code-review at ff6eca7: Indian lakh grouping rejected
**What was wrong:** Grouping required every group after the first to have 3 digits, so `INR 1,23,456.78` was skipped although INR was a listed code. Fixed in 1acaafc.
**Rule violated:** no formal rule, caught in review
**File:** FinanceTracker/Services/CSVImportService.swift:206
**Caught by:** code-review

## 2026-11-12 — PR#214 — code-review at 1acaafc: a stale applyMapping wrote after reset or a second tap
**What was wrong:** The off-main parse let an earlier `applyMapping` finish after `reset()`, `loadCSV()` or a second tap and overwrite `pendingTransactions` and `step`. Fixed in 69eee13 (`mappingGeneration`).
**Rule violated:** no formal rule, caught before this review
**File:** FinanceTracker/ViewModels/ImportViewModel.swift:105
**Caught by:** code-review

## 2026-11-12 — PR#214 — code-review at 1acaafc: an inch-mark quote closed a stray quote and swallowed rows
**What was wrong:** A stray `"` closed by `27"` at a line end made one field of the dated rows between them. Fixed in 69eee13 (a field that would hold a later row reads its quote as a literal).
**Rule violated:** no formal rule, caught before this review
**File:** FinanceTracker/Services/CSVImportService.swift:111
**Caught by:** code-review

## 2026-11-12 — PR#214 — code-review at 69eee13: a superseded applyMapping returned normally and ran loadSuggestions on stale data
**What was wrong:** The 69eee13 stale guard returned instead of throwing, so ImportSheet's Task ran `loadSuggestions()` on the previous attempt's rows. Fixed in 98146c4 (throws `CancellationError`, which the sheet ignores).
**Rule violated:** no formal rule, caught before this review
**File:** FinanceTracker/ViewModels/ImportViewModel.swift:121
**Caught by:** code-review

## 2026-11-12 — PR#214 — code-review at 69eee13: a multi-line memo with a dated line was split into a phantom row
**What was wrong:** The 69eee13 stray-quote check fired on any later line with a date, so `"Card purchase\n11/10/2026, Store"` was split. Fixed in 98146c4 (the line also needs a row's field count) and, for the first record of a headerless file, in 59f3678 (width from the fields around the quoted one).
**Rule violated:** no formal rule, caught before this review
**File:** FinanceTracker/Services/CSVImportService.swift:111
**Caught by:** code-review

## 2026-11-12 — PR#214 — code-review at 69eee13: CR/DR suffixes and apostrophe/thin-space grouping dropped rows
**What was wrong:** `12.50 CR`, `12.50 DR`, `1'234.50`, `1’234.50` and thin-space grouping, which the old prefix parse read, were skipped by the strict parser. Fixed in 98146c4.
**Rule violated:** no formal rule, caught before this review
**File:** FinanceTracker/Services/CSVImportService.swift:201
**Caught by:** code-review

## 2026-11-12 — PR#214 — CI at 59f3678: applyMapping tests raced on Task.yield()
**What was wrong:** Tests that reset or re-tapped mid-parse relied on one `Task.yield()` to put `applyMapping` mid-flight; under load the Task had not started, so CI Unit Tests failed. Fixed in 07c1386 and 6f950a1 (the fake holds `existingHashes()` until released).
**Rule violated:** no formal rule, caught before this review
**File:** FinanceTrackerTests/ViewModels/ImportViewModelTests.swift:112
**Caught by:** CI and code-review

## 2026-11-12 — PR#226 — Review doc marks a partly done item as fully done
**What was wrong:** The pipeline-review settings-hygiene item is ticked `[x]` and the file is `addressed: true`, but the PR removes only 4 of the listed `.claude/settings.json` entries (`pkill -f serve_csv.py` and two `rm -rf /tmp/*.xcresult *` entries remain). There is no deferral note, so the doc claims more than the diff did.
**Rule violated:** no formal rule, caught in review
**File:** docs/pipeline-review/2026-11-12.md:37
**Caught by:** this review

## 2026-11-14 — PR#228 — Hook command broken by quoting
**What was wrong:** The reworded `PostToolUse` skill-edit reminder in `.claude/settings.json` put `don't` inside a single-quoted `echo '...'`. The apostrophe ended the quote, so the whole hook command failed to parse (`bash -n` exit 2) and the reminder could never fire. JSON validation passed, so the break was invisible until the command itself was syntax-checked.
**Rule violated:** no formal rule, caught in review
**File:** .claude/settings.json:155
**Caught by:** this review

## 2026-11-14 — PR#231 — Cross-repo port copied a pragma-only fact
**What was wrong:** The FinanceTracker port of pragma's Gate 4 `sync/*` fix kept pragma's rationale in the CHANGELOG and in the test comment: "`pipeline_lanes.json` defines a `sync` lane". FinanceTracker's lanes config has no `sync` lane, so both statements were false in this repo.
**Rule violated:** no formal rule, caught in review
**File:** CHANGELOG.md:10, scripts/tests/test_check_gates.py
**Caught by:** this review

## 2026-11-14 — PR#233 — Release mode skipped gates for any release/* branch
**What was wrong:** `check_gates.sh` release mode printed N/A for Gates 1-2 and 6-9 on every `release/*` branch, so a release commit that adds untested code (lane `app`) passed with exit 0.
**Rule violated:** no formal rule, caught in review
**File:** scripts/check_gates.sh:49
**Caught by:** this review

## 2026-11-17 — PR#234 — Round 1: `git${IFS}apply` ran git apply on feature/* unseen
**What was wrong:** `DIFF_TOOL_NAME` needed whitespace after `git`, and the tokenizer reads `git${IFS}apply` as one word (zsh `git${=IFS}apply` even as an assignment), so the hook exited 0 and the zsh form overwrote `CLAUDE.md` on a feature branch.
**Rule violated:** no formal rule, caught in review (guard bypass)
**File:** .claude/hooks/guard_protected_paths.py (diff_apply_dirs)
**Caught by:** this review

## 2026-11-17 — PR#234 — Round 1: relative and symlinked diff-header names reached a feature repo
**What was wrong:** only absolute or `..` diff-header names were read and paths resolved lexically, so a diff naming `feat/CLAUDE.md` from a non-repo parent folder, `lnk2/CLAUDE.md` through a chore-repo symlink, and `git -C lnk/.. apply` wrote into a `feature/*` repo with exit 0.
**Rule violated:** no formal rule, caught in review (guard bypass)
**File:** .claude/hooks/guard_protected_paths.py (diff_header_dirs, named_dirs)
**Caught by:** this review

## 2026-11-17 — PR#234 — Round 1: docs said only a variable-named diff file blocks on every branch (repeats PR#163, PR#214)
**What was wrong:** CHANGELOG and `gates/reference.md` said only a file named through a variable or `$( )` blocks on every branch, but any `$` or backtick outside single quotes in a patch-tool command does (`npm version patch -m "v$V"`).
**Rule violated:** repeats the 2026-10-07 PR#163 and 2026-11-11 PR#214 entries (CHANGELOG states a blocking rule without its exceptions)
**File:** CHANGELOG.md, .claude/skills/gates/reference.md
**Caught by:** this review

## 2026-11-17 — PR#234 — Round 2: uncached realpath let a deep-tree patch-tool check outrun the hook timeout (repeats PR#140)
**What was wrong:** the round-1 fix's `resolve_both()` called `os.path.realpath` per path inside loops capped only by item count, so 24 deep `a/.../../n` header names ran 82 s (over 120 s on Python 3.9), past the 60 s hook timeout, which fails open.
**Rule violated:** repeats the pragma 2026-11-03 PR#140 Round 6/7 entries (super-linear work lets a hook timeout fail open)
**File:** .claude/hooks/guard_protected_paths.py (resolve_both, diff_header_dirs)
**Caught by:** this review

## 2026-11-17 — PR#234 — Round 2: `git${IFS}apply` behind find -exec, watch or parallel still ran unseen
**What was wrong:** the round-1 fix checked for a `$`-built `git` word only up to the parsed command word, so `find . -exec git${IFS}apply x.diff ';'`, `watch`, `parallel` and `chronic` forms exited 0 on feature/* and wrote `CLAUDE.md`; the docs said such a word "counts as a run".
**Rule violated:** no formal rule, caught in review (guard bypass)
**File:** .claude/hooks/guard_protected_paths.py (diff_apply_dirs), CHANGELOG.md, .claude/skills/gates/reference.md
**Caught by:** this review

## 2026-11-17 — PR#234 — Repo walk after the 20 s deadline still let the hook run past its timeout (repeats pragma PR#140)
**What was wrong:** the round-2 fix's deadline guarded only `resolve_both`/`existing_dir`; the later `for d in dirs` loop ran an uncached `repo_root` per (duplicated) directory, so `patch` + `-da ` x 8000 from a 430-deep cwd ran over 70 s and fails open. Found by pragma#196's confirm review of the same hook after this PR's round 3.
**Rule violated:** repeats the pragma 2026-11-03 PR#140 Round 6/7 entries (super-linear work lets a hook timeout fail open)
**File:** .claude/hooks/guard_protected_paths.py (evaluate repo walk)
**Caught by:** akshaypimprikar/pragma#196 Round confirm on 2d71985

## 2026-11-18 — PR#234 — Write-target loop had no deadline, so the hook could still run past its timeout (repeats PR#140 in pragma)
**What was wrong:** the final `for abs_path, kind in candidates` loop ran a `git rev-parse` per write target with no dedupe and no deadline; `>CLAUDE.md;` x2800 plus a write to a feature repo's CLAUDE.md (30.9 KB) from a 430-deep chore cwd ran over 70 s, so the protected write fails open.
**Rule violated:** repeats pragma's 2026-11-03 PR#140 Round 6/7 entries (super-linear work lets a hook timeout fail open)
**File:** .claude/hooks/guard_protected_paths.py (evaluate write-target loop)
**Caught by:** this review (Round confirm on e50724f)

## 2026-11-18 — PR#234 — Narrowing the `git$` match to absolute paths let relative and `~` paths through
**What was wrong:** the `(?:/[^$`]*/)?git[$`]` match only took a leading `/`, so `cd /usr/bin && ./git${IFS}apply x.diff` and `xargs ~/git${IFS}apply x` exited 0 on feature/*; the earlier basename check blocked them.
**Rule violated:** a false-block fix must not reopen a bypass the previous form closed
**File:** .claude/hooks/guard_protected_paths.py (diff_apply_dirs)
**Caught by:** this review (Round confirm on e50724f)

## 2026-11-18 — PR#234 — Shell apply_patch names x directories built before any deadline (repeats PR#140 in pragma)
**What was wrong:** `patch_targets` built every (name, directory) pair before `dirs` was deduped or any deadline applied; 3,000 `cd .;` plus an 800-name `apply_patch` heredoc from a 430-deep cwd took 99 s on `/usr/bin/python3`, so the hook timed out and failed open.
**Rule violated:** repeats pragma's 2026-11-03 PR#140 Round 6/7 entries and the 2026-11-18 write-target timeout entry
**File:** .claude/hooks/guard_protected_paths.py (evaluate, patch_targets)
**Caught by:** this review (Round confirm on 82b251e)

## 2026-11-18 — PR#234 — Documented a reopened bypass instead of closing it
**What was wrong:** `find . -exec bin/git${IFS}apply` was listed as "not seen"; `eval`, `find -exec`, `watch` and `parallel` with a bare relative path to a `$`-built git ran unseen on feature/* and changed CLAUDE.md.
**Rule violated:** the 2026-11-18 "a false-block fix must not reopen a bypass the previous form closed" rule
**File:** .claude/hooks/guard_protected_paths.py (diff_apply_dirs)
**Caught by:** this review (Round confirm on 82b251e)

## 2026-11-18 — PR#234 — A closed launcher list for the `git$` word check kept leaking
**What was wrong:** the `git$` word check ran only after `eval`/`watch`/`parallel`/`find -exec`; `trap`, `fd -x`, `entr` and quotes inside an eval string still ran unseen on feature/*.
**Rule violated:** pragma #140's lesson (a denylist of ways to run a tool keeps leaking; fail closed instead)
**File:** .claude/hooks/guard_protected_paths.py (diff_apply_dirs)
**Caught by:** background security scan on c237e95

## 2026-11-18 — PR#234 — `git$` word check missed decoded, expanded and slash-split spellings
**What was wrong:** the `git$` word check matched the raw basename only, so `$'git'${IFS}apply`, `$"git"${IFS}apply`, `g${EMPTY}it${IFS}apply`, `gi{t,}${IFS}apply`, `g$(:)it${IFS}apply` and `git${IFS//x/}apply` (basename `}apply`) ran unseen on feature/*.
**Rule violated:** pragma #140's lesson (normalize the way the shell does, or fail closed; names_tool() already did for apply_patch)
**File:** .claude/hooks/guard_protected_paths.py (diff_apply_dirs, diff_apply_runs)
**Caught by:** background security scans on bb14038

## 2026-11-18 — PR#234 — Letter matching for a spelled `git` missed default text and options
**What was wrong:** the `gitapply`/`gitam` letter match dropped `${X:-text}` default text and needed `apply` right after `git`: `${E:-git}${IFS}apply`, `gi${E:-t}${IFS}apply` and `g${E}it${IFS}-C${IFS}<feature repo>${IFS}apply` ran unseen (cross-repo from a chore cwd too), and `$` words like `git-amend` false-blocked on every branch.
**Rule violated:** repeats the 2026-11-18 "`git$` word check missed decoded, expanded and slash-split spellings" entry; normalize like the shell, then parse, instead of matching letters
**File:** .claude/hooks/guard_protected_paths.py (shell_variants, diff_apply_runs)
**Caught by:** this review (Round confirm on 1a82edd)

## 2026-11-18 — PR#234 — Two fixed readings of a `$`-built command missed run-time git names, and the depth cap failed open
**What was wrong:** the reparse of two fixed variants missed a `git` name built from mixed `:-`/`:+` defaults, `${1:-git}`/`${A[0]:-git}`/`${!A:-git}`/zsh flags, an escaped `}`, a line continuation, `${E:-git} "$@"`, an unquoted `$( )` (regression), and three `bash -c` levels (depth cap failed open, regression); an alias on its own line was not seen either.
**Rule violated:** repeats the 2026-11-18 "Letter matching for a spelled `git`" entry; a command name the hook cannot read must count as a run
**File:** .claude/hooks/guard_protected_paths.py (may_name_git, diff_apply_runs)
**Caught by:** this review (Round confirm on 9c0bc10)

## 2026-11-18 — PR#234 — Command-word-only spelled-git check, cubic letter regex, `${=A:-git}`, alias list and `${HOME}` false block
**What was wrong:** `may_name_git()` read only the command word, so `eval`, `find -exec`, `trap`, `| sh` and `env -S` ran a spelled `g${E}it${IFS}apply` unseen; its `g.*i.*t` regex was cubic, so a 15 KB word ran past the 60 s timeout and failed open; zsh `${=A:-git}` was skipped as an assignment; the closed alias-value regex leaked (`alias a=g''it`, `al''ias`); and `${HOME}/go/bin/gitleaks`-style paths false-blocked on every branch.
**Rule violated:** repeats the "Two fixed readings of a `$`-built command" entry and pragma #140's timeout lesson; reparse every word and keep every scan linear
**File:** .claude/hooks/guard_protected_paths.py (may_name_git, diff_apply_runs, real_command_index)
**Caught by:** this review (Round confirm on 7d6f2b4)

## 2026-11-18 — PR#234 — Stricter assignment regex, quadratic flag loops and a split alias definition
**What was wrong:** the a882ff1 fix added three bypasses: a stricter assignment regex stopped at the first `]`, so `a[$(echo 1)]=1 rm CLAUDE.md` ran unseen (regression); the widened `DEFAULT_EXPANSION` had two adjacent flag loops, so a 9 KB nested `${!!!...` ran 64-75 s, past the hook timeout (fails open); and `alias \<NL>a=git` split the alias definition past the check. Glob words behind a launcher, zsh `aliases[...]` and `hash -p` were not seen either.
**Rule violated:** repeats the PR#140 timeout entries (keep every regex linear, one loop per character class) and the "closed alias list" half of the previous entry; a stricter parser rule needs a regression row for each shape it stops matching
**File:** .claude/hooks/guard_protected_paths.py (real_command_index, DEFAULT_EXPANSION, ALIAS_DEFINITION, diff_apply_runs)
**Caught by:** this review (Round confirm on bdf7529)

## 2026-11-19 — PR#234 — Subscript tail after `${...}` hid the command, and the glob scan was quadratic
**What was wrong:** the restored assignment skip did not skip `${x}]=1` (the tail of `a[$(echo 1)${x}]=1` after the tokenizer split at `(`), so `a[$(echo 1)${x}]=1 rm CLAUDE.md` ran unseen; `glob_names_tool()`'s fnmatch was quadratic on `[a` runs, so 3 `bash -c` levels of 32 KB took 59 s on Python 3.9 (the hook fails open at 60 s); zsh `=rm`, `/bin/r[m=]`, command tables (`BASH_CMDS`, zsh `commands[`/`functions[`/`galiases[`), `hash name=value` and a quoted `eval` glob string also ran unseen
**Rule violated:** repeats the 2026-11-18 "Stricter assignment regex" entry and the PR#140 timeout entries; after ~10 confirm rounds of letter matching, Akshay chose a fail-closed redesign (a command the hook can't read in full is a possible run) instead of another targeted round
**File:** .claude/hooks/guard_protected_paths.py (real_command_index, glob_names_tool, ALIAS_DEFINITION, diff_apply_runs)
**Caught by:** this review (Round confirm on c0fade2 / 3ed7c88) and background security scans on acd9427/c0fade2

## 2026-11-19 — PR#234 — The fail-closed redesign read one alias word and missed stdin shells with options
**What was wrong:** `defines_alias()` read only the first `alias`/`hash` word in a command part, so `FOO=alias hash -p /usr/bin/git g; g apply x.diff` ran unseen (regression from c0fade2); the stdin-shell rule treated an option argument (`bash -o pipefail`, `-O extglob`, `--rcfile F`), `-s --` or `/dev/stdin` as a script, so a piped spelled `git apply` ran unseen; `echo apply | xargs -I{} git {} x.diff` passed (regression); `COMMAND_TABLE` was quadratic (19.6 s on 3.9); `find` was missing from the no-exec list and `let`/`hash`/subscript forms in quoted prose blocked on feature/*
**Rule violated:** a fail-closed rule must fail closed on every shape it does not parse (an option it does not model counts as a script it cannot read); repeats the PR#140 timeout entries (no `\w*` prefix before a literal) and the 2026-11-18 "closed alias list" entry
**File:** .claude/hooks/guard_protected_paths.py (defines_alias, reads_stdin_script, COMMAND_TABLE, eval_form, diff_apply_runs)
**Caught by:** this review (Round confirm on f69b07e / b2b77ec)

## 2026-11-19 — PR#196 — Regex quote stripping and exact option words reopened confirmed bypasses
**What was wrong:** `defines_alias()` dropped "quoted strings holding a space" with regexes that did not track the open quote, so `echo "it's"; hash -p /usr/bin/git g; echo "it's"; g apply x.diff` paired the two apostrophes and hid the definition (regression from f69b07e); the stdin-shell rule matched only exact `-o`/`-O` words and literal `/dev/stdin`, so `bash -euo pipefail`, `/dev/./stdin` and `///dev/stdin` read a piped spelled `git apply` unseen (confirm8 HIGH 2 named `-euo pipefail`); removing glob characters from `SHELL_TEXT` let `ssh h '/usr/bin/gi?' apply x.diff` pass (regression)
**Rule violated:** parse quotes with the one tokenizer the hook trusts, never a second regex; a fail-closed rule must cover the general form of a named repro (option clusters, path spellings), not the literal string; repeats the 2026-11-19 f69b07e entry
**File:** .claude/hooks/guard_protected_paths.py (defines_alias, reads_stdin_script, stdin_file, code_text, diff_apply_runs)
**Caught by:** this review (Round confirm on c098069)

## 2026-11-19 — PR#196 — The parser read shell comments as code
**What was wrong:** `strip_heredocs_and_newlines()` and `tokenize()` had no notion of `#` comments, so `true # it's` NL `g$(echo it) apply x.diff` NL `true # it's` paired the two commented apostrophes into one quoted word and ran `git apply` unseen; `true # <<'E'` dropped the next lines as a heredoc body; a commented trailing backslash joined the next line into the comment; `echo hi # don't` false-blocked (pre-existing since the parser was written)
**Rule violated:** the hook must read a command the way the shell reads it before applying any rule; every quote-pairing pass needs the shell's comment rule too
**File:** .claude/hooks/guard_protected_paths.py (cut_comment, strip_heredocs_and_newlines)
**Caught by:** self-check while fixing the c098069 confirm (eighth session)

## 2026-11-19 — PR#196 — The comment cut trusted the previous raw character
**What was wrong:** `cut_comment()` (a55f7ae) cut at a `#` after an escaped space or `;`, after a continuation, after `$( )`/`<( )`, inside backticks and inside nested `"${x:+"..."}"` quotes, dropping commands bash runs (`echo a\ #x; git apply x.diff`, regression); a quoted or escaped `<<E` still dropped the next lines as a heredoc (pre-existing); quoted globs with no `/` after an ssh host, `gxargs`/`sem`, `for GIT_EDITOR in`, `${GIT_EDITOR:=}` and built `printf -v` names were not read
**Rule violated:** a parse step that removes text must remove only what it is sure the shell ignores; when unsure, keep the text (over-reading can only block); repeats the 2026-11-19 comment-parsing entry
**File:** .claude/hooks/guard_protected_paths.py (cut_comment, strip_heredocs_and_newlines, code_text, sets_runs_name, defines_alias)
**Caught by:** this review (Round confirm on a55f7ae)

## 2026-11-20 — PR#196 — Fail-closed fixes over-reached into common commands
**What was wrong:** the a55f7ae confirm fixes blocked ordinary commands on feature/*: a comment with an apostrophe after any `$(`/`${`/backtick on the line (`VERSION=$(cat VERSION) # don't touch`), `for ENV in dev prod`, `${ENV:-dev}` and commit prose naming `for PAGER`, quoted globs to cargo/go/mvn/gradle/rsync, `read -r -p "$PROMPT" ans`
**Rule violated:** every fail-closed widening needs a false-block sweep over common developer commands before it ships, not only bypass repros
**File:** .claude/hooks/guard_protected_paths.py (cut_comment, RUNS_NAME_SET, code_text call, GLOB_DATA_TOOLS, sets_runs_name)
**Caught by:** this review (scoped final Round confirm on 440aa92)

## 2026-11-21 — PR#196 — Narrowing a fail-closed rule by anchoring reopened bypasses
**What was wrong:** the 8fcc0cf narrowing anchored `for NAME in` to a few command starts and skipped `read` operands after any flag word, so `{ for GIT_EDITOR in ...`, `! for`, zsh `for NAME (...)`, `read -d -p GIT_EDITOR` and zsh `read -t NAME` set an editor unseen (regressions); `builds_command_name` searched the command once per name (12 s at 32 KB)
**Rule violated:** narrow a fail-closed rule by what the matched text holds, not by where it starts; run the bypass repros of the rule being narrowed before shipping the narrowing
**File:** .claude/hooks/guard_protected_paths.py (RUNS_NAME_SET, sets_runs_name, builds_command_name)
**Caught by:** this review (scoped Round confirm on 8fcc0cf)

## 2026-11-21 — PR#196 — A text regex for `for NAME in` failed both ways three rounds running
**What was wrong:** the 3e7b192 `for` pattern dropped `"` from its value class, so `for GIT_EDITOR in "gi? apply x.diff;:"` set an editor unseen (regression), and, unanchored, it matched prose (`--body "use for PAGER and for ENV in CI"`)
**Rule violated:** a shell-structure rule (loop, assignment, command position) must read the tokenizer words, never the raw text; repeats the 2026-11-19 "parse quotes with the one tokenizer" entry
**File:** .claude/hooks/guard_protected_paths.py (RUNS_NAME_SET, loops_runs_name)
**Caught by:** this review (scoped Round confirm on 3e7b192)

## 2026-11-21 — PR#196 — A per-word tail scan made the for-loop check quadratic
**What was wrong:** `loops_runs_name()` (c0f464a) sliced and scanned the rest of the segment for every `for` word, so `for ENV in ` x 32 KB took 12-20 s on /usr/bin/python3 (deadline 20 s, hook limit 60 s)
**Rule violated:** every per-word check in the hook must be linear in the segment (precompute suffix state); repeats the PR#140 timeout entries
**File:** .claude/hooks/guard_protected_paths.py (loops_runs_name)
**Caught by:** this review (scoped Round confirm on c0f464a)

## 2026-12-30 — PR#236 — `wholeNumberValue` accepted non-digit numerals in a typed amount
**What was wrong:** `AmountInput.decimal(from:)` mapped each character with `wholeNumberValue`, which also returns a value for superscripts and circled numbers, so `5²` parsed as 52 and `1①` as 11 instead of being rejected
**Rule violated:** no formal rule, caught in review
**File:** FinanceTracker/Services/AmountInput.swift:15
**Caught by:** this review (Round 1)

## 2026-12-30 — PR#237 — The CSV sign guess reversed every row of a deposit-heavy bank file
**What was wrong:** `CSVImportService.guessSpendingSign` took the sign most rows use as spending for every account, so a savings or payroll file with more deposits than withdrawals preselected "Positive" and imported deposits as spending and withdrawals as income
**Rule violated:** no formal rule, caught before this review
**File:** FinanceTracker/Services/CSVImportService.swift:70
**Caught by:** code-review pass (medium, at ee17e43)

## 2026-12-30 — PR#237 — A hand-picked spending sign was silently replaced by the guess
**What was wrong:** both `.onChange` handlers in `ImportSheet` (amount column, account) reassigned the "Spending is shown as" value from the guess even after the user had picked one, so a card file set to Negative by hand could flip back to Positive and save every charge as income
**Rule violated:** no formal rule, caught before this review
**File:** FinanceTracker/Views/Import/ImportSheet.swift:318
**Caught by:** code-review pass (medium, at 66d25d7)

## 2026-12-30 — PR#237 — Preview rows keyed on importHash after rows sharing a hash could differ in type
**What was wrong:** the import preview's `ForEach` used `importHash` as the row ID; the hash ignores the sign, so a same-day purchase and refund with the same payee and amount in one file shared an ID while showing different types, and SwiftUI could draw the wrong color or chip
**Rule violated:** no formal rule, caught in review
**File:** FinanceTracker/Views/Import/ImportSheet.swift:354
**Caught by:** this review (Round 1)

## 2026-12-31 — PR#238 — Row guard alone left removed transactions in view-model lists
**What was wrong:** The first crash fix only guarded `TransactionRow` with `isRemovedFromStore`. `TransactionViewModel` and `DashboardViewModel` still held the cascade-deleted transactions until their next `load()`, so the list showed blank, tappable, swipeable rows (onDelete on a removed model), and any re-diff of the stale array would read `tx.id` on a removed model and trap.
**Rule violated:** no formal rule, caught before this review
**File:** `FinanceTracker/Views/Transactions/TransactionRow.swift:8` (fixed by `AccountViewModel.onAccountDeleted` reloading the other view models, `FinanceTracker/ContentView.swift`)
**Caught by:** code-review pass

## 2026-12-31 — PR#238 — Reload callback skipped when the re-fetch after a saved delete throws
**What was wrong:** `AccountViewModel.delete` called `onAccountDeleted?()` after `accounts = try accountRepo.fetchAll()`, but `accountRepo.delete` had already saved the cascade delete; a throwing re-fetch skipped the reload and left other view models holding removed transactions.
**Rule violated:** no formal rule, caught before this review
**File:** `FinanceTracker/ViewModels/AccountViewModel.swift:74` (now `defer { onAccountDeleted?() }` right after the delete)
**Caught by:** code-review pass

## 2026-12-31 — PR#239 — File picker showed "couldn't be read" for a cancel and for unscoped readable files
**What was wrong:** `ImportSheet`'s `fileImporter` handler sent every `.failure` (a `CocoaError.userCancelled` too) and every `startAccessingSecurityScopedResource() == false` to `markFileUnreadable()`, so a cancel or a file that reads without a scope showed the error alert and imported nothing.
**Rule violated:** no formal rule, caught before this review
**File:** `FinanceTracker/Views/Import/ImportSheet.swift:38` (cancel ignored, read tried either way, stop only after a successful start)
**Caught by:** code-review pass

## 2026-12-31 — PR#239 — UI test checked the alert was gone right after tapping Cancel
**What was wrong:** `testAccountDeleteAsksFirstAndCancelKeepsIt` asserted `XCTAssertFalse(alert.exists)` straight after the Cancel tap, racing the dismissal animation.
**Rule violated:** no formal rule, caught before this review
**File:** `FinanceTrackerUITests/UITestAccountFlowTests.swift:92` (now `waitForNonExistence`)
**Caught by:** code-review pass

## 2026-12-31 — PR#239 — Category and budget deletes left removed budgets in other view models
**What was wrong:** Only account deletes reloaded the other view models. Deleting a category (which cascades to its budgets) or a budget left `DashboardViewModel` and `BudgetViewModel` holding removed `Budget` models whose `budget.category` reads trap; repeats the PR#238 row-guard entry.
**Rule violated:** no formal rule, caught before this review
**File:** `FinanceTracker/ViewModels/CategoryViewModel.swift:36`, `FinanceTracker/ViewModels/BudgetViewModel.swift:96` (now `onDeleted`, wired in `FinanceTracker/ContentView.swift`)
**Caught by:** manual verification (isolated `/review` judgment pass at b02b822, not posted)

## 2026-12-31 — PR#239 — A saved add or delete was reported as failed when only the re-fetch threw
**What was wrong:** `add`/`delete` saved and then re-fetched in one `try`, so a failed re-fetch showed "Couldn't save/delete" and kept the Add sheet open, inviting a retry that stored the item twice.
**Rule violated:** no formal rule, caught before this review
**File:** `FinanceTracker/ViewModels/ShowsErrors.swift:22` (`refreshAfterSave`)
**Caught by:** manual verification (isolated `/review` judgment pass at b02b822, not posted)

## 2026-12-31 — PR#239 — Budget detail could redraw on a budget deleted with its category
**What was wrong:** The new Budgets reload after a category delete could redraw an open `BudgetDetailView` on a removed `Budget`, reading `budget.category` (the 2026-12-30 deleted-model trap).
**Rule violated:** no formal rule, caught before this review
**File:** `FinanceTracker/Views/Budgets/BudgetDetailView.swift:11` (`Budget.isRemovedFromStore`, "Budget Deleted")
**Caught by:** code-review pass

## 2026-12-31 — PR#239 — Refresh failure for a category added from New Budget showed only on Settings
**What was wrong:** `AddCategorySheet` presented from `AddBudgetSheet` reported a failed refresh on `categoryVM.errorMessage`, which only `SettingsView` shows.
**Rule violated:** no formal rule, caught before this review
**File:** `FinanceTracker/Views/Budgets/AddBudgetSheet.swift:68`
**Caught by:** code-review pass

## 2026-12-31 — PR#239 — Budget rows and Dashboard cards read a budget deleted with its category
**What was wrong:** After `Budget.isRemovedFromStore` guarded only `BudgetDetailView`, `BudgetRow` and `BudgetProgressCard` still read `budget.category` and could redraw before the reload dropped a cascade-deleted budget; repeats the 2026-12-31 incident "Deleting an account with transactions crashed the app" (reload alone did not fix it).
**Rule violated:** no formal rule, caught in review
**File:** `FinanceTracker/Views/Budgets/BudgetListView.swift:75`, `FinanceTracker/Views/Dashboard/DashboardView.swift:97`
**Caught by:** this review

## 2026-12-31 — PR#240 — Name-based test exemption skipped test-path files when checking what remains
**What was wrong:** The first exemption looked only at non-test files left at HEAD, so deleting `Sources/Foo.swift` and `Tests/FooTests.swift` and re-adding the code under a `Test/` folder still exempted `FooTests.swift`.
**Rule violated:** no formal rule, caught in review
**File:** `scripts/check_gate_integrity.py` (check #2, name rule since removed)
**Caught by:** this review

## 2026-12-31 — PR#240 — Name-based test exemption matched exact basenames only
**What was wrong:** Rewriting the covered code into another file (`Bar.swift`, `foo.swift`, `Foo+Math.swift`) left no file named `Foo.swift`, so `FooTests.swift` was exempted while its code remained; the docs claimed more than the rule checked. No name rule can close this, so the exemption became an explicit `Removed-test:` trailer.
**Rule violated:** no formal rule, caught in review
**File:** `scripts/check_gate_integrity.py` (check #2, name rule since removed)
**Caught by:** this review

## 2026-12-31 — PR#240 — `git ls-tree` without `--full-tree` read only the current directory
**What was wrong:** Run from a subdirectory, `git ls-tree -r HEAD` listed only that subtree, so a covered file still present elsewhere looked gone and its test was exempted.
**Rule violated:** no formal rule, caught in review
**File:** `scripts/check_gate_integrity.py` (check #2, name rule since removed)
**Caught by:** this review

## 2026-12-31 — PR#240 — A rename-paired test removal was blocked
**What was wrong:** When git paired a deleted test with an added file as a rename (R079 `Foo` -> `Baz`), the exemption never saw the deletion, so a legitimate removal failed the gate.
**Rule violated:** no formal rule, caught in review
**File:** `scripts/check_gate_integrity.py` (check #2)
**Caught by:** this review

## 2026-12-31 — PR#240 — One Removed-test trailer exempted two deleted tests
**What was wrong:** A trailer value was matched to every deleted path it started with, so `Removed-test: Tests/FooTests.swift (old).swift (gone)` also exempted a deleted `Tests/FooTests.swift`, and the report never named that file.
**Rule violated:** no formal rule, caught in review
**File:** `scripts/check_gate_integrity.py:487`
**Caught by:** this review (`Round confirm`)

## 2027-01-01 — PR#242 — Skipping added files gone at HEAD let moved or renamed tests-after files pass Gate 9
**What was wrong:** Gate 9 dropped every added path missing at HEAD, but a moved or renamed file's new path is an `R`, not an `A`, so a tests-after file that was later moved, renamed, or deleted and re-added elsewhere was never checked; repeats the PR#240 case (code exempted while it still exists elsewhere).
**Rule violated:** no formal rule, caught in review
**File:** `scripts/check_tdd_commit_order.py:149`
**Caught by:** this review

## 2027-01-01 — PR#243 — Duplicated business rule
**What was wrong:** The store summed net worth itself (`balances.values.reduce(0, +)`) while the `BalanceService.netWorth` this PR added was called only by its tests; a change to the rule would pass its tests and change nothing on screen. Repeats the 2026-08-18 PR#98 entry (reimplemented summation instead of reusing the service).
**Rule violated:** AGENTS.md layer rules: business logic lives in domain services
**File:** FinanceTracker/ViewModels/FinanceStore.swift:179
**Caught by:** this review

## 2027-01-01 — PR#243 — Observation gap
**What was wrong:** Per-row account balances came from an `@ObservationIgnored` cache, so a transfer (same accounts, same net worth) left the Accounts list showing old balances.
**Rule violated:** no formal rule, caught in review
**File:** FinanceTracker/ViewModels/FinanceStore.swift:53
**Caught by:** this review

## 2027-01-01 — PR#243 — CHANGELOG overclaim
**What was wrong:** "A failed save now undoes every unsaved change" was true only for repository saves; `TransactionImportActor` still uses a plain `save()`.
**Rule violated:** no formal rule, caught in review
**File:** CHANGELOG.md:19
**Caught by:** this review

## 2027-01-01 — PR#243 — Lost saved-change message
**What was wrong:** New Budget's `onDismiss` overwrote the saved-but-not-refreshed message with "Couldn't load your categories" when the reload after it failed too, inviting a duplicate add.
**Rule violated:** no formal rule, caught in review
**File:** FinanceTracker/Views/Budgets/AddBudgetSheet.swift:72
**Caught by:** this review

## 2027-01-01 — PR#243 — Misleading comment
**What was wrong:** `scheduleReload`'s comment said an import's burst of chunk saves reloads once; chunks save with off-main work in between, so each usually reloads.
**Rule violated:** no formal rule, caught in review
**File:** FinanceTracker/ViewModels/FinanceStore.swift:145
**Caught by:** this review

## 2027-01-01 — PR#243 — Orphaned doc comment
**What was wrong:** A test move left "Regression (PR #239): a category delete takes its budgets..." above an unrelated test.
**Rule violated:** no formal rule, caught in review
**File:** FinanceTrackerTests/ViewModels/DeleteRequestTests.swift:77
**Caught by:** this review

## 2027-01-02 — PR#243 — Double reload after every write
**What was wrong:** Every add or delete reloaded the store twice: the `isWriting` guard never fired, because ContentView's `didSave` loop resumed after `write()` returned. Fixed by skipping the main context's own saves in `reloadOnSaves(_:skipping:)`.
**Rule violated:** no formal rule, caught in review
**File:** FinanceTracker/ViewModels/FinanceStore.swift:139
**Caught by:** code-review

## 2027-01-02 — PR#243 — Mixed-month budgets after a failed load
**What was wrong:** A failed load after a month change kept the new month in the picker with the old month's budgets. `Fetched` now records its month and a failed load restores it.
**Rule violated:** no formal rule, caught in review
**File:** FinanceTracker/ViewModels/FinanceStore.swift:122
**Caught by:** code-review

## 2027-01-02 — PR#243 — Reload alert cancelled a CSV import
**What was wrong:** A reload failure during a CSV import set the tab-root alert, which on iOS 26.4 dismisses an open ImportSheet and so cancels the import. A reload for the import actor's saves no longer sets `errorMessage`; closing the sheet refreshes and reports it.
**Rule violated:** no formal rule, caught in review
**File:** FinanceTracker/ViewModels/FinanceStore.swift:108
**Caught by:** code-review

## 2027-01-02 — PR#243 — Nested sheet lost the refresh-failure alert
**What was wrong:** A failed refresh after adding a category from New Budget closed both sheets and showed nothing. The category sheet now takes the message with `takeErrorMessage()` and New Budget shows it.
**Rule violated:** no formal rule, caught in review
**File:** FinanceTracker/Views/Settings/AddCategorySheet.swift:57
**Caught by:** code-review

## 2027-01-02 — PR#243 — Deleted transaction row redrawn
**What was wrong:** Account detail could redraw a deleted transaction's row, whose property reads trap. It now redraws on every store reload and skips rows where `isRemovedFromStore` is true, as `TransactionRow` does.
**Rule violated:** no formal rule, caught in review
**File:** FinanceTracker/Views/Accounts/AccountDetailView.swift:63
**Caught by:** code-review

## 2027-01-02 — PR#243 — Stale first fetch after a failed save
**What was wrong:** After a failed save, the first fetch of each model type following `rollback()` still returned the rolled-back changes (iOS 26.4): a failed Add showed, a failed delete hid the row, and reading a rolled-back transaction trapped. Later fetches brought back the launch repair's cleared links to deleted accounts. `saveOrRollback` now fetches each type once after the rollback and clears those links again.
**Rule violated:** no formal rule, caught in review
**File:** FinanceTracker/Repositories/SwiftData/ModelContext+SaveOrRollback.swift:11
**Caught by:** code-review
