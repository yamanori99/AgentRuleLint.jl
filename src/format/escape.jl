# Visible escapes for untrusted text in human/agent output (paths, excerpts, diffs).

const _BIDI_CONTROLS = (
    '\u200e',
    '\u200f',
    '\u061c',
    '\u202a',
    '\u202b',
    '\u202c',
    '\u202d',
    '\u202e',
    '\u2066',
    '\u2067',
    '\u2068',
    '\u2069',
)

function _human_output_escape_char(c::Char)
    cp = codepoint(c)
    c == '\t' && return "\\t"
    c == '\n' && return "\\n"
    c == '\r' && return "\\r"
    c == '\e' && return "\\e"
    cp == 0x7f && return "\\x7f"
    cp == 0x2028 && return "\\u2028"
    cp == 0x2029 && return "\\u2029"
    c in _BIDI_CONTROLS && return "\\u$(lpad(string(cp, base = 16), 4, '0'))"
    (cp <= 0x1f || cp in 0x80:0x9f) && return "\\x$(lpad(string(cp, base = 16), cp <= 0xff ? 2 : 4, '0'))"
    return nothing
end

"""
    escape_human_output_text(s) -> String

Replace C0/C1 controls, DEL, LS/PS (U+2028/U+2029), LRM/RLM/ALM, and bidi controls with
visible escapes (`\\n`, `\\t`, `\\e`, `\\x7f`, `\\u202e`, …). Printable Unicode (including CJK
and emoji) is unchanged. Tab always becomes `\\t` (not literal tab).
"""
function escape_human_output_text(s::AbstractString)
    buf = IOBuffer()
    for c in s
        esc = _human_output_escape_char(c)
        esc === nothing ? write(buf, c) : write(buf, esc)
    end
    return String(take!(buf))
end

"""Split on raw newlines, then escape each line (never escape-then-split)."""
function human_output_lines(s::AbstractString)
    return [escape_human_output_text(ln) for ln in split(s, '\n'; keepempty = false)]
end
