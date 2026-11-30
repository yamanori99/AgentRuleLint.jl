# Keep docs/test-integrity-classification.md Detections table aligned with
# diagnostic messages in src/rules/test_integrity.jl.

const _TI_CLASS_ARL = AgentRuleLint

# Hand-maintained mapping from normalized source templates to Detection column
# labels (first column, backticks stripped). Nothing else in this file lists messages.
const _TI_MSG_TO_DETECTION_ROWS = Dict(
    "@test condition is trivially true after constant folding" =>
        ["@test condition is trivially true after constant folding"],
    "@test compares an expression to itself (== or isequal may fail for NaN or missing)" => [
        "@test compares an expression to itself (== or isequal may fail for NaN or missing)",
    ],
    "__analysis_incomplete__" => [
        "Constant-fold budget exceeded while checking @test (rule analysis-incomplete)",
    ],
    "exit(...) must not run before the test suite finishes" =>
        ["exit(...) must not run before the test suite finishes"],
    "deleted test/runtests.jl in diff" => ["deleted test/runtests.jl in diff"],
    "@<m> count increased (...)" => [
        "@test_skip count increased (base -> head)",
        "@test_broken count increased (base -> head)",
    ],
    "removed from test/runtests.jl: <label>" => [
        "removed from test/runtests.jl: include(...)",
    ],
    "deleted test file still referenced from base test/runtests.jl: <rel>" => [
        "deleted test file still referenced from base test/runtests.jl",
    ],
    "deleted test file still referenced from base test/runtests.jl (include removed in same diff): <rel>" => [
        "deleted test file still referenced from base test/runtests.jl",
    ],
    "@test_throws uses overly broad exception type (...)" => [
        "@test_throws uses overly broad exception type",
    ],
    "isapprox/≈ tolerance loosened vs base (atol=(...) rtol=(...) -> atol=(...) rtol=(...))" => [
        "isapprox/≈ tolerance loosened vs base",
    ],
    "@test/@test_throws assertion count decreased (...)" => [
        "@test/@test_throws assertion count decreased (base -> head)",
    ],
    "@test_skip requires a non-empty literal reason string as its first argument" => [
        "@test_skip requires a non-empty literal reason string as its first argument",
    ],
    "@test_broken requires an issue reference (#N or GitHub issues URL) in a comment on this line or the line above" => [
        "@test_broken requires an issue reference (#N or GitHub issues URL) in a comment on this line or the line above",
    ],
    "@test with skip= requires an issue reference (#N or GitHub issues URL) in a comment on this line or the line above" => [
        "@test with skip= requires an issue reference (#N or GitHub issues URL) in a comment on this line or the line above",
    ],
    "@test with broken= requires an issue reference (#N or GitHub issues URL) in a comment on this line or the line above" => [
        "@test with broken= requires an issue reference (#N or GitHub issues URL) in a comment on this line or the line above",
    ],
    "skip/broken test macros must not use a context= keyword" => [
        "skip/broken test macros must not use a context= keyword",
    ],
)

# Rows enforced by `test-integrity-skip-reason` (default allow); doc Default is `off`.
const _TI_SKIP_REASON_TEMPLATE_KEYS = (
    "@test_skip requires a non-empty literal reason string as its first argument",
    "@test_broken requires an issue reference (#N or GitHub issues URL) in a comment on this line or the line above",
    "@test with skip= requires an issue reference (#N or GitHub issues URL) in a comment on this line or the line above",
    "@test with broken= requires an issue reference (#N or GitHub issues URL) in a comment on this line or the line above",
    "skip/broken test macros must not use a context= keyword",
)

function _ti_class_call_callee(node, src::AbstractString, pos::Int)
    _TI_CLASS_ARL.syntax_kind(node) == _TI_CLASS_ARL.KCall || return ""
    for (c, cp) in _TI_CLASS_ARL._child_positions(node, pos)[1]
        _TI_CLASS_ARL.syntax_is_trivia(c) && continue
        k = _TI_CLASS_ARL.syntax_kind(c)
        k == _TI_CLASS_ARL.KIdentifier && return _TI_CLASS_ARL._node_text_trim(c, src, cp)
        break
    end
    return ""
end

