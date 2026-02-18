# 🇧🇩 WAVE WiFi রাউটার এজেন্ট — সেটআপ গাইড (বাংলা)
# PuTTY + WinSCP দিয়ে সম্পূর্ণ ইনস্টলেশন

---

## 📦 আগে যা যা লাগবে

| জিনিস | বিবরণ |
|-------|-------|
| **OpenWrt রাউটার** | রাউটারে OpenWrt 21.02+ ফার্মওয়্যার ফ্ল্যাশ করা থাকতে হবে |
| **NoDogSplash** | Captive portal (রাউটারে আগে থেকে থাকতে পারে) |
| **PuTTY** | আপনার PC তে (SSH টার্মিনাল) |
| **WinSCP** | আপনার PC তে (ফাইল ট্রান্সফার) |
| **WAVE WiFi সার্ভার** | Render.com এ deploy করা থাকতে হবে |

---

## ধাপ ১: Super Admin Panel এ রাউটার রেজিস্টার করুন

1. ব্রাউজারে যান: `https://your-wave-wifi.onrender.com/super-admin/login`
2. Super Admin দিয়ে login করুন
3. **Routers** → **Add Router** ক্লিক করুন
4. রাউটারের **MAC Address** দিন (ফরম্যাট: `AA:BB:CC:DD:EE:FF`)
5. একটা **শক্তিশালী পাসওয়ার্ড** দিন

> 📝 **এই ৩টা জিনিস নোট করে রাখুন:**
> - Server URL: `https://your-wave-wifi.onrender.com`
> - Router MAC: `AA:BB:CC:DD:EE:FF`
> - Router Password: `আপনার দেওয়া পাসওয়ার্ড`

### রাউটারের MAC Address কিভাবে বের করবেন?
> PuTTY দিয়ে রাউটারে ঢুকে এই command দিন:
> ```
> cat /sys/class/net/br-lan/address
> ```
> যেটা দেখাবে সেটাই MAC address।

---

## ধাপ ২: WinSCP দিয়ে রাউটারে কানেক্ট করুন

1. **WinSCP** খুলুন
2. এইভাবে ফিল্ড পূরণ করুন:

| ফিল্ড | মান |
|--------|-----|
| File protocol | **SCP** |
| Host name | **192.168.1.1** (রাউটারের IP) |
| Port | **22** |
| User name | **root** |
| Password | রাউটারের root পাসওয়ার্ড |

3. **Login** চাপুন
4. প্রথমবার একটা warning আসবে — **Yes** চাপুন

> ⚠️ **কানেক্ট হচ্ছে না?** PuTTY দিয়ে রাউটারে ঢুকে SSH enable করুন:
> LuCI (ব্রাউজারে `192.168.1.1`) → **System** → **Administration** → **SSH Access** → **Enable**

---

## ধাপ ৩: WinSCP দিয়ে ফোল্ডার তৈরি করুন

WinSCP এর **ডান পাশে** রাউটারের ফাইল সিস্টেম দেখাবে।

1. ডান পাশে address bar এ `/etc` লিখে Enter দিন
2. `/etc` ফোল্ডারে ডান ক্লিক → **New** → **Directory**
3. নাম দিন: `wave-agent` → **OK**
4. `wave-agent` ফোল্ডারে ডাবল ক্লিক করে ঢুকুন
5. আবার ডান ক্লিক → **New** → **Directory**
6. নাম দিন: `lib` → **OK**

> এখন আপনার রাউটারে এই structure আছে:
> ```
> /etc/wave-agent/
> └── lib/
> ```

---

## ধাপ ৪: WinSCP দিয়ে ফাইল আপলোড করুন

### বাম পাশে (আপনার PC):
আপনার PC তে `WAVE-WiFi-main/router_agent/` ফোল্ডারে যান

### ডান পাশে (রাউটার):
`/etc/wave-agent/` এ থাকুন

### এখন যা যা কপি করবেন:

#### ৪.১ — মূল ফাইলগুলো → `/etc/wave-agent/`

বাম পাশ থেকে এই ফাইলগুলো **ড্র্যাগ করে ডান পাশে ছাড়ুন**:

