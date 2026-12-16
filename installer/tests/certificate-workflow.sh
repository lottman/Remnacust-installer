#!/usr/bin/env bash
set -Eeuo pipefail
installer=$(cd "$(dirname "$0")/.." && pwd)
fixture=$(mktemp -d -t remnacust-certificate-workflow.XXXXXXXX)
trap '[[ $fixture == /tmp/remnacust-certificate-workflow.* ]] && rm -rf -- "$fixture"' EXIT
source "$installer/installer.sh"
ROOT="$fixture/root"; WORK="$fixture/work"; LOG="$fixture/log"; HELPER="$installer/runtime.py"
FIXTURE_CERTBOT_VERSION=$(certbot_version)
export FIXTURE_CERTBOT_VERSION
package_step() { return 1; }
tool="$ROOT/tools/certbot-$FIXTURE_CERTBOT_VERSION/bin/certbot"
mkdir -p "$WORK" "$(dirname "$tool")"
export FIXTURE=$fixture
openssl req -x509 -newkey ec -pkeyopt ec_paramgen_curve:P-256 -nodes -keyout "$fixture/key" -out "$fixture/cert" -days 3 -subj /CN=node.example.com -addext subjectAltName=DNS:node.example.com >/dev/null 2>&1
cat > "$tool" <<'MOCK'
#!/usr/bin/env bash
set -eu
[[ $1 != --version ]] || { printf 'certbot %s\n' "$FIXTURE_CERTBOT_VERSION"; exit "${VERSION_STATUS:-0}"; }
[[ $1 != plugins ]] || { printf '* dns-gcore\n'; if [[ -z ${MISSING_CLOUDFLARE:-} ]]; then printf '* dns-cloudflare\n'; fi; exit; }
printf '%s\n' "$*" >> "$FIXTURE/certbot-calls"
config='';domain=''
while (($#)); do
 case "$1" in --config-dir) config=$2;shift;;--cert-name) domain=$2;shift;;esac
 shift
done
mkdir -p "$config/live/$domain"
cp "$FIXTURE/cert" "$config/live/$domain/fullchain.pem"
cp "$FIXTURE/key" "$config/live/$domain/privkey.pem"
MOCK
chmod +x "$tool"
ACME_ROOT="$fixture/check"
certbot_ready "$tool" "$FIXTURE_CERTBOT_VERSION"
if certbot_ready "$tool" 5.8.0 || MISSING_CLOUDFLARE=1 certbot_ready "$tool" "$FIXTURE_CERTBOT_VERSION" || VERSION_STATUS=1 certbot_ready "$tool" "$FIXTURE_CERTBOT_VERSION"; then exit 1; fi
(
    CERTBOT="$ROOT/tools/certbot/bin/certbot"
    previous=$CERTBOT
    package_step() { return 0; }
    step() { [[ $1 == 'Среда Certbot' ]] || return 42; }
    status=0
    MISSING_CLOUDFLARE=1 prepare_certbot || status=$?
    [[ $status == 42 && $CERTBOT == "$previous" ]]
)
ACME_ROOT=''
python3() {
 if [[ ${1:-} == -I && ${2:-} == */ufw_guard.py ]]; then
  printf '%s\n' "$*" >> "$fixture/ufw-guard-calls"
  shift 2
  [[ $1 == --root ]]; shift 2
  [[ $1 == -- ]]; shift
  "$@"
 else command python3 "$@"; fi
}
port_free() { printf '%s\n' "$1" >> "$fixture/ports"; }
COMPONENT=panel; PROXY=caddy; PORT=443; TLS_METHOD=auto
if (certificate_preflight) > "$fixture/reserved-panel" 2>&1; then exit 1; fi
grep -q 'Порты 80/443 нужны Caddy' "$fixture/reserved-panel"
COMPONENT=node; PORT=80; TLS_METHOD=http
if (certificate_preflight) > "$fixture/reserved-node" 2>&1; then exit 1; fi
grep -q 'продление используют порт 80' "$fixture/reserved-node"
PORT=2222
printf 'PASS application API ports cannot conflict with the new proxy or HTTP renewal\n'
PANEL_IP=192.0.2.1; NODE_DOMAIN=node.example.com
certificate_preflight > "$fixture/http-with-panel-ip"
grep -q 'временно открывается' "$fixture/http-with-panel-ip"
PANEL_IP=''
printf 'PASS HTTP-01 can be selected with the panel source guard\n'
for method in http cloudflare gcore; do
 COMPONENT=node; DOMAIN=''; NODE_DOMAIN=node.example.com; TLS_METHOD=$method; EMAIL=admin@example.com; PROJECT="fixture-$method"
 DNS_CREDENTIALS=''
 if [[ $method != http ]]; then
  DNS_CREDENTIALS="$fixture/$method.ini"
  if [[ $method == cloudflare ]]; then printf 'dns_cloudflare_api_token = fixture-token\n' > "$DNS_CREDENTIALS"
  else printf 'dns_gcore_apitoken = fixture-token\n' > "$DNS_CREDENTIALS"; fi
  chmod 600 "$DNS_CREDENTIALS"
 fi
 obtain_certificate
 [[ $ACME_ROOT == "$ROOT/acme/$PROJECT" && -f $CERT_FILE && -f $KEY_FILE ]]
 grep -q -- "--config-dir $ACME_ROOT/config.*--email admin@example.com" "$fixture/certbot-calls"
 if [[ $method != http ]]; then
  grep -q -- "--authenticator dns-$method --dns-$method-credentials $ACME_ROOT/dns.ini" "$fixture/certbot-calls"
  [[ $(stat -c %a "$ACME_ROOT/dns.ini") == 600 ]]
 fi
 [[ ! -d $ROOT/node && ! -f $ROOT/registry/node.json ]]
