include(joinpath(@__DIR__, "ti_integrity_classification_doc_lib.jl"))

@testset "test-integrity classification doc" begin
    @test _ti_class_run_checks(ROOT) === nothing
end
