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
#     Rute C. Sofia - concept and initial implementation
#     Assisted-by Claude Sonnet 4.6

import pandas as pd
import numpy as np
import matplotlib
matplotlib.use('Agg')
import matplotlib.pyplot as plt
import matplotlib.gridspec as gridspec
from pathlib import Path

# ── paths ──────────────────────────────────────────────────────────────────────
BASE = Path(__file__).parent
LOCAL_CSV = BASE / "../datasets/results_local.csv"
NDT_CSV   = BASE / "../datasets/results_ndt.csv"
OUT       = BASE / "plots"
OUT.mkdir(exist_ok=True)

BLUE  = "#2563EB"   # physical
GREEN = "#16A34A"   # NDT
GRAY  = "#6B7280"

# ── load ───────────────────────────────────────────────────────────────────────
local_raw = pd.read_csv(LOCAL_CSV)
local_raw.columns = local_raw.columns.str.strip()
# normalise timestamp column
local_raw["ts"] = pd.to_datetime(local_raw["Timestamp"], format="%Y-%m-%d %H:%M")
local_raw["Value"] = pd.to_numeric(local_raw["Value"], errors="coerce")

# NDT has Date + Hour columns
ndt_raw = pd.read_csv(NDT_CSV)
ndt_raw.columns = ndt_raw.columns.str.strip()
ndt_raw["ts"] = pd.to_datetime(ndt_raw["Date"].astype(str) + " " + ndt_raw["Hour"].astype(str),
                                format="%Y-%m-%d %H:%M")
ndt_raw["Value"] = pd.to_numeric(ndt_raw["Value"], errors="coerce")

# ── calibration filters ────────────────────────────────────────────────────────
CORRUPT_CUTOFF = pd.Timestamp("2026-05-26 14:00")
local = local_raw[local_raw["ts"] < CORRUPT_CUTOFF].copy()

def pivot(df, metric):
    return df[df["Metric_Type"] == metric]["Value"].dropna()

def pivot_ndt(df, metric, tcp_clean=True):
    s = df[df["Metric_Type"] == metric]["Value"].dropna()
    if metric == "Throughput_TCP_Mbps" and tcp_clean:
        s = s[s <= 20]          # excludes both >100 and 52.4 anomalies
    return s

# ── helpers ────────────────────────────────────────────────────────────────────
def cdf(series):
    s = np.sort(series.dropna().values)
    p = np.arange(1, len(s) + 1) / len(s)
    return s, p

def save(fig, name):
    path = OUT / name
    fig.savefig(path, dpi=150, bbox_inches="tight")
    plt.close(fig)
    print(f"  saved → {path.name}")

plt.rcParams.update({
    "font.family": "DejaVu Sans",
    "font.size": 10,
    "axes.titlesize": 11,
    "axes.labelsize": 10,
    "legend.fontsize": 9,
    "axes.spines.top": False,
    "axes.spines.right": False,
    "figure.dpi": 150,
})

print("Generating plots …")

# ══════════════════════════════════════════════════════════════════════════════
# 1. UDP THROUGHPUT — CDF  (strongest metric)
# ══════════════════════════════════════════════════════════════════════════════
udp_loc = pivot(local, "Throughput_UDP_Mbps")
udp_loc = udp_loc[udp_loc > 0]
udp_ndt = pivot_ndt(ndt_raw, "Throughput_UDP_Mbps")
udp_ndt = udp_ndt[udp_ndt > 0]

fig, ax = plt.subplots(figsize=(6, 4))
ax.plot(*cdf(udp_loc), color=BLUE,  lw=2, label=f"Physical Lab  (N={len(udp_loc)}, μ={udp_loc.mean():.2f} Mbps)")
ax.plot(*cdf(udp_ndt), color=GREEN, lw=2, label=f"NDT           (N={len(udp_ndt)}, μ={udp_ndt.mean():.2f} Mbps)",
        linestyle="--")
