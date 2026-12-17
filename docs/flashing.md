# Flashing, boot configuration and first boot

Sections 2–4 of the [TemuCore setup guide](../README.md). Next:
[on-device configuration](on-device-setup.md).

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
one is the NVMe SSD, which becomes the log drive in [step 5.2](on-device-setup.md#52-format-and-mount-the-nvme-log-drive).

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
