using AgentRuleLint
using Test

@testset "slice fix does not bump fingerprint v1 for existing anchors" begin
    root = mktempdir()
    try
        cfg = read(joinpath(@__DIR__, "..", ".AgentRuleLint.jl.toml"), String)
        write(joinpath(root, ".AgentRuleLint.jl.toml"), cfg)
        mkpath(joinpath(root, "test", "corpus"))
        rel = joinpath("test", "corpus", "ascii_codename.jl")
        write(joinpath(root, rel), "x = \"INTERNAL_CODENAME\"\n")
        res = AgentRuleLint.check(root; paths = [rel])
        d = only(filter(x -> x.rule_id == "project/no-internal-codename", res.violations))
        @test d.fingerprint == "v1:475cbd9c9d8ddf2872d94fb67832748d4ce7a53a"

        write(joinpath(root, rel), "x = \"INTERNAL_CODENAME🙂\"\n")
        res2 = AgentRuleLint.check(root; paths = [rel])
        d2 = only(filter(x -> x.rule_id == "project/no-internal-codename", res2.violations))
        @test d2.fingerprint == "v1:475cbd9c9d8ddf2872d94fb67832748d4ce7a53a"
    finally
        rm(root; force = true, recursive = true)
    end
end

@testset "multibyte end-column anchor gains a stable v1 fingerprint" begin
    root = mktempdir()
    try
        cfg = read(joinpath(@__DIR__, "..", ".AgentRuleLint.jl.toml"), String) * """

        [[project_rules]]
        id = "unicode-literal-probe"
        level = "deny"
        paths = ["probe/**"]
        forbid_literals = ["TE🙂"]
        intent = "test fixture"
        do_not = "n/a"
        """
        write(joinpath(root, ".AgentRuleLint.jl.toml"), cfg)
        mkpath(joinpath(root, "probe"))
        write(joinpath(root, "probe/hit.md"), "prefix TE🙂ST suffix\n")
        res = AgentRuleLint.check(root; paths = ["probe/hit.md"])
        d = only(filter(x -> x.rule_id == "project/unicode-literal-probe", res.violations))
        @test d.fingerprint == "v1:6f590ddb428cc91320a6970bc9cec6cb6e0129ed"
    finally
        rm(root; force = true, recursive = true)
    end
end