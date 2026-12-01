include("mutation_lib.jl")

const _DETECT = _MUTATION_VERIFY_DETECTED_EXIT

run_source_mutation(;
    name = "explain list marks every rule enabled by default",
    rel_path = "src/format/explain_list.jl",
    needle = "return def.id in DEFAULT_ACTIVE_BUILTIN_RULE_IDS",
    replacement = "return true",
    verify = root -> begin
        script = """
        using AgentRuleLint
        off_ids = Set([d.id for d in AgentRuleLint.RULE_DEFS if !(d.id in AgentRuleLint.DEFAULT_ACTIVE_BUILTIN_RULE_IDS)])
        isempty(off_ids) && exit(0)
        human = AgentRuleLint.format_explain_list_human()
        for line in split(strip(human), '\\n'; keepempty = false)[2:end]
            parts = split(line, '\\t')
            length(parts) >= 3 || continue
            id, en = parts[1], parts[3]
            id in off_ids && en == "off" && exit(0)
        end
        exit($_DETECT)
        """
        return mutation_verify_script(root, script; dir = root)
    end,
)