ax.axvline(8, color=GRAY, lw=1, linestyle=":", label="Offered load ceiling (8 Mbps)")
ax.set_xlabel("UDP Throughput (Mbps)")
ax.set_ylabel("CDF")
ax.set_title("UDP Throughput — CDF Comparison")
ax.set_xlim(0, 9)
ax.set_ylim(0, 1.02)
ax.legend()
ax.grid(axis="y", alpha=0.3)
save(fig, "01_udp_throughput_cdf.png")

# ══════════════════════════════════════════════════════════════════════════════
# 2. LATENCY — CDF  (clipped at 300 ms to show body of distribution)
# ══════════════════════════════════════════════════════════════════════════════
lat_loc = pivot(local, "Latency_Raw_ms")
lat_loc = lat_loc[lat_loc > 0]
lat_ndt = pivot_ndt(ndt_raw, "Latency_Raw_ms")
lat_ndt = lat_ndt[lat_ndt > 0]

fig, axes = plt.subplots(1, 2, figsize=(10, 4))

# full range
ax = axes[0]
ax.plot(*cdf(lat_loc), color=BLUE,  lw=2, label=f"Physical (N={len(lat_loc)})")
ax.plot(*cdf(lat_ndt), color=GREEN, lw=2, label=f"NDT      (N={len(lat_ndt)})", linestyle="--")
ax.set_xlabel("RTT (ms)")
ax.set_ylabel("CDF")
ax.set_title("Latency CDF — Full Range")
ax.legend()
ax.grid(axis="y", alpha=0.3)

# body (≤ 200 ms) — where comparison is meaningful
ax = axes[1]
loc_clip = lat_loc[lat_loc <= 200]
ndt_clip = lat_ndt[lat_ndt <= 200]
ax.plot(*cdf(loc_clip), color=BLUE,  lw=2,
        label=f"Physical  median={lat_loc.median():.1f} ms  ({100*len(loc_clip)/len(lat_loc):.0f}% shown)")
ax.plot(*cdf(ndt_clip), color=GREEN, lw=2, linestyle="--",
        label=f"NDT       median={lat_ndt.median():.1f} ms  ({100*len(ndt_clip)/len(lat_ndt):.0f}% shown)")
ax.axvline(lat_loc.median(), color=BLUE,  lw=1, linestyle=":", alpha=0.7)
ax.axvline(lat_ndt.median(), color=GREEN, lw=1, linestyle=":", alpha=0.7)
ax.set_xlabel("RTT (ms)")
ax.set_ylabel("CDF")
ax.set_title("Latency CDF — Body (≤ 200 ms)")
ax.set_xlim(0, 200)
ax.legend()
ax.grid(axis="y", alpha=0.3)

fig.tight_layout()
save(fig, "02_latency_cdf.png")

# ══════════════════════════════════════════════════════════════════════════════
# 3. LATENCY — per-day median (physical) + NDT overall median
# ══════════════════════════════════════════════════════════════════════════════
local["day"] = local["ts"].dt.date
lat_by_day = (
    local[local["Metric_Type"] == "Latency_Raw_ms"]
    .groupby("day")["Value"]
    .median()
    .reset_index()
)
lat_by_day["day"] = pd.to_datetime(lat_by_day["day"])
ndt_med = lat_ndt.median()

fig, ax = plt.subplots(figsize=(7, 4))
ax.bar(lat_by_day["day"], lat_by_day["Value"], color=BLUE, alpha=0.7, width=0.6, label="Physical daily median RTT")
ax.axhline(ndt_med, color=GREEN, lw=2, linestyle="--", label=f"NDT overall median RTT = {ndt_med:.1f} ms")
ax.set_xlabel("Date")
ax.set_ylabel("Median RTT (ms)")
ax.set_title("Physical Lab — Day-to-Day Latency Variability vs. NDT Median")
ax.legend()
ax.grid(axis="y", alpha=0.3)
fig.autofmt_xdate()
save(fig, "03_latency_per_day.png")

