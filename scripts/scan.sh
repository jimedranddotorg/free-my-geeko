#!/usr/bin/env bash
# free-my-geeko scanner — STRICTLY READ-ONLY.
# Disk cleanup scanner for openSUSE (Tumbleweed, Slowroll, Leap, MicroOS,
# Aeon, Kalpa) and SUSE Linux Enterprise (SLES / SLED).
#
# Prints reclaimable-space report across 6 Geeko cleanup groups + large files.
# Never modifies or deletes anything.
#
# Copyright (C) 2026 jimedranddotorg
# Forked and expanded from free-my-arch (Copyright (c) 2026 debba, MIT)
# SPDX-License-Identifier: GPL-2.0-or-later

set -uo pipefail

# openSUSE/SLES places admin binaries (btrfs, snapper, rpmconfigcheck,
# purge-kernels, transactional-update) in /usr/sbin or /sbin, which may not
# be in an unprivileged user's PATH.
export PATH="${PATH}:/usr/sbin:/sbin"

THRESHOLD="500M"
STALE_DAYS="30"
JOURNAL_SIZE="200M"
SCAN_ONLY=0
WITH_SUDO=0
H="${HOME}"

usage() {
    cat <<'EOF'
Usage: scan.sh [THRESHOLD] [OPTIONS]

Strictly read-only disk cleanup scanner for openSUSE and SLES/SLED.

Positional arguments:
  THRESHOLD                 Size threshold for large personal files (default: 500M)
                            Examples: 100M, 500M, 1G, 2G

Options:
  -t, --threshold SIZE      Size threshold for large personal files (default: 500M)
  -s, --stale-days DAYS     Inactivity days before project build dirs are flagged (default: 30)
  -j, --journal-size SIZE   Target systemd journal vacuum size for reporting (default: 200M)
      --scan-only           Mark output as scan-only (stop after report, no cleanup prompt)
      --with-sudo           Prompt once for sudo to measure locked root dirs (/.snapshots,
                            /var/lib/containers, /var/lib/docker, /var/log/zypp, etc.)
  -h, --help                Show this help message and exit
EOF
}

normalize_find_size() {
    local raw="$1"
    local num unit
    if [[ "$raw" =~ ^([0-9]+)([cwbkKMG]?)$ ]]; then
        num="${BASH_REMATCH[1]}"
        unit="${BASH_REMATCH[2]}"
        case "$unit" in
            K) unit="k" ;;
            "") unit="M" ;;
        esac
        printf '%s%s' "$num" "$unit"
        return 0
    elif [[ "$raw" =~ ^([0-9]+)([mg])$ ]]; then
        num="${BASH_REMATCH[1]}"
        unit="${BASH_REMATCH[2]}"
        case "$unit" in
            m) unit="M" ;;
            g) unit="G" ;;
        esac
        printf '%s%s' "$num" "$unit"
        return 0
    fi
    return 1
}

POSITIONAL_SET=0
while [ "$#" -gt 0 ]; do
    case "$1" in
        -t|--threshold)
            if [ "$#" -lt 2 ]; then
                echo "ERROR: --threshold requires a value (e.g. 500M, 1G)" >&2
                exit 2
            fi
            THRESHOLD="$2"
            shift 2
            ;;
        --threshold=*)
            THRESHOLD="${1#*=}"
            shift
            ;;
        -s|--stale-days)
            if [ "$#" -lt 2 ]; then
                echo "ERROR: --stale-days requires an integer value (e.g. 30)" >&2
                exit 2
            fi
            STALE_DAYS="$2"
            shift 2
            ;;
        --stale-days=*)
            STALE_DAYS="${1#*=}"
            shift
            ;;
        -j|--journal-size)
            if [ "$#" -lt 2 ]; then
                echo "ERROR: --journal-size requires a size value (e.g. 200M)" >&2
                exit 2
            fi
            JOURNAL_SIZE="$2"
            shift 2
            ;;
        --journal-size=*)
            JOURNAL_SIZE="${1#*=}"
            shift
            ;;
        --scan-only)
            SCAN_ONLY=1
            shift
            ;;
        --with-sudo)
            WITH_SUDO=1
            shift
            ;;
        -h|--help)
            usage
            exit 0
            ;;
        -*)
            echo "ERROR: Unknown option: $1" >&2
            usage >&2
            exit 2
            ;;
        *)
            if [ "$POSITIONAL_SET" -eq 0 ]; then
                THRESHOLD="$1"
                POSITIONAL_SET=1
                shift
            else
                echo "ERROR: Unexpected positional argument: $1" >&2
                usage >&2
                exit 2
            fi
            ;;
    esac
done

if ! THRESHOLD="$(normalize_find_size "$THRESHOLD")"; then
    echo "ERROR: Invalid threshold '${THRESHOLD}'. Expected formats like 100M, 500M, 1G." >&2
    exit 2
fi

if ! [[ "$STALE_DAYS" =~ ^[0-9]+$ ]] || [ "$STALE_DAYS" -lt 1 ]; then
    echo "ERROR: --stale-days must be a positive integer (got '${STALE_DAYS}')." >&2
    exit 2
fi

section() { printf '\n=== %s ===\n' "$1"; }
have()    { command -v "$1" >/dev/null 2>&1; }

# Privileged read helper: strictly unprivileged by default (never blocks on a
# password prompt unless --with-sudo was explicitly requested). Uses cached
# non-interactive sudo -n if already active in the user's session.
CAN_ROOT_READ=0
ROOT_CMD=()
if [ "${EUID:-$(id -u)}" -eq 0 ]; then
    CAN_ROOT_READ=1
elif [ "$WITH_SUDO" -eq 1 ] && have sudo; then
    if sudo -v; then
        CAN_ROOT_READ=1
        ROOT_CMD=(sudo)
    fi
