"""A small, strict reader for the YAML the factory's own files use (factory.yaml, worker.md,
scorer.md, the benchmark files), so the scripts need nothing beyond Python's standard library.

  load(text)         -> the document (a mapping, a list or a scalar)
  frontmatter(text)  -> (mapping, body) of a Markdown file that opens with a '---' block

It reads block mappings and lists, plain and quoted scalars, the block scalars | |- > >-, comments,
and one-line flow lists of scalars ([a, b]). Anything else (anchors, tags, multi-line plain scalars,
flow mappings, several documents) raises ValueError with the line number: quote the value or write it
as a block. tests/spec_test.py checks this reader against PyYAML on every such file in the tree.
"""
import re

_INT = re.compile(r"[-+]?(0|[1-9][0-9]*)$")
_FLOAT = re.compile(r"[-+]?[0-9]+\.[0-9]*([eE][-+][0-9]+)?$")
_BOOL = {"true": True, "false": False, "yes": True, "no": False, "on": True, "off": False}
_KEY = re.compile(r"""(?:"((?:[^"\\]|\\.)*)"|'((?:[^']|'')*)'|([^\s"'#\[\]{},&*!|>%@`-][^#]*?|-[^\s#][^#]*?))\s*:(?:\s+|$)""")
_ESC = {"n": "\n", "t": "\t", '"': '"', "\\": "\\", "/": "/", "0": "\0", "r": "\r"}


class _Err(ValueError):
    pass


def _fail(n, msg):
    raise _Err(f"line {n}: {msg}")


def _dq(s, n):
    out, i = [], 0
    while i < len(s):
        if s[i] == "\\":
            i += 1
            if i >= len(s) or s[i] not in _ESC:
                _fail(n, f"unsupported escape in a double-quoted string: \\{s[i:i + 1]}")
            out.append(_ESC[s[i]])
        else:
            out.append(s[i])
        i += 1
    return "".join(out)


def _strip_comment(s):
    """Drop a trailing ' # comment' that is outside quotes."""
    q = None
    for i, c in enumerate(s):
        if q:
            if c == "\\" and q == '"':
                continue
            if c == q and not (q == '"' and i and s[i - 1] == "\\"):
                q = None
        elif c in "\"'" and (i == 0 or s[i - 1] in " \t[,"):
            q = c
        elif c == "#" and (i == 0 or s[i - 1] in " \t"):
            return s[:i].rstrip()
    return s.rstrip()


def _plain(s, n):
    if s in ("", "~") or s.lower() == "null" and s in ("null", "Null", "NULL"):
        return None
    if s.lower() in _BOOL and s in (s.lower(), s.capitalize(), s.upper()):
        return _BOOL[s.lower()]
    if _INT.match(s):
        return int(s)
    if _FLOAT.match(s):
        return float(s)
    if s[0] in "&*!%@`|>{}[]" or s.startswith(("- ", "? ")) or re.search(r":(\s|$)", s) or re.match(r"[-+]?[0-9][0-9_:.]*$", s):
        _fail(n, f"quote this value: {s}")
    return s


def _scalar(s, n):
    """A one-line value: quoted, a flow list of scalars, or plain."""
    if s.startswith('"'):
        m = re.match(r'"((?:[^"\\]|\\.)*)"$', s)
        if not m:
            _fail(n, "a double-quoted string must close on its own line")
        return _dq(m.group(1), n)
    if s.startswith("'"):
        m = re.match(r"'((?:[^']|'')*)'$", s)
        if not m:
            _fail(n, "a single-quoted string must close on its own line")
        return m.group(1).replace("''", "'")
    if s == "{}":
        return {}
    if s.startswith("["):
        if not s.endswith("]"):
            _fail(n, "a flow list must close on its own line")
        inner = s[1:-1].strip()
        if not inner:
            return []
        items = re.findall(r"""\s*("(?:[^"\\]|\\.)*"|'(?:[^']|'')*'|[^,\[\]{}]+)\s*(?:,|$)""", inner)
        if "".join(inner.split()) != "".join(",".join(i.strip() for i in items).split()):
            _fail(n, "a flow list holds plain or quoted scalars only")
        return [_scalar(i.strip(), n) for i in items]
    return _plain(s, n)


