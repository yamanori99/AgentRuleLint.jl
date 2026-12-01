using AgentRuleLint

const _DETECT = 42

include(joinpath(@__DIR__, "git_test_helpers.jl"))

function cfg()
    ver = agentrulelint_version_pin()
    return """
    agentrulelint_version = \"$(ver)\"

    [rules.ceiling-ratchet]
    level = \"forbid\"

    [[project_rules]]
    id = \"forbid-lit\"
    level = \"forbid\"
    paths = [\"hit.jl\"]
    forbid_literals = [\"CEILING_TOKEN\"]
    intent = \"\"
    do_not = \"\"
    """
end

dir = abspath(mktempdir())
try
    init_git_repo!(dir)
    write(joinpath(dir, ".AgentRuleLint.jl.toml"), cfg())
    write(joinpath(dir, "hit.jl"), "x = \"CEILING_TOKEN\"\n")
    git_commit_all!(dir, "c")
    cd(dir) do
        AgentRuleLint.cli_main(["ratchet", "--write"]) == 0 || error("ratchet failed")
        path = joinpath(dir, ".agentrulelint", "ceilings.toml")
        isfile(path) || exit(_DETECT)
        text = read(path, String)
        occursin("project/forbid-lit", text) && exit(_DETECT)
        exit(0)
    end
finally
    rm(dir, recursive = true, force = true)
end
