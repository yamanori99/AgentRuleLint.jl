using AgentRuleLint

const ROOT = normpath(joinpath(@__DIR__, ".."))
const _CORPUS = joinpath("test", "corpus", "silent_catch_capture_assert_after_continue.jl")

res = AgentRuleLint.check(ROOT; paths = [_CORPUS])
hits = filter(d -> d.rule_id == "silent-catch" && !d.suppressed, res.violations)
exit(isempty(hits) ? 42 : 0)
