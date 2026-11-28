include("mutation_lib.jl")

const _CONFIG_SCHEMA_LEVEL_ENUM_VERIFY = """
using AgentRuleLint
schema = AgentRuleLint.config_schema()
rules = schema["properties"]["rules"]["properties"]
level = rules["manifest-sync"]["properties"]["level"]
have = Set(String.(level["enum"]))
want = Set(AgentRuleLint.wire_name.(instances(AgentRuleLint.Level.T)))
if isempty(setdiff(want, have))
    exit(0)
else
    exit(42)
end
"""

run_source_mutation(;
    name = "config schema level enum complete",
    rel_path = "src/schema.jl",
    needle = """
        elseif kind == ConfigValueKind.LEVEL
            return Dict{String, Any}("type" => "string", "enum" => _sorted_wire_names(Level.T))
    """,
    replacement = """
        elseif kind == ConfigValueKind.LEVEL
            xs = _sorted_wire_names(Level.T)
            return Dict{String, Any}(
                "type" => "string",
                "enum" => filter(x -> x != "allow", xs),
            )
    """,
    verify = root -> mutation_verify_script(root, _CONFIG_SCHEMA_LEVEL_ENUM_VERIFY; dir = root),
)
