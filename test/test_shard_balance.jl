@testset "shard balance" begin
    include(joinpath(@__DIR__, "shard_select.jl"))
    include(joinpath(@__DIR__, "mutation", "run_all_lib.jl"))

    universe = discover_runtests_shard_names()
    @test !isempty(universe)

    for k in keys(_SHARD_PKG_TEST_WEIGHTS)
        @test k in universe
    end
    for name in universe
        haskey(_SHARD_PKG_TEST_WEIGHTS, name) ||
            @test _SHARD_DEFAULT_WEIGHT > 0
    end
    @test !haskey(_SHARD_PKG_TEST_WEIGHTS, "test_app_cli")
    @test !haskey(_SHARD_PKG_TEST_WEIGHTS, "test_digest_deliberate_fail")

    function assert_partition_items(items::AbstractVector{String}, n::Int)
        collected = String[]
        for i in 1:n
            append!(collected, select_pkg_test_shard(items, i, n))
        end
        @test sort(collected) == sort(items)
        @test length(unique(collected)) == length(items)
    end

    mut = discover_mutation_scripts()
    @test !isempty(mut)

    for n in 1:4
        assert_partition_items(universe, n)
        assert_partition_items(mut, n)
    end

    for n in 3:3
        walls = Int[
            pkg_test_shard_wall_seconds([shard_pkg_item_weight(s) for s in select_pkg_test_shard(universe, i, n)]) for i in
                1:n
        ]
        mx, mn = extrema(walls)
        @test mn > 0
        @test mx <= mn + max(8, mn ÷ 4)
        offline, unsafe = "test_app_cli_offline", "test_unsafe_boundary"
        for i in 1:n
            sel = select_pkg_test_shard(universe, i, n)
            (offline in sel) && @test unsafe ∉ sel
            (unsafe in sel) && @test offline ∉ sel
        end
    end
end
