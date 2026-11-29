# Test-only schema contract classifier and SemVer gate (#111). Not loaded from src/.

using JSON

"""Single classified change between two JSON Schema snapshots."""
struct SchemaContractChange
    path::String
    compatible::Bool
    reason::String
end

@enum SchemaContractDirection SCHEMA_INPUT SCHEMA_OUTPUT

"""Explicit variance per pinned schema file; anything else is fail-closed."""
const SCHEMA_CONTRACT_FILE_DIRECTION = Dict{String, SchemaContractDirection}(
    "schemas/config.schema.json" => SCHEMA_INPUT,
    "schemas/check-jsonl.schema.json" => SCHEMA_OUTPUT,
)

const _SCHEMA_CONTRACT_DIR = "schemas"
const _FINGERPRINTS_REL = "src/fingerprints.jl"
const _PROJECT_REL = "Project.toml"

const _DOCUMENTATION_NODE_KEYS = Set(["description", "title", "\$comment"])

_schema_object(x) = x isa Dict{String, Any}

function _json_dict(text::AbstractString)
    return JSON.parse(String(text); dicttype = Dict{String, Any})
end

function schema_contract_direction(rel::AbstractString)
    return get(SCHEMA_CONTRACT_FILE_DIRECTION, String(rel), nothing)
end

function _type_set(node::Dict{String, Any})
    t = get(node, "type", nothing)
    t === nothing && return Set{String}()
    t isa AbstractString && return Set([String(t)])
    t isa AbstractVector && return Set(String.(t))
    return Set{String}()
end

function _enum_set(node::Dict{String, Any})
    e = get(node, "enum", nothing)
    e === nothing && return Set{Any}()
    return Set(e)
end

function _properties_dict(node::Dict{String, Any})
    p = get(node, "properties", nothing)
    p === nothing && return Dict{String, Any}()
    _schema_object(p) || return Dict{String, Any}()
    return p
end

function _required_set(node::Dict{String, Any})
    r = get(node, "required", nothing)
    r === nothing && return Set{String}()
    r isa AbstractVector || return Set{String}()
    return Set(String.(r))
end

function _json_pointer_join(base::AbstractString, segment::AbstractString)
    base == "/" && return "/$segment"
    return "$(String(base))/$segment"
end

function _push_change!(out::Vector{SchemaContractChange}, path::String, compatible::Bool, reason::String)
    push!(out, SchemaContractChange(String(path), compatible, String(reason)))
    return nothing
end

function _json_nodes_equal_ignoring_documentation(old, new)
    old == new && return true
    if _schema_object(old) && _schema_object(new)
        old_keys = Set(keys(old))
        new_keys = Set(keys(new))
        for k in union(old_keys, new_keys)
            k in _DOCUMENTATION_NODE_KEYS && continue
            ok = get(old, k, missing)
            nk = get(new, k, missing)
            ok === nk && continue
            if ok === missing || nk === missing
                return false
            end
            _json_nodes_equal_ignoring_documentation(ok, nk) || return false
        end
        return true
    end
    old isa AbstractVector && new isa AbstractVector || return false
    length(old) == length(new) || return false
    for (a, b) in zip(old, new)
        _json_nodes_equal_ignoring_documentation(a, b) || return false
    end
    return true
end

function _compare_type!(out::Vector{SchemaContractChange}, path::String, old::Dict, new::Dict)
    ot, nt = _type_set(old), _type_set(new)
    ot == nt && return nothing
    if isempty(ot) != isempty(nt)
        _push_change!(out, path, false, "type changed")
        return nothing
    end
    if nt ⊆ ot && ot != nt
        _push_change!(out, path, false, "type narrowed")
    else
        _push_change!(out, path, false, "type changed")
    end
    return nothing
end

function _compare_enum!(out::Vector{SchemaContractChange}, path::String, old::Dict, new::Dict)
    oe, ne = _enum_set(old), _enum_set(new)
    oe == ne && return nothing
    for v in setdiff(oe, ne)
        _push_change!(out, path, false, "enum value removed: $(repr(v))")
    end
    for v in setdiff(ne, oe)
        _push_change!(out, path, true, "enum value added: $(repr(v))")
    end
    return nothing
end

