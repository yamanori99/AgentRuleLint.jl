include("mutation_lib.jl")

const _DETECT = _MUTATION_VERIFY_DETECTED_EXIT

run_source_mutation(;
    name = "name_resolution ignores quoted property callees",
    rel_path = "src/syntax/name_resolution.jl",
    needle = "elseif kind(c) == KQuote",
    replacement = "elseif false && kind(c) == KQuote",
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
            eval_hits = filter(
                d -> d.rule_id == "unsafe-boundary" && occursin("Core.eval", d.message),
                res.violations,
            )
            length(eval_hits) < 2 ? exit($_DETECT) : exit(0)
        finally
            rm(dir, recursive = true, force = true)
        end
        """
        return mutation_verify_script(root, script; dir = root)
    end,
)