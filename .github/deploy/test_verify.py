import tempfile
import unittest
from pathlib import Path

from verify import check_worker, validate


class PreviewTests(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.site = Path(directory.name) / 'assets'
        for file in ('index.html', '_next/static/chunks/app.js', 'generated/exercises.json',
                     'generated/food-api.json', 'generated/foods.gz'):
            path = self.site / file
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text('{}')

    def test_digest_covers_all_files(self):
        before = validate(self.site)
        (self.site / 'index.html').write_text('changed')
        self.assertNotEqual(before, validate(self.site))

    def test_no_server_or_personal_config(self):
        for name, data in [('admin.js', '{}'), ('.env', '{}'), ('db.sqlite', '{}'),
                           ('generated/food-api.json', '{"enabled":true}'),
                           ('index.html', 'https://example.supabase.co'),
                           ('index.html', '/api/dashboard')]:
            with self.subTest(name=name):
                file = self.site / name
                file.write_text(data)
                with self.assertRaises(ValueError):
                    validate(self.site)
                if name in ('index.html', 'generated/food-api.json'):
                    file.write_text('{}')
                else:
                    file.unlink()

    def test_worker_is_static_and_isolated(self):
        root = self.site.parent
        config = root / 'worker.config.json'
        config.write_text('{"name":"gains-guide-web-preview"}')
        self.assertEqual(check_worker(root), validate(self.site))
        (root / 'worker.js').touch()
        with self.assertRaises(ValueError):
            check_worker(root)
        (root / 'worker.js').unlink()
        for data in ['{"name":"prod"}', '{"name":"gains-guide-web-preview","bindings":[]}']:
            config.write_text(data)
            with self.assertRaises(ValueError):
                check_worker(root)

    def test_reject_incomplete_export(self):
        (self.site / 'index.html').unlink()
        with self.assertRaises(ValueError):
            validate(self.site)
