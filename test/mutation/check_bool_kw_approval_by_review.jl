include("mutation_lib.jl")

const _DETECT = _MUTATION_VERIFY_DETECTED_EXIT

run_source_mutation(;
    name = "check rejects non-Bool approval_by_review",
    rel_path = "src/AgentRuleLint.jl",
    needle = "const _CHECK_BOOL_KWS = (:approval_by_review, :worktree_config)",
    replacement = "const _CHECK_BOOL_KWS = (:worktree_config)",
    verify = root -> begin
        script = """
        using AgentRuleLint
        const ROOT = $(repr(root))
        try
            AgentRuleLint.check(ROOT; paths = ["Project.toml"], approval_by_review = nothing)
        catch err
            err isa AgentRuleLint.ConfigError && exit(0)
            err isa AgentRuleLint.InternalError && exit($_DETECT)
            rethrow()
        end
        exit(0)
        """
        return mutation_verify_script(root, script; dir = root)
    end,
)
