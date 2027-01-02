# Command-line arguments, like Python's argparse: the same calls, usage lines, help texts and error messages.
#
#     parser = argparse.ArgumentParser(description="Greets people.")
#     parser.add_argument("names", nargs="+", help="who to greet")
#     parser.add_argument("-c", "--count", type=int, default=1, help="repetitions")
#     parser.add_argument("--loud", action="store_true")
#     args = parser.parse_args()
#     for n in args.names: print(("HELLO " if args.loud else "hello ") + n, args.count + 1)
#
# The names, action=, nargs=, dest= and required= have to be literals in the call: they decide the types. args.count is an int here,
# because the argument always has a value; one that may be missing (no default, not required) is a json.Value, which is None or
# becomes the str, int or float that is expected: `if args.out: open(args.out, "w")`. type= takes any function from str that raises
# ValueError; the results may be int, float, str, bool, a list of these, pathlib.Path or a file (argparse.FileType).
#
# add_argument() also returns the argument itself. Its `value` has the type of the argument, whatever that is: count.value is an int
# after parse_args(), and a misspelt name is a compile error. Short forms for this style: add_flag, add_count, add_list, and
# add_parser() of the parser for sub-commands. parse(args) raises ArgumentError instead of ending the program.
#
# There are: add_subparsers, add_argument_group, add_mutually_exclusive_group, set_defaults (values and functions f(args)), parse_known_args,
# formatter_class with the classes of Python, and "%(default)s" and "%(prog)s" in texts. There are no classes of actions of one's own, no
# parents= and no files with arguments.

import json as _json, shutil as _shutil, textwrap as _textwrap
from pathlib import Path as _Path

extern def cys_args() -> list[str] threadsafe

SUPPRESS = "==SUPPRESS=="
OPTIONAL = "?"
ZERO_OR_MORE = "*"
ONE_OR_MORE = "+"
PARSER = "A..."
REMAINDER = "..."

# The name of the argument is part of the message when parse() raises it.
class ArgumentError(Exception): pass
# For functions given as type=: the message is shown as it is.
class ArgumentTypeError(Exception): pass

# What the parser needs to know about an argument, whatever its type
class Action:
    option_strings: list[str]
    dest: str
    nargs: str                      # "" one value, "0" none, "?", "*", "+", "3", "..." or "A..."
    help: str
    metavar: list[str]              # empty: made from dest or choices
    choices: list[str]              # as texts
    required: bool
    present: bool = False           # was it given on the command line?
    def title(self) -> str:
        if self.option_strings: return "/".join(self.option_strings)
        if len(self.metavar) == 1: return self.metavar[0]
        if len(self.metavar) > 1: return f"{self.metavar[0]}[, {self.metavar[1]}]" if self.nargs in ["*", "+"] else ", ".join(self.metavar)
        if self.dest and self.dest != SUPPRESS: return self.dest
        return "{" + ",".join(self.choices) + "}" if self.choices else ""
    # Takes the values that belong to it: converts and keeps them
    def take(self, values: list[str]): pass
    def reset(self): pass
    # The value for the namespace
    def put(self, to: Namespace): pass
    def default_text(self) -> str: return "None"
    def type_name(self) -> str: return "str"
    def usage(self) -> str: return self.option_strings[0]

class Argument[T](Action):
    convert: fn(str) -> T
    allowed: list[T]
    default: T?
    const: T?
    _kind: str = "str"
    _value: T? = None
    _as_given: _json.Value? = None      # the default, when it has another type than the values
    def reset(self): self._value = self.default
    def take(self, values: list[str]):
        if not values: self._value = self.const if self.option_strings else self.default
        else: self._value = _converted[T](self, self.convert, values[0], self.allowed)
    # The given value, or the default. An option that has neither raises; use get() or `present` for those.
    @property
    def value(self) -> T:
        v = self._value
        if v is None: raise ArgumentError(f"argument {self.title()} was not given and has no default; its .get() is None then")
        return v
    def get(self) -> T?: return self._value
    def put(self, to: Namespace):
        v = self._value
        raw = self._as_given
        if raw is not None and not self.present: to._set(self.dest, raw)
        elif v is None: to._set(self.dest, _json.Value.Null)
        else: _put(to, self.dest, v)
    def default_text(self) -> str:
        d = self.default
        raw = self._as_given
        return str(raw) if raw is not None else "None" if d is None else str(d)
    def type_name(self) -> str: return self._kind
class ListArgument[T](Action):
    convert: fn(str) -> T
    allowed: list[T]
    default: list[T]?
    adds: bool                      # append and extend keep what was there
    _kind: str = "str"
    value: list[T] = []
    _given: bool = False
    def reset(self):
        self.value = (self.default ?? []).copy()
        self._given = self.default is not None or not self.option_strings
    def take(self, values: list[str]):
        if not values and not self.option_strings: return
        new = [_converted[T](self, self.convert, v, self.allowed) for v in values]
        self.value = self.value + new if self.adds else new
        self._given = True
    def put(self, to: Namespace):
        if self._given: _put(to, self.dest, self.value)
        else: to._set(self.dest, _json.Value.Null)
    def default_text(self) -> str:
        d = self.default
        return "None" if d is None else str(d)
    def type_name(self) -> str: return self._kind
class Flag(Action):
    const: bool
    default: bool
    value: bool = False
    def reset(self): self.value = self.default
    def take(self, values: list[str]): self.value = self.const
    def put(self, to: Namespace): to._set(self.dest, _json.Value.Bool(self.value))
    def default_text(self) -> str: return str(self.default)
