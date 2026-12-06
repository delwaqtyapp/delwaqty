#!/usr/bin/env python3
"""Publish through the serialized Publish development GitHub workflow only.

APKs are cryptographically verified by Android apksigner. Immutable assets from
all development generations remain available for clients with cached manifests.
"""
import argparse
import copy
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import tempfile

REPO = 'delwaqtyapp/delwaqty'
# Release assets live in the PUBLIC builds repo: installed apps and
# cashiers read them anonymously, which a private code repo would break.
# Release reads/writes go there through RELEASES_TOKEN (a token with
# contents:write on the builds repo); code-repo reads keep the workflow
# token.
RELEASE_REPO = 'delwaqtyapp/delwaqty-builds'
SIGNER = 'ad4e2f47be742f3c08bd5e97223b3e7fcc366ad958691995e6dbd52a4a77dc55'
FLAVORS = ('customer', 'admin', 'driver', 'provider')
WORKFLOW = f'{REPO}/.github/workflows/publish-development.yml@refs/heads/master'
# Reviewed one-time reuse of the complete green auth-cutover CI artifacts.
REUSE_SOURCE = 'c54f633eb26c3f8aaea783fa2e12149ed58eb650'
REUSE_HASHES = {
    'customer': '9a333f59edf49d11a3c1c66373904783236c4cf1b5643901bdd66bf40c086226',
    'admin': 'ccc15e8afa53c90e489fe5377af9fde6c5ed87f52b659ace05b207672ff7f565',
    'driver': '603094dbe40b81faf9cbdaa024be319c0e4f7d99c409a3fb8bd27e3db0a5b8f2',
    'provider': 'fe366738e63884ea45119112cd9b3c1b8b5cfb4939356ee71ebf41360eae4255',
}
PUBLISHER_FILES = {'.github/workflows/publish-development.yml', 'tool/publish_development.py'}
# The APKs are made by Build APK, which has no tests in it: four build flavors and a
# nightly-only reporter. The gate a merge passes is still CI/CD, on the same commit.
# So publishing needs two runs, and the second one is the whole reason the first one
# is allowed to publish anything.
BUILD_WORKFLOW = 'Build APK'
BUILD_JOBS = {f'Build APK ({flavor})' for flavor in FLAVORS}
CI_WORKFLOW = 'CI/CD'
CI_JOBS = {'Analyze & Format', 'Test'}


def gh(*args, releases=False):
    env = None
    if releases:
        token = os.environ.get('RELEASES_TOKEN')
        if not token:
            raise SystemExit(
                'RELEASES_TOKEN is required: releases live in the public '
                'builds repo, which the workflow token cannot write')
        env = {**os.environ, 'GH_TOKEN': token}
    return subprocess.check_output(['gh', *args], text=True, env=env).strip()


def apksigner_path():
    pinned = os.environ.get('APKSIGNER')
    if pinned:
        if not Path(pinned).is_file():
            raise SystemExit('Pinned Android apksigner is missing')
        return pinned
    direct = shutil.which('apksigner')
    if direct:
        return direct
    for variable in ('ANDROID_HOME', 'ANDROID_SDK_ROOT'):
        home = os.environ.get(variable)
        if not home:
            continue
        paths = list((Path(home) / 'build-tools').glob('*/apksigner'))
        if paths:
            return str(sorted(paths, key=lambda p: tuple(
                int(n) for n in re.findall(r'\d+', p.parent.name)))[-1])
    raise SystemExit('Android apksigner is required; no certificate-only fallback')


def verify_apk(path, executable):
    # A certificate extracted from an APK is NOT evidence of a valid signature.
    # apksigner validates the actual APK bytes and returns nonzero on tampering.
    result = subprocess.run(
        [executable, 'verify', '--verbose', '--print-certs', str(path)],
        text=True, capture_output=True, check=True,
    )
    signers = re.findall(
        r'^Signer #\d+ certificate SHA-256 digest:\s*([0-9a-fA-F]{64})\s*$',
        result.stdout, re.M,
    )
    if not signers or {s.lower() for s in signers} != {SIGNER}:
        raise SystemExit(f'APK signer validation failed with {executable}:\n{result.stdout}\n{result.stderr}')


