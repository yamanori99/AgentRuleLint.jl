include("mutation_lib.jl")

const _DETECT = _MUTATION_VERIFY_DETECTED_EXIT

run_source_mutation(;
    name = "expect extraction falls back to text scan on parsed Julia",
    rel_path = "src/runner.jl",
    needle = "        extract_expect_lines(parsed.normalized, tree)",
    replacement = "        extract_expect_lines_text(parsed.normalized)",
    verify = root -> begin
        script = """
        using AgentRuleLint
        tmp = mktempdir()
        rel = "s.jl"
        write(joinpath(tmp, rel), "s = \\\"# agentrulelint-expect: silent-catch reason=\\\\\\\"x\\\\\\\"\\\"\\\\n\\")
        res = AgentRuleLint.check(tmp; paths = [rel])
        ea = filter(d -> d.rule_id == "expect-audit", res.violations)
        isempty(ea) || exit($_DETECT)
        exit(0)
        """
        return mutation_verify_script(root, script; dir = root)
    end,
)
