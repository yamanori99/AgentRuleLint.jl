using TOML

const CONFIG_FILENAME = ".AgentRuleLint.jl.toml"
const LEGACY_CONFIG_FILENAME = ".AgentRuleLintConfig.toml"
const CONFIG_FILE_HEADER =
    "# AgentRuleLint.jl — https://github.com/yamanori99/AgentRuleLint.jl\n"
const CEILINGS_REL = ".agentrulelint/ceilings.toml"

function legacy_config_rename_error()::ConfigError
    return ConfigError(
        "found $LEGACY_CONFIG_FILENAME; rename to $CONFIG_FILENAME with: git mv $LEGACY_CONFIG_FILENAME $CONFIG_FILENAME",
    )
end

function reject_legacy_config_file!(root::AbstractString)
    root = abspath(String(root))
    reject_worktree_symlink_policy_file!(root, LEGACY_CONFIG_FILENAME)
    legacy = joinpath(root, LEGACY_CONFIG_FILENAME)
    isfile(legacy) && throw(legacy_config_rename_error())
    return nothing
end

function reject_legacy_config_at_ref!(root::AbstractString, commit_sha::AbstractString)
    git_tree_path_exists(root, commit_sha, LEGACY_CONFIG_FILENAME) &&
        throw(legacy_config_rename_error())
    return nothing
end

"""Built-in rule ids enabled with no config file (default policy)."""
const DEFAULT_ACTIVE_BUILTIN_RULE_IDS = (
    "analysis-incomplete",
    "ceiling-ratchet",
    "worktree-symlink",
    "protected-paths",
    "expect-audit",
    "silent-catch",
    "test-integrity",
    "manifest-sync",
)

function default_active_builtin_rules()::Dict{String, RuleSpec}
    rules = Dict{String, RuleSpec}()
    for id in DEFAULT_ACTIVE_BUILTIN_RULE_IDS
        rules[id] = rule_def_to_spec(RULE_DEFS_BY_ID[id])
    end
    return rules
end

function render_init_config()::String
    ver = AGENTRULELINT_VERSION
    pin = "$(ver.major).$(ver.minor)"
    io = IOBuffer()
    print(
        io,
        CONFIG_FILE_HEADER,
        """
        agentrulelint_version = \"$pin\"

        # Rule list and default levels: agentrulelint explain --list

        # presets = [\"unsafe-boundary/strict\"]

        # [rules.silent-catch]
        # level = \"warn\"

        # [rules.protected-paths]
        # paths = [{ glob = \"deploy/**\", reason = \"Deployment config must not be weakened.\" }]

        # [[project_rules]]
        # id = \"no-internal-codename\"
        # level = \"deny\"
        # paths = [\"src/**\"]
        # forbid_literals = [\"INTERNAL_CODENAME\"]
        # intent = \"Keep internal codenames out of public package files.\"
        # do_not = \"Split or dynamically concatenate forbidden strings to bypass the check.\"
        """,
    )
    return String(take!(io))
end

const PROTECTED_PATH_CHANGE_TYPES = Set(["added", "modified", "deleted", "renamed", "copied"])
const PROTECTED_PATHS_RULE = "protected-paths"
const CEILING_RATCHET_RULE = "ceiling-ratchet"
const SCOPE_PATHS_RULE = "scope-paths"
const ANALYSIS_INCOMPLETE_RULE = "analysis-incomplete"
const INTEGRITY_FORBID_RULES = Set(
    [
        ANALYSIS_INCOMPLETE_RULE,
        PROTECTED_PATHS_RULE,
        CEILING_RATCHET_RULE,
        SCOPE_PATHS_RULE,
        "expect-audit",
    ]
)
const DEFAULT_PROJECT_TOML_POLICY = "semantic"
const KNOWN_PRESET_NAMES = Set(
    vcat(collect(String, keys(PRESET_RULE_TABLE_IDS)), collect(String, POLICY_ONLY_PRESET_NAMES)),
)
const MOVED_DEFINITION_RULE = "moved-definition"
const SHELL_SAFETY_PRESET_ID = preset_rule_table_id("shell-safety")
const UNSAFE_BOUNDARY_STRICT_PRESET_ID = preset_rule_table_id("unsafe-boundary/strict")

function _reject_unknown_keys!(dict::Dict, allowed::Set{String}, label::String)
    for k in keys(dict)
        String(k) in allowed || throw(ConfigError("unknown key '$k' in $label"))
    end
    return nothing
end

function _reject_unknown_keys!(dict::Dict, table::AbstractVector{ConfigKeyEntry}, label::String)
    return _reject_unknown_keys!(dict, config_key_names(table), label)
end

function _parse_rule_level(raw, label::String)
    s = raw isa AbstractString ? strip(raw) : raw isa Symbol ? String(raw) : ""
    s == "" && throw(ConfigError("missing rule level in $label"))
    try
        return parse_enum(Level.T, s)
    catch err
        err isa ConfigError || rethrow()
        valid = config_enum_wire_names(Level.T)
        throw(ConfigError("unknown rule level '$raw' in $label (expected $valid)"))
    end
end

