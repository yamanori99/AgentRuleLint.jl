include("mutation_lib.jl")

const _DETECT = _MUTATION_VERIFY_DETECTED_EXIT

run_source_mutation(;
    name = "platform guard removed from check",
    rel_path = "src/AgentRuleLint.jl",
    needle = "    require_supported_platform!()\n    try",
    replacement = "    try",
    verify = root -> begin
        script = """
        using AgentRuleLint
        const ROOT = $(repr(root))
        include(joinpath(ROOT, "test", "platform_wiring_lib.jl"))
        v = platform_guard_wiring_violations(ROOT)
        isempty(v) ? exit(0) : exit($_DETECT)
        """
        return mutation_verify_script(root, script; dir = root)
    end,
)
