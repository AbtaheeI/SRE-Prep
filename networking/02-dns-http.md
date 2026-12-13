# 02: DNS and HTTP

Lab: `sre-lab`. Tools: `dig` (from `bind9-dnsutils`), `curl`.

---

## DNS

Turns names (`google.com`) into IPs (`142.250.70.14`). People can't remember IPs, and IPs change when servers move. The name stays the same.

A **lookup** is just asking: name in, IP out. Getting data **to** that IP afterwards is routing (layer 3), a separate job.

Loading a page: DNS lookup → TCP connect to IP:443 → TLS → HTTP request.

### Names are a tree, read right to left

```
www . google . com .
 │      │       │   └─ root (the invisible dot)
 │      │       └─ TLD (top-level domain)
 │      └─ domain
 └─ subdomain
```

Nobody holds the whole tree. **Each level only knows the level directly below it.**

Office building version:
- **Main reception (root):** only knows which floor each department is on. "`.com` is floor 3, ask there"
- **Floor 3 reception (`.com`):** only knows which office each company has. "Google is office 3B, ask their front desk"
- **Google's front desk (`ns1.google.com`):** knows every desk. "142.251.222.14"

No single place tracks every website, and owners control their own part.

### The players

| Player | Where | Job |
|---|---|---|
| **Stub resolver** | Your own machine. `systemd-resolved` on `127.0.0.53:53`, set in `/etc/resolv.conf` | Passes the question on, keeps recent answers |
| **Recursive resolver** | ISP / router / `8.8.8.8` / `1.1.1.1` | Chases the answer for you, caches for everyone using it |
| **Root servers** | `a` to `m.root-servers.net`, hundreds of copies worldwide | Only know who runs each TLD |
| **TLD servers** | `.com` = `a` to `m.gtld-servers.net` (Verisign) | Only know who's in charge of each domain |
| **Authoritative** | Domain owner's servers (`ns1.google.com`) | The official answer. Where you'd change your site's IP |

### A full lookup, nothing cached

1. Browser → stub: "IP for `www.google.com`?" Not saved, forward it
2. Stub → recursive resolver. Not cached, start at the top
3. Resolver → **root**: "`.com` is handled by these servers" (**referral**)
4. Resolver → **`.com`**: "`google.com` is handled by `ns1.google.com`" (**referral**)
5. Resolver → **`ns1.google.com`**: "`142.250.70.14`" (**answer**)
6. Resolver saves it → stub saves it → browser connects

Each step is one small question and answer, usually UDP port 53.

- **Recursive query:** ask once, get the final answer (stub → resolver)
- **Iterative queries:** follow each referral yourself (what the resolver does, and what `dig +trace` does)
- **NXDOMAIN:** "no such domain". What "server not found" in a browser is. Also cached

### DHCP: how a machine learns which resolver to use

A new device has no IP. DHCP hands out settings automatically, like hotel check-in.

- Gives: an **IP**, the **default gateway** (router), a **DNS server**, a **lease time**
- 4 messages, **DORA**: Discover (shout: anyone?) → Offer (have 10.0.2.15) → Request (I'll take it) → Acknowledge (yours for 24 hours, here's your gateway and DNS)
- UDP: server port 67, client port 68 (the `UDP 68` line in `ss` on `sre-lab`)
- VirtualBox is the DHCP server for the VM
- `ip addr` shows `dynamic` with a lease countdown. `resolvectl status` shows the DNS server

### Caching

Cached = saved for later. Like writing a phone number on a sticky note instead of looking it up each time.

| Who saves it | Effect |
|---|---|
| Browser | Same site again, no lookup |
| Stub resolver | Any program on the machine gets it instantly |
| Recursive resolver | Everyone using it gets it instantly |
| Referrals too | The resolver remembers where `.com` is, so it almost never asks the root |

A saved copy can go out of date, which is what TTL controls.

---

## DNS records

```
google.com.    300    IN    A    142.250.70.14
   name        TTL   class type     value
```

`IN` = internet. Ignore it.

