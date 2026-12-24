#!/bin/sh
set -eu

SERVER_IP="$1"

# AlmaLinux 10 requires kernel-modules-extra for br_netfilter (needed by K3s/Flannel).
modprobe br_netfilter 2>/dev/null || {
    dnf install -y -q --setopt=install_weak_deps=False --setopt=max_parallel_downloads=10 "kernel-modules-extra-$(uname -r)"
    modprobe br_netfilter
}
echo "br_netfilter" > /etc/modules-load.d/k3s.conf
printf "net.ipv4.ip_forward = 1\nnet.bridge.bridge-nf-call-iptables = 1\n" > /etc/sysctl.d/99-k3s.conf
sysctl -q -p /etc/sysctl.d/99-k3s.conf

IFACE=$(ip -o -4 addr list | awk -v ip="${SERVER_IP}/" 'index($4, ip) == 1 {print $2; exit}')
[ -n "$IFACE" ] || { echo "ERROR: No interface found for ${SERVER_IP}" >&2; ip -o -4 addr list >&2; exit 1; }

if [ ! -x /usr/local/bin/k3s ]; then
    curl -sfL --retry 3 --retry-delay 1 https://get.k3s.io | \
        INSTALL_K3S_EXEC="server --node-ip=${SERVER_IP} --flannel-iface=${IFACE} --write-kubeconfig-mode=644 --disable=local-storage,metrics-server" \
        sh -
fi

until /usr/local/bin/k3s kubectl get nodes >/dev/null 2>&1; do
    sleep 1
done

/usr/local/bin/k3s kubectl apply -f /tmp/confs/

for dep in app1 app2 app3; do
    /usr/local/bin/k3s kubectl rollout status "deployment/${dep}" --timeout=180s
done
for _ in $(seq 1 60); do
    /usr/local/bin/k3s kubectl get deployment/traefik -n kube-system >/dev/null 2>&1 && break
    sleep 1
done
/usr/local/bin/k3s kubectl rollout status deployment/traefik -n kube-system --timeout=180s
