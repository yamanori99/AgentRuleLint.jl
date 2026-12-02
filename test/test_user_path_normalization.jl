@testset "user path normalization (input boundary)" begin
    corpus_rel = "test\\corpus\\silent_catch_empty.jl"
    corpus_slash = "test/corpus/silent_catch_empty.jl"

    @testset "library paths: backslash equals slash" begin
        res_bs = AgentRuleLint.check(ROOT; paths = [corpus_rel])
        res_sl = AgentRuleLint.check(ROOT; paths = [corpus_slash])
        @test res_bs.exit_code == res_sl.exit_code
        @test sort!([d.fingerprint for d in res_bs.violations]) ==
            sort!([d.fingerprint for d in res_sl.violations])
    end

    @testset "CLI positional paths: backslash equals slash" begin
        code_bs = cd(ROOT) do
            AgentRuleLint.cli_main(["check", corpus_rel, "--format", "json"])
        end
        code_sl = cd(ROOT) do
            AgentRuleLint.cli_main(["check", corpus_slash, "--format", "json"])
        end
        @test code_bs == code_sl
    end

    @testset "non-matching lint path fails closed (library)" begin
        bogus = "no\\such\\file.jl"
        @test_throws AgentRuleLint.ConfigError AgentRuleLint.check(ROOT; paths = [bogus])
    end

    @testset "non-matching lint path fails closed (CLI)" begin
        bogus = "ghost\\path.jl"
        code = cd(ROOT) do
            AgentRuleLint.cli_main(["check", bogus])
        end
        @test code == 2
    end

    @testset "--allow-paths: backslash glob matches files like slash form" begin
        root = mktempdir()
        try
            ver = agentrulelint_version_pin()
            write(
                joinpath(root, ".AgentRuleLint.jl.toml"),
                "agentrulelint_version = \"$(ver)\"\n",
            )
            mkpath(joinpath(root, "src"))
            write(joinpath(root, "src", "touch.jl"), "x = 1\n")
            init_git_repo!(root)
            git_commit_all!(root, "init")
            write(joinpath(root, "src", "touch.jl"), "x = 2\n")
            git_commit_all!(root, "change")
            glob_bs = "src\\**"
            glob_sl = "src/**"
            res_bs = AgentRuleLint.check(
                root;
                diff_base = "HEAD",
                allow_paths = [glob_bs],
            )
            res_sl = AgentRuleLint.check(
                root;
                diff_base = "HEAD",
                allow_paths = [glob_sl],
            )
            scope_bs = filter(d -> d.rule_id == "scope-paths" && !d.suppressed, res_bs.violations)
            scope_sl = filter(d -> d.rule_id == "scope-paths" && !d.suppressed, res_sl.violations)
            @test isempty(scope_bs) == isempty(scope_sl)
        finally
            rm(root, recursive = true, force = true)
        end
    end

    @testset "--config: backslash path finds file" begin
        root = mktempdir()
        try
            ver = agentrulelint_version_pin()
            write(
                joinpath(root, ".AgentRuleLint.jl.toml"),
                "agentrulelint_version = \"$(ver)\"\n",
            )
            cfg_bs = ".\\.AgentRuleLint.jl.toml"
            prepare_plain_check_root!(root)
            res = AgentRuleLint.check(root; config_path = cfg_bs)
            @test res.exit_code in (0, 1, 2)
        finally
            rm(root, recursive = true, force = true)
        end
    end

    @testset "violation paths always use forward slashes" begin
        bs = "test\\corpus\\silent_catch_empty.jl"
        res = AgentRuleLint.check(ROOT; paths = [bs])
        paths = unique(d.path for d in res.violations if !d.suppressed)
        @test all(p -> !occursin('\\', p), paths)
        corpus = filter(d -> startswith(d.path, "test/corpus/"), res.violations)
        @test !isempty(corpus)
    end

    @testset "backslash config path cannot bypass protected-paths classification" begin
        policy, = AgentRuleLint.resolve_check_policy(ROOT)
        for entry in (".gitattributes", ".\\.gitattributes")
            matched, reason = AgentRuleLint.classify_protected_path(entry, policy)
            @test matched
            @test !isempty(reason)
        end
        matched_slash, _ = AgentRuleLint.classify_protected_path(".gitattributes", policy)
        matched_bs, _ = AgentRuleLint.classify_protected_path(".\\.gitattributes", policy)
        @test matched_slash == matched_bs
    end

    @testset "backslash path cannot bypass scope-paths glob" begin
        rx_sl = AgentRuleLint.compile_allow_path_globs(["src/**"])
        rx_bs = AgentRuleLint.compile_allow_path_globs(["src\\**"])
        @test rx_sl == rx_bs
        for p in ("src/foo.jl", "src\\foo.jl")
            @test AgentRuleLint._path_matches_allowlist(p, rx_sl)
        end
    end

    @testset "non-matching --config fails closed" begin
        root = mktempdir()
        try
            missing = "missing\\config.toml"
            @test_throws AgentRuleLint.ConfigError AgentRuleLint.check(root; config_path = missing)
            code = cd(root) do
                AgentRuleLint.cli_main(["check", "--config", missing])
            end
            @test code == 2
        finally
            rm(root, recursive = true, force = true)
        end
    end
end
