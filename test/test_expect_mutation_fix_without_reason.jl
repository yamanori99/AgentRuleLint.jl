# Mutation verify: no fix line when reason is missing from the input.
using AgentRuleLint

msg = AgentRuleLint.parse_expect_body("agentrulelint-expect: silent-catch").message
occursin("\n  fix:", msg) && exit(42)