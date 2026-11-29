# False-positive shape: definition keyword-argument name must stay literal.
function f(x; flag = true)
    return x
end
