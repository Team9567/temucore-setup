# TemuCore: Waveshare CM5-HMI-BOX-B as a Stand-in SystemCore

This guide turns a Waveshare CM5-HMI-BOX-B (Raspberry Pi Compute Module 5 inside) into a
"TemuCore": a box that runs the Limelight SystemCore beta image well enough to deploy and
run 2027 WPILib robot code from this project.

> **Legend**
> - Steps with no marker have been done on real hardware.
> - ⚠️ **Unverified** marks steps that should bring it closer to a real SystemCore but
>   haven't been confirmed on a TemuCore yet. Remove the marker once you've confirmed one.

---

## Contents

1. [What you need](#1-what-you-need)
2. [Flash the eMMC](#2-flash-the-emmc)
3. [Edit the boot configuration](#3-edit-the-boot-configuration)
4. [First boot and SSH](#4-first-boot-and-ssh)
5. [On-device configuration](#5-on-device-configuration)
6. [Verify](#6-verify)
7. [Networking and SystemCore parity](#7-networking-and-systemcore-parity)
8. [USB gyro (Arduino Nano RP2040 Connect)](#8-usb-gyro-arduino-nano-rp2040-connect)
9. [Known differences from a real SystemCore](#9-known-differences-from-a-real-systemcore)
10. [Troubleshooting](#10-troubleshooting)

---

## 1. What you need

| Item | Notes |
| --- | --- |
| Waveshare CM5-HMI-BOX-B | CM5 with **32 GB eMMC**, plus an M.2 M-Key NVMe SSD (256 GB here) |
| Limelight SystemCore CM5 beta image | e.g. `limelightsystemcorebetacm5.img` |
| USB-C cable | Used for both flashing and power |
| Ethernet cable | For first boot / SSH |
| Host computer | Linux or Windows (instructions for both below) |
| (Optional) Arduino Nano RP2040 Connect | Stands in for the SystemCore's onboard IMU; see [section 8](#8-usb-gyro-arduino-nano-rp2040-connect) |

Default credentials on the image:

| Setting | Value |
| --- | --- |
| Hostname | `robot.local` |
| Username | `systemcore` |
| Password | `systemcore` |

> Don't change the `systemcore` password. GradleRIO deploys with the default
> credentials, the same as on a real SystemCore. If you want key-based SSH for yourself,
> add your key to `~/.ssh/authorized_keys` instead.

---

## 2. Flash the eMMC

### 2.1 Put the CM5 into USB boot mode

1. Unplug all power from the box.
2. **Hold the BOOT button** and plug the box's USB-C port into the host computer.
3. Release BOOT once it's plugged in.

### 2.2 Expose the eMMC as a USB drive with `rpiboot`

The CM5 needs the **mass-storage-gadget64** payload. The older `msd` payload is for CM3/CM4.

**Linux**

```bash
sudo apt install git libusb-1.0-0-dev pkg-config build-essential
git clone --depth=1 https://github.com/raspberrypi/usbboot
cd usbboot
make
sudo ./rpiboot -d mass-storage-gadget64
```

**Windows**

1. Install `rpiboot_setup.exe` from the
   [raspberrypi/usbboot releases](https://github.com/raspberrypi/usbboot/releases).
2. From the Start menu, run **"rpiboot-CM4-CM5 - Mass Storage Gadget"**.

After a few seconds, the eMMC and the NVMe SSD both show up as drives on the host.

### 2.3 Identify the eMMC (not the NVMe!)

Two new drives appear. Write the image to the **~32 GB** one, the eMMC. The **~256 GB**
one is the NVMe SSD, which becomes the log drive in [step 5.2](#52-format-and-mount-the-nvme-log-drive).

**Linux**

```bash
lsblk -o NAME,SIZE,MODEL,TRAN,MOUNTPOINTS
```

Find the ~29 GB device (`/dev/sdX` from here on). **Replace `sdX` in every command below**
with that device. Getting it wrong can erase your host's own disk.

### 2.4 Write the image

**Linux**

Unmount any partitions the desktop auto-mounted, then write the image:

```bash
sudo umount /dev/sdX?* 2>/dev/null
sudo dd if=./limelightsystemcorebetacm5.img of=/dev/sdX bs=4M status=progress conv=fsync
sync
```

**Windows**

Use [Raspberry Pi Imager](https://www.raspberrypi.com/software/) (**Choose OS → Use custom**)
or [balenaEtcher](https://etcher.balena.io/). Select the ~32 GB drive as the target.
In Raspberry Pi Imager, **skip the "OS customisation" prompt**: it's meant for Raspberry Pi
OS and may break the Limelight image.

---

## 3. Edit the boot configuration

These settings turn on the Waveshare board's CAN controller and the NVMe slot, and silence
the buzzer. They also remove the CAN entries for the real SystemCore hardware.

**Option A: from the host (Linux)**, while the eMMC is still exposed by `rpiboot`:

1. After `dd`, have the host re-read the new partition table: `sudo partprobe /dev/sdX`
   (or unplug, hold BOOT, replug, and re-run `rpiboot`).
2. Mount the **second partition** (`/dev/sdX2`) and open `boot.txt` in an editor.

> ⚠️ **Unverified:** on a stock Raspberry Pi image these settings go in `config.txt` on the
> *first* (FAT, `bootfs`) partition. The Limelight image appears to use `boot.txt` on the
> second partition instead. Check which file actually contains `dtoverlay=` lines before
> editing.

**Option B: on the device**, if your host can't mount the partition (for example on
Windows when it's ext4): boot first ([section 4](#4-first-boot-and-ssh)), SSH in, run
`sudo mount -o remount,rw /` (the boot partition may need the same `remount,rw`), and edit
the same file there. Then reboot.

### 3.1 Remove the existing CAN entries

Comment out (`#`) or delete every existing line that sets up CAN (`dtoverlay=` lines that
mention `can`, `mcp251x`, `mcp2515`, `mcp251xfd`, and so on). Those lines are for the real
SystemCore's CAN hardware.

### 3.2 Add the TemuCore entries

```ini
# Enable SPI1 and Waveshare onboard isolated MCP2515 CAN (16 MHz crystal, INT on GPIO 17)
dtoverlay=spi1-1cs
dtoverlay=mcp2515,spi1-0,oscillator=16000000,interrupt=17

# Enable PCIe for the M.2 M-Key NVMe SSD
dtparam=pciex1

# Silence Waveshare CM5-HMI-BOX-B active-low buzzer on GPIO7
gpio=7=op,dh
```

Save the file and unmount the partition (`sudo umount /dev/sdX2`) before unplugging.

---

## 4. First boot and SSH

1. Unplug the USB-C cable.
2. Connect Ethernet from the box to your network (or straight to your laptop).
3. Plug the USB-C cable back in **without** holding BOOT. The box boots from the eMMC.
4. Wait about a minute, then:

```bash
ssh systemcore@robot.local     # password: systemcore
```

If `robot.local` doesn't resolve, find the box's IP on your router or with
`arp -a` / `nmap -sn <your-subnet>`, and SSH to that IP instead.

Once the box's Wi-Fi access point is up, you can skip Ethernet entirely. Join its Wi-Fi and
use `ssh systemcore@172.30.0.1`. After [section 7.1](#71-wired-peripheral-network-on-eth0-verified),
`eth0` is the robot's own peripheral network (static `10.95.67.2`), so the box is no longer
reachable over Ethernet from a home LAN.

---

## 5. On-device configuration

Everything in this section is run **on the TemuCore** over SSH.

### 5.1 Make the root filesystem writable

If creating or editing a file under `/etc` fails with "Read-only file system", run:

```bash
sudo mount -o remount,rw /
```

(Check with `findmnt -no OPTIONS /`. On the current image `/` came up read-write after a
reboot, but older notes said it mounts read-only, so the command is kept here in case.)

### 5.2 Format and mount the NVMe log drive

Here the NVMe SSD stores logs under `/home/systemcore/logs`.

**One-time format.** ⚠️ This erases the SSD. Check the device name first with `lsblk`.
It's normally `nvme0n1`.

```bash
lsblk -o NAME,SIZE,MODEL
echo ',,L' | sudo sfdisk --label gpt /dev/nvme0n1     # one partition, whole disk
sudo mkfs.ext4 -L systemcore-logs /dev/nvme0n1p1
```

The label `systemcore-logs` is what the mount unit below looks for.

**Mount unit.** Create `/etc/systemd/system/home-systemcore-logs.mount`. The file name
must match the mount path, with `/` replaced by `-`:

```bash
sudo tee /etc/systemd/system/home-systemcore-logs.mount > /dev/null << 'EOF'
[Unit]
Description=Mount NVMe SSD for SystemCore Logs
Before=local-fs.target

[Mount]
What=/dev/disk/by-label/systemcore-logs
Where=/home/systemcore/logs
Type=ext4
Options=defaults,noatime,nofail

[Install]
WantedBy=multi-user.target
EOF

sudo systemctl daemon-reload
sudo systemctl enable --now home-systemcore-logs.mount
sudo chown systemcore:systemcore /home/systemcore/logs
```

`nofail` lets the box still boot if the SSD is missing or broken. Logs then go to the eMMC.

> If `/home/systemcore/logs` already holds files, mounting over it hides them. Move them
> somewhere else first if you want to keep them.

### 5.3 Name the CAN interface `can_s0`

WPILib's `CANPort.CAN_S0` expects a network interface called `can_s0`. Edit
`/etc/udev/rules.d/70-can-interface-names.rules`, **comment out every existing line**, and
add this as the only active line:

```udev
SUBSYSTEM=="net", ACTION=="add", KERNELS=="spi1.0", NAME="can_s0"
```

This gives the MCP2515 on SPI1 chip-select 0 the name `can_s0`.

### 5.4 Override the CAN bus service

The Limelight `limelight_canbusprocess.service` expects the real SystemCore's CAN hardware.
This drop-in replaces its start command so that it:

- brings up the MCP2515 as `can_s0` at 1 Mbit/s with interrupt coalescing
  (fewer interrupts per CAN frame), and
- creates **virtual** `can_s1`–`can_s4` interfaces so software expecting all five SystemCore
  buses still starts. Nothing physical is connected to them.

```bash
sudo mkdir -p /etc/systemd/system/limelight_canbusprocess.service.d
sudo tee /etc/systemd/system/limelight_canbusprocess.service.d/override.conf > /dev/null << 'EOF'
[Service]
ExecStart=
ExecStart=/bin/bash -c '\
  for i in 1 2 3 4 5; do ip link show can_s0 >/dev/null 2>&1 && break; sleep 0.2; done && \
  ip link set can_s0 down && \
  ip link set can_s0 type can bitrate 1000000 && \
  ethtool -G can_s0 rx 32 tx 8 2>/dev/null || true; \
  ethtool -C can_s0 rx-frames-irq 16 rx-usecs-irq 500 2>/dev/null || true; \
  ip link set can_s0 txqueuelen 1000 && \
  ip link set can_s0 up && \
  modprobe vcan 2>/dev/null || true; \
  for idx in 1 2 3 4; do \
    ip link show can_s$idx >/dev/null 2>&1 || ip link add dev can_s$idx type vcan; \
    ip link set up can_s$idx; \
  done && \
  modprobe robot_heartbeat 2>/dev/null || true; \
  modprobe i2c-dev 2>/dev/null || true'
EOF

sudo systemctl daemon-reload
```

### 5.5 Reboot

```bash
sudo reboot
```

---

## 6. Verify

After the reboot, SSH back in and check each piece:

```bash
# Boot config took effect
dmesg | grep -iE 'mcp251|spi1'           # MCP2515 probed on spi1.0
lsblk | grep nvme                         # NVMe SSD visible

# CAN
ip -details link show can_s0              # state UP, bitrate 1000000
ip link show | grep can_s                 # can_s0 (real) + can_s1..can_s4 (vcan)
systemctl status limelight_canbusprocess.service

# Log drive
findmnt /home/systemcore/logs             # /dev/nvme0n1p1 ext4
```

Then, from your development machine, in this project:

```bash
./gradlew deploy
```

The deploy should find `robot.local` (team 9567 is set in `.wpilib/wpilib_preferences.json`)
and start the robot program. Connect the Driver Station to `robot.local` and check that
the CAN motor controllers on `can_s0` respond.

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

**1. Static address with no gateway.** In `/etc/dhcpcd.conf`, the `eth0` block should be:

```text
interface eth0
static ip_address=10.95.67.2/24
static domain_name_servers=8.8.8.8 8.8.4.4
```

Don't add a `static routers=` line: with no radio there's no `10.95.67.1`, and that line would
add a default route to nowhere whenever a cable is plugged in.

**2. DHCP server.** This is a third dnsmasq instance, separate from Limelight's USB
(`/etc/dnsmasq.conf`) and Wi-Fi (`/etc/dnsmasqwifi.conf`) ones, so those files stay untouched:

```bash
sudo tee /etc/dnsmasqeth.conf > /dev/null << 'EOF'
interface=eth0
# bind-dynamic (not bind-interfaces) so dnsmasq starts even when eth0 has no cable/address.
bind-dynamic
port=0
dhcp-range=eth0,10.95.67.200,10.95.67.249,255.255.255.0,1h
dhcp-option=eth0,option:router,10.95.67.2
dhcp-option=eth0,option:dns-server
# /run is tmpfs, so it's always writable.
dhcp-leasefile=/run/dnsmasq-eth0.leases
EOF

sudo tee /etc/systemd/system/temucore_dnsmasqeth.service > /dev/null << 'EOF'
[Unit]
Description=TemuCore DHCP server for wired peripherals (eth0)
After=network.target
StartLimitIntervalSec=0

[Service]
ExecStart=/usr/sbin/dnsmasq --conf-file=/etc/dnsmasqeth.conf -k
Restart=always
RestartSec=1s

[Install]
WantedBy=multi-user.target
EOF
```

**3. Routing between Wi-Fi and Ethernet.** Docker on the image sets the firewall's FORWARD
policy to DROP. This unit turns on forwarding and allows `wlan0` ⇄ `eth0` in the
`DOCKER-USER` chain, which Docker leaves for user rules:

```bash
sudo tee /etc/systemd/system/temucore-forward.service > /dev/null << 'EOF'
[Unit]
Description=TemuCore: route between Wi-Fi clients (wlan0) and wired peripherals (eth0)
After=docker.service network.target

[Service]
Type=oneshot
RemainAfterExit=yes
ExecStart=/bin/sh -c '\
  sysctl -q -w net.ipv4.ip_forward=1; \
  iptables -N DOCKER-USER 2>/dev/null || true; \
  iptables -C FORWARD -j DOCKER-USER 2>/dev/null || iptables -I FORWARD -j DOCKER-USER; \
  iptables -C DOCKER-USER -i wlan0 -o eth0 -j ACCEPT 2>/dev/null || iptables -I DOCKER-USER -i wlan0 -o eth0 -j ACCEPT; \
  iptables -C DOCKER-USER -i eth0 -o wlan0 -j ACCEPT 2>/dev/null || iptables -I DOCKER-USER -i eth0 -o wlan0 -j ACCEPT'

[Install]
WantedBy=multi-user.target
EOF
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

---

## 8. USB gyro (Arduino Nano RP2040 Connect)

The CM5-HMI-BOX-B has **no IMU**, so WPILib's `OnboardIMU` has nothing to read on a TemuCore.
(On a real SystemCore, `OnboardIMU` reads through a closed vendor library, so a USB device
can't simply be plugged in behind it.) We use an Arduino Nano RP2040 Connect, which has an
onboard LSM6DSOX 6-axis IMU, as a stand-in gyro.

**Firmware, bridge service, and install steps live in a separate repo:
`temucore-gyro` (not yet created; add the link here).** Summary of the design:

```
Nano RP2040 Connect ──USB serial──▶ temucore-gyro bridge (systemd) ──NetworkTables──▶ robot code
  (gyro bias calibration,             (on the TemuCore; reads                 (NetworkTablesGyro behind
   yaw integration)                    /dev/temucore-gyro)                     a common Gyro interface)
```

- **Arduino firmware**: calibrates gyro bias at rest on startup, integrates yaw on the
  board at a fixed rate, and streams yaw, rate, and a timestamp over USB serial.
- **Bridge service**: a systemd service on the TemuCore. It opens a stable device path
  (via a udev rule matching the Nano's USB VID/PID from `lsusb`), connects to the robot
  program's NetworkTables server on `localhost`, and publishes the gyro data. No reset
  channel is needed: odometry only uses changes in yaw.
- **Robot code (this repo)**: the drivetrain uses a small gyro interface with three
  implementations:
  - `OnboardIMU` on a real SystemCore
  - the NetworkTables gyro on a TemuCore
  - a simulated gyro on the desktop

  So the same robot code runs on all three targets.

**Interface between the bridge and the robot code** (see `NetworkTablesGyro.java`):

| Topic | Type | Meaning |
| --- | --- | --- |
| `/TemuCoreGyro/yawDegrees` | double | Robot yaw in degrees, counterclockwise-positive, published at 50 Hz or faster |

If the topic stops updating for 0.25 s, the robot code raises a Driver Station alert and holds
the last heading. In the robot code, `Robot.Constants.kUseTemuCoreGyro` picks the source:
`true` on a TemuCore, `false` on a real SystemCore.

Install on the TemuCore, in short (full steps in the `temucore-gyro` repo):

1. Flash the firmware to the Nano and plug it into a USB port on the box.
2. `sudo mount -o remount,rw /`, then install the udev rule and the bridge service.
3. `sudo systemctl enable --now temucore-gyro.service`.
4. Check that the gyro topics update in AdvantageScope / OutlineViewer while you rotate
   the robot.

> The LSM6DSOX has no magnetometer, so yaw drifts slowly (on the order of degrees per
> minute after bias calibration). That's fine for a match-length autonomous and teleop
> practice. Keep the robot still for the first few seconds after power-on while the
> firmware calibrates.

---

## 9. Known differences from a real SystemCore

| Feature | Real SystemCore | TemuCore |
| --- | --- | --- |
| CAN buses | 5 physical (`can_s0`–`can_s4`) | **1 physical** (`can_s0`). `can_s1`–`can_s4` are virtual, so devices assigned to them silently do nothing |
| Onboard IMU | Yes (`OnboardIMU`) | **No.** Use the USB gyro ([section 8](#8-usb-gyro-arduino-nano-rp2040-connect)) |
| Smart I/O / GPIO ports | Yes | No |
| Battery voltage sensing | Measured from robot power input | ⚠️ Unverified; `RobotController.getBatteryVoltage()` may be meaningless |
| Power input | Robot 12 V via the PDH | USB-C / box DC input. Check Waveshare's input-voltage spec before wiring it to a robot battery |
| Log storage | Onboard | NVMe SSD at `/home/systemcore/logs` |
| Robot network (Ethernet) | DHCP client; the VH-109 radio assigns `10.TE.AM.2` | **DHCP server** for wired peripherals: static `10.95.67.2`, pool `.200`–`.249` ([section 7.1](#71-wired-peripheral-network-on-eth0-verified)) |
| Driver Station link | VH-109 radio | The CM5's own Wi-Fi access point at `172.30.0.1` |
| Display | Status LEDs / small display | HMI touchscreen (unused by robot code) |

---

## 10. Troubleshooting

| Symptom | Likely cause / fix |
| --- | --- |
| `rpiboot` waits forever | BOOT wasn't held while plugging in, or the cable is power-only. Try another USB-C cable/port |
| Host shows only one new drive | NVMe not visible in USB mode; only the eMMC matters for flashing |
| `can_s0` missing | Boot config not applied (check `dmesg \| grep mcp`), or the udev rule didn't match: `udevadm info /sys/class/net/<iface>` should show `spi1.0` |
| `can_s0` exists but is DOWN | Check `journalctl -u limelight_canbusprocess.service` |
| CAN devices don't respond | Bus termination (120 Ω at each end), CAN-H/L swapped, or a bitrate other than 1 Mbit/s |
| "Read-only file system" errors | Run `sudo mount -o remount,rw /` (needed again after every reboot) |
| `robot.local` not found | mDNS blocked on your network; use the IP address directly |
| Buzzer screams on boot | The `gpio=7=op,dh` line is missing or in the wrong boot file |
