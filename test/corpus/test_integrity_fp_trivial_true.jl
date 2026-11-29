# Call result is not foldable to a constant.
@test length([1, 2]) == 2

# Runtime variable is not in the const fold table.
x = 2 + 2
@test x == 4

# Const initializer uses a non-foldable call, so folding stops.
const FROM_ENV = parse(Int, "7")
@test FROM_ENV == 7

# Chained == with a non-literal middle value is not provably true.
a, b = 1, 2
@test a == a == a

# A failing literal equality is not trivially true (folds to false).
@test 0 == 1

# A standard library predicate on a literal is not constant-folded here.
@test isfinite(1.0)

# Not exact: Union containing Any, distinct variables, calls on both sides.
@test x isa Union{Int, Any}
x, y = 1, 2
@test x === y
f() = 1
@test x === f()
@test f() === f()
@test 1 < x

# Field/index access invokes getproperty/getindex; fresh objects can make === false.
a = (b = 1,)
@test a.b === a.b
arr = [1]
@test arr[1] === arr[1]
i = 1
@test arr[i] === arr[i]
