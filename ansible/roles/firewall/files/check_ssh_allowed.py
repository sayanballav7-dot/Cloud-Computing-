#!/usr/bin/env python3
"""Exit 1 if the admin IP (argv[1]) is not inside any SSH source CIDR (argv[2], comma list)."""
import ipaddress
import sys

ip = ipaddress.ip_address(sys.argv[1])
cidrs = [c for c in sys.argv[2].split(",") if c]
if any(ip in ipaddress.ip_network(c, strict=False) for c in cidrs):
    print(f"OK: {ip} is allowed SSH by rules.yaml")
    sys.exit(0)
print(f"STOP: your address {ip} is not in any port-22 rule {cidrs}. "
      "Applying would lock you out. Fix security/rules.yaml (onprem section) first.")
sys.exit(1)