elif have sudo && sudo -n true 2>/dev/null; then
    CAN_ROOT_READ=1
    ROOT_CMD=(sudo -n)
fi

run_root_ro() {
    if [ "${EUID:-$(id -u)}" -eq 0 ]; then
        "$@"
    elif [ "$CAN_ROOT_READ" -eq 1 ]; then
        "${ROOT_CMD[@]}" "$@"
    else
        return 1
    fi
}

# Print human-readable du -sh for existing paths; clearly label unreadable
# root-owned directories instead of silently reporting 0 B.
dush_existing() {
    local found=0
    local p
    local readable=()
    local locked=()
    for p in "$@"; do
        [ -e "$p" ] || continue
        found=1
        if [ -d "$p" ]; then
            if [ -r "$p" ] && [ -x "$p" ]; then
                readable+=("$p")
            elif [ "$CAN_ROOT_READ" -eq 1 ]; then
                run_root_ro du -sh -- "$p" 2>/dev/null || locked+=("$p")
            else
                locked+=("$p")
            fi
        else
            if [ -r "$p" ]; then
                readable+=("$p")
            elif [ "$CAN_ROOT_READ" -eq 1 ]; then
                run_root_ro du -sh -- "$p" 2>/dev/null || locked+=("$p")
            else
                locked+=("$p")
            fi
        fi
    done
    if [ "${#readable[@]}" -gt 0 ]; then
        du -sh -- "${readable[@]}" 2>/dev/null | sort -rh
    fi
    for p in "${locked[@]}"; do
        printf '[locked: requires sudo to measure]\t%s\n' "$p"
    done
    [ "$found" -eq 0 ] && return 1
    return 0
}

os_field() {
    local key="$1"
    [ -r /etc/os-release ] || return 0
    awk -F= -v k="$key" '$1 == k {
        val = substr($0, index($0, "=") + 1)
        gsub(/^["'\'']|["'\'']$/, "", val)
        print val
        exit
    }' /etc/os-release
}

human_bytes() {
    local b="${1:-0}"
    if have numfmt; then
        numfmt --to=iec-i --suffix=B "$b" 2>/dev/null || printf '%s B' "$b"
    else
        awk -v b="$b" 'BEGIN {
            if (b >= 1073741824) printf "%.1fGiB", b/1073741824;
            else if (b >= 1048576) printf "%.1fMiB", b/1048576;
            else if (b >= 1024) printf "%.1fKiB", b/1024;
            else printf "%dB", b;
        }'
    fi
}

OS_PRETTY="$(os_field PRETTY_NAME)"
OS_ID="$(os_field ID)"
OS_VER="$(os_field VERSION_ID)"
OS_VARIANT="$(os_field VARIANT_ID)"
ROOT_FS="$(findmnt -n -o FSTYPE -T / 2>/dev/null | head -n1)"
HOME_FS="$(findmnt -n -o FSTYPE -T "$H" 2>/dev/null | head -n1)"
ROOT_OPTS="$(findmnt -n -o OPTIONS -T / 2>/dev/null | head -n1)"

IMMUTABLE_MODE="mutable"
if [[ ",${ROOT_OPTS}," == *",ro,"* ]] || have transactional-update; then
    IMMUTABLE_MODE="transactional/immutable"
elif [[ "${OS_ID,,} ${OS_VARIANT,,}" =~ (microos|aeon|kalpa) ]]; then
    IMMUTABLE_MODE="transactional/immutable"
fi

echo "free-my-geeko scan — $(date '+%Y-%m-%d %H:%M')"
echo "distro: ${OS_PRETTY:-unknown} (id=${OS_ID:-unknown}, version=${OS_VER:-n/a}${OS_VARIANT:+, variant=${OS_VARIANT}})"
echo "layout: root-fs=${ROOT_FS:-unknown} (${IMMUTABLE_MODE}) | home-fs=${HOME_FS:-unknown}"
echo "options: threshold=${THRESHOLD} | stale-days=${STALE_DAYS} | target-journal-size=${JOURNAL_SIZE} | mode=$([ "$SCAN_ONLY" -eq 1 ] && echo "scan-only" || echo "interactive") | root-read=$([ "$CAN_ROOT_READ" -eq 1 ] && echo "enabled" || echo "unprivileged")"
if [ "$IMMUTABLE_MODE" = "transactional/immutable" ]; then
    echo "NOTE: Transactional/immutable root detected (e.g. MicroOS, Aeon, Kalpa, or immutable Leap/SLES 16+)."
    echo "      /var, /home, Snapper, Flatpak, and container cleanups run directly; root RPM mutations require transactional-update + reboot."
fi

# ============================================================================
# GROUP 1 — SYSTEM, ZYPPER, KERNELS & LOGS
# ============================================================================
section "GROUP 1 [SYSTEM]: Zypper caches (/var/cache/zypp)"
if [ -d /var/cache/zypp ]; then
    dush_existing /var/cache/zypp /var/cache/zypp/packages /var/cache/zypp/raw /var/cache/zypp/solv || true
    if [ -d /var/cache/zypp/packages ]; then
        rpm_cnt="$(find /var/cache/zypp/packages -type f \( -name '*.rpm' -o -name '*.drpm' \) 2>/dev/null | wc -l)"
        printf 'cached RPM/DRPM files (cleaned by default via zypper clean): %s\n' "$rpm_cnt"
    fi
    if [ -d /etc/zypp/repos.d ]; then
        keep_repos="$(awk -F= '
            /^\[.*\]$/ { repo=$0 }
            /^[[:space:]]*keeppackages[[:space:]]*=[[:space:]]*1/ { print repo }
        ' /etc/zypp/repos.d/*.repo 2>/dev/null | tr '\n' ' ')"
        if [ -n "$keep_repos" ]; then
            printf 'repos with keeppackages=1 enabled: %s\n' "$keep_repos"
        fi
    fi