| Type | Means | Example |
|---|---|---|
| **A** | Name → IPv4. Can have several to spread load | `142.251.222.14` |
| **AAAA** | Name → IPv6 ("quad A", 4× longer) | `2404:6800:4006:803::200e` |
| **CNAME** | Alias: name → another name, look that up instead | `www.example.com → example.com` |
| **MX** | Where email goes. Number = priority, **lower = first**. Value is a name, needs an A lookup | `10 smtp.google.com.` |
| **TXT** | Free text: domain verification codes, SPF | `"v=spf1 include:_spf.google.com ~all"` |
| **NS** | Name servers in charge of the domain. What referrals are made of | `ns1.google.com.` |
| SOA | Admin info about the domain | |
| PTR | Reverse: IP → name | |

- CNAME rules: a name with a CNAME can't have other records, and the bare domain (`example.com`) can't be a CNAME
- CNAME use: point `www.yoursite.com` at your host (Vercel). They change IPs, you change nothing
- SPF: `include:_spf.google.com` = these servers may send as `@google.com`. `~all` = treat anyone else as suspicious
- IPv4 vs IPv6: 4 numbers 0–255 with dots vs up to 8 hex groups with colons. `::` = a run of zero groups

### TTL

Time to live, in seconds: how long an answer can be cached. 60 = 1 min, 300 = 5 min, 3600 = 1 hour, 86400 = 1 day.

| | Long TTL | Short TTL |
|---|---|---|
| Good | Mostly cached, fast, less load | Changes reach everyone fast |
| Bad | Old IP sticks around after a change | More lookups, more load |

Moving a service to new servers:
1. A day or two before, lower the TTL (1 day → 5 min)
2. Wait for the long-TTL copies to expire
3. Switch the A record. Everyone has it within 5 minutes
4. Raise the TTL again

"DNS propagation" = old cached answers waiting for their TTL to run out.

---

## HTTP

Layer 7, runs on TCP. HTTPS = HTTP inside TLS. Request then response, basically plain text.

```
GET /search?q=cats HTTP/1.1        ← method, path, version
Host: www.google.com               ← headers
User-Agent: curl/8.5.0
Accept: */*
                                   ← blank line ends headers (body after, if any)
```

```
HTTP/1.1 200 OK                    ← version, status
Content-Type: text/html            ← headers
Content-Length: 5120
Cache-Control: max-age=300

<html>...</html>                   ← body
```

### Methods (a notes app at `/notes`)

| Method | Does | Example |
|---|---|---|
| GET | Read, changes nothing | `GET /notes/5` |
| POST | Create | `POST /notes` |
| PUT | Replace completely | `PUT /notes/5` |
| PATCH | Change part | `PATCH /notes/5` (just the title) |
| DELETE | Remove | `DELETE /notes/5` |

- **Safe:** changes nothing (GET)
- **Idempotent:** doing it twice = doing it once (GET, PUT, DELETE). **POST isn't**: retry it and you might create two notes or charge someone twice

### Status codes

| Family | Means |
|---|---|
| 1xx | Info |
| 2xx | Success |
| 3xx | Redirect |
| 4xx | **Client's** fault |
| 5xx | **Server's** fault: a spike means something's broken on your side |

| Code | Means |
|---|---|
| 200 OK | Worked |
| 301 Moved Permanently | New address forever, in `Location` |
| 302 Found | Temporarily elsewhere, in `Location` |
| 304 Not Modified | Your cached copy is still good, no body sent |
| 400 Bad Request | Malformed, like broken JSON |
| 401 Unauthorized | Not logged in |
| 403 Forbidden | Logged in, not allowed |
| 404 Not Found | Nothing there |
| 429 Too Many Requests | Rate limited |
| 500 Internal Server Error | App crashed / bug |
| 502 Bad Gateway | Load balancer got a bad or no reply from the app behind it (dead) |
| 503 Service Unavailable | Overloaded or maintenance |
| 504 Gateway Timeout | Load balancer waited for the app and gave up (too slow) |

### Headers

| Request header | Says |
|---|---|
| Host | Which site. One IP can host many. Required in HTTP/1.1 |
| User-Agent | Which program is asking |
| Accept | Format wanted back |
| Authorization | Login credentials |
| Cookie | Data the site saved earlier (login session) |

