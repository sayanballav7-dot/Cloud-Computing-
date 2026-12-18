#!/usr/bin/env python3
"""Presentation dashboard for the hybrid cloud project.

A status page that reads Jenkins, Gitea, Argo CD (via kubectl), the two app
URLs and, if the AWS CLI is set up, AWS.

It has ONE action: "Run pipeline" starts the Jenkins job hybrid-cloud-deploy
(Build with Parameters: DEPLOY_TYPE + ENVIRONMENT) through the Jenkins API.
Everything after that happens inside Jenkins: build, test, security scan,
registry, approval gate, deploy. The dashboard never approves the gate and
never deploys by itself; it only shows a link to the Jenkins approval page.

Jenkins login and the AWS/on-prem modes are read from demo/.jenkins-demo.env
(the file Jenkins was started with) and from the running jenkins container.
Run:  ./dashboard/start.sh     then open http://localhost:8099
Python standard library only.
"""
import base64
from http.cookiejar import CookieJar
import json
import os
import re
import shutil
import subprocess
import threading
import time
import urllib.error
import urllib.parse
import urllib.request
from concurrent.futures import ThreadPoolExecutor
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer

HERE = os.path.dirname(os.path.abspath(__file__))
PORT = int(os.environ.get("DASH_PORT", "8099"))
HOST = os.environ.get("DASH_HOST", "127.0.0.1")

JENKINS = os.environ.get("JENKINS_URL", "http://localhost:8080").rstrip("/")
JENKINS_ENV_FILE = os.environ.get(
    "JENKINS_ENV_FILE", os.path.join(os.path.dirname(HERE), "demo", ".jenkins-demo.env"))
JENKINS_CONTAINER = os.environ.get("JENKINS_CONTAINER", "jenkins")


def read_env_file(path, keys):
    """Read only the named keys from a KEY=VALUE file (never the AWS keys)."""
    out = {}
    try:
        with open(path) as f:
            for line in f:
                line = line.strip()
                if not line or line.startswith("#") or "=" not in line:
                    continue
                k, v = line.split("=", 1)
                if k.strip() in keys:
                    out[k.strip()] = v.strip().strip('"').strip("'")
    except OSError:
        pass
    return out


_ENVF = read_env_file(JENKINS_ENV_FILE, {"JENKINS_ADMIN_ID", "JENKINS_ADMIN_PASSWORD"})
JENKINS_USER = os.environ.get("JENKINS_USER") or _ENVF.get("JENKINS_ADMIN_ID", "admin")
JENKINS_PASS = os.environ.get("JENKINS_PASS") or _ENVF.get("JENKINS_ADMIN_PASSWORD", "admin123")
JOB = os.environ.get("JENKINS_JOB", "hybrid-cloud-deploy")
SEC_JOB = os.environ.get("JENKINS_SEC_JOB", "hybrid-cloud-security-rules")
GITEA = os.environ.get("GITEA_URL", "http://localhost:3000").rstrip("/")
APP_PRIVATE = os.environ.get("APP_PRIVATE_URL", "http://localhost:8088")
APP_PUBLIC_SIM = os.environ.get("APP_PUBLIC_SIM_URL", "http://localhost:8081")
ARGO_APP = os.environ.get("ARGO_APP", "hybrid-app-demo")
KCTX = os.environ.get("KUBE_CONTEXT", "kind-hybrid-demo")
REGION = os.environ.get("AWS_REGION", "ap-south-1")
PREFIX = os.environ.get("AWS_PREFIX", "hybrid")
ENV = os.environ.get("AWS_ENV", "dev")

_cache = {}
_lock = threading.Lock()


def cached(key, ttl, fn):
    now = time.time()
    with _lock:
        hit = _cache.get(key)
        if hit and now - hit[0] < ttl:
            return hit[1]
    val = fn()
    with _lock:
        _cache[key] = (time.time(), val)
    return val


def http(url, auth=None, timeout=3):
    req = urllib.request.Request(url)
    if auth:
        tok = base64.b64encode(f"{auth[0]}:{auth[1]}".encode()).decode()
        req.add_header("Authorization", "Basic " + tok)
    with urllib.request.urlopen(req, timeout=timeout) as r:
        return r.status, r.read().decode("utf-8", "replace")


