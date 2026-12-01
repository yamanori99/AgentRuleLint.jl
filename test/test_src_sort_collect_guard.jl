using Test

const _SORT_COLLECT_SRC_DIR = joinpath(ROOT, "src")

# `sort(collect(dict))` compares `Pair` values with `isless`, which Julia 1.13+
# evaluates on both pair elements (fail-closed on non-comparable values such as
# `Dict`). Require an explicit `by=` key, or a collect form that yields
# comparable scalars only.
const _SORT_COLLECT_ALLOW_SUBSTR = (
    r"collect\s*\(\s*String\b",
    r"collect\s*\(\s*keys\s*\(",
    r"collect\s*\(\s*union\s*\(\s*keys\s*\(",
    r"collect\s*\(\s*out\s*\)\s*\)",
)

function _sort_collect_line_allowed(line::AbstractString)
    for pat in _SORT_COLLECT_ALLOW_SUBSTR
        occursin(pat, line) && return true
    end
    return false
end

function sort_collect_guard_violations(repo_root::AbstractString)
    out = String[]
    src_dir = joinpath(repo_root, "src")
    for (root, _, files) in walkdir(src_dir)
        for name in files
            endswith(name, ".jl") || continue
            path = joinpath(root, name)
            rel = relpath(path, repo_root)
            for (lineno, line) in enumerate(split(read(path, String), '\n'))
                occursin(r"\bsort!?\s*\(", line) || continue
                occursin(r"\bcollect\s*\(", line) || continue
                occursin(r"\bby\s*=", line) && continue
                _sort_collect_line_allowed(line) && continue
                push!(out, "$rel:$lineno: $(strip(line))")
            end
        end
    end
    sort!(out)
    return out
end

@testset "src/ sort(collect) without by= guard" begin
    violations = sort_collect_guard_violations(ROOT)
    isempty(violations) || error("sort(collect) guard:\n" * join(violations, "\n"))
    @test isempty(violations)
end
