# Human code gutter: span-centred excerpts and carets (rustc / annotate-snippets style).

const HUMAN_GUTTER_ELLIPSIS = "..."
const HUMAN_TAB_WIDTH = 4
const HUMAN_UNDERLINE_PRIMARY = '^'
const HUMAN_UNDERLINE_CONT = '_'
const HUMAN_MULTILINE_CONNECTOR = "│     |"

struct HumanSnippetWindow
    excerpt::String
    underline::String
end

function _human_char_display_width(ch::Char, disp_before::Int)
    ch == '\t' || return Base.Unicode.textwidth(ch)
    return HUMAN_TAB_WIDTH - (disp_before % HUMAN_TAB_WIDTH)
end

function _human_line_metrics(line::AbstractString)
    isempty(line) && return (Int[], 0)
    widths = Int[]
    disp = 0
    for i in eachindex(line)
        w = _human_char_display_width(line[i], disp)
        push!(widths, w)
        disp += w
    end
    return (widths, disp)
end

function _human_prefix_display_width(widths::Vector{Int}, cp::Int)
    cp <= 0 && return 0
    cp > length(widths) && return sum(widths)
    return sum(@view widths[1:cp])
end

function _human_span_display_range(widths::Vector{Int}, sc::Int, ec::Int)
    n = length(widths)
    sc = clamp(sc, 1, max(n, 1))
    ec = clamp(ec, sc, max(n, 1))
    return (
        _human_prefix_display_width(widths, sc - 1),
        _human_prefix_display_width(widths, ec),
    )
end

function _human_hi_cp_for_disp(widths::Vector{Int}, hi::Int)
    hi_cp = length(widths)
    isempty(widths) && return 0
    acc = 0
    for (i, w) in pairs(widths)
        acc += w
        acc >= hi && return i
    end
    return hi_cp
end

function _human_window_codepoint_bounds(widths::Vector{Int}, lo::Int, hi::Int)
    lo <= 0 && return (1, _human_hi_cp_for_disp(widths, hi))
    lo_cp = length(widths)
    acc = 0
    for (i, w) in pairs(widths)
        if acc + w > lo
            lo_cp = i
            break
        end
        acc += w
    end
    return lo_cp, _human_hi_cp_for_disp(widths, hi)
end

function _human_range_display_width(widths::Vector{Int}, lo_cp::Int, hi_cp::Int)
    lo_cp > hi_cp && return 0
    return sum(@view widths[lo_cp:hi_cp])
end

function _human_slice_budget(budget::Int)
    ellip_w = visible_textwidth(HUMAN_GUTTER_ELLIPSIS)
    slice = budget - 2 * ellip_w
    return slice < 1 ? max(1, budget - ellip_w) : slice
end

function _human_fit_window(widths::Vector{Int}, span_lo::Int, span_hi::Int, budget::Int)
    total = sum(widths)
    total <= budget && return (1, length(widths), false, false)
    slice_budget = _human_slice_budget(budget)
    span_dw = max(1, span_hi - span_lo)
    lead = max(0, (slice_budget - span_dw) ÷ 2)
    ideal_lo = max(0, span_lo - lead)
    ideal_hi = min(total, ideal_lo + slice_budget)
    ideal_lo = max(0, ideal_hi - slice_budget)
    if span_lo < ideal_lo
        ideal_lo = max(0, span_lo)
        ideal_hi = min(total, ideal_lo + slice_budget)
    end
    if span_hi > ideal_hi
        ideal_hi = min(total, span_hi)
        ideal_lo = max(0, ideal_hi - slice_budget)
    end
    lo_cp, hi_cp = _human_window_codepoint_bounds(widths, ideal_lo, ideal_hi)
    while _human_range_display_width(widths, lo_cp, hi_cp) > slice_budget && hi_cp > lo_cp
        hi_cp -= 1
    end
    while _human_range_display_width(widths, lo_cp, hi_cp) > slice_budget && lo_cp < hi_cp
        lo_cp += 1
    end
    return lo_cp, hi_cp, lo_cp > 1, hi_cp < length(widths)
