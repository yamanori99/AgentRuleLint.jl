include("mutation_lib.jl")

run_source_mutation(;
    name = "lint file set omits worktree skip count",
    rel_path = "src/file_set.jl",
    needle = raw"""            skipped += 1""",
    replacement = "",
    replace_count = 1,
    verify = root -> begin
        cmd = _julia_project_cmd(root, "test/mutation_verify_file_set_worktree_skip_count.jl")
        return mutation_verify_detected(cmd; dir = root)
    end,
)
