# False-positive shape: global binding name must stay literal.
function f()
    global G1 = 1
    return G1
end
