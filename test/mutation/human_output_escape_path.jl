include("mutation_lib.jl")

const _DETECT = _MUTATION_VERIFY_DETECTED_EXIT

run_source_mutation(;
    name = "human path escape bypassed",
    rel_path = "src/format/common.jl",
    needle = "function format_human_loc(d::Violation)\n    path = escape_human_output_text(d.path)",
    replacement = "function format_human_loc(d::Violation)\n    path = d.path",
    verify = root -> begin
        script = """
        using AgentRuleLint
        bad = "p\\nx.jl"
        d = AgentRuleLint.Violation(
            "test-integrity",
            AgentRuleLint.Origin.AGENTRULELINT,
            AgentRuleLint.Level.DENY,
            bad,
            AgentRuleLint.Span(1, 1, 1, 1),
            1,
            "",
            AgentRuleLint.ExpectStatus.NONE,
            false,
            "m",
            "i",
            "n",
            AgentRuleLint.FindingDisposition.MUST_FIX,
        )
        res = AgentRuleLint.CheckResult([d], true, 1, AgentRuleLint.ConfigSource(),
            AgentRuleLint.OutputFormat.HUMAN, 20, 0, 1)
        out = AgentRuleLint.format_human(res; root = pwd(), io = IOContext(IOBuffer(), :color => false))
        loc_lines = filter(l -> startswith(l, "        ") && !startswith(l, "          "), split(out, '\\n'; keepempty = false))
        (length(loc_lines) == 1 && occursin("\\\\n", only(loc_lines))) ? exit(0) : exit($_DETECT)
        """
        return mutation_verify_script(root, script; dir = root)
    end,
)