class _Reader:
    def __init__(self, text):
        self.raw = text.replace("\r\n", "\n").replace("\r", "\n").split("\n")
        self.i = 0

    def _peek(self):
        """(index, indent, content) of the next line that is not blank or a comment, or None."""
        j = self.i
        while j < len(self.raw):
            line = self.raw[j]
            if "\t" in line[: len(line) - len(line.lstrip())]:
                _fail(j + 1, "indent with spaces, not tabs")
            body = line.strip()
            if body and not body.startswith("#"):
                return j, len(line) - len(line.lstrip(" ")), body
            j += 1
        return None

    def _block_scalar(self, style, parent, n):
        m = re.match(r"([|>])([-+]?)$", style)
        if not m:
            _fail(n, f"unsupported block scalar header: {style}")
        lines, indent = [], None
        while self.i < len(self.raw):
            line = self.raw[self.i]
            if line.strip():
                ind = len(line) - len(line.lstrip(" "))
                if ind <= parent:
                    break
                indent = ind if indent is None else indent
                if ind < indent:
                    _fail(self.i + 1, "a block scalar's lines may not be indented less than its first")
                lines.append(line[indent:])
            else:
                lines.append("")
            self.i += 1
        while lines and not lines[-1]:
            lines.pop()
        if m.group(1) == "|":
            text = "\n".join(lines)
        else:   # folded: a single newline joins with a space; a blank line, or a more-indented line, keeps its newlines
            text, prev = "", None
            for line in lines:
                if prev is None:
                    text = line
                elif not line:
                    text += "\n"
                elif not prev or prev.startswith(" ") or line.startswith(" "):
                    text += ("" if not prev else "\n") + line
                else:
                    text += " " + line
                prev = line
        if m.group(2) == "+":
            _fail(n, "block scalar '+' (keep) is not supported")
        return text + ("" if m.group(2) == "-" or not text else "\n")

    def _value(self, rest, indent, n, same_indent_list):
        """The value after 'key:' or '- ': inline, a block scalar, or a nested block."""
        rest = _strip_comment(rest)
        if rest and rest[0] in "|>":
            return self._block_scalar(rest, indent, n)
        if rest:
            return _scalar(rest, n)
        nxt = self._peek()
        if nxt is None:
            return None
        if nxt[1] > indent:
            return self._node(nxt[1])
        if nxt[1] == indent and same_indent_list and (nxt[2].startswith("- ") or nxt[2] == "-"):
            return self._list(indent)
        return None

    def _node(self, indent):
        j, ind, body = self._peek()
        if ind != indent:
            _fail(j + 1, "unexpected indentation")
        return self._list(indent) if body.startswith("- ") or body == "-" else self._map(indent)

    def _map(self, indent, first=None):
        out = {}
        while True:
            if first is not None:
                (j, body), first = first, None
            else:
                nxt = self._peek()
                if nxt is None or nxt[1] < indent:
                    return out
                j, ind, body = nxt
                if ind > indent:
                    _fail(j + 1, "unexpected indentation (a plain value may not continue on the next line)")
                if body.startswith("- ") or body == "-":
                    return out
                self.i = j + 1
            m = _KEY.match(body)
            if not m:
                _fail(j + 1, f"expected 'key: value', got: {body}")
            key = _dq(m.group(1), j + 1) if m.group(1) is not None else m.group(2).replace("''", "'") if m.group(2) is not None else m.group(3).strip()
            if key in out:
                _fail(j + 1, f"'{key}' is set twice")
            out[key] = self._value(body[m.end():], indent, j + 1, True)

    def _list(self, indent):
        out = []
        while True:
            nxt = self._peek()
            if nxt is None or nxt[1] != indent or not (nxt[2].startswith("- ") or nxt[2] == "-"):
                if nxt is not None and nxt[1] > indent:
                    _fail(nxt[0] + 1, "unexpected indentation")
                return out
            j, _, body = nxt
            self.i = j + 1
            rest = body[1:].lstrip(" ")
            inner = indent + (len(body) - len(rest))
            if _KEY.match(rest):
                out.append(self._map(inner, first=(j, rest)))
            else:
                out.append(self._value(rest, indent, j + 1, False))


def load(text):
    r = _Reader(text)
    if r._peek() is None:
        return None
    j, indent, body = r._peek()
    if body == "---" or body.startswith(("--- ", "%")):
        _fail(j + 1, "one document per file, without a '---' marker or directives")
    if indent == 0 and not (body.startswith("- ") or body == "-") and not _KEY.match(body):
        r.i = j + 1
        doc = r._value(body, -1, j + 1, False)
    else:
        doc = r._node(indent)
    left = r._peek()
    if left is not None:
        _fail(left[0] + 1, f"unexpected content: {left[2]}")
    return doc


def frontmatter(text):
    """(mapping, body) of a Markdown file with YAML frontmatter. An empty block is {}."""
    text = text.replace("\r\n", "\n").replace("\r", "\n")
    if not text.startswith("---\n"):
        raise ValueError("must start with a '---' frontmatter block")
    head, sep, body = text[4:].partition("\n---\n")
    if not sep:
        if text[4:].startswith("---\n"):
            head, body = "", text[8:]
        elif text[4:].endswith("\n---"):
            head, body = text[4:-4], ""
        else:
            raise ValueError("the frontmatter block is not closed by '---'")
    meta = load(head)
    if meta is None:
        meta = {}
    if not isinstance(meta, dict):
        raise ValueError("the frontmatter must be a mapping")
    return meta, body
