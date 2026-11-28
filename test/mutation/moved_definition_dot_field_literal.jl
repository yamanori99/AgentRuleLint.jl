include("mutation_lib.jl")

run_source_mutation(;
    name = "moved-definition field name stays literal",
    rel_path = "src/syntax/definition_compare.jl",
    needle = "pk == \".\" && idx == 2 && return :literal",
    replacement = "pk == \".\" && idx == 2 && return :bind",
    verify = root -> begin
        cmd = _julia_project_cmd(root, "test/mutation/detectors/moved_definition_fp_field.jl")
        return detector_disabled(cmd; dir = root)
    end,
)
