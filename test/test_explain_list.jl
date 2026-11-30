using AgentRuleLint
using JSON
using JSONSchema
using Test

const EXPLAIN_LIST_GOLDEN_DIR = joinpath(ROOT, "test", "goldens", "explain_list")
const EXPLAIN_LIST_SCHEMA_PATH = joinpath(ROOT, "schemas", "explain-list.schema.json")

function _explain_list_ids_from_human(text::AbstractString)
    lines = split(strip(text), '\n'; keepempty = false)
    length(lines) >= 2 || return String[]
    return String[split(lines[i], '\t')[1] for i in 2:length(lines)]
end

function _explain_list_ids_from_json(text::AbstractString)
    obj = JSON.parse(String(strip(text)); dicttype = Dict{String, Any})
    return String[get(r, "id", "") for r in obj["rules"]]
end

@testset "explain --list" begin
    @testset "human golden" begin
        got = AgentRuleLint.format_explain_list_human()
        want = read(joinpath(EXPLAIN_LIST_GOLDEN_DIR, "human.txt"), String)
        @test got == want
        @test startswith(got, AgentRuleLint.EXPLAIN_LIST_DEFAULTS_NOTE)
    end

    @testset "json golden and schema" begin
        got = AgentRuleLint.format_explain_list_json()
        want = read(joinpath(EXPLAIN_LIST_GOLDEN_DIR, "json.txt"), String)
        @test got == want
        schema = JSON.parse(read(EXPLAIN_LIST_SCHEMA_PATH, String); dicttype = Dict{String, Any})
        validator = Schema(schema)
        err = validate(validator, JSON.parse(got; dicttype = Dict{String, Any}))
        err === nothing || error("explain-list schema validation failed: $err")
    end

    @testset "lists every RuleDef id" begin
        want = sort!([def.id for def in AgentRuleLint.RULE_DEFS])
        human_ids = _explain_list_ids_from_human(AgentRuleLint.format_explain_list_human())
        json_ids = _explain_list_ids_from_json(AgentRuleLint.format_explain_list_json())
        @test sort(human_ids) == want
        @test sort(json_ids) == want
        @test human_ids == json_ids
    end

    @testset "enabled_by_default matches DEFAULT_ACTIVE_BUILTIN_RULE_IDS" begin
        active = Set(String.(AgentRuleLint.DEFAULT_ACTIVE_BUILTIN_RULE_IDS))
        for line in split(strip(AgentRuleLint.format_explain_list_human()), '\n'; keepempty = false)[2:end]
            parts = split(line, '\t')
            @test length(parts) == 6
            id, en = parts[1], parts[3]
            @test en in ("on", "off")
            @test (id in active) == (en == "on")
        end
        obj = JSON.parse(AgentRuleLint.format_explain_list_json(); dicttype = Dict{String, Any})
        for row in obj["rules"]
            id = String(row["id"])
            eb = Bool(row["enabled_by_default"])
            @test (id in active) == eb
            if row["preset"] === nothing
                @test AgentRuleLint.rule_def_preset_name(AgentRuleLint.RULE_DEFS_BY_ID[id]) == "-"
            else
                @test row["preset"] isa String
            end
        end
    end

    @testset "cli" begin
        cd(ROOT) do
            @test AgentRuleLint.cli_main(["explain", "--list"]) == 0
            @test AgentRuleLint.cli_main(["explain", "--list", "--format", "json"]) == 0
            @test AgentRuleLint.cli_main(["explain"]) == 2
            @test AgentRuleLint.cli_main(["explain", "expect-audit"]) == 0
            @test AgentRuleLint.cli_main(["explain", "--list", "expect-audit"]) == 2
            @test AgentRuleLint.cli_main(["check", "--list"]) == 2
        end
    end

    @testset "explain --help documents --list" begin
        path = tempname()
        try
            code = open(path, "w") do out_io
                redirect_stdout(out_io) do
                    AgentRuleLint.cli_main(["explain", "--help"])
                end
            end
            @test code == 0
            @test occursin("--list", read(path, String))
        finally
            rm(path; force = true)
        end
    end
end
