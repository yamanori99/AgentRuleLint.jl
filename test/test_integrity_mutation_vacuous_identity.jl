using AgentRuleLint

const CORPUS = joinpath("test", "corpus", "test_integrity_vacuous_exact.jl")
src = read(CORPUS, String)
id_lines = Int[]
for (i, line) in enumerate(split(src, '\n'))
    occursin("@test", line) && occursin("===", line) && push!(id_lines, i)
end
res = AgentRuleLint.check("."; paths = [CORPUS])
ok = any(
    d ->
        d.rule_id == "test-integrity" && !d.suppressed &&
            occursin("trivially true", d.message) && d.anchor_line in id_lines,
    res.violations,
)
exit(ok ? 0 : 42)