include(joinpath(@__DIR__, "schema_contract_lib.jl"))

using Test

function _fixture_schema(;
        props = Dict{String, Any}("foo" => Dict{String, Any}("type" => "string")),
        required::Vector{String} = String[],
        enum_vals::Union{Nothing, Vector} = nothing,
        type_val::Union{Nothing, Any} = "object",
    )
    node = Dict{String, Any}(
        "type" => type_val,
        "properties" => props,
        "additionalProperties" => false,
    )
    !isempty(required) && (node["required"] = required)
    enum_vals !== nothing && (node["enum"] = enum_vals)
    return node
end

function _expect_contract_version_error(f)
    try
        f()
        return false
    catch err
        err isa ErrorException || rethrow(err)
        return occursin("schema contract: version", err.msg)
    end
end

function _init_contract_fixture!(dir::AbstractString)
    init_git_repo!(dir)
    mkpath(joinpath(dir, "schemas"))
    mkpath(joinpath(dir, "src"))
    write(
        joinpath(dir, "Project.toml"),
        """
        name = "Fixture"
        version = "0.1.0"
        """,
    )
    write(
        joinpath(dir, "src", "fingerprints.jl"),
        read(joinpath(ROOT, "src", "fingerprints.jl"), String),
    )
    write(
        joinpath(dir, "schemas", "config.schema.json"),
        """
        {
          "type": "object",
          "additionalProperties": false,
          "properties": {
            "alpha": { "type": "string" }
          }
        }
        """,
    )
    git_commit_all!(dir, "base")
    AgentRuleLint.run_git_cmd(dir, "tag", "v0.1.0"; cwd = dir)
    return nothing
end

