#!/usr/bin/env bash
# =====================================================================
#  Laptop demo: the whole hybrid pipeline with NO AWS account, NO cloud
#  cost and NO hypervisor. Run from the repo root in WSL2 Ubuntu:
#       ./demo/up.sh          (first run ~10-15 min: downloads images)
#  Creates:
#    kind-registry  local registry      localhost:5001 (stands in for ECR + Harbor)
#    hybrid-demo    3-node Kubernetes   (stands in for RKE2 on Proxmox)
#    Argo CD        GitOps controller in the cluster
#    gitea          Git server          http://localhost:3000 (stands in for Azure Repos)
#    jenkins        CI/CD               http://localhost:8080
#  Public (AWS) side in demo: Terraform validate + rule preview, and a local
#  container that runs the CodeDeploy revision (http://localhost:8081).
# =====================================================================
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
DEMO="$ROOT/demo"
BIN="$HOME/.local/bin"; mkdir -p "$BIN"; export PATH="$BIN:$PATH"
CLUSTER=hybrid-demo
REG_NAME=kind-registry; REG_PORT=5001
GITEA_USER=demo; GITEA_PASS=demo12345
REVIEWER=reviewer; REVIEWER_PASS=review12345
say() { printf '\n\033[1;32m### %s\033[0m\n' "$*"; }

say "1/8 Checking tools"
command -v docker >/dev/null || { echo "Install Docker Desktop with WSL integration first"; exit 1; }
docker info >/dev/null || { echo "Docker is not running"; exit 1; }
for t in git curl python3 ssh-keygen; do command -v $t >/dev/null || { echo "missing $t: sudo apt install -y git curl python3 openssh-client"; exit 1; }; done
if ! command -v kind >/dev/null; then
  curl -fsSLo "$BIN/kind" https://kind.sigs.k8s.io/dl/v0.31.0/kind-linux-amd64 && chmod +x "$BIN/kind"
fi
if ! command -v kubectl >/dev/null; then
  curl -fsSLo "$BIN/kubectl" "https://dl.k8s.io/release/$(curl -fsSL https://dl.k8s.io/release/stable.txt)/bin/linux/amd64/kubectl" && chmod +x "$BIN/kubectl"
fi
kind version; kubectl version --client | head -1

say "2/8 Local registry on localhost:${REG_PORT}"
if [ "$(docker inspect -f '{{.State.Running}}' $REG_NAME 2>/dev/null || true)" != "true" ]; then
  docker run -d --restart=always -p "127.0.0.1:${REG_PORT}:5000" --name $REG_NAME registry:2
fi

say "3/8 Kubernetes cluster (kind, 3 nodes)"
if ! kind get clusters | grep -x $CLUSTER >/dev/null; then
  kind create cluster --config "$DEMO/kind-config.yaml" --wait 120s
fi
for node in $(kind get nodes --name $CLUSTER); do
  docker exec "$node" mkdir -p "/etc/containerd/certs.d/localhost:${REG_PORT}"
  printf '[host."http://%s:5000"]\n' "$REG_NAME" | docker exec -i "$node" cp /dev/stdin "/etc/containerd/certs.d/localhost:${REG_PORT}/hosts.toml"
done
docker network connect kind $REG_NAME 2>/dev/null || true
kubectl config use-context kind-$CLUSTER >/dev/null
kubectl get nodes

say "4/8 Git server (Gitea) with two repos + protected main branch"
if ! docker ps --format '{{.Names}}' | grep -x gitea >/dev/null; then
  docker run -d --name gitea --restart=always --network kind -p 3000:3000 \
    -e GITEA__security__INSTALL_LOCK=true -e GITEA__database__DB_TYPE=sqlite3 \
    -e GITEA__server__ROOT_URL=http://localhost:3000/ -e GITEA__service__DISABLE_REGISTRATION=true \
    gitea/gitea:1.26
fi
until curl -fsS http://localhost:3000/api/healthz >/dev/null 2>&1; do sleep 2; done
docker exec -u git gitea gitea admin user create --admin --username $GITEA_USER --password $GITEA_PASS \
  --email demo@example.com --must-change-password=false >/dev/null 2>&1 || true
docker exec -u git gitea gitea admin user create --username $REVIEWER --password $REVIEWER_PASS \
  --email reviewer@example.com --must-change-password=false >/dev/null 2>&1 || true
api() { curl -fsS -u "$GITEA_USER:$GITEA_PASS" -H 'Content-Type: application/json' "$@"; }
for r in hybrid-cloud hybrid-cloud-gitops; do
  api -X POST http://localhost:3000/api/v1/user/repos -d "{\"name\":\"$r\",\"private\":false,\"default_branch\":\"main\"}" >/dev/null 2>&1 || true
done
push_dir() { # src-dir repo
  local tmp; tmp="$(mktemp -d)"
  cp -R "$1/." "$tmp/"; rm -rf "$tmp/.git"
  (cd "$tmp" && git init -q -b main && git add -A && \
   git -c user.name=demo -c user.email=demo@example.com commit -qm "Initial import" && \
   git push -q -f "http://$GITEA_USER:$GITEA_PASS@localhost:3000/$GITEA_USER/$2.git" main) || true
  rm -rf "$tmp"
}
if ! api http://localhost:3000/api/v1/repos/$GITEA_USER/hybrid-cloud/branches/main >/dev/null 2>&1; then
  push_dir "$ROOT" hybrid-cloud
  push_dir "$ROOT/gitops" hybrid-cloud-gitops
  api -X PUT "http://localhost:3000/api/v1/repos/$GITEA_USER/hybrid-cloud/collaborators/$REVIEWER" -d '{"permission":"write"}' >/dev/null || true
  api -X POST "http://localhost:3000/api/v1/repos/$GITEA_USER/hybrid-cloud/branch_protections" \
    -d '{"rule_name":"main","branch_name":"main","enable_push":false,"required_approvals":1,"block_on_rejected_reviews":true}' >/dev/null || true
