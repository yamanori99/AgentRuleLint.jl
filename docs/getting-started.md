# Getting started

## Requirements

The linter runs on Julia 1.13 or later, on macOS or Linux. On Windows it exits
with status 2 ([#99](https://github.com/yamanori99/AgentRuleLint.jl/issues/99)).
The project being
checked may support older Julia versions. Files are parsed at the lowest
version allowed by `[compat] julia` in its `Project.toml`.

## Install

```sh
julia -e 'using Pkg; Pkg.Apps.add(url="https://github.com/yamanori99/AgentRuleLint.jl")'
```

This installs the `agentrulelint` command into `~/.julia/bin`. Add that
directory to `PATH`.

## Create a config

```sh
cd path/to/your/repo
agentrulelint init
```

`init` writes `.AgentRuleLint.jl.toml`. The file is protected: a change to it
is reported, so an agent cannot relax the rules on its own. Without a config
file, the linter uses the same rules that `init` writes.

Optional `[files] exclude = [...]` lists path globs omitted from plain `check`
and from `check --diff` when you do not pass explicit paths. Those globs apply
only to the default file set; naming paths on the command line still lints
them. Under `--diff`, the config at the diff base ref supplies `files.exclude`
(the working-tree config does not widen it).

## Run

```sh
agentrulelint check
agentrulelint check --diff origin/main
```

`check` lints tracked files, including those that match `.gitignore`, and
untracked files that are not ignored. `check --diff` lints only the changes since
the given ref, and reads the rules from that ref, so a change cannot relax the
rules that judge it.

The exit status is 0 when nothing at or above the threshold was found, 1 when
something was, 2 for a usage or configuration error, and 3 for an internal
error. The default threshold is `warn`, so a warning also exits 1.

## Existing findings

Plain `check` reports every finding, including those that were there before
you started. In a project that already has findings, run the linter on pull
requests with `check --diff`, which checks only the changed lines.

`agentrulelint ratchet --write` records the current counts in
`.agentrulelint/ceilings.toml`. The ceilings do not accept findings. They make
`check` report any change in a count, up or down, until the file is updated.

Run `agentrulelint explain <rule-id>` to see what a rule checks and why.

## Next

- [Rule levels and suppression](levels-and-suppression.md) explains how a
  finding is judged and how to accept one with a reason.
- [CI with GitHub Actions](ci.md) shows how to run the linter on pull requests.
