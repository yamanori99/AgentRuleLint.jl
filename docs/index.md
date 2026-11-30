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

## Design

The rules follow a few principles, which also apply to rules you add for your
own project.

- Fail closed. Code that cannot be analysed is a failure, not a pass.
- Report only what is certain. `forbid` is for changes that have no legitimate
  use. Patterns that are only usually wrong stay off by default.
- Target the fix, not the spelling. A rule that can be satisfied by rewriting
  the same thing in another form does not belong here.
- State the purpose. Every rule carries an `intent` and a `do_not`, and both
  are printed with each finding, so the reader knows what to fix.
- Do not repeat other tools. Type checking, formatting, and package hygiene are
  left to JET, JETLS, Runic, Aqua, and similar tools.

A project rule is declared in the configuration:

```toml
[[project_rules]]
id = "no-internal-codename"
level = "deny"
paths = ["src/**"]
forbid_literals = ["INTERNAL_CODENAME"]
intent = "Keep internal codenames out of public package files."
do_not = "Split or dynamically concatenate forbidden strings to bypass the check."
```

It is reported as `project/no-internal-codename`.
