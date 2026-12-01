using AgentRuleLint

dir = mktempdir()
outside = mktempdir()
try
    run(`git -C $dir init -q`)
    run(`git -C $dir config user.email t@t`)
    run(`git -C $dir config user.name t`)
    pin = "$(AgentRuleLint.AGENTRULELINT_VERSION.major).$(AgentRuleLint.AGENTRULELINT_VERSION.minor)"
    write(joinpath(outside, "cfg.toml"), "agentrulelint_version = \"$pin\"\n")
    symlink(joinpath(outside, "cfg.toml"), joinpath(dir, ".AgentRuleLint.jl.toml"))
    write(joinpath(dir, "x.jl"), "1\n")
    run(`git -C $dir add -A`)
    run(`git -C $dir commit -qm base`)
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
