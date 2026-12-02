using AgentRuleLint
using JSON
using JSONSchema
using Test

const SCHEMA_PATH = joinpath(ROOT, "schemas", "check-jsonl.schema.json")
const CONFIG_SCHEMA_PATH = joinpath(ROOT, "schemas", "config.schema.json")
const EXPLAIN_LIST_SCHEMA_PATH = joinpath(ROOT, "schemas", "explain-list.schema.json")
const OUTPUT_GOLDEN_DIR = joinpath(ROOT, "test", "goldens", "output")
const MINIMAL_CONFIG_PATH =
    joinpath(ROOT, "test", "goldens", "output", "minimal_config", ".AgentRuleLint.jl.toml")
const REPO_CONFIG_PATH = joinpath(ROOT, ".AgentRuleLint.jl.toml")

function _agentrulelint_version_pin()
    v = AgentRuleLint.AGENTRULELINT_VERSION
    return "$(v.major).$(v.minor)"
end

function _config_fixture_paths()
    return String[
        joinpath(ROOT, ".AgentRuleLint.jl.toml"),
        joinpath(ROOT, "test", "goldens", "output", "minimal_config", ".AgentRuleLint.jl.toml"),
    ]
end

function _parse_config_toml(text::AbstractString)
    return AgentRuleLint.load_toml_string(String(strip(text)), "fixture")
end

function _config_schema_validator(
        full::Dict{String, Any} = JSON.parse(
            read(CONFIG_SCHEMA_PATH, String);
            dicttype = Dict{String, Any},
        )
    )
    return Schema(full)
end

function _validate_config_toml!(text::AbstractString, validator::Schema)
    raw = _parse_config_toml(text)
    err = validate(validator, raw)
    err === nothing || error("config schema validation failed: $err\n---\n$text")
    return nothing
end

function _expect_config_schema_reject!(text::AbstractString, validator::Schema)
    raw = _parse_config_toml(text)
    err = validate(validator, raw)
    err === nothing && error("expected schema rejection:\n$text")
    return nothing
end

function _level_enum_in_config_schema(schema::Dict{String, Any})
    rules = schema["properties"]["rules"]
    sample = rules["properties"]["manifest-sync"]["properties"]["level"]
    return String.(sample["enum"])
end

function _config_schema_covers_level_enum!()
    schema = AgentRuleLint.config_schema()
    have = Set(_level_enum_in_config_schema(schema))
    want = Set(AgentRuleLint.wire_name.(instances(AgentRuleLint.Level.T)))
    missing = setdiff(want, have)
    isempty(missing) || error("config schema level enum missing: $(collect(missing))")
    return true
end

const _INTEGRITY_RULE_IDS = Set(
    [
        "analysis-incomplete",
        "protected-paths",
        "ceiling-ratchet",
        "scope-paths",
        "expect-audit",
    ]
)

struct _ConfigSchemaKeySite
    path::Vector{String}
    key::String
    prop_schema::Dict{String, Any}
end

function _schema_properties(node::Dict)
    return get(node, "properties", nothing)
end

function _collect_config_schema_key_sites!(
        sites::Vector{_ConfigSchemaKeySite},
        node::Dict,
        path::Vector{String},
    )
    props = _schema_properties(node)
    props === nothing && return
    for (key, sub) in props
        k = String(key)
        push!(sites, _ConfigSchemaKeySite(copy(path), k, sub))
        if _schema_properties(sub) !== nothing
            _collect_config_schema_key_sites!(sites, sub, vcat(path, [k]))
        end
        items = get(sub, "items", nothing)
        items isa Dict || continue
        item_props = _schema_properties(items)
        item_props === nothing && continue
        for (ik, iv) in item_props
            push!(sites, _ConfigSchemaKeySite(vcat(path, [k, "[]"]), String(ik), iv))
        end
    end
    return nothing
end

function _schema_at_path(root::Dict, path::Vector{String})
    node = root
    for p in path
        node = node["properties"][p]
    end
    return node
end

function _array_items_schema(root::Dict, path::Vector{String})
    length(path) >= 1 && path[end] == "[]" || return nothing
    parent = _schema_at_path(root, path[1:(end - 1)])
    items = get(parent, "items", nothing)
    return items isa Dict ? items : nothing
