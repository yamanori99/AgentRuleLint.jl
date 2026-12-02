using AgentRuleLint

const run_git_cmd = AgentRuleLint.run_git_cmd

function _detector_repo!()
    dir = mktempdir()
    outside = mktempdir()
    return try
        run_git_cmd(dir, "init", "-q", "-b", "main"; cwd = dir)
        run_git_cmd(dir, "config", "user.email", "mut@test"; cwd = dir)
        run_git_cmd(dir, "config", "user.name", "mut"; cwd = dir)
        pin = "$(AgentRuleLint.AGENTRULELINT_VERSION.major).$(AgentRuleLint.AGENTRULELINT_VERSION.minor)"
        write(joinpath(dir, ".AgentRuleLint.jl.toml"), "agentrulelint_version = \"$pin\"\n")
        write(joinpath(dir, "stub.jl"), "x = 1\n")
        symlink(outside, joinpath(dir, ".agentrulelint"))
        mkpath(outside)
        write(joinpath(outside, "ceilings.toml"), "[violations]\n")
        run_git_cmd(dir, "add", "-A"; cwd = dir)
        run_git_cmd(
            dir,
            "-c",
            "commit.gpgsign=false",
            "commit",
            "-q",
            "-m",
            "base";
            cwd = dir,
        )
        AgentRuleLint.check(dir)
        exit(42)
    catch err
        if err isa AgentRuleLint.ConfigError
            occursin("must be a regular file (symlinks are not allowed)", err.msg) && exit(0)
        end
        rethrow(err)
    finally
        rm(dir, recursive = true, force = true)
        rm(outside, recursive = true, force = true)
    end
end

_detector_repo!()
