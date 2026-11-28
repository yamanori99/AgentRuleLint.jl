include("mutation_lib.jl")

run_source_mutation(;
    name = "test-integrity diff include split cover fail-open",
    rel_path = "src/rules/test_integrity.jl",
    needle = "return _ti_fingerprint_covers(base_fp, combined)",
    replacement = "return true",
    verify = root -> begin
        cmd = _julia_project_cmd(root, "test/test_integrity_mutation_diff_cover.jl")
        return detector_disabled(cmd; dir = root)
    end,
)
