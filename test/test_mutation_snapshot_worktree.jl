@testset "mutation snapshot worktree gate" begin
    include(joinpath(@__DIR__, "mutation", "mutation_lib.jl"))
    include(joinpath(@__DIR__, "git_test_helpers.jl"))

    function _worktree_refuse_message(err)
        return sprint(showerror, err)
    end

    function _make_dirty_src_repo!()
        dir = abspath(mktempdir())
        init_git_repo!(dir)
        mkpath(joinpath(dir, "src"))
        write(joinpath(dir, "src", "probe.jl"), "1\n")
        git_commit_all!(dir, "base")
        write(joinpath(dir, "src", "probe.jl"), "2\n")
        return dir
    end

    function _make_dirty_test_repo!()
        dir = abspath(mktempdir())
        init_git_repo!(dir)
        mkpath(joinpath(dir, "test"))
        write(joinpath(dir, "test", "probe.jl"), "1\n")
        git_commit_all!(dir, "base")
        write(joinpath(dir, "test", "untracked.jl"), "# probe\n")
        return dir
    end

    @testset "uncommitted src/ refused before clone" begin
        dir = _make_dirty_src_repo!()
        try
            err = try
                assert_mutation_snapshot_worktree_clean!("probe"; root = dir)
                nothing
            catch e
                e
            end
            msg = err === nothing ? "" : _worktree_refuse_message(err)
            @test err !== nothing
            @test occursin("git clone snapshot would omit these changes", msg)
            @test occursin("src/probe.jl", msg)
        finally
            rm(dir; recursive = true, force = true)
        end
    end

    @testset "uncommitted test/ refused before clone" begin
        dir = _make_dirty_test_repo!()
        try
            err = try
                assert_mutation_snapshot_worktree_clean!("probe"; root = dir)
                nothing
            catch e
                e
            end
            msg = err === nothing ? "" : _worktree_refuse_message(err)
            @test err !== nothing
            @test occursin("git clone snapshot would omit these changes", msg)
            @test occursin("untracked.jl", msg)
        finally
            rm(dir; recursive = true, force = true)
        end
    end
end
