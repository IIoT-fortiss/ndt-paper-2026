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
#     Rute C. Sofia - initial implementation
#     Josevany do Amaral

# wifi-profile-hybrid.sh
# Hybrid bimodal orchestrator for NDT Wi-Fi emulation
# Uses tc qdisc change (atomic kernel op) — preserves in-flight packets
set -euo pipefail

AP="clab-iiot-ndt-wifi-ap"
PORTS=(eth1 eth2 eth3 eth4 eth5)

# ── Perfis base (inicialização com tbf + netem) ──────────────────────────
apply_base() {
    local port=$1
    local bw=$2 burst=$3 delay=$4 loss=$5

    # Limpa tudo
    sudo ip netns exec "$AP" tc qdisc del dev "$port" root 2>/dev/null || true

    # TBF root (rate limiting)
    sudo ip netns exec "$AP" tc qdisc add dev "$port" root handle 1: tbf \
        rate "$bw" burst "$burst" latency 400ms

    # Netem child (impairment)
    sudo ip netns exec "$AP" tc qdisc add dev "$port" parent 1:1 handle 10: netem \
        delay $delay distribution paretonormal \
        loss $loss \
        limit 500
}

# ── Mudança atómica de perfil (sem flush de fila) ────────────────────────
change_loss() {
    local port=$1
    local delay=$2
    local loss=$3

    # tc qdisc change: operação atómica -- não quebra sessões TCP activas
    sudo ip netns exec "$AP" tc qdisc change dev "$port" parent 1:1 handle 10: netem \
        delay $delay distribution paretonormal \
        loss $loss \
        limit 500
}

# ── Modo bimodal: alterna STEADY <-> DEGRADED ────────────────────────────
bimodal() {
    local steady_duration=${1:-80}    # ACTUALIZADO: 80s
    local degraded_duration=${2:-20}  # ACTUALIZADO: 20s
    local cycles=${3:-0}

    local DELAY_STEADY="11.4ms 1.54ms"
    local BW_STEADY="54mbit"
    local BURST_STEADY="4mbit"                        # ACTUALIZADO: 4mbit
    local LOSS_STEADY="gemodel 0.1% 90% 60% 0.01%"   # ACTUALIZADO

    local DELAY_DEGRADED="11.4ms 1.54ms"
    local LOSS_DEGRADED="gemodel 12% 15% 95% 3%"     # ACTUALIZADO

    echo "=== Bimodal NDT Orchestrator ==="
    echo "STEADY:   ${steady_duration}s | loss ≈ 0.076%"
    echo "DEGRADED: ${degraded_duration}s | loss ≈ 43.87%"
    local expected
    expected=$(echo "scale=2; (${steady_duration} * 0.076 + ${degraded_duration} * 43.87) / (${steady_duration} + ${degraded_duration})" | bc)
    echo "Expected global loss: ${expected}%"
    echo ""

    echo "[INIT] Applying base profile..."
    for port in "${PORTS[@]}"; do
        apply_base "$port" "$BW_STEADY" "$BURST_STEADY" \
                   "$DELAY_STEADY" "$LOSS_STEADY"
    done

    local cycle=0
    while [[ $cycles -eq 0 || $cycle -lt $cycles ]]; do
        cycle=$((cycle + 1))
        local ts
        ts=$(date '+%H:%M:%S')

        echo "[$ts] Cycle $cycle → STEADY (${steady_duration}s)"
        for port in "${PORTS[@]}"; do
            change_loss "$port" "$DELAY_STEADY" "$LOSS_STEADY"
        done
        sleep "$steady_duration"

        ts=$(date '+%H:%M:%S')
        echo "[$ts] Cycle $cycle → DEGRADED (${degraded_duration}s)"
        for port in "${PORTS[@]}"; do
            change_loss "$port" "$DELAY_DEGRADED" "$LOSS_DEGRADED"
        done
        sleep "$degraded_duration"
    done

    echo "[DONE] Returning to STEADY"
    for port in "${PORTS[@]}"; do
        change_loss "$port" "$DELAY_STEADY" "$LOSS_STEADY"
    done
}

# ── Wrapper para correr em background ────────────────────────────────────
BIMODAL_LOGFILE="${BIMODAL_LOGFILE:-/tmp/bimodal-ndt.log}"
BIMODAL_PIDFILE="${BIMODAL_PIDFILE:-/tmp/bimodal-ndt.pid}"

start_bimodal() {
    local steady=${1:-90}
    local degraded=${2:-10}
    local logfile="$BIMODAL_LOGFILE"
    local pidfile="$BIMODAL_PIDFILE"

    if [[ -f "$pidfile" ]] && kill -0 "$(cat $pidfile)" 2>/dev/null; then
        echo "Bimodal already running (PID $(cat $pidfile)). Stop it first."
        exit 1
    fi

    echo "Starting bimodal orchestrator in background..."
    echo "Steady: ${steady}s | Degraded: ${degraded}s"
    echo "Log: $logfile | PID: $pidfile"

    nohup bash "$0" _bimodal_internal "$steady" "$degraded" \
        > "$logfile" 2>&1 &
    echo $! > "$pidfile"
    echo "Started with PID $(cat $pidfile)"
}

