"""Build a reproducible installer bundle from a tag and pinned component commits."""
import argparse
import gzip
import hashlib
import io
import json
import posixpath
from pathlib import Path, PurePosixPath
import re
import subprocess
import tarfile
import urllib.request

REPOSITORIES = {kind: f'lottman/Remnacust-{kind}' for kind in ('panel', 'node', 'core')}
PREFIXES = {'panel': ('panel/', 'subscription-page/', 'images/'),
            'node': ('node/',), 'core': ('xray/', 'editor/', 'vendor/olcrtc/', 'vendor/utls/', 'upstream-security/')}
NODE_OPTIMIZER = 'panel/frontend/src/shared/ui/forms/nodes/base-node-form/node-optimizer.sh'
COMPONENT_FILES = {'panel': {'docs/COMPATIBILITY.md'}, 'node': {'scripts/test-node-startup.sh'}}


def validate_core_sources(files):
    for line in files.get('xray/go.mod', b'').decode('utf-8').splitlines():
        replacement = re.search(r'=>\s*(\S+)', line.split('//', 1)[0])
        if not replacement:
            continue
        target = replacement.group(1).strip('"')
        if target.startswith('/') or re.match(r'^[A-Za-z]:[/\\]', target):
            raise ValueError('Absolute local Core replacement: ' + target)
        if target.startswith(('./', '../')):
            directory = posixpath.normpath(posixpath.join('xray', target))
            if directory == '..' or directory.startswith('../') or directory + '/go.mod' not in files:
                raise ValueError('Missing local Core replacement: ' + directory)
    prefix = 'vendor/utls/'
    sources = {name[len(prefix):]: data for name, data in files.items() if name.startswith(prefix)}
    if not sources:
        return
    if 'REMNACUST-PATCH.json' not in sources:
        raise ValueError('Missing uTLS patch manifest')
    metadata = json.loads(sources['REMNACUST-PATCH.json'])
    if metadata.get('module') != 'github.com/refraction-networking/utls':
        raise ValueError('Invalid uTLS patch module')
    upstream, patched = metadata.get('upstreamFiles'), metadata.get('patchedFiles')
    if not isinstance(upstream, dict) or not upstream or not isinstance(patched, dict):
        raise ValueError('Invalid uTLS source inventory')
    expected = {**upstream, **patched}
    extras = {'REMNACUST-PATCH.json', 'certificate-decompression.patch', 'remnacust_certificate_compression_test.go'}
    if not {'go.mod', 'LICENSE'} <= expected.keys() or set(sources) != set(expected) | extras:
        raise ValueError('uTLS source inventory differs from the reviewed subset')
    for name, checksum in {**expected, 'certificate-decompression.patch': metadata.get('patchSha256')}.items():
        if not isinstance(checksum, str) or not re.fullmatch(r'[a-f0-9]{64}', checksum):
            raise ValueError('Invalid uTLS source checksum: ' + name)
        if hashlib.sha256(sources[name]).hexdigest() != checksum:
            raise ValueError('uTLS integrity mismatch: ' + name)


def read_archive(data, strip_root=False):
    files = {}
    with tarfile.open(fileobj=io.BytesIO(data), mode='r:*') as archive:
        members = archive.getmembers()
        total = sum(m.size for m in members)
        if total > 768 * 1024 * 1024 or len(members) > 30000:
            raise ValueError('Source archive is too large')
        for member in members:
            path = PurePosixPath(member.name)
            if path.is_absolute() or '..' in path.parts or '\\' in member.name:
                raise ValueError('Unsafe source path: ' + member.name)
            if member.isdir():
                continue
            if not member.isfile():
                raise ValueError('Source archive contains a link or special file: ' + member.name)
            parts = path.parts[1:] if strip_root else path.parts
            if not parts:
                raise ValueError('Missing source path')
            name = '/'.join(parts)
            if name in files:
                raise ValueError('Duplicate source path: ' + name)
            files[name] = archive.extractfile(member).read()
    return files


def validate_core_catalog(files, versions):
    panel_version = tuple(int(part) for part in versions['panel'].split('-')[0].split('.'))
    if panel_version < (1, 1, 7, 39):
        return
    name = 'panel/backend/src/modules/core-management/core-releases.json'
    catalog = json.loads(files[name])
    lock = json.loads(files['component-sources.json'])
    if not catalog or catalog[0]['build'] != versions['core'] or catalog[0].get('sourceCommit') != lock['core']['commit']:
        raise ValueError('Default core catalog does not match the pinned latest core')
    ids = set()
    for release in catalog:
        if release['id'] in ids or not re.fullmatch(r'\d+\.\d+\.\d+', release['build']):
            raise ValueError('Invalid default core catalog entry')
        ids.add(release['id'])
        if set(release['artifacts']) != {'amd64', 'arm64'}:
            raise ValueError('Default core catalog must provide both architectures')
        for arch, artifact in release['artifacts'].items():
            expected = f'https://github.com/lottman/Remnacust-core/releases/download/v{release["build"]}/remnacust-core-{release["build"]}-linux-{arch}'
            if artifact['url'] != expected or not re.fullmatch(r'[a-f0-9]{64}', artifact['sha256']):
                raise ValueError('Default core catalog requires public pinned files and SHA256')


