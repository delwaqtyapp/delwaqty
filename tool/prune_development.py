#!/usr/bin/env python3
"""Keep only the latest generation on the development release.

Owner rule: only the latest builds stay on the release. The manifest
(versions.json) names the latest APK per app and the latest cashier installer;
every other recognised build asset is deleted. Runs only from the serialized
Publish development workflow, only when its `prune` input is true, after the
publish step. Fail-closed: nothing is deleted unless the manifest names all four
apps and every asset it names exists on the release. Unrecognised assets are
never touched.
"""
import json
import os
import re
import subprocess

RELEASE_REPO = 'delwaqtyapp/delwaqty-builds'
TAG = 'development'
FLAVORS = ('customer', 'admin', 'driver', 'provider')
MANIFEST = 'versions.json'
# kind -> (asset name pattern with the build number captured)
KINDS = {
    **{flavor: re.compile(rf'^delwaqty-{flavor}-([0-9]+)\.apk$') for flavor in FLAVORS},
    'cashier-net8': re.compile(r'^delwaqty-cashier-setup-net8-b([0-9]+)\.exe$'),
}


def gh(*args):
    token = os.environ.get('RELEASES_TOKEN')
    if not token:
        raise SystemExit('RELEASES_TOKEN is required')
    env = {**os.environ, 'GH_TOKEN': token}
    return subprocess.check_output(['gh', *args], text=True, env=env).strip()


def build_of(kind, name):
    match = KINDS[kind].match(name)
    return int(match.group(1)) if match else None


def plan(assets, manifest):
    """Return (keep, delete) asset-name sets. Raises SystemExit when unsafe.

    Per kind (each app, the cashier): the manifest names the kept asset with
    build N. Only assets of the same kind with a build number LOWER than N are
    deleted, so a newer installer uploaded just before its manifest merge is
    never touched. A kind the manifest does not name (for example no cashier
    channel yet) is left alone entirely. Nothing the manifest references is
    ever deleted: after every channel is processed, the complete keep set —
    every asset any channel names, including an older build still referenced
    by an additional or retired channel — is removed from delete.
    """
    names = {a['name'] for a in assets}
    channels = manifest.get('channels')
    if not isinstance(channels, dict) or not set(FLAVORS).issubset(channels):
        raise SystemExit('Manifest must name all four apps before pruning')
    keep = {MANIFEST}
    delete = set()
    for kind, channel in channels.items():
        apk = channel.get('apk') if isinstance(channel, dict) else None
        if not isinstance(apk, str) or not apk:
            raise SystemExit('Manifest channel without an asset name')
        keep.add(apk)
        if kind not in KINDS:
            continue
        kept_build = build_of(kind, apk)
        if kept_build is None:
            raise SystemExit(f'Manifest asset does not match its kind: {apk}')
        for name in names:
            number = build_of(kind, name)
            if number is not None and number < kept_build:
                delete.add(name)
    missing = sorted(keep - names)
    if missing:
        raise SystemExit(f'Manifest names assets missing from the release: {missing}')
    # Guard: nothing the manifest references may ever be deleted, even when
    # an additional channel names an older build of a kind whose main channel
    # names a newer one (CodeRabbit review on PR #493). The build-number loop
    # above can put such an asset in both sets; keep always wins.
    delete -= keep
    return keep, delete


def main():
    release = json.loads(gh('api', f'repos/{RELEASE_REPO}/releases/tags/{TAG}'))
    if release.get('draft'):
        raise SystemExit('Release is a draft; refusing to prune')
    assets = release['assets']
    matches = [a for a in assets if a['name'] == MANIFEST]
    if len(matches) != 1:
        raise SystemExit('No unambiguous manifest')
    manifest = json.loads(gh('api', f'repos/{RELEASE_REPO}/releases/assets/{matches[0]["id"]}',
                             '-H', 'Accept: application/octet-stream'))
    keep, delete = plan(assets, manifest)
    for name in sorted(delete):
        gh('release', 'delete-asset', TAG, name, '-R', RELEASE_REPO, '--yes')
        print(f'deleted {name}')
    print(json.dumps({'kept': sorted(keep), 'deleted': sorted(delete)}, indent=2))


if __name__ == '__main__':
    if (os.environ.get('GITHUB_ACTIONS') != 'true'
            or os.environ.get('GITHUB_REF') != 'refs/heads/master'
            or not os.environ.get('GITHUB_WORKFLOW_REF', '').startswith(
                'delwaqtyapp/delwaqty/.github/workflows/publish-development.yml@')):
        raise SystemExit('Use the serialized Publish development workflow on master')
    main()
