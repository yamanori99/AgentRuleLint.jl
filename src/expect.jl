# uses normalize_source, standalone_comment_lines, span_for_line from SyntaxAdapter scope

const EXPECT_PREFIX = "agentrulelint-expect:"
const AGENTRULELINT_PREFIX = "agentrulelint"

const EXPECT_ACCEPTED_FORM =
    "  accepted form: # agentrulelint-expect: <rule-id> reason=\"<why the finding is expected>\""

const _MALFORMED_EXPECT = (
    status = :malformed,
    rule_ref = "",
    reason = "",
    message = "",
)

function _malformed_expect_message(
        problem::AbstractString;
        rule_ref = nothing,
        reason = nothing,
        rule_ids_hint::Bool = false,
    )
    lines = String["malformed expect comment: $problem", EXPECT_ACCEPTED_FORM]
    if rule_ids_hint
        push!(lines, "  rule ids: agentrulelint explain")
    elseif rule_ref !== nothing && reason !== nothing
        r = String(rule_ref)
        reason_s = String(reason)
        if !isempty(strip(reason_s))
            push!(lines, "  fix: # agentrulelint-expect: $r reason=\"$reason_s\"")
        end
    end
    return join(lines, '\n')
end

function parse_expect_body(body::AbstractString)
    body = strip(body)
    startswith(body, EXPECT_PREFIX) || return nothing
    rest = strip(body[(length(EXPECT_PREFIX) + 1):end])
    isempty(rest) &&
        return (; _MALFORMED_EXPECT..., message = "empty expect")
    m_ok = match(r"^(\S+)\s+reason=\"([^\"]+)\"$", rest)
    if m_ok !== nothing
        rule_cap = m_ok.captures[1]
        reason_cap = m_ok.captures[2]
        if rule_cap !== nothing && reason_cap !== nothing
            reason = String(reason_cap)
            if isempty(strip(reason))
                return (;
                    _MALFORMED_EXPECT..., message = _malformed_expect_message(
                        "reason is empty; say why this finding is expected",
                    ),
                )
            end
            return (
                status = :ok,
                rule_ref = String(rule_cap),
                reason = reason,
                message = "",
            )
        end
    end
    m_empty = match(r"^(\S+)\s+reason=\"(.*)\"\s*$", rest)
    if m_empty !== nothing
        empty_cap = m_empty.captures[2]
        if empty_cap !== nothing && isempty(strip(String(empty_cap)))
            return (;
                _MALFORMED_EXPECT..., message = _malformed_expect_message(
                    "reason is empty; say why this finding is expected",
                ),
            )
        end
    end
    m_trail = match(r"^(\S+)\s+reason=\"([^\"]+)\"\s+(.+)$", rest)
    if m_trail !== nothing
        trail_rule = m_trail.captures[1]
        trail_reason = m_trail.captures[2]
        trail_tail = m_trail.captures[3]
        if trail_rule !== nothing && trail_reason !== nothing && trail_tail !== nothing
            tail = strip(String(trail_tail))
            return (;
                _MALFORMED_EXPECT..., message = _malformed_expect_message(
                    "unexpected text after reason: $tail";
                    rule_ref = trail_rule,
                    reason = trail_reason,
                ),
            )
        end
    end
    startswith(rest, "reason=") &&
        return (;
        _MALFORMED_EXPECT..., message = _malformed_expect_message(
            "no rule id before reason";
            rule_ids_hint = true,
        ),
    )
    rule_match = match(r"^(\S+)", rest)
    rule_ref = rule_match === nothing ? nothing : rule_match.captures[1]
    reason_match = match(r"reason=\"([^\"]*)\"", rest)
    reason = reason_match === nothing ? nothing : reason_match.captures[1]
    if rule_ref !== nothing && reason !== nothing
        reason_s = String(reason)
        if isempty(strip(reason_s))
            return (;
                _MALFORMED_EXPECT..., message = _malformed_expect_message(
                    "reason is empty; say why this finding is expected",
                ),
            )
        end
        return (;
            _MALFORMED_EXPECT..., message = _malformed_expect_message(
                "reason must come right after the rule id, and nothing may follow it";
                rule_ref = rule_ref,
                reason = reason_s,
            ),
        )
    end
    if rule_ref !== nothing
        return (; _MALFORMED_EXPECT..., message = _malformed_expect_message("no reason given"))
    end
    if reason !== nothing
        return (;
            _MALFORMED_EXPECT..., message = _malformed_expect_message(
                "no rule id before reason";
                rule_ids_hint = true,
            ),
        )
    end
    return (; _MALFORMED_EXPECT..., message = _malformed_expect_message("no reason given"))
