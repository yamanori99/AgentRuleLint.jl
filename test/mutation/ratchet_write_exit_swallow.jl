include("mutation_lib.jl")

const _DETECT = _MUTATION_VERIFY_DETECTED_EXIT

const _NEEDLE = raw"""
        ratchet_write!(
            root,
            result,
            contexts;
            merge_scope = merge_scope,
            scope_paths = scope_paths,
            policy = policy,
        )
        println("Wrote $(abspath(joinpath(root, ".agentrulelint/ceilings.toml")))")
        return 0
"""

const _REPLACEMENT = raw"""
        try
            ratchet_write!(
                root,
                result,
                contexts;
                merge_scope = merge_scope,
                scope_paths = scope_paths,
                policy = policy,
            )
        catch
        end
        println("Wrote $(abspath(joinpath(root, ".agentrulelint/ceilings.toml")))")
        return 0
"""

run_source_mutation(;
    name = "ratchet --write must not exit 0 when ceilings write fails",
    rel_path = "src/AgentRuleLint.jl",
    needle = _NEEDLE,
    replacement = _REPLACEMENT,
    verify = root -> mutation_verify_driver(root, "test/mutation_verify_ratchet_write_exit.jl"; dir = root),
)
