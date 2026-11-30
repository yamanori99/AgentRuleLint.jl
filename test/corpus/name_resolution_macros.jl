function demo_qualified_macros(x, A, i)
    f1() = @assume_effects :foldable 1 + 1
    f2() = Base.@assume_effects :foldable 1 + 1
    f3(A, i) = @inbounds A[i]
    f4(A, i) = Base.@inbounds A[i]
    f5(x) = @eval $x
    f6(x) = Base.@eval $x
    f7(x) = @var"eval" $x
    f8(A, i) = @var"inbounds" A[i]
    @generated f9(x) = :(x)
    @var"generated" g10(x) = :(x)
    return nothing
end
