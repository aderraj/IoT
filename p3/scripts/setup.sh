#!/usr/bin/env bash
set -euo pipefail
P3_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
k() { kubectl --context=k3d-iot "$@"; }

for tool in docker k3d kubectl curl; do
  command -v "$tool" >/dev/null || { echo "Missing required tool: $tool" >&2; exit 1; }
done
docker info >/dev/null

# Fail fast if rootless Docker lacks cgroup v2 cpuset delegation (avoids 600s hang).
if docker context show 2>/dev/null | grep -qx 'rootless'; then
  CGROUP_CTRL="/sys/fs/cgroup/user.slice/user-$(id -u).slice/user@$(id -u).service/cgroup.controllers"
  if [ -r "$CGROUP_CTRL" ] && ! grep -qw cpuset "$CGROUP_CTRL"; then
    echo "ERROR: Rootless Docker lacks 'cpuset' cgroup v2 delegation (k3s will crash)." >&2
    echo "       Run 'docker context use default' (after joining 'docker' group) or enable cpuset delegation." >&2
    exit 1
  fi
fi

# Create the cluster (disabling unused Traefik and metrics-server to save RAM & startup time),
# or start and reuse an existing 'iot' cluster.
if ! k3d cluster list --no-headers | awk '$1=="iot"{found=1} END{exit !found}'; then
  k3d cluster create iot --servers 1 \
    --k3s-arg "--disable=traefik,metrics-server@server:0" \
    --port '8888:30088@server:0' \
    --port '8087:30087@server:0' \
    --port '8090:30090@server:0' \
    --wait --timeout 300s
else
  k3d cluster start iot >/dev/null
fi

kubectl config use-context k3d-iot >/dev/null
k wait --for=condition=Ready nodes --all --timeout=300s
k apply -f "$P3_DIR/confs/namespaces.yaml"

# Install Argo CD only if not already present (idempotent).
# Seed argocd-cm before applying install.yaml so controller and repo-server
# start with 15s polling / 0s jitter on first boot without needing a restart.
if ! k get deployment/argocd-server -n argocd >/dev/null 2>&1; then
  k -n argocd apply --server-side --field-manager=iot-setup -f - <<'EOF'
apiVersion: v1
kind: ConfigMap
metadata:
  name: argocd-cm
  namespace: argocd
  labels:
    app.kubernetes.io/name: argocd-cm
    app.kubernetes.io/part-of: argocd
data:
  timeout.reconciliation: "15s"
  timeout.reconciliation.jitter: "0s"
EOF
  TMP_ARGOCD="$(mktemp)"
  trap 'rm -f "$TMP_ARGOCD"' EXIT
  curl -fsSL --retry 3 --retry-delay 1 --compressed \
    https://raw.githubusercontent.com/argoproj/argo-cd/v3.6.7/manifests/install.yaml \
    -o "$TMP_ARGOCD"
  k apply -n argocd --server-side --force-conflicts -f "$TMP_ARGOCD"
  k wait --for=condition=Established crd/applications.argoproj.io --timeout=120s
fi
if [ "$(k -n argocd get cm argocd-cm -o jsonpath='{.data.timeout\.reconciliation}/{.data.timeout\.reconciliation\.jitter}')" != "15s/0s" ]; then
  k -n argocd patch cm argocd-cm --type merge \
    -p '{"data":{"timeout.reconciliation":"15s","timeout.reconciliation.jitter":"0s"}}'
  k -n argocd rollout restart statefulset/argocd-application-controller deployment/argocd-repo-server
  k -n argocd rollout status statefulset/argocd-application-controller --timeout=300s
  k -n argocd rollout status deployment/argocd-repo-server --timeout=300s
fi
k rollout status deployment/argocd-server -n argocd --timeout=300s
k -n argocd patch svc argocd-server --type='strategic' \
  -p '{"spec":{"type":"NodePort","ports":[{"name":"https","port":443,"nodePort":30087}]}}'

# Argo CD deploys the application's Deployment and Service from GitHub.
k apply -f "$P3_DIR/confs/argocd-application.yaml"
k wait --for=jsonpath='{.status.sync.status}'=Synced \
  application/playground -n argocd --timeout=600s
k wait --for=jsonpath='{.status.health.status}'=Healthy \
  application/playground -n argocd --timeout=600s
k rollout status deployment/playground -n dev --timeout=300s

k get applications -n argocd
k get pods,services -n dev
curl -fsS --retry 30 --retry-connrefused --retry-delay 1 http://localhost:8888
echo
echo "Argo CD UI: https://localhost:8087"