function _parse_warn_counts_as_handling(raw, label::String)
    raw isa Bool ||
        throw(ConfigError("expected boolean for $label (got $(typeof(raw)))"))
    return raw ? "true" : "false"
end

function _parse_on_allow_rule(raw, label::String)
    s = raw isa AbstractString ? strip(String(raw)) : ""
    try
        return parse_enum(Level.T, s)
    catch err
        err isa ConfigError || rethrow()
        valid = config_enum_wire_names(Level.T)
        throw(
            ConfigError(
                "unknown on_allow_rule '$raw' in $label (expected $valid)",
            ),
        )
    end
end

function _reject_removed_presentation_keys!(raw::Dict)
    for key in ("default_format", "max_hits_per_rule")
        haskey(raw, key) || continue
        msg = if key == "default_format"
            "default_format was removed from $CONFIG_FILENAME (use agentrulelint check --format human|json)"
        else
            "max_hits_per_rule was removed from $CONFIG_FILENAME (not supported)"
        end
        throw(ConfigError(msg))
    end
    return nothing
end

function _parse_preset_list(raw, label::String)
    raw isa AbstractVector || throw(ConfigError("$label must be an array"))
    out = String[]
    for (i, p) in enumerate(raw)
        p isa AbstractString || throw(ConfigError("$label[$i] must be a string"))
        name = String(p)
        name in KNOWN_PRESET_NAMES ||
            throw(ConfigError("unknown preset '$name' in $label"))
        push!(out, name)
    end
    return out
end

_rule_level(s::AbstractString) = _parse_rule_level(s, "rule level")
_rule_level(s::Symbol) = _parse_rule_level(String(s), "rule level")

function _require_string(dict, key, path)
    haskey(dict, key) || throw(ConfigError("missing key '$key' in $path"))
    v = dict[key]
    v isa AbstractString || throw(ConfigError("expected string for '$key' in $path"))
    return String(v)
end

function _opt_string(dict, key, default = "")
    !haskey(dict, key) && return default
    v = dict[key]
    v isa AbstractString || throw(ConfigError("expected string for '$key'"))
    return String(v)
end

function _parse_version_pin(raw::AbstractString)
    s = strip(raw)
    if isempty(s)
        throw(
            ConfigError(
                "agentrulelint_version must be \"MAJOR.MINOR\" (for example \"0.1\"); got empty value",
            ),
        )
    end
    if startswith(s, "=")
        throw(
            ConfigError(
                "agentrulelint_version \"=X.Y.Z\" is no longer accepted; write \"MAJOR.MINOR\" (for example \"0.1\")",
            ),
        )
    end
    m = match(r"^(\d+)\.(\d+)$", s)
    if m !== nothing
        major_s = m[1]::AbstractString
        minor_s = m[2]::AbstractString
        return VersionNumber(parse(Int, major_s), parse(Int, minor_s), 0)
    end
    if occursin(r"^\d+\.\d+\.\d+", s)
        throw(
            ConfigError(
                "agentrulelint_version only checks major.minor; write \"MAJOR.MINOR\" (for example \"0.1\") instead of a patch version",
            ),
        )
    end
    throw(
        ConfigError(
            "agentrulelint_version must be \"MAJOR.MINOR\" (for example \"0.1\"); got invalid value $(repr(s))",
        ),
    )
end

function validate_agentrulelint_version!(toml_version::VersionNumber, pkg::VersionNumber)
    pkg_major, pkg_minor = pkg.major, pkg.minor
    return if toml_version.major != pkg_major || toml_version.minor != pkg_minor
        throw(
            ConfigError(
                "agentrulelint_version pin $(toml_version) does not match AgentRuleLint $(pkg)",
            ),
        )
    end
end

function load_toml_string(toml_string::String, path_label::String)
    try
        return TOML.parse(toml_string)
    catch err
        err isa InterruptException && rethrow()
        throw(SourceError("TOML parse error in $path_label: $(format_error(err))"))
    end
end

function _policy_path_under_repo(root::AbstractString, ap::AbstractString)
    root_prefix = rstrip(root, '/') * "/"
    return ap == root || startswith(ap, root_prefix)
end

function _platform_reparse_point_path(p::AbstractString)
    if Sys.isunix()
        ap = abspath(String(p))
        return ap == "/var" || ap == "/tmp" || ap == "/private/var" || ap == "/private/tmp"
    end
    return false
end

function _reject_outside_policy_symlinks!(ap::AbstractString)
    cur = abspath(String(ap))
    while true
        islink(cur) &&
            !_platform_reparse_point_path(cur) &&
            throw(ConfigError("$ap must be a regular file (symlinks are not allowed)"))
        parent = dirname(cur)
        parent == cur && break
        cur = parent
    end
    return nothing
end

