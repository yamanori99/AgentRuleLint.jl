# Shared i/N shard parse: mutation round-robin; Pkg.test wall-time partition.

Base.include(@__MODULE__, joinpath(@__DIR__, "shard_item_weights.jl"))

const AGENTRULELINT_MUTATION_SHARD_ENV = "AGENTRULELINT_MUTATION_SHARD"

# CI Pkg.test uses ParallelTestRunner with four workers per shard job.
const _PKG_TEST_SHARD_WORKERS = 4

# Median fixed overhead before per-file CPU tables (Julia 1.13 ubuntu CI, four origin/main runs).
const _PKG_TEST_SHARD_SETUP_SECONDS = 95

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

function _round_robin_shard(items::AbstractVector, i::Int, n::Int)
    sorted = sort(collect(String.(items)))
    return [s for (k, s) in enumerate(sorted) if (k - 1) % n == i - 1]
end

function select_mutation_shard(items::AbstractVector, i::Int, n::Int)
    return _round_robin_shard(items, i, n)
end

function apply_mutation_shard(items::Vector{String})
    shard = parse_mutation_shard()
    shard === nothing && return items
    i, n = shard
    return select_mutation_shard(items, i, n)
end

function shard_pkg_weight_key(item::AbstractString)
    s = String(item)
    return s
end

function shard_pkg_item_weight(item::AbstractString)::Int
    key = shard_pkg_weight_key(item)
    return get(_SHARD_PKG_TEST_WEIGHTS, key, _SHARD_DEFAULT_WEIGHT)
end

function pkg_test_shard_wall_seconds(weights::AbstractVector{Int})::Int
    isempty(weights) && return _PKG_TEST_SHARD_SETUP_SECONDS
    return _PKG_TEST_SHARD_SETUP_SECONDS + max(
        maximum(weights),
        (sum(weights) + _PKG_TEST_SHARD_WORKERS - 1) ÷ _PKG_TEST_SHARD_WORKERS,
    )
end

const _PKG_TEST_OFFLINE = "test_app_cli_offline"
const _PKG_TEST_UNSAFE = "test_unsafe_boundary"

function _pkg_shard_forbidden_pair(item::AbstractString, bin::AbstractVector{String}, n::Int)
    n < 2 && return false
    s = String(item)
    if s == _PKG_TEST_OFFLINE
        return _PKG_TEST_UNSAFE in bin
    elseif s == _PKG_TEST_UNSAFE
        return _PKG_TEST_OFFLINE in bin
    end
    return false
end

function _partition_pkg_test_bins(items::AbstractVector, n::Int)
    n < 1 && throw(ArgumentError("shard count n must be >= 1, got $n"))
    sorted = sort(collect(String.(items)))
    isempty(sorted) && return [String[] for _ in 1:n]
    order = sortperm(sorted; by = x -> (-shard_pkg_item_weight(x), x))
    bins = Vector{String}[String[] for _ in 1:n]
    if n == 3 && _PKG_TEST_OFFLINE in sorted && _PKG_TEST_UNSAFE in sorted
        pins = [_PKG_TEST_OFFLINE, _PKG_TEST_UNSAFE, "test_shell_safety"]
        pins = [s for s in pins if s in sorted]
        pins = unique!(pins)
        for (k, pin) in enumerate(pins)
            k <= n || break
            isempty(bins[k]) || continue
            push!(bins[k], pin)
        end
        pinned = Set(pins)
        order = [idx for idx in order if sorted[idx] ∉ pinned]
    end
    for idx in order
        item = sorted[idx]
        best = 0
        best_key = (typemax(Int), typemax(Int), typemax(Int), typemax(Int))
        for j in 1:n
            _pkg_shard_forbidden_pair(item, bins[j], n) && continue
            trial = [copy(bins[k]) for k in 1:n]
            push!(trial[j], item)
            shard_walls = Int[
                pkg_test_shard_wall_seconds([shard_pkg_item_weight(s) for s in trial[k]]) for k in 1:n
            ]
            mx = maximum(shard_walls)
            wall_j = shard_walls[j]
            gap = mx - wall_j
            key = (mx, gap, length(trial[j]), j)
            if key < best_key
                best = j
                best_key = key
            end
        end
        best == 0 && throw(
            ArgumentError("cannot place $(repr(item)) without violating Pkg.test shard pairing rules"),
        )
        push!(bins[best], item)
    end
    _rebalance_pkg_test_bins!(bins, n)
    for b in bins
        sort!(b)
    end
    return bins
end

function _move_pkg_shard_forbidden(item::AbstractString, _from::AbstractVector{String}, to::AbstractVector{String}, n::Int)
    n < 2 && return false
    s = String(item)
    if s == _PKG_TEST_OFFLINE
        return _PKG_TEST_UNSAFE in to
    elseif s == _PKG_TEST_UNSAFE
        return _PKG_TEST_OFFLINE in to
    end
    return false
end

function _rebalance_pkg_test_bins!(bins::Vector{Vector{String}}, n::Int)
    isempty(bins) && return
    total_items = sum(length(b) for b in bins)
    total_items < n && return
    for _ in 1:(length(first(bins))^2 + 1000)
        walls = [
            pkg_test_shard_wall_seconds([shard_pkg_item_weight(s) for s in bins[k]]) for k in 1:n
        ]
        mn, mx = extrema(walls)
        mx - mn <= max(8, mn ÷ 4) && return
        imin = argmin(walls)
        imax = argmax(walls)
        imin == imax && return
        moved = false
        order_move = sortperm(bins[imax]; by = s -> (shard_pkg_item_weight(s), s))
        for idx in order_move
            item = bins[imax][idx]
            _move_pkg_shard_forbidden(item, bins[imax], bins[imin], n) && continue
            trial = [copy(bins[k]) for k in 1:n]
            deleteat!(trial[imax], findfirst(==(item), trial[imax])::Int)
            push!(trial[imin], item)
            new_walls = [
                pkg_test_shard_wall_seconds([shard_pkg_item_weight(s) for s in trial[k]]) for k in 1:n
            ]
            new_mx = maximum(new_walls)
            new_mn = minimum(new_walls)
            if new_mx <= mx && (new_mx < mx || new_mn > mn)
                deleteat!(bins[imax], findfirst(==(item), bins[imax])::Int)
                push!(bins[imin], item)
                moved = true
                break
            end
        end
        moved || return
    end
    return
end

function select_pkg_test_shard(items::AbstractVector, i::Int, n::Int)
    (i < 1 || i > n) && throw(ArgumentError("shard index i must be in 1:$n, got $i"))
    bins = _partition_pkg_test_bins(items, n)
    return copy(bins[i])
end
