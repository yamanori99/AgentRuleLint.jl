# Public schema contract and SemVer

The pinned JSON under `schemas/` is the public contract for AgentRuleLint
releases. The package version in `Project.toml` is the single source of version
truth and must follow SemVer against schema and fingerprint changes since the
last release tag.

## Contract surface

- `schemas/check-jsonl.schema.json` — `--format=json` JSONL (`header`, `diagnostic`, `summary`).
- `schemas/config.schema.json` — `.AgentRuleLint.jl.toml` after TOML-to-JSON parsing.
- Diagnostic fingerprint generation is currently **v1** (`^v1:[0-9a-f]{40}$` in the json schema).

Exit codes in the json `summary` record are part of the contract:

| Code | Meaning |
|------|---------|
| 0 | Check completed; no active violations at configured severity |
| 1 | Check completed; at least one active violation |
| 2 | Configuration or input error (`ConfigError`) |
| 3 | Internal error or incomplete analysis |

`.agentrulelint/ceilings.toml` is validated by the loader; a pinned ceilings
schema may be added later in `schemas/`.

Not contract: `human` and `agent` format text (golden tests only). `sarif` and
`github` follow their upstream specifications.

## Reader rule

Consumers must ignore unknown object fields and must accept unknown enum
values. That makes optional schema property additions and enum value additions
compatible within a minor (or 0.x patch) series.

## SemVer vs schema diff

CI (via `Pkg.test`) runs a test-only checker that compares `schemas/` and
`src/fingerprints.jl` at the highest reachable `v*` release tag with `HEAD`,
classifies each change, and requires a sufficient `Project.toml` bump:

- **Breaking:** property removed or renamed; type changed or narrowed; required
  property added; enum value removed; fingerprint generation bumped; anything not
  explicitly classified — needs a major bump (minor bump while `0.x`).
- **Compatible:** optional property added; enum value added; required property
  removed (optional) — needs at least a minor bump (patch or minor while `0.x`).

Before the first release tag exists, the check prints `skipped: no release tag`
and does not enforce a bump.
