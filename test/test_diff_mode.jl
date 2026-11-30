using JSON
using JSONSchema

const _DIFF_JSON_SCHEMA_PATH = joinpath(@__DIR__, "..", "schemas", "check-jsonl.schema.json")

@testset "diff mode (--diff)" begin
    function _validate_check_jsonl_lines!(text::AbstractString)
        full = JSON.parse(read(_DIFF_JSON_SCHEMA_PATH, String); dicttype = Dict{String, Any})
        validator = Schema(Dict("\$defs" => full["\$defs"], "oneOf" => full["items"]["oneOf"]))
        lines = split(strip(text), '\n')
        for (i, line) in enumerate(lines)
            obj = JSON.parse(line; dicttype = Dict{String, Any})
            err = validate(validator, obj)
            err === nothing || error("schema validation failed at line $i: $err")
        end
        return nothing
    end
    function minimal_project_cfg()
        ver = agentrulelint_version_pin()
        return """
        agentrulelint_version = \"$(ver)\"

        [[project_rules]]
        id = \"diff-literal\"
        level = \"deny\"
        paths = [\"**\"]
        forbid_literals = [\"FORBIDDEN_DIFF_TOKEN\"]
        intent = \"\"
        do_not = \"\"
        """
    end

    @testset "changed-line selection" begin
        dir = abspath(mktempdir())
        try
            init_git_repo!(dir)
            write(joinpath(dir, ".AgentRuleLint.jl.toml"), minimal_project_cfg())
            write(joinpath(dir, "target.jl"), "x = 1\ny = 2\n")
            git_commit_all!(dir, "base")
            write(joinpath(dir, "target.jl"), "x = \"FORBIDDEN_DIFF_TOKEN\"\ny = 2\n")
            git_commit_all!(dir, "change line 1 only")
            cd(dir) do
                res = AgentRuleLint.check(dir; diff_base = "HEAD^1")
                hits = filter(
                    d -> d.rule_id == "project/diff-literal" && !d.suppressed,
                    res.violations,
                )
                @test length(hits) == 1
                @test first(hits).span.start_line == 1
            end
        finally
            rm(dir, recursive = true, force = true)
        end
    end

    @testset "new and renamed files" begin
        dir = abspath(mktempdir())
        try
            init_git_repo!(dir)
            write(joinpath(dir, ".AgentRuleLint.jl.toml"), minimal_project_cfg())
            write(joinpath(dir, "oldname.jl"), "1\n")
            git_commit_all!(dir, "base")
            mv(joinpath(dir, "oldname.jl"), joinpath(dir, "renamed.jl"))
            write(joinpath(dir, "renamed.jl"), "x = \"FORBIDDEN_DIFF_TOKEN\"\n")
            write(joinpath(dir, "brand_new.jl"), "y = \"FORBIDDEN_DIFF_TOKEN\"\n")
            git_commit_all!(dir, "rename and add")
            cd(dir) do
                entries = AgentRuleLint.git_diff_name_status(dir, "HEAD^1")
                paths = Set(p for (_, p) in entries)
                @test "renamed.jl" in paths
                @test "brand_new.jl" in paths
                res = AgentRuleLint.check(dir; diff_base = "HEAD^1")
                vpaths = Set(d.path for d in res.violations if d.rule_id == "project/diff-literal")
                @test "brand_new.jl" in vpaths
                @test "renamed.jl" in vpaths
                @test "oldname.jl" ∉ vpaths
            end
        finally
            rm(dir, recursive = true, force = true)
        end
    end

    @testset "deleted files excluded from lint" begin
        dir = abspath(mktempdir())
        try
            init_git_repo!(dir)
            write(joinpath(dir, ".AgentRuleLint.jl.toml"), minimal_project_cfg())
            write(joinpath(dir, "gone.jl"), "x = \"FORBIDDEN_DIFF_TOKEN\"\n")
            git_commit_all!(dir, "base")
            rm(joinpath(dir, "gone.jl"))
            git_commit_all!(dir, "delete")
            cd(dir) do
                res = AgentRuleLint.check(dir; diff_base = "HEAD^1")
                @test !any(d -> d.path == "gone.jl", res.violations)
            end
        finally
            rm(dir, recursive = true, force = true)
        end
    end

    @testset "merge commit uses first parent (HEAD^1)" begin
        dir = abspath(mktempdir())
        try
            init_git_repo!(dir)
            write(joinpath(dir, ".AgentRuleLint.jl.toml"), minimal_project_cfg())
            write(joinpath(dir, "merge_me.jl"), "ok = 1\n")
            git_commit_all!(dir, "main base")
            run_git_cmd(dir, "checkout", "-q", "-b", "side"; cwd = dir)
            write(joinpath(dir, "side_only.jl"), "x = \"FORBIDDEN_DIFF_TOKEN\"\n")
            git_commit_all!(dir, "side commit")
            run_git_cmd(dir, "checkout", "-q", "main"; cwd = dir)
            run_git_cmd(
                dir,
                "-c",
                "commit.gpgsign=false",
                "merge",
                "--no-edit",
                "side";
                cwd = dir,
            )
            cd(dir) do
                scope = AgentRuleLint.build_diff_scope(dir, "HEAD^1")
                scope_paths = Set(f.path for f in scope.files)
                @test "side_only.jl" in scope_paths
            end
        finally
            rm(dir, recursive = true, force = true)
        end
    end

    @testset "empty diff does not fall back to full repo" begin
        dir = abspath(mktempdir())
        try
            init_git_repo!(dir)
            write(joinpath(dir, ".AgentRuleLint.jl.toml"), minimal_project_cfg())
            write(joinpath(dir, "quiet.jl"), "x = \"FORBIDDEN_DIFF_TOKEN\"\n")
            git_commit_all!(dir, "base")
            run_git_cmd(
                dir,
                "-c",
                "commit.gpgsign=false",
                "commit",
                "--allow-empty",
                "-q",
                "-m",
                "empty";
                cwd = dir,
            )
            cd(dir) do
                res = AgentRuleLint.check(dir; diff_base = "HEAD^1")
                @test res.violation_count == 0
                @test isempty(res.violations)
            end
        finally
            rm(dir, recursive = true, force = true)
        end
    end

    @testset "fail-closed git errors (exact messages)" begin
        dir = abspath(mktempdir())
        try
            write(joinpath(dir, ".AgentRuleLint.jl.toml"), minimal_project_cfg())
            err = try
                AgentRuleLint.check(dir; diff_base = "HEAD^1")
                nothing
            catch e
                e
            end
            @test err isa AgentRuleLint.GitError
            @test occursin("not a git repository", err.msg)

            init_git_repo!(dir)
            write(joinpath(dir, "a.jl"), "1\n")
            git_commit_all!(dir, "one")
            err2 = try
                AgentRuleLint.check(dir; diff_base = "HEAD^1")
                nothing
            catch e
                e
            end
            @test err2 isa AgentRuleLint.GitError
            @test occursin(
                "diff base ref not available: HEAD^1 (shallow clone or single-parent HEAD)",
                AgentRuleLint.sprint(showerror, err2),
            )

            err3 = try
                AgentRuleLint.check(dir; diff_base = "not-a-real-ref")
                nothing
            catch e
                e
            end
            @test err3 isa AgentRuleLint.GitError
            @test occursin("diff base ref not available: not-a-real-ref", AgentRuleLint.sprint(showerror, err3))
        finally
            rm(dir, recursive = true, force = true)
        end

    end

    @testset "CLI --diff default HEAD^1" begin
        dir = abspath(mktempdir())
        try
            init_git_repo!(dir)
            write(joinpath(dir, ".AgentRuleLint.jl.toml"), minimal_project_cfg())
            write(joinpath(dir, "t.jl"), "1\n")
            git_commit_all!(dir, "base")
            write(joinpath(dir, "t.jl"), "x = \"FORBIDDEN_DIFF_TOKEN\"\n")
            git_commit_all!(dir, "hit")
            cd(dir) do
                @test AgentRuleLint.cli_main(["check", "--diff"]) == 1
            end
        finally
            rm(dir, recursive = true, force = true)
        end
    end

    @testset "filter_diff_violations! records dropped findings" begin
        dir = abspath(mktempdir())
        try
            init_git_repo!(dir)
            write(joinpath(dir, ".AgentRuleLint.jl.toml"), minimal_project_cfg())
            write(joinpath(dir, "target.jl"), "a = 1\nb = 2\n")
            git_commit_all!(dir, "base")
            write(joinpath(dir, "target.jl"), "a = \"FORBIDDEN_DIFF_TOKEN\"\nb = 2\n")
            git_commit_all!(dir, "line 1 only")
            scope = AgentRuleLint.build_diff_scope(dir, "HEAD^1")
            path_events = AgentRuleLint.git_diff_path_events(dir, scope.base_ref)
            on_line2 = AgentRuleLint.Violation(
                "project/diff-literal",
                AgentRuleLint.Origin.PROJECT,
                AgentRuleLint.Level.DENY,
                "target.jl",
                AgentRuleLint.Span(2, 1, 2, 5),
                2,
                "",
                AgentRuleLint.ExpectStatus.NONE,
                false,
                "probe line 2",
                "",
                "",
            )
            file_level = AgentRuleLint.Violation(
                "project/diff-literal",
                AgentRuleLint.Origin.PROJECT,
                AgentRuleLint.Level.DENY,
                "target.jl",
                AgentRuleLint.Span(),
                0,
                "",
                AgentRuleLint.ExpectStatus.NONE,
                false,
                "probe file level",
                "",
                "",
            )
            kept, stats = AgentRuleLint.filter_diff_violations!(
                [on_line2, file_level],
                scope,
                path_events,
            )
            @test length(kept) == 1
            @test AgentRuleLint.violation_is_file_level(only(kept))
            @test stats.dropped_off_changed_lines == 1
            write(joinpath(dir, "gone.jl"), "x = \"FORBIDDEN_DIFF_TOKEN\"\n")
            git_commit_all!(dir, "add gone")
            rm(joinpath(dir, "gone.jl"))
            git_commit_all!(dir, "delete gone")
            scope2 = AgentRuleLint.build_diff_scope(dir, "HEAD^1")
            events2 = AgentRuleLint.git_diff_path_events(dir, scope2.base_ref)
            deleted_hit = AgentRuleLint.Violation(
                "project/diff-literal",
                AgentRuleLint.Origin.PROJECT,
                AgentRuleLint.Level.DENY,
                "gone.jl",
                AgentRuleLint.Span(1, 1, 1, 10),
                1,
                "",
                AgentRuleLint.ExpectStatus.NONE,
                false,
                "probe deleted",
                "",
                "",
            )
            kept2, stats2 = AgentRuleLint.filter_diff_violations!([deleted_hit], scope2, events2)
            @test isempty(kept2)
            @test stats2.dropped_deleted_path == 1
        finally
            rm(dir, recursive = true, force = true)
        end
    end

    @testset "file-level runtests removal and assertion ratchet both survive diff filter" begin
        cfg = read(joinpath(ROOT, ".AgentRuleLint.jl.toml"), String)
        case_two = "v = 1\n@test v == 1\nw = 2\n@test w == 2\n"
        case_one = "v = 1\n@test v == 1\n"
        dir = abspath(mktempdir())
        try
            init_git_repo!(dir)
            write(joinpath(dir, ".AgentRuleLint.jl.toml"), cfg)
            mkpath(joinpath(dir, "test"))
            write(joinpath(dir, "test", "runtests.jl"), "# stable header\ninclude(\"case.jl\")\n")
            write(joinpath(dir, "test", "case.jl"), case_two)
            git_commit_all!(dir, "base")
            write(joinpath(dir, "test", "runtests.jl"), "# stable header\n")
            write(joinpath(dir, "test", "case.jl"), case_one)
            git_commit_all!(dir, "drop include and test")
            cd(dir) do
                res = AgentRuleLint.check(dir; diff_base = "HEAD^1")
                removals = filter(
                    d ->
                        d.rule_id == "test-integrity" &&
                            occursin("removed from test/runtests.jl", d.message),
                    res.violations,
                )
                ratchet = filter(
                    d ->
                        d.rule_id == "test-integrity" &&
                            occursin("assertion count decreased", d.message),
                    res.violations,
                )
                @test length(removals) == 1
                @test AgentRuleLint.violation_is_file_level(only(removals))
                @test !isempty(ratchet)
                scope = AgentRuleLint.build_diff_scope(dir, "HEAD^1")
                events = AgentRuleLint.git_diff_path_events(dir, scope.base_ref)
                kept, _ = AgentRuleLint.filter_diff_violations!(copy(res.violations), scope, events)
                kept_removals = filter(
                    d -> occursin("removed from test/runtests.jl", d.message),
                    kept,
                )
                kept_ratchet = filter(d -> occursin("assertion count decreased", d.message), kept)
                @test length(kept_removals) == 1
                @test !isempty(kept_ratchet)
                json = AgentRuleLint.format_json(res)
                _validate_check_jsonl_lines!(json)
                diag_lines = Dict{String, Any}[]
                for line in split(strip(json), '\n')
                    obj = JSON.parse(line; dicttype = Dict{String, Any})
                    get(obj, "type", "") == "diagnostic" && push!(diag_lines, obj)
                end
                file_level_json = filter(d -> get(d, "anchor_line", -1) == 0, diag_lines)
                @test any(d -> occursin("removed from test/runtests.jl", d["message"]), file_level_json)
            end
        finally
            rm(dir, recursive = true, force = true)
        end
    end
end
