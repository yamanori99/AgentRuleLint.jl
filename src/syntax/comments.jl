const COMMENT_KIND = JuliaSyntax.K"Comment"

function whitespace_kind(k)
    return k == JuliaSyntax.K"Whitespace" || k == JuliaSyntax.K"NewlineWs"
end

function _line_start_byte(source::AbstractString, line_no::Int)
    line_no <= 1 && return 1
    line = 1
    for (i, c) in enumerate(source)
        c == '\n' && (line += 1; line == line_no) && return i + 1
    end
    return ncodeunits(source) + 1
end

function _prefix_before_byte_is_blank(source::AbstractString, byte_pos::Int)
    byte_pos <= 1 && return true
    line_start = _line_start_byte(source, line_number_at_byte(source, byte_pos))
    end_byte = min(byte_pos - 1, ncodeunits(source))
    end_byte < line_start && return true
    prefix = slice_source(source, line_start, end_byte)
    return all(c -> whitespace_kind_for_char(c), prefix)
end

function whitespace_kind_for_char(c::Char)
    return c == ' ' || c == '\t' || c == '\r' || c == '\n'
end

function _comment_token_text(node, source::AbstractString, pos::Int)
    byte_len = syntax_span(node)
    hi = min(pos + byte_len - 1, ncodeunits(source))
    lo = max(1, pos)
    return slice_source(source, lo, hi)
end

function _walk_collect_comment_trivia!(out::Vector{Tuple{Int, SyntaxTree}}, node::SyntaxTree, pos::Int)
    ch = syntax_children(node)
    ch === nothing && return pos + syntax_span(node)
    cpos = pos
    for c in ch
        if syntax_is_trivia(c)
            kind(c) == COMMENT_KIND && push!(out, (cpos, c))
            cpos += syntax_span(c)
            continue
        end
        cpos = _walk_collect_comment_trivia!(out, c, cpos)
    end
    return cpos
end

function _collect_comment_trivia(tree::SyntaxTree, _source::AbstractString)
    out = Tuple{Int, SyntaxTree}[]
    _walk_collect_comment_trivia!(out, tree, 1)
    return out
end

function _comment_body(text::AbstractString)
    t = strip(String(text))
    startswith(t, "#=") && return strip(t[3:(end - 2)])
    startswith(t, "#") || return ""
    return strip(t[2:end])
end

"""`(line_no, body)` for each standalone `#` line comment from parse-tree trivia only."""
function comment_standalone_hash_lines(tree::SyntaxTree, source::AbstractString)
    source = normalize_source(source)
    out = Dict{Int, String}()
    for (pos, node) in _collect_comment_trivia(tree, source)
        text = _comment_token_text(node, source, pos)
        startswith(strip(text), "#=") && continue
        startswith(strip(text), "#") || continue
        _prefix_before_byte_is_blank(source, pos) || continue
        line_no = line_number_at_byte(source, pos)
        body = _comment_body(text)
        isempty(body) && continue
        out[line_no] = body
    end
    return out
end

"""`(line_no, message)` for trailing inline expects (code with end-of-line comment trivia) from the parse tree."""
function comment_trailing_inline_expects(tree::SyntaxTree, source::AbstractString)
    source = normalize_source(source)
    diags = Vector{Tuple{Int, String}}()
    for (pos, node) in _collect_comment_trivia(tree, source)
        text = _comment_token_text(node, source, pos)
        startswith(strip(text), "#=") && continue
        occursin("# " * "agentrulelint-expect:", text) || continue
        _prefix_before_byte_is_blank(source, pos) && continue
        line_no = line_number_at_byte(source, pos)
        push!(diags, (line_no, "trailing inline expect"))
    end
    return diags
end

"""`(line_no, message)` for block comments that contain an expect marker (tree trivia only)."""
function comment_block_expect_violations(tree::SyntaxTree, source::AbstractString)
    source = normalize_source(source)
    errs = Tuple{Int, String}[]
    for (pos, node) in _collect_comment_trivia(tree, source)
        text = _comment_token_text(node, source, pos)
        startswith(strip(text), "#=") || continue
        inner = _comment_body(text)
        occursin("agentrulelint" * "-expect:", inner) || continue
        line_no = line_number_at_byte(source, pos)
        push!(errs, (line_no, "block comment expect forbidden"))
    end
    return errs
end

"""Lines where the only non-whitespace token is a `Comment` (text fallback; unparsed Julia or non-.jl)."""
function standalone_comment_lines(source::AbstractString)
    source = normalize_source(source)
    out = Dict{Int, String}()
    line_no = 1
    start = 1
    while start <= ncodeunits(source)
        nl = findnext('\n', source, start)
        line_text =
            nl === nothing ? source[start:end] : source[start:prevind(source, nl)]
        tokens = JuliaSyntax.tokenize(line_text; operators_as_identifiers = false)
        nontriv = JuliaSyntax.Token[]
        for t in tokens
            k = JuliaSyntax.kind(t)
            whitespace_kind(k) && continue
            push!(nontriv, t)
        end
        if length(nontriv) == 1 && JuliaSyntax.kind(nontriv[1]) == COMMENT_KIND
            raw = JuliaSyntax.untokenize(nontriv[1], line_text)
            text = raw isa AbstractString ? String(raw) : String(Vector{UInt8}(raw))
            body = strip(text[2:end])
            out[line_no] = body
        end
        nl === nothing && break
        line_no += 1
        start = nl + 1
    end
    return out
end