# --colour and --no-colour
class _Boolean(Flag):
    def usage(self) -> str: return " | ".join(self.option_strings)
class Counter(Action):
    default: int?
    value: int = 0
    def reset(self): self.value = self.default ?? 0
    def take(self, values: list[str]): self.value += 1
    def put(self, to: Namespace): to._set(self.dest, _json.Value.Int(self.value) if self.present or self.default is not None else _json.Value.Null)
    def default_text(self) -> str: return "None" if self.default is None else str(self.default ?? 0)
class _Constant[T](Action):
    const: T
    default: T?
    _value: T? = None
    def reset(self): self._value = self.default
    def take(self, values: list[str]): self._value = self.const
    def put(self, to: Namespace):
        v = self._value
        if v is None: to._set(self.dest, _json.Value.Null)
        else: _put(to, self.dest, v)
class _Help(Action): pass
class _Version(Action):
    version: str

def _put(to: Namespace, name: str, v):
    if isinstance(v, File): to._files[name] = v
    elif isinstance(v, _json.Value): to._set(name, v)
    elif isinstance(v, (bool, int, float, str, list[str], list[int], list[float], list[bool])): to._set(name, _json.of(v))
    elif isinstance(v, list): to._set(name, _json.of([str(x) for x in v]))
    else: to._set(name, _json.Value.Str(str(v)))
def _converted[T](a: Action, convert: fn(str) -> T, text: str, allowed: list[T]) -> T:
    why = ""
    try:
        v = convert(text)
        if not allowed or v in allowed: return v
        why = f"invalid choice: {str(v)!r} (choose from {', '.join([str(c) for c in allowed])})"
    except ArgumentTypeError as e: why = e.message
    except (ValueError, TypeError) as e:
        why = f"invalid {a.type_name()} value: {text!r}"
    raise ArgumentError(f"argument {a.title()}: {why}")
def _text(s: str) -> str: return s

# type=argparse.FileType("w"): the value is the open file; "-" is not supported.
def FileType(mode: Literal = "r", bufsize: int = -1, encoding: Literal = None, errors: Literal = None): return lambda path: _opened(path, mode, encoding, errors)
def _opened(path: str, mode: Literal, encoding: Literal, errors: Literal):
    try: return open(path, mode, -1, encoding, errors)
    except OSError as e: raise ArgumentTypeError(f"can't open {path!r}: {e}")

# The results: args.name, vars(args)["name"], "name" in args
class Namespace:
    _d: dict[str, _json.Value] = {}
    _files: dict[str, File] = {}
    _calls: dict[str, fn(Namespace) -> None] = {}
    def __init__(self, **kwargs):
        for k, v in kwargs.items(): self._d[k] = _json.of(v)
    def _set(self, name: str, v: _json.Value): self._d[name] = v
    def _has(self, name: str) -> bool: return name in self._d or name in self._files or name in self._calls
    def _at(self, name: str) -> _json.Value:
        if name not in self._d: raise AttributeError(f"'Namespace' object has no attribute {name!r}")
        return self._d[name]
    def __getattr__(self, name: Literal):
        # the type that the calls of add_argument() in the program decide
        if __noted("argparse." + name) == "int": return self._at(name).as_int()
        elif __noted("argparse." + name) == "float": return self._at(name).as_float()
        elif __noted("argparse." + name) == "str": return self._at(name).as_str()
        elif __noted("argparse." + name) == "bool": return self._at(name).as_bool()
        elif __noted("argparse." + name) == "list[str]": return [v.as_str() for v in self._at(name).as_list()]
        elif __noted("argparse." + name) == "list[int]": return [v.as_int() for v in self._at(name).as_list()]
        elif __noted("argparse." + name) == "list[float]": return [v.as_float() for v in self._at(name).as_list()]
        elif __noted("argparse." + name) == "Path": return _Path(self._at(name).as_str())
        elif __noted("argparse." + name) in ["File", "BinaryFile"]:
            if name not in self._files: raise AttributeError(f"the file {name!r} was not given")
            return self._files[name]
        elif __noted("argparse." + name) == "function":
            if name not in self._calls: raise AttributeError(f"'Namespace' object has no attribute {name!r}")
            return self._calls[name]
        else: return self._at(name)
    def __contains__(self, key: str) -> bool: return self._has(key)
    def __eq__(self, o: Namespace) -> bool: return self._d == o._d
    @property
    def __dict__(self) -> dict[str, _json.Value]: return self._d
    def __repr__(self) -> str: return "Namespace(" + ", ".join([f"{k}={v!r}" for k, v in self._d.items()] + [f"{k}=<function>" for k in self._calls]) + ")"

struct _Group:
    title: str
    description: str
    actions: list[Action]
class _Exclusive:
    required: bool
    actions: list[Action] = []

