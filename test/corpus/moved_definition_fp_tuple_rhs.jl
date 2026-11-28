# False-positive shape: tuple of free names on the RHS of `=` must stay literal.
function h()
    t = (G1, G2)
    return t
end
