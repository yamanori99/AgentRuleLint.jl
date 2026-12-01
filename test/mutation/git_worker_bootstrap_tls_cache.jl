include("mutation_lib.jl")

run_source_mutation(;
    name = "git_worker_bootstrap caches process global in TLS",
    rel_path = "src/git.jl",
    needle = "function git_runtime()",
    replacement = "function git_worker_bootstrap!()\n    tls = _task_tls()\n    haskey(tls, _TLS_GLOBAL_CONFIG) && return nothing\n    tls[_TLS_GLOBAL_CONFIG] = _process_empty_global_config_path()\n    return nothing\nend\n\nfunction git_runtime()",
    replace_count = 1,
    verify = root -> begin
        cmd = _julia_project_cmd(root, "test/mutation_verify_git_worker_bootstrap_tls.jl")
        return mutation_verify_detected(cmd; dir = root)
    end,
)
