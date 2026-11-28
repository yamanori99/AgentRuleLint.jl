include("mutation_lib.jl")

const _CVK_GUARD_VERIFY = """
using AgentRuleLint
include(joinpath(pwd(), "test", "enum_symbol_guard_common.jl"))
using .EnumSymbolGuard: collect_src_enum_symbol_violations
names = Set{String}()
for x in instances(AgentRuleLint.ConfigValueKind.T)
    push!(names, AgentRuleLint.wire_name(x))
    push!(names, lowercase(String(Symbol(x))))
end
allow = [
    ("src/AgentRuleLint.jl", "exit_severity", "CLI"),
    ("src/runner.jl", "exit_severity", "kwargs"),
    ("src/config.jl", "warn_counts_as_handling", "extra"),
    ("src/rules/silent_catch.jl", "warn_counts_as_handling", "extra"),
]
cfg = joinpath(pwd(), "src", "config.jl")
write(cfg, read(cfg, String) * "\\nentry.kind == :level\\n")
violations, _ = collect_src_enum_symbol_violations(pwd(), names, allow)
if any(v -> v[1] == "src/config.jl" && v[3] == "level", violations)
    exit(0)
else
    exit(42)
end
"""

run_source_mutation(;
    name = "ConfigValueKind guard must scan src/config.jl",
    rel_path = "test/enum_symbol_guard_common.jl",
    needle = "for path in _enum_symbol_src_julia_files(src)",
    replacement = "for path in filter(p -> !endswith(String(p), \"config.jl\"), _enum_symbol_src_julia_files(src))",
    verify = root -> mutation_verify_script(root, _CVK_GUARD_VERIFY; dir = root),
)
