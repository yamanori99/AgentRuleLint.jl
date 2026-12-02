include("mutation_lib.jl")

run_source_mutation(;
    name = "ceiling acceptance without per-path count cap",
    rel_path = "src/ratchet.jl",
    needle = "            k > ceiling && break",
    replacement = "            false",
    verify = root -> begin
        cmd = _julia_project_cmd(root, "test/mutation_verify_ceiling_acceptance_ignore_count.jl")
        return mutation_verify_detected(cmd; dir = root)
    end,
)
