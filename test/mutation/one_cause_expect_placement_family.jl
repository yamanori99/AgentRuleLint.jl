include("mutation_lib.jl")

const _DETECT = _MUTATION_VERIFY_DETECTED_EXIT

run_source_mutation(;
    name = "expect placement family dedupe disabled",
    rel_path = "src/expect.jl",
    needle = "return dedupe_expect_audit_placement_family!(diags)",
    replacement = "return diags",
    replace_count = 2,
    verify = root -> begin
        script = """
        using AgentRuleLint
        tmp = mktempdir()
        rel = "mc.jl"
        write(
            joinpath(tmp, rel),
            "foo(\\n    # agentrulelint-expect: silent-catch reason=\\\"bad\\\"\\n    1,\\n)\\n",
        )
        res = AgentRuleLint.check(tmp; paths = [rel])
        ea = filter(d -> d.rule_id == "expect-audit", res.violations)
        if length(ea) >= 2 &&
           any(d -> d.message == "expect inside multiline call arguments", ea) &&
           any(d -> d.message == "expect not anchored to rule target syntax", ea)
            exit($_DETECT)
        end
        exit(0)
        """
        return mutation_verify_script(root, script; dir = root)
    end,
)
