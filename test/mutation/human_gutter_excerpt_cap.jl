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
    name = "human inline excerpt budget uncapped",
    rel_path = "src/format/human.jl",
    needle = "return body * \" `\" * _truncate_chars(snip, budget, with_ellipsis = true) * \"`\"",
    replacement = "return body * \" `\" * snip * \"`\"",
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
        line = AgentRuleLint._human_finding_line(root, d, "", cap)
        AgentRuleLint.visible_textwidth(line) > 200 ? exit($_DETECT) : exit(0)
        """
        return mutation_verify_script(root, script; dir = root)
    end,
)
