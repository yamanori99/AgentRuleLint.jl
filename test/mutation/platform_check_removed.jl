include("mutation_lib.jl")
using AgentRuleLint

const _DETECT = _MUTATION_VERIFY_DETECTED_EXIT
run_source_mutation(;
    name = "platform guard removed from check",
    rel_path = "src/AgentRuleLint.jl",
    needle = "    require_supported_platform!()\n    try",
    replacement = "    try",
    verify = root -> begin
        script = """
        using AgentRuleLint
        task_local_storage()[AgentRuleLint._TLS_PLATFORM_WINDOWS_OVERRIDE] = true
        try
            AgentRuleLint.check($(repr(root)))
            exit($_DETECT)
        catch err
            err isa AgentRuleLint.ConfigError || rethrow()
            exit(0)
        end
        """
        return mutation_verify_script(root, script; dir = root)
    end,
)
