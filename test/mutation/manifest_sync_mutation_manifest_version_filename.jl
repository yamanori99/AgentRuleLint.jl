include("mutation_lib.jl")
include(joinpath(@__DIR__, "detectors", "manifest_sync_mutation_helpers.jl"))

run_manifest_sync_mutation(;
    name = "manifest-sync manifest_version_filename",
    needle = "    _check_manifest_version_filename!(diags, level, ctx.manifest_rel, man, man_text, intent, do_not)",
    replacement = "    nothing # mutation",
    testset = "detector: Manifest-v filename vs julia_version",
)
