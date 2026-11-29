# False-positive shape: free name in comprehension body must stay literal.
function h()
    return [G1 for i in a]
end
