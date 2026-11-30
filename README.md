# AgentRuleLint.jl

<!-- markdownlint-disable MD013 -->
[![Status](https://img.shields.io/badge/status-0.1.0--DEV-orange?style=flat-square)](https://github.com/yamanori99/AgentRuleLint.jl)
[![Test](https://img.shields.io/github/actions/workflow/status/yamanori99/AgentRuleLint.jl/CI.yml?branch=main&style=flat-square&logo=githubactions&logoColor=white&label=Test)](https://github.com/yamanori99/AgentRuleLint.jl/actions/workflows/CI.yml)
[![Codecov](https://img.shields.io/codecov/c/github/yamanori99/AgentRuleLint.jl?style=flat-square&logo=codecov&logoColor=white)](https://codecov.io/gh/yamanori99/AgentRuleLint.jl)
[![guardrails: AgentRuleLint.jl](https://img.shields.io/badge/guardrails-AgentRuleLint.jl-5A6B7F?style=flat-square)](https://github.com/yamanori99/AgentRuleLint.jl)
[![QA: Aqua.jl](https://img.shields.io/badge/QA-Aqua.jl-0072B2?style=flat-square)](https://github.com/JuliaTesting/Aqua.jl)
[![static analysis: JETLS.jl](https://img.shields.io/badge/static_analysis-JETLS.jl-4063D8?style=flat-square)](https://github.com/aviatesk/JETLS.jl)
[![code style: runic](https://img.shields.io/badge/code_style-%E1%9A%B1%E1%9A%A2%E1%9A%BE%E1%9B%81%E1%9A%B2-black?style=flat-square)](https://github.com/fredrikekre/Runic.jl)
[![Julia 1.13+](https://img.shields.io/badge/Julia-1.13+-9558B2?style=flat-square&logo=julia&logoColor=white)](https://julialang.org/)
[![License](https://img.shields.io/badge/License-MIT-yellow?style=flat-square)](LICENSE)
<!-- markdownlint-enable MD013 -->

AgentRuleLint.jl is a linter for Julia projects that coding agents work on.
It reports changes that weaken checks, such as deleted or skipped tests,
assertions that cannot fail, edits to protected files, and silent error
handling. When it cannot analyse something, it fails instead of passing.

> [!WARNING]
> AgentRuleLint.jl is experimental and not yet registered. Rules,
> configuration, and output may change in any minor release;
> [NEWS.md](NEWS.md) marks the changes that can break CI.

## Requirements

The linter runs on Julia 1.13 or later, on macOS or Linux. On Windows it exits
with status 2 ([#99](https://github.com/yamanori99/AgentRuleLint.jl/issues/99)).
The project being checked may support older Julia versions: files are parsed
at the lowest version allowed by `[compat] julia` in its `Project.toml`.

## Install

```sh
julia -e 'using Pkg; Pkg.Apps.add(url="https://github.com/yamanori99/AgentRuleLint.jl")'
```

This installs the `agentrulelint` command into `~/.julia/bin`; add that
directory to `PATH`.

## Run

```sh
cd path/to/your/repo
agentrulelint check
agentrulelint check --diff origin/main
agentrulelint explain <rule-id>
```

`check --diff` checks only the changes since the given ref, and reads the rules
from that ref, so a change cannot relax the rules that judge it. Coding agents
should run `check --format agent`; [docs/for-agents.md](docs/for-agents.md)
says how to act on the result.

The exit status is 0 when nothing at or above the threshold was found, 1 when
something was, 2 for a usage or configuration error, and 3 for an internal
error.

Each finding has a level. `forbid` always fails and cannot be suppressed.
`deny` fails unless suppressed with a stated reason. `warn` fails at the
default threshold. `allow` turns a rule off where the rule permits it.
`--exit-severity deny` or `--exit-severity forbid` raises the threshold for one
run.

## Configure

`agentrulelint init` writes a starting `.AgentRuleLint.jl.toml`. Run
`agentrulelint explain <rule-id>` for what a rule checks and how to configure
it.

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

## CI

```yaml
on: pull_request

jobs:
  agentrulelint:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@3d3c42e5aac5ba805825da76410c181273ba90b1 # v7.0.1
        with:
          fetch-depth: 0
      - uses: julia-actions/setup-julia@da908477b5db94c10ffce8cfea9f2b3b9d5db687 # v3.0.3
        with:
          version: "1.13"
      - run: julia -e 'using Pkg; Pkg.Apps.add(url="https://github.com/yamanori99/AgentRuleLint.jl")'
      - run: ~/.julia/bin/agentrulelint check --diff "origin/${GITHUB_BASE_REF}"
```

The linter reports changes to protected files; who may make them is decided by
the repository settings.

## Badge

If your project runs AgentRuleLint.jl in CI, you can show it with a badge. Pick the style that matches your other badges.

[![guardrails: AgentRuleLint.jl](https://img.shields.io/badge/guardrails-AgentRuleLint.jl-5A6B7F)](https://github.com/yamanori99/AgentRuleLint.jl)

```markdown
[![guardrails: AgentRuleLint.jl](https://img.shields.io/badge/guardrails-AgentRuleLint.jl-5A6B7F)](https://github.com/yamanori99/AgentRuleLint.jl)
```

[![guardrails: AgentRuleLint.jl](https://img.shields.io/badge/guardrails-AgentRuleLint.jl-5A6B7F?style=flat-square)](https://github.com/yamanori99/AgentRuleLint.jl)

```markdown
[![guardrails: AgentRuleLint.jl](https://img.shields.io/badge/guardrails-AgentRuleLint.jl-5A6B7F?style=flat-square)](https://github.com/yamanori99/AgentRuleLint.jl)
```

[![guardrails: AgentRuleLint.jl](https://img.shields.io/badge/guardrails-AgentRuleLint.jl-5A6B7F?style=for-the-badge)](https://github.com/yamanori99/AgentRuleLint.jl)

```markdown
[![guardrails: AgentRuleLint.jl](https://img.shields.io/badge/guardrails-AgentRuleLint.jl-5A6B7F?style=for-the-badge)](https://github.com/yamanori99/AgentRuleLint.jl)
```

## More

[NEWS.md](NEWS.md) lists changes, including those that can break CI. Questions
and bugs go to the
[issue tracker](https://github.com/yamanori99/AgentRuleLint.jl/issues).
