using JSON: JSON

function format_json(result::CheckResult)
    lines = String[]
    push!(lines, JSON.json(HeaderRecord(result)))
    for d in sort(result.violations; by = diag_sort_key)
        push!(lines, JSON.json(DiagnosticRecord(d)))
    end
    push!(lines, JSON.json(SummaryRecord(result)))
    return join(lines, '\n') * '\n'
end

function _run_log_header_object(result::CheckResult, meta::RunLogMetadata)
    hdr = JSON.parse(JSON.json(HeaderRecord(result)); dicttype = Dict{String, Any})
    hdr["invocation_argv"] = meta.invocation_argv
    meta.diff_base_ref === nothing || (hdr["diff_base_ref"] = meta.diff_base_ref)
    meta.diff_base_sha === nothing || (hdr["diff_base_sha"] = meta.diff_base_sha)
    hdr["head_sha"] = meta.head_sha
    hdr["started_at"] = meta.started_at
    hdr["worktree_dirty"] = meta.worktree_dirty
    meta.error_class === nothing || (hdr["error_class"] = meta.error_class)
    return hdr
end

function format_run_log_json(result::CheckResult, meta::RunLogMetadata)
    lines = String[]
    push!(lines, JSON.json(_run_log_header_object(result, meta)))
    for d in sort(result.violations; by = diag_sort_key)
        push!(lines, JSON.json(DiagnosticRecord(d)))
    end
    push!(lines, JSON.json(SummaryRecord(result)))
    return join(lines, '\n') * '\n'
end
