# Microproject: Slate camera in Google Meet (Waterfox)

- [[Slate]], [[NixOS]], [[libcamera]], [[PipeWire]], [[Waterfox]]

## Goal

Google Meet in Flatpak Waterfox on Slate (Surface Go 3) shows live video from the **front** camera (and ideally allows switching to the back camera without breaking the stream).

## What currently works

- Slate is updated to NixOS `27.05.20261209.a349d4b`, kernel `7.3.10` (linux-surface via `hardware.microsoft-surface.kernelVersion = "stable"`). Sleep works.
- Kernel brings up all camera hardware: `ov5693` (front), `ov8865` (back), `ov7251` (IR), `dw9719` VCM, `ipu3_cio2 0000:00:14.3`, `ipu3_imgu 0000:00:05.0`, firmware loaded, 14 `/dev/video*` + 10 `/dev/v4l-subdev*` + 2 `/dev/media*`.
- `cam -l` lists both cameras: back `\_SB_.PCI0.I2C2.CAMR`, front `\_SB_.PCI0.I2C4.CAMF`. With `LIBCAMERA_IPA_CONFIG_PATH=/etc/libcamera/ipa`, both tuning YAMLs (`ov5693.yaml`, `ov8865.yaml`) load.
- Standalone libcamera capture works for **both** cameras at 1280x720 NV12, ~30 fps:
  - `LIBCAMERA_IPA_CONFIG_PATH=/etc/libcamera/ipa cam -c 2 -C3 --file=/tmp/front-#.bin` (front)
  - `LIBCAMERA_IPA_CONFIG_PATH=/etc/libcamera/ipa cam -c 1 -C3 --file=/tmp/back-#.bin` (back)
- PipeWire / WirePlumber expose two libcamera video sources (`Built-in Back Camera`, `Built-in Front Camera`; front is default `*`). Portal reports `IsCameraPresent = true`.
- Flatpak "Camera" app (GNOME Snapshot?) displays both feeds correctly. **Weird**: back camera output is mirrored horizontally — unknown whether app or driver/orientation property.
- Waterfox now **enumerates** cameras in Meet and granted the portal permission prompt. But **no image from either camera** in Meet. Front LED flashes briefly when enabled, then nothing. Reloading Meet / turning camera off and on / switching back↔front did not help.

## Relevant intel

### Hardware / kernel
- Surface Go 3 IPU3: **one** ImgU (`ipu3-imgu 0000:00:05.0`), 3 sensors, CIO2 `0000:00:14.3`. Only one camera can stream at a time.
- Kernel bumped 6.19.8 → 7.3.10 via nixos-hardware commit `59f3954e` (`flake.lock` updated). Custom `hosts/slate/patches/surface-ipu3-cameras.patch` deleted: both of its fixes (`dw9719` `i2c_device_id` table; `ov8865_s_stream` mode reconfigure) are upstream in mainline 7.3.
- `hosts/slate/hardware.nix`: custom `boot.kernelPackages` block removed, replaced with `hardware.microsoft-surface.kernelVersion = "stable";`.
- `boot.kernelParams` includes `acpi_enforce_resources=lax` + i915 params; nixos-hardware's `mem_sleep_default=deep` (`mkDefault`) is currently overridden by our plain list assignment.
- Kernel 7.3 warning: `video device 'ipu3-imgu 0 input' does not implement .link_validate(), driver bug!` (appears harmless).

