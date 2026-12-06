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


def all_releases():
    """Every release, drafts included, newest first. Pages until a short page."""
    page = 1
    while True:
        try:
            raw = gh('api', f'repos/{RELEASE_REPO}/releases?per_page=100&page={page}',
                     releases=True)
        except subprocess.CalledProcessError as exc:
            output = (exc.output or '') if isinstance(exc.output, str) else ''
            raise SystemExit(f'could not list releases: {output.strip() or exc.returncode}')
        chunk = json.loads(raw)
        if not isinstance(chunk, list):
            raise SystemExit(f'release listing did not return a list: {chunk!r}'[:300])
        yield from chunk
        if len(chunk) < 100:
            return
        page += 1
        if page > 50:
            raise SystemExit('more than 5000 releases: the lookup would stop here silently')


def release_by_tag(tag):
    """One release by tag, drafts included, or None.

    /releases/tags/{tag} answers for published releases only. The development
    release is created as a draft and can be left as one by a failure after the
    upload, so a retry that used the direct endpoint would see "absent", try to
    create the same tag again and stop - unable to resume the very publish it
    was retrying. Listing includes drafts.
    """
    for release in all_releases():
        if release.get('tag_name') == tag:
            return release
    return None


def artifact_marker(manifest, build):
    """The machine-readable line in a build release that names its exact bytes.

    A body is text anyone can edit; the digests are the files. A retry compares
    this marker, not a sentence inside the notes, so "already published" means
    the same artefacts, not the same words.
    """
    # Only this publisher's own channels. The manifest also carries the
    # cashier channels preserved from an earlier publish, and a later cashier
    # run can change those digests without touching a single APK - so including
    # them makes a valid retry fail with "names different bytes" over bytes this
    # build never produced.
    digests = ','.join(f"{name}={channel.get('sha256', '')}"
                       for name, channel in sorted(manifest.get('channels', {}).items())
                       if isinstance(channel, dict) and name in FLAVORS)
    return f'<!-- build {build} artifacts: {digests} -->'


def marker_of(release):
    match = re.search(r'<!-- build \d+ artifacts: ([^>]*) -->', release.get('body') or '')
    return match.group(1).strip() if match else None