# ══════════════════════════════════════════════════════════════════════════════
# 4. JITTER — boxplot + distribution
# ══════════════════════════════════════════════════════════════════════════════
jit_loc = pivot(local, "Jitter_ms")
jit_loc = jit_loc[jit_loc > 0]
jit_ndt = pivot_ndt(ndt_raw, "Jitter_ms")
jit_ndt = jit_ndt[jit_ndt > 0]

fig, axes = plt.subplots(1, 2, figsize=(10, 4))

# boxplot
ax = axes[0]
bp = ax.boxplot([jit_loc.values, jit_ndt.values],
                tick_labels=["Physical", "NDT"],
                patch_artist=True,
                medianprops=dict(color="white", lw=2),
                flierprops=dict(marker=".", markersize=3, alpha=0.4))
bp["boxes"][0].set_facecolor(BLUE)
bp["boxes"][1].set_facecolor(GREEN)
for w in bp["whiskers"] + bp["caps"]:
    w.set_color(GRAY)
ax.set_ylabel("Jitter (ms)")
ax.set_title("Jitter — Boxplot")
ax.grid(axis="y", alpha=0.3)
ax.set_ylim(0, jit_loc.quantile(0.97))

# CDF (clipped at 10 ms)
ax = axes[1]
ax.plot(*cdf(jit_loc[jit_loc <= 10]), color=BLUE,  lw=2,
        label=f"Physical  μ={jit_loc.mean():.2f} ms  σ={jit_loc.std():.2f}")
ax.plot(*cdf(jit_ndt),                 color=GREEN, lw=2, linestyle="--",
        label=f"NDT       μ={jit_ndt.mean():.2f} ms  σ={jit_ndt.std():.2f}")
ax.set_xlabel("Jitter (ms)")
ax.set_ylabel("CDF")
ax.set_title("Jitter CDF (physical clipped ≤ 10 ms)")
ax.legend()
ax.grid(axis="y", alpha=0.3)

fig.tight_layout()
save(fig, "04_jitter.png")

# ══════════════════════════════════════════════════════════════════════════════
# 5. PACKET LOSS — histogram (buckets)
# ══════════════════════════════════════════════════════════════════════════════
loss_loc = pivot(local, "Packet_Loss_Percent").dropna()
loss_ndt = pivot_ndt(ndt_raw, "Packet_Loss_Percent").dropna()

bins = [0, 0.1, 5, 20, 50, 101]
labels = ["0%", "0–5%", "5–20%", "20–50%", ">50%"]

def bucket_pct(s, bins):
    counts, _ = np.histogram(s, bins=bins)
    return 100 * counts / len(s)

loc_b = bucket_pct(loss_loc, bins)
ndt_b = bucket_pct(loss_ndt, bins)

x = np.arange(len(labels))
w = 0.35

fig, axes = plt.subplots(1, 2, figsize=(11, 4))

ax = axes[0]
ax.bar(x - w/2, loc_b, w, color=BLUE,  alpha=0.85, label="Physical")
ax.bar(x + w/2, ndt_b, w, color=GREEN, alpha=0.85, label="NDT")
ax.set_xticks(x)
ax.set_xticklabels(labels)
ax.set_ylabel("% of sessions")
ax.set_title("Packet Loss — Session Distribution")
ax.legend()
ax.grid(axis="y", alpha=0.3)

# CDF
ax = axes[1]
ax.plot(*cdf(loss_loc), color=BLUE,  lw=2, label=f"Physical  median={loss_loc.median():.2f}%")
ax.plot(*cdf(loss_ndt), color=GREEN, lw=2, linestyle="--",
        label=f"NDT       median={loss_ndt.median():.2f}%")
