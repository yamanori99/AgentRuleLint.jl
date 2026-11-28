include("mutation_lib.jl")

const _DETECT = _MUTATION_VERIFY_DETECTED_EXIT

run_source_mutation(;
    name = "parser header reports running Julia VERSION",
    rel_path = "src/syntax/parser.jl",
    needle = "    return \"JuliaSyntax@\$ver+\$suffix\"",
    replacement = "    return \"JuliaSyntax@\$(VERSION.major).\$(VERSION.minor)\"",
    verify = root -> begin
        script = """
        using AgentRuleLint
        p = AgentRuleLint.parser_rev_string()
        mm = "\$(VERSION.major).\$(VERSION.minor)"
        (p == "JuliaSyntax@\$mm" || p == "JuliaSyntax@\$mm+unknown") && exit($_DETECT)
        occursin("+", p) || exit($_DETECT)
        """
        return mutation_verify_script(root, script; dir = root)
    end,
)