@testset "schema contract classifier (#111)" begin
    for direction in (SCHEMA_INPUT, SCHEMA_OUTPUT)
        label = direction == SCHEMA_INPUT ? "input" : "output"
        @testset "optional property added [$label] (compatible)" begin
            old = _fixture_schema(props = Dict{String, Any}("a" => Dict{String, Any}("type" => "string")))
            new = _fixture_schema(
                props = Dict{String, Any}(
                    "a" => Dict{String, Any}("type" => "string"),
                    "b" => Dict{String, Any}("type" => "integer"),
                ),
            )
            ch = classify_json_schema_diff(old, new; direction)
            @test any(c -> c.compatible && occursin("optional property added", c.reason), ch)
            @test !any(!c.compatible for c in ch)
        end

        @testset "property removed [$label] (breaking)" begin
            old = _fixture_schema(
                props = Dict{String, Any}(
                    "a" => Dict{String, Any}("type" => "string"),
                    "b" => Dict{String, Any}("type" => "integer"),
                ),
            )
            new = _fixture_schema(props = Dict{String, Any}("a" => Dict{String, Any}("type" => "string")))
            ch = classify_json_schema_diff(old, new; direction)
            @test any(c -> !c.compatible && occursin("property removed", c.reason), ch)
        end

        @testset "enum value added [$label] (compatible)" begin
            old = Dict{String, Any}("type" => "string", "enum" => ["a", "b"])
            new = Dict{String, Any}("type" => "string", "enum" => ["a", "b", "c"])
            ch = classify_json_schema_diff(old, new; direction)
            @test any(c -> c.compatible && occursin("enum value added", c.reason), ch)
        end

        @testset "enum value removed [$label] (breaking)" begin
            old = Dict{String, Any}("type" => "string", "enum" => ["a", "b", "c"])
            new = Dict{String, Any}("type" => "string", "enum" => ["a", "b"])
            ch = classify_json_schema_diff(old, new; direction)
            @test any(c -> !c.compatible && occursin("enum value removed", c.reason), ch)
        end

        @testset "type changed [$label] (breaking)" begin
            old = Dict{String, Any}("type" => "string")
            new = Dict{String, Any}("type" => "integer")
            ch = classify_json_schema_diff(old, new; direction)
            @test any(c -> !c.compatible && c.reason == "type changed", ch)
        end

        @testset "type narrowed [$label] (breaking)" begin
            old = Dict{String, Any}("type" => ["string", "integer"])
            new = Dict{String, Any}("type" => "string")
            ch = classify_json_schema_diff(old, new; direction)
            @test any(c -> !c.compatible && c.reason == "type narrowed", ch)
        end

        @testset "unrecognized key [$label] (breaking)" begin
            old = Dict{String, Any}("type" => "string", "format" => "date")
            new = Dict{String, Any}("type" => "string", "format" => "date-time")
            ch = classify_json_schema_diff(old, new; direction)
            @test any(c -> !c.compatible && occursin("unrecognized schema change", c.reason), ch)
        end
    end

    @testset "required property added input (breaking)" begin
        old = _fixture_schema(
            props = Dict{String, Any}(
                "a" => Dict{String, Any}("type" => "string"),
                "b" => Dict{String, Any}("type" => "integer"),
            ),
        )
        new = _fixture_schema(
            props = Dict{String, Any}(
                "a" => Dict{String, Any}("type" => "string"),
                "b" => Dict{String, Any}("type" => "integer"),
            ),
            required = ["b"],
        )
        ch = classify_json_schema_diff(old, new; direction = SCHEMA_INPUT)
        @test any(c -> !c.compatible && occursin("required property added", c.reason), ch)
    end

    @testset "required property added output (compatible)" begin
        ch = classify_json_schema_diff(
            _fixture_schema(
                props = Dict{String, Any}(
                    "a" => Dict{String, Any}("type" => "string"),
                    "b" => Dict{String, Any}("type" => "integer"),
                ),
            ),
            _fixture_schema(
                props = Dict{String, Any}(
                    "a" => Dict{String, Any}("type" => "string"),
                    "b" => Dict{String, Any}("type" => "integer"),
                ),
                required = ["b"],
            );
            direction = SCHEMA_OUTPUT,
        )
        @test any(c -> c.compatible && occursin("required property added", c.reason), ch)
        @test !any(!c.compatible for c in ch)
    end

    @testset "required property removed input (compatible)" begin
        old = _fixture_schema(
            props = Dict{String, Any}("a" => Dict{String, Any}("type" => "string")),
            required = ["a"],
        )
        new = _fixture_schema(props = Dict{String, Any}("a" => Dict{String, Any}("type" => "string")))
        ch = classify_json_schema_diff(old, new; direction = SCHEMA_INPUT)
        @test any(c -> c.compatible && occursin("required property removed", c.reason), ch)
        @test !any(!c.compatible for c in ch)
    end

    @testset "required property removed output (breaking)" begin
        old = _fixture_schema(
            props = Dict{String, Any}("a" => Dict{String, Any}("type" => "string")),
            required = ["a"],
        )
        new = _fixture_schema(props = Dict{String, Any}("a" => Dict{String, Any}("type" => "string")))
        ch = classify_json_schema_diff(old, new; direction = SCHEMA_OUTPUT)
        @test any(c -> !c.compatible && occursin("required property removed", c.reason), ch)
    end

    @testset "documentation-only change needs no bump" begin
        for direction in (SCHEMA_INPUT, SCHEMA_OUTPUT)
            old = Dict{String, Any}("type" => "string", "description" => "old text")
            new = Dict{String, Any}("type" => "string", "description" => "new text", "title" => "T")
            @test isempty(classify_json_schema_diff(old, new; direction))
        end
        rel = VersionNumber(0, 1, 0)
        @test minimum_bumped_version(rel, SchemaContractChange[]) == rel
    end

    @testset "pattern change beside description is breaking" begin
        old = Dict{String, Any}(
            "type" => "string",
            "pattern" => "^a",
            "description" => "was",
        )
        new = Dict{String, Any}(
            "type" => "string",
            "pattern" => "^b",
            "description" => "now",
        )
        ch = classify_json_schema_diff(old, new; direction = SCHEMA_INPUT)
        @test any(c -> !c.compatible && occursin("schema constraint changed: pattern", c.reason), ch)
    end

    @testset "schema file direction table" begin
        @test schema_contract_direction("schemas/config.schema.json") == SCHEMA_INPUT
        @test schema_contract_direction("schemas/check-jsonl.schema.json") == SCHEMA_OUTPUT
        @test schema_contract_direction("schemas/unknown.schema.json") === nothing
    end

    @testset "unknown schema file is fail-closed breaking" begin
        dir = mktempdir()
        try
            init_git_repo!(dir)
            mkpath(joinpath(dir, "schemas"))
            mkpath(joinpath(dir, "src"))
            write(joinpath(dir, "Project.toml"), "version = \"0.1.0\"\n")
            write(
                joinpath(dir, "schemas", "mystery.schema.json"),
                "{\"type\":\"object\"}\n",
            )
            write(
                joinpath(dir, "src", "fingerprints.jl"),
                read(joinpath(ROOT, "src", "fingerprints.jl"), String),
            )
            git_commit_all!(dir, "base")
            AgentRuleLint.run_git_cmd(dir, "tag", "v0.1.0"; cwd = dir)
            write(joinpath(dir, "schemas", "mystery.schema.json"), "{\"type\":\"object\",\"title\":\"x\"}\n")
            git_commit_all!(dir, "head change")
            read_git(repo, args...) = git_read(repo, args...)
            threw = _expect_contract_version_error() do
                verify_schema_contract_semver!(dir; read_git_file = read_git)
            end
            @test threw
        finally
            rm(dir; recursive = true, force = true)
        end
    end

    @testset "rename treated as remove plus add (breaking)" begin
        old = _fixture_schema(props = Dict{String, Any}("old_name" => Dict{String, Any}("type" => "string")))
        new = _fixture_schema(props = Dict{String, Any}("new_name" => Dict{String, Any}("type" => "string")))
        ch = classify_json_schema_diff(old, new; direction = SCHEMA_INPUT)
        @test any(c -> !c.compatible && occursin("property removed", c.reason), ch)
        @test any(c -> c.compatible && occursin("optional property added", c.reason), ch)
    end

    @testset "fingerprint generation v1 to v2 (breaking)" begin
        old = read(joinpath(ROOT, "src", "fingerprints.jl"), String)
        new = replace(old, "v1:" => "v2:", count = 2)
        ch = classify_fingerprint_generation_diff(old, new)
        @test any(c -> !c.compatible && occursin("fingerprint generation bumped", c.reason), ch)
    end

    @testset "minimum version rules (0.x and 1.x)" begin
        rel = VersionNumber(0, 1, 0)
        bc = [SchemaContractChange("/", false, "property removed: x")]
        @test minimum_bumped_version(rel, bc) == VersionNumber(0, 2, 0)
        cc = [SchemaContractChange("/", true, "enum value added: \"x\"")]
        @test minimum_bumped_version(rel, cc) == VersionNumber(0, 1, 1)
        ok, req = version_meets_schema_contract_bump(rel, VersionNumber(0, 1, 1), cc)
        @test ok && req == VersionNumber(0, 1, 1)
        rel1 = VersionNumber(1, 2, 3)
        @test minimum_bumped_version(rel1, bc) == VersionNumber(2, 0, 0)
        @test minimum_bumped_version(rel1, cc) == VersionNumber(1, 3, 0)
    end

    @testset "hermetic git fixture with release tag" begin
        dir = mktempdir()
        try
            _init_contract_fixture!(dir)
            read_git(repo, args...) = git_read(repo, args...)
            @test verify_schema_contract_semver!(dir; read_git_file = read_git) === true

            schema_path = joinpath(dir, "schemas", "config.schema.json")
            sch = _json_dict(read(schema_path, String))
            prop = get(sch["properties"], "alpha", Dict{String, Any}())
            prop["enum"] = ["x", "y", "z"]
            sch["properties"]["alpha"] = prop
            write(schema_path, JSON.json(sch))
            git_commit_all!(dir, "add enum without bump")
            @test _expect_contract_version_error() do
                verify_schema_contract_semver!(dir; read_git_file = read_git)
            end

            write(
                joinpath(dir, "Project.toml"),
                """
                name = "Fixture"
                version = "0.1.1"
                """,
            )
            git_commit_all!(dir, "bump patch for enum")
            @test verify_schema_contract_semver!(dir; read_git_file = read_git) === true
        finally
            rm(dir; recursive = true, force = true)
        end
    end

    @testset "no release tag prints skip line" begin
        dir = mktempdir()
        try
            init_git_repo!(dir)
            mkpath(joinpath(dir, "schemas"))
            write(joinpath(dir, "schemas", "x.schema.json"), "{}")
            write(joinpath(dir, "Project.toml"), "version = \"0.0.1\"\n")
            git_commit_all!(dir, "no tag")
            read_git(repo, args...) = git_read(repo, args...)
            buf = IOBuffer()
            @test verify_schema_contract_semver!(dir; read_git_file = read_git, io = buf) === true
            @test occursin(SCHEMA_CONTRACT_SKIP_LINE, String(take!(buf)))
        finally
            rm(dir; recursive = true, force = true)
        end
    end

    @testset "repository gate (no tag before first release)" begin
        buf = IOBuffer()
        @test verify_schema_contract_semver!(ROOT; io = buf) === true
        @test occursin(SCHEMA_CONTRACT_SKIP_LINE, String(take!(buf)))
    end
end
