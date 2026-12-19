import json
from pathlib import Path
import subprocess
import unittest

import test_input


class NodeMigrationWizardTests(unittest.TestCase):
    setUp = test_input.InputWorkflowTests.setUp
    terminal = test_input.InputWorkflowTests.terminal
    def command(self, state=None):
        (self.root / 'node.json').write_text(json.dumps(state or {'apiPort': 7289}))
        mode = '' if state and state.get('nodeDomain') else 'selfsteal'
        return ('source "$1"; WORK="$2"; STATE="$2/node.json"; ACTION=migrate-remnawave-node; '
                f'COMPONENT=node; NODE_SITE_MODE="{mode}"; HELPER="$(dirname "$1")/runtime.py"; '
                'certificate_preflight() { printf CERTIFICATE-CHECKED; }; dns_preflight() { printf DNS-CHECKED; }; '
                'port_free() { return 0; }; ')

    def test_migration_asks_for_xhttp_and_certificate_with_existing_api_port(self):
        command = self.command() + ('TLS_METHOD=existing; CERT_FILE=/fixture/cert.pem; KEY_FILE=/fixture/key.pem; '
                                   'node_migration_wizard; printf "RESULT=%s|%s|%s" "$PORT" "$NODE_DOMAIN" "$NODE_MIGRATION_TLS"')
        code, output = self.terminal(command, [
            ('IP/CIDR панели для служебного TCP-порта и ping (Enter — внешний firewall): ', '\n'),
            ('Настроить TLS/XHTTP на ноде? y/n [n]: ', 'y\n'),
            ('Домен ноды: ', 'edge.example.com\n'),
            ('Использовать домен edge.example.com? y/n [y]: ', '\n')])
        self.assertEqual(code, 0, output)
        self.assertIn('RESULT=7289|edge.example.com|true', output)
        self.assertIn('CERTIFICATE-CHECKED', output)
        self.assertNotIn('Порт API ноды [', output)
        self.assertNotIn('SECRET_KEY', output)

    def test_declining_xhttp_keeps_credentials_and_existing_port(self):
        before = self.command()
        data = (self.root / 'node.json').read_bytes()
        code, output = self.terminal(before + 'node_migration_wizard; printf "RESULT=%s|%s" "$PORT" "$NODE_MIGRATION_TLS"', [
            ('IP/CIDR панели для служебного TCP-порта и ping (Enter — внешний firewall): ', '\n'),
            ('Настроить TLS/XHTTP на ноде? y/n [n]: ', 'n\n')])
        self.assertEqual(code, 0, output)
        self.assertIn('RESULT=7289|false', output)
        self.assertEqual((self.root / 'node.json').read_bytes(), data)
        self.assertNotIn('CERTIFICATE-CHECKED', output)

    def test_existing_managed_tls_can_be_kept(self):
        command = self.command({'apiPort': 7289, 'nodeDomain': 'kept.example.com'})
        code, output = self.terminal(command + 'node_migration_wizard; printf "TLS=%s" "$NODE_MIGRATION_TLS"', [
            ('TLS/XHTTP уже настроен для kept.example.com. Изменить настройки? y/n [n]: ', 'n\n')])
        self.assertEqual(code, 0, output)
        self.assertIn('TLS=false', output)
        self.assertNotIn('Домен ноды:', output)

    def test_yes_mode_preserves_existing_tls_without_questions(self):
        command = self.command({'apiPort': 7289, 'nodeDomain': 'kept.example.com'})
        code, output = self.terminal(command + 'YES=true; node_migration_wizard; printf "PORT=%s" "$PORT"', [])
        self.assertEqual(code, 0, output)
        self.assertIn('PORT=7289', output)
        self.assertNotIn('y/n', output)

    def test_tls_failure_after_migration_is_not_reported_as_complete(self):
        command = self.command() + ('NODE_MIGRATION_TLS=true; NODE_DOMAIN=edge.example.com; '
                                    'PANEL_IP=192.0.2.10; '
                                    'manage_component_action() { return 31; }; '
                                    'if node_migration_finish; then printf FALSE-SUCCESS; fi')
        result = subprocess.run(['bash', '-c', command, 'test', str(test_input.INSTALLER), str(self.root)], capture_output=True, text=True)
        self.assertNotIn('FALSE-SUCCESS', result.stdout)
        self.assertIn('Перенос ноды завершён, но настройка TLS/XHTTP не завершена', result.stderr)

    def test_migration_offers_net_admin_and_applies_choice_to_candidate(self):
        candidate = self.root / 'candidate.json'
        candidate.write_text(json.dumps({'services': {'remnanode': {'image': 'node:fixture'}}}))
        command = self.command({'apiPort': 7289, 'mainService': 'remnanode'}) + (
            'node_effective_net_admin() { printf no; }; node_migration_wizard; '
            'node_net_admin_wizard "$2/candidate.json"; printf "NET-ADMIN=%s" "$NODE_NET_ADMIN"')
        code, output = self.terminal(command, [
            ('IP/CIDR панели для служебного TCP-порта и ping (Enter — внешний firewall): ', '\n'),
            ('Настроить TLS/XHTTP на ноде? y/n [n]: ', 'n\n'),
            ('Добавить NET_ADMIN контейнеру ноды? y/n [n]: ', 'y\n')])
        self.assertEqual(code, 0, output)
        self.assertIn('NET-ADMIN=true', output)
        self.assertIn('NET_ADMIN', json.loads(candidate.read_text())['services']['remnanode']['cap_add'])

    def test_install_confirms_wizard_domain_only_once_before_release(self):
        command = ('source "$1"; WORK="$2"; HELPER="$(dirname "$1")/runtime.py"; ACTION=install-node; '
                   'COMPONENT=node; NODE_SITE_MODE=selfsteal; PORT=7289; PANEL_IP=192.0.2.1; TLS_METHOD=existing; '
                   'CERT_FILE=/fixture/cert; KEY_FILE=/fixture/key; REMNACUST_NODE_SECRET=fixture; VERSION=latest; '
                   'installed_helper() { :; }; prepare_helpers_install() { :; }; resolve_release() { return 77; }; '
                   'certificate_wizard; release_source')
        code, output = self.terminal(command, [
            ('Настроить TLS/XHTTP на ноде? y/n [n]: ', 'y\n'),
            ('Домен ноды: ', 'edge.example.com\n'),
            ('Использовать домен edge.example.com? y/n [y]: ', '\n')])
        self.assertEqual(code, 77, output)
        self.assertEqual(output.count('Использовать домен edge.example.com?'), 1, output)

    def test_install_and_migration_ask_separate_website_and_xray_ports(self):
        for action in ('install-node', 'migrate-remnawave-node'):
            command = (self.command() + f'ACTION={action}; NODE_SITE_MODE=""; PORT=7289; PANEL_IP=192.0.2.1; '
                       'TLS_METHOD=existing; CERT_FILE=/fixture/cert; KEY_FILE=/fixture/key; '
                       'certificate_wizard; printf "PORTS=%s|%s|%s|%s" "$PORT" "$NODE_SITE_MODE" "$NODE_SITE_PORT" "$NODE_INBOUND_PORT"')
            code, output = self.terminal(command, [
                ('Настроить TLS/XHTTP на ноде? y/n [n]: ', 'y\n'),
                ('Домен ноды: ', 'edge.example.com\n'),
                ('Использовать домен edge.example.com? y/n [y]: ', '\n'),
                ('Установить публичный HTTPS-сайт? y/n [y]: ', 'y\n'),
                ('Установить локальный Selfsteal (127.0.0.1:9443)? y/n [y]: ', 'y\n'),
                ('Порт HTTPS-сайта [443]: ', '4433\n'),
                ('Порт входа Xray в профиле панели [8443]: ', '8444\n')])
            self.assertEqual(code, 0, output)
            self.assertIn('PORTS=7289|standalone|4433|8444', output)

    def test_new_domain_defaults_to_public_https_with_loopback_fallback(self):
        for action in ('install-node', 'migrate-remnawave-node'):
            for interactive in (True, False):
                with self.subTest(action=action, interactive=interactive):
                    command = self.command() + (f'ACTION={action}; NODE_SITE_MODE=""; NODE_DOMAIN=edge.example.com; '
                                                'node_site_wizard; '
                                                'printf "MODE=%s|%s|%s|%s" "$NODE_SITE_MODE" "$NODE_SITE_PORT" "$NODE_INBOUND_PORT" "$NODE_SITE_LOOPBACK"')
                    if interactive:
                        code, output = self.terminal(command, [
                            ('Установить публичный HTTPS-сайт? y/n [y]: ', '\n'),
                            ('Установить локальный Selfsteal (127.0.0.1:9443)? y/n [y]: ', '\n'),
                            ('Порт HTTPS-сайта [443]: ', '\n'),
                            ('Порт входа Xray в профиле панели [8443]: ', '\n')])
                    else:
                        result = subprocess.run(['bash', '-c', command, 'test', str(test_input.INSTALLER), str(self.root)],
                                                stdin=subprocess.DEVNULL, capture_output=True, text=True, timeout=10)
                        code, output = result.returncode, result.stdout + result.stderr
                    self.assertEqual(code, 0, output)
                    self.assertIn('MODE=standalone|443|8443|true', output)

    def test_automatic_site_mode_respects_reserved_ports_and_existing_mode(self):
        for mode, options, expected in (
            ('', 'NODE_INBOUND_PORT=0443', 'selfsteal|false'),
            ('', 'port_free() { [[ $1 != 443 ]]; }', 'selfsteal|false'),
            ('', 'port_free() { [[ $1 != 9443 ]]; }', 'standalone|false'),
            ('', 'NODE_INBOUND_PORT=9443; NODE_SITE_PORT=443', 'standalone|false'),
            ('selfsteal', ':', 'selfsteal|false'),
        ):
            with self.subTest(mode=mode, options=options):
                state = {'apiPort': 7289, 'nodeDomain': 'edge.example.com', 'nodeSiteMode': mode} if mode else None
                command = self.command(state) + (
                    f'YES=true; NODE_SITE_MODE=""; NODE_DOMAIN=edge.example.com; {options}; '
                    'node_site_wizard; printf "MODE=%s|%s" "$NODE_SITE_MODE" "$NODE_SITE_LOOPBACK"')
                code, output = self.terminal(command, [])
                self.assertEqual(code, 0, output)
                self.assertIn('MODE=' + expected, output)

    def test_public_site_uses_http_redirect_only_on_available_tcp_80(self):
        for setup, expected in (
            (':', 'true'),
            ('port_free() { [[ $1 != 80 ]]; }', 'false'),
            ('NODE_INBOUND_PORT=80', 'false'),
        ):
            with self.subTest(setup=setup):
                command = self.command() + (f'YES=true; NODE_SITE_MODE=standalone; NODE_DOMAIN=edge.example.com; {setup}; '
                                            'node_site_wizard; printf "REDIRECT=%s" "$NODE_HTTP_REDIRECT"')
                code, output = self.terminal(command, [])
                self.assertEqual(code, 0, output)
                self.assertIn('REDIRECT=' + expected, output)

    def test_web_and_selfsteal_can_be_selected_independently(self):
        for public, selfsteal, expected in (
            ('y', 'y', 'standalone|true|edge.example.com|existing'),
            ('y', 'n', 'standalone|false|edge.example.com|existing'),
            ('n', 'y', 'selfsteal|false|edge.example.com|existing'),
            ('n', 'n', '|false||'),
        ):
            with self.subTest(public=public, selfsteal=selfsteal):
                command = self.command() + (
                    'ACTION=install-node; NODE_SITE_MODE=""; NODE_DOMAIN=edge.example.com; '
                    'PORT=7289; PANEL_IP=192.0.2.1; TLS_METHOD=existing; '
                    'CERT_FILE=/fixture/cert; KEY_FILE=/fixture/key; certificate_wizard; '
                    'printf "RESULT=%s|%s|%s|%s" "$NODE_SITE_MODE" "$NODE_SITE_LOOPBACK" "$NODE_DOMAIN" "$TLS_METHOD"')
                prompts = [
                    ('Установить публичный HTTPS-сайт? y/n [y]: ', public + '\n'),
                    ('Установить локальный Selfsteal (127.0.0.1:9443)? y/n [y]: ', selfsteal + '\n'),
                ]
                if public == 'y':
                    prompts += [('Порт HTTPS-сайта [443]: ', '\n'),
                                ('Порт входа Xray в профиле панели [8443]: ', '\n')]
                code, output = self.terminal(command, prompts)
                self.assertEqual(code, 0, output)
                self.assertIn('RESULT=' + expected, output)

    def test_occupied_loopback_defaults_to_public_only(self):
        for selection in ('', 'y'):
            with self.subTest(selection=selection):
                command = self.command() + (
                    'ACTION=install-node; NODE_SITE_MODE=""; NODE_DOMAIN=edge.example.com; PORT=7289; '
                    'port_free() { [[ $1 != 9443 ]]; }; node_site_wizard; '
                    'printf "MODE=%s|%s" "$NODE_SITE_MODE" "$NODE_SITE_LOOPBACK"')
                code, output = self.terminal(command, [
                    ('Установить публичный HTTPS-сайт? y/n [y]: ', '\n'),
                    ('Установить локальный Selfsteal (127.0.0.1:9443)? y/n [n]: ', selection + '\n'),
                    ('Порт HTTPS-сайта [443]: ', '\n'),
                    ('Порт входа Xray в профиле панели [8443]: ', '\n'),
                ])
                if selection == 'y':
                    self.assertEqual(code, 1, output)
                    self.assertIn('Для Selfsteal нужен свободный TCP 9443', output)
                else:
                    self.assertEqual(code, 0, output)
                    self.assertIn('MODE=standalone|false', output)

    def test_existing_standalone_remains_the_default_during_migration(self):
        state = {'apiPort': 7289, 'nodeDomain': 'edge.example.com', 'nodeSiteMode': 'standalone',
                 'nodeSitePort': 4433, 'nodeInboundPort': 8444}
        command = self.command(state) + (
            'NODE_DOMAIN=edge.example.com; PORT=7289; node_site_wizard; '
            'printf "MODE=%s|%s|%s" "$NODE_SITE_MODE" "$NODE_SITE_PORT" "$NODE_INBOUND_PORT"')
        code, output = self.terminal(command, [
            ('Установить публичный HTTPS-сайт? y/n [y]: ', '\n'),
            ('Установить локальный Selfsteal (127.0.0.1:9443)? y/n [n]: ', '\n'),
            ('Порт HTTPS-сайта [4433]: ', '\n'),
            ('Порт входа Xray в профиле панели [8444]: ', '\n')])
        self.assertEqual(code, 0, output)
        self.assertIn('MODE=standalone|4433|8444', output)

    def test_rediscovery_preserves_site_ports_only_for_same_installation(self):
        deploy = self.root / 'deployment'
        deploy.mkdir()
        compose = deploy / 'compose.json'
        config = {'services': {'remnanode': {'image': 'ghcr.io/remnawave/node:latest'}}}
        compose.write_text(json.dumps(config))
        container = {'Id': 'fixture', 'Config': {'Env': ['NODE_PORT=7289', 'SECRET_KEY=fixture-only'], 'Labels': {
            'com.docker.compose.project': 'fixture-node', 'com.docker.compose.service': 'remnanode',
            'com.docker.compose.project.working_dir': str(deploy), 'com.docker.compose.project.config_files': str(compose)}}}
        (self.root / 'inspect.json').write_text(json.dumps([container]))
        (self.root / 'config.json').write_text(json.dumps(config))
        (self.root / 'registry').mkdir()
        for project, expected in [('fixture-node', True), ('another-node', False)]:
            (self.root / 'registry/node.json').write_text(json.dumps({'project': project, 'directory': str(deploy),
                'nodeDomain': 'edge.example.com', 'nodeSiteMode': 'standalone', 'nodeSitePort': 4433, 'nodeInboundPort': 8444}))
            script = '''source "$1"
ROOT="$2"; WORK="$2"; HELPER="$3"; COMPONENT=node; CONTAINER=fixture; IMAGE=new
docker() { if [[ $1 == inspect ]]; then cat "$WORK/inspect.json"; else printf fixture; fi; }
compose() { cat "$WORK/config.json"; }
capture_running_apps() { RUNNING_APPS=(remnanode); }
find_existing
'''
            result = subprocess.run(['bash', '-c', script, 'test', str(test_input.INSTALLER), str(self.root), str(Path(test_input.INSTALLER).with_name('runtime.py'))], capture_output=True, text=True, timeout=10)
            self.assertEqual(result.returncode, 0, result.stderr)
            state = json.loads((self.root / 'state.json').read_text())
            for key, value in [('nodeSiteMode', 'standalone'), ('nodeSitePort', 4433), ('nodeInboundPort', 8444)]:
                self.assertEqual(state.get(key), value if expected else None)


if __name__ == '__main__':
    unittest.main()
