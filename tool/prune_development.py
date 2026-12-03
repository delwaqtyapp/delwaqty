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
PRUNABLE = re.compile(
    r'^(delwaqty-(customer|admin|driver|provider)-[0-9]+\.apk'
    r'|delwaqty-cashier-setup-net8-b[0-9]+\.exe)$')


def gh(*args):
    token = os.environ.get('RELEASES_TOKEN')
    if not token:
        raise SystemExit('RELEASES_TOKEN is required')
    env = {**os.environ, 'GH_TOKEN': token}
    return subprocess.check_output(['gh', *args], text=True, env=env).strip()


def plan(assets, manifest):
    """Return (keep, delete) asset-name sets. Raises SystemExit when unsafe."""
    names = {a['name'] for a in assets}
    channels = manifest.get('channels')
    if not isinstance(channels, dict) or not set(FLAVORS).issubset(channels):
        raise SystemExit('Manifest must name all four apps before pruning')
    keep = {MANIFEST}
    for channel in channels.values():
        apk = channel.get('apk') if isinstance(channel, dict) else None
        if not isinstance(apk, str) or not apk:
            raise SystemExit('Manifest channel without an asset name')
        keep.add(apk)
    missing = sorted(keep - names)
    if missing:
        raise SystemExit(f'Manifest names assets missing from the release: {missing}')
    delete = {n for n in names if n not in keep and PRUNABLE.match(n)}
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