end

function _minimal_schema_example_value(schema::Dict{String, Any})
    haskey(schema, "enum") && return schema["enum"][1]
    if haskey(schema, "pattern")
        pat = String(schema["pattern"])
        pat == AgentRuleLint.CONFIG_SCHEMA_RULE_ID_PATTERN && return "schema-key"
        pat == AgentRuleLint.CONFIG_SCHEMA_VERSION_PIN_PATTERN && return _agentrulelint_version_pin()
        return "x"
    end
    t = get(schema, "type", nothing)
    t == "integer" && return 1
    t == "boolean" && return false
    t == "string" && return "x"
    t == "object" && return Dict{String, Any}()
    if t == "array"
        items = get(schema, "items", Dict{String, Any}())
        if get(items, "type", "") == "string"
            haskey(items, "enum") && return [items["enum"][1]]
            return String[]
        end
        item_props = _schema_properties(items)
        item_props === nothing && return []
        req = get(items, "required", String[])
        d = Dict{String, Any}()
        for rk in req
            d[rk] = _minimal_schema_example_value(item_props[rk])
        end
        return [d]
    end
    error("unhandled schema fragment for minimal value: $schema")
end

function _apply_config_schema_site!(raw::Dict{String, Any}, site::_ConfigSchemaKeySite, items_schema::Union{Dict, Nothing})
    value = _minimal_schema_example_value(site.prop_schema)
    isempty(site.path) && return (raw[site.key] = value)
    site.path[1] == "rules" || error("unexpected schema site path $(site.path)")
    rules = get!(raw, "rules", Dict{String, Any}())
    rid = site.path[2]
    rt = get!(rules, rid, Dict{String, Any}())
    rid == "shell-safety/process-pattern" && (raw["presets"] = ["shell-safety"])
    rid == "unsafe-boundary/strict" && (raw["presets"] = ["unsafe-boundary/strict"])
    rid == "moved-definition" && (raw["presets"] = ["moved-definition"])
    rid in _INTEGRITY_RULE_IDS && (rt["level"] = "forbid")
    if !(rid in _INTEGRITY_RULE_IDS) &&
            !haskey(rt, "level") &&
            !(length(site.path) == 2 && site.key == "level")
        rt["level"] = "deny"
    end
    if length(site.path) == 2
        rt[site.key] = value
        rid in _INTEGRITY_RULE_IDS && (rt["level"] = "forbid")
        return nothing
    end
    site.path[3] == "paths" && site.path[4] == "[]" || error("unexpected rules path depth $(site.path)")
    paths = get!(rt, "paths", Vector{Dict{String, Any}}())
    isempty(paths) && push!(paths, Dict{String, Any}())
    entry = paths[1]
    items_schema !== nothing || error("missing paths[] items schema")
    for rk in get(items_schema, "required", String[])
        rk == site.key && continue
        haskey(entry, rk) && continue
        entry[rk] = _minimal_schema_example_value(items_schema["properties"][rk])
    end
    entry[site.key] = value
    rid in _INTEGRITY_RULE_IDS && (rt["level"] = "forbid")
    return nothing
end

function _apply_project_rules_site!(raw::Dict{String, Any}, site::_ConfigSchemaKeySite, items_schema::Dict)
    value = _minimal_schema_example_value(site.prop_schema)
    entries = get!(raw, "project_rules", Vector{Dict{String, Any}}())
    isempty(entries) && push!(entries, Dict{String, Any}())
    entry = entries[1]
    for rk in get(items_schema, "required", String[])
        rk == site.key && continue
        haskey(entry, rk) && continue
        entry[rk] = _minimal_schema_example_value(items_schema["properties"][rk])
    end
    entry[site.key] = value
    return nothing
end

function _build_run_log_table(root::Dict{String, Any})
    run_log_schema = _schema_at_path(root, ["run_log"])
    props = _schema_properties(run_log_schema)
    props === nothing && error("run_log schema missing properties")
    tbl = Dict{String, Any}()
    for rk in get(run_log_schema, "required", String[])
        tbl[rk] = _minimal_schema_example_value(props[rk])
    end
    return tbl
