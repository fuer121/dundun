"""Offline release safety checks. No Apple account, production or GitHub access."""
import argparse
import json
import os
from pathlib import Path
import plistlib
import tempfile
import unittest
from unittest.mock import patch

import release as r


class ReleaseTests(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        self.sha = 'a' * 40

    def test_runtime_files(self):
        for name in ('server.js', 'package-lock.json', 'new.mjs', 'old.test.js', 'simulator.js', '.env'):
            (self.root / name).write_text('content')
        expected = r.server_manifest.manifest(self.root)
        self.assertEqual(set(expected), {'server.js', 'package-lock.json', 'new.mjs'})
        for actual in (dict(expected, extra='x'), dict(expected, **{'server.js': 'changed'}),
                       {k: v for k, v in expected.items() if k != 'new.mjs'}):
            with self.assertRaises(ValueError):
                r.compare_files(expected, actual)
        with self.assertRaisesRegex(ValueError, 'Restart'):
            r.server_manifest.manifest(self.root, 1)

    def test_ci_requires_exact_push_and_both_jobs(self):
        ci = dict(headSha=self.sha, headBranch='main', event='push', conclusion='success', url='ci',
                  jobs=[dict(name=name, conclusion='success') for name in r.CHECKS])
        for delta in [dict(headSha='b'*40), dict(jobs=ci['jobs'][:1]), dict(event='pull_request'),
                      dict(conclusion='failure')]:
            with patch.object(r, 'run', side_effect=['[{"databaseId":1}]', json.dumps(ci | delta)]):
                with self.assertRaises(ValueError):
                    r.check_ci(self.sha)

    def test_build_number(self):
        for name in ['Distribution-1.0-7', 'DunDun-1.0-20261228.xcarchive', 'Distribution-1.1-20']:
            (self.root / name).mkdir()
        info = self.root / 'DunDun-1.0-20261228.xcarchive/Info.plist'
        info.write_bytes(plistlib.dumps({'ApplicationProperties': {
            'CFBundleVersion': '8', 'CFBundleShortVersionString': '1.0'}}))
        self.assertEqual(r.next_build(self.root, '1.0', 6, None), 9)
        self.assertEqual(r.next_build(self.root, '1.0', 9, 11), 12)
        args = argparse.Namespace(action='archive', build=8, apple_latest=8)
        with patch.object(r, 'current_main'), patch.object(r, 'version_at'), patch.object(r, 'latest_tag', return_value=6):
            with self.assertRaisesRegex(ValueError, '已使用'):
                r.release(args, self.root)

    def test_mismatched_watch_build(self):
        phone = self.root / 'Products/Applications/DunDun.app'
        watch = phone / 'Watch/DunDunWatch.app'
        watch.mkdir(parents=True)
        for folder, build, suffix in [(phone,'7',''), (watch,'6','.watchkitapp')]:
            (folder / 'Info.plist').write_bytes(plistlib.dumps(dict(CFBundleIdentifier='app.dundun.squats'+suffix,
                CFBundleVersion=build, CFBundleShortVersionString='1.0', AccountURL=r.ORIGIN)))
        ent = {'application-identifier':'4669854YF9.app.dundun.squats', 'com.apple.developer.applesignin':['Default']}
        with patch.object(r.subprocess, 'check_output', return_value=plistlib.dumps(ent)):
            with self.assertRaisesRegex(ValueError, 'DunDunWatch'):
                r.verify_archive(self.root, '1.0', 7)

    def test_only_matching_post_upload_distribution_is_accepted(self):
        archive = self.root / 'app.xcarchive'
        archive.mkdir()
        info = archive / 'Info.plist'
        data = dict(ApplicationProperties=dict(Team='4669854YF9'), Name='DunDun')
        info.write_bytes(plistlib.dumps(data))
        app = archive / 'app'
        app.write_bytes(b'original')
        record = dict(client=self.sha, version='1.0', build=7, upload='uploaded',
                      archiveSHA256=r.archive_digest(archive))
        path = self.root / 'release.json'
        entry = dict(teamID='4669854YF9', uploadedBuildNumber='7', adamId='6853138454',
                     task='distribute', destination='upload', uploadDestination='App Store',
                     uploadEvent=dict(state='warnings', errors=[]))

        def load(entries, **changes):
            r.save(path, record)
            info.write_bytes(plistlib.dumps(data | changes | dict(Distributions=entries)))
            with patch.object(r, 'version_at', return_value='1.0'), \
                    patch.object(r, 'verify_archive', return_value=r.archive_digest(archive)):
                return r.load_record(path, archive, '1.0', 7)

        self.assertEqual(load([entry]), record)
        self.assertEqual(plistlib.loads(info.read_bytes())['Distributions'], [entry])
        for entries in [[], [entry, entry], [entry | dict(uploadedBuildNumber='8')],
                        [entry | dict(adamId='0')], [entry | dict(uploadEvent=dict(state='errors'))]]:
            with self.assertRaises(ValueError):
                load(entries)
        with self.assertRaises(ValueError):
            load([entry], Name='modified')
        for state in ('archived', 'unknown'):
            record['upload'] = state
            with self.assertRaises(ValueError):
                load([entry])
        record['upload'] = 'processed'
        app.write_bytes(b'modified')
        with self.assertRaises(ValueError):
            load([entry])

    def test_upload_preserves_build_and_requires_confirmation_to_tag(self):
        path = self.root / 'release.json'
        record = dict(client=self.sha, upload='archived')

        def exported(log, *args):
            config = args[args.index('-exportOptionsPlist') + 1]
            options = plistlib.loads(config.read_bytes())
            self.assertIs(options['manageAppVersionAndBuildNumber'], False)
            self.assertFalse(options.get('testFlightInternalTestingOnly'))
            log.write_text('Upload succeeded.')

        with patch.object(r, 'current_main', return_value=self.sha), patch.object(r, 'xcode', exported), \
                patch.object(r, 'publish_tag') as tag:
            r.upload(path, self.root, record)
            self.assertEqual(json.loads(path.read_text())['upload'], 'uploaded')
            tag.assert_not_called()

    def test_interrupted_upload_blocks_retry_and_tag(self):
        path = self.root / 'release.json'
        record = dict(client=self.sha, upload='archived')
        with patch.object(r, 'current_main', return_value=self.sha), patch.object(r, 'xcode', side_effect=OSError) as xcode:
            with self.assertRaises(OSError):
                r.upload(path, self.root, record)
            saved = json.loads(path.read_text())
            self.assertEqual(saved['upload'], 'unknown')
            with self.assertRaisesRegex(ValueError, '重复上传'):
                r.upload(path, self.root, saved)
            xcode.assert_called_once()
        with patch.object(r, 'load_record', return_value=saved), patch.object(r, 'publish_tag') as tag:
            with self.assertRaisesRegex(ValueError, '上传成功'):
                r.finalize(path, self.root, '1.0', 7)
            tag.assert_not_called()

    def test_git_guards_and_idempotent_annotated_tag(self):
        self.addCleanup(os.chdir, Path.cwd())
        os.chdir(self.root)
        r.git('init', '-q', '-b', 'main', 'repo')
        r.git('init', '-q', '--bare', 'remote')
        os.chdir('repo')
        for key, value in [('user.email','test@example.invalid'), ('user.name','CI'),
                           ('commit.gpgsign','false'), ('tag.gpgsign','false')]:
            r.git('config', key, value)
        r.git('remote', 'add', 'origin', '../remote')
        r.git('commit', '-q', '--allow-empty', '-m', 'published')
        r.git('push', '-q', 'origin', 'main')
        sha = r.current_main()
        Path('untracked').touch()
        with self.assertRaisesRegex(ValueError, '工作区'):
            r.current_main()
        Path('untracked').unlink()
        r.git('commit', '-q', '--allow-empty', '-m', 'later')
        with self.assertRaisesRegex(ValueError, '主线'):
            r.current_main()
        name = 'tf/1.0-6'
        r.publish_tag(name, sha)
        r.publish_tag(name, sha)
        self.assertEqual(r.latest_tag('1.0'), 6)
        r.git('tag', '-d', name)
        with self.assertRaisesRegex(ValueError, '远端标签冲突'):
            r.publish_tag(name, r.git('rev-parse', 'HEAD'))
        r.publish_tag(name, sha)
        self.assertEqual(r.git('rev-parse', name + '^{}'), sha)


if __name__ == '__main__':
    unittest.main(buffer=True)
