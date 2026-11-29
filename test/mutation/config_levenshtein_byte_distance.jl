include("mutation_lib.jl")

const _LEVENSHTEIN_NONASCII_VERIFY = """
using AgentRuleLint
try
    d = AgentRuleLint._levenshtein_distance("cätch", "catch")
    if d == 1
        exit(0)
    else
        exit(42)
    end
catch
    exit(42)
end
"""

run_source_mutation(;
    name = "Levenshtein uses byte indexing",
    rel_path = "src/config.jl",
    needle = """
        ac = collect(String(a))
        bc = collect(String(b))
        m = length(ac)
        n = length(bc)
    """,
    replacement = """
        m = ncodeunits(a)
        n = ncodeunits(b)
    """,
    extra_patches = [
        "ai = ac[i]" => "ai = a[i]",
        "bc[j]" => "b[j]",
    ],
    verify = root -> mutation_verify_script(root, _LEVENSHTEIN_NONASCII_VERIFY; dir = root),
)
