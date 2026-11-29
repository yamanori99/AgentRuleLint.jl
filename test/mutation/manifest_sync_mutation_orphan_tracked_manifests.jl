include("mutation_lib.jl")
include(joinpath(@__DIR__, "detectors", "manifest_sync_mutation_helpers.jl"))

run_manifest_sync_mutation(;
    name = "manifest-sync orphan_tracked_manifests",
    needle = "    _report_orphan_tracked_manifests!(diags, orphans, level, intent, do_not)",
    replacement = "    nothing # mutation",
    testset = "detector: tracked manifest without tracked Project.toml",
)
