#!/bin/bash
# Stop the running container (ignore if none is running).
docker rm -f hybrid-app 2>/dev/null || true