| PC থেকে (বাম পাশ) | রাউটারে কোথায় যাবে (ডান পাশ) |
|---|----|
| `config.conf` | `/etc/wave-agent/config.conf` |
| `agent.sh` | `/etc/wave-agent/agent.sh` |
| `watchdog.sh` | `/etc/wave-agent/watchdog.sh` |

#### ৪.২ — lib ফাইলগুলো → `/etc/wave-agent/lib/`

1. ডান পাশে `lib` ফোল্ডারে ডাবল ক্লিক করে ঢুকুন (`/etc/wave-agent/lib/`)
2. বাম পাশে `router_agent/lib/` ফোল্ডারে যান
3. **সব `.sh` ফাইল সিলেক্ট করুন** এবং ড্র্যাগ করে ডান পাশে ছাড়ুন:

| ফাইল | কাজ |
|------|-----|
| `auth.sh` | সার্ভারে login |
| `db.sh` | লোকাল ডাটাবেস |
| `nds.sh` | NoDogSplash কন্ট্রোল |
| `commands.sh` | কমান্ড execute |
| `bandwidth.sh` | ব্যান্ডউইথ মনিটরিং |
| `active_users.sh` | কানেক্টেড ইউজার |
| `speed_limit.sh` | স্পিড লিমিট |
| `whitelist.sh` | সার্ভার ডোমেইন whitelist (নতুন) |

#### ৪.৩ — init.d সার্ভিস → `/etc/init.d/`

1. ডান পাশে address bar এ `/etc/init.d` লিখে Enter দিন
2. বাম পাশে `router_agent/init.d/` ফোল্ডারে যান
3. `wave-agent` ফাইল ড্র্যাগ করে ডান পাশে ছাড়ুন

> এখন সব ফাইল আপলোড হয়ে গেছে! ✅

---

## ধাপ ৫: PuTTY দিয়ে রাউটারে কানেক্ট করুন

1. **PuTTY** খুলুন
2. এইভাবে ফিল্ড পূরণ করুন:

| ফিল্ড | মান |
|--------|-----|
| Host Name | **192.168.1.1** |
| Port | **22** |
| Connection type | **SSH** |

3. **Open** চাপুন
4. login as: **root** লিখুন → Enter
5. Password দিন → Enter

> এখন আপনি রাউটারের terminal এ আছেন।

---

## ধাপ ৬: PuTTY তে Dependencies Install করুন

একটা একটা করে এই কমান্ডগুলো লিখে Enter দিন:

```bash
opkg update
```

```bash
opkg install curl jq sqlite3-cli nftables
```

> ⚠️ **NoDogSplash install না থাকলে:**
> ```bash
> opkg install nodogsplash
> ```

---

## ধাপ ৭: PuTTY তে Permissions সেট করুন

এই কমান্ডগুলো একটা একটা করে দিন:

```bash
chmod +x /etc/wave-agent/agent.sh
```

```bash
chmod +x /etc/wave-agent/watchdog.sh
```

```bash
chmod +x /etc/wave-agent/lib/*.sh
```

```bash
chmod +x /etc/init.d/wave-agent
```

---

## ধাপ ৮: config.conf এডিট করুন (PuTTY তে)

এই কমান্ড দিন:

```bash
vi /etc/wave-agent/config.conf
```

**vi এডিটর দিয়ে এডিট করার নিয়ম:**
1. কীবোর্ডে `i` চাপুন (Insert mode)
2. Arrow key দিয়ে যে লাইনে যেতে চান সেখানে যান
3. আপনার তথ্য দিন:

```bash
SERVER_URL="https://your-wave-wifi.onrender.com"    ← আপনার Render URL
ROUTER_ID="AA:BB:CC:DD:EE:FF"                       ← ধাপ ১ এ নোট করা MAC
ROUTER_SECRET="your-password-here"                   ← ধাপ ১ এ দেওয়া পাসওয়ার্ড
WAN_IFACE="pppoe-wan"                                ← নিচে দেখুন কিভাবে বের করবেন
WHITELIST_INTERVAL=300                               ← সার্ভার IP চেক (৫ মিনিট পর পর)
```

