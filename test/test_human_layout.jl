# Human layout goldens (#110 PR 1). Fails on main without the new formatter.

const HUMAN_LAYOUT_GOLDEN_DIR = joinpath(@__DIR__, "goldens", "human_layout")

function _layout_violation(;
        rule_id = "test-integrity",
        path = "test/corpus/x.jl",
        message = "msg",
        disposition = AgentRuleLint.FindingDisposition.MUST_FIX,
        fix = "Restore an assertion that exercises the code under test; fix the implementation, not the test.",
        diff_preview = "",
        line = 1,
    )
    return AgentRuleLint.Violation(
        rule_id,
        AgentRuleLint.Origin.AGENTRULELINT,
        AgentRuleLint.Level.DENY,
        path,
        AgentRuleLint.Span(line, 1, line, 5),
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

function _layout_result(vs; exit_code = 1, approval_by_review = false)
    return AgentRuleLint.CheckResult(
        vs,
        true,
        exit_code,
        AgentRuleLint.ConfigSource(),
        AgentRuleLint.OutputFormat.HUMAN,
        20,
        0,
        length(vs);
        approval_by_review = approval_by_review,
    )
end

function _write_layout_golden(name::AbstractString, text::AbstractString)
    path = joinpath(HUMAN_LAYOUT_GOLDEN_DIR, name)
    write(path, _golden_normalize_text(text))
    return path
end

function _assert_layout_golden(name::AbstractString, text::AbstractString)
    want = read(joinpath(HUMAN_LAYOUT_GOLDEN_DIR, name), String)
    @test _golden_normalize_text(text) == want
    return nothing
end

@testset "human layout goldens" begin
    io = IOContext(IOBuffer(), :color => false)

    @testset "no box drawing or logging frame" begin
        res = AgentRuleLint.check(ROOT; paths = [joinpath("test", "corpus", "split_string.jl")])
        out = AgentRuleLint.format_human(res; root = ROOT, io = io)
        @test !human_output_uses_box_drawing(out)
        @test occursin("AgentRuleLint v", out)
        @test !occursin("intent:", out)
        @test !occursin("do_not:", out)
        @test !startswith(out, "Summary:")
    end

    @testset "no findings" begin
        res = _layout_result(AgentRuleLint.Violation[]; exit_code = 0)
        out = AgentRuleLint.format_human(res; root = ROOT, io = io)
        _assert_layout_golden("no_findings.txt", out)
        @test endswith(strip(out), "PASSED (exit 0): no findings")
        @test occursin("AgentRuleLint v", out)
    end

    @testset "one finding" begin
        d = _layout_violation(message = "trivial @test true")
        res = _layout_result([d])
        out = AgentRuleLint.format_human(res; root = ROOT, io = io)
        _assert_layout_golden("one_finding.txt", out)
        @test occursin("fix:", out)
        @test occursin("Explain one finding:", out)
    end

    @testset "many rules" begin
        vs = [
            _layout_violation(
                rule_id = "silent-catch",
                message = "swallow",
                path = "src/a.jl",
                fix = "Catch only the expected exception type; rethrow() otherwise.",
            ),
            _layout_violation(
                rule_id = "expect-audit",
                message = "unused expect",
                path = "test/corpus/y.jl",
                fix = "Place the expect on its anchor line with a non-empty reason, or remove it.",
            ),
        ]
        res = _layout_result(vs)
        out = AgentRuleLint.format_human(res; root = ROOT, io = io)
        _assert_layout_golden("many_rules.txt", out)
        @test occursin("silent-catch", out)
        @test occursin("expect-audit", out)
    end

    @testset "many findings cap" begin
        vs = AgentRuleLint.Violation[]
        for i in 1:205
            push!(
                vs,
                _layout_violation(
                    path = "test/corpus/cap_$i.jl",
                    message = "hit $i",
                    line = 1,
                ),
            )
        end
        res = _layout_result(vs)
        out = AgentRuleLint.format_human(res; root = ROOT, io = io)
        _assert_layout_golden("many_findings.txt", out)
        lines = split(strip(out), '\n')
        @test length(lines) >= 3
        @test occursin("display cap 200", out)
        tail = join(lines[max(1, end - 2):end], '\n')
        @test occursin("Explain one finding:", tail)
        @test occursin("FAILED (exit", tail)
        @test occursin("test-integrity", tail)
    end

    @testset "mixed dispositions" begin
        vs = [
            _layout_violation(rule_id = "test-integrity", message = "must"),
            _layout_violation(
                rule_id = "protected-paths",
                message = "protected path changed; changed lines 1 (+1 -0)",
                disposition = AgentRuleLint.FindingDisposition.NEEDS_HUMAN_APPROVAL,
                fix = "",
                path = ".JETLSConfig.toml",
            ),
        ]
        res = _layout_result(vs; approval_by_review = true)
        out = AgentRuleLint.format_human(res; root = ROOT, io = io)
        _assert_layout_golden("mixed_dispositions.txt", out)
        @test occursin("Must fix:", out)
        @test occursin("Needs approval:", out)
        @test occursin("Do not edit protected files", out)
        tail = join(split(strip(out), '\n')[max(1, end - 2):end], '\n')
        @test occursin("FAILED (exit", tail)
        @test occursin("protected-paths", tail)
    end

    @testset "excerpt on every finding line" begin
        paths = (
            joinpath("test", "corpus", "split_string.jl"),
            joinpath("test", "corpus", "block_expect.jl"),
            joinpath("test", "corpus", "expect_blank_line.jl"),
            joinpath("test", "corpus", "expect_anchor_mismatch.jl"),
        )
        vs = [_layout_violation(path = p, line = 1, message = "detail $p") for p in paths]
        res = _layout_result(vs)
        out = AgentRuleLint.format_human(res; root = ROOT, io = io)
        loc_lines = filter(l -> startswith(l, "        test/corpus/"), split(out, '\n'; keepempty = false))
        @test length(loc_lines) == 4
        with_ticks = count(l -> occursin('`', l), loc_lines)
        @test with_ticks == 4
        rule_headers = filter(l -> startswith(l, "  test-integrity ("), split(out, '\n'; keepempty = false))
        @test length(rule_headers) == 1
    end

    @testset "one group per rule when details differ" begin
        vs = [
            _layout_violation(
                rule_id = "unsafe-boundary",
                fix = "Replace with a safe equivalent.",
                message = "runtime eval (eval)",
                path = "src/a.jl",
                line = 1,
            ),
            _layout_violation(
                rule_id = "unsafe-boundary",
                fix = "Replace with a safe equivalent.",
                message = "runtime eval (Core.eval)",
                path = "src/b.jl",
                line = 2,
            ),
            _layout_violation(
                rule_id = "unsafe-boundary",
                fix = "Replace with a safe equivalent.",
                message = "unsafe_* call (unsafe_load)",
                path = "src/c.jl",
                line = 3,
            ),
            _layout_violation(
                rule_id = "unsafe-boundary",
                fix = "Replace with a safe equivalent.",
                message = "unsafe boundary escape (@inbounds)",
                path = "src/d.jl",
                line = 4,
            ),
        ]
        res = _layout_result(vs)
        out = AgentRuleLint.format_human(res; root = ROOT, io = io)
        headers = filter(l -> startswith(l, "  unsafe-boundary ("), split(out, '\n'; keepempty = false))
        @test length(headers) == 1
        @test occursin("unsafe-boundary (4): runtime eval, unsafe_* call, or boundary-escape macro", out)
        @test occursin("runtime eval (eval)", out)
        @test occursin("runtime eval (Core.eval)", out)
        @test occursin("unsafe_* call (unsafe_load)", out)
        @test occursin("unsafe boundary escape (@inbounds)", out)
        fix_lines = count(l -> startswith(l, "  fix:"), split(out, '\n'; keepempty = false))
        @test fix_lines == 1
    end

    @testset "approval by review only" begin
        preview = "@@ -1 +1 @@\n-old\n+new"
        d = _layout_violation(
            rule_id = "protected-paths",
            message = "protected path changed; changed lines 1 (+1 -0)",
            disposition = AgentRuleLint.FindingDisposition.NEEDS_HUMAN_APPROVAL,
            fix = "",
            path = "docs/owned.txt",
            diff_preview = preview,
        )
        res = _layout_result([d]; exit_code = 0, approval_by_review = true)
        out = AgentRuleLint.format_human(res; root = ROOT, io = io)
        _assert_layout_golden("approval_review_only.txt", out)
        @test occursin("-old", out)
        lines = split(strip(out), '\n'; keepempty = false)
        verdict = lines[end]
        @test startswith(verdict, "PASSED (exit 0):")
        @test occursin("ask 1 (protected-paths 1)", verdict)
        @test occursin("Do not edit protected files", verdict)
        tail = join(lines[max(1, end - 2):end], '\n')
        @test occursin("Explain one finding:", tail)
        @test !occursin("()", verdict)
    end

    @testset "protected diff preview" begin
        preview = "@@ -1,2 +1,2 @@\n-line2\n+changed"
        d = _layout_violation(
            rule_id = "protected-paths",
            message = "protected; changed lines 2 (+1 -1), +3 more",
            disposition = AgentRuleLint.FindingDisposition.NEEDS_HUMAN_APPROVAL,
            fix = "",
            path = ".JETLSConfig.toml",
            diff_preview = preview,
        )
        res = _layout_result([d])
        out = AgentRuleLint.format_human(res; root = ROOT, io = io)
        _assert_layout_golden("protected_diff.txt", out)
        @test occursin("@@", out)
        @test occursin("+changed", out)
        @test occursin("(3 more hunks)", out)
    end

    @testset "malformed expect multiline detail" begin
        res = AgentRuleLint.check(ROOT; paths = [joinpath("test", "corpus", "expect_empty_reason.jl")])
        out = AgentRuleLint.format_human(res; root = ROOT, io = io, output_width = 120)
        @test occursin("reason is empty", out)
        @test occursin("accepted form:", out)
        @test !occursin("malformed expect comment: reason…", out)
        lines = split(out, '\n'; keepempty = false)
        prob = filter(l -> occursin("malformed expect comment:", l), lines)
        acc = filter(l -> occursin("accepted form:", l), lines)
        @test length(prob) >= 1 && length(acc) >= 1
        @test startswith(first(prob), "          ")
        @test startswith(first(acc), "          ")
        @test prob != acc
    end
end

@testset "RuleDef fix registration" begin
    for def in AgentRuleLint.RULE_DEFS
        @test def.fix isa String
    end
end
