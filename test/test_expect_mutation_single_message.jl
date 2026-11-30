# Mutation verify: distinct malformed cases must not share one generic message.
using AgentRuleLint

a = AgentRuleLint.parse_expect_body("agentrulelint-expect: foo reason=\"ok\" extra=1").message
b = AgentRuleLint.parse_expect_body("agentrulelint-expect: silent-catch").message
a == b && exit(42)