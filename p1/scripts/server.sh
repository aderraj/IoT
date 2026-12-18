#!/bin/sh

set -e

SERVER_IP=$1

TOKEN=$2

IFACE=$(ip -o -4 addr list | grep "$SERVER_IP" | awk '{print $2}')

if systemctl is-active --quiet firewalld; then
    firewall-cmd --permanent --add-port=6443/tcp
    firewall-cmd --permanent --add-port=8472/udp
    firewall-cmd --permanent --add-port=10250/tcp
    firewall-cmd --permanent --zone=trusted --add-source=10.42.0.0/16
    firewall-cmd --permanent --zone=trusted --add-source=10.43.0.0/16
    firewall-cmd --reload
fi

curl -sfL https://get.k3s.io |\
    K3S_TOKEN="$TOKEN"\
    INSTALL_K3S_EXEC="server --node-ip=${SERVER_IP}\
    --flannel-iface=${IFACE}\
    --write-kubeconfig-mode 644\
    --disable=traefik,servicelb,local-storage,metrics-server"\
    sh -

