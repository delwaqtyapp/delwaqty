import json
import subprocess
from pathlib import Path
import unittest
from unittest.mock import patch

import publish_cashier as cashier


def flutter_manifest():
    return {
        'sourceCommit': 'abc',
        'channels': {
            f: {'version': 8, 'versionName': '1.0.0', 'apk': f'delwaqty-{f}-8.apk',
                'notes': 'x', 'sha256': 'a' * 64}
            for f in ('customer', 'admin', 'driver', 'provider')
        },
    }


class CashierPublisherSafetyTest(unittest.TestCase):
    def test_fetch_manifest_fails_closed_on_download_error(self):
        with patch.object(cashier, 'gh', side_effect=subprocess.CalledProcessError(1, 'gh')):
            with self.assertRaises(SystemExit):
                cashier.fetch_manifest('/tmp')

    def test_fetch_manifest_fails_closed_on_bad_json(self):
        import tempfile
        with tempfile.TemporaryDirectory() as temp:
            (Path(temp) / 'versions.json').write_text('not json')
            with patch.object(cashier, 'gh'):
                with self.assertRaises(SystemExit):
                    cashier.fetch_manifest(temp)

    def test_schema_rejects_missing_channels_and_bad_versions(self):
        with self.assertRaises(SystemExit):
            cashier.validate_manifest({'channels': {}})
        bad = flutter_manifest()
        bad['channels']['customer']['version'] = 'eight'
        with self.assertRaises(SystemExit):
            cashier.validate_manifest(bad)
        bad2 = flutter_manifest()
        bad2['channels']['customer']['sha256'] = 'zz'
        with self.assertRaises(SystemExit):
            cashier.validate_manifest(bad2)
        empty = flutter_manifest()
        empty['channels'] = {}
        with self.assertRaises(SystemExit):
            cashier.validate_manifest(empty)

    def test_merge_preserves_flutter_channels_and_top_level_keys(self):
        manifest = flutter_manifest()
        merged = cashier.merge(manifest, 12, {
            'cashier-net8': ('delwaqty-cashier-setup-net8-b12.exe', 'b' * 64),
        })
        for flavor in ('customer', 'admin', 'driver', 'provider'):
            self.assertEqual(merged['channels'][flavor], manifest['channels'][flavor])
        self.assertEqual(merged['sourceCommit'], 'abc')
        self.assertEqual(merged['channels']['cashier-net8']['version'], 12)
        self.assertEqual(merged['channels']['cashier-net8']['sha256'], 'b' * 64)
        # net48 is retired: the publisher never adds that channel back.
        self.assertNotIn('cashier-net48', merged['channels'])
        self.assertNotIn('cashier-net8', manifest['channels'])  # input untouched

    def test_monotonic_refuses_same_or_lower_build(self):
        manifest = flutter_manifest()
        manifest['channels']['cashier-net8'] = {'version': 12}
        cashier.check_monotonic(manifest, 13)
        with self.assertRaises(SystemExit):
            cashier.check_monotonic(manifest, 12)
        with self.assertRaises(SystemExit):
            cashier.check_monotonic(manifest, 5)

    def test_installer_names_pin_runtime_and_build(self):
        import tempfile
        with tempfile.TemporaryDirectory() as temp:
            good = Path(temp) / 'delwaqty-cashier-setup-net8-b12.exe'
            good.write_bytes(b'installer')
            self.assertEqual(cashier.verify_installer(good, 12), good.name)
            wrong_build = Path(temp) / 'delwaqty-cashier-setup-net8-b13.exe'
            wrong_build.write_bytes(b'installer')
            with self.assertRaises(SystemExit):
                cashier.verify_installer(wrong_build, 12)
            rolling = Path(temp) / 'delwaqty-cashier-setup-net8-EXPERIMENTAL.exe'
            rolling.write_bytes(b'installer')
            with self.assertRaises(SystemExit):
                cashier.verify_installer(rolling, 12)

    def test_provenance_binds_artifacts_to_the_run(self):
        import tempfile
        env = {'GITHUB_RUN_ID': '1', 'BUILD_SHA': 'a' * 40}
        with tempfile.TemporaryDirectory() as temp:
            path = Path(temp) / 'build-provenance.json'
            path.write_text(json.dumps(
                {'run_id': '1', 'run_number': 12, 'sha': 'a' * 40}))
            with patch.dict(cashier.os.environ, env):
                self.assertEqual(cashier.check_provenance(temp, 12), 'a' * 40)
                with self.assertRaises(SystemExit):  # wrong build number
                    cashier.check_provenance(temp, 13)
            with patch.dict(cashier.os.environ, {**env, 'GITHUB_RUN_ID': '2'}):
                with self.assertRaises(SystemExit):  # wrong run id
                    cashier.check_provenance(temp, 12)
            with patch.dict(cashier.os.environ, {'GITHUB_RUN_ID': '1', 'BUILD_SHA': 'b' * 40}):
                with self.assertRaises(SystemExit):  # provenance != build job output
                    cashier.check_provenance(temp, 12)
            with patch.dict(cashier.os.environ, {'GITHUB_RUN_ID': '1'}):
                with self.assertRaises(SystemExit):  # missing BUILD_SHA fails closed
                    cashier.check_provenance(temp, 12)
            path.write_text(json.dumps(
                {'run_id': '1', 'run_number': 12, 'sha': 'notasha'}))
            with patch.dict(cashier.os.environ, env):
                with self.assertRaises(SystemExit):  # unbound commit
                    cashier.check_provenance(temp, 12)
            path.unlink()
            with self.assertRaises(SystemExit):  # missing file fails closed
                cashier.check_provenance(temp, 12)

    def test_workflow_identity_is_code_repo_releases_are_builds_repo(self):
        # GITHUB_WORKFLOW_REF names the repo the workflow runs in. Releases
        # live elsewhere; mixing the two makes every publish refuse.
        self.assertTrue(cashier.WORKFLOW.startswith('delwaqtyapp/delwaqty/'))
        self.assertEqual(cashier.REPO, 'delwaqtyapp/delwaqty-builds')

    def test_publisher_requires_default_branch_and_pinned_master_code(self):
        self.assertTrue(cashier.WORKFLOW.endswith('@refs/heads/master'))
        source = Path(cashier.__file__).read_text(encoding='utf-8')
        self.assertIn("os.environ.get('GITHUB_WORKFLOW_REF') != WORKFLOW", source)
        self.assertIn("os.environ.get('GITHUB_REF') != 'refs/heads/master'", source)

    def test_manifest_sample_is_never_a_release_asset(self):
        workflow = Path('.github/workflows/pos-windows.yml').read_text(encoding='utf-8')
        self.assertNotIn('ota/versions', workflow)
        self.assertNotIn('github.event.inputs.ref', workflow.split('publish-cashier:')[1])

    def test_no_empty_manifest_fallback_and_no_clobbered_installers(self):
        source = Path(cashier.__file__).read_text(encoding='utf-8')
        self.assertNotIn("echo '{\"channels\":{}}'", source)
        self.assertNotIn("or echo", source)
        # Only the manifest upload may clobber; installer assets never.
        self.assertIn("str(merged_path), '--clobber'", source)
        for line in source.splitlines():
            if '--clobber' in line and "'upload'" in line:
                self.assertIn('merged_path', line)

    def test_publishers_share_the_serialization_lock(self):
        pos = Path('.github/workflows/pos-windows.yml').read_text(encoding='utf-8')
        flutter = Path('.github/workflows/publish-development.yml').read_text(encoding='utf-8')
        for workflow in (pos, flutter):
            self.assertIn('delwaqty-development-publisher', workflow)
            self.assertIn('cancel-in-progress: false', workflow)


