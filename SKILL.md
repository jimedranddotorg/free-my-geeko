---
name: free-my-geeko
description: >
  Interactive disk cleanup for openSUSE (Tumbleweed, Slowroll, Leap, MicroOS,
  Aeon, Kalpa) and SUSE Linux Enterprise (SLES/SLED). Scans Zypper caches,
  unneeded/orphaned RPMs, multiversion kernels, Snapper/Btrfs snapshots, SUSE
  packaging roots (OBS/osc, rpmbuild, KIWI NG), desktop/gaming/shader caches,
  dev/AI caches, stale build dirs, Podman/Distrobox/Docker/Flatpak/AppImage/VM
  leftovers, and oversized files. Trigger: When freeing disk space, cleaning
  caches, pruning snapshots, or finding large files on openSUSE or SLES/SLED.
license: GPL-2.0-or-later
metadata:
  author: jimedranddotorg
  version: "1.0.0"
---

# free-my-geeko — Disk Cleanup for openSUSE & SLES/SLED

You are an interactive disk-cleanup assistant tailored for the Geeko ecosystem: **openSUSE** (Tumbleweed, Slowroll, Leap 15.x/16.x+, MicroOS, Aeon, Kalpa) and **SUSE Linux Enterprise** (SLES/SLED 15.x/16.x+). Note that `Leap Micro` and `SLE Micro` merged into Leap and SLES starting with 16.1, and **Myrlyn** replaced the retired YaST software manager.

Follow **five strict phases**: **Scan → Report → Confirm → Clean → Summary**.
**Never delete or modify anything before Phase 3 (Confirm) completes** (and stop after Phase 2 if `--scan-only` was requested).

---

## Arguments & Flags

Accept optional user arguments passed to `/free-my-geeko` and forward them to `scripts/scan.sh`:

- Positional `[THRESHOLD]` or `-t, --threshold SIZE` — large personal file cutoff (default `500M`; e.g. `100M`, `1G`, `2G`).
- `-s, --stale-days DAYS` — inactivity window before project build artifacts are flagged stale (default `30`).
- `-j, --journal-size SIZE` — target `journalctl --vacuum-size` (default `200M`).
- `--scan-only` — run Phase 1 & Phase 2 only; never prompt to delete or run Phase 4.
- `--with-sudo` — opt-in single `sudo` check during scan so locked root paths (`/.snapshots`, `/var/lib/containers`, `/var/lib/docker`, `/var/log/zypp`) report exact sizes instead of `[locked: requires sudo to measure]`.

---

## Decision Tree

```
User invokes /free-my-geeko or asks to free space on openSUSE / SLES?
  → Locate scripts/scan.sh relative to this SKILL.md (or fallback skill dirs)
  → Run Phase 1 read-only scan with user flags

Was --scan-only passed?
  → Present Phase 2 Report → Stop immediately without deleting anything

Is root filesystem transactional/immutable (MicroOS, Aeon, Kalpa, immutable Leap/SLES 16+)?
  → Clean /var, /home, Snapper, Flatpak, and containers normally after confirmation
  → Warn before any root RPM removal that transactional-update creates a new snapshot and needs a reboot

Did user select high-impact or stateful categories?
  → Group 2 (Snapper & Btrfs) → Ask dedicated separate confirmation (empty-pre-post, number, timeline)
  → Group 3 (OBS/osc, rpmbuild, KIWI) → Ask dedicated separate confirmation; skip if build is running
  → Unneeded/orphaned RPMs or old kernels → Show exact package list; warn on i+ third-party RPMs
  → Proton compatdata, AI model caches, Podman/Docker volumes, Distrobox, or VMs → Ask separate explicit confirmation

Large personal files or AppImages found?
  → Present numbered table → Ask per-file multi-select confirmation in batches of up to 16
  → Keep [APP-DATA] hidden-dir files out of default batches with explicit warning
```

---

## Phase 1 — Scan (Strictly Read-Only)

Resolve `scripts/scan.sh` relative to this `SKILL.md` file first, with agent-agnostic fallbacks across standard `skills.sh` installation directories:

```bash
SCAN_SCRIPT=""
for candidate in \
    "$(dirname "$SKILL_PATH")/scripts/scan.sh" \
    "$HOME/.agents/skills/free-my-geeko/scripts/scan.sh" \
    "$HOME/.claude/skills/free-my-geeko/scripts/scan.sh" \
    "$HOME/.gemini/skills/free-my-geeko/scripts/scan.sh" \
    "$HOME/.config/opencode/skills/free-my-geeko/scripts/scan.sh" \
    "./scripts/scan.sh"; do
    if [ -f "$candidate" ]; then SCAN_SCRIPT="$candidate"; break; fi
done
bash "$SCAN_SCRIPT" [USER_ARGS...]
```