def run(cmd, timeout=12):
    p = subprocess.run(cmd, capture_output=True, text=True, timeout=timeout)
    if p.returncode != 0:
        raise RuntimeError((p.stderr or p.stdout).strip().splitlines()[-1:] or ["failed"])
    return p.stdout.strip()


def safe(fn):
    try:
        return fn()
    except Exception as e:  # every check reports, never crashes the page
        msg = str(e)
        if isinstance(e, urllib.error.URLError) and not isinstance(e, urllib.error.HTTPError):
            msg = "not reachable"
        return {"state": "down", "detail": msg[:160]}


# ---------- checks ----------
def jenkins_job(job):
    auth = (JENKINS_USER, JENKINS_PASS)
    _, body = http(f"{JENKINS}/job/{job}/api/json?tree=lastBuild[number,displayName,result,building,timestamp,duration,url]", auth)
    lb = (json.loads(body) or {}).get("lastBuild")
    if not lb:
        return {"state": "up", "detail": "no builds yet"}
    out = {
        "state": "up",
        "number": lb["number"],
        "name": lb.get("displayName"),
        "result": "RUNNING" if lb.get("building") else (lb.get("result") or "UNKNOWN"),
        "started": lb.get("timestamp"),
        "url": lb.get("url"),
        "stages": [],
    }
    try:
        _, wf = http(f"{JENKINS}/job/{job}/{lb['number']}/wfapi/describe", auth)
        out["stages"] = [{"name": s["name"], "status": s["status"]} for s in json.loads(wf).get("stages", [])]
        _, pend = http(f"{JENKINS}/job/{job}/{lb['number']}/wfapi/pendingInputActions", auth)
        out["waiting_approval"] = bool(json.loads(pend))
    except Exception:
        pass
    return out


def jenkins():
    http(f"{JENKINS}/login")
    return {"state": "up", "deploy": safe(lambda: jenkins_job(JOB)), "security": safe(lambda: jenkins_job(SEC_JOB))}


def gitea():
    http(f"{GITEA}/api/healthz")
    out = {"state": "up"}
    try:
        _, body = http(f"{GITEA}/api/v1/repos/demo/hybrid-cloud/pulls?state=open&limit=5")
        out["open_prs"] = len(json.loads(body))
        _, body = http(f"{GITEA}/api/v1/repos/demo/hybrid-cloud-gitops/commits?limit=1")
        c = json.loads(body)[0]
        out["gitops_last_commit"] = c["commit"]["message"].splitlines()[0][:90]
    except Exception:
        pass
    return out


def app(url):
    _, body = http(url + "/")
    d = json.loads(body)
    return {"state": "up", "version": d.get("version"), "target": d.get("target"), "host": d.get("host")}


def argocd():
    if not shutil.which("kubectl"):
        return {"state": "unknown", "detail": "kubectl not found"}
    raw = run(["kubectl", "--context", KCTX, "-n", "argocd", "get", "application", ARGO_APP, "-o", "json"])
    st = json.loads(raw).get("status", {})
    sync = st.get("sync", {}).get("status", "?")
    health = st.get("health", {}).get("status", "?")
    images = st.get("summary", {}).get("images", [])
    nodes = run(["kubectl", "--context", KCTX, "get", "nodes", "--no-headers"]).splitlines()
    pods = run(["kubectl", "--context", KCTX, "-n", ARGO_APP, "get", "pods", "--no-headers"]).splitlines()
    ok = sync == "Synced" and health == "Healthy"
    return {
        "state": "up" if ok else "warn",
        "sync": sync, "health": health, "images": images,
        "nodes": len(nodes), "nodes_ready": sum(" Ready " in n for n in nodes),
        "pods": len(pods), "pods_running": sum(" Running " in p for p in pods),
    }


def argocd_ui():
    # port-forward made by start.sh; self-signed certificate, so only check the port is open
    import socket
    with socket.create_connection(("127.0.0.1", 8443), timeout=2):
        return {"state": "up"}


