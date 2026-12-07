#!/usr/bin/env python3
"""l10n order guard: the generated getters must be in the template ARB's order.

gen-l10n emits one getter per message, in the order the template ARB file lists
them. `flutter pub get` runs gen-l10n, so a committed generated file in any
other order is not merely untidy: the next pub get rewrites it, every developer
who runs one gets a dirty tree, and the diff they see is not theirs.

The failure is invisible where it happens. A rebase that resolves
lib/l10n/*.dart by taking both sides leaves a file that compiles, that the
format step reports no change on, and whose keys are not where gen-l10n puts
them. git reports no conflict and no guard reads the order. It was found on the
1013 rebase, where the l10n files merged without a conflict and the inserted
keys were not in ARB order.

This needs no Flutter and no Dart toolchain: it reads the template ARB's key
order with json, and the declaration order of the generated files with a line
scanner.

WHY THE TEMPLATE AND NOT THE THREE FILES AGAINST EACH OTHER. Three generated
files that agree on the wrong order would pass a comparison between them, and
that is the shape the two branches carry today: feat/961 and fix/977 have all
three files agreeing with each other and disagreeing with the ARB at one
position, which is a stale generated file after an ARB edit, not a merge. The
ARB is what gen-l10n reads and what a person edits, so its order is the only
authority; the generated files are the thing being checked.

Both directions refuse the empty set, because a scanner that stops matching
would otherwise report perfect order over nothing. That is not hypothetical.
The sibling check written an hour before this one, for the rollback a migration's
header claims, was first run without this rule: its pattern was missing
re.MULTILINE, it found zero claims in a tree that has two, and it printed
"0 state their rollback, 0 name a file that is missing" and exited 0 - a green
over a parser that matched nothing, which is exactly what it was written to
catch. The rule turned that first run into a failure. A check whose only evidence
is the absence of complaints is a check that cannot fail, so keep this one.

What it reports, every run, so the numbers can be seen to hold:
  * how many messages the template ARB lists,
  * how many getters each generated file declares,
  * the first place a file is out of order, is missing a message, carries one
    the template does not have, or does not exist at all.
"""

import argparse
import collections
import json
import re
import sys
import tempfile
from pathlib import Path

# A generated getter is `String get name =>`, `String get name;` or a method
# with parameters, `String name(...) {`. gen-l10n's plural and select bodies
# also declare `String _temp0 = intl.Intl.pluralLogic(...)`, which is an
# assignment rather than a declaration, so the `=>|;|(` alternative excludes it
# and the leading underscore is excluded again in case it ever is not.
DECLARATION = re.compile(
    r"^[ \t]*String[ \t]+(?:get[ \t]+)?([A-Za-z_][A-Za-z0-9_]*)[ \t]*(?:=>|;|\(|$)"
)


class Pairs(list):
    """A JSON object as its (key, value) pairs, so a repeated key is visible."""


def l10n_config(root):
    """arb-dir, template-arb-file, output-dir and output-localization-file."""
    values = {}
    config = root / "l10n.yaml"
    if config.is_file():
        for line in config.read_text(encoding="utf-8").splitlines():
            if line.lstrip().startswith("#") or ":" not in line:
                continue
            key, value = line.split(":", 1)
            values[key.strip()] = value.strip()
    arb_dir = values.get("arb-dir", "lib/l10n")
    return (
        arb_dir,
        values.get("template-arb-file", "app_en.arb"),
        values.get("output-dir", arb_dir),
        values.get("output-localization-file", "app_localizations.dart"),
    )


def template_messages(path):
    """The template's message keys in file order, and any key listed twice.

    json keeps the last of a repeated key and says nothing, so a key written
    twice would silently lose its first text and the generated file would agree
    with the file rather than with the author.
    """
    with open(path, encoding="utf-8") as handle:
        pairs = json.load(handle, object_pairs_hook=Pairs)
    keys = [key for key, _ in pairs if not key.startswith("@")]
    counted = collections.Counter(key for key, _ in pairs)
    return keys, sorted(key for key, times in counted.items() if times > 1)


def declarations(path):
    """(name, line) for every declaration in a generated Dart file, in order."""
    found = []
    for number, line in enumerate(path.read_text(encoding="utf-8").splitlines(), 1):
        match = DECLARATION.match(line)
        if not match or match.group(1).startswith("_"):
            continue
        found.append((match.group(1), number))
    return found


