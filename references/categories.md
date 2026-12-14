# free-my-geeko — Cleanup Command Reference (openSUSE & SLES/SLED)

Per-category cleanup commands for openSUSE (Tumbleweed, Slowroll, Leap 15.x/16.x+, MicroOS, Aeon, Kalpa) and SUSE Linux Enterprise (SLES/SLED 15.x/16.x+).
Run these **only after Phase 3 confirmation**, and only for the specific groups, sub-confirmations, or files the user approved. Anything not listed here is out of scope: never improvise deletion targets.

Note: `Leap Micro` and `SLE Micro` merged into **openSUSE Leap** and **SLES** starting with **16.1** (as immutable/transactional deployment modes). Detect immutability dynamically via read-only `/` or `transactional-update`, not outdated distro names.

Legend: 🔑 = requires `sudo` · ⚠ = requires its own dedicated separate confirmation · 🧊 = transactional/immutable root note

---

## Group 1 — System, Zypper, Kernels & Logs

### 1.1 Zypper package & metadata cache (`/var/cache/zypp`) 🔑
Default group clean (removes downloaded `.rpm` / `.drpm` packages only, preserving repo metadata so the next install/search is instant):
```bash
sudo zypper --non-interactive clean
```
Opt-in full wipe (removes cached RPMs **and** raw/solv repo metadata — run **only** if the user explicitly requested full metadata wipe):
```bash
sudo zypper --non-interactive clean --all
```
🧊 Safe on both mutable and transactional/immutable systems because `/var/cache/zypp` lives on writable `/var`.

### 1.2 Unneeded dependencies (`zypper packages --unneeded`) 🔑 ⚠ 🧊
Show the exact package list to the user first. Exclude any load-bearing package (`kernel-*`, `*-firmware`, `nvidia*`, `mesa*`, `systemd*`, `grub2*`, `btrfsprogs`, `snapper`, `zypper`, `dracut`, `wicked`, `NetworkManager`, `podman`, `docker`, `distrobox`, `flatpak`).

On **mutable** systems (Tumbleweed, Slowroll, mutable Leap / SLES / SLED):
```bash
sudo zypper --non-interactive remove --clean-deps <approved-pkg-1> <approved-pkg-2>
```
🧊 On **transactional/immutable** systems (MicroOS, Aeon, Kalpa, immutable Leap 16+ / SLES 16+):
- Warn the user first that `transactional-update pkg remove` creates a new Btrfs root snapshot, requires a **reboot** to take effect, and will not free disk blocks until older snapshots containing those packages age out via Snapper.
- Only if explicitly confirmed after that warning:
```bash
sudo transactional-update --non-interactive pkg remove <approved-pkg-1> <approved-pkg-2>
```

### 1.3 Orphaned / repo-less packages (`zypper packages --orphaned`) 🔑 ⚠ 🧊
**Extra caution:** On openSUSE/SLES, `--orphaned` means "installed package not backed by any currently enabled repository" (`@System`).
- `i+` entries are **user-installed** packages — frequently intentional third-party/local RPMs (custom browsers, VMware, Zoom, vendor drivers, local `rpmbuild` installs). **Highlight `i+` packages and never auto-select them.**
- `i` entries are auto-installed dependencies left behind after repo changes or upstream package renames.
- Require explicit confirmation of exact package names before running:
```bash
sudo zypper --non-interactive remove <approved-orphan-1> <approved-orphan-2>
```
(Or via `sudo transactional-update --non-interactive pkg remove ...` on transactional systems after warning.)

### 1.4 Old multiversion kernels (`zypper purge-kernels`) 🔑 ⚠ 🧊
Never remove the currently running kernel (`uname -r`) or the latest installed kernel!
Preview first (using built-in `zypper purge-kernels` on Tumbleweed / Leap 16+ / SLES 16+, or legacy `/usr/sbin/purge-kernels` on Leap 15 / SLES 15):
```bash
sudo zypper --non-interactive --no-refresh purge-kernels --dry-run
# Legacy fallback on older SLES/Leap 15.x: sudo /usr/sbin/purge-kernels --test
```
If the preview looks safe and approved:
```bash
sudo zypper --non-interactive purge-kernels
# Legacy fallback on older SLES/Leap 15.x: sudo /usr/sbin/purge-kernels
```
🧊 On transactional systems, warn that kernel cleanup is managed across transactional snapshots (`transactional-update` / Snapper) rather than direct live `/usr/lib/modules` mutation.

