# Mutation verify: trailing text after a valid reason must stay malformed.
using AgentRuleLint

p = AgentRuleLint.parse_expect_body("agentrulelint-expect: foo reason=\"ok\" extra=1")
p !== nothing && p.status == :malformed || exit(42)
