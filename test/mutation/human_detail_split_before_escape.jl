include("mutation_lib.jl")

const _DETECT = _MUTATION_VERIFY_DETECTED_EXIT

run_source_mutation(;
    name = "human detail escape-then-split",
    rel_path = "src/format/human.jl",
    needle = "    for raw_ln in split(detail, '\\n'; keepempty = false)\n        _human_print_detail_wrapped!(buf, width, escape_human_output_text(raw_ln))",
    replacement = "    for raw_ln in split(escape_human_output_text(detail), '\\n'; keepempty = false)\n        _human_print_detail_wrapped!(buf, width, raw_ln)",
    verify = root -> begin
        script = """
        using AgentRuleLint
        dir = mktempdir()
        write(joinpath(dir, "t.jl"), "x\\n")
        detail = "line one\\nline two"
        d = AgentRuleLint.Violation(
            "expect-audit",
            AgentRuleLint.Origin.AGENTRULELINT,
            AgentRuleLint.Level.FORBID,
            "t.jl",
            AgentRuleLint.Span(1, 1, 1, 1),
            1,
            "",
            AgentRuleLint.ExpectStatus.NONE,
            false,
            detail,
            "intent",
            "do_not",
            AgentRuleLint.FindingDisposition.MUST_FIX;
            fix = "f",
        )
        res = AgentRuleLint.CheckResult([d], true, 1, AgentRuleLint.ConfigSource(),
            AgentRuleLint.OutputFormat.HUMAN, 20, 0, 1)
        out = AgentRuleLint.format_human(res; root = dir, io = IOContext(IOBuffer(), :color => false),
            output_width = 120)
        lines = split(out, '\\n'; keepempty = false)
        detail_hits = filter(l -> startswith(l, "          line "), lines)
        length(detail_hits) >= 2 || exit($_DETECT)
        exit(0)
        """
        return mutation_verify_script(root, script; dir = root)
    end,
)
