# Static audit: scripts/dogfood.sh array @-expansions safe under bash 3.2 + set -u.

const _QUOTED_ARRAY_ALL = Regex(raw"\"\$\{([A-Za-z_][A-Za-z0-9_]*)\[@\]\}\"")
const _UNQUOTED_ARRAY_ALL = Regex(raw"\$\{([A-Za-z_][A-Za-z0-9_]*)\[@\]\}")
const _LITERAL_ARRAY_ASSIGN =
    Regex(raw"^\s*(?:local\s+(?:-a\s+)?)?([A-Za-z_][A-Za-z0-9_]*)\s*=\s*\((.*)\)\s*(?:#.*)?$")
const _READ_ARRAY_ASSIGN = Regex(raw"read\s+(?:-(?:[^\s;|]+)\s+)*-a\s+([A-Za-z_][A-Za-z0-9_]*)\b")

function _line_fills_array_via_read(line::AbstractString, var::AbstractString)
    for m in eachmatch(_READ_ARRAY_ASSIGN, line)
        String(m.captures[1]) == var && return true
    end
    m = match(Regex(raw"\bread\b(.*)$"), line)
    m === nothing && return false
    rest = String(m.captures[1])
    occursin(Regex("\\b" * var * "\\b"), rest) || return false
    return occursin(r"(?:\s|^)-a(?:\s|$)", rest) || occursin(r"(?:\s|^)-[a-zA-Z]*a(?:\s|$)", rest)
end

const _ARRAY_CLEAR_ASSIGN = Regex(raw"^\s*([A-Za-z_][A-Za-z0-9_]*)\s*=\s*\(\s*\)")
const _IF_ARITH_LENGTH_GUARD =
    Regex(raw"^\s*if\s*\(\(\s*\$\{#([A-Za-z_][A-Za-z0-9_]*)\[@\]\}\s*>\s*0\s*\)\)\s*;\s*then\s*$")
const _IF_BRACKET_LENGTH_GUARD =
    Regex(raw"^\s*if\s*\[\[\s*\$\{#([A-Za-z_][A-Za-z0-9_]*)\[@\]\}\s*-gt\s*0\s*\]\]\s*;\s*then\s*$")
const _ASSERT_LENGTH_GT0 = Regex(
    raw"\[\[\s*\$\{#([A-Za-z_][A-Za-z0-9_]*)\[@\]\}\s*-gt\s*0\s*\]\]\s*\|\|",
)

const _DOGFOOD_ALWAYS_NON_EMPTY_CONSTANTS = Dict(
    "ALLOWED_FORMATS" => "wire names from OutputFormat; assigned once as a non-empty literal",
    "OUTPUT_ARTIFACTS" => "fixed dogfood output basenames; assigned once as a non-empty multiline literal",
)

struct DogfoodArrayExpansionRecord
    line::Int
    var::String
    snippet::String
    status::Symbol
    reason::String
end

function _literal_array_nonempty(inner::AbstractString)
    inner = strip(String(inner))
    isempty(inner) && return false
    parts = String.(split(inner))
    return any(!isempty, parts)
end