### 1.5 systemd journal & coredumps 🔑
Use the configured `--journal-size` (default `200M`):
```bash
sudo journalctl --vacuum-size=200M
sudo find /var/lib/systemd/coredump -mindepth 1 -maxdepth 1 -type f -delete
```
(Keep `/var/lib/systemd/coredump` directory itself intact.)

### 1.6 SUSE logs, Myrlyn/libzypp archives, supportconfig & crash dumps 🔑
- **Never** delete active log files (`/var/log/zypper.log`, `/var/log/zypp/history`, `/var/log/messages`). Only delete rotated/compressed archives!
- Note: **YaST is retired** on modern openSUSE/SUSE (16.x+ / Tumbleweed) and replaced by **Myrlyn** for GUI software management, though older or upgraded systems may still retain legacy `/var/log/YaST2` logs.
```bash
# Rotated Zypper / Myrlyn logs only (keep active logs!)
sudo find /var/log -maxdepth 1 -type f \( -name 'zypper.log-*' -o -name 'zypper.log.*.gz' -o -name 'zypper.log.*.xz' -o -name 'myrlyn*.old' -o -name 'myrlyn*.gz' -o -name 'myrlyn*.xz' \) -delete

# Legacy YaST2 rotated archives (if /var/log/YaST2 exists)
[ -d /var/log/YaST2 ] && sudo find /var/log/YaST2 -type f \( -name '*.gz' -o -name '*.xz' -o -name '*.old' -o -name 'y2log-*' \) -delete

# SUSE supportconfig diagnostic tarballs & checksums (only if user approved)
sudo find /var/log -maxdepth 1 -type f \( -name 'scc_*' -o -name 'nts_*' \) -delete

# Crash / kdump dumps (only if user approved)
[ -d /var/crash ] && sudo find /var/crash -mindepth 1 -maxdepth 1 -exec rm -rf -- {} +

# Age-based /tmp and /var/tmp cleanup respecting systemd tmpfiles.d rules (never raw rm -rf /tmp/*!)
sudo systemd-tmpfiles --clean
```

### 1.7 `/etc` `.rpmnew` / `.rpmsave` config drift (READ-ONLY — NEVER DELETE)
Never delete `.rpmnew`, `.rpmsave`, or `.rpmorig` files. Only advise the user in Phase 2/5 to reconcile them interactively with:
```bash
sudo /usr/sbin/rpmconfigcheck
```

---

## Group 2 — Snapper & Btrfs 🔑 ⚠ (ALWAYS SEPARATE CONFIRMATION)

Snapper snapshots often consume the most disk space on openSUSE and SLES, **but snapshots are system rollback points**.
- **NEVER** run `rm -rf` inside `/.snapshots`.
- **NEVER** delete snapshot `#0` (current), the active default btrfs subvolume, the currently mounted root snapshot, or snapshots marked `important=yes` without explicit user direction.
- Clean **only** via Snapper's built-in cleanup algorithms after dedicated confirmation:

```bash
# Prune pre/post pairs that made zero filesystem diff (100% safe, zero rollback loss)
sudo /usr/sbin/snapper cleanup empty-pre-post

# Apply configured numbered retention limits (/etc/snapper/configs/root NUMBER_LIMIT*)
sudo /usr/sbin/snapper cleanup number

# Apply configured timeline retention limits (TIMELINE_LIMIT_*)
sudo /usr/sbin/snapper cleanup timeline
```
If multiple Snapper configs exist (check `snapper list-configs`, e.g. `root` and `home`), run with `-c <config>` for each confirmed config.
Optionally trigger Btrfs background quota rescan / sync so freed space reflects accurately:
```bash
sudo /usr/sbin/btrfs filesystem sync /
```

---

