include("mutation_lib.jl")

run_source_mutation(;
    name = "test-integrity assertion ratchet must-fix disposition",
    rel_path = "src/rules/test_integrity.jl",
    needle = "        disposition = FindingDisposition.NEEDS_HUMAN_APPROVAL,",
    replacement = "        disposition = FindingDisposition.MUST_FIX,",
    verify = root -> begin
        cmd = _julia_project_cmd(root, "test/mutation_verify_assertion_ratchet_disposition.jl")
        return mutation_verify_detected(cmd; dir = root)
    end,
)
