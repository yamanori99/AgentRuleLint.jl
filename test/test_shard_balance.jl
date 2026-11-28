@testset "shard balance" begin
    include(joinpath(@__DIR__, "shard_select.jl"))
    include(joinpath(@__DIR__, "mutation", "run_all_lib.jl"))

    function assert_partition_items(items::AbstractVector{String}, n::Int)
        collected = String[]
        for i in 1:n
            append!(collected, select_mutation_shard(items, i, n))
        end
        @test sort(collected) == sort(items)
        @test length(unique(collected)) == length(items)
    end

    pkg = discover_pkg_test_names()
    mut = discover_mutation_scripts()
    @test !isempty(pkg)
    @test !isempty(mut)

    for n in 1:4
        assert_partition_items(pkg, n)
        assert_partition_items(mut, n)
    end

    for n in 3:3
        loads_pkg = [sum(shard_item_weight, select_mutation_shard(pkg, i, n)) for i in 1:n]
        loads_mut = [sum(shard_item_weight, select_mutation_shard(mut, i, n)) for i in 1:n]
        for loads in (loads_pkg, loads_mut)
            mx, mn = extrema(loads)
            @test mn > 0
            @test mx <= mn + max(1, mn ÷ 5)
        end
        a = select_mutation_shard(pkg, 1, n)
        b = select_mutation_shard(pkg, 1, n)
        @test a == b
    end
end