end

function scan_block_comments(source::AbstractString)
    errs = Tuple{Int, String}[]
    pattern = r"#=([\s\S]*?)=#"
    for m in eachmatch(pattern, source)
        inner = m.captures[1]
        inner === nothing && continue
        occursin("agentrulelint-expect:", inner) || continue
        line = line_number_at_byte(source, m.offset)
        push!(errs, (line, "block comment expect forbidden"))
    end
    return errs
end

function detect_inline_expect_trailing(source::AbstractString)
    diags = Vector{Tuple{Int, String}}()
    for (i, line) in enumerate(split(normalize_source(source), '\n'))
        pos = findfirst("# agentrulelint-expect:", line)
        pos === nothing && continue
        cut = pos isa AbstractRange ? first(pos) : pos
        cut = cut isa Integer ? cut : first(cut)
        code = cut > 1 ? strip(line[1:prevind(line, cut)]) : ""
        !isempty(code) && push!(diags, (i, "trailing inline expect"))
    end
    return diags
end

function _push_malformed!(diags::Vector{Tuple{Int, String}}, seen::Set{Tuple{Int, String}}, line::Int, msg::String)
    key = (line, msg)
    key in seen && return
    push!(seen, key)
    push!(diags, key)
    return
end

function detect_malformed_agentrulelint(source::AbstractString)
    src = normalize_source(source)
    tree = try
        parse_source(src)
    catch err
        err isa SourceError || rethrow()
        return detect_malformed_agentrulelint_text(src)
    end
    return detect_malformed_agentrulelint(src, tree)
end

function detect_malformed_agentrulelint(source::AbstractString, tree::SyntaxTree)
    src = normalize_source(source)
    diags = Vector{Tuple{Int, String}}()
    seen = Set{Tuple{Int, String}}()
    for d in comment_trailing_inline_expects(tree, src)
        d in seen && continue
        push!(seen, d)
        push!(diags, d)
    end
    standalone = comment_standalone_hash_lines(tree, src)
    for (line_no, body) in standalone
        occursin(AGENTRULELINT_PREFIX, body) || continue
        if startswith(body, "agentrulelint-expect:")
            parsed = parse_expect_body(body)
            if parsed === nothing
                _push_malformed!(diags, seen, line_no, "malformed expect")
            elseif parsed.status == :malformed
                _push_malformed!(diags, seen, line_no, String(parsed.message))
            end
        elseif startswith(body, "agentrulelint")
            _push_malformed!(diags, seen, line_no, "malformed # agentrulelint* directive")
        end
    end
    return diags
end

function _line_is_standalone_hash_comment(line::AbstractString)
    pos = findfirst('#', line)
    pos === nothing && return false
    cut = pos isa AbstractRange ? first(pos) : pos
    cut = cut isa Integer ? cut : first(cut)
    code = cut > 1 ? strip(line[1:prevind(line, cut)]) : ""
    return isempty(code)
end

function extract_expect_lines_text(source::AbstractString)
    source = normalize_source(source)
    expects = ExpectLine[]
    for (line_no, line) in enumerate(split(source, '\n'))
        _line_is_standalone_hash_comment(line) || continue
        body = strip(strip(line)[2:end])
        startswith(body, EXPECT_PREFIX) || continue
        parsed = parse_expect_body(body)
        parsed === nothing && continue
        parsed.status == :malformed && continue
        parsed.status != :ok && continue
        push!(expects, ExpectLine(line_no, parsed.rule_ref, parsed.reason, body))
    end
    return expects
end

"""Legacy line-tokenize expect discovery (pre–#217); mutation harness only."""
function extract_expect_lines_from_line_tokenize(source::AbstractString)
    source = normalize_source(source)
    expects = ExpectLine[]
    for (line_no, body) in standalone_comment_lines(source)
        startswith(body, EXPECT_PREFIX) || continue
        parsed = parse_expect_body(body)
        parsed === nothing && continue
        parsed.status == :malformed && continue
        parsed.status != :ok && continue
        push!(expects, ExpectLine(line_no, parsed.rule_ref, parsed.reason, body))
    end
    return expects
end

