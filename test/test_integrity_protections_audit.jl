# Item 4 (#63): audit whether PR-writable config can disable integrity protections.
# Related detail: test_config_cli_fail_closed.jl, test_protected_paths.jl,
# test_diff_policy_from_base.jl, test_config_rename_fail_closed.jl, test_scope_paths.jl,
# test_exit_severity.jl (forbid always fails the run).
# Policy source overrides are CLI `--config` / `--config-from` and diff default base ref only;
# there is no environment-variable hook in `src/`.

const _AUDIT_PP = "protected-paths"
const _AUDIT_CR = "ceiling-ratchet"
const _AUDIT_SP = "scope-paths"

@testset "integrity protections audit (#63 item 4)" begin

    function ver_cfg(extra::AbstractString = "")
        v = agentrulelint_version_pin()
        return """
        agentrulelint_version = \"$(v)\"
        $extra
        """
    end

    function integrity_hits(res, rid::AbstractString)
        return filter(
            d ->
            d.rule_id == rid && !d.suppressed &&
                d.expect_status != AgentRuleLint.ExpectStatus.FULFILLED &&
                d.level != AgentRuleLint.Level.ALLOW,
            res.violations,
        )
    end

    function pp_hits(res)
        return integrity_hits(res, _AUDIT_PP)
    end

    function init_jetls_diff!(dir::AbstractString; cfg::AbstractString = ver_cfg("[rules.protected-paths]\nlevel = \"forbid\"\n"))
        write(joinpath(dir, ".AgentRuleLint.jl.toml"), cfg)
        write(joinpath(dir, ".JETLSConfig.toml"), "a = 1\n")
        git_commit_all!(dir, "base")
        write(joinpath(dir, ".JETLSConfig.toml"), "a = 2\n")
        git_commit_all!(dir, "jetls")
        return nothing
    end

    @testset "omit integrity rule tables: inject at forbid, protections stay active" begin
        dir = abspath(mktempdir())
        try
            init_git_repo!(dir)
            init_jetls_diff!(dir; cfg = ver_cfg())
            pol = AgentRuleLint.load_policy(dir)
            for rid in (_AUDIT_PP, _AUDIT_CR, _AUDIT_SP)
                spec = get(pol.rules, rid, nothing)
                @test spec !== nothing
                @test spec.level == AgentRuleLint.Level.FORBID
            end
            res = AgentRuleLint.check(dir; diff_base = "HEAD^1")
            hits = pp_hits(res)
            @test length(hits) == 1
            @test first(hits).path == ".JETLSConfig.toml"
            @test first(hits).level == AgentRuleLint.Level.FORBID
            @test res.exit_code == 1
        finally
            rm(dir, recursive = true, force = true)
        end
    end

    @testset "empty paths list: user globs absent, auto-protected paths still fire" begin
        dir = abspath(mktempdir())
        try
            init_git_repo!(dir)
            init_jetls_diff!(
                dir;
                cfg = ver_cfg(
                    """
                    [rules.protected-paths]
                    level = \"forbid\"
                    paths = []
                    """,
                ),
            )
            res = AgentRuleLint.check(dir; diff_base = "HEAD^1")
            hits = pp_hits(res)
            @test length(hits) == 1
            @test first(hits).path == ".JETLSConfig.toml"
            @test res.exit_code == 1
        finally
            rm(dir, recursive = true, force = true)
        end
    end

    @testset "user glob matches nothing: auto-protected config edit still forbidden" begin
        dir = abspath(mktempdir())
        try
            init_git_repo!(dir)
            write(
                joinpath(dir, ".AgentRuleLint.jl.toml"),
                ver_cfg(
                    """
                    [rules.protected-paths]
                    level = \"forbid\"
                    [[rules.protected-paths.paths]]
                    glob = \"no-such-tree/**\"
                    reason = \"never matches\"
                    """,
                ),
            )
            git_commit_all!(dir, "base")
            write(
                joinpath(dir, ".AgentRuleLint.jl.toml"),
                ver_cfg(
                    """
                    exit_severity = \"deny\"
                    [rules.protected-paths]
                    level = \"forbid\"
                    [[rules.protected-paths.paths]]
                    glob = \"no-such-tree/**\"
                    reason = \"never matches\"
                    """,
                ),
            )
            git_commit_all!(dir, "config exit_severity change")
            res = AgentRuleLint.check(dir; diff_base = "HEAD^1")
            hits = pp_hits(res)
            @test length(hits) == 1
            @test first(hits).path == AgentRuleLint.CONFIG_FILENAME
            @test res.exit_code == 1
        finally
            rm(dir, recursive = true, force = true)
        end
    end

    @testset "on filter excluding change type weakens user glob only (auto paths ignore on)" begin
        dir = abspath(mktempdir())
        try
            init_git_repo!(dir)
            write(
                joinpath(dir, ".AgentRuleLint.jl.toml"),
                ver_cfg(
                    """
                    [rules.protected-paths]
                    level = \"forbid\"
                    paths = [
                      { glob = \"guard/**\", on = [\"deleted\", \"renamed\"], reason = \"guard\" },
                    ]
                    """,
                ),
            )
            mkpath(joinpath(dir, "guard"))
            write(joinpath(dir, "guard", "x.jl"), "1\n")
            write(joinpath(dir, ".JETLSConfig.toml"), "1\n")
            git_commit_all!(dir, "base")
            write(joinpath(dir, "guard", "x.jl"), "2\n")
            write(joinpath(dir, ".JETLSConfig.toml"), "2\n")
            git_commit_all!(dir, "both")
            res = AgentRuleLint.check(dir; diff_base = "HEAD^1")
            @test isempty(filter(h -> h.path == "guard/x.jl", pp_hits(res)))
            jetls = pp_hits(res)
            @test length(jetls) == 1
            @test first(jetls).path == ".JETLSConfig.toml"
            @test res.exit_code == 1
        finally
            rm(dir, recursive = true, force = true)
        end
    end

    @testset "config cannot drop auto-protected config filename via paths" begin
        dir = abspath(mktempdir())
        try
            init_git_repo!(dir)
            write(joinpath(dir, ".AgentRuleLint.jl.toml"), ver_cfg("[rules.protected-paths]\nlevel = \"forbid\"\n"))
            git_commit_all!(dir, "base")
            write(joinpath(dir, ".AgentRuleLint.jl.toml"), ver_cfg())
            git_commit_all!(dir, "weaken attempt")
            res = AgentRuleLint.check(dir; diff_base = "HEAD^1")
            hits = pp_hits(res)
            @test length(hits) == 1
            @test first(hits).path == AgentRuleLint.CONFIG_FILENAME
            @test res.exit_code == 1
        finally
            rm(dir, recursive = true, force = true)
        end
    end

    @testset "same diff: policy from base ref; head self-weaken is still flagged" begin
        dir = abspath(mktempdir())
        try
            init_git_repo!(dir)
            write(
                joinpath(dir, ".AgentRuleLint.jl.toml"),
                ver_cfg("[rules.protected-paths]\nlevel = \"forbid\"\n"),
            )
            write(joinpath(dir, ".JETLSConfig.toml"), "1\n")
            git_commit_all!(dir, "base")
            write(
                joinpath(dir, ".AgentRuleLint.jl.toml"),
                ver_cfg("[rules.protected-paths]\nlevel = \"allow\"\n"),
            )
            write(joinpath(dir, ".JETLSConfig.toml"), "2\n")
            git_commit_all!(dir, "bypass")
            res = AgentRuleLint.check(dir; diff_base = "HEAD^1")
            @test res.config_source.kind == AgentRuleLint.ConfigSourceKind.GIT_REF
            @test res.config_source.ref == "HEAD^1"
            paths = Set(h.path for h in pp_hits(res))
            @test paths == Set([AgentRuleLint.CONFIG_FILENAME, ".JETLSConfig.toml"])
            @test res.exit_code == 1
            err = @test_throws AgentRuleLint.ConfigError AgentRuleLint.check(
                dir;
                diff_base = "HEAD^1",
                worktree_config = true,
            )
            @test occursin("must be forbid", sprint(showerror, err.value))
            @test AgentRuleLint.exit_code_for_error(err.value) == 2
        finally
            rm(dir, recursive = true, force = true)
        end
    end

    @testset "level allow in config: ConfigError exit 2" begin
        root = mktempdir()
        try
            write(
                joinpath(root, ".AgentRuleLint.jl.toml"),
                ver_cfg("[rules.$_AUDIT_CR]\nlevel = \"allow\"\n"),
            )
            err = @test_throws AgentRuleLint.ConfigError AgentRuleLint.check(root)
            msg = sprint(showerror, err.value)
            @test occursin("must be forbid", msg)
            @test AgentRuleLint.exit_code_for_error(err.value) == 2
            @test AgentRuleLint.cli_main(["check", root]) == 2
        finally
            rm(root, recursive = true, force = true)
        end
    end

    @testset "worktree-config cannot pair with config-from: CLI exit 2" begin
        @test AgentRuleLint.cli_main(["check", "--diff", "--worktree-config", "--config-from", "HEAD"]) == 2
    end

    @testset "protected-paths diff hits are never expect-suppressed" begin
        dir = abspath(mktempdir())
        try
            init_git_repo!(dir)
            write(
                joinpath(dir, ".AgentRuleLint.jl.toml"),
                ver_cfg(
                    """
                    [rules.protected-paths]
                    level = \"forbid\"

                    [[project_rules]]
                    id = \"noop\"
                    level = \"allow\"
                    paths = [\".JETLSConfig.toml\"]
                    forbid_literals = []
                    """,
                ),
            )
            write(joinpath(dir, ".JETLSConfig.toml"), "1\n")
            write(joinpath(dir, "other.jl"), "# agentrulelint-expect: protected-paths reason=\"waive\"\n1\n")
            git_commit_all!(dir, "base")
            write(joinpath(dir, ".JETLSConfig.toml"), "2\n")
            git_commit_all!(dir, "change")
            res = AgentRuleLint.check(dir; diff_base = "HEAD^1")
            hits = pp_hits(res)
            @test length(hits) == 1
            @test all(!h.suppressed for h in hits)
            @test all(h.expect_status == AgentRuleLint.ExpectStatus.NONE for h in hits)
            @test res.exit_code == 1
        finally
            rm(dir, recursive = true, force = true)
        end
    end

    @testset "missing protected-paths in policy: InternalError not silent pass" begin
        base = AgentRuleLint.resolve_policy(ROOT)
        policy = AgentRuleLint.PolicyBundle(
            base.agentrulelint_version,
            base.exit_severity,
            base.exit_severity_source,
            base.presets,
            Dict{String, AgentRuleLint.RuleSpec}(),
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
            base.run_log,
            base.files_exclude_regexes,
        )
        err = @test_throws AgentRuleLint.InternalError AgentRuleLint.enforce_protected_paths(
            ROOT,
            "HEAD^1",
            policy,
        )
        @test occursin("missing from policy", sprint(showerror, err.value))
    end

    @testset "CLI --diff uses policy at diff base ref" begin
        dir = abspath(mktempdir())
        try
            init_git_repo!(dir)
            init_jetls_diff!(dir)
            cd(dir) do
                res = AgentRuleLint.check(dir; diff_base = "HEAD^1")
                @test res.config_source.kind == AgentRuleLint.ConfigSourceKind.GIT_REF
                @test res.config_source.ref == "HEAD^1"
                @test length(pp_hits(res)) == 1
                @test AgentRuleLint.cli_main(["check", "--diff", "HEAD^1"]) == 1
            end
        finally
            rm(dir, recursive = true, force = true)
        end
    end

    @testset "CLI --config-from overrides diff-base policy ref" begin
        dir = abspath(mktempdir())
        try
            init_git_repo!(dir)
            strict = ver_cfg(
                """
                [[project_rules]]
                id = \"audit-lit\"
                level = \"deny\"
                paths = [\"t.jl\"]
                forbid_literals = [\"AUDIT_FORBID\"]
                """,
            )
            relaxed = ver_cfg(
                """
                [[project_rules]]
                id = \"audit-lit\"
                level = \"allow\"
                paths = [\"t.jl\"]
                forbid_literals = [\"AUDIT_FORBID\"]
                """,
            )
            write(joinpath(dir, ".AgentRuleLint.jl.toml"), strict)
            write(joinpath(dir, "t.jl"), "x = 1\n")
            git_commit_all!(dir, "strict")
            write(joinpath(dir, ".AgentRuleLint.jl.toml"), relaxed)
            git_commit_all!(dir, "relaxed config only")
            write(joinpath(dir, "t.jl"), "x = \"AUDIT_FORBID\"\n")
            git_commit_all!(dir, "bad literal")
            cd(dir) do
                default_res = AgentRuleLint.check(dir; diff_base = "HEAD^1")
                @test default_res.config_source.ref == "HEAD^1"
                lit_rel_deny = filter(
                    d -> d.rule_id == "project/audit-lit" && d.level == AgentRuleLint.Level.DENY && !d.suppressed,
                    default_res.violations,
                )
                lit_rel_warn = filter(
                    d -> d.rule_id == "project/audit-lit" && d.level == AgentRuleLint.Level.WARN && !d.suppressed,
                    default_res.violations,
                )
                @test isempty(lit_rel_deny)
                @test length(lit_rel_warn) == 1
                @test default_res.exit_code == 1
                strict_res = AgentRuleLint.check(dir; diff_base = "HEAD^1", config_from = "HEAD~2")
                @test strict_res.config_source.ref == "HEAD~2"
                lit_strict = filter(
                    d -> d.rule_id == "project/audit-lit" && d.level == AgentRuleLint.Level.DENY && !d.suppressed,
                    strict_res.violations,
                )
                @test length(lit_strict) == 1
                @test strict_res.exit_code == 1
                @test AgentRuleLint.cli_main(["check", "--diff", "HEAD^1", "--config-from", "HEAD~2"]) == 1
                head_res = AgentRuleLint.check(dir; diff_base = "HEAD^1", config_from = "HEAD")
                @test head_res.config_source.ref == "HEAD"
                @test isempty(
                    filter(
                        d -> d.rule_id == "project/audit-lit" && d.level == AgentRuleLint.Level.DENY && !d.suppressed,
                        head_res.violations,
                    ),
                )
                @test head_res.exit_code == 1
                @test AgentRuleLint.cli_main(["check", "--diff", "HEAD^1", "--config-from", "HEAD"]) == 1
            end
        finally
            rm(dir, recursive = true, force = true)
        end
    end

    @testset "CLI --config-from HEAD with forbid integrity weaken: ConfigError exit 2" begin
        dir = abspath(mktempdir())
        try
            init_git_repo!(dir)
            write(joinpath(dir, ".AgentRuleLint.jl.toml"), ver_cfg("[rules.protected-paths]\nlevel = \"forbid\"\n"))
            git_commit_all!(dir, "base")
            write(
                joinpath(dir, ".AgentRuleLint.jl.toml"),
                ver_cfg("[rules.protected-paths]\nlevel = \"allow\"\n"),
            )
            git_commit_all!(dir, "head weaken")
            cd(dir) do
                err = @test_throws AgentRuleLint.ConfigError AgentRuleLint.check(
                    dir;
                    diff_base = "HEAD^1",
                    config_from = "HEAD",
                )
                @test occursin("must be forbid", sprint(showerror, err.value))
                @test AgentRuleLint.cli_main(
                    ["check", "--diff", "HEAD^1", "--config-from", "HEAD"],
                ) == 2
            end
        finally
            rm(dir, recursive = true, force = true)
        end
    end

    @testset "CLI --config alternate file: valid policy; jetls diff still forbidden" begin
        dir = abspath(mktempdir())
        try
            init_git_repo!(dir)
            alt = joinpath(dir, "audit-policy.toml")
            write(alt, ver_cfg("exit_severity = \"warn\"\n[rules.protected-paths]\nlevel = \"forbid\"\n"))
            init_jetls_diff!(dir)
            res = AgentRuleLint.check(dir; diff_base = "HEAD^1", config_path = alt)
            @test res.config_source.kind == AgentRuleLint.ConfigSourceKind.PATH
            @test res.config_source.path == "audit-policy.toml"
            @test length(pp_hits(res)) == 1
            @test res.exit_code == 1
            cd(dir) do
                @test AgentRuleLint.cli_main(["check", "--config", "audit-policy.toml", "--diff", "HEAD^1"]) == 1
            end
        finally
            rm(dir, recursive = true, force = true)
        end
    end

    @testset "CLI --config alternate file with integrity level allow: exit 2" begin
        dir = abspath(mktempdir())
        try
            init_git_repo!(dir)
            alt = joinpath(dir, "bad-policy.toml")
            write(alt, ver_cfg("[rules.protected-paths]\nlevel = \"allow\"\n"))
            write(joinpath(dir, ".JETLSConfig.toml"), "1\n")
            git_commit_all!(dir, "base")
            write(joinpath(dir, ".JETLSConfig.toml"), "2\n")
            git_commit_all!(dir, "change")
            cd(dir) do
                @test AgentRuleLint.cli_main(["check", "--config", "bad-policy.toml", "--diff", "HEAD^1"]) == 2
            end
        finally
            rm(dir, recursive = true, force = true)
        end
    end

    @testset "exit_severity warn does not clear forbid integrity findings" begin
        dir = abspath(mktempdir())
        try
            init_git_repo!(dir)
            init_jetls_diff!(dir)
            for th in ("warn", "deny", "forbid")
                res = AgentRuleLint.check(dir; diff_base = "HEAD^1", exit_severity = Symbol(th))
                @test length(pp_hits(res)) == 1
                @test res.exit_code == 1
                cd(dir) do
                    @test AgentRuleLint.cli_main(
                        ["check", "--diff", "HEAD^1", "--exit-severity", th],
                    ) == 1
                end
            end
        finally
            rm(dir, recursive = true, force = true)
        end
    end

    @testset "config exit_severity warn with protected-paths diff still exit 1" begin
        dir = abspath(mktempdir())
        try
            init_git_repo!(dir)
            init_jetls_diff!(
                dir;
                cfg = ver_cfg("exit_severity = \"warn\"\n[rules.protected-paths]\nlevel = \"forbid\"\n"),
            )
            res = AgentRuleLint.check(dir; diff_base = "HEAD^1")
            @test res.exit_severity == AgentRuleLint.Level.WARN
            @test length(pp_hits(res)) == 1
            @test res.exit_code == 1
        finally
            rm(dir, recursive = true, force = true)
        end
    end

    @testset "ceiling-ratchet forbid hit fails under exit_severity warn" begin
        dir = abspath(mktempdir())
        try
            init_git_repo!(dir)
            write(
                joinpath(dir, ".AgentRuleLint.jl.toml"),
                ver_cfg(
                    """
                    [rules.ceiling-ratchet]
                    level = \"forbid\"

                    [[project_rules]]
                    id = \"ratchet-lit\"
                    level = \"deny\"
                    paths = [\"hit.jl\"]
                    forbid_literals = [\"CEILING_TOKEN\"]
                    """,
                ),
            )
            mkpath(joinpath(dir, ".agentrulelint"))
            write(
                joinpath(dir, ".agentrulelint", "ceilings.toml"),
                """
                [violations.\"project/ratchet-lit\"]
                \"hit.jl\" = 0
                """,
            )
            write(joinpath(dir, "hit.jl"), "x = \"CEILING_TOKEN\"\n")
            git_commit_all!(dir, "base")
            write(
                joinpath(dir, ".agentrulelint", "ceilings.toml"),
                """
                [violations.\"project/ratchet-lit\"]
                \"hit.jl\" = 5
                """,
            )
            git_commit_all!(dir, "raise")
            cd(dir) do
                res = AgentRuleLint.check(dir; diff_base = "HEAD^1", exit_severity = :warn)
                cr = filter(
                    d -> d.rule_id == _AUDIT_CR && occursin("ceiling raised", d.message),
                    integrity_hits(res, _AUDIT_CR),
                )
                @test length(cr) == 1
                @test first(cr).path == ".agentrulelint/ceilings.toml"
                @test res.exit_code == 1
            end
        finally
            rm(dir, recursive = true, force = true)
        end
    end

    @testset "scope-paths forbid hit fails under exit_severity warn" begin
        dir = abspath(mktempdir())
        try
            init_git_repo!(dir)
            write(joinpath(dir, ".AgentRuleLint.jl.toml"), ver_cfg())
            write(joinpath(dir, "secret.txt"), "a\n")
            git_commit_all!(dir, "base")
            write(joinpath(dir, "secret.txt"), "b\n")
            git_commit_all!(dir, "change")
            allow = AgentRuleLint.compile_allow_path_globs(["src/**"])
            cd(dir) do
                res = AgentRuleLint.check(
                    dir;
                    diff_base = "HEAD^1",
                    allow_paths = allow,
                    exit_severity = :warn,
                )
                sp = integrity_hits(res, _AUDIT_SP)
                @test length(sp) == 1
                @test first(sp).path == "secret.txt"
                @test occursin("outside --allow-paths scope", first(sp).message)
                @test res.exit_code == 1
                @test AgentRuleLint.cli_main(
                    ["check", "--diff", "HEAD^1", "--allow-paths", "src/**", "--exit-severity", "warn"],
                ) == 1
            end
        finally
            rm(dir, recursive = true, force = true)
        end
    end
end
