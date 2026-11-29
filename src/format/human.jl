function _human_heading_styled(io::IO, plain::AbstractString)
    color_enabled(io) || return plain
    return emit_plain_or_styled(io, plain; bold = true)
end

function _human_excerpt_line(root::AbstractString, d::Violation, width::Int)
    loc = format_span_loc(d)
    (d.span == Span(1, 1, 1, 1) && d.anchor_line == 1) && (loc = d.path)
    snip = snippet_for_violation(root, d)
    line = isempty(snip) ? loc : "$loc `$(snip)`"
    visible_textwidth(line) <= width && return line
    return _truncate_chars(line, width, with_ellipsis = true)
end

function _human_print_protected_diff!(buf::IO, preview::AbstractString, width::Int)
    for ln in split(String(preview), '\n'; keepempty = false)
        visible_textwidth(ln) <= width && (println(buf, ln); continue)
        println(buf, _truncate_chars(ln, width, with_ellipsis = true))
    end
    return nothing
end

function _human_protected_loc_line(d::Violation, include_diff::Bool, width::Int)
    loc = format_span_loc(d)
    (d.span == Span(1, 1, 1, 1) && d.anchor_line == 1) && (loc = d.path)
    stats = _protected_stats_suffix(d.message)
    line = include_diff ? loc : loc * stats
    visible_textwidth(line) <= width && return line
    return _truncate_chars(line, width, with_ellipsis = true)
end

function format_human(
        result::CheckResult;
        root::AbstractString = pwd(),
        io::IO = stdout,
        output_width::Union{Nothing, Int} = nothing,
        _agentrulelint_version::Union{Nothing, AbstractString} = nothing,
    )
    width = resolve_human_output_width(io; output_width = output_width)
    buf = IOBuffer()
    violations = active_violations(result.violations)
    if isempty(violations)
        println(buf, human_verdict_line(result, violations))
        return String(take!(buf))
    end
    sections = group_human_findings(violations)
    locations_shown = 0
    location_cap_hit = false

    for sec in sections
        heading = _human_heading_styled(io, human_disposition_heading(sec.disposition))
        println(buf, heading)
        for rg in sec.rule_groups
            count = length(rg.findings)
            head = "$(rg.rule_id) ($count): $(rg.message)"
            if visible_textwidth(head) <= width
                println(buf, head)
            else
                println(buf, _truncate_chars(head, width, with_ellipsis = true))
            end
            if !isempty(rg.fix)
                fix_ln = "fix: $(rg.fix)"
                if visible_textwidth(fix_ln) <= width
                    println(buf, fix_ln)
                else
                    for ln in wrap_prose_lines("", "", fix_ln, width)
                        println(buf, ln)
                    end
                end
            end
            protected_diff_shown = false
            for (i, d) in enumerate(rg.findings)
                locations_shown >= HUMAN_LOCATION_CAP_TOTAL && (location_cap_hit = true; break)
                locations_shown += 1
                is_prot = d.rule_id == PROTECTED_PATHS_RULE
                show_diff = is_prot && !protected_diff_shown && !isempty(d.diff_preview)
                show_diff && (protected_diff_shown = true)
                if show_diff
                    println(buf, _human_protected_loc_line(d, true, width))
                    _human_print_protected_diff!(buf, d.diff_preview, width)
                elseif is_prot
                    println(buf, _human_protected_loc_line(d, false, width))
                else
                    loc = format_span_loc(d)
                    (d.span == Span(1, 1, 1, 1) && d.anchor_line == 1) && (loc = d.path)
                    line = loc
                    if i <= HUMAN_EXCERPT_CAP
                        snip = snippet_for_violation(root, d)
                        !isempty(snip) && (line = "$loc `$snip`")
                    end
                    if visible_textwidth(line) > width
                        line = _truncate_chars(line, width, with_ellipsis = true)
                    end
                    println(buf, line)
                end
            end
            location_cap_hit && break
        end
        location_cap_hit && break
        println(buf)
    end

    if location_cap_hit
        omitted = length(violations) - locations_shown
        omitted > 0 && println(buf, "... ($omitted finding locations omitted; display cap $(HUMAN_LOCATION_CAP_TOTAL))")
    end

    println(buf, human_explain_line(sections))
    verdict = human_verdict_line(result, violations)
    if result.approval_by_review && any(
            d -> d.disposition == FindingDisposition.NEEDS_HUMAN_APPROVAL,
            violations,
        )
        verdict = verdict * " Approval-required findings are excluded from exit until reviewed."
    end
    println(buf, verdict)
    return String(take!(buf))
end