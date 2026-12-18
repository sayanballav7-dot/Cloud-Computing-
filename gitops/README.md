# hybrid-cloud-gitops

This folder is pushed as its **own Git repository** (`hybrid-cloud-gitops`).
Argo CD inside the on-prem Kubernetes cluster watches it and applies whatever is here.
Nobody runs `kubectl apply` by hand and the CI pipeline never talks to the cluster:
it only commits a new image tag to `apps/hybrid-app/overlays/<env>/kustomization.yaml`.

- `argocd/`  - the "app of apps": one Argo CD Application per component
- `platform/` - cluster add-ons config (MetalLB address pool)
- `apps/hybrid-app/` - the app (Kustomize base + dev/prod/demo overlays)
- `apps/hybrid-app/base/networkpolicy.yaml` - GENERATED from security/rules.yaml
