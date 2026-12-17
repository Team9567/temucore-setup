# TemuCore: Waveshare CM5-HMI-BOX-B as a Stand-in SystemCore

This guide turns a Waveshare CM5-HMI-BOX-B (Raspberry Pi Compute Module 5 inside) into a
"TemuCore": a box that runs the Limelight SystemCore beta image well enough to deploy and
run 2027 WPILib robot code, such as [2027_tank](../2027_tank).

> **Legend**
> - Steps with no marker have been done on real hardware.
> - ⚠️ **Unverified** marks steps that should bring it closer to a real SystemCore but
>   haven't been confirmed on a TemuCore yet. Remove the marker once you've confirmed one.

---

## Contents

1. [What you need](#1-what-you-need)
2. [Flash the eMMC](docs/flashing.md#2-flash-the-emmc) (download the image, write it, reflash with a newer one)
3. [Edit the boot configuration](docs/flashing.md#3-edit-the-boot-configuration)
4. [First boot and SSH](docs/flashing.md#4-first-boot-and-ssh)
5. [On-device configuration](docs/on-device-setup.md#5-on-device-configuration)
6. [Verify](docs/on-device-setup.md#6-verify)
7. [Networking and SystemCore parity](docs/networking.md#7-networking-and-systemcore-parity)
8. [USB gyro (Arduino Nano RP2040 Connect)](docs/usb-gyro.md#8-usb-gyro-arduino-nano-rp2040-connect)
9. [Known differences from a real SystemCore](#9-known-differences-from-a-real-systemcore)
10. [Troubleshooting](#10-troubleshooting)

## Repository layout

The `etc/` tree mirrors the device: each file there is installed at the same path under `/`
on the TemuCore. Files the image already owns are only edited, never replaced, so their
changes live in `fragments/` instead.

| Path | What |
| --- | --- |
| [`docs/`](docs) | Sections 2–8 of the guide |
| [`etc/systemd/system/home-systemcore-logs.mount`](etc/systemd/system/home-systemcore-logs.mount) | Mounts the NVMe log drive ([5.2](docs/on-device-setup.md#52-format-and-mount-the-nvme-log-drive)) |
| [`etc/udev/rules.d/70-can-interface-names.rules`](etc/udev/rules.d/70-can-interface-names.rules) | The one active line of the CAN naming rule ([5.3](docs/on-device-setup.md#53-name-the-can-interface-can_s0)) |
| [`etc/systemd/system/limelight_canbusprocess.service.d/override.conf`](etc/systemd/system/limelight_canbusprocess.service.d/override.conf) | CAN bus service drop-in ([5.4](docs/on-device-setup.md#54-override-the-can-bus-service)) |
| [`etc/dnsmasqeth.conf`](etc/dnsmasqeth.conf) | DHCP server config for `eth0` ([7.1](docs/networking.md#71-wired-peripheral-network-on-eth0-verified)) |
| [`etc/systemd/system/temucore_dnsmasqeth.service`](etc/systemd/system/temucore_dnsmasqeth.service) | Runs that DHCP server ([7.1](docs/networking.md#71-wired-peripheral-network-on-eth0-verified)) |
| [`etc/systemd/system/temucore-forward.service`](etc/systemd/system/temucore-forward.service) | Routes between `wlan0` and `eth0` ([7.1](docs/networking.md#71-wired-peripheral-network-on-eth0-verified)) |
| [`fragments/boot.txt.append`](fragments/boot.txt.append) | Lines to append to the boot configuration ([3.2](docs/flashing.md#32-add-the-temucore-entries)) |
| [`fragments/dhcpcd.conf.eth0`](fragments/dhcpcd.conf.eth0) | The `eth0` block for `/etc/dhcpcd.conf` ([7.1](docs/networking.md#71-wired-peripheral-network-on-eth0-verified)) |
| [`install.sh`](install.sh) | Runs on the TemuCore and does sections 5 and 7.1 |

The USB gyro's firmware and bridge service are a separate repo,
[temucore-gyro](https://github.com/Team9567/temucore-gyro).

## Quick install

After flashing, editing the boot configuration and first boot (sections 2–4), copy this repo to
the box and run [`install.sh`](install.sh) there. It does everything in
[section 5](docs/on-device-setup.md#5-on-device-configuration) and
[section 7.1](docs/networking.md#71-wired-peripheral-network-on-eth0-verified):

```bash
# On your machine, from this repo: copy it to ~/temucore-setup on the box, then log in.
tar -c etc fragments install.sh | ssh systemcore@robot.local 'mkdir -p temucore-setup && tar -x -C temucore-setup'
ssh systemcore@robot.local

# On the TemuCore:
cd temucore-setup
sudo ./install.sh                             # everything except formatting the NVMe
sudo ./install.sh --format-nvme /dev/nvme0n1  # also format the NVMe (erases it!), first time only
sudo reboot
```

`install.sh` is safe to run again. It runs `mount -o remount,rw /` first, skips anything that's
already done, and backs up each file it changes to `<file>.orig-temucore` (keeping the first
backup if one exists). It only formats the NVMe when you pass `--format-nvme`, and it skips that
if the drive already has a `systemcore-logs` partition. Run `./install.sh --help` for details.
Then check the box with [section 6](docs/on-device-setup.md#6-verify).

---

## 1. What you need

| Item | Notes |
| --- | --- |
| Waveshare CM5-HMI-BOX-B | CM5 with **32 GB eMMC**, plus an M.2 M-Key NVMe SSD (256 GB here) |
| Limelight SystemCore CM5 beta image | e.g. `limelightsystemcorebetacm5.img`, from [Limelight's releases](https://github.com/LimelightVision/systemcore-os-public/releases); see [step 2.1](docs/flashing.md#21-download-the-image) |
| USB-C cable | Used for both flashing and power |
| Ethernet cable | For first boot / SSH |
| Host computer | Linux or Windows (instructions for both below) |
| (Optional) Arduino Nano RP2040 Connect | Stands in for the SystemCore's onboard IMU; see [section 8](docs/usb-gyro.md#8-usb-gyro-arduino-nano-rp2040-connect) |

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

## 9. Known differences from a real SystemCore

| Feature | Real SystemCore | TemuCore |
| --- | --- | --- |
| CAN buses | 5 physical (`can_s0`–`can_s4`) | **1 physical** (`can_s0`). `can_s1`–`can_s4` are virtual, so devices assigned to them silently do nothing |
| Onboard IMU | Yes (`OnboardIMU`) | **No.** Use the USB gyro ([section 8](docs/usb-gyro.md#8-usb-gyro-arduino-nano-rp2040-connect)) |
| Smart I/O / GPIO ports | Yes | No |
| Battery voltage sensing | Measured from robot power input | ⚠️ Unverified; `RobotController.getBatteryVoltage()` may be meaningless |
| Power input | Robot 12 V via the PDH | USB-C / box DC input. Check Waveshare's input-voltage spec before wiring it to a robot battery |
| Log storage | Onboard | NVMe SSD at `/home/systemcore/logs` |
| Robot network (Ethernet) | DHCP client; the VH-109 radio assigns `10.TE.AM.2` | **DHCP server** for wired peripherals: static `10.95.67.2`, pool `.200`–`.249` ([section 7.1](docs/networking.md#71-wired-peripheral-network-on-eth0-verified)) |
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
