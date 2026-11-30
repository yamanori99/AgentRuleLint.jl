@testset "syntax name resolution (Part B items 1–4)" begin
    root = ROOT
    ver = agentrulelint_version_pin()

    function unsafe_cfg(strict::Bool = false)
        preset = strict ? "\npresets = [\"unsafe-boundary/strict\"]\n" : ""
        strict_rule =
            strict ?
            """
            [rules."unsafe-boundary/strict"]
            level = "deny"
            """ : ""
        return """
        agentrulelint_version = "$(ver)"
        default_format = "human"
        $preset
        [rules.unsafe-boundary]
        level = "deny"
        allow_modules = []
        allow_globs = []
        $strict_rule
        """
    end

    function ti_cfg()
        return """
        agentrulelint_version = "$(ver)"
        default_format = "human"
        [rules.test-integrity]
        level = "deny"
        [rules."test-integrity-skip-reason"]
        level = "deny"
        """
    end

    function unsafe_hits(relpath::AbstractString; strict::Bool = false)
        dir = mktempdir()
        try
            write(joinpath(dir, ".AgentRuleLint.jl.toml"), unsafe_cfg(strict))
            mkpath(joinpath(dir, "test", "corpus"))
            cp(joinpath(root, relpath), joinpath(dir, relpath); force = true)
            res = AgentRuleLint.check(dir; paths = [relpath])
            rids = strict ?
                ("unsafe-boundary", AgentRuleLint.UNSAFE_BOUNDARY_STRICT_PRESET_ID) :
                ("unsafe-boundary",)
            return filter(d -> d.rule_id in rids && !d.suppressed, res.violations)
        finally
            rm(dir, recursive = true, force = true)
        end
    end

    @testset "qualified and var macro names match plain forms" begin
        rel = joinpath("test", "corpus", "name_resolution_macros.jl")
        plain = unsafe_hits(rel; strict = true)
        @test !isempty(plain)
        @test any(d -> occursin("assume_effects", d.message), plain)
        @test count(d -> occursin("assume_effects", d.message), plain) >= 2
        @test count(d -> occursin("inbounds", d.message), plain) >= 2
        @test count(d -> occursin("@eval", d.message), plain) >= 2
    end

    @testset "var and quote call callees match plain forms" begin
        rel = joinpath("test", "corpus", "name_resolution_calls.jl")
        hits = unsafe_hits(rel)
        @test count(d -> occursin("eval", d.message), hits) >= 4
        @test any(d -> occursin("invokelatest", d.message), hits)
        @test count(d -> occursin("unsafe", d.message), hits) >= 2
    end

    @testset "@var test macros match plain forms" begin
        rel = joinpath("test", "corpus", "name_resolution_test_macros.jl")
        dir = mktempdir()
        try
            write(joinpath(dir, ".AgentRuleLint.jl.toml"), ti_cfg())
            mkpath(joinpath(dir, "test", "corpus"))
            cp(joinpath(root, rel), joinpath(dir, rel); force = true)
            res = AgentRuleLint.check(dir; paths = [rel])
            ti = filter(d -> d.rule_id == "test-integrity" && !d.suppressed, res.violations)
            skip = filter(d -> d.rule_id == "test-integrity-skip-reason" && !d.suppressed, res.violations)
            @test !isempty(ti)
            @test length(skip) >= 2
            var_lines = Set(d.span.start_line for d in skip if d.span.start_line in (5, 8))
            @test var_lines == Set((5, 8))
        finally
            rm(dir, recursive = true, force = true)
        end
    end

    @testset "silent-catch var and quote rethrow forms" begin
        for f in (
                "silent_catch_var_rethrow_ok.jl",
                "silent_catch_isa_or_rethrow.jl",
            )
            rel = joinpath("test", "corpus", f)
            res = AgentRuleLint.check(root; paths = [rel])
            hits = filter(d -> d.rule_id == "silent-catch" && !d.suppressed, res.violations)
            @test isempty(hits)
        end
    end

    @testset "fail closed on unresolved var node shape" begin
        src = "var\"eval\"(x)\n"
        tree = AgentRuleLint.parse_source(src; syntax_version = VERSION)
        var_node = nothing
        var_pos = 0
        function find_var(n, p)
            if AgentRuleLint.syntax_kind(n) == AgentRuleLint.KVar
                var_node = n
                var_pos = p
                return
            end
            for (c, cp) in AgentRuleLint._child_positions(n, p)[1]
                find_var(c, cp)
            end
        end
        find_var(tree, 1)
        var_node === nothing && error("expected var node")
        id = nothing
        id_pos = 0
        for (c, cp) in AgentRuleLint._child_positions(var_node, var_pos)[1]
            if AgentRuleLint.syntax_kind(c) == AgentRuleLint.KIdentifier
                id = c
                id_pos = cp
            end
        end
        id === nothing && error("expected identifier under var")
        @test_throws AgentRuleLint.InternalError AgentRuleLint._syntax_var_string_leaf(id, src, id_pos)
    end
end
