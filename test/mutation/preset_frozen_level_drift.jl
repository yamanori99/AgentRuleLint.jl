include("mutation_lib.jl")

const _DETECT = _MUTATION_VERIFY_DETECTED_EXIT

run_source_mutation(;
    name = "frozen preset default level drift",
    rel_path = "src/presets.jl",
    needle = "level = spec === nothing ? default_level : spec.level",
    replacement = "level = spec === nothing ? Level.ALLOW : spec.level",
    verify = root -> begin
        script = """
        using AgentRuleLint
        pol = AgentRuleLint.policy_from_dict(
            AgentRuleLint.load_toml_string(
                "agentrulelint_version = \\"0.1\\"\\npresets = [\\"shell-safety\\"]\\n",
                AgentRuleLint.CONFIG_FILENAME,
            ),
            AgentRuleLint.CONFIG_FILENAME,
        )
        want = AgentRuleLint.preset_frozen_default_level(
            "shell-safety",
            AgentRuleLint.SHELL_SAFETY_PRESET_ID,
        )
        pol.shell_safety.active || exit(0)
        pol.shell_safety.level == want || exit($_DETECT)
        exit(0)
        """
        return mutation_verify_script(root, script; dir = root)
    end,
)
