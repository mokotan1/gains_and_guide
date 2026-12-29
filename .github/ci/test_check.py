import unittest
from check import jobs, JOBS


class Changes(unittest.TestCase):
    def test_web_and_cross_project_inputs(self):
        self.assertEqual(jobs(['apps/web/src/app/page.tsx']), {'web'})
        self.assertEqual(jobs(['assets/data/mfds_seed.sqlite.gz']), {'android', 'web', 'data'})
        self.assertEqual(jobs(['lib/features/nutrition/domain/food_entry.dart']), {'android', 'web'})
        self.assertEqual(jobs(['lib/features/weekly_report/domain/weekly_metrics_calculator.dart']), {'android', 'web'})
        self.assertEqual(jobs(['scripts/mfds_snapshot.py']), {'android', 'web', 'data'})
        for path in ['lib/core/data/exercise_name_ko.dart', 'lib/core/data/common_exercise_catalog.dart',
                     'apps/web/scripts/exercise_name_ko.json']:
            self.assertEqual(jobs([path]), {'android', 'web'})
        self.assertEqual(jobs(['scripts/export_exercise_names.dart']), {'android', 'web', 'data'})
        self.assertEqual(jobs(['backend_ai/main.py']), {'backend', 'strength'})
        self.assertEqual(jobs(['apps/api/src/worker.ts']), {'strength'})
        self.assertEqual(jobs(['supabase/migrations/006_strength_competition.sql']), {'strength', 'data'})
        self.assertEqual(jobs(['lib/core/network/api_client.dart']), {'android', 'strength'})
        self.assertEqual(jobs(['test/features/big3_competition/strength_play_test.dart']), {'android', 'strength'})
        self.assertEqual(jobs(['lib/core/config/food_api_defaults.dart']), {'android', 'web'})

    def test_management_and_deployment(self):
        self.assertEqual(jobs(['apps/admin/ui/index.html']), {'admin'})
        self.assertEqual(jobs(['apps/admin/src/worker.ts']), {'admin'})
        self.assertEqual(jobs(['apps/web/.node-version']), {'admin', 'web'})
        self.assertEqual(jobs(['.github/deploy/verify.py']), JOBS)

    def test_contracts_and_docs(self):
        self.assertEqual(jobs(['shared/api-contracts/example.json']), JOBS)
        self.assertEqual(jobs(['.github/workflows/ci.yml']), JOBS)
        self.assertEqual(jobs(['README.md', 'docs/screen.png']), set())
        self.assertEqual(jobs(['infra/records/compose.yaml']), {'android', 'web', 'data', 'admin', 'strength'})
        self.assertEqual(jobs(['supabase/functions/products/product.ts']), {'android', 'web', 'data', 'strength'})
        self.assertEqual(jobs(['apps/web/scripts/build-target.ts']), {'web', 'strength'})
        self.assertEqual(jobs(['lib/core/config/api_origin.dart']), {'android', 'strength'})
        self.assertEqual(jobs(['infra/worker/foods.sql']), {'data', 'strength'})
