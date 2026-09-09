#!/usr/bin/bash
# Fetch the pinned third-party BC-250 tools and install them into the image.
set -euo pipefail
# shellcheck disable=SC1091
. /ctx/sources.env

W=$(mktemp -d /tmp/upstream.XXXXXX)
trap 'rm -rf "$W"' EXIT

fetch_repo() { # name url commit
    local dir=$W/$1
    git init -q "$dir"
    git -C "$dir" fetch -q --depth 1 "$2" "$3"
    git -C "$dir" checkout -q FETCH_HEAD
    echo "$1 @ $3"
}

install -d /usr/share/licenses/bc250 /usr/share/bc250

# --- 40 CU live manager -------------------------------------------------------------------
fetch_repo cu-live-manager "$CU_LIVE_MANAGER_REPO" "$CU_LIVE_MANAGER_COMMIT"
install -m 0755 "$W/cu-live-manager/bc250-cu-live-manager.sh" /usr/bin/bc250-cu-live-manager

# --- 8-core unlock + core health test -----------------------------------------------------
fetch_repo core-cu-unlock "$CORE_CU_UNLOCK_REPO" "$CORE_CU_UNLOCK_COMMIT"
install -m 0755 "$W/core-cu-unlock/bc250-8core-unlock.sh" /usr/bin/bc250-8core-unlock
install -m 0755 "$W/core-cu-unlock/test-cores.sh" /usr/bin/bc250-test-cores
install -m 0644 "$W/core-cu-unlock/LICENSE" /usr/share/licenses/bc250/LICENSE.bc250-core-cu-unlock

# --- CPU overclock (python package) -------------------------------------------------------
fetch_repo smu-oc "$SMU_OC_REPO" "$SMU_OC_COMMIT"
# Fedora's default sysconfig scheme points at /usr/local (a symlink on Bazzite); install next to the distro packages.
site=/usr/lib/python$(python3 -c 'import sys; print("%d.%d" % sys.version_info[:2])')/site-packages
install -d "$site/bc250_smu"
install -m 0644 "$W"/smu-oc/bc250_smu/*.py "$site/bc250_smu/"
install -m 0644 "$W"/smu-oc/bc250_apply.py "$W"/smu-oc/bc250_detect.py "$W"/smu-oc/bc250_limits.py "$W"/smu-oc/stress_helper.py "$site/"
install -m 0644 "$W/smu-oc/LICENSE" /usr/share/licenses/bc250/LICENSE.bc250_smu_oc
for tool in detect apply; do
    cat > "/usr/bin/bc250-$tool" <<PY
#!/usr/bin/python3
import sys
from bc250_$tool import main
sys.exit(main())
PY
    chmod 0755 "/usr/bin/bc250-$tool"
done
python3 -m compileall -q "$site/bc250_smu" "$site/bc250_apply.py" "$site/bc250_detect.py" "$site/bc250_limits.py" "$site/stress_helper.py"

# --- gfx1013 patch set licenses (patches themselves live in the repo) ---------------------
fetch_repo gfx1013-fix "$GFX1013_FIX_REPO" "$GFX1013_FIX_COMMIT"
install -m 0644 "$W/gfx1013-fix/LICENSE" /usr/share/licenses/bc250/LICENSE.bc250-gfx1013-fix
fetch_repo bc250-patches "$BC250_PATCHES_REPO" "$BC250_PATCHES_COMMIT"
install -m 0644 "$W/bc250-patches/LICENSE" /usr/share/licenses/bc250/LICENSE.linux-cachyos-bc250

cat > /usr/share/bc250/UPSTREAM <<INFO
bc250-cu-live-manager  $CU_LIVE_MANAGER_REPO  $CU_LIVE_MANAGER_COMMIT
bc250-core-cu-unlock   $CORE_CU_UNLOCK_REPO   $CORE_CU_UNLOCK_COMMIT
bc250_smu_oc           $SMU_OC_REPO           $SMU_OC_COMMIT
bc250-gfx1013-fix      $GFX1013_FIX_REPO      $GFX1013_FIX_COMMIT
linux-cachyos-bc250    $BC250_PATCHES_REPO    $BC250_PATCHES_COMMIT
INFO
