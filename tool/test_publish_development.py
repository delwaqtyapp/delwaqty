import json
import os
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
        self.assertEqual(merged['sourceCommit'], 'sha123')
        self.assertEqual(old['channels']['customer']['version'], 7)  # input untouched

    def test_exact_retry_rebuilds_an_identical_manifest(self):
        old = self.manifest(8)
        old['sourceCommit'] = 'sha123'
        entries = {f: dict(old['channels'][f]) for f in publisher.FLAVORS}
        self.assertEqual(old, publisher.build_manifest(old, 'sha123', entries))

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

    # The publisher reads two runs now. These prove the pair is required, and that
    # neither half can stand in for the other.
    def build_run(self, **over):
        run = {
            'workflowName': 'Build APK', 'status': 'completed', 'conclusion': 'success',
            'headSha': 'a' * 40,
            'jobs': ([{'name': f'Build APK ({f})', 'conclusion': 'success'}
                      for f in publisher.FLAVORS]
                     + [{'name': 'Report the nightly', 'conclusion': 'skipped'}]),
        }
        run.update(over)
        return run

    def ci_run(self, **over):
        run = {
            'workflowName': 'CI/CD', 'status': 'completed', 'conclusion': 'success',
            'headSha': 'a' * 40, 'event': 'push', 'headBranch': 'master',
            'jobs': [{'name': 'Analyze & Format', 'conclusion': 'success'},
                     {'name': 'Test', 'conclusion': 'success'},
                     {'name': 'pgTAP RLS negative tests', 'conclusion': 'success'}],
        }
        run.update(over)
        return run

    def test_a_green_build_on_a_tested_commit_is_accepted(self):
        publisher.validate_build_run(self.build_run(), self.ci_run())

    def test_the_build_run_must_be_the_build_workflow(self):
        with self.assertRaises(SystemExit):
            publisher.validate_build_run(self.build_run(workflowName='CI/CD'), self.ci_run())

    def test_a_missing_flavor_is_not_a_build(self):
        run = self.build_run()
        run['jobs'] = [j for j in run['jobs'] if j['name'] != 'Build APK (driver)']
        with self.assertRaises(SystemExit):
            publisher.validate_build_run(run, self.ci_run())

    def test_a_failed_flavor_is_not_a_build(self):
        run = self.build_run()
        run['jobs'][1]['conclusion'] = 'failure'
        with self.assertRaises(SystemExit):
            publisher.validate_build_run(run, self.ci_run())

    def test_a_skipped_flavor_cannot_stand_in_for_a_build(self):
        run = self.build_run()
        run['jobs'][1]['conclusion'] = 'skipped'
        with self.assertRaises(SystemExit):
            publisher.validate_build_run(run, self.ci_run())

    def test_no_ci_run_means_the_commit_was_never_gated(self):
        with self.assertRaises(SystemExit):
            publisher.validate_build_run(self.build_run(), None)

    def test_a_ci_run_of_another_commit_does_not_cover_this_build(self):
        with self.assertRaises(SystemExit):
            publisher.validate_build_run(self.build_run(), self.ci_run(headSha='b' * 40))

    def test_a_ci_run_that_did_not_pass_is_not_a_gate(self):
        with self.assertRaises(SystemExit):
            publisher.validate_build_run(self.build_run(), self.ci_run(conclusion='failure'))

    def test_a_ci_run_that_skipped_test_is_not_a_gate(self):
        run = self.ci_run()
        run['jobs'][1]['conclusion'] = 'skipped'
        with self.assertRaises(SystemExit):
            publisher.validate_build_run(self.build_run(), run)

    def test_a_ci_run_without_the_gate_jobs_is_not_a_gate(self):
        with self.assertRaises(SystemExit):
            publisher.validate_build_run(self.build_run(), self.ci_run(jobs=[]))

    def test_a_pull_request_run_is_not_evidence_about_a_commit(self):
        # A pull_request run checks out a synthetic merge of head and base and
        # still reports the head's sha, so its green is evidence about code that is
        # not on master.
        with self.assertRaises(SystemExit):
            publisher.validate_build_run(self.build_run(), self.ci_run(event='pull_request'))

    def test_a_ci_run_on_another_branch_is_not_evidence(self):
        with self.assertRaises(SystemExit):
            publisher.validate_build_run(self.build_run(), self.ci_run(headBranch='release/1.2'))

    def test_a_skipped_job_in_the_ci_run_is_not_a_passed_one(self):
        run = self.ci_run()
        run['jobs'][2]['conclusion'] = 'skipped'
        with self.assertRaises(SystemExit):
            publisher.validate_build_run(self.build_run(), run)

    def test_a_master_dispatch_is_evidence(self):
        publisher.validate_build_run(self.build_run(), self.ci_run(event='workflow_dispatch'))

    def test_the_events_that_count_are_exactly_push_and_dispatch(self):
        self.assertEqual(set(publisher.CI_EVIDENCE_EVENTS), {'push', 'workflow_dispatch'})
        for event in ('pull_request', 'pull_request_target', 'schedule', 'workflow_run'):
            self.assertNotIn(event, publisher.CI_EVIDENCE_EVENTS)

    def test_a_failed_report_job_does_not_withhold_a_good_build(self):
        # The artifact is the product and the report is the notice: four signed APKs
        # that compiled are publishable even when the issue could not be written.
        run = self.build_run()
        run['jobs'][4]['conclusion'] = 'failure'
        publisher.validate_build_run(run, self.ci_run())

    @patch.object(publisher, 'gh')
    def test_a_pending_newest_run_is_pending_not_an_older_failure(self, gh):
        # This also proves ci_run_for runs at all: the first version died on the
        # `time` call because the module was never imported.
        sha = 'a' * 40
        listing = {'workflow_runs': [
            {'id': 11, 'run_number': 1, 'head_sha': sha, 'event': 'push',
             'head_branch': 'master', 'status': 'completed', 'conclusion': 'failure'},
            {'id': 12, 'run_number': 2, 'head_sha': sha, 'event': 'push',
             'head_branch': 'master', 'status': 'in_progress', 'conclusion': None},
        ]}

        def fake(*args, releases=False):
            if args[0] == 'api' and 'workflows/ci.yml/runs' in args[1]:
                return json.dumps(listing)
            if args[0] == 'run' and args[1] == 'view':
                run_id = int(args[2])
                return json.dumps({
                    'workflowName': 'CI/CD', 'headSha': sha, 'headBranch': 'master',
                    'event': 'push', 'status': 'in_progress', 'conclusion': None,
                    'jobs': [],
                } if run_id == 12 else {
                    'workflowName': 'CI/CD', 'headSha': sha, 'headBranch': 'master',
                    'event': 'push', 'status': 'completed', 'conclusion': 'failure',
                    'jobs': [],
                })
            raise AssertionError(f'unexpected gh call: {args}')

        gh.side_effect = fake
        os.environ['PUBLISH_CI_WAIT_SECONDS'] = '0'
        evidence = publisher.ci_run_for(sha)
        self.assertEqual(evidence['runId'], 12)
        self.assertEqual(evidence['status'], 'in_progress')
        with self.assertRaises(SystemExit) as ctx:
            publisher.validate_build_run(self.build_run(), evidence)
        self.assertIn('not finished', str(ctx.exception))

    @patch.object(publisher, 'gh')
    def test_a_newer_failure_supersedes_an_older_green_at_publish_time(self, gh):
        # The publish path asks for the newest run, not for the run the wait job
        # pinned: between those two moments a rerun can fail, and publishing on
        # the earlier green would be publishing on evidence the server has
        # already superseded.
        sha = 'a' * 40
        listing = {'workflow_runs': [
            {'id': 21, 'run_number': 1, 'head_sha': sha, 'event': 'push',
             'head_branch': 'master', 'status': 'completed', 'conclusion': 'success'},
            {'id': 22, 'run_number': 2, 'head_sha': sha, 'event': 'push',
             'head_branch': 'master', 'status': 'completed', 'conclusion': 'failure'},
        ]}

        def fake(*args, releases=False):
            if args[0] == 'api' and 'workflows/ci.yml/runs' in args[1]:
                return json.dumps(listing)
            if args[0] == 'run' and args[1] == 'view':
                run_id = int(args[2])
                conclusion = 'success' if run_id == 21 else 'failure'
                return json.dumps({
                    'workflowName': 'CI/CD', 'headSha': sha, 'headBranch': 'master',
                    'event': 'push', 'status': 'completed', 'conclusion': conclusion,
                    'jobs': [],
                })
            raise AssertionError(f'unexpected gh call: {args}')

        gh.side_effect = fake
        evidence = publisher.ci_run_for(sha)
        self.assertEqual(evidence['runId'], 22)
        self.assertEqual(evidence['conclusion'], 'failure')
        with self.assertRaises(SystemExit):
            publisher.validate_build_run(self.build_run(), evidence)

    def test_the_publish_path_does_not_use_a_pinned_run_id(self):
        source = Path(publisher.__file__).read_text()
        self.assertNotIn("run_id=os.environ", source)
        self.assertIn("validate_build_run(run, ci_run_for(run['headSha']))", source)

    def test_the_release_lock_is_held_by_the_job_that_writes(self):
        workflow = Path('.github/workflows/publish-development.yml').read_text()
        self.assertNotIn('\nconcurrency:\n', workflow)          # not the whole run
        self.assertIn('\n    concurrency:\n', workflow)         # the publish job
        self.assertIn('needs: ci-wait', workflow)

    def test_publishers_are_serialized_by_workflow(self):
        workflow = Path('.github/workflows/publish-development.yml').read_text()
        self.assertIn('group: delwaqty-development-publisher', workflow)
        self.assertIn('cancel-in-progress: false', workflow)
        self.assertIn('GITHUB_WORKFLOW_REF', Path(publisher.__file__).read_text())


if __name__ == '__main__':
    unittest.main()
