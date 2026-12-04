# Getting started

## Requirements

The linter runs on Julia 1.13 or later, on macOS or Linux. On Windows it exits
with status 2 ([#99](https://github.com/yamanori99/AgentRuleLint.jl/issues/99)).
The project being
checked may support older Julia versions. Files are parsed at the lowest
version allowed by `[compat] julia` in its `Project.toml`.

## Install

```sh
julia -e 'using Pkg; Pkg.Apps.add(url="https://github.com/yamanori99/AgentRuleLint.jl", rev="v0.1.0-rc1")'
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
something was, 2 when the command, the configuration, git, or a source file
cannot be processed, and 3 for an internal error. The default threshold is `warn`, so a warning also exits 1.

## Existing findings

To adopt the linter on a tree that already has findings:

1. Run `agentrulelint ratchet --write` once. It writes per-file violation
   counts to `.agentrulelint/ceilings.toml` (no fingerprints).
2. Plain `check` then passes while each `(rule, path)` count stays at or below
   its recorded value. Matching findings appear under **Accepted by ceilings**
   with their counts. A rise fails until you fix the cause; a fall is reported
   until you run `ratchet --write` to lower the ceiling. `forbid`-level rule
   findings are never accepted.
3. On pull requests, use `check --diff`. It still reports findings on changed
   lines even when the full-file count is under the ceiling (swap / move cases).

Run `agentrulelint explain <rule-id>` to see what a rule checks and why.

## Run logs

Run logs are off by default. To keep a record of each run, add a `[run_log]`
table naming a directory relative to the repository root:

```toml
[run_log]
path = "logs/agentrulelint"
```

Each `agentrulelint check` run that loads this config then writes one new
JSONL file to that directory, also when the run stops with an error. The file
is named after the UTC start time and the short HEAD commit, and an existing
file is never overwritten. Paths from the command line are recorded relative
to the repository root; a path outside it is recorded by its file name only.
The `*.jsonl` files in that directory are left out of the files the linter
checks, so they need no `[files] exclude` entry. The record format is
described in [Public schema contract](schema-contract.md).

## Next

- [Rule levels and suppression](levels-and-suppression.md) explains how a
  finding is judged and how to accept one with a reason.
- [CI with GitHub Actions](ci.md) shows how to run the linter on pull requests.
