include("mutation_lib.jl")

const _DETECT = _MUTATION_VERIFY_DETECTED_EXIT

run_source_mutation(;
    name = "human gutter span not centred",
    rel_path = "src/format/snippet.jl",
    needle = "    lead = max(0, (slice_budget - span_dw) ÷ 2)",
    replacement = "    lead = 0",
    verify = root -> begin
        script = """
        using AgentRuleLint
        root = normpath(joinpath(dirname(pathof(AgentRuleLint)), ".."))
        line = "a" ^ 50 * "TARGET" * "z" ^ 50
        win = AgentRuleLint.human_snippet_window(line, 51, 56, 30)
        occursin("TARGET", win.excerpt) || exit($_DETECT)
        occursin("aTARGET", win.excerpt) || exit($_DETECT)
        exit(0)
        """
        return mutation_verify_script(root, script; dir = root)
    end,
)

run_source_mutation(;
    name = "human excerpt cap not enforced",
    rel_path = "src/format/grouping.jl",
    needle = "const HUMAN_EXCERPT_CAP = 3",
    replacement = "const HUMAN_EXCERPT_CAP = typemax(Int)",
    verify = root -> begin
        script = """
        using AgentRuleLint
        root = normpath(joinpath(dirname(pathof(AgentRuleLint)), ".."))
        paths = [
            joinpath("test", "corpus", "split_string.jl"),
            joinpath("test", "corpus", "block_expect.jl"),
            joinpath("test", "corpus", "expect_blank_line.jl"),
            joinpath("test", "corpus", "expect_anchor_mismatch.jl"),
        ]
        vs = AgentRuleLint.Violation[]
        for p in paths
            push!(vs, AgentRuleLint.Violation(
                "test-integrity",
                AgentRuleLint.Origin.AGENTRULELINT,
                AgentRuleLint.Level.DENY,
                p,
                AgentRuleLint.Span(1, 1, 1, 5),
                1,
                "",
                AgentRuleLint.ExpectStatus.NONE,
                false,
                "same",
                "intent",
                "do_not",
                AgentRuleLint.FindingDisposition.MUST_FIX,
            ))
        end
        res = AgentRuleLint.CheckResult(vs, true, 1, AgentRuleLint.ConfigSource(), AgentRuleLint.OutputFormat.HUMAN, 20, 0, 4)
        io = IOContext(IOBuffer(), :color => false)
        out = AgentRuleLint.format_human(res; root = root, io = io, output_width = 140)
        loc_lines = filter(l -> startswith(l, "        test/corpus/"), split(out, '\\n'; keepempty = false))
        with_ticks = count(l -> occursin('`', l), loc_lines)
        with_ticks > 3 ? exit($_DETECT) : exit(0)
        """
        return mutation_verify_script(root, script; dir = root)
    end,
)

run_source_mutation(;
    name = "human inline excerpt budget uncapped",
    rel_path = "src/format/human.jl",
    needle = "return loc_part * \" `\" * _truncate_chars(snip, budget, with_ellipsis = true) * \"`\"",
    replacement = "return loc_part * \" `\" * snip * \"`\"",
    verify = root -> begin
        script = """
        using AgentRuleLint
        root = normpath(joinpath(dirname(pathof(AgentRuleLint)), ".."))
        path = joinpath("test", "corpus", "test_integrity_fold_budget.jl")
        res = AgentRuleLint.check(root; paths = [path])
        hits = filter(d -> !d.suppressed, res.violations)
        isempty(hits) && exit(3)
        d = first(hits)
        cap = 80
        line = AgentRuleLint._human_finding_line(root, d, true, cap)
        AgentRuleLint.visible_textwidth(line) > 200 ? exit($_DETECT) : exit(0)
        """
        return mutation_verify_script(root, script; dir = root)
    end,
)