## Group 3 — SUSE Packaging: OBS/`osc`, `rpmbuild` & KIWI NG ⚠ (ALWAYS SEPARATE CONFIRMATION)

Always confirm separately so an in-progress package or appliance build is never interrupted!

### 3.1 Open Build Service (`osc` / `build`) 🔑 (for `/var/tmp/build-root*`)
```bash
# User-level osc download/API cache
rm -rf -- ~/.cache/osc

# Local OBS chroot/VM build roots in /var/tmp (requires sudo because chroots contain root-owned files)
# Check first that no `osc build` or `/usr/bin/build` process is currently running!
pgrep -fa '(osc.*build|/usr/bin/build)' || sudo rm -rf -- /var/tmp/build-root* /var/tmp/osbuild*
```
**Safety rule:** If `pgrep` detects a running `osc build` or `kiwi` process, **skip** build-root deletion and warn the user!

### 3.2 Local `rpmbuild` trees
- **Hard protection:** **NEVER** delete `~/rpmbuild/SPECS` or `~/rpmbuild/SOURCES`! Those contain the packager's source work.
- Default packaging clean targets transient `BUILD` and `BUILDROOT` only:
```bash
rm -rf -- ~/rpmbuild/BUILD/* ~/rpmbuild/BUILDROOT/*
```
- Built output packages (`~/rpmbuild/RPMS/*`, `~/rpmbuild/SRPMS/*`) may only be cleaned if the user explicitly confirms removing built RPM artifacts too.

### 3.3 KIWI NG appliance builder caches 🔑
```bash
pgrep -fa 'kiwi' || {
    rm -rf -- ~/.cache/kiwi
    [ -d /var/cache/kiwi ] && sudo find /var/cache/kiwi -mindepth 1 -maxdepth 1 -exec rm -rf -- {} +
}
```

---

## Group 4 — User, Desktop & Gaming Caches

All user-owned; **never use `sudo`** in Group 4.

### 4.1 Core user caches, thumbnails & Trash
```bash
rm -rf -- ~/.cache/thumbnails
rm -rf -- ~/.local/share/Trash/files/* ~/.local/share/Trash/info/*
```

### 4.2 Browser caches ONLY (NEVER touch browser profiles!)
- **Forbidden:** `~/.mozilla`, `~/.config/chromium`, `~/.config/google-chrome`, `~/.config/BraveSoftware`, `~/.config/vivaldi`, `~/.var/app/*/config` (bookmarks, passwords, sessions, extensions!).
- **Allowed cache directories only:**
```bash
rm -rf -- ~/.cache/mozilla ~/.cache/chromium ~/.cache/google-chrome \
          ~/.cache/BraveSoftware ~/.cache/vivaldi ~/.cache/opera \
          ~/.cache/librewolf ~/.cache/floorp ~/.cache/zen \
          ~/.cache/helium ~/.cache/net.imput.helium ~/.cache/microsoft-edge

# Flatpak browser caches (ONLY the /cache subdir inside ~/.var/app/<browser-id>/cache!)
rm -rf -- ~/.var/app/org.mozilla.firefox/cache/* \
          ~/.var/app/org.chromium.Chromium/cache/* \
          ~/.var/app/com.google.Chrome/cache/* \
          ~/.var/app/com.brave.Browser/cache/* \
          ~/.var/app/io.gitlab.librewolf-community/cache/* \
          ~/.var/app/app.zen_browser.zen/cache/* \
          ~/.var/app/one.ablaze.floorp/cache/* \
          ~/.var/app/com.vivaldi.Vivaldi/cache/*
```

### 4.3 KDE Plasma, GNOME, Myrlyn & desktop caches
```bash
rm -rf -- ~/.cache/plasmashell ~/.cache/krunner ~/.cache/qmlcache \
          ~/.cache/drkonqi ~/.cache/discover ~/.cache/myrlyn ~/.cache/Myrlyn \
          ~/.cache/tracker3 ~/.cache/gnome-software ~/.cache/epiphany \
          ~/.cache/fontconfig ~/.cache/gstreamer-1.0 ~/.cache/pipewire
find ~/.cache -maxdepth 1 \( -name 'ksycoca*' -o -name 'qtshadercache*' -o -name '*.kcache*' \) -exec rm -rf -- {} +
```
- **KDE Baloo index (`~/.local/share/baloo`)**: Do **not** wipe silently during group clean. If oversized and the user explicitly asks to reset Baloo, use `balooctl6 purge` (or `balooctl purge` on Plasma 5).