def aws():
    if not shutil.which("aws"):
        return {"state": "unknown", "detail": "AWS CLI not found"}
    base = ["aws", "--region", REGION, "--output", "json", "--cli-connect-timeout", "4"]
    ident = json.loads(run(base + ["sts", "get-caller-identity"]))
    out = {"state": "up", "account": ident.get("Account")}

    def alb():
        lbs = json.loads(run(base + ["elbv2", "describe-load-balancers"])).get("LoadBalancers", [])
        lbs = [lb for lb in lbs if lb["LoadBalancerName"].startswith(PREFIX)]
        if not lbs:
            return {"state": "off", "detail": "no load balancer (terraform destroyed?)"}
        lb = lbs[0]
        res = {"state": "up", "name": lb["LoadBalancerName"], "url": "http://" + lb["DNSName"]}
        try:
            res["app"] = app(res["url"])
        except Exception:
            res["state"] = "warn"
            res["detail"] = "load balancer up, app not answering yet"
        return res

    def ec2():
        r = json.loads(run(base + ["ec2", "describe-instances", "--filters",
                                   "Name=instance-state-name,Values=running", f"Name=tag:Name,Values={PREFIX}*"]))
        n = sum(len(x["Instances"]) for x in r.get("Reservations", []))
        return {"state": "up" if n else "off", "running": n}

    def ecr():
        r = json.loads(run(base + ["ecr", "describe-images", "--repository-name", f"{PREFIX}-app",
                                   "--query", "sort_by(imageDetails,&imagePushedAt)[-1]"]))
        if not r:
            return {"state": "warn", "detail": "repository empty"}
        return {"state": "up", "latest_tags": r.get("imageTags", []), "pushed": r.get("imagePushedAt")}

    def codedeploy():
        app_name = f"{PREFIX}-{ENV}-app"
        ids = json.loads(run(base + ["deploy", "list-deployments", "--application-name", app_name,
                                     "--deployment-group-name", f"{app_name}-dg"])).get("deployments", [])
        if not ids:
            return {"state": "warn", "detail": "no deployments yet"}
        d = json.loads(run(base + ["deploy", "get-deployment", "--deployment-id", ids[0]]))["deploymentInfo"]
        st = d.get("status")
        return {"state": "up" if st == "Succeeded" else ("warn" if st in ("InProgress", "Created", "Queued") else "down"),
                "id": ids[0], "status": st}

    def lam():
        f = json.loads(run(base + ["lambda", "get-function", "--function-name", f"{PREFIX}-{ENV}-info"]))
        return {"state": "up", "name": f["Configuration"]["FunctionName"],
                "version": f["Configuration"].get("Environment", {}).get("Variables", {}).get("APP_VERSION")}

    with ThreadPoolExecutor(5) as ex:
        futs = {k: ex.submit(safe, f) for k, f in
                {"alb": alb, "ec2": ec2, "ecr": ecr, "codedeploy": codedeploy, "lambda": lam}.items()}
        for k, f in futs.items():
            out[k] = f.result()
    return out


# ---------- modes (which path is live, which is simulated) ----------
def modes():
    """DEMO_MODE / AWS_MODE / ONPREM_MODE as the running Jenkins sees them.

    First the live jenkins container (what the pipeline really uses), then the
    env file (what it will use after the container is recreated).
    """
    keys = ("DEMO_MODE", "AWS_MODE", "ONPREM_MODE")
    file_vals = read_env_file(JENKINS_ENV_FILE, set(keys))
    live, source = None, "env file"
    if shutil.which("docker"):
        try:
            raw = run(["docker", "exec", JENKINS_CONTAINER, "sh", "-c",
                       'echo "$DEMO_MODE|$AWS_MODE|$ONPREM_MODE"'], timeout=6)
            live = dict(zip(keys, raw.split("|")))
            source = "running Jenkins"
        except Exception:
            live = None
    vals = live or file_vals

    def eff(key, demo_val, real_val):
        v = (vals.get(key) or "").strip()
        if v:
            return v
        return demo_val if (vals.get("DEMO_MODE") or "").strip() == "true" else real_val

    out = {
        "source": source,
        "demo_mode": vals.get("DEMO_MODE", ""),
        "aws_mode": eff("AWS_MODE", "demo", "real"),
        "onprem_mode": eff("ONPREM_MODE", "lab", "real"),
    }
    if live and file_vals and any((file_vals.get(k) or "") != (live.get(k) or "") for k in keys):
        out["pending_change"] = ("demo/.jenkins-demo.env differs from the running Jenkins: "
                                 "recreate the Jenkins container to use the file's values")
    out["public_live"] = out["aws_mode"] == "real"
    out["private_live"] = out["onprem_mode"] == "real"
    return out


