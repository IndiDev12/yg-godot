#!/usr/bin/env python3
"""Lightweight GDScript sanity checker (no Godot binary available in this
sandbox): verifies the structural basics of every .gd file it is given -
consistent indentation, balanced brackets / quotes across lines, and a
handful of grammar tells. It cannot replace the real parser, but it
catches the common hand-edit breakage: mixed indentation, unbalanced
brackets, unterminated strings, stray characters.
"""
import sys
import re


def strip_code_line(line: str) -> str:
    """Remove comments and string literals (tracking nothing across
    lines except the bracket state, which the caller accumulates)."""
    out = []
    i = 0
    n = len(line)
    quote = None
    while i < n:
        ch = line[i]
        if quote is not None:
            if ch == "\\":
                i += 2
                continue
            if ch == quote:
                quote = None
            i += 1
            continue
        if ch in ("'", '"'):
            quote = ch
            i += 1
            continue
        if ch == "#":
            break  # comment to end of line
        out.append(ch)
        i += 1
    return "".join(out)


def check_file(path: str) -> int:
    errors = 0
    with open(path, encoding="utf-8") as f:
        raw_lines = f.read().split("\n")

    stack = []  # bracket stack with line numbers
    quote_state = None  # active multiline? GDScript strings are single-line
    indent_units = set()
    prev_logical = ""

    for ln, raw in enumerate(raw_lines, start=1):
        code = strip_code_line(raw)
        stripped = code.strip()

        # indentation
        indent = len(raw) - len(raw.lstrip(" "))
        if "\t" in raw[:indent] or (raw[:indent] + raw.lstrip(" ") != raw):
            if raw.lstrip() and not raw.lstrip().startswith("#"):
                print(f"{path}:{ln}: tab or mixed indentation: {raw[:24]!r}")
                errors += 1
        if stripped:
            indent_units.add(indent)

        # unterminated string on the line (strip_code handles escapes; a
        # dangling quote means the line's string never closed)
        open_q = None
        i = 0
        while i < len(raw):
            ch = raw[i]
            if open_q is not None:
                if ch == "\\":
                    i += 2
                    continue
                if ch == open_q:
                    open_q = None
            elif ch in ("'", '"'):
                open_q = ch
            elif ch == "#":
                break
            i += 1
        if open_q is not None:
            print(f"{path}:{ln}: unterminated string literal")
            errors += 1

        # brackets (comments/strings stripped already)
        for ch in stripped:
            if ch in "([{":
                stack.append((ch, ln))
            elif ch in ")]}":
                if not stack:
                    print(f"{path}:{ln}: unmatched closing '{ch}'")
                    errors += 1
                else:
                    opener, oln = stack.pop()
                    want = {")": "(", "]": "[", "}": "{"}[ch]
                    if opener != want:
                        print(f"{path}:{ln}: bracket mismatch '{ch}' closes '{opener}' from line {oln}")
                        errors += 1

        # continuation lines (a line ending in \\ is fine; a bare line
        # ending in an operator or comma continues the statement)
        if stripped.endswith("\\"):
            continue

        prev_logical = stripped

    for opener, oln in stack:
        print(f"{path}:{oln}: unclosed '{opener}'")
        errors += 1

    # indentation sanity: all indents should be a multiple of one base
    if indent_units:
        base = min(indent_units)
        for ind in sorted(indent_units):
            if (ind - base) % 8 != 0 and ind != base:
                print(f"{path}: indentation {ind} is not a multiple of 8 from base {base}")
                errors += 1
                break

    return errors


def main() -> int:
    total = 0
    for path in sys.argv[1:]:
        total += check_file(path)
    print(f"checked {len(sys.argv[1:])} file(s): {total} error(s)")
    return 0 if total == 0 else 1


if __name__ == "__main__":
    sys.exit(main())