4. **ESC** চাপুন
5. `:wq` লিখুন → **Enter** (সেভ করে বের হবে)

### WAN Interface কিভাবে বের করবেন?

```bash
ip link show
```

এটা চালালে সব interface এর লিস্ট আসবে। সাধারণত যে নামগুলো হয়:

| ISP টাইপ | WAN Interface |
|----------|---------------|
| PPPoE (BTCL, Link3 ইত্যাদি) | `pppoe-wan` |
| DHCP / Static IP | `eth0.2` বা `wan` |
| 4G/USB Modem | `wwan0` |

> 💡 **WinSCP দিয়েও এডিট করতে পারেন:**
> WinSCP তে `/etc/wave-agent/config.conf` এ ডাবল ক্লিক করলে Notepad দিয়ে খুলবে। এডিট করে সেভ করলেই হবে — এটা সবচেয়ে সহজ!

---

## ধাপ ৯: NoDogSplash কনফিগার করুন (PuTTY তে)

```bash
vi /etc/config/nodogsplash
```

পুরো ফাইলটা মুছে নিচের কনটেন্ট দিন:

```
config nodogsplash
    option enabled '1'
    option fwhook_enabled '1'
    option gatewayinterface 'br-lan'
    option maxclients '250'
    option preauthidletimeout '30'
    option authidletimeout '120'
    option sessiontimeout '1200'
    option checkinterval '600'
    list authenticated_users 'allow all'
    list users_to_router 'allow tcp port 22'
    list users_to_router 'allow tcp port 23'
    list users_to_router 'allow tcp port 53'
    list users_to_router 'allow udp port 53'
    list users_to_router 'allow udp port 67'
    list users_to_router 'allow tcp port 80'
```

> ⚠️ **গুরুত্বপূর্ণ:**
> - `redirecturl` বা `gatewayname` দেওয়ার **দরকার নেই** — wave-agent নিজেই splash.html বানিয়ে redirect handle করে
> - `preauthenticated_users` দেওয়ার **দরকার নেই** — wave-agent নিজেই IP resolve করে NDS-এ যোগ করে দেয়

সেভ করে বের হওয়ার পর NoDogSplash restart করুন:

```bash
/etc/init.d/nodogsplash restart
```

---

## ধাপ ১০: Watchdog Cron সেটআপ করুন (PuTTY তে)

এটা করলে agent কখনো মরে গেলে নিজে নিজে চালু হবে:

```bash
crontab -e
```

vi খুলবে। `i` চাপুন, তারপর এই লাইনটা যোগ করুন:

```
*/1 * * * * /etc/wave-agent/watchdog.sh
```

ESC → `:wq` → Enter

---

## ধাপ ১১: Agent চালু করুন! 🚀 (PuTTY তে)

```bash
/etc/init.d/wave-agent enable
```

```bash
/etc/init.d/wave-agent start
```

---

## ধাপ ১২: চেক করুন কাজ করছে কিনা (PuTTY তে)

```bash
tail -f /tmp/wave-agent.log
```

### ✅ সব ঠিক থাকলে এরকম দেখাবে:

```
========================================
[AGENT] WAVE Agent starting at Mon Feb 17 17:30:00 UTC 2026
[AGENT] Router ID: AA:BB:CC:DD:EE:FF
[AGENT] Server: https://your-wave-wifi.onrender.com
========================================
[DB] Database initialized at /etc/wave-agent/sessions.db
[AGENT] NoDogSplash is running
[AUTH] Authenticated successfully
[RECOVERY] No sessions to recover
[AGENT] Setting up server domain whitelist...
[whitelist] Added your-wave-wifi.onrender.com to NDS walled garden
[whitelist] Server your-wave-wifi.onrender.com whitelisted (2 IPs)
[AGENT] Entering main loop (poll: 2s)
```

> 💡 **`whitelist` মেসেজ:** এটা মানে সার্ভারের IP ঠিকমতো whitelist হয়েছে — captive portal সার্ভারে কানেক্ট করতে পারবে।

### ❌ সমস্যা হলে:

