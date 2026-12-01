include("mutation_lib.jl")

run_source_mutation(;
    name = "ceilings.toml must reject forbid-level rule entries",
    rel_path = "src/ratchet.jl",
    needle = "    _reject_forbid_ceilings_entries!(viol, exp, policy)\n",
    replacement = "",
    verify = root ->
    mutation_verify_driver(root, "test/mutation_verify_ceilings_reject_forbid.jl"; dir = root),
)
