include("mutation_lib.jl")

const _DETECT = _MUTATION_VERIFY_DETECTED_EXIT

run_source_mutation(;
    name = "human snippet underline codepoint width",
    rel_path = "src/format/snippet.jl",
    needle = "        cw = widths[cp]",
    replacement = "        cw = 1",
    verify = root -> begin
        script = """
        using AgentRuleLint
        root = normpath(joinpath(dirname(pathof(AgentRuleLint)), ".."))
        line = "日本語" ^ 6
        win = AgentRuleLint.human_snippet_window(line, 3, 4, 8)
        tw_ex = Base.Unicode.textwidth(win.excerpt)
        tw_ul = Base.Unicode.textwidth(win.underline)
        tw_ul > tw_ex ? exit($_DETECT) : exit(0)
        """
        return mutation_verify_script(root, script; dir = root)
    end,
)
