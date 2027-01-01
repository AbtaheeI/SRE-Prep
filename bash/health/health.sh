#!/bin/bash

set -euo pipefail

load_average="$(uptime | awk -F 'load average: ' '{print $2}' | cut -d ',' -f 1)"
cores=$(nproc)
echo "Load: $load_average ($cores cores)"

if awk "BEGIN {exit !($load_average > $cores)}"; then
	echo "CPU: HIGH"
else
	echo "CPU: OK"
fi

memory_available="$(free -h | awk '/Mem/ {print $7}')"
echo "Memory available: $memory_available"

swap="$(free -h | awk '/Swap/ {print$3}')"
echo "Swap used: $swap"

echo "Top 5 processes by CPU:"
cpu="$(ps aux | sort -nrk3 | head -n 5)"
echo "$cpu"
