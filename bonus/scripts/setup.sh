#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
k() { kubectl --context=k3d-iot "$@"; }

# Start P3 only on a fresh VM.
if ! k3d cluster list --no-headers | awk '$1=="iot"{found=1} END{exit !found}'; then
  bash ../p3/scripts/setup.sh
fi
k -n argocd get application playground >/dev/null
k apply -f confs/gitlab.yaml
k -n gitlab wait --for=condition=Available deployment/gitlab --timeout=1800s

# Only the two workload manifests belong in GitLab.
revision=$(tar -C ../p3/confs/app -cf - deployment.yaml service.yaml |
  k -n gitlab exec -i deployment/gitlab -- bash -c "$(cat scripts/seed.sh)")
[[ "$revision" =~ ^[0-9a-f]{40}$ ]] || { echo "Missing GitLab commit" >&2; exit 1; }

# A previous Synced status may still refer to GitHub.
k apply -f confs/argocd-application.yaml
k -n argocd annotate application playground argocd.argoproj.io/refresh=hard --overwrite
k -n argocd wait application/playground --timeout=900s \
  --for=jsonpath='{.status.sync.revision}'="$revision"
k -n argocd wait application/playground --timeout=900s --for=jsonpath='{.status.sync.status}'=Synced
k -n argocd wait application/playground --timeout=900s --for=jsonpath='{.status.health.status}'=Healthy
k -n dev rollout status deployment/playground --timeout=600s
curl -fsS --retry 30 --retry-connrefused --retry-delay 1 http://localhost:8888/
echo
