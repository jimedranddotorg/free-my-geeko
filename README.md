# 🦎 free-my-geeko

[![CI](https://github.com/jimedranddotorg/free-my-geeko/actions/workflows/ci.yml/badge.svg)](https://github.com/jimedranddotorg/free-my-geeko/actions/workflows/ci.yml)
[![License: GPL v2+](https://img.shields.io/badge/License-GPL%20v2%2B-green.svg)](LICENSE)
[![Agent Skill](https://img.shields.io/badge/skills.sh-free--my--geeko-73ba25)](https://skills.sh)

Interactive disk-cleanup AI agent skill purpose-built for the **openSUSE** and **SUSE Linux Enterprise** ecosystem — compatible with [skills.sh](https://skills.sh), Claude Code, Gemini CLI / Antigravity, Cursor, Codex, OpenCode, and other Agent Skills-compatible coding assistants.

Forked from [`debba/free-my-arch`](https://github.com/debba/free-my-arch) and deeply expanded for Geeko systems: **Zypper**, **Myrlyn**, **Btrfs & Snapper**, **transactional/immutable roots**, **multiversion kernels**, **OBS (`osc`) / `rpmbuild` / KIWI NG**, **Distrobox-safe Podman**, **KDE Plasma / GNOME / Wayland gaming caches**, **modern dev & local AI caches**, **stale multi-language build artifacts**, **Flatpak & AppImages**, and **oversized personal files**.

Nothing is ever deleted without your explicit approval.

---

## Supported SUSE & openSUSE Editions

- **Rolling & Semi-Rolling:** openSUSE **Tumbleweed**, openSUSE **Slowroll**
- **Mutable & Immutable Leap / Enterprise:** openSUSE **Leap** (15.x and 16.x+), **SUSE Linux Enterprise Server / Desktop** (**SLES / SLED** 15.x and 16.x+ — *including the immutable/transactional capabilities merged from the former Leap Micro and SLE Micro lines since 16.1*)
- **Immutable Desktop & Container Hosts:** openSUSE **MicroOS**, openSUSE **Aeon**, openSUSE **Kalpa**

`free-my-geeko` automatically detects whether `/` is mutable or `transactional-update`-managed (read-only root) and adapts cleanup behavior accordingly.

---

## Install

### Via `skills.sh` (Recommended — works across AI agents)

```bash
npx skills add jimedranddotorg/free-my-geeko
```

### Manual Git Clone

```bash
# Universal Agent Skills directory
git clone https://github.com/jimedranddotorg/free-my-geeko ~/.agents/skills/free-my-geeko

# Or directly for Claude Code
git clone https://github.com/jimedranddotorg/free-my-geeko ~/.claude/skills/free-my-geeko
```

---

## Usage

Invoke the slash command in your AI coding agent (or simply ask *"my openSUSE disk is getting full, help me clean it up"*):

```text
/free-my-geeko                                         # default: >500M files, 30d stale builds, 200M journal
/free-my-geeko 1G                                      # positional threshold: only list personal files >1 GiB
/free-my-geeko --threshold 250M --stale-days 14        # custom large-file cutoff and stale project age
/free-my-geeko --journal-size 100M --with-sudo         # measure locked root dirs (/.snapshots, containers) upfront
/free-my-geeko --scan-only                             # strictly report reclaimable space and stop
```

You can also run the strictly read-only scanner directly from any terminal:

```bash
bash scripts/scan.sh --help
bash scripts/scan.sh --threshold 500M --stale-days 30
```

---

## How It Works (5 Strict Phases)

1. **Phase 1 — Scan (Strictly Read-Only):** `scripts/scan.sh` inspects every category without modifying or deleting a single byte. By default it runs completely unprivileged (never blocking on a password prompt) and labels restricted root paths `[locked: requires sudo to measure]` unless `--with-sudo` or an active `sudo` timestamp is present.
2. **Phase 2 — Report:** Displays a clear summary table across **6 Geeko cleanup groups**, Btrfs native allocation (`btrfs filesystem usage` / `df`) alongside `df -h`, advisory `.rpmnew`/`.rpmsave` counts, and a numbered list of large personal files.
3. **Phase 3 — Confirm:**
   - Standard cache groups use interactive multi-select approval.
   - High-impact or stateful targets (**Snapper snapshots**, **OBS/KIWI/`rpmbuild` roots**, **unneeded/orphaned RPMs & old kernels**, **Podman/Docker volumes**, **Distrobox**, **local AI model stores**, **orphaned Proton `compatdata`**, and **VM disk images**) **always** require their own dedicated confirmation.
   - **Large personal files** and **`.AppImage` executables** are selected **individually per file** — never bulk-deleted or preselected.
4. **Phase 4 — Clean:** Executes only the whitelisted commands in [`references/categories.md`](references/categories.md) for the exact items you approved.
5. **Phase 5 — Summary:** Compares before/after `df -h` and Btrfs allocation deltas, reminds you of `sudo rpmconfigcheck` if config drift was detected, and gently notes inactive SUSE maintenance timers (`snapper-cleanup.timer`, `btrfsmaintenance`, `purge-kernels.service`, `fstrim.timer`) without touching your configuration.

---

## The 6 Geeko Cleanup Groups

| Group | What It Scans & Cleans | Confirmation Model |
|---|---|---|
| **1. System, Zypper, Kernels & Logs** | `/var/cache/zypp` (`zypper clean` RPMs by default; `zypper clean --all` opt-in), `keeppackages=1` repo audit, `zypper packages --unneeded`, `zypper packages --orphaned` (distinguishing `i+` user third-party RPMs vs `i` auto-deps), multiversion kernels (`purge-kernels`), `journalctl` vacuum, coredumps, rotated Zypper/Myrlyn & legacy YaST2 logs, `supportconfig` bundles (`scc_*`/`nts_*`), `/var/crash`, `systemd-tmpfiles --clean`, plus read-only `/etc` `.rpmnew`/`.rpmsave` check | Group confirm + explicit package/kernel preview |
| **2. Snapper & Btrfs** | Btrfs data/metadata allocation, Snapper configs & `/.snapshots` footprint; cleans exclusively via `snapper cleanup` (`empty-pre-post`, `number`, `timeline`) | **Dedicated separate confirmation** |
| **3. SUSE Packaging** | Open Build Service (`osc` cache & `/var/tmp/build-root*` / `osbuild*`), `~/rpmbuild/BUILD` & `BUILDROOT` (`SPECS` and `SOURCES` are **never** touched!), KIWI NG caches (`/var/cache/kiwi`, `~/.cache/kiwi`); skips active builds | **Dedicated separate confirmation** |
| **4. User, Desktop & Gaming** | `~/.cache` top offenders, thumbnails, Trash, browser caches (profiles untouched), KDE Plasma (`qmlcache`, `ksycoca`, DrKonqi, advisory Baloo index check), GNOME Tracker3, Myrlyn user cache, Discord/Vesktop/Slack/Element/VS Code caches, Mesa/Vulkan/NVIDIA/Steam shader caches, Lutris/Heroic/Bottles caches, plus orphaned Proton `compatdata` | Group confirm (`compatdata` always separate) |
| **5. Dev, AI & Stale Builds** | `pip`, `uv`, `poetry`, `pipx`, `conda`/`mamba`/`rattler`, `npm`, `pnpm`, `yarn`, `bun`, `deno`, `cargo`, `go`, `zig`, `ccache`, `sccache`, `gradle`, `maven`, `composer`, `nuget`, `gem`, `helm`, `terraform`/`opentofu`, `kubectl`, `minikube`, Nix/Homebrew caches; stale build dirs (`node_modules`, `.next`/`.nuxt`/`.astro`/`.svelte-kit`/`.turbo`, verified Rust/Maven `target/`, verified Python `.venv`/`venv`/`.tox`/`.pytest_cache`/`.mypy_cache`/`.ruff_cache`, verified CMake/Ninja `build/`, `.gradle`); local AI caches (HuggingFace, Ollama, PyTorch, vLLM, `llama.cpp`) | Group confirm (stale dirs listed; AI models always separate) |
| **6. Containers, Flatpak, AppImages & VMs** | Rootless & rootful **Podman** (with **Distrobox** containers automatically protected from pruning!), Buildah, Docker, unused Flatpak runtimes & orphaned `~/.var/app` detection, AppImage caches & `.AppImage` binaries (*Snap/`snapd` is intentionally unsupported*), plus libvirt/QEMU, GNOME Boxes, VirtualBox, Vagrant, Podman Machine & Lima VM pools | Group confirm (volumes, Distrobox, `.AppImage` files & VMs always separate) |

---

## Safety Guarantees Baked In

- **Read-only Phase 1:** `scripts/scan.sh` contains zero deletion commands.
- **Snapper integrity:** Never runs `rm` inside `/.snapshots`; never touches current (`#0`), active, or booted snapshots.
- **Distrobox protection:** Never runs blind `podman system prune` that would wipe stopped Distrobox containers (`--filter "label!=manager=distrobox"` is enforced).
- **Third-party RPM awareness:** Distinguishes `i+` user-installed repo-less RPMs from `i` auto-installed orphans so local packages aren't accidentally removed.
- **Packager source protection:** `~/rpmbuild/SPECS` and `~/rpmbuild/SOURCES` are strictly off-limits.
- **Config & profile sanctity:** `/etc` (including `.rpmnew`/`.rpmsave`), `/var/lib/rpm`, `/usr/lib/sysimage/rpm`, `~/.ssh`, `~/.gnupg`, `.git/`, and browser/app profiles are never deleted.

---

## Repository Layout

```text
SKILL.md                    Agent Skill definition and 5-phase workflow
scripts/scan.sh             Strictly read-only openSUSE/SLES scanner (ShellCheck-clean)
references/categories.md    Whitelisted cleanup commands and SUSE safety rules
.github/workflows/ci.yml    Automated syntax, ShellCheck, and smoke-test CI
LICENSE                     GNU General Public License v2.0 or later (GPL-2.0-or-later)
NOTICE                      Copyright and upstream MIT attribution notice
```

---

## Credits & License

- **Author:** [`jimedranddotorg`](https://github.com/jimedranddotorg)
- **Upstream Inspiration & Base:** Forked and expanded from [`free-my-arch`](https://github.com/debba/free-my-arch) by [debba](https://github.com/debba) (MIT License — see [`NOTICE`](NOTICE)).
- **License:** Distributed under the **GNU General Public License v2.0 or later** ([`GPL-2.0-or-later`](LICENSE)).