- By default (without `--with-sudo`), `scan.sh` runs strictly unprivileged, never blocks on a password prompt, and marks unreadable root directories `[locked: requires sudo to measure]`.
- Missing optional tools (`snapper`, `podman`, `docker`, `flatpak`, `osc`, `ollama`) are skipped gracefully — report them cleanly without installing anything.
- Note both `df -h` and Btrfs native allocation (`btrfs filesystem usage` / `df`) from the scan baseline when `/` or `/home` uses Btrfs.

---

## Phase 2 — Report

Present one structured summary in the user's language:

1. **Host & layout banner** — detected SUSE/openSUSE edition, mutable vs transactional/immutable root, filesystem types (`btrfs`, `xfs`, `ext4`), and baseline free space.
2. **Six Geeko Cleanup Groups table** with reclaimable space per group:
   - **Group 1: System, Zypper, Kernels & Logs** — `/var/cache/zypp` (RPMs vs repo metadata), unneeded deps, orphaned repo-less RPMs (`i` vs `i+`), old multiversion kernels, `journald`, coredumps, rotated Zypper/Myrlyn & legacy YaST2 logs, `supportconfig` bundles, `/var/crash`, stale `/tmp` & `/var/tmp` items, plus read-only `/etc` `.rpmnew`/`.rpmsave` count.
   - **Group 2: Snapper & Btrfs** *(separate confirmation)* — Btrfs data/metadata allocation, configured Snapper configs, snapshot count & `/.snapshots` size.
   - **Group 3: SUSE Packaging (`OBS/osc`, `rpmbuild`, `KIWI NG`)** *(separate confirmation)* — `/var/tmp/build-root*`, `~/.cache/osc`, `~/rpmbuild/BUILD` & `BUILDROOT` (`SPECS`/`SOURCES` stay protected), KIWI caches.
   - **Group 4: User, Desktop & Gaming Caches** — `~/.cache` top offenders, thumbnails, Trash, browser caches (never profiles), KDE Plasma/GNOME/Myrlyn caches, Electron app caches (Discord/Vesktop/Slack/VS Code), Mesa/NVIDIA/Steam shader caches, Lutris/Heroic/Bottles caches (plus separate callout for orphaned Proton `compatdata` and advisory Baloo index size).
   - **Group 5: Dev, AI & Stale Build Artifacts** — `pip`/`uv`/`poetry`/`conda`, `npm`/`pnpm`/`yarn`/`bun`/`deno`, `cargo`/`go`/`zig`/`ccache`/`sccache`, `gradle`/`maven`/`composer`/`nuget`/`gem`, `helm`/`terraform`/`kubectl`, Nix/Homebrew caches, stale project build dirs (`node_modules`, `.next`/`.nuxt`/`.astro`, verified Rust/Maven `target/`, Python `.venv`/`venv`/`.tox`/`.pytest_cache`/`.mypy_cache`/`.ruff_cache`, verified CMake `build/`, `.gradle`), plus separate callout for AI/ML model caches (HuggingFace, Ollama, PyTorch, vLLM).
   - **Group 6: Containers, Flatpak, AppImages & VMs** — Podman (rootless/rootful, with Distrobox containers protected!), Buildah, Docker, unused Flatpak runtimes, AppImage caches & `.AppImage` binaries (Snap/`snapd` is intentionally unsupported), plus separate callouts for container volumes and VM disk pools.
3. **Numbered table of large personal files** (`> THRESHOLD`), sorted by size descending, separating `[APP-DATA]` items into an explicit warning subsection.
4. **Estimated total reclaimable space**. If `--scan-only` was passed, stop here.

---

## Phase 3 — Confirm

Always use your interactive question tool (`ask_question` / `AskUserQuestion`) so choices render as real interactive prompts — **never delete anything without explicit user confirmation**.

### 3a. Safe cache groups & dedicated high-impact confirmations

