const HUMAN_LEVEL_RED = (Level.FORBID, Level.DENY)
const HUMAN_LEVEL_YELLOW = (Level.WARN,)

function active_violations(vs::Vector{Violation})
    out = Violation[]
    for d in vs
        is_violation_hit(d) || continue
        push!(out, d)
    end
    return out
end

function diag_sort_key(d::Violation)
    return (d.path, d.span, d.rule_id, d.message, d.fingerprint)
end

function violations_by_rule(vs::Vector{Violation})
    by = Dict{String, Vector{Violation}}()
    for d in vs
        push!(get!(by, d.rule_id, Violation[]), d)
    end
    for ds in values(by)
        sort!(ds; by = diag_sort_key)
    end
    return sort(collect(by); by = first)
end

function rule_violation_total(ceilings::CeilingEntry, rule_id::String)
    bucket = get(ceilings.violations, rule_id, nothing)
    bucket === nothing && return 0
    return sum(values(bucket))
end

function format_span_loc(d::Violation)
    sl = d.span
    path = escape_human_output_text(d.path)
    return "$(path):$(sl.start_line):$(sl.start_col)-$(sl.end_line):$(sl.end_col)"
end

function format_human_loc(d::Violation)
    path = escape_human_output_text(d.path)
    violation_is_file_level(d) && return path
    (d.span == Span(1, 1, 1, 1) && d.anchor_line == 1) && return path
    sl = d.span
    return "$(path):$(sl.start_line):$(sl.start_col)"
end

function source_line_at(root::AbstractString, d::Violation)
    path = joinpath(root, d.path)
    !isfile(path) && return ""
    source = normalize_source(read(path, String))
    lines = split(source, '\n')
    d.anchor_line > length(lines) && return ""
    return String(lines[d.anchor_line])
end

function underline_for_span(line::AbstractString, span::Span; marker::Char = '^')
    isempty(line) && return ""
    n = length(line)
    sc = clamp(span.start_col, 1, max(n, 1))
    ec = clamp(span.end_col, sc, max(n, 1))
    widths, _ = _human_line_metrics(line)
    buf = IOBuffer()
    for col in 1:n
        cw = col <= length(widths) ? widths[col] : 1
        for _ in 1:cw
            if col < sc
                write(buf, ' ')
            elseif col <= ec
                write(buf, marker)
            end
        end
    end
    return String(take!(buf))
end

function human_console_level(level::Level.T)
    return level in HUMAN_LEVEL_YELLOW ? "Warning" : "Error"
end

function human_violation_phrase(n::Int)
    return n == 1 ? "1 violation" : "$n violations"
end

function human_ceiling_display(ceilings::CeilingEntry, rule_id::String)
    total = rule_violation_total(ceilings, rule_id)
    return string(total)
end

function format_config_notice_line(notice::AbstractString)
    notice = strip(String(notice))
    isempty(notice) && return ""
    return notice
end

function human_policy_banner(result::CheckResult, version::AbstractString)
    cs = result.config_source
    base = if cs.kind == ConfigSourceKind.GIT_REF && !isempty(cs.ref)
        sha = isempty(cs.sha) ? "?" : cs.sha
        "policy bundle base: $(cs.ref) @ $sha"
    elseif cs.kind == ConfigSourceKind.PATH && !isempty(cs.path)
        "policy bundle base: $(cs.path)"
    elseif cs.kind == ConfigSourceKind.BUILTIN
        "policy bundle base: builtin"
    else
        "policy bundle base: $(wire_name(cs.kind))"
    end
    git_s = if isempty(result.git_executable)
        ""
    else
        ", git: $(result.git_executable) @ $(result.git_version)"
    end
    files_s = if result.files_tracked_checked === nothing || result.files_untracked_checked === nothing
        ""
    else
        ", files: $(result.files_tracked_checked) tracked, $(result.files_untracked_checked) untracked, $(result.files_skipped_not_in_worktree) skipped (not in worktree)"
    end
    return "AgentRuleLint v$version ($base, pos: utf8-line-col$git_s$files_s)"
end

function _below_threshold_phrase(result::CheckResult)
    n = result.below_threshold_count
    n <= 0 && return ""
    word = n == 1 ? "finding" : "findings"
    result.below_threshold_mixed && return "$n $word below threshold"
    lvl = result.below_threshold_level
    lvl === nothing && return ""
    return "$n $(wire_name(lvl)) $word below threshold"
end

"""Parenthetical verdict clause from `CheckResult` fields only (never policy)."""
function verdict_exit_paren(result::CheckResult)
    parts = String["exit $(result.exit_code)"]
    if result.exit_severity_source == SeveritySource.CLI && result.exit_severity != result.baseline_exit_severity
        baseline_word = result.baseline_exit_severity_source == SeveritySource.DEFAULT ? "default" : "config"
        push!(
            parts,
            "threshold $(wire_name(result.exit_severity)) from --exit-severity, $(baseline_word) $(wire_name(result.baseline_exit_severity))",
        )
    end
    below = _below_threshold_phrase(result)
    !isempty(below) && push!(parts, below)
    return "(" * join(parts, "; ") * ")"
end


function human_rule_footer(rule_id::String, origin::Origin.T, config_path::AbstractString)
    if origin == Origin.AGENTRULELINT
        return "└ @ AgentRuleLint (run `agentrulelint explain $rule_id` for details)"
    elseif origin == Origin.PROJECT
        cfg = isempty(config_path) ? CONFIG_FILENAME : config_path
        return "└ @ Project $cfg ([[project_rules]])"
    elseif origin == Origin.PRESET
        return "└ @ $(origin_label(origin)) (run `agentrulelint explain $rule_id` for details)"
    else
        throw(InternalError("internal: unknown origin $origin"))
    end
