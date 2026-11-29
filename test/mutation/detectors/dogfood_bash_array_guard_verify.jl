# Verify static guard audit: 0 = no violations, 42 = violations (mutation detected).
const _DETECT = 42

include(joinpath(@__DIR__, "..", "..", "dogfood_shell_array_guard_lib.jl"))

root = normpath(joinpath(@__DIR__, "..", "..", ".."))
rel = joinpath("scripts", "dogfood.sh")
path = joinpath(root, rel)
isfile(path) || error("missing $path")

violations = dogfood_shell_array_guard_violations(path)
exit(isempty(violations) ? 0 : _DETECT)
