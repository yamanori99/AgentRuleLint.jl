include("mutation_lib.jl")

run_source_mutation(;
    name = "test-integrity literal comparison fold",
    rel_path = "src/syntax/test_value_fold.jl",
    needle = raw"""        l isa Int && r isa Int && return l < r""",
    replacement = raw"""        l isa Int && r isa Int && return nothing""",
    verify = root -> begin
        cmd = _julia_project_cmd(root, "test/test_integrity_mutation_trivial.jl")
        return detector_disabled(cmd; dir = root)
    end,
)