def git_files(directory, revision):
    return read_archive(subprocess.check_output(
        ['git', '-c', 'core.autocrlf=false', '-c', 'core.eol=lf',
         'archive', '--format=tar', revision], cwd=directory))


def component_files(kind, commit, local_sources):
    if local_sources:
        directory = local_sources / f'Remnacust-{kind}'
        resolved = subprocess.check_output(['git', 'rev-parse', commit+'^{commit}'], cwd=directory, text=True).strip()
        if resolved != commit:
            raise ValueError('Component commit does not match lock')
        return git_files(directory, commit)
    url = f'https://codeload.github.com/{REPOSITORIES[kind]}/tar.gz/{commit}'
    request = urllib.request.Request(url, headers={'User-Agent': 'Remnacust-source-release'})
    with urllib.request.urlopen(request, timeout=180) as response:
        if not response.url.startswith('https://codeload.github.com/'):
            raise ValueError('Unexpected component download location')
        data = response.read(256 * 1024 * 1024 + 1)
        if len(data) > 256 * 1024 * 1024:
            raise ValueError('Component download is too large')
    return read_archive(data, strip_root=True)


def validate(files, version, versions):
    namespace = {'__name__': 'release_helper_bundle'}
    exec(compile(files['installer/helper_bundle.py'], 'installer/helper_bundle.py', 'exec'), namespace)
    raw_contract = files['installer/helper-contract.json']
    helpers = {name: files[name if name in {'LICENSE', 'NOTICE.md'} else 'installer/' + name]
               for name in namespace['manifest'](raw_contract)['files']}
    if namespace['validate'](files['installer/installer.sh'], raw_contract, helpers)['version'] != version:
        raise ValueError('Installer helper version mismatch')
    if namespace['embedded'](files['installer/installer.sh']) is None:
        raise ValueError('Release installer must carry offline helpers')
    for name, data in files.items():
        path = PurePosixPath(name)
        if any(p in {'.private', '.playwright-cli', 'playwright-report', 'test-results', '.superdesign'}
               or p.startswith('.audit-')
               or (p.startswith('audit-') and ('.' not in p or p.endswith(('.json', '.log'))))
               for p in path.parts):
            raise ValueError('Development artifact in source: ' + name)
        if path.name in {'.backup-key', 'backup-password.txt'} or path.suffix in {'.log', '.tmp', '.bak', '.pyc', '.orig', '.rej'} or path.name.endswith('~'):
            raise ValueError('Private or temporary file in source: ' + name)
        if path.name.startswith('.env') and path.name not in {'.env.sample', '.env.example'}:
            raise ValueError('Working environment in source: ' + name)
        if any(p in {'.git', 'node_modules', 'dist', 'coverage', '__pycache__', '.cache'} for p in path.parts):
            raise ValueError('Runtime or build output in source: ' + name)
        code_root = path.parts[:3] in {('panel', 'backend', 'src'), ('panel', 'backend', 'libs'), ('panel', 'frontend', 'src')} or path.parts[:2] in {('node', 'src'), ('node', 'libs')} or path.parts[:5] == ('panel', 'frontend', 'vendor', 'backend-contract', 'build')
        if not code_root and any(p in {'dumps', 'backups', 'release'} for p in path.parts):
            raise ValueError('Runtime data in source: ' + name)
        if path.suffix == '.sh' and b'\r' in data:
            raise ValueError('Shell script requires LF: ' + name)
    for folder in ['panel/backend', 'panel/frontend', 'node', 'subscription-page/backend', 'subscription-page/frontend']:
        expected = versions['node' if folder == 'node' else 'panel']
        if json.loads(files[folder+'/package.json']).get('version') != expected:
            raise ValueError('Package version mismatch: ' + folder)
    if files['VERSION'].decode().strip() != version:
        raise ValueError('Installer version mismatch')
    core = files['xray/core/core.go'].decode()
    numbers = [re.search(rf'Version_{axis}\s+byte\s*=\s*(\d+)', core) for axis in 'xyz']
    if not all(numbers) or '.'.join(m.group(1) for m in numbers) != versions['core'].split('-')[0]:
        raise ValueError('Core version mismatch')
    for name in ['installer/installer.sh', 'installer/runtime.py', 'installer/database.cjs', 'installer/marzban.py',
                 'panel/Dockerfile', 'panel/backend/.env.sample', 'node/docker/Dockerfile', 'scripts/test-node-startup.sh', 'xray/LICENSE', 'LICENSE', 'NOTICE.md', 'docs/COMPATIBILITY.md']:
        if name not in files:
            raise ValueError('Missing release source: ' + name)
    compatibility = files['docs/COMPATIBILITY.md'].decode('utf-8')
    for kind, label in [('panel', 'Backend и frontend'), ('node', 'Агент ноды'), ('core', 'Ядро')]:
        rows = re.findall(r'^\|\s*' + re.escape(label) + r'\s*\|\s*(\d+\.\d+\.\d+(?:\.\d+)?)(?:-remnacust)?\s*\|', compatibility, re.M)
        if len(rows) != 1 or rows[0] != versions[kind].split('-')[0]:
            raise ValueError('Compatibility table version mismatch: ' + kind)
    name = 'node/docker/remnacust-core.tar.gz'
    digest = files[name+'.sha256'].decode().split()[0]
    if hashlib.sha256(files[name]).hexdigest() != digest:
        raise ValueError('Bundled node core checksum mismatch')
    validate_core_sources(files)
    validate_core_catalog(files, versions)


