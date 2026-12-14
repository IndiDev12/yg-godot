#!/usr/bin/env python3
"""
convert_consts.py - faithful C preprocessor constant -> Rust const converter
for the ocgapi-rust port.

Handles:
  #define NAME <expr>          (hex / decimal / octal / | & + - << >> ~ parens,
                                casts like (uint64_t), and references to
                                previously-defined names)
  enum <name> : <type> { NAME = expr, ... };   (flattened to consts)

Emits one Rust module per header with pub consts typed u32/u64/i32 by value
range (matching the C usage domains), and section comments preserved.
"""
import re
import sys

INT_RE = re.compile(r'^-?0[xX][0-9a-fA-F]+$|^-?[0-9]+$')

def resolve(expr, table):
    """Resolve a C constant expression to a Python int."""
    e = expr.strip()
    e = re.sub(r'\(uint64_t\)', '', e)
    e = re.sub(r'\(uint32_t\)', '', e)
    e = re.sub(r'\(int32_t\)', '', e)
    e = re.sub(r'\(uint8_t\)', '', e)
    e = re.sub(r'\bTRUE\b', '1', e)
    e = re.sub(r'\bFALSE\b', '0', e)
    # replace names with values (longest names first)
    for name in sorted(table, key=len, reverse=True):
        e = re.sub(r'\b%s\b' % re.escape(name), str(table[name]), e)
    # octal literals with leading zero -> Python 0o form
    def fix_octal(m):
        s = m.group(0)
        if len(s) > 1 and s.startswith('0') and s[1] in '01234567':
            return '0o' + s[1:]
        return s
    e = re.sub(r'\b0[0-7]+\b', fix_octal, e)
    # C-style shifts and ops are the same in Python
    return eval(e, {"__builtins__": {}})

def rust_int_lit(v, width=None):
    if v < 0:
        # negative constant: emit as i32/i64 literal
        return str(v)
    return f"0x{v:X}" if width != 'dec' else str(v)

def convert(header_path, out_path, module_doc, extra_tails=None):
    src = open(header_path, encoding='utf-8').read()
    lines = src.splitlines()
    out = []
    out.append("//!" "Auto-generated from ygopro-core `%s` by convert_consts.py." % header_path.split('/')[-1])
    out.append("//! %s" % module_doc)
    out.append("//! DO NOT EDIT BY HAND - re-run the converter to regenerate.")
    out.append("#![allow(dead_code, non_upper_case_globals, clippy::all)]")
    out.append("")
    table = {}
    pending_comment = []
    for line in lines:
        raw = line.rstrip('\n')
        s = raw.strip()
        if not s:
            pending_comment = []
            continue
        if s.startswith('/*') or s.startswith('*') or s.startswith('//'):
            pending_comment.append(s)
            continue
        m = re.match(r'#define\s+([A-Za-z_][A-Za-z0-9_]*)\s+(.+)$', s)
        if m:
            name, expr = m.group(1), m.group(2).strip()
            if name in table:
                continue
            try:
                v = resolve(expr, table)
            except Exception as ex:
                print(f"WARN: cannot resolve {name} = {expr}: {ex}", file=sys.stderr)
                continue
            table[name] = v
            emit_const(out, pending_comment, name, v)
            pending_comment = []
            continue
        # enum NAME : type { ... }  (may span multiple lines)
        m = re.match(r'enum\s+(\w+)\s*:\s*(uint\d+_t)\s*\{', s)
        if m:
            enum_body = s[m.end():]
            # accumulate until closing brace
            while '}' not in enum_body:
                enum_body += ' ' + next(lines_iter)
            continue
        # pending_comment falls through otherwise
    out_path.write_text('\n'.join(out) + '\n')

lines_iter = None

