include("mutation_lib.jl")

const _DETECT = _MUTATION_VERIFY_DETECTED_EXIT

run_source_mutation(;
    name = "human excerpt escape bypassed",
    rel_path = "src/format/human.jl",
    needle = "snip = escape_human_output_text(raw)",
    replacement = "snip = raw",
    verify = root -> begin
        script = """
        using AgentRuleLint
        dir = mktempdir()
        rel = "x.jl"
        write(joinpath(dir, rel), "a = 1 # \\e")
        d = AgentRuleLint.Violation(
            "test-integrity",
            AgentRuleLint.Origin.AGENTRULELINT,
            AgentRuleLint.Level.DENY,
            rel,
            AgentRuleLint.Span(1, 1, 1, 3),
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
        out = AgentRuleLint.format_human(res; root = dir, io = IOContext(IOBuffer(), :color => false))
        occursin('\\e', out) ? exit($_DETECT) : exit(0)
        """
        return mutation_verify_script(root, script; dir = root)
    end,
)
