# Shared skip-reason hit corpus for tests and mutation verify (not committed under test/corpus/).

const TI_SKIP_REASON_HITS_SRC = raw"""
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
@test 2 + 2 == 4 skip = true
@test 3 + 3 == 6 broken = true
@test 2 + 2 == 4 skip = cond broken = true context = "x"
if VERSION < v"1.11"
    @test_skip false
    @test_broken false
end
@testset "nested skip reasons" begin
    @test_skip false
    @test 2 skip = true
end
"""