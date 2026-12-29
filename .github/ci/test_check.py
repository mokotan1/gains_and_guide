import unittest
from check import jobs, JOBS


class Changes(unittest.TestCase):
    def test_web_and_cross_project_inputs(self):
        self.assertEqual(jobs(['apps/web/src/app/page.tsx']), {'web'})
        self.assertEqual(jobs(['assets/data/mfds_seed.sqlite.gz']), {'android', 'web'})
        self.assertEqual(jobs(['backend_ai/exercise_name_ko.json']), {'backend', 'web'})
        self.assertEqual(jobs(['lib/core/config/food_api_defaults.dart']), {'android', 'web'})

    def test_contracts_and_docs(self):
        self.assertEqual(jobs(['shared/api-contracts/example.json']), JOBS)
        self.assertEqual(jobs(['.github/workflows/ci.yml']), JOBS)
        self.assertEqual(jobs(['README.md', 'docs/screen.png']), set())
        self.assertEqual(jobs(['infra/records/compose.yaml']), {'android', 'web', 'data'})
        self.assertEqual(jobs(['supabase/functions/products/product.ts']), {'android', 'web', 'data'})
