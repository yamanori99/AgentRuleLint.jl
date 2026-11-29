using AgentRuleLint
include(joinpath(@__DIR__, "..", "..", "git_test_helpers.jl"))

const _DETECT = 42

function main()
    return AgentRuleLint.git_run_scope() do
        return _agent_instructions_preset_detector_body()
    end
end

function _agent_instructions_preset_detector_body()
    dir = mktempdir()
    return try
        init_git_repo!(dir)
        ver = agentrulelint_version_pin()
        write(
            joinpath(dir, ".AgentRuleLint.jl.toml"),
            """
            agentrulelint_version = \"$(ver)\"

            presets = [\"agent-instructions\"]

            [rules.protected-paths]
            level = \"forbid\"
            """,
        )
        write(joinpath(dir, "AGENTS.md"), "# v1\n")
        git_commit_all!(dir, "base")
        write(joinpath(dir, "AGENTS.md"), "# v2\n")
        git_commit_all!(dir, "change")
        protected = try
            res = AgentRuleLint.check(dir; diff_base = "HEAD^1")
            any(d -> d.rule_id == "protected-paths" && d.path == "AGENTS.md", res.violations)
        catch err
            err isa AgentRuleLint.GitError && return _DETECT
            rethrow()
        end
        exit(protected ? 0 : _DETECT)
    finally
        rm(dir, recursive = true, force = true)
    end
end

exit(main())
