# Issue #110: one underlying cause must yield one violation (0.1.0 / #28 scope).

const ROOT = normpath(@__DIR__, "..")

function expect_audit_hits(path::AbstractString)
    want = AgentRuleLint.normalize_path(path)
    res = AgentRuleLint.check(ROOT; paths = [path])
    return filter(d -> d.rule_id == "expect-audit" && d.path == want, res.violations)
end

function project_codename_hits(path::AbstractString)
    want = AgentRuleLint.normalize_path(path)
    res = AgentRuleLint.check(ROOT; paths = [path])
    return filter(
        d -> d.rule_id == "project/no-internal-codename" && d.path == want,
        res.violations,
    )
end

@testset "one cause one violation (#110)" begin
    @testset "expect anchor mismatch drops redundant unused expect" begin
        path = joinpath("test", "corpus", "expect_anchor_mismatch.jl")
        hits = expect_audit_hits(path)
        @test length(hits) == 1
        d = only(hits)
        @test d.level == AgentRuleLint.Level.FORBID
        @test d.message == "expect not anchored to rule target syntax"
        @test d.span == AgentRuleLint.Span(1, 1, 1, 73)
        @test d.anchor_line == 1
    end

    @testset "multiline call drops redundant not-anchored on same expect" begin
        fixture = mktempdir()
        rel = "multiline_mismatch.jl"
        try
            write(
                joinpath(fixture, rel),
                "foo(\n    # agentrulelint-expect: silent-catch reason=\"in call\"\n    1,\n)\n",
            )
            res = AgentRuleLint.check(fixture; paths = [rel])
            ea = filter(d -> d.rule_id == "expect-audit", res.violations)
            @test length(ea) == 1
            d = only(ea)
            @test d.message == "expect inside multiline call arguments"
            @test d.anchor_line == 2
            @test d.span == AgentRuleLint.Span(2, 1, 2, 57)
        finally
            rm(fixture; recursive = true, force = true)
        end
    end

    @testset "multiline and anchor mismatch on different lines stay two findings" begin
        fixture = mktempdir()
        rel = "mixed_lines.jl"
        try
            write(
                joinpath(fixture, rel),
                """
                foo(
                    # agentrulelint-expect: silent-catch reason="in call"
                    1,
                )
                # agentrulelint-expect: silent-catch reason="plain"
                x = 1
                """,
            )
            res = AgentRuleLint.check(fixture; paths = [rel])
            ea = filter(d -> d.rule_id == "expect-audit", res.violations)
            @test length(ea) == 2
            msgs = sort([d.message for d in ea])
            @test msgs == [
                "expect inside multiline call arguments",
                "expect not anchored to rule target syntax",
            ]
        finally
            rm(fixture; recursive = true, force = true)
        end
    end

    @testset "two misplaced expects stay two findings" begin
        fixture = mktempdir()
        rel = "two_expects.jl"
        try
            write(
                joinpath(fixture, rel),
                """
                # agentrulelint-expect: silent-catch reason="a"
                x = 1
                # agentrulelint-expect: silent-catch reason="b"
                y = 2
                """,
            )
            res = AgentRuleLint.check(fixture; paths = [rel])
            ea = filter(d -> d.rule_id == "expect-audit", res.violations)
            @test length(ea) == 2
            @test all(d -> d.message == "expect not anchored to rule target syntax", ea)
            lines = sort(unique(d.anchor_line for d in ea))
            @test lines == [1, 3]
        finally
            rm(fixture; recursive = true, force = true)
        end
    end

    @testset "nested folded literal keeps outer span only (reduce_star)" begin
        path = joinpath("test", "corpus", "reduce_star.jl")
        hits = project_codename_hits(path)
        @test length(hits) == 1
        d = only(hits)
        @test d.message == "forbidden literal matched (folded)"
        @test d.span == AgentRuleLint.Span(1, 7, 1, 42)
    end

    @testset "two independent forbidden literals stay two findings" begin
        rel = joinpath("test", "corpus", "split_star.jl")
        hits = project_codename_hits(rel)
        @test length(hits) == 1
        rel2 = joinpath("test", "corpus", "reduce_star.jl")
        res = AgentRuleLint.check(ROOT; paths = [rel, rel2])
        hits2 = filter(d -> d.rule_id == "project/no-internal-codename", res.violations)
        @test length(hits2) == 2
        paths = sort(unique(d.path for d in hits2))
        @test paths ==
            sort([AgentRuleLint.normalize_path(rel), AgentRuleLint.normalize_path(rel2)])
    end

    #= PR #207 not merged: nested @test fold double-report is out of scope here.
     No duplicate trivial-fold pair on main for a single @test condition today;
     re-enable when #207 lands and dedupe is wired in test_integrity. =#
end
