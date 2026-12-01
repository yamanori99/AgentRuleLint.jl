using AgentRuleLint

const _DETECT = 42

include(joinpath(@__DIR__, "git_test_helpers.jl"))

function minimal_cfg()
    return """
    agentrulelint_version = \"$(agentrulelint_version_pin())\"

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

dir = abspath(mktempdir())
try
    init_git_repo!(dir)
    write(joinpath(dir, ".AgentRuleLint.jl.toml"), minimal_cfg())
    write(joinpath(dir, "hit.jl"), "x = \"CEILING_TOKEN\"\n")
    write(joinpath(dir, ".agentrulelint"), "not a directory\n")
    git_commit_all!(dir, "c")
    code = cd(dir) do
        AgentRuleLint.cli_main(["ratchet", "--write"])
    end
    code == 0 ? exit(_DETECT) : exit(0)
finally
    rm(dir, recursive = true, force = true)
end
