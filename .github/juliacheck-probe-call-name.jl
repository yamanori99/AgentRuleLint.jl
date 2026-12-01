# Print JuliaCheck.Properties.get_call_name_from_call_node for snippet(s).
using Pkg
const JULIASYNTAX_UUID = Base.UUID("70703baa-626e-46a2-a12c-08ffd08c73b4")
deps = Pkg.dependencies()
haskey(deps, JULIASYNTAX_UUID) ||
    error("JuliaSyntax not in active project (expected 1.0.2 via JuliaCheck)")
vers = string(deps[JULIASYNTAX_UUID].version)
println("JuliaSyntax package version (Pkg.dependencies): ", vers)
vers == "1.0.2" || @warn "Unexpected JuliaSyntax version" vers expected="1.0.2"

using JuliaCheck
using JuliaSyntax

const Props = JuliaCheck.Properties
const JS = JuliaSyntax

function call_names_in_source(src::AbstractString)
    root = parseall(SyntaxNode, src)
    out = String[]
    function walk(n)
        JS.kind(n) == JS.K"call" || return walk_children(n)
        push!(out, Props.get_call_name_from_call_node(n))
        walk_children(n)
    end
    function walk_children(n)
        JS.haschildren(n) || return
        for c in JS.children(n)
            c === nothing && continue
            walk(c)
        end
    end
    walk(root)
    return out
end

snippets = isempty(ARGS) ? ["Base.empty!()", "setup!()"] : ARGS
for snippet in snippets
    names = call_names_in_source(snippet)
    println("snippet=", snippet)
    for (i, n) in enumerate(names)
        println("call[$i] get_call_name_from_call_node -> ", repr(n))
        println("  endswith(\"!\"): ", endswith(n, "!"))
    end
    println()
end