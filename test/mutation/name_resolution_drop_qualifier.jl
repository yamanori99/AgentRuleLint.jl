include("mutation_lib.jl")

const _DETECT = _MUTATION_VERIFY_DETECTED_EXIT

run_source_mutation(;
    name = "name_resolution drops module qualifier on qualified macros",
    rel_path = "src/syntax/name_resolution.jl",
    needle = "push!(quals, _syntax_ident_leaf(cc, src, cpp))",
    replacement = "continue",
    verify = root -> begin
        script = """
        using AgentRuleLint
        root = normpath(joinpath(dirname(pathof(AgentRuleLint)), ".."))
        path = joinpath("test", "corpus", "unsafe_assume_effects_macro.jl")
        res = AgentRuleLint.check(root; paths = [path])
        hits = filter(
            d -> d.rule_id == "unsafe-boundary" && occursin("Base.@assume_effects", d.message),
            res.violations,
        )
        isempty(hits) ? exit($_DETECT) : exit(0)
        """
        return mutation_verify_script(root, script; dir = root)
    end,
)