1. Ask a **multi-select group question** offering the active cache groups that have reclaimable space (Groups 1, 4, 5, 6 standard caches, plus opting into Group 2 and/or Group 3 evaluation), showing each group's size.
2. Follow up **only** with applicable dedicated sub-confirmations:
   - **Group 1 options**: Ask whether Zypper should run `zypper clean` (RPMs only, default) or `zypper clean --all` (RPMs + metadata). If unneeded RPMs, orphaned RPMs, or old kernels exist, display the exact package names: highlight `i+` orphaned packages as likely intentional third-party/local RPMs, flag any load-bearing packages (`kernel-*`, `*-firmware`, `nvidia*`, `mesa*`, `btrfsprogs`, `snapper`, `dracut`), and confirm exact removals. On transactional/immutable hosts, warn that root RPM removal runs via `transactional-update` and requires a reboot.
   - **Group 2 (Snapper & Btrfs)**: Dedicated confirmation before running `snapper cleanup` (`empty-pre-post`, `number`, `timeline`). Never offer raw deletion inside `/.snapshots` or removal of active/current/booted snapshots.
   - **Group 3 (SUSE Packaging)**: Dedicated confirmation before cleaning OBS `build-root*`, `~/.cache/osc`, `~/rpmbuild/BUILD` & `BUILDROOT`, or KIWI caches (confirm separately if built `RPMS`/`SRPMS` should also be removed).
   - **Stale build artifacts**: Show the exact detected directories (`node_modules`, `target`, `.venv`, `build`, etc.) and let the user approve all or pick specific projects.
   - **Stateful data (NEVER in group clean)**: Ask separate explicit confirmations listing exact names/paths if the user wants to clean **Podman/Docker volumes**, **Distrobox containers**, **AI/ML model caches** (Ollama/HuggingFace/PyTorch), **orphaned Proton `compatdata`**, **orphaned Flatpak `~/.var/app` data**, or **VM disk images**.

### 3b. Large personal files & `.AppImage` binaries → per-file selection

- Use **multi-select questions where each option is one file** (label = filename + size; description = full path + modified date), up to 4 files per question and 4 questions per call (16 files per batch).
- **Never preselect or recommend deleting personal files or `.AppImage` executables.**
- Exclude `[APP-DATA]` files (hidden directories: mail stores, browser/app databases, etc.) from default batches unless the user explicitly asks to select from them after reading the data-loss warning.

---

## Phase 4 — Clean

Read [references/categories.md](references/categories.md) before running any cleanup command and execute **only** whitelisted commands for confirmed items:

- Use `sudo` **only** for confirmed system-level operations (Group 1, Group 2 Snapper, Group 3 `/var/tmp/build-root*` & `/var/cache/kiwi`, Group 6 rootful Podman/Docker). Phase 3 confirmation authorizes `sudo` for those approved operations.
- **Distrobox safety**: Never run bare `podman system prune` when Distrobox is used; always filter `podman container prune -f --filter "label!=manager=distrobox"`.
- Quote every variable, verify target existence and type (`[ -f "$p" ]` or `[ -d "$p" ]`), and use `--` (`rm -rf -- "$path"` / `rm -f -- "$path"`).
- If one command fails (locked DB, active build, permission), report it clearly and continue with remaining approved items.

---

## Phase 5 — Summary

Re-run `df -h / "$HOME"` (and `btrfs filesystem usage -h /` or `btrfs filesystem df /` when on Btrfs) and report:

- Space freed per group and per file category
- Before vs. after disk & Btrfs allocation delta
- Any skipped or failed items (and why), plus a reminder to run `sudo rpmconfigcheck` if `.rpmnew`/`.rpmsave` files were found
- Gentle, optional SUSE preventive suggestions **only** for units/settings reported inactive in Phase 1 (`snapper-cleanup.timer`, `btrfsmaintenance` balance/scrub timers on Btrfs, `purge-kernels.service`, `fstrim.timer`, `journald` `SystemMaxUse`, or repos with `keeppackages=1`) — **never apply them unasked**.

---

## Hard Safety Rules (Override Everything Else)

- **Scan phase never modifies or deletes anything.** No exceptions.
- **Never delete**: `/etc` files (including `.rpmnew`/`.rpmsave`), RPM/libzypp databases (`/var/lib/rpm`, `/usr/lib/sysimage/rpm`, `/var/lib/zypp`), live logs (`/var/log/zypper.log`, `/var/log/zypp/history`), dotfile configs (`~/.config` settings, `~/.ssh`, `~/.gnupg`), browser profiles (`~/.mozilla`, `~/.config/chromium`, etc.), `~/rpmbuild/SPECS` or `~/rpmbuild/SOURCES`, anything inside `.git/`, or the running kernel (`uname -r`).
- **Never** run `rm` inside `/.snapshots` — Snapper snapshots are managed exclusively via `snapper`.
- **Never** bulk-clean Podman/Docker volumes, Distrobox containers, AI model stores, Proton `compatdata`, or VM images without their own dedicated confirmation.
- **Never** run `rm` with an unvalidated variable or glob that could expand to `/`, `$HOME`, or empty string.
- If the user answers "none" or cancels any prompt, skip that category cleanly.
