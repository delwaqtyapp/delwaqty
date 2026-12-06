#!/usr/bin/env python3
"""Attach the cashier installer to the development release. Fail-closed.

Cashier assets are immutable, build-numbered files. After uploading them this
publisher merges ONLY the cashier-net8 channel into versions.json
(shared with the Flutter apps; fail-closed, other channels preserved). Existing
assets are never clobbered; a retry re-proves them by hash. Runs ONLY inside
the serialized pos-windows.yml workflow on master, from the master commit
that started the run (never from the built ref).
"""
import copy
import hashlib
import json
import os
from pathlib import Path
import re
import subprocess
import tempfile

# Release assets live in the PUBLIC builds repo: cashiers read them
# anonymously, which a private code repo would break. The publish step
# authenticates with GH_TOKEN = a token scoped to that repo only.
REPO = 'delwaqtyapp/delwaqty-builds'
# The workflow identity stays the CODE repo: GITHUB_WORKFLOW_REF names the
# repository the workflow runs in, which is not where releases are kept.
CODE_REPO = 'delwaqtyapp/delwaqty'
TAG = 'development'
CHANNELS = ('cashier-net8',)
NOTES = 'تحديث الكاشير'
# The workflow must run from the default branch; the publisher code is the
# master commit that started the run, never the built ref.
WORKFLOW = f'{CODE_REPO}/.github/workflows/pos-windows.yml@refs/heads/master'
MAX_INSTALLER_BYTES = 500 * 1024 * 1024
SHA_RE = re.compile(r'[0-9a-f]{40}')
# Immutable, version- and runtime-specific installer names. The release asset
# name pins the runtime and build, so a retry or a cached download can never pick
# up a silently replaced binary.
ASSET_NAME = re.compile(r'^delwaqty-cashier-setup-net8-b[0-9]+\.exe$')


def gh(*args):
    return subprocess.check_output(['gh', *args], text=True).strip()


