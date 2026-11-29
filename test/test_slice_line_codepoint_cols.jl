using AgentRuleLint
using Test

@testset "slice_line_codepoint_cols UTF-8 spans" begin
    @testset "2-byte accent mid-line and EOL" begin
        @test AgentRuleLint.slice_line_codepoint_cols("abécd", 3, 3) == "é"
        @test AgentRuleLint.slice_line_codepoint_cols("abé", 3, 3) == "é"
    end

    @testset "3-byte CJK and arrow" begin
        @test AgentRuleLint.slice_line_codepoint_cols("a日b", 2, 2) == "日"
        @test AgentRuleLint.slice_line_codepoint_cols("a日", 2, 2) == "日"
        @test AgentRuleLint.slice_line_codepoint_cols("x→y", 2, 2) == "→"
    end

    @testset "4-byte emoji" begin
        @test AgentRuleLint.slice_line_codepoint_cols("a🙂b", 2, 2) == "🙂"
        @test AgentRuleLint.slice_line_codepoint_cols("a🙂", 2, 2) == "🙂"
    end

    @testset "combining mark" begin
        line = "e\u0301x"
        @test AgentRuleLint.slice_line_codepoint_cols(line, 1, 2) == "e\u0301"
        @test AgentRuleLint.slice_line_codepoint_cols("xe\u0301", 2, 3) == "e\u0301"
    end

    @testset "start on multi-byte through end" begin
        @test AgentRuleLint.slice_line_codepoint_cols("a日b", 2, 3) == "日b"
    end
end

@testset "violation_anchor_text multibyte end column" begin
    function anchor_line(line::String, sc::Int, ec::Int)
        d = AgentRuleLint.Violation(
            "project/test",
            AgentRuleLint.Origin.PROJECT,
            AgentRuleLint.Level.DENY,
            "x.jl",
            AgentRuleLint.Span(1, sc, 1, ec),
            1,
            "",
            AgentRuleLint.ExpectStatus.NONE,
            false,
            "msg",
            "i",
            "dn",
        )
        return AgentRuleLint.violation_anchor_text([line], d)
    end

    @test anchor_line("a日b", 2, 2) == "日"
    @test anchor_line("a🙂b", 2, 2) == "🙂"
    @test !isempty(anchor_line("foo\nbar日", 1, 3))
    lines = ["日foo", "bar"]
    d = AgentRuleLint.Violation(
        "project/test",
        AgentRuleLint.Origin.PROJECT,
        AgentRuleLint.Level.DENY,
        "x.jl",
        AgentRuleLint.Span(1, 1, 2, 3),
        1,
        "",
        AgentRuleLint.ExpectStatus.NONE,
        false,
        "msg",
        "i",
        "dn",
    )
    @test occursin("日", AgentRuleLint.violation_anchor_text(lines, d))
end

@testset "check: project rule span ends on multibyte (fingerprint path)" begin
    root = mktempdir()
    try
        cfg = read(joinpath(@__DIR__, "..", ".AgentRuleLint.jl.toml"), String) * """

        [[project_rules]]
        id = "unicode-literal-probe"
        level = "deny"
        paths = ["probe/**"]
        forbid_literals = ["TE🙂"]
        intent = "test fixture"
        do_not = "n/a"
        """
        write(joinpath(root, ".AgentRuleLint.jl.toml"), cfg)
        mkpath(joinpath(root, "probe"))
        write(joinpath(root, "probe/hit.md"), "prefix TE🙂ST suffix\n")
        res = AgentRuleLint.check(root; paths = ["probe/hit.md"])
        @test res.complete
        @test res.exit_code == 1
        d = only(filter(x -> x.rule_id == "project/unicode-literal-probe", res.violations))
        @test d.span.end_col == 10
        @test startswith(d.fingerprint, "v1:")
        for fmt in (AgentRuleLint.OutputFormat.HUMAN, AgentRuleLint.OutputFormat.AGENT)
            buf = IOBuffer()
            if fmt == AgentRuleLint.OutputFormat.HUMAN
                AgentRuleLint.format_human(res; root = root, io = IOContext(buf, :color => false))
            else
                AgentRuleLint.format_agent(res; root = root, io = buf)
            end
            @test position(buf) > 0
        end
    finally
        rm(root; force = true, recursive = true)
    end
end