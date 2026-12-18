# Hybrid Cloud with a Public/Private CI/CD Pipeline

One pipeline, two destinations. On every run it asks: **deploy PUBLIC (AWS) or PRIVATE (my own servers)?**

- **Public:** AWS ap-south-1. Amazon ECR, EC2 Auto Scaling Group behind an Application Load Balancer (released by **CodeDeploy**), **Lambda** (released by SAM change sets with canary traffic shifting).
- **Private:** your own hypervisors (default **Proxmox VE**; VMware, Hyper-V and KVM also supported). VMs run **Kubernetes (RKE2)**, **Docker** and **Harbor**, and releases go through **GitOps** (Argo CD pulls from Git).
- **Main CI/CD:** **Jenkins**, running in Docker on your own machine. **Optional alternatives** that run the same stages: Azure Pipelines, Google Cloud Build and Oracle OCI DevOps.
- **Security rules:** one editable file, `security/rules.yaml`, drives AWS security groups, the on-prem firewall (nftables) and Kubernetes NetworkPolicy.

```
                     Developer ──PR (1 reviewer)──► Git (Azure Repos / Gitea)
                                                        │ poll
                                                        ▼
                    ┌──────────────── Jenkins (Docker) ─────────────────┐
                    │ Choose: public | private                           │
                    │ Validate ► Build ► Test ► Security scan (Trivy)    │
                    │ ► Push to registry ► APPROVAL GATE ► Deploy        │
                    └──────────────┬─────────────────────┬──────────────┘
                     PUBLIC (AWS)  │                     │  PRIVATE (on-prem)
        ECR ► Terraform plan/apply │                     │ Harbor ► commit tag to GitOps repo
        CodeDeploy ► EC2 ASG + ALB │                     │ Argo CD (in cluster) pulls + syncs
        SAM change set ► Lambda    │                     │ RKE2 Kubernetes on Proxmox VMs
                                   └──── Site-to-Site VPN ────┘
                      AWS VPC 10.20.0.0/16  ◄──IPsec──►  on-prem 10.10.0.0/16
   security/rules.yaml ─► AWS security groups | nftables on every VM | K8s NetworkPolicy
```

## How the project rules are met

| Rule | How |
|---|---|
| No GitHub Actions, Firebase or Vercel | Not used anywhere. Jenkins is the main pipeline. |
| No direct or one-click deployment | Every release passes build ► test ► scan ► registry ► **approval** ► deploy. EC2 releases go only through CodeDeploy (rolling, auto-rollback), Lambda only through CloudFormation change sets, and on-prem only through Git (Argo CD pulls). Nobody runs `kubectl apply` or `docker run` on a server. |
| Asks public or private on every run | The `DEPLOY_TYPE` parameter (`ask-me` / `public` / `private`). With `ask-me` (the default, used for automatic runs), the pipeline stops and asks. |
| Editable security rules | `security/rules.yaml` is validated by `scripts/validate_rules.py` and can change only through a reviewed PR (branch policy). The `hybrid-cloud-security-rules` job applies it to AWS, nftables and Kubernetes after its own approval gate. |
| One or several hypervisors | `infra/onprem/hypervisors.yaml` lists hosts of any type. `scripts/onprem.sh` runs the matching Terraform stack for each host. Control-plane VMs are checked to be on different hosts. |

## Folder map

