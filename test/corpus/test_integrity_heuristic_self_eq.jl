# Heuristic self-equality (#37) — level off by default; hits when test-integrity is deny+.

x = 1.0
@test x == x
@test isequal(x, x)
@test x ≈ x
