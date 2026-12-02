const HUMAN_LOCATION_CAP_TOTAL = 200

const _HUMAN_DISPOSITION_ORDER = (
    FindingDisposition.MUST_FIX,
    FindingDisposition.NEEDS_HUMAN_APPROVAL,
    FindingDisposition.ACCEPTED_BY_CEILING,
    FindingDisposition.INFORMATION,
)

struct HumanRuleGroup
    rule_id::String
    title::String
    fix::String
    findings::Vector{Violation}
end

struct HumanDispositionSection
    disposition::FindingDisposition.T
    rule_groups::Vector{HumanRuleGroup}
end

function _human_disposition_sort_key(d::Violation)
    return (d.path, d.span.start_line, d.span.start_col, d.span.end_line, d.span.end_col)
end

function _human_rule_group_key(rule_id::String, fix::String)
    return (rule_id, fix)
end

"""Built-in rule one-line title for human group headers; project rules use `rule_id`."""
function human_rule_title(rule_id::String)
    def = get(RULE_DEFS_BY_ID, rule_id, nothing)
    def === nothing && return rule_id
    return isempty(def.title) ? rule_id : def.title
end

"""Per-finding detail for human layout (not parsed from `message`)."""
function human_finding_detail(d::Violation, title::AbstractString)
    d.rule_id == PROTECTED_PATHS_RULE && return ""
    msg = strip(d.message)
    isempty(msg) && return ""
    msg == title && return ""
    return msg
end

"""Group active violations by disposition, then by (rule_id, fix). Policy-free."""
function group_human_findings(violations::Vector{Violation})::Vector{HumanDispositionSection}
    by_disp = Dict{FindingDisposition.T, Vector{Violation}}()
    for d in violations
        bucket = get!(by_disp, d.disposition, Violation[])
        push!(bucket, d)
    end
    out = HumanDispositionSection[]
    for disp in _HUMAN_DISPOSITION_ORDER
        vs = get(by_disp, disp, nothing)
        vs === nothing && continue
        isempty(vs) && continue
        by_rule_fix = Dict{Tuple{String, String}, Vector{Violation}}()
        for d in vs
            key = _human_rule_group_key(d.rule_id, d.fix)
            push!(get!(by_rule_fix, key, Violation[]), d)
        end
        groups = HumanRuleGroup[]
        for ((rule_id, fix), ds) in by_rule_fix
            sort!(ds; by = _human_disposition_sort_key)
            push!(groups, HumanRuleGroup(rule_id, human_rule_title(rule_id), fix, ds))
        end
        sort!(groups; by = g -> (-length(g.findings), g.rule_id, g.fix))
        push!(out, HumanDispositionSection(disp, groups))
    end
    return out
end

function human_disposition_title(disp::FindingDisposition.T)
    disp == FindingDisposition.MUST_FIX && return "Must fix:"
    disp == FindingDisposition.NEEDS_HUMAN_APPROVAL && return "Needs approval:"
    disp == FindingDisposition.ACCEPTED_BY_CEILING && return "Accepted by ceilings:"
    disp == FindingDisposition.INFORMATION && return "Information:"
    throw(InternalError("internal: unknown disposition $disp"))
end

function human_accepted_ceiling_hint(vs::Vector{Violation}, ceilings::CeilingEntry)
    counts = Dict{Tuple{String, String}, Int}()
    for d in vs
        d.disposition == FindingDisposition.ACCEPTED_BY_CEILING || continue
        key = (d.rule_id, d.path)
        counts[key] = get(counts, key, 0) + 1
    end
    parts = String[]
    for ((rid, path), actual) in sort(collect(counts); by = x -> (x[1][1], x[1][2]))
        ceiling = get(get(ceilings.violations, rid, Dict{String, Int}()), path, 0)
        push!(parts, "$rid at $path: $actual/$ceiling")
    end
    base =
        "within recorded per-file violation counts; run ratchet --write after fixes to lower ceilings"
    isempty(parts) && return base
    return base * " (" * join(parts, "; ") * ")"
end

function human_disposition_hint(disp::FindingDisposition.T)
    disp == FindingDisposition.MUST_FIX &&
        return "fix the code; do not suppress the finding or weaken the test"
    disp == FindingDisposition.NEEDS_HUMAN_APPROVAL &&
        return "ask the owner; do not edit these files to clear the finding"
    disp == FindingDisposition.ACCEPTED_BY_CEILING &&
        return "at or below recorded ceilings; not a merge blocker until counts rise"
    disp == FindingDisposition.INFORMATION && return "context only; no action required"
    throw(InternalError("internal: unknown disposition $disp"))
