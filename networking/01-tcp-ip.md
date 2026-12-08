# 01: Networking 1, TCP/IP

Lab: `sre-lab`. Tools: `ss`, `nc`.

How data gets from one program on one machine to a program on another, and how to see it happening.

---

## Layers

Networking is split into layers. Each layer does one job and only deals with the layers just above and below it. Like posting a parcel: you write the letter, it goes in an envelope with a name, the post office adds the street address, a truck carries it. The truck driver never reads the letter.

### OSI model (7 layers, the one everyone talks in)

| # | Layer | Job | Examples |
|---|---|---|---|
| 7 | Application | The actual message, in the language the two programs agreed on | HTTP, DNS, SSH |
| 6 | Presentation | Format the data: encoding, encryption, compression | TLS, UTF-8, JPEG |
| 5 | Session | Keep a conversation going (mostly folded into others now) | |
| 4 | Transport | Get data to the right **program**, reliably or fast | TCP, UDP. **Ports** |
| 3 | Network | Get data to the right **machine**, across networks | IP. **IP addresses** |
| 2 | Data link | Get data to the next device on the local network | Ethernet, Wi-Fi. **MAC addresses** |
| 1 | Physical | The actual signals | Cables, fibre, radio |

Bottom to top: **P**lease **D**o **N**ot **T**hrow **S**ausage **P**izza **A**way.

Application layer examples:
- Browser (HTTP): "give me `/index.html`" → "here's the page"
- DNS: "what's the IP of google.com?" → "142.250.70.14"
- SSH: the commands you type, and the output coming back

### TCP/IP model (4 layers, what actually runs)

| TCP/IP layer | OSI layers | Examples |
|---|---|---|
| Application | 5, 6, 7 | HTTP, DNS, SSH, TLS |
| Transport | 4 | TCP, UDP |
| Internet | 3 | IP, ICMP (`ping`) |
| Link | 1, 2 | Ethernet, Wi-Fi |

TCP/IP is the real road system. OSI is the more detailed map everyone uses to give directions. Nobody runs "OSI" as software.

### Wrapping (loading a web page)

1. **Application:** browser writes an HTTP request
2. **Transport:** TCP adds **ports** (my 51000 → server 443). Now a **segment**
3. **Internet:** IP adds **IP addresses** (me → server). Now a **packet**
4. **Link:** Ethernet / Wi-Fi adds the **MAC** of the next device (usually the router). Now a **frame**

The server unwraps in reverse. Each layer only reads its own label.

| Address | Layer | Answers |
|---|---|---|
| MAC | 2 | Which device on this local network |
| IP | 3 | Which machine on the internet |
| Port | 4 | Which program on that machine |

### MAC addresses

- Hardware ID built into every network card, like `a4:83:e7:2b:1c:09`
- Only works on the local network: "which device here gets this?"
- **IP = final destination, stays the same the whole trip. MAC = next device, changes every hop.** Like a parcel through depots: the delivery address never changes, each truck only knows the next depot
- See the VM's: `ip link`, value after `link/ether`

### Why OSI numbers matter in SRE

- **Layer 4 load balancer:** splits traffic by IP and port only
- **Layer 7 load balancer:** reads the HTTP request, can route by URL
- **Debug layer by layer:** can I `ping` it (3)? Connect to the port (4)? Does HTTP return 200 (7)? Where it first fails is roughly where the problem is

Depth needed for interviews: layer names and jobs, which protocol lives where, which address per layer, wrapping, L4 vs L7, debugging by layer. Not needed: layers 5 and 6 in detail, header layouts, history.

---

## TCP vs UDP

Both are layer 4, both use ports.

| | TCP | UDP |
|---|---|---|
| Like | A phone call | Throwing postcards |
| Connection | Handshake first | None, just send |
| Arrives? | Confirmed. Missing pieces resent | No idea. Lost is lost |
| Order | Numbered, put back in order | Can arrive mixed up or twice |
| Busy network | Slows down | Doesn't care |
| Cost | Extra messages and delay. One lost piece makes everything after it wait | Tiny overhead, low delay |

