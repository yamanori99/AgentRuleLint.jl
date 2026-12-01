@testset "constant folding" begin
    src = "s = \"a\" * \"b\"\n"
    tree = AgentRuleLint.parse_source(src; syntax_version = VERSION)
    folds = AgentRuleLint.collect_folded_string_exprs(tree, src).folds
    vals = [f.value for f in folds]
    @test "ab" in vals
    full = only(filter(f -> f.value == "ab", folds))
    @test full.byte_start > 0
    @test full.byte_end >= full.byte_start

    @testset "char literal in concatenation" begin
        src = "x = \"MAR\" * 'K'\n"
        tree = AgentRuleLint.parse_source(src; syntax_version = VERSION)
        vals = [f.value for f in AgentRuleLint.collect_folded_string_exprs(tree, src).folds]
        @test "MARK" in vals
    end

    @testset "char literal in string()" begin
        src = "x = string(\"MAR\", 'K')\n"
        tree = AgentRuleLint.parse_source(src; syntax_version = VERSION)
        vals = [f.value for f in AgentRuleLint.collect_folded_string_exprs(tree, src).folds]
        @test "MARK" in vals
    end

    @testset "String([...]) folds bytes" begin
        for (src, want) in (
                ("x = String([77, 65, 82, 75])\n", "MARK"),
                ("x = String([0x4d, 0x41, 0x52, 0x4b])\n", "MARK"),
                ("x = String([101, 118])\n", "ev"),
            )
            tree = AgentRuleLint.parse_source(src; syntax_version = VERSION)
            vals = [f.value for f in AgentRuleLint.collect_folded_string_exprs(tree, src).folds]
            @test want in vals
        end
    end

    @testset "parens wrapper folds" begin
        src = "x = (\"MA\" * 'R') * 'K'\n"
        tree = AgentRuleLint.parse_source(src; syntax_version = VERSION)
        vals = [f.value for f in AgentRuleLint.collect_folded_string_exprs(tree, src).folds]
        @test "MARK" in vals
    end

    @testset "String([...]) parenthesized byte" begin
        src = "x = String([0x4d, (0x41), 0x52, 0x4b])\n"
        tree = AgentRuleLint.parse_source(src; syntax_version = VERSION)
        vals = [f.value for f in AgentRuleLint.collect_folded_string_exprs(tree, src).folds]
        @test "MARK" in vals
    end

    @testset "forbid_literals MARK (folded corpus)" begin
        mark_corpus = (
            "fold_char_star_mark.jl",
            "fold_string_char_mark.jl",
            "fold_string_hex_mark.jl",
            "fold_string_int_mark.jl",
        )
        cfg = """
        agentrulelint_version = \"$(agentrulelint_version_pin())\"

        [[project_rules]]
        id = \"mark-fold\"
        level = \"deny\"
        paths = [\"**\"]
        forbid_literals = [\"MARK\"]
        intent = \"\"
        do_not = \"\"
        """
        for file in mark_corpus
            root = abspath(mktempdir())
            try
                write(joinpath(root, ".AgentRuleLint.jl.toml"), cfg)
                cp(joinpath(@__DIR__, "corpus", file), joinpath(root, file))
                prepare_plain_check_root!(root)
                res = AgentRuleLint.check(root; paths = [file])
                hits = filter(
                    d -> d.rule_id == "project/mark-fold" && d.message == "forbidden literal matched (folded)",
                    res.violations,
                )
                @test length(hits) == 1
            finally
                rm(root, recursive = true, force = true)
            end
        end
    end
end
