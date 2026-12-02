include("mutation_lib.jl")

run_source_mutation(;
    name = "diff lint file set drops worktree skip fail-closed",
    rel_path = "src/file_set.jl",
    needle = raw"""            throw(SourceError("file not found: $p"))""",
    replacement = "            continue  # mutation",
    replace_count = 1,
    verify = root -> begin
        cmd = _julia_project_cmd(root, "test/mutation_verify_file_set_diff_submodule.jl")
        return mutation_verify_detected(cmd; dir = root)
    end,
)
