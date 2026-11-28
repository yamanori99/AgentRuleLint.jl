# Guards docs/test-integrity-classification.md against src/rules/test_integrity.jl.
# The only hand-maintained list is _DOC_MESSAGE_MAPPING below (doc row → source template).

using AgentRuleLint

const _DOC_PATH = joinpath(ROOT, "docs", "test-integrity-classification.md")
const _RULE_PATH = joinpath(ROOT, "src", "rules", "test_integrity.jl")

# Hand-maintained only: doc row label (Detection column, /-split) => source template(s).
const _DOC_MESSAGE_MAPPING = Dict{String, Vector{String}}(
    "@test condition is trivially true after constant folding" =>
        ["@test condition is trivially true after constant folding"],
    "Constant-fold budget exceeded while checking @test (rule analysis-incomplete)" =>
        ["analysis incomplete: constant-fold budget exceeded in <path> (test-integrity)"],
    "exit(...) must not run before the test suite finishes" =>
        ["exit(...) must not run before the test suite finishes"],
    "deleted test/runtests.jl in diff" => ["deleted test/runtests.jl in diff"],
    "@test_skip count increased (base -> head)" => ["@<var> count increased ((...) -> (...))"],
    "@test_broken count increased (base -> head)" => ["@<var> count increased ((...) -> (...))"],
    "removed from test/runtests.jl: include(...)" => ["removed from test/runtests.jl: <var>"],
    "@testset \"...\"" => ["removed from test/runtests.jl: <var>"],
    "deleted test file still referenced from base test/runtests.jl (expect_status: deleted_test)" =>
        ["deleted test file still referenced from base test/runtests.jl: <var>"],
    "@test_throws uses overly broad exception type (Exception, ErrorException)" =>
        ["@test_throws uses overly broad exception type ((...))"],
    "isapprox/≈ tolerance loosened vs base" =>
        [
        "isapprox/≈ tolerance loosened vs base (atol=(...) rtol=(...) -> atol=(...) rtol=(...))",
    ],
)

