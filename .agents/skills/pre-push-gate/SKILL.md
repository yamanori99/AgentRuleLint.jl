---
name: pre-push-gate
description: >
  Final-tree verification before push. Use when preparing a commit or pull request
  for AgentRuleLint.jl, or when asked to run the local agent gate.
---

# Pre-push gate

Run on the exact tree you will push, Julia **`+1.13`**, with no further edits afterward.

## Always

1. `runic --check --diff .` using the pin in `.github/runic/Project.toml`.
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
exits apply.

Read the **entire** script output (human log printed before the closing line). Do **not**
use `tail` or `head`; the closing summary line does not repeat every finding — you
need the full human log body to locate and fix each hit.

Expect only `protected-paths` on PRs that touch protected files; fix every other
finding before push.

```bash
set -o pipefail; JULIA_LOAD_PATH="@:@stdlib" julia +1.13 --startup-file=no --project=. -e 'using Pkg; Pkg.test()' 2>&1 | tee /tmp/agentrulelint-test.log
```

Confirm Aqua and `test/test_runic_invariance.jl`. The command's exit status is
the suite result.

### Mutation harnesses (local: related ones; CI: all)

CI runs every harness on every PR (#75). Locally, run the harnesses related to your
change: every harness this branch adds or changes, and every harness that mutates a
`src/` file this branch changes. The list comes from the diff, not from judgement:

```bash
base="$(git merge-base origin/main HEAD)"
changed_src="$(git diff --name-only "$base" HEAD -- src)"
{
  git diff --name-only --diff-filter=AM "$base" HEAD -- 'test/mutation/*.jl'
  for f in $changed_src; do
    grep -l -F "rel_path = \"$f\"" test/mutation/*.jl || true
  done
} | grep -v -E '/(mutation_lib|run_all|run_all_lib)\.jl$' | sort -u > /tmp/agentrulelint-mutation-local.txt
cat /tmp/agentrulelint-mutation-local.txt
(
  while read -r h; do
    echo "== $h"
    JULIA_LOAD_PATH="@:@stdlib" julia +1.13 --startup-file=no --project=. "$h" || { echo "FAIL $h"; exit 1; }
  done < /tmp/agentrulelint-mutation-local.txt
)
```

`grep -l ... || true` only stops a missing match from ending the loop; it never hides
a harness failure. The loop runs in a subshell, so a failing harness stops the loop with
exit status 1 without closing your shell. Report the list and each result. If the list
is empty, say so.

Run the full set with `test/mutation/run_all.jl` (no pipe) when you change
`test/mutation/mutation_lib.jl`, `run_all_lib.jl`, `test/shard_lib.jl`, or code shared by
many harnesses, or when CI reports a mutation failure.

Before asking for review, report CI for the pushed head verbatim, including all
`Mutation tests` shards. CI is the full check; the local run is not a substitute.

### Dogfood record (in the PR description)

Add this section to every PR description. One line per finding that dogfood reported
on this branch, each marked `fixed`, `expected`, `suppressed`, or `gone without a fix`,
then the final verdict on the pushed head, copied verbatim:

```markdown
## Dogfood record

Findings before fixing (`<SHA>`):
- `src/io.jl:40` silent-catch: fixed in `<SHA>`, catch only ArgumentError and rethrow
- `schemas/config.schema.json:33` protected-paths: expected, regenerated with write_schemas()

Final verdict (pushed head `<SHA>`): `PASSED (exit 0): ask 1 (protected-paths 1).`
```

If dogfood never reported a finding, write `No findings on any run.` For `suppressed`,
quote the expect line. For `gone without a fix`, say how it disappeared (code moved,
file renamed, string split, test removed); never make a finding disappear that way to
get a clean run.

On `Pkg.test` failure, read the digest at the end of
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
set -o pipefail; JULIA_LOAD_PATH="@:@stdlib" julia +1.13 --startup-file=no --project=. -e 'using Pkg; Pkg.test()' 2>&1 | tee /tmp/agentrulelint-test.log
```

## Hygiene

- No `exit()` in library code (`src/`).
- Never persist `HOME` or `JULIA_DEPOT_PATH` in the shell profile; prefix per command only.
- Do not weaken a check or hollow a test to get green CI.

Install missing pinned apps only when the person asked (`./.github/install-agent-tools.sh`).