function extract_expect_lines(source::AbstractString, tree::SyntaxTree)
    source = normalize_source(source)
    comments = comment_standalone_hash_lines(tree, source)
    expects = ExpectLine[]
    for (line_no, body) in comments
        startswith(body, EXPECT_PREFIX) || continue
        parsed = parse_expect_body(body)
        parsed === nothing && continue
        parsed.status == :malformed && continue
        parsed.status != :ok && continue
        push!(expects, ExpectLine(line_no, parsed.rule_ref, parsed.reason, body))
    end
    return expects
end

function detect_malformed_agentrulelint_text(source::AbstractString)
    src = normalize_source(source)
    diags = Vector{Tuple{Int, String}}()
    seen = Set{Tuple{Int, String}}()
    for d in detect_inline_expect_trailing(src)
        d in seen && continue
        push!(seen, d)
        push!(diags, d)
    end
    for (i, line) in enumerate(split(src, '\n'))
        _line_is_standalone_hash_comment(line) || continue
        body = strip(strip(line)[2:end])
        occursin(AGENTRULELINT_PREFIX, body) || continue
        if startswith(body, "agentrulelint-expect:")
            parsed = parse_expect_body(body)
            if parsed === nothing
                _push_malformed!(diags, seen, i, "malformed expect")
            elseif parsed.status == :malformed
                _push_malformed!(diags, seen, i, String(parsed.message))
            end
        elseif startswith(body, "agentrulelint")
            _push_malformed!(diags, seen, i, "malformed # agentrulelint* directive")
        end
    end
    return diags
end

function contiguous_expect_groups(expects::Vector{ExpectLine})
    isempty(expects) && return Vector{Vector{ExpectLine}}()
    sorted = sort(expects; by = e -> e.line)
    groups = Vector{ExpectLine}[]
    cur = ExpectLine[sorted[1]]
    for i in 2:length(sorted)
        if sorted[i].line == sorted[i - 1].line + 1
            push!(cur, sorted[i])
        else
            push!(groups, cur)
            cur = ExpectLine[sorted[i]]
        end
    end
    push!(groups, cur)
    return groups
end


function _push_expect_violation!(
        diags::Vector{Violation},
        msg::String,
        rule,
        path::String,
        source::AbstractString,
        line_no::Int,
        lvl::Level.T,
    )
    _, span = span_for_line(source, line_no)
    intent = rule === nothing ? "" : rule.intent
    do_not = rule === nothing ? "" : rule.do_not
    push!(
        diags,
        Violation(
            "expect-audit",
            Origin.AGENTRULELINT,
            lvl,
            path,
            span,
            line_no,
            "",
            ExpectStatus.UNFULFILLED,
            false,
            msg,
            intent,
            do_not,
        ),
    )
    return
end


function apply_expect_suppression!(diags::Vector{Violation}, expects::Vector{ExpectLine}, source::AbstractString)
    anchors = Dict{Int, Vector{ExpectLine}}()
    for g in contiguous_expect_groups(expects)
        anchor_li, _ = group_attachment_code_line(g, source)
        anchor_li == 0 && continue
        bucket = get!(anchors, anchor_li, ExpectLine[])
        for ex in g
            push!(bucket, ex)
        end
    end
    used_expect = Set{Int}()
    for (i, d) in enumerate(diags)
        d.suppressed && continue
        is_analysis_incomplete(d) && continue
        anchor = d.anchor_line
        group = get(anchors, anchor, nothing)
        group === nothing && continue
        for ex in group
            rule_ref_matches(ex.rule_ref, d.rule_id) || continue
            diags[i] = Violation(
                d.rule_id,
                d.origin,
                d.level,
                d.path,
                d.span,
                d.anchor_line,
                d.fingerprint,
                ExpectStatus.FULFILLED,
                true,
                d.message,
                d.intent,
                d.do_not,
                d.disposition;
                fix = d.fix,
                diff_preview = d.diff_preview,
            )
            push!(used_expect, ex.line)
            break
        end
    end
    return used_expect
end

