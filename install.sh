#!/usr/bin/env bash
set -euo pipefail

repo="${FW_SWARM_REPO:-jhenderson00/fw-swarm}"
install_dir="${FW_SWARM_INSTALL_DIR:-$HOME/.local/bin}"
raw_version="${FW_SWARM_VERSION:-latest}"
blood_ver="${BLOOD_VERSION:-0.0.28}"

if [ "$raw_version" = "latest" ] || [ -z "$raw_version" ]; then
    version="latest"
else
    version="${raw_version#v}"
fi

case "$(uname -sm)" in
    "Linux x86_64")  host="linux-x86_64" ;;
    "Linux aarch64") host="linux-arm64" ;;
    "Darwin arm64")  host="macos-arm64" ;;
    *)
        echo "fw-swarm install: unsupported platform '$(uname -sm)'" >&2
        exit 1
        ;;
esac

verify_sha256() {
    local dir="$1"
    local file="$2"
    if command -v sha256sum >/dev/null 2>&1; then
        (cd "$dir" && grep "  ${file}\$" SHA256SUMS.txt > "${file}.sha256" && sha256sum -c "${file}.sha256")
    elif command -v shasum >/dev/null 2>&1; then
        (cd "$dir" && grep "  ${file}\$" SHA256SUMS.txt > "${file}.sha256" && shasum -a 256 -c "${file}.sha256")
    else
        echo "fw-swarm install: neither sha256sum nor shasum found" >&2
        exit 1
    fi
}

mkdir -p "$install_dir"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

if [ "$version" = "latest" ]; then
    base="https://github.com/${repo}/releases/latest/download"
    archive="fw-swarm-${host}.tar.gz"
else
    base="https://github.com/${repo}/releases/download/v${version}"
    archive="fw-swarm-${version}-${host}.tar.gz"
fi

# Primary fast path: download prebuilt SHA256-verified binary (~1s, no Blood/Clang needed).
if curl -fsSL "${base}/${archive}" -o "${tmp}/${archive}" \
    && curl -fsSL "${base}/SHA256SUMS.txt" -o "${tmp}/SHA256SUMS.txt"; then
    verify_sha256 "$tmp" "$archive"
    tar -xzf "${tmp}/${archive}" -C "$tmp"
    install_src="${tmp}/fw-swarm"
    if [ ! -f "$install_src" ]; then
        echo "fw-swarm install: archive ${archive} missing 'fw-swarm' binary" >&2
        exit 1
    fi
    mv -f "$install_src" "${install_dir}/fw-swarm"
    chmod +x "${install_dir}/fw-swarm"
    "${install_dir}/fw-swarm" --version
    exit 0
fi

# Fallback path: build from source with SHA256-verified Blood toolchain when no prebuilt archive exists.
echo "fw-swarm install: prebuilt archive not found at ${base}/${archive}; falling back to source build..." >&2

if ! command -v blood >/dev/null 2>&1 && [ ! -x "$HOME/.local/bin/blood" ]; then
    mkdir -p "$HOME/.local/bin" "$HOME/.local/blood"
    b_archive="blood-${blood_ver}-${host}.tar.gz"
    b_base="https://github.com/anomalyco/blood/releases/download/v${blood_ver}"
    curl -fsSL "${b_base}/${b_archive}" -o "${tmp}/${b_archive}"
    curl -fsSL "${b_base}/SHA256SUMS.txt" -o "${tmp}/SHA256SUMS.txt"
    verify_sha256 "$tmp" "$b_archive"
    tar -xzf "${tmp}/${b_archive}" -C "$HOME/.local/blood"
    ln -sf "$HOME/.local/blood/blood" "$HOME/.local/bin/blood"
fi

blood_bin="$(command -v blood || echo "$HOME/.local/bin/blood")"
if [ "$version" = "latest" ]; then
    git clone --depth 1 "https://github.com/${repo}.git" "${tmp}/src"
else
    git clone --depth 1 --branch "v${version}" "https://github.com/${repo}.git" "${tmp}/src"
fi

(cd "${tmp}/src" && BLOOD_CPU=generic "$blood_bin" build --release -o "${install_dir}/fw-swarm")
chmod +x "${install_dir}/fw-swarm"
"${install_dir}/fw-swarm" --version
