# Fail closed: config and ceilings paths in the worktree must not be symlinks (#338).

const _SYMLINK_MSG = "must be a regular file (symlinks are not allowed)"

function _minimal_config_body()
    v = agentrulelint_version_pin()
    return "agentrulelint_version = \"$(v)\"\n"
end

function _expect_symlink_config_error(f)
    err = try
        f()
        nothing
    catch e
        e
    end
    @test err isa AgentRuleLint.ConfigError
    @test occursin(_SYMLINK_MSG, err.msg)
    return err
end

function _init_repo!(dir::AbstractString)
    init_git_repo!(dir)
    write(joinpath(dir, "stub.jl"), "x = 1\n")
    run_git_cmd(dir, "add", "stub.jl"; cwd = dir)
    git_commit_all!(dir, "base")
    return nothing
end

function _config_exit_code(dir::AbstractString)
    return cd(abspath(String(dir))) do
        return AgentRuleLint.cli_main(["check"])
    end
end

@testset "worktree policy symlinks (#338)" begin
    @testset "config symlink to outside: plain check" begin
        dir = mktempdir()
        outside = mktempdir()
        try
            _init_repo!(dir)
            write(joinpath(outside, "cfg.toml"), _minimal_config_body())
            symlink(joinpath(outside, "cfg.toml"), joinpath(dir, ".AgentRuleLint.jl.toml"))
            run_git_cmd(dir, "add", ".AgentRuleLint.jl.toml"; cwd = dir)
            git_commit_all!(dir, "add symlink config")
            err = _expect_symlink_config_error(() -> AgentRuleLint.check(dir))
            @test occursin(".AgentRuleLint.jl.toml", err.msg)
            @test _config_exit_code(dir) == 2
        finally
            rm(dir, recursive = true, force = true)
            rm(outside, recursive = true, force = true)
        end
    end

    @testset "config symlink to inside" begin
        dir = mktempdir()
        try
            _init_repo!(dir)
            write(joinpath(dir, "real_cfg.toml"), _minimal_config_body())
            symlink("real_cfg.toml", joinpath(dir, ".AgentRuleLint.jl.toml"))
            run_git_cmd(dir, "add", ".AgentRuleLint.jl.toml", "real_cfg.toml"; cwd = dir)
            git_commit_all!(dir, "symlink config inside")
            _expect_symlink_config_error(() -> AgentRuleLint.check(dir))
        finally
            rm(dir, recursive = true, force = true)
        end
    end

    @testset "dangling config symlink" begin
        dir = mktempdir()
        try
            _init_repo!(dir)
            symlink("missing.toml", joinpath(dir, ".AgentRuleLint.jl.toml"))
            run_git_cmd(dir, "add", ".AgentRuleLint.jl.toml"; cwd = dir)
            git_commit_all!(dir, "dangling config")
            err = _expect_symlink_config_error(() -> AgentRuleLint.check(dir))
            @test occursin(".AgentRuleLint.jl.toml", err.msg)
            @test _config_exit_code(dir) == 2
        finally
            rm(dir, recursive = true, force = true)
        end
    end

    @testset "regular config file still loads" begin
        dir = mktempdir()
        try
            _init_repo!(dir)
            write(joinpath(dir, ".AgentRuleLint.jl.toml"), _minimal_config_body())
            run_git_cmd(dir, "add", ".AgentRuleLint.jl.toml"; cwd = dir)
            git_commit_all!(dir, "regular config")
            res = AgentRuleLint.check(dir)
            @test res.exit_code == 0
        finally
            rm(dir, recursive = true, force = true)
        end
    end

    @testset "ceilings symlink" begin
        dir = mktempdir()
        outside = mktempdir()
        try
            _init_repo!(dir)
            write(joinpath(dir, ".AgentRuleLint.jl.toml"), _minimal_config_body())
            mkpath(joinpath(dir, ".agentrulelint"))
            write(joinpath(outside, "ceil.toml"), "[violations]\n")
            link = joinpath(dir, ".agentrulelint", "ceilings.toml")
            symlink(joinpath(outside, "ceil.toml"), link)
            run_git_cmd(dir, "add", "-A"; cwd = dir)
            git_commit_all!(dir, "ceilings symlink")
            err = _expect_symlink_config_error(() -> AgentRuleLint.check(dir))
            @test occursin("ceilings.toml", err.msg)
            @test _config_exit_code(dir) == 2
        finally
            rm(dir, recursive = true, force = true)
            rm(outside, recursive = true, force = true)
        end
    end

    @testset "--diff rejects config symlink" begin
        dir = mktempdir()
        try
            _init_repo!(dir)
            write(joinpath(dir, ".AgentRuleLint.jl.toml"), _minimal_config_body())
            run_git_cmd(dir, "add", ".AgentRuleLint.jl.toml"; cwd = dir)
            git_commit_all!(dir, "v1")
            write(joinpath(dir, "change.jl"), "y = 2\n")
            rm(joinpath(dir, ".AgentRuleLint.jl.toml"))
            symlink("missing-outside.toml", joinpath(dir, ".AgentRuleLint.jl.toml"))
            run_git_cmd(dir, "add", "-A"; cwd = dir)
            git_commit_all!(dir, "v2")
            ec = cd(dir) do
                AgentRuleLint.cli_main(["check", "--diff", "HEAD^1", "--worktree-config"])
            end
            @test ec == 2
        finally
            rm(dir, recursive = true, force = true)
        end
    end

    @testset "ratchet --write rejects ceilings symlink" begin
        dir = mktempdir()
        try
            _init_repo!(dir)
            write(joinpath(dir, ".AgentRuleLint.jl.toml"), _minimal_config_body())
            mkpath(joinpath(dir, ".agentrulelint"))
            symlink("nope.toml", joinpath(dir, ".agentrulelint", "ceilings.toml"))
            run_git_cmd(dir, "add", "-A"; cwd = dir)
            git_commit_all!(dir, "base")
            ec = cd(dir) do
                AgentRuleLint.cli_main(["ratchet", "--write"])
            end
            @test ec == 2
        finally
            rm(dir, recursive = true, force = true)
        end
    end

    @testset "ratchet --write with regular ceilings" begin
        dir = mktempdir()
        try
            _init_repo!(dir)
            write(joinpath(dir, ".AgentRuleLint.jl.toml"), _minimal_config_body())
            run_git_cmd(dir, "add", "-A"; cwd = dir)
            git_commit_all!(dir, "base")
            ec = cd(dir) do
                AgentRuleLint.cli_main(["ratchet", "--write"])
            end
            @test ec == 0
            @test isfile(joinpath(dir, ".agentrulelint", "ceilings.toml"))
            @test !islink(joinpath(dir, ".agentrulelint", "ceilings.toml"))
        finally
            rm(dir, recursive = true, force = true)
        end
    end
end
