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
        line = "a" ^ 80 * "TARGET"
        win = AgentRuleLint.human_snippet_window(line, 81, 86, 24)
        occursin("TARGET", win.excerpt) || exit($_DETECT)
        startswith(win.excerpt, AgentRuleLint.HUMAN_GUTTER_ELLIPSIS) || exit($_DETECT)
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
        using AgentRuleLint
        root = normpath(joinpath(dirname(pathof(AgentRuleLint)), ".."))
        path = joinpath("test", "corpus", "expect_anchor_mismatch.jl")
        res = AgentRuleLint.check(root; paths = [path])
        io = IOContext(IOBuffer(), :color => false)
        out = AgentRuleLint.format_human(res; root = root, io = io, output_width = 80)
        ul_prefix = AgentRuleLint.HUMAN_UNDERLINE_PREFIX
        code_prefix = AgentRuleLint.HUMAN_CODE_PREFIX
        lines = split(out, '\\n'; keepempty = false)
        for (i, line) in enumerate(lines)
            s = AgentRuleLint.strip_ansi(line)
            startswith(s, code_prefix) || continue
            body = rstrip(s[(length(code_prefix) + 1):end])
            for j in (i + 1):length(lines)
                ul = lines[j]
                ul_s = AgentRuleLint.strip_ansi(ul)
                if startswith(ul_s, code_prefix)
                    break
                end
                startswith(ul_s, ul_prefix) || continue
                occursin('^', ul) || continue
                ub = rstrip(ul_s[(length(ul_prefix) + 1):end])
                Base.Unicode.textwidth(ub) > Base.Unicode.textwidth(body) ? exit($_DETECT) : exit(0)
            end
        end
        exit(0)
        """
        return mutation_verify_script(root, script; dir = root)
    end,
)