ax.set_xlabel("Packet Loss (%)")
ax.set_ylabel("CDF")
ax.set_title("Packet Loss CDF")
ax.set_xlim(-1, 105)
ax.legend()
ax.grid(axis="y", alpha=0.3)

fig.tight_layout()
save(fig, "05_packet_loss.png")

# ══════════════════════════════════════════════════════════════════════════════
# 6. TCP THROUGHPUT — calibrated only (excl. >20 Mbps NDT anomalies)
# ══════════════════════════════════════════════════════════════════════════════
tcp_loc = pivot(local, "Throughput_TCP_Mbps")
tcp_loc = tcp_loc[(tcp_loc > 0) & (tcp_loc <= 50)]
tcp_ndt = pivot_ndt(ndt_raw, "Throughput_TCP_Mbps", tcp_clean=True)  # already ≤20

fig, axes = plt.subplots(1, 2, figsize=(10, 4))

ax = axes[0]
bp = ax.boxplot([tcp_loc.values, tcp_ndt.values],
                tick_labels=["Physical\n(calibrated)", "NDT\n(clean)"],
                patch_artist=True,
                medianprops=dict(color="white", lw=2),
                flierprops=dict(marker=".", markersize=3, alpha=0.4))
bp["boxes"][0].set_facecolor(BLUE)
bp["boxes"][1].set_facecolor(GREEN)
for w in bp["whiskers"] + bp["caps"]:
    w.set_color(GRAY)
ax.set_ylabel("TCP Throughput (Mbps)")
ax.set_title("TCP Throughput — Boxplot (calibrated)")
ax.grid(axis="y", alpha=0.3)
for i, (s, c) in enumerate([(tcp_loc, BLUE), (tcp_ndt, GREEN)], 1):
    ax.text(i, s.median() + 0.3, f"med={s.median():.1f}", ha="center", fontsize=8, color=c)

ax = axes[1]
ax.plot(*cdf(tcp_loc), color=BLUE,  lw=2,
        label=f"Physical  N={len(tcp_loc)}  μ={tcp_loc.mean():.1f}  med={tcp_loc.median():.1f} Mbps")
ax.plot(*cdf(tcp_ndt), color=GREEN, lw=2, linestyle="--",
        label=f"NDT       N={len(tcp_ndt)}  μ={tcp_ndt.mean():.1f}  med={tcp_ndt.median():.1f} Mbps")
ax.set_xlabel("TCP Throughput (Mbps)")
ax.set_ylabel("CDF")
ax.set_title("TCP Throughput CDF (calibrated)")
ax.legend()
ax.grid(axis="y", alpha=0.3)

fig.tight_layout()
save(fig, "06_tcp_throughput.png")

# ══════════════════════════════════════════════════════════════════════════════
# 7. SUMMARY DASHBOARD — 4-panel overview
# ══════════════════════════════════════════════════════════════════════════════
fig = plt.figure(figsize=(12, 8))
gs  = gridspec.GridSpec(2, 2, hspace=0.38, wspace=0.32)

# panel A — UDP CDF
ax = fig.add_subplot(gs[0, 0])
ax.plot(*cdf(udp_loc), color=BLUE,  lw=2, label=f"Physical μ={udp_loc.mean():.2f}")
ax.plot(*cdf(udp_ndt), color=GREEN, lw=2, linestyle="--", label=f"NDT  μ={udp_ndt.mean():.2f}")
ax.axvline(8, color=GRAY, lw=1, linestyle=":", alpha=0.6)
ax.set_xlabel("UDP Throughput (Mbps)"); ax.set_ylabel("CDF")
ax.set_title("(A) UDP Throughput"); ax.set_xlim(0, 9); ax.legend(fontsize=8)
ax.grid(axis="y", alpha=0.25)

