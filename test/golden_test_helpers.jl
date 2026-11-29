const OUTPUT_GOLDEN_VERSION_PLACEHOLDER = "<VERSION>"
const OUTPUT_GOLDEN_GIT_EXECUTABLE_PLACEHOLDER = "<GIT>"
const OUTPUT_GOLDEN_GIT_VERSION_PLACEHOLDER = "<GIT_VERSION>"
const OUTPUT_GOLDEN_PARSER_PLACEHOLDER = "<PARSER>"
const OUTPUT_GOLDEN_SYNTAX_VERSION_PLACEHOLDER = "<SYNTAX_VERSION>"

function _golden_substitute_runtime(
        text::AbstractString;
        git_executable::AbstractString = "",
        git_version::AbstractString = "",
    )
    t = String(text)
    ver = string(AgentRuleLint.AGENTRULELINT_VERSION)
    !isempty(git_executable) &&
        (t = replace(t, git_executable => OUTPUT_GOLDEN_GIT_EXECUTABLE_PLACEHOLDER))
    !isempty(git_version) &&
        (t = replace(t, git_version => OUTPUT_GOLDEN_GIT_VERSION_PLACEHOLDER))
    t = replace(t, ver => OUTPUT_GOLDEN_VERSION_PLACEHOLDER)
    t = replace(t, AgentRuleLint.parser_rev_string() => OUTPUT_GOLDEN_PARSER_PLACEHOLDER)
    parse_ver, _ = AgentRuleLint.resolve_target_syntax_version(ROOT)
    t = replace(
        t,
        AgentRuleLint.format_syntax_version(parse_ver) => OUTPUT_GOLDEN_SYNTAX_VERSION_PLACEHOLDER,
    )
    return t
end

function _golden_normalize_text(
        text::AbstractString;
        git_executable::AbstractString = "",
        git_version::AbstractString = "",
    )
    stripped = AgentRuleLint.strip_ansi(text)
    return _golden_substitute_runtime(stripped; git_executable, git_version)
end

"""Drop the JSONL header object (`"type":"header"`)."""
# True when human check output still uses Julia logging box-drawing.
function human_output_uses_box_drawing(text::AbstractString)
    return occursin('┌', text) || occursin('│', text) || occursin('└', text)
end

function _golden_json_without_header(text::AbstractString)
    lines = split(text, '\n'; keepempty = true)
    kept = String[]
    for line in lines
        isempty(line) && (push!(kept, line); continue)
        if occursin("\"type\":\"header\"", line) || occursin("\"type\": \"header\"", line)
            continue
        end
        push!(kept, line)
    end
    return join(kept, '\n')
end
