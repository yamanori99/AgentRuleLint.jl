include("mutation_lib.jl")

run_source_mutation(;
    name = "silent-catch exit(0) widen",
    rel_path = "src/syntax/try_catch_analysis.jl",
    needle = "    return n != 0\n",
    replacement = "    return true # MUTATION\n",
    verify = root -> begin
        cmd = _julia_project_cmd(
            root,
            "test/test_silent_catch_mutation_detector.jl",
            "silent_catch_evasion_exit_zero.jl",
        )
        return detector_disabled(cmd; dir = root)
    end,
)
