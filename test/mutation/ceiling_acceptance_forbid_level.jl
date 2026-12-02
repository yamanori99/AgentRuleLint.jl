include("mutation_lib.jl")

run_source_mutation(;
    name = "ceiling acceptance ignores forbid-level rules",
    rel_path = "src/ratchet.jl",
    needle = "        effective_ceiling_rule_level(policy, d.rule_id) == Level.FORBID && continue",
    replacement = "        false && continue",
    extra_patches = [
        "function _reject_forbid_ceilings_entries!(
        viol::Dict{String, Dict{String, Int}},
        exp::Dict{String, Dict{String, Int}},
        policy::PolicyBundle,
    )
    for rid in keys(viol)" =>
            "function _reject_forbid_ceilings_entries!(
        viol::Dict{String, Dict{String, Int}},
        exp::Dict{String, Dict{String, Int}},
        policy::PolicyBundle,
    )
    return nothing
    for rid in keys(viol)",
    ],
    verify = root -> begin
        cmd = _julia_project_cmd(root, "test/mutation_verify_ceiling_acceptance_forbid.jl")
        return mutation_verify_detected(cmd; dir = root)
    end,
)
