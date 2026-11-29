include("mutation_lib.jl")
include(joinpath(@__DIR__, "detectors", "manifest_sync_mutation_helpers.jl"))

run_manifest_sync_mutation(;
    name = "manifest-sync extensions",
    needle = "        _check_extensions!(diags, level, rel, sub_proj, sub_text, intent, do_not)",
    replacement = "        nothing # mutation",
    testset = "detector: undeclared extension trigger",
)