### 4.4 Communication & Electron app caches (NEVER profiles/settings/workspaces!)
Clean **only** transient cache subdirectories (`Cache`, `Code Cache`, `GPUCache`, `DawnCache`, `CachedData`, `CachedExtensionVSIXs`):
```bash
rm -rf -- \
    ~/.config/discord/Cache ~/.config/discord/"Code Cache" ~/.config/discord/GPUCache ~/.config/discord/DawnCache \
    ~/.config/vesktop/sessionData/Cache ~/.config/vesktop/sessionData/"Code Cache" ~/.config/vesktop/sessionData/GPUCache \
    ~/.config/Slack/Cache ~/.config/Slack/"Code Cache" ~/.config/Slack/GPUCache ~/.config/Slack/"Service Worker"/CacheStorage \
    ~/.config/Element/Cache ~/.config/Element/"Code Cache" ~/.config/Element/GPUCache \
    ~/.config/teams-for-linux/Cache ~/.config/teams-for-linux/"Code Cache" \
    ~/.config/Code/Cache ~/.config/Code/CachedData ~/.config/Code/CachedExtensionVSIXs ~/.config/Code/GPUCache \
    ~/.config/VSCodium/Cache ~/.config/VSCodium/CachedData ~/.config/VSCodium/CachedExtensionVSIXs ~/.config/VSCodium/GPUCache
```
(Apply the same exact subdirectory restriction for Flatpak equivalents under `~/.var/app/<app-id>/config/<App>/Cache`, etc.)

### 4.5 GPU shader & Linux gaming caches
Note: Clearing GPU/Steam shader caches is safe, though games may briefly recompile shaders on next launch. Do not clear while a game or Steam download is actively running!
```bash
rm -rf -- ~/.cache/mesa_shader_cache ~/.cache/mesa_shader_cache_db ~/.cache/mesa_shader_cache_sf \
          ~/.cache/nvidia/GLCache ~/.nv/ComputeCache ~/.cache/AMD \
          ~/.cache/lutris ~/.cache/heroic ~/.cache/bottles ~/.cache/winetricks \
          ~/.local/share/Steam/steamapps/shadercache/* \
          ~/.local/share/Steam/steamapps/temp/* \
          ~/.var/app/com.valvesoftware.Steam/.local/share/Steam/steamapps/shadercache/* \
          ~/.var/app/com.valvesoftware.Steam/.local/share/Steam/steamapps/temp/* \
          ~/.var/app/net.lutris.Lutris/cache/* \
          ~/.var/app/com.heroicgameslauncher.hgl/cache/* \
          ~/.var/app/com.usebottles.bottles/cache/*
find ~/.cache -maxdepth 1 -name 'radv_builtin_shaders*' -exec rm -rf -- {} +
```
⚠ **Orphaned Steam Proton `compatdata/<appid>` prefixes (SEPARATE CONFIRMATION):**
- **NEVER** clean `compatdata` in the normal Group 4 clean! Proton prefixes contain `drive_c` Windows user profiles and local game save files (plus non-Steam game shortcuts use random numeric AppIDs without `appmanifest_*.acf`).
- Only delete specific `compatdata/<appid>` directories that the user explicitly selected in a dedicated confirmation prompt:
```bash
rm -rf -- "/exact/confirmed/path/to/steamapps/compatdata/<appid>"
```

---

## Group 5 — Dev, AI & Stale Build Artifacts

