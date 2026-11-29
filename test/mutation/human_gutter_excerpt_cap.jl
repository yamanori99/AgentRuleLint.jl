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
    name = "human gutter underline past excerpt",
    rel_path = "src/format/common.jl",
    needle = "!isempty(win.underline) && println(buf, string(HUMAN_UNDERLINE_PREFIX, win.underline))",
    replacement = "println(buf, string(HUMAN_UNDERLINE_PREFIX, win.underline, \"xxxx\"))",
    verify = root -> begin
        script = """
        using AgentRuleLint, Base.Unicode
        fixture = mktempdir()
        rel = "mut_gutter_ul.jl"
        line = "    run(Base.Cmd([\\\"pkill\\\", \\\"x\\\"]))"
        mkpath(dirname(joinpath(fixture, rel)))
        write(joinpath(fixture, rel), line * "\\n")
        d = AgentRuleLint.Violation(
            "shell-safety/process-pattern",
            AgentRuleLint.Origin.PRESET,
            AgentRuleLint.Level.DENY,
            rel,
            AgentRuleLint.Span(1, 18, 1, 31),
            1,
            "v1:mut",
            AgentRuleLint.ExpectStatus.NONE,
            false,
            "hazardous shell pattern (pkill)",
            "",
            "",
        )
        res = AgentRuleLint.CheckResult([d], true, 1, AgentRuleLint.ConfigSource(), AgentRuleLint.OutputFormat.HUMAN, 20, 0, 1)
        io = IOContext(IOBuffer(), :color => false)
        out = AgentRuleLint.format_human(res; root = fixture, io = io, output_width = 80)
        ul_prefix = AgentRuleLint.HUMAN_UNDERLINE_PREFIX
        code_prefix = AgentRuleLint.HUMAN_CODE_PREFIX
        lines = split(out, '\\n'; keepempty = false)
        for (i, line) in enumerate(lines)
            s = AgentRuleLint.strip_ansi(line)
            startswith(s, code_prefix) || continue
            body = rstrip(s[(length(code_prefix) + 1):end])
            for j in (i + 1):length(lines)
                ul_s = AgentRuleLint.strip_ansi(lines[j])
                startswith(ul_s, code_prefix) && break
                startswith(ul_s, ul_prefix) || continue
                ub = strip(ul_s[(length(ul_prefix) + 1):end])
                all(c -> c in (' ', '^', '_'), ub) || continue
                textwidth(ub) > textwidth(body) ? exit($_DETECT) : exit(0)
            end
        end
        exit($_DETECT)
        """
        return mutation_verify_script(root, script; dir = root)
    end,
)

run_source_mutation(;
    name = "human gutter excerpt budget uncapped",
    rel_path = "src/format/common.jl",
    needle = "    budget = human_codeblock_body_budget(width)",
    replacement = "    budget = typemax(Int)",
    verify = root -> begin
        script = """
        using AgentRuleLint, Base.Unicode
        root = normpath(joinpath(dirname(pathof(AgentRuleLint)), ".."))
        function human_excerpt_lines(text)
            cp = AgentRuleLint.HUMAN_CODE_PREFIX
            return [
                AgentRuleLint.strip_ansi(l) for l in split(text, '\\n'; keepempty = false) if
                startswith(AgentRuleLint.strip_ansi(l), cp)
            ]
        end
        function excerpt_body(line)
            _, body = split(line, "> "; limit = 2)
            return rstrip(body)
        end
        path = joinpath("test", "corpus", "test_integrity_fold_budget.jl")
        res = AgentRuleLint.check(root; paths = [path])
        io = IOContext(IOBuffer(), :color => false)
        cap = 80
        out = AgentRuleLint.format_human(res; root = root, io = io, output_width = cap)
        budget = AgentRuleLint.human_codeblock_body_budget(cap)
        for line in human_excerpt_lines(out)
            body = excerpt_body(line)
            textwidth(body) > budget && exit($_DETECT)
        end
        exit(0)
        """
        return mutation_verify_script(root, script; dir = root)
    end,
)