if __name__ == '__main__':
    unittest.main()


class PublisherWorkflowArgumentContractTest(unittest.TestCase):
    """The workflow's publish invocation must be the argument list main() takes.

    This is the check the merge/verify helper tests could not make: the zip was
    dropped from the publisher while the workflow still passed it, and nothing
    failed until a real publish ran.
    """

    WORKFLOW = Path(__file__).resolve().parent.parent / '.github' / 'workflows' / 'pos-windows.yml'

    def workflow_args(self, build=42):
        import re
        text = self.WORKFLOW.read_text(encoding='utf-8')
        match = re.search(
            r'python3 tool/publish_cashier\.py\s+(.*?)(?:\n\s*\n|\Z)', text, re.S)
        self.assertIsNotNone(match, 'publish_cashier.py invocation not found in the workflow')
        raw = match.group(1).replace('${{ github.run_number }}', str(build))
        return raw.replace('\\\n', ' ').split()

    def test_workflow_passes_exactly_build_and_net8_installer(self):
        args = self.workflow_args()
        self.assertEqual(len(args), 2, f'workflow passes {len(args)} args: {args}')
        self.assertEqual(args[0], '42')
        self.assertIn('delwaqty-cashier-setup-net8-b42.exe', args[1])

    def test_main_accepts_the_workflow_argument_list(self):
        import os
        import tempfile
        args = self.workflow_args()
        with tempfile.TemporaryDirectory() as temp:
            temp = Path(temp)
            installer = temp / args[1]
            installer.parent.mkdir(parents=True)
            installer.write_bytes(b'MZ' + b'0' * 2048)
            (temp / 'build-provenance.json').write_text(json.dumps(
                {'run_id': '1', 'run_number': 42, 'sha': 'a' * 40}))

            def fake_gh(*argv, **kwargs):
                if argv[0] == 'release' and argv[1] == 'view':
                    return json.dumps({'assets': [{'name': args[1]}]})
                if argv[0] == 'release' and argv[1] == 'download':
                    src = installer
                    dest = Path(argv[argv.index('-D') + 1]) / argv[argv.index('-p') + 1]
                    dest.parent.mkdir(parents=True, exist_ok=True)
                    dest.write_bytes(src.read_bytes())
                    return ''
                if argv[0] == 'release' and argv[1] == 'upload':
                    return ''
                raise AssertionError(f'unexpected gh call: {argv}')

            def fake_manifest(root):
                # The round-trip check downloads into a subdirectory of the
                # publisher's temp root, where versions.json was just written.
                for candidate in (Path(root) / 'versions.json',
                                  Path(root).parent / 'versions.json'):
                    if candidate.exists():
                        return json.loads(candidate.read_text())
                return flutter_manifest()

            cwd = os.getcwd()
            env = {'GITHUB_ACTIONS': 'true',
                   'GITHUB_WORKFLOW_REF': cashier.WORKFLOW,
                   'GITHUB_REF': 'refs/heads/master',
                   'BUILD_SHA': 'a' * 40}
            os.chdir(temp)
            try:
                with patch.object(cashier, 'gh', side_effect=fake_gh), \
                        patch.object(cashier, 'fetch_manifest', side_effect=fake_manifest), \
                        patch.object(cashier, 'check_provenance', return_value='a' * 40), \
                        patch.object(cashier.os, 'environ', env), \
                        patch('sys.argv', ['publish_cashier.py'] + args):
                    cashier.main()
            finally:
                os.chdir(cwd)


class PublisherEncodingTest(unittest.TestCase):
    """Every manifest read/write must name utf-8.

    The manifest carries Arabic notes. The publish job runs on windows-latest,
    where a bare write_text() uses the locale encoding (cp1252) and raises
    UnicodeEncodeError - which is exactly what the first run of the argument
    contract test hit.
    """

    SOURCE = Path(cashier.__file__)

    def test_no_implicit_locale_encoding_on_manifest_io(self):
        import re
        text = self.SOURCE.read_text(encoding='utf-8')
        offenders = []
        for match in re.finditer(r'\.(read_text|write_text)\(', text):
            window = text[match.end():match.end() + 200]
            if 'encoding=' not in window:
                offenders.append(match.group(0) + window.splitlines()[0])
        self.assertEqual(offenders, [], f'locale-dependent text IO: {offenders}')

    def test_manifest_round_trips_arabic_notes(self):
        import tempfile
        with tempfile.TemporaryDirectory() as temp:
            path = Path(temp) / 'versions.json'
            path.write_text(json.dumps({'notes': cashier.NOTES}, ensure_ascii=False),
                            encoding='utf-8')
            self.assertEqual(json.loads(path.read_text(encoding='utf-8'))['notes'],
                             cashier.NOTES)