### 5.1 Language, compiler, cloud-native & alternative package manager caches
```bash
# Python
pip cache purge 2>/dev/null || rm -rf -- ~/.cache/pip
uv cache clean 2>/dev/null || rm -rf -- ~/.cache/uv
rm -rf -- ~/.cache/pypoetry ~/.local/pipx/.cache ~/.cache/rattler
conda clean --all -y 2>/dev/null || rm -rf -- ~/.conda/pkgs ~/conda/pkgs ~/miniforge3/pkgs ~/miniconda3/pkgs

# JS / TS
npm cache clean --force 2>/dev/null || rm -rf -- ~/.npm/_cacache ~/.npm/_npx
pnpm store prune 2>/dev/null || rm -rf -- ~/.cache/pnpm
rm -rf -- ~/.cache/yarn ~/.bun/install/cache ~/.cache/deno

# Rust / Go / Zig / C / C++
rm -rf -- ~/.cargo/registry/cache ~/.cargo/registry/src ~/.cargo/git
go clean -modcache 2>/dev/null
go clean -cache 2>/dev/null || rm -rf -- ~/.cache/go-build
rm -rf -- ~/.cache/zig
ccache --clear 2>/dev/null || rm -rf -- ~/.cache/ccache
rm -rf -- ~/.cache/sccache

# JVM / PHP / .NET / Ruby
rm -rf -- ~/.gradle/caches ~/.cache/composer ~/.cache/gem
dotnet nuget locals all --clear 2>/dev/null || rm -rf -- ~/.nuget/packages
# Note: ~/.m2/repository can be large to re-download; include if user confirmed Dev caches (mention re-download cost)
rm -rf -- ~/.m2/repository

# Cloud-native / IaC
rm -rf -- ~/.cache/helm ~/.terraform.d/plugin-cache/* ~/.opentofu.d/plugin-cache/* \
          ~/.kube/cache ~/.kube/http-cache ~/.minikube/cache

# Optional alternative package managers (only if installed and confirmed)
command -v brew >/dev/null 2>&1 && brew cleanup -s 2>/dev/null
command -v nix-collect-garbage >/dev/null 2>&1 && nix-collect-garbage 2>/dev/null
```

### 5.2 Local AI / ML model & dataset caches ⚠ (ALWAYS SEPARATE CONFIRMATION)
**NEVER** delete HuggingFace, Ollama, PyTorch, vLLM, or `llama.cpp` caches during a standard Group 5 clean — models are often tens of gigabytes and slow to re-pull.
Only clean items explicitly confirmed in their own separate prompt:
```bash
# Ollama: remove specific confirmed model tags via CLI rather than corrupting blob store
ollama rm <confirmed-model:tag>

# HuggingFace / Torch / vLLM / llama.cpp / LM Studio (only when explicitly confirmed)
rm -rf -- ~/.cache/huggingface/hub/* ~/.cache/huggingface/datasets/*
rm -rf -- ~/.cache/torch ~/.cache/vllm ~/.cache/llama.cpp
```

### 5.3 Stale project build artifacts (`--stale-days`, default 30+ days) ⚠
Always show the exact list of detected stale directories (`node_modules`, `.next`, `.nuxt`, `.astro`, `.svelte-kit`, `.turbo`, `.parcel-cache`, `.angular`, verified Rust/Maven `target`, verified Python `.venv`/`venv`/`.tox`/`.nox`/`.pytest_cache`/`.mypy_cache`/`.ruff_cache`, verified CMake/Ninja `build`, verified `.gradle`) and delete **only** the exact confirmed paths:
```bash
rm -rf -- "/exact/confirmed/project/path/<artifact-dir>"
```
Never delete a `target/`, `build/`, or `venv/` directory unless verified by `scan.sh` (`Cargo.toml`/`pom.xml`, `CMakeCache.txt`/`build.ninja`, `pyvenv.cfg`).

---

## Group 6 — Containers, Flatpak, AppImages & VMs

