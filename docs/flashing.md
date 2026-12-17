# Flashing, boot configuration and first boot

Sections 2–4 of the [TemuCore setup guide](../README.md). Next:
[on-device configuration](on-device-setup.md).

---

## 2. Flash the eMMC

### 2.1 Download the image

Limelight publishes SystemCore OS images on the
[systemcore-os-public releases page](https://github.com/LimelightVision/systemcore-os-public/releases).
Downloading them means agreeing to the [Limelight EULA](https://docs.limelightvision.io/eula).
The [README there](https://github.com/LimelightVision/systemcore-os-public#readme) is the
changelog. Read the notes for the release you pick.

Each release has several files. A TemuCore needs only one: the **Beta CM5 eMMC image**,
`limelightsystemcorebetacm5-<version>.zip`. This TemuCore runs the beta image.

| File | Use it? |
| --- | --- |
| `limelightsystemcorebetacm5-<version>.zip` | **Yes.** Full system image for the eMMC |
| `limelightsystemcorebetacm5-usb-<version>.zip` | No: the variant for units that boot from a USB drive |
| `limelightsystemcorebeta-<version>.llupdate`, `...-usb-...llupdate` | No: over-the-air update payloads for the web UI (see [2.6](#26-reflash-with-a-newer-image)) |
| `limelightsystemcorecm5-<version>.zip` (alpha releases) | No: alpha builds are for the original Alpha hardware |
| `systemcorebeta-aarch64-toolchain.tar.gz`, `systemcorebetalinux.tar.xz` | No: cross-compilation toolchain and Linux sources |

**Match the WPILib version.** Limelight's rule is that `Year.Major` must match across the
image, WPILib and the Driver Station. For example, a `2027.1.x` image goes with WPILib
`2027.1.x`. Some release notes also name a minimum WPILib alpha. Check the robot project's
GradleRIO version (the `org.wpilib.GradleRIO` plugin in `build.gradle`) against the release
before flashing. [2027_tank](../../2027_tank) uses `2027.0.0-alpha-8`, so it pairs with the
`2027.0.0` images, the newest being
[Beta 18](https://github.com/LimelightVision/systemcore-os-public/releases/tag/limelightosr-2027.0.0-beta18-252)
(`limelightsystemcorebetacm5-limelightosr-2027.0.0-beta18.zip`), until it moves to WPILib `2027.1`.

The zip holds a single raw disk image, `limelightsystemcorebetacm5.img` (about 2.3 GB). For
example, for Beta 18 (tag `limelightosr-2027.0.0-beta18-252`). For another release, take the tag
and zip name from its release page:

**Linux**

```bash
TAG=limelightosr-2027.0.0-beta18-252
ZIP=limelightsystemcorebetacm5-limelightosr-2027.0.0-beta18.zip
curl -LO "https://github.com/LimelightVision/systemcore-os-public/releases/download/$TAG/$ZIP"
unzip "$ZIP"                  # extracts limelightsystemcorebetacm5.img
```

**Windows**

Download the zip from the release page in a browser, then right-click it and choose
**Extract All** to get `limelightsystemcorebetacm5.img`.

> Limelight's README says new images must be flashed with its Hardware Manager or the web UI's
> OTA update. That applies to real SystemCore hardware. A TemuCore is flashed over USB with
> `rpiboot` instead (below), which is how this box was set up.

### 2.2 Put the CM5 into USB boot mode

1. Unplug all power from the box.
2. **Hold the BOOT button** and plug the box's USB-C port into the host computer.
3. Release BOOT once it's plugged in.

### 2.3 Expose the eMMC as a USB drive with `rpiboot`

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

### 2.4 Identify the eMMC (not the NVMe!)

Two new drives appear. Write the image to the **~32 GB** one, the eMMC. The **~256 GB**
one is the NVMe SSD, which becomes the log drive in [step 5.2](on-device-setup.md#52-format-and-mount-the-nvme-log-drive).

**Linux**

```bash
lsblk -o NAME,SIZE,MODEL,TRAN,MOUNTPOINTS
```

Find the ~29 GB device (`/dev/sdX` from here on). **Replace `sdX` in every command below**
with that device. Getting it wrong can erase your host's own disk.

### 2.5 Write the image

**Linux**

Unmount any partitions the desktop auto-mounted, then write the image:

```bash
sudo umount /dev/sdX?* 2>/dev/null
sudo dd if=./limelightsystemcorebetacm5.img of=/dev/sdX bs=4M status=progress conv=fsync
sync
```

To skip extracting the image, stream it straight out of the zip instead:

```bash
unzip -p limelightsystemcorebetacm5-*.zip | sudo dd of=/dev/sdX bs=4M status=progress conv=fsync
sync
```

**Windows**

Use [Raspberry Pi Imager](https://www.raspberrypi.com/software/) (**Choose OS → Use custom**)
or [balenaEtcher](https://etcher.balena.io/), and choose the extracted
`limelightsystemcorebetacm5.img`. Select the ~32 GB drive as the target.
In Raspberry Pi Imager, **skip the "OS customisation" prompt**: it's meant for Raspberry Pi
OS and may break the Limelight image.

### 2.6 Reflash with a newer image

To move an existing TemuCore to a newer image, flash it the same way: download
([2.1](#21-download-the-image)), boot into USB mode ([2.2](#22-put-the-cm5-into-usb-boot-mode)),
expose the eMMC with `rpiboot` ([2.3](#23-expose-the-emmc-as-a-usb-drive-with-rpiboot)) and write
the image ([2.4](#24-identify-the-emmc-not-the-nvme), [2.5](#25-write-the-image)).

Writing the image replaces everything on the eMMC, so afterwards:

1. Redo the boot configuration ([section 3](#3-edit-the-boot-configuration)) and first boot
   ([section 4](#4-first-boot-and-ssh)). If `ssh` warns that the host key changed, remove the
   old key with `ssh-keygen -R robot.local` (and `ssh-keygen -R 172.30.0.1`).
2. Copy this repo to the box and run `sudo ./install.sh` again, **without** `--format-nvme`
   (see [Quick install](../README.md#quick-install)). The NVMe isn't touched by flashing, so it
   still holds the `systemcore-logs` partition and your old logs.
3. Reinstall the USB gyro's udev rule and bridge service (`deploy/deploy.sh` in
   [temucore-gyro](https://github.com/Team9567/temucore-gyro#install)). The Nano keeps its firmware.
4. Deploy the robot code again, with a WPILib version that matches the new image.

> ⚠️ **Unverified:** a real SystemCore can also be updated in place by uploading the
> `limelightsystemcorebeta-<version>.llupdate` file in the web UI's settings tab (OTA). Nobody
> has tried that on a TemuCore. It may undo the boot configuration and the `/etc` changes, or
> fail on the different hardware, so reflash over USB instead.

---

## 3. Edit the boot configuration

These settings turn on the Waveshare board's CAN controller and the NVMe slot, and silence
the buzzer. They also remove the CAN entries for the real SystemCore hardware.
`install.sh` doesn't do this section.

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

Append the contents of [`fragments/boot.txt.append`](../fragments/boot.txt.append) to the end
of the file. It sets up SPI1 and the Waveshare onboard isolated MCP2515 CAN controller (16 MHz
crystal, INT on GPIO 17), enables PCIe for the M.2 M-Key NVMe SSD, and silences the
CM5-HMI-BOX-B's active-low buzzer on GPIO7 (`gpio=7=op,dh`). For example, from this repo, with the
partition mounted at `/mnt`:

```bash
sudo tee -a /mnt/boot.txt < fragments/boot.txt.append > /dev/null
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
use `ssh systemcore@172.30.0.1`. After [section 7.1](networking.md#71-wired-peripheral-network-on-eth0-verified),
`eth0` is the robot's own peripheral network (static `10.95.67.2`), so the box is no longer
reachable over Ethernet from a home LAN.
