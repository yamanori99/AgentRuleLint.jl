include("mutation_lib.jl")
include(joinpath(@__DIR__, "detectors", "manifest_sync_mutation_helpers.jl"))

run_manifest_sync_mutation(;
    name = "manifest-sync sources sort by key",
    needle = "    for (pkg, src) in sort(collect(sources); by = first)",
    replacement = "    for (pkg, src) in sort(collect(sources))",
    testset = "positive test Project.toml with two sources entries",
)
