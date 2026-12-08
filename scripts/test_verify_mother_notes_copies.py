import csv
import tempfile
import unittest
from pathlib import Path

from scripts.verify_mother_notes_copies import verify


class VerifyMotherNotesCopiesTest(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        self.sources = self.root / "sources"
        self.private = self.root / "private"
        self.sources.mkdir()
        self.private.mkdir()
        self.inventory = self.root / "inventory.csv"

    def write_inventory(self, path="uploads/example.pdf", size="7"):
        with self.inventory.open("w", newline="", encoding="utf-8") as stream:
            writer = csv.DictWriter(stream, fieldnames=[
                "module_id", "asset_kind", "source_path", "exact_size_bytes",
            ])
            writer.writeheader()
            writer.writerow({"module_id": 13, "asset_kind": "file",
                             "source_path": path, "exact_size_bytes": size})

    def write_files(self, private_bytes=b"content"):
        source = self.sources / "uploads" / "example.pdf"
        target = self.private / "modules" / "13" / "file" / "example.pdf"
        source.parent.mkdir(parents=True)
        target.parent.mkdir(parents=True)
        source.write_bytes(b"content")
        target.write_bytes(private_bytes)

    def test_matching_bytes_produce_verified_manifest(self):
        self.write_inventory()
        self.write_files()
        result = verify(self.inventory, self.sources, self.private, 1)
        self.assertEqual(result[0]["byte_size"], 7)
        self.assertEqual(result[0]["private_path"],
                         "modules/13/file/example.pdf")
        self.assertEqual(len(result[0]["content_sha256"]), 64)

    def test_different_bytes_and_incomplete_inventory_fail(self):
        self.write_inventory()
        self.write_files(b"changed")
        with self.assertRaisesRegex(ValueError, "copy mismatch"):
            verify(self.inventory, self.sources, self.private, 1)
        (self.private / "modules" / "13" / "file" / "example.pdf").write_bytes(b"content")
        with self.assertRaisesRegex(ValueError, "expected 2 references"):
            verify(self.inventory, self.sources, self.private, 2)

    def test_traversal_is_rejected(self):
        self.write_inventory("../outside.pdf", "")
        with self.assertRaisesRegex(ValueError, "unsafe source path"):
            verify(self.inventory, self.sources, self.private, 1)


if __name__ == "__main__":
    unittest.main()