else
    echo "none (/var/cache/zypp not present)"
fi

section "GROUP 1 [SYSTEM]: Zypper unneeded dependencies (zypper packages --unneeded)"
if have zypper; then
    mapfile -t unneeded_pkgs < <(
        zypper --non-interactive --no-refresh packages --unneeded 2>/dev/null \
            | awk -F'|' '$1 ~ /^[[:space:]]*i/ {
                gsub(/^[[:space:]]+|[[:space:]]+$/, "", $3)
                if ($3 != "" && $3 != "Name") print $3
            }' | sort -u
    )
    if [ "${#unneeded_pkgs[@]}" -gt 0 ]; then
        printf '%s\n' "${unneeded_pkgs[@]}"
        unneeded_bytes="$(rpm -q --qf '%{SIZE}\n' "${unneeded_pkgs[@]}" 2>/dev/null | awk '/^[0-9]+$/ {s+=$1} END {print s+0}')"
        printf 'unneeded package count: %d (~%s installed)\n' "${#unneeded_pkgs[@]}" "$(human_bytes "$unneeded_bytes")"
    else
        echo "none"
    fi
else
    echo "zypper not available"
fi

section "GROUP 1 [SYSTEM]: Zypper orphaned / repo-less packages (zypper packages --orphaned)"
if have zypper; then
    orphaned_lines="$(
        zypper --non-interactive --no-refresh packages --orphaned 2>/dev/null \
            | awk -F'|' '$1 ~ /^[[:space:]]*i/ {
                s=$1; n=$3; v=$4
                gsub(/^[[:space:]]+|[[:space:]]+$/, "", s)
                gsub(/^[[:space:]]+|[[:space:]]+$/, "", n)
                gsub(/^[[:space:]]+|[[:space:]]+$/, "", v)
                if (n != "" && n != "Name") printf "%-3s %s (%s)\n", s, n, v
            }'
    )"
    if [ -n "$orphaned_lines" ]; then
        echo "$orphaned_lines"
        mapfile -t orphaned_names < <(
            printf '%s\n' "$orphaned_lines" | awk '{print $2}' | sort -u
        )
        orphaned_bytes="$(rpm -q --qf '%{SIZE}\n' "${orphaned_names[@]}" 2>/dev/null | awk '/^[0-9]+$/ {s+=$1} END {print s+0}')"
        printf 'orphaned package count: %d (~%s installed)\n' "${#orphaned_names[@]}" "$(human_bytes "$orphaned_bytes")"
        echo "NOTE: 'i+' marks user-installed packages (often intentional third-party/local RPMs without an active repo); 'i' marks auto-installed repo-less dependencies."
    else
        echo "none"
    fi
else
    echo "zypper not available"
fi

section "GROUP 1 [SYSTEM]: Multiversion kernels & purge-kernels"
RUNNING_KERNEL="$(uname -r)"
printf 'running kernel: %s\n' "$RUNNING_KERNEL"
if have rpm; then
    mapfile -t kernel_rpms < <(
        rpm -qa --qf '%{NAME}-%{VERSION}-%{RELEASE}.%{ARCH}\t%{SIZE}\n' \
            'kernel-default*' 'kernel-longterm*' 'kernel-preempt*' 'kernel-rt*' \
            'kernel-64kb*' 'kernel-kvmsmall*' 'kernel-devel*' 'kernel-source*' \
            'kernel-syms*' 2>/dev/null | sort -V
    )
    if [ "${#kernel_rpms[@]}" -gt 0 ]; then
        for kr in "${kernel_rpms[@]}"; do
            kname="${kr%%$'\t'*}"
            ksize="${kr##*$'\t'}"
            printf '  %-52s %10s\n' "$kname" "$(human_bytes "$ksize")"
        done
    else
        echo "  no kernel-* RPMs matched"
    fi
fi
if [ -r /etc/zypp/zypp.conf ]; then
    mk_cfg="$(awk -F= '/^[[:space:]]*multiversion\.kernels[[:space:]]*=/ {gsub(/^[[:space:]]+|[[:space:]]+$/, "", $2); print $2; exit}' /etc/zypp/zypp.conf)"
    [ -n "$mk_cfg" ] && printf 'zypp.conf multiversion.kernels = %s\n' "$mk_cfg"
fi
if have zypper && zypper purge-kernels --help >/dev/null 2>&1; then
    if [ "$CAN_ROOT_READ" -eq 1 ]; then
        echo "-- zypper purge-kernels --dry-run preview --"
        run_root_ro zypper --non-interactive --no-refresh purge-kernels --dry-run 2>/dev/null | tail -n 15 || true
    else
        echo "zypper purge-kernels available (dry-run requires sudo; will preview before removal)"
    fi
elif have purge-kernels; then
    if [ "$CAN_ROOT_READ" -eq 1 ]; then
        echo "-- purge-kernels --test preview --"
        run_root_ro purge-kernels --test 2>/dev/null | tail -n 15 || true
    else
        echo "purge-kernels available (dry-run requires sudo; will preview before removal)"
    fi
else
    echo "purge-kernels tool not installed"
fi

section "GROUP 1 [SYSTEM]: systemd journal & coredumps"
journalctl --disk-usage 2>/dev/null || echo "journalctl disk-usage unavailable"
printf 'configured vacuum target: %s\n' "$JOURNAL_SIZE"
if [ -d /var/lib/systemd/coredump ]; then
    dush_existing /var/lib/systemd/coredump || true
    cd_cnt="$(find /var/lib/systemd/coredump -maxdepth 1 -type f 2>/dev/null | wc -l)"
    printf 'coredump files: %s\n' "$cd_cnt"
else
    echo "coredumps: none"
fi

