include("mutation_lib.jl")

run_source_mutation(;
    name = "silent-catch captured-exception exemption widen",
    rel_path = "src/syntax/try_catch_analysis.jl",
    needle = """        _macro_is_test_assert(st, sp, src) &&
            _tree_references_identifier(st, sp, src, vname) &&
            return true
    """,
    replacement = """        _tree_references_identifier(st, sp, src, vname) &&
            return true
    """,
    verify = root -> begin
        cmd = _julia_project_cmd(
            root,
            "test/mutation_verify_silent_catch_capture_assert.jl",
        )
        return mutation_verify_detected(cmd; dir = root)
    end,
)
