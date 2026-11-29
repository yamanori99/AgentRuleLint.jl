include("mutation_lib.jl")

run_source_mutation(;
    name = "moved-definition NamedTuple field name stays literal",
    rel_path = "src/syntax/definition_compare.jl",
    needle = "syntax_kind(gparent) == KTuple && return :literal",
    replacement = "syntax_kind(gparent) == KTuple && return :bind",
    verify = root -> begin
        cmd = _julia_project_cmd(root, "test/mutation/detectors/moved_definition_fp_named_tuple.jl")
        return detector_disabled(cmd; dir = root)
    end,
)
