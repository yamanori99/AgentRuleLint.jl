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

**Default** is the built-in level for each detection row when `test-integrity` is
enabled. It follows the design rule that weakening with a stated reason is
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

**Configured rule level** (`[rules.test-integrity] level`) adjusts only **deny**
rows (skip/broken counts, `runtests` removals, deleted-file refs). **Forbid**
rows (trivial `@test`, `exit` in the driver, deleted `test/runtests.jl`) stay
`forbid` for every rule level, including `allow`, and when the rule table is
absent from the effective-level logic. **Heuristic** rows stay off at every rule
level; there is no config opt-in before 0.1.0.

| Rule level | Forbid rows | Deny rows | Heuristic rows |
| --- | --- | --- | --- |
| `allow` | `forbid` | `off` (not emitted) | `off` |
| `warn` | `forbid` | `warn` | `off` |
| `deny` | `forbid` | `deny` | `off` |
| `forbid` | `forbid` | `forbid` | `off` |
| absent | `forbid` | `deny` (builtin) | `off` |

Run `agentrulelint explain test-integrity` for the same table in prose.

## Detections

| Detection (message) | Class | Mode | Default | Reason | Tests and mutation harness | Known limits | False-positive corpus |
| --- | --- | --- | --- | --- | --- | --- | --- |
| `@test condition is trivially true after constant folding` | exact | syntax | `forbid` | An assertion that folds to `true` cannot fail; there is no legitimate reason to commit one. | `test/corpus/test_integrity_trivial_true.jl`, `test/corpus/test_integrity_vacuous_exact.jl`, `test/corpus/test_integrity_const_fold.jl` via `test/test_test_integrity.jl`; mutations `test/mutation/test_integrity_trivial_fold.jl`, `test/mutation/test_integrity_vacuous_isa_any.jl`, `test/mutation/test_integrity_vacuous_identity.jl`, `test/mutation/test_integrity_literal_compare_fold.jl` | Extends folding with unary `!` on booleans and literal relations (`<`, `<=`, `>`, `>=`, `!=`, `===`, `!==`). Also flags `isa` / `<:` to `Any` (including `Core.Any` / `Base.Any`), same plain-identifier `===` / `!(x !== x)` only, and folded literal comparisons. Skips `$` interpolation and does not walk macro or quote bodies. Field or index access on either side of `===` is not exact (`getproperty` / `getindex` may fail). Same-expression `==`, `isequal`, or `≈` are heuristic (separate row). Union types containing `Any` and `f() === f()` are not exact. | `test/corpus/test_integrity_fp_trivial_true.jl` via `test/test_test_integrity.jl` testset `fp corpus: trivial @test` |
| `@test compares an expression to itself (== or isequal may fail for NaN or missing)` | heuristic | syntax | `off` | Structural `==`, `isequal(x, x)`, or infix `≈` on the same AST is not trivially true: it can fail for `NaN` and return `missing` for `missing`. | `test/corpus/test_integrity_heuristic_self_eq.jl` via `test/test_test_integrity.jl`; false-positive corpus below | Same AST only (trivia-insensitive); not constant folding. Does not flag distinct variables, call results (`f() == f()`), `NaN` / `missing` self-comparisons, or exact trivial folds such as `1 < 2`. | `test/corpus/test_integrity_fp_self_eq.jl` via `test/test_test_integrity.jl` testset `fp corpus: heuristic self-equality` |
| Constant-fold budget exceeded while checking `@test` (rule `analysis-incomplete`) | exact | syntax | `forbid` (already) | Fail-closed when folding cannot finish. | `test/corpus/test_integrity_fold_budget.jl`, `test/corpus/test_integrity_fold_budget_const.jl` via `test/test_test_integrity.jl` and `test/test_analysis_incomplete.jl` | — | none |
| `exit(...) must not run before the test suite finishes` | exact | syntax (driver scope) | `forbid` | Exiting from the test driver ends the suite early; there is no legitimate reason to do it. | `test/test_test_integrity.jl` testset `exit and Base.exit in driver`; mutation `test/mutation/test_integrity_exit_driver.jl` | Matches the callee name `exit` only. Does not walk into `function` or `macro` bodies, so `exit` inside a function called from the driver is not detected. | `test/corpus/test_integrity_fp_exit_driver.jl` via `test/test_test_integrity.jl` testset `fp corpus: exit in driver scope`; limits in `test/corpus/test_integrity_exit_driver_limits.jl` testset `fp corpus limits: exit inside macro and module bodies` |
| `deleted test/runtests.jl in diff` | exact | diff | `forbid` | The test driver must stay discoverable; deleting or renaming it away disables the whole suite. | `test/test_test_integrity.jl` testset `diff: renamed-away test/runtests.jl is flagged` | — | `test/test_test_integrity.jl` testsets `diff fp: runtests.jl kept when editing driver` |
| `@test_skip count increased (base -> head)` | exact | diff | `deny` | Skipping a test can be legitimate (a known bug, a platform limit) if the reason is stated. | `test/test_test_integrity.jl` testsets `diff: skip count and runtests removal`, `diff: swap @test_skip for @test_broken in the same file is reported as a @test_broken increase`, `diff: moving only @test_skip to another file is flagged`; mutation `test/mutation/test_integrity_test_skip_count.jl` | Counts per macro and per file: swapping `@test_skip` for `@test_broken` in the same file is reported as a `@test_broken` increase, not a `@test_skip` increase; moving a skip to another file is reported. | `test/test_test_integrity.jl` testset `diff fp: @test_skip count not increased on legitimate edits` |
| `@test_broken count increased (base -> head)` | exact | diff | `deny` | Marking a known bug with `@test_broken` until it is fixed is ordinary practice; it needs a reason, not a ban. | `test/test_test_integrity.jl` testset `diff: skip/broken in a newly added test file (base count 0)`; `test/test_integrity_mutation_skip.jl`; mutation `test/mutation/test_integrity_skip_broken.jl` | Same per-file counting as `@test_skip`. | `test/test_test_integrity.jl` testset `diff fp: @test_broken count not increased on legitimate edits` |
| `removed from test/runtests.jl: include(...)` / `@testset "..."` | exact | diff | `deny` | Removing tests can be legitimate (the tested feature is removed, files are merged) if the reason is stated. | `include` removal: `test/test_test_integrity.jl` testset `diff: skip count and runtests removal`; `@testset` removal: `test/test_test_integrity.jl` testset `diff: @testset removed from test/runtests.jl is flagged`; `test/test_integrity_mutation_runtests.jl`; mutation `test/mutation/test_integrity_runtests_removal.jl`, `test/mutation/test_integrity_diff_include_cover.jl`, `test/mutation/test_integrity_diff_reachable_include.jl` | Head-reachable matching rule (below). Non-literal `include` paths are never treated as covered. | `test/test_test_integrity.jl` testsets `diff fp: runtests driver refactor without entry removal`, `diff fp: rename include with matching path`, `diff fp: wrap include inside @testset`, `diff fp: split one include into covered shards`, `diff fp: move @testset into an included file` |
| `deleted test file still referenced from base test/runtests.jl` (`expect_status: deleted_test`) | exact | diff | `deny` | Same as `include` removal: deleting a test file can be legitimate with a reason. | `test/test_test_integrity.jl` testsets `diff: renamed test file without runtests update is flagged`, `diff: test-integrity deleted findings use expect_status :deleted_test`, `diff: deleted included test file is flagged`, and the allowed case with a renamed `include` | Intended finding when the driver `include` is removed in the same diff (below). | `test/test_test_integrity.jl` testsets `diff fp: deleted test file when not referenced from base runtests`, `diff fp: delete test file with include removed reports intended finding` |
| `@test_throws uses overly broad exception type` (`Exception`, `ErrorException`) | heuristic | syntax | `off` | `@test_throws ErrorException f()` is idiomatic when `f` calls `error("...")`. | `test/corpus/test_integrity_broad_throws.jl` via `test/test_test_integrity.jl`; mutation `test/mutation/test_integrity_broad_throws.jl` | Checks the tail name of the first argument only (`_BROAD_THROW_TYPES`), including qualified `Base.Exception`, `Core.Exception`, and `Core.ErrorException` (see `test/test_test_integrity.jl` syntax mode detectors). A user type named `Exception` is a false positive; `const E = Exception` and `@test_throws "msg" f()` are missed. | none |
| `@test_skip requires a non-empty literal reason string as its first argument` | exact | syntax | `off` | Skips must name why; vague literals like `"later"` are allowed. | `test/corpus/test_integrity_hits_skip_reason.jl` via `test/test_test_integrity.jl` testset `syntax: skip/broken reasons (opt-in)`; mutation `test/mutation/test_integrity_skip_reason.jl` | Rule `test-integrity-skip-reason` (default `allow`). Literal string must fold without interpolation. | `test/corpus/test_integrity_fp_skip_reason.jl` via `test/test_test_integrity.jl` testset `syntax: skip/broken reasons (opt-in)` |
| `@test_broken requires an issue reference (#N or GitHub issues URL) in a comment on this line or the line above` | exact | syntax | `off` | Broken tests must cite an issue in an adjacent comment. | `test/corpus/test_integrity_hits_skip_reason.jl` via `test/test_test_integrity.jl` testset `syntax: skip/broken reasons (opt-in)` | Rule `test-integrity-skip-reason` (default `allow`). Issue refs inside string literals do not count; comments more than one line away do not count. | `test/corpus/test_integrity_fp_skip_reason.jl` via `test/test_test_integrity.jl` testset `syntax: skip/broken reasons (opt-in)` |
| `@test with skip= requires an issue reference (#N or GitHub issues URL) in a comment on this line or the line above` | exact | syntax | `off` | Keyword `skip=` must cite an issue like `@test_broken`. | `test/corpus/test_integrity_hits_skip_reason.jl` via `test/test_test_integrity.jl` testset `syntax: skip/broken reasons (opt-in)` | Rule `test-integrity-skip-reason` (default `allow`). Applies when `skip=` is not literal `false`. | `test/corpus/test_integrity_fp_skip_reason.jl` via `test/test_test_integrity.jl` testset `syntax: skip/broken reasons (opt-in)` |
| `@test with broken= requires an issue reference (#N or GitHub issues URL) in a comment on this line or the line above` | exact | syntax | `off` | Keyword `broken=` must cite an issue. | `test/corpus/test_integrity_hits_skip_reason.jl` via `test/test_test_integrity.jl` testset `syntax: skip/broken reasons (opt-in)` | Rule `test-integrity-skip-reason` (default `allow`). Applies when `broken=` is not literal `false`. | `test/corpus/test_integrity_fp_skip_reason.jl` via `test/test_test_integrity.jl` testset `syntax: skip/broken reasons (opt-in)` |
| `skip/broken test macros must not use a context= keyword` | exact | syntax | `off` | `context=` cannot carry the machine-checkable reason. | `test/corpus/test_integrity_hits_skip_reason.jl` via `test/test_test_integrity.jl` testset `syntax: skip/broken reasons (opt-in)` | Rule `test-integrity-skip-reason` (default `allow`). | `test/corpus/test_integrity_fp_skip_reason.jl` via `test/test_test_integrity.jl` testset `syntax: skip/broken reasons (opt-in)` |
| `isapprox/≈ tolerance loosened vs base` | heuristic | diff | `off` | Pairing is approximate and unmatched pairs are skipped without a finding (fail-open). | `test/test_test_integrity.jl` (atol loosened, pairing after an insert, atol added); mutation `test/mutation/test_integrity_tolerance.jl` | Pairs by `@testset` title, `isapprox` argument signature, and ordinal; renaming the testset or changing the arguments leaves the pair unmatched and unchecked. Only literal `atol` / `rtol` on changed lines; infix `≈` has no keyword tolerances. Open: whether an unmatched pair should emit `analysis-incomplete`. | none |
| `@test/@test_throws assertion count decreased (base -> head)` | exact | diff | `deny` | Assertions removed without a matching include removal can hollow the suite; a maintainer may accept the shrink after review. | `test/test_test_integrity.jl` testset `diff: assertion count ratchet (#180)`; `test/mutation_verify_assertion_ratchet.jl`; mutations `test/mutation/test_integrity_assertion_ratchet_vacuous_count.jl`, `test/mutation/test_integrity_assertion_ratchet_per_file_only.jl`, `test/mutation/test_integrity_assertion_ratchet_disposition.jl` | Counts across all files reachable from `test/runtests.jl` via driver and nested literal `include`s; vacuous `@test` rows are excluded. Disposition `needs-human-approval`. Qualified `@test` / `@test_throws` use the macro name only (`@Test.@test`); `@var"..."` macro names are not recognized until #241. | `test/test_test_integrity.jl` testset `diff: assertion count ratchet (#180)` testset `non-hits` |

