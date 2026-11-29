# False-positive corpus for heuristic self-equality (@test x == x).

x, y = 1, 2
@test x == y

f() = 0
@test f() == f()

@test x < y

@test NaN == NaN
@test missing == missing
@test isequal(NaN, NaN)
