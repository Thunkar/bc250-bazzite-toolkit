# vim: set ft=make :
# BC-250 recipes shipped by the bazzite-bc250 image. Run `ujust` alone to browse them.

# Show the BC-250 health summary (cores, CU unlock, governor, zswap, sleep, ssh)
[group('BC-250')]
bc250-status:
    /usr/bin/bc250-status

# Interactive 40 CU unlock (WinnieLV live manager): press f to route all CUs, w to save the table for boot
[group('BC-250')]
bc250-cu-manager *ARGS:
    sudo /usr/bin/bc250-cu-live-manager {{ ARGS }}

# Per-core CPU health sweep with stress-ng (default 20 s per core). Verifies the 2 unlocked cores compute correctly
[group('BC-250')]
bc250-test-cores SECONDS="20":
    /usr/bin/bc250-test-cores {{ SECONDS }}

# CPU overclock/undervolt: detect | enable [overclock.conf] | apply | disable | status
[group('BC-250')]
bc250-oc ACTION="status" *ARGS:
    /usr/bin/bc250-oc {{ ACTION }} {{ ARGS }}

# Trial 8-core unlock via SMU (volatile, lost on cold boot): status | apply. Test with bc250-test-cores, then enable the cores in the BIOS for good
[group('BC-250')]
bc250-8core ACTION="status":
    #!/usr/bin/bash
    set -euo pipefail
    case "{{ ACTION }}" in
        status) sudo /usr/bin/bc250-8core-unlock status ;;
        apply) sudo /usr/bin/bc250-8core-unlock apply; echo "now: sudo reboot (a WARM reboot keeps the mask; a power cycle reverts to 6 cores)" ;;
        *) echo "usage: ujust bc250-8core status|apply" >&2; exit 64 ;;
    esac

# GPU governor config: edit | restart | example (install the undervolted -15 mV curve) | reset (package defaults)
[group('BC-250')]
bc250-governor ACTION="edit":
    #!/usr/bin/bash
    set -euo pipefail
    CONF=/etc/cyan-skillfish-governor-smu/config.toml
    case "{{ ACTION }}" in
        edit) sudo -e "$CONF"; sudo systemctl restart cyan-skillfish-governor-smu ;;
        restart) sudo systemctl restart cyan-skillfish-governor-smu ;;
        example) sudo install -m 0644 /usr/share/bc250/governor-config.example.toml "$CONF"; sudo systemctl restart cyan-skillfish-governor-smu; echo "installed example curve; watch for artifacts, revert with: ujust bc250-governor reset" ;;
        reset) sudo install -m 0644 /usr/etc/cyan-skillfish-governor-smu/config.toml "$CONF"; sudo systemctl restart cyan-skillfish-governor-smu ;;
        *) echo "usage: ujust bc250-governor edit|restart|example|reset" >&2; exit 64 ;;
    esac
    systemctl status --no-pager -n 3 cyan-skillfish-governor-smu

# Spectre/Meltdown CPU mitigations: status | off (mitigations=off karg, faster) | on. Persists across image updates; reboot to apply
[group('BC-250')]
bc250-mitigations ACTION="status":
    #!/usr/bin/bash
    set -euo pipefail
    case "{{ ACTION }}" in
        status) if grep -qw mitigations=off /proc/cmdline; then echo "mitigations: OFF (booted with mitigations=off)"; else echo "mitigations: on"; fi; rpm-ostree kargs | tr ' ' '\n' | grep -E '^mitigations=' || true ;;
        off) sudo rpm-ostree kargs --append-if-missing=mitigations=off && echo "reboot to apply" ;;
        on) sudo rpm-ostree kargs --delete-if-present=mitigations=off && echo "reboot to apply" ;;
        *) echo "usage: ujust bc250-mitigations status|off|on" >&2; exit 64 ;;
    esac

# GFX1013 patched RADV (async compute; mesh shaders per game via bc250-mesh): status | enable | disable
[group('BC-250')]
bc250-gfx1013 ACTION="status":
    /usr/bin/bc250-gfx1013 {{ ACTION }}

# OCCT stress test: run | fetch (download/update the binary)
[group('BC-250')]
bc250-occt ACTION="run":
    /usr/bin/bc250-occt {{ ACTION }}