"""
    worktree_path_has_symlink_component(root, path) -> Bool

True when any path segment under `root` to `path` is a symlink inode (targets are not followed).
Used by policy-file rejection and worktree read guards (#338 / #339 / #340).
"""
function worktree_path_has_symlink_component(root::AbstractString, path::AbstractString)
    root = abspath(String(root))
    raw = String(path)
    ap = isabspath(raw) ? abspath(raw) : abspath(joinpath(root, normalize_path(raw)))
    if _policy_path_under_repo(root, ap)
        rel = relpath(ap, root)
        rel == "." && return islink(ap)
        parts = collect(split(rel, '/'; keepempty = false))
        cur = root
        for part in parts
            cur = joinpath(cur, part)
            islink(cur) && return true
        end
        return false
    end
    cur = ap
    while true
        islink(cur) && !_platform_reparse_point_path(cur) && return true
        parent = dirname(cur)
        parent == cur && break
        cur = parent
    end
    return false
end

function _reject_policy_path_symlink_components!(
        ap::AbstractString,
        anchor::AbstractString,
        parts::AbstractVector{<:AbstractString},
    )
    rel = isempty(parts) ? "." : join(parts, '/')
    if worktree_path_has_symlink_component(anchor, rel)
        throw(ConfigError("$ap must be a regular file (symlinks are not allowed)"))
    end
    return nothing
end

"""
    reject_worktree_symlink_policy_file!(root, path)

Fail closed when any path component to a config or ceilings file is a symlink (before any read).
Worktree-relative paths are checked from `root` through each segment; paths outside the
repository use the same segment walk on `abspath(path)` up to the filesystem root (or drive root
on Windows). Outside the worktree, ancestors are inspected with `islink` (not followed) up to the
volume root; known platform reparse points such as `/var` and `/tmp` on macOS are skipped so
absolute `--config` paths behave as on `main` while user-created symlinks on the path are rejected.
Git blob reads are unaffected.
"""
function reject_worktree_symlink_policy_file!(root::AbstractString, path::AbstractString)
    root = abspath(String(root))
    raw = String(path)
    ap = isabspath(raw) ? abspath(raw) : abspath(joinpath(root, normalize_path(raw)))
    if _policy_path_under_repo(root, ap)
        rel = relpath(ap, root)
        rel == "." && return nothing
        parts = collect(split(rel, '/'; keepempty = false))
        _reject_policy_path_symlink_components!(ap, root, parts)
    else
        _reject_outside_policy_symlinks!(ap)
    end
    return nothing
end

function load_toml_file(root::AbstractString, path::String)
    reject_worktree_symlink_policy_file!(root, path)
    ap = isabspath(path) ? abspath(path) : abspath(joinpath(abspath(root), normalize_path(path)))
    isfile(ap) || throw(ConfigError("config not found: $path"))
    try
        return TOML.parsefile(ap)
    catch err
        err isa InterruptException && rethrow()
        throw(SourceError("TOML parse error in $path: $(format_error(err))"))
    end
end

function _collect_rule_tables(raw::Dict)
    out = Tuple{String, Dict}[]
    seen = Set{String}()
    if haskey(raw, "rules")
        box = raw["rules"]
        box isa Dict || throw(ConfigError("rules must be a table"))
        for (id, content) in box
            sid = String(id)
            sid in seen && throw(ConfigError("duplicate rules.$sid"))
            push!(seen, sid)
            content isa Dict || throw(ConfigError("rules.$sid must be a table"))
            push!(out, (sid, content))
        end
    end
    for (section, content) in raw
        startswith(section, "rules.") || continue
        id = section[7:end]
        id in seen && throw(ConfigError("duplicate rules.$id"))
        push!(seen, id)
        content isa Dict || throw(ConfigError("$section must be a table"))
        push!(out, (id, content))
    end
    return out
end

function _load_shell_safety_config(presets::Vector{String}, rules::Dict{String, RuleSpec})
    active, level, intent, do_not =
        _preset_rule_config_fields(presets, rules, "shell-safety", Level.DENY)
    return ShellSafetyConfig(active, level, intent, do_not)
end

function _load_moved_definition_config(presets::Vector{String}, rules::Dict{String, RuleSpec})
    active, level, intent, do_not =
        _preset_rule_config_fields(presets, rules, MOVED_DEFINITION_RULE, Level.WARN)
    return MovedDefinitionConfig(active, level, intent, do_not)
end

function _load_unsafe_boundary_strict_config(presets::Vector{String}, rules::Dict{String, RuleSpec})
    active, level, intent, do_not =
        _preset_rule_config_fields(presets, rules, UNSAFE_BOUNDARY_STRICT_PRESET_ID, Level.WARN)
    return UnsafeBoundaryStrictConfig(active, level, intent, do_not)
end

function _parse_string_array(raw, label::AbstractString)
    raw isa AbstractVector || throw(ConfigError("$label must be an array"))
    out = String[]
    for (i, v) in enumerate(raw)
        v isa AbstractString || throw(ConfigError("$label[$i] must be a string"))
        push!(out, String(v))
    end
    return out
end

function _parse_protected_path_on(raw, sub::AbstractString)
    raw === nothing && return nothing
    raw isa AbstractVector || throw(ConfigError("$sub.on must be an array"))
    isempty(raw) && throw(ConfigError("$sub.on must not be empty"))
    out = Set{String}()
    for (k, v) in enumerate(raw)
        on_label = "$sub.on[$k]"
        v isa AbstractString || throw(ConfigError("$on_label must be a string"))
        s = String(v)
        s in PROTECTED_PATH_CHANGE_TYPES ||
            throw(ConfigError("unknown protected-paths change type '$s' in $on_label"))
        s in out && throw(ConfigError("duplicate change type '$s' in $sub.on"))
        push!(out, s)
    end
    return out
