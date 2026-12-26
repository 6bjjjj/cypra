# INI files, like Python's configparser.
#
#     import configparser
#     config = configparser.ConfigParser()
#     config.read("app.ini")
#     port = config.getint("server", "port", fallback=8000)
#     name = config["server"]["name"]
#     config["paths"] = {"data": "/srv/data", "log": "%(data)s/log"}
#     with open("app.ini", "w") as f: config.write(f)
#
# Values are texts; getint, getfloat and getboolean convert them. %(name)s stands for another value of the section or of [DEFAULT];
# with interpolation="extended" it is ${name} and ${section:name}, with interpolation=None nothing is replaced.
# Differences from Python: the names of options are always in lower case unless optionxform=False is given to the constructor, and
# there are no converters.

DEFAULTSECT = "DEFAULT"
MAX_INTERPOLATION_DEPTH = 10

class Error(Exception): pass
class NoSectionError(Error): pass
class DuplicateSectionError(Error): pass
class DuplicateOptionError(Error): pass
class NoOptionError(Error): pass
class InterpolationError(Error): pass
class InterpolationSyntaxError(InterpolationError): pass
class InterpolationMissingOptionError(InterpolationError): pass
class InterpolationDepthError(InterpolationError): pass
class ParsingError(Error): pass
class MissingSectionHeaderError(ParsingError): pass

struct _Missing: pass
# The texts of a tuple or list; one text stands for itself
def _texts(x=None) -> list[str]:
    if x is None: return []
    elif isinstance(x, str): return [x]
    elif isinstance(x, vartuple): return [s for s in x]
    elif isinstance(x, tuple): return _tuple_texts(x)
    else: return [s for s in x]
def _tuple_texts(x) -> list[str]:
    if isinstance(x, ((),)): return []
    else: return [x[0]] + _tuple_texts(x[1:])
type _Section = dict[str, str?]

