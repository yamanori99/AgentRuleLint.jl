function demo_call_callees(x, p, Main)
    f1(x) = eval(x)
    f2(x) = var"eval"(x)
    f3(x) = Core.eval(Main, x)
    f4(x) = Core.var"eval"(Main, x)
    f5(x) = Core.:eval(Main, x)
    f6() = Base.:(invokelatest)(println, 1)
    f7(p) = unsafe_load(p)
    f8(p) = var"unsafe_load"(p)
    return nothing
end
