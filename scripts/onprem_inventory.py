#!/usr/bin/env python3
"""Turn infra/onprem/hypervisors.yaml into an Ansible inventory.

  python3 scripts/onprem_inventory.py infra/onprem/hypervisors.yaml > ansible/inventory/hosts.yml
  python3 scripts/onprem_inventory.py --check infra/onprem/hypervisors.yaml   # only validate

Checks: VM hosts exist, IPs unique, roles valid, and (with 2+ hypervisors)
control-plane VMs are spread across different hypervisors.
"""
import ipaddress
import sys
from collections import Counter

import yaml

TYPES = {"vmware", "proxmox", "hyperv", "kvm"}
ROLES = {"server", "agent", "tools"}


def check(cfg):
    errs, warns = [], []
    hosts = {h["name"]: h for h in cfg.get("hosts", [])}
    if not hosts:
        errs.append("no hosts defined")
    for h in hosts.values():
        if h.get("type") not in TYPES:
            errs.append(f"host {h['name']}: type must be one of {sorted(TYPES)}")
    vms = cfg.get("vms", [])
    for v in vms:
        if v.get("host") not in hosts:
            errs.append(f"vm {v.get('name')}: host '{v.get('host')}' is not in hosts")
        if v.get("role") not in ROLES:
            errs.append(f"vm {v.get('name')}: role must be one of {sorted(ROLES)}")
        try:
            ipaddress.ip_address(v.get("ip", ""))
        except ValueError:
            errs.append(f"vm {v.get('name')}: bad ip {v.get('ip')}")
    for ip, n in Counter(v.get("ip") for v in vms).items():
        if n > 1:
            errs.append(f"ip {ip} used {n} times")
    for name, n in Counter(v.get("name") for v in vms).items():
        if n > 1:
            errs.append(f"vm name {name} used {n} times")
    servers = [v for v in vms if v.get("role") == "server"]
    if not servers:
        errs.append("need at least one VM with role: server")
    if len(servers) % 2 == 0 and servers:
        errs.append("use an odd number of server (control-plane) VMs: 1 or 3")
    if len(hosts) > 1:
        per_host = Counter(v["host"] for v in servers)
        if len(per_host) < min(len(hosts), len(servers)):
            errs.append(f"control-plane VMs not spread across hypervisors: {dict(per_host)}")
    elif len(servers) > 1:
        warns.append("all control-plane VMs on one hypervisor: no protection from a host failure")
    if not any(v.get("role") == "tools" for v in vms):
        warns.append("no 'tools' VM: Jenkins and the VPN endpoint need one")
    return errs, warns


def inventory(cfg):
    user = cfg["defaults"]["admin_user"]
    groups = {"rke2_servers": {}, "rke2_agents": {}, "tools": {}}
    key = {"server": "rke2_servers", "agent": "rke2_agents", "tools": "tools"}
    for v in cfg["vms"]:
        groups[key[v["role"]]][v["name"]] = {"ansible_host": v["ip"], "hypervisor": v["host"]}
    return {
        "all": {
            "vars": {"ansible_user": user, "ansible_python_interpreter": "/usr/bin/python3"},
            "children": {
                "k8s": {"children": {"rke2_servers": {"hosts": groups["rke2_servers"]},
                                     "rke2_agents": {"hosts": groups["rke2_agents"]}}},
                "tools": {"hosts": groups["tools"]},
            },
        }
    }


class IndentDumper(yaml.SafeDumper):
    def increase_indent(self, flow=False, indentless=False):
        return super().increase_indent(flow, False)


def main():
    args = [a for a in sys.argv[1:] if a != "--check"]
    path = args[0] if args else "infra/onprem/hypervisors.yaml"
    cfg = yaml.safe_load(open(path, encoding="utf-8"))
    errs, warns = check(cfg)
    for w in warns:
        print(f"WARNING: {w}", file=sys.stderr)
    if errs:
        for e in errs:
            print(f"ERROR: {e}", file=sys.stderr)
        sys.exit(1)
    if "--check" in sys.argv:
        print(f"OK: {path} ({len(cfg['hosts'])} host(s), {len(cfg['vms'])} VM(s))", file=sys.stderr)
        return
    print("# GENERATED from infra/onprem/hypervisors.yaml by scripts/onprem_inventory.py")
    print(yaml.dump(inventory(cfg), Dumper=IndentDumper, sort_keys=False), end="")


if __name__ == "__main__":
    main()
