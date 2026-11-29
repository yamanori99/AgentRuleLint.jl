include("mutation_lib.jl")

run_source_mutation(;
    name = "test-integrity forbid default table",
    rel_path = "src/rules/test_integrity.jl",
    needle = "det == TestIntegrityDetection.TRIVIAL_TEST && return Level.FORBID",
    replacement = "det == TestIntegrityDetection.TRIVIAL_TEST && return Level.DENY",
    verify = root -> begin
        script = joinpath("test", "mutation", "detectors", "test_integrity_forbid_default_table.jl")
        cmd = _julia_project_cmd(root, script)
        return mutation_verify_detected(cmd; dir = root)
    end,
)
