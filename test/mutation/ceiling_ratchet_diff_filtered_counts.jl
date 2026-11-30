include("mutation_lib.jl")

run_source_mutation(;
    name = "ceiling-ratchet under diff counts post-filter violations only",
    rel_path = "src/runner.jl",
    needle = """    pre_filter_violation_counts =
        diff_scope === nothing ? nothing : count_violation_hits(all_diags)
""",
    replacement = "",
    verify = root -> begin
        cmd = _julia_project_cmd(root, "test/mutation_verify_ceiling_ratchet_diff_full_file.jl")
        return mutation_verify_detected(cmd; dir = root)
    end,
)