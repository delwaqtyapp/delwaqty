import json
import tempfile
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

    def test_merge_preserves_flutter_channels_and_stamps_the_cashier_commit(self):
        manifest = flutter_manifest()
        commit = 'c' * 40
        merged = cashier.merge(manifest, 12, {
            'cashier-net8': ('delwaqty-cashier-setup-net8-b12.exe', 'b' * 64),
        }, commit)
        for flavor in ('customer', 'admin', 'driver', 'provider'):
            self.assertEqual(merged['channels'][flavor], manifest['channels'][flavor])
        # The cashier names its own build commit, and no channel inherits one.
        self.assertEqual(merged['channels']['cashier-net8']['sourceCommit'], commit)
        self.assertNotIn('sourceCommit', merged)
        self.assertNotIn('sourceCommit', manifest['channels']['customer'])
        self.assertEqual(merged['channels']['cashier-net8']['version'], 12)
        self.assertEqual(merged['channels']['cashier-net8']['sha256'], 'b' * 64)
        # net48 is retired: the publisher never adds that channel back.
        self.assertNotIn('cashier-net48', merged['channels'])
        self.assertNotIn('cashier-net8', manifest['channels'])  # input untouched

    def test_each_build_gets_its_own_tag_and_notes(self):
        self.assertEqual(cashier.build_tag(178), '1.0.0-b178')
        commit = 'f' * 40
        notes = cashier.cashier_release_notes(commit, 178, {
            'cashier-net8': ('delwaqty-cashier-setup-net8-b178.exe', 'b' * 64)})
        self.assertIn(f'Source commit: {commit}', notes)
        self.assertIn('delwaqty-cashier-setup-net8-b178.exe', notes)
        self.assertIn('b' * 64, notes)
        self.assertIn(cashier.TAG, notes)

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




    def test_a_release_is_asked_for_by_tag_and_404_means_absent(self):
        calls = []

        def fake_gh(*args):
            calls.append(args)
            # The listing, drafts included: /releases/tags answers for published
            # releases only, and a draft left by an interrupted run is the case a
            # retry meets.
            if '/releases?' in args[1]:
                return json.dumps([{'tag_name': '1.0.0-b7', 'body': 'x', 'draft': True},
                                   {'tag_name': '1.0.0-b6', 'body': 'y', 'draft': False}])
            raise subprocess.CalledProcessError(1, 'gh', output='gh: Not Found (HTTP 404)')

        with patch.object(cashier, 'gh', side_effect=fake_gh):
            found = cashier.release_by_tag('1.0.0-b7')
            self.assertEqual(found['tag_name'], '1.0.0-b7')
            self.assertTrue(found['draft'], 'a leftover draft must be found, not read as absent')
            self.assertIsNone(cashier.release_by_tag('1.0.0-b8'))
        self.assertTrue(any('/releases?' in call[1] for call in calls), calls)

    def test_a_draft_release_is_published_before_anything_reports_success(self):
        calls = []
        with patch.object(cashier, 'gh', side_effect=lambda *a: calls.append(a) or ''):
            cashier.published({'draft': True}, '1.0.0-b7')
        self.assertTrue(any('edit' in call and '--draft=false' in call for call in calls), calls)

    def test_a_retry_matches_the_artefact_digests_not_the_notes(self):
        installers = {'cashier-net8': ('delwaqty-cashier-setup-net8-b7.exe', 'a' * 64)}
        marker = cashier.artifact_marker(installers, 7)
        self.assertEqual(cashier.marker_of({'body': marker}),
                         marker.split('artifacts: ', 1)[1].rstrip(' -->'))
        changed = {'cashier-net8': ('delwaqty-cashier-setup-net8-b7.exe', 'b' * 64)}
        self.assertNotEqual(cashier.marker_of({'body': cashier.artifact_marker(changed, 7)}),
                            marker.split('artifacts: ', 1)[1].rstrip(' -->'))

    def test_a_repeat_verifies_the_downloadable_bytes_and_the_public_record(self):
        # "Already published" is a claim about what a client can fetch, so the
        # repeat path proves it instead of reading it off the manifest.
        installers = {'cashier-net8': ('delwaqty-cashier-setup-net8-b7.exe', 'a' * 64)}
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            marker = cashier.artifact_marker(installers, 7)
            record = {'tag_name': '1.0.0-b7', 'draft': False,
                      'body': marker.split('artifacts: ', 1)[1].rstrip(' -->') and marker}

            def fake_gh(*args):
                if args[0] == 'release' and args[1] == 'download':
                    target = Path(args[args.index('-D') + 1])
                    target.mkdir(parents=True, exist_ok=True)
                    (target / installers['cashier-net8'][0]).write_bytes(b'not the bytes')
                    return ''
                return ''

            with patch.object(cashier, 'gh', side_effect=fake_gh), \
                 patch.object(cashier, 'release_by_tag', return_value=record):
                with self.assertRaises(SystemExit) as caught:
                    cashier.verify_published(root, installers, 7)
                self.assertIn('not these bytes', str(caught.exception))

        # A draft build record is not a published one.
        with tempfile.TemporaryDirectory() as tmp2:
            root2 = Path(tmp2)
            with patch.object(cashier, 'gh', side_effect=fake_gh), \
                     patch.object(cashier, 'digest', return_value=installers['cashier-net8'][1]), \
                     patch.object(cashier, 'release_by_tag',
                                  return_value={'tag_name': '1.0.0-b7', 'draft': True, 'body': marker}):
                    with self.assertRaises(SystemExit) as caught:
                        cashier.verify_published(root2, installers, 7)
                    self.assertIn('draft', str(caught.exception))

    def test_the_build_record_is_a_draft_until_the_manifest_carries_it(self):
        # A visible per-build release claims the build shipped. It must not be
        # visible before the manifest that makes that true.
        source = Path(cashier.__file__).read_text()
        create = source.index("gh('release', 'create', per_build")
        draft = source.index("'--draft',", create)
        manifest_write = source.index("str(merged_path), '--clobber'")
        publish = source.index('published(release_by_tag(per_build) or tagged, per_build)')
        self.assertLess(create, draft)
        self.assertLess(draft, manifest_write)
        self.assertLess(manifest_write, publish)

    def test_a_non_forward_build_is_rejected_before_anything_is_published(self):
        # The order of "reject" and "publish" decides whether a rejected build is
        # invisible or downloadable.
        source = Path(cashier.__file__).read_text()
        # The call inside main, not the declaration above it: matching the
        # declaration would pass even if the production call moved after the
        # upload.
        decide = source.index('merged, repeat = plan_publish(manifest, build')
        upload = source.index("gh('release', 'upload', TAG, '-R', REPO, str(paths[key]))")
        tag = source.index("gh('release', 'create', per_build")
        self.assertLess(decide, upload)
        self.assertLess(decide, tag)

    def test_the_build_tag_is_created_before_the_manifest_is_rewritten(self):
        # The forward-only guard refuses a build at or below the published one,
        # so a tag failure after the upload would strand every retry.
        source = Path(cashier.__file__).read_text()
        tag = source.index("gh('release', 'create', per_build")
        upload = source.index("str(merged_path), '--clobber'")
        self.assertLess(tag, upload,
                        'a per-build tag failure after the manifest upload makes the retry impossible')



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
        """main() must read exactly the two arguments the workflow passes.

        Drives main() to the first publish step and stops there: the contract
        is the argument list and how it is interpreted, and asserting it at
        that boundary keeps the test independent of platform behaviour further
        down (this is the check that failed twice on Windows for reasons that
        had nothing to do with the argument shape).
        """
        args = self.workflow_args()
        seen = {}

        class _Stop(Exception):
            pass

        def fake_provenance(directory, build):
            seen['provenance_dir'] = str(directory)
            return 'a' * 40

        def fake_verify(path, build):
            seen['installer'] = (str(path), build)
            raise _Stop

        env = {'GITHUB_ACTIONS': 'true',
               'GITHUB_WORKFLOW_REF': cashier.WORKFLOW,
               'GITHUB_REF': 'refs/heads/master',
               'BUILD_SHA': 'a' * 40}
        with patch.object(cashier, 'check_provenance', side_effect=fake_provenance), \
                patch.object(cashier, 'verify_installer', side_effect=fake_verify), \
                patch.object(cashier.os, 'environ', env), \
                patch('sys.argv', ['publish_cashier.py'] + args):
            with self.assertRaises(_Stop):
                cashier.main()

        # The workflow's two arguments land where the publisher expects them.
        self.assertEqual(seen['installer'][0], args[1])
        self.assertEqual(seen['installer'][1], 42)
        # Provenance is read from the artifact root, not the installer's
        # directory: build-provenance.json downloads to the workspace root.
        self.assertEqual(seen['provenance_dir'], '.')
        self.assertFalse(args[1].startswith('./'), args[1])

    def test_legacy_zip_and_net48_argument_list_is_rejected(self):
        """A stale caller must fail loudly instead of publishing nothing."""
        env = {'GITHUB_ACTIONS': 'true',
               'GITHUB_WORKFLOW_REF': cashier.WORKFLOW,
               'GITHUB_REF': 'refs/heads/master',
               'BUILD_SHA': 'a' * 40}
        legacy = ['42', 'delwaqty-cashier-windows-b42.zip',
                  'installer-output/delwaqty-cashier-setup-net8-b42.exe']
        with patch.object(cashier.os, 'environ', env), \
                patch('sys.argv', ['publish_cashier.py'] + legacy):
            with self.assertRaises(SystemExit):
                cashier.main()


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
