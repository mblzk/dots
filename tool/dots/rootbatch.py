"""Everything that needs root runs as ONE script: sudo -- bash -c "$SCRIPT" dots-root.

Every value is shlex.quote'd; the helper functions below are fixed text.
Each finished operation prints "DOTS-OK <id>" so state can record exactly what happened.
"""

from __future__ import annotations

import os
import shlex
import subprocess
import sys

from .model import ROOT_MANAGERS, SYSTEM_PATH, Ctx, DotsError, Target
from .pkgmgr import install_argv, remove_argv, tool_name
from .plan import UNIT_DIRS, Action

HELPERS = r"""set -euo pipefail
umask 022
dots_tmp=$(mktemp -d)
trap 'rm -rf -- "$dots_tmp"' EXIT
dots_fail() { printf 'DOTS-FAIL %s: %s\n' "$1" "$2" >&2; exit 3; }
dots_sha() { sha256sum -- "$1" | cut -d' ' -f1; }
dots_present() { [ -e "$1" ] || [ -L "$1" ]; }
dots_owned() { [ -f "$1" ] && [ ! -L "$1" ] && [ "$(stat -c %u -- "$1")" = "$dots_uid" ]; }
dots_put() {
    local id=$1 src=$2 src_sha=$3 dst=$4 mode=$5 owner=$6 group=$7 expect=$8 bak=$9 ledger=${10}
    # The repo is user-writable: copy the source once into root's private dir, verify
    # the copy, and never read the repo path again.
    local copy="$dots_tmp/src"
    rm -f -- "$copy"
    [ ! -L "$src" ] || dots_fail "$id" "source is a symlink: $src"
    cp -P -- "$src" "$copy"
    { [ -f "$copy" ] && [ ! -L "$copy" ] && [ "$(dots_sha "$copy")" = "$src_sha" ]; } || dots_fail "$id" "source changed since the plan: $src"
    if dots_present "$dst"; then
        { [ -f "$dst" ] && [ ! -L "$dst" ]; } || dots_fail "$id" "not a regular file: $dst"
        [ "$(dots_sha "$dst")" = "$expect" ] || dots_fail "$id" "changed since the plan: $dst"
        if [ -n "$bak" ]; then mkdir -p -- "${bak%/*}"; cp -a -- "$dst" "$bak"; fi
    elif [ "$expect" != absent ]; then
        dots_fail "$id" "disappeared since the plan: $dst"
    fi
    mkdir -p -- "${dst%/*}"
    local tmp="${dst%/*}/.${dst##*/}.dots-new"
    if [ -n "$owner" ]; then
        install -m "$mode" -o "$owner" -g "$group" -- "$copy" "$tmp"
    else
        install -m "$mode" -- "$copy" "$tmp"
    fi
    mv -fT -- "$tmp" "$dst"
    # Root-owned record of what dots installed and of the first (pre-dotfiles) backup;
    # removal and restore trust only this, never state.json.
    local first_bak=""
    if dots_owned "$ledger"; then first_bak=$(sed -n 2p -- "$ledger"); fi
    [ -n "$first_bak" ] || first_bak=$bak
    mkdir -p -- "${ledger%/*}"
    printf '%s\n%s\n' "$src_sha" "$first_bak" >"$ledger.dots-new"
    mv -fT -- "$ledger.dots-new" "$ledger"
    echo "DOTS-OK $id"
}
dots_mark() {
    mkdir -p -- "${1%/*}"
    printf 'dots\n' >"$1.dots-new"
    mv -fT -- "$1.dots-new" "$1"
}
dots_require() { dots_owned "$2" || dots_fail "$1" "no root-owned ledger entry: $2"; }
dots_rm() {
    local id=$1 dst=$2 expect=$3 restore=$4 stash=$5 ledger=$6
    dots_owned "$ledger" || dots_fail "$id" "no root-owned ledger entry, dots did not install $dst"
    if [ -n "$restore" ]; then
        [ "$restore" = "$(sed -n 2p -- "$ledger")" ] || dots_fail "$id" "backup is not the one recorded by root: $restore"
        if dots_present "$restore"; then
            dots_owned "$restore" || dots_fail "$id" "backup is not a root-owned regular file: $restore"
        fi
    fi
    if dots_present "$dst"; then
        if [ -n "$stash" ]; then
            mkdir -p -- "${stash%/*}"
            mv -T -- "$dst" "$stash"
        else
            { [ "$(sed -n 1p -- "$ledger")" = "$expect" ] && [ -f "$dst" ] && [ ! -L "$dst" ] && [ "$(dots_sha "$dst")" = "$expect" ]; } ||
                dots_fail "$id" "changed since the plan or not installed by dots: $dst"
            rm -f -- "$dst"
        fi
    fi
    if [ -n "$restore" ] && dots_present "$restore" && ! dots_present "$dst"; then
        mv -T -- "$restore" "$dst"
    fi
    rm -f -- "$ledger"
    echo "DOTS-OK $id"
}
"""


def q(argv: list[str]) -> str:
    return " ".join(shlex.quote(a) for a in argv)


