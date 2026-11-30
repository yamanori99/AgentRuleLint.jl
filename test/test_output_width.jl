using AgentRuleLint
using Test

# ROOT comes from ParallelTestRunner init_code in test/runtests.jl.

const textwidth = Base.Unicode.textwidth

function ansi_stripped_lines(text::AbstractString)
    return split(replace(text, r"\e\[[0-9;]*m" => ""), '\n'; keepempty = false)
end

function is_status_header_line(line::AbstractString)
    return startswith(line, "AGENTRULELINT ") || startswith(line, "AgentRuleLint v")
end

function is_verdict_line(line::AbstractString)
    s = AgentRuleLint.strip_ansi(line)
    return startswith(s, "PASSED (exit") || startswith(s, "FAILED (exit")
end

function is_code_gutter_line(line::AbstractString)
    return startswith(AgentRuleLint.strip_ansi(line), AgentRuleLint.HUMAN_CODE_PREFIX)
end

function is_gutter_underline_line(line::AbstractString)
    s = AgentRuleLint.strip_ansi(line)
    !startswith(s, AgentRuleLint.HUMAN_UNDERLINE_PREFIX) && return false
    body = strip(s[(length(AgentRuleLint.HUMAN_UNDERLINE_PREFIX) + 1):end])
    isempty(body) && return false
    return all(c -> c in (' ', '^', '_'), body)
end

function assert_max_textwidth(
        text::AbstractString,
        limit::Int;
        skip_status_headers::Bool = false,
        skip_verdict::Bool = false,
        skip_code_gutter::Bool = false,
        gutter_underline_vs_excerpt::Bool = false,
    )
    lines = ansi_stripped_lines(text)
    for (i, line) in enumerate(lines)
        skip_status_headers && is_status_header_line(line) && continue
        skip_verdict && is_verdict_line(line) && continue
        if skip_code_gutter && is_code_gutter_line(line)
            continue
        end
        if gutter_underline_vs_excerpt && is_gutter_underline_line(line)
            prev = preceding_gutter_excerpt_line(lines, i)
            prev === nothing && (@test textwidth(line) <= limit; continue)
            @test textwidth(line) <= textwidth(prev)
            continue
        end
        @test textwidth(line) <= limit
    end
    return nothing
end

function human_code_gutter_lines(text::AbstractString)
    return filter(is_code_gutter_line, split(text, '\n'; keepempty = false))
end

function human_gutter_excerpt_ul_pairs(text::AbstractString)
    lines = split(text, '\n'; keepempty = false)
    pairs = Tuple{String, String}[]
    for (i, line) in enumerate(lines)
        is_code_gutter_line(line) || continue
        for j in (i + 1):length(lines)
            is_code_gutter_line(lines[j]) && break
            is_gutter_underline_line(lines[j]) || continue
            push!(pairs, (line, lines[j]))
            break
        end
    end
    return pairs
end

function preceding_gutter_excerpt_line(lines::AbstractVector, i::Int)
    for j in (i - 1):-1:1
        is_code_gutter_line(lines[j]) && return lines[j]
        is_gutter_underline_line(lines[j]) && return nothing
    end
    return nothing
end

function gutter_excerpt_body_from_line(line::AbstractString)
    _, body = split(line, "> "; limit = 2)
    return rstrip(AgentRuleLint.strip_ansi(body))
end

const _HUMAN_UNDERLINE_PREFIX = AgentRuleLint.HUMAN_UNDERLINE_PREFIX

function gutter_underline_body_from_line(line::AbstractString)
    line = AgentRuleLint.strip_ansi(line)
    !startswith(line, _HUMAN_UNDERLINE_PREFIX) && return strip(line)
    n = length(_HUMAN_UNDERLINE_PREFIX)
    return strip(line[(n + 1):end])
end

function with_columns(f, columns::Union{Nothing, Int})
    cols = columns === nothing ? nothing : string(columns)
    return withenv(f, "COLUMNS" => cols)
end