class RawConfigParser:
    default_section: str = "DEFAULT"
    _defaults: _Section = {}
    _sections: dict[str, _Section] = {}
    _allow_no_value: bool = False
    _delimiters: list[str] = ["=", ":"]
    _comments: list[str] = ["#", ";"]
    _inline: list[str] = []
    _strict: bool = True
    _empty_lines: bool = True
    _style: str = ""                    # of the interpolation: "", "basic" or "extended"
    _lower: bool = True
    def __init__(self, defaults: dict[str, str] = {}, allow_no_value: bool = False, delimiters=("=", ":"), comment_prefixes=("#", ";"), inline_comment_prefixes=None,
                 strict: bool = True, empty_lines_in_values: bool = True, default_section: str = "DEFAULT", interpolation: str? = "", optionxform: bool = True):
        self._allow_no_value = allow_no_value
        self._delimiters = _texts(delimiters)
        self._comments = _texts(comment_prefixes)
        self._inline = _texts(inline_comment_prefixes)
        self._strict = strict
        self._empty_lines = empty_lines_in_values
        self.default_section = default_section
        self._style = interpolation ?? ""
        self._lower = optionxform
        for k, v in defaults.items(): self._defaults[self.optionxform(k)] = v
    def optionxform(self, optionstr: str) -> str: return optionstr.lower() if self._lower else optionstr
    def defaults(self) -> dict[str, str]: return {k: v ?? "" for k, v in self._defaults.items()}
    def sections(self) -> list[str]: return list(self._sections.keys())
    def add_section(self, section: str):
        if section == self.default_section: raise ValueError(f"Invalid section name: {section!r}")
        if section in self._sections: raise DuplicateSectionError(f"Section {section!r} already exists")
        self._sections[section] = {}
    def has_section(self, section: str) -> bool: return section in self._sections
    def _own(self, section: str) -> _Section:
        if section == self.default_section: return self._defaults
        if section not in self._sections: raise NoSectionError(f"No section: {section!r}")
        return self._sections[section]
    def options(self, section: str) -> list[str]:
        if section == self.default_section: raise NoSectionError(f"No section: {section!r}")
        out = list(self._own(section).keys())
        for k in self._defaults:
            if k not in out: out.append(k)
        return out
    def has_option(self, section: str, option: str) -> bool:
        k = self.optionxform(option)
        if not section or section == self.default_section: return k in self._defaults
        return section in self._sections and (k in self._sections[section] or k in self._defaults)

    # ------------------------------------------------------------ values

    def _raw(self, section: str, option: str) -> str?:
        own = self._own(section)
        k = self.optionxform(option)
        if k in own: return own[k]
        if k in self._defaults: return self._defaults[k]
        raise NoOptionError(f"No option {option!r} in section: {section!r}")
    def _value(self, section: str, option: str, raw: bool, vars: dict[str, str]) -> str:
        k = self.optionxform(option)
        for n, v in vars.items():
            if self.optionxform(n) == k: return v if raw else self._replaced(v, section, k, vars, 1)
        v = self._raw(section, option)
        if v is None: return "None" if not self._allow_no_value else ""
        return v if raw or not self._style else self._replaced(v, section, k, vars, 1)
    def get(self, section: str, option: str, raw: bool = False, vars: dict[str, str] = {}, fallback=_Missing()):
        if isinstance(fallback, _Missing): return self._value(section, option, raw, vars)
        else:
            if not self.has_option(section, option) and self.optionxform(option) not in vars: return fallback
            return self._value(section, option, raw, vars)
    def getint(self, section: str, option: str, raw: bool = False, vars: dict[str, str] = {}, fallback=_Missing()):
        if not isinstance(fallback, _Missing):
            if not self.has_option(section, option): return fallback
        return int(self._value(section, option, raw, vars))
    def getfloat(self, section: str, option: str, raw: bool = False, vars: dict[str, str] = {}, fallback=_Missing()):
        if not isinstance(fallback, _Missing):
            if not self.has_option(section, option): return fallback
        return float(self._value(section, option, raw, vars))
    def getboolean(self, section: str, option: str, raw: bool = False, vars: dict[str, str] = {}, fallback=_Missing()):
        if not isinstance(fallback, _Missing):
            if not self.has_option(section, option): return fallback
        return _boolean(self._value(section, option, raw, vars))
    # The pairs of a section, those of [DEFAULT] included
    def items(self, section: str, raw: bool = False) -> list[(str, str)]:
        self._own(section)
        names = [k for k in self._defaults]
        for k in self._own(section):
            if k not in names: names.append(k)
        return [(k, self._value(section, k, raw, {})) for k in names]
    def set(self, section: str, option: str, value: str? = None):
        if self._style == "basic" and value is not None:
            if "%" in value.replace("%%", "").replace("%(", ""): raise ValueError(f"invalid interpolation syntax in {value!r} at position {value.replace('%%', '..').find('%')}")
        self._own(section)[self.optionxform(option)] = value
    def remove_option(self, section: str, option: str) -> bool:
        own = self._own(section)
        k = self.optionxform(option)
        if k not in own: return False
        del own[k]
        return True
    def remove_section(self, section: str) -> bool:
        if section not in self._sections: return False
        del self._sections[section]
        return True
    def _replaced(self, text: str, section: str, option: str, vars: dict[str, str], depth: int) -> str:
        if depth > MAX_INTERPOLATION_DEPTH: raise InterpolationDepthError(f"Recursion limit exceeded in value substitution: option {option!r} in section {section!r} contains an interpolation key which cannot be substituted in {MAX_INTERPOLATION_DEPTH} steps. Raw value: {text!r}")
        mark = "%" if self._style == "basic" else "$"
        if not self._style or mark not in text: return text
        out = ""
        i = 0
        while i < len(text):
            c = text[i]
            if c != mark:
                out += c
                i += 1
                continue
            n = text[i + 1:i + 2]
            if n == mark:
                out += mark
                i += 2
                continue
            if mark == "%":
                e = text.find(")", i)
                if n != "(": raise InterpolationSyntaxError(f"'%' must be followed by '%' or '(', found: {text[i:]!r}")
                if e < 0 or text[e + 1:e + 2] != "s": raise InterpolationSyntaxError(f"bad interpolation variable reference {text[i:]!r}")
                out += self._other(section, text[i + 2:e], section, option, text, vars, depth)
                i = e + 2
            else:
                e = text.find("}", i)
                if n != "{": raise InterpolationSyntaxError(f"'$' must be followed by '$' or '{{', found: {text[i:]!r}")
                if e < 0: raise InterpolationSyntaxError(f"bad interpolation variable reference {text[i:]!r}")
                s, colon, o = text[i + 2:e].partition(":")
                out += self._other(s, o, section, option, text, vars, depth) if colon else self._other(section, s, section, option, text, vars, depth)
                i = e + 1
        return out
    def _other(self, section: str, name: str, at: str, option: str, text: str, vars: dict[str, str], depth: int) -> str:
        k = self.optionxform(name)
        for n, v in vars.items():
            if self.optionxform(n) == k: return self._replaced(v, section, option, vars, depth + 1)
        try: v = self._raw(section, name)
        except Error: raise InterpolationMissingOptionError(f"Bad value substitution: option {option!r} in section {at!r} contains an interpolation key {k!r} which is not a valid option name. Raw value: {text!r}")
        return self._replaced(v ?? "", section, option, vars, depth + 1)

    # ------------------------------------------------------------ config["section"]["option"]

    def __getitem__(self, key: str) -> SectionProxy:
        if key != self.default_section and key not in self._sections: raise KeyError(key)
        return SectionProxy(self, key)
    def __setitem__(self, key: str, value):
        if key == self.default_section: self._defaults.clear()
        else: self._sections[key] = {}
        own = self._own(key)
        for k, v in value.items(): own[self.optionxform(str(k))] = str(v)
    def __delitem__(self, key: str):
        if key == self.default_section: raise ValueError("Cannot remove the default section.")
        if key not in self._sections: raise KeyError(key)
        del self._sections[key]
    def __contains__(self, key: str) -> bool: return key == self.default_section or key in self._sections
    def __len__(self) -> int: return len(self._sections) + 1
    def __iter__(self) -> Iterator[str]:
        yield self.default_section
        for s in self._sections.keys(): yield s
    def keys(self) -> list[str]: return list(self)
    def values(self) -> list[SectionProxy]: return [self[s] for s in self]

    # ------------------------------------------------------------ reading and writing

    # Reads the files that exist and returns their names.
    def read(self, filenames, encoding: str? = None) -> list[str]:
        if isinstance(filenames, (list, tuple)):
            out: list[str] = []
            for f in filenames: out.extend(self.read(f, encoding))
            return out
        else:
            name = str(filenames)
            try:
                with open(name) as f: self._parse(f.read(), name)
            except OSError: return []
            return [name]
    def read_file(self, f, source: str = "<???>"): self._parse("".join([line for line in f]), source)
    def read_string(self, string: str, source: str = "<string>"): self._parse(string, source)
    def read_dict(self, dictionary, source: str = "<dict>"):
        for name, options in dictionary.items():
            if name != self.default_section and name not in self._sections: self._sections[name] = {}
            for k, v in options.items(): self._own(name)[self.optionxform(str(k))] = str(v)
    def _parse(self, text: str, source: str):
        section: str? = None
        option = ""
        lines: dict[str, list[str]] = {}            # "section\0option" to the lines of its value
        order: list[(str, str)] = []
        seen: set[str] = set()
        errors: list[str] = []
        level = 0
        for number, line in enumerate(text.splitlines(), 1):
            whole = line.strip()
            comment = any(whole.startswith(p) for p in self._comments + self._inline)
            value = "" if comment else whole
            for p in self._inline:
                k = 0
                while True:
                    k = value.find(p, k)
                    if k < 0: break
                    if k > 0 and value[k - 1].isspace():
                        value = value[:k].rstrip()
                        break
                    k += 1
            if not value:
                if self._empty_lines:
                    if not comment and option and section is not None and f"{section}\0{option}" in lines: lines[f"{section}\0{option}"].append("")
                else: level = 1 << 30
                continue
            indent = len(line) - len(line.lstrip())
            if section is not None and option and indent > level and f"{section}\0{option}" in lines:
                lines[f"{section}\0{option}"].append(value)
                continue
            level = indent
            if value[0] == "[" and "]" in value:
                name = value[1:value.rfind("]")]
                if name == self.default_section: pass
                elif name in self._sections:
                    if self._strict and name in seen: raise DuplicateSectionError(f"While reading from {source!r} [line {number:2d}]: section {name!r} already exists")
                else: self._sections[name] = {}
                seen.add(name)
                section = name
                option = ""
                continue
            if section is None: raise MissingSectionHeaderError(f"File contains no section headers.\nfile: {source!r}, line: {number}\n{line + chr(10)!r}")
            cut = min([k for k in [value.find(d) for d in self._delimiters] if k >= 0] + [len(value)])
            if cut == len(value) and not self._allow_no_value or cut == 0:
                errors.append(f"\n\t[line {number:2d}]: {line + chr(10)!r}")
                continue
            option = self.optionxform(value[:cut].rstrip())
            key = f"{section}\0{option}"
            if self._strict and key in seen: raise DuplicateOptionError(f"While reading from {source!r} [line {number:2d}]: option {option!r} in section {section!r} already exists")
            seen.add(key)
            if cut == len(value): self._own(section)[option] = None
            else:
                lines[key] = [value[cut + 1:].strip()]
                order.append((section, option))
        for s, o in order: self._own(s)[o] = "\n".join(lines[f"{s}\0{o}"]).rstrip()
        if errors: raise ParsingError(f"Source contains parsing errors: {source!r}{''.join(errors)}")
    # `fp` is an open file or anything with a method write()
    def write(self, fp, space_around_delimiters: bool = True):
        d = f" {self._delimiters[0]} " if space_around_delimiters else self._delimiters[0]
        if self._defaults: fp.write(_section_text(self.default_section, self._defaults, d))
        for name, options in self._sections.items(): fp.write(_section_text(name, options, d))
