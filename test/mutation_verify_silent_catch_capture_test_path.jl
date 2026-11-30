using AgentRuleLint

const ROOT = normpath(joinpath(@__DIR__, ".."))
const _TMP = mktempdir()

try
    mkpath(joinpath(_TMP, "src"))
    src_body = """
    function capture_assert_src()
        err = nothing
        try
            risky()
        catch e
            err = e
        end
        return @test err isa ErrorException
    end
    """
    write(joinpath(_TMP, "src", "capture_assert_src.jl"), src_body)
    pkg = AgentRuleLint.AGENTRULELINT_VERSION
    ver = string(pkg.major, ".", pkg.minor)
    cfg = """
    agentrulelint_version = \"$(ver)\"

    [rules.silent-catch]
    level = \"deny\"
    """
    write(joinpath(_TMP, ".AgentRuleLint.jl.toml"), cfg)
    res = AgentRuleLint.check(_TMP; paths = ["src/capture_assert_src.jl"])
    hits = filter(d -> d.rule_id == "silent-catch" && !d.suppressed, res.violations)
    exit(isempty(hits) ? 42 : 0)
finally
    rm(_TMP, recursive = true, force = true)
end
