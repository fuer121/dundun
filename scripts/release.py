#!/usr/bin/env python3
"""DunDun TestFlight: check by default; each write requires an explicit command."""
import argparse
import fcntl
import hashlib
import json
from pathlib import Path
import plistlib
import re
import subprocess
import sys
import tempfile

import server_manifest

ORIGIN = 'https://dundun.facemirror.top'
CHECKS = {'Swift tests and iPhone + Watch build', 'Server tests'}
VERSION = r'[0-9]+(?:\.[0-9]+){1,2}'


def require(ok, message):
    if not ok:
        raise ValueError(message)


def run(*args, **kwargs):
    return subprocess.check_output(args, text=True, **kwargs).strip()


def git(*args):
    return run('git', *args)


def check_ci(sha):
    runs = json.loads(run('gh', 'run', 'list', '--workflow', 'ci.yml', '--branch', 'main',
                          '--event', 'push', '--commit', sha, '--limit', '1', '--json', 'databaseId'))
    require(runs, '没有找到该提交的 main push CI')
    ci = json.loads(run('gh', 'run', 'view', str(runs[0]['databaseId']), '--json',
                        'url,headSha,headBranch,event,conclusion,jobs'))
    passed = {j['name'] for j in ci['jobs'] if j['conclusion'] == 'success'}
    require(ci['headSha'] == sha and ci['headBranch'] == 'main' and ci['event'] == 'push'
            and ci['conclusion'] == 'success' and CHECKS <= passed, '主线 CI 未通过：' + ci['url'])
    return ci['url']


def compare_files(expected, actual):
    require('server.js' in expected and 'package-lock.json' in expected, '缺少服务端文件')
    diff = sorted(k for k in expected.keys() | actual.keys() if expected.get(k) != actual.get(k))
    require(not diff, '线上服务与候选不一致，请先核对部署：' + ', '.join(diff))


def check_server(ssh):
    expected = server_manifest.manifest(Path('Server'))
    command = [ssh] if '/' in ssh else ['ssh', '-o', 'BatchMode=yes', '--', ssh]
    source = Path(server_manifest.__file__).read_text()
    actual = json.loads(run(*command, 'LC_ALL=C TZ=UTC python3 -', input=source, timeout=60))
    compare_files(expected, actual)
    verify = Path(__file__).resolve().parents[1] / 'Server/deploy/verify.js'
    print(run('node', verify, ORIGIN, ORIGIN + '/wechat/', '--release', timeout=40))
    print(f'生产服务：{len(expected)} 个文件一致，健康检查通过')
    return actual


def current_main():
    require(not git('status', '--porcelain'), '请先处理工作区改动')
    sha = git('rev-parse', 'HEAD')
    remote = git('ls-remote', '--exit-code', 'origin', 'refs/heads/main')
    require(sha == git('rev-parse', 'origin/main') == remote.split()[0],
            '主线已变化，请先更新 main 并重新核对')
    return sha


def version_at(sha):
    project = git('show', sha + ':DunDun.xcodeproj/project.pbxproj')
    versions = set(re.findall(r'MARKETING_VERSION = (' + VERSION + r');', project))
    require(len(versions) == 1, '工程版本不唯一或无法识别')
    return versions.pop()


def latest_tag(version):
    prefix = f'tf/{version}-'
    tags = git('ls-remote', '--refs', '--tags', 'origin', 'refs/tags/' + prefix + '*')
    numbers = [int(n) for n in re.findall(re.escape(prefix) + r'(\d+)$', tags, re.M)]
    return max(numbers, default=0)


def next_build(root, version, tagged, apple):
    pattern = rf'Distribution-{re.escape(version)}-([0-9]+)'
    local = [int(m[1]) for p in root.glob('Distribution-*') if (m := re.fullmatch(pattern, p.name))]
    for info in root.glob('DunDun*.xcarchive/Info.plist'):
        app = plistlib.loads(info.read_bytes())['ApplicationProperties']
        if app['CFBundleShortVersionString'] == version:
            local.append(int(app['CFBundleVersion']))
    return 1 + max([tagged, apple or 0, *local])


def verify_archive(archive, version, build):
    phone = archive / 'Products/Applications/DunDun.app'
    watch = phone / 'Watch/DunDunWatch.app'
    run('codesign', '--verify', '--deep', '--strict', phone)
    for app, suffix in [(phone, ''), (watch, '.watchkitapp')]:
        info = plistlib.loads((app / 'Info.plist').read_bytes())
        bundle = 'app.dundun.squats' + suffix
        require(info['CFBundleIdentifier'] == bundle and info['CFBundleVersion'] == str(build)
                and info['CFBundleShortVersionString'] == version, f'{app.name} 标识、版本或构建号不符')
        ent = plistlib.loads(subprocess.check_output(['codesign', '-d', '--entitlements', ':-', app],
                                                    stderr=subprocess.DEVNULL))
        require(ent['application-identifier'] == '4669854YF9.' + bundle, '签名团队不符')
        if app == phone:
            require(info['AccountURL'] == ORIGIN and 'Default' in ent['com.apple.developer.applesignin'],
                    '正式服务或 Apple 登录配置不符')
        else:
            require(ent['com.apple.developer.healthkit'] is True, '缺少 HealthKit 权限')
    return archive_digest(archive)


