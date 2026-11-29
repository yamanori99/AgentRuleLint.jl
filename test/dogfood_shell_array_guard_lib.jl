# Static audit: scripts/dogfood.sh array @-expansions safe under bash 3.2 + set -u.

const _QUOTED_ARRAY_ALL = Regex(raw"\"\$\{([A-Za-z_][A-Za-z0-9_]*)\[@\]\}\"")
const _UNQUOTED_ARRAY_ALL = Regex(raw"\$\{([A-Za-z_][A-Za-z0-9_]*)\[@\]\}")
const _ARRAY_DEF_ONELINE = Regex(raw"^\s*([A-Za-z_][A-Za-z0-9_]*)\=\((.*)\)\s*$")
const _ARRAY_DEF_OPEN = Regex(raw"^\s*([A-Za-z_][A-Za-z0-9_]*)\=\(\s*$")
const _ARRAY_DEF_OPEN_INLINE = Regex(raw"^\s*([A-Za-z_][A-Za-z0-9_]*)\=\((.*)$")
const _LENGTH_IF_ARITH =
    Regex(raw"if\s*\(\(\s*\$\{#([A-Za-z_][A-Za-z0-9_]*)\[@\]\}\s*>\s*0\s*\)\)\s*;\s*then\b")
const _LENGTH_IF_TEST =
    Regex(raw"if\s*\[\[\s*\$\{#([A-Za-z_][A-Za-z0-9_]*)\[@\]\}\s*-gt\s+0\s*\]\]\s*;\s*then\b")
const _LENGTH_DIE_GUARD =
    Regex(raw"\[\[\s*\$\{#([A-Za-z_][A-Za-z0-9_]*)\[@\]\}\s*-gt\s+0\s*\]\]\s*\|\|")

function _regex_escape(s::AbstractString)
    return replace(s, r"([\[\]\\^$.*+?(){}|])" => s"\\\1")
end

"""Listed always-non-empty arrays: name => reason (condition verified from the script)."""
function _dogfood_always_nonempty_array_specs()::Vector{Pair{String, String}}
    return [
        "ALLOWED_FORMATS" => "wire names for OutputFormat (single non-empty literal assignment)",
        "OUTPUT_ARTIFACTS" => "artifact basenames under OUTPUT_DIR (single non-empty literal assignment)",
    ]
end

struct DogfoodArrayExpansionRecord
    line::Int
    var::String
    snippet::String
    status::Symbol
    reason::String
end

function _is_length_not_wordspec(line::AbstractString, offset::Int)
    offset > 2 || return false
    return line[offset + 1] == '#'
end

function _bash32_guard_on_line(line::AbstractString, var::AbstractString)
    return occursin("\${$var[@]+", line)
end

function _array_write_patterns(var::AbstractString)
    e = _regex_escape(var)
    return [
        Regex(e * raw"\s*\+="),
        Regex(e * raw"\[[^]]+\]\s*="),
        Regex(raw"(?<![=#])\b" * e * raw"\s*="),
        Regex(raw"\bread\b[^#;\n|&]*" * e),
        Regex(raw"\bmapfile\b[^#;\n|&]*" * e),
        Regex(raw"\bunset\b[^#;\n|&]*" * e),
        Regex(raw"\bdeclare\b[^#;\n|&]*" * e),
        Regex(raw"\blocal\b[^#;\n|&]*" * e),
        Regex(raw"printf\s+-v\s+" * e),
        Regex(raw"\beval\b[^#;\n|&]*" * e),
    ]
end

function _literal_elements_nonempty(inner::AbstractString)
    tokens = filter(!isempty, split(strip(String(inner))))
    return !isempty(tokens)
end

"""Fail with message if `var` is not always non-empty per script shape."""
function _count_array_def_starts(var::AbstractString, lines::Vector{SubString{String}})
    n = 0
    for raw in lines
        line = strip(String(raw))
        matched = false
        for rx in (_ARRAY_DEF_ONELINE, _ARRAY_DEF_OPEN, _ARRAY_DEF_OPEN_INLINE)
            m = match(rx, line)
            if m !== nothing && String(m.captures[1]) == var
                matched = true
                break
            end
        end
        matched && (n += 1)
    end
    return n