| Log এ যা দেখাচ্ছে | সমস্যা কী | সমাধান |
|---|---|---|
| `[AUTH] Connection failed` | সার্ভারে কানেক্ট হচ্ছে না | `config.conf` এ SERVER_URL চেক করুন। রাউটারে ইন্টারনেট আছে কিনা চেক করুন: `ping google.com` |
| `[AUTH] Failed: Invalid router credentials` | MAC বা পাসওয়ার্ড ভুল | Super Admin panel এ রাউটারের MAC আর পাসওয়ার্ড মিলিয়ে দেখুন |
| `Waiting for NoDogSplash...` | NoDogSplash চলছে না | `opkg install nodogsplash` তারপর `/etc/init.d/nodogsplash start` |
| `[whitelist] WARNING: Could not resolve` | DNS সমস্যা | রাউটারে ইন্টারনেট আছে কিনা চেক করুন: `nslookup your-wave-wifi.onrender.com` |
| `jq: not found` | jq install হয়নি | `opkg install jq` |
| `sqlite3: not found` | sqlite3 install হয়নি | `opkg install sqlite3-cli` |
| `curl: not found` | curl install হয়নি | `opkg install curl` |

**Log দেখা বন্ধ করতে:** `Ctrl + C` চাপুন

---

## 🔄 পরবর্তীতে কাজে আসবে

### Agent বন্ধ করতে:
```bash
/etc/init.d/wave-agent stop
```

### Agent আবার চালু করতে:
```bash
/etc/init.d/wave-agent start
```

### Agent restart করতে:
```bash
/etc/init.d/wave-agent restart
```

### Log দেখতে:
```bash
tail -f /tmp/wave-agent.log
```

### Agent চলছে কিনা চেক করতে:
```bash
ps | grep agent
```

### Config পরিবর্তন করলে:
WinSCP দিয়ে `/etc/wave-agent/config.conf` এডিট করুন, তারপর PuTTY তে:
```bash
/etc/init.d/wave-agent restart
```

---

## 📋 চেকলিস্ট (সব হয়ে গেছে কিনা দেখুন)

- [ ] Super Admin এ রাউটার রেজিস্টার করেছি
- [ ] WinSCP দিয়ে সব ফাইল আপলোড করেছি (`whitelist.sh` সহ)
- [ ] PuTTY দিয়ে dependencies install করেছি (`curl jq sqlite3-cli nftables`)
- [ ] Permissions সেট করেছি (`chmod +x`)
- [ ] `config.conf` এডিট করেছি (SERVER_URL, ROUTER_ID, ROUTER_SECRET, WAN_IFACE)
- [ ] NoDogSplash কনফিগার করেছি (redirecturl)
- [ ] Cron watchdog সেটআপ করেছি
- [ ] Agent চালু করেছি (`enable` + `start`)
- [ ] Log চেক করেছি — "Authenticated successfully" + "whitelist" দেখাচ্ছে

**সব টিক হলে সেটআপ কমপ্লিট!** 🎉

---

## 🆕 নতুন ফিচার (v2)

### সার্ভার ডোমেইন Whitelist
Agent নিজে নিজে সার্ভারের IP detect করে NoDogSplash এ whitelist করে দেয়। ফলে captive portal পেজ সবসময় সার্ভারে কানেক্ট করতে পারে — আপনাকে আলাদা কিছু করতে হবে না!

- প্রতি ৫ মিনিটে IP চেক করে
- IP বদলালে (Render redeploy হলে) নিজে update করে
- `config.conf` এ `WHITELIST_INTERVAL=300` দিয়ে সময় পরিবর্তন করা যায়

### ভাউচার Connecting পেজ
ভাউচার submit এর পর "Connecting to WAVE WiFi..." পেজ দেখায়। রাউটার TRUST command execute করার পর:
- পেজ নিজে থেকে "✅ সংযোগ সফল!" দেখায়
- ২ সেকেন্ড পর captive portal নিজে বন্ধ হয়ে যায়
- ইউজারকে আর কিছু করতে হয় না!

### Plan কেনায় Telegram Notification
কেউ plan কিনলে Telegram bot এ পূর্ণ বিবরণ পাবেন:
- Client MAC ও IP
- Plan নাম ও validity
- Amount, Method, TrxID
