include("mutation_lib.jl")

const _DETECT = _MUTATION_VERIFY_DETECTED_EXIT

run_source_mutation(;
    name = "human groups by rule and message not rule and fix",
    rel_path = "src/format/grouping.jl",
    needle = "key = _human_rule_group_key(d.rule_id, d.fix)",
    replacement = "key = _human_rule_group_key(d.rule_id, d.message)",
    verify = root -> begin
        script = """
        using AgentRuleLint
        root = normpath(joinpath(dirname(pathof(AgentRuleLint)), ".."))
        fix = "same fix"
        msgs = ("runtime eval (eval)", "runtime eval (Core.eval)", "unsafe_* call (unsafe_load)")
        vs = AgentRuleLint.Violation[]
        for (i, msg) in enumerate(msgs)
            push!(vs, AgentRuleLint.Violation(
                "unsafe-boundary",
                AgentRuleLint.Origin.AGENTRULELINT,
                AgentRuleLint.Level.WARN,
                "src/hit_\$i.jl",
                AgentRuleLint.Span(i, 1, i, 5),
                i,
                "",
                AgentRuleLint.ExpectStatus.NONE,
                false,
                msg,
                "intent",
                "do_not",
                AgentRuleLint.FindingDisposition.MUST_FIX;
                fix = fix,
            ))
        end
        res = AgentRuleLint.CheckResult(vs, true, 1, AgentRuleLint.ConfigSource(), AgentRuleLint.OutputFormat.HUMAN, 20, 0, 3)
        io = IOContext(IOBuffer(), :color => false)
        out = AgentRuleLint.format_human(res; root = root, io = io)
        headers = count(l -> startswith(l, "  unsafe-boundary ("), split(out, '\\n'; keepempty = false))
        headers > 1 ? exit($_DETECT) : exit(0)
        """
        return mutation_verify_script(root, script; dir = root)
    end,
)