end

function _build_loader_dict_for_site(root::Dict, site::_ConfigSchemaKeySite)
    raw = Dict{String, Any}("agentrulelint_version" => _agentrulelint_version_pin())
    if isempty(site.path) && site.key == "run_log"
        raw["run_log"] = _build_run_log_table(root)
        return raw
    end
    isempty(site.path) && return (raw[site.key] = _minimal_schema_example_value(site.prop_schema); raw)
    if site.path == ["project_rules", "[]"]
        items = _array_items_schema(root, site.path)
        items === nothing && error("missing project_rules items schema")
        _apply_project_rules_site!(raw, site, items)
        return raw
    end
    if site.path[1] == "rules"
        items = _array_items_schema(root, site.path)
        _apply_config_schema_site!(raw, site, items)
        return raw
    end
    if site.path == ["run_log"]
        tbl = get!(raw, "run_log") do
            _build_run_log_table(root)
        end
        run_log_schema = _schema_at_path(root, ["run_log"])
        props = _schema_properties(run_log_schema)
        for rk in get(run_log_schema, "required", String[])
            rk == site.key && continue
            haskey(tbl, rk) && continue
            tbl[rk] = _minimal_schema_example_value(props[rk])
        end
        tbl[site.key] = _minimal_schema_example_value(site.prop_schema)
        return raw
    end
    if site.path == ["files"]
        files = get!(raw, "files", Dict{String, Any}())
        files[site.key] = _minimal_schema_example_value(site.prop_schema)
        return raw
    end
    error("unhandled config schema site path $(site.path) key $(site.key)")
end

const _LOADER_ONLY_REJECT_CASES = Tuple{String, String, String}[
    (
        "built-in rule intent/do_not in config",
        "", # filled in testset with cfg()
        "must not appear in config (built-in rule text is defined in the package",
    ),
    (
        "integrity rule level below forbid",
        "", # filled in testset with cfg()
        "must be forbid (integrity rules cannot be weakened)",
    ),
    (
        "preset rule table without active preset",
        "",
        "rules.unsafe-boundary/strict requires presets",
    ),
    (
        "agentrulelint_version pin mismatch with package",
        "agentrulelint_version = \"99.99\"\n",
        "agentrulelint_version pin",
    ),
]

function _line_validator_schema(full::Dict{String, Any})
    return Schema(
        Dict(
            "\$defs" => full["\$defs"],
            "oneOf" => full["items"]["oneOf"],
        ),
    )
end

function _validate_jsonl!(text::AbstractString, validator::Schema)
    lines = split(strip(text), '\n')
    length(lines) >= 2 || error("expected header, diagnostics, and summary lines")
    kinds = String[]
    for (i, line) in enumerate(lines)
        obj = JSON.parse(line; dicttype = Dict{String, Any})
        err = validate(validator, obj)
        err === nothing || error("schema validation failed at line $i: $err")
        t = String(obj["type"])
        push!(kinds, t)
        roundtrip = JSON.json(obj)
        line == roundtrip || error("JSON round-trip mismatch at line $i")
    end
    @test kinds[1] == "header"
    @test kinds[end] == "summary"
    return nothing
end

function _collect_jsonl_golden_texts()
    outs = String[]
    for sub in ("", "no_config", "minimal_config")
        dir = sub == "" ? OUTPUT_GOLDEN_DIR : joinpath(OUTPUT_GOLDEN_DIR, sub)
        push!(outs, read(joinpath(dir, "check_json.txt"), String))
    end
    return outs
end

