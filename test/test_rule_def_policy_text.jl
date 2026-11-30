using AgentRuleLint
using Test

const _DO_NOT_FORBIDDEN_FRAGMENTS = (
    "`",
    "@",
    "eval",
    "ccall",
    "Meta.parse",
    "invokelatest",
    "Expr(",
    "pkill",
    "killall",
    "sudo",
    "split",
    "alias",
)

"""Substring match for punctuation; identifier-token match for technique names (so `evaluation` ≠ `eval`)."""
function _do_not_has_forbidden_fragment(text::AbstractString, frag::AbstractString)
    if frag in ("`", "@", "Expr(", "Meta.parse")
        return occursin(frag, text)
    end
    word = String(frag)
    for token in eachmatch(r"[A-Za-z_][A-Za-z0-9_]*", text)
        token.match == word && return true
    end
    return false
end

function _do_not_has_forbidden_digit(text::AbstractString)
    for c in text
        isdigit(c) && return true
    end
    return false
end

@testset "RuleDef policy text completeness" begin
    @testset "every built-in RuleDef has intent, do_not, fix, and classification" begin
        for def in AgentRuleLint.RULE_DEFS
            @test !isempty(strip(def.intent))
            @test !isempty(strip(def.do_not))
            @test !isempty(strip(def.fix))
            @test def.classification isa AgentRuleLint.RuleClassification.T
        end
    end

    @testset "built-in do_not text has no evasion manual fragments" begin
        for def in AgentRuleLint.RULE_DEFS
            dn = def.do_not
            for frag in _DO_NOT_FORBIDDEN_FRAGMENTS
                if _do_not_has_forbidden_fragment(dn, frag)
                    @error "forbidden do_not fragment" rule_id = def.id fragment = frag do_not = dn
                    @test false
                end
            end
            if _do_not_has_forbidden_digit(dn)
                @error "do_not contains a digit" rule_id = def.id do_not = dn
                @test false
            end
        end
    end
end