def all_releases():
    """Every release, drafts included, newest first. Pages until a short page."""
    page = 1
    while True:
        try:
            raw = gh('api', f'repos/{REPO}/releases?per_page=100&page={page}')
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

    The direct /releases/tags/{tag} endpoint answers for published releases
    only. A release this job created as a draft and then died before publishing
    is invisible to it, so a retry would try to create the same tag again, fail,
    and stop - with the assets and the manifest already in place. Listing
    includes drafts, which is the case a retry actually meets.
    """
    for release in all_releases():
        if release.get('tag_name') == tag:
            return release
    return None


def artifact_marker(installers, build):
    """The machine-readable line naming this build's exact bytes.

    A body is text anyone can edit; the digests are the files. A retry compares
    this, not a sentence in the notes.
    """
    digests = ','.join(f'{name}={sha}' for name, sha in sorted(installers.values()))
    return f'<!-- build {build} artifacts: {digests} -->'


def marker_of(release):
    match = re.search(r'<!-- build \d+ artifacts: ([^>]*) -->', release.get('body') or '')
    return match.group(1).strip() if match else None


def published(release, tag):
    """Make a draft release visible before anything reports success."""
    if release and release.get('draft'):
        gh('release', 'edit', tag, '-R', REPO, '--draft=false')
        print(f'{tag} was a draft; published it.')


def verify_published(root, installers, build):
    """Prove the published bytes and the build record, not just the manifest.

    "Already published" is a claim about files a client can download, so it is
    checked rather than inferred from the manifest agreeing with itself: the
    live asset is fetched and hashed, and the build's own release must exist and
    be public. A manifest that says a build shipped while the download or the
    record is missing is exactly the success nobody re-checks.
    """
    for key, (name, local) in installers.items():
        check = root / f'repeat-{key}'
        check.mkdir(exist_ok=True)
        gh('release', 'download', TAG, '-R', REPO, '-p', name, '--clobber', '-D', str(check))
        if digest(check / name) != local:
            raise SystemExit(
                f'Build {build} looks published in the manifest, but the downloadable {name} '
                f'is not these bytes. Refusing to report a success nobody can download.')
    tagged = release_by_tag(build_tag(build))
    if tagged is None:
        raise SystemExit(f'Build {build} looks published in the manifest, but '
                         f'{build_tag(build)} does not exist: there is no public record of it.')
    if tagged.get('draft'):
        raise SystemExit(f'Build {build} looks published in the manifest, but '
                         f'{build_tag(build)} is still a draft: nobody can see it.')
    expected = artifact_marker(installers, build).split('artifacts: ', 1)[1].rstrip(' -->')
    if marker_of(tagged) != expected:
        raise SystemExit(f'{build_tag(build)} names different bytes than this build')


def digest(path):
    value = hashlib.sha256()
    with path.open('rb') as stream:
        for chunk in iter(lambda: stream.read(1024 * 1024), b''):
            value.update(chunk)
    return value.hexdigest()


def validate_manifest(doc):
    """Schema check on the downloaded manifest. Any doubt means abort."""
    if not isinstance(doc, dict) or not isinstance(doc.get('channels'), dict):
        raise SystemExit('Downloaded manifest failed the schema check')
    if not doc['channels']:
        # An empty manifest means the Flutter channels are already gone;
        # publishing into it would bless the erasure. Abort.
        raise SystemExit('Downloaded manifest has no channels; refusing to publish')
    for name, channel in doc['channels'].items():
        if not isinstance(name, str) or not isinstance(channel, dict):
            raise SystemExit('Downloaded manifest failed the schema check')
        version = channel.get('version')
        if not isinstance(version, int) or isinstance(version, bool) or version <= 0:
            raise SystemExit(f'Channel {name} has no valid monotonic version')
        for key in ('versionName', 'apk', 'notes'):
            if key in channel and not isinstance(channel[key], str):
                raise SystemExit(f'Channel {name} field {key} is not a string')
        if 'sha256' in channel and not (
                isinstance(channel['sha256'], str)
                and re.fullmatch(r'[0-9a-f]{64}', channel['sha256'])):
            raise SystemExit(f'Channel {name} has a malformed sha256')
        if 'sourceCommit' in channel and not (
                isinstance(channel['sourceCommit'], str)
                and SHA_RE.fullmatch(channel['sourceCommit'])):
            raise SystemExit(f'Channel {name} has a malformed sourceCommit')
    return doc


def fetch_manifest(directory):
    """Fail-closed read of the live manifest. NO empty-manifest fallback."""
    try:
        gh('release', 'download', TAG, '-R', REPO, '-p', 'versions.json',
           '--clobber', '-D', str(directory))
    except subprocess.CalledProcessError as exc:
        raise SystemExit(f'Refusing to publish: manifest download failed ({exc.returncode}). '
                         'Never overwrite the shared manifest on a read failure.')
    try:
        doc = json.loads((Path(directory) / 'versions.json').read_text(encoding='utf-8'))
    except (OSError, json.JSONDecodeError) as exc:
        raise SystemExit(f'Refusing to publish: manifest unreadable ({exc})')
    return validate_manifest(doc)


def check_monotonic(manifest, build):
    """A publish may only move its own channels forward."""
    for name in CHANNELS:
        current = manifest['channels'].get(name)
        if current and current['version'] >= build:
            raise SystemExit(
                f'{name} is already at build {current["version"]}; refusing non-forward publish '
                f'{build}. Published bytes are never rewritten: a build at or below the '
                f'published one may only re-run unchanged, and this one would change an asset '
                f'name, a digest or the source commit.')


RETIRED_CHANNELS = ('cashier-net48', 'cashier')


def plan_publish(manifest, build, installers, source_commit):
    """What this run would write, and whether it is a repeat of what is there.

    Returns (merged, repeat). repeat means the live manifest already carries
    exactly what this run would write - same asset names, same digests, same
    source commit - so there is nothing to publish and nothing to refuse.

    Anything else has to move the cashier channel forward. A build at or below
    the published one whose payload differs is a rewrite of published bytes;
    the error says which build, and why it will not publish, instead of leaving
    a retry to loop against a check it can never satisfy.
    """
    merged = merge(manifest, build, installers, source_commit)
    if merged == manifest:
        return merged, True
    check_monotonic(manifest, build)
    return merged, False


def build_tag(build):
    """The cashier build's own release name, so it can be found by name later."""
    return f'1.0.0-b{build}'


def cashier_release_notes(source_commit, build, installers):
    lines = [f'Cashier build {build}, published to the development release.', '',
             f'Source commit: {source_commit}', '',
             'Artefacts, their digests, and the commit each was built from:']
    for channel, (name, sha) in sorted(installers.items()):
        lines.append(f'- {name} ({channel}): sha256 {sha}, built from {source_commit}')
    lines += ['', 'Development release (what cashier machines auto-update from): '
              f'https://github.com/{REPO}/releases/tag/{TAG}',
              '', artifact_marker(installers, build)]
    return '\n'.join(lines)


