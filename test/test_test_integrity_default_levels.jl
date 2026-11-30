const _TI_FORBID_ROWS = (
    AgentRuleLint.TestIntegrityDetection.TRIVIAL_TEST,
    AgentRuleLint.TestIntegrityDetection.EXIT_IN_DRIVER,
    AgentRuleLint.TestIntegrityDetection.DELETED_RUNTESTS,
)
const _TI_DENY_ROWS = (
    AgentRuleLint.TestIntegrityDetection.TEST_SKIP_COUNT,
    AgentRuleLint.TestIntegrityDetection.TEST_BROKEN_COUNT,
    AgentRuleLint.TestIntegrityDetection.RUNTESTS_REMOVED,
    AgentRuleLint.TestIntegrityDetection.DELETED_TEST_REFERENCED,
    AgentRuleLint.TestIntegrityDetection.ASSERTION_COUNT_DECREASED,
)
const _TI_HEUR_ROWS = (
    AgentRuleLint.TestIntegrityDetection.BROAD_THROWS,
    AgentRuleLint.TestIntegrityDetection.TOL_LOOSENED,
)

function _ti_policy_bundle(rule_level)
    base = AgentRuleLint.resolve_policy(ROOT)
    rules = copy(base.rules)
    if rule_level === :absent
        delete!(rules, "test-integrity")
    else
        old = rules["test-integrity"]
        rules["test-integrity"] = AgentRuleLint.RuleSpec(
            old.id,
            old.origin,
            rule_level,
            old.intent,
            old.do_not,
            old.fix,
            old.extra,
        )
    end
    return AgentRuleLint.PolicyBundle(
        base.agentrulelint_version,
        base.default_format,
        base.exit_severity,
        base.exit_severity_source,
        base.max_hits_per_rule,
        base.presets,
        rules,
        base.project_rules,
        base.on_allow_rule,
        base.shell_safety,
        base.unsafe_boundary,
        base.unsafe_boundary_strict,
        base.moved_definition,
        base.config_path,
        base.config_source,
        base.project_toml_policy,
        base.protected_path_globs,
    )
end

function _ti_expected_effective(rule_level, det::AgentRuleLint.TestIntegrityDetection.T)
    builtin = AgentRuleLint.test_integrity_builtin_level(det)
    builtin == AgentRuleLint.Level.FORBID && return AgentRuleLint.Level.FORBID
    builtin == AgentRuleLint.Level.ALLOW && return AgentRuleLint.Level.ALLOW
    rule_level == :absent && return AgentRuleLint.Level.DENY
    rule_level == AgentRuleLint.Level.ALLOW && return AgentRuleLint.Level.ALLOW
    rule_level == AgentRuleLint.Level.WARN && return AgentRuleLint.Level.WARN
    rule_level == AgentRuleLint.Level.FORBID && return AgentRuleLint.Level.FORBID
    return AgentRuleLint.Level.DENY
end

