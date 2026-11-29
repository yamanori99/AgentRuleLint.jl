include("mutation_lib.jl")

const _DETECT = _MUTATION_VERIFY_DETECTED_EXIT

run_source_mutation(;
    name = "expect anchor mismatch still emits unused expect",
    rel_path = "src/expect.jl",
    needle = "        _placement_subsumes_unused(prior, path, ex.line) && continue",
    replacement = "        false && continue",
    verify = root -> begin
        script = """
        using AgentRuleLint
        root = normpath(joinpath(dirname(pathof(AgentRuleLint)), ".."))
        path = joinpath("test", "corpus", "expect_anchor_mismatch.jl")
        res = AgentRuleLint.check(root; paths = [path])
        ea = filter(d -> d.rule_id == "expect-audit" && d.path == path, res.violations)
        if length(ea) >= 2 && any(d -> d.message == "unused expect", ea)
            exit($_DETECT)
        end
        exit(0)
        """
        return mutation_verify_script(root, script; dir = root)
    end,
)