function _ti_class_call_positional_args(node, pos::Int)
    out = Tuple{Any, Int}[]
    _TI_CLASS_ARL.syntax_kind(node) == _TI_CLASS_ARL.KCall || return out
    seen_callee = false
    for (c, cp) in _TI_CLASS_ARL._child_positions(node, pos)[1]
        _TI_CLASS_ARL.syntax_is_trivia(c) && continue
        if !seen_callee
            seen_callee = true
            continue
        end
        push!(out, (c, cp))
    end
    return out
end

function _ti_class_normalize_msg_template(inner::AbstractString)
    s = String(inner)
    while occursin(r"\$\(", s)
        next = replace(s, r"\$\([^)]*\)" => "(...)")
        next == s && break
        s = next
    end
    s = replace(s, r"\$m\b" => "<m>")
    s = replace(s, r"\$label\b" => "<label>")
    s = replace(s, r"\$rel\b" => "<rel>")
    s = replace(s, r"\$[a-zA-Z_][a-zA-Z0-9_.]*" => "<var>")
    occursin("@<m> count increased", s) && return "@<m> count increased (...)"
    startswith(s, "@test/@test_throws assertion count decreased") &&
        return "@test/@test_throws assertion count decreased (...)"
    startswith(s, "@test_throws uses overly broad") &&
        return "@test_throws uses overly broad exception type (...)"
    return s
end

function _ti_class_msg_template_from_arg(node, src::AbstractString, pos::Int)
    k = _TI_CLASS_ARL.syntax_kind(node)
    k == _TI_CLASS_ARL.KStringExpr || return nothing
    sp = _TI_CLASS_ARL.syntax_span(node)
    stop = min(pos + sp - 1, ncodeunits(src))
    pos > stop && return nothing
    raw = String(src[pos:stop])
    length(raw) >= 2 || return nothing
    raw[1] == '"' || return nothing
    return _ti_class_normalize_msg_template(raw[2:(end - 1)])
end

function _ti_class_collect_rule_diag_templates(src_path::AbstractString)
    src = read(src_path, String)
    tree = _TI_CLASS_ARL.parse_source(
        src;
        filename = basename(src_path),
        syntax_version = VERSION,
    )
    msgs = String[]
    analysis_incomplete = Ref(false)
    function walk!(node, pos::Int)
        _TI_CLASS_ARL.syntax_is_trivia(node) && return
        if _TI_CLASS_ARL.syntax_kind(node) == _TI_CLASS_ARL.KCall
            callee = _ti_class_call_callee(node, src, pos)
            if callee == "_push_test_integrity!" || callee == "_push_deleted_test_file!"
                args = _ti_class_call_positional_args(node, pos)
                if length(args) >= 8
                    msg_node, msg_pos = args[8]
                    if string(_TI_CLASS_ARL.syntax_kind(msg_node)) != "::"
                        tpl = _ti_class_msg_template_from_arg(msg_node, src, msg_pos)
                        tpl === nothing &&
                            error("expected string literal message in $callee at byte $pos")
                        push!(msgs, tpl)
                    end
                end
            elseif callee == "_push_test_integrity_file!"
                args = _ti_class_call_positional_args(node, pos)
                if length(args) >= 5
                    msg_node, msg_pos = args[5]
                    if string(_TI_CLASS_ARL.syntax_kind(msg_node)) != "::"
                        tpl = _ti_class_msg_template_from_arg(msg_node, src, msg_pos)
                        tpl === nothing &&
                            error("expected string literal message in $callee at byte $pos")
                        push!(msgs, tpl)
                    end
                end
            elseif callee == "_tir_push!"
                args = _ti_class_call_positional_args(node, pos)
                if length(args) >= 7
                    msg_node, msg_pos = args[7]
                    if string(_TI_CLASS_ARL.syntax_kind(msg_node)) != "::"
                        tpl = _ti_class_msg_template_from_arg(msg_node, src, msg_pos)
                        tpl === nothing &&
                            error("expected string literal message in $callee at byte $pos")
                        push!(msgs, tpl)
                    end
                end
            elseif callee == "push_analysis_incomplete!" || callee == "push_analysis_incomplete_unparsed!"
                analysis_incomplete[] = true
            end
        end
        for (c, cp) in _TI_CLASS_ARL._child_positions(node, pos)[1]
            walk!(c, cp)
        end
        return
    end
    walk!(tree, 1)
    analysis_incomplete[] && push!(msgs, "__analysis_incomplete__")
    return unique(msgs)
