# Exact vacuous @test forms (#37) — expect "trivially true" messages.

@test !false
@test !!true
@test 1 < 2
@test 2 >= 1
@test 1 != 2
@test "a" < "b"

x = 0
@test isa(x, Any)
@test x isa Any
@test T <: Any
@test isa(x, Base.Any)

x = 1
@test x === x
@test !(x !== x)

a = (b = 1,)
@test a.b === a.b

arr = [1]
@test arr[1] === arr[1]

i = 1
@test arr[i] === arr[i]
