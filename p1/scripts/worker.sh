#!/bin/sh

set -e

SERVER_IP=$1

WORKER_IP=$2

TOKEN=$3

IFACE=$(ip -o -4 addr list | grep "$WORKER_IP" | awk '{print $2}')

if systemctl is-active --quiet firewalld; then
    firewall-cmd --permanent --add-port=8472/udp
    firewall-cmd --permanent --add-port=10250/tcp
    firewall-cmd --permanent --zone=trusted --add-source=10.42.0.0/16
    firewall-cmd --permanent --zone=trusted --add-source=10.43.0.0/16
    firewall-cmd --reload
fi

until curl -skf --max-time 5 "https://${SERVER_IP}:6443/cacerts" >/dev/null 2>&1; do
    echo "Waiting for K3s server at ${SERVER_IP}:6443..."
    sleep 2
done

curl -sfL https://get.k3s.io | \
    K3S_URL="https://${SERVER_IP}:6443"\
    K3S_TOKEN="${TOKEN}"\
    INSTALL_K3S_EXEC="agent --node-ip=${WORKER_IP}\
    --flannel-iface=${IFACE}"\
    sh -