# ---------- run the pipeline (Jenkins does all the work) ----------
_run = {"queue": None, "number": None, "target": None, "env": None, "error": None, "requested_at": None}
_run_lock = threading.Lock()


def jenkins_session():
    """Opener with Basic auth + cookie jar, and the CSRF crumb header (if Jenkins uses crumbs)."""
    jar = CookieJar()
    opener = urllib.request.build_opener(urllib.request.HTTPCookieProcessor(jar))
    tok = base64.b64encode(f"{JENKINS_USER}:{JENKINS_PASS}".encode()).decode()
    headers = {"Authorization": "Basic " + tok}
    try:
        req = urllib.request.Request(f"{JENKINS}/crumbIssuer/api/json", headers=headers)
        with opener.open(req, timeout=5) as r:
            c = json.loads(r.read().decode())
            headers[c["crumbRequestField"]] = c["crumb"]
    except urllib.error.HTTPError as e:
        if e.code != 404:  # 404 = CSRF protection off, no crumb needed
            raise
    return opener, headers


def jget(path, timeout=5):
    _, body = http(f"{JENKINS}{path}", (JENKINS_USER, JENKINS_PASS), timeout)
    return json.loads(body)


def start_run(target, environment):
    if target not in ("public", "private"):
        return 400, {"error": "target must be public or private"}
    if environment not in ("dev", "prod"):
        return 400, {"error": "environment must be dev or prod"}
    with _run_lock:
        job = jget(f"/job/{JOB}/api/json?tree=inQueue,lastBuild[number,building]")
        lb = job.get("lastBuild") or {}
        if job.get("inQueue") or lb.get("building"):
            return 409, {"error": f"Build #{lb.get('number', '?')} is still running or waiting for approval. "
                                  "Finish it in Jenkins (approve or abort) before starting a new one."}
        opener, headers = jenkins_session()
        data = urllib.parse.urlencode({"DEPLOY_TYPE": target, "ENVIRONMENT": environment}).encode()
        req = urllib.request.Request(f"{JENKINS}/job/{JOB}/buildWithParameters", data=data,
                                     headers=headers, method="POST")
        with opener.open(req, timeout=10) as r:
            loc = r.headers.get("Location", "")
        m = re.search(r"/queue/item/(\d+)/?", loc)
        _run.update(queue=m.group(1) if m else None, number=None, target=target, env=environment,
                    error=None, requested_at=int(time.time() * 1000))
        _cache.pop("run", None)
    return 201, {"ok": True, "queue": _run["queue"]}


def app_url_for(target, md, number):
    """Where the finished release can be opened."""
    if target == "public":
        if md.get("aws_mode") != "real":
            return APP_PUBLIC_SIM
        try:  # deploy-aws.sh prints "Smoke test http://<alb>"
            _, log = http(f"{JENKINS}/job/{JOB}/{number}/consoleText", (JENKINS_USER, JENKINS_PASS), 8)
            found = re.findall(r"Smoke test (https?://\S+)", log)
            if found:
                return found[-1]
        except Exception:
            pass
        alb = ((_cache.get("aws") or (0, {}))[1] or {}).get("alb") or {}
        return alb.get("url")
    if target == "private":
        return APP_PRIVATE if md.get("onprem_mode") == "lab" else None
    return None