def need_tool(ctx: Ctx, name: str) -> str:
    path = ctx.root_tool(name)
    if path is None:
        raise DotsError(f"{name} not found" + (" in DOTS_BIN_DIR" if ctx.fake else ""))
    return path


def ok(aid: str) -> str:
    return q(["echo", f"DOTS-OK {aid}"])


def build_script(actions: list[Action], ctx: Ctx, target: Target, *, sysupgrade: bool = False) -> str | None:
    """Script for the root-phase changes in actions, or None if there are none."""
    acts = [a for a in actions if a.phase == "root" and a.is_change]
    if not acts:
        return None
    lines = [HELPERS.rstrip("\n"), f"dots_uid={os.getuid() if ctx.fake else 0}"]
    owner = not ctx.fake

    installs = [a for a in acts if a.kind == "package" and a.op == "+"]
    for manager in [m for m in target.managers if m in ROOT_MANAGERS]:
        names = [a for a in installs if a.data["manager"] == manager]
        if names or (sysupgrade and manager == "pacman"):
            tool = need_tool(ctx, tool_name(manager, target.aur_helper))
            for argv in install_argv(manager, tool, [a.data["name"] for a in names], sysupgrade):
                if argv[-1] == "--":
                    argv = argv[:-1]
                lines.append(q(argv))
            lines += [ok(a.id) for a in names]

    groups = [a for a in acts if a.kind == "group"]
    if groups:
        gpasswd = need_tool(ctx, "gpasswd")
        for a in groups:
            if a.op == "+":
                lines += [q([gpasswd, "-a", a.data["user"], a.data["name"]]), ok(a.id)]

    systemctl = None
    units = [a for a in acts if a.kind in ("unit", "unit-off")]
    if units or any(a.kind == "file" and a.data["dst_rel"].startswith(UNIT_DIRS) for a in acts):
        systemctl = need_tool(ctx, "systemctl")

    for a in acts:
        if a.kind in ("unit", "unit-off") and a.op == "-":
            ledger = a.data.get("ledger") if a.kind == "unit" else None
            if ledger:
                lines.append(q(["dots_require", a.id, ledger]))
            lines.append(q([systemctl, "disable", "--now", "--", a.data["name"]]))  # type: ignore[list-item]
            if ledger:
                lines.append(q(["rm", "-f", "--", ledger]))
            lines.append(ok(a.id))

    for a in acts:
        d = a.data
        if a.kind == "file" and a.op in "+~!":
            lines.append(
                q([
                    "dots_put", a.id, d["src"], d["src_sha"], d["dst"], f"{d['mode']:04o}",
                    d["owner"] if owner else "", d["group"] if owner else "", d["expect"], d["backup"], d["ledger"],
                ])
            )
        elif a.kind == "file" and a.op == "-":
            stash = d.get("stash") if isinstance(d.get("stash"), str) else ""
            lines.append(q(["dots_rm", a.id, d["dst"], d["expect"], d.get("restore", ""), stash, d["ledger"]]))

    if systemctl:
        lines.append(q([systemctl, "daemon-reload"]))
    for a in acts:
        if a.kind == "unit" and a.op == "+":
            lines.append(q([systemctl, "enable", *(["--now"] if a.data["now"] else []), "--", a.data["name"]]))  # type: ignore[list-item]
            lines += [q(["dots_mark", a.data["ledger"]]), ok(a.id)]

    for a in groups:
        if a.op == "-":
            lines += [q([gpasswd, "-d", a.data["user"], a.data["name"]]), ok(a.id)]

    removals = [a for a in acts if a.kind == "package" and a.op == "-"]
    by_mgr: dict[str, list[Action]] = {}
    for a in removals:
        by_mgr.setdefault("apt" if a.data["manager"] == "apt" else "pacman", []).append(a)
    for manager, group in by_mgr.items():
        tool = need_tool(ctx, tool_name(manager, target.aur_helper))
        lines.append(q(remove_argv(manager, tool, [a.data["name"] for a in group])))
        lines += [ok(a.id) for a in group]
    return "\n".join(lines) + "\n"


def root_argv(script: str, ctx: Ctx) -> list[str]:
    if ctx.fake:
        return ["bash", "-c", script, "dots-root"]
    if not ctx.priv:
        raise DotsError("no sudo, run0 or doas found; use --user-only")
    env, bash = ctx.root_tool("env"), ctx.root_tool("bash")
    if not env or not bash:
        raise DotsError("env or bash not found on the system PATH")
    return [ctx.priv, "--", env, "-i", f"PATH={SYSTEM_PATH}", "LANG=C", bash, "-c", script, "dots-root"]


def run(script: str, ctx: Ctx) -> tuple[int, set[str]]:
    argv = root_argv(script, ctx)
    done: set[str] = set()
    with subprocess.Popen(argv, stdout=subprocess.PIPE, text=True, env=ctx.child_env()) as proc:
        assert proc.stdout is not None
        for line in proc.stdout:
            if line.startswith("DOTS-OK "):
                done.add(line[len("DOTS-OK "):].rstrip("\n"))
            else:
                sys.stdout.write(line)
                sys.stdout.flush()
    return proc.returncode, done