def emit_const(out, comments, name, v):
    for c in comments:
        out.append(c.replace('/*', '//').replace('*/', '//').rstrip())
    if v <= 0xFFFFFFFF:
        out.append(f"pub const {name}: u32 = {rust_int_lit(v)};")
    elif v <= 0xFFFFFFFFFFFFFFFF:
        out.append(f"pub const {name}: u64 = {rust_int_lit(v)};")
    else:
        out.append(f"pub const {name}: u64 = {rust_int_lit(v & 0xFFFFFFFFFFFFFFFF)};")

def convert_file(header_path, out_path, module_doc):
    global lines_iter
    src = open(header_path, encoding='utf-8').read()
    lines = src.splitlines()
    lines_iter = iter(enumerate(lines))
    out = []
    out.append("//! Auto-generated from ygopro-core `%s` by convert_consts.py." % header_path.split('/')[-1])
    out.append("//! %s" % module_doc)
    out.append("//! Faithful 1:1 constant mirror - do not edit by hand.")
    out.append("#![allow(dead_code, non_upper_case_globals, clippy::all)]")
    out.append("")
    table = {}
    pending_comment = []
    i = 0
    n = len(lines)
    while i < n:
        s = lines[i].strip()
        if not s:
            i += 1
            pending_comment = []
            continue
        if s.startswith('/*') or s.startswith('*') or s.startswith('//') or s.startswith('#ifndef') or s.startswith('#define OCG') or s.startswith('#include') or s.startswith('#endif'):
            if not s.startswith('#'):
                pending_comment.append(s)
            i += 1
            continue
        m = re.match(r'#define\s+([A-Za-z_][A-Za-z0-9_]*)\s+(.+)$', s)
        if m:
            name, expr = m.group(1), m.group(2).strip()
            if expr.startswith("'"):  # char constant: unsupported here
                i += 1
                continue
            if name not in table:
                try:
                    v = resolve(expr, table)
                    table[name] = v
                    emit_const(out, pending_comment, name, v)
                except Exception as ex:
                    print(f"WARN: cannot resolve {name} = {expr}: {ex}", file=sys.stderr)
            pending_comment = []
            i += 1
            continue
        m = re.match(r'enum\s+(\w+)\s*:\s*(uint\d+_t)\s*\{(.*)$', s)
        if m:
            # multi-line enum: gather until the closing brace
            body = m.group(3)
            j = i + 1
            while '}' not in body and j < n:
                body += ' ' + lines[j].strip()
                j += 1
            if '}' in body:
                body = body[:body.index('}')]
            for entry in body.split(','):
                entry = entry.strip()
                if not entry or '=' not in entry:
                    continue
                nm, ex = [x.strip() for x in entry.split('=', 1)]
                nm = nm.split('//')[0].strip()
                if not nm:
                    continue
                if nm not in table:
                    try:
                        v = resolve(ex, table)
                        table[nm] = v
                        emit_const(out, [], nm, v)
                    except Exception as ex2:
                        print(f"WARN: enum {nm} = {ex}: {ex2}", file=sys.stderr)
            pending_comment = []
            i = j
            continue
        i += 1
        if not s.startswith('#'):
            pending_comment = []
    with open(out_path, 'w', encoding='utf-8') as f:
        f.write('\n'.join(out) + '\n')
    print(f"{out_path}: {len(table)} constants")

if __name__ == '__main__':
    import argparse
    import os
    ap = argparse.ArgumentParser(description='Regenerate the ocgapi constants modules from the C headers.')
    ap.add_argument('--ygopro-core', default='../ygopro-core',
                    help='path to a checkout of https://github.com/edo9300/ygopro-core')
    ap.add_argument('--out', default='src', help='destination module dir')
    args = ap.parse_args()
    core = args.ygopro_core.rstrip('/') + '/'
    dst = args.out.rstrip('/') + '/'
    os.makedirs(dst, exist_ok=True)
    convert_file(core + 'ocgapi_constants.h', dst + 'ocgapi_constants.rs',
                 "Wire constants of the OCG API v11 (locations, positions, types, queries, messages, duel options).")
    convert_file(core + 'effect_constants.h', dst + 'effect_constants.rs',
                 "Effect codes, reset codes, types, flags and categories of the duel engine.")
