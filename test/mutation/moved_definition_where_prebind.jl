include("mutation_lib.jl")

run_source_mutation(;
    name = "moved-definition where type params need prebind",
    rel_path = "src/syntax/definition_compare.jl",
    needle = "pk == \"where\" && _prebind_where_type_params!(node, pos, src, ctx)",
    replacement = "# where prebind disabled",
    verify = root -> begin
        cmd = _julia_project_cmd(
            root,
            "-e",
            raw"""
            using AgentRuleLint
            fp(s) = begin
                t = AgentRuleLint.parse_source(s)
                d = AgentRuleLint.collect_toplevel_definitions(t, AgentRuleLint.normalize_source(s))
                AgentRuleLint.definition_fingerprint(d[1])
            end
            a = "function f(x::T) where {T}\n    return x + T\nend"
            b = "function f(x::U) where {U}\n    return x + U\nend"
            exit(fp(a) == fp(b) ? 0 : 2)
            """,
        )
        return detector_disabled(cmd; dir = root)
    end,
)