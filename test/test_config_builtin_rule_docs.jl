@testset "built-in rule intent/do_not in config" begin
    function load_cfg(extra::AbstractString)
        pin = "$(AgentRuleLint.AGENTRULELINT_VERSION.major).$(AgentRuleLint.AGENTRULELINT_VERSION.minor)"
        body = "agentrulelint_version = \"$pin\"\n" * extra
        raw = AgentRuleLint.load_toml_string(body, "fixture")
        return AgentRuleLint.policy_from_dict(raw, joinpath(ROOT, ".AgentRuleLint.jl.toml"))
    end

    function config_msg(extra::AbstractString)
        try
            load_cfg(extra)
            return nothing
        catch err
            err isa AgentRuleLint.ConfigError && return err.msg
            rethrow()
        end
    end

    _DOC_MSG =
        "must not appear in config (built-in rule text is defined in the package; use agentrulelint explain"

    @testset "built-in rules reject intent and do_not" begin
        for (id, frag) in [
                ("silent-catch", "[rules.silent-catch]\nlevel = \"deny\"\nintent = \"custom\"\n"),
                ("silent-catch", "[rules.silent-catch]\nlevel = \"deny\"\ndo_not = \"custom\"\n"),
                (
                    "manifest-sync",
                    "[rules.manifest-sync]\nlevel = \"deny\"\nintent = \"custom\"\n",
                ),
                (
                    "shell-safety/process-pattern",
                    """
                    presets = [\"shell-safety\"]
                    [rules.\"shell-safety/process-pattern\"]
                    level = \"deny\"
                    do_not = \"custom\"
                    """,
                ),
            ]
            msg = config_msg(frag)
            msg === nothing && error("expected ConfigError for $id")
            @test occursin("rules.$id.", msg)
            @test occursin(_DOC_MSG, msg)
            @test occursin("explain $id", msg)
        end
    end

    @testset "project rules accept intent and do_not" begin
        @test load_cfg(
            """
            [[project_rules]]
            id = \"sample-rule\"
            level = \"warn\"
            paths = [\"a.jl\"]
            forbid_literals = [\"x\"]
            intent = \"Project intent text.\"
            do_not = \"Project do_not text.\"
            """,
        ) isa AgentRuleLint.PolicyBundle
        pol = load_cfg(
            """
            [[project_rules]]
            id = \"sample-rule\"
            paths = []
            forbid_literals = []
            intent = \"i\"
            do_not = \"d\"
            """,
        )
        pr = only(pol.project_rules)
        @test pr.intent == "i"
        @test pr.do_not == "d"
    end
end
