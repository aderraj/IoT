#!/usr/bin/env bash
set -euo pipefail

# Installs all required dependencies for IoT (p1, p2, p3, and bonus)
# on Debian/Ubuntu hosts. Safe to re-run and self-heals empty/missing APT keys.

if ! command -v apt-get >/dev/null 2>&1; then
    echo "ERROR: This script currently supports Debian/Ubuntu (apt-get)." >&2
    exit 1
fi

ARCH="$(dpkg --print-architecture)"
APT_UPDATED=0
NEED_RELOGIN=0

repair_k8s_apt_key() {
    local list_file="/etc/apt/sources.list.d/kubernetes.list"
    [ -f "$list_file" ] || return 0

    local keyring repo_url tmp_key
    keyring="$(grep -oE 'signed-by=[^] ]+' "$list_file" | head -n1 | cut -d= -f2 || true)"
    repo_url="$(grep -oE 'https://pkgs\.k8s\.io/[^ ]+' "$list_file" | head -n1 || true)"

    if [ -n "$keyring" ] && [ -n "$repo_url" ] && [ ! -s "$keyring" ]; then
        echo "==> Repairing empty/missing Kubernetes APT keyring ($keyring)..."
        tmp_key="$(mktemp)"
        curl -fsSL --retry 3 --retry-delay 1 --compressed "${repo_url%/}/Release.key" | \
            gpg --batch --yes --dearmor -o "$tmp_key"
        sudo install -o root -g root -m 0644 "$tmp_key" "$keyring"
        rm -f "$tmp_key"
    fi
}

apt_update_once() {
    if [ "$APT_UPDATED" -eq 0 ]; then
        repair_k8s_apt_key
        sudo apt-get update -qq -o Acquire::Retries=3
        APT_UPDATED=1
    fi
}

install_apt_pkgs() {
    local missing=()
    for pkg in "$@"; do
        if ! dpkg-query -W -f='${Status}' "$pkg" 2>/dev/null | grep -qx 'install ok installed'; then
            missing+=("$pkg")
        fi
    done
    if [ "${#missing[@]}" -gt 0 ]; then
        apt_update_once
        echo "==> Installing packages: ${missing[*]}"
        sudo DEBIAN_FRONTEND=noninteractive apt-get install -y -qq --no-install-recommends "${missing[@]}"
    fi
}

add_user_to_group() {
    local grp="$1"
    if getent group "$grp" >/dev/null 2>&1 && ! id -nG "$USER" | tr ' ' '\n' | grep -qx "$grp"; then
        sudo usermod -aG "$grp" "$USER"
        NEED_RELOGIN=1
        echo "==> Added $USER to group '$grp'"
    fi
}

echo "==> Installing base utilities..."
install_apt_pkgs curl ca-certificates gnupg tar git make

echo "==> Installing libvirt / QEMU virtualization stack (p1 & p2)..."
if [ "$ARCH" = "arm64" ]; then
    QEMU_PKG="qemu-system-arm"
else
    QEMU_PKG="qemu-system-x86"
fi
install_apt_pkgs "$QEMU_PKG" libvirt-daemon-system libvirt-clients bridge-utils dnsmasq-base
if ! systemctl is-active --quiet libvirtd || ! systemctl is-enabled --quiet libvirtd 2>/dev/null; then
    sudo systemctl enable --now libvirtd
fi
add_user_to_group libvirt
add_user_to_group kvm

echo "==> Checking Vagrant (p1 & p2)..."
if ! command -v vagrant >/dev/null 2>&1; then
    tmp_gpg="$(mktemp)"
    curl -fsSL --retry 3 --retry-delay 1 https://apt.releases.hashicorp.com/gpg | \
        gpg --batch --yes --dearmor -o "$tmp_gpg"
    sudo install -o root -g root -m 0644 "$tmp_gpg" /usr/share/keyrings/hashicorp-archive-keyring.gpg
    rm -f "$tmp_gpg"
    echo "deb [signed-by=/usr/share/keyrings/hashicorp-archive-keyring.gpg arch=${ARCH}] https://apt.releases.hashicorp.com $(. /etc/os-release && echo "${UBUNTU_CODENAME:-$VERSION_CODENAME}") main" | \
        sudo tee /etc/apt/sources.list.d/hashicorp.list >/dev/null
    APT_UPDATED=0
    install_apt_pkgs vagrant
fi

if ! vagrant plugin list 2>/dev/null | grep -q '^vagrant-libvirt '; then
    echo "==> Installing vagrant-libvirt plugin..."
    install_apt_pkgs build-essential libxslt-dev libxml2-dev libvirt-dev zlib1g-dev ruby-dev pkg-config
    vagrant plugin install vagrant-libvirt
fi

echo "==> Checking Docker (p3 & bonus)..."
if ! command -v docker >/dev/null 2>&1; then
    curl -fsSL --retry 3 --retry-delay 1 https://get.docker.com | sudo sh
fi
if systemctl list-unit-files docker.service >/dev/null 2>&1; then
    if ! systemctl is-active --quiet docker || ! systemctl is-enabled --quiet docker 2>/dev/null; then
        sudo systemctl enable --now docker
    fi
fi
add_user_to_group docker

# Ensure rootful Docker context is used if accessible, or warn about missing cpuset delegation.
if docker context show 2>/dev/null | grep -qx 'rootless'; then
    CGROUP_CTRL="/sys/fs/cgroup/user.slice/user-$(id -u).slice/user@$(id -u).service/cgroup.controllers"
    if [ -w /var/run/docker.sock ]; then
        echo "==> Switching Docker context from 'rootless' to 'default' (rootful)..."
        docker context use default
    elif [ -r "$CGROUP_CTRL" ] && ! grep -qw cpuset "$CGROUP_CTRL"; then
        echo "WARNING: Active Docker context is 'rootless' without 'cpuset' cgroup v2 delegation."
        echo "         After re-login (for 'docker' group), run: docker context use default"
    fi
fi

# Download k3d and kubectl concurrently if either is missing.
PIDS=()
if ! command -v k3d >/dev/null 2>&1; then
    echo "==> Installing K3d..."
    (curl -fsSL --retry 3 --retry-delay 1 https://raw.githubusercontent.com/k3d-io/k3d/main/install.sh | bash) &
    PIDS+=($!)
fi

if ! command -v kubectl >/dev/null 2>&1; then
    echo "==> Installing kubectl..."
    (
        tmp_kubectl="$(mktemp)"
        trap 'rm -f "$tmp_kubectl"' EXIT
        kver="$(curl -fsSL --retry 3 --retry-delay 1 https://dl.k8s.io/release/stable.txt)"
        curl -fsSL --retry 3 --retry-delay 1 "https://dl.k8s.io/release/${kver}/bin/linux/${ARCH}/kubectl" -o "$tmp_kubectl"
        sudo install -o root -g root -m 0755 "$tmp_kubectl" /usr/local/bin/kubectl
    ) &
    PIDS+=($!)
fi

for pid in "${PIDS[@]}"; do
    wait "$pid"
done

echo "==> Installed versions:"
vagrant --version
docker --version
k3d version | head -n 2
kubectl version --client

if [ "$NEED_RELOGIN" -eq 1 ]; then
    echo ""
    echo "NOTE: Group memberships were updated. Log out and back in (or run 'newgrp docker')"
    echo "      before running make p1 / p2 / p3 / bonus without sudo."
fi
