#!/usr/bin/env bash
# Install or verify actionlint, zizmor, and pinact at the pins in actions-lint.env.
# CI sources this from actions-lint.yml; install-agent-tools.sh sources it on the VM.
# Set ACTIONS_LINT_GO_SYSTEM=1 to install the Go toolchain under /usr/local/go (CI).
# Otherwise the Go toolchain goes under GO_ROOT (default ~/.local/share/agentrulelint-agent-tools/go).
set -euo pipefail

_actions_lint_here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=actions-lint.env
source "${_actions_lint_here}/actions-lint.env"

actions_lint_die() {
  echo "actions-lint-setup: error: $*" >&2
  exit 1
}

actions_lint_bin_dir() {
  printf '%s\n' "${ACTIONS_LINT_BIN:-${HOME}/.local/bin}"
}

actions_lint_go_root() {
  printf '%s\n' "${GO_ROOT:-${HOME}/.local/share/agentrulelint-agent-tools/go}"
}

actions_lint_go_platform() {
  local os arch
  os="$(uname -s)"
  arch="$(uname -m)"
  case "${os}" in
    Linux)
      case "${arch}" in
        x86_64 | amd64) printf '%s\n' "linux-amd64" ;;
        aarch64 | arm64) actions_lint_die "Go auto-install on Linux ${arch} is not pinned; install Go ${GO_VERSION} on PATH" ;;
        *) actions_lint_die "unsupported Linux arch for Go install: ${arch}" ;;
      esac
      ;;
    Darwin)
      case "${arch}" in
        arm64) printf '%s\n' "darwin-arm64" ;;
        x86_64) printf '%s\n' "darwin-amd64" ;;
        *) actions_lint_die "unsupported Darwin arch for Go install: ${arch}" ;;
      esac
      ;;
    *)
      actions_lint_die "unsupported OS for Go install: ${os}"
      ;;
  esac
}

actions_lint_go_sha256_for_platform() {
  local plat="$1"
  case "${plat}" in
    linux-amd64) printf '%s\n' "${GO_LINUX_AMD64_SHA256}" ;;
    darwin-arm64) printf '%s\n' "${GO_DARWIN_ARM64_SHA256}" ;;
    darwin-amd64) printf '%s\n' "${GO_DARWIN_AMD64_SHA256}" ;;
    *) actions_lint_die "no Go checksum pin for platform: ${plat}" ;;
  esac
}

actions_lint_sha256_verify() {
  local want file got
  want="$1"
  file="$2"
  if command -v sha256sum >/dev/null 2>&1; then
    echo "${want}  ${file}" | sha256sum -c - >/dev/null
    return 0
  fi
  if command -v shasum >/dev/null 2>&1; then
    got="$(shasum -a 256 "${file}" | awk '{print $1}')"
    [[ "${got}" == "${want}" ]] || return 1
    return 0
  fi
  actions_lint_die "sha256sum or shasum required to verify Go archive"
}

actions_lint_go_bin_dir() {
  if [[ "${ACTIONS_LINT_GO_SYSTEM:-}" == 1 && "$(uname -s)" == Linux ]]; then
    printf '%s\n' "/usr/local/go/bin"
  else
    printf '%s\n' "$(actions_lint_go_root)/bin"
  fi
}

actions_lint_prepend_go_path() {
  local go_bin
  go_bin="$(actions_lint_go_bin_dir)"
  if [[ -x "${go_bin}/go" ]]; then
    export PATH="${go_bin}:${PATH}"
  fi
}

actions_lint_go_usable() {
  local ver_line go_bin
  go_bin="$(command -v go 2>/dev/null || true)"
  if [[ -z "${go_bin}" ]]; then
    return 1
  fi
  if [[ ! -x "${go_bin}" ]]; then
    return 1
  fi
  if ! ver_line="$(go version 2>&1)"; then
    echo "actions-lint-setup: warning: Go at ${go_bin} is not runnable (${ver_line})" >&2
    return 1
  fi
  [[ "${ver_line}" == *"go${GO_VERSION} "* ]]
}

actions_lint_install_go() {
  local go_ver go_sum go_archive go_root plat
  go_ver="${GO_VERSION}"
  plat="$(actions_lint_go_platform)"
  go_sum="$(actions_lint_go_sha256_for_platform "${plat}")"
  go_archive="$(mktemp "${TMPDIR:-/tmp}/go${go_ver}.${plat}.XXXXXX.tar.gz")"
  curl -fsSL --connect-timeout 30 --retry 8 --retry-all-errors \
    --retry-max-time 180 -o "${go_archive}" \
    "https://go.dev/dl/go${go_ver}.${plat}.tar.gz"
  actions_lint_sha256_verify "${go_sum}" "${go_archive}" \
    || actions_lint_die "Go ${go_ver} ${plat} archive checksum mismatch"

  if [[ "${ACTIONS_LINT_GO_SYSTEM:-}" == 1 && "$(uname -s)" == Linux ]]; then
    sudo rm -rf /usr/local/go
    sudo tar -C /usr/local -xzf "${go_archive}"
    rm -f "${go_archive}"
    export PATH="/usr/local/go/bin:${PATH}"
    return 0
  fi

  go_root="$(actions_lint_go_root)"
  rm -rf "${go_root}"
  mkdir -p "${go_root}"
  tar -C "${go_root}" --strip-components=1 -xzf "${go_archive}"
  rm -f "${go_archive}"
  export PATH="${go_root}/bin:${PATH}"
}

