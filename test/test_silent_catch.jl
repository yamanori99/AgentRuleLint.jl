@testset "silent-catch rule" begin
    rel(p) = joinpath("test", "corpus", p)

    function silent_hits(path; suppressed = nothing)
        res = AgentRuleLint.check(ROOT; paths = [rel(path)])
        hits = filter(
            d -> d.rule_id == "silent-catch" && d.path == AgentRuleLint.normalize_path(rel(path)),
            res.violations,
        )
        unsup = filter(!d -> d.suppressed, hits)
        sup = filter(d -> d.suppressed, hits)
        if suppressed === true
            return !isempty(sup) && isempty(unsup)
        elseif suppressed === false
            return !isempty(unsup)
        end
        return !isempty(hits)
    end

    @testset "corpus should flag" begin
        for f in (
                "silent_catch_empty.jl",
                "silent_catch_underscore_nothing.jl",
                "silent_catch_log_only.jl",
                "silent_catch_branch_evasion.jl",
                "silent_catch_nested.jl",
                "silent_catch_assign_default.jl",
                "silent_catch_and_only_interrupt.jl",
                "silent_catch_or_true_evasion.jl",
                "silent_catch_fake_emit.jl",
                "silent_catch_info_not_warn.jl",
                "silent_catch_dead_rethrow.jl",
                "silent_catch_capture_log_only.jl",
                "silent_catch_capture_assert_in_if.jl",
                "silent_catch_capture_reassign.jl",
                "silent_catch_capture_and_call.jl",
                "silent_catch_capture_wrong_var.jl",
                "silent_catch_capture_nested_fn.jl",
                "silent_catch_capture_cross_testset.jl",
                "silent_catch_capture_assert_field_name.jl",
                "silent_catch_capture_assert_kwarg_name.jl",
                "silent_catch_capture_assert_shadowed_let.jl",
                "silent_catch_capture_reassign_local.jl",
                "silent_catch_capture_reassign_typed.jl",
                "silent_catch_capture_reassign_destructure.jl",
                "silent_catch_capture_reassign_begin.jl",
                "silent_catch_capture_reassign_if_stmt.jl",
                "silent_catch_capture_reassign_in_test_macro.jl",
                "silent_catch_capture_assert_in_eval.jl",
                "silent_catch_capture_assert_in_quote.jl",
                "silent_catch_capture_assert_after_return.jl",
                "silent_catch_capture_assert_vacuous_block.jl",
                "silent_catch_capture_assert_vacuous_self_eq.jl",
                "silent_catch_capture_assert_vacuous_isa_any.jl",
                "silent_catch_capture_assert_vacuous_or_true.jl",
                "silent_catch_capture_assert_vacuous_or_eq.jl",
                "silent_catch_capture_assert_vacuous_or_not_false.jl",
                "silent_catch_capture_assert_vacuous_or_true_lhs.jl",
                "silent_catch_capture_assert_after_continue.jl",
                "silent_catch_capture_assert_after_break.jl",
                "silent_catch_capture_assert_after_exit.jl",
                "silent_catch_capture_assert_after_begin_return.jl",
                "silent_catch_capture_assert_after_if_return.jl",
                "silent_catch_capture_assert_paren_return.jl",
                "silent_catch_capture_assert_after_and_return.jl",
                "silent_catch_capture_assert_skip_kw.jl",
                "silent_catch_capture_assert_broken_kw.jl",
                "silent_catch_capture_assert_shadow_lambda.jl",
                "silent_catch_capture_assert_shadow_comprehension.jl",
                "silent_catch_capture_assert_vacuous_or_chain3.jl",
                "silent_catch_capture_assert_vacuous_or_strict_eq.jl",
                "silent_catch_capture_assert_vacuous_ternary.jl",
                "silent_catch_capture_assert_vacuous_bit_or.jl",
                "silent_catch_capture_assert_vacuous_ifelse.jl",
                "silent_catch_evasion_isa_filter_return_false.jl",
                "silent_catch_evasion_isa_try_value_unasserted.jl",
                "silent_catch_evasion_and_interrupt_rethrow_only.jl",
                "silent_catch_evasion_anonymous_catch_exit_nonzero.jl",
                "silent_catch_evasion_anonymous_catch_exit_zero.jl",
                "silent_catch_evasion_anonymous_try_isa_unasserted.jl",
                "silent_catch_evasion_exit_zero.jl",
                "silent_catch_evasion_exit_bare.jl",
                "silent_catch_evasion_exit_var.jl",
            )
            @test silent_hits(f; suppressed = false)
        end
    end

    @testset "corpus should pass" begin
        for f in (
                "silent_catch_try_finally_ok.jl",
                "silent_catch_isa_or_rethrow.jl",
                "silent_catch_isa_call_or_rethrow.jl",
                "silent_catch_if_else_rethrow.jl",
                "silent_catch_interrupt_then_throw.jl",
                "silent_catch_var_rethrow_ok.jl",
                "silent_catch_fp_capture_assert_block.jl",
                "silent_catch_fp_capture_try_value.jl",
                "silent_catch_fp_capture_plain_test.jl",
                "silent_catch_fp_capture_qualified_test.jl",
                "silent_catch_fp_capture_toplevel.jl",
                "silent_catch_fp_catch_exit.jl",
                "silent_catch_fp_asserted_isa_try_value_assign.jl",
                "silent_catch_fp_asserted_isa_try_value_inline_test.jl",
            )
            @test !silent_hits(f; suppressed = false)
        end
    end

    @testset "expect suppresses anchored try" begin
        @test silent_hits("expect_anchor_try_ok.jl"; suppressed = true)
    end

    @testset "warn_counts_as_handling" begin
        root = mktempdir()
        try
            ver = agentrulelint_version_pin()
            cfg = """
            agentrulelint_version = \"$(ver)\"

            [rules.silent-catch]
            level = \"deny\"
            warn_counts_as_handling = true
            """
            write(joinpath(root, ".AgentRuleLint.jl.toml"), cfg)
            write(
                joinpath(root, "log_ok.jl"),
                """
                function ok_warn(e)
                    return try
                        risky()
                    catch e
                        @warn \"msg\" exception = e
                    end
                end
                """,
            )
            res = AgentRuleLint.check(root; paths = ["log_ok.jl"])
            hits = filter(d -> d.rule_id == "silent-catch" && !d.suppressed, res.violations)
            @test isempty(hits)
        finally
            rm(root, recursive = true, force = true)
        end
    end

    @testset "mutation: disabled swallow detection" begin
        res = AgentRuleLint.check(ROOT; paths = [rel("silent_catch_empty.jl")])
        @test any(d -> d.rule_id == "silent-catch" && !d.suppressed, res.violations)
    end

    @testset "mutation: isa-or-rethrow branch" begin
        @test silent_hits("silent_catch_or_true_evasion.jl"; suppressed = false)
    end

    @testset "macro detection uses macro_name AST" begin
        src = "try x() catch err\n        @info \"@warn\" exception = err\n    end\n"
        tree = AgentRuleLint.parse_source(src; syntax_version = VERSION)
        site = only(AgentRuleLint.collect_try_catch_sites(tree, src))
        body = site.catch_body
        body !== nothing || error("expected catch body")
        stmt, sp = only(AgentRuleLint._block_statements(body, site.catch_body_pos))
        @test AgentRuleLint._macrocall_name(stmt, src, sp) == "info"
        @test !AgentRuleLint._macro_is_warn(stmt, sp, src)
        @test silent_hits("silent_catch_info_not_warn.jl"; suppressed = false)
    end

    @testset "mutation: reachability branch" begin
        @test silent_hits("silent_catch_dead_rethrow.jl"; suppressed = false)
    end

    @testset "mutation: && must not propagate alone" begin
        @test silent_hits("silent_catch_and_only_interrupt.jl"; suppressed = false)
    end
end
