include("mutation_lib.jl")

run_source_mutation(;
    name = "constant folder raw literal leaf (fail-open)",
    rel_path = "src/syntax/constant_folder.jl",
    needle = "part = _decode_julia_literal_leaf(c, src, p, budget)",
    replacement = "part = _node_text(src, p, c)",
    verify = root -> begin
        script = join(
            [
                "using AgentRuleLint",
                "corpus = joinpath(\"test\", \"corpus\", \"fold_char_star_mark.jl\")",
                "v = AgentRuleLint.AGENTRULELINT_VERSION",
                "ver = string(v.major, \".\", v.minor)",
                "cfg = \"agentrulelint_version = \\\"\" * ver * \"\\\"\\n\\n[[project_rules]]\\nid = \\\"mark-fold\\\"\\nlevel = \\\"deny\\\"\\npaths = [\\\"**\\\"]\\nforbid_literals = [\\\"MARK\\\"]\\nintent = \\\"\\\"\\ndo_not = \\\"\\\"\\n\"",
                "write(\".AgentRuleLint.jl.toml\", cfg)",
                "res = AgentRuleLint.check(\".\"; paths = [corpus])",
                "hits = filter(d -> d.rule_id == \"project/mark-fold\" && d.message == \"forbidden literal matched (folded)\", res.violations)",
                "ok = !isempty(hits)",
                "exit(ok ? 0 : $(_MUTATION_VERIFY_DETECTED_EXIT))",
            ],
            '\n',
        )
        return mutation_verify_script(root, script; dir = root)
    end,
)
