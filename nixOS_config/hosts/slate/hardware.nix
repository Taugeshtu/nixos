# Microsoft Surface Go 3 (8GB RAM / 128GB NVMe)
# CPU:      Intel Pentium Gold 6500Y / Core i3-10100Y (Amber Lake-Y)
# GPU:      Intel UHD Graphics 615 (i915)
# Cameras:  Intel IPU3 (OV5693 front, OV8865 rear) via linux-surface
# Touch:    Intel Precise Touch & Stylus (IPTS) / Elan
{ config, lib, pkgs, modulesPath, inputs, ... }:

let
  surfaceBpm = pkgs.writeScriptBin "surface-bpm" ''
    #!${pkgs.python3}/bin/python3
    import mmap, os, sys, time

    cmd = sys.argv[1] if len(sys.argv) > 1 else "status"
    mfd = os.open("/dev/mem", os.O_RDONLY | os.O_SYNC)
    m = mmap.mmap(mfd, 0x1000, mmap.MAP_SHARED, mmap.PROT_READ, offset=0xFE708000)
    bpms = m[0xFC0]

    if cmd == "status":
        print("limp" if bpms == 2 else "normal")
    elif cmd == "disengage":
        if bpms == 2:
            pfd = os.open("/dev/port", os.O_RDWR)
            for _ in range(500):
                if not (os.pread(pfd, 1, 0x6C)[0] & 2):
                    os.pwrite(pfd, b"\x32", 0x6C)
                    break
                time.sleep(0.001)
    else:
        sys.exit(1)
  '';
in
{
  imports = [
    (modulesPath + "/installer/scan/not-detected.nix")
    inputs.nixos-hardware.nixosModules.microsoft-surface-go
  ];

  # --- Kernel: official linux-surface 7.3 (upstreamed IPU3 camera fixes) ---
  hardware.microsoft-surface.kernelVersion = "stable";

  # --- Boot modules & params ---
  boot.kernelParams = [ "acpi_enforce_resources=lax" ];
  boot.initrd.availableKernelModules = [
    "xhci_pci" "nvme" "usb_storage" "sd_mod" "sdhci_pci" "usbhid"
  ];
  boot.initrd.kernelModules = [ "i915" ]; # early KMS for Intel UHD 615
  boot.kernelModules = [ "kvm-intel" "uinput" ];

  # --- Hardware Udev & Permissions ---
  hardware.uinput.enable = true;

  # --- Surface Smart Charging (80% BPM) control ---
  environment.systemPackages = [ surfaceBpm ];
  security.sudo.extraRules = [{
    groups = [ "wheel" ];
    commands = [{
      command = "/run/current-system/sw/bin/surface-bpm";
      options = [ "NOPASSWD" ];
    }];
  }];

  # --- CPU Microcode & Firmware ---
  hardware.cpu.intel.updateMicrocode =
    lib.mkDefault config.hardware.enableRedistributableFirmware;
  hardware.enableRedistributableFirmware = true;

  # --- Graphics & VA-API Video Acceleration ---
  hardware.graphics = {
    enable = true;
    extraPackages = with pkgs; [
      intel-media-driver
      intel-vaapi-driver
      libva-vdpau-driver
      libvdpau-va-gl
    ];
  };

  # --- Touchscreen, Stylus & Touchpad ---
  services.libinput.enable = true;

  # --- Thermal Management & Sensors ---
  services.thermald.enable = true;
  hardware.sensor.iio.enable = true; # iio-sensor-proxy for accelerometer/rotation

  # --- Memory & Swap ---
  zramSwap = {
    enable = true;
    algorithm = "zstd";
    memoryPercent = 37;
    memoryMax = 3 * 1024 * 1024 * 1024; # 3 GB
    priority = 100;
  };

  swapDevices = [
    {
      device = "/cache/swapfile";
      size = 20 * 1024; # 20 GB
    }
  ];
}
