const TEST_INTEGRITY_SKIP_REASON_RULE = "test-integrity-skip-reason"

const _TEST_INTEGRITY_SKIP_REASON_EXPLAIN_DETAIL = """
When `[rules.\"$(TEST_INTEGRITY_SKIP_REASON_RULE)\"]` is not `allow`, requires machine-checkable
reasons on skipped or broken tests: a non-empty literal string for `@test_skip`, and an issue
reference (`#N` or a GitHub issues URL) in a comment on the same line or the line above for
`@test_broken` and for `@test` with `skip=` or `broken=` (when those keywords are not literal
`false`). Rejects `context=` on those macros.
"""

function test_integrity_skip_reason_explain_extra()
    return Dict{Symbol, String}(:detail => strip(_TEST_INTEGRITY_SKIP_REASON_EXPLAIN_DETAIL))
end

const TEST_INTEGRITY_SKIP_REASON_RULE_DEF = RuleDef(
    TEST_INTEGRITY_SKIP_REASON_RULE,
    Origin.AGENTRULELINT,
    Level.ALLOW,
    "Require machine-checkable reasons on skipped or broken tests (opt-in).",
    "Use vague skip literals, omit issue references, or rely on context= instead of an issue comment.",
    Dict{Symbol, String}(),
    "test_integrity_skip_reason.jl",
    "test_test_integrity.jl",
    (
        "test/corpus/test_integrity_hits_skip_reason.jl",
        "test/corpus/test_integrity_fp_skip_reason.jl",
    ),
)