stop_bimodal() {
    local pidfile="$BIMODAL_PIDFILE"
    if [[ -f "$pidfile" ]]; then
        local pid=$(cat "$pidfile")
        kill "$pid" 2>/dev/null && echo "Stopped PID $pid" || echo "Process not found"
        rm -f "$pidfile"
    else
        echo "No bimodal process found"
    fi
    # Volta ao estado STEADY
    echo "Returning to steady state..."
    for port in "${PORTS[@]}"; do
        change_loss "$port" "11.4ms 1.54ms" "gemodel 0.3% 70% 75% 0.05%" 2>/dev/null || true
    done
}

status_bimodal() {
    local pidfile="$BIMODAL_PIDFILE"
    if [[ -f "$pidfile" ]] && kill -0 "$(cat $pidfile)" 2>/dev/null; then
        echo "Bimodal running (PID $(cat $pidfile))"
        echo "Last 5 log lines:"
        tail -5 "$BIMODAL_LOGFILE" 2>/dev/null || echo "(no log)"
    else
        echo "Bimodal not running"
    fi
    echo ""
    echo "Active qdiscs:"
    for port in "${PORTS[@]}"; do
        echo "── $port"
        sudo ip netns exec "$AP" tc qdisc show dev "$port" 2>/dev/null
    done
}

# ── Perfis estáticos (compatibilidade com wifi-profile.sh original) ──────
apply_static() {
    declare -A DELAY BW BURST LOSS
    DELAY[open]="2ms 0.5ms";        BW[open]="150mbit";   BURST[open]="512kbit";   LOSS[open]="0.05%"
    DELAY[typical]="8ms 2ms";       BW[typical]="54mbit"; BURST[typical]="256kbit"; LOSS[typical]="0.5%"
    DELAY[congested]="20ms 6ms";    BW[congested]="10mbit"; BURST[congested]="128kbit"; LOSS[congested]="3%"
    DELAY[real_lab]="109ms 3.56ms"; BW[real_lab]="14mbit"; BURST[real_lab]="512kbit"
    # real_lab usa Gilbert-Elliott — tratado separadamente abaixo
    DELAY[my_way_v2]="11.4ms 1.54ms"; BW[my_way_v2]="54mbit"; BURST[my_way_v2]="1mbit"

    local profile=${1:?profile required}
    [[ -v DELAY[$profile] ]] || { echo "Unknown profile: $profile"; exit 1; }

    for port in "${PORTS[@]}"; do
        sudo ip netns exec "$AP" tc qdisc del dev "$port" root 2>/dev/null || true
        sudo ip netns exec "$AP" tc qdisc add dev "$port" root handle 1: tbf \
            rate "${BW[$profile]}" burst "${BURST[$profile]}" latency 400ms

        if [[ "$profile" == "real_lab" ]]; then
            sudo ip netns exec "$AP" tc qdisc add dev "$port" parent 1:1 handle 10: netem \
                delay ${DELAY[$profile]} distribution paretonormal \
                loss gemodel 5% 10% 80% 0% limit 500
        else
            sudo ip netns exec "$AP" tc qdisc add dev "$port" parent 1:1 handle 10: netem \
                delay ${DELAY[$profile]} distribution paretonormal \
                loss ${LOSS[$profile]} limit 500
        fi
        echo "  $port: applied static profile '$profile'"
    done
}

remove() {
    for port in "${PORTS[@]}"; do
        sudo ip netns exec "$AP" tc qdisc del dev "$port" root 2>/dev/null \
            && echo "  cleared $port" || echo "  $port — nothing to remove"
    done
}

# ── Dispatcher ───────────────────────────────────────────────────────────
case "${1:-help}" in
    apply)            apply_static "${2:-typical}" ;;
    remove)           remove ;;
    status)           status_bimodal ;;
    bimodal)          bimodal "${2:-90}" "${3:-10}" ;;
    bimodal-start)    start_bimodal "${2:-90}" "${3:-10}" ;;
    bimodal-stop)     stop_bimodal ;;
    _bimodal_internal) bimodal "${2:-90}" "${3:-10}" ;;
    *)
        echo "Usage: $0 <command> [args]"
        echo ""
        echo "Static profiles:"
        echo "  apply <profile>         — open | typical | congested | real_lab | my_way_v2"
        echo "  remove                  — remove all impairments"
        echo ""
        echo "Bimodal orchestrator:"
        echo "  bimodal [steady] [deg]  — run interactively (default: 90s/10s)"
        echo "  bimodal-start [s] [d]   — run in background"
        echo "  bimodal-stop            — stop background orchestrator"
        echo "  status                  — show state and qdiscs"
        echo ""
        echo "Examples:"
        echo "  $0 bimodal-start 90 10  — 90s steady / 10s degraded"
        echo "  $0 bimodal-start 70 30  — 70s steady / 30s degraded (higher mean loss)"
        ;;
esac
