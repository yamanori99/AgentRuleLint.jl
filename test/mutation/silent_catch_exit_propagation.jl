include("mutation_lib.jl")

run_source_mutation(;
    name = "silent-catch exit propagation",
    rel_path = "src/syntax/try_catch_analysis.jl",
    needle = "    return leaf in (\"rethrow\", \"throw\", \"exit\")\n",
    replacement = "    return leaf in (\"rethrow\", \"throw\") # MUTATION\n",
    verify = root -> begin
        cmd = _julia_project_cmd(
            root,
            "test/test_silent_catch_mutation_detector.jl",
            "silent_catch_fp_catch_exit.jl",
        )
        return !detector_disabled(cmd; dir = root)
    end,
)
