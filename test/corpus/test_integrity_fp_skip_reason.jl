@test 2 + 2 == 4 broken = true #35
# https://github.com/yamanori99/AgentRuleLint.jl/issues/35
@test 3 + 3 == 6 skip = true #123
@test 1 + 1 == 2 broken = true # https://github.com/foo/bar/issues/99
@test 1 + 1 == 2 skip = false
@test 1 + 1 == 2 broken = false
if VERSION < v"1.11"
    #36
    @test 1 + 1 == 2 broken = true
end
@testset "allowed keyword skips" begin
    @test 2 + 2 == 4 broken = true #40
end
