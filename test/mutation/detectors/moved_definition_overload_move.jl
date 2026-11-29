# Exit 0 when Int overload move is reported; 2 when it is missed.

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

                [rules.moved-definition]
                level = \"deny\"
                """,
            )
            mkpath(joinpath(dir, "src"))
            write(
                joinpath(dir, "src", "a.jl"),
                """
                function foo(x::String)
                    return x
                end
                function foo(x::Int)
                    return x
                end
                """,
            )
            write(joinpath(dir, "src", "b.jl"), "# placeholder\n")
            run_git_cmd(dir, "add", "-A"; cwd = dir)
            run_git_cmd(dir, "-c", "commit.gpgsign=false", "commit", "-q", "-m", "base"; cwd = dir)
            write(
                joinpath(dir, "src", "a.jl"),
                """
                function foo(x::String)
                    return x
                end
                """,
            )
            write(
                joinpath(dir, "src", "b.jl"),
                """
                function foo(x::Int)
                    return x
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
end

exit(main())
