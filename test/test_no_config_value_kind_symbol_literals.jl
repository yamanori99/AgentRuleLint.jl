# Guard: config key table `kind` must use ConfigValueKind enum members, not Symbol literals.

@testset "src/ ConfigValueKind Symbol literal guard" begin
    path = joinpath(ROOT, "src", "config_keys.jl")
    text = read(path, String)
    sym_kinds = String[]
    for m in eachmatch(r"ConfigKeyEntry\([^,]+,\s*:([a-z_]+)\s*,", text)
        push!(sym_kinds, m.captures[1])
    end
    @test isempty(sym_kinds) || error(
        "config_keys.jl: Symbol kind literal(s): $(join(sym_kinds, ", "))",
    )
end
