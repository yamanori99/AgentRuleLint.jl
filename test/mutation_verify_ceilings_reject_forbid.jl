using AgentRuleLint

const _DETECT = 42

include(joinpath(@__DIR__, "git_test_helpers.jl"))

dir = abspath(mktempdir())
try
    ver = agentrulelint_version_pin()
    write(
        joinpath(dir, ".AgentRuleLint.jl.toml"),
        """
        agentrulelint_version = \"$(ver)\"

        [rules.ceiling-ratchet]
        level = \"forbid\"
        """,
    )
    write(joinpath(dir, "a.jl"), "1\n")
    mkpath(joinpath(dir, ".agentrulelint"))
    write(
        joinpath(dir, ".agentrulelint", "ceilings.toml"),
        """
        [violations.\"expect-audit\"]
        \"a.jl\" = 0
        """,
    )
    policy = AgentRuleLint.resolve_policy(dir)
    err = nothing
    try
        AgentRuleLint.load_ceilings(dir, policy)
    catch e
        e isa InterruptException && rethrow()
        if e isa AgentRuleLint.ConfigError
            err = e
        else
            rethrow()
        end
    end
    err isa AgentRuleLint.ConfigError || exit(_DETECT)
    msg = err.msg
    occursin("expect-audit", msg) &&
        occursin("forbid findings cannot be accepted by ceilings", msg) ||
        exit(_DETECT)
    exit(0)
finally
    rm(dir, recursive = true, force = true)
end
