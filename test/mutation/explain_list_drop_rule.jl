include("mutation_lib.jl")

const _DETECT = _MUTATION_VERIFY_DETECTED_EXIT

run_source_mutation(;
    name = "explain list omits first built-in rule",
    rel_path = "src/format/explain_list.jl",
    needle = "for def in RULE_DEFS",
    replacement = "for def in RULE_DEFS[2:end]",
    replace_count = typemax(Int),
    verify = root -> begin
        script = """
        using AgentRuleLint
        want = sort!([d.id for d in AgentRuleLint.RULE_DEFS])
        human_ids = String[]
        for line in split(strip(AgentRuleLint.format_explain_list_human()), '\\n'; keepempty = false)[2:end]
            push!(human_ids, split(line, '\\t')[1])
        end
        sort(human_ids) == want ? exit(0) : exit($_DETECT)
        """
        return mutation_verify_script(root, script; dir = root)
    end,
)
