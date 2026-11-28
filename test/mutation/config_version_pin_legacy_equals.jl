include("mutation_lib.jl")
using AgentRuleLint

const _DETECT = _MUTATION_VERIFY_DETECTED_EXIT

function _version_pin_needle()
    text = read(joinpath(MUTATION_ROOT, "src", "config.jl"), String)
    start = findfirst("function _parse_version_pin", text).start
    stop = findfirst("function validate_agentrulelint_version!", text).start - 1
    return text[start:stop]
end

run_source_mutation(;
    name = "config version pin accepts =X.Y.Z again",
    rel_path = "src/config.jl",
    needle = _version_pin_needle(),
    replacement = """function _parse_version_pin(raw::AbstractString)
        s = strip(raw)
        startswith(s, "=") && return VersionNumber(s[2:end])
        return VersionNumber(s)
    end
    """,
    verify = root -> begin
        script = """
        using AgentRuleLint
        tmp = mktempdir()
        try
            pkg = AgentRuleLint.AGENTRULELINT_VERSION
            pin = string("=", pkg.major, ".", pkg.minor, ".", pkg.patch)
            write(joinpath(tmp, ".AgentRuleLint.jl.toml"), "agentrulelint_version = \\\"\$(pin)\\\"\\n")
            try
                AgentRuleLint.check(tmp)
                exit($_DETECT)
            catch err
                err isa AgentRuleLint.ConfigError || rethrow(err)
                exit(0)
            end
        finally
            rm(tmp, recursive=true, force=true)
        end
        """
        return mutation_verify_script(root, script; dir = root)
    end,
)
