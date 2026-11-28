# Shared i/N shard parse: mutation round-robin; Pkg.test LPT partition by weight.

Base.include(@__MODULE__, joinpath(@__DIR__, "shard_item_weights.jl"))

const AGENTRULELINT_MUTATION_SHARD_ENV = "AGENTRULELINT_MUTATION_SHARD"

function parse_mutation_shard()
    raw = get(ENV, AGENTRULELINT_MUTATION_SHARD_ENV, "")
    if isempty(strip(raw))
        return nothing
    end
    s = strip(raw)
    m = match(r"^(\d+)/(\d+)$", s)
    m === nothing && throw(
        ArgumentError(
            "AGENTRULELINT_MUTATION_SHARD must be \"i/N\" with positive integers, got $(repr(raw))",
        ),
    )
    i = parse(Int, m.captures[1]::SubString)
    n = parse(Int, m.captures[2]::SubString)
    n < 1 && throw(ArgumentError("AGENTRULELINT_MUTATION_SHARD denominator N must be >= 1, got $n"))
    i < 1 && throw(ArgumentError("AGENTRULELINT_MUTATION_SHARD shard index i must be >= 1, got $i"))
    i > n && throw(ArgumentError("AGENTRULELINT_MUTATION_SHARD shard index i must be <= N, got $i/$n"))
    return (i, n)
end

function select_mutation_shard(items::AbstractVector, i::Int, n::Int)
    return [s for (k, s) in enumerate(items) if (k - 1) % n == i - 1]
end

function apply_mutation_shard(items::Vector{String})
    shard = parse_mutation_shard()
    shard === nothing && return items
    i, n = shard
    return select_mutation_shard(items, i, n)
end

function shard_pkg_weight_key(item::AbstractString)
    return String(item)
end

function shard_pkg_item_weight(item::AbstractString)::Int
    key = shard_pkg_weight_key(item)
    return get(_SHARD_PKG_TEST_WEIGHTS, key, _SHARD_DEFAULT_WEIGHT)
end

function _partition_pkg_test_bins(items::AbstractVector, n::Int)
    n < 1 && throw(ArgumentError("shard count n must be >= 1, got $n"))
    sorted = sort(collect(String.(items)))
    isempty(sorted) && return [String[] for _ in 1:n]
    order = sortperm(sorted; by = x -> (-shard_pkg_item_weight(x), x))
    loads = zeros(Int, n)
    bins = Vector{String}[String[] for _ in 1:n]
    for idx in order
        item = sorted[idx]
        j = argmin(loads)
        push!(bins[j], item)
        loads[j] += shard_pkg_item_weight(item)
    end
    for b in bins
        sort!(b)
    end
    return bins
end

function select_pkg_test_shard(items::AbstractVector, i::Int, n::Int)
    (i < 1 || i > n) && throw(ArgumentError("shard index i must be in 1:$n, got $i"))
    bins = _partition_pkg_test_bins(items, n)
    return copy(bins[i])
end