def digest(path):
    value = hashlib.sha256()
    with path.open('rb') as stream:
        for chunk in iter(lambda: stream.read(1024 * 1024), b''):
            value.update(chunk)
    return value.hexdigest()


def validate_floor(build, manifest, allow_same=False):
    channels = manifest.get('channels', {})
    if not set(FLAVORS).issubset(set(channels)):
        raise SystemExit('Prior manifest must contain all four build floors')
    # Floors apply to the Flutter build counter; other channels (the cashier)
    # use a different counter and are preserved, not compared.
    for flavor in FLAVORS:
        floor = channels[flavor].get('version')
        if (not isinstance(floor, int) or isinstance(floor, bool)
                or build < floor or (build == floor and not allow_same)):
            raise SystemExit('Build code must exceed every prior latest build')


def build_manifest(old, source_commit, flavor_entries):
    """Merge new Flutter entries into the prior manifest.

    Unknown channels (cashier-net8/cashier-net48, written by the cashier
    publisher under the same concurrency lock) and other top-level keys are
    preserved verbatim; only the four Flutter channels are replaced.
    """
    manifest = copy.deepcopy(old) if old else {}
    channels = manifest.setdefault('channels', {})
    if not isinstance(channels, dict):
        raise SystemExit('Prior manifest has a non-object channels field')
    manifest['sourceCommit'] = source_commit
    for flavor, entry in flavor_entries.items():
        channels[flavor] = entry
    return manifest


def release_manifest(release):
    matches = [a for a in release['assets'] if a['name'] == 'versions.json']
    if len(matches) != 1:
        raise SystemExit('Prior published release has no unambiguous manifest')
    return json.loads(gh('api', f'repos/{RELEASE_REPO}/releases/assets/{matches[0]["id"]}',
                         '-H', 'Accept: application/octet-stream', releases=True))


def validate_build_run(run, ci_run):
    """Is this run a green build of a commit that a green CI run also covers?

    Two runs now, not one, and neither alone is enough. Build APK proves the
    artifact compiles and is signed; it contains no test and no analyzer. CI/CD
    proves the commit passed the gates; it contains no APK. Publishing on the build
    alone would ship a build of a commit nothing tested, and publishing on CI alone
    would ship nothing, because a green CI run stopped carrying artifacts on
    2026-12-06.

    A skipped job is allowed in the build run because the report job is nightly-only
    and is skipped on a dispatch. A skipped job is NOT allowed to stand in for
    Analyze & Format or Test in the CI run: a CI run whose `changes` filter skipped
    everything is still a green run, and that is the same "present is not a run"
    shape these guards exist to close.
    """
    jobs = {job['name']: job['conclusion'] for job in run.get('jobs') or []}
    missing = BUILD_JOBS - set(jobs)
    # Skipped is tolerated only where a job is legitimately absent - the nightly
    # reporter on a dispatch. A flavor that was skipped is a flavor that was not
    # built, and a run with one of those in it is not a build of all four.
    not_green = {name: c for name, c in jobs.items()
                 if c not in ('success', 'skipped') or (c == 'skipped' and name in BUILD_JOBS)}
    if (run.get('workflowName') != BUILD_WORKFLOW or run.get('status') != 'completed'
            or run.get('conclusion') != 'success' or missing or not_green):
        raise SystemExit(
            f'Entire expected {BUILD_WORKFLOW} run must be green: '
            f'{run.get("workflowName")} {run.get("status")}/{run.get("conclusion")}, '
            f'missing {sorted(missing) or "none"}, not green {not_green or "none"}')
    head = run.get('headSha') or ''
    if not ci_run:
        raise SystemExit(
            f'No green {CI_WORKFLOW} run exists for {head[:9]}, so nothing shows that '
            f'commit passed Analyze & Format and Test. Refusing to publish a build of '
            f'a commit no gate covered.')
    if (ci_run.get('workflowName') != CI_WORKFLOW or ci_run.get('headSha') != head
            or ci_run.get('status') != 'completed' or ci_run.get('conclusion') != 'success'):
        raise SystemExit(
            f'The {CI_WORKFLOW} run offered for {head[:9]} is not a green run of that '
            f'commit: {ci_run.get("workflowName")} {ci_run.get("status")}/'
            f'{ci_run.get("conclusion")} at {(ci_run.get("headSha") or "")[:9]}')
    ci_jobs = {job['name']: job['conclusion'] for job in ci_run.get('jobs') or []}
    uncovered = {name for name in CI_JOBS if ci_jobs.get(name) != 'success'}
    if uncovered:
        raise SystemExit(
            f'The {CI_WORKFLOW} run for {head[:9]} did not run {sorted(uncovered)} '
            f'successfully ({ {n: ci_jobs.get(n) for n in uncovered} }), so the gates '
            f'are not proven on the commit this build came from')


