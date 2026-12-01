include("mutation_lib.jl")
include(joinpath(@__DIR__, "detectors", "manifest_sync_mutation_helpers.jl"))

run_manifest_sync_mutation(;
    name = "manifest-sync project_deps_in_manifest",
    needle = "    for (pkg, want_uuid) in sort(collect(wanted); by = first)",
    replacement = "    return nothing # mutation\n    for (pkg, want_uuid) in sort(collect(wanted); by = first)",
    testset = "detector: project deps missing from manifest",
)
