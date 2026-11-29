using AgentRuleLint
using Test

# Test-only reference: stdlib Pkg/Versions.semver_spec (not loaded by src/).
module _PkgVersionsParity
    include(joinpath(Sys.STDLIB, "Pkg", "src", "Versions.jl"))
end
const _pkg_semver_spec = _PkgVersionsParity.Versions.semver_spec

const _ARL_REJECTS_PKG_ACCEPTS = [
    ("< 1.13", "upper-bound-only julia compat (fail-closed)"),
    ("<1.13", "upper-bound-only julia compat (fail-closed)"),
    ("  <  1.13  ", "upper-bound-only julia compat (fail-closed)"),
    ("< 1.13, < 2.0", "upper-bound-only julia compat (fail-closed)"),
]

function _pkg_lowest_minor(s::AbstractString)
    spec = _pkg_semver_spec(String(s))
    lows = VersionNumber[]
    for r in spec.ranges
        t = r.lower.t
        push!(lows, VersionNumber(t[1], t[2], 0))
    end
    isempty(lows) && throw(ArgumentError("empty ranges"))
    return minimum(lows)
end

function _pkg_accepts(s::AbstractString)
    return try
        _pkg_lowest_minor(s)
        true
    catch err
        err isa ArgumentError && return false
        err isa ErrorException && return false
        rethrow()
    end
end

function _arl_accepts(s::AbstractString)
    return try
        AgentRuleLint.lowest_compat_julia_version(s)
        true
    catch err
        err isa ArgumentError && return false
        rethrow()
    end
end

const _ACCEPTED_CORPUS = String[
    "1.6",
    "1.6.0",
    "1.6.3",
    "^1.6",
    "~1.6",
    "~1.6.2",
    "^1.6.0",
    "1",
    "1.10",
    " 1.10 ",
    "1.10, 1.13",
    "1.10,1.13",
    "1.10, ^1.6",
    ">= 1.11",
    ">=1.11",
    "≥1.11",
    "≥ 1.11",
    "=1.6.2",
    "= 1.6.2",
    "1.13 - 1.14",
    "1.6 - 1.10",
    "v1.6",
    "^v1.6",
    ">= v1.11",
    "1.0",
    "~0.7",
    "^0.7",
    "0.7 - 1.3",
    "1.8, >= 1.6",
    "1.6, 1.8",
    ">= 1.6, 1.13",
    "1.11, 1.13 - 1.14",
    "^1.10, ~1.6",
    "=1.0",
    ">=1.0",
    "1.12, >= 1.11",
    "1.13 - 1.14, 1.6",
    " 1.13 - 1.14 ",
    "~1.11",
    "^1.11",
    "1.11",
    "2.0",
    "^2.0",
    ">= 2.0",
    "1.6, ^1.6, ~1.6",
    "0.7",
    ">= 0.7",
    "=0.7.1",
    "0.7 - 0.9",
    "1.6, >= 1.6",
    "1.9, 1.10",
    "1.10, =1.6",
    "1.6, 1.7, 1.8",
    ">= 1.13, 1.6",
    "~1.13",
    "^1.13",
    "1.13",
    "1.14 - 1.15",
]

const _REJECTED_CORPUS = String[
    "",
    " ",
    "  ",
    "nonsense",
    "*",
    "<= 1.12",
    "≤ 1.12",
    "> 1.12",
    "1.6.0-rc1",
    "1.6.0+build",
    "1.6.x",
    "julia 1.6",
    "1.",
    ".6",
    "v",
    "1..6",
    "1.6,",
    ",1.6",
    "1.6,,1.7",
    ">= ",
    "<",
    "1.6 - ",
    " - 1.6",
    "1.6-1.7",
    "1.6 -1.7",
    "1.6 -- 1.7",
    "^",
    "~",
    "=",
    ">= x.1",
    "a.b",
]

@testset "compat julia lower bound vs Pkg.Versions.semver_spec" begin
    @test length(_ACCEPTED_CORPUS) >= 50
    @test length(_REJECTED_CORPUS) + length(_ARL_REJECTS_PKG_ACCEPTS) >= 10

    for s in _ACCEPTED_CORPUS
        @test _pkg_accepts(s)
        @test _arl_accepts(s)
        pkg_lo = _pkg_lowest_minor(s)
        arl_lo = AgentRuleLint.lowest_compat_julia_version(s)
        @test arl_lo == pkg_lo
    end

    for s in _REJECTED_CORPUS
        @test !(_pkg_accepts(s))
        @test !(_arl_accepts(s))
    end

    for (s, _) in _ARL_REJECTS_PKG_ACCEPTS
        @test _pkg_accepts(s)
        @test !(_arl_accepts(s))
    end
end
