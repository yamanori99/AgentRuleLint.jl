@test_skip false
@test_skip ""
@test_skip "   "
@test_skip "$(1)" false
@test_skip "ok" false context = "x"
@test_broken false
# unrelated
# also unrelated
@test_broken 1 == 2
@test_broken "#123" == 1
@test 1 == 1 skip = true
@test 1 == 2 broken = true
@test 1 == 1 skip = cond broken = true context = "x"
if VERSION < v"1.11"
    @test_skip false
    @test_broken false
end
@testset "nested skip reasons" begin
    @test_skip false
    @test 1 skip = true
end
