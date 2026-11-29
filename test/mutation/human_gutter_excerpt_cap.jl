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
    rel_path = "src/format/human.jl",
    needle = "i <= HUMAN_EXCERPT_CAP",
    replacement = "i <= typemax(Int)",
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
        res = AgentRuleLint.check(root; paths = paths)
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
    name = "human finding line width uncapped",
    rel_path = "src/format/human.jl",
    needle = "    visible_textwidth(line) <= width && return line",
    replacement = "    return line",
    verify = root -> begin
        script = """
        using AgentRuleLint, Base.Unicode
        root = normpath(joinpath(dirname(pathof(AgentRuleLint)), ".."))
        path = joinpath("test", "corpus", "test_integrity_fold_budget.jl")
        res = AgentRuleLint.check(root; paths = [path])
        io = IOContext(IOBuffer(), :color => false)
        cap = 80
        out = AgentRuleLint.format_human(res; root = root, io = io, output_width = cap)
        for line in split(out, '\\n'; keepempty = false)
            s = AgentRuleLint.strip_ansi(line)
            startswith(s, "AgentRuleLint v") && continue
            startswith(s, "Explain one finding:") && continue
            startswith(s, "FAILED (exit") && continue
            startswith(s, "PASSED (exit") && continue
            textwidth(s) > cap && exit($_DETECT)
        end
        exit(0)
        """
        return mutation_verify_script(root, script; dir = root)
    end,
)