end

"""Inclusive slice by 1-based codepoint columns; safe for UTF-8 (human gutter only)."""
function _human_slice_codepoint_cols(line::AbstractString, start_col::Int, end_col::Int)
    sc = max(1, start_col)
    ec = max(sc, end_col)
    isempty(line) && return ""
    ec = min(ec, length(line))
    i0 = codepoint_col_start_index(line, sc)
    if ec >= length(line)
        return line[i0:end]
    end
    i_after = codepoint_col_start_index(line, ec + 1)
    return line[i0:prevind(line, i_after)]
end

function _human_build_excerpt(line::AbstractString, lo_cp::Int, hi_cp::Int, left_ellipsis::Bool, right_ellipsis::Bool)
    core = _human_slice_codepoint_cols(line, lo_cp, hi_cp)
    return string(
        left_ellipsis ? HUMAN_GUTTER_ELLIPSIS : "",
        core,
        right_ellipsis ? HUMAN_GUTTER_ELLIPSIS : "",
    )
end

function _human_build_underline(
        widths::Vector{Int},
        sc::Int,
        ec::Int,
        lo_cp::Int,
        hi_cp::Int,
        left_ellipsis::Bool,
        right_ellipsis::Bool;
        continues::Bool = false,
    )
    ellip_w = visible_textwidth(HUMAN_GUTTER_ELLIPSIS)
    buf = IOBuffer()
    left_ellipsis && write(buf, ' '^ellip_w)
    for cp in lo_cp:hi_cp
        cw = widths[cp]
        for _ in 1:cw
            if sc <= cp <= ec
                write(buf, HUMAN_UNDERLINE_PRIMARY)
            elseif continues
                write(buf, HUMAN_UNDERLINE_CONT)
            else
                write(buf, ' ')
            end
        end
    end
    right_ellipsis && write(buf, ' '^ellip_w)
    return rstrip(String(take!(buf)), ' ')
end

function human_snippet_window(
        line::AbstractString,
        sc::Int,
        ec::Int,
        budget::Int;
        multiline_continues::Bool = false,
        draw_underline::Bool = true,
    )
    budget < 1 && error("internal: invalid snippet budget")
    widths, total_dw = _human_line_metrics(line)
    n = length(widths)
    sc = clamp(sc, 1, max(n, 1))
    ec = clamp(ec, sc, max(n, 1))
    skip_ul = draw_underline && sc == 1 && ec >= n
    if total_dw <= budget
        ul = skip_ul ? "" :
            _human_build_underline(widths, sc, ec, 1, n, false, false; continues = multiline_continues)
        return HumanSnippetWindow(line, ul)
    end
    span_lo, span_hi = _human_span_display_range(widths, sc, ec)
    lo_cp, hi_cp, le, re = _human_fit_window(widths, span_lo, span_hi, budget)
    excerpt = _human_build_excerpt(line, lo_cp, hi_cp, le, re)
    ul = skip_ul ? "" :
        _human_build_underline(widths, sc, ec, lo_cp, hi_cp, le, re; continues = multiline_continues)
    return HumanSnippetWindow(excerpt, ul)
end

function _human_cols_on_line(span::Span, line_no::Int, line_len::Int)
    span.end_line < line_no || span.start_line > line_no && return nothing
    if span.start_line == span.end_line
        return (span.start_col, min(span.end_col, max(line_len, 1)))
    elseif line_no == span.start_line
        return (span.start_col, max(line_len, 1))
    elseif line_no == span.end_line
        return (1, min(span.end_col, max(line_len, 1)))
    end
    return nothing
end

function source_line_number_at(root::AbstractString, path::AbstractString, line_no::Int)
    p = joinpath(root, path)
    !isfile(p) && return ""
    lines = split(normalize_source(read(p, String)), '\n')
    line_no > length(lines) && return ""
    return String(lines[line_no])
end
