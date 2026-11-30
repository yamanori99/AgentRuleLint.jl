# Guard: `src/` must not use RuleClassification quote literals outside wire_name (issue #104).

include(joinpath(@__DIR__, "enum_symbol_guard_common.jl"))
using .EnumSymbolGuard: scan_enum_symbol_source, collect_src_enum_symbol_violations

const _RULE_CLASSIFICATION_PROBE_REL = "src/__rule_classification_symbol_guard_probe__.jl"
const _RULE_CLASSIFICATION_NAMES = Set(["exact", "heuristic", "per_row"])
const _RULE_CLASSIFICATION_SYMBOL_ALLOWLIST = Tuple{String, String, String}[]

@testset "src/ RuleClassification Symbol literal guard" begin
    @testset "syntax scan finds quote literals (probe sources)" begin
        v, _ = scan_enum_symbol_source(
            _RULE_CLASSIFICATION_PROBE_REL,
            "x = :exact\n",
            _RULE_CLASSIFICATION_NAMES,
            _RULE_CLASSIFICATION_SYMBOL_ALLOWLIST,
        )
        @test any(x -> x[3] == "exact", v)
        comment_only = "# :heuristic\n"
        v, _ = scan_enum_symbol_source(
            _RULE_CLASSIFICATION_PROBE_REL,
            comment_only,
            _RULE_CLASSIFICATION_NAMES,
            _RULE_CLASSIFICATION_SYMBOL_ALLOWLIST,
        )
        @test isempty(v)
    end

    violations, used = collect_src_enum_symbol_violations(
        ROOT,
        _RULE_CLASSIFICATION_NAMES,
        _RULE_CLASSIFICATION_SYMBOL_ALLOWLIST,
    )
    for (file, line, name, snippet) in violations
        @error "RuleClassification Symbol literal outside conversion functions / allowlist" file line name snippet
    end
    @test isempty(violations)

    stale = [(f, id) for (f, id, _) in _RULE_CLASSIFICATION_SYMBOL_ALLOWLIST if (f, id) ∉ used]
    @test isempty(stale) || error(
        "allowlist entries with no use in src/: $(join(["$f:$id" for (f, id) in stale], ", "))",
    )
end
