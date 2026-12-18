#!/usr/bin/env python3
"""Generate the Kubernetes NetworkPolicy for the app from security/rules.yaml.

Usage: python3 scripts/rules_to_networkpolicy.py security/rules.yaml > gitops/apps/hybrid-app/base/networkpolicy.yaml
The security pipeline runs this and commits the result to the GitOps repo;
Argo CD then applies it. Do not edit the generated file by hand.
"""
import sys

import yaml

NAMESPACE = "hybrid-app"
APP_LABEL = "hybrid-app"


def build(doc):
    ingress = []
    for r in doc["kubernetes"]:
        lo = r.get("port", r.get("from_port"))
        hi = r.get("port", r.get("to_port"))
        port = {"protocol": r["protocol"].upper(), "port": lo}
        if hi != lo:
            port["endPort"] = hi
        if r.get("from_namespace"):
            peer = {"namespaceSelector": {"matchLabels": {"kubernetes.io/metadata.name": r["from_namespace"]}}}
        else:
            peer = {"ipBlock": {"cidr": r["source"]}}
        ingress.append({"from": [peer], "ports": [port]})
    default_deny = {
        "apiVersion": "networking.k8s.io/v1",
        "kind": "NetworkPolicy",
        "metadata": {"name": "default-deny-ingress", "namespace": NAMESPACE},
        "spec": {"podSelector": {}, "policyTypes": ["Ingress"]},
    }
    allow = {
        "apiVersion": "networking.k8s.io/v1",
        "kind": "NetworkPolicy",
        "metadata": {
            "name": "allow-from-rules-yaml",
            "namespace": NAMESPACE,
            "annotations": {"hybrid-cloud/generated-from": "security/rules.yaml"},
        },
        "spec": {
            "podSelector": {"matchLabels": {"app": APP_LABEL}},
            "policyTypes": ["Ingress"],
            "ingress": ingress,
        },
    }
    return [default_deny, allow]


class IndentDumper(yaml.SafeDumper):
    """Indent list items under their key (passes yamllint's default style)."""

    def increase_indent(self, flow=False, indentless=False):
        return super().increase_indent(flow, False)


def main():
    path = sys.argv[1] if len(sys.argv) > 1 else "security/rules.yaml"
    with open(path, encoding="utf-8") as f:
        doc = yaml.safe_load(f)
    print("# GENERATED from security/rules.yaml by scripts/rules_to_networkpolicy.py - do not edit")
    print(yaml.dump_all(build(doc), Dumper=IndentDumper, sort_keys=False), end="")


if __name__ == "__main__":
    main()
