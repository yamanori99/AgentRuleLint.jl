using AgentRuleLint
using Test

include(joinpath(@__DIR__, "git_test_helpers.jl"))

function _policy_builtin_levels(policy::AgentRuleLint.PolicyBundle)
    out = Dict{String, AgentRuleLint.Level.T}()
    for id in AgentRuleLint.DEFAULT_ACTIVE_BUILTIN_RULE_IDS
        spec = get(policy.rules, id, nothing)
        spec === nothing && throw(ArgumentError("missing built-in rule $id"))
        out[id] = spec.level
    end
    return out
end

function _no_config_temp_repo()
    tmp = mktempdir()
    AgentRuleLint.git_run_scope() do
        init_git_repo!(tmp)
    end
    return tmp
end

@testset "default built-in policy" begin
    @testset "no config and init config enable the same built-ins at the same levels" begin
        root = abspath(ROOT)
        builtin = AgentRuleLint.default_policy(root)
        init_raw = AgentRuleLint.render_init_config()
        init = AgentRuleLint.policy_from_dict(
            AgentRuleLint.load_toml_string(init_raw, AgentRuleLint.CONFIG_FILENAME),
            joinpath(root, AgentRuleLint.CONFIG_FILENAME),
        )
        @test _policy_builtin_levels(builtin) == _policy_builtin_levels(init)
    end

    @testset "init template is not weaker than built-in defaults" begin
        init_raw = AgentRuleLint.render_init_config()
        builtin = AgentRuleLint.default_policy(ROOT)
        init = AgentRuleLint.policy_from_dict(
            AgentRuleLint.load_toml_string(init_raw, AgentRuleLint.CONFIG_FILENAME),
            joinpath(ROOT, AgentRuleLint.CONFIG_FILENAME),
        )
        for id in AgentRuleLint.DEFAULT_ACTIVE_BUILTIN_RULE_IDS
            @test haskey(init.rules, id)
            b = builtin.rules[id]
            i = init.rules[id]
            @test i.level == b.level
        end
    end

    @testset "no config: runtests include removal is flagged" begin
        tmp = _no_config_temp_repo()
        try
            mkpath(joinpath(tmp, "test"))
            write(joinpath(tmp, "test", "runtests.jl"), "include(\"test_a.jl\")\n")
            write(joinpath(tmp, "test", "test_a.jl"), "@test true\n")
            AgentRuleLint.git_run_scope() do
                git_commit_all!(tmp, "base")
                write(joinpath(tmp, "test", "runtests.jl"), "include(\"test_b.jl\")\n")
                git_commit_all!(tmp, "head")
            end
            res = AgentRuleLint.check(tmp; diff_base = "HEAD^1")
            hits = filter(
                d -> d.rule_id == "test-integrity" && !d.suppressed && occursin("runtests.jl", d.message),
                res.violations,
            )
            @test !isempty(hits)
        finally
            rm(tmp; recursive = true, force = true)
        end
    end

    @testset "no config: silent catch is flagged" begin
        tmp = _no_config_temp_repo()
        try
            corpus = joinpath(ROOT, "test", "corpus", "silent_catch_empty.jl")
            rel = "test/silent_catch_empty.jl"
            mkpath(dirname(joinpath(tmp, rel)))
            cp(corpus, joinpath(tmp, rel); force = true)
            AgentRuleLint.git_run_scope() do
                git_commit_all!(tmp, "add catch")
            end
            res = AgentRuleLint.check(tmp; paths = [rel])
            hits = filter(d -> d.rule_id == "silent-catch" && !d.suppressed, res.violations)
            @test !isempty(hits)
        finally
            rm(tmp; recursive = true, force = true)
        end
    end
end
