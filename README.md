# P3 setup

One setup script and four manifest files. Run inside your Debian VM with Docker running and Docker access available to your user. Docker, K3d, kubectl and curl must already be installed. K3d runs K3s inside its node containers, so a separate host K3s service is not used.

## Run

From this directory, run the following command.

```bash
bash p3/scripts/setup.sh
```

Use `sudo bash p3/scripts/setup.sh` if your VM requires root for Docker. Subsequent kubectl commands should use that same user, adding sudo when the script was run with sudo. Setup merges the `iot` context into that user's kubeconfig and selects it.

The script performs these steps automatically.

1. Create the `iot` K3d cluster, or start and reuse the existing one.
2. Map VM port 8888 to server node port 30088 and verify an existing cluster has that mapping.
3. Select the cluster's kubectl context and wait for the node.
4. Apply the namespace manifest to create `argocd` and `dev`.
5. Install Argo CD v3.6.7 on a fresh cluster, retaining an existing installation.
6. Apply the Argo CD Application manifest pointing to your public repository.
7. Wait for automatic deployment and display the application response.

Existing installed tools are used. The installed kubectl must be compatible with the Kubernetes version used by your installed K3d. Network access is needed to download images, the Argo CD installation manifest and GitHub configuration.

## Files

| File | Purpose |
|---|---|
| `p3/scripts/setup.sh` | Complete cluster and Argo CD bootstrap |
| `p3/confs/namespaces.yaml` | Both namespaces |
| `p3/confs/argocd-application.yaml` | Public GitHub source and automatic sync policy |
| `p3/confs/app/deployment.yaml` | Reference application Deployment using v1 |
| `p3/confs/app/service.yaml` | Reference application Service on NodePort 30088 |

Your public repository is [Redaa0/rmoutaou-iot](https://github.com/Redaa0/rmoutaou-iot), branch `main`, with application manifests at the root. Its files were checked when preparing this package and requested v1. Setup deploys whichever version Git currently requests.

The application Deployment and Service are applied by Argo CD from GitHub. Local copies are included for submission and reference. Editing them locally has no deployment effect until you commit their contents to the watched repository. Keep only the application manifests in that repository root. Keep this complete package in your submission repository.

## Required v1 to v2 demonstration

After setup, verify v1 on the Debian VM.

```bash
curl http://localhost:8888
```

Edit `deployment.yaml` in the public GitHub repository, change `wil42/playground:v1` to `wil42/playground:v2` and commit to `main`.

Watch Argo CD detect the Git change.

```bash
kubectl get applications -n argocd -w
```

When it shows Synced and Healthy, press Ctrl+C and verify the result.

```bash
kubectl rollout status deployment/playground -n dev --timeout=600s
kubectl get deployment playground -n dev -o jsonpath='{.spec.template.spec.containers[0].image}'
echo
curl http://localhost:8888
```

The image and response should identify v2. Git detection can take several minutes. Argo CD performs deployment automatically after the Git commit, with no dashboard action or manual application of the Deployment manifest.

## Inspect or troubleshoot

```bash
kubectl get nodes
kubectl get namespaces
kubectl get applications -n argocd
kubectl get pods,services -n dev
kubectl describe application playground -n argocd
```

From another computer, the application is available at `http://VM_IP:8888` when VM networking allows access. The optional dashboard can be accessed using the port-forward and SSH tunnel from our manual setup.

This package starts with tools already installed, as requested. The subject's separate installation-script requirement still applies to the final submission.

Shell syntax, ShellCheck, YAML consistency and simulated fresh/repeated setup are checked locally. The script has not been run on your remote Debian VM.
