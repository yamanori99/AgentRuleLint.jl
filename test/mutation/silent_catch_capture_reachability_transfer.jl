include("mutation_lib.jl")

run_source_mutation(;
    name = "silent-catch capture assert reachability transfer",
    rel_path = "src/syntax/try_catch_analysis.jl",
    needle = "        _stmt_exhausts_linear_reachability(st, sp, src) && (reachable = false)\n",
    replacement = "        # MUTATION capture reachability\n",
    verify = root -> begin
        cmd = _julia_project_cmd(
            root,
            "test/mutation_verify_silent_catch_capture_after_continue.jl",
        )
        return mutation_verify_detected(cmd; dir = root)
    end,
)
