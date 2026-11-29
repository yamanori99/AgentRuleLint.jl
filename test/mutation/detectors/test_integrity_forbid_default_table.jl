using AgentRuleLint

lvl = AgentRuleLint.test_integrity_builtin_level(AgentRuleLint.TestIntegrityDetection.TRIVIAL_TEST)
lvl == AgentRuleLint.Level.FORBID || exit(42)
exit(0)
