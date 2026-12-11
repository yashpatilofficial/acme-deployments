# acme-deployments

Desired state of the Acme services, per environment. Argo CD's `acme-services` Application
(defined in [acme-platform](https://github.com/yashpatilofficial/acme-platform) `tenants/acme`) syncs
`services/overlays/dev` into the `acme` namespace. This repo can only touch that namespace. The
`AppProject` blocks cluster-scoped kinds, quotas and mesh policy, which stay with the platform.

```
services/
  bases/acme-api      Deployment ×2 (track=stable|canary), Service, HPA, PDB, ServiceMonitor,
                      ExternalSecret, DestinationRule (subsets), VirtualService (weights)
  bases/acme-worker   Deployment, Service (admin only), PDB, ServiceMonitor, ExternalSecret
  overlays/dev        image tags (kustomization.yaml) + release state (release.yaml)
scripts/release.sh    canary | weight | promote | abort: every rollout step is a commit
scripts/check-release.sh  invariants CI enforces (tag == VERSION, weights sum to 100, canary has pods)
```

## Release flow

```
acme-app main ──▶ signed images in GHCR (<yyyymmdd>-<sha8>)
                        │  polled every 30 min, cosign-verified
                        ▼
image-updater ──▶ PR "dev: canary <tag> at 10%" ──▶ CI (kustomize, kubeconform, Kyverno incl. signatures)
                        │ merge
                        ▼
Argo CD syncs: acme-api canary pods take 10% via Istio, acme-worker rolls
                        │ watch "Acme / Golden signals → Traffic by version" and the burn-rate alerts
                        ▼
release.sh promote (PR)   or   release.sh abort / git revert (PR)
```

- **Pull, not push.** The app repo has no token for this repo. The updater uses only this repo's
  `GITHUB_TOKEN`. GitHub holds CI on bot-opened PRs until the owner approves the run, so approving it is the
  human gate before the canary merges (a dispatched run would not count toward branch protection).
- **Signed or nothing.** The updater runs `cosign verify` and checks the issuer, the shared publish workflow identity and the
  source repository. In the cluster, Kyverno verifies the same signature at admission. Kyverno 1.20 cannot match the
  source-repository claim, so the registry allow-list (`ghcr.io/yashpatilofficial/*`) covers that part.
- **Canary only where it is meaningful.** HTTP traffic is split by weight. Kafka consumers in one
  group share partitions, so the worker rolls normally, and its safety comes from DLQ handling and idempotent writes.
- **Secrets** come from AWS Secrets Manager `acme/<env>/<service>`, which Terraform writes in `acme-infrastructure`.

## Local checks

```bash
kubectl kustomize services/overlays/dev
./scripts/check-release.sh
kyverno apply ../acme-platform/addons/kyverno-policies/base \
  --resource <(kubectl kustomize services/overlays/dev | yq 'select(.kind == "Deployment")') \
  --values-file ci/kyverno-values.yaml
```
