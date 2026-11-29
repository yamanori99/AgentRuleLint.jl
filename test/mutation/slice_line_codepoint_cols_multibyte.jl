include("mutation_lib.jl")

const _DETECT = _MUTATION_VERIFY_DETECTED_EXIT

run_source_mutation(;
    name = "codepoint_col_end_index multibyte end",
    rel_path = "src/syntax/normalize.jl",
    needle = """function codepoint_col_end_index(line::AbstractString, col::Int)
    isempty(line) && return lastindex(line)
    ec = min(max(col, 1), length(line))
    ec >= length(line) && return lastindex(line)
    i_after = codepoint_col_start_index(line, ec + 1)
    return prevind(line, i_after)
end""",
    replacement = """function codepoint_col_end_index(line::AbstractString, col::Int)
    i = codepoint_col_start_index(line, col)
    i >= lastindex(line) && return lastindex(line)
    nxt = nextind(line, i)
    return nxt > lastindex(line) ? lastindex(line) : nxt - 1
end""",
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