def package(root, tag, local_sources=None, check=False):
    if not re.fullmatch(r'v\d+\.\d+\.\d+(?:-[A-Za-z0-9]+(?:[.-][A-Za-z0-9]+)*)?', tag):
        raise ValueError('Use a vMAJOR.MINOR.PATCH tag')
    own = git_files(root, 'refs/tags/'+tag)
    lock = json.loads(own['component-sources.json'])
    if set(lock) != set(REPOSITORIES):
        raise ValueError('Component lock must name panel, node and core')
    files = dict(own)
    versions = {}
    for kind in REPOSITORIES:
        entry = lock[kind]
        if entry.get('repository') != REPOSITORIES[kind] or not re.fullmatch(r'[0-9a-f]{40}', entry.get('commit', '')):
            raise ValueError('Invalid pinned repository or commit: ' + kind)
        component_version = entry.get('version', tag[1:])
        version_pattern = r'\d+\.\d+\.\d+' + (r'(?:\.\d+)?' if kind == 'panel' else '') + r'(?:-[A-Za-z0-9]+(?:[.-][A-Za-z0-9]+)*)?'
        if not isinstance(component_version, str) or not re.fullmatch(version_pattern, component_version):
            raise ValueError('Invalid pinned version: ' + kind)
        versions[kind] = component_version
        source = component_files(kind, entry['commit'], local_sources)
        if source['VERSION'].decode().strip() != component_version:
            raise ValueError('Component VERSION mismatch: ' + kind)
        for name, data in source.items():
            if name.startswith(PREFIXES[kind]) or name in COMPONENT_FILES.get(kind, ()):
                if name in files:
                    raise ValueError('Overlapping source: ' + name)
                files[name] = data
    optimizer = files.get(NODE_OPTIMIZER, b'').rstrip(b'\n')
    if not optimizer:
        raise ValueError('Missing release source: ' + NODE_OPTIMIZER)
    if b"<<'REMNACUST_NODE_OPTIMIZER'\n" + optimizer + b'\nREMNACUST_NODE_OPTIMIZER\n' not in files['installer/installer.sh']:
        raise ValueError('Installer node optimizer differs from the pinned panel script')
    if b'\r' in files['installer/installer.sh']:
        raise ValueError('Shell script requires LF: installer/installer.sh')
    helper_namespace = {'__name__': 'release_helper_bundle'}
    exec(compile(files['installer/helper_bundle.py'], 'installer/helper_bundle.py', 'exec'), helper_namespace)
    contract = files['installer/helper-contract.json']
    helpers = {name: files[name if name in {'LICENSE', 'NOTICE.md'} else 'installer/' + name]
               for name in helper_namespace['manifest'](contract)['files']}
    files['installer/installer.sh'] = helper_namespace['render'](files['installer/installer.sh'], contract, helpers)
    validate(files, tag[1:], versions)
    if check:
        print(f'PASS {tag}: {len(files)} pinned source files, versions and archive paths')
        return None
    destination = root / 'release'
    destination.mkdir(exist_ok=True)
    name = f'remnacust-source-{tag}.tar.gz'
    with (destination/name).open('wb') as stream, gzip.GzipFile(fileobj=stream, filename='', mtime=0, mode='wb') as zipped, tarfile.open(fileobj=zipped, mode='w') as archive:
        for filename, data in sorted(files.items()):
            member = tarfile.TarInfo(filename)
            member.size, member.mode, member.mtime = len(data), (0o755 if filename.endswith('.sh') else 0o644), 0
            archive.addfile(member, io.BytesIO(data))
    (destination/'installer.sh').write_bytes(files['installer/installer.sh'])
    public_files = [name, 'installer.sh']
    if 'Install.sh' in files:
        (destination/'Install.sh').write_bytes(files['Install.sh'])
        public_files.append('Install.sh')
    checksums = ''.join(f'{hashlib.sha256((destination/f).read_bytes()).hexdigest()}  {f}\n' for f in public_files)
    (destination/'SHA256SUMS').write_text(checksums, encoding='utf-8', newline='\n')
    print(f'PASS {tag}: {len(files)} pinned source files; release assets in {destination}')
    return destination


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--check', action='store_true')
    parser.add_argument('--local-sources', type=Path)
    parser.add_argument('tag')
    args = parser.parse_args()
    package(Path(__file__).resolve().parents[1], args.tag, args.local_sources, args.check)
