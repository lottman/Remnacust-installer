from pathlib import Path
import json
import os
import runpy
import socket
import subprocess
import sys
import tempfile

os.environ.setdefault('IMAGE', 'nginx:1.31.11-alpine')
source = Path(__file__).resolve().parents[2]
module = runpy.run_path(str(source / 'installer/tests/node_site_nginx.integration.py'), run_name='node_https_fixture')


def assert_curl_rejected(command, expected_error, *args):
    result = subprocess.run([*command, *args], capture_output=True, text=True, timeout=8)
    assert result.returncode == expected_error and not result.stdout, (result.returncode, result.stdout, result.stderr)


if os.geteuid() != 0:
    raise SystemExit('Run this isolated Docker test as root')
with tempfile.TemporaryDirectory(prefix='rc-public-https-') as temporary:
    fixture = module['Fixture'](Path(temporary))
    try:
        fixture.site.install_site(fixture.deploy, module['HOSTNAME'])
        challenge = fixture.acme / '.well-known' / 'acme-challenge'
        challenge.mkdir(parents=True)
        (challenge / 'test-token').write_text('acme fixture completed')
        with socket.socket(socket.AF_UNIX) as stale:
            stale.bind(str(fixture.run / 'nginx.sock'))
        for mode, port, loopback in (('standalone', 443, True), ('standalone', 4433, False), ('selfsteal', 9443, True)):
            public = mode == 'standalone'
            (fixture.root / 'server.conf').write_text(fixture.runtime.nginx_config(
                module['HOSTNAME'], port if public else None, standalone_loopback=loopback and public,
                http_redirect=public))
            startup = [part.replace('$$', '$') for part in fixture.runtime.node_nginx_command()]
            identifier = fixture.start(image_config=True, startup=startup)
            connection = fixture.ready()
            fixture.request(connection, '/')
            connection.close()
            inspected = json.loads(fixture.command('docker', 'inspect', identifier))[0]
            assert inspected['HostConfig']['NetworkMode'] == 'none'
            assert not inspected['HostConfig'].get('PortBindings')
            pid = str(inspected['State']['Pid'])
            hostname = module['HOSTNAME']
            command = ('nsenter', '-t', pid, '-n', 'curl', '--silent', '--show-error', '--noproxy', '*',
                       '--max-time', '5')
            if public:
                suffix = '' if port == 443 else f':{port}'
                http = command + ('--resolve', f'{hostname}:80:127.0.0.1')
                response = fixture.command(*http, '-o', '/dev/null', '-w', '%{http_code} %{redirect_url}',
                                           f'http://{hostname}/?v=1')
                assert response == f'308 https://{hostname}{suffix}/?v=1'
                token = fixture.command(*http, '--fail', f'http://{hostname}/.well-known/acme-challenge/test-token')
                assert token == 'acme fixture completed'
                assert_curl_rejected(command, 52, 'http://127.0.0.1/?v=1')
                assert_curl_rejected(command, 52, 'http://[::1]/?v=1')
                assert_curl_rejected(http, 52, '-H', 'Host: other.example.net',
                                     f'http://{hostname}/.well-known/acme-challenge/test-token')
                rejected = fixture.command(*http, '-H', 'Host: other.example.net', '--request-target',
                                           f'http://{hostname}/?v=1', '-o', '/dev/null', '-w', '%{http_code}',
                                           f'http://{hostname}/')
                assert rejected == '421'
            if mode == 'selfsteal':
                listeners = fixture.command('nsenter', '-t', pid, '-n', 'ss', '-lntH')
                assert [line.split()[3] for line in listeners.splitlines()] == ['127.0.0.1:9443']
            for tls_port in {port, 9443} if loopback else {port}:
                tls = command + ('--cacert', str(fixture.certs / 'fullchain.pem'))
                url = f'https://{hostname}:{tls_port}/'
                resolved = tls + ('--resolve', f'{hostname}:{tls_port}:127.0.0.1')
                content = fixture.command(*resolved, '--fail', url)
                assert content.encode() == (fixture.deploy / 'www/index.html').read_bytes().strip()
                negotiated_http = fixture.command(*resolved, '--http2', '--fail', '-o', '/dev/null',
                                                  '-w', '%{http_version}', url)
                assert negotiated_http == '2'
                if public and tls_port == port:
                    ipv6 = fixture.command(*tls, '--resolve', f'{hostname}:{tls_port}:[::1]', '--fail', url)
                    assert content == ipv6
                    assert_curl_rejected(tls, 35, f'https://[::1]:{tls_port}/')
                assert_curl_rejected(tls, 35, f'https://127.0.0.1:{tls_port}/')
                assert_curl_rejected(tls, 35, '--resolve', f'other.example.net:{tls_port}:127.0.0.1',
                                     f'https://other.example.net:{tls_port}/')
                rejected = fixture.command(*resolved, '-H', 'Host: other.example.net', '-o', '/dev/null',
                                           '-w', '%{http_code}', url)
                assert rejected == '421'
                rejected = fixture.command(*resolved, '--http1.0', '-H', 'Host:', '-o', '/dev/null',
                                           '-w', '%{http_code}', url)
                assert rejected == '421'
            state = {'directory': str(fixture.root), 'nodeDomain': module['HOSTNAME'], 'nodeSiteMode': mode}
            if mode == 'standalone':
                state['nodeSitePort'] = port
            if loopback:
                state['nodeSelfstealPort'] = 9443
            fixture.command('nsenter', '-t', pid, '-n', sys.executable, '-c', 'import sys,json;sys.path.insert(0,sys.argv[1]);import runtime;runtime.wait_node_https(json.loads(sys.argv[2]))', str(source / 'installer'), json.dumps(state))
            fixture.stop(identifier)
        print('PASS domain-only TLS and HTTP on 443, 4433 and 9443, HTTP-01 and Unix socket')
    finally:
        fixture.cleanup()
