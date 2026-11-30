include("mutation_lib.jl")

run_source_mutation(;
    name = "diff hunk content sum cross-check bypass",
    rel_path = "src/diff.jl",
    needle = "if stats.new_sum != add || stats.old_sum != del",
    replacement = "if false",
    verify = root -> begin
        script = raw"""
        using AgentRuleLint
        body = "@@ -10,3 +10,1 @@\n+a\n"
        try
            AgentRuleLint._changed_lines_from_diff_output(body, "", "target.jl")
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
