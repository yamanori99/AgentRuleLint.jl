# False-positive shape: call-site keyword name must stay literal.
function h(x)
    return g(; path = 1)
end
