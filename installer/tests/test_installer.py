import base64
import copy
import importlib.util
import hashlib
import json
import os
from pathlib import Path
import shlex
import sys
import subprocess
import tempfile
import tracemalloc
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import runtime
import marzban


class RuntimeTests(unittest.TestCase):
    def test_node_migration_does_not_replace_a_sibling_nodes_private_container_layer(self):
        config = {'services': {'primary': {'image': 'node:old'},
                              'sibling': {'image': 'node:old', 'environment': {'SECRET_KEY': 'sibling'}}}}
        current = {'Config': {'Env': ['SECRET_KEY=primary', 'NODE_PORT=2222'],
                             'Labels': {'com.docker.compose.service': 'primary'}}}
        transformed, applications = runtime.transform(config, current, 'node', 'node:new')
        self.assertEqual(applications, ['primary'])
        self.assertEqual(transformed['services']['sibling'], config['services']['sibling'])
        self.assertEqual(transformed['services']['primary']['image'], 'node:new')

    def test_stale_panel_environment_is_rejected_before_database_mutation(self):
        state = {'component': 'panel', 'project': 'legacy', 'applications': ['api', 'worker']}
        config = {'services': {name: {'environment': {'APP_SECRET': 'original', 'DATABASE_URL': 'postgresql://original',
                    'JWT_AUTH_SECRET': 'original-jwt'}} for name in state['applications']}}
        containers = [{'Config': {'Env': ['APP_SECRET=original', 'DATABASE_URL=postgresql://original', 'JWT_AUTH_SECRET=original-jwt'],
                       'Labels': {'com.docker.compose.project': 'legacy', 'com.docker.compose.service': name}}}
                      for name in state['applications']]
        runtime.check_runtime_environment(config, containers, state)
        for name, key in [('api', 'APP_SECRET'), ('worker', 'DATABASE_URL'), ('worker', 'JWT_AUTH_SECRET')]:
            with self.subTest(name=name, key=key):
                changed = copy.deepcopy(config)
                changed['services'][name]['environment'][key] = 'private-changed-value'
                with self.assertRaises(runtime.ConfigurationError) as error:
                    runtime.check_runtime_environment(changed, containers, state)
                self.assertIn(key, str(error.exception))
                self.assertNotIn('private-changed-value', str(error.exception))
        del config['services']['api']['environment']['APP_SECRET']
        with self.assertRaisesRegex(runtime.ConfigurationError, 'APP_SECRET'):
            runtime.check_runtime_environment(config, containers, state)

    def test_node_net_admin_can_be_declined_and_compare_only_allows_requested_capability(self):
        config, _ = runtime.fresh('node', '/opt/test', 'test-node', 'app', node_net_admin=False)
        self.assertEqual(config['services']['remnanode']['cap_add'], [])
        before = {'Config': {'Env': ['SECRET_KEY=kept']}, 'HostConfig': {'CapAdd': ['SYS_NICE'], 'CapDrop': ['NET_ADMIN']}}
        after = copy.deepcopy(before)
        after['HostConfig'].update(CapAdd=['SYS_NICE', 'NET_ADMIN'], CapDrop=[])
        with self.assertRaises(runtime.ConfigurationError): runtime.compare_environment(before, after)
        runtime.compare_environment(before, after, allow_net_admin=True)
        after['HostConfig']['CapAdd'].append('SYS_ADMIN')
        with self.assertRaises(runtime.ConfigurationError): runtime.compare_environment(before, after, allow_net_admin=True)

    def test_domain_saved_by_panel_is_accepted_on_upgrade_but_other_drift_is_blocked(self):
        labels = {'com.docker.compose.project': 'legacy', 'com.docker.compose.service': 'api'}
        before = {'Config': {'Env': ['SUB_PUBLIC_DOMAIN=old.example.com', 'APP_SECRET=kept',
                                     'DATABASE_URL=postgresql://original'], 'Labels': labels}}
        after = copy.deepcopy(before)
        after['Config']['Env'][0] = 'SUB_PUBLIC_DOMAIN=new.example.com'
        config = {'services': {'api': {'environment': runtime.environment(after)}}}
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory).resolve()
            state = {'component': 'panel', 'project': 'legacy', 'applications': ['api'],
                     'mainService': 'api', 'directory': str(root)}
            runtime.write(root / '.env', 'SUB_PUBLIC_DOMAIN=new.example.com\n')
            runtime.check_runtime_environment(config, [before], state)
            for name, value in [('SUB_PUBLIC_DOMAIN', 'other.example.com'), ('APP_SECRET', 'different')]:
                drift = copy.deepcopy(config)
                drift['services']['api']['environment'][name] = value
                with self.assertRaisesRegex(runtime.ConfigurationError, name):
                    runtime.check_runtime_environment(drift, [before], state)
            for name, contents in [('state.json', state), ('compose.json', config),
                                   ('before.json', [before]), ('after.json', [after])]:
                runtime.write(root / name, contents)
            command = [sys.executable, runtime.__file__, 'compare', '--source', str(root / 'before.json'),
                       '--inspect', str(root / 'after.json'), '--state', str(root / 'state.json'),
                       '--environment-source', str(root / 'compose.json')]
            result = subprocess.run(command, capture_output=True, text=True)
            self.assertEqual(result.returncode, 0, result.stderr)
            after['Config']['Env'][0] = 'SUB_PUBLIC_DOMAIN=other.example.com'
            runtime.write(root / 'after.json', [after])
            result = subprocess.run(command, capture_output=True, text=True)
            self.assertNotEqual(result.returncode, 0)
            self.assertIn('SUB_PUBLIC_DOMAIN', result.stderr)
            self.assertNotIn('other.example.com', result.stderr)
            runtime.write(root / '.env', 'SUB_PUBLIC_DOMAIN=http://new.example.com\n')
            with self.assertRaisesRegex(runtime.ConfigurationError, 'SUB_PUBLIC_DOMAIN'):
                runtime.check_runtime_environment(config, [before], state)

    def test_node_upgrade_preserves_list_environment_without_resolving_values(self):
        old = {'services': {'remnanode': {'image': 'remnacust-node:1.1.1',
            'environment': ['SECRET_KEY=original==', 'NODE_PORT=72', 'TOKEN=${KEEP_LITERAL}', 'FROM_HOST', 'EMPTY=', 'TOKEN=last=value'],
            'network_mode': 'host', 'volumes': ['/logs:/logs'], 'cap_add': ['NET_ADMIN']}}}
        inspect = {'Config': {'Env': ['SECRET_KEY=original==', 'NODE_PORT=72'], 'Labels': {'com.docker.compose.service': 'remnanode'}}}
        expected = copy.deepcopy(old); expected['services']['remnanode']['image'] = 'new'
        result, apps = runtime.transform(old, inspect, 'node', 'new')
        self.assertEqual(result, expected)
        self.assertEqual(apps, ['remnanode'])
        self.assertEqual(old['services']['remnanode']['image'], 'remnacust-node:1.1.1')
        self.assertEqual(runtime.compose_environment(old['services']['remnanode']['environment'])['TOKEN'], 'last=value')

    def test_node_without_explicit_port_keeps_the_runtime_default_despite_stale_compose(self):
        old = {'services': {'node': {'image': 'old', 'network_mode': 'host',
            'environment': {'NODE_PORT': '72', 'SECRET_KEY': 'stale'}}}}
        live = {'Config': {'Env': ['SECRET_KEY=live'], 'Labels': {'com.docker.compose.service': 'node'}}}
        result, apps = runtime.transform(old, live, 'node', 'new')
        self.assertEqual(result['services']['node']['environment'], {'NODE_PORT': '2222', 'SECRET_KEY': 'live'})
        self.assertEqual(old['services']['node']['environment']['NODE_PORT'], '72')

    def test_panel_list_environment_selects_workers_and_preserves_proxy(self):
        old = {'services': {'main': {'image': 'old', 'environment': ['APP_SECRET=${APP_SECRET}']},
            'worker': {'image': 'worker-old', 'environment': ['INSTANCE_TYPE=processor']},
            'proxy': {'image': 'nginx:1.28-alpine', 'environment': ['INSTANCE_TYPE=processor']}}}
        expected = copy.deepcopy(old)
        for service in ['main', 'worker']: expected['services'][service]['image'] = 'new'
        result, apps = runtime.transform(old, {'Config': {'Labels': {'com.docker.compose.service': 'main'}}}, 'panel', 'new')
        self.assertEqual(result, expected)
        self.assertEqual(apps, ['main', 'worker'])

    def test_node_upgrade_preserves_live_port_and_key_when_files_have_drifted(self):
        live = {'Config': {'Labels': {'com.docker.compose.service': 'node'},
            'Env': ['NODE_PORT=72', 'SECRET_KEY=live-key==']}}
        for values in [{'NODE_PORT': '2222', 'SECRET_KEY': '${OLD_KEY}', 'OTHER': '${UNCHANGED}'},
                       ['NODE_PORT=2222', 'SECRET_KEY=${OLD_KEY}', 'OTHER=${UNCHANGED}', 'NODE_PORT=3333'],
                       ['OTHER=${UNCHANGED}'], None]:
            with self.subTest(environment=values):
                original = {'services': {'node': {'image': 'old', 'environment': values,
                    'env_file': ['/original/.env'], 'network_mode': 'host'}}}
                saved = copy.deepcopy(original)
                updated, applications = runtime.transform(original, live, 'node', 'new')
                environment = runtime.compose_environment(updated['services']['node']['environment'])
                self.assertEqual(environment['NODE_PORT'], '72')
                self.assertEqual(environment['SECRET_KEY'], 'live-key==')
                if values is not None: self.assertEqual(environment['OTHER'], '${UNCHANGED}')
                self.assertEqual(updated['services']['node']['env_file'], ['/original/.env'])
                self.assertEqual(updated['services']['node']['network_mode'], 'host')
                self.assertEqual(applications, ['node'])
                self.assertEqual(original, saved)

    def test_invalid_compose_environment_does_not_echo_rejected_values(self):
        secret = 'PRIVATE_VALUE_DO_NOT_ECHO'
        for invalid in [secret, [{'SECRET_KEY': secret}], ['=' + secret]]:
            with self.assertRaises(runtime.ConfigurationError) as caught:
                runtime.compose_environment(invalid)
            self.assertNotIn(secret, str(caught.exception))

    def test_runtime_cli_reports_known_reason_and_hides_unexpected_parse_values(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            config = root/'compose.json'; inspect = root/'container.json'; state = root/'state.json'
            secret = 'PRIVATE_VALUE_DO_NOT_ECHO'
            config.write_text(json.dumps({'services': {'node': {'image': 'old', 'environment': secret}}}))
            inspect.write_text(json.dumps([{'Config': {'Labels': {'com.docker.compose.service': 'node'}}}]))
            state.write_text('{}')
            command = [sys.executable, runtime.__file__, 'transform', '--source', str(config), '--inspect', str(inspect),
                '--component', 'node', '--image', 'new', '--target', str(root/'after.json'), '--state', str(state)]
            result = subprocess.run(command, capture_output=True, text=True)
            self.assertEqual(result.returncode, 1)
            self.assertIn('environment', result.stderr)
            self.assertIn('объектом или списком', result.stderr)
            self.assertNotIn(secret, result.stderr)
            config.write_text(secret)
            result = subprocess.run(command, capture_output=True, text=True)
            self.assertEqual(result.returncode, 1)
            self.assertIn('Проверьте путь', result.stderr)
            self.assertNotIn(secret, result.stderr)

    @unittest.skipIf(os.name == 'nt', 'Bash helper logging is checked on Linux')
    def test_bash_helper_logs_the_safe_reason_and_preserves_failure_status(self):
        with tempfile.TemporaryDirectory() as directory:
            log = Path(directory)/'operation.log'
            installer = Path(runtime.__file__).with_name('installer.sh')
            result = subprocess.run(['bash', '-c',
                'source "$1"; HELPER="$2"; LOG="$3"; helper validate --port PRIVATE_VALUE_DO_NOT_ECHO',
                'test', str(installer), runtime.__file__, str(log)], capture_output=True, text=True)
            self.assertEqual(result.returncode, 1)
            self.assertIn('Порт должен быть', result.stderr)
            self.assertIn('Порт должен быть', log.read_text())
            self.assertNotIn('PRIVATE_VALUE_DO_NOT_ECHO', result.stderr + log.read_text())

    def test_large_backup_hashing_is_bounded_and_matches_sha256(self):
        with tempfile.TemporaryDirectory() as t:
            p=Path(t)/'database.dump';chunk=b'backup-fixture\0'*65536
            expected=hashlib.sha256()
            with p.open('wb') as stream:
                for _ in range(24):stream.write(chunk);expected.update(chunk)
            tracemalloc.start()
            try:
                self.assertEqual(runtime.file_sha256(p),expected.hexdigest())
                self.assertLess(tracemalloc.get_traced_memory()[1],4*1024*1024)
            finally:tracemalloc.stop()

    def test_backup_verifies_every_file_used_by_restore(self):
        with tempfile.TemporaryDirectory() as t:
            p=Path(t)
            for name,data in {'database.dump':'fixture','container.before.json':'[]','compose.before.json':'{}',
                              'state.before.json':'{"composeFiles":["compose.json"]}',
                              'env-files.json':'{"/original/.env":"env-file-0"}',
                              'original-0':'{}','env-file-0':'test-only'}.items():
                (p/name).write_text(data)
            runtime.backup_hashes(p);runtime.verify_backup(p)
            self.assertEqual((p/'SHA256SUMS').stat().st_mode&0o777,0o600)
            (p/'env-file-0').write_text('tampered')
            with self.assertRaises(ValueError):runtime.verify_backup(p)
            runtime.backup_hashes(p)
            manifest=(p/'SHA256SUMS').read_text()
            (p/'SHA256SUMS').write_text('\n'.join(row for row in manifest.splitlines() if not row.endswith('  env-file-0'))+'\n')
            with self.assertRaises(ValueError):runtime.verify_backup(p)

    def test_backup_rejects_links_and_duplicate_manifest_entries(self):
        with tempfile.TemporaryDirectory() as t:
            p=Path(t);(p/'outside').write_text('fixture')
            (p/'linked').symlink_to(p/'outside')
            with self.assertRaises(ValueError):runtime.backup_hashes(p)
            (p/'linked').unlink();runtime.backup_hashes(p)
            manifest=(p/'SHA256SUMS').read_text();(p/'SHA256SUMS').write_text(manifest+manifest)
            with self.assertRaises(ValueError):runtime.verify_backup(p)

    def test_all_writers_and_infrastructure(self):
        old = {'services': {
            'main': {'image': 'old', 'environment': {'APP_SECRET': '${APP_SECRET}'}, 'ports': ['127.0.0.1:3900:3000']},
            'worker': {'image': 'other', 'environment': {'INSTANCE_TYPE': 'processor'}, 'profiles': ['worker']},
            'remnawave-scheduler': {'image': 'third', 'environment': {'INSTANCE_TYPE': '${ROLE}'}},
            'db': {'image': 'postgres:17.6', 'volumes': ['db:/var/lib/postgresql/data']},
            'cache': {'image': 'valkey/valkey:8-alpine'}},
            'volumes': {'db': {'name': 'original-data'}}, 'networks': {'default': {'name': 'old-network'}}}
        inspect = {'Config': {'Labels': {'com.docker.compose.service': 'main'}}}
        expected = copy.deepcopy(old)
        for name in ['main', 'worker', 'remnawave-scheduler']:
            expected['services'][name]['image'] = 'new'
        actual, apps = runtime.transform(old, inspect, 'panel', 'new')
        self.assertEqual(actual, expected)
        self.assertEqual(apps, ['main', 'worker', 'remnawave-scheduler'])
        self.assertEqual(old['services']['main']['image'], 'old')

    def test_panel_upgrade_preserves_both_reverse_proxies(self):
        for proxy, image in [('caddy', 'caddy:2-alpine'), ('nginx', 'nginx:1.28-alpine')]:
            with self.subTest(proxy=proxy):
                old = {'services': {'main': {'image': 'remnawave/backend:3.4.4', 'environment': {}},
                    'processor': {'image': 'remnawave/backend:3.4.4', 'environment': {'INSTANCE_TYPE': 'processor'}},
                    proxy: {'image': image, 'environment': {'INSTANCE_TYPE': 'processor'},
                            'ports': ['80:80', '443:443'], 'volumes': ['./config:/etc/proxy:ro', 'certs:/certs'],
                            'networks': ['frontend'], 'restart': 'always'},
                    'db': {'image': 'postgres:17.6', 'environment': {'INSTANCE_TYPE': 'processor'}}},
                    'volumes': {'certs': {'external': True}}, 'networks': {'frontend': {'external': True}}}
                result, apps = runtime.transform(old, {'Config': {'Labels': {'com.docker.compose.service': 'main'}}}, 'panel', 'new')
                self.assertEqual(apps, ['main', 'processor'])
                self.assertEqual(result['services'][proxy], old['services'][proxy])
                self.assertEqual(result['services']['db'], old['services']['db'])
                self.assertEqual(result['networks'], old['networks'])
                self.assertEqual(result['volumes'], old['volumes'])

    def test_discovery_preserves_project_and_multiple_files(self):
        with tempfile.TemporaryDirectory(prefix='install with spaces ') as t:
            p = Path(t); (p/'a.yml').touch(); (p/'b.json').touch()
            c = {'Id': 'abc', 'Config': {'Env': ['APP_SECRET=original', 'DATABASE_URL=postgresql://db'], 'Labels': {
                'com.docker.compose.project': 'original-project', 'com.docker.compose.service': 'main',
                'com.docker.compose.project.working_dir': t, 'com.docker.compose.project.config_files': 'a.yml,b.json'}}}
            result = runtime.discover(c, 'panel')
            self.assertEqual(result['project'], 'original-project')
            self.assertEqual(result['composeFiles'], [str(p/'a.yml'), str(p/'b.json')])
            c['Config']['Labels']['com.docker.compose.project.config_files'] = '/missing'
            self.assertEqual(runtime.discover(c, 'panel', compose_file=str(p/'a.yml'))['composeFiles'], [str(p/'a.yml')])
            c['Config']['Env'] = ['DATABASE_URL=postgresql://db']
            with self.assertRaises(ValueError): runtime.discover(c, 'panel', compose_file=str(p/'a.yml'))

    def test_actual_roles_resolve_env_file_and_different_images(self):
        old = {'services': {'main': {'image': 'old'}, 'hidden-worker': {'image': 'worker-old', 'environment': {'INSTANCE_TYPE': '${ROLE}'}}}}
        main = {'Config': {'Labels': {'com.docker.compose.service': 'main'}}}
        worker = {'Config': {'Labels': {'com.docker.compose.service': 'hidden-worker'}, 'Env': ['INSTANCE_TYPE=processor']}}
        new, apps = runtime.transform(old, main, 'panel', 'new', [worker])
        self.assertEqual(apps, ['main', 'hidden-worker'])
        self.assertEqual(new['services']['hidden-worker']['image'], 'new')

    def test_node_discovery_records_the_live_api_port(self):
        with tempfile.TemporaryDirectory() as directory:
            compose = Path(directory)/'compose.json'; compose.write_text('{}')
            node = {'Id': 'node', 'Config': {'Env': ['SECRET_KEY=original', 'NODE_PORT=72'], 'Labels': {
                'com.docker.compose.project': 'node', 'com.docker.compose.service': 'node',
                'com.docker.compose.project.working_dir': directory,
                'com.docker.compose.project.config_files': str(compose)}}}
            self.assertEqual(runtime.discover(node, 'node')['apiPort'], 72)

    def test_defaults_have_matching_strong_secrets(self):
        text = runtime.panel_env('APP_SECRET=change_me\nPOSTGRES_PASSWORD=change_me\n', 'panel.example.com', '3000')
        values = dict(line.split('=', 1) for line in text.splitlines() if '=' in line)
        self.assertEqual(len(values['APP_SECRET']), 64)
        self.assertIn(values['POSTGRES_PASSWORD'], values['DATABASE_URL'])
        self.assertEqual(values['HWID_ENABLED_DEFAULT'], 'true')
        self.assertNotEqual(text, runtime.panel_env('', 'panel.example.com', '3000'))

    def test_node_secret_literal_and_validation(self):
        secret = base64.b64encode(json.dumps(dict.fromkeys(['caCertPem', 'jwtPublicKey', 'nodeCertPem', 'nodeKeyPem'], 'PEM')).encode()).decode()
        self.assertIn("SECRET_KEY='" + secret + "'", runtime.node_env(secret, '2222'))
        for invalid in ['', "a'", 'not a key', base64.b64encode(b'{}').decode()]:
            with self.assertRaises(ValueError): runtime.node_env(invalid, '2222')

    def test_hwid_defaults_are_for_fresh_installations_only(self):
        for template in ['', 'HWID_ENABLED_DEFAULT=false\n', 'HWID_ENABLED_DEFAULT=true\n']:
            with self.subTest(template=template):
                values = dict(line.split('=', 1) for line in runtime.panel_env(
                    template, 'panel.example.com', '3000').splitlines() if '=' in line)
                self.assertEqual(values['HWID_ENABLED_DEFAULT'], 'true')
        for saved in ['false', 'true']:
            original = {'Config': {'Env': ['HWID_ENABLED_DEFAULT=' + saved]},
                        'Mounts': [], 'HostConfig': {'NetworkMode': 'host'}}
            runtime.compare_environment(original, copy.deepcopy(original))
            changed = copy.deepcopy(original)
            changed['Config']['Env'] = ['HWID_ENABLED_DEFAULT=' + ('true' if saved == 'false' else 'false')]
            with self.assertRaises(ValueError):
                runtime.compare_environment(original, changed)

    def test_fresh_is_scoped_and_panel_is_loopback(self):
        config, state = runtime.fresh('panel', '/opt/test', 'test-panel', 'app', 'panel.example.com')
        self.assertEqual(config['services']['remnawave-db']['image'], 'postgres:19.0')
        self.assertEqual(config['services']['remnawave']['ports'], ['127.0.0.1:3000:3000'])
        for service in ['remnawave-db', 'remnawave-redis']:
            self.assertNotIn('ports', config['services'][service])
        self.assertTrue(all('name' not in v for v in config['volumes'].values()))
        self.assertEqual(state['project'], 'test-panel')
        config, _ = runtime.fresh('node', '/opt/test', 'test-node', 'app', number=2222, node_domain='node.example.com')
        self.assertIn('/opt/test/run:/var/lib/remnacust/run', config['services']['remnanode']['volumes'])

    def test_panel_upgrade_preserves_existing_database_image_and_volume(self):
        for image in ['postgres:14.24', 'postgres:17.6', 'postgres:17.12', 'postgres:18.4', 'postgres:18.6', 'postgres:18.7', 'postgres:19.0']:
            with self.subTest(image=image):
                original = {'services': {'panel': {'image': 'old-panel'}, 'db': {
                    'image': image, 'volumes': ['database:/var/lib/postgresql']}}}
                live = {'Config': {'Labels': {'com.docker.compose.service': 'panel'}}}
                result, applications = runtime.transform(original, live, 'panel', 'new-panel')
                self.assertEqual(result['services']['db'], original['services']['db'])
                self.assertEqual(applications, ['panel'])
                self.assertEqual(result['services']['panel']['image'], 'new-panel')

    def test_fresh_dependency_patches_do_not_replace_existing_services_on_upgrade(self):
        fresh, _ = runtime.fresh('panel', '/opt/test', 'test-panel', 'panel:old', 'panel.example.com')
        expected = {'remnawave-db': 'postgres:19.0', 'remnawave-redis': 'valkey/valkey:9.2.2-alpine@sha256:ae04a5023e8dcdcf6aee74542ca38e1e55769bad888e7b2fb99c232b6a63b21a', 'caddy': 'caddy:2.11.9-alpine'}
        self.assertEqual({name: fresh['services'][name]['image'] for name in expected}, expected)
        for database in ['postgres:17.6', 'postgres:18.4', 'postgres:18.6', 'postgres:18.7', 'postgres:19.0']:
            with self.subTest(database=database):
                original = copy.deepcopy(fresh)
                original['services']['remnawave-db']['image'] = database
                original['services']['remnawave-redis']['image'] = 'valkey/valkey:8-alpine'
                original['services']['caddy']['image'] = 'caddy:2.10.0-alpine'
                saved = copy.deepcopy(original)
                live = {'Config': {'Labels': {'com.docker.compose.service': 'remnawave'}}}
                upgraded, applications = runtime.transform(original, live, 'panel', 'panel:new')
                self.assertEqual(applications, ['remnawave'])
                self.assertEqual(upgraded['services']['remnawave']['image'], 'panel:new')
                for name in expected:
                    self.assertEqual(upgraded['services'][name], saved['services'][name])
                self.assertEqual(upgraded['volumes'], saved['volumes'])
                self.assertEqual(original, saved)

    def test_ci_preloads_cover_fresh_dependencies_and_historical_postgres_fixtures(self):
        fresh, _ = runtime.fresh('panel', '/opt/test', 'test-panel', 'panel:old', 'panel.example.com')
        required = {fresh['services'][name]['image'] for name in ['remnawave-db', 'remnawave-redis', 'caddy']}
        required.update(['postgres:18.4', 'postgres:18.6'])
        root = Path(__file__).resolve().parents[2]
        for name in ['check.yml', 'docker-release.yml']:
            with self.subTest(workflow=name):
                source = (root / '.github/workflows' / name).read_text(encoding='utf-8')
                command = next(line.strip() for line in source.splitlines() if line.strip().startswith('for image in '))
                images = {image.removeprefix('library/') for image in shlex.split(command.removeprefix('for image in ').removesuffix('; do'))}
                for line in source.splitlines():
                    line = line.strip()
                    if line.startswith('docker pull ') and '$' not in line:
                        images.update(shlex.split(line)[2:])
                images.update(
                    image.removeprefix('mirror.gcr.io/').removeprefix('library/')
                    for image in tuple(images)
                    if image.startswith('mirror.gcr.io/') and '@sha256:' in image
                )
                self.assertLessEqual(required, images)

    def test_changed_secrets_ports_mounts_are_rejected(self):
        original = {'Config': {'Env': ['APP_SECRET=old', 'NODE_PORT=72']}, 'Mounts': [{'Source': '/data', 'Destination': '/app', 'RW': True}], 'HostConfig': {'NetworkMode': 'host'}}
        runtime.compare_environment(original, copy.deepcopy(original))
        for field in ['secret', 'mount', 'network', 'capability']:
            new = copy.deepcopy(original)
            if field == 'secret': new['Config']['Env'][0] = 'APP_SECRET=new'
            if field == 'mount': new['Mounts'][0]['Source'] = '/new'
            if field == 'network': new['HostConfig']['NetworkMode'] = 'new'
            if field == 'capability': new['HostConfig']['CapAdd'] = ['NET_ADMIN']
            with self.assertRaises(ValueError): runtime.compare_environment(original, new)

    def test_panel_net_admin_is_optional_scoped_and_preserved_during_upgrade(self):
        for enabled in [False, True]:
            with self.subTest(enabled=enabled):
                config, _ = runtime.fresh('panel', '/opt/test', 'test-panel', 'app:old',
                    'panel.example.com', subscriptions='https://sub.example.com',
                    subscription_image='page:old', panel_net_admin=enabled)
                app = config['services']['remnawave']
                self.assertEqual(app.get('cap_add', []), ['NET_ADMIN'] if enabled else [])
                self.assertNotIn('privileged', app)
                for name, service in config['services'].items():
                    if name != 'remnawave':
                        self.assertNotIn('cap_add', service)
                container = {'Config': {'Labels': {'com.docker.compose.service': 'remnawave'}}}
                updated, _ = runtime.transform(config, container, 'panel', 'app:new')
                self.assertEqual(updated['services']['remnawave'].get('cap_add', []), app.get('cap_add', []))
        config, _ = runtime.fresh('node', '/opt/test', 'test-node', 'app')
        self.assertEqual(config['services']['remnanode']['cap_add'], ['NET_ADMIN'])
        with self.assertRaises(runtime.ConfigurationError):
            runtime.fresh('node', '/opt/test', 'test-node', 'app', panel_net_admin=True)

    def test_validation_rejects_injection(self):
        for value in ['https://example.com', 'a.com;rm', '../x', 'a.com/']:
            with self.assertRaises(ValueError): runtime.domain(value)
        for value in ['0', '65536', '-1', '22;id']:
            with self.assertRaises(ValueError): runtime.port(value)
        with self.assertRaises(ValueError): runtime.project_name('../data')

    def test_write_is_private_and_no_symlink(self):
        with tempfile.TemporaryDirectory() as t:
            p = Path(t)/'state.json'; runtime.write(p, {'ok': True})
            self.assertEqual(p.stat().st_mode & 0o777, 0o600)
            alias = Path(t)/'alias'; alias.symlink_to(p)
            with self.assertRaises(ValueError): runtime.write(alias, 'changed')
            self.assertEqual(json.loads(p.read_text()), {'ok': True})


SQUAD = 'aaaaaaaa-aaaa-4aaa-aaaa-aaaaaaaaaaaa'
USER = {'username': 'alice', 'status': 'active', 'expire': 1800000000, 'created_at': '2026-01-01T12:00:00',
        'data_limit': 1000, 'used_traffic': 400, 'data_limit_reset_strategy': 'month',
        'proxies': {'vless': {'id': 'bbbbbbbb-bbbb-4bbb-bbbb-bbbbbbbbbbbb'}, 'trojan': {'password': 'password-original'}},
        'subscription_url': 'https://source.example.com/sub/a-valid-short-uuid', 'note': 'Original note'}


class MarzbanTests(unittest.TestCase):
    def test_credentials_dates_and_remaining_quota(self):
        result, warnings = marzban.convert(USER, SQUAD)
        self.assertEqual(result['trafficLimitBytes'], 600)
        self.assertEqual(result['trafficLimitStrategy'], 'NO_RESET')
        self.assertEqual(result['trojanPassword'], 'password-original')
        self.assertEqual(result['vlessUuid'], USER['proxies']['vless']['id'])
        self.assertEqual(result['createdAt'], '2026-01-01T12:00:00Z')
        self.assertTrue(warnings)

    def test_on_hold_stays_disabled(self):
        user = dict(USER, status='on_hold', expire=0)
        result, warnings = marzban.convert(user, SQUAD)
        self.assertEqual(result['status'], 'DISABLED')
        self.assertEqual(result['expireAt'], '2099-12-31T23:59:59Z')
        self.assertTrue(any('ON_HOLD' in w for w in warnings))

    def test_exhausted_quota_never_becomes_unlimited(self):
        result, _ = marzban.convert(dict(USER, used_traffic=1001), SQUAD)
        self.assertEqual(result['status'], 'LIMITED')
        self.assertEqual(result['trafficLimitBytes'], 1)
        result, _ = marzban.convert(dict(USER, data_limit=0), SQUAD)
        self.assertEqual(result['trafficLimitBytes'], 0)

    def test_total_quota_preserves_reset_with_warning(self):
        result, warnings = marzban.convert(USER, SQUAD, 'total')
        self.assertEqual(result['trafficLimitBytes'], 1000)
        self.assertEqual(result['trafficLimitStrategy'], 'MONTH')
        self.assertTrue(any('starts at zero' in w for w in warnings))

    def test_no_silent_renaming_regeneration_or_activation(self):
        for user in [dict(USER, username='bad.name'), dict(USER, status='unknown'), dict(USER, proxies={'vmess': {'id': 'x'}}),
                     dict(USER, proxies={'trojan': {'password': 'short'}}), dict(USER, data_limit=-1)]:
            with self.assertRaises(marzban.MigrationError): marzban.convert(user, SQUAD)

    def test_subhash_is_optional_and_legacy_jwt_requires_page(self):
        result, _ = marzban.convert(USER, SQUAD, preserve_hash=True)
        self.assertEqual(result['shortUuid'], 'a-valid-short-uuid')
        with self.assertRaises(marzban.MigrationError): marzban.convert(dict(USER, subscription_url='https://a.com/sub/jwt.token.long'), SQUAD, preserve_hash=True)

    def test_existing_user_must_match_all_keys_and_squad(self):
        result, _ = marzban.convert(USER, SQUAD)
        self.assertTrue(marzban.matches(result, result))
        for field, value in [('vlessUuid', 'changed'), ('trojanPassword', 'changed'), ('status', 'ACTIVE2'), ('activeInternalSquads', [])]:
            changed = dict(result, **{field: value})
            self.assertFalse(marzban.matches(changed, result))

    def test_remote_http_credentials_and_redirects_rejected(self):
        for url in ['http://example.com', 'https://user:pass@example.com', 'https://example.com/?q=1']:
            with self.assertRaises(marzban.MigrationError): marzban.Api(url)
        marzban.Api('http://127.0.0.1:1234')
        with self.assertRaises(marzban.MigrationError): marzban.NoRedirect().redirect_request(None, None, 302, None, None, 'https://evil.com')

    def test_export_checks_stable_count_and_pagination(self):
        with tempfile.TemporaryDirectory() as t:
            class Fake:
                def request(self, *args): return {'total': 2, 'users': [USER]}
            with self.assertRaises(marzban.MigrationError): marzban.export_source(Fake(), Path(t), 1)

    def test_dry_run_and_conflicts_write_no_users(self):
        with tempfile.TemporaryDirectory() as t:
            events = []
            class Fake:
                def __init__(self, url, token=''): self.url = url
                def request(self, method, path, body=None, **kwargs):
                    events.append((self.url, method, path))
                    if path == '/api/admin/token': return {'access_token': 'secret'}
                    if path == '/api/internal-squads': return {'response': {'internalSquads': [{'uuid': SQUAD}]}}
                    if path.startswith('/api/users?'): return {'total': 1, 'users': [USER]}
                    if path.startswith('/api/users/by-username'): return None
                    raise AssertionError('Unexpected write')
            args = type('Args', (), dict(output=str(Path(t)/'report'), source_url='source', destination_url='dest', internal_squad=SQUAD,
                batch_size=100, quota_mode='remaining', preserve_subhash=False, dry_run=True, yes=True))()
            with patch.object(marzban, 'Api', Fake), patch.dict(os.environ, {'MARZBAN_USERNAME': 'a', 'MARZBAN_PASSWORD': 'secret', 'REMNACUST_API_TOKEN': 'token'}):
                marzban.run(args)
            self.assertFalse(any(host == 'dest' and method == 'POST' for host, method, _ in events))
            self.assertEqual((Path(t)/'report'/'marzban-export.json').stat().st_mode & 0o777, 0o600)


if __name__ == '__main__': unittest.main()
