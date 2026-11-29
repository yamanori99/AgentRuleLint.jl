include("mutation_lib.jl")

const _DETECT = _MUTATION_VERIFY_DETECTED_EXIT

run_source_mutation(;
    name = "name_resolution ignores KVar callee names",
    rel_path = "src/syntax/name_resolution.jl",
    needle = "elseif kind(c) == KVar\n            push!(parts, _syntax_var_string_leaf(c, src, cp))",
    replacement = "elseif false",
    extra_patches = [("elseif kind(c) == KVar\n        return _syntax_var_string_leaf(c, src, cp)" => "elseif false")],
    verify = root -> begin
        script = """
        using AgentRuleLint
        root = normpath(joinpath(dirname(pathof(AgentRuleLint)), ".."))
        path = joinpath("test", "corpus", "name_resolution_calls.jl")
        dir = mktempdir()
        try
            ver = string(AgentRuleLint.AGENTRULELINT_VERSION)
            write(joinpath(dir, ".AgentRuleLint.jl.toml"), \"\"\"
            agentrulelint_version = \"\\$(ver)\"
            [rules.unsafe-boundary]
            level = \"deny\"
            allow_modules = []
            allow_globs = []
            \"\"\")
            mkpath(joinpath(dir, "test", "corpus"))
            cp(joinpath(root, path), joinpath(dir, path); force = true)
            res = AgentRuleLint.check(dir; paths = [path])
            hits = filter(d -> d.rule_id == "unsafe-boundary" && !d.suppressed, res.violations)
            neval = count(d -> occursin("eval", d.message), hits)
            neval < 4 ? exit($_DETECT) : exit(0)
        finally
            rm(dir, recursive = true, force = true)
        end
        """
        return mutation_verify_script(root, script; dir = root)
    end,
)