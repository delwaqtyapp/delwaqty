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

    def test_a_release_is_asked_for_by_tag_and_404_means_absent(self):
        # Listing releases and paging to find a tag is a lookup that fails on the
        # day the list is long. The API answers "which release has this tag".
        calls = []

        def fake_gh(*args, releases=False):
            calls.append(args)
            # A leftover draft must be found: the development release is created
            # as a draft, and an interrupted run leaves one behind that
            # /releases/tags cannot see.
            if '/releases?' in args[1]:
                return json.dumps([{'tag_name': '1.0.0+7', 'body': 'x', 'draft': True}])
            raise subprocess.CalledProcessError(1, 'gh', output='gh: Not Found (HTTP 404)')

        with patch.object(publisher, 'gh', side_effect=fake_gh):
            found = publisher.release_by_tag('1.0.0+7')
            self.assertEqual(found['tag_name'], '1.0.0+7')
            self.assertTrue(found['draft'], 'a leftover draft must be found, not read as absent')
            self.assertIsNone(publisher.release_by_tag('1.0.0+8'))
        self.assertTrue(all('/releases?' in call[1] for call in calls), calls)

    def test_a_lookup_failure_that_is_not_404_is_not_read_as_absent(self):
        with patch.object(publisher, 'gh',
                          side_effect=subprocess.CalledProcessError(1, 'gh', output='HTTP 500')):
            with self.assertRaises(SystemExit):
                publisher.release_by_tag('1.0.0+7')

    def test_the_marker_ignores_channels_this_build_did_not_produce(self):
        # The manifest preserves the cashier channels from an earlier publish,
        # and a later cashier run changes their digests without touching an APK.
        # Counting them would make a valid retry fail with "names different
        # bytes" over bytes this build never produced.
        manifest = {'channels': {'customer': {'apk': 'a.apk', 'sha256': 'a' * 64},
                                 'cashier-net8': {'sha256': 'c' * 64}}}
        marker = publisher.artifact_marker(manifest, 7)
        self.assertNotIn('cashier-net8', marker)
        changed = {'channels': {'customer': {'apk': 'a.apk', 'sha256': 'a' * 64},
                                'cashier-net8': {'sha256': 'd' * 64}}}
        self.assertEqual(publisher.artifact_marker(changed, 7), marker)

    def test_a_draft_release_is_published_before_anything_reports_success(self):
        calls = []
        with patch.object(publisher, 'gh', side_effect=lambda *a, **k: calls.append(a) or ''):
            publisher.published({'draft': True}, '1.0.0+7')
        self.assertTrue(any('edit' in call and '--draft=false' in call for call in calls), calls)

    def test_a_retry_matches_the_artefact_digests_not_the_notes(self):
        manifest = {'channels': {'customer': {'apk': 'a.apk', 'sha256': 'a' * 64},
                                 'admin': {'apk': 'b.apk', 'sha256': 'b' * 64}}}
        marker = publisher.artifact_marker(manifest, 7)
        self.assertEqual(publisher.marker_of({'body': f'notes\n\n{marker}'}),
                         marker.split('artifacts: ', 1)[1].rstrip(' -->'))
        other = publisher.artifact_marker(
            {'channels': {'customer': {'apk': 'a.apk', 'sha256': 'c' * 64}}}, 7)
        self.assertNotEqual(publisher.marker_of({'body': other}),
                            marker.split('artifacts: ', 1)[1].rstrip(' -->'))
        self.assertIsNone(publisher.marker_of({'body': 'no marker here'}))

    def test_the_built_commit_must_be_on_master_not_master_itself(self):
        # Master moving after a failed publish must not make the retry impossible.
        with patch.object(publisher, 'gh', return_value='ahead'):
            publisher.require_on_master('a' * 40)
        with patch.object(publisher, 'gh', return_value='identical'):
            publisher.require_on_master('a' * 40)
        with patch.object(publisher, 'gh', return_value='diverged'):
            with self.assertRaises(SystemExit):
                publisher.require_on_master('a' * 40)

    def test_publishers_are_serialized_by_workflow(self):
        workflow = Path('.github/workflows/publish-development.yml').read_text()
        self.assertIn('group: delwaqty-development-publisher', workflow)
        self.assertIn('cancel-in-progress: false', workflow)
        self.assertIn('GITHUB_WORKFLOW_REF', Path(publisher.__file__).read_text())


if __name__ == '__main__':
    unittest.main()
