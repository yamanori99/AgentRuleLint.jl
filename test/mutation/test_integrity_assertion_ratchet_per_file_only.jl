include("mutation_lib.jl")

run_source_mutation(;
    name = "test-integrity assertion ratchet fires on per-file move without suite drop",
    rel_path = "src/rules/test_integrity.jl",
    needle = "    head_total >= base_total && return nothing",
    replacement = "    false && head_total >= base_total && return nothing",
    verify = root -> begin
        cmd = _julia_project_cmd(root, "test/mutation_verify_assertion_ratchet_per_file.jl")
        return mutation_verify_detected(cmd; dir = root)
    end,
)
