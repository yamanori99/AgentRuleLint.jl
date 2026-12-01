function _git_isolation_child_script(helpers_path::AbstractString)
    return """
    using AgentRuleLint
    include($(repr(helpers_path)))
    function git_isolation_check_outcome(dir, diff_base, home)
        try
            return git_isolation_check_result(dir, diff_base, home)
        catch err
            err isa InterruptException && rethrow()
            if err isa AgentRuleLint.GitError
                return (kind = :git_error, msg = err.msg)
            end
            rethrow()
        end
    end
    AgentRuleLint.git_run_scope() do
        hostile = mktempdir()
        dir = mktempdir()
        try
            rename_diff_literal_isolation_fixture(dir)
            hostile_attributes_global_gitconfig!(hostile)
            hostile_default_xdg_attributes_under_home!(hostile)
            base = GIT_ISOLATION_DIFF_BASE
            clean = git_isolation_check_outcome(dir, base, mktempdir())
            hostile_sig = git_isolation_check_outcome(dir, base, hostile)
            git_isolation_outcomes_equivalent(clean, hostile_sig) || exit(42)
            exit(0)
        finally
            rm(hostile, recursive = true, force = true)
            rm(dir, recursive = true, force = true)
        end
    end
    """
end

@testset "isolated git ignores hostile global attributesfile (child HOME)" begin
    helpers = joinpath(@__DIR__, "git_test_helpers.jl")
    script = _git_isolation_child_script(helpers)
    cmd = Cmd(
        [
            joinpath(Sys.BINDIR, Base.julia_exename()),
            "--compiled-modules=existing",
            "--startup-file=no",
            "--project=$(ROOT)",
            "-e",
            script,
        ],
    )
    proc = run(ignorestatus(setenv(cmd; dir = @__DIR__)))
    @test proc.exitcode == 0
end

@testset "git works in a fresh task without git_run_scope" begin
    dir = mktempdir()
    try
        init_git_repo!(dir)
        proc = Threads.@spawn begin
            local d = $dir
            out = String(
                AgentRuleLint.read_git_cmd(
                    d,
                    "rev-parse",
                    "--is-inside-work-tree";
                    error_prefix = "fresh-task git",
                ),
            )
            return strip(out) == "true"
        end
        @test fetch(proc)
    finally
        rm(dir, recursive = true, force = true)
    end
end

@testset "process-wide empty git config fallback" begin
    path = AgentRuleLint._process_empty_global_config_path()
    @test isfile(path)
    @test filesize(path) == 0
    bad = tempname()
    touch(bad)
    try
        open(bad, "w") do io
            write(io, "x")
        end
        @test_throws AgentRuleLint.InternalError AgentRuleLint._assert_empty_git_config!(bad)
    finally
        rm(bad, force = true)
    end
end

@testset "non-empty process-wide global config fails closed without scope" begin
    path = AgentRuleLint._process_empty_global_config_path()
    @test isfile(path)
    fh = open(path, "r+")
    try
        write(fh, "x")
        flush(fh)
        @test_throws AgentRuleLint.InternalError AgentRuleLint._process_empty_global_config_path()
        @test_throws AgentRuleLint.InternalError AgentRuleLint._git_global_config_path()
    finally
        close(fh)
        open(path, "w") do io
        end
    end
    @test filesize(path) == 0
end

@testset "non-empty scoped global config fails closed inside git_run_scope" begin
    AgentRuleLint.git_run_scope() do
        path = AgentRuleLint._git_global_config_path()
        open(path, "r+") do fh
            write(fh, "x")
            flush(fh)
            @test_throws AgentRuleLint.InternalError AgentRuleLint._git_global_config_path()
        end
        open(path, "w") do io
        end
        @test filesize(path) == 0
    end
end

@testset "git_run_scope removes scope temp directory after body" begin
    scope_workdir = Ref("")
    AgentRuleLint.git_run_scope() do
        path = AgentRuleLint._git_global_config_path()
        scope_workdir[] = dirname(path)
        @test isdir(scope_workdir[])
    end
    @test !isdir(scope_workdir[])
end

@testset "git_run_scope removes scope temp directory when body throws" begin
    scope_workdir = Ref("")
    @test_throws ErrorException AgentRuleLint.git_run_scope() do
        path = AgentRuleLint._git_global_config_path()
        scope_workdir[] = dirname(path)
        error("git isolation scope cleanup probe")
    end
    @test !isdir(scope_workdir[])
end

@testset "unwritable TMPDIR fails closed with ConfigError" begin
    Sys.isunix() || return
    parent = mktempdir()
    locked = joinpath(parent, "locked")
    mkpath(locked)
    chmod(locked, 0o000)
    try
        script = raw"""
        using AgentRuleLint
        try
            AgentRuleLint.git_run_scope() do
            end
            exit(42)
        catch err
            err isa InterruptException && rethrow()
            err isa AgentRuleLint.ConfigError || rethrow(err)
            occursin("TMPDIR", err.msg) || exit(43)
            occursin("writable", err.msg) || exit(44)
            exit(0)
        end
        """
        cmd = Cmd(
            [
                joinpath(Sys.BINDIR, Base.julia_exename()),
                "--compiled-modules=existing",
                "--startup-file=no",
                "--project=$(ROOT)",
                "-e",
                script,
            ],
        )
        proc = run(ignorestatus(setenv(cmd, "TMPDIR" => locked; dir = @__DIR__)))
        @test proc.exitcode == 0
    finally
        chmod(locked, 0o700)
        rm(parent, recursive = true, force = true)
    end
end

@testset "git_run_scope uses a fresh empty config, not the process fallback" begin
    proc_path = AgentRuleLint._process_empty_global_config_path()
    AgentRuleLint.git_run_scope() do
        scope_path = AgentRuleLint._git_global_config_path()
        @test scope_path != proc_path
        @test isfile(scope_path)
        @test filesize(scope_path) == 0
    end
end

@testset "plain check on non-repository fails closed for file set" begin
    dir = mktempdir()
    try
        @test_throws AgentRuleLint.GitError r"check requires" AgentRuleLint.check(dir)
    finally
        rm(dir, recursive = true, force = true)
    end
end
