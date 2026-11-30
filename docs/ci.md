# CI with GitHub Actions

A copy-paste workflow lives at
[examples/github-actions/agentrulelint.yml](../examples/github-actions/agentrulelint.yml).

## Checkout depth

`agentrulelint check --diff` needs a merge-base with the pull-request base
branch. `actions/checkout` defaults to a shallow clone (`fetch-depth: 1`), which
often leaves the base ref unreachable. The example sets `fetch-depth: 0`. Without
it, the linter fails closed with a `GitError` naming the shallow clone.

## Check names

GitHub Actions job names read `What is checked (AgentRuleLint.jl)`. The name
states what is checked; the part in parentheses says which tool runs it. Branch
protection and required checks match the full job name string.

**Guardrails (AgentRuleLint.jl)** runs `check --diff` on the pull-request diff.
It is red when there are findings that must be fixed under the configured exit
threshold, or when the run itself fails.

## Recommended setup

One Guardrails job is the recommended setup for downstream repositories. It
matches `check --diff` without `--approval-by-review`, so every finding at or
above the exit threshold fails the job.

To split `needs-human-approval` findings into a second check, follow
[.github/workflows/CI.yml](../.github/workflows/CI.yml) in this repository. That
workflow counts approval findings from uploaded JSONL with header, summary,
`complete`, and `exit_code` checks; unknown or incomplete output is red. Do not
use a small script that counts diagnostics from truncated or partial JSONL and
can pass when the run did not finish cleanly.

See [Rule levels and suppression](levels-and-suppression.md) for when
`--approval-by-review` is appropriate.

## Install pin

The example installs AgentRuleLint by Git URL at tag `v0.1.0-rc1`. Replace that
rev with a release tag you trust before enabling the workflow on a real
repository.
