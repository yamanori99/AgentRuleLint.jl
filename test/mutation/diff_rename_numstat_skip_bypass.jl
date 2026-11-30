include("mutation_lib.jl")

run_source_mutation(;
    name = "diff rename numstat skip bypass",
    rel_path = "src/diff.jl",
    needle = """
        if stats.nhunks > 0
            if stats.new_sum != add || stats.old_sum != del
    """,
    replacement = """
        if stats.nhunks > 0
            if add == 0 && del == 0
                # mutated: skip hunk cross-check when numstat-shaped add/del are zero
            elseif stats.new_sum != add || stats.old_sum != del
    """,
    verify = root -> begin
        script = raw"""
        using AgentRuleLint
        body = "@@ -1,0 +1,5 @@\n"
        try
            AgentRuleLint._changed_lines_from_diff_output(body, "0\t0\ttarget.jl\n", "target.jl")
            exit(42)
        catch err
            err isa AgentRuleLint.GitError || rethrow(err)
            occursin("disagree with diff content", err.msg) &&
                occursin("path=target.jl", err.msg) || exit(42)
            exit(0)
        end
        """
        return mutation_verify_script(root, script; dir = root)
    end,
)
