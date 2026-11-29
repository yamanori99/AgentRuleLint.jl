include("mutation_lib.jl")

run_source_mutation(;
    name = "moved-definition where type params need prebind",
    rel_path = "src/syntax/definition_compare.jl",
    needle = """
    function _prebind_where_type_params!(node::GreenNode, pos::Int, src::AbstractString, ctx::_FingerprintCtx)
        for (c, cp) in _child_positions(node, pos)[1]""",
    replacement = """
    function _prebind_where_type_params!(node::GreenNode, pos::Int, src::AbstractString, ctx::_FingerprintCtx)
        return nothing
        for (c, cp) in _child_positions(node, pos)[1]""",
    verify = root -> begin
        cmd = _julia_project_cmd(root, "test/mutation/detectors/moved_definition_where_prebind.jl")
        return detector_disabled(cmd; dir = root)
    end,
)
