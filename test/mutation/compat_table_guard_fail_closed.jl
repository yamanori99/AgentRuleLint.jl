include("mutation_lib.jl")

const _COMPAT_TABLE_GUARD_VERIFY = """
using AgentRuleLint
d = mktempdir()
mkpath(d)
write(joinpath(d, "Project.toml"), \"\"\"
name = \"M\"
version = \"0.0.1\"
compat = \"x\"
\"\"\")
try
    AgentRuleLint.resolve_target_syntax_version(d)
    exit($(string(_MUTATION_VERIFY_DETECTED_EXIT)))
catch e
    e isa AgentRuleLint.ConfigError && occursin("malformed [compat]", e.msg) ? exit(0) : rethrow(e)
end
"""

run_source_mutation(;
    name = "malformed [compat] falls back to running Julia",
    rel_path = "src/syntax/resolve_syntax_version.jl",
    needle = "    compat isa Dict || throw(ConfigError(\"malformed [compat] in \$project_path: expected table\"))",
    replacement = "    compat isa Dict || return nothing",
    verify = root -> mutation_verify_script(root, _COMPAT_TABLE_GUARD_VERIFY; dir = root),
)