| Response header | Says |
|---|---|
| Content-Type | What the body is (`text/html`, `application/json`) |
| Content-Length | Body size in bytes |
| Cache-Control | How long it can be cached (`max-age=300`). DNS TTL, but for pages |
| Location | Where to go, with 301/302 |
| Set-Cookie | Save this cookie |

### A connection's life

1. TCP handshake (SYN, SYN-ACK, ACK). Just opens the connection, **no request yet**. Server's "heard you" and its own SYN are one message
2. TLS handshake
3. Request
4. Server does the work (finds the page, runs code, queries a database)
5. Response
6. More requests on the **same** connection (images, CSS, JS) = **keep-alive**. HTTP/2 runs several at once as separate **streams**
7. Idle for a while → FIN to close

TCP's own ACKs ("got your data") happen automatically underneath all of this.

---

## TLS (the S in HTTPS)

Without it, anyone in between (café Wi-Fi, ISP, routers) can read or change the traffic.

1. **Encryption:** only you and the server can read it, tampering is detected
2. **Identity:** proof it's really `google.com`

**Certificates:** a digital ID card ("this server is `google.com`") signed by a **Certificate Authority** (e.g. Let's Encrypt, Google Trust Services). Your machine has a built-in list of trusted CAs (`/etc/ssl/certs/` on Ubuntu). It checks: signed by a trusted CA? Right name? Not expired? Any fail = "Your connection is not private". Like a passport: trusted because of who issued it.

**Handshake (TLS 1.3), straight after TCP:**
1. **Client Hello:** encryption I support, my half of a key, the name I want
2. **Server Hello:** use this encryption, my half of the key, my certificate
3. Both combine the halves into the same secret key. The key itself is never sent, and watching both halves doesn't reveal it
4. Client checks the certificate, both send Finished
5. Everything after is encrypted

One round trip on top of TCP's.

---

## Lab

### `dig google.com`

```
;; ->>HEADER<<- opcode: QUERY, status: NOERROR, id: 42845
;; flags: qr rd ra; QUERY: 1, ANSWER: 1, AUTHORITY: 0, ADDITIONAL: 1
;; QUESTION SECTION:
;google.com.            IN  A
;; ANSWER SECTION:
google.com.     243 IN  A   142.250.195.238
;; Query time: 16 msec
;; SERVER: 127.0.0.53#53(127.0.0.53) (UDP)
```

- `status: NOERROR` = worked (`NXDOMAIN` = doesn't exist)
- Flags: `qr` = response, `rd` = recursion desired (please do the full lookup), `ra` = recursion available
- `SERVER: 127.0.0.53#53 (UDP)` = my stub resolver answered

**TTL counting down:**

| | Run 1 | Run 2 |
|---|---|---|
| Time | 10:28:51 | 10:32:22 |
| TTL | 243 | 31 |
| Query time | 16 ms | 1 ms |

- 211 s passed, 243 − 211 = 32. The cached copy's timer running out. At 0 it's thrown away and fetched fresh (Google sets 300)
- Run 1 said 243 because someone else had looked it up ~1 min earlier
- 1 ms = answered from the cache on my own VM

**Accidental typo, `dig goodgle.com`:** 867 ms. Nobody nearby had asked, so the resolver went through the whole chain. 50× slower than cached.

### `dig +trace google.com`: the IPv6 problem

`+trace` = skip the resolver, start at the root, follow each referral myself.

First try stopped after block 1, with:
```
;; communications error to 2001:500:9f::42#53: timed out
```

Diagnosis:
- `dig @198.41.0.4 com NS` (ask `a.root-servers.net` directly, over IPv4) **worked**
- The timeouts were all to **IPv6** addresses (`2001:...`)
- The VM has no working IPv6, so each attempt hung until it timed out

Fix: `dig -4 +trace google.com` (`-4` = IPv4 only). Same issue shows up in curl, which falls back to IPv4 by itself ("No route to host" on IPv6, then connects on IPv4).

The direct root query was a referral: `ANSWER: 0`, `AUTHORITY: 13` (the gtld-servers), `ADDITIONAL` (their IPs, so no extra lookup), `WARNING: recursion requested but not available` (root servers only refer, never chase), TTL 172800 = 2 days (the `.com` server list barely changes).

### `dig -4 +trace google.com`

| Block | Answered by (`Received ... from`) | Said | Step |
|---|---|---|---|
| 1 | `127.0.0.53`, my stub | The 13 root servers | Starting point |
| 2 | `l.root-servers.net` (199.7.83.42) | `.com` is handled by `a`–`m.gtld-servers.net` | Root → referral |
| 3 | `l.gtld-servers.net` (192.41.162.30) | `google.com` is handled by `ns1`–`ns4.google.com` | TLD → referral |
| 4 | `ns4.google.com` (216.239.38.10) | `google.com A 142.251.222.14`, TTL 300 | Authoritative → answer |

- Only the last block has an A record. The referrals are NS records
- Full TTL of 300 because I asked Google's own server, skipping every cache
- 44 + 201 + 114 ≈ 360 ms for the full chain vs 1 ms cached
- Different IP from earlier: Google hands out many IPs to spread load and send people somewhere close
- `RRSIG`, `DS`, `NSEC3` = DNSSEC signatures proving answers weren't tampered with. Ignore

### Other record types

```bash
dig google.com MX      # 10 smtp.google.com.
dig google.com NS      # ns1-ns4.google.com, TTL 59569 (cached, NS rarely changes)
dig google.com TXT     # 14 records
dig google.com AAAA    # 2404:6800:4006:803::200e
```

- MX: one server, so priority doesn't matter. TTL 300 + 200 ms = wasn't cached
- TXT: mostly domain verification (Apple, Microsoft `MS=`, DocuSign, Facebook, Atlassian, Cisco...) + SPF. `"Z29vZ2xl"` is "google" in base64
- Add `+short` for just the values

### `curl -v google.com` (plain HTTP, port 80)

`*` = curl's notes, `>` = sent, `<` = received.

- **DNS:** `Host google.com:80 was resolved`, both IPv6 and IPv4
- **TCP:** IPv6 failed (no route), then `Established connection ... from 10.0.2.15 port 52256` = handshake done, 52256 = ephemeral port
- **Request:** `GET / HTTP/1.1`, Host, User-Agent, Accept, blank line. No body
- **Response:** `301 Moved Permanently`, `Location: http://www.google.com/`. curl doesn't follow it unless `-L`
- `Cache-Control: public, max-age=2592000` = cache the redirect 30 days. `Server: gws` = Google Web Server. `Content-Length: 219`
- **Body:** small "document has moved" page
- `Connection #0 ... left intact` = keep-alive

### `curl -v https://www.google.com`

- **DNS:** 8 IPv6 + 8 IPv4 addresses, many A records spreading load
- **TLS:**

| Line | Means |
|---|---|
| `ALPN: curl offers h2,http/1.1` | Can we use HTTP/2? |
| `(OUT) Client hello` | My encryption options + half a key |
| `CAfile: /etc/ssl/certs/...` | Trusted CA list |
| `(IN) Server hello` | Chosen encryption + their half |
| `(IN) Encrypted Extensions` | Handshake already encrypted from here |
| `(IN) Certificate` | Google's certificate |
| `(IN) CERT verify` | Proof Google owns it |
| `(IN)/(OUT) Finished` | Done |

- `TLSv1.3 / TLS_AES_256_GCM_SHA384`, `server accepted h2`
- **Certificate:** `CN=www.google.com`, valid Nov 30 to Feb 22 (short-lived on purpose, limits damage if leaked), issuer Google Trust Services. Levels 0, 1, 2 = the **chain**: Google's cert signed by 1, signed by 2, which the VM already trusts. `subjectAltName ... matches` + `SSL certificate verified` = all checks passed
- **HTTP/2:** request sent as **stream** `[1]`
- **Response:** `HTTP/2 200`
  - `cache-control: private, max-age=0` = don't cache (personalised page)
  - `set-cookie` ×3
  - `alt-svc: h3=":443"` = Google also speaks **HTTP/3** (QUIC over UDP)
  - `Newsession Ticket` = lets a later reconnect skip most of the TLS handshake
- **Body:** the homepage, huge HTML + JavaScript. Use `-o /dev/null` to drop the body when you only want headers

### Housekeeping

The VM clock drifted again (`WHEN: Tue Dec 08` on the 13th). Fix with chrony.
