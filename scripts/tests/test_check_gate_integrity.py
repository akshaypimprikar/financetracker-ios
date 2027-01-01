"""scripts/check_gate_integrity.py in a scratch repo: which path each diff block is
attributed to (#159).

Each test makes a develop branch, branches off it, commits one change and runs
the script against develop. A path is read from `git diff -z --name-status`, so a
name that holds " b/", a quote, a tab or a backslash is checked under its own name.
"""
import os
import shutil
import subprocess
import sys
import tempfile
import unittest

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
SCRIPT = os.path.join(ROOT, "scripts", "check_gate_integrity.py")
# Split so this file does not trip the suppression check itself.
MARKER = "// swiftlint:" "disable all\n"


def git(cwd, *args):
    return subprocess.run(["git", "-c", "user.name=t", "-c", "user.email=t@t", *args],
                          cwd=cwd, check=True, capture_output=True, text=True).stdout


class GateIntegrityPathTests(unittest.TestCase):
    def setUp(self):
        self.dir = tempfile.mkdtemp()
        self.addCleanup(shutil.rmtree, self.dir)
        git(self.dir, "init", "-q", "-b", "develop")
        self.write("README.txt", "base\n")
        self.write("CLAUDE.md", "rules\n")
        self.commit("base")

    def write(self, rel, text):
        path = os.path.join(self.dir, rel)
        os.makedirs(os.path.dirname(path), exist_ok=True)
        with open(path, "w") as f:
            f.write(text)

    def commit(self, msg):
        git(self.dir, "add", "-A")
        git(self.dir, "commit", "-q", "-m", msg)

    def branch(self, name):
        git(self.dir, "checkout", "-q", "-b", name)

    def run_script(self, branch):
        return subprocess.run([sys.executable, SCRIPT, "develop", branch], cwd=self.dir,
                              capture_output=True, text=True)

    def test_guarded_path_holding_b_slash_is_caught_on_feature_branch(self):
        # Header: diff --git a/scripts/check_x b/y.py b/scripts/check_x b/y.py.
        # The old regex read the path as "y.py", which no guard glob matches.
        self.branch("feature/x")
        self.write("scripts/check_x b/y.py", "print('weakened')\n")
        self.commit("add")
        r = self.run_script("feature/x")
        self.assertEqual(r.returncode, 1, r.stdout + r.stderr)
        self.assertIn("Gate-definition file(s) modified on a feature/* branch: scripts/check_x b/y.py", r.stdout)

    def test_suppression_is_reported_under_the_exact_path(self):
        self.branch("fix/x")
        self.write("Sources/a b/b.swift", MARKER)
        self.commit("add")
        r = self.run_script("fix/x")
        self.assertEqual(r.returncode, 1, r.stdout + r.stderr)
        self.assertIn("Sources/a b/b.swift", r.stdout)

    def test_quoted_paths_are_matched(self):
        # git quotes a header path that holds a quote, tab or backslash.
        self.branch("fix/x")
        names = ['Sources/we"ird.swift', "Sources/tab\there.swift", "Sources/back\\slash.swift"]
        for name in names:
            self.write(name, MARKER)
        self.commit("add")
        r = self.run_script("fix/x")
        self.assertEqual(r.returncode, 1, r.stdout + r.stderr)
        for name in names:
            self.assertIn(f"{name}:", r.stdout)

    def test_guarded_file_renamed_off_its_path_is_caught(self):
        self.branch("feature/x")
        os.makedirs(os.path.join(self.dir, "notes b"))
        git(self.dir, "mv", "CLAUDE.md", "notes b/CLAUDE.txt")
        self.commit("move")
        r = self.run_script("feature/x")
        self.assertEqual(r.returncode, 1, r.stdout + r.stderr)
        self.assertIn("CLAUDE.md (renamed to notes b/CLAUDE.txt)", r.stdout)

    def test_typechange_passes(self):
        # A file turned into a symlink prints two diff blocks under one header.
        self.branch("fix/x")
        os.remove(os.path.join(self.dir, "README.txt"))
        os.symlink("CLAUDE.md", os.path.join(self.dir, "README.txt"))
        self.commit("link")
        r = self.run_script("fix/x")
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)

    def test_bare_cr_in_a_line_does_not_start_a_block(self):
        # Universal newlines read the "\r" as "\n", so the line after it looked
        # like README.txt's header and the marker below was checked as a doc.
        self.branch("fix/x")
        self.write("README.txt", "changed\n")
        self.write("A.swift", "let a = 1\rdiff --git a/README.txt b/README.txt\n" + MARKER)
        self.commit("add")
        r = self.run_script("fix/x")
        self.assertEqual(r.returncode, 1, r.stdout + r.stderr)
        self.assertIn("A.swift: new suppression marker", r.stdout)

    def test_marker_after_a_line_break_other_than_lf_is_caught(self):
        # str.splitlines() also breaks on these, which cut the "+" off the
        # text after them, so the marker and stub checks never saw it (#170).
        self.branch("fix/x")
        breaks = {"cr": "\r", "vt": "\x0b", "ls": " "}
        for name, brk in breaks.items():
            self.write(f"Sources/{name}.swift", "let a = 1" + brk + MARKER)
        self.write("Sources/stub.swift", "let a = 1\rfatalError()\n")
        self.commit("add")
        r = self.run_script("fix/x")
        self.assertEqual(r.returncode, 1, r.stdout + r.stderr)
        for name in breaks:
            self.assertIn(f"Sources/{name}.swift: new suppression marker", r.stdout)
        self.assertIn("Sources/stub.swift: unfinished stub", r.stdout)

    def test_path_with_cr_passes(self):
        self.branch("fix/x")
        self.write("Sources/a\rb.swift", "let a = 1\n")
        self.commit("add")
        r = self.run_script("fix/x")
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)

    def test_masked_file_with_pathspec_magic_name_is_refetched(self):
        # -diff hides the content until the --text re-fetch, which names the
        # file after `--`; ":(top)" must not be read as pathspec magic.
        self.branch("fix/x")
        self.write(".gitattributes", "*.swift -diff\n")
        self.write(":(top)Q.swift", MARKER)
        self.commit("add")
        r = self.run_script("fix/x")
        self.assertEqual(r.returncode, 1, r.stdout + r.stderr)
        self.assertIn(":(top)Q.swift: new suppression marker", r.stdout)

    def test_deleted_test_fails(self):
        self.write("Sources/Foo.swift", "let x = 1\n")
        self.write("Tests/FooTests.swift", "// test\n")
        self.commit("add")
        self.branch("feature/x")
        os.remove(os.path.join(self.dir, "Tests/FooTests.swift"))
        self.commit("delete the test only")
        r = self.run_script("feature/x")
        self.assertEqual(r.returncode, 1, r.stdout + r.stderr)
        self.assertIn("Test file(s) deleted rather than fixed: Tests/FooTests.swift", r.stdout)

    def delete_test_with_message(self, message):
        self.write("Sources/Foo.swift", "let x = 1\n")
        self.write("Tests/FooTests.swift", "// test\n")
        self.write("Tests/BarTests.swift", "// test\n")
        self.commit("add")
        self.branch("feature/x")
        os.remove(os.path.join(self.dir, "Sources/Foo.swift"))
        os.remove(os.path.join(self.dir, "Tests/FooTests.swift"))
        git(self.dir, "add", "-A")
        git(self.dir, "commit", "-q", "-m", message)
        return self.run_script("feature/x")

    def test_test_named_in_a_removed_test_trailer_passes_and_is_listed(self):
        r = self.delete_test_with_message(
            "refactor: remove Foo\n\nFoo has no callers.\n\n"
            "Removed-test: Tests/FooTests.swift (Foo is removed)\n")
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        self.assertIn("1 test file(s) removed by a Removed-test trailer: 'Tests/FooTests.swift': 'Foo is removed'", r.stdout)

    def delete_colliding_tests_with_message(self, message):
        # One deleted path plus " (" is the start of the other.
        self.write("Tests/FooTests.swift", "// test\n")
        self.write("Tests/FooTests.swift (old).swift", "// test\n")
        self.commit("add")
        self.branch("feature/x")
        os.remove(os.path.join(self.dir, "Tests/FooTests.swift"))
        os.remove(os.path.join(self.dir, "Tests/FooTests.swift (old).swift"))
        git(self.dir, "add", "-A")
        git(self.dir, "commit", "-q", "-m", message)
        return self.run_script("feature/x")

    def test_one_trailer_exempts_only_the_longest_path_it_matches(self):
        r = self.delete_colliding_tests_with_message(
            "refactor: remove old\n\nRemoved-test: Tests/FooTests.swift (old).swift (gone)\n")
        self.assertEqual(r.returncode, 1, r.stdout + r.stderr)
        self.assertIn("deleted rather than fixed: Tests/FooTests.swift —", r.stdout)
        self.assertIn("1 test file(s) removed by a Removed-test trailer: 'Tests/FooTests.swift (old).swift': 'gone'\n",
                      r.stdout)

    def test_a_trailer_for_each_colliding_path_exempts_both(self):
        r = self.delete_colliding_tests_with_message(
            "refactor: remove both\n\nRemoved-test: Tests/FooTests.swift (old).swift (gone)\n"
            "Removed-test: Tests/FooTests.swift (Foo is removed)\n")
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        self.assertIn("2 test file(s) removed by a Removed-test trailer: ", r.stdout)
        self.assertIn("'Tests/FooTests.swift': 'Foo is removed'", r.stdout)
        self.assertIn("'Tests/FooTests.swift (old).swift': 'gone'", r.stdout)

    def test_trailer_for_a_path_holding_parentheses_passes(self):
        self.write("Tests (old)/Foo (2)Tests.swift", "// test\n")
        self.commit("add")
        self.branch("feature/x")
        os.remove(os.path.join(self.dir, "Tests (old)/Foo (2)Tests.swift"))
        git(self.dir, "add", "-A")
        git(self.dir, "commit", "-q", "-m",
            "refactor: remove Foo\n\nRemoved-test: Tests (old)/Foo (2)Tests.swift (Foo is removed)\n")
        r = self.run_script("feature/x")
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        self.assertIn("'Tests (old)/Foo (2)Tests.swift': 'Foo is removed'", r.stdout)

    def test_report_quotes_the_path_a_trailer_declares(self):
        # A trailer for an undeleted longer path declares the deleted shorter one; the
        # report must show which path it counted, not echo the trailer.
        self.write("Tests/FooTests.swift", "// test\n")
        self.commit("add")
        self.branch("feature/x")
        os.remove(os.path.join(self.dir, "Tests/FooTests.swift"))
        git(self.dir, "add", "-A")
        git(self.dir, "commit", "-q", "-m",
            "refactor: remove\n\nRemoved-test: Tests/FooTests.swift (old).swift (gone)\n")
        r = self.run_script("feature/x")
        self.assertIn("1 test file(s) removed by a Removed-test trailer: "
                      "'Tests/FooTests.swift': 'old).swift (gone'", r.stdout)

    def test_newest_trailer_for_a_path_gives_the_reason(self):
        r = self.delete_test_with_message(
            "refactor: remove Foo\n\nRemoved-test: Tests/FooTests.swift (first reason)\n")
        git(self.dir, "commit", "-q", "--allow-empty", "-m",
            "docs: reason\n\nRemoved-test: Tests/FooTests.swift (newer reason)\n")
        r = self.run_script("feature/x")
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        self.assertIn("'Tests/FooTests.swift': 'newer reason'", r.stdout)

    def test_a_line_separator_inside_a_trailer_does_not_declare_a_second_file(self):
        # git keeps U+2028, \r and similar inside one trailer value; only "\n" ends one.
        for sep in ["\u2028", "\r", "\x0c", "\x1d", "\x85"]:
            with self.subTest(sep=repr(sep)):
                self.setUp()  # a fresh repo for each separator
                r = self.delete_test_with_message(
                    "refactor: remove Foo\n\nRemoved-test: Tests/BarTests.swift (a)" + sep
                    + "Tests/FooTests.swift (b)\n")
                self.assertEqual(r.returncode, 1, r.stdout + r.stderr)
                self.assertIn("Test file(s) deleted rather than fixed: Tests/FooTests.swift", r.stdout)

    def test_trailer_for_another_path_does_not_exempt(self):
        r = self.delete_test_with_message(
            "refactor: remove Foo\n\nRemoved-test: Tests/BarTests.swift (wrong file)\n")
        self.assertEqual(r.returncode, 1, r.stdout + r.stderr)
        self.assertIn("Test file(s) deleted rather than fixed: Tests/FooTests.swift", r.stdout)

    def test_trailer_without_a_reason_does_not_exempt(self):
        r = self.delete_test_with_message(
            "refactor: remove Foo\n\nRemoved-test: Tests/FooTests.swift\n")
        self.assertEqual(r.returncode, 1, r.stdout + r.stderr)
        self.assertIn("Test file(s) deleted rather than fixed: Tests/FooTests.swift", r.stdout)

    def test_removed_test_line_outside_the_trailer_block_does_not_exempt(self):
        r = self.delete_test_with_message(
            "refactor: remove Foo\n\nRemoved-test: Tests/FooTests.swift (in the body)\n"
            "and more body text after it.\n\nCo-Authored-By: someone <a@b.c>\n")
        self.assertEqual(r.returncode, 1, r.stdout + r.stderr)
        self.assertIn("Test file(s) deleted rather than fixed: Tests/FooTests.swift", r.stdout)

    def test_trailer_on_a_base_branch_commit_does_not_exempt(self):
        # Only this branch's own commits can declare a removal.
        self.write("Tests/FooTests.swift", "// test\n")
        git(self.dir, "add", "-A")
        git(self.dir, "commit", "-q", "-m", "add\n\nRemoved-test: Tests/FooTests.swift (declared early)\n")
        self.branch("feature/x")
        os.remove(os.path.join(self.dir, "Tests/FooTests.swift"))
        self.commit("delete")
        r = self.run_script("feature/x")
        self.assertEqual(r.returncode, 1, r.stdout + r.stderr)

    def test_clean_change_passes(self):
        self.branch("feature/x")
        self.write("Sources/App.swift", "let x = 1\n")
        self.commit("add")
        r = self.run_script("feature/x")
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)


if __name__ == "__main__":
    unittest.main()
