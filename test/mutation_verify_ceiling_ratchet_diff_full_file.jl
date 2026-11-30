using AgentRuleLint

include(joinpath(@__DIR__, "git_test_helpers.jl"))

two = "x = \"CEILING_TOKEN\"\ny = \"CEILING_TOKEN\"\n"
three = "x = \"CEILING_TOKEN\"\ny = \"CEILING_TOKEN\"\nz = \"CEILING_TOKEN\"\n"

function _minimal_cfg()
    ver = agentrulelint_version_pin()
    return """
    agentrulelint_version = \"$(ver)\"

    [rules.ceiling-ratchet]
    level = \"forbid\"

    [[project_rules]]
    id = \"ratchet-lit\"
    level = \"deny\"
    paths = [\"hit.jl\"]
    forbid_literals = [\"CEILING_TOKEN\"]
    intent = \"\"
    do_not = \"\"
    """
end

AgentRuleLint.git_run_scope() do
    dir = abspath(mktempdir())
    try
        init_git_repo!(dir)
        write(joinpath(dir, ".AgentRuleLint.jl.toml"), _minimal_cfg())
        write(joinpath(dir, "hit.jl"), two)
        mkpath(joinpath(dir, ".agentrulelint"))
        write(
            joinpath(dir, ".agentrulelint", "ceilings.toml"),
            """
            [violations."project/ratchet-lit"]
            "hit.jl" = 2
            """,
        )
        git_commit_all!(dir, "base")
        write(joinpath(dir, "hit.jl"), three)
        git_commit_all!(dir, "three")
        res = AgentRuleLint.check(dir; diff_base = "HEAD^1")
        bad = any(
            d ->
                d.rule_id == "ceiling-ratchet" &&
                    occursin("violation count decreased", d.message) &&
                    occursin("actual=1", d.message),
            res.violations,
        )
        exit(bad ? 42 : 0)
    finally
        rm(dir, recursive = true, force = true)
    end
end