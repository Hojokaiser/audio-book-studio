"""Keeps the parts apart, so that one can be fixed and released without touching the others."""
import ast
import builtins
import os
import unittest

ROOT = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "audiobookstudio")
SHARED = {"flow", "player", "widgets"}      # what views may use from their own folder


def modules():
    for d, _, names in os.walk(ROOT):
        for n in names:
            if n.endswith(".py"):
                path = os.path.join(d, n)
                with open(path, encoding="utf-8") as f:
                    yield os.path.relpath(path, ROOT).replace(os.sep, "/"), ast.parse(f.read())


class Parts(unittest.TestCase):
    def test_core_needs_no_window(self):
        for path, tree in modules():
            for n in ast.walk(tree) if path.startswith("core/") else ():
                name = " ".join([getattr(n, "module", None) or ""] + [a.name for a in n.names]) \
                    if isinstance(n, (ast.Import, ast.ImportFrom)) else ""
                self.assertFalse({"gi", "ui", "app"} & set(name.replace(".", " ").split()), f"{path}: {name}")

    def test_views_do_not_import_each_other(self):
        for path, tree in modules():
            if path.startswith("ui/") and path != "ui/window.py":
                for n in ast.walk(tree):
                    if isinstance(n, ast.ImportFrom) and n.level == 1:
                        self.assertIn(n.module, SHARED, path)

    def test_no_part_is_huge(self):
        for path, tree in modules():
            last = max((getattr(n, "end_lineno", 0) for n in tree.body), default=0)
            self.assertLess(last, 450, path)

    def test_every_name_is_known(self):
        """A name forgotten when code moves from one part to another shows up here."""
        for path, tree in modules():
            known = set(dir(builtins)) | {"__file__"}
            for n in ast.walk(tree):
                if isinstance(n, (ast.Import, ast.ImportFrom)):
                    known |= {(a.asname or a.name).split(".")[0] for a in n.names}
                elif isinstance(n, (ast.FunctionDef, ast.ClassDef)):
                    known.add(n.name)
                elif isinstance(n, ast.arg):
                    known.add(n.arg)
                elif isinstance(n, ast.ExceptHandler) and n.name:
                    known.add(n.name)
                elif isinstance(n, ast.Name) and isinstance(n.ctx, ast.Store):
                    known.add(n.id)
            for n in ast.walk(tree):
                if isinstance(n, ast.Name) and isinstance(n.ctx, ast.Load):
                    self.assertIn(n.id, known, f"{path}:{n.lineno}")

    def test_views_have_different_names(self):
        """All views end up in one window, so two of them must not use the same method name."""
        seen = {}
        for path, tree in modules():
            for c in tree.body if path.startswith("ui/") and path[3:-3] not in SHARED | {"window"} else ():
                for n in c.body if isinstance(c, ast.ClassDef) else ():
                    if isinstance(n, ast.FunctionDef):
                        self.assertNotIn(n.name, seen, f"{path} and {seen.get(n.name)}")
                        seen[n.name] = path


if __name__ == "__main__":
    unittest.main()
