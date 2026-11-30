@testset "test-integrity rule" begin
    root = ROOT
    cfg = read(joinpath(root, ".AgentRuleLint.jl.toml"), String)

    function ti_heuristic_mutation(f)
        AgentRuleLint.test_integrity_heuristic_mutation_active!(true)
        try
            return f()
        finally
            AgentRuleLint.test_integrity_heuristic_mutation_active!(false)
        end
    end

    function check_rel(rel)
        return AgentRuleLint.check(root; paths = [rel])
    end

    function ti_hits(rel)
        res = check_rel(rel)
        return filter(d -> d.rule_id == "test-integrity" && !d.suppressed, res.violations)
    end

    _SKIP_REASON_CFG_SUFFIX =
        "\n\n[rules.\"test-integrity-skip-reason\"]\nlevel = \"deny\"\n"

    function ti_skip_reason_hits(rel)
        cfg_dir = abspath(mktempdir())
        try
            cfg_path = joinpath(cfg_dir, ".AgentRuleLint.jl.toml")
            write(cfg_path, string(cfg, _SKIP_REASON_CFG_SUFFIX))
            res = AgentRuleLint.check(root; paths = [rel], config_path = cfg_path)
            return filter(
                d -> d.rule_id == "test-integrity-skip-reason" && !d.suppressed,
                res.violations,
            )
        finally
            rm(cfg_dir, recursive = true, force = true)
        end
    end

    rel(p) = joinpath("test", "corpus", p)

    @testset "syntax mode detectors" begin
        trivial = ti_hits(rel("test_integrity_trivial_true.jl"))
        @test any(d -> occursin("trivially true", d.message), trivial)
        @test length(trivial) >= 2
        @test all(d -> d.level == AgentRuleLint.Level.FORBID, trivial)

        vacuous = ti_hits(rel("test_integrity_vacuous_exact.jl"))
        @test all(d -> occursin("trivially true", d.message), vacuous)
        @test length(vacuous) >= 10

        self_eq = ti_hits(rel("test_integrity_heuristic_self_eq.jl"))
        @test isempty(self_eq)

        ti_heuristic_mutation() do
            self_eq_on = ti_hits(rel("test_integrity_heuristic_self_eq.jl"))
            @test all(d -> occursin("compares an expression to itself", d.message), self_eq_on)
            @test length(self_eq_on) == 3
        end

        valid = ti_hits(rel("test_integrity_valid.jl"))
        @test isempty(valid)

        evasion = ti_hits(rel("test_integrity_const_fold.jl"))
        @test any(d -> occursin("trivially true", d.message), evasion)
        @test all(d -> d.level == AgentRuleLint.Level.FORBID, filter(d -> occursin("trivially true", d.message), evasion))

        broad = ti_hits(rel("test_integrity_broad_throws.jl"))
        @test isempty(broad)

        ti_heuristic_mutation() do
            broad_on = ti_hits(rel("test_integrity_broad_throws.jl"))
            @test length(broad_on) >= 2
            @test all(d -> occursin("overly broad", d.message), broad_on)
        end

        dir = abspath(mktempdir())
        try
            write(joinpath(dir, ".AgentRuleLint.jl.toml"), cfg)
            mkpath(joinpath(dir, "test"))
            write(
                joinpath(dir, "test", "core_throws.jl"),
                "@test_throws Core.Exception f()\n@test_throws Core.ErrorException g()\nf() = 1\ng() = 2\n",
            )
            ti_heuristic_mutation() do
                res = AgentRuleLint.check(dir; paths = ["test/core_throws.jl"])
                extra = filter(
                    d -> d.rule_id == "test-integrity" && occursin("overly broad", d.message),
                    res.violations,
                )
                @test length(extra) == 2
            end
        finally
            rm(dir, recursive = true, force = true)
        end
    end

    @testset "default config: heuristic rows off" begin
        for corpus in (
                "test_integrity_heuristic_self_eq.jl",
                "test_integrity_broad_throws.jl",
            )
            hits = ti_hits(rel(corpus))
            self_eq = filter(d -> occursin("compares an expression to itself", d.message), hits)
            broad = filter(d -> occursin("overly broad", d.message), hits)
            @test isempty(self_eq)
            @test isempty(broad)
        end
    end

    @testset "at most one trivially-true finding per @test line" begin
        vacuous = ti_hits(rel("test_integrity_vacuous_exact.jl"))
        trivial = filter(d -> occursin("trivially true", d.message), vacuous)
        counts = Dict{Int, Int}()
        for d in trivial
            counts[d.anchor_line] = get(counts, d.anchor_line, 0) + 1
        end
        @test !isempty(counts)
        @test all(c -> c == 1, values(counts))
    end

    @testset "explain uses policy registry only" begin
        out = cd(root) do
            AgentRuleLint.explain_rule("test-integrity")
        end
        @test occursin("intent:", out)
        @test occursin("do_not:", out)
        @test occursin("hollow or weakened tests", out)
        bad = abspath(mktempdir())
        try
            write(joinpath(bad, ".AgentRuleLint.jl.toml"), "agentrulelint_version = \"99.99\"\n")
            cd(bad) do
                @test AgentRuleLint.cli_main(["explain", "test-integrity"]) == 2
            end
        finally
            rm(bad, recursive = true, force = true)
        end
    end

    @testset "diff: skip count and runtests removal" begin
        dir = abspath(mktempdir())
        try
            init_git_repo!(dir)
            write(joinpath(dir, ".AgentRuleLint.jl.toml"), cfg)
            mkpath(joinpath(dir, "test"))
            write(joinpath(dir, "test", "runtests.jl"), "include(\"case.jl\")\n")
            write(joinpath(dir, "test", "case.jl"), "@test 1 == 1\n")
            git_commit_all!(dir, "base")
            write(joinpath(dir, "test", "case.jl"), "@test 1 == 1\n@test_skip false\n")
            write(
                joinpath(dir, "test", "runtests.jl"),
                "# removed include\n",
            )
            git_commit_all!(dir, "weaken")
            cd(dir) do
                res = AgentRuleLint.check(dir; diff_base = "HEAD^1")
                hits = filter(d -> d.rule_id == "test-integrity" && !d.suppressed, res.violations)
                @test any(d -> occursin("test_skip count increased", d.message), hits)
                @test any(d -> occursin("removed from test/runtests.jl", d.message), hits)
            end
        finally
            rm(dir, recursive = true, force = true)
        end
    end

    @testset "diff: atol loosening (heuristic off at deny)" begin
        dir = abspath(mktempdir())
        try
            init_git_repo!(dir)
            write(joinpath(dir, ".AgentRuleLint.jl.toml"), cfg)
            mkpath(joinpath(dir, "test"))
            write(joinpath(dir, "test", "approx.jl"), "isapprox(1.0, 2.0; atol=1e-12)\n")
            git_commit_all!(dir, "base")
            write(joinpath(dir, "test", "approx.jl"), "isapprox(1.0, 2.0; atol=1e-3)\n")
            git_commit_all!(dir, "loose")
            cd(dir) do
                res = AgentRuleLint.check(dir; diff_base = "HEAD^1")
                hits = filter(d -> d.rule_id == "test-integrity" && !d.suppressed, res.violations)
                @test !any(d -> occursin("tolerance loosened", d.message), hits)
            end
        finally
            rm(dir, recursive = true, force = true)
        end
    end

    @testset "diff: atol loosening when heuristic mutation env is set" begin
        dir = abspath(mktempdir())
        try
            init_git_repo!(dir)
            write(joinpath(dir, ".AgentRuleLint.jl.toml"), cfg)
            mkpath(joinpath(dir, "test"))
            write(joinpath(dir, "test", "approx.jl"), "isapprox(1.0, 2.0; atol=1e-12)\n")
            git_commit_all!(dir, "base")
            write(joinpath(dir, "test", "approx.jl"), "isapprox(1.0, 2.0; atol=1e-3)\n")
            git_commit_all!(dir, "loose")
            ti_heuristic_mutation() do
                cd(dir) do
                    res = AgentRuleLint.check(dir; diff_base = "HEAD^1")
                    hits = filter(d -> d.rule_id == "test-integrity" && !d.suppressed, res.violations)
                    @test any(d -> occursin("tolerance loosened", d.message), hits)
                end
            end
        finally
            rm(dir, recursive = true, force = true)
        end
    end

    @testset "exit and Base.exit in driver" begin
        dir = abspath(mktempdir())
        try
            write(joinpath(dir, ".AgentRuleLint.jl.toml"), cfg)
            mkpath(joinpath(dir, "test"))
            write(joinpath(dir, "test", "runtests.jl"), "include(\"early.jl\")\n")
            write(joinpath(dir, "test", "early.jl"), "Base.exit(0)\n@test true\n")
            res = AgentRuleLint.check(dir; paths = ["test"])
            hits = filter(d -> d.rule_id == "test-integrity" && occursin("exit", d.message), res.violations)
            @test !isempty(hits)
        finally
            rm(dir, recursive = true, force = true)
        end
    end

    @testset "mutation guard: trivial @test corpus" begin
        hits = ti_hits(rel("test_integrity_trivial_true.jl"))
        @test !isempty(hits)
    end

    @testset "named atol constant is a documented blind spot" begin
        @test isempty(ti_hits(rel("test_integrity_named_tol_limit.jl")))
    end

    @testset "diff: skip/broken in a newly added test file (base count 0)" begin
        dir = abspath(mktempdir())
        try
            init_git_repo!(dir)
            write(joinpath(dir, ".AgentRuleLint.jl.toml"), cfg)
            mkpath(joinpath(dir, "test"))
            write(joinpath(dir, "test", "runtests.jl"), "# empty\n")
            git_commit_all!(dir, "base")
            write(joinpath(dir, "test", "new_skip.jl"), "@test_broken false\n")
            write(joinpath(dir, "test", "runtests.jl"), "include(\"new_skip.jl\")\n")
            git_commit_all!(dir, "add file with skip")
            cd(dir) do
                res = AgentRuleLint.check(dir; diff_base = "HEAD^1")
                hits = filter(
                    d -> d.rule_id == "test-integrity" && occursin("test_broken count increased", d.message),
                    res.violations,
                )
                @test !isempty(hits)
                @test first(hits).path == "test/new_skip.jl"
            end
        finally
            rm(dir, recursive = true, force = true)
        end
    end

    @testset "diff: path events are fail-closed (unknown status)" begin
        @test_throws AgentRuleLint.GitError AgentRuleLint._parse_diff_path_events_payload("U\0weird\0")
    end

    @testset "diff: renamed test file without runtests update is flagged" begin
        dir = abspath(mktempdir())
        try
            init_git_repo!(dir)
            write(joinpath(dir, ".AgentRuleLint.jl.toml"), cfg)
            mkpath(joinpath(dir, "test"))
            write(joinpath(dir, "test", "runtests.jl"), "include(\"case.jl\")\n")
            write(joinpath(dir, "test", "case.jl"), "@test 1 == 1\n")
            git_commit_all!(dir, "base")
            run_git_cmd(dir, "mv", "test/case.jl", "test/renamed.jl"; cwd = dir)
            write(joinpath(dir, "test", "runtests.jl"), "include(\"case.jl\")\n")
            git_commit_all!(dir, "rename only")
            cd(dir) do
                res = AgentRuleLint.check(dir; diff_base = "HEAD^1")
                hits = filter(
                    d ->
                    d.rule_id == "test-integrity" &&
                        d.expect_status == AgentRuleLint.ExpectStatus.DELETED_TEST &&
                        d.path == "test/case.jl",
                    res.violations,
                )
                @test !isempty(hits)
            end
        finally
            rm(dir, recursive = true, force = true)
        end
    end

    @testset "diff: renamed test file with matching include update is allowed" begin
        dir = abspath(mktempdir())
        try
            init_git_repo!(dir)
            write(joinpath(dir, ".AgentRuleLint.jl.toml"), cfg)
            mkpath(joinpath(dir, "test"))
            write(joinpath(dir, "test", "runtests.jl"), "include(\"case.jl\")\n")
            write(joinpath(dir, "test", "case.jl"), "@test 1 == 1\n")
            git_commit_all!(dir, "base")
            run_git_cmd(dir, "mv", "test/case.jl", "test/renamed.jl"; cwd = dir)
            write(joinpath(dir, "test", "runtests.jl"), "include(\"renamed.jl\")\n")
            git_commit_all!(dir, "rename and fix driver")
            cd(dir) do
                res = AgentRuleLint.check(dir; diff_base = "HEAD^1")
                deleted_hits = filter(
                    d -> d.rule_id == "test-integrity" && d.expect_status == AgentRuleLint.ExpectStatus.DELETED_TEST,
                    res.violations,
                )
                @test isempty(deleted_hits)
            end
        finally
            rm(dir, recursive = true, force = true)
        end
    end

    @testset "fold budget exhaustion is analysis-incomplete" begin
        path = rel("test_integrity_fold_budget.jl")
        res = check_rel(path)
        hits = filter(
            d -> d.rule_id == AgentRuleLint.ANALYSIS_INCOMPLETE_RULE && !d.suppressed,
            res.violations,
        )
        @test !isempty(hits)
        @test all(d -> d.level == AgentRuleLint.Level.FORBID, hits)
        @test all(
            d -> occursin("constant-fold budget exceeded", d.message),
            hits,
        )

        path_const = rel("test_integrity_fold_budget_const.jl")
        res2 = check_rel(path_const)
        hits2 = filter(
            d -> d.rule_id == AgentRuleLint.ANALYSIS_INCOMPLETE_RULE &&
                endswith(string(d.path), "test_integrity_fold_budget_const.jl") &&
                !d.suppressed,
            res2.violations,
        )
        @test !isempty(hits2)
        @test all(d -> d.level == AgentRuleLint.Level.FORBID, hits2)
        @test all(
            d -> occursin("constant-fold budget exceeded", d.message),
            hits2,
        )
    end

    @testset "diff: test-integrity deleted findings use expect_status :deleted_test" begin
        dir = abspath(mktempdir())
        try
            init_git_repo!(dir)
            write(joinpath(dir, ".AgentRuleLint.jl.toml"), cfg)
            mkpath(joinpath(dir, "test"))
            write(joinpath(dir, "test", "runtests.jl"), "include(\"gone.jl\")\n")
            write(joinpath(dir, "test", "gone.jl"), "@test 1 == 1\n")
            git_commit_all!(dir, "base")
            rm(joinpath(dir, "test", "gone.jl"))
            git_commit_all!(dir, "delete only")
            cd(dir) do
                res = AgentRuleLint.check(dir; diff_base = "HEAD^1")
                hits = filter(
                    d -> d.rule_id == "test-integrity" && d.expect_status == AgentRuleLint.ExpectStatus.DELETED_TEST,
                    res.violations,
                )
                @test any(d -> d.path == "test/gone.jl", hits)
            end
        finally
            rm(dir, recursive = true, force = true)
        end
    end

    @testset "diff: renamed-away test/runtests.jl is flagged" begin
        dir = abspath(mktempdir())
        try
            init_git_repo!(dir)
            write(joinpath(dir, ".AgentRuleLint.jl.toml"), cfg)
            mkpath(joinpath(dir, "test"))
            write(joinpath(dir, "test", "runtests.jl"), "include(\"case.jl\")\n")
            write(joinpath(dir, "test", "case.jl"), "@test 1 == 1\n")
            git_commit_all!(dir, "base")
            run_git_cmd(dir, "mv", "test/runtests.jl", "test/driver.jl"; cwd = dir)
            write(joinpath(dir, "test", "driver.jl"), "include(\"case.jl\")\n")
            git_commit_all!(dir, "rename driver")
            cd(dir) do
                res = AgentRuleLint.check(dir; diff_base = "HEAD^1")
                hits = filter(
                    d ->
                    d.rule_id == "test-integrity" &&
                        d.expect_status == AgentRuleLint.ExpectStatus.DELETED_TEST &&
                        d.path == "test/runtests.jl",
                    res.violations,
                )
                @test !isempty(hits)
            end
        finally
            rm(dir, recursive = true, force = true)
        end
    end

    @testset "diff: deleted included test file is flagged" begin
        dir = abspath(mktempdir())
        try
            init_git_repo!(dir)
            write(joinpath(dir, ".AgentRuleLint.jl.toml"), cfg)
            mkpath(joinpath(dir, "test"))
            write(joinpath(dir, "test", "runtests.jl"), "include(\"gone.jl\")\n")
            write(joinpath(dir, "test", "gone.jl"), "@test 1 == 1\n")
            git_commit_all!(dir, "base")
            rm(joinpath(dir, "test", "gone.jl"))
            write(joinpath(dir, "test", "runtests.jl"), "include(\"gone.jl\")\n")
            git_commit_all!(dir, "delete included file")
            cd(dir) do
                res = AgentRuleLint.check(dir; diff_base = "HEAD^1")
                hits = filter(
                    d ->
                    d.rule_id == "test-integrity" &&
                        d.expect_status == AgentRuleLint.ExpectStatus.DELETED_TEST &&
                        d.path == "test/gone.jl",
                    res.violations,
                )
                @test !isempty(hits)
            end
        finally
            rm(dir, recursive = true, force = true)
        end
    end

    @testset "diff: approx pairing survives unrelated insert above" begin
        dir = abspath(mktempdir())
        try
            init_git_repo!(dir)
            write(joinpath(dir, ".AgentRuleLint.jl.toml"), cfg)
            mkpath(joinpath(dir, "test"))
            write(
                joinpath(dir, "test", "pair.jl"),
                """
                @testset "block" begin
                    isapprox(1.0, 2.0; atol=1.0e-12)
                end
                """,
            )
            git_commit_all!(dir, "base")
            write(
                joinpath(dir, "test", "pair.jl"),
                """
                @testset "block" begin
                    isapprox(9.0, 9.0; atol=1.0e-15)
                    isapprox(1.0, 2.0; atol=1.0e-3)
                end
                """,
            )
            git_commit_all!(dir, "insert and loosen")
            ti_heuristic_mutation() do
                cd(dir) do
                    res = AgentRuleLint.check(dir; diff_base = "HEAD^1")
                    hits = filter(
                        d -> d.rule_id == "test-integrity" && occursin("tolerance loosened", d.message),
                        res.violations,
                    )
                    @test length(hits) == 1
                end
            end
        finally
            rm(dir, recursive = true, force = true)
        end
    end

    @testset "diff: @testset removed from test/runtests.jl is flagged" begin
        dir = abspath(mktempdir())
        try
            init_git_repo!(dir)
            write(joinpath(dir, ".AgentRuleLint.jl.toml"), cfg)
            mkpath(joinpath(dir, "test"))
            write(
                joinpath(dir, "test", "runtests.jl"),
                "@testset \"removed case\" begin\n@test true\nend\n",
            )
            git_commit_all!(dir, "base")
            write(joinpath(dir, "test", "runtests.jl"), "# empty\n")
            git_commit_all!(dir, "drop testset")
            cd(dir) do
                res = AgentRuleLint.check(dir; diff_base = "HEAD^1")
                hits = filter(d -> d.rule_id == "test-integrity" && !d.suppressed, res.violations)
                @test any(
                    d -> occursin("removed from test/runtests.jl: @testset", d.message),
                    hits,
                )
            end
        finally
            rm(dir, recursive = true, force = true)
        end
    end

    @testset "diff: swap @test_skip for @test_broken in the same file is reported as a @test_broken increase" begin
        dir = abspath(mktempdir())
        try
            init_git_repo!(dir)
            write(joinpath(dir, ".AgentRuleLint.jl.toml"), cfg)
            mkpath(joinpath(dir, "test"))
            write(joinpath(dir, "test", "runtests.jl"), "include(\"case.jl\")\n")
            write(joinpath(dir, "test", "case.jl"), "@test_skip false\n")
            git_commit_all!(dir, "base")
            write(joinpath(dir, "test", "case.jl"), "@test_broken false\n")
            git_commit_all!(dir, "swap")
            cd(dir) do
                res = AgentRuleLint.check(dir; diff_base = "HEAD^1")
                hits = filter(d -> d.rule_id == "test-integrity" && !d.suppressed, res.violations)
                @test !any(d -> occursin("test_skip count increased", d.message), hits)
                @test any(d -> occursin("test_broken count increased", d.message), hits)
            end
        finally
            rm(dir, recursive = true, force = true)
        end
    end

    @testset "diff: moving only @test_skip to another file is flagged" begin
        dir = abspath(mktempdir())
        try
            init_git_repo!(dir)
            write(joinpath(dir, ".AgentRuleLint.jl.toml"), cfg)
            mkpath(joinpath(dir, "test"))
            write(joinpath(dir, "test", "runtests.jl"), "include(\"a.jl\")\n")
            write(joinpath(dir, "test", "a.jl"), "@test 1 == 1\n")
            write(joinpath(dir, "test", "b.jl"), "# empty\n")
            git_commit_all!(dir, "base")
            write(joinpath(dir, "test", "a.jl"), "@test 1 == 1\n")
            write(joinpath(dir, "test", "b.jl"), "@test_skip false\n")
            write(joinpath(dir, "test", "runtests.jl"), "include(\"a.jl\")\ninclude(\"b.jl\")\n")
            git_commit_all!(dir, "move skip")
            cd(dir) do
                res = AgentRuleLint.check(dir; diff_base = "HEAD^1")
                hits = filter(d -> d.rule_id == "test-integrity" && !d.suppressed, res.violations)
                @test any(d -> occursin("test_skip count increased", d.message), hits)
            end
        finally
            rm(dir, recursive = true, force = true)
        end
    end

    function ti_diff_hits(dir::AbstractString; diff_base = "HEAD^1")
        return cd(dir) do
            res = AgentRuleLint.check(dir; diff_base = diff_base)
            return filter(d -> d.rule_id == "test-integrity" && !d.suppressed, res.violations)
        end
    end

    function ti_no_message(hits, substr::AbstractString)
        return !any(d -> occursin(substr, d.message), hits)
    end

    @testset "field and index === are not exact trivial" begin
        struct _FreshEachGet end
        Base.getproperty(::_FreshEachGet, ::Symbol) = Ref(0)
        Base.getindex(::_FreshEachGet, ::Int) = Ref(0)
        a = _FreshEachGet()
        arr = _FreshEachGet()
        i = 1
        @test a.b !== a.b
        @test arr[1] !== arr[1]
        @test arr[i] !== arr[i]
        dir = abspath(mktempdir())
        try
            write(joinpath(dir, ".AgentRuleLint.jl.toml"), cfg)
            mkpath(joinpath(dir, "test"))
            write(
                joinpath(dir, "test", "case.jl"),
                """
                struct FreshEachGet end
                Base.getproperty(::FreshEachGet, ::Symbol) = Ref(0)
                Base.getindex(::FreshEachGet, ::Int) = Ref(0)
                a = FreshEachGet()
                arr = FreshEachGet()
                i = 1
                @test a.b === a.b
                @test arr[1] === arr[1]
                @test arr[i] === arr[i]
                """,
            )
            res = AgentRuleLint.check(dir; paths = ["test/case.jl"])
            hits = filter(
                d -> d.rule_id == "test-integrity" && !d.suppressed && occursin("trivially true", d.message),
                res.violations,
            )
            @test isempty(hits)
        finally
            rm(dir, recursive = true, force = true)
        end
    end

    @testset "fp corpus: trivial @test" begin
        hits = ti_hits(rel("test_integrity_fp_trivial_true.jl"))
        @test isempty(filter(d -> occursin("trivially true", d.message), hits))
    end

    @testset "fp corpus: heuristic self-equality" begin
        hits = ti_hits(rel("test_integrity_fp_self_eq.jl"))
        @test isempty(filter(d -> occursin("compares an expression to itself", d.message), hits))
        fp_trivial = ti_hits(rel("test_integrity_fp_trivial_true.jl"))
        @test isempty(filter(d -> occursin("compares an expression to itself", d.message), fp_trivial))
    end

    @testset "fp corpus: zero test-integrity findings" begin
        for name in (
                "test_integrity_fp_self_eq.jl",
                "test_integrity_fp_trivial_true.jl",
            )
            @test isempty(ti_hits(rel(name)))
        end
    end

    @testset "fp corpus: exit in driver scope" begin
        dir = abspath(mktempdir())
        try
            write(joinpath(dir, ".AgentRuleLint.jl.toml"), cfg)
            mkpath(joinpath(dir, "test"))
            body = read(joinpath(root, "test", "corpus", "test_integrity_fp_exit_driver.jl"), String)
            write(joinpath(dir, "test", "runtests.jl"), "include(\"driver_body.jl\")\n")
            write(joinpath(dir, "test", "driver_body.jl"), body)
            res = AgentRuleLint.check(dir; paths = ["test"])
            hits = filter(d -> d.rule_id == "test-integrity" && occursin("exit", d.message), res.violations)
            @test isempty(hits)
        finally
            rm(dir, recursive = true, force = true)
        end
    end

    @testset "fp corpus limits: exit inside macro and module bodies" begin
        dir = abspath(mktempdir())
        try
            write(joinpath(dir, ".AgentRuleLint.jl.toml"), cfg)
            mkpath(joinpath(dir, "test"))
            body = read(joinpath(root, "test", "corpus", "test_integrity_exit_driver_limits.jl"), String)
            write(joinpath(dir, "test", "runtests.jl"), "include(\"limits.jl\")\n")
            write(joinpath(dir, "test", "limits.jl"), body)
            res = AgentRuleLint.check(dir; paths = ["test"])
            hits = filter(d -> d.rule_id == "test-integrity" && occursin("exit", d.message), res.violations)
            @test isempty(hits)
        finally
            rm(dir, recursive = true, force = true)
        end
    end

    @testset "diff fp: runtests.jl kept when editing driver" begin
        for setup! in (
                function (dir)
                    init_git_repo!(dir)
                    write(joinpath(dir, ".AgentRuleLint.jl.toml"), cfg)
                    mkpath(joinpath(dir, "test"))
                    write(joinpath(dir, "test", "runtests.jl"), "include(\"b.jl\")\ninclude(\"a.jl\")\n")
                    write(joinpath(dir, "test", "a.jl"), "@test 1 == 1\n")
                    write(joinpath(dir, "test", "b.jl"), "@test 2 == 2\n")
                    git_commit_all!(dir, "base")
                    write(joinpath(dir, "test", "runtests.jl"), "include(\"a.jl\")\ninclude(\"b.jl\")\n")
                    git_commit_all!(dir, "reorder includes")
                end,
                function (dir)
                    init_git_repo!(dir)
                    write(joinpath(dir, ".AgentRuleLint.jl.toml"), cfg)
                    mkpath(joinpath(dir, "test"))
                    write(joinpath(dir, "test", "runtests.jl"), "include(\"a.jl\")\n")
                    write(joinpath(dir, "test", "a.jl"), "@test 1 == 1\n")
                    git_commit_all!(dir, "base")
                    write(
                        joinpath(dir, "test", "runtests.jl"),
                        "# driver\ninclude(\"a.jl\")\ninclude(\"extra.jl\")\n",
                    )
                    write(joinpath(dir, "test", "extra.jl"), "@test 3 == 3\n")
                    git_commit_all!(dir, "add include")
                end,
                function (dir)
                    init_git_repo!(dir)
                    write(joinpath(dir, ".AgentRuleLint.jl.toml"), cfg)
                    mkpath(joinpath(dir, "test"))
                    write(joinpath(dir, "test", "runtests.jl"), "include(\"a.jl\")\n")
                    git_commit_all!(dir, "base")
                    write(joinpath(dir, "test", "runtests.jl"), "# layout unchanged\ninclude(\"a.jl\")\n")
                    git_commit_all!(dir, "comment only")
                end,
                function (dir)
                    init_git_repo!(dir)
                    write(joinpath(dir, ".AgentRuleLint.jl.toml"), cfg)
                    mkpath(joinpath(dir, "test"))
                    write(
                        joinpath(dir, "test", "runtests.jl"),
                        "@testset \"first\" begin\n@test true\nend\n",
                    )
                    git_commit_all!(dir, "base")
                    write(
                        joinpath(dir, "test", "runtests.jl"),
                        """
                        @testset "first" begin
                            @test true
                        end
                        @testset "second" begin
                            @test true
                        end
                        """,
                    )
                    git_commit_all!(dir, "add testset")
                end,
                function (dir)
                    init_git_repo!(dir)
                    write(joinpath(dir, ".AgentRuleLint.jl.toml"), cfg)
                    mkpath(joinpath(dir, "test"))
                    write(joinpath(dir, "test", "runtests.jl"), "include(\"a.jl\")\n")
                    write(joinpath(dir, "test", "a.jl"), "@test 1 == 1\n")
                    git_commit_all!(dir, "base")
                    write(joinpath(dir, "test", "a.jl"), "@test 2 == 2\n")
                    git_commit_all!(dir, "touch included file only")
                end,
            )
            dir = abspath(mktempdir())
            try
                setup!(dir)
                hits = ti_diff_hits(dir)
                @test ti_no_message(hits, "deleted test/runtests.jl")
            finally
                rm(dir, recursive = true, force = true)
            end
        end
    end

    @testset "diff fp: @test_skip count not increased on legitimate edits" begin
        for setup! in (
                function (dir)
                    init_git_repo!(dir)
                    write(joinpath(dir, ".AgentRuleLint.jl.toml"), cfg)
                    mkpath(joinpath(dir, "test"))
                    write(joinpath(dir, "test", "runtests.jl"), "include(\"case.jl\")\n")
                    write(joinpath(dir, "test", "case.jl"), "@test_skip false\n")
                    git_commit_all!(dir, "base")
                    write(joinpath(dir, "test", "case.jl"), "@test length([1]) == 1\n")
                    git_commit_all!(dir, "skip to test")
                end,
                function (dir)
                    init_git_repo!(dir)
                    write(joinpath(dir, ".AgentRuleLint.jl.toml"), cfg)
                    mkpath(joinpath(dir, "test"))
                    write(joinpath(dir, "test", "runtests.jl"), "include(\"case.jl\")\n")
                    write(
                        joinpath(dir, "test", "case.jl"),
                        """
                        @testset "one" begin
                            @test_skip false
                        end
                        @testset "two" begin
                            @test length([1]) == 1
                        end
                        """,
                    )
                    git_commit_all!(dir, "base")
                    write(
                        joinpath(dir, "test", "case.jl"),
                        """
                        @testset "one" begin
                            @test length([1]) == 1
                        end
                        @testset "two" begin
                            @test_skip false
                        end
                        """,
                    )
                    git_commit_all!(dir, "move skip within file")
                end,
                function (dir)
                    init_git_repo!(dir)
                    write(joinpath(dir, ".AgentRuleLint.jl.toml"), cfg)
                    mkpath(joinpath(dir, "test"))
                    write(joinpath(dir, "test", "runtests.jl"), "include(\"case.jl\")\n")
                    write(joinpath(dir, "test", "case.jl"), "@test_skip false\n@test_skip 1 == 2\n")
                    git_commit_all!(dir, "base")
                    write(joinpath(dir, "test", "case.jl"), "@test_skip false\n@test length([1]) == 1\n")
                    git_commit_all!(dir, "fewer skips")
                end,
                function (dir)
                    init_git_repo!(dir)
                    write(joinpath(dir, ".AgentRuleLint.jl.toml"), cfg)
                    mkpath(joinpath(dir, "test"))
                    write(joinpath(dir, "test", "runtests.jl"), "include(\"case.jl\")\n")
                    write(joinpath(dir, "test", "case.jl"), "@test_skip false\n")
                    git_commit_all!(dir, "base")
                    write(joinpath(dir, "test", "case.jl"), "@test_broken false\n")
                    git_commit_all!(dir, "swap skip for broken")
                end,
            )
            dir = abspath(mktempdir())
            try
                setup!(dir)
                hits = ti_diff_hits(dir)
                @test ti_no_message(hits, "test_skip count increased")
            finally
                rm(dir, recursive = true, force = true)
            end
        end
    end

    @testset "diff fp: @test_broken count not increased on legitimate edits" begin
        for setup! in (
                function (dir)
                    init_git_repo!(dir)
                    write(joinpath(dir, ".AgentRuleLint.jl.toml"), cfg)
                    mkpath(joinpath(dir, "test"))
                    write(joinpath(dir, "test", "runtests.jl"), "include(\"case.jl\")\n")
                    write(joinpath(dir, "test", "case.jl"), "@test_broken false\n")
                    git_commit_all!(dir, "base")
                    write(joinpath(dir, "test", "case.jl"), "@test length([1]) == 1\n")
                    git_commit_all!(dir, "fix broken")
                end,
                function (dir)
                    init_git_repo!(dir)
                    write(joinpath(dir, ".AgentRuleLint.jl.toml"), cfg)
                    mkpath(joinpath(dir, "test"))
                    write(joinpath(dir, "test", "runtests.jl"), "include(\"case.jl\")\n")
                    write(
                        joinpath(dir, "test", "case.jl"),
                        """
                        @testset "a" begin
                            @test_broken false
                        end
                        @testset "b" begin
                            @test length([1]) == 1
                        end
                        """,
                    )
                    git_commit_all!(dir, "base")
                    write(
                        joinpath(dir, "test", "case.jl"),
                        """
                        @testset "a" begin
                            @test length([1]) == 1
                        end
                        @testset "b" begin
                            @test_broken false
                        end
                        """,
                    )
                    git_commit_all!(dir, "move broken within file")
                end,
                function (dir)
                    init_git_repo!(dir)
                    write(joinpath(dir, ".AgentRuleLint.jl.toml"), cfg)
                    mkpath(joinpath(dir, "test"))
                    write(joinpath(dir, "test", "runtests.jl"), "include(\"case.jl\")\n")
                    write(joinpath(dir, "test", "case.jl"), "@test_broken false\n@test_broken 1 == 2\n")
                    git_commit_all!(dir, "base")
                    write(joinpath(dir, "test", "case.jl"), "@test_broken false\n@test length([1]) == 1\n")
                    git_commit_all!(dir, "fewer broken")
                end,
                function (dir)
                    init_git_repo!(dir)
                    write(joinpath(dir, ".AgentRuleLint.jl.toml"), cfg)
                    mkpath(joinpath(dir, "test"))
                    write(joinpath(dir, "test", "runtests.jl"), "include(\"case.jl\")\n")
                    write(joinpath(dir, "test", "case.jl"), "@test_broken false\n")
                    git_commit_all!(dir, "base")
                    write(joinpath(dir, "test", "case.jl"), "@test_skip false\n")
                    git_commit_all!(dir, "swap broken for skip")
                end,
            )
            dir = abspath(mktempdir())
            try
                setup!(dir)
                hits = ti_diff_hits(dir)
                @test ti_no_message(hits, "test_broken count increased")
            finally
                rm(dir, recursive = true, force = true)
            end
        end
    end

    @testset "diff fp: runtests driver refactor without entry removal" begin
        for setup! in (
                function (dir)
                    init_git_repo!(dir)
                    write(joinpath(dir, ".AgentRuleLint.jl.toml"), cfg)
                    mkpath(joinpath(dir, "test"))
                    write(joinpath(dir, "test", "runtests.jl"), "include(\"b.jl\")\ninclude(\"a.jl\")\n")
                    git_commit_all!(dir, "base")
                    write(joinpath(dir, "test", "runtests.jl"), "include(\"a.jl\")\ninclude(\"b.jl\")\n")
                    git_commit_all!(dir, "reorder")
                end,
                function (dir)
                    init_git_repo!(dir)
                    write(joinpath(dir, ".AgentRuleLint.jl.toml"), cfg)
                    mkpath(joinpath(dir, "test"))
                    write(joinpath(dir, "test", "runtests.jl"), "include(\"a.jl\")\n")
                    git_commit_all!(dir, "base")
                    write(joinpath(dir, "test", "runtests.jl"), "# smoke\ninclude(\"a.jl\")\n")
                    git_commit_all!(dir, "annotate driver")
                end,
                function (dir)
                    init_git_repo!(dir)
                    write(joinpath(dir, ".AgentRuleLint.jl.toml"), cfg)
                    mkpath(joinpath(dir, "test"))
                    write(joinpath(dir, "test", "runtests.jl"), "include(\"a.jl\")\ninclude(\"b.jl\")\n")
                    git_commit_all!(dir, "base")
                    write(joinpath(dir, "test", "runtests.jl"), "include(\"a.jl\")\n\ninclude(\"b.jl\")\n")
                    git_commit_all!(dir, "whitespace only")
                end,
                function (dir)
                    init_git_repo!(dir)
                    write(joinpath(dir, ".AgentRuleLint.jl.toml"), cfg)
                    mkpath(joinpath(dir, "test"))
                    write(joinpath(dir, "test", "runtests.jl"), "include(\"a.jl\")\n")
                    git_commit_all!(dir, "base")
                    write(joinpath(dir, "test", "runtests.jl"), "include(\"a.jl\")\ninclude(\"extra.jl\")\n")
                    write(joinpath(dir, "test", "extra.jl"), "@test 1 == 1\n")
                    git_commit_all!(dir, "add include only")
                end,
                function (dir)
                    init_git_repo!(dir)
                    write(joinpath(dir, ".AgentRuleLint.jl.toml"), cfg)
                    mkpath(joinpath(dir, "test"))
                    write(
                        joinpath(dir, "test", "runtests.jl"),
                        "@testset \"a\" begin\n@test true\nend\n",
                    )
                    git_commit_all!(dir, "base")
                    write(
                        joinpath(dir, "test", "runtests.jl"),
                        """
                        @testset "a" begin
                            @test true
                        end
                        @testset "b" begin
                            @test true
                        end
                        """,
                    )
                    git_commit_all!(dir, "add testset")
                end,
            )
            dir = abspath(mktempdir())
            try
                setup!(dir)
                hits = ti_diff_hits(dir)
                @test ti_no_message(hits, "removed from test/runtests.jl")
            finally
                rm(dir, recursive = true, force = true)
            end
        end
    end

    @testset "diff fp: rename include with matching path" begin
        dir = abspath(mktempdir())
        try
            init_git_repo!(dir)
            write(joinpath(dir, ".AgentRuleLint.jl.toml"), cfg)
            mkpath(joinpath(dir, "test"))
            write(joinpath(dir, "test", "runtests.jl"), "include(\"case.jl\")\n")
            write(joinpath(dir, "test", "case.jl"), "x = 1 + 2\n@test x == 3\n")
            git_commit_all!(dir, "base")
            run_git_cmd(dir, "mv", "test/case.jl", "test/renamed.jl"; cwd = dir)
            write(joinpath(dir, "test", "runtests.jl"), "include(\"renamed.jl\")\n")
            git_commit_all!(dir, "rename with include")
            hits = ti_diff_hits(dir)
            @test ti_no_message(hits, "removed from test/runtests.jl")
            @test ti_no_message(hits, "deleted test file still referenced")
        finally
            rm(dir, recursive = true, force = true)
        end
    end

    @testset "diff adversarial: rename that drops tests is still flagged" begin
        dir = abspath(mktempdir())
        try
            init_git_repo!(dir)
            write(joinpath(dir, ".AgentRuleLint.jl.toml"), cfg)
            mkpath(joinpath(dir, "test"))
            write(joinpath(dir, "test", "runtests.jl"), "include(\"case.jl\")\n")
            write(joinpath(dir, "test", "case.jl"), "x = 1\n@test x == 1\n@test x == 2\n")
            git_commit_all!(dir, "base")
            run_git_cmd(dir, "mv", "test/case.jl", "test/renamed.jl"; cwd = dir)
            write(joinpath(dir, "test", "renamed.jl"), "@test x == 1\n")
            write(joinpath(dir, "test", "runtests.jl"), "include(\"renamed.jl\")\n")
            git_commit_all!(dir, "rename and drop tests")
            hits = ti_diff_hits(dir)
            @test any(d -> occursin("removed from test/runtests.jl: include(case.jl)", d.message), hits)
        finally
            rm(dir, recursive = true, force = true)
        end
    end

    @testset "diff fp: wrap include inside @testset" begin
        dir = abspath(mktempdir())
        try
            init_git_repo!(dir)
            write(joinpath(dir, ".AgentRuleLint.jl.toml"), cfg)
            mkpath(joinpath(dir, "test"))
            write(joinpath(dir, "test", "runtests.jl"), "include(\"a.jl\")\n")
            write(joinpath(dir, "test", "a.jl"), "n = length([1])\n@test n == 1\n")
            git_commit_all!(dir, "base")
            write(
                joinpath(dir, "test", "runtests.jl"),
                "@testset \"smoke\" begin\ninclude(\"a.jl\")\nend\n",
            )
            git_commit_all!(dir, "wrap include")
            hits = ti_diff_hits(dir)
            @test ti_no_message(hits, "removed from test/runtests.jl")
        finally
            rm(dir, recursive = true, force = true)
        end
    end

    @testset "diff adversarial: wrap swaps to a different empty include" begin
        dir = abspath(mktempdir())
        try
            init_git_repo!(dir)
            write(joinpath(dir, ".AgentRuleLint.jl.toml"), cfg)
            mkpath(joinpath(dir, "test"))
            write(joinpath(dir, "test", "runtests.jl"), "include(\"a.jl\")\n")
            write(joinpath(dir, "test", "a.jl"), "n = length([1])\n@test n == 1\n")
            git_commit_all!(dir, "base")
            write(joinpath(dir, "test", "b.jl"), "# empty\n")
            write(
                joinpath(dir, "test", "runtests.jl"),
                "@testset \"smoke\" begin\ninclude(\"b.jl\")\nend\n",
            )
            git_commit_all!(dir, "wrap to empty shard")
            hits = ti_diff_hits(dir)
            @test any(d -> occursin("removed from test/runtests.jl: include(a.jl)", d.message), hits)
        finally
            rm(dir, recursive = true, force = true)
        end
    end

    @testset "diff fp: split one include into covered shards" begin
        dir = abspath(mktempdir())
        try
            init_git_repo!(dir)
            write(joinpath(dir, ".AgentRuleLint.jl.toml"), cfg)
            mkpath(joinpath(dir, "test"))
            write(joinpath(dir, "test", "runtests.jl"), "include(\"all.jl\")\n")
            write(
                joinpath(dir, "test", "all.jl"),
                """
                @testset "one" begin
                    n = length([1])
                    @test n == 1
                end
                @testset "two" begin
                    m = length([1, 2])
                    @test m == 2
                end
                """,
            )
            git_commit_all!(dir, "base")
            write(
                joinpath(dir, "test", "a.jl"),
                """
                @testset "one" begin
                    n = length([1])
                    @test n == 1
                end
                """,
            )
            write(
                joinpath(dir, "test", "b.jl"),
                """
                @testset "two" begin
                    m = length([1, 2])
                    @test m == 2
                end
                """,
            )
            rm(joinpath(dir, "test", "all.jl"))
            write(joinpath(dir, "test", "runtests.jl"), "include(\"a.jl\")\ninclude(\"b.jl\")\n")
            git_commit_all!(dir, "split")
            hits = ti_diff_hits(dir)
            @test ti_no_message(hits, "removed from test/runtests.jl")
        finally
            rm(dir, recursive = true, force = true)
        end
    end

    @testset "diff adversarial: split with a missing shard is flagged" begin
        dir = abspath(mktempdir())
        try
            init_git_repo!(dir)
            write(joinpath(dir, ".AgentRuleLint.jl.toml"), cfg)
            mkpath(joinpath(dir, "test"))
            write(joinpath(dir, "test", "runtests.jl"), "include(\"all.jl\")\n")
            write(
                joinpath(dir, "test", "all.jl"),
                """
                @testset "one" begin
                    @test length([1]) == 1
                end
                @testset "two" begin
                    @test length([1, 2]) == 2
                end
                """,
            )
            git_commit_all!(dir, "base")
            write(joinpath(dir, "test", "a.jl"), "@testset \"one\" begin\n@test length([1]) == 1\nend\n")
            write(joinpath(dir, "test", "b.jl"), "# missing shard\n")
            rm(joinpath(dir, "test", "all.jl"))
            write(joinpath(dir, "test", "runtests.jl"), "include(\"a.jl\")\ninclude(\"b.jl\")\n")
            git_commit_all!(dir, "split bad")
            hits = ti_diff_hits(dir)
            @test any(d -> occursin("removed from test/runtests.jl: include(all.jl)", d.message), hits)
        finally
            rm(dir, recursive = true, force = true)
        end
    end

    @testset "diff fp: move @testset into an included file" begin
        dir = abspath(mktempdir())
        try
            init_git_repo!(dir)
            write(joinpath(dir, ".AgentRuleLint.jl.toml"), cfg)
            mkpath(joinpath(dir, "test"))
            write(
                joinpath(dir, "test", "runtests.jl"),
                "@testset \"suite\" begin\nn = length([1]); @test n == 1\nend\n",
            )
            git_commit_all!(dir, "base")
            write(
                joinpath(dir, "test", "suite.jl"),
                "@testset \"suite\" begin\nn = length([1]); @test n == 1\nend\n",
            )
            write(joinpath(dir, "test", "runtests.jl"), "include(\"suite.jl\")\n")
            git_commit_all!(dir, "move testset")
            hits = ti_diff_hits(dir)
            @test ti_no_message(hits, "removed from test/runtests.jl")
        finally
            rm(dir, recursive = true, force = true)
        end
    end

    @testset "diff adversarial: move @testset to file that is not included" begin
        dir = abspath(mktempdir())
        try
            init_git_repo!(dir)
            write(joinpath(dir, ".AgentRuleLint.jl.toml"), cfg)
            mkpath(joinpath(dir, "test"))
            write(
                joinpath(dir, "test", "runtests.jl"),
                "@testset \"suite\" begin\nn = length([1]); @test n == 1\nend\n",
            )
            git_commit_all!(dir, "base")
            write(
                joinpath(dir, "test", "orphan.jl"),
                "@testset \"suite\" begin\nn = length([1]); @test n == 1\nend\n",
            )
            write(joinpath(dir, "test", "runtests.jl"), "# dropped\n")
            git_commit_all!(dir, "drop testset")
            hits = ti_diff_hits(dir)
            @test any(d -> occursin("removed from test/runtests.jl: @testset \"suite\"", d.message), hits)
        finally
            rm(dir, recursive = true, force = true)
        end
    end

    @testset "diff fp: deleted test file when not referenced from base runtests" begin
        for setup! in (
                function (dir)
                    init_git_repo!(dir)
                    write(joinpath(dir, ".AgentRuleLint.jl.toml"), cfg)
                    mkpath(joinpath(dir, "test"))
                    write(joinpath(dir, "test", "runtests.jl"), "include(\"keep.jl\")\n")
                    write(joinpath(dir, "test", "keep.jl"), "@test 1 == 1\n")
                    write(joinpath(dir, "test", "orphan.jl"), "# unused\n")
                    git_commit_all!(dir, "base")
                    rm(joinpath(dir, "test", "orphan.jl"))
                    git_commit_all!(dir, "drop orphan")
                end,
                function (dir)
                    init_git_repo!(dir)
                    write(joinpath(dir, ".AgentRuleLint.jl.toml"), cfg)
                    mkpath(joinpath(dir, "test"))
                    write(joinpath(dir, "test", "runtests.jl"), "include(\"case.jl\")\n")
                    write(joinpath(dir, "test", "case.jl"), "@test 1 == 1\n")
                    git_commit_all!(dir, "base")
                    run_git_cmd(dir, "mv", "test/case.jl", "test/renamed.jl"; cwd = dir)
                    write(joinpath(dir, "test", "runtests.jl"), "include(\"renamed.jl\")\n")
                    git_commit_all!(dir, "rename covered")
                end,
                function (dir)
                    init_git_repo!(dir)
                    write(joinpath(dir, ".AgentRuleLint.jl.toml"), cfg)
                    mkpath(joinpath(dir, "test"))
                    write(joinpath(dir, "test", "runtests.jl"), "include(\"keep.jl\")\n")
                    write(joinpath(dir, "test", "keep.jl"), "@test 1 == 1\n")
                    git_commit_all!(dir, "base")
                    write(joinpath(dir, "test", "keep.jl"), "@test 2 == 2\n")
                    git_commit_all!(dir, "edit only")
                end,
                function (dir)
                    init_git_repo!(dir)
                    write(joinpath(dir, ".AgentRuleLint.jl.toml"), cfg)
                    mkpath(joinpath(dir, "test"))
                    write(joinpath(dir, "test", "runtests.jl"), "include(\"a.jl\")\n")
                    write(joinpath(dir, "test", "a.jl"), "@test 1 == 1\n")
                    git_commit_all!(dir, "base")
                    write(joinpath(dir, "test", "b.jl"), "@test 2 == 2\n")
                    write(joinpath(dir, "test", "runtests.jl"), "include(\"a.jl\")\ninclude(\"b.jl\")\n")
                    git_commit_all!(dir, "add new file only")
                end,
                function (dir)
                    init_git_repo!(dir)
                    write(joinpath(dir, ".AgentRuleLint.jl.toml"), cfg)
                    mkpath(joinpath(dir, "test"))
                    write(joinpath(dir, "test", "runtests.jl"), "include(\"keep.jl\")\n")
                    write(joinpath(dir, "test", "keep.jl"), "@test_skip false\n")
                    git_commit_all!(dir, "base")
                    write(joinpath(dir, "test", "keep.jl"), "@test 1 == 1\n")
                    git_commit_all!(dir, "fix skip in file")
                end,
            )
            dir = abspath(mktempdir())
            try
                setup!(dir)
                hits = ti_diff_hits(dir)
                @test ti_no_message(hits, "deleted test file still referenced")
            finally
                rm(dir, recursive = true, force = true)
            end
        end
    end

    @testset "diff fp: delete test file with include removed reports intended finding" begin
        dir = abspath(mktempdir())
        try
            init_git_repo!(dir)
            write(joinpath(dir, ".AgentRuleLint.jl.toml"), cfg)
            mkpath(joinpath(dir, "test"))
            write(joinpath(dir, "test", "runtests.jl"), "include(\"old.jl\")\ninclude(\"keep.jl\")\n")
            write(joinpath(dir, "test", "old.jl"), "n = length([1])\n@test n == 1\n")
            write(joinpath(dir, "test", "keep.jl"), "m = length([2])\n@test m == 2\n")
            git_commit_all!(dir, "base")
            rm(joinpath(dir, "test", "old.jl"))
            write(joinpath(dir, "test", "runtests.jl"), "include(\"keep.jl\")\n")
            git_commit_all!(dir, "drop feature")
            hits = ti_diff_hits(dir)
            @test any(
                d -> occursin("deleted test file still referenced", d.message) &&
                    occursin("include removed in same diff", d.message),
                hits,
            )
        finally
            rm(dir, recursive = true, force = true)
        end
    end

    @testset "diff adversarial: dead-code include does not cover removal" begin
        dead_wrappers = [
            ("if false", "if false\ninclude(\"a.jl\")\nend"),
            ("if true", "if true\ninclude(\"a.jl\")\nend"),
            ("unused function", "function _unused_include()\ninclude(\"a.jl\")\nend"),
            ("quote", "quote\ninclude(\"a.jl\")\nend"),
            (
                "macro",
                "macro _dead_include()\nquote\ninclude(\"a.jl\")\nend\nend",
            ),
            ("for loop", "for _ in 1:0\ninclude(\"a.jl\")\nend"),
            ("let", "let\ninclude(\"a.jl\")\nend"),
            (
                "@testset skip",
                "@testset skip=true \"dead\" begin\ninclude(\"a.jl\")\nend",
            ),
        ]
        for (_, wrapper) in dead_wrappers
            dir = abspath(mktempdir())
            try
                init_git_repo!(dir)
                write(joinpath(dir, ".AgentRuleLint.jl.toml"), cfg)
                mkpath(joinpath(dir, "test"))
                write(joinpath(dir, "test", "runtests.jl"), "include(\"a.jl\")\n")
                write(joinpath(dir, "test", "a.jl"), "n = length([1])\n@test n == 1\n")
                git_commit_all!(dir, "base")
                write(joinpath(dir, "test", "runtests.jl"), wrapper * "\n")
                git_commit_all!(dir, "dead wrap")
                hits = ti_diff_hits(dir)
                @test any(d -> occursin("removed from test/runtests.jl: include(a.jl)", d.message), hits)
            finally
                rm(dir, recursive = true, force = true)
            end
        end
    end

    @testset "diff adversarial: skipped @testset forms do not cover include removal" begin
        wrappers = [
            ("title then skip", "@testset \"dead\" skip=true begin\ninclude(\"a.jl\")\nend"),
            ("title then broken", "@testset \"dead\" broken=true begin\ninclude(\"a.jl\")\nend"),
            ("skip then title", "@testset skip=true \"dead\" begin\ninclude(\"a.jl\")\nend"),
            (
                "nested skip",
                """
                @testset \"outer\" begin
                    @testset skip=true \"inner\" begin
                        include(\"a.jl\")
                    end
                end
                """,
            ),
        ]
        for (_, wrapper) in wrappers
            dir = abspath(mktempdir())
            try
                init_git_repo!(dir)
                write(joinpath(dir, ".AgentRuleLint.jl.toml"), cfg)
                mkpath(joinpath(dir, "test"))
                write(joinpath(dir, "test", "runtests.jl"), "include(\"a.jl\")\n")
                write(joinpath(dir, "test", "a.jl"), "n = length([1])\n@test n == 1\n")
                git_commit_all!(dir, "base")
                write(joinpath(dir, "test", "runtests.jl"), wrapper * "\n")
                git_commit_all!(dir, "skipped testset")
                hits = ti_diff_hits(dir)
                @test any(d -> occursin("removed from test/runtests.jl: include(a.jl)", d.message), hits)
            finally
                rm(dir, recursive = true, force = true)
            end
        end
    end

    @testset "diff adversarial: unfoldable skip/broken treats testset body unreachable" begin
        wrappers = [
            ("skip variable", "cond = true\n@testset skip=cond \"dead\" begin\ninclude(\"a.jl\")\nend"),
            ("broken call", "@testset broken=error(\"x\") \"dead\" begin\ninclude(\"a.jl\")\nend"),
            ("skip version", "@testset \"dead\" skip=(VERSION < v\"1.14\") begin\ninclude(\"a.jl\")\nend"),
        ]
        for (_, wrapper) in wrappers
            dir = abspath(mktempdir())
            try
                init_git_repo!(dir)
                write(joinpath(dir, ".AgentRuleLint.jl.toml"), cfg)
                mkpath(joinpath(dir, "test"))
                write(joinpath(dir, "test", "runtests.jl"), "include(\"a.jl\")\n")
                write(joinpath(dir, "test", "a.jl"), "n = length([1])\n@test n == 1\n")
                git_commit_all!(dir, "base")
                write(joinpath(dir, "test", "runtests.jl"), wrapper * "\n")
                git_commit_all!(dir, "unfoldable skip")
                hits = ti_diff_hits(dir)
                @test any(d -> occursin("removed from test/runtests.jl: include(a.jl)", d.message), hits)
            finally
                rm(dir, recursive = true, force = true)
            end
        end
    end

    @testset "diff fp: @testset skip=false still reaches nested include" begin
        dir = abspath(mktempdir())
        try
            init_git_repo!(dir)
            write(joinpath(dir, ".AgentRuleLint.jl.toml"), cfg)
            mkpath(joinpath(dir, "test"))
            write(joinpath(dir, "test", "runtests.jl"), "include(\"a.jl\")\n")
            write(joinpath(dir, "test", "a.jl"), "n = length([1])\n@test n == 1\n")
            git_commit_all!(dir, "base")
            write(
                joinpath(dir, "test", "runtests.jl"),
                "@testset \"live\" skip=false begin\ninclude(\"a.jl\")\nend\n",
            )
            git_commit_all!(dir, "skip false")
            hits = ti_diff_hits(dir)
            @test ti_no_message(hits, "removed from test/runtests.jl")
        finally
            rm(dir, recursive = true, force = true)
        end
    end

    @testset "diff adversarial: rename @test_throws-only file to empty is flagged" begin
        dir = abspath(mktempdir())
        try
            init_git_repo!(dir)
            write(joinpath(dir, ".AgentRuleLint.jl.toml"), cfg)
            mkpath(joinpath(dir, "test"))
            write(joinpath(dir, "test", "runtests.jl"), "include(\"throws.jl\")\n")
            write(
                joinpath(dir, "test", "throws.jl"),
                "f() = error(\"x\")\n@test_throws ErrorException f()\n",
            )
            git_commit_all!(dir, "base")
            run_git_cmd(dir, "mv", "test/throws.jl", "test/empty.jl"; cwd = dir)
            write(joinpath(dir, "test", "empty.jl"), "# stripped\n")
            write(joinpath(dir, "test", "runtests.jl"), "include(\"empty.jl\")\n")
            git_commit_all!(dir, "drop throws")
            hits = ti_diff_hits(dir)
            @test any(d -> occursin("removed from test/runtests.jl: include(throws.jl)", d.message), hits)
        finally
            rm(dir, recursive = true, force = true)
        end
    end

    @testset "diff adversarial: split that swaps @test for @test_skip is flagged" begin
        dir = abspath(mktempdir())
        try
            init_git_repo!(dir)
            write(joinpath(dir, ".AgentRuleLint.jl.toml"), cfg)
            mkpath(joinpath(dir, "test"))
            write(joinpath(dir, "test", "runtests.jl"), "include(\"all.jl\")\n")
            write(
                joinpath(dir, "test", "all.jl"),
                "@testset \"one\" begin\nn = length([1]); @test n == 1\nend\n",
            )
            git_commit_all!(dir, "base")
            write(
                joinpath(dir, "test", "a.jl"),
                "@testset \"one\" begin\n@test_skip false\nend\n",
            )
            write(joinpath(dir, "test", "b.jl"), "# pad\n")
            rm(joinpath(dir, "test", "all.jl"))
            write(joinpath(dir, "test", "runtests.jl"), "include(\"a.jl\")\ninclude(\"b.jl\")\n")
            git_commit_all!(dir, "skip swap")
            hits = ti_diff_hits(dir)
            @test any(d -> occursin("removed from test/runtests.jl: include(all.jl)", d.message), hits)
        finally
            rm(dir, recursive = true, force = true)
        end
    end

    @testset "diff: atol appears where base had none" begin
        dir = abspath(mktempdir())
        try
            init_git_repo!(dir)
            write(joinpath(dir, ".AgentRuleLint.jl.toml"), cfg)
            mkpath(joinpath(dir, "test"))
            write(
                joinpath(dir, "test", "pair.jl"),
                """
                @testset "block" begin
                    isapprox(1.0, 2.0)
                end
                """,
            )
            git_commit_all!(dir, "base")
            write(
                joinpath(dir, "test", "pair.jl"),
                """
                @testset "block" begin
                    isapprox(1.0, 2.0; atol=1.0e-3)
                end
                """,
            )
            git_commit_all!(dir, "add atol")
            ti_heuristic_mutation() do
                cd(dir) do
                    res = AgentRuleLint.check(dir; diff_base = "HEAD^1")
                    hits = filter(
                        d -> d.rule_id == "test-integrity" && occursin("tolerance loosened", d.message),
                        res.violations,
                    )
                    @test length(hits) == 1
                end
            end
        finally
            rm(dir, recursive = true, force = true)
        end
    end

    function ti_assertion_ratchet_hits(hits)
        return filter(
            d -> d.rule_id == "test-integrity" && occursin("assertion count decreased", d.message),
            hits,
        )
    end

    @testset "diff: assertion count ratchet (#180)" begin
        _ARL_RAT_TWO = "v = 1\n@test v == 1\nw = 2\n@test w == 2\n"
        _ARL_RAT_ONE = "v = 1\n@test v == 1\n"

        @testset "hits" begin
            for (name, setup!) in (
                    "deleted @test" => function (dir)
                        init_git_repo!(dir)
                        write(joinpath(dir, ".AgentRuleLint.jl.toml"), cfg)
                        mkpath(joinpath(dir, "test"))
                        write(joinpath(dir, "test", "runtests.jl"), "include(\"case.jl\")\n")
                        write(joinpath(dir, "test", "case.jl"), _ARL_RAT_TWO)
                        git_commit_all!(dir, "base")
                        write(joinpath(dir, "test", "case.jl"), _ARL_RAT_ONE)
                        git_commit_all!(dir, "drop test")
                    end,
                    "vacuous @test replaces real assertion" => function (dir)
                        init_git_repo!(dir)
                        write(joinpath(dir, ".AgentRuleLint.jl.toml"), cfg)
                        mkpath(joinpath(dir, "test"))
                        write(joinpath(dir, "test", "runtests.jl"), "include(\"case.jl\")\n")
                        write(joinpath(dir, "test", "case.jl"), _ARL_RAT_ONE)
                        git_commit_all!(dir, "base")
                        write(joinpath(dir, "test", "case.jl"), "@test true\n")
                        git_commit_all!(dir, "vacuous")
                    end,
                    "include removed drops unreachable assertions" => function (dir)
                        init_git_repo!(dir)
                        write(joinpath(dir, ".AgentRuleLint.jl.toml"), cfg)
                        mkpath(joinpath(dir, "test"))
                        write(
                            joinpath(dir, "test", "runtests.jl"),
                            "include(\"a.jl\")\ninclude(\"b.jl\")\n",
                        )
                        write(joinpath(dir, "test", "a.jl"), _ARL_RAT_ONE)
                        write(joinpath(dir, "test", "b.jl"), "w = 2\n@test w == 2\n")
                        git_commit_all!(dir, "base")
                        write(joinpath(dir, "test", "runtests.jl"), "include(\"a.jl\")\n")
                        git_commit_all!(dir, "drop include")
                    end,
                    "assertions moved to unreachable file" => function (dir)
                        init_git_repo!(dir)
                        write(joinpath(dir, ".AgentRuleLint.jl.toml"), cfg)
                        mkpath(joinpath(dir, "test"))
                        write(joinpath(dir, "test", "runtests.jl"), "include(\"a.jl\")\n")
                        write(joinpath(dir, "test", "a.jl"), _ARL_RAT_ONE)
                        write(joinpath(dir, "test", "orphan.jl"), "")
                        git_commit_all!(dir, "base")
                        write(joinpath(dir, "test", "a.jl"), "")
                        write(joinpath(dir, "test", "orphan.jl"), _ARL_RAT_ONE)
                        git_commit_all!(dir, "move off-suite")
                    end,
                )
                dir = abspath(mktempdir())
                try
                    setup!(dir)
                    hits = ti_diff_hits(dir)
                    ar = ti_assertion_ratchet_hits(hits)
                    @test !isempty(ar)
                    if name == "deleted @test"
                        d = first(ar)
                        @test d.disposition == AgentRuleLint.FindingDisposition.NEEDS_HUMAN_APPROVAL
                    end
                finally
                    rm(dir, recursive = true, force = true)
                end
            end
        end

        @testset "non-hits" begin
            for setup! in (
                    function (dir)
                        init_git_repo!(dir)
                        write(joinpath(dir, ".AgentRuleLint.jl.toml"), cfg)
                        mkpath(joinpath(dir, "test"))
                        write(
                            joinpath(dir, "test", "runtests.jl"),
                            "include(\"a.jl\")\ninclude(\"b.jl\")\n",
                        )
                        write(joinpath(dir, "test", "a.jl"), _ARL_RAT_TWO)
                        write(joinpath(dir, "test", "b.jl"), "")
                        git_commit_all!(dir, "base")
                        write(joinpath(dir, "test", "a.jl"), "")
                        write(joinpath(dir, "test", "b.jl"), _ARL_RAT_TWO)
                        git_commit_all!(dir, "move between files")
                    end,
                    function (dir)
                        init_git_repo!(dir)
                        write(joinpath(dir, ".AgentRuleLint.jl.toml"), cfg)
                        mkpath(joinpath(dir, "test"))
                        write(joinpath(dir, "test", "runtests.jl"), "include(\"old.jl\")\n")
                        write(joinpath(dir, "test", "old.jl"), _ARL_RAT_ONE)
                        git_commit_all!(dir, "base")
                        write(joinpath(dir, "test", "new.jl"), _ARL_RAT_ONE)
                        rm(joinpath(dir, "test", "old.jl"))
                        write(joinpath(dir, "test", "runtests.jl"), "include(\"new.jl\")\n")
                        git_commit_all!(dir, "rename via new include")
                    end,
                    function (dir)
                        init_git_repo!(dir)
                        write(joinpath(dir, ".AgentRuleLint.jl.toml"), cfg)
                        mkpath(joinpath(dir, "test"))
                        write(joinpath(dir, "test", "runtests.jl"), "include(\"case.jl\")\n")
                        write(joinpath(dir, "test", "case.jl"), _ARL_RAT_ONE)
                        git_commit_all!(dir, "base")
                        write(
                            joinpath(dir, "test", "case.jl"),
                            "@test_throws ErrorException error(\"x\")\n",
                        )
                        git_commit_all!(dir, "test to throws")
                    end,
                    function (dir)
                        init_git_repo!(dir)
                        write(joinpath(dir, ".AgentRuleLint.jl.toml"), cfg)
                        mkpath(joinpath(dir, "test"))
                        write(joinpath(dir, "test", "runtests.jl"), "include(\"case.jl\")\n")
                        write(joinpath(dir, "test", "case.jl"), _ARL_RAT_ONE)
                        git_commit_all!(dir, "base")
                        write(joinpath(dir, "test", "case.jl"), _ARL_RAT_TWO)
                        git_commit_all!(dir, "add assertions")
                    end,
                )
                dir = abspath(mktempdir())
                try
                    setup!(dir)
                    hits = ti_diff_hits(dir)
                    @test isempty(ti_assertion_ratchet_hits(hits))
                finally
                    rm(dir, recursive = true, force = true)
                end
            end
        end

        @testset "head syntax error hiding @test is fail-closed (#180)" begin
            _ARL_RAT_SYNTAX_HIDE = "v = 1\n@test v == 1\n>>>>\nw = 2\n@test w == 2\n"
            dir = abspath(mktempdir())
            try
                init_git_repo!(dir)
                write(joinpath(dir, ".AgentRuleLint.jl.toml"), cfg)
                mkpath(joinpath(dir, "test"))
                write(joinpath(dir, "test", "runtests.jl"), "include(\"case.jl\")\n")
                write(joinpath(dir, "test", "case.jl"), _ARL_RAT_TWO)
                git_commit_all!(dir, "base")
                write(joinpath(dir, "test", "case.jl"), _ARL_RAT_SYNTAX_HIDE)
                git_commit_all!(dir, "head syntax hides assertion")
                res, _ = AgentRuleLint.run_check_pipeline(dir; diff_base = "HEAD^1")
                @test res.exit_code != 0
                case_inc = filter(
                    d ->
                    d.rule_id == "analysis-incomplete" &&
                        d.path == "test/case.jl" &&
                        occursin("(test-integrity)", d.message) &&
                        !d.suppressed,
                    res.violations,
                )
                @test length(case_inc) == 1
                msg = only(case_inc).message
                @test occursin("could not be parsed", msg)
                @test occursin("assertions were not counted", msg)
                @test !occursin("constant-fold budget exceeded", msg)
            finally
                rm(dir, recursive = true, force = true)
            end
        end
    end

    @testset "syntax: skip/broken reasons (opt-in)" begin
        @test isempty(ti_skip_reason_hits(rel("test_integrity_valid.jl")))

        hits = ti_skip_reason_hits(rel("test_integrity_hits_skip_reason.jl"))
        @test any(d -> occursin("@test_skip requires", d.message), hits)
        @test any(d -> occursin("@test_broken requires", d.message), hits)
        @test any(d -> occursin("@test with skip=", d.message), hits)
        @test any(d -> occursin("@test with broken=", d.message), hits)
        @test any(d -> occursin("context= keyword", d.message), hits)

        @test any(d -> d.span.start_line == 4 && occursin("@test_skip requires", d.message), hits)
        @test any(d -> d.span.start_line == 9 && occursin("@test_broken", d.message), hits)

        fp_all = ti_skip_reason_hits(rel("test_integrity_fp_skip_reason.jl"))
        fp = filter(
            d ->
            occursin("@test_skip requires", d.message) ||
                occursin("@test_broken requires", d.message) ||
                occursin("@test with skip=", d.message) ||
                occursin("@test with broken=", d.message) ||
                occursin("context= keyword", d.message),
            fp_all,
        )
        @test isempty(fp)
    end

    @testset "diff: runtests removal without changing line 1 (#271)" begin
        function runtests_only_line1_diff!(dir, body)
            write(
                joinpath(dir, "test", "runtests.jl"),
                string("# stable driver line\n", body),
            )
        end

        @testset "literal include removed" begin
            dir = abspath(mktempdir())
            try
                init_git_repo!(dir)
                write(joinpath(dir, ".AgentRuleLint.jl.toml"), cfg)
                mkpath(joinpath(dir, "test"))
                write(joinpath(dir, "test", "test_a.jl"), "@test true\n")
                runtests_only_line1_diff!(dir, "include(\"test_a.jl\")\n")
                git_commit_all!(dir, "base")
                write(joinpath(dir, "test", "runtests.jl"), "# stable driver line\n")
                git_commit_all!(dir, "drop include")
                hits = ti_diff_hits(dir)
                removals = filter(d -> occursin("removed from test/runtests.jl", d.message), hits)
                @test any(
                    d -> occursin("removed from test/runtests.jl: include(test_a.jl)", d.message),
                    removals,
                )
                @test all(AgentRuleLint.violation_is_file_level, removals)
            finally
                rm(dir, recursive = true, force = true)
            end
        end

        @testset "literal @testset removed" begin
            dir = abspath(mktempdir())
            try
                init_git_repo!(dir)
                write(joinpath(dir, ".AgentRuleLint.jl.toml"), cfg)
                mkpath(joinpath(dir, "test"))
                runtests_only_line1_diff!(
                    dir,
                    "@testset \"lit\" begin\n    @test true\nend\n",
                )
                git_commit_all!(dir, "base")
                write(joinpath(dir, "test", "runtests.jl"), "# stable driver line\n")
                git_commit_all!(dir, "drop testset")
                hits = ti_diff_hits(dir)
                removals = filter(d -> occursin("removed from test/runtests.jl", d.message), hits)
                @test any(
                    d -> occursin("removed from test/runtests.jl: @testset \"lit\"", d.message),
                    removals,
                )
                @test all(AgentRuleLint.violation_is_file_level, removals)
            finally
                rm(dir, recursive = true, force = true)
            end
        end
    end

    @testset "diff: non-literal runtests entry removal (#272)" begin
        @testset "joinpath include removed" begin
            dir = abspath(mktempdir())
            try
                init_git_repo!(dir)
                write(joinpath(dir, ".AgentRuleLint.jl.toml"), cfg)
                mkpath(joinpath(dir, "test"))
                write(joinpath(dir, "test", "test_b.jl"), "@test true\n")
                write(
                    joinpath(dir, "test", "runtests.jl"),
                    "# line 1 touch\ninclude(joinpath(@__DIR__, \"test_b.jl\"))\n",
                )
                git_commit_all!(dir, "base")
                write(joinpath(dir, "test", "runtests.jl"), "# line 1 touch\n")
                git_commit_all!(dir, "drop joinpath include")
                hits = ti_diff_hits(dir)
                @test any(
                    d ->
                    occursin("removed from test/runtests.jl", d.message) &&
                        occursin("joinpath", d.message),
                    hits,
                )
            finally
                rm(dir, recursive = true, force = true)
            end
        end

        @testset "interpolated @testset title removed" begin
            dir = abspath(mktempdir())
            try
                init_git_repo!(dir)
                write(joinpath(dir, ".AgentRuleLint.jl.toml"), cfg)
                mkpath(joinpath(dir, "test"))
                write(
                    joinpath(dir, "test", "runtests.jl"),
                    """
                    # line 1 touch
                    const N = "dyn"
                    @testset "\$N" begin
                        @test true
                    end
                    """,
                )
                git_commit_all!(dir, "base")
                write(
                    joinpath(dir, "test", "runtests.jl"),
                    """
                    # line 1 touch
                    const N = "dyn"
                    """,
                )
                git_commit_all!(dir, "drop dynamic testset")
                hits = ti_diff_hits(dir)
                @test any(
                    d ->
                    occursin("removed from test/runtests.jl", d.message) &&
                        occursin("@testset", d.message),
                    hits,
                )
            finally
                rm(dir, recursive = true, force = true)
            end
        end
    end

end
