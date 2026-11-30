include(joinpath(@__DIR__, "github_actions_example_lib.jl"))

@testset "github actions example workflow" begin
    @test github_actions_example_checks() === nothing
end
