# Bonus — local GitLab

From the repository root on the Debian VM, run this with the same user as P3.

```bash
bash bonus/scripts/setup.sh
```

Use a running Docker daemon, k3d, kubectl, curl and tar. Allow ample VM resources for GitLab (aim for 4 CPUs, 12 GB RAM and 25 GB free disk). The first startup can take several minutes. Check progress with `kubectl --context=k3d-iot -n gitlab logs -f deploy/gitlab`.

On a fresh VM the script runs P3 first, which requires access to GitHub. Otherwise it expects a running P3 cluster. GitLab CE uses the official latest image on pod creation. K3s local storage retains data across pod restarts. Deleting the cluster can destroy it.

The seed script runs inside GitLab. It uses a temporary API token to create a public project and commit the two files from p3/confs/app. It requests token revocation on exit. An existing main branch is kept. The playground Application switches to the internal GitLab Service. Only the workload manifests in GitLab control dev after that switch.

## Demonstrate v1 to v2

On the VM, retrieve the initial root password privately on first installation and start the UI tunnel.

```bash
kubectl --context=k3d-iot -n gitlab exec deploy/gitlab -- cat /etc/gitlab/initial_root_password
kubectl --context=k3d-iot -n gitlab port-forward svc/gitlab 8090:80
```

From your laptop in a separate terminal, run `ssh -N -L 8090:127.0.0.1:8090 user@vm-host` with your VM address substituted if needed. Open http://localhost:8090/root/rmoutaou-iot and sign in as root. Change the initial password and disable public sign-ups for this lab. Keep the HTTP service internal.

Edit deployment.yaml in the GitLab single-file editor. Change wil42/playground:v1 to wil42/playground:v2 and commit to main. Allow a few minutes for Argo CD to poll. Compare the revision with your commit and check the response on the VM.

```bash
kubectl --context=k3d-iot -n argocd get application playground -o wide
kubectl --context=k3d-iot -n dev get pods,svc
curl http://localhost:8888/
```

Expect Synced, Healthy and a response containing v2. To restore P3's GitHub source, run the following from the project root.

```bash
kubectl --context=k3d-iot apply -f p3/confs/argocd-application.yaml
```
