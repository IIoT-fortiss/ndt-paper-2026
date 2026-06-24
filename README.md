# NDT-paper-2026

Replication package for:
**"Building a Low-cost Network Digital Twin for the IoT-Edge-Cloud Continuum Using Open-Source"**

Arxiv pre-print: 

Erasmus+ Research Internship 2026 — fortiss GmbH, Munich  
Student: Josevany do Amaral | Advisor: Rute Sofia

---

## Contents

```
NDT-paper-2026/
├── topologies/
│   ├── ndt-wifi-topology.yaml      NDT Wi-Fi topology — AP container + 6 pi nodes
│   ├── ex011-sdn.clab.yml          SDN experiment — baseline and fault injection
│   └── ex012-sdn.clab.yml          SDN experiment — rerouting and recovery
├── scripts/
│   ├── wifi-profile.sh             Static tc netem profiles (open / typical / congested)
│   ├── wifi-profile-hybrid.sh      Bimodal orchestrator used for all NDT measurements
│   ├── results_ndt.sh              Automated iperf3 + ping collection
│   ├── fix-routes.sh               Routing fix — run once after topology deploy
│   └── metrics_virtual.sh          Custom metrics collection for virtual nodes
├── datasets/
│   ├── results_local.csv           Physical CODECO lab (May 19–27, 9 days, 628 sessions)
│   └── results_ndt.csv             NDT (June 2–3, 2 days, 70 sessions)
├── analysis/
│   └── generate_plots.py           Generates 8 comparison plots
└── monitoring/
    ├── prometheus.yml              Prometheus config — NDT nodes
    └── prometheus-lab.yml          Prometheus config — physical lab nodes
```

---

## Prerequisites