done
printf 'PASS HTTP/Cloudflare/Gcore use separate ACME directories and issue before application creation\n'
[[ ! -e $fixture/ufw-guard-calls ]]
printf 'PASS node issuance without a panel IP does not invoke the firewall guard\n'
TLS_METHOD=http
for action in install-node migrate-remnawave-node change-domain; do
 ACTION=$action
 acme_certbot /bin/true
done
[[ ! -e $fixture/ufw-guard-calls ]]
PANEL_IP=192.0.2.1
for action in install-node migrate-remnawave-node change-domain; do
 ACTION=$action
 acme_certbot /bin/true
done
[[ $(wc -l < "$fixture/ufw-guard-calls") == 3 ]]
TLS_METHOD=cloudflare; ACTION=change-domain
acme_certbot /bin/true
[[ $(wc -l < "$fixture/ufw-guard-calls") == 3 ]]
printf 'PASS HTTP installation, migration and domain change guard UFW; DNS domain changes do not\n'
CERT_FILE="$fixture/cert"; KEY_FILE="$fixture/key"; DEPLOY="$fixture/deploy"; mkdir -p "$DEPLOY" "$ROOT/registry"
STATE="$WORK/state.json"; printf '{"component":"panel","panelDomain":"node.example.com","nodeDomain":""}' > "$STATE"
COMPONENT=panel; DOMAIN=node.example.com; NODE_DOMAIN=''; TLS_METHOD=existing; PROXY=caddy; EXTRAS=(caddy); APPS=(app)
helper_file_copy() { cp "$1" "$2"; }
compose() { printf '%s\n' "$*" >> "$fixture/compose-calls"; }
configure_certificate
RENEWED_LINEAGE="$fixture/unrelated"
renew_certificate
! grep -q 'reload' "$fixture/compose-calls"
unset RENEWED_LINEAGE
renew_certificate
grep -qx 'exec -T caddy caddy reload --force --config /etc/caddy/Caddyfile --adapter caddyfile' "$fixture/compose-calls"
! grep -qE 'restart|stop|down' "$fixture/compose-calls"
printf 'PASS panel renewal ignores another lineage and reloads only its Caddy\n'

# Generate the real renewal command with mocked system-level operations.
COMPONENT=node; NODE_DOMAIN=node.example.com; TLS_METHOD=http; PANEL_IP=192.0.2.1
PROJECT=fixture-http; ACME_ROOT="$ROOT/acme/$PROJECT"; CERTBOT="$tool"
DEPLOY="$fixture/deploy"; STATE="$fixture/state.json"; mkdir -p "$DEPLOY" "$ROOT/registry"
managed_subscription_options() { :; }
tls_helper() { :; }
helper() { :; }
helper_file_copy() { :; }
compose() { :; }
systemctl() { :; }
configure_certificate
bash -n "$ACME_ROOT/renew.sh" "$ACME_ROOT/acme-open.sh" "$ACME_ROOT/acme-close.sh"
grep -q -- '--pre-hook' "$ACME_ROOT/renew.sh"
grep -q -- '--post-hook' "$ACME_ROOT/renew.sh"
grep -q 'guard.py acme-open' "$ACME_ROOT/acme-open.sh"
grep -q 'guard.py acme-close' "$ACME_ROOT/acme-close.sh"
printf 'PASS HTTP renewal installs bounded firewall open and close hooks\n'
PANEL_IP=''
schedule_certificate_renewal
bash -n "$ACME_ROOT/renew.sh"
! grep -qE 'ufw_guard|--pre-hook|--post-hook|acme-open|acme-close' "$ACME_ROOT/renew.sh"
grep -Fq -- "$CERTBOT" "$ACME_ROOT/renew.sh"
printf 'PASS node renewal without a panel IP invokes Certbot directly without firewall hooks\n'
printf '{"nodeHttpRedirect":true}\n' > "$STATE"
get() { [[ $1 == nodeHttpRedirect ]] && printf 'True\n'; }
PANEL_IP=192.0.2.1
schedule_certificate_renewal
bash -n "$ACME_ROOT/renew.sh"
grep -Fq -- "--cert-name node.example.com --webroot --webroot-path $DEPLOY/acme-webroot" "$ACME_ROOT/renew.sh"
! grep -qE -- '--standalone|--pre-hook|--post-hook' "$ACME_ROOT/renew.sh"
printf 'PASS HTTP redirect renews via webroot without taking port 80 from Nginx\n'
WORK=''
