include("mutation_lib.jl")
include(joinpath(@__DIR__, "detectors", "manifest_sync_mutation_helpers.jl"))

run_manifest_sync_mutation(;
    name = "manifest-sync manifest_top_level",
    needle = "    if fmt_ver !== nothing",
    replacement = "    if false # mutation",
    testset = "detector: unexpected manifest top-level key",
)
