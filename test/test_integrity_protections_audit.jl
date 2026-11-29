# Item 4 (#63): audit whether PR-writable config can disable integrity protections.
# Detailed cases also live in test_config_cli_fail_closed.jl, test_protected_paths.jl,
# test_diff_policy_from_base.jl, test_config_rename_fail_closed.jl, and test_scope_paths.jl.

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

    @testset "omit integrity rule tables: inject at forbid, protections stay active" begin
        dir = abspath(mktempdir())
        try
            init_git_repo!(dir)
            write(joinpath(dir, ".AgentRuleLint.jl.toml"), ver_cfg())
            write(joinpath(dir, ".JETLSConfig.toml"), "a = 1\n")
            git_commit_all!(dir, "base")
            write(joinpath(dir, ".JETLSConfig.toml"), "a = 2\n")
            git_commit_all!(dir, "jetls")
            pol = AgentRuleLint.load_policy(dir)
            for rid in (_AUDIT_PP, _AUDIT_CR, _AUDIT_SP)
                spec = get(pol.rules, rid, nothing)
                @test spec !== nothing
                @test spec.level == AgentRuleLint.Level.FORBID
            end
            res = AgentRuleLint.check(dir; diff_base = "HEAD^1")
            @test !isempty(pp_hits(res))
            @test res.exit_code != 0
        finally
            rm(dir, recursive = true, force = true)
        end
    end

    @testset "empty paths list: user globs absent, auto-protected paths still fire" begin
        dir = abspath(mktempdir())
        try
            init_git_repo!(dir)
            write(
                joinpath(dir, ".AgentRuleLint.jl.toml"),
                ver_cfg(
                    """
                    [rules.protected-paths]
                    level = \"forbid\"
                    paths = []
                    """,
                ),
            )
            write(joinpath(dir, ".JETLSConfig.toml"), "1\n")
            git_commit_all!(dir, "base")
            write(joinpath(dir, ".JETLSConfig.toml"), "2\n")
            git_commit_all!(dir, "change")
            res = AgentRuleLint.check(dir; diff_base = "HEAD^1")
            @test any(h -> h.path == ".JETLSConfig.toml", pp_hits(res))
            @test res.exit_code != 0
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
                    default_format = \"json\"

                    [rules.protected-paths]
                    level = \"forbid\"
                    [[rules.protected-paths.paths]]
                    glob = \"no-such-tree/**\"
                    reason = \"never matches\"
                    """,
                ),
            )
            git_commit_all!(dir, "config format change")
            res = AgentRuleLint.check(dir; diff_base = "HEAD^1")
            @test any(h -> h.path == AgentRuleLint.CONFIG_FILENAME, pp_hits(res))
            @test res.exit_code != 0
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
            @test !any(h -> h.path == "guard/x.jl", pp_hits(res))
            @test any(h -> h.path == ".JETLSConfig.toml", pp_hits(res))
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
            @test any(h -> h.path == AgentRuleLint.CONFIG_FILENAME, pp_hits(res))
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
            @test res.config_source.ref == "HEAD^1"
            @test any(h -> h.path == AgentRuleLint.CONFIG_FILENAME, pp_hits(res))
            @test any(h -> h.path == ".JETLSConfig.toml", pp_hits(res))
            @test_throws AgentRuleLint.ConfigError AgentRuleLint.check(
                dir;
                diff_base = "HEAD^1",
                worktree_config = true,
            )
        finally
            rm(dir, recursive = true, force = true)
        end
    end

    @testset "level allow in config: ConfigError exit 2 (see test_config_cli_fail_closed)" begin
        root = mktempdir()
        try
            write(
                joinpath(root, ".AgentRuleLint.jl.toml"),
                ver_cfg("[rules.$_AUDIT_CR]\nlevel = \"allow\"\n"),
            )
            err = @test_throws AgentRuleLint.ConfigError AgentRuleLint.check(root)
            @test occursin("must be forbid", sprint(showerror, err.value))
            @test AgentRuleLint.exit_code_for_error(err.value) == 2
        finally
            rm(root, recursive = true, force = true)
        end
    end

    @testset "worktree-config cannot pair with config-from (exit 2)" begin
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
            @test !isempty(hits)
            @test all(!h.suppressed for h in hits)
            @test all(h.expect_status == AgentRuleLint.ExpectStatus.NONE for h in hits)
        finally
            rm(dir, recursive = true, force = true)
        end
    end

    @testset "missing protected-paths in policy: InternalError not silent pass" begin
        base = AgentRuleLint.resolve_policy(ROOT)
        policy = AgentRuleLint.PolicyBundle(
            base.agentrulelint_version,
            base.default_format,
            base.exit_severity,
            base.exit_severity_source,
            base.max_hits_per_rule,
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
        )
        @test_throws AgentRuleLint.InternalError AgentRuleLint.enforce_protected_paths(ROOT, "HEAD^1", policy)
    end
end
