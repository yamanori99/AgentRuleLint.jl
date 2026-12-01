include("mutation_lib.jl")

const _INIT_RULE_TABLE_VERIFY = """
using AgentRuleLint
body = AgentRuleLint.render_init_config()
for line in split(body, '\\n')
    s = strip(line)
    isempty(s) && continue
    startswith(s, '#') && continue
    if occursin("[rules.", s)
        exit(42)
    end
end
exit(0)
"""

run_source_mutation(;
    name = "init must not emit default-equal [rules.*] tables",
    rel_path = "src/config.jl",
    needle = "    return String(take!(io))\nend\n\nconst PROTECTED_PATH_CHANGE_TYPES",
    replacement = """
        println(io, "[rules.silent-catch]")
        println(io, "level = \\"warn\\"")
        println(io)
        return String(take!(io))
    end

    const PROTECTED_PATH_CHANGE_TYPES""",
    verify = root -> mutation_verify_script(root, _INIT_RULE_TABLE_VERIFY; dir = root),
)
