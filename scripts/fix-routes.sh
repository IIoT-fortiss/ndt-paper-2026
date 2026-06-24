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

for i in 0 1 2 3 4 5; do
  PID=$(sudo docker inspect --format '{{.State.Pid}}' clab-iiot-ndt-wifi-pi-w${i})
  sudo nsenter -t $PID -n ip route add 10.0.32.28/32 via 172.20.20.1 dev eth0 2>/dev/null
  echo "pi-w${i}: route added"
done
