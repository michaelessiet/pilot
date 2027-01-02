#!/usr/bin/env python3
"""Stands in for macOS's sandbox-exec in tests on Linux, by way of bubblewrap.

It knows the few shapes of rule that code/fence.uni writes, for files alone: what it can't read is missing
there, where macOS refuses it. On a Mac the same tests use the real one.
"""
import os
import re
import subprocess
import sys


def places(text):
    """Each rule for files, in order: allow or deny, read or write, and the folders it names."""
    for m in re.finditer(r'^\((allow|deny) (file-read-data|file-write\*)(.*)\)$', text, re.M):
        if 'require-all' in m[3]:
            continue
        kind = 'write' if 'write' in m[2] else 'read'
        named = re.findall(r'\((subpath|literal) "((?:[^"\\]|\\.)*)"\)', m[3])
        yield m[1], kind, [(how, p.replace('\\"', '"').replace('\\\\', '\\')) for how, p in named]


def main():
    args = sys.argv[1:]
    if args[0] == '-p':
        sys.exit(subprocess.call(args[2:]))
    with open(args[1]) as f:
        text = f.read()
    todo = {}
    for what, kind, at in places(text):
        for how, p in at:
            p = re.sub(r'^/private/(tmp|var/tmp)', r'/\1', p)
            if p.startswith('/dev') or not os.path.exists(p):
                continue
            if what == 'deny' and kind == 'read':
                todo[p] = 'gone'
            elif what == 'allow' and kind == 'read':
                todo[p] = 'read'
            elif what == 'allow':
                todo[p] = 'write'
            elif how == 'literal' and os.path.isdir(p):
                continue  # the folder itself, not what is in it: a mount stays where it is anyway
            elif todo.get(p) != 'gone':
                todo[p] = 'read'
    out = ['bwrap', '--ro-bind', '/', '/', '--dev', '/dev', '--proc', '/proc']
    for p in sorted(todo, key=lambda p: p.count('/')):
        how = todo[p]
        if how == 'gone':
            out += ['--tmpfs', p] if os.path.isdir(p) else ['--ro-bind', '/dev/null', p]
        else:
            out += ['--ro-bind' if how == 'read' else '--bind', p, p]
    out += ['--die-with-parent', '--chdir', os.getcwd()] + args[2:]
    os.execvp('bwrap', out)


if __name__ == '__main__':
    main()
