#!/usr/bin/env python3
"""Keep README-FIRST-RUN.txt true to the build it ships inside.

The installer copies the whole publish folder onto the merchant's machine, so
this file is the first thing he can read, in the product's own voice. It has
already drifted once: it told him there were no returns while the till had the
returns button, the dialog and the log (returns landed 2026-12-05/07, the text
did not change). A stale sentence here is worse than a missing one, because he
can see the screen it contradicts.

So the file makes two kinds of claim, and each carries a probe:

  PRESENT  - a feature the text says works. The app must still contain that
             feature's own string, and the text must name it. Fails if the app
             lost the feature, and fails if the feature landed and the text
             never mentioned it.
  ABSENT   - a feature the text says is not there yet. Its string must NOT
             appear in the app, or the feature has landed and the text still
             denies it.

The tab list is the third direction: a new tab in MainWindow.xaml fails until
the text names it.

`check()` is pure and takes the texts, so the fail paths are pinned by
test_first_run_readme.py on synthetic input; main() runs the same function
against the real files, and the workflow prints which of the two ran.

This checks words, not behaviour. A label that exists but does nothing passes
here; that is what the test suite and the proof checklist are for.
"""
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
README = ROOT / "pos" / "installer" / "README-FIRST-RUN.txt"
MAIN_WINDOW = ROOT / "pos" / "Delwaqty.Pos.Wpf" / "MainWindow.xaml"
WPF = ROOT / "pos" / "Delwaqty.Pos.Wpf"
WORKFLOW = ROOT / ".github" / "workflows" / "pos-windows.yml"

# (what the text claims works, the string that proves it in the app, the words the
#  text itself uses when they differ from the code's)
PRESENT = [
    ("quick item button", "صنف سريع", "صنف سريع"),
    ("new product button", "صنف جديد", "صنف جديد"),
    ("discount field", "خصم:", "خصم"),
    ("stocktake", "تسجيل الجرد", "تسجيل الجرد"),
    ("price change", "تغيير السعر", "تغيير السعر"),
    ("bulk price raise", "زيادة أسعار", "زيادة أسعار"),
    ("record a customer payment", "تسجيل دفعة", "تسجيل دفعة"),
    ("open a shift", "فتح وردية", "فتح وردية"),
    ("close a shift", "تقفيل الوردية", "تقفيل الوردية"),
    ("open the drawer without a sale", "فتح الدرج بدون بيع", "فتح الدرج بدون بيع"),
    ("cancel a whole invoice", "إلغاء الفاتورة كلها", "إلغاء الفاتورة كلها"),
    ("attach a transfer proof", "إرفاق إثبات تحويل", "إرفاق إثبات تحويل"),
    ("return items from an invoice", "مرتجع أصناف", "مرتجع أصناف"),
    ("returns log", "سجل المرتجعات", "سجل المرتجعات"),
    ("sync now", "مزامنة الآن", "مزامنة الآن"),
    ("check for an app update", "التحقق من تحديث التطبيق", "التحقق من تحديث التطبيق"),
    ("WhatsApp receipt", "واتساب", "واتساب"),
    ("receipt printing", "PrintDialog", "نافذة الطباعة"),
]

# (what the text claims is missing, a string that must stay absent from the app)
ABSENT = [
    ("no reports screen", "تقرير"),
    ("no supplier or purchase entry", "توريد"),
]


def tabs_in(main_window_xaml):
    return re.findall(r'<TabItem\s+Header="([^"]+)"', main_window_xaml)


def check(readme_text, app_text, tabs, workflow_text):
    """Return the list of problems. Empty means the text matches the build."""
    problems = []

    # The build stamps its own commit into the file; without the placeholder the
    # shipped copy carries a hash from whenever someone last edited it.
    if "{{SHA}}" not in readme_text:
        problems.append("the text has no {{SHA}} placeholder, so the build cannot stamp its own commit")

    # The workflow has to ship THIS file. A copy pasted back into the YAML is a
    # second source of truth, which is how the returns sentence survived.
    if "README-FIRST-RUN.txt" not in workflow_text:
        problems.append("the workflow never copies pos/installer/README-FIRST-RUN.txt into the build")
    if "experimental" in workflow_text.lower():
        problems.append("the old inline README text is still in the workflow")

    for claim, in_app, in_readme in PRESENT:
        if in_app not in app_text:
            problems.append(
                "the text says %r works, but %r is nowhere in the app: it names a feature the build does not have"
                % (claim, in_app)
            )
        elif in_readme not in readme_text:
            problems.append(
                "the app has %r (%s) but the text never mentions it: a feature landed without the file he reads"
                % (in_readme, claim)
            )

    for claim, in_app in ABSENT:
        if in_app in app_text:
            problems.append(
                "the text says %r, but %r now appears in the app: the feature landed and the text still denies it"
                % (claim, in_app)
            )

    if not tabs:
        problems.append("no TabItem headers found in MainWindow.xaml: the tab check is blind")
    for tab in tabs:
        if tab not in readme_text:
            problems.append("tab %r exists in the app and is not named in the first-run README" % tab)

    return problems


def main():
    if not README.exists():
        print("MISSING: %s" % README.relative_to(ROOT))
        return 1
    app_text = "\n".join(
        path.read_text(encoding="utf-8")
        for path in sorted(WPF.glob("*.xaml")) + sorted(WPF.glob("*.cs"))
    )
    problems = check(
        README.read_text(encoding="utf-8"),
        app_text,
        tabs_in(MAIN_WINDOW.read_text(encoding="utf-8")),
        WORKFLOW.read_text(encoding="utf-8") if WORKFLOW.exists() else "",
    )
    print(
        "first-run README (run against the real files): %d present claim(s), %d absent claim(s), %d tab(s)"
        % (len(PRESENT), len(ABSENT), len(tabs_in(MAIN_WINDOW.read_text(encoding="utf-8"))))
    )
    for problem in problems:
        print("  FAIL: %s" % problem)
    if problems:
        print("first-run README: %d problem(s)" % len(problems))
        return 1
    print("first-run README: ok")
    return 0


if __name__ == "__main__":
    sys.exit(main())
