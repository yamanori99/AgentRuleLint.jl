include("mutation_lib.jl")
include(joinpath(@__DIR__, "detectors", "manifest_sync_mutation_helpers.jl"))

run_manifest_sync_mutation(;
    name = "manifest-sync project_hash_diff",
    needle = "    diff_base !== nothing && _check_project_hash_diff!(diags, level, root, diff_base, ctx, intent, do_not)",
    replacement = "    nothing # mutation",
    testset = "detector: diff mode stale project_hash",
)
