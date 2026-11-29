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
    out = String[]
    stack = Tuple{SyntaxTree, Int}[(tree, 1)]
    while !isempty(stack)
        node, pos = pop!(stack)
        if syntax_kind(node) == KCall && _call_callee_ident(node, src, pos) == "include"
            _try_push_literal_include_call!(out, node, src, pos)
        end
        for (c, cp) in _child_positions(node, pos)[1]
            syntax_is_trivia(c) || push!(stack, (c, cp))
        end
    end
    return unique(out)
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
