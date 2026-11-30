# Mutation verify: fix line requires a non-empty reason from the input.
using AgentRuleLint

msg = AgentRuleLint._malformed_expect_message("no reason given"; rule_ref = "silent-catch")
occursin("\n  fix:", msg) && exit(42)
