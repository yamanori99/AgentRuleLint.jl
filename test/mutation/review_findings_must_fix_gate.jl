include("mutation_lib.jl")

run_source_mutation(;
    name = "approval-by-review cannot defer must-fix findings",
    rel_path = "src/review_findings.jl",
    needle = "    approval_by_review && d.disposition == FindingDisposition.NEEDS_HUMAN_APPROVAL && return false",
    replacement = "    approval_by_review && d.disposition != FindingDisposition.INFORMATION && return false",
    verify = root -> begin
        script = """
        using AgentRuleLint
        rel = joinpath("test", "corpus", "test_integrity_fold_budget.jl")
        r = AgentRuleLint.check($(repr(root)); paths=[rel], approval_by_review=true)
        exit(r.exit_code == 0 ? 42 : 0)
        """
        cmd = _julia_project_cmd(root, "-e", script)
        return mutation_verify_detected(cmd; dir = root)
    end,
)
