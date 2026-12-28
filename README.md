# Desktop Drift

Drive a tiny car across your macOS desktop using AirPods head tracking, an open AirPods case, or your keyboard.

**[Download DesktopDrift.zip (latest release)](https://github.com/peterfnau1/DeskCar/releases/latest/download/DesktopDrift.zip)**

Desktop Drift lives in the menu bar (car icon) and draws a click-through car on top of your desktop. It works across multiple monitors and does not add a Dock icon.

## Features

- **AirPods steering:** tilt your head, or an open AirPods case, left and right to steer. Nod forward to accelerate and tilt back to brake or reverse. For case steering, turn off Automatic Ear Detection.
- **Recenter hotkey:** press **⌃⌥R** (Control + Option + R) from any app to re-zero the AirPods center. A quick ring pulses around the car to confirm. Also available as **Recenter AirPods** in the menu.
- **Drift Mode:** toggle it in the menu. Lower sideways grip lets the rear slide out in fast turns, with darker skid marks and tire smoke while sliding.
- **Keyboard driving:** arrow keys or WASD (needs Accessibility permission for global keys).
- **Auto-Cruise Demo:** the car drives itself.
- **Speeds:** **Chill**, **Sport**, and **Plaid**, modeled on Tesla drive modes. Plaid is the fastest.
- **Car styles:** Orange Model Y (default), Sports Red, Cyber Silver, Rally Blue, Drift Yellow, Stealth Black, Dark Gray Sportage.
- **Sizes:** Small, Medium, Large.
- **Tire tracks** that fade over time.
- **Multi-monitor:** the car drives across all connected displays.
- **Multiplayer QR Code:** choose **Multiplayer QR Code…** in the menu bar. A small floating window shows a QR code and a local link. Friends on the same Wi-Fi (or your hotspot) scan it with their phone camera and get a touch controller: analog steering on the left, **GAS**, **REV / BRAKE**, and **DRIFT** on the right, plus car style, speed, and respawn. Each phone spawns its own car on your desktop, with a small name badge (P2, P3, or a short name they type). Up to 8 guests can drive at once, and cars bump each other instead of passing through. Closing the QR window keeps hosting on; use **Stop Hosting** or **Stop Multiplayer** to end it. If macOS asks, allow **Local Network** so phones can reach Desktop Drift.
- **Check for Updates:** choose **Check for Updates…** in the menu bar. Desktop Drift compares this copy with the latest GitHub Release and, if a newer version is available, can download `DesktopDrift.zip`, replace the app, and relaunch.
- **Universal app:** runs on Apple Silicon and Intel Macs (macOS 14 or later).

## Install

1. Download and unzip `DesktopDrift.zip`.
2. Drag **Desktop Drift.app** to your Applications folder.
3. The app is ad-hoc signed, not notarized, so the first launch may be blocked. Right-click **Desktop Drift.app** and choose **Open**, or open **System Settings › Privacy & Security** and click **Open Anyway**.
4. If macOS asks, allow **Motion & Fitness** so Desktop Drift can read AirPods motion.
5. If macOS asks while hosting multiplayer, allow **Local Network** so nearby phones can open the controller page.
6. Optional: to drive with the keyboard while other apps are in front, allow Desktop Drift under **System Settings › Privacy & Security › Accessibility**. You can also use **Allow Keyboard Access…** in the Desktop Drift menu.

Quit from the menu bar icon with **Quit Desktop Drift**.

To install a later version, open the Desktop Drift menu and choose **Check for Updates…**. If Desktop Drift is already current, it says so. If a newer GitHub Release exists, choose **Update & Relaunch**. The first copy that includes this menu is 1.2.0, so older DeskCar downloads still need one manual install of that release. The updater can replace either `Desktop Drift.app` or an older `DeskCar.app`.

## Build from source

Requires the Xcode Command Line Tools.

```sh
./build.sh
open "build/Desktop Drift.app"
```

`build.sh` builds a universal (arm64 + x86_64) app in `build/`.

## License

MIT. See [LICENSE](LICENSE).
