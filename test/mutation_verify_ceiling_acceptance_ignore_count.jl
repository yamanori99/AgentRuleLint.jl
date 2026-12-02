using AgentRuleLint

include(joinpath(@__DIR__, "git_test_helpers.jl"))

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
        write(joinpath(dir, ".AgentRuleLint.jl.toml"), _minimal_cfg())
        write(joinpath(dir, "hit.jl"), "x = \"CEILING_TOKEN\"\ny = \"CEILING_TOKEN\"\n")
        mkpath(joinpath(dir, ".agentrulelint"))
        write(
            joinpath(dir, ".agentrulelint", "ceilings.toml"),
            """
            [violations."project/ratchet-lit"]
            "hit.jl" = 1
            """,
        )
        prepare_plain_check_root!(dir)
        res = AgentRuleLint.check(dir)
        accepted = count(
            d -> d.disposition == AgentRuleLint.FindingDisposition.ACCEPTED_BY_CEILING,
            res.violations,
        )
        exit(accepted > 1 ? 42 : 0)
    finally
        rm(dir, recursive = true, force = true)
    end
end
