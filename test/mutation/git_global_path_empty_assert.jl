include("mutation_lib.jl")

run_source_mutation(;
    name = "git global config path skips empty assert",
    rel_path = "src/git.jl",
    needle = raw"""function _git_global_config_path()
        tls = _task_tls()
        path = if haskey(tls, _TLS_GLOBAL_CONFIG)
            tls[_TLS_GLOBAL_CONFIG]::String
        else
            # Parallel test tasks may call git without `git_run_scope`; use the process-wide empty config.
            _PROCESS_EMPTY_GLOBAL()
        end
        _assert_empty_git_config!(path)
        return path
    end""",
    replacement = raw"""function _git_global_config_path()
        tls = _task_tls()
        path = if haskey(tls, _TLS_GLOBAL_CONFIG)
            tls[_TLS_GLOBAL_CONFIG]::String
        else
            # Parallel test tasks may call git without `git_run_scope`; use the process-wide empty config.
            _PROCESS_EMPTY_GLOBAL()
        end
        return path
    end""",
    replace_count = 1,
    verify = root -> begin
        cmd = _julia_project_cmd(root, "test/mutation_verify_git_global_path_empty_assert.jl")
        return mutation_verify_detected(cmd; dir = root)
    end,
)
