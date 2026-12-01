include("mutation_lib.jl")

run_source_mutation(;
    name = "git_run_scope keeps scope temp directory after exit",
    rel_path = "src/git.jl",
    needle = "        isdir(scope_workdir) && rm(scope_workdir, recursive = true, force = true)\n",
    replacement = "",
    replace_count = 1,
    verify = root -> begin
        cmd = _julia_project_cmd(root, "test/mutation_verify_git_run_scope_workdir_cleanup.jl")
        return mutation_verify_detected(cmd; dir = root)
    end,
)
