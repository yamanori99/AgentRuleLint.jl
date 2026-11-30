# Keep docs/levels-and-suppression.md aligned with Level.T (src/enums.jl).

const _LEVELS_DOC_ARL = AgentRuleLint

const _LEVELS_DOC = joinpath(ROOT, "docs", "levels-and-suppression.md")
const _LEVELS_DOC_START = "<!-- agentrulelint-doc-levels -->"
const _LEVELS_DOC_END = "<!-- /agentrulelint-doc-levels -->"

function _levels_doc_enum_block()::String
    return join(_LEVELS_DOC_ARL.wire_name.(instances(_LEVELS_DOC_ARL.Level.T)), '\n')
end

function _levels_doc_parsed_block()::String
    text = read(_LEVELS_DOC, String)
    a = findfirst(_LEVELS_DOC_START, text)
    b = findfirst(_LEVELS_DOC_END, text)
    a === nothing && error("missing start marker in $_LEVELS_DOC")
    b === nothing && error("missing end marker in $_LEVELS_DOC")
    a.stop >= b.start && error("level markers out of order in $_LEVELS_DOC")
    block = text[(a.stop + 1):(b.start - 1)]
    return strip(replace(block, r"^\s*\n" => ""))
end

function levels_and_suppression_doc_checks()::Nothing
    # Exit threshold and forbid-always: src/exit_severity.jl violation_counts_toward_exit
    # Default threshold warn: src/types.jl DEFAULT_EXIT_SEVERITY
    # Forbid suppression: src/expect.jl forbid_rule_suppression_attempt, is_forbid_rule
    # approval_by_review exit: src/review_findings.jl violation_counts_toward_exit_review
    # Expect syntax: src/rules/expect_audit.jl EXPECT_AUDIT_SYNTAX
    want = _levels_doc_enum_block()
    got = _levels_doc_parsed_block()
    got == want ||
        error("docs/levels-and-suppression.md level block mismatch:\nwant:\n$want\ngot:\n$got")
    return nothing
end
