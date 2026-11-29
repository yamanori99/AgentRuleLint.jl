# moved-definition classification

Opt-in preset rule. Under `--diff`, compares definitions removed on the base side
with definitions added on the head side; a hit means the alpha-renamed syntax tree of
the whole definition matches and the binding name or path differs.

## Behaviour

- Cross-file and in-file reappearances after deletion are reported.
- Git rename pairs (`R`, `old_path` → `path`): definitions unchanged on both sides
  (same name and fingerprint) are not reported.
- Renames inside a rename pair (same fingerprint, different name) are reported;
  the message names both paths.
- Moves from a third file into a renamed file, or out of a renamed file into a
  third file, are reported when fingerprints match.
- Git copy events (`C`) keep prior behaviour (no rename-pair suppression).
- When a rename event has no `old_path`, rename-pair suppression is not applied.

## Known limits

- Filtered comprehensions are not matched (incomplete generator binding model).
- Renamed `const` bindings are not matched (`const` names stay literal in fingerprints).
- `struct` / `mutable struct` definitions are not compared.
- Pair matching uses only `git diff` rename records; no content-similarity guess.
- Git reports renames only above its similarity threshold: a heavily edited rename may
  appear as delete+add with no `R` record, so rename-pair suppression is not applied
  and findings are still reported (fail-closed).
- Exact unchanged matches inside a pair use per-name, per-fingerprint counts (not sets).

## Tests and mutation harness

- `test/test_moved_definition.jl` testset `diff git rename pairs`
- `test/mutation/moved_definition_rename_pair_scope.jl`
