# Mutation verify: every malformed message must include the shared accepted-form line.
using AgentRuleLint

msg = AgentRuleLint.parse_expect_body("agentrulelint-expect: foo reason=\"ok\" extra=1").message
occursin(AgentRuleLint.EXPECT_ACCEPTED_FORM, msg) || exit(42)
