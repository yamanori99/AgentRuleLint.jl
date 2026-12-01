include("mutation_lib.jl")

run_source_mutation(;
    name = "constant folder HexInt in String([...])",
    rel_path = "src/syntax/constant_folder.jl",
    needle = "kind(c) in (KInteger, KHexInt) || return nothing",
    replacement = "kind(c) == KInteger || return nothing",
    verify = root -> begin
        script = join(
            [
                "using AgentRuleLint",
                "path = joinpath(\"test\", \"corpus\", \"fold_string_hex_mark.jl\")",
                "src = read(path, String)",
                "tree = AgentRuleLint.parse_source(src; syntax_version = VERSION)",
                "vals = [f.value for f in AgentRuleLint.collect_folded_string_exprs(tree, src).folds]",
                "ok = \"MARK\" in vals",
                "exit(ok ? 0 : $(_MUTATION_VERIFY_DETECTED_EXIT))",
            ],
            '\n',
        )
        return mutation_verify_script(root, script; dir = root)
    end,
)
