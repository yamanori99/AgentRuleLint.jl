using AgentRuleLint

const _SKIP_REASON_CORPUS = joinpath("test", "corpus", "test_integrity_skip_reason_hits.jl")

function _skip_reason_skip_hits(root::AbstractString)
    AgentRuleLint._TI_SKIP_REASON_SYNTAX[] = true
    res = AgentRuleLint.check(root; paths = [_SKIP_REASON_CORPUS])
    return filter(
        d ->
        d.rule_id == "test-integrity" &&
            occursin("@test_skip requires", d.message) &&
            !d.suppressed,
        res.violations,
    )
end

hits = _skip_reason_skip_hits(".")
line1 = any(d -> d.span.start_line == 1, hits)
line4 = any(d -> d.span.start_line == 4, hits)
if line1 && line4
    exit(0)
elseif line1 && !line4
    exit(42)
else
    exit(2)
end