def merge(manifest, build, assets, source_commit):
    """assets: {channel: (versioned_asset_name, sha256)}. Preserves everything else.

    The cashier channel carries its own sourceCommit, the commit its build job
    resolved. The top-level sourceCommit is removed: it belonged to whichever
    publisher wrote it last, so it attributed this Windows build to an Android
    commit. An artefact's source belongs on the artefact.
    """
    merged = copy.deepcopy(manifest)
    merged.pop('sourceCommit', None)
    # A retired channel must not be carried forward forever: an install that
    # still points at cashier-net48 would keep resolving to a frozen build.
    for retired in RETIRED_CHANNELS:
        merged['channels'].pop(retired, None)
    for name in CHANNELS:
        asset_name, sha = assets[name]
        merged['channels'][name] = {
            'version': build,
            'versionName': f'1.0.0-b{build}',
            'apk': asset_name,
            'notes': NOTES,
            'sha256': sha,
            'sourceCommit': source_commit,
        }
    return validate_manifest(merged)


def check_provenance(directory, build):
    """The artifacts must come from THIS run's build job, which exported
    the resolved build commit as a job output (BUILD_SHA) and wrote this
    file into the artifact. Both must agree; anything else is the wrong
    payload.
    """
    build_sha = os.environ.get('BUILD_SHA', '')
    if not SHA_RE.fullmatch(build_sha):
        raise SystemExit('BUILD_SHA (the build job\'s resolved commit) is missing')
    try:
        prov = json.loads((Path(directory) / 'build-provenance.json').read_text(encoding='utf-8'))
    except (OSError, json.JSONDecodeError) as exc:
        raise SystemExit(f'Build provenance missing or unreadable: {exc}')
    if (prov.get('run_id') != os.environ.get('GITHUB_RUN_ID')
            or prov.get('run_number') != build
            or not isinstance(prov.get('sha'), str)
            or not SHA_RE.fullmatch(prov['sha'])):
        raise SystemExit('Build provenance does not match this run and build')
    if prov['sha'] != build_sha:
        raise SystemExit('Provenance commit does not match the build job output')
    return prov['sha']


def verify_installer(path, build):
    name = Path(path).name
    match = ASSET_NAME.fullmatch(name)
    if not match or int(name.rsplit('-b', 1)[1][:-4]) != build:
        raise SystemExit(f'Installer name does not pin runtime and build: {name}')
    size = Path(path).stat().st_size
    if size == 0 or size > MAX_INSTALLER_BYTES:
        raise SystemExit(f'Installer size out of bounds: {name} ({size} bytes)')
    return name