### 6.1 Podman (rootless & rootful) + Distrobox Protection
**CRITICAL SUSE / Aeon / Kalpa RULE:** `podman system prune` deletes **all** stopped containers — which would destroy stopped **Distrobox** environments!
Always protect Distrobox containers (`label!=manager=distrobox`) by default:
```bash
# Rootless Podman (Distrobox-safe!)
podman container prune -f --filter "label!=manager=distrobox"
podman image prune -f
podman builder prune -f 2>/dev/null || true

# Rootful Podman (only if rootful storage is used and user confirmed sudo/rootful prune)
sudo podman container prune -f --filter "label!=manager=distrobox"
sudo podman image prune -f
sudo podman builder prune -f 2>/dev/null || true
```
- **Podman volumes** (`podman volume rm <name>`) and **Distrobox containers** (`distrobox rm <name>`) are **NEVER** part of group clean — require separate explicit confirmation listing exact names!
- **Buildah** working containers (only if confirmed and no build is active): `buildah rm --all` and `rm -rf -- ~/.local/share/containers/cache/*`.

### 6.2 Docker
```bash
docker system prune -f            # safe: never touches volumes
```
⚠ **Unused Docker volumes** — separate explicit confirmation listing exact volume names:
```bash
docker volume rm <confirmed-volume-1> <confirmed-volume-2>
```
Never run `docker system prune --volumes` or `docker volume prune` blindly.

### 6.3 Flatpak & AppImages (Snap / `snapd` intentionally unsupported)
```bash
flatpak uninstall --unused -y
flatpak uninstall --user --unused -y 2>/dev/null || true
flatpak repair --user 2>/dev/null || true
```
- **Orphaned `~/.var/app/<app-id>` directories**: Flagged `[APP-DATA]`; only remove exact app directories confirmed in a separate prompt (`rm -rf -- ~/.var/app/<confirmed-id>`).
- **AppImage caches**: `rm -rf -- ~/.cache/appimage*` (safe in Group 6).
- **`.AppImage` executable files** (`~/Applications`, `~/Downloads`, `~/.local/bin`, `~/bin`): Treat like personal files — **never bulk-delete**! Only delete exact `.AppImage` files the user individually selected (`rm -f -- "/exact/path/App.AppImage"`).

### 6.4 Virtual Machine & Hypervisor Disk Pools ⚠ (ALWAYS SEPARATE CONFIRMATION)
VM disk images (`/var/lib/libvirt/images`, `~/.local/share/libvirt/images`, `~/.local/share/gnome-boxes/images`, `~/VirtualBox VMs`, `~/vmware`, `~/.vagrant.d/boxes`, `~/.local/share/containers/podman/machine`, `~/.lima`) hold full guest operating systems and user data.
- **NEVER** include VM images in group clean.
- Only delete specific VM images or Vagrant boxes that the user explicitly named/selected in a dedicated confirmation prompt (preferring `virsh vol-delete`, `vagrant box remove`, or `podman machine rm` when appropriate).

---

## Large Personal Files (Phase 3b per-file selections)

One `rm -f` per individually confirmed file, exact quoted path, verified to exist and be a regular file (`[ -f "$path" ]`):
```bash
[ -f "/home/user/exact/path/file.iso" ] && rm -f -- "/home/user/exact/path/file.iso"
```
Never glob, never match substrings, never recurse (`-r`) on personal file selections.

---

## Post-Clean Verification & Phase 5 SUSE Hygiene Checks

Re-measure disk & Btrfs usage:
```bash
df -h / "$HOME" | awk '!seen[$0]++'
/usr/sbin/btrfs filesystem usage -h / 2>/dev/null || /usr/sbin/btrfs filesystem df / 2>/dev/null || true
```
Compare against the Phase 1 baseline. If any of the following SUSE preventive maintenance units were reported as `disabled` / `unset` in Phase 1, mention them as gentle **optional** recommendations (never enable or edit them unasked):
- `snapper-cleanup.timer` (`sudo systemctl enable --now snapper-cleanup.timer`)
- `btrfsmaintenance` timers on Btrfs (`btrfs-balance.timer`, `btrfs-scrub.timer`)
- `purge-kernels.service` (`sudo systemctl enable --now purge-kernels.service`)
- `fstrim.timer` (`sudo systemctl enable --now fstrim.timer`)
- `SystemMaxUse=200M` in `/etc/systemd/journald.conf.d/size.conf`
- Disabling unnecessary `keeppackages=1` in Myrlyn or `/etc/zypp/repos.d/*.repo`
