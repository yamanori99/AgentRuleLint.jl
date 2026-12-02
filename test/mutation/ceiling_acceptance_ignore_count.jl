include("mutation_lib.jl")

run_source_mutation(;
    name = "ceiling acceptance without per-path count cap",
    rel_path = "src/ratchet.jl",
    needle = "        ceiling < 1 && continue\n        sort!(idxs; by = i -> _ceiling_accept_sort_key(diags[i]))\n        for (k, i) in enumerate(idxs)\n            k > ceiling && break",
    replacement = "        sort!(idxs; by = i -> _ceiling_accept_sort_key(diags[i]))\n        for (k, i) in enumerate(idxs)\n            false && break",
    verify = root -> begin
        cmd = _julia_project_cmd(root, "test/mutation_verify_ceiling_acceptance_ignore_count.jl")
        return mutation_verify_detected(cmd; dir = root)
    end,
)
