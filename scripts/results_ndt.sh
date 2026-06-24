#!/bin/bash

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
#     Josevany do Amaral

# Ficheiro local no teu host onde vamos guardar a base de dados CSV
FICHEIRO="$(cd "$(dirname "$0")/.." && pwd)/datasets/results_ndt.csv"
TARGET_IP="10.0.32.13"
NODE_SOURCE="clab-iiot-ndt-wifi-pi-w2"
PROM_DIR="/var/lib/node_exporter/textfile_colector"

# Se o ficheiro não existir, cria o cabeçalho das colunas
if [ ! -f "$FICHEIRO" ]; then
    echo "Date,Hour,Test_ID,Metric_Type,Value" > "$FICHEIRO"
fi

echo "===================== Starting 10 NDT Automated Validation Tests ====================="

for i in $(seq 1 10); do
    DATE_NOW=$(date +%Y-%m-%d)
    TIME_NOW=$(date +%H:%M)
    EXEC_ID="Exec_$i"
    echo "Running Test $i/10..."

    # 1. CAPTURAR LATÊNCIA (Via Netshoot acoplado ao stack de rede do contentor)
    PINGS=$(docker run --rm --network container:"$NODE_SOURCE" nicolaka/netshoot ping $TARGET_IP -c 20 | grep "time=" | awk -F 'time=' '{print $2}' | awk '{print $1}')

    last_latency=0
    for latency in $PINGS; do
        echo "$DATE_NOW,$TIME_NOW,$EXEC_ID,Latency_Raw_ms,$latency" >> "$FICHEIRO"
        last_latency=$latency
    done

    # 2. CAPTURAR IPERF3 UDP (Via Netshoot)
    UDP_OUT=$(docker run --rm --network container:"$NODE_SOURCE" nicolaka/netshoot iperf3 -u -b 8M -t 20 -c $TARGET_IP -l 500 | grep receiver || true)

    if [ -n "$UDP_OUT" ]; then
        THR_UDP=$(echo "$UDP_OUT" | awk '{print $7}')
        JITTER=$(echo "$UDP_OUT" | awk '{print $9}')
        LOSS=$(echo "$UDP_OUT" | awk '{print $12}' | tr -d '()%')
    else
        THR_UDP=0; JITTER=0; LOSS=100
    fi

    echo "$DATE_NOW,$TIME_NOW,$EXEC_ID,Throughput_UDP_Mbps,$THR_UDP" >> "$FICHEIRO"
    echo "$DATE_NOW,$TIME_NOW,$EXEC_ID,Jitter_ms,$JITTER" >> "$FICHEIRO"
    echo "$DATE_NOW,$TIME_NOW,$EXEC_ID,Packet_Loss_Percent,$LOSS" >> "$FICHEIRO"

    # 3. CAPTURAR IPERF3 TCP (Via Netshoot)
    TCP_OUT=$(docker run --rm --network container:"$NODE_SOURCE" nicolaka/netshoot iperf3 -t 20 -c $TARGET_IP -M 500 | grep receiver || true)

    if [ -n "$TCP_OUT" ]; then
        THR_TCP=$(echo "$TCP_OUT" | awk '{print $7}')
    else
        THR_TCP=0
    fi

    echo "$DATE_NOW,$TIME_NOW,$EXEC_ID,Throughput_TCP_Mbps,$THR_TCP" >> "$FICHEIRO"

    # 4. EXPORTAR MÉTRICAS (Força Root com '-u 0' e usa 'sh' para escrever o ficheiro .prom)
    PROM_FILE="${PROM_DIR}/ndt.prom"

    docker exec -u 0 "$NODE_SOURCE" sh -c "
        mkdir -p ${PROM_DIR}
        echo 'ndt_latency_raw_ms $last_latency' > $PROM_FILE
        echo 'ndt_throughput_udp_mbps $THR_UDP' >> $PROM_FILE
        echo 'ndt_jitter_ms $JITTER' >> $PROM_FILE
        echo 'ndt_packet_loss_percent $LOSS' >> $PROM_FILE
        echo 'ndt_throughput_tcp_mbps $THR_TCP' >> $PROM_FILE
    " 2>/dev/null || echo "Aviso: Não foi possível atualizar o arquivo .prom interno"

    echo "Test $i complete. Waiting 30 seconds..."
    sleep 30
done

echo "===================== Campaign Complete! Data logged to $FICHEIRO ====================="