# panel B — Latency CDF body
ax = fig.add_subplot(gs[0, 1])
ax.plot(*cdf(loc_clip), color=BLUE,  lw=2, label=f"Physical med={lat_loc.median():.1f} ms")
ax.plot(*cdf(ndt_clip), color=GREEN, lw=2, linestyle="--", label=f"NDT  med={lat_ndt.median():.1f} ms")
ax.axvline(lat_loc.median(), color=BLUE,  lw=1, linestyle=":", alpha=0.6)
ax.axvline(lat_ndt.median(), color=GREEN, lw=1, linestyle=":", alpha=0.6)
ax.set_xlabel("RTT (ms)"); ax.set_ylabel("CDF")
ax.set_title("(B) Latency (≤ 200 ms body)"); ax.set_xlim(0, 200); ax.legend(fontsize=8)
ax.grid(axis="y", alpha=0.25)

# panel C — Packet Loss distribution
bw = 0.35
ax = fig.add_subplot(gs[1, 0])
ax.bar(x - bw/2, loc_b, bw, color=BLUE,  alpha=0.85, label="Physical")
ax.bar(x + bw/2, ndt_b, bw, color=GREEN, alpha=0.85, label="NDT")
ax.set_xticks(x); ax.set_xticklabels(labels, fontsize=8)
ax.set_ylabel("% of sessions"); ax.set_title("(C) Packet Loss Buckets")
ax.legend(fontsize=8); ax.grid(axis="y", alpha=0.25)

# panel D — Jitter CDF
ax = fig.add_subplot(gs[1, 1])
ax.plot(*cdf(jit_loc[jit_loc <= 10]), color=BLUE,  lw=2, label=f"Physical μ={jit_loc.mean():.2f} ms")
ax.plot(*cdf(jit_ndt),                 color=GREEN, lw=2, linestyle="--",
        label=f"NDT  μ={jit_ndt.mean():.2f} ms")
ax.set_xlabel("Jitter (ms)"); ax.set_ylabel("CDF")
ax.set_title("(D) Jitter (physical ≤ 10 ms)"); ax.legend(fontsize=8)
ax.grid(axis="y", alpha=0.25)

fig.suptitle("NDT Fidelity — Physical Lab vs. Network Digital Twin", fontsize=13, fontweight="bold", y=1.01)
save(fig, "00_summary_dashboard.png")

# ══════════════════════════════════════════════════════════════════════════════
# 8. UDP THROUGHPUT — time series (physical, daily median with IQR band)
# ══════════════════════════════════════════════════════════════════════════════
udp_ts = local[local["Metric_Type"] == "Throughput_UDP_Mbps"].copy()
udp_ts = udp_ts[udp_ts["Value"] > 0]
udp_by_day = udp_ts.groupby("day")["Value"].agg(
    median="median", q25=lambda x: x.quantile(0.25), q75=lambda x: x.quantile(0.75)
).reset_index()
udp_by_day["day"] = pd.to_datetime(udp_by_day["day"])

fig, ax = plt.subplots(figsize=(8, 4))
ax.fill_between(udp_by_day["day"], udp_by_day["q25"], udp_by_day["q75"],
                alpha=0.2, color=BLUE, label="Physical IQR (P25–P75)")
ax.plot(udp_by_day["day"], udp_by_day["median"], color=BLUE, lw=2, marker="o",
        markersize=5, label=f"Physical daily median")
ax.axhline(udp_ndt.median(), color=GREEN, lw=2, linestyle="--",
           label=f"NDT median = {udp_ndt.median():.2f} Mbps")
ax.axhline(8, color=GRAY, lw=1, linestyle=":", alpha=0.6, label="Offered load ceiling (8 Mbps)")
ax.set_xlabel("Date"); ax.set_ylabel("UDP Throughput (Mbps)")
ax.set_title("UDP Throughput — Physical Daily Trend vs. NDT")
ax.set_ylim(0, 9); ax.legend(fontsize=9); ax.grid(alpha=0.25)
fig.autofmt_xdate()
save(fig, "07_udp_timeseries.png")

print("\nDone. All plots saved to:", OUT)
