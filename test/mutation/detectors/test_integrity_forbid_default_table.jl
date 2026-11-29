using AgentRuleLint

lvl = AgentRuleLint.TEST_INTEGRITY_DETECTION_DEFAULT_LEVEL[AgentRuleLint.TestIntegrityDetection.TRIVIAL_TEST]
lvl == AgentRuleLint.Level.FORBID || exit(42)
exit(0)
