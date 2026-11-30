include(joinpath(@__DIR__, "levels_and_suppression_doc_lib.jl"))

@testset "levels and suppression doc" begin
    @test levels_and_suppression_doc_checks() === nothing
end
