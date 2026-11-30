const HUMAN_DISPOSITION_HINT_INDENT = "  "
const HUMAN_RULE_INDENT = "  "
const HUMAN_FINDING_INDENT = "        "
const HUMAN_DIFF_INDENT = "          "

function _human_heading_styled(io::IO, plain::AbstractString)
    color_enabled(io) || return plain
    return emit_plain_or_styled(io, plain; bold = true)
end

function _human_print_line!(buf::IO, width::Int, line::AbstractString)
    visible_textwidth(line) <= width && (println(buf, line); return nothing)
    println(buf, _truncate_chars(line, width, with_ellipsis = true))
    return nothing
end

function _human_print_wrapped!(
        buf::IO,
        width::Int,
        margin::AbstractString,
        label::AbstractString,
        body::AbstractString,
    )
    for ln in wrap_labeled_prose(margin, label, body, width)
        _human_print_line!(buf, width, ln)
    end
    return nothing
end

function _human_print_protected_diff!(buf::IO, preview::AbstractString, width::Int)
    for ln in split(String(preview), '\n'; keepempty = false)
        _human_print_line!(buf, width, HUMAN_DIFF_INDENT * ln)
    end
    return nothing
end

function _human_protected_loc_line(d::Violation)
    loc = format_human_loc(d)
    stats = _protected_stats_suffix(d.message)
    return HUMAN_FINDING_INDENT * loc * stats
end

function _human_finding_line(
        root::AbstractString,
        d::Violation,
        detail_first::AbstractString,
        width::Int,
    )
    loc = format_human_loc(d)
    loc_part = HUMAN_FINDING_INDENT * loc
    body = isempty(detail_first) ? loc_part : loc_part * " " * detail_first
    snip = snippet_for_violation(root, d)
    isempty(snip) && return body
    line = body * " `$snip`"
    visible_textwidth(line) <= width && return line
    budget = width - visible_textwidth(body) - 2
    budget < 1 && return _truncate_chars(body, width, with_ellipsis = true)
    return body * " `" * _truncate_chars(snip, budget, with_ellipsis = true) * "`"
end

function _human_print_rule_group_header!(buf::IO, width::Int, rg::HumanRuleGroup)
    count = length(rg.findings)
    title_lines = split(rg.title, '\n'; keepempty = false)
    lead = isempty(title_lines) ? rg.rule_id : first(title_lines)
    head = HUMAN_RULE_INDENT * "$(rg.rule_id) ($count): $(lead)"
    _human_print_line!(buf, width, head)
    for ln in title_lines[2:end]
        _human_print_line!(buf, width, HUMAN_RULE_INDENT * ln)
    end
    return nothing
end

function _human_print_finding!(
        buf::IO,
        root::AbstractString,
        d::Violation,
        detail::AbstractString,
        width::Int,
    )
    detail_lines = split(String(detail), '\n'; keepempty = false)
    if isempty(detail_lines)
        _human_print_line!(buf, width, _human_finding_line(root, d, "", width))
        return nothing
    end
    _human_print_line!(buf, width, _human_finding_line(root, d, detail_lines[1], width))
    for ln in detail_lines[2:end]
        _human_print_line!(buf, width, HUMAN_FINDING_INDENT * ln)
    end
    return nothing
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
        ver = something(_agentrulelint_version, string(AGENTRULELINT_VERSION))
        banner = human_policy_banner(result, ver)
        notice = format_config_notice_line(result.config_notice)
        println(buf, banner)
        !isempty(notice) && _human_print_line!(buf, width, notice)
        println(buf, human_verdict_line(result, violations))
        return String(take!(buf))
    end
    sections = group_human_findings(violations)
    locations_shown = 0
    location_cap_hit = false

    for sec in sections
        title = _human_heading_styled(io, human_disposition_title(sec.disposition))
        _human_print_line!(buf, width, title)
        hint = "($(human_disposition_hint(sec.disposition)))"
        _human_print_line!(buf, width, HUMAN_DISPOSITION_HINT_INDENT * hint)
        println(buf)

        for rg in sec.rule_groups
            _human_print_rule_group_header!(buf, width, rg)
            if !isempty(rg.fix)
                _human_print_wrapped!(buf, width, HUMAN_RULE_INDENT, "fix: ", rg.fix)
            end
            protected_diff_shown = false
            for d in rg.findings
                locations_shown >= HUMAN_LOCATION_CAP_TOTAL && (location_cap_hit = true; break)
                locations_shown += 1
                detail = human_finding_detail(d, rg.title)
                is_prot = d.rule_id == PROTECTED_PATHS_RULE
                show_diff = is_prot && !protected_diff_shown && !isempty(d.diff_preview)
                show_diff && (protected_diff_shown = true)
                if show_diff
                    _human_print_line!(buf, width, _human_protected_loc_line(d))
                    _human_print_protected_diff!(buf, d.diff_preview, width)
                    if d.disposition == FindingDisposition.NEEDS_HUMAN_APPROVAL
                        snip = snippet_for_violation(root, d)
                        if !isempty(snip)
                            line = HUMAN_FINDING_INDENT * "`" * snip * "`"
                            _human_print_line!(buf, width, line)
                        end
                    end
                elseif is_prot
                    if d.disposition == FindingDisposition.NEEDS_HUMAN_APPROVAL
                        _human_print_finding!(buf, root, d, detail, width)
                    else
                        _human_print_line!(buf, width, _human_protected_loc_line(d))
                    end
                else
                    _human_print_finding!(buf, root, d, detail, width)
                end
            end
            location_cap_hit && break
        end
        location_cap_hit && break
        println(buf)
    end

    if location_cap_hit
        omitted = length(violations) - locations_shown
        omitted > 0 &&
            println(buf, "... ($omitted finding locations omitted; display cap $(HUMAN_LOCATION_CAP_TOTAL))")
    end

    ver = something(_agentrulelint_version, string(AGENTRULELINT_VERSION))
    banner = human_policy_banner(result, ver)
    notice = format_config_notice_line(result.config_notice)
    println(buf, banner)
    !isempty(notice) && _human_print_line!(buf, width, notice)
    println(buf, human_explain_line(sections))
    println(buf, human_verdict_line(result, violations))
    return String(take!(buf))
end
