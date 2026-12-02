using JSON
using JSONSchema
using Test

const _RUN_LOG_SCHEMA_PATH = joinpath(@__DIR__, "..", "schemas", "config.schema.json")
const _JSONL_SCHEMA_PATH = joinpath(@__DIR__, "..", "schemas", "check-jsonl.schema.json")

function _config_with_run_log(log_dir::AbstractString)
    ver = agentrulelint_version_pin()
    return """
    agentrulelint_version = \"$ver\"

    [run_log]
    path = \"$log_dir\"

    [[project_rules]]
    id = \"log-fixture\"
    level = \"deny\"
    paths = [\"**\"]
    forbid_literals = [\"RUNLOG_FORBIDDEN\"]
    intent = \"\"
    do_not = \"\"
    """
end

function _validate_jsonl_lines!(text::AbstractString)
    full = JSON.parse(read(_JSONL_SCHEMA_PATH, String); dicttype = Dict{String, Any})
    validator = Schema(Dict("\$defs" => full["\$defs"], "oneOf" => full["items"]["oneOf"]))
    header_required = Set(full["\$defs"]["header"]["required"])
    for (i, line) in enumerate(split(strip(text), '\n'; keepempty = false))
        obj = JSON.parse(line; dicttype = Dict{String, Any})
        if String(obj["type"]) == "header"
            for k in header_required
                haskey(obj, k) || error("run log header missing required key $k at line $i")
            end
            continue
        end
        err = validate(validator, obj)
        err === nothing || error("schema validation failed at line $i: $err")
    end
    return nothing
end

function _run_log_jsonl_dir(root::AbstractString, subdir::AbstractString = "runlog")
    return joinpath(root, subdir)
end

function _run_log_jsonl_files(root::AbstractString, subdir::AbstractString = "runlog")
    log_dir = _run_log_jsonl_dir(root, subdir)
    return sort(filter(f -> endswith(f, ".jsonl"), readdir(log_dir)))
end

function _run_log_lines(root::AbstractString; expected::Int = 1, subdir::AbstractString = "runlog")
    files = _run_log_jsonl_files(root, subdir)
    @test length(files) == expected
    return split(read(joinpath(_run_log_jsonl_dir(root, subdir), files[end]), String), '\n'; keepempty = false)
end

function _capture_cli_stderr(f)
    err_path = mktemp()[1]
    code = open(err_path, "w") do err_io
        redirect_stderr(err_io) do
            return f()
        end
    end
    return code, read(err_path, String)
end

