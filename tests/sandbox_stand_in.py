#!/usr/bin/env python3
"""Stands in for macOS's sandbox-exec in tests on Linux, by way of bubblewrap.

It knows the few shapes of rule that code/fence.uni writes, for files alone: what it can't read is missing
there, where macOS refuses it. It can't show links to a file by another name, since a mount stops those by
itself, nor anything but files. On a Mac the same tests use the real one.
"""
import os
import re
import subprocess
import sys


def rules(text):
    """Each rule for files, in order: allow or deny, read or write, and the folders it names."""
    for m in re.finditer(r'^\((allow|deny) (file-read-data|file-write\*)(.*)\)$', text, re.M):
        if 'require-all' in m[3]:
            continue
        kind = 'write' if 'write' in m[2] else 'read'
        named = re.findall(r'\((subpath|literal) "((?:[^"\\]|\\.)*)"\)', m[3])
        at = [(how, re.sub(r'^/private/(tmp|var/tmp)', r'/\1', p.replace('\\"', '"').replace('\\\\', '\\'))) for how, p in named]
        # One that names no place is for all of them.
        yield m[1], kind, at or [('subpath', '/')]


def may(all_rules, kind, p):
    """Whether `p` may be read or changed: as on a Mac, the last rule that names it wins."""
    said = True
    for what, its, at in all_rules:
        if its == kind and any(p == q or (how == 'subpath' and p.startswith(q.rstrip('/') + '/')) for how, q in at):
            said = what == 'allow'
    return said


def main():
    args = sys.argv[1:]
    if args[0] == '-p':
        sys.exit(subprocess.call(args[2:]))
    with open(args[1]) as f:
        all_rules = list(rules(f.read()))
    named = {p for _, _, at in all_rules for _, p in at if p != '/' and not p.startswith('/dev') and os.path.exists(p)}
    out = ['bwrap', '--ro-bind', '/', '/', '--dev', '/dev', '--proc', '/proc']
    for p in sorted(named, key=lambda p: p.count('/')):
        # A mount goes by what is in a folder; the folder itself stays where it is anyway.
        asked = p + '/x' if os.path.isdir(p) else p
        if not may(all_rules, 'read', asked):
            out += ['--tmpfs', p] if os.path.isdir(p) else ['--ro-bind', '/dev/null', p]
        else:
            out += ['--bind' if may(all_rules, 'write', asked) else '--ro-bind', p, p]
    out += ['--die-with-parent', '--chdir', os.getcwd()] + args[2:]
    os.execvp('bwrap', out)


if __name__ == '__main__':
    main()
