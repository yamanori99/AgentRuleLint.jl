include("mutation_lib.jl")
include(joinpath(@__DIR__, "detectors", "manifest_sync_mutation_helpers.jl"))

run_manifest_sync_mutation(;
    name = "manifest-sync manifest_internal_closure",
    needle = "    _check_manifest_internal_closure!(diags, level, ctx.manifest_rel, names, internal, intent, do_not)",
    replacement = "    nothing # mutation",
    testset = "detector: manifest internal deps closure",
)
