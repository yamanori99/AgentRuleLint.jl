# Print JuliaCheck.Properties.get_call_name_from_call_node for a one-line snippet.
using JuliaCheck
using JuliaSyntax

const Props = JuliaCheck.Properties

function call_names_in_source(src::AbstractString)
    sf = SourceFile(; text = src)
    tree = SyntaxTree(sf)
    out = String[]
    function walk(n)
        kind(n) == K"call" || return walk_children(n)
        push!(out, Props.get_call_name_from_call_node(n))
        walk_children(n)
    end
    function walk_children(n)
        for c in children(n)
            walk(c)
        end
    end
    walk(tree.root)
    return out
end

snippet = get(ARGS, 1, "Base.empty!()")
names = call_names_in_source(snippet)
println("snippet=", snippet)
for (i, n) in enumerate(names)
    println("call[$i] get_call_name_from_call_node -> ", repr(n))
    println("  endswith(\"!\"): ", endswith(n, "!"))
end