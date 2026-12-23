#!/bin/sh
set -eu

export PATH="$PATH:/usr/local/bin"

SERVER_IP="$1"
WORKER_IP="$2"
TOKEN="$3"

find_iface() {
    ip -o -4 addr list | awk -v ip="${1}/" 'index($4, ip) == 1 {print $2; exit}'
}

IFACE=""
i=0
while [ "$i" -lt 10 ]; do
    IFACE=$(find_iface "$WORKER_IP")
    [ -n "$IFACE" ] && break
    sleep 1
    i=$((i + 1))
done

if [ -z "$IFACE" ]; then
    DEFAULT_IFACE=$(ip -o -4 route show default | awk '{print $5; exit}' || true)
    ALT_IFACE=$(ip -o link show | awk -F': ' '{print $2}' | awk -F'@' '{print $1}' | \
        grep -vxE "lo|${DEFAULT_IFACE:-__none__}|flannel.*|cni.*|veth.*|docker.*|br-.*" | head -n1 || true)
    if [ -n "$ALT_IFACE" ]; then
        echo "INFO: ${WORKER_IP} not assigned yet; configuring ${ALT_IFACE}..."
        if command -v nmcli >/dev/null 2>&1; then
            nmcli con delete "vagrant-${ALT_IFACE}" >/dev/null 2>&1 || true
            nmcli con add type ethernet ifname "$ALT_IFACE" con-name "vagrant-${ALT_IFACE}" \
                ipv4.method manual ipv4.addresses "${WORKER_IP}/24" autoconnect yes >/dev/null
            nmcli con up "vagrant-${ALT_IFACE}" >/dev/null
        else
            ip link set "$ALT_IFACE" up
            ip addr add "${WORKER_IP}/24" dev "$ALT_IFACE"
        fi
        IFACE=$(find_iface "$WORKER_IP")
    fi
fi

if [ -z "$IFACE" ]; then
    echo "ERROR: Could not find network interface for ${WORKER_IP}" >&2
    ip -o -4 addr list >&2 || true
    exit 1
fi

if ! lsmod | grep -q '^br_netfilter '; then
    if ! modprobe br_netfilter 2>/dev/null; then
        dnf install -y -q --setopt=install_weak_deps=False --setopt=max_parallel_downloads=10 "kernel-modules-extra-$(uname -r)" || \
            dnf install -y -q --setopt=install_weak_deps=False --setopt=max_parallel_downloads=10 kernel-modules-extra
        modprobe br_netfilter
    fi
fi

if [ ! -f /etc/modules-load.d/k3s.conf ]; then
    echo "br_netfilter" > /etc/modules-load.d/k3s.conf
fi

if [ ! -f /etc/sysctl.d/99-k3s.conf ]; then
    cat <<EOF > /etc/sysctl.d/99-k3s.conf
net.ipv4.ip_forward = 1
net.bridge.bridge-nf-call-iptables = 1
EOF
    sysctl -q -p /etc/sysctl.d/99-k3s.conf
fi

if systemctl is-active --quiet firewalld; then
    if ! firewall-cmd --query-port=8472/udp >/dev/null 2>&1; then
        firewall-cmd --permanent \
            --add-port=8472/udp \
            --add-port=10250/tcp
        firewall-cmd --permanent --zone=trusted \
            --add-source=10.42.0.0/16 \
            --add-source=10.43.0.0/16
        firewall-cmd --reload
    fi
fi

# Download and configure K3s agent right away so it overlaps with server startup
# when booting in parallel with `vagrant up --parallel`.
if [ ! -x /usr/local/bin/k3s ]; then
    curl -sfL --retry 3 --retry-delay 1 https://get.k3s.io | \
        K3S_URL="https://${SERVER_IP}:6443" \
        K3S_TOKEN="$TOKEN" \
        INSTALL_K3S_SKIP_ENABLE=true \
        INSTALL_K3S_SKIP_START=true \
        INSTALL_K3S_EXEC="agent --node-ip=${WORKER_IP} --flannel-iface=${IFACE}" \
        sh -
fi

until curl -skf --max-time 2 "https://${SERVER_IP}:6443/cacerts" >/dev/null 2>&1; do
    echo "Waiting for K3s server at ${SERVER_IP}:6443..."
    sleep 1
done

if ! systemctl is-active --quiet k3s-agent; then
    systemctl enable --now k3s-agent
fi
