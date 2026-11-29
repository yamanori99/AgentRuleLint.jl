# Static audit: scripts/dogfood.sh array @-expansions safe under bash 3.2 + set -u.

const _QUOTED_ARRAY_ALL = Regex(raw"\"\$\{([A-Za-z_][A-Za-z0-9_]*)\[@\]\}\"")
const _UNQUOTED_ARRAY_ALL = Regex(raw"\$\{([A-Za-z_][A-Za-z0-9_]*)\[@\]\}")

struct DogfoodArrayExpansionRecord
    line::Int
    var::String
    snippet::String
    status::Symbol
    reason::String
end

"""Known-safe (line, var) pairs with reasons (non-empty on every path, or length-guarded block)."""
function _dogfood_array_expansion_exceptions()::Vector{NTuple{3, Any}}
    return [
        (89, "ALLOWED_FORMATS", "ALLOWED_FORMATS=(human json agent) is always non-empty"),
        (94, "tokens", "only when ((\${#tokens[@]} > 0)) on line 93"),
        (99, "ALLOWED_FORMATS", "ALLOWED_FORMATS=(human json agent) is always non-empty"),
        (185, "DOGFOOD_JULIA_CMD", "[[ \${#DOGFOOD_JULIA_CMD[@]} -gt 0 ]] on line 181 before use"),
        (202, "OUTPUT_ARTIFACTS", "OUTPUT_ARTIFACTS=(...) is always non-empty"),
        (210, "_guard_fmts", "only when ((\${#_guard_fmts[@]} > 0)) on line 209"),
        (241, "DOGFOOD_JULIA_CMD", "[[ \${#DOGFOOD_JULIA_CMD[@]} -gt 0 ]] on line 181 before use"),
        (269, "DOGFOOD_JULIA_CMD", "[[ \${#DOGFOOD_JULIA_CMD[@]} -gt 0 ]] on line 181 before use"),
        (278, "DOGFOOD_JULIA_CMD", "[[ \${#DOGFOOD_JULIA_CMD[@]} -gt 0 ]] on line 181 before use"),
        (285, "DOGFOOD_JULIA_CMD", "[[ \${#DOGFOOD_JULIA_CMD[@]} -gt 0 ]] on line 181 before use"),
        (302, "_all_fmts", "only when ((\${#_all_fmts[@]} > 0)) on line 301"),
    ]
end

function _exception_lookup()::Dict{Tuple{Int, String}, String}
    d = Dict{Tuple{Int, String}, String}()
    for (ln, v, reason) in _dogfood_array_expansion_exceptions()
        d[(ln, v)] = String(reason)
    end
    return d
end

function _bash32_guard_on_line(line::AbstractString, var::AbstractString)
    return occursin("\${$var[@]+", line)
end

function _is_length_not_wordspec(line::AbstractString, offset::Int)
    offset > 2 || return false
    return line[offset + 1] == '#'
end

function dogfood_shell_array_guard_audit(script_text::AbstractString)
    lines = split(script_text, '\n')
    records = DogfoodArrayExpansionRecord[]
    exc = _exception_lookup()
    for (lineno, raw) in enumerate(lines)
        stripped = strip(String(raw))
        (stripped == "" || startswith(stripped, "#")) && continue
        line = String(raw)
        for m in eachmatch(_QUOTED_ARRAY_ALL, line)
            var = String(m.captures[1])
            snippet = String(m.match)
            if _bash32_guard_on_line(line, var)
                push!(
                    records,
                    DogfoodArrayExpansionRecord(
                        lineno,
                        var,
                        snippet,
                        :ok_guard,
                        "same-line \${$var[@]+...} guard present",
                    ),
                )
            elseif haskey(exc, (lineno, var))
                push!(
                    records,
                    DogfoodArrayExpansionRecord(
                        lineno,
                        var,
                        snippet,
                        :exception,
                        exc[(lineno, var)],
                    ),
                )
            else
                push!(
                    records,
                    DogfoodArrayExpansionRecord(
                        lineno,
                        var,
                        snippet,
                        :violation,
                        "quoted \${$var[@]} without bash 3.2 set -u guard",
                    ),
                )
            end
        end
        for m in eachmatch(_UNQUOTED_ARRAY_ALL, line)
            offset = m.offset
            _is_length_not_wordspec(line, offset) && continue
            var = String(m.captures[1])
            snippet = String(m.match)
            if _bash32_guard_on_line(line, var)
                push!(
                    records,
                    DogfoodArrayExpansionRecord(
                        lineno,
                        var,
                        snippet,
                        :ok_guard,
                        "same-line \${$var[@]+...} guard present",
                    ),
                )
            elseif haskey(exc, (lineno, var))
                push!(
                    records,
                    DogfoodArrayExpansionRecord(
                        lineno,
                        var,
                        snippet,
                        :exception,
                        exc[(lineno, var)],
                    ),
                )
            else
                push!(
                    records,
                    DogfoodArrayExpansionRecord(
                        lineno,
                        var,
                        snippet,
                        :violation,
                        "bare \${$var[@]} without bash 3.2 set -u guard",
                    ),
                )
            end
        end
    end
    violations = filter(r -> r.status == :violation, records)
    return violations, records
end

function dogfood_shell_array_guard_violations(script_path::AbstractString)
    text = read(script_path, String)
    viol, _ = dogfood_shell_array_guard_audit(text)
    return viol
end
