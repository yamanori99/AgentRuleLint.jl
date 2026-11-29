include("mutation_lib.jl")

run_source_mutation(;
    name = "silent-catch capture plain @test branch",
    rel_path = "src/syntax/try_catch_analysis.jl",
    needle = """    if _test_macro_valid_for_var(stmt, sp, src, var)
            return true
        end
    """,
    replacement = """    if false # MUTATION
            return true
        end
    """,
    verify = root -> begin
        cmd = _julia_project_cmd(
            root,
            "test/mutation_verify_silent_catch_capture_plain_test.jl",
        )
        return mutation_verify_detected(cmd; dir = root)
    end,
)
