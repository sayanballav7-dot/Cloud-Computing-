#!/usr/bin/env python3
"""Validate security/rules.yaml. Exit 1 on any problem.

Run locally:  python3 scripts/validate_rules.py security/rules.yaml
The PR pipeline runs the same command, so a bad rule can never be merged.
"""
import ipaddress
import re
import sys

import yaml

SECTIONS = ("public", "aws_private", "onprem", "kubernetes")
NAME_RE = re.compile(r"^[a-z0-9][a-z0-9-]{0,40}$")
OPEN_WORLD_PORTS = {80, 443}


def ports(rule):
    if "port" in rule:
        return rule["port"], rule["port"]
    return rule.get("from_port"), rule.get("to_port")


def check(doc):
    errors = []
    if doc.get("version") != 1:
        errors.append("version must be 1")
    nets = doc.get("networks", {})
    try:
        aws = ipaddress.ip_network(nets["aws_vpc"])
        onp = ipaddress.ip_network(nets["onprem"])
        if aws.overlaps(onp):
            errors.append(f"networks.aws_vpc {aws} overlaps networks.onprem {onp}")
    except (KeyError, ValueError) as e:
        errors.append(f"networks block invalid: {e}")

    for section in SECTIONS:
        rules = doc.get(section)
        if not isinstance(rules, list):
            errors.append(f"section '{section}' must be a list")
            continue
        seen = set()
        for i, r in enumerate(rules):
            where = f"{section}[{i}] ({r.get('name', '?')})"
            name = str(r.get("name", ""))
            if not NAME_RE.match(name):
                errors.append(f"{where}: name must be lowercase letters, digits, dashes")
            if name in seen:
                errors.append(f"{where}: duplicate name")
            seen.add(name)
            if r.get("protocol") not in ("tcp", "udp"):
                errors.append(f"{where}: protocol must be tcp or udp")
            lo, hi = ports(r)
            if not (isinstance(lo, int) and isinstance(hi, int) and 1 <= lo <= hi <= 65535):
                errors.append(f"{where}: give port, or from_port <= to_port, within 1-65535")
            if section == "kubernetes":
                if bool(r.get("source")) == bool(r.get("from_namespace")):
                    errors.append(f"{where}: give exactly one of source or from_namespace")
            elif not r.get("source"):
                errors.append(f"{where}: source CIDR is required")
            src = r.get("source")
            if src:
                try:
                    net = ipaddress.ip_network(str(src), strict=True)
                except ValueError as e:
                    errors.append(f"{where}: bad source CIDR: {e}")
                    continue
                if net.prefixlen == 0:
                    if section != "public":
                        errors.append(f"{where}: 0.0.0.0/0 is only allowed in 'public'")
                    elif not (lo == hi and lo in OPEN_WORLD_PORTS):
                        errors.append(f"{where}: 0.0.0.0/0 only allowed for port 80 or 443")
    return errors


def main():
    path = sys.argv[1] if len(sys.argv) > 1 else "security/rules.yaml"
    with open(path, encoding="utf-8") as f:
        doc = yaml.safe_load(f)
    errors = check(doc)
    if errors:
        print(f"FAIL: {path} has {len(errors)} problem(s):")
        for e in errors:
            print("  -", e)
        sys.exit(1)
    counts = ", ".join(f"{s}={len(doc[s])}" for s in SECTIONS)
    print(f"OK: {path} is valid ({counts})")


if __name__ == "__main__":
    main()