| Tool | Purpose |
|------|---------|
| [Containerlab](https://containerlab.dev) ≥ 0.54 | Deploy virtual topologies |
| Docker ≥ 24 | Container runtime |
| iperf3 ≥ 3.9 | Throughput and jitter tests |
| Python 3 ≥ 3.10 + pandas, matplotlib, scipy | Plot generation |

```bash
pip install pandas matplotlib scipy
```

---

## Option A — Reproduce the plots from the included datasets

No deployment needed. Run directly against the pre-collected CSVs:

```bash
cd analysis
python3 generate_plots.py
# Plots saved to analysis/plots/
```

The script automatically excludes:
- Physical rows from `2026-05-26 14:00` onwards (corrupt block — TCP `-M 500` flag was accidentally removed)
- NDT TCP entries above 100 Mbps (awk column parsing error in the collection script)

| Plot | Content |
|------|---------|
| `00_summary_dashboard.png` | 4-panel overview |
| `01_udp_throughput_cdf.png` | UDP CDF — physical vs NDT |
| `02_latency_cdf.png` | Latency CDF — physical vs NDT |
| `03_latency_per_day.png` | Physical latency by day |
| `04_jitter.png` | Jitter boxplot |
| `05_packet_loss.png` | Packet loss distribution |
| `06_tcp_throughput.png` | TCP throughput (calibrated rows) |
| `07_udp_timeseries.png` | UDP throughput over time (physical) |

---

## Option B — Deploy the NDT and collect new measurements

### 1. Deploy the topology

```bash
sudo containerlab deploy -t topologies/ndt-wifi-topology.yaml
```

Creates one AP container (`clab-iiot-ndt-wifi-ap`) bridging six pi containers on `10.0.32.0/24`:

| Node | IP |
|------|----|
| ap | 10.0.32.1 |
| pi-w0 … pi-w5 | 10.0.32.10 … 10.0.32.15 |

### 2. Fix routing

Run once after deploy to ensure inter-pi traffic passes through the AP's netem-equipped ports:

```bash
bash scripts/fix-routes.sh
```

Without this, `tc netem` impairments are bypassed and measurements reflect unimpaired loopback.

### 3. Apply the Wi-Fi emulation profile

The bimodal `my_way_v2` profile was used for all NDT measurements in the paper:

```bash
# Start in background
bash scripts/wifi-profile-hybrid.sh bimodal-start 80 20
# 80s steady (≈0.076% loss) / 20s degraded (≈43.87% loss)

bash scripts/wifi-profile-hybrid.sh status   # check
bash scripts/wifi-profile-hybrid.sh bimodal-stop
```

Profile parameters:

| | Steady | Degraded |
|-|--------|----------|
| One-way delay | 11.4ms ±1.54ms | 11.4ms ±1.54ms |
| Bandwidth | 54 Mbit/s | 54 Mbit/s |
| Loss model | Gilbert-Elliott | Gilbert-Elliott |
| Loss rate | ≈ 0.076% | ≈ 43.87% |
| Duration | 80s | 20s |

For a static profile instead:
```bash
bash scripts/wifi-profile.sh apply typical     # 8ms, 54Mbit, 0.5% loss
bash scripts/wifi-profile.sh apply congested   # 20ms, 10Mbit, 3% loss
bash scripts/wifi-profile.sh apply open        # 2ms, 150Mbit, 0.05% loss
bash scripts/wifi-profile.sh remove            # clear all impairments
```

### 4. Start iperf3 server on the target node

```bash
docker exec -it clab-iiot-ndt-wifi-pi-w3 iperf3 -s -D
```

### 5. Run the collection script

```bash
docker exec -it clab-iiot-ndt-wifi-pi-w0 bash /path/to/scripts/results_ndt.sh
```

The script runs 10 executions per session collecting UDP/TCP throughput, jitter, packet loss, and latency. Results are appended to a CSV file.

> **Do not remove these iperf3 flags** — they are required to avoid silent packet drops in the kernel's Token Bucket Filter:
> - UDP: `-u -b 8M -l 500` (500-byte payload)
> - TCP: `-M 500` (500-byte MSS)

### 6. Tear down

```bash
sudo containerlab destroy -t topologies/ndt-wifi-topology.yaml
```

---

## Option C — Reproduce the SDN experiments

```bash
# Deploy
sudo containerlab deploy -t topologies/ex011-sdn.clab.yml   # baseline + fault injection
sudo containerlab deploy -t topologies/ex012-sdn.clab.yml   # rerouting / recovery
```

Expected results:

| Phase | Throughput | RTT | Packet Loss |
|-------|------------|-----|-------------|
| Baseline | 9.14 Gbps | — | 0% |
| Fault injected | ~330 Mbps | 101 ms | 3% |
| SDN recovery | 9.5 Gbps | 0.04 ms | 0% |
| Recovery time | — | < 1 s | — |

---

## Option D — Use the datasets in your own analysis

Both files are plain CSV, loadable in Python, R, or any spreadsheet tool.

**`datasets/results_local.csv`** — physical lab:
```
Timestamp,         Test_ID, Metric_Type,            Value
2026-05-19 07:00,  Exec_1,  Latency_Raw_ms,         18.4
2026-05-19 07:00,  Exec_1,  Throughput_UDP_Mbps,    7.82
...
```

**`datasets/results_ndt.csv`** — NDT:
```
Date,        Hour,   Test_ID, Metric_Type,            Value
2026-06-02,  16:00,  Exec_1,  Latency_Raw_ms,         22.7
...
```

Metrics: `Latency_Raw_ms`, `Throughput_UDP_Mbps`, `Throughput_TCP_Mbps`, `Jitter_ms`, `Packet_Loss_Percent`

Recommended filters:

```python
import pandas as pd

# Physical — exclude corrupt block
loc = pd.read_csv("datasets/results_local.csv")
loc["ts"] = pd.to_datetime(loc["Timestamp"], format="%Y-%m-%d %H:%M")
loc = loc[loc["ts"] < pd.Timestamp("2026-05-26 14:00")]

# NDT — exclude TCP parsing outliers
ndt = pd.read_csv("datasets/results_ndt.csv")
ndt = ndt[~((ndt["Metric_Type"] == "Throughput_TCP_Mbps") & (ndt["Value"] > 100))]
```

---

## Known data quality issues

| Issue | Dataset | Rows | Cause |
|-------|---------|------|-------|
| Corrupt TCP block | Physical | 1,324 (May 26 14:00–22:xx) | `-M 500` flag accidentally removed |
| TCP parsing outliers | NDT | 5 (> 100 Mbps) | `awk '{print $7}'` picks wrong column when iperf3 outputs Gbps |
| Missing session | Physical | May 23 20:xx | Collection interruption |
| NaN TCP entries | Physical | 59 rows | iperf3 server unreachable |

---

## Monitoring (optional)

```bash
# NDT nodes
prometheus --config.file=monitoring/prometheus.yml

# Physical lab nodes
prometheus --config.file=monitoring/prometheus-lab.yml
```
