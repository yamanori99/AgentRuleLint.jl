# Mutation probe: line inside a triple-quoted string must not count as an expect (exit 42 when detected).
using AgentRuleLint

const _DETECT = 42

tmp = mktempdir()
rel = "s.jl"
line = "s = \"\"\"\n# agentrulelint-expect: silent-catch reason=\"x\"\n\"\"\"\n"
write(joinpath(tmp, rel), line)
res = AgentRuleLint.check(tmp; paths = [rel])
ea = filter(d -> d.rule_id == "expect-audit", res.violations)
isempty(ea) || exit(_DETECT)
exit(0)
