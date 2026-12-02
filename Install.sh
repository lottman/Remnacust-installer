#!/usr/bin/env bash
set -Eeuo pipefail
umask 077
[[ ${1:-} != @ ]] || shift
[[ ${1:-} != install ]] || shift
directory=$(mktemp -d /tmp/remnacust-install.XXXXXXXX)
trap '[[ $directory == /tmp/remnacust-install.* ]] && rm -rf -- "$directory"' EXIT
cat > "$directory/installer.sh" <<'REMNACUST_INSTALLER_PAYLOAD_V1'
#!/usr/bin/env bash
set -Eeuo pipefail
umask 077
export PYTHONDONTWRITEBYTECODE=1
HELPER_BUNDLE_SHA256='1d1bb40dcd13c7abb25a2289710e68511cc3f87640fae67b6394019b518154e8'
ENTRY_SCRIPT_PATH="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)/${BASH_SOURCE[0]##*/}"
HELPER_ROOT='' HELPER_ENTRY='' INSTALLED_HELPER_ROOT=''

REPO=${REMNACUST_REPOSITORY:-lottman/Remnacust-installer}
ROOT=${REMNACUST_ROOT:-/opt/remnacust}
export REMNACUST_ROOT="$ROOT"
ACTION='' VERSION='' COMPONENT='' DIRECTORY='' COMPOSE_FILE='' CONTAINER=''
PAGE_ID='' PAGE_OPERATION='' PAGE_PANEL_URL='' PAGE_TOKEN_FILE=''
DOMAIN_PLAN=''
PROJECT='' DOMAIN=${REMNACUST_PANEL_DOMAIN:-} NODE_DOMAIN='' EMAIL='' PANEL_IP=''
SUBSCRIPTION_URLS=${REMNACUST_SUBSCRIPTION_URLS:-} SUBSCRIPTION_SET=false
SUBSCRIPTION_PAGE=false SUBSCRIPTION_PAGE_SET=false SUBSCRIPTION_PORT=3010 SUBSCRIPTION_IMAGE='' SUBSCRIPTION_IMAGE_VERSION=''
PANEL_NET_ADMIN=false PANEL_NET_ADMIN_SET=false
PANEL_IPV6_MODE=auto PANEL_IPV6_MODE_SET=false
NODE_NET_ADMIN=false
NODE_NET_ADMIN_ADDED=false
NODE_DOMAIN_CONFIRMED=''
NODE_SITE_MODE='' NODE_SITE_PORT='' NODE_INBOUND_PORT='' NODE_PUBLIC_TCP_PORTS=''
NODE_MIGRATION_TLS=false
NODE_CORE_REQUIRED=false
ALLOW_DISRUPTION=false
PORT='' PROXY=caddy PROXY_SET=false TLS_METHOD='' CERT_FILE='' KEY_FILE='' DNS_CREDENTIALS='' ACME_ROOT='' CERTBOT='' YES=false WORK='' SOURCE='' HELPER='' LOG=''
STATE='' DEPLOY='' CHANGED=false BACKUP='' IMAGE='' TAG='' COMPONENT_VERSION=''
DB_CHANGED=false MARZBAN_URL='' DESTINATION_URL='' INTERNAL_SQUAD='' DRY_RUN=false
REINSTALL_RECORD=''
SERVER_IPS='' HTTPS_TIMEOUT=180
QUOTA_MODE=remaining PRESERVE_SUBHASH=false
declare -a FILES=() APPS=() START_APPS=() RUNNING_APPS=() EXTRAS=()
TEAL='' PURPLE='' ROSE='' DIM='' GRAY='' RESET=''
BOLD='' ACCENT=''
OPERATION_LOG_PID='' OPERATION_STDERR='' OPERATION_STARTED=0 OPERATION_LOG_ACTIVE=false
Y_LABEL=y N_LABEL=n
if [[ -t 1 && ${TERM:-dumb} != dumb && -z ${NO_COLOR:-} ]]; then
    TEAL=$'\033[38;2;25;190;160m'; PURPLE=$'\033[38;2;167;139;250m'
    ROSE=$'\033[38;2;239;128;153m'; DIM=$'\033[2m'; RESET=$'\033[0m'
    Y_LABEL=$'\033[1;32my\033[0m'; N_LABEL=$'\033[1;31mn\033[0m'
    BOLD=$'\033[1m'
    ACCENT=$'\033[38;2;231;111;122m'
    GRAY=$'\033[38;2;128;132;142m'
    PURPLE=$ACCENT
fi
info() { printf '%s  %s%s\n' "$TEAL" "$*" "$RESET"; operation_log_event INFO "$*"; }
die() { printf '%s  Ошибка: %s%s\n' "$ROSE" "$*" "$RESET" >&2; exit 1; }
ask() { local value display_default=${3:-${2:-}}; [[ -t 0 ]] || die "Задайте параметр: $1"; IFS= read -r -p "$1${2:+ [$display_default]}: " value || return 1; value=$(trim_answer "$value"); printf '%s' "${value:-${2:-}}"; }
ask_required() {
    local value
    while true; do
        value=$(ask "$1") || return $?
        if [[ -n $value ]]; then printf '%s' "$value"; return 0; fi
        printf '  ! пустой ответ, повторите ввод\n' >&2
    done
}
ask_node_secret() {
    [[ -t 0 ]] || die 'Задайте REMNACUST_NODE_SECRET или введите ключ интерактивно'
    REMNACUST_NODE_SECRET=$(ask_required 'SECRET_KEY из панели') || return 1
    export REMNACUST_NODE_SECRET
}
trim_answer() {
    local value=$1
    value=${value#"${value%%[![:space:]]*}"}; value=${value%"${value##*[![:space:]]}"}
    printf '%s' "$value"
}
discard_pending_input() {
    [[ -t 0 ]] || return 0
    if command -v python3 >/dev/null; then
        python3 -c 'import sys,termios; termios.tcflush(sys.stdin.fileno(),termios.TCIFLUSH)' 2>/dev/null || true
    else
        local discarded attempt
        for ((attempt=0; attempt<64; attempt++)); do IFS= read -r -t .01 -N 4096 discarded || break; done
    fi
}
ask_yes_no() {
    local answer default=${2:-n} display_default=$N_LABEL
    [[ $default == y || $default == n ]] || die 'Некорректный ответ по умолчанию'
    [[ $default != y ]] || display_default=$Y_LABEL
    while true; do
        answer=$(ask "$1 $Y_LABEL/$N_LABEL" "$default" "$display_default") || return $?
        answer=$(trim_answer "$answer")
        [[ -n $answer ]] || answer=$default
        # Literal Cyrillic alternatives also work with the byte-oriented C locale.
        case "${answer,,}" in
            y|yes|д|Д|да|Да|дА|ДА) printf yes; return 0;;
            n|no|н|Н|нет|Нет|нЕт|неТ|НЕт|НеТ|нЕТ|НЕТ) printf no; return 0;;
            *) printf '  Введите %s/%s.\n' "$Y_LABEL" "$N_LABEL" >&2; discard_pending_input;;
        esac
    done
}
ask_confirmed_domain() {
    local title=$1 value=${2:-} answer
    while true; do
        [[ -n $value ]] || value=$(ask_required "$title") || return $?
        value=$(trim_answer "$value")
        if ! helper validate --domain "$value" >/dev/null; then
            [[ -t 0 ]] && ! $YES || return 1
            value=''; continue
        fi
        if [[ -t 0 ]] && ! $YES; then
            answer=$(ask_yes_no "Использовать домен $value?" y) || return $?
            if [[ $answer != yes ]]; then value=''; continue; fi
        fi
        printf '%s' "${value,,}"; return 0
    done
}
ask_menu_choice() {
    local answer maximum=$1
    while true; do
        answer=$(ask 'Действие') || return $?
        answer=$(trim_answer "$answer")
        if [[ $answer =~ ^[0-9]{1,2}$ ]] && ((10#$answer<=maximum)); then printf '%s' "$((10#$answer))"; return 0; fi
        printf '  Выберите номер от 0 до %s.\n' "$maximum" >&2
        discard_pending_input
    done
}
valid_version() { [[ $1 == latest || $1 =~ ^v?[0-9]+\.[0-9]+\.[0-9]+(-[A-Za-z0-9]+([.-][A-Za-z0-9]+)*)?$ ]]; }
download() { curl --fail --show-error --silent --location --retry 3 --connect-timeout 15 --max-time 600 --proto '=https' --proto-redir '=https' --tlsv1.2 "$1" -o "$2"; }
usage() {
    cat <<'HELP'
Remnacust · installer.sh
  sudo bash installer.sh
  sudo bash installer.sh COMMAND [--version latest|1.2.24] [--yes]

  install-panel             Установить панель: Docker, БД, кеш, HTTPS
  normalize-layout          Постоянный каталог панели/ноды (--component panel|node)
  cleanup-backups           Убрать старые копии конфигов в backups (все компоненты)
  install-subscription-page Установить страницу подписки
  upgrade-subscription-page Обновить выбранную страницу подписки
  manage-subscription-page  Список, запуск, остановка или перезапуск страниц
  configure-subscription-page Сменить панель и API-токен выбранной страницы
  manage-panel | manage-node Меню управления установленной панелью или нодой
  change-domain             Сменить домен --component panel|node|subscription-page
  show-config               Показать адреса и пути настроек без секретов
  install-node              Установить ноду и Xray; TLS/XHTTP по желанию
  upgrade-panel             Все процессы панели; БД и настройки сохраняются
  upgrade-node              Полное обновление ноды и встроенного Xray
  uninstall-panel           Удалить контейнеры панели; сохранить данные и копии
  uninstall-node            Удалить контейнеры ноды; сохранить конфигурацию
  uninstall-subscription-page Удалить выбранную страницу; сохранить настройки и данные
  migrate-remnawave-panel    Переход существующей панели на Remnacust
  migrate-remnawave-node     Переход существующей ноды на Remnacust
  migrate-remnawave-subscription-page Перенос страницы подписки с сохранением настроек
  migrate-marzban-panel      Перенос пользователей Marzban через API
  --check-release           Скачать и проверить выпуск без установки
  status                    Состояние установленных компонентов
  check-panel               Проверить DNS и HTTPS без изменения установки
  logs                      Журнал приложения, последние 100 строк
  start | stop | restart    Управление процессами приложения
  backup-panel              Копия БД и конфигурации панели
  restore-panel             Данные и ключи из копии; текущая версия сохраняется
  renew-node-certificate    Копирование обновлённого TLS и перезапуск ноды
  configure-node-site       Случайный новый сайт selfsteal; прежний сохраняется в копии
  renew-panel-certificate   Копирование обновлённого TLS и reload Caddy
  --help, -h                Эта справка

  --page-id ID              ID зарегистрированной страницы (из списка)
  --page-operation ACTION   list, status, logs, start, stop или restart
  --panel-url URL           HTTPS панели; auto для панели на этом сервере
  --panel-token-file FILE   Файл API-токена страницы с правами 0600
  --component COMPONENT    panel, node или subscription-page для управления
  --directory PATH          Каталог существующей установки
  --compose-file PATH       Основной Compose-файл при миграции
  --panel-ipv6 MODE         IPv6 egress панели: auto (по умолчанию), on или off
  --container NAME          Контейнер приложения при миграции
  --project-name NAME       Имя новой установки Compose
  --domain DOMAIN           Домен установки / новый домен для change-domain
  --net-admin               Добавить NET_ADMIN новой панели или устанавливаемой/обновляемой ноде
  --node-site-mode          standalone (отдельный HTTPS) или selfsteal (локальный HTTPS за Xray)
  --node-site-port          Порт отдельного HTTPS-сайта (по умолчанию 443)
  --node-inbound-port       Порт входа Xray для настройки профиля панели (по умолчанию 8443)
  --no-net-admin            Новая панель/нода без NET_ADMIN; при обновлении включённое право сохраняется
  --subscription-urls URLS  Один или два адреса сайта подписки через запятую; первый — основной
  --subscription-page       Установить сайт подписки / перенести найденный при миграции
  --no-subscription-page    Не устанавливать / не переносить существующий сайт подписки
  --subscription-port PORT Порт сайта на loopback для вашего reverse proxy (3010)
  --server-ip IP[,IP]        Публичные IP сервера для проверки A/AAAA (NAT)
  --port PORT               Порт панели на loopback / API ноды
  --proxy caddy|existing    Новый Caddy (по умолчанию) / собственный proxy
  --node-domain DOMAIN      TLS и Nginx для XHTTP/self-steal при установке или переносе ноды
  --email EMAIL             Email для регистрации ACME (панель и нода)
  --tls-method METHOD       auto (Caddy), http (нода), cloudflare, gcore, existing
  --cert-file PATH          Готовый fullchain.pem для --tls-method existing
  --key-file PATH           Его приватный ключ privkey.pem
  --dns-credentials PATH    Закрытый INI-файл выбранного DNS-провайдера
  --panel-ip IP[/CIDR]      Ограничить входящие подключения и ping адресом панели, кроме SSH
  --node-public-tcp-ports PORTS
                           С --panel-ip открыть TCP-порты клиентов, пример: 443,8443. none закрывает их
  --backup PATH             Каталог копии для restore-panel
  --yes                     Пропустить подтверждение выбранного действия
  --allow-disruption        upgrade-panel: пропустить диагностику автономности нод
  --source-url URL          Адрес Marzban для переноса
  --destination-url URL     Адрес уже установленной панели Remnacust
  --internal-squad UUID     Внутренний сквад для перенесённых пользователей
  --quota-mode remaining|total  Остаток квоты / полная квота (см. README)
  --dry-run                 Отчёт Marzban без записи пользователей
  --preserve-subhash        Перенос короткого токена подписки, если совместим

Версия запрашивается перед установкой/обновлением/миграцией; Enter = latest.
Подтверждение: y/n; Enter = n. Регистр и пробелы не важны.
Перед действиями CLI: apt update -y и apt upgrade -y (кроме проверки выпуска и фонового обновления панели).
Продолжение APT подтверждается автоматически. На вопросы настройки пакетов отвечайте в SSH-терминале.
Без терминала изменение пакетов требует SSH; --yes не выбирает настройки пакетов.
Справка, меню, выход и --dry-run пакеты не изменяют. Автоматической перезагрузки сервера нет.
После удаления доступна только новая установка через install-panel/install-node.
Установка и обновление: Ubuntu 22.04 / 24.04 / 26.04 LTS, Debian 12 / 13; amd64 / arm64.
SECRET_KEY виден при вводе или задаётся через REMNACUST_NODE_SECRET. В журналы он не записывается.
Существующие APP_SECRET, SECRET_KEY, БД, сети и тома не пересоздаются.
Если панель подключена к нескольким сетям Docker, сеть БД выбирается по DATABASE_URL и работающему контейнеру базы. Для внешней БД без Docker-алиаса укажите REMNACUST_DATABASE_NETWORK; сеть должна быть подключена к панели.
Новая панель: REMNACUST_BACKUP_PASSWORD задаёт пароль копий (16–256 ASCII без пробелов).
Без него установщик спрашивает пароль; Enter или запуск без терминала создаёт его.
Пароль сохраняется в закрытом backup-password.txt и показывается после установки.
HELP
}
show_menu() {
    local panel_note='' node_note='' panel_upgrade='Не установлена' node_upgrade='Не установлена' page_upgrade='Не установлена'
    local panel_available=false node_available=false page_available=false panel_install=true node_install=true service_available=false service_note='Компоненты не установлены'
    if component_installed panel; then panel_available=true; panel_install=false; panel_note='Уже установлена. Обновить: пункт 4; удалить: пункт 15.'; panel_upgrade=''; fi
    if component_installed node; then node_available=true; node_install=false; node_note='Уже установлена. Обновить: пункт 5; удалить: пункт 16.'; node_upgrade=''; fi
    if subscription_page_installed; then page_available=true; page_upgrade=''; fi
    if $panel_available || $node_available || $page_available; then service_available=true; service_note=''; fi
    terminal_banner
    terminal_server_card
    terminal_section 'Установка'
    terminal_action 1 'Установить панель' install-panel "$panel_note" "$panel_install"
    terminal_action 2 'Установить ноду и Xray' install-node "$node_note" "$node_install"
    terminal_action 3 'Установить страницу подписки' install-subscription-page
    terminal_section 'Обновление'
    terminal_action 4 'Обновить панель' upgrade-panel "$panel_upgrade" "$panel_available"
    terminal_action 5 'Обновить ноду и Xray' upgrade-node "$node_upgrade" "$node_available"
    terminal_action 6 'Обновить страницу подписки' upgrade-subscription-page "$page_upgrade" "$page_available"
    terminal_section 'Перенос'
    terminal_action 7 'Панель из Remnawave' migrate-remnawave-panel
    terminal_action 8 'Нода из Remnawave' migrate-remnawave-node
    terminal_action 9 'Пользователи из Marzban' migrate-marzban-panel
    terminal_action 10 'Страница подписки из Remnawave' migrate-remnawave-subscription-page
    terminal_section 'Обслуживание'
    terminal_action 11 'Проверить выпуск' --check-release
    terminal_action 12 'Состояние компонентов' status
    terminal_action 13 'Управление компонентами' ''
    terminal_action 14 'Логи, запуск и резервные копии' '' "$service_note" "$service_available"
    terminal_section 'Удаление'
    terminal_text 'Данные, тома, настройки и резервные копии сохраняются.' '      ' '      ' "$DIM"
    terminal_action 15 'Удалить панель' uninstall-panel "$panel_upgrade" "$panel_available"
    terminal_action 16 'Удалить ноду' uninstall-node "$node_upgrade" "$node_available"
    terminal_action 17 'Удалить страницу подписки' uninstall-subscription-page "$page_upgrade" "$page_available"
    terminal_rule
    terminal_action 0 Выход ''
    printf '\n'
}
terminal_width() {
    local width=${COLUMNS:-}
    [[ $width =~ ^[0-9]{1,3}$ ]] || width=$(tput cols 2>/dev/null || printf 80)
    [[ $width =~ ^[0-9]{1,3}$ ]] || width=80
    ((width < 24)) && width=24
    ((width > 88)) && width=88
    printf '%s' "$width"
}
terminal_rule() {
    local width; width=$(terminal_width)
    printf '  %s' "$DIM"
    printf '%*s' "$((width-4))" '' | tr ' ' '-'
    printf '%s\n' "$RESET"
}
terminal_section() {
    printf '\n'
    terminal_text "$1" '  ' '  ' "$BOLD"
    terminal_rule
}
terminal_banner() {
    printf '\n  %s▂▄▆█▆▄▂%s  %sREMNACUST%s\n' "$ACCENT" "$RESET" "$BOLD" "$RESET"
    terminal_text 'Установка и обслуживание' '  ' '  ' "$DIM"
}
terminal_text() {
    local LC_ALL=C.UTF-8
    local text prefix=${2:-'  '} continuation=${3:-${2:-'  '}} color=${4:-} width available line
    text=$(printf '%s' "$1" | LC_ALL=C tr -d '\000-\037\177')
    width=$(terminal_width)
    while [[ -n $text ]]; do
        available=$((width-${#prefix}))
        ((available > 0)) || available=1
        if ((${#text} > available)); then
            line=${text:0:available}
            if [[ $line == *' '* ]]; then line=${line% *}; fi
        else line=$text; fi
        printf '%s%s%s%s\n' "$prefix" "$color" "$line" "$RESET"
        text=${text:${#line}}
        text=${text#"${text%%[![:space:]]*}"}
        prefix=$continuation
    done
}
terminal_value() {
    local LC_ALL=C.UTF-8
    local padding prefix
    if (($(terminal_width) >= 64)); then
        padding=$((14-${#1})); ((padding > 0)) || padding=1
        printf -v prefix '  %s%*s' "$1" "$padding" ''
        terminal_text "$2" "$prefix" '                ' "$BOLD"
    else
        terminal_text "$1: $2" '  ' '    '
    fi
}
terminal_server_card() {
    local system='Linux' memory='—' available='—' panel='не установлена' node='не установлена'
    [[ ! -r /etc/os-release ]] || system=$(sed -n 's/^PRETTY_NAME="\(.*\)"$/\1/p' /etc/os-release)
    [[ ! -r /proc/meminfo ]] || read -r memory available < <(awk '/^MemTotal:/ {total=$2} /^MemAvailable:/ {available=$2} END {printf "%.1f %.1f\n",total/1048576,available/1048576}' /proc/meminfo)
    component_installed panel && panel='установлена'
    component_installed node && node='установлена'
    printf '\n'
    terminal_value 'Система' "$system"
    terminal_value 'Архитектура' "$(uname -m) · $(uname -r)"
    terminal_value 'Память' "$memory GiB · доступно $available GiB"
    terminal_value 'Панель' "$panel"
    terminal_value 'Нода' "$node"
}
terminal_action() {
    local LC_ALL=C.UTF-8
    local number=$1 title=$2 command=${3:-} note=${4:-} available=${5:-true} number_color=$ACCENT padding width first remaining command_prefix='      '
    [[ $available != false ]] || number_color=$GRAY
    width=$(terminal_width)
    if ((width >= 74)); then
        padding=$((30-${#title})); ((padding > 0)) || padding=1
        printf '  %s%2s%s  %s%s%s' "$number_color" "$number" "$RESET" "$BOLD" "$title" "$RESET"
        [[ -z $command ]] || printf '%*s%s%s%s' "$padding" '' "$DIM" "$command" "$RESET"
        printf '\n'
    else
        first=$title
        if ((${#title} > width-6)); then
            first=${title:0:width-6}
            [[ $first != *' '* ]] || first=${first% *}
        fi
        printf '  %s%2s%s  %s%s%s\n' "$number_color" "$number" "$RESET" "$BOLD" "$first" "$RESET"
        remaining=${title:${#first}}; remaining=${remaining#"${remaining%%[![:space:]]*}"}
        [[ -z $remaining ]] || terminal_text "$remaining" '      ' '      ' "$BOLD"
        ((width >= 32)) || command_prefix='  '
        [[ -z $command ]] || terminal_text "$command" "$command_prefix" "$command_prefix" "$DIM"
    fi
    [[ -z $note ]] || terminal_text "$note" '      ' '      ' "$DIM"
}
parse_args() {
    while (($#)); do
        case "$1" in
            manage-panel|manage-node|configure-node-site|change-domain|show-config|install-subscription-page|upgrade-subscription-page|uninstall-subscription-page|manage-subscription-page|configure-subscription-page|normalize-layout|cleanup-backups|install-panel|install-node|upgrade-panel|upgrade-node|uninstall-panel|uninstall-node|migrate-remnawave-panel|migrate-remnawave-node|migrate-remnawave-subscription-page|migrate-marzban-panel|--check-release|status|check-panel|logs|start|stop|restart|backup-panel|restore-panel|renew-node-certificate|renew-panel-certificate)
                [[ -z $ACTION ]] || die 'Укажите одно действие'; ACTION=$1 ;;
            --panel-ipv6|--node-site-mode|--node-site-port|--node-inbound-port|--node-public-tcp-ports|--page-id|--page-operation|--panel-url|--panel-token-file|--version|--component|--directory|--compose-file|--container|--project-name|--domain|--subscription-urls|--subscription-port|--server-ip|--port|--proxy|--node-domain|--email|--tls-method|--cert-file|--key-file|--dns-credentials|--panel-ip|--backup|--source-url|--destination-url|--internal-squad|--quota-mode)
                (($#>=2)) && [[ -n $2 && $2 != --* ]] || die "Нужно значение после $1"
                case "$1" in
                    --panel-ipv6) PANEL_IPV6_MODE=$2; PANEL_IPV6_MODE_SET=true;;
                    --node-site-mode) NODE_SITE_MODE=$2;; --node-site-port) NODE_SITE_PORT=$2;; --node-inbound-port) NODE_INBOUND_PORT=$2;;
                    --node-public-tcp-ports) NODE_PUBLIC_TCP_PORTS=$2;;
                    --page-id) PAGE_ID=$2;; --page-operation) PAGE_OPERATION=$2;; --panel-url) PAGE_PANEL_URL=$2;; --panel-token-file) PAGE_TOKEN_FILE=$2;;
                    --version) VERSION=$2;; --component) COMPONENT=$2;; --directory) DIRECTORY=$2;; --compose-file) COMPOSE_FILE=$2;;
                    --container) CONTAINER=$2;; --project-name) PROJECT=$2;; --domain) DOMAIN=$2;; --port) PORT=$2;; --proxy) PROXY=$2; PROXY_SET=true;;
                    --subscription-urls) SUBSCRIPTION_URLS=$2; SUBSCRIPTION_SET=true;;
                    --subscription-port) SUBSCRIPTION_PORT=$2; SUBSCRIPTION_SET=true;;
                    --server-ip) SERVER_IPS=$2;;
                    --node-domain) NODE_DOMAIN=$2;; --email) EMAIL=$2;; --tls-method) TLS_METHOD=$2;; --cert-file) CERT_FILE=$2;; --key-file) KEY_FILE=$2;; --dns-credentials) DNS_CREDENTIALS=$2;; --panel-ip) PANEL_IP=$2;; --backup) BACKUP=$2;;
                    --source-url) MARZBAN_URL=$2;; --destination-url) DESTINATION_URL=$2;; --internal-squad) INTERNAL_SQUAD=$2;; --quota-mode) QUOTA_MODE=$2;;
                esac; shift ;;
            --subscription-page|--no-subscription-page)
                $SUBSCRIPTION_PAGE_SET && die 'Выберите один вариант установки сайта подписки'
                SUBSCRIPTION_PAGE_SET=true; [[ $1 != --subscription-page ]] || SUBSCRIPTION_PAGE=true;;
            --net-admin|--no-net-admin)
                $PANEL_NET_ADMIN_SET && die 'Выберите один вариант NET_ADMIN для панели'
                PANEL_NET_ADMIN_SET=true; [[ $1 != --net-admin ]] || PANEL_NET_ADMIN=true;;
            --allow-disruption) ALLOW_DISRUPTION=true;;
            --yes) YES=true;; --dry-run) DRY_RUN=true;; --preserve-subhash) PRESERVE_SUBHASH=true;;
            --help|-h) usage; return 10;; *) die "Неизвестная команда или параметр: $1";;
        esac; shift
    done
    [[ $REPO =~ ^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$ ]] || die 'Некорректный REMNACUST_REPOSITORY'
    [[ $ROOT == /* && $ROOT != / && $ROOT != /opt && $ROOT != /usr ]] || die 'Некорректный корневой каталог'
    [[ -z $VERSION ]] || valid_version "$VERSION" || die 'Версия: latest или SemVer'
    [[ -z $COMPONENT || $COMPONENT == panel || $COMPONENT == node || $COMPONENT == subscription-page ]] || die 'Компонент: panel, node или subscription-page'
    if [[ $COMPONENT == subscription-page ]]; then
        case "$ACTION" in status|logs|start|stop|restart|show-config|change-domain|cleanup-backups|*subscription-page) ;; *) die 'Этот компонент доступен только в командах управления страницами';; esac
    fi
    [[ $PROXY == caddy || $PROXY == existing ]] || die 'Proxy: caddy или existing'
    [[ $PANEL_IPV6_MODE == auto || $PANEL_IPV6_MODE == on || $PANEL_IPV6_MODE == off ]] || die 'IPv6: auto, on или off'
    [[ $PANEL_IPV6_MODE_SET == false || -z $ACTION || $ACTION == install-panel || $ACTION == upgrade-panel || $ACTION == migrate-remnawave-panel ]] || die '--panel-ipv6 доступен для установки, обновления и переноса панели'
    [[ -z $ACTION || $ACTION == install-panel || $ACTION == install-subscription-page || $SUBSCRIPTION_SET == false ]] || die '--subscription-urls доступен для новой панели; обновление сохраняет существующие адреса подписки'
    [[ -z $ACTION || $ACTION == install-panel || $ACTION == upgrade-panel || $ACTION == migrate-remnawave-panel || $SUBSCRIPTION_PAGE_SET == false ]] || die 'Установка сайта подписки доступна для новой панели или миграции Remnawave'
    [[ -z $ACTION || $ACTION == install-panel || $ACTION == install-node || $ACTION == upgrade-node || $ACTION == migrate-remnawave-node || $PANEL_NET_ADMIN_SET == false ]] || die '--net-admin/--no-net-admin доступны для новой панели, установки, переноса или обновления ноды'
    [[ -z $TLS_METHOD || $TLS_METHOD =~ ^(auto|http|cloudflare|gcore|existing)$ ]] || die 'Способ TLS: auto, http, cloudflare, gcore или existing'
    [[ -z $NODE_SITE_MODE || $NODE_SITE_MODE == selfsteal || $NODE_SITE_MODE == standalone ]] || die 'Режим сайта: selfsteal или standalone'
    local website_port
    for website_port in "${NODE_SITE_PORT:-443}" "${NODE_INBOUND_PORT:-8443}"; do
        [[ $website_port =~ ^[0-9]{1,5}$ ]] && ((10#$website_port >= 1 && 10#$website_port <= 65535)) || die 'Порт должен быть от 1 до 65535'
    done
    [[ -z $NODE_SITE_MODE$NODE_SITE_PORT$NODE_INBOUND_PORT || $ACTION == install-node || $ACTION == migrate-remnawave-node || ( $ACTION == change-domain && $COMPONENT == node ) ]] || die 'Параметры сайта ноды доступны при установке, переносе и смене домена ноды'
    [[ -z $NODE_PUBLIC_TCP_PORTS || $ACTION == install-node || $ACTION == migrate-remnawave-node ]] || die '--node-public-tcp-ports доступен при установке и переносе ноды'
    [[ -z $NODE_PUBLIC_TCP_PORTS || -n $PANEL_IP ]] || die 'При явном --node-public-tcp-ports укажите --panel-ip'
    [[ $ACTION == install-* || $ACTION == migrate-remnawave-node || $ACTION == change-domain || -z $TLS_METHOD$CERT_FILE$KEY_FILE$DNS_CREDENTIALS$EMAIL$NODE_DOMAIN ]] || die 'Параметры TLS доступны при установке, переносе ноды и смене домена; обновление сохраняет ваш proxy и сертификаты'
    [[ $QUOTA_MODE == remaining || $QUOTA_MODE == total ]] || die 'Quota: remaining или total'
    [[ $ALLOW_DISRUPTION == false || $ACTION == upgrade-panel ]] || die '--allow-disruption доступен только для upgrade-panel'
    if [[ $ACTION != migrate-marzban-panel ]] && { $DRY_RUN || $PRESERVE_SUBHASH || [[ -n $MARZBAN_URL$DESTINATION_URL$INTERNAL_SQUAD ]]; }; then die 'Параметры Marzban предназначены только для migrate-marzban-panel'; fi
}
subscription_page_installed() {
    if command -v python3 >/dev/null && python3 - "$ROOT" <<'PY'
import json,sys
from pathlib import Path
root=Path(sys.argv[1])
def load(path):
    try:
        if path.is_symlink() or not path.is_file() or path.stat().st_size>1024*1024:return {}
        value=json.loads(path.read_text())
        return value if isinstance(value,dict) else {}
    except (OSError,ValueError):return {}
def present(item):
    try:
        directory=Path(item.get('directory',''))
        files=item.get('composeFiles',[])
        return not item.get('uninstalled') and directory.is_absolute() and directory.is_dir() and not directory.is_symlink() and isinstance(files,list) and bool(files) and all(isinstance(value,str) and (path:=directory/value).is_file() and not path.is_symlink() for value in files)
    except (OSError,TypeError,ValueError):return False
try:
    folder=root/'registry/subscription-pages'
    if not folder.is_symlink():
        for path in folder.glob('*.json'):
            if present(load(path)):raise SystemExit(0)
    panel=load(root/'registry/panel.json')
    if not panel.get('uninstalled'):
        if panel.get('subscriptionPage') and present(panel):raise SystemExit(0)
        migrated=panel.get('subscriptionMigration')
        if isinstance(migrated,dict) and present(migrated):raise SystemExit(0)
except (OSError,TypeError,ValueError):pass
raise SystemExit(1)
PY
    then return 0; fi
    command -v docker >/dev/null || return 1
    local image rows
    rows=$(docker ps --all --format '{{.Image}}' 2>/dev/null) || return 1
    while IFS= read -r image; do
        case "${image%%@*}" in
            ghcr.io/lottman/remnacust-subscription-page|ghcr.io/lottman/remnacust-subscription-page:*|remnawave/subscription-page|remnawave/subscription-page:*|docker.io/remnawave/subscription-page|docker.io/remnawave/subscription-page:*|ghcr.io/remnawave/subscription-page|ghcr.io/remnawave/subscription-page:*) return 0;;
        esac
    done <<< "$rows"
    return 1
}
component_installed() {
    local component=$1 directory="$ROOT/$1" registry="$ROOT/registry/$1.json" file
    if [[ -f $registry && ! -L $registry ]] && command -v python3 >/dev/null; then
        directory=$(python3 - "$registry" "$component" <<'PY'
import json,sys
try:
    state=json.load(open(sys.argv[1]))
    if state.get('component')!=sys.argv[2] or state.get('uninstalled'): raise SystemExit(1)
    print(state['directory'])
except (OSError,ValueError,KeyError,TypeError): raise SystemExit(1)
PY
        ) || directory="$ROOT/$component"
    fi
    [[ -z $DIRECTORY || $COMPONENT != "$component" ]] || directory=$DIRECTORY
    if ! retired_installation "$component" && [[ ! -f $directory/.remnacust-uninstalled && -d $directory && ! -L $directory ]]; then
        for file in compose.json compose.yml compose.yaml docker-compose.yml docker-compose.yaml Dockerfile; do
            [[ ! -f $directory/$file || -L $directory/$file ]] || return 0
        done
    fi
    [[ -n $(component_containers "$component") || -n $(component_project_containers "$component") ]]
}
component_containers() {
    # Also find installations made before the registry existed, including stopped containers.
    command -v docker >/dev/null || return 0
    local component=$1 main=remnawave project="${PROJECT:-remnacust-$1}" rows id name image
    [[ $component != node ]] || main=remnanode
    rows=$(docker ps --all --filter "label=com.docker.compose.service=$main" --format '{{.ID}}|{{.Label "com.docker.compose.project"}}|{{.Image}}' 2>/dev/null) || return 0
    while IFS='|' read -r id name image; do
        [[ -n $id ]] || continue
        if [[ $name == "$project" || $image == *remnacust-"$component"* ]]; then printf '%s\n' "$id"; fi
    done <<< "$rows"
}
component_project_containers() {
    command -v docker >/dev/null || return 0
    docker ps --all --quiet --filter "label=com.docker.compose.project=${PROJECT:-remnacust-$1}" 2>/dev/null || true
    docker ps --all --quiet --filter "label=io.remnacust.installer-managed=$1" 2>/dev/null || true
}
assert_fresh_target() {
    local directory="${DIRECTORY:-$ROOT/$COMPONENT}" project="${PROJECT:-remnacust-$COMPONENT}" existing
    component_installed "$COMPONENT" && die "$COMPONENT уже установлен (в том числе остановленные контейнеры). Используйте upgrade-$COMPONENT; для старой установки укажите --directory или --container."
    if [[ -e $ROOT/registry/$COMPONENT.json || -L $ROOT/registry/$COMPONENT.json ]]; then
        retired_installation "$COMPONENT" || die 'Найдена запись установки, но её файлы недоступны. Проверьте каталог; новая установка поверх неё не выполняется.'
    fi
    [[ $directory == /* && $directory != / && ! -L $directory ]] || die 'Укажите безопасный абсолютный каталог'
    if [[ -d $directory && -n $(find "$directory" -mindepth 1 -maxdepth 1 -print -quit) ]]; then
        if [[ -n $DIRECTORY ]] || ! retired_installation "$COMPONENT"; then
            die "Каталог $directory не пуст. Используйте upgrade/migrate или другой --directory."
        fi
    fi
    if command -v docker >/dev/null; then
        existing=$(docker ps --all --filter "label=com.docker.compose.project=$project" --format '{{.Names}} · {{.Label "com.docker.compose.project.working_dir"}}' 2>/dev/null) || die 'Не удалось проверить контейнеры: Docker daemon недоступен. Запустите Docker и повторите проверку.'
        [[ -z $existing ]] || die "Проект $project уже существует: $existing. Используйте upgrade/migrate с --directory."
    fi
}
retired_installation() {
    [[ -f $ROOT/registry/$1.json && ! -L $ROOT/registry/$1.json ]] || return 1
    command -v python3 >/dev/null || return 1
    python3 - "$ROOT/registry/$1.json" "$1" <<'PY'
import json,sys
try:
    s=json.load(open(sys.argv[1]))
    raise SystemExit(0 if isinstance(s,dict) and s.get('component')==sys.argv[2] and s.get('uninstalled') is True else 1)
except (OSError,ValueError,TypeError):raise SystemExit(1)
PY
}
assert_not_uninstalled() {
    case "$ACTION" in start|restart|restore-panel)
        if retired_installation "$COMPONENT" || [[ -n $DIRECTORY && -f $DIRECTORY/.remnacust-uninstalled || -n $DEPLOY && -f $DEPLOY/.remnacust-uninstalled ]]; then
            die "$COMPONENT удалён. Доступна только новая установка: remnacust install-$COMPONENT. Прежние данные сохраняются."
        fi;;
    esac
}
project_has_volumes() {
    docker volume ls --quiet > "$WORK/existing-volumes" || die 'Не удалось проверить тома: Docker недоступен'
    python3 - "$WORK/existing-volumes" "$1" <<'PY'
import sys
raise SystemExit(0 if any(n.startswith(sys.argv[2]+'_') for n in open(sys.argv[1]).read().splitlines()) else 1)
PY
}
select_fresh_target() {
    local stamp project="${PROJECT:-remnacust-$COMPONENT}" collision=false
    stamp="$(date -u +%Y%m%d%H%M%S)-$$"
    REINSTALL_RECORD=''
    if retired_installation "$COMPONENT"; then
        REINSTALL_RECORD="$WORK/retired-registry.json"
        install -m 0600 "$ROOT/registry/$COMPONENT.json" "$REINSTALL_RECORD"
        [[ -n $PROJECT ]] || project="remnacust-$COMPONENT-$stamp"
        [[ -n $DIRECTORY ]] || DIRECTORY="$ROOT/$COMPONENT"
        if [[ -d $DIRECTORY && -n $(find "$DIRECTORY" -mindepth 1 -maxdepth 1 -print -quit) ]]; then
            python3 - "$DIRECTORY" <<'PY'
import json,subprocess,sys
directory=sys.argv[1]
ids=subprocess.run(['docker','ps','--all','--quiet'],capture_output=True,text=True,check=True).stdout.split()
containers=json.loads(subprocess.run(['docker','inspect',*ids],capture_output=True,text=True,check=True).stdout) if ids else []
for item in containers:
 labels=item.get('Config',{}).get('Labels') or {}
 paths=[labels.get('com.docker.compose.project.working_dir',''),*labels.get('com.docker.compose.project.config_files','').split(','),*[mount.get('Source','') for mount in item.get('Mounts',[])]]
 if any(path==directory or path.startswith(directory+'/') for path in paths):raise SystemExit('Каталог используется другим контейнером; новая установка остановлена без переноса файлов')
PY
            local retired_path="$ROOT/backups/reinstalled-$COMPONENT-$stamp"
            mkdir -p "$ROOT/backups"
            mv -- "$DIRECTORY" "$retired_path"
            info "Файлы удалённой установки сохранены: $retired_path"
        fi
        info 'Рабочий каталог постоянный; прежние данные находятся в backups и сохранённых томах.'
    fi
    if project_has_volumes "$project"; then collision=true; fi
    if $collision; then
        [[ -z $PROJECT ]] || die "Тома проекта $PROJECT уже существуют. Для новой установки укажите другое --project-name; прежние данные сохраняются."
        project="remnacust-$COMPONENT-$stamp"
        [[ -n $DIRECTORY ]] || DIRECTORY="$ROOT/$COMPONENT"
        info 'Прежние тома сохраняются; для новой установки выбран отдельный проект Docker.'
    fi
    PROJECT=$project
    info "Каталог: ${DIRECTORY:-$ROOT/$COMPONENT} · проект: $PROJECT"
}
archive_retired_registry() {
    [[ -n $REINSTALL_RECORD ]] || return 0
    local snapshot="$ROOT/backups/reinstall-$COMPONENT-$(date -u +%Y%m%dT%H%M%SZ)-$$"
    cmp -- "$REINSTALL_RECORD" "$ROOT/registry/$COMPONENT.json" >/dev/null || die 'Запись прежней установки изменилась; повторите установку'
    install -d -m 0700 "$snapshot"
    install -m 0600 "$REINSTALL_RECORD" "$snapshot/registry.json"
    info "Параметры прежней установки сохранены: $snapshot/registry.json"
}
confirm() {
    $YES && return 0
    local answer
    answer=$(ask_yes_no "$1. Продолжить?") || exit 1
    [[ $answer == yes ]] || { info 'Действие отменено'; exit 0; }
}
cleanup() {
    local result=0
    if [[ -n ${DOMAIN_PLAN:-} && -f $DOMAIN_PLAN && -n ${HELPER_ROOT:-} ]]; then
        python3 -I "$HELPER_ROOT/management.py" rollback --root "$ROOT" --plan "$DOMAIN_PLAN" || { result=$?; printf '  Не удалось завершить откат. План восстановления: %s\n' "$DOMAIN_PLAN" >&2; }
    fi
    if [[ -n $WORK && -f $WORK/.installer-owned ]]; then rm -rf -- "$WORK" || result=$?; fi
    return "$result"
}
operation_log_event() {
    $OPERATION_LOG_ACTIVE || return 0
    printf '[%s] %s %s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$1" "${2:-}" >> "$LOG"
}
operation_interrupted() {
    local signal=$1 result=$2
    operation_log_event INTERRUPTED "signal=$signal"
    if $CHANGED && [[ -n $BACKUP ]]; then recover "$result"; fi
    exit "$result"
}
operation_log_error() {
    local result=$1 line=$2 context=$3
    operation_log_event ERROR "exit=$result line=$line functions=$context"
    return "$result"
}
operation_log_finish() {
    local result=$1 cleanup_status=0
    trap - EXIT ERR INT TERM HUP
    set +e
    cleanup || cleanup_status=$?
    ((result != 0 || cleanup_status == 0)) || result=$cleanup_status
    if $OPERATION_LOG_ACTIVE; then
        operation_log_event FINISH "action=$ACTION exit=$result elapsed=$((SECONDS-OPERATION_STARTED))s"
        if [[ -n $OPERATION_STDERR ]]; then exec 2>&"$OPERATION_STDERR"; exec {OPERATION_STDERR}>&-; fi
        [[ -z $OPERATION_LOG_PID ]] || wait "$OPERATION_LOG_PID"
        if ((result)); then printf '\n  Действие не завершено (код %s). Подробный журнал: %s\n  Просмотр: sudo less -- %q\n' "$result" "$LOG" "$LOG" >&2
        else printf '  Подробный журнал: %s (будет заменён при следующем действии).\n' "$LOG"; fi
    fi
    exit "$result"
}
start_operation_log() {
    [[ $EUID == 0 && $(uname -s) == Linux ]] || die 'Нужен root на Linux'
    [[ ! -L $ROOT && ! -L $ROOT/logs ]] || die 'Каталог журнала не может быть символической ссылкой'
    install -d -m 0700 "$ROOT/logs"
    command -v flock >/dev/null || die 'Нужен util-linux (flock)'
    [[ ! -L $ROOT/logs/.operation.lock ]] || die 'Некорректный файл блокировки журнала'
    exec 8>"$ROOT/logs/.operation.lock"
    flock -n 8 || die 'Другое действие ещё выполняется; предыдущий журнал сохранён'
    local created kind=${COMPONENT:-maintenance}
    case "$ACTION" in
        *subscription-page) kind=subscription-page;;
        *panel|renew-panel-certificate) kind=panel;;
        *node|renew-node-certificate|configure-node-site) kind=node;;
    esac
    case "$ACTION" in status|logs|show-config|check-panel|--check-release) kind=diagnostics;; esac
    case "$kind" in panel|node|subscription-page|maintenance|diagnostics) ;; *) die 'Некорректный компонент журнала';; esac
    created=$(mktemp "$ROOT/logs/.installer-log.XXXXXXXX")
    chmod 0600 "$created"
    LOG="$ROOT/logs/installer-$kind.log"
    mv -fT -- "$created" "$LOG"
    OPERATION_LOG_ACTIVE=true; OPERATION_STARTED=$SECONDS
    trap 'operation_log_finish "$?"' EXIT
    trap 'operation_log_error "$?" "$LINENO" "${FUNCNAME[*]}"' ERR
    trap 'operation_interrupted INT 130' INT
    trap 'operation_interrupted TERM 143' TERM
    trap 'operation_interrupted HUP 129' HUP
    operation_log_event START "action=$ACTION requested=${VERSION:-latest} architecture=$(uname -m) kernel=$(uname -r)"
    printf '  Подробный журнал: %s\n' "$LOG"
    exec {OPERATION_STDERR}>&2
    exec 2> >(tee -a -- "$LOG" >&"$OPERATION_STDERR")
    OPERATION_LOG_PID=$!
}
report_update_progress() {
    [[ -n ${REMNACUST_UPDATE_JOB:-} && -n ${HELPER_ROOT:-} ]] || return 0
    python3 "$HELPER_ROOT/update-agent.py" --root "$ROOT" progress --job "$REMNACUST_UPDATE_JOB" \
        --stage "$1" --label "$2" --event "$3" >> "$LOG" 2>&1 || true
}
step() {
    local title=$1 pid status=0 i=0 display width stage=preparation started=$SECONDS; shift
    case "$1" in
        fetch_source) stage=checking;;
        prepare_image|prepare_subscription_image) stage=download;;
        backup_panel_data) stage=backup;;
        wait_ready) stage=readiness;;
        verify_database) stage=verifying;;
        compose) stage=applying;;
    esac
    [[ -n $LOG ]] || die 'Не настроен журнал операции'
    operation_log_event STEP "started: $title"
    report_update_progress "$stage" "$title" running
    "$@" >> "$LOG" 2>&1 & pid=$!
    local LC_ALL=C.UTF-8
    if [[ -t 1 && -n $ACCENT ]]; then
        local -a frames=('⠋' '⠙' '⠹' '⠸' '⠼' '⠴' '⠦' '⠧' '⠇' '⠏')
        while kill -0 "$pid" 2>/dev/null; do
            width=$(terminal_width); display=$title
            ((${#display} <= width-5)) || display="${display:0:width-6}…"
            printf '\r  %s%s%s %s' "$ACCENT" "${frames[i%10]}" "$RESET" "$display"
            i=$((i+1)); sleep .12
        done
        printf '\r\033[2K'
    else
        terminal_text "… $title" '  ' '    '
    fi
    wait "$pid" || status=$?
    operation_log_event STEP "finished: $title; exit=$status elapsed=$((SECONDS-started))s"
    if ((status)); then report_update_progress "$stage" "$title" failed
    else report_update_progress "$stage" "$title" done; fi
    if ((status)); then printf '%s  × %s · журнал: %s%s\n' "$ROSE" "$title" "$LOG" "$RESET" >&2; return "$status"; fi
    info "✓ $title"
}
package_step() {
    if [[ -n $OPERATION_STDERR ]] && [[ -t $OPERATION_STDERR ]]; then
        package_step_command "$@" 2>&"$OPERATION_STDERR"
    else package_step_command "$@"; fi
}
package_step_command() {
    local title=$1 operation=$2 status=0 plan='' stage=checking; shift 2
    [[ -z ${SOURCE:-} ]] || stage=preparation
    local -a apt_command=(apt-get -y -o DPkg::Lock::Timeout=120 -o APT::Get::Assume-No=false "$operation" "$@")
    command -v apt-get >/dev/null || die 'Нужен APT: системные пакеты обновляются на сервере Ubuntu/Debian'
    info "$title"
    [[ -z ${LOG:-} ]] || printf 'APT %s: started\n' "$operation" >> "$LOG"
    report_update_progress "$stage" "$title" running
    if [[ ! -t 0 || ! -t 1 || ! -t 2 ]]; then
        if [[ $operation != update ]]; then
            plan=$(mktemp "${WORK:-${TMPDIR:-/tmp}}/remnacust-apt-plan.XXXXXXXX") || return $?
            LC_ALL=C DEBIAN_FRONTEND=readline NEEDRESTART_MODE=l "${apt_command[@]}" --simulate > "$plan" 2>&1 || status=$?
            if ((status)); then
                cat -- "$plan" >&2; rm -f -- "$plan"
                report_update_progress "$stage" "$title" failed
                return "$status"
            fi
            if grep -Eq '^(Inst|Conf|Remv) ' "$plan" || ! grep -Eq '^0 upgraded, 0 newly installed, 0 to remove' "$plan"; then
                cat -- "$plan" >&2; rm -f -- "$plan"
                printf 'Системные пакеты требуют обновления в SSH-терминале для возможных вопросов настройки dpkg/debconf. Продолжение APT подтверждается автоматически (-y); --yes не выбирает настройки пакетов.\n' >&2
                report_update_progress "$stage" 'Обновите системные пакеты в SSH-терминале' failed
                return 75
            fi
            rm -f -- "$plan"
        fi
    fi
    if $OPERATION_LOG_ACTIVE && [[ -t 0 && -t 1 && -t 2 ]]; then
        command -v script >/dev/null || die 'Нужен util-linux (script) для интерактивного журнала APT'
        local package_command
        printf -v package_command '%q ' env DEBIAN_FRONTEND=readline NEEDRESTART_MODE=l "${apt_command[@]}"
        script --quiet --return --flush --append --echo never --log-out "$LOG" --command "$package_command" || status=$?
    elif $OPERATION_LOG_ACTIVE; then
        DEBIAN_FRONTEND=readline NEEDRESTART_MODE=l "${apt_command[@]}" 2>&1 | tee -a -- "$LOG" || status=$?
    else
        DEBIAN_FRONTEND=readline NEEDRESTART_MODE=l "${apt_command[@]}" || status=$?
    fi
    [[ -z ${LOG:-} ]] || printf 'APT %s: exit %s\n' "$operation" "$status" >> "$LOG"
    if ((status)); then
        report_update_progress "$stage" "$title" failed
        printf 'Обновление системных пакетов не завершено (код %s). Действие остановлено; исправьте ошибку APT/dpkg и повторите команду.\n' "$status" >&2
        return "$status"
    fi
    report_update_progress "$stage" "$title" done
    info "✓ $title"
}
update_system_packages() {
    [[ $ACTION != --check-release ]] || return 0
    if $DRY_RUN; then
        info 'Пробный запуск: системные пакеты не изменяются'
        return 0
    fi
    case "$ACTION" in install-*|upgrade-*|migrate-remnawave-*) supported_os_codename >/dev/null || return $?;; esac
    if [[ $ACTION == upgrade-panel && ${REMNACUST_UPDATE_JOB:-} =~ ^[a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12}$ &&
          ${REMNACUST_RELEASE_ENTRY_FILE:-} == "$ROOT/control/release-${REMNACUST_UPDATE_JOB}.sh" &&
          ( ! -t 0 || ! -t 1 || ! -t 2 ) ]]; then
        info 'Обновление панели без APT. Обслуживание ОС отложено: выполните обновление системных пакетов отдельно в SSH-терминале.'
        report_update_progress checking 'Обслуживание ОС отложено до SSH; обновляется только панель' done
        return 0
    fi
    package_step 'Обновление списка системных пакетов' update -o APT::Update::Error-Mode=any || return $?
    package_step 'Обновление системных пакетов' upgrade --with-new-pkgs || return $?
    if [[ -f /var/run/reboot-required ]]; then
        info 'Системе нужна перезагрузка. Выполните её отдельно в удобное время; установщик сервер не перезагружает.'
    fi
}
helper() {
    if $OPERATION_LOG_ACTIVE; then python3 "$HELPER" "$@"
    elif [[ -n ${LOG:-} ]]; then python3 "$HELPER" "$@" 2> >(tee -a -- "$LOG" >&2)
    else python3 "$HELPER" "$@"; fi
}
get() { helper get --state "$STATE" --key "$1"; }
compose() {
    local -a args=(); local file
    for file in "${FILES[@]}"; do args+=(-f "$file"); done
    docker compose --project-name "$PROJECT" --project-directory "$DEPLOY" "${args[@]}" "$@"
}
load_state() {
    [[ -f $STATE ]] || die 'Установка не зарегистрирована; используйте migrate-remnawave-panel/node'
    DEPLOY=$(get directory); PROJECT=$(get project)
    mapfile -t FILES < <(get composeFiles); mapfile -t APPS < <(get applications); mapfile -t EXTRAS < <(get extraServices)
    ((${#FILES[@]}&&${#APPS[@]})) || die 'Неполные метаданные установки'
}
capture_running_apps() {
    local service id
    RUNNING_APPS=()
    for service in "${APPS[@]}"; do
        id=$(compose ps --all --quiet "$service")
        if [[ -n $id && $(docker inspect --format '{{.State.Running}}' "$id") == true ]]; then
            RUNNING_APPS+=("$service")
        fi
    done
}
start_selected_apps() {
    local service
    local -a stopped=()
    for service in "${APPS[@]}"; do
        [[ " ${START_APPS[*]} " == *" $service "* ]] || stopped+=("$service")
    done
    if ((${#stopped[@]})); then
        compose up --no-start --no-deps --no-build --pull never "${stopped[@]}" || return $?
    fi
    if ((${#START_APPS[@]})); then
        compose up -d --no-deps --no-build --pull never "${START_APPS[@]}" || return $?
    fi
}
load_restore_apps() {
    # An explicitly empty list means all applications were stopped in the backup.
    python3 - "$STATE" > "$WORK/restore-applications" <<'PY'
import json,sys
s=json.load(open(sys.argv[1]));apps=s.get('runningApplications',s['applications'])
if not isinstance(apps,list) or any(a not in s['applications'] for a in apps):raise SystemExit('Invalid application state')
if apps:print('\n'.join(apps))
PY
    local status=$?
    ((status==0)) || return "$status"
    mapfile -t START_APPS < "$WORK/restore-applications"
}
supported_os_codename() {
    local release=${1:-/etc/os-release} id version
    [[ -f $release ]] || die 'Не определена ОС: отсутствует /etc/os-release'
    # shellcheck disable=SC1090,SC1091
    id=$(unset ID; . "$release"; printf '%s' "${ID:-}")
    # shellcheck disable=SC1090,SC1091
    version=$(unset VERSION_ID; . "$release"; printf '%s' "${VERSION_ID:-}")
    case "$id:$version" in
        ubuntu:22.04) printf jammy;;
        ubuntu:24.04) printf noble;;
        ubuntu:26.04) printf resolute;;
        debian:12) printf bookworm;;
        debian:13) printf trixie;;
        *) die "Поддерживаются Ubuntu 22.04 LTS, Ubuntu 24.04 LTS, Ubuntu 26.04 LTS, Debian 12 и Debian 13. Обнаружено: ${id:-неизвестно} ${version:-неизвестно}";;
    esac
}
prepare_host() {
    local id codename
    codename=$(supported_os_codename) || return $?
    [[ $EUID == 0 && $(uname -s) == Linux ]] || die 'Для установки нужен root на Linux'
    case "$(uname -m)" in x86_64|aarch64) ;; *) die 'Нужна архитектура amd64 или arm64';; esac
    id=$(unset ID; . /etc/os-release; printf '%s' "${ID:-}")
    case "$id" in ubuntu|debian) ;; *) die 'Не определён репозиторий Docker для ОС';; esac
    if ! command -v python3 >/dev/null || ! command -v curl >/dev/null || ! command -v flock >/dev/null || ! command -v tar >/dev/null || ! command -v openssl >/dev/null; then
        package_step 'Подготовка системных пакетов' update -o APT::Update::Error-Mode=any || return $?
        package_step 'Python, curl, util-linux, OpenSSL' install ca-certificates curl python3 util-linux tar openssl || return $?
    fi
    installed_helper || return $?
    if ! command -v docker >/dev/null; then
        package_step 'Индекс пакетов' update -o APT::Update::Error-Mode=any || return $?
        package_step 'Ключи репозитория Docker' install ca-certificates curl || return $?
        install -d -m 0755 /etc/apt/keyrings
        download "https://download.docker.com/linux/$id/gpg" "$WORK/docker.asc"
        install -m 0644 "$WORK/docker.asc" /etc/apt/keyrings/remnacust-docker.asc
        printf 'deb [arch=%s signed-by=/etc/apt/keyrings/remnacust-docker.asc] https://download.docker.com/linux/%s %s stable\n' "$(dpkg --print-architecture)" "$id" "$codename" > /etc/apt/sources.list.d/remnacust-docker.list
        package_step 'Индекс Docker' update -o APT::Update::Error-Mode=any || return $?
        package_step 'Docker Engine и Compose' install docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin || return $?
        systemctl enable --now docker
    fi
    docker info >/dev/null 2>&1 || die 'Docker установлен, но daemon недоступен; текущая установка не изменена'
    if ! docker compose version >/dev/null 2>&1; then
        package_step 'Индекс Compose' update -o APT::Update::Error-Mode=any || return $?
        if apt-cache show docker-compose-plugin >/dev/null 2>&1; then package_step 'Docker Compose plugin' install docker-compose-plugin || return $?
        elif apt-cache show docker-compose-v2 >/dev/null 2>&1; then package_step 'Docker Compose v2' install docker-compose-v2 || return $?
        else die 'Нет пакета Compose v2 в настроенных репозиториях; Docker daemon не изменён'; fi
    fi
    docker compose version >/dev/null || die 'Нужен Docker Compose v2'
}
port_free() {
    python3 - "$1" <<'PY'
import socket,sys
port=int(sys.argv[1])
for family,address in [(socket.AF_INET,'0.0.0.0'),(socket.AF_INET6,'::')]:
    s=socket.socket(family,socket.SOCK_STREAM)
    try:
        if family==socket.AF_INET6:s.setsockopt(socket.IPPROTO_IPV6,socket.IPV6_V6ONLY,1)
        s.bind((address,port))
    except OSError as e:
        if e.errno not in (97,99):raise SystemExit('Порт занят: '+str(port))
    finally:s.close()
PY
}
choose_subscription_port() {
    local candidate=$1 reserved=${2:-}
    while true; do
        if [[ $candidate == 80 || $candidate == 443 || -n $reserved && $candidate == "$reserved" ]]; then
            printf '  Порт сайта подписки должен отличаться от портов панели и HTTPS.\n' >&2
        elif helper validate --port "$candidate" >/dev/null && port_free "$candidate"; then
            printf '%s' "$candidate"; return 0
        fi
        [[ -t 0 ]] && ! $YES || return 1
        printf '  Выберите другой свободный порт; работающие сервисы сохраняются.\n' >&2
        candidate=$(ask_required 'Свободный порт страницы подписки') || return $?
    done
}
panel_processes_ready() {
    local id=$1 service=$2
    [[ $COMPONENT == panel && " ${APPS[*]} " == *" $service "* ]] || return 0
    [[ $service != remnawave-subscription-page ]] || return 0
    docker exec "$id" node -e 'const fs=require("node:fs");if(!fs.existsSync("/opt/pm2/package.json"))process.exit(0);try{const {execFileSync}=require("node:child_process");const rows=JSON.parse(execFileSync("pm2",["jlist"],{timeout:5000,maxBuffer:16*1024*1024,encoding:"utf8"}));const names=new Set(["remnawave-api","remnawave-jobs","remnawave-scheduler"]);const apps=rows.filter(x=>names.has(x.name));process.exit(apps.length&&apps.every(x=>x.pm2_env.status==="online"&&x.pm2_env.restart_time===0)?0:1);}catch{process.exit(1)}' >/dev/null 2>&1
}
node_application_ready() {
    local id=$1 service=$2
    [[ $COMPONENT == node && $service == "$(get mainService)" ]] || return 0
    docker exec "$id" sh -c 'export PATH="/command:$PATH"; exec /command/with-contenv "$@"' sh node -e '
const fs=require("node:fs"),{execFileSync}=require("node:child_process");
function coreReady(){
 const selected="/var/lib/remnawave/core-manager/state.json";
 const selection=fs.existsSync(selected)?JSON.parse(fs.readFileSync(selected,"utf8")):{};
 if(selection.operation?.status==="running")throw Error();
 if(selection.paused===true)return;
 if(process.argv[1]!=="true"&&!fs.existsSync("/var/lib/remnacust/run/core-state/checkpoint.pb"))return;
 const service=process.env.XRAY_S6_SERVICE_DIR||"/run/service/xray";
 const status=()=>execFileSync("/command/s6-svstat",["-o","up,pid",service],{timeout:2000,maxBuffer:4096,encoding:"utf8"}).trim();
 const before=status();if(!/^true [1-9][0-9]*$/.test(before))throw Error();
 const socket=process.env.XTLS_API_SOCKET_PATH;if(!socket)throw Error();let server;
 if(process.env.REMNACUST_NODE_RUNTIME==="1"){
  if(!/^\/run\/remnacust-xray-[a-zA-Z0-9]{10}\/api\.sock$/.test(socket))throw Error();
  const parent=fs.lstatSync(require("node:path").dirname(socket)),info=fs.lstatSync(socket),uid=process.getuid();
  if(!parent.isDirectory()||!info.isSocket()||((parent.mode|info.mode)&0o077)||parent.uid!==uid||info.uid!==uid)throw Error();
  server="unix:"+socket;
 }else if(/^xtls-api-[a-zA-Z0-9]{10}$/.test(socket)){
  server="unix-abstract:"+socket;
 }else if(socket.startsWith("/")){
  server="unix:"+socket;
 }else{throw Error();
 }
 const binary=fs.existsSync("/usr/local/bin/rw-core")?"/usr/local/bin/rw-core":"/usr/local/bin/xray";
 const response=JSON.parse(execFileSync(binary,["api","statssys","--server="+server,"--timeout=2"],{timeout:3000,maxBuffer:8192,encoding:"utf8"}));
 if(!response||typeof response!=="object"||Array.isArray(response)||status()!==before)throw Error();
}
const s=require("node:net").connect(Number(process.env.NODE_PORT||2222),"127.0.0.1");
s.on("connect",()=>{s.destroy();try{coreReady();process.exit(0);}catch{process.exit(1);}});
s.on("error",()=>process.exit(1));setTimeout(()=>process.exit(1),10000);
' "$NODE_CORE_REQUIRED" >/dev/null 2>&1
}
wait_ready() {
    local service id state before attempt ready
    for service in "${START_APPS[@]}"; do
        id=$(compose ps --all --quiet "$service")
        [[ -n $id ]] || return 1
        ready=false
        for ((attempt=1; attempt<=90; attempt++)); do
            state=$(docker inspect --format '{{if .State.Health}}{{.State.Health.Status}}{{else}}{{.State.Status}}{{end}}' "$id")
            if [[ $state == healthy ]] && panel_processes_ready "$id" "$service" && node_application_ready "$id" "$service"; then ready=true; break; fi
            if [[ $state == unhealthy || $state == exited || $state == dead ]]; then return 1; fi
            if (( $(docker inspect --format '{{.RestartCount}}' "$id") >= 3 )); then return 1; fi
            if [[ $state == running ]]; then
                before=$(docker inspect --format '{{.State.Running}} {{.RestartCount}} {{.State.StartedAt}}' "$id")
                sleep 5
                if [[ $(docker inspect --format '{{.State.Running}} {{.RestartCount}} {{.State.StartedAt}}' "$id") == "$before" ]]; then
                    if node_application_ready "$id" "$service" && panel_processes_ready "$id" "$service"; then ready=true; break; fi
                fi
            fi
            sleep 2
        done
        $ready || return 1
    done
}
prepare_image() {
    [[ -f $SOURCE/images.json ]] || die 'В этом старом выпуске нет готовых Docker-образов. Выберите latest; сборка на сервере отключена.'
    if docker image inspect "$IMAGE" > "$WORK/image.inspect.json" 2>/dev/null; then
        verify_loaded_image
        return
    fi
    local docker_directory free_kb needed_kb
    docker_directory=$(docker info --format '{{.DockerRootDir}}')
    free_kb=$(df -Pk "$docker_directory" | awk 'NR==2 {print $4}')
    needed_kb=$(( $(image_field size) * 4 / 1024 + 512 * 1024 ))
    ((free_kb >= needed_kb)) || die 'Недостаточно места для скачивания и распаковки Docker-образа; текущая установка не изменена'
    if docker pull "$(image_field registry)"; then
        docker tag "$(image_field registry)" "$IMAGE"
        docker image inspect "$IMAGE" > "$WORK/image.inspect.json"
        verify_loaded_image
        return
    fi
    info 'GHCR недоступен; скачиваем тот же проверенный образ из GitHub Release'
    download "$(image_field url)" "$WORK/image.tar.gz"
    python3 "$HELPER_ROOT/images.py" archive --image "${IMAGE_METADATA:-$WORK/image.json}" --file "$WORK/image.tar.gz"
    docker load --input "$WORK/image.tar.gz"
    docker image inspect "$IMAGE" > "$WORK/image.inspect.json"
    verify_loaded_image
}
verify_loaded_image() {
    if python3 "$HELPER_ROOT/images.py" inspect --image "${IMAGE_METADATA:-$WORK/image.json}" --file "$WORK/image.inspect.json" --quiet; then return; fi
    # Import into containerd may regenerate the manifest. Verify its exact config,
    # including layer digests, without writing another image copy to the server.
    docker save "$IMAGE" | python3 "$HELPER_ROOT/images.py" saved --image "${IMAGE_METADATA:-$WORK/image.json}"
}
image_field() { python3 -c 'import json,sys;print(json.load(open(sys.argv[1]))[sys.argv[2]])' "${IMAGE_METADATA:-$WORK/image.json}" "$1"; }
select_subscription_image() {
    python3 "$HELPER_ROOT/images.py" select --root "$SOURCE" --tag "$TAG" --assets "$WORK/release.json" \
        --repository "$REPO" --component subscription-page --architecture "$(dpkg --print-architecture)" > "$WORK/subscription-image.json"
    local IMAGE_METADATA="$WORK/subscription-image.json"
    SUBSCRIPTION_IMAGE=$(image_field image)
    SUBSCRIPTION_IMAGE_VERSION=$(image_field version)
}
prepare_subscription_image() {
    local IMAGE=$SUBSCRIPTION_IMAGE IMAGE_METADATA="$WORK/subscription-image.json"
    prepare_image
}
find_existing() {
    local main id
    main=remnawave; [[ $COMPONENT != node ]] || main=remnanode
    if [[ -n $CONTAINER ]]; then id=$CONTAINER
    elif [[ -n $DIRECTORY || -n $COMPOSE_FILE ]]; then
        DEPLOY=${DIRECTORY:-$(dirname "$COMPOSE_FILE")}; DEPLOY=$(realpath "$DEPLOY")
        if [[ -n $COMPOSE_FILE ]]; then FILES=("$(realpath "$COMPOSE_FILE")")
        else for id in compose.json compose.yml compose.yaml docker-compose.yml docker-compose.yaml; do [[ ! -f $DEPLOY/$id ]] || { FILES=("$DEPLOY/$id"); break; }; done; fi
        ((${#FILES[@]})) || die 'В каталоге нет Compose-файла'
        local -a args=(); for id in "${FILES[@]}"; do args+=(-f "$id"); done
        id=$(docker compose --project-directory "$DEPLOY" "${args[@]}" ps --all --quiet "$main")
        [[ -n $id ]] || die 'Не найден контейнер приложения; укажите --container'
    else
        local -a ids=(); mapfile -t ids < <(docker ps --all --filter "label=com.docker.compose.service=$main" --format '{{.ID}}')
        ((${#ids[@]}==1)) || die 'Укажите --directory или --container: контейнер не найден либо их несколько'
        id=${ids[0]}
    fi
    docker inspect "$id" > "$WORK/container.before.json"
    local -a discovery=(); [[ -z $DIRECTORY ]] || discovery=(--directory "$DIRECTORY")
    [[ -z $COMPOSE_FILE ]] || discovery+=(--compose-file "$(realpath "$COMPOSE_FILE")")
    helper discover --inspect "$WORK/container.before.json" --component "$COMPONENT" --target "$WORK/state.json" "${discovery[@]}"
    if [[ -f $ROOT/registry/$COMPONENT.json ]]; then
        python3 - "$WORK/state.json" "$ROOT/registry/$COMPONENT.json" <<'PY'
import json,sys
p=sys.argv[1];new=json.load(open(p));old=json.load(open(sys.argv[2]))
if new['project']==old['project'] and new['directory']==old['directory']:
 for key in ['nodeDomain','nodeSiteMode','nodeSitePort','nodeInboundPort','nodeSelfstealPort','panelDomain','proxy','apiPort','extraServices','version','image','ownedServices','tls','subscriptionUrls','subscriptionPage','subscriptionPort','subscriptionTokenUuid','subscriptionMigration','composeEntryPoint']:
  if key in old and (key != 'apiPort' or key not in new) and (key != 'composeEntryPoint' or old[key] in new.get('composeFiles',[])):new[key]=old[key]
 json.dump(new,open(p,'w'),indent=2)
PY
    fi
    STATE="$WORK/state.json"; load_state
    cp "$STATE" "$WORK/state.before.json"
    compose --profile '*' config --no-interpolate --no-env-resolution --format json > "$WORK/compose.before.json"
    local -a project_ids=(); mapfile -t project_ids < <(docker ps --all --quiet --filter "label=com.docker.compose.project=$PROJECT")
    docker inspect "${project_ids[@]}" > "$WORK/project-containers.json"
    local -a subscription_options=()
    if [[ $COMPONENT == panel && $IMAGE != discovery-only ]]; then subscription_migration_wizard; fi
    if [[ $COMPONENT == panel && $IMAGE != discovery-only ]] && python3 -c 'import json,sys;s=json.load(open(sys.argv[1]));sys.exit(not (s.get("subscriptionPage") or s.get("subscriptionMigration")))' "$STATE"; then
        select_subscription_image
        step 'Готовый образ сайта подписки' prepare_subscription_image
        subscription_options=(--subscription-image "$SUBSCRIPTION_IMAGE")
    fi
    helper transform --source "$WORK/compose.before.json" --inspect "$WORK/container.before.json" --roles "$WORK/project-containers.json" --component "$COMPONENT" --image "$IMAGE" "${subscription_options[@]}" --target "$WORK/compose.after.json" --state "$STATE"
    panel_ipv6_candidate "$WORK/compose.after.json"
    mapfile -t APPS < <(get applications)
    capture_running_apps
    START_APPS=("${RUNNING_APPS[@]}")
    NODE_CORE_REQUIRED=false
    if [[ $COMPONENT == node && " ${START_APPS[*]} " == *" $(get mainService) "* ]] &&
        docker exec "$id" node -e 'try{const s=require("node:child_process").execFileSync("/command/s6-svstat",["-o","up,pid",process.env.XRAY_S6_SERVICE_DIR||"/run/service/xray"],{timeout:2000,maxBuffer:4096,encoding:"utf8"}).trim();process.exit(/^true [1-9][0-9]*$/.test(s)?0:1);}catch{process.exit(1)}' >/dev/null 2>&1; then
        NODE_CORE_REQUIRED=true
    fi
    python3 - "$WORK/state.before.json" "${APPS[@]}" <<'PY'
import json,sys
p=sys.argv[1];s=json.load(open(p));s['applications']=sys.argv[2:];json.dump(s,open(p,'w'),indent=2)
PY
}
subscription_migration_wizard() {
    local script="$HELPER_ROOT/subscription_migration.py" count choice index
    [[ -f $script ]] || return 0
    if python3 -c 'import json,sys;s=json.load(open(sys.argv[1]));sys.exit(not (s.get("subscriptionMigration") or s.get("subscriptionPage")))' "$STATE"; then return 0; fi
    [[ $ACTION == migrate-remnawave-panel || $ACTION == upgrade-panel ]] || return 0
    local -a candidates=()
    mapfile -t candidates < <(docker ps --all --quiet)
    (("${#candidates[@]}")) || return 0
    docker inspect "${candidates[@]}" > "$WORK/subscription-containers.json"
    python3 -I "$script" discover --panel "$WORK/container.before.json" --containers "$WORK/subscription-containers.json" --output "$WORK/subscription-candidates.json"
    count=$(python3 -c 'import json,sys;print(len(json.load(open(sys.argv[1]))))' "$WORK/subscription-candidates.json")
    ((count > 0)) || return 0
    python3 - "$WORK/subscription-candidates.json" <<'PY'
import json,sys
for index,item in enumerate(json.load(open(sys.argv[1])),1):
 print(f"  {index}. Сайт подписки: {item['project']}/{item['service']} · {item['directory']}")
PY
    if $SUBSCRIPTION_PAGE_SET; then
        choice=no; if $SUBSCRIPTION_PAGE; then choice=yes; fi
    elif [[ -t 0 ]]; then
        choice=$(ask_yes_no 'Перенести установленную страницу подписки на Remnacust?') || return $?
    else choice=no; fi
    if [[ $choice != yes ]]; then info 'Страница подписки сохранена без изменений.'; return 0; fi
    index=1
    if ((count > 1)); then
        while true; do
            index=$(ask_required 'Номер страницы для переноса') || return $?
            if [[ $index =~ ^[0-9]{1,3}$ ]] && ((10#$index>=1 && 10#$index<=count)); then index=$((10#$index)); break; fi
            printf '  Выберите номер от 1 до %s.\n' "$count" >&2
        done
    fi
    python3 -I "$script" select --source "$WORK/subscription-candidates.json" --index "$((index-1))" --state "$STATE"
    if [[ -z $PAGE_PANEL_URL && -t 0 ]] && ! $YES; then
        choice=$(ask_yes_no 'Использовать эту панель для переносимой страницы подписки?' y) || return $?
        if [[ $choice != yes ]]; then PAGE_PANEL_URL=$(ask_required 'HTTPS адрес другой панели') || return $?; fi
    fi
}
subscription_migration_apply() {
    local script="$HELPER_ROOT/subscription_migration.py" token_uuid id
    [[ -n $SUBSCRIPTION_IMAGE && -f $script ]] || return 1
    token_uuid=$(python3 -c 'import json,sys;print(json.load(open(sys.argv[1]))["subscriptionMigration"]["tokenUuid"])' "$STATE")
    id=$(compose ps --quiet "$(get mainService)")
    local -a connection_options=()
    if [[ -n $PAGE_PANEL_URL && $PAGE_PANEL_URL != auto ]]; then
        subscription_page_token "$PAGE_PANEL_URL" "$WORK/migration-subscription-token.txt" || return $?
        connection_options=(--panel-url "$PAGE_PANEL_URL")
    else
        docker exec -i --env "REMNACUST_SUBSCRIPTION_TOKEN_UUID=$token_uuid" "$id" node - < "$HELPER_ROOT/subscription.cjs" > "$WORK/migration-subscription-token.txt"
    fi
    chmod 600 "$WORK/migration-subscription-token.txt"
    local result=0
    python3 -I "$script" upgrade --state "$STATE" --image "$SUBSCRIPTION_IMAGE" --token "$WORK/migration-subscription-token.txt" --backup-root "$ROOT/backups" --version "${COMPONENT_VERSION:-${TAG#v}}" --release "$TAG" "${connection_options[@]}" || result=$?
    rm -f -- "$WORK/migration-subscription-token.txt"
    if ((result != 0)); then info 'Панель обновлена. Перенос сайта не завершён; предыдущая конфигурация сайта восстановлена.'; return "$result"; fi
}

backup_panel_data() {
    local id
    id=$(compose ps --all --quiet "$(get mainService)")
    [[ -n $id ]] || return 1
    local backup_image=${IMAGE:-$(docker inspect --format '{{.Config.Image}}' "$id")}
    docker run --rm -i --network "$(cat "$WORK/database.network")" --env-file "$WORK/database.env" --entrypoint node "$backup_image" - > "$BACKUP/database.dump" <<'JS'
const {spawnSync}=require('node:child_process');const u=new URL(process.env.DATABASE_URL);
const env={...process.env,PGHOST:u.hostname,PGPORT:u.port||'5432',PGUSER:decodeURIComponent(u.username),PGPASSWORD:decodeURIComponent(u.password),PGDATABASE:decodeURIComponent(u.pathname.slice(1))};
if(u.searchParams.has('sslmode'))env.PGSSLMODE=u.searchParams.get('sslmode');
const result=spawnSync('pg_dump',['--format=custom'],{env,stdio:'inherit'});process.exit(result.status??1);
JS
    [[ -s $BACKUP/database.dump ]] || return 1
    docker run --rm -i --entrypoint pg_restore "$backup_image" --list < "$BACKUP/database.dump" > "$BACKUP/database.toc"
    grep -q 'TABLE DATA public users ' "$BACKUP/database.toc"
}
backup_current() {
    capture_running_apps
    BACKUP="$ROOT/backups/$COMPONENT-$(date -u +%Y%m%dT%H%M%SZ)-$$"
    mkdir -p "$BACKUP"; chmod 700 "$BACKUP"
    if [[ -f $WORK/state.before.json ]]; then cp "$WORK/state.before.json" "$BACKUP/state.before.json"; else cp "$STATE" "$BACKUP/state.before.json"; fi
    compose --profile '*' config --no-interpolate --no-env-resolution --format json > "$BACKUP/compose.before.json"
    local i=0 file; for file in "${FILES[@]}"; do cp -p "$file" "$BACKUP/original-$i"; i=$((i+1)); done
    [[ ! -f $DEPLOY/.env ]] || cp -L -p "$DEPLOY/.env" "$BACKUP/environment.before"
    docker inspect "$(compose ps --all --quiet "$(get mainService)")" > "$BACKUP/container.before.json"
    python3 - "$BACKUP" "${RUNNING_APPS[@]}" <<'PY'
import json,pathlib,shutil,sys
p=pathlib.Path(sys.argv[1]);s=json.load(open(p/'state.before.json'));c=json.load(open(p/'container.before.json'))[0]
s['image']=c['Config']['Image'];s['runningApplications']=sys.argv[2:];(p/'state.before.json').write_text(json.dumps(s,indent=2))
config=json.load(open(p/'compose.before.json'));files={}
for service in config['services'].values():
 for item in service.get('env_file',[]):
  f=pathlib.Path(item.get('path') if isinstance(item,dict) else item)
  if f.is_file():files[str(f.resolve())]=None
for i,path in enumerate(files):
 name='env-file-'+str(i);shutil.copyfile(path,p/name);files[path]=name
(p/'env-files.json').write_text(json.dumps(files,indent=2))
PY
    if [[ $COMPONENT == panel ]]; then step 'Согласованная копия PostgreSQL' backup_panel_data; fi
    find "$BACKUP" -maxdepth 1 -type f -exec chmod 600 {} +
    backup_hashes
    info "Резервная копия: $BACKUP"
}
recover() {
    local result=${1:-$?}; trap - ERR; trap '' INT TERM HUP; set +e
    operation_log_event ERROR "exit=$result line=${BASH_LINENO[0]} functions=${FUNCNAME[*]} rollback=$CHANGED database-changed=$DB_CHANGED"
    if $CHANGED && [[ -n $BACKUP ]]; then
        if [[ $COMPONENT == node ]] || ! $DB_CHANGED; then
            if [[ $COMPONENT == node ]] && ! compose stop "${APPS[@]}" >> "$LOG" 2>&1; then
                info 'Не удалось остановить новую ноду; автоматический откат не запускает второй экземпляр'
                exit "${result:-1}"
            fi
            helper restore-compose --directory "$BACKUP" >> "$LOG" 2>&1 || { info 'Не удалось восстановить Compose; приложения не запускаются'; exit "${result:-1}"; }
            STATE="$BACKUP/state.before.json"; load_state
            load_restore_apps >> "$LOG" 2>&1 || { info 'Не удалось прочитать исходное состояние запуска; приложения не запускаются'; exit "${result:-1}"; }
            local pending=false
            if [[ $COMPONENT == node && -f $WORK/node-state-plan.json ]]; then
                pending=$(python3 - "$WORK/node-state-plan.json" "$BACKUP/compose-files.before.json" <<'PY'
import json,sys
plan,manifest=[json.load(open(path)) for path in sys.argv[1:]]
print('true' if plan['copies'] and not manifest.get('nodeStateRollback') else 'false')
PY
                ) || { info 'Состояние snapshot не подтверждено; пересоздание исходной ноды запрещено'; exit "${result:-1}"; }
            fi
            if $pending; then
                local original primary
                original=$(python3 -c 'import json,sys;print(json.load(open(sys.argv[1]))[0]["Id"])' "$BACKUP/container.before.json")
                primary=$(get mainService)
                if [[ ! $original =~ ^[a-f0-9]{12,64}$ ]] || [[ $(docker inspect --format '{{.Id}}' "$original" 2>/dev/null) != "$original" ]]; then
                    info 'Исходный контейнер с PRIVATE state недоступен; пересоздание до завершённого snapshot запрещено'
                    exit "${result:-1}"
                fi
                if [[ " ${START_APPS[*]} " == *" $primary "* ]] && ! docker start "$original" >> "$LOG" 2>&1; then
                    info 'Исходную ноду не удалось запустить; её PRIVATE state сохранён в прежнем контейнере'
                    exit "${result:-1}"
                fi
            else
                if [[ $COMPONENT == node ]] && ! verify_node_image_policy >> "$LOG" 2>&1; then
                    info 'Предыдущий образ не поддерживает сохранённые квоты или состояние портов; нода оставлена остановленной. Установите совместимый выпуск, не обнуляя состояние.'
                    exit "${result:-1}"
                fi
                if ! start_selected_apps >> "$LOG" 2>&1; then
                    info 'Предыдущую версию не удалось запустить; сохранённое состояние не обнулялось'
                    exit "${result:-1}"
                fi
            fi
            if ! wait_ready >> "$LOG" 2>&1; then
                info 'Готовность предыдущей версии не подтверждена; проверьте status и журнал'
                exit "${result:-1}"
            fi
            if ! helper_file_copy "$STATE" "$ROOT/registry/$COMPONENT.json" >> "$LOG" 2>&1; then
                info 'Предыдущая версия запущена, но реестр управления не обновился; сохраните журнал и проверьте status'
                exit "${result:-1}"
            fi
            info 'Возвращена предыдущая конфигурация приложения; проверьте status'
        else
            compose stop "${APPS[@]}" >> "$LOG" 2>&1
            printf '%s  Процессы панели остановлены. Копия: %s\n  Восстановление: remnacust restore-panel --backup %q%s\n' "$ROSE" "$BACKUP" "$BACKUP" "$RESET" >&2
        fi
    fi
    printf '%s  Операция не завершена; журнал: %s%s\n' "$ROSE" "$LOG" "$RESET" >&2
    exit "${result:-1}"
}
verify_node_image_policy() {
    # The probe has no public ports and starts no daemon. An old image must not
    # silently ignore reserves already issued to this persistent node state.
    compose run --rm --no-deps --pull never -T --entrypoint node "$(get mainService)" -e '
const fs=require("node:fs");let policy={};
try{policy=JSON.parse(fs.readFileSync("/var/lib/remnanode/host-policy.json","utf8"));}
catch(error){if(error.code!=="ENOENT")process.exit(2);}
const required=[];
const userQuota="remnacust-user-quota-reserves-v1";let userRequired=false;
function privateState(file,limit){
 let info;try{info=fs.lstatSync(file);}catch(error){if(error.code==="ENOENT")return null;throw error;}
 if(!info.isFile()||info.isSymbolicLink()||info.size>limit)throw Error("Invalid private quota state");
 const parent=fs.lstatSync(require("node:path").dirname(file)),uid=process.getuid?.();if(!parent.isDirectory()||parent.isSymbolicLink()||((info.mode|parent.mode)&0o077)||(uid!==undefined&&(info.uid!==uid||parent.uid!==uid)))throw Error("Quota state must remain private");
 const fd=fs.openSync(file,fs.constants.O_RDONLY|(fs.constants.O_NOFOLLOW||0)|(fs.constants.O_NONBLOCK||0));
 try{const opened=fs.fstatSync(fd);if(!opened.isFile()||opened.dev!==info.dev||opened.ino!==info.ino||opened.size>limit)throw Error("Private state changed");const data=Buffer.alloc(limit+1);let count=0;while(count<data.length){const n=fs.readSync(fd,data,count,data.length-count,count);if(n===0)break;count+=n;}if(count>limit)throw Error("Private state too large");return data.subarray(0,count);}finally{fs.closeSync(fd);}
}
try{
 const portPlan=privateState("/var/lib/remnanode/core/port-plan-state.json",1024);
 if(portPlan){
  const state=JSON.parse(portPlan.toString());
  const counter=value=>typeof value==="string"&&/^[1-9][0-9]{0,18}$/.test(value)&&BigInt(value)<=9223372036854775807n;
  if(!state||![1,2].includes(state.version)||!counter(state.revision)||typeof state.enabled!=="boolean"||typeof state.required!=="boolean"||
   (state.appliedRevision!==null&&(!counter(state.appliedRevision)||BigInt(state.appliedRevision)>BigInt(state.revision)))||
   (state.enabled&&!state.required)||(state.appliedRevision===state.revision&&state.required!==state.enabled))process.exit(4);
  if(state.version===2){
   const capability="remnacust-port-plan-delivery-v2",boot=require("/etc/s6-overlay/scripts/core-boot.cjs");
   if(boot.PORT_PLAN_DELIVERY_CAPABILITY!==capability||typeof boot.validateSavedPortPlan!=="function")process.exit(4);
   boot.validateSavedPortPlan(state);
   const file="/opt/app/dist/main.js",info=fs.lstatSync(file);
   if(!info.isFile()||info.isSymbolicLink()||info.size>64*1024*1024)process.exit(4);
   const fd=fs.openSync(file,fs.constants.O_RDONLY|(fs.constants.O_NOFOLLOW||0)|(fs.constants.O_NONBLOCK||0));
   try{
    const opened=fs.fstatSync(fd);if(!opened.isFile()||opened.dev!==info.dev||opened.ino!==info.ino||opened.size>64*1024*1024)process.exit(4);
    const data=Buffer.alloc(opened.size+1);let count=0;while(count<data.length){const n=fs.readSync(fd,data,count,data.length-count,count);if(n===0)break;count+=n;}
    if(count!==opened.size||!data.subarray(0,count).includes(Buffer.from(capability)))process.exit(4);
   }finally{fs.closeSync(fd);}
  }else if(state.delivery!==undefined||state.pluginDirty!==undefined||state.appliedInputsHash!==undefined||state.desiredPluginHash!==undefined)process.exit(4);
  if(state.required)required.push("remnacust-live-ports-v1");
 }
 const recoveryRequired=privateState("/var/lib/remnanode/quota/recovery-required.json",8192);
 let recovery;try{recovery=privateState("/var/lib/remnanode/quota/recovery.json",8192);}catch(error){if(!recoveryRequired)throw error;recovery=Buffer.from("{}");}
 if(recovery||recoveryRequired){
  const capability="remnacust-quota-recovery-fence-v1",boot=require("/etc/s6-overlay/scripts/core-boot.cjs");
  if(boot.QUOTA_RECOVERY_FENCE!==capability||typeof boot.verifyRecoveryState!=="function")process.exit(4);
  boot.verifyRecoveryState(recoveryRequired,recovery);required.push(capability);
  const file="/opt/app/dist/main.js",info=fs.lstatSync(file);
  if(!info.isFile()||info.isSymbolicLink()||info.size>64*1024*1024)process.exit(4);
  const fd=fs.openSync(file,fs.constants.O_RDONLY|(fs.constants.O_NOFOLLOW||0)|(fs.constants.O_NONBLOCK||0));
  try{
   const opened=fs.fstatSync(fd);if(!opened.isFile()||opened.dev!==info.dev||opened.ino!==info.ino||opened.size>64*1024*1024)process.exit(4);
   const data=Buffer.alloc(opened.size+1);let count=0;while(count<data.length){const n=fs.readSync(fd,data,count,data.length-count,count);if(n===0)break;count+=n;}
   if(count!==opened.size||!data.subarray(0,count).includes(Buffer.from(capability)))process.exit(4);
  }finally{fs.closeSync(fd);}
 }
 const marker=privateState("/var/lib/remnanode/quota/user-quota-required",128);
 const ledger=privateState("/var/lib/remnanode/quota/ledger.json",16*1024*1024);
 let registered=false,watermarked=false;
 if(ledger){
  const frames=ledger.toString().split("\n");if(frames.length>1&&frames.at(-1)!=="")process.exit(2);
  for(let i=0;i<frames.length;i++){
   const frame=frames[i];if(!frame&&i===frames.length-1&&i>0)break;
   const record=JSON.parse(frame),start=frame.indexOf("\"payload\":"),end=frame.lastIndexOf(",\"sha256\":");
   if(start<0||end<start||require("node:crypto").createHash("sha256").update(frame.slice(start+10,end)).digest("hex")!==record.sha256||
    !["remnacust-quota-reserves-v1","remnacust-quota-registrations-v1","remnacust-quota-watermarks-v1"].includes(record.payload?.version)||
    (registered&&record.payload.version==="remnacust-quota-reserves-v1")||
    (watermarked&&record.payload.version!=="remnacust-quota-watermarks-v1"))process.exit(2);
   registered=record.payload.version!=="remnacust-quota-reserves-v1";
   watermarked=record.payload.version==="remnacust-quota-watermarks-v1";
  }
 }
 if(registered||policy.quotaRegistrations){
  const capability="remnacust-quota-registrations-v1";
  if(policy.quotaRegistrations!==capability||policy.offlineReserves!=="remnacust-quota-reserves-v1")process.exit(2);
  const boot=require("/etc/s6-overlay/scripts/core-boot.cjs");
  if(boot.QUOTA_REGISTRATION_CAPABILITY!==capability||typeof boot.registeredQuotaJournal!=="function")process.exit(4);
  const bundlePath="/opt/app/dist/main.js",bundleInfo=fs.lstatSync(bundlePath);
  if(!bundleInfo.isFile()||bundleInfo.isSymbolicLink()||bundleInfo.size>64*1024*1024)process.exit(4);
  const bundle=fs.readFileSync(bundlePath);
  if(bundle.length>64*1024*1024||!bundle.includes(Buffer.from(capability)))process.exit(4);
  required.push(capability);
 }
 if(watermarked||policy.quotaCheckpoint){
  const capability="remnacust-quota-watermarks-v1",boot=require("/etc/s6-overlay/scripts/core-boot.cjs");
  if(boot.QUOTA_WATERMARK_CAPABILITY!==capability||typeof boot.quotaJournalCheckpoint!=="function"||typeof boot.verifyQuotaCheckpoint!=="function")process.exit(4);
  boot.verifyQuotaCheckpoint(policy,boot.quotaJournalCheckpoint(ledger));
  const file="/opt/app/dist/main.js",info=fs.lstatSync(file);
  if(!info.isFile()||info.isSymbolicLink()||info.size>64*1024*1024)process.exit(4);
  const bytes=fs.readFileSync(file);if(bytes.length>64*1024*1024||!bytes.includes(Buffer.from(capability)))process.exit(4);
  required.push(capability);
 }
 if(marker){if(marker.toString()!==userQuota+"\n")process.exit(2);userRequired=true;}
 const cached=privateState("/var/lib/remnacust/run/core-state/checkpoint.pb",16*1024*1024+128);
 if(cached){
  const global="REMNACUST-CORE-STATE-2-USER-QUOTA\n",legacy="REMNACUST-CORE-STATE-1\n";
  const header=cached.subarray(0,global.length).toString()===global?global:legacy;
  const checksum=cached.subarray(header.length,header.length+64).toString(),payload=cached.subarray(header.length+65);
  if(cached.subarray(0,header.length).toString()!==header||!/^[a-f0-9]{64}$/.test(checksum)||cached[header.length+64]!==10||payload.length>16*1024*1024||require("node:crypto").createHash("sha256").update(payload).digest("hex")!==checksum)process.exit(2);
  userRequired ||= header===global;
 }
}catch{process.exit(2);}
if(userRequired||policy.userQuota){if(policy.userQuota!==userQuota)process.exit(2);required.push(userQuota);}
try{fs.lstatSync("/var/lib/remnanode/usage");required.push("remnacust-usage-receipts-v1");}
catch(error){if(error.code!=="ENOENT")process.exit(2);}
if(policy.offlineReserves){
 if(policy.offlineReserves!=="remnacust-quota-reserves-v1")process.exit(3);
 required.push("remnacust-quota-reserves-v1");
}
if(Object.values(policy.groups??{}).some(group=>group?.fenceAll===true||Object.values(group?.fencedOwners??{}).includes(true)))required.push("remnacust-quota-fences-v1");
if(required.some(marker=>marker===userQuota||marker==="remnacust-usage-receipts-v1"||marker==="remnacust-quota-reserves-v1"))required.push("remnacust-unreserved-usage-v1");
function selectedCore(){
 const saved=privateState("/var/lib/remnawave/core-manager/state.json",1024*1024);
 if(!saved)return {path:"/usr/local/bin/xray"};
 let state=JSON.parse(saved.toString());
 if(state.operation?.status==="running"){
  if(!state.recovery)throw Error("Missing core recovery selection");
  state=state.recovery;
 }
 if(!["profile","managed","bundled"].includes(state.mode)||typeof state.paused!=="boolean")throw Error("Invalid core selection");
 const binary=state.binary;
 if(state.mode==="bundled"&&["/usr/local/bin/xray","/usr/local/bin/xray-default"].includes(binary?.path))return {path:binary.path};
 if(!binary){if(state.mode==="managed")throw Error("Missing managed core");return {path:"/usr/local/bin/xray"};}
 if(!/^[a-f0-9]{64}$/.test(binary.sha256)||binary.path!=="/var/lib/remnawave/core-manager/"+binary.sha256)throw Error("Invalid managed core");
 return {path:binary.path,sha256:binary.sha256};
}
if(required.length){
 try{
  const selected=selectedCore(),details=fs.lstatSync(selected.path);if(!details.isFile()||details.isSymbolicLink()||details.size>192*1024*1024)process.exit(3);
  const binary=fs.readFileSync(selected.path);
  if(binary.length>192*1024*1024||(selected.sha256&&require("node:crypto").createHash("sha256").update(binary).digest("hex")!==selected.sha256))process.exit(3);
  if(required.some(marker=>!binary.includes(Buffer.from(marker))))process.exit(3);
 }catch{process.exit(3);}
}
'
}
install_cli() {
    local bin_directory=${1:-/usr/local/bin} cache_directory=${2:-/usr/local/lib/remnacust-installer/helpers} temporary
    prepare_helpers_install "$cache_directory"
    bash -n "$WORK/installer-entry.sh"
    install -d -m 0755 "$bin_directory"
    temporary=$(mktemp "$bin_directory/.remnacust.XXXXXXXX")
    if ! install -m 0755 "$WORK/installer-entry.sh" "$temporary"; then rm -f -- "$temporary"; return 1; fi
    mv -f -- "$temporary" "$bin_directory/remnacust"
    ln -sfn "$bin_directory/remnacust" "$bin_directory/remnacust-installer"
    ln -sfn "$bin_directory/remnacust" "$bin_directory/remnacust-setup"
}
configure_panel_updates() {
    [[ $COMPONENT == panel && -f $HELPER_ROOT/update-agent.py ]] || return 0
    if [[ ! -d /run/systemd/system ]]; then
        info 'Обновление из панели требует systemd; обновление через remnacust доступно'
        return 0
    fi
    prepare_helpers_install
    local target=$1
    local -a options=()
    [[ ! -f $WORK/container.before.json ]] || options+=(--inspect "$WORK/container.before.json")
    python3 -B "$INSTALLED_HELPER_ROOT/update-agent.py" --root "$ROOT" setup --state "$STATE" --compose "$target" "${options[@]}" >> "$LOG" 2>&1
}
management_menu() {
    local choice
    terminal_section 'Выберите компонент'
    terminal_action 1 'Панель' ''
    terminal_action 2 'Нода' ''
    terminal_action 3 'Страница подписки' ''
    terminal_action 0 'Назад' ''
    choice=$(ask_menu_choice 3) || return $?
    case "$choice" in
        1) COMPONENT=panel;; 2) COMPONENT=node;; 3) COMPONENT=subscription-page;; 0) ACTION=''; return 0;;
    esac
    component_menu
}
component_title() {
    case "$COMPONENT" in panel) printf 'Панель';; node) printf 'Нода';; subscription-page) printf 'Страница подписки';; esac
}
component_menu() {
    local choice maximum=7
    terminal_section "Управление · $(component_title)"
    terminal_action 1 'Состояние' status
    terminal_action 2 'Адреса и файлы настроек' show-config
    terminal_action 3 'Журнал приложения' logs
    terminal_action 4 'Запустить' start
    terminal_action 5 'Остановить' stop
    terminal_action 6 'Перезапустить' restart
    terminal_action 7 'Сменить домен и сертификат' change-domain
    if [[ $COMPONENT == panel ]]; then
        terminal_action 8 'Перечитать сертификат' renew-panel-certificate
        maximum=8
    elif [[ $COMPONENT == node ]]; then
        terminal_action 8 'Перечитать сертификат' renew-node-certificate
        terminal_action 9 'Выбрать другой случайный сайт' configure-node-site
        maximum=9
    elif [[ $COMPONENT == subscription-page ]]; then
        terminal_action 8 'Удалить страницу; сохранить настройки и данные' uninstall-subscription-page
        terminal_action 9 'Сменить панель и API-токен' configure-subscription-page
        maximum=9
    fi
    terminal_action 0 'Назад' ''
    choice=$(ask_menu_choice "$maximum") || return $?
    case "$choice" in
        1) ACTION=status;; 2) ACTION=show-config;; 3) ACTION=logs;; 4) ACTION=start;;
        5) ACTION=stop;; 6) ACTION=restart;; 7) ACTION=change-domain;;
        8) if [[ $COMPONENT == subscription-page ]]; then ACTION=uninstall-subscription-page; else ACTION=renew-$COMPONENT-certificate; fi;;
        9) if [[ $COMPONENT == node ]]; then ACTION=configure-node-site; else ACTION=configure-subscription-page; fi;; 0) ACTION='';;
    esac
}
service_menu() {
    local selected_component
    terminal_section 'Компонент для обслуживания'
    terminal_action 1 'Панель' ''; terminal_action 2 'Нода' ''; terminal_action 3 'Страница подписки' ''; terminal_action 0 'Назад' ''
    selected_component=$(ask_menu_choice 3) || return $?
    case "$selected_component" in
        1) COMPONENT=panel;; 2) COMPONENT=node;; 3) COMPONENT=subscription-page; component_menu; return;; 0) ACTION=''; return 0;;
    esac
    local panel_available=false node_available=false current_available=false
    local panel_note='Панель не установлена' node_note='Нода не установлена' current_note='Компонент не найден'
    if component_installed panel; then panel_available=true; panel_note=''; fi
    if component_installed node; then node_available=true; node_note=''; fi
    case "$COMPONENT" in
        panel) current_available=$panel_available; current_note=$panel_note;;
        node) current_available=$node_available; current_note=$node_note;;
    esac
    terminal_section "Обслуживание · $(component_title)"
    terminal_action 1 'Проверить состояние' status "$current_note" "$current_available"
    terminal_action 2 'Журнал приложения' logs "$current_note" "$current_available"
    terminal_action 3 'Запустить' start "$current_note" "$current_available"
    terminal_action 4 'Остановить' stop "$current_note" "$current_available"
    terminal_action 5 'Перезапустить' restart "$current_note" "$current_available"
    terminal_action 6 'Создать копию панели' backup-panel "$panel_note" "$panel_available"
    terminal_action 7 'Восстановить из копии' restore-panel "$panel_note" "$panel_available"
    terminal_action 8 'Сертификат ноды' renew-node-certificate "$node_note" "$node_available"
    terminal_action 9 'Проверить панель' check-panel "$panel_note" "$panel_available"
    terminal_action 10 'Сертификат панели' renew-panel-certificate "$panel_note" "$panel_available"
    terminal_action 0 'Назад' ''
    terminal_rule
    local choice
    choice=$(ask_menu_choice 10) || return $?
    case "$choice" in 1) ACTION=status;;2) ACTION=logs;;3) ACTION=start;;4) ACTION=stop;;5) ACTION=restart;;6) ACTION=backup-panel;;7) ACTION=restore-panel;;8) ACTION=renew-node-certificate; COMPONENT=node;;9) ACTION=check-panel; COMPONENT=panel;;10) ACTION=renew-panel-certificate; COMPONENT=panel;;0) ACTION='';;esac
}
select_managed_page() {
    [[ -z $PAGE_ID ]] || return 0
    local count choice
    python3 -I "$HELPER_ROOT/subscription_pages.py" list --root "$ROOT" > "$WORK/managed-pages.json"
    count=$(python3 - "$WORK/managed-pages.json" <<'PY'
import json,sys
print(len(json.load(open(sys.argv[1]))))
PY
    )
    ((count > 0)) || die 'Зарегистрированных страниц подписки нет'
    python3 - "$WORK/managed-pages.json" <<'PY'
import json,sys
states={'running':'работает','healthy':'работает, исправна','exited':'остановлена','created':'создана, не запущена','missing':'контейнер отсутствует, сохранены только настройки','unavailable':'состояние Docker недоступно','unhealthy':'неисправна','restarting':'перезапускается','starting':'запускается','dead':'аварийно остановлена','paused':'приостановлена'}
for number,item in enumerate(json.load(open(sys.argv[1])),1):
 print(f"  {number:2}  {item['name']} · {item['domain']} · {states.get(item['status'],item['status'])}")
print('   0  Назад')
PY
    choice=$(ask_menu_choice "$count") || return $?
    [[ $choice != 0 ]] || return 1
    PAGE_ID=$(python3 - "$WORK/managed-pages.json" "$choice" <<'PY'
import json,sys
print(json.load(open(sys.argv[1]))[int(sys.argv[2])-1]['id'])
PY
    )
}
domain_plan_value() {
    python3 - "$DOMAIN_PLAN" "$1" <<'PY'
import json,sys
value=json.load(open(sys.argv[1])).get(sys.argv[2],'')
print(value if isinstance(value,str) else json.dumps(value))
PY
}
manage_component_action() {
    local requested_component=${COMPONENT:-panel} requested_domain=${DOMAIN:-${NODE_DOMAIN:-}} method
    local -a options=()
    [[ $requested_component != subscription-page ]] || select_managed_page || return $?
    [[ -z $PAGE_ID ]] || options=(--page-id "$PAGE_ID")
    if [[ $ACTION == show-config ]]; then
        python3 -I "$HELPER_ROOT/management.py" info --root "$ROOT" --component "$requested_component" "${options[@]}"
        return
    fi
    if ! $NODE_MIGRATION_TLS; then
        requested_domain=$(ask_confirmed_domain 'Новый домен (без https:// и пути)' "$requested_domain") || return $?
        confirm "Сменить домен $requested_component на $requested_domain"
    elif [[ -n $TLS_METHOD ]]; then options+=(--tls-method "$TLS_METHOD"); fi
    if [[ $requested_component == node && -z $PANEL_IP ]] && ! $NODE_MIGRATION_TLS; then
        PANEL_IP=$(python3 -I "$HELPER_ROOT/node_firewall.py" owned-panel --owner-root "$ROOT") || return $?
    fi
    if [[ $requested_component == node && -z $PANEL_IP ]]; then options+=(--no-firewall); fi
    if [[ $requested_component == node && -n $NODE_SITE_MODE ]]; then
        options+=(--site-mode "$NODE_SITE_MODE" --site-port "${NODE_SITE_PORT:-443}" --inbound-port "${NODE_INBOUND_PORT:-8443}")
    fi
    DOMAIN_PLAN=$(python3 -I "$HELPER_ROOT/management.py" prepare --root "$ROOT" --component "$requested_component" --domain "$requested_domain" "${options[@]}") || return $?
    info "Копия настроек: ${DOMAIN_PLAN%/plan.json}"
    method=$(domain_plan_value method) || return $?
    [[ -z $TLS_METHOD || $TLS_METHOD == "$method" ]] || die 'При смене домена сохраняется способ TLS. Для другого способа сначала настройте сертификат отдельно.'
    TLS_METHOD=$method
    PROJECT=$(domain_plan_value project) || return $?; DEPLOY=$(domain_plan_value directory) || return $?
    COMPONENT=$(domain_plan_value tlsComponent) || return $?; DOMAIN=$(domain_plan_value certificateDomain) || return $?
    PROXY=caddy; NODE_DOMAIN=''; [[ $COMPONENT != node ]] || NODE_DOMAIN=$DOMAIN
    STATE="$WORK/domain-state.json"; domain_plan_value tlsState > "$STATE" || return $?
    SUBSCRIPTION_URLS=$(domain_plan_value certificateSubscriptions) || return $?
    SUBSCRIPTION_PAGE=false; [[ -z $SUBSCRIPTION_URLS ]] || SUBSCRIPTION_PAGE=true
    if [[ $TLS_METHOD == auto || $TLS_METHOD == http ]]; then check_dns "$requested_domain" || return 1; fi
    if [[ $TLS_METHOD == existing ]]; then
        [[ -n $CERT_FILE ]] || CERT_FILE=$(ask_required 'Сертификат для нового домена: путь к fullchain.pem') || return $?
        [[ -n $KEY_FILE ]] || KEY_FILE=$(ask_required 'Приватный ключ: путь к privkey.pem') || return $?
    elif [[ $TLS_METHOD != auto ]]; then
        if [[ -z $EMAIL ]]; then
            while true; do
                EMAIL=$(ask_required "Email для Let's Encrypt") || return $?
                [[ $EMAIL =~ ^[A-Za-z0-9_.+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}$ ]] && break
                printf '  Некорректный email, повторите ввод.\n' >&2
            done
        fi
        [[ $EMAIL =~ ^[A-Za-z0-9_.+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}$ ]] || die 'Некорректный email'
        if [[ $TLS_METHOD == cloudflare || $TLS_METHOD == gcore ]]; then
            DNS_CREDENTIALS=${DNS_CREDENTIALS:-$ROOT/acme/$PROJECT/dns.ini}
            [[ -f $DNS_CREDENTIALS ]] || DNS_CREDENTIALS=$(ask_required 'Путь к INI DNS-провайдера (права 600)') || return $?
        fi
        if [[ $TLS_METHOD == http ]]; then
            python3 -I "$HELPER_ROOT/management.py" stop-proxy --root "$ROOT" --plan "$DOMAIN_PLAN" || return $?
        fi
        obtain_certificate || return $?
    fi
    local -a certificate=()
    [[ $TLS_METHOD == auto ]] || certificate=(--certificate "$CERT_FILE" --key "$KEY_FILE")
    info 'Применяем адрес и проверяем готовность приложений.'
    python3 -I "$HELPER_ROOT/management.py" apply --root "$ROOT" --plan "$DOMAIN_PLAN" "${certificate[@]}" || return $?
    if [[ $TLS_METHOD != auto ]]; then
        STATE="$ROOT/registry/$COMPONENT.json"
        schedule_certificate_renewal || return $?
    fi
    info 'Проверяем новый HTTPS-адрес (до 2 минут для работающего Caddy).'
    python3 -I "$HELPER_ROOT/management.py" complete --root "$ROOT" --plan "$DOMAIN_PLAN" || return $?
    info "Новый домен: https://$requested_domain"
    [[ $requested_component != node ]] || info 'Обновите адрес и SNI этой ноды в хостах панели; существующие ссылки клиента сами домен не меняют.'
    DOMAIN_PLAN=''
}
node_migration_wizard() {
    local previous choice
    [[ $ACTION == migrate-remnawave-node ]] || return 0
    PORT=$(get apiPort)
    info "Сохраняем ключ панели, порт API $PORT, конфигурацию Xray и данные ноды."
    previous=$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1])).get("nodeDomain", ""))' "$STATE")
    if [[ -n $previous && -z $NODE_DOMAIN$TLS_METHOD$CERT_FILE$KEY_FILE$DNS_CREDENTIALS$EMAIL$NODE_SITE_MODE$NODE_SITE_PORT$NODE_INBOUND_PORT ]]; then
        if [[ ! -t 0 ]] || $YES; then return 0; fi
        choice=$(ask_yes_no "TLS/XHTTP уже настроен для $previous. Изменить настройки?") || return $?
        [[ $choice == yes ]] || return 0
        NODE_DOMAIN=$(ask_confirmed_domain 'Домен ноды' "$previous") || return $?
        NODE_DOMAIN_CONFIRMED=$NODE_DOMAIN
    elif [[ -n $NODE_DOMAIN ]]; then
        NODE_DOMAIN=$(ask_confirmed_domain 'Домен ноды' "$NODE_DOMAIN") || return $?
        NODE_DOMAIN_CONFIRMED=$NODE_DOMAIN
    elif [[ -n $previous ]]; then
        NODE_DOMAIN=$(ask_confirmed_domain 'Домен ноды' "$previous") || return $?
        NODE_DOMAIN_CONFIRMED=$NODE_DOMAIN
    fi
    certificate_wizard || return $?
    if [[ -n $NODE_DOMAIN ]]; then
        NODE_MIGRATION_TLS=true
        certificate_preflight || return $?
        dns_preflight || return $?
    fi
}
node_migration_finish() {
    [[ $ACTION == migrate-remnawave-node ]] || return 0
    if [[ -z $PANEL_IP ]]; then
        node_acl_without_panel || return $?
        local renewal_project
        renewal_project=$(get project) || return $?
        if [[ -n $renewal_project ]]; then
            python3 -I "$HELPER_ROOT/node_firewall.py" detach-renewal --owner-root "$ROOT" --project "$renewal_project" || return $?
        fi
    fi
    if $NODE_MIGRATION_TLS; then
        local ACTION=change-domain DOMAIN=$NODE_DOMAIN
        info 'Нода перенесена. Настраиваем сайт и TLS/XHTTP с сохранением её данных.'
        if ! manage_component_action; then
            printf 'Перенос ноды завершён, но настройка TLS/XHTTP не завершена. Нода и исходные данные сохранены; подробности в журнале.\n' >&2
            return 1
        fi
        STATE="$ROOT/registry/node.json"; load_state
    fi
    node_acl
}
configure_node_site() {
    COMPONENT=node
    installed_helper; lock_operation
    STATE="$ROOT/registry/node.json"
    [[ -f $STATE && ! -L $STATE ]] || die 'Нода не зарегистрирована'
    load_state; assert_not_uninstalled
    if retired_installation node; then die 'Нода удалена. Сначала установите её заново; файлы сайта не изменены.'; fi
    local domain id status running=false
    domain=$(get nodeDomain)
    [[ -n $domain && " ${EXTRAS[*]} " == *' node-nginx '* ]] || die 'Сначала настройте домен и сайт selfsteal для ноды'
    confirm 'Заменить сайт случайным вариантом? Текущие файлы сохранятся в резервной копии'
    if ! id=$(compose ps --all --quiet node-nginx); then die 'Не удалось проверить состояние сайта. Файлы не изменены.'; fi
    if [[ -n $id ]]; then
        if ! status=$(docker inspect --format '{{.State.Running}}' "$id"); then die 'Не удалось проверить контейнер сайта. Файлы не изменены.'; fi
        case "$status" in true) running=true;; false) ;; *) die 'Неизвестное состояние контейнера сайта. Файлы не изменены.';; esac
    fi
    python3 -I "$HELPER_ROOT/node_site.py" --directory "$DEPLOY" --domain "$domain" --template random --replace --backup-root "$ROOT/backups/node-sites" > "$WORK/node-site-result.json"
    if $running; then
        if ! compose up -d --no-deps --no-build --pull never --force-recreate node-nginx || ! compose exec -T node-nginx nginx -t; then
            local -a rollback=()
            mapfile -t rollback < <(python3 - "$WORK/node-site-result.json" <<'PY'
import json,sys
result=json.load(open(sys.argv[1]))
if result.get('backup') and result.get('generation'):
    print(result['backup'])
    print(result['generation'])
PY
            )
            if ((${#rollback[@]} == 2)) && python3 -I "$HELPER_ROOT/node_site.py" --directory "$DEPLOY" --restore "${rollback[0]}" --expected-generation "${rollback[1]}" --backup-root "$ROOT/backups/node-sites" > "$WORK/node-site-rollback.json"; then
                if compose up -d --no-deps --no-build --pull never --force-recreate node-nginx && compose exec -T node-nginx nginx -t; then
                    info 'Новый сайт не запущен; предыдущий сайт восстановлен.'
                else info 'Предыдущие файлы восстановлены. Nginx не запущен; проверьте Docker и журнал.'; fi
            else info 'Не удалось перезапустить сайт. Проверьте журнал и сохранённую резервную копию.'; fi
            return 1
        fi
    fi
    python3 - "$WORK/node-site-result.json" <<'PY'
import json,sys
result=json.load(open(sys.argv[1]))
print('  Сайт обновлён. Файлы: '+result['directory'])
if result.get('backup'): print('  Предыдущий сайт: '+result['backup'])
PY
}
main() {
    local result
    parse_args "$@" || { result=$?; [[ $result == 10 ]] && return 0; return "$result"; }
    if [[ -z $ACTION ]]; then
        interactive_menu "$@"
        return
    fi
    case "$ACTION" in manage-panel) COMPONENT=panel; component_menu;; manage-node) COMPONENT=node; component_menu;; esac
    [[ -n $ACTION ]] || return 0
    run_action
}
interactive_menu() {
    local choice
    local -a selection=()
    WORK=$(mktemp -d -t remnacust-menu.XXXXXXXX)
    touch "$WORK/.installer-owned"; trap cleanup EXIT
    while true; do
        ACTION=''; COMPONENT=''
        show_menu
        choice=$(ask_menu_choice 17) || return $?
        case "$choice" in
            1) ACTION=install-panel;;
            2) ACTION=install-node;;
            3) ACTION=install-subscription-page;;
            4) ACTION=upgrade-panel;;
            5) ACTION=upgrade-node;;
            6) ACTION=upgrade-subscription-page;;
            7) ACTION=migrate-remnawave-panel;;
            8) ACTION=migrate-remnawave-node;;
            9) ACTION=migrate-marzban-panel;;
            10) ACTION=migrate-remnawave-subscription-page;;
            11) ACTION=--check-release;;
            12) ACTION=status;;
            13) management_menu || return $?;;
            14) service_menu || return $?;;
            15) ACTION=uninstall-panel;;
            16) ACTION=uninstall-node;;
            17) ACTION=uninstall-subscription-page;;
            0) return 0;;
        esac
        [[ -n $ACTION ]] || { discard_pending_input; continue; }
        selection=("$ACTION")
        [[ -z $COMPONENT ]] || selection+=(--component "$COMPONENT")
        # A separate shell preserves errexit and confines exit/traps/locks to one action.
        if REMNACUST_MENU_COMPLETION_FD=3 bash "${BASH_SOURCE[0]}" "${selection[@]}" "$@" 3> "$WORK/menu-completed"; then
            [[ ! -s $WORK/menu-completed ]] || return 0
            discard_pending_input
            info 'Возврат в меню'
        else
            discard_pending_input
            info 'Действие не завершено. Исправьте указанную причину и повторите его в меню.'
        fi
    done
}
cleanup_backups_action() {
    installed_helper; lock_operation
    local -a cleanup_options=()
    [[ -z $COMPONENT ]] || cleanup_options=(--component "$COMPONENT")
    python3 -I "$HELPER_ROOT/deployment_layout.py" --root "$ROOT" --cleanup-backups "${cleanup_options[@]}"
}
run_action() {
    local result
    WORK=$(mktemp -d -t remnacust-installer.XXXXXXXX); touch "$WORK/.installer-owned"; trap cleanup EXIT
    start_operation_log
    if [[ $ACTION == --check-release ]]; then
        for result in curl python3 tar; do command -v "$result" >/dev/null || die "Нужен $result"; done
        [[ -n $VERSION ]] || VERSION=latest
        installed_helper
        TAG=$(resolve_release); fetch_source
        if [[ -n ${REMNACUST_RELEASE_INFO_FILE:-} ]]; then
            python3 - "$WORK/source" "$TAG" "$REMNACUST_RELEASE_INFO_FILE" "$HELPER_ROOT" "$HELPER_ENTRY" <<'PY'
import json,sys,os,subprocess
from pathlib import Path
source=Path(sys.argv[1]);sys.path.insert(0,sys.argv[4])
import helper_bundle
lock=json.loads((source/'component-sources.json').read_text())
entry=os.environ.get('REMNACUST_RELEASE_ENTRY_FILE')
if entry:
    own=Path(sys.argv[5]).read_bytes();raw=helper_bundle.read(Path(sys.argv[4])/helper_bundle.CONTRACT,32768)
    files=helper_bundle.read_files(Path(sys.argv[4]),raw)
    if helper_bundle.version_key(sys.argv[2].removeprefix('v'))>helper_bundle.version_key(helper_bundle.manifest(raw)['version']):
        own,raw,files=helper_bundle.source_bundle(source)
    script=helper_bundle.render(own,raw,files)
    subprocess.run(['bash','-n'],input=script,check=True)
    Path(entry).write_bytes(script);Path(entry).chmod(0o600)
Path(sys.argv[3]).write_text(json.dumps({'installerVersion':sys.argv[2].removeprefix('v'),'panelVersion':lock['panel']['version']}))
PY
        fi
        info "Выпуск $TAG проверен"; return 0
    fi
    case "$ACTION" in configure-node-site) COMPONENT=node;; *subscription-page) COMPONENT=subscription-page;; *panel|renew-panel-certificate) COMPONENT=panel;; *node|renew-node-certificate) COMPONENT=node;; esac
    case "$ACTION" in
        *subscription-page) ;;
        upgrade-*)
            if ! component_installed "$COMPONENT" && [[ -z $CONTAINER ]]; then
                die "$COMPONENT не установлен. Сначала install-$COMPONENT; для существующего Remnawave используйте migrate-remnawave-$COMPONENT с --directory или --container."
            fi;;
        install-*) assert_fresh_target;;
    esac
    [[ $EUID == 0 && $(uname -s) == Linux ]] || die 'Нужен root на Linux'
    update_system_packages || return $?
    case "$ACTION" in
        change-domain|show-config) installed_helper; lock_operation; manage_component_action;;
        configure-node-site) configure_node_site;;
        status|logs|start|stop|restart)
            if [[ $COMPONENT == subscription-page ]]; then
                PAGE_OPERATION=$ACTION; ACTION=manage-subscription-page; subscription_page_action
            else service_action; fi;;
        normalize-layout) installed_helper; lock_operation; python3 -I "$HELPER_ROOT/deployment_layout.py" --root "$ROOT" --component "${COMPONENT:-panel}";;
        cleanup-backups) cleanup_backups_action;;
        install-subscription-page|upgrade-subscription-page|uninstall-subscription-page|manage-subscription-page|configure-subscription-page) subscription_page_action;;
        migrate-remnawave-subscription-page) migrate_subscription_page_action;;
        migrate-marzban-panel) migrate_marzban;;
        install-*|upgrade-*|migrate-*) deploy;;
        *) service_action;;
    esac
}

# Release validation and deployment functions are defined below.

resolve_release() {
    local endpoint
    if [[ $VERSION == latest ]]; then endpoint="latest?remnacust_check=$(python3 -c 'import uuid; print(uuid.uuid4().hex)')"
    else endpoint="tags/v${VERSION#v}"; fi
    download "https://api.github.com/repos/$REPO/releases/$endpoint" "$WORK/release.json" ||
        die "Релиз $VERSION недоступен в GitHub ($REPO). Проверьте публикацию релиза и сеть. Установка не изменена."
    python3 - "$WORK/release.json" "$REPO" "$VERSION" "$WORK/resolved.json" <<'PY'
import json, re, sys
release=json.load(open(sys.argv[1]))
repo, requested=sys.argv[2:4]
tag=release.get('tag_name','')
if not re.fullmatch(r'v\d+\.\d+\.\d+(?:-[A-Za-z0-9]+(?:[.-][A-Za-z0-9]+)*)?',tag):
    raise SystemExit('Неподдерживаемый тег: нужен vMAJOR.MINOR.PATCH')
if release.get('draft') or (requested=='latest' and release.get('prerelease')):
    raise SystemExit('latest должен быть опубликованным стабильным выпуском')
if requested!='latest' and tag!='v'+requested.removeprefix('v'):
    raise SystemExit('Версия ответа GitHub не совпадает с выбранной')
assets={a['name']:a for a in release.get('assets',[]) if a.get('state')=='uploaded'}
runtime=f'remnacust-runtime-{tag}.tar.gz'
name=runtime if runtime in assets else f'remnacust-source-{tag}.tar.gz'
expected=f'https://github.com/{repo}/releases/download/{tag}/'
result={'tag':tag,'archive':name,'kind':'runtime' if name==runtime else 'source'}
for key, asset_name in [('source',name),('checksums','SHA256SUMS')]:
    asset=assets.get(asset_name,{})
    url=asset.get('browser_download_url','')
    if url!=expected+asset_name: raise SystemExit('Отсутствует готовый файл релиза: '+asset_name)
    result[key]=url
    if key=='source': result['digest']=asset.get('digest')
json.dump(result,open(sys.argv[4],'w'))
print(tag)
PY
}
json_value() { python3 -c 'import json,sys;print(json.load(open(sys.argv[1]))[sys.argv[2]])' "$WORK/resolved.json" "$1"; }
fetch_source() {
    local archive
    archive=$(json_value archive)
    download "$(json_value checksums)" "$WORK/SHA256SUMS"
    download "$(json_value source)" "$WORK/$archive"
    python3 - "$WORK" "$archive" "$REPO" "$HELPER_ROOT/images.py" <<'PY'
import hashlib,json,pathlib,re,sys,tarfile
root=pathlib.Path(sys.argv[1]);name=sys.argv[2]
lines=(root/'SHA256SUMS').read_text().splitlines()
matches=[line for line in lines if line.endswith('  '+name)]
if len(matches)!=1 or not re.fullmatch(r'[a-f0-9]{64}  '+re.escape(name),matches[0]):
    raise SystemExit('Нет однозначной SHA-256 суммы исходников')
hasher=hashlib.sha256()
with (root/name).open('rb') as stream:
    for chunk in iter(lambda: stream.read(1024*1024), b''): hasher.update(chunk)
actual=hasher.hexdigest()
if actual!=matches[0].split()[0]: raise SystemExit('SHA-256 исходников не совпадает')
digest=json.load(open(root/'resolved.json')).get('digest')
if digest and digest!='sha256:'+actual: raise SystemExit('SHA-256 не совпадает с метаданными GitHub')
destination=root/'source';destination.mkdir()
with tarfile.open(root/name) as archive:
    members=archive.getmembers()
    if len(members)>50000 or sum(m.size for m in members)>1024**3: raise SystemExit('Архив исходников слишком большой')
    paths=set()
    for m in members:
        p=pathlib.PurePosixPath(m.name)
        if p.is_absolute() or '..' in p.parts or not (m.isdir() or m.isfile()):
            raise SystemExit('Небезопасный путь или тип файла в архиве: '+m.name)
        if p in paths: raise SystemExit('Повторяющийся путь в архиве')
        paths.add(p)
    archive.extractall(destination, members=members, filter='data') if sys.version_info >= (3,12) else archive.extractall(destination,members=members)
kind=json.load(open(root/'resolved.json'))['kind']
required_files=['installer/installer.sh','installer/runtime.py','installer/database.cjs','installer/marzban.py','panel/backend/.env.sample']
required_files+=['installer/images.py','images.json','component-sources.json'] if kind=='runtime' else ['panel/Dockerfile','node/docker/Dockerfile','xray/core/core.go']
for required in required_files:
    if not (destination/required).is_file(): raise SystemExit('Неполный архив: '+required)
version=json.load(open(root/'resolved.json'))['tag'][1:]
if (destination/'VERSION').read_text().strip()!=version:
    raise SystemExit('VERSION не совпадает с тегом')
lock_path=destination/'component-sources.json'
lock=json.loads(lock_path.read_text()) if lock_path.is_file() else {}
if lock_path.is_file() and (not isinstance(lock,dict) or set(lock)!={'panel','node','core'}):
    raise SystemExit('Неверный список компонентов выпуска')
versions={}
for kind in ['panel','node','core']:
    entry=lock.get(kind,{})
    if not isinstance(entry,dict): raise SystemExit('Неверный компонент: '+kind)
    expected=entry.get('version',version)
    version_pattern=r'\d+\.\d+\.\d+'+(r'(?:\.\d+)?' if kind=='panel' else '')+r'(?:-[A-Za-z0-9]+(?:[.-][A-Za-z0-9]+)*)?'
    if not isinstance(expected,str) or not re.fullmatch(version_pattern,expected):
        raise SystemExit('Неверная версия компонента: '+kind)
    versions[kind]=expected
if json.load(open(root/'resolved.json'))['kind']=='runtime':
    import subprocess
    subprocess.run([sys.executable,sys.argv[4],'validate','--root',str(destination),
        '--tag','v'+version,'--assets',str(root/'release.json'),'--repository',sys.argv[3]],check=True)
    (root/'source.sha256').write_text(actual+'\n')
    raise SystemExit(0)
for package in ['panel/frontend','panel/backend','node','subscription-page/frontend','subscription-page/backend']:
    actual_version=json.load(open(destination/package/'package.json'))['version']
    expected=versions['node' if package=='node' else 'panel']
    if actual_version!=expected:
        raise SystemExit('Версия исходников не совпадает с закреплённым компонентом: '+package)
core=(destination/'xray/core/core.go').read_text()
numbers=[re.search(rf'Version_{axis}\s+byte\s*=\s*(\d+)',core) for axis in 'xyz']
if not all(numbers) or '.'.join(m.group(1) for m in numbers)!=versions['core'].split('-')[0]:
    raise SystemExit('Версия Xray не совпадает с закреплённым компонентом')
(root/'source.sha256').write_text(actual+'\n')
PY
}

choose_version() {
    if [[ -z $VERSION ]]; then
        if [[ -t 0 ]] && ! $YES; then VERSION=$(ask 'Версия установки' latest); else VERSION=latest; fi
    fi
    valid_version "$VERSION" || die 'Версия: latest или SemVer'
}
release_source() {
    choose_version
    installed_helper
    if [[ $ACTION == install-panel ]]; then DOMAIN=$(ask_confirmed_domain 'Домен панели' "$DOMAIN") || return $?; fi
    if [[ $ACTION == install-node && -n $NODE_DOMAIN && $NODE_DOMAIN_CONFIRMED != "$NODE_DOMAIN" ]]; then
        NODE_DOMAIN=$(ask_confirmed_domain 'Домен ноды' "$NODE_DOMAIN") || return $?
        NODE_DOMAIN_CONFIRMED=$NODE_DOMAIN
    fi
    if [[ $ACTION == install-node && -z ${REMNACUST_NODE_SECRET:-} ]]; then
        ask_node_secret || return 1
    fi
    installed_helper
    prepare_helpers_install
    TAG=$(resolve_release)
    step "Проверка выпуска $TAG" fetch_source
    SOURCE="$WORK/source"
    bash -n "$SOURCE/installer/installer.sh"
    [[ -f $SOURCE/images.json ]] || die 'В этом старом выпуске нет готовых Docker-образов. Выберите latest; сборка на сервере отключена.'
    python3 "$HELPER_ROOT/images.py" select --root "$SOURCE" --tag "$TAG" --assets "$WORK/release.json" \
        --repository "$REPO" --component "$COMPONENT" --architecture "$(dpkg --print-architecture)" > "$WORK/image.json"
    IMAGE=$(image_field image)
    COMPONENT_VERSION=$(image_field version)
}
installed_helper() {
    [[ -z $HELPER_ROOT ]] || return 0
    HELPER_ROOT=$(python3 -I - "$ENTRY_SCRIPT_PATH" "$WORK" "$HELPER_BUNDLE_SHA256" <<'PY'
import base64,gzip,hashlib,io,json,pathlib,re,sys,tarfile
entry=pathlib.Path(sys.argv[1]).resolve();body=entry.read_bytes().replace(b'\r\n',b'\n');work=pathlib.Path(sys.argv[2]);expected=sys.argv[3]
destination=work/('helpers-'+expected);contract='helper-contract.json';footer=b'\n# REMNACUST_HELPERS_V1\n';cache=pathlib.Path('/usr/local/lib/remnacust-installer/helpers')
def read(path,limit):
    if path.is_symlink() or not path.is_file():raise ValueError('not a regular helper')
    with path.open('rb') as stream:data=stream.read(limit+1)
    if len(data)>limit:raise ValueError('helper too large')
    return data.replace(b'\r\n',b'\n')
def module(raw,code):
    if hashlib.sha256(raw).hexdigest()!=expected:raise ValueError('helper manifest mismatch')
    item=json.loads(raw)['files']['helper_bundle.py']
    if len(code)!=item['bytes'] or hashlib.sha256(code).hexdigest()!=item['sha256']:raise ValueError('helper verifier mismatch')
    namespace={'__name__':'verified_helper_bundle','__file__':'<verified helper_bundle.py>'}
    exec(compile(code,namespace['__file__'],'exec'),namespace)
    return namespace
def finish(raw,files,verified):
    verified['snapshot'](body,raw,files,destination)
    saved=work/('helper-entry-'+expected+'.sh');saved.write_bytes(body);saved.chmod(0o600)
    print(destination);raise SystemExit(0)
hints=re.findall(rb'(?m)^# CACHE ([a-f0-9]{64}(?:-[a-f0-9]{32})?)$',body)
locations=[entry.parent]+([cache/hints[0].decode()] if len(hints)==1 else [])+[cache/expected]
for location in locations:
    try:
        raw=read(location/contract,32768);verified=module(raw,read(location/'helper_bundle.py',2*1024*1024))
        finish(raw,verified['read_files'](location,raw,source=location==entry.parent and location.name=='installer'),verified)
    except (OSError,ValueError,KeyError,TypeError):pass
try:
    tail=body.split(footer)[1]
    encoded=b''.join(line[7:] for line in tail.splitlines() if line.startswith(b'# DATA '))
    if not encoded or len(encoded)>6*1024*1024:raise ValueError('invalid helper payload')
    with gzip.GzipFile(fileobj=io.BytesIO(base64.b64decode(encoded,validate=True))) as stream:data=stream.read(16*1024*1024+1)
    if len(data)>16*1024*1024:raise ValueError('helper payload too large')
    files={}
    with tarfile.open(fileobj=io.BytesIO(data),mode='r:') as archive:
        members=archive.getmembers()
        if len(members)>33:raise ValueError('too many helpers')
        for member in members:
            if not member.isfile() or member.size>2*1024*1024 or '/' in member.name or '\\' in member.name or member.name in files:raise ValueError('unsafe helper payload')
            files[member.name]=archive.extractfile(member).read()
    raw=files.pop(contract);verified=module(raw,files['helper_bundle.py']);finish(raw,files,verified)
except Exception:pass
raise SystemExit('Не найден проверенный комплект помощников этого скрипта. Используйте installer.sh из выпуска или полный каталог исходников; данные не изменены.')
PY
    ) || return $?
    HELPER="$HELPER_ROOT/runtime.py"
    HELPER_ENTRY="$WORK/helper-entry-$HELPER_BUNDLE_SHA256.sh"
}
prepare_helpers_install() {
    installed_helper
    [[ -z $INSTALLED_HELPER_ROOT ]] || return 0
    INSTALLED_HELPER_ROOT=$(python3 -I "$HELPER_ROOT/helper_bundle.py" install --entry "$HELPER_ENTRY" --cohort "$HELPER_ROOT" \
        --cache-root "${1:-/usr/local/lib/remnacust-installer/helpers}" --output "$WORK/installer-entry.sh")
}
lock_operation() {
    command -v flock >/dev/null || die 'Нужен util-linux (flock)'
    mkdir -p "$ROOT/registry"
    exec 9>"$ROOT/.installer.lock"
    flock -n 9 || die 'Другой установщик уже работает'
}
database_environment() {
    python3 - "$WORK/container.before.json" "$WORK/database.env" <<'PY'
import json,pathlib,sys
c=json.load(open(sys.argv[1]))[0];e=dict(x.split('=',1) for x in c['Config']['Env'] if '=' in x)
values={k:e[k] for k in ['DATABASE_URL','APP_SECRET'] if k in e}
if any('\n' in v or '\r' in v for v in values.values()):raise SystemExit('Unsupported database environment')
pathlib.Path(sys.argv[2]).write_text(''.join(k+'='+v+'\n' for k,v in values.items()))
PY
    python3 - "$WORK/container.before.json" "$WORK/database-networks.txt" <<'PY'
import json,pathlib,sys
c=json.load(open(sys.argv[1]))[0]
networks=c.get('NetworkSettings',{}).get('Networks') or {}
pathlib.Path(sys.argv[2]).write_text(''.join(name+'\n' for name in networks))
PY
    local network
    local -a ids=()
    : > "$WORK/database-peer-ids.txt"
    while IFS= read -r network; do
        docker ps --quiet --filter "network=$network" >> "$WORK/database-peer-ids.txt"
    done < "$WORK/database-networks.txt"
    mapfile -t ids < <(sort -u "$WORK/database-peer-ids.txt")
    if ((${#ids[@]})); then
        docker inspect "${ids[@]}" | python3 -c '
import json,sys
peers=json.load(sys.stdin)
json.dump([{"Id":c.get("Id"),"Name":c.get("Name"),
           "State":{"Running":c.get("State",{}).get("Running")},
           "NetworkSettings":{"Networks":c.get("NetworkSettings",{}).get("Networks") or {}}}
          for c in peers],sys.stdout)
' > "$WORK/network-containers.json"
    else printf '[]\n' > "$WORK/network-containers.json"; fi
    helper database-network --inspect "$WORK/container.before.json" --roles "$WORK/network-containers.json" \
        --network "${REMNACUST_DATABASE_NETWORK:-}" --target "$WORK/database.network"
}
database_run() {
    docker run --rm -i --network "$(cat "$WORK/database.network")" --env-file "$WORK/database.env" \
        --entrypoint node "$IMAGE" - "$@" < "$(dirname "$HELPER")/database.cjs"
}
verify_database() {
    # The verified helper script and the snapshot use separate input channels.
    docker run --rm -i --network "$(cat "$WORK/database.network")" --env-file "$WORK/database.env" \
        --mount "type=bind,src=$(dirname "$HELPER")/database.cjs,dst=/tmp/verify.cjs,readonly" \
        --entrypoint node "$IMAGE" /tmp/verify.cjs verify < "$BACKUP/fingerprints.json"
}
check_writers() {
    local -a ids=(); mapfile -t ids < <(docker ps --quiet)
    ((${#ids[@]})) || return 0
    docker inspect "${ids[@]}" > "$WORK/running-containers.json"
    python3 - "$WORK/running-containers.json" "$WORK/container.before.json" "$PROJECT" <<'PY'
import json,sys
env=lambda c:dict(s.split('=',1) for s in c['Config'].get('Env',[]) if '=' in s)
database=env(json.load(open(sys.argv[2]))[0]).get('DATABASE_URL')
for c in json.load(open(sys.argv[1])):
 if database and env(c).get('DATABASE_URL')==database and (c['Config'].get('Labels') or {}).get('com.docker.compose.project')!=sys.argv[3]:
  raise SystemExit('Found an external application using this database; stop it before migration')
PY
}
backup_hashes() {
    helper hash-backup --directory "$BACKUP"
}
validate_node_key() {
    python3 - "$WORK/node-check.env" <<'PY'
import os,pathlib,sys
pathlib.Path(sys.argv[1]).write_text('SECRET_KEY='+os.environ['REMNACUST_NODE_SECRET']+'\n')
PY
    docker run --rm -i --env-file "$WORK/node-check.env" --entrypoint node "$IMAGE" - <<'JS'
const crypto=require('node:crypto');
try {
 const p=JSON.parse(Buffer.from(process.env.SECRET_KEY,'base64').toString());
 const ca=new crypto.X509Certificate(p.caCertPem),cert=new crypto.X509Certificate(p.nodeCertPem);
 const key=crypto.createPrivateKey(p.nodeKeyPem);crypto.createPublicKey(p.jwtPublicKey);
 if (!ca.verify(ca.publicKey)||!cert.verify(ca.publicKey)||!cert.checkPrivateKey(key)||Date.parse(cert.validTo)<Date.now()||Date.parse(cert.validFrom)>Date.now()||Date.parse(ca.validTo)<Date.now())throw Error();
}catch{console.error('Invalid or expired node certificate package');process.exit(1)}
JS
}
backup_password_wizard() {
    local password=${REMNACUST_BACKUP_PASSWORD:-} repeated
    while true; do
        if [[ -z $password && -t 0 ]]; then
            printf '  Защита резервных копий · 16–256 символов без пробелов. Enter — создать пароль автоматически.\n' >&2
            IFS= read -r -s -p 'Пароль резервных копий: ' password || return 1
            printf '\n' >&2
            if [[ -n $password ]]; then
                IFS= read -r -s -p 'Повторите пароль: ' repeated || return 1
                printf '\n' >&2
                if [[ $password != "$repeated" ]]; then
                    printf '  Пароли не совпадают.\n' >&2; password=''; continue
                fi
            fi
        fi
        if [[ -z $password ]]; then password=$(python3 -c 'import secrets; print(secrets.token_urlsafe(32))'); fi
        if REMNACUST_BACKUP_PASSWORD="$password" python3 - "$WORK/backup-password.txt" <<'PY'
import os,re,sys
password=os.environ['REMNACUST_BACKUP_PASSWORD']
if not re.fullmatch(r'[\x21-\x7e]{16,256}',password): raise SystemExit(1)
fd=os.open(sys.argv[1],os.O_WRONLY|os.O_CREAT|os.O_EXCL|os.O_NOFOLLOW,0o600)
with os.fdopen(fd,'w') as file: file.write(password)
PY
        then break; fi
        [[ -t 0 && -z ${REMNACUST_BACKUP_PASSWORD:-} ]] || die 'Пароль резервных копий должен содержать 16–256 символов ASCII без пробелов'
        printf '  Нужно 16–256 символов ASCII без пробелов.\n' >&2; password=''
    done
    unset REMNACUST_BACKUP_PASSWORD
}
initialize_panel_backups() {
    local encrypted
    # Fresh Compose has an image only, so run never builds it; refuse any pull here.
    compose run --rm --no-deps --pull never -T --entrypoint node \
        -v "$DEPLOY/backup-password.txt:/run/remnacust-backup-password:ro" "$(get mainService)" - \
        > "$WORK/backup-envelope" <<'JS'
const fs = require('node:fs');
const crypto = require('node:crypto');
const path = require('node:path');
try {
    const password = fs.readFileSync('/run/remnacust-backup-password');
    if (!/^[\x21-\x7e]{16,256}$/.test(password.toString()) || !process.env.APP_SECRET) throw Error();
    const directory = process.env.XERA_BACKUPS_DIR || '/opt/app/backups';
    if (!fs.lstatSync(directory).isDirectory()) throw Error();
    fs.chmodSync(directory, 0o700);
    const salt = crypto.randomBytes(16);
    const derived = crypto.scryptSync(password, salt, 32);
    fs.writeFileSync(path.join(directory, '.backup-key'), Buffer.concat([salt, derived]), {flag: 'wx', mode: 0o600});
    const key = crypto.createHmac('sha256', process.env.APP_SECRET).update('xera-keyring-v1').digest();
    const iv = crypto.randomBytes(12);
    const cipher = crypto.createCipheriv('aes-256-gcm', key, iv);
    const ciphertext = Buffer.concat([cipher.update(password), cipher.final()]);
    process.stdout.write('xera1:' + Buffer.concat([iv, cipher.getAuthTag(), ciphertext]).toString('base64'));
    password.fill(0); derived.fill(0); key.fill(0);
} catch {
    console.error('Не удалось подготовить защиту резервных копий. Проверьте доступ к тому backups.');
    process.exitCode = 1;
}
JS
    encrypted=$(cat "$WORK/backup-envelope")
    [[ $encrypted =~ ^xera1:[A-Za-z0-9+/=]+$ ]] || return 1
    # Override a sample value without putting the password in arguments or the log.
    sed -i '/^XERA_BACKUP_PASSWORD_ENC=/d' "$DEPLOY/.env"
    printf '\nXERA_BACKUP_PASSWORD_ENC=%s\n' "$encrypted" >> "$DEPLOY/.env"
}

panel_net_admin_wizard() {
    [[ $COMPONENT == panel ]] || return 0
    if [[ -t 0 ]] && ! $YES && ! $PANEL_NET_ADMIN_SET; then
        info 'NET_ADMIN разрешает управление сетью внутри контейнера панели.'
        info 'Для сетевых ограничений и закрытия соединений разрешите NET_ADMIN на нодах при их установке.'
        local choice
        choice=$(ask_yes_no 'Добавить NET_ADMIN контейнеру панели?') || return $?
        PANEL_NET_ADMIN=false; [[ $choice != yes ]] || PANEL_NET_ADMIN=true
        PANEL_NET_ADMIN_SET=true
    fi
    if $PANEL_NET_ADMIN && ! python3 "$HELPER" --help | grep -q -- '--panel-net-admin'; then
        die 'Этот выпуск не поддерживает выбор NET_ADMIN панели. Выберите latest.'
    fi
}

node_effective_net_admin() {
    local id=${1:-${CONTAINER:-}}
    if [[ -z ${1:-} && -n ${WORK:-} && -f $WORK/container.before.json ]]; then
        id=$(python3 -c 'import json,sys;v=json.load(open(sys.argv[1]));print((v[0] if isinstance(v,list) else v).get("Id",""))' "$WORK/container.before.json") || return 1
    fi
    [[ -n $id ]] || return 1
    # Read the effective capability of an actual process in this container.
    timeout 10 docker exec "$id" node -e 'const fs=require("node:fs");const m=fs.readFileSync("/proc/self/status","utf8").match(/^CapEff:\s*([a-f0-9]+)/mi);if(!m)process.exit(2);process.stdout.write((BigInt("0x"+m[1])&(1n<<12n))!==0n?"yes":"no")' 2>/dev/null
}
node_net_admin_wizard() {
    [[ $COMPONENT == node ]] || return 0
    local choice enabled=no effective=unknown
    if [[ -n ${1:-} ]]; then
        enabled=$(helper node-capability --source "$1" --state "$STATE")
        effective=$(node_effective_net_admin) || effective=unknown
        if [[ $effective == yes ]]; then
            if [[ $enabled != yes ]]; then
                helper node-capability --source "$1" --state "$STATE" --key enable >/dev/null
            fi
            info 'NET_ADMIN ноды включён; право сохранится после обновления.'
            NODE_NET_ADMIN=true
            return 0
        fi
        if [[ $enabled == yes ]]; then
            info 'NET_ADMIN указан в Compose, но фактическое право контейнера не подтверждено.'
        fi
        NODE_NET_ADMIN=false
    fi
    if $PANEL_NET_ADMIN_SET; then
        NODE_NET_ADMIN=$PANEL_NET_ADMIN
    elif [[ -t 0 ]] && ! $YES; then
        info 'NET_ADMIN нужен для сетевых ограничений и принудительного закрытия соединений. Без него эти возможности ограничены.'
        choice=$(ask_yes_no 'Добавить NET_ADMIN контейнеру ноды?') || return $?
        NODE_NET_ADMIN=false; [[ $choice != yes ]] || NODE_NET_ADMIN=true
    fi
    if [[ -n ${1:-} ]] && $NODE_NET_ADMIN; then
        helper node-capability --source "$1" --state "$STATE" --key enable >/dev/null
        NODE_NET_ADMIN_ADDED=true
    fi
}


subscription_panel_endpoint() {
    local endpoint=${PAGE_PANEL_URL:-} choice
    if [[ -z $endpoint && -f $ROOT/registry/panel.json ]]; then
        endpoint=auto
        if [[ -t 0 ]] && ! $YES; then
            choice=$(ask_yes_no 'Использовать локальную панель для страницы подписки?' y) || return $?
            [[ $choice == yes ]] || endpoint=''
        fi
    fi
    while true; do
        [[ -n $endpoint ]] || endpoint=$(ask_required 'HTTPS адрес панели') || return $?
        if [[ $endpoint == auto ]]; then printf auto; return; fi
        if ! endpoint=$(python3 -I "$HELPER_ROOT/subscription_pages.py" panel-url --root "$ROOT" --panel-url "$endpoint"); then
            [[ -t 0 ]] && ! $YES || return 1
            printf '  Укажите HTTPS адрес панели без пути, пароля и параметров.\n' >&2
            endpoint=''; continue
        fi
        if [[ -t 0 ]] && ! $YES; then
            choice=$(ask_yes_no "Использовать панель $endpoint?" y) || return $?
            if [[ $choice != yes ]]; then endpoint=''; continue; fi
        fi
        printf '%s' "$endpoint"; return
    done
}
subscription_page_token() {
    local endpoint=$1 token_file=$2
    if [[ -n $PAGE_TOKEN_FILE ]]; then
        python3 -I "$HELPER_ROOT/subscription_pages.py" token-file --root "$ROOT" --token-file "$PAGE_TOKEN_FILE" --target "$token_file" || return $?
    elif [[ -n ${REMNACUST_SUBSCRIPTION_TOKEN:-} ]]; then
        printf '%s' "$REMNACUST_SUBSCRIPTION_TOKEN" > "$token_file"
    elif [[ $endpoint == auto ]]; then
        local panel_id
        panel_id=$(python3 -I - "$ROOT/registry/panel.json" "$HELPER_ROOT" <<'PY'
import json,sys
sys.path.insert(0,sys.argv[2])
from subscription_pages import inspect
s=json.load(open(sys.argv[1]));c=inspect({**s,'service':s['mainService']})
if not c or not c.get('State',{}).get('Running'):raise SystemExit('Локальная панель не запущена')
print(c['Id'])
PY
        )
        local reuse_env="$WORK/subscription-reuse.env"
        python3 -I "$HELPER_ROOT/subscription_pages.py" reuse-token-env --root "$ROOT" --directory "$DEPLOY" --project "$PROJECT" --token-file "$reuse_env"
        docker exec -i --env-file "$reuse_env" --env "REMNACUST_SUBSCRIPTION_TOKEN_UUID=$(python3 -c 'import uuid;print(uuid.uuid4())')" "$panel_id" node - < "$HELPER_ROOT/subscription.cjs" > "$token_file"
        rm -f -- "$reuse_env"
    else
        if [[ -t 0 ]]; then
            local token
            while true; do
                read -r -s -p 'API-токен с правами страницы подписки: ' token || return 1
                printf '\n' >&2
                [[ -z $token ]] || break
                info 'Пустой токен: повторите ввод.'
            done
            printf '%s' "$token" > "$token_file"; unset token
        else die 'Нужен REMNACUST_SUBSCRIPTION_TOKEN или локальная панель (--panel-url auto)'; fi
    fi
    chmod 600 "$token_file"
}

migrate_subscription_page_action() {
    installed_helper
    local script="$HELPER_ROOT/subscription_pages.py" count index=1 selected_container needs_connection endpoint token_file result
    local -a selectors=() connection_options=()
    [[ -z $CONTAINER ]] || selectors+=(--container "$CONTAINER")
    [[ -z $DIRECTORY ]] || selectors+=(--directory "$DIRECTORY")
    [[ -z $COMPOSE_FILE$PROJECT ]] || die 'Выберите существующую страницу через --container или --directory; её Compose-проект сохраняется.'
    python3 -I "$script" migration-candidates --root "$ROOT" "${selectors[@]}" > "$WORK/page-migration-candidates.json" || return $?
    count=$(python3 -c 'import json,sys;print(len(json.load(open(sys.argv[1]))))' "$WORK/page-migration-candidates.json")
    if ((count == 0)); then
        [[ -z $CONTAINER$DIRECTORY ]] || die 'Указанный источник не распознан; его контейнеры и файлы не изменены. Проверьте --container/--directory либо выберите install-subscription-page для новой установки.'
        info 'Страница для переноса не найдена. Открываем мастер установки: укажите панель, API-токен, домен и порт. Существующие контейнеры и файлы не перезаписываются.'
        ACTION=install-subscription-page
        subscription_page_action
        return $?
    fi
    lock_operation
    python3 - "$WORK/page-migration-candidates.json" <<'PYMIGRATE'
import json,sys
for number,item in enumerate(json.load(open(sys.argv[1])),1):
    print(f"  {number}. {item['project']}/{item['service']} · {item['directory']}")
PYMIGRATE
    if ((count > 1)); then
        [[ -t 0 ]] || die 'Найдено несколько страниц; укажите точный --container или --directory.'
        while true; do
            index=$(ask_required 'Номер страницы для переноса') || return $?
            if [[ $index =~ ^[0-9]{1,3}$ ]] && ((10#$index >= 1 && 10#$index <= count)); then index=$((10#$index)); break; fi
            printf '  Выберите номер от 1 до %s.\n' "$count" >&2
        done
    fi
    selected_container=$(python3 -c 'import json,sys;print(json.load(open(sys.argv[1]))[int(sys.argv[2])-1]["container"])' "$WORK/page-migration-candidates.json" "$index")
    needs_connection=$(python3 -c 'import json,sys;print("yes" if json.load(open(sys.argv[1]))[int(sys.argv[2])-1].get("needsConnection") else "no")' "$WORK/page-migration-candidates.json" "$index")
    prepare_host; choose_version
    confirm "Перенести выбранную страницу подписки на Remnacust ($VERSION); подключение к панели и настройки сохраняются"
    release_source; select_subscription_image
    step 'Готовый образ сайта подписки' prepare_subscription_image
    if [[ $needs_connection == yes || -n $PAGE_PANEL_URL$PAGE_TOKEN_FILE ]]; then
        info 'Укажите подключение страницы к панели; изменения будут применены только после проверки адреса и API-токена.'
        endpoint=$(subscription_panel_endpoint) || return $?
        token_file="$WORK/page-migration-token.txt"
        subscription_page_token "$endpoint" "$token_file" || return $?
        connection_options=(--panel-url "$endpoint" --token-file "$token_file")
    fi
    result=0
    step 'Перенос страницы подписки' python3 -I "$script" migrate --root "$ROOT" --container "$selected_container" --image "$SUBSCRIPTION_IMAGE" --version "$SUBSCRIPTION_IMAGE_VERSION" --release "$TAG" "${connection_options[@]}" || result=$?
    [[ -z ${token_file:-} ]] || rm -f -- "$token_file"
    ((result == 0)) || return "$result"
    install_cli
    info 'Страница перенесена. Домен, API-токен, сети, тома и состояние запуска сохранены. Панель не обновлялась.'
    if [[ ${REMNACUST_MENU_COMPLETION_FD:-} == 3 ]]; then printf 'completed\n' >&3; fi
}

subscription_page_action() {
    local script choice token_file endpoint
    if [[ $ACTION == uninstall-subscription-page ]]; then
        command -v python3 >/dev/null || die 'Для удаления нужен python3'
        command -v docker >/dev/null || die 'Docker недоступен'
        lock_operation
        installed_helper
        select_managed_page || return $?
        info 'Удаляется только выбранная страница и её отдельный proxy, если он принадлежит этой странице. Панель, БД, настройки и тома сохраняются.'
        confirm "Удалить страницу подписки $PAGE_ID"
        local archive
        archive=$(python3 -I "$HELPER_ROOT/subscription_pages.py" uninstall --root "$ROOT" --page-id "$PAGE_ID") || return $?
        info "Страница подписки удалена. Настройки сохранены на месте; копия Compose: $archive"
        return
    fi
    if [[ $ACTION == configure-subscription-page ]]; then
        command -v python3 >/dev/null || die 'Для настройки нужен python3'
        command -v docker >/dev/null || die 'Docker недоступен'
        lock_operation; installed_helper
        select_managed_page || return $?
        local info_file="$WORK/page-connection-info.json"
        python3 -I "$HELPER_ROOT/subscription_pages.py" connection-info --root "$ROOT" --page-id "$PAGE_ID" > "$info_file" || return $?
        DEPLOY=$(python3 -c 'import json,sys;print(json.load(open(sys.argv[1]))["directory"])' "$info_file")
        PROJECT=$(python3 -c 'import json,sys;print(json.load(open(sys.argv[1]))["project"])' "$info_file")
        endpoint=$(subscription_panel_endpoint) || return $?
        confirm 'Сменить панель и API-токен страницы подписки; при ошибке сохранить прежнее подключение'
        token_file="$WORK/subscription-token.txt"
        subscription_page_token "$endpoint" "$token_file" || return $?
        python3 -I "$HELPER_ROOT/subscription_pages.py" configure --root "$ROOT" --page-id "$PAGE_ID" --panel-url "$endpoint" --token-file "$token_file" || return $?
        rm -f -- "$token_file"
        info 'Панель и токен страницы обновлены. Прежняя конфигурация сохранена в backups; состояние запуска страницы сохранено.'
        return
    fi
    if [[ $ACTION == manage-subscription-page ]]; then
        command -v python3 >/dev/null || die 'Для управления нужен python3'
        command -v docker >/dev/null || die 'Docker недоступен'
        lock_operation
        installed_helper
        script="$HELPER_ROOT/subscription_pages.py"
        [[ -f $script ]] || die 'Обновите установщик: управление страницами недоступно в старом выпуске'
        case "${PAGE_OPERATION:-list}" in list|status|logs|start|stop|restart) ;; *) die 'Действие страницы: list, status, logs, start, stop, restart';; esac
        if [[ ${PAGE_OPERATION:-list} == list ]]; then
            python3 -I "$script" list --root "$ROOT"
            [[ -t 0 ]] || return 0
            select_managed_page || return $?
            COMPONENT=subscription-page
            component_menu || return $?
            [[ -n $ACTION ]] || return 0
            if [[ $ACTION == change-domain || $ACTION == show-config ]]; then manage_component_action; return; fi
            if [[ $ACTION == uninstall-subscription-page || $ACTION == configure-subscription-page ]]; then subscription_page_action; return; fi
            PAGE_OPERATION=$ACTION
        fi
        if [[ -z $PAGE_ID ]]; then
            select_managed_page || return $?
        fi
        case "$PAGE_OPERATION" in status|logs) ;; *) confirm "$PAGE_OPERATION страницы $PAGE_ID";; esac
        python3 -I "$script" "$PAGE_OPERATION" --root "$ROOT" --page-id "$PAGE_ID"
        return
    fi
    if [[ $ACTION == install-subscription-page ]]; then
        installed_helper
        local target_project=${PROJECT:-remnacust-subscription-page} target_directory=${DIRECTORY:-$ROOT/subscription-page} existing
        if [[ -z $DIRECTORY && $target_project != remnacust-subscription-page ]]; then target_directory="$ROOT/subscription-pages/$target_project"; fi
        existing=$(python3 -I "$HELPER_ROOT/subscription_pages.py" existing-target --root "$ROOT" --directory "$target_directory" --project "$target_project") || return $?
        if [[ $existing != null ]]; then
            PAGE_ID=$(python3 -c 'import json,sys;print(json.loads(sys.argv[1])["id"])' "$existing")
            python3 -c 'import json,sys;v=json.loads(sys.argv[1]);print("  Страница уже установлена: "+v["name"]+" · "+v["domain"])' "$existing"
            [[ -t 0 ]] || die "Повторная установка не нужна. Используйте upgrade-subscription-page --page-id $PAGE_ID или manage-subscription-page --page-id $PAGE_ID."
            info 'Открываем управление существующей страницей; новая копия и новый токен не создаются.'
            ACTION=manage-subscription-page; PAGE_OPERATION=list
            subscription_page_action
            return
        fi
    fi
    prepare_host; lock_operation
    choose_version
    confirm "Выполнить $ACTION ($VERSION)"
    release_source
    script="$HELPER_ROOT/subscription_pages.py"
    select_subscription_image
    step 'Готовый образ сайта подписки' prepare_subscription_image
    if [[ $ACTION == install-subscription-page && -z $PROJECT && -z $DIRECTORY ]]; then
        local owner
        owner=$(python3 -I "$script" reuse-port --root "$ROOT" --port "${PORT:-$SUBSCRIPTION_PORT}") || return $?
        if [[ $owner != null ]]; then
            PAGE_ID=$(python3 -c 'import json,sys;print(json.loads(sys.argv[1])["id"])' "$owner")
            if [[ -n $DOMAIN ]]; then
                local current_domain
                current_domain=$(python3 -c 'import json,sys;print(json.loads(sys.argv[1])["domain"])' "$owner")
                [[ $DOMAIN == "$current_domain" ]] || die 'На этом порту уже работает ваша страница. Сначала обновите её без --domain; смена адреса доступна в управлении страницей.'
            fi
            info "Порт ${PORT:-$SUBSCRIPTION_PORT} занят нашей страницей: обновляем её на месте. Пересоздаётся только контейнер страницы; токен, настройки и остальные сервисы сохраняются."
            ACTION=upgrade-subscription-page
        fi
    fi
    if [[ $ACTION == upgrade-subscription-page ]]; then
        if [[ -z $PAGE_ID ]]; then
            python3 -I "$script" list --root "$ROOT"
            PAGE_ID=$(ask_required 'ID страницы для обновления') || return $?
        fi
        python3 -I "$script" upgrade --root "$ROOT" --page-id "$PAGE_ID" --image "$SUBSCRIPTION_IMAGE" --version "$SUBSCRIPTION_IMAGE_VERSION" --release "$TAG"
        python3 -I "$HELPER_ROOT/deployment_layout.py" --root "$ROOT" --cleanup-backups --component subscription-page
        info "Страница подписки обновлена до $SUBSCRIPTION_IMAGE_VERSION; состояние запуска сохранено."
        if [[ ${REMNACUST_MENU_COMPLETION_FD:-} == 3 ]]; then printf 'completed\n' >&3; fi
        return
    fi
    endpoint=$(subscription_panel_endpoint) || return $?
    DOMAIN=$(ask_confirmed_domain 'Домен страницы подписки' "$DOMAIN") || return $?
    PROJECT=${PROJECT:-remnacust-subscription-page}
    DEPLOY=${DIRECTORY:-$ROOT/subscription-page}
    if [[ -z $DIRECTORY && $PROJECT != remnacust-subscription-page ]]; then DEPLOY="$ROOT/subscription-pages/$PROJECT"; fi
    PORT=$(choose_subscription_port "${PORT:-$SUBSCRIPTION_PORT}") || return $?
    if ! $PROXY_SET; then
        PROXY=existing
        if [[ -t 0 ]] && ! $YES; then
            choice=$(ask_yes_no 'Установить отдельный Caddy для HTTPS? Только если порты 80/443 свободны') || return $?
            [[ $choice != yes ]] || PROXY=caddy
        fi
    fi
    if [[ $PROXY == caddy ]]; then port_free 80; port_free 443; docker pull caddy:2.11.9-alpine; fi
    token_file="$WORK/subscription-token.txt"
    subscription_page_token "$endpoint" "$token_file" || return $?
    chmod 600 "$token_file"
    PAGE_ID=$(python3 -I "$script" install --root "$ROOT" --directory "$DEPLOY" --project "$PROJECT" --panel-url "$endpoint" --token-file "$token_file" --port "$PORT" --image "$SUBSCRIPTION_IMAGE" --domain "$DOMAIN" --proxy "$PROXY")
    rm -f -- "$token_file"
    install_cli
    info "Страница установлена. ID: $PAGE_ID. Каталог: $DEPLOY"
    info "Версия страницы подписки: $SUBSCRIPTION_IMAGE_VERSION. Установка страницы не обновляет панель."
    [[ $PROXY != existing ]] || info "Направьте HTTPS домена $DOMAIN на 127.0.0.1:$PORT в вашем reverse proxy."
    if [[ ${REMNACUST_MENU_COMPLETION_FD:-} == 3 ]]; then printf 'completed\n' >&3; fi
}

subscription_wizard() {
    local normalized preset=false choice operation=subscription-urls
    [[ -z $SUBSCRIPTION_URLS && $SUBSCRIPTION_SET == false ]] || preset=true
    if ! python3 "$HELPER" --help | grep -q -- '--subscription-urls'; then
        if $preset || $SUBSCRIPTION_PAGE; then die 'Этот выпуск не поддерживает адреса сайта подписки. Выберите latest.'; fi
        return 0
    fi
    if [[ -t 0 ]] && ! $YES && ! $SUBSCRIPTION_PAGE_SET; then
        info 'Сайт подписки — отдельная страница для пользователей; нужен отдельный домен.'
        choice=$(ask_yes_no 'Установить сайт подписки?') || return $?
        [[ $choice != yes ]] || SUBSCRIPTION_PAGE=true
    fi
    if $SUBSCRIPTION_PAGE; then
        [[ -f ${HELPER%/*}/subscription.cjs ]] && python3 "$HELPER" --help | grep -q -- '--subscription-image' || die 'Для установки сайта подписки выберите latest.'
        operation=subscription-domains
    elif ! $preset; then
        SUBSCRIPTION_URLS="https://$DOMAIN/api/sub"
        info 'Сайт подписки не устанавливается; ссылки выдаёт панель. Позже: remnacust install-subscription-page.'
        return 0
    fi
    while true; do
        if [[ -t 0 ]] && ! $YES && ! $preset; then
            info 'Укажите один или два отдельных домена через запятую; первый — основной.'
            info "HTTPS сайта: тот же способ, что у панели ($PROXY / ${TLS_METHOD:-ваш proxy})."
            SUBSCRIPTION_URLS=$(ask_required 'Домены сайта подписки') || return $?
        fi
        if normalized=$(helper "$operation" --domain "$DOMAIN" --subscription-urls "$SUBSCRIPTION_URLS"); then
            if [[ -t 0 ]] && ! $YES; then
                choice=$(ask_yes_no "Использовать адреса сайта подписки: ${normalized//$'\n'/, }?" y) || return $?
                if [[ $choice != yes ]]; then preset=false; SUBSCRIPTION_URLS=''; continue; fi
            fi
            if $SUBSCRIPTION_PAGE; then
                SUBSCRIPTION_URLS="https://${normalized//$'\n'/,https://}"
            else SUBSCRIPTION_URLS=${normalized//$'\n'/,}; fi
            if $SUBSCRIPTION_PAGE; then info "Будет установлен сайт подписки: $SUBSCRIPTION_URLS"
            else info "Используем существующий сайт: $SUBSCRIPTION_URLS; новый контейнер сайта не создаётся."; fi
            return 0
        fi
        [[ -t 0 ]] && ! $YES && ! $preset || die 'Исправьте --subscription-urls: один или два адреса сайта подписки'
    done
}
panel_ipv6_candidate() {
    [[ $COMPONENT == panel ]] || return 0
    case "$ACTION" in install-panel|upgrade-panel|migrate-remnawave-panel) ;; *) return 0;; esac
    helper panel-ipv6 --source "$1" --state "$STATE" --key "$PANEL_IPV6_MODE"
}
fresh_files() {
    local -a subscription_options=()
    local -a capability_options=()
    if [[ $COMPONENT == panel ]] && $PANEL_NET_ADMIN; then capability_options=(--panel-net-admin); fi
    if [[ $COMPONENT == node ]] && ! $NODE_NET_ADMIN; then capability_options=(--node-no-net-admin); fi
    if [[ $COMPONENT == node ]]; then capability_options+=(--node-site-mode "${NODE_SITE_MODE:-selfsteal}" --node-site-port "${NODE_SITE_PORT:-443}" --node-inbound-port "${NODE_INBOUND_PORT:-8443}"); fi
    [[ $COMPONENT != panel || -z $SUBSCRIPTION_URLS ]] || subscription_options=(--subscription-urls "$SUBSCRIPTION_URLS")
    if [[ $COMPONENT == panel ]] && $SUBSCRIPTION_PAGE; then
        subscription_options+=(--subscription-image "$SUBSCRIPTION_IMAGE" --subscription-port "$SUBSCRIPTION_PORT")
    fi
    DEPLOY=${DIRECTORY:-$ROOT/$COMPONENT}; PROJECT=${PROJECT:-remnacust-$COMPONENT}
    [[ $DEPLOY == /* && $DEPLOY != / && ! -L $DEPLOY ]] || die 'Укажите безопасный абсолютный каталог'
    if [[ -d $DEPLOY ]] && [[ -n $(find "$DEPLOY" -mindepth 1 -maxdepth 1 -print -quit) ]]; then die 'Каталог не пуст: выберите upgrade или migrate'; fi
    if [[ -e $ROOT/registry/$COMPONENT.json || -L $ROOT/registry/$COMPONENT.json ]]; then
        [[ -n $REINSTALL_RECORD && ! -L $ROOT/registry/$COMPONENT.json ]] && cmp -- "$REINSTALL_RECORD" "$ROOT/registry/$COMPONENT.json" >/dev/null || die 'Компонент уже зарегистрирован'
    fi
    if [[ $COMPONENT == panel ]]; then
        [[ -z $NODE_DOMAIN$PANEL_IP ]] || die '--node-domain и --panel-ip предназначены для install-node'
        [[ -n $DOMAIN ]] || DOMAIN=$(ask_confirmed_domain 'Домен панели') || return $?
        PORT=${PORT:-3000}
    else
        PORT=${PORT:-2222}
        if [[ -z ${REMNACUST_NODE_SECRET:-} ]]; then
            ask_node_secret || return 1
        fi
        export REMNACUST_NODE_SECRET
    fi
    local -a validation=(--domain "$DOMAIN" --node-domain "$NODE_DOMAIN" --port "$PORT" --project "$PROJECT")
    [[ -z $PANEL_IP ]] || validation+=(--key "$PANEL_IP")
    helper validate "${validation[@]}"
    local project_containers
    project_containers=$(docker ps --all --quiet --filter "label=com.docker.compose.project=$PROJECT") || die 'Не удалось повторно проверить проект Compose: Docker недоступен'
    [[ -z $project_containers ]] || die 'Проект Compose уже существует; используйте upgrade или migrate'
    if project_has_volumes "$PROJECT"; then die 'Тома выбранного проекта уже существуют; для новой установки выберите другое --project-name'; fi
    port_free "$PORT"
    if [[ $COMPONENT == panel && $PROXY == caddy ]]; then port_free 80; port_free 443; fi
    if [[ $COMPONENT == node ]]; then step 'Проверка ключа ноды' validate_node_key; fi
    mkdir -p "$DEPLOY"; chmod 700 "$DEPLOY"
    if [[ $COMPONENT == panel ]]; then
        [[ -f $WORK/backup-password.txt && ! -L $WORK/backup-password.txt ]] || backup_password_wizard
        cp -- "$WORK/backup-password.txt" "$DEPLOY/backup-password.txt"; chmod 600 "$DEPLOY/backup-password.txt"
        helper panel-env --source "$SOURCE/panel/backend/.env.sample" --target "$DEPLOY/.env" --domain "$DOMAIN" --port "$PORT" "${subscription_options[@]}"
        if $SUBSCRIPTION_PAGE; then
            : > "$DEPLOY/subscription.env"; chmod 600 "$DEPLOY/subscription.env"
            tls_helper caddy --domain "$DOMAIN" --email "$EMAIL" --method "${TLS_METHOD:-auto}" --directory "$DEPLOY" --subscription-urls "$SUBSCRIPTION_URLS"
        elif [[ ${TLS_METHOD:-auto} == auto ]]; then
            { [[ -z $EMAIL ]] || printf '{\n    email %s\n}\n\n' "$EMAIL"; printf '%s {\n    reverse_proxy remnawave:3000\n}\n' "$DOMAIN"; } > "$DEPLOY/Caddyfile"
        else tls_helper caddy --domain "$DOMAIN" --email "$EMAIL" --method "$TLS_METHOD" --directory "$DEPLOY"; fi
    else
        helper node-env --target "$DEPLOY/.env" --port "$PORT"
        mkdir -p "$DEPLOY/run" "$DEPLOY/logs"
        install -d -m 0700 "$DEPLOY/state/host-policy" "$DEPLOY/state/core-manager"
    fi
    STATE="$WORK/state.json"
    helper fresh --component "$COMPONENT" --directory "$DEPLOY" --project "$PROJECT" --image "$IMAGE" --domain "$DOMAIN" \
        --port "$PORT" --proxy "$PROXY" --node-domain "$NODE_DOMAIN" "${subscription_options[@]}" "${capability_options[@]}" --target "$DEPLOY/docker-compose.yml" --state "$STATE"
    panel_ipv6_candidate "$DEPLOY/docker-compose.yml"
    if [[ $COMPONENT == panel && $PROXY == caddy && ${TLS_METHOD:-auto} != auto ]]; then
        python3 - "$DEPLOY/docker-compose.yml" "$DEPLOY" <<'PY'
import json,sys
p=sys.argv[1];s=json.load(open(p));s['services']['caddy']['volumes'].append(sys.argv[2]+'/certs:/var/lib/remnacust/tls:ro')
json.dump(s,open(p,'w'),indent=2)
PY
    fi
    load_state; START_APPS=("${APPS[@]}" "${EXTRAS[@]}")
    if [[ $COMPONENT == panel ]] && $SUBSCRIPTION_PAGE; then START_APPS=(remnawave "${EXTRAS[@]}"); fi
}

managed_subscription_options() {
    local urls=''
    if [[ -n $STATE && -f $STATE ]]; then
        urls=$(python3 -c 'import json,sys;s=json.load(open(sys.argv[1]));print(",".join(s.get("subscriptionUrls",[])) if s.get("subscriptionPage") else "")' "$STATE")
    elif $SUBSCRIPTION_PAGE; then urls=$SUBSCRIPTION_URLS; fi
    [[ -z $urls ]] || printf '%s' "$urls"
}
initialize_subscription_page() {
    local urls script id token_uuid
    urls=$(managed_subscription_options); [[ -n $urls ]] || return 0
    [[ ! -L $DEPLOY/subscription.env ]] || die 'subscription.env не должен быть символической ссылкой'
    if [[ ! -s $DEPLOY/subscription.env ]]; then
        script="${HELPER%/*}/subscription.cjs"
        [[ -f $script ]] || die 'Не найден помощник настройки сайта подписки'
        id=$(compose ps --quiet "$(get mainService)"); token_uuid=$(get subscriptionTokenUuid)
        # stdout contains the credential: keep it out of the operation log.
        docker exec -i --env "REMNACUST_SUBSCRIPTION_TOKEN_UUID=$token_uuid" "$id" node - < "$script" > "$WORK/subscription-token.txt"
        chmod 600 "$WORK/subscription-token.txt"
        helper subscription-env --source "$WORK/subscription-token.txt" --target "$DEPLOY/subscription.env"
        rm -f -- "$WORK/subscription-token.txt"
    fi
    chmod 600 "$DEPLOY/subscription.env"
    compose up -d --no-build --pull never remnawave-subscription-page
    local -a START_APPS=(remnawave-subscription-page)
    wait_ready
}
tls_helper() {
    local script="${HELPER%/*}/tls.py"
    [[ -f $script ]] || die 'В выбранном выпуске нет настройки TLS. Используйте latest.'
    python3 "$script" "$@"
}
node_site_wizard() {
    [[ -n $NODE_DOMAIN ]] || return 0
    local choice
    if [[ -n $STATE && -f $STATE ]]; then
        [[ -n $NODE_SITE_PORT ]] || NODE_SITE_PORT=$(python3 -c 'import json,sys;print(json.load(open(sys.argv[1])).get("nodeSitePort",443))' "$STATE") || return $?
        [[ -n $NODE_INBOUND_PORT ]] || NODE_INBOUND_PORT=$(python3 -c 'import json,sys;print(json.load(open(sys.argv[1])).get("nodeInboundPort",8443))' "$STATE") || return $?
    fi
    if [[ -z $NODE_SITE_MODE && -t 0 && ( $ACTION == install-node || $ACTION == migrate-remnawave-node ) ]] && ! $YES; then
        printf '\n  Сайт ноды\n  1  Отдельный HTTPS-сайт\n  2  Selfsteal через Xray\n'
        choice=$(ask 'Режим сайта' 1) || return $?
        case "$choice" in 1) NODE_SITE_MODE=standalone;; 2) NODE_SITE_MODE=selfsteal;; *) die 'Выберите 1 или 2';; esac
    fi
    NODE_SITE_MODE=${NODE_SITE_MODE:-selfsteal}
    [[ $NODE_SITE_MODE == selfsteal || $NODE_SITE_MODE == standalone ]] || die 'Режим сайта: selfsteal или standalone'
    if [[ $NODE_SITE_MODE == standalone ]]; then
        helper validate --port "${PORT:-2222}" >/dev/null || return $?
        if [[ -t 0 ]] && ! $YES; then
            while true; do
                NODE_SITE_PORT=$(ask 'Порт HTTPS-сайта' "${NODE_SITE_PORT:-443}") || return $?
                NODE_INBOUND_PORT=$(ask 'Порт входа Xray в профиле панели' "${NODE_INBOUND_PORT:-8443}") || return $?
                if helper validate --port "$NODE_SITE_PORT" >/dev/null && helper validate --port "$NODE_INBOUND_PORT" >/dev/null &&
                   [[ $((10#$NODE_SITE_PORT)) != $((10#${PORT:-2222})) && $((10#$NODE_INBOUND_PORT)) != $((10#${PORT:-2222})) && $((10#$NODE_SITE_PORT)) != $((10#$NODE_INBOUND_PORT)) ]]; then break; fi
                printf '  Порты API, сайта и входа Xray должны быть разными числами от 1 до 65535.\n' >&2
            done
        fi
        NODE_SITE_PORT=${NODE_SITE_PORT:-443}; NODE_INBOUND_PORT=${NODE_INBOUND_PORT:-8443}
        helper validate --port "$NODE_SITE_PORT" >/dev/null || return $?
        helper validate --port "$NODE_INBOUND_PORT" >/dev/null || return $?
        NODE_SITE_PORT=$((10#$NODE_SITE_PORT)); NODE_INBOUND_PORT=$((10#$NODE_INBOUND_PORT))
        [[ $NODE_SITE_PORT != "$((10#${PORT:-2222}))" && $NODE_INBOUND_PORT != "$((10#${PORT:-2222}))" && $NODE_SITE_PORT != "$NODE_INBOUND_PORT" ]] || die 'Порты API, сайта и входа Xray должны отличаться'
    fi
}
certificate_wizard() {
    local choice domain suggested
    if [[ $COMPONENT == panel ]]; then
        [[ -n $DOMAIN ]] || DOMAIN=$(ask_confirmed_domain 'Домен панели') || return $?
        if [[ -t 0 ]] && ! $YES && ! $PROXY_SET; then
            printf '\n  HTTPS панели\n  1  Caddy в Docker (новая установка)\n  2  Свой существующий Nginx/Caddy\n'
            choice=$(ask 'Reverse proxy' 1)
            case "$choice" in 1) PROXY=caddy;;2) PROXY=existing;;*) die 'Выберите 1 или 2';;esac
        fi
        if [[ $PROXY == existing ]]; then
            [[ -z $TLS_METHOD$CERT_FILE$KEY_FILE$DNS_CREDENTIALS$EMAIL ]] || die 'При --proxy existing сертификат настраивается в вашем proxy; параметры TLS здесь не нужны'
            info 'Ваш proxy и сертификаты сохраняются. Backend будет доступен на 127.0.0.1.'
            return 0
        fi
        domain=$DOMAIN; suggested=auto
    else
        if [[ -t 0 ]] && ! $YES; then
            [[ -n $PORT ]] || PORT=$(ask 'Порт API ноды' 2222)
            [[ -n $PANEL_IP ]] || PANEL_IP=$(ask 'IP/CIDR главного сервера: все входящие порты кроме SSH только от него (Enter — свой firewall)')
            if [[ -n $PANEL_IP && -z $NODE_PUBLIC_TCP_PORTS ]]; then
                NODE_PUBLIC_TCP_PORTS=$(ask 'TCP-порты прямого доступа клиентов (пример 443,8443; Enter — через главный сервер)') || return $?
            fi
        fi
        if [[ -t 0 && -z $NODE_DOMAIN ]] && ! $YES; then
            choice=$(ask_yes_no 'Настроить TLS/XHTTP на ноде?')
            case "$choice" in
                yes) NODE_DOMAIN=$(ask_confirmed_domain 'Домен ноды') || return $?; NODE_DOMAIN_CONFIRMED=$NODE_DOMAIN;;
                no) ;;
            esac
        fi
        if [[ -n $NODE_PUBLIC_TCP_PORTS ]]; then
            [[ -n $PANEL_IP ]] || die '--node-public-tcp-ports требует --panel-ip'
            if [[ $NODE_PUBLIC_TCP_PORTS != none ]]; then
                [[ $NODE_PUBLIC_TCP_PORTS =~ ^[0-9]{1,5}(,[0-9]{1,5}){0,31}$ ]] || die 'Укажите TCP-порты через запятую или none'
                local -a requested_ports
                local client_port
                IFS=, read -r -a requested_ports <<< "$NODE_PUBLIC_TCP_PORTS"
                for client_port in "${requested_ports[@]}"; do
                    helper validate --port "$client_port" >/dev/null || return $?
                done
            fi
        fi
        if [[ -z $NODE_DOMAIN ]]; then
            [[ -z $TLS_METHOD$CERT_FILE$KEY_FILE$DNS_CREDENTIALS$EMAIL$NODE_SITE_PORT$NODE_INBOUND_PORT && $NODE_SITE_MODE != standalone ]] || die 'Для TLS и сайта ноды укажите --node-domain'
            return 0
        fi
        domain=$NODE_DOMAIN; suggested=http
        node_site_wizard || return $?
    fi
    if [[ -z $TLS_METHOD ]]; then
        if [[ -t 0 ]] && ! $YES; then
            printf '\n  Сертификат для %s\n  1  Автоматически · %s\n  2  Cloudflare DNS · API token\n  3  Gcore DNS · API token\n  4  Уже есть сертификат и приватный ключ\n' "$domain" "$suggested"
            case "$(ask 'Способ получения сертификата' 1)" in
                1) TLS_METHOD=$suggested;;2) TLS_METHOD=cloudflare;;3) TLS_METHOD=gcore;;4) TLS_METHOD=existing;;*) die 'Выберите 1–4';;
            esac
        else TLS_METHOD=$suggested; fi
    fi
    [[ $COMPONENT != node || $TLS_METHOD != auto ]] || die 'auto используется только Caddy панели; для ноды выберите http, DNS или existing'
    if [[ $COMPONENT == panel && $TLS_METHOD == http ]]; then TLS_METHOD=auto; fi
    if [[ $TLS_METHOD == existing ]]; then
        [[ -n $CERT_FILE ]] || CERT_FILE=$(ask 'Путь к fullchain.pem' "/etc/letsencrypt/live/$domain/fullchain.pem")
        [[ -n $KEY_FILE ]] || KEY_FILE=$(ask 'Путь к privkey.pem' "/etc/letsencrypt/live/$domain/privkey.pem")
        [[ -z $EMAIL$DNS_CREDENTIALS ]] || die 'Для готового сертификата email и DNS credentials не нужны'
    else
        [[ -z $CERT_FILE$KEY_FILE ]] || die 'Пути к сертификату доступны при --tls-method existing'
        if [[ -z $EMAIL ]]; then
            while true; do
                EMAIL=$(ask_required "Email для Let's Encrypt") || return $?
                [[ $EMAIL =~ ^[A-Za-z0-9_.+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}$ ]] && break
                printf '  ! некорректный email, повторите ввод\n' >&2
            done
        else
            [[ $EMAIL =~ ^[A-Za-z0-9_.+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}$ ]] || die 'Некорректный email'
        fi
        if [[ $TLS_METHOD == cloudflare || $TLS_METHOD == gcore ]]; then
            if [[ -z $DNS_CREDENTIALS ]]; then
                [[ -t 0 ]] || die 'Укажите --dns-credentials (INI, права 600)'
                local secret
                while true; do
                    IFS= read -r -s -p "API token $TLS_METHOD (ввод скрыт): " secret || return 1
                    printf '\n'
                    secret=$(trim_answer "$secret")
                    [[ $secret =~ ^[A-Za-z0-9_.=-]+$ ]] && break
                    printf '  ! введите API token без пробелов\n' >&2
                done
                DNS_CREDENTIALS="$WORK/dns.ini"
                if [[ $TLS_METHOD == cloudflare ]]; then printf 'dns_cloudflare_api_token = %s\n' "$secret" > "$DNS_CREDENTIALS"
                else printf 'dns_gcore_apitoken = %s\n' "$secret" > "$DNS_CREDENTIALS"; fi
                unset secret
            fi
        else
            [[ -z $DNS_CREDENTIALS ]] || die 'DNS credentials нужны только для Cloudflare/Gcore'
            info "A/AAAA $domain должны указывать на сервер; для HTTP-01 нужен доступ к TCP 80."
        fi
    fi
}
certificate_preflight() {
    if [[ $COMPONENT == node && $TLS_METHOD == http && ( $((10#${NODE_SITE_PORT:-443})) == 80 || $((10#${NODE_INBOUND_PORT:-8443})) == 80 ) ]]; then
        die 'HTTP-01 использует TCP 80. Выберите другой порт сайта/входа Xray или DNS-сертификат.'
    fi
    if [[ $COMPONENT == node && ${NODE_SITE_MODE:-selfsteal} == standalone ]]; then
        local current_site=''
        if [[ -n $STATE && -f $STATE ]]; then current_site=$(python3 -c 'import json,sys;s=json.load(open(sys.argv[1]));print(s.get("nodeSitePort",443) if s.get("nodeSiteMode")=="standalone" else "")' "$STATE"); fi
        [[ $current_site == "$NODE_SITE_PORT" ]] || port_free "$NODE_SITE_PORT" || return $?
    fi
    if [[ $COMPONENT == node && -n $PANEL_IP && $TLS_METHOD == http ]]; then
        info 'Для HTTP-01 TCP 80 временно открывается во время выпуска и продления сертификата; затем снова закрывается.'
    fi
    local domain=${NODE_DOMAIN:-$DOMAIN}
    local -a subscription_options=(); local subscriptions
    subscriptions=$(managed_subscription_options)
    [[ -z $subscriptions ]] || subscription_options=(--subscription-urls "$subscriptions")
    [[ $COMPONENT != panel || $PROXY == caddy ]] || return 0
    if [[ $COMPONENT == panel && ( $PORT == 80 || $PORT == 443 ) ]]; then die 'Порты 80/443 нужны Caddy. Выберите другой --port для backend панели (по умолчанию 3000).'; fi
    if [[ $COMPONENT == node && $TLS_METHOD == http && $PORT == 80 ]]; then die 'HTTP-01 и его продление используют порт 80. Выберите другой API-порт ноды или DNS/готовый сертификат.'; fi
    [[ -n $TLS_METHOD ]] || return 0
    if [[ $TLS_METHOD == existing ]]; then
        tls_helper validate --domain "$domain" --certificate "$CERT_FILE" --key "$KEY_FILE" "${subscription_options[@]}"
    elif [[ $TLS_METHOD == cloudflare || $TLS_METHOD == gcore ]]; then
        tls_helper credentials --method "$TLS_METHOD" --source "$DNS_CREDENTIALS" --target "$WORK/dns-validated.ini"
    elif [[ $TLS_METHOD == http ]]; then port_free 80; fi
}
dns_addresses() {
    # Query public DNS rather than /etc/hosts; bound even hostname resolution time.
    timeout 25 python3 - "$1" <<'PY'
import ipaddress,json,re,sys,urllib.request
host=sys.argv[1]
if not re.fullmatch(r'(?=.{1,253}\Z)(?:[A-Za-z0-9](?:[A-Za-z0-9-]{0,61}[A-Za-z0-9])?\.)+[A-Za-z]{2,63}',host):
    raise SystemExit('Некорректный домен; укажите имя без https://, порта и пути')
class NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self,*args,**kwargs):return None
opener=urllib.request.build_opener(urllib.request.ProxyHandler({}),NoRedirect())
addresses=None
for endpoint in ['https://dns.google/resolve','https://cloudflare-dns.com/dns-query']:
    try:
        found=set()
        for kind in [1,28]:
            request=urllib.request.Request(endpoint+'?name='+host+'&type='+str(kind),headers={'Accept':'application/dns-json'})
            with opener.open(request,timeout=5) as response:body=response.read(131073)
            if len(body)>131072:raise ValueError()
            data=json.loads(body)
            if not isinstance(data,dict) or type(data.get('Status')) is not int or data['Status'] not in [0,3] or data.get('TC') is not False:raise ValueError()
            for row in data.get('Answer',[]):
                if row.get('type')==kind:
                    address=ipaddress.ip_address(row['data'])
                    if address.version!=(4 if kind==1 else 6):raise ValueError()
                    found.add(str(address))
        addresses=found;break
    except (OSError,ValueError,KeyError,TypeError,AttributeError):continue
if addresses is None:raise SystemExit('Публичный DNS недоступен или ответ A/AAAA неполный: '+host)
if not addresses:raise SystemExit('У домена нет A/AAAA: '+host)
print('\n'.join(sorted(addresses)))
PY
}
server_addresses() {
    local addresses='' external family endpoint
    if [[ -n $SERVER_IPS ]]; then
        addresses=${SERVER_IPS//,/$'\n'}
    else
        # Public interfaces cover multihomed servers; HTTPS discovery also covers NAT.
        addresses=$(python3 - <<'PY'
import ipaddress,json,subprocess
try:
    rows=json.loads(subprocess.run(['ip','-j','address','show','scope','global'],capture_output=True,text=True,check=True,timeout=5).stdout)
    print('\n'.join(a['local'] for row in rows for a in row.get('addr_info',[]) if ipaddress.ip_address(a['local']).is_global))
except (OSError,ValueError,KeyError,subprocess.SubprocessError):pass
PY
        )
        for family in 4 6; do
            endpoint=https://api.ipify.org
            [[ $family != 6 ]] || endpoint=https://api6.ipify.org
            if external=$(curl "-$family" --fail --silent --show-error --noproxy '*' --connect-timeout 3 --max-time 5 --max-filesize 128 --proto '=https' "$endpoint" 2>/dev/null); then
                addresses+=$'\n'"$external"
            fi
        done
    fi
    python3 - "$addresses" <<'PY'
import ipaddress,sys
try:
    addresses={ipaddress.ip_address(value.strip()) for value in sys.argv[1].splitlines() if value.strip()}
    if not addresses or any(not a.is_global for a in addresses):raise ValueError()
except ValueError:raise SystemExit('Не удалось определить публичные IP сервера. Укажите --server-ip IPv4[,IPv6].')
print('\n'.join(sorted(map(str,addresses))))
PY
}
check_dns() {
    local domain=$1 actual expected address mismatch=false
    if ! actual=$(dns_addresses "$domain"); then
        printf '  DNS %s не подтверждён. Проверьте записи A/AAAA и доступность DNS; повторите действие.\n' "$domain" >&2
        return 1
    fi
    expected=$(server_addresses) || return $?
    while IFS= read -r address; do
        if ! grep -Fxq -- "$address" <<< "$expected"; then mismatch=true; fi
    done <<< "$actual"
    if $mismatch; then
        info "DNS $domain: ${actual//$'\n'/, }"
        info "IP сервера: ${expected//$'\n'/, }"
        printf '  A/AAAA %s ведут на другой IP. Исправьте записи, включая IPv6, и дождитесь обновления DNS.\n  Для сервера за NAT укажите --server-ip IPv4[,IPv6].\n' "$domain" >&2
        return 1
    fi
    info "✓ A/AAAA $domain указывают на сервер"
}
dns_preflight() {
    # DNS-01 and an external proxy may legitimately use a different frontend IP.
    [[ $TLS_METHOD == auto || $TLS_METHOD == http ]] || return 0
    [[ $COMPONENT != panel || $PROXY == caddy ]] || return 0
    check_dns "${NODE_DOMAIN:-$DOMAIN}" || die 'DNS не соответствует серверу. Контейнеры установки не созданы; исправьте домен и повторите действие.'
    if [[ $COMPONENT == panel ]] && $SUBSCRIPTION_PAGE; then
        local host; local -a hosts=()
        local validated_hosts
        validated_hosts=$(helper subscription-domains --domain "$DOMAIN" --subscription-urls "$SUBSCRIPTION_URLS") || return 1
        mapfile -t hosts <<< "$validated_hosts"
        for host in "${hosts[@]}"; do check_dns "$host" || die 'DNS сайта подписки не соответствует серверу. Исправьте записи и повторите установку.'; done
    fi
}
valid_panel_response() {
    python3 - "$1" <<'PY'
import json,sys
try:
    data=json.load(open(sys.argv[1]));response=data.get('response') if isinstance(data,dict) else None
    if not isinstance(response,dict) or any(type(response.get(k)) is not bool for k in ['isLoginAllowed','isRegisterAllowed']):raise ValueError()
except (OSError,ValueError,TypeError):raise SystemExit('Адрес отвечает, но /api/auth/status не вернул ответ панели. Проверьте домен и reverse proxy.')
PY
}
wait_panel_https() {
    local deadline=$((SECONDS+HTTPS_TIMEOUT)) remaining limit
    while ((SECONDS<deadline)); do
        remaining=$((deadline-SECONDS)); limit=8
        ((remaining>=limit)) || limit=$remaining
        if curl --fail --silent --show-error --noproxy '*' --connect-timeout 3 --max-time "$limit" --max-filesize 1048576 --proto '=https' \
            "https://$DOMAIN/api/auth/status" -o "$WORK/https-status.json" 2> "$WORK/https-error.txt"; then
            if valid_panel_response "$WORK/https-status.json" 2> "$WORK/https-error.txt"; then return 0; fi
        fi
        ((SECONDS<deadline)) || break
        sleep 2
    done
    cat "$WORK/https-error.txt" >&2
    return 1
}
wait_subscription_https() {
    local urls host code deadline remaining limit
    local -a hosts=()
    urls=$(managed_subscription_options); [[ -n $urls ]] || return 0
    local validated_hosts
    validated_hosts=$(helper subscription-domains --domain "$DOMAIN" --subscription-urls "$urls") || return 1
    mapfile -t hosts <<< "$validated_hosts"
    for host in "${hosts[@]}"; do
        deadline=$((SECONDS+HTTPS_TIMEOUT))
        while ((SECONDS<deadline)); do
            remaining=$((deadline-SECONDS)); limit=8; ((remaining>=limit)) || limit=$remaining
            code=$(curl --silent --show-error --noproxy '*' --connect-timeout 3 --max-time "$limit" --max-filesize 1048576 --proto '=https' \
                "https://$host/" -o /dev/null -w '%{http_code}' 2> "$WORK/subscription-https-error.txt") || code=''
            # The page needs a user's short UUID; the bare domain normally returns 404.
            [[ $code != 200 && $code != 404 ]] || break
            sleep 2
        done
        if [[ $code != 200 && $code != 404 ]]; then
            printf '  HTTPS сайта %s не подтверждён; проверьте DNS и Caddy.\n' "$host" >&2
            return 1
        fi
    done
}
https_diagnostics() {
    printf '  HTTPS %s не подтверждён. Проверьте A/AAAA, доступ к TCP 80/443 и firewall сервера/провайдера.\n' "$DOMAIN" >&2
    if [[ -f $WORK/https-error.txt ]]; then head -c 600 "$WORK/https-error.txt" >&2; printf '\n' >&2; fi
    if [[ " ${EXTRAS[*]} " == *' caddy '* ]]; then compose logs --tail 30 --no-color caddy >> "$LOG" 2>&1 || true; fi
    printf '  Запущенная панель и данные сохранены. После исправления: sudo bash installer.sh check-panel\n  Журнал, включая Caddy: %s\n' "$LOG" >&2
}
obtain_certificate() {
    local domain=${NODE_DOMAIN:-$DOMAIN} lineage
    local -a domains=(--domain "$domain") hosts=(); local subscriptions host
    subscriptions=$(managed_subscription_options)
    if [[ -n $subscriptions ]]; then
        local validated_hosts
        validated_hosts=$(helper subscription-domains --domain "$domain" --subscription-urls "$subscriptions") || return 1
        mapfile -t hosts <<< "$validated_hosts"
        for host in "${hosts[@]}"; do domains+=(--domain "$host"); done
    fi
    [[ $COMPONENT != panel || $PROXY == caddy ]] || return 0
    [[ -n $TLS_METHOD && $TLS_METHOD != auto && $TLS_METHOD != existing ]] || return 0
        ACME_ROOT="$ROOT/acme/${PROJECT:-remnacust-$COMPONENT}"
        install -d -m 0700 "$ACME_ROOT"
        CERTBOT="$ROOT/tools/certbot/bin/certbot"
        if [[ ! -x $CERTBOT ]] || ! "$CERTBOT" plugins --authenticators --config-dir "$ACME_ROOT/config" --work-dir "$ACME_ROOT/work" --logs-dir "$ACME_ROOT/logs" 2>/dev/null | grep -q dns-gcore; then
            package_step 'Пакеты для ACME' update -o APT::Update::Error-Mode=any || return $?
            package_step 'Python venv и OpenSSL' install python3-venv openssl || return $?
            [[ -x $ROOT/tools/certbot/bin/python ]] || step 'Среда Certbot' python3 -m venv "$ROOT/tools/certbot"
            step 'Certbot и DNS-плагины' "$ROOT/tools/certbot/bin/pip" install --disable-pip-version-check --only-binary=:all: certbot==5.8.0 certbot-dns-cloudflare==5.8.0 certbot-dns-gcore==0.1.8
        fi
        local -a auth=(--standalone)
        if [[ $TLS_METHOD == cloudflare || $TLS_METHOD == gcore ]]; then
            tls_helper credentials --method "$TLS_METHOD" --source "$DNS_CREDENTIALS" --target "$ACME_ROOT/dns.ini"
            auth=(--authenticator "dns-$TLS_METHOD" "--dns-$TLS_METHOD-credentials" "$ACME_ROOT/dns.ini" "--dns-$TLS_METHOD-propagation-seconds" 90)
        else port_free 80; fi
        local acme_open=false cert_status=0
        if [[ $COMPONENT == node && $TLS_METHOD == http && -n $PANEL_IP ]] && command -v nft >/dev/null; then
            python3 -I "$HELPER_ROOT/node_firewall.py" acme-open
            acme_open=true
        fi
        step 'Сертификат Let’s Encrypt' acme_certbot "$CERTBOT" certonly --config-dir "$ACME_ROOT/config" --work-dir "$ACME_ROOT/work" --logs-dir "$ACME_ROOT/logs"             --non-interactive --agree-tos --email "$EMAIL" --cert-name "$domain" "${domains[@]}" "${auth[@]}" || cert_status=$?
        if $acme_open; then python3 -I "$HELPER_ROOT/node_firewall.py" acme-close || cert_status=1; fi
        if ((cert_status != 0)); then
            info "Подробности ACME: $ACME_ROOT/logs/letsencrypt.log"
            return "$cert_status"
        fi
        lineage="$ACME_ROOT/config/live/$domain"
        CERT_FILE="$lineage/fullchain.pem"; KEY_FILE="$lineage/privkey.pem"
}
acme_certbot() {
    if [[ $TLS_METHOD == http && ( $COMPONENT != node || -n $PANEL_IP ) ]]; then
        python3 -I "$HELPER_ROOT/ufw_guard.py" --root "$ROOT" -- "$@"
    else "$@"; fi
}
configure_certificate() {
    local domain=${NODE_DOMAIN:-$DOMAIN} hook service renew_cli
    local -a subscription_options=(); local subscriptions
    subscriptions=$(managed_subscription_options)
    [[ -z $subscriptions ]] || subscription_options=(--subscription-urls "$subscriptions")
    [[ $COMPONENT != panel || $PROXY == caddy ]] || return 0
    [[ -n $TLS_METHOD && $TLS_METHOD != auto ]] || return 0
    tls_helper copy --domain "$domain" --certificate "$CERT_FILE" --key "$KEY_FILE" --directory "$DEPLOY" "${subscription_options[@]}"
    tls_helper record --state "$STATE" --method "$TLS_METHOD" --certificate "$CERT_FILE" --key "$KEY_FILE"
    helper_file_copy "$STATE" "$ROOT/registry/$COMPONENT.json"
    if [[ $COMPONENT == node ]]; then
        helper node-proxy --directory "$DEPLOY" --domain "$domain" --node-site-mode "${NODE_SITE_MODE:-selfsteal}" --node-site-port "${NODE_SITE_PORT:-443}"
        step 'Проверка Nginx' compose run --rm --no-deps --entrypoint nginx node-nginx -t
    else step 'Проверка Caddy' compose run --rm --no-deps --entrypoint caddy caddy validate --config /etc/caddy/Caddyfile --adapter caddyfile; fi
    schedule_certificate_renewal
}
schedule_certificate_renewal() {
    local domain=${NODE_DOMAIN:-$DOMAIN} hook service renew_cli
    [[ $TLS_METHOD != auto ]] || return 0
    ACME_ROOT=${ACME_ROOT:-$ROOT/acme/$PROJECT}
    CERTBOT=${CERTBOT:-$ROOT/tools/certbot/bin/certbot}
    install -d -m 0700 "$ACME_ROOT"
    if [[ $TLS_METHOD != existing ]]; then
        hook="$ACME_ROOT/deploy-hook.sh"; renew_cli="$ACME_ROOT/renew.sh"
        printf '#!/usr/bin/env bash\nset -eu\nexport REMNACUST_ROOT=%q\nexec /usr/local/bin/remnacust renew-%s-certificate --yes\n' "$ROOT" "$COMPONENT" > "$hook"
        local -a renewal_hooks=()
        if [[ $COMPONENT == node && $TLS_METHOD == http && -n $PANEL_IP ]]; then
            printf '#!/usr/bin/env bash\nset -eu\nexec /usr/bin/python3 -I /etc/remnacust-node-firewall/guard.py acme-open\n' > "$ACME_ROOT/acme-open.sh"
            printf '#!/usr/bin/env bash\nset -eu\nexec /usr/bin/python3 -I /etc/remnacust-node-firewall/guard.py acme-close\n' > "$ACME_ROOT/acme-close.sh"
            chmod 0700 "$ACME_ROOT/acme-open.sh" "$ACME_ROOT/acme-close.sh"
            renewal_hooks=(--pre-hook "$ACME_ROOT/acme-open.sh" --post-hook "$ACME_ROOT/acme-close.sh")
        fi
        local -a renewal_command=("$CERTBOT")
        if [[ $COMPONENT != node || -n $PANEL_IP ]]; then
            install -m 0700 "${HELPER%/*}/ufw_guard.py" "$ACME_ROOT/ufw_guard.py"
            renewal_command=(/usr/bin/python3 -I "$ACME_ROOT/ufw_guard.py" --root "$ROOT" -- "$CERTBOT")
        fi
        { printf '#!/usr/bin/env bash\nset -eu\nexec '; printf '%q ' "${renewal_command[@]}"; printf 'renew --quiet --config-dir %q --work-dir %q --logs-dir %q --deploy-hook %q' "$ACME_ROOT/config" "$ACME_ROOT/work" "$ACME_ROOT/logs" "$hook"; if ((${#renewal_hooks[@]})); then printf ' %q' "${renewal_hooks[@]}"; fi; printf '\n'; } > "$renew_cli"
        chmod 0700 "$hook" "$renew_cli"
        service="remnacust-acme-$PROJECT"
        tls_helper timer --service "$service" --script "$renew_cli"
        systemctl daemon-reload
        systemctl enable --now "$service.timer"
    else info "Готовый сертификат подключён. После продления выполните remnacust renew-$COMPONENT-certificate."; fi
}
panel_continuity_preflight() {
    [[ $ACTION == upgrade-panel && $COMPONENT == panel ]] || return 0
    if $ALLOW_DISRUPTION; then
        info 'ВНИМАНИЕ: --allow-disruption: работа нод во время обновления панели не гарантируется.'
        return 0
    fi
    local id count
    # Discovery captured the current container before any Compose changes.
    if ! id=$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))[0]["Id"])' "$WORK/container.before.json" 2>/dev/null) ||
       [[ ! $id =~ ^[a-f0-9]{12,64}$ ]]; then
        info 'ВНИМАНИЕ: проверить автономность нод не удалось. Обновление продолжается; у зависимых от панели нод возможен перерыв связи.'
        return 0
    fi
    # Inspect the entry without executing it: an old CLI may open an interactive menu.
    if ! timeout --kill-after=5s 10s docker exec "$id" node -e '
try {
    const fs = require("node:fs"), file = "/opt/app/dist/cli.js";
    const stat = fs.statSync(file);
    if (!stat.isFile() || stat.size > 16 * 1024 * 1024 ||
        !fs.readFileSync(file, "utf8").includes("check-node-continuity")) process.exit(1);
} catch { process.exit(1); }
' >/dev/null 2>&1; then
        # Use the already verified candidate image to check older panels without
        # executing their interactive CLI or stopping their applications.
        if ! count=$(python3 -I "$HELPER_ROOT/panel_continuity.py" --inspect "$WORK/container.before.json" --image "$IMAGE" 2>/dev/null) ||
           [[ ! $count =~ ^[0-9]{1,5}$ ]]; then
            info 'ВНИМАНИЕ: автономность нод не подтверждена. Обновление продолжается; у зависимых от панели нод возможен перерыв связи.'
            return 0
        fi
        info "Непрерывность работы нод подтверждена: $count."
        return 0
    fi
    # Bound both runtime and output inside the container. Only a validated count
    # crosses into installer output; CLI diagnostics may contain private details.
    if ! count=$(timeout --kill-after=5s 130s docker exec "$id" node -e '
try {
    const result = require("node:child_process").spawnSync(process.execPath,
        ["/opt/app/dist/cli.js", "check-node-continuity"],
        { timeout: 120000, maxBuffer: 16384, killSignal: "SIGKILL", stdio: ["ignore", "pipe", "ignore"] });
    if (result.error || result.signal || result.status !== 0) process.exit(1);
    const value = JSON.parse(result.stdout.toString("utf8"));
    if (value?.ready !== true || !Number.isSafeInteger(value.nodeCount) || value.nodeCount < 0) process.exit(1);
    process.stdout.write(String(value.nodeCount));
} catch { process.exit(1); }
' 2>/dev/null) || [[ ! $count =~ ^[0-9]{1,16}$ ]]; then
        info 'ВНИМАНИЕ: автономность нод не подтверждена. Обновление продолжается; у зависимых от панели нод возможен перерыв связи.'
        return 0
    fi
    info "Непрерывность работы нод подтверждена: $count."
}
node_firewall_cleanup() {
    local record=${1:-$STATE}
    local -a cleanup_options=(--owner-root "$ROOT")
    if [[ -n $record && -f $record ]]; then
        local previous_api previous_https
        previous_api=$(python3 -c 'import json,sys;print(json.load(open(sys.argv[1])).get("apiPort",0))' "$record") || return $?
        previous_https=$(python3 -c 'import json,sys;s=json.load(open(sys.argv[1]));print(s.get("nodeSitePort",443) if s.get("nodeSiteMode")=="standalone" else 0)' "$record") || return $?
        cleanup_options+=(--api-port "$previous_api" --https-port "$previous_https")
    fi
    python3 -I "$HELPER_ROOT/node_firewall.py" uninstall --owner-root "$ROOT" || return $?
    if ((${#cleanup_options[@]} > 2)); then
        python3 -I "$HELPER_ROOT/node_firewall.py" uninstall "${cleanup_options[@]}" || return $?
    fi
}
node_acl_without_panel() {
    [[ -z $PANEL_IP ]] || return 0
    node_firewall_cleanup
}
node_acl() {
    local https_port=0
    if [[ $PANEL_IP == managed ]]; then PANEL_IP=$(python3 -c 'import json;print(json.load(open("/etc/remnacust-node-firewall/state.json"))["panel"])') || return $?; fi
    if [[ -z $PANEL_IP ]]; then
        [[ -z $NODE_PUBLIC_TCP_PORTS ]] || die '--node-public-tcp-ports требует --panel-ip'
        node_acl_without_panel || return $?
        info "IP панели не задан: правила доступа не добавляются. Доступ к TCP $PORT настройте в своём firewall."
        return 0
    fi
    if [[ -n $STATE && -f $STATE ]]; then
        https_port=$(python3 -c 'import json,sys;s=json.load(open(sys.argv[1]));print(s.get("nodeSitePort",443) if s.get("nodeSiteMode")=="standalone" else 0)' "$STATE") || return $?
    fi
    local api_port inbound_port
    api_port=$(get apiPort) || return $?
    inbound_port=$(python3 -c 'import json,sys;s=json.load(open(sys.argv[1]));print(s.get("nodeInboundPort",8443) if s.get("nodeSiteMode")=="standalone" else "")' "$STATE") || return $?
    local -a control_options=(--api-port "$api_port")
    [[ -z $inbound_port ]] || control_options+=(--inbound-port "$inbound_port")
    if [[ -n $NODE_PUBLIC_TCP_PORTS ]]; then
        control_options+=(--public-tcp-ports "$NODE_PUBLIC_TCP_PORTS")
        python3 -I "$HELPER_ROOT/node_firewall.py" render --panel "$PANEL_IP" "${control_options[@]}" >/dev/null || return $?
    fi
    if [[ $https_port != 0 || ( -n $NODE_SITE_MODE && ( -f /etc/ufw/applications.d/remnacust-node-site || -f /etc/remnacust-node-firewall/state.json ) ) ]]; then
        python3 -I "$HELPER_ROOT/node_firewall.py" site --https-port "$https_port" || return $?
    fi
    command -v nft >/dev/null || package_step 'Сетевая защита ноды' install --no-install-recommends nftables || return $?
    local public_ports
    public_ports=$(python3 -I "$HELPER_ROOT/node_firewall.py" apply --panel "$PANEL_IP" --https-port "$https_port" --owner-root "$ROOT" "${control_options[@]}") || return $?
    if [[ -n $public_ports ]]; then
        info "TCP-порты клиентов доступны напрямую: $public_ports. Управление только от $PANEL_IP; SSH сохранён."
    elif [[ $https_port == 0 ]]; then
        info "Все входящие порты и ping разрешены только от $PANEL_IP; SSH сохранён. Клиенты VPN должны идти через главный сервер."
    else
        info "HTTPS сайта TCP $https_port доступен посетителям; остальные порты и ping только от $PANEL_IP. SSH сохранён."
    fi
    info 'Отмена ограничения: python3 /etc/remnacust-node-firewall/guard.py remove'
}
deploy() {
    [[ $PANEL_IPV6_MODE_SET == false || $COMPONENT == panel ]] || die '--panel-ipv6 доступен только для панели'
    [[ $ACTION == install-panel || $ACTION == install-node || $ACTION == upgrade-node || $ACTION == migrate-remnawave-node || $PANEL_NET_ADMIN_SET == false ]] || die '--net-admin/--no-net-admin доступны для новой панели, установки, переноса или обновления ноды'
    [[ $ACTION == install-* || -z $PORT ]] || die '--port задаёт порт новой установки. Обновление и миграция сохраняют фактический порт существующего контейнера.'
    if [[ $ACTION == install-* ]]; then
        info "$ACTION · новая установка $COMPONENT"
    else info "$ACTION · настройки и данные будут сохранены"; fi
    choose_version
    confirm "Выполнить $ACTION ($VERSION)"
    prepare_host; lock_operation
    if [[ $ACTION == install-* ]]; then
        assert_fresh_target; select_fresh_target; certificate_wizard
    fi
    trap recover ERR
    release_source
    if [[ $ACTION == install-* ]]; then
        if [[ $COMPONENT == panel ]]; then panel_net_admin_wizard; else node_net_admin_wizard; fi
        if [[ $COMPONENT == panel ]]; then subscription_wizard; fi
        if [[ $COMPONENT == panel ]]; then PORT=${PORT:-3000}; else PORT=${PORT:-2222}; fi
        local -a installation_validation=(--domain "$DOMAIN" --node-domain "$NODE_DOMAIN" --port "$PORT" --project "${PROJECT:-remnacust-$COMPONENT}")
        [[ -z $PANEL_IP ]] || installation_validation+=(--key "$PANEL_IP")
        helper validate "${installation_validation[@]}"
        port_free "$PORT"
        if [[ $COMPONENT == node && -n $NODE_DOMAIN && $NODE_SITE_MODE == selfsteal ]]; then
            ((10#$PORT != 9443)) || die 'Порт 9443 зарезервирован для локального HTTPS Selfsteal. Выберите другой порт API ноды.'
            port_free 9443
        fi
        if [[ $COMPONENT == panel ]] && $SUBSCRIPTION_PAGE; then
            SUBSCRIPTION_PORT=$(choose_subscription_port "$SUBSCRIPTION_PORT" "$PORT") || return $?
        fi
        if [[ $COMPONENT == panel && $PROXY == caddy ]]; then port_free 80; port_free 443; fi
        certificate_preflight
        dns_preflight
        if [[ $COMPONENT == panel ]]; then backup_password_wizard; fi
    fi
    step "Подготовка образа $COMPONENT" prepare_image
    if [[ $ACTION == install-panel ]] && $SUBSCRIPTION_PAGE; then
        select_subscription_image
        step 'Готовый образ сайта подписки' prepare_subscription_image
    fi
    if [[ $ACTION == install-* ]]; then
        if [[ $COMPONENT == node && -z $PANEL_IP ]]; then node_acl_without_panel || return $?; fi
        obtain_certificate
        fresh_files
        helper record --state "$STATE" --version "${COMPONENT_VERSION:-${TAG#v}}" --image "$IMAGE" --running "${START_APPS[@]}"
        archive_retired_registry
        helper_file_copy "$STATE" "$ROOT/registry/$COMPONENT.json"
        # Keep recovery commands available if first boot or certificate issuance fails.
        install_cli
        configure_panel_updates "$DEPLOY/docker-compose.yml"
        if [[ $COMPONENT == panel ]]; then step 'Защита резервных копий' initialize_panel_backups; fi
        configure_certificate
        if [[ $COMPONENT == node ]]; then node_acl; fi
        step 'Запуск установки' compose up -d --no-build
        # Compose may create its bridge only on first start. Refresh the owned
        # guard before readiness checks so container-originated traffic works.
        if [[ $COMPONENT == node && -n $PANEL_IP ]]; then node_acl; fi
    else
        if [[ $ACTION == upgrade-* && -z $DIRECTORY$CONTAINER$COMPOSE_FILE && -f $ROOT/registry/$COMPONENT.json ]]; then
            STATE="$ROOT/registry/$COMPONENT.json"; load_state
            CONTAINER=$(compose ps --all --quiet "$(get mainService)")
        fi
        if [[ -z $CONTAINER$DIRECTORY$COMPOSE_FILE ]]; then
            local -a detected=(); mapfile -t detected < <(component_containers "$COMPONENT")
            ((${#detected[@]} != 1)) || CONTAINER=${detected[0]}
        fi
        find_existing
        helper check-upgrade --source "$WORK/compose.before.json" --state "$STATE" --inspect "$WORK/project-containers.json" --version "${COMPONENT_VERSION:-${TAG#v}}" --key "$TAG" || return $?
        node_migration_wizard
        if [[ $COMPONENT == node ]]; then node_net_admin_wizard "$WORK/compose.after.json"; fi
        docker compose --project-name "$PROJECT" --project-directory "$DEPLOY" -f "$WORK/compose.after.json" \
            --profile '*' config --format json > "$WORK/compose.environment.json"
        helper check-runtime-environment --source "$WORK/compose.environment.json" --inspect "$WORK/project-containers.json" --state "$STATE"
        if [[ $COMPONENT == panel ]]; then
            database_environment; check_writers
            step 'Проверка истории миграций и исходных ключей' database_run preflight
        fi
        report_update_progress preparation 'Проверка текущей установки' done
        report_update_progress backup 'Резервная копия текущей установки' running
        backup_current
        START_APPS=("${RUNNING_APPS[@]}")
        report_update_progress backup 'Резервная копия текущей установки' done
        configure_panel_updates "$WORK/compose.after.json"
        if [[ $COMPONENT == node ]]; then
            helper plan-node-state --source "$WORK/compose.after.json" --inspect "$WORK/container.before.json" --directory "$DEPLOY" --target "$WORK/node-state-plan.json"
        fi
        # Validate the merged candidate while the original applications run.
        docker compose --project-name "$PROJECT" --project-directory "$DEPLOY" -f "$WORK/compose.after.json" \
            --profile '*' config --no-interpolate --no-env-resolution --format json > "$WORK/compose.validated.json"
        report_update_progress applying 'Обновление приложений' running
        panel_continuity_preflight
        CHANGED=true
        helper commit-compose --source "$WORK/compose.after.json" --state "$STATE" --directory "$BACKUP" \
            --version "${COMPONENT_VERSION:-${TAG#v}}" --key "$TAG"
        load_state
        compose --profile '*' config --no-interpolate --no-env-resolution --format json > "$WORK/compose.committed.json"
        python3 - "$WORK/compose.validated.json" "$WORK/compose.committed.json" <<'PY'
import json,sys
before,after=[json.load(open(path)) for path in sys.argv[1:]]
before.pop('x-remnacust-release',None);after.pop('x-remnacust-release',None)
if before!=after:raise SystemExit('Основной Compose отличается от проверенной конфигурации; обновление остановлено')
PY
        compose stop "${APPS[@]}"
        if [[ $COMPONENT == node ]]; then
            step 'Сохранение настроек и лимитов ноды' helper snapshot-node-state --source "$WORK/node-state-plan.json"
            helper preserve-node-state-rollback --source "$WORK/node-state-plan.json" --directory "$BACKUP"
            step 'Проверка совместимости обновления ноды' verify_node_image_policy
        fi
        if [[ $COMPONENT == panel ]]; then
            # Refresh the dump after all known writers have stopped. Infrastructure stays running.
            step 'Финальная копия PostgreSQL' backup_panel_data
            database_run snapshot > "$BACKUP/fingerprints.json"; backup_hashes
            DB_CHANGED=true
            step 'Совместимость старой базы' docker run --rm --network "$(cat "$WORK/database.network")" --env-file "$WORK/database.env" --entrypoint node "$IMAGE" dist/database-compatibility.js --apply
        fi
        step 'Запуск обновлённых приложений' start_selected_apps
    fi
    step 'Проверка готовности приложений' wait_ready
    if [[ $COMPONENT == node && " ${START_APPS[*]} " == *' node-nginx '* ]] && python3 -c 'import json,sys;s=json.load(open(sys.argv[1]));sys.exit(s.get("nodeSiteMode")!="standalone" and not s.get("nodeSelfstealPort"))' "$STATE"; then
        step 'Проверка HTTPS-сайта' helper node-https --state "$STATE"
    fi
    if [[ $COMPONENT == node ]] && $NODE_NET_ADMIN; then
        local actual_capability
        actual_capability=$(node_effective_net_admin "$(compose ps --all --quiet "$(get mainService)")") || actual_capability=unknown
        if [[ $actual_capability != yes ]]; then
            info 'NET_ADMIN запрошен в Compose, но после запуска не подтверждён. Сетевые функции могут быть ограничены настройками хоста.'
        fi
    fi
    if [[ $ACTION == install-panel ]] && $SUBSCRIPTION_PAGE; then
        step 'Подключение сайта подписки' initialize_subscription_page
        START_APPS+=(remnawave-subscription-page)
    fi
    if [[ $ACTION == install-panel && $PROXY == caddy ]]; then
        if ! step 'Ожидание HTTPS панели (до 3 минут)' wait_panel_https; then https_diagnostics; return 1; fi
        if ! step 'Проверка HTTPS сайта подписки' wait_subscription_https; then https_diagnostics; return 1; fi
    fi
    if [[ $ACTION != install-* ]]; then
        docker inspect "$(compose ps --all --quiet "$(get mainService)")" > "$WORK/container.after.json"
        local -a compare_options=()
        if [[ $COMPONENT == node ]] && $NODE_NET_ADMIN_ADDED; then compare_options=(--key net-admin-added); fi
        helper compare --source "$WORK/container.before.json" --inspect "$WORK/container.after.json" "${compare_options[@]}"
        if [[ $COMPONENT == panel ]]; then step 'Проверка сохранности данных' verify_database; fi
    fi
    helper record --state "$STATE" --version "${COMPONENT_VERSION:-${TAG#v}}" --image "$IMAGE" --running "${START_APPS[@]}"
    helper_file_copy "$STATE" "$ROOT/registry/$COMPONENT.json"
    if [[ $ACTION != install-* ]]; then install_cli; fi
    CHANGED=false; trap - ERR
    node_migration_finish
    if [[ $COMPONENT == panel ]] && python3 -c 'import json,sys;sys.exit(not json.load(open(sys.argv[1])).get("subscriptionMigration"))' "$STATE"; then
        if [[ " ${START_APPS[*]} " == *" $(get mainService) "* ]]; then
            step 'Перенос и проверка страницы подписки' subscription_migration_apply
            helper_file_copy "$STATE" "$ROOT/registry/$COMPONENT.json"
        else
            info 'Панель сохранена остановленной. Перенос страницы подписки отложен: запустите панель и выполните migrate-remnawave-subscription-page.'
        fi
    fi
    step 'Подготовка рабочего каталога' python3 -I "$HELPER_ROOT/deployment_layout.py" --root "$ROOT" --component "$COMPONENT"
    helper_file_copy "$ROOT/registry/$COMPONENT.json" "$STATE"
    load_state
    compose --profile '*' config --no-interpolate --no-env-resolution --format json > "$WORK/compose.layout.json"
    helper layout --state "$STATE" --source "$WORK/compose.layout.json"
    if ! python3 -I "$HELPER_ROOT/deployment_layout.py" --root "$ROOT" --cleanup-backups; then
        info 'Не все старые копии удалось архивировать. Рабочие файлы сохранены; повторите cleanup-backups после проверки журнала.'
    fi
    if [[ $ACTION == upgrade-* || $ACTION == migrate-remnawave-* ]]; then
        cleanup_old_images
    fi
    completion_summary
    if [[ ${REMNACUST_MENU_COMPLETION_FD:-} == 3 ]]; then printf 'completed\n' >&3; fi
}
cleanup_old_images() {
    report_update_progress cleanup 'Очистка старых образов' running
    local cleaner="$HELPER_ROOT/image_cleanup.py"
    [[ -f $cleaner ]] || return 0
    local -a options=(--component "$COMPONENT" --keep "$IMAGE")
    [[ ! -f $WORK/project-containers.json ]] || options+=(--before "$WORK/project-containers.json")
    [[ -z $SUBSCRIPTION_IMAGE ]] || options+=(--keep "$SUBSCRIPTION_IMAGE")
    if python3 "$cleaner" "${options[@]}" >> "$LOG" 2>&1; then
        report_update_progress cleanup 'Очистка старых образов' done
        info 'Старые образы очищены; текущая и предыдущая версии сохранены'
    else
        report_update_progress cleanup 'Очистка образов отложена; обновление завершено' done
        info 'Обновление готово; очистка образов отложена, подробности в журнале'
    fi
}

completion_row() {
    if (($(terminal_width) >= 64)); then
        printf '  %s %s%s%s\n' "$1" "$BOLD" "$2" "$RESET"
    else
        terminal_text "$1" '  ' '  ' "$DIM"
        printf '    %s%s%s\n' "$BOLD" "$2" "$RESET"
    fi
}
completion_summary() {
    local -a details=()
    python3 - "$STATE" "$DOMAIN" "$NODE_DOMAIN" "$PORT" "$PROXY" "$TLS_METHOD" "$CERT_FILE" "$KEY_FILE" > "$WORK/completion-details" <<'PY'
import json,sys
from pathlib import Path
s=json.load(open(sys.argv[1]));directory=s['directory'];env={}
p=Path(directory)/'.env'
if p.is_file():
 for line in p.read_text().splitlines():
  key,sep,value=line.partition('=')
  if sep and key in {'FRONT_END_DOMAIN','PANEL_DOMAIN','NODE_PORT','SUB_PUBLIC_DOMAIN'}:env[key]=value.strip().strip('"\'')
panel=sys.argv[2] or s.get('panelDomain') or env.get('FRONT_END_DOMAIN') or env.get('PANEL_DOMAIN','')
if panel and not panel.startswith(('http://','https://')):panel='https://'+panel
tls=s.get('tls',{})
subscriptions=s.get('subscriptionUrls',[])
primary=env.get('SUB_PUBLIC_DOMAIN','')
if primary:
 primary=primary if primary.startswith(('http://','https://')) else 'https://'+primary
 subscriptions=[primary]+[url for url in subscriptions[1:] if url!=primary]
for value in [directory,panel,sys.argv[3] or s.get('nodeDomain',''),s.get('apiPort') or s.get('nodePort') or s.get('port') or sys.argv[4] or env.get('NODE_PORT',''),s.get('proxy',sys.argv[5]),tls.get('method',sys.argv[6]),tls.get('certificate',sys.argv[7]),tls.get('key',sys.argv[8]),', '.join(s.get('composeFiles',[])),', '.join(subscriptions)]:
 print(str(value).replace('\n',' ').replace('\r',' '))
PY
    mapfile -t details < "$WORK/completion-details"
    local directory=${details[0]} url=${details[1]} node_domain=${details[2]} port=${details[3]} proxy=${details[4]} method=${details[5]} certificate=${details[6]} key=${details[7]}
    local heading='Установка завершена'
    case "$ACTION" in upgrade-*) heading='Обновление завершено';; migrate-*) heading='Перенос завершён';; esac
    terminal_section "$heading"
    completion_row 'Компонент:' "$COMPONENT v${COMPONENT_VERSION:-${TAG#v}} · установщик $TAG"
    if [[ $COMPONENT == panel ]]; then
        if [[ -n $url ]]; then completion_row 'Адрес входа:' "$url"
        else completion_row 'Адрес входа:' 'Ваш прежний домен панели'; fi
        if [[ -n ${details[9]} ]]; then
            local -a subscriptions=()
            IFS=',' read -r -a subscriptions <<< "${details[9]}"
            completion_row 'Сайт подписки:' "${subscriptions[0]}"
            if ((${#subscriptions[@]} > 1)); then completion_row 'Дополнительный адрес:' "${subscriptions[1]# }"; fi
        fi
        if [[ $ACTION == install-panel ]]; then
            completion_row 'Администратор:' 'Создайте аккаунт при первом входе'
            completion_row 'Пароль:' 'От 24 символов: A–Z, a–z и цифры'
            if [[ -f $directory/backup-password.txt && ! -L $directory/backup-password.txt ]]; then
                completion_row 'Пароль резервных копий:' "$(cat "$directory/backup-password.txt")"
                completion_row 'Сохранён в файле:' "$directory/backup-password.txt · доступ только root"
                completion_row 'Резервные копии:' 'Используйте этот пароль для открытия раздела и расшифровки копий; сохраните отдельно от сервера'
            fi
        else completion_row 'Авторизация:' 'Прежние имя пользователя и пароль'; fi
        if [[ $proxy == caddy ]]; then completion_row 'HTTPS:' 'Caddy в Docker'
        else
            completion_row 'HTTPS:' 'Ваш существующий Nginx/Caddy'
            completion_row 'Сертификат:' 'Путь указан в конфигурации вашего proxy; установщик его не меняет'
        fi
        if [[ -n $(managed_subscription_options) ]]; then
            completion_row 'Сайт подписки установлен:' 'Токен только для чтения подписок и оформления'
            completion_row 'Настройки сайта:' "$directory/subscription.env · доступ только root"
            if [[ $proxy == existing ]]; then
                completion_row 'Upstream сайта:' "http://127.0.0.1:$(get subscriptionPort) · для обоих доменов сайта"
                completion_row 'Пример Caddy:' "$directory/Caddyfile · внутри Docker; для системного proxy используйте loopback upstream"
            fi
        fi
    else
        local addresses address
        if addresses=$(server_addresses 2>/dev/null); then
            while IFS= read -r address; do
                completion_row 'Адрес в панели:' "$address"
            done <<< "$addresses"
        else completion_row 'Адрес в панели:' 'Публичный IP этого сервера (не IP панели)'; fi
        completion_row 'API ноды:' "Адрес этого сервера · TCP ${port:-2222}"
        completion_row 'Порт в панели:' "${port:-2222}"
        completion_row 'Подключение:' 'Ноды → создать/редактировать → адрес, порт ноды и профиль'
        completion_row 'SSH:' 'Отдельный порт доступа к серверу; установщик его не меняет'
        [[ -z $node_domain ]] || completion_row 'TLS/XHTTP домен:' "$node_domain"
        local site_mode site_port inbound_port
        site_mode=$(python3 -c 'import json,sys;print(json.load(open(sys.argv[1])).get("nodeSiteMode","selfsteal"))' "$STATE")
        if [[ $site_mode == standalone ]]; then
            site_port=$(get nodeSitePort); inbound_port=$(get nodeInboundPort)
            completion_row 'HTTPS-сайт:' "https://$node_domain:$site_port/"
            completion_row 'Вход Xray в панели:' "TCP $inbound_port — задайте этот порт в профиле"
            completion_row 'REALITY target:' "127.0.0.1:$site_port · xver: 0"
        elif site_port=$(get nodeSelfstealPort 2>/dev/null) && [[ -n $site_port ]]; then
            completion_row 'REALITY target:' "127.0.0.1:$site_port · xver: 0"
        fi
        if [[ $ACTION == install-node ]]; then completion_row 'Ключ ноды:' "$directory/.env · SECRET_KEY"
        else completion_row 'Ключ ноды:' 'Сохранён из прежнего контейнера · SECRET_KEY в Compose'; fi
    fi
    completion_row 'Карта файлов:' "$directory/FILES.txt (скрытые .env: ls -la)"
    completion_row 'Файл настроек:' "$directory/.env"
    [[ -z ${details[8]:-} ]] || completion_row 'Compose:' "${details[8]}"
    if [[ -n $certificate ]]; then
        completion_row 'Исходный сертификат:' "$certificate"
        completion_row 'Исходный ключ TLS:' "$key"
        completion_row 'Копия сертификата:' "$directory/certs/fullchain.pem"
        completion_row 'Копия ключа TLS:' "$directory/certs/privkey.pem"
        if [[ $COMPONENT == node ]]; then completion_row 'В Xray:' '/var/lib/remnacust/tls/fullchain.pem и /var/lib/remnacust/tls/privkey.pem'; fi
        if [[ $method == existing ]]; then completion_row 'После продления:' "remnacust renew-$COMPONENT-certificate"
        else completion_row 'Продление TLS:' "remnacust-acme-$(get project).timer"; fi
    elif [[ $COMPONENT == panel && $proxy == caddy ]]; then
        completion_row 'Сертификат:' 'Caddy получает и продлевает автоматически; хранилище /data в контейнере caddy'
    fi
    completion_row 'Состояние:' "remnacust status --component $COMPONENT"
    completion_row 'Журнал приложений:' "remnacust logs --component $COMPONENT"
    [[ -z $LOG ]] || completion_row 'Журнал установки:' "$LOG"
    printf '\n'
}
helper_file_copy() {
    python3 - "$HELPER" "$1" "$2" <<'PY'
import importlib.util,sys
spec=importlib.util.spec_from_file_location('installer_runtime',sys.argv[1]);m=importlib.util.module_from_spec(spec);spec.loader.exec_module(m)
m.write(sys.argv[3],m.load(sys.argv[2]))
PY
}
service_action() {
    if [[ $ACTION == uninstall-* ]]; then
        command -v python3 >/dev/null || die 'Для удаления нужен python3'
        command -v docker >/dev/null || die 'Docker недоступен'
        lock_operation; uninstall_component; return
    fi
    if [[ $ACTION != status || -n $COMPONENT ]]; then
        COMPONENT=${COMPONENT:-panel}; assert_not_uninstalled
    fi
    installed_helper; lock_operation
    if [[ $ACTION == status && -z $COMPONENT ]]; then
        local item found=false
        for item in panel node; do if [[ -f $ROOT/registry/$item.json ]]; then STATE="$ROOT/registry/$item.json"; load_state; compose ps --all; found=true; fi; done
        python3 -I "$HELPER_ROOT/subscription_pages.py" list --root "$ROOT" > "$WORK/managed-page-status.json"
        if [[ $(cat "$WORK/managed-page-status.json") != '[]' ]]; then cat "$WORK/managed-page-status.json"; found=true; fi
        $found || info 'Нет зарегистрированных установок'; return 0
    fi
    COMPONENT=${COMPONENT:-panel}; STATE="$ROOT/registry/$COMPONENT.json"
    if [[ ! -f $STATE ]]; then
        IMAGE=discovery-only
        find_existing
    else load_state; fi
    assert_not_uninstalled
    case "$ACTION" in
        status) compose ps --all;;
        check-panel)
            DOMAIN=${DOMAIN:-$(get panelDomain)}
            [[ -n $DOMAIN ]] || die 'Домен не записан в старой установке; укажите check-panel --domain DOMAIN'
            PROXY=$(get proxy)
            TLS_METHOD=$(python3 - "$STATE" <<'PY'
import json,sys
print(json.load(open(sys.argv[1])).get('tls',{}).get('method','auto'))
PY
            )
            if [[ $PROXY == caddy && $TLS_METHOD == auto ]]; then check_dns "$DOMAIN" || return 1; fi
            if [[ $PROXY == caddy && $TLS_METHOD == auto && -n $(managed_subscription_options) ]]; then
                local checked_hosts host; local -a subscription_hosts=()
                checked_hosts=$(helper subscription-domains --domain "$DOMAIN" --subscription-urls "$(managed_subscription_options)") || return 1
                mapfile -t subscription_hosts <<< "$checked_hosts"
                for host in "${subscription_hosts[@]}"; do check_dns "$host" || return 1; done
            fi
            if ! step 'Ожидание HTTPS панели (до 3 минут)' wait_panel_https; then https_diagnostics; return 1; fi
            if ! step 'Проверка HTTPS сайта подписки' wait_subscription_https; then https_diagnostics; return 1; fi
            info "✓ Панель отвечает по HTTPS: https://$DOMAIN";;
        logs) compose logs --tail 100 --no-color "${APPS[@]}" "${EXTRAS[@]}";;
        start)
            mapfile -t START_APPS < <(get runningApplications)
            ((${#START_APPS[@]})) || START_APPS=("${APPS[@]}")
            local extra
            for extra in "${EXTRAS[@]}"; do [[ " ${START_APPS[*]} " == *" $extra "* ]] || START_APPS+=("$extra"); done
            if [[ $COMPONENT == panel && -n $(managed_subscription_options) ]]; then
                [[ " ${START_APPS[*]} " == *' remnawave-subscription-page '* ]] || START_APPS+=(remnawave-subscription-page)
            fi
            if [[ $COMPONENT == panel && -n $(managed_subscription_options) && ! -s $DEPLOY/subscription.env ]]; then
                local -a bootstrap_apps=()
                for extra in "${START_APPS[@]}"; do [[ $extra == remnawave-subscription-page ]] || bootstrap_apps+=("$extra"); done
                local -a START_APPS=("${bootstrap_apps[@]}")
                compose up -d --no-build --pull never "${START_APPS[@]}"
                wait_ready
                step 'Подключение сайта подписки' initialize_subscription_page
            else compose up -d --no-build --pull never "${START_APPS[@]}"; fi
            ;;
        stop) confirm 'Остановить приложения'; compose stop "${APPS[@]}" "${EXTRAS[@]}";;
        restart) confirm 'Перезапустить приложения'; compose restart "${APPS[@]}" "${EXTRAS[@]}";;
        backup-panel)
            docker inspect "$(compose ps --all --quiet "$(get mainService)")" > "$WORK/container.before.json"
            IMAGE=$(get image); database_environment; backup_current;;
        restore-panel) restore_panel;;
        renew-node-certificate|renew-panel-certificate) renew_certificate;;
        uninstall-panel|uninstall-node) uninstall_component;;
        *) die 'Неизвестное действие обслуживания';;
    esac
}
uninstall_component() {
    local -a ids=() removed=()
    local snapshot="$ROOT/backups/uninstall-$COMPONENT-$(date -u +%Y%m%dT%H%M%SZ)-$$"
    if [[ $COMPONENT == node ]]; then installed_helper || return $?; fi
    docker ps --all --quiet --no-trunc > "$WORK/uninstall-inventory.ids" || die 'Не удалось проверить Docker; удаление не выполнялось'
    mapfile -t ids < "$WORK/uninstall-inventory.ids"
    if ((${#ids[@]})); then docker inspect "${ids[@]}" > "$WORK/uninstall-inventory.json" || die 'Не удалось прочитать контейнеры; повторите удаление'
    else printf '[]' > "$WORK/uninstall-inventory.json"; fi
    python3 - "$WORK/uninstall-inventory.json" "$ROOT/registry/$COMPONENT.json" "$COMPONENT" "$DIRECTORY" "$CONTAINER" "$PROJECT" "$COMPOSE_FILE" "$ROOT" "$WORK" <<'PY'
import json,re,sys
from pathlib import Path
inventory,registry,kind,directory,container,project,compose_file,root,work=sys.argv[1:]
all_containers=json.load(open(inventory));record={};registry_path=Path(registry)
if registry_path.is_symlink():raise SystemExit('Запись установки не должна быть символьной ссылкой')
if registry_path.is_file():
 try:record=json.loads(registry_path.read_text())
 except (ValueError,OSError):record={}
 if not isinstance(record,dict) or record.get('component')!=kind:record={}
def labels(c):return c.get('Config',{}).get('Labels') or {}
def group(c):return labels(c).get('com.docker.compose.project','')
def service(c):return labels(c).get('com.docker.compose.service','')
def image(c):return c.get('Config',{}).get('Image','')
def protected(c):return image(c).split('@')[0].rsplit('/',1)[-1].split(':')[0] in {'caddy','nginx','nginx-proxy','nginx-proxy-manager','traefik','postgres','postgresql','valkey','redis'}
def app(c):
 env=dict(v.split('=',1) for v in c.get('Config',{}).get('Env',[]) if '=' in v)
 return not protected(c) and (service(c)==('remnawave' if kind=='panel' else 'remnanode') or ('remnacust-'+kind) in image(c) or (kind=='panel' and env.get('INSTANCE_TYPE') in {'api','processor','scheduler'}))
def working(c):
 value=labels(c).get('com.docker.compose.project.working_dir','')
 return str(Path(value).resolve()) if value else ''
selector=directory or (str(Path(compose_file).resolve().parent) if compose_file else '')
if selector:selector=str(Path(selector).resolve())
expected='remnacust-'+kind
explicit=[]
if container:
 explicit=[c for c in all_containers if c['Id'].startswith(container) or c.get('Name','').lstrip('/')==container]
 if len(explicit)!=1:raise SystemExit('Контейнер не найден либо идентификатор неоднозначен')
 if not app(explicit[0]) and not (group(explicit[0])==expected or labels(explicit[0]).get('io.remnacust.installer-managed')==kind):raise SystemExit('Указанный контейнер не принадлежит выбранному компоненту')
 project=group(explicit[0]) or ''
 if selector and working(explicit[0])!=selector:raise SystemExit('Указанный каталог не совпадает с контейнером')
elif project:
 explicit=[c for c in all_containers if group(c)==project and (not selector or working(c)==selector)]
elif record.get('project') and (not selector or str(Path(record.get('directory','')).resolve())==selector):
 project=record['project']
 explicit=[c for c in all_containers if group(c)==project]
else:
 candidates=[c for c in all_containers if (not selector or working(c)==selector) and (group(c)==expected or labels(c).get('io.remnacust.installer-managed')==kind or (app(c) and 'remnacust-'+kind in image(c)))]
 projects={group(c) for c in candidates if group(c)}
 if len(projects)>1:raise SystemExit('Найдено несколько установок: укажите --container или --directory')
 project=next(iter(projects),'')
 explicit=candidates
if project:
 peers=[c for c in all_containers if group(c)==project]
 anchors=[c for c in explicit if app(c)]
 same_record=record.get('project')==project
 owned=record.get('ownedServices') if same_record else None
 if owned is not None and (not isinstance(owned,list) or any(not isinstance(v,str) or not v or v.startswith('-') for v in owned)):raise SystemExit('Неверный список собственных сервисов в записи установки')
 if owned is not None:
  selected=[c for c in peers if service(c) in owned or (kind=='node' and service(c)=='node-nginx' and service(c) in record.get('extraServices',[]) and labels(c).get('io.remnacust.installer-managed')=='node')]
 elif project==expected:selected=peers
 else:
  app_images={image(c) for c in anchors}
  selected=[c for c in peers if labels(c).get('io.remnacust.installer-managed')==kind or (app(c) and (image(c) in app_images or service(c) in record.get('applications',[])))]
else:selected=explicit
if not selected and not record and not selector:raise SystemExit('Не найдены контейнеры компонента; укажите --container или --directory')
if any(not re.fullmatch(r'[a-f0-9]{64}',c.get('Id','')) for c in selected):raise SystemExit('Некорректный идентификатор контейнера')
anchor=next((c for c in selected if app(c)),selected[0] if selected else {})
path=selector or (record.get('directory') if record.get('project')==project else '') or working(anchor) or str(Path(root)/kind)
path=str(Path(path).resolve())
if path in {'/','/opt','/usr','/etc','/root'}:raise SystemExit('Небезопасный каталог установки')
files=record.get('composeFiles',[]) if record.get('project')==project else []
if not files:
 files=[str((Path(path)/f).resolve()) for f in labels(anchor).get('com.docker.compose.project.config_files','').split(',') if f]
if compose_file:files=[str(Path(compose_file).resolve())]
state=record.copy() if record.get('project')==project else {}
proxies=[service(c) for c in selected if image(c).split('@')[0].rsplit('/',1)[-1].split(':')[0] in {'caddy','nginx'} and service(c)]
state.update({'schema':1,'component':kind,'directory':path,'project':project or expected,'composeFiles':files,'mainService':state.get('mainService') or service(anchor),'applications':state.get('applications') or list(dict.fromkeys(service(c) for c in selected if app(c) and service(c))),'extraServices':state.get('extraServices',proxies),'image':state.get('image') or image(anchor),'uninstalled':True,'recoverable':False,'reinstallOnly':True})
if 'runningApplications' not in state:state['runningApplications']=list(dict.fromkeys(service(c) for c in selected if c.get('State',{}).get('Running') and service(c) and (app(c) or service(c) in proxies)))
if not state.get('ownedServices'):state['ownedServices']=list(dict.fromkeys(service(c) for c in selected if service(c)))
p=Path(work)
(p/'uninstall-containers.json').write_text(json.dumps(selected,indent=2)+'\n')
(p/'uninstall-state.json').write_text(json.dumps(state,indent=2)+'\n')
(p/'uninstall-targets.ids').write_text(''.join(c['Id']+'\n' for c in selected))
PY
    mapfile -t removed < "$WORK/uninstall-targets.ids"
    info "Будут удалены контейнеры $COMPONENT (${#removed[@]}):"
    python3 - "$WORK/uninstall-containers.json" <<'PY'
import json,sys
for c in json.load(open(sys.argv[1])):print('    '+c.get('Name',c['Id']).lstrip('/'))
PY
    confirm "Удалить контейнеры $COMPONENT. Томы, БД, файлы и сертификаты сохраняются"
    install -d -m 0700 "$snapshot"
    install -m 0600 "$WORK/uninstall-containers.json" "$snapshot/containers.json"
    install -m 0600 "$WORK/uninstall-state.json" "$snapshot/state.json"
    [[ ! -f $ROOT/registry/$COMPONENT.json ]] || install -m 0600 "$ROOT/registry/$COMPONENT.json" "$snapshot/registry.before.json"
    if ((${#removed[@]})); then step 'Удаление найденных контейнеров' remove_container_ids "${removed[@]}"; fi
    python3 - "$WORK/uninstall-state.json" "$snapshot" "$ROOT/registry/$COMPONENT.json" <<'PY'
import json,os,sys
from pathlib import Path
p=Path(sys.argv[1]);s=json.loads(p.read_text());s['uninstallSnapshot']=sys.argv[2]
directory=Path(s['directory'])
if directory.is_dir() and not directory.is_symlink():(directory/'.remnacust-uninstalled').touch(mode=0o600)
target=Path(sys.argv[3]);pending=target.with_suffix('.json.pending')
pending.write_text(json.dumps(s,indent=2)+'\n');pending.chmod(0o600);os.replace(pending,target)
print('Данные и прежний каталог: '+s['directory'])
print('Повторная установка: remnacust install-'+s['component'])
PY
    if [[ $COMPONENT == node ]]; then
        local renewal_project
        node_firewall_cleanup "$WORK/uninstall-state.json" || return $?
        renewal_project=$(python3 -c 'import json,re,sys;p=json.load(open(sys.argv[1]))["project"];assert re.fullmatch(r"[a-z0-9][a-z0-9_-]{0,62}",p);print(p)' "$WORK/uninstall-state.json") || return $?
        if [[ -f /etc/systemd/system/remnacust-acme-$renewal_project.timer && ! -L /etc/systemd/system/remnacust-acme-$renewal_project.timer ]]; then
            systemctl disable --now "remnacust-acme-$renewal_project.timer" || return $?
        fi
    fi
    info "$COMPONENT удалён. Копия описаний контейнеров: $snapshot"
}
remove_container_ids() {
    # IDs are immutable; never remove by a name that another process can reuse.
    docker stop --time 30 "$@" || true
    docker rm --force "$@" || true
    docker ps --all --quiet --no-trunc > "$WORK/uninstall-after.ids" || return 1
    python3 - "$WORK/uninstall-after.ids" "$@" <<'PY'
import sys
remaining=set(open(sys.argv[1]).read().splitlines()).intersection(sys.argv[2:])
if remaining:raise SystemExit('Docker не удалил все выбранные контейнеры; данные и запись установки сохранены')
PY
}
restore_panel() {
    [[ -n $BACKUP && -d $BACKUP && ! -L $BACKUP ]] || die 'Укажите --backup с каталогом копии'
    local requested; requested=$(realpath "$BACKUP")
    helper verify-backup --directory "$requested"
    docker inspect "$(compose ps --all --quiet "$(get mainService)")" > "$WORK/container.before.json"
    IMAGE=$(python3 - "$WORK/container.before.json" <<'PY'
import json,re,sys
image=json.load(open(sys.argv[1]))[0]['Image']
if not re.fullmatch(r'sha256:[a-f0-9]{64}',image):raise SystemExit('Не определён установленный образ панели')
print(image)
PY
    )
    helper_file_copy "$STATE" "$WORK/restore-current-state.json"
    compose --profile '*' config --no-interpolate --no-env-resolution --format json > "$WORK/restore-current-compose.json"
    compose --profile '*' config --no-env-resolution --format json > "$WORK/restore-environment-paths.json"
    compose --profile '*' config --format json > "$WORK/restore-current-effective.json"
    helper plan-panel-data-restore --source "$WORK/restore-current-compose.json" --state "$WORK/restore-current-state.json" \
        --roles "$WORK/restore-current-effective.json" --environment-source "$WORK/restore-environment-paths.json" \
        --current-inspect "$WORK/container.before.json" --directory "$requested" --image "$IMAGE" \
        --plan "$WORK/panel-restore-plan.json" --target "$WORK/panel-restore-compose.json"
    docker compose --project-name "$PROJECT" --project-directory "$DEPLOY" -f "$WORK/panel-restore-compose.json" --profile '*' config --quiet
    confirm "Восстановить данные и ключи из $requested; установленная версия и подключения сохранятся"
    database_environment; check_writers
    backup_current; info "Копия текущей БД перед восстановлением: $BACKUP"
    compose stop "${APPS[@]}"
    # Do not start an old panel against a partially restored database on failure.
    CHANGED=true; DB_CHANGED=true; trap recover ERR
    helper validate-panel-data-restore --source "$WORK/panel-restore-plan.json"
    python3 - "$WORK/panel-restore-plan.json" "$WORK/database.env" <<'PY'
import json,pathlib,sys
values=json.load(open(sys.argv[1]))['database']
if set(values)!={'DATABASE_URL','APP_SECRET'} or any('\n' in v or '\r' in v for v in values.values()):raise SystemExit('Некорректные данные восстановления')
pathlib.Path(sys.argv[2]).write_text(''.join(k+'='+v+'\n' for k,v in values.items()))
PY
    RESTORE_DUMP="$requested/database.dump"
    step 'Восстановление схемы и данных одной транзакцией' restore_dump
    # Persist the restored signing identity even if a later migration fails.
    # Creating the API container stopped makes the next backup/restore inspect
    # the correct key without publishing an API or starting dependent services.
    helper commit-panel-data-restore --source "$WORK/panel-restore-plan.json" --state "$WORK/panel-restored-state.json"
    STATE="$WORK/panel-restored-state.json"; load_state
    helper_file_copy "$STATE" "$ROOT/registry/panel.json"
    compose up --no-start --no-deps --no-build --pull never "$(get mainService)"
    refresh_restored_update_identity
    step 'Совместимость восстановленной базы' docker run --rm --network "$(cat "$WORK/database.network")" --env-file "$WORK/database.env" --entrypoint node "$IMAGE" dist/database-compatibility.js --apply
    step 'Защита резервов после восстановления' quarantine_restored_quotas
    refresh_restored_subscription_page
    load_restore_apps
    if ((${#START_APPS[@]})); then
        compose up -d --no-deps --no-build --pull never "${START_APPS[@]}"
        step 'Проверка восстановленной панели' wait_ready
    else
        info 'База восстановлена; приложения остаются остановленными'
    fi
    BACKUP=$requested
    if [[ -f $BACKUP/fingerprints.json ]]; then step 'Проверка данных восстановленной панели' verify_database; fi
    helper_file_copy "$STATE" "$ROOT/registry/panel.json"; CHANGED=false; trap - ERR
    info 'Копия восстановлена'
}


refresh_restored_update_identity() {
    [[ -e $ROOT/update-agent.json || -L $ROOT/update-agent.json ]] || return 0
    local script="${HELPER%/*}/update-agent.py"
    [[ -f $script ]] || die 'Не найден помощник обновления панели'
    docker inspect "$(compose ps --all --quiet "$(get mainService)")" > "$WORK/container.restored.json"
    python3 "$script" --root "$ROOT" restore-identity --inspect "$WORK/container.restored.json"
}

refresh_restored_subscription_page() {
    local count script token_uuid
    count=$(python3 -c 'import json,sys;print(len(json.load(open(sys.argv[1])).get("subscriptionServices",[])))' "$WORK/panel-restore-plan.json")
    [[ $count != 0 ]] || return 0
    script="${HELPER%/*}/subscription.cjs"
    [[ -f $script ]] || die 'Не найден помощник настройки сайта подписки'
    token_uuid=$(get subscriptionTokenUuid)
    # Credential stdout must never enter the operation log. Provisioning honors
    # token expiry/scope revocations and does not start the page or API.
    docker run --rm -i --network "$(cat "$WORK/database.network")" --env-file "$WORK/database.env" \
        --env "REMNACUST_SUBSCRIPTION_TOKEN_UUID=$token_uuid" --entrypoint node "$IMAGE" - \
        < "$script" > "$WORK/subscription-token.txt"
    chmod 600 "$WORK/subscription-token.txt"
    helper restore-panel-subscription-token --plan "$WORK/panel-restore-plan.json" --source "$WORK/subscription-token.txt"
    rm -f -- "$WORK/subscription-token.txt"
}

quarantine_restored_quotas() {
    # Called with all panel writers stopped, after migration and before start.
    # Existing node reserves keep working; restored SQL cannot mint fresh credit.
    docker run --rm -i --network "$(cat "$WORK/database.network")" --env-file "$WORK/database.env" --entrypoint node "$IMAGE" - <<'JS'
const {spawnSync}=require('node:child_process');const u=new URL(process.env.DATABASE_URL);
const env={...process.env,PGHOST:u.hostname,PGPORT:u.port||'5432',PGUSER:decodeURIComponent(u.username),PGPASSWORD:decodeURIComponent(u.password),PGDATABASE:decodeURIComponent(u.pathname.slice(1))};
if(u.searchParams.has('sslmode'))env.PGSSLMODE=u.searchParams.get('sslmode');
const sql="DO $$ BEGIN IF to_regprocedure('public.xera_quarantine_restored_quotas()') IS NOT NULL THEN PERFORM public.xera_quarantine_restored_quotas(); END IF; END $$";
const result=spawnSync('psql',['--quiet','--set','ON_ERROR_STOP=on','-c',sql],{env,stdio:'inherit'});process.exit(result.status??1);
JS
}
restore_dump() {
    docker run --rm -i --network "$(cat "$WORK/database.network")" --env-file "$WORK/database.env" \
        --mount "type=bind,src=$RESTORE_DUMP,dst=/tmp/database.dump,readonly" --entrypoint node "$IMAGE" - <<'JS'
const {spawnSync,spawn}=require('node:child_process'),fs=require('node:fs');const u=new URL(process.env.DATABASE_URL);
const env={...process.env,PGHOST:u.hostname,PGPORT:u.port||'5432',PGUSER:decodeURIComponent(u.username),PGPASSWORD:decodeURIComponent(u.password),PGDATABASE:decodeURIComponent(u.pathname.slice(1))};
if(u.searchParams.has('sslmode'))env.PGSSLMODE=u.searchParams.get('sslmode');
const schemas=spawnSync('psql',['-At','-c',"SELECT count(*) FROM pg_namespace WHERE nspname !~ '^pg_' AND nspname NOT IN ('public','information_schema')"],{env,encoding:'utf8'});
if(schemas.status!==0||schemas.stdout.trim()!=='0'){console.error('Automatic restore requires a dedicated database with only the public user schema');process.exit(1)}
const sql='/tmp/restore.sql';const generated=spawnSync('pg_restore',['--file',sql,'/tmp/database.dump'],{env,stdio:'inherit'});
if(generated.status!==0)process.exit(generated.status??1);
const fd=fs.openSync(sql,'r'),head=Buffer.alloc(65536),count=fs.readSync(fd,head,0,head.length,0);fs.closeSync(fd);const prefix=head.subarray(0,count).toString('utf8');
const create=/^CREATE SCHEMA (?:public|"public");$/m.test(prefix)?'':'CREATE SCHEMA public;\n';
const child=spawn('psql',['--quiet','--set','ON_ERROR_STOP=on'],{env,stdio:['pipe','inherit','inherit']});
child.on('error',()=>process.exit(1));child.stdin.on('error',()=>{});
child.stdin.write('BEGIN;\nDROP SCHEMA public CASCADE;\n'+create);
const input=fs.createReadStream(sql);input.on('error',()=>{child.stdin.destroy();process.exitCode=1});
input.pipe(child.stdin,{end:false});input.on('end',()=>child.stdin.end('\nCOMMIT;\n'));
child.on('close',code=>process.exit(code??1));
JS
}

renew_certificate() {
    local domain certificate key
    local -a subscription_options=(); local subscriptions
    subscriptions=$(managed_subscription_options)
    [[ -z $subscriptions ]] || subscription_options=(--subscription-urls "$subscriptions")
    local -a tls_paths=()
    domain=$(get nodeDomain); [[ $COMPONENT != panel ]] || domain=$(get panelDomain)
    [[ -n $domain ]] || die 'У этой установки нет управляемого сертификата'
    if [[ -n ${RENEWED_LINEAGE:-} ]]; then
        [[ $(python3 - "$STATE" <<'PY'
import json,sys
print(json.load(open(sys.argv[1])).get('uninstalled',False))
PY
        ) != True ]] || return 0
    fi
    if ! tls_helper paths --state "$STATE" > "$WORK/tls-paths"; then
        # Compatibility with node certificates installed before TLS metadata was introduced.
        [[ $COMPONENT == node ]] || die 'Caddy панели сам продлевает автоматический сертификат'
        certificate="/etc/letsencrypt/live/$domain/fullchain.pem"; key="/etc/letsencrypt/live/$domain/privkey.pem"
    else
        mapfile -t tls_paths < "$WORK/tls-paths"; certificate=${tls_paths[0]}; key=${tls_paths[1]}
    fi
    if [[ -n ${RENEWED_LINEAGE:-} && $(realpath -m "$RENEWED_LINEAGE") != $(realpath -m "$(dirname "$certificate")") ]]; then return 0; fi
    tls_helper copy --domain "$domain" --certificate "$certificate" --key "$key" --directory "$DEPLOY" "${subscription_options[@]}"
    if [[ $COMPONENT == panel ]]; then
        compose exec -T caddy caddy reload --force --config /etc/caddy/Caddyfile --adapter caddyfile
        info 'Сертификат обновлён; Caddy перечитал конфигурацию'
    else compose restart "${EXTRAS[@]}" "${APPS[@]}"; info 'Сертификат обновлён; Nginx и нода перезапущены'; fi
}
migrate_marzban() {
    prepare_host; lock_operation; release_source
    [[ -n $MARZBAN_URL ]] || MARZBAN_URL=$(ask_required 'URL Marzban (https://...)')
    [[ -n $DESTINATION_URL ]] || DESTINATION_URL=$(ask_required 'URL установленной Remnacust (https://...)')
    [[ -n $INTERNAL_SQUAD ]] || INTERNAL_SQUAD=$(ask_required 'UUID внутреннего сквада в Remnacust')
    local output; output="$ROOT/backups/marzban-$(date -u +%Y%m%dT%H%M%SZ)-$$"
    local -a args=(--source-url "$MARZBAN_URL" --destination-url "$DESTINATION_URL" --internal-squad "$INTERNAL_SQUAD" --quota-mode "$QUOTA_MODE" --output "$output")
    $YES && args+=(--yes); $DRY_RUN && args+=(--dry-run); $PRESERVE_SUBHASH && args+=(--preserve-subhash)
    python3 "$HELPER_ROOT/marzban.py" "${args[@]}"
}

if [[ ${BASH_SOURCE[0]} == "$0" ]]; then main "$@"; fi

# REMNACUST_HELPERS_V1
# DATA H4sIAAAAAAAC/+y9a3MjyXUgqs/1K2oohQHMgCDeINmixhw2e4YWm6RJ9ozGHBpbqCqQpQZQMAogm2ozwrZ2770R3rj+BXsfcf+A
# DATA 7LWutV5L+gvd/2jPK1+FAskeWePYtdrWEEBlZZ48efK88+Thwd7+0dn+936f/+rwr9tu01/45/5t1JuNZlf9Jr93e5329/z6976D
# DATA f4tsHsxgyO/9+/z3+dErf/fFi/3TY//z/aP9091D/+TVZ4cHe/4hU4b3ZTzLknTit6r+lv8nwWQRzO78Zr3Z8by9dHo3S66u5355
# DATA r0K/+afxeBLcBjex/8Pr+XyabW9sXCXz68WgFqbjjZl6+iNv/yae3aWT2E8yfxrPxsl8Hkf+PPVD6NQPJpEfJdl8lgwW89iHtoNg
# DATA nozxYRJnXjr059fw4igJ40kW+1EaLsbxZF71obkfXgeTq2Ry5Sdz7H2Szv1gNEpv46jmeb78O5nFwXgwij3v/Dr2CQ3DYTxL/c/j
# DATA STwLRv7JYgDd+4cyBHQU+MNZHFcJwlE8nOvhh+nMy9Lh/DaYxQR6Or+OZ/7rZBJlPsB6m85eZ1U/m8ZhMkxCAObOj+IsuZrwlKGT
# DATA xSz2wjQFTMA8Adu3gDSYYwyDjceLSTK/85MJ/xDAiNDpJJ5jv34WzwA9vhq/xhMS0DKEzR+n2dwvAHA6C8I5wsMQ+vhUweUBXPPg
# DATA NTS/De78u3Qxo9lH6Rghzq5VT4TsmCCjTmq+/9kdQD2Zz4JsXvXwxWKU8njJZB5PIsbDFdBWAN/j/Hje0niAQ6QKpExCcQCTSa9m
# DATA wXh9HToaI+CIUyQBILoggVbYnVkmxAt2kswzfwE4zABxX13HgPkYFyp4jb3iKxpxVXyEr85iIJQZEhgMJUBWkcy86QymBhg4fmTS
# DATA 9uIbWOfXwRxn7l3j/kGMWhi3dgNvgiX4/LLgZ3bFJAk9jP1kiF0CPWXXlaoeAuYQxskNvryYhdhlBEQ1A+Ka+FfxnHYOvejdwoLA
# DATA V+tVbGOtuh4eXgdE+gBbyNBhJxOg01uP4JQFgo2AcOruXk/SW91vlGKfGfYM+MU1eR7fxCPcFxm/gkM8RFMwyjwO50xBxJwyjzfT
# DATA LZDtPAaW5JcbFT/IYNHntJeZhaUTZzoMZblZgZnAcnsIIfEcxRBur5Pw2r8CJGYE/ii+AnCIlWXEMIWXVa2l86DPDdqQUTK8c8aD
# DATA qe7CXoaNEyGDHcD0hoBAQGME5DaJkNyQXolWS5oyEkaLl4xh4jcxMsEMSCrCjQXt5/FsEjAD1VsFR5W1qOIqw/c7T9HDbQK0OQXe
# DATA GOFIwE8BojGQ/U2QjAJgl7RvmHtE1sqkXjIJ09k0BfaFG+BlMLmzGyzRKv7vOg5msPlhGwBavBg6WMyCK/g6YNTM4mwxmuPELc4I
# DATA nX8BrBwmVM1xRLO3AfII19NlkVmVF5C7BSTd+UOYFa8TznGQLuY1LQ5WyAGWVYjj17QkvJYJDCg4psmM4jkBTrjmDoIQtkWGmwLb
# DATA KLaNpAnD+jghgGwUBxlLrsyzt+Y8tbqqfYDM0pzGET6wXixziHgIkdkCqBkxSWiKzbRsMJgaMkMOngCmpRQszwGy3L9YJIBnesZL
# DATA h2SDbDontgASJNwkUszEYkdDFxCF39liMhHczhRmPNoW/AowCe4cYDnHNkCyQMmyDAuWnsvrVoV18QJpBjji9UqQ5rm7qmz25TUV
# DATA JDDw3kPA4y6f+OkogqmLiAZ9AtYEZQG0f3g9kbJo5Oyadwk3B8EUZI5MAbjS8RTb+VkyhqWa+VdpMMoII0AVSQYzBcjgbWAYBhJS
# DATA lTSiZQ4KppNDVq/k+3WQeUywuIGRza9+UZil2jvwGo2Iq7gA4Y+iymhzQt7AhMIEJQG8lLHoB96YzImNIRdC5go9WPxV7T7Gesia
# DATA 1DBF3Q873T99eebvHj33946Pnh+cHxwfnXleveY/B0474Y6h2dq5xeXXWNjTEqvZtdT8Ht2A2JvWkdeAHWcg7uMA4NdiZ32UgPgf
# DATA Bbci3oLplPZnToX0lAqJuxQWO4vHCaJjEeLGGgfZawE9BsWWWLsNOTJjPSJxcdqCgu+I14CYo6cg9/39AIaSJqz+RhFsaVrtzF8D
# DATA kbcGrdbkhThbI9Sv4aqBCgBiaI1Y7AAlUZTADl/A/FFJSGdXwST5WaAQfp76aywQoQuGjJGkjIHhDAQdqmtRMCVVHr9MQXaohcB3
# DATA PJR3wNCza+IRxIBYdCgBb0RzVbALGGcJIswc+cLEi9+AVkzvMQOx5BABB6iQHRsI4NYGXxOYPJBtowQZPL6CwPOntUHAwmmNBrZb
# DATA kQawFoIUn0EL/GVNEBEnAi6ItokeURba6pz69kSRkceCYGCy0+AKhPMyjiMiEFK42OwAEcViQYSTZ2PuNl2MIlZaUeuJgM2HcyBZ
# DATA gEJpLwl8HSVKW4CFGeJKkG4ipIZUDvsTW5j1gU1Q9eM3YQyLHL+Jw8VcbDjc1R4yNNCgkHxEfWLxCyr3TcBKMa7XicwTiQBUktEC
# DATA 2KLmFJ7DKco02dTIYJttgK6sJLxWfUTUMO9n/RAFJ+oOoLqAwUNaOS0V2lU3wFJQVmZgN4xGsg6AoZs4T+i4P3GnI+1MrQkQR4gn
# DATA OLh07CHZY6/KcEhnWpVnswCVr1jsKjLvlDEZkOoIfc7SxdU18H+NURHJvN4gA3ww3SbZMBaJzUqsGNIMP+CFJZke5Sbm7umHYQAy
# DATA HHA9HQV3wCp2pzipWYLLdEha8lEKZiewDKU+xG/mSBw0X7IaZOECHm+C/ITwDR2Nkwl8AxK7SUg6e8M4mGvzCVV7PTLs7sAa25Da
# DATA hMbXKr43hwViwS44CuaiXtC0Qb7O0DC9I7mjOI5fFmIVurAnIS8kYu+JihMpC0yx1YxYJOOU+qB+DTtWgoQhvQZDCeVQAqKWl8VX
# DATA jhDDtg+GaPdZ6wByNCOrIIBhM+KZNElU2QKSLrDOU2LGRr4EHuzWRZXNasY4LAyak8xcqKdxHM8zHj+cwdMZKziNmn/GatweaEIi
# DATA zdcszW6NjW+HDbHAR7saOBs8Hju8nZwYvB3tTUrbIJmjGDoe/DQmro3dm101SSfropapTgOL2Z7NA2RYkX+g0GVetlDI+5CZcELP
# DATA wCZMwiQYeZnqIUIlgrWyALdkegUyDtVnaZD5gzSCfZQu2y16oExp6YwDxD5u93CBCpyYbGNEwgis7wWYSqizxmIAZmS7wb4g6ycY
# DATA p9DOssBw0sRPha2oLtT6nN1luL6HyWAWICNbY2konNgoDbI3tcgQWeppWUqtkIRA6UtHsVB8Oagg6uTtSKFgAosC/EDWBrhb+Dq4
# DATA Ysb+MvgpoGAPmFQ60a491iOFFxkVAAag5p7VnPb2oMLKO1D5hPUqZqfKDNAAi78NELk0Lm55IDPQp1mEBf4y2dByMXCgQei2Ioey
# DATA JSGiDAiSH8bkQTwANe96azko1oRocKulMOgbgEsIFTYGNkXNDBgOIDNUL3nl12D+xyNk7JMImEdGa8yoAVUUpJzCgbIOxVjDFeDG
# DATA XjlBMriroBTmCTLDdqkCbLKsypoIDp+M4hnTIdt3oKcaFyG3gz1ktizvNWAAc/Me9ombW+hzLwXWkE1T9oQwg3EYSeL2SCQlKBqN
# DATA vLxxOYlj5XQk1X0eI4Zhs45GQjpDhtLMlJhzhcAis9YajBxaqe3W4YkyuRM2gUNO5+QpId9oOoJmKdp0WlNwPBtzUMtiJnO141S3
# DATA pczLb1ZCKU9ktD5dzKbY8zxNWeGWB2jTGjcOOkOVR05RrnKdWEomYBUoApHJJrcLMu5Jz7zsbkqGFmb1AsnzTYCbouoXraOnBb6l
# DATA PmijzB8mI9KjsjREOR7xZpXV5Ifi7hS0s38xzm8t9lpHILwEbRxmuJsEY/aLeKNk8hp59mKgUaN0Aa37r/Tii9Oj6ikhOkCf/TwZ
# DATA o+4RBfNAeUnEMCUTlklhCBYqWErz2zieMJI9GwbLYw/YzRz08vYowirRuENBWs1XntRZ5qHXdRarTeAHi3kKAMv02PJaHtkZzuPh
# DATA HoLE3aZ5jqedmFkw1rNq1vzPggw40ok2PtBY3AXrj726/hXFCqICdYmIUT1WKhv6EVDGLHl8T5QvFNFMIQmYwU3K5onS3Jie5kh+
# DATA nuWHwObjeK78Kmr8+A3aNwlqqQFoCujAIH/0YjJKxgn24fqJFU9Ztu7EBAXzBHR1Xg/l/0KbyNiKZJbKd/KfWuCQ7GNPr/TEvqwJ
# DATA +RlJoKCggw/ZPJmDTcCat+k8Pz8Q05P0FkzgK3Z+zzxZE/TzBgkHArSjGPfFTTBiqZwZlA7uXOsPlvdrMClRJUbbpkpoEa2fjVcH
# DATA qMzEEMCExfALK9LabrUdRiDuRqgRBbISKnRHEN6in0nCROhHAJKhMI6CRhT03ODio8k0hWUpEgxzXwxRXgc34qccs7Hm6q5gPYwW
# DATA GSzDiO0KgIv4uPKHUvQFOR3ww2TE/BbbGf8nMmNxDFl0qsI06AG8I1x4iv6zvMGA21GbdORaQW41S1gnE7nAGPbE/COGpdeNKIOk
# DATA zfVCO8UdIHOL5slU/fEiQyGHK2NjAjYELdAgvg5Gw6rsbvqJfQ0JumnZG4igVGkb09xo6oCI62RALgxAO20YZcizF4xDZx71qKcR
# DATA R2biQDmZ+KMT8snzel0nUxY88GYNY98Ka+LSgN6Z3MNkFi7GqPejRu+Et5FCUEMXn2fsUCgxF5g3eit9/4wURHGSulHsZ+hpIRHS
# DATA qHtIWBRVAIRj4C0LZncAXquGHAQjYfj+Kw4asfF9ylv1BaJmF+TT+h4BfIPqI/R5SBvxKHWWDUUnEMcA5TJotpEW86ghDYcxewBg
# DATA uOtJOkqvUHyABRlQiMHgx3L7wHb3h4sRSO8RUQxM9kr2hbRHwweUrkZDCZ2vDk6OLYYxn4HdD31GYLxyuKdZ958DCsYDeL2xtdXF
# DATA 3eQp/ze5WBVxKCKN0R3EKAodJMCQKMXVHHRwmDcWcQOXQ1Y5yhogGnCqEg2E5SLrAYh+kIDkyA/iYMxXo/muW4RDM/araO0x2pmN
# DATA gpI6CxMiFWHEBUKRiBdlM6qtoIfmtyYLQHbqZeEoSMY0EwrQz0VQkfjyTZoCINhxttsmFdmArIHDz/EEuSoZjMDKUdW2FVrSRaq8
# DATA zYmbJjOmMditJUGmzExjc2nJvGJswtq1a77Zr1+qZJI9dpgZqSMrm8s2UZMSiVzKHAWGBYqOnyYcTUPEwTZJFuNi1jzJpmDWp4ts
# DATA RLkunuWmgl8kxoM0HaMXXlJiHnRmPfNex/EUVwu917hZ+XdmLFrpc9UkVHgmdx56SZRCcqMjLpHY6RhMmimlWxhPzwQqmIyiBwAQ
# DATA /AUDsFBDjr4BepRP7RmBcUUbBww1Ez9Y4eOCVqnyVLt+br2MnAKBg1BCBlLUJJXPKH4MUu0lQdXBU1sA+6HAP+y+6TRFZjczbkBJ
# DATA MuDwEqq2wxj1345NZi+VJic6sORRFdCb7b1fUkpFt8i7vbRVnYhW6Lwk3hXl8rLpVTGG2NMKgVrUdhGtStAqlsDLUPIzjODa9ryg
# DATA Qkoq+/NQrIeAqDvLdVhIioRmQZKXiMcG6IDdPxhavMHckwgzCjxv8K3GoAwwE6YsMhV4D9iSmCmf2wpuvJ5SgcXKI0+QQJ9JtoJ5
# DATA gEaOQiou1tqKrbEGEwsrrGfinJRWSswf2NpMW7SWP205WicxPvQFQhufY/QwGtB8mmVxpoKygYlqWS/fggxmbzcGynljV+1dlhPd
# DATA mgd4gChCGTBbIqaq4gcEqS0MxLiSfCuyJauwLFfBLBphBB21ZfRuX+N2QIc5OQLjKG94cAR+kubsJxtvyso0CtltcMfeQ8urAmo+
# DATA mCQJEhfLV6tDSZmiLKwsBmCZKwuLj9gpFVX8A0vYXQfZA8EQwAzxHNZ5OTzhrQyLPENciB/IET35UWzPMZE720FqBH/lCCxpOdqg
# DATA vQRkopDWTFo5ecjZmadlu6vzMHUwjhWeJCoWxVPM6pvMVeDadRJxgg9o1xMO3ZCi4yQoOYoJcWW3BwBsQP52FbFUThdWD8YY7UAp
# DATA oP3mVTTs0CTFMPFNOlqMJQ8km6eYdYTPnPCgEt9WuHfirQVXV0i2GEdNFKQGRTT5eeZkLikxLZB7yr3JqhQJRs4iAQAcRSdd6r8k
# DATA qYreIIbNjigR35SJsItxyiYHhoMmZFoVLR9FzOH/1YyMxzEMFpyCZzYechhb4ptopJHvqiOgnK4tCY9AvRAh+AKWplACuq6MAleu
# DATA llvMajwjtzLgsYj4zkrxZQXYxrANgW7WMcONuFmhvyo3WF4FYVqaxEYcAosRQbinx8o5uEmUg3ECMoP0KgquXd9lpKuyNJ97ZeMx
# DATA tp4W0GWlKkk+wSTRGXNesfMtecN6ReBHixl7tVTP3JkXAl9Kxxy5J/okb6lKpyMuwxmfLIj/zeYYeLcztKQnrJtVfeLhrIOB9AQh
# DATA j/sBEw3v4mDGjlOrSeZZPiCl3k1Z3hAhg/FOmLDUPnbusGOBwAehjyEVjByIsafkrghblfZmYUZih5R36hml9iFvKctkexE4+YCh
# DATA EO1mpcuvWrzeHiPWf/J6V1UcknRnkLvjlCPt4qWBbZSlE0nk4OCyGgvtGDtykGSe8TRppZQoBrNsTSqdKOarqBmV3aU0wgD1P1H8
# DATA WacSGrU4o2vN2csj+RHWwrh0hlDZWYpFgCmtSuXckjGYKZcNu2DTMAwy0pfY7MPwNMYE0HjH30hL8pS31krTjopBZpmnN4O21Tx5
# DATA OlCqWnfAGsuKjTsQW4e2JK+DoJnjG+T1Bo0C0F++QsuftgpTBuO8wgoeY8v4e90EyeIFFVuFff/BnUpQMT/ywLTC3nAxYx8brzS7
# DATA aLUGIyq4b9mQj9JTzpq00ELJFBysJQgodDctYHvZEj1WV5KJJzlxvD11BqaQcZk9K7yfiUchio035K7icX4rM6fMRrUkOVneYkse
# DATA skmLBkgy8UJglJY3FWQ+6F9asFszywLq8VYl2g4TDqx5KzbAqaPQ35pMXFBoM0oVKX61KrSOECpXoH0yxrbl3Ex0YOWKpZuIboYU
# DATA ynHYzLHLUPOIV+6CBfnPpnE8W5+n6/iXE6F06pvCJp0FSCZsXXNwLKYUC8ZTQWy4KF7m+spmmFzNnHFIDF2WQ2K3OuGYdoE4OMRC
# DATA tbZ5JKcIUBcnvg9EYrnlLLBQI0e3ve0aSCQmgVPUPoXiTYMk7wShgXfpbTjQAd3IjS8sMTGdiIMOarRyULatESCWxKSsuWwxZmWe
# DATA miiDQmf6eHM880VzhqUgkxRtnxj2jJ00gtkmtsxTjUHOBWOQhlUvRWKF52DBRiqYkxkppSKoOvBLgnPEvZkzEOSjRQMcNjlm/2HC
# DATA HCrj8B5qlMlE9hUnC6ppMSvJT7bqReliMB8uRpyfb3zxsDDp6IaxPAxuOMWeNIKAmOOLXA6R1h60WKFsJSvJCM2Lqr/mIMrJJPbm
# DATA d1PS11LOIAPi0qk0QJzhKODNr2D3XSNfRVEXcoYvzg/u8yRoYwR05s0kneSaemAELxSUvETxG3Ruk3QiYp6yhxwAp8MscvIFAcMs
# DATA G63SFaI9B7laLKsPMsdx+80DyrzxjCxHYRwtUKNlVKGHVQ/A4C4m1DXJcPwFxpNUPfLMkxaANEZuP3Y2xZK8Z53iobl43toB566w
# DATA GXpAvIk+qxQZe4NZ+XFjmFQaZVWkjDCO0F1exRyA63QmGdr+6/iOkcusLjF9K9ZKCJbkGTLVOWdm+fRDVuBDUPloDoDIfbyCozV0
# DATA qCxbrX/FDnjobfGyBabqxXlhIsE3sNEXyAoWE+Kgopo6JzeYYXmKQ+KJtpRT92C5MPjATIBdMTwvTk+hUN8gJmPajZIg3Qww1QMP
# DATA asHqHQydwNJkiUnajkvF7MXawsE40GXnpQzlMB6bYDZuTXaMpY2H4QKtpczTYT0WfYEaytqFkjsxtH2L2KWhS89ZS0zukHxiS65p
# DATA FU0yjKbxfIGHXJVe6bHVSkkb5UJHoQthRiohfAMt9meSaLtC4+N5u95ghVRy0A1i2+705DTaqh2GB14Xc3W0zPiAtTeF/CZegid2
# DATA WajhWk9SDolauh28PaeDqhwsQSXuzt5ZOYqUQ1KsPTsYp9Q1nXBluyg9ojrpkOXG6fHLiqTu2NBbFs+qiS9nqAVergu1w+zulGGN
# DATA miElYauoCpHzYoouWc4SkLgI7VezZTQWZtZE9IlBoaqqEJK3hBxNy8ljnaKI0OZL4CkNXxT4KCanxO11PFkK0CCTikdDnVKggnwR
# DATA 8rGYk4JITpnjcZaWpgYCWG6SdITo4MktRpyyhsx6noaY3TcUMWyyyoJwlmaZ3RElKzywD5gjrFxlpfWS08uOBRZuHD6FQy9rH4U6
# DATA UuepY/qANzqrLNEFP5cvuzpZ1sunjondSaMr6w/YM/FCVAFBG7lFgAFNIMeIIhYTDC5QIBqdgJIKINYT4KpX83dNXOM8ZoflmvWb
# DATA CRXgoadZbKefIHVLnvCS+1BHXAZ3KieFTxDwkTbKtZvEfMBlFithZwJTNa8YCDk5JrEbidKoFAKOIqkAAqmOwAU4e4KPcmGuFNvb
# DATA oCrz0RE7Sdt2Kjl5CZ4SpByyYT/b0vkezOsiQzoohN1jr7LKzrazR3U0k91v+ET2HqnvJjLjKUaeqvO53DcHfQqwoCoCXKEiwkn7
# DATA 3lKqBCaQseBR0y6ewYrUEHYlFSWJ4CQCOaDOBy+AbY5TSRwpHkTFeIO5HMdB9kYuGgxyM9I8cviXV9CIoE75tUy+qkRi0lsBA95D
# DATA ow0sJ7TG2eK4VRPMZTjXKiZJjpwk3grwkUMIM6xKfFU8HGQjudEeN/OMwnCqNAF5XAuzIMxolL00xyWksxcq9UuVvEjx3JDitjZx
# DATA 8yETSQLDnA6AswA8vYaUGS+qshFBBqJrOuZLyWa0cKrvyoNMwk3XoUccWHguSTlkOapEBIwZYRyJDoUkSmnQfiWVwlsU7s/8RoeY
# DATA Z6ObH/sZ6pPo6D/VxyjJNJndaEFlDqpYLmAOX+m0D7DQCD1A7dq1n2mF3+TbzZQPcCle6Um8UkU0Gc0c4kLdImBDOpkzxGEFt7jO
# DATA 8AJ60DaVI2Fhxa6SiTZaDWVCJ+bkKD8rMmHIZtPwD/D86Ow18UvPwsYtHUHLLC+fdqowAIEuYcLgRxVYAFlMOYvGTgoSf7iwyh9B
# DATA 9V+CMX/g4Hc6szCubW0FJA8QVzBBbsRIwwAGElEuY2wGJglOhzP0xIwgd/0YaAif8shV05TNQ9HnCBcZjze0KQiDwuOJkypmIKfs
# DATA ABv0YO4ZBN+52Q3IYzNnen5ZnQrNLRXwxArvJK5IQx4DPEqwGIvYJTAsbTunRqLGQPl8po1IPU6CKexTH4oFxSal/GuPhVPhhCWr
# DATA nflTLhUrn2FBkhYdCaCRIUdaE4e4p1MZSSnBGcueQltfRVx01qhxbSuR6KaxRZTHJiaKkskJp4izjRLINi9Kt7HE6srMrYBNO6Ui
# DATA gs64PBHDakU+MupjOiOFGsVS/ScNn6c79K0OSR8oKkLARzGcfF5bYbPkdpFIMGToztwKVdunPq1qVW68mlK2CqBGO4uyr7MFbLEb
# DATA SVhZBb/xJxCwrJqmBW6XVbo8zdYjlZpkuk4n0ylZ9tGbKqVQAAII/+IAWCJbt7YBbwZ5nQw9ISaM1oVET95S0MFRbkUr311KQLL2
# DATA TprfTVWlBEmqtYRUzcFQK9lH6Um6NAZyuLlSmY3a/sxjax3J0440yGTF4gdRANBu1sicSCbsNzBZEHRuSp9xMPWBcmsmx41pfBRr
# DATA Gai+moKWU9vQfkWFEuYBjMk66cDGuB7Nk9G4WtpNmohFSHlh7nmguYAf2+WV7BIeaqfbMX5iIXOrzsjy0Z2Y/SDofgrg2fTaYVcN
# DATA dFB8YaVEkaqNGX1cBoyM5EKVbi5668zTpdo4rmm5kvMKm09+HPICsKFa8bTSyEFa8dyS0wsMi1Gh3uecAQKbfZhMXBS6B1HMeVWk
# DATA 14CPuFdNjpF07knnWLiItjVunKHECrmtQQcwISpOYOkk5PnFMmV8qLVb9yPSUoZzWQc6QSDk+RKs0JRw7hyZeRIKPQuF1oyWJqTe
# DATA oHkkcWbNxHt8JlLRKWFtYJjMMP8jGcfacDACTTgMdL2SXtSZT9YwK8bm8vLgmlT5cCEhP9Orxm7Lxq4n+RIAzlSbuAwUut8MX8Bn
# DATA S7vLdbZox5vZj4gvvb3QOSt1IlBjIgtKI0KlQegBaJo4l+V9zHLWhob6Ip+ZHjuSVIa5vdDW+letI1r+X4CuRBZkqutWYOUgp1yh
# DATA ivwbDdDJxUX9xfO2auSdm9IxG8xrFFVTAntf8NkrJ8Vf5Q7aYYsg5BIOuTNRIBg57UMBiZYBnkazk0SsM3q7kxC4ZcAJybp+x3LK
# DATA HXnaSR2W+ECgQk8Ak8qOfyQQ7VlgCTxYRIhYu6YMZdwHGkfW8WJUJiiK6ZTBsdNskT/zXnQTbYvkBmdP5w4LxnJOmC0+LgBj7Xph
# DATA 4nKqrGAR3Npd6DDTNV/4iBwjeekYJBOb6BEipgwOlnY8l7+hZFfUineVtJMGojg/T2+BlrFgKBCZSi2BV6hEkuY3K84FudEOR54q
# DATA 7pRZquyyjaiNhqocFa1q/YB9wbIiXHiExswWHCIgXctBqrsP0CUsRVQwZKCO6PDZwYQwNrhzT+NY+qKpcrU78dfQx4bmkYnKrLFm
# DATA b8dpdCSIR+HDhFx2yS4LxeqWiaziRhmRjRVzvikYg6oN5XexorHcxzieXTHN2DWniKut2qicFc0ZvCoPauIvz05Sujl0Q4gGQWHP
# DATA FVmvtcA24+CcD0xN1Q0wWwY3p+HiKpeeYyAc/r4r4SG2OKKTfuw4ocAjWAvAmiM2BBajyCNPmVGvMFSZpAtKvWcNC1Tl0QLhktN0
# DATA +bMCK8Nn9hQ0sa6ACRUYL/+cktjnuWqjcjhNi/d4OMQEp5ySLPY0cpwCQylT0TA5DqfjkbkD4yjk6VT2KrXZKVggpp9nj292K9YD
# DATA nqV3wUjiV6mVnsZnjQws3qMH141eoWeMNRBwd2NKF1Orm0BL4Z51Pq7Hq0/Zm/SdgjF48HGBbhAMal0pU92z1HJpbBh1ZCIUVZZG
# DATA wFI4i6VqMgWp6nEw4o2ImJlpz5VdmgzHMWlIdHai0aj5JzR2poqeTdhDmM7WVBJMTkHE3aS9rZQHX3QQxhXMVmk0p3qJegwj0aEr
# DATA Fjae7LRFZirjmeR/lTAgYMI+tKHW5d/k1ITTzpRmsREusSPka87PHgibOLKqQ4xs57LuuGrSh0YYx8KClaLWwLqg6GSlXv1aVfIB
# DATA y7dRoM5aa1KuQXWboGqrjyt7y0nFwzxZkOOPz/BKsCqPkqqHXhdR/1SkmKe6EiQKB1EZqpxqpHZ90aHTgrF5L3u225QmZIqLVGUZ
# DATA 09GaKTtm0hyUk9STJcrUqWw6YEXFdxBp7JLLqIlOJXXcARQEcGTmPh9CNDBbSldAngt9LB6r7s1GEdZ30txmnSu4OIa1xfBdElxB
# DATA gahQeFxqgfKjcCVlg3NGOO1u3tqmCAlXS3hADeHRZdqryALdVOqUIuZIM+ugOtFKRJFvac2dIrOHyZ1ygXjQNBbfE4fCkzn71uQM
# DATA FQbqUzFUuMApZQJRiQeyYimUWdaFzyaq5yXNl2qlm3d4vJt4EvDhQypTvhCPPbewKx9WkMmk/hqt8pqkbuccI5xowBqFLs8o9cE5
# DATA 03vFbJfmpQjDPmpN/S5nG+XUVSzsATDTebcR69uTJUD5RNbK9FBbRVClC9y0XXLne7pCNtWGxtxFdXI3evQIjs4TDzxTslcPkjse
# DATA oAUzRfzd4r7sSPDmOsSJjk8r/VQdhloxV5gDehRTk5hskkUxSHfFRkaMdSrZHqHUEEGRVeabTne45MDGcJLZvhZdQavc0iNUbV7k
# DATA PYEXLYf1KaQfCZ3QlhjZJpK2f0xqPVbd+3GeWFT5PO1/keiILhcjlUVRJChTP0davlTmsJKGvSXXtRTcZJ1LeVYYMD4kV3SO0HPf
# DATA ZLmjjVM79SLBo4sgYDiJmjUVFbj0pANzxkz8K6i7MjmMkvgmNkkRtOewAPUsWwScGMVqMkxyEjslOlGojtzUNgxA8TIzX7NOq9um
# DATA MFlqmMW5ULYVtBCbt7pkJNNRa4r+FfEgUgfs/Nw4E1O1qKSLVst0sRuVb6thU6LC04EKnKuqOWdbRku286SARigBn8FHaeC4qJmQ
# DATA xbmDxaLMWRB3CFb3yNFN8WR9/J5U1N08WmCgNayLMUtImKSzOzoBWlSojaNvXHIO5mZl8nBmdlXXIcny5grr0pkpMWUqArBGYAyb
# DATA XKqQ1llMOpCbErra6rAqHZkSr3mDWDw2pLIaoxdFkiFOHdqzkholwudJDGmAeqMkcpojf+QPU/cuMIAmAYQE4DS4G1POUWrCBTKC
# DATA UzdBSqYoH6qUqrvjxHhhKblKcfZ4+b5ZJ6uqItqaTRvnKnMR5Y9b2hvKuVql4z42+eSZPVXIXOYJ7qk1h53pRFZJpSlzHlsSyw0Q
# DATA Yp2nmaoNXGHBgUEGgIOO/3Gi5SQqGlpvUMkzz0TpUMeRM8UPKeZasH0lUIKwxeQRiLgqgRCoYWqePmTp4gTr2gvdVo1fvbnpvwxm
# DATA sFrNer3H2T7XurSp5dzT5ySosNlsoWN3YjxbyTNkDmMaYkL1AcWYNDddDLVLxqlmLekjwNe0YjyI3fxF7Vi345dqmlRqqdGs+Uep
# DATA f7YA7YIawlofU2Wxkv+Cr/lgrS1Xd46dEZFUzPLLyh6ksmoLqljCoQpLZzSAVlQ2GaYwREmoU+LVEEXBtDtVaQ2QiEIWx9U+oNXv
# DATA 6jACenxsFuMK9iyVA/zqAFeWjBejeTCJuVAOZ8wtVYpyHACqnIc6l4U+CZq6eU3EypLn3Xb0CIDA3QMq2JF3CiluiKglR52Jcqvz
# DATA axRFJw0XLHgs+6EsN1J89EFGredYuxXeAtYytkS9l0uIlPMhcjUT+/w02gYpaX2pc3mCgyVtclMoYTjD7cs5kipjzD20ZWrsNFo1
# DATA vOMrhfkdiY59YCqNP8Nca6N1rr5G5dvm6AneTRqip5FC1LF0YoTTGKyq4Wzd6pt0PF1Ow6p+P6MJjsxZ1OVi6ZT9R0PKSJ4+k0m2
# DATA mlV+vUInOughX+RlxW9WFdPUAkzNg5U75el2rh0pPGb6+DFpY0GRuqcLWetD8AHIKF2+S06VBrqohT7FLdcXSaGWQmCYEdt1bFef
# DATA e5foq32wXV+84VkXb6y4IkUlFFnXEUWO5s0ZH8rjoH0N35YgtaGTL0gzeS3SEsuULMXIlKbk3MMhecyF94ysuuGHzxiy2eCZoiim
# DATA DK5d/SJ3k4UcmSrOUafsD/v8hlP+g3LC9LnK5YItKvHazFUfuqCiBbp4C2nodO7Xzp1Se+oJKECe1EaeBCsEL3/pXHTlONxwrihP
# DATA gdyk0MELsOQiOSsWmLJrM+lLLuuybrYRP95T7l5ido6xQUQZ/KWajoACuzuPEID+A6lSiIWjpsks0cexJX3VXFKEmEVgOasUX4jw
# DATA 2BBeY+XJDS00BNAsaBpj0dlAvs0mOmSpKAzQw2VgSTdFuljA/JE8VIvJAqsp6nRBT58jkPRfZWzofHF+wT2yV4wwL4ewNdn9eODF
# DATA +NNZaxLVa272G0HD2fPEniwf4oorg8Slo5LxFKCeBnSmKtM5EPjOhUvzPA15hoaWkyq1ZcjourPuVuLhlUHxKDmZDMTwOlUhMNUX
# DATA uTk1mF4RmBapsy5pg7m0mEA7b+74Pj54Eqm77oYLLNbk5e+Se3wvYE9ybKOqi6m8uStl4rpzEwjdcL1BmZ1GZEWClJrFeKHe1RvK
# DATA w2TUl0NaWqXg65kgYq/EP2fn3FJNKMne9uwzH1apdhCo9huWeppT0vGUuiTEpwU5U6SPyt10SvrTpNRFk0TioDM75Insr1PThwOY
# DATA pL6S4wHI9L7YP933D878o2P/q93T092j86/9F8enPjzwT06PPz/dfVn1z4/p+/5PzvePzv2T/dOXB+fn+8/9z772dk9ODg/2dj87
# DATA 3PcPd7/Ce6F+srd/cu5/9cX+kX+M3X91cLbvn53v4gsHR/5XpwfnB0efU4d7xydfnx58/sW598Xx4fP9U7p+awNGpxf9k93T84P9
# DATA M4Tjy4Pn+zZM/truGYC95n91cP7F8atzDbx3/AI6+dr/8cHR86q/f0Ad7f/k5HT/7AwAgL4PXgLE+/Dw4Gjv8NVzgKXqfwY9HB2f
# DATA +4cHMDNodn5cRdSotqp3BAb6f7l/uvcFfN397ODwAPCFd4a9ODg/giEId7sM+d6rw91T7+TV6cnx2T4KU0QhdAIIPz04+7EPMxDE
# DATA /umrXd0RYBf6eLl7tLePY1lz9mCZcLr+18evUFrAvA+fO0hBRO37z/df7O+dH3y5X8WWMMzZq5f7gu+zc+jU2z089I/29wDe3dOv
# DATA /bP90y8P9ggPp/snuweniKW949NT7OX4CEmoW+OjBzqgdqjy3ZFdHCH17H+JtPHq6BCxcLr/p69gnkghvksh2Pfu56f7hGSLHryv
# DATA DgAoXDlNFD4TRZVegQeGKL4G8jr2Xx4/P3iBSyJEs3d89OX+12eejRHAsSHX3c+OESmfASAHBA9AgBjCNXu++3L38/0ziypwTE8u
# DATA Pa76Zyf7ewf4AZ4DLcLiHzKajs5grris8IN04u/C+mIPSJi8ht4r2ARIfEeKaGBs/M0GtmzGXiZI//D4DKnPe757vusTxPD3s31s
# DATA fbp/BIii/bW7t/fqFPYatsA3AJqzV7D7Do54NXC+tL0PTp97aoMRzb7YPTh8dZonOhz5GFCIXRLxWSvBLc4qVQ8X3z94AUPtfSHL
# DATA 5jvb+Gv/C1iKz/ah2e7zLw9oK8o4AOSB4ARmRz0IHpHyejU2IPHyD019Z0tHlIzUihxWp09CYbORQ8LmyIYu3MJ52uKEGMSi/YxS
# DATA LGjBh5e4qrLkxgvn5QNynGDuoXIY37IVtCBzj4wb1o6lp+BWHR7COqWjlM/84uGmN3QbROah33SQpSOskkBFo1n5QJU7uUlGFuwF
# DATA fjnH7FXJyM6ZMHMYxUWEOdae5QqR6ZQIrOoAYt4tbAvkR8tZeIPiF3wt1S5hgDP/ztWpg69Rih2BOir9Zzr8KFcTyc2RU/sOBq6k
# DATA TTdOSXhNgLyiQ6sZiOJUgneLLHdIuCphtWzOxaQww/OawjE6U1hCqsncc6+kZSUnVveS88UY1rXL1u3TOjiZmbMI55JKWMWM+0B8
# DATA yUYvVafitF6vUkcPyCTKgiFODOHVb4/1xaJzOYJDGWfW6Qu+dAbjlaoG++jOI2VKnOFW8Ue33jL1RF1k1+QMIqVaFdEjG2ctNFdX
# DATA jtiIxSsPpyn5NthJpQoeDRe6qC3OZojaJuDkh4hIeleVy7PmXsroJJl0O5gl8RADb4GuHSWxldqPchfN/xCL+/3I939Ir6fqFOaP
# DATA 0MRLMtU9wWEv8La+ZdpZ1mTuO7cye8m8OPj8FE03yJ6uiFeVSbJk8Jt8m5lXdo8KV5YtlNryvM309E1b1xiIUoe0lNkJ2wdWjs11
# DATA pWgh/1fK1jP7fmLuRznJDbsZenl9CXC5Sl3yjbp0FsdPM37kDnu6Nx1NXZUVaFOuTm93Ey0f7dtz6r8ZLLIxBxSNWTGx/8Pr+Xya
# DATA bW9s3N7e1q4mi1o6u9pQmUAbP6IjfBkZAk4FGqz1wtyRgiR8LTkV7EeX8CydYEkvvOAkmGJSE8xN52dY9RjDwFy0yJDybccPuCk9
# DATA fafjnUEUl/J2r5tP5ko6sgzRpWP4Vm/OzlQV74u94DOb8qCPeKBCHUzleMeMudeJXdWqQnHgr6mrvMhlxufk4iDKNAwcYwQmfhN7
# DATA OgoW6QRxvoKHC8rfZZY3XMp7SoE5uulJm3IkeUnBUDthEM/nkvVkzuuqC5ieEQ3o4wctZVjqAGu+yNzXOaQjGglTMSAuvcPMEvFk
# DATA m5sS1P1+8axCWXVo+8HW5OvXKAKJ1aC4GprihkYXWjPpFNbV7taNIC90boNLn0j0zvWSrMngD2Jx6n1EN0ADJrxHd8P3/vDvf5J/
# DATA YIMc7O3XxtHvcYw6/Ou22/QX/uX/Ntqthvosv/ea7d73/Pp3gYAFKlcw5L/T9f++vzt3Lk/XR7E87zQeTwKMBckJbT7qzEVE2R06
# DATA Sudz4L2YzT2JR3IOLEI5Tdlu5AOnXm5Ju5xEUuOKeMl6q1ZfxzDmM3PWRWnJfGkulZxgFUau7JCbLWsUuPjJjMXVa105C0XVYiqp
# DATA ai9hiGatrr19ckoN++f3YWxUTUEZnNNlQKaP9HYClvne/hEqKp+BwoY52OkoPD3fU+o3oUSVuQ/vTEk+BTQH0QBmk9Py1fmLk8Nn
# DATA EgShrEiQ/IC4jYm6A/NqJq7kc0xCWeckFD0Kmm10k4S6moru8kFMq0UD2fNKzZ8B3fYVs74CzWExqAESN2ZqTTYGQfgaOq8+3AoW
# DATA EhN6H2s2ocKiBU1+cn54toHLtY7okFgMnu+hWzHJuYsl+Jls5NDNgyPZ767Tu+XNWr1WryhUKwKrgX2VGfqiRd3bt8ovOCTHNBCj
# DATA 6fLvZP/jvZSYQFULf5r92/D/Zr3T67n8v1FvNjt/4P/fxb+Nj/3TBZUEVMXNwarkFApiTWDvUS3ZY76AUtf/uA7AxM2w6C/6rkI8
# DATA 3kUHDIC1frzhldAvw+eySs8oIXnuDzN/R+nJ5RKyiu1hVqqox+HsbgraZ74J/2yavfVPZkk2DvZGXJ+Fv/n39osbYCpvgBpL/KgP
# DATA Vj0Wztv44yk13QjpTdNjNIB3y+WKv/Mj/63nwz9M7uVP+I9byQ3p0PSIIndlHvjTGvcqYedPa9z7pzUwb5J5uVQrVS7ql/6nn/r1
# DATA iv+jHb/nf2p1jf+CKJiC5bFNbrDyE+cgL61Pr0qVGkNyclUpuz0L8OI6PJtj2to2pQiDTVCLJzc19DB/tnu23391eojFMd5s+83q
# DATA A32cg6WRLuYv8dK+bNtv1PuwXcHQAPGYe9TiR05f91VYPTBr4nHAs4VRy6vAqdSyGK2+kwANsBoYUOUSv1uqIDpL7O4r+fcVM8q9
# DATA v03sn25if6Z/FofmhNyQhnjKsqYVbnkPdvYclAyDRDSrb+m1/dksnZVLz4VZyqm8kSqRi9UY8FpG2jp3vj2Pkurdu6+UkeaoQPLe
# DATA dRy+pk4lXznjIfy3997GBisnSmRxADzyz/700FTmA+OeCkwEnEtKR0Eox5kr5ejaJtCZCrGy2gIvpTPQn46p4B45MMGcx1rGCV6E
# DATA Q6WdeW+TQDT15Z9hX3g6JsL7a325UssfJ6KycKYVp0GDXS5X2+hCKTXZbWaYl+pN3FSM9FKz3uzWtxqNZr0F5NOPZ0E/GKFd39c5
# DATA lX0qJV/attZJYCGkZovxtl9qbNVbUTDYbAbD1rDZ6DZbzXq7tdnp1XutTr252R32eo3GZrjZDQebg1a02YjrYXOrE2xFQVzvDUqG
# DATA ptTJWdU7EPeFQ9aldhj1msNoGPeiuFOH14NOtBV3wzBoNDeb4WazuzkMg+4g6G312pthfQAQdVr1eKvXCqNO1Cu526QUDoNOpxd2
# DATA B4OtYdyOhuHWVjMKWlFvs9FoDBu9oLEVdRvRsIWTaQ43W61Orwmz2Rw2g2YQdKz+LvnjfdW7V+wu41vbd/BowiJGpvcnZ8dHtYzY
# DATA A1BvmX6v+uV+1b8hpji/m8ZYNsPf2dnxSwMky3kJ+NhNbZ4yVwHmuQ2N1RBIP/YAzMNrIXnvv4CHsJWvg2anC8yL672WGSoeu1Kp
# DATA RclVnMGOv47f4AZS5ZnVvXtxdBiDFpgpWKfBHAe8uKyqADpQ1H1FSCQZ+tzQ/6M/0pNh2HBCXE23hA8/2p2BjlpLMvor0NAD6YBK
# DATA WkxC7AF4gTz7bIH+IniLP6hJOASKQF3kEI1QVy4B1GtCicBRMXwLPTplRikWL8W0YGpTw5LcephCnFxAE8DGRa1Ww2GqPn9nQDTD
# DATA i0dZ/CTgeCx+Tbgpv/bMu7dWZwSqgcKawb2D8o8Q5TxMyf/Lv/Q/op9rFOHIvgJVv1x6A9u+sV2CqclQ1IQHZ2wM7rB8zo4vmEdz
# DATA oSz9oCFU7oIZUEJG3W0rfBo07uTocRyEmh6rjnjcPTnpn+3vne6fazol4NahG5zA+k2jpGnVGSdMpujYzw31PObfk5tyKYizdRhx
# DATA /Socl2h1qjyrGlg2AVEfCNZGs6K6pRdBJs53wWo5D67KudaNZtVvblbcNRL8YPpXMC9fSCcylVwH+HJVjUPFisqVy4rZ4qXFfLiJ
# DATA 2Lz3guxuEuqa6X42CabZdTovK1apFp9xQTsbVwssN4zoDGo/+ItFPLs7DW5fTTDsVV472z/c3zvnln0K6rw4PX5peyr7LPtr0tlX
# DATA lNXC7fnJjlII1pyF4CKJOyTEz0CH4Pdr42BanhNvq5lBFfKsbTfFu8yBdi8uSkE0TiawVEQBff6GO6ykjdI+rA7m0GW6VcGjy0ub
# DATA MeD2IBBrsM3KOBpoi8RVcr82LisVSx8x+kO5BJAOR3KJMcawwztBuVE9DD7QYWDkLf4jNzvItFISIdywkLN5f7Hgb/gQIcHP81n6
# DATA 02DSVyWV8acbDD3rxvBRP7w0MohQhQMUdape6CObwR9m6Si238bZJVd92JZULg4UxwWeUV7GrDzhGdskYEkE++dkMsBIHGwlmz6W
# DATA SeAiDCYYp6E7QpJ4FGWXFieO8VwzMF3Cq8Pz+W1ZkB1f98JCh+kHhKhNTiBE+WvJ/8S88CzXpZLfhkJ0U9CMrYG2rSYMBz4XiBhd
# DATA zxxK/Ii6hknQtxzERCelVURIiXFYO5FbPdOZw8+E/Az85nTMAyyhJCwhxIsaJw/zBG5TyBR+0KBsBbPHd37Q9I9PMXvlMwxTRsjn
# DATA +tM0o/Q9IkjmIlV+p5JHvhprR+uFn9YMhVx+qoEB0cbUgp/0lInxhKQT1aypVYDh4rVh/Ogj2CrEoqN+MEeYWHrQt8uaKlJQDisV
# DATA d/lk6Bqm80tPZmD6McAfA3tkWlvo6bF11UqGYADtC4dKlzCVRLi+7vjLMxfaQs6AxMmfcB/An3yPGQVNY+wX9Rq1ZS+wXiF8l+lf
# DATA Vi7zL8LEHpQ//0GI7Qdv1RBmnUprpU/CT+C/ldpPU9BuStVS5Z5Jce0Hb4lI7tf+w9LsxYRCpqPYxmd3B5HFhXJsBpEPbAVBreQ8
# DATA BAWbMccVS/lX9I52FVrovcavfloT/gejoRZmnugHNbD6rkAJXEEZMjZV85mkip1mtv5aME1pJlPND1k0DT0VaQQC+wpBtvg3cTjr
# DATA 8aPUjEHeBUeoYw0SvFgEPI1vjRVEkTPW8hv33upvFipkI6F2USRbHWlasTY4pWiltxX8zwX/hHo6K9/WbznImCIvRJvDdkl0aTT8
# DATA Zcqnri4ruW4MLRd1JVIRFfJ9JRmXOr4IC3xMLn0XKE6oFDFI1ASlF/rS0OWTt4AEcmcQZyL3ecvMcHDcocJJqtrJyZPetiZ/77Le
# DATA QmFQcdQIUvHZVihSIFQP1vs1Hr5SxA9kNdGqI5OKOy7aP0JslLeG/Eevhy1yiredeD5H0QuWZEbo2VAyUmDmCAwi4PLZ6k2sO9PG
# DATA HZ7LLX5BGuQQZXpgmVK+YAOX7L9LclgYS9OiVg0d/AffuCzauQW/0cZj7D3OEUVGYlBFozwvKeFzaZt/km5FsPil/Ga7z1HsfbEB
# DATA nrPHMERbtg1wZdMGs6ubiybvH4A2BrPh6npeWtZax7Zr7lEdTbcmiQ42pHjKcN9MKBOujyU/uJJVHwOO8F1EaJ8d2n0z4lppWZga
# DATA 1yQ6eQrlZ4JXEWJ5Kt1R0bbBVjUXkIpRVb1l4mcdhXqvufN8ttT5Rxt/fhGs/2x3/c/q61v9y09+sFHDZFUy8FjKUjcWUlZREh5e
# DATA xAyrueVfzcsmM+IQhrt8223fqwFpGLUKldWD8I0txoMbGgcqUCeBXYQT8baZEIUEJQzqN9T7SOvm91r2F6NSUY/KnzPMavEbWOzs
# DATA DAiaXVDA4+FXLNvzArQN6/e8AWPZXEPoirr8dMl9AT1RTfPyxjezbyYbV7DpvllCrWKZ4vBVvQEoF/ShCkPg/6zOpKsZdnbJoo5L
# DATA YD3R/ymtc55PnOXFZcG6a9iMOZBf9FWSACvxTIyoBkFyfDspF7nlq0wCMO2ipxf48LJwGTSYPBZSfgHA9LCW893zPuFHS573D5ms
# DATA G7+x6X4xYbDsGyM0iRrS9z8p7JM89M98xAcaQ86OcaBC0n+mwyRuw7JGx0XjEmdcIlVa1NMlMbCsRpJCpxelNl0ATRXs1/sCjYfZ
# DATA ufbZ5WxIq1Ml7JT0yOZRupjXsDA+8P4vkXfQ4WqLOy+zkownbHVrhB1iyN18xUPpqJsWWXSvVxyZl8WVvVLYqek6sq5wNAlE5LGU
# DATA A/ax8TgQWCBZdR3WHQ67TINZFpfzHK6OXjLiVxZyciBpZ+tj6DvRagk5Z6pyoSe5nDBNHAOIfFU02ZKUGqO0bp0MsDR13ls5UaKv
# DATA smM/MSsiNQqrlmOKb6KuSahIR3GNfpIHVmTFCo5+6pvVJ5KSUCtTFb1ZG2OG61WMToMVbSUsqyOqxq9ftUiWafROHRvWPlVxGWOJ
# DATA FivNAavRYFmaGjq7dNDgTTLfw1SuHb/xDLTJmhT9l+wC1KEwY5fj6WVc3H/7/J8YE5IxdtwfBXdINtO77zb/p93sNDq5/J9mo976
# DATA Q/7Pd5L/+dHGIpttDJLJRjy58ad38+t00vLW1tZe8o10PpejNXTCJ/Ezy6AhhVAdFCGjBvfN8zR8jbWTYE/WoDtPlRGdXRHTU98x
# DATA mV19Hk7GyCvU159meIs2f04zLmmCY42SgSpKegJfVZOZ7jO7y9RHrLygPqNz0fPgIcVEQZsAfjhHZgtcsIw9lft95IH9PuqJdLU2
# DATA sC+AFjWzih4G7/wYS4UVOw/RGDG+ntt4HGDWJCWuZnEfmZPneVGMdXSn0zhSEWywajGX6rayray2JFMsUbUBKOWxZQUi6PgesEMO
# DATA /ILYLuOP0GOlsn2JXalgt69+p6tFrbgrrp1+iXR2EF3E5qnVapBGwDOXYbqQuaE+ZE2Nr0hHOy2RmO7l6p6xItVyz29Bdm37D3RP
# DATA XhZnjBp+y8oVx3bmafFCqLVBmsjK7JFcWhAdREJyrUVxPMUP0rqiY0bqDrREmeeSuMQ/Y2DwLUgFGh1AMtOTBhcl2INEgiV0RMk8
# DATA Cx7a0wb0mSdUQESAoAW8uHSs5Rt0bcVWKwaQf0b4Li4tsApWhxrK8pCo5F+4G4z0A+VwmsgkKm0vKa3c+qLE2Uj2LPNPrCk6MyDd
# DATA HOAvixOcoq1ZDKJ5npVysH/fPxNc0A32WOVLzhxyskXGBYExo4gYS/ZMMqujOBwFM6uMwyAepbe1JVeuygpxsMlekCVEPkzqhMuS
# DATA XkN6tF1ogfA2L+WpxPk5j7whlZdOF9OnYM6ZmEXG1MEqCv7XmN23nZkhanvTGZouhvgxwi5FMS4pA2wReYQ56rN+Op1L3+5EFB3b
# DATA zS4vVGcFBL+iYX6ijtdPWBfo3SCaQGlV80rISytipwydkQzGzkpTWu71ddBH+cNfLJIYDCLJVK0oVkwZfFG2zNQvbTBQNNdGaRAh
# DATA xywYDfCKRxNgpI+hMxCeDLDehlGZvbaST0x2CecKYlAL9+bOUTqJZVpDKYZPLeVEvLxm4BwFsEl5+vKQ12uPiF3IgH45pJYlEoNv
# DATA 722CcEHg4zDUmF+EqdZ4kjWRGjVpylzPfX0771QiL6Ox1pDhoEPzaSPU8KQg6FX9KJnhApYqy1EU/+Mn9iXxQw4eUmcqYbla3O/F
# DATA GIsec798YJNfk6O5Cyp2nsf8S/xdhMrlpY3nYCLZdUorYZ/eKrWEn4pe4rAnQmJuBwqJns8E2fL9BVhtSuajKd1XUrmMWllV32rK
# DATA icw7jc269BuBaU4HhXa4jtc4hT2Cqm8ZYZL21PL2ms7k5xv9UHdhcR9npzIEq/YobCICzt2rRFRUMxT1kg/dkMT+AIa8kgA/owYp
# DATA HRNV43cen4/NjEblUCgBKw3YO+t0MZmQB4ut6BWtvoiD0fza/gWbLHBHong6ost9StfU6k5WPCT6EqgK11se5snsWwBBKQkTNf5j
# DATA ww9mcfDa5Izj4mcjUBDLTWHcAZaF/RIpVtwle7tHx0cHe7uH/cPdr49fnfePjs/7p/u7z78uKUYpB577iwkWzSrP0nReNcffbL5p
# DATA sUiyw1AZAdtDXqpdjdJBWb+Ie2j941LFFYN8F1QNaziQ/VWGL3EWBtPYvImkPiutfxO9bbTv4c8nJU67rbGPWEavJVk/uxvjUe5y
# DATA hS/gnOsHwLj4xwekQOURpil4wdMeMDt/A9M8w9eLabYBVIDXnKyzF6MEjzR4+bfFpKuNXyNI4zSKd+ppD08y8INsB3kHCiQwb/rp
# DATA a/pacQhLOuJoRV4PMkCqdsjJKGpUVr+o6Mg6OrLQMK3hf9pgb17Hby62N63wNc0D4LJez5OJKHRCJ1QAxMaqLUvBFN8V+NgPLglh
# DATA qs403bxCN8eYQslUEwWMvRtLkSabnugbF4LXw1jNkminyG6HYdJyiX8m/TN/kK+kNRHzOp8qAMWVjiTha3gqZsXrluaytPMOjr7c
# DATA PTx43t87fnlyfLR/dC6jWd6NHfIplAle4KB0kzNoWKVLDZdpXEju7mMi+odAenV0tvtiv/98/+Tw+OuXK0Cy+syhGGuVRgGHzyiu
# DATA XcQJbJBgZQkmlAAF9kXZZQQl0Ry+qc3UYWDkAZv35/Df7v2fISf4pobCx+EHRYaLYhGS9uWX9oIoukMVpDaga/7W6f7O9ZvppFTU
# DATA gb5kconPcAUN/hX7K1cubW3W4GhJqcV94VnCgnrBpYd9CFs/S34W+z/yN/2P/Ua92VZ/bAybzh9c5cP9z3f3vga6O3px8Hn//PgY
# DATA WP/p5/sltVHUTsVYs1HqeRfoZ0lGALPMNr+LknOFd37MOD2OqPdSCwagYbzp2RBEWXFPfg3Iu1KbkagofcyrmRMR3IOD9pwQXkXY
# DATA p/ufH5ydn35tramBtYamEKgq4lMjBabMY1W4fcDnmzFvRSk+thvJdOXar+i0JEtBvEQUmmNfjMUxXprgOtsCuUk5qiZ1aXGwLH4h
# DATA 6nOhqc+AU7oY+xbpfZejwArwaQmzq3mK3/f3eAhzJ1UyEVToQM08TWv+LjPuiGs5YaWYbC4lTYKJ9KW8Q1UfvTKsrlcls5ov8EIf
# DATA AFc/ta54yuYpGqrat+GZfGxLdbVdm8w1K6S6CpjIpD+mJFZlhsGzSbpOBWGmeGVurH8DONcJEQuVjbu+ztm++JnJkoDQ1a7yiq/x
# DATA xlkOH2kTLcbTrKxfBfE+wTI4/SALk2SHrAN+lT1QfWWfvaXVk1MtsBWsr7gfVBm3snhMLb69YblPi3IijfcoJxwd0rpfAkolDThD
# DATA EVt1HWSawZLEvEomb8jwK1UqBSqj6d7Z+C5fXc2ElzxBT2Kly9tmmY+cHb863dtfxToNT9Hr/ckOhWpBrxLNKYj68/jNvAyPU9Rn
# DATA djC4ur4pPUzxgvQZpTpdzNPXsZSNpU/EYTCKF6HVMyuVShd//k22Vnp7/6x6+Ql8rVoDsyv2Y3IY8evQT+nT3PcL850ZNG1HGv0h
# DATA G3uF++PJ9jfCZvV/jp7aqrhpLY+tAxIg8sL2fGV5oCx3t95XD3q8vaJd8ASX9O/khb4UfUoQIFbHKocnz32JnJHoV7gtl4wUs1/x
# DATA ZPkyQ6jklDhrGPXaDu/MdKbLjbCvQ0yXrGDj5LweS56PJ6iL1mO1gzWkSglnKfSAfvaQdacbOSuxojOjLcrQZqs9MDyqcRJHrMnf
# DATA EEWTOSqKu72i5o1fBLnEBVYm/RSQSllDCFuitqE5Dv+iHVeVD1dHeZXFqrKY9UzsIDF6S5ZPwKJn/bZ82KA3Xa4+KzJfyvK7Mmst
# DATA dj+z7Zmn6n6f7e79+NVJ/2T3/ItSJQdegfW9wt6W9uE1tC1TU1ENtZmt51kusTW7zqpAoXHtvLwEhYjGhI8sXrwt0Um1bXthVfLe
# DATA tgoF1yhozL/ykuddqCUcQPVihCL+6v+RDwP3evcrdqK43WUkzulRMwcFHnSwBCuHKhvsraVgbhMNGv6Dihm7fLd5hvcVYfc3bDZc
# DATA qvIXLm/kbRzTpXcA28+SadnAV+WuVigAeQpbiTH/ox0e4UKh9/IpyoFoBVh98vP95/3nr04Pjj7v757ufXHwZV5FKPCj2F4itzHh
# DATA RJknhkuxh9//DDjKviptsIwsZlZYnhNYHPVUKRQoNHbBZntQtyIrvQh+NTeXpxLOmKlgxlK59O7/ff83737x/q/e/+27X/rv/vnd
# DATA b9799t2v3v2KP/76/X+EL//1/c/f/xW0+d/4wW/f/RK+/vLdr+HvX+Pf93/LCVhIXsoj5USpVL1GibCP4mCymPaNsZZ3aDrBnqW8
# DATA CvTrZL7O8kDrkPk06c2ZoVxX/XWdRQ5/pATmJRsYGYjyy9Usc2MVQX97C3hJsXa74nkVGscsUezZo5b29uOP2c61nGvbRd6x+5z1
# DATA TLik1TBK2uWDPgkeOo4nSzY51x1W5oxrRlgWzmJCehzm4LPZbbmnKfeQPW9mInjCpVDOFSpfmv35Oyavp8Cblze5lXNPv04KaTx5
# DATA mkP6MQ9sxUr1iCfkFdAjKWfuBE3dEdhJ+d1hkoIedYl+K+/nag+uOI5W7BUnrGBvGKaEHb/IreMtU4RZ6oqz1L4iqgLCeWieen4U
# DATA WDk4OjvfPTzcfy7AUVh9jjdgPeTsraopa2ge3xUwK+gclXfufvvbU8kHxH+WM8KgVwseMRkQszQl9I6NokLX9bcJAmFfJH7MbL/v
# DATA 77/B05XJnKobzSbBaEOqIRplhPNq6HKcZMSXurDM/fZIK0IADiDT1fEnXp0lDGAzo5tF8Y1CmfvrE5z5JsBnqb6Jk/5AVGhnPwgN
# DATA qnyCS2aNAqqjI1i98GMHGw+7oTne+PwAr/44Pv0aNkf/1dm+gbBoPLpbXKPs0YCGmfw5+ml4E+oRldNFMixAdoVWgNXydeOxu6cl
# DATA cFSelpyRRzCLucGdygNAV9/vPqR0BgzKtyYmg97bVKlQgLeQxpOyfCUOiN8NYDQmmrXLW7R0sbv+Z8H6z/AEmPnYr61fvq1XG83e
# DATA fakq+W4z7bRRCpI1wFOExsnp8Z/AEgLF4D0wZiUp337HL3AD82MK7RQnKEjWw+/NV+zkNKGuYuP0h6y+MHxFTqtHonas1eGlLBo1
# DATA fM+O2k0cRN3J5ZfyeFVbCnFzKflgpX0yo1vV8MJ1FV9y2GcmLAFlNVPmuqJMYHUl0e3yXeBZ7bsTvNeB+lkxwkVd26KY5IEDOk7n
# DATA KtO6QbJKvSXN5bGMkUvRHDjmkO/b7ZjW1HYMcSeyo8k3spwhUGL/AKUHkGPAzYpY7Srg9x/JFqgUmOkCiaU2SaRTGevWPln1plo9
# DATA 90X+9vCbWBzQeAXQqhKHACZ5Yz2fVL4LcWHxHVmMbYVRdHbwilBb+iROA3WahotceMUxjTwJLdtgAry9SVg2sqfUM9FjGe5C+dXw
# DATA 6GCAvsj+POVsd6Tdcs7nX6k+5HRR0bbn8TCge9fAZh/hNQK6mCH+MlOlUfEooTn2wA4Rug6lthRQURObxIv5LBj11QRVfxnP8oL0
# DATA z6m4I1fizQ4w/j4xsYqWyMWTo0ENR8UKQM/u+prjW1ShsPKEuPP278nklnRDf9ma1k0mgKa+aldwPsPmwkqymFc+2ikKEOTQUrxm
# DATA ZH/TopmAoXLKWc57KQMkVrtxe4iiDOusrBqLC8gxwXVj3Cw7+XICGTc6S1RJbsQvrTrmDloS1EZDTm10USAPXc+bAtba4aB+S5v8
# DATA I4ULJ7hhiwZNi9tLHj9fWWMSIy10UxYDrp2GiwlTn1EInH3yoMitsiJgU9ltv0hpEqlbWVoV9cKjqpJkdLt+F+LZeSfGUseLqdas
# DATA wETL9JfBIhlF/G264KxUqvisG1CmLlKGjOSMLlLkqaNHWo0LY1DumN4/GK6PZVTXn2syZd3cXwNF4WvLoVfuZ5lQpFJEWbe+UFbE
# DATA ZaEFcfGQ9XDpLWdPyeHVHUsP4jP4RadMJM9nJTD7kxuGBIOrwLmkvRrlweY2Si5KB1gfnH105m35sfgAS6EXny4wPO3TzYsH518r
# DATA j35BJhjwib4Eh30NeFmye44wWgOSTr4+j/FWY0nxkWR1m1+siJNbMXKOI/N4BcAg+fyuwDwWtX86NOzw0QB9tGPD99TFeH6892NY
# DATA iS+PD1+93H/Kgihl3NjYePD7TJFy8biWjSGzJ9PDJqyo5J5dUxKzap9OcqSrMjgKpYCoHqoXz13GD5P82p/DfdnnFbRqs3xHRbZR
# DATA KpAwj8Q7EjpxPr8rID2AWeZGUsokGat3ymZelaKgRrE40x1XLbwUL7sG4SOGoXitc4qLimvotwvTRVdIXgrCgUa0/cgkVsPvtmOY
# DATA qv6S9HWaydl4JaMdmf5wSJDSbm7yEtjRvvKCsVAr+HC1jOPYVH9g+6F6a/6D6kvRsuuXH9CbnEGKl9FW4qp+GY2UKpZkiSuOSle8
# DATA qR/RxLhPq8ull12tFK2mggR/paU+nOivW61QX38X5pWjVpeHLVnJTgqBu+u2fw+Kr9o8lh/jKXrnss6ptMgP1PQ+WOf87vTNohNm
# DATA Sw1NbN6op/mgUnEURDMidSbJe1LUyG4s0RLpyfPwpsE+yY9+n9SMfh/leL8vx7ipasOMDrVwBYfa7uxqgaGcE3pSjmItwnb6feAl
# DATA /X7FehODnv1AXikDIhE8LLQLis3OCbFruf0ksjxqK961z5CE1ykieefiKcdDLh/uljMV1k1+VUA19XZKVPCpj8UKlXt3RoWjpSP6
# DATA g12pJEeHwxNDucpqKhFCus/R6HKWBL3Eq8jv60Cct1oW6lIFJp78hH7sBJH/590v3v39u9+8/9/f/erdf8O8kF9gxsi7//7uN+/+
# DATA Kyd+SNnM5eMxIgzLRqGs+sdn8uHH8R19WvKsn93BhMf7b/AA6rv/791vYey/ev937/5RYPgHGPzX8PeX/vv/CB//G0HyDz7mo/jv
# DATA /gl++QdMUHn/f1CKym9q/rv/+/1fYQv69T8D7NDst/AT9QRff/3+b3Fe/z9lufwaZ/bMf/er93+NA7/77+//87t/ev9z6OtfKENG
# DATA Dfn+b2VATJ35T9TXr+DTz9//n+//5v1fv/+7GtDF/4T1X67j0ZRE/mSO18uShvgd3//YbTW7ufo/jV678Yf6P9/FPyxQtkaebEnH
# DATA W9v216KwGwSdzU6z0emE7VbY6IXtsNXthPXhZqM+7NS3Gr1W3A7iVnur2+m1us1WsNltBvV2q97c6sZrmP+4Rk7jNXVRz5rcp7hm
# DATA bu5Zo2qK8EOrtdnbVDmTawaOdg8GGkZADcEgCuphNOy2okFc3+oF3WGzAW9thZ1Oa6sTDeu9dm/Qinv1uNGNB0GrOwyizpq6/Yb6
# DATA 1VedFoHQ22oVANCN40bQCoI4HESbg95gM4g2e3E06DabW2Gj2xk0oqgdNBrdRqOBpayCqNluBe1hWA+7m9Fm5AJg37VXBMNmp9cp
# DATA ACLuDXrtdtCEUTZ7g6142Am63XAraAL6Q5hw1G52WoPhYBgF4ebWZj0KtsLN1tZW0B602o2tQQ6IgoJfRcA0erAHi1ASbXbqjbjb
# DATA HAxhUVq99qAbdeNuq9NutYd4yVJUD4b1JuCstdUARDSHgKs4ajRarV48DEMXGmY//QFdsbkKkkankDq2WkAZW/VWO46A9jqdQa/e
# DATA jjYbLUBTsxs0wuZma9hrdjcH3W4QtToxYKbd7LajrV6vsRVGLRcSuueuL0J4BSTtrU4RSuqdRgtm36w3N4OtzTCADRN043a30e3B
# DATA knSG8dZWuwv4aQ6aAGrYjgd12GHxVr0NywV0VQBItgKCrW4hiURhXA8Hza3OMBwGYWszgK262QVa6G0O6vVed9BoxINh2Ok2o3o9
# DATA 2KxvAqmG9V5vMOj1tjphbqOAqgwg0HHRYijwDq1mARiwIM1gGG/C80Ejbm5hHbdB0G3WYccMW8A1NlutRnsYwTaCFQujoAHbGRAQ
# DATA duvdqFnfzIMx+9kgmKyiinajXQRDM+oMW4MBDNvphvX6FmB/2Gz3msMQOFe7PdzshHEv6NV7W1vD4XCwFWw1t3qb7c0WrFi92W26
# DATA MNDte0PQcm7Bjl6FjXan1y3iXq0hsClgSLBpW0EdKDRqDztbjUF70IvqYXOAlDiApQnr7V59M2wHtLeHw0a93QmHwwJIMrC6VkLR
# DATA 2CwizhiWuDPsbg1aUdTrhZ0t4Ny9YbsHnB22T2PQ624NG0EDOEijg6w1Hm7W6+EmcPcWMNygvQKKfgjMbJRerYAGKG2rkFIb3cFw
# DATA a9jpxPUgigeA997m5gD4ZtQK60F30N6KQeYADxlEdSDVrXiz22vXu0EH8BQGcaPugkMKf1+SMpP53ap92+4UMZBoK2oAYwgb8D/Y
# DATA n23Ymu240wYKBqFW78SNCHjrcKvRiXtRGEXNxma81a4DEfeajXgrysGiTOMVG7fTbBXBACuxNQgAz8MGDAT/NgE5LcR92IbdFMPe
# DATA BRYbRVvAaaNoM46HXaAhEAnDrUFnq56DgauX9kmer8JFo4hKYDe0O8DGtsKw04rDrS6w9kY93my0YWfU2+1w0Al7w61mtwMEDTt1
# DATA 2NqMga+3wh7eRJfnpbbZtUrYtWF1C5l6E4VsDAOHQbcVBs1W2N1qRwGwyl43irc6sG+7IN/bXdgvLRB2XeB8cTNC5ISNzmpA+uYe
# DATA yxWoAaZQRLJb9UZQj4PNzUYwaLcbzU3gto2o04AftjqDsAEYARIdoGYEilIQDuvdsAsqSBP4O1LxAyBFKZrYK0mmVcTgGu2tegfQ
# DATA EQ9CoN9uBGK42QiGLRA2YbMx6ALatoCfAnQgqbsNYHwIddxu9JrAgwYPLJUpYLiK57bqnSI1CbgHbI4mMq44aAdANT2Ubb1ocxP+
# DATA Wwcu2456wwDUm7jXCKL2ZmdrsAnLGQ4BX4Ng8ABI0weEIeocnUJ5DP/XimAz9YI27OzNIAaVabAZxZ1uB4i5NYyaA4Cq2alHrW40
# DATA gL0WwZ4Kgjpos8Ow64IzH60Uxu3NIr4fNbZ6QBQgb0G2DhrNDpBNGIatOBqCWOrVw+EmyEMgkGE7asbBYGsrgpYtkMiDbr3XytHL
# DATA Ynjbv1oEs2gVpwVyKFLThi2QrrBlOyFsoqAx7GyCyhME3UYIPL8+BDYSbkZbAFWz3QCFLtwCVTrc7DRgX3XqeZ2EnUTrsBYP6ASg
# DATA gRctxhYsMSwGjBUGQ5A5QQc4RnPYaW4FwDxa3QCw0hyEwOY3gbUCBcegqvWixhBIJIqVTuAJMGt8sxMSI3294Yt3iQprzVpjEzjA
# DATA vfe9P/z7IPvfKOD/Bvd/d0E7y9v/oNv9wf7/t63/+xnWiggmvjp0MZOENyn/i6WDkvF4QRpH1U+HQ6qRxvTkhyneI/hQ3V++nlN9
# DATA i2ezSaq+XP0smarPeNHNKBmor0n6uxcHvl7Mk5GuDxzM0E+hv8bjqf2dSwZjfsLp7t453npR5DAreS+Oj8/3TzE5o/TN5Pv+6f7L
# DATA o929V2fn/S/2D0/2T8/6Xza+gWb7R8+pzfd9+NRf1Wr3aO+L41O60ZxctXhCbDZYK386rvw5t+x/9uro+eF+/+yLXWCzOyX7FpDS
# DATA D9Yq3ouDw/0zTEcp5Td4ifM8RVXFb7ZbIu80L/rNURPsy4tLxmLDd7QhS7dHjtSnnCzRLS3bW7nwbcvLGSin5y5BOLVGXq0DLj3V
# DATA 6hihpcBRgr871jFNyJLQfKflklGiJyQGnPPdMqXwd/GT4UftsSpVvJe7P+mf7n6FpeW7bhENeoQLDs+auUe5k2VRGRdb1TXEytxR
# DATA HAIcZacihkSG6Lm64mTAl5tUicB1mTq5rcTqVN6VbVuTI77UADOq1WW58r5I7/7rWN22vO2tLEpXolpT6j/lT7fXrdMP+P2itn5p
# DATA /1T5uPJpScVIHzzjIPcXCPMSqHRxJszX7+MNCbG6zkMSNTHsM6erI8uldXWIhnIvhgkfEZsvprB5scY4hlYwwiulF7EeUZIBOrCe
# DATA I1eOKTe4TlHFe6j6gDq7aaBRpTtrJd21s44MA95Jk/DRsZn9Ct76i7gepOmobDqFX62Z6FLZQCq06QSdLBF2bALjx2oVeYeGmNJU
# DATA Zh5Z8X/kNx5ajOf6Zj5ZjmGazuOZOaMkvBaLjkycMBt9rUp7X86Ty1Rl8HzZQ25biycRZ+8AW340x/jA3M5UBKFaKBKHyUQeXmyv
# DATA 46ke7P+SQcLnRSWUEawyPrSzilBkPN893/VLUkHR3hj4cG9374t935YDtEHU91bznvYC9lupPOVk/atJ/GbK94Y4s/TlqiKzHjgv
# DATA Flm6Ug4TAWUWPrjWL+VCRqNjyFjBJAQFwuVHvJwzvDx8WmY25H/C/EjoU0Hs0Ki8nYPQIuXKRV2WpDxYK61VLhqXmi1ScSjN7nRC
# DATA ywMDgECBborF9BrBWy8Bd+628TMMV7V3lamTHKjqKePgTTJejHcUkzcc8tGCm/mj5cv4/4KxTacdsGIY5qQsRsGMajqYM/7WoXOk
# DATA Rh4gncK6l4D4Kn6QYbM4GJux6Aq8HfmZTiGUZSbQZ8OhHRIOwBXk+RPgpVpn8zT1R5hp41JJXtbp6xa4TkZ5FliXLODw+AOM3mr2
# DATA uptPwZV0tDS+zNg654Y96+POsYhJ3BNvS2zF0h3aImyqWMXfhOFKulbHPV1XCq9eqLcuH91XrybZYjqlbFS1oxTcpcq/voRl6NRM
# DATA Lr+9rC2GytFu1WgOsj5oSBZadOG4W+2FO2asOyV7rNJT9FRVnpL9hmtLCrc+VcglUdTRTvmGNPYwmHm5wlZUqeK5qXJKBeBTOUtp
# DATA Y8VIxNUzJ0TXL2GN4afp3V+Chl/5S1E6/5I1zm9A5azI0dEniEMHuwgU1cxZkrUWFrlYhUYioozUFtkcegeQc4l3wON0gT2Y6jEf
# DATA CrfKmXXhxuSkMnfMsGBOdibnDucKrrr/Q99phHSgGPYHwoGF8sxuyBZjd3hHB2QCUHU7kMLESngCH2PaWsVFcStYsogrxUtCGbC1
# DATA qpQlk7KJjhx8i6u/zSKMTs/r6kx8WkcXOaOz5XKA522x2SOXjUna43KVHvsMkMPh9Ta+V5aG3FdXFiWRJmFXLhL27fSiK/6y1UKS
# DATA AusUuWoG8WdukVcQqHkRv3qYD7gOF8STwxD8KOUiargPSo6IEVbz0Y4WOBoTD59nXtb2+GLxFazH6XmZBenLL21xTK35yEplqd68
# DATA 3H+JkLv0biF3qU1xpajVJK+uZhzjfaWAO+ui0xXEr6/bWyIbYF/mPIdM/QEiM8Wj9UsFybdLHeAmsl6BTaB8UVXWWCpVe4NaTWn0
# DATA Sr44hpRCNDCsqH9mjnTLSuIe/fhjmbmCYRvHuF9efn0O0QXdOX4nKdOcXk+LXbZoRa11Jd9eVYHrIqii9Y8HcRTltH5Lqc7ZjXJm
# DATA PGc75ivwPWBEVkF/BRvBtujEGMZBI3LwlfieSzS3LnrblwUGoWME0jZYbfI5ypEaRpQL+YrMv7uquOpqoaNwVyB9fpbISXz21NYG
# DATA 3bZYRTJkVZOrla9L9gE6cGufw3/w+DLt+3Tw050krX2G63xwXOa+K4WWA5BUznBQrq+84SCa+xNk3r47zWxJ7CkVUM4s0yzENcyG
# DATA TsEkcHg+XbBTmm2zGSQZ2AaWMWKYXEGq4iBQsfxYXmKD8oB0xdZjXO0c5gDi6i6/iFnOEcGdkojk7gtdDvwMzEap9KtfrEnpXu1l
# DATA NE+U6GXsYY2RjZIZp6Yrj3zzTf7np3kg8JrxJRIVPJbyJ11QuFgjXFooj9+Qr55mxk0qTFnqho7bvjbrdkSrmqbTsuJzlVXcXb/m
# DATA sHl1VdPyc61STaJ4ViRTwgCElF0N7zGRki7m0wWdGzCEWXmEhvkdRbq3Kyi3UAbICcfHREHeqzUZpnzQiIA5D2YH8Et5WZ/DhkRv
# DATA Vf6IEKqPGLHwdxxtoeqDIGi34U/RsRzM7qclx/erNoJc6WLxbc3p+LcyMTK0ymZxlpUZb7iBSeXGigoE1U5dV9QWocGCQldtw0V9
# DATA zD571HVHvXyoVUMv+Tl7TMD8hCNR7DmkgijYuCZTV64v7WLLvykizogpvJGXUXmRAH2/2ab/Iteu1y9VN2y/0AM8AhVMrmL0jtuS
# DATA rIovuPUkLWkOHSkoMIim9DSuX85RLrFTqL29l1Z5q7WjWpl25pYFXbBCeyg39KcaOhC4wAbrLxXNTih2J/aP83apQINTZJIzYLQ7
# DATA BfVd3dOX+6dnB8dHamCu7FFjn+hTXH3SqxQS42iG+q3ArNByMWfUWdbcB5lwLib47qCnGHFPYYW2m9h+qkgEb9amShvqPJNTBXTF
# DATA AjuEQ2Royqo4q/5dY4ocToIYWb+nkolt72pXJCbUGG/ktuo075bcXmnqujWPdaFhwcfb0lIHmomLrbft8Pb7BwWQ4/qq3N9bG69s
# DATA 3faAk6zSOxhiVPc6IfuZzHea+lJ3xfOkHPKSC0Ct/xNd/Ja7QPesvf2WTcKnti0DyHr2MOuoOK8RnOpGSGqttgj7C0R29JktshRT
# DATA PhvDq8S3sII/KfK2jE3VuUbTE8xfupGNyxzNygYq6443ijN/86Ze50iXabOiDtATRaA5qaYuTtL9sgn8wNVfoimBfdzpyOk+ZeCa
# DATA bgBx1rp7jxXGWToBbhoXhXRW1l98Mhqu4kmsLrvxcreuLvsc9EHqB90Nqvyk62lQZwD1uT/7MGDBGUAuwXUCKlY8u+FCW1GAGSGR
# DATA BXTNl0pxPiWOZLBL7+SqG6qHmetNkpRwhz3zJYeBrmAAeEHXhaUaUhHNuclhMiRSKyhflF/rsu0TfLh+nOh7q0khxlyjgDgMlQNT
# DATA SUhImfgZw/LD5M1OqSYG3jpGQZLZjrWBKqsp63d05uia4wZOkUcOE1J8+ynvaSdOu+22101NtX+15R4snZBm+uy96qG4aIfQppAm
# DATA 2j0xfii8qZme1CgzTTmN3tK32v7+Tw7OYEvINxDh+y9Pzr++f6DEytKT7/u7E7pryQp+4/VN08VglGTXtA0ylPVmD6j7Ra+TrKC7
# DATA 6SwNwUrBw/hUPmQOWyZeAFPgK/18FVxSiR1Y/EHS9Ipm/7swo4cZElCKOu5ewJu4HgrhvuiC6H9dVlVYHwMnr+lwdYEEp1keTeaJ
# DATA 3F5h7lH5yOYk1u8KufpNpGensozZ/k/GufhQlHcPSANZqGTaFVSC4eTI2mw8n8XWZrJ9Da7qsdKTIURCG9553fHg2mlK9IIO14Np
# DATA Wfm9FB5Ip4rW7NIBaB1QPTWMEZSqWu96pGBAvobBg40JS09uLcHfJzdHmvoweHhBlps/UtpAVTPQiKRqEYRAQ5Zkbem6A6JGj4pf
# DATA ZZxb7zrG/FIndsEDLlmgtF5qKmlCloGmqx6wvspfLI2YQWK1uPJ4IQymzf9FzhjkU2+/+/z/RqPT7C3l/ze6f8j//y7+ra2tncZY
# DATA ocrPFlO6sCaOrMrInMMttawDdApgQmgEjUNUNoaLkX037QPp/pSu/wFJ+ouB6DP6lzv9EX2unne6f3J8dnB+fHpAme58IElKwKC/
# DATA 4eo6nNWSdGOUzudg0m+YC2x1mZiln/LXNq3uY7myjNNfweN836MUNLAiqPIPCm5x4c64zM3Dc1WVcJZ/yQ9Dv0PP9x7fuEhItfB5
# DATA PZ9Ps+2NjSvQRRYD9Irr4U5zk7h3JmvAfFIXDMe9d/By93OsP5g7ByF+pO2L+vpWsD7k5J+K93x/9/nhwRHmwFMMVwVapmmWUDUl
# DATA fWuCyf4r/XHJuVZuKRpsLruWfOk/LlHwVxVCz7eaSbNt3UyBATssGPWxJHeZtxSmk6dzyrhYvulFl/Cx7jWi1xBcft8KJ+g0bYwC
# DATA 4UMuGHkQ8U2N+biDwqsVfTBdkBpq9ch3FzCcj9yE49y4WrYAOYVFOA+uMlNB9JOl58/JmjZNvOV7FK03nng9Qzq7osCXuVaixp3I
# DATA RZZW7eFb9J5ewBSkWNvQvW+Qiz3atEQ16mwWdKEXcakgK/ra5fIGpwtHueftyDMwdz7KVrQ6r1zaCwqA54stX11R0TcZKWGndB54
# DATA a5Z0kIs3g7ln8T7nTyEZgaYDmqVkNeFIdGWwNSs/GGUpUztZoJm4xOD3JMjirJbrdfcmBXswyF5jz8+p+CB6brgDPHtG70FH/k8x
# DATA Q5l/j7DjeDR0OytewcK5cQK9iw95WoC9y4LiWqqCpbVxMLUeT8Ik4byGYg7dzXjlc6Vie8ZGOvanKGt7xQ2ghWtfdOvnSnguzJdL
# DATA N5rGL6kjPIT28seoBFdJTPdZFc7l9qHWy7c+tOoIp2a4zq3k+td1ktK1cQrTxThB2boER3X1wx2/nnfknnNpS+UyIKYn2iloGkFE
# DATA STSg3IP2Hpm7ZMjxsWNpDbXZYlK+kIKWWKQPp3dZ5RQwceqGwXSOF0DLdPlHjJSojwzKzhjU/Va9agCvOFkoasRsHkFrysNpPz0R
# DATA R6gelgTWGJ6hgyqOMj3nUTJO5m5uppVhnh8bQLJWkJfEbSOrPkC+D7YR546qm/f4vi2+ZNQJzUozjsya6dwl8Sjio1B4GwG8uc3v
# DATA c8xXxsJahH2WWsqkT6h8vZBeSdVZDLiwoi5k7qRIqaVmWbR0+dzVLF3Q/QlqZjCEfeWfelHfnS1jg+mIeY/5C2Tevq0R7d1jYvHH
# DATA 1LkLjrMiunf3wsOyVXqRa3xKWd3XcTwV4PDyA2Cmat/Qb5Yuk99EiNlmfQkXDooVcVpDWra1JDRm7lEF8jtbLzhxw4cyuXV/zAAf
# DATA zU84kfsIrKrqqgvkJAn7CO3bYvMrx6mfquy4nQ6tYVl9ia97j7Sdho5Cukg1woN6rE+NRcsvVawL1DUnRwBwXbcfhTzKga1JUQ1g
# DATA aFL37nJmSrcrOm5YIIOWeh8V7zZV6XQOnDPM7T2X4VlD0mE+tNkfYnE6T02MSZz7IF1MyNJ0PJHSwNF7Cza2Gd7SgvmwMd43B4Lw
# DATA AZTyZl6JT6Vj7EhO0dDRh6uOTjj5YMVe+Y3zu/pHO3rTbxeV5DzVMlNQBIwHN0+0vVo4sid2B+xmZP3xbOZ6ewfQ7vWD4UjXDCjg
# DATA 4o9egv59X4u3IbyPKFvHiATbMlE8itGmfQY8xacivFXFDqdAhJQ6KLXrXV1vaXVnY6rDq5emktPZeEk/2fEbTwtSWnrEmf5YFLaU
# DATA 5WE1xayJzDpMFyO+Pg+d8KM7pdgm81WLw/0NS3u4qADyW4H93vbOaFNZiOGZrh5Mt6YrBpujlFLl27jWP7gIr20SfUhBX5Y9GNfk
# DATA q5h2lOW6oj2yWqs8LyvA1uvKhnzEl60ktVsWV1zC6q42+kIy+38957Au0vB7HOOR+i/NXqPl+n/rvU7vD/Vfvyv/75cSVdX5gMI5
# DATA 5CIvdrqK7Y8KC1jozOAe8vfm6rY86P6t+idgh52Ayf1mhTfY8v1KvRa7/gQfdCa1Vc5ysddhJ1+GwkqM5nvXSNN9+CAzJSZdLyav
# DATA yfc2B544CsaDKNh2jihY1l4Fa2TkI7QMkVIEqT/3yBE/L6iQoULeHKqaB1fAjzKwfZTyI5c303xMlMxKZ7e0fGqwoQqz8GUgy4r+
# DATA CBa38D3NH9fZSbG6CyubVa7W5CRDrghAJwicx0J5/Bzm+JA6+e6/vPsl1/ZWhbz/Af789v3P3//1u38Wylx/95t3f49X2L/7JywE
# DATA rit5CPyZddAvdwW1XP5pn6kzz+R86hPKzN8/OgOqNS4zoNLjWID8N4/MgBKnSTt9G1yUKK37ctsPiEgDJFAmDZ4TfzYXCQWyFHQF
# DATA J98ktJjiAoNyYK7qs4Sg5ERPLMQtpwdNE3S8Ic1cMD7ce8pxFP6ZnBGCO8eHyQFbgk2fBqcLZZKJnQWdzuyWeKNDMrcayg+PngV8
# DATA 938pvHI9d8L6b97/DZEUVnKHT1j+/f3fUE349/8JHv8jlZ//Z3jpX/jIYEEBfSEWC0Q6hoCWADA3dacsE1AwjrptJJxgNoYP94/C
# DATA /F+w8PxvkMjf/T1QDcLyGy6Lj2XpgVKswvRY7/7dP8NUfg7f/3YlvEQyAGHVRBYI9osc3JfFGWFy3dnQCiy91aPcr7+FTXy/DvbI
# DATA 4s36W+zwvgacu3b1s1IuHWuqXBjDB4JYVs/bbxlKXfjvUg3Gw5SWrBgTNqCL82gJ1Mkk6yEbE8753qdkWdrcCBYCluFX7/7l/d8V
# DATA 7OJflCpF565W3Ln+RHT8sUTDSnw1e/5EvJmevnCTHRgfOjVmtL9494/w5Zfv/9rHP/gByAxm9yDPevqxFxdiUwUAb0srrgCgYoEr
# DATA O6GPKhL2wbOGLfV3Pu21X9NE+XYI/hnm/vN3/wL/94snrDWxYrrchfg3wcYpmUrWGIsSUz1pPxRES98yT79YM/EL2AAbIj6zjSj9
# DATA H+y9e3Mk13UnqL/xKbJbE87KZlU10C9K1SxqwG6QhNUN9ABokRQari2gEo0yC1XlyqruhiBEyJa9Hoe1Y3t2/5iYiNlZx+6/GyHT
# DATA kk1LovQVml9hP8ne87j3nvvIrASapHbH1njYqMyb933POfc8fuflGCj6TTwSN4PDgJ/TzBzOJi/VlainP+ktZiMmp9SFt8wpEV+R
# DATA dELl9OwDgcF5LgvIrkeIkSP+ggnxT17/k/r7715/kagZ/iWmH/kFZgGBnfib158nHwznHy4O/QDucj2lGAPFuCIiVyYRHLDIPr1G
# DATA BAcNpnbjxu0rnRfeDDCAn1RsEhYBtUCiw1XUmh7NQ7HPSegDJC/r+BJfhcy4IvJbGafWCn4UGeV/R4b4C14kyqnCOVAStVB0RtSZ
# DATA SbBWRQ8TqtUNpdDd3Zei14FvRCXW1C3hTPvwm1Pg8gGDhG+NQB7a17LQAY5dS04gnPDGRdZw4KzH+Y0b+NKJiuGOGKkEM7Ci4GHe
# DATA aUHEi4eRfVeFifWmcOg6eudFjyQ0gVuy425QDWyBFi3ODtWgf5gC8sYYoWmcciuql1p8qragm9BF8Y0zAkJhoMlzXhxwflDz2aRg
# DATA coHSQFq5t/42FGEUfZVnxqEVJJup4iDFwX6klD8/FdhkOKol7gCO1MljcuTOWrWA3i2oJpRKI6P+z9jrP1UD+RsQH5R8F4qe6tFn
# DATA iqz8FPnQ596UgPiqvvryL8VRhIfO1QjpjYFdHB6f9ThOloHG5J4ZRq7WYlR1UEx2P1xvqUIxuicE78/UShJpV0Q+LQtcpg6ms46S
# DATA H7/iMHu0XqDPxeK0cUqx7iYzqyj3nTJeUL6LX38WHbwaN6zVf0S54jcJZNoCkqke/Pb1vwi5AWhU4dg5awb0s2ju6FQaIjI+ZJXg
# DATA aD4sev3DYjJazNkZPW230T0K3wLQZVESy695aMNACGBYgMAJ0KAC9QUwdaFBIVLtDjVfLH7+Drf/z5LoxP4yjY5Lj6Co1TTwts+A
# DATA iUH+MXWU/goyoNFxulTj2CLorL0Yd7DPkRNFDJogNToJL08rizP668ks3OXBxxq2IeqHUD7zimg4FS0RbnVZx5zc4I6G506XDvVA
# DATA BYAw+u5iqtA+kxy6nh0cXOLwIYExcgpQw18Ac3j9j3DQBAU1NPcLuNHgsdQiTOmFhhgcUscynAkxMJtOO1hTWVF0XUvqufry8n3m
# DATA z9Wo/5EY7Jf/s/r78yUrbSGdRJclioZ2qhS3Ak/9qkPEpJpTcBV9V1u+xv8FlhXuZGpZ/5w0M3Ror8BtcGxShhJ6TxuiTMzRZZ9s
# DATA U27wv2DvlTz028mDkZLYhkfWCAoa7AJd6KgtZrL3rTPEwCllZHpWD5OoOxpNXpIO0J+4pp5Kc9s/MD6p7Lq6dnDh2PJ13+2JNI9w
# DATA w6G3Al8UuOUa7kyYlfEf8bT9M5yusqOnBTXwhOg6La8E63Lui9DkTrHuCJ9KSpgU5t12wRI6Hhr9VJ+hi/iyFv0X+aBByn13Ra9f
# DATA v/4AeoRro875oj9CSj/gewp7yY+1bWN+0geNBUe3keOipa5gPHF5ggGf4lyvFo8olAXw+GsnhXKoFz0MRin6cQXWi5Uqgtf/JlUY
# DATA 9ymY9re6EhqpUurQKF34A/08rMBJBPw7b6hksPlI5an7J8yFChpJdeRqKKjKBJbLAESVsqJS/xAwE4kVB1uBK8WE9djTYsWNCpgn
# DATA P3G826LF/U5Zako4Vpq25n7nFioJGunhaHJIiRDo6lPiAUMMsibslDcTl2Wc3WWM05VVAnAsrnQlLmDCptVinGEN/ODSotrvRUzz
# DATA BRa6v/tDYGZg7ZYmRp7cmisHUS6HXOYoLhFQLiGcfLMZvMn3xomi1ZpHPCmowCStIiG2OX54KfLZrzK8dt5/Xu0zZAyi9eqzOvb0
# DATA 95GL3FW3VZXUfnD1hoWqzrqFtW/oVdOg64Bf+p60zZFNIjTOtEiu/wFVQabtqF+yVvOKJSP8PwgdNs+CfOzcKzgqplOdODiKn0I9
# DATA UKrHk7GTQ59AJGK1fkV1fo52/i23g3bIddvTynJ/4rR6MjJvMbdPf2b06Q2Zi6dGxA9hdxmKFPBev26iAaU1syhOTpLDcftwAagt
# DATA JdUXeWk9+qbmz4y5wuqJCaqO5bPXEDZNCWhI3qElgCLMXrFNPFFhT2mjACoSfp8t8d4lZrR7VqgbzcYrdb9bu6LPoZPN6Pfh/7e2
# DATA euf2mp//ffXOndV/8//7hvz/9mb9cUGHUl1oKQeWYmQQ/1NwjANoE/KZusHaYG9Fp0BynizmVBZxRVQR8Bnvj4r6qd+OJtOzN0/q
# DATA NnyuOm9+zfvz+pHkOtXbbAQiNyHPuM/AjRkss9gffoYjSmw5VLM04a/FGP92U8jBQaa8LGPFKOcQWAWHHW/RPdSlKVnLosEwbIwi
# DATA 1XqolLJNjMrLdgakB/8wYxvxBMZztyVm+k8VDdCxCop7w+ooWfIIlFfJY0MeSOa1dNDqRNaTwbD/fDxRgvUR6TyU7IywM/NJUpxM
# DATA XpqNgkQONwpKswvuCQWQ4Y5h27f6mCxP+KqZTKa0O52YRAZwxCmkHF/yLqOT4LjqB/qma90/25RpyLysRJnzZ6OOVgG8Rf6UvUf+
# DATA BQx5bqoTPTLKhrA0eU/Yg/9LXRb+BTRsQUNoAgQ3FdetLZrWR6cT0nBHNmbZ7Y+ZJjhiiCjZC/QYt96s15X2MWsfBbcK0md/4btd
# DATA qOvY69+5zhXQZwMVq25g814fASyk1zAfCJOXT24ym7yvB5uzYd2Hm4mNbWCcYzFB5JqhPkZI8/68vdvbfLz9cKNBSMfzHryzPrNQ
# DATA 8A+S1Ylii+XQ9ODUxl8r0gI37wnebXP1q86O+a94S/25mkd1JaV756/Qx+a3oEP6HdiXYVnUNfTXamaDO/lvvvwp2d/h9v3P5IeI
# DATA Bvtff/mfUhcIssdzzVdVnm3HySKFR2nH7keAA6VYkE5C8M8p6lX5Z/JjmJ61NUzQ+ELdtUCty7OhHuAVk+Am9FP1208CEu9Xx+pS
# DATA 1YQWR+oIDLlTKNeN5xAP7gFkL0CnIlxlc/UEtb0NLh+HwuasArBHjiegVtdEp2ASF8iP2JCrQOT9tPto6/vufjK6U1NkZ+ODsIh5
# DATA +3Bzp+Lt7vYDr/5SjWt9AgnbDqnSz2HT/UpuSbKRi00ZdySs6B9RL/mITtXbb5OBo/TwXGJgf6/2Oyl3/gGH9Mvkyz8nogYuudUD
# DATA UscJvb//if139UTAR4rSob0ZFEi/Ag9e9Yhc3hqigXurSoDwWvk8gfwdxsmjP52OznoutaN/IC4LL/IOO9WXFCzSKckbgnLEBHRI
# DATA k4IsDVR+n87xQROeb/d2Hm5vPfpEnVX8pbbXxoO97R3zYGv7/e1Hj7Y/YjBVeQnl86GKHePpsG06VsaGc+bFUUdNpOkUk4iDZqKf
# DATA EHU4cHZ4SJC1xctUxCRJVEREKZ5m6rI093PyEkRXn1+zuwHsCiDA7OsEpJeKCxnCcavFFY1rLwJ6F5tVmHLC5rNv7XD1BBCCA7ZF
# DATA Hv3+fKxEcRVV5UcjJV06LXMMj7lSsL+i0HyAQNsbDiSIexBdEOrVxG4iwyKlAybVSz7gZrhuZyZttDe00R+jO5e3woyhwfDM2tJ6
# DATA E/V9ZEVoammdzBNVRTNKqWSjKVxQcvNJMMgC4KAbPAYAoI34jDgSXXQU5Fjl9JaZsNcr1eFYt8RIVoKq1augbvVMVu4spj5znuq0
# DATA hkTznxWF/AeUANF1ULcNn2uBMdwlmZTv7I3DHyPOs+2knWm2w0I0DUxNMIcmhAhK0KZajDXW6yA1FCj3IpDImGJ+1pHnlFCGVOIL
# DATA skYkijGBDeHX5EBtzSbIVdB1/x/RwRB9CVH0xliSUGRuUg+b4AzLf6WA0kxyFz7ZT0FfsMsPjVsqYy73TtS1UN/iTDwtkAqX6whP
# DATA bS6s5j4LZGB8hw/VPRtwL/jeTR+hFa1zk3LQ0BMKOtKe9HDxcW+KqoI2dBHtj2raqYsV7fI3CzUL2koNv6fqsvxyMhuY3+omsXzl
# DATA /tbGU/ypVJ64pi5kHF/Aiipx4M/IA54YxE+QI/wmwYVUggjHLYGo/uVfosnpX8ovoAZkzKosGg3oO8bq6WVq8vBgL8Bff7LIAekV
# DATA /jye9Z+f2jQqDrhQ2VIwXpHGSVMF2CtFY8VggGQvH79ogEqWk3dLgJpP8zN+aqqORaX156rzEJk2S/+o8b1O/gpWZD95Nj94K/se
# DATA 7AMbaqNq5OgZeH2j277x71JJRiFddg5K7gbXSihBIEW1H3t0FV4QYB0kCTDlKWQ06XWg+0BDumYr6sqOR/3nRRerrLAncP3wj86E
# DATA rBMhY3aVt8IG+JUDtas+5wmfziavzkj9Tf1wDmkz+XQ4HnTTo/5gcJZavYuZ28b33rkm0oq2WweZO7lUHc1v43tBWbZwgq4RPJpQ
# DATA HmVZ09CQhp/AfTwZI1qa/nDFRcMCCWIxtsswjq0DD4+XwEz+pnQK073Sf6FjO9T8rkg45GJq8ZaBWaPQx+fDsePzrg8d7xCYlNPs
# DATA jxrPihuIfj9D8+2z4q2ssf9H99VebdzPAuhI4Q1B4+FkhviPOku4ADR19OgWYu7R37cPaMfFLEhKFENuuCocVscSkMXPbY77UCDF
# DATA AEgC+FQQ3kMIGEj2eMp0RyTg2w6iojh13BfVGbzNpecpRaJSJfCI/9Y1neuawmw4bnAV4HscU5CV7Al9H3E4GSN/5wmlKvC8naMe
# DATA DatyY72x528ZD4s2bhpoIEta/sML73KL86jx3DBbe7h3ZHbBwtEm8k5dznn+HpgK3C6BQ/wCBYhfgqyAQsIXeM38BT35DKSJ36Gv
# DATA wmdKovgb9fQ3yHRmOcRI5ERB7stLDF5k4BJDoRqoUDJvvvzrtByMzqTbBECdZiLUMoGcRizJKIatEg4IYNfqk8yRVI9ZwoTKTW6h
# DATA IGV5kN8nVI4iKzP6OOyerHJftXWA6KlGkxVkFsNc4DrNPDaBzQcJqOCv8vPPsUWnpPHyFLNG7/H222+XN4BA7BdyRVTvdWbNwVBH
# DATA gJj1YOrRkXMdWbWV+KyYeyIzMd3Q+AXCjoF9HAXJps3GYRPhLdgHEkuQ1AwfclgvAodWyZQhRJmpc5/+cmBd9+1eQ22v7RDcCPAD
# DATA rfXwYMWYqRCuGE4ycTCC3fRkFy35aJMICj/D2WSMN2KaUXVvmFM27iIiEZWEOfA8gYCnPjcTv68FeFgS9AUTuhdN7Pgyo01Cskf+
# DATA 9OsXqXArwKVELWewrNQXkNegKzYrz4Eb4lJPyhNHG8A5qPus+8R2I1kbsJA+oVau967NkS+/neyd5IrjFvNE7zo4Tf3F/GQyG6pT
# DATA N3yRc+DhOH8JnbrP4ixlEyK71xQAWeeTSZhz41ibp4bjsi6gJmU2fI74q133eOGCCC26CeyjdW8KuuZ7gUTGD4wXO7HfWjsgwFQt
# DATA BJcJ1CR4Gilatai7GpWUHeeNKJ0RdwFb07lqpkPrduECE9rlL9+ikvy53eFv9p3yB+iUDtXqQwo2AewVEHTGDzQP3TzoAn005YNE
# DATA IHuKYf6x2vUtDEK1GhJ+jAIgQwXyI3U4vGBSW4k9QU12bxdnCpo7TpucbEv3UlMc8PWC48iTToPBOz0PBMaYdB3DMHYsE07qrr8R
# DATA G5MbUFSPlf3N0hupdcXXYINDJQvNppMRe4PhM7UALbSDL9i90AHmlLoX7RUfQT3c5wThWi3RTG4IXQuoxodHaHxmfBT3PTru7moy
# DATA iQUOvDaRdIbkVzqA01glvT0wKiNEwzPu/RVUXEO7aSWmdmWC6GRcMKGPgU8FnIBuZ197/B5OJqOGxIrjv2nQu3NaBUM4OOGWnm3Y
# DATA KijUIPHuJLp5/KyDbhxKnsmn8EeDtpG05enQZGPNcz+g1/4+n3EXOmYwdsAFj7i4ELIGdBKIIQvQ8NNidWrqSnuDt/X7vhjoSTPI
# DATA +4OTBTKAlXNqf8IkocVtt89OR2nYv0ZFBZj2sT1/BYeBjNA4bnSU9UtkQc7ZCg+HyDgCay1Mp9Eb5OCiEqrstTbNVd43wR2ld5or
# DATA XqkfgDUdZVT5G5gK/x6OESRUPiJnNcUpZvnL/mgkb5lGiWelF/Jkaug3Niff2RTD82RVhjPAGQEe0qBMqE4hvnVqVfC1bn0N9f+u
# DATA 7lu/Agv5l3/Jdp5fOvcqc2cybcGtDPV2qhSo8lxsBTDO0w0L4uD/2vqU2Gl2RH00iEa6jrmq7CdGBQ8aUyC3WnJB2j2aLAbHoz7C
# DATA NKbPj+BcZzV9ZH5B6EWozASAHIN69Vu0hf1Dsvdot2RQav9PZgOjiWaTTg2rkdXA651We0rsF2ZGAHK+mOd9NEyAoD/oj9SXbzYD
# DATA PyEHC1Dh/ilcuuFW7o9fe4+YLrl2A+jzrnr3WLuZm35mcXsZDRJGX3OA9cYH1//PWF39RdXoPgtV0j//8i/8UaPKHs++ONHws2Ho
# DATA hFla+uFfbCNz9IQSat25c5t52qtZ/yzaiCQ+JFzK30ua2qTC3Np3bHPL1gLNmXbm8QUE4py7E0Bml/50iC2A8GJnq2nHdIGGpNvL
# DATA l++/kynhy79O1p9sNp3FAtgJxqH4efKxqjlwXbDIE+y6wAtYnPRnpD1dYq1lZ42Y5RUJsSPPRIxlUCtZDLEmUUrkfMVoKZ+h+uW1
# DATA uC1KWwncUhMcWGBjtgKZHUAHfcNIPpmMYDIaxmLlGKXs6IlpMV6VNU3VsHobD8LoVK54vvLWdCYmQFb6dIZA4fupGvv+6sHl+hK0
# DATA JmcZ1uohDTOsi1eS7HZwPLhk5npNqsl0mXHFnFQNUBA3WiB3WvbDLw6cyajulOEpy8/gf7F4L3GlbKXltp28/nukqn+JPiY/B/Pg
# DATA L7E4BcuRWVxbFQEv8Av8lJ4zV/o5P/yVAdChKfHkKfUQ9ZXwkpYp1bNghbCumQ1XIDGc1+HJsUC7cIr+b4yt+zM5NeSBhWg51iWR
# DATA rKCCFB32jz5dTIX/Aj0gFwo+cS0HJnFJRl/6nhNH69zQ4JElk0hbFSjemlBCJz9HhGnVWgGkYh0pvqRq6tQT9V9wcqTt37FydUma
# DATA 9QtM8gWikvlJl6GOur6qH9MTAFjtqD9IckdMPBoId4t+ZBcCwbVC+nXZV1TEkqkQCJS8Z/m1z9WrubXnSOEIPVnAN0mxbe2F6j7v
# DATA tCyEC+11u6SK4XFsDNe6Xt1e8BdezeDl+zyHqWcWCOsUF2S3alqW/PhYsSPQNHbZ9cShoNfiVJCTTYT8FUd5bjrtsDC9M9Noqjvp
# DATA 9KGBFYS2xVWxqC3olRDoaJ62RZVlczOq1avuwg+gGGn/PdvMPqNcsM4iqukyU5kxZjRXrkMKwjZ12pVXUAb3YIvsu9WQtzSaZQIg
# DATA 1cvSeKnG3m4wgyrRTHriMB3P8uKkoYNOTe+bvjzTrLAK+GtlQrrJpapHNKnrXqz1dMerxNHB5jfdjrwWqEIIKly/h/ZLsKoSvPNw
# DATA 3C7yOecDaKScSYK0eS7wBdr0AX0CP+7Es7/jSzpB9CzNPLMPlnDMPvSNSQoIfi7kGJOa5hwWGqTfxj1y80V/dnM0PLQIsDcVU03r
# DATA uyr/n+ZyZRgmQbf+jDxR/4HCQ0ycuvE59TUW6pKuJI3/Jm9vJFj8EmPbpczymXZCUv/9TxIwCudY6+fOU1DGAJE5HGL6hpRT8xFH
# DATA smdSnfajfAYJAlUZnv9O6dQgK+wPepD5XAvhAlgNlMmj4Y/yQc9sl33eBNULWm2H9QZDrAU3gEjzd1NTXd6QzpiD/bJ6IIcb2U4X
# DATA 1V2KbO+qMQISi9ibByILI/gPi4lyKg4n1AzdPS8lu1nRLhcRHO683KQFn+AHBrkBJ9t6apsdxPNqgiD873TyR7xc2pf7VCHiffAC
# DATA 6gsVsgNZkqtQ9wAnwKymL/h/830sMBbiL1AV+AW4bOorwK8qncb5SN8nD4vfMvblz0iiJ7/Akrl2kmu9OrOnYBn93jdU9CBaxf4t
# DATA AhZxLAFm3jJvO/W0T0dkZh1Y9fga8Tp7TkYl5hI0WwloU8tpMKmU2dj76S73wN3ijqXkMQ7WAuuLrf4wB3UppZev3O+s9DEfcrNZ
# DATA 4AdFuHnYSzoLl4q9Ma7AqEz+mbNX4PYHLIB9SOPby8c/claO+yW9t1SPxXHhXHJGOFNTGr4tt0ewAI2F1zHOAAVoN6ZF1uVLIoNB
# DATA PngCGxS/Az7glSDrldpYrhAKpfeXWASbiZBahseXFuBKVm1HulUxNIzngKXBlv8XUiV793cErcTYyVAr8EUd1v05o+m6sDak6/sF
# DATA xvkBBvpvrX45MvLYgP03WgjAzx1TPpRkS61dQW9vUG3aQCgkTO8F1hPcT7wgu9DR9jJ2V2zaw3Ev7d6bG2FRiuctjX/Ze4k+mFJw
# DATA apATahssrEtuKuJCJUz84JNk4l8Dha69wTTiy+baU4R6IHNBpp1mAstlnS1hbtN8za/WKVxBpeC4/MkWXc9EsxJOZpzAzUh/qyUY
# DATA fYXD5dKAT6gFcgaWLXMHTJKaNTUTY/PpzY+mHA14iRjI/xpDElWUaQva9T1Cf+5dCu4DmeGoNyZFX/6diWsA44JT3GgvP0NWJhWW
# DATA Wovpu6lydiBUnH6OwtWfuQFSVvNjbF+4k6vNLfCFLrG78ej93b2N9Ue9D/f2nuz2nmzv7NWRAo+N1SU5r6rrwip+/5kRzoXa11hM
# DATA f428++eaNCNJx0qSXT0yxQz8MCkXaI0nHmxAhvu3xXzp0IbY3rJG/7qqNUsAXNrLrYiwhKUHq0mqUtuHtL5Whrvg+5+ZhqSvPPmj
# DATA DUIJF31d4vodMmcIHkh17DtWECDkjkHB8U09T9/f2d7a621sPew93H68vrkFV0xpPRIjf7K+tfHIFtNvrNAL9g1KlC7is9RDbxLJ
# DATA VRWCrCCvbrWFyEtJDy14rFoPOjSmsMXFp43Yy2vduqYbd86UDP/0vd6Tp+892nygp0I3hOEBYfCRC5VY5YS7PyZvLTMv+66qExU8
# DATA Y1TEosD/sv8ib0Wg34wf74oBx4rs1cjGETax6L7hgjrVnGRrXcJTkLywKy3Hnu26ayzJtYhmJRcPhmDoEhHVpJqkrrgInhGqEm1K
# DATA EfBpI9JcU5Afp2fhLcC5JpTeBS4tvOoGJy/H+cBpMObMKG8i7hfN+CbMmo5++iAT22xJjPOVCUTseB+sXIEGfJOH8DxCKzoVlOLC
# DATA XWreZgGBeqxRlkoXPl4aXOJLzjauHRn4LFquiL/urLx5G8sX6uvgG64AYNov6yQ7PLKp82AfLar4K8OtRN/H/DK51Epw/dfEkpzL
# DATA dQ8wRoCDEURg+kPjoSFIsYfvSQxKxCZwnRcmO6faf4OeoPjG86HshJLYYr6gesiu3k2k+ZQU4OYCSWWgg+jTVy0U9RfzSeoHBry5
# DATA hVHWW+qjKJO58LBsQWOT9vwUsWI9tjr+iqj1LXXC4oa7usdXdn0LXBs/c1Pm/fJ+SR4GEzbnXZ5S606gdytKqV38r7D0dR3DiWIE
# DATA 7HRL/6BsCxbArm8PDPGs8xlkf1c0lTd5t+HQO3kYsiXb1pCHymZ2xb4qummTwxxLqawlJJn1V3BOValrmKzmCSV+ZENc2EO1Cx/o
# DATA KrtBI+jZjGqbLnfU8xTDpqvHIAPXkbqVTQpSQ39iYqQ68yrUfSQHhBs3+FOPbOFMSKc1GZjQSCHz4tEJGFan+Smcqels+EIROPyZ
# DATA lXrQR6x46i/HJbu2b5vvfEcON70y2JQYPgl9EkJ2mIo44NP8ror7NCXJht+3mrwScYDLoUoR4R7mZ9x2Kb/OKBgLfZo9JSWF+/bM
# DATA kNyLKWNIVnxyRRlhWUVXExfKZi92zywTBOQyHtjQfe5ldbCD/dK/jtYY67Vujf5HItKpVetDSg9c9TK36uGsRALVP0XthOftIprQ
# DATA P7KVeI6AuMxNFbtSt+7T1cTupQpMbVCPCefLF6NSdP928gixIwg0dVFwYnvCDEqLZLo4VCNKnu48SgiZj/L1MAQEISGpGZ7lRdGu
# DATA p/Oh0B5IJDnLR5QHZswkgDcveQSWxrfyZ0uAqUqzbJSZMrhaD0d7PJgq3iLpo9wRui60pGoTxcbjrfWP1n+w0SPtk5o68l+OaXVw
# DATA WXQjmYO9oyhDzRGVbXUeEcIVmb8v7czGX1b7s4WFDjwLUK0jFakGLqWxKe24mEp6Dn2K6ucTBr5B2+ySuGIxUDHD8kylJfhiUQJr
# DATA PgrpT5yW2w8OQn7t1YaMBNz9DMADxwLajn0bsndgDKyN2S0QxuQkH85sZDULxQTV8WrOkDiKc58xHbDB26YesOyRmzFY3MzjlsHa
# DATA dcITMQ80RSdmsXnWQ305UzTBhu56TnsyORvF3XrxyTLYXsYpLw3NpbQPHH/l9MUMMsWrCOPdwd9OpGCsmEEGoyQSjMqdF7w/9PQ7
# DATA oJQ1VpV5pxwruqfr1aRoB6OUo4ys6sxtzlGIld9lPnhCPNLXN2RrG6UJUyeRP24NRUlW62+Eji5zEXbYcoyCN04I4wyHSbnifTQD
# DATA YI2kbxEnewFNNdzC+e1BLJtVESPLvOGC2HDwO5+aqO2jvKUO6SyXAd6DfFqYH4eL4WjAcfHqeoFqFfCAqAA9utHYT1sDhqLkaSKv
# DATA X6oS3e1QB3qD0m65iL3eBAXctmy2otIbMfH+4KwqIFsn9GZvbu1Q30DVeifEQLWQ9W3VjcY+YMfnr/Kjxbx/OMK4+s00Ch8PLoaE
# DATA H4A7y7TUnqqdl2Eiab0OqPdvTUkbjgQKOgNUAtINYQBDE+HxJ4t59/bqKiuQKR2G6OCu+XPDzXtxGack6ZZCTkky+jV5/SsyZrZ0
# DATA ZNqXP416vdnY2c817BBhU7M/3T+hmgU8736tDiJi4+NljumSkvaAbEkwaI7eKAd3JJpEsRUHdEuGIzHKaZ6hznzQgmrpvsyhF1kU
# DATA X5fr01nqbdjAOggf7meR3RSJNrC4rbWZZE0LhmR8Ig6dA0rQP//N2eDVWNvslLa4YjOSEKWuTURShdEA02LhOHxO8R6NiALyHAhi
# DATA /u6mgffA1EpFm6Zcp+GNQPlLrqq5IVfBlWaO9kUg4biQL8GFwXirW6M5VRDByeJhMJCRxfctIugoVG97MUYvvdNhAdem3uRTr7rQ
# DATA jcoVHqiapkDDYgAsrxMWGKup+3dKsM2UcyqCbC0OjnQXzCzWte3qUgnEDd+y57vrnuiIeEQ+AyQOMdlXu7CHStr6hCVoFUcM7GhJ
# DATA kyLmxTlp2kOzhL1xe+RVlhll2zI6EBUCHHkKI8nxFLpNSIhyHoBQeTLaw6f5mQR+viQttmjCIt7NzGMdyAaOodRqeR068c/oYgRc
# DATA 5z86qvmv/7Tai3wAJ8cHVMLWuehyXKBalakbuNb1yUJdz/YgBYkDbY6hqz9bBm7eTmQedu3dxb5ikHzC+Ko6ZpErHxhH9roMbXHB
# DATA trELbG1DfSDZkDxC6idcYwNDGxS2vWl/qFlkYH1BNmcfNgkijQo7kE/LLAievockOpvXpySFWfmy25xlLFNRBiU/DIWjFcfJvm+R
# DATA UHK6d/1vk29MI4tkNGV7/5w1zOd6yjveCjQTOQccUIQcXjzO2iJ6Q32h5lSWBGRgWeIiuEnUP+w6yyvd3Q2qXWSWnc0qGjH3/ihT
# DATA 1L1CmapppDybj8RhCFnJtUejM17TF+o4AQjFpqj4x2KRFv6waxHcOaopCKfOlkyNlb/IsCflrqZr4L9sVW9Wh5FG3XoCrY3rK+6I
# DATA mwcMYSrFwfKmfYoWK0nVe3JmMOKKQdArkIPp/yu+ipDFvVk+yhXh9ZhVbHBa66KNkI4M7wJydVxGH+1u5oN4XURBFVn7aY5oSGY6
# DATA ZVCIrOOMoYmUAlmSB7H40IEVcT8z5vdybESqyR+pUXh5E+uXi1ZLOeBQgS77WWKxLJsbUwt6TvCPK0yV++mbTZau6yubruXnrErc
# DATA LgNRrKmNjMgXJvKjqz2YO9HbMgMwQqQZ3oD1ndhRv2ESKjQioP4Xq5N/yES9kOZY64dv5vOjm1jqpo0YwTL9QX86Z8hLL5Ykfj+s
# DATA qW0oTc/mKENNjjbOsoE/GoI9yWB+IzuxdJV9VfNI6gVX2QDF5qkD5R25gQbrHWqC0mwZxITWFQUBb/XZRl3dUsDQrFRkpD2f5Ebl
# DATA opjII7zqa2qugpp6o/7ZZIExWw4nD3lNzQMZ8JtS1h69kMCyrNRbChbL31Pfb+CfihSLK6ujqnRvsiarkqHltdIqvSHKnknnV4Zp
# DATA Y49eJ4pT6y1IDKLTQ74xyDgBeFZWy6Xoq8GlQr2g1zN1N3msLyV1HDPJ17DJYD6P+1N5B1kGA5qZ5IaU6xoV+0ROOnX0QXxdNMt2
# DATA 4PlExvRFjh61E27pvhI0kRrbzsgLX1ah/LYs7pphcTqSP9oVJzWJV6fOWxUfIy2pyCbkBNW43EE9aKQ3+9PhTcD7vklotCnZwqEN
# DATA 2hc3NW7WFFBOyK9d5A9uo7GrR28b3jvkex+qGR+pd+ca23qQ9wcMyo5TezpREzEZD48aoDBfu0UIRS9PAIw8KPCO+bxTnvGd8l1i
# DATA lyihH3ppacvPXUx9qdiVmrlYgnURnemvjCu8Gf+GEmFbrFrgbKAmOP7R4WRw5gJQ656iJqwB+Wg5LS3MVjnkuZcuAOoVmBiRt7T3
# DATA dGtweKtK79uSvGuHxaOJOj7r4GAEhp0mxgVXQKST7sWqaVDbBkoytGz93CSSIudhnQ73p5Bi97cE7gIh3L/DmMlfgiYuIth7a8A8
# DATA SObFboMdrkpNRCD5BAiiRN9ZHiZeQ9cqxRhVqQTSaKVF8vTp5sO2Lxdy9mH0t1J0iNo/4tCfO6t3siqyUH/zxQfd2N7FYTbFlDfd
# DATA qVDDkImwrU24sKEseCSLUZ5PG7eYUcZVpxSsyfGsv/VC8ilyXytLeTV/8vqf1N9/9/oLNoUC1Cqh9MQyQYdBs782yVh0/gkyW76B
# DATA +fOakHOW69f/N4s48Msv/wpCf/10MTC6NKKjDTldudxlrLHfmOA1LKYAi9Hoz54XNskd/AL6yinPu1pHnXqqZ/ysTfYo/NPR+eIT
# DATA 0ErakKBIxbqXaaTjpvrqKsy0OdYe2iA1qwDDT4uYuTBbW2uYqIZmDtElTbqfWYEcVJXCv9vrs+cL2D5P8E1DyLfdXm8wOer1MvFl
# DATA GzwD+/xJIzU9S8HBYQJ+H919bRkyhiGdqUFa77XpXowGc0wfTwwgXKxBdVMEvMcmgo13n1CaTcXplRg3kObF+LdWUnG666TFbMaE
# DATA 2uouKQmsZaROW2/d2JnqyuFy2Dqlntm6y0Cla9SFvinZ/bIyjMjMxapqU3d1fZFNIaEt7pmULuBztRSe/U6Hej3PW0MUzy0kL+zW
# DATA 1DMssNXAyT0Y7QYIlTboAXY/euRiWfwHSheNzKEY44mLv9nwDhqQXL2NgR8SyaiEqOcmcyLDzvS4oPMITRUBnef2ErFPE2qkgtjp
# DATA TkpM0CH4w3IeAfyE7pjuGPg3LQL/4Ksn/7JRYvzAoI3I3xTijL8lmHeYVACTYHtzn5WTOgpD0+RDkgxJSgT5kFkZSKV1fDSejxwW
# DATA 5tiEPXpbmokbNUboAkZJ6Rqp4tiqKxkn5X6ws7G+p1Nw7zz8aMdPx92kZGC2GbobFO3jATYg80KnL1O8GkALrgCEo2kfw4sG/KfJ
# DATA Tx5tP/h+b+NjV+x0uWUkHJR2CUr4g8XptJCEf+mm0SqKZpKPC/DE7hdHw2GX/SnBHDWed29lwIDUwvbQda7Xw/3a68F+6/VS64da
# DATA DJ+PF6e44PBnf9Te3fxgb2PncTOxvz98+kR6adFz+qdBFZgslDd66pqPrn3DeUNfThxBhziilEsaUhw1Mur38zMSRSNSOYlfu2eK
# DATA Cp9uvBrOhb3WgwLMqTKDQ/OAHdhxn3NLnhiX6bC5139vRVVzGTFya+AyEXXfW+Kyh8BUEgiFYWEgjPJ3rz9HlMlv/dv/Lvm/0/7s
# DATA R4eKbkzPvr42VtX/7t25g/+q/3n/3r595+17+hk/f/vte/e+lax+ExOwAHdh1eS/0vX/9rWbi2J283A4vpmPXyTTM8VHx7dXrl+/
# DATA vpP3B+q84/ZQd3SABUKYD3Tmxpt7kcxPZpPF85NYAJUq31a1rDCP03K8/g12JaAyQLEGc/1UXd3x/sw/1TXuRF249U/gAvrvSbGC
# DATA ziZwEVNFNCsFSVsXmZnGFJXVf0Kb+m95nfeeOX11NXXm6WI4oD4wwdR9wIulovLqtqwYy9FIDSgx9lS6/ZqrpbnuqEHzPdykAWdD
# DATA iJIaTqeQWGk4UC9kziNyPUEBgEOMrLP6inTvrM5njnG1ig8V88Fw3B4W/fn8rBE6yLkjSB+TE2gigptUtbMhuKiTLD0ZY3q3PuGV
# DATA n+rvO4krCXOXeOnb/G+Dho08ikZOnGY4ni7m+qWZ3q3JTk4qcl+tCooV/Y61qzw0ikWhNz0u3oD7Ct7UlNQyBXMHCJGnxXM1/eo4
# DATA qC3fhOSOqo2l8wMNm/rVH2C6zgf34eDgcTmmUCPUb0F4lx3M+nRoe9jrDcfDea/HPSPl7ORTtRFSB7XFKpvpumxi7aCvjnM353fX
# DATA DpLnpPU2IAoXRq1mg/PA9uamvHcT3lNWePpTZ4WPegx6c/RUPevbOUB5c7KYizOg5tvUrWtO4+PpdjXEBZotbO/NQNduvd1eVf9v
# DATA DQaLGcShDPzodNbSizo93slPJ3OmdYW+0VN0Ai1tP6HU5Lu7HybzxRhGBocBSqQyvGh03Ma1xL9wQWkFTVb3myC34wv3K96H6Pr2
# DATA cev9yexlfzbIB60nswl4GyZ2OeVb9Re8szNwQXNnk7rUmCBOF3DhdqiWsUMcUBC37fmTx85AVKC6BBTn7AkM6R+11M7O506UGCaM
# DATA EvMCDppTDPcUYZs32Y/pxg05jxcO0rBZDHcvcNn9dJ2Svf6Io+RBwfherq6vM6Rp9nM/p7TvaIuGi9JcpPxRwz/Q7OsLHyNdhGmh
# DATA NRH3I3ybtblsFh/HA0pC3tpjOGV3ol61Xr58iTk3W6ZVwjO3LYYz65jqFQ/JFYWGbTWDiMnGbYHeAif1g409tqauZTVcZNVGCXfY
# DATA jtg9MD9gtcOtAxPYhf8Yst015NuBQwltIHjlFfuartbIELRN7M4yo5ib7d41Sd2+pQ1Swi5VZpYC7GeuKEveTfxvl1mLfOIFIpzu
# DATA DeQgVhfR2fO8xMOL2bKT3JV6EvMfvpSRyDiQkQQRte5UWQlDHFYXHcjsL69moHF3bn23mdxdvQX/uQ3/uXOBxfSGfSe5FW9amnIU
# DATA DdEfZKWrH0StL1sY3MzJcX84ygcd5BiJ9py1g8hk4FpkIRpRG1Uz2aPNG7NYVUze731W1CfjHDW2PDH3wWwIDhOnquhR8mR7dw92
# DATA Bboa+hF90Dl1uzudUnyRNcaEudobGEl/rDb63EnomBeLERziwbytbyyIy+dV3YQC8OxHqvX2Yn4UU2WVVjYsJpTgmCprc5x/I/0h
# DATA sN63Vlc7q6tetAHV1Z7/CCwR8Zgt0xyX1bXSN91oh/l88Rf9Qpdo+KXbts+Z7S93VXX6h8KuOH6Rz5QcWoDzcPEni/4AZLrJvE/J
# DATA XwEqpD8ck93B+BTDzc9h8ZzbFWohC7oWRwXUBN9lZmpWF6MRgtM3Zun+euuH/daPVlvf7bUOzm83b9+7UN94Eb2l8imJvINJTsz6
# DATA eDhH6X1gcf4TmgdvY85y9SFGGomcz73T/hQFFLoTgYCy/mBv8wcbaGZQNy91dwKnofTh5u76e482HqIcNjxV90l8/Gjz8eYePc1f
# DATA TcGWBE83Pn6yuUNPJ+PeCWUPs1WYfF527th9xSTPsL1bOiPjT8eTl2OtF0h0TSsEy3EK6IyqnQEmTqdFZ9csxY17WIAw2FazplcC
# DATA PuvNZ/3j4+GRLiOXdTV5p0tNwB/fXV19e+273711987bd1a/+901fWvBUtiDSKFlo9sco8trwr1Qe3cBN9jCLCI4Fz8/Q9ksMrIe
# DATA 7N55TxejQaTjCT1Ps/ZiOlWysMUH0/WZG8rWdm9nY1dRX7WWD9c/gX8+2tj4Pvz7eHtr70P445ON9R15WSlbqEK1NpmBgzY2n9hu
# DATA kc9QfwaHDtEDDoIeARfAhqTp1oze9vO+qUej+eNnyWF+NAFoAlNQHgOGZqcdtw8zua+35MGB3K32MXbI7G5roPAb397qfbj96CHU
# DATA f1Yk+gzcR6vfCzquwNcGrNU2NziARc9fWjpiCRRZ1A2NopyssNoSV+SH+WyiGGh/XCQQI4sHloFFJKloJxuvTvqLAr3mj44o7cqp
# DATA +p1QAwkf8LZzwYXN/G7Xb9QcODWba77vDM8z7ilLYTT5uIhHVeHCmEIVTtvUbIvOmXN/0lvkmtwjnr+Zv2Q7em5p0qFSu2/uWxid
# DATA 5HgxX+BSjcEmVyTodGv1SvJ6Hduq1oIH3a7YQ08L8FKipE1KoEl+pBb3vpKX5+paT1087Z8lqtUx8YL+CBEgkmIKAr+mHf3n6Iq6
# DATA 4rDic8u2Ouwprbe4TnFvaPs6XGCtnEHngV6llHfG0iB+rK0xtxSxa63dat1e27t1u3P3u+r/fhgAaqTc00ewmu9BzKhqj0m4825X
# DATA E46OmVjwmEAWtgn0cdwf7QJfR2AkEFcxayY4dTWQ32dZAPmVCjMe+F+bkShSyCidaYxzkfZ50OvP00BM29dv1wlQ2p878a3I5TdE
# DATA ABXbAj9LZbaghSCmXXCPb3CpLGmpNX0xgnBQnLXJH5OHQHHSH0xeQrhoIYZhq7kM+Z6CZudoMuqIs8AiF2pdGZ6ItM/CmUF/p6Qu
# DATA TC7U1AHHEITZsL0mLwf8+VQtHOidGmIoWtNnB/hEP8GScqhe8aKwRV2ICd03zfp4Pv1gFu++oBXeXHpf10I+fzTKzM8cEgmzrNZo
# DATA m75ZNaSrchS5+eysuS3onrqnga4hmYtmDn38Dso26rZPJeDX7Vt1+vxE99XoYx1RVYqpHM2j/kRRdZZzKkaXdPJRoiHCKQpMBcFS
# DATA xXu2NUnCLSw1uzJ/kJD6HRiccq22lWWFE1RPvdfEI2sjdqdQp2pMQPXnfmvtwN8nldeGtXvNe3fg3qCay+osjAy6JjWu1vf1k+IE
# DATA zESwI0hnPMqf94/OIp6yPIHh8qRYBe47jBRdHIbXt6bhbMa/DrN18U0MbDPjQT7g0Xw7eWCWJlFCkdosc1RRaq+1JH+hxvDyJKf6
# DATA T1Fzgxy4D4hY4BIFEgxfyPH+SJRomI8GKGU6VzZ7cEKy4lIOpKZ6tJZfNmMMrIxzHRiiyHjc1CuHJPEbPS9kRdDbDHwuQarRbxEc
# DATA 3L9v4+TjpdUgXUfZ9zpmkbkmOZSpVxYJzHa2bjU5w+djZEfnhZpZ2gmuaqNwcpEW5MOC+GXm8ESZOEKVXsgNBRzP9jD60QESLd0t
# DATA G4SkyU8PGm30p0Pn6q3JpHqutboN1D5BlCFEW6CZ+ebhWUvvHYzNcGgCiGQmaKx/nINhzJoJJOqLNX1Kh3xjJZUKeYGPQUNRy6L2
# DATA YI94DI1DJNc9hKOl420K1DOjvAj2HbTsQApusmXAXFoePTk+LnKhJl9tJmvkBeFWqtHGls7V96jGrtYc0k9EV/oDFO7MG6reZWwo
# DATA 48YRgPAVQYjup/jLzdLovMDNjV+EARFQ0KpwEKIHcl7Uo6o4/ex8oDFZ1WUODdG4QvdJG6gf9hOEMkzUvXs4GaRePCG4GDMW6z73
# DATA 5iCMTw1VThkByPlmovJ+P1yQsSRnUYyaxpDGAkHdoA8mb6QXjJmPwZe0EetHdp/mQt9d4EfmZ1LFEhhPjUvi9vlQCcWf+qzQmRDo
# DATA pqjm3VgtZeoU7QKph01rZDm/qPda0L14pRtYBd9BQemdg3GKdRro0u/gjbN/U4ta1lgG5zy4jj6tvHE71IcLh2JgEQ0Stxh7jv0Y
# DATA pEc+oYv5dDEvy2dZZk8mbxjTZdQGwBocgi1Z1XM4AW8aqC0tSVTuNK7o2mT0Qhv+TFkG1yDM5ILh/dDhW6N4NRMfeWN4LL6Xg0JH
# DATA 4/FZQ7xVvADqz+qoVNW41A0+ATvBGVxknAnQEXRF++hEdaghiKzoGm+nLvhK0PjpSc94O0jJVxRzOBLY34W7DaHuPni6u9dbf7LZ
# DATA 29v+/sYWENcdnbgVfaDIPJyYhIxaRdx1qnq8vvPD99a3ek93N3a21h+j+kXrTPsDJTypGoxLj0hGacT4eHVP1nd3P9reeSir059A
# DATA n8TkGKcC/mlYBkhohmdgX25iUXMsWD2h/5R3uo5p7YKt8shfQSaAOPYeVUR8Aa/+BQYRWwVYlHENWZRo0SeA62HZ83469CQNeRmB
# DATA bWjln25XO3jTFz2s0Ao+VH+2XA1Mn1N5e6PC8wL1DGSWX8v01VhdMUHfu8Umxv4h6+0Vwx8JlLkmWSoLFhb2rciq2RS2URHJOe2f
# DATA gaG2KVW7rvUlMjn80Oo7teu0vpOpuwVcy3yrL4WKuKtLMp540NR9ErL/QYAmbSqT8pfGoNOXFl3IVJnV5r2CEuBUEgYaWfoHw+Pj
# DATA HDHP6EZwHxudqDkDXqIkXo8bo4+9SV7PXcFjwXOf6slXD/WfMramEx2uAO3Wdlx3GG4covb3bibgwFHq+o3V4aayXfYOuC9QQAhD
# DATA 3sd8UskyR3G3h1r3qG0oTKJpWtOLUgYtYaQtW6YTkVLvYdLwD/UENyrmaO34O/dCK/XArnTMgkInObdCxgVIh/3BmXqobrAYYLrY
# DATA v64X5Dple1poiAkornW7lKvjSIkn9OmSz0BRp9j2vODmqfvZRSq7iMob9ApkskG5QVQVHWP4t4l8DE+mupbRsCezXPXg+cnc2M0l
# DATA R1T3dRKe28kOWj4SuwxuFM9gdtZTQo8fkJE+VKunnpuoQDLMExkMj44b528ibM4UYYUxk1Nn+kC6FqMxf36iDgl07Xu40xP1AbA5
# DATA tC+cgcLa79YD2KCj8vFCQJnoDEsfoJhn7TCosA9QKcoLrh/QNOIvmxsHYTJ43eVFDYkB2EApyRKTiYP72owdIYvldN3CPlbTWutS
# DATA G4F0jF7qSt2tPAmqRHigw2opclAN0zJ3b8Zb+3aybn2TwL6i5N/RRLFb1jElBpiFPNDRkRhAS8ZHQ8DERtDw5FAJqIPRGd0B29GG
# DATA nPjsN5/i+DTra6/mXvy6inmVH+UHPF7SZkPs8xD29yyH8zc153w+sfMRDe6HrW6sIDb9ejgmSrJZv+u6antmKiuPucwtZ936tq/Y
# DATA kGIrZthIdjS/drCmYnuvhEnqAfAZP4iyS5aFI+xRcO8Ig2NlKLM4aqqUG+5+uH7r7r3dp4930a+F8nxxGES7OOmrl42pB/N6kr8a
# DATA DJ/D8UQ1T4LMY0pJItXvZ+OUzEEoAaM+Xtzcno8mh430BpP+LHN5KFHkAXMxnqbrvIWuHwCrk5xRFjLPqZh2a3PK0EMoYLmOvxZL
# DATA GV1/hjprMn/dT8R0o16pwKYX6jFY31n0Yj6lJD86ppMBHqo0Gop+pSj0MKYZ5SFwqE39UPD7keKC7ES/KWnFvUrVaok0B3UbwKtL
# DATA C64uOrgdPefUpPXVtHfX1A091ghKaWF4uPT90rpDW5l4XdYdJZ60CJwtFtcd68kZmglKo8DDD/RNqMU3oaqvdVR3NKAbdtoaasnd
# DATA OyA8uru6KuQHHZxtJ7uTrP0/P/lf74IfIN03jU0xcqczeVs4qnZpdOuyoNNL3kVEZCq6D//h7vbWQ8SiLr2qEMG52o3DPDVEBnNY
# DATA kFSJ8iXobchLry3MXIIAYPNKGgaYU1VFl8OhVLNZeSDt2v8I8aZ+npBvPP5zbfX2nVurbvzn2tra7bV/i//8/cZ/br8cJ5OxEqbn
# DATA iOg0yJPni/5skKC94n7yaZ5PMcoJDpjiIQipgH4pZ9YH6oU6kFA8GgmKNzzOsSVCOPkJwTKYuEx1FMcT/WM45Qx8bx4ZejLKX9kf
# DATA i/lwZH7N+ybW0ya8MXGk+ekUSMXKyh64GCY65yHoiQn7DmcrXdnZ3t7TmnpCTjXlWgijZ7BJspWHG++vP32019v+aGtjp8dfpjcn
# DATA 07n9KF15urXp1VggURrwv2UNtDUMVrbyYHtrb2f7Ue/JzjYgCbq1LY5f3pTp7toDv0ZYotkEery7ubdx1VoKEtgfPNrc2Nq7cldG
# DATA QwoJfLz+cQ8q6L33yd7GLjhF2kAZ8xKeKxEap7C3t/Exzm+a7j8dD+cHKw+FNGeV/rj1WZuFa7qyDlfS7jifv5zMPgX5oM0eQQNI
# DATA DzDT87zyHjpmdU+VLDNEAzaXW9nnZIMHK8Azu+rCCHnyVjZe5Ue74HbYNWeSz2NStXFuYq8U7dawsivkUondBE7VVTLPyv4mgeIe
# DATA rHzUB1733lmkY2ou9JJuvL/5MczOvp2JLZgJjHU8eAaZa0eQqUM/Usz0EFb02VgKxYQXMaBJNCXgBBXdVC/9+pMn0JLX0ANc2SK1
# DATA G4S7dJzun9svL9y+0H5I9h48iXeE43G5GJktbIeske8GiE5uNiyMKnMgU8k5ws3WRd+h7MEhaEDNuIqj/hR8WHskc9PDimSo1Dr+
# DATA Vybj0rcU3oFOdItxNTU0sj2c9pySmO9reDSXdicbUgI36+GrUY6wPasJ4qfji2HRww1z1C/m7uMFJhTFG5R/W5OAhesJFzvikN/N
# DATA J1CPmr9xPpeuRqljfgWhkNoyISW4eAjfU9CQYKWIJtFTNcTihP60llrPD0F/iM4H2shNDznYjs2cVjOnDivlSdO6+yGlQjWSPbIG
# DATA 9e+9u3dv36VbN/IrdjshxVNWNUlafc4oCnY7Y03aaQ7/RtseXufBp4R7bp3qsAhiRq1YhOy5O0/mDQ/1TUboVJzJmhFgAJxm8Y3a
# DATA MYNhAYqNOXbc/a69gNy2Dbt82fI5exKfK+PcTyEr3I6YGLS1qzvOaAGEg1/DCxBr5HTzTqQpoz1IF7xwJ9rtxr5NiMA1lsBXXNv+
# DATA QVXQ0mrruwfna827F43vdZr2V3a+2ry9Bo6IsjU7LYGiwlzK0HOCrA0Ibt4qAHgLAfztjBFsQ+7tMjghjdP+lILkKEaNfSmbaWa3
# DATA HOygGhtFHst6PbcdxCU7zNX/zV+CZ9Uarhe2Ub5WM3BcA+cHRXQEZWgmh7Ph4DnQAIyZx6fd1SafPSrEEejOJu0aPwcNMKzpK/4u
# DATA PaJ2Uyc/Ts5v3bpw/GD4zbvJvTvucSw/i978lk9ujML4m5y7wXMCHVm79R3dk2oH2XYHXGSba3dhYx5SUvdD6I2urE5/HqLwxJ9o
# DATA N/b+6XCEYRzD6T2MQE87KblsWdTl4TR1nUKO03P68CIpgAkm51j8Atn9dJ6yzoPicLpJIx0Oj1Fbeo6qU9BFkeJVhtWLUYkl1QOk
# DATA /IWJaQIVGPySu5kap1BYVbvjYsuLUWy2iFnnOvNI0pjws2KxCydmfjRNBljlua3e9BrBVmyrst/Mj7ou891H70l5XowFBD+WbwIW
# DATA LRgFVVr4XTxPzq83k+u0GECAlCygj2eWXSQXTs+5i7LXTAyOlVxLbnZDEDXO8cp2oepfAb6k6jglqHJoEVYHi/VYjL+fHI/6zwst
# DATA f91Xra6ANQJ9hUHDBNXQZ+pCCMaqk8lEa5+ms+FkBp7UrbXV+2rEqoNn3Of76iu98a6PJtf5sXp6NDf5E2hJB7PJVD0/px0O5kd3
# DATA kuyOtZNEzFPMkfPVv7djNm/PeaNA/ee8IheyOzn6Kg6Lk3zQ1Knsj7TvFkXTwe3fVHiaz/vJ6A46/yt59MW91vDoVFEp9Z8X92jG
# DATA VO/Hg9Y4Hz4/OZzMWgVMEAQgyYf9Abiw4LOZWoBcP4GhKbKgpntK3oC37t69bOOOmn08y/tqYTHH7rQPmd5a88mkdTh8TtJ3S7sb
# DATA wuuZWjfoi2pAfXDqzDOtl90nx4TDUrJT9Nsle6XGrrjySp0zNbyQnVf/B/dBA2t8BGY2YxVh9gZsbIWDdXSkfoBIlSpe03uwvbW1
# DATA 8WBvc3uLQrZZhHCYj60E/VXvEOKYeQhhGyg+PocPhfYYOoNOsiBUuuVjuIpAyRFVH/yu1Z0txft2ARduxaMpHfUe9HA+UBuOOgrl
# DATA YwndPK6Ip+vZ4K20iS3EkkY7nYVCeib2TW8DFPLyjMuOgzibtjXjsaG96IiHQyUdBeXZRqEFY8w5kw1tS4xGnw3VaneZG8PLP/Em
# DATA xK7cUEZSSLcICcxf2vYQb49ggLqhKtJteBNHGTELdqmgTbXNGQ1lpJ51a8YZ0IZc/tykeGmzpoa70abibXbu9rIXev/Tw1hFpkMe
# DATA HlvowoHCPs8Ys6HDGeL+UqnNQXqw31m7pVdZX3BJnCCKbYRSI7tioF8P2ZeaxZGRpoQPHk7u+HhOcAGE2IQf0Pzm8AB5nlZouDd/
# DATA XVObOoRYKZjErKzaInUrEh/6EsoOYeNpV4b+mCQdXPJE1U3V6TPaHxd9TUMax+kgR+fxkHU/oxQtsY6j1oJlABDKcMqMQUwPp3WE
# DATA /z3G/6as2xHtZ+EXFWU5my2w1JfD8WDysgGoQfy3CbBaRyYyMKNWvaQAzqPRBGKeMcBKjeqB4m2HE5QFQfUOEFwJn/jkaNZXRL1o
# DATA G6XN1VY+umBV1dVa8autujgJapK2Jom6rKtZImPDEPx2UW8JLi/5K3bM1arPQvG7IUBjA/5y5aQUOBXelKRGCkrrzQ86h9qljQWA
# DATA CVSAp9Pnsz6epYTSF/KY0F8M/II13h0dcvQJBbUF7NhEp0xty8QFZbux4SIwQya1hOKKhLh7aTH3mQD1onrVWoDgBT106yZpt0K+
# DATA lHVl4emik47AJnQolixWijLvdxBr5iKNk7XoQslG1SxdrUWeI/hz7e4p9UFTAZlWgtWtHFgB0NpGO4TBqVWRIvJqt5MfLwgqK+Hy
# DATA +n48aKIlajLrYzyItkq1Tz8FS9AUHH262BRFfiDCzvHwVTdt415sxdJreKjfxwOL9g11e2jf0BqNmTRSVvGnQzhMB2kmnBIGlMiW
# DATA sak1ECJzdOacwElBcb2cyNp858sLhU5Wb0vohOyABs+Zne1lF3FW0fZ/BRuWXdZv+m6vegg6JjRctl+eDJUMmqpnLiCSetApS7lF
# DATA gw7Ce/Rz2jbBa44D94pgBFDka6BjDRDsegs1hmt4PVCSWK5+LSmPACx/kKxOVm/dqpqfp2OI/Eyevv9RItZL1ysjzakhnQZdeL2o
# DATA 6yLjLupC1A2f/MPT9m5vc3dn44OG/kr3FUcjH5YM2P8uHOMbjJOO+Ndtu0Mpm5An7JShYyLYuyjpvD/d5ODuTC/MgHGCWrvl5aUv
# DATA q6OhMS9cd1v3Lqa+KY76oEHFCUFhUCjWbypu9Qw8x6iurJICw4xzTzB31WJ8yrNDfqlFjJA62jQPBYe4BNWoqTL7/Evy8VaScj8z
# DATA P89lQx1rylwDDGgx1ZlaY2te/jUkIKvxFboE20mP45baaluAHnqUu5y9bluMzIKrzkS8Tm4mp4Nh5ypP/9cwgtJRxJ2gvQ3Be/Ir
# DATA WnOZn0orYZkDslFEq2SvwgONNwi4kJ5OXuQOcN9VORRnyehYYnA5Y4u0HkrnS2FqUb9ufSOmFqSgjv0xZEn/43BgM1CHKxleYdZT
# DATA 3Yl6ek2rKP7/15i0/w7Z17vAvS7BvuOTtIypCiddxeIQ29PRPj7zOf4DauaZ5yTDTx12/wSXgo1oDeCT/dbxeuv9dufmwVuZZvyN
# DATA Usv09zKfo/qrgr1cOkfh5FRyXH8naeqAjYFG1YVNBfpEIoT96FqXaQvcuYmCGGs3VXPrwDF44xfe6a8/msN8NIHo3PlEdWQyP8Ho
# DATA XtRxyIhiRXNjTlFMay2CurqKmzjjCPl1GMeNxn6EsR2ImUHxax+yo1tmB96UqQURS+cT5IXjs9SwIvXfTIC6oxeaPLhLmS8Og3kR
# DATA j8JGIdTg7h6nZfQXjW3wtTFeM25nHGZnxWVCGl8gnSyTrsLqS6ZqqfThQkWhx6C8YZtzgZ69wSnprFy6R94cgwOfmrmLyxIlNuOb
# DATA Owja6ksMn1HJueZC2s1YKyeo3u6euBWZZe2+lvfHi2kP9BisKDLxWM7ZhXfaH9ZJu0oYLaRA6h8Wk9FCTS/hnrXb7B9BOp95UcG0
# DATA jzVD4h7hVx2Y5vnJhQASPFIbAaDj0F62f2MGoZZFTqlgWWIAwwX8PKjAJ0Co6q6trT3ymDfPM6R735rM3weH8kjEaIAKyHinyO8f
# DATA bX2/Ae0YXr+EQAdTwEKWmgXTzwuJ/ocylsFfsTODpwP0ZjO7mLKHplcsbKzGrExO1424oaEQGmFrGDwtu0TR1E4lZm5+sPdxlsWb
# DATA 9atwZKiHmzvunMYrIfdKr6JGII05NcF06QdIpWBka/IpC1eud3eWXXpdkfPKxYmtsPYdg1AB96xi7gY6q4Si5XXIObDBAY/wgXgG
# DATA R2yA8zNubz36xM/QaH9vvQf5FB36VHFu/LwJVYkdZ4cxXS8fXvgGTy1yFvjPeNLIquXv0hUXRyGJ7vy6uyMCjVxvR3jETiRfMZJ3
# DATA g3xLnDQd7K0ARbPazT+QO9Fk3/B6wAuFV4sBhsyp2/L8uPUdi6fPm+voZDgazHjT8P6r5CyWJUsOEopjrnuqbsb6Eui9U+DxmVH7
# DATA GNKn+LcDDAq8Ax4irmLwVrp9cCMZ4FybWI2yKHFnVvfURKqLwZmzrEVkXc1gNEfFnrXdRN7BJOIXchbpK75qH09ARtYX84KZd6TN
# DATA WW5QY/C3s9i6hC8eKEHG9ylGLQVjxJZYFsjt+DJGBcP9rVnBSRPndguNko3YhoN4pfiG4zPlEFOMbrpJcJ65jo5fu3f7O3cs+hh8
# DATA Foj7Pi0jb+zhrGiAl0URy94hnEMYA7SpIR/H6JsRbktGA6UqauxEAfFHVl5yxEL4G1/7ShiugCDq4OsGCK4GMh+0AcKXhsJKJoeQ
# DATA Uq6HQ++BI1kX/8xKwh2wHkYErbMrxCj8eAz1iDcFmupJ9G/A37MeZON1Qy7s80offhT0R2oYaiey436RtFr4NSVTZ2S4l5RtDDTl
# DATA zvbDQy060baScbArLUxe5kyyt8lXhHjpGBto06I3Eba4g/1DJRL8DDar646qVRRYi87rfpAZ0NR5/+ikxzD3YkSonoU1v8r87lB1
# DATA XHvlDId7h9vFwKEsbmxJ98kX/GDfgiavNu/dukj9bldvOx62/sZb9K9gwUm5coQwPFTtTTL0p+oPbpX2BIpEAP4AhRHIQ3WtXZyk
# DATA oTRndHYOiaMaHKrGotrT8dCEwwcYRnqpuAMaf2DQkTowysVVCrFUpisRpdChUXWZikonRwjtVayqkEAQuhOkk6rfQd2hBvB5rB6P
# DATA ye2EXTCL/c4thIvdT71Q5MN+cfJszL47SStfPBsjGKlDS2EjUjWgosOUDSCfQEaE/ChJzWY1ZWBcVAI0A1kkHT2NJTqxGDgzHmBI
# DATA DNW3f7ejocSdDYFAiGiRgABjVh7y57Zq9YpoGRWC/+pCoMgohq84bnC6GB/NF4RKdHTSnxXd9P4f/PiddxtZ6tUGJpZ5XkzBZxBb
# DATA VdVDHV4paCXH3DYYAevcVDHcB4sxKisOhe0k/qnnbhyAwyuWXOY+6YIKqw+cZfs2w7f/O9RiEIQl/P6fnN9164cOT2Ygc/UhDS0M
# DATA 6B0I7EOlhn5mKqYID8Zq52eFf9Ms3SbeVuGDbkncJXca+wASnzN0Sl0bRsVNfoknhf+2pJu6jaeqq04Vv28y+XLwdGxzxmVgP/VD
# DATA j9HPbDNF2t/QpHBx/LKno44RNLBFDKRpu0tPwTXL74HfU7TIkYkeKQH9fbn5AvmHcn8iYEsLfjNGk+4z/NuC6y6QcOqdOmLz0qLo
# DATA lYllNRa6zlMTm1Ya1HiQwyyKEdGV6WSIDnPw9h18y5ur46Jv43xgsQPYgTQoUunAp2+BLVJ+ju/kZ1AE1x0/3Xdq9JGtqXw3uVWh
# DATA HDdj1rcXp8YsXuGaXuAKZgjrTIyn2mHYYzUe5DcJMw74s24mzk0MJyH2AA4XSHpRhWwGmzFslgM5zMx5G51TZ263qB/qOQJPaOdU
# DATA 1SOYtRnFmjJfxIUJLvN4YrSILiW+/nRIniCdr0/4nc8g1mXQs5XHhFtzap3SUWtFUCqUi/2kBmrBPlhQEIwRJkzjAOaPDEfkcDIV
# DATA h5gZ8bQJkP+K8mw8jzYE+ShY0DfCsY+8oeNceVHMjQCPoT8v0VvrlbvSHwNIKEZHIZwRXtZ1h1K2nTxB1wKd0S/3AmT00u67xYNE
# DATA KFLwJ7cQJ0TexKka3wlHYzHNyAXfc5PQXwvXDFg9W+EyS6rIzQfznDhjcFRzcnkcPOFGw8Z+m0I6AZHpJaqsIwVBUxnonZdsYb1S
# DATA FkOaDPfRQZSNIZbaE5sl2ZBJEm0lXgpAGVbCjTxC0O5926EJgWmmK9E6G7FK08rjj9yjRDBzt7vpI+O88VkWhwi7SSf+knTn9zZv
# DATA pVtALrFJeYx8gi7exZGSSbSiZSXsZXzqXMqEOE33wVbLZAMcJsYTb3t56kWyxhaa6wivQ40kcjp5AShpRvNL0IziAYcVO3xeIgI1
# DATA wSlGX3wZfKDrKjgFs8EeQF+B8WaZo3hx87LYvhoNzXCel24K0zZsMepzN5EwN5xkmYtJ23EgDuGUaGnIG2xjmYNgllXKWhwZyGkI
# DATA 2debnUbEjjLD0TIFfHdTJxwfDAVwehqqsMIZYtwMbx1dWCaxkka4GzLgbdxdwWE5nFoPA7T3jqa0ITHPUOCjaQiv7lY3cQGA6hn9
# DATA Yyi13uL5I7TLZ9GFsqwWeq23dARdFFs7TeCwfOWaaVM3eA75S+Oid0XWhr+7zOI4tCJcGt+9ytddurDPtEF7tv+NtMQzrcQHJF16
# DATA xT9OL+EnsrS2cEs5UZlZuSe2u2f1gLvBJNTZkP66NgInLPayiflglbmKXXELe05rkT1Ms31z+VY2Rg0arwZBLnyONOqPS7mRZldN
# DATA wYVqsLIVHaPk5zkWCv1ASOeGgiYdk5exv8KVg81cs8l0iFo/wJdrg0YLQVcb+FPjMbcHMkcneAwAeJJfK9clnV/jLp8Q3n/Wcvw1
# DATA W+Cv2YYcBCl55bRdGG7pjplwJ4z38DJnG/BK1L6V5b4+jD3m45Dxn43h1CaNbyF6BSGmqB9okpsSnx9OA+egmEKtzCvI1obSv+4H
# DATA eC9B1Mw1ABgAZ4Ip/In6HyohMtq3KcwyWzYtuApqtGzVPOZlOR9OL9oQbeiQ9Ai3xeLN5M7qd+/JIRuZ6Tg1mIHPxgYn8MmkYKxA
# DATA xC5QDSWt42qsQLdfktCGWDv+hCmqds/D3NHuckDiZxXxoY3vdTBE9McMdpElPkSPDddRq36RhAxgJqFh7ty5zYGlCauyk+uzo9ZR
# DATA X1WhhuvV1lLFrzuUG0ylija/6M+GfVyNxtLgVrVNuKs8LxeJ258qnnWcGmwOzCLJlnfKL185ErVSYfcR0axn9xKcIn2T5e2uX/qX
# DATA YId8pGpdUg6SB9qUna810WTHX2d+k3bCIpuD4DqAQiw7Tk4Pu11vOZysnLJZ9xD6k+CYOYZR3y08X5I7Y0ecisLw1qINceeKKe5T
# DATA JXiEQsm1oqcRBgvuSKf9GfBR8BEn+oHcHvmC2WMd2Fm+gqg4UZN8RFH1h7nJCZFe4npxrMQFaJJ4Y5UJj/qjtqEOOR0PA/IFDM73
# DATA 3qByxAsRa1U4BuGsck/gfSaSs8NnUcHVF1EAtDXxhZMyE+lJPpo6JmTHCcXaMnTvuXzZlbJB713bVRRK+dn4a8BSBmIAhYNddr0a
# DATA jVh1Bg0LNLhoBZfAK3Zqy2IHh5eqZJpr3oOpszXWONqm8C9ypNFSIW9l5d97ENRSSB1NjkywPkNBHx+N5yMyqauXPXYC1e3DszR0
# DATA ljJFTbrC0B3UlGGf0Ac7G+t72gV05+FHO8vcQ8GAcU8bMNwwBM+d07b/+/bldB1rL+vUCVMGSUb0zEkPQFyn9jGuoPR4pecwX72N
# DATA j23xM3DdiuMQALQBWAedaYur13oUEKGDHzw4Wv00apS9QuRkOfgKx/fogyPimYsOtjSEECtDZLwrSlNLRbEeV8bM3oAPpdylrhom
# DATA IIWmTFF8Cn9qxCxfDMApETqv4v+kvW+rHJ+ubFFbqbA8SD2b0Hsaw95K8Mq/vl7GOe0SynA2aG5NpKtfqAAPxYz7Nlji06EitqF/
# DATA o4OD02tWX97h1u+vcRZOWtl58r2n7msoxP1gaJNQ4W+GADuV+naQRT0M8OOmzRhX33Trb9aB79ogc0L5fiDVuhHrkB3jT8s2T/UG
# DATA qtgjVRNZuRfecBLLJ7J8MiO9KGP9/q4smW83oLGwATMhpa6NjXU18sw9QfVSWVzluJFSWoij+Qgp87DQ+GAtJdChcnF5wgghnAk4
# DATA ujS9ykGVei9wR26DbvPT/KxoSA4Z4xilYZ2RYfZV8+OWuldB5kW3cRuipHrQWKara3odiiZMtAnVZqeoRluJ5EFkNMeSJHQyvWcb
# DATA 053oG30Df7U3trY3tvaaifm1t/H4yd4n5sHGx5u7e1WZBctJJR0AzyZKC6jIPcUoG7cWwiczuZN0Zk2XgjpI/RprQhj6vzpYCIdr
# DATA uzYdg3oV49dxn91Ss1c0Qtec/RLkGcdy5QPQRJHd/Rj6ZaA0R66pqSxSfklwtjdt5bSkBjiKMJ7Vjd72mr9qELe/dpeL5Y71Ow6W
# DATA I0tGI7xxo9fp4VUsm1/veL4OwJ+ynsSX/WuJuUaASA0w4KL9u9D+JIlaEYQfBCkBlicAUPMHOoAAuQU1Ew6cVaV1kooHAC540fZe
# DATA yfv2EjgrujUTnTfEkbcW1nr6KbAxRi58e1XNE/bYPYzTWf5iOFkUvUiQUlQBI7FM0OATL2UmB40N5wZg2q4TwqPIxsuM2MIcHgOo
# DATA D7OhmGq1O2SsHesXiVDW1jcT90y9jxLtxUjfON0C7XlwAfXcNk0TBpo/1mipz0UJbr+4m8i33aA5lIDdqerK8TCSiIVnagpYaosm
# DATA vhJpykkxUJlCYP8G/3Hr1oEGFSVbr5vzozzfR7MqR4E70W8ItAzyCVqhA21oM4kGQ4IkehBYirEal9uUQ4nWOP0CfWiCwbHnhAKB
# DATA tfp4fjJi2EL1hf3THvOUINW6gQTCmyliEkAERXzm6qyQrzr2G4yjnZWkKvKPBOJiObu+pDnTeU/eFZX5YCiRTYAHvteDBen1XFIZ
# DATA XOfP2fOmYzxCiuKEjnhH73bhUNdxdrxLJjv+oRKEqiNO9EXZPLmToh2DXLoDka7ym5LZcPa/yL6CzzN/DsnqZOxLV7kOhiXzsT7P
# DATA V70VE0i7lGIiEkxwi4xeK70d5l0rA710yTkQn0U/sVpeYzRGxOo2hkbHcBL5GIqM9/FrZ63Le7VjksAPkl30FTxyAfSh5VQCklWV
# DATA IsX71lw1/H0kwOUDrNStLNs8EQZRd/eWfBpIwM55i+Q1xxTmV0puju+9RNmEhe9k90ahmyYD9yPPi2L8eFHRav+USc6gRTQN7xAQ
# DATA UNPiMBv6Dvh52hRxXOYH2mIwUHQ4F40YYMqDim63uNHKIkg8W1NyTQ6Tnq9WftyfDv1PITF5vPBwjLbf4IPKAeA6t9TtsDVlIQ+/
# DATA C1PUVVYTmEPKmnMis3XGcyobS3uOCcp1VoeuWcmO7+VqxL99sqqKjHGU5FzrgpsJ5zzHqdI428eJb3k5CNTsKBLix8w195XcCCIx
# DATA VymZJBWjI6SmNi4floVfO1CScFvrlKcRT3dY/PfSX0amTp4SmfaF7qASjAG/FJcHV14MUNw4xNJeXsMh+X3xjqhENnLwC7ye6Ill
# DATA SIAajcH6u8SCaYirwgq3GRaiGB63D07clrO14sR+mQ1luR3lK7GlRCwZ+gS2nctnyZ0zjJTL3tAp3J07xsTcX0VAybIoMoQAx5aQ
# DATA 9a6aCq0ZOL5lvOMfs8pU71iPK1hctUodRBw53/f8gOwux8NXEBqqetyiRRVQaC8mkIIJjHM3UU87U9JKkfSPZpPCZjiZ2bwugebo
# DATA G9Dm6GYvrWu6ct9gPoS/i+MyU9fnxfFx8XDNoKKy5BXSG4RhKeN+IJGdRIJNPKRin4CFgH0ZiKF6/IuLCwYG827uwa5eBuQ21GlK
# DATA dhYwMT55JTTYY25hXEPkzisoWair5sSMnhZ5yTmM09pLaRL9jsME+mSxErXH6Nt8vimUbhjt6hA8Ns9V0stOHRKumUdUZZfVQZ96
# DATA ACKwlzSadiTr8HHSIfQQPBC98FMHktxDj3VdAS8BBu9UVm3tE9MABWWSiHKofk+z48YjNeORzhWAudHyNmbkzdQV0WOAlxVv84vU
# DATA NKVMTnug1uRaX93BKtVSMFy1Ikb+KlQOYrmZp2xuyoNGaxi/S2gS3VC/amK0TPNdokGim0qwp73sBhi3ikWM8u8gsxkEm8thckon
# DATA srksbvNylYd0sep0oMRfds33trZMuhewaVMF+COoRnro4tHr4dteD7QhvR6vOalGVr71r+x/6BwOZ6s9Pfu62lhV/7t35w7+q/7n
# DATA /ru2euve6l39jJ6rZ2/f+Vay+k1MwAJc+FXz3/rX+T++yWgd4Ir+XcxXEKSAXeFHw0N96fGc4/VTUDkV+hd6JOkfJ/3iRH1vfs5P
# DATA R/pvIJ/670lBLYKaVzT3BLW+Txaz/AkAosFP/cXMdLfIj5RYZZoHymP+PjOPF+o+owjBg/W99UfbH/SerO99qMUba3axnmCpORs9
# DATA Je70R5PnFLoAHuq6DnRSTyCPzI1E7do7/A+Weby+tfn+xu6eKYTxMfgKPLcerdPTe/QIoQQQ99Y+s37wCWXHErWjt9fm1gfmG/Xe
# DATA faE/vHcn0jlT6uHGE5yG76zs7qke9bbWH2P8SNvktyMmt/KH2093ttYfRQq0RDJULoy3qEhVFA2xs/FgY/PJnilgazpUguliypVs
# DATA P3rY2917+h6AFKbvXBtMcJPhBnr3HfhvMuqPn3ev5+Pr776D+b4RGy+fd68jZrJ6irHl73Lo5Ds36ec7U/0Ebls2sOadm9N337mJ
# DATA 1UNg5ObDja29zfc3N3Yo6vZocjodAndGrEsNdIk4l3fevnj2Q7U1Ptz4OFL2GJ287t2hMnvb39/YKi11+xaV2vh4b2Nrd3N7axet
# DATA fW3oFQbKHhUFpXunf4oXz/Hf+as5P0ZhNG2/4vIv80N1VIfHSsBJL9TuPxr1iyLZVZNNVwd7izB2gUKbC3ohrq6PqbsUT7caS5e1
# DATA oaY36cOnTx5tPoCN+Ie721u972984tjZ4si5Lmou9x1mgiC6O1E7slBQEaDu4dk88D5l5OIoHrfnmFgDoLcnEHp1im8JBcqXCBj5
# DATA w1w83cmPFhhlSesUcSAN5nFz6wfrjzYf4iyqOy5SVvxGTw+SOA9e2kN/4vSlEvTVpNBiEGr1a+07qB9Knz3DaGt8UdGxp1u76+9v
# DATA 9NZ3dzf2kASnmZPsQhJ6mVIUrjzxnBdweScQ8msa/lpDVZksGIBXdddHjgTsqhiS7XrrhxrM1vzZa+NB/+5dBLTtz+ZRnEt4AZNw
# DATA TpGu7XZ6QQH2s7lAHm3Hc4x73Wh8r6NY7Y+ns/GP+4tXPx4vRj9W9GJ/TXXrx6PpHP/IVKFn7faN7HvcK7jhtjfDa9Ax98LNDZKZ
# DATA 6P9icXw8fKW270u4mmjNhiVC2RVWNAIi3htMUM6+9L5zlpX33rvJrbu3axyBh9uP1ze3YgkaDTHDGtsz1eJwiuujVosO+3Aw7quf
# DATA +uz3i6PhUP3miSrD9L3MCdXdk2dUguZSJ3m4GnKtAoBZbQnJmu6tXeg3uEsUq5NGnvKIdZhsKGtJt86B1U6zLLvsxEdpNOiGg0QF
# DATA jnvlV5ABR29yuPWZmtpqp51MZjX2NWE82W39//eMODAd6lLenyuyCS/Abj4n8ReeDQ/VVBaoBAD9/qs7q6tLWDZO0O4njx9tbn3f
# DATA DUyJJ6ypTi6zpDG5KOtbD5R4vb3jNtqYFBS/AZd8BFEmU095k1Ef3MpUPFUpdurM1kc7m+gmWDIEO29dMW8ibKVAsIM3n03szNb2
# DATA Xk99uPFA9eOTS3cEvVCunuundg9VfU8fre/gdac0XU+PDF1EUTCSEduOZdWStMeqg4PDbY42gz/ckEf8wDVBjylcks9yXBXbO+1/
# DATA mtskSTanE4LN3r3rdNv+WX6skKLZVgOyho3iWEVTdsCxOXR7SOOGTpROKZrdejQpNh8M/fZcVWelPmM4scJQ6Q47dA5Tx9yuNp54
# DATA 6mWXuqre9I4HXWox0J7bgURiucpSM3EjkfxM5viE1smKflQq1MGKeXSieujEqruTstQRsDRY3e4KeQJ4A/jJrsoPjnBBOx710RPI
# DATA nR3NaCbgV2qnhdhL8Pq9za11RYLgZcyc2xNJsrC5TKSrUrJb3j+NpGQwGAdUombSKp0VQRAv+8gFMLDPl6Wj8uka6ncebT7e3AsT
# DATA UHFvy1JQ9Y/n+Wzp6GKJqjAGxfZ5OJ40vSHI36cQq9obU9aGBrZqvjK/6CPz03xTIVzh+B98uL71wcbDMPdVCQiHQ2I63iY2wX6O
# DATA R4MWBq4ZYaDjIjy4BnZhnI1v6OrjvlJNP4g4680b3kditzRIx4xi7P5ax4Nw1+msbBtwAcTKDd2JAXtUUoUoFcSWYqJrJYCIVrRc
# DATA UZIqs3tfRpiiJbaduzSeR0BzmMmQ08lXyP4qEgKKdrPlPuMl9PlyFtel2yO0q8oj7M63eBNhp3TOAr4Z5eK8JqBl0zr5Rky9N+2f
# DATA QRngVhTVK1T+DpBHoMuvzqhY515PlI3rfLy5u7u59UF4u3e6y7ilXd1vX9VoAdSezSgljgtmp7N3pLpZ0PrB74DFYUMStYrTVGg9
# DATA Cxdws+RQXmx8gYh1/BT43xIupzUBzpw8VP/KtDWq+KwPDqzUxr7InmGS6zAcIkCioXUXDFTkbdzg7/lcpvmL/ijNKjDtbTXtw8ng
# DATA rIlVPZjga0K5xyx7XrG2m3VPcduvYOjA33gsPIoedN9v20thPp014EPCz6fPvoK+zPrgogMVG92XVHTH1dW7Z+N5/1VUS634sJrG
# DATA yyusI32MaMZQMdZ/mTFglHOE655NKXix0EVGA6i4RDVJmn1MooenIp+zcHUNrDTF0Ul+2teRCAUpf3E3QaF9/f7AT97ovvUOVq2Z
# DATA 0iLU5GXB5op97sNByUigqMjs4Cj34R3q9h1b5RW7FDEYqfrxbq2acVH1wj56k62e8FwPBxh8CQY9ihgxwSoIlwxIIjj/AdcK29iH
# DATA yg5chbM1/kklqy6LxcwvqyGNtafVtV6bYMTyEurx0zapoU3KDP0cNvtp/9XwdHFalgNLJrzycl3xhHNNxmynKwQ9ZsNM59oquAA1
# DATA vFm9fW81O8iyKxAbCcDCYMw4e7RMVRlIGKHHbAJ4fVvvU8KL0RvVWtAv00P8wAGIGQ0Qche2m4sbQ/KKiJEjwMFolBzZ11zcZT1C
# DATA 9bB9pOQvaAoCa8e6UR6fGD43ZjdK+uzV6ioquHU/eJfwT594Z0sg9S4/QRpc+fyc9PsXF053tGCPoxQ2LzRgZ3Vleqq6pwjPg40P
# DATA tx893NjpATr6xsd7Xk9o5iBIqeHNq6sUTjE9FfVCm7doK8Kk3lm9E38VpR7naf9wspgbmzz+uikauGgPMbdeji4RvE1raTp3Nv7D
# DATA U3W5fKgk1Q82dq346ADoFbw7PVwl8KIbgw8mqMRQXjbx2Gb7uk/0fWTsmV1x22olJ1kTbJ1wk26ntUYD4rZat0ePNsGIGBryDQU9
# DATA IIJQaijyZH2dovpckbCOoWqaqJH/YAV/yC4kF/JuEyToqfN8YNVh6I1JzAjtl4EvBExYRx8BK62LI9JEtxWNC0TVNJM/WUzm7I2c
# DATA GdIQHBoLVZELcOQKusSOopLEairFyex4rxhr6nKy4UY0sEFQzxXx58VpVYXV319BjtvZ2AK6IMW42N6h5UM/LjPvai7UEs21/poe
# DATA g/zH9mleZilTedvEpCXimjThcGWaiPnq+1vbH20RZdWSldt5sd+KfV39gdl6xnR6Nj6SijCh6+pGdF31dBTfmPo70FygIgmGFFM4
# DATA RPXbVUobGTBOInugtLmENvujHTlYJyJp4+MHj752NTerfiCSqUTZzcpfGjZeSPxXx6NFceLiPlZtF9cC4emWfVWUWbtAB83LQbRg
# DATA 4Lh98G5viLAJ9vvIx4XiRj10tehyXi2gaD3ACOSEuEWudlRfLXnRhUAkNTWdNNN5G7PgBsv9UB+cDo94amVnSnYBnL7JrD87S8j6
# DATA KZ1DhfsjTnsLcPTBw7QN/7mjGMlJzuk/eTua2pr+jERUwRVavPpHeYnKkddOsyvRP+trUQ3OEPuayYSgGMXsqOfQAXUoi3mvhDRY
# DATA ytaWrwIawMSX2iwxtjL0hClndgK/iBoSnAn/6kybDrxZqUlTdIxnL64CVScN7pETk62NQn9pFBTk59hB6II5mZfGtUpMniN1hxQJ
# DATA c+aTOernKFYX0NU5Cy43pG6FIs0tv++4N6oZwCVMkeRygfZ0Mm1k3obXZd0ALYclOfaaGmTMWUGqv/TAlPI/+u5r5YDq7WyYM9Mp
# DATA 0Fg/E7wNhip/+TnxeGTh0LneTtQnEF6iwFxaSircaGMoYY0u3J4LOiiycInfTUIP806px1lcuNvb2QhNo/6ZgsQ4OOzkJo0EFyg+
# DATA BLJXUSm0WKkvR5OXOsK6iCGxyOw+8+GLXLMB/bs3nzQYHBwC3NTea2RlE1jtfoSL+SZeWWUWoDjUjh0YrqjJQJbaCO2mGXVW/r0+
# DATA yvp7lrhwF4C5Ov5lOdBPDftViXFRZA/wAiBaRL86lS6PV9yEljq+1XW6Ulp6MHyeF0CpOSqmXZz0b9291yiv/+twrIiCLL2Bs0Xs
# DATA f5dwwChZ26/QKeOauzzoA6EfDMcTPIKOT4T8Qv3MOks9Zuu4OJSfQ5tb3u155WfEcM3Hy/t4yIgL0rnkVN137929e/te09aULXcQ
# DATA 5vXBGpc3/KYTZI9OmwBuG9jw8o/szLZIZ1zjO1J4mQla+5oXv54rT0lHv3FPnq9y9AH7QTBKy3nC4fAeUFcr+qshA4mjaoJSsekS
# DATA Tg8sIXsk21zitLqNxaMsk/0z+hoEDXIVNsaLXaIBO77tMfwXT1x3TJfSdy+MQcxcRRMmoVO94r6R3oC7G3tn+t24olX00+GYtLKs
# DATA 1ULFLKq1rM0OXqu7TWi7u5od1T7GxvGhD86HSAx+c5Eh7tuO17EW+p8EQT9G24gFeSIOcNbcRxHDEBVg5a6d+2AIxlbmfBCxmZW2
# DATA gavhjffDjY/DgWK5WoEhFDGwZ1WfVovN8tFwnDgdDo1sMQNbxF6P1VV2Hktcyqgpe17DaREYTg5uvNPR5AxQ9GIaSPtW3WVM9Kwj
# DATA AWO6wBkGw0Y2cOvFms7m6SqSpC6Uqgh8nDaQ/HiRJWG0iucanAP0D9aHW5b+vqx1EYaaBgEvT/IZwoWyL0lJxow423nv6e4noc+I
# DATA c6uXsq0ElqoSqiM6utgMSW3EeB5JQ86x6KfFi6PZPHhLjzFMWsksrus3vXqkdsZ7jyC321odDV2AVOZcLepkRFPzIn5vvRcsVnVa
# DATA k8sskvHYvLybpuoLJrtojPJjiIIcPj+Zu4y2OCvaQIkVrTl18jYqBrt4lYYcFo8e4ZQND1kLTDAH7QcPHz3ipFWLIu8h3IEAFTpe
# DATA jBmFxGwproKQTNUG6c9vqW2FoW66k+arsrzUtkO6aLs/e449Am0c9+2oh+Ck5hc4f/Sm4sGS1wv1/sBtBdBxIPK+61QS6kdh7vF+
# DATA CH/0tK5Xv6U1gdf4Vy+iRNUtNpwKUDBmlT68oHTWTacatxS+0cVuYcZXP4qNptTkjCVEYD0+tWq0qNbQhwUgtNek39n9ZNfk3kGa
# DATA Zn5tP9na3tt9+uTJRcUa0sHgw9M4QndX0PwpPmqeWBMK5lIiB0lQsBRzdThgphzttX5vd6JmLqa8pxYWb2Ka4bhvxgaoV9b3Nre3
# DATA SNeyaxFL6x+yyBlZerhKT8/SExQdzfre9uPNBz1tTFb8tvd0a/0H65uPwJ1c+gR9I8et7pELjh0tOylm8M/g6MkNA8XE716J4cgc
# DATA Ra9KeczYKZjPWVipW1ruNf5kzUfHtSGtVccxXNWlx8gATZUyaLRloVAZO2YrIYu92n4i8xbPnDQKeKeR7UnXtFt021+nnjaXe58Y
# DATA kkFYKohjKMRL1/BpXFiIUAjQhSgiJZkabGW6lzeTlForUvjbCKVwnXPojW6vKypBX0p6DmK/X3nBhgVd2nqP8PuaIdzvrT/4/tMn
# DATA iHtbFZJOqQgDYT2uApgA9CZY6hS5A88zdL4S3waW6KhqYNZ/qa/ZJXcE53ZgcXo8t5Gqm3+YvkNDPzj5iUxOD+v8dJQrScvZQP3Z
# DATA 0QnYBTpl+gcuoPoqkX4qNBJfgU7BdtCoEJqM0vdN6xIYxShQKfCl3nYUawh3XBlOSTVEhnut5UPsOF3ty4t6qI7QE4JTdhCkuWtE
# DATA tQNcerl6gAtmWX0NAZ3YVEoydmfZU+BckimMwd+GsnDJ4YiWziLZbsyG9WgBRA3I043krv8yJJ8otlglD0/MMqmLyZerVA2bEPzB
# DATA U+HZ2IaY5oLCK2fgVpM7h11wkWYyn3yaKxFyMho0k3H+klEim8yiJHKHXocYaVuxOTZKuk6B3aJpR8wTLMICUg/yFzCn4hv3Za1b
# DATA Kc0x6sM+2d3beCxkQL09nCbUZmkI9DJwAcIpEm4NXjQ9V4PR/qurbmRP2UoKNU58S5uAlWhJlwYbrbUhop1kTdPRTiU9CzE/JTHr
# DATA RCiZpsQd3DLh57T3O8mbHKWLzPcd0vxJ7zNylnF4aPry5UsKYYNNqMhWfKdCAfXicnHMzBC9+cV9of7mI8TyEmdZArFB7nbIiDIa
# DATA 8LQpeSp/qf6GA+dMIZTZ/Qpm0KtVLwqf7ZQONzzAPy5kDJbZTcibtRuvh3x4I7m1bAbNF9Larv31nJWTMITk3BkFdiKZ6Hg4HhYn
# DATA ZfTM0YPyDUJ4zOaHsPl96Qt3jszH9Two4jgHYokYZRBp5epQlKDpqPbRpajIt2n382gyJ/cFvdIdQTWJqiESUsyZnKlcU0+Nr3+s
# DATA 14EuZMt8Kd7gDFU0blR7XEWTZj2LRD7TjchlNDJ6kRe5afdfkG26KLyMSswbl2wlquaP1QkZo69c6Z6VKkkuHpr/9IsrWwC5gmbJ
# DATA cXxzsZvImUvHmGoxwWoK+mQkcUtOvjqZvIbZDjvrCamIwxlasahoFpfdxWAPdN4AuQtiknt4iY5J0zUF+jiyny/hwyocNBPzgxYh
# DATA IvJHZwsWr4ZAj8VKLxG0yLVvEVzctBqNu/IA7yyVlOipqR63rvMyN469nfWt3fUHezZaSUPAxwzi9lKDUmnp7cm9OnBFpPqswzfc
# DATA jblyGWE08qlgO1ZEtJxlKdfLX02VKIsRkmIfrPg5kJxFZ5R6unjCudGVvOG69OqoR5ZdRI4WM9Rhdd9IhmI70QvNnaBNh+81+bdd
# DATA /kwbJiHpF5Q3/iSYPiI+ncE1VHff3CftebcZjka4Wey84xucma7uwFK1P82rK+pSxlhBdFaqBJEqXZLcHY4YcAkVAdc1MHNvJBuj
# DATA YC0lTkIPPBs+x2Aw92i5n664RvFwXFRLVr3pL3nbt2fsee7IcXp5YdYppxlPRNQOYm5EPFJ5G4r38Qr9tGKj20oz8Q+AL0rHjwnc
# DATA N7xR8gferi4fu92Wkes1dtU2GpFxUb6NCKOipz7qXqk4GpjqqX1Tp7txL9FJQYGa4XmooEXN6JHBMeO8y+22ZOLFElVoeC4zlMgA
# DATA JAnEDtbjKmybebD9g42dTyCk/P1Hmw/20qyKbpnhLj9e4bDClQwXh2ydJSTLnHbTJ8xDxR8vpZaVA/4meSMXuGYYjpvUu5yL1UKf
# DATA jfCm5VkZdRSYlSUqjyhrI2xpVn9mpcKPNNbh/Pot6R7wdU1aCP2l4EvfOd9BWGmk2Wds71r9TpI+z8f5DLek+lCfE0/vYzwVO0Zg
# DATA M76LS4SRC31LVpfk+bA/omhrfVodNxx+WB6HZlwy4lFfl4lzNjqHy4Q66w5+RbFejppGx1hcPryLzB+GQTBkALhcxQK3joczDDIZ
# DATA Q0oqLuH7S2g7PxYtT3LtLYr/pUVXlAAbcG0Mm672vg4cZLzQLWqubuhWLHzkDWGwQwDjd8km6ESWXCN3W527JKs50ECb5yw4SE9i
# DATA foPAKNZvGbJYUVUsJKxejxxDc1nHnLGjUk//CpRxprfNEGgve9MRxMKF68QBVPkYAihbPnsR8+V14fy0zsBnqq5tcaVkMlhJmYUV
# DATA ihBdZgbwZlGA3cZ0DnRsJKOCAYHj50VgHzGOiDXkq2MHPsPhZ4ZzSZbByW8Zn0PcoHysjm46U0RzcorxIRhzrsEBxEVNmiArUT0g
# DATA ehwUjlyVoU2Hk8ko4gqvO2HVYuYReQFQ18yNOxoQYFBHauujAA5oY9eA1Nk1cxx2HIObPRtWlRNxMefLmC1dV3Vtw78D7bWalZji
# DATA 2glBp+m2cS5cG/z2JQNTqEqqkIQpej6xlLzKd8s9owLbEOEtQo+FKOfcRFaEvdpvlWSRMvd/HQD1Imf1Tx1jlemU/s6/rIhJjlLv
# DATA GiSDEDYCimHuXtFwLkkuTO/cgBmXJohC4vmBJBOiCD87uPBjPeSGuvIGqreJLqV2jPCB2DUjMoq4CrVcbK7fedLWRfYvSVk0RfAW
# DATA lMPnTgNloW+QyVPeA5v1vjKRfhXCQ9P/3Lxxwv9KO1C5VWL3fHjGKE7OZFxlqitAowi5ezI8Ijfi4UB9ODwe5jM05YifjCalu99Y
# DATA vkksdidIpvBEVNfthnw8s4rMIh9pvX6jJr/36A3xf07F2KYhNnikBG9mWGZXsEz8Sr9xbu66R1ForUvDa0nwSQdjS7cjMLZsbP+n
# DATA OUgQPq5PYP+PcNhKLwBfhvXdhFhJFKYEcT+7LCrlvD9Tdx4MAId+30wCvAxmZVTQQOqXdkDCG+Enpie+56uF4Lpzxx0AQ3hY3Lpz
# DATA Hv0NiQLEgIWK8FLK9ed5e/Z8NDlspDfSLLtoAvJfd9Q/PRz0sVjHzwDX1LlcaAgxXa2PoTLOWTEWuvNUuEs5Ea4ds41trGtHy7bx
# DATA wGiOeexoWEGPDJYBfTrquOUb46KsdXbYkr4ZDil13H7MDJX4/tRR3kV9fxxDhdHjXIv4iNQNPpfa8Ms6OvYcC6Z4FGSBlPIV08VB
# DATA KuTIKPdBEpjyTSgqjkU878rEs7LN50hfkTFZuUvPlBS7NJYipkkPL2tUsGlUiz3bWun9LArNHn5d7ocQKV77ZvXBxtbGzrowKH+t
# DATA l6ur3j+snV/0iEplXmQFFxVxI7JRDTFd04NCV4ZhOpeKr0jrXn3A96j0ppk5l8qqcnEPqSpIH+NJ0HuysfXQRde19o4SKfkyqp3Q
# DATA tBHZsDi+ml4TXFOtcdr9HSGFbLAmQajcJh9zVaR58TxHnPGawtpkCHxbPwN/WmpRD+yNrOFMjwY9b12ivvx8cabGl/vp2Igl2YS/
# DATA SO5ruVp6zP71weux095SedPGa9VlYbxprCWy6fXBeO87h76ar9H3b6g2cFUG3jQ6Vw9v0kocl7FOh8vZIUulAkJPB6wNNYRKhH3h
# DATA 5h9V8uIMXaWe49/t9dnzBUz2E3zTELDS3XSTGHhyuBgPFBtPFPnrjxIgsppdFEgYJ4t5gvMGmi/IwAB9LtomETLUDIjmvT431khb
# DATA LYnMBprL7hOjSCj7gqTNyjICiUVNQl/NjFGzVn5Hs9eakdtnvf6wBATs5YgmjISJudo41a3BHF3hM942tTuoyXNLbCLNhxGCjb/D
# DATA f+DLAjdMFk0vDq/b0PHg/NMBDpUC6GyBn3HHA7cdfOlk37QOAepNjL34ZbQYqn+zkrzSMsfDpnhaO69qLH+yUJ0pErE7kShGp7Jp
# DATA 9r7ZCtALb58G8+SInO4ENJ3ZapZOAr+JKlNDO//yebZzVm++/Mnh7/t2CgfJYqzuZjCTsGWg6kWhqGrJnDg2k+icaOMJ/rDGC7kF
# DATA qmZlOhuqIyGgmanpOtjMWcA6VpcZuiLIIUEHzlMswUwF/4ZLf9gfJRfDPbcLSATFXF3nZ0GH1hTJN8fVpLcBZZxN6SISBJiTerAS
# DATA t7M6VUDaALi4Ij5Rr4eqrl4PVqPXYz8F6JqSb+cN5Dlqwr71+/sfcCfcR1pL2Z6efdVtrKr/3btzB/9V/3P+vbW2dvvO7bf1M3q+
# DATA tvb223e/lax+ExOwAJQK1fy3/nX+z88Yd36d1FzXO2vN6yiyXO/sn18fDq53rqOAOFd0Rh25683rmFtDPX79t1/+5Mu/eP35l3/2
# DATA +pevf/Xln3350y9/8vrnyevPk9e/U3/99ss/Vc/Uk9dfwF+vP3v9W/WxEJygiv9Dvf7n1/+gCv+k5Ktmov79C9XCb778a1Xk9a/h
# DATA lWpUFVVV/gpaU//3K/X011/+THXjp+rfv1EfUo2q+G+//Cv18hevP2+r5lEVdr1zfl1nflGdeOfaYIKAE5iq491nz8bvwB/JSElq
# DATA 3WfPrudj9Z933znJ+4N33znN533Mq1Tkc3iJWjh8j2/g8MPjF8P8JQAwqT+1Jg4evxwO5ifdgZJOj/IW/mhqm0OrUEJj3l2zdZ3M
# DATA 59MW8IkX8OkDqqW1C9nWhvOz1pPJaHh05jXAwlyrmB0lz9IiHx0/S+8nNOX+w/nZKPeeDU+fO0/QKa9zP5kc/rFafn41VswPCh/2
# DATA i7yl+iIeAfxLi8Q1+zScHbEJvP6vJy+GxQKl53l+OJl8mmCSHSUtPz+Bu82JYkgnk9GgQJY6P1ESdl+x16Q4BQGcLiWQJzsBvbp6
# DATA rtjbaZL3CzCEzCfAXNvJ7nwxOMNvJ7PBcAwAT4xZqwRDEM1PAXoSe41b/d0noDMHMekY/FSSHyf/YTHM58mLyUiJkO/cpELvoGfQ
# DATA LB/BMIZHNDLV3WP4fbNfqP1S3ITn7eLFc3iHsimUPVXV3/x/2XvXJUeO61z0Vcohy+wWAQyqcO/mjPbwJnGbpLg5lBgOUT8KQKFR
# DATA GgAFVgHd0xpPBCXZ1tkhx9EOn4jjOI4427F/nP+ULG7TulAR9gt0v4Kf5KxvrcysrMKl0T3dPTOclEg2UKjKysvKXF+uzPw+uvjq
# DATA o+mE32qnxK2UjaNosS49NEFtkGWXfIxXFPVj0hQg61+55ce4AxOEKL332h25kT5wT0A3gUghmwgHk/C4PVRw6tRZJpQk5+lhPLdz
# DATA 8w24Qdz0gH5A6yg7eO1OKL0Nb7We72OCUihOvoiIZIqtQmnMwmPCOnFYnYR9qZb3gL/ocnwUKuPDGzak973jKEU/5rSsuzKynzjK
# DATA zH0P5iE6sKeul2+HCZp7P4Q9niTpQ24bvvUO5UdVKgosEHOIR3X9vKYEpfKqmGNVCU/IyOTf+2gcUhPOga3N0TkycfpMmG9Wo+T9
# DATA e6/N6bbIw7PUPU69cXhMH5JjRImhVzjmDgABSv4ZrcFwFZaa1Dx6lqbfvPGOED31tgW62GmyRNPhYR3w0l2X3jq/99owPs7zLUND
# DATA VraM/nKxKHWYYlO8TmBVv6Yf0fwZzL6qokupYCEymQ2pVxfS26XR7lBeYedS22uqXV2QSg/ufS/15jFlbDmnSqKhZbSkSkmSCao7
# DATA QHW/EU4GS174HE0SnkVEoewk93i094ZpeIIRBzsIUcPUXsY4vGESSVMOowV4EWkmQhh4ib5FGccKM1PkMGXSICGoHyOYLrV+Gfsz
# DATA 5b0Dg7v32oimBLDEebFHkXXZVYHoscw2kG6ueEXp0Y33dNsXspLLp+GZ+zyy/0U4nR8C9x+Hg1NkyPv3f/UulX9pNZ3rOxiU0J+U
# DATA Lyenn7/WeXvn7S/y9mKWV3Dy1+zjr+biL/bwL5CDv2b/vpN7v5x3vxXnLhZpF9849OenB/GAf7HvpJE+ySLtQe9rtylhQXoje3ft
# DATA P+0iA9eEeTGTkTpqSWUns+LwjGoiVQWDOGXny4HAUkVw9TCk0S4447DcJApTFg2YktMmy5pU2AFTIeJpNPT6y3iyQAkwPmZSZMrp
# DATA 9zM8wmhL50+XAG/IPfpA44GsDAgEDiSzyWnNe2ehMdwA6uTw+Kg4clscsc6XxzUUCIfwMBym5CyiUaoMC9DXs4wZk7wHUfTQ+5Rs
# DATA BdvC9CLFOJrMOeaFTHrhaIRWAiAJR9Hi1JTwr5JlmvtoVTRCOpmXLmcGavaxrSpKa95bStIIVYpyLOdAK8CZ2gph4xljGLoBYg0J
# DATA QBINDxnuCSeni3jA6IbKFqUL7BU4oiKE2MehN9EhrcE4Gjzk0CkvEXH4tJCZ//zs/8lUWREt5v1F2SCZUzqMJ602q3lvoP09Xt9n
# DATA bg0q2ClKrtLCE8jqMV4RTamlRjpRjtxSXw9jGosmUYVxIPRSAJSlbmd5zqlPLLix6Rm6w9SIx0cQlGHN772ZnMwE5qEiZQ/bgCwG
# DATA e+NKWRM7lVsygHDKKvVyjHCDSAx9nGTStNi9mDLEfxhF87xTh4MBsP8kQWcYDPj6ERKKwcUIiieuTPIeSCeree8nfN+SW41uj1Ju
# DATA MtSl6VFIdI4MjyM9SJD5vIfRJl5IEShpu7tQjS3JuNnMVW/VvTJ6RGARRTyhxExVjHjyUmjIdyjHZgNUBhoR7PsbygDj4SALtVAa
# DATA 6xOswxBZrHmvY/CRPQxokhR+MaKxRZkrvQcnxfg3MSmF9q88zdnN2ew0w9kRJt8a2L8K1r8GqF8ETYT3v/W4nzwi+PITCOX02Uqr
# DATA dOUJHnpMiCeZTKr9iObCcZIeZFNKevwE6T6ehilZw0H9ECslRylCPwfHYbpXrc7DeZTuHw6SCT0ilwiX7R9i/DrwO/NHd/xau+XJ
# DATA L0hr/xD72WnIP6mepOH8oE8W+LBKZRs+CR9LMvGMOki8OISKQHWJTaqE9aJqMhpRgQ5qQRBNn4QHY6TzmO8ZQnWEO0mVjH/wcEZ9
# DATA 9yCYP3oiRlKJZ/PloiL7wCp4Ar7mMWdRvUvfWZO/j4dxRm74lH7mV48m0aND8hZHsypvHTwYRBC3Pvwx9c54dFpV/UtfpvkpgRb4
# DATA 1YNmc/7ocC7g4IBqgsZMz6/5+HsoLXDgzx95GU1php5VfysVjcFjtijWNJVXX1atmYbDeJmpn+VLhXIg7VE9kTy1W/VDmkpllM48
# DATA YZXuw1I1HmACo+qkZrqYrp38ymMrmzRMzTLZebViDiqpHzJCxa7xLBrexeL1jx6vFJSLbycgJqaSOKCWgVcZPk7m4YBmgwe1VkuX
# DATA Rs0ByThGBBCyKuHBGB5IPVq8yEZRuiYmUrqoDaZ873JK3eK0ePUxdW1YzEGj1Kh8F9m+/KxtmZrmieSDxuu9H/IUid049cof7VsX
# DATA 0ZTJj/ZXbJhn0gd+vf7NgtG1yeg2WBdev797P85NF5Zb61iGq42toQtRyn/Fuij5V9kNqGseqqzyZzHi6uogQt2umo1T+nJQf1JI
# DATA jrD6jx7rzNWfmAqxasHv1iltMrb4J9EBIydyU094fmT691EaDw+PaBiqNbhkhW5Sr8vdNS6SeWbTYMDJdJBKuf/bqTYp1RH0Haj9
# DATA H29tI106vxa0dKpSgZSv6Ii8+GM74U69bh6pe7UmPfJk7FfGQWXcqMzVEF5dJHN6fOzL6Cevw/wKMFkSqkAfGv5uOt8Lak28utKu
# DATA tY5PKq0avuzTiF5vqpyqOtk/nBASIpNA2BUZkF9pSGANj0q1Vm+06NHDafhIlcFvD8aHKlP9hPrnlAra4EwHu2XOl+G00qCsBVzx
# DATA yJrfvSBrlJegheosvpvf3JA300s8VeuUYqOcYPFJ7hlPUMG6aO3OYPwknh5VsuMjYzWsuXZo9VdlIOFykTyROXGF9yuIR1ddBcJ0
# DATA flAnQ65gwrSHJ72q18aYbjIiTspO6UJbLTsuDpeT71+cRNGMLdmvtUqm7NdbZlgx1bbOcp/UOHohddmRumxKXQardalrLaiTQaz1
# DATA QzSXKBaIxwVGD/iPdLxAuVb++4TDIRfWQrmfbnq7F4rnUlH9u4DAPypDjwODVA5L3fJJDdGgx6Bp4BtH8aNoePiTKsdgqNyH6JRV
# DATA H618CG0PqmlU9IYh2gwLKCenLC7oMVLBk09qBGkSPThWRZ2wjbYrjnr0H7P3DWPvcjrLDvxR6tG/m8Y37qCcvlcj5ECv4bLyEKth
# DATA Td6kzRZ1BLl7FB8t08gAyfzqIORoqJVOrRukef9EqWpdfq2aSlxsC93S87700ZoC/KWqadVzs+a719u0epgHpGIWdu5MdqXS8L0y
# DATA /LXsXPKLPBoMi3dR1aHlHu/Qlmk0p1nhXqNCdk6NslevUMvSsJHn6EltEKbDx5ZnsbxOm1192QqzZTrCYfEL8MV2OCrv9eYHmP1X
# DATA B+N4MlwtJt9SQ/i8UpsuaVL62AYIfIUSwu+28fSkDk+wvd9GA721fWo9fG7RINukfxv0bxvQqtRObJ+FBuCYXbG7bADqxsEgkdJo
# DATA KGU+mC3GUid7wWzf02XZ1BLBKmp7UjNx07Kt0zBAxcIgYW7xFBqQCjSOH64VXh8fkCJilZaT63TRt/mqZzu/Th3XqTzxYhcbpcpU
# DATA I44eXgq9hOVzntQQWzBoL7hJu8SbeDFnFSJq31IT+HaJHhis7YGclmwqfFwYrATu2eO8p2xuiw2okrH/aK6bUVp9oSHD0cmYj2Vi
# DATA tDqgSRmPojpHB1SUxakpI3vCmmx/L2DsWkujZtX9AhlWdCxyDdJu2qWrH+KuKi/gqLfkccxJ/HgHuFGao9DIQfOmeBA9tqukPB/T
# DATA 3VF3D/G7NWkUml4eWSDKZL2+g5uQZ70Q0w2aD+5gJAXb8My3AN+A6VY7hO1TiuO1V98NoBVz6c0tx6x+ysi5z44el+IG1EHCo3J0
# DATA RKDtFts0DRTIJDIt2ky3vTqp3NA1+2EJ2+qetOJbS7igPIQLIFBJejIpxCMHvjXP8ps8UkpXyCu6HLwZhtk4KlbwD8fxcBjNflTo
# DATA QH8mQoThbPGEuttjEwd7xNDdnhthfpC/r3lB17ersrupY5fCbuHs9ARh6CdYG5FWHoXTeHJ68AZBrIT8cuWTV96N+3oP/XvJLPnk
# DATA lcqU/nC6xT5PdTkkPxxPMquagt3tUcVSHpeiUuWgVQmv63d6hdktd2E1ibqoux4WvSPnOFATnzzFhu3u14HOHQBg2eS7eS6t3mfZ
# DATA QAv+Vd1QCGvwTGW3+CSN2Hm0ujQT3WAOtXk8mVTT5ORilK0w9SKam1bXw2gz/wmDuOn/TTVALxDC4/TKveAJ/6QbjobISTjPCJWo
# DATA D/YE2rZAdsyLcWUxlGkZ18UBclPwozsZ42Ib1npSoxxEj3kklwH8wL9T9dk3WjEiCzQIZkiWi/lywScbypUlcyre7V/Fss0aNItj
# DATA buEiSR9rt7sOy4pF64HOGPST/zKNhnG4Z0G0Ng1r+483Bh3sSEOjjbFXRRWKvUVhklXvxMYipzEw3ZVqsm2G56cb55+lTtnAzNWu
# DATA yuJ80gRdWjxW89zoUmBMg9XN+bFfvn4K2cBiQ3GGuGO1rACGzdPyYKRjjC0LpegH79lzKds8gxJ81jB21S6aDbYLrsOKRrkb88Nh
# DATA GQm9sFfv5Y1TmFAEEqZTU82ie9i99DsXlweRNfMfHsjJlEy557ykmVXTaLgcRMPqNOFmka/UO9atiXHi36p860A2fdCHcIR+E87i
# DATA aR4yyv38IS+KxGt+0dmQUz66L0o3rOjFqHLAQ/Axt6aCH1bIV1bqrFGBUYCaG/ZpfvrQzDbKNz15Ulgx1Lu2sEOQ/niPppMZr31i
# DATA X97BnTsnJye1k0YtSY/uBPV6/Y7a4IUNRK8nj3Bj3at77Sb9w8u+sHhPNgDSd77oyUCWf0/5OT/A5xG5IN4z1ag3hs0eNj7ee41p
# DATA T3i30Ht+2/N740Zw3P1u0Dz262P6b/e7fvsnhYdHwagxasjDyGJxVTQjDxk9fSG7NJGnyTyXIJmo/W18Y74Ziwy3f4pfeN9cvrtO
# DATA bX4yV+1F54N8R4/ZAxANeS381GzAs6qkV/eazZbX6DW9oFWfNOqB53cb1Ua94/nNRrFihu1hP6qv1mqn4TW6jR/4nfYkCPxqr+UF
# DATA Pj1e7x7T33eRdKseFJOKRiOf65inCw+5/N9otlr1VpRfrJqmb6y8FKl2/eNm4E/r1cBv4pXVXo8zozLi+WIVV3xDENS9oOkf+0Fj
# DATA 4vu+1+r+IOh1f/Jes9HzGj6ZT9Cd+PVOtdn5QdDuFovXHfSiMFxJstOiWumN/aA+rbbr9M8xPjbpcqPZHfs+XW616J9j+ljKeb/d
# DATA rzdH63Le3GipavsiGeoBTig+VpHgA2Xhhzy/P1Cd5VBPbQ++0W61+w1cMNEneoT/d2gAzeqV4OAbkR+1os6hirEdfKPVa3c6rUNB
# DATA GAff6I8G3QGe4LAz/TxsN4LhoSzvH3zyyoPoKIm8779D04WPwjFhz8p93j6W0VBYzaI0xrN6SNvpdgxPNey2JMiUD+kHgia9oBh0
# DATA 7goQMLcbb6TmN9+JqE/HYUWSLi3NHZYDYQBnlU6teXxS6UggjBNWO+V2md5vjW/RTLWYYjlQbsM81TCrD+gYetFPFO6aF1ClQE6+
# DATA Af5nEGMn0eNLLA/kawESASzBIgla1S8HbjyEaMsbMYpRgfpGMFsobWWlaBeBOxXZW7Exhg03iVSerPb1H6Orf/IKdu/RIBEPFryT
# DATA fMYbIL0/B3GZd/ee2QJZ+3QZpacPeF9Aku5l+9a95ub7aRqe1kZpMt1b/9z9yYQetZ5Ve/n+MjoFyaN+Bj28hu2AlFueW3qvep+8
# DATA cmBncBpNccpbBM7eC+d7nKhRJWfi5IfRacUbhZMJjHvfewziAPqvJCCE/Lyn7IFkAtrX71BV71mZehVcZ/uHRr+YdVzopcvJxPu2
# DATA tye5qI3DDC/bp0vqCiUlVw6sDBx4OPopnAZM63/oPcGR58GYcqXecJkU8fgTu9R8OF+KrURpH+vHM3lc/3Co6qJQ/mxD+SuSb1jJ
# DATA 7CgenWqBLFMt2GKzpiwjHBJfzWR4uofJ875pighUuH++98kr35DI7yevUNIgLYomEIOt4W51OoNuxLfDUpLj5GRjmgJGL53mbDnd
# DATA i4f7eWneX077UbrHaX4CekH6taZrs/DoUG0i3RNaOCQuvBj0pk9ewdc71J3j2aE+5iJnXF7Jc79Mkf3vf/huTXZcfo+Ph9B3sMB5
# DATA r4OL74dI50cV7zESfoLGkEdDuyPJ029NIubd+OSVkKshrGH3H7hv0gm+6fyiN1GOcWkwiQcPqU9h6+lH8TRKlou9vX30cWQqjY4J
# DATA VOSZonSgME/4VVWFZAXrG7oVMJvAy+16SmbY0Lw3mqHgaBs8wIR6UxCGvHVMmX5XcbZQGtmyP42pIStedMzNdo8e4481sM/Q3zdl
# DATA Y9aeampOiKbjNBX6AXRC4sXp3j6lP8MNT1RW/xzZ+6EcuAiPox9RJmv04FvhYLynNn/yiyYEmrNQSO14dKEM4Svy88MfqTf+mYyA
# DATA ccZ/9/gGeqN+7oc/0q1E9Y/d8WAA3Zf05fopc2by/TXyKpPlMMpUNvIBkX6l95lNcov7mkQfLWxtfUPWHnCn3TsFL6h5pmj8eOe3
# DATA yTAfSHFogJHPOG/05FBndS9/fE3bsL3gfbo411FV+vMO1UEFkLsIVNPUdu8YuYBK8V1v7e0H3g9rNf48rKy7wzQUIeAMxeR88PBq
# DATA FUYyXagijG75M6ZazT705XyoN5MXNvCren9dbXtfv8f9UJ6RtHhLe6a2s+NMKAGK46jGPfyJ/Fs0b7PgVbTx5FFu4HxLppuNfjKV
# DATA Yh7e3ITyMLWhSQWNiERWMMAnr6zbyWdni3+XjPFHyQA3gySf24P8rkdi+bbORPnkjW2jCoLkbLwWftmW7QOVl09ABTol7CHWZrKw
# DATA yXI21KfOgLIe/ZXw3eyIJoOAPh7DeM+8ly6WrEz3lg12dWgOVKy3LJhNbjfKdnT9AK4aD83f1EguN5DXp7kVgzG+RX8vD/fSNd8R
# DATA TlRT/VzJzITMKX9batH767+mXMMgaPya7tGf5N3kJErfoMrbM1VMHSFjEjf9ysLThJJQcLZrnJig++qHntUhUKlFo6MLtmkweSNI
# DATA gOi6PWgWc5NbIpdl3/uLv/D2dNbu3tU5QaY4IWMCpt7u3lVFgf3iFlnWozf/GWdBuht/3JeyvPqqNJQCO1g51NXPX3K4g2/7ckee
# DATA rNQHRsd67pEU45G0IW4wichv++qekvuQtNhKOYdRxo6DWl636JrOyP0IfdEyChTHtOPWDlx4iF6EPCozpUrWiewXLQ43KsSxt3/3
# DATA HmPGT1552xwKQzd5dQ+w75NXpOtR+b8l33kOyN19kbyNbXV7wf6rKPC//6b2Cf1v9qaeJSfJgkOtXrjwfJqxvCoJ8GEzSoAeWv8e
# DATA Ak93irfm7/L5Xf/xj9aDOkM7PDeYSueWGWB+INMdzHYHsy86mO0OZH+tD2R7he3G6hz0c31Q20TO+OfCCcCJdXz7wZxZ9+DZ4iFk
# DATA TfTp7fx23lbM5+Ser/PcL8qpxouIW+xAKedfIs73XqORttwN9SIZsmFWKrqy3mWt4MmFcMLfigfVy4tX0qUHCSpX3nQ6G+hsqDj2
# DATA ve+trH0xTCU8UDr4bz3DX7gcXAHze9y0B9Tu4IOh9gIeShen2FRsnp8Lb0A2DvlErLYoT224oGkhH0de9smveYjqepiDUJqfcj54
# DATA l1KcpDXve/Noxud8R3x2nx5Sh/nZWD1KawyrI5v0ZBsCCz7hbnoztBoooZniDdiReccrxbg1jwCfJ+ZsE1ogkH2Ec2mGhucvccwZ
# DATA BofT3awM4X2wNOFeb4bLzH4k74jpp+UcsCGrecBS/GPGkCoZIchDPWYIpKa6DcHlhCkARsuUUMRylQ3h63nY1qTg0JtDbxeht6KF
# DATA OX4dx69zWdi2ESDeFO/OA2xhs+gg8BrENkGcZxh4nh3H2zZ3id19nk1XV0ByvP7B+AOLImpLjr7GjY1BSHAsxwR0Jaso4N50/zWJ
# DATA ieoOOOP1KDSSpGaeM8NVfoWjYrz9o9biTUSaC5uKzxuicHEa8n6jltpMEs1591FNRvY7nMdSViUKYcwB33bIqH7K5NNcMNls1NrX
# DATA mE2JjNDPOkrDF16TQKvKlL7HZMo89FrCA36euQBvvucfBPXX7iQKFZbvaal7Wlvu8evqJvqQ33VHspUXRWF1XZtqFYwezLvBwqY8
# DATA ItjATzCQSKf0Xt4TrMqpVkPhvbRp5pdk5ImP+UVz8tMLqYE7kgTmT6q2ZJ3WTiW/pHeomSv3LMAZYkJmDQA2NRWDRun2SyoViF8M
# DATA oHyPnCGNzwIaddTa6v/wsdGMez4DReNo41RwZM27Pxx6fCZWwYJMu88cQ3rvYg1FsXpiImA87RL06xLoZVAqQJxGHLwRuzDobfPl
# DATA ZMI/LrEMS049TjX4/34WCfOOkNgI70/cj6mKhapek0hpm8eCbcZZIFgCYMFQGiMR5jVxhmkhFWkmg59muWK8PgGBvjXKwQf2I+bL
# DATA 5ErjAV6ahFvj64+abQfogLMDzhcB5xJAcsjZIeftcPg5YKz8iN7GnSMTzrxwqHpDDptLnI1wLobnjRkRH0YLatDZkVDbFakXRVss
# DATA GcFvJYoCMmdKFD7EMkguxWexXVFaQW1ZfG3cYP45TeSsOzvluCEhM0NSCQSDfUrgWwwlu0yGnYxG2P4Fmj4eCzJvnJzQzx61kLhL
# DATA ruuap8AFKC0pd8fwuxhnkhEPDFznFn2lxKy4OEWntwg5mnk/hbuaGE9nSmQX7V0OyoUDwjgg0jyhESsvGTxvlacMsiGaJVPDScbb
# DATA xYB0UMQjwmKZHtWG1HhjGs24lbiYcsqHUpgxqTjCiASdjmTuJCBGx8uSKaHGhWIXDIEKHnqaKWRLOd8MT3kk3l5QtKGEKtHGuowP
# DATA VPxxFEVUrGE8Ymo/mt0BqIHgEHsYsQ+BzGohWzBYR5l+QVfELwwBvY9YzsdjnUIkyMiKtWkRGCRT1AUxiK6/PBWjPl3AnrFJdEsh
# DATA P4yyNQUUWFEw4VVCVWPqhFI5bnkCVngY2QRdkL1OGq0DsWjSisaRUIoLhzHO3omjE5yqyCTJej8E/8uQKpFwIWM/FB84b0lggp94
# DATA KBFXHVJmsTNY91TeKXhST6U11ekoTqe8OLJubsuF+ojqRubj0Pqd4xgpwSTDtk49yKDnfPE7k/i13E/1weZIUEBNz8NMsDCPTt57
# DATA mtyTRlcWe2AorSS/TQyZOs9DhseYGhDwpZYOl4sYw0aYMk/XVDFPMvupDCjQl5KwMSEEXFdTio2l/ctZciL2iV5CXQRjJAhbdYHf
# DATA TDj9BfZVoralL1KB5ggl8NDIvk1wiRVXQOenVsaWhnhiRLpSni6k1NxUfYSRqMKkhNTkOCCNHRnhCoNsYRjmKcLstMwma+YTNq2s
# DATA hfMFM38N0f6TJxWjobM4gshvemor6Px/5z8/++3ZV2f/++wLpZHzxdkf6f+fn//KO/sXaNrQD5/Rv79alc75n/TDl3TTl7ifxW/+
# DATA eP7Lsy88+vJrI6LzO0pULvNXCO387PyXFe/8b+g5ega3QT3nK3rT71nG5+/oB9HU+f3Zl+e/0Jn5E93yWxHqgdiO09J5AWYzGJRx
# DATA fIkGnD79WRRIs4+ihNJJ44GGYDXvrUfzifjnCY+IkYwN2Tie02gxsaIRenDEKuI8ymMG+VwomUyUf6KXaprfraI6WE5U6ame4qR1
# DATA ivMbPYLctrDOupa5OXmd3HTMrYB0+eXyAxPhmzZ3vyvf2aNfs8IO+zXl1hO1uRXO1Ans7Nhs1y+xg7X3iNEnGqeShxgZ/KL2EJDJ
# DATA oqgATMfkT7gemW4/W2CmWtqtrKU5kYQ5lBIvVvR1Lja/zQHNNT3rWcnsXFwMp7PjkMBNIAEtuHNFAPCSBDdvzfnfiO/fyfVf1vPf
# DATA juMX81yth1yD5/nrXTchxmPVAEvxFF+9pryrQh70uulcrSSqxqM6S/FSJXwTSdVkqm4qnqLA9tLx6WI85VTkgAlX0K4SPKrJ8oVI
# DATA GognLC+zxEotWNIXqO2Fis/KMblReJzAKyitGZ1jvEDETdid0oMaMahzdYc5XhDFIsR+ACNOwtnCDosNkrnT2HEaO05j5yY1dnb1
# DATA KjtNc3ZFybcM+a+C+K8D8Du1Hae249R2nNqOU9txajtObcep7Ti1Hae249R2nNqOU9txajtObcep7Ti1Hae249R2nNqOU9txajtO
# DATA bcep7Ti1Hae249R2nNrO86S2E7TCq6rtdEat0eAFUttZXXveSXOHa1fVHnZlevyudrvAkNZqlmq92e4WdXOiqDtSwkY43EjZG3Ci
# DATA jTbTgAw41UCSYaoMv9kuivg0qMLXSCN1ml4zqHtQt/FbvYnfrXtBu6Ta0/ZbrW5/VSmn2fCafu8Hfq85bnaPg6A19Tu+V/+BX2+M
# DATA m53jhl/MwiAYNvv9NYVodet5IfygZwrRKCYQ9IJha1WxhyrWa3aCsapFSz3HPLCintO+gnoOW6ylnkPGX1DPaTW74VXUc1rDaOTn
# DATA 6jntoO13hkY9Z9Dtj4a9XD2n3W753ZtXz1E2XmUzNn6hIQo62t0WbloXqGqwH6n0jk8qXUZShTWm1mB8uLPSTvltKsBth7YEYqi7
# DATA cLTgeuR27BRX5XbURLNrwCra+JB3cozDYXJyUPcQ3ah7uiULAj3cr1dfocPuBpp3ZP2kUOulmwprZeLOS2I4hxv2A6x6K6WStC5S
# DATA K+u2W1JWQ41ybbqj5JbRNPm7OJSqxozNKj6F1r4AIxYqz25MVRg9eQEKcSo7TmXHqew4lR2nsuNUdpzKjlPZcSo7TmXHqew4lZ2X
# DATA S2UnHgl+w7oHLP6x/U1s567ymMpxyW8VtsX9wyeWTM9jqTdUxl1OBqeOTDKv0hOQ3/nklVdX36GM+lA7FPWS1RvzW9QBDbqLce6h
# DATA Egl6H8e4pOczlJ+c8ukc/dZylmreX6kz8NahND54hrYmgzJZqOob6Idvb/P411QVBjObovLiVG3xaJGXmUbHT1551zp5Z4pBw6Uq
# DATA gUx0S+d83BF0dwR95yPoxQNh7iy6O4u+empwI9/m83BGvWTjhd5ik9Nw5I8JaGHMWc6Woohv42EUZgXpFj4RDWZLKBexp8loOJNz
# DATA wppJhbfSlU7L7noGnYvA/Izw5UzOpyhB6VUIoc6Fj6/PtIvI35rDoGqX1Sp/vcKuMEH+pNjgFXG4/jHnMzdXeLst6D8jTsdkL86s
# DATA qt7M8m4AMVOjy+cix7t1hxk+7adWGNqBKHG4EwOa3MfkrpsI3dWQyml9R33efLccr2eWO/60+U4ecxXN7CDafJ+M21x+/rSFVF4O
# DATA mmo6d8GhNps7XMwWLveCJSB+btO65r8gWs9DnZ4HyCdd5+U6K5FtcljfjAKCqtny0iXXxn/+4/8w5Shn3Kr/OVOUYsyZhPOcf1Ut
# DATA JfKetHQJigRgtISpGGZggmcuarCVxmSFLMoUzudkk8yvSwMzeh9NYmcLOf4PPtYF+I80Dy1zVfPihyaZPSHjVofFVczL7pn5yWfd
# DATA NfKD1SZwhsuqKKZm9NFLusCxYLYUutcSAiiztl6qiXJDvWwD/e3/2txA2uiled5BM5AhZ7qBPjpJqI+mNLB5+pRfpiAIjUnLGSKR
# DATA 5JLmNe8d8vIAOdPkWAgpqAxMOABig6OIh1U0kOwfVu0UaXYL1VpP3yqmBLfWLmZYuGyz/P3/3NwsaoiRVhE60EGS0mTE9JyZmgjL
# DATA ZZ7m9JnTlXmV5ZM3D9GxhgIdhMF3RGN4cqKaqIgjmZqdYXHBD1qX4wVA9NO3kl2iW2uofFy+9Aj3q80tpcd4aaqPw3Tq8e6ufIg7
# DATA wTURxxkegwubWuaIGobXLzDWReLuZ0Oh0oiYPRY809EMIjjSAmo20I9YuSNeCCcHdsfaP7PqxNO3T16MW2udp/FA//e/7O6B3oCT
# DATA jVJxCRYP+JRxNeUrfaiQNnepcMLs5aE3XZL/mYQp9snNQZ+MivZ+IOBRORiCSNAwkG6DFn/6lihk90XoKv+wa1d5kIwWXh9mH6J1
# DATA 8mENPr5PVTQFlw04YwbkeTA5YEbocPjjEPtzlMVnaKyU8Xg8jSc4b4CaAksFIfVPl7Gw1YAFkYlVpAE1I/Q1dJVCMa7UQEUQKBFN
# DATA GwSaK1Ld995PdOxRcwrx7EPFBJNUVBnhoBMexHXDKuKfp9EOejnIXZw4twulXSGU5iJnL0nk7LJ63c8Fu2Nh/+V22W6Zc5MjXWCr
# DATA JiHKIw5qbVTufk5ZIF8g0rSLuKHtfY83oeK92kuuXct7LY3oJkXv1ZKr2ww7tgRfMAmqeb6hxOZgUkViR8IGeZKYwEUeZFKqfSog
# DATA PIUot6H5yxu64i0zkS8FLSAlg50RUoSszIW9xmoUPzfbZM6neSUu8PcR6ZodQTRQBMaFt8dQgVvMglr4RnFmHRg6UcDqnFTUZhL1
# DATA OGZCiHUhrYV5D9C3h4244Ns8LtiDbGaTyuLtquBEneUdXrgLdW2hhmsvE3i0k3Dw0cHHneGjbWtuHdatwz4latwIUm9mHfY90f20
# DATA maJzxcNno1RxGyrhvPcH5sXHBgvLnOqnXF5b3bqyXpgvJOXLY5vWFu3lDXu1ZtP9pUB7aSlh01OF8G8hpr3piXKYshxm3fRcOXpW
# DATA jgpuXDkttAJvskJOYU7DeMj2IAtN335N01eqZlH3Qr9c9pyKlrg6Z6qVzsuL4DhkrvX3bETlad17GtRtTCUhM/3qHVTEeVPB9LTQ
# DATA gV5cCXEsNC1YCXWOkT5TSDWZ2G+J5tqfyIyTIXikZ1JGRJL6j1mtWjJUoNToGTz3ph5IMLbY7tlTBCE8ATCQXT31MZC4jD2y7jiU
# DATA 0DLvK6ecgLgbCzTqiTvJasPl88b1QePc1vK9hdDx1GMUtXSphS/WAP/6oGRLHJCpkJJpQRvwfygRv6/O/kj//uHsS8jwfenhG8vy
# DATA fQWtvz+efQFRvlV1wP919idW/PuNuvvLs995LBT467Pfn/+fZ789+/z8Z/Ts71Wiv1MSgr87/zmu0W9fnX/m0RcoEooQIJQJkQd5
# DATA DoKFrBv4JycG+CKg/sLYPYpOCDvwJHoegrpWiQBgVJ+OQB/RB2WXlgGhgQ+rsveVrG7SZ80DNTz39aClx+zlnF+DLsTpEcgYSPwk
# DATA WiznWyUA74PqwhsuM2x2of7sBAALeF+PEret/7faLDen/scIixVW8lsL9lbWM78TnUbzOCK0oe9/S13wwDIECe0kvWYZQGYPY0no
# DATA 5YL9vzqjRV3MKQHu2oTXLwVIYw0WwanPz+IRBh0Wg2cRZ2yXS5NH4NCJ+OyyQHkAVlghDW6DBbYwLJn6X37M1OYTvfdEG5qEVAmJ
# DATA s8YNpnHx0WxFFnB3s9yMdVY63rMSB9y9ME4k0CGE60MIWhrwSsDg5QgC3hoouAFMsBMkuDQiuF1AICZarg4DA56bXnUTkoBWqdXy
# DATA 14YsanExDl88PPWO0nC4DJXoX5avPoDGsLjGxlKDxUWJU9n0iaX5Yw49Ya2NaRGzeTSA5zdQbCdxQOPXmZmbCpzJPjqqwBHky9gA
# DATA q8moCuPkcZZsqOaBxRbHZ0NBDojRsQKeyoPSVkPx5yldyngtVbW2gm+ySMiZ5RtN9dW89yMIyMkF2bT3YAkYkibLo7G3nFEzLeQM
# DATA O784czKCTkbQyQjeoIzgzm5op0nSZQH1rc4RrjJFuM4ZglMVdKqCTlXQqQo6VUGnKuhUBZ2qoFMVdKqCTlXQqQo6VUGnKuhUBZ2q
# DATA oFMVdKqCTlXQqQo6VUGnKuhUBZ2qoFMVdKqCTlXQqQo+N6qCUScajvwrqgr63SBqhi+QqmB5BXonTcGieF6vaYnndepGPK9TrNfh
# DATA IGoOR2vU99qBrb7XzNX32r2NdZs3zNSvd73A73i+3/S6Ha/XqvqtwPObPrUXXQ06XrdbkuXrtHvdfnedLF8hy7wPczW/9EJL8tDv
# DATA mPy2igKT9ag96Kx5PgiC/PlGPZdM7O72fENeqeqrFeT1tdvzzZaV/4ZV3zu+v9W1JB+bjc5l3++37fb28/w3dsy/bS/Stvx4c7fH
# DATA 2x27+LbY447VL4+o4rd7l31/sfbqO7z+MiKR0km0SKSMZZZI5KATDjt+USTSPGJEIoN6o9/qFUQig36z027lIpGD+rA+HBmRyOag
# DATA 3e02c5HIkT9sd0c3LhI5w3hezR6e5usccoTyOLqGdYfACnVozMX4wbxWI8IC9JGX0WwG0/o1e1hUhdvJ1MBdVMT3Vir2nRrl7KZY
# DATA WcioXvRQuojSgvoeVSWPd621WttSNfTsalG3eXpXS7Fu9KwV++QLgdaSoOOWHQpqP4KUo5rRD9PoAKSXm1UaTT1USsXdAv3KjVzZ
# DATA 2l4cTDFNJnhwxUwEPgW71BSn4FQgnQqkU4F0KpBOBdKpQDoVSKcC6VQgnQqkU4F0KpAvmQrkqojjNDy6C6hHozrOmFGR78hXfZIF
# DATA laAkF9+zGQXQq16lp8kW3saGyD1//9VPXvmPf6yx4uH9tTwD/MyepB/O5bAB3kjJ7Jt0AqTz759LOm+gx/PxpWk4W45C5umXU11y
# DATA HpG681yOvuFQVSiSC9EjupEPfxIcyMi1FRQSC2d03Ol7d/r+gtP3a45wubP47iz+05zF38jHeaNn9IURMeGDyPlxb3Er3zb8nM+e
# DATA PuY2uDrF24FG1WRhxAdkFercm073lUqi7qEzDoDkhH46CTOsmQuG0bLTKjJJTuOZrHvVFeskrwIpvknst+FfN+spGqdsm8pl820l
# DATA YrJuXzO5D1rrMh9YWe8WMl6vtTZn3fh7O+v6orKjvWF0lEY0Vb+gBFZapgT2NVOC9trqb9i17wdbKn8jQ6fuJbBoGSBeVHZOy+Oy
# DATA HiLdmUpv1kfcC7AP86bF+i5Dr4pxZL1/mndy+wYm2Rf6fGnuKFvIUCJPijyjMYk8Db65fypSjoVxSfMOMH+FTo3GEQKBCiBivjcX
# DATA 2DCMMffjx8AhzJQaJ+GpOB5pTvb9mSbWOFqG5HEWUcTU4IrY4lMa4Ah+4Wi9IgVZk6MdCDy/fgfWS17RIWuHrC9A1iXQ5FC1Q9UF
# DATA VL1ZW+l5Yr4q9oLQ1Jchv/o+9PcM2xFWsXOuI+aTQUi8YvibRLo4msbZnClovI+MugqDd+bNiRCZO4lYmbXi6T0b8ErRHMv4KT0C
# DATA +ykj6qKC4wrZlbmPXP/bsaI+Gidp/JPEUN4oBv/Qy8IR9HWilEARUzCZVsnmSc6QzhRFTBqlZhFRmJ2y5x0n0wikPDybINxXEZ0M
# DATA oeLBveStybHGgBA8WGVUW1hFUGzg2KqwYcpQwDbDSOf9XRDzFAdAbJ1QrD3Qg8wHRIOJlrOQgQ3ZVc17PZ4lsCF6RsvsaiAwix4t
# DATA GEjykgoqSI2jSYawlRphFQQSE5jyyyyh0HVgYm3Z/tIWRpgkR7qEH+JEs7SbmFVhzhZjQRbsH3FOVmR0F4TCa3Kq2PJ5xM8eiqXl
# DATA fkNvihT614z5X0egaudCaEZSFj1luTCPz4JBbhvVu8i2FeoDofOSXhGdKsoseOr5lIcwKaOwggn9bD9vDw4A5uA0XBjCsNwfUV2Q
# DATA wVIZZcKp+JSoyrDLdYL9JWzKOEKT2gZ9miE2zrl5RAksCBzGQ6jB1rw3E+6ScH+GmQwkcAowjjD4pVZuVhSQGFldyPtq8tIPVWMv
# DATA LQZ9s55iNEnNFXESp3JBk+yryVnxef6xOPXSi1OFaVWdp0BqPMvHMlYsEMvNRe0Vzf5Tvc83yhOT8FRJhxehSkYj4fW+M2AXynI9
# DATA w3gq48/1vgHbFO+9r30HyjSPZoN4cr1v4T3cb+kepJfQ7BH0et/XEgGLUWT2DFHHYyw5o95WfNed5eTGNGi/fvMrp0Trpla7Uwa7
# DATA idTXfiJ1WenZ54tC2OzpvQkN03JlX7uC6Rqm44v1SycFBQXhAOYwZJFXeIu87vPFo/wiUojuKLfgFTaWaxCe061KvZjJRm1lcpxP
# DATA eyveERia8zkNZmFeiAkwtlqZeeiApsA2f6ywtmLSlC1Ks9I8mlCKJGj8LQS6Basl9HIcXUwkDZuchnMt5LBTG6xp0Q/SiCPqBTbs
# DATA LMoyrVX4EkG3XOGqHz6M0oK81T+ffQHVqfPPzv6oNKh+yzJXn5//HyxX9W/e+d9CZurs16viVv8EtSoWpIKO1Wfnf++d/eb8l2d/
# DATA Ovvi/BeU6JcV7+xf6ZY/0Pef4bt39pVJDapZmwWvfgZdK/qv07R6EZRsyYbxPIINZGBMgR2y3LO4CEJbMXuCIUIToCtXgxPmZBLS
# DATA mHHQgselkRLmGcqlBGOc7K8VjTwaOTKOdG2VsHodG2jRTyIMFk7AygagMgjctnpVuUVuTrsKlNDD0nvXSlaxiZkb32SDuxmxKvJ6
# DATA c7XpF1aKTcLJMDzlfYRkHw8jJ1h1Ubtdu07V6+gG3ALzKMVZUWasx3G8EQtsy+lLj7A7uEzUKoi1BU+v94Ms/yiNhnGEaDQ0CmhM
# DATA jVJEu/LlFDUuxjOCQ0upYW+6zGQ8Exh2Kqreg3gerahY7WKpm/FMqes9K/WqXQrhdKscCrgyCtAyVVdw/i9F5OmWHP+1+/2d3P6u
# DATA Xv+2nL4YY7H0xsk/q85yE+pTxSJ642gyBzoh4AEJZpO5vMDp+HQxnmJFVop+IK4WRO844bLgD5CWRrXI6igNmFAzeocAfnhMfjLT
# DATA 1ZEKtRlvPcCabLpkLkXK/zQ2ukDbtafU7ghEmCIsUUd8pkscMed+gzOXEIcFCFieiH1BJhCiiv4/LMAL3geoN1EoKSB+CRMoQGqK
# DATA /sGeCuA8vUa+XCSghxqwUpcTmHICU05g6uYEpi7yIzvNZXaHureI2q8C2q8HszslKack5ZSknJKUU5JySlJOScopSTklKack5ZSk
# DATA nJKUU5JySlJOScopSTklKack5ZSknJKUU5JySlJOScopSTklKack5ZSknJLUc6Mk1W4020HnikpSo9GoNRy8QEpSxZXnnXSk7EoJ
# DATA 2l6j0/202qz63a7nt5rVoB7QX9/z6Z9mz6OvxRoaRN1+o7WqB9XreAFUnxqeX+9Oq35A/zTV15IQFFVyfdBfJwTl9yRhKn9MjltL
# DATA HzUs6aVGq201vdJBElGionBV1AyjVrSS0WbH94IuFbvl+Y1g2uhW/WZLfVvJZ9Tvj9bms7FqX/WW12y1xu26/57fDLxm1x+3NF+c
# DATA pYHVagbRuiRXLbbdpJw2/B/0mtO6F7Sq9I/fnQb0GmqWLj5Xgy59Wf2h9NJut90IBlteehmpI+khWupIOpslddSvd/xgWJQ6GvH/
# DATA bKkj+hqO6gWpo5E/HPX9XOqo06eqCo3U0TActHqtXOqo22zV/daNSx3xDpMqQw9bS0hltjj79OEJPfkvdXN7MmBrGsnMYJvID3uu
# DATA /M07qA8VgnBtE4STpbdVgSIr7dWAPHtY2TZHD0UPdxUn0kgjKCfgXcJfb3lsu/PeKEJktaAdC/QEQm8uT6lxO2jVjmraYv1sLo5T
# DATA EnJKQk5JyCkJOSUhpyTklISckpBTEnJKQk5JyCkJvfRKQiOlI8RHr6jAlZO7o2/JpfHpUFYPIfZD4KaSmZ+ykBElXz01V08jGpHV
# DATA Za0+9DbSZQWh0atUQ0esD/Qx5VAunhSFiNTvDyh5/jlb+/M7M5AiASzQ+/i+07X3fZQswomc7+O73gsX4xrHDfZGr568mr16qm62
# DATA dYbykyzuqLQ7Kl08Km2da3IHpt2B6c1Ufs/BQWqcSR3lZh6eeiF+L9CbL5j5ROwZLWAowmE3FfwM2rzJJDnZftZ3Gj/i48fzNElG
# DATA +vwxeMZNRyX/i60oyzTKnoLbnDxieoqiLKhKUD593PK+ly3nGFSjoerRcWaUjwjZKGGjlBwerBN0epN4gUWchCYPGTNhi5DJIF1O
# DATA +4fgholnfB47M4eqRwj2HvP53Y8Rwi0wmKTM6S4M2tkgSfiJwXIOmm0517yNQfsNYIj0VPbReeyi8qKNQLIOFkAkya06i6Jhpocz
# DATA KW+2SAUuUzuOk8mQz7oi51RYmgMzHThaZYTfjijLk1MmCjfVZtpOmHWYJh2n0jUrOpcBE7lJskDR6VI/OZl44SRL+GDwVorwt8m8
# DATA uevIsW16a5RajceEzX1Gm1xd+uY406foT2CLGJ6Z3GeC870Yx2seM6rnI/kAG1Ii0KPHEz6Zi7PxWc17g9ma2XY9LVADc6DMI1WU
# DATA NhxiIxCnZY4hKlb/cHERqTvXHOf5hByJ4RXEdlScf/dwlAYvo64TTvl15Oi4dRQl/GC5kMbFtpq5Og0sPPHmvDeuTGKlwgWz+Alo
# DATA 6lkcJzOM5g8lPYmvcIoEDSd2lcTmPHeYTq/Ga/66EFGj6qjzX5rYHJ3wupnNP0Tlo/FGCE7L6HQDhOa5tqUQHqEpGIh6OR/BDXCa
# DATA G2ZGBjUz1fcwzMLn3QDF+X0e9g1WUmwSt8cE/vU5yJ0n4mYUbkZRnFGUTcpNK9y0Yufpw8bpx81NKx6gKnI5HMmOnlI899yAtyFR
# DATA KoE0usyRL2/v6CJZTP2AGbDMhVydo34VQdL6ZlnPPLRHt3xXf/H2vnlRZu0HTYYLF3MVz+66PDdbVpZ7uyqocryRFUomix1yqW7P
# DATA JV7V9wKkWsmaXZmNokLqlqxJ0JN+LkQld8ikftDk0lzIcW2tc1FGg20Z3SiEKvNXeCurp724aqjS1eKsSHZkOEvfprGFeod3ZObi
# DATA Fa/d/aZn7NabEqTOvEZT3XOC+DTN8mkiHR2lGCj5KS2Zhem36GbxjTwc8VfFwyYzUyNyGjNbbTwwQx3eGD2SNRM9ZcAyGCb1SKtE
# DATA Zcb0XNZYpglsM9Eqk6dlFQKT/nxaIrlTpw8izYK2g8rp1wd7O/Udh723R/Md0P5aAu3Lquw8YyJU3gGcb5BdBaC2CA2TDoY6gm34
# DATA QqUIm1Vonil96gtBK8j/vWZNoxLR63UrGq1Q5a7VM9qBvNbaR51T2OJbBOLKJBxVjIIOo6xlNlYAq2Sn2CkuLat2i782btx7O42x
# DATA boNdihxFpEvQqI8fAcNw9F/Oc7HaYVyEOzSBxCwwWrfsolg1hchU+EnVQQbewqUgTxHA0LTUiqga1GKya+f7AdaskHPCd6WcC+2u
# DATA WVSh3PH6hekTwjGql2WUBimOk2F7trVaxPSpvPSEs4hbMoxuv2Nu+VjbLGH1X87vA6wEqQU6PX2OiuSoYXFhj5dMJmbVj/KoxCex
# DATA AoFFsM0ZpZetq9eXhrvTUg4i4DaADo+lHfQPZ1+c/f7sq/Ofnn0J0Z+z357/kkV9oB70U9bw+Yx+g7rQr1bFg1YePvvj+S8hN/TT
# DATA sz+df3b2+dlv6MdfsAbR7yoeffri7HdVeuJLJO3xPV/RPfQOkRbaKCZEqeMtn9Mb6EYnKPT8I+rvg7+M14l5NFFqYacVWRDEJRlo
# DATA 1e7UNDqC/rKmc5aFf2WvxrmnTNpcUJmm0XirhtAb41BYDSzKcKcjZKFrNSTctpLQuna5OTUh3hAwTubmxo/VhfWaQqM4H6bfjhcm
# DATA EnzNakIiasx4QWJFlqLPy64jtEuLXbua0H1PhNchBF5dLPuRaXmJ4MfYQzv1ZCd4zXsvIQuYGSFEasRj8L2D0gNrBMzhAVgWqs0u
# DATA IT5PZNNHivDhlPUYJVjH4EvEGkESWxYP2m6Sm0HMmn72rKSDthfBiQY5T38ZT691gq7o4F+O0NltOfcb8e07ufbLefabd+xilqs1
# DATA kG90vb3echNCQXnJQKJFCWSreV4g4obNmnrzn87v0pSdDzmxnIhuQCjAxPw765tgCYzVVtSWUH7LNJxR6TJTbimtSV5khqZzGsJm
# DATA i51kg4CvFjjIj3qglEYpjXa5049luV8vbCEZJpNjESOjAJRGUlVGEvlUBJUrlqdPIPOTjES6GC8iQ/QeLFDsmCMe8cijXvVQ1FBO
# DATA aKDAnkH0Qd5gkKLudEDUqQc59SCnHnSD6kG7+ZQdRc0vxry3DN6vgt2fFro77SCnHeS0g5x2kNMOctpBTjvIaQc57SCnHeS0g5x2
# DATA kNMOctpBTjvIaQc57SCnHeS0g5x2kNMOctpBTjvIaQc57SCnHeS0g5x20HOjHRTVR/VRcEXtIL/bGLTqL5B20Oq68076QUemyLyL
# DATA sKg1M2xFw1F9k9bMvdcGcQr8L8I+gRRECft0mKSB6Q18XykMFW5v15sX3G7p/FDaHt3j0W9Vv0d/6/Rvr/Vduj7xe3W61vYCv0nX
# DATA 2tVOrxo0g3Gz914AwaJOd9xpTv1Gq9psjdvrctIMNmVcCRjdOSoYUDPwkRl6w7Tqe/VjkejZUo3RqN9rr5dIqq+YJ+W5FdTH7Wb9
# DATA PZS62WsdN+vTZr1ZbdbpU1mCqBd2+u11SQeXVwMSm9dqQNJ9LDUgKsag0yiqAfmdRrfZs9WAgnqz2xoW1ICCbqvRDnM1oP5o2BwO
# DATA jRpQq9Hpd6NcDWg0Goy6g5tWA1KgZH3gQ5e1hLWUJ8LGtep2FOLRzXA7+b1l4R8zUVo3KdJhNMx1K81ak/V/Atb/WV2PahczpcGN
# DATA NUwLduGCUI2HafUIU2PoWdSH0VHFWnu3P3tBb/6o8o1GvdVp9znst1/ZnFLvkknpLGfzaHBZVSKNeRE9XIFU1orc5sVxtRQuMeFq
# DATA Rj9Mo4NhmD7crD2U13DFzvpmzFGCvWJDjJ2ckpBTEnJKQk5JyCkJOSUhpyTklISckpBTEnJKQk5J6KVVElJKPx9Zx7ry89zFc1xl
# DATA GR7RDZJT3lRHWl0IOwLQjaDOM5jWWMznjWTKBOgrh7z5eBuWkoStKsRBlWSmjq9pQtriQTHpozKR0yct3Blnd8a5cNTGHXV2R52v
# DATA eNR5I/ngzRyBfjtmrgs+S8shyPLpWX0U+nmj27gNPm7lXGA6ZK+KMhyl3BtML6JoNs+aASu/Ykiau2u5uVs2SbPv14s0za0tVNfs
# DATA /EDpokYvvvCaYFnDoiz35ATX+qHXEh5MbQrpNi/3fEhjn5IXYjt57U6iSALXPNHm6iLf4t3xFmn0kLkiL3ysxS+yYcAUgIbpk4vP
# DATA 3pHS7EBU/Za2T5isB5N9cVmq34vCbAnSaBysHYRpTlD9YCGUfDSSJMlCbpBjzaD1CY9A9ox41An5rJr3fXZuk+iYjAYDIAbVqUqb
# DATA u7ESp0lSQzyUJgQna96HvAAg0EgeYL5FRexH7uQUDU0NES8K9NUQ0yoc25dzpF66xBlvHLkOccAeHI7Gn4M/kBAb2Sw3fkazs2U2
# DATA j4T/kBmzw9lyBEecYi4lCUIXaRiPRriy7DOfegw/TYmx7M46rKdICKgIi50Jrr8u53wdvbWDrxZ8dXj1pcCrl+W2fsaUPbyunS/A
# DATA bue2vk/eiEEjA0jGsVlORcE6CtkWjuvbJvt5IfguboLWetWur53aei2n01XprfNFfw3HBFEo7BNBWZRtLie1ZvhzSpBGBDV5KYhe
# DATA V/NeF94gmiUJWU0UzgBRPgaJkNC9ZHBuLDMqCo5sboBRhLpiTfxMGC4hzEOg7iG9QSuGXM5wvqeJWAyrkwmHv1yMJ4WacWDIgaHS
# DATA mOqieS6aVxw7N6KoZ0xoyHrAEC5OJhPh2S8Ldqt+EmY5hV/Ne1t0uhklraPnK3D5zdNkEA2hxi1UdEn66TKSWM7T6HPfj42os1Hj
# DATA XZAH1ZqA03ghUtPiST3mcuEcLLmTH4XLI/KaH5Ib1mqBFU5AYIks9yh5BwwY4WiEoBiHSvKQp/HT78zg7xeiX7tUahHRtB8NQYI2
# DATA jPopeWRRRWYXyiSA2KG0VcpavH9OzyhywCGZAuKgzCmooEGm0QWY4xCvSSVYqsinCQMMJ1E/TGveu8BPyCYZKVVuqITAhiEGGEgi
# DATA 9CdCvDZmYrx1RIb8MbNYCyUkm0H1+lNq+HgEnrdphLW/eLBVjHzMrNZsPLMFIjgcRTZF/hiiHMlo5B2Ry9JFlH2S3mRJlToIwdjI
# DATA dgx59fAkPJXAlM6nasNMh3W4+tgPUDIq51QvmTBwI77ELNyHitYQVJgpnyxQhmvMuSCssYD9sN6I16cMRBujzqrU7GnEt4AmnPXB
# DATA c6JqEE6ZnkUwJqHCx1AmYfqneEI/V3QciguQi+0MwjQ9ZebG+1RnIcftVEKiMC/icVrH5zhkSr68kt6PYi6VxIkV+yVCckdJMrTC
# DATA 7fLWhDoaecOR9LViE15N7Bt9+ZRZH2mM+falxb6Rt+sW+xZcHksHV/yF8QzC8dHwBkS/X4fmvaILVVtHbkDj++MSC+mNvInFvd9F
# DATA 15AxhvyabMvJRDHnet/Gp4A+NiqJWCGah3HqPUS0OFwt3U0qin89pjqWuEwSpsMjxNZteZn/V8nIfMWiLlCH+cI7+/LsX84/O//l
# DATA qp7MP9N9vz37tUi+8F2s/AJVmK/O/kAfP2ctmS8rntGX+fLs92efQ67mS/xU1U996dHXz3VSdBu98GfnP1fiMpSP87/1WGPm19Cm
# DATA gQqNE5V5AWQaZ1qzayUWN48SSEArz70Qguk39HxN4h5HvG0bTk6JhjF3L9ML58pdxvFR9rQrXM6GW1Vm7vMt+ZudxkxhNmdGhttW
# DATA mVltl5vTmOECmru+AyJxquvJqHzfENzPRtAL+30XaXh6ndIy1AcywtipEJjTTANojGdiaAgnLrO9qa5dVcYMQsOYYDyf2BOoQ/AV
# DATA T4HkPn7ksV14H/L2AAnbHmF/5LpN5aJ9CI52zfSNNptFC+Y0x94P8uHZiobMNsvbjFNW+tCz0o/Zln2nHuNc+lO5dC0ncyVP/nLE
# DATA ZG/Pi9+AE9/Jh+/owm/ag4stloudb5t8hj3mJiRlygXNlWUM50Sec6rNKFQSMwi/Md0AIl0zatJMVmtRDKOfIW4V0hPHccpyMWgs
# DATA LStDJQ8zXMSRcaMojNVQcayXEJE5Bdri2K6keCTbzDBNoI/9iUTcjtKIzwNIteutbiq2Tt4fVAj8/UI9kkP4f66S1MIMRZmRKHVi
# DATA MU4sxonF3KBYzAU+YzdJ+AuR7a3C8yvpVD8VOHf6ME4fxunDOH0Ypw/j9GGcPozTh3H6ME4fxunDOH0Ypw/j9GGcPozTh3H6ME4f
# DATA xunDOH0Ypw/j9GGcPozTh3H6ME4fxunDOH2Y50Yfpt1p9pv1K+rDjEajYDh6gfRhymvOO6nD2NXSqHt+qzNudBrHQa/5XfperJF+
# DATA p9NpDlersxV4frdOFdo5Dprt79L34nNkm92+0mXhtpS2koY7FR2WoMAr0ewV27jZLGWkH/U65QSDoHHVBIf1XtBpryTYDa43h42m
# DATA f705bIrpXF8O7UahtryGOrQa5ZIJbmhlq1GuJYd2o1xLDu1GuZYc2o3SkMSvr6dcMsGLe8q15NBulGvJod0o15LDQqO0mtfbUy6Z
# DATA 4MU95VpyWGiU68hhoVGuI4etwOrLvWIr+41SiupCqmq/7PzbUaMkxdXuNcPmWrG0daJjrVbDEh2T9FMjCWaBFJ3qin5a0Hq6BFrd
# DATA npVAq3f5BApF6LWfsgi7JXAZPTPBaFrPTOCepWcWNtvNRlTUMxvx/2w9M/rai0YFPbOoOwz7w1zPrNNvt1tto2c2bA/8sJvrmXUH
# DATA zTC4cT0zFfVQGxrMTEiC8YQlOUBhRS/0IrWZn3V5pXLNon8x5bKO2XciArFxWJGclPairEnODkTyIk8xdbXue3E2zPRl/S45fTtN
# DATA jo+i3ZaKWrssTluplled7ZiJtpFi2DmQifzK6qHfsBaJ1b1+UIzCaHPlPZbjcJic8EIMVtzqnrY5q257HLDgWbGZzW3YT6cnsaq2
# DATA 65s10Ow6vSCiYdVWySZ5shw4ITQnhOaE0JwQmhNCc0JoTgjNCaE5ITQnhOaE0JwQ2ssthPZYWXdMDXdXSZnhMxW6wkVSF3F0DxUh
# DATA twvr5l0a2Mhm9mBa8d36YfwaP3EYv/rq/mNc5NsO49HeSTwjdEU47HS+SL4NEP8hRDGmP+B09h/rHjS/y0JrLASy1wx6zV67E/Ta
# DATA dzhL+9/iPyoL/bvAgN+n2XsjkIHX3z8cJo/lHeVX7PX3D58wbeZe/4f1H927S+/aPxTKN1z4Jif9qn/4JCKwrrjgrLyI/hsnuKfy
# DATA sU93K/bR+ZK8nhr2nkj2YBx31c8/TuLZHo9WVIPQh0NneFX9KAu0e3thpU/NEb7arxB6zJG8Ku0kvrsRzU5iNMwktg3yrnQPajd6
# DATA k5SNZo54LWN8mRHgADn6/RxbCWbDvUm8fyh1VPydV6Vp4q6G4nt+fb94A1ywys8buLcmp6fJ2J5oyTpz9NMxqzhmlVVmFXMY2LGr
# DATA OHaVS7KrbCTFvgHWlQ9Bx6UZQCYJ830wZ5chXnm2RF63oU7HUICuSiTIS0ZcmAtk6dRD+YikvhfYZFcU6XxLkK5ty9H5W8ToGL7A
# DATA 9PEB8w80RUmMTt2Ti9Hph1Y04tqS1COBSJu15NgnvYXo+kV3+sIGTAj0ohuZYfejk2hCg+gF9wZ1de+MIHDp3t2l69i80cu5RV9Y
# DATA 1bq/1BoN4o8yQg/R0FDtGXodAlmGFkfge5lqh5XkdqPtYRIbL0uWKbR8RyKnAv5tQY3gcMj16SRqQSBxpmh8qIinnjp0b8hi6J0r
# DATA bDHjxj2b/4fK1KCGmehGYURm16a1UVe1wGQntbmvA2NI7ksc6HSgcxV05ujCoU6HOrML8eQz4/p7wFJDnEkOcUNyFOZvQKcRJJvG
# DATA gzSxKPCWjFAV/11IvWs2gLrFKvedcYp5j1LOUIuUMJXcIJlOo3QQax/IyDWNsNKCjQs7c/9xyeb3Hki0qn+KmFmEXSZwo0ZASbR/
# DATA yZliL8Ua/i113m0VoqrwLCyRPylwqjCH/jEHQOYKH3yGdFrE6aj8yXKDEA7qzK/FnibmC50g9bmIPK07zEBpP7UC7BA0RV+A1pTc
# DATA F2/DgRqcv8kAbtNdgwSKG9RdjvnmN/Kvm59hI8LdH+DDFnQpjlkjPAmh2pAETmILvCu0MPZ8SIdWRztzSQcalIx2B0esZXVH1aVd
# DATA FyU5IN4NY/q5BIPZmtIl3x7852f/V9uUopxtVbMKiimqSjKQdHEqYIzwHXsmaPJoJMlOiKZ9VeCuIc8XvfvDIajx6GnRAhqgs5H1
# DATA 80SR9ZOhvYIHGf6Jd2RFFK2YDGxKb6l5r4ezXBVwNpRJqfz0NhRh8JJGnZysUQnSx06uVK8l67lC9TY3V2/BFqWWgZcFw1NBFuFE
# DATA 1/N91pMhJzGvSK3piTXXWohNAIt4GtmibPPJkmfPNL9cCqJnBSQV0ffux1PU1YjQWjaGWBVDb1zyA3ydJxlD9Jr3FsQX8ZphnA2W
# DATA GRqIU5JFyeuoZdPfLlu/m+tW9Vxdqxjxaehd4IOu0zextyf0Gv/xjw1oJQ2pTrB4MIOe+Qnkg8i2llR31BYyxc88nxq0h6CFrL8M
# DATA IpqD1LwPaMimqfd9MWwxXyhAsU4Sn1f0EN449F6378AZQgmX8ExabfKqed+lrxEbMrX/tRnylat4+whRqOaPydHSJIOSSHUdGzg7
# DATA oo5fFT6nXAsM3IFkXzCmudShrPhkMhbI3TBSxGlCJT2OCaE8+D64S3EyMGPe0tAkEs60KFVFXka/YQlF8saVfhQL5Sn0yI7jhHqI
# DATA ejiUkef5GDzalxo8/tsy5pVP7bx1I0gFk/2Sj4NhswEyBtLASKZDqHYvm8Rzqk/uHDy2QOiMpzd95jfVEUEwqMKrCxMrD03eUbSQ
# DATA puMqxEJilkwjXDhaRjxw4Ol4JhMVGpcW1zJ83Lzze4P9EjSRYmPaZliUsMbiJJEBWaoWo3EmEppClBzFKXm3E6Si7ZhpbGPD8EvT
# DATA dXT9VPV8woLM6ox30tCE04o0Wh+ryR2ljSemCRZyee6AkYJlJ2R4AWYtV24RrsiysQ1XzBWprHvUwdQCryYSFv8tUNGCr9Tdxtzx
# DATA pFFqF2k9fR1CLvlsy4VcXMhljYKCi7J8/aMsGwMoz5WiQuGowKqnnNhaC94kXuCIMzOhsCQmVCyVN+EQTP4gnyfhin3WEgzPM1f5
# DATA RfpJ1sEPWZXkoy/3XqOBtNzf9NH3wvG6rpzls87ly4VwIsNhWU5i5Ui69N9BAuuQt53OBjoriuUxj7vZZPbcHmuEOazn+AuXR63E
# DATA jIN7DxiTGxOBCHI4OzWrVt9NTiCHfKps59seX1giOkWo6tveG3R/RIMpwBBASI6Ev41JWDxlg5tlJzJ7WGCjncdLx8y/HytFV61N
# DATA BTHakLAZ9HHBXUbAq588ilb0oorW8nbMgpkcgKTqWA4WVEhp9pdhycnWuUxYj9tWufwnlqX835CcPP+VB0XKs9+c/e7s81WFy9Kd
# DATA f8oFL3F/xTv/KV37kv771dnvvPNfnP/s7As8gXu/xO2/FwlMuv2rs9+c/3eIV3r04TO67Q9yq9OxfAEgm5dx3D9VBxDNWI9C8+Sc
# DATA R4KaJ7vlvWwpE1bZkM+6tfIgd2D4DHYmHBGYyTRqhAkrdzjEybC0MObN81tULF8XGjCRynASlkUIJ53+tgUsS01yc+qVwAHH1nCv
# DATA DI9V0OWn8hPKBM0THyqThAnOEBG7VkFL3i0xDjOO10D6RwXKFYJxopa7tuC1y1veBy49EqxitKMrPGwOEWDTAkFmzBKg/WY8GsUD
# DATA bMjHtmXZcRNpDXB96yyiNOjnVML9K4qWO9ngZlhS7F3PStdyp0I4gUvn65/C12t5y8u7+JckQnNL7v26vftOzv3Svv3WXLuYZaEa
# DATA cpnLZ9ZvbkLkslBGTMnDYsGwrVQKgGSn84W4wnmKoQc6deOwH/PC3yLTrUZPHB1hgeUhmUEm83iyY7XMjem2eGbjgScxGSSWv0Th
# DATA LwPjX7qrxCWq0WgCYtpA+Z/QUI8zbFgDUdKOOve87XVFVlJZUrUAFmRBiHPJFClIBXWICsDKZ1adR2mVUR21wHLKo+yhBRNwI7Jc
# DATA JcC2ETY4DUyngek0MG9EA3NnB7PTTOYSePj2oP1VkP01AXsnjunEMZ04phPHdOKYThzTiWM6cUwnjunEMZ04phPHdOKYThzTiWM6
# DATA cUwnjunEMZ04phPHdOKYThzTiWM6cUwnjunEMZ04phPHfG7EMYN2I2LNrSuKY/ai3gskjllYed5JGdOSevNbucpio6gq1ilVeEN+
# DATA lxovSpY1u+16Z02FQ3azHYybzWm12fT87likzizhsbIaWS481lgRfatbeS1Jqq3ktd7elNd+v91thSt5DQLKa7d9XXntWXntdLfm
# DATA VYnZrc1rs9/lX4t5bfh1LyD7vZ68NrrXYgOdQbcd+it5bdav0waanWuxgWEnHLZX7bXZu04baLWvxQY67W6/01/Ja6v79DZgJUep
# DATA NdudcbtRP/bb3+2W5HFpQB20riZiR2OpFrGTYdkSsWu2adjo7iBiNxy1iiJ2zag5rOcidq1Ou9VpGRG7QXcQ9Qe5iF2j1+p2ghsX
# DATA scMeqqqsbmjv2rT06yy1ui5jzvz+y+nSlYOujXyptS1BV06Zz6nsFkttb4ul6jlhnujqqoyKNetpBiYKasrVa62owyGmhgUn+U+D
# DATA fze6cPGMbMrrijKcGEOzqE6nrGadyt7VFONkxUAt4q5tAhPaK8cLNorNWS2wBZuuWozTl3P6ck5fzunLOX05py/n9OWcvpzTl3P6
# DATA ck5fzunLOX05oy/H7I1KSo5jnlTob8lXPrxHX+/oX0VojsHmJ6+8pY7/Dc1JSBzWYyUz1mQbRPFkj1NnZTXhz8xqn9D/ZvcXuE2S
# DATA VT8oATb1jcVhdLpDmnB7fIJnTeJ3yqlwMtajGXsEI3fmeBDdQfvNB+3dAfuv8QH7y7IfPjcH7/PA1nY2RCZ549OsM/JQhCxAsDym
# DATA 79u4EJ/tOf0X7MTqRew7eaDyJrgRSywE10yMWOZxuIAV8b4S6GEyBKpV6kMZJ2aohT5YIhrDOxi8oyVEwfoRa4OFFus3eA9osg4/
# DATA 7b1NVxOQ3Gv2Q6GJYokGxa5AdptoAmc5Uc6mrsgbUP18phzn0PtiEHgaNhc9msu0QrFMl1kPtzIplbocote2+AWzbj9IyNON1Wl1
# DATA 2fyqybffD0G3aGj60+gkTHGgXhGKnoQTOZofKgP1JigI6yRwAD0OUyGmkMwXz0MvQiZJ/d5ygSKZQ9BljvLVPOpaNqoNM2kJVrHh
# DATA AQKbMDx8GUahoVIPM2ZpUMRaIcvT8Gn1eLEle+9A9eYSmcMoYjJmEWloQwIBZkaNH6ZKwCCZZEqP0ajpcDLpQ+8EoxDnF6ftt2Ty
# DATA A3nNmkp8iU6s26k4jOwwchkjl6zK0VI5WqqroOONaPzG6Kq+E3MfYJAQKqInzWBDNfbQ4q66ZU7E2xAHluAOi+AAPaYRag4sldvl
# DATA gfVjZnQyF3KF22b9IongRl2A7A4qwRJ1gmSvCTDxJQ4J4eUXZFg/bzJsLuQZbq3PsORRZdkvZ7m+Oc8cGrNNF6a1xy++I5Gp/Qur
# DATA uajCrL/neQ7W5rl11SzrgBnd8N76mNsFOc4TMJm2Lll1vTbbVq6V+ehMtwp53iiI/Poyngwtj4bR4sXVRX5P3LB493DOR294AVvP
# DATA pYxwMo9efEpEsUNJ8cf0UAQ9rvveKDrhkDYHjhcmogoerDVE8kcpE9UZ/z+LjrXmlaEA+74a1/VQCMG1ELLo2D/LgLzm/RUhhSHP
# DATA e2hktIZZgv1D7AwS1jWtkSmhbBlIubNQieTNDD0wpaNphujAxYtNU7avMQi3vasD4Q6ErwSqV9CWw+EOh2+D1c8PbaxydrobcAwM
# DATA fcFmgYfcDvkq0wuPc1enKEorOYspuxpDcAq+TuytgtdB4nOh7IR7VUFE9LmRCKJky1hkZuQwyCbO1SurJ+cv5Y4NCvw+jELPIsg7
# DATA D51+8i76yTOOoeIJiaZuvlPCyTKFwKctysk6rGgF/6Bi+/wrKOe1cUkZyY82S0jqehURyfuFyD1C2mQyEKVNIzRTSTA1jY6oxkx8
# DATA luOwIolF/xlh7qzYZ8kiM76RbpstYpowywoEz5Vr3hthmp6ClDWZFcPjaciajYxaF+mpihIzKSv2QKaSMcTMk5mOk6vJg91J89Uf
# DATA 3UXy1SWzB1K8/Jbim/rVLIp0gTf7cscMoXFqZiJPpRWam/Ilm/mtzc2sO4VqZhP0z5dkZK8Fjxi6od/FEAuQE4oma0qIXa9yZJZk
# DATA vXABCFM0L71I4tkkOZmcCiV0yszGGFzhi8xSD7U5b+DDADk2o+JTNeH2ot1aIxZGmUu244dbxIzz8Ur3WJEeURTJaQQtVnI5s6Ei
# DATA A+eW1EpgeT8dxiHNAqcMUEfR4pT86RJ1HKvgVah7spIbM5N5XnQh75rro2VmCYec7yPMSDnmxhEwLBDGIrj21H1zW0FvrV2vPAY/
# DATA 2HkMJoNd0C2irht5M9bezh6eroy/WttGmhWoRoimGWSMo2mczZn72nuXR8yQowSTMD0CrTSYGWeZ1qk/SVIZX6WvyOA6CiGRjLDA
# DATA tfTL9aV6/ofV7+48rCrfRfgK9Pooaqgc1TDUCtamS8q6N4bLRINFwaGItvDpOJDjoCmVvnV8NEOoRyaiGmEisMLU4ACd6Txlvnoa
# DATA daWZOR/X0fd2KNgLMbS+eamhVdO6A5gM0/AEHYR3J0zikbVQrYJr+g6FHqIQ20KpckB7L3jHxjOY0XBjacgzWC5qHof8zFq22h4w
# DATA SMM56pyPhOr9FDpC9nTturWEV2rR2xXwfqoI7dc/pphLYA4i8vbxICtKYH5x/tnZ52d/OPvy/Bf0+afQs4Rs5R/oz0+hY3n+mb64
# DATA Thbzq7Pf0/+/OPvd+d+x3OX537Ao5h9EEpOT/g1d+QXrZ/6OlTO985+f/y0ENM9/zuqYlPbZ78//npL4Of39Fb2TUsBNP6Uffks/
# DATA 0z3/Qi/58uyP5790MpkvRKAU29IwXKlhUVkeJ50dSCyKXVifpgcV/n6Eze6Iog4gWaeEWo5DjlyFZopgYq6hhyjcYFzz3no0nwC+
# DATA 0GCKxkKuFaDJ2YG36me+MSH/JT0R+XMKmnYMVY8Zt62gudIoN6ehyUZp7sLWQl5TVxHAFcVNMu04Mbc/4K8eSLuWE5CEXaeAZpxJ
# DATA VhA9lJ2NEc78htAPOo0WTj1zl7a7AeVMXiXl1fJ4iqkuUjMGoIanRcRH1AawYz7W770XhdlSLd9SjS0hCsXqCmg5GitN7DljnSFv
# DATA EU8iFbJOOV5OAGm4nKzKae5mkpuRTrmvPStFzd3K4SQ1HS64CVygtTavAgdeiuXUW4MC148EdgICl8IBtwcDxC5LtWDLbT5vfeom
# DATA dDhLxedCI0zN2oUmM2XxTc1QnFfOMYIYE6XHaR+k4dripWfD/JcL8Om3oTIklqPlK7OH0WKAuPeucpy5x7cQA2Uuy93/VHDCEPvy
# DATA wBoFhhrKrycp8smaAh7ghW/KWzKsqjg++nmW8T4yj/dwCRbRQUXySiiuxKOUWidvlOCwVWiW0Zz0ppPedNKbNyK9uZOv2WkKdBnQ
# DATA fJtTgKvMAK5rAuCkN530ppPedNKbTnrTSW866U0nvemkN530ppPedNKbTnrTSW866U0nvemkN530ppPedNKbTnrTSW866U0nvemk
# DATA N530ppPedNKbz430ZqPVHLaDq0pvtkedUfcFkt4sLT7vJL5JqcfkFr2B0Iz1uC4Hp6Ju2MsrNmgKDxX/ErSL+oW94SjqrtYyNAGD
# DATA xtgPWp9Wu17L9wLf8+s9/tNoVbtNj/BxtdeotqqdXtUP2l7Qq3YCz+/Ql0axMdrdbqsXyTuKeQ6aQZ5nel+e53aQZ1mURS3DaDXa
# DATA 0aqUZafn+a3OuNudVP06Za/zaY8y225UA/qh3a36frfaqbZaVb/ZK1mLHw0iv6R52G+HozBYp3nYXFeUpuR+oHLcsUQYm1ZRijY+
# DATA 7A4G/TWKjH7XawTdT7vtapNK0uh5dSpT1/OD+qdVaotGk0roeyVpxTDqNNtr89bqdvK8UcJWNfcsy6gX1SL95qDZvoJSI3c9rdQo
# DATA vdhSaqS8DHq7KDUWrkCpMYi60dBSagzbw84wV2rsDINhaCk1+q1Bt3HjSo3Y217dBmnI4VoxLsHG5iGNZGxRQpRy5JdmxM3uNz38
# DATA S1DDY7iRJ6H9rbXEKL8ynNwx6h9Y+Vs7l+AUQShsx/zruJvnIBqaHloAvBAKVe1+OWFFCX/lopClOmlRndC/Dfm3sFrVbBnZyE7r
# DATA m2sVHgUsUpllzpcvl1oLWOslHDdKNV5oDBpPrrcCqZTAbr6d0yk1Dc9iS5MhpwPpdCCdDqTTgXQ6kE4H0ulAOh1IpwPpdCCdDqTT
# DATA gXQ6kKMQnfuuXxU9Rdl0DPFHQjNa8vGBPu9+Eql4Jss97im5SFzAE5IUTPVtbPTb81mScTAV7cdCImquaqUiVy5ORkhkQZ6sjtPL
# DATA UXtvHkeDSJ9GxBk5xA/7aI+iDmR+8sadDnenw3c+HV4+ouUOiruD4tt5t5+bA+QP4kfShSrkn2anWPKP5ZClLXxjjjxapKnoMhM5
# DATA 1IlnH66eesZRUB551dnpEVKRk5lZOIkuSZ9tWC0l9MhdnG5OpgiN2ue8HXP2LszZvKOETREfNt+H8RK3/YD+buHMJqe4EPnDD+Tj
# DATA i8CXbergkiSRr28miVS1KQSRr+MU5wjHuuGUcj5IbJbxCLmTqeA8OE7nQ5eVpjynIPCcxCM5wZwsWAUiY9eEEBSS8UYR2dEEgIgm
# DATA LIkcPOaSaEWUp+HOvGqVvLFjlbylOUHJJ+sKeT2cgFeAuXo5u9SZ+II5cy1LOEwr6o0QXaanUVO8QMLzOmjOkWvGH+qChP5iOZmP
# DATA xGbXUTG6H1yyXn6wuV6kRylLWQ4ZmeQ2MgtTmpN6M5rTehhnWBgU1K1YkADNQC7+A0TDJhXNRKEMhAQZ64jQ5znG++NTDW6eoY38
# DATA 1x1t5INkyRwWP14e5fWh2abnmn06mY6waQQyDTQIzDG9QodgNSMlYzQkqEHObEAVNxknS5x4q3kfYULA3ArMlCC47mgS/sQQdTwl
# DATA +2w+FF6yfj7Ywj2rB1WpIZpfe3N9SWrogzQ5hg1QmWl2cxQZ6VjeJEdGEy4HYOG4P/OWMxRXjzAgCGZBVMgyTcC8D6poXlx+hv3m
# DATA wx37DRu1Ym6xJGuZkWGaLME+vgRTxUTAQ8pnZBHvhyrWcKhHFjAtxzKUMiyziXhDMRcar8v1cbtUti8LQ0MOs90k3E3Cd56Euxn3
# DATA 13zGvXEy/VxTtvE+FrOjRVRZeVfLvdeoQ5dbWO+/RHHNtrqubKW0NofKhXDC38r0Zyv7IsVgBgl2DsnLTmcDnRN10vje91a2VepJ
# DATA /iq7nPUYf+HSFPz7pKDsBfEJ1nphxrEhmSdN4HV8IX+Ij06zu3lOeeteJDqnHYltPbOlSsy3ABzMBqotQO0///EfNIzgV44DobIT
# DATA BOktosmEpy5KaEIYvb4D/Jl5R4KywgWrRQzBwkYzlvFy2tfNFXrp+HQxnio0y4CV5wZHsfwsyI/JyDBtBqmZxfnl8Z5HkHQpauQK
# DATA 1VYa5YRzhg1Qr0CLzFAuXXESpiucusUGZVEjAxxZseolpNWyknGozaG2nVHbir25tRO3dnIFxLYRHN4k+S4LNI0Ujz6TuaOueSG+
# DATA wMH77AnhtwEBnPPz7LWWlaUTwYqMLYeFa4U1DVnqp8tv0/jLZ7/5irc3mF4kdK8fNcOZuWBWGOSASFky3i8K3duS8fWav3n9RW0o
# DATA sDMrl3bJrXnYZDe/YvLbu87sqo0X9Pt7mv93kSwKJrH3zYuybRIx2c6vXFDNdSvfja3ZVvDVLJjJrlRe5RKTj3iLh+kKmSURBQu7
# DATA 95qcCVZ5VtuT7aBafknGn1ikqubkuxWIvSNJPKX4k2ArltLKhwCblfr7mdlfgs5nwO17Ekw1TM0sOXwyjidRPk7EYKtdYK9OypS3
# DATA ZqWDenOUkzczPbBa4QTElY0rsvWNoG7JBPROK2+opPrMaKC5gzGkWmMPlWo5pfuxPThPh/mkB+EM3MFzKkCMc4phOueFXo4cQ4oc
# DATA 4cqTcSQAPh+4UDIQTfO4xgtbBDpqnhKzQwkN0XS2nNPQo/iDi+TSd7jeXxb0bIlw8Ryd5xC2Dtc/sgbXF+c/E70rKGd9dfYvSpoL
# DATA 4lzQ4vp8VYHrn+m2LyHQJdJaZ/9qpUOfWGDr93SPFtn64/kvz/7NqHSdfU43fsnv+s35f2eFLpx08M5+ffbF2b+S0YQTJ7j1QuB/
# DATA BvfW1g1IBaYJ5F2nGCfY3gyOYaXWDPTkNCQxex+NjDNh/T5h3nBZutC02xWlG3qEzj4O+xinZLYubNhsMyA770eYIWwT2/qY7jIZ
# DATA clJbBeifjwy3rbZVapWb09oStW+j/8Rbsq23Wnf+OKPm1jcWDew6JbZCEbbS4gpqgVAK4+S1Lmiua5fW+iAk0ImfKdeteqVer7PX
# DATA oAqgIarmfUAOxKAeVrDgSdc4nGMtWO/8X4T9Q2RS5KgzI0KB5ooekSPA2YKyhtaF5rYZphQ7z7MSz7qwAE43y7n363bvWjPr8l79
# DATA 5Qjm3aJHv26HvpM/39md34o3F2ssFN2O0T1PfegmNLIKBWeJn0xpttvFpEl3mKlFsyEWzfpA5iF2EleooDEkfajTxFSESQwtqdlQ
# DATA v3YUxhPEKwchtIpYW6hYLHjb0FT0lBycXmCOZ9kcRUKIlHrIrmpZecrMGZDJ+yj/rNLEW9HHZHMIr9BFPlPOp805vjHDCh/PYZes
# DATA EDUPJQCbDFkyS2BBZs6KU4kenBJ4e4RIWTwM1Un2SIBhlGEfYpyNsY4ZIqoxEN0VlCseYQPiYBxNQ493vrMK15x9kZPSclJaTkrr
# DATA BqW0LvRBO011doTPtzcLuMok4BrmAE46y0lnOeksJ53lpLOcdJaTznLSWU46y0lnOeksJ53lpLOcdJaTznLSWU46y0lnOeksJ53l
# DATA pLOcdJaTznLSWU46y0lnOeksJ5313EhnBc1mvXVl6azmqDPqvEDSWYVV552Es7hiOS89rjiRZqr7BTqKtt8tVnij19tc4/VGr7kq
# DATA 5NQLWJJKJWWJS3Xq3V6vv05cqiGJDOKUKajUy9qWtlSD88kH5rpFNalhr9Fpr3u+1drp+V6/1+6ve77b3OX5btTvhH65EqZBs+EF
# DATA QbtKht3qsXkH04bfqvqB7/G1qlyr+n6j6jc71U7H87u+nTRvGC3Jc3WH3WFvXQ2yXFjJ8js9r9nwyeDxaq8+7tVLyZm6W0mudwUJ
# DATA LO5CWgJLeqMlgdVot/ud4CoSWPWoF4WWBFZACXVyCaxgWB82cwmsoNv2272bl8CimVCVft9p0h4E5CuLcauCpxGPp1P0+ICc0X3S
# DATA GE6BT11gnUCqQyvrEvGWk8elkInlA1buDkuw30DxroLi+QPaa5fngevmfDpK2OUooawOIk64ZrGtXSxEcSFA5oiePfFRQC5/wrjB
# DATA NSt2ZRmutREfbajFCMMm0S4TPFbZQdzYmn7x9wvqqfiiNorDccXC1pPNzxs/fcFrNkzhNst6GQPfSY5rm/FuntaXjHmdTS4nF04u
# DATA OQtO58vpfDmdL6fz5XS+nM6X0/lyOl9O58vpfDmdL6fz9ZLpfMEW1An5aHhoq34tsGTKFYHS3RVbT5bpIIKBsFUdxiMGmapj3mvV
# DATA AXgWY4gVvJWmCfL4pkJe6F4EeWiMTo9kTDavvVsC09acgCFsBZOLiqh/YVsjt8O+aI6ZROg7DRWfvMK4RuC593Z+9J9w9Gm2ZizY
# DATA P3zCGP1xnhtstRzFM6oOpWrGNKKK9+HYSv4NDD7UXRFSreAc4zSUM1Tc6nhrH3uUaX7JL7Lypwh1aajBSaj3E4NPvROcWVTok37j
# DATA DJJZc+3j1E5V/0i/fHsb7uA2pPbJy3U3L9n+40JmhIzK5EGTNKo34TQg8iGo//CJAfOfvGISryFv9FZz4VUaq6DCRteot+fHIO/I
# DATA jbo2+OxRubyquMbYtvYXLue6xtstGZrM4fWUEONlqbM9wdCDRTqhKd9f/7V8xWZA+rr/F38h3+lRqtNPXnmLJR5e2X+8AXkr0E1D
# DATA YbZ4wIh9TxrVUdw7NoUrsSk4FoWvN4vCZdntnym7ggnASomErM9icl+EMLd772sabi4pH2Rdgtoy3lyQN/XZ/Zx5QHKJh7Y9+ID7
# DATA LW/zwqLQxqcK1SFgwep7+VN3kFPNQ8hHYzcS3BslJkWFQL16O7n9c0c28QIcrub/XrNyQpEU47p1E8pcI2tVEy7LkvVxGivoFs9Y
# DATA q5GwG8CMYckyPCDMXJYBAZ+AyGy6FA6HU45TVwyBvhijMh42FHjJTBjtLU4PcByEjOiT0YLFldKIw+iswKUEtxjoe7wwyHzjs+gR
# DATA x3gVs8aFOkZfj3PyJgUH7hy42wnclZhyHGeW48y6BKrbCB1vikvrHSFsIsNWc3kVRGAzz5V9bpux8TZI7lVkQVeuLvpreieGZhzX
# DATA t4E1XSJluMzBsgLBOlXkZMIRbRZAwFoxe7e/QIjpEGOafDpQFxSilm8V+cNhcXXbD/1KUGn8iJyiztEGSnkVVKN3vcOf2GSLEsTm
# DATA FjO25g+tKAAHLNlwkni8lWSL8HBTgDd0D0t3rggFbySTNzGs3HReXB55THmEXkphpHUUZ0tDcDaXXlNRFGb/NTwOH8gQq9jMoLCi
# DATA w6DoJqoemO/tZFbkQhPWrBAiLXZITvFjkcME6ZlIJE1OVSDUdHcwXAkBFz19gtNd7DqZc8oK/9U801zwiISRl4PFUqkwTeIpLvJG
# DATA IxBWgSSO1S7A3ZXprJQMIZ+K2DA5n1pIaxVDp5hb6hV+EzpUcz5jORfTzn89EGruZhxEdRB1J4hqYxEHUB1A3Qo8nzXZ6/uFTjKD
# DATA o1vE01yU6YEskzIBasVSAZTSeW9pGkQQLOL4DlcX/Y6uMkzYV4OXk9lCwyPKF7aczU4NH+SODK6cXZMbUYIiKwChowAC6qzU7yPm
# DATA t8TgsSZap04cr0GqskcBBsaflDqQQjL6xxxcmStMPQHJ+YjTUbmTPTdmWNqsVWQ2PrDoj3wu4krrDjMk2k+tQEbsHIB3xMAo98Xb
# DATA ECZ6pI4lb77L4rEVGUfzdUvKURYfcdnf5E9bsGtRG1x2EtiARamZb4KNhTbG7mrprFcQYNe1cUkB9sdPNiuwS8WKAjsmcZHWSFdB
# DATA +1OtxP4RtoxSydNlJtu92AJnzJ2qiHQxB4Iyp16BjrEJI8QGCq+/JKCrGFPjQc17M2aC1SUT7XrTOOPZo+x1wXYlVhHlTSByjXsr
# DATA rwyLEgMkiOh1qdJne2pp+5IFXbKC//Pvfr+5hgvWKBXNlK5pJMS/iKvGg3hhJO/5l1x9iblvCVQLl2oy16fuF2RtKfP44vDqIhZ8
# DATA fn/Eh8JpbjDtx0dL6D6q0G9FD3ciFSXqjyGBfabwjYf8m0zYr6NGr2ir02w3W30/nIopgMo6rzqxFkxxwGAr+3yF1RY81ZNoAUks
# DATA 2d1knvZYxgOjFwt9nEJaVtS6ZmAGRIcg9EfZodGTmkJtUDAd5Nmb33+7lPGJ1hnnnkrx6TJaRrr+3sUMDpM2mkDnTMwnYczBHL6g
# DATA jptHEIB+Uzokr0mI4WS5oXLCqPoRjhZwfVIFzhBC4oQW8hRkeiOoKJKrRKNdi+mZof2SFfnOFttTTkLqsLxC6S3S8Jj85gmVQVfm
# DATA h+oowVgRZIdililhmGiYKVBAo9xswcJxSAu4ROYn1JFnZmRQo+qURo2M55IxKB6tZdVcXG4RKzr3iOa/moUb2O+Z1utHu9brR6zA
# DATA Zy1X4Xxj3rvVclgaHWE/uBwQoYJkymXA2+Ts9YbyPONYRY4Mo9GIa9geB8J+xuTVNEPj8I7co8wZo6mgvhiD7Y9lN2upQosgQfYs
# DATA 2iDBXJHqIVyrdxfqiR0HW9SuPxqIBuME/Fkh4qXUkrohXoqFN1tGj1oishX0/unsq/O/Ofvi7N/O/nj+K+jenf8Uknj036/Ofn3+
# DATA S5HG+83Z5+efnX2Jv2d/PPvy/Ferinp2OqyV91NW48OzX53/Ak+d/Y4ust6eSO/R3z94dMsX539Hz/3p/GeQ00MO+ml0UjXSe787
# DATA /zn9/RV+ZsW9PzhpvRchWiOWZuvNy5TzYYxeOpNtwVBs+L6JzQjzPeAYIYYhmH4YKcj6Bn5/qLeTpNEgnivMlS0xHnFvnyZM1r9V
# DATA Se8NyZfVgZyYnh2lQe3cto7eapvcnJSemE6+kvihmJJQnpRvxkhkrTlGJzeils07qufq0AVVhUwY8bZpNFs6Pb0d2uzaJfUE1vNY
# DATA zkMPoswSN+sTgNCjm+B5HsY+yoclMtfkRIn6aIVz5lkT6V8+dIBGi6dTnNGBmBA1thEjvpT9bZEBLneqZyWxd3EhnMae8/NP6ee1
# DATA pN6V3PtLsgBzK679Bjz7To79Mn79dty6mGS5BixpvWfZdW5CSa9cVL0oIiHVkOkmSx4xs10i8r/iEysiiiWLs7LGKkwWx9EimfMz
# DATA UcYH2hOCS4txMsx2kcn7EHUoy1jlHFH1IkLAG3ep+NMYG0wSQmXYsyWOPjcXemeYLVMIg4VMMEqVzPH8ig7bpxH6D5folFtGeHBE
# DATA CRCBFVaq08aQhROR+xogWK31zJwanlPDc2p4N6iGt4v32GmusivYvVXcfhXYfh2o3aniOVU8p4rnVPGcKp5TxXOqeE4Vz6niOVU8
# DATA p4rnVPGcKp5TxXOqeE4Vz6niOVU8p4rnVPGcKp5TxXOqeE4Vz6niOVU8p4rnVPGeG1W8VjvoNzpXVcUbjXrR8AVSxSuvPO8kjFdQ
# DATA fWv0LNW4Rr1hVN/8TqeoGzcadHuqbiiDMXlWk0QjT6LZrOdtE4janhyeCnqF9DrNYNAYrDRU0PK9IAjGQad+7Debn1bbXs+v+o2W
# DATA 1wvoT73axZdqL1jTcqvSfK2AUmvVx832p52O1/GrTbIDv3mB6pxJbEUmLuisrYCupdxHmbeMs9HKK6BReO83moOg3aivZLnRrnt+
# DATA y/+0SmVtkrVUO/601aS8f1oNevrKlQvgB1cQuuNeoYXupINZQnedZqPRbO4gdDcctYtCd+GwN2jmQneddqvXbhmhu2FnUO9bQncd
# DATA v+E3O7cgdIcuVd2ONzx2L9atZX2470Q0CsRhRRIuLeatSMU1eMEsXy4rJq1wy0qQStfQSiCyFO+301oXgb+UU/U49lZn4KSeUUtg
# DATA a4tuwqqrmTSwvCghp9IW6br1WwXKinarMmtra8Y4Pr36Vd+mBreDFdwUFHHSbk7azUm7OWk3J+3mpN2ctJuTdnPSbk7azUm7OWm3
# DATA l0zazRZzk2Lzga27IqQ2xCm3V/a/Jd94yZFluZTkWbIIJ3I/etSr74WLcY1nknt8cf9VqgEcR6X3qCDaHBwzyznfvld4xx35Rj9m
# DATA PIoskrexHW/Pt1P5WA6TWYmU31lKhp9dOXKmFcRkCmiOdLhD1O4Q9bpD1KVjPu44tTtOfdnj1FuIb2/qmLX0AsbB4GuXVVZzzPoZ
# DATA EnnchurCUB3PVpaBr97e0b6itNXdbsYBjJwAXj2Vj03qe65ZUNRimMZMQNdSsg0c+5dFJ2yx4LWomr+Z+Fb8KaiYjVtDM+BQtdT/
# DATA BdnVz5v8mgsmw357XYa7VoaD3fPLThUqbZwPziZduSCT6qGct1d9L+hArOTQt3LYtTNYzN5GvYc3VI+KDGnQiyv38AajPHZjLOCF
# DATA yYk+kPzOCCybGEP4GH7Gjg59LyNYMq9wTJN66f/P3ts2uXFc+Z5+rU9RMxMOdptAEwWg8ECqqUvRepqRZF6StvaupVUUgEKjRAAF
# DATA oYButmVFyNadOzMxjuuIuxOxERN3d2JjN2Lf7AuNbF3TsqV5sV+g+yvMJ9nzPyczKwtPDfQzyZRNEihUZeVznjyZ+f/14fXvH3pQ
# DATA 0kQli8HLE6NIvPVC55Jax+fGqRmqEDsUBAUIM6enA2wnMHpUSPo4OPMnuCZH6QTr7jylYgmmAVvElggAToOzAiMvo3ZwksyTtZs7
# DATA thgATDb0fmkyiHRH9C7NXvYxQ+oxAIPbdxu7g1WCEO2srzkZ0PDiHCx2kFhnya62ZJ3d+oLbrZtCYa9cHogXzK2F4Hmjr5+TBGTq
# DATA T8qi24p/0OJjpDBFVjJUr1xV6DlR4LgIbOqcAtJ5k1MXqEkthqeup4Q4U/+Q1TZNgUWkXx8jrWpYZ9X2TEGa9/ToidA0FTiV5qey
# DATA LRZhntU5zEm6hB42SkwHyj5DBaMPaaQMJQQmNSlvoCh08pt8gzFKZiW4Oc4PWexVohxRFusYv2MmajHPASmqomc0iccFVmbn2GhV
# DATA 9pyFphXvbXwAG6QIiqwAHMFYEe0HWJhbHetHgK6oWPM2paijI/6Glrjq0OwWsaEkcO4VeMpX8A6xWVZUndBjTJK9CCpWO55lVCes
# DATA LDrwGFSgqC/LoqtfOB/jl0jAxu6TnKXpLM1FlmZunHIeU+cxPclAvXphSolBqpQVx0kyYJU6bhCZPGW/L01loUjijqrnBXFWFGQw
# DATA gu4cmhHWp5kKxp4VT1bvVLviZcTNKGBvspWg1B2lTarlRg4TPd+IsZtwAYd9bGAQgWwHBVsHCiYWl21aLbvT+LmZ7qK/LL9fq3Ry
# DATA rqrPy+/WMp558+P6Y8Sy/NuQ4+Lf9mvLUS66MATl8pNhRJ3JiF2LRRxZ1JYh1jf8wNuzVzLK1RJdUG7EDyJFIKMpCLbK9Q8LZLdj
# DATA 72+L6kUXXycYLxEy9pCkWPOQUx0p9xAwtg7CtCdaqtpCp0v9fnoeHJxLyb/HBwnnX4fGqVE+9yqlfO5VG1buPeKFGiSb+1qVSVAs
# DATA BdB5wnKUIo0pd4lfuB8BX4TNup46hCtCpeeQW7k2uHmGBcszzGrQkmdvUZ9KsXtzzFPZkUxgsnwrz9S6Sj2w8m0CU4qXydhwiofT
# DATA CYYciJb28xMrHjEY1kM1j2ZXioJnJmH72NHYvwZ5V9sg7+6jCoxFViJbH8xl30y1q5RLM9lX4Kk0m6h7UhQpzVNFKRXEPmmN2I/e
# DATA GYcH2MqrlwZYbzZbGjhLntl9+IZZ9t7y/MpGA4XwS56E2rrWmfQmcyqEGwF0n9AL98nmMGY6WbhPqOH1Fdqpw6rDg6TDJD+vh3Vg
# DATA 76EIBTPTClfM8olZlUlpoKdcZ01etOjzyDZ7MNu4ppWXZ1w2MErGGcdA3kDTefgIV5XXZej5DaphHZ1XoVep8Z4hqqjYFsguBJou
# DATA KUeM2G6Mkee6lnh701jxvZgbq7w3bDbylvPrivB6URwSGcarG08gMWtzvP7vo2fHvz767ugbMLaeeUe/P/r66NnR/zj6htFb38wD
# DATA u/53+ulfj74HY+v473GLJ0iuo387+hP99O3xr47/sYBwKEwK6zv67Y/e8d/hpyLd8Yx+/zW/6dnRd/Tmb46/YDwYkF2KAPZr+vpH
# DATA CpB+csyu58GlkkH90GUObB6Q9CFpDB8oNUmNCxxP2xNWv5cOhTIsmgh8cR/Tv3ggLkhpt3ChdnH6HBwAKJTwU+Aw8kZU3u7ZVhr5
# DATA SdhfifF6AyvjnfDQxNRxvGxfi+ogLhvktaBULo7kpWphtmT0SFXLfkzxHB/O3i+1Ud/8Tq6SnifMCy5DFRPRwped+ZGOlwN6rVd0
# DATA 5870ehRloIOMBTEGJFV3WYbKwSXnpehtsBdIZIQZqmBOEcPzc4ivO97bcUfPjql3k+m1OKdUSufIXidXxuX2zHwruyq018mpcGgv
# DATA Zw6cvzmgaV+nswJeitWWy7IALsIAWGv833D4v5zRXyrmXC5Y0K9r1qguggM2l3xATbE2lDLnfXXKClwDoXrFSZhN5zsTtTWCt0Cw
# DATA SEgcjs2bdFCccllwQnEq18FaZLDH7OuFPwgbcFK43qJx2C8oS44GtLgzRfFFHS5GGGtjqiG8htzJME8cYW0KmB0jMA8oUHF5wDlF
# DATA bRyumXhYpCxmELtH1sUkHkbaUcXLZwgdy9AwWwpis9CLxQ4xIChHCXOUMEcJuzhK2JpDzlpzoHVN58udBpxmFnAekwBHCnOkMEcK
# DATA c6QwRwpzpDBHCnOkMEcKc6QwRwpzpDBHCnOkMEcKc6QwRwpzpDBHCnOkMEcKc6QwRwpzpDBHCnOkMEcKc6Swa0MKq7YqHf75VKSw
# DATA ejfotp4jUtjc0vNaqDA7X/zAq/iNXlBrztCmatQ7NqJFtKlKQ3KIy0jKoMqKlELK8v2cUs9s2ZV9u/Bqufw378yFHjT9Cwy9WcsC
# DATA rzZzgUuqssD9Ss2GgOUCb3YbrVZ3NvBa0Dz30HOgt6qw2ARS5tcy0FvQyAUQBWHYqMw1C3rc8/3GfjXolxueXz+BQLa8TtRPASDj
# DATA xqYBZNJucwCyIGzW1gCQ5a4AQBZ02t1SBiCrtYOoUTIAsna3Xe5EFoAsqLabzQsHkOkGuhI+teMHmkKWu9+MjnqBIFiHNpYPQvPG
# DATA sn5c59ScI9N6tIVFmQXPrLsssFNTFkjZdjyUdxasCftsEOXenPMoiGWA53j+YrxJfkB2AkyqBR7JsvFISqbMLrMsWOgL5l5QvqPn
# DATA WtR7+5ldMhP9Bttzi7hozWYzT0PDKvNySlmu3AozZbHC2snfOON7MO5DhyFzGDKHIXMYMochcxgyhyFzGDKHIXMYMochcxiylwxD
# DATA hrpAoXT6USHiZaLObqnATnf+NCKzO0p3f/5RAQ7V/WiXLdgCOtoH+GkXVfKOqdB8ugzW0Xhr+7O4uyUPbX+mg6YWChMkHLajnSFZ
# DATA qNtF9ao7dvB3WNVZH9zYkuht30FX8OGNx9kxto7gxD635jjYR6jfL6WIYx8r3ov001OUVFbyoInxeEv1VtAnlvRTAoadm7sjtXs/
# DATA /REMuzuUPgT+Kv22/Rk/vTu6w2cyKE7041/wNYrHwtTkEmyy/o7J8DtS6zCh50af1TDK8zeVvjPlvULC6ZM/RvnZe4xDUvnzl2OK
# DATA PhM8KD/iRLJPbPk7ny9/HZPe2lHc39qipBaR5u1bbNoC8qayhGJCSTb1ghoSp36H3bjbn2UVxroscbfvo4yzuXhZDVKxRK5KDqmx
# DATA YPuzLMNQdCjOmLIxflWR81jSDemMb97UN++MpmSafKZiflvuxCk7uq/AEaGJ9Qc4dffvX/yTOtMIbF5809+mLoYiMRd80d9eETaO
# DATA R9phP8RxSV7+mA/986wufK7qCE8mdZucr8rqgTu52n9H6tkuZrC66lk3FMpBKd+ixtOhSAkLoY+rA7cyuvDaKgM3a/PqqTHOkJ70
# DATA FJev3V1YNT/LgZl+ZlWTeAiV1aw9qEQhKjpJZg64IFp8BiXu03zI9Km6BprHZKzYzkWagj2IhzRdXBQoVtLooWgmkxwzxulMnFJn
# DATA wulLvPj6EpuSZK6D7gSvrOT89atxMu/hEDyIHBBf1Qenwz28apIMkjHNzFYyZa6jaMXzc4T7Ikgz8xob542aWSRickrWjJdbIpIq
# DATA zStsd/2SlgYWzKaRE6OXqVsg4Cn1JBP5sIXen5BVVhDXk2jZI/LG8pbVvGSEWSTgesJ66E3HE5b6itV7RzTyD0U/IVFSH0bEfoXQ
# DATA x0nKoy/QEf1cw3EmlDOh1jShZvpXJ9rlRLus4Xep8XUdxLxen8ZgauVlq4yU11uiC2U3JYw8oyhBQzvoJbkRShACegDb8e5BxAZF
# DATA x5o6ocyFFXwsekLNMezHXSjeQHQbzgeRkBpGUUdjxjblp5iIKuCDktOGtHphgZKWg6esA08ZJFJ0rHevPq8CoozZjSYS+PJ5+d3Y
# DATA 7SPc7Pv8afmd2txRfCH+/DygU+zc21AlvwHDcblOflYWOZYFe/W0OD7PirKRDePXOJnu9bLG8AnD3lnCQ+OSpkMyHlmLKtswjfa8
# DATA n8SsbdVm89DTJ+hhNU5ZbG7E8r0wNikOe9HkPCgDZ8i/YLP8+3GUPvHY2W6hBaCNq+BOJr0sGSeu8JR5hrbpcBD2n1BeaflADg+3
# DATA TfvAdDOq0YuGXAYs3oZTEF5nOtbiujRInQ/TImuGm8IZyqvzLWvVkm+v0xgv+/6YqTONTe1TthXVuShaKmSI1aMhWBaSlyxNJ4sJ
# DATA qaJ3Relkx/sbBmJE7d4w/nQaGQVFqqQ0oQMrYdLDtKMXck1Evk5UxT2H3My6qU3z8oQ6qHs9yckPqO6wCqKWajYYUpNJlEauQmyh
# DATA KtSoQcKThdt+AinIGVNW5V7IsosK+deP1CSTs11pyBlR725+GL6qFlzbrAW/HvbZjlBThchm0cA44AxJpyNMwCiB4bh1qOYGbdFZ
# DATA lJ3OOx6v1CB3WY58rNhulGvdKIKIIqZaZFFE6Shqx0yEFfXL8SHrGZpJ+DA6OI8ctMe+TStgaXUWZkOpgq2gco3NRU3BpWnXgLs2
# DATA dPaK1GOmYe0QVB7KqAMysGGqYweF1yOLEPULWcYqoCx8SJUaOpD72Cqm9thcW6jKC+TayIJwfg3n11jTr5Gvac6t4dwap1wTWuoC
# DATA uTCNclVlc/RXmOJUzY1348pZGau8G8xkXMqx543evMyB3d/q5KK+Zia9vKvBHjnNFT3r5VzKzkdiZwh9S7pdMQ3CjtgFOYcE72qh
# DATA n9lGMr3Oltqesq38IrqFD3lDP14hkVJPm55Rfzfz/Ioc38QwMCbjnowXPnOHi4PwqdxRknNy0YiP5i33nfAmGU6JVaZrR1U9baKq
# DATA v5uolk+Mqt9YO6qy7QeR5U8nxU3fnsXOXDHxqy6Knm9Fr7widmpV0Piz5FwAT//A27vF+xQHZGLLjWx+jAd3XxVphSwLcSzEroPZ
# DATA pVydG9HgPpHjuLckiKwiG9+M1T7MpSUOHDGJaDLYsUztnML/fyLbtK0nqDQx72KUNCAdmTIchDS8A7YzokfJQMMMTFGBslmsBlIq
# DATA OqGabAkl1ez9tZCWGJKTfpFhlrxji97SAQ8zEZoovCgFrxP/4hcxhhR2rwynKQT500OyfZNBmnlR7Zj1ov7ohIXjmVLNFo9tv2q2
# DATA DCz5L3u26PEH+JCV+KkCk61c0iijiVV9xIblEns5rHKLdTgdk01MJp1NO/zvDC/8BrTBPIPw+Df4e552+M9HXzGP8E9H3x/9zjv+
# DATA z8dfHn139O3xf6Env6dPilvIjEMQCyVwDtljIOJXwCgef0E3fH38D/TQt7jt+6PfUzj6yd8dfQ9c4jPGIFKQjnn4PMwwTPXKJhZc
# DATA 4UE8QY7SMwXlr+QORyMxWDjJ0J0lwmQRPaBSFBoBDCtD8KCeVBs9ozhq02x8Fdzwod7GQAMAo9Uc2tCaTOgCu2y44VypXBzaUNUR
# DATA fRs4G5q4w7/M3Y/tK1aH+yjpqj0t54425AjkwIZxypXdYQ3XK7Zzxxq+8XTURy8TamfIIOlM+yHI68mENXt2vA/Q93Pfle3z4sUv
# DATA bIynZ83+J4rDdMA9ZSrboOBCSSahXssKh4KOmQManlwFl1stsy3rqnCGJ6fB4QzdSH+GkV5zC08zwL8cnsJLG9zPf2xfa2jfcGS/
# DATA nIFdquVMHljMwqtqORcBJ5xJJVYAQAJSnL+4bSVWn3OcTVAoLk0FlQNtTW+iTlE8vPlathVriW5YSUP2is7m25pEQuNlzWKXTpI2
# DATA rzjyeKxRccyP41rSobn2MDXRj6bjxAsHjH/jIT8isyFux1gaz9kEOQsgeoqDxQi8E8EbpXZUq7VCsh6oON+LwhQRYtuuPYErRoxE
# DATA 9uoIpU7W1lVRt6aHUr8crdDRCh2t8KJohWsONWtNbda1jC/Txj+NiX8eFr5jFTpWoWMVOlahYxU6VqFjFTpWoWMVOlahYxU6VqFj
# DATA FTpWoWMVOlahYxU6VqFjFTpWoWMVOlahYxU6VqFjFTpWoWMVOlbhtWEVBn61GrRPySqMOl0/qj9HrMKZheeNSYWB71X80n6x2fzU
# DATA rxcrda8e0N+9SlD+tNr0yl6t7FXq+81mLpfafqvS7s5i7Cis2kKMXXWObCgn/QTg18wD/IKKP0PwqzayspZjaxnBL2pEYXsenGjx
# DATA ARtBLvhypZkPvllZGrpJZi70ailYEXpwqtDtEmn4XrVa3682B9S1FqvN/Wpz7Zz252GEdd8L/HqvFgQzobSDdqvVXoii3Bw7KO1G
# DATA YwelCVrYwVonaNQ7J2IHw26rW8thBzv0d6dsYQc7taAeGOxgq92utqoWdrAcVBuVC8cOmm1qEP7fW2u+voLbJ/atN2cXaXN85m1m
# DATA oFRTr7ci6m7isCDxWwgwDNRKXHmO1oeFxbkXzLjdbaNRF0h+3k3mnufDDvBq8scOk63TtXMo0KYTMkWM3HxQd8NZQ8XCBuYja28u
# DATA 0CO6WvYqLfL2ymJKPmll+D75L/XHnnGvJg7OZGthNk9WmC0rk8z2hAMOOuCgAw464KADDjrgoAMOOuCgAw464KADDjrg4EsGHLT5
# DATA bpJs8WIIKY2PiiP62z9qlG6WSwWaWaqfDrgIt2XKpjFfb8ghGT7ohkZ2k38Fl649QMCR9//9b16zhG+dKBrtfEj/DUFbo3Dv7pZe
# DATA +/DGB6ylzufoeKEGgdCPEsQOT3kowhKWOXyDuHitQ9zLdLywlSLEbfMUPvG73rGPsknqvCidwI8c3fb+/df/LyIzl/atSrl0U66y
# DATA uCe6BgSpUWYOIebOdp90ttud6X7Rz3RvSgq7Dme9Z1xsqzFh76JpmCd2vPdQ7W1tl4VwsCs9Hf78HI28CArY7GH282aAzUsCnJYA
# DATA lvfX6rP67zK1SyqCvKYbGV2bH8P1GHqdhH5ID/iM9gM4IVG1WAqoF8bjHe9RPGH3kxZ8lwoowuXTkRxPVoWbO74fZlJGI4g2Jl0+
# DATA i5yJ5swo3MyV85MIpnJo5HZgE12+0s0VnYK1WpAzhpwxNGsMzfWoTvTGid6cZEZdDzGcB1JfmWjRSQz+4pOkZRRxHhrtBmqG8d5Q
# DATA kb+UhprCR45pWGhD3KKLm0VJIg2BX4V7VONxeEM+y3eIDg3ckH1bu2WBZsra4K/HUJ2BfyxTsrF5MOy7ENUOh/taD/dFSYE+iUr6
# DATA hFvNctgXux1FFpo/Lr+Xt+dyz/KYPz0P8C4rLzbkrjxawU/SuSrElftoFVS6YlsJcOXxQSJiTckUgjEh5FgEsjJAS9ESiajhIXuh
# DATA RJZJzEMa1/bhRf4F5FnGg7x6kagUke2XZONdCEEYqh2haNR32VDWZ06l0ajZwWJh53kBaLPwJjZJlkCTY1rKAWMDFpQ5Y+gBSxD6
# DATA bPyrU5fcw7VL7qEcMBcrXRfdu7BF0BGGzAag4thT6t8pk76iEavjKJZQHh2G4mNJH1H7piKQSeo9zWeEx1Dti+LetB9NFFhgrOKS
# DATA jpLJ2Yssl7LLK7OsN9mwzH6yilam+iUps59AgAj52EooQjYgiqWJ9DqKFjTbE0YW5S514riYdMkaMTytbnQgmlN6cJuIJDzulMUd
# DATA LukDpr8xc8U0Oi791jQ9PHtp5dP0HBTX+2sX1/shwO28mEF9fcajSnuipW8aA/V6e/CHP4kOxdpvhVDQ8nrJQBoWJgdDDo016oYe
# DATA FdQYtDCgcsCrYgd8N34q+DiGJmSFOSv8dvZCy6fs0gotG4U3LLPHy8tMj+eqVxTlQFzLykv8EdiHj2GAmlAqrMC+OGJYHrmtxgn2
# DATA xnn3uHy7jO+iTggiZBj3xPLEsSlvNOXDcyyeMATa5Rz6vSzu179EyuuWyPuRUq7D8DFRPynCpZwPivQAI81JrA0R6ks8Pt6FFnAo
# DATA goQCBlSthvs3nlkjAJjdPJTFqTZSULqif3cObWY+IacqpsslzJ0JY/Iy+NmsIJyjzTnaZh1tdpVyPjbnYzvlYuNSn9wFCU7LlFxm
# DATA ehgBUblhYxoX2xVCDS6IPJfzZOm9J7D3eZM1lp8avG+GZ8Lq9xNAZ1kopruyLmXUuJNQZ7U1OWwH2ltmwF08L1C79rbagxMBdxJA
# DATA BrhT3y3A3UJsnC+XNTiutDbkTnbzwF2ID8IYEwoyVIo5r2YciOqBzHuoQ5jz2dVLjP3CtnbvAAuZvL+oXlru5fN9fuRx9BQ9Ucd6
# DATA in5Z8ViVH3ub7j60n6mWVrgJlyLqtGmK3bRkqU2eX0id7bo76FEo3idkeQ6jwx1b8lnpOksnAIfQQeL53NLCsYLF6Q1rI5omKdMd
# DATA q87UWVCcML3igZuCNu54cWhw3yIee+Xu1+ra/GK17cxjwCUVWKVc4npntXDqo6Yafqn25LbzNRV600qGnULRKuwFsvCfStc3pDj2
# DATA ZarIqtmj6Rigd1nYTlLWT7UEsteAyL0gxnOGkKNeJGqPw+7EQsi9p68Vj//26PvjXx3/GhC5o9/No+P+ZSH+jb58Q099efzF8a9w
# DATA 2aN/vqGLX/PfXwEcR1e+Pfrq+O8MEu7Z0TdKIR0KXyNop9KQ7TBx197UZ8s89Eyd8f463A+9NzqxnMUS0Xu1r4Rnv91xHA071IHw
# DATA t4Nk3O8Y6x+e7+lIfKdwJYjrrH/IdN0ELm2hiLLTIFugUD0PnoqeUkPrrETIvQ4BDdaa8Phv4Uk4jlw2IzCdwmVz5BYXzcXB5HoU
# DATA HSYXZHBqrq/6+kkwufuhSIJfBFCON1+R7Uj/0pggriuM5mgwDii3XtGdO1BO8ixkM2eIzk3mVWY6pQ0bNZkaSAdFlouuKLzAR8Mb
# DATA +l22tvemITWKSUR924/j9EkB1g89ff/BT710FClSBo6/U9qUKsyUbSC4Fidr0OYW19HlJs7CNnhdsHOLE+PQc856uCDrQWPpTm00
# DATA vBQuxMszGC7IXljLXNjQWrg8Y0Eq6aLMMIbC9WxoF0Gxs7IBoDksEneiEThUZMqYgdrkEM/ml2RLOxkMpuiusYD3DmYQbXZYsKRI
# DATA SvnSjuwRfxyxg0K8f8iwVG22p5Geioyvd+Mxn6JN07UJdwBppco3q2FilCH7ZBGOxc+hfu3SXDnmAw68I+i95BMa0TxOXpsyMOlO
# DATA dryHOt5yQEHBwmadwHN2i5wV0Agyo2nBJDPkB3RxIB3co0yO2+I95rQPxV3DezmjIXN0cEIerQsgMlUlKFcd884x7xzz7gKZd2uO
# DATA Xqc62LXKLL/0mcZ5eFRPO89wADwHwHMAPAfAcwA8B8BzADwHwHMAPAfAcwA8B8BzADwHwHMAPAfAcwA8B8BzADwHwHMAPAfAcwA8
# DATA B8BzADwHwHMAPAfAuzYAvLJf6VTKpwfgVZ4rAN6iFei1KHgWL66c4ejkNFqW7/UZhdKgkcuuatCsB9EMWa1cpgKoriCrWa9unvrV
# DATA jXKrXKuc/tXl2qlfXWnUW9XO6V9dqZz61bVys1Ktn/7V1dKVlXW1fmVlHVSvrKxr/pWVda5dNxuXmeG5dr3Zq8+a4bl2vdmrz5rh
# DATA uXa92avP3LhKV1bWuXZ9uWWda9eXW9a5dn25ZW2363JQu8wMt9v1hq8+a4bb7XrDV581w+12veGrz9y4SldW1na7vuSyttv1JZe1
# DATA 3a4vuaztdl3xq5dqKjRP/eqzZrjdrjd89Vkz3G7XG776zI2rdGVlbbfrSy5ru11fclnb7fpSytp2PZRLXqVe7gW10n49eJu+5p0O
# DATA 9VYtqLYXPlat1vmxSm3+sSocHfVNzDE1AbHg8n4tF6TfqFTK8zEJSoFXDoJeuTSoBF6pVy7N5EYriIJWfSGSvXEqmnolo6mLP8ei
# DATA qTdKYRTU8jR1v1nxy0GOpj7DVwdNvRU1292Mph6Ua7Vqy9DUw2arG5YymnrVD9rl0oXT1NkZXGzxJn3j6ZTFdo1Fz7ytDXFY28/M
# DATA AtHNUtyiZTe9UaPOGzSxPZOZ6PO7HWvws8pr+CDYetsyata2jKVAdyvU1ax1KS7ltAzMsouuEXwsoRd2koPbTfoRf0qeKsXPd+hV
# DATA A7jAlizBlueCW52HWYCe2mqq96/JspX5dbRg94Fa69U1zCwDqL2gmae7MHOiIL+8XVoOW7dLaoU7fFFdYyc3+9UdVN1B1R1U3UHV
# DATA HVTdQdUdVN1B1R1U3UHVHVTdQdVfMqh6ZjEq7YatbWPfUaq9h6L9kQl/3BFiFXfZbCv3DxlXLqIixUHSiXYFXUEXZZstGnV2TUQm
# DATA irBBdstBUAv4KmZ5IpuW7mo2Ok+NFeJc/YZGqQHpiBhcEBMIs+02JPB4oGAj2S81eUEy6SBkLkx8QTXntrGT0lAdbZUKteo2jCMc
# DATA VNm69fMP1X+3d//qL/DvmIP56NZegcrV4rRz2XrzcHqoCux+th8O434/vF0ujPpTmvantysFSMbdDj7/OUeFp7EmLh9pPP2j6d5e
# DATA lMq4yAJk3sN779022Ph2FPe38Iabs9nzox2/wTT5t+LXBVr/Osv/ZDq8M6FIACKAQ5N8BKH58aNYoPL+TlkHic5ZsUQwKojgBTT1
# DATA ROiQX6jqDDTxJpDnm5C5rGuQKAlBskUB6TkTMg1ZuvraKnOKMzjuLrFkPzMTDUikzcjT0tNZJd++g5EFjqsZjRyIfagEQMnFlrzh
# DATA GMtA8JeFvECH06lzOnWb6NTNiLk4xTqnWLdA82c5y+K6KNl5ozHaKWto5eNkpOzu5SXd9qaQxoUw0zLtNgW2GII3G7djFTTmd6zG
# DATA qsWqmEY7K0mXR2vNydGZ+3rluw8wNFHXoiMu3nAtN/UzGbeVYlpGvoINnDChHhhAoG6wjFNkFf0JC9RLcCm0fD0Z8/VU9w7EYqE1
# DATA pdTmgNjyrCcZ5wllK4pzBG18SkoM41pzCPnIX9Ll6ERPAVETWS/0VOZhGqmWKfVxun+s7CKW28uUbtXQqNP/yBhSnjakoFgHvI8o
# DATA FdN8WKgnKodi1rHY8X6GkXPukXZvCt1irT+mzJUdjycNuYFW8MACQBVPbSFHFc4sCjIuodAnPTf6WMasxIgwg4rpVeYsQboqR+6p
# DATA Ll5yRPXq3FhMbkySkWIbcF1JxqwmB/WzdDrCCI0tx9BzprrWjjpW/z8JnwhcAVYh2zOYfI0OVaHqwSU8CA8zi0oGIIk9fNXe44gd
# DATA mTpuDHYNLVOMQcT2kMN1K56sSja/H2/7JKFMa2EwDLnO0bxBJ/xdeFA8y7bXqoBMg8rrBQoNlUW7KEpY2BpxybGUXNihLjw2ZBsl
# DATA KKcTIDJ0Gv6kJxiZoJxm3TCgM8xamTHVmGqnTTmVDdTn9JND9vrOQtZEGezFFzjLRh1noDoDdRMD1ZmjL485utTMvObCyvYC/zzC
# DATA rJ+zU6XF0N+THg9IsFWUhZo9wno9CoV1XeWXny810ZOADtZWDsHN8RaZu69SBz3bUvVxtNwmr0ZpZpOXOmoW9vnbovYyf0xMWn87
# DATA gVtK3ng4bOvoKPWluz+ZO2XGHnyyeZYIeVvP8hdO1wwETG+k0VrZryubsaeVpzl/tDHGBtti8WZllWl5YOZ1TEeWLWkYnDTYwx7V
# DATA 0wWD+cobmHlz1HLwzeArZuvC69MYNX9eb1sqxRyx60TCx1C9uEARGUdkuoQtsroV4GOmveP0qzQFTQDuVe4+Ggjwm3LT0JC5ubGW
# DATA b6iIyPv5WQvLgIP6PoqSUZ9a6Ae87oG8yOYfrGamiIsik5zTCc8bjpMQFVeD3oy1OIuU5iir0tPRVZM/Y+xj9qDLUzHTZIaBnRAy
# DATA 42QsCWYpqqtSpb0iYg/GZES2J6sjdp/XG7wUFv+hjp66KDNptsC9EFWJ8wg5eTBm1ezkYEhTNvopHkAOXVfWhbG5L5O9+di8hCLF
# DATA jpvsrPjTWvGzVc75mZ2f+cwG/NLpwsX5mQ1PfJbHYbBq1xLzdRn8Zb3ySz+88XQk+3Z4FZxMmSiZptrXegLPOAvG9HvWJQPwbZwE
# DATA YPbXBhobo/8D7gYRsTzAWN+QMZbNNGGWK6xW2fGbctwvZxCrdXiZ5vHH5fei1NlsY7/9CkbxfMp4Ld2kDt8YMaEM86234tdPRExb
# DATA weTzQF808ayeVCzBBpxpXvVX0D+KqlzAnhBqr5QJqyNtHrew0/pKxps+KbqVdWPLGzmyDmxAHQP1HTNxxO4cGzU+6eQ54/LdxO6e
# DATA l5LFpJdp7KiuwaR+Q6OSuYMYR7xmoT3Tzy+g2qwVSAfcD6dDmg9hQSCd5BnVJv0dwGnY7OI1AosyhJ59DDIzENLSy+x493B5PyZ7
# DATA x14kY0soetpWqxmerEeoow5dRc3EBo9QADaHKTas8ayDZ2xiRPFahTKUxmGs6E1gSYcj6alnyjNzoKjeMdtEkstYyz1ikDzzXOSs
# DATA 2CWPZnBMCzhMvMI2C2JiplUniQQfpWZ+HjhRB6hklBmMDG1PFN7HjEInc7JftFmTBcyepnEbXp44sZDZR//9+MujPxz/I6jWR386
# DATA /s3Rd0dfHf/WAzubfvj90bPj387Ts//p6PujP9N9f3/03fFv6e6jP9DD/0b3/ur4NwWPPn1PT/7u6PvjX4OijaCFpP0r+vvZ0TPm
# DATA aH9Bj/wr3QKS9h89ugu87t9QsM8o2K/w9NHXFK0/8pMUxNf093fAch9/4eja139CSJ1YMoiKIMsJIktzp7ivalMzBQivz8vAvFr+
# DATA QI0QobZpC4IEY+cUmXGjfqR4YYp2Rb3fWEPtmQ2WGa0rKdoP8RD1QZFDZ+fme1n3cNnwbKtELo6YrWpVas30+AJXzHT27lYUZt31
# DATA 6/SFK2MrorH+PFHZFC6zq2M9kqmtFXOTupeUlb1GoZ07Kft+L4FOfQiIOY2pQ22/Ugaz20kRJbk3oXKb2wMuPl+yWKiT2o/6dxDX
# DATA Hm+TIvsutb1UYSq9od6cskn9W27BZK3pqtjXJ0beYa/dsH7GYV3jrTcbzV8Oz+0ljuTnOZCvNY5vNIxfyiguNdEkPdvte6VN5SIA
# DATA 1SaNsj10WfK481YeHy7nguykpDTssVRGOOlJGrrYCNmTJVtZfabpeShk2nHvcNIbZAVm7YUMdW4oZDGG4nWI1O8nnomugHc1c5lj
# DATA M0w8aTWL4bw73j3+kQW6UyETs6KzLGGpXhUBpZNkRNZWT1FwJ2ELGSYH7MR6yFJlANmUX+04FX0KnaVtOCMcX9rxpR1f+gL50msN
# DATA KWvNV9Y0fC/Hdj+N6X4OlrsDSTuQtANJO5C0A0k7kLQDSTuQtANJO5C0A0k7kLQDSTuQtANJO5C0A0k7kLQDSTuQtANJO5C0A0k7
# DATA kLQDSTuQtANJO5D0tQFJV8uVMAhOCZLuVrqlbvAcgaTNivNa9Gg7P+BiDYJerVTer1RKb9P3X8zmYxQ0F+CtGp7fqPaCam2/AbxV
# DATA I/9Y2+/UO/7sYwO/GnhlerRSKvp1r1yhD16lUaxWvQr9n36rFxteteIBnuUXKw2+VsbtgVdpehUfd+NyyWt61Uax7Ntv5Z2QebZV
# DATA pROEtdIittWCuhEgPvV9vzwLaGvVWn6rvSiU6hyMz6akVfLIYAnXAnjVsupbyZPMozCot+ZiWC7Xzh7Dsl/JYhhUzjmGzeY5xLBR
# DATA y2JYr51vDCv18tljWOEmcUGlXKVGcuYYVivliyvlwG+cPYZBKbi4Ug6a/jnEsN4451LeBKQng5AG6cl4ZoH0mtXArzTzIL1ZbB5f
# DATA CWdBet1OMwoykF4tDKJ6w4D02vVWh+boBqTXJOu40rhwkB5v/yyusu53KjN8us+th+ZZdDmXkN/Iz3p0JrCNBZct5T02PW4Vy51o
# DATA bzsX8gyh762IxvU4LEjcZ53fFXZ9y5I3w/lm1+9VyDxZW3dNbUeb7+zPrVhJRzCe3niUs9yNYwFHDLQvHBvDihsuAVUXOaDZD2eF
# DATA p7xg83g+VZvypYHCsLwSdSyvLN4ONfeKHcSabFZrlk8mqm4MdgmTVRy0m8uhe1kJF+wyWTGLmK9tKrlWNVLO7tWFw1MB1Pql06is
# DATA oDabjzoIoIMAOgiggwA6CKCDADoIoIMAOgiggwA6CKCDAL5kEEDUBTVR3GXrtBDi0GcBEr7jAsuwle5IfvDpsF2pLXHnf9nFj0XU
# DATA ljsciIhH7KrhTX2luP28VCgXqoUa9ZFxd7aHVLdtb+vHzd13+HWmIm4NCzH4b0Pd7e2qJ6xeb/vOcGUuASCnR6wsfuo9Mko+3b37
# DATA VL9BejK6ouzcp6o7o/9Ar7PnGCMcHdva/iyXk3f4ELC2FTlDt2dSNdy9Swni45cwRnnejubH5+CQhB05+akwfxQ090oKgrfN5lx+
# DATA GvrhDXXeDx1FVit3adRlCVk5ZUz1URh4D+XQMZIwog6WMXcmYRO2eIHc+wv19m2x/BeXzQkpmSR7e/1cSgoxtXPUIkkSB/pzfP/I
# DATA FIECKia7XCu17Z+2ofOI5G4X9nI/vUWTCKrYCQ1ZEWXMsH0ohcavobeVXvMbpduVSunO3s4e3Qtj8We44R4b9Vs4tVBQAco2dFze
# DATA 1ndHT0fJEIJtYf9hOBg9TvLPlvz5Z2/ulGqIECVkSEW0tYfA9Be5G0p68ZBXNnEne6C25FMy2loUYp2KSQrwgWQmCyYC7riFDzd9
# DATA ZjYmXa/BRcqJ17/8sHGH6+KuNZFBSRcqJazACQASbpSE69rnak7Cyvgawairw2dZ3b+jqsbnug3wFHiC7UZchPfu7x7EQ5pY7fCp
# DATA cq6XTye//KW6eBC1nsQT+yfpLe5vT3o0TntvjMdcu+VIujVOI32cRVIPfvlLzAfv3acIhQdhTLM/zj700wOMkwsq84atKBlZjUj6
# DATA R2kodz7n2b6dJ1JGEue8eTF/fF1Ej0SBB9KHcoq7FXkRTdN026R+x0xlF3R1fD4u7tO0LtfpocjMYzLkbVuxpEBVKSwIEmv89IgJ
# DATA ynqOs/Y1afUSjPjUzKFap2XjtGwWadnkD1o7URsnarOuqM1SAfKLErt5A+suPLpCbWIY2bItWvjm6gTULkNlXEwBuvwYH7wtFEd6
# DATA axAPp5PoJB1r/azpnMwFI7msVMNnJaFlb4jShC6vkrDWx3wp2nxcF4rxh+iyOL8TFs6g0uEFtJ6sNHFxUgByfz5jzHqSlRPmRzZL
# DATA ecla8oanQCW+M58R2oOTZYW5NUs6P+jPqFuvfpe//rv8fDbjwfJG7yqv/65y7l38YGWjd1XWf1cl9y5+sLrRu6rrv6s6J7V+N9jo
# DATA XcH67wpy7+IHaxu9q7b+u2q5d/GD9Y3eVV//XfU5/fe7DfMura9i2vBSdXV7+voCiKnroUKQLlqJyBptqO97ImglHJ2hqZx0YDJC
# DATA YvYAbDJP0geQWhrnujwJwS94lYIX8HBUB0UrGrKQqocdBBy0AIUHhgRmRYwGqsX+Uw/9K8MMLNkv423PVKVomMK8QSuCYRBEmGI1
# DATA bq4HtoaU+fMvJuSgrW7qtHrq5GZKL+ZMaVMQ65XLgvLmrmyf10UgPC35zXPmdtripQthnUtxsqwhyCcPTUsVLgpkxldgZa+BOOpz
# DATA Iha4pry5l+0c1MaVeC31fFlO7FDu0GQaKppQSTKG1j2l0BqOWeQKjlEyhvA0mVVkXzH/lNdeRKx1JNN43toFHUbM03lXUwEPqILK
# DATA lBt5Qk+FFPfpHfvYiShUoD2wyVh+kl7OjBzo8mkx9M1zEWYfa0bOaMdepmT61VhKuWrpjCVnLC0ylnJdlXMzv/Ru5qVG1tVrquua
# DATA T9U5ZFnpQ3gAhnQfb0bKNNZHYzRNyADPNLK9Kc2P2dU8jpQG9py8NzUXowBuKYMnaorPdWjGsZyzGuZF1M19NK7qZswjEpWu0VfG
# DATA sJl0u164n8QdXv0cJnHKLvGx1tSW7iADj2cJ04puO94jGqK9LoUmIuopr5PKUWIMvn2JS8r7FxHIodECp55l2kqp0U8nYrixjByY
# DATA 3x1NhEOMd7z3lM62N4jb42TUYweMwsdFYZvd8niecgC61ei+FnviM3dPyLbGUKnB60x5FE3EjEgz6ed+go0sE9B8ZQPeKGSoodXt
# DATA aYDejncPmUlBx6ORAm8jCHbJ3fGwsI2rjN4O5S67zD2ckUBfPETuaPS7pJtT5R3Q23hlfEXy3g9h1wi3eC8xqvO4yuYWlQTMYilg
# DATA jZ2nUpdKPkkGyXicHCh9b6n+vEqui4arvieZOMS+zmTahgYMY9DFd5Ud4s3SJgx3A02nosLApyjLq9LzJsvzs2cMCzxzgJw+WXQ8
# DATA BYlgLYoFqhThEwxSEx7CemQy2IYltUlMGtjUS8U0pNu7OKGOpmDGQakOwCEKJgAvehIxfB41j7JxIIXE5GmyLPdQlfsg0VNkpkMM
# DATA zFhTSkbpbCLFnjqJFPS61HNeuUJ8JEclF6azHmFEmweb3EZaq9ctascxhrmlXuVVTuT8QokphRWZl/mV+ZVnfK0vr6VfpFmZxne+
# DATA r+HlEmk0GQtLmAXciM73bbxg8pBL1lTWCTodqxNGSznft/LSCfZ9L2+Y+RfemvbP6It/cWc/GeKS3tZJknFq8y3/5ej7478FkPL4
# DATA H5k7+SsmXH5x/Nuj/wGi5NGzo2/mAZf/wgRL4Cm/8I6+xT8Ms/z26Nnx33qMvvzi+O/pz5dCuFQB04sYa/kdBf7N0Z81vZLBmHTb
# DATA t6BcfnP8D/TbHx3C8vrP2x7JTGucwEhiUxiLRsl0rzdhRo7ITKvhtR9PoK4hp4jNRGw61LYLmVIY9UKGt8qAzxZMKjM3YFBgFoZ8
# DATA BnUlv/IR77igvjDue5+QxchGlCNZZnM43QtcNsZyYcFcHNCS62VqzR91NRXkUf5mVFZz6wNVczG8nSfNkoxVFlJQa5iy14SaxMiR
# DATA LNcorXMHWd5TW6v61DwOiwdh/0lGaiKzGrwd4H9UsmDrtkMcN6JRdgx5NoXXCTsYIQw0ahhFZORjAZ7q5SHPDRQFCefnR3MkyxNq
# DATA 3nKzZFFzuiqi5QmJcDxLN8afZYzXMMvTDu0vhWv20ob1ixnV1xrUNxnTL2FIl3q5IAfMgH6F7eciCJcLkurRPJQ+MXsuVMukklzE
# DATA ssDrnCGyPW5jnEWKObmLoswbn9XD40RAgdI3tbBuzvENOW7DHGpvHbhlztGNKKlkGO1Pdndjq593QHNsrAGL8kEqVEDvp2lmQsnI
# DATA T5Ybdnl3KWYxDAFBE8ZDXlsytEtYO7G8QHmGUWi8kHXPQkMq32onojFyEJPZcNCLOBahx6YJb7DrRo526WiXjnZ5gbTLdYaYtaY0
# DATA a9nEl23en8a6P7Nx75CXDnnpkJcOeemQlw556ZCXDnnpkJcOeemQlw556ZCXDnnpkJcOeemQlw556ZCXDnnpkJcOeemQlw556ZCX
# DATA DnnpkJcOeXltkJflajUMaqdFXjaiZqv7HCEvF6w8bwq/rJa9aq3mUb55fqXU90uB59dL71brDa/e6JcbZa/SmOFa0r2teRzmwG9W
# DATA vDJldOAXG/R302vWitWg6PvFMoUf/OK9qk9hN4J+rVL0S3WvUff8cr0Y0C3VYoVe3yyWg2KlPlMmQVRvdeb5gBWKdv1TPygVg5JX
# DATA bvheaVKtNLzSfr3xdrWSD6PWbnTq5fkwGlUvqJY+LZZL9WKDIlWuFn3KC4pRgJgWG/UTyJomcnMcPb8hr2vHY8yW2lz8NY6E1+ai
# DATA 9aXmjgVUmItvJ2hUq9VT0PK4/mpanjQFi5bXqgVRxV+DllfrRDlaXlTvBM1WRssLujXY1oaWV2lVG+WMlteoV30/unBaHlf74mrD
# DATA gL37M75pKiqcvfzcCkDbBjl2miR6Huem8nXe/4c/1MLvnLSGsNjYWQZ/s2J5MoXPhuzJg5tB9qrzkL0smA0ge9oBuTSP7JxWGaow
# DATA dqr+2R6jMttpbAyYQWzJNgI9dqsFrtJy9l2WrwU7q1aYEyfkhCHaOficg885+JyDzzn4nIPPOficg885+JyDzzn4nIPPvUTwOU4b
# DATA TiMUtc1DaXxt1YDGCCLJIZYbWtifeoY+ht6gv3t3qz/Hd1Ip3tYd2WsUzNOPZFrzcw8ftm/285WMa/72zidJPKQAPqT/wIe6Y8zL
# DATA D2/oY+dZXHYmT5GvH9748dyJdBXATXzWpKj7ZoeCDlWDnzRbySmEu4PVKw5WuwPVL8mB6k31wq/2oDX7JTNX2jyOqJ/TwtxLkg7O
# DATA FnvsJzTHbJkkgUBW6Gxf9fns5+GMIv99zlrtiw6Sn7dq++Jz+Qv129c4Jp/5aY1+eCQCdShtLTupKofRmHkcURTSZBBBCIaP1kpV
# DATA 4xPwyv3GRBbRDcyfL89Ojhcgg0y2ZtbYec4IPVN4gJNuF45pfaBZdA8RuFQ1fsXs4fNNRMTnqokcyA0z6+RqxGqu4jSred4ZVM6g
# DATA WqBGl1UoJ1jjBGtOa0cttdcuRsiG+3TdDMiSEu0K1sDoJZNkbxyOepao+JXppp0DwJLG5R8rGRpr9NpQs1iMAQRyjoLFauzXg/kg
# DATA HHHmWGP+IuXbc1Et/oDlvaVvpNoIhRT0fBcgXPwmbHV+0dCLnlI+eunw3OWDWbT4nWE67YcTUS8/VMk7QEJH1Il3Perv+v2LkC2e
# DATA sqbSRHNnpqwBPtMazve9gShPQ+K744kIvR7naPg733cx/fFBNE5ZigkrVcy3F1kYZhsVw5gM+OmIGmR0zmrU9awTnbGgqThD8GCF
# DATA ASIG9zlLRM+wJrNpmQSZd0zSQ1oryBscGvNDehuDo8wAkLaiulkOyhTlMTmw649qQoeZ+pQMaHLiKF0iLdUGYFHrSlm6VFAFYnEp
# DATA 7xEEvqOhx+CVYZsKSstPdRX1gPK+YBSyEtU7a0lTLDwdaq0knhGNp60WRPK5XJhJjGqS9BlfLOOAaByNpxDy8nSmGR0v5d6M5AVm
# DATA sTtUuqnroR5fnOmHZVC4CYibgMxNQPIWppuCuClIfgqydGJx1VqaitfBTIteOGLYcIgZhi2OnUZKd09LQc6IRTJqR6tDKvRRJJMZ
# DATA S+dxYgtAYqzsH4CfNBVcyKzEo7TYKTVl6ruoFPajBUqP66ptcmpHd9/kpc0s3q3DbHbE3OXWNO53jBafigw7GufdxurwqAWg1+ht
# DATA We1nYBU+KQtLWUD6xwyeba6wikCPWTHcs8nirOxeoaHbSkoeAq7ea7YQwCpVn1+VjRHq5dYdpme1n3o14R42M/ywBo8xlpqNuo9t
# DATA y0Q5cmdvpwmqOszwFn9afme7Hw9aHFF8WH4fdcwJNmXRnW/Ix+zeW5K2uzOYcm1rymq8bWpiRFlhaOZKF5uBpdmrM9KZ5RyOO2Z6
# DATA ypsfZKKq8jGfDzNgLt5JbboD2VkgE9sp3171ngxMMmbjbTIVypGVuw9jZjV1IoYJUWutiJdgkKST/qGCX+InWIlGip3XaoTXFQ8n
# DATA MgRGIoeJXZJpL1F6oqFAz7V4LAPFh0ZqllouT4u1e1tJYXqwzJR1qA5qXW4G1jbIwA9oTtxn3308btN0MctCzFGpYwCKy+7o1CwH
# DATA nhLqFj5RW3SoJ7vPqwRsG/PeSpjtg6SFR6j3i6ROU1E8SWXRTFHAuCzOI7usVrJhfjVX5pdpcpJhP4HkJ7WLvchkFbwJfE8+jwyC
# DATA SzJyx/uAxsyCxyp5MRlhh8r/pCBi1J0LJU52q4g7THPmadhgjFvUOY+sMh3PhhlVX5lRqheTbHobfhwx5+OhVav41VQhDiiWKTti
# DATA wnFfrZ5q3wycCNgGF0KrVla6eJqNn+H92zvM/IURlgCxJ1/IuQCOcZ/H7RCSuoyu4JuutE0GG7TJdwGiQ59G7a5IiS4K5MrUNvsy
# DATA NTeh1qmMtFbeojA9xOKeJsLRI2Tzi/Qw56fYIikwXtaM/CormF9ev4a9m1AR0xjZjw7ZTZDVsT79klk4yrsrDj+a3VITZE9cZqwh
# DATA Q6iHZ4eVXkRVi6JibUEdGCdyElVHyVoRFxRohOO4vTDf8gOx7K2zB2JzRbLh7vuJ3gWnlafZBFO70+AUUSWpKNE6v3dOYoi9KA6I
# DATA jCU2iiZA89oosf9LQGLe0R+OvvIY6wX615+P/8vRV0d/Pno2jxH7f46+Ofq2ePQnAMCOfw0A2b8BF3b8K7r++6Pv6O+v6e/vj353
# DATA 9L13/KWEjqCfATr21dGfjn9z9O3xl/Tvb/EmsMjozRTGVxTCVxpM9uejrxxN7DmgQA9l5Qf7eNpKpT6jQI+iZMT8Rgas89BObU8M
# DATA xE4C5XP2NmKgsVzSSgyX70IfnQmr8xuoB4lFQp6dxyupYm/BXGJ2+/DQ4cRsH4rqCC6bJpYvkIvFiMVDaw33DV1L9S/zLLHhBIcA
# DATA TR+LrzLSRePz5ImFE0EU9MKUhlNYsGTpJt2uw4mtW2rnzhS7H/bbWHWMZAHsMANUhwPeac9LIH1eJ/G6mEp4zIVjuT+zygGS7mAQ
# DATA 8eQXYwmvI8a/iJi+4XXiaLIAI3ZipVtuneTa0tUxxE5MgeOIudH9PEZ3zRPbeFB/KRZFLmtAP+fxfO3FkI1G80sazKVG2nmQbbe6
# DATA +qZzESgxO63iGFY7OHoJPYfFh3xCkQITS11YWCRakfR3wGDvj1KhKnHSJmH6RO1VQQTiIU6O4RifypL1UGIAGMlQvQ9el4I1dTKy
# DATA k1QbGdbb2iYAfCrBRjvYBFjbislAWGAXTKG7EE8W2QPKGmDwEewArF6lTygwE48YznGuTVS/+tiljT1k08k4ljJLhu1oPEwdR8xx
# DATA xBxH7II5YmuNNGuewFjTOL40I/90vsdzMPEdTczRxBxNzNHEHE3M0cQcTczRxBxNzNHEHE3M0cQcTczRxBxNzNHEHE3M0cQcTczR
# DATA xBxNzNHEHE3M0cQcTczRxBxNzNHErg9NrB2U50lX69LEut1q1HiOaGL2svOmGDE/qHiVZv3TYqVU9Cl/6pWiH9T6xSqwWv6nvl8p
# DATA Bp5fLXt+qezVy8W6h7twh98ABiyfdZ1us1nvzhHGAPiqlppemd5RrXvVZrFJF8peo4YgAy8AxsvzEXYTr6s088EGtUan0V0A5qqU
# DATA LDBXuRkYMJdfyteHVrVejRYEEFStACoW2asxXyWqi8hg5fqmz1v5UqnUvQrlQznwGkX6y/cH5apPeeQhc0ucxcsTYpci3VkNgl5Q
# DATA b8yQzswDc6Sz2ik4ZdwyDKeMG5nFKaN6VK+Ha3DKwm4lxynrljv1ds3ilDVr3XrGKes02tVWNeOUlRu1Sq1+4ZyyUTQ5kVKG8UXf
# DATA twbmy3KUVdhNttPg5TEMadvzJDATssac5Wa61eCHXkB/ygE7HXNoLslRCUFFeD2nmkqVcayVzXR35u3lKvsC2Y03Y9uI52kFwkun
# DATA q5CL34ohPHebdoE5ZJdDdjlkl0N2OWSXQ3Y5ZJdDdjlkl0N2OWSXQ3a9ZMguZXFYHK5OeJjuvhdOejvdfkITG5h9H97AYSxK/Y9g
# DATA 0txS1/h8FC7KV5pmwVClVsPW54c37o1ogvcULsqof0i5cRNB36Rc6U5FLoyPh3UtnSt11opXkUDKAlJLH+YK1eEsaJAhSDl2E/Ih
# DATA bRxQMWewRO/PUbbcseNNjx2748Yv6nHj0+C1rsExZHbfaX/XasqWCFiZeC88qryAr3VdDi8/V2f4LgK4lT9ufc6krZnKcFrEluVI
# DATA zQ6Rq5zOsCCQZxQBeaW6wtnVq9x9kyf4rCundei4+kAodKj05uQgrKk+ByE90UoOcNo52pv2Id+nZecGkBNNulDD70zHXEHD8UBL
# DATA 36sz8fxuHYF7ZFvHZPzytlkdBU0Jo+zpYpG0xVqcE/iJPN6cIpYJllr7nDbo2XFbwInKVoQXd8gmm45bRnjyJTnqaYXh7CpnV60Q
# DATA a7Mrl9N1cboumxpUK3BbF6P38jfD5ADdvygOtMI90ViD5IYa2PzLlxM7B7oWr0CoHSD6Wk4bnif6dPWnQ+gtREqGxbjFvK0ne9sz
# DATA JKAhrwNloB0VhOmm9PccDokSTV0y9GQGMcvblnbQZ1PPIltyxDjCXs7sxyVy9uKHANDHFmwZYYsrDfZbJ8ZXP5/1q/pCBuFqlBbF
# DATA 2Y4xtuvYUV4RYfaUMKUJ7upMxwYZdUJc1aMmqvp7Dhe2Mp7+iljOEJTU+hJaq3K6iBo5V3WLkoRKdfdV2Wuq4qnWGG0t3+yS9C7x
# DATA vqSAxl/FbL0lQZyNAmUxm6z2bQsfKX16hXgJ0eyNPuAbcD3ZDZgbNGulRE9jUXHh4Q49jnZBfTqlXgha5el0by9iDzSAEbwyoTqI
# DATA ZAyMBaBKrCqNUZgDHQJQ0dc0LmGgsW9ctTsIqJApP2V/PBUN9GCgEBzuGUYsFKhgnKYyknfiLkunTER/iJWdPbWVNzLxETl6SBNx
# DATA NBaoE2WSRCyrDE8jIuOFI6pzGODWZTu9IMZubgRz5q4zd5eau3OmjbN4ncW73IS9JgqH91l9D5rFXQwy8ZBlzBbznTRfNpMCHEeD
# DATA mBEdhWWqe28KU3BuuGFhs71p3AHOMBsYKTRqr50pAIQ8vM2awHlowpzAobmPxnXDNNW+Jx7qf8qcAIxn44SGjnCix1y2wwfUwKcw
# DATA oZQdEO6NI42vnB8ylf4hhdShodokB66quYGTpQEhLsOeo4g14bxwggpNEb5jU9s1GTJ6ytuj8I4YUAPK9SUzApF4S/Z5f5NicGp+
# DATA 7kgzvLCRU0AhT6NxO8Z+xxwEVTKcC4ZF+yyhQuUl2/HeAmeLu1H2pjG0qwebi+9igAmIlXDXvRtNuJ/lZMC0CScz/jYcXDOR9fhw
# DATA A9gnq9J4T8tRmv5eJ/IDzNo0e0f1/VCZLIjmngYT4RGsP1JB99MC0zFSQ+3URpeYSe8jMPSUhzDB1EZLHlnGPCS1YGlHnbgdSgkq
# DATA fCaycq6mW5iz6CmNef3DVal8n48UG/OL8SU6nfd4p6c6JDIdF+BJZoXxgS5+nj4qUk4M+IkyX4dQ4lPinxYjjZOUV6rc8R5F0ROm
# DATA hMAtyzwP5CXfqqqFVqzM8WXYfyrcEKgtwkGsHcVhypPacG+YpHE6R+ZgQ+wkne/HCXVMnJ9ZF8StZmNSNPu09Rh0Lpxoy82tGgPc
# DATA 2+zEvgAy9HuovnofDDXXEFVX9N/1NOUCKNH3c85ytFkqb6HLXgAp+t14wrOyMXVbEIIUKKRi1nDPKQKTFwCLftCXd6KD5NRmjYun
# DATA WZ0LAEXfow5It3j0Uh2jr8tFCm/RuHPO7OQXff5mcXHoqUlqY3H+GRCco++Ovjr+9dF3x/949I13/AUQNfT1G7r87Pi382Scf2HU
# DATA zb8y1CZ/99EfmZLj0U+/Ovr66Jvjf1Ch/Fdwceja98d/iyfoVb+lX/5ML/yjd/x3OdKOBdNxaJzngCzMYDajXSuMLHh+gfQoyDZU
# DATA 4QJ3uds6AJT7QFlUexErBj+Bw1lwwhPNSmTIKA+iYAju9VcTcN6Nwi6/xeFvcnNMbu+XTb+xCuPi0DeStKxb5LrT5XnY7K0YOcyN
# DATA PNUb9w4nvcF54m54ky1Ne3qo8R2eEQC5x1sxcbvD3pxYYufOu8EkN2lhjsn1THussVNETYe5f+mH44Famsomn3Eqrui5PdSin862
# DATA rcwlqLSoF8O0jkwXOLjn8Der699y4yNrR1eFvVkdc0e8cYP2BoO2BttsNla/HL7gyxmnz3OYXmuUXn+QvvgxWqqfSbQZkC+vLVwE
# DATA qcakRwjJ6WxC9P6LbBMD2xO9ZKBhMFaZyEyXBjQMdmGHE8oUdEOkSBVjuZ1Mx8KmyMZXnXA5yk4vQV5x8Otxa9QUPzcGh8a5rkdv
# DATA M26ndGNn2o/0lkhewoJX0UtHUTuO0oKJf8YuVo7Wfiyu14g627AbTQ5zrkCVDsbpMiaaUcBtSVQ+QQ5Q4wA1DlBz/oCakweOteYc
# DATA 69ivl2N/n8b8Pqv17WA0DkbjYDQORuNgNA5G42A0DkbjYDQORuNgNA5G42A0DkbjYDQORuNgNA5G42A0DkbjYDQORuNgNA5G42A0
# DATA DkbjYDQORnN9YDSValTpnBZG43eD5wpGY5abNyXRVMoNr1It9Rg/U656frXydiUo57Oj3W2Ugnn+SZUSUKnWf+aXK7P8k2rQrjYW
# DATA 8U+4lPLBVJpNr1wt/0e/WfbK5RL9qXtN/1M/aHgNz6+XPT/w6V0Vr9ysfFr2a0W/QmUIYk616NfoliJ9o5uqdJNPD1T/Y7lJj5a9
# DATA CoVQaXzqw4tc9ap0T6WWS1c1ajRrpXlAjESoSCZ80fcbA79K+YIX1UrA88yktd3sNMP2orQq9AyVYkzmh2LXVEtBxq6pNktWBa7K
# DATA l8MFtbnTjmrt7inYMVyRDTuG24TFjqmW62FQOZEd0+p2urUcO4bi02i3LHZMpdbkgIQdQ51EM4wsdkwQtCrVC2fH9KkVnAiPgdPo
# DATA 8+xWQ3mxOC4qdfOOPXbulenfxg9tc7vO5kMW5MlIGps3w5vtZG/xolgY19XOgvVTsrA8LFV6NfmTC81TFo0ByvAoanr/HLlGingm
# DATA xRQmLCMvkD/GNSrJbsC4sv05vrXGo4KoU4b59Ef9qy1Mtl55QFxKq1mjLPNZl59jL8yIpQE5qI2D2jiojYPaOKiNg9o4qI2D2jio
# DATA jYPaOKiNg9q8ZFAbbRBqaZ8b26+tGs0YfqN7fT51oR4roA9c2LV6KmVWpdq9G+vea5dN4u07aOcf3rifqXnhsIol5zKkHFaaLpi+
# DATA 5pk15uSDOzfszg1bJ1/c6WF3evik08NLtSYv5FTx66i5UJrLAjcni69Uf+Ic9NKhNYc3H0TREz7hKG32lFpz2dhyfmpzUdRXqtwt
# DATA WSWhDNHqg8rRfQGyc/q8sQK3jahUO2Noz3k0R4r6hxegOffOEIeaJ9LDpkopG/ZyNxOovgDxucfs+lJpJBNE9eZUJ2jsKEL9unMB
# DATA unMP5SgxfIBkyqkkG7jAhZQra8+9j7PWoRGgQ8uTEQ4mC5mX2As1HUfnrD6nPDBGOj7TZMwpA2SHW3VCzKlZyjB0AZNcD2JJ1Gei
# DATA 8CIBDwnVmcP63BvtZOqanfGhzugM1RD2D8AtHEQsIY9bsFBFhka/v+O9G3dNcygA99Cfb4tKRXWIqIy9Hv04jrBg1T+UJ7l7OQhT
# DATA iY4mCim1Wq6DovKOxgZvrmhX06QCS+z7KgBqHRRNqS89+AbH6kQ8dDLp0S4NKcskA3Su6OP+1E0OcfKdtxnQeMJSADRSz0r8zIxU
# DATA DyMcB1SnuGXSKnfIuHOybPxzfvLYISed/Z7Z785if+Es9k2RkleoA8SL+WYhejVH8s2Y5c8VHAWi50OP9/KugEhesnzQtZfTuAg+
# DATA ZCZydN5wSFsO6rRkSGuTgp42PcSxKlMdZOLHwilKeKo8U5DY1SClqHY3gtj4+lgeBg0AW+g0tPGe158O4mEypSmisYmGVMkTiNiM
# DATA on4f0u4YQ3tKcZ3sr+GO95OWyO2TYYJN19BS6pFJqjAHzLPRb7ej8RYMNL6LE6Nj8T7sIgqCYkeVl2qNZXaxycfnRyLehnCYQks9
# DATA TFlCXVqI1ngeQMJ6vOr97Ib2cu9+S1pQSuZlykvRO957STrR9p+ICzH7R8f6DjJI2hfYS1C+of4atgGE7akboarOsiGzMXnRRWKs
# DATA nsHZas5Ws0cG52x9eZ2ty5mTVynh+B4vVur6rATY+Oi1BaWEtB7DEfah3SbtJ3PeFNiNwIBJdqJpx+GO9yATA8QpHFFpM2gfLkN2
# DATA GoSWfiD7NNl30I3bXkrT/bbxrLR4K1mmGSiai2tqQHKKxfGRNX5Z60NMhuF4rHlCfLgE74HXZ4GRqM44ztMu1To3Kil/Un4y5cnS
# DATA P2ZARHOFcxzYkYjDkaeV+ynp960ULCRAmsVzriby+VXZEqBebt1hOkr7qVcT7jAz9x1WnzFi9vt6aTSGPzRR1tzs7WQ3cKtKDpbf
# DATA s8dmDyOz+NPyO1tsp7FG9lisFH3nLUlVlg8yHmtvoaxA234+DA0rXIUrbUbL8xmOO8YJzwv+4o5XOWjlwAxIincGm9YvS+lchcZT
# DATA zol7JgGzMZa8HLHBdh8ijvEYQqao95nZCnutqDQ5CyIxWsTMTGuQ0jA2SDoR+/EnsGdh+GkLTlBKtjMRDkgj1Rmx0JA2sifeL2jA
# DATA 3bH9q2v6Uj2zTY4tjXxSTNZoCTMAXrHczY2InrGcrrO27EbFk1W+DUvo0fIS0tVYCunRiH2w+RKiZswdiXjcgX2BVmaP7B9xg4ae
# DATA 1HVl9VvsQLMGgudlFUSkVhOoj2LKgdLFDkZlpZy9bOwUXP+CebBuwTwIx30WlQ37A10wj5Iuw1iHNKqxZuoBJnk0gu7l52Y73r39
# DATA JMbMmPLeuPULtuubS2VE/QsmZx01S8T08MzlYUf80soj63s3LI+/Xl4euheX8vhrMljmOrJpuz3ts5osFgHVSULVOPRkVbH0qJfi
# DATA lQScx6YhY8d7m1rXYYGKkMyQJO6LyvGAe7FkMBD5ZzIuBsISo59i5KBZLz57QWUpuv7F9HDdYno4bbVm+7PXWcRa9WbR8JPkMOvB
# DATA tBjXjvdBTNPdzpQ6+j1ZijLyyXpVKLPwwNSmvGqHU6Hjnbks7Ghf/07szXU7sdfjcYd3DAzhAKLGMbQaT08Ur3vTQdwpYqGQJcZV
# DATA efCok7JhD2mhCSzzD0LNpc7W+W3eHkrY9HYUEhlPatsEtJDhHjpzOc0n6FSllbf/ZBujbf+ZK5L3d99P9IZDrcEtJr9Y3Lz0z1DL
# DATA kGYsyA5dymrh9GKYaM+1xytjoaW9JMqh0P6Po389/vLo6+PfgFUGjBl9/tXRN0e/P/qO/v6a8Wh/9Bh29uzoT8e/mQej/TNj1L46
# DATA +hM9+zuP/uIAj54VKMSjP9A3Rp/R/74/+sa8xCap0U1/PvoGnxRH7fegouH98t7vj/7t+B8dFe05gHKbbQ685TWZHGjsqiFzQ7xY
# DATA yKsFnhnxNqsIJp5mAQAaCncCy8hQByBwBnSgI9ANFNGV6vF4wnvG8FxXlrCMUwCejpXkNCjLoymIne/wabavj7uIy6anzRbIxSHU
# DATA aLQI+8lehvjiHYb88lkO961unHXTb8YTC99xfgw1mNLq3AZqaCIjOGeDw6edXFrnzk97TzDgXouMC+zoonl/j8YdM70saCMrTXAY
# DATA ChkJQxbJRHen9rRifqNI40+hkhJlnRPrfBXIppLlyHHEnkUmzOpjAgMqIsFrYLCazLHVVtfL5UbMTCu7KsDa6ug7wJob/895/NcQ
# DATA tlMM+y/F8t7lDPnnPuKvNeBvMN5f/HAvFTGfdDPKX6/mcxHctnzCeZDkDDHQMZPq1iFCKsgZxvFUXiVxnQjQKR2EWPgyS2+e9Eut
# DATA KIVLKxpjaZITTQN1dmxBRa8Tdw3bjZJ96CmSyZrMtrEy13hbDY6skEHBfomo/QRjk0KTcR0T7hWfGuadQEKbi1PeQ5VOhMbFS7NR
# DATA OhFTAfmSWQ53FMUM9KzJlEIYhMNpF5/HtpGgPK/wE7BNMz4sJkOHbHPINodsu0Bk2xqjy1oTnXVM4ku0609j1p/VqnfgNgduc+A2
# DATA B25z4DYHbnPgNgduc+A2B25z4DYHbnPgNgduc+A2B25z4DYHbnPgNgduc+A2B25z4DYHbnPgNgduc+A2B267NuA2P6i0K6XTgtuC
# DATA bi3qPkfgtvya86b0NrJVvUq18WktKFZqXqNS9CvlPv1TLnuNwPNL9EvF88v0qVYsV/q1phfUvGbJK9c/rVTpqlcJvGr5bd9vflps
# DATA FCt1r+wXg5ksjZrdcqc1Az3z69VapboIetacL7lyyauWgl5QL+9Xam/T1/wLTFh5CluZUlCuBV7dL/qNQbFa96oNr14q+nX6UvWq
# DATA Na/WoC9rR8yvzMUs8AGJq39arFChFpEXtfcoAMS2X6ELOVoc7+TMvyzq1mtLMHeqArfjMZ+weyqVvpyh3/w6g+RY1aCWbwEmWAoA
# DATA ho0nT5eQtZ483Gjkq323y991/8tyqCz+WmlQvaEwNsTGcTPS2DhpkRY2Lgoa1SDIY+Popmq5lsPGzYDkBBvX7DQzbFy1XQuCeoaN
# DATA 67TbrW6GjWt2Ks1SdOHYOLS/k7FxFW0UiEmgn1nCj0MyZ/yLwQ+9Kv2p0J9a8EM7iBle3DsDmkpMCtgKjPh677NiB321Y25Pk4JS
# DATA 6c6sM0/cPYXG/kGBV8mWrIipaABeNfps3aWCnaqVF15lnA/G0/spcgaJmS9hV7V28WkvZ55ppzKpTH/8QJv87CuKJ2RhtXMgO+3D
# DATA pn65PIefKy3ny5ncL9g5sMIUOSGBbCU4jpzjyDmOnOPIOY6c48g5jpzjyDmOnOPIOY6c48i9ZBw5ZXHkO4B4SOHvwt778Ia0OUr4
# DATA TfkORRjOBjYxP7zxOBxDhZYf8eRmNK+bfIGqxZvYTLflb9+k3GgPdj6k/4b3rFPib/w0fwyPH34vnPR2eIa+xeH8yN8JEEJ2vG/B
# DATA ofFM+RZSXKbb16i57NiKO0TtDlGvc4jaPtrkzlK7s9Qr9JKv9oy1HA0u6LO+C05aPzTnAqWOFPLKauZQrxxYVYIsfJYYdvSB0mGW
# DATA k7wRq+xnhydH4SEm03J4ElorQ+vk5NoayG+K6nFLGFEdEKjw6tB06OgInO7xOrrH7TCdhko2DZ+W34kulbIWt34gH5ffSx1sJ0k4
# DATA o38iH58HBeQsLzYUQby/XARR56qIIJJRNj7sQIcoHO6HaaaAiJOT1LygIN5O2G0yHY1w7hkbDXAYzRuLLGQKPIccZmcvGDW1aMej
# DATA Vh3j6PCMjg6Ph53xYcGLwvSQG8rZdQ9n0nBpEpVW/Ts/xVBTk5VONWyH8RRmZFY27Wnao5obsUguzqDLEepQ5KrZzMmMCFiVsEsE
# DATA w4CC6oF7hy4iU6ZWeg58PHyK+gF/aUszT86kTp0l4DkomA/WLpiHVNWLcKscQgPcUg7lg80FKpFRxK2Hm41uIAySQcFRf4SGo3VD
# DATA cY4QilVQDI9GbBsiwy01DREcwNqWjG9xv5dMWXr07PquuaRcWimdunN7d93O7b0YO2eg4TEdW8rINEGhOR92BU6SkW463Xg8gDjp
# DATA dOSpgknGLMHGv4p6yQElapy0pLsbR/jKumHTYY+MKqgb2DIeZymSXMwvrUSsQXLDInm8vEjMcCtl8ngcxn3RSwnJrDGFQt8nME5g
# DATA vyWSwx2a9sDIQ9U0NMxxqJqD0qwGTFgrzWRKEpnYm4iw9A9F7e3MBZOP/vVvK4/WbSsfyJyUJqjxiKqwKRjUbljONHWXLUIwrHkY
# DATA 5+koVD1GKY/3mOaDR4uNuQqZlYpmuBIJn7CoNUoXntMzF8VMjF9ereMXQU5EP+68W867tY53y65izrvlvFtre7GWOsEuxrvFwlsG
# DATA gBd6e0kionjat3Vt9WtX+b5wpMGzPWBzTi2hm2LDiNqHrK/lvE1qeYbRTEPsv+eJqloo3WoPtpXbSzdMmZSiFCVU87zpyrIrxvVT
# DATA 5t21Y/Tc6MUGMRtIZd5WPQh5y6veyBuNeOv1jr/cQcYrSKjliSrXkVEty/vJ1I0mZvrBOdeUrwi9sHs6tz3faw+W+7H8nYAdCBRY
# DATA HI3p7p0gd/+cL0tZWMZRKJtuKIg3tHzhTC9rmUkoP4oCHy7SqZLdV7bpkl2SJh6LeTai8XAiG9JvSRBnNIDESMFgZLU3W83y8Vjc
# DATA r0KMRT8wpxLdZ73GofbSFmTGwDYce0XCvTCWXVfYEi8YKZo97HgGcpfV0x2PC63Ag58FZGHxyixI6FWm2jrG62BNjeKhYKwQJlnE
# DATA RoIQC4qsoIZDY5B0bB1K8xRhvhAKlPYqYjrdA7+Wdwpka5hq2jrUEpSsV5nJTk7ZQj30zHYBvSduxDaMxssiq194wzMbapzp6UzP
# DATA dUxPZ2u+uLbmUuvwGqpV84kOc7pg3gzrW2boWzA7OVagkI8jWSZMtRWaPcSyS9z5Xj916+sv+cp/yzmdu69SDzrbsPSxQIRrjnA1
# DATA 5ISfdWZRLoR9/jYrwj17XE+aaTvBZEHedThsi/lt9K/u/mTutB/v4KNCnBM3t57iL5yWNYTFs2Mr2h6bgYMfhIc8fYGeszHM7vOS
# DATA nUyOhmZREP7EPQppdCjLizJ3Ao1wFO7z3GXHe8jLWRNtQal7lH2GWgmXsTjj2OCZXesKsR5OVpqmdaxVCWYr0xtPR32EmsZPsXVd
# DATA liGlel863OPSjacMU0YVaj/q702pu7BhZf9y/OXxrxlLBoLYM/78J6DLGBv2OxDF8Mvxl/OUsv/V/Piro2+PngFF9m984XfHXx79
# DATA CZcK3tEfjr5iFNmv8R038OuO/57+AET2Nb0OILNn9PNXjDL7lgL4Dr8df0HBfAtY2fEXHoXxFV34e1wEGs2xy54L6xBp46kX/CEs
# DATA V65r720QScPxE6zyhcOoALcHzUrHPHcchTL9wSBDM1QcleY1JOhleNMhB8ba5NO4z2xUatEh7+akiWU4EUhqhK361JmtpJYJTDqS
# DATA gdJBy2xb0eowLhtdNlMqF0cu68RyDjM1d/5YXeGKOkcvw7hn7qRKJzVxfM7wMp7nxylvQEBz4J1hOqqOYLZeqZ07xUx3Nt2Ynwv7
# DATA 4lRK272oM5VtIn1hx0Pyg0HO3It5rPbq+UFxEA9ha4d9qtzYR3JHe3oZnSFW2DiigAWkEA/RBYsZqCwjaZN9g29et2ouN3HyTe2q
# DATA 8GUrI+/oZc4CODcLQHPLNh/4XwoH0WUO+uc95q815G844l/4gC/1MZd4m152LZrPRXDLcin2Ipmjp+KRYgq3l3Tz+/Y4GyY9iuUe
# DATA r5ug0cXYp2ksI0YcDcIRJ1xeiz5Kzg1Q7QR1CUstGpkk+zV5xJV67xlxtnRNbBnnnKoUHmXHFK+TAR9AEHGXHWjDgIogRSy9Dg78
# DATA 4OVPhsmBnI7oqM2lwEaNIi7qXjIdg/3FDKq4FfeRVbDuGLRC4xHjpmAsiAYC47nMGQIFchomi+FTjmPmOGaOY3aBHLM1R5q1pjxr
# DATA 2MeXZ+KfxsI/o4HvQGYOZOZAZg5k5kBmDmTmQGYOZOZAZg5k5kBmDmTmQGYOZOZAZg5k5kBmDmTmQGYOZOZAZg5k5kBmDmTmQGYO
# DATA ZOZAZg5kdm1AZuVGNaiXTwsy63bDbuk5ApnlVpw35ZjVKE9K1V6t1tivNKtv12YRZOWo1u7O52TJp6ys9oJGnT9XABlTn6uUsfy5
# DATA 0fB8yuFKtTTwG6Ui/as++/rzDNSLcr7TLS+CepUbc1EoBxSFUvlTv17yfB8INq/slyY+3MaNk/Bh9SCstxe+KajN4dD8egAumVcp
# DATA F5tVz69VAUHzA8o4v8Lkt2rzhNe1K7XWYlqZBVErYjoQQqBfarTXXAAyo7hkIDOKlAGZCY4tawHVSrdeXjt/awteVS7Vs1dVfP8C
# DATA X1URIpu8qlyrX+CrgrKdqkbpAl9VYxSdTlXlnDNwI6gcd2kaKie9owWVq5ZrlUYnD5WbRcgthMpFflTvBBlULujUokbFQOXatXbU
# DATA tqByFXpvo3bhUDnZXViUZQY9zFV4BuHp1SljuzTE/LOfmYXCvRVRZx6HhXn6W3UR/Q3+z/r+QaEm/k8V8iBcD/K2U1/l1tTTsyzQ
# DATA 2QUS27zX5TPn2VQlkwuHxS2WuL7+qtWgDqyTd3ptZod57K7FUtVyMJyVVSvsubk456dFF2gdOsacY8w5xpxjzDnGnGPMOcacY8w5
# DATA xpxjzDnGnGPMvWSMOdSFeEIz/HEILXaqYHcMdm737mdmTjJKd7meSC/F55dx9SOr5UvD371rmn3c3foLflQ13O3PFJdOKxdBDFXO
# DATA fDHiaMRdtRiXdz6XV3emsva8awf0I8Hd4VKGwGMunSzp2PcW/e0f+cFNP0B0dGh3JYDWlOaLKFQTM5abZQXaYRR1UvDu9DOA5IkM
# DATA QWq0l7rRgXQgIzmVJ2JfdIlPMOaSg4zGKcZdbdaP8WLJKll82uIJ3faOLD5sbYWF/UJMhRDeVIb2/vaPtmJqGqXXaqXb/nahhE1f
# DATA 3Oqx/rQ72L27Nbi761erpdc+vPE+VUk+YsmhIoOU4cP51O0nNGcd3KqVtn9Yrm7TDKzDelZb5cKHN0q4mx/Tzwx+SDfO33QnqzmS
# DATA 5agBWynHWlUdOI92OX5bSD2jBv/9i39CxqZ3cOXm7qLC3IpfzRfia35wu6Rzk0O98/n2zidJPKRnGVwokVYfby54ZTcexmlPiaL6
# DATA gS5MnJYVh4sAEH86hMqE4ADwPEMPt2YqTFHXim27WlDj4XpksmWbInmHC5xKoqhnFfT8a6tMRm55aDxZOJ9hHCRjSB061soZWtxC
# DATA h6zZirrSmXkXBa7PQ+9MnqKfseIoYT/SYeqHaMBFWAbTqA+iOaUIpxSxWinCOqbo9CKcXsTGehFLdUovREfiwXSSNQDetaU1PWVk
# DATA N6IS11HG6DJ07MVYERn3sVgxM8r1uJTp1uv7TedlLhih91LztlowV8L1S/To1YDLivQTnCxnHpIR9t5SI+9JSvomGBOl7EqmpF8t
# DATA LZLSr9hS+vVyydbS94PlUvqWQYPoc8RpYkKzKq5WeTn93M1WvtlBzKnlc8zuVkra/liuq1/leFaDk++scZi1BWHOae/rA4yUbj6I
# DATA eFcZxcIMQsuhW+UXlTMZEwqTBk5Tvty042M2E3Ll9F42nvFQKBOQu9blmQI5n9c+xLjJLd5+a3b1Yl4qBx89GmjH1E3k3pz/KcN7
# DATA ZuWylI4gPZnCBDy/SIR34d8TqRtlrGhL3lbOMBozHZrQWXZ/rpNnMwjCH7lblAAvVWHWnoHkDOtpMNyAxRw0g2CZBk1edMamgs3z
# DATA vxZzwiQDc/MHjIR6hYJ9W3oIsiFgJ/INnn9xi7yF4eYlbl5ywrwkZ3+6qYmbmpw847hSiTuM8ajgOhLInH6mcvemmYgI8IA1n0xb
# DATA o9ILUxa5guAUa44ZEaqCKKcNQnFcGiE0LdYwO7mYQS9gm42N/RYerW2ACV/zAxGei4QwC1cp2jclhip0aqY0zOii7Ek/nSKae/zb
# DATA ND2kMXfITC9KoHQWBQUhkumRHmgZSM/dRfpEBzrqJZNkbxyOeKgeRTCklbxvPGbpMUliftibhIxVfi8Zi7KuGutm4aaCSLYsP0mt
# DATA mCMWDo07MvRtBwqDjG2CqmMT3z1Wpw6AIoc+3D3hpwlWohfaeFF4yEEYYKk1+PZWxT7usFW3MvKzxqOkwCAFBCKcGoIwVPwnBvTc
# DATA ZkE4hb/QmsSZsp6wbPPae6pYWuiyhU9g9dqh1N8VabqHHfbDBOTW2WSJmZDnxs6pKpqKTGbhA7j31ZuRr2S29UDwVcgGyQL+AcBe
# DATA RB5ryW2WbYNRU0AlGkpSwLyD9zaZpio/VMAx5cO9/STusCQ1q7QBoCBZSgNUwsTYAaTWRnzSjXenLJ7Sc6z/RmgiygEukzIdZyyo
# DATA 54Srk67MwqBDNxgkHWncKDy+bMrK04fnkm4XPnVddlrDWsqw4I2mLbJQrOdYf44bYdiBBeSNuQ5LZaWxi+HF/EoPJHYadMjSTqlN
# DATA rkriI6DBFdxrgkHESiIIZfJC6hliaHtRd0dpHdHz3Wm/f6h4Kyqm7MZJuaJKugc5UiErC0qfcNBLlDoidZDYCUpFPO6hHUqBoY+f
# DATA RdSKYfri2dOOFuZs6bXVoJ3p/EKbzpuywq5YHdre878aFvYYI4GGXbJRJfV9NS3s+qhJPxeSqicRJLJ9/5rldZ5QsbxC9nkzxWYV
# DATA xxcixZT7jdW8Uai8C42MIKkRqZg1Sd92h0Yj3YndfZ+1S4QrRlMV1ieWSRO9j37HPW/GmeWM3gOS2UPY5UIjo3qT3SszE9i0sjs9
# DATA gYUXQ4rsUN10K+kva55iL8PORfXlqUW4yMG4EhMCV6whOc/pj8MCYxni0Rg1Oo1MMxMF59BMV2WbDRn2A9xFdm7O20o2N0SLbS10
# DATA trR5Cik5NWVRcm3gzq2zzdl6L5qVl2HNDqKWEr+2qWb/7eibo38tHv/t0fdMGXt29N3R75guRp+O//PxF0df2YSx4y9xZR5w9n/i
# DATA 8tHX9PA3jCj7xqMvX9HFZ3T5O5DJjr72+J4/MOPsH+S+498qkNlXIKnRC76kf3+rQGYcn68Qp+O/AwONeWe/O/qefqD7/+jYZs+L
# DATA LSuNHA1Pi6/zkpUhb2IdiOZwoi7Ok7eEgpug1SOO1Mp/CpVFZsiL9yjZZy9POM68ShYJEc1jJcrs7dloOJyZbdNmHcVl08wWFMzF
# DATA Ec3Ep5LOvVxdn71ddhCYux9GKY1AbRmwuZDOGW0m7iXR84drRRb+mFrgwGZrFd65c83ueZbeeTYzMDWAF40hpDPtM4WjdYi/cZpC
# DATA uedAPZEIip1z/8FP6X7RNC9oToXe72IgJmz/7ANe7NHF/hzPbM2audzGmW92V0U3WzMpjnPmrIHTWgMaa3Y6I+ClcGpdogFwEeP/
# DATA WsP/ZqP/JQ7+Uj/ncsJCnV1JC7oIstlcIpluRlmVzkcLjDNZVvaoeqKm3hbQU8F7+/HjB48K6mCpWhnmkuE9o2OyH3hlh5OBERpO
# DATA iYymNFZlqT0POk/1mLsu3sxUBY/yGspgeQMAKYvbwJxlRkAecDYaRx34RvJGgW0MFLiZorPwYGAM28o8YKsAHCoxDwU5xfFP6TUZ
# DATA 3YydKulhykcp1T0txzdzfDPHN7tQvtl6Y81aE5+NDOTLtfhPY/Cfm73vsGcOe+awZw575rBnDnvmsGcOe+awZw575rBnDnvmsGcO
# DATA e+awZw575rBnDnvmsGcOe+awZw575rBnDnvmsGcOe+awZw57dn2wZ81qs1Y7Lfas0q13W88R9mxu/Xkt9Blnrso8poQJbatazh0W
# DATA 82vlfK5XhOUk2d7IZVynEQVRdwbfVGkEgaC6ZvFNVcliKx7ybomHsK+yeFRmD62Vs2hUZ7F1i3hhNYsX5jcbhkGVI6T9VbXT8OuV
# DATA +ZrTqFLVafSkzlnJC2utZjtcyE9blbyykNIuKHlli+a1dvLooXNLXkUYXxeUvIp6eqPk0UNnSl6lXL4WjaRSaVxcI6nU/DM0kkqj
# DATA dOZGYifv3BtJLnkbNxIk76yNxE7euTeSXPI2biRI3lkbSeA3rkUjCSrVi2skFIszNJKgXjtzI7GTd+6NJJe8jRsJknfWRmIn79wb
# DATA SS55GzcSJO90jcQGtpYaXjUI9qu1XqVZ3S9Wa4Oi36x51dp+5SSA6vJGcBoaJlu6hobJRrNFw6y0auVGcBoaZikKu75Fw6zUokbV
# DATA 0DBb7Xan07ZomH4gP18sDVNt5pXZneXsUctuho/JE3Yy0W2nWpPX2Bdsm8iFivnr/D2zWxXml8wavGS208BWGVk0y4WqFsxXhlzj
# DATA 1bP8Y3oWuHizYXY3zSb3xuEgt0Z3UnLVMwuW5+dv0Cv1c3k+f3fmRVy2Q1Je5EsRiStgLhAsNcyjPlW1yy8XNJtNeGA2g3eyx2hB
# DATA qthtOOd7nt8utJT76WidjtbpaJ2O1ulonY7W6WidjtbpaJ2O1ulonY7W6Wid50DrnEdz7sUtBVDE6hxMTwXH1AwqunLLL1UbQb12
# DATA JzdnUY/x4WE8phGHZJhPR7hy08eT5eodxcZ8Qx1jh37AcNLrHxrOFSMSKSZUr97E/v6tMmMR34pfF6TiuzhnLqeUR/1p6kGw2VMv
# DATA 4mdVlJY9f88rBz80b8uEdmReSnmwHzGqc4vi8COs8W8vCslmGVrnTJ0gjBOEyQnCzB86duowTh3m9OowS5WUL1I1RnfWkIOQ9oLi
# DATA YiUHbLThnTeWhMz10TG7DKChDJUM+pCBjFU4+OoJIEH9ZK6bT3PINrgRFoIEfYsjyDeV9J0GJ7icJmiGc7AE1WeEzYIlIwyKOgne
# DATA 1t/Er58ERLSCM0mxr5nUBCenpbxBMsTaQA8Ar6iYBFvvnRxf/ZyJrLlgxXS9TF8zptoO4nYKoURIjmR2C3Vdozg6qbpkgWTgyeyS
# DATA iXr9pJjXVsR6KeTPdAF6ysTjoSrk5x76t4j0ZyzEyPR+6JmojgnLg5tHx8jrwDbgIg0HPAfg5RkWhFFzzTZNqlgtmqEm2BtJ05uC
# DATA d9CjykfG4XgvskJTudvtUl/bmo7h28BzNLkaR1Boiida4Ef5q2XmkbIsNysxUZU6FAOZdTDterbj3U8G7Bajrq+gxHqGHaP/lIku
# DATA qclcR54Ix0oXKbNlMsjsgOI1HbNvVYkPrUENfNGUYhzzxE0ElkwEnM3/Utj8m5JOrotSpL1TYjXy5K2YR0xRS+T1aIjEDVm1h9rW
# DATA IFrJPrk6ecnnS13tJHXpmT0eFwE+mRfQPG/4ySId0oUAlFzZ6S0xUpEXAf7ehD2vTYSFd7Cq58o7XhfT2hgaG8p9K/If4ypjFhwE
# DATA SEQ0PsOJlLkyN9fBYT7Kpt0ar/j24/feLXj3Hz0qqHFY2gsPC0rLHRBLmReJ0OIIKqGhVlJlpUYqBSP7GafZvEGD7biBxxMM2yuI
# DATA io+kM5ANb6thkfesSKhKrFN0D0qgQyWPyrHjBFHCOhFoftGwDUXQYUTxU3qsBaq9VF17eplN5Fnzqqwr0Zz5DuSEqGvBWbGmdbQV
# DATA TJENbnXAMBJ/hsBIYfaL9j0b0ONDJYmpYrnjPdCcGsScV8d0RxZ63TDuT8eraJYPJRgsXC3jWb5EFrjdXzsb3NngC21wVUmcJ955
# DATA 4nPW3VLj/frot3Odxkid4ZxDTzyFxgMvvpo4xca9hAfJvPi4dqHP0s+mI+AEd7yfYY/4oUG00B2daRsiMgOMxUba2PjbmWjM9s7a
# DATA Qu6ZboE0T3y9+6o2/B7hmDc3bOhXpAqALTMO1Re8estYiRPpvSdjfBRhbryqLc56sjfGCY3B1LB7C2/4qYzpXVCbl9zyAUw2pFK0
# DATA uFlsGrfewjtv6ffLYDQbDWWoKgPOWDz8ps7dH6vNiVyDCx6GlS71/QmVGWM/qapNOnynGiMKngzGBS21Dc4dMMVpT8LtqGgticd7
# DATA 4ZDqVMe2BU1k7mUS+DO/SxRs083YX1Si4wji3bx4oC2vkyPys3g8mUJRnaXErTioAmYzj2srS8pznzJO+iYyPxmxooq5gSp5NGGV
# DATA 9BEPnpRB/b6u6qkVn1uqoG6pSreES78a+/1I23lZ3ovJF3YGNOjrWU7G9tFK4orUnvaSab/D7VLM2SEsP2w8x9RK1NWlgHc8ti/J
# DATA Au4nhwMOguxz8KxDiMNbMvRg0X+StHjgVBLz0yGzEFVIq4Dgw+RA6ZVr0zmc9HT0PxiznD3Ve4/FTcTZzest2m/MTmeyximYUHub
# DATA 0UtRZ8f34AdmpGY2LpBQgCzq23liBFL9EA52Gs6job63o1iP2drgqsS8J65olZ5QxPPhVzfufeVZR8T0ekbGVehF/ZHqz2TB0+qL
# DATA WAafBsokB1UYReETlLD0mKh7WLPsRAO8wJ5hKbAChSLzQcbCoxXYUzNlx9jgc7P+ifoZD9ZkiL9Ytv3nn3/0+YfDG6/84EX/j7I+
# DATA 6n+MDiMeTgFVHR2e+zuwdlmrVn+g1o1n/vVLQVD+QSn77wcl36+Xaj/wSpeRAVO0OXr9D17O//7yL//y4VQIEW3qQOIOjzOoFDdS
# DATA 3otcZOxHVkG8++++Q70GL3NS+076HV7Cpwd2KKxXRCqFbNs9Pmyjv39C9qH+nKSv8OiFTr8ftzx1+QF91beMzYPptKX8M/oKjmRh
# DATA ONDfp2S6vPLKBw/vPXjwxkNsoL5x48YrfMbmFbXBsiv7qtnZtEWTyU50u5ve2ObdjDgZcgMMvlvUK94C1fdWux/TDObGnVdkq3U3
# DATA 3UE+wM336HDY3sJDBe8GzdcbN6wdqDfYKVRE6MUst25sb2v/0k70NJ5s+dt3Xpnd95mPGp8j+1g9RG+g3vFgyG/OAorayK2C93MV
# DATA mcXv/qjwiud5n03kFMltn7c7FAbh09enXex99GuVRrXwhKzMR/HeMOzfvvHonbf+5p13371RSCedOLn98xt0nYaHG4Ubo3iEf9T3
# DATA jz7fVtmjNqZG4zENPb/8pd6omnKA9gVeLJeNr8uzRPYQ7+ZOa+nnOxgLJok6VqHyX0eDH3yNC+qQX4KDUXj9X8jhoZ04fRR2o3fI
# DATA LtrDIQXcvoP8uo+V7G3cOXPNe9UrLbp8l0/bLEyDvqLiegBDZkvFd/aNdH92ams2KO/zV1CJX3mFptBwU37MdKOteJiOaBT+WAqd
# DATA J//bt1HEyAJeQccl2AD8YYetiRRTqK0bxRvb+KEfDbfkQUpI4JdxDU+Oox3sJ+BtxFvjGz+/V/yfw+IvSsXmxzu3bv+H4kc3b+Rf
# DATA iP/GIaZyP0PC3kDxb914Z7iP0z5WT8LP3NjmZ9RAvMstPZeYbZ0IuYUryxbV/MnHOKlLMa16P/KwoVf9szoOHK4XPW2TrZvKRFLF
# DATA APbmuIPeAP3RDu9+2FLvRNX5GPurt7a3c3maUkwn4bCNqsiPFzycHjDZqa5uU7Xz/LVyR011FcY0GqvY6eu7Op4/L30kP+gbsedb
# DATA buJDiTfe6VCx3FCPR8P9eJwMB2pvuH0fTee68R7d+9nn23LljeG+HAmykzpbCcJil2rAR5/Vqp/TzSYW27rSWFljvXwme6xftlXj
# DATA OUsm4TS0HHDhr5isS6cRD+0cyF4xX4x8fwFHbzmSN8jOw9MSDF8Yz154WirNXNq9ofasyLXsfYuT9dNhOh1huKLZhRVNlSj8x6c9
# DATA P6aUSU/BOwa36DUFz9+eTczi1vrxR1az/ehH9CROrZ4UM53hdvWh56yYcZbv0PAYDTvqAKppr9PBFgoZt+zQZIO6Nz7nh7LHOgRl
# DATA Dz+Nki8HtTWa7xtWNBY14b/C2hIcG95Acbx+nLSf4HQN/qHKRw+OD3n6VJD5cpvrI04yoODQKQtMj0z/HRUkdmBR36toebBlMKdl
# DATA ep9aJLoj9DO4pPTMHz5olgzFdDHthdh/Jc3V9H67FNlhxBfFkaVMl53HEWyXcHz4YxYWTMaHLGwXP929QS8ehu0pDpSbkRydN01V
# DATA O/rmLAOp1D5WVgz3quaWbe+Wd8OuaeYR7TNP0J0k6Q4IYVs6nAKu/OTjDx7+5P13/5P3S/l2/+Eb9x7rL2/8T/ffLXilBEgPEyan
# DATA jn7udji07BXUPR1I5Km5ReEgXxvlmhoo0Q53PqGC21JV5iY3zewlEzvhnNGKp7ZrWYk7VGBbP8/dhv9udLiWoLuUp/CpKO5dfDS5
# DATA vpPl+i4Oe8G63MFfVRqQetHTwnzQxaKqEhy67q9u42nzjd9mzGl5OU2zi51xMtq9B4trUbipXqIh+3R3mNB7DoqY+cYAyaQSCpVc
# DATA ESV3g3s0U5DbCwNELKmK4Elt8+pQdKvBd5gpesDHz/iiDOx8sB8V4CyYTMfRx7KFcvfxeKoOXuuPYn3uVkoFWTfl69v5grRajCpU
# DATA bUTBTzXayt++3nClw5zpAZe20PW6SbbEvJh9YhO7lxT7Qln0s/XRqn5slEmmh5NJ2O7Zcf1ovtQW/bdunvsrM12dzMsb2Ovn94ed
# DATA z/xCIJYB29CwO4eTLfVN2cm3N8hba5IpkZrLXpYDyF5ifu1iy0d/pnugaJuMnY/GiiIaD6R8aBhrR/ni8SSbdq2nf/zGz97/6bvv
# DATA nlhy9CTNkhY9mZVXoIvrTQg4bP//7L37chvXmS+6/+ZTtJ2c6QYFNHjTxVBghZJom2OJ4iYpOxmKQYFEk0QEAggakMShMeXYk0n2
# DATA tis5SaVOnZqqmezUPg8gK9ZYvuYVpFc4T3LWd1n31QCo2Jk5NeOZiOju1avX9Vvf9fexBAAnUcLLGIUioNxSwk5XB0eo1d/EJzx1
# DATA VAxi+RpNfi5kgAoz3aJP0vfCWBhF7yALH3xDFANejF/EP/Bqzo2wCDbGbSRamIFyKbenHNEVChjMzT6CNJzRGv4BIFZV0ff4xK/e
# DATA vB6h2JljalAmtabCOo3uwKHdjDB1TwTeS13QUh5E4nxq9gVT4zAi26jcXwMpLN7ogR+3XpEHSoe+j/cP24OTrBXDHImF1mgAO9AQ
# DATA /Fs9ihsNmLFGI6ZG0/T9B1UlDiCK/ST7LtR+s+n/li4viaeO/m9hYXHxv/R/f43/vvdKdZQPqvvtblWwDlH/dHjc6y7Pvfrqqwjc
# DATA QflqwfhChjGwMYDFF8wVvX4mk95KB64tyUZFKG11OoIsTNAKgpni0oq8Ap8m+fu4mYNuUF62AR9sYCgBX16fSBZEdXk8GrY76gpl
# DATA CHWVd4q1kGI8lEKyOTD1ka5+cng8oGR46obYb5byEls/GnRE44mIyi6IeygHChqDdpSIBPkRDTudnvog5RNCjPeqSeuAuxbiT7R/
# DATA ilOkJgaZdrCoDLKfZmwKhLEhATTHeZPfvds/GjRb2TsAfCA/7LdFHVFimOjkAoeyRIhJudYcEaUNdEQW41cRxgemVL5Hh7+huEGB
# DATA B0sYyhsUQsFBNEaHqrgk6yMho49qU9YAgMNPnSQZ+sYQAmOGUpbCqqWkS4/Sdt7IT0/AXyYx+ErsZvz8X54/jZ5/9vzx8z8/f/bi
# DATA 5y8+ev5E/H76/KvoxT+KH58//zJ68cvnT1+8L+59Fr34+fNnz78SRb55/qUoDg9+/vyLFx+++LV4hG9/CZe1COQI4OypBXw8cnMo
# DATA 7jE9AaY+oYuceUCUZxs9k/ND02ld6ksOi3QimWA9aJxbo5N+Lp9lXbBzNpr5QbtN/Am4nMFZW1+SwhrpZFplFI4R3YkF3pP7QD76
# DATA SspNtZgrWAvR+rrVowD/4IiY8BEhWkKz7AkH0/xDkCDrKD0WiZ5Q08GxWAEJC6HQzG4vKdGyKBXLqTCKwceHnREg0XifATdl9yu6
# DATA VA/MC5iITIJW0TybOh9RBgf0FcFcCAnN7okS+RuHLUOit8aTxfqtm6ZYf3N9a+3Gzp2tH9tN9sRsqx/m1+z3gjw4v4tp4gPveu9Q
# DATA Z2HnpbiAcxyUkjd3oy7uQXzIG5xsy6ygUmpx0E4xIhuooJYLFN7JtZpWnu1ZV5W9s4XypcWx8bx07V5ausA39s6WypeWQQ4yP22Q
# DATA hf/9/Aux/f9NbPIPgEB8Knb8V4IEfB09/wQpwfM/C5LwjXj4jSgI1OBxWdwTd94X9x5Hz59BiQ/F72dKjY2kkBSFHYBDSeQgiINK
# DATA eUQ24PiQuxdUZsZQskjn6C654t0YPEbzWrUKtIfHVVUAW73a7Ler4lvxXnicFy4ueMPwfz7/FEifoHKPgfgJgkjdEz0VY4IkU/T/
# DATA GTwDgvgrHIyvYLzE5fOvn38tSOJTpesWYirqgS1taTm29NmL0Q/qrIPG4iW4Xpo2P9CaZzA7z+DD8P0n0MzHszZfk3g6C1785sUH
# DATA QNbV5LGOwNBgo/aFNNjYUFO/N0SMHvzrCeein/SAF4Fl8VFz6Oweq8rdK7U9szo5WqckwJu62tBUvvREfm6I9hLrx92Suz+p7l0o
# DATA JWIzVvXeSxv/UBF350vVazErez31OFUIbnxdAHU6QmWyGN2zOAXBPk3jMXkA60f4yu7SnlxJYtRKU7ru9rdmbW1aPBj5UdFrJ8L3
# DATA YDO/+O3zr8qaAsjdjjv/sSj8GCoSxQRleP4EaADTB1G5HOsvX3wsVtg3sDxh5Yrr3xijSkCGoZ1MfV3cg50s+20OIbzZ7vJCnTwI
# DATA U/YCDsiXYmuJKY+wU58xsyNa/OJjweWYLWZFFBsaANnQpHb0NETmqFvno3Tn2vpqWid3l7sCVJdUgFMoMZaGK7RniSKwGXFh8gzA
# DATA W4rAwloWyxLuo/lDFMO/9bpPoQ/lQy6c+4fSH6kbLz4MzNrXLz4UY4LLGI6lT3FtfUz7Nnx+4el01XomlrEYsKc0kFC1t2RffBxR
# DATA CbipVgJPNzY7NNtCSk2GvftZ157fYgO2IBf30snXgiqYVbosPbX8Q6Dsomerm+sVvRlnWBDcoyRe3dxsbN7Z2qkvLywu3Oturd3e
# DATA WH139Z21xubqxtqtxt2tW3VOY4Pc8cPmg6y2DLgP3djahbF+UzSmsXPn7bUNNFZgJ4gVX9/YWdvaWL3V+Nt3dxrbaze21nawCMu/
# DATA KRZtHGePkmXg3u3673V3tu5u7zQ2t+786Mf1xXvd26tbf3d9daNxa+3N1Rs/btxa33i7sbaxev3W2s06Ys2ioYZmCyRXlwsLzRDq
# DATA 6lmDDPINQ9tKBg0Pb1AZMlchri5dvLh80ZuiPxDt1MSGluaLj2iFiRUs6oKH9L49KfoDsvXkEIzqvFl6wRzhrlpMwCwuTeAGxYqC
# DATA A1E0GZiEL8TC+Vq0+ynQnK9e/IaZQX7yWOpaAowft9cw8SXaQl+zWY2zsW8sV4UnuQjgbOzuWfw5mL7DZm80YR8oeLpJhmzdvF3x
# DATA 1h6C2eF7hSRfurU22NiWGLa1fpYNciHjPMgGg7aQ6eNY60IIRRJVH9Jy2wPP4vYBBRYgfoXymZU0NNrPwIGYtCDIpIA6uO6OGji9
# DATA +iO3Qd+5DVY0xZBSBXAii3diW+LhdqN2TV284pf1Tq7PkMiKc0msHEFzntKS/+3z3yNlhVtAa4EUfwqqCLEVBAMClVZk6Re/tki1
# DATA dRzjJFAb8C6PX+6PA/d4OxuCCT0PDEZOa4lXIm8mWaF/LkfINH6NfM3n0DjgHpxD5WvuEPwR1+wHAGwm7COx4QV/IQ44eElUB6cV
# DATA DNhTPSXhcWe3juK2zTLyfBR8Idryazo3uBFet+gEdieAWXHZiBKsnEVPUOuCxqsNqLuqoKBjnhCvFnVdaRSTMN3YjW+u7qxeX91e
# DATA g9Mo3iul8l3TKJO8nZ2izq4cedpH53vKusozLh8FD1oxV7BMv8SZA9KNxPApMSDAo8FNzUvThArOUpDOzyKr4Zq34nbIn0pcVoIH
# DATA SpEGgQRaAvOPNMXapnBH+V3hjDi7AG9zFXQHAnEyczdskTuJKNfOcUBAO+d4NZDNSRulpbEZLG1Z8bc2RPeM7Qt9IYWS4KbRsg+9
# DATA Sozys+/ZUtomJE/PwIrDW7hjCruExsNOG+F/xOjjTzk1FIAFd7DBsvXUslV6SR5MJUeNia+RGnMc+hgYN0EVl7jDhj5dcSntkIgN
# DATA 8p9sj31osR2C2k0OF0b7ME2ArMrojriPnYnXN1epAhBE3+z09pud9c0Hl+RNp9Wic2oNi9fliDF3r27LJvkDzyscoMo5oJeVjJCU
# DATA oFTC4ZDLy1QsowADRdJRVzDdybysiGwD4OMFRxrvH1QYY3GTdnFNqEgoVgbpXRw+rJBI/pwUY0JO+AKV5s+CxwM+oFPgquSjniCJ
# DATA /RjFO5NCRKSfeGpo1YwDwdr2ckRChwSPwMuf0NBAMRS/Bf616HQooG7GOSCbZVJabvZLE1q7saIcFVDD9hRkQePgSqPnv6eT9wk2
# DATA /Vf44HPu62c8q5/jTKD8cgMkDNWvjbWdd+9sve3wS6Ehluk6etxfvs7RuTLh4iXwnSXG8YBY6IZ54jmMPTPFOR5X3pc0z+IbTCAi
# DATA q+S9QQx64UvoH1ub87yGzsYW9VZawQCr7Xu1YmkifT4d4Ln/XYRyOImnT5Uh13T9tFQ2SopCTup9lHmfRW+v/bj+zuqtu2tSTyJu
# DATA OJ46KAmo/NemUED6Soihx/y6IBgEnY1EDRO6EWz512hk+xSZrW9IK/FzFNQN4Yp1s6TNAcHr83gGoQRdXWVviNxZbmO2vKJbOnGA
# DATA HTFV/PyfLPahtpSG1pgvvOt0QLz9CyV4S4960TLTcCpjKrRBdW6iX7Tlvc3Ct+3abkiywOTCMH6GJO6XUkfk0TGix9Cnb6jrolO/
# DATA CUi1etuCpayRHzeXLl4ye9NqH0E0Y116CKRcpKS9bA27MFrC4sF+2A4Im+zgeNS9D5sM2ehO82S/1axJix7mYjDiDkrlaD929enU
# DATA opRilBOsz+oXPz/OHtEvZauhSNQGdEQcqdpzl4X3Xm/oe/Wy1axDyUqI5PWJb0WdLTg1Q0/AHoxndB9M1vCCuIQTrK8tidtvrYqR
# DATA 2757e1tTXdAy9i0r9wwRIqRBo5pLujHYzJkUILhotJEcrSe40J/QHqUFJTaCOqzJFAvdrZr9gGgI8iG2lk/pQhxF8QVq4QV0+Hda
# DATA KefkAaIRNGhq9LiX6RTpgrE7pui46dOEDuKSkVLyxaD3EFlBr+2mF0OJ1CboCG1y3YWmEjEPzcoh+r6WoihxZqcE7nu9h8WGEmkG
# DATA QDYemh3kaApnThKpbwweBo8LVhu/+AWcIB8KqvWVQW4xKWMdR7AaskOgFTi0FOUDXtbirkcsYIFLO0ewL//stpI5NGolKPonrcIi
# DATA 9YrROxxGZLBl3yRVYNArcd5rb/GU4rBTcLtgL+Fh5t6Urt65usO8jVVQcStqyaLaiVatyXVQO7CJsVSAocuHNLJ2rErQ+QBUWu6O
# DATA vtu934VofQX7ym/ETnAR9/sHdXeJGcsLVe1yMuwZgFtyBugsd5UmOGjypKP95Y9jKTw82DOO0YdXUDY0ulLc/Q2EO4FH3AAah9ie
# DATA bnk+xDI5fAVyRwySNhHMNlJvQGvAeBqsaFdOLyLMxXulUrhKo7vOCilpeS34Jh4FUlEALdg1Q0Z42GCdHbZFywbowstV71H0J3wV
# DATA yb5019DBc9wk7gM3y5oJ9U7RqpzwrkESu+1DYgmMgZjlTXc0QMexy1lEYjLEYVoaFELoI7uUdIR6T+WxD1kr3rOoq3yB1hEsDlQF
# DATA bfUof6DLQ9jdxjheXAKVAb/grN3ZNtT/wwcqk+R/FJTrT4IpFqLyi3/SVIxUlYKYo6wsuDMhjgJr6tFxpIGKQhLrbItYfesUtE0g
# DATA TO3xoLSDyEyS3tzPex3Ip2YMEL+p6q3CjbmZDgnBkfc6DzBTUN4YZJ3msP0gawx7ZpwUMAJWWTSp+qFWFktfUdzKBH7+I2aItQMg
# DATA MfFPwMKKI4uKDLDeozD+/E9w7pDU8hjH+4lhRpSdlZsGiZV/HE5vMB5dvxF1C2kdZfyfAzktbrDNpttjNccroJuNhoMmAEnQSpAa
# DATA CcHXKiwZQBGC8de2GUATPOpCiC/lUeo0T7NBHkEm16h5OAQc814XE8iin+hVBmuhIHRCW1EfUpaakIONpm/yxJTvpafNk455lOoH
# DATA dJ/CQiqF7xU+F4/3/EWskXWqkdKruxuhcIoDvqdB/Sp/zd6XxkRoMdBYWahLxBmaUrvnIcizj6EgoqFO+LagT1fs+G3sl5ZHYcOd
# DATA xRI9Ka5FZ2OtCZE2hzvbk0wOdivQO9UdWX5cyNk+Ro72Ge5O4GqVm7vU+SG3AdvkF+wo8hWoGZ4oIw8bKJ4U0FuytJH4/inq3Eht
# DATA ibT4qaWIsD1h9GSF7KIMWiR3nidHMlcWFlGMw5PKTTo55yzJgc+30BGOjYy+FzGqLeEyMdBQu1tBZ1c1vIztJeT5BwSi1Ou0FGoT
# DATA Lqc590yd5oQdFFKAqUe1wz+CQvnFB7IBFU+2pOh7yU/Ir7ILtd6/PKJYSA5egN3cjdWYgz1NU07uFX3NKgW8JvCG+mO2V4RGHVD8
# DATA CPpHLC/PPhrWsVM8FlLVYNBSyRM5LdCfVl70heSHOCe4bbJNWkloKdd8Tqs2Q3SiXMaK3UZ/E4SxsNi8YmXpFEeNwiFTXsoSiVrt
# DATA LfvLbidk+SA3Yz4Mi72yBEoq9CV64o7XeYRgv5MzSL72XKqWo3YD8y+JswFxvLNEBmkYgZwdjTXAJiSlPpZzB6p/EIdMa9MZnmCH
# DATA zMyVowaAKUj1zhgHBYoV6KR+L3r8CZo+yGj0WLqpRj779MTXRsmEoPbiVZt7BiEAoz7JSiuXCwTwF0oC5u7Q7waXjv04vHh0GRwp
# DATA ubX9JgeVKZu6+4YYLBtMwZIy1gdfyQhom2C0RyemTsgcSSStRtNsY7wsOI10zt5i9vkBgMOmGLljwWrqesxGDtonTfShLmawjOZx
# DATA cUdClJWwJXHy+n2JUQdsw2Y3GrFyRh63SHRtLwFJ0M02U+4ed7rt+CjajHTP7FxxxBQsOztyif9o2esVi0cO657vGdFDxg5RAADL
# DATA 6H9nf4h00/r7Ugu+cefmWmN7Z3VnTcXDrK9t445lIorwQHDCcmN0v1DJXkRcp0wP5W2yUwHHWkvsUT5pDsX1YNmnlY3KNV8acWIc
# DATA LnPSzgGs2o4KI1VfHjYw8vtKIHHoBscqwUA69hhulQSFUdF4ph3EHzpS6wc7X8cR+JtooXf58mUtEatRNgPEtzJCkWDk4OxBuzfK
# DATA o/Xbq2+ulaNRTokRwB/wYWaki+4OWfcnNksf0DCNGgnpLvrZqDdsRj8VSwIOdpzIhxgXPsjE0I4yjD5vI2oRZO9qsRSLYRmjvg43
# DATA 52BEIgFlZ+ehO+GevUelfGaXNLWD9mCiJD27BCgPUnxLTCa3rGiCsFzZk9mUD22n2W0QsCTolRvMzSfUtTKNMsT8Hxy3MQ284crJ
# DATA mCNMEFp1WNJSccAXhoqyQVXiA1OtQNKDzjUhPahUyKvYhrAKDFLzsA04bTinD5uDltYngO23WCVManUMNuHuTCrnMR6/QxcMU+Hz
# DATA JVlHKVLssTTyRsilPRXC54fkGeNoidBPRKvHf13gU+hYfHmwJRKWBSEXQooTdJiSPQMRzt8DWKz37n0/AA1nes9bziWkWoR2PXv+
# DATA GVmxQQklOGo0JH0YGAoWWEDwxgiSUNceUGAy5ntXU8U3C3vPz+3+h7zULyTXavdS+lk6WyxTsB+9PUunpfsnOSP9HM0X4a6Smcnv
# DATA n1xbDd1Re7l5ffXeYH9D+4jwB8V97yVHx62mNKtBkcw85kjZTr8B7puxS9BpjQz47DETCZoruN0EPBqEHN9PEBTMcktPxZEEcVC7
# DATA C3vRfLRS2q2tOGwaVOyNCuwJejKxf39krwgQsx/jEubp5ngj1TPQG31K2iTuOPh+TLJAXiW9PVCKf1MUQyypX9BmsryQP2XF/jMK
# DATA SCeNr1xZGgs6t7eP+YQLiyOw4bxgL8PAOzLLjluU76+ab5S9L2hrkrtOjUKGzwrmHjBbyJTMqpOxicQz27Wze+p+hZ0lJ+wAHRRs
# DATA 29wBfk/7QyhXTasZzvfR8CeGxiqkJFf3VXfjuiOnB+UcnTTb6k2FW5WLjkkTakzG7N/id5XbEQyDvKdGwCjkd8nwQ/ZWaehL5/BL
# DATA sbwbKFb7n1CH+HOKzXTok2fAeariCV3KRbkVoL2YoMPafnBnm9grgCq2N4/1kGzfzImR05rgiaigYtDQu1trUttdOVrubjGfqUrF
# DATA fdXKglH2xvNfxfjQECjv1y8xsPATL5LjGyRJH+K/Hzx/wjzOecey30evil1KdsK+6fW6bjk67nk2b14RViQ7rD+qUC8/vlYL21hx
# DATA hauN3/HG5n+JLn2CwZWPX/z6xf9g4i3HR4Y0BLVuf6a4FlEBcw3gOv0BrtgPRU1PfTbqCxXzwgAv9YKoMXax39zkgEEDXJYZheUl
# DATA qX+mqlDtvLLw2iU5KgfHtG7wO+RfR3a3e4isdg+9VhBOdc8fld9ZPS5YFEFt9jM8+dAZEW8YfSjS27OLxQTlvNJ9FwpR7B1pxdUF
# DATA XTf2grAEpIxEzf2SSfnYJW2KzvJfjChdl8WW4/I1r7P3PT2mR7qkKlPptmRmAO473be6jw0re9JRnq2Bk+8mokmWSsr6j/wZsGLg
# DATA NJ0C6NH97DRPdue5Hv7EnvlKmj0agip4Nvuy9OUz1e+O9UIJ0lB7zXM3m9m4PsPB4auOw4F2qqVS731GphF0QyXrH3iEkTK/FvB1
# DATA 8xqvPJQlyYdU7zgQlv05TgUdiPXYyFRNFHbjCtmwQulXKXS2KFcj279W7wsqTa9KlFLCoLZHVforE5+OxUlpOcEDn3qs3e5nAn8+
# DATA j+UHJ1SB7RbaeBGrJTjJE1xgVGNxlkyrr+ngoj1jqLPWTGptjumpFV759u6jj5a+252gd4DgoSCoRfuAF42X5XH2Xe0LQT/YFROw
# DATA 59JWlvXhByuqDE9BzVDByR6XJZXnaHHQDr9S924WueIU+Af8RjrJf41mNTjcEZkiglgpMWZ/AmccDBfVIeIvPpRHu4mRYDCDASeY
# DATA MNcmN39djsqu3uB72HcNWhHeWlzcC4qxA1BMVuUrZZYoOu0tdrtorWSHhxkqCEXjE6k5nEauZumRqnhSn4r1PXDxuewP8nnKh7Vw
# DATA 9rVs8biouwhaDXOrmkcdpPtWnLUfgkSFvBgkq17oaxKI3rcJOhd3EAGs4aQi1Lp2T1ttUp4LMGpmFEobmwu4AqkI43Cwab2OIkoh
# DATA 8T6H2IEqkq8oIgUWm4524kg1DrkJgXoYMML+vpMEy15fQV+qQSbWfxsYUFi8zoxy9gwZUcqT8UOcjN2FvXSg0IrwTmVR4RfVZBlz
# DATA OoxvIRqSuBoeDQhIXP7+GcOht9p4W8wpJAMATHDBozxCR7lmq4V3BEOWHbbvx0Hr5PM/FO5c2Oy/EqsfGNNfYqyWmJ8vKApUaqgi
# DATA 2kHPYKPgFsEANCiHYFrvowflr02Z6UNjYngednkAIZILf7kF0n6vn8T7o3YHEmmgEcGw+ewct3MmIYATAiaEHsLVgYsTJgdQLh7w
# DATA eNDvdcjEDSem5BWM+gaQDzXrwvogYGK2QUFega5oEUBwdiB4R1TYxcQHKn4M4IrFgZj6PTQh/qGfZ/PzoYBHl/vSCSjgDDXEpRoL
# DATA bwqUMAb9fvz978vYZLVEzVMmRHXN80NpO6BRhlnKbKJfMUrye6E2cyoQUZZgrsx62MmUXrPjZlExTieFoQ4ntkC2LvTenB1Qb/DJ
# DATA fqP9UHlJuQqP3iBhKB6oCXPpnxFW4f9gJ4Sau8IxVybHAVJHWXJ9Y3tndePGWmPnx5trMK1AzcQOQUJGOL09Ats/OM5ao042iMeu
# DATA 1pD+S/Z7vc6UpcdUmDhhazwlfa7Xo6IqFA0qFTTAGHkxHqwbhS+JK2MT0i6kb8mFX7IOWx4n0CN8i8euYnJ0bO1jMuB9hjh1TwVb
# DATA +ozDgy3vqcmHL8Ha4ra4EMVXfduIr3W1gkfJTKacaZ8Um1GV/7qyBtsuWj49qBmZb5CnDFAXZw131JFtLWKtPzP4S3jD0pbBjZlV
# DATA ZdMZz29CjOfTMCYNmpm/4Bj9Kcz1BNI9jfxPIeQkih10miSLWV+cSBrEiKr3TIKOeWL5QWgPvYJAOGG2ZfIYPbEkFglmaERR+LZ5
# DATA bdr9E8xNALjiqlzgX7FUjMbBryXXA5Y/AuY754p3Vv2ZPYy1COlN6PAf24EUtnCMUq6JZarip4DQ1aUDh2/eq5M2vByZutH6Lgrz
# DATA pPor7amHWoVYNwsYmacCfLfhg4zwdoCu7hkezTd3oNhdUYp5g8KCm0ToCelE6zsL6nK3fMEbm4q7d+RO3fqp5neM+r0yrqjfK+PK
# DATA irpYFg+uvNbc37PuyN+L5CenPhYmM4TqMRHm0w+MeByd73x4iuT/MTlG/BLwUKQrgMZT/9iLkNgtmABghHW3zNCJM+UpUYsWIXpH
# DATA qf9rrt8o8hLkuckaJ16DdqYXFdAJTlDqt3iZNGuomNKqLMoQBQ5eNalnkdG+4g71CprFuxZK8c+yfVZva8+r4FYYS1+sqVp81IRL
# DATA KF0FiYKXXlBHoSXEAOJFQTPki2+6bRL645XxDv24NP47dtC/J2ObsVkg5DoA4CoZj6/PDoSzyrAsN2DajfoKB3sV3IV3Kf7V+7yO
# DATA afVglXXDHUgk+0i3wI6+gRNF6TPQESxkyKmJ80DIzp/g8SCPD9xXrH/VmNSVihng40MJFc6wbj74ypi5lfKAQtoeeC+AMNc4Hw84
# DATA zUjIYRAcCfWShCvH2wmBSTCCUz3LXci1GT3xCiNl/gzOO2BlKzxyw1ps3+QIjZwWDpQYJakre0WveL7StrFBjciBB1DJSmznK7Yy
# DATA u/BhAIB1lgH6hgJo0KmLmaUvTM32BLO16aS+O08N01RX8AzzurNMddGu5IdfGn7rXvSRyr5abEjQ8RM+BhDsCK5iSgCOjQ0k/Rkc
# DATA ywh5OrCLJJv5yfYPgyrP4D9x3oAndA5PmAD2F3sCxTWRsIIQEaJeBXSftIdFW5LNHw0bZGjyLn7ZLTFLrAXW4URZSINzIHDNW0C1
# DATA meNmw0uHLNVetKYf5EGNMiz9eENb+ulydtI0zbz/RFEvgporXB0Wqo52S8eBsh3Sp9vQC/3HzQw8vuu4LqEXl0OiVLS5jHmlxWbx
# DATA P8j28So1Mb3RLZwiT3tS93rS7AoOvBWB2sPIG8dO+/QRcF2EZObwV7qRm67hIc59Ro/BcyGTy1XDV4KBgOTt53FiMxhtunUeDPO/
# DATA 4s5ljbsELGOm27bF6gNKrs4CW6tBRMn1/Al62RKGGnkaTyCZk0eNdpWST6AC3xnPYExC3LuXg9t0uXPdzJwj2XK23bMYX1nLObzT
# DATA ASgZHewZFwKEOFeDN32dhBoRsjHTtFk6Inht7zsycAQA8wXdwb00DlE+6QAgMeEzqD5rQCBXg8iTDORKONgFiNW5Qu9tpDH6Y8GM
# DATA dTV8OHxDbQj5PRs/hTeDG7VHPDe1hgLwuRodY1oEkeRveSozjYOVpTTfvafBkySvPnvQphdNp0LocFQCMZsuAJWLEKS7Pg0lyAAd
# DATA +C4b7AWZzkA6PUQiIVHZnIlNR71OB7o7cXvKaTVdj/eKmCt/Ic4WOvqfNWy0eM1Q2Cgrt5u4HjoZWIp7D7uQsrHb7OfHvaFv/DYx
# DATA n+MHvc7oRB432p1qeNoHFVO83+620FxGja6Z+QbB0E/zVIvsrjHT9lKh60Rv9avAEb6ULi6yPW1rNvlRDrhYDtdkzVmipkaOfoxt
# DATA shEMg3fERDdInbo3C6HRO7lkUGmFJvqXasrdhoRwBemqZBxZEpOUruQx2BhRFlAZBCV9KQdZJ2vmGeesrs1Ndbx0wGVfj1YWPE2j
# DATA kq27YuEO2gfKIVTs4d6DjPJIioVNintugusGOjnzzGtjHbmGlyp6jb9ZKm6VjDejCDMVW8YvWtFltu4LXrsQJQvlUjQfJStRhQU/
# DATA cb/kDTTaUhIzuHJqDKcbtul1IWZPl7LujHJMkX4ynqfRnO2qZGE7D5tHiEjKdaQDA9y5FjvMrcRQBo8mSmYlXq/5QMpcmddUvRqm
# DATA z+NcIWJqnKD1meu6IOoqiSoqyQPvdukaPrhWa560Lq281xycXFoRN/GcOHJAmfToSORRBZKv9UVlA2vVe+jO/6hPQMSJrtzOhqvv
# DATA m6n/kvjo+GCQtns6j1SVvLrUlb/W+NhoMIC69uZU7JT6tO4oolTU3QUb8pHQkLg4GarZvgvbnOMzc6Y9zpQPGv6o9Ae9R6fOZYWE
# DATA +oHpoGa4t/mubtrDjZzext5q1GhiM3vVgIMFRqPO5ogRdsAxPNstTBmsO+i6gYZvG7F1kn+H1z+CCgFLseaUWF0u9eZyGSkuCh7h
# DATA X9ssZhYLtCHUsHKwtcGSzqfgnBIcjdVKq21jc9OYIjX1GDJ0wA+SQSmzCw8ib5NmDg567gmYu5AGxCnp2Gm+5uPJADrI60nJSjrd
# DATA MOBo/ZPWrtfM1NHQ+byL31Pfl0e1Rv9QHLfRAEYS0Wyv8REPZeQ8odyTHeCVEkG1RI2zVuSqlgSemUMYhmzgI2Fwn8ExtF//o4pe
# DATA rzxKbsYqY4tSFZ5XuIUqDHuRyvl2KHOFuX6Abt8lu27WpQxghujkDUzoRVUqVoyJpub9drcL9ujgkmLSrofVIux8wM9wchV0kuO8
# DATA dkP4DbJle7P0Vj2ZLS7WnGM3Fl4ULIyHh9ck2LH5pBBaOSmO7TXdQ+TdkjwCuRtCXCHMcK9iq9Xt6Sd6rkMfqO/mET/2tXj45VrA
# DATA YX2mBVP41VJgFZ1/JU3eMtQ+N8pqxpVzSL5sRK+tjImGRrMFnuCdQEY8zgroutpqD1p6kQrfCvvlMrdkchGirym5I6RSj5NbceBh
# DATA ryNpvS257qGB+nTZQEhTJFeGjBB3Vkc4gZkzpe7CPONVULNHZZ2WhjjLmcOqcdPHPlM6Q3zFTMs11ABrYM+1Lp22YOs7uI3NOegN
# DATA jjBRiV5fKUlhNqjL5KWu6m4HBHX5sOS7vbtb5Fzbg0I+yxqt7FgsoG6Z3eSlUA7EzxqYxO9G2eNCfGYqttBRKCMOg6A8RZfKx4Lv
# DATA IyWEzSAmfqfKHmfjM2v292zvBIzZ/wK/iLxUUdQrjZCzLpSnwTSNCv/1cLpkDa7Pq7z/OvfFD5IaNNtiRu7SZ9+hryKWMru+2ngy
# DATA po+2zGYPWdv+Bzka18Kuro/xPRoC8WKZnZPQuCSf0kpx3A0khLFpAFZeRq6NRSEwqeEqa0NNSCU10RoTMo5Uv3XTCEyWflfpgoGo
# DATA mlXKJuqSguk8tvCuzwfvW4gp35Rhk2GtaRC1gD3gCbbgO0AliB0HjnOhL1DjPCyPoJ+FwgvqdBLHvcfzcpgKqw/uOV4M64tfQySb
# DATA TCavMWbpiYHCpA0+vNiK0BQcx5LauTBJTVM6Jnf5Lv00EYURYBoI1FtGylFSOzIXjHJxXu2fRllz0Gkjj8W0OKczOmu2jOp6iPbY
# DATA FzJ8c8gIjm1RefskE2+dAHecHzdbvYc23mzqwyzYfqPVf0+v0eoUn1HV5v+QLqMzrDnVAXYa1ZPg+IxWQx6jNiypCU3CLqT2bkhl
# DATA gLBdVy0Au2vDG4TctGoedIMWK8yNxD7Jva6QwTpuhofQ0rC0BfJFuz26vuIW0fT79UdEgBHFGw5qB1KJnFaMXAcyLkURZYhH4YDc
# DATA f1N+gkZQ9TdWrrbf0L3zrQrVv5dGemGCHjB02wxDIDGU4bs4AeBBHoi2U6x3F84QH0nILGre1oV1BaFa/5rAEXy8wyEoCWAxgJit
# DATA GaCu2G5IQVQnWjrfGJg4xfApE4Ag7AjAp3YHXN6vFoSHsNi7oCcEUuiJJRw8EUNg1xKc/6lQojf3Y8EyzucSvdOKlNIGbAXVFOKV
# DATA dVvdxM8hjCblGTWPO09iNL1U/pAJuUMcj3LpxDeBpF1F8C/KGyfOv8/E3c9l/Nw3xIM5QJp4SyPlWkk/XI/hbit7VFacYIamwaZC
# DATA qJ4KmxPKhvN6dGUecuDgPxMcwzVsFLp8P3vxK5kD9hPqq7hhp69FFxww3gRQcmTujJrdynIk01HUIj9lBmeog0GAkidkUVnoXVpY
# DATA GBd23EHtEG2SKlFE8XaGxAT1LkfkTVH3HPBLAT/iYE6NskxPVZxqwox4wSlX+g1Rk+k0IZfpdNeUQ3Y94QrHk1wpTE60Ic8lDUhH
# DATA 55KRCRTx0wW7W7dSZUyledKBK2TWQC9KwxJQ00TBMFLUQo58YC9V8XP8i5aCFS1W4E2pefk1RZKFdAbcfB4BrYkgvdeplEoJjbw5
# DATA AGUj5kwlNHes1KgLRj+N1jCBGDAL4rUcQd/RE6zTYkjrPgB24EeYo0CP7mEahln3+a1p3u3mXgjzoYyg/a1IXK605fKqEvG/5JXw
# DATA of5n989XvNS35p8U9vo3Qow5/dca/hGrzUqbbiW+MndYuFp73xmEAJRiUg7vDh0QIYNtMWEKUKNBMAZ2t0il1WrnKP0mBra9odtU
# DATA BIUx7SW3C4vZRLNX9oKwecGI6QrYEJifnG5CUCp/xw30XJYHRZPoo6xc4TLeEf/PfoZwhDh1vNA5VIzHHz3yLUhtJwxKnIof6MT2
# DATA Rfzyr5XWBZvagL2U8AWfAL3BfQKttpWFs5tPUq4CNHwawSmoEeSSljpQNYBbEFfjAl9+I+t9hCNHsErPCpN8FXJMlYo+5goQUOHG
# DATA njJz8w3mS2ccFzoMGnRmutBWZffDsLUSORjVqG8MoZtpHKmvpbKk2wYQNQWulFxF3+Rk5dYQIzSvBTb7NDJUgNOHOKBKIVyNMCTv
# DATA bLmcub8FcBlyK6rHJjpuWKckFUF+Z82qIeWEruuqx5+b0MYgdL6P+/kjI3CGE0A42lDUTVotpi803l77cWAb/O/wh5+Sqhly29In
# DATA hRhp1mNpBs4QKuikybAAJhtkUG2PD+SVSf7JRENrkqw4MAGOmzJj3lquALVIOd1pYZDckun3brzeEkyYXbElf9fElqE69pDrHw6a
# DATA BlLA7t54Qvbrmn3Gg2Tf3uwNKOymL35oACZ0f9+8s4UQ0Uviv9j2c8UK+CQUTejmYp+dKGep8JHIjqyWi1TZBjcghJE4Vp6IQYAS
# DATA k938i85PBmU/1ylo+JswOkqxv4mDxO7HS80EaVgIns7EKHaEDmKHlQ9jCOoq5A3DYjF4H8LlWXIw20iWpg9czSZ+pTDIF/pj2H4Y
# DATA 42JgtolwbEmInBK8l7fc4LbHLicTHEBLLwu85dDiAIih37rQG5NQDT13pZdFqgzioH1HOJX/Xv6/Lws7qjK12Ayun3Ob9LFfgIeB
# DATA MhP+9vnvyxFjrAXVnha803cAHci+y7jRbaetIvw9LXL1lGdlwf5KsPYZ8foMF3Dlul6xyuvbxpuGrCreV/SusE0IAWiTx8lYf3bZ
# DATA uYKlItl4wuTTTam9xGacCmh6ju0fPvwJ5nviStd+KxN4VUsRMegNBSNEfotik9VkFbviggKWxQ8yuRqcGQoY/IBfGBfXvWswI0gj
# DATA QRgHZoVfLWZYSiH9jY9nHdgsQXDMqZHLu2j7To3wmHoMpA+cZOqgR9B9Kii5F/ygidgUqB3UWWoiUFQjG/wh7ughEdlwo/fO0UFp
# DATA v4OJkx0itwye57L20lDtkaeznHHmhETFIcUVmm/5zXOO/dn8vLhVjubnVQ1jP6V62dqOFoKWeDsRbe130M//WBwhxHLArwasN5tV
# DATA zTWXKsuCbbgHOyuRd6T1M88fUsJxQt/LU8IuO84eJctLpTmVFAH5rhBen/OGWOKbd7Z33txa225srm5vv3tn6yZq/ulDTvSEUfju
# DATA 9toWBlEYp6V6ePO6/citxQEXPDTO2Vq1Ki9qZ7IZ4x9q6t3ar11cWV6qFtf+xtadjZ3G2sbNxs07t1fXIXw/Ph4O+7moG5aanpF4
# DATA c3Vj7ZYupp64VW7fvd7YvHv91voNXdjisEaDTp5Ys6pnHrbW7pUaSFlvvbt+U7Rs9fqtNdG6tTdW796CqRHsxyjzO3J7bWdr/YYe
# DATA 62brpI1OJvIBzFhwZpdWSl5t765df+vOnbd5QTTeWlu9idUG1wVr6sVGhchFXsyKhba3KC04n3vuN4fDbNDFALyfwMAPshThqTPY
# DATA +SWMmqun89+PbYZO5o3k18vYCrBGprcdMsrNg1dG+7o8J/Zr1CKPwMjKDjvNo7yOVU5IbIv1X6gjwKqowSdXF/CRSRzgFSYGiAAB
# DATA tIAGGCM+9zPpmUcXUlrmR3YAJCZGkvCvbq4kuH41vje41wXc11fP5e+HgKVK4XEV3Hs4TRQrRfUJy9mlTEh2AGqHH2RjZJbOsun0
# DATA m6dg0RadAzNECr/BqpVnl1bS/UsrbGWTwyLxoCjSyPKgDmSF47rxpL1fsuFz+NnufWYY2EOreSMbDDezE9g5P3043BztC7r9NkPV
# DATA i5YYj+FSPIErF0mX3GHfgXknL1jL6JDoB+Vo57RPP71ZMQf2U1D5sQMkghfL3IuPMbMAqQQ1stxjgJIByNifo6fxB8+fobKa9LYI
# DATA 4fQsnPCUV+bhq4qxqZ/Rehvf6+oG1eMzRnQVa/pVsYa31269sb2ztnqr8dbOzuY2vimm9LWVlWVe4Q+b7SEBnSB5TWRkW/sk642G
# DATA 9aUFHYlsBBhgiLwgFrcRtIQEXDG3rWZH8JmGZsneIaxnki+TssnQAU75QNY5BCdBKbo7heVTrBXfCHU+0LRQsYA7mgGt4h/xRs9u
# DATA 4h2FyiHWZfsQWIxsQiYyxAwQJfMqWAsPjkUFaV+sX6W907V4SBmwaRaiH1hlHB+EH9SjxeXFhctLQQLzCXpLgHvEYxBq7Qw+wZX6
# DATA OMKRqmh8IBXJR7nJ61ZrtHWblXRZ85BJvswuXIH/rq+9ub4R3Vjb2ll/Y/3G6s4a3k3nr+FfwQt4z2IjabiobtsivvAZr8N/9Lvj
# DATA dYZlccMMIBXVj/pSvnHSn+d5J91cu92AbjeGPcEWbOHvBBohWIdSKZVZ0PVA4cEHb1L28gbDdzT4YXLQRPMgSDjGcJasGlLGFcLD
# DATA MHqP6ntnbWv9jR83fnRx4TXBXoghE2v7xluC47HeFHxI+2R0YuQYhnd3bm1znAD8fLDYWGIX+GZLrDlYxEAa0pOeGGJw6kuAB2Bq
# DATA Qba0Y7AReYV+oKowQGI8yLj28DjKQW04lIMiWtsF3wEh4STx4tLldEH832KsTmJNqkR/kiWIt3+UpItl9bmK2xTIANzMxVnwMJDv
# DATA HBogB+jhoNlvUGsSUZr0jdmgIbd/XTGHUJ8gvKNBkaAilqS7Yqg4ELB+lg1wsey3u82BmMve4IQPUrVqwA9BLr9aoVio0fsJPPJ9
# DATA cPyzYLzAcAphLr+UeVdMRE4x4RXa8IjL//O4VCB1UdPzDAh+JzmM31zbESQM9lF1MV0EhuYtMTS16EyO0Bju3VBTWYsOOuAHAZyP
# DATA +B8kpkN2olQqGr2lhQUgY21UatHnBfl8kFxcXJIKyNLu4h6ss5WFheIRMqi4efLf2eZj32QB1sETyuUBpAinFzEsr7yTZf0kZemN
# DATA psEmK2aGZp6D9xE8+8vIgPX8mrJ9vvj4qtQWUkzSxzKBNM5pOUiWMSP8v1G2HDACI/NaIR2qdFPAK07wl2gZKm+D04Q4ONk9YR7W
# DATA Op+njeFBn1bjbPItnOOyunCaBVEh4OnElHIBAJCiBdzWC0JaRD5Bvl8aA026eq9rFN2t1fYKy8WBgzvwOUVHameh01/Vhp0xB4IU
# DATA KrElLhzGcUyUITo7mzO+Muq2H9WqD5qDqtj3VWUdqA5G3SpORArEBb4VoS67AbqK3kGvc3XuTHxrLDUcguTggOvddJVsT3mnYfIX
# DATA gU8NOw5LEXyzAVJRwdv9QfuBeGy/KxuaR3hGpEv8d5mKACe5FPW6V+eMLqBomke9w8OrbFkSC6M6ygdVQREHGY1I9Xh40qHnzdGw
# DATA h76I+pUM9mID4TtXFlaiqvgnNV5otYTk22yJefhR5QaxBRVg4yt3SJoXSzHvtg+FSNJ52DzNvbe2AIZmkA0qmz0hXJyCWNI+GLJ/
# DATA ZOXhcdatHAx6ec53rGo6PdIiRT/5h6j6CAYAfJCqckXgudtpQwikOJ8a+73WKbFmC1fV86NB/6BBvBKdaNHywkLuPAeaO+k5kCb8
# DATA VatWJ60/bCKuP6pgPLa7IXpx716aXHvlYdbpVBAto1oSvRHHavcUvMeveq9AZ+FIJ1+P6PujQRv/qUZ1MVFYXvy/2CyCFpHOZn3z
# DATA nUuNjbWdd+9svS22qIYQabT7Dy41MlAN5bFZ+MadjTfW3wS9GH47bonViTbzeH/QbhGoSNZt7ncyqGJFPMCQQOsuJI8EelY2q2j0
# DATA +gjef2ZaLrvZEDT6KdWdHomtImYcnVhlRXG3OYzHXJWKWz6zzYFQtsK9Ea8swgs2YD/2l8myNJvb2d2p/a2ydDcwvcZmMIxzVww7
# DATA tYkXJ5/aacPdXO5cyIPBoONuffPBpRrlhiAvLSkKP6Mkb5h5jzGoGT5VOYuQ3cyxYIsWBJYJ2M+5IYbLPzgjkwOXfLjrv7vnxNv3
# DATA +tLYLd8ncdJcEYHcWUmoNCw8XoIEO88XaEezypvLUwVoa0we878J717S78JaDhR9BIo0ISyX/GeYvg6fhT7p9G+6tdtc3tT5xThU
# DATA MY+35yAwdZuVaZtR3fDrL6hdDaEgxPnPRhmEUpDxeCSnDn8GR0Y6O2LGP2uUJMQ+F7gQxQ1QMfqLkMD2pxcLemrxHnuGWMY04hXe
# DATA P89k1ITniqbMzyarXxCQ81RFGJwng6zKzlKE7gu75rtwoZgORGF9lZcCrizX/QItakhii2z+NPhmHRGmuXkK2ShJmAI2nsKfP5Z+
# DATA AQYXD4HYBV5z7ObzVOYj/ebFLzh+HiPsp3kANIfDJhjEXagyRddLBcn/5ItBC6dRK5lzEXjAMOPKAhZ5VG8ZsFK6JlHVuPgrMZ9I
# DATA MX1rPCFXr255Yare6ScSujiG8qRpH2R76IJLJD/ND4Y+Thzf9o6QgOWZShaamfUHMBEjBtn4eRglJC+X9rwAQBHvxCOI9XEPyfc9
# DATA 9NO9l6YX7qWtdq5PmXKEZh5SuA4khCdQyYU4JGT7liVujjQtlSZtL9pBPBMM4K567zvHYJoLN2+acqWRAc0mYLu3lVR7JTNgLGvf
# DATA GmaMJmwB8Nb2KHdY9+BtWZ8JORtjxLRsR26gtuC085OQ30VbSCRD8NOyDkF5X0zigv+WPGaL3j562Jhcgb8nZXkI5x/isleV/yBa
# DATA CCQ+c9ugX/RaJyoIj+w59vrnuj2FLsTyOA3xRjQ8u3pgwdUA9I2LZVXzhNfMETXedLvq1yAXJPnRqHmasCw1IQ2OmTwXLCFAvqJl
# DATA AO/7IZ4aIxBlt2rRguClzI6KO+M5y6cjwNSzH4j8zrRUuZ6RV+1Y8IUKMFNzgXUb/lhwRREnBbnqxLJ6jNGZaN17igq8r2kNUdpH
# DATA mab6Kdv/fJIVylutzmkYTtmwuaIzJzR7fqfLjjToSdElw/I2WdAiZzEYM3GEWMMVfi8pYEKY20Oia/ju+uxjSu4I1mmhej1pjnlu
# DATA rYbrBsh1RoJxzckuSI50Dstk+Qv5IjvgUnfaR8dDKRqU+bhqgHqrzrE84MNYFferovIqvFeFFoBfWauZnfQov4MsnA0PqiS6VOkp
# DATA x4XzUEADeqNhfzRMmoOjEXg8mXEsnkmF/SfJm5gv0sGoq98GfIa+6GXWoHpR2UtOFvInW1gWL5aKNedG9TtUfu1RHxIeTuHN9K4C
# DATA 1ffHNsdMGw1EJNVcsKbZCB/cJ5wpMCN8h9+TuN78zXzYEv1MQVHYT0pzaoJoDSQoZx82IcADuCgv75SxVKJqpEqL36K4y/vakEUT
# DATA +hgOEKBvYdf0h4T8mbJXjN9HFVlNplu7l8xP+h2NLfZRsoocXi+/CzQibnYIN4ePnVJQoxTgCDF7zS/IUPL86VXZM+L6rPQ/WpR9
# DATA 2By0SD/ELZZf18/khhcTip53htsL77fduN2Hdyo/xX9RL4HF0ZX5uPfQ7I6ETFD17eIvHAj6BZSPHiLK80h6M7QyQLkHymXcxNQN
# DATA ovoR4Kjk7OCgrqwwOKq0UD1nDl7RYuFOUFWGQsBpuBFkoaa2Ts92sRt77iIuTo6V1n5YATj3xYuAyK/qe3nB7vMIz+YP0FD2j5Qh
# DATA O9gxqSmYcSkXNahgpfqNEMM+oRnGnEsrC2W8T+JBU4zMa7Q0jDVNCjcS0fw+NA+ATjfEu9SBpbh4RLdWK5gG6v0Xv0LQsg9cBUc3
# DATA I20fSoupT0vUx+pLZvbqm3icGW2ebdMiTqDoVjliVwUcBrEN6XiMDXQC2I8VsJs3gX+Nz87SbbQ6pezLMB4DmEGydKUMDOpCyfOs
# DATA dAN+zI9wZIX3PbHlB0OqtxwtL4MgbhIxIxWBXO8/eXAtude6ULqXmn9EbUxhuMM+PC7VBQDddgIKvJ8eiUXTB24JzN88VkWzXMF0
# DATA eKQ7dKeX52kNTHFZtHTlApiUZSz8Urq8nC5e0Mp5g3cJnUv02Cak5ivG0WJneCemhzSC/UtD2IE5abtRS168fLn56iVvR16NNlZ3
# DATA eM39CdNVP8bNaSSqliwZMl0TlmegsYeC2XkojpWKhKcnGt095C6E921xd+SLEdfnaRs/k10QN50E8k8V+uK5Nh3b9YOB8hOU1epd
# DATA OOfUYak3EPPU8LOTB/bqBti0xwChiVot8NrJjZh51kLjB4I2n9BRHfx6u5uDC01MkLXiiDYj0VTsqK3ZLwBrLjIesa15BsPRTTIc
# DATA TTEXraH0ByvCtvhMNxapN107k190faJB6DwA0nzxEtXIacJqCtbY/58NShM4mUKTgGXiAVnla0R/BFr1FRd/Bie2iiZ8CVy4q5FV
# DATA vZOGGBWmErWXcDZlHlYYSTchBgxx0GE4nJUbhhkNKSyYC7Z8NOzB6NEZ2zs8jAsMzUgKgeP7Cj1FxBHalaMg3kLPbKSGHwIfAt7Z
# DATA H5iQmZ9CYGbI0dqJgg5ho7H/rpUYrxzNT84dAOmpde4E7DMcDtDBmi95zeYSwK4NLsRg0Jk/oLEIv/cS7SAlQbg6qSa4YYK0Bnzt
# DATA lBpB+d2Xo7ezU/K+A/dK9P2xorr1IHbjkJu//8kETBgZVWlbYDL6ov8Ko/Bp2fpXYpF9gmYGNZJXo2KgxvCOImAqK5+4YIdycsL9
# DATA TtoYm3id3WHCnwOmPVoV+6c2Gc2DDMyOXfLFR6nYpOSjfIrKENFEbxWFfVKIpBwK8nachHCSlCldAUUor9tYOf/W4+WFhQUyuz86
# DATA ravAcQxnIOdELO1G6hXATDi30R9SfGERv4B7QZD+BgZw1Xnv4Zf0XdoJlDYWfBMRAs8IXDCfUfUrK8vybru73xt1W/zgCjwxs8CZ
# DATA dWp6adZthmCEY4lgIT7hKWZHf01GbQd4DCuKS3PTQojtdjmBIEpxbMyI17DfEy12beeAUhvwzNd4459iQgDOzPytNFc3TcVf7qKj
# DATA aQh6nOO93CkNTKaP8wwY5fQJAilfDsLy/IE9uD+KVjfXy9b8PIN4L8LpeRz9aNA81aFIXzM0OZopfkmBSAbYzrTBoUkqHCw7BseM
# DATA e5secYPdOlT9igp8b1mu0RCehnimTu4vMS33Y3+1RCoQKI2e/86FvLZcYNibGkZXLaHUwFy3t3wg2ZqLyyQRcPGrgHcveNfG6s3b
# DATA 6xt29N1szIlG0Q3wKRqizEtw4OVlL0I9Kw5f7PSOjki0OjNcLEHMIiArYM36EoHoTLBCjyrgzQqFlhcwCA9uYVFx62LMrqKg3ujJ
# DATA hHOYwBAej7odYHLzYa/fzzAvLX8eEsDQLy8OttDTUqJcMi5IywR0GnvVjDrtkzb7fXZ73N6zOO8dQssWF1auXLx8STToWEjQ+sZ4
# DATA PJ4Np0uwSdJng7rOh1mdj7Ss+4AQABH3TE9pNYKIiAdxaS+opoLpyuu7h7Hhxs7BgDU8EMOvcVLg+i5joFQotIU8hMEnWEOjELZi
# DATA XquKWa6KXlT5RkHNrQxwLPJGr1s3oTta++xQ220hRAEm9+NcQMdigw6PT+OxhepBkCzTXxoHm0GPMTevaMdQrDDAwIpv3L5Z2X5r
# DATA 7dYt1OWNBp2ocphvo5N6rVoF9+UO8BYwdItVqgORT1G1KcYEXXYXUG/BhjBc1DkBkgwHlGX4Ep2/g2Gjnw3avRbthdyEJ/FpiocN
# DATA ApGuffGsRQgSsSIghiq91Rw2IRA3vLRUGH5t8Up6OX7pRUYG6uMTdFOvxxcXl072qTYJtCDGeOfvoJt3d27APOr1JVuonc8NDJ4J
# DATA n5tlAvtHjXYOusPTqHI3+v73zyw0g3FUaVk3b14fe5O5PG0ulxbGJhsr1mTBWNOO4Y1Tey1dTFcqzU6/3c1+SGFetYuXLi+9ll26
# DATA st9qNReXXzvYby0fXhJPlq9curLcOli+uLS8vHTx8ODi5cXFrLnYXL782mvLVw4X95cvX3lt+RBYz1n3bdHAslLZeB9V46zDFtsO
# DATA ftEVAdKAhpgCqemuoOUn2YlYM5U+BkbQs0xsyaHShUOsAbULrp2m8R8MN3CLi92CB8bly5fpEVA3+LVQ2KHiZaIBnioHHYQbquQz
# DATA tKcPh81ftkoMHDiDBIpSYkgtEodEUW6QIPHDv5bi0JdWHAdE8zkxcMVAFsVvYsSWDNV2H3g+NIFX65KlAP8O7zEAO11ZKEdCsBkX
# DATA 4mpJ3tBkdsnGRz58XzD7pKLuQ6wu3lT8HQXWW/zXM+IV4yDqUr5r4kx5Psd7YVrgz5G/eolrqZ/Nz9O7u5KPwbVX6P0czIkbOAIn
# DATA UHrzfUn1gTM8JCRn63lo34VYDm+GgftYDG7bMIPwcgf95N1PqYnFvvehWJjnO8zAFvcqH/+6P9D2qoyMYD7g1VI6PBby2qD+unT5
# DATA yB61h8kg7d2/tlBbLJXSAzTtJSWnhHhURL8sKnNxGpVZXAowFks2Y8EnhEwXCgjeToYjSXAMAqmptWLuxo5fzSPyJSS1Sq1gr9DT
# DATA gl1BT2tL6eJi+hofjR4X8eadm2vX774JHTsZdYZtMA9C0OkCcBW88uIrC7UrcBqCxqRGWhP5szpq9SexFWEu2NsjN6CphNMLerEa
# DATA emJh+6vqUW2AZyLercCg1qrwr77HrmVV+msqVY2PSzj1M6MixF13qnGx2FWc1xnFm2js2cjEb5c/Ya7pg4DeT78MX0wAi0UVh5rC
# DATA wKyTanF3z7BqI0iqsYsDIbdWIdySM8tEZnxFPYZT6+V5WOal6xYfrbRpWrLnPpYnLA7BPMhlEQyojMuR944QXnPrpd5RNR/1YXYQ
# DATA zzDUZJ9yg1q9CuMgua9QM5jsFbx90BtkCigz9DrMo11qL8zaoAIP5jC0jhxvn4DGD88CCho3npd8KUiu2z2Jkej1DOFSiqdk2Mlh
# DATA rxYd8EZofBHlwqe1xXTpiqZbocU5dz4qQ4Hf5P+pyQwFP6NXTavK3kFYCAnOZMr2kkNz3lqn74BzVvjw4UNZYSgKHNrokE+DZJkT
# DATA +LL0cfxtQIJrvdt0UHAPFdxfHoEEcsCqObjhcOVW7eKCI8xzABScBpFZJQYrqpnb1a0YdRaqoIJ/KNB+SYQEGo1HpzQWj0795hLY
# DATA eC2SevS497CbtYyWovFVTlZpRp0bmyFN5vTuoJP7eMoT0f7OJX2ZGVLOrC9vUpprMgvZT6jvHg89aRNZFewAnMLdUbvF63Akfqbw
# DATA z0pSKjnxG8HMbZKyThR2QnkZrf6aOF1122BAlhAJ9FUnJbNlKylRkXWylTilLAtKqeBomW6nqIVGwgcM25sEBOaAhppo9wpe1MRd
# DATA BjyNRHt88+uocQBGPgeUoYTyMsA++dt3dxoW9CZcbK3dXKdfiDdpIkbCbwkEGZfQvYADMs9sVE5R7ub61tqNHXnloWqWQ7CYcFPD
# DATA 84orC03XBoOWMAYojzXEMQCiTMMBDLazAOQy4U8t5HEBprFwpkHDLZRrstHha74n18tkATD84M6VCUCa987hLOUlh5Qym4yHCsZd
# DATA B2OiVBrMAiRwmSDMDdGeCA0+MwL0IPvZCEI9XMDasgMTO1ZeQVaaMe/4ODMX4HiuOLhUgj4HIzXb07YnQZRL6Gk1gno/yX5RSfqq
# DATA mDdVlBAsrdCOYHI/09vyN5zgkp03v0Lfq/eDoWJWQnbKPYWRGiqLel+wTNY0y/yPzcMhHKnNTqf30PVa4Mb2Oi1gaB86s0s1lCwZ
# DATA PcHqSiZ0LIyOqMHJtTudFhrFxesU0PgKoHY8nDqWz/9v5UYjxokR9WcYRWPgUDYVpwrlvSSI2QNxfooTIGslu8kJbQfwQYLoLL7c
# DATA 7o0GB+aNmxn4TuK+NO5uvRtzkiJ0VOd8Gbfxc2InoAeYHPkGtQInoKFaRD/0FPC1Mfqw9wY9yDucxPvtbotlPrQA9/KUx53bs3Z7
# DATA Y/XG3e2dxtadO7gX0ZynmHbRWm0qRrmBKocuxagt11nq5CN2OjMz6WJ7mGDpnrG1nJ5iKKHspxnRJ++B5rP3IEv4Bar+e9EdcFWH
# DATA LIDD40GW6XzhlX6n2e1mjAEqZ/SkeRrtZwDolLXSaA1TC0rofq4QS2K8W3O/3cGAY8byJlRe5CZIxhN7H/XowKIhVsewxzuuncs0
# DATA 4zptGM3RX5ohJZhLTA61/Bhij/gbdmLiJHSzFF2HmUCuWg+9vy9VSWM2ZQUAMI/uyrD29N3lPdM1OZBKIBT9Lj+1u7Qn1w8yGoK9
# DATA 2FlrEONyZ2t9bXvG+nLcptIfgqpedCTIQdZpcmpgKq53QCqfNYY92lAy25OZgwzOL/fFdt6Y6V082iynP4WXza2CuQX/IHkD4f1z
# DATA dK1ZoogwO37KTCSJEjFuiMpus3KI2SSXlyCYyq4N4hm5Luv2Ih7D4RnYlRO158+Fv4vxSq1bYxURoffoQIi8YyKyj8kxBh2ciyOp
# DATA bU33Bm3f22wHAOb+uliskHMUrm80+6utFv+6OehhQN/moP1ASOTgLrJnnWjO+amTZqDvnV+Xs5kEnTEPGsk31aIzxHRt9ktCjOpn
# DATA A1x8MHTgrtl+JGpeFZIBp0BqYr66xGFlAV/TIzQqc4s4a2y8EZgEaA0dONwu+KMPG7wyjppAmhPZY6aTsqK6qj56T7BuWtc6np0S
# DATA mJ/AoSz+RuXc3xD1c2LqaWMnVqhByYsLBv31fP5EV1BTvBywb+FdpmHtCjRsNdTCgYTFyrY4oAWGRAmGtjhY0Nf3Yj5o49oAqBNn
# DATA LQGEI3EJZXXTOrDaOZ3TOLxNPbeSYhrVuPWkze7BcQCb3c+RGYS3djJlvviQsfPJ5Q5tzLZLKRs0knMKlKXZc6mameFoiJ1McviR
# DATA qf2F8F4rXZzKiEhehR621DN5E0bgGyGdmKRVcaZOv02mloPeDzpNEgADkqaRcU4q9s1XDckhaWnWuuQFRmDmJrMEEgmIQzduwmKh
# DATA fO0YL4m/TL2LUTQdUEw7ZFsFEauK8zabHZGarqsyvsBf5woPVSuKORxDt8EityjqHpNcST2yMh1ZsoiHGaDGlV4uTdEiSL4azulH
# DATA w4ROcpt9VDNtBycwZ41YXDgreINj1/HbFA7J7bAxZhTnxt/nlc9ilyVimgUwJp6CLGlZcRA0vlcL84aJubf0YpRblcrZu5eh/fiR
# DATA Y5BQgPB2+il6xbonpchJyUqK6tsODEUSGotXnBdJkkV/HBoBA0Y8tNStOjFCl53BSOyTEE7WN4TcSzFAYczCQhVIQcDJ58z0BaiS
# DATA omZ0mvJamvNEHLlGawWod95i1fsksGxLxfA3hpIssBsxtRoyzrKuvfAenzhu4PT04n1xbD2RkO1Gjl6EVHUHio4ElQgX8mR/BONJ
# DATA vLT4Hw2f07SSRmWuR6ZNKonDUgbUYVod0uPsEbuci1WEqsBJWW2nmNKgIXwffpbQJNdvW3ltNWktK7Y8TGB9BSFmayfhfTdA5iYc
# DATA eLCYJC2um3TOnvzg4VNQGhww5QlkWdFlK6fQbUXeGEoGBsPoacGBbIJ/WeeyNA2dEVmpRVLXJGkyzQtTRPBfojVU4x4bpB2Wwq6c
# DATA uT1dsapIzp+uw6h6bIEwQV2CKRV7OwdwvFa2DetwpzlY7x724IQDF5GUrw24pAYakjIhhmbDJvjaJGAeKkeQe0TIvyZ6Um/YBOWa
# DATA aEhzKJrBJUTrGhqbWtbS2D8d4ogtwNRBlSn4Stvoo3wzej1aXFhamZ9fwnWBnxG3LkXz8n6IBEAfWcfFLYnkxzGwMmvlqB7Lm4dZ
# DATA hKEMxhHBb6SFLYdUHtAQDVsEuO4AIf6ocICwQ/54yoIuw4beLoIy6IpVSeejR91Rp9c9+m4+LCsv+njebw7yrPDbnPYJC3GSeXG6
# DATA UIIvIb+j8hh1nHq6TtpHA8mTkRiFZveDoSFJNfhL4NuSNU/KaivA7DRwOutLaoEslyl7Iz9YXBD/cRtfffXV6zAwEeHYk+610ztq
# DATA H4hVhouFpN/o4aCNiAnt7rCHCwfjLyEi9AE0WjQjS0Vlcxa3iYKXedTKTXKAtLIeLcypzClyD/bELk/gV2//p3XZPXKaGbwXY0/b
# DATA Yo/W3U2Mkb48LI76MkPHYtDBuI+JxkFbLtSjRSdRxwDFF9IIYhUpyuCk8/LzpEItr5sDDdvVf1tIqc19IceOhhmJqnGaxpjpEqot
# DATA MmDc7eJG7fq7GvHAVH5ObEYcBC3kVrRzEpIlY6JuEwhLpAZM3OLFXZrQKrWIuyGCA/X4reH6Kb8UgXuat143VnFUoTVT1AKDzHlU
# DATA TW2kCAPM7GZYUp88bX/aa3dhPJN5Up6GhtEU3BztbVBQmkiSKR2ioABiqbWC0pg9ZDx5QVRZYwgnoZ3e7SomXnNqMmOfTYm4lQFk
# DATA D3MQTu5Dm3CHLvQuLyxAwDPwqDmHNCNcSKN3nxLBzKbVIzoh9qTRqaLpS+lzf0k74Lg9Hg3bHQAwvt8Y5c2jTM5megj2ox9YK/RC
# DATA dGml6Pg1wCbE7jg8bB9A6o4IKkYiK9isE0KxdDa0SfeD8qc8lfk4wP1KrfJ7Q+8wEPA5FqTMwibePBH7X2Pbyf++F609OuiMciwM
# DATA abZgA/UH2QMY6ag1Iq8DufdzQisATlQeIOQCFErdBU0uWzOLZ0H8aD9G4k74PLWJi/HgWCyABOff2BPo2/M30UJvcXGRTCkLvUsL
# DATA AVxiMtwRa1+09HSiMlU6vN/2O5Cix7AWNYWM2AYLDb9Wji5dvLh8qThzFdAbrGVa2q7ATD4UIzYcjLowG62CbFw0oilMTZbgh8Ll
# DATA 9LBU6mhkKijL9R2K9XGcBB7n6WF+2j1IZDkxiN2exPBSmA/iBFNuCv3TENdj6I/lsrFor/hNrp4GEFs/NvTO6BQBQihvFBCfUoz9
# DATA YJfQIPTpJq5HqBxM5wDfWTefrm+u4f1sMHDvM/fTPsGYaTBJN8GshGing2QRQptk8fvtTsconiosNIXcRPdRMpRJSAHKQxRRBkIL
# DATA wcXDdZ3AT9ropGVLT2JgsqzhH9j6YpXBEhwNXHUUN4kfhnBlsavGMnGQUTHNm/G41W4edXtiqx/khDMmC4tP0eZavLR8ZaWUcn7Z
# DATA eDQ8rFyBCABoSi7Yx0xIgZYqzKnE/aLyCZblIOFpYqQ31UELRCshbuFGb9QhzupQCL7EKgOxQB7P7IPWNzpPrKQBOIxGKjTNt9En
# DATA Z0SviW80uyh0iEOnc4obyzh7ripnB2OLCKKO0Z4tiTmDbfGlJbXQQevUyQS12aQbvFOk6yP49Rq9ZN0bfLRjLlZc3AegazPXhgHW
# DATA 2+/BqgmfbQUry3zkzSGRmrzb7OfHPXNToJZUtH/Urdv4xwSPTYXqBTTKhF8ZOqqMYGLY70WrEeMYyGVx0rwv5EU6MAFAATPrEeuG
# DATA 6R7bGa2in40EuyTqOsjafXCf4foOescZKgtl39JoS4wdhGxF97OsT6xyYOY7zVPxryDDvREio1NPCP8OFcyAAW0SV42NJzsqdXd7
# DATA e2Xy72QmbFa4aLm5dKMsqD7VGCYWCoyP/YoM9dt6i9Hl3JZFpjso68phqE2T3Nao20UeyDOe/UEhlCqwUkzAWKh+/sayEzKmiKGO
# DATA RfR31r1+WITUQZ0w0/86RlHWwRqFURm6p2yFcOnlAcabzEZrt65XTF0ua+9fzokEqnds39OzlJtWVmeMH09S8Md6JAIygZICDGc0
# DATA MwNK0U61+QwxxPDCrtRFilWOQ043bbW4zZJP9FbSil8YfFbIFrjVUH17QW+CwlH9M8I1fzzD8Gk9jjeIhpMvDFOLk8cZRNPaZx6P
# DATA ZiupoYZCAPbvMTBrnGuRudvqCzEdJSoQKEbt/BjpYNTcz4HadbKjJmZgBE97uzK9nPFAI9aqCjACcJiKnyilMcuSp9FGBpk584fo
# DATA y4PUUgj74OLhylsTTn1ll8eOEqdhGNVCjwu9WP/Fh6C3jPLPgpNr2HQ4NSzAdn2N9jJGn8MceogQ+f4U4NqwBk/uIlRGgS+V1EfO
# DATA 8xoaHHV6+0k8H5ecFQu6POCwANa3Q7nHPUdsRgn2Upcn8oly+7ABhUuTBnIi/DeCY/5ZpTIHZ4gn/rg+C22aCSpFpdWATqsM60YP
# DATA WQVHEmqRhhHVt6YpwFD0Fnb4jxPMfLQinrz46MWvpJkwmNcd1hguCnSWtgmyMwDYIUcW9yZLjsJE6Rw8i5RPQYjGTqDeaLq1yDQa
# DATA /Kf5M5XKyFkajsoDYrsT/CVDYzm3RoonimUflGGBwKsE37H2DPF0IEvBxmEwVAMQFJQr7d4oh3YZtwUlA7XKqbejKBM4+Cvomk2f
# DATA BHoe1hHTsxld7zjlOCekoCtusrhFhklbaYcJyZ2yBHYTKF0A+y9Zi0srYxQooMrJG905CREdV9I9hIcjIDjKoyfI61fkNQqW70+Y
# DATA sEqYOLF7PoVbflPNwcBoKgxMRYSoqnhWfTRoIvhN4HZF5n0Yk0woZ43GhxIO4sLdH3VbHcAlm9k10mzVK9OXfhVUIjSkhSP6O2dY
# DATA nspB+YZgxImdfSYTRz6hvCnGKQUuHOhLAANq83nPHyOiMFTzS7wnp8HA4QPgO6zoCTil6dywjGL8xMYxtxoYXmByh/JSMuiw2DXw
# DATA q0FL1ClH7PHEofqXmTLGWGPzWwW+LjqNaMyQkp3oLx9G5iJUCVV6OTLYBEptpu4CsRL1cYJPQ46kDXnqDMU0uCpH/d5DkPt6eQ4B
# DATA SsBaHTQHZJboZg+NykhIMJwuo83RfkewYMjyPDzuiS9IcVOaDpvd04h1LxB1kBoaHaqlTXCZBoArsL6Ai4wL12QskKvXzIR3rhgu
# DATA EOZrHKVjfBDT6tTZvRqjs2qo2cSf7DsPugvI2pCZOewNrTPGu6KWSww/6gbhe2W4utPYunln49aPo/foSnLu6sbGnTfu3Lp15117
# DATA SQ5DxFepTfUnnUSErhLFeJN0WuabpO9AnW9DSPpCek740GGA3ZonSf5F4UFsMO93eqcnFBGIdXIo3wRZ9qQ5uI+Cf7wlK47+3/d/
# DATA j4yIzFOrffphr0l2TWywe10GF2H4DxkfqiU+I4tYsdOsyiZmm5RVvkwzWZn8FDnC2LNB8X8kNRpnpIvTDI+lcxlyQnDDJVq0Wn3/
# DATA OzqHcXAJdLYQ5SlPmy3CxaANojeRYZqm7JF63qpYSAORJ9YzBlMJZfPwvxp6k9FDIX8D+lXh5IuV9fyf0fUMZpuQoz8gFzQ/FBQK
# DATA /y+xAgA/9ZdSujFOF/me+X03mQuCD3AyEPaiq4lb87txhG97BMlshgRn2NsL1SqOAzvb6DNIaP4FosrqgMPJHyMypga0tGdlb1L3
# DATA jXBmHM8LYAuJzNAvkGeQcyd11NeotuIOV9Q+enrVwVbGgwjmS0qJ4XzRKVtRjK/DCOCLuIPZLxEAio2TLY0koDOekqLUV5hk6n1S
# DATA +EgUt8f+dwHt7akg4HlU6TQ9NBF2df+zKPgJcAni4/wK9qUcaX9JRCyHxiFuOQSHIuQbhxA9weX0NaX+lUl/n6X+B2NaixqHWL2D
# DATA Key5Ukox81ivaPJXhD0hcbVKfl/+L0SJ/xoBjD9y4g/QC1ZU6VdIgEJ+bdDIp7Qs3VgGsTj9egbZkRB3QH4Id5p2K1SBvrYHreCm
# DATA EzcjUh/LiPOojzFWaGtkWg9bayRmtKJRO8Ibfy8Qy6URucoBCDuFXFbpN/P8YW/QSoePENDMwNgpSzicMiHYlHkUyyzMwQ8AorHj
# DATA vmziRj4/voiodod0a7RDtT0iifUYQQ/EdDG/wUb7kh1RDRRdfpjE10JFipNUKQNNXLt7VGcTWslyQ0XC7OpWKDMA6hmEdGAmNYUN
# DATA /sb6rbVtGGGP2dXdNQ6XgHUEje5opra7TMZaHg37WFEfhXkS7AB69yQ46Ogve08K4u1uK3s05cx58VEZqM4vIu2SrsgWgqaHCHkc
# DATA 75n5yHgN4/IkxAIJOmhZhISY0dLuuHrDgTu1rgWyLzjKBIwGhbcNEUZaC/UDNfmO5RA/k1EcDiou6BVHZMKhAoJutYRmUVdhsXVF
# DATA sDRir4txfowwm48t3k0vCmRmCuot2ZNcmJYNj1N5lmPNxIxZiPz6G0bOGXmeUwD+nsuHTW9dMU/kDygMx7/aqwiOtJlHgsHsHDXc
# DATA EXp2O50zyeHtAq8jpCBH2bQW/5GOZ1zz/xQAXK0xI3OUzbQmJq8LA9nVGRjvA7MuDneBeJ8IrBX6mMPx6Z3OO1iza97ZWfXAksTR
# DATA nLJQK1P27taWl+yTZeoe9mOyaP6D25knmFbEqCsBElrxtEqNBeD14xzTPct6D08rrfRQnTNtdd3rwk1udNEAOa0i72rycH8mDZZ7
# DATA VnzISTbeR+0Udi3Cl57K9D7Pn/k8o/zKD/waX6+SUYuxPSvzVWajYZ1igI/NWwZTCj1/VgZtlNLd0VvPnn9Gmn2Smp4GtXJ+Y4ER
# DATA 4vH4txn4UcKl5dUvhfhJjCflzkREDzXsj+kjMJSfcMkvVRyqlefCZ3P/aAgcT1mCeSLa9inmPIGOU9oQFiFQEtGjxAKhtOELtl9q
# DATA N4PaO8EmSPCBF79IdYZdpAOgNlR8ipFmi3kYSSvC3AsuTM29kCoHMTF516LD9gCdRY/wd7rKyag38YnSBIkdW280BA/eaJSMN0FE
# DATA b8j81Unc62cDGWZ0cNwDvUidARQBBBl5YVAW9hgUfjhodnPIz4gYfsDjVJjdxnfM34TwB2mUIZBA5kptDpCtRpeRCgesV0yIKQIh
# DATA RgQl+H1EMMRE3GJMt5EfV2grcdLV9uGpccMiWYDj591kEHTvPjeemjbqH8lkfYD92R5WjEyvkKAEtOrGLQmiXDEySoKxyvCawA+y
# DATA 6tS5LV2xTB+LAbvyqJpouOFDFW6AOVgFj7nx4YeyH/TUGowhQAiqudSgOHreZbJEUjFKZ4jgKqtUZLzu1aICMqCysIB0QZr4GS0z
# DATA msvZ4cWLv6EPoolfUThtxY09QYDEwuc08cXPeWFRlpyJbQEQ+HxCTQN2cIIgyMFRXgel+sS+iZU2qWEUnqpno7CksacrVrR2QXm9
# DATA b9haVo+ntBRXoXitgvgr4sUmWtXqMS7qBiXWnPhJxInt/eV1AL5k5YRQZfSyK0q/tmd0UZeZ8SucAUNVgJngrk58j8EyvVcpi9yk
# DATA zxKltKek8Ftu9ZhtaDJRCJDqGSffepV222yttDlar8mLC1O3Ph5qepZlXsFYZs215peeTp/bc400JHQpfirTkJdMT3kui3+gtJFC
# DATA Ga5SxQdouEUi8AVOD/gSIXU6scQK5cNJBmu8JkOD2SqFNwE2EGLlMMdryVEJGa8pI5YL6oufWocmA1yrnyNYAiW54c6hjK2MR8Ik
# DATA SSO2BJtl+HOUnESamHVT5lM3GViSXZIYAWVUCvLYQMA0u0OoyWgolzrpp+CzJQF4w5NoMHF6EsE5mpyZ8UniTubkKvmor9njII2M
# DATA bl3lyJvzGVpssBo1f2l5NbpI9GGQGbdp7nwbpixI2AwqMsBzmA2JC/G+NOiUIAWrt27ZCF2WGVFm8UKBlPA3zMd9DTiGTvBWQm85
# DATA cLBdYMiovTqXJrc/mI/Dium3GqHgnnUvguD4lIGsBRBcmIIMejeply3CUGNchNlGExwcQpnNZqQG9iRaY8d78lSsCIy84FK0u7q9
# DATA ePLiNOUOPbx0owEPM4qHSDVSxcT6XOHgXIudQTSK4LeYO2sIboPe5xslJrZOE2ccWqOI9P6EBkzuZkjgMc6UQFDGOYnGRNHJEL+5
# DATA mBnJIYvZ3T7PJNqyopHcMRcfGzb4QYOP5Dx0CPpUEy/4FX06Tk9ho2uS063IBd+gtZ6UZulUSDY31mghpPfELup1eL6DxxHBzb0C
# DATA Dxr8wDqRJ0xq0RhPboQr9Zs2HRIXrGachw4ExHOXxkjPj6INbJIEYrsQzYOrm23l4R3+nPJoZXRE0lqXHWuRpjP6NR1zY7/KS9FP
# DATA f6YbgtJsKUDAWO5shBaQCShtkQzPaX1S18rRtB44brjkitzu9kdDC70G/X5q2uQJwh+5wNYsb0N8GOYpKS5NE9cJ1BcjMYxsUkXL
# DATA bJKayEptjaVmWkEzbdmJn+PdO9tydUWOadu0UKnl71tqgJVvA4sazcDJKBtbkNs1xaoOCIJTBsrWYBpzgfcbdP9cJEUpbGuTVo8s
# DATA lUzjFowMN0EyKlMKwOKe0ldPSzq5hVy6waUntdSnIXjBb05pltZqu1xYGfIsIBqSLBJamucdQU5n5rZZHdd4KQ9rufK9TDMTaUNQ
# DATA Sg5I71fDCWBAABIdvxp2fwPeX9nwjM+aiNZ7swnLhceisi1MXCK0c0WxZNLOVHwv5TCiCwJ398cWFFFT1ouvuKq5Uoay6Ph5hcKf
# DATA tJpYOk8DpD1jxjbIHLDfdjOmzpX1ralTpojnDDqDqZ9Gph8+WezoTFGYKjWJ4leMFEMT28AJrfQcTGPY2ieY+TY/1XgA4ndKPlxd
# DATA kB+SBSODQwPpa6Nh7DGO6C15daqkRzYmaJXytE1wMDCCamaBRoZg6C/QkRLT6PqxcqohKbsf4EXSL8tMf9ZiU6/pplJoqo3sc9V4
# DATA rkLQLl50yaEoY/n64UWD6GLikwM7+5QixaH8UVqVr2H7pywRsoH6p4sky/g8mem4VWnrzKNkInmjHGtGf6yCRSQgkLQ48MD8jJ2/
# DATA vkywqOqj3Z75LDC4wYkwb1pZv1z9719yQtlVrAHQ2iaEIFNiuCnVzHAKX325M1Dayy2G2Uvr4zEfM7MlUomo7F8VzI8Se2rs53/U
# DATA PtPoKMnZs8Ex8tnkPAweqLiiD9MklbjmaT05ZWiIeHhlzRyj1gvB5KLyLVhaNcpyrqm/X4q2oMrk2ADv3cR8VAppbGtRuy9GGKwB
# DATA abuvuFql4YGl1j4YmsgFRYOEaKhzbvCJp+aWVe8VgB3ji2VM++LneikKQ3GZC7E/HpC2+wFI2RSaMgnJmmowQliKRTn0+jiHDcrJ
# DATA tyhtYTVH4ROTybBm0NCxP2VsOzfReYIZA7ncqsdBG5VM54bn5sR3G7iUGg3sfqMBi7TR4AGwYsfIJ2jOgGzyQYEAuwkxfWqTmA65
# DATA x//1xa/E5v2E4i8KHMymRiPg5wR9wYTMwM4Q4IEBuYQARtun+TA7WaNk6GYnkndgVWDry9Hb2Sn/Aqhy/nlnm38gWszfbt/ZuIlw
# DATA UHi3ZMZFrqNqBlM/tbsHnVFLovFhPqe8FnUR/QH7Hw2ynxL4DcWDYWjoqNOJ4APpdzx8afT8Dzpq9MXHBB3DUB4qeKVso8l8RFG3
# DATA Bl2mOBY76dmLjwD17Fyz8d/+67//pP8JQrTfAeZCUJq0f/qdfAOwLS6trOBf8Z/7d+HS8rL6jfcXFxcWV/5btPDXGIARhMGIz/8n
# DATA nf9XX30VaI04QMgALwN0MSBW5tcjvWQboD8HWSdr5gBWRnHgi+lS+tpSOje3cwye9mZBTJUZDY/FUYqgkBzGhVC+7SNIK3KcdfoY
# DATA LXYMFBbgRsXT3ujoeA4LKZkr2rmxWSEs5MOsCVhjaPyGSHbdRlAsw93j5oNMtC6D+A+wNbdS0bZsgEHyLcF17AO3AXh53Z5yIDgw
# DATA z1EEXn6UHYwIvwPw74DpJizSOcDDnnZqeyQ23pnWn2NxbpuNjv9KRNmKojv4af7vsP8vX7q46O7/pYXl/9r/f43/4lGesQwSX52b
# DATA ExshH0Zn0eagnZ80b3TaqJOgq2iMYUe4rZP4h328WT3AMnHpKr/704dDsxhwbA+zfbLClNQXtm/c2cQEZ3cwmSbiMf99luxScrIc
# DATA d05Novq7Xtt5DaAbBf/OoRMyp5kXucLP8xp7lBcXAGlIVLMHLTwcdQlgZ5CNcjgdk0HvYYlTscnU372H0d/8DfxJOVOdhWhgfghj
# DATA U2JRWqu64LXsUV8M0OoQX+0C2/nee5H14HXMxnsTpJpSyXs/PxByU54KunoEEAGiEhpTeee99yyxZaZ3LkSLsldclJno3I4vq1Ee
# DATA HKtRXBOw16cJvh3VXw9WhdclMdLjubkmYGBEasSFJP2gDeJaQqurjAllZDpWOQeg2Hyl+pPdhcprzcrh3tmVcUX9XhlXVtTFsnhw
# DATA 5bXm/p51R/5eXBp/v5oOs3yYwFdg/CHrijFwkO2kdyiTwb5CikBIvxJDYbotx+4H0fJSCVCAxcqAeWOI1vUu6jbkOUUHjHivJTZN
# DATA uwmZ4a5KTEyxbjjP+MSVZJaX/qcgeIKbX0TDljb77R3YcXkKyHV3u+2fjYRoHD2Ec7Amtjf2dxyN+ePVarSV5SPxbUx2GDXxwK6g
# DATA 2CqR88rSnQY+h2v0VGZbg/wR0J0eII4Osge9Az5HD6NB++h4mKdq2lSDxTJ7Re0vebckZxgH3x1Kdt2LkJZEB8fN7lHWuioNusgN
# DATA qLxNFiwCedRTVylRUEdMJ9Re1yMoJrRgCBERHYYPaFHNaCGtTZizciR3bU1vWvgn7fYeJhDbs7gQzUfLly6Kf69cWsFzDrxhcWvU
# DATA ot00TWkDcVidNTc7wEL1Oq3oaNAU3SER9qA3ED3v9yD/CeQiBqzEkWCbxDwgOrjCVEzF3AJLIWvrURLlJqye5oGCVkT8aGuSgQdr
# DATA 4zod0lRjH5kNCk2o/D0T8TDGkWaiYPSlXofW7hmM+biMM3HGo2cM3nhsTTMTa3EkpcBxJmc8ZeLMG8C01ZDwAjJRB0ILVzfXjSiz
# DATA dlNM5m2wzBx2er0BElBaCq1VTNkEON+YKHsRJ1O9KJpTQOGvRWeAS9kETX8NgNyzcSQWlCjofUm+7H9oXIrGZcMFFohQWezpZueo
# DATA Jzbs8YnoyVvb4HuCa2gCkX2jN1gnshQkt2Wd196kvN5NuaEOOs32SX7VhCgXzaK7gPQrZoH8G3QV+lNnqvmwHbgDe6IDYiscAEyc
# DATA qKo6H61GrfbhISEgo+0BkW4FybkvVrwmq5CwKRdkDPaiXMJpNF+NxpZ1jNsmli79QiM8neWwFuABHwH8HOlm3TwHjBMQ99e3eSoZ
# DATA H7X2i6b/E3eOSfol5Ye6amZv1I4xx8VifEoq3ZZ3OBv1qDNa1zb2d+KU8x1XKzUA2ceU0qxiVrXWSEyNINISsrs5OHpAOarrgPAv
# DATA x4fGhWoHuESxbwQbcmYvysBI9oizBLz9EaSISIjnvZZSVe+QFvlaSuzutTTvd0CuS2NAqY6uXYOkX6/Xo8uwxz31ueBi+0PI8wzr
# DATA MVG8MeJrNfv9KponqIt5VTLW/FKlfxSXUmrN5lEpOQv6hIpOdAlgcBsXZk2NkzgI05urO6vXV7fXGne3bpWFhP+oFi2Vp9SzQ6Dd
# DATA t9sdwRvXBOlpLADUcrvVyZxHy/TIq28MVCk/OM5OmtRz8fWkqFmlNM8ADXizOWiKJUWQBviumFoxvDHG0h4ATbO/BBQUkoCJ1S64
# DATA gQDUCH7alGcSnmtzqUoaYwO3uRzITXZOEgxPG8hM+++J0QEWCVgRIm+R2a/Y3xClhO9NIsTmOGmHhe2717dvbK1v7qzf2Wjs3Hl7
# DATA baNx9+76Tbv46uYmOzWUvaQIE6rbWrsrmoyVamVxChxFQhyX2EdONgeya9BTDl82XsUhlRsQt5mgrmlGQ1kEe/z8M7iFGIrgb6Bw
# DATA KH5pIM+g8fELzOaskR08lIqwhv23z3+P9sswPqOLKZRizJUcu0ft4Q10CIgWxbFk9JSx+rivTIi/j852uJ0SknZoh8PR3qM0ZGd6
# DATA CZRDq6Es5eTx1bm/gv6noXf/t6oKnqz/Wbx4acXV/y4vXf4v/c9fS/+7iXyUnnvpEYyZYEDNKvYtShSe+sSSsrKWkMAwXSBbzIBS
# DATA XlqRV6AIkr97+RxitYPfU6e9L01s4HEhiwwy+QtMpeq3Stkh7wyzkz7Id1ThaCCOpH0KeZS1gnsLHNZzqmqKYGCgBXI/Q89f9M4m
# DATA De5haxYAUIn3qa83rt+6c+Ptks6ACDifLUp/2ILoe057RTkQDRstIaYjKijgpdNzJ5mSgQoIhdLtxvr21tqbiYm5bYFwy0yjkEIn
# DATA lFNGG16TeH3jndVb6zf5VAGkChuFygGjJfAx+SFgixn0/mwBh0oc4Jm4m5TGQVTwhcuXS9NapFvSuA2n1fW1xubW+jurO2sWdD0e
# DATA TTygOmXQRTdlkHIunLOc3mnm8V8rYxXe4SUSLGylgjHcK/ApunXgVHTUC/5ETJkEmfOClmvquVJyo+UyJt8kAtmVsr/yBypsri4p
# DATA W0whhZyPgXsgr6ETSwsrVzBs9949TH9kloUAyt6glRyUQB+2DLf4UnDpi0uXKXLQfKs0y3BQZC9yU1iavWjM5FgY3McNAYkAY4p9
# DATA JxI5mISe5EI4oUTpIrCZ2Wp4NJOz+Xl25JARpxj94UcVj72dq6uTudPPn64mPFqC8qzekmO1sfrO6vqt1evWNpbBzRQwa351g55s
# DATA Z0NQ4OTm9zeciGi3NgXkj+TBBGxUn4Ouwz0mEUl83MtRIb8/aLcwjD/ugmtlyULpx2+QQtRtrbhLDruQXgJ2NSTKdkdati+U5Sbe
# DATA Xa38XbPy94A6r3820sqeoF9ioY5jUuyda9A56rxg8PXyjGIIxK5VEZldYUQqUE5eouiQJi9M5z81GDxBwO9v3tlCF2YCYFCOqaYX
# DATA lvF99ROynGA7zH1MwbEYK85tlI+wLnGeiirkqapJg9yG4kmKkps536IyBPLB0HRFZqAoLAUcA3EPrqVuTl5LLE95/bNRRpmL4OJw
# DATA 0DxC5kMVFkeu+ipiWNPX8CEc/oI2LLwMybE79kpd9kVFYfNqm1T3Wzs7m9tc89baf7+7vrV2M7ZOHaWzHehlXZZVC0q/uXXn+hqQ
# DATA McFmkd5CpngWwsTqaHjcG7BMWovi60KgFmQGwdtc8e/d1XfWGqub63TSCPECncWDpdRIMGDouwAYqlYwKaa4FbvxjypCennYHLSy
# DATA FvxCl7hY7Kd0QfzfYnw1XHJz0BPUei9SowrSkqO1hKWODBp8j/re3McZRQl9FX7fIHCxDkSal1Vmxpw0qABXQAIavpfiv1DuCmhV
# DATA hUQuVUOsWkPlep4p/dphBoRjyhgxwLMgn9xRgJsnb+5ajKKvWJSgi252atQMuiAtHBq25IfT3n1pT+L1Q/ExzQNoAOkVQO0KTF59
# DATA AeBJRt37eX13Dx4AGaZmJ9QdfIoWGVn9fq91KgYTXr9Qx8dsyrraPkzg7usr85iBBv4pnVmDdjXQLlmxaNmY2pL2IWXo9REobFPg
# DATA zxO8L4ThsRpmdL2ro8cd5aXm4uLpgeCDqaJSOuyRXgu5OcHM6eEiP9j33pOaWrx+pV6Pe2hZRksdFUrVlDql1QPjteDQG12cU3vW
# DATA rkI8GEvs/ujsoCP2oFx8uB6h7+O5BBd3Uqq/rhazNHbXadqQsleb/XaVjOFVZQwvXRUdT7j98q50c4UesGq6FOiAwom5Kj/LBnD/
# DATA q0WmcuNdUX1eXx0MmqdpO8e/jEaQl65Jwzr/TfmveFc0/hX7JainFGqu+UnxGpTbXdi7RhrxmVtcjS9gmGZ2d2v9hgy0kJWxdl0Q
# DATA nFJSUiorMS+uvsrQJZG/pwHtotDEHwN4oNJOQamvya2T4OE/pbtBzRQeDuVIlEFAQsiIQnmYSBemP4C46SZCK6Z7cnRfYshctVV9
# DATA 8SpQGfRfQpFBFNjPEo7y0HIACzB86Ai6QmHYZelgxSxRsQTlCxn8DVPCwFuTDsvN1TfXGuu34V+fn0LRWor+6U4Ggn1zcHpThs0k
# DATA BDAC6WFlJkNcEdjlCongh72OINBWRgMZvkWPShwWLlViEHGmG8yMGalAEXA+DpwHdZN9Ih1p4PzFUpYaNcSyJzwTVuKnl2HcvYQk
# DATA aAsLVF4si5D473LZ/NNg/akg161zd4aSHeHi0hlI9xBeKzvABM4Q7Vdh4Hd0Oe8+KKmVuQtV7kmoPygO/yKr5GDEeFEJBGvRy1GF
# DATA YPVECDRiYgeJ6oiWVkqzNZ7R5SsVAs6sVPpC+kBRJ2NgTRMAj1pRDPhRNAZ4X0woLrBYDwJvueBYSL975VZvOuAbWXG31U/X0b5o
# DATA y8KqX71xY217u/GG2LHA3lJWRpTTieyAnlCj1mBulCLiw18UJGuLzlrxvqDHWQt07A9AopdjQtrHq1F+3ByQ90dECWIEBTo1st4C
# DATA 9TOc+ilFFkgQczo3ZhhOinPO2fBRHDggmO/Q5o9rRs/iwL4XBbDD4zmZ6wXq0o0CkoN5vvJERpdRM0z0ZHyX+00QVhL7IlhRb3gM
# DATA cPgF9dgZr1iWL0f4kk6qYw5MCjVBNgIp5L+i0qjKsbIAObAVDI5H8CVnMU6VGIyz8VieINShmpO2dDc2oWlAYDibn5ekWGISmLIy
# DATA Z6qUqXzUq6BpmJ+n6RsHhGVj6DSynVkxwXWcxegwJZouF3QMfRfX8GdcjrxlU+Y1o49KV24U98xW8/MGpYybvgXFeSn1ELchvPnu
# DATA xvbdTVAPKFnT1wRBniQTKEyB4JUtBDyMHQwpe8oaiFu+ai4LP/iMkiHB0UDcM/UUtDqoKZTbH+Fq9QEOiK6WlgcaZOqZ1KFkfFE+
# DATA 3IWQOPllfVjRfasBr9Qd+jPjcN+4s/HGrfUbO4FhNkcXo/7OxNk2BEVHR6wVypJNn6/Jd4xxbw6HTaBeAEnhrwxEOY9lukE7P7Ex
# DATA DrISHgK7Z/Kh387xpKA+o2HgQJtAzSjoiXfzZHdefxMGuVTydrPqAobOcWnLYQThbog+7FlZzpDgJ/ikLH0AOYqyNmdTL7U4KWEV
# DATA r0yDtoi5gASWaK9K9y+tsOUA39uNKdIBUpk5FgXC7yfvQ1Sa8QtEE/YKeEVqE3yzLF/Avb3nVccZU/9q/v8cIfuthwFNtv8uLa1c
# DATA XnHsv0sr/+X//1ez/26fdg+E7N0FYyEEp5Cnje153Bu0j9qYzLZpZpUhFzwNfY/8FTJ8mMvn0dCw7vIdzkoqjbGHB91hR14ApKJ4
# DATA Q16qyOlv1YYMAv/LWIvfXvsxKCi3715vbN69Lgh94+ad26vrG/Hc6vb2+psbt9c2djDyARkRSA0ziH+SXKuRu8dudG+4d6F0zXsd
# DATA H8zX0/nvx0DH0ttg0TvoNPM8uonbkY4afeqopABiXIggdnuDE3BGYopVaOvjw9cUw4k0spWP3o5ejy4uLpFfJTtlQYree/m9e//H
# DATA te/de7SwULn3aPHw3qPLh3sxkzDPimc2PaaONli1zsejY0ZgGm3YI+iOb4wwYsgLlfIz2hIYOIXMBSCilKOVleWgeeL8HYQ3qYeq
# DATA kpT0UEncbnWbsTpPSmkHUrWyadqSzi3wAP6ZQHVWBLVeHAYWDawP/9ietfWgEoA1gd8Cq+9FtObGaSwHDPsnbsFf0bEWZRIDl0jI
# DATA CojZkPUvNPg5mcBARd3pJE4uaLFjFh5Jb9gL78EvsW9igH0aDEssSgxUCwxHTK92xCLxv7DLdj/xJf6JVr9Li2P5pHRtpu+9xKrn
# DATA fJ7SVrVbqyzuyWVMyd3kQKLlCle/fCbnpSNdVWBaVhZoWtJYCldwTSKgzhNm9b/KHV+t/J3obNr4h8reBXGr6t4rzdOwQwq38/eU
# DATA GThcJWQUMRxupEtNn4JGLL7NTHmKHzepWSClKcuWGp0FCAHcmaXNQjpafQNE9p234sD2+zbcgHiPAkjNRm/4BqDZOFsVvGt4JGoh
# DATA B1bl5KD68p36FyXndzBaWFqJ5umP8bQLcFMwG4t+EmNd6vy+Q0tLQcFstvnFbIvNYdP1GTK6cCFaLJmbDYqX7G6+3Nri+YT6xGb4
# DATA ocMRwebogP6QPFPs7SB9VVIV8AyE9X48xVvt3S25KG9sra3uTFuxZSlzFK2v5oWC9RVwSytcbGop/WWz6KmxkZeEGJqD+/zNMt+D
# DATA vjXWfiS6a1xvXPdUotfh3Xb3aP2Os0UL2nd38+bqzlrj+t3tH1uaTvnKaTvrtJju8Wybcyu9khDWBFyS8gQX40THJLU0CfdGJz3D
# DATA HDgEpk66EoSZ14UK8sEVD/vGnZ3G7dWN1TeV6kjpCyck/DbJtU4p79Fs/cgi3PoLVpkwfN15VgzwX5gvPAR9SbOBGFpGGRtebM4k
# DATA j6aCCSpmPCXJdSxGP6gj6cCHJbhavFTEnjh1MYMOh3eAcaEDGh2VFsuLS1eUo5LteYWfDX3Q+Bj3t6jp/Bgbf+Ul14tM0n6mp1Xm
# DATA +qsRI+A/MNgChP4bz2nwPKxrrLO9YxMpKyM21mR/kWya1VMZ9xBQ7MgEwqLQ+Y2NiofC/9feuza3dZ3pgv2Zv2JbjmcDEgBedHEC
# DATA B+1QFCyzI5E8JJXEDaJRILFJIgYBBBuQxMicip3T0+lKKqnTNR+mTlV3V89MzWfFsRPHjp2/QP2jWe9l3dfe2KRodzpH7I4FbKy9
# DATA 7utd7/V5PZOKaUl5NOyHQIry53Bt8+HW5o6jtg1QFl+6C+a7LwfVfRdsXrNDsJwtmCzQ1+E1Zk+R/pG+L7imBLU5g9kqgpYXHBFu
# DATA cddmiTcOlQsZFJ0Ul1bWenQLMjJXyB/IVtpqh5qyvGa5niCOmttSS32x64VJIRQQdL/z8rybdQX2cwnfbRH4eNtR9+JvUt2NYgQ+
# DATA 8a08tKayibY8EfKBxQhRfnrBCd1cuRw9kAyQhrdk6smTybtIWgpFH1Dap8Om1Bp4cvupA87mMstINXH+UTetlTQYGInGXfSccZS6
# DATA ZesC40qyW5EwfFywJeQ58CphKbEhqNlyubXctpzPJc5eqw7CH3gqXhPlrsXXjH30k9kIWQMquGRmq+nJxziQEpasSJaVtOv9gXoV
# DATA yguGtq66wK7SEK24xOqV2CQr8Nt3IxQrS1iTFCPhi5k0PH49LhcmLLZwaM4cdXO5LtptBxQWshgoo3BSxT2IurTXpfIJIxrxt8Zy
# DATA GSffmGvTSYu3lUxAUpq3DbWnC/ZAb0c6M/7V1bbX19+j0hBa4T2caZIw8r1L4Uh6VHkn2O8fCSwyP67VOl9lur4a2SM9VOB8gk0y
# DATA JeRdN5zqQwbYHHpu+JXYplm/pcMItK+ogIY260E3CTkPVKYl3mhrTyUzMZB1v8u3XCXqwgWvdd6KsjHSJqJegznnowT1gazjrnFG
# DATA iPJCeF9wmmlrexitUXUSHEHlnZAKRkCc2I9BV4s5x5w2cXvUqAqiB5KiSshLogv78Uk/TdHfxzpMz2IcrGDheNBCUKHQRfGIe3ac
# DATA PJUNyISlVL7fO5PnUNsdOGyFMD0aGALASFogCbGsgYKTlha0jOoLzZasknG6OaxAiWQ69wohmzUuQChM+kmD8M++MYHUgqdzMZk5
# DATA rMQwV6fJlB+imCSXAJ2kxgh5si3X4CykbaF3W37pNlRHHWrpdWwX5xjfXd243wwRdn2iZOPUZ8oM5jzzd5/F7p6MeoAr19P8/6XJ
# DATA aR4pddIZMju7kOUYk0McL8nVGp2Vbwc30lxO90JE2mWF82hxiB5L2TGDpc7uevZNmT2W2ng0Lonm3VAhj2sOevv59eFFIfmQzPIq
# DATA G57rgESVeO+xTwEKjL3ZyThVLm/JMAVnom560O+T4ruCuemH08aKzAJewG2RG0BiDvO/H8eeg0LoIsUz8JotSRD3ohg9g1Vm+x80
# DATA lrGMmbuPO2hWNtvHoByszVt7OvVOcdhmYkoayvDHby/k7SRFRy41IO43/KPCcMAll5dG/ON1KrRq4MYFVagb+TWSmP1GJW1TsrP1
# DATA nivxy9JFLhaVRUwqFOlBusj6QSFDhtKKVGFgYCZH5/hbpTLc5lZHqB5bc0fPXk6ly/VSBghQETeWRm8C7AhlvUhJI5ThWKNzeZ10
# DATA h/1D4EI4y5f2MGxZ3Qsm7pJJmfAhHMynuPScFgzTSJp6kOC95fjx6mRgDidmVFQ2WaZCjZx5DDv2tqKuuWQ4O0Gw05LcNHrq2k4W
# DATA sim6QBuKD1+7rhso6Uu3HG4owLIa2ydkAsSVhX1kjDt8QC/CixiNZsxnRhvhnVUK7wkGP+faPY3CQn7tejLnv8lLJTPP2XpLacTo
# DATA pkkTP0IcoLeGcndMwA09FXwz13nRpSJUJoNy1bN4BWfm8y96tOXOhqTqX7j4xR6a28KLo42rBlFVYsB1S17460BNt/z/TvpHjO93
# DATA pS6A+f5/N5dvvnnbxX9ZXrn9yv/vm/h7/bXFWTpZ3O8PFyFoYnw6PR4Nb0KU2OZ4WhVkgvPZQuhod6jhMj1cUgs6ErA4Ha9Adqfr
# DATA To7Q325BeQWOT8kbDzQZcHKlJ578ToG8PwVp8KXdAD34GMjqIJFkwMtvvl+g6UW4cOnkXUEoml5CUypuNB3jT5Ru0N0XZM9HQlhj
# DATA AGStSnuAJa2YL9NqSxUpq3GNApakVChT2dTAK1ssZEe8SkALErAMfi1cjfGqloXnvCpDJfSrni3Z1EFzfL8xxAYE/VtgJMfdCeKR
# DATA rCg8EnxiQpKIB3An6pRtUqSVQ7Yl3Gx7gEJvMLMEWQmCeDiubXc+HgW3Xc5uXBqcCi4ySaRkdWI4DbZbVOypVzZhNgCJbzSZ0oRN
# DATA z3NmRdp9DgxlWsNQq3GXGirRGQ+2wf9WQjF3yjjfYHUcBlM9EiezAafQlGDKEidHhtN0B33BJqX6oLlBZylHVGLg5aXBUuixiqWV
# DATA 4RQvdZylFhaTMKGuWvqPUkImGe2gZZ3rJTkaRgyhwUtjJ8RCOSXubewAyIpRxMfDycNiqcwf2bvsFMuZFzWU7AXoA73VVtK/VC1T
# DATA WjpyWrecoi2p5ipckDNBT545oCdn3yzoSQFHQnpW0l2v2M7KvKkq2lUaTIK3bt10BtzQftc4Vd9eKmdbT1RWpwxqQetHOf+mI8rS
# DATA XML/GlsKFGaPxQwAobZPa4XDuPNxcyrB37EV6jmHOzTsjWQfkVDAJ25KRTpl0ESGpVobhzjiohE9s9oTncPoNDrXHOwmw2w5+EC0
# DATA +M725sZup7lxTz5jE+9j7CekuD9zezTkJr0+KRsZsHQdI0oQ7Q+XJ4MLTtBhmvB8X4KiAtq84MwwKL9k9ZOaeT26hyRDYqKl7PvV
# DATA PZiM0jTCDAUq2FuFsE1HCHh+gL6VmMeSK/sxwPDDT/IVjrUlDALxnIJg9hNgfMmXs0f46N2T/f7RbDRLOS6Xo2hT9mSGt6SG0pwM
# DATA CJDHH7C88azB+5EC3sPCMUPyl4xY/JJRz4XXLOsP+4e7qUVODO7FynHG8lIlm4nuVGDdQlYWFXisD7zcy2p2cw7WYRiVwHa9VqNg
# DATA GuqOhKlPOCbUU3/rUyaWSyFfqUaAdAFo1uNs7K4g6VYH0xoje5ZKOPXUo5SpQSobZJMmvP8OpAGw/O7FaZkNploJmCYErCi6qY3U
# DATA Gr2OzGjciplsEHBBCzA265iN0eI6v4dg2qqq0ZMhGvywytqEC9XJpWapTTkxjw8mtf5ocTCagh/1og4X9uBgLCcXYxJoK0Nbc1Z2
# DATA kggGpM9ylN2pRepUdVl5/tTtsaAmTb2uWAS/k1bIs//z2fzdB5UXvz/RbUx/cfXMeonn7vtpcgIOaiEZ1okgL3ngAxKPQMqN6oEK
# DATA nKdAcmjDNw7LX2AhoQWeXtjArpshqE57PbwUnVMGm1+qVaE2y+OBvTGoFEYzNwaC/vS62HBdjiin+2XlBU5QIRBsLNhuyAmK3EjD
# DATA wN0QX90zKR6VWteNl9pkCGtQ7PhBdwxZxDqj2XQ8kw+nhDvVWP72kiKaPE4aFihC9QQZaVg5xp/YX0umgKYNWxvsYZmDKYrHKEUy
# DATA RiZ8nCH/y0Ao6XREXxEORYKhIMTLGdhdGDrF8DalxDPo+4W9pkyWGO9kAPEk3ZSA+0t2wqMY8rvNDo4jQ2KA5Jkvfnb+MeAkRedf
# DATA vfjoxYeYcRMSdH784ueQPzM6/1hm34wdqHlwoX9/KEhFdDjo4ogZwelDzHrMXAe/LKGfEJjpE2z29+efAXwTteIk7fTbgkwh4H4z
# DATA AtiTYT/pYYMGPFR0/gfx/p8xFeg/A4i5X8dad8gQowBiJHkc7mivm5ygeSzmBwhnZeJPfRqqk2lEl12dDFUPvv85pon+GSYp/QjQ
# DATA rsTMhHOjih8CE112VlbtRrTLwmakDIW0/8mQQTtAbEv6SYnD/aHcRPIRbDSG4zLBt+QEfJbV1V9H5tY5fx67+VSlQOFn5C0dxuf/
# DATA k7Jli+n45Py5bK30TB25szJvlz8gwhd07BeYVfs5AONXqFefRM+843tWh4cw/rNaZKbsZkB7sat/KSqElwEZDJLDvvjIdsbVh0sQ
# DATA C02l0EkECE6JMHpQxWK6ZnmxID6kjOOsFQoKAUOvr8HD+nS57vDg2JYYebZhdUswvc8xwy5kIf/dfHS0jI1uqdBarr/M2OqSjHu2
# DATA qSPpwTBoDefCDiApt81ZUEWlDk2GNsIPpbJlqvPUa/bw/y8rRfAfFQV6qYng3aEgrSqRHA6jWdG5r7IKJ6j3dG5Fh5QYlehNQwp0
# DATA rYcV1x1kNMfpQKAnOR0EcTlBV9ZWXD3kN+G3crstsULYekFxSh2yBjI0FioL+REZeDvkhagyhnOu09D9LBobJMm4Qcjc8FGjWJmH
# DATA RBseQlkWIJJOf1vIBKrWveeDRLwWhymZlT+UFjwdr+SHaMEJ8w4rck9cVq2YLqke1S2Oz93jucFTmDql4ROX8kJWkI3NLdGGYQi0
# DATA +DptScl8VKvDURVVA2NMV6CeAUQY0iHM50qPD8E1Ee8s9hCBFQa2yzVWOGzcguObZ7lmO6E3KOtkntl/ESf1t3w46ZK0T2sgoUkR
# DATA hmXBxMRHKqq3eblGuQ7gNrXR8OdBzFtesWCxq/XEjocP7NVWdlXmAQA1/ti2irZiPI3kSQefrF/R1S/en/UHwPxodz/99gXhwGwN
# DATA ngsINh+iTTdMWmrZplPxwFLaQ839UU2JdVKFXYVsY6L+gBR4tmC5b+FCGjSq7HtuIbwl6Kal2RQzD0rLaW02PcAlP4QnpfiN9944
# DATA eaO3+8a7bzx8Y+fvybct6PXVqn+bFU0XcM1CxIdIeoSBQxZFoeJZo3lklwqaPWIwjCDW4JxUIgtavy4PIUQlm8Gc9UhttbMF3yME
# DATA O1dRPSgv5DmSUb9p60tnsmJvSnOF/S59Y3ontTbWTKmnxmzZbRjJ88zD96SbdiYEzykq1Cowietp5EpQgnkHQxUcIktSXLXaJQGt
# DATA Wv3JrI/pc9V8S2LpBjWZ9WrCpzsQIOwWYqaWHM2aDOJsalTs8VoIo5mwpRyQwdaJ4WMCEdM+5UYSCd1/5cbeqxgpDwxcWMnkeqeU
# DATA zf0mviVrDTp1x3nZ7IwJOetjZZrdcdAyM/wiMzaM7Ualq82yngTwYUMmEMdhVdbqKmKCBLwVrLFtxhL0xHSPB90DQcQAMCn+1rcc
# DATA b79CY8/ompn/ygRHDsw56VIVNjKvq6GgqWerejSjQXYaWvn6XLdWY64cuqIqCWCYeEdtDifvqbIy+PSAEk+z4TpJaHsu3ybpi5wa
# DATA bx5gBP1phzstKbixtDRFPudeDq2sCR/ozBsaNkSpx0E2tWIz5diNsifkqYpej3amo/EYUdKOJBJtSo9q0WokiRcm0uqnos+cXRYt
# DATA S0IWjxC0VrpTiRl8iibge3dr3tpSp5XGDfneXiIpufgieagADPF1sTOqPQogNokq6llb9Dp63IAA518C5nE3Xvf9Tjuoq4Ggn9Kd
# DATA pXI4YDtwK6mhXfJespq40qvIvfJoxp754VfHSXeA0dv5t9S7WMx8AkVmadidudiNR4ZE7gCoa4luxfTk1LUnZNWfZb5Bh20y+QBe
# DATA XPa14V0YmsHGOpCqznfqZeHpX5VmFcQg1q0iuD4oOb4E5R5pv75iGesPqNorlE9yjsokDtsq98XRfT+0THLtG+JsDuWsY0Be7vrJ
# DATA lScVe0/IbaQsF3Sol7VoziT9x1xxUucmePEL0DVGpmb0/PMXP4/OfwcyJz7iXATBGUAFSGmlCNp6QHX1EWqNvzj/CrSVoDj+E6iM
# DATA v0J1+Sc8gN9caGUyNBMFyHf4Du4MuqeQwYOUM1evU2HKcf26lC30Ff0OB66EhnRmMzU+62BqvfCz5ZeTEScgq2AoWnXt0iVb/ErV
# DATA qLx20I4jbvwn3ljk7U+KQhAtSwpya5Ji5iDprFxbnRzNgJxt4S8laeQUY290OuLa6HTKxptgYux0+ZVSrLT8BPMP6pAGbJP0YMSJ
# DATA AFLBrkiLGeorJR9BWs9k0CMtJ4VtEfvEZln4RlY/srGx5ouwbtAcJ+3sSGJjFeBUBREFvsqcMGh5RrYJ7XOYgGU2GZgav+Dwqqg4
# DATA wF7mTEK1imEzEP13Ok4aKmEYGhQb8h38B95KtVQJ32qGcVJQUjV3WTwzvYPTUjHdIywKgIXI6Uvc5g53hz8a1m/bbwJ3tBSjwn3k
# DATA NTX4cFp6lw7hq7RcFi+Fz3HOVIAkGwuWwP/W+Pm76JrL1bveI97F6Rro6KL8Eg1UguxfiM4GldU0IE1tVMFMTTVwRtT7lh5WO29p
# DATA OfmiSdOs20aq/c3CVDUJdPiZJTn8bBkA8ImSJfCbMgUoJb/ePR1xSsC8Lxatg3aPTgd3QKcDRKXTiQOup0RuMr0kVWaO7yen8/Ny
# DATA gBkhcdBfJ+BmFJ//O17ln9LtXdAgZFkhwa78VhQwmbLKuUKGUc5RhGm14Ub/6sVvoBGojAyqcMn/EWqH9muR2InPuTeQGAmb/hjf
# DATA /RAtecjDCZ4AWbpKJF77kBItga78n4yc4dizz2Dvoi0L2wQEWpA2GxCeQU4DxlY8pZRIpeW/jgCuq4z/QkH1yuHf8+O/lpduL992
# DATA 83+vrKy8+Sr+6z83/mtbw7xjoo5kQggcpN334r/St8TlJIjlfn8KqbikkwNze2mxGDAfNV5mT+ywf0IYKf7yEWGYffEvPj7sQmZk
# DATA 7GM4rlNj8WvdlkrsVjGc90yuqWJ5wTO/3AfAiv70lAy4dQvy2Y5xL8V7S3HtxyNwoIfoaRBk3pc+7eTRbqoVY8OhSNpdy2WNbGTF
# DATA ybfqK7faClf6YDQBBFUNA4RB6NqjldK6GXAICl/VszalsWQ/6aVcAFIzIwzjGmw376/v7G6/F9v4TiayE9V7NBjtl+LrEtvV8kyW
# DATA HiGBhi/SuOExYDFqdvC4bA+STaJWJ7DARdLm3of21za37/kJmaGmXChatWa+Iya5yweWzoDGXVDjgEfalUY62avngQkNsrJGRIiP
# DATA uWvumS1ShsmG5oPueiMNZhQnV+An3cdJNWgPJbgOKAhA+3zEgh18JMgT5Alqo50bjn93SHhdIMqcFRmjZthfaqD5ogDnhhj2f4IQ
# DATA UgbWK+5gCASAygxOH4uaeYvsjUt2CgvFkl4Jw1iae3p3cxPgK9/DTb1ju0VRHTJul8VRG4MMr9Bur4o+5trFenQYkQ8p6f1P0DbA
# DATA 1FuGoQiBL3naPZA7ViatIzLsAILnHQS16TuOcxmSI/N5iLZxmOGZ0Xb2KbHBQo3Sgd2hm58LYZ3VHUuYkrSBlfZwlozqrRPlNWu6
# DATA FFSMAxeXzzz6hS8HozMMpX+/lxrWC8uokGHBkPEPZTtAYSh2ckqpN+7IcOZAHvtu9RCChp8tr1Tu3DqLw46JUFNREr62ubG7ur7R
# DATA 3AbMzubG7qZ9kaiNfBEjynXoALnwi+khPZ0W8MV8jJ4QtptegMUMiofBoP3RYm7BkH5cxYrMaeIiISVnflQs8htIrCyqZcRbZFg5
# DATA 9O14gWCZQFgMeOnThBoqFBlHYGxUrY8ylqJQjE8QHsiosga57cRm8OOSWqq6thnD6RgOAgoRqQcpFwB6Nuede+TfR+RapgLG4xCa
# DATA XHCM7MSY4fG8EIKzQQ8T9gKAf5jNT8+CwIL60AZU/mHLj5kyxYlNDuBY+zlU8tF4ODWeuGxUFprgKCUaaYsMDtexHR5qRrRi0Mma
# DATA ZipjHF4q0UwDpne1KUgHzLMDQCZp3tAz2WvkcR3gMqftUVqTuVDjoakE9iEIMS8Lc97daamch5VYNGVKKZQzxYw1pZkh33t47JVf
# DATA XlpaKpfz4RPzJ2jzh+IKCedKDnn/FshNXC4I8k7ErmXzgW3L1ZDDdAVDgA5hZy6XQVUszE2WXEg9G+JhFhYeNO+vrhFvSWnOd77m
# DATA +6/oFSgxFNjegYG6yKZaQAo8lIzscjqza4Hbyp8JCRA8G49RWJ7Tiaye0lHI7KENWDu3pxcNNy0rLIqjxFDWdCaJYPtAVpCuEXXp
# DATA jiidJvI98Mo+d6/xApR/2ByIguzAf8d3TNl4MdoLzMl4Z+a1pV07DDiEnEx1BSKclQKrYxrzCDNachQc3qzhZcwwDMNTJystWgEE
# DATA HheVqSAjrcF0dJCTSlVshzqV/UQ5gQLqSiuiinKvq5cVUL5m4eQygslVCyVuKPyh9texmHnjoJDPmunTs94zMKyygJ8CUySqKoAx
# DATA YG9n/e01pxdheB7NC/gOOvO6p84AtdzvmXhc+tdysUj1II0v5nt2iYh0k4I6ikm8LOzzmcHjwxw7h7JIV+ZJHJ60cQFJo7iUYfl5
# DATA t/x8NBeUPnzJA+bU+OrQM8orQNJEGHD7MqKE4R2utIyT0lzhwpE7C4gWLylWXEqkKCpOFBQlrk6MyBUOrkDGuLh8keH3p7fHQkFJ
# DATA pLgUEkAJMZEktMiB+S9c3bR25BI/ClKaxbiD71vSS9cUO4aqzDl85dnVQlhU1PTKLmtUC+LPEpclU7G2fkgtMa66+ya3pjVThfg+
# DATA B2eE+RPpD4X5R/PYC9xND9fvb6/urm9udHY2H22vNWMr0FZ6J3H40ZggbjRRF2ury9Mjd71Maj+GNBsEC2UZLfF2g8q1Hp1L2mZB
# DATA fujt9NcaBah2xgTgcVLp3x6u7zxc3V1717cggm6d2xd0GTc3XTDS5YpWhxBhi6+++6BiLD200fAgWaAFKSeiqx1bX2TbqAPtaNOM
# DATA hXXkZ3Sjl8zU6BmM0ApyQbhKRZhWkmrv2ftpzqqT8jLVOQzcsdQ9HsexQOXXOfc0QOI2MiI3t5v34mzc0iJCk4uEU2TWdprbP1hX
# DATA p/B1ZCjSSNz/aPaqEjKUtHzRbZ5CHJyYgmh/MnqSovJ6PJumtQWPs2kFIpeuhw5O20snGdKwzs9MfQkTvssQZNxVUgsjHsiceQzQ
# DATA 3BE8OWwCOhI+0moWiIchaOqRFES21Rn3WnyesKfMWMnvBNliHgDOFbDgcypZuCLGJDecnLGuaz2A5tGXtnk9cF8xrXPejlx9eHf9
# DATA /qPNRzu0JLur2/ebu/HFcgQaY9eJApdkILxHu5xcW8g4UBUxhujVAyF6yhNAW5H4Ecp+Z8pHZgaMsGAFuL3h7GRfqTPQYo10JGJg
# DATA NMZgg9bfUrAiEhF8nEwARyFFTCFEHMNDiVFsoDFSZmvwOMJs24olxx5w24W1Ev9FlBGWJfAqtBHGsfLsikZjTOQLBYTBDJmgbDXB
# DATA q0pA7enB2CgFq7YP+TKHRxq2d0ssn5C/8WzB4kKPuBB0ij+mDB1sGeZEYxVdALy/dKdzwCmhRRMClLOLtCXgZ//wMEH1zPqWrv0E
# DATA Ai4BrDPqYj9r0QbeEIKdg33cHRruipAjNAG4wiCRcHhI53xr7Yt3vOei4hkaiOwG5qkPJENqSRdMRfiOdJgO40f08Gyokj7roIuZ
# DATA PTRezaRhXMEz5fPIOgHl8OgcPl2rF+qESe/8wLMsMX8uIJXSAczXepxdDQP9erQr6KRaEDhg5OQj6apcPrivHidIeifpcX8MiLVD
# DATA gjuSglaP8Sc9y1LotjBnNXhn6AKhm6Mg1pdvPAhkeIc4ii7E83amI9wtxlYoaCbQh+ISSKMLGTieyvbDxp6aa/1Ryd/DKemzEto3
# DATA yE/LeDKaOLZK1ZfXLmhfcqty+GyNCJ4NMprhWVgu59G6ICPKBFPu7jJkF76Edx3tvADk/jxgfH5ow+z4mc3MrBK0g+mxGR1Kj0r0
# DATA D2VHpV6ZuZLtmKQi/sQA2YN0GvJGkbev6Zv4EuyeHoVk86QjnOG6a95RkhPx1zIvzN6V41z0FwaapFZyjm1BK8hLmdq40UtE+RPI
# DATA DFvASZQynTpdy5D0MPcvV1/o8YR0L02p5GbhuXeE/DBz8qs1XF8NoSujD/RKqGHNhknniAqaZAO+vPOufOklajibecYNDcVgbVYb
# DATA JYbrCWLPGByu9xKq1gwnz2xkBUytqwvyY/AQkZmP7dHznRPs0fybZ64/SSEvEj3KiupQPBt2H3f7g+4+gazEWfroKxEns9XU1C9M
# DATA nkgdjDk4WzzaH40Gpn+6Ekly6qPo5TqNs1UXAl7b8V/HWnU39U951Wr/n8xtfxYASVVSdLd3ypAwCmR5RWKaAFgD59zFK+JkJOjd
# DATA aNg/wKzcXJ4gu44B0NIr9F1VRQhEK3xcLnxUbD9/Wzp0PPu3EzTw6t/9A1PW3MZEl4aNZCNXeO/nnEyozUErCULjZwzJqsfvh33u
# DATA c7phI3fkkWONBSqhMHLVq6v33lM+QnyrWgpsFU6uddY6wlwzd4hzYMJrJ8YjSc0GIyFOF9dXb241yRpiq62L6dk12oPVY9nbjB5R
# DATA wHIeZwKoDzZz4nAkbbtBDMKn9iQyBDaKFYjLHtmb5aUlhThxMBqMJoFqTTuxseXy+qp6wWAVCt0i0Ee5YFLnU/ZZLX82X2vwipuM
# DATA lqRKclepoAvzljZUfVMhsZCmDzR4cnUVuCkabacQigLoiv2pKMfqQICiAhNiMgaND2Yulcq+efzBXywGrA39qjFMQ6iuplElIHLJ
# DATA wnPtLGzmAG3BzvrGfQnfipp7pe8ztyKruzYxjhEsV73uAIxEzH6CaRARJXGdOKwlrUVSqzs97k4NvQIsPdeIMaOwC0glcQSqMNQz
# DATA TJ+MqnJD6IyO0tbSlclwcEvUGNey1ztFqOZMXQHISmuyGLEqolcdgjhrAAim+C2W/CqtgDUkCmVTQrkdXGiwAHTdJCrDfYr0/Jln
# DATA 2eYWbVcZdG+SvQyEE1q/aVUAHRuHbTJFanGe6KA1XCFUiIbRs70hnWbMzstz4smT9ZtLy0t7wzMz6/jJSAillFyJBtviYbWpK4/F
# DATA 9j+x5g4PJCjuOUGR6StbwWx97MpLFQByC9+IoGONMxMQcXkGocE3CBSQJ8yuFbc717uYTA8Wsdyi3iCkooPtQEMsmyli1K7Rn8F1
# DATA hYZlL6GGP8ZgYkG7GjINMDQu10WTW1WjXPIr2WR6J/BJl8w5F9DIN2DH6OqUcpIwyPbIb5m2WQI1pB1Kd35WdrJk8ZuWMIO5kbon
# DATA 0hvKJFyB7N0ZFOzd1Z3OveZWc+Nec2NX0jOpzSkAGZ2VoZ5y0xtRg9Uw2nE4S/0FsIqVrHoBGGIXbrito1RxufRS1Q3tb5OvUcgR
# DATA NusOGB2LrnPAhhTUeyRkTiHAvcUeS/KWjMQMmf7qr9sZPCLmIKITyFRGypUUxABByLvDyJhEvIe10ljRCeh1GyXAQ+U01TLyEJnr
# DATA ALMO1bQzq5EMDdQSD0fxxRGWNaxP/mvFy8+HY8580wZktiHX6N7NDMktpga8RGwvOfx3Bx3qgBuRa3SrTBYc9V15KDp5lFSNKtA+
# DATA I8RXh/fmVafl1WewK+pmbC6fMx2UCyXOyqHzc8b+YIAa2rNgrf/zIW4zt0hhyFtNjjGXoAN1UjLQi8KgXg4ubsbpyNnKEjcXk4bG
# DATA KoN30mFHLRe5T62DitUgz69ed5p4mzDYnZA/mUl3NeAh1+oZ47xFD2qx/eln+fi6dxVesB5KX4XiA4aM+xXyzV1gx5vp1gK7v1zI
# DATA 8LjdfLgpZHfUKqxtbryzvv2w6YBv2Ie77riO03m372j7DUcJehjmg0Le4Zit0kPKaFtHWfGv0rbJaS5zISjcHqmXkf2WhnD5lHNn
# DATA HiUZfSTjesGmjM5p0lDOBgA1ykuSU85NrOJMn+fPnHE0grGyKmusxbQAaKQjT8WCL5501YNyZlwt1xjYSn7fIXst8BK4sc0dbvwM
# DATA BiGfyW0HZx30Hnmb2b/I9VXFXqdZWKnGHVkxqJIJXEFgKQpBE7Xc8h6Q+mJW7wdwVSFohwhomJrPw1sNnmWThFxkKuacb5e/uEAr
# DATA 1jw69bgAwRmsSaAJo9RsSIK2F7tBwoyNXsCBRJ7BKxhJlTtKHinnm0Crg2Ojzva5CkdizFVsXRwaNzckw4TNzYfMhZl0YXLNUAK9
# DATA 65VFBHSJvYJOp/LqNyhl3Uv7pQhjXb5tQyNlgXFojrggN257Tbl8udqiL4kAZvr8+6x62W6HFU0mnrz0epfVGHEAIYQdBXlllTGV
# DATA FppfN11DKVuUGXWctZYVptRaobzVTVN2HJUbgsECUeA5EN9hpsV31OcgnuCBNA6kYhl0Nm2lTs7xT/Ziaj2PnEJ+GeWLLqzrmi2z
# DATA bbHN1QruKHYqZPx3ZLoyi25D9HfshoKQ49jwsd4n1hXDv1jzAM8oIgzir9L+T5Pob6M7t2/fvHMRb/Tmxg8MXkg7pYInRx8U0YPS
# DATA JP6HQBh4o2SEBlTbN/Zq+d/L36KMJnn6OoglqT30EJOUw2bDctg0l8lx0LQvL8qYRvta5gNbe7Sz29l5dHdnbXt9C0OEtpuPdpo8
# DATA NlCHUNWCcOwNlUXv5cJhyO7phMCY8ewcl2Tx7HbxsuaK5SM/vfN/WTNNAdUiLWM4F13QrpJnY2eICQ2kaQowuRNtnU60VBgmejdg
# DATA vCxjuEgg0aF27O3r+vxR8OvLRVEXkzIzAuQy5sZH5ODOtGRH2i3uQNuBoLRPghUGVRBJY85IhIy80Vzjg/zfHq1vu9JyVh885wNY
# DATA ml4RsA5b33/hrIX0WjBnYS7Dpzm/68+EqFVXfUbBK5BIy5YYM9BDgjlczs5ycqplLiokcy5wcDznMTlZguFIJtMO09oOE9bUj0wm
# DATA clF5iWSDrjUne+I984BLbM78l/0rocUbqG3k4lEeAq4zmZyPRzQRP6DacNMHsOH9pNWB9/iw3Nv84YY4+PeanbsPNte+37wnZkvc
# DATA dMCsY63gPw+mY/yy4O7zUG5P/XtWds+MHePvC51WT17u7nuBorkp/Oga1IX5IihnZ4i7kCcgcmPmaaYJKlfcoahuGinm+IK9TM7A
# DATA rNpDmSNJsuVBof20WKKpIva8vyAbXv7pLnCIvw6r1uWtVBe2h+VZtb6mrISvw11MGU/TRKyi+DA4fQuFPiOcSEbDpAnEZ9Ovo8EA
# DATA 2ovIoaC28F/e5hOyaF2dLfHqrYOXtE5ejS3Ruv6v3PblX73Xr5eexa4pTCJlz7udkGT6TI0WucA5Y55FrXi2ysvb3i5hV8i1lH3t
# DATA ebyCTpHzEk+aTpEXs19d3C72MuaawkYLP6tejvrdD6nwDQiWvcz+Lc8Ax5UrwxrWU/z1LGPhhSY8w8RowMm/hPHscmYkmSmQW3Ey
# DATA Lufm3bsK+9Blc/K9si3l2Ja+6YSFmYTOzFdI+2o2sTWMDqOvY/8yUDypVCZ+D4dfSO8QV0tZcpsr6/hDw+08ZDvwJRIEg1A6UnKJ
# DATA bZBTyujpaSOWwCbxfOSSgnAljEsRwqRYuCqZsdDUc0ikZciwYWQKRB0DIbbnodYdHhyPJvOdOO+tbzfXAMECfUiaD7d239NxlH0J
# DATA D3ABW4ZllVFcnYSUMAYjWH4EiCsboKzYzkv0GW0l4LSrYmTU1lE+uMVCYbY3f2RUSlvSCG+XscrhwGG7Lw3t1S5H6taXNdDNh6vr
# DATA nqoS7dbFEVxJk94fTElOGkDsdENUUGM8aSl48iqiVUOuqIzzRYuasUQMPOpLYeRnjt0ZpFfdi9yVk+gLYuX+TuyOTvNH6zu7O7F3
# DATA FEl1w6QmW/VC5M/Su/QPreH7u9z0+F3VMTWThGli1J0cHPcfJyzZcl3odhuNhgfJWzIBvaFOez2aDRE4IdEt9iFrTHfIcRgJGFMo
# DATA ccz+BI69dvLl9rJUMqpjF3SxNqoupKPxyEI+SILzBMieCR0RqOayyFouUgXeE3LSFqUIP7OcwXT5/KFXCI6rM3rfmAn98sGxeLGE
# DATA 75VzMMCtVG6iCF8dWn8fUNQ3jqfTcX1RA73Xby5RqFuoMCyzPAa1iYYJDumQfAt1xey3BUjzzI7fNaIT6+BZJfZ8WgW/zHFCwZmC
# DATA TUX1ST1qWe4gqqmyo3iPx4gLJMofxssrb9aWxP8t15/B0zMMkXE19UR04I1nDlgEsVvVyWiQ5V7i1jQ6OqLA5mdxb9LHdMRkpKxK
# DATA HdBoLPWHz+KT7tMqmN6h0PLSCekgn1Z5vPHN+MxtgGJOD46Tg/exhqmYOxhqvPbwHnKXYtchTcX/HiaApHCN111PBszCIhpbBa+8
# DATA SHVeK9cE9RmWJo2/leHmmBJ1Uhu9//ZSfblcrh0gMEOp7JQQPzFygqhQcDTQ9dtI5DmwWT8QtA2olHiwvELBqJNpZ5xM+iPwpItX
# DATA ltL47CzrcoUZb8nFEmLcXGAPEO3oo22hfiaD3D0nIloWf50pOl53ja8Dt2/8WAZLMASDSp1tqU3I/my98Uy9IXpxpt6CLkH2HFgs
# DATA 7W/IQ+AKdNdc3iJLWWsdJB1XJdnsy8Wdlb0BGgZ2GXlmEQF6WF+pLS/XviNYlHF/mMQFiIIyeMLs3N+817z76D4UPhHT1we5bXow
# DATA bizFOIuSHsTfXqp/GwnerVs36+J/xsfFWW+Mu1hGxIXojZ4m9AmrhyLT6pOR4imrEAZbX4T/6mc0M/VF1gNb3us0Z7ILNFO6Jrkt
# DATA zHrw2dk8mkzMVFUyU0JYcNX7X4/7nUO9bP/iOoKplPyd4piw3SgAf10CwytbkBX04ewlYHoyPQJNjVquMjRT719Ag9qbr1GQwpmt
# DATA 2wwqogrbxM7cyCZCFrUh5RjtGZOX1/mmn6QIKiST+tZWJ0czOK1b+EtJQt+BwqDTEavX6ZSNN2tif3e6/EopVhHusGcJdbnRipU+
# DATA vaphoAmkBd37Y4LymbLQw5oMbX+ZTRJFl6uzyYB/YWmgCsDkeIMBW6XubuVPiaKK2C8MH4GSZJWDVpF4zdKkCnRHf6OaiDdyMQ/k
# DATA VRjCbGjnzEy1CttXlIYo3MYWqsCkA4zBXZpO9rYDUYwcPSIHZibctabIng89YjnW/omdhpSqeop1slWFBkcGFBPsITxAYEO167H4
# DATA JUWTPpbFf6B0qhGn4FvNBlMI7hQXZQK91nqzk3FaCgKMY72k4cCPBp45fjfpZDJMxfbqdNODfp8hppmXH+T1MIktxS8a3bEwKdnE
# DATA CqArmH5OjrkYPH0FXk5SLjWNWI3I6UHF1naBLyZqrtz+lNVaqFcdC56eegkUP2+KWV7Az8pCRy9lOk0GBjVnLfBY5+wOCQCmenuZ
# DATA BXdpRk57LnizO0uGvo3mm5Ujl+iVQbZyOmTgBbt9gYeXb1hTSBPAJOyBXnAW+JuxMXP7Iam7O3qpu75Yq8ahQSWs2xXDl1mpsoyJ
# DATA BI1HjPJqYP8zkw5FYt044RwYavH84cpL0ciczAp/b2HRabNX9CDmN6sv4LrD+oLpIr/pixOieV2xbnwPRF85Q2d0q5x9Tsi9klLb
# DATA Q0yb5UcZvGzLZ5c4O/p69oGTPLuEPwo1ndJE0Vpq5zdosABZsqWx3aXf/FWslma/3KFqVKOsdZI1m5ZyibCVv+U05pZgdUXHOmg2
# DATA 6nSwS50OnMNOh3sEa5z2j4YzBFYswcfuoLazfn+3uf2wEunv7z7aMhPN03P6p0QVVCJOxXK9IySxU61r8f1fiPdeuLTzJ7ELO6ep
# DATA 2KtNaEW7coKGZfQ4GU+Sw/7THP9PG6rXStOrQA0LJcYMdE+IwilmRHfRnrO5GtGj83+Jzv/84mfnn57//vxL8d8/Ri8+fPGRePBc
# DATA fP3sxf9x/mkEz198JIqdf3X+yfnn51+8+PWLfxJF4fffROefwy/P8eUvzj+rRef/jyjzXFT32YuP4O3n559A/S8+tMpF8P/Q8Gfn
# DATA H58/FyW/fPFLaPy/iyJ/PP8iWt1ar4qnX4m6oKXnb0G/fv7in6Ei8fxj8fnX4ttz0QOnw8+xw6L+8z+c/wlfxgpqrpRNOtzVtbXm
# DATA zk7nndX1Bzwh/y7q+kp06lPx7+dQW6Fxc6N/xpf/KMpTo5FZ3Ytf4Yy8u7u7tVPV81KJRPGvcBQ/F1V+yZ9/JZ7Tax+KBn8dnr3n
# DATA MHuROVHOdLz4pRzAn8XXD0UpWKJ/FRNHxaCzn6vuW3P24pfenKHLeucdMVedhxDbcxcMRus/WN1t4tT9vxmLhwMU/f49fJXL/iXM
# DATA gHgIO+85jJesLDg46AQ+Mga5dGdpSXT9/5bVyhnH789Fx8WIvQ5Lg6TuOHbU2aJfnf/2xS/F2tIevMi2jLB7OGk4mX/iXv0Wx/up
# DATA +Lh8J/p+/25mx3R8QKBfWUfnt+LDH6CfPxflPqvgr9j8F7AxP5Pfn/M04gasR6DfTuuL7HOYPO2ejAfoDeh1Dncod80iFv8ntSB6
# DATA Jbbq72Dz2D3Dxj4Vs/lzbPhDURjrEuvGr37By/XFi1/BTncrwD36ZxzJr87/IKr5I85EdzYdmb08yybKkgyiC5Wm0IJ/OP83UTMs
# DATA 03NBJT7zCEfgpPBi/gF3IJzEX+Qca/Hxf0Tnvxdr8jPc21/gSnwuSn0pts9n57/DX6jtXwM5E3V9jssrd5mgar8UVYouwK/iN7Ep
# DATA P6rBpfE3r/7+8v6mA8EDnX69bSyJvzu3buG/4s/5d2Xl1vId+Yyfv7m8cudvoqVvYgJmoHoTTf4vuv7Xrl1bSyZTCsVOInZSAi6c
# DATA 88pq4zfpFpMn0ba0xElHLwqTwKDt/gnKs1IbLL9TRaTLk89AfpKfR+kCxhGBNWfQ34/4MQgXsshEVaZZSvXkVH0UJHQM8sUCVcjc
# DATA sayQZOmKZdjq0MO0EqFEw0puIQoM03RQug6CQQVBTjks97DbH4DcxkS6EQtO5FOgkYLW/QzpoaSFW00hCADlFTT3sxf/naktkGqm
# DATA lcyPAbOAF8dXUFDcjMSyWTzcZ0hsRRMfQVWi1Od4tT+PXWR6g+EWgy+1Yh4J+CHCWCCRI6RGa8CQhLDWHU9hNKPZFB6SxVGhWt82
# DATA 3F4QR5zsAgejXl4WOWeGAkjaNcK4ks6Megd2xt3+pHQ8SqcM56F/qlDyIHPp0kas/AHJ+0q+yfYW8Tb4pvUfU4QQCqtGlWVW14iK
# DATA DcR8lOesV+0Ye3BiO0C8RHEzjylqEr/He8O9yd5SPFdFSwILMj6wSfiKlvylYCkiZOaAeQR2mtlHwXugvPDZi3+EzQAM5sf4itgl
# DATA fp7psYEkAaPyIQCWl1ZuRdfxn7kd/g9/7zFrwDtYdR5YENl5MbaqZDuRk/vMZC0Fz/ELYC6jh/27KtXfdtLtoSdUlI5ccgRLn/xk
# DATA Bu4x4BwOLrSzlDFrJYox2D5gD9XUBujQRhdrjJ/Ai1M8JdXE/iko/Mtqoa2nFMzCdCB+envpO2iMG47AzwE+oW9GMkSTyrfv3EIH
# DATA GyQUqlk5qk1Ry87OAxltkkY9zFiFmKb9FDEJwFdoyrj5b4ljAmoisZDDnyaTkcxqQMElXJ5OrEpYtR/3RklK+AbmsYmlI+TckcDZ
# DATA Ed/04bPHUjDY2ETl8ShlcBsBx/gJkEXYRQ5v/js4C7C3SKJ7nu+6eRX1KzoA84CnPHBXlCwqpOcMbSHWbzJo17b3XOVavfw6XWCt
# DATA bBkY5CDg8EnOBFH3Y7iljBkV1EA8eY4i0HNPNilAKb+RXnBCKeIl0gFtAWAfwCBo8Q/8na7In0oD1+sRrJOEYUij/dH0ONreWcUD
# DATA 21y7t7P6lrigOEXOCbgI4q8no95s0EfMHINcjWf7g/4BIBp7m0D8JMiYtR9C9IaJWaCmsXxd/CT307gLqU7I/JumdVmnpJfa4djo
# DATA 3GsNp5HcU/nvni5C3xtwHYhl+ErwPh8hs/OR1I2hwi7E9Lz4ufTDBHNtcKL0aUHLeo+8BJy5qvUSYGRKXiojUVcNi8Eid6ajTioK
# DATA DntpCRuUycEalBxsuQ2pJ+XGqA1HT0pyb9Rm04NyDb6JXpyMS3NoF/J7n0eod/sjzQKL+CHGD2T1fwZp/UtSbz5/8U+okvjwxW/s
# DATA LEiBO1AFkYxP5zNchuUri/fS1+rl2DhezgRMWRJDxAnqWIyhjlThIRmFCyM4nf9PmjpkmX6HnUod3gspiuK9DCZLqXrEBH8o9vAX
# DATA qBX5Y+x1PeATHPICNl7w/IBhzmBfl2LIkXVwLG6c2jg5IftR/zEk7ISvzKAMejoflen+gbUY1hPKQylbXYSfLdiTC+UpPv//UNn1
# DATA KV6un1qMHjCANj9rsoTunIrX/4TCjZpV5BMNflYMUCKkjy3+jHrtRw0HzCY2PiAwkGKCfirOPE4SUQZnzN3p6KR/wG25E6fqsWwh
# DATA bP4o3qwYmht2mrdKBmIh1pVmRM2NZSAbZ7Gyt152KKk37LEzTjcKzS6MPkmyvEyGJBOfEqogJEViAV2cE9B3juGMNzD6jlznEYb4
# DATA sP+0Edemg7QaB1YT4ZJHae2wB5S/ZDYSP9mP0bAkSHrSPXGzZsEzNlx6AzNKHA5m6bETBgjtpafDg5IsI8YwHJWMaO5RqnzyadEx
# DATA yJ3OJUQqDowhIHVDjjFzrZhGK9i8tHSSTI9HvQrjIDgIfGaKcipgRZfJTOSGRAhPfKHwzs1v3wr8DPQs+t+ipdHSm2/m0dh7Gztm
# DATA n+uCFoir/PfK2GGIfkBN1zfWFeGI0EYgbSVIFu4ImcrBHDNVSTVCWmFXQw0pJjHUzFeJdMBNPzwqxa3eMG3vDeMbOEzDO0OuVzLA
# DATA jNSQBEO5rYp3lI9eMjnpTyn0vvQMfukcDEaz3uGgCyb9cZ+s3jECBtC6kReCKsQJf+jdo4MRvcZvqaXLeFWmgKB+UsIJtxPJCSc5
# DATA CnQO2EAjEYU5GqNaxQ8ZLQHnp0obybYfozuKmFEgcfxlwl9U/g6qpIYJJ+bllzj/F9gcynBLu0hcFy/+kRj4L9DQi/fPb9kA8iUL
# DATA dGIPVpX67DlZMqFI7CDDmXB/cqwMz1OYpfhX3NKfnv9BNAYWqw+1Ae7neOEZh8Fqn8ndZUKILLJLtUGIbu3Ho/6wdBg/e/8M7OeP
# DATA wUufXFEq1vTL7B41hFXE3LtMa8DZ3ODacAdVIkl2CjCCISWcvYvBCmY7P2IrRgCokRh0EhvQkLUbe9X2je/pJzUTPLL9bKUCiUOx
# DATA tvnsS5bKlg6NpunHgjKgf3PMARLU2/gG/nsjxlgI3PVyIGaaWFztQarRQe07V1fuFZcfFx93J4uD/r5OBbwoHi9afGFWIYNXlHmC
# DATA FBWlpm/IlbqBASDxDfHajdiPA7HDyIy8Q662wxibqDkldXRx7YnjIxbdaCBJuQFUjHY3Vlsu2t3q3MRJhhOTKWuYQTLSLZ7OCEhz
# DATA E5nqRxwErF2n6AtsYZ1HpXtwklRbtHnbLYV4ClBBXOF8WuNsWkF10OXhTyAnfoTE7k8WseM+EVtAnfXjy7VGG0vkarQvcJgUDUTr
# DATA 8ycoon4Wra49bCp1b4pGb3GZjZMDISCKRSSdydPkYAeT2vxkNgL/xgh0Jj30dTyYkm4mPU4GA/k76U8EI9gd0y2GA9Exknt7sIf2
# DATA xF9sRE5eo4fXzGdvwLM33uAeGvuDklNxh/nfuLwo98KNWAYR2glS49ajYX8qeI17RiTEdmIb0nYf7Jgy8t5w9VDwMg2O+KqOgEVM
# DATA 2MMu4nBpbm1v+MMu3BbBskibrM5wSI7ozy4EEggmKT0eiXKPHnbT9xtLgrvbG6rZb1wThI7m9EZ8bQ+URHxR3bl16xIThIen0PTI
# DATA iTEmRZwrMWndAYyptQs1ibc2h2tdwYf3upPG9ar4v2jpZmX5dn1pqQ50yhr6tthY4t78adK7lwy6pzvJQePmHSi1BUr5FISBxlTc
# DATA sVj/Olk22zS7Se/uaQM7n6qJdeYiEBpzqaiYQgExEkuCIlnGqNIz+QwFdIDxF4BvQuq96bGK1ZxITtbwVW0ZoRymVlp8Zb2h5ctK
# DATA tzoGslCmNytMJGWoQBU1Bh9x0Gaui7EfBXJDWeP8HyVPy8GTDZlZ2S9pUf7ZBCfFfQuUVuNwaInjjqom3HBjdrVd3Zq0Lndrlr6r
# DATA W0ONV9eO5IY+mT6wnrvy+NRympaquvnNmK7qF2vT2EJG04YE2q1JZlDUzFJot2ay0OGKnfBUYjTNkTCradZ/6WHQ9q5biXlh3tSl
# DATA LT7STRhyFGYwSQPamlycawSr6MuKGVuGz53Nib4efT9JxmiplPhFkbyKUeKGnN7Dg8EM0M4j8MzYH03jNBoAGgELJGnNz5LeiqcD
# DATA GUTKx7JuTKZ1minYkwdlGsNrmiko85G3ysK5NMvY6TLpIuBpskAow8omYnSNJMzTQRrI5878C/gpEWCbMRLkXaxfoc8hjKcgz0Lm
# DATA ha9e/COJjy/+BzlmoICJxnkQMMXN7KQAIjd00WTL6ky7/Jb5E/SkXcCNfI53d9i9Gq5uz9PaUoxcyvsarO8/JsASTODKKjJiycTL
# DATA j/sgrhj0QKcclAgkSTQYHdUcl/34/N8MxxYxo3UhQBl+jQjJp3OPJtR3PXLW7camSww7LKKLzfrGekU7VIj/Z3M7ROzCQBpGKrVs
# DATA p8vl/xVdFGeHTzpHs+6k9zV6Aeb7/y2v3L6zYvv/LS/dXF565f/3Dfn/7SZg2+5O+gMAfEjB0AJ5QxmH6NE7PxRcLGbT5euoQvr3
# DATA /pCSzoIlYkIJpk/zXAAPD4bTwQX8/dLj2bSvXqB4mYt5APJ3wC6SCi502KEIrzl+c+T2F/aOE5e/4yh363a+10UyfNx4dv36KJVJ
# DATA AsT9+mCts/oAXebXDIXvXD+7bfJoNO4x8BH7hKyaLz4EaVtHQHwmbW4YjiH++xt4KF4Ry/pWFKCnh4LpegI4Vecfg48MxhP8/MWv
# DATA 47k+fGLOOsZ1KPOBSAjC4z6aKY1J3kLbjYWuZSP9svUa3qw96QoCLSf79q2lIoCa9OYUlNVD6FE5O6FAoJHlJQ9m3+j8LpVqPh3b
# DATA aHW6svf7g4ELJKlbyTOn2YY0kjK1gknacTK10/7+yNdPgykWra8foQ4dtsMXKkBIbBNt4X4JS564ZoKWPDCqkfnbrB9HXMza99dl
# DATA 7Jsk+6PRtCPJaUlMW4VVZAdTIR6JQyY4mtFAcDINVrl4qt8qzLWsATig2bA/bWQqaLwXER9Wq7L0zqN2r2TvfW75YRTcgdx+IfeK
# DATA k+7kfdSs00uE+kJgGTFrHncRLU9MdxUdvH482hcHXAwasPnGoyfipcEoTWH6Bv33E6moFLLYdNIdpn249lCwdDWPYhZfXu3IlACW
# DATA rpKlIsOFwkPo3N6iG2LWpA4R+qNUhaZCLII8Fb0+ZWWdHjfRj6Ih03vQDJYprdXeMFNvaNdoag4BVI5nRVRyLeKcueIu7O4PEkPL
# DATA uDVKp43FWTpZ3O8PFycnUfUw8rphNZOlokNEqOoMBCBDTWdoK9Ej3jhQMaVQF9seRH2pEvNKUZdjOks1zHNurRP1EtJGINMkW5X+
# DATA PHyVUZBvnTfnHFKATHnSkxdkJaKgZdE1DkNIxPQJOZy/PTnuHxw3iGeq4ZeK5MrMxGHidUIWxOxTxA3xVYq1iR/lJwBhtO90wgk+
# DATA fCIKYQulWHyxzQzigXeDc4X2Vc8OzQ2aa6RzEimn7fvj4Q81dOVL4TqgRCSzFPKK05RbFoqcdrmfOTUG6gvRtv8IsVTs+PQVRyN/
# DATA wj5Sgqa9JblnIxzvzxQLfP4lz6G0hajp5QdVMUdWEbEp3ULikb0SsjLWkKhSc4bFEY4O1ZaO0h/jsIi1VA/BcdMNLKa5UI4f/kB6
# DATA /bQ7OekA/QUPCt6quOnsO7AcugQZslocxgg1bYGrL4hdyqR/VdAYWb9MJQe8BejcQIUhmeBatBoBHycomERJnQDqKvrxgqpiEPXZ
# DATA Ad8gGT0X8vZgNBgwwFK1ircx9o1oe7UqyA/tuQbiQmpCJ37DGwbSiozF7jltrB4czCbdA7RdLIO2jA6OzkYuKVW7HEydIU+a8QIs
# DATA hPHGvPPj8TaGRhM7K+S+EzFfT46TIYPNc/BYtz8wNJfhzti9N02qOVSi4CnO2vL62KJbOHsh/0wc3s8g/PVje2+ff/pWRP5J6NP8
# DATA R2mBzWRhkB7wD/LhV1AFmEnBKRo9IC0wWnUySmV7vswribHD8AwAQp2y6XztGG0FkciC7/JeikGGEAJ2Q/Vouwkw1/ea24XAv7ga
# DATA GlJa46+t5XpbYVHJZ/XlNqhdAWU/bpMe0fzdJJmyViaZFCzG1Sy1HbP5PNZXO709P/8tOrjDLvIt458rLX/Zc+OLF8WyOww6+BDU
# DATA BqOD9z25DBzhEcJkyBKk+LbZWdturu5GH9CX7Xs/3JafNzbf2XzwYPOHFqdC6P2CbZzMxgCFI/FJDicgvTiOrYiV74CfrG/smtgn
# DATA +VgoPh6KTAOg3+is399wlbbfT073R4I9Wpc9LZXzIVku1KswQosxK2z4ni+WwjIZcwYKMCFtiocl+E+FnwCwSqf5oxzNtMcLakCy
# DATA l7cweJOZAxYTKyYGGRzxPwxnfSub/n2FaAgv/hEjbohWhrVRsW32MI+TYfi4mD0jB+wmbHIwW1VGB9N2gcG8/4xqtV9m6tACA5Qc
# DATA RfyXZmOgRDXV7hG4In5NJoBc/f/y0u07t266+v83l17F/38jf6+/pgRvyEA+Pp0ej4Y3F65du/aAU7dDJiDaJdJJrQbnhFO9Uxp3
# DATA zHCAcHCQ12Aymh0dI0eouObChoHjbgoGAfX1pHtAlgIAfkE9Blw59CPofQGZZRtigtPpu4I0Dq4CXkCwkOozuFpNqdls4wPQDMva
# DATA gI3NJgPRVm1CvZNtcmcr8DNcHAuqA0R7jFa0wwNiEwd/YczzBcpOjgZ1ttd30NVfcHJGjoSFtQfrIDHhmg9ggUnlIjmMeGFtc2NX
# DATA MGLNbcDa2t3efIDFbTYElKmT0SBe2Glu/2B9rWnLYAxShztGqREXHm2s73a2Nzd3NW8TchZb2Hq0DSk8IBFpRp3Vx8ui5d3V+80d
# DATA DJFCLQZnd+mNngxRkYORUpRkkmFoKetFzKk9T/kFcOboD8VSMmht/1D+ciC281C8UF54uPqjzoPN+5277+1ik0bYvFLbUgqpyehI
# DATA zHXK2XEmcqXFhgIMRUSzr0TJYx0eI07FFoRPpsfRPpjYxDkS8zCmMmmFs3tIvlSy0SmKyd0nEW9DGQkOZ4zkN9pxDVBqdvqQ8REf
# DATA sDKKRG47wYaVRxU9XOD4KMRsXvFFVpsY6QRZO8MuHKI9mcVcdkLqH3ShLIWNUd9RIgOheaFFLTgnOqkP59CiVScceRAxk56vuXmE
# DATA +8bP7nN/u7mzY7PdzoApR4pcV1QpyHE5OTeHI1CLYQQo/KcUkL9lNdYMa6sBcz6AfL4xmr4D28GJJjMqeBbjLKF/DmXWwH9RnZr0
# DATA VgHjW/QIJGrcSYCkjiDpDOWSGlDy4pw87o9QFycbaHHtbYVeAC8JYiGOVIJpaIAGiY2aSm0IAAeSV5PYsGA+1L5QcPCeCP4yVUgF
# DATA tKY1MCA/LWFLEEFrPZWdKvujbxmjaLdkQXB9Ouk+LS1VcCmq7lj0zLTLXpU1oizUlwbPqP1aQ9RKL+IxxjUEpzQIUdh7urRU3Xu6
# DATA fLj39M1D8eE7h21OmYZly0IGXVlqL9iD4IWBfpcCT29ErWdxV68j1gQw+kREqKD4jv+etcut6sqtutsGZyFcpSzzoqKFUOY+zGnI
# DATA 74R8WqkWl7qRf1fdITg+LbAd47Gcp6kNp3oNnpf5B9ShecZBtSUMJVOYHlbSm6qc3cfwScdtK547u9g5T0p7MR4kHG2lJ2x8jDDp
# DATA 7P3JRWKeYLjlKUG36ohNen2q6lm5IdsA+Ibnkni+ZMXQRHOpmzkWdQTy+MElzVVah9L13wOsViLqgnLrt1Fal49p3lo4b/V2ME2j
# DATA ngJ0RynxcU9nJyVVaQsrbOfWLYhDaS6NKPupRtE5Q3WiES3Vgy4f7lpxJrABmhTB8qJ85nr9dDzonkZdjKjrQm6G6NpSxGAD12qu
# DATA /0H+ljW8Ar1UtoJVNbayvjy8DSovknWYK8jbhNv6RrQsf1gTUw90Z5AMSzSvoQweuHV3pphRwyrLiet4+6OAjU24aZ2SyQHRt+Wl
# DATA pcA7tAGoc9exzKLZitul1LgWjSOjH1P6DUks62ES6lSaDLrjFFKc4GqJl6xdWTLaORTbIT2mhogfegKbMNgTvL7K3gggIvwEOrIt
# DATA d5fRrnxkXvf+lXImyPnBQGwFix8ynCylslhsFiL8EuFjMDpios+eDnznQs5USFUUyMgpqQqmvPBzQhaNrlwfouO9QvAS1elaCiRj
# DATA u1j6NeYBzXQzKvz+sBdWr/5we3PjwXtSp2opW5s/WnuQq2z1EAoUKwZ00s+SWXcJqyoPQbnQeZASrOgzd6n04tUIrkiGXarHVoJR
# DATA 8vvVv1DweABwQJaxEuhmoSKIGTkYQArjw57rB2VQKa1aPexxXL+/Lzu4u0skALFsBXEeUx0EysIRcTuluAU8AuXVm04O8QaP33iv
# DATA +sZJ9Y3e7hvv1t94WH9j5+9jcu2rHZ3QHY9sRBu9EkgOgZRZ8I2aIi+JWEXUxrPpYfXbEI0KI08bMbt5SB6E+yQ9j/xhMRoT77TE
# DATA OJ/2pim0K1e3tpob99ytmOlgpaYbNKrU07rrAJ8x/zFDUJNtSOKKK+U05NFSnh30Y7lozUIChzBJQNwDkSl/hxlEjPLOSXQrj5TJ
# DATA Y5E5xTg5mZSQCeA3O1N8QOAni84yvcqfGpOdpRmSShNjdOjupi0+V0TZLTkcNCqPNlZ/IKZh9e6DZpxJgmVf/KWZZ/ravmeeArnv
# DATA 9fcNxLQv5mg4kbAiGPRkr/KJoAEMgYR+g4CZQeUCfoOOE0ptp7O+s928X5KVSKyNzCiWArOoJYDZ8KBLgoZZP0N9WIot2yhHvU+T
# DATA 5H3J0HjvV+33nSGCeqoh6wFpo2SXDuzRTANO/ogpGBhfVBgOctxmTdAf8V8wJk/R6a20jzS7tUICiyrRqkOxieDaelwEGGAqBK7f
# DATA XA+Dh2WT+pzeJMMeSzIwyZBttjSJq/AHhBoQDaL2dQalj77ffA9/isnzXM/zfnLUHw4zKrrbvL++UbgqQC+gPsGVj4AeunZQvuGP
# DATA 5Gkh+ILv6l/lM2e/8kTFre3mvdW13ea9yOhDG+9gUaLF9QK2U5nVF0L8ETQq1ZhW1pnnXyUglC/HWgYtkl5blMdEit8XVQAo8cnM
# DATA vdyInskWKXNnRVFGzssqvwZS7TGbQ1kIDZoqH0mhH7TK0BTmTpQ/1o4Go/1SfF0qNVr1O7dAX4SFVKlgy6ngULy3b65o6DBqEthP
# DATA bjxHm4AgLrYqAd/xSJ1hZsV3SOQx2Hi81gP0zphvcCMhswZW0TJeb5fLVy4ow1zoO8jgxvtJ3pQEL6RQwuRLXU8vc0Vl3TqZ91XO
# DATA NcT4HNP+cJYsBAJdjBTW2fS/IPk0pSNCS8W9WQPiDHKRoHb/sJdeL71dT56CcWwvvVF+u8SQMJ22gR7Tvl4WBRtQuHa9/C07azUY
# DATA a2oPy/WwzkdTVqI+H8A+eSK2+gdIVz5gLu8DHRj5AWAsvf1+cvoBXJmgJIOY5Q/S7mD6QS9F6AAYTGu5jS2vZ8yyPGJUeKVteLxh
# DATA iu69a3txXA6+KjoOChGsoRz9bSO6Vc8MUHJoKr3jnimPkfQODFWDKCIj0GaUnlH/Ef0JP8FPTN0DdIHIAF5ATtfPEDOyIZ5WJNIL
# DATA SfTGWaT7Bv5RPvXUVsW4hNoyBoWvcanCL73dPymXurPpsTjiP0VVotgorXqjTZtrX2yAZPKBWMj+QRn22N4OYNJM4r1lo27zUnVb
# DATA iLkNUVnrmqBZb+/tW5tTPN9prm03dz/YWt3Z+eHm9r0PMN3LB3xtdt4W9+YHosC95sbu+uqDD1a31unZ6qPddze31/9+FdIild1K
# DATA uTE1mHLrH/Yme8P2jTi+2ADmMxWtvXRvp339bdHqPFbmg2+V40omc5DXjb395PTvjEGaEFBZ3/djew/k1V8CWB7xepv/FXXcqFXb
# DATA 1+uLizB16eL36u0bdfrUvvE9bw6/l9/7p8v7e63WUvXt9vVWVF0U//1e9X+X1iLvPQnpdXDcnXQPIMAagXnUN3GesCQoSM2HEB8x
# DATA jYFvE0RKv42H6eZKRD6O1g+vNaLllTfzWFbF0N1jcTHinJ0pRX130ykhudei3eNEKWwt1R1pKsFzhLDa0a2iBjB8zA/aWmop+QlR
# DATA WH6kzL1T0g3DGwA5IjsLj+TnMxZuB4DYO+0oR5QO+6mUtAV+m4zg0clsCt7H0QN8BTHoK9DPoSBHU+wweE+Qk4D42p0S8Hw07R4Z
# DATA pvfxKO2zqKyjPYnl2W4+3Fhdg5RT282tzZ313c3t9ygv8HR60h0uKtSbququaz/LxEYT+3zR+Q57U3WnmFF8u/mgubrTVNGe0qzH
# DATA TislrXiKZSImcdPVjgRXMtsHl9pFbHHxmW74bFF6Bi3SWryt3Do66LrReOZ66Z8ZTvCEU5Y2nsWrB3APgVoEHDggIAXwUR8Pe9z8
# DATA DeRoK5C5XdRbXWMDYR0Y8uoBPIsDMbrxI7ELq6tHnBdbL4EpR8Rn9Kbh+MneOyXl5GGkzAAmbJKk49EwTTwJlJ8TT7Ry+w57koCI
# DATA qdYarj9RHKziusSlFhBn3kYzgYrNTWVcwyq3LqBeXmbHiKOAY8RqGNWje4RKLb2TS06rogRf/ewr4mzzx3s9QdPlf4BOdo+caM2J
# DATA 3WZv0j0EW0s/xfowtaZXaCxudJma2ip5mYFzXgcYC3ihW2Ff/IwJkixJ7E09YyVMhig8K9akiCsX/y2/LabHrHnOIH7Q3N4RXINS
# DATA vk1Q7p7OBOkunXTHgKjK9UnQc8jkpVGShqcleAn26fKtN299++adW2+SJQOeipsIq7xMX3juqEs3otJSpSzOQelWVMXTQfXqsFnL
# DATA naaea7EJi11Bn27UhE8yAIVZ48cBwnicATv3tnWKEVdaouoWmoadXUhEyLuK+X/j9FqI/OFNU/zwmm3xhGMdPK3sSXGhnQpKaaTn
# DATA jx6t3+NXkb3AjwVP1n971NzZze5XKh6NTTeUjoyYPxG3jvzGSW4VFHB9jvcbO0AEnMAWDNxt8d02kYkx5+meiivEH23srL7T7Gyt
# DATA 7r4bWz0qZteUhT2rpu/Vp+dM7SQ9WQY0Kz1D7bGLhqXLZwNiGZtEVVVBNZVryTQaUp9bS21H6UfBomiWM9ODqzfKRNdXt7Y6JEoh
# DATA Wx3C+AJP50ZEI2H4LFOfpBQ11tiMEArQQ9gq13/QrTZAhDgEhM9nd26dSU0Daxj8IUlFAMLkUh4gA0CWyQiVBr3rzZXcTfRwfWdn
# DATA feO+nAC+lUFLAZivJ92D2jB5wtUp+N9KxF63Fel+XUuPu4LzQG6s1z8C1q8c8B3L3vcVwb6T0rVOzZ85KN6yIthTJfPglr08BrxC
# DATA BteXmgiC7GKskMFbEnAQ3AMxVFuvHDivIOoYO7ILSsKYgKX48WgwO0nAEbhluQgq78gWvk6qKPwEyZuoxv5hULlSMo4AlmTiTHmc
# DATA 4IHkkRA0EV2/PAdsIDFFa1cKFN+NW3ZWXuT1uCy4kpV2uW1oetQxFKt3OgbBK97vD02IRwKEY2JT1oCPdb9Jdq/uQJyA+B1I1dlC
# DATA yHvB9DKAq6IlO9IORW9a+52b6jzcfLSxCw2/82B9bTeQDI2rdwx3uHpS7yVbDe10+2qRiMBGA3JKUO9uekmr/BRZCdQzXoQTxD59
# DATA deJLwacdXQTFqvR7CEfATpZ1NOdeNO8TLx0nDJeVRDFqYvnrmQ/4CoC7Sa/DFyleDL3ZyTgtSXt0ORPVggO2S3MwX0FJIER82NiQ
# DATA qzgqEX1BvYF065ToFi4WrgNI4QPepn1QTJgYtyoAhoNfoupdNL0bQ6PoitC40BGEImLxJXN24CfUcXidAvAOaHo0rLJnwt6QnyEs
# DATA rQ3HWxzrIrR1deTFYsQBGxUOPneX1ksdqbEFfKiMCuFHGCxI/usKQyOuVoejJ+ID9+bCNU1opjJrkEIBAqQIDhZ08tNTZhgNzsXQ
# DATA AAEALmCeDYBinaq8p4IW4qX2ltx3ENPZ7UVTwI6hazXpiisbp1vpgDJZTJV4IPvizElDYLGakjd9KQZTYmtSWwFCpeMyNPdogr3m
# DATA MmbyGc+4uAcSk2/MY9e4YzdXou82bAaoEd1a+s4dhVl+rG0KrBslHOO9CULsoD4I3PPjdvkviG+SKRt8Hkn5aKJGqq5isjudvjix
# DATA nY7owuCQbMtmxLJ4WMvedqqIFnH0G6aco5pDlgvb8h3hDTnCrNO994zKuo8T7renmrCmJa8+fteJT9Ah66Qv7fl9RoN2w+21a3Hn
# DATA fPKOt3tfhnYx9CwwAeClTRFObPiPlN2cSgnSKnsThp+wNt7G5m5nfUMI4g/AG0w3LdVEVHMr5u8BmA6vhJ4WcOjiDSPVlOAGYMrD
# DATA 8+PFFO4cONOHMk5JARMnlnaO5wOQGyN2BZ5O0j4QyWWR+ls3ZEtMSZwDSuzrN8YcDJShiIuVsLdyC9KPQPFirlthdYc7qZmnrRRD
# DATA Uzg+XBo3zCU8+TwVX/cCOB3LXwXex5Ybojqkhi+i3tfoy+IfdQ3k6UTO1gaYOMKotmz5XUNCHHIsgCocRybXyQP+ACyu2NpA1S3B
# DATA rmNIV3iFeJVEnXYcEIY5ijmbJSiAyYBHEvCM+KOoqt81AwmWQPH45spSRpwKvMNxb9hiQ8ZPsi9GQ+zQ3eb29qOtXYsyqS7jyEQt
# DATA BDsuOKi66gcghZuJBcyNJ4ZiJjXg4Sq5A+1hR6CaiR2A8fkBkuGuqYApy7g45uAUWvMz47ryw6uZiB4cd4c+9USdMW4ARPYgEwIo
# DATA jLsHhIkTpDDyR9SZGoQzK5grj6/bugcOAncf7bzn+X+ehgKpyHvYH2YNEC+PBfvW/2linkAadzm0GKFa7uE/WS6d2QMxXJ3Jp5N8
# DATA lM1D3yFnQ1oOosxqL6lL7qI3mw5VVcHFUr6QKEuGyCF49qNJt5cUuNuzKTwSnCClEkNDJYQ5/zRQwVGMnnR6/RRxyyyoJW8gEEIo
# DATA +4nkAhqkrXXSHYrqemTzws06dxxbq/ebnYfr97fRxQSHs75t0YTMMwBfM04A/fS17n/2Ji98c84/PIY6MBTDnRGf49+9jZy7N/iy
# DATA Jpl4cauv2V5dF2Y5HAIh258/sEtcWHYFzq313Zxb60LrX/zGUI5sLv9FFwUE1FGYvV6Hukl6jMWta2Zb6+v0rJixiMacuHo3+0wG
# DATA Irad/BqZOzZDlUJYjLlIhaxTqyLMG4ABGgCGJjTHkcVlh7WQ4j0FYqhVW1Sh+oHRlx52n4ISDPYAFHDVc/jSXVD+oFIusz0GqYNb
# DATA RbN9FeZOIVNWMuH24UG/F0tCKx4B66DuE0u7ZDl6hDZb6ZJYVdbGm8OYCXFxe7ejIoiYX2r4oU4LYXdPdbMUZNUDBSdxlSWfavvZ
# DATA zTtne1wwFNV1gS2cccStATuBJjIYCgBqbWYBFtniFS7JIFy5RHgh0nzpS8y5lMv1OQKmf40VkR3J6O+BGIB+hIleFgtqPQb3QEct
# DATA JWPaSgV3admtsHMwSTj6CTmS+cSSovMQCUUH/BnnBXLbsBtisQPh7267X0BSwiSgpcSgNqM6ie/lAEOSGWGIh0ae3YY5ffrmUnDf
# DATA xhIarEY5LPZdMeuqZl/zr3IOdF/aIT7kSjjel+J8r1yOeCn2LXR5KDbsZWgyOUYFIlxV2ngCbG2tPVjXY/PTr9KNK1WViGsDPqFx
# DATA O2c10R+CK6a1zKoXz6SpXFCf2+Gb0OGNrlPSlzBPcAoOBTBBvf6wYbx5r/mDjUcPHuAvwBfI80f5ptTXEAvx5vLSUpgHzznWa5sP
# DATA tx40d/Hmt492sf2goWUkP6EzpV8wjupyHE7/0CSC4e3EAfIEEzB/imS4vPgsWZBLMVZ43je3mnzegwwHUyYD1KMdwAMqcMYsa8vM
# DATA 02fmqtXD2D8BQSsDZAR1g3eW3MQ1mA+gQ9pNHiep6+3z4wOvezp3ZqfsSuyp6WJSw8YcY28/ZXR0W1iBLrT1SbpdNjImIThPUOkG
# DATA LfobDvB5eoINikgq0AA9g6QreghwZvuT0ZMUkhOz1gKgZ2AHTJPBaS1MLbPUIZkCf/aPhaws2YybtT0ClhgxXcbS13PdSKxTxLD1
# DATA 7J1SQIsM2nx5bBrGRi3nt4lDRiuifTv5eZxmkwlHHsI72ix4wRDRcla1QV3y9euc8zLuPhaDRzeHunqJXcvZuUZ1SbvdcEFfkFW4
# DATA ZqKQC8Jm8Fg0KWem2e9Ayj2QbMoNlSMD8wNvt5GdGRM5djql/nCYhIJy8TnGiTLcAblKS0dr14bLOKAIWF7xQcgtwBwXJAcm9EaA
# DATA bwmy7i7Ctu6ng7MtWishphTMDTEXxu8bd8u5WrEgwy7zkEHDgtVa38zQMtnzl3u7WdNs7bpAp3zphtfyKfoMYF2V6HonHOCqm7pw
# DATA j7n9ByhfWhea0tJLXwdf9qZfOujKXzEkcR1LgY4mlUzR/PJa5wy1yzzyGjZkz9PlWhqKl9JnXtLSntfBzM7NQxe81ACUYxOtOrjz
# DATA yNV2CXaxpsB9YqP5w+a209Dr0eYwUZi6yGj8eCQG2h0APU5nh4f9gz46dkFcn4xRhBAt0DrArHSFAHfcTxHUxgtFN4G6TIrH6AoK
# DATA j1LCLNSL0zDe7BZMVwtcoAyUy3K9ik+49nZmCPjLI3vlI3wVlBky6s1RuivPVxKYQop06fqqte2uPyuTnvCYLqWIz+REvhn1e5aq
# DATA 21PJhx1gKplq+Lk6+29GNW9q5f9SVPCFeNyrVMjPcV6CgHOr0IXU8Lkb+KqU74be/TIad1dvnXWjv7TfWSFs8hyddX94OApp5jms
# DATA NA8uXEciEQJQ4TrS4wvqueF304QQ0q7P2XLlK1GcYy9Yez5/C1+x4rwTttEbak3aZUf1guo41DRpFTtPWdIj4stqdeyNfSuhGxhs
# DATA /YYx0+H7m6LU3KzRBojA5uYux+NYVFSXYEbs7zbvWvekiUOAQcyd9Y13NjvviAPO9cHOLmfGkwQqaG7sbr9n1oAb23HgcpaJ7nRY
# DATA JJ3DYeFC8r99Pu0cDMbm0yM3c0Wc/7tO3EO5fT5+8UvMy/UhfLU8GDLkIpkSsJEDM1FI8UzKbcEAQP+qMizd0ZWrytsYUdiAqMIi
# DATA IT9zNda4l1ldjZ9Dd+13slTVGmRAmxJx/2SURs/0noYJaBEtUAckjISk3KHp9XDlYJ4jRevhtR/IxDR6mZ6pj2d1TmzzTFZ4pkI8
# DATA xCv8W/gAn+0Nr6kQgOx+hLJKGxeTN6Dou1oUCrZbvpCrjzyYICBtN1fvvRdfpCsXEssuIZ5ZDva8C9TiaFL5WkOv3iUdnUyQhkDr
# DATA SKa8KBtgCtQv8ySjSzf/enSXtMrQHqXYRVz8k+4piFuYcakbDRPAjR9TlhidZ6m2MFc7q/YzT2gjvK+kikaWkttAMbtYXTYZ/Jqo
# DATA 879oYmzlWIOscnXI1Ql55j49/+LFryK6SWWvKR1MMbqrJZj9ruCsKsbVZVgxJcBjmBqbxsFviixn7mf3uMIRCi/7hTY0Y3N0Hq7v
# DATA PFzdXXs3fplV5sRKsMj/dv5bP1vqHzBTKqTT+wWlEIznLOpcca2IyXMeq+eYXfOZvHDVmTofajeQ7cR3+slPRVSeW72bPcfJ/2Ck
# DATA 0XEdNuen08n3LwhbBuxEIxASZ+YoCvb6LINdvoRhJ1cb9bUawV9HlDQWPQhDBoIII9Sw96L9U4oxHY/6w2kt2hKTAIHE0RYqWhaH
# DATA yRSE7ECtrGyA6NRRBeUb0UZ0MBpDXjOl6Oz1u0fDUTrtH4AKczqi++VApkW/lMk+wx7fMSHsi6tBjeMw1/R1aVrkbX/ybeaWCYdD
# DATA X0qFwuszaNqXmYRNJi1buMr97O1lVFzTomAA/s57O7vNh52t1bXvQ8YU6dkkBMGtR7tx3kiDeVONM7CGN8+WfQyGPdoAjpH+zdt5
# DATA LeH8z8vYalxTMmErS71BhdWl1Hs8cW7Am5MI/XL+IYU4KBCnpOL9pJ+KSTiywX88lVJmaZUDZth/uoP4iyUzx2Vt95hSIh497D9d
# DATA H1asBJg1fAlpFb0q0wMgMEBniq+mpnIGtIFg7eET57q4iNtgSNHglajb6/F5T2dj0SuMBFEvlgPvAHoLS6el255NMlC3go8SfS9h
# DATA zD33haaE84eWwmlFy2beASKHJ6JOUQ2rOj3zqnUICZFgPDiVsWTiCFQQQ8x5a3/UO7VxNbCQkjgD9ohk2OtIXMESlMoqRGCKpXiN
# DATA IDSrAIghM2JKQMWAkjJQgQWxWEGIRURbiIs2/SAZHk0lxw3GLBi362+Kr+u309Don6BhmlgMrMOa8mNcvKz9ZwbG528qEw5As2eE
# DATA 21AEeT5kikZYAWBNu5Okw2gB2BseLeMjmKDEBJEg/nMXAYlR8sEWytmWXbz3cOfdWroJDJY0b8XvbG7fXb93r7kRnxVQ8UrpQmYj
# DATA BR/N+81d8rbFX0jNDPliiY+I8+3humMrgGlG88a+cOEQ2QLtUzqCFBifUrwISm4K7V/M9LPN643SYkPVZIV16mxfbU+PksyOSnTG
# DATA jP7Qm20J77SYjwtO+IkgHa58fRFk2XOKzSP6OX1auvw00objaN6L94ZCyV+ydcsdmaJgL7X3A5HHBXu2tbnzsl0bIEVWO8wgQh1I
# DATA 4OhT7lY7d4txfYQtrcI8Ldq2O+kO08NkUm3C5Uaxgqx+47fFzqj1U0Ec+1OtmluKvgtSS0mXQZWlDZJ7ZZuZcT4NBERaPbx3EPbT
# DATA 6Us51x3DYGGhZokIh/MzZbzQ18AFAvFOMC6eccm2k8d9VC+cfdNHNrQxsacvuTnx8C12Dyie8q9zV67cvvNXtClhxQIYDjo07OvY
# DATA m5pSc/w/dKgl+9ImNtqKFZKPdL/axbf9yqXuhsxNTmzhq+39X2F722rcb2hjm3vas81cxT7O5qkt4eCWJRyA6e6dzUcb91zh4GtV
# DATA i1od+g558CgFEBwn07eU9D23xD2Vp0bSY7qELsldR2MueqOO4AcBHs6SMc3fgSaEC5BaRTrm0DL5XvNQSiECGq8oqD7cwsbzMBag
# DATA 83LI2un+jl9L88OWGVNwZ3Pt+01zl5v1WR6j6HFjKp+mUgFFLjoVqYYhzHUsVA9WK4Gu75iOCayown86hyNMFoQJVvvgD8/JNWEf
# DATA dTrAxXQ6scx6PEnRkUOcP/xcW50czQDGcAt/UZm2wELaETzQQadTNt6E/GSdLr9S0i6O6Ly5hRpwBhrGb0I+G42ni8plU1pugpWZ
# DATA N+3B8QiQjRsEcozsoXaadJANECZdBp2KqahKJEwsK0NL2rnDkHGQuYVIeV5+K+v3QXc/GeT8jma2/CbAGzS7AlSb5vzO6L05JRiX
# DATA kjvBwaxcFv+B0lL/BKGqeJkmsz7bWJdcdMkddPNtPgVZfHtG+W7IrYTOtoKthlwhsFd0UgXRUM0OhdVxQAtZ5g18i8wb+FFMGH/C
# DATA 1eHPuBL8GWddoqOH26UdZOJMAvC+2xQHP+Fnnmn+xrOa34i3Oy1INxvC1W26UAN8InS1iK2p6yrX0GFVTlt+ZeYZy6lR40/gQ/za
# DATA 7+m1CaHSk17araq88Dev/l79vfp79ffq79Xfq79Xf6/+Xv29+nv19+rv1d+rv1d/r/5e/b36e/V3mb//H6ZjG0oAeA8A
# END_REMNACUST_HELPERS_V1
REMNACUST_INSTALLER_PAYLOAD_V1
if [[ $EUID == 0 ]]; then
    bash "$directory/installer.sh" "$@"
else
    sudo bash "$directory/installer.sh" "$@"
fi