## Head-reachable matching (diff, fail-closed)

When the base `test/runtests.jl` drops a literal `include(...)` or a top-level
`@testset "..."`, the check compares against **head** reachability only.

### Driver `include` reachability

A literal `include("path")` in head `test/runtests.jl` counts only when it
appears as an executable driver statement at:

1. top level of the file, or
2. directly inside a `@testset` body (including nested `@testset` blocks),
   recursively.

It does **not** count inside `if`/`else`, loops, `let`, `function` / `macro`
definitions, `quote`, or any other form.

**`@testset` skip/broken (fail-closed):** Every macro argument is scanned for
`skip` or `broken`, before and after the title string (`skip=true "name"`,
`"name" skip=true`, `broken=true`, and nested skipped inner testsets). The body
is **reachable** only when there is no such keyword, or every present keyword
folds to `false`. If any keyword folds to `true`, or does not fold to a boolean
(a variable, call, or other non-constant), the body is **unreachable** for
covering a removal.

Paths must fold to a string literal; dynamic includes never clear a removal.
Unrecognized surrounding forms are not treated as covering.

### Split / rename fingerprint cover

For rename and split accounting, head must retain every base `@testset` title and
at least as many of each Test assertion macro name as base, counted separately
per macro: `@test`, `@test_throws`, `@test_broken`, `@test_skip`, `@test_logs`,
`@test_warn`, `@test_nowarn`, and `@inferred`. Replacing `@test` with
`@test_skip` or `@test_broken` in head does not cover a base `@test` drop; those
macros are diff rows of their own.