function corpus_human_text(columns::Union{Nothing, Int})
    return with_columns(
        () -> begin
            res = AgentRuleLint.check(ROOT; paths = [joinpath("test", "corpus")])
            AgentRuleLint.format_human(res; root = ROOT, io = IOContext(IOBuffer(), :color => false))
        end,
        columns,
    )
end

function corpus_agent_text(columns::Union{Nothing, Int})
    return with_columns(
        () -> begin
            res = AgentRuleLint.check(ROOT; paths = [joinpath("test", "corpus")])
            AgentRuleLint.format_agent(res; root = ROOT, io = IOContext(IOBuffer(), :color => false))
        end,
        columns,
    )
end

@testset "output width" begin
    @testset "non-TTY human output is identical across COLUMNS" begin
        outs = [corpus_human_text(c) for c in (nothing, 40, 200)]
        @test all(o -> o == outs[1], outs)
        @test !human_output_uses_box_drawing(outs[1])
    end

    @testset "agent output is identical across COLUMNS" begin
        outs = [corpus_agent_text(c) for c in (nothing, 40, 200)]
        @test all(o -> o == outs[1], outs)
    end

    @testset "corpus human respects pinned output_width" begin
        res = AgentRuleLint.check(ROOT; paths = [joinpath("test", "corpus")])
        plain = IOContext(IOBuffer(), :color => false)
        for cap in (80, 140)
            out = AgentRuleLint.format_human(res; root = ROOT, io = plain, output_width = cap)
            assert_max_textwidth(
                out,
                cap;
                skip_status_headers = true,
                skip_verdict = true,
                skip_code_gutter = true,
                gutter_underline_vs_excerpt = true,
            )
        end
    end

    @testset "non-TTY human byte match with explicit width ignores COLUMNS" begin
        res = AgentRuleLint.check(
            ROOT;
            paths = [joinpath("test", "corpus", "test_integrity_fold_budget.jl")],
        )
        plain = IOContext(IOBuffer(), :color => false)
        for cap in (80, 140)
            out_pin = AgentRuleLint.format_human(res; root = ROOT, io = plain, output_width = cap)
            out_cols = withenv("COLUMNS" => string(cap)) do
                AgentRuleLint.format_human(res; root = ROOT, io = plain, output_width = cap)
            end
            @test out_cols == out_pin
            assert_max_textwidth(
                out_pin,
                cap;
                skip_status_headers = true,
                skip_verdict = true,
                skip_code_gutter = true,
                gutter_underline_vs_excerpt = true,
            )
            @test !human_output_uses_box_drawing(out_pin)
        end
    end

    @testset "non-TTY default width matches explicit 140 off pipe" begin
        res = AgentRuleLint.check(
            ROOT;
            paths = [joinpath("test", "corpus", "test_integrity_fold_budget.jl")],
        )
        plain = IOContext(IOBuffer(), :color => false)
        out_pipe = AgentRuleLint.format_human(res; root = ROOT, io = plain)
        out_140 = AgentRuleLint.format_human(res; root = ROOT, io = plain, output_width = 140)
        @test out_pipe == out_140
    end

    @testset "long fix wraps with aligned prefix" begin
        long_fix = join(fill("word", 24), " ")
        d = AgentRuleLint.Violation(
            "project/test",
            AgentRuleLint.Origin.PROJECT,
            AgentRuleLint.Level.DENY,
            "x.jl",
            AgentRuleLint.Span(1, 1, 1, 3),
            1,
            "v1:abc",
            AgentRuleLint.ExpectStatus.NONE,
            false,
            "msg",
            "intent",
            "do_not"; fix = long_fix,
        )
        res = AgentRuleLint.CheckResult([d], true, 1, AgentRuleLint.ConfigSource(), AgentRuleLint.OutputFormat.HUMAN, 20, 0, 1)
        out = AgentRuleLint.format_human(res; root = ROOT, output_width = 32)
        lines = filter(!isempty, split(out, '\n'))
        fix_lines = filter(l -> occursin("fix:", l) || occursin("word", l), lines)
        @test length(fix_lines) >= 2
        @test all(textwidth.(fix_lines) .<= 32)
    end

    @testset "long source line excerpt in backticks" begin
        long_line = "a"^50 * "TARGET" * "z"^50
        fixture_root = mktempdir()
        rel = "tmp_human_width/x.jl"
        try
            mkpath(joinpath(fixture_root, "tmp_human_width"))
            write(joinpath(fixture_root, rel), long_line * "\n")
            d = AgentRuleLint.Violation(
                "project/test",
                AgentRuleLint.Origin.PROJECT,
                AgentRuleLint.Level.DENY,
                rel,
                AgentRuleLint.Span(1, 51, 1, 56),
                1,
                "v1:abc",
                AgentRuleLint.ExpectStatus.NONE,
                false,
                "forbidden literal matched",
                "",
                "",
            )
            res = AgentRuleLint.CheckResult([d], true, 1, AgentRuleLint.ConfigSource(), AgentRuleLint.OutputFormat.HUMAN, 20, 0, 1)
            plain = IOContext(IOBuffer(), :color => false)
            for cap in (40, 80)
                out_pipe = AgentRuleLint.format_human(res; root = fixture_root, io = plain, output_width = cap)
                out_cols = withenv("COLUMNS" => string(cap)) do
                    AgentRuleLint.format_human(res; root = fixture_root, io = plain, output_width = cap)
                end
                @test out_pipe == out_cols
                body_lines = filter(
                    l -> startswith(AgentRuleLint.strip_ansi(l), "        "),
                    split(out_pipe, '\n'; keepempty = false),
                )
                @test !isempty(body_lines)
                finding = first(body_lines)
                @test startswith(AgentRuleLint.strip_ansi(finding), "        ")
                @test textwidth(AgentRuleLint.strip_ansi(finding)) <= cap
                if cap >= 80
                    excerpt_lines = filter(l -> occursin('`', AgentRuleLint.strip_ansi(l)), body_lines)
                    @test !isempty(excerpt_lines)
                end
            end
        finally
            rm(fixture_root, recursive = true, force = true)
        end
    end

    @testset "fold-budget corpus excerpts respect diagnostic width" begin
        path = joinpath("test", "corpus", "test_integrity_fold_budget.jl")
        res = AgentRuleLint.check(ROOT; paths = [path])
        plain = IOContext(IOBuffer(), :color => false)
        for cap in (80, 140)
            out_pipe = AgentRuleLint.format_human(res; root = ROOT, io = plain, output_width = cap)
            out_cols = withenv("COLUMNS" => string(cap)) do
                AgentRuleLint.format_human(res; root = ROOT, io = plain, output_width = cap)
            end
            @test out_pipe == out_cols
            assert_max_textwidth(
                out_pipe,
                cap;
                skip_status_headers = true,
                skip_verdict = true,
            )
        end
    end

    @testset "expect_anchor_mismatch excerpt respects width" begin
        path = joinpath("test", "corpus", "expect_anchor_mismatch.jl")
        res = AgentRuleLint.check(ROOT; paths = [path])
        plain = IOContext(IOBuffer(), :color => false)
        for cap in (80, 140)
            out = AgentRuleLint.format_human(res; root = ROOT, io = plain, output_width = cap)
            assert_max_textwidth(
                out,
                cap;
                skip_status_headers = true,
                skip_verdict = true,
            )
        end
    end

    @testset "CJK fix wraps by textwidth" begin
        cjk = "日本語"^20
        d = AgentRuleLint.Violation(
            "project/test",
            AgentRuleLint.Origin.PROJECT,
            AgentRuleLint.Level.DENY,
            "x.jl",
            AgentRuleLint.Span(1, 1, 1, 1),
            1,
            "v1:x",
            AgentRuleLint.ExpectStatus.NONE,
            false,
            "msg",
            "intent",
            "do_not"; fix = cjk,
        )
        res = AgentRuleLint.CheckResult([d], true, 1, AgentRuleLint.ConfigSource(), AgentRuleLint.OutputFormat.HUMAN, 20, 0, 1)
        out = AgentRuleLint.format_human(res; root = ROOT, output_width = 24)
        fix_lines = filter(l -> occursin("fix:", l) || occursin("日本語", l), split(out, '\n'))
        @test length(fix_lines) >= 2
        @test all(textwidth.(fix_lines) .<= 24)
    end

    @testset "UTF-8 wrap and truncate at wide-character boundaries" begin
        only_wide = "🙂"^12
        line = AgentRuleLint.truncate_quoted_line("│     > ", only_wide, 10)
        @test textwidth(line) <= 10
        @test endswith(strip(line), "…")

        only_cjk = "日本語日本語日本"
        line2 = AgentRuleLint.truncate_quoted_line("> ", only_cjk, 8)
        @test textwidth(line2) <= 8
        @test endswith(strip(line2), "…")
    end

    @testset "locations are not truncated" begin
        d = AgentRuleLint.Violation(
            "project/test",
            AgentRuleLint.Origin.PROJECT,
            AgentRuleLint.Level.DENY,
            "very/long/path/under/test/corpus/example_name.jl",
            AgentRuleLint.Span(9, 9, 9, 9),
            1,
            "v1:loc",
            AgentRuleLint.ExpectStatus.NONE,
            false,
            "m",
            "",
            "",
        )
        res = AgentRuleLint.CheckResult([d], true, 1, AgentRuleLint.ConfigSource(), AgentRuleLint.OutputFormat.HUMAN, 20, 0, 1)
        loc_needle = "very/long/path/under/test/corpus/example_name.jl:9:9"
        out = AgentRuleLint.format_human(res; root = ROOT, output_width = 80)
        @test occursin(loc_needle, out)
    end

    @testset "json output unchanged" begin
        d = AgentRuleLint.Violation(
            "project/test",
            AgentRuleLint.Origin.PROJECT,
            AgentRuleLint.Level.DENY,
            "test/corpus/split_string.jl",
            AgentRuleLint.Span(1, 1, 1, 10),
            1,
            "v1:abc",
            AgentRuleLint.ExpectStatus.NONE,
            false,
            "forbidden literal matched",
            "i",
            "d",
        )
        res = AgentRuleLint.CheckResult([d], true, 1, AgentRuleLint.ConfigSource(), AgentRuleLint.OutputFormat.HUMAN, 20, 0, 1)
        js = AgentRuleLint.format_json(res)
        @test occursin("\"type\":\"header\"", replace(js, " " => ""))
        @test !occursin("…", js)
        for line in split(js, '\n'; keepempty = false)
            @test !occursin('│', line)
        end
    end

    @testset "agent HIT lines never wrap (no continuation indent)" begin
        res = AgentRuleLint.check(ROOT; paths = [joinpath("test", "corpus", "split_string.jl")])
        out = AgentRuleLint.format_agent(res; root = ROOT, io = IOBuffer())
        for line in split(out, '\n'; keepempty = false)
            occursin(r"^HIT .+ \| ", line) || continue
            @test !occursin(r"^ +", line)
        end
    end

    @testset "agent keeps path and message; caps source excerpt only" begin
        long_path = join(["segment" for _ in 1:24], "/") * ".jl"
        long_msg = "diagnostic-message-" * ('m'^180)
        d = AgentRuleLint.Violation(
            "project/test",
            AgentRuleLint.Origin.PROJECT,
            AgentRuleLint.Level.DENY,
            long_path,
            AgentRuleLint.Span(2, 2, 2, 5),
            2,
            "v1:agentmeta",
            AgentRuleLint.ExpectStatus.NONE,
            false,
            long_msg,
            "short intent",
            "short do_not",
        )
        res = AgentRuleLint.CheckResult([d], true, 1, AgentRuleLint.ConfigSource(), AgentRuleLint.OutputFormat.AGENT, 20, 0, 1)
        out = AgentRuleLint.format_agent(res; root = ROOT, io = IOBuffer())
        loc = "$long_path:2:2-2:5"
        @test occursin("RULE ", out)
        @test occursin(long_path, out)
        @test occursin(loc, out)
        @test occursin(long_msg, out)
        @test occursin("intent: short intent", out)
        @test occursin("do_not: short do_not", out)
        hit_lines = filter(l -> startswith(l, "HIT "), split(out, '\n'; keepempty = false))
        @test length(hit_lines) == 1
        @test hit_lines[1] == "HIT $loc | $long_msg"
    end

    @testset "agent caps long source excerpt with ellipsis" begin
        excerpt_cap = 24
        body = "secret"^40
        fixture_root = mktempdir()
        rel = "tmp_agent_excerpt/line.jl"
        try
            mkpath(joinpath(fixture_root, "tmp_agent_excerpt"))
            write(joinpath(fixture_root, rel), body * "\n")
            d = AgentRuleLint.Violation(
                "project/test",
                AgentRuleLint.Origin.PROJECT,
                AgentRuleLint.Level.DENY,
                rel,
                AgentRuleLint.Span(1, 1, 1, length(body)),
                1,
                "v1:snip",
                AgentRuleLint.ExpectStatus.NONE,
                false,
                "unused when snippet present",
                "",
                "",
            )
            res = AgentRuleLint.CheckResult([d], true, 1, AgentRuleLint.ConfigSource(), AgentRuleLint.OutputFormat.AGENT, 20, 0, 1)
            out = AgentRuleLint.format_agent(
                res;
                root = fixture_root,
                io = IOBuffer(),
                output_width = excerpt_cap,
            )
            hit = only(filter(l -> startswith(l, "HIT "), split(out, '\n'; keepempty = false)))
            loc = "$rel:1:1-1:$(length(body))"
            @test startswith(hit, "HIT $loc | ")
            excerpt = split(hit, " | "; limit = 2)[2]
            @test textwidth(excerpt) <= excerpt_cap
            @test endswith(excerpt, "…")
            @test excerpt != body
        finally
            rm(fixture_root; recursive = true, force = true)
        end
    end

    @testset "human pinned output_width still wraps" begin
        res = AgentRuleLint.check(ROOT; paths = [joinpath("test", "corpus", "split_string.jl")])
        out = AgentRuleLint.format_human(
            res;
            root = ROOT,
            io = IOContext(IOBuffer(), :color => false),
            output_width = 72,
        )
        assert_max_textwidth(
            out,
            72;
            skip_status_headers = true,
            skip_verdict = true,
            skip_code_gutter = true,
            gutter_underline_vs_excerpt = true,
        )
    end

    @testset "verdict stays one line at narrow width with CLI override" begin
        root = mktempdir()
        old = pwd()
        try
            v = agentrulelint_version_pin()
            cfg = joinpath(root, ".AgentRuleLint.jl.toml")
            write(
                cfg,
                """
                agentrulelint_version = \"$(v)\"
                default_format = \"human\"
                [rules.expect-audit]
                level = \"forbid\"
                on_allow_rule = \"warn\"
                [rules.unsafe-boundary]
                level = \"warn\"
                allow_modules = []
                allow_globs = []
                """,
            )
            cd(ROOT)
            res = AgentRuleLint.check(
                ROOT;
                paths = [joinpath("test", "corpus", "unsafe_allow_module.jl")],
                config_path = cfg,
                exit_severity = :forbid,
            )
            plain = IOContext(IOBuffer(), :color => false)
            narrow = AgentRuleLint.format_human(
                res;
                root = ROOT,
                io = plain,
                output_width = 40,
            )
            verdict_lines = filter(is_verdict_line, ansi_stripped_lines(narrow))
            @test length(verdict_lines) == 1
            s = verdict_lines[1]
            @test occursin("threshold forbid from --exit-severity", s)
            @test occursin("below threshold", s)
            wide = AgentRuleLint.format_human(res; root = ROOT, io = plain, output_width = 80)
            assert_max_textwidth(wide, 80; skip_status_headers = true, skip_verdict = true)
        finally
            cd(old)
            rm(root, recursive = true, force = true)
        end
    end

end
