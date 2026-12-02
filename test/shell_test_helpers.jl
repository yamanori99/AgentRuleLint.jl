# Shared helpers for spawning Git Bash / POSIX shell scripts in Pkg.test.
# On Windows, Git Bash from Git for Windows is required (GitHub Actions windows-latest provides it).

const _SHELL_GIT_BASH_REL = ("Git", "bin", "bash.exe")

function _shell_program_files_variants()
    out = String[]
    for v in ("PROGRAMFILES", "ProgramFiles", "PROGRAMFILES(X86)", "ProgramFiles(x86)")
        haskey(ENV, v) || continue
        push!(out, ENV[v])
    end
    Sys.iswindows() && push!(out, "C:\\Program Files", "C:\\Program Files (x86)")
    return unique(out)
end

"""
    shell_bash_executable() -> String

Absolute path to bash. On Windows, Git Bash (`bash.exe` under Git for Windows); on
macOS/Linux, `/bin/bash` if present, otherwise `bash` from `PATH` (verified with `--version`).
Fails closed when bash cannot be found.
"""
function shell_bash_executable()::String
    if Sys.iswindows()
        for root in _shell_program_files_variants()
            cand = joinpath(root, _SHELL_GIT_BASH_REL...)
            if isfile(cand)
                return abspath(cand)
            end
        end
        for name in ("bash.exe", "bash")
            proc = run(ignorestatus(pipeline(`where.exe $name`; stdout = IOBuffer())), wait = true)
            if proc.exitcode == 0
                line = strip(String(take!(proc.stdout)))
                first = split(line, '\n')[1]
                isfile(first) && return abspath(first)
            end
        end
        error(
            "Git Bash is required on Windows: install Git for Windows so bash.exe is available " *
                "(e.g. \"C:\\Program Files\\Git\\bin\\bash.exe\"). GitHub Actions windows-latest includes it.",
        )
    end
    if isfile("/bin/bash")
        return "/bin/bash"
    end
    proc = run(ignorestatus(pipeline(`bash --version`; stdout = IOBuffer())), wait = true)
    proc.exitcode == 0 || error("bash is required but was not found on PATH (bash --version failed)")
    return "bash"
end

"""
    shell_bash_path_for_argv(path) -> String

Path form safe to pass as an argv element to Git Bash (forward slashes on Windows).
"""
function shell_bash_path_for_argv(path::AbstractString)::String
    p = abspath(String(path))
    return Sys.iswindows() ? replace(p, '\\' => '/') : p
end

"""Join PATH segments using the host separator (`;` on Windows, `:` elsewhere)."""
function shell_path_join(parts::AbstractString...)::String
    segs = String[strip(String(p)) for p in parts if !isempty(strip(String(p)))]
    sep = Sys.iswindows() ? ';' : ':'
    return join(segs, sep)
end

"""
    shell_git_usr_bin() -> String

Directory with `shasum`, `jq`, and other Unix tools shipped with Git for Windows (empty on non-Windows).
"""
function shell_git_usr_bin()::String
    Sys.iswindows() || return ""
    bash = shell_bash_executable()
    usr = normpath(joinpath(dirname(bash), "..", "usr", "bin"))
    return isdir(usr) ? usr : dirname(bash)
end

"""
    shell_bash_cmd(script, args...) -> Cmd

Run `script` under bash. Uses the full Git Bash path on Windows.
"""
function shell_bash_cmd(script::AbstractString, args::Vararg{AbstractString, N}) where {N}
    bash = shell_bash_executable()
    sp = shell_bash_path_for_argv(script)
    argv = String[bash, sp]
    append!(argv, String.(args))
    return Cmd(argv)
end

"""
    shell_bash_invoke_script(script, args...) -> Cmd

Invoke an executable shell script (e.g. fake `julia` stub) via bash when the host cannot run shebang scripts.
"""
function shell_bash_invoke_script(script::AbstractString, args::Vararg{AbstractString, N}) where {N}
    return shell_bash_cmd(script, args...)
end