def main():
    # The OTA payload is the installer itself: the client downloads the
    # channel's asset and runs it silently. net48 is retired, so the retired
    # installer path is no longer accepted - a stale caller fails loudly here
    # instead of publishing a channel nobody reads.
    if len(os.sys.argv) != 3:
        raise SystemExit('usage: publish_cashier.py BUILD NET8_INSTALLER')
    build = int(os.sys.argv[1])
    net8_path = os.sys.argv[2]
    if build <= 0:
        raise SystemExit('Build number must be positive')
    # The supported execution path has a cross-run concurrency lock. Do not
    # run this script locally: an OS-only lock cannot serialize other machines.
    if (os.environ.get('GITHUB_ACTIONS') != 'true'
            or os.environ.get('GITHUB_WORKFLOW_REF') != WORKFLOW
            or os.environ.get('GITHUB_REF') != 'refs/heads/master'):
        raise SystemExit('Use the serialized POS Windows cashier workflow on master')
    # build-provenance.json downloads to the workspace root; the installer sits
    # under installer-output/. The check reads the ROOT, not the installer's
    # directory, or every publish would fail closed.
    source_commit = check_provenance('.', build)
    # The digest is read here, before anything is decided or published, because
    # the forward-only decision needs the payload it is deciding about and the
    # release marker needs the digests of the files that will actually ship.
    installer_name = verify_installer(net8_path, build)
    installer_sha = digest(Path(net8_path))
    installers = {'cashier-net8': (installer_name, installer_sha)}
    paths = {'cashier-net8': Path(net8_path)}
    existing = {a['name'] for a in json.loads(
        gh('release', 'view', TAG, '-R', REPO, '--json', 'assets'))['assets']}
    with tempfile.TemporaryDirectory(prefix='delwaqty-cashier-') as temp:
        root = Path(temp)
        # Decide BEFORE anything is published. A build that will be rejected as
        # non-forward must not have left a public prerelease or new assets
        # behind: the order of "reject" and "publish" is the difference between
        # a rejected build being invisible and being downloadable.
        manifest = fetch_manifest(root)
        merged, repeat = plan_publish(manifest, build, installers, source_commit)
        if repeat:
            # A re-run of a publish that already landed - but that is a claim
            # about what a client can download, so it is proved here rather than
            # read off the manifest this run would have written.
            verify_published(root, installers, build)
            print(f'Build {build} is already published with this exact payload; nothing to change.')
            print(json.dumps({'build': build,
                              'channels': {c: installers[c][1] for c in CHANNELS}}, indent=2))
            return
        # Immutable, versioned assets are NEVER clobbered. On a retry an
        # existing asset is kept and only re-proven (idempotent). Post-upload
        # hash proof covers the bytes clients will actually fetch.
        for key, (name, local) in installers.items():
            if name not in existing:
                gh('release', 'upload', TAG, '-R', REPO, str(paths[key]))
            check = root / 'verify'
            check.mkdir(exist_ok=True)
            gh('release', 'download', TAG, '-R', REPO, '-p', name,
               '--clobber', '-D', str(check))
            if digest(check / name) != local:
                raise SystemExit(f'Post-upload hash proof failed: {name}')
        # A release of its own per build, the same shape the Android publisher
        # creates: findable by name in a year, a prerelease with no assets, so
        # nothing that resolves "latest" follows it and the update path is
        # untouched. Idempotent: a retry finds it already naming this commit.
        #
        # This runs BEFORE the shared manifest is rewritten. The forward-only
        # guard refuses any build that does not move the cashier channel
        # forward, so if this step ran after the upload, a failure here would
        # leave the channel already at this build and every retry would be
        # refused: a retry that can never succeed, and a build with no
        # provenance release. Ahead of the upload, a failure leaves the
        # manifest untouched and the retry does the whole thing again.
        # Created as a DRAFT. A visible per-build release is the claim that this
        # build shipped, and it must not be visible before the manifest carries
        # it: an interruption between the two would leave a build that reads as
        # published while every client is still on the older one - and if a
        # later build publishes first, nothing ever corrects the record. It is
        # published at the end, after the manifest round trip proves the build
        # is live.
        per_build = build_tag(build)
        tagged = release_by_tag(per_build)
        if tagged is None:
            gh('release', 'create', per_build, '-R', REPO, '--draft',
               '--title', f'Cashier build {build}',
               '--notes', cashier_release_notes(source_commit, build, installers))
            print(f'Tagged this build as {per_build} (draft until the manifest carries it).')
        else:
            # The digests, not a sentence: a body can be edited, the file cannot.
            expected = artifact_marker(installers, build).split('artifacts: ', 1)[1].rstrip(' -->')
            if marker_of(tagged) != expected:
                raise SystemExit(
                    f'{per_build} exists and does not carry this build\'s artefact digests; '
                    f'it names different bytes')
            print(f'{per_build} already names these artefacts; nothing to tag.')
        # Merge the cashier channels into the shared manifest, then prove the
        # round trip. The decision was made before anything was published.
        merged_path = root / 'versions.json'
        # Explicit utf-8: the manifest carries Arabic notes, and the default
        # locale encoding on the Windows runner (cp1252) cannot encode them.
        merged_path.write_text(json.dumps(merged, ensure_ascii=False, indent=2) + '\n',
                               encoding='utf-8')
        gh('release', 'upload', TAG, '-R', REPO, str(merged_path), '--clobber')
        check2 = root / 'verify2'
        check2.mkdir()
        if fetch_manifest(check2) != merged:
            raise SystemExit('Round-trip manifest mismatch')
        # The manifest now carries this build, so the build's record may become
        # public. This is the last step for that reason.
        published(release_by_tag(per_build) or tagged, per_build)
        print(json.dumps({'build': build, 'channels': {c: installers[c][1] for c in CHANNELS}}, indent=2))


if __name__ == '__main__':
    main()
