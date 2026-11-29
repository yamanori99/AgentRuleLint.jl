# Minimal [compat] julia lower-bound parser (Pkg semver_spec semantics for supported forms).

const _COMPAT_VERSION = raw"v?([0-9]+?)(?:\.([0-9]+?))?(?:\.([0-9]+?))?"
const _COMPAT_VER_SEMVER = Regex("^([~^]?)?$(_COMPAT_VERSION)\$")
const _COMPAT_VER_INEQ =
    Regex("^((?:≥\\s*)|(?:>=\\s*)|(?:=\\s*)|(?:<\\s*)|(?:=\\s*))v?$(_COMPAT_VERSION)\$")
const _COMPAT_VER_HYPHEN = Regex(
    "^[\\s]*$(_COMPAT_VERSION)[\\s]*?\\s-\\s[\\s]*?$(_COMPAT_VERSION)[\\s]*\$",
)

struct _CompatClauseResult
    lower::VersionNumber
    upper_bound_only::Bool
end

function _compat_parse_significant(
        c1::Union{Nothing, SubString{String}},
        c2::Union{Nothing, SubString{String}},
        c3::Union{Nothing, SubString{String}},
    )
    c1 === nothing && throw(ArgumentError("invalid version specifier"))
    major = parse(Int, String(c1))
    minor = 0
    patch = 0
    nsign = 1
    if c2 !== nothing
        minor = parse(Int, String(c2))
        nsign = 2
    end
    if c3 !== nothing
        patch = parse(Int, String(c3))
        nsign = 3
    end
    nsign == 3 && major == 0 && minor == 0 && patch == 0 &&
        throw(ArgumentError("invalid version: \"0.0.0\""))
    return major, minor, patch, nsign
end

function _compat_vn_floor(major::Int, minor::Int)::VersionNumber
    return VersionNumber(major, minor, 0)
end

function _compat_semver_clause(m::RegexMatch)
    major, minor, _, _ = _compat_parse_significant(m.captures[2], m.captures[3], m.captures[4])
    return _CompatClauseResult(_compat_vn_floor(major, minor), false)
end

function _compat_inequality_clause(m::RegexMatch)
    typ_cap = m.captures[1]
    typ_cap === nothing && throw(ArgumentError("invalid version specifier"))
    typ = String(typ_cap)
    major, minor, _, _ = _compat_parse_significant(m.captures[2], m.captures[3], m.captures[4])
    if occursin(r"^<\s*$", typ)
        return _CompatClauseResult(VersionNumber(0, 0, 0), true)
    elseif occursin(r"^=\s*$", typ)
        return _CompatClauseResult(_compat_vn_floor(major, minor), false)
    elseif occursin(r"^>=\s*$", typ) || occursin(r"^≥\s*$", typ)
        return _CompatClauseResult(_compat_vn_floor(major, minor), false)
    else
        throw(ArgumentError("invalid prefix $(repr(typ))"))
    end
end

function _compat_hyphen_clause(m::RegexMatch)
    lo_maj, lo_min, _, _ = _compat_parse_significant(m.captures[1], m.captures[2], nothing)
    return _CompatClauseResult(_compat_vn_floor(lo_maj, lo_min), false)
end

function _compat_parse_clause(ver::AbstractString, whole_spec::AbstractString)
    s = String(strip(ver))
    for (rx, f) in (
            (_COMPAT_VER_SEMVER, _compat_semver_clause),
            (_COMPAT_VER_INEQ, _compat_inequality_clause),
            (_COMPAT_VER_HYPHEN, _compat_hyphen_clause),
        )
        m = match(rx, s)
        m === nothing && continue
        return f(m)
    end
    throw(ArgumentError("invalid version specifier: $(repr(whole_spec))"))
end

function lowest_compat_julia_version(spec_str::AbstractString)::VersionNumber
    s = String(strip(spec_str))
    isempty(s) && throw(ArgumentError("invalid version specifier: $(repr(s))"))
    parts = strip.(split(s, ','))
    lows = VersionNumber[]
    upper_only = true
    for part in parts
        clause = _compat_parse_clause(part, s)
        push!(lows, clause.lower)
        clause.upper_bound_only || (upper_only = false)
    end
    upper_only &&
        throw(ArgumentError("upper-bound-only julia compat is not supported: $(repr(s))"))
    isempty(lows) && throw(ArgumentError("empty julia compat spec"))
    return minimum(lows)
end

const _SYNTAX_VERSION_CLI_PATTERN = r"^[0-9]+\.[0-9]+$"

function format_syntax_version(version::VersionNumber)::String
    return "$(version.major).$(version.minor)"
end

function _ensure_juliasyntax_parses_at(version::VersionNumber)
    parseall(PARSER_TREE, "1\n"; version = version, ignore_errors = false, ignore_warnings = true)
    return version
end

function parse_syntax_version_cli(raw::AbstractString)::VersionNumber
    s = String(strip(raw))
    match(_SYNTAX_VERSION_CLI_PATTERN, s) === nothing &&
        throw(ConfigError("invalid --syntax-version '$raw' (expected MAJOR.MINOR, e.g. 1.11)"))
    parts = split(s, '.'; limit = 2)
    major = parse(Int, parts[1])
    minor = parse(Int, parts[2])
    version = VersionNumber(major, minor, 0)
    try
        return _ensure_juliasyntax_parses_at(version)
    catch err
        err isa InterruptException && rethrow()
        throw(ConfigError("invalid --syntax-version '$raw' (JuliaSyntax cannot parse at $s)"))
    end
end

function _compat_julia_spec_from_project(project_path::AbstractString)
    isfile(project_path) || return nothing
    local raw
    try
        raw = TOML.parsefile(project_path)
    catch err
        err isa InterruptException && rethrow()
        throw(ConfigError("TOML parse error in $project_path: $(format_error(err))"))
    end
    compat = get(raw, "compat", nothing)
    compat === nothing && return nothing
    compat isa Dict || throw(ConfigError("malformed [compat] in $project_path: expected table"))
    haskey(compat, "julia") || return nothing
    spec = compat["julia"]
    spec isa AbstractString || throw(ConfigError("expected string for [compat] julia in $project_path"))
    return String(spec)
end

function resolve_target_syntax_version(
        root::AbstractString;
        cli_syntax_version::Union{Nothing, String} = nothing,
    )
    if cli_syntax_version !== nothing
        version = parse_syntax_version_cli(cli_syntax_version)
        return version, SyntaxVersionSource.CLI
    end
    project_path = joinpath(abspath(String(root)), "Project.toml")
    spec = _compat_julia_spec_from_project(project_path)
    if spec === nothing
        version = VersionNumber(VERSION.major, VERSION.minor, 0)
        return version, SyntaxVersionSource.RUNNING
    end
    isempty(strip(spec)) &&
        throw(ConfigError("invalid [compat] julia in $project_path: empty spec"))
    try
        version = lowest_compat_julia_version(spec)
        return _ensure_juliasyntax_parses_at(version), SyntaxVersionSource.COMPAT
    catch err
        err isa ConfigError && rethrow()
        err isa InterruptException && rethrow()
        throw(ConfigError("invalid [compat] julia in $project_path: $(repr(spec))"))
    end
end
