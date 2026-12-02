include("mutation_lib.jl")

const _DETECT = _MUTATION_VERIFY_DETECTED_EXIT

run_source_mutation(;
    name = "plain check reads through worktree symlinks again",
    rel_path = "src/diff.jl",
    needle = "    return !islink(ap)",
    replacement = "    return true",
    verify = root -> begin
        script = """
        using AgentRuleLint
        tmp = mktempdir()
        outside = mktempdir()
        try
            write(joinpath(outside, "out.jl"), "MUT_SYMLINK_READ_GUARD_BODY\\n")
            symlink(joinpath(outside, "out.jl"), joinpath(tmp, "linked.jl"))
            body = AgentRuleLint.read_worktree_lint_string(tmp, "linked.jl")
            occursin("MUT_SYMLINK_READ_GUARD_BODY", body) ? exit($_DETECT) : exit(0)
        catch err
            err isa AgentRuleLint.SourceError ? exit(0) : rethrow()
        finally
            rm(tmp, recursive = true, force = true)
            rm(outside, recursive = true, force = true)
        end
        """
        return mutation_verify_script(root, script; dir = root)
    end,
)
