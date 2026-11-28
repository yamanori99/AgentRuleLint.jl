@testset "mutation harness shard" begin
    include(joinpath(@__DIR__, "mutation", "run_all_lib.jl"))

    function assert_mutation_partition(scripts::Vector{String}, n::Int; check_load_balance::Bool = false)
        collected = String[]
        sizes = Int[]
        for i in 1:n
            shard = select_mutation_shard(scripts, i, n)
            push!(sizes, length(shard))
            append!(collected, shard)
        end
        @test sort(collected) == sort(scripts)
        @test length(unique(collected)) == length(scripts)
        @test isempty(setdiff(scripts, collected))
        @test isempty(setdiff(collected, scripts))
        loads = Int[]
        for i in 1:n
            shard = select_mutation_shard(scripts, i, n)
            isempty(shard) && continue
            push!(loads, sum(shard_item_weight, shard))
        end
        if check_load_balance && length(loads) >= 2
            mx, mn = maximum(loads), minimum(loads)
            @test mn > 0
            @test mx <= mn + max(1, mn ÷ 5)
        end
    end

    for m in 0:10
        scripts = ["h$(k).jl" for k in 1:m]
        for n in 1:4
            assert_mutation_partition(scripts, n)
        end
    end

    full = discover_mutation_scripts()
    @test !isempty(full)
    for n in 1:4
        assert_mutation_partition(full, n; check_load_balance = true)
    end

    withenv("AGENTRULELINT_MUTATION_SHARD" => nothing) do
        @test parse_mutation_shard() === nothing
        @test apply_mutation_shard(full) == full
    end

    withenv("AGENTRULELINT_MUTATION_SHARD" => "") do
        @test parse_mutation_shard() === nothing
        @test apply_mutation_shard(full) == full
    end

    for bad in ("nope", "1/", "/3", "1-3", "0/3", "4/3", "1/0", "1/3/5")
        withenv("AGENTRULELINT_MUTATION_SHARD" => bad) do
            @test_throws ArgumentError parse_mutation_shard()
        end
    end
end