def _section_text(name: str, options: _Section, d: str) -> str:
    out = f"[{name}]\n"
    for k, v in options.items(): out += k + (d + v.replace("\n", "\n\t") if v is not None else "") + "\n"
    return out + "\n"
def _boolean(s: str) -> bool:
    if s.lower() in ["1", "yes", "true", "on"]: return True
    if s.lower() in ["0", "no", "false", "off"]: return False
    raise ValueError(f"Not a boolean: {s}")

class ConfigParser(RawConfigParser):
    def __init__(self, defaults: dict[str, str] = {}, allow_no_value: bool = False, delimiters=("=", ":"), comment_prefixes=("#", ";"), inline_comment_prefixes=None,
                 strict: bool = True, empty_lines_in_values: bool = True, default_section: str = "DEFAULT", interpolation: str? = "basic", optionxform: bool = True):
        super().__init__(defaults, allow_no_value, delimiters, comment_prefixes, inline_comment_prefixes, strict, empty_lines_in_values, default_section, interpolation, optionxform)
def ExtendedInterpolation() -> str: return "extended"
def BasicInterpolation() -> str: return "basic"
def Interpolation() -> str: return ""

# One section as a mapping
class SectionProxy:
    parser: RawConfigParser
    name: str
    def __getitem__(self, key: str) -> str:
        if not self.parser.has_option(self.name, key): raise KeyError(key)
        return self.parser._value(self.name, key, False, {})
    def __setitem__(self, key: str, value: str): self.parser.set(self.name, key, value)
    def __delitem__(self, key: str):
        if not self.parser.remove_option(self.name, key): raise KeyError(key)
    def __contains__(self, key: str) -> bool: return self.parser.has_option(self.name, key)
    def __len__(self) -> int: return len(self.keys())
    def __iter__(self) -> Iterator[str]:
        for k in self.keys(): yield k
    def __repr__(self) -> str: return f"<Section: {self.name}>"
    def keys(self) -> list[str]: return list(self.parser._defaults.keys()) if self.name == self.parser.default_section else self.parser.options(self.name)
    def values(self) -> list[str]: return [self[k] for k in self.keys()]
    def items(self) -> list[(str, str)]: return [(k, self[k]) for k in self.keys()]
    def get(self, option: str, fallback=None): return self.parser.get(self.name, option, fallback=fallback)
    def getint(self, option: str, fallback=None): return self.parser.getint(self.name, option, fallback=fallback)
    def getfloat(self, option: str, fallback=None): return self.parser.getfloat(self.name, option, fallback=fallback)
    def getboolean(self, option: str, fallback=None): return self.parser.getboolean(self.name, option, fallback=fallback)