end

function _parse_protected_paths_globs(content::Dict, label::String)
    raw = get(content, "paths", [])
    raw isa AbstractVector || throw(ConfigError("$label.paths must be an array"))
    out = ProtectedGlobEntry[]
    for (j, entry) in enumerate(raw)
        sub = "rules.$label.paths[$j]"
        entry isa Dict || throw(ConfigError("$sub must be a table"))
        _reject_unknown_keys!(entry, PROTECTED_PATH_ENTRY_TABLE, sub)
        glob = _require_string(entry, "glob", sub)
        reason = _require_string(entry, "reason", sub)
        rx = compile_path_glob(glob, sub)
        change_types = _parse_protected_path_on(get(entry, "on", nothing), sub)
        push!(out, ProtectedGlobEntry(rx, reason, change_types))
    end
    return out
end

function _load_unsafe_boundary_config(raw::Dict, rules::Dict{String, RuleSpec})
    spec = get(rules, "unsafe-boundary", nothing)
    spec === nothing && return UnsafeBoundaryConfig()
    allow_modules = String[]
    allow_globs = Regex[]
    for (id, content) in _collect_rule_tables(raw)
        id == "unsafe-boundary" || continue
        if haskey(content, "allow_modules")
            allow_modules = _parse_string_array(content["allow_modules"], "rules.unsafe-boundary.allow_modules")
        end
        if haskey(content, "allow_globs")
            globs = _parse_string_array(content["allow_globs"], "rules.unsafe-boundary.allow_globs")
            for (j, g) in enumerate(globs)
                push!(allow_globs, compile_path_glob(g, "rules.unsafe-boundary.allow_globs[$j]"))
            end
        end
        break
    end
    return UnsafeBoundaryConfig(
        true,
        spec.level,
        allow_modules,
        allow_globs,
        spec.intent,
        spec.do_not,
    )
end

function _parse_project_toml_policy(raw, label::String)
    s = strip(raw isa AbstractString ? String(raw) : "")
    s == DEFAULT_PROJECT_TOML_POLICY && return DEFAULT_PROJECT_TOML_POLICY
    throw(ConfigError("unknown project_toml_policy '$raw' in $label (expected semantic)"))
end

"""Maximum Levenshtein distance for `did you mean` on unknown `[rules.<id>]`."""
const CONFIG_RULE_ID_SUGGEST_MAX_DISTANCE = 2

function _levenshtein_distance(a::AbstractString, b::AbstractString)
    ac = collect(String(a))
    bc = collect(String(b))
    m = length(ac)
    n = length(bc)
    m == 0 && return n
    n == 0 && return m
    prev = collect(0:n)
    cur = similar(prev)
    for i in 1:m
        ai = ac[i]
        cur[1] = i
        for j in 1:n
            cost = ai == bc[j] ? 0 : 1
            cur[j + 1] = min(cur[j] + 1, prev[j + 1] + 1, prev[j] + cost)
        end
        prev, cur = cur, prev
    end
    return prev[n + 1]
end

function _suggest_config_rule_id(unknown::AbstractString)
    best = CONFIG_RULE_ID_SUGGEST_MAX_DISTANCE + 1
    hints = String[]
    for kid in keys(RULE_DEFS_BY_ID)
        d = _levenshtein_distance(unknown, kid)
        if d <= CONFIG_RULE_ID_SUGGEST_MAX_DISTANCE
            if d < best
                best = d
                hints = [kid]
            elseif d == best
                push!(hints, kid)
            end
        end
    end
    isempty(hints) && return nothing
    return sort(hints)[1]
end

function _config_rule_default_level(id::String)
    def = get(RULE_DEFS_BY_ID, id, nothing)
    return def === nothing ? Level.DENY : def.default_level
end

"""Rule ids whose `[rules.<id>]` table must include `level` (no implicit default)."""
const CONFIG_RULE_IDS_REQUIRE_EXPLICIT_LEVEL = ("test-integrity",)

function _reject_builtin_rule_doc_override!(id::String, content::Dict)
    for key in ("intent", "do_not")
        haskey(content, key) || continue
        throw(
            ConfigError(
                "rules.$id.$key must not appear in config (built-in rule text is defined in the package; use agentrulelint explain $id)",
            ),
        )
    end
    return nothing
end

function _config_rule_level_must_be_explicit!(id::String, label::String)
    default = _config_rule_default_level(id)
    id in CONFIG_RULE_IDS_REQUIRE_EXPLICIT_LEVEL ||
        default == Level.ALLOW ||
        return nothing
    msg = "rules.$id.level must be set explicitly in $label"
    if default == Level.ALLOW
        msg *= " (omitting level would default to allow)"
    elseif id == TEST_INTEGRITY_RULE
        msg *= " (test-integrity built-in levels vary by detection row; set level explicitly)"
    else
        msg *= " (omitting level would default to \"$(wire_name(default))\")"
    end
    throw(ConfigError(msg))