def compare(path, messages, problems):
    """How many getters a generated file declares, and what is wrong with them."""
    found = declarations(path)
    names = [name for name, _ in found]
    if not names:
        problems.append(
            f"{path}: declares no getters, so its order was not checked. A generated "
            "file that declares nothing is either not generated or not what this "
            "check parses, and either way a green here would mean nothing"
        )
        return 0
    wanted = set(messages)
    extra = [name for name in names if name not in wanted]
    missing = [key for key in messages if key not in set(names)]
    for key in missing:
        problems.append(
            f"{path}: the template lists '{key}' and this file declares no getter for "
            "it. A message in the ARB with no getter is a string the app cannot show"
        )
    for name in extra:
        line = next(number for name_, number in found if name_ == name)
        problems.append(
            f"{path}:{line}: declares '{name}', which the template does not list. "
            "gen-l10n would delete it on the next pub get"
        )
    if not extra and not missing:
        for position, (expected, actual) in enumerate(zip(messages, names)):
            if expected != actual:
                problems.append(
                    f"{path}:{found[position][1]}: out of order at position {position}: "
                    f"the template lists '{expected}' there and this file declares "
                    f"'{actual}'. flutter pub get rewrites this file into the "
                    "template's order, so the committed file is not the one gen-l10n "
                    "produces"
                )
                break
    return len(names)


def check_tree(root, out):
    """The refusals for one tree, with the counts printed as they are counted."""
    arb_dir, template, out_dir, out_file = l10n_config(root)
    template_path = root / arb_dir / template
    problems = []
    if not template_path.is_file():
        problems.append(f"{template_path}: the template ARB named by l10n.yaml is not there")
        return problems
    messages, duplicated = template_messages(template_path)
    for key in duplicated:
        problems.append(
            f"{template_path}: '{key}' is listed more than once, so json kept only its "
            "last text and the key order of this file is not the order gen-l10n reads"
        )
    if duplicated:
        return problems
    if not messages:
        problems.append(
            f"{template_path}: lists no messages, so this check proved nothing. An ARB "
            "that parses to nothing is a template this check cannot read, not a tree "
            "with nothing to check"
        )
        return problems

    stem = out_file[: -len(".dart")]
    expected = []
    for arb in sorted((root / arb_dir).glob("*.arb")):
        parts = arb.stem.split("_", 1)
        if len(parts) == 2:
            expected.append(f"{stem}_{parts[1]}.dart")
    for name in [out_file] + expected:
        path = root / out_dir / name
        if not path.is_file():
            problems.append(
                f"{path}: l10n.yaml and the ARB files call for this file and it is not "
                "there. A locale whose generated file was never committed cannot be "
                "checked for order and is rebuilt on the next pub get"
            )

    counts = []
    for name in [out_file] + expected:
        path = root / out_dir / name
        if path.is_file():
            counts.append(f"{compare(path, messages, problems)} getters in {name}")

    summary = f"{len(messages)} messages in {template}; " + ", ".join(counts)
    if not problems:
        summary += "; every generated file in the template's order"
    print(summary, file=out)
    return problems