end

function _collect_array_def_literal(var::AbstractString, lines::Vector{SubString{String}})
    parts = String[]
    def_start = 0
    for (lineno, raw) in enumerate(lines)
        line = strip(String(raw))
        if def_start == 0
            m1 = match(_ARRAY_DEF_ONELINE, line)
            if m1 !== nothing && String(m1.captures[1]) == var
                return (lineno, lineno, String(m1.captures[2]))
            end
            m2 = match(_ARRAY_DEF_OPEN, line)
            if m2 !== nothing && String(m2.captures[1]) == var
                def_start = lineno
                continue
            end
            m3 = match(_ARRAY_DEF_OPEN_INLINE, line)
            if m3 !== nothing && String(m3.captures[1]) == var
                def_start = lineno
                inner = String(m3.captures[2])
                if endswith(inner, ")")
                    return (lineno, lineno, chop(inner, head = 0, tail = 1))
                end
                push!(parts, inner)
                continue
            end
        else
            if endswith(line, ")")
                body = strip(chop(line, head = 0, tail = 1))
                !isempty(body) && push!(parts, body)
                return (def_start, lineno, join(parts, " "))
            end
            push!(parts, line)
        end
    end
    return (0, 0, "")
end

function dogfood_verify_always_nonempty_array(script_text::AbstractString, var::AbstractString)
    lines = split(script_text, '\n'; keepempty = false)
    write_patterns = _array_write_patterns(var)
    e = _regex_escape(var)
    read_only = Regex(raw"\$\{#" * e * raw"\[@\]\}|\$\{" * e * raw"\[@\]\}")
    def_count = _count_array_def_starts(var, lines)
    def_count != 1 &&
        return "scripts/dogfood.sh: expected exactly one $(var)=( definition, found $def_count"
    def_start, def_end, def_inner = _collect_array_def_literal(var, lines)
    def_start == 0 &&
        return "scripts/dogfood.sh: expected exactly one $(var)=( definition, found 0"
    for (lineno, raw) in enumerate(lines)
        if def_start <= lineno <= def_end
            continue
        end
        occursin(var, raw) || continue
        line = strip(String(raw))
        for pat in write_patterns
            if occursin(pat, line)
                return "scripts/dogfood.sh:$(lineno): array $(var) must have exactly one literal non-empty assignment (forbidden write): $(strip(raw))"
            end
        end
        remainder = replace(strip(String(raw)), read_only => "")
        if occursin(var, remainder)
            return "scripts/dogfood.sh:$(lineno): every $(var) mention must be read-only expansion or the one definition line: $(strip(raw))"
        end
    end
    if !_literal_elements_nonempty(def_inner)
        return "scripts/dogfood.sh:$(def_start): $(var)=(...) must list at least one literal element"
    end
    return nothing
end

function _dogfood_always_nonempty_verified(script_text::AbstractString)
    ok = Set{String}()
    reasons = Dict{String, String}()
    for spec in _dogfood_always_nonempty_array_specs()
        var, reason = first(spec), last(spec)
        err = dogfood_verify_always_nonempty_array(script_text, var)
        if err === nothing
            push!(ok, var)
            reasons[var] = String(reason)
        end
    end
    return ok, reasons
end

function _reassign_in_line(line::AbstractString, var::AbstractString)
    stripped = strip(line)
    e = _regex_escape(var)
    occursin(Regex("^" * e * raw"\=\("), stripped) && return true
    occursin(Regex(raw"\bread\s+-[^#;\n|&]*\s+-a\s+" * e * raw"\b"), line) && return true
    occursin(Regex(raw"\blocal\s+-a\s+" * e * raw"\="), line) && return true
    return false
end

