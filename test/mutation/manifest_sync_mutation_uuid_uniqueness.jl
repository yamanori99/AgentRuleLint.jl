include("mutation_lib.jl")
include(joinpath(@__DIR__, "detectors", "manifest_sync_mutation_helpers.jl"))

run_manifest_sync_mutation(;
    name = "manifest-sync uuid_uniqueness",
    needle = "    _check_uuid_uniqueness!(diags, level, ctx.manifest_rel, uuids, intent, do_not)",
    replacement = "    nothing # mutation",
    testset = "detector: manifest UUID uniqueness",
)
