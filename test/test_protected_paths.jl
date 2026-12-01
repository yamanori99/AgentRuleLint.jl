RULE = "protected-paths"

@testset "protected-paths" begin

    function base_cfg(extra = "")
        ver = agentrulelint_version_pin()
        return """
        agentrulelint_version = \"$(ver)\"

        [rules.protected-paths]
        level = \"forbid\"
        $extra
        """
    end

    _CEILINGS_DENY_RULE = "project/pp-ceil-lit"

    function cfg_with_ceilings_deny_rule(extra = "")
        return base_cfg(
            extra *
                """

                [[project_rules]]
                id = \"pp-ceil-lit\"
                level = \"deny\"
                paths = [\"a.jl\"]
                forbid_literals = [\"T\"]
                intent = \"\"
                do_not = \"\"
                """,
        )
    end

    function protected_hits(res)
        return filter(
            d ->
            d.rule_id == RULE && !d.suppressed &&
                d.expect_status != AgentRuleLint.ExpectStatus.FULFILLED && d.level != AgentRuleLint.Level.ALLOW,
            res.violations,
        )
    end

    function init_repo_with_repository_config()
        dir = abspath(mktempdir())
        init_git_repo!(dir)
        cp(joinpath(ROOT, ".AgentRuleLint.jl.toml"), joinpath(dir, ".AgentRuleLint.jl.toml"); force = true)
        return dir
    end

    function write_stub_file(dir::AbstractString, relpath::AbstractString, body::AbstractString = "# stub\n")
        ap = joinpath(dir, relpath)
        parent = dirname(ap)
        parent != ap && mkpath(parent)
        write(ap, body)
        return nothing
    end

    @testset "no diff mode reports nothing" begin
        dir = abspath(mktempdir())
        try
            write(joinpath(dir, ".AgentRuleLint.jl.toml"), base_cfg())
            write(joinpath(dir, ".JETLSConfig.toml"), "x = 1\n")
            prepare_plain_check_root!(dir)
            res = AgentRuleLint.check(dir)
            @test isempty(protected_hits(res))
        finally
            rm(dir, recursive = true, force = true)
        end
    end

    @testset "auto-protected JETLS modify" begin
        dir = abspath(mktempdir())
        try
            init_git_repo!(dir)
            write(joinpath(dir, ".AgentRuleLint.jl.toml"), base_cfg())
            write(joinpath(dir, ".JETLSConfig.toml"), "ok = true\n")
            git_commit_all!(dir, "base")
            write(joinpath(dir, ".JETLSConfig.toml"), "ok = false\n")
            git_commit_all!(dir, "change")
            cd(dir) do
                res = AgentRuleLint.check(dir; diff_base = "HEAD^1")
                hits = protected_hits(res)
                @test length(hits) == 1
                @test first(hits).path == ".JETLSConfig.toml"
                @test occursin("modified", first(hits).message)
                @test occursin("JETLS", first(hits).message)
            end
        finally
            rm(dir, recursive = true, force = true)
        end
    end

    @testset "user glob reason in message" begin
        dir = abspath(mktempdir())
        try
            init_git_repo!(dir)
            extra = """
            paths = [
              { glob = "docs/**", reason = "Docs require human review." },
            ]
            """
            write(joinpath(dir, ".AgentRuleLint.jl.toml"), base_cfg(extra))
            mkpath(joinpath(dir, "docs"))
            write(joinpath(dir, "docs", "note.txt"), "v1\n")
            git_commit_all!(dir, "base")
            write(joinpath(dir, "docs", "note.txt"), "v2\n")
            git_commit_all!(dir, "change")
            cd(dir) do
                res = AgentRuleLint.check(dir; diff_base = "HEAD^1")
                hits = protected_hits(res)
                @test any(h -> h.path == "docs/note.txt" && occursin("Docs require human review.", h.message), hits)
            end
        finally
            rm(dir, recursive = true, force = true)
        end
    end

    @testset "Project.toml semantic allow new dep" begin
        dir = abspath(mktempdir())
        try
            init_git_repo!(dir)
            write(joinpath(dir, ".AgentRuleLint.jl.toml"), base_cfg())
            write(
                joinpath(dir, "Project.toml"),
                """
                name = "Tmp"
                uuid = "11111111-1111-1111-1111-111111111111"
                version = "0.1.0"
                """,
            )
            git_commit_all!(dir, "base")
            write(
                joinpath(dir, "Project.toml"),
                """
                name = "Tmp"
                uuid = "11111111-1111-1111-1111-111111111111"
                version = "0.1.0"

                [deps]
                Test = "8dfed614-e22c-5e08-99e1-c55d7950c0ef"

                [compat]
                Test = "1"
                """,
            )
            git_commit_all!(dir, "add dep")
            cd(dir) do
                res = AgentRuleLint.check(dir; diff_base = "HEAD^1")
                @test isempty(protected_hits(res))
            end
        finally
            rm(dir, recursive = true, force = true)
        end
    end

    @testset "Project.toml semantic forbid sources" begin
        dir = abspath(mktempdir())
        try
            init_git_repo!(dir)
            write(joinpath(dir, ".AgentRuleLint.jl.toml"), base_cfg())
            write(
                joinpath(dir, "Project.toml"),
                """
                name = "Tmp"
                uuid = "11111111-1111-1111-1111-111111111111"
                version = "0.1.0"
                """,
            )
            git_commit_all!(dir, "base")
            append =
            """

            [sources]
            Foo = { git = "https://example.com/Foo.jl.git" }
            """
            write(joinpath(dir, "Project.toml"), read(joinpath(dir, "Project.toml"), String) * append)
            git_commit_all!(dir, "sources")
            cd(dir) do
                res = AgentRuleLint.check(dir; diff_base = "HEAD^1")
                @test !isempty(protected_hits(res))
            end
        finally
            rm(dir, recursive = true, force = true)
        end
    end

    @testset "rename both sides protected" begin
        dir = abspath(mktempdir())
        try
            init_git_repo!(dir)
            write(joinpath(dir, ".AgentRuleLint.jl.toml"), base_cfg())
            write(joinpath(dir, ".JETLSConfig.toml"), "1\n")
            git_commit_all!(dir, "base")
            # Use git mv so case-only renames work on case-insensitive filesystems
            # (default macOS APFS, many Windows volumes). Julia's mv fails there.
            run_git_cmd(dir, "mv", ".JETLSConfig.toml", ".jetlsconfig.toml"; cwd = dir)
            git_commit_all!(dir, "rename case")
            cd(dir) do
                events = AgentRuleLint.git_diff_path_events(dir, "HEAD^1")
                @test any(e -> e.status == 'R', events)
                res = AgentRuleLint.check(dir; diff_base = "HEAD^1")
                paths = Set(h.path for h in protected_hits(res))
                @test ".JETLSConfig.toml" in paths
            end
        finally
            rm(dir, recursive = true, force = true)
        end
    end

    @testset "ceilings monotonic decrease exempt" begin
        dir = abspath(mktempdir())
        try
            init_git_repo!(dir)
            write(joinpath(dir, ".AgentRuleLint.jl.toml"), cfg_with_ceilings_deny_rule())
            mkpath(joinpath(dir, ".agentrulelint"))
            write(
                joinpath(dir, ".agentrulelint", "ceilings.toml"),
                """
                [violations.\"$_CEILINGS_DENY_RULE\"]
                "a.jl" = 2
                """,
            )
            git_commit_all!(dir, "base")
            write(
                joinpath(dir, ".agentrulelint", "ceilings.toml"),
                """
                [violations.\"$_CEILINGS_DENY_RULE\"]
                "a.jl" = 1
                """,
            )
            git_commit_all!(dir, "lower")
            cd(dir) do
                res = AgentRuleLint.check(dir; diff_base = "HEAD^1")
                @test !any(h -> h.path == ".agentrulelint/ceilings.toml", protected_hits(res))
            end
        finally
            rm(dir, recursive = true, force = true)
        end
    end

    @testset "ceilings increase violates" begin
        dir = abspath(mktempdir())
        try
            init_git_repo!(dir)
            write(joinpath(dir, ".AgentRuleLint.jl.toml"), cfg_with_ceilings_deny_rule())
            mkpath(joinpath(dir, ".agentrulelint"))
            write(
                joinpath(dir, ".agentrulelint", "ceilings.toml"),
                """
                [violations.\"$_CEILINGS_DENY_RULE\"]
                "a.jl" = 1
                """,
            )
            git_commit_all!(dir, "base")
            write(
                joinpath(dir, ".agentrulelint", "ceilings.toml"),
                """
                [violations.\"$_CEILINGS_DENY_RULE\"]
                "a.jl" = 2
                """,
            )
            git_commit_all!(dir, "raise")
            cd(dir) do
                res = AgentRuleLint.check(dir; diff_base = "HEAD^1")
                @test any(h -> h.path == ".agentrulelint/ceilings.toml", protected_hits(res))
            end
        finally
            rm(dir, recursive = true, force = true)
        end
    end

    @testset "config self-disable bypass" begin
        dir = abspath(mktempdir())
        try
            init_git_repo!(dir)
            write(joinpath(dir, ".AgentRuleLint.jl.toml"), base_cfg())
            write(joinpath(dir, ".JETLSConfig.toml"), "ok = 1\n")
            git_commit_all!(dir, "base")
            ver = agentrulelint_version_pin()
            bypass = """
            agentrulelint_version = \"$(ver)\"

            [rules.protected-paths]
            level = \"allow\"
            """
            write(joinpath(dir, ".AgentRuleLint.jl.toml"), bypass)
            write(joinpath(dir, ".JETLSConfig.toml"), "ok = 2\n")
            git_commit_all!(dir, "bypass and jetls")
            cd(dir) do
                res = AgentRuleLint.check(dir; diff_base = "HEAD^1")
                hits = protected_hits(res)
                @test any(h -> h.path == ".AgentRuleLint.jl.toml", hits)
                @test any(h -> h.path == ".JETLSConfig.toml", hits)
                @test res.config_source.ref == "HEAD^1"
                err = @test_throws AgentRuleLint.ConfigError AgentRuleLint.check(
                    dir;
                    diff_base = "HEAD^1",
                    worktree_config = true,
                )
                @test occursin("must be forbid", sprint(showerror, err.value))
                @test AgentRuleLint.exit_code_for_error(err.value) == 2
                @test AgentRuleLint.cli_main(["check", "--diff", "HEAD^1"]) != 0
            end
        finally
            rm(dir, recursive = true, force = true)
        end
    end

    @testset "rename Project.toml not semantically exempt" begin
        dir = abspath(mktempdir())
        try
            init_git_repo!(dir)
            write(joinpath(dir, ".AgentRuleLint.jl.toml"), base_cfg())
            write(
                joinpath(dir, "Project.toml"),
                """
                name = "Tmp"
                uuid = "11111111-1111-1111-1111-111111111111"
                version = "0.1.0"
                """,
            )
            git_commit_all!(dir, "base")
            mv(joinpath(dir, "Project.toml"), joinpath(dir, "proj.toml"))
            git_commit_all!(dir, "rename")
            cd(dir) do
                res = AgentRuleLint.check(dir; diff_base = "HEAD^1")
                paths = Set(h.path for h in protected_hits(res))
                @test "Project.toml" in paths || "proj.toml" in paths
            end
        finally
            rm(dir, recursive = true, force = true)
        end
    end

    @testset "rename ceilings.toml not exempt" begin
        dir = abspath(mktempdir())
        try
            init_git_repo!(dir)
            write(joinpath(dir, ".AgentRuleLint.jl.toml"), cfg_with_ceilings_deny_rule())
            mkpath(joinpath(dir, ".agentrulelint"))
            write(
                joinpath(dir, ".agentrulelint", "ceilings.toml"),
                "[violations.\"$_CEILINGS_DENY_RULE\"]\n\"a.jl\" = 1\n",
            )
            git_commit_all!(dir, "base")
            mv(
                joinpath(dir, ".agentrulelint", "ceilings.toml"),
                joinpath(dir, ".agentrulelint", "caps.toml"),
            )
            git_commit_all!(dir, "rename ceilings")
            cd(dir) do
                res = AgentRuleLint.check(dir; diff_base = "HEAD^1")
                @test !isempty(protected_hits(res))
            end
        finally
            rm(dir, recursive = true, force = true)
        end
    end

    @testset "legacy config filename stays auto-protected" begin
        legacy = AgentRuleLint.LEGACY_CONFIG_FILENAME
        @test legacy in AgentRuleLint.AUTO_PROTECTED_EXACT
        @test occursin("AgentRuleLint policy", AgentRuleLint.auto_protected_reason(legacy))
    end

    @testset "corpus fixtures" begin
        hit = joinpath(@__DIR__, "corpus", "protected_paths_jetls_evade.toml")
        @test isfile(hit)
        ok = joinpath(@__DIR__, "corpus", "protected_paths_dep_add.toml")
        @test isfile(ok)
    end

    function guard_paths_cfg(on_clause::AbstractString = "")
        """
        paths = [
          { glob = "guard/**", reason = "Guarded path.", $on_clause },
        ]
        """
    end

    @testset "paths[].on config fail-closed" begin
        function assert_on_config_error(dir::AbstractString, extra::AbstractString)
            write(
                joinpath(dir, ".AgentRuleLint.jl.toml"),
                base_cfg(guard_paths_cfg(extra)),
            )
            write(joinpath(dir, "probe.jl"), "1\n")
            @test_throws AgentRuleLint.ConfigError AgentRuleLint.resolve_policy(dir)
            @test AgentRuleLint.cli_main(["check", dir, "probe.jl"]) == 2
            return nothing
        end

        dir = abspath(mktempdir())
        try
            init_git_repo!(dir)
            @testset "empty on" begin
                assert_on_config_error(dir, "on = []")
            end
            @testset "unknown on" begin
                assert_on_config_error(dir, """on = ["nope"]""")
            end
            @testset "duplicate on" begin
                assert_on_config_error(dir, """on = ["deleted", "deleted"]""")
            end
        finally
            rm(dir, recursive = true, force = true)
        end
    end

    function glob_hit_words(res, path::AbstractString)
        hits = filter(h -> h.rule_id == RULE && h.path == path, protected_hits(res))
        return [h.message for h in hits]
    end

    @testset "paths[].on restricts config globs only" begin
        dir = abspath(mktempdir())
        try
            init_git_repo!(dir)
            on = """on = ["deleted", "renamed"]"""
            write(joinpath(dir, ".AgentRuleLint.jl.toml"), base_cfg(guard_paths_cfg(on)))
            mkpath(joinpath(dir, "guard"))
            write(joinpath(dir, "guard", "keep.jl"), "1\n")
            write(joinpath(dir, ".JETLSConfig.toml"), "1\n")
            git_commit_all!(dir, "base")

            @testset "added allowed" begin
                write(joinpath(dir, "guard", "new.jl"), "1\n")
                git_commit_all!(dir, "add guard")
                res = AgentRuleLint.check(dir; diff_base = "HEAD^1")
                @test !any(h -> startswith(h.path, "guard/"), protected_hits(res))
            end

            @testset "modified allowed" begin
                write(joinpath(dir, "guard", "keep.jl"), "2\n")
                git_commit_all!(dir, "mod guard")
                res = AgentRuleLint.check(dir; diff_base = "HEAD^1")
                @test !any(h -> h.path == "guard/keep.jl", protected_hits(res))
            end

            @testset "deleted forbidden" begin
                rm(joinpath(dir, "guard", "keep.jl"))
                git_commit_all!(dir, "del guard")
                res = AgentRuleLint.check(dir; diff_base = "HEAD^1")
                msgs = glob_hit_words(res, "guard/keep.jl")
                @test any(m -> occursin("deleted", m) && occursin("Guarded path.", m), msgs)
            end

            @testset "rename out forbidden" begin
                write(joinpath(dir, "guard", "keep.jl"), "1\n")
                git_commit_all!(dir, "restore")
                run_git_cmd(dir, "mv", "guard/keep.jl", "gone.jl"; cwd = dir)
                git_commit_all!(dir, "rename out")
                res = AgentRuleLint.check(dir; diff_base = "HEAD^1")
                msgs = glob_hit_words(res, "guard/keep.jl")
                @test any(m -> occursin("deleted", m), msgs)
            end

            @testset "rename in allowed" begin
                write(joinpath(dir, "plain.jl"), "1\n")
                git_commit_all!(dir, "plain")
                run_git_cmd(dir, "mv", "plain.jl", "guard/in.jl"; cwd = dir)
                git_commit_all!(dir, "rename in")
                res = AgentRuleLint.check(dir; diff_base = "HEAD^1")
                @test !any(h -> h.path == "guard/in.jl", protected_hits(res))
            end

            @testset "rename within forbidden" begin
                write(joinpath(dir, "guard", "a.jl"), "1\n")
                git_commit_all!(dir, "a")
                run_git_cmd(dir, "mv", "guard/a.jl", "guard/b.jl"; cwd = dir)
                git_commit_all!(dir, "rename within")
                res = AgentRuleLint.check(dir; diff_base = "HEAD^1")
                paths = Set(h.path for h in protected_hits(res) if startswith(h.path, "guard/"))
                @test paths == Set(["guard/a.jl", "guard/b.jl"])
                @test all(h -> occursin("renamed", h.message), protected_hits(res))
            end

            @testset "auto-protected ignores on" begin
                write(joinpath(dir, ".JETLSConfig.toml"), "2\n")
                git_commit_all!(dir, "jetls")
                res = AgentRuleLint.check(dir; diff_base = "HEAD^1")
                @test any(
                    h -> h.path == ".JETLSConfig.toml" && occursin("modified", h.message),
                    protected_hits(res),
                )
            end
        finally
            rm(dir, recursive = true, force = true)
        end
    end

    @testset "paths glob copy source only (synthetic)" begin
        dir = abspath(mktempdir())
        try
            init_git_repo!(dir)
            write(joinpath(dir, ".AgentRuleLint.jl.toml"), base_cfg(guard_paths_cfg()))
            git_commit_all!(dir, "base")
            write_stub_file(dir, "guard/src.jl")
            git_commit_all!(dir, "src")
            policy = AgentRuleLint.resolve_policy(dir)
            ev = AgentRuleLint.DiffPathEvent('C', "outside/x.jl", "guard/in.jl")
            @test isempty(AgentRuleLint._handle_protected_event(dir, "HEAD^1", ev, policy))
        finally
            rm(dir, recursive = true, force = true)
        end
    end

    @testset "paths glob copy destination only (synthetic)" begin
        dir = abspath(mktempdir())
        try
            init_git_repo!(dir)
            write(joinpath(dir, ".AgentRuleLint.jl.toml"), base_cfg(guard_paths_cfg()))
            git_commit_all!(dir, "base")
            write_stub_file(dir, "plain.jl")
            write_stub_file(dir, "guard/in.jl")
            git_commit_all!(dir, "add in")
            policy = AgentRuleLint.resolve_policy(dir)
            reason = "Guarded path."
            ev = AgentRuleLint.DiffPathEvent('C', "guard/in.jl", "plain.jl")
            diags = AgentRuleLint._handle_protected_event(dir, "HEAD^1", ev, policy)
            @test length(diags) == 1
            @test first(diags).path == "guard/in.jl"
            @test occursin("added", first(diags).message)
            @test occursin(reason, first(diags).message)
        finally
            rm(dir, recursive = true, force = true)
        end
    end

    @testset "paths glob copy both in glob (synthetic)" begin
        dir = abspath(mktempdir())
        try
            init_git_repo!(dir)
            write(joinpath(dir, ".AgentRuleLint.jl.toml"), base_cfg(guard_paths_cfg()))
            git_commit_all!(dir, "base")
            write_stub_file(dir, "guard/src.jl")
            git_commit_all!(dir, "src only")
            write_stub_file(dir, "guard/dst.jl")
            git_commit_all!(dir, "add dst")
            policy = AgentRuleLint.resolve_policy(dir)
            ev = AgentRuleLint.DiffPathEvent('C', "guard/dst.jl", "guard/src.jl")
            diags = AgentRuleLint._handle_protected_event(dir, "HEAD^1", ev, policy)
            @test length(diags) == 1
            @test first(diags).path == "guard/dst.jl"
            @test occursin("copied", first(diags).message)
        finally
            rm(dir, recursive = true, force = true)
        end
    end

    @testset "paths glob copy with on filter (synthetic)" begin
        dir = abspath(mktempdir())
        try
            init_git_repo!(dir)
            write(
                joinpath(dir, ".AgentRuleLint.jl.toml"),
                base_cfg(guard_paths_cfg("""on = ["deleted", "renamed"]""")),
            )
            git_commit_all!(dir, "base")
            write_stub_file(dir, "plain2.jl")
            write_stub_file(dir, "guard/from_plain.jl")
            git_commit_all!(dir, "filtered add")
            policy = AgentRuleLint.resolve_policy(dir)
            ev = AgentRuleLint.DiffPathEvent('C', "guard/from_plain.jl", "plain2.jl")
            @test isempty(AgentRuleLint._handle_protected_event(dir, "HEAD^1", ev, policy))
        finally
            rm(dir, recursive = true, force = true)
        end
    end

    @testset "mutation harness glob on filter (repository config)" begin
        dir = init_repo_with_repository_config()
        try
            sample = "test/mutation/exit_severity_forbid_always.jl"
            write_stub_file(dir, sample)
            git_commit_all!(dir, "base")
            write_stub_file(dir, sample, "# changed\n")
            git_commit_all!(dir, "modify")
            policy = AgentRuleLint.load_policy(dir; config_path = joinpath(dir, ".AgentRuleLint.jl.toml"))
            diff_base = "HEAD^1"
            ev = AgentRuleLint.DiffPathEvent('M', sample, "")
            diags = AgentRuleLint._handle_protected_event(dir, diff_base, ev, policy)
            @test length(diags) == 1
            @test first(diags).disposition == AgentRuleLint.FindingDisposition.NEEDS_HUMAN_APPROVAL
            @test occursin("modified", first(diags).message)
            write_stub_file(dir, sample)
            git_commit_all!(dir, "restore")
            rm(joinpath(dir, sample))
            git_commit_all!(dir, "delete")
            ev_d = AgentRuleLint.DiffPathEvent('D', sample, "")
            diags_d = AgentRuleLint._handle_protected_event(dir, diff_base, ev_d, policy)
            @test length(diags_d) == 1
            @test occursin("deleted", first(diags_d).message)
        finally
            rm(dir, recursive = true, force = true)
        end
    end

    @testset "mutation detector glob on filter (repository config)" begin
        dir = init_repo_with_repository_config()
        try
            sample = "test/mutation/detectors/diff_hardening_detector.jl"
            policy = AgentRuleLint.load_policy(dir; config_path = joinpath(dir, ".AgentRuleLint.jl.toml"))
            deep_glob = AgentRuleLint.compile_path_glob("test/mutation/**/*.jl", "probe")
            shallow_glob = AgentRuleLint.compile_path_glob("test/mutation/*.jl", "probe")
            norm = AgentRuleLint.normalize_path(sample)
            @test occursin(deep_glob, norm)
            @test !occursin(shallow_glob, norm)
            matched, = AgentRuleLint.classify_protected_path(sample, policy)
            @test matched
            write_stub_file(dir, sample)
            git_commit_all!(dir, "base")
            write_stub_file(dir, sample, "# changed\n")
            git_commit_all!(dir, "modify")
            diff_base = "HEAD^1"
            ev_m = AgentRuleLint.DiffPathEvent('M', sample, "")
            diags_m = AgentRuleLint._handle_protected_event(dir, diff_base, ev_m, policy)
            @test length(diags_m) == 1
            @test first(diags_m).disposition == AgentRuleLint.FindingDisposition.NEEDS_HUMAN_APPROVAL
            @test occursin("modified", first(diags_m).message)
            write_stub_file(dir, sample)
            git_commit_all!(dir, "restore")
            rm(joinpath(dir, sample))
            git_commit_all!(dir, "delete")
            ev_d = AgentRuleLint.DiffPathEvent('D', sample, "")
            diags_d = AgentRuleLint._handle_protected_event(dir, diff_base, ev_d, policy)
            @test length(diags_d) == 1
            @test occursin("deleted", first(diags_d).message)
            write_stub_file(dir, sample)
            git_commit_all!(dir, "detector")
            mkpath(joinpath(dir, "outside"))
            run_git_cmd(dir, "mv", sample, "outside/detector.jl"; cwd = dir)
            git_commit_all!(dir, "rename out")
            ev_r = AgentRuleLint.DiffPathEvent('R', "outside/detector.jl", sample)
            diags_r = AgentRuleLint._handle_protected_event(dir, diff_base, ev_r, policy)
            @test any(d -> d.path == sample && occursin("deleted", d.message), diags_r)
        finally
            rm(dir, recursive = true, force = true)
        end
    end

    @testset "mutation harness and shard selection (repository config)" begin
        protected_infra = (
            "test/mutation/mutation_lib.jl",
            "test/mutation/run_all_lib.jl",
            "test/mutation/run_all.jl",
            "test/shard_lib.jl",
            "test/shard_select.jl",
            "test/parallel_testsuite_config.jl",
        )
        dir = init_repo_with_repository_config()
        try
            repo_config = joinpath(dir, ".AgentRuleLint.jl.toml")
            @test isfile(repo_config)
            policy = AgentRuleLint.load_policy(dir; config_path = repo_config)
            for rel in protected_infra
                write_stub_file(dir, rel)
            end
            git_commit_all!(dir, "base")
            for rel in protected_infra
                write_stub_file(dir, rel, "# changed\n")
            end
            git_commit_all!(dir, "modify infra")
            diff_base = "HEAD^1"
            for rel in protected_infra
                matched, reason = AgentRuleLint.classify_protected_path(rel, policy)
                @test matched
                @test !isempty(reason)
                ev = AgentRuleLint.DiffPathEvent('M', rel, "")
                diags = AgentRuleLint._handle_protected_event(dir, diff_base, ev, policy)
                @test length(diags) == 1
                @test first(diags).rule_id == RULE
                @test first(diags).path == rel
                @test occursin("modified", first(diags).message)
                @test occursin(reason, first(diags).message)
            end
        finally
            rm(dir, recursive = true, force = true)
        end
    end

    @testset "head path absent from diff throws InternalError" begin
        dir = init_repo_with_repository_config()
        try
            write_stub_file(dir, "test/mutation/mutation_lib.jl")
            write_stub_file(dir, "probe.jl", "# probe\n")
            git_commit_all!(dir, "base")
            write_stub_file(dir, "probe.jl", "# changed\n")
            git_commit_all!(dir, "other only")
            policy = AgentRuleLint.load_policy(dir; config_path = joinpath(dir, ".AgentRuleLint.jl.toml"))
            ev = AgentRuleLint.DiffPathEvent('M', "test/mutation/mutation_lib.jl", "")
            @test_throws AgentRuleLint.InternalError AgentRuleLint._handle_protected_event(
                dir,
                "HEAD^1",
                ev,
                policy,
            )
        finally
            rm(dir, recursive = true, force = true)
        end
    end

end
