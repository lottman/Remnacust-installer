from pathlib import Path
import subprocess
import tempfile
import unittest


ENTRY = (Path(__file__).resolve().parents[1] / 'installer.sh').read_text()


class NodeOptimizerTest(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        for directory in ('etc/sysctl.d', 'etc/modules-load.d', 'var/lib', 'proc/sys/kernel', 'run'):
            (self.root / directory).mkdir(parents=True)
        (self.root / 'proc/sys/kernel/ostype').write_text('Linux\n')
        (self.root / 'proc/meminfo').write_text('MemTotal: 1048576 kB\nMemAvailable: 393216 kB\n')
        self.limit = self.key('net.netfilter.nf_conntrack_max', '8192')
        self.keepalive = self.key('net.ipv4.tcp_keepalive_time', '7200')
        self.queue = self.key('net.core.somaxconn', '16384')
        self.conf = self.root / 'etc/sysctl.d/99-z-remnacust-conntrack.conf'
        self.profile = self.root / 'etc/sysctl.d/99-z-xera-node-optimizer.conf'
        self.module = self.root / 'etc/modules-load.d/remnacust-conntrack.conf'

    def key(self, name, value):
        key = self.root / 'proc/sys' / name.replace('.', '/')
        key.parent.mkdir(parents=True, exist_ok=True)
        key.write_text(value)
        return key

    def execute(self, *, reject=False, action='auto', component='node', uid=0):
        body = ENTRY[ENTRY.index('optimize_node_host() {'):ENTRY.index('\ndeploy() {')]
        body = body.replace('$EUID', str(uid))
        for prefix in ('/proc/', '/etc/', '/var/', '/run/', '/.dockerenv'):
            body = body.replace(prefix, str(self.root) + prefix)
        mock = r'''
sysctl() {
    local mode=$1 pair=$2 key=$2
    case "$mode" in
      -n) cat "$sandbox/proc/sys/${key//./\/}" ;;
      -p) while IFS= read -r pair; do
              [[ $pair == *=* ]] || continue
              sysctl -w "$pair" || return 1
          done < "$2" ;;
      -w) key=${pair%%=*}
          [[ $deny == 0 ]] || return 1
          printf '%s' "${pair#*=}" > "$sandbox/proc/sys/${key//./\/}" ;;
      *) return 1 ;;
    esac
}
modprobe() { return 1; }
export -f sysctl modprobe
export sandbox="$1" deny="$2"
info() { echo "$*"; }
ACTION=upgrade-node COMPONENT="$3" ROOT=/opt/remnacust DRY_RUN=false LOG="$1/log"
'''
        if action != 'auto':
            body = body.replace('bash -s -- auto', 'bash -s -- ' + action)
        result = subprocess.run(['bash', '-c', mock + body + '\noptimize_node_host', 'test',
                                 str(self.root), str(int(reject)), component],
                                capture_output=True, text=True, timeout=10)
        self.assertEqual(result.returncode, 0, result.stderr)
        return result.stdout

    def test_floor_persists_across_repeated_install_and_keeps_original(self):
        self.execute()
        self.assertEqual(self.limit.read_text(), '131072')
        self.assertEqual(self.keepalive.read_text(), '600')
        self.assertEqual(self.module.read_text(), 'nf_conntrack\n')
        self.assertEqual(self.conf.read_text(), 'net.netfilter.nf_conntrack_max=131072\n')
        self.assertIn('optimizer: safe', self.profile.read_text())
        self.limit.write_text('8192')
        self.execute()
        self.assertEqual(self.limit.read_text(), '131072')
        self.assertEqual((self.root / 'var/lib/remnacust-conntrack/original').read_text(), '8192\n')
        self.execute(action='rollback')
        self.assertEqual(self.keepalive.read_text(), '7200')
        self.assertEqual(self.limit.read_text(), '131072')

    def test_preserve_high_limits_and_existing_profile(self):
        self.limit.write_text('262144')
        (self.root / 'proc/meminfo').write_text('MemTotal: 4194304 kB\nMemAvailable: 2097152 kB\n')
        self.execute()
        self.assertEqual(self.limit.read_text(), '262144')
        self.assertFalse(self.conf.exists())
        self.assertIn('optimizer: balanced', self.profile.read_text())
        self.assertEqual(self.queue.read_text(), '16384')
        self.profile.write_text('custom\n')
        self.execute()
        self.assertEqual(self.profile.read_text(), 'custom\n')

    def test_failed_write_leaves_no_new_boot_settings_and_warns(self):
        self.assertIn('Не удалось', self.execute(reject=True))
        self.assertFalse(self.module.exists())
        self.assertFalse(self.conf.exists())
        self.assertEqual(self.limit.read_text(), '8192')

    def test_panel_container_and_unmanaged_files_are_untouched(self):
        self.assertEqual(self.execute(component='panel'), '')
        self.assertIn('Не удалось', self.execute(uid=1001))
        marker = self.root / '.dockerenv'
        marker.touch()
        self.assertIn('Не удалось', self.execute())
        marker.unlink()
        self.conf.symlink_to(self.keepalive)
        self.assertIn('Не удалось', self.execute())
        self.assertEqual(self.keepalive.read_text(), '7200')
        self.assertEqual(self.limit.read_text(), '8192')
        self.assertFalse(self.module.exists())
