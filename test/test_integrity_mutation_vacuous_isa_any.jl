using AgentRuleLint

const CORPUS = joinpath("test", "corpus", "test_integrity_vacuous_exact.jl")
src = read(CORPUS, String)
isa_lines = Int[]
for (i, line) in enumerate(split(src, '\n'))
    occursin("@test", line) && occursin("isa", line) && push!(isa_lines, i)
    occursin("@test", line) && occursin(" <: Any", line) && push!(isa_lines, i)
end
res = AgentRuleLint.check("."; paths = [CORPUS])
ok = any(
    d ->
        d.rule_id == "test-integrity" && !d.suppressed &&
            occursin("trivially true", d.message) && d.anchor_line in isa_lines,
    res.violations,
)
exit(ok ? 0 : 42)