def self_test():
    """Cases that make the check fail, because a passing case proves little."""
    ordered = {"@@locale": "en", "first": "a", "greeting": "b", "last": "c"}
    abstract = (
        "abstract class AppLocalizations {\n"
        "  String get first;\n"
        "  String greeting(String name);\n"
        "  String get last;\n"
        "}\n"
    )
    concrete = (
        "class AppLocalizationsEn extends AppLocalizations {\n"
        "  @override\n"
        "  String get first => 'a';\n"
        "  @override\n"
        "  String greeting(String name) {\n"
        "    return 'hi $name';\n"
        "  }\n"
        "  @override\n"
        "  String get last => 'c';\n"
        "}\n"
    )
    swapped = (
        "class AppLocalizationsEn extends AppLocalizations {\n"
        "  @override\n"
        "  String get last => 'c';\n"
        "  @override\n"
        "  String greeting(String name) {\n"
        "    return 'hi $name';\n"
        "  }\n"
        "  @override\n"
        "  String get first => 'a';\n"
        "}\n"
    )
    with_temporary = (
        "class AppLocalizationsEn extends AppLocalizations {\n"
        "  @override\n"
        "  String get first => 'a';\n"
        "  @override\n"
        "  String greeting(String name) {\n"
        "    String _temp0 = intl.Intl.selectLogic(name, {});\n"
        "    return _temp0;\n"
        "  }\n"
        "  @override\n"
        "  String get last => 'c';\n"
        "}\n"
    )
    with_extra = (
        "class AppLocalizationsEn extends AppLocalizations {\n"
        "  @override\n"
        "  String get first => 'a';\n"
        "  @override\n"
        "  String greeting(String name) {\n"
        "    return 'hi $name';\n"
        "  }\n"
        "  @override\n"
        "  String get last => 'c';\n"
        "  @override\n"
        "  String get extra => 'x';\n"
        "}\n"
    )
    missing_last = concrete.replace("  String get last => 'c';\n", "")
    arabic = '{"@@locale": "ar", "first": "a", "greeting": "b", "last": "c"}'

    def build(template, files):
        root = Path(tempfile.mkdtemp())
        (root / "l10n.yaml").write_text(
            "arb-dir: lib/l10n\ntemplate-arb-file: app_en.arb\n"
            "output-localization-file: app_localizations.dart\noutput-dir: lib/l10n\n"
        )
        target = root / "lib" / "l10n"
        target.mkdir(parents=True)
        (target / "app_en.arb").write_text(
            template if isinstance(template, str)
            else json.dumps(template, indent=2, ensure_ascii=False)
        )
        for name, text in files.items():
            (target / name).write_text(text)
        return root

    cases = [
        ("a generated file in the template's order is fine", ordered,
         {"app_localizations.dart": abstract, "app_localizations_en.dart": concrete}, 0),
        ("a file out of order is refused", ordered,
         {"app_localizations.dart": abstract, "app_localizations_en.dart": swapped}, 1),
        ("a message with no getter is refused", ordered,
         {"app_localizations.dart": abstract, "app_localizations_en.dart": missing_last}, 1),
        ("a getter the template does not list is refused", ordered,
         {"app_localizations.dart": abstract, "app_localizations_en.dart": with_extra}, 1),
        ("a plural temporary inside a method body is not a getter", ordered,
         {"app_localizations.dart": abstract, "app_localizations_en.dart": with_temporary}, 0),
        ("an ARB with no messages is refused: the check proved nothing",
         {"@@locale": "en"}, {"app_localizations.dart": abstract}, 1),
        ("a generated file with no getters is refused", ordered,
         {"app_localizations.dart": "class AppLocalizations {}\n",
          "app_localizations_en.dart": "class AppLocalizationsEn {}\n"}, 2),
        ("a key listed twice in the ARB is refused",
         '{"@@locale": "en", "first": "a", "first": "b", "last": "c"}',
         {"app_localizations.dart": abstract, "app_localizations_en.dart": concrete}, 1),
        ("a generated file the ARB files call for and that is not there is refused",
         ordered, {"app_localizations.dart": abstract, "app_localizations_en.dart": concrete,
                   "app_ar.arb": arabic}, 1),
        ("a template that is not there is refused",
         None, {"app_localizations.dart": abstract}, 1),
    ]
    failures = 0
    for label, template, files, expected in cases:
        root = build(template if template is not None else {"@@locale": "en", "x": "y"}, files)
        if template is None:
            (root / "lib" / "l10n" / "app_en.arb").unlink()
        problems = check_tree(root, out=open("/dev/null", "w"))
        if len(problems) == expected:
            print(f"self-test ok: {label} (expected {expected}, got {len(problems)})")
        else:
            failures += 1
            print(f"self-test FAIL: {label} (expected {expected}, got {len(problems)})")
            for problem in problems:
                print(f"    {problem}")
    if failures:
        print(f"self-test: {failures} of {len(cases)} cases wrong")
        return 1
    print(f"self-test: {len(cases)} cases ok")
    return 0


def main():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--root", default=".", help="repository root (default: .)")
    parser.add_argument("--self-test", action="store_true")
    arguments = parser.parse_args()
    if arguments.self_test:
        return self_test()
    problems = check_tree(Path(arguments.root), out=sys.stdout)
    for problem in problems:
        print(f"::error::{problem}")
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main())
