"""Offline regression checks for the split-repository source release."""
import ast
import hashlib
import importlib.util
import json
from pathlib import Path
import subprocess
import tempfile
import unittest

spec=importlib.util.spec_from_file_location('package_release',Path(__file__).resolve().parents[1]/'scripts/package-source-release.py')
module=importlib.util.module_from_spec(spec);spec.loader.exec_module(module)
helper_spec=importlib.util.spec_from_file_location('helper_bundle',Path(__file__).resolve().parents[1]/'installer/helper_bundle.py')
helpers=importlib.util.module_from_spec(helper_spec);helper_spec.loader.exec_module(helpers)

def fixture_helpers(root):
    directory=root/'installer';directory.mkdir(parents=True,exist_ok=True)
    for name in helpers.FILES:
        path=root/name if name in {'LICENSE','NOTICE.md'} else directory/name
        if not path.exists():path.write_bytes(b'fixture\n')
    (directory/'helper_bundle.py').write_bytes(Path(helper_spec.origin).read_bytes())
    (directory/'installer.sh').write_bytes(b"#!/usr/bin/env bash\nHELPER_BUNDLE_SHA256='"+b'0'*64+b"'\n# fixture\nbash -s -- auto <<'REMNACUST_NODE_OPTIMIZER'\nexit 0\nREMNACUST_NODE_OPTIMIZER\nexit 0\n")
    helpers.sync(root)
    entry,raw,files=helpers.source_bundle(root)
    (directory/'installer.sh').write_bytes(helpers.render(entry,raw,files))

