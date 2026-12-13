import json
import os
from pathlib import Path
import shlex
import subprocess
import tempfile
import unittest

INSTALLER = Path(__file__).resolve().parents[1] / 'installer.sh'

class CompletionTests(unittest.TestCase):
    def summary(self, component='panel', proxy='caddy', tls=None, action='install-panel', api_port=None,
                subscriptions=None, primary=None, service='remnawave', node_site=None):
        with tempfile.TemporaryDirectory(prefix='remnacust-completion-') as directory:
            root = Path(directory)
            deploy = root / 'deployment with spaces'
            deploy.mkdir()
            (deploy / '.env').write_text('APP_SECRET=DO-NOT-PRINT\nPOSTGRES_PASSWORD=DO-NOT-PRINT\n'
                                       'SECRET_KEY=DO-NOT-PRINT\nFRONT_END_DOMAIN=https://panel.example.org\nNODE_PORT=2222\n')
            if primary:
                with (deploy / '.env').open('a') as stream:
                    stream.write('SUB_PUBLIC_DOMAIN=' + primary + '\n')
            state = {'component': component, 'directory': str(deploy), 'project': 'remnacust-' + component,
                     'proxy': proxy, 'nodeDomain': 'edge.example.org' if component == 'node' else '',
                     'mainService': service, 'composeFiles': [str(deploy / 'docker-compose.yml')]}
            if node_site is not None:
                state.update(node_site)
            if tls: state['tls'] = tls
            if subscriptions is not None:
                state['subscriptionUrls'] = subscriptions
            if api_port is not None:
                state.update(apiPort=api_port, composeFiles=[str(deploy/'compose.remnacust.json')])
            (root / 'state.json').write_text(json.dumps(state))
            result = subprocess.run(['bash', '-c',
                'source "$1"; WORK="$2"; STATE="$2/state.json"; COMPONENT="$3"; ACTION="$4"; '
                'TAG=v1.2.7; COMPONENT_VERSION=1.1.3; LOG="$2/install.log"; HELPER="$(dirname "$1")/runtime.py"; '
                'server_addresses() { printf "93.184.216.34\\n2606:4700:4700::1111\\n"; }; completion_summary',
                'test', str(INSTALLER), directory, component, action],
                capture_output=True, text=True, env={**os.environ, 'NO_COLOR': '1'}, timeout=5)
            self.assertEqual(result.returncode, 0, result.stderr)
            self.assertNotIn('DO-NOT-PRINT', result.stdout)
            self.assertNotIn('\x1b', result.stdout)
            return result.stdout

    def test_first_login_and_automatic_certificate_are_explained(self):
        output = self.summary()
        for value in ['Адрес входа:', 'https://panel.example.org', 'Создайте аккаунт', '24 символов',
                      'Файл настроек:', '/data', 'автоматически', 'status --component panel']:
            self.assertIn(value, output)
        self.assertNotIn('генератор в форме', output)

    def test_setup_token_instructions_use_registered_compose_project_without_printing_the_token(self):
        output = self.summary(service='remnawave-rest-api')
        command = next(line[line.index('docker compose'):] for line in output.splitlines() if 'docker compose' in line)
        args = shlex.split(command)
        self.assertEqual(args[:4], ['docker', 'compose', '--project-name', 'remnacust-panel'])
        self.assertEqual(args[4], '--project-directory')
        self.assertTrue(args[5].endswith('deployment with spaces'))
        self.assertEqual(args[6:8], ['-f', str(Path(args[5]) / 'docker-compose.yml')])
        self.assertEqual(args[8:], ['exec', '-T', 'remnawave-rest-api', 'node', '/opt/app/dist/admin-setup-token.js'])
        self.assertIn('Токен настройки администратора', output)
        self.assertIn('Пароль аккаунта:', output)

    def test_primary_and_additional_subscription_urls_are_visible(self):
        for action in ['install-panel', 'upgrade-panel']:
            output = self.summary(action=action, subscriptions=['https://sub.example.com/sub', 'https://other.example.com/sub'],
                                  primary='sub.example.com/sub')
            self.assertIn('Сайт подписки: https://sub.example.com/sub', output)
            self.assertIn('Дополнительный адрес: https://other.example.com/sub', output)

    def test_summary_uses_current_env_primary_instead_of_old_registry_primary(self):
        output = self.summary(action='upgrade-panel', primary='new.example.com/sub',
                              subscriptions=['https://old.example.com/sub', 'https://other.example.com/sub'])
        self.assertIn('Сайт подписки: https://new.example.com/sub', output)
        self.assertIn('Дополнительный адрес: https://other.example.com/sub', output)
        self.assertNotIn('old.example.com', output)

    def test_provided_certificate_keeps_both_original_and_installed_paths_visible(self):
        for component, action in [('panel', 'install-panel'), ('node', 'install-node')]:
            output = self.summary(component, tls={'method': 'existing', 'certificate': '/external/fullchain.pem',
                                                  'key': '/external/privkey.pem'}, action=action)
            for value in ['/external/fullchain.pem', '/external/privkey.pem', '/certs/fullchain.pem',
                          '/certs/privkey.pem', 'renew-' + component + '-certificate']:
                self.assertIn(value, output)
            if component == 'node':
                self.assertIn('TCP 2222', output)
                self.assertIn('Адрес API ноды:', output)
                self.assertIn('93.184.216.34', output)
                self.assertIn('2606:4700:4700::1111', output)
                self.assertIn('Порт API ноды: TCP 2222', output)
                self.assertIn('SSH:', output)
                self.assertIn('/var/lib/remnacust/tls/fullchain.pem', output)
                self.assertIn('edge.example.org', output)

    def test_node_summary_distinguishes_api_cascade_and_tls_target(self):
        output = self.summary(component='node', action='install-node', api_port=2222,
                              node_site={'nodeSiteMode': 'standalone', 'nodeSitePort': 443,
                                         'nodeInboundPort': 8443, 'nodeSelfstealPort': 9443,
                                         'nodeHttpRedirect': True})
        self.assertIn('Адрес API ноды: 93.184.216.34', output)
        self.assertIn('Порт API ноды: TCP 2222', output)
        self.assertIn('Вход Xray в профиле: TCP 8443', output)
        self.assertIn('Хост в каскаде: публичный адрес и порт первого прокси', output)
        self.assertIn('acceptProxyProtocol=true только когда предыдущий прокси отправляет PROXY', output)
        self.assertIn('REALITY target: 127.0.0.1:9443 · xver: 0', output)
        self.assertIn('Публичный HTTPS-сайт: https://edge.example.org:443/', output)
        self.assertIn('HTTP-редирект: домен и IP на TCP 80', output)

    def test_external_proxy_does_not_claim_a_generated_certificate(self):
        output = self.summary(proxy='existing')
        self.assertIn('конфигурации вашего proxy', output)
        self.assertNotIn('получает и продлевает', output)

    def test_upgrades_keep_existing_login_and_discover_the_url_from_environment(self):
        output = self.summary(action='upgrade-panel')
        self.assertIn('https://panel.example.org', output)
        self.assertIn('Прежние имя пользователя и пароль', output)
        self.assertNotIn('Создайте аккаунт', output)
        self.assertNotIn('admin-setup-token.js', output)

    def test_node_upgrade_shows_live_port_and_managed_compose_despite_stale_env(self):
        output = self.summary(component='node', action='upgrade-node', api_port=72)
        self.assertIn('TCP 72', output)
        self.assertNotIn('TCP 2222', output)
        self.assertIn('compose.remnacust.json', output)
        self.assertIn('Сохранён из прежнего контейнера', output)
        self.assertNotIn('admin-setup-token.js', output)

if __name__ == '__main__':
    unittest.main()