### Userspace / config
- `hosts/slate/default.nix`: `environment.sessionVariables` changed from obsolete `LIBCAMERA_IPA_TUNING_DIR` → `LIBCAMERA_IPA_CONFIG_PATH = "/etc/libcamera/ipa";`. **Persistent change is not yet rebuilt into Slate's system generation** — live user-manager env was set via `systemctl --user set-environment` and `pipewire`/`wireplumber` restarted.
- Tuning files: `/etc/libcamera/ipa/ipu3/{ov5693,ov8865}.yaml` (sources in `hosts/slate/libcamera/`). Essentially `uncalibrated.yaml` from libcamera 0.8.0 minus `Ccm`. Warnings: `Failed to parse 'colourGains' parameter`, `No gains curve defined`, `ERROR AgcMeanLuminance ... Effective exposure value is 0` (libcamera software IPA bug; affects image quality, not enumeration).
- libcamera version `0.8.0`; PipeWire `1.x`; `xdg-desktop-portal 1.22.1` + `xdg-desktop-portal-gtk` active (no `-wlr`).
- Waterfox: Flatpak `net.waterfox.waterfox`, version `153.1.0` (upstream Gecko 153, Aug 2026). Flatpak perms include `devices=all`, `xdg-run/pipewire-0`, `wayland`. `flatpak permissions devices camera` shows only `org.gnome.Snapshot yes` — no Waterfox denial.
- **Key pref**: upstream Firefox ships `media.webrtc.camera.allow-pipewire = false` (Fedora patches it true). Added `/home/tau/.var/app/net.waterfox.waterfox/.waterfox/rwup8bhf.default-release/user.js` with `user_pref("media.webrtc.camera.allow-pipewire", true);`. Without it, Meet saw zero cameras. Waterfox was restarted after adding it.
- If a portal denial ever appears: `flatpak permission-remove devices camera net.waterfox.waterfox`.
- Useful commands:
  - `wpctl status` (Video → Sources), `wpctl inspect <id>`
  - `pw-cli ls Node | awk '/object.serial/{s=$0} /Built-in (Back|Front) Camera/{print s; print}'` (serial ≠ wpctl id)
  - `dbus-send --print-reply --dest=org.freedesktop.portal.Desktop /org/freedesktop/portal/desktop org.freedesktop.DBus.Properties.Get string:"org.freedesktop.portal.Camera" string:"IsCameraPresent"`
  - `journalctl --user --since "30 minutes ago" --no-pager | grep -iE "camera|libcamera|pipewire|wireplumber|portal"`
  - `journalctl -k --since "30 minutes ago" --no-pager | grep -iE "ipu3|ov5693|ov8865|dw9719|cio2"`
- Reference docs: `~/10_PROJECTS/nixOS/camera_validation.md` (6.19.8-era investigation), Jan Grulich blog "When Your Webcam Doesn't Work: Solving Firefox and PipeWire Issues" (jgrulich.cz/tag/pipewire/), `~/10_PROJECTS/nixOS/hosts/slate/default.nix`, `hardware.nix`.

### Log errors seen during Meet switching
- `wireplumber`: `ERROR MediaDevice media_device.cpp:848 /dev/media1[ipu3-imgu]: Failed to setup link 'ipu3-imgu 0'[3] -> 'ipu3-imgu 0 viewfinder'[0]: Device or resource busy`
- `pipewire`: `port_set_param(Format) failed: Device or resource busy` → `Format negotiation failed (-16)`; on 832x480: `params Buffers: Invalid argument` (stride 832 vs 854) → `alloc buffers: Invalid argument (-22)`; `pw.node: (waterfox-bin-84) running -> error (error changing node state: Input/output error)`
- These point to single-ImgU contention when switching cameras (overlapping streams), but do **not** explain why a fresh Meet page with front already selected still shows no frames.

## What we tried

1. Built Slate closure on Tower with 7.3.10 kernel (`--option build-dir /cache/nix-build`, `cores 40`, `max-jobs 40`), copied to Slate (`nix copy --to ssh://slate`), activated with `nix-env --set` + `switch-to-configuration switch`, rebooted. Note: `/cache/tmp` is `1777` so Nix rejects it as `build-dir`; `/cache/nix-build` (0755) works. First activation had `flatpak-repo.service` fail on transient DNS (harmless, Flathub already registered).
2. Diagnosed initial "Meet sees no camera" as Waterfox PipeWire pref being false; added `user.js` pref → Meet now prompts and lists devices.
3. Fixed `LIBCAMERA_IPA_CONFIG_PATH` live + restarted pipewire/wireplumber → tuning YAMLs load, `cam -l` clean.
4. Verified both cameras capture standalone via `cam`.
5. In Meet: opened fresh page (remembered front camera), camera off/on, switched to back, camera off/on → **no image from either**, front LED flashes. GNOME Camera app shows both feeds fine, so issue is isolated to Waterfox/Meet (or portal→Waterfox PipeWire stream handling).

## Where next

