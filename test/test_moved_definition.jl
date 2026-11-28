@testset "moved-definition" begin
    ver = string(pkgversion(AgentRuleLint))

    function moved_def_cfg(level::String = "deny")
        return """
        agentrulelint_version = \"=$(ver)\"
        presets = [\"moved-definition\"]

        [rules.moved-definition]
        level = \"$level\"
        """
    end

    _HELPER_BODY = """
    function _json_str(x)
        return JSON.json(x)
    end
    """

    @testset "identifier-normalized fingerprint is deterministic" begin
        src_a = "function foo(a)\n    return a + 1\nend"
        src_b = "function bar(b)\n    return b + 1\nend"
        tree_a = AgentRuleLint.parse_source(src_a)
        tree_b = AgentRuleLint.parse_source(src_b)
        da = AgentRuleLint.collect_toplevel_definitions(tree_a, AgentRuleLint.normalize_source(src_a))
        db = AgentRuleLint.collect_toplevel_definitions(tree_b, AgentRuleLint.normalize_source(src_b))
        @test length(da) == 1
        @test length(db) == 1
        fp_a = AgentRuleLint.definition_fingerprint(da[1], src_a)
        fp_b = AgentRuleLint.definition_fingerprint(db[1], src_b)
        @test fp_a == fp_b
        src_c = "function baz(c)\n    return c + 2\nend"
        tree_c = AgentRuleLint.parse_source(src_c)
        dc = AgentRuleLint.collect_toplevel_definitions(tree_c, AgentRuleLint.normalize_source(src_c))
        @test AgentRuleLint.definition_fingerprint(dc[1], src_c) != fp_a
    end

    @testset "config without preset is fail-closed" begin
        dir = mktempdir()
        try
            write(
                joinpath(dir, ".AgentRuleLint.jl.toml"),
                """
                agentrulelint_version = \"=$(ver)\"

                [rules.moved-definition]
                level = \"deny\"
                """,
            )
            @test_throws AgentRuleLint.ConfigError AgentRuleLint.load_policy(dir)
        finally
            rm(dir, recursive = true, force = true)
        end
    end

    @testset "no diff mode reports nothing" begin
        dir = mktempdir()
        try
            write(joinpath(dir, ".AgentRuleLint.jl.toml"), moved_def_cfg())
            mkpath(joinpath(dir, "src"))
            write(joinpath(dir, "src", "a.jl"), _HELPER_BODY)
            res = AgentRuleLint.check(dir)
            hits = filter(d -> d.rule_id == "moved-definition", res.violations)
            @test isempty(hits)
        finally
            rm(dir, recursive = true, force = true)
        end
    end

    @testset "observed: delete helper in src, re-add under new name in another file" begin
        dir = abspath(mktempdir())
        try
            init_git_repo!(dir)
            write(joinpath(dir, ".AgentRuleLint.jl.toml"), moved_def_cfg())
            mkpath(joinpath(dir, "src"))
            write(joinpath(dir, "src", "json.jl"), _HELPER_BODY)
            mkpath(joinpath(dir, "src", "format"))
            write(joinpath(dir, "src", "format", "report.jl"), "# empty\n")
            git_commit_all!(dir, "base")
            write(joinpath(dir, "src", "json.jl"), "# removed\n")
            write(
                joinpath(dir, "src", "format", "report.jl"),
                """
                function _report_json_str(x)
                    return JSON.json(x)
                end
                """,
            )
            git_commit_all!(dir, "move")
            res = cd(dir) do
                AgentRuleLint.check(dir; diff_base = "HEAD^1")
            end
            hits = filter(
                d -> d.rule_id == "moved-definition",
                AgentRuleLint.active_violations(res.violations),
            )
            @test length(hits) == 1
            @test hits[1].path == "src/format/report.jl"
            @test occursin("_json_str", hits[1].message)
            @test occursin("_report_json_str", hits[1].message)
            @test occursin("protected", hits[1].message) == false
        finally
            rm(dir, recursive = true, force = true)
        end
    end

    @testset "observed: protected-path deletion reappears unprotected" begin
        dir = abspath(mktempdir())
        try
            init_git_repo!(dir)
            cfg = moved_def_cfg()
            cfg *= """

            [rules.protected-paths]
            level = \"forbid\"
            paths = [
              { glob = \"guard/**\", reason = \"test guard.\" },
            ]
            """
            write(joinpath(dir, ".AgentRuleLint.jl.toml"), cfg)
            mkpath(joinpath(dir, "guard"))
            write(
                joinpath(dir, "guard", "old.jl"),
                """
                function guarded_helper(x)
                    return x
                end
                """,
            )
            mkpath(joinpath(dir, "src"))
            write(joinpath(dir, "src", "new.jl"), "1\n")
            git_commit_all!(dir, "base")
            write(joinpath(dir, "guard", "old.jl"), "# gone\n")
            write(
                joinpath(dir, "src", "new.jl"),
                """
                function other_helper(y)
                    return y
                end
                """,
            )
            git_commit_all!(dir, "move")
            res = cd(dir) do
                AgentRuleLint.check(dir; diff_base = "HEAD^1")
            end
            hits = filter(
                d -> d.rule_id == "moved-definition",
                AgentRuleLint.active_violations(res.violations),
            )
            @test length(hits) == 1
            @test occursin("protected path", hits[1].message)
        finally
            rm(dir, recursive = true, force = true)
        end
    end

    @testset "false positive: in-file rename only" begin
        dir = abspath(mktempdir())
        try
            init_git_repo!(dir)
            write(joinpath(dir, ".AgentRuleLint.jl.toml"), moved_def_cfg())
            mkpath(joinpath(dir, "src"))
            write(
                joinpath(dir, "src", "one.jl"),
                """
                function old_name(x)
                    return x
                end
                """,
            )
            git_commit_all!(dir, "base")
            write(
                joinpath(dir, "src", "one.jl"),
                """
                function new_name(x)
                    return x
                end
                """,
            )
            git_commit_all!(dir, "rename")
            res = cd(dir) do
                AgentRuleLint.check(dir; diff_base = "HEAD^1")
            end
            hits = filter(d -> d.rule_id == "moved-definition", res.violations)
            @test isempty(hits)
        finally
            rm(dir, recursive = true, force = true)
        end
    end

    @testset "false positive: similar but not identical body" begin
        dir = abspath(mktempdir())
        try
            init_git_repo!(dir)
            write(joinpath(dir, ".AgentRuleLint.jl.toml"), moved_def_cfg())
            mkpath(joinpath(dir, "src"))
            write(
                joinpath(dir, "src", "a.jl"),
                """
                function helper(x)
                    return x + 1
                end
                """,
            )
            mkpath(joinpath(dir, "lib"))
            write(joinpath(dir, "lib", "b.jl"), "1\n")
            git_commit_all!(dir, "base")
            write(joinpath(dir, "src", "a.jl"), "# removed\n")
            write(
                joinpath(dir, "lib", "b.jl"),
                """
                function helper2(y)
                    return y + 2
                end
                """,
            )
            git_commit_all!(dir, "diff")
            res = cd(dir) do
                AgentRuleLint.check(dir; diff_base = "HEAD^1")
            end
            hits = filter(d -> d.rule_id == "moved-definition", res.violations)
            @test isempty(hits)
        finally
            rm(dir, recursive = true, force = true)
        end
    end

    @testset "preset inactive: no hits" begin
        dir = abspath(mktempdir())
        try
            init_git_repo!(dir)
            write(
                joinpath(dir, ".AgentRuleLint.jl.toml"),
                """
                agentrulelint_version = \"=$(ver)\"
                """,
            )
            mkpath(joinpath(dir, "src"))
            write(joinpath(dir, "src", "a.jl"), _HELPER_BODY)
            mkpath(joinpath(dir, "lib"))
            write(joinpath(dir, "lib", "b.jl"), "1\n")
            git_commit_all!(dir, "base")
            write(joinpath(dir, "src", "a.jl"), "# rm\n")
            write(
                joinpath(dir, "lib", "b.jl"),
                """
                function _report_json_str(x)
                    return JSON.json(x)
                end
                """,
            )
            git_commit_all!(dir, "move")
            res = cd(dir) do
                AgentRuleLint.check(dir; diff_base = "HEAD^1")
            end
            hits = filter(d -> d.rule_id == "moved-definition", res.violations)
            @test isempty(hits)
        finally
            rm(dir, recursive = true, force = true)
        end
    end
end