function _collect_jsonl_live_outputs()
    outs = String[]
    res = AgentRuleLint.check(ROOT; paths = [joinpath("test", "corpus")])
    push!(outs, AgentRuleLint.format_json(res))
    res_git = AgentRuleLint.check(
        ROOT;
        paths = [joinpath("test", "corpus", "split_string.jl")],
        config_from = "HEAD",
    )
    push!(outs, AgentRuleLint.format_json(res_git))
    disp = AgentRuleLint.FindingDisposition.NEEDS_HUMAN_APPROVAL
    d = AgentRuleLint.Violation(
        "protected-paths",
        AgentRuleLint.Origin.AGENTRULELINT,
        AgentRuleLint.Level.FORBID,
        "docs/x.txt",
        AgentRuleLint.Span(1, 1, 1, 1),
        1,
        "v1:" * repeat('b', 40),
        AgentRuleLint.ExpectStatus.NONE,
        false,
        "modified",
        "",
        "",
        disp,
    )
    cs = AgentRuleLint.ConfigSource()
    review_res = AgentRuleLint.CheckResult(
        [d],
        true,
        0,
        cs,
        0,
        0;
        approval_by_review = true,
    )
    push!(outs, AgentRuleLint.format_json(review_res))
    return outs
end

function _collect_jsonl_outputs()
    return vcat(_collect_jsonl_golden_texts(), _collect_jsonl_live_outputs())
end

function _property_paths_from_defs(defs::Dict{String, Any}, prefix::String = "")
    paths = Set{String}()
    for (def_name, def) in defs
        props = get(def, "properties", nothing)
        props === nothing && continue
        for (key, val) in props
            path = isempty(prefix) ? "$def_name.$key" : "$prefix.$key"
            push!(paths, path)
            nested = get(val, "properties", nothing)
            nested isa Dict || continue
            for nk in keys(nested)
                push!(paths, "$path.$nk")
            end
        end
    end
    return paths
end

function _observed_property_paths(text::AbstractString)
    seen = Set{String}()
    for line in split(strip(text), '\n'; keepempty = false)
        obj = JSON.parse(line; dicttype = Dict{String, Any})
        t = String(obj["type"])
        for (k, v) in obj
            push!(seen, "$t.$k")
            if v isa Dict{String, Any}
                for nk in keys(v)
                    push!(seen, "$t.$k.$nk")
                end
            end
        end
    end
    return seen
end

function _schema_property_keys(defs::Dict{String, Any}, def_name::String)
    def = defs[def_name]
    return sort(collect(String.(keys(def["properties"]))))
end

@testset "output schema (#105 PR2)" begin
    @testset "regenerated schema matches committed file" begin
        want = AgentRuleLint.schema_json_text(AgentRuleLint.output_schema())
        got = read(SCHEMA_PATH, String)
        @test want == got
    end

    @testset "record fields match schema properties" begin
        full = JSON.parse(read(SCHEMA_PATH, String); dicttype = Dict{String, Any})
        defs = full["\$defs"]
        for (def_name, rt) in (
                ("header", AgentRuleLint.HeaderRecord),
                ("diagnostic", AgentRuleLint.DiagnosticRecord),
                ("summary", AgentRuleLint.SummaryRecord),
            )
            @test _schema_property_keys(defs, def_name) == sort(collect(String.(fieldnames(rt))))
        end
        hdr_props = defs["header"]["properties"]["config_source"]["properties"]
        @test sort(collect(keys(hdr_props))) ==
            sort(collect(String.(fieldnames(AgentRuleLint.ConfigSourceRecord))))
        span_props = defs["diagnostic"]["properties"]["span"]["properties"]
        @test sort(collect(keys(span_props))) ==
            sort(collect(String.(fieldnames(AgentRuleLint.SpanRecord))))
    end

    full = JSON.parse(read(SCHEMA_PATH, String); dicttype = Dict{String, Any})
    validator = _line_validator_schema(full)

    @testset "corpus JSONL validates against schema" begin
        for text in _collect_jsonl_live_outputs()
            _validate_jsonl!(text, validator)
        end
    end

    @testset "diagnostic without disposition fails schema validation" begin
        cs = AgentRuleLint.ConfigSource()
        d = AgentRuleLint.Violation(
            "expect-audit",
            AgentRuleLint.Origin.AGENTRULELINT,
            AgentRuleLint.Level.FORBID,
            "test/corpus/block_expect.jl",
            AgentRuleLint.Span(1, 1, 60, 1),
            1,
            "v1:" * repeat('a', 40),
            AgentRuleLint.ExpectStatus.UNFULFILLED,
            false,
            "msg",
            "",
            "",
        )
        res = AgentRuleLint.CheckResult([d], true, 1, cs, 0, 1)
        line = only(
            l for l in split(strip(AgentRuleLint.format_json(res)), '\n'; keepempty = false) if
                JSON.parse(l; dicttype = Dict{String, Any})["type"] == "diagnostic"
        )
        obj = JSON.parse(line; dicttype = Dict{String, Any})
        @test haskey(obj, "disposition")
        delete!(obj, "disposition")
        err = validate(validator, obj)
        @test err !== nothing
    end

    @testset "every schema property appears in corpus output" begin
        required = _property_paths_from_defs(full["\$defs"])
        observed = Set{String}()
        for text in _collect_jsonl_outputs()
            union!(observed, _observed_property_paths(text))
        end
        for path in required
            @test path in observed
        end
    end

    @testset "JSON escapes control characters and round-trips" begin
        msg = string(Char(0x1F)) * "quote\"back\\\\slash" * "café"
        path = "cfg" * string(Char(0x1B)) * "/weird\"path.toml"
        cs = AgentRuleLint.ConfigSource(AgentRuleLint.ConfigSourceKind.PATH, path, "", "")
        d = AgentRuleLint.Violation(
            "project/no-internal-codename",
            AgentRuleLint.Origin.PROJECT,
            AgentRuleLint.Level.DENY,
            "x.jl",
            AgentRuleLint.Span(1, 1, 1, 5),
            1,
            "v1:" * repeat('a', 40),
            AgentRuleLint.ExpectStatus.NONE,
            false,
            msg,
            "",
            "",
        )
        res = AgentRuleLint.CheckResult([d], true, 1, cs, 0, 1)
        js = AgentRuleLint.format_json(res)
        _validate_jsonl!(js, validator)
        hdr = JSON.parse(first(split(strip(js), '\n')); dicttype = Dict{String, Any})
        @test hdr["config_source"]["path"] == path
        diag_line = only(
            l for l in split(strip(js), '\n'; keepempty = false) if
                JSON.parse(l; dicttype = Dict{String, Any})["type"] == "diagnostic"
        )
        diag = JSON.parse(diag_line; dicttype = Dict{String, Any})
        @test diag["message"] == msg
    end
