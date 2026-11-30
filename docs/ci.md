# CI with GitHub Actions

A copy-paste workflow lives at
[examples/github-actions/agentrulelint.yml](../examples/github-actions/agentrulelint.yml).

## Checkout depth

`agentrulelint check --diff` needs a merge-base with the pull-request base
branch. `actions/checkout` defaults to a shallow clone (`fetch-depth: 1`), which
often leaves the base ref unreachable. The example sets `fetch-depth: 0`. Without
it, the linter fails closed with a `GitError` naming the shallow clone.

## Check names

GitHub Actions job names read `What is checked (AgentRuleLint.jl)`. The part
outside the parentheses is what you protect in branch settings.

**Guardrails (AgentRuleLint.jl)** runs `check --diff` on the pull-request diff.
It is red when there are findings that must be fixed under the configured exit
threshold, or when the run itself fails.

**Needs approval (AgentRuleLint.jl)** is an optional second job in the example
(commented out). It is red when there are active `needs-human-approval`
findings. Use it when Guardrails runs with `--approval-by-review` so must-fix
findings block merge while review findings wait on a person.

## One check or two

Use one Guardrails job when every finding should fail CI, including
`needs-human-approval`. That matches `check --diff` without
`--approval-by-review`.

Use two jobs when automation may pass with exit 0 while protected-path or
similar changes still need a reviewer. Run Guardrails with
`--approval-by-review`, uncomment the Needs approval job, and require both checks
in branch protection. See [review-findings.md](review-findings.md) for
preconditions.

## Install pin

The example installs AgentRuleLint by Git URL at tag `v0.1.0-rc1`. Replace that
rev with a release tag you trust before enabling the workflow on a real
repository.