| Use | Protocol | Why |
|---|---|---|
| Web pages, downloads, email | TCP | Every byte matters |
| SSH | TCP | A dropped character in a command could be dangerous |
| Video calls, games | UDP | A late packet is useless, skip it rather than freeze |
| Live streaming | UDP | Keep moving, small glitches are fine |
| DNS | UDP | Tiny question and answer, one packet each. A handshake would take longer than the lookup. No reply? Just ask again |

- DNS switches to **TCP** when the answer is too big for one UDP packet
- **HTTP/3 runs on UDP** (QUIC), with its own reliability on top, so one lost packet doesn't hold up everything

TCP = correct but slower. UDP = fast, no promises.

---

## DNS (quick version, Saturday goes deeper)

- Turns names (`google.com`) into IPs (`142.250.70.14`). Like phone contacts
- Also lets the IP change behind the name without anyone noticing
- A **lookup** is just asking the question: name in, IP out. Getting data **to** that IP afterwards is **routing**, a separate job (layer 3)
- Loading a page: DNS lookup → TCP connect to that IP:443 → HTTP request
- The lookup itself: computer asks a **resolver** → root ("who has `.com`?") → `.com` server ("who has `google.com`?") → Google's DNS server (the IP). Answers are cached, so most lookups are instant. `dig +trace` shows this chain

---

## The 3-way handshake

```
Client                         Server
  | ---- SYN --------------->    |  1  "I want to connect, I start at 1000"
  | <--- SYN-ACK ------------    |  2  "Got your 1000. I start at 5000"
  | ---- ACK --------------->    |  3  "Got your 5000"
  | (data can flow)              |
```

- The starting numbers are **sequence numbers** (random in reality). They're how TCP orders pieces and spots missing ones
- **Why three:** each side must say its number **and** confirm the other's. Message 2 does both jobs at once. With two messages, the server would never know its number arrived
- Like a bad phone line: "Can you hear me?" / "Yes, can you hear me?" / "Yes."
- Costs a round trip before any data, which is why DNS uses UDP
- Closing: each side sends a FIN ("I'm done") and the other confirms
- Next week: see it in `tcpdump`

---

## Ports and sockets

- **IP = which computer. Port = which program on it.** Like a building address and an apartment number
- Ports run 0 to 65,535

| Port | Used by |
|---|---|
| 22 | SSH |
| 53 | DNS |
| 80 | HTTP |
| 443 | HTTPS |
| 5432 | PostgreSQL |

- **Server** = the side that waits (**listens**) on a fixed port. Like sitting by the phone
- **Client** = the side that reaches out. It gets a random temporary (**ephemeral**) port for its end, like 51234, thrown away when the connection closes
- Only one program can listen on a port. A second one gets **"Address already in use"**
- **Socket** = computer (IP) + port (+ TCP or UDP). One end of a connection
- A TCP connection is identified by **both** ends:

```
my laptop 192.168.1.5:51234   ⟷   Google 142.250.70.14:443
```

So one server port handles thousands of users: every connection comes from a different IP or port, so every pair is unique.

- After connecting, nobody is "listening to" anybody anymore. Listening only means waiting for the call. Once connected it's a two-way line

---

## Lab

### 1. What's listening: `ss -tulpn`

| Flag | Means |
|---|---|
| `-t` | TCP |
| `-u` | UDP |
| `-l` | only **listening** sockets |
| `-p` | which program owns it (needs `sudo` to show) |
| `-n` | numbers, not names (22, not "ssh") |

```
Netid State  Recv-Q Send-Q  Local Address:Port   Peer Address:Port
udp   UNCONN 0      0           127.0.0.1:323         0.0.0.0:*
udp   UNCONN 0      0          127.0.0.54:53          0.0.0.0:*
udp   UNCONN 0      0       127.0.0.53%lo:53          0.0.0.0:*
udp   UNCONN 0      0    10.0.2.15%enp0s8:68          0.0.0.0:*
udp   UNCONN 0      0               [::1]:323            [::]:*
tcp   LISTEN 0      4096       127.0.0.54:53          0.0.0.0:*
tcp   LISTEN 0      4096          0.0.0.0:22          0.0.0.0:*
tcp   LISTEN 0      4096    127.0.0.53%lo:53          0.0.0.0:*
tcp   LISTEN 0      4096             [::]:22             [::]:*
```

