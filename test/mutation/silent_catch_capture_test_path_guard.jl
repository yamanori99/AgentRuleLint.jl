include("mutation_lib.jl")

run_source_mutation(;
    name = "silent-catch capture exemption test/ path guard",
    rel_path = "src/rules/silent_catch.jl",
    needle = """        if startswith(path, "test/") &&
                    captured_exception_test_asserted(tree, source, site)
                continue
            end
    """,
    replacement = """        if captured_exception_test_asserted(tree, source, site)
                continue
            end
    """,
    verify = root -> begin
        cmd = _julia_project_cmd(
            root,
            "test/mutation_verify_silent_catch_capture_test_path.jl",
        )
        return mutation_verify_detected(cmd; dir = root)
    end,
)