const _RECOGNIZED_NODE_KEYS = Set(
    [
        "type",
        "properties",
        "required",
        "enum",
        "items",
        "\$defs",
        "description",
        "title",
        "\$comment",
        "\$schema",
        "\$id",
        "additionalProperties",
        "pattern",
        "const",
        "minimum",
        "maximum",
        "minItems",
        "maxItems",
        "allOf",
        "anyOf",
        "oneOf",
    ]
)

function _classify_required_added!(
        out::Vector{SchemaContractChange},
        path::String,
        k::String,
        direction::SchemaContractDirection,
    )
    if direction == SCHEMA_INPUT
        _push_change!(out, path, false, "required property added: $k")
    else
        _push_change!(out, path, true, "required property added: $k")
    end
    return nothing
end

function _classify_required_removed!(
        out::Vector{SchemaContractChange},
        path::String,
        k::String,
        direction::SchemaContractDirection,
    )
    if direction == SCHEMA_INPUT
        _push_change!(out, path, true, "required property removed (optional): $k")
    else
        _push_change!(out, path, false, "required property removed: $k")
    end
    return nothing
end

"""
    classify_json_schema_diff(old, new, path="/"; direction=SCHEMA_INPUT) -> Vector{SchemaContractChange}

Deterministic fail-closed diff between two JSON Schema object nodes.
`direction` is input (config) or output (JSONL) variance for required-field rules.
"""
function classify_json_schema_diff(
        old::Dict{String, Any},
        new::Dict{String, Any},
        path::AbstractString = "/";
        direction::SchemaContractDirection = SCHEMA_INPUT,
    )
    out = SchemaContractChange[]
    path = String(path)

    old == new && return out
    _json_nodes_equal_ignoring_documentation(old, new) && return out

    _compare_type!(out, path, old, new)
    _compare_enum!(out, path, old, new)

    old_req, new_req = _required_set(old), _required_set(new)
    for k in setdiff(new_req, old_req)
        _classify_required_added!(out, path, k, direction)
    end
    for k in setdiff(old_req, new_req)
        _classify_required_removed!(out, path, k, direction)
    end

    old_props, new_props = _properties_dict(old), _properties_dict(new)
    for k in setdiff(Set(keys(old_props)), Set(keys(new_props)))
        _push_change!(out, _json_pointer_join(path, "properties/$k"), false, "property removed: $k")
    end
    for k in setdiff(Set(keys(new_props)), Set(keys(old_props)))
        subpath = _json_pointer_join(path, "properties/$k")
        if k in new_req
            _classify_required_added!(out, subpath, k, direction)
        else
            _push_change!(out, subpath, true, "optional property added: $k")
        end
    end
    for k in intersect(Set(keys(old_props)), Set(keys(new_props)))
        sub_old, sub_new = old_props[k], new_props[k]
        if sub_old != sub_new
            subpath = _json_pointer_join(path, "properties/$k")
            if _json_nodes_equal_ignoring_documentation(sub_old, sub_new)
                continue
            end
            if _schema_object(sub_old) && _schema_object(sub_new)
                append!(out, classify_json_schema_diff(sub_old, sub_new, subpath; direction))
            else
                _push_change!(out, subpath, false, "property schema changed: $k")
            end
        end
    end

    old_items, new_items = get(old, "items", nothing), get(new, "items", nothing)
    if old_items != new_items
        item_path = _json_pointer_join(path, "items")
        if _json_nodes_equal_ignoring_documentation(old_items, new_items)
            nothing
        elseif _schema_object(old_items) && _schema_object(new_items)
            append!(out, classify_json_schema_diff(old_items, new_items, item_path; direction))
        elseif old_items === nothing && _schema_object(new_items)
            _push_change!(out, item_path, false, "unrecognized schema change at key \"items\"")
        elseif new_items === nothing && _schema_object(old_items)
            _push_change!(out, item_path, false, "unrecognized schema change at key \"items\"")
        elseif old_items != new_items
            _push_change!(out, item_path, false, "unrecognized schema change at key \"items\"")
        end
    end

    old_defs = get(old, "\$defs", Dict{String, Any}())
    new_defs = get(new, "\$defs", Dict{String, Any}())
    if _schema_object(old_defs) && _schema_object(new_defs)
        for k in setdiff(Set(keys(old_defs)), Set(keys(new_defs)))
            _push_change!(
                out,
                _json_pointer_join(path, "\$defs/$k"),
                false,
                "property removed: \$defs/$k",
            )
        end
        for k in setdiff(Set(keys(new_defs)), Set(keys(old_defs)))
            _push_change!(
                out,
                _json_pointer_join(path, "\$defs/$k"),
                true,
                "optional property added: \$defs/$k",
            )
        end
        for k in intersect(Set(keys(old_defs)), Set(keys(new_defs)))
            sub_old, sub_new = old_defs[k], new_defs[k]
            if sub_old == sub_new
                continue
            end
            if _json_nodes_equal_ignoring_documentation(sub_old, sub_new)
                continue
            end
            if _schema_object(sub_old) && _schema_object(sub_new)
                append!(
                    out,
                    classify_json_schema_diff(sub_old, sub_new, _json_pointer_join(path, "\$defs/$k"); direction),
                )
            else
                _push_change!(
                    out,
                    _json_pointer_join(path, "\$defs/$k"),
                    false,
                    "property schema changed: \$defs/$k",
                )
            end
        end
    elseif old_defs != new_defs
        _json_nodes_equal_ignoring_documentation(old_defs, new_defs) ||
            _push_change!(out, path, false, "unrecognized schema change at key \"\$defs\"")
    end

    for k in union(Set(keys(old)), Set(keys(new)))
        k in ("type", "properties", "required", "enum", "items", "\$defs") && continue
        k in _DOCUMENTATION_NODE_KEYS && continue
        ov, nv = get(old, k, missing), get(new, k, missing)
        ov == nv && continue
        if k in _RECOGNIZED_NODE_KEYS
            _push_change!(out, path, false, "schema constraint changed: $k")
        else
            _push_change!(out, path, false, "unrecognized schema change at key $(repr(k))")
        end
    end

    return out
