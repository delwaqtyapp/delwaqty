import unittest

import prune_development as prune


def assets(*names):
    return [{'name': n} for n in names]


MANIFEST = {'channels': {
    'customer': {'apk': 'delwaqty-customer-25.apk'},
    'admin': {'apk': 'delwaqty-admin-25.apk'},
    'driver': {'apk': 'delwaqty-driver-25.apk'},
    'provider': {'apk': 'delwaqty-provider-25.apk'},
    'cashier-net8': {'apk': 'delwaqty-cashier-setup-net8-b97.exe'},
}}
LATEST = ['delwaqty-customer-25.apk', 'delwaqty-admin-25.apk',
          'delwaqty-driver-25.apk', 'delwaqty-provider-25.apk',
          'delwaqty-cashier-setup-net8-b97.exe', 'versions.json']


class PruneTest(unittest.TestCase):
    def test_keeps_latest_and_deletes_older_generations(self):
        old = ['delwaqty-customer-24.apk', 'delwaqty-provider-23.apk',
               'delwaqty-cashier-setup-net8-b25.exe']
        keep, delete = prune.plan(assets(*LATEST, *old), MANIFEST)
        self.assertEqual(delete, set(old))
        self.assertIn('versions.json', keep)
        self.assertTrue(set(LATEST) <= keep)

    def test_older_build_referenced_by_an_extra_channel_is_never_deleted(self):
        # CodeRabbit review on PR #493: an additional channel names
        # delwaqty-customer-24.apk while customer names build 25. The
        # build-number loop puts 24 in delete; keep must always win.
        manifest = {'channels': {**MANIFEST['channels'],
                                 'customer-legacy': {'apk': 'delwaqty-customer-24.apk'}}}
        old = ['delwaqty-customer-24.apk', 'delwaqty-provider-23.apk',
               'delwaqty-cashier-setup-net8-b25.exe']
        keep, delete = prune.plan(assets(*LATEST, *old), manifest)
        self.assertIn('delwaqty-customer-24.apk', keep)
        self.assertNotIn('delwaqty-customer-24.apk', delete)
        self.assertEqual(delete, {'delwaqty-provider-23.apk',
                                  'delwaqty-cashier-setup-net8-b25.exe'})

    def test_unrecognised_assets_are_never_deleted(self):
        _, delete = prune.plan(assets(*LATEST, 'notes.txt', 'delwaqty-x.apk'), MANIFEST)
        self.assertEqual(delete, set())

    def test_refuses_when_a_named_asset_is_missing(self):
        with self.assertRaises(SystemExit):
            prune.plan(assets(*LATEST[1:]), MANIFEST)

    def test_refuses_when_an_app_is_missing_from_the_manifest(self):
        bad = {'channels': {'customer': {'apk': 'delwaqty-customer-25.apk'}}}
        with self.assertRaises(SystemExit):
            prune.plan(assets(*LATEST, 'delwaqty-admin-24.apk'), bad)

    def test_refuses_a_channel_without_an_asset_name(self):
        bad = {'channels': {**MANIFEST['channels'], 'driver': {}}}
        with self.assertRaises(SystemExit):
            prune.plan(assets(*LATEST), bad)


    def test_without_a_cashier_channel_no_cashier_installer_is_deleted(self):
        channels = {k: v for k, v in MANIFEST['channels'].items() if k != 'cashier-net8'}
        cashier = ['delwaqty-cashier-setup-net8-b25.exe', 'delwaqty-cashier-setup-net8-b97.exe']
        _, delete = prune.plan(
            assets(*LATEST[:4], 'versions.json', *cashier), {'channels': channels})
        self.assertEqual(delete, set())

    def test_newer_or_equal_builds_than_the_kept_one_survive(self):
        # Installer uploaded just before its manifest merge: b98 is newer.
        extra = ['delwaqty-cashier-setup-net8-b98.exe', 'delwaqty-customer-26.apk',
                 'delwaqty-cashier-setup-net8-b96.exe']
        _, delete = prune.plan(assets(*LATEST, *extra), MANIFEST)
        self.assertEqual(delete, {'delwaqty-cashier-setup-net8-b96.exe'})

    def test_other_kinds_are_never_compared_with_each_other(self):
        _, delete = prune.plan(
            assets(*LATEST, 'delwaqty-admin-24.apk'), MANIFEST)
        self.assertEqual(delete, {'delwaqty-admin-24.apk'})


if __name__ == '__main__':
    unittest.main()
