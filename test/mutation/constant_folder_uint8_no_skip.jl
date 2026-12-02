include("mutation_lib.jl")

run_source_mutation(;
    name = "constant folder uint8 children fail closed",
    rel_path = "src/syntax/constant_folder.jl",
    needle = "b === nothing && return nothing",
    replacement = "b === nothing && continue",
    verify = root -> begin
        script = join(
            [
                "using AgentRuleLint",
                "src = \"x = String([0x4d, foo])\\n\"",
                "tree = AgentRuleLint.parse_source(src; syntax_version = VERSION)",
                "vals = [f.value for f in AgentRuleLint.collect_folded_string_exprs(tree, src).folds]",
                "partial = \"M\" in vals",
                "exit(partial ? $(_MUTATION_VERIFY_DETECTED_EXIT) : 0)",
            ],
            '\n',
        )
        return mutation_verify_script(root, script; dir = root)
    end,
)