class ReleaseTests(unittest.TestCase):
    def setUp(self):
        self.temp=tempfile.TemporaryDirectory();self.parent=Path(self.temp.name)
        self.root=self.parent/'Remnacust-installer';self.root.mkdir()
        self.lock={}
        for kind in module.REPOSITORIES:
            directory=self.parent/('Remnacust-'+kind);directory.mkdir()
            files={'VERSION':'1.1.1\n'}
            if kind=='panel':
                files.update({p+'/package.json':'{"version":"1.1.1"}' for p in ['panel/frontend','panel/backend','subscription-page/frontend','subscription-page/backend']})
                files[module.NODE_OPTIMIZER]='exit 0\n'
                files.update({'panel/Dockerfile':'FROM scratch\n','panel/backend/.env.sample':'SAMPLE=example\n',
                              'docs/COMPATIBILITY.md':'| Backend и frontend | 1.1.1 | fixture |\n| Агент ноды | 1.1.1-remnacust | fixture |\n| Ядро | 1.1.1 | fixture |\n'})
            elif kind=='node':
                files.update({'node/package.json':'{"version":"1.1.1"}','node/docker/Dockerfile':'FROM scratch\n','node/docker/remnacust-core.tar.gz':'fixture','node/docker/remnacust-core.tar.gz.sha256':hashlib.sha256(b'fixture').hexdigest()+'  remnacust-core.tar.gz\n','scripts/test-node-startup.sh':'#!/usr/bin/env bash\nexit 0\n'})
            else:
                files.update({'xray/core/core.go':'package core\nvar (Version_x byte = 1; Version_y byte = 1; Version_z byte = 1)\n','xray/LICENSE':'fixture license\n'})
            self.write(directory,files);self.init(directory)
            self.lock[kind]={'repository':module.REPOSITORIES[kind],'commit':self.git(directory,'rev-parse','HEAD').strip()}
        own={'VERSION':'1.1.1\n','LICENSE':'fixture license\n','NOTICE.md':'fixture notice\n','component-sources.json':json.dumps(self.lock),**{'installer/'+p:'fixture\n' for p in ['installer.sh','runtime.py','database.cjs','marzban.py']}}
        self.write(self.root,own);fixture_helpers(self.root)
        self.expected_entry=(self.root/'installer/installer.sh').read_bytes()
        self.init(self.root);self.git(self.root,'tag','v1.1.1')
    def tearDown(self):self.temp.cleanup()
    def write(self,root,files):
        for name,data in files.items():
            path=root/name;path.parent.mkdir(parents=True,exist_ok=True);path.write_text(data,encoding='utf-8',newline='\n')
    def git(self,root,*args):return subprocess.check_output(['git',*args],cwd=root,text=True,stderr=subprocess.DEVNULL)
    def init(self,root):
        self.git(root,'init','-b','main');self.git(root,'config','core.autocrlf','false');self.git(root,'config','user.name','Release fixture');self.git(root,'config','user.email','fixture@example.invalid')
        self.git(root,'add','-f','.');self.git(root,'commit','-m','Fixture')
    def retag(self):
        self.git(self.root,'add','-f','.');self.git(self.root,'commit','-m','Changed fixture');self.git(self.root,'tag','-f','v1.1.1')
    def pin_core(self,files):
        directory=self.parent/'Remnacust-core'
        self.write(directory,files)
        self.git(directory,'add','-f','.');self.git(directory,'commit','-m','Core local dependency fixture')
        self.lock['core']['commit']=self.git(directory,'rev-parse','HEAD').strip()
        self.write(self.root,{'component-sources.json':json.dumps(self.lock)});self.retag()
    def utls_fixture(self):
        sources={'go.mod':'module github.com/refraction-networking/utls\n','LICENSE':'fixture license\n',
                 'handshake_client.go':'package tls\n','dicttls/alerts.go':'package dicttls\n'}
        digest=lambda data:hashlib.sha256(data.encode()).hexdigest()
        metadata={'module':'github.com/refraction-networking/utls',
                  'upstreamFiles':{name:digest(data) for name,data in sources.items()},
                  'patchedFiles':{'handshake_client.go':digest(sources['handshake_client.go'])},
                  'patchSha256':digest('fixture patch\n')}
        metadata['upstreamFiles']['handshake_client.go']=digest('package original\n')
        sources.update({'REMNACUST-PATCH.json':json.dumps(metadata)+'\n',
                        'certificate-decompression.patch':'fixture patch\n',
                        'remnacust_certificate_compression_test.go':'package tls\n'})
        return {'xray/go.mod':'module github.com/xtls/xray-core\nreplace github.com/refraction-networking/utls => ../vendor/utls\n',
                **{'vendor/utls/'+name:data for name,data in sources.items()}}
    def test_pinned_node_optimizer_must_match_installer(self):
        directory=self.parent/'Remnacust-panel'
        for script,error in [('exit 1\n','optimizer differs'),('','Missing release source')]:
            with self.subTest(script=script):
                self.write(directory,{module.NODE_OPTIMIZER:script})
                self.git(directory,'add','.')
                self.git(directory,'commit','-m','Changed optimizer')
                self.lock['panel']['commit']=self.git(directory,'rev-parse','HEAD').strip()
                self.write(self.root,{'component-sources.json':json.dumps(self.lock)})
                self.retag()
                with self.assertRaisesRegex(ValueError,error):
                    module.package(self.root,'v1.1.1',self.parent,check=True)

    def test_node_image_lifecycle_gate_is_packaged_from_the_exact_pin(self):
        node=self.parent/'Remnacust-node'
        self.write(node,{'scripts/test-node-startup.sh':'#!/usr/bin/env bash\nexit 42\n'})
        destination=module.package(self.root,'v1.1.1',self.parent)
        contents=module.read_archive((destination/'remnacust-source-v1.1.1.tar.gz').read_bytes())
        self.assertEqual(contents['scripts/test-node-startup.sh'],b'#!/usr/bin/env bash\nexit 0\n')
        del contents['scripts/test-node-startup.sh']
        with self.assertRaisesRegex(ValueError,'Missing release source: scripts/test-node-startup.sh'):
            module.validate(contents,'1.1.1',{kind:'1.1.1' for kind in module.REPOSITORIES})
    def test_combined_source_keeps_verified_utls_from_exact_core_pin(self):
        files=self.utls_fixture();self.pin_core(files)
        self.write(self.parent/'Remnacust-core',{'vendor/utls/handshake_client.go':'uncommitted change\n'})
        destination=module.package(self.root,'v1.1.1',self.parent)
        contents=module.read_archive((destination/'remnacust-source-v1.1.1.tar.gz').read_bytes())
        for name,data in files.items():self.assertEqual(contents[name],data.encode())
    def test_combined_source_keeps_security_manifest_and_module_locks_from_exact_core_pin(self):
        locks={'go.mod':'module github.com/xtls/xray-core\n\ngo 1.27.5\n',
               'go.sum':'reviewed security module checksums\n'}
        manifest={'schemaVersion':1,'policy':'official-baseline-with-security-dependency-updates',
                  'upstreamVersion':'v26.11.9','upstreamCommit':'a'*40,
                  'sourceArchiveSha256':'b'*64,'tagSourceArchiveSha256':'c'*64,
                  'configurationSourceSha256':'d'*64,
                  'originalGoModSha256':'e'*64,'originalGoSumSha256':'f'*64,
                  **{field:hashlib.sha256(locks[name].encode()).hexdigest()
                     for name,field in [('go.mod','goModSha256'),('go.sum','goSumSha256')]}}
        files={'upstream-security/'+name:data for name,data in locks.items()}
        files['upstream-security/manifest.json']=json.dumps(manifest,ensure_ascii=False,indent=2)+'\n'
        self.pin_core(files)
        self.write(self.parent/'Remnacust-core',{'upstream-security/go.sum':'uncommitted change\n'})
        destination=module.package(self.root,'v1.1.1',self.parent)
        contents=module.read_archive((destination/'remnacust-source-v1.1.1.tar.gz').read_bytes())
        for name,data in files.items():
            self.assertIn(name,contents.keys())
            self.assertEqual(contents[name],data.encode())
        retained=json.loads(contents['upstream-security/manifest.json'])
        self.assertEqual(contents['upstream-security/manifest.json'],
                         (json.dumps(retained,ensure_ascii=False,indent=2)+'\n').encode())
        for name,field in [('go.mod','goModSha256'),('go.sum','goSumSha256')]:
            self.assertEqual(hashlib.sha256(contents['upstream-security/'+name]).hexdigest(),retained[field])
    def test_missing_local_core_module_is_rejected(self):
        files=self.utls_fixture();del files['vendor/utls/go.mod'];self.pin_core(files)
        with self.assertRaisesRegex(ValueError,'Missing local Core replacement.*vendor/utls'):
            module.package(self.root,'v1.1.1',self.parent,check=True)
    def test_missing_utls_manifest_is_rejected(self):
        files=self.utls_fixture();del files['vendor/utls/REMNACUST-PATCH.json'];self.pin_core(files)
        with self.assertRaisesRegex(ValueError,'Missing uTLS patch manifest'):
            module.package(self.root,'v1.1.1',self.parent,check=True)
    def test_modified_utls_source_is_rejected(self):
        files=self.utls_fixture();files['vendor/utls/handshake_client.go']='package modified\n';self.pin_core(files)
        with self.assertRaisesRegex(ValueError,'uTLS integrity mismatch.*handshake_client.go'):
            module.package(self.root,'v1.1.1',self.parent,check=True)
    def test_incomplete_utls_inventory_is_rejected(self):
        files=self.utls_fixture();del files['vendor/utls/dicttls/alerts.go'];self.pin_core(files)
        with self.assertRaisesRegex(ValueError,'uTLS source inventory'):
            module.package(self.root,'v1.1.1',self.parent,check=True)
    def test_unreviewed_utls_file_is_rejected(self):
        files=self.utls_fixture();files['vendor/utls/unreviewed.go']='package tls\n';self.pin_core(files)
        with self.assertRaisesRegex(ValueError,'uTLS source inventory'):
            module.package(self.root,'v1.1.1',self.parent,check=True)
    def test_modified_utls_patch_is_rejected(self):
        files=self.utls_fixture();files['vendor/utls/certificate-decompression.patch']='modified\n';self.pin_core(files)
        with self.assertRaisesRegex(ValueError,'uTLS integrity mismatch.*certificate-decompression.patch'):
            module.package(self.root,'v1.1.1',self.parent,check=True)
    def test_local_replacement_block_cannot_reference_an_omitted_module(self):
        self.pin_core({'xray/go.mod':'module github.com/xtls/xray-core\nreplace (\n example.invalid/local => ../vendor/missing\n)\n'})
        with self.assertRaisesRegex(ValueError,'Missing local Core replacement.*vendor/missing'):
            module.package(self.root,'v1.1.1',self.parent,check=True)
    def test_pinned_sources_and_reproducible_output(self):
        destination=module.package(self.root,'v1.1.1',self.parent)
        first=(destination/'remnacust-source-v1.1.1.tar.gz').read_bytes()
        module.package(self.root,'v1.1.1',self.parent)
        self.assertEqual(first,(destination/'remnacust-source-v1.1.1.tar.gz').read_bytes())
    def test_untracked_secret_and_local_changes_are_excluded(self):
        self.write(self.root,{'.env':'private','installer/installer.sh':'local change'})
        destination=module.package(self.root,'v1.1.1',self.parent)
        self.assertEqual((destination/'installer.sh').read_bytes(),self.expected_entry)
        self.assertIsNotNone(helpers.embedded(self.expected_entry))
    def test_panel_compatibility_is_copied_from_exact_pin(self):
        expected=module.component_files('panel',self.lock['panel']['commit'],self.parent)['docs/COMPATIBILITY.md']
        self.write(self.parent/'Remnacust-panel',{'docs/COMPATIBILITY.md':'uncommitted change\n'})
        destination=module.package(self.root,'v1.1.1',self.parent)
        contents=module.read_archive((destination/'remnacust-source-v1.1.1.tar.gz').read_bytes())
        self.assertEqual(contents['docs/COMPATIBILITY.md'],expected)
    def test_missing_compatibility_is_rejected_before_build(self):
        directory=self.parent/'Remnacust-panel'
        self.git(directory,'rm','docs/COMPATIBILITY.md');self.git(directory,'commit','-m','Missing compatibility fixture')
        self.lock['panel']['commit']=self.git(directory,'rev-parse','HEAD').strip()
        self.write(self.root,{'component-sources.json':json.dumps(self.lock)});self.retag()
        with self.assertRaisesRegex(ValueError,'Missing release source: docs/COMPATIBILITY.md'):
            module.package(self.root,'v1.1.1',self.parent)
    def test_stale_compatibility_is_rejected(self):
        directory=self.parent/'Remnacust-panel'
        current=(directory/'docs/COMPATIBILITY.md').read_text(encoding='utf-8')
        self.write(directory,{'docs/COMPATIBILITY.md':current.replace('1.1.1-remnacust','1.1.0-remnacust')})
        self.git(directory,'add','.');self.git(directory,'commit','-m','Stale compatibility fixture')
        self.lock['panel']['commit']=self.git(directory,'rev-parse','HEAD').strip()
        self.write(self.root,{'component-sources.json':json.dumps(self.lock)});self.retag()
        with self.assertRaisesRegex(ValueError,'Compatibility table version mismatch: node'):
            module.package(self.root,'v1.1.1',self.parent)
    def test_committed_environment_is_rejected(self):
        self.write(self.root,{'.env':'private'});self.retag()
        with self.assertRaisesRegex(ValueError,'Working environment'):module.package(self.root,'v1.1.1',self.parent)
    def test_wrong_version_is_rejected(self):
        self.write(self.root,{'VERSION':'1.1.2\n'});self.retag()
        with self.assertRaisesRegex(ValueError,'version mismatch'):module.package(self.root,'v1.1.1',self.parent)
    def test_unexpected_repository_is_rejected(self):
        self.lock['panel']['repository']='other/unsafe';self.write(self.root,{'component-sources.json':json.dumps(self.lock)});self.retag()
        with self.assertRaisesRegex(ValueError,'Invalid pinned'):module.package(self.root,'v1.1.1',self.parent)
    def test_runtime_data_is_rejected(self):
        self.write(self.root,{'backups/database.dump':'fixture'});self.retag()
        with self.assertRaisesRegex(ValueError,'Runtime data'):module.package(self.root,'v1.1.1',self.parent)
    def test_backup_api_contract_is_source_code(self):
        self.write(self.root,{'panel/frontend/vendor/backend-contract/build/backend/commands/backups/create-backup.command.d.ts':'export declare class CreateBackup {}\n'})
        self.retag()
        module.package(self.root,'v1.1.1',self.parent,check=True)
    def test_private_and_development_files_are_rejected(self):
        files=module.git_files(self.root,'HEAD')
        versions={kind:'1.1.1' for kind in module.REPOSITORIES}
        for kind, entry in self.lock.items():
            for name, data in module.component_files(kind,entry['commit'],self.parent).items():
                if name.startswith(module.PREFIXES[kind]) or name in module.COMPONENT_FILES.get(kind,()):files[name]=data
        for name in ['.private/review.md','.playwright-cli/page.yml','playwright-report/index.html',
                     'test-results/result.json','panel/frontend/.audit-preview.tsx',
                     'panel/frontend/.superdesign/resume.json','audit-review/report.md',
                     'panel/frontend/audit-current.json','installer/debug.log','installer/failed.tmp',
                     'installer/runtime.pyc','installer/runtime.py.bak','installer/runtime.py.orig',
                     'installer/runtime.py.rej','installer/runtime.py~',
                     'installer/backup-password.txt','installer/.backup-key']:
            with self.subTest(path=name):
                with self.assertRaisesRegex(ValueError,'artifact|Private or temporary'):
                    module.validate({**files,name:b'fixture'},'1.1.1',versions)
        files['panel/backend/src/modules/backups/backup.service.ts']=b'export class Backup {}'
        files['panel/frontend/i18n-tools/audit-ui-strings.mjs']=b'export {}'
        module.validate(files,'1.1.1',versions)
    def test_windows_checkout_preferences_do_not_change_release_bytes(self):
        self.write(self.root,{'.gitattributes':'* text=auto\n*.sh text eol=lf\n'})
        self.git(self.root,'config','core.eol','crlf');self.retag()
        destination=module.package(self.root,'v1.1.1',self.parent)
        contents=module.read_archive((destination/'remnacust-source-v1.1.1.tar.gz').read_bytes())
        self.assertEqual(contents['NOTICE.md'],b'fixture notice\n')
    def test_installer_patch_keeps_pinned_application_versions(self):
        for entry in self.lock.values():entry['version']='1.1.1'
        self.write(self.root,{'VERSION':'1.1.2\n','component-sources.json':json.dumps(self.lock)})
        fixture_helpers(self.root)
        self.retag();self.git(self.root,'tag','v1.1.2')
        module.package(self.root,'v1.1.2',self.parent,check=True)
    def test_incorrect_pinned_version_is_rejected(self):
        self.lock['node']['version']='1.1.0';self.write(self.root,{'component-sources.json':json.dumps(self.lock)});self.retag()
        with self.assertRaisesRegex(ValueError,'Component VERSION mismatch'):module.package(self.root,'v1.1.1',self.parent)

    def test_panel_four_part_version_is_preserved(self):
        directory=self.parent/'Remnacust-panel'
        files={'VERSION':'1.1.7.1\n', **{p+'/package.json':'{"version":"1.1.7.1"}' for p in ['panel/frontend','panel/backend','subscription-page/frontend','subscription-page/backend']},
               'docs/COMPATIBILITY.md':'| Backend и frontend | 1.1.7.1 | fixture |\n| Агент ноды | 1.1.1-remnacust | fixture |\n| Ядро | 1.1.1 | fixture |\n'}
        self.write(directory,files);self.git(directory,'add','.');self.git(directory,'commit','-m','Panel patch')
        self.lock['panel'].update(version='1.1.7.1',commit=self.git(directory,'rev-parse','HEAD').strip())
        self.write(self.root,{'component-sources.json':json.dumps(self.lock)});self.retag()
        module.package(self.root,'v1.1.1',self.parent,check=True)

    def test_node_four_part_version_is_rejected(self):
        self.lock['node']['version']='1.1.7.1'
        self.write(self.root,{'component-sources.json':json.dumps(self.lock)});self.retag()
        with self.assertRaisesRegex(ValueError,'Invalid pinned version: node'):module.package(self.root,'v1.1.1',self.parent)