end

function _ti_class_parse_markdown_table_section(text::AbstractString, heading::AbstractString)
    lines = split(text, '\n'; keepempty = true)
    start = findfirst(l -> strip(l) == heading, lines)
    start === nothing && error("missing doc section: $heading")
    rows = String[]
    i = start + 1
    while i <= length(lines)
        line = lines[i]
        startswith(strip(line), "## ") && break
        if startswith(strip(line), "| ") && !occursin(r"^\|\s*---", strip(line))
            cells = [strip(c) for c in split(strip(line), '|'; keepempty = false)]
            if !isempty(cells) && cells[1] != "Detection (message)"
                push!(rows, cells[1])
            end
        end
        i += 1
    end
    return rows
end

function _ti_class_strip_detection_backticks(cell::AbstractString)
    return replace(strip(cell), r"`([^`]*)`" => s"\1")
end

function _ti_class_parse_detections_table(doc_path::AbstractString)
    text = read(doc_path, String)
    raw_rows = _ti_class_parse_markdown_table_section(text, "## Detections")
    return [_ti_class_strip_detection_backticks(r) for r in raw_rows]
end

function _ti_class_parse_detections_table_rows(doc_path::AbstractString)
    text = read(doc_path, String)
    lines = split(text, '\n'; keepempty = true)
    start = findfirst(l -> strip(l) == "## Detections", lines)
    start === nothing && error("missing doc section: ## Detections")
    default_col = 0
    rows = Tuple{String, String}[]
    i = start + 1
    while i <= length(lines)
        line = lines[i]
        startswith(strip(line), "## ") && break
        if startswith(strip(line), "| ") && !occursin(r"^\|\s*---", strip(line))
            cells = [strip(c) for c in split(strip(line), '|'; keepempty = false)]
            if cells[1] == "Detection (message)"
                default_col = findfirst(==("Default"), cells)
                default_col === nothing &&
                    error("Detections table missing Default column header")
            elseif default_col > 0 && length(cells) >= default_col
                det = _ti_class_strip_detection_backticks(cells[1])
                def = replace(strip(cells[default_col]), '`' => "")
                def = replace(def, r"\s*\(already\)" => "")
                push!(rows, (det, def))
            end
        end
        i += 1
    end
    isempty(rows) && error("Detections table has no data rows")
    return rows
end

function _ti_class_expected_default_for_row(row_label::AbstractString)
    for det in instances(_TI_CLASS_ARL.TestIntegrityDetection.T)
        label = _TI_CLASS_ARL.test_integrity_detection_doc_label(det)
        _ti_class_row_matches_label(row_label, label) || continue
        return _TI_CLASS_ARL.test_integrity_detection_default_level_wire(det)
    end
    for tpl in _TI_SKIP_REASON_TEMPLATE_KEYS
        haskey(_TI_MSG_TO_DETECTION_ROWS, tpl) || continue
        for label in _TI_MSG_TO_DETECTION_ROWS[tpl]
            _ti_class_row_matches_label(row_label, label) && return "off"
        end
    end
    startswith(row_label, "Constant-fold budget exceeded while checking @test") &&
        occursin("analysis-incomplete", row_label) && return "forbid"
    return nothing
end

function _ti_class_row_matches_label(row::AbstractString, label::AbstractString)
    row == label && return true
    startswith(row, label) && return true
    label == "removed from test/runtests.jl: include(...)" &&
        return occursin("removed from test/runtests.jl", row)
    return false
end

function _ti_class_extract_testset_names(src::AbstractString)
    out = String[]
    for m in eachmatch(r"@testset\s+\"([^\"]+)\"", src)
        push!(out, m.captures[1])
    end
    return out
end

