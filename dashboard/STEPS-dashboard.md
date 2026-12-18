# Open the presentation dashboard (Windows + WSL2 Ubuntu)

The dashboard is a separate, read-only page in `~/hybrid-cloud/dashboard/`.
It does not change Jenkins, the Jenkinsfile, Terraform or Argo CD. Do the steps in order.

---

## Step 1. Copy the dashboard into your project

Download `dashboard.zip` from the project Library to your Windows **Downloads** folder.
In WSL Ubuntu (replace `<YOU>` with your Windows user name):

```bash
unzip -o /mnt/c/Users/<YOU>/Downloads/dashboard.zip -d ~
chmod +x ~/hybrid-cloud/dashboard/start.sh
```

✅ **Check:**
```bash
ls ~/hybrid-cloud/dashboard
```
You see `README.md  index.html  server.py  start.sh`.

---

## Step 2. Make sure the laptop stack is running

```bash
cd ~/hybrid-cloud && ./demo/up.sh
```
(Skip if it is already running today. Note: `up.sh` resets `demo/.jenkins-demo.env` to demo values; redo Phase 2 of STEPS-both-live.md afterwards if you want real AWS.)

✅ **Check:**
```bash
docker ps --format '{{.Names}}' | sort
```
You see `gitea`, `hybrid-demo-control-plane`, two `hybrid-demo-worker*`, `jenkins` and `kind-registry`.

---

## Step 3. Start the dashboard

```bash
~/hybrid-cloud/dashboard/start.sh
```
Leave this terminal open during the presentation (Ctrl+C stops it).

✅ **Check:** the terminal prints
```
Argo CD login: admin / <password>
Dashboard: http://localhost:8099   (Ctrl+C to stop)
```

---

## Step 4. Open it in the Windows browser

Open **http://localhost:8099** in Chrome or Edge on Windows.

✅ **Check:**
- Green lights on **Jenkins**, **Gitea**, **Private app** and **GitOps sync** (Synced / Healthy).
- The **Release flow** row shows the stages of your last Jenkins build in green.

Argo CD uses a self-signed certificate: click the **Argo CD** tile once, choose
*Advanced, Continue to localhost*, and log in with the password from Step 3.

---

## Step 5 (optional). Show AWS lights

The AWS tiles go green only while the real AWS stack exists (after `terraform apply`
and a public run). In a second WSL terminal:

```bash
aws sts get-caller-identity --query Account --output text
```

✅ **Check:** it prints your 12-digit account number. Within one minute the AWS tiles
show the load balancer, EC2 count, latest ECR tag, CodeDeploy status and Lambda.
Grey tiles mean "switched off", which is correct after `terraform destroy`.

---

## During the presentation

Start a run in Jenkins (Build with Parameters, choose public or private). On the dashboard,
each stage lights up as it finishes, the **Approval gate** pulses yellow while it waits,
and the app tile shows the new version and target after the deploy.