class RuntimeFilesTests(unittest.TestCase):
    def setUp(self):
        self.temp=tempfile.TemporaryDirectory();self.root=Path(self.temp.name)
        tree=ast.parse((Path(__file__).resolve().parents[1]/'scripts/package-docker-release.py').read_text(encoding='utf-8'))
        function=next(node for node in tree.body if isinstance(node,ast.FunctionDef) and node.name=='runtime_files')
        scope={'importlib':importlib};exec(compile(ast.Module(body=[function],type_ignores=[]),'runtime_files','exec'),scope)
        self.read_files=scope['runtime_files']
        self.names=['VERSION','component-sources.json','images.json','LICENSE','NOTICE.md','panel/backend/.env.sample']
        self.names+=['installer/'+name for name in ['installer.sh','helper-contract.json','README.md']+list(n for n in helpers.FILES if n not in {'LICENSE','NOTICE.md'})]
        for name in self.names+['installer/debug.txt','installer/backup-password.txt','installer/.private/review.md']:
            path=self.root/name;path.parent.mkdir(parents=True,exist_ok=True);path.write_bytes(name.encode())
        (self.root/'VERSION').write_text('1.1.1\n')
        fixture_helpers(self.root)
    def tearDown(self):self.temp.cleanup()
    def test_only_runtime_dependencies_are_included(self):
        files=self.read_files(self.root)
        self.assertEqual(set(files),set(self.names))
        for name in self.names:self.assertEqual(files[name],(self.root/name).read_bytes())
        self.assertIsNotNone(helpers.embedded(files['installer/installer.sh']))
    def test_missing_runtime_dependency_is_rejected(self):
        (self.root/'installer/tls.py').unlink()
        with self.assertRaisesRegex(ValueError,'regular file.*tls.py'):self.read_files(self.root)

if __name__=='__main__':unittest.main()