@testset "test-integrity classification doc" begin

    function _call_callee_name(node, src::AbstractString, pos::Int)
        AgentRuleLint.syntax_kind(node) == AgentRuleLint.KCall || return ""
        for (c, cp) in AgentRuleLint._child_positions(node, pos)[1]
            AgentRuleLint.syntax_is_trivia(c) && continue
            k = AgentRuleLint.syntax_kind(c)
            k == AgentRuleLint.KIdentifier && return AgentRuleLint._node_text_trim(c, src, cp)
            k == AgentRuleLint.KCall || k == AgentRuleLint.KDot &&
                return AgentRuleLint._qualified_ident_tail(c, src, cp)
            break
        end
        return ""
    end

    function _nargs_call(node, pos::Int)
        n = 0
        for (c, _) in AgentRuleLint._child_positions(node, pos)[1]
            AgentRuleLint.syntax_is_trivia(c) && continue
            n += 1
        end
        return n
    end

    function _nth_call_arg(node, pos::Int, want::Int)
        i = 0
        for (c, cp) in AgentRuleLint._child_positions(node, pos)[1]
            AgentRuleLint.syntax_is_trivia(c) && continue
            i += 1
            i == want && return (c, cp)
        end
        return nothing, 0
    end

    function _normalize_message_template(node, src::AbstractString, pos::Int)::String
        k = AgentRuleLint.syntax_kind(node)
        if k == AgentRuleLint.KStringExpr
            raw = _strip_julia_string_quotes(AgentRuleLint._node_text(src, pos, node))
            esc_dollar = string('\\', '$')
            return occursin('$', raw) || occursin(esc_dollar, raw) ? _collapse_var_placeholders(raw) : raw
        end
        return ""
    end

    function _strip_julia_string_quotes(raw::AbstractString)
        s = String(strip(raw))
        if length(s) >= 2 && s[1] == '"' && s[end] == '"'
            return s[2:(end - 1)]
        end
        return s
    end

    function _collapse_interp_chunks(raw::AbstractString)
        out = collect(String(raw))
        i = 1
        while i <= length(out)
            if out[i] == '$' && i < length(out) && out[i + 1] == '('
                depth = 0
                j = i + 1
                while j <= length(out)
                    c = out[j]
                    c == '(' && (depth += 1)
                    c == ')' && (depth -= 1)
                    depth == 0 && break
                    j += 1
                end
                j > length(out) && break
                splice!(out, i:j, ['(', '.', '.', '.', ')'])
                i += 5
            else
                i += 1
            end
        end
        return String(out)
    end

    function _collapse_var_placeholders(raw::AbstractString)
        esc_dollar = string('\\', '$')
        unescaped = replace(String(raw), esc_dollar => "\$")
        out = _collapse_interp_chunks(unescaped)
        out = replace(out, r"\$[a-zA-Z_][a-zA-Z0-9_]*" => "<var>")
        return out
    end

    function _collect_source_message_templates(path::AbstractString)
        src = read(path, String)
        tree = AgentRuleLint.parse_source(src; filename = path)
        templates = Set{String}()
        analysis_sites = 0

        function walk!(node, pos::Int)
            if AgentRuleLint.syntax_kind(node) == AgentRuleLint.KCall
                callee = _call_callee_name(node, src, pos)
                if callee == "_push_test_integrity!"
                    arg, ap = _nth_call_arg(node, pos, 8)
                    if arg !== nothing && AgentRuleLint.syntax_kind(arg) == AgentRuleLint.KStringExpr
                        tpl = _normalize_message_template(arg, src, ap)
                        isempty(tpl) && error("empty message template in _push_test_integrity! at byte $ap")
                        push!(templates, tpl)
                    end
                elseif callee == "_push_deleted_test_file!"
                    arg, ap = _nth_call_arg(node, pos, 8)
                    if arg !== nothing && AgentRuleLint.syntax_kind(arg) == AgentRuleLint.KStringExpr
                        tpl = _normalize_message_template(arg, src, ap)
                        isempty(tpl) && error("empty message template in _push_deleted_test_file! at byte $ap")
                        push!(templates, tpl)
                    end
                elseif callee == "push_analysis_incomplete!"
                    arg, ap = _nth_call_arg(node, pos, 8)
                    if arg !== nothing && _analysis_incomplete_site!(templates, arg, src, ap)
                        analysis_sites += 1
                    end
                end
            end
            for (c, cp) in AgentRuleLint._child_positions(node, pos)[1]
                AgentRuleLint.syntax_is_trivia(c) || walk!(c, cp)
            end
        end

        walk!(tree, 1)
        analysis_sites > 0 || error("expected push_analysis_incomplete!(...; test-integrity) in $path")
        return templates
    end

    function _analysis_incomplete_prefix()::String
        ai_path = joinpath(ROOT, "src", "rules", "analysis_incomplete.jl")
        ai_src = read(ai_path, String)
        ai_tree = AgentRuleLint.parse_source(ai_src; filename = ai_path)
        want = "ANALYSIS_INCOMPLETE_MSG_PREFIX"
        found = ""
        function walk_ai!(node, pos::Int)
            AgentRuleLint.syntax_kind(node) == AgentRuleLint.KAssign || return
            lhs, lp = _nth_call_arg(node, pos, 1)
            lhs === nothing && return
            AgentRuleLint.syntax_kind(lhs) != AgentRuleLint.KIdentifier && return
            AgentRuleLint._node_text_trim(lhs, ai_src, lp) != want && return
            rhs, rp = _nth_call_arg(node, pos, 2)
            rhs === nothing && return
            AgentRuleLint.syntax_kind(rhs) == AgentRuleLint.KStringExpr || return
            found = AgentRuleLint._node_text_trim(rhs, ai_src, rp)
        end
        function walk_all!(node, pos::Int)
            walk_ai!(node, pos)
            for (c, cp) in AgentRuleLint._child_positions(node, pos)[1]
                AgentRuleLint.syntax_is_trivia(c) || walk_all!(c, cp)
            end
        end
        walk_all!(ai_tree, 1)
        isempty(found) && error("could not read ANALYSIS_INCOMPLETE_MSG_PREFIX from analysis_incomplete.jl")
        return _strip_julia_string_quotes(found)
    end

    function _analysis_incomplete_site!(templates::Set{String}, arg, src::AbstractString, ap::Int)
        AgentRuleLint.syntax_kind(arg) == AgentRuleLint.KIdentifier || return false
        AgentRuleLint._node_text_trim(arg, src, ap) == "TEST_INTEGRITY_RULE" || return false
        prefix = _analysis_incomplete_prefix()
        push!(templates, string(prefix, " in <path> (test-integrity)"))
        return true
    end

    function _parse_detection_table(path::AbstractString)
        lines = split(read(path, String), '\n')
        rows = String[]
        in_table = false
        for raw in lines
            line = String(strip(raw))
            if !in_table
                (startswith(line, "| Detection") || startswith(line, "| Detection (message)")) &&
                    (in_table = true)
                continue
            end
            startswith(line, "| ---") && continue
            startswith(line, "| Pattern |") && break
            startswith(line, "|") || break
            m = match(r"^\|\s*(.+?)\s*\|", line)
            m === nothing && continue
            cell = String(strip(m.captures[1]))
            for part in split(cell, " / "; keepempty = false)
                label = replace(String(strip(part)), "`" => "")
                push!(rows, label)
            end
        end
        isempty(rows) && error("no detection rows parsed from $path")
        return rows
    end

    function _referenced_paths_and_testsets(doc_text::AbstractString)
        paths = Set{String}()
        testset_pairs = Set{Tuple{String, String}}()
        for m in eachmatch(r"`(test/[^`]+\.jl)`", doc_text)
            push!(paths, String(m.captures[1]))
        end
        for raw in split(doc_text, '\n')
            line = String(raw)
            startswith(strip(line), "|") || continue
            startswith(strip(line), "| ---") && continue
            startswith(strip(line), "| Detection") && continue
            startswith(strip(line), "| Pattern |") && break
            default_test = ""
            for m in eachmatch(r"`(test/(?:test_test_|corpus/)[^`]+\.jl)`", line)
                default_test = String(m.captures[1])
            end
            isempty(default_test) && continue
            for m in eachmatch(r"testsets? `([^`]+)`", line)
                push!(testset_pairs, (default_test, String(m.captures[1])))
            end
            for m in eachmatch(r", `([^`]+)`", line)
                name = String(strip(m.captures[1]))
                startswith(name, "diff:") || startswith(name, "exit ") || continue
                push!(testset_pairs, (default_test, name))
            end
        end
        return paths, testset_pairs
    end

    function _file_contains_testset(path::AbstractString, name::AbstractString)
        src = read(path, String)
        return occursin("""@testset "$name" begin""", src) ||
            occursin("""@testset \"$name\" begin""", src)
    end

    @testset "source templates cover doc rows" begin
        sources = _collect_source_message_templates(_RULE_PATH)
        rows = _parse_detection_table(_DOC_PATH)

        mapped_sources = Set{String}()
        for row in rows
            haskey(_DOC_MESSAGE_MAPPING, row) ||
                error("doc row has no entry in _DOC_MESSAGE_MAPPING: $(repr(row))")
            for tpl in _DOC_MESSAGE_MAPPING[row]
                tpl in sources || error(
                    "mapping for doc row $(repr(row)) names missing source template $(repr(tpl)); " *
                        "known templates: $(sort(collect(sources)))",
                )
                push!(mapped_sources, tpl)
            end
        end
        for tpl in sources
            tpl in mapped_sources || error(
                "source message template $(repr(tpl)) has no doc row (add a Detections row or mapping entry)",
            )
        end
        @test true
    end

    @testset "doc references exist" begin
        doc = read(_DOC_PATH, String)
        paths, testset_pairs = _referenced_paths_and_testsets(doc)
        for rel in paths
            isfile(joinpath(ROOT, rel)) || error("doc references missing path: $rel")
        end
        for (rel, ts) in testset_pairs
            full = joinpath(ROOT, rel)
            _file_contains_testset(full, ts) ||
                error("doc references missing testset $(repr(ts)) in $rel")
        end
        @test true
    end
end