def archive_digest(archive, *, original_info=None):
    digest = hashlib.sha256()
    for path in sorted(archive.rglob('*')):
        if path.is_file():
            digest.update(str(path.relative_to(archive)).encode() + b'\0')
            data = original_info if original_info is not None and path == archive / 'Info.plist' else path.read_bytes()
            digest.update(hashlib.sha256(data).digest())
    return digest.hexdigest()


def digest_before_distribution(archive, build):
    """Xcode records a successful upload in the archive envelope. Never edit the archive."""
    info = plistlib.loads((archive / 'Info.plist').read_bytes())
    entries = info.pop('Distributions', None)
    require(isinstance(entries, list) and len(entries) == 1 and isinstance(entries[0], dict),
            '归档内容发生变化，未找到唯一分发记录')
    entry = entries[0]
    event = entry.get('uploadEvent')
    require(entry.get('destination') == 'upload' and entry.get('uploadDestination') == 'App Store'
            and entry.get('task') == 'distribute' and str(entry.get('adamId')) == '6853138454'
            and entry.get('teamID') == info['ApplicationProperties']['Team'] == '4669854YF9'
            and str(entry.get('uploadedBuildNumber')) == str(build)
            and isinstance(event, dict) and not event.get('errors')
            and event.get('state') in ('success', 'succeeded', 'warnings'),
            '归档分发记录与本次上传不一致')
    return archive_digest(archive, original_info=plistlib.dumps(info))


def save(path, record):
    tmp = path.with_suffix('.tmp')
    tmp.write_text(json.dumps(record, indent=2, ensure_ascii=False) + '\n')
    tmp.replace(path)


def xcode(log, *args, cwd=None):
    print('Xcode 日志：', log, flush=True)
    with log.open('x') as stream:
        subprocess.run(['xcodebuild', *args], cwd=cwd, stdout=stream, stderr=subprocess.STDOUT, check=True)


def create_archive(path, archive, record):
    require(not archive.exists(), '归档已存在')
    path.parent.mkdir(mode=0o700)
    with tempfile.TemporaryDirectory() as tmp:
        src = Path(tmp) / 'src'
        git('worktree', 'add', '--detach', src, record['client'])
        try:
            xcode(path.parent / 'archive.log', '-project', 'DunDun.xcodeproj', '-scheme', 'DunDun',
                  '-configuration', 'Release', '-destination', 'generic/platform=iOS', '-derivedDataPath',
                  Path(tmp) / 'derived', '-archivePath', archive, '-allowProvisioningUpdates',
                  f"CURRENT_PROJECT_VERSION={record['build']}", 'archive', cwd=src)
        finally:
            git('worktree', 'remove', src)
    record['archiveSHA256'] = verify_archive(archive, record['version'], record['build'])
    record['upload'] = 'archived'
    save(path, record)
    print('已归档，尚未上传：', path)


def upload(path, archive, record):
    require(record['upload'] == 'archived', '禁止重复上传，请先到 Apple 核实已有上传状态')
    options = plistlib.loads(Path('scripts/TestFlight.plist').read_bytes())
    options['manageAppVersionAndBuildNumber'] = False
    require(options['destination'] == 'upload' and not options.get('testFlightInternalTestingOnly'),
            '上传模板异常')
    config = path.parent / 'Upload.plist'
    config.write_bytes(plistlib.dumps(options))
    require(current_main() == record['client'], '归档后主线发生变化')
    # Persist before starting: interruption or ambiguous network results must not auto-retry.
    record['upload'] = 'unknown'
    save(path, record)
    log = path.parent / 'upload.log'
    xcode(log, '-exportArchive', '-archivePath', archive, '-exportOptionsPlist', config,
          '-exportPath', path.parent / 'Upload', '-allowProvisioningUpdates')
    require('Upload succeeded.' in log.read_text(), '未识别到上传成功凭据，请核实 Apple 状态')
    record['upload'] = 'uploaded'
    save(path, record)
    print('已上传，等待 Apple 处理；尚未确认分发')