fi
GITEA_IP=$(docker inspect -f '{{(index .NetworkSettings.Networks "kind").IPAddress}}' gitea)

say "5/8 Argo CD (GitOps) in the cluster"
kubectl create namespace argocd --dry-run=client -o yaml | kubectl apply -f - >/dev/null
kubectl apply -n argocd --server-side --force-conflicts -f https://raw.githubusercontent.com/argoproj/argo-cd/stable/manifests/install.yaml >/dev/null
kubectl -n argocd patch configmap argocd-cm --type merge -p '{"data":{"timeout.reconciliation":"20s"}}'
kubectl -n argocd rollout restart statefulset argocd-application-controller >/dev/null
kubectl -n argocd rollout status deploy/argocd-server --timeout=300s
kubectl -n argocd rollout status deploy/argocd-repo-server --timeout=300s

say "6/8 First image + Argo CD application for the private side"
docker build -q --target runtime --build-arg APP_VERSION=initial -t localhost:${REG_PORT}/harbor/hybrid-app:initial "$ROOT/app"
docker push -q localhost:${REG_PORT}/harbor/hybrid-app:initial
cat <<YAML | kubectl apply -f -
apiVersion: argoproj.io/v1alpha1
kind: Application
metadata:
  name: hybrid-app-demo
  namespace: argocd
spec:
  project: default
  source:
    repoURL: http://${GITEA_IP}:3000/${GITEA_USER}/hybrid-cloud-gitops.git
    targetRevision: main
    path: apps/hybrid-app/overlays/demo
  destination:
    server: https://kubernetes.default.svc
    namespace: hybrid-app-demo
  syncPolicy:
    automated: {prune: true, selfHeal: true}
    syncOptions: [CreateNamespace=true]
YAML

say "7/8 Jenkins (builds its image the first time: ~5 min)"
mkdir -p "$DEMO/.secrets"
[ -f "$DEMO/.secrets/onprem_ssh_key" ] || ssh-keygen -q -t ed25519 -N "" -C jenkins-demo -f "$DEMO/.secrets/onprem_ssh_key"
kind get kubeconfig --name $CLUSTER --internal > "$DEMO/.secrets/kubeconfig"
chmod 644 "$DEMO/.secrets/kubeconfig" "$DEMO/.secrets/onprem_ssh_key"
cat > "$DEMO/.jenkins-demo.env" <<ENV
JENKINS_URL=http://localhost:8080/
JENKINS_ADMIN_ID=admin
JENKINS_ADMIN_PASSWORD=admin123
JENKINS_APPROVER_ID=approver
JENKINS_APPROVER_PASSWORD=approve123
APP_REPO_URL=http://gitea:3000/${GITEA_USER}/hybrid-cloud.git
GITOPS_REPO_URL=http://gitea:3000/${GITEA_USER}/hybrid-cloud-gitops.git
GIT_USERNAME=${GITEA_USER}
GIT_TOKEN=${GITEA_PASS}
AWS_REGION=ap-south-1
AWS_ACCESS_KEY_ID=demo-not-used
AWS_SECRET_ACCESS_KEY=demo-not-used
TF_STATE_BUCKET=demo-not-used
ALERT_EMAIL=demo@example.com
HARBOR_HOST=localhost:${REG_PORT}
HARBOR_PROJECT=harbor
HARBOR_USERNAME=demo
HARBOR_PASSWORD=demo
ONPREM_K8S_HOST=127.0.0.1
ONPREM_SSH_USER=ops
DEMO_MODE=true
DEMO_REGISTRY=localhost:${REG_PORT}
KUBECONFIG_PATH=/run/secrets/kubeconfig
ENV
touch "$ROOT/jenkins/.env"
(cd "$ROOT/jenkins" && docker compose -f docker-compose.yml -f ../demo/docker-compose.demo.yml up -d --build)
until curl -fsS -o /dev/null http://localhost:8080/login 2>/dev/null; do sleep 3; done

say "8/8 Ready"
ARGO_PW=$(kubectl -n argocd get secret argocd-initial-admin-secret -o jsonpath='{.data.password}' | base64 -d)
cat <<INFO

  Jenkins        http://localhost:8080        admin / admin123   (approver / approve123)
  Gitea (Git)    http://localhost:3000        demo / demo12345   (reviewer / review12345)
  Argo CD        run: kubectl -n argocd port-forward svc/argocd-server 8443:443
                 then https://localhost:8443  admin / ${ARGO_PW}
  App PRIVATE    http://localhost:8088        (Kubernetes, deployed by Argo CD)
  App PUBLIC     http://localhost:8081        (appears after a 'public' run: simulated EC2)

  Next: open Jenkins -> hybrid-cloud-deploy -> Build with Parameters.
  (The very first build only loads the parameters; run it, then use Build with Parameters.)
  Stop everything: ./demo/down.sh
INFO
