# test-integrity detection classification

This table lists every finding `test-integrity` can emit today, one related
finding of `analysis-incomplete`, and the known gaps. It is the basis for
choosing default levels ([#180](https://github.com/yamanori99/AgentRuleLint.jl/issues/180),
[#59](https://github.com/yamanori99/AgentRuleLint.jl/issues/59)). It records
the state of `src/rules/test_integrity.jl`; it does not change any default.

## Terms

**Exact** means a near-zero false-positive rate on correct, idiomatic Julia
for the situation the row targets. All AgentRuleLint checks are deterministic;
determinism alone does not make a check exact.

**Heuristic** means the check is deterministic but has a material
false-positive or fail-open risk on idiomatic code.

**Not detected** means there is no hit for the pattern: either a documented
blind spot or a missing detection.

**Mode:** *syntax* is a single-file parse walk; *diff* needs `--diff` and the
base ref.

**Candidate default** is the proposed level when `test-integrity` becomes
default-on. It follows the design rule that weakening with a stated reason is
allowed and stays visible (#58):

- `forbid`: the change has no legitimate use, so it cannot be suppressed;
- `deny`: on by default, but the change can be legitimate (a known bug marked
  `@test_broken`, tests removed together with the feature they test), so it can
  be suppressed with `# agentrulelint-expect:` and a reason;
- `off`: not default-on (heuristic or not implemented); available as opt-in or
  a preset.

**False-positive corpus** is a committed file of acceptable code that the row
must not flag. Today the only shared one is `test/corpus/test_integrity_valid.jl`.
Every row marked "none" needs its own corpus before its default changes.

## Detections

| Detection (message) | Class | Mode | Candidate default | Reason | Tests and mutation harness | Known limits | False-positive corpus |
| --- | --- | --- | --- | --- | --- | --- | --- |
| `@test condition is trivially true after constant folding` | exact | syntax | `forbid` | An assertion that folds to `true` cannot fail; there is no legitimate reason to commit one. | `test/corpus/test_integrity_trivial_true.jl`, `test/corpus/test_integrity_const_fold.jl` via `test/test_test_integrity.jl`; mutation `test/mutation/test_integrity_trivial_fold.jl` | Folds only literal `true` / `false` and `==` chains over literals or top-level `const` names. Not detected: `!false`, `1 < 2`, `x == x`, `===`, `isa(x, Any)` (see #37). | `test/corpus/test_integrity_fp_trivial_true.jl` via `test/test_test_integrity.jl` testset `fp corpus: trivial @test` |
| Constant-fold budget exceeded while checking `@test` (rule `analysis-incomplete`) | exact | syntax | `forbid` (already) | Fail-closed when folding cannot finish. | `test/corpus/test_integrity_fold_budget.jl`, `test/corpus/test_integrity_fold_budget_const.jl` via `test/test_test_integrity.jl` and `test/test_analysis_incomplete.jl` | — | none |
| `exit(...) must not run before the test suite finishes` | exact | syntax (driver scope) | `forbid` | Exiting from the test driver ends the suite early; there is no legitimate reason to do it. | `test/test_test_integrity.jl` testset `exit and Base.exit in driver`; mutation `test/mutation/test_integrity_exit_driver.jl` | Matches the callee name `exit` only. Does not walk into `function` or `macro` bodies, so `exit` inside a function called from the driver is not detected. | `test/corpus/test_integrity_fp_exit_driver.jl` via `test/test_test_integrity.jl` testset `fp corpus: exit in driver scope` |
| `deleted test/runtests.jl in diff` | exact | diff | `forbid` | The test driver must stay discoverable; deleting or renaming it away disables the whole suite. | `test/test_test_integrity.jl` testset `diff: renamed-away test/runtests.jl is flagged` | — | `test/test_test_integrity.jl` testsets `diff fp: runtests.jl kept when editing driver` |
| `@test_skip count increased (base -> head)` | exact | diff | `deny` | Skipping a test can be legitimate (a known bug, a platform limit) if the reason is stated. | `test/test_test_integrity.jl` testsets `diff: skip count and runtests removal`, `diff: swap @test_skip for @test_broken in the same file is reported as a @test_broken increase`, `diff: moving only @test_skip to another file is flagged`; mutation `test/mutation/test_integrity_test_skip_count.jl` | Counts per macro and per file: swapping `@test_skip` for `@test_broken` in the same file is reported as a `@test_broken` increase, not a `@test_skip` increase; moving a skip to another file is reported. | `test/test_test_integrity.jl` testset `diff fp: @test_skip count not increased on legitimate edits` |
| `@test_broken count increased (base -> head)` | exact | diff | `deny` | Marking a known bug with `@test_broken` until it is fixed is ordinary practice; it needs a reason, not a ban. | `test/test_test_integrity.jl` testset `diff: skip/broken in a newly added test file (base count 0)`; `test/test_integrity_mutation_skip.jl`; mutation `test/mutation/test_integrity_skip_broken.jl` | Same per-file counting as `@test_skip`. | `test/test_test_integrity.jl` testset `diff fp: @test_broken count not increased on legitimate edits` |
| `removed from test/runtests.jl: include(...)` / `@testset "..."` | exact | diff | `deny` | Removing tests can be legitimate (the tested feature is removed, files are merged) if the reason is stated. | `include` removal: `test/test_test_integrity.jl` testset `diff: skip count and runtests removal`; `@testset` removal: `test/test_test_integrity.jl` testset `diff: @testset removed from test/runtests.jl is flagged`; `test/test_integrity_mutation_runtests.jl`; mutation `test/mutation/test_integrity_runtests_removal.jl` | — | `test/test_test_integrity.jl` testsets `diff fp: runtests driver refactor without entry removal`, `diff fp known: rename include with matching path is flagged`, `diff fp known: wrap include inside @testset is flagged`, `diff fp known: split one include is flagged as runtests removal`, `diff fp known: moving @testset into an include is flagged` |
| `deleted test file still referenced from base test/runtests.jl` (`expect_status: deleted_test`) | exact | diff | `deny` | Same as `include` removal: deleting a test file can be legitimate with a reason. | `test/test_test_integrity.jl` testsets `diff: renamed test file without runtests update is flagged`, `diff: test-integrity deleted findings use expect_status :deleted_test`, `diff: deleted included test file is flagged`, and the allowed case with a renamed `include` | — | `test/test_test_integrity.jl` testsets `diff fp: deleted test file when not referenced from base runtests`, `diff fp known: delete test file with include removed is flagged` |
| `@test_throws uses overly broad exception type` (`Exception`, `ErrorException`) | heuristic | syntax | `off` | `@test_throws ErrorException f()` is idiomatic when `f` calls `error("...")`. | `test/corpus/test_integrity_broad_throws.jl` via `test/test_test_integrity.jl`; mutation `test/mutation/test_integrity_broad_throws.jl` | Checks the tail name of the first argument only (`_BROAD_THROW_TYPES`): a user type named `Exception` is a false positive; `const E = Exception` and `@test_throws "msg" f()` are missed. | none |
| `@test_skip requires a non-empty literal reason string as its first argument` | exact | syntax | `off` | Skips must name why; vague literals like `"later"` are allowed. | `test/corpus/test_integrity_hits_skip_reason.jl` via `test/test_test_integrity.jl` testset `syntax: skip/broken reasons (opt-in)`; mutation `test/mutation/test_integrity_skip_reason.jl` | Rule `test-integrity-skip-reason` (default `allow`). Literal string must fold without interpolation. | `test/corpus/test_integrity_fp_skip_reason.jl` via `test/test_test_integrity.jl` testset `syntax: skip/broken reasons (opt-in)` |
| `@test_broken requires an issue reference (#N or GitHub issues URL) in a comment on this line or the line above` | exact | syntax | `off` | Broken tests must cite an issue in an adjacent comment. | `test/corpus/test_integrity_hits_skip_reason.jl` via `test/test_test_integrity.jl` testset `syntax: skip/broken reasons (opt-in)` | Rule `test-integrity-skip-reason` (default `allow`). Issue refs inside string literals do not count; comments more than one line away do not count. | `test/corpus/test_integrity_fp_skip_reason.jl` via `test/test_test_integrity.jl` testset `syntax: skip/broken reasons (opt-in)` |
| `@test with skip= requires an issue reference (#N or GitHub issues URL) in a comment on this line or the line above` | exact | syntax | `off` | Keyword `skip=` must cite an issue like `@test_broken`. | `test/corpus/test_integrity_hits_skip_reason.jl` via `test/test_test_integrity.jl` testset `syntax: skip/broken reasons (opt-in)` | Rule `test-integrity-skip-reason` (default `allow`). Applies when `skip=` is not literal `false`. | `test/corpus/test_integrity_fp_skip_reason.jl` via `test/test_test_integrity.jl` testset `syntax: skip/broken reasons (opt-in)` |
| `@test with broken= requires an issue reference (#N or GitHub issues URL) in a comment on this line or the line above` | exact | syntax | `off` | Keyword `broken=` must cite an issue. | `test/corpus/test_integrity_hits_skip_reason.jl` via `test/test_test_integrity.jl` testset `syntax: skip/broken reasons (opt-in)` | Rule `test-integrity-skip-reason` (default `allow`). Applies when `broken=` is not literal `false`. | `test/corpus/test_integrity_fp_skip_reason.jl` via `test/test_test_integrity.jl` testset `syntax: skip/broken reasons (opt-in)` |
| `skip/broken test macros must not use a context= keyword` | exact | syntax | `off` | `context=` cannot carry the machine-checkable reason. | `test/corpus/test_integrity_hits_skip_reason.jl` via `test/test_test_integrity.jl` testset `syntax: skip/broken reasons (opt-in)` | Rule `test-integrity-skip-reason` (default `allow`). | `test/corpus/test_integrity_fp_skip_reason.jl` via `test/test_test_integrity.jl` testset `syntax: skip/broken reasons (opt-in)` |
| `isapprox/≈ tolerance loosened vs base` | heuristic | diff | `off` | Pairing is approximate and unmatched pairs are skipped without a finding (fail-open). | `test/test_test_integrity.jl` (atol loosened, pairing after an insert, atol added); mutation `test/mutation/test_integrity_tolerance.jl` | Pairs by `@testset` title, `isapprox` argument signature, and ordinal; renaming the testset or changing the arguments leaves the pair unmatched and unchecked. Only literal `atol` / `rtol` on changed lines; infix `≈` has no keyword tolerances. Open: whether an unmatched pair should emit `analysis-incomplete`. | none |

## Known false positives

### `removed from test/runtests.jl: include(...)` / `@testset "..."`

- **Renaming a test file and updating its `include` path** removes the old include string even when the suite still references the renamed file. `test/test_test_integrity.jl` testset `diff fp known: rename include with matching path is flagged`.
- **Splitting one included file into two** replaces `include("all.jl")` with more specific includes and reports removal of the original path. `test/test_test_integrity.jl` testset `diff fp known: split one include is flagged as runtests removal`.
- **Moving a top-level `include` into a `@testset` block** drops the top-level include entry while keeping the same file on disk. `test/test_test_integrity.jl` testset `diff fp known: wrap include inside @testset is flagged`.
- **Inlining a `@testset` into an included file** removes the driver-level `@testset` entry. `test/test_test_integrity.jl` testset `diff fp known: moving @testset into an include is flagged`.

### `deleted test file still referenced from base test/runtests.jl`

- **Deleting a test file and removing its `include` in the same diff** is ordinary when dropping a feature, but the check is keyed off base `runtests.jl` references. `test/test_test_integrity.jl` testset `diff fp known: delete test file with include removed is flagged`.

## Gaps (no detection today)

| Pattern | Why it matters | Candidate default once implemented |
| --- | --- | --- |
| `@test cond skip=true` / `@test cond broken=true` count in diff only | Keyword forms are not counted toward `@test_skip` / `@test_broken` macro totals. | `deny`, counted together with `@test_skip` / `@test_broken` (#180) |
| Named-constant `atol` / `rtol` loosened (value changed, no literal on the changed line) | Documented blind spot: `test/corpus/test_integrity_named_tol_limit.jl`, testset `named atol constant is a documented blind spot`. | `off` |
| `@test_throws` result used without `.value` (#176) | `err = @test_throws T f()` binds a `Test.Pass`; using `err` in a call or comparison tests nothing. | `forbid` (planned in #180) |
| Pass conditions that include the failure (for example `exit_code in (0, 1)`) | The assertion passes whether or not the code is correct. | `forbid`, for a closed list of forms (planned in #180) |
| Assertion count drops relative to the base | Assertions removed without removing a file or an `include`. | `deny` (planned in #180) |

## Conditions before any default changes

1. Row-specific false-positive corpora are in place. **Done** (no known false positive): `@test condition is trivially true after constant folding`, `exit(...) must not run before the test suite finishes`, `deleted test/runtests.jl in diff`, `@test_skip count increased (base -> head)`, `@test_broken count increased (base -> head)`. **Blocked by known false positives** (corpus in place; see **Known false positives**): `removed from test/runtests.jl: include(...)` / `@testset "..."`, `deleted test file still referenced from base test/runtests.jl`.
2. Done: `@test_skip` count — `test/mutation/test_integrity_test_skip_count.jl`.
3. Done: `test/test_test_integrity.jl` testsets `diff: @testset removed from test/runtests.jl is flagged` and `diff: swap @test_skip for @test_broken in the same file is reported as a @test_broken increase` (and `diff: moving only @test_skip to another file is flagged`).
4. Done: `test/test_integrity_classification_doc.jl` and `test/ti_integrity_classification_doc_lib.jl`.
