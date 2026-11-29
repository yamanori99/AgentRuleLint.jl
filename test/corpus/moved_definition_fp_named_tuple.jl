# False-positive shape: NamedTuple field name must stay literal.
function f()
    return (path = 1,)
end
