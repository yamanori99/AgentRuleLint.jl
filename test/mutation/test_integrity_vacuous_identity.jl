include("mutation_lib.jl")

const _VERIFY = raw"""
const ROOT = dirname(@__DIR__)
src = read(joinpath(ROOT, "test", "corpus", "test_integrity_vacuous_exact.jl"), String)
hits = AgentRuleLint.check(
    ROOT;
    paths = [joinpath("test", "corpus", "test_integrity_vacuous_exact.jl")],
).violations
if any(d -> d.rule_id == "test-integrity" && occursin("trivially true", d.message) && occursin("===", src), hits)
    exit(0)
else
    exit(42)
end
"""

run_source_mutation(;
    name = "test-integrity vacuous same-expression ===",
    rel_path = "src/syntax/test_condition_vacuous.jl",
    needle = raw"""    _expr_same_identity_compare_trivial(node, src, pos) && return TEST_COND_EXACT_TRIVIAL""",
    replacement = raw"""    false && _expr_same_identity_compare_trivial(node, src, pos) && return TEST_COND_EXACT_TRIVIAL""",
    verify = root -> mutation_verify_script(root, _VERIFY; dir = root),
)
