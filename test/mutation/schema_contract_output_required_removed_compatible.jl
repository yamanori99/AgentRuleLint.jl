include("mutation_lib.jl")

function _schema_contract_output_verify_script(repo_root::AbstractString)
    return join(
        [
            "const SCHEMA_CONTRACT_ROOT = $(repr(abspath(String(repo_root))))",
            "include(joinpath(SCHEMA_CONTRACT_ROOT, \"test\", \"schema_contract_lib.jl\"))",
            "old = Dict{String, Any}(",
            "    \"type\" => \"object\",",
            "    \"properties\" => Dict(\"a\" => Dict(\"type\" => \"string\")),",
            "    \"required\" => [\"a\"],",
            ")",
            "new = Dict{String, Any}(",
            "    \"type\" => \"object\",",
            "    \"properties\" => Dict(\"a\" => Dict(\"type\" => \"string\")),",
            ")",
            "ch = classify_json_schema_diff(old, new; direction = SCHEMA_OUTPUT)",
            "if any(c -> !c.compatible && occursin(\"required property removed\", c.reason), ch)",
            "    exit(0)",
            "else",
            "    exit(42)",
            "end",
        ],
        '\n',
    )
end

run_source_mutation(;
    name = "schema contract output required removal breaking",
    rel_path = "test/schema_contract_lib.jl",
    needle = raw"""        _push_change!(out, path, false, "required property removed: $k")""",
    replacement = raw"""        _push_change!(out, path, true, "required property removed: $k")""",
    verify = root -> mutation_verify_script(root, _schema_contract_output_verify_script(root); dir = root),
)