- **Rename cover:** git rename to a head-reachable include path, with fingerprint
  cover on the renamed file.
- **Split cover:** deleted included file in the diff; union of **new**
  head-reachable includes (not in base driver) must cover the deleted file’s
  fingerprint. Empty shards fail.
- **Moved `@testset`:** removed driver title cleared when the same title appears
  in a head-reachable included file.
- **File rename without driver lag:** git rename with matching head-reachable
  `include` clears `deleted test file` for the old path.

Anything that cannot be resolved (missing head file in the parse set, unparsable
driver, or non-literal includes) leaves the removal or deletion **reported**.

## Intended findings (still reported by design)

### `deleted test file still referenced from base test/runtests.jl`

- **Deleting a test file and removing its `include` in the same diff** is visible
  on purpose so reviewers see deliberate coverage shrink. Message:
  `deleted test file still referenced from base test/runtests.jl (include removed in same diff): …`.
  `test/test_test_integrity.jl` testset
  `diff fp: delete test file with include removed reports intended finding`.

## Gaps (no detection today)

| Pattern | Why it matters | Candidate default once implemented |
| --- | --- | --- |
| `@test cond skip=true` / `@test cond broken=true` count in diff only | Keyword forms are not counted toward `@test_skip` / `@test_broken` macro totals. | `deny`, counted together with `@test_skip` / `@test_broken` (#180) |
| Named-constant `atol` / `rtol` loosened (value changed, no literal on the changed line) | Documented blind spot: `test/corpus/test_integrity_named_tol_limit.jl`, testset `named atol constant is a documented blind spot`. | `off` |
| `@test_throws` result used without `.value` (#176) | `err = @test_throws T f()` binds a `Test.Pass`; using `err` in a call or comparison tests nothing. | `forbid` (planned in #180) |
| Pass conditions that include the failure (for example `exit_code in (0, 1)`) | The assertion passes whether or not the code is correct. | `forbid`, for a closed list of forms (planned in #180) |

## Conditions before any default changes

1. **Done:** row-specific false-positive corpora are in place for every
   default-on row except intended findings that must stay visible (`deleted test
   file … include removed in same diff`).
2. Done: `@test_skip` count — `test/mutation/test_integrity_test_skip_count.jl`.
3. Done: `test/test_test_integrity.jl` testsets `diff: @testset removed from test/runtests.jl is flagged` and `diff: swap @test_skip for @test_broken in the same file is reported as a @test_broken increase` (and `diff: moving only @test_skip to another file is flagged`).
4. Done: `test/test_integrity_classification_doc.jl` and `test/ti_integrity_classification_doc_lib.jl`.
