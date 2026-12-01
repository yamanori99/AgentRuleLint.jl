# AgentRuleLint.jl

<!-- markdownlint-disable MD013 -->
[![Status](https://img.shields.io/badge/status-0.1.0--DEV-orange?style=flat-square)](https://github.com/yamanori99/AgentRuleLint.jl)
[![Test](https://img.shields.io/github/actions/workflow/status/yamanori99/AgentRuleLint.jl/CI.yml?branch=main&style=flat-square&logo=githubactions&logoColor=white&label=Test)](https://github.com/yamanori99/AgentRuleLint.jl/actions/workflows/CI.yml)
[![Codecov](https://img.shields.io/codecov/c/github/yamanori99/AgentRuleLint.jl?style=flat-square&logo=codecov&logoColor=white)](https://codecov.io/gh/yamanori99/AgentRuleLint.jl)
[![AgentRuleLint.jl: guardrails](https://img.shields.io/badge/AgentRuleLint.jl-guardrails-5A6B7F?style=flat-square&labelColor=3A3F4B&logo=data:image/svg%2Bxml;base64,PHN2ZyB4bWxucz0iaHR0cDovL3d3dy53My5vcmcvMjAwMC9zdmciIHZpZXdCb3g9Ii04My4wNSAtNzAuNDggMTY0LjAyIDE2NC4wMiI%2BPGcgZmlsbD0iI0YzRjFFQyIgZmlsbC1vcGFjaXR5PSIwLjM4Ij48cG9seWdvbiBwb2ludHM9Ii03MC45NSwxNC4zOCAtMS44OSw0OS45NyA1LjIzLDM4LjAyIC01Ny44Myw2LjU3Ij48L3BvbHlnb24%2BPHBvbHlnb24gcG9pbnRzPSItMjguOTksLTEwLjYgMjMuMDksOC4wMSAyOC44MiwtMS42IC0xOC4yMSwtMTcuMDIiPjwvcG9seWdvbj48cG9seWdvbiBwb2ludHM9IjEyLjk3LC0zNS41OSA0OC4wOCwtMzMuOTUgNTIuNCwtNDEuMjEgMjEuNDEsLTQwLjYxIj48L3BvbHlnb24%2BPC9nPjxnIGZpbGw9IiNGM0YxRUMiPjxwb2x5Z29uIHBvaW50cz0iLTI2Ljg3LDkxLjkyIC03MC45NSwxNC4zOCAtNTcuODMsNi41NyAtMTguMzYsNzcuNjMiPjwvcG9seWdvbj48cG9seWdvbiBwb2ludHM9Ii0xLjg5LDQ5Ljk3IC0yOC45OSwtMTAuNiAtMTguMjEsLTE3LjAyIDUuMjMsMzguMDIiPjwvcG9seWdvbj48cG9seWdvbiBwb2ludHM9IjIzLjA5LDguMDEgMTIuOTcsLTM1LjU5IDIxLjQxLC00MC42MSAyOC44MiwtMS42Ij48L3BvbHlnb24%2BPC9nPjxwb2x5Z29uIHBvaW50cz0iNDYuNTMsLTU1LjU3IDU1LjU3LC00Ni41MyA2OC44NywtNjguODciIGZpbGw9IiNGMjZCNUIiPjwvcG9seWdvbj48L3N2Zz4%3D)](https://github.com/yamanori99/AgentRuleLint.jl)
[![QA: Aqua.jl](https://img.shields.io/badge/QA-Aqua.jl-0072B2?style=flat-square)](https://github.com/JuliaTesting/Aqua.jl)
[![static analysis: JETLS.jl](https://img.shields.io/badge/static_analysis-JETLS.jl-4063D8?style=flat-square)](https://github.com/aviatesk/JETLS.jl)
[![code style: runic](https://img.shields.io/badge/code_style-%E1%9A%B1%E1%9A%A2%E1%9A%BE%E1%9B%81%E1%9A%B2-black?style=flat-square)](https://github.com/fredrikekre/Runic.jl)
[![Julia 1.13+](https://img.shields.io/badge/Julia-1.13+-9558B2?style=flat-square&logo=julia&logoColor=white)](https://julialang.org/)
[![License](https://img.shields.io/badge/License-MIT-yellow?style=flat-square)](LICENSE)
<!-- markdownlint-enable MD013 -->

AgentRuleLint.jl is a linter for Julia projects that coding agents work on.
It reports changes that weaken checks, such as deleted or skipped tests,
assertions that cannot fail, edits to protected files, and silent error
handling. When it cannot analyse something, it fails instead of passing.

> [!WARNING]
> AgentRuleLint.jl is experimental and not yet registered. Rules,
> configuration, and output may change in any minor release;
> [NEWS.md](NEWS.md) marks the changes that can break CI.

## Install

```sh
julia -e 'using Pkg; Pkg.Apps.add(url="https://github.com/yamanori99/AgentRuleLint.jl")'
```

The linter runs on Julia 1.13 or later, on macOS or Linux.

## Documentation

The [documentation](https://yamanori99.github.io/AgentRuleLint.jl/dev/) covers
setup, rule levels, CI, and what each rule checks. Its source is in
[docs/](docs/). Coding agents working in a project that uses the linter should
read [docs/for-agents.md](docs/for-agents.md).

## Badge

If your project runs AgentRuleLint.jl in CI, you can show it with a badge. Pick the style that matches your other badges.

[![AgentRuleLint.jl: guardrails](https://img.shields.io/badge/AgentRuleLint.jl-guardrails-5A6B7F?labelColor=3A3F4B&logo=data:image/svg%2Bxml;base64,PHN2ZyB4bWxucz0iaHR0cDovL3d3dy53My5vcmcvMjAwMC9zdmciIHZpZXdCb3g9Ii04My4wNSAtNzAuNDggMTY0LjAyIDE2NC4wMiI%2BPGcgZmlsbD0iI0YzRjFFQyIgZmlsbC1vcGFjaXR5PSIwLjM4Ij48cG9seWdvbiBwb2ludHM9Ii03MC45NSwxNC4zOCAtMS44OSw0OS45NyA1LjIzLDM4LjAyIC01Ny44Myw2LjU3Ij48L3BvbHlnb24%2BPHBvbHlnb24gcG9pbnRzPSItMjguOTksLTEwLjYgMjMuMDksOC4wMSAyOC44MiwtMS42IC0xOC4yMSwtMTcuMDIiPjwvcG9seWdvbj48cG9seWdvbiBwb2ludHM9IjEyLjk3LC0zNS41OSA0OC4wOCwtMzMuOTUgNTIuNCwtNDEuMjEgMjEuNDEsLTQwLjYxIj48L3BvbHlnb24%2BPC9nPjxnIGZpbGw9IiNGM0YxRUMiPjxwb2x5Z29uIHBvaW50cz0iLTI2Ljg3LDkxLjkyIC03MC45NSwxNC4zOCAtNTcuODMsNi41NyAtMTguMzYsNzcuNjMiPjwvcG9seWdvbj48cG9seWdvbiBwb2ludHM9Ii0xLjg5LDQ5Ljk3IC0yOC45OSwtMTAuNiAtMTguMjEsLTE3LjAyIDUuMjMsMzguMDIiPjwvcG9seWdvbj48cG9seWdvbiBwb2ludHM9IjIzLjA5LDguMDEgMTIuOTcsLTM1LjU5IDIxLjQxLC00MC42MSAyOC44MiwtMS42Ij48L3BvbHlnb24%2BPC9nPjxwb2x5Z29uIHBvaW50cz0iNDYuNTMsLTU1LjU3IDU1LjU3LC00Ni41MyA2OC44NywtNjguODciIGZpbGw9IiNGMjZCNUIiPjwvcG9seWdvbj48L3N2Zz4%3D)](https://github.com/yamanori99/AgentRuleLint.jl)

```markdown
[![AgentRuleLint.jl: guardrails](https://img.shields.io/badge/AgentRuleLint.jl-guardrails-5A6B7F?labelColor=3A3F4B&logo=data:image/svg%2Bxml;base64,PHN2ZyB4bWxucz0iaHR0cDovL3d3dy53My5vcmcvMjAwMC9zdmciIHZpZXdCb3g9Ii04My4wNSAtNzAuNDggMTY0LjAyIDE2NC4wMiI%2BPGcgZmlsbD0iI0YzRjFFQyIgZmlsbC1vcGFjaXR5PSIwLjM4Ij48cG9seWdvbiBwb2ludHM9Ii03MC45NSwxNC4zOCAtMS44OSw0OS45NyA1LjIzLDM4LjAyIC01Ny44Myw2LjU3Ij48L3BvbHlnb24%2BPHBvbHlnb24gcG9pbnRzPSItMjguOTksLTEwLjYgMjMuMDksOC4wMSAyOC44MiwtMS42IC0xOC4yMSwtMTcuMDIiPjwvcG9seWdvbj48cG9seWdvbiBwb2ludHM9IjEyLjk3LC0zNS41OSA0OC4wOCwtMzMuOTUgNTIuNCwtNDEuMjEgMjEuNDEsLTQwLjYxIj48L3BvbHlnb24%2BPC9nPjxnIGZpbGw9IiNGM0YxRUMiPjxwb2x5Z29uIHBvaW50cz0iLTI2Ljg3LDkxLjkyIC03MC45NSwxNC4zOCAtNTcuODMsNi41NyAtMTguMzYsNzcuNjMiPjwvcG9seWdvbj48cG9seWdvbiBwb2ludHM9Ii0xLjg5LDQ5Ljk3IC0yOC45OSwtMTAuNiAtMTguMjEsLTE3LjAyIDUuMjMsMzguMDIiPjwvcG9seWdvbj48cG9seWdvbiBwb2ludHM9IjIzLjA5LDguMDEgMTIuOTcsLTM1LjU5IDIxLjQxLC00MC42MSAyOC44MiwtMS42Ij48L3BvbHlnb24%2BPC9nPjxwb2x5Z29uIHBvaW50cz0iNDYuNTMsLTU1LjU3IDU1LjU3LC00Ni41MyA2OC44NywtNjguODciIGZpbGw9IiNGMjZCNUIiPjwvcG9seWdvbj48L3N2Zz4%3D)](https://github.com/yamanori99/AgentRuleLint.jl)
```

[![AgentRuleLint.jl: guardrails](https://img.shields.io/badge/AgentRuleLint.jl-guardrails-5A6B7F?style=flat-square&labelColor=3A3F4B&logo=data:image/svg%2Bxml;base64,PHN2ZyB4bWxucz0iaHR0cDovL3d3dy53My5vcmcvMjAwMC9zdmciIHZpZXdCb3g9Ii04My4wNSAtNzAuNDggMTY0LjAyIDE2NC4wMiI%2BPGcgZmlsbD0iI0YzRjFFQyIgZmlsbC1vcGFjaXR5PSIwLjM4Ij48cG9seWdvbiBwb2ludHM9Ii03MC45NSwxNC4zOCAtMS44OSw0OS45NyA1LjIzLDM4LjAyIC01Ny44Myw2LjU3Ij48L3BvbHlnb24%2BPHBvbHlnb24gcG9pbnRzPSItMjguOTksLTEwLjYgMjMuMDksOC4wMSAyOC44MiwtMS42IC0xOC4yMSwtMTcuMDIiPjwvcG9seWdvbj48cG9seWdvbiBwb2ludHM9IjEyLjk3LC0zNS41OSA0OC4wOCwtMzMuOTUgNTIuNCwtNDEuMjEgMjEuNDEsLTQwLjYxIj48L3BvbHlnb24%2BPC9nPjxnIGZpbGw9IiNGM0YxRUMiPjxwb2x5Z29uIHBvaW50cz0iLTI2Ljg3LDkxLjkyIC03MC45NSwxNC4zOCAtNTcuODMsNi41NyAtMTguMzYsNzcuNjMiPjwvcG9seWdvbj48cG9seWdvbiBwb2ludHM9Ii0xLjg5LDQ5Ljk3IC0yOC45OSwtMTAuNiAtMTguMjEsLTE3LjAyIDUuMjMsMzguMDIiPjwvcG9seWdvbj48cG9seWdvbiBwb2ludHM9IjIzLjA5LDguMDEgMTIuOTcsLTM1LjU5IDIxLjQxLC00MC42MSAyOC44MiwtMS42Ij48L3BvbHlnb24%2BPC9nPjxwb2x5Z29uIHBvaW50cz0iNDYuNTMsLTU1LjU3IDU1LjU3LC00Ni41MyA2OC44NywtNjguODciIGZpbGw9IiNGMjZCNUIiPjwvcG9seWdvbj48L3N2Zz4%3D)](https://github.com/yamanori99/AgentRuleLint.jl)

```markdown
[![AgentRuleLint.jl: guardrails](https://img.shields.io/badge/AgentRuleLint.jl-guardrails-5A6B7F?style=flat-square&labelColor=3A3F4B&logo=data:image/svg%2Bxml;base64,PHN2ZyB4bWxucz0iaHR0cDovL3d3dy53My5vcmcvMjAwMC9zdmciIHZpZXdCb3g9Ii04My4wNSAtNzAuNDggMTY0LjAyIDE2NC4wMiI%2BPGcgZmlsbD0iI0YzRjFFQyIgZmlsbC1vcGFjaXR5PSIwLjM4Ij48cG9seWdvbiBwb2ludHM9Ii03MC45NSwxNC4zOCAtMS44OSw0OS45NyA1LjIzLDM4LjAyIC01Ny44Myw2LjU3Ij48L3BvbHlnb24%2BPHBvbHlnb24gcG9pbnRzPSItMjguOTksLTEwLjYgMjMuMDksOC4wMSAyOC44MiwtMS42IC0xOC4yMSwtMTcuMDIiPjwvcG9seWdvbj48cG9seWdvbiBwb2ludHM9IjEyLjk3LC0zNS41OSA0OC4wOCwtMzMuOTUgNTIuNCwtNDEuMjEgMjEuNDEsLTQwLjYxIj48L3BvbHlnb24%2BPC9nPjxnIGZpbGw9IiNGM0YxRUMiPjxwb2x5Z29uIHBvaW50cz0iLTI2Ljg3LDkxLjkyIC03MC45NSwxNC4zOCAtNTcuODMsNi41NyAtMTguMzYsNzcuNjMiPjwvcG9seWdvbj48cG9seWdvbiBwb2ludHM9Ii0xLjg5LDQ5Ljk3IC0yOC45OSwtMTAuNiAtMTguMjEsLTE3LjAyIDUuMjMsMzguMDIiPjwvcG9seWdvbj48cG9seWdvbiBwb2ludHM9IjIzLjA5LDguMDEgMTIuOTcsLTM1LjU5IDIxLjQxLC00MC42MSAyOC44MiwtMS42Ij48L3BvbHlnb24%2BPC9nPjxwb2x5Z29uIHBvaW50cz0iNDYuNTMsLTU1LjU3IDU1LjU3LC00Ni41MyA2OC44NywtNjguODciIGZpbGw9IiNGMjZCNUIiPjwvcG9seWdvbj48L3N2Zz4%3D)](https://github.com/yamanori99/AgentRuleLint.jl)
```

## More

[NEWS.md](NEWS.md) lists changes, including those that can break CI. Questions
and bugs go to the
[issue tracker](https://github.com/yamanori99/AgentRuleLint.jl/issues).
