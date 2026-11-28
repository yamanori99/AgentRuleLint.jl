using AgentRuleLint
using Test

@testset "agentrulelint_version MAJOR.MINOR pin notation (#65)" begin
    pkg = AgentRuleLint.AGENTRULELINT_VERSION
    expect_pin = "$(pkg.major).$(pkg.minor)"

    function pin_toml(pin::AbstractString, extra::AbstractString = "")
        return "agentrulelint_version = $(repr(pin))\n$extra"
    end

    function write_config!(root::AbstractString, toml::AbstractString)
        write(joinpath(root, AgentRuleLint.CONFIG_FILENAME), toml)
        return nothing
    end

    function expect_config_error(f)
        try
            f()
            @test false
            return nothing
        catch err
            if err isa AgentRuleLint.ConfigError
                return err
            else
                rethrow(err)
            end
        end
    end

    @testset "accepted pin matches package major.minor" begin
        root = mktempdir()
        try
            write_config!(root, pin_toml(expect_pin))
            pol = AgentRuleLint.resolve_policy(root)
            @test pol.agentrulelint_version.major == pkg.major
            @test pol.agentrulelint_version.minor == pkg.minor
        finally
            rm(root, recursive = true, force = true)
        end
    end

    @testset "major.minor mismatch message unchanged" begin
        root = mktempdir()
        try
            write_config!(root, pin_toml("0.2"))
            err = expect_config_error(() -> AgentRuleLint.resolve_policy(root))
            @test err !== nothing
            @test err.msg == "agentrulelint_version pin 0.2.0 does not match AgentRuleLint $pkg"
        finally
            rm(root, recursive = true, force = true)
        end
    end

    @testset "rejected spellings" begin
        patch_msg =
            "agentrulelint_version only checks major.minor; write \"MAJOR.MINOR\" (for example \"0.1\") instead of a patch version"

        for (pin, want) in (
                ("=0.1.0", "agentrulelint_version \"=X.Y.Z\" is no longer accepted; write \"MAJOR.MINOR\" (for example \"0.1\")"),
                ("0.1.0", patch_msg),
                ("0.1.3", patch_msg),
                ("0", "agentrulelint_version must be \"MAJOR.MINOR\" (for example \"0.1\"); got invalid value \"0\""),
                ("v0.1", "agentrulelint_version must be \"MAJOR.MINOR\" (for example \"0.1\"); got invalid value \"v0.1\""),
                ("0.1-DEV", "agentrulelint_version must be \"MAJOR.MINOR\" (for example \"0.1\"); got invalid value \"0.1-DEV\""),
                (">=0.1", "agentrulelint_version must be \"MAJOR.MINOR\" (for example \"0.1\"); got invalid value \">=0.1\""),
                ("", "agentrulelint_version must be \"MAJOR.MINOR\" (for example \"0.1\"); got empty value"),
            )
            root = mktempdir()
            try
                write_config!(root, pin_toml(pin))
                err = expect_config_error(() -> AgentRuleLint.resolve_policy(root))
                @test err !== nothing
                @test err.msg == want
            finally
                rm(root, recursive = true, force = true)
            end
        end

        root = mktempdir()
        try
            write_config!(root, "agentrulelint_version = 1\n")
            err = expect_config_error(() -> AgentRuleLint.resolve_policy(root))
            @test err !== nothing
        finally
            rm(root, recursive = true, force = true)
        end
    end

    @testset "init writes major.minor from package version" begin
        root = mktempdir()
        try
            cd(root) do
                @test AgentRuleLint.cli_main(["init"]) == 0
            end
            body = read(joinpath(root, AgentRuleLint.CONFIG_FILENAME), String)
            @test occursin("agentrulelint_version = \"$expect_pin\"", body)
        finally
            rm(root, recursive = true, force = true)
        end
    end
end
