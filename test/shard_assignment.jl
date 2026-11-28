# Deterministic cost-balanced shard partition (weights in shard_item_weights.jl).

const _SHARD_ASSIGNMENT_DIR = @__DIR__
Base.include(@__MODULE__, joinpath(_SHARD_ASSIGNMENT_DIR, "shard_item_weights.jl"))

function shard_weight_key(item::AbstractString)
    s = String(item)
    if endswith(s, ".jl")
        return basename(s)
    end
    return s
end

function shard_item_weight(item::AbstractString)::Int
    key = shard_weight_key(item)
    if haskey(_SHARD_PKG_TEST_WEIGHTS, key)
        return _SHARD_PKG_TEST_WEIGHTS[key]
    end
    if haskey(_SHARD_MUTATION_WEIGHTS, key)
        return _SHARD_MUTATION_WEIGHTS[key]
    end
    return _SHARD_DEFAULT_WEIGHT
end

function _partition_shard_bins(items::AbstractVector, n::Int)
    n < 1 && throw(ArgumentError("shard count n must be >= 1, got $n"))
    sorted = sort(collect(items))
    isempty(sorted) && return [String[] for _ in 1:n]
    order = sortperm(sorted; by = x -> (-shard_item_weight(x), x))
    loads = zeros(Int, n)
    bins = Vector{String}[String[] for _ in 1:n]
    for idx in order
        item = sorted[idx]
        w = shard_item_weight(item)
        best = 1
        best_load = loads[1]
        for j in 2:n
            if loads[j] < best_load
                best = j
                best_load = loads[j]
            end
        end
        push!(bins[best], item)
        loads[best] += w
    end
    for b in bins
        sort!(b)
    end
    return bins
end

const _SHARD_BIN_CACHE = Dict{UInt64, Vector{Vector{String}}}()

function _shard_cache_key(sorted::Vector{String}, n::Int)
    h = hash(n)
    for s in sorted
        h = hash(s, h)
    end
    return h
end

function shard_bins_for_items(items::AbstractVector, n::Int)
    sorted = sort(collect(String.(items)))
    key = _shard_cache_key(sorted, n)
    bins = get!(_SHARD_BIN_CACHE, key) do
        _partition_shard_bins(sorted, n)
    end
    return bins
end

function select_balanced_shard(items::AbstractVector, i::Int, n::Int)
    bins = shard_bins_for_items(items, n)
    (i < 1 || i > n) && throw(ArgumentError("shard index i must be in 1:$n, got $i"))
    return copy(bins[i])
end
