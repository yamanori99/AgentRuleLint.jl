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
        line = "\\tmark"
        win = AgentRuleLint.human_snippet_window(line, 1, 1, 12)
        n = count(c -> c == '^', win.underline)
        n == 4 ? exit(0) : exit($_DETECT)
        """
        return mutation_verify_script(root, script; dir = root)
    end,
)
