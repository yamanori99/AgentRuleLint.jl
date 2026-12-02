include("mutation_lib.jl")

run_source_mutation(;
    name = "silent-catch exit propagation",
    rel_path = "src/syntax/try_catch_analysis.jl",
    needle = "    _expr_is_exit_nonzero_literal(node, pos, src) && return true\n",
    replacement = "    return true # MUTATION\n    _expr_is_exit_nonzero_literal(node, pos, src) && return true\n",
    verify = root -> begin
        cmd = _julia_project_cmd(
            root,
            "test/test_silent_catch_mutation_detector.jl",
            "silent_catch_fp_catch_exit.jl",
        )
        return !detector_disabled(cmd; dir = root)
    end,
)
