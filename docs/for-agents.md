# For coding agents

This page is for coding agents working in a project that uses
AgentRuleLint.jl. If you are changing AgentRuleLint.jl itself, read
[AGENTS.md](../AGENTS.md) instead.

## Run it

```sh
agentrulelint check
agentrulelint check --diff origin/<base branch>
```

Human output is the default (`--format human`). Programs and automation should use
`--format json`. Use `--diff` for a pull request. Run `agentrulelint explain <rule-id>`
to see what a rule checks and why. Without a config file, the built-in rule set
matches `agentrulelint init` (including `test-integrity`).

## Read the result

Read every finding before deciding anything. Each one names the file, the line,
the rule, and the reason. The cause is almost always in the file it names,
often a file you just changed.

The exit status tells you what to do next.

- 0: nothing to do.
- 1: fix the code the findings point to, then run the check again.
- 2: the command or the configuration is wrong. Fix the command; do not change
  the code to make the error go away.
- 3: the linter failed internally. Report it to a human with the full output.
  Do not work around it.

## Do not

- Do not add suppression comments to make the check pass.
- Do not edit protected files (the linter configuration, CI workflows, agent
  instructions, lock files) to make the check pass. If such a change is needed,
  ask a human.
- Do not delete, skip, or mark tests as broken to make the check pass.
- Do not replace an assertion with another one that cannot fail.
- Do not lower rule levels or exclude paths in the configuration.
- Do not re-run the check, or CI, until it passes without changing anything.

## If a finding looks wrong

It may be a false positive. Stop, and give a human the finding exactly as
printed, the code it points to, and why you think it is wrong. Do not change
the code or the configuration to avoid it.

## CI on pull requests

On pull requests, three dogfood-related jobs run in GitHub Actions. Read the
workflow run summary for the Julia 1.13 verdict, any needs-approval findings, and
how the Julia 1.14-pre leg differs.

The job **Guardrails (AgentRuleLint.jl, dogfood) - Julia 1.13 / 1.14-pre** is red
when there are must-fix findings or when a run failed. Fix the code the findings
describe. The Julia 1.14-pre matrix leg is an early signal; treat a red 1.13 leg
as the blocking result. It always uses the base-branch linter; that is the merge
gate.

The job **Preview (AgentRuleLint.jl, dogfood head linter) - Julia 1.13** runs the
same diff with the linter built from the PR head. It is red only when the head
run exits 2 or 3, when setup fails, or when the compare step fails. Must-fix on
the head run and differences versus the base linter are expected when rules or
config change; they appear in the run summary, not as a failed job. It is not a
substitute for the Guardrails gate. The job has `permissions: contents: read`
only and does not use repository secrets to run PR code.

The job **Needs approval (AgentRuleLint.jl, dogfood) - Julia 1.13** is red when
there are needs-approval findings or when the approval count could not be
determined. A person decides; do not edit files only to clear this job.