# What parsers and groups have in common: arguments can be added
class _Container:
    def _parser(self) -> ArgumentParser: raise NotImplementedError()
    def _place(self, a: Action): self._parser()._add(a, None, None)

    # An option ("-c", "--count") or a positional argument ("file")
    def add_argument(self, name1: Literal = "", name2: Literal = "", name3: Literal = "", name4: Literal = "", *, action: Literal = "store", nargs: Literal = None,
                     const=None, default=None, type=_text, choices=None, required: Literal = None, help: str? = None, metavar=None, dest: Literal = "", version: str = ""):
        if not __known(action) or not __known(nargs) or not __known(name1): __error("the names, action= and nargs= of add_argument() have to be literals in the call: they decide the type of the result")
        else:
            return self._make([n for n in [name1, name2, name3, name4] if n[:1] == "-"],
                (dest if dest != "" else name1 if name1[:1] != "-" else name1[2:] if name1[:2] == "--" else name2[2:] if name2[:2] == "--" else name3[2:] if name3[:2] == "--" else name4[2:] if name4[:2] == "--" else name1[1:]).replace("-", "_"),
                action, nargs, const, default, type, choices, required if required is not None else name1[:1] != "-" and nargs != "?" and nargs != "*" and nargs != "..." and default is None, help ?? "", _metavars(metavar), version, name1[:1] == "-", required)
    def _make(self, names: list[str], dest: Literal, action: Literal, nargs: Literal, const, default, type, choices, needed: bool, help: str, metavar: list[str], version: str, option: Literal, required: Literal):
        if action == "help": return self._keep(_Help(names, SUPPRESS, "0", help if help else "show this help message and exit", [], [], False))
        elif action == "version": return self._keep(_Version(names, SUPPRESS, "0", help if help else "show program's version number and exit", [], [], False, version=version))
        elif action == "store_true":
            _declare(dest, False, True)
            return self._keep(Flag(names, dest, "0", help, [], [], needed and required == True, const=True, default=_flag(default, False)))
        elif action == "store_false":
            _declare(dest, False, True)
            return self._keep(Flag(names, dest, "0", help, [], [], needed and required == True, const=False, default=_flag(default, True)))
        elif action == "boolean":
            _declare(dest, False, default is not None or required == True)
            return self._boolean(names, dest, help, needed and required == True, default)
        elif action == "count":
            _declare(dest, 0, default is not None or required == True)
            return self._keep(Counter(names, dest, "0", help, [], [], needed and required == True, default=default))
        elif action == "store_const":
            _declare(dest, const, default is not None or required == True)
            return self._keep(_Constant(names, dest, "0", help, metavar, [], needed and required == True, const=const, default=default))
        elif action == "append" and nargs is not None: __error("action='append' with nargs= does not exist here: use action='extend'")
        elif action == "append" or action == "extend" or nargs == "*" or nargs == "+" or nargs == "..." or isinstance(nargs, int):
            return self._list(_kind_of(type.__name__), names, dest, action, nargs, default, type, choices, needed, help, metavar, option, required)
        elif action == "store": return self._single(_kind_of(type.__name__), names, dest, nargs, const, default, type, choices, needed, help, metavar, option, required)
        else: __error("this action of add_argument() does not exist here")
    def _single[T](self, kind: str, names: list[str], dest: Literal, nargs: Literal, const, default, type: fn(str) -> T, choices, needed: bool, help: str, metavar: list[str], option: Literal, required: Literal) -> Argument[T]:
        allowed = _allowed(choices, type)
        a = Argument[T](names, dest, nargs if nargs is not None else "", help, metavar, [str(c) for c in allowed], needed, convert=type, allowed=allowed, default=_default(default, type), const=const)
        a._kind = kind
        _declare_one(dest, a._value, a.allowed, default, required == True or not option and nargs is None)
        a._as_given = _given_default(default, a.allowed)
        return self._keep(a)
    def _list[T](self, kind: str, names: list[str], dest: Literal, action: Literal, nargs: Literal, default, type: fn(str) -> T, choices, needed: bool, help: str, metavar: list[str], option: Literal, required: Literal) -> ListArgument[T]:
        allowed = _allowed(choices, type)
        a = ListArgument[T](names, dest, "" if action == "append" else str(nargs) if nargs is not None else "+", help, metavar, [str(c) for c in allowed], needed, convert=type, allowed=allowed, default=default, adds=action != "store")
        a._kind = kind
        _declare(dest, a.value, default is not None or required == True or not option)
        return self._keep(a)
    def _boolean(self, names: list[str], dest: str, help: str, needed: bool, default) -> Flag:
        all: list[str] = []
        for n in names:
            all.append(n)
            if n.startswith("--"): all.append("--no-" + n[2:])
        a = _Boolean(all, dest, "0", help, [], [], needed, const=True, default=_flag(default, False))
        self._place(a)
        return a
    def _keep(self, a):
        self._place(a)
        a.reset()
        return a

    # ---- the short forms for typed values
    # Any number of values: all remaining positional arguments, also those between options, or everything up to the next option
    def add_list[T](self, name: str, alias: str = "", type: fn(str) -> T = _text, help: str = "", choices: list[T] = [], metavar: str = "", required: bool = False) -> ListArgument[T]:
        if not name.startswith("-"): self._parser()._mixed = True
        return self._keep(ListArgument[T](_names(name, alias), _dest_of([name, alias]), "+" if required or name.startswith("-") else "*", help, [metavar] if metavar else [], [str(c) for c in choices], required, convert=type, allowed=choices, default=[], adds=True))
    # True when the option is given
    def add_flag(self, name: str, alias: str = "", help: str = "") -> Flag: return self._keep(Flag(_names(name, alias), _dest_of([name, alias]), "0", help, [], [], False, const=True, default=False))
    # How often the option is given: -vvv is 3
    def add_count(self, name: str, alias: str = "", help: str = "") -> Counter: return self._keep(Counter(_names(name, alias), _dest_of([name, alias]), "0", help, [], [], False, default=0))
def _names(name: str, alias: str) -> list[str]:
    if alias and not (name.startswith("-") and alias.startswith("-")): raise ValueError(f"positional argument {name!r} cannot have an alias")
    return [name, alias] if alias else [name] if name.startswith("-") else []
