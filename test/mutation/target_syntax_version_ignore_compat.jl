include("mutation_lib.jl")

const _DETECT = _MUTATION_VERIFY_DETECTED_EXIT

run_source_mutation(;
    name = "check ignores target [compat] julia (uses running VERSION)",
    rel_path = "src/runner.jl",
    needle = "    parse_syntax, syntax_source = resolve_target_syntax_version(root; cli_syntax_version = cli_syntax)",
    replacement = "    parse_syntax = VersionNumber(VERSION.major, VERSION.minor, 0)\n    syntax_source = SyntaxVersionSource.RUNNING",
    verify = root -> begin
        script = """
        using TOML
        d = mktempdir()
        mkpath(d)
        write(joinpath(d, "Project.toml"), \"\"\"
        name = \"M\"
        version = \"0.0.1\"
        [compat]
        julia = \"1.6\"
        \"\"\")
        write(joinpath(d, "bad.jl"), "x .&& y\\n")
        using AgentRuleLint
        try
            AgentRuleLint.check(d; paths = ["bad.jl"])
            exit($_DETECT)
        catch e
            e isa AgentRuleLint.SourceError && exit(0)
            rethrow()
        end
        """
        return mutation_verify_script(root, script; dir = root)
    end,
)
