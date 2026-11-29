# Exit contract: 0 = detector alive, 2 = disabled.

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
            mkpath(joinpath(dir, "lib"))
            write(
                joinpath(dir, "src", "a.jl"),
                """
                function anchor_fn(x)
                    return x
                end
                """,
            )
            write(
                joinpath(dir, "lib", "donor.jl"),
                """
                function donor_fn(p)
                    return p + 3
                end
                """,
            )
            run_git_cmd(dir, "add", "-A"; cwd = dir)
            run_git_cmd(dir, "-c", "commit.gpgsign=false", "commit", "-q", "-m", "base"; cwd = dir)
            run_git_cmd(dir, "mv", "src/a.jl", "src/b.jl"; cwd = dir)
            run_git_cmd(dir, "add", "-A"; cwd = dir)
            run_git_cmd(dir, "-c", "commit.gpgsign=false", "commit", "-q", "-m", "rename"; cwd = dir)
            write(joinpath(dir, "lib", "donor.jl"), "# gone\n")
            b_txt = read(joinpath(dir, "src", "b.jl"), String)
            write(
                joinpath(dir, "src", "b.jl"),
                b_txt *
                """

                function grafted_fn(p)
                    return p + 3
                end
                """,
            )
            run_git_cmd(dir, "add", "-A"; cwd = dir)
            run_git_cmd(dir, "-c", "commit.gpgsign=false", "commit", "-q", "-m", "head"; cwd = dir)
            res = AgentRuleLint.check(dir; diff_base = "HEAD^1")
            hits = filter(d -> d.rule_id == "moved-definition", res.violations)
            alive = any(
                d -> occursin("donor_fn", d.message) && occursin("grafted_fn", d.message),
                hits,
            )
            exit(alive ? 0 : 2)
        finally
            rm(dir, recursive = true, force = true)
        end
    end
end

exit(main())