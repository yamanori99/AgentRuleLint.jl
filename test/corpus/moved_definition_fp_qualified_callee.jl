# False-positive shape: qualified callee name must stay literal.
function f(foo)
    return Base.foo(foo)
end
