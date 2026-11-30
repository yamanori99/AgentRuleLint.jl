@testset "mutation snapshot worktree gate" begin
    include(joinpath(@__DIR__, "mutation", "mutation_lib.jl"))

    function _run_mutation_subprocess(script::AbstractString)
        cmd = Cmd(
            vcat(
                Base.julia_cmd().exec,
                "--startup-file=no",
                "--project=$(ROOT)",
                "-e",
                script,
            ),
        )
        return run(ignorestatus(setenv(cmd; dir = ROOT)))
    end

    @testset "uncommitted src/ refused before clone" begin
        touch_path = joinpath(ROOT, "src", "_mutation_worktree_gate_probe.txt")
        open(touch_path, "w") do io
            println(io, "probe")
        end
        try
            proc = _run_mutation_subprocess(
                """
                include($(repr(joinpath(ROOT, "test", "mutation", "mutation_lib.jl"))))
                try
                    assert_mutation_snapshot_worktree_clean!("probe")
                    exit(0)
                catch
                    exit(3)
                end
                """,
            )
            @test proc.exitcode == 3
        finally
            rm(touch_path; force = true)
        end
    end

    @testset "uncommitted test/ refused before clone" begin
        touch_path = joinpath(ROOT, "test", "_mutation_worktree_gate_probe.jl")
        write(touch_path, "# probe\n")
        try
            proc = _run_mutation_subprocess(
                """
                include($(repr(joinpath(ROOT, "test", "mutation", "mutation_lib.jl"))))
                try
                    assert_mutation_snapshot_worktree_clean!("probe")
                    exit(0)
                catch
                    exit(3)
                end
                """,
            )
            @test proc.exitcode == 3
        finally
            rm(touch_path; force = true)
        end
    end
end