def published(release, tag, prerelease=False):
    """Make a draft release visible. A draft is not published, and a report that
    says success while the release is a draft is wrong in the only sense that
    matters: nobody can see it."""
    if release and release.get('draft'):
        gh('release', 'edit', tag, '-R', RELEASE_REPO, '--draft=false', releases=True)
        print(f'{tag} was a draft; published it.')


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

    Every channel carries its own sourceCommit. There is deliberately no
    top-level one: a single field for the whole manifest meant each channel
    inherited whichever build wrote last, and the Windows cashier ended up
    sitting under an Android commit - a published artefact attributed to source
    it was not built from, which is worse than no attribution at all.
    """
    manifest = copy.deepcopy(old) if old else {}
    channels = manifest.setdefault('channels', {})
    if not isinstance(channels, dict):
        raise SystemExit('Prior manifest has a non-object channels field')
    manifest.pop('sourceCommit', None)
    for flavor, entry in flavor_entries.items():
        channels[flavor] = {**entry, 'sourceCommit': source_commit}
    return manifest


def build_tag(version, build):
    """The name of this build's own release, so it can be found by name later.

    The development release is reused for every build and its tag never moves,
    so without this a build is identifiable only by the asset names inside it.
    """
    return f'{version}+{build}'


def build_release_notes(source_commit, build, manifest, development_url):
    """Notes for the per-build release: what was built, and from which commit."""
    lines = [f'Build {build}, published to the development release.', '',
             f'Source commit: {source_commit}', '',
             'Artefacts, their digests, and the commit each was built from:']
    for name, channel in sorted(manifest.get('channels', {}).items()):
        if not isinstance(channel, dict):
            continue
        lines.append(f"- {channel.get('apk') or name} ({name}): sha256 {channel.get('sha256', 'not recorded')}, "
                     f"built from {channel.get('sourceCommit') or 'commit not recorded'}")
    lines += ['', f'Development release (what installed clients read): {development_url}',
              '', artifact_marker(manifest, build)]
    return '\n'.join(lines)


def release_manifest(release):
    matches = [a for a in release['assets'] if a['name'] == 'versions.json']
    if len(matches) != 1:
        raise SystemExit('Prior published release has no unambiguous manifest')
    return json.loads(gh('api', f'repos/{RELEASE_REPO}/releases/assets/{matches[0]["id"]}',
                         '-H', 'Accept: application/octet-stream', releases=True))


def require_on_master(sha):
    """The built commit must be on master. Master may have moved since.

    This used to require the publishing run's own commit to BE master at run
    time, which made a failed publish unpublishable later: master moves, the
    retry is refused, and the per-build release can never be created. The
    commit being published is the one the artefacts were built from, resolved
    from the CI run, not from the branch as it stands now - so the question is
    whether that commit is on master, not whether master has stayed still.
    """
    status = gh('api', f'repos/{REPO}/compare/{sha}...master', '--jq', '.status')
    if status not in ('ahead', 'identical'):
        raise SystemExit(f'Refusing to publish {sha}: it is not on master ({status})')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('run', help='Fully green CI/CD run ID')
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
    required = {'Analyze & Format', 'Test'} | {f'Build APK ({f})' for f in FLAVORS}
    jobs = {job['name']: job['conclusion'] for job in run['jobs']}
    if (run['workflowName'] != 'CI/CD' or run['status'] != 'completed'
            or run['conclusion'] != 'success' or not required.issubset(jobs)
            or any(value != 'success' for value in jobs.values())):
        raise SystemExit('Entire expected CI/CD run must be green')
    publisher_sha = os.environ['GITHUB_SHA']
    require_on_master(run['headSha'])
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
    release = release_by_tag(tag)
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
        # No recheck of master here any more: this publishes the commit the
        # artefacts were built from, so master moving during the run changes
        # nothing about what is being published. The second check existed only
        # to refuse a stale publish, which was the thing that made a retry
        # impossible.
        gh('release', 'upload', tag, '-R', RELEASE_REPO, str(manifest_path), '--clobber',
           releases=True)
        gh('release', 'download', tag, '-R', RELEASE_REPO, '-p', 'versions.json',
           '-D', str(check), releases=True)
        if json.loads((check / 'versions.json').read_text()) != manifest:
            raise SystemExit('Round-trip manifest mismatch')
        # A release of its own per build, so this build is findable by name in a
        # year. It is a prerelease and carries no assets: an installed client
        # reads tags/development, and nothing that resolves "latest" can pick this
        # up, so the update path is untouched. Retrying the same build finds it
        # already named for this commit and says so instead of creating a second.
        # It runs BEFORE the release body is rewritten, because that body is the
        # duplicate guard: a failure here leaves the guard unsprung, so the retry
        # publishes the same immutable bytes again and tries this step again. After
        # the body edit a retry would skip everything and the tag would never exist.
        per_build = build_tag(version, build)
        tagged = release_by_tag(per_build)
        if tagged is None:
            development_url = json.loads(gh('release', 'view', tag, '-R', RELEASE_REPO,
                                            '--json', 'url', releases=True))['url']
            gh('release', 'create', per_build, '-R', RELEASE_REPO, '--prerelease',
               '--title', f'Build {build} ({version})',
               '--notes', build_release_notes(run['headSha'], build, manifest, development_url),
               releases=True)
            print(f'Tagged this build as {per_build}.')
        else:
            # Compare the artefacts, not a sentence in the notes: a body can be
            # edited by hand, the digests cannot.
            expected = artifact_marker(manifest, build)
            if marker_of(tagged) != expected.split('artifacts: ', 1)[1].rstrip(' -->'):
                raise SystemExit(
                    f'{per_build} exists and does not carry this build\'s artefact digests; '
                    f'it names different bytes')
            print(f'{per_build} already names these artefacts; nothing to tag.')
            published(tagged, per_build, prerelease=True)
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
