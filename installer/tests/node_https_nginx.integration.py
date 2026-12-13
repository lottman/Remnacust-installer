from pathlib import Path
import json
import os
import runpy
import socket
import sys
import tempfile

os.environ.setdefault('IMAGE', 'nginx:1.31.11-alpine')
source = Path(__file__).resolve().parents[2]
module = runpy.run_path(str(source / 'installer/tests/node_site_nginx.integration.py'), run_name='node_https_fixture')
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
            if public:
                suffix = '' if port == 443 else f':{port}'
                command = ('nsenter', '-t', pid, '-n', 'curl', '--fail', '--silent', '--show-error', '--noproxy', '*',
                           '--max-time', '5')
                response = fixture.command(*command, '-o', '/dev/null', '-w', '%{http_code} %{redirect_url}',
                                           'http://127.0.0.1/?v=1')
                assert response == f'308 https://{module["HOSTNAME"]}{suffix}/?v=1'
                token = fixture.command(*command, 'http://127.0.0.1/.well-known/acme-challenge/test-token')
                assert token == 'acme fixture completed'
            if mode == 'selfsteal':
                listeners = fixture.command('nsenter', '-t', pid, '-n', 'ss', '-lntH')
                assert [line.split()[3] for line in listeners.splitlines()] == ['127.0.0.1:9443']
            content = fixture.command('nsenter', '-t', pid, '-n', 'curl', '--fail', '--silent', '--show-error', '--noproxy', '*', '--max-time', '5', '--cacert', str(fixture.certs / 'fullchain.pem'), '--resolve', f'{module["HOSTNAME"]}:{port}:127.0.0.1', f'https://{module["HOSTNAME"]}:{port}/')
            assert content.encode() == (fixture.deploy / 'www/index.html').read_bytes().strip()
            state = {'directory': str(fixture.root), 'nodeDomain': module['HOSTNAME'], 'nodeSiteMode': mode}
            if mode == 'standalone':
                state['nodeSitePort'] = port
            if loopback:
                state['nodeSelfstealPort'] = 9443
            fixture.command('nsenter', '-t', pid, '-n', sys.executable, '-c', 'import sys,json;sys.path.insert(0,sys.argv[1]);import runtime;runtime.wait_node_https(json.loads(sys.argv[2]))', str(source / 'installer'), json.dumps(state))
            fixture.stop(identifier)
        print('PASS stale socket recovery, HTTP/IP redirects on 443 and 4433, ACME and local HTTPS')
    finally:
        fixture.cleanup()