def _dest_of(names: list[str]) -> str:
    for n in names:
        if n.startswith("--"): return n[2:].replace("-", "_")
    return names[0].lstrip("-").replace("-", "_")
# Remembers the type of args.DEST; an argument that may have no value, or two arguments of different types, are json.Values.
def _declare(dest: Literal, sample, definite: Literal):
    if definite and __noted("argparse." + dest) != "value": __note("argparse." + dest, sample)
    else: __note("argparse." + dest, _json.Value.Null)
# A number like the int 3 for type=float is an int in the namespace, as in Python: then the type is not certain.
def _declare_one(dest: Literal, sample, allowed, default, definite: Literal):
    if default is None: _declare(dest, sample, definite)
    elif isinstance(default, int) and isinstance(allowed, list[float]): _declare(dest, sample, False)
    else: _declare(dest, sample, True)
def _given_default(default, allowed) -> _json.Value?:
    if isinstance(default, int) and isinstance(allowed, list[float]): return _json.Value.Int(default)
    else: return None
# The name of the function type= for messages
def _kind_of(name: str) -> str: return "str" if name == "_text" else name
def _flag(default, otherwise: bool) -> bool:
    if default is None: return otherwise
    else: return bool(default)
def _metavars(m) -> list[str]:
    if m is None: return []
    elif isinstance(m, str): return [m]
    else: return [str(x) for x in m]
def _allowed[T](choices, type: fn(str) -> T) -> list[T]:
    if choices is None: return []
    elif isinstance(choices, dict): return [k for k in choices.keys()]
    else: return [c for c in choices]
# A default given as a text is converted like one from the command line.
def _default[T](default, type: fn(str) -> T) -> T?:
    if default is None: return None
    elif isinstance(default, str): return type(default)
    else: return default

class _Section(_Container):
    _p: ArgumentParser
    _group: _Group?
    _exclusive: _Exclusive?
    def _parser(self) -> ArgumentParser: return self._p
    def _place(self, a: Action): self._p._add(a, self._group, self._exclusive)
    def add_mutually_exclusive_group(self, required: bool = False) -> _Section: return self._p._exclusive_in(self._group, required)

# The object that add_subparsers() returns
class SubParsers(Action):
    _p: ArgumentParser
    _parsers: list[ArgumentParser] = []
    _shown: list[(str, str)] = []           # name with its aliases, and help
    title_text: str = ""
    description: str = ""
    def add_parser(self, name: str, help: str? = None, description: str? = None, epilog: str? = None, aliases: list[str] = [], prog: str? = None, formatter_class: str = "", add_help: bool = True) -> ArgumentParser:
        p = ArgumentParser(prog ?? f"{self._p._prefix()} {name}", description, epilog, formatter_class=formatter_class, add_help=add_help)
        p._name = name
        p._aliases = aliases
        self._parsers.append(p)
        self.choices.append(name)
        self.choices.extend(aliases)
        if help is not None: self._shown.append((f"{name} ({', '.join(aliases)})" if aliases else name, help))
        return p
    def _named(self, name: str) -> ArgumentParser?:
        for p in self._parsers:
            if p._name == name or name in p._aliases: return p
        return None