```
app/                      Flask app, multi-stage Dockerfile (test stage runs pytest), tests
security/rules.yaml       THE security rules file
infra/aws/                Terraform: VPC, SGs from rules.yaml, ECR, ALB+ASG, CodeDeploy, VPN, alarms, budget
serverless/               AWS SAM: Lambda + HTTP API, canary deployment with alarm rollback
deploy/codedeploy/        appspec.yml + hook scripts (stop, pull, start, validate)
infra/onprem/             hypervisors.yaml + Terraform stacks: proxmox (default), vmware, hyperv, kvm
ansible/                  Roles: common (CIS), firewall (rules.yaml), docker, rke2, jenkins, strongswan, gitops_bootstrap
gitops/                   Pushed as its own repo: Argo CD apps (MetalLB, Traefik, Harbor, monitoring, app) + Kustomize overlays
jenkins/                  Jenkins controller image, plugins, Configuration-as-Code (users, credentials, jobs)
Jenkinsfile               Main release pipeline
pipelines/                Jenkinsfile.security, plus optional azure/, gcp/, oci/
scripts/                  validate_rules.py, rules_to_networkpolicy.py, onprem_inventory.py, onprem.sh, ci/*.sh
demo/                     Laptop-only demo (no AWS account, no hypervisor): up.sh, down.sh
```

All CI tools call the same `scripts/ci/*.sh` scripts, so Jenkins, Azure Pipelines, Cloud Build and OCI behave the same way.

---

# PART A: Laptop demo (for the presentation)

Runs the whole pipeline on one laptop, with **no AWS account, no cloud cost and no hypervisor**.