@testset "run log (#343)" begin
    @testset "off by default" begin
        dir = abspath(mktempdir())
        try
            init_git_repo!(dir)
            ver = agentrulelint_version_pin()
            write(
                joinpath(dir, ".AgentRuleLint.jl.toml"),
                "agentrulelint_version = \"$ver\"\n",
            )
            write(joinpath(dir, "ok.jl"), "x = 1\n")
            git_commit_all!(dir, "base")
            cd(dir) do
                @test AgentRuleLint.cli_main(["check"]) == 0
                @test !isdir(joinpath(dir, "runlog"))
            end
        finally
            rm(dir, recursive = true, force = true)
        end
    end

    @testset "config schema: run_log table" begin
        full = JSON.parse(read(_RUN_LOG_SCHEMA_PATH, String); dicttype = Dict{String, Any})
        ver = agentrulelint_version_pin()
        good = Dict{String, Any}(
            "agentrulelint_version" => ver,
            "run_log" => Dict("path" => "runlog"),
        )
        @test validate(Schema(full), good) === nothing
        bad = Dict{String, Any}(
            "agentrulelint_version" => ver,
            "run_log" => Dict("path" => "runlog", "extra" => true),
        )
        @test validate(Schema(full), bad) !== nothing
    end

    @testset "run log JSONL auto-excluded from default scan" begin
        dir = abspath(mktempdir())
        try
            init_git_repo!(dir)
            write(joinpath(dir, ".AgentRuleLint.jl.toml"), _config_with_run_log("runlog"))
            write(joinpath(dir, "sample.jl"), "x = \"RUNLOG_FORBIDDEN\"\n")
            git_commit_all!(dir, "base")
            cd(dir) do
                @test AgentRuleLint.cli_main(["check"]) == 1
                policy = AgentRuleLint.load_policy(dir)
                @test AgentRuleLint.path_matches_glob(
                    "runlog/20260101T000000Z-deadbeef.jsonl",
                    policy.files_exclude_regexes,
                )
                @test !AgentRuleLint.path_matches_glob("runlog/notes.txt", policy.files_exclude_regexes)
                res = AgentRuleLint.check(dir)
                log_hits = filter(v -> startswith(AgentRuleLint.normalize_path(v.path), "runlog/"), res.violations)
                @test isempty(log_hits)
            end
        finally
            rm(dir, recursive = true, force = true)
        end
    end

    @testset "files.exclude cannot use run log directory as a hiding place" begin
        dir = abspath(mktempdir())
        try
            init_git_repo!(dir)
            ver = agentrulelint_version_pin()
            write(
                joinpath(dir, ".AgentRuleLint.jl.toml"),
                """
                agentrulelint_version = \"$ver\"

                [run_log]
                path = \"runlog\"

                [files]
                exclude = [\"runlog/**\"]
                """,
            )
            write(joinpath(dir, "a.jl"), "1\n")
            git_commit_all!(dir, "cfg")
            cd(dir) do
                @test AgentRuleLint.cli_main(["check"]) == 2
            end
        finally
            rm(dir, recursive = true, force = true)
        end
    end

    @testset "unknown run_log key is config error" begin
        dir = abspath(mktempdir())
        try
            init_git_repo!(dir)
            ver = agentrulelint_version_pin()
            write(
                joinpath(dir, ".AgentRuleLint.jl.toml"),
                """
                agentrulelint_version = \"$ver\"

                [run_log]
                path = \"runlog\"
                rotate = true
                """,
            )
            git_commit_all!(dir, "cfg")
            cd(dir) do
                @test AgentRuleLint.cli_main(["check"]) == 2
            end
        finally
            rm(dir, recursive = true, force = true)
        end
    end

    @testset "file naming, records, and parity with --format=json" begin
        dir = abspath(mktempdir())
        try
            init_git_repo!(dir)
            write(joinpath(dir, ".AgentRuleLint.jl.toml"), _config_with_run_log("runlog"))
            write(joinpath(dir, "sample.jl"), "x = \"RUNLOG_FORBIDDEN\"\n")
            git_commit_all!(dir, "base")
            cd(dir) do
                res = AgentRuleLint.check(dir)
                @test res.exit_code == 1
                json_text = AgentRuleLint.format_json(res)
                @test AgentRuleLint.cli_main(["check"]) == 1
                log_lines = _run_log_lines(dir)
                @test length(log_lines) == length(split(strip(json_text), '\n'; keepempty = false))
                _validate_jsonl_lines!(join(log_lines, '\n'))
                log_objs = [JSON.parse(l; dicttype = Dict{String, Any}) for l in log_lines]
                json_objs = [JSON.parse(l; dicttype = Dict{String, Any}) for l in split(strip(json_text), '\n'; keepempty = false)]
                log_hdr = log_objs[1]
                json_hdr = json_objs[1]
                for k in keys(json_hdr)
                    @test log_hdr[k] == json_hdr[k]
                end
                @test haskey(log_hdr, "invocation_argv")
                @test haskey(log_hdr, "head_sha")
                @test all(!occursin(homedir(), a) for a in log_hdr["invocation_argv"])
                @test log_objs[end] == json_objs[end]
                @test log_objs[2:(end - 1)] == json_objs[2:(end - 1)]
                fname = only(_run_log_jsonl_files(dir))
                @test occursin(r"^\d{8}T\d{6}Z-[0-9a-f]{7}(-\d+)?\.jsonl$", fname)
            end
        finally
            rm(dir, recursive = true, force = true)
        end
    end

    @testset "rapid repeated runs get distinct files" begin
        dir = abspath(mktempdir())
        try
            init_git_repo!(dir)
            ver = agentrulelint_version_pin()
            write(
                joinpath(dir, ".AgentRuleLint.jl.toml"),
                """
                agentrulelint_version = \"$ver\"

                [run_log]
                path = \"runlog\"
                """,
            )
            write(joinpath(dir, "a.jl"), "1\n")
            git_commit_all!(dir, "base")
            cd(dir) do
                @test AgentRuleLint.cli_main(["check"]) == 0
                @test AgentRuleLint.cli_main(["check"]) == 0
                files = _run_log_jsonl_files(dir)
                @test length(files) == 2
                @test files[1] != files[2]
            end
        finally
            rm(dir, recursive = true, force = true)
        end
    end

    @testset "invocation_argv:relative and outside placeholders" begin
        dir = abspath(mktempdir())
        outside = joinpath(mktempdir(), "outside.json")
        try
            init_git_repo!(dir)
            write(joinpath(dir, ".AgentRuleLint.jl.toml"), _config_with_run_log("runlog"))
            write(joinpath(dir, "inner.jl"), "1\n")
            git_commit_all!(dir, "base")
            write(outside, "{}\n")
            inner_abs = abspath(joinpath(dir, "inner.jl"))
            cfg_abs = abspath(joinpath(dir, ".AgentRuleLint.jl.toml"))
            cd(dir) do
                @test AgentRuleLint.cli_main(
                    [
                        "check",
                        "--config",
                        cfg_abs,
                        "--output",
                        outside,
                        inner_abs,
                    ],
                ) == 0
                hdr = JSON.parse(
                    first(_run_log_lines(dir));
                    dicttype = Dict{String, Any},
                )
                argv = hdr["invocation_argv"]
                @test !occursin(homedir(), join(argv, " "))
                @test any(==("--config"), argv)
                @test any(x -> x == ".AgentRuleLint.jl.toml" || endswith(x, ".AgentRuleLint.jl.toml"), argv)
                @test any(==("--output"), argv)
                @test any(==("<outside>/outside.json"), argv)
                @test any(x -> x == "inner.jl" || (endswith(x, "inner.jl") && !isabspath(x)), argv)
            end
        finally
            rm(dir, recursive = true, force = true)
            rm(outside, force = true)
        end
    end

    @testset "run log policy follows --config-from" begin
        dir = abspath(mktempdir())
        try
            init_git_repo!(dir)
            write(joinpath(dir, ".AgentRuleLint.jl.toml"), _config_with_run_log("runlog"))
            write(joinpath(dir, "a.jl"), "1\n")
            git_commit_all!(dir, "with run_log")
            ver = agentrulelint_version_pin()
            write(
                joinpath(dir, ".AgentRuleLint.jl.toml"),
                "agentrulelint_version = \"$ver\"\n",
            )
            git_commit_all!(dir, "without run_log")
            cd(dir) do
                @test AgentRuleLint.cli_main(["check", "--config-from", "HEAD~1"]) == 0
                @test length(_run_log_jsonl_files(dir)) == 1
            end
        finally
            rm(dir, recursive = true, force = true)
        end
    end

    @testset "early exit recorded" begin
        dir = abspath(mktempdir())
        try
            init_git_repo!(dir)
            write(joinpath(dir, ".AgentRuleLint.jl.toml"), _config_with_run_log("runlog"))
            write(joinpath(dir, "a.jl"), "1\n")
            git_commit_all!(dir, "base")
            cd(dir) do
                @test AgentRuleLint.cli_main(["check", "--diff", "NOT_A_REF", "--worktree-config"]) == 2
                lines = _run_log_lines(dir)
                hdr = JSON.parse(first(lines); dicttype = Dict{String, Any})
                summary = JSON.parse(last(lines); dicttype = Dict{String, Any})
                @test hdr["error_class"] == "GitError"
                @test summary["complete"] == false
                @test summary["exit_code"] == 2
            end
        finally
            rm(dir, recursive = true, force = true)
        end
    end

    @testset "exclusive create does not overwrite existing log" begin
        dir = abspath(mktempdir())
        try
            init_git_repo!(dir)
            ver = agentrulelint_version_pin()
            write(
                joinpath(dir, ".AgentRuleLint.jl.toml"),
                """
                agentrulelint_version = \"$ver\"

                [run_log]
                path = \"runlog\"
                """,
            )
            write(joinpath(dir, "a.jl"), "1\n")
            git_commit_all!(dir, "base")
            cd(dir) do
                @test AgentRuleLint.cli_main(["check"]) == 0
                first_batch = _run_log_jsonl_files(dir)
                @test length(first_batch) == 1
                sentinel_path = joinpath(dir, "runlog", first_batch[1])
                write(sentinel_path, "SENTINEL\n")
                @test AgentRuleLint.cli_main(["check"]) == 0
                second_batch = _run_log_jsonl_files(dir)
                @test length(second_batch) == 2
                @test read(sentinel_path, String) == "SENTINEL\n"
                new_name = only(setdiff(second_batch, first_batch))
                new_text = read(joinpath(dir, "runlog", new_name), String)
                @test occursin("\"type\":\"header\"", new_text)
            end
        finally
            rm(dir, recursive = true, force = true)
        end
    end

    @testset "early exit preserves primary error when log write fails" begin
        dir = abspath(mktempdir())
        try
            init_git_repo!(dir)
            write(joinpath(dir, ".AgentRuleLint.jl.toml"), _config_with_run_log("runlog"))
            write(joinpath(dir, "a.jl"), "1\n")
            write(joinpath(dir, "runlog"), "blocking file\n")
            git_commit_all!(dir, "base")
            cd(dir) do
                code, err = _capture_cli_stderr() do
                    AgentRuleLint.cli_main(["check", "--diff", "NOT_A_REF", "--worktree-config"])
                end
                @test code == 2
                @test occursin("NOT_A_REF", err) || occursin("diff base ref", err)
                @test occursin("run log write failed:", err)
            end
        finally
            rm(dir, recursive = true, force = true)
        end
    end

    @testset "early exit preserves primary when log fails with GitError" begin
        dir = abspath(mktempdir())
        try
            init_git_repo!(dir)
            write(joinpath(dir, ".AgentRuleLint.jl.toml"), _config_with_run_log("runlog"))
            write(joinpath(dir, "a.jl"), "1\n")
            cd(dir) do
                code, err = _capture_cli_stderr() do
                    AgentRuleLint.cli_main(["check", "--exit-severity", "bogus"])
                end
                @test code == 2
                @test occursin("exit-severity", err)
                @test occursin("run log write failed:", err)
                @test !occursin("ArgumentError(\"", err)
                @test occursin("GitError", err)
            end
        finally
            rm(dir, recursive = true, force = true)
        end
    end

    @testset "write failure fails the run" begin
        dir = abspath(mktempdir())
        try
            init_git_repo!(dir)
            write(joinpath(dir, ".AgentRuleLint.jl.toml"), _config_with_run_log("runlog"))
            write(joinpath(dir, "a.jl"), "1\n")
            write(joinpath(dir, "runlog"), "blocking file\n")
            git_commit_all!(dir, "base")
            cd(dir) do
                @test AgentRuleLint.cli_main(["check"]) == 2
            end
        finally
            rm(dir, recursive = true, force = true)
        end
    end
end
