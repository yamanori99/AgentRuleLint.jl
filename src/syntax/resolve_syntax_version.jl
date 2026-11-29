# Semver compat parsing uses Julia's stdlib Pkg/Versions.jl (same as Pkg.Versions.semver_spec).
const _STDLIB_PKG_VERSIONS = joinpath(Sys.STDLIB, "Pkg", "src", "Versions.jl")
const _SEMVER_SPEC_FN = Ref{Any}(nothing)

function _stdlib_semver_spec(spec_str::AbstractString)
    if _SEMVER_SPEC_FN[] === nothing
        isfile(_STDLIB_PKG_VERSIONS) ||
            throw(InternalError("stdlib Pkg Versions.jl missing: $_STDLIB_PKG_VERSIONS"))
        mod = Module()
        Base.include(mod, _STDLIB_PKG_VERSIONS)
        _SEMVER_SPEC_FN[] =
            Base.invokelatest(getfield, Base.invokelatest(getfield, mod, :Versions), :semver_spec)
    end
    return Base.invokelatest(_SEMVER_SPEC_FN[], String(strip(spec_str)))
end

const _SYNTAX_VERSION_CLI_PATTERN = r"^[0-9]+\.[0-9]+$"

function format_syntax_version(version::VersionNumber)::String
    return "$(version.major).$(version.minor)"
end

function _version_bound_to_number(b)
    t = b.t
    return VersionNumber(t[1], t[2], 0)
end

function _lowest_compat_julia_version(spec_str::AbstractString)::VersionNumber
    spec = _stdlib_semver_spec(spec_str)
    isempty(spec.ranges) &&
        throw(ArgumentError("empty julia compat spec"))
    lows = [_version_bound_to_number(r.lower) for r in spec.ranges]
    lo = minimum(lows)
    return VersionNumber(lo.major, lo.minor, 0)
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
    raw = TOML.parsefile(project_path)
    compat = get(raw, "compat", nothing)
    compat isa Dict || return nothing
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
        version = _lowest_compat_julia_version(spec)
        return _ensure_juliasyntax_parses_at(version), SyntaxVersionSource.COMPAT
    catch err
        err isa ConfigError && rethrow()
        err isa InterruptException && rethrow()
        throw(ConfigError("invalid [compat] julia in $project_path: $(repr(spec))"))
    end
end
