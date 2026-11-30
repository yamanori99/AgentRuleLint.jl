RULE = "protected-paths"

@testset "agent-instructions preset" begin
    function pkg_ver()
        return agentrulelint_version_pin()
    end

    function base_cfg(extra = ""; presets = false)
        preset_line = presets ? "presets = [\"agent-instructions\"]\n\n" : ""
        return """
        agentrulelint_version = \"$(pkg_ver())\"

        $preset_line
        [rules.protected-paths]
        level = \"forbid\"
        $extra
        """
    end

    function protected_hits(res)
        return filter(
            d ->
            d.rule_id == RULE && !d.suppressed &&
                d.expect_status != AgentRuleLint.ExpectStatus.FULFILLED &&
                d.level != AgentRuleLint.Level.ALLOW,
            res.violations,
        )
    end

    function ensure_parent!(dir::AbstractString, relpath::AbstractString)
        parent = dirname(relpath)
        parent != "." && mkpath(joinpath(dir, parent))
        return nothing
    end

    function apply_diff_op!(dir::AbstractString, relpath::AbstractString, op::AbstractString)
        if op == "modify"
            write(joinpath(dir, relpath), "# v2\n")
        elseif op == "delete"
            rm(joinpath(dir, relpath))
        elseif op == "rename"
            newpath = relpath * ".bak"
            run_git_cmd(dir, "mv", relpath, newpath; cwd = dir)
        else
            error("unknown op $op")
        end
        return nothing
    end

    function run_diff_scenario(;
            presets::Bool,
            relpath::AbstractString,
            op::AbstractString,
            extra_cfg::AbstractString = "",
        )
        dir = abspath(mktempdir())
        try
            init_git_repo!(dir)
            write(joinpath(dir, ".AgentRuleLint.jl.toml"), base_cfg(extra_cfg; presets = presets))
            ensure_parent!(dir, relpath)
            write(joinpath(dir, relpath), "# v1\n")
            git_commit_all!(dir, "base")
            apply_diff_op!(dir, relpath, op)
            git_commit_all!(dir, "change")
            hits = String[]
            cd(dir) do
                res = AgentRuleLint.check(dir; diff_base = "HEAD^1")
                for h in protected_hits(res)
                    h.path == relpath && push!(hits, h.path)
                end
            end
            return hits
        finally
            rm(dir, recursive = true, force = true)
        end
    end

    # (label, root path, nested path, negative paths that must not match the pattern)
    PATTERN_TARGETS = [
        ("AGENTS.md", "AGENTS.md", "docs/pkg/AGENTS.md", ("NOTAGENTS.md", "agents.md.bak")),
        ("CLAUDE.md", "CLAUDE.md", "pkg/CLAUDE.md", ("prefixCLAUDE.md",)),
        ("GEMINI.md", "GEMINI.md", "sub/GEMINI.md", ("xGEMINI.md.bak",)),
        (".github/copilot-instructions.md", ".github/copilot-instructions.md", nothing, ("nested/.github/copilot-instructions.md",)),
        (".agents tree", ".agents/skills/x/SKILL.md", "lib/.agents/y.md", ("NOTAGENTS.md",)),
        (".claude tree", ".claude/settings.json", "vendor/.claude/cfg.json", ("agents.md.bak",)),
        (".cursor tree", ".cursor/rules/foo.md", "apps/.cursor/bar.md", ("foo.cursorrules.bak",)),
        (".cursorrules", ".cursorrules", "cfg/.cursorrules", (".cursorrules.bak",)),
    ]

    @testset "with preset: each pattern root and nested modify, delete, rename" begin
        for (_, root, nested, _) in PATTERN_TARGETS
            for relpath in (root, nested)
                nested === nothing && relpath !== root && continue
                for op in ("modify", "delete", "rename")
                    @testset "$relpath $op" begin
                        hits = run_diff_scenario(; presets = true, relpath = relpath, op = op)
                        @test !isempty(hits)
                    end
                end
            end
        end
    end

    @testset "with preset: name false positives not reported" begin
        for (_, _, _, negatives) in PATTERN_TARGETS
            for relpath in negatives
                @testset "$relpath" begin
                    hits = run_diff_scenario(; presets = true, relpath = relpath, op = "modify")
                    @test isempty(hits)
                end
            end
        end
    end

    @testset "with preset: copilot-instructions nested path not reported" begin
        hits = run_diff_scenario(;
            presets = true,
            relpath = "nested/.github/copilot-instructions.md",
            op = "modify",
        )
        @test isempty(hits)
    end

    @testset "without preset: root and nested not reported" begin
        for (_, root, nested, _) in PATTERN_TARGETS
            for relpath in (root, nested)
                nested === nothing && relpath !== root && continue
                @testset "$relpath modify" begin
                    hits = run_diff_scenario(; presets = false, relpath = relpath, op = "modify")
                    @test isempty(hits)
                end
            end
        end
    end

    function assert_configured_reason_over_preset!(
            relpath::AbstractString,
            config_glob::AbstractString,
            configured_reason::AbstractString,
        )
        dir = abspath(mktempdir())
        try
            init_git_repo!(dir)
            extra = """
            paths = [
              { glob = \"$config_glob\", reason = \"$configured_reason\" },
            ]
            """
            write(joinpath(dir, ".AgentRuleLint.jl.toml"), base_cfg(extra; presets = true))
            ensure_parent!(dir, relpath)
            write(joinpath(dir, relpath), "# v1\n")
            git_commit_all!(dir, "base")
            write(joinpath(dir, relpath), "# v2\n")
            git_commit_all!(dir, "change")
            cd(dir) do
                res = AgentRuleLint.check(dir; diff_base = "HEAD^1")
                hits = filter(h -> h.path == relpath, protected_hits(res))
                @test length(hits) == 1
                @test occursin(configured_reason, first(hits).message)
                @test !occursin(AgentRuleLint.AGENT_INSTRUCTIONS_PRESET_REASON, first(hits).message)
            end
        finally
            rm(dir, recursive = true, force = true)
        end
    end

    @testset "configured AGENTS.md vs preset **/AGENTS.md: one finding, configured reason" begin
        assert_configured_reason_over_preset!(
            "AGENTS.md",
            "AGENTS.md",
            "Repo-root AGENTS.md review.",
        )
    end

    @testset "configured .agents/** vs preset **/.agents/**: one finding, configured reason" begin
        assert_configured_reason_over_preset!(
            ".agents/skills/x/SKILL.md",
            ".agents/**",
            "Skills directory review.",
        )
    end

    @testset "init template includes preset" begin
        body = AgentRuleLint.render_init_config()
        @test occursin("presets = [\"agent-instructions\"]", body)
        @test occursin("agent instruction", body)
        for id in AgentRuleLint.DEFAULT_ACTIVE_BUILTIN_RULE_IDS
            @test occursin("[rules.$id]", body)
        end
    end

    @testset "unknown preset name still rejected" begin
        err = @test_throws AgentRuleLint.ConfigError AgentRuleLint.policy_from_dict(
            AgentRuleLint.load_toml_string(
                """
                agentrulelint_version = \"$(pkg_ver())\"
                presets = [\"not-a-preset\"]
                """,
                "fixture",
            ),
            joinpath(ROOT, ".AgentRuleLint.jl.toml"),
        )
        @test err.value.msg == "unknown preset 'not-a-preset' in presets"
    end
end
