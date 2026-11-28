include("mutation_lib.jl")

run_source_mutation(;
    name = "test-integrity @test_skip count only",
    rel_path = "src/rules/test_integrity.jl",
    needle = """const _SKIP_BROKEN_MACROS = (\"test_skip\", \"test_broken\")""",
    replacement = """const _SKIP_BROKEN_MACROS = (\"test_broken\",)""",
    verify = root -> begin
        cmd = _julia_project_cmd(root, "test/test_integrity_mutation_skip_only.jl")
        return detector_disabled(cmd; dir = root)
    end,
)