class ArgumentParser(_Container):
    prog: str
    description: str
    epilog: str
    usage: str
    command: str = ""                       # name of the sub-command that was given
    extras: list[str] = []                  # what parse_known_args did not understand
    _name: str = ""
    _aliases: list[str] = []
    _actions: list[Action] = []
    _groups: list[_Group] = []
    _exclusives: list[_Exclusive] = []
    _subs: SubParsers? = None
    _formatter: str = ""
    _abbrev: bool = True
    _mixed: bool = False                    # positional arguments may stand between options wherever they like
    _defaults: Namespace = Namespace()
    _asked: str = ""                        # "help" or "version"
    _asked_text: str = ""

    # Without names the order is prog, description, epilog; the others need their names.
    def __init__(self, prog: str? = None, description: str? = None, epilog: str? = None, version: str = "", usage: str? = None, formatter_class: str = "", add_help: bool = True,
                 allow_abbrev: bool = True, exit_on_error: bool = True, conflict_handler: str = "error", prefix_chars: str = "-"):
        args = cys_args()
        self.prog = prog ?? (args[0].replace("\\", "/").split("/")[-1].removesuffix(".exe") if args else "program")
        self.usage = usage ?? ""
        self.description = description ?? ""
        self.epilog = epilog ?? ""
        self._formatter = formatter_class
        self._abbrev = allow_abbrev
        self._groups = [_Group("positional arguments", "", []), _Group("options", "", [])]
        if add_help: self._place(_Help(["-h", "--help"], SUPPRESS, "0", "show this help message and exit", [], [], False))
        if version: self._place(_Version(["--version"], SUPPRESS, "0", "show program's version number and exit", [], [], False, version=version))
    def _parser(self) -> ArgumentParser: return self
    def _add(self, a: Action, group: _Group?, exclusive: _Exclusive?):
        for n in a.option_strings:
            for b in self._actions:
                if n in b.option_strings: raise ArgumentError(f"argument {a.title()}: conflicting option string: {n}")
        self._actions.append(a)
        g = group ?? self._groups[1 if a.option_strings else 0]
        g.actions.append(a)
        if exclusive is not None: exclusive.actions.append(a)
    def add_argument_group(self, title: str = "", description: str = "") -> _Section:
        g = _Group(title, description, [])
        self._groups.append(g)
        return _Section(self, g, None)
    def add_mutually_exclusive_group(self, required: bool = False) -> _Section: return self._exclusive_in(None, required)
    def _exclusive_in(self, group: _Group?, required: bool) -> _Section:
        e = _Exclusive(required)
        self._exclusives.append(e)
        return _Section(self, group, e)
    # Sub-commands: sub = parser.add_subparsers(dest="command"); init = sub.add_parser("init", help="...")
    def add_subparsers(self, title: str = "", description: str = "", dest: Literal = "", required: bool = False, help: str = "", metavar: str? = None, prog: str? = None) -> SubParsers:
        if dest != "": __note("argparse." + dest, _json.Value.Null)
        return self._sub_commands(title, description, dest, required, help, metavar)
    def _sub_commands(self, title: str, description: str, dest: str, required: bool, help: str, metavar: str?) -> SubParsers:
        if self._subs is not None: raise ArgumentError("cannot have multiple subparser arguments")
        s = SubParsers([], dest if dest else SUPPRESS, PARSER, help, [metavar ?? ""] if metavar is not None else [], [], required, _p=self)
        self._subs = s
        if title or description:
            g = _Group(title if title else "subcommands", description, [])
            self._groups.append(g)
            self._add(s, g, None)
        else: self._add(s, None, None)
        return s
    # A sub-command without add_subparsers(): `command` of this parser tells which one was used.
    def add_parser(self, name: str, help: str = "") -> ArgumentParser:
        s = self._subs ?? self._sub_commands("", "", "command", True, "", None)
        return s.add_parser(name, help, help)
    # The names before a sub-command in its usage: the program and its own positional arguments
    def _prefix(self) -> str: return " ".join([self.prog] + [_args_text(a) for a in self._actions if not a.option_strings and not isinstance(a, SubParsers)])
    # Values for the namespace that no argument gives; a function f(args) is called as args.NAME(args).
    def set_defaults(self, **kwargs):
        __notes("argparse.", kwargs)
        self._set_defaults(__pairs(kwargs))
    def _set_defaults(self, pairs):
        if isinstance(pairs, ((),)): pass
        else:
            self._one_default(pairs[0][0], pairs[0][1])
            self._set_defaults(pairs[1:])
    def _one_default(self, name: str, value):
        if callable(value):
            def call(args: Namespace): value(args)
            self._defaults._calls[name] = call
        else: _put(self._defaults, name, value)
    def get_default(self, dest: str) -> _json.Value: return self._defaults._d.get(dest, _json.Value.Null)

    # ------------------------------------------------------------ parsing

    # Parses the command line (or `args`). Prints help, or a message and the usage, and ends the program when necessary.
    def parse_args(self, args: list[str]? = None, namespace: Namespace? = None) -> Namespace:
        ns, rest = self.parse_known_args(args, namespace)
        if rest: self.error(f"unrecognized arguments: {' '.join(rest)}")
        return ns
    # Like parse_args, but what it does not understand is the second result.
    def parse_known_args(self, args: list[str]? = None, namespace: Namespace? = None) -> (Namespace, list[str]):
        ns = namespace ?? Namespace()
        try: self._parse(args ?? cys_args()[1:], ns)
        except ArgumentError as e: self._last().error(e.message)
        p = self._last()
        if p._asked:
            print(p._asked_text, end="")
            exit(0)
        return (ns, self.extras)
    def parse_intermixed_args(self, args: list[str]? = None) -> Namespace:
        self._mixed = True
        return self.parse_args(args)
    def exit(self, status: int = 0, message: str? = None):
        if message is not None: eprint(message, end="")
        quit(status)
    def error(self, message: str) -> Never:
        eprint(self.format_usage() + f"{self.prog}: error: {message}")
        quit(2)
    # The parser of the sub-command that was given, or this one
    def _last(self) -> ArgumentParser:
        s = self._subs
        if s is None or not self.command or self._asked: return self
        p = s._named(self.command)
        return self if p is None else p._last()
    # Raises ArgumentError and never prints or exits.
    def parse(self, args: list[str]): self._parse(args, Namespace())

    def _parse(self, args: list[str], ns: Namespace):
        self.extras = []
        self.command = ""
        self._asked = ""
        for a in self._actions:
            a.present = False
            a.reset()
            if a.dest != SUPPRESS and not ns._has(a.dest):
                if isinstance(a, SubParsers): ns._set(a.dest, _json.Value.Null)
                else: a.put(ns)
        for k, v in self._defaults._d.items(): ns._set(k, v)
        for k, f in self._defaults._calls.items(): ns._calls[k] = f
        # "O" for an option, "A" for another argument, "-" for "--"
        pattern = ""
        found: dict[int, list[_Match]] = {}
        for i, s in enumerate(args):
            if "-" in pattern: pattern += "A"
            elif s == "--": pattern += "-"
            else:
                m = self._option(s)
                if m is None: pattern += "A"
                else:
                    found[i] = m
                    pattern += "O"
        todo = [a for a in self._actions if not a.option_strings]
        last = pattern.rfind("O")
        at = 0
        words: list[str] = []
        while at <= last:
            next_option = pattern.find("O", at)
            if self._mixed:
                words.extend(args[at:next_option])
                at = next_option
            elif at != next_option:
                end = self._positionals(todo, args, pattern, at, ns)
                if self._asked: return
                if end > at:
                    at = end
                    continue
            if pattern[at] != "O":
                self.extras.extend(args[at:next_option])
                at = next_option
            at = self._take_option(found[at], args, pattern, at, ns)
            if self._asked: return
        if self._mixed:
            words.extend([w for w in args[at:] if w != "--"])
            end = self._positionals(todo, words, "A" * len(words), 0, ns)
        else: end = self._positionals(todo, args, pattern, at, ns)
        if self._asked: return
        s = self._subs
        if s is not None and self.command:
            p = s._named(self.command)
            if p is not None and p._last()._asked: return
        self.extras.extend(words[end:] if self._mixed else args[end:])
        missing = [a.title() for a in self._actions if a.required and not a.present]
        if missing: raise ArgumentError(f"the following arguments are required: {', '.join(missing)}")
        for g in self._exclusives:
            if g.required and not any(a.present for a in g.actions): raise ArgumentError(f"one of the arguments {' '.join([a.title() for a in g.actions if a.help != SUPPRESS])} is required")

    def _run(self, a: Action, values: list[str], option: str, ns: Namespace):
        if a.option_strings or values:
            for g in self._exclusives:
                if any(b is a for b in g.actions):
                    for b in g.actions:
                        if b is not a and b.present: raise ArgumentError(f"argument {a.title()}: not allowed with argument {b.title()}")
        a.present = True
        if isinstance(a, _Help):
            self._asked = "help"
            self._asked_text = self.format_help()
        elif isinstance(a, _Version):
            self._asked = "version"
            self._asked_text = a.version.replace("%(prog)s", self.prog) + "\n"
        elif isinstance(a, SubParsers):
            p = a._named(values[0])
            if p is None: raise ArgumentError(f"argument {a.title()}: invalid choice: {values[0]!r} (choose from {', '.join(a.choices)})")
            self.command = values[0]
            if a.dest != SUPPRESS: ns._set(a.dest, _json.Value.Str(values[0]))
            inner = Namespace()
            p._parse(values[1:], inner)
            for k, v in inner._d.items(): ns._set(k, v)
            for k, f in inner._files.items(): ns._files[k] = f
            for k, f in inner._calls.items(): ns._calls[k] = f
            self.extras.extend(p.extras)
        else:
            if isinstance(a, _Boolean): a.value = not option.startswith("--no-")
            else: a.take(values)
            if a.dest != SUPPRESS: a.put(ns)

    # As many of the positional arguments as fit the next words; the index after them
    def _positionals(self, todo: list[Action], args: list[str], pattern: str, start: int, ns: Namespace) -> int:
        counts = _share(todo, pattern[start:])
        at = start
        for k, n in enumerate(counts):
            a = todo[k]
            values = args[at:at + n]
            if a.nargs == PARSER:
                if pattern[at:at + 1] == "-": values.remove("--")
            elif a.nargs != REMAINDER and "-" in pattern[at:at + n]: values.remove("--")
            at += n
            self._run(a, values, "", ns)
            if self._asked: break
        del todo[:len(counts)]
        return at
    def _take_option(self, found: list[_Match], args: list[str], pattern: str, start: int, ns: Namespace) -> int:
        if len(found) > 1: raise ArgumentError(f"ambiguous option: {args[start]} could match {', '.join([m.option for m in found])}")
        a, option, eq, value = found[0].action, found[0].option, found[0].eq, found[0].value
        todo: list[(Action, list[str], str)] = []
        stop = start + 1
        while True:
            if a is None:
                self.extras.append(args[start])
                return stop
            if value is None:
                n = _count_for(a, pattern[start + 1:])
                stop = start + 1 + n
                todo.append((a, args[start + 1:stop], option))
                break
            n = _count_for(a, "A")
            if n == 0 and option[1:2] != "-" and value != "":
                # -abc is -a -bc
                if eq or value[0] == "-": raise ArgumentError(f"argument {a.title()}: ignored explicit argument {value!r}")
                todo.append((a, [], option))
                option = "-" + value[0]
                b = self._exact(option)
                if b is None:
                    self.extras.append("-" + value)
                    break
                a = b
                rest = value[1:]
                if not rest:
                    eq = False
                    value = None
                elif rest[0] == "=":
                    eq = True
                    value = rest[1:]
                else:
                    eq = False
                    value = rest
            elif n == 1:
                todo.append((a, [value], option))
                break
            else: raise ArgumentError(f"argument {a.title()}: ignored explicit argument {value!r}")
        for x, values, name in todo:
            self._run(x, values, name, ns)
            if self._asked: break
        return stop
    def _exact(self, option: str) -> Action?:
        for a in self._actions:
            if option in a.option_strings: return a
        return None
    # What an argument that begins with "-" may mean; None when it is not an option
    def _option(self, s: str) -> list[_Match]?:
        if len(s) < 2 or s[0] != "-":
            return None
        a = self._exact(s)
        if a is not None: return [_Match(a, s, False, None)]
        name, eq, value = s.partition("=")
        if eq:
            b = self._exact(name)
            if b is not None: return [_Match(b, name, True, value)]
        hits: list[_Match] = []
        for x in self._actions:
            for o in x.option_strings:
                if s[1] == "-":
                    if self._abbrev and o.startswith(name): hits.append(_Match(x, o, eq != "", value if eq else None))
                elif o == s[:2]: hits.append(_Match(x, o, False, s[2:]))
                elif self._abbrev and o.startswith(name): hits.append(_Match(x, o, eq != "", value if eq else None))
        if hits: return hits
        if _is_number(s) and not any(_is_number(o) for x in self._actions for o in x.option_strings): return None
        if " " in s: return None
        return [_Match(None, s, False, None)]

    # ------------------------------------------------------------ usage and help

    def format_usage(self) -> str:
        if self.usage: return f"usage: {self.usage.replace('%(prog)s', self.prog)}\n"
        shown = [a for a in self._actions]
        options, words = [a for a in shown if a.option_strings], [a for a in shown if not a.option_strings]
        text = self._usage_of(options + words)
        line = f"{self.prog} {text}" if text else self.prog
        width = _width()
        if 7 + len(line) <= width: return f"usage: {line}\n"
        left, right = _usage_parts(self._usage_of(options)), _usage_parts(self._usage_of(words))
        lines: list[str] = []
        if 7 + len(self.prog) <= 0.75 * width:
            indent = " " * (7 + len(self.prog) + 1)
            if left: lines = _lines([self.prog] + left, indent, width, 7) + _lines(right, indent, width, -1)
            elif right: lines = _lines([self.prog] + right, indent, width, 7)
            else: lines = [self.prog]
        else:
            lines = _lines(left + right, " " * 7, width, -1)
            if len(lines) > 1: lines = _lines(left, " " * 7, width, -1) + _lines(right, " " * 7, width, -1)
            lines = [self.prog] + lines
        return "usage: " + "\n".join(lines) + "\n"
    def _usage_of(self, actions: list[Action]) -> str:
        out: list[str] = []
        k = 0
        while k < len(actions):
            a = actions[k]
            g = self._group_at(actions, k)
            if g is not None:
                parts = [_usage_part(x, True) for x in g.actions if x.help != SUPPRESS]
                k += len(g.actions)
                if not parts: continue
                inner = " | ".join(parts)
                out.append(f"[{inner}]" if not g.required else f"({inner})" if len(parts) > 1 else inner)
                continue
            k += 1
            if a.help != SUPPRESS: out.append(_usage_part(a, False))
        return " ".join([p for p in out if p])
    # The exclusive group whose arguments stand together from actions[k] on
    def _group_at(self, actions: list[Action], k: int) -> _Exclusive?:
        for g in self._exclusives:
            n = len(g.actions)
            if n > 0 and k + n <= len(actions) and all(actions[k + i] is g.actions[i] for i in range(n)): return g
        return None
    def format_help(self) -> str:
        out = self.format_usage()
        width = _width()
        if self.description: out += "\n" + self._fill(self.description, width, "")
        widest = 0
        for g in self._groups:
            for a in g.actions:
                if a.help == SUPPRESS: continue
                widest = max(widest, len(_invocation(a)) + 2)
                if isinstance(a, SubParsers):
                    for name, _ in a._shown: widest = max(widest, len(name) + 4)
        column = min(widest + 2, 24)
        for g in self._groups:
            rows = "".join([self._row(a, column, width) for a in g.actions if a.help != SUPPRESS])
            text = self._fill(g.description, width, "  ") if g.description else ""
            if rows or text: out += f"\n{g.title}:\n" + text + ("\n" if rows and text else "") + rows
        if self.epilog: out += "\n" + self._fill(self.epilog, width, "")
        return out
    def _fill(self, text: str, width: int, indent: str) -> str:
        t = text.replace("%(prog)s", self.prog)
        if self._formatter in ["raw", "rawtext"]: return "".join([indent + s if s.strip() else s for s in t.splitlines(True)]).rstrip("\n") + "\n"
        return _textwrap.fill(" ".join(t.split()), width - len(indent), indent, indent) + "\n"
    def _row(self, a: Action, column: int, width: int) -> str:
        out = _entry(_invocation(a), 2, self._help_lines(a, width - column), column)
        if isinstance(a, SubParsers):
            for name, help in a._shown: out += _entry(name, 4, _split(help, max(width - column, 11), self._formatter), column)
        return out
    def _help_lines(self, a: Action, width: int) -> list[str]:
        h = a.help
        if not h: return []
        if self._formatter == "defaults" and "%(default)" not in h and a.default_text() != SUPPRESS and a.dest != SUPPRESS and (a.option_strings or a.nargs in ["?", "*"]): h += " (default: %(default)s)"
        if "%" in h:
            for k, v in [("prog", self.prog), ("default", a.default_text()), ("dest", a.dest), ("choices", ", ".join(a.choices)), ("type", a.type_name()), ("metavar", " ".join(a.metavar)), ("nargs", a.nargs)]: h = h.replace(f"%({k})s", v).replace(f"%({k})d", v)
            h = h.replace("%%", "%")
        return _split(h, max(width, 11), self._formatter)
    def print_help(self, file=None): _print_to(self.format_help(), file)
    def print_usage(self, file=None): _print_to(self.format_usage(), file)