section "GROUP 1 [SYSTEM]: SUSE logs, Myrlyn/libzypp archives, supportconfig & crash dumps"
found_suse_logs=0
mapfile -t zypper_rot < <(find /var/log -maxdepth 1 \( -name 'zypper.log-*' -o -name 'zypper.log.*' -o -name 'myrlyn*' \) 2>/dev/null)
if [ "${#zypper_rot[@]}" -gt 0 ]; then
    dush_existing "${zypper_rot[@]}" && found_suse_logs=1
fi
if [ -e /var/log/zypp ]; then
    dush_existing /var/log/zypp && found_suse_logs=1
fi
if [ -d /var/log/YaST2 ]; then
    echo "-- legacy /var/log/YaST2 leftovers (YaST retired; replaced by Myrlyn for software management) --"
    dush_existing /var/log/YaST2 && found_suse_logs=1
fi
mapfile -t scc_files < <(find /var/log -maxdepth 1 \( -name 'scc_*' -o -name 'nts_*' \) 2>/dev/null)
if [ "${#scc_files[@]}" -gt 0 ]; then
    echo "-- SUSE supportconfig bundles --"
    dush_existing "${scc_files[@]}" && found_suse_logs=1
fi
if [ -d /var/crash ]; then
    dush_existing /var/crash && found_suse_logs=1
fi
[ "$found_suse_logs" -eq 0 ] && echo "none"

section "GROUP 1 [SYSTEM]: Stale /tmp and /var/tmp items (>10 days old, systemd-tmpfiles candidates)"
for tdir in /tmp /var/tmp; do
    if [ -d "$tdir" ]; then
        stale_t_cnt="$(find "$tdir" -mindepth 1 -maxdepth 1 \
            -not -name 'systemd-private-*' \
            -not -name 'build-root*' \
            -not -name 'osbuild*' \
            -mtime +10 2>/dev/null | wc -l)"
        printf '%-10s stale top-level entries (>10d): %s\n' "${tdir}:" "$stale_t_cnt"
    fi
done

section "GROUP 1 [ADVISORY — READ-ONLY]: /etc .rpmnew & .rpmsave config drift"
if [ "$CAN_ROOT_READ" -eq 1 ]; then
    mapfile -t rpm_cfgs < <(run_root_ro find /etc \( -name '*.rpmnew' -o -name '*.rpmsave' -o -name '*.rpmorig' \) 2>/dev/null | sort)
else
    mapfile -t rpm_cfgs < <(find /etc \( -name '*.rpmnew' -o -name '*.rpmsave' -o -name '*.rpmorig' \) 2>/dev/null | sort)
fi
if [ "${#rpm_cfgs[@]}" -gt 0 ]; then
    printf 'count: %d (NEVER auto-deleted — reconcile manually with: sudo rpmconfigcheck)\n' "${#rpm_cfgs[@]}"
    printf '  %s\n' "${rpm_cfgs[@]:0:15}"
    [ "${#rpm_cfgs[@]}" -gt 15 ] && printf '  ... and %d more\n' "$(( ${#rpm_cfgs[@]} - 15 ))"
else
    echo "none detected in readable /etc paths"
fi

# ============================================================================
# GROUP 2 — SNAPPER & BTRFS (SEPARATE CONFIRMATION)
# ============================================================================
section "GROUP 2 [SNAPPER & BTRFS — SEPARATE CONFIRMATION]"
if [ "$ROOT_FS" = "btrfs" ] || [ "$HOME_FS" = "btrfs" ] || have snapper || [ -d /.snapshots ]; then
    if have btrfs && [ "$ROOT_FS" = "btrfs" ]; then
        echo "-- Btrfs allocation on / --"
        if [ "$CAN_ROOT_READ" -eq 1 ]; then
            run_root_ro btrfs filesystem usage -h / 2>/dev/null || btrfs filesystem df / 2>/dev/null || true
        else
            btrfs filesystem usage -h / 2>/dev/null || btrfs filesystem df / 2>/dev/null || true
        fi
    fi
    if have btrfs && [ "$HOME_FS" = "btrfs" ] && [ "$(findmnt -n -o TARGET -T "$H" 2>/dev/null)" != "/" ]; then
        echo "-- Btrfs allocation on /home --"
        btrfs filesystem df "$H" 2>/dev/null || true
    fi
    if [ -r /etc/sysconfig/snapper ]; then
        s_cfgs="$(awk -F= '/^SNAPPER_CONFIGS=/ {gsub(/"/, "", $2); print $2}' /etc/sysconfig/snapper)"
        [ -n "$s_cfgs" ] && printf 'configured snapper configs: %s\n' "$s_cfgs"
    fi
    if have snapper; then
        if snapper list --columns number,type,pre-number,date,cleanup,userdata,description 2>/dev/null | head -n 30; then
            true
        elif [ "$CAN_ROOT_READ" -eq 1 ]; then
            run_root_ro snapper list 2>/dev/null | head -n 30 || true
        else
            echo "snapper list requires root/polkit permission (re-run with --with-sudo or inspect in Confirm phase)"
        fi
    fi
    if [ -e /.snapshots ]; then
        dush_existing /.snapshots || true
    fi
else
    echo "not active (neither Btrfs nor Snapper detected on / or /home)"
fi

# ============================================================================
# GROUP 3 — SUSE PACKAGING: OBS/OSC, RPMBUILD, KIWI NG (SEPARATE CONFIRMATION)
# ============================================================================
section "GROUP 3 [SUSE PACKAGING — SEPARATE CONFIRMATION]: OBS/osc, rpmbuild & KIWI NG"
found_pkg_build=0
mapfile -t obs_roots < <(find /var/tmp -maxdepth 1 \( -name 'build-root*' -o -name 'osbuild*' -o -name 'obs-*' -o -name 'kiwi*' \) 2>/dev/null)
if [ "${#obs_roots[@]}" -gt 0 ]; then
    echo "-- OBS / KIWI build roots in /var/tmp --"
    dush_existing "${obs_roots[@]}" && found_pkg_build=1
