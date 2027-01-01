# 05: Performance basics

Lab: `sre-lab` (2 cores, 1.6 GB usable RAM). Tools: `uptime`, `top`, `free`, `vmstat`, `stress-ng`. Script: [`bash/health/health.sh`](../bash/health/health.sh).

---

## The USE method

For each resource (CPU, memory, disk, network):

- **Utilisation:** how busy is it?
- **Saturation:** is work queueing for it?
- **Errors:** is it failing?

Go down the list instead of guessing.

## Load average

```
load average: 4.20, 2.10, 0.90
              1 min 5 min 15 min
```

- Counts processes running, waiting for a CPU, **or stuck waiting on disk**. So high load doesn't always mean busy CPU
- Compare with `nproc`. Above the number of cores = queueing
- First number bigger than the last = getting worse. Smaller = calming down
- It's smoothed, so it climbs and falls slowly. Use `vmstat` or `top` to see right now
- Load doesn't **cause** the queue, it counts it

## Commands

| Command | Shows |
|---|---|
| `uptime` | load average |
| `top` | which process is using what, right now |
| `free -h` | memory and swap |
| `vmstat 1` | one line a second. Ignore the first line, it's the average since boot |
| `ps aux` | every process, once. Its `%CPU` is the average since the process started |

### `vmstat` columns

| Column | Meaning |
|---|---|
| `r` | running or waiting for a CPU |
| `b` | stuck waiting, usually on disk |
| `swpd` | **how much** is in swap now (KB) |
| `si`, `so` | KB **per second** coming in from swap / going out to it |
| `bi`, `bo` | KB per second read from / written to disk |
| `us` | CPU time in programs |
| `sy` | CPU time in the kernel |
| `id` | idle |
| `wa` | idle, but waiting on disk |

## Memory

- **RAM** = the hardware. **Cache** = a copy kept somewhere faster. Linux's file cache is a copy of files, kept in RAM
- The file cache can be dropped when a program needs the space, because the original is still on disk
- So in `free -h`, look at **available**, not **free**. Low free is normal

**Swap:** disk space used when RAM runs out. Desk (RAM) and filing cabinet (disk).

- Some swap used, `si` and `so` at 0: fine
- `si` and `so` above 0 all the time: **thrashing**, everything crawls
- RAM and swap both full: the **OOM killer** kills a process. Common reason for a service dying suddenly

---

## Lab: break it and watch

```bash
stress-ng --cpu 8 --timeout 60s                     # CPU
stress-ng --hdd 2 --timeout 60s                     # disk
stress-ng --vm 1 --vm-bytes 1800M --timeout 60s     # memory, more than the VM has
```

| | Idle | CPU | Disk | Memory |
|---|---|---|---|---|
| `r` | 0 | **8** | 0 to 4 | 0 to 4 |
| `b` | 0 | 0 | **mostly 1 to 3** | 0 to 3 |
| `us` | 0 | **100** | 7 to 20 | 5 to 33 |
| `wa` | 0 | 0 | **40 to 59** | 24 to 75 |
| `si` / `so` | 0 | 0 | 0 | **mostly 80,000 to 300,000** |
| `bo` | ~0 | ~0 | **1.3 to 3.4 million** | about the same as `so` |

- **CPU:** 8 processes wanted 2 cores, so 2 ran and about 6 queued. `uptime` afterwards only said 2.85, because 60 seconds isn't long enough for the load to catch up
- **Disk:** I first called this memory, because `swpd` said 28. That's 28 **KB**, and `si`/`so` were 0
- **Memory:** `wa` was high here too. The disk was only busy **because of** the swapping: `bi` ≈ `si` and `bo` ≈ `so`. Available dropped from 1.2 GB to 344 MB

## Service is slow: the order to check

1. `vmstat 1`. **`si` and `so` staying above 0?** Memory
2. If not, **`wa` high and `b` above 0?** Disk
3. If not, **CPU near 100 and `r` above `nproc`?** CPU
4. `top` to find which process, then work out why before killing anything

Memory goes first because it can look like a disk problem.

---

## health.sh

Prints load, CPU OK/HIGH, available memory, swap used and the top 5 processes.

- **Comparing decimals:** Bash only does whole numbers, so `awk` does it:
  ```bash
  if awk "BEGIN {exit !($load_average > $cores)}"; then
  ```
- **`awk` for columns, not `cut`:** `cut -d' '` counts every single space. `awk` treats a run of spaces as one gap
  ```bash
  free -h | awk '/Mem/ {print $7}'     # line with Mem, 7th word
  ```
- **Top 5:** `ps aux | sort -nrk3 | head -n 5`. All the options go on one `sort`, because a second `sort` starts again and undoes the first

### The bug worth remembering

First version got the load with `uptime | cut -d ' ' -f 12`. It worked on the day, but the start of `uptime` changes the longer the machine is up. With a real load of 4.82:

| Up for | Got | Said |
|---|---|---|
| 2:16 | `4.82` | HIGH |
| 12:16 | `1.10` (5-minute load) | OK, wrong |
| 1 day, 2:16 | `loa` | OK, wrong |

It never crashed, it just said OK on an overloaded machine. Fix: split on text that never changes.

```bash
uptime | awk -F 'load average: ' '{print $2}' | cut -d ',' -f 1
```

`-F` sets what `awk` splits on, and `$2` is everything after it.

## apt: 404 on install

`apt install stress-ng` failed with 404s because the VM's package list was old and asked for versions that no longer exist. `sudo apt update` refreshes the list, then install works.
