import json
import subprocess
from pathlib import Path
import unittest
from unittest.mock import patch

import publish_development as publisher


class PublisherSafetyTest(unittest.TestCase):
    def manifest(self, build):
        return {'channels': {f: {'version': build} for f in publisher.FLAVORS}}

    def test_requires_increasing_code_above_previous_latest(self):
        for value in (6, 7):
            with self.assertRaises(SystemExit):
                publisher.validate_floor(value, self.manifest(7))
        publisher.validate_floor(8, self.manifest(7))

    def test_one_higher_channel_blocks_downgrade(self):
        manifest = self.manifest(7)
        manifest['channels']['driver']['version'] = 9
        with self.assertRaises(SystemExit):
            publisher.validate_floor(8, manifest)

    def test_missing_channel_cannot_hide_a_floor(self):
        with self.assertRaises(SystemExit):
            publisher.validate_floor(8, {'channels': {}})

    def test_unknown_channels_do_not_block_the_floor_check(self):
        manifest = self.manifest(7)
        manifest['channels']['cashier-net8'] = {'version': 999}
        publisher.validate_floor(8, manifest)  # cashier uses a different counter

    def test_merge_preserves_unknown_channels_and_top_level_keys(self):
        old = self.manifest(7)
        old['channels']['cashier-net8'] = {'version': 42, 'apk': 'x.exe', 'sha256': 'a' * 64}
        old['other'] = {'kept': True}
        merged = publisher.build_manifest(old, 'sha123', {
            f: {'version': 8, 'versionName': '1.0.0', 'apk': f'{f}.apk'}
            for f in publisher.FLAVORS
        })
        self.assertEqual(merged['channels']['cashier-net8']['version'], 42)
        self.assertEqual(merged['other'], {'kept': True})
        self.assertEqual(merged['channels']['customer']['version'], 8)
        # Every channel names its own build commit, and nothing sits above them
        # claiming to speak for all of them.
        for flavor in publisher.FLAVORS:
            self.assertEqual(merged['channels'][flavor]['sourceCommit'], 'sha123')
        self.assertNotIn('sourceCommit', merged)
        self.assertEqual(old['channels']['customer']['version'], 7)  # input untouched

    def test_exact_retry_rebuilds_an_identical_manifest(self):
        old = self.manifest(8)
        for flavor in publisher.FLAVORS:
            old['channels'][flavor]['sourceCommit'] = 'sha123'
        entries = {f: dict(old['channels'][f]) for f in publisher.FLAVORS}
        self.assertEqual(old, publisher.build_manifest(old, 'sha123', entries))

    def test_a_channel_with_no_commit_is_not_given_someone_elses(self):
        old = self.manifest(7)
        old['channels']['cashier-net8'] = {'version': 42, 'apk': 'x.exe'}
        merged = publisher.build_manifest(old, 'sha123', {
            f: {'version': 8, 'apk': f'{f}.apk'} for f in publisher.FLAVORS
        })
        self.assertNotIn('sourceCommit', merged['channels']['cashier-net8'])
        self.assertNotIn('sourceCommit', merged)

    def test_each_build_gets_its_own_tag_and_notes(self):
        self.assertEqual(publisher.build_tag('1.0.0', 26), '1.0.0+26')
        manifest = {'channels': {
            'customer': {'apk': 'delwaqty-customer-26.apk', 'sha256': 'a' * 64,
                         'sourceCommit': 'd' * 40},
            'cashier-net8': {'apk': 'delwaqty-cashier-setup-net8-b178.exe', 'sha256': 'b' * 64,
                             'sourceCommit': 'e' * 40},
        }}
        notes = publisher.build_release_notes('d' * 40, 26, manifest, 'https://example.invalid/rel')
        self.assertIn(f'Source commit: {"d" * 40}', notes)
        self.assertIn('delwaqty-customer-26.apk', notes)
        self.assertIn('d' * 40, notes)
        self.assertIn('e' * 40, notes)  # the cashier's own commit, not the APK one
        self.assertIn('https://example.invalid/rel', notes)

    def test_a_build_tag_never_becomes_latest(self):
        # The development release is the latest on purpose; the per-build release
        # must not be, or anything resolving "latest" would follow a build instead
        # of the channel installed clients read.
        source = Path(publisher.__file__).read_text()
        create = source[source.index("gh('release', 'create', per_build"):]
        create = create[:create.index('releases=True)')]
        self.assertIn("'--prerelease'", create)
        self.assertNotIn("'--latest'", create)

    def test_same_build_only_allowed_for_exact_payload_retry(self):
        publisher.validate_floor(8, self.manifest(8), allow_same=True)
        with self.assertRaises(SystemExit):
            publisher.validate_floor(7, self.manifest(8), allow_same=True)

    @patch.object(publisher.subprocess, 'run')
    def test_apksigner_verifies_bytes_before_fingerprint(self, run):
        run.return_value.stdout = f'Signer #1 certificate SHA-256 digest: {publisher.SIGNER}\n'
        publisher.verify_apk(Path('signed.apk'), '/sdk/apksigner')
        run.assert_called_once_with(
            ['/sdk/apksigner', 'verify', '--verbose', '--print-certs', 'signed.apk'],
            text=True, capture_output=True, check=True,
        )

    @patch.object(publisher.subprocess, 'run')
    def test_malformed_or_tampered_apk_rejected_even_with_certificate(self, run):
        run.side_effect = subprocess.CalledProcessError(
            1, ['apksigner'], output=f'Signer #1 certificate SHA-256 digest: {publisher.SIGNER}',
        )
        with self.assertRaises(subprocess.CalledProcessError):
            publisher.verify_apk(Path('forged.apk'), 'apksigner')

    @patch.object(publisher.subprocess, 'run')
    def test_additional_unapproved_signer_rejected(self, run):
        run.return_value.stdout = (
            f'Signer #1 certificate SHA-256 digest: {publisher.SIGNER}\n'
            f'Signer #2 certificate SHA-256 digest: {"b" * 64}\n'
        )
        with self.assertRaises(SystemExit):
            publisher.verify_apk(Path('multi.apk'), 'apksigner')

    @patch.object(publisher.subprocess, 'run')
    def test_no_verified_signer_rejected(self, run):
        run.return_value.stdout = 'No verified certificate'
        with self.assertRaises(SystemExit):
            publisher.verify_apk(Path('unsigned.apk'), 'apksigner')

    def test_no_asset_deletion_or_apk_clobber_path(self):
        source = Path(publisher.__file__).read_text()
        self.assertNotIn('delete-asset', source)
        self.assertIn("str(manifest_path), '--clobber'", source)
        self.assertNotIn("str(apk), '--clobber'", source)

    def test_release_lookup_pages_past_the_first_hundred(self):
        # One page is not the list, and a build release that is not on page one
        # reads as absent: the publisher then creates a duplicate tag and the
        # channel publish stops.
        first = [{'tag_name': f'1.0.0+{i}', 'body': ''} for i in range(200, 300)]
        calls = []

        def fake_gh(*args, releases=False):
            calls.append(args)
            if 'page=2' in args[1]:
                return json.dumps([{'tag_name': '1.0.0+7', 'body': 'Source commit: ' + 'a' * 40}])
            return json.dumps(first)

        with patch.object(publisher, 'gh', side_effect=fake_gh):
            releases = publisher.all_releases()
        self.assertEqual(len(releases), 101)
        self.assertEqual(len(calls), 2, calls)
        self.assertTrue(all('page=' in call[1] for call in calls))
        self.assertIsNotNone(
            next((r for r in releases if r['tag_name'] == publisher.build_tag('1.0.0', 7)), None))

    def test_no_release_lookup_reads_a_single_page(self):
        # Any releases?per_page=100 without page= is a lookup that can answer
        # "not found" about a release that exists.
        for module in (publisher.__file__, str(Path(publisher.__file__).with_name('publish_cashier.py'))):
            for line in Path(module).read_text().splitlines():
                if 'releases?per_page=100' in line:
                    # 'page=' alone is a substring of 'per_page='; the paging
                    # argument is what makes the read a full list.
                    self.assertIn('&page=', line, f'{module}: {line.strip()}')

    def test_publishers_are_serialized_by_workflow(self):
        workflow = Path('.github/workflows/publish-development.yml').read_text()
        self.assertIn('group: delwaqty-development-publisher', workflow)
        self.assertIn('cancel-in-progress: false', workflow)
        self.assertIn('GITHUB_WORKFLOW_REF', Path(publisher.__file__).read_text())


if __name__ == '__main__':
    unittest.main()
