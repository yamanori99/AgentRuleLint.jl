include("mutation_lib.jl")
include(joinpath(@__DIR__, "detectors", "manifest_sync_mutation_helpers.jl"))

run_manifest_sync_mutation(;
    name = "manifest-sync subproject_manifests",
    needle = "    _warn_subproject_manifests!(diags, ctx, tracked_set, intent, do_not)",
    replacement = "    nothing # mutation",
    testset = "detector: workspace subproject manifest (warn)",
)
