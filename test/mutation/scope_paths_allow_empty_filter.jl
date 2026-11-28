include("mutation_lib.jl")
using AgentRuleLint

const _DETECT = _MUTATION_VERIFY_DETECTED_EXIT

run_source_mutation(;
    name = "scope-paths allow-paths empty item filter",
    rel_path = "src/rules/scope_paths.jl",
    needle = "    for (j, p) in enumerate(raw_parts)\n        isempty(p) && throw(_allow_paths_empty_glob_error(j, s))\n    end\n    return raw_parts\n",
    replacement = "    filter!(!isempty, raw_parts)\n    return raw_parts\n",
    verify = root -> begin
        script = """
        using AgentRuleLint
        try
            AgentRuleLint.parse_allow_paths_cli("a,,b")
            exit($_DETECT)
        catch err
            err isa AgentRuleLint.ConfigError &&
                err.msg == "--allow-paths: empty glob at position 2 in \\"a,,b\\"" ? exit(0) :
                rethrow(err)
        end
        """
        return mutation_verify_script(root, script; dir = root)
    end,
)
