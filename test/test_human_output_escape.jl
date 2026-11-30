# Human/agent output: visible control escapes, cap excludes needs-approval (#110 follow-up).

function _fake_verdict_prefix_lines(out::AbstractString)
    lines = split(chomp(out), '\n'; keepempty = true)
    isempty(lines) && return String[]
    bad = String[]
    for ln in lines[1:(end - 1)]
        plain = AgentRuleLint.strip_ansi(strip(ln))
        (startswith(plain, "PASSED") || startswith(plain, "FAILED")) && push!(bad, plain)
    end
    return bad
end

function _layout_violation_esc(;
        rule_id = "test-integrity",
        path = "test/corpus/x.jl",
        message = "msg",
        disposition = AgentRuleLint.FindingDisposition.MUST_FIX,
        fix = "",
        diff_preview = "",
        line = 1,
        span_col = 5,
    )
    return AgentRuleLint.Violation(
        rule_id,
        AgentRuleLint.Origin.AGENTRULELINT,
        AgentRuleLint.Level.DENY,
        path,
        AgentRuleLint.Span(line, 1, line, span_col),
        line,
        "",
        AgentRuleLint.ExpectStatus.NONE,
        false,
        message,
        "intent",
        "do_not",
        disposition;
        fix = fix,
        diff_preview = diff_preview,
    )
end

function _escape_check_result(vs; exit_code = 1)
    return AgentRuleLint.CheckResult(
        vs,
        true,
        exit_code,
        AgentRuleLint.ConfigSource(),
        AgentRuleLint.OutputFormat.HUMAN,
        20,
        0,
        length(vs),
    )
end

@testset "human output escape and caps" begin
    io = IOContext(IOBuffer(), :color => false)

    @testset "human_output_lines splits before escape" begin
        @test AgentRuleLint.human_output_lines("a\nb") == ["a", "b"]
        @test AgentRuleLint.human_output_lines("x\ty") == ["x\\ty"]
        out = AgentRuleLint.human_output_lines("only")
        @test out == ["only"]
    end

    @testset "escape_human_output_text control classes" begin
        @test AgentRuleLint.escape_human_output_text("\t") == "\\t"
        @test AgentRuleLint.escape_human_output_text("\e") == "\\e"
        @test AgentRuleLint.escape_human_output_text("\x0b") == "\\x0b"
        @test AgentRuleLint.escape_human_output_text("\x0c") == "\\x0c"
        @test AgentRuleLint.escape_human_output_text("\u0085") == "\\x85"
        @test AgentRuleLint.escape_human_output_text("\u2028") == "\\u2028"
        @test AgentRuleLint.escape_human_output_text("\u2029") == "\\u2029"
        @test AgentRuleLint.escape_human_output_text("\u202e") == "\\u202e"
        @test AgentRuleLint.escape_human_output_text("\u200e") == "\\u200e"
        @test AgentRuleLint.escape_human_output_text("\u200f") == "\\u200f"
        @test AgentRuleLint.escape_human_output_text("\u061c") == "\\u061c"
        @test AgentRuleLint.escape_human_output_text("\u2066x\u2069") == "\\u2066x\\u2069"
        @test AgentRuleLint.escape_human_output_text("漢字🙂") == "漢字🙂"
        osc = "\e]8;;https://x.example\e\\"
        @test !occursin('\e', AgentRuleLint.escape_human_output_text(osc))
        @test occursin("\\e", AgentRuleLint.escape_human_output_text(osc))
    end

    @testset "excerpt controls print escapes; no fake verdict lines" begin
        dir = mktempdir()
        rel = "ctrl.jl"
        abs = joinpath(dir, rel)
        write(abs, "\e[31mPASSED\e[0m = 1")
        d = _layout_violation_esc(path = rel, line = 1, span_col = 8)
        res = _escape_check_result([d])
        out = AgentRuleLint.format_human(res; root = dir, io = io, output_width = 200)
        @test !occursin('\e', out)
        @test occursin("`\\e[31mPAS`", out)
        @test isempty(_fake_verdict_prefix_lines(out))
        lines = split(chomp(out), '\n')
        @test startswith(strip(lines[end]), "FAILED (exit")
    end

    @testset "path newline and ESC on one escaped line" begin
        bad_path = "evil\e\nfake.jl"
        d = _layout_violation_esc(path = bad_path, line = 1, span_col = 5)
        res = _escape_check_result([d])
        out = AgentRuleLint.format_human(res; root = ROOT, io = io, output_width = 200)
        @test occursin("\\e", out)
        @test occursin("\\n", out)
        path_lines = filter(l -> occursin("evil", l), split(out, '\n'))
        @test length(path_lines) == 1
        @test !occursin("\nfake", out)
    end

    @testset "250 must-fix plus one needs-approval: approval section present" begin
        vs = AgentRuleLint.Violation[]
        preview = "@@ -1 +1 @@\n-old\n+new"
        for i in 1:250
            push!(
                vs,
                _layout_violation_esc(
                    path = "test/corpus/cap_$i.jl",
                    message = "hit $i",
                    line = 1,
                ),
            )
        end
        push!(
            vs,
            _layout_violation_esc(
                rule_id = "protected-paths",
                path = "owned/secret.txt",
                message = "protected path changed; changed lines 1 (+1 -0)",
                disposition = AgentRuleLint.FindingDisposition.NEEDS_HUMAN_APPROVAL,
                diff_preview = preview,
            ),
        )
        res = _escape_check_result(vs)
        out = AgentRuleLint.format_human(res; root = ROOT, io = io)
        @test occursin("Needs approval:", out)
        @test occursin("owned/secret.txt", out)
        @test occursin("-old", out)
        @test occursin("+new", out)
        @test occursin("(50 finding locations omitted; display cap 200)", out)
    end

    @testset "truncated excerpt retains closing backtick" begin
        dir = mktempdir()
        rel = "wide.jl"
        body = "xxxxx = " * "y"^80
        write(joinpath(dir, rel), body)
        d = _layout_violation_esc(path = rel, line = 1, span_col = length(body))
        res = _escape_check_result([d])
        out = AgentRuleLint.format_human(res; root = dir, io = io, output_width = 40)
        excerpt_lines = filter(l -> occursin('`', l), split(out, '\n'))
        @test !isempty(excerpt_lines)
        for ln in excerpt_lines
            occursin('`', ln) || continue
            cnt = count(==('`'), ln)
            @test iseven(cnt)
            @test endswith(strip(ln), "`")
        end
    end

    @testset "CLI printed human text" begin
        root = mktempdir()
        rel = joinpath("test", "corpus", "evil\ecli.jl")
        mkpath(dirname(joinpath(root, rel)))
        write(joinpath(root, rel), "@test 1 == 1\n")
        v = AgentRuleLint.AGENTRULELINT_VERSION
        write(
            joinpath(root, AgentRuleLint.CONFIG_FILENAME),
            "agentrulelint_version = \"$(v.major).$(v.minor)\"\n",
        )
        out_path = joinpath(root, "out.txt")
        orig = pwd()
        code = 2
        try
            cd(root)
            code = AgentRuleLint.cli_main(
                [
                    "check",
                    rel,
                    "--format",
                    "human",
                    "--output",
                    out_path,
                ],
            )
        finally
            cd(orig)
        end
        @test code == 1
        printed = read(out_path, String)
        @test occursin("evil\\ecli.jl", printed)
        @test isempty(_fake_verdict_prefix_lines(printed))
    end
end