def _print_to(text: str, file=None):
    if file is None: print(text, end="")
    else: file.write(text)

# formatter_class=
HelpFormatter = ""
RawDescriptionHelpFormatter = "raw"
RawTextHelpFormatter = "rawtext"
ArgumentDefaultsHelpFormatter = "defaults"
MetavarTypeHelpFormatter = ""
BooleanOptionalAction = "boolean"

struct _Match:
    action: Action?
    option: str
    eq: bool
    value: str?
def _is_number(s: str) -> bool:
    t = s[1:] if s.startswith("-") else ""
    a, dot, b = t.partition(".")
    return (a.isdigit() or not a) and (b.isdigit() if dot else bool(a))
# How many of the words at the start of the pattern an option takes
def _count_for(a: Action, pattern: str) -> int:
    n = 0
    while n < len(pattern) and pattern[n] == "A": n += 1
    if a.nargs == "0": return 0
    if a.nargs == "":
        if n < 1: raise ArgumentError(f"argument {a.title()}: expected one argument")
        return 1
    if a.nargs == "?": return min(n, 1)
    if a.nargs == "*": return n
    if a.nargs == "+":
        if n < 1: raise ArgumentError(f"argument {a.title()}: expected at least one argument")
        return n
    if a.nargs == REMAINDER: return len(pattern)
    want = int(a.nargs)
    if len(pattern) < want or "-" in pattern[:want]: raise ArgumentError(f"argument {a.title()}: expected {want} argument{'' if want == 1 else 's'}")
    return want
