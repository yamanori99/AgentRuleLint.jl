include("mutation_lib.jl")

run_source_mutation(;
    name = "diff orphan content without hunks guard removal",
    rel_path = "src/diff.jl",
    needle = "    (orphan_add > 0 || orphan_del > 0) &&\n        throw(GitError(\"git diff content lines without hunks for path=\$(path) (fail closed)\")",
    replacement = "    false # orphan guard",
    verify = root -> begin
        script = raw"""
        using AgentRuleLint
        try
            AgentRuleLint._changed_lines_from_diff_output("+orphan line\n", "", "target.jl")
            exit(42)
        catch err
            err isa AgentRuleLint.GitError || rethrow(err)
            occursin("content lines without hunks", err.msg) &&
                occursin("path=target.jl", err.msg) || exit(42)
            exit(0)
        end
        """
        return mutation_verify_script(root, script; dir = root)
    end,
)