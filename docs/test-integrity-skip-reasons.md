# test-integrity: skip and broken reasons (syntax, step 1)

This documents machine-checkable reason forms for skipped and broken tests when
`test-integrity-skip-reason` is enabled via `[rules."test-integrity-skip-reason"]
level = ...` (default `allow`, opt-in until a later ratchet). The rule checks form
only; it does not judge reason quality.

## `@test_skip`

The first argument must be a literal string (JuliaSyntax `K"string"` with no
interpolation). Non-empty after `strip`; values like `"later"` or `"flaky"` pass.

Runtime-built strings (`$var`, `"$x"`, calls) do not count.

## `@test_broken`, `broken=true`, `skip=true` / `skip=<expr>`

An issue reference is required in a **comment** on the same line or the
immediately preceding line:

- `#N` (for example `#35`), or
- a GitHub issues URL (`https://github.com/org/repo/issues/N`).

References inside string literals do not count. Comments more than one line away
do not count.

## `context=` keyword

`context=` on `@test_skip`, `@test_broken`, or keyword `@test` skip/broken forms
is rejected (it cannot carry the reason).

## Out of scope (later steps)

- Verifying that a cited issue is still open (network).
- Diff-based assertion removal commit trailers (#35 tail).
- Turning this detection on by default in dogfood config.
