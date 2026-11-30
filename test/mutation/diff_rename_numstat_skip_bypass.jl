include("mutation_lib.jl")

run_source_mutation(;
    name = "diff rename hunk cross-check skip bypass",
    rel_path = "src/diff.jl",
    needle = "if stats.new_sum != add || stats.old_sum != del",
    replacement = """
        skip_rename_cross = occursin("rename to", body) || occursin("rename from", body)
        if !skip_rename_cross && (stats.new_sum != add || stats.old_sum != del)
    """,
    verify = root -> begin
        script = raw"""
        using AgentRuleLint
        body = "rename from old.jl\nrename to new.jl\n@@ -1,1 +1,2 @@\n+line\n"
        try
            AgentRuleLint._changed_lines_from_diff_output(body, "", "new.jl")
            exit(42)
        catch err
            err isa AgentRuleLint.GitError || rethrow(err)
            occursin("disagree with diff content", err.msg) &&
                occursin("path=new.jl", err.msg) || exit(42)
            exit(0)
        end
        """
        return mutation_verify_script(root, script; dir = root)
    end,
)