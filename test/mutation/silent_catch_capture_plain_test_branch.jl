include("mutation_lib.jl")

run_source_mutation(;
    name = "silent-catch capture @test var binding check",
    rel_path = "src/syntax/try_catch_analysis.jl",
    needle = """    for (c, p) in _child_positions(stmt, sp)[1]
            syntax_is_trivia(c) && continue
            return _test_macro_valid_for_var(c, p, src, var)
        end
    """,
    replacement = """    for (c, p) in _child_positions(stmt, sp)[1]
            syntax_is_trivia(c) && continue
            _macro_is_test_assert(c, p, src) && return true
            return _test_macro_valid_for_var(c, p, src, var)
        end
    """,
    verify = root -> begin
        cmd = _julia_project_cmd(
            root,
            "test/mutation_verify_silent_catch_capture_wrong_var.jl",
        )
        return mutation_verify_detected(cmd; dir = root)
    end,
)