"""Rule 1: exactly one literal non-empty assign; no clear, no read -a, no second assign."""
function _dogfood_always_non_empty_constant_names(
        lines::Vector{SubString{String}},
        required_constants::Dict{String, String},
    )
    assigns = Dict{String, Vector{Pair{Int, Bool}}}() # lineno, nonempty
    reads = Set{String}()
    clears = Set{String}()
    lineno = 1
    while lineno <= length(lines)
        raw = lines[lineno]
        line = String(raw)
        stripped = strip(line)
        if stripped == "" || startswith(stripped, "#")
            lineno += 1
            continue
        end
        for m in eachmatch(_READ_ARRAY_ASSIGN, line)
            push!(reads, String(m.captures[1]))
        end
        rm = match(Regex(raw"\bread\b\s+(?:-[^\s]+\s+)+([A-Za-z_][A-Za-z0-9_]*)\b"), line)
        if rm !== nothing
            name = String(rm.captures[1])
            _line_fills_array_via_read(line, name) && push!(reads, name)
        end
        if (m = match(_ARRAY_CLEAR_ASSIGN, line)) !== nothing
            push!(clears, String(m.captures[1]))
        end
        if (m = match(r"^\s*([A-Za-z_][A-Za-z0-9_]*)\s*=\s*\(", line)) !== nothing
            name = String(m.captures[1])
            if (sm = match(_LITERAL_ARRAY_ASSIGN, line)) !== nothing
                nonempty = _literal_array_nonempty(String(sm.captures[2]))
                push!(get!(assigns, name, Pair{Int, Bool}[]), lineno => nonempty)
                lineno += 1
                continue
            end
            body = IOBuffer()
            end_ln = lineno
            while end_ln <= length(lines)
                chunk = String(lines[end_ln])
                if end_ln == lineno
                    after = match(r"^\s*[A-Za-z_][A-Za-z0-9_]*\s*=\s*\((.*)$", chunk)
                    after === nothing && break
                    write(body, after.captures[1])
                else
                    write(body, '\n')
                    write(body, chunk)
                end
                strip(chunk) != ")" && !endswith(strip(chunk), ")") && (end_ln += 1; continue)
                break
            end
            nonempty = _literal_array_nonempty(String(take!(body)))
            push!(get!(assigns, name, Pair{Int, Bool}[]), lineno => nonempty)
            lineno = end_ln + 1
            continue
        end
        lineno += 1
    end
    allowed = Set{String}()
    config_errors = DogfoodArrayExpansionRecord[]
    for name in keys(required_constants)
        reason = required_constants[name]
        entries = get(assigns, name, Pair{Int, Bool}[])
        if length(entries) != 1
            push!(
                config_errors,
                DogfoodArrayExpansionRecord(
                    isempty(entries) ? 0 : first(entries).first,
                    name,
                    "$(name)=(...)",
                    :violation,
                    "always-non-empty constant rule ($(reason)): expected exactly one literal assign, found $(length(entries))",
                ),
            )
            continue
        end
        lone = only(entries)
        if !lone.second
            push!(
                config_errors,
                DogfoodArrayExpansionRecord(
                    lone.first,
                    name,
                    "$(name)=()",
                    :violation,
                    "always-non-empty constant rule ($(reason)): literal assign is empty",
                ),
            )
            continue
        end
        if name in reads
            push!(
                config_errors,
                DogfoodArrayExpansionRecord(
                    lone.first,
                    name,
                    "$(name)=(...)",
                    :violation,
                    "always-non-empty constant rule ($(reason)): array is filled via read -a",
                ),
            )
            continue
        end
        if name in clears
            push!(
                config_errors,
                DogfoodArrayExpansionRecord(
                    lone.first,
                    name,
                    "$(name)=()",
                    :violation,
                    "always-non-empty constant rule ($(reason)): array was cleared or reassigned to empty",
                ),
            )
            continue
        end
        push!(allowed, name)
    end
    return allowed, config_errors
end

const _IF_GENERIC = Regex(raw"^\s*if\b")

function _find_if_fi_regions(lines::Vector{SubString{String}})
    regions = Dict{String, Vector{Tuple{Int, Int}}}()
    stack = Tuple{String, Int, Bool}[] # var, if_line, length_guard?
    for (lineno, raw) in enumerate(lines)
        line = strip(String(raw))
        if (m = match(_IF_ARITH_LENGTH_GUARD, line)) !== nothing ||
                (m = match(_IF_BRACKET_LENGTH_GUARD, line)) !== nothing
            var = String(m.captures[1])
            push!(stack, (var, lineno, true))
            continue
        end
        if match(_IF_GENERIC, line) !== nothing
            push!(stack, ("", lineno, false))
            continue
        end
        if match(r"^\s*fi\b", line) !== nothing
            isempty(stack) && continue
            var, start_ln, is_length = pop!(stack)
            if is_length
                push!(get!(regions, var, Tuple{Int, Int}[]), (start_ln + 1, lineno - 1))
            end
        end
    end
    return regions
end

function _length_assertion_guards(lines::Vector{SubString{String}})
    guards = Dict{String, Set{Int}}()
    for (lineno, raw) in enumerate(lines)
        line = String(raw)
        for m in eachmatch(_ASSERT_LENGTH_GT0, line)
            var = String(m.captures[1])
            push!(get!(guards, var, Set{Int}()), lineno)
        end
    end
    return guards
end

function _var_reassigned_before(lines::Vector{SubString{String}}, var::String, from::Int, to::Int)
    for lineno in from:min(to, length(lines))
        line = String(lines[lineno])
        stripped = strip(line)
        startswith(stripped, "#") && continue
        if occursin(Regex("\\b$var\\b\\s*="), line)
            return true
        end
        _line_fills_array_via_read(line, var) && return true
    end
    return false
end

