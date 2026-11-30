const _NUMSTAT_FIXTURE = joinpath(@__DIR__, "fixtures", "diff_numstat_context")

@testset "diff numstat -U0 context alignment" begin
    function materialize_numstat_context_repo!(dir::AbstractString)
        dir = abspath(String(dir))
        init_git_repo!(dir)
        write(
            joinpath(dir, "expect.jl"),
            read(joinpath(_NUMSTAT_FIXTURE, "expect_base.snapshot"), String),
        )
        git_commit_all!(dir, "base")
        write(
            joinpath(dir, "expect.jl"),
            read(joinpath(_NUMSTAT_FIXTURE, "expect_head.snapshot"), String),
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

    @testset "numstat -z parser rejects decoy stat line after unified blob" begin
        decoy = "1\t2\tother.jl"
        payload = "108\t14\ttarget.jl\0diff --git a/x b/y\n+line\n\0" * decoy
        @test_throws AgentRuleLint.GitError r"malformed git diff --numstat -z" begin
            AgentRuleLint._parse_numstat_z_by_path(payload)
        end
    end

    @testset "nul bytes and decoy text do not add spurious numstat keys" begin
        dir = abspath(mktempdir())
        try
            init_git_repo!(dir)
            base = UInt8[0x61, 0x0A]
            head = UInt8[0x61, 0x0A, 0x31, 0x09, 0x32, 0x09, 0x6F, 0x74, 0x68, 0x65, 0x72, 0x2E, 0x6A, 0x6C, 0x0A]
            write(joinpath(dir, "nul_target.jl"), base)
            git_commit_all!(dir, "base")
            write(joinpath(dir, "nul_target.jl"), head)
            git_commit_all!(dir, "head")
            cd(dir) do
                lines = AgentRuleLint.git_diff_changed_lines(dir, "HEAD^1", "nul_target.jl")
                @test !isempty(lines)
                prefix = "--diff requires git: git diff failed for base=HEAD^1"
                probe_map = AgentRuleLint._git_diff_probe_numstat_map(dir, "HEAD^1", prefix)
                @test haskey(probe_map, "nul_target.jl")
                @test !haskey(probe_map, "other.jl")
            end
        finally
            rm(dir, recursive = true, force = true)
        end
    end

    @testset "nul-bearing file probe record is binary" begin
        dir = abspath(mktempdir())
        try
            init_git_repo!(dir)
            write(joinpath(dir, "nul_binary.dat"), UInt8[0x61, 0x00, 0x0A])
            git_commit_all!(dir, "base")
            write(joinpath(dir, "nul_binary.dat"), UInt8[0x61, 0x00, 0x62, 0x0A])
            git_commit_all!(dir, "head")
            cd(dir) do
                prefix = "--diff requires git: git diff failed for base=HEAD^1"
                probe_map = AgentRuleLint._git_diff_probe_numstat_map(dir, "HEAD^1", prefix)
                @test haskey(probe_map, "nul_binary.dat")
                @test AgentRuleLint._numstat_line_binary(probe_map["nul_binary.dat"])
                @test !haskey(probe_map, "other.jl")
            end
        finally
            rm(dir, recursive = true, force = true)
        end
    end

    @testset "hunk totals include ++ and -- content lines" begin
        body = "@@ -1,1 +1,1 @@\n-- comment\n+++counter\n"
        stats = AgentRuleLint._parse_unified_hunk_stats(body)
        add, del = AgentRuleLint._unified_hunk_content_line_totals(body)
        @test stats.new_sum == add
        @test stats.old_sum == del
        AgentRuleLint._changed_lines_from_diff_output(body, "", "target.jl")
    end

    @testset "hand-made hunk header disagreement still fails closed" begin
        body = "@@ -10,3 +10,1 @@\n+only\n"
        @test_throws AgentRuleLint.GitError r"disagree with diff content" begin
            AgentRuleLint._changed_lines_from_diff_output(body, "", "target.jl")
        end
    end

    @testset "untracked src/new.jl under --diff yields full line scope" begin
        dir = abspath(mktempdir())
        try
            init_git_repo!(dir)
            mkpath(joinpath(dir, "src"))
            write(joinpath(dir, ".AgentRuleLint.jl.toml"), minimal_project_cfg())
            write(joinpath(dir, "src", "kept.jl"), "a = 1\n")
            git_commit_all!(dir, "base")
            write(
                joinpath(dir, "src", "new.jl"),
                "a = 1\nx = \"FORBIDDEN_DIFF_TOKEN\"\na = 3\n",
            )
            scope = AgentRuleLint.build_diff_scope(dir, "HEAD")
            @test AgentRuleLint.diff_path_status(scope, "src/new.jl") == 'A'
            @test AgentRuleLint.diff_changed_lines(scope, "src/new.jl") == Set([1, 2, 3])
            res = AgentRuleLint.check(dir; diff_base = "HEAD")
            @test any(
                d -> d.path == "src/new.jl" && d.span.start_line == 2 && d.span.end_line == 2,
                res.violations,
            )
        finally
            rm(dir, recursive = true, force = true)
        end
    end
end
