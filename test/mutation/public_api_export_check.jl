include("mutation_lib.jl")

const _DETECT = _MUTATION_VERIFY_DETECTED_EXIT

run_source_mutation(;
    name = "public API must not export check",
    rel_path = "src/AgentRuleLint.jl",
    needle = "module AgentRuleLint\n\nusing Git",
    replacement = "module AgentRuleLint\nexport check\n\nusing Git",
    verify = root -> begin
        test_path = joinpath(root, "test", "test_public_api_surface.jl")
        script = """
        using Test
        try
          include($(repr(test_path)))
          exit(0)
        catch err
          err isa Test.TestException && exit($_DETECT)
          rethrow()
        end
        """
        return mutation_verify_script(root, script; dir = root)
    end,
)
