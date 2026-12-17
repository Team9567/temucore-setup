# On-device configuration and verification

Sections 5–6 of the [TemuCore setup guide](../README.md). Previous:
[flashing and first boot](flashing.md). Next: [networking](networking.md).

---

## 5. On-device configuration

Everything in this section is run **on the TemuCore** over SSH.

[`install.sh`](../install.sh) does this whole section, plus
[section 7.1](networking.md#71-wired-peripheral-network-on-eth0-verified); see
[Quick install](../README.md#quick-install). The steps below do the same by hand.

The commands below install files from this repo, so copy it to the box first. From this repo
on your machine:

```bash
tar -c etc fragments install.sh | ssh systemcore@robot.local 'mkdir -p temucore-setup && tar -x -C temucore-setup'
```

Then, on the TemuCore, `cd ~/temucore-setup` before running the commands below.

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

**Mount unit.** Install
[`etc/systemd/system/home-systemcore-logs.mount`](../etc/systemd/system/home-systemcore-logs.mount)
as `/etc/systemd/system/home-systemcore-logs.mount`. The file name must match the mount path,
with `/` replaced by `-`:

```bash
sudo install -m 644 etc/systemd/system/home-systemcore-logs.mount /etc/systemd/system/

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
add the rule in
[`etc/udev/rules.d/70-can-interface-names.rules`](../etc/udev/rules.d/70-can-interface-names.rules)
as the only active line. For example:

```bash
R=/etc/udev/rules.d/70-can-interface-names.rules
sudo cp -n "$R" "$R.orig-temucore"                          # keep the original
sudo sed -i -E '/^[[:space:]]*(#|$)/! s/^/#/' "$R"          # comment out every active line
sudo tee -a "$R" < etc/udev/rules.d/70-can-interface-names.rules > /dev/null
```

This gives the MCP2515 on SPI1 chip-select 0 the name `can_s0`.

### 5.4 Override the CAN bus service

The Limelight `limelight_canbusprocess.service` expects the real SystemCore's CAN hardware.
The drop-in
[`etc/systemd/system/limelight_canbusprocess.service.d/override.conf`](../etc/systemd/system/limelight_canbusprocess.service.d/override.conf)
replaces its start command so that it:

- brings up the MCP2515 as `can_s0` at 1 Mbit/s with interrupt coalescing
  (fewer interrupts per CAN frame), and
- creates **virtual** `can_s1`–`can_s4` interfaces so software expecting all five SystemCore
  buses still starts. Nothing physical is connected to them.

```bash
sudo install -D -m 644 etc/systemd/system/limelight_canbusprocess.service.d/override.conf \
    /etc/systemd/system/limelight_canbusprocess.service.d/override.conf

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

Then, from your development machine, in your robot project (for example
[2027_tank](../../2027_tank)):

```bash
./gradlew deploy
```

The deploy should find `robot.local` (team 9567 is set in the robot project's
`.wpilib/wpilib_preferences.json`) and start the robot program. Connect the Driver Station to
`robot.local` and check that the CAN motor controllers on `can_s0` respond.
