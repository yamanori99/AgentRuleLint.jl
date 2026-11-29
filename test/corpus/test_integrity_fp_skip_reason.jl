@test_skip "later" false
@test_skip "platform limit" 1 == 2
@test_broken 1 == 2 #35
# https://github.com/yamanori99/AgentRuleLint.jl/issues/35
@test_broken false
@test 1 == 1 skip = true #123
@test 1 == 2 broken = true # https://github.com/foo/bar/issues/99
@test 1 == 1 skip = false
@test 1 == 1 broken = false
if VERSION < v"1.11"
    @test_skip "julia too old" 1 == 1
    #36
    @test_broken 1 == 1
end
@testset "allowed skips" begin
    @test_skip "later" 1 == 1
    @test 1 == 1 broken = true #40
end
