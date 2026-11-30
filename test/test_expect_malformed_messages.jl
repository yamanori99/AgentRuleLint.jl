# Issue #249. Fails on main without clearer malformed expect messages.

const _EXPECT_ACCEPTED_FORM =
    "  accepted form: # agentrulelint-expect: <rule-id> reason=\"<why the finding is expected>\""

function _malformed_expect_golden(;
        problem::AbstractString,
        fix_rule = nothing,
        fix_reason = nothing,
        rule_ids = false,
    )
    lines = String["malformed expect comment: $problem", _EXPECT_ACCEPTED_FORM]
    if rule_ids
        push!(lines, "  rule ids: agentrulelint explain")
    elseif fix_rule !== nothing && fix_reason !== nothing
        push!(lines, "  fix: # agentrulelint-expect: $fix_rule reason=\"$fix_reason\"")
    end
    return join(lines, '\n')
end

"""Minimal copy of main-branch `parse_expect_body` messages (pre-#249)."""
function _main_branch_malformed_message(body::AbstractString)
    body = strip(body)
    prefix = "agentrulelint-expect:"
    startswith(body, prefix) || return nothing
    rest = strip(body[(length(prefix) + 1):end])
    isempty(rest) && return "empty expect"
    if match(r"^\S+\s+reason=\"\"\s*$", rest) !== nothing
        return "empty reason"
    end
    m = match(r"^(\S+)\s+reason=\"([^\"]+)\"$", rest)
    m === nothing && return "missing reason=\"...\""
    reason = m.captures[2]
    isempty(strip(String(reason))) && return "empty reason"
    return ""
end

@testset "malformed expect messages (#249)" begin
    @testset "text after a valid reason" begin
        body = "agentrulelint-expect: foo reason=\"ok\" issue=\"42\""
        p = AgentRuleLint.parse_expect_body(body)
        @test p.status == :malformed
        want = _malformed_expect_golden(;
            problem = "unexpected text after reason: issue=\"42\"",
            fix_rule = "foo",
            fix_reason = "ok",
        )
        @test p.message == want
        @test _main_branch_malformed_message(body) == "missing reason=\"...\""
    end

    @testset "extra key after reason (issue example)" begin
        body = "agentrulelint-expect: foo reason=\"ok\" extra=1"
        p = AgentRuleLint.parse_expect_body(body)
        want = _malformed_expect_golden(;
            problem = "unexpected text after reason: extra=1",
            fix_rule = "foo",
            fix_reason = "ok",
        )
        @test p.message == want
        @test _main_branch_malformed_message(body) == "missing reason=\"...\""
    end

    @testset "no reason" begin
        body = "agentrulelint-expect: silent-catch"
        p = AgentRuleLint.parse_expect_body(body)
        want = _malformed_expect_golden(problem = "no reason given")
        @test p.message == want
        @test _main_branch_malformed_message(body) == "missing reason=\"...\""
        @test !occursin("\n  fix:", p.message)
    end

    @testset "empty reason" begin
        body = "agentrulelint-expect: foo reason=\"\""
        p = AgentRuleLint.parse_expect_body(body)
        want = _malformed_expect_golden(
            problem = "reason is empty; say why this finding is expected",
        )
        @test p.message == want
        @test _main_branch_malformed_message(body) == "empty reason"
        @test !occursin("\n  fix:", p.message)
    end

    @testset "whitespace-only reason" begin
        body = "agentrulelint-expect: foo reason=\"   \""
        p = AgentRuleLint.parse_expect_body(body)
        want = _malformed_expect_golden(
            problem = "reason is empty; say why this finding is expected",
        )
        @test p.message == want
        @test _main_branch_malformed_message(body) == "empty reason"
    end

    @testset "no rule id before reason" begin
        body = "agentrulelint-expect: reason=\"ok\""
        p = AgentRuleLint.parse_expect_body(body)
        want = _malformed_expect_golden(
            problem = "no rule id before reason",
            rule_ids = true,
        )
        @test p.message == want
        @test _main_branch_malformed_message(body) == "missing reason=\"...\""
    end

    @testset "wrong key order" begin
        body = "agentrulelint-expect: foo issue=\"42\" reason=\"ok\""
        p = AgentRuleLint.parse_expect_body(body)
        want = _malformed_expect_golden(;
            problem = "reason must come right after the rule id, and nothing may follow it",
            fix_rule = "foo",
            fix_reason = "ok",
        )
        @test p.message == want
        @test _main_branch_malformed_message(body) == "missing reason=\"...\""
    end

    @testset "fix line only with rule id and non-empty reason from input" begin
        inputs = String[
            "agentrulelint-expect: silent-catch",
            "agentrulelint-expect: foo reason=\"\"",
            "agentrulelint-expect: reason=\"ok\"",
            "agentrulelint-expect: foo reason=\"   \"",
            "agentrulelint-expect:",
        ]
        for body in inputs
            p = AgentRuleLint.parse_expect_body(body)
            @test p !== nothing
            @test p.status == :malformed
            @test !occursin("\n  fix:", p.message)
        end
    end

    @testset "malformed expects do not suppress findings" begin
        body = "agentrulelint-expect: project/no-internal-codename reason=\"ok\" issue=\"42\""
        @test isempty(AgentRuleLint.extract_expect_lines_text("# $body\nx = 1\n"))
        src = """
        # agentrulelint-expect: project/no-internal-codename reason="ok" issue="42"
        x = 1
        """
        diags = [
            AgentRuleLint.Violation(
                "project/no-internal-codename",
                AgentRuleLint.Origin.PROJECT,
                AgentRuleLint.Level.DENY,
                "hit.jl",
                AgentRuleLint.Span(2, 1, 2, 5),
                2,
                "",
                AgentRuleLint.ExpectStatus.NONE,
                false,
                "hit",
                "",
                "",
            ),
        ]
        expects = AgentRuleLint.extract_expect_lines_text(src)
        used = AgentRuleLint.apply_expect_suppression!(diags, expects, src)
        @test isempty(used)
        @test !diags[1].suppressed
    end

    @testset "mutation verify helpers are not Pkg.test files" begin
        verify_files = String[
            "mutation_verify_expect_trailing_wellformed.jl",
            "mutation_verify_expect_single_message.jl",
            "mutation_verify_expect_fix_without_reason.jl",
        ]
        include(joinpath(@__DIR__, "shard_select.jl"))
        discovered = discover_pkg_test_names(@__DIR__)
        for fname in verify_files
            path = joinpath(@__DIR__, fname)
            @test isfile(path)
            @test !startswith(fname, "test_")
            stem = fname[1:(end - 3)]
            @test !(stem in discovered)
        end
    end
end