end

const HUMAN_CODE_PREFIX = "│     > "
const HUMAN_UNDERLINE_PREFIX = "│       "

function human_codeblock_body_budget(output_width::Int)
    return max(output_width - visible_textwidth(HUMAN_CODE_PREFIX), 1)
end

function _human_truncate_code(body::AbstractString, prefix::AbstractString, width::Int)
    budget = width - visible_textwidth(prefix)
    budget < 1 && return string(prefix, ELLIPSIS_CHAR)
    return string(prefix, _truncate_chars(body, budget, with_ellipsis = true))
end

function println_human_code_gutter(buf::IO, width::Int, root::AbstractString, d::Violation)
    width < 1 && error("internal: invalid human output width")
    span = d.span
    budget = human_codeblock_body_budget(width)
    if span.start_line == span.end_line
        line = source_line_at(root, d)
        isempty(line) && return nothing
        cols = _human_cols_on_line(span, span.start_line, length(line))
        cols === nothing && return nothing
        sc, ec = cols
        win = human_snippet_window(line, sc, ec, budget)
        println(buf, string(HUMAN_CODE_PREFIX, escape_human_output_text(win.excerpt)))
        !isempty(win.underline) && println(buf, string(HUMAN_UNDERLINE_PREFIX, win.underline))
        return nothing
    end
    start_line = source_line_number_at(root, d.path, span.start_line)
    end_line = source_line_number_at(root, d.path, span.end_line)
    if !isempty(start_line)
        sc, ec = _human_cols_on_line(span, span.start_line, length(start_line))::Tuple{Int, Int}
        win = human_snippet_window(start_line, sc, ec, budget; multiline_continues = true)
        println(buf, string(HUMAN_CODE_PREFIX, escape_human_output_text(win.excerpt)))
        !isempty(win.underline) && println(buf, string(HUMAN_UNDERLINE_PREFIX, win.underline))
    end
    span.end_line > span.start_line && println(buf, HUMAN_MULTILINE_CONNECTOR)
    if !isempty(end_line) && span.end_line > span.start_line
        sc, ec = _human_cols_on_line(span, span.end_line, length(end_line))::Tuple{Int, Int}
        win = human_snippet_window(end_line, sc, ec, budget)
        println(buf, string(HUMAN_CODE_PREFIX, escape_human_output_text(win.excerpt)))
        !isempty(win.underline) && println(buf, string(HUMAN_UNDERLINE_PREFIX, win.underline))
    end
    return nothing
end

function human_summary_by_origin(groups)
    counts = Dict{String, Int}()
    for (_, ds) in groups
        label = origin_label(ds[1].origin)
        counts[label] = get(counts, label, 0) + 1
    end
    parts = String[]
    for (label, n) in sort(collect(counts); by = first)
        push!(parts, "$n $label")
    end
    return join(parts, ", ")
end

function color_enabled(io::IO)
    return get(io, :color, false)
end

function resolve_cli_color(io::IO, color_mode::Symbol; respect_no_color::Bool = false)
    (color_mode == :never || respect_no_color) && return IOContext(io, :color => false)
    color_mode == :always && return IOContext(io, :color => true)
    color_mode == :auto || throw(InternalError("internal: unknown color mode $color_mode"))
    return IOContext(io, :color => io isa Base.TTY)
end

function parse_cli_color(raw::AbstractString)
    s = lowercase(strip(String(raw)))
    s == "auto" && return :auto
    s == "always" && return :always
    s == "never" && return :never
    throw(ArgumentError("unknown --color value '$raw' (expected auto|always|never)"))
end

function emit_plain_or_styled(io::IO, plain::AbstractString; color = nothing, bold = false)
    color_enabled(io) || return plain
    color === nothing && !bold && return plain
    buf = IOBuffer()
    ioctx = IOContext(buf, :color => true)
    if color === nothing
        printstyled(ioctx, plain; bold = bold)
    else
        printstyled(ioctx, plain; color = color, bold = bold)
    end
    return String(take!(buf))
end

function config_source_base_label(cs::ConfigSource)
    cs.kind == ConfigSourceKind.GIT_REF && !isempty(cs.ref) && return cs.ref
    cs.kind == ConfigSourceKind.PATH && !isempty(cs.path) && return cs.path
    return wire_name(cs.kind)
end

function rebuild_violation(
        d::Violation;
        fix::String = d.fix,
        diff_preview::String = d.diff_preview,
    )
    return Violation(
        d.rule_id,
        d.origin,
        d.level,
        d.path,
        d.span,
        d.anchor_line,
        d.fingerprint,
        d.expect_status,
        d.suppressed,
        d.message,
        d.intent,
        d.do_not,
        d.disposition;
        fix = fix,
        diff_preview = diff_preview,
    )
end

function attach_rule_fix!(diags::Vector{Violation}, policy::PolicyBundle)
    for (i, d) in enumerate(diags)
        !isempty(d.fix) && continue
        rule = get(policy.rules, d.rule_id, nothing)
        rule === nothing && continue
        fix = if d.rule_id == SILENT_CATCH_ID
            _silent_catch_fix_for_path(d.path, rule)
        else
            rule.fix
        end
        isempty(fix) && continue
        diags[i] = rebuild_violation(d; fix = fix)
    end
    return nothing
end

function snippet_for_violation(root::AbstractString, d::Violation)
    path = joinpath(root, d.path)
    !isfile(path) && return ""
    source = normalize_source(read(path, String))
    lines = split(source, '\n')
    d.anchor_line > length(lines) && return ""
    line = String(lines[d.anchor_line])
    return strip(slice_line_codepoint_cols(line, d.span.start_col, d.span.end_col))
end
