using AgentRuleLint

const ROOT = normpath(joinpath(@__DIR__, ".."))
const _CORPUS_REL = joinpath("test", "corpus", "test_integrity_hits_skip_reason.jl")

function _skip_reason_cfg_text()
    cfg = read(joinpath(ROOT, ".AgentRuleLint.jl.toml"), String)
    return string(
        cfg,
        """

        [rules."test-integrity-skip-reason"]
        level = "deny"
        """,
    )
end

function _skip_reason_skip_hits(root::AbstractString)
    cfg_dir = abspath(mktempdir())
    try
        cfg_path = joinpath(cfg_dir, ".AgentRuleLint.jl.toml")
        write(cfg_path, _skip_reason_cfg_text())
        res = AgentRuleLint.check(root; paths = [_CORPUS_REL], config_path = cfg_path)
        return filter(
            d ->
                d.rule_id == "test-integrity-skip-reason" &&
                    occursin("@test_skip requires", d.message) &&
                    !d.suppressed,
            res.violations,
        )
    finally
        rm(cfg_dir, recursive = true, force = true)
    end
end

hits = _skip_reason_skip_hits(ROOT)
line1 = any(d -> d.span.start_line == 1, hits)
line4 = any(d -> d.span.start_line == 4, hits)
if line1 && line4
    exit(0)
elseif line1 && !line4
    exit(42)
else
    exit(2)
end