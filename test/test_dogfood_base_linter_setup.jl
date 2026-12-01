const _DOGFOOD_BASE_LOCK = joinpath(ROOT, "scripts", "dogfood.sh")
const _GOLDEN_BASE_LOCK = joinpath(ROOT, "test", "goldens", "scripts", "dogfood_base_linter_setup.sh")

@testset "dogfood base linter setup golden lock" begin
    lines = split(read(_DOGFOOD_BASE_LOCK, String), '\n')
    start_i = findfirst(l -> occursin("BEGIN DOGFOOD_BASE_LINTER_SETUP", l), lines)
    end_i = findfirst(l -> occursin("END DOGFOOD_BASE_LINTER_SETUP", l), lines)
    start_i === nothing && error("missing BEGIN DOGFOOD_BASE_LINTER_SETUP in scripts/dogfood.sh")
    end_i === nothing && error("missing END DOGFOOD_BASE_LINTER_SETUP in scripts/dogfood.sh")
    start_i >= end_i && error("invalid DOGFOOD_BASE_LINTER_SETUP markers")
    inner = join(lines[(start_i + 1):(end_i - 1)], '\n')
    golden = chomp(read(_GOLDEN_BASE_LOCK, String))
    @test inner == golden
end
