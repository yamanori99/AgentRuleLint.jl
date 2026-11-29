include("mutation_lib.jl")

const _DETECT = _MUTATION_VERIFY_DETECTED_EXIT

run_source_mutation(;
    name = "slice_line_codepoint_cols multibyte end column",
    rel_path = "src/syntax/normalize.jl",
    needle = """
        i_after = codepoint_col_start_index(line, ec + 1)
        return line[i0:prevind(line, i_after)]
    """,
    replacement = """
        i = codepoint_col_start_index(line, ec)
        i1 = if i >= lastindex(line)
            lastindex(line)
        else
            nxt = nextind(line, i)
            nxt > lastindex(line) ? lastindex(line) : nxt - 1
        end
        return line[i0:i1]
    """,
    verify = root -> begin
        script = """
        using AgentRuleLint
        try
            AgentRuleLint.slice_line_codepoint_cols("a日b", 2, 2)
            exit(0)
        catch
            exit($_DETECT)
        end
        """
        return mutation_verify_script(root, script; dir = root)
    end,
)
