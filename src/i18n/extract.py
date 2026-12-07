# Writes src/i18n/en.json: every English string the window can show, numbered by a hash of the
# text, so a string that is changed gets a new number and its old translations stop being used.
# Run from the repo after changing what the window says, then translate what is new:
#   python src/i18n/extract.py
# A string counts when it is in gui.rs (outside its tests) and reads like text: it has a letter,
# starts with a capital or has a space, and is no format template ({}), path or key. Sky names
# and setting labels come from skies/mod.rs, the look's settings (their labels, help, headings and
# choices) from skies/look.rs, and the account warning from account.rs. Extra
# entries cost nothing; a string the window shows but this misses stays in English.
import hashlib
import json
import os
import re

HERE = os.path.dirname(os.path.abspath(__file__))
SRC = os.path.dirname(HERE)
LITERAL = re.compile(r'(?<![\w#])"((?:[^"\\]|\\.)*)"', re.S)


def unescape(body):
    out, i = [], 0
    while i < len(body):
        c = body[i]
        if c != "\\":
            out.append(c)
            i += 1
            continue
        n = body[i + 1]
        if n == "\n":
            i += 2
            while i < len(body) and body[i] in " \t\r\n":
                i += 1
        elif n == "u":
            end = body.index("}", i)
            out.append(chr(int(body[i + 3:end], 16)))
            i = end + 1
        else:
            out.append({"n": "\n", "t": "\t", "r": "\r", "\\": "\\", '"': '"', "'": "'", "0": "\0"}[n])
            i += 2
    return "".join(out)


def reads_like_text(text):
    if not re.search(r"[A-Za-z]", text) or "{" in text or "}" in text or "://" in text:
        return False
    if re.fullmatch(r"[A-Z0-9_]+", text) and "_" in text:
        return False
    if text.startswith((".", "/", "\\", "#", "@", "-")) or len(text) > 700:
        return False
    return text[:1].isupper() or " " in text.strip()


def read(path):
    return open(os.path.join(SRC, path), encoding="utf-8").read().replace("\r\n", "\n")


strings = []
gui = read("gui.rs")
gui = gui[: gui.find("\n#[cfg(test)]\nmod tests {")]
# Comments are no strings.
gui = re.sub(r"^\s*//.*$", "", gui, flags=re.M)
# Raw string literals stay in English and would unbalance the quote scan; leave them out.
gui = re.sub(r'(?<![\w#])r"[^"]*"', "", gui)
gui = re.sub(r'(?<![\w#])r#"(?:(?!"#).)*"#', "", gui, flags=re.S)
for match in LITERAL.finditer(gui):
    text = unescape(match.group(1))
    if reads_like_text(text):
        strings.append(text)

skies = read("skies/mod.rs")
label = skies[skies.index("pub fn label(self)"): skies.index("pub const OFFERED")]
strings += re.findall(r'=> "([^"]+)",', label)
strings += re.findall(r'(?:number|colour|pick)\("[A-Z_]+", "([^"]+)"', skies)
for choices in re.findall(r'pick\("[A-Z_]+", "[^"]+", &\[([^\]]*)\]', skies):
    strings += re.findall(r'"([^"]+)"', choices)

# The look's settings: every string of its list, bar each row's key (the first).
look = read("skies/look.rs")
look = look[look.index("const CAMERA"): look.index("/// A starting point")]
strings += re.findall(r'^const [A-Z]+: &str = "([^"]+)";', look, flags=re.M)
for row in re.findall(r"^    (?:slider|pick)\((.*?)\),$", look, flags=re.M | re.S):
    strings += re.findall(r'"([^"]+)"', row)[1:]

account = read("account.rs")
warning = re.search(r'pub const WARNING: &str =\s*"((?:[^"\\]|\\.)*)";', account, re.S)
if warning:
    strings.append(unescape(warning.group(1)))

english = {}
for text in strings:
    english.setdefault("s" + hashlib.sha1(text.encode("utf-8")).hexdigest()[:10], text)
with open(os.path.join(HERE, "en.json"), "w", encoding="utf-8", newline="\n") as f:
    json.dump(english, f, ensure_ascii=False, indent=1)
    f.write("\n")
words = sum(len(t.split()) for t in english.values())
print(f"{len(english)} strings, {words} words")
