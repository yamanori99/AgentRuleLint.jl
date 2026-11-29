using JSON: JSON

function _json_diagnostic_line(d::Violation, approval_by_review::Bool)
    base = JSON.json(DiagnosticRecord(d))
    approval_by_review || return base
    obj = JSON.parse(base; dicttype = Dict{String, Any})
    obj["disposition"] = wire_name(d.disposition)
    return JSON.json(obj)
end

function format_json(result::CheckResult)
    lines = String[]
    push!(lines, JSON.json(HeaderRecord(result)))
    abr = result.approval_by_review
    for d in sort(result.violations; by = diag_sort_key)
        push!(lines, _json_diagnostic_line(d, abr))
    end
    push!(lines, JSON.json(SummaryRecord(result)))
    return join(lines, '\n') * '\n'
end
