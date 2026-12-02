const SILENT_CATCH_ID = "silent-catch"

function _silent_catch_fix_for_path(path::AbstractString, rule::RuleSpec)
    p = normalize_path(path)
    if startswith(p, "test/")
        t = get(rule.extra, :fix_test, "")
        !isempty(t) && return t
    end
    return rule.fix
end

function _silent_catch_warn_counts(rule::RuleSpec)
    return get(rule.extra, :warn_counts_as_handling, "false") == "true"
end

function _push_silent_catch_violation!(
        diags::Vector{Violation},
        rule::RuleSpec,
        path::String,
        source::AbstractString,
        site::TryCatchSite,
        msg::String,
    )
    _, sp = span_for_line(source, site.try_line)
    push!(
        diags,
        Violation(
            SILENT_CATCH_ID,
            rule.origin,
            rule.level,
            path,
            sp,
            site.try_line,
            "",
            ExpectStatus.NONE,
            false,
            msg,
            rule.intent,
            rule.do_not,
        ),
    )
    return nothing
end

function run_silent_catch(fc::FileContext, policy::PolicyBundle)
    rule = get(policy.rules, SILENT_CATCH_ID, nothing)
    rule === nothing && return Violation[]
    rule.level == Level.ALLOW && return Violation[]
    path = fc.parsed.path
    source = fc.parsed.normalized
    tree = fc.tree
    tree === nothing && return Violation[]
    warn_counts = _silent_catch_warn_counts(rule)
    diags = Violation[]
    for site in collect_try_catch_sites(tree, source)
        body = site.catch_body
        body === nothing && continue
        swallows = catch_swallows_exception(
            body,
            site.catch_body_pos,
            source,
            site.catch_var;
            warn_counts_as_handling = warn_counts,
        )
        swallows || continue
        if startswith(path, "test/") &&
                captured_exception_test_asserted(tree, source, site)
            continue
        end
        dodge = catch_var_dodge_name(site.catch_var)
        msg = dodge ?
            "catch binding named with a leading underscore is never rethrown" :
            "no rethrow or throw on an unhandled path"
        _push_silent_catch_violation!(diags, rule, path, source, site, msg)
    end
    return diags
end

const _SILENT_CATCH_EXPLAIN_ANCHOR = """
The `try` keyword line of the `try`/`catch` (or `try`/`catch`/`finally`) expression.
"""

const _SILENT_CATCH_EXPLAIN_DETAIL = """
Flags catch-all handlers whose body does not rethrow or throw on unhandled paths: empty catch,
assignments or `nothing` only, log-only handlers, and `if` branches without a propagating `else`.

Legitimate patterns include `e isa T || rethrow()`, `if e isa T ... else rethrow() end`,
unconditional `rethrow()` / `throw(...)`, and `exit(<non-zero literal>)` on the error path.
Under `test/` only, a single-statement `catch` whose body is only `err isa T` (infix or call `isa`) as
the `try` value is not reported when that value is asserted: stored in a variable with a later
`@test`, or used directly as the condition of `@test`. Unasserted try-value `isa` filters and
`exit(0)`, `exit()`, or `exit(nonliteral)` are not exempt.

Under `test/` only: a catch body that does nothing but bind the caught exception to a variable
(or return it as the value of the `try` expression) is not reported when, in the same capture
scope (function, `@testset`, or file top level) and after the `try` statement, that variable
appears in at least one direct `@test` or qualified `Test.@test` assertion (statement position or
`return @test ...`) before any reassignment, opaque macro/quote/`@eval` statement, control transfer
(`continue`, `break`, `return`, `exit`, short-circuit `&& return`, or `if` branches that may
exit), or unreachable code. `@test` with active `skip=` or `broken=` does not qualify. The
condition must be able to fail on the captured value: vacuous conditions, semicolon-block tails
like `(err; true)`, `err === err`, `err isa Any`, multi-operand `||` / `|` chains with a
always-true or vacuous operand, literal `|| 1 === 1`, `cond ? true : true`, `ifelse(true, true,
err)`, and other short-circuit forms called out in corpus tests do not satisfy the exemption.
Only value references to the captured binding count (not field names after `.`, not keyword argument
names, not `let` shadowing, not lambda/comprehension/`do` parameter shadowing). Out of scope here
(syntax-only limits; see corpus): type-level vacuity (`err !== missing`, wide `Union` `isa`),
helpers/macros that always return true, and uncalled functions. Production code keeps the default
fail-closed rule because exception capture without propagation outside tests is unsafe.
`@test_throws`, `@testset`-level checks, asserts inside `@eval`/`quote`/other macros, and
macro-generated or unparseable data flow stay reported.

Configure whether `@warn ... exception=...` alone counts as handling via
`[rules.silent-catch]` `warn_counts_as_handling` (default: false).
"""

function silent_catch_explain_extra()
    return Dict{Symbol, String}(
        :anchor_line => strip(_SILENT_CATCH_EXPLAIN_ANCHOR),
        :detail => strip(_SILENT_CATCH_EXPLAIN_DETAIL),
    )
end

const SILENT_CATCH_RULE_DEF = RuleDef(
    SILENT_CATCH_ID,
    Origin.AGENTRULELINT,
    Level.WARN,
    "Surface try/catch blocks that hide failures instead of rethrowing or throwing on unhandled paths.",
    "Use empty catch bodies, log-only handlers, or partial branches without rethrow to silence errors.",
    "Catch only the expected exception type; rethrow() otherwise.",
    "catch block swallows exceptions",
    RuleClassification.HEURISTIC,
    Dict{Symbol, String}(
        :warn_counts_as_handling => "false",
        :fix_test =>
            "Assert the exception with @test_throws ExceptionType r\"message\" expr (Julia 1.13 three-argument form); keep every existing message check.",
    ),
    "silent_catch.jl",
    "test_silent_catch.jl",
    ("test/corpus/silent_catch_empty.jl",),
)