fi
for pcache in "$H/.cache/osc" "$H/.local/share/osc" /var/cache/obs /var/cache/kiwi "$H/.cache/kiwi"; do
    if [ -e "$pcache" ]; then
        dush_existing "$pcache" && found_pkg_build=1
    fi
done
if [ -d "$H/rpmbuild" ]; then
    echo "-- ~/rpmbuild (BUILD & BUILDROOT are transient; SPECS & SOURCES are NEVER touched) --"
    dush_existing "$H/rpmbuild/BUILD" "$H/rpmbuild/BUILDROOT" "$H/rpmbuild/RPMS" "$H/rpmbuild/SRPMS" && found_pkg_build=1
fi
[ "$found_pkg_build" -eq 0 ] && echo "none"

# ============================================================================
# GROUP 4 — USER, DESKTOP & GAMING CACHES
# ============================================================================
section "GROUP 4 [USER & DESKTOP]: ~/.cache overview, thumbnails & Trash"
if [ -d "$H/.cache" ]; then
    dush_existing "$H/.cache" || true
    echo "-- top 15 ~/.cache subdirectories --"
    du -sh -- "$H/.cache"/* 2>/dev/null | sort -rh | head -n 15
else
    printf '%s/.cache not present\n' "$H"
fi
echo "-- thumbnails & Trash --"
dush_existing "$H/.cache/thumbnails" "$H/.local/share/Trash" || echo "empty/none"

section "GROUP 4 [USER & DESKTOP]: Browser caches (cache dirs only — profiles never touched)"
browser_caches=(
    "$H/.cache/mozilla"
    "$H/.cache/chromium"
    "$H/.cache/google-chrome"
    "$H/.cache/BraveSoftware"
    "$H/.cache/vivaldi"
    "$H/.cache/opera"
    "$H/.cache/librewolf"
    "$H/.cache/floorp"
    "$H/.cache/zen"
    "$H/.cache/helium"
    "$H/.cache/net.imput.helium"
    "$H/.cache/microsoft-edge"
)
mapfile -t flatpak_browser_caches < <(
    find "$H/.var/app" -maxdepth 2 -type d -name cache \
        \( -path '*org.mozilla.firefox*' -o -path '*org.chromium.Chromium*' \
           -o -path '*com.google.Chrome*' -o -path '*com.brave.Browser*' \
           -o -path '*io.gitlab.librewolf-community*' -o -path '*app.zen_browser.zen*' \
           -o -path '*one.ablaze.floorp*' -o -path '*com.vivaldi.Vivaldi*' \) 2>/dev/null
)
dush_existing "${browser_caches[@]}" "${flatpak_browser_caches[@]}" || echo "none"

section "GROUP 4 [USER & DESKTOP]: KDE Plasma, GNOME, Myrlyn & multimedia caches"
desktop_caches=(
    "$H/.cache/plasmashell"
    "$H/.cache/krunner"
    "$H/.cache/qmlcache"
    "$H/.cache/drkonqi"
    "$H/.cache/discover"
    "$H/.cache/myrlyn"
    "$H/.cache/Myrlyn"
    "$H/.cache/tracker3"
    "$H/.cache/gnome-software"
    "$H/.cache/epiphany"
    "$H/.cache/fontconfig"
    "$H/.cache/gstreamer-1.0"
    "$H/.cache/pipewire"
)
mapfile -t qt_kde_globs < <(find "$H/.cache" -maxdepth 1 \( -name 'ksycoca*' -o -name 'qtshadercache*' -o -name '*.kcache*' \) 2>/dev/null)
dush_existing "${desktop_caches[@]}" "${qt_kde_globs[@]}" || echo "none"
if [ -d "$H/.local/share/baloo" ]; then
    echo "-- KDE Baloo file index (advisory only — rebuild via 'balooctl6 purge' if oversized) --"
    dush_existing "$H/.local/share/baloo" || true
fi

section "GROUP 4 [USER & DESKTOP]: Communication & Electron app caches (profiles/settings untouched)"
electron_caches=(
    "$H/.config/discord/Cache" "$H/.config/discord/Code Cache" "$H/.config/discord/GPUCache" "$H/.config/discord/DawnCache"
    "$H/.config/vesktop/sessionData/Cache" "$H/.config/vesktop/sessionData/Code Cache" "$H/.config/vesktop/sessionData/GPUCache"
    "$H/.config/Slack/Cache" "$H/.config/Slack/Code Cache" "$H/.config/Slack/GPUCache" "$H/.config/Slack/Service Worker/CacheStorage"
    "$H/.config/Element/Cache" "$H/.config/Element/Code Cache" "$H/.config/Element/GPUCache"
    "$H/.config/teams-for-linux/Cache" "$H/.config/teams-for-linux/Code Cache"
    "$H/.config/Code/Cache" "$H/.config/Code/CachedData" "$H/.config/Code/CachedExtensionVSIXs" "$H/.config/Code/GPUCache"
    "$H/.config/VSCodium/Cache" "$H/.config/VSCodium/CachedData" "$H/.config/VSCodium/CachedExtensionVSIXs" "$H/.config/VSCodium/GPUCache"
)
mapfile -t flatpak_electron_caches < <(
    find "$H/.var/app" -maxdepth 5 -type d \( -name 'Cache' -o -name 'Code Cache' -o -name 'GPUCache' -o -name 'CachedData' -o -name 'CachedExtensionVSIXs' \) \
        \( -path '*com.discordapp.Discord*' -o -path '*dev.vencord.Vesktop*' \
           -o -path '*com.slack.Slack*' -o -path '*im.riot.Riot*' \
           -o -path '*com.visualstudio.code*' -o -path '*com.vscodium.codium*' \) 2>/dev/null
)
dush_existing "${electron_caches[@]}" "${flatpak_electron_caches[@]}" || echo "none"

section "GROUP 4 [GAMING & GPU]: Shader caches, Steam temp/shadercache, Lutris/Heroic/Bottles"
gpu_gaming_caches=(
    "$H/.cache/mesa_shader_cache"
    "$H/.cache/mesa_shader_cache_db"
    "$H/.cache/mesa_shader_cache_sf"
    "$H/.cache/nvidia"
    "$H/.cache/nvidia/GLCache"
    "$H/.nv/ComputeCache"
    "$H/.cache/AMD"
    "$H/.cache/lutris"
    "$H/.cache/heroic"
    "$H/.cache/bottles"
    "$H/.cache/winetricks"
    "$H/.local/share/Steam/steamapps/shadercache"
    "$H/.local/share/Steam/steamapps/temp"
    "$H/.local/share/Steam/steamapps/downloading"
    "$H/.var/app/com.valvesoftware.Steam/.local/share/Steam/steamapps/shadercache"
    "$H/.var/app/com.valvesoftware.Steam/.local/share/Steam/steamapps/temp"
    "$H/.var/app/com.valvesoftware.Steam/.local/share/Steam/steamapps/downloading"
    "$H/.var/app/net.lutris.Lutris/cache"
    "$H/.var/app/com.heroicgameslauncher.hgl/cache"
    "$H/.var/app/com.usebottles.bottles/cache"
)
mapfile -t radv_globs < <(find "$H/.cache" -maxdepth 1 -name 'radv_builtin_shaders*' 2>/dev/null)
dush_existing "${gpu_gaming_caches[@]}" "${radv_globs[@]}" || echo "none"

section "GROUP 4 [GAMING — SEPARATE CONFIRMATION]: Orphaned Steam Proton compatdata prefixes"
found_compat=0
for steamapps_dir in \
    "$H/.local/share/Steam/steamapps" \
    "$H/.var/app/com.valvesoftware.Steam/.local/share/Steam/steamapps"; do
    [ -d "$steamapps_dir/compatdata" ] || continue
    while IFS= read -r -d '' cdir; do
        appid="$(basename "$cdir")"
        [[ "$appid" =~ ^[0-9]+$ ]] || continue
        [ "$appid" = "0" ] && continue
        if [ ! -f "$steamapps_dir/appmanifest_${appid}.acf" ]; then
            printf '%s\t(appid=%s, no appmanifest — verify not a non-Steam shortcut!)\n' \
                "$(du -sh -- "$cdir" 2>/dev/null | cut -f1)" "$cdir"
            found_compat=1
        fi
    done < <(find "$steamapps_dir/compatdata" -mindepth 1 -maxdepth 1 -type d -print0 2>/dev/null)
done
[ "$found_compat" -eq 0 ] && echo "none"

# ============================================================================
# GROUP 5 — DEV, AI & STALE BUILD ARTIFACTS
# ============================================================================
section "GROUP 5 [DEV]: Language, compiler, cloud-native & alternative package manager caches"
dev_caches=(
    "$H/.cache/pip"
    "$H/.cache/uv"
    "$H/.cache/pypoetry"
    "$H/.local/pipx/.cache"
    "$H/.conda/pkgs"
    "$H/conda/pkgs"
    "$H/miniforge3/pkgs"
    "$H/miniconda3/pkgs"
    "$H/.cache/rattler"
    "$H/.npm"
    "$H/.cache/pnpm"
    "$H/.local/share/pnpm/store"
    "$H/.cache/yarn"
    "$H/.bun/install/cache"
    "$H/.cache/deno"
    "$H/.cargo/registry"
    "$H/.cargo/git"
    "$H/go/pkg/mod"
    "$H/.cache/go-build"
    "$H/.cache/zig"
    "$H/.cache/ccache"
    "$H/.cache/sccache"
    "$H/.gradle/caches"
    "$H/.m2/repository"
    "$H/.cache/composer"
    "$H/.nuget/packages"
    "$H/.cache/gem"
    "$H/.cache/helm"
    "$H/.terraform.d/plugin-cache"
    "$H/.opentofu.d/plugin-cache"
    "$H/.kube/cache"
    "$H/.kube/http-cache"
    "$H/.minikube/cache"
    "$H/.cache/nix"
    "$H/.cache/Homebrew"
)
dush_existing "${dev_caches[@]}" || echo "none"
if have nix-store && [ -d /nix/store ]; then
    printf 'Nix store present (/nix/store): %s\n' "$(du -sh /nix/store 2>/dev/null | cut -f1)"
fi

section "GROUP 5 [AI/ML — SEPARATE CONFIRMATION]: Local model & dataset caches"
ai_caches=(
    "$H/.cache/huggingface"
    "$H/.ollama/models"
    "/usr/share/ollama/.ollama/models"
    "/var/lib/ollama/.ollama/models"
    "$H/.cache/torch"
    "$H/.cache/vllm"
    "$H/.cache/llama.cpp"
    "$H/.cache/lm-studio"
)
if dush_existing "${ai_caches[@]}"; then
    if have ollama; then
        echo "-- installed Ollama models --"
        ollama list 2>/dev/null || true
    fi
else
    echo "none"
fi

section "GROUP 5 [DEV — CONFIRM LIST]: Stale project build artifacts (untouched ${STALE_DAYS}+ days)"
found_stale=0
while IFS= read -r -d '' adir; do
    aname="$(basename "$adir")"
    proj="$(dirname "$adir")"
    kind=""
    case "$aname" in
        node_modules|.next|.nuxt|.astro|.svelte-kit|.turbo|.parcel-cache|.angular)
            kind="js/web ($aname)"
            ;;
        target)
            if [ -f "$proj/Cargo.toml" ]; then
                kind="rust (target)"
            elif [ -f "$proj/pom.xml" ]; then
                kind="maven (target)"
            else
                continue
            fi
            ;;
        .venv|venv)
            [ -f "$adir/pyvenv.cfg" ] || continue
            kind="python ($aname)"
            ;;
        .tox|.nox|.pytest_cache|.mypy_cache|.ruff_cache)
            kind="python-cache ($aname)"
            ;;
        build)
            if [ -f "$adir/CMakeCache.txt" ] || [ -f "$adir/build.ninja" ]; then
                kind="c/c++ ($aname)"
            else
                continue
            fi
            ;;
        .gradle)
            if [ -f "$proj/build.gradle" ] || [ -f "$proj/build.gradle.kts" ] || [ -f "$proj/settings.gradle" ] || [ -f "$proj/settings.gradle.kts" ]; then
                kind="gradle (.gradle)"
            else
                continue
            fi
            ;;
        *)
            continue
            ;;
    esac

    # Verify the parent project has no non-artifact file modified within STALE_DAYS
    recent_file="$(
        find "$proj" -maxdepth 2 \
            \( -path "$adir" -o -name node_modules -o -name target -o -name .venv -o -name venv \
               -o -name .git -o -name .next -o -name .nuxt -o -name .astro -o -name .svelte-kit \
               -o -name .turbo -o -name .gradle -o -name .pytest_cache -o -name .mypy_cache \
               -o -name .ruff_cache \) -prune \
            -o -type f -mtime "-${STALE_DAYS}" -print -quit 2>/dev/null
    )"
    if [ -z "$recent_file" ]; then
        asize="$(du -sh -- "$adir" 2>/dev/null | cut -f1)"
        printf '%-8s  %-22s  %s\n' "${asize:-?}" "[$kind]" "$adir"
        found_stale=1
    fi
done < <(
    find "$H" -xdev -maxdepth 6 \
        \( -path "$H/.cache" -o -path "$H/.local" -o -path "$H/.var" -o -path "$H/.cargo" \
           -o -path "$H/.rustup" -o -path "$H/.npm" -o -path "$H/.bun" -o -path "$H/.nvm" \
           -o -path "$H/.gradle" -o -path "$H/.m2" -o -path "$H/.ollama" -o -path "$H/.steam" \
           -o -path "$H/.mozilla" -o -path "$H/.config" -o -name .git \) -prune \
        -o -type d \( \
            -name node_modules -o -name .next -o -name .nuxt -o -name .astro \
            -o -name .svelte-kit -o -name .turbo -o -name .parcel-cache -o -name .angular \
            -o -name target -o -name .venv -o -name venv -o -name .tox -o -name .nox \
            -o -name .pytest_cache -o -name .mypy_cache -o -name .ruff_cache \
            -o -name build -o -name .gradle \
        \) -print0 -prune 2>/dev/null
)
[ "$found_stale" -eq 0 ] && echo "none"

# ============================================================================
# GROUP 6 — CONTAINERS, FLATPAK, APPIMAGES & VMS
# ============================================================================
section "GROUP 6 [CONTAINERS]: Podman (rootless & rootful), Buildah & Distrobox"
if have podman; then
    echo "-- Rootless Podman --"
    podman system df 2>/dev/null || echo "rootless podman info unavailable"
    mapfile -t dbox_list < <(podman ps -a --filter "label=manager=distrobox" --format '{{.Names}} ({{.Status}})' 2>/dev/null)
    if [ "${#dbox_list[@]}" -gt 0 ]; then
        echo "-- Protected Distrobox containers (excluded from default container prune) --"
        printf '  %s\n' "${dbox_list[@]}"
    fi
    echo "-- Rootless Podman unused volumes (NEVER auto-cleaned; separate confirmation) --"
    podman volume ls -qf dangling=true 2>/dev/null || true

    if [ -e /var/lib/containers/storage ]; then
        echo "-- Rootful Podman (/var/lib/containers/storage) --"
        if [ "$CAN_ROOT_READ" -eq 1 ]; then
            run_root_ro podman system df 2>/dev/null || dush_existing /var/lib/containers/storage || true
        else
            dush_existing /var/lib/containers/storage || true
        fi
    fi
else
    echo "podman not installed"
fi
if have buildah; then
    b_cnt="$(buildah containers -q 2>/dev/null | wc -l)"
    printf 'Buildah working containers: %s\n' "$b_cnt"
fi
[ -d "$H/.local/share/containers/cache" ] && dush_existing "$H/.local/share/containers/cache"

section "GROUP 6 [CONTAINERS]: Docker"
if have docker && docker info >/dev/null 2>&1; then
    docker system df 2>/dev/null
    echo "-- Docker unused volumes (NEVER auto-cleaned; separate confirmation) --"
    docker volume ls -qf dangling=true 2>/dev/null || true
elif [ -e /var/lib/docker ]; then
    echo "docker daemon not accessible as current user; storage dir status:"
    dush_existing /var/lib/docker || true
else
    echo "docker not installed or daemon not running"
fi

section "GROUP 6 [FLATPAK & APPIMAGE] (Snap intentionally unsupported)"
if have flatpak; then
    dush_existing "$H/.local/share/flatpak" /var/lib/flatpak || true
    echo "-- Installed Flatpak runtimes --"
    flatpak list --runtime --columns=application,branch,installation,size 2>/dev/null | head -n 25
    if [ -d "$H/.var/app" ]; then
        mapfile -t installed_fp < <(flatpak list --app --columns=application 2>/dev/null | sort -u)
        found_fp_orphan=0
        while IFS= read -r -d '' vdir; do
            appid="$(basename "$vdir")"
            is_inst=0
            for ip in "${installed_fp[@]}"; do
                if [ "$ip" = "$appid" ]; then
                    is_inst=1
                    break
                fi
            done
            if [ "$is_inst" -eq 0 ]; then
                printf 'orphaned Flatpak data [APP-DATA]: %s\t%s\n' \
                    "$(du -sh -- "$vdir" 2>/dev/null | cut -f1)" "$vdir"
                found_fp_orphan=1
            fi
        done < <(find "$H/.var/app" -mindepth 1 -maxdepth 1 -type d -print0 2>/dev/null)
        [ "$found_fp_orphan" -eq 0 ] && echo "orphaned ~/.var/app directories: none"
    fi
else
    echo "flatpak not installed"
fi

echo "-- AppImages (common locations — surfaced for individual selection only) --"
appimage_dirs=()
for ad in "$H/Applications" "$H/Downloads" "$H/.local/bin" "$H/bin"; do
    [ -d "$ad" ] && appimage_dirs+=("$ad")
done
if [ "${#appimage_dirs[@]}" -gt 0 ]; then
    mapfile -t appimages < <(
        find "${appimage_dirs[@]}" -maxdepth 2 -type f \( -iname '*.AppImage' -o -iname '*.AppImage.zs-old' \) \
            -printf '%s\t%TY-%Tm-%Td\t%p\n' 2>/dev/null | sort -rn
    )
    if [ "${#appimages[@]}" -gt 0 ]; then
        for ai in "${appimages[@]}"; do
            aisize="${ai%%$'\t'*}"
            airest="${ai#*$'\t'}"
            aidate="${airest%%$'\t'*}"
            aipath="${airest#*$'\t'}"
            printf '  %10s  %s  %s\n' "$(human_bytes "$aisize")" "$aidate" "$aipath"
        done
    else
        echo "  none"
    fi
else
    echo "  none"
fi
mapfile -t appimage_caches < <(find "$H/.cache" -maxdepth 1 -iname 'appimage*' 2>/dev/null)
[ "${#appimage_caches[@]}" -gt 0 ] && dush_existing "${appimage_caches[@]}"

section "GROUP 6 [VMs & HYPERVISORS — SEPARATE CONFIRMATION]"
vm_paths=(
    "/var/lib/libvirt/images"
    "$H/.local/share/libvirt/images"
    "$H/.local/share/gnome-boxes/images"
    "$H/VirtualBox VMs"
    "$H/vmware"
    "$H/.vagrant.d/boxes"
    "$H/.local/share/containers/podman/machine"
    "$H/.lima"
)
dush_existing "${vm_paths[@]}" || echo "none"

# ============================================================================
# LARGE PERSONAL FILES (> THRESHOLD)
# ============================================================================
section "LARGE PERSONAL FILES (> ${THRESHOLD}, home only, caches/VCS/containers excluded)"
find "$H" -xdev -type f -size "+${THRESHOLD}" \
    -not -path "$H/.cache/*" \
    -not -path "*/node_modules/*" \
    -not -path "*/.git/*" \
    -not -path "$H/.local/share/Trash/*" \
    -not -path "$H/.cargo/*" \
    -not -path "$H/.rustup/*" \
    -not -path "$H/.npm/*" \
    -not -path "$H/.bun/*" \
    -not -path "$H/go/pkg/*" \
    -not -path "$H/.gradle/*" \
    -not -path "$H/.m2/*" \
    -not -path "$H/.nuget/*" \
    -not -path "$H/.conda/*" \
    -not -path "$H/.ollama/*" \
    -not -path "$H/.local/share/flatpak/*" \
    -not -path "$H/.local/share/containers/*" \
    -not -path "$H/.local/share/docker/*" \
    -not -path "$H/.local/share/libvirt/*" \
    -not -path "$H/.local/share/gnome-boxes/*" \
    -not -path "$H/VirtualBox VMs/*" \
    -not -path "$H/vmware/*" \
    -not -path "$H/.vagrant.d/*" \
    -printf '%s\t%TY-%Tm-%Td\t%p\n' 2>/dev/null \
  | sort -rn | head -n 50 \
  | awk -F'\t' '{
        cmd = "numfmt --to=iec " $1
        if ((cmd | getline s) <= 0) s = $1 "B"
        close(cmd)
        flag = ($3 ~ /\/\./) ? "  [APP-DATA]" : ""
        printf "%3d. %8s  %s  %s%s\n", NR, s, $2, $3, flag
    }'
echo "(files marked [APP-DATA] live under hidden dirs: application-internal data; deleting may break or wipe the owning app)"

# ============================================================================
# PREVENTIVE SUSE MAINTENANCE TIMERS & BASELINE
# ============================================================================
section "SUSE HYGIENE TIMERS & SETTINGS (READ-ONLY CHECK FOR PHASE 5)"
if have systemctl; then
    for unit in snapper-cleanup.timer btrfs-balance.timer btrfs-scrub.timer purge-kernels.service fstrim.timer; do
        if ! state="$(systemctl is-enabled "$unit" 2>/dev/null)"; then
            [ -z "$state" ] && state="not-installed"
        fi
        printf '  %-26s %s\n' "${unit}:" "$state"
    done
fi
j_max="$(awk -F= '/^[[:space:]]*SystemMaxUse[[:space:]]*=/ {print $2}' /etc/systemd/journald.conf /etc/systemd/journald.conf.d/*.conf 2>/dev/null | tail -n1)"
printf '  %-26s %s\n' "journald SystemMaxUse:" "${j_max:-unset (systemd default)}"

section "DISK USAGE BASELINE"
df -h / "$H" 2>/dev/null | awk '!seen[$0]++'
if have btrfs && [ "$ROOT_FS" = "btrfs" ]; then
    echo "-- Btrfs df (/) --"
    btrfs filesystem df / 2>/dev/null || true
fi

echo
echo "scan complete — nothing was deleted."