def run_status():
    md = cached("modes", 15, lambda: safe(modes))
    out = {"modes": md}
    number = _run.get("number")
    if _run.get("queue") and not number:
        try:
            q = jget(f"/queue/item/{_run['queue']}/api/json")
            if q.get("cancelled"):
                _run["queue"] = None
                out["phase"] = "cancelled"
                return out
            ex = q.get("executable")
            if ex:
                number = _run["number"] = ex["number"]
            else:
                out["phase"] = "queued"
                out["why"] = q.get("why")
                out["target"], out["env"] = _run["target"], _run["env"]
                return out
        except urllib.error.HTTPError:
            _run["queue"] = None  # queue item expired: fall back to the last build
    if not number:
        lb = jget(f"/job/{JOB}/api/json?tree=lastBuild[number]").get("lastBuild")
        if not lb:
            out["phase"] = "none"
            return out
        number = lb["number"]
        out["from_dashboard"] = False
    else:
        out["from_dashboard"] = True

    b = jget(f"/job/{JOB}/{number}/api/json?tree=number,displayName,result,building,timestamp,duration,url")
    wf = jget(f"/job/{JOB}/{number}/wfapi/describe")
    name = b.get("displayName") or f"#{number}"
    m = re.match(r"#\d+ (public|private)/(\S+) (\S+)", name)
    target = m.group(1) if m else (_run["target"] if out["from_dashboard"] else None)
    out.update(
        number=number, name=name, url=b.get("url"), started=b.get("timestamp"),
        building=b.get("building"), result=b.get("result"),
        target=target, env=m.group(2) if m else None, tag=m.group(3) if m else None,
        stages=[{"name": s["name"], "status": s["status"], "ms": s.get("durationMillis", 0)}
                for s in wf.get("stages", [])],
    )
    try:
        pend = jget(f"/job/{JOB}/{number}/wfapi/pendingInputActions")
    except Exception:
        pend = []
    if pend:
        out["phase"] = "approval"
        out["approval"] = {"message": pend[0].get("message"),
                           "url": f"{JENKINS}/job/{JOB}/{number}/input/"}
    elif b.get("building"):
        out["phase"] = "running"
    else:
        out["phase"] = "finished"
        if b.get("result") == "SUCCESS":
            url = app_url_for(target, md, number)
            res = {"url": url}
            if url:
                try:
                    res.update(app(url))
                except Exception:
                    res["state"] = "down"
            out["release"] = res
    return out


def status():
    checks = {
        "jenkins": jenkins, "gitea": gitea, "argocd": argocd, "argocd_ui": argocd_ui,
        "app_private": lambda: app(APP_PRIVATE), "app_public_sim": lambda: app(APP_PUBLIC_SIM),
    }
    with ThreadPoolExecutor(8) as ex:
        futs = {k: ex.submit(safe, f) for k, f in checks.items()}
        aws_f = ex.submit(lambda: cached("aws", 60, lambda: safe(aws)))
        out = {k: f.result() for k, f in futs.items()}
        out["aws"] = aws_f.result()
    out["region"] = REGION
    out["checked_at"] = int(time.time() * 1000)
    return out


class Handler(SimpleHTTPRequestHandler):
    def __init__(self, *a, **kw):
        super().__init__(*a, directory=HERE, **kw)

    def send_json(self, code, obj):
        body = json.dumps(obj).encode()
        self.send_response(code)
        self.send_header("Content-Type", "application/json")
        self.send_header("Cache-Control", "no-store")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def local_host_ok(self):
        host = (self.headers.get("Host") or "").split(":")[0]
        return host in ("localhost", "127.0.0.1", "[::1]")

    def do_GET(self):
        if self.path.startswith("/api/status"):
            self.send_json(200, cached("status", 4, status))
            return
        if self.path.startswith("/api/run"):
            res = safe(lambda: cached("run", 2, run_status))
            self.send_json(200, res)
            return
        if self.path.endswith(".py") or self.path.endswith(".sh"):
            self.send_error(404)
            return
        super().do_GET()

    def do_POST(self):
        # Only this page may start a run: same-host request with a custom header
        # (a different web site cannot send it without a CORS preflight we never allow).
        if self.path != "/api/run" or not self.local_host_ok() or self.headers.get("X-Dashboard") != "run":
            self.send_error(403)
            return
        try:
            n = min(int(self.headers.get("Content-Length") or 0), 4096)
            req = json.loads(self.rfile.read(n) or b"{}")
            code, res = start_run(str(req.get("target", "")), str(req.get("environment", "dev")))
        except urllib.error.HTTPError as e:
            code, res = 502, {"error": f"Jenkins answered {e.code} {e.reason}. Check the Jenkins login in demo/.jenkins-demo.env."}
        except urllib.error.URLError:
            code, res = 502, {"error": "Jenkins is not reachable on " + JENKINS}
        except Exception as e:
            code, res = 500, {"error": str(e)[:200]}
        self.send_json(code, res)

    def log_message(self, *a):
        pass


if __name__ == "__main__":
    print(f"Jenkins: {JENKINS} as {JENKINS_USER} (login read from {JENKINS_ENV_FILE if _ENVF else 'defaults'})")
    print(f"Dashboard: http://localhost:{PORT}   (Ctrl+C to stop)")
    ThreadingHTTPServer((HOST, PORT), Handler).serve_forever()
