#!/usr/bin/env python3
"""Minimal terraform-docs stand-in.

Fills the Inputs/Outputs tables between <!-- BEGIN_TF_DOCS --> and
<!-- END_TF_DOCS --> in each folder's README.md, reading variables.tf and
outputs.tf. Use it where terraform-docs is not installed; the output follows
the same table layout as .terraform-docs.yml.

Descriptions may span several lines (a `<<-EOT` heredoc or "\n" escapes): the
lines are joined with <br> so each variable or output stays one table row, as
terraform-docs does.

Usage: python3 scripts/tfdocs.py <folder> [<folder> ...]
"""
import re
import sys
from pathlib import Path

# `<<EOT` / `<<-EOT`; HCL allows any identifier as the delimiter.
HEREDOC = re.compile(r"<<(-?)([A-Za-z_][A-Za-z0-9_-]*)[ \t]*\r?\n")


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
                    hm = HEREDOC.match(text, i)
                    if hm:
                        heredoc = hm.group(2)
                        i = hm.end()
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
    heredoc = None
    for line in body.split("\n"):
        stripped = line.strip()
        if heredoc:
            # Heredoc lines are text: braces in them must not move `depth`.
            if stripped == heredoc:
                heredoc = None
            pos = body.index(line, pos) + len(line)
            continue
        if depth == 0:
            m = re.match(r"%s\s*=\s*(.*)$" % name, stripped)
            if m:
                line_start = body.index(line, pos)
                if m.group(1):
                    start = line_start + line.index(m.group(1))
                else:
                    start = line_start + len(line)
                return expr_from(body, start)
        code_chars = "".join(strip_strings(line))
        for c in code_chars:
            if c in "{[(":
                depth += 1
            elif c in "}])":
                depth -= 1
        hm = re.search(r"<<-?([A-Za-z_][A-Za-z0-9_-]*)\s*$", code_chars)
        if hm:
            heredoc = hm.group(1)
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
    m = HEREDOC.match(body, start)
    if m:
        end = re.compile(r"^[ \t]*%s[ \t]*\r?$" % re.escape(m.group(2)), re.M).search(body, m.end())
        stop = end.end() if end else len(body)
        return body[start:stop].strip()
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


ESCAPES = {"n": "\n", "r": "", "t": " ", '"': '"', "\\": "\\"}


def unquote(s):
    if s and s.startswith('"') and s.endswith('"'):
        s = re.sub(r"\\(.)", lambda m: ESCAPES.get(m.group(1), m.group(0)), s[1:-1])
    return s


def text_value(raw):
    """Return the text of a description: a quoted string or a heredoc."""
    if not raw:
        return ""
    m = HEREDOC.match(raw)
    if not m:
        return unquote(raw)
    lines = raw[m.end():].split("\n")
    if lines and lines[-1].strip() == m.group(2):
        lines.pop()
    return "\n".join(lines)


def prose_cell(s):
    """One table cell from text that may span several lines: lines join with <br>."""
    lines = [line.strip() for line in s.replace("\r", "").split("\n")]
    while lines and not lines[0]:
        lines.pop(0)
    while lines and not lines[-1]:
        lines.pop()
    # Escape first so the <br> we add is not turned into &lt;br&gt;.
    return text_cell("\n".join(lines)).replace("\n", "<br>")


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
        desc = text_value(attr(body, "description"))
        typ = attr(body, "type") or "any"
        default = attr(body, "default")
        rows.append((default is not None, name, desc, typ, default))
    # Required inputs first, then optional, each sorted by name.
    rows.sort(key=lambda r: (r[0], r[1]))
    out = ["## Inputs", "", "| Name | Description | Type | Default | Required |",
           "|------|-------------|------|---------|:--------:|"]
    for has_def, name, desc, typ, default in rows:
        out.append("| %s | %s | %s | %s | %s |" % (
            "`%s`" % name, prose_cell(desc), code(typ),
            code(default) if has_def else "n/a", "no" if has_def else "yes"))
    out += ["", "## Outputs", "", "| Name | Description |", "|------|-------------|"]
    for name, body in sorted(blocks(otext, "output")):
        desc = text_value(attr(body, "description"))
        out.append("| `%s` | %s |" % (name, prose_cell(desc)))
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
