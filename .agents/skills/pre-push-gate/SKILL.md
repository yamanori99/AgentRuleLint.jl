---
name: pre-push-gate
description: >
  Final-tree verification before push. Use when preparing a commit or pull request
  for AgentRuleLint.jl, or when asked to run the local agent gate.
---

# Pre-push gate

Run on the exact tree you will push, Julia **`+1.13`**, with no further edits afterward.

## Always

1. `julia +1.13 --startup-file=no --project=.github/runic -m runic --check --diff .`
   (pin in `.github/runic/Project.toml`; same baseline Julia as CI).
2. `./scripts/whitespace-gate.sh` (tracked text files end with a single newline; `git diff --check` on the same commit range CI uses).
3. `JETLS_JULIA="julia +1.13" PATH="$HOME/.julia/bin:$PATH" ./.github/jetls-check.sh`
   (`jetls check --exit-severity=hint`). The script prints the Julia version JETLS
   uses and fails if it is not the CI baseline (`.github/julia-ci-version`).
4. `git merge-tree --write-tree origin/main HEAD` must succeed with a clean tree.

## When scripts or workflows change

On touched `.sh` files and workflow YAML: `shellcheck`, `actionlint`,
`pinact run --fix=false --no-api`, `zizmor --offline --no-progress`.
Read `.github/actions-lint.env` before bumping tool versions.

## When the package tree exists

Dogfood (match the CI `dogfood` job: base-branch linter, not the working tree's `src/`):

```bash
DOGFOOD_JULIA="julia +1.13" ./scripts/dogfood.sh
```

CI uses `julia` on PATH from `setup-julia`. `DOGFOOD_JULIA` only selects the interpreter
(split on whitespace; no `eval`); it does not change linter arguments or exit semantics.

Dogfood uses `--diff` only; output goes to a fresh temp directory per run (printed
on the closing `dogfood: exit=... dir=...` line, always the human check code).
Setup failures exit **125** (fetch, worktree, no merge-base, instantiate, refuse
pre-existing artifact files in a caller-supplied output dir, `meta.json` write,
cleanup). Linter exits are **0/1/2/3**; when human is non-zero the process exits
with human (json/extra cannot mask). When human is zero, json then extra format
exits apply. `set -euo pipefail`, traps, and quoting are enforced in
`scripts/dogfood.sh` itself (not repeated here); the fake-julia tests use the same
mode in their stubs.

Read the **entire** script output (human log printed before the closing line). Do **not**
use `tail` or `head`; the closing summary line does not repeat every finding — you
need the full human log body to locate and fix each hit.

Expect only `protected-paths` on PRs that touch protected files; fix every other
finding before push.

```bash
test_log="$(mktemp -t agentrulelint-test.XXXXXX.log)"
set -o pipefail
JULIA_LOAD_PATH="@:@stdlib" julia +1.13 --startup-file=no --project=. -e 'using Pkg; Pkg.test()' 2>&1 | tee "$test_log"
```

Confirm Aqua and `test/test_runic_invariance.jl`. The command's exit status is
the suite result. Then:

```bash
JULIA_LOAD_PATH="@:@stdlib" julia +1.13 --startup-file=no --project=. test/mutation/run_all.jl
```

Every harness must PASS. On `Pkg.test` failure, read the digest at the end of
the log or `test/last_failures.txt`. Do not re-run the full suite only to see
which tests failed.

List discovered per-file tests:

```bash
JULIA_LOAD_PATH="@:@stdlib" julia +1.13 --startup-file=no --project=. -e 'using Pkg; Pkg.test(test_args=["--list"])'
```

Re-run one file by name (example: `test_output_formats`), then the full suite
once on the final tree:

```bash
JULIA_LOAD_PATH="@:@stdlib" julia +1.13 --startup-file=no --project=. -e 'using Pkg; Pkg.test(test_args=["test_output_formats"])'
test_log="$(mktemp -t agentrulelint-test.XXXXXX.log)"
set -o pipefail
JULIA_LOAD_PATH="@:@stdlib" julia +1.13 --startup-file=no --project=. -e 'using Pkg; Pkg.test()' 2>&1 | tee "$test_log"
```

## Hygiene

- No `exit()` in library code (`src/`).
- Never persist `HOME` or `JULIA_DEPOT_PATH` in the shell profile; prefix per command only.
- Do not weaken a check or hollow a test to get green CI.

Install missing pinned apps only when the person asked (`./.github/install-agent-tools.sh`).
