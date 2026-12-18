# Presentation dashboard

One web page that shows the whole hybrid cloud from a single screen and can
start a release: the **Run pipeline** panel, the release flow (lit up live from
Jenkins), the public AWS side, the private Kubernetes + Argo CD side, and links
to every real UI.

Start it in WSL:

    ~/hybrid-cloud/dashboard/start.sh

Open http://localhost:8099 in the Windows browser. Stop with Ctrl+C.

## Run pipeline panel

- Choose **PUBLIC (AWS)** or **PRIVATE (Kubernetes)**, environment **dev**, press **Start**.
- The server calls the Jenkins API: `POST /job/hybrid-cloud-deploy/buildWithParameters`
  with `DEPLOY_TYPE` and `ENVIRONMENT`. That is the same as Build with Parameters in Jenkins.
- Jenkins then runs every stage: build, test, security scan, registry, (Terraform plan),
  **approval gate**, deploy. The page shows each stage live.
- At the approval gate the page shows **Open approval page in Jenkins**. A person logs in to
  Jenkins (approver or admin) and clicks *Approve and deploy*. The dashboard cannot approve
  and never deploys by itself (no direct or one-click deploy).
- When the build succeeds the page shows the app URL, the version and where it runs.
- Only one run at a time: Start is blocked while a build is running or waiting for approval.

## Which mode is active

The page header and the run panel say which mode Jenkins is in, read from the running
`jenkins` container (or `demo/.jenkins-demo.env` if Docker is not reachable):

| Setting | Public path | Private path |
|---|---|---|
| Demo (`./demo/up.sh` default) `AWS_MODE=demo ONPREM_MODE=lab` | simulated EC2 at localhost:8081 | Kubernetes lab (kind + Argo CD) at localhost:8088 |
| Live both paths `AWS_MODE=real ONPREM_MODE=lab` (STEPS-both-live.md) | real AWS ap-south-1 | Kubernetes lab (kind + Argo CD) |

The **Terraform AWS stack** box says UP or DOWN (load balancer found or not). It has no
apply or destroy button: run Terraform in WSL. In real AWS mode Start is blocked for a public
run while the stack is DOWN, because the pipeline pushes to ECR before its own Terraform step.

## What it reads

Jenkins API (login from `demo/.jenkins-demo.env`: `JENKINS_ADMIN_ID` / `JENKINS_ADMIN_PASSWORD`,
only those keys and the three mode keys are read), Gitea API, `kubectl` for the Argo CD app
`hybrid-app-demo`, the apps on :8088 and :8081, and (if the AWS CLI is logged in) the load
balancer, EC2, ECR, CodeDeploy and Lambda in ap-south-1. AWS is checked once a minute.
Settings can be changed with environment variables at the top of server.py (for example
DASH_PORT=8100, JENKINS_ENV_FILE=...).

The server listens on 127.0.0.1 only, and the Start call needs a header that only this page
sends, so another web site cannot start a build.
