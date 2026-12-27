# DeskCar

Drive a tiny car across your macOS desktop using AirPods head tracking, an open AirPods case, or your keyboard.

**[Download DeskCar.zip (latest release)](https://github.com/peterfnau1/DeskCar/releases/latest/download/DeskCar.zip)**

DeskCar lives in the menu bar (car icon) and draws a click-through car on top of your desktop. It works across multiple monitors and does not add a Dock icon.

## Features

- **AirPods steering:** tilt your head, or an open AirPods case, left and right to steer. Nod forward to accelerate and tilt back to brake or reverse. For case steering, turn off Automatic Ear Detection.
- **Recenter hotkey:** press **⌃⌥R** (Control + Option + R) from any app to re-zero the AirPods center. A quick ring pulses around the car to confirm. Also available as **Recenter AirPods** in the menu.
- **Drift Mode:** toggle it in the menu. Lower sideways grip lets the rear slide out in fast turns, with darker skid marks and tire smoke while sliding.
- **Keyboard driving:** arrow keys or WASD (needs Accessibility permission for global keys).
- **Auto-Cruise Demo:** the car drives itself.
- **Speeds:** **Chill**, **Sport**, and **Plaid**, modeled on Tesla drive modes. Plaid is the fastest.
- **Car styles:** Orange Model Y (default), Sports Red, Cyber Silver, Rally Blue, Drift Yellow, Stealth Black.
- **Sizes:** Small, Medium, Large.
- **Tire tracks** that fade over time.
- **Multi-monitor:** the car drives across all connected displays.
- **Universal app:** runs on Apple Silicon and Intel Macs (macOS 14 or later).

## Install

1. Download and unzip `DeskCar.zip`.
2. Drag **DeskCar.app** to your Applications folder.
3. The app is ad-hoc signed, not notarized, so the first launch may be blocked. Right-click **DeskCar.app** and choose **Open**, or open **System Settings › Privacy & Security** and click **Open Anyway**.
4. If macOS asks, allow **Motion & Fitness** so DeskCar can read AirPods motion.
5. Optional: to drive with the keyboard while other apps are in front, allow DeskCar under **System Settings › Privacy & Security › Accessibility**. You can also use **Allow Keyboard Access…** in the DeskCar menu.

Quit from the menu bar icon with **Quit DeskCar**.

## Build from source

Requires the Xcode Command Line Tools.

```sh
./build.sh
open build/DeskCar.app
```

`build.sh` builds a universal (arm64 + x86_64) app in `build/`.

## License

MIT. See [LICENSE](LICENSE).
