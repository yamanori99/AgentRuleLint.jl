# test-integrity detection classification

This table lists every finding `test-integrity` can emit today (and one related
companion rule). It is for owner review before changing default levels or
adding detectors ([#180](https://github.com/yamanori99/AgentRuleLint.jl/issues/180)).

**Classification:** *exact* means the decision is fixed by syntax, path, or diff
counts on the implemented scheme (no type inference, no test execution).
*heuristic* means a deterministic but intentionally incomplete syntactic
scheme. *not detected* means the tree documents a gap or there is no dedicated
test.

**Mode:** *syntax* = single-file parse walk; *diff* = requires `--diff` / base
ref and git tree access (counts or blob compare).

| Detection (message theme) | Exact / heuristic | Mode | Test evidence and implementation notes |
| --- | --- | --- | --- |
| `@test condition is trivially true after constant folding` | exact (within fold) | syntax | `test/corpus/test_integrity_trivial_true.jl`, `test/corpus/test_integrity_const_fold.jl` via `test/test_test_integrity.jl`; mutation `test/mutation/test_integrity_trivial_fold.jl`. Folds only literal `true`/`false` and `==` chains over literals or **top-level `const` bindings by name** (no inner scope). **Not detected:** `!false`, `1 < 2`, `x == x`, `===`, and other non-`==` forms (no test). |
| Constant-fold budget exceeded while checking `@test` (rule `analysis-incomplete`, not `test-integrity`) | exact (fail-closed) | syntax | `test/corpus/test_integrity_fold_budget.jl`, `test/corpus/test_integrity_fold_budget_const.jl` via `test/test_test_integrity.jl` and `test/test_analysis_incomplete.jl`; no test-integrity hit. |
| `@test_throws uses overly broad exception type (Exception / ErrorException)` | exact by name | syntax | `test/corpus/test_integrity_broad_throws.jl` via `test/test_test_integrity.jl`; mutation `test/mutation/test_integrity_broad_throws.jl`. Checks **first** macro argument **tail identifier name** only (`Exception`, `ErrorException` in `_BROAD_THROW_TYPES`): a custom type literally named `Exception` is a false positive; `const E = Exception` aliases are missed; `@test_throws "msg" f()` (string first arg) is not checked. |
| `@test_skip count increased (base -> head)` | exact | diff | `test/test_test_integrity.jl` testset `diff: skip count and runtests removal` (`case.jl` gains `@test_skip`). Count is **per file path**: swapping one `@test_skip` for `@test_broken` in the same file is allowed; moving the only `@test_skip` to another file is flagged (per-file counts; **no test** for the swap case). |
| `@test_broken count increased (base -> head)` | exact | diff | `test/test_test_integrity.jl` testset `diff: skip/broken in a newly added test file` (temp `new_skip.jl` with `@test_broken`); `test/test_integrity_mutation_skip.jl`; mutation `test/mutation/test_integrity_skip_broken.jl`. Same per-file semantics as `@test_skip` (**no test** for skip/broken swap). |
| `removed from test/runtests.jl: include(...)` | exact | diff | `test/test_test_integrity.jl` testset `diff: skip count and runtests removal` (include line removed); `test/test_integrity_mutation_runtests.jl`; mutation `test/mutation/test_integrity_runtests_removal.jl`. **`@testset "..."` removal is implemented but not covered by any test** (gap). |
| `deleted test/runtests.jl in diff` (file deleted or renamed away) | exact | diff | `test/test_test_integrity.jl` testset `diff: renamed-away test/runtests.jl is flagged` (`expect_status: deleted_test`, path `test/runtests.jl`). |
| `exit(...) must not run before the test suite finishes` | exact (name-based) | syntax (driver scope) | `test/test_test_integrity.jl` testset `exit and Base.exit in driver`; mutation `test/mutation/test_integrity_exit_driver.jl`. Flags call sites whose callee name is `exit`; **does not walk inside `function` or `macro` bodies** (`exit_scope` tracking). |
| `isapprox/≈ tolerance loosened vs base` | exact on matched pairs; **heuristic pairing** | diff | `test/test_test_integrity.jl` (atol loosening, pairing with insert, atol where base had none); mutation `test/mutation/test_integrity_tolerance.jl`. Pairs by folded `@testset` title, `isapprox` argument signature, and ordinal within testset: **rename testset or change call arguments and the pair is unmatched and silently skipped**; only **literal** `atol`/`rtol` on **changed lines**; infix `≈` has **no** keyword tolerances. |
| Deleted included test file / rename without `runtests` update (`expect_status: deleted_test`) | exact | diff | `test/test_test_integrity.jl` testsets `diff: renamed test file without runtests update is flagged`, `diff: test-integrity deleted findings use expect_status :deleted_test`, `diff: deleted included test file is flagged`, and matching allow-case with renamed include. |
| Named constant `atol`/`rtol` (no literal change in diff) | not detected | — | Documented only in a comment in `test/corpus/test_integrity_named_tol_limit.jl`; **no explain text**. Non-hit asserted in `test/test_test_integrity.jl` testset `named atol constant is a documented blind spot`. |
| Sound `@test` (negative control) | (no hit) | syntax | `test/corpus/test_integrity_valid.jl` via `test/test_test_integrity.jl` testset `syntax mode detectors`. |

Planned work ([#180](https://github.com/yamanori99/AgentRuleLint.jl/issues/180)): `@test_throws` binding use without `.value`, accept-all pass conditions, assertion-count ratchet — not in this table until landed in a follow-up PR.
