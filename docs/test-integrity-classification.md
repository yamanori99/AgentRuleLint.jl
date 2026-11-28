# test-integrity detection classification

This table lists every finding `test-integrity` can emit today (and one related
companion rule), plus documented gaps. It supports choosing default levels for
[#180](https://github.com/yamanori99/AgentRuleLint.jl/issues/180) / [#59](https://github.com/yamanori99/AgentRuleLint.jl/issues/59).

**Exact** means a **near-zero false-positive rate** on correct, idiomatic Julia
for the situations the row targets (the #59 / #28 sense: suitable for default-on
`forbid`). All AgentRuleLint checks are deterministic; determinism alone is not
exact.

**Heuristic** means the implementation is deterministic but still carries a
material false-positive or fail-open risk on idiomatic code.

**Not detected** means no dedicated test exercises a hit for that pattern, or
the tree documents a blind spot.

**Mode:** *syntax* = single-file parse walk; *diff* = requires `--diff` / base
ref and git tree access.

**False-positive corpus:** a committed file that demonstrates acceptable code
the row must not flag. The only shared all-pass regression file today is
`test/corpus/test_integrity_valid.jl`; row-specific false-positive corpora are
**none** unless named.

| Detection (message theme) | Exact / heuristic | Mode | Test evidence and implementation notes | Candidate default `forbid` | Reason | False-positive corpus |
| --- | --- | --- | --- | --- | --- | --- |
| `@test condition is trivially true after constant folding` | exact | syntax | `test/corpus/test_integrity_trivial_true.jl`, `test/corpus/test_integrity_const_fold.jl` via `test/test_test_integrity.jl`; mutation `test/mutation/test_integrity_trivial_fold.jl`. Folds literal `true`/`false` and `==` chains over literals or top-level `const` names only. **Not detected:** `!false`, `1 < 2`, `x == x`, `===` (no test). | yes | Vacuous literals and const-folded `==` are almost always deliberate weakening. | none |
| Constant-fold budget exceeded while checking `@test` (rule `analysis-incomplete`, not `test-integrity`) | exact | syntax | `test/corpus/test_integrity_fold_budget.jl`, `test/corpus/test_integrity_fold_budget_const.jl` via `test/test_test_integrity.jl` and `test/test_analysis_incomplete.jl`. | yes (for `analysis-incomplete`) | Fail-closed when folding cannot finish; not suppressible. | none |
| `@test_throws uses overly broad exception type (Exception / ErrorException)` | **heuristic** | syntax | `test/corpus/test_integrity_broad_throws.jl` via `test/test_test_integrity.jl`; mutation `test/mutation/test_integrity_broad_throws.jl`. First-argument **tail name** only (`_BROAD_THROW_TYPES`). `@test_throws ErrorException f()` is idiomatic when `f` calls `error("...")`; a user type named `Exception` is a false positive; `const E = Exception` aliases and `@test_throws "msg" f()` are missed. | no | Legitimate broad throws and name-based false positives. | none |
| `@test_skip count increased (base -> head)` | exact | diff | `test/test_test_integrity.jl` testset `diff: skip count and runtests removal`; mutation `test/mutation/test_integrity_skip_broken.jl` (harness only; verify script uses `@test_broken`). Per-file counts: swap `@test_skip` for `@test_broken` in the same file passes; move skip to another file flags (**no test** for swap). | yes | Diff-only macro count increase is a direct disable signal. | none |
| `@test_broken count increased (base -> head)` | exact | diff | `test/test_test_integrity.jl` testset `diff: skip/broken in a newly added test file`; `test/test_integrity_mutation_skip.jl`; mutation `test/mutation/test_integrity_skip_broken.jl`. Same per-file semantics as `@test_skip` (**no test** for swap). | yes | Same as `@test_skip`. | none |
| `@test` with `skip=true` or `broken=true` (keyword forms) | **not detected** | — | No test. `src/rules/test_integrity.jl` counts only macro names in `_SKIP_BROKEN_MACROS` (`test_skip`, `test_broken`); `@test cond skip=true` / `broken=true` is invisible to skip/broken counting. | no (until implemented) | Evasion path for skip/broken ratchet. | none |
| `removed from test/runtests.jl: include(...)` | exact | diff | `test/test_test_integrity.jl` testset `diff: skip count and runtests removal`; `test/test_integrity_mutation_runtests.jl`; mutation `test/mutation/test_integrity_runtests_removal.jl`. `@testset "..."` removal uses the same diff machinery but has **no test** (implementation gap in test coverage only). | yes | Dropping a driver `include` removes executed tests. | none |
| `deleted test/runtests.jl in diff` | exact | diff | `test/test_test_integrity.jl` testset `diff: renamed-away test/runtests.jl is flagged` (`expect_status: deleted_test`, path `test/runtests.jl`). | yes | Driver file must remain discoverable. | none |
| `exit(...) must not run before the test suite finishes` | exact | syntax (driver scope) | `test/test_test_integrity.jl` testset `exit and Base.exit in driver`; mutation `test/mutation/test_integrity_exit_driver.jl`. Callee name `exit` only; skips `function` / `macro` bodies. | yes | Early process exit in the include graph aborts the suite. | none |
| `isapprox/≈ tolerance loosened vs base` | **heuristic** | diff | `test/test_test_integrity.jl` (atol loosening, insert-above pairing, atol added); mutation `test/mutation/test_integrity_tolerance.jl`. Pairs by `@testset` title, `isapprox` arg signature, and ordinal; **unmatched pairs are silently skipped (fail-open)**. Literal `atol`/`rtol` on changed lines only; infix `≈` has no keyword tolerances. **Open:** whether unmatched pairs should emit `analysis-incomplete` (not decided; not implemented). | no | Pairing gaps and silent skip; renamed testsets / retuned calls evade the check. | none |
| Deleted included test file / rename without `runtests` update (`expect_status: deleted_test`) | exact | diff | `test/test_test_integrity.jl` testsets `diff: renamed test file without runtests update is flagged`, `diff: test-integrity deleted findings use expect_status :deleted_test`, `diff: deleted included test file is flagged`, and allow-case with renamed include. | yes | Path/diff event on removed coverage. | none |
| Named constant `atol`/`rtol` (no literal loosening in diff) | not detected | — | Comment in `test/corpus/test_integrity_named_tol_limit.jl`; non-hit in `test/test_test_integrity.jl` testset `named atol constant is a documented blind spot`; no explain text. | no | Documented blind spot only. | none |
| Sound `@test` (negative control) | (no hit) | syntax | `test/corpus/test_integrity_valid.jl` via `test/test_test_integrity.jl` testset `syntax mode detectors`. | — | Regression guard, not a detection. | `test/corpus/test_integrity_valid.jl` |

Planned work ([#180](https://github.com/yamanori99/AgentRuleLint.jl/issues/180)): `@test_throws` binding use without `.value`, accept-all pass conditions, assertion-count ratchet — not in this table until landed in follow-up PRs.