"""
Non-Julia files: line-based expect-audit only (no `parse_source` / JuliaSyntax).
`# agentrulelint-expect:` on standalone `#` comment lines is parsed; placement uses the
next non-blank line as the attachment anchor (`rule_anchor_matches` for project rules).
Julia-only rules (catch, multiline-call interior, runic:off) are not applied.
"""
function expect_audit_text_diagnostics(fc::FileContext, policy::PolicyBundle)
    source = fc.parsed.normalized
    diags = Violation[]
    rule = get(policy.rules, "expect-audit", nothing)
    lvl = rule === nothing ? Level.FORBID : rule.level
    path = fc.parsed.path

    seen = Set{Tuple{Int, String}}()
    for (line_no, msg) in detect_malformed_agentrulelint_text(source)
        key = (line_no, msg)
        key in seen && continue
        push!(seen, key)
        _push_expect_violation!(diags, msg, rule, path, source, line_no, lvl)
    end

    for (line_no, msg) in scan_block_comments(source)
        key = (line_no, msg)
        key in seen && continue
        push!(seen, key)
        _push_expect_violation!(diags, msg, rule, path, source, line_no, lvl)
    end

    groups = contiguous_expect_groups(fc.expects)
    for g in groups
        last_e = maximum(e.line for e in g)
        code_li, code = group_attachment_code_line(g, source)
        if code_li > 0
            for ex in g
                rule_anchor_matches(ex.rule_ref, code) || _push_expect_violation!(
                    diags,
                    "expect not anchored to rule target syntax",
                    rule,
                    path,
                    source,
                    ex.line,
                    lvl,
                )
            end
        end
        code_li == 0 && continue
        if code_li > last_e + 1
            for ex in g
                _push_expect_violation!(
                    diags,
                    "blank line breaking expect attachment (unused)",
                    rule,
                    path,
                    source,
                    ex.line,
                    lvl,
                )
            end
        end
    end

    return dedupe_expect_audit_placement_family!(diags)
end

function expects_eligible_for_suppression_text(expects::Vector{ExpectLine}, source::AbstractString)
    isempty(expects) && return ExpectLine[]
    src = normalize_source(source)
    eligible = ExpectLine[]
    for g in contiguous_expect_groups(expects)
        anchor_li, code = group_attachment_code_line(g, src)
        anchor_li == 0 && continue
        last_e = maximum(e.line for e in g)
        anchor_li > last_e + 1 && continue
        for ex in g
            rule_anchor_matches(ex.rule_ref, code) || continue
            push!(eligible, ex)
        end
    end
    return eligible
end

function expect_audit_diagnostics(fc::FileContext, policy::PolicyBundle)
    source = fc.parsed.normalized
    diags = Violation[]
    rule = get(policy.rules, "expect-audit", nothing)
    lvl = rule === nothing ? Level.FORBID : rule.level
    path = fc.parsed.path

    seen = Set{Tuple{Int, String}}()
    tree = fc.tree
    malformed_iter =
        tree === nothing ?
        detect_malformed_agentrulelint_text(source) :
        detect_malformed_agentrulelint(source, tree)
    for (line_no, msg) in malformed_iter
        key = (line_no, msg)
        key in seen && continue
        push!(seen, key)
        _push_expect_violation!(diags, msg, rule, path, source, line_no, lvl)
    end

    block_iter =
        tree === nothing ? scan_block_comments(source) : comment_block_expect_violations(tree, source)
    for (line_no, msg) in block_iter
        key = (line_no, msg)
        key in seen && continue
        push!(seen, key)
        _push_expect_violation!(diags, msg, rule, path, source, line_no, lvl)
    end

    runic_regions = runic_off_regions(source)
    call_arg_lines =
        tree === nothing ? Set{Int}() :
        multiline_call_interior_lines(
            source;
            tree = fc.tree,
            syntax_version = fc.parse_syntax_version,
        )

    for ex in fc.expects
        if line_in_runic_off_region(ex.line, runic_regions)
            msg = "expect inside runic:off region forbidden"
            _push_expect_violation!(diags, msg, rule, path, source, ex.line, lvl)
        end
        ex.line in call_arg_lines && _push_expect_violation!(
            diags,
            "expect inside multiline call arguments",
            rule,
            path,
            source,
            ex.line,
            lvl,
        )
    end

    groups = contiguous_expect_groups(fc.expects)
    for g in groups
        last_e = maximum(e.line for e in g)
        code_li, code = group_attachment_code_line(g, source)
        if code_li > 0
            if line_is_catch_header(code)
                for ex in g
                    _push_expect_violation!(diags, "expect forbidden above catch", rule, path, source, ex.line, lvl)
                end
            else
                for ex in g
                    rule_anchor_matches(ex.rule_ref, code) || _push_expect_violation!(
                        diags,
                        "expect not anchored to rule target syntax",
                        rule,
                        path,
                        source,
                        ex.line,
                        lvl,
                    )
                end
            end
        end
        code_li == 0 && continue
        if code_li > last_e + 1
            for ex in g
                _push_expect_violation!(
                    diags,
                    "blank line breaking expect attachment (unused)",
                    rule,
                    path,
                    source,
                    ex.line,
                    lvl,
                )
            end
        end
    end

    return dedupe_expect_audit_placement_family!(diags)