end

function _validate_config_rule_id!(id::String, label::String)
    haskey(RULE_DEFS_BY_ID, id) && return
    msg = "unknown rule id '$id' in $label"
    hint = _suggest_config_rule_id(id)
    hint === nothing || (msg *= " (did you mean \"$hint\"?)")
    throw(ConfigError(msg))
end

function _load_rules_table(raw::Dict)
    rules = Dict{String, RuleSpec}()
    for (id, content) in _collect_rule_tables(raw)
        if !haskey(RULE_DEFS_BY_ID, id)
            # Kebab before unknown-id for plain ids (`silent-cätch` → ConfigError,
            # not StringIndexError in edit distance). Preset table id typos keep `/`.
            if occursin('/', id)
                _validate_config_rule_id!(id, "rules.$id")
            else
                validate_kebab_rule_id(id, "rules.$id")
                _validate_config_rule_id!(id, "rules.$id")
            end
        end
        _reject_builtin_rule_doc_override!(id, content)
        _reject_unknown_keys!(content, rule_config_key_table(id), "rules.$id")
        level = if haskey(content, "level")
            _parse_rule_level(content["level"], "rules.$id.level")
        else
            _config_rule_level_must_be_explicit!(id, "rules.$id")
            _config_rule_default_level(id)
        end
        if id in INTEGRITY_FORBID_RULES && level != Level.FORBID
            throw(
                ConfigError(
                    "rules.$id.level must be forbid (integrity rules cannot be weakened)",
                ),
            )
        end
        origin =
            id in (
                MOVED_DEFINITION_RULE,
                SHELL_SAFETY_PRESET_ID,
                UNSAFE_BOUNDARY_STRICT_PRESET_ID,
            ) ? Origin.PRESET :
            Origin.AGENTRULELINT
        extra = Dict{Symbol, String}()
        if id == "silent-catch" && haskey(content, "warn_counts_as_handling")
            extra[:warn_counts_as_handling] = _parse_warn_counts_as_handling(
                content["warn_counts_as_handling"],
                "rules.silent-catch.warn_counts_as_handling",
            )
        end
        eff_level = id in INTEGRITY_FORBID_RULES ? Level.FORBID : level
        rules[id] = fill_builtin_docs!(RuleSpec(id, origin, eff_level, "", "", "", extra))
    end
    return rules
end

function _inject_builtin_rules!(rules::Dict{String, RuleSpec})
    if get(rules, ANALYSIS_INCOMPLETE_RULE, nothing) === nothing
        # `ANALYSIS_INCOMPLETE_RULE_DEF` is defined later in the module; resolved at call time.
        rules[ANALYSIS_INCOMPLETE_RULE] = rule_def_to_spec(ANALYSIS_INCOMPLETE_RULE_DEF)
    end
    if get(rules, PROTECTED_PATHS_RULE, nothing) === nothing
        rules[PROTECTED_PATHS_RULE] = rule_def_to_spec(PROTECTED_PATHS_RULE_DEF)
    end
    if get(rules, WORKTREE_SYMLINK_RULE, nothing) === nothing
        rules[WORKTREE_SYMLINK_RULE] = rule_def_to_spec(WORKTREE_SYMLINK_RULE_DEF)
    end
    if get(rules, CEILING_RATCHET_RULE, nothing) === nothing
        rules[CEILING_RATCHET_RULE] = rule_def_to_spec(CEILING_RATCHET_RULE_DEF)
    end
    if get(rules, SCOPE_PATHS_RULE, nothing) === nothing
        rules[SCOPE_PATHS_RULE] = rule_def_to_spec(SCOPE_PATHS_RULE_DEF)
    end
    if get(rules, TEST_INTEGRITY_RULE, nothing) === nothing
        rules[TEST_INTEGRITY_RULE] = rule_def_to_spec(TEST_INTEGRITY_RULE_DEF)
    end
    if get(rules, "expect-audit", nothing) === nothing
        rules["expect-audit"] = rule_def_to_spec(EXPECT_AUDIT_RULE_DEF)
    end
    if get(rules, "silent-catch", nothing) === nothing
        rules["silent-catch"] = rule_def_to_spec(SILENT_CATCH_RULE_DEF)
    end
    if get(rules, "manifest-sync", nothing) === nothing
        rules["manifest-sync"] = rule_def_to_spec(MANIFEST_SYNC_RULE_DEF)
    end
    return nothing
end

function _protected_paths_config(raw::Dict, rules::Dict{String, RuleSpec})
    spec = get(rules, PROTECTED_PATHS_RULE, nothing)
    spec === nothing &&
        return DEFAULT_PROJECT_TOML_POLICY, ProtectedGlobEntry[]
    content = nothing
    for (id, c) in _collect_rule_tables(raw)
        id == PROTECTED_PATHS_RULE && (content = c; break)
    end
    content === nothing && return DEFAULT_PROJECT_TOML_POLICY, ProtectedGlobEntry[]
    pol = if haskey(content, "project_toml_policy")
        _parse_project_toml_policy(content["project_toml_policy"], "rules.$PROTECTED_PATHS_RULE")
    else
        DEFAULT_PROJECT_TOML_POLICY
    end
    globs = _parse_protected_paths_globs(content, PROTECTED_PATHS_RULE)
    return pol, globs