# The words of the pattern for each of the first positional arguments, like greedy matching of regular expressions
def _share(todo: list[Action], pattern: str) -> list[int]:
    for k in range(len(todo), 0, -1):
        r = _match(todo[:k], 0, pattern, 0)
        if r is not None:
            if sum(r) < len(pattern) and pattern[sum(r)] == "O":
                while r and r[-1] == 0: r.pop()
            return r
    return []
def _match(todo: list[Action], k: int, pattern: str, at: int) -> list[int]?:
    if k == len(todo): return []
    kind = todo[k].nargs
    n = at
    while n < len(pattern) and pattern[n] == "-": n += 1
    dashes = n - at
    words = 0                       # A and - up to the next option
    while at + words < len(pattern) and pattern[at + words] != "O": words += 1
    rest = len(pattern) - at
    options: list[int] = []         # the lengths to try, the longest first
    if kind == REMAINDER: options = [rest]
    elif kind == PARSER: options = [rest] if pattern[n:n + 1] == "A" else []
    elif kind == "*": options = list(range(words, -1, -1))
    elif kind == "+": options = list(range(words, dashes, -1)) if pattern[n:n + 1] == "A" else []
    else:
        want = 1 if kind in ["", "?"] else int(kind)
        i, got = at, 0
        while i < len(pattern) and (pattern[i] == "-" or pattern[i] == "A" and got < want):
            if pattern[i] == "A": got += 1
            i += 1
        if got == want: options.append(i - at)
        if kind == "?": options.append(dashes)
    for x in options:
        r = _match(todo, k + 1, pattern, at + x)
        if r is not None: return [x] + r
    return None

