include("mutation_lib.jl")

run_source_mutation(;
    name = "ceiling-ratchet under diff counts post-filter violations only",
    rel_path = "src/runner.jl",
    needle = "            viol_counts =\n                pre_filter_violation_counts === nothing ?\n                count_violation_hits(all_diags) : pre_filter_violation_counts",
    replacement = "            viol_counts = count_violation_hits(all_diags)",
    verify = root -> begin
        cmd = _julia_project_cmd(root, "test/mutation_verify_ceiling_ratchet_diff_full_file.jl")
        return mutation_verify_detected(cmd; dir = root)
    end,
)
