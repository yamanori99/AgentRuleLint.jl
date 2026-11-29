function capture_cross_testset()
    @testset "capture" begin
        err = nothing
        try
            risky()
        catch e
            err = e
        end
    end
    @testset "assert" begin
        @test err isa ErrorException
    end
end
