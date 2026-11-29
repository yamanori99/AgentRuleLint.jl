# Exit contract: 0 = detector alive, 2 = disabled.

using AgentRuleLint

const run_git_cmd = AgentRuleLint.run_git_cmd

function main()
    return AgentRuleLint.git_run_scope() do
        return _moved_definition_detector_body()
    end
end

function _moved_definition_detector_body()
    dir = mktempdir()
    return try
        run_git_cmd(dir, "init", "-q", "-b", "main"; cwd = dir)
        run_git_cmd(dir, "config", "user.email", "mut@test"; cwd = dir)
        run_git_cmd(dir, "config", "user.name", "mut"; cwd = dir)
        v = AgentRuleLint.AGENTRULELINT_VERSION
        ver = "$(v.major).$(v.minor)"
        mkpath(joinpath(dir, "src"))
        write(
            joinpath(dir, "src", "from.jl"),
            """
            function moved_src(x)
                return x + 1
            end
            """,
        )
        mkpath(joinpath(dir, "dst"))
        write(joinpath(dir, "dst", "to.jl"), "1\n")
        write(
            joinpath(dir, ".AgentRuleLint.jl.toml"),
            """
            agentrulelint_version = \"$(ver)\"
            presets = [\"moved-definition\"]

            [rules.moved-definition]
            level = \"deny\"
            """,
        )
        run_git_cmd(dir, "add", "-A"; cwd = dir)
        run_git_cmd(dir, "-c", "commit.gpgsign=false", "commit", "-q", "-m", "base"; cwd = dir)
        write(joinpath(dir, "src", "from.jl"), "# removed\n")
        write(
            joinpath(dir, "dst", "to.jl"),
            """
            function moved_dst(y)
                return y + 1
            end
            """,
        )
        run_git_cmd(dir, "add", "-A"; cwd = dir)
        run_git_cmd(dir, "-c", "commit.gpgsign=false", "commit", "-q", "-m", "head"; cwd = dir)
        res = AgentRuleLint.check(dir; diff_base = "HEAD^1")
        hits = filter(d -> d.rule_id == "moved-definition", res.violations)
        alive = !isempty(hits)
        exit(alive ? 0 : 2)
    finally
        rm(dir, recursive = true, force = true)
    end
end

exit(main())
