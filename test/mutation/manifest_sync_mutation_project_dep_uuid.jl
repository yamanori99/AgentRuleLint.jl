include("mutation_lib.jl")
include(joinpath(@__DIR__, "detectors", "manifest_sync_mutation_helpers.jl"))

run_manifest_sync_mutation(;
    name = "manifest-sync project_dep_uuid",
    needle = "        got == want_uuid && continue",
    replacement = "        continue # mutation",
    testset = "detector: project deps UUID mismatch",
)
