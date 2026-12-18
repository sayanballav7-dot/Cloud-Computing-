# Add the Run pipeline buttons to the dashboard (Windows + WSL2 Ubuntu)

This replaces the dashboard files in `~/hybrid-cloud/dashboard/` (index.html, server.py,
start.sh, README.md). Jenkins, the Jenkinsfile, Terraform and Argo CD are not changed.
Do the steps in order, one at a time.

---

## Step 1. Stop the running dashboard

Go to the WSL terminal where the dashboard is running (it shows `Dashboard: http://localhost:8099`)
and press **Ctrl+C**.

✅ **Check:**
```bash
curl -s -o /dev/null -w "%{http_code}\n" http://localhost:8099/ || true
```
It prints `000` (nothing answers on 8099 any more).

---

## Step 2. Back up the old dashboard

```bash
mkdir -p ~/keep && cp -r ~/hybrid-cloud/dashboard ~/keep/dashboard-before-run-$(date +%H%M)
```

✅ **Check:**
```bash
ls -d ~/keep/dashboard-before-run-*
```
You see one folder name.

---

## Step 3. Copy in the new dashboard

Download the new `dashboard.zip` from the project Library to your Windows **Downloads** folder.
Then in WSL (replace `<YOU>` with your Windows user name):

```bash
unzip -o /mnt/c/Users/<YOU>/Downloads/dashboard.zip -d ~
chmod +x ~/hybrid-cloud/dashboard/start.sh
```

✅ **Check:**
```bash
grep -c "buildWithParameters" ~/hybrid-cloud/dashboard/server.py
```
It prints `1` or more. (If it prints `0`, Windows kept the old download: delete
`dashboard.zip` from Downloads and download it again.)

---

## Step 4. Check the stack is up and Jenkins accepts the login

```bash
docker ps --format '{{.Names}}' | sort
grep -E '^(JENKINS_ADMIN_ID|DEMO_MODE|AWS_MODE|ONPREM_MODE)=' ~/hybrid-cloud/demo/.jenkins-demo.env
```

✅ **Check:**
- The first command lists `gitea`, `hybrid-demo-control-plane`, `jenkins`, `kind-registry` and
  the workers. If not, run `cd ~/hybrid-cloud && ./demo/up.sh` first.
- The second command shows `JENKINS_ADMIN_ID=admin` and the three mode lines.
  `AWS_MODE=demo` = public path is simulated. `AWS_MODE=real` = real AWS.

---

## Step 5. Start the new dashboard

```bash
~/hybrid-cloud/dashboard/start.sh
```
Leave this terminal open.

✅ **Check:** the terminal prints
```
Jenkins: http://localhost:8080 as admin (login read from /home/sayan/hybrid-cloud/demo/.jenkins-demo.env)
Dashboard: http://localhost:8099   (Ctrl+C to stop)
```

---

## Step 6. Open it and read the mode

Open **http://localhost:8099** in Chrome or Edge on Windows and press **Ctrl+F5** once
(so the browser loads the new page, not the cached one).

✅ **Check:**
- A new **Run pipeline** panel is at the top.
- Top right says **DEMO MODE: public path simulated on this laptop** (today's demo settings)
  or **LIVE MODE: real AWS + Kubernetes lab** (after Phase 2 of STEPS-both-live.md).
- *Private path* shows **LAB**, *Public path* shows **SIMULATED** or **LIVE**.
- *Terraform AWS stack* shows **UP** or **DOWN** (or **?** if the AWS CLI is not logged in).

---

## Step 7. Test run: private

1. Click **PRIVATE (Kubernetes)**, leave Environment **dev**, click **Start**.
2. Watch the stage boxes turn green one by one (about 2 to 4 minutes).
3. When the yellow box **Waiting for approval** appears, click **Open approval page in Jenkins**.
   Log in to Jenkins if asked (`approver` / `approve123`, or `admin`), then click
   **Approve and deploy**.

✅ **Check:** back on the dashboard the green box says **Released. Version `<build>-<commit>` ✓ matches this build,
running on onprem-kubernetes** and **Open the app** opens http://localhost:8088.

---

## Step 8. Test run: public

Only if the public path says **SIMULATED**, or it says **LIVE** and Terraform says **UP**
(in live mode run `terraform apply` in `~/hybrid-cloud/infra/aws` first; the page blocks
Start until the stack is up).

1. Click **PUBLIC (AWS)**, Environment **dev**, **Start**.
2. Approve in Jenkins when the yellow box appears, as in Step 7.

✅ **Check:** the green box shows the version and the app URL: `http://localhost:8081`
(simulated) or the `http://hybrid-...elb.amazonaws.com` load balancer (live).

---

## If something goes wrong

| What you see | What to do |
|---|---|
| Red box "Jenkins answered 401" | The login in `demo/.jenkins-demo.env` does not match Jenkins. Run `./demo/up.sh` again or fix `JENKINS_ADMIN_PASSWORD`, then restart the dashboard (Ctrl+C, Step 5). |
| "Build #N is still running or waiting for approval" | Approve or abort that build in Jenkins first. Only one run at a time. |
| Mode line says "env file differs from the running Jenkins" | You edited `.jenkins-demo.env` but did not recreate the Jenkins container (Phase 2 of STEPS-both-live.md). |
| Page looks old | Ctrl+F5 in the browser. |

To go back to the old dashboard: Ctrl+C, then
`rm -rf ~/hybrid-cloud/dashboard && cp -r ~/keep/dashboard-before-run-* ~/hybrid-cloud/dashboard` and run `start.sh`.

## During the presentation

1. Say: "One pipeline, and on every run it asks: public or private." Click PUBLIC or PRIVATE, press Start.
2. Point at the stages lighting up: build, test, security scan, registry.
3. At the yellow approval box: "Nothing deploys until a person approves in Jenkins." Open the Jenkins page and approve.
4. Show the green box: version and app URL, then click **Open the app**.