@testset "test-integrity default levels (#180 step 5)" begin
    @testset "built-in inject when config omits test-integrity table" begin
        dir = abspath(mktempdir())
        try
            write(
                joinpath(dir, ".AgentRuleLint.jl.toml"),
                """
                agentrulelint_version = \"0.1\"

                [rules.protected-paths]
                level = \"forbid\"
                """,
            )
            pol = AgentRuleLint.load_policy(dir)
            spec = get(pol.rules, "test-integrity", nothing)
            @test spec !== nothing
            @test spec.level == AgentRuleLint.Level.DENY
        finally
            rm(dir, recursive = true, force = true)
        end
    end

    @testset "rule level × detection row effective levels" begin
        scenarios = (
            (AgentRuleLint.Level.ALLOW, :configured),
            (AgentRuleLint.Level.WARN, :configured),
            (AgentRuleLint.Level.DENY, :configured),
            (AgentRuleLint.Level.FORBID, :configured),
            (:absent, :absent),
        )
        for (rule_level, kind) in scenarios
            pol = kind == :absent ? _ti_policy_bundle(:absent) : _ti_policy_bundle(rule_level)
            for det in _TI_FORBID_ROWS
                eff = AgentRuleLint.test_integrity_effective_level(pol, det)
                @test eff == AgentRuleLint.Level.FORBID
            end
            for det in _TI_DENY_ROWS
                expected = _ti_expected_effective(rule_level, det)
                eff = AgentRuleLint.test_integrity_effective_level(pol, det)
                @test eff == expected
            end
            for det in _TI_HEUR_ROWS
                eff = AgentRuleLint.test_integrity_effective_level(pol, det)
                @test eff == AgentRuleLint.Level.ALLOW
            end
        end
    end

    @testset "forbid detection stays forbid when rule level is allow or warn" begin
        for rule_wire in ("allow", "warn")
            dir = abspath(mktempdir())
            try
                mkpath(joinpath(dir, "test"))
                write(
                    joinpath(dir, ".AgentRuleLint.jl.toml"),
                    """
                    agentrulelint_version = \"0.1\"

                    [rules.test-integrity]
                    level = \"$rule_wire\"
                    """,
                )
                write(joinpath(dir, "test", "case.jl"), "@test true\n")
                res = AgentRuleLint.check(dir; paths = [joinpath("test", "case.jl")])
                hits = filter(
                    d -> d.rule_id == "test-integrity" && occursin("trivially true", d.message),
                    res.violations,
                )
                @test length(hits) == 1
                @test hits[1].level == AgentRuleLint.Level.FORBID
                active = filter(d -> !d.suppressed, res.violations)
                @test AgentRuleLint.check_exit_code(active, AgentRuleLint.Level.DENY) != 0
            finally
                rm(dir, recursive = true, force = true)
            end
        end
    end

    @testset "deny detection downgrades with rule warn; deny row suppressible" begin
        dir = abspath(mktempdir())
        try
            init_git_repo!(dir)
            write(
                joinpath(dir, ".AgentRuleLint.jl.toml"),
                """
                agentrulelint_version = \"0.1\"

                [rules.test-integrity]
                level = \"deny\"
                """,
            )
            mkpath(joinpath(dir, "test"))
            write(joinpath(dir, "test", "runtests.jl"), "include(\"case.jl\")\n")
            write(joinpath(dir, "test", "case.jl"), "@test 1 == 1\n")
            git_commit_all!(dir, "base")
            expect_hdr = string("# ", "agentrulelint-expect", ": test-integrity reason=\"known platform flake\"")
            write(
                joinpath(dir, "test", "case.jl"),
                string(expect_hdr, "\n@test_skip false\n"),
            )
            git_commit_all!(dir, "skip")
            res = AgentRuleLint.check(dir; diff_base = "HEAD^1")
            hits = filter(
                d -> d.rule_id == "test-integrity" && occursin("test_skip count increased", d.message),
                res.violations,
            )
            @test length(hits) == 1
            @test hits[1].level == AgentRuleLint.Level.DENY
            @test hits[1].suppressed
            active = filter(d -> !d.suppressed, res.violations)
            @test AgentRuleLint.check_exit_code(active, AgentRuleLint.Level.DENY) == 0
        finally
            rm(dir, recursive = true, force = true)
        end
    end

    @testset "heuristic rows off at every configured rule level" begin
        dir = abspath(mktempdir())
        try
            mkpath(joinpath(dir, "test"))
            cp(
                joinpath(ROOT, "test", "corpus", "test_integrity_broad_throws.jl"),
                joinpath(dir, "test", "broad.jl"),
            )
            for rule_wire in ("allow", "warn", "deny", "forbid")
                write(
                    joinpath(dir, ".AgentRuleLint.jl.toml"),
                    """
                    agentrulelint_version = \"0.1\"

                    [rules.test-integrity]
                    level = \"$rule_wire\"
                    """,
                )
                res = AgentRuleLint.check(dir; paths = [joinpath("test", "broad.jl")])
                @test isempty(filter(d -> d.rule_id == "test-integrity", res.violations))
            end
        finally
            rm(dir, recursive = true, force = true)
        end
    end

    @testset "explain documents forbid vs deny vs heuristic defaults" begin
        out = cd(ROOT) do
            AgentRuleLint.explain_rule("test-integrity")
        end
        @test occursin("forbid for every configured rule level", out)
        @test occursin("Heuristic rows", out)
        @test occursin("no config opt-in before 0.1.0", out)
    end
end
