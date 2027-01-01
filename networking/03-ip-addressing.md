# 03: IP addressing and subnets

Lab: `sre-lab`. Tools: `ip addr`, `ip route`.

---

## What an address is

An IPv4 address is 32 bits, written as four numbers from 0 to 255 (8 bits each). It has two parts: **which network**, and **which machine** on it. Like a street name and a house number.

**CIDR:** the number after the slash is how many bits are the network part.

```
192.168.1.10/24
network: 192.168.1     machine: 10
```

Bigger number after the slash = smaller network.

## Subnet maths

1. **Bits left** = 32 − n
2. **Block size** = 2^(bits left). Each bit doubles it, so 4 bits is 16, not 8
3. **Blocks start** at multiples of the block size, from 0
4. Find the block the address falls in
5. **First** = network address, **last** = broadcast, everything between is usable

| CIDR | Addresses | Usable |
|---|---|---|
| /24 | 256 | 254 |
| /25 | 128 | 126 |
| /26 | 64 | 62 |
| /27 | 32 | 30 |
| /28 | 16 | 14 |
| /29 | 8 | 6 |
| /30 | 4 | 2 |

The steps are for /24 and smaller. For bigger networks the block spills into the third number.

### Worked

| Address | Block size | Network | Usable | Broadcast |
|---|---|---|---|---|
| `192.168.1.0/28` | 16 | `.0` | `.1` to `.14` | `.15` |
| `10.0.5.77/27` | 32 | `.64` | `.65` to `.94` | `.95` |
| `10.0.0.130/25` | 128 | `.128` | `.129` to `.254` | `.255` |
| `172.16.5.200/29` | 8 | `.200` | `.201` to `.206` | `.207` |

- `192.168.1.100/26` and `192.168.1.130/26` are on **different** networks (64 to 127, and 128 to 191), so they need a gateway to talk
- 50 machines needs a `/26`. A `/27` only has 30 usable

Mistakes I made: did 4 × 2 instead of 2⁴, and used 28 − 1 as the broadcast. The number after the slash counts bits, not addresses.

## Broadcast

One message to every machine on the network. Used when you don't know who to ask, like DHCP ("can anyone give me an address?"). Routers don't normally pass broadcasts on.

## Private addresses

Only work inside a network, never on the public internet:

| Range | Covers |
|---|---|
| `10.0.0.0/8` | everything starting with 10 |
| `172.16.0.0/12` | 172.16 to 172.31 |
| `192.168.0.0/16` | everything starting with 192.168 |

`127.0.0.1` = loopback, this machine.

## Default gateway and NAT

- **Default gateway:** same network, send it directly. Anything else goes to the gateway (router), which passes it on
- **NAT:** the router swaps your private address for its public one on the way out, remembers who asked, and swaps it back for the reply. That's how a whole house shares one public IP

---

## Lab

### `ip addr`

```
2: enp0s8: <BROADCAST,MULTICAST,UP,LOWER_UP> mtu 1500
    inet 10.0.2.15/24 metric 100 brd 10.0.2.255 scope global dynamic enp0s8
```

- `enp0s8` = the interface, `UP` = switched on
- `10.0.2.15/24` = my address, private (starts with 10). Network is `10.0.2.0` to `.255`
- `brd` = broadcast, `dynamic` = came from DHCP

### `ip route`

```
default via 10.0.2.2 dev enp0s8 proto dhcp src 10.0.2.15
10.0.2.0/24 dev enp0s8 proto kernel scope link src 10.0.2.15
```

- `default` = anything not listed
- **`via X`** = hand it to router X first
- **No `via`** = same network, send it straight there

### `ip route get`: which way would this go?

```
ip route get 8.8.8.8     →  8.8.8.8 via 10.0.2.2 dev enp0s8 src 10.0.2.15
ip route get 10.0.2.2    →  10.0.2.2 dev enp0s8 ...
```

8.8.8.8 goes through the gateway. The gateway itself is reached directly, or nothing could ever get to it. This doesn't send anything, it only shows the route.

### Where the VM's traffic goes

```
sre-lab (10.0.2.15) → VirtualBox's router (10.0.2.2) → Mac → home router → ISP → internet
```

The gateway here isn't my home router, it's a pretend one inside VirtualBox. NAT happens twice: once in VirtualBox, once at home.