def ci_run_for(sha):
    """The newest green CI/CD run of `sha`, with its jobs, or None."""
    listing = json.loads(gh('api', f'repos/{REPO}/actions/workflows/ci.yml/runs'
                                   f'?head_sha={sha}&per_page=10'))
    green = [r for r in listing.get('workflow_runs') or []
             if r.get('name') == CI_WORKFLOW and r.get('status') == 'completed'
             and r.get('conclusion') == 'success']
    if not green:
        return None
    return json.loads(gh('run', 'view', str(green[0]['id']), '-R', REPO, '--json',
                         'headSha,status,conclusion,jobs,workflowName'))


def require_current_master(sha):
    if gh('api', f'repos/{REPO}/commits/master', '--jq', '.sha') != sha:
        raise SystemExit('Refusing stale CI commit: master moved')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('run', help='Fully green Build APK run ID')
    args = parser.parse_args()
    # The supported execution path has a cross-run concurrency lock. Do not
    # run this script locally: an OS-only lock cannot serialize other machines.
    if (os.environ.get('GITHUB_ACTIONS') != 'true'
            or os.environ.get('GITHUB_WORKFLOW_REF') != WORKFLOW
            or os.environ.get('GITHUB_REF') != 'refs/heads/master'):
        raise SystemExit('Use the serialized Publish development workflow on master')
    executable = apksigner_path()
    run = json.loads(gh('run', 'view', args.run, '-R', REPO, '--json',
                        'headSha,status,conclusion,jobs,workflowName'))
    validate_build_run(run, ci_run_for(run['headSha']))
    publisher_sha = os.environ['GITHUB_SHA']
    require_current_master(publisher_sha)
    reuse = run['headSha'] != publisher_sha
    if reuse:
        if run['headSha'] != REUSE_SOURCE or args.run != '45059792149':
            raise SystemExit('Only the reviewed c54 auth-cutover artifacts may be reused')
        comparison = json.loads(gh('api', f'repos/{REPO}/compare/{REUSE_SOURCE}...{publisher_sha}'))
        files = comparison.get('files', [])
        if (comparison.get('status') != 'ahead' or not files or len(files) > 2
                or any(f['filename'] not in PUBLISHER_FILES or f['status'] != 'modified' for f in files)):
            raise SystemExit('Artifact reuse requires a publisher-only diff')
    pubspec = gh('api', f'repos/{REPO}/contents/pubspec.yaml?ref={run["headSha"]}',
                 '-H', 'Accept: application/vnd.github.raw+json')
    match = re.search(r'^version:\s*([\d.]+)\+(\d+)\s*$', pubspec, re.M)
    if not match or match[1] != '1.0.0':
        raise SystemExit('Development versionName must stay 1.0.0')
    version, build = match[1], int(match[2])
    tag = 'development'
    releases = json.loads(gh('api', f'repos/{RELEASE_REPO}/releases?per_page=100', releases=True))
    release = next((r for r in releases if r['tag_name'] == tag), None)
    latest = json.loads(gh('api', f'repos/{RELEASE_REPO}/releases/latest', releases=True))
    latest_manifest = release_manifest(latest)
    validate_floor(build, latest_manifest, allow_same=latest['tag_name'] == tag)
    old = release_manifest(release) if release and not release['draft'] else None
    if old:
        validate_floor(build, old, allow_same=True)
    with tempfile.TemporaryDirectory(prefix='delwaqty-development-') as temp:
        root = Path(temp)
        gh('run', 'download', args.run, '-R', REPO, '-p', '*-release-*', '-D', temp)
        entries = {}
        apks = []
        for flavor in FLAVORS:
            candidates = list(root.glob(f'**/app-{flavor}-release.apk'))
            if len(candidates) != 1:
                raise SystemExit(f'Ambiguous APK: {flavor}')
            verify_apk(candidates[0], executable)
            if reuse and digest(candidates[0]) != REUSE_HASHES[flavor]:
                raise SystemExit(f'Reused artifact hash mismatch: {flavor}')
            name = f'delwaqty-{flavor}-{build}.apk'
            target = root / name
            candidates[0].rename(target)
            apks.append(target)
            entries[flavor] = {
                'version': build, 'versionName': version, 'apk': name,
                'sha256': digest(target), 'notes': 'تحسينات وإصلاحات نسخة التطوير',
            }
        if old and any(old['channels'][f].get('version') == build for f in FLAVORS):
            if old != build_manifest(old, run['headSha'], entries):
                raise SystemExit('Different payload at an existing build code')
        manifest = build_manifest(old, run['headSha'], entries)
        manifest_path = root / 'versions.json'
        manifest_path.write_text(json.dumps(manifest, ensure_ascii=False, indent=2) + '\n')
        if release is None:
            # No --target: the head commit lives in the code repo, not in the
            # builds repo; the tag points at the builds repo default branch.
            gh('release', 'create', tag, '-R', RELEASE_REPO, '--draft',
               '--title', 'Development build', '--notes', 'Current development build.',
               releases=True)
        existing_names = {a['name'] for a in release['assets']} if release else set()
        check = root / 'verify'
        check.mkdir()
        # Never replace an immutable APK, even on retry. Verify existing bytes.
        for apk in apks:
            if apk.name not in existing_names:
                gh('release', 'upload', tag, '-R', RELEASE_REPO, str(apk), releases=True)
            gh('release', 'download', tag, '-R', RELEASE_REPO, '-p', apk.name,
               '-D', str(check), releases=True)
            if digest(check / apk.name) != digest(apk):
                raise SystemExit(f'Round-trip checksum failed: {apk.name}')
            verify_apk(check / apk.name, executable)
        # Recheck after downloads; a new master must get its own successful CI.
        require_current_master(publisher_sha)
        gh('release', 'upload', tag, '-R', RELEASE_REPO, str(manifest_path), '--clobber',
           releases=True)
        gh('release', 'download', tag, '-R', RELEASE_REPO, '-p', 'versions.json',
           '-D', str(check), releases=True)
        if json.loads((check / 'versions.json').read_text()) != manifest:
            raise SystemExit('Round-trip manifest mismatch')
        gh('release', 'edit', tag, '-R', RELEASE_REPO, '--draft=false',
           '--prerelease=false', '--latest', '--title', 'Development build',
           '--notes',
           f'Current development build. Visible app version: 1.0.0. Source commit: {run["headSha"]}.',
           releases=True)
        # Older generations stay unless the prune input is set (see
        # tool/prune_development.py, owner rule: only the latest remain).
        # Older clients can retain old manifests for an unbounded time.
        current = json.loads(gh('release', 'view', tag, '-R', RELEASE_REPO,
                                '--json', 'url,assets', releases=True))
        print(json.dumps({'url': current['url'], 'commit': run['headSha'],
                          'build': build, 'sha256': {f: manifest['channels'][f]['sha256'] for f in FLAVORS}}, indent=2))


if __name__ == '__main__':
    main()
