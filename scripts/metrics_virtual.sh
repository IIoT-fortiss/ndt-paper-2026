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

# Configurações do Alvo e Ficheiro
SERVER_TARGET="Your-IP"
OUTPUT_FILE="$(cd "$(dirname "$0")/.." && pwd)/datasets/results_virtual.csv"
INTERVAL_SECONDS=7200 # 7200 segundos = 2 horas (Ajusta para 60 se quiseres testar rápido)

# Criar o cabeçalho do CSV se o ficheiro não existir
if [ ! -f "$OUTPUT_FILE" ]; then
    echo "Timestamp,Test_ID,Metric_Type,Value" > "$OUTPUT_FILE"
fi

EXEC_COUNT=1

while true; do
    TIMESTAMP=$(date +"%Y-%m-%d %H:%M:%S")
    EXEC_ID="Exec_${EXEC_COUNT}"
    
    echo "=== Iniciando ciclo de testes virtuais: ${EXEC_ID} às ${TIMESTAMP} ==="

    # 1. TESTE THROUGHPUT TCP
    TCP_VAL=$(iperf3 -c "$SERVER_TARGET" -t 20 | grep "sender" | awk '{print $7}')
    if [ ! -z "$TCP_VAL" ]; then
        echo "${TIMESTAMP},${EXEC_ID},Throughput_TCP_Mbps,${TCP_VAL}" >> "$OUTPUT_FILE"
    fi

    # 2. TESTE THROUGHPUT UDP
    UDP_VAL=$(iperf3 -c "$SERVER_TARGET" -u -b 8M -t 20 | grep "receiver" | awk '{print $7}')
    if [ ! -z "$UDP_VAL" ]; then
        echo "${TIMESTAMP},${EXEC_ID},Throughput_UDP_Mbps,${UDP_VAL}" >> "$OUTPUT_FILE"
    fi

    # 3. TESTE DE LATÊNCIA BRUTA (Recolhe todas as 20 amostras do ping para calculares os percentis)
    ping -c 20 "$SERVER_TARGET" | grep "bytes from" | awk -F 'time=' '{print $2}' | awk '{print $1}' | while read -r LATENCY_VAL; do
        if [ ! -z "$LATENCY_VAL" ]; then
            echo "${TIMESTAMP},${EXEC_ID},Latency_Raw_ms,${LATENCY_VAL}" >> "$OUTPUT_FILE"
        fi
    done

    echo "=== Ciclo ${EXEC_ID} concluído. Aguardando próximo intervalo... ==="

    EXEC_COUNT=$((EXEC_COUNT + 1))
    sleep "$INTERVAL_SECONDS"
done
