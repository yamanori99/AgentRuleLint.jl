using AgentRuleLint

include(joinpath(@__DIR__, "git_test_helpers.jl"))

function _minimal_cfg()
    ver = agentrulelint_version_pin()
    return """
    agentrulelint_version = \"$(ver)\"

    [rules.ceiling-ratchet]
    level = \"forbid\"

    [[project_rules]]
    id = \"deny-lit\"
    level = \"deny\"
    paths = [\"hit.jl\"]
    forbid_literals = [\"DENY_TOKEN\"]
    intent = \"\"
    do_not = \"\"

    [[project_rules]]
    id = \"forbid-lit\"
    level = \"forbid\"
    paths = [\"hit.jl\"]
    forbid_literals = [\"FORBID_TOKEN\"]
    intent = \"\"
    do_not = \"\"
    """
end

AgentRuleLint.git_run_scope() do
    dir = abspath(mktempdir())
    try
        write(joinpath(dir, ".AgentRuleLint.jl.toml"), _minimal_cfg())
        write(joinpath(dir, "hit.jl"), "x = \"DENY_TOKEN\"\ny = \"FORBID_TOKEN\"\n")
        mkpath(joinpath(dir, ".agentrulelint"))
        write(
            joinpath(dir, ".agentrulelint", "ceilings.toml"),
            """
            [violations."project/deny-lit"]
            "hit.jl" = 1
            """,
        )
        prepare_plain_check_root!(dir)
        res = AgentRuleLint.check(dir)
        accepted_forbid = any(
            d ->
            d.rule_id == "project/forbid-lit" &&
                d.disposition == AgentRuleLint.FindingDisposition.ACCEPTED_BY_CEILING,
            res.violations,
        )
        exit(accepted_forbid ? 42 : 0)
    finally
        rm(dir, recursive = true, force = true)
    end
end