def _width() -> int: return max(_shutil.get_terminal_size().columns - 2, 11)
def _meta(a: Action) -> str: return a.metavar[0] if a.metavar else "{" + ",".join(a.choices) + "}" if a.choices else a.dest.upper() if a.option_strings else a.dest
def _args_text(a: Action) -> str:
    m = _meta(a)
    two = a.metavar[1] if len(a.metavar) > 1 else m
    if a.nargs == "0": return ""
    if a.nargs == "": return m
    if a.nargs == "?": return f"[{m}]"
    if a.nargs == "*": return f"[{m} [{two} ...]]" if len(a.metavar) == 2 else f"[{m} ...]"
    if a.nargs == "+": return f"{m} [{two} ...]"
    if a.nargs == REMAINDER: return "..."
    if a.nargs == PARSER: return m + " ..."
    return " ".join([a.metavar[i] if len(a.metavar) > 1 else m for i in range(int(a.nargs))])
def _usage_part(a: Action, grouped: bool) -> str:
    if not a.option_strings:
        s = _args_text(a)
        return s[1:-1] if grouped and s[:1] == "[" and s[-1:] == "]" else s
    s = a.usage() if a.nargs == "0" else f"{a.option_strings[0]} {_args_text(a)}"
    return s if a.required or grouped else f"[{s}]"
def _invocation(a: Action) -> str:
    if not a.option_strings: return a.metavar[0] if a.metavar else _meta(a)
    if a.nargs == "0": return ", ".join(a.option_strings)
    return ", ".join([f"{o} {_args_text(a)}" for o in a.option_strings])
def _entry(left: str, indent: int, help: list[str], column: int) -> str:
    if not help: return " " * indent + left + "\n"
    width = column - indent - 2
    if len(left) <= width: out = " " * indent + left.ljust(width) + "  " + help[0] + "\n"
    else: out = " " * indent + left + "\n" + " " * column + help[0] + "\n"
    for s in help[1:]: out += " " * column + s + "\n"
    return out
def _split(text: str, width: int, formatter: str) -> list[str]: return text.splitlines() if formatter == "rawtext" else _textwrap.wrap(" ".join(text.split()), width)
# The parts of a usage text that stay together: "[-c COUNT]", "(-a | -b)", "file"
def _usage_parts(s: str) -> list[str]:
    out: list[str] = []
    depth, word = 0, ""
    for c in s:
        if c == " " and depth == 0:
            if word: out.append(word)
            word = ""
            continue
        if c in "[(": depth += 1
        elif c in "])": depth -= 1
        word += c
    if word: out.append(word)
    return out
def _lines(parts: list[str], indent: str, width: int, first: int) -> list[str]:
    out: list[str] = []
    line: list[str] = []
    n = (first if first >= 0 else len(indent)) - 1
    for p in parts:
        if n + 1 + len(p) > width and line:
            out.append(indent + " ".join(line))
            line = []
            n = len(indent) - 1
        line.append(p)
        n += len(p) + 1
    if line: out.append(indent + " ".join(line))
    if first >= 0 and out: out[0] = out[0][len(indent):]
    return out
