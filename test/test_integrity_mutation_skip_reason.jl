using AgentRuleLint

include("ti_skip_reason_hits_lib.jl")

const _SKIP_REASON_REL = joinpath("test", "mutation_skip_reason_hits.jl")

function _skip_reason_skip_hits(root::AbstractString)
    mkpath(joinpath(root, "test"))
    write(joinpath(root, _SKIP_REASON_REL), TI_SKIP_REASON_HITS_SRC)
    AgentRuleLint._TI_SKIP_REASON_SYNTAX[] = true
    res = AgentRuleLint.check(root; paths = [_SKIP_REASON_REL])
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