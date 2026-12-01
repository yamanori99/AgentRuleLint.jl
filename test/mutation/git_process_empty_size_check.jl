include("mutation_lib.jl")

run_source_mutation(;
    name = "process-wide git global config size-0 guard",
    rel_path = "src/git.jl",
    needle = raw"""    filesize(p) == 0 ||
        throw(InternalError("process-wide git global config is not empty (\$p, size=\$(filesize(p)))"))""",
    replacement = raw"""    true || throw(InternalError("mutation bypass"))""",
    replace_count = 1,
    verify = root -> begin
        cmd = _julia_project_cmd(root, "test/mutation_verify_git_process_empty_size.jl")
        return mutation_verify_detected(cmd; dir = root)
    end,
)
