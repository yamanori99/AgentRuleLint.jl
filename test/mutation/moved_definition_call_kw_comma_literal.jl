include("mutation_lib.jl")

run_source_mutation(;
    name = "moved-definition comma call keyword stays literal",
    rel_path = "src/syntax/definition_compare.jl",
    needle = "gk == \"call\" && return :literal",
    replacement = "gk == \"call\" && return :bind",
    verify = root -> begin
        cmd = _julia_project_cmd(root, "test/mutation/detectors/moved_definition_fp_call_kw_comma.jl")
        return detector_disabled(cmd; dir = root)
    end,
)