end

function _human_rule_counts(vs::Vector{Violation})
    counts = Dict{String, Int}()
    for d in vs
        counts[d.rule_id] = get(counts, d.rule_id, 0) + 1
    end
    return sort(collect(counts); by = first)
end

function _human_rule_breakdown(pairs::Vector{Pair{String, Int}})
    return join(["$(rid) $n" for (rid, n) in pairs], ", ")
end

function _human_verdict_counts(result::CheckResult, violations::Vector{Violation})
    fix_vs = Violation[]
    ask_vs = Violation[]
    accept_vs = Violation[]
    info_vs = Violation[]
    for d in violations
        d.disposition == FindingDisposition.MUST_FIX && push!(fix_vs, d)
        d.disposition == FindingDisposition.NEEDS_HUMAN_APPROVAL && push!(ask_vs, d)
        d.disposition == FindingDisposition.ACCEPTED_BY_CEILING && push!(accept_vs, d)
        d.disposition == FindingDisposition.INFORMATION && push!(info_vs, d)
    end
    if result.approval_by_review
        ask_all = needs_approval_active_violations(result.violations)
        ask_vs = ask_all
    end
    parts = String[]
    !isempty(fix_vs) &&
        push!(parts, "fix $(length(fix_vs)) ($(_human_rule_breakdown(_human_rule_counts(fix_vs))))")
    !isempty(ask_vs) &&
        push!(parts, "ask $(length(ask_vs)) ($(_human_rule_breakdown(_human_rule_counts(ask_vs))))")
    !isempty(accept_vs) &&
        push!(
        parts,
        "accepted $(length(accept_vs)) ($(_human_rule_breakdown(_human_rule_counts(accept_vs))))",
    )
    !isempty(info_vs) &&
        push!(parts, "info $(length(info_vs)) ($(_human_rule_breakdown(_human_rule_counts(info_vs))))")
    return isempty(parts) ? "no findings" : join(parts, ", ")
end

function human_verdict_line(result::CheckResult, violations::Vector{Violation})
    status = result.exit_code == 0 ? "PASSED" : "FAILED"
    ask_vs = result.approval_by_review ?
        needs_approval_active_violations(result.violations) :
        Violation[
            d for d in violations if d.disposition == FindingDisposition.NEEDS_HUMAN_APPROVAL
        ]
    cli_threshold = result.exit_severity_source == SeveritySource.CLI &&
        result.exit_severity != result.baseline_exit_severity
    if isempty(violations) && isempty(ask_vs) && result.below_threshold_count == 0 && !cli_threshold
        return "$status (exit $(result.exit_code)): no findings"
    end
    counts = _human_verdict_counts(result, violations)
    line = "$status (exit $(result.exit_code)): $counts."
    !isempty(ask_vs) &&
        (line = line * " Do not edit protected files to clear them.")
    if result.exit_severity_source == SeveritySource.CLI &&
            result.exit_severity != result.baseline_exit_severity
        baseline_word =
            result.baseline_exit_severity_source == SeveritySource.DEFAULT ? "default" : "config"
        line = line * " threshold $(wire_name(result.exit_severity)) from --exit-severity, $(baseline_word) $(wire_name(result.baseline_exit_severity))."
    end
    below = _below_threshold_phrase(result)
    !isempty(below) && (line = line * " $(below).")
    return line
end

function human_explain_line(sections::Vector{HumanDispositionSection})
    for sec in sections
        isempty(sec.rule_groups) && continue
        rid = sec.rule_groups[1].rule_id
        return "Explain one finding: agentrulelint explain $rid"
    end
    return "Explain one finding: agentrulelint explain expect-audit"
end

function _protected_stats_suffix(message::AbstractString)
    m = match(r"\(\+(\d+) -(\d+)\)", message)
    m === nothing && return ""
    return " (+$(m.captures[1]) -$(m.captures[2]))"
end

function _protected_more_hunks_suffix(message::AbstractString)
    m = match(r", \+(\d+) more", message)
    m === nothing && return ""
    n = m.captures[1]
    return "($n more hunks)"
end
