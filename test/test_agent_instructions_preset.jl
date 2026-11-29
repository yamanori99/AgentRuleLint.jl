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

    PRESET_PATHS = [
        "AGENTS.md",
        "CLAUDE.md",
        "GEMINI.md",
        ".github/copilot-instructions.md",
        ".agents/skills/x/SKILL.md",
        ".claude/settings.json",
        ".cursor/rules/foo.md",
        ".cursorrules",
    ]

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

    @testset "with preset: each path modify, delete, rename" begin
        for relpath in PRESET_PATHS
            for op in ("modify", "delete", "rename")
                @testset "$relpath $op" begin
                    dir = abspath(mktempdir())
                    try
                        init_git_repo!(dir)
                        write(joinpath(dir, ".AgentRuleLint.jl.toml"), base_cfg(; presets = true))
                        ensure_parent!(dir, relpath)
                        write(joinpath(dir, relpath), "# v1\n")
                        git_commit_all!(dir, "base")
                        apply_diff_op!(dir, relpath, op)
                        git_commit_all!(dir, "change")
                        cd(dir) do
                            res = AgentRuleLint.check(dir; diff_base = "HEAD^1")
                            hits = protected_hits(res)
                            @test !isempty(hits)
                            @test any(
                                h -> occursin(AgentRuleLint.AGENT_INSTRUCTIONS_PRESET_REASON, h.message),
                                hits,
                            )
                        end
                    finally
                        rm(dir, recursive = true, force = true)
                    end
                end
            end
        end
    end

    @testset "without preset: agent instruction paths not protected" begin
        for relpath in PRESET_PATHS[1:3]
            dir = abspath(mktempdir())
            try
                init_git_repo!(dir)
                write(joinpath(dir, ".AgentRuleLint.jl.toml"), base_cfg(; presets = false))
                ensure_parent!(dir, relpath)
                write(joinpath(dir, relpath), "# v1\n")
                git_commit_all!(dir, "base")
                write(joinpath(dir, relpath), "# v2\n")
                git_commit_all!(dir, "change")
                cd(dir) do
                    res = AgentRuleLint.check(dir; diff_base = "HEAD^1")
                    hits = filter(h -> h.path == relpath, protected_hits(res))
                    @test isempty(hits)
                end
            finally
                rm(dir, recursive = true, force = true)
            end
        end
    end

    @testset "configured glob duplicates preset path: one finding" begin
        dir = abspath(mktempdir())
        try
            init_git_repo!(dir)
            extra = """
            paths = [
              { glob = \"AGENTS.md\", reason = \"Explicit review required.\" },
            ]
            """
            write(joinpath(dir, ".AgentRuleLint.jl.toml"), base_cfg(extra; presets = true))
            write(joinpath(dir, "AGENTS.md"), "# v1\n")
            git_commit_all!(dir, "base")
            write(joinpath(dir, "AGENTS.md"), "# v2\n")
            git_commit_all!(dir, "change")
            cd(dir) do
                res = AgentRuleLint.check(dir; diff_base = "HEAD^1")
                hits = filter(h -> h.path == "AGENTS.md", protected_hits(res))
                @test length(hits) == 1
                @test occursin("Explicit review required.", first(hits).message)
            end
        finally
            rm(dir, recursive = true, force = true)
        end
    end

    @testset "init template includes preset" begin
        body = AgentRuleLint.render_init_config()
        @test occursin("presets = [\"agent-instructions\"]", body)
        @test occursin("agent instruction", body)
    end

    @testset "unknown preset name still rejected" begin
        msg = try
            raw = AgentRuleLint.load_toml_string(
                """
                agentrulelint_version = \"$(pkg_ver())\"
                presets = [\"not-a-preset\"]
                """,
                "fixture",
            )
            AgentRuleLint.policy_from_dict(raw, joinpath(ROOT, ".AgentRuleLint.jl.toml"))
            ""
        catch err
            err isa AgentRuleLint.ConfigError ? err.msg : rethrow()
        end
        @test msg == "unknown preset 'not-a-preset' in presets"
    end
end
