import unittest

from dots import docs
from dots.validate import load_repo
from tests.helpers import REPO_ROOT, Sandbox


class TestDocs(unittest.TestCase):
    def setUp(self) -> None:
        self.sb = Sandbox(self)

    def test_generate_then_check_is_clean(self) -> None:
        self.assertEqual(self.sb.run("docs").code, 0)
        self.assertEqual(self.sb.run("docs", "--check").code, 0)
        text = (self.sb.repo / "docs/PACKS.md").read_text()
        self.assertIn("### qsfull", text)
        self.assertIn("| other-server | no | not packaged for other-server (managers aur; pack has pacman) |", text)

    def test_stale_docs_fail_the_check(self) -> None:
        self.sb.run("docs")
        p = self.sb.repo / "packs/alpha/pack.toml"
        p.write_text(p.read_text().replace("Directory link", "A directory link"))
        res = self.sb.run("docs", "--check")
        self.assertEqual(res.code, 1)
        self.assertIn("stale", res.err)

    def test_missing_readme_heading(self) -> None:
        self.sb.run("docs")
        p = self.sb.repo / "packs/alpha/README.md"
        p.write_text(p.read_text().replace("## Manual steps", "## Steps"))
        res = self.sb.run("docs", "--check")
        self.assertEqual(res.code, 1)
        self.assertIn("missing heading '## Manual steps'", res.err)

    def test_missing_anchor(self) -> None:
        self.sb.run("docs")
        p = self.sb.repo / "packs/qsfull/README.md"
        p.write_text(p.read_text().replace("## Troubleshooting", "## Trouble"))
        problems = docs.check(load_repo(self.sb.repo))
        self.assertTrue(any("anchor #troubleshooting not found" in x for x in problems), problems)

    def test_slugs_follow_github(self) -> None:
        self.assertEqual(docs.slug("What & why"), "what--why")
        self.assertEqual(docs.anchors("# A\n```\n# not\n```\n## System changes\n"), {"a", "system-changes"})

    def test_real_repo_docs_are_current(self) -> None:
        if not (REPO_ROOT / "packs").is_dir():
            self.skipTest("no packs in this checkout")
        self.assertEqual(docs.check(load_repo(REPO_ROOT)), [])


if __name__ == "__main__":
    unittest.main()
