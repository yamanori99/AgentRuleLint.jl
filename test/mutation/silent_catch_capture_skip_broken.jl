include("mutation_lib.jl")

run_source_mutation(;
    name = "silent-catch capture skip/broken kw guard",
    rel_path = "src/syntax/try_catch_analysis.jl",
    needle = "    _macro_test_skip_or_broken(node, pos, src) && return false\n",
    replacement = "    # MUTATION skip/broken\n",
    verify = root -> begin
        cmd = _julia_project_cmd(
            root,
            "test/mutation_verify_silent_catch_capture_skip_kw.jl",
        )
        return mutation_verify_detected(cmd; dir = root)
    end,
)
