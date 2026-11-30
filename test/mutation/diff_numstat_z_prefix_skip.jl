include("mutation_lib.jl")

run_source_mutation(;
    name = "diff numstat -z prefix skip bypass",
    rel_path = "src/diff.jl",
    needle = "        rec = String(parts[i])\n        tabs = split(rec, '\\t'; limit = 3)",
    replacement = """
        rec = String(parts[i])
        if startswith(rec, "diff --git") || startswith(rec, "diff --cc")
            i += 1
            continue
        end
        tabs = split(rec, '\\t'; limit = 3)
    """,
    verify = root -> mutation_verify_driver(root, "test/mutation_verify_numstat_z_prefix_skip.jl"; dir = root),
)
