# Shared helpers for manifest-sync mutation harnesses (not run by run_all.jl).

function manifest_sync_mutation_verify(root::AbstractString, testset::AbstractString)
    rel = joinpath("test", "mutation", "detectors", "manifest_sync_testset_verify.jl")
    cmd = _julia_project_cmd(root, rel, root, testset)
    return mutation_verify_detected(cmd; dir = root)
end

function run_manifest_sync_mutation(;
        name::String,
        needle::String,
        replacement::String,
        testset::AbstractString,
    )
    return run_source_mutation(;
        name = name,
        rel_path = "src/rules/manifest_sync.jl",
        needle,
        replacement,
        verify = root -> manifest_sync_mutation_verify(root, testset),
    )
end
