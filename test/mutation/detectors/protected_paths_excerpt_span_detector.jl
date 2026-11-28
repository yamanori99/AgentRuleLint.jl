# Exit contract: 0 = detector alive, 2 = disabled (do not use 1; harness treats 1 as crash).

using AgentRuleLint
include(joinpath(@__DIR__, "..", "..", "git_test_helpers.jl"))

const run_git_cmd = AgentRuleLint.run_git_cmd

function main()
    return AgentRuleLint.git_run_scope() do
        return _protected_paths_excerpt_span_detector_body()
    end
end

function _protected_paths_excerpt_span_detector_body()
    dir = mktempdir()
    return try
        run_git_cmd(dir, "init", "-q", "-b", "main"; cwd = dir)
        run_git_cmd(dir, "config", "user.email", "mut@test"; cwd = dir)
        run_git_cmd(dir, "config", "user.name", "mut"; cwd = dir)
        ver = agentrulelint_version_pin()
        write(
            joinpath(dir, ".AgentRuleLint.jl.toml"),
            """
            agentrulelint_version = \"$(ver)\"

            [rules.protected-paths]
            level = \"forbid\"
            """,
        )
        write(joinpath(dir, ".JETLSConfig.toml"), "a = 1\nb = 2\nc = 3\n")
        run_git_cmd(dir, "add", "-A"; cwd = dir)
        run_git_cmd(dir, "-c", "commit.gpgsign=false", "commit", "-q", "-m", "base"; cwd = dir)
        write(joinpath(dir, ".JETLSConfig.toml"), "a = 1\nx = 9\nc = 3\n")
        run_git_cmd(dir, "add", "-A"; cwd = dir)
        run_git_cmd(dir, "-c", "commit.gpgsign=false", "commit", "-q", "-m", "mid"; cwd = dir)
        res = AgentRuleLint.check(dir; diff_base = "HEAD^1")
        hits = filter(d -> d.rule_id == "protected-paths", res.violations)
        alive =
            length(hits) == 1 &&
                first(hits).span.start_line == 2 &&
                occursin("changed lines", first(hits).message)
        exit(alive ? 0 : 2)
    finally
        rm(dir, recursive = true, force = true)
    end
end

exit(main())