const _FUNC_START_PAREN = Regex(raw"^([A-Za-z_][A-Za-z0-9_]*)\s*\(\)\s*\{")
const _FUNC_START_KW = Regex(raw"^function\s+([A-Za-z_][A-Za-z0-9_]*)\b")

"""Top-level bash function bodies as (name, start_line, end_line)."""
function _bash_function_regions(lines::Vector{SubString{String}})
    regions = Tuple{String, Int, Int}[]
    stack = Tuple{String, Int, Int}[] # name, start_line, depth_after_open
    depth = 0
    for (lineno, raw) in enumerate(lines)
        line = strip(String(raw))
        if depth == 0
            if (m = match(_FUNC_START_PAREN, line)) !== nothing
                name = String(m.captures[1])
                depth += count('{', line)
                depth -= count('}', line)
                push!(stack, (name, lineno, depth))
                while !isempty(stack) && depth < stack[end][3]
                    n, start_ln, _ = pop!(stack)
                    push!(regions, (n, start_ln, lineno))
                end
                continue
            elseif (m = match(_FUNC_START_KW, line)) !== nothing
                name = String(m.captures[1])
                depth += count('{', line)
                depth -= count('}', line)
                push!(stack, (name, lineno, depth))
                while !isempty(stack) && depth < stack[end][3]
                    n, start_ln, _ = pop!(stack)
                    push!(regions, (n, start_ln, lineno))
                end
                continue
            end
        end
        depth += count('{', line)
        depth -= count('}', line)
        while !isempty(stack) && depth < stack[end][3]
            n, start_ln, _ = pop!(stack)
            push!(regions, (n, start_ln, lineno))
        end
    end
    return regions
end

function _scope_at_line(lineno::Int, regions::Vector{Tuple{String, Int, Int}})
    innermost = nothing
    best_span = typemax(Int)
    for (name, start_ln, end_ln) in regions
        start_ln <= lineno <= end_ln || continue
        span = end_ln - start_ln
        if span < best_span
            best_span = span
            innermost = name
        end
    end
    return innermost === nothing ? :toplevel : String(innermost)
end

function _function_region(
        fname::AbstractString,
        regions::Vector{Tuple{String, Int, Int}},
    )
    for (name, start_ln, end_ln) in regions
        name == fname && return (start_ln, end_ln)
    end
    return nothing
end

function _bash_function_call_lines(lines::Vector{SubString{String}}, regions)
    calls = Dict{String, Set{Int}}()
    def_starts = Dict(name => start for (name, start, _) in regions)
    for (lineno, raw) in enumerate(lines)
        stripped = strip(String(raw))
        (stripped == "" || startswith(stripped, "#")) && continue
        line = String(raw)
        for (fname, start_ln) in def_starts
            startswith(stripped, "$fname()") && continue
            startswith(stripped, "function $fname") && continue
            occursin(Regex("\\b$(fname)\\b"), line) || continue
            push!(get!(calls, fname, Set{Int}()), lineno)
        end
    end
    return calls
end

function _in_length_guard_region(regions, var::String, lineno::Int)
    for (start_ln, end_ln) in get(regions, var, Tuple{Int, Int}[])
        start_ln <= lineno <= end_ln && return true
    end
    return false
end

function _length_assertion_covers(
        guards,
        lines,
        var::String,
        lineno::Int,
        func_regions,
        call_lines,
    )
    guard_lines = get(guards, var, Set{Int}())
    exp_scope = _scope_at_line(lineno, func_regions)
    for g in guard_lines
        g >= lineno && continue
        g_scope = _scope_at_line(g, func_regions)
        if g_scope == exp_scope
            if g_scope == :toplevel
                _var_reassigned_before(lines, var, g + 1, lineno) && continue
                return true
            else
                body = _function_region(String(g_scope), func_regions)
                body === nothing && continue
                start_ln, end_ln = body
                _var_reassigned_before(lines, var, max(g + 1, start_ln), min(lineno, end_ln)) &&
                    continue
                return true
            end
        elseif g_scope == :toplevel && exp_scope != :toplevel
            fname = String(exp_scope)
            body = _function_region(fname, func_regions)
            body === nothing && continue
            fstart, fend = body
            fstart <= g && continue
            callees = get(call_lines, fname, Set{Int}())
            isempty(callees) && continue
            all(c -> c > g, callees) || continue
            _var_reassigned_before(lines, var, g + 1, fstart - 1) && continue
            _var_reassigned_before(lines, var, fstart, min(lineno, fend)) && continue
            return true
        end
    end
    return false
