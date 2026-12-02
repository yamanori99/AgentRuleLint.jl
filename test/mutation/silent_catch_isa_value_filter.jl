include("mutation_lib.jl")

run_source_mutation(;
    name = "silent-catch try-value isa filter",
    rel_path = "src/syntax/try_catch_analysis.jl",
    needle = "    return _expr_is_catchvar_isa_value(stmt, sp, src, catch_var)\n",
    replacement = "    return false # MUTATION\n",
    verify = root -> begin
        cmd = _julia_project_cmd(
            root,
            "test/test_silent_catch_mutation_detector.jl",
            "silent_catch_fp_asserted_isa_try_value_assign.jl",
        )
        return !detector_disabled(cmd; dir = root)
    end,
)
