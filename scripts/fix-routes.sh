#!/bin/bash
for i in 0 1 2 3 4 5; do
  PID=$(sudo docker inspect --format '{{.State.Pid}}' clab-iiot-ndt-wifi-pi-w${i})
  sudo nsenter -t $PID -n ip route add 10.0.32.28/32 via 172.20.20.1 dev eth0 2>/dev/null
  echo "pi-w${i}: route added"
done
