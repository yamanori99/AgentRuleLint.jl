@testset "Pkg.test shard" begin
    include("shard_select.jl")
    let probe = Module()
        Base.include(probe, joinpath(@__DIR__, "shard_select.jl"))
        @test !isdefined(probe, :MUTATION_ROOT)
        @test !isdefined(probe, :detector_disabled)
    end

    function assert_pkg_test_partition(names::Vector{String}, n::Int; check_wall_balance::Bool = false)
        collected = String[]
        for i in 1:n
            shard = select_pkg_test_shard(names, i, n)
            append!(collected, shard)
        end
        @test sort(collected) == sort(names)
        @test length(unique(collected)) == length(names)
        @test isempty(setdiff(names, collected))
        @test isempty(setdiff(collected, names))
        if check_wall_balance
            walls = Int[
                pkg_test_shard_wall_seconds([shard_pkg_item_weight(s) for s in select_pkg_test_shard(names, i, n)]) for
                    i in 1:n
            ]
            mx, mn = maximum(walls), minimum(walls)
            @test mn > 0
            @test mx <= mn + max(8, mn ÷ 4)
        end
    end

    full = discover_runtests_shard_names()
    @test !isempty(full)
    @test full == sort(full)
    for n in 1:4
        assert_pkg_test_partition(full, n; check_wall_balance = (n == 3))
    end

    withenv("AGENTRULELINT_TEST_SHARD" => nothing) do
        @test parse_test_shard() === nothing
        @test apply_test_shard(full) == full
    end

    withenv("AGENTRULELINT_TEST_SHARD" => "") do
        @test parse_test_shard() === nothing
        @test apply_test_shard(full) == full
    end

    withenv("AGENTRULELINT_TEST_SHARD" => "2/3") do
        @test parse_test_shard() == (2, 3)
        sel = select_pkg_test_shard(full, 2, 3)
        n = 3
        @test !isempty(sel)
        for other in 1:n
            other == 2 && continue
            @test isempty(intersect(sel, select_pkg_test_shard(full, other, n)))
        end
    end

    for bad in ("nope", "1/", "/3", "1-3", "0/3", "4/3", "1/0", "1/3/5")
        withenv("AGENTRULELINT_TEST_SHARD" => bad) do
            @test_throws ArgumentError parse_test_shard()
        end
    end

    withenv("AGENTRULELINT_TEST_SHARD" => "1/3") do
        shard = apply_test_shard(full)
        @test shard == select_pkg_test_shard(full, 1, 3)
        empty_suite = Dict{String, Expr}()
        apply_test_shard!(empty_suite)
        @test isempty(empty_suite)
    end
end
