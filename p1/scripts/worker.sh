#!/bin/sh
set -eu

export PATH="$PATH:/usr/local/bin"

SERVER_IP="$1"
WORKER_IP="$2"
TOKEN="$3"

IFACE=$(ip -o -4 addr list | awk -v ip="${WORKER_IP}/" 'index($4, ip) == 1 {print $2; exit}')
if [ -z "$IFACE" ]; then
    echo "ERROR: Could not find network interface for ${WORKER_IP}" >&2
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
