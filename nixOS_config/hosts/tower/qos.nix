{ pkgs, ... }:

let
  qosScript = pkgs.writeText "tower-adaptive-qos.py" ''
    import re, signal, subprocess, sys, time

    IFACE, IFB = "wlp65s0", "ifb0"
    MIN_MBPS, MAX_MBPS, START_MBPS = 35, 180, 100
    CUT_FACTOR, STEP_UP, SPIKE_MS, IDLE_MBPS, INTERVAL = 0.88, 8, 15.0, 10.0, 2.0

    def run(cmd, check=True):
        return subprocess.run(cmd, check=check, text=True, capture_output=True)

    def get_net():
        gw = run(["ip", "-4", "route", "show", "dev", IFACE, "default"], False).stdout.split()
        lan = run(["ip", "-4", "route", "show", "dev", IFACE, "proto", "kernel", "scope", "link"], False).stdout.split()
        return (gw[2] if len(gw) >= 3 else None), (lan[0] if lan else None)

    def ping_ms(host):
        p = run(["ping", "-n", "-c", "1", "-W", "1", host], False)
        m = re.search(r"time=([0-9.]+)", p.stdout) if p.returncode == 0 else None
        return float(m.group(1)) if m else None

    def tx_bytes():
        return int(open(f"/sys/class/net/{IFB}/statistics/tx_bytes").read())

    def teardown(*_):
        run(["tc", "qdisc", "del", "dev", IFACE, "ingress"], False)
        run(["tc", "qdisc", "del", "dev", IFACE, "root"], False)
        run(["ip", "link", "del", IFB], False)
        sys.exit(0)

    def setup(lan_cidr, rate):
        run(["ip", "link", "add", IFB, "type", "ifb"], False)
        run(["ip", "link", "set", IFB, "up"])
        run(["tc", "qdisc", "replace", "dev", IFACE, "root", "cake", "diffserv4", "triple-isolate", "nat"])
        run(["tc", "qdisc", "replace", "dev", IFACE, "handle", "ffff:", "ingress"])
        run(["tc", "filter", "flush", "dev", IFACE, "parent", "ffff:"], False)
        if lan_cidr:
            run(["tc", "filter", "add", "dev", IFACE, "parent", "ffff:", "protocol", "ip", "prio", "10",
                 "flower", "src_ip", lan_cidr, "action", "pass"])
        for proto, prio in (("ip", "20"), ("ipv6", "21")):
            run(["tc", "filter", "add", "dev", IFACE, "parent", "ffff:", "protocol", proto, "prio", prio,
                 "flower", "action", "mirred", "egress", "redirect", "dev", IFB])
        run(["tc", "qdisc", "replace", "dev", IFB, "root", "cake", "bandwidth", f"{rate}mbit", "diffserv4", "ingress", "nat"])

    signal.signal(signal.SIGTERM, teardown)
    signal.signal(signal.SIGINT, teardown)

    gw, lan_cidr = None, None
    while not gw:
        gw, lan_cidr = get_net()
        if not gw:
            time.sleep(2)

    rate = START_MBPS
    setup(lan_cidr, rate)
    print(f"QoS active on {IFACE} (skip LAN {lan_cidr}, gw {gw}, start {rate} Mbps)", flush=True)

    base_wan = base_gw = None
    prev_b, prev_t = tx_bytes(), time.monotonic()

    while True:
        time.sleep(INTERVAL)
        now_b, now_t = tx_bytes(), time.monotonic()
        load = (now_b - prev_b) * 8.0 / max(now_t - prev_t, 0.1) / 1e6
        prev_b, prev_t = now_b, now_t
        if load < IDLE_MBPS:
            continue

        wan = ping_ms("1.1.1.1") or ping_ms("9.9.9.9")
        grtt = ping_ms(gw)
        if wan is not None:
            base_wan = wan if base_wan is None else min(wan, base_wan * 0.98 + wan * 0.02)
        if grtt is not None:
            base_gw = grtt if base_gw is None else min(grtt, base_gw * 0.98 + grtt * 0.02)

        spike = (wan is None) or (wan - base_wan > SPIKE_MS) or (grtt is not None and grtt - base_gw > SPIKE_MS)
        new_rate = rate
        if spike:
            new_rate = max(MIN_MBPS, min(rate - 1, int(round(rate * CUT_FACTOR))))
        elif load > 0.75 * rate:
            new_rate = min(MAX_MBPS, rate + STEP_UP)

        if new_rate != rate:
            run(["tc", "qdisc", "change", "dev", IFB, "root", "cake", "bandwidth", f"{new_rate}mbit", "diffserv4", "ingress", "nat"])
            fmt = lambda v: f"{v:.1f}" if v is not None else "?"
            print(f"cap {rate} -> {new_rate} Mbps (load={load:.1f} wan={fmt(wan)}/{fmt(base_wan)}ms gw={fmt(grtt)}/{fmt(base_gw)}ms)", flush=True)
            rate = new_rate
  '';
in
{
  boot.kernelModules = [ "ifb" "sch_cake" "cls_flower" "act_mirred" "act_gact" ];

  systemd.services.tower-adaptive-qos = {
    description = "Adaptive CAKE ingress/egress QoS for Tower Wi-Fi";
    wantedBy = [ "multi-user.target" ];
    after = [ "network-online.target" ];
    wants = [ "network-online.target" ];
    path = [ pkgs.iproute2 pkgs.iputils pkgs.kmod pkgs.python3 ];
    serviceConfig = {
      Type = "simple";
      Restart = "always";
      RestartSec = "5s";
      ExecStart = "${pkgs.python3}/bin/python3 ${qosScript}";
    };
  };
}
