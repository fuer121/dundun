"""Generate the device build with Apple sign-in and optional WeChat OpenSDK."""
import hashlib
import json
from pathlib import Path
import re
import subprocess
import sys
from urllib.parse import urlsplit
from zipfile import ZipFile

root = Path(__file__).resolve().parents[1]
spec = root / 'Account.local.yml'
if sys.argv[1:] == ['--disable']:
    for file in (spec, root/'Phone/Account.entitlements', root/'Phone/Account-Info.plist'):
        file.unlink(missing_ok=True)
    subprocess.run(['xcodegen', 'generate'], cwd=root, check=True)
    sys.exit()
apple_only = len(sys.argv) == 3 and sys.argv[1] == '--apple-only'
if not apple_only and len(sys.argv) != 4:
    sys.exit('Usage: python3 scripts/accounts.py --apple-only https://api.example.org OR scripts/accounts.py API WX_APP_ID UNIVERSAL_LINK')
api = sys.argv[2] if apple_only else sys.argv[1]
if not re.fullmatch(r'https://[a-zA-Z0-9.-]+/?', api):
    sys.exit('Expected HTTPS origin')
info = {'CFBundleVersion': '$(CURRENT_PROJECT_VERSION)', 'CFBundleShortVersionString':'$(MARKETING_VERSION)',
        'AccountURL':api.rstrip('/')}
entitlements = {'com.apple.developer.applesignin':['Default']}
target = {'info': {'path':'Phone/Account-Info.plist', 'properties':info},
          'entitlements': {'path':'Phone/Account.entitlements','properties':entitlements}}
config = {'include':['project.yml'], 'targets':{'DunDun':target}}
if not apple_only:
    app_id, link = sys.argv[2:]
    if not re.fullmatch(r'https://[a-zA-Z0-9.-]+/([a-zA-Z0-9_-]+/)*', link) or not re.fullmatch('wx[a-zA-Z0-9]+', app_id):
        sys.exit('Check WeChat app ID and trailing slash of Universal Link')
    archive = root/'.build/wechat.zip'
    archive.parent.mkdir(exist_ok=True)
    if not archive.exists():
        subprocess.run(['curl','-fsSL','https://dldir1.qq.com/WechatWebDev/opensdk/cocoapods/OpenSDK2.1.0.zip','-o',archive],check=True)
    if hashlib.sha256(archive.read_bytes()).hexdigest() != 'f31f598d47543c4744efde6eedbefa7362a8caf065656062501354bec2b7e454':
        sys.exit('Invalid SDK checksum')
    with ZipFile(archive) as package:
        package.extractall(root/'.build/tencent')
    sdk = '"$(SRCROOT)/.build/tencent/OpenSDK2.1.0"'
    info.update({'WeChatID':app_id, 'WeChatLink':link,
                 'CFBundleURLTypes':[{'CFBundleURLSchemes':[app_id]}],
                 'LSApplicationQueriesSchemes':['weixin','weixinULAPI','weixinURLParamsAPI']})
    entitlements['com.apple.developer.associated-domains'] = ['applinks:'+urlsplit(link).hostname]
    target['settings'] = {'base': {
            'SWIFT_OBJC_BRIDGING_HEADER':'Phone/WechatBridge.h',
            'SWIFT_ACTIVE_COMPILATION_CONDITIONS':'$(inherited) WECHAT',
            'HEADER_SEARCH_PATHS':'$(inherited) '+sdk,
            'LIBRARY_SEARCH_PATHS[sdk=iphoneos*]':'$(inherited) '+sdk,
            'OTHER_LDFLAGS[sdk=iphoneos*]':'$(inherited) -ObjC -lWechatOpenSDK -lz -lsqlite3 -lc++ -framework WebKit -framework Security -framework CoreGraphics'
    }}
spec.write_text(json.dumps(config, indent=2))
subprocess.run(['xcodegen','generate','--spec',spec],cwd=root,check=True)
