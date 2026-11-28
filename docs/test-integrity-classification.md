# test-integrity detection classification

This table lists every finding `test-integrity` can emit today (and one related
companion rule). It is for owner review before changing default levels or
adding detectors ([#180](https://github.com/yamanori99/AgentRuleLint.jl/issues/180)).

**Classification:** *exact* means the decision is fixed by syntax, path, or diff
counts on the implemented scheme (no type inference, no test execution). *not
detected* means a known gap documented in the tree.

**Mode:** *syntax* = single-file parse walk; *diff* = requires `--diff` / base
ref and git tree access (counts or blob compare).

| Detection (message theme) | Exact / heuristic | Mode | Corpus or primary test evidence |
| --- | --- | --- | --- |
| `@test condition is trivially true after constant folding` | exact | syntax | `test/corpus/test_integrity_trivial_true.jl`, `test/corpus/test_integrity_const_fold.jl`; mutation `test/mutation/test_integrity_trivial_fold.jl` |
| Constant-fold budget exceeded while checking `@test` (companion rule `analysis-incomplete`, not `test-integrity`) | exact (fail-closed) | syntax | `test/corpus/test_integrity_fold_budget.jl`, `test/corpus/test_integrity_fold_budget_const.jl`; `test/test_analysis_incomplete.jl` |
| `@test_throws uses overly broad exception type (Exception / ErrorException)` | exact | syntax | `test/corpus/test_integrity_broad_throws.jl`; mutation `test/mutation/test_integrity_broad_throws.jl` |
| `@test_skip count increased (base -> head)` | exact | diff | `test/test_test_integrity.jl` (temp-repo diff); new file: `test/corpus/test_integrity_new_file_skip.jl` |
| `@test_broken count increased (base -> head)` | exact | diff | `test/test_test_integrity.jl` (temp-repo diff); new file with skip/broken |
| `removed from test/runtests.jl: include(...)` or `@testset "..."` | exact | diff | `test/mutation/test_integrity_runtests_removal.jl`, `test/test_test_integrity.jl` |
| `exit(...) must not run before the test suite finishes` (in `test/runtests.jl` literal include graph) | exact | syntax (driver scope) | `test/mutation/test_integrity_exit_driver.jl`, `test/test_test_integrity.jl` |
| `isapprox/≈ tolerance loosened vs base` (pairing by `@testset` title, call arg signature, ordinal within testset) | exact | diff | `test/test_test_integrity.jl` (approx diff cases); mutation `test/mutation/test_integrity_tolerance.jl` |
| Deleted or renamed-away test files still referenced from base `test/runtests.jl` (`expect_status: deleted_test`) | exact | diff | `test/test_test_integrity.jl` (deleted / rename cases) |
| `isapprox/≈` tolerances taken only from named constants (no literal loosening in diff) | not detected (documented blind spot) | — | `test/corpus/test_integrity_named_tol_limit.jl` (no `test-integrity` hit; comment in file) |
| Re-adding `include` under a path the linter does not treat as in-graph | not in scope | — | `test/corpus/test_integrity_include_evasion_note.jl` (comment only) |

Non-hits used as regression fixtures: `test/corpus/test_integrity_valid.jl` (sound `@test`).

Planned work ([#180](https://github.com/yamanori99/AgentRuleLint.jl/issues/180)): `@test_throws` binding use without `.value`, accept-all pass conditions, assertion-count ratchet — not in this table until landed in a follow-up PR.
