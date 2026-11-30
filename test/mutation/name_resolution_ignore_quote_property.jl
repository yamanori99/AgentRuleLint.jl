include("mutation_lib.jl")

const _DETECT = _MUTATION_VERIFY_DETECTED_EXIT

run_source_mutation(;
    name = "name_resolution ignores quoted property callees",
    rel_path = "src/syntax/name_resolution.jl",
    needle = "        elseif kind(c) == KQuote\n            push!(parts, _syntax_quote_symbol_leaf(c, src, cp))",
    replacement = "        elseif false && kind(c) == KQuote\n            push!(parts, _syntax_quote_symbol_leaf(c, src, cp))",
    verify = root -> begin
        script = """
        using AgentRuleLint
        root = normpath(joinpath(dirname(pathof(AgentRuleLint)), ".."))
        path = joinpath("test", "corpus", "name_resolution_calls.jl")
        dir = mktempdir()
        try
            write(joinpath(dir, ".AgentRuleLint.jl.toml"), read(joinpath(root, ".AgentRuleLint.jl.toml"), String))
            mkpath(joinpath(dir, "test", "corpus"))
            cp(joinpath(root, path), joinpath(dir, path); force = true)
            res = AgentRuleLint.check(dir; paths = [path])
            hits = filter(d -> d.rule_id == "unsafe-boundary" && !d.suppressed, res.violations)
            inv = count(d -> occursin("invokelatest", d.message), hits)
            inv < 1 ? exit($_DETECT) : exit(0)
        finally
            rm(dir, recursive = true, force = true)
        end
        """
        return mutation_verify_script(root, script; dir = root)
    end,
)
