include("mutation_lib.jl")

const _DETECT = _MUTATION_VERIFY_DETECTED_EXIT

run_source_mutation(;
    name = "DiagnosticRecord JSON lower omits disposition field",
    rel_path = "src/format/records.jl",
    needle = "        val = getfield(r, sym)",
    replacement = "        sym === :disposition && continue\n        val = getfield(r, sym)",
    verify = root -> begin
        script = """
        using AgentRuleLint, JSON, JSONSchema
        d = AgentRuleLint.Violation(
            "expect-audit",
            AgentRuleLint.Origin.AGENTRULELINT,
            AgentRuleLint.Level.FORBID,
            "test/corpus/block_expect.jl",
            AgentRuleLint.Span(1, 1, 60, 1),
            1,
            "v1:" * repeat('a', 40),
            AgentRuleLint.ExpectStatus.UNFULFILLED,
            false,
            "msg",
            "",
            "",
        )
        cs = AgentRuleLint.ConfigSource()
        res = AgentRuleLint.CheckResult([d], true, 1, cs, AgentRuleLint.OutputFormat.JSON, 20, 0, 1)
        js = AgentRuleLint.format_json(res)
        diag = JSON.parse(
            only(
                l for l in split(strip(js), '\\n'; keepempty = false) if
                    JSON.parse(l; dicttype = Dict{String, Any})["type"] == "diagnostic"
            );
            dicttype = Dict{String, Any},
        )
        haskey(diag, "disposition") && exit(0)
        schema_path = joinpath($(repr(root)), "schemas", "check-jsonl.schema.json")
        full = JSON.parse(read(schema_path, String); dicttype = Dict{String, Any})
        validator = JSONSchema.Schema(
            Dict(
                "\\\$defs" => full["\\\$defs"],
                "oneOf" => full["items"]["oneOf"],
            ),
        )
        validate(validator, diag) === nothing && exit(0)
        exit($_DETECT)
        """
        return mutation_verify_script(root, script; dir = root)
    end,
)