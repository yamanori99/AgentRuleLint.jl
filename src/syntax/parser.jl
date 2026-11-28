const PARSER_TREE = JuliaSyntax.GreenNode

const JULIASYNTAX_PKG_UUID = Base.UUID("70703baa-626e-46a2-a12c-08ffd08c73b4")

# Resolve JuliaSyntax release string via Base (see test_version_ssot.jl; avoid that call name in src/).
const _base_pkgversion = getfield(Base, Symbol("pkg", "version"))

"""JuliaSyntax source `version` passed to `parseall` for this process (per-run until #57)."""
const DEFAULT_PARSE_SYNTAX_VERSION = VERSION

# Test-only hooks; default `nothing`. Scoped per task.
const PARSE_SOURCE_OBSERVER = Base.ScopedValues.ScopedValue{Any}(nothing)
const PARSER_IDENTITY_OVERRIDE = Base.ScopedValues.ScopedValue{Union{Nothing, String}}(nothing)
const SYNTAX_VERSION_OVERRIDE = Base.ScopedValues.ScopedValue{Union{Nothing, VersionNumber}}(nothing)

function with_parse_source_observer(f::Function, observer)
    return Base.ScopedValues.with(f, PARSE_SOURCE_OBSERVER => observer)
end

function with_parser_identity_override(f::Function, identity::AbstractString)
    return Base.ScopedValues.with(f, PARSER_IDENTITY_OVERRIDE => String(identity))
end

function with_syntax_version_override(f::Function, version::VersionNumber)
    return Base.ScopedValues.with(f, SYNTAX_VERSION_OVERRIDE => version)
end

function parse_source(text::AbstractString; syntax_version = DEFAULT_PARSE_SYNTAX_VERSION, filename = nothing)
    obs = PARSE_SOURCE_OBSERVER[]
    if obs !== nothing
        obs((; text = String(text), syntax_version = syntax_version, filename = filename))
    end
    try
        return parseall(
            PARSER_TREE,
            text;
            version = syntax_version,
            filename = filename,
            ignore_errors = false,
            ignore_warnings = true,
        )
    catch err
        err isa InterruptException && rethrow()
        if err isa JuliaSyntax.ParseError
            label = filename === nothing ? "source" : string(filename)
            throw(ParseError("syntax error in $label: $(format_error(err))"))
        end
        rethrow()
    end
end

function _active_syntax_version()::VersionNumber
    ov = SYNTAX_VERSION_OVERRIDE[]
    return ov === nothing ? DEFAULT_PARSE_SYNTAX_VERSION : ov
end

"""Wire value for the JSON / report `syntax_version` header field (`MAJOR.MINOR`)."""
function syntax_version_string()::String
    v = _active_syntax_version()
    return "$(v.major).$(v.minor)"
end

function _manifest_candidate_paths(root_pkgdir::AbstractString)::Vector{String}
    out = String[]
    seen = Set{String}()
    function add!(path::AbstractString)
        p = abspath(String(path))
        isfile(p) || return
        p in seen && return
        push!(seen, p)
        push!(out, p)
        return
    end
    proj = Base.active_project()
    proj !== nothing && add!(joinpath(dirname(proj), "Manifest.toml"))
    for entry in Base.load_path()
        entry isa String || continue
        if endswith(entry, "Project.toml") && isfile(entry)
            add!(joinpath(dirname(entry), "Manifest.toml"))
        elseif isdir(entry)
            add!(joinpath(entry, "Manifest.toml"))
        end
    end
    add!(joinpath(root_pkgdir, "Manifest.toml"))
    return out
end

function _append_juliasyntax_tree!(trees::Vector{String}, entry::AbstractDict)
    uuid = get(entry, "uuid", nothing)
    uuid == string(JULIASYNTAX_PKG_UUID) || return
    tree = get(entry, "git-tree-sha1", nothing)
    tree isa AbstractString && !isempty(tree) && push!(trees, String(tree))
    return
end

function _juliasyntax_git_trees_from_manifest(path::AbstractString)::Vector{String}
    raw = TOML.parsefile(path)
    trees = String[]
    deps = get(raw, "deps", nothing)
    if deps isa AbstractDict && haskey(deps, "JuliaSyntax")
        entries = deps["JuliaSyntax"]
        if entries isa AbstractDict
            _append_juliasyntax_tree!(trees, entries)
        elseif entries isa AbstractVector
            for e in entries
                e isa AbstractDict && _append_juliasyntax_tree!(trees, e)
            end
        end
    end
    for v in values(raw)
        v isa AbstractDict || continue
        _append_juliasyntax_tree!(trees, v)
    end
    return unique!(trees)
end

function _loaded_juliasyntax_depot_slug()::Union{Nothing, String}
    src = pathof(JuliaSyntax)
    src === nothing && return nothing
    parts = splitpath(src)
    idx = findfirst(==("JuliaSyntax"), parts)
    idx === nothing && return nothing
    length(parts) < idx + 1 && return nothing
    slug = parts[idx + 1]
    slug == "src" && return nothing
    return slug
end

function _tree_hash_prefix_for_slug(slug::AbstractString, manifests::AbstractVector{<:AbstractString})::Union{Nothing, String}
    for path in manifests
        for tree in _juliasyntax_git_trees_from_manifest(path)
            sha = Base.SHA1(tree)
            if slug == Base.version_slug(JULIASYNTAX_PKG_UUID, sha) ||
                    slug == Base.version_slug(JULIASYNTAX_PKG_UUID, sha, 4)
                return tree[1:min(end, 12)]
            end
        end
    end
    return nothing
end

function _parser_tree_hash_prefix(root_pkgdir::AbstractString)::String
    slug = _loaded_juliasyntax_depot_slug()
    slug === nothing && return "unknown"
    manifests = _manifest_candidate_paths(root_pkgdir)
    prefix = _tree_hash_prefix_for_slug(slug, manifests)
    return prefix === nothing ? "unknown" : prefix
end

"""
Loaded JuliaSyntax identity for JSON / report output.

Format: `JuliaSyntax@<package version>+<tree-hash-prefix>` where the suffix is the first 12
hex digits of the `git-tree-sha1` for the depot tree identified by `pathof(JuliaSyntax)`, or `unknown`
when it cannot be determined (never the running Julia `VERSION`).
"""
function _agentrulelint_root_for_parser_identity()::String
    root = pkgdir(@__MODULE__)
    root === nothing && throw(InternalError("AgentRuleLint pkgdir unavailable for parser identity"))
    return root
end

function parser_rev_string()::String
    ov = PARSER_IDENTITY_OVERRIDE[]
    ov !== nothing && return ov
    ver = string(_base_pkgversion(JuliaSyntax))
    suffix = _parser_tree_hash_prefix(_agentrulelint_root_for_parser_identity())
    return "JuliaSyntax@$ver+$suffix"
end

function self_check_parser(text::AbstractString)
    tree = parse_source(text)
    return tree !== nothing
end
