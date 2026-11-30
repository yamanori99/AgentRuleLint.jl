# AgentRuleLint.jl

AgentRuleLint.jl is a linter for Julia projects that coding agents work on.
It reports changes that weaken checks, such as deleted or skipped tests,
assertions that cannot fail, edits to protected files, and silent error
handling. When it cannot analyse something, it fails instead of passing.

AgentRuleLint.jl is experimental and not yet registered. The changes that
can break CI are marked in
[NEWS.md](https://github.com/yamanori99/AgentRuleLint.jl/blob/main/NEWS.md).

## Where to start

- To add it to a project, read [Getting started](getting-started.md).
- To understand a result, read [Rule levels and suppression](levels-and-suppression.md).
- To run it on pull requests, read [CI with GitHub Actions](ci.md).
- If you are a coding agent, read [For coding agents](for-agents.md).
- For what each rule checks, see [Rules](rules.md), or run
  `agentrulelint explain <rule-id>`.
