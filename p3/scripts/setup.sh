#!/usr/bin/env bash
set -euo pipefail
P3_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)

for tool in docker k3d kubectl curl; do
  command -v "$tool" >/dev/null || { echo "Missing required tool: $tool" >&2; exit 1; }
done
docker info >/dev/null

# Create a new cluster and select its context in kubeconfig.
k3d cluster create iot --servers 1 \
  --port '8888:30088@server:0' --wait --timeout 600s
kubectl config use-context k3d-iot
kubectl wait --for=condition=Ready nodes --all --timeout=600s
kubectl apply -f "$P3_DIR/confs/namespaces.yaml"

# Install Argo CD.
kubectl apply -n argocd --server-side --force-conflicts \
  -f https://raw.githubusercontent.com/argoproj/argo-cd/v3.6.7/manifests/install.yaml
kubectl wait --for=condition=Established crd/applications.argoproj.io --timeout=120s
kubectl rollout status deployment/argocd-server -n argocd --timeout=600s

# Argo CD deploys the application's Deployment and Service from GitHub.
kubectl apply -f "$P3_DIR/confs/argocd-application.yaml"
kubectl wait --for=jsonpath='{.status.sync.status}'=Synced \
  application/playground -n argocd --timeout=900s
kubectl wait --for=jsonpath='{.status.health.status}'=Healthy \
  application/playground -n argocd --timeout=900s
kubectl rollout status deployment/playground -n dev --timeout=600s

kubectl get applications -n argocd
kubectl get pods,services -n dev
curl --fail --retry 30 --retry-connrefused --retry-delay 2 http://localhost:8888
echo