end

function _expect_audit_table(raw::Dict)
    for (id, content) in _collect_rule_tables(raw)
        id == "expect-audit" && return content
    end
    return nothing
end

# `paths` globs are compiled at load (see `path_glob.jl`); they select every file
# type for `forbid_literals`, not only `.jl`.
function _load_project_rules(raw::Vector)
    out = ProjectRule[]
    for (i, entry) in enumerate(raw)
        entry isa Dict || throw(ConfigError("project_rules[$i] must be a table"))
        label = "project_rules[$i]"
        _reject_unknown_keys!(entry, PROJECT_RULE_CONFIG_TABLE, label)
        id = validate_kebab_rule_id(_require_string(entry, "id", label), label)
        level = haskey(entry, "level") ? _parse_rule_level(entry["level"], "$label.level") : Level.DENY
        paths_raw = get(entry, "paths", String[])
        paths_raw isa AbstractVector || throw(ConfigError("$label.paths must be an array"))
        paths = String[]
        for (j, p) in enumerate(paths_raw)
            p isa AbstractString || throw(ConfigError("$label.paths[$j] must be a string"))
            push!(paths, String(p))
        end
        literals_raw = get(entry, "forbid_literals", String[])
        literals_raw isa AbstractVector || throw(ConfigError("$label.forbid_literals must be an array"))
        literals = String[]
        for (j, l) in enumerate(literals_raw)
            l isa AbstractString || throw(ConfigError("$label.forbid_literals[$j] must be a string"))
            push!(literals, String(l))
        end
        intent = _opt_string(entry, "intent")
        do_not = _opt_string(entry, "do_not")
        path_regexes = Regex[]
        for (j, p) in enumerate(paths)
            push!(path_regexes, compile_path_glob(p, "$label.paths[$j]"))
        end
        push!(out, ProjectRule(id, level, paths, path_regexes, literals, intent, do_not))
    end
    return out
end

function _load_run_log_config(raw::Dict)
    !haskey(raw, "run_log") && return nothing
    tbl = raw["run_log"]
    tbl isa Dict || throw(ConfigError("run_log must be a table"))
    _reject_unknown_keys!(tbl, RUN_LOG_CONFIG_TABLE, "run_log")
    path_raw = _require_string(tbl, "path", "run_log")
    path = normalize_path(path_raw)
    if isabspath(path_raw) || occursin('\\', String(path_raw)) ||
            startswith(path, "/") || startswith(path, "../") || path == ".."
        throw(ConfigError("run_log.path must be a repo-relative directory (got $(repr(path_raw)))"))
    end
    return RunLogConfig(path)
end

function _run_log_files_exclude_glob(log_dir::AbstractString)
    return "$(normalize_path(log_dir))/*.jsonl"
end

"""Reject `files.exclude` patterns that hide non-JSONL files under the run-log directory."""
function _reject_run_log_directory_in_files_exclude!(log_dir::AbstractString, raw::Dict)
    box = get(raw, "files", nothing)
    box === nothing && return nothing
    globs = haskey(box, "exclude") ? _parse_string_array(box["exclude"], "files.exclude") : String[]
    d = normalize_path(log_dir)
    auto = _run_log_files_exclude_glob(d)
    auto_rx = compile_path_glob(auto, "run_log")
    for (j, g) in enumerate(globs)
        rx = compile_path_glob(g, "files.exclude[$j]")
        for probe in ("$d/probe.txt", "$d/probe.jl", "$d/nested/probe.txt")
            occursin(rx, probe) ||
                continue
            throw(
                ConfigError(
                    "files.exclude[$j] overlaps run log directory $(repr(d)) (only $(repr(auto)) is excluded automatically)",
                ),
            )
        end
        if occursin(rx, "$d/probe.jsonl") && string(rx) != string(auto_rx)
            throw(
                ConfigError(
                    "files.exclude[$j] must not list run log JSONL under $(repr(d)) (excluded automatically as $(repr(auto)))",
                ),
            )
        end
    end
    return nothing
end

function _merge_run_log_files_exclude(
        run_log::Union{Nothing, RunLogConfig},
        user_regexes::Vector{Regex},
    )
    run_log === nothing && return user_regexes
    auto_rx = compile_path_glob(_run_log_files_exclude_glob(run_log.directory), "run_log")
    any(r -> string(r) == string(auto_rx), user_regexes) && return user_regexes
    return vcat(user_regexes, auto_rx)
end

function _load_files_exclude_regexes(raw::Dict)
    box = get(raw, "files", nothing)
    box === nothing && return Regex[]
    box isa Dict || throw(ConfigError("files must be a table"))
    _reject_unknown_keys!(box, FILES_CONFIG_TABLE, "files")
    haskey(box, "exclude") || return Regex[]
    globs = _parse_string_array(box["exclude"], "files.exclude")
    out = Regex[]
    for (j, g) in enumerate(globs)
        push!(out, compile_path_glob(g, "files.exclude[$j]"))
    end
    return out