- **Netid** = TCP or UDP. Port is after the colon in **Local Address**
- **22, SSH:** twice, `0.0.0.0` (IPv4) and `[::]` (IPv6). Same program, two sockets, every address on the machine
- **53, DNS:** `systemd-resolved`, Ubuntu's local DNS helper, on `127.0.0.53` and `.54`, over **UDP and TCP** (UDP normally, TCP for big answers)
- **UDP 323:** chrony, the clock
- **UDP 68:** the DHCP client, how the VM got its IP (10.0.2.15) from VirtualBox
- `0.0.0.0` / `[::]` = reachable from **outside** the VM (how my Mac gets in on 22)
- `127.x.x.x` = **loopback**, only reachable from inside the VM
- TCP says `LISTEN`, UDP says `UNCONN`: UDP has no connections, it just takes whatever arrives

### 2. Two terminals over TCP: `nc`

**nc (netcat):** connects two places and passes raw text. What you type goes out, what arrives gets printed. Nothing else in the way, so it's good for testing.

```bash
nc -l 9000              # terminal 1: server, listen (-l) on port 9000
nc localhost 9000       # terminal 2: client, connect to port 9000 on this machine
ss -tn                  # terminal 3: active TCP connections (no -l), numbers
```

What happened:
1. Terminal 1 told the VM "give me anything on port 9000", then waited
2. Terminal 2 asked to connect to 9000. The VM gave it a random port, **38274**
3. 3-way handshake
4. Open connection `38274 ⟷ 9000`. Typing in either terminal showed up in the other

```
State  Recv-Q Send-Q  Local Address:Port   Peer Address:Port
ESTAB  0      0           127.0.0.1:9000      127.0.0.1:38274
ESTAB  0      0           10.0.2.15:22         10.0.2.2:49286
ESTAB  0      0           10.0.2.15:22         10.0.2.2:49279
ESTAB  0      0           10.0.2.15:22         10.0.2.2:49291
ESTAB  0      0           127.0.0.1:38274     127.0.0.1:9000
```

- `ESTAB` = established, handshake done
- The 9000 connection shows **twice** because both ends are on `sre-lab`: the server's socket and the client's. Normally you'd only see your own side
- Same IP both ends because it's localhost
- The three `:22` lines are my three SSH windows. Same port 22, three different ports on my Mac. The **pair** makes each connection unique
- `10.0.2.2` is how my Mac looks from inside the VM, through VirtualBox

### 3. UDP: `nc -u`

```bash
nc -u -l 9000           # terminal 1
nc -u localhost 9000    # terminal 2
ss -un                  # terminal 3: UDP, numbers
```

```
Recv-Q Send-Q  Local Address:Port   Peer Address:Port
0      0           127.0.0.1:9000      127.0.0.1:43178
0      0           127.0.0.1:43178     127.0.0.1:9000
```

- **No State column.** No handshake happened, so there's no "established" or any other state
- It still shows a pair because nc remembers who it's talking to, like saving an address so it doesn't have to be written on every postcard. Nothing was set up

---

## Load average (side note)

- `nproc` = number of CPU cores (VM: 2)
- Load average in `top` = average number of processes **running or waiting for a turn**, over 1, 5 and 15 minutes

| Load (2 cores) | Means |
|---|---|
| 1.0 | About half capacity. Lots of room |
| 1.5 | About 75%. Healthy, headroom for spikes |
| 2.0 | Fully busy, nobody waiting |
| 3.0 | Overloaded. About 1 always waiting |

- Like checkout lanes: cores = lanes, load = customers being served or queuing
- Over the core count, nothing gets cancelled. Everything just waits longer. Fix: kill or limit the heavy process, or add cores
- Read the trend: high 1-min, low 15-min = a spike just started. All three high = overloaded for a while
- On Linux, load also counts processes **waiting on the disk**. In `top`, `id` = idle, `wa` = time idle **because** of disk waits

| Load | `id` | `wa` | Problem |
|---|---|---|---|
| 4.0 | 0% | low | CPU |
| 4.0 | 80% | high | Disk. CPU is free, processes are stuck on reads and writes. More cores won't help. Check `iostat` |