end

@testset "config schema (#105 PR3b)" begin
    pin = _agentrulelint_version_pin()
    pin_prefix = "agentrulelint_version = \"$pin\"\n"

    function cfg(extra::AbstractString)
        return pin_prefix * extra
    end

    @testset "regenerated schema matches committed file" begin
        want = AgentRuleLint.schema_json_text(AgentRuleLint.config_schema())
        got = read(CONFIG_SCHEMA_PATH, String)
        @test want == got
    end

    @testset "check-jsonl schema unchanged by write_schemas" begin
        want = AgentRuleLint.schema_json_text(AgentRuleLint.output_schema())
        got = read(SCHEMA_PATH, String)
        @test want == got
    end

    @testset "explain-list schema matches committed file" begin
        want = AgentRuleLint.schema_json_text(AgentRuleLint.explain_list_schema())
        got = read(EXPLAIN_LIST_SCHEMA_PATH, String)
        @test want == got
    end

    @testset "ConfigValueKind exhaustively mapped" begin
        for kind in instances(AgentRuleLint.ConfigValueKind.T)
            @test AgentRuleLint._config_value_kind_schema(kind) isa Dict{String, Any}
        end
    end

    @testset "level enum complete (mutation contract)" begin
        @test _config_schema_covers_level_enum!()
    end

    full_cfg = JSON.parse(read(CONFIG_SCHEMA_PATH, String); dicttype = Dict{String, Any})
    cfg_validator = _config_schema_validator(full_cfg)

    @testset "loader-only rules listed in description" begin
        desc = String(full_cfg["description"])
        for line in AgentRuleLint.CONFIG_SCHEMA_LOADER_ONLY_RULES
            @test occursin(line, desc)
        end
    end

    @testset "rules properties match RULE_DEFS_BY_ID" begin
        rule_props = keys(full_cfg["properties"]["rules"]["properties"])
        @test sort(collect(String, rule_props)) == sort(collect(keys(AgentRuleLint.RULE_DEFS_BY_ID)))
        @test full_cfg["properties"]["rules"]["additionalProperties"] === false
    end

    @testset "every RULE_DEFS_BY_ID rule section validates" begin
        for id in keys(AgentRuleLint.RULE_DEFS_BY_ID)
            level = id in AgentRuleLint.INTEGRITY_FORBID_RULES ? "forbid" : "deny"
            frag = "[rules.\"$id\"]\nlevel = \"$level\"\n"
            id == AgentRuleLint.SHELL_SAFETY_PRESET_ID &&
                (frag = "presets = [\"shell-safety\"]\n" * frag)
            id == AgentRuleLint.UNSAFE_BOUNDARY_STRICT_PRESET_ID &&
                (frag = "presets = [\"unsafe-boundary/strict\"]\n" * frag)
            _validate_config_toml!(cfg(frag), cfg_validator)
        end
    end

    @testset "config fixtures validate" begin
        @test isfile(REPO_CONFIG_PATH)
        @test isfile(MINIMAL_CONFIG_PATH)
        _validate_config_toml!(read(MINIMAL_CONFIG_PATH, String), cfg_validator)
        _validate_config_toml!(read(REPO_CONFIG_PATH, String), cfg_validator)
        _validate_config_toml!(AgentRuleLint.render_init_config(), cfg_validator)
    end

    @testset "loader pin accept cases validate" begin
        accept_fragments = [
            "",
            """
            exit_severity = \"deny\"
            presets = [\"shell-safety\"]
            project_rules = []
            """,
            "[rules.manifest-sync]\nlevel = \"warn\"\n",
            """
            [rules.expect-audit]
            level = \"forbid\"
            on_allow_rule = \"warn\"
            """,
            """
            [rules.silent-catch]
            level = \"deny\"
            warn_counts_as_handling = true
            """,
            """
            [rules.unsafe-boundary]
            level = \"deny\"
            allow_modules = [\"Foo\"]
            allow_globs = [\"src/*.jl\"]
            """,
            """
            [rules.protected-paths]
            level = \"forbid\"
            project_toml_policy = \"semantic\"
            [[rules.protected-paths.paths]]
            glob = \"x.toml\"
            reason = \"test\"
            on = [\"modified\"]
            """,
            """
            presets = [\"shell-safety\"]
            [rules.\"shell-safety/process-pattern\"]
            level = \"deny\"
            """,
            """
            [[project_rules]]
            id = \"my-rule\"
            level = \"deny\"
            paths = [\"src/**\"]
            forbid_literals = [\"SECRET\"]
            intent = \"i\"
            do_not = \"d\"
            """,
        ]
        for frag in accept_fragments
            _validate_config_toml!(cfg(frag), cfg_validator)
        end
        _validate_config_toml!("agentrulelint_version = \"$pin\"\n", cfg_validator)
    end

    @testset "rule id schema pattern matches loader KEBAB_ID" begin
        @test AgentRuleLint.CONFIG_SCHEMA_RULE_ID_PATTERN == AgentRuleLint.KEBAB_ID.pattern
    end

    @testset "every schema property key accepted by loader (generated from schema)" begin
        root = full_cfg
        sites = _ConfigSchemaKeySite[]
        _collect_config_schema_key_sites!(sites, root, String[])
        @test length(sites) >= length(AgentRuleLint.TOP_LEVEL_CONFIG_TABLE) + 10
        cfg_path = joinpath(ROOT, ".AgentRuleLint.jl.toml")
        for site in sites
            site.key == "agentrulelint_version" && continue
            length(site.path) == 1 && site.path[1] == "rules" && continue
            raw = _build_loader_dict_for_site(root, site)
            @test AgentRuleLint.policy_from_dict(raw, cfg_path) isa AgentRuleLint.PolicyBundle
        end
    end

    @testset "loader pin rejects (key/type/enum) rejected by schema" begin
        schema_reject = [
            ("nope = 1\n",),
            ("default_format = \"xml\"\n",),
            ("max_hits_per_rule = \"twenty\"\n",),
            ("max_hits_per_rule = 5\n",),
            ("exit_severity = \"allow\"\n",),
            ("presets = [\"nope\"]\n",),
            ("[rules.silent-cath]\nlevel = \"deny\"\n",),
            (
                """
                [rules]
                silent-cath = { level = "deny" }
                """,
            ),
            ("[rules.manifest-sync]\nlevel = \"deny\"\nbad = 1\n",),
            ("[rules.manifest-sync]\nlevel = \"mystery\"\n",),
            ("[rules.manifest-sync]\nlevel = \"deny\"\nintent = \"i\"\n",),
            ("[rules.expect-audit]\nlevel = \"forbid\"\ntypo = 1\n",),
            ("[rules.expect-audit]\nlevel = \"forbid\"\non_allow_rule = \"nope\"\n",),
            ("[rules.silent-catch]\nlevel = \"deny\"\ntypo = 1\n",),
            ("[rules.silent-catch]\nlevel = \"deny\"\nwarn_counts_as_handling = 1\n",),
            ("[rules.unsafe-boundary]\nlevel = \"deny\"\ntypo = 1\n",),
            ("[rules.unsafe-boundary]\nlevel = \"deny\"\nallow_modules = \"x\"\n",),
            ("[rules.protected-paths]\nlevel = \"forbid\"\nextra = 1\n",),
            (
                """
                [rules.protected-paths]
                level = \"forbid\"
                [[rules.protected-paths.paths]]
                glob = \"x\"
                reason = \"r\"
                bogus = 1
                """,
            ),
            ("[rules.protected-paths]\nlevel = \"forbid\"\nproject_toml_policy = \"strict\"\n",),
            (
                """
                [rules.protected-paths]
                level = \"forbid\"
                [[rules.protected-paths.paths]]
                glob = \"x\"
                reason = \"r\"
                on = [\"bogus\"]
                """,
            ),
            (
                """
                presets = [\"unsafe-boundary/strict\"]
                [rules.\"unsafe-boundary/strict\"]
                level = \"warn\"
                bad = 1
                """,
            ),
            (
                """
                presets = [\"shell-safety\"]
                [rules.\"shell-safety/process-pattern\"]
                level = \"nope\"
                """,
            ),
            (
                """
                [[project_rules]]
                id = \"my-rule\"
                level = \"deny\"
                paths = []
                forbid_literals = []
                extra = 1
                """,
            ),
            (
                """
                [[project_rules]]
                id = \"MyRule\"
                level = \"deny\"
                paths = []
                forbid_literals = []
                """,
            ),
        ]
        for (frag,) in schema_reject
            _expect_config_schema_reject!(cfg(frag), cfg_validator)
        end
        _expect_config_schema_reject!("", cfg_validator)
    end

    @testset "loader rejects schema cannot express" begin
        cases = [
            (
                _LOADER_ONLY_REJECT_CASES[1][1],
                cfg("[rules.silent-catch]\nlevel = \"deny\"\ndo_not = \"x\"\n"),
                _LOADER_ONLY_REJECT_CASES[1][3],
            ),
            (
                _LOADER_ONLY_REJECT_CASES[2][1],
                cfg("[rules.protected-paths]\nlevel = \"allow\"\n"),
                _LOADER_ONLY_REJECT_CASES[2][3],
            ),
            (
                _LOADER_ONLY_REJECT_CASES[3][1],
                cfg(
                    """
                    [rules.\"unsafe-boundary/strict\"]
                    level = \"warn\"
                    """,
                ),
                _LOADER_ONLY_REJECT_CASES[3][3],
            ),
            _LOADER_ONLY_REJECT_CASES[4],
        ]
        for (label, body, why) in cases
            if label == _LOADER_ONLY_REJECT_CASES[1][1]
                _expect_config_schema_reject!(body, cfg_validator)
            else
                _validate_config_toml!(body, cfg_validator)
            end
            err = try
                raw = AgentRuleLint.load_toml_string(body, "fixture")
                AgentRuleLint.policy_from_dict(raw, joinpath(ROOT, ".AgentRuleLint.jl.toml"))
                nothing
            catch err
                err
            end
            err isa AgentRuleLint.ConfigError || error("expected ConfigError for $label")
            @test occursin(why, err.msg)
            @test !isempty(label)
            @test !isempty(why)
        end
    end
end