end

function fingerprint_generations(text::AbstractString)
    gens = Set{Int}()
    for m in eachmatch(r"v(\d+):", text)
        push!(gens, parse(Int, m.captures[1]))
    end
    return gens
end

function classify_fingerprint_generation_diff(old_text::AbstractString, new_text::AbstractString)
    old_g = fingerprint_generations(old_text)
    new_g = fingerprint_generations(new_text)
    out = SchemaContractChange[]
    old_g == new_g && return out
    isempty(old_g) && isempty(new_g) && return out
    omax = isempty(old_g) ? 0 : maximum(old_g)
    nmax = isempty(new_g) ? 0 : maximum(new_g)
    if nmax > omax
        _push_change!(out, "/fingerprint-generation", false, "fingerprint generation bumped: v$omax -> v$nmax")
    else
        _push_change!(out, "/fingerprint-generation", false, "fingerprint generation changed: v$omax -> v$nmax")
    end
    return out
end

function classify_schema_file_diff(
        old_obj::Dict{String, Any},
        new_obj::Dict{String, Any},
        rel::AbstractString,
        direction::SchemaContractDirection,
    )
    return classify_json_schema_diff(old_obj, new_obj, "/" * String(rel); direction)
end

function project_version_string(text::AbstractString)
    for line in split(String(text), '\n')
        s = strip(line)
        startswith(s, "version = ") || continue
        m = match(r"version\s*=\s*\"([^\"]+)\"", s)
        m === nothing && error("could not parse Project.toml version")
        return m.captures[1]
    end
    error("could not parse Project.toml version")
end

function minimum_bumped_version(release::VersionNumber, changes::Vector{SchemaContractChange})
    isempty(changes) && return release
    has_breaking = any(!c.compatible for c in changes)
    has_compatible = any(c.compatible for c in changes)
    if has_breaking
        release.major == 0 && return VersionNumber(0, release.minor + 1, 0)
        return VersionNumber(release.major + 1, 0, 0)
    end
    if has_compatible
        release.major == 0 && return VersionNumber(0, release.minor, release.patch + 1)
        return VersionNumber(release.major, release.minor + 1, 0)
    end
    return release
end

function version_meets_schema_contract_bump(
        release::VersionNumber,
        current::VersionNumber,
        changes::Vector{SchemaContractChange},
    )
    required = minimum_bumped_version(release, changes)
    return current >= required, required
end

