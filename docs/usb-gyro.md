# USB gyro

Section 8 of the [TemuCore setup guide](../README.md). Previous: [networking](networking.md).

---

## 8. USB gyro (Arduino Nano RP2040 Connect)

The CM5-HMI-BOX-B has **no IMU**, so WPILib's `OnboardIMU` has nothing to read on a TemuCore.
(On a real SystemCore, `OnboardIMU` reads through a closed vendor library, so a USB device
can't simply be plugged in behind it.) We use an Arduino Nano RP2040 Connect, which has an
onboard LSM6DSOX 6-axis IMU, as a stand-in gyro.

**Firmware, bridge service, and install steps live in a separate repo:
[temucore-gyro](https://github.com/Team9567/temucore-gyro).** Summary of the design:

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
- **Robot code ([2027_tank](../../2027_tank))**: the drivetrain uses a small gyro interface
  with three implementations:
  - `OnboardIMU` on a real SystemCore
  - the NetworkTables gyro on a TemuCore
  - a simulated gyro on the desktop

  So the same robot code runs on all three targets.

**Interface between the bridge and the robot code** (see
[`NetworkTablesGyro.java`](../../2027_tank/src/main/java/first/robot/subsystems/gyro/NetworkTablesGyro.java)):

| Topic | Type | Meaning |
| --- | --- | --- |
| `/TemuCoreGyro/yawDegrees` | double | Robot yaw in degrees, counterclockwise-positive, published at 50 Hz or faster |

If the topic stops updating for 0.25 s, the robot code raises a Driver Station alert and holds
the last heading. In the robot code, `Robot.Constants.kUseTemuCoreGyro` picks the source:
`true` on a TemuCore, `false` on a real SystemCore.

Install on the TemuCore, in short (full steps in the
[temucore-gyro README](https://github.com/Team9567/temucore-gyro#install)):

1. Flash the firmware to the Nano and plug it into a USB port on the box.
2. `sudo mount -o remount,rw /`, then install the udev rule and the bridge service.
3. `sudo systemctl enable --now temucore-gyro.service`.
4. Check that the gyro topics update in AdvantageScope / OutlineViewer while you rotate
   the robot.

> The LSM6DSOX has no magnetometer, so yaw drifts slowly (on the order of degrees per
> minute after bias calibration). That's fine for a match-length autonomous and teleop
> practice. Keep the robot still for the first few seconds after power-on while the
> firmware calibrates.