def publish_tag(name, sha):
    ref = 'refs/tags/' + name
    local = git('tag', '--list', name)
    if local:
        require(git('cat-file', '-t', ref) == 'tag' and git('rev-parse', ref + '^{}') == sha,
                '本地标签冲突，拒绝覆盖')
    remote = git('ls-remote', 'origin', ref, ref + '^{}')
    if not remote:
        if not local:
            git('tag', '-a', name, sha, '-m', 'TestFlight ' + name.removeprefix('tf/'))
            local = name
        git('push', 'origin', ref + ':' + ref)
        remote = git('ls-remote', 'origin', ref, ref + '^{}')
    require(sha + '\t' + ref + '^{}' in remote.splitlines(), '远端标签冲突或非附注标签，拒绝覆盖')
    if not local:
        git('fetch', 'origin', ref + ':' + ref)
    print(f'已核实远端 {name} → {sha}')


def load_record(path, archive, version, build):
    record = json.loads(path.read_text())
    require((record['version'], record['build']) == (version, build), '记录与构建号不符')
    sha = record['client']
    require(re.fullmatch('[a-f0-9]{40}', sha) and version_at(sha) == version, '记录的客户端版本不符')
    digest = verify_archive(archive, version, build)
    # Build 6 predates archive fingerprints; require its original processed record and upload log.
    legacy = (version, build, sha) == ('1.0', 6, 'e82c68bb789f605a03c843909fb09b7d0be50511')
    if legacy and 'archiveSHA256' not in record:
        require(record['upload'] == 'processed' and record['server'] == sha
                and 'Upload succeeded.' in (path.parent / 'upload.log').read_text(), '历史发布证据不足')
    else:
        if digest != record['archiveSHA256'] and record['upload'] in ('uploaded', 'processed'):
            digest = digest_before_distribution(archive, build)
        require(record['archiveSHA256'] == digest, '归档内容发生变化')
    return record


def finalize(path, archive, version, build):
    record = load_record(path, archive, version, build)
    require(record['upload'] in ('uploaded', 'processed'), '没有确认上传成功的记录')
    sha = record['client']
    git('merge-base', '--is-ancestor', sha, 'origin/main')
    check_ci(sha)
    publish_tag(f'tf/{version}-{build}', sha)
    if record['upload'] != 'processed':
        record['upload'] = 'processed'
        save(path, record)


def release(args, root):
    if args.action == 'tag':
        require(args.build > 0, '构建号必须为正整数')
        version = args.processed
        require(re.fullmatch(VERSION, version), '请输入 Apple 已处理的版本，如 1.0')
    else:
        sha = current_main()
        version = version_at(sha)
        tagged = latest_tag(version)
        if args.action in ('archive', 'upload'):
            require(args.build > args.apple_latest >= tagged, '构建号已使用或 Apple 最新号与标签冲突')
        ci = check_ci(sha)
        print(f'{version} · main {sha}\nCI: {ci}', flush=True)
        files = check_server(args.ssh)
        if args.action == 'check':
            if tagged:
                ref = f'tf/{version}-{tagged}'
                print(f'自 {ref} 以来：')
                print(git('log', '--first-parent', '--oneline', ref + '..' + sha) or '无新增提交')
            print('建议构建号（需核对 Apple）：', next_build(root, version, tagged, args.apple_latest))
            return
    build = args.build
    path = root / f'Distribution-{version}-{build}' / 'release.json'
    archive = root / f'DunDun-{version}-{build}.xcarchive'
    if args.action == 'archive':
        require(build >= next_build(root, version, tagged, args.apple_latest), '本地已有该号或更高号')
        create_archive(path, archive, dict(version=version, build=build, client=sha, ci=ci,
                                           serverFiles=files, deviceTest='pending'))
    elif args.action == 'upload':
        record = load_record(path, archive, version, build)
        require(record['client'] == sha and record['serverFiles'] == files, '候选已变化，需重新归档')
        upload(path, archive, record)
    else:
        finalize(path, archive, version, build)


def main():
    require(Path('.git').exists(), '请在仓库根目录运行')
    base = Path(git('rev-parse', '--git-common-dir')).resolve().parent / '.build'
    parser = argparse.ArgumentParser(description=__doc__)
    commands = parser.add_subparsers(dest='action')
    for action in ('check', 'archive', 'upload', 'tag'):
        command = commands.add_parser(action)
        if action != 'check':
            command.add_argument('build', type=int)
        if action == 'tag':
            command.add_argument('--processed', required=True, metavar='VERSION',
                                 help='确认 Apple 已处理此版本与构建号')
        else:
            command.add_argument('--ssh', default=str(base / 'ecs'), help='SSH 别名或包装脚本路径')
            command.add_argument('--apple-latest', type=int, required=action != 'check')
    args = parser.parse_args(sys.argv[1:] or ['check'])
    root = base / 'testflight'
    if args.action == 'check':
        release(args, root)
        return
    root.mkdir(mode=0o700, parents=True, exist_ok=True)
    with (root / '.release.lock').open('a') as lock:
        fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        release(args, root)


if __name__ == '__main__':
    try:
        main()
    except (OSError, ValueError, KeyError, subprocess.SubprocessError) as error:
        sys.exit(f'发布已停止：{error}')
