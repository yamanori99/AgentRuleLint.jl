include("mutation_lib.jl")
include(joinpath(@__DIR__, "detectors", "manifest_sync_mutation_helpers.jl"))

run_manifest_sync_mutation(;
    name = "manifest-sync sources_warn",
    needle = "    _check_sources_warn!(diags, ctx, proj, proj_text, paths, repos, intent, do_not)",
    replacement = "    nothing # mutation",
    testset = "detector: sources path disagree (warn)",
)