function git_show_text(read_git_file::Function, repo::AbstractString, ref::AbstractString, rel::AbstractString)
    return read_git_file(repo, "show", "$(String(ref)):$(String(rel))")
end

function git_list_schema_json_files(read_git_file::Function, repo::AbstractString, ref::AbstractString)
    raw = read_git_file(repo, "ls-tree", "-r", "--name-only", String(ref), "--", _SCHEMA_CONTRACT_DIR)
    lines = filter(!isempty, split(strip(raw), '\n'))
    return filter(f -> endswith(f, ".json"), String.(lines))
end

function _semver_tag_body_parseable(body::AbstractString)
    s = strip(String(body))
    isempty(s) && return false
    occursin(r"^[0-9]+(\.[0-9]+)*(-.+)?$", s) || return false
    parse(VersionNumber, s)
    return true
end

function highest_release_tag(read_git_file::Function, repo::AbstractString, head::AbstractString = "HEAD")
    tags_raw = read_git_file(repo, "tag", "-l", "v*", "--merged", String(head), "--sort=-version:refname")
    tags = filter(!isempty, split(strip(tags_raw), '\n'))
    for tag in tags
        tag = strip(String(tag))
        isempty(tag) && continue
        body = replace(tag, r"^v" => "")
        _semver_tag_body_parseable(body) || continue
        return tag
    end
    return nothing
end

function collect_schema_contract_changes(
        read_git_file::Function,
        repo::AbstractString,
        tag::AbstractString,
    )
    old_files = Set(git_list_schema_json_files(read_git_file, repo, tag))
    new_files = Set(git_list_schema_json_files(read_git_file, repo, "HEAD"))
    all_files = union(old_files, new_files)
    changes = SchemaContractChange[]

    for rel in sort!(collect(all_files))
        in_old, in_new = rel in old_files, rel in new_files
        if in_old && !in_new
            _push_change!(changes, "/$rel", false, "schema file removed: $rel")
            continue
        end
        if !in_old && in_new
            _push_change!(changes, "/$rel", false, "schema file added: $rel")
            continue
        end
        direction = schema_contract_direction(rel)
        if direction === nothing
            _push_change!(changes, "/$rel", false, "schema file has no contract direction: $rel")
            continue
        end
        old_text = git_show_text(read_git_file, repo, tag, rel)
        new_text = git_show_text(read_git_file, repo, "HEAD", rel)
        old_text == new_text && continue
        append!(
            changes,
            classify_schema_file_diff(_json_dict(old_text), _json_dict(new_text), rel, direction),
        )
    end

    fp_old = git_show_text(read_git_file, repo, tag, _FINGERPRINTS_REL)
    fp_new = git_show_text(read_git_file, repo, "HEAD", _FINGERPRINTS_REL)
    if fp_old != fp_new
        append!(changes, classify_fingerprint_generation_diff(fp_old, fp_new))
    end

    return changes
end

const SCHEMA_CONTRACT_SKIP_LINE = "skipped: no release tag"

"""
    verify_schema_contract_semver!(repo; read_git_file=...) -> Bool

Print `SCHEMA_CONTRACT_SKIP_LINE` when no `v*` release tag is reachable from HEAD.
Otherwise fail closed when `Project.toml` is not bumped enough vs the tag.
"""
function verify_schema_contract_semver!(
        repo::AbstractString;
        read_git_file::Function = (r, args...) ->
        String(AgentRuleLint.read_git_cmd(r, args...; error_prefix = "schema contract git failed")),
        io::IO = stdout,
    )
    tag = highest_release_tag(read_git_file, repo)
    if tag === nothing
        println(io, SCHEMA_CONTRACT_SKIP_LINE)
        return true
    end
    release_ver =
        VersionNumber(project_version_string(git_show_text(read_git_file, repo, tag, _PROJECT_REL)))
    current_ver =
        VersionNumber(project_version_string(git_show_text(read_git_file, repo, "HEAD", _PROJECT_REL)))
    changes = collect_schema_contract_changes(read_git_file, repo, tag)
    isempty(changes) && return true
    ok, required = version_meets_schema_contract_bump(release_ver, current_ver, changes)
    ok && return true
    kinds = join([c.reason for c in changes], "; ")
    error(
        "schema contract: version $current_ver is below required $required " *
            "(release tag $tag at $release_ver): $kinds",
    )
end
