#!/usr/bin/env python3
"""Minimal terraform-docs stand-in.

Fills the Inputs/Outputs tables between <!-- BEGIN_TF_DOCS --> and
<!-- END_TF_DOCS --> in each folder's README.md, reading variables.tf and
outputs.tf. Use it where terraform-docs is not installed; the output follows
the same table layout as .terraform-docs.yml.

Usage: python3 scripts/tfdocs.py <folder> [<folder> ...]
"""
import re
import sys
from pathlib import Path


def blocks(text, kind):
    """Yield (name, body) for every top-level `<kind> "name" { ... }` block."""
    for m in re.finditer(r'^%s\s+"([^"]+)"\s*\{' % kind, text, re.M):
        i = m.end()
        depth = 1
        in_str = False
        heredoc = None
        while depth and i < len(text):
            if heredoc:
                end = text.find("\n", i)
                line = text[i:end if end != -1 else len(text)].strip()
                if line == heredoc:
                    heredoc = None
                i = (end + 1) if end != -1 else len(text)
                continue
            c = text[i]
            if in_str:
                if c == "\\":
                    i += 2
                    continue
                if c == '"':
                    in_str = False
            else:
                if c == '"':
                    in_str = True
                elif c == "#":
                    i = text.find("\n", i)
                    continue
                elif text.startswith("<<", i):
                    hm = re.match(r"<<-?([A-Z]+)", text[i:])
                    if hm:
                        heredoc = hm.group(1)
                        i = text.find("\n", i) + 1
                        continue
                elif c == "{":
                    depth += 1
                elif c == "}":
                    depth -= 1
            i += 1
        yield m.group(1), text[m.end():i - 1]


def attr(body, name):
    """Return the raw expression of a top-level attribute (depth 0 in body)."""
    depth = 0
    pos = 0
    for line in body.split("\n"):
        stripped = line.strip()
        if depth == 0:
            m = re.match(r"%s\s*=\s*(.*)$" % name, stripped)
            if m:
                line_start = body.index(line, pos)
                if m.group(1):
                    start = line_start + line.index(m.group(1))
                else:
                    start = line_start + len(line)
                return expr_from(body, start)
        for c in strip_strings(line):
            if c in "{[(":
                depth += 1
            elif c in "}])":
                depth -= 1
        pos = body.index(line, pos) + len(line)
    return None


def strip_strings(line):
    """Return the characters of a line outside strings and comments."""
    out, in_str, i = [], False, 0
    while i < len(line):
        c = line[i]
        if in_str:
            if c == "\\":
                i += 2
                continue
            if c == '"':
                in_str = False
        else:
            if c == '"':
                in_str = True
            elif c == "#":
                break
            else:
                out.append(c)
        i += 1
    return out


def expr_from(body, start):
    """Read one expression starting at `start`, across lines while brackets are open."""
    depth, in_str, i = 0, False, start
    if body.startswith("<<", start):
        m = re.match(r"<<-?([A-Z]+)\n", body[start:])
        tag = m.group(1)
        end = re.search(r"^\s*%s\s*$" % tag, body[start + m.end():], re.M)
        return body[start:start + m.end() + end.end()].strip()
    while i < len(body):
        c = body[i]
        if in_str:
            if c == "\\":
                i += 2
                continue
            if c == '"':
                in_str = False
        else:
            if c == '"':
                in_str = True
            elif c in "{[(":
                depth += 1
            elif c in "}])":
                depth -= 1
            elif c == "\n" and depth == 0:
                break
            elif c == "#" and depth == 0:
                break
        i += 1
    return body[start:i].strip()


def unquote(s):
    if s and s.startswith('"') and s.endswith('"'):
        s = s[1:-1].replace('\\"', '"').replace("\\\\", "\\")
    return s


def oneline(s):
    s = re.sub(r"#[^\n]*", "", s)
    return re.sub(r"\s+", " ", s).strip()


def cell(s):
    return s.replace("|", "\\|")


def text_cell(s):
    """Prose cell: escape HTML-looking placeholders outside `code` spans."""
    parts = s.split("`")
    for i in range(0, len(parts), 2):
        parts[i] = parts[i].replace("<", "&lt;").replace(">", "&gt;")
    return cell("`".join(parts))


def code(s):
    return "`" + cell(oneline(s)) + "`"


def read(path):
    with open(path, encoding="utf-8", newline="") as fh:
        return fh.read()


def render(folder):
    vtext = read(folder / "variables.tf")
    otext = read(folder / "outputs.tf")
    rows = []
    for name, body in blocks(vtext, "variable"):
        desc = unquote(attr(body, "description") or "")
        typ = attr(body, "type") or "any"
        default = attr(body, "default")
        rows.append((default is not None, name, desc, typ, default))
    # Required inputs first, then optional, each sorted by name.
    rows.sort(key=lambda r: (r[0], r[1]))
    out = ["## Inputs", "", "| Name | Description | Type | Default | Required |",
           "|------|-------------|------|---------|:--------:|"]
    for has_def, name, desc, typ, default in rows:
        out.append("| %s | %s | %s | %s | %s |" % (
            "`%s`" % name, text_cell(desc), code(typ),
            code(default) if has_def else "n/a", "no" if has_def else "yes"))
    out += ["", "## Outputs", "", "| Name | Description |", "|------|-------------|"]
    for name, body in sorted(blocks(otext, "output")):
        desc = unquote(attr(body, "description") or "")
        out.append("| `%s` | %s |" % (name, text_cell(desc)))
    return "\n".join(out)


def main(folders):
    if not folders:
        print(__doc__.strip(), file=sys.stderr)
        return 2
    status = 0
    for f in folders:
        folder = Path(f)
        readme = folder / "README.md"
        text = read(readme)
        if "<!-- BEGIN_TF_DOCS -->" not in text:
            print("NO MARKERS in", readme, file=sys.stderr)
            status = 1
            continue
        table = render(folder)
        new = re.sub(r"<!-- BEGIN_TF_DOCS -->.*?<!-- END_TF_DOCS -->",
                     lambda _: "<!-- BEGIN_TF_DOCS -->\n" + table + "\n<!-- END_TF_DOCS -->",
                     text, flags=re.S)
        if new == text:
            print("unchanged", readme)
            continue
        # newline="" keeps LF line endings on Windows too.
        with open(readme, "w", encoding="utf-8", newline="") as fh:
            fh.write(new)
        print("updated", readme)
    return status


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
