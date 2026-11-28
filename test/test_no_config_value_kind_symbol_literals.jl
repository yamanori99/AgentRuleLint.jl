# Guard: `src/` must not use ConfigValueKind quote literals (e.g. `:level`, `:string`)
# outside conversion functions (issue #105 3a). Syntax scan via parse_source.

include(joinpath(@__DIR__, "enum_symbol_guard_common.jl"))
using .EnumSymbolGuard: scan_enum_symbol_source, collect_src_enum_symbol_violations

const _CVK_PROBE_REL = "src/__config_value_kind_symbol_guard_probe__.jl"

function _config_value_kind_symbol_names()
    names = String[]
    for x in instances(AgentRuleLint.ConfigValueKind.T)
        push!(names, AgentRuleLint.wire_name(x))
        push!(names, lowercase(String(Symbol(x))))
    end
    return Set(unique(names))
end

const _CVK_NAMES = _config_value_kind_symbol_names()

const _CVK_SYMBOL_ALLOWLIST = Tuple{String, String, String}[
    ("src/AgentRuleLint.jl", "exit_severity", "CLI opts dict key :exit_severity (not ConfigValueKind)"),
    ("src/runner.jl", "exit_severity", "check() kwargs :exit_severity (not ConfigValueKind)"),
    ("src/config.jl", "warn_counts_as_handling", "RuleSpec extra dict key in loader (not ConfigValueKind)"),
    (
        "src/rules/silent_catch.jl",
        "warn_counts_as_handling",
        "RuleSpec extra / default dict keys (not ConfigValueKind)",
    ),
]

@testset "src/ ConfigValueKind Symbol literal guard" begin
    @testset "syntax scan finds quote literals (probe sources)" begin
        v, _ = scan_enum_symbol_source(
            _CVK_PROBE_REL,
            "entry.kind == :level\n",
            _CVK_NAMES,
            _CVK_SYMBOL_ALLOWLIST,
        )
        @test any(x -> x[2] == 1 && x[3] == "level", v)
        v, _ = scan_enum_symbol_source(
            _CVK_PROBE_REL,
            "x = :string_array\n",
            _CVK_NAMES,
            _CVK_SYMBOL_ALLOWLIST,
        )
        @test any(x -> x[3] == "string_array", v)
        comment_only = "# :output_format\n"
        v, _ = scan_enum_symbol_source(_CVK_PROBE_REL, comment_only, _CVK_NAMES, _CVK_SYMBOL_ALLOWLIST)
        @test isempty(v)
        str_only = "s = \":level\"\n"
        v, _ = scan_enum_symbol_source(_CVK_PROBE_REL, str_only, _CVK_NAMES, _CVK_SYMBOL_ALLOWLIST)
        @test isempty(v)
        in_wire_name = "function wire_name(x::ConfigValueKind.T)::String\n    return lowercase(String(Symbol(x)))\nend\n"
        v, _ = scan_enum_symbol_source(_CVK_PROBE_REL, in_wire_name, _CVK_NAMES, _CVK_SYMBOL_ALLOWLIST)
        @test isempty(v)
    end

    @testset "full src scan includes config.jl" begin
        scanned = String[]
        src_dir = joinpath(ROOT, "src")
        for (root, _, files) in walkdir(src_dir)
            for f in files
                endswith(f, ".jl") || continue
                push!(scanned, replace(relpath(joinpath(root, f), ROOT), '\\' => '/'))
            end
        end
        @test "src/config.jl" in scanned
        @test "src/config_keys.jl" in scanned
        @test "src/exit_severity.jl" in scanned
    end

    violations, used = collect_src_enum_symbol_violations(ROOT, _CVK_NAMES, _CVK_SYMBOL_ALLOWLIST)
    for (file, line, name, snippet) in violations
        @error "ConfigValueKind Symbol literal outside conversion functions / allowlist" file line name snippet
    end
    @test isempty(violations)

    stale = [(f, id) for (f, id, _) in _CVK_SYMBOL_ALLOWLIST if (f, id) ∉ used]
    @test isempty(stale) || error(
        "allowlist entries with no use in src/: $(join(["$f:$id" for (f, id) in stale], ", "))",
    )
end
