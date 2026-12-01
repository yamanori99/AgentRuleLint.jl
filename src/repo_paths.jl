"""
    normalize_path(p) -> String

Canonical `/`-separated repo-relative path form. User-supplied paths and globs must
pass through this at the input boundary (`\\` is a separator on every OS).
"""
function normalize_path(p::AbstractString)
    s = replace(String(p), '\\' => '/')
    while occursin("//", s)
        s = replace(s, "//" => "/")
    end
    while startswith(s, "./")
        s = s[3:end]
    end
    return s
end
