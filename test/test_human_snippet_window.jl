using AgentRuleLint
using Test

const textwidth = Base.Unicode.textwidth

@testset "human snippet window" begin
    @testset "span inside budget" begin
        line = "before SPAWN after"
        win = AgentRuleLint.human_snippet_window(line, 8, 12, 40)
        @test win.excerpt == line
        @test win.underline == "       ^^^^^"
    end

    @testset "span near line end" begin
        line = "a"^90 * "MARKER"
        win = AgentRuleLint.human_snippet_window(line, 91, 96, 30)
        @test occursin("MARKER", win.excerpt)
        @test startswith(win.excerpt, AgentRuleLint.HUMAN_GUTTER_ELLIPSIS)
        @test occursin("^", win.underline)
    end

    @testset "whole-line span skips underline" begin
        line = "full line text"
        win = AgentRuleLint.human_snippet_window(line, 1, length(line), 80)
        @test win.excerpt == line
        @test win.underline == ""
    end

    @testset "tab display width 4" begin
        line = "\tmarker"
        widths, _ = AgentRuleLint._human_line_metrics(line)
        @test widths[1] == AgentRuleLint.HUMAN_TAB_WIDTH
    end

    @testset "utf8 excerpt slice" begin
        line = "日本語"^6
        win = AgentRuleLint.human_snippet_window(line, 3, 4, 8)
        @test occursin('^', win.underline)
        @test !isempty(win.excerpt)
    end

    @testset "diagnostic-width CLI" begin
        @test AgentRuleLint._parse_diagnostic_width_cli("80") == 80
        @test_throws ArgumentError AgentRuleLint._parse_diagnostic_width_cli("0")
        @test_throws ArgumentError AgentRuleLint._parse_diagnostic_width_cli("-1")
        @test_throws ArgumentError AgentRuleLint._parse_diagnostic_width_cli("abc")
    end

    @testset "non-TTY default width 140" begin
        res = AgentRuleLint.check(ROOT; paths = [joinpath("test", "corpus", "split_string.jl")])
        io = IOContext(IOBuffer(), :color => false)
        out = AgentRuleLint.format_human(res; root = ROOT, io = io)
        rule_line = only(
            filter(
                l -> occursin("project/no-internal-codename (", l),
                split(out, '\n'; keepempty = false),
            ),
        )
        @test textwidth(AgentRuleLint.strip_ansi(rule_line)) <= 140
    end
end
