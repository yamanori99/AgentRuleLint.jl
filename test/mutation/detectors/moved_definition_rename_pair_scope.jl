# Exit contract: 0 = detector alive, 2 = disabled.

using AgentRuleLint

const run_git_cmd = AgentRuleLint.run_git_cmd

function _pad_src(core::String)
    pad = join(["function _mut_pad_$i(x::Int)\n    return x + $i\nend" for i in 1:5], "\n\n")
    return pad * "\n\n" * core
end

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
                _pad_src(
                    """
                    @testset "box_a" begin
                        function twin_fn(x)
                            return x
                        end
                    end
                    """,
                ),
            )
            run_git_cmd(dir, "add", "-A"; cwd = dir)
            run_git_cmd(dir, "-c", "commit.gpgsign=false", "commit", "-q", "-m", "base"; cwd = dir)
            run_git_cmd(dir, "mv", "src/a.jl", "src/b.jl"; cwd = dir)
            b_txt = read(joinpath(dir, "src", "b.jl"), String)
            write(
                joinpath(dir, "src", "b.jl"),
                b_txt *
                    """

                    @testset "box_b" begin
                        function twin_fn(y)
                            return y
                        end
                    end
                    """,
            )
            run_git_cmd(dir, "add", "-A"; cwd = dir)
            run_git_cmd(dir, "-c", "commit.gpgsign=false", "commit", "-q", "-m", "head"; cwd = dir)
            events = AgentRuleLint.git_diff_path_events(dir, "HEAD^1")
            any(ev -> ev.status == 'R' && ev.old_path == "src/a.jl", events) || exit(2)
            res = AgentRuleLint.check(dir; diff_base = "HEAD^1")
            hits = filter(d -> d.rule_id == "moved-definition", res.violations)
            twin = filter(d -> occursin("twin_fn", d.message), hits)
            alive = length(twin) == 1
            exit(alive ? 0 : 2)
        finally
            rm(dir, recursive = true, force = true)
        end
    end
end

exit(main())