"""Regions (inclusive line ranges) where `var` length is known >0 before expansion."""
function _length_guarded_lines(script_text::AbstractString)
    lines = split(script_text, '\n')
    guarded = Dict{String, Set{Int}}()
    # if/fi blocks for length tests
    stack = Vector{Tuple{String, Int}}() # (var, if_lineno)
    depth = 0
    die_assert = Dict{String, Int}() # var => line after which expansions are safe until reassign
    for (lineno, raw) in enumerate(lines)
        line = String(raw)
        if occursin(_LENGTH_IF_ARITH, line) || occursin(_LENGTH_IF_TEST, line)
            for rx in (_LENGTH_IF_ARITH, _LENGTH_IF_TEST)
                m = match(rx, line)
                if m !== nothing
                    push!(stack, (String(m.captures[1]), lineno))
                    depth += 1
                    break
                end
            end
        elseif occursin(r"^\s*fi\s*(\s*#.*)?$", line)
            if !isempty(stack)
                var, if_ln = pop!(stack)
                guarded_var = get!(guarded, var, Set{Int}())
                for ln in (if_ln + 1):(lineno - 1)
                    push!(guarded_var, ln)
                end
            end
        end
        for m in eachmatch(_LENGTH_DIE_GUARD, line)
            var = String(m.captures[1])
            die_assert[var] = lineno
        end
        for (var, assert_ln) in collect(pairs(die_assert))
            _reassign_in_line(line, var) && delete!(die_assert, var)
        end
    end
    for (var, assert_ln) in die_assert
        guarded_var = get!(guarded, var, Set{Int}())
        for (lineno, raw) in enumerate(lines)
            lineno <= assert_ln && continue
            _reassign_in_line(String(raw), var) && break
            push!(guarded_var, lineno)
        end
    end
    return guarded
end

function _expansion_allowed(
        lineno::Int,
        var::String,
        always_ok::Set{String},
        always_reasons::Dict{String, String},
        length_guarded::Dict{String, Set{Int}},
        line::AbstractString,
    )
    if _bash32_guard_on_line(line, var)
        return :ok_guard, "same-line \${$var[@]+...} guard present"
    end
    if var in always_ok
        return :always_nonempty, always_reasons[var]
    end
    lg = get(length_guarded, var, Set{Int}())
    if lineno in lg
        return :length_guard, "expansion inside length-guarded block for $var"
    end
    return :violation, "bare \${$var[@]} without bash 3.2 set -u guard"
end

function dogfood_shell_array_guard_audit(script_text::AbstractString)
    always_ok, always_reasons = _dogfood_always_nonempty_verified(script_text)
    nonempty_errors = String[]
    for spec in _dogfood_always_nonempty_array_specs()
        var = first(spec)
        err = dogfood_verify_always_nonempty_array(script_text, var)
        err !== nothing && push!(nonempty_errors, err)
    end
    length_guarded = _length_guarded_lines(script_text)
    lines = split(script_text, '\n')
    records = DogfoodArrayExpansionRecord[]
    for (lineno, raw) in enumerate(lines)
        stripped = strip(String(raw))
        (stripped == "" || startswith(stripped, "#")) && continue
        line = String(raw)
        for m in eachmatch(_QUOTED_ARRAY_ALL, line)
            var = String(m.captures[1])
            snippet = String(m.match)
            status, reason = _expansion_allowed(
                lineno,
                var,
                always_ok,
                always_reasons,
                length_guarded,
                line,
            )
            if status == :violation
                reason = "quoted \${$var[@]} without bash 3.2 set -u guard"
            end
            push!(records, DogfoodArrayExpansionRecord(lineno, var, snippet, status, reason))
        end
        for m in eachmatch(_UNQUOTED_ARRAY_ALL, line)
            offset = m.offset
            _is_length_not_wordspec(line, offset) && continue
            var = String(m.captures[1])
            snippet = String(m.match)
            status, reason = _expansion_allowed(
                lineno,
                var,
                always_ok,
                always_reasons,
                length_guarded,
                line,
            )
            push!(records, DogfoodArrayExpansionRecord(lineno, var, snippet, status, reason))
        end
    end
    violations = filter(r -> r.status == :violation, records)
    if !isempty(nonempty_errors)
        for msg in nonempty_errors
            push!(
                violations,
                DogfoodArrayExpansionRecord(
                    0,
                    "",
                    "",
                    :violation,
                    msg,
                ),
            )
        end
    end
    return violations, records
end

function dogfood_shell_array_guard_violations(script_path::AbstractString)
    text = read(script_path, String)
    viol, _ = dogfood_shell_array_guard_audit(text)
    return viol
end
