#!/usr/bin/env bash

# Copyright (c) 2026 fortiss GmbH
# 
# Licensed under the Apache License, Version 2.0 (the "License");
# you may not use this file except in compliance with the License.
# You may obtain a copy of the License at
# 
#     http://www.apache.org/licenses/LICENSE-2.0
# 
# Unless required by applicable law or agreed to in writing, software
# distributed under the License is distributed on an "AS IS" BASIS,
# WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
# See the License for the specific language governing permissions and
# limitations under the License.
# 
# SPDX-License-Identifier: Apache-2.0
# 
# Contributors:
#     Rute C. Sofia

# Apply or remove WiFi impairment profiles on the AP's veth ports.
# Run this after deploying the topology.
#
# Usage:
#   ./wifi-profile.sh apply  <profile>   # apply to all Pi ports
#   ./wifi-profile.sh remove             # clear all impairments
#   ./wifi-profile.sh status             # show what is active

set -euo pipefail

AP="clab-iiot-ndt-wifi-ap"
PORTS=(eth1 eth2 eth3 eth4 eth5)

# Profile definitions: delay  jitter  loss   bandwidth
declare -A DELAY JITTER LOSS BW
DELAY[open]="2ms";      JITTER[open]="0.5ms";   LOSS[open]="0.05"; BW[open]="150mbit"
DELAY[typical]="8ms";   JITTER[typical]="2ms";   LOSS[typical]="0.5"; BW[typical]="54mbit"
DELAY[congested]="20ms"; JITTER[congested]="6ms"; LOSS[congested]="3"; BW[congested]="10mbit"
DELAY[real_lab]="12.25ms"; JITTER[real_lab]="0.33ms"; LOSS[real_lab]="0.03"; BW[real_lab]="35.79mbit"
DELAY[my_way]="16.7ms"; JITTER[my_way]="2.18"; LOSS[my_way]="0.230"; BW[my_way]="7.13mbit";

apply() {
    local profile=${1:?profile required}
    [[ -v DELAY[$profile] ]] || { echo "Unknown profile. Choose: ${!DELAY[*]}"; exit 1; }
    echo "Applying profile '$profile' to ${PORTS[*]}..."
    for port in "${PORTS[@]}"; do
        docker exec "$AP" tc qdisc del dev "$port" root 2>/dev/null || true
        docker exec "$AP" tc qdisc add dev "$port" root handle 1: tbf \
            rate "${BW[$profile]}" burst 32kbit latency 100ms
        docker exec "$AP" tc qdisc add dev "$port" parent 1:1 handle 10: netem \
            delay "${DELAY[$profile]}" "${JITTER[$profile]}" \
            loss "${LOSS[$profile]}%"
        echo "  $port: delay=${DELAY[$profile]} jitter=${JITTER[$profile]} loss=${LOSS[$profile]}% bw=${BW[$profile]}"
    done
    echo "Done."
}

remove() {
    echo "Removing all impairments..."
    for port in "${PORTS[@]}"; do
        docker exec "$AP" tc qdisc del dev "$port" root 2>/dev/null \
            && echo "  cleared $port" || echo "  $port — nothing to remove"
    done
}

status() {
    echo "Active qdiscs on AP:"
    for port in "${PORTS[@]}"; do
        echo "── $port"
        docker exec "$AP" tc qdisc show dev "$port"
    done
}

case "${1:-help}" in
    apply)  apply  "${2:-typical}" ;;
    remove) remove ;;
    status) status ;;
    *)
        echo "Usage: $0 apply <profile> | remove | status"
        echo "Profiles: ${!DELAY[*]}"
        ;;
esac
