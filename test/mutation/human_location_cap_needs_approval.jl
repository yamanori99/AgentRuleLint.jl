include("mutation_lib.jl")

const _DETECT = _MUTATION_VERIFY_DETECTED_EXIT

run_source_mutation(;
    name = "human location cap applies to needs-approval",
    rel_path = "src/format/human.jl",
    needle = "return disp != FindingDisposition.NEEDS_HUMAN_APPROVAL",
    replacement = "return true",
    verify = root -> begin
        script = """
        using AgentRuleLint
        vs = AgentRuleLint.Violation[]
        for i in 1:250
            push!(vs, AgentRuleLint.Violation(
                "test-integrity",
                AgentRuleLint.Origin.AGENTRULELINT,
                AgentRuleLint.Level.DENY,
                "test/corpus/cap_\$i.jl",
                AgentRuleLint.Span(1, 1, 1, 1),
                1,
                "",
                AgentRuleLint.ExpectStatus.NONE,
                false,
                "hit",
                "i",
                "n",
                AgentRuleLint.FindingDisposition.MUST_FIX,
            ))
        end
        push!(vs, AgentRuleLint.Violation(
            "protected-paths",
            AgentRuleLint.Origin.AGENTRULELINT,
            AgentRuleLint.Level.FORBID,
            "secret.txt",
            AgentRuleLint.Span(1, 1, 1, 1),
            1,
            "",
            AgentRuleLint.ExpectStatus.NONE,
            false,
            "protected",
            "i",
            "n",
            AgentRuleLint.FindingDisposition.NEEDS_HUMAN_APPROVAL,
            diff_preview = "@@\\n-x\\n+y",
        ))
        res = AgentRuleLint.CheckResult(vs, true, 1, AgentRuleLint.ConfigSource(),
            AgentRuleLint.OutputFormat.HUMAN, 20, 0, length(vs))
        out = AgentRuleLint.format_human(res; root = pwd(), io = IOContext(IOBuffer(), :color => false))
        occursin("Needs approval:", out) && occursin("secret.txt", out) ? exit(0) : exit($_DETECT)
        """
        return mutation_verify_script(root, script; dir = root)
    end,
)

run_source_mutation(;
    name = "human finding location display cap not enforced",
    rel_path = "src/format/grouping.jl",
    needle = "const HUMAN_LOCATION_CAP_TOTAL = 200",
    replacement = "const HUMAN_LOCATION_CAP_TOTAL = typemax(Int)",
    verify = root -> begin
        script = """
        using AgentRuleLint
        vs = AgentRuleLint.Violation[]
        for i in 1:250
            push!(vs, AgentRuleLint.Violation(
                "test-integrity",
                AgentRuleLint.Origin.AGENTRULELINT,
                AgentRuleLint.Level.DENY,
                "test/corpus/cap_\$i.jl",
                AgentRuleLint.Span(1, 1, 1, 1),
                1,
                "",
                AgentRuleLint.ExpectStatus.NONE,
                false,
                "hit",
                "i",
                "n",
                AgentRuleLint.FindingDisposition.MUST_FIX,
            ))
        end
        res = AgentRuleLint.CheckResult(vs, true, 1, AgentRuleLint.ConfigSource(),
            AgentRuleLint.OutputFormat.HUMAN, 20, 0, length(vs))
        out = AgentRuleLint.format_human(res; root = pwd(), io = IOContext(IOBuffer(), :color => false))
        occursin("finding locations omitted", out) ? exit(0) : exit($_DETECT)
        """
        return mutation_verify_script(root, script; dir = root)
    end,
)
