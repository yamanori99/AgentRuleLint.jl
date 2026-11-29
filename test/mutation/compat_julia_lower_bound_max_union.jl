include("mutation_lib.jl")

const _COMPAT_MIN_VERIFY = """
using TOML
using AgentRuleLint
d = mktempdir()
mkpath(d)
write(joinpath(d, "Project.toml"), \"\"\"
name = \"M\"
version = \"0.0.1\"
[compat]
julia = \"1.10, 1.13\"
\"\"\")
v, = AgentRuleLint.resolve_target_syntax_version(d)
v == VersionNumber(1, 10, 0) ? exit(0) : exit($(string(_MUTATION_VERIFY_DETECTED_EXIT)))
"""

run_source_mutation(;
    name = "compat julia union uses minimum lower bound",
    rel_path = "src/syntax/resolve_syntax_version.jl",
    needle = "    return minimum(lows)",
    replacement = "    return maximum(lows)",
    verify = root -> mutation_verify_script(root, _COMPAT_MIN_VERIFY; dir = root),
)
