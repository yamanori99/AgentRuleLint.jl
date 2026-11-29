include("mutation_lib.jl")
include(joinpath(@__DIR__, "detectors", "manifest_sync_mutation_helpers.jl"))

run_manifest_sync_mutation(;
    name = "manifest-sync manifest_format",
    needle = "    fmt_ver = _check_manifest_format!(diags, level, ctx.manifest_rel, man, man_text, intent, do_not)",
    replacement = "    fmt_ver = nothing # mutation",
    testset = "detector: manifest_format unsupported",
)