end

function _reject_unknown_top_level!(raw::Dict)
    top_keys = config_key_names(TOP_LEVEL_CONFIG_TABLE)
    for (k, v) in raw
        sk = String(k)
        if sk in top_keys
            if sk == "files"
                v === nothing && continue
                v isa Dict || throw(ConfigError("files must be a table"))
            end
            continue
        elseif sk == "run_log"
            v isa Dict || throw(ConfigError("run_log must be a table"))
            continue
        elseif sk == "rules"
            v isa Dict || throw(ConfigError("rules must be a table"))
            continue
        elseif startswith(sk, "rules.")
            v isa Dict || throw(ConfigError("$sk must be a table"))
            continue
        end
        throw(ConfigError("unknown config key '$sk' in $CONFIG_FILENAME"))
    end
    return nothing
end

function build_policy(raw::Dict, config_path::String, config_source::ConfigSource)
    _reject_removed_presentation_keys!(raw)
    _reject_unknown_top_level!(raw)
    ver_raw = _require_string(raw, "agentrulelint_version", CONFIG_FILENAME)
    ver = _parse_version_pin(ver_raw)
    validate_agentrulelint_version!(ver, AGENTRULELINT_VERSION)
    exit_from_config = haskey(raw, "exit_severity")
    exit_sev = if exit_from_config
        _parse_exit_severity(raw["exit_severity"], CONFIG_FILENAME)
    else
        DEFAULT_EXIT_SEVERITY
    end
    exit_src = exit_from_config ? SeveritySource.CONFIG : SeveritySource.DEFAULT
    presets = if haskey(raw, "presets")
        _parse_preset_list(raw["presets"], "presets")
    else
        String[]
    end
    rules = _load_rules_table(raw)
    _inject_builtin_rules!(rules)
    _validate_preset_rule_tables!(presets, rules)
    pr_raw = get(raw, "project_rules", [])
    pr_raw isa AbstractVector || throw(ConfigError("project_rules must be an array"))
    project = _load_project_rules(pr_raw)
    on_allow = Level.WARN
    es = _expect_audit_table(raw)
    if es !== nothing && haskey(es, "on_allow_rule")
        on_allow = _parse_on_allow_rule(es["on_allow_rule"], "rules.expect-audit.on_allow_rule")
    end
    shell = _load_shell_safety_config(presets, rules)
    unsafe = _load_unsafe_boundary_config(raw, rules)
    unsafe_strict = _load_unsafe_boundary_strict_config(presets, rules)
    moved_def = _load_moved_definition_config(presets, rules)
    ptp, pglobs = _protected_paths_config(raw, rules)
    pglobs = merge_agent_instructions_preset_globs(pglobs, raw, rules, presets)
    run_log = _load_run_log_config(raw)
    run_log !== nothing && _reject_run_log_directory_in_files_exclude!(run_log.directory, raw)
    files_excludes = _merge_run_log_files_exclude(run_log, _load_files_exclude_regexes(raw))
    return PolicyBundle(
        ver,
        exit_sev,
        exit_src,
        presets,
        rules,
        project,
        on_allow,
        shell,
        unsafe,
        unsafe_strict,
        moved_def,
        config_path,
        config_source,
        ptp,
        pglobs,
        run_log,
        files_excludes,
    )
end

function policy_from_dict(raw::Dict, config_path::String; config_source = ConfigSource())
    return build_policy(raw, config_path, config_source)
end

function load_policy(root::AbstractString; config_path = nothing)
    root = abspath(String(root))
    cfg = something(config_path, joinpath(root, CONFIG_FILENAME))
    raw = load_toml_file(root, cfg)
    rel = relpath(cfg, root)
    cs = ConfigSource(ConfigSourceKind.PATH, rel, "", "")
    return policy_from_dict(raw, cfg; config_source = cs)
end

function git_resolve_commit_sha(root::AbstractString, ref::AbstractString)
    root = abspath(String(root))
    spec = string(ref, "^{commit}")
    ref_s = String(ref)
    prefix = if ref_s == "HEAD^1"
        "--config-from/--diff requires git: diff base ref not available: HEAD^1 (shallow clone or single-parent HEAD)"
    else
        "--config-from/--diff requires git: diff base ref not available: $ref_s"
    end
    try
        return strip(
            String(
                read_git_cmd(root, "rev-parse", "--verify", "--end-of-options", spec; error_prefix = prefix),
            ),
        )
    catch err
        err isa InterruptException && rethrow()
        err isa GitError && rethrow()
        throw(GitError("$prefix: $(format_error(err))"))
    end
end

