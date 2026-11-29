include("mutation_lib.jl")

const _TI_REACH_NEEDLE = """
function _driver_reachable_include_paths(tree::SyntaxTree, src::AbstractString)
    out = String[]
    for (node, pos) in _toplevel_stmt_nodes(tree)
        _scan_driver_reachable_stmt!(out, node, src, pos)
    end
    return unique(out)
end"""

const _TI_REACH_REPLACEMENT = """
function _driver_reachable_include_paths(tree::SyntaxTree, src::AbstractString)
    return _literal_include_paths_in_tree(tree, src)
end"""

run_source_mutation(;
    name = "test-integrity diff driver include reachability fail-open",
    rel_path = "src/rules/test_integrity.jl",
    needle = _TI_REACH_NEEDLE,
    replacement = _TI_REACH_REPLACEMENT,
    verify = root -> begin
        cmd = _julia_project_cmd(root, "test/mutation_verify_reachable_include.jl")
        return detector_disabled(cmd; dir = root)
    end,
)
