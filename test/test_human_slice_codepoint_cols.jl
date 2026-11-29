# Human-only UTF-8 column slices (src/format/snippet.jl::_human_slice_codepoint_cols).
# Shared slice_line_codepoint_cols in src/syntax/normalize.jl is unchanged vs main.

using AgentRuleLint
using Test

@testset "human slice codepoint cols" begin
    @testset "cjk end column" begin
        line = "日本語"
        @test AgentRuleLint._human_slice_codepoint_cols(line, 2, 2) == "本"
        @test AgentRuleLint._human_slice_codepoint_cols(line, 1, 3) == line
    end

    @testset "combining mark at end column" begin
        line = "e\u0301x" # e + combining acute + x (3 codepoints)
        @test AgentRuleLint._human_slice_codepoint_cols(line, 1, 2) == "e\u0301"
        @test AgentRuleLint._human_slice_codepoint_cols(line, 3, 3) == "x"
    end

    @testset "emoji at end column" begin
        line = "a🙂b"
        @test AgentRuleLint._human_slice_codepoint_cols(line, 2, 2) == "🙂"
        @test AgentRuleLint._human_slice_codepoint_cols(line, 1, 3) == line
    end
end
