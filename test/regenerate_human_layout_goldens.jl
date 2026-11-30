# Regenerate test/goldens/human_layout/* and test/fixtures/human_output_golden.txt.
# Run: JULIA_LOAD_PATH="@:@stdlib" julia +1.13 --startup-file=no --project=. test/regenerate_human_layout_goldens.jl

using AgentRuleLint

const TEST_DIR = @__DIR__
const ROOT = dirname(TEST_DIR)
const LAYOUT_DIR = joinpath(ROOT, "test", "goldens", "human_layout")
const FIXTURE_PATH = joinpath(ROOT, "test", "fixtures", "human_output_golden.txt")
const HUMAN_GOLDEN_CS =
    AgentRuleLint.ConfigSource(AgentRuleLint.ConfigSourceKind.GIT_REF, "", "origin/main", "9f2c1a4e")

include(joinpath(TEST_DIR, "golden_test_helpers.jl"))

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
    write(joinpath(LAYOUT_DIR, name), _golden_normalize_text(text))
    return nothing
end

function human_fixture_result(paths::Vector{String})
    res = AgentRuleLint.check(ROOT; paths = paths)
    return AgentRuleLint.CheckResult(
        res.violations,
        res.complete,
        res.exit_code,
        HUMAN_GOLDEN_CS,
        res.default_format,
        res.max_hits_per_rule,
        res.suppressed_count,
        res.violation_count;
        ceilings = res.ceilings,
    )
end

function main()
    io = IOContext(IOBuffer(), :color => false)

    _write_layout_golden(
        "no_findings.txt",
        AgentRuleLint.format_human(_layout_result(AgentRuleLint.Violation[]; exit_code = 0); root = ROOT, io = io),
    )
    _write_layout_golden(
        "one_finding.txt",
        AgentRuleLint.format_human(
            _layout_result([_layout_violation(message = "trivial @test true")]);
            root = ROOT,
            io = io,
        ),
    )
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
    _write_layout_golden(
        "many_rules.txt",
        AgentRuleLint.format_human(_layout_result(vs); root = ROOT, io = io),
    )
    vs = [_layout_violation(path = "test/corpus/cap_$i.jl", message = "hit $i", line = 1) for i in 1:205]
    _write_layout_golden(
        "many_findings.txt",
        AgentRuleLint.format_human(_layout_result(vs); root = ROOT, io = io),
    )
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
    _write_layout_golden(
        "mixed_dispositions.txt",
        AgentRuleLint.format_human(_layout_result(vs; approval_by_review = true); root = ROOT, io = io),
    )
    d = _layout_violation(
        rule_id = "protected-paths",
        message = "protected path changed; changed lines 1 (+1 -0)",
        disposition = AgentRuleLint.FindingDisposition.NEEDS_HUMAN_APPROVAL,
        fix = "",
        path = "docs/owned.txt",
        diff_preview = "@@ -1 +1 @@\n-old\n+new",
    )
    _write_layout_golden(
        "approval_review_only.txt",
        AgentRuleLint.format_human(_layout_result([d]; exit_code = 0, approval_by_review = true); root = ROOT, io = io),
    )
    d = _layout_violation(
        rule_id = "protected-paths",
        message = "protected; changed lines 2 (+1 -1), +3 more",
        disposition = AgentRuleLint.FindingDisposition.NEEDS_HUMAN_APPROVAL,
        fix = "",
        path = ".JETLSConfig.toml",
        diff_preview = "@@ -1,2 +1,2 @@\n-line2\n+changed",
    )
    _write_layout_golden(
        "protected_diff.txt",
        AgentRuleLint.format_human(_layout_result([d]); root = ROOT, io = io),
    )

    paths = [joinpath("test", "corpus", "block_expect.jl"), joinpath("test", "corpus", "split_string.jl")]
    out = AgentRuleLint.format_human(human_fixture_result(paths); root = ROOT, io = io, output_width = 100)
    write(FIXTURE_PATH, _golden_normalize_text(out))

    println("regenerated human_layout goldens under ", LAYOUT_DIR)
    println("regenerated ", FIXTURE_PATH)
    return nothing
end

main()
