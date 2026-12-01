include("mutation_lib.jl")

run_source_mutation(;
    name = "git_worker_bootstrap caches process global in TLS",
    rel_path = "src/git.jl",
    needle = "function git_runtime()",
    replacement = raw"""function git_worker_bootstrap!()
    tls = _task_tls()
    haskey(tls, _TLS_GLOBAL_CONFIG) && return nothing
    tls[_TLS_GLOBAL_CONFIG] = _process_empty_global_config_path()
    return nothing
end

function git_runtime()""",
    replace_count = 1,
    verify = root -> begin
        cmd = _julia_project_cmd(root, "test/mutation_verify_git_worker_bootstrap_tls.jl")
        return mutation_verify_detected(cmd; dir = root)
    end,
)