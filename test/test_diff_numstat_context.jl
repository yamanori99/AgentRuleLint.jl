const _NUMSTAT_FIXTURE = joinpath(@__DIR__, "fixtures", "diff_numstat_context")

@testset "diff numstat -U0 context alignment" begin
    function materialize_numstat_context_repo!(dir::AbstractString)
        dir = abspath(String(dir))
        init_git_repo!(dir)
        write(
            joinpath(dir, "expect.jl"),
            read(joinpath(_NUMSTAT_FIXTURE, "expect_base.jl"), String),
        )
        git_commit_all!(dir, "base")
        write(
            joinpath(dir, "expect.jl"),
            read(joinpath(_NUMSTAT_FIXTURE, "expect_head.jl"), String),
        )
        git_commit_all!(dir, "head")
        return nothing
    end

    @testset "git default-context numstat disagrees with -U0 on fixture" begin
        dir = abspath(mktempdir())
        try
            materialize_numstat_context_repo!(dir)
            base = "HEAD^1"
            hunk_body = git_read(
                dir,
                "-c",
                "diff.renames=true",
                "diff",
                "-U0",
                "-M",
                "--no-color",
                "--no-ext-diff",
                "--no-textconv",
                "--text",
                "--end-of-options",
                base,
                "--",
                "expect.jl",
            )
            def_ns = strip(git_read(dir, "diff", "--numstat", base, "--", "expect.jl"))
            u0_raw = git_read(
                dir,
                "-c",
                "diff.renames=true",
                "diff",
                "-U0",
                "--numstat",
                base,
                "--",
                "expect.jl",
            )
            u0_ns = strip(first(split(u0_raw, '\n'; limit = 2)))
            @test def_ns != u0_ns
            stats = AgentRuleLint._parse_unified_hunk_stats(hunk_body)
            u0_add, u0_del, _ = AgentRuleLint._numstat_totals(u0_ns * "\n")
            def_add, def_del, _ = AgentRuleLint._numstat_totals(def_ns * "\n")
            @test stats.new_sum == u0_add
            @test stats.old_sum == u0_del
            @test stats.new_sum != def_add || stats.old_sum != def_del
        finally
            rm(dir, recursive = true, force = true)
        end
    end

    @testset "hunk numstat cross-check on fixture repo" begin
        dir = abspath(mktempdir())
        try
            materialize_numstat_context_repo!(dir)
            lines = AgentRuleLint.git_diff_changed_lines(dir, "HEAD^1", "expect.jl")
            @test !isempty(lines)
            scope = AgentRuleLint.build_diff_scope(dir, "HEAD^1")
            scoped = AgentRuleLint.diff_changed_lines(scope, "expect.jl")
            @test scoped == lines
        finally
            rm(dir, recursive = true, force = true)
        end
    end

    @testset "numstat -z parser skips -U0 unified diff trailers" begin
        trailer = "diff --git a/expect.jl b/expect.jl\nindex 000..111 100644\n"
        payload = "108\t14\texpect.jl\0" * trailer
        m = AgentRuleLint._parse_numstat_z_by_path(payload)
        @test m == Dict("expect.jl" => "108\t14\texpect.jl")
    end

    @testset "hand-made numstat disagreement still fails closed" begin
        body = "@@ -10,3 +10,1 @@\n"
        @test_throws AgentRuleLint.GitError r"disagree with numstat" begin
            AgentRuleLint._changed_lines_from_diff_output(
                body,
                "2\t3\ttarget.jl",
                "",
                "target.jl",
            )
        end
    end
end
