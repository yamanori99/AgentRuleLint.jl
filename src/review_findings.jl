"""Whether `d` counts toward exit when `approval_by_review` defers human-review findings."""
function violation_counts_toward_exit_review(d::Violation, threshold::Level.T, approval_by_review::Bool)
    is_violation_hit(d) || return false
    approval_by_review && d.disposition == FindingDisposition.NEEDS_HUMAN_APPROVAL && return false
    return violation_counts_toward_exit(d, threshold)
end

function check_exit_code_review(diags, threshold::Level.T, approval_by_review::Bool)
    return any(d -> violation_counts_toward_exit_review(d, threshold, approval_by_review), diags) ? 1 : 0
end

function count_must_fix_violation_hits(diags::Vector{Violation})
    n = 0
    for d in diags
        is_violation_hit(d) || continue
        d.disposition == FindingDisposition.MUST_FIX || continue
        n += 1
    end
    return n
end

function must_fix_active_violations(vs::Vector{Violation})
    return filter(d -> d.disposition == FindingDisposition.MUST_FIX, active_violations(vs))
end

function needs_approval_active_violations(vs::Vector{Violation})
    return filter(
        d -> d.disposition == FindingDisposition.NEEDS_HUMAN_APPROVAL,
        active_violations(vs),
    )
end

function findings_for_default_output(vs::Vector{Violation}, approval_by_review::Bool)
    approval_by_review && return must_fix_active_violations(vs)
    return active_violations(vs)
end
