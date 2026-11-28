# Exit 0 when preset-only config reports a cross-file move; 2 when inactive.

using AgentRuleLint

const run_git_cmd = AgentRuleLint.run_git_cmd

function main()
    return AgentRuleLint.git_run_scope() do
        dir = mktempdir()
        return try
            run_git_cmd(dir, "init", "-q", "-b", "main"; cwd = dir)
            run_git_cmd(dir, "config", "user.email", "mut@test"; cwd = dir)
            run_git_cmd(dir, "config", "user.name", "mut"; cwd = dir)
            v = AgentRuleLint.AGENTRULELINT_VERSION
            ver = "$(v.major).$(v.minor)"
            write(
                joinpath(dir, ".AgentRuleLint.jl.toml"),
                """
                agentrulelint_version = \"$(ver)\"
                presets = [\"moved-definition\"]
                """,
            )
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
            run_git_cmd(dir, "add", "-A"; cwd = dir)
            run_git_cmd(dir, "-c", "commit.gpgsign=false", "commit", "-q", "-m", "base"; cwd = dir)
            write(joinpath(dir, "src", "from.jl"), "# rm\n")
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
            exit(isempty(hits) ? 2 : 0)
        finally
            rm(dir, recursive = true, force = true)
        end
    end
end

exit(main())