end

# One expect comment: at most one placement-family finding (Issue #110). Higher rank wins.
function _expect_placement_family_rank(msg::AbstractString)
    msg == "expect inside multiline call arguments" && return 50
    msg == "expect inside runic:off region forbidden" && return 45
    msg == "expect forbidden above catch" && return 40
    msg == "blank line breaking expect attachment (unused)" && return 20
    msg == "expect not anchored to rule target syntax" && return 10
    return 0
end

function _expect_placement_family_message(msg::AbstractString)
    return _expect_placement_family_rank(msg) > 0
end

function dedupe_expect_audit_placement_family!(diags::Vector{Violation})
    by_key = Dict{Tuple{String, Int}, Vector{Int}}()
    for (i, d) in enumerate(diags)
        d.rule_id != "expect-audit" && continue
        _expect_placement_family_message(d.message) || continue
        key = (d.path, d.anchor_line)
        push!(get!(by_key, key, Int[]), i)
    end
    drop = Set{Int}()
    for (_, idxs) in by_key
        length(idxs) <= 1 && continue
        best_i = idxs[1]
        best_rank = _expect_placement_family_rank(diags[best_i].message)
        for i in idxs[2:end]
            r = _expect_placement_family_rank(diags[i].message)
            if r > best_rank
                push!(drop, best_i)
                best_i = i
                best_rank = r
            else
                push!(drop, i)
            end
        end
    end
    isempty(drop) && return diags
    return Violation[d for (i, d) in enumerate(diags) if i ∉ drop]
end

const _PLACEMENT_SUBSUMES_UNUSED = (
    "blank line breaking expect attachment (unused)",
    "expect forbidden above catch",
    "expect inside multiline call arguments",
    "expect inside runic:off region forbidden",
    "expect not anchored to rule target syntax",
    "forbid rule suppression",
)

function _placement_subsumes_unused(prior::Vector{Violation}, path::AbstractString, line::Int)
    for d in prior
        d.rule_id != "expect-audit" && continue
        d.path != path && continue
        d.anchor_line != line && continue
        for prefix in _PLACEMENT_SUBSUMES_UNUSED
            startswith(d.message, prefix) && return true
        end
    end
    return false
end

function unused_expect_diagnostics(
        expects::Vector{ExpectLine},
        used::Set{Int},
        fc::FileContext,
        policy::PolicyBundle,
        prior::Vector{Violation},
    )
    rule = get(policy.rules, "expect-audit", nothing)
    lvl = rule === nothing ? Level.FORBID : rule.level
    intent = rule === nothing ? "" : rule.intent
    do_not = rule === nothing ? "" : rule.do_not
    source = fc.parsed.normalized
    path = fc.parsed.path
    diags = Violation[]
    for ex in expects
        ex.line in used && continue
        _placement_subsumes_unused(prior, path, ex.line) && continue
        msg = "unused expect"
        _, span = span_for_line(source, ex.line)
        push!(
            diags,
            Violation(
                "expect-audit",
                Origin.AGENTRULELINT,
                lvl,
                path,
                span,
                ex.line,
                "",
                ExpectStatus.UNFULFILLED,
                false,
                msg,
                intent,
                do_not,
            ),
        )
    end
    return diags
end

function forbid_rule_suppression_attempt(expects::Vector{ExpectLine}, policy::PolicyBundle, fc::FileContext)
    diags = Violation[]
    rule = get(policy.rules, "expect-audit", nothing)
    lvl = rule === nothing ? Level.FORBID : rule.level
    source = fc.parsed.normalized
    path = fc.parsed.path
    for ex in expects
        is_forbid_rule(policy, ex.rule_ref) || continue
        _, span = span_for_line(source, ex.line)
        msg = "forbid rule suppression"
        push!(
            diags,
            Violation(
                "expect-audit",
                Origin.AGENTRULELINT,
                lvl,
                path,
                span,
                ex.line,
                "",
                ExpectStatus.UNFULFILLED,
                false,
                msg,
                rule === nothing ? "" : rule.intent,
                rule === nothing ? "" : rule.do_not,
            ),
        )
    end
    return diags
end