| Real system | Stands in for it in the demo |
|---|---|
| RKE2 on Proxmox VMs | `kind` cluster with 3 nodes in Docker |
| Harbor and ECR | local registry `localhost:5001` (repos `harbor/…` and `ecr/…`) |
| Azure Repos | Gitea at http://localhost:3000, with `main` protected (1 approval) |
| Argo CD | real Argo CD inside the kind cluster |
| Jenkins | the real Jenkins image and jobs from `jenkins/`, with `DEMO_MODE=true` |
| AWS deploy | `terraform validate` and a preview of the security-group rules, the real CodeDeploy revision bundle, `sam validate --lint`, and a local container acting as the EC2 instance (http://localhost:8081) |

### A1. Do this the evening before (takes 15 to 20 minutes, mostly downloads)

You need Windows with **WSL2 Ubuntu** and **Docker Desktop** with WSL integration turned on, and at least 8 GB RAM free. In Ubuntu:

```bash
sudo apt update && sudo apt install -y git curl python3 openssh-client unzip
cd ~ && unzip -o /mnt/c/Users/<YOU>/Downloads/hybrid-cloud.zip -d ~ && cd ~/hybrid-cloud
chmod +x demo/*.sh scripts/*.sh scripts/ci/*.sh deploy/codedeploy/scripts/*.sh
./demo/up.sh
```
✅ **Check:** the script ends with a box listing the URLs. Then:
```bash
kubectl get nodes                                   # 3 nodes Ready
kubectl -n argocd get applications                  # hybrid-app-demo  Synced  Healthy
curl -s localhost:8088/                             # {"message":"Hybrid Cloud App", "version":"initial", ...}
```
Open http://localhost:8080 and log in as `admin` / `admin123`. You should see two jobs. **Do one warm-up run now**, because the first run of a Jenkins job only loads its parameters: open **hybrid-cloud-deploy ► Build Now**, wait for it to finish or stop, then run the whole demo below once as a rehearsal. The rehearsal also downloads Trivy's vulnerability database, so the live run is faster.

In a second Ubuntu window, start the Argo CD UI and leave it running:
```bash
kubectl -n argocd port-forward svc/argocd-server 8443:443
```
Open https://localhost:8443 (accept the certificate warning). The password is printed by `up.sh`.

If your laptop restarts, run `./demo/up.sh` again. It skips whatever is already running.

### A2. The 5-minute demo script

Keep four browser tabs open: **Jenkins** (localhost:8080), **Argo CD** (localhost:8443), **Gitea** (localhost:3000) and **App** (localhost:8088).

**Minute 0 to 1: the idea.** Show the diagram at the top of this README.
> "One pipeline deploys the same container to a public cloud, AWS, or to our private cloud on our own hypervisors. Every run asks which one. There is no direct deployment: every release is built, tested, security-scanned, stored in a registry and approved by a person. On the private side the pipeline never touches the servers. It writes to Git, and Argo CD pulls the change."

**Minute 1 to 2: private deployment.** In Jenkins, open **hybrid-cloud-deploy ► Build with Parameters**, set `DEPLOY_TYPE = private` and click **Build**. Open the running build (**Stage View**).
> "These are the stages: validate the config, build the image, run unit tests and a smoke test, then the security scan. Trivy blocks the release if there is a critical vulnerability or a leaked secret. Then the image goes to the private registry, which is Harbor in the real setup."

When it stops at **Approval gate**, hover over it, show "Approve release … to PRIVATE" and click **Approve and deploy**.
> "Only the approvers group can click this. That is our approval gate."

Switch to **Argo CD**: `hybrid-app-demo` goes *OutOfSync*, then *Syncing*, then *Synced*. Show the commit in **Gitea ► hybrid-cloud-gitops ► Commits** ("deploy(demo): hybrid-app 2-…").
> "Jenkins only committed the new version number to the GitOps repo. Argo CD, running inside the cluster, saw the commit and rolled it out. This is GitOps."

Refresh http://localhost:8088. The `version` now shows the new build number and `target` shows `onprem-kubernetes`. Run this a few times to show the pods on the different "hypervisor" nodes:
```bash
kubectl -n hybrid-app-demo get pods -o wide
```

**Minute 2 to 3: public deployment.** Click **Build with Parameters** again, this time with `DEPLOY_TYPE = public`. Point out the extra **AWS: Terraform plan** stage. Its log lists the security-group rules generated from `security/rules.yaml`. Approve the gate.
> "In the real setup this stage runs terraform plan against our AWS account, and the approver sees the plan before clicking. Deployment then goes through CodeDeploy to the Auto Scaling Group, rolling one instance at a time with automatic rollback, and through SAM change sets to Lambda. In demo mode, a local container plays the EC2 instance, using the same CodeDeploy revision bundle."

Open http://localhost:8081. `target` shows `aws-ec2-simulated`.

**Minute 3 to 4: "ask me" mode and the security rules file.** Start a build with `DEPLOY_TYPE = ask-me`. Its first stage pauses and asks **public or private**.
> "When a commit triggers the pipeline automatically, it asks this question every time."

Abort that build. Then open `security/rules.yaml` in Gitea.
> "All network rules live in this one file: the internet-facing AWS load balancer, the AWS instances, the firewall on every on-prem VM, and the Kubernetes NetworkPolicy. `main` is protected, so a change needs a pull request and one approval."

Optionally, click **Edit** and try to commit to `main`: Gitea refuses. Choose "Create a new branch" and open the PR instead. Log in as `reviewer` / `review12345` in a private window to approve it, then merge as `demo`.

**Minute 4 to 5: applying the rules.** Run Jenkins **hybrid-cloud-security-rules ► Build with Parameters ► FORCE = true**. It validates the rules, previews the AWS security groups and the generated NetworkPolicy, stops at its approval gate, and after you approve:
- shows the nftables firewall each VM would get (rendered by the real Ansible template), and
- commits the regenerated NetworkPolicy to the GitOps repo, which Argo CD applies.
```bash
kubectl -n hybrid-app-demo get networkpolicy
```
> "To close port 22 everywhere, we delete one line in rules.yaml and raise a PR. After approval the pipeline updates AWS, every VM firewall and Kubernetes. Nobody edits a server or a security group by hand."

**Closing line:**
> "The demo ran on a laptop. The same code runs for real on AWS in Mumbai and on Proxmox: the Terraform, Ansible and GitOps files are in the repo, and Part B of the README gives the exact run order."

### A3. If something goes wrong during the demo
| Problem | Fix |
|---|---|
| Build stops at "Choose deployment" | You picked `ask-me`. Click the paused stage and choose. |
| No **Build with Parameters** button | The job's first run only loads parameters. Run **Build Now** once. |
| Argo CD stays OutOfSync | Click **Refresh** on the app in the Argo CD UI. It also polls every 20 seconds. |
| `localhost:8088` refuses the connection | Run `kubectl -n hybrid-app-demo get pods`. If you see ImagePullBackOff, re-run `./demo/up.sh`. |
| Scan stage takes long | The first run downloads the Trivy database (around 1 minute). Do the rehearsal run. |
| Docker Hub "429 Too Many Requests" | Log in with `docker login`, or wait 10 minutes and run `./demo/up.sh` again. |

Remove everything after the demo with `./demo/down.sh`.

---

# PART B: Full build (AWS + Proxmox) for the 24 Dec submission

Do the phases in order and do the **check** after each step. Commands are for WSL2 Ubuntu, in the `~/hybrid-cloud` folder, region **ap-south-1**.

> 💰 **Cost:** with the defaults (t3.micro, no NAT gateway, VPN off) AWS costs about **USD 0.60 to 0.80 per day**, mostly the load balancer. The Site-to-Site VPN adds about USD 1.20 per day when `enable_vpn=true`. With a USD 10 budget, **run `terraform destroy` at the end of every working day** (Phase B8).

## B1. Workstation and accounts (Week 1)

1. **Tools.** Follow Steps 1 and 2 of the Week 1 guide (WSL2, Docker Desktop, git, terraform, ansible, kubectl, helm, aws). Add:
   ```bash
   pip install --user aws-sam-cli && echo 'export PATH=$HOME/.local/bin:$PATH' >> ~/.bashrc && source ~/.bashrc
   ```
   ✅ `terraform -version && ansible --version && sam --version` all print versions.
2. **AWS account safety.** Turn on MFA on root, set the USD 10 budget alert, create the `terraform-admin` user, run `aws configure` with region `ap-south-1`, and create the state bucket (Week 1 guide, Step 3).
   ✅ `aws sts get-caller-identity` shows `terraform-admin`.
3. **SSH key** for the on-prem VMs:
   ```bash
   ssh-keygen -t ed25519 -f ~/.ssh/id_ed25519 -N ""
   ```
   ✅ The file `~/.ssh/id_ed25519.pub` exists.
4. **Git repositories** in Azure DevOps (Repos only, so no pipeline approval wait). Create the project `hybrid-cloud` with two repos, `hybrid-cloud` and `hybrid-cloud-gitops`, then push them:
   ```bash
   cd ~/hybrid-cloud
   git init -b main && git add -A && git commit -m "Hybrid cloud project"
   git remote add origin https://dev.azure.com/<ORG>/hybrid-cloud/_git/hybrid-cloud && git push -u origin main
   cd gitops && git init -b main && git add -A && git commit -m "GitOps repo"
   git remote add origin https://dev.azure.com/<ORG>/hybrid-cloud/_git/hybrid-cloud-gitops && git push -u origin main && cd ..
   ```
   Then go to **Repos ► Branches ► main (hybrid-cloud) ► Branch policies** and set **Require a minimum number of reviewers = 1**.
   ✅ Pushing directly to `main` of `hybrid-cloud` is refused.
5. **Edit the networks to match your LAN.** If your home or college network is not 10.10.0.0/16, change `networks:` and the sources in `security/rules.yaml`, and `network:` and the IPs in `infra/onprem/hypervisors.yaml`. Your laptop's IP **must** be inside the `ssh-admin` source, otherwise the firewall role stops rather than lock you out.
   ```bash
   python3 scripts/validate_rules.py && python3 scripts/onprem_inventory.py --check infra/onprem/hypervisors.yaml
   ```
   ✅ Both print `OK`.

## B2. AWS (Week 2)

1. Configure:
   ```bash
   cd infra/aws
   cp backend.hcl.example backend.hcl            # set your bucket name
   cp terraform.tfvars.example terraform.tfvars  # set alert_email
   terraform init -backend-config=backend.hcl
   terraform plan -out tfplan
   ```
   ✅ The plan shows about 50 resources to add and the security-group rules named after `rules.yaml` (`http`, `https`, `ssh-from-onprem` …).
2. Apply. This first apply is the bootstrap, done once from your laptop; after it, Jenkins runs Terraform.
   ```bash
   terraform apply tfplan
   terraform output
   cd ../.. && git add infra/aws/terraform.tfvars && git commit -m "AWS settings" # via a branch + PR, since main is protected
   ```
   ✅ The outputs show `alb_url`, `ecr_repository_url`, `artifacts_bucket`, `codedeploy_app` and `cicd_user`. Confirm the SNS email that AWS sends you.
3. Create the CI/CD access key: **IAM ► Users ► hybrid-dev-cicd ► Security credentials ► Create access key ► Third-party service**. Save it for `jenkins/.env`.
4. The ALB URL returns 502 until the first release. That is expected.
   ✅ `curl -I $(terraform output -raw alb_url)` returns a 502 response from the ALB.

## B3. Jenkins (main CI/CD), start now on your laptop, move to the tools VM later

```bash
cd ~/hybrid-cloud/jenkins
cp .env.example .env && nano .env      # fill AWS keys, Git PAT, repo URLs, TF_STATE_BUCKET, ALERT_EMAIL
mkdir -p secrets && cp ~/.ssh/id_ed25519 secrets/onprem_ssh_key
echo "DOCKER_GID=$(getent group docker | cut -d: -f3)" >> .env
docker compose up -d --build           # first build: ~5 min
```
If a build log says `permission denied` on `/var/run/docker.sock` (Docker Desktop), add `user: root` under `jenkins:` in `docker-compose.yml` and run `docker compose up -d` again (lab only; on the tools VM the docker group is used).

✅ http://localhost:8080 shows the jobs **hybrid-cloud-deploy** and **hybrid-cloud-security-rules**. Log in with the admin user from `.env`.

First **public** release: **hybrid-cloud-deploy ► Build Now** (loads the parameters), then **Build with Parameters ► public, dev**. Read the Terraform plan in the log and approve the gate.
✅ `curl $(terraform -chdir=../infra/aws output -raw alb_url)` returns JSON with `"target": "aws-ec2"`. **CodeDeploy ► Deployments** shows the deployment as *Succeeded*. **CloudFormation ► hybrid-dev-lambda** is *UPDATE_COMPLETE*. The `ApiUrl` output (`/info`) returns `"target": "aws-lambda"`.

## B4. Proxmox and VMs (Week 3)

**4.1 Proxmox host.** Install Proxmox VE on the server, give it a static IP (for example 10.10.0.21) and open https://10.10.0.21:8006.

**4.2 Ubuntu cloud-init template (ID 9000).** Run this in the Proxmox shell:
```bash
wget https://cloud-images.ubuntu.com/noble/current/noble-server-cloudimg-amd64.img
qm create 9000 --name ubuntu-2404-cloud --memory 2048 --cores 2 --net0 virtio,bridge=vmbr0 --scsihw virtio-scsi-pci --agent enabled=1
qm set 9000 --scsi0 local-lvm:0,import-from=$PWD/noble-server-cloudimg-amd64.img
qm set 9000 --ide2 local-lvm:cloudinit --boot order=scsi0 --serial0 socket --vga serial0
qm template 9000
```
✅ VM 9000 appears with a template icon.

**4.3 API token for Terraform.** Run this in the Proxmox shell:
```bash
pveum user add terraform@pve
pveum aclmod / -user terraform@pve -role Administrator
pveum user token add terraform@pve tf --privsep 0     # copy the secret shown
```
On your laptop:
```bash
export TF_VAR_proxmox_api_token='terraform@pve!tf=<secret>'
```
(Other hypervisors: set `TF_VAR_vsphere_password` or `TF_VAR_hyperv_password`. KVM uses your SSH key. See `infra/onprem/hypervisors.mixed.example.yaml`.)

**4.4 Create the VMs.** Edit `infra/onprem/hypervisors.yaml` (endpoint, node, IPs), then run:
```bash
cd ~/hybrid-cloud
./scripts/onprem.sh plan
./scripts/onprem.sh apply          # type yes for each host
```
✅ The VMs `k8s-cp1`, `k8s-w1` and `cicd1` are running in Proxmox, `ssh ops@10.10.1.11 hostname` works, and `ansible/inventory/hosts.yml` has been regenerated.
More hosts later: see `hypervisors.proxmox-cluster.example.yaml` (3 nodes, control plane spread 1 per node).

## B5. Harden, firewall, Kubernetes, GitOps (Week 3-4)

```bash
cd ~/hybrid-cloud/ansible
ansible-galaxy collection install -r requirements.yml
cp inventory/group_vars/vault.example.yml inventory/group_vars/vault.yml && nano inventory/group_vars/vault.yml
ansible-vault encrypt inventory/group_vars/vault.yml
nano inventory/group_vars/all.yml        # set gitops_repo_url
ansible all -m ping                                              # ✅ all SUCCESS
ansible-playbook playbooks/harden.yml   --ask-vault-pass         # ✅ failed=0
ansible-playbook playbooks/firewall.yml --ask-vault-pass         # ✅ "OK: <your ip> is allowed SSH"
ansible-playbook playbooks/kubernetes.yml --ask-vault-pass       # ✅ ~10 min
export KUBECONFIG=~/.kube/hybrid-onprem.yaml && kubectl get nodes   # ✅ all Ready
ansible-playbook playbooks/tools.yml   --ask-vault-pass          # Docker + Jenkins on cicd1
ansible-playbook playbooks/gitops.yml  --ask-vault-pass          # Argo CD + root app
```
✅ `kubectl -n argocd get applications` lists metallb, traefik, harbor, monitoring and hybrid-app-dev/prod, all *Synced* within about 10 minutes. On your laptop, add `10.10.1.200 harbor.lab.local grafana.lab.local app-dev.lab.local` to `C:\Windows\System32\drivers\etc\hosts`.

**Harbor:** open https://harbor.lab.local (admin / the password set in `gitops/argocd/30-harbor.yaml`, change it straight away). Create a **public** project `hybrid` and a robot account with push rights. Put the robot account in `jenkins/.env` (`HARBOR_USERNAME`, `HARBOR_PASSWORD`), set `ONPREM_K8S_HOST=10.10.1.11`, then re-run `ansible-playbook playbooks/tools.yml`. Jenkins now runs on the tools VM at http://10.10.1.30:8080, and you can stop the laptop copy with `docker compose down` in `jenkins/`.

First **private** release: **Build with Parameters ► private, dev ► approve**.
✅ `kubectl -n hybrid-app-dev get pods` shows 2 Running pods with the new tag, and http://app-dev.lab.local returns `"target": "onprem-kubernetes"`.

## B6. Site-to-Site VPN (Week 4)

1. In `infra/aws/terraform.tfvars`, set `enable_vpn = true` and `onprem_public_ip = <your router's public IP>`, merge that through a PR, and run a **public** release (or `terraform apply` from your laptop).
2. Copy the tunnel details into Ansible:
   ```bash
   terraform -chdir=infra/aws output vpn_tunnel1_address; terraform -chdir=infra/aws output -raw vpn_tunnel1_psk
   ```
   Put the addresses in `ansible/inventory/group_vars/all.yml` (`vpn_enabled: true`, `vpn_tunnel1_address` …) and the PSKs in `vault.yml` (`ansible-vault edit`).
3. On your router: forward **UDP 500 and 4500** to 10.10.1.30 and add a static route **10.20.0.0/16 via 10.10.1.30**.
4. Run `ansible-playbook playbooks/firewall.yml playbooks/tools.yml --ask-vault-pass`.
✅ `ssh ops@10.10.1.30 sudo swanctl --list-sas` shows `ESTABLISHED`, **VPC ► Site-to-Site VPN ► Tunnel details** shows Tunnel 1 *UP*, and from an on-prem VM you can reach an EC2 private IP.

## B7. Security rules change, end to end (Week 5)

1. Create a branch, delete the `ssh-from-onprem` line in `security/rules.yaml`, open a PR, get it approved and merge it.
2. Within 5 minutes Jenkins starts **hybrid-cloud-security-rules**. Check the plan (`- ingress rule ssh-from-onprem`) and approve.
✅ `aws ec2 describe-security-group-rules --filters Name=group-id,Values=<app sg id>` no longer shows port 22. `ssh ops@10.10.1.11 sudo nft list table inet hybrid_filter` matches the file. The `allow-from-rules-yaml` NetworkPolicy has been updated in Git.

## B8. Monitoring, testing, cost control (Week 6)

- **Grafana:** http://grafana.lab.local (admin / ChangeMe-Grafana-123). **CloudWatch:** alarms for ALB 5xx, unhealthy hosts and VPN down, sent to email.
- **High availability test** (needs 3 hosts, see `hypervisors.proxmox-cluster.example.yaml`): shut down one Proxmox node.
  ✅ `kubectl get nodes` shows one node NotReady, and the app keeps answering.
- **Rollback test:** break `/health` in `app/app.py` and release to public.
  ✅ CodeDeploy fails ValidateService and rolls back automatically, and the ALB keeps serving the old version.
- **End of every day:**
  ```bash
  terraform -chdir=infra/aws destroy      # keeps your code, removes cost
  ```
  Re-create the next day with `terraform apply` (about 5 minutes) followed by a public release.

---

## Optional pipeline alternatives
- **Azure Pipelines:** `pipelines/azure/azure-pipelines.yml` (runtime parameter `deploymentType`, approvals on Environments) and `azure-pipelines-pr.yml` (branch-policy build validation). Needs the free parallelism grant or a self-hosted agent pool `OnPrem-Agents`.
- **Google Cloud Build:** `pipelines/gcp/cloudbuild.yaml`, with `_DEPLOY_TYPE` chosen at submit time and trigger approval as the gate.
- **Oracle OCI DevOps:** `pipelines/oci/build_spec.yaml`, with `DEPLOY_TYPE` as a run parameter and an Approval stage in the deployment pipeline.

## What was tested before delivery, and what was not
**Tested offline (passed):**
- `terraform validate` on `infra/aws` (AWS provider 6.x) and the VMware stack
- `terraform fmt -check` on all Terraform
- the Docker image test stage (pytest) and runtime stage, plus a read-only, non-root container serving `/` and `/health`
- the smoke test script
- `ansible-lint` (production profile, 0 findings) and `--syntax-check`
- the nftables file rendered from `rules.yaml`, which passed `nft -c`
- `yamllint` on every YAML file
- `kustomize build` of the dev, prod and demo overlays
- `shellcheck` on all scripts
- the rules and hypervisor validators
- the GitOps tag-update and NetworkPolicy commit scripts, against a local Git repo

**Not tested (needs your accounts or hardware):**
- `terraform plan/apply` against AWS, CodeDeploy, SAM deploy and the VPN
- the Proxmox, Hyper-V and KVM Terraform stacks: written for the bpg/proxmox 0.89, taliesins/hyperv 1.2 and libvirt 0.8.3 providers, but their providers could not be downloaded in the build environment; `./scripts/onprem.sh plan` checks them on your machine
- the Ansible roles on real VMs, Harbor and Argo CD on RKE2, Jenkins pipeline runs, and `demo/up.sh` itself

Do the A1 rehearsal tonight so any surprise shows up before the demo.