1. **Isolate Waterfox vs Meet**: open a plain `getUserMedia` test page in Waterfox (`https://mozilla.github.io/webrtc-landing/gum_test.html`), and check `about:webrtc` / site permissions for `meet.google.com` (`permissions.default.camera`, per-site camera allow/block).
2. **Capture full logs during a live Meet attempt**:
   - `MOZ_LOG="MediaManager:5,CamerasParent:5,CamerasChild:5,VideoEngine:5,webrtc_trace:5"` from a fresh Waterfox launch
   - `dbus-monitor --session` (portal Camera `OpenDevice` / `AccessCamera` calls)
   - `pw-mon` (PipeWire node/link/format negotiation)
   - `journalctl --user -f` filtered for pipewire/wireplumber/portal
3. **Check portal/PipeWire policy**: try WirePlumber config `wireplumber.profiles.main = { monitor.v4l2 = disabled; monitor.libcamera = optional; }` in `~/.config/wireplumber/wireplumber.conf.d/99-libcamera.conf`, restart pipewire/wireplumber + Waterfox (Jan Grulich's recommendation for V4L2/Libcamera races).
4. **Single-ImgU contention workarounds**: expose only one camera source (hide back camera in WirePlumber) or rename front description so it sorts first (`Built-in A Front Camera`). IPU3 cannot run two streams concurrently, so exposing two nodes to WebRTC is inherently fragile.
5. **Format/stride**: investigate 832x480 stride 832 vs 854 `Invalid argument` in PipeWire negotiation; test forcing 640x480 or 1280x720 via WirePlumber node properties.
6. **Mirrored back camera**: check `wpctl inspect` for `api.libcamera.rotation` / `node.description`, libcamera `-o rot180`/`mirror` orientation, and whether GNOME Camera app applies its own transform.
7. **IPA quality**: `AgcMeanLuminance Effective exposure value is 0` is a known libcamera 0.8.0 software-IPA bug; compare custom YAML vs stock `uncalibrated.yaml`, or watch for newer libcamera.
8. **Persist config**: rebuild Slate generation from Tower once settled so `LIBCAMERA_IPA_CONFIG_PATH` is baked into the system (currently live-only).

## Resolution (2026-12-26)

- **Root cause**: WirePlumber defaults libcamera nodes to `node.pause-on-idle = false` with a 5s `session.suspend-timeout-seconds`. Google Meet opens the camera at `640x360`, then ~90ms later switches to `640x480`. Because the node stayed `idle` (never paused/suspended), `spa-libcamera` reconfigured while active and transitioned `idle -> running` without restarting capture (`pw-top` showed both nodes `running` with 0us busy / zero frames). That same 5s `idle` hold also caused `-16 Device or resource busy` on front↔back switches.
- **Fix**: Added WirePlumber rule `99-libcamera-idle` for `~libcamera_input.*` setting `node.pause-on-idle = true` and `session.suspend-timeout-seconds = 0.01` (live in `~/.config/wireplumber/wireplumber.conf.d/99-libcamera-idle.conf` on Slate, and declaratively in `nixOS_config/hosts/slate/default.nix` via `services.pipewire.wireplumber.extraConfig."99-libcamera-idle"`).
- **Verified**: Front camera works live in Google Meet in Flatpak Waterfox; switching front↔back works by toggling camera off/on in Meet.
- **Side findings noted**:
  - `854x480` → IPU3 rounds to `832x480` (`stride 832` vs WebRTC `stride 854` → `-22 EINVAL`), harmless because Waterfox falls back to `640x480`.
  - `ov5693` (front) wedges (`CSI-2 receiver port 1: frame sync error`, `payload length is 1617408, received 1617920`) if switching directly from `1280x720` (`2592x1944` sensor mode) down to `<=1024x600` (`1296x972` binned mode) within the 1s PM autosuspend window; doesn't block Meet.
- **Cleanup on next Slate rebuild**: Once `nixOS_config/hosts/slate/default.nix` is deployed to Slate (baking in both `99-libcamera-idle` and `LIBCAMERA_IPA_CONFIG_PATH`), remove the temporary `~/.config/wireplumber/wireplumber.conf.d/99-libcamera-idle.conf` on Slate.