end

function _bash32_plus_guard_on_line(line::AbstractString, var::AbstractString)
    return occursin("\${$var[@]+", line)
end

function _is_length_opcode(line::AbstractString, offset::Int)
    offset > 2 || return false
    return line[offset + 1] == '#'
end

function dogfood_shell_array_guard_audit(
        script_text::AbstractString;
        required_nonempty_constants::Dict{String, String} = _DOGFOOD_ALWAYS_NON_EMPTY_CONSTANTS,
    )
    lines = split(script_text, '\n')
    const_names, config_errors =
        _dogfood_always_non_empty_constant_names(lines, required_nonempty_constants)
    regions = _find_if_fi_regions(lines)
    assertions = _length_assertion_guards(lines)
    func_regions = _bash_function_regions(lines)
    call_lines = _bash_function_call_lines(lines, func_regions)
    records = DogfoodArrayExpansionRecord[]
    append!(records, config_errors)
    for (lineno, raw) in enumerate(lines)
        stripped = strip(String(raw))
        (stripped == "" || startswith(stripped, "#")) && continue
        line = String(raw)
        for m in eachmatch(_QUOTED_ARRAY_ALL, line)
            _push_expansion_record!(
                records,
                const_names,
                regions,
                assertions,
                lines,
                func_regions,
                call_lines,
                lineno,
                line,
                String(m.captures[1]),
                String(m.match),
                true,
            )
        end
        for m in eachmatch(_UNQUOTED_ARRAY_ALL, line)
            offset = m.offset
            _is_length_opcode(line, offset) && continue
            endpos = offset + lastindex(m.match) - 1
            offset > 1 &&
                line[offset - 1] == '"' &&
                endpos < length(line) &&
                line[endpos + 1] == '"' && continue
            _push_expansion_record!(
                records,
                const_names,
                regions,
                assertions,
                lines,
                func_regions,
                call_lines,
                lineno,
                line,
                String(m.captures[1]),
                String(m.match),
                false,
            )
        end
    end
    violations = filter(r -> r.status == :violation, records)
    return violations, records
end

function _push_expansion_record!(
        records,
        const_names,
        regions,
        assertions,
        lines,
        func_regions,
        call_lines,
        lineno,
        line,
        var,
        snippet,
        quoted,
    )
    if _bash32_plus_guard_on_line(line, var)
        reason = quoted ?
            "explicit \${$var[@]+\"\\\${$var[@]}\"} guard" :
            "explicit \${$var[@]+...} guard"
        push!(records, DogfoodArrayExpansionRecord(lineno, var, snippet, :ok_guard, reason))
        return
    end
    if var in const_names
        push!(
            records,
            DogfoodArrayExpansionRecord(
                lineno,
                var,
                snippet,
                :non_empty_constant,
                "always-non-empty literal array $(var)",
            ),
        )
        return
    end
    if _in_length_guard_region(regions, var, lineno)
        push!(
            records,
            DogfoodArrayExpansionRecord(
                lineno,
                var,
                snippet,
                :length_guard,
                "inside if ((\${#$var[@]} > 0)) or if [[ \${#$var[@]} -gt 0 ]] body",
            ),
        )
        return
    end
    if _length_assertion_covers(assertions, lines, var, lineno, func_regions, call_lines)
        push!(
            records,
            DogfoodArrayExpansionRecord(
                lineno,
                var,
                snippet,
                :length_guard,
                "after [[ \${#$var[@]} -gt 0 ]] fail-closed assertion",
            ),
        )
        return
    end
    kind = quoted ? "quoted" : "bare"
    return push!(
        records,
        DogfoodArrayExpansionRecord(
            lineno,
            var,
            snippet,
            :violation,
            "$kind \${$var[@]} without bash 3.2 set -u guard",
        ),
    )
end

function dogfood_shell_array_guard_violations(script_path::AbstractString)
    text = read(script_path, String)
    viol, _ = dogfood_shell_array_guard_audit(text)
    return viol
end

"""Which arrays satisfy rule 1 on this script text (for tests and PR reporting)."""
function dogfood_always_non_empty_constant_audit(
        script_text::AbstractString;
        required_nonempty_constants::Dict{String, String} = _DOGFOOD_ALWAYS_NON_EMPTY_CONSTANTS,
    )
    lines = split(script_text, '\n')
    names, errs = _dogfood_always_non_empty_constant_names(lines, required_nonempty_constants)
    return sort(collect(names)), errs
end
