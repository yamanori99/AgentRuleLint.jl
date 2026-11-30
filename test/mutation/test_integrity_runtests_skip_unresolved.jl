include("mutation_lib.jl")
using AgentRuleLint

const _SKIP_UNRESOLVED_NEEDLE = """
            if path === nothing
                key = _runtests_unresolved_key(node, pos, src)
                unresolved = true
            else
                key = path
                unresolved = false
                path in seen_inc && continue
                push!(seen_inc, path)
            end
"""

const _SKIP_UNRESOLVED_REPLACEMENT = """
            path === nothing && continue
            key = path
            unresolved = false
            path in seen_inc && continue
            push!(seen_inc, path)
"""

run_source_mutation(;
    name = "test-integrity runtests skips non-literal entries again",
    rel_path = "src/rules/test_integrity.jl",
    needle = _SKIP_UNRESOLVED_NEEDLE,
    replacement = _SKIP_UNRESOLVED_REPLACEMENT,
    verify = root -> begin
        cmd = _julia_project_cmd(root, "test/mutation_verify_runtests_unresolved.jl")
        return detector_disabled(cmd; dir = root)
    end,
)