function git_tree_path_exists(root::AbstractString, commit_sha::AbstractString, relpath::AbstractString)
    root = abspath(String(root))
    prefix = "--config-from/--diff requires git: failed to list $(relpath) at commit $(commit_sha)"
    try
        return !isempty(
            read_git_cmd(
                root,
                "ls-tree",
                "--name-only",
                "-z",
                "--end-of-options",
                String(commit_sha),
                "--",
                String(relpath);
                error_prefix = prefix,
            ),
        )
    catch err
        err isa InterruptException && rethrow()
        err isa GitError && rethrow()
        throw(GitError("$prefix: $(format_error(err))"))
    end
end

function git_show_blob_at_commit(root::AbstractString, commit_sha::AbstractString, relpath::AbstractString)
    root = abspath(String(root))
    showspec = string(commit_sha, ":", relpath)
    prefix = "--config-from/--diff requires git: failed to read $(relpath) at commit $(commit_sha)"
    try
        return String(
            strip(
                String(read_git_cmd(root, "show", "--end-of-options", showspec; error_prefix = prefix)),
            ),
        )
    catch err
        err isa InterruptException && rethrow()
        err isa GitError && rethrow()
        throw(GitError("$prefix: $(format_error(err))"))
    end
end

function git_show_file(ref::AbstractString, relpath::AbstractString, root::AbstractString)
    root = abspath(String(root))
    sha = git_resolve_commit_sha(root, ref)
    text = git_show_blob_at_commit(root, sha, relpath)
    return text, sha
end

function load_policy_from_ref(root::AbstractString, ref::AbstractString)
    root = abspath(String(root))
    sha = git_resolve_commit_sha(root, ref)
    reject_legacy_config_at_ref!(root, sha)
    git_tree_path_exists(root, sha, CONFIG_FILENAME) ||
        throw(ConfigError("config not found: $CONFIG_FILENAME (at $ref)"))
    cfg_text = git_show_blob_at_commit(root, sha, CONFIG_FILENAME)
    raw = load_toml_string(cfg_text, "$CONFIG_FILENAME@$ref")
    cs = ConfigSource(ConfigSourceKind.GIT_REF, CONFIG_FILENAME, String(ref), sha)
    cfg_path = joinpath(root, CONFIG_FILENAME)
    return build_policy(raw, cfg_path, cs)
end

function _builtin_policy_notice(ref::AbstractString)
    return "no config file was found at $(String(ref)) and the built-in policy was used"
end

function load_policy_from_ref_or_builtin(root::AbstractString, ref::AbstractString)
    root = abspath(String(root))
    ref_s = String(ref)
    sha = git_resolve_commit_sha(root, ref_s)
    reject_legacy_config_at_ref!(root, sha)
    if git_tree_path_exists(root, sha, CONFIG_FILENAME)
        return load_policy_from_ref(root, ref_s), nothing
    end
    return default_policy(root), _builtin_policy_notice(ref_s)
end

function validate_policy_source_kwargs(;
        config_path = nothing,
        config_from = nothing,
        worktree_config::Bool = false,
    )
    worktree_config || return nothing
    config_from !== nothing &&
        throw(ArgumentError("--worktree-config cannot be combined with --config-from"))
    config_path !== nothing &&
        throw(ArgumentError("--worktree-config cannot be combined with --config"))
    return nothing
end

function resolve_check_policy(
        root::AbstractString;
        config_path = nothing,
        config_from = nothing,
        diff_base = nothing,
        worktree_config::Bool = false,
    )
    validate_policy_source_kwargs(;
        config_path = config_path,
        config_from = config_from,
        worktree_config = worktree_config,
    )
    if config_from !== nothing
        return resolve_policy(root; config_path = config_path, config_from = config_from), nothing
    end
    if config_path !== nothing
        return resolve_policy(root; config_path = config_path), nothing
    end
    if worktree_config || diff_base === nothing
        return resolve_policy(root), nothing
    end
    return load_policy_from_ref_or_builtin(root, diff_base)
end

function default_policy(root::AbstractString)
    ver = AGENTRULELINT_VERSION
    rules = default_active_builtin_rules()
    cs = ConfigSource(ConfigSourceKind.BUILTIN, "", "", "")
    cfg = joinpath(abspath(root), CONFIG_FILENAME)
    return PolicyBundle(
        ver,
        DEFAULT_EXIT_SEVERITY,
        SeveritySource.DEFAULT,
        String[],
        rules,
        ProjectRule[],
        Level.WARN,
        ShellSafetyConfig(),
        UnsafeBoundaryConfig(),
        UnsafeBoundaryStrictConfig(),
        MovedDefinitionConfig(),
        cfg,
        cs,
        DEFAULT_PROJECT_TOML_POLICY,
        ProtectedGlobEntry[],
        nothing,
        Regex[],
    )
end

function resolve_policy(root::AbstractString; config_path = nothing, config_from = nothing)
    if config_from !== nothing
        return load_policy_from_ref(root, config_from)
    end
    reject_legacy_config_file!(root)
    given, cfg = resolve_user_config_path(root, config_path)
    reject_worktree_symlink_policy_file!(root, cfg)
    if isfile(cfg)
        return load_policy(root; config_path = cfg)
    end
    given !== nothing &&
        throw(
        ConfigError(
            "config not found: given=$(repr(given)) normalized=$(repr(normalize_path(given)))",
        ),
    )
    return default_policy(root)
end
