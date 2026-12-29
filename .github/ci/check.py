"""Select required jobs from the actual checkout and validate public files."""
import os
from pathlib import Path
import re
import subprocess
import sys

JOBS = {'android', 'web', 'backend', 'data', 'admin', 'strength'}
# Also track files read outside apps/web by prepare-assets.mjs.
WEB_INPUTS = ('apps/web/', 'assets/data/', 'assets/images/', 'lib/core/data/exercise_name_ko.dart',
              'lib/core/data/common_exercise_catalog.dart', 'scripts/export_exercise_names.dart',
              'lib/core/config/food_api_defaults.dart', 'lib/features/weekly_report/domain/weekly_metrics_calculator.dart')
SHARED = ('.github/', 'shared/', '.gitattributes', '.gitignore')


def jobs(paths):
    selected = set()
    for path in paths:
        if path.startswith(SHARED):
            return JOBS
        if path.startswith(('apps/api/', 'backend_ai/', 'lib/features/big3_competition/',
                            'test/features/big3_competition/', 'lib/core/network/', 'lib/core/config/app_config.dart',
                            'lib/core/error/', 'lib/core/config/api_origin.dart', 'lib/core/config/records_target.dart',
                            'lib/features/records/', 'test/features/records/', 'lib/features/nutrition/data/',
                            'apps/web/src/lib/records-',
                            'apps/web/src/lib/food-catalog', 'apps/web/e2e/', 'apps/web/scripts/build-target.ts',
                            'apps/web/scripts/prepare-assets.mjs', 'apps/web/next.config.ts', 'apps/web/playwright.config.ts',
                            'apps/web/pnpm-lock.yaml', 'apps/web/package.json', 'infra/records/', 'infra/worker/',
                            'supabase/functions/', 'supabase/migrations/', 'pubspec.')):
            selected.add('strength')
        if path.startswith(('apps/admin/', 'apps/web/.node-version', 'infra/records/')):
            selected.add('admin')
        if path.startswith(WEB_INPUTS):
            selected.add('web')
        if path.startswith(('android/', 'assets/', 'lib/', 'test/', 'pubspec.',
                            'analysis_options.yaml', 'outputs/android-product-prototype.html')):
            selected.add('android')
        if path.startswith(('backend_ai/', 'render.yaml')):
            selected.add('backend')
        if path.startswith(('infra/', 'supabase/', 'scripts/', 'assets/data/')):
            selected.add('data')
        if path.startswith(('infra/records/', 'lib/features/records/', 'lib/features/nutrition/domain/',
                            'lib/core/database/record_metrics.dart', 'supabase/functions/')):
            selected.add('web')
        if path in ('apps/web/scripts/exercise_name_ko.json', 'scripts/export_exercise_names.dart'):
            selected.add('android')
        if path.startswith(('scripts/build_mfds', 'scripts/mfds_snapshot.py')):
            selected.update(('web', 'android'))
        if path.startswith(('infra/records/', 'supabase/functions/')):
            selected.add('android')
    return selected


def git(*args):
    return subprocess.check_output(['git', *args]).decode().rstrip('\0').split('\0')


def validate():
    tracked = set(git('ls-files', '-z'))
    for path in tracked:
        p = Path(path)
        if p.name in ('.env.example', '.env.sample'):
            continue
        if (path.startswith(('private_backups/', 'gains_and_guide/', 'build/', 'output/'))
                or re.fullmatch(r'\.env(?:\..*)?|local\.properties|key\.properties', p.name)
                or re.search(r'\.(db|sqlite3?)(-.*)?$|\.(jks|keystore|pem|key|pfx|dump|bak|apk|aab)$', path, re.I)):
            sys.exit('Private or generated file in Git: ' + path)
    readme = Path('README.md').read_text(encoding='utf8')
    pubspec = Path('pubspec.yaml').read_text(encoding='utf8')
    version = re.search(r'^version: (\S+)', pubspec, re.M)[1]
    if f'[{version}](pubspec.yaml)' not in readme:
        sys.exit('Update the Android version in README.md')
    headings = {s.lower().replace(' ', '-') for s in re.findall(r'^## (.+)$', readme, re.M)}
    for href in re.findall(r'(?:\]\(|<img src=")([^")]+)', readme):
        if href.startswith(('https://', 'http://')):
            continue
        if href.startswith('#'):
            if href[1:] not in headings:
                sys.exit('Missing README anchor: ' + href)
        elif href not in tracked and not any(f.startswith(href.rstrip('/') + '/') for f in tracked):
            sys.exit('Missing README link: ' + href)
    for path in re.findall(r'^    - ((?:assets|outputs)/\S+)', pubspec, re.M):
        if path not in tracked:
            sys.exit('Missing Flutter asset: ' + path)


if __name__ == '__main__':
    validate()
    base = os.environ.get('BASE_SHA', '')
    if not re.fullmatch('[a-f0-9]{40}', base) or base == '0' * 40 or subprocess.call(
            ['git', 'cat-file', '-e', base + '^{commit}']):
        required = JOBS
    else:
        required = jobs(git('diff', '--no-renames', '--name-only', '-z', base, 'HEAD'))
    print('Required jobs:', sorted(required))
    if 'GITHUB_OUTPUT' in os.environ:
        with open(os.environ['GITHUB_OUTPUT'], 'a') as output:
            for name in sorted(JOBS):
                print(name + '=' + str(name in required).lower(), file=output)