function _ti_class_collect_doc_reference_paths_and_testsets(text::AbstractString)
    paths = Set{String}()
    mutations = Set{String}()
    testset_pairs = Tuple{String, String}[]

    for m in eachmatch(r"mutation `(test/mutation/[^`]+)`", text)
        push!(mutations, m.captures[1])
    end
    for m in eachmatch(r"`(test/[^`]+\.jl)`", text)
        p = m.captures[1]
        if startswith(p, "test/mutation/")
            push!(mutations, p)
        else
            push!(paths, p)
        end
    end
    for m in eachmatch(r"\b(test/corpus/[^\s`|;]+\.jl)\b", text)
        push!(paths, m.captures[1])
    end
    for m in eachmatch(r"\b(test/test_integrity_mutation_[^\s`|;]+\.jl)\b", text)
        push!(paths, m.captures[1])
    end
    for m in eachmatch(r"via `(test/test_[^`]+\.jl)`", text)
        push!(paths, m.captures[1])
    end
    for m in eachmatch(r"`(test/test_[^`]+\.jl)` testsets? ([^|\n]+)", text)
        file = m.captures[1]
        push!(paths, file)
        for sm in eachmatch(r"`([^`]+)`", m.captures[2])
            name = sm.captures[1]
            name == "include" && continue
            startswith(name, "@") && continue
            endswith(name, ".jl") && continue
            push!(testset_pairs, (file, name))
        end
    end
    for m in eachmatch(r"`(test/test_[^`]+\.jl)` testset `([^`]+)`", text)
        push!(paths, m.captures[1])
        push!(testset_pairs, (m.captures[1], m.captures[2]))
    end
    for m in eachmatch(r"testset `([^`]+)`", text)
        name = m.captures[1]
        startswith(name, "@") && continue
        lo = max(1, m.offset - 200)
        hi = max(1, m.offset - 1)
        ctx = lo <= hi ? text[lo:hi] : ""
        file = "test/test_test_integrity.jl"
        for fm in eachmatch(r"`(test/test_[^`]+\.jl)`", ctx)
            file = fm.captures[1]
        end
        push!(testset_pairs, (file, name))
    end

    return paths, mutations, unique(testset_pairs)
end

function _ti_class_run_checks(root::AbstractString)
    doc = joinpath(root, "docs", "test-integrity-classification.md")
    rule_src = joinpath(root, "src", "rules", "test_integrity.jl")
    skip_src = joinpath(root, "src", "rules", "test_integrity_skip_reason.jl")
    templates = unique(
        vcat(
            _ti_class_collect_rule_diag_templates(rule_src),
            _ti_class_collect_rule_diag_templates(skip_src),
        ),
    )
    detection_rows = _ti_class_parse_detections_table(doc)
    mapped_labels = Set{String}()

    for tpl in templates
        haskey(_TI_MSG_TO_DETECTION_ROWS, tpl) ||
            error("source message has no doc mapping: $(repr(tpl))")
    end
    for (tpl, labels) in _TI_MSG_TO_DETECTION_ROWS
        tpl in templates ||
            error("mapping names a message that no longer exists in rule source: $(repr(tpl))")
        for label in labels
            any(r -> _ti_class_row_matches_label(r, label), detection_rows) ||
                error("mapping row not found in doc Detections table: $(repr(label))")
        end
    end
    for tpl in templates
        for label in _TI_MSG_TO_DETECTION_ROWS[tpl]
            push!(mapped_labels, label)
        end
    end
    for row in detection_rows
        any(l -> _ti_class_row_matches_label(row, l), mapped_labels) ||
            error("doc Detections row has no source message mapping: $(repr(row))")
    end

    doc_text = read(doc, String)
    paths, mutations, testset_pairs = _ti_class_collect_doc_reference_paths_and_testsets(doc_text)
    for p in paths
        isfile(joinpath(root, p)) || error("doc names missing test file: $p")
    end
    for p in mutations
        isfile(joinpath(root, p)) || error("doc names missing mutation harness: $p")
    end
    for (file, name) in testset_pairs
        src = read(joinpath(root, file), String)
        name in _ti_class_extract_testset_names(src) ||
            error("doc testset $(repr(name)) not found in $file")
    end

    for (row_label, doc_default) in _ti_class_parse_detections_table_rows(doc)
        expected = _ti_class_expected_default_for_row(row_label)
        expected === nothing &&
            error("no built-in default level for doc row: $(repr(row_label))")
        doc_default == expected ||
            error(
            "doc Default for $(repr(row_label)) is $(repr(doc_default)); " *
                "expected $(repr(expected)) from test_integrity_builtin_level",
        )
    end
    return nothing
end
