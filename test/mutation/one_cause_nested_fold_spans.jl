include("mutation_lib.jl")

const _DETECT = _MUTATION_VERIFY_DETECTED_EXIT

run_source_mutation(;
    name = "nested folded literal spans not deduped",
    rel_path = "src/rules/project_rules.jl",
    needle = "for (byte_start, byte_end) in _dedupe_nested_byte_spans(fold_spans)",
    replacement = "for (byte_start, byte_end) in fold_spans",
    verify = root -> begin
        script = """
        using AgentRuleLint
        root = normpath(joinpath(dirname(pathof(AgentRuleLint)), ".."))
        path = joinpath("test", "corpus", "reduce_star.jl")
        res = AgentRuleLint.check(root; paths = [path])
        hits = filter(
            d -> d.rule_id == "project/no-internal-codename" && d.path == path,
            res.violations,
        )
        length(hits) >= 2 ? exit($_DETECT) : exit(0)
        """
        return mutation_verify_script(root, script; dir = root)
    end,
)