actions_lint_pip_user_bin() {
  python3 -c 'import os, site; print(os.path.join(site.USER_BASE, "bin"))' 2>/dev/null || true
}

actions_lint_prepend_pip_user_bin() {
  local pip_bin
  pip_bin="$(actions_lint_pip_user_bin)"
  if [[ -n "${pip_bin}" && -d "${pip_bin}" ]]; then
    export PATH="${pip_bin}:${PATH}"
  fi
}

actions_lint_install_pip_prereqs() {
  if python3 -m pip --version >/dev/null 2>&1; then
    return 0
  fi
  if [[ "$(uname -s)" != Linux ]]; then
    actions_lint_die "python3-pip is missing"
  fi
  if ! sudo -n apt-get update; then
    actions_lint_die "apt-get update failed (need python3-pip for zizmor)"
  fi
  if ! sudo -n apt-get install -y python3-pip; then
    actions_lint_die "apt-get install python3-pip failed"
  fi
  python3 -m pip --version >/dev/null 2>&1 || actions_lint_die "python3-pip not available after install"
}

actions_lint_tool_version_ok() {
  local name want out
  name="$1"
  want="$2"
  if ! command -v "${name}" >/dev/null 2>&1; then
    return 1
  fi
  case "${name}" in
    actionlint)
      out="$("${name}" -version 2>/dev/null | head -1)"
      [[ "${out}" == *"${want#v}"* ]]
      ;;
    pinact)
      local bin
      bin="$(command -v "${name}")"
      go version -m "${bin}" 2>/dev/null \
        | awk -v want="${want}" '$1 == "mod" && $2 == "github.com/suzuki-shunsuke/pinact/v5" && $3 == want { found = 1 } END { exit !found }'
      ;;
    zizmor)
      out="$("${name}" --version 2>/dev/null | head -1)"
      [[ "${out}" == *"${want}"* ]]
      ;;
    *)
      actions_lint_die "unknown tool ${name}"
      ;;
  esac
}

actions_lint_install_tools() {
  local bin_dir
  bin_dir="$(actions_lint_bin_dir)"
  mkdir -p "${bin_dir}"
  export GOPATH="${GOPATH:-${TMPDIR:-/tmp}/agentrulelint-gopath}"
  export GOBIN="${bin_dir}"
  mkdir -p "${GOPATH}"
  export PATH="${GOBIN}:${HOME}/.local/bin:${PATH}"

  if ! actions_lint_go_usable; then
    actions_lint_install_go
  fi
  actions_lint_prepend_go_path
  actions_lint_go_usable \
    || actions_lint_die "Go ${GO_VERSION} required but not available after install ($(actions_lint_go_platform))"

  if ! actions_lint_tool_version_ok actionlint "${ACTIONLINT_VERSION}"; then
    go install "github.com/rhysd/actionlint/cmd/actionlint@${ACTIONLINT_VERSION}"
  fi
  if ! actions_lint_tool_version_ok pinact "${PINACT_VERSION}"; then
    go install "github.com/suzuki-shunsuke/pinact/v5/cmd/pinact@${PINACT_VERSION}"
  fi

  actions_lint_install_pip_prereqs
  if ! actions_lint_tool_version_ok zizmor "${ZIZMOR_VERSION}"; then
    python3 -m pip install --user --break-system-packages "zizmor==${ZIZMOR_VERSION}"
    actions_lint_prepend_pip_user_bin
  fi

  export PATH="${bin_dir}:${HOME}/.local/bin:${PATH}"
  actions_lint_prepend_pip_user_bin
  actions_lint_tool_version_ok actionlint "${ACTIONLINT_VERSION}" \
    || actions_lint_die "actionlint not at ${ACTIONLINT_VERSION}"
  actions_lint_tool_version_ok pinact "${PINACT_VERSION}" \
    || actions_lint_die "pinact not at ${PINACT_VERSION}"
  actions_lint_tool_version_ok zizmor "${ZIZMOR_VERSION}" \
    || actions_lint_die "zizmor not at ${ZIZMOR_VERSION}"
}