"""
    shell_write_bash_stub_executable(bindir, name, content)

Write a bash script under `bindir`. On Windows also writes `name.cmd` so `command -v` / PATHEXT find it before `julia.exe`.
"""
function shell_write_bash_stub_executable(
        bindir::AbstractString,
        name::AbstractString,
        content::AbstractString,
    )
    bindir = abspath(String(bindir))
    mkpath(bindir)
    if Sys.iswindows()
        script = joinpath(bindir, "$(name)-stub.sh")
        write(script, content)
        chmod(script, 0o755)
        bash = shell_bash_executable()
        cmd_path = joinpath(bindir, "$(name).cmd")
        open(cmd_path, "w") do io
            # CRLF so cmd.exe and Git Bash both accept the stub launcher.
            println(io, "@echo off")
            println(io, "\"$bash\" \"$script\" %*")
        end
        shim = joinpath(bindir, name)
        open(shim, "w") do io
            println(io, "@echo off")
            println(io, "\"$bash\" \"$script\" %*")
        end
    else
        path = joinpath(bindir, name)
        write(path, content)
        chmod(path, 0o755)
    end
    return nothing
end

"""PATH prefix for dogfood tests: fake tool dirs plus optional host PATH."""
function shell_dogfood_path_prefix(fake_dirs::AbstractString...; include_host_path::Bool = true)
    parts = String[abspath(String(d)) for d in fake_dirs]
    if include_host_path
        host = get(ENV, "PATH", "")
        !isempty(strip(host)) && push!(parts, host)
    end
    usr = shell_git_usr_bin()
    !isempty(usr) && push!(parts, usr)
    return shell_path_join(parts...)
end

"""
    shell_path_without_julia()

PATH that omits the Julia install but keeps Git usr/bin tools (for hermetic dogfood env overrides).
"""
function shell_path_without_julia()::String
    if Sys.iswindows()
        parts = String[]
        host = get(ENV, "PATH", "")
        for seg in split(host, ';')
            seg = strip(seg)
            isempty(seg) && continue
            occursin("julia", lowercase(seg)) && continue
            push!(parts, seg)
        end
        usr = shell_git_usr_bin()
        !isempty(usr) && push!(parts, usr)
        return shell_path_join(parts...)
    end
    return "/usr/bin:/bin"
end

"""SHA-256 hex digest of a file (uses `shasum` via Git Bash on Windows)."""
function shell_file_sha256(path::AbstractString)::String
    path = abspath(String(path))
    if Sys.iswindows()
        bash = shell_bash_executable()
        sp = shell_bash_path_for_argv(path)
        out = read(Cmd([bash, "-lc", "shasum -a 256 $(shell_quote_sh(sp))"]), String)
    else
        out = read(`shasum -a 256 $path`, String)
    end
    return strip(split(out)[1])
end

function shell_quote_sh(s::AbstractString)::String
    return "'" * replace(String(s), "'" => "'\\''") * "'"
end

"""Windows canonical path for repo comparisons (`pwd -W` with `/` separators)."""
function shell_repo_path_canonical(path::AbstractString)::String
    path = abspath(String(path))
    if Sys.iswindows()
        bash = shell_bash_executable()
        sp = shell_bash_path_for_argv(path)
        out = read(Cmd([bash, "-c", "cd $(shell_quote_sh(sp)) && pwd -W"]), String)
        return replace(strip(out), '\\' => '/')
    end
    return replace(path, '\\' => '/')
end

"""Whether two paths denote the same directory across MSYS and Windows forms."""
function shell_repo_path_equal(a::AbstractString, b::AbstractString)::Bool
    return shell_repo_path_canonical(a) == shell_repo_path_canonical(b)
end

"""Path to the fake `julia` bash stub script (not the Windows `.cmd` launcher)."""
function shell_fake_julia_stub_path(bindir::AbstractString)::String
    bindir = abspath(String(bindir))
    return Sys.iswindows() ? joinpath(bindir, "julia-stub.sh") : joinpath(bindir, "julia")
end

"""
    shell_fake_julia_dogfood_env(bindir) -> String

`DOGFOOD_JULIA` value for tests: on Windows, `bash` + stub path (avoids losing to `julia.exe` on PATH).
"""
function shell_fake_julia_dogfood_env(bindir::AbstractString)::String
    bindir = abspath(String(bindir))
    stub = shell_fake_julia_stub_path(bindir)
    if Sys.iswindows()
        # dogfood reads DOGFOOD_JULIA with whitespace split; use `bash` on PATH, not a path with spaces.
        return string("bash ", shell_bash_path_for_argv(stub))
    end
    return stub
end
