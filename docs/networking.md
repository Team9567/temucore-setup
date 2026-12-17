# Networking and SystemCore parity

Section 7 of the [TemuCore setup guide](../README.md). Previous:
[on-device configuration](on-device-setup.md). Next: [USB gyro](usb-gyro.md).

---

## 7. Networking and SystemCore parity

Sections marked "(verified)" have been done on a TemuCore. ⚠️ The rest are unverified: check
whether the Limelight image already does each one (for example in its web UI at
`http://172.30.0.1`) before doing it by hand.

### 7.1 Wired peripheral network on `eth0` (verified)

A real SystemCore is a DHCP *client* on Ethernet: the robot radio (VH-109) runs DHCP and
gives it `10.TE.AM.2`. A TemuCore can't compete, so it never has a VH-109. It uses its own
Wi-Fi access point for the Driver Station, and **the CM5 itself serves the robot network on
`eth0`** for wired peripherals such as a Limelight. This is a deliberate difference from a real
SystemCore.

[`install.sh`](../install.sh) does steps 1–5 below. To do them by hand, run the commands on the
TemuCore from your copy of this repo (see [section 5](on-device-setup.md#5-on-device-configuration)).

Address plan for team 9567:

| Address | Use |
| --- | --- |
| `10.95.67.2` | The CM5 (static, set in `/etc/dhcpcd.conf`) |
| `10.95.67.11` | Limelight (static, set in the Limelight's own UI) |
| `10.95.67.3`–`.199` | Other static devices |
| `10.95.67.200`–`.249` | DHCP pool |

Peripherals get `10.95.67.2` as their gateway, and the CM5 routes between `wlan0` and
`eth0`. So a laptop on the robot Wi-Fi (`172.30.0.x`, gateway `172.30.0.1`) can open
`http://10.95.67.11:5801` directly.

**1. Static address with no gateway.** In `/etc/dhcpcd.conf`, the `eth0` block should be the
one in [`fragments/dhcpcd.conf.eth0`](../fragments/dhcpcd.conf.eth0): `interface eth0` with
`static ip_address=10.95.67.2/24` and `static domain_name_servers=8.8.8.8 8.8.4.4`. Replace any
existing `interface eth0` block with it, or append it if there is none.

Don't add a `static routers=` line: with no radio there's no `10.95.67.1`, and that line would
add a default route to nowhere whenever a cable is plugged in.

**2. DHCP server.** This is a third dnsmasq instance, separate from Limelight's USB
(`/etc/dnsmasq.conf`) and Wi-Fi (`/etc/dnsmasqwifi.conf`) ones, so those files stay untouched.
Its config is [`etc/dnsmasqeth.conf`](../etc/dnsmasqeth.conf) and its unit is
[`etc/systemd/system/temucore_dnsmasqeth.service`](../etc/systemd/system/temucore_dnsmasqeth.service):

```bash
sudo install -m 644 etc/dnsmasqeth.conf /etc/
sudo install -m 644 etc/systemd/system/temucore_dnsmasqeth.service /etc/systemd/system/
```

The config uses `bind-dynamic` (not `bind-interfaces`) so dnsmasq starts even when `eth0` has
no cable or address, and keeps its leases in `/run/dnsmasq-eth0.leases` (`/run` is tmpfs, so
it's always writable).

**3. Routing between Wi-Fi and Ethernet.** Docker on the image sets the firewall's FORWARD
policy to DROP. The unit
[`etc/systemd/system/temucore-forward.service`](../etc/systemd/system/temucore-forward.service)
turns on forwarding and allows `wlan0` ⇄ `eth0` in the `DOCKER-USER` chain, which Docker leaves
for user rules:

```bash
sudo install -m 644 etc/systemd/system/temucore-forward.service /etc/systemd/system/
```

**4. mDNS across subnets.** mDNS names like `limelight.local` don't cross from `eth0` to
`wlan0` on their own. In `/etc/avahi/avahi-daemon.conf`, under `[reflector]`, set:

```ini
enable-reflector=yes
```

**5. Enable and check:**

```bash
sudo systemctl daemon-reload
sudo systemctl enable --now temucore_dnsmasqeth.service temucore-forward.service
sudo systemctl restart avahi-daemon
sudo iptables -S DOCKER-USER        # two ACCEPT rules, wlan0<->eth0
cat /run/dnsmasq-eth0.leases        # DHCP clients, once something is plugged in
```

### 7.2 Wi-Fi access point (verified)

The image runs a Wi-Fi access point at **`172.30.0.1/24`** and hands out `172.30.0.x`
addresses. This is standard SystemCore behavior, which is why the web UI locks it.
GradleRIO's SystemCore deploy target tries these addresses after `robot.local`:
`172.30.0.1` (Wi-Fi) and `172.26.0.1` / `172.27.0.1` (USB). So `./gradlew deploy` and the Driver
Station work over the robot's Wi-Fi with no extra setup.

### 7.3 Clock

Logs are timestamped, so the clock matters. The Driver Station syncs robot time when it
connects. If the HMI box has an RTC battery, `timedatectl` should show a sensible time even
before a DS connects. If it doesn't, expect a wrong clock until the DS connects.

### 7.4 Robot log location

Check that the WPILib `DataLogManager` / Limelight logging on this image actually writes
under `/home/systemcore/logs`, so that logs land on the NVMe. If it writes elsewhere, point
the mount at that directory instead (and rename the `.mount` unit to match).
