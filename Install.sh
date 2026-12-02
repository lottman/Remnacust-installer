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
HELPER_BUNDLE_SHA256='e951d68fb812164876244bbb91103a0ea909390ec94b5e4ad73d8bb940f37a2d'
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
# DATA gRctxhYsMSwGjBUGQ5A5QQc4RnPYaW4FwDxa3QCw0hyEwOY3gbUCBcegqvWixhBIJIqVTuAJMGt8sxMSI3294Yt3iQprzVpjE1bv
# DATA 3vveH/59kP1vFPB/g/u/u6Cd5e1/0O3+YP//29b//QxrRQQTXx26mEnCm5T/xdJByXi8II2j6qfDIdVIY3rywxTvEXyo7i9fz6m+
# DATA xbPZJFVfrn6WTNVnvOhmlAzU1yT93YsDXy/myUjXBw5m6KfQX+Px1P7OJYMxP+F0d+8cb70ocpiVvBfHx+f7p5icUfpm8n3/dP/l
# DATA 0e7eq7Pz/hf7hyf7p2f9LxvfQLP9o+fU5vs+fOqvarV7tPfF8SndaE6uWjwhNhuslT8dV/6cW/Y/e3X0/HC/f/bFLrDZnZJ9C0jp
# DATA B2sV78XB4f4ZpqOU8hu8xHmeoqriN9stkXeaF/3mqAn25cUlY7HhO9qQpdsjR+pTTpbolpbtrVz4tuXlDJTTc5cgnFojr9YBl55q
# DATA dYzQUuAowd8d65gmZElovtNyySjRExIDzvlumVL4u/jJ8KP2WJUq3svdn/RPd7/C0vJdt4gGPcIFh2fN3KPcybKojIut6hpiZe4o
# DATA DgGOslMRQyJD9FxdcTLgy02qROC6TJ3cVmJ1Ku/Ktq3JEV9qgBnV6rJceV+kd/91rG5b3vZWFqUrUa0p9Z/yp9vr1ukH/H5RW7+0
# DATA f6p8XPm0pGKkD55xkPsLhHkJVLo4E+br9/GGhFhd5yGJmhj2mdPVkeXSujpEQ7kXw4SPiM0XU9i8WGMcQysY4ZXSi1iPKMkAHVjP
# DATA kSvHlBtcp6jiPVR9QJ3dNNCo0p21ku7aWUeGAe+kSfjo2Mx+BW/9RVwP0nRUNp3Cr9ZMdKlsIBXadIJOlgg7NoHxY7WKvENDTGkq
# DATA M4+s+D/yGw8txnN9M58sxzBN5/HMnFESXotFRyZOmI2+VqW9L+fJZaoyeL7sIbetxZOIs3eALT+aY3xgbmcqglAtFInDZCIPL7bX
# DATA 8VQP9n/JIOHzohLKCFYZH9pZRSgynu+e7/olqaBobwx8uLe798W+b8sB2iDqe6t5T3sB+61UnnKy/tUkfjPle0OcWfpyVZFZD5wX
# DATA iyxdKYeJgDILH1zrl3Iho9ExZKxgEoIC4fIjXs4ZXh4+LTMb8j9hfiT0qSB2aFTezkFokXLloi5LUh6sldYqF41LzRapOJRmdzqh
# DATA 5YEBQKBAN8Vieo3grZeAO3fb+BmGq9q7ytRJDlT1lHHwJhkvxjuKyRsO+WjBzfzR8mX8f8HYptMOWDEMc1IWo2BGNR3MGX/r0DlS
# DATA Iw+QTmHdS0B8FT/IsFkcjM1YdAXejvxMpxDKMhPos+HQDgkH4Ary/AnwUq2zeZr6I8y0cakkL+v0dQtcJ6M8C6xLFnB4/AFGbzV7
# DATA 3c2n4Eo6WhpfZmydc8Oe9XHnWMQk7om3JbZi6Q5tETZVrOJvwnAlXavjnq4rhVcv1FuXj+6rV5NsMZ1SNqraUQruUuVfX8IydGom
# DATA l99e1hZD5Wi3ajQHWR80JAstunDcrfbCHTPWnZI9VukpeqoqT8l+w7UlhVufKuSSKOpop3xDGnsYzLxcYSuqVPHcVDmlAvCpnKW0
# DATA sWIk4uqZE6Lrl7DG8NP07i9Bw6/8pSidf8ka5zegclbk6OgTxKGDXQSKauYsyVoLi1ysQiMRUUZqi2wOvQPIucQ74HG6wB5M9ZgP
# DATA hVvlzLpwY3JSmTtmWDAnO5Nzh3MFV93/oe80QjpQDPsD4cBCeWY3ZIuxO7yjAzIBqLodSGFiJTyBjzFtreKiuBUsWcSV4iWhDNha
# DATA VcqSSdlERw6+xdXfZhFGp+d1dSY+raOLnNHZcjnA87bY7JHLxiTtcblKj30GyOHwehvfK0tD7qsri5JIk7ArFwn7dnrRFX/ZaiFJ
# DATA gXWKXDWD+DO3yCsI1LyIXz3MB1yHC+LJYQh+lHIRNdwHJUfECKv5aEcLHI2Jh88zL2t7fLH4Ctbj9LzMgvTll7Y4ptZ8ZKWyVG9e
# DATA 7r9EyF16t5C71Ka4UtRqkldXM47xvlLAnXXR6Qri19ftLZENsC9znkOm/gCRmeLR+qWC5NulDnATWa/AJlC+qCprLJWqvUGtpjR6
# DATA JV8cQ0ohGhhW1D8zR7plJXGPfvyxzFzBsI1j3C8vvz6H6ILuHL+TlGlOr6fFLlu0ota6km+vqsB1EVTR+seDOIpyWr+lVOfsRjkz
# DATA nrMd8xX4HjAiq6C/go1gW3RiDOOgETn4SnzPJZpbF73tywKD0DECaRusNvkc5UgNI8qFfEXm311VXHW10FG4K5A+P0vkJD57amuD
# DATA blusIhmyqsnVytcl+wAduLXP4T94fJn2fTr46U6S1j7DdT44LnPflULLAUgqZzgo11fecBDN/Qkyb9+dZrYk9pQKKGeWaRbiGmZD
# DATA p2ASODyfLtgpzbbZDJIMbAPLGDFMriBVcRCoWH4sL7FBeUC6YusxrnYOcwBxdZdfxCzniOBOSURy94UuB34GZqNU+tUv1qR0r/Yy
# DATA midK9DL2sMbIRsmMU9OVR775Jv/z0zwQeM34EokKHkv5ky4oXKwRLi2Ux2/IV08z4yYVpix1Q8dtX5t1O6JVTdNpWfG5yirurl9z
# DATA 2Ly6qmn5uVapJlE8K5IpYQBCyq6G95hISRfz6YLODRjCrDxCw/yOIt3bFZRbKAPkhONjoiDv1ZoMUz5oRMCcB7MD+KW8rM9hQ6K3
# DATA Kn9ECNVHjFj4O462UPVBELTb8KfoWA5m99OS4/tVG0GudLH4tuZ0/FuZGBlaZbM4y8qMN9zApHJjRQWCaqeuK2qL0GBBoau24aI+
# DATA Zp896rqjXj7UqqGX/Jw9JmB+wpEo9hxSQRRsXJOpK9eXdrHl3xQRZ8QU3sjLqLxIgL7fbNN/kWvX65eqG7Zf6AEegQomVzF6x21J
# DATA VsUX3HqSljSHjhQUGERTehrXL+col9gp1N7eS6u81dpRrUw7c8uCLlihPZQb+lMNHQhcYIP1l4pmJxS7E/vHebtUoMEpMskZMNqd
# DATA gvqu7unL/dOzg+MjNTBX9qixT/Qprj7pVQqJcTRD/VZgVmi5mDPqLGvug0w4FxN8d9BTjLinsELbTWw/VSSCN2tTpQ11nsmpArpi
# DATA gR3CITI0ZVWcVf+uMUUOJ0GMrN9TycS2d7UrEhNqjDdyW3Wad0turzR13ZrHutCw4ONtaakDzcTF1tt2ePv9gwLIcX1V7u+tjVe2
# DATA bnvASVbpHQwxqnudkP1M5jtNfam74nlSDnnJBaDW/4kufstdoHvW3n7LJuFT25YBZD17mHVUnNcITnUjJLVWW4T9BSI7+swWWYop
# DATA n43hVeJbWMGfFHlbxqbqXKPpCeYv3cjGZY5mZQOVdccbxZm/eVOvc6TLtFlRB+iJItCcVFMXJ+l+2QR+4Oov0ZTAPu505HSfMnBN
# DATA N4A4a929xwrjLJ0AN42LQjor6y8+GQ1X8SRWl914uVtXl30O+iD1g+4GVX7S9TSoM4D63J99GLDgDCCX4DoBFSue3XChrSjAjJDI
# DATA ArrmS6U4nxJHMtild3LVDdXDzPUmSUq4w575ksNAVzAAvKDrwlINqYjm3OQwGRKpFZQvyq912fYJPlw/TvS91aQQY65RQByGyoGp
# DATA JCSkTPyMYflh8manVBMDbx2jIMlsx9pAldWU9Ts6c3TNcQOnyCOHCSm+/ZT3tBOn3Xbb66am2r/acg+WTkgzffZe9VBctENoU0gT
# DATA 7Z4YPxTe1ExPapSZppxGb+lbbX//JwdnsCXkG4jw/Zcn51/fP1BiZenJ9/3dCd21ZAW/8fqm6WIwSrJr2gYZynqzB9T9otdJVtDd
# DATA dJaGYKXgYXwqHzKHLRMvgCnwlX6+Ci6pxA4s/iBpekWz/12Y0cMMCShFHXcv4E1cD4VwX3RB9L8uqyqsj4GT13S4ukCC0yyPJvNE
# DATA bq8w96h8ZHMS63eFXP0m0rNTWcZs/yfjXHwoyrsHpIEsVDLtCirBcHJkbTaez2JrM9m+Blf1WOnJECKhDe+87nhw7TQlekGH68G0
# DATA rPxeCg+kU0VrdukAtA6onhrGCEpVrXc9UjAgX8PgwcaEpSe3luDvk5sjTX0YPLwgy80fKW2gqhloRFK1CEKgIUuytnTdAVGjR8Wv
# DATA Ms6tdx1jfqkTu+ABlyxQWi81lTQhy0DTVQ9YX+UvlkbMILFaXHm8EAbT5v8iZwzyqbffff5/o9Fp9pby/xvdP+T/fxf/1tbWTmOs
# DATA UOVniyldWBNHVmVkzuGWWtYBOgUwITSCxiEqG8PFyL6b9oF0f0rX/4Ak/cVA9Bn9y53+iD5XzzvdPzk+Ozg/Pj2gTHc+kCQlYNDf
# DATA cHUdzmpJujFK53Mw6TfMBba6TMzST/lrm1b3sVxZxumv4HG+71EKGlgRVPkHBbe4cGdc5ubhuapKOMu/5Ieh36Hne49vXCSkWvi8
# DATA ns+n2fbGxhXoIosBesX1cKe5Sdw7kzVgPqkLhuPeO3i5+znWH8ydgxA/0vZFfX0rWB9y8k/Fe76/+/zw4Ahz4CmGqwIt0zRLqJqS
# DATA vjXBZP+V/rjkXCu3FA02l11LvvQflyj4qwqh51vNpNm2bqbAgB0WjPpYkrvMWwrTydM5ZVws3/SiS/hY9xrRawguv2+FE3SaNkaB
# DATA 8CEXjDyI+KbGfNxB4dWKPpguSA21euS7CxjOR27CcW5cLVuAnMIinAdXmakg+snS8+dkTZsm3vI9itYbT7yeIZ1dUeDLXCtR407k
# DATA Ikur9vAtek8vYApSrG3o3jfIxR5tWqIadTYLutCLuFSQFX3tcnmD04Wj3PN25BmYOx9lK1qdVy7tBQXA88WWr66o6JuMlLBTOg+8
# DATA NUs6yMWbwdyzeJ/zp5CMQNMBzVKymnAkujLYmpUfjLKUqZ0s0ExcYvB7EmRxVsv1unuTgj0YZK+x5+dUfBA9N9wBnj2j96Aj/6eY
# DATA ocy/R9hxPBq6nRWvYOHcOIHexYc8LcDeZUFxLVXB0to4mFqPJ2GScF5DMYfuZrzyuVKxPWMjHftTlLW94gbQwrUvuvVzJTwX5sul
# DATA G03jl9QRHkJ7+WNUgqskpvusCudy+1Dr5VsfWnWEUzNc51Zy/es6SenaOIXpYpygbF2Co7r64Y5fzztyz7m0pXIZENMT7RQ0jSCi
# DATA JBpQ7kF7j8xdMuT42LG0htpsMSlfSEFLLNKH07uscgqYOHXDYDrHC6BluvwjRkrURwZlZwzqfqteNYBXnCwUNWI2j6A15eG0n56I
# DATA I1QPSwJrDM/QQRVHmZ7zKBknczc308owz48NIFkryEvitpFVHyDfB9uIc0fVzXt83xZfMuqEZqUZR2bNdO6SeBTxUSi8jQDe3Ob3
# DATA OeYrY2Etwj5LLWXSJ1S+XkivpOosBlxYURcyd1Kk1FKzLFq6fO5qli7o/gQ1MxjCvvJPvajvzpaxwXTEvMf8BTJv39aI9u4xsfhj
# DATA 6twFx1kR3bt74WHZKr3INT6lrO7rOJ4KcHj5ATBTtW/oN0uXyW8ixGyzvoQLB8WKOK0hLdtaEhoz96gC+Z2tF5y44UOZ3Lo/ZoCP
# DATA 5iecyH0EVlV11QVykoR9hPZtsfmV49RPVXbcTofWsKy+xNe9R9pOQ0chXaQa4UE91qfGouWXKtYF6pqTIwC4rtuPQh7lwNakqAYw
# DATA NKl7dzkzpdsVHTcskEFLvY+Kd5uqdDoHzhnm9p7L8Kwh6TAf2uwPsTidpybGJM59kC4mZGk6nkhp4Oi9BRvbDG9pwXzYGO+bA0H4
# DATA AEp5M6/Ep9IxdiSnaOjow1VHJ5x8sGKv/Mb5Xf2jHb3pt4tKcp5qmSkoAsaDmyfaXi0c2RO7A3Yzsv54NnO9vQNo9/rBcKRrBhRw
# DATA 8UcvQf++r8XbEN5HlK1jRIJtmSgexWjTPgOe4lMR3qpih1MgQkodlNr1rq63tLqzMdXh1UtTyelsvKSf7PiNpwUpLT3iTH8sClvK
# DATA 8rCaYtZEZh2mixFfn4dO+NGdUmyT+arF4f6GpT1cVAD5rcB+b3tntKksxPBMVw+mW9MVg81RSqnybVzrH1yE1zaJPqSgL8sejGvy
# DATA VUw7ynJd0R5ZrVWelxVg63VlQz7iy1aS2i2LKy5hdVcbfSGZ/b+ec1gXafg9jvFI/Zdmr9Fy/b/1Xqf3h/qv35X/90uJqup8QOEc
# DATA cpEXO13F9keFBSx0ZnAP+XtzdVsedP9W/ROww07A5H6zwhts+X6lXotdf4IPOpPaKme52Ouwky9DYSVG871rpOk+fJCZEpOuF5PX
# DATA 5HubA08cBeNBFGw7RxQsa6+CNTLyEVqGSCmC1J975IifF1TIUCFvDlXNgyvgRxnYPkr5kcubaT4mSmals1taPjXYUIVZ+DKQZUV/
# DATA BItb+J7mj+vspFjdhZXNKldrcpIhVwSgEwTOY6E8fg5zfEidfPdf3v2Sa3urQt7/AH9++/7n7//63T8LZa6/+827v8cr7N/9ExYC
# DATA 15U8BP7MOuiXu4JaLv+0z9SZZ3I+9Qll5u8fnQHVGpcZUOlxLED+m0dmQInTpJ2+DS5KlNZ9ue0HRKQBEiiTBs+JP5uLhAJZCrqC
# DATA k28SWkxxgUE5MFf1WUJQcqInFuKW04OmCTrekGYuGB/uPeU4Cv9MzgjBnePD5IAtwaZPg9OFMsnEzoJOZ3ZLvNEhmVsN5YdHzwK+
# DATA +78UXrmeO2H9N+//hkgKK7nDJyz//v5vqCb8+/8Ej/+Rys//M7z0L3xksKCAvhCLBSIdQ0BLAJibulOWCSgYR902Ek4wG8OH+0dh
# DATA /i9YeP43SOTv/h6oBmH5DZfFx7L0QClWYXqsd//un2EqP4fvf7sSXiIZgLBqIgsE+0UO7svijDC57mxoBZbe6lHu19/CJr5fB3tk
# DATA 8Wb9LXZ4XwPOXbv6WSmXjjVVLozhA0Esq+fttwylLvx3qQbjYUpLVowJG9DFebQE6mSS9ZCNCed871OyLG1uBAsBy/Crd//y/u8K
# DATA dvEvSpWic1cr7lx/Ijr+WKJhJb6aPX8i3kxPX7jJDowPnRoz2l+8+0f48sv3f+3jH/wAZAaze5BnPf3YiwuxqQKAt6UVVwBQscCV
# DATA ndBHFQn74FnDlvo7n/bar2mifDsE/wxz//m7f4H/+8UT1ppYMV3uQvybYOOUTCVrjEWJqZ60HwqipW+Zp1+smfgFbIANEZ/ZRpT+
# DATA D/bevTmS67oT1N/4FNmtCWdls6oa6BelahY1YDdIwuoGegC0SAoN1xZQiUaZhapyZVV3QxAiZMtej8PasT27f0xMxOysY/ffjZBp
# DATA yaYlUfoKza+wn2Tvedx7z31kVgJNUrtjazxsVObN+77nnHsev/NyDBT9Jh6Jm8FhwM9pZg5nk5fqStTTn/QWsxGTU+rCW+aUiK9I
# DATA OqFyevaBwOA8lwVk1yPEyBF/wYT4J6//Sf39d6+/SNQM/xLTj/wCs4DATvzN68+TD4bzDxeHfgB3uZ5SjIFiXBGRK5MIDlhkn14j
# DATA goMGU7tx4/aVzgtvBhjATyo2CYuAWiDR4SpqTY/modjnJPQBkpd1fImvQmZcEfmtjFNrBT+KjPK/I0P8BS8S5VThHCiJWig6I+rM
# DATA JFiroocJ1eqGUuju7kvR68A3ohJr6pZwpn34zSlw+YBBwrdGIA/ta1noAMeuJScQTnjjIms4cNbj/MYNfOlExXBHjFSCGVhR8DDv
# DATA tCDixcPIvqvCxHpTOHQdvfOiRxKawC3ZcTeoBrZAixZnh2rQP0wBeWOM0DROuRXVSy0+VVvQTeii+MYZAaEw0OQ5Lw44P6j5bFIw
# DATA uUBpIK3cW38bijCKvsoz49AKks1UcZDiYD9Syp+fCmwyHNUSdwBH6uQxOXJnrVpA7xZUE0qlkVH/Z+z1n6qB/A2ID0q+C0VP9egz
# DATA RVZ+inzoc29KQHxVX335l+IowkPnaoT0xsAuDo/Pehwny0Bjcs8MI1drMao6KCa7H663VKEY3ROC92dqJYm0KyKflgUuUwfTWUfJ
# DATA j19xmD1aL9DnYnHaOKVYd5OZVZT7ThkvKN/Frz+LDl6NG9bqP6Jc8ZsEMm0ByVQPfvv6X4TcADSqcOycNQP6WTR3dCoNERkfskpw
# DATA NB8Wvf5hMRkt5uyMnrbb6B6FbwHosiiJ5dc8tGEgBDAsQOAEaFCB+gKYutCgEKl2h5ovFj9/h9v/Z0l0Yn+ZRselR1DUahp422fA
# DATA xCD/mDpKfwUZ0Og4XapxbBF01l6MO9jnyIkiBk2QGp2El6eVxRn99WQW7vLgYw3bEPVDKJ95RTScipYIt7qsY05ucEfDc6dLh3qg
# DATA AkAYfXcxVWifSQ5dzw4OLnH4kMAYOQWo4S+AObz+RzhogoIamvsF3GjwWGoRpvRCQwwOqWMZzoQYmE2nHayprCi6riX1XH15+T7z
# DATA 52rU/0gM9sv/Wf39+ZKVtpBOossSRUM7VYpbgad+1SFiUs0puIq+qy1f4/8Cywp3MrWsf06aGTq0V+A2ODYpQwm9pw1RJubosk+2
# DATA KTf4X7D3Sh767eTBSElswyNrBAUNdoEudNQWM9n71hli4JQyMj2rh0nUHY0mL0kH6E9cU0+lue0fGJ9Udl1dO7hwbPm67/ZEmke4
# DATA 4dBbgS8K3HINdybMyviPeNr+GU5X2dHTghp4QnSdlleCdTn3RWhyp1h3hE8lJUwK8267YAkdD41+qs/QRXxZi/6LfNAg5b67otev
# DATA X38APcK1Ued80R8hpR/wPYW95MfatjE/6YPGgqPbyHHRUlcwnrg8wYBPca5Xi0cUygJ4/LWTQjnUix4GoxT9uALrxUoVwet/kyqM
# DATA +xRM+1tdCY1UKXVolC78gX4eVuAkAv6dN1Qy2Hyk8tT9E+ZCBY2kOnI1FFRlAstlAKJKWVGpfwiYicSKg63AlWLCeuxpseJGBcyT
# DATA nzjebdHifqcsNSUcK01bc79zC5UEjfRwNDmkRAh09SnxgCEGWRN2ypuJyzLO7jLG6coqATgWV7oSFzBh02oxzrAGfnBpUe33Iqb5
# DATA Agvd3/0hMDOwdksTI09uzZWDKJdDLnMUlwgolxBOvtkM3uR740TRas0jnhRUYJJWkRDbHD+8FPnsVxleO+8/r/YZMgbRevVZHXv6
# DATA +8hF7qrbqkpqP7h6w0JVZ93C2jf0qmnQdcAvfU/a5sgmERpnWiTX/4CqINN21C9Zq3nFkhH+H4QOm2dBPnbuFRwV06lOHBzFT6Ee
# DATA KNXjydjJoU8gErFav6I6P0c7/5bbQTvkuu1pZbk/cVo9GZm3mNunPzP69IbMxVMj4oewuwxFCnivXzfRgNKaWRQnJ8nhuH24ANSW
# DATA kuqLvLQefVPzZ8ZcYfXEBFXH8tlrCJumBDQk79ASQBFmr9gmnqiwp7RRABUJv8+WeO8SM9o9K9SNZuOVut+tXdHn0Mlm9Pvw/1tb
# DATA vXN7zc//vnrnzuq/+f99Q/5/e7P+uKBDqS60lANLMTKI/yk4xgG0CflM3WBtsLeiUyA5TxZzKou4IqoI+Iz3R0X91G9Hk+nZmyd1
# DATA Gz5XnTe/5v15/UhyneptNgKRm5Bn3GfgxgyWWewPP8MRJbYcqlma8NdijH+7KeTgIFNelrFilHMIrILDjrfoHurSlKxl0WAYNkaR
# DATA aj1UStkmRuVlOwPSg3+YsY14AuO52xIz/aeKBuhYBcW9YXWULHkEyqvksSEPJPNaOmh1IuvJYNh/Pp4owfqIdB5KdkbYmfkkKU4m
# DATA L81GQSKHGwWl2QX3hALIcMew7Vt9TJYnfNVMJlPanU5MIgM44hRSji95l9FJcFz1A33Tte6fbco0ZF5Wosz5s1FHqwDeIn/K3iP/
# DATA AoY8N9WJHhllQ1iavCfswf+lLgv/Ahq2oCE0AYKbiuvWFk3ro9MJabgjG7Ps9sdMExwxRJTsBXqMW2/W60r7mLWPglsF6bO/8N0u
# DATA 1HXs9e9c5wros4GKVTewea+PABbSa5gPhMnLJzeZTd7Xg83ZsO7DzcTGNjDOsZggcs1QHyOkeX/e3u1tPt5+uNEgpON5D95Zn1ko
# DATA +AfJ6kSxxXJoenBq468VaYGb9wTvtrn6VWfH/Fe8pf5czaO6ktK981foY/Nb0CH9DuzLsCzqGvprNbPBnfw3X/6U7O9w+/5n8kNE
# DATA g/2vv/xPqQsE2eO55qsqz7bjZJHCo7Rj9yPAgVIsSCch+OcU9ar8M/kxTM/aGiZofKHuWqDW5dlQD/CKSXAT+qn67ScBiferY3Wp
# DATA akKLI3UEhtwplOvGc4gH9wCyF6BTEa6yuXqC2t4Gl49DYXNWAdgjxxNQq2uiUzCJC+RHbMhVIPJ+2n209X13PxndqSmys/FBWMS8
# DATA fbi5U/F2d/uBV3+pxrU+gYRth1Tp57DpfiW3JNnIxaaMOxJW9I+ol3xEp+rtt8nAUXp4LjGwv1f7nZQ7/4BD+mXy5Z8TUQOX3OoB
# DATA qeOE3t//xP67eiLgI0Xp0N4MCqRfgQevekQubw3RwL1VJUB4rXyeQP4O4+TRn05HZz2X2tE/EJeFF3mHnepLChbplOQNQTliAjqk
# DATA SUGWBiq/T+f4oAnPt3s7D7e3Hn2izir+Uttr48He9o55sLX9/vajR9sfMZiqvITy+VDFjvF02DYdK2PDOfPiqKMm0nSKScRBM9FP
# DATA iDocODs8JMja4mUqYpIkKiKiFE8zdVma+zl5CaKrz6/Z3QB2BRBg9nUC0kvFhQzhuNXiisa1FwG9i80qTDlh89m3drh6AgjBAdsi
# DATA j35/PlaiuIqq8qORki6dljmGx1wp2F9RaD5AoO0NBxLEPYguCPVqYjeRYZHSAZPqJR9wM1y3M5M22hva6I/RnctbYcbQYHhmbWm9
# DATA ifo+siI0tbRO5omqohmlVLLRFC4oufkkGGQBcNANHgMA0EZ8RhyJLjoKcqxyestM2OuV6nCsW2IkK0HV6lVQt3omK3cWU585T3Va
# DATA Q6L5z4pC/gNKgOg6qNuGz7XAGO6STMp39sbhjxHn2XbSzjTbYSGaBqYmmEMTQgQlaFMtxhrrdZAaCpR7EUhkTDE/68hzSihDKvEF
# DATA WSMSxZjAhvBrcqC2ZhPkKui6/4/oYIi+hCh6YyxJKDI3qYdNcIblv1JAaSa5C5/sp6Av2OWHxi2VMZd7J+paqG9xJp4WSIXLdYSn
# DATA NhdWc58FMjC+w4fqng24F3zvpo/Qita5STlo6AkFHWlPerj4uDdFVUEbuoj2RzXt1MWKdvmbhZoFbaWG31N1WX45mQ3Mb3WTWL5y
# DATA f2vjKf5UKk9cUxcyji9gRZU48GfkAU8M4ifIEX6T4EIqQYTjlkBU//Iv0eT0L+UXUAMyZlUWjQb0HWP19DI1eXiwF+CvP1nkgPQK
# DATA fx7P+s9PbRoVB1yobCkYr0jjpKkC7JWisWIwQLKXj180QCXLybslQM2n+Rk/NVXHotL6c9V5iEybpX/U+F4nfwUrsp88mx+8lX0P
# DATA 9oENtVE1cvQMvL7Rbd/4d6kko5AuOwcld4NrJZQgkKLajz26Ci8IsA6SBJjyFDKa9DrQfaAhXbMVdWXHo/7zootVVtgTuH74R2dC
# DATA 1omQMbvKW2ED/MqB2lWf84RPZ5NXZ6T+pn44h7SZfDocD7rpUX8wOEut3sXMbeN771wTaUXbrYPMnVyqjua38b2gLFs4QdcIHk0o
# DATA j7KsaWhIw0/gPp6MES1Nf7jiomGBBLEY22UYx9aBh8dLYCZ/UzqF6V7pv9CxHWp+VyQccjG1eMvArFHo4/Ph2PF514eOdwhMymn2
# DATA R41nxQ1Ev5+h+fZZ8VbW2P+j+2qvNu5nAXSk8Iag8XAyQ/xHnSVcAJo6enQLMffo79sHtONiFiQliiE3XBUOq2MJyOLnNsd9KJBi
# DATA ACQBfCoI7yEEDCR7PGW6IxLwbQdRUZw67ovqDN7m0vOUIlGpEnjEf+uaznVNYTYcN7gK8D2OKchK9oS+jzicjJG/84RSFXjezlGP
# DATA hlW5sd7Y87eMh0UbNw00kCUt/+GFd7nFedR4bpitPdw7Mrtg4WgTeacu5zx/D0wFbpfAIX6BAsQvQVZAIeELvGb+gp58BtLE79BX
# DATA 4TMlUfyNevobZDqzHGIkcqIg9+UlBi8ycImhUA1UKJk3X/51Wg5GZ9JtAqBOMxFqmUBOI5ZkFMNWCQcEsGv1SeZIqscsYULlJrdQ
# DATA kLI8yO8TKkeRlRl9HHZPVrmv2jpA9FSjyQoyi2EucJ1mHpvA5oMEVPBX+fnn2KJT0nh5ilmj93j77bfLG0Ag9gu5Iqr3OrPmYKgj
# DATA QMx6MPXoyLmOrNpKfFbMPZGZmG5o/AJhx8A+joJk02bjsInwFuwDiSVIaoYPOawXgUOrZMoQoszUuU9/ObCu+3avobbXdghuBPiB
# DATA 1np4sGLMVAhXDCeZOBjBbnqyi5Z8tEkEhZ/hbDLGGzHNqLo3zCkbdxGRiErCHHieQMBTn5uJ39cCPCwJ+oIJ3YsmdnyZ0SYh2SN/
# DATA +vWLVLgV4FKiljNYVuoLyGvQFZuV58ANcakn5YmjDeAc1H3WfWK7kawNWEifUCvXe9fmyJffTvZOcsVxi3midx2cpv5ifjKZDdWp
# DATA G77IOfBwnL+ETt1ncZayCZHdawqArPPJJMy5cazNU8NxWRdQkzIbPkf81a57vHBBhBbdBPbRujcFXfO9QCLjB8aLndhvrR0QYKoW
# DATA gssEahI8jRStWtRdjUrKjvNGlM6Iu4Ct6Vw106F1u3CBCe3yl29RSf7c7vA3+075A3RKh2r1IQWbAPYKCDrjB5qHbh50gT6a8kEi
# DATA kD3FMP9Y7foWBqFaDQk/RgGQoQL5kTocXjCprcSeoCa7t4szBc0dp01OtqV7qSkO+HrBceRJp8HgnZ4HAmNMuo5hGDuWCSd119+I
# DATA jckNKKrHyv5m6Y3UuuJrsMGhkoVm08mIvcHwmVqAFtrBF+xe6ABzSt2L9oqPoB7uc4JwrZZoJjeErgVU48MjND4zPor7Hh13dzWZ
# DATA xAIHXptIOkPyKx3AaayS3h4YlRGi4Rn3/goqrqHdtBJTuzJBdDIumNDHwKcCTkC3s689fg8nk1FDYsXx3zTo3TmtgiEcnHBLzzZs
# DATA FRRqkHh3Et08ftZBNw4lz+RT+KNB20ja8nRosrHmuR/Qa3+fz7gLHTMYO+CCR1xcCFkDOgnEkAVo+GmxOjV1pb3B2/p9Xwz0pBnk
# DATA /cHJAhnAyjm1P2GS0OK222enozTsX6OiAkz72J6/gsNARmgcNzrK+iWyIOdshYdDZByBtRam0+gNcnBRCVX2WpvmKu+b4I7SO80V
# DATA r9QPwJqOMqr8DUyFfw/HCBIqH5GzmuIUs/xlfzSSt0yjxLPSC3kyNfQbm5PvbIrhebIqwxngjAAPaVAmVKcQ3zq1Kvhat76G+n9X
# DATA 961fgYX8y79kO88vnXuVuTOZtuBWhno7VQpUeS62Ahjn6YYFcfB/bX1K7DQ7oj4aRCNdx1xV9hOjggeNKZBbLbkg7R5NFoPjUR9h
# DATA GtPnR3Cus5o+Mr8g9CJUZgJAjkG9+i3awv4h2Xu0WzIotf8ns4HRRLNJp4bVyGrg9U6rPSX2CzMjADlfzPM+GiZA0B/0R+rLN5uB
# DATA n5CDBahw/xQu3XAr98evvUdMl1y7AfR5V717rN3MTT+zuL2MBgmjrznAeuOD6/9nrK7+omp0n4Uq6Z9/+Rf+qFFlj2dfnGj42TB0
# DATA wiwt/fAvtpE5ekIJte7cuc087dWsfxZtRBIfEi7l7yVNbVJhbu07trlla4HmTDvz+AICcc7dCSCzS386xBZAeLGz1bRjukBD0u3l
# DATA y/ffyZTw5V8n6082m85iAewE41D8PPlY1Ry4LljkCXZd4AUsTvoz0p4usdays0bM8oqE2JFnIsYyqJUshliTKCVyvmK0lM9Q/fJa
# DATA 3BalrQRuqQkOLLAxW4HMDqCDvmEkn0xGMBkNY7FyjFJ29MS0GK/KmqZqWL2NB2F0Klc8X3lrOhMTICt9OkOg8P1UjX1/9eByfQla
# DATA k7MMa/WQhhnWxStJdjs4Hlwyc70m1WS6zLhiTqoGKIgbLZA7LfvhFwfOZFR3yvCU5Wfwv1i8l7hSttJy205e/z1S1b9EH5Ofg3nw
# DATA l1icguXILK6tioAX+AV+Ss+ZK/2cH/7KAOjQlHjylHqI+kp4ScuU6lmwQljXzIYrkBjO6/DkWKBdOEX/N8bW/ZmcGvLAQrQc65JI
# DATA VlBBig77R58upsJ/gR6QCwWfuJYDk7gkoy99z4mjdW5o8MiSSaStChRvTSihk58jwrRqrQBSsY4UX1I1deqJ+i84OdL271i5uiTN
# DATA +gUm+QJRyfyky1BHXV/Vj+kJAKx21B8kuSMmHg2Eu0U/sguB4Foh/brsKypiyVQIBEres/za5+rV3NpzpHCEnizgm6TYtvZCdZ93
# DATA WhbChfa6XVLF8Dg2hmtdr24v+AuvZvDyfZ7D1DMLhHWKC7JbNS1Lfnys2BFoGrvseuJQ0GtxKsjJJkL+iqM8N512WJjemWk01Z10
# DATA +tDACkLb4qpY1Bb0Sgh0NE/bosqyuRnV6lV34QdQjLT/nm1mn1EuWGcR1XSZqcwYM5or1yEFYZs67corKIN7sEX23WrIWxrNMgGQ
# DATA 6mVpvFRjbzeYQZVoJj1xmI5neXHS0EGnpvdNX55pVlgF/LUyId3kUtUjmtR1L9Z6uuNV4uhg85tuR14LVCEEFa7fQ/slWFUJ3nk4
# DATA bhf5nPMBNFLOJEHaPBf4Am36gD6BH3fi2d/xJZ0gepZmntkHSzhmH/rGJAUEPxdyjElNcw4LDdJv4x65+aI/uzkaHloE2JuKqab1
# DATA XZX/T3O5MgyToFt/Rp6o/0DhISZO3fic+hoLdUlXksZ/k7c3Eix+ibHtUmb5TDshqf/+JwkYhXOs9XPnKShjgMgcDjF9Q8qp+Ygj
# DATA 2TOpTvtRPoMEgaoMz3+ndGqQFfYHPch8roVwAawGyuTR8Ef5oGe2yz5vguoFrbbDeoMh1oIbQKT5u6mpLm9IZ8zBflk9kMONbKeL
# DATA 6i5FtnfVGAGJRezNA5GFEfyHxUQ5FYcTaobunpeS3axol4sIDndebtKCT/ADg9yAk209tc0O4nk1QRD+dzr5I14u7ct9qhDxPngB
# DATA 9YUK2YEsyVWoe4ATYFbTF/y/+T4WGAvxF6gK/AJcNvUV4FeVTuN8pO+Th8VvGfvyZyTRk19gyVw7ybVendlTsIx+7xsqehCtYv8W
# DATA AYs4lgAzb5m3nXrapyMysw6senyNeJ09J6MScwmarQS0qeU0mFTKbOz9dJd74G5xx1LyGAdrgfXFVn+Yg7qU0stX7ndW+pgPudks
# DATA 8IMi3DzsJZ2FS8XeGFdgVCb/zNkrcPsDFsA+pPHt5eMfOSvH/ZLeW6rH4rhwLjkjnKkpDd+W2yNYgMbC6xhngAK0G9Mi6/IlkcEg
# DATA HzyBDYrfAR/wSpD1Sm0sVwiF0vtLLILNREgtw+NLC3Alq7Yj3aoYGsZzwNJgy/8LqZK9+zuCVmLsZKgV+KIO6/6c0XRdWBvS9f0C
# DATA 4/wAA/23Vr8cGXlswP4bLQTg544pH0qypdauoLc3qDZtIBQSpvcC6wnuJ16QXehoexm7Kzbt4biXdu/NjbAoxfOWxr/svUQfTCk4
# DATA NcgJtQ0W1iU3FXGhEiZ+8Eky8a+BQtfeYBrxZXPtKUI9kLkg004zgeWyzpYwt2m+5lfrFK6gUnBc/mSLrmeiWQknM07gZqS/1RKM
# DATA vsLhcmnAJ9QCOQPLlrkDJknNmpqJsfn05kdTjga8RAzkf40hiSrKtAXt+h6hP/cuBfeBzHDUG5OiL//OxDWAccEpbrSXnyErkwpL
# DATA rcX03VQ5OxAqTj9H4erP3AApq/kxti/cydXmFvhCl9jdePT+7t7G+qPeh3t7T3Z7T7Z39upIgcfG6pKcV9V1YRW//8wI50Ltayym
# DATA v0be/XNNmpGkYyXJrh6ZYgZ+mJQLtMYTDzYgw/3bYr50aENsb1mjf13VmiUALu3lVkRYwtKD1SRVqe1DWl8rw13w/c9MQ9JXnvzR
# DATA BqGEi74ucf0OmTMED6Q69h0rCBByx6Dg+Kaep+/vbG/t9Ta2HvYebj9e39yCK6a0HomRP1nf2nhki+k3VugF+wYlShfxWeqhN4nk
# DATA qgpBVpBXt9pC5KWkhxY8Vq0HHRpT2OLi00bs5bVuXdONO2dKhn/6Xu/J0/cebT7QU6EbwvCAMPjIhUqscsLdH5O3lpmXfVfViQqe
# DATA MSpiUeB/2X+RtyLQb8aPd8WAY0X2amTjCJtYdN9wQZ1qTrK1LuEpSF7YlZZjz3bdNZbkWkSzkosHQzB0iYhqUk1SV1wEzwhViTal
# DATA CPi0EWmuKciP07PwFuBcE0rvApcWXnWDk5fjfOA0GHNmlDcR94tmfBNmTUc/fZCJbbYkxvnKBCJ2vA9WrkADvslDeB6hFZ0KSnHh
# DATA LjVvs4BAPdYoS6ULHy8NLvElZxvXjgx8Fi1XxF93Vt68jeUL9XXwDVcAMO2XdZIdHtnUebCPFlX8leFWou9jfplcaiW4/mtiSc7l
# DATA ugcYI8DBCCIw/aHx0BCk2MP3JAYlYhO4zguTnVPtv0FPUHzj+VB2QklsMV9QPWRX7ybSfEoKcHOBpDLQQfTpqxaK+ov5JPUDA97c
# DATA wijrLfVRlMlceFi2oLFJe36KWLEeWx1/RdT6ljphccNd3eMru74Fro2fuSnzfnm/JA+DCZvzLk+pdSfQuxWl1C7+V1j6uo7hRDEC
# DATA drqlf1C2BQtg17cHhnjW+Qyyvyuaypu823DonTwM2ZJta8hDZTO7Yl8V3bTJYY6lVNYSksz6KzinqtQ1TFbzhBI/siEu7KHahQ90
# DATA ld2gEfRsRrVNlzvqeYph09VjkIHrSN3KJgWpoT8xMVKdeRXqPpIDwo0b/KlHtnAmpNOaDExopJB58egEDKvT/BTO1HQ2fKEIHP7M
# DATA Sj3oI1Y89Zfjkl3bt813viOHm14ZbEoMn4Q+CSE7TEUc8Gl+V8V9mpJkw+9bTV6JOMDlUKWIcA/zM267lF9nFIyFPs2ekpLCfXtm
# DATA SO7FlDEkKz65ooywrKKriQtlsxe7Z5YJAnIZD2zoPveyOtjBfulfR2uM9Vq3Rv8jEenUqvUhpQeueplb9XBWIoHqn6J2wvN2EU3o
# DATA H9lKPEdAXOamil2pW/fpamL3UgWmNqjHhPPli1Epun87eYTYEQSauig4sT1hBqVFMl0cqhElT3ceJYTMR/l6GAKCkJDUDM/yomjX
# DATA 0/lQaA8kkpzlI8oDM2YSwJuXPAJL41v5syXAVKVZNspMGVyth6M9HkwVb5H0Ue4IXRdaUrWJYuPx1vpH6z/Y6JH2SU0d+S/HtDq4
# DATA LLqRzMHeUZSh5ojKtjqPCOGKzN+XdmbjL6v92cJCB54FqNaRilQDl9LYlHZcTCU9hz5F9fMJA9+gbXZJXLEYqJhheabSEnyxKIE1
# DATA H4X0J07L7QcHIb/2akNGAu5+BuCBYwFtx74N2TswBtbG7BYIY3KSD2c2spqFYoLqeDVnSBzFuc+YDtjgbVMPWPbIzRgsbuZxy2Dt
# DATA OuGJmAeaohOz2Dzrob6cKZpgQ3c9pz2ZnI3ibr34ZBlsL+OUl4bmUtoHjr9y+mIGmeJVhPHu4G8nUjBWzCCDURIJRuXOC94fevod
# DATA UMoaq8q8U44V3dP1alK0g1HKUUZWdeY25yjEyu8yHzwhHunrG7K1jdKEqZPIH7eGoiSr9TdCR5e5CDtsOUbBGyeEcYbDpFzxPpoB
# DATA sEbSt4iTvYCmGm7h/PYgls2qiJFl3nBBbDj4nU9N1PZR3lKHdJbLAO9BPi3Mj8PFcDTguHh1vUC1CnhAVIAe3Wjsp60BQ1HyNJHX
# DATA L1WJ7naoA71BabdcxF5vggJuWzZbUemNmHh/cFYVkK0TerM3t3aob6BqvRNioFrI+rbqRmMfsOPzV/nRYt4/HGFc/WYahY8HF0PC
# DATA D8CdZVpqT9XOyzCRtF4H1Pu3pqQNRwIFnQEqAemGMIChifD4k8W8e3t1lRXIlA5DdHDX/Lnh5r24jFOSdEshpyQZ/Zq8/hUZM1s6
# DATA Mu3Ln0a93mzs7Ocadoiwqdmf7p9QzQKed79WBxGx8fEyx3RJSXtAtiQYNEdvlIM7Ek2i2IoDuiXDkRjlNM9QZz5oQbV0X+bQiyyK
# DATA r8v16Sz1NmxgHYQP97PIbopEG1jc1tpMsqYFQzI+EYfOASXon//mbPBqrG12SltcsRlJiFLXJiKpwmiAabFwHD6neI9GRAF5DgQx
# DATA f3fTwHtgaqWiTVOu0/BGoPwlV9XckKvgSjNH+yKQcFzIl+DCYLzVrdGcKojgZPEwGMjI4vsWEXQUqre9GKOX3umwgGtTb/KpV13o
# DATA RuUKD1RNU6BhMQCW1wkLjNXU/Tsl2GbKORVBthYHR7oLZhbr2nZ1qQTihm/Z8911T3REPCKfARKHmOyrXdhDJW19whK0iiMGdrSk
# DATA SRHz4pw07aFZwt64PfIqy4yybRkdiAoBjjyFkeR4Ct0mJEQ5D0CoPBnt4dP8TAI/X5IWWzRhEe9m5rEOZAPHUGq1vA6d+Gd0MQKu
# DATA 8x8d1fzXf1rtRT6Ak+MDKmHrXHQ5LlCtytQNXOv6ZKGuZ3uQgsSBNsfQ1Z8tAzdvJzIPu/buYl8xSD5hfFUds8iVD4wje12Gtrhg
# DATA 29gFtrahPpBsSB4h9ROusYGhDQrb3rQ/1CwysL4gm7MPmwSRRoUdyKdlFgRP30MSnc3rU5LCrHzZbc4ylqkog5IfhsLRiuNk37dI
# DATA KDndu/63yTemkUUymrK9f84a5nM95R1vBZqJnAMOKEIOLx5nbRG9ob5QcypLAjKwLHER3CTqH3ad5ZXu7gbVLjLLzmYVjZh7f5Qp
# DATA 6l6hTNU0Up7NR+IwhKzk2qPRGa/pC3WcAIRiU1T8Y7FIC3/YtQjuHNUUhFNnS6bGyl9k2JNyV9M18F+2qjerw0ijbj2B1sb1FXfE
# DATA zQOGMJXiYHnTPkWLlaTqPTkzGHHFIOgVyMH0/xVfRcji3iwf5YrweswqNjitddFGSEeGdwG5Oi6jj3Y380G8LqKgiqz9NEc0JDOd
# DATA MihE1nHG0ERKgSzJg1h86MCKuJ8Z83s5NiLV5I/UKLy8ifXLRaulHHCoQJf9LLFYls2NqQU9J/jHFabK/fTNJkvX9ZVN1/JzViVu
# DATA l4Eo1tRGRuQLE/nR1R7MnehtmQEYIdIMb8D6Tuyo3zAJFRoRUP+L1ck/ZKJeSHOs9cM38/nRTSx100aMYJn+oD+dM+SlF0sSvx/W
# DATA 1DaUpmdzlKEmRxtn2cAfDcGeZDC/kZ1Yusq+qnkk9YKrbIBi89SB8o7cQIP1DjVBabYMYkLrioKAt/pso65uKWBoVioy0p5PcqNy
# DATA UUzkEV71NTVXQU29Uf9sssCYLYeTh7ym5oEM+E0pa49eSGBZVuotBYvl76nvN/BPRYrFldVRVbo3WZNVydDyWmmV3hBlz6TzK8O0
# DATA sUevE8Wp9RYkBtHpId8YZJwAPCur5VL01eBSoV7Q65m6mzzWl5I6jpnka9hkMJ/H/am8gyyDAc1MckPKdY2KfSInnTr6IL4ummU7
# DATA 8HwiY/oiR4/aCbd0XwmaSI1tZ+SFL6tQflsWd82wOB3JH+2Kk5rEq1PnrYqPkZZUZBNygmpc7qAeNNKb/enwJuB93yQ02pRs4dAG
# DATA 7YubGjdrCign5Ncu8ge30djVo7cN7x3yvQ/VjI/Uu3ONbT3I+wMGZcepPZ2oiZiMh0cNUJiv3SKEopcnAEYeFHjHfN4pz/hO+S6x
# DATA S5TQD720tOXnLqa+VOxKzVwswbqIzvRXxhXejH9DibAtVi1wNlATHP/ocDI4cwGodU9RE9aAfLSclhZmqxzy3EsXAPUKTIzIW9p7
# DATA ujU4vFWl921J3rXD4tFEHZ91cDACw04T44IrINJJ92LVNKhtAyUZWrZ+bhJJkfOwTof7U0ix+1sCd4EQ7t9hzOQvQRMXEey9NWAe
# DATA JPNit8EOV6UmIpB8AgRRou8sDxOvoWuVYoyqVAJptNIiefp082Hblws5+zD6Wyk6RO0fcejPndU7WRVZqL/54oNubO/iMJtiypvu
# DATA VKhhyETY1iZc2FAWPJLFKM+njVvMKOOqUwrW5HjW33oh+RS5r5WlvJo/ef1P6u+/e/0Fm0IBapVQemKZoMOg2V+bZCw6/wSZLd/A
# DATA /HlNyDnL9ev/m0Uc+OWXfwWhv366GBhdGtHRhpyuXO4y1thvTPAaFlOAxWj0Z88Lm+QOfgF95ZTnXa2jTj3VM37WJnsU/unofPEJ
# DATA aCVtSFCkYt3LNNJxU311FWbaHGsPbZCaVYDhp0XMXJitrTVMVEMzh+iSJt3PrEAOqkrh3+312fMFbJ8n+KYh5NturzeYHPV6mfiy
# DATA DZ6Bff6kkZqepeDgMAG/j+6+tgwZw5DO1CCt99p0L0aDOaaPJwYQLtaguikC3mMTwca7TyjNpuL0SowbSPNi/FsrqTjdddJiNmNC
# DATA bXWXlATWMlKnrbdu7Ex15XA5bJ1Sz2zdZaDSNepC35TsflkZRmTmYlW1qbu6vsimkNAW90xKF/C5WgrPfqdDvZ7nrSGK5xaSF3Zr
# DATA 6hkW2Grg5B6MdgOEShv0ALsfPXKxLP4DpYtG5lCM8cTF32x4Bw1Irt7GwA+JZFRC1HOTOZFhZ3pc0HmEpoqAznN7idinCTVSQex0
# DATA JyUm6BD8YTmPAH5Cd0x3DPybFoF/8NWTf9koMX5g0Ebkbwpxxt8SzDtMKoBJsL25z8pJHYWhafIhSYYkJYJ8yKwMpNI6PhrPRw4L
# DATA c2zCHr0tzcSNGiN0AaOkdI1UcWzVlYyTcj/Y2Vjf0ym4dx5+tOOn425SMjDbDN0NivbxABuQeaHTlyleDaAFVwDC0bSP4UUD/tPk
# DATA J4+2H3y/t/GxK3a63DISDkq7BCX8weJ0WkjCv3TTaBVFM8nHBXhi94uj4bDL/pRgjhrPu7cyYEBqYXvoOtfr4X7t9WC/9Xqp9UMt
# DATA hs/Hi1NccPizP2rvbn6wt7HzuJnY3x8+fSK9tOg5/dOgCkwWyhs9dc1H177hvKEvJ46gQxxRyiUNKY4aGfX7+RmJohGpnMSv3TNF
# DATA hU83Xg3nwl7rQQHmVJnBoXnADuy4z7klT4zLdNjc67+3oqq5jBi5NXCZiLrvLXHZQ2AqCYTCsDAQRvm7158jyuS3/u1/l/zfaX/2
# DATA o0NFN6ZnX18bq+p/9+7cwX/V/7x/b9++8/Y9/Yyfv/32vXvfSla/iQlYgLuwavJf6fp/+9rNRTG7eTgc38zHL5LpmeKj49sr169f
# DATA 38n7A3XecXuoOzrAAiHMBzpz4829SOYns8ni+UksgEqVb6taVpjHaTle/wa7ElAZoFiDuX6qru54f+af6hp3oi7c+idwAf33pFhB
# DATA ZxO4iKkimpWCpK2LzExjisrqP6FN/be8znvPnL66mjrzdDEcUB+YYOo+4MVSUXl1W1aM5WikBpQYeyrdfs3V0lx31KD5Hm7SgLMh
# DATA REkNp1NIrDQcqBcy5xG5nqAAwCFG1ll9Rbp3Vuczx7haxYeK+WA4bg+L/nx+1ggd5NwRpI/JCTQRwU2q2tkQXNRJlp6MMb1bn/DK
# DATA T/X3ncSVhLlLvPRt/rdBw0YeRSMnTjMcTxdz/dJM79ZkJycVua9WBcWKfsfaVR4axaLQmx4Xb8B9BW9qSmqZgrkDhMjT4rmafnUc
# DATA 1JZvQnJH1cbS+YGGTf3qDzBd54P7cHDwuBxTqBHqtyC8yw5mfTq0Pez1huPhvNfjnpFydvKp2gipg9pilc10XTaxdtBXx7mb87tr
# DATA B8lz0nobEIULo1azwXlge3NT3rsJ7ykrPP2ps8JHPQa9OXqqnvXtHKC8OVnMxRlQ823q1jWn8fF0uxriAs0WtvdmoGu33m6vqv+3
# DATA BoPFDOJQBn50OmvpRZ0e7+SnkznTukLf6Ck6gZa2n1Bq8t3dD5P5Ygwjg8MAJVIZXjQ6buNa4l+4oLSCJqv7TZDb8YX7Fe9DdH37
# DATA uPX+ZPayPxvkg9aT2QS8DRO7nPKt+gve2Rm4oLmzSV1qTBCnC7hwO1TL2CEOKIjb9vzJY2cgKlBdAopz9gSG9I9aamfncydKDBNG
# DATA iXkBB80phnuKsM2b7Md044acxwsHadgshrsXuOx+uk7JXn/EUfKgYHwvV9fXGdI0+7mfU9p3tEXDRWkuUv6o4R9o9vWFj5EuwrTQ
# DATA moj7Eb7N2lw2i4/jASUhb+0xnLI7Ua9aL1++xJybLdMq4ZnbFsOZdUz1iofkikLDtppBxGTjtkBvgZP6wcYeW1PXshousmqjhDts
# DATA R+wemB+w2uHWgQnswn8M2e4a8u3AoYQ2ELzyin1NV2tkCNomdmeZUczNdu+apG7f0gYpYZcqM0sB9jNXlCXvJv63y6xFPvECEU73
# DATA BnIQq4vo7Hle4uHFbNlJ7ko9ifkPX8pIZBzISIKIWneqrIQhDquLDmT2l1cz0Lg7t77bTO6u3oL/3Ib/3LnAYnrDvpPcijctTTmK
# DATA hugPstLVD6LWly0MbubkuD8c5YMOcoxEe87aQWQycC2yEI2ojaqZ7NHmjVmsKibv9z4r6pNxjhpbnpj7YDYEh4lTVfQoebK9uwe7
# DATA Al0N/Yg+6Jy63Z1OKb7IGmPCXO0NjKQ/Vht97iR0zIvFCA7xYN7WNxbE5fOqbkIBePYj1Xp7MT+KqbJKKxsWE0pwTJW1Oc6/kf4Q
# DATA WO9bq6ud1VUv2oDqas9/BJaIeMyWaY7L6lrpm260w3y++It+oUs0/NJt2+fM9pe7qjr9Q2FXHL/IZ0oOLcB5uPiTRX8AMt1k3qfk
# DATA rwAV0h+Oye5gfIrh5ueweM7tCrWQBV2LowJqgu8yMzWri9EIwekbs3R/vfXDfutHq63v9loH57ebt+9dqG+8iN5S+ZRE3sEkJ2Z9
# DATA PJyj9D6wOP8JzYO3MWe5+hAjjUTO595pf4oCCt2JQEBZf7C3+YMNNDOom5e6O4HTUPpwc3f9vUcbD1EOG56q+yQ+frT5eHOPnuav
# DATA pmBLgqcbHz/Z3KGnk3HvhLKH2SpMPi87d+y+YpJn2N4tnZHxp+PJy7HWCyS6phWC5TgFdEbVzgATp9Ois2uW4sY9LEAYbKtZ0ysB
# DATA n/Xms/7x8fBIl5HLupq806Um4I/vrq6+vfbd7966e+ftO6vf/e6avrVgKexBpNCy0W2O0eU14V6ovbuAG2xhFhGci5+foWwWGVkP
# DATA du+8p4vRINLxhJ6nWXsxnSpZ2OKD6frMDWVru7ezsauor1rLh+ufwD8fbWx8H/59vL219yH88cnG+o68rJQtVKFam8zAQRubT2y3
# DATA yGeoP4NDh+gBB0GPgAtgQ9J0a0Zv+3nf1KPR/PGz5DA/mgA0gSkojwFDs9OO24eZ3Ndb8uBA7lb7GDtkdrc1UPiNb2/1Ptx+9BDq
# DATA PysSfQbuo9XvBR1X4GsD1mqbGxzAoucvLR2xBIos6oZGUU5WWG2JK/LDfDZRDLQ/LhKIkcUDy8AiklS0k41XJ/1FgV7zR0eUduVU
# DATA /U6ogYQPeNu54MJmfrfrN2oOnJrNNd93hucZ95SlMJp8XMSjqnBhTKEKp21qtkXnzLk/6S1yTe4Rz9/MX7IdPbc06VCp3Tf3LYxO
# DATA cryYL3CpxmCTKxJ0urV6JXm9jm1Va8GDblfsoacFeClR0iYl0CQ/Uot7X8nLc3Wtpy6e9s8S1eqYeEF/hAgQSTEFgV/Tjv5zdEVd
# DATA cVjxuWVbHfaU1ltcp7g3tH0dLrBWzqDzQK9SyjtjaRA/1taYW4rYtdZutW6v7d263bn7XfV/PwwANVLu6SNYzfcgZlS1xyTceber
# DATA CUfHTCx4TCAL2wT6OO6PdoGvIzASiKuYNROcuhrI77MsgPxKhRkP/K/NSBQpZJTONMa5SPs86PXnaSCm7eu36wQo7c+d+Fbk8hsi
# DATA gIptgZ+lMlvQQhDTLrjHN7hUlrTUmr4YQTgoztrkj8lDoDjpDyYvIVy0EMOw1VyGfE9Bs3M0GXXEWWCRC7WuDE9E2mfhzKC/U1IX
# DATA Jhdq6oBjCMJs2F6TlwP+fKoWDvRODTEUremzA3yin2BJOVSveFHYoi7EhO6bZn08n34wi3df0ApvLr2vayGfPxpl5mcOiYRZVmu0
# DATA Td+sGtJVOYrcfHbW3BZ0T93TQNeQzEUzhz5+B2UbddunEvDr9q06fX6i+2r0sY6oKsVUjuZRf6KoOss5FaNLOvko0RDhFAWmgmCp
# DATA 4j3bmiThFpaaXZk/SEj9DgxOuVbbyrLCCaqn3mvikbURu1OoUzUmoPpzv7V24O+TymvD2r3mvTtwb1DNZXUWRgZdkxpX6/v6SXEC
# DATA ZiLYEaQzHuXP+0dnEU9ZnsBweVKsAvcdRoouDsPrW9NwNuNfh9m6+CYGtpnxIB/waL6dPDBLkyihSG2WOaootddakr9QY3h5klP9
# DATA p6i5QQ7cB0QscIkCCYYv5Hh/JEo0zEcDlDKdK5s9OCFZcSkHUlM9WssvmzEGVsa5DgxRZDxu6pVDkviNnheyIuhtBj6XINXotwgO
# DATA 7t+3cfLx0mqQrqPsex2zyFyTHMrUK4sEZjtbt5qc4fMxsqPzQs0s7QRXtVE4uUgL8mFB/DJzeKJMHKFKL+SGAo5nexj96ACJlu6W
# DATA DULS5KcHjTb606Fz9dZkUj3XWt0Gap8gyhCiLdDMfPPwrKX3DsZmODQBRDITNNY/zsEwZs0EEvXFmj6lQ76xkkqFvMDHoKGoZVF7
# DATA sEc8hsYhkusewtHS8TYF6plRXgT7Dlp2IAU32TJgLi2PnhwfF7lQk682kzXygnAr1WhjS+fqe1RjV2sO6SeiK/0BCnfmDVXvMjaU
# DATA ceMIQPiKIET3U/zlZml0XuDmxi/CgAgoaFU4CNEDOS/qUVWcfnY+0Jis6jKHhmhcofukDdQP+wlCGSbq3j2cDFIvnhBcjBmLdZ97
# DATA cxDGp4Yqp4wA5HwzUXm/Hy7IWJKzKEZNY0hjgaBu0AeTN9ILxszH4EvaiPUju09zoe8u8CPzM6liCYynxiVx+3yohOJPfVboTAh0
# DATA U1TzbqyWMnWKdoHUw6Y1spxf1Hst6F680g2sgu+goPTOwTjFOg106Xfwxtm/qUUtayyDcx5cR59W3rgd6sOFQzGwiAaJW4w9x34M
# DATA 0iOf0MV8upiX5bMssyeTN4zpMmoDYA0OwZas6jmcgDcN1JaWJCp3Gld0bTJ6oQ1/piyDaxBmcsHwfujwrVG8momPvDE8Ft/LQaGj
# DATA 8fisId4qXgD1Z3VUqmpc6gafgJ3gDC4yzgToCLqifXSiOtQQRFZ0jbdTF3wlaPz0pGe8HaTkK4o5HAns78LdhlB3Hzzd3eutP9ns
# DATA 7W1/f2MLiOuOTtyKPlBkHk5MQkatIu46VT1e3/nhe+tbvae7Gztb649R/aJ1pv2BEp5UDcalRySjNGJ8vLon67u7H23vPJTV6U+g
# DATA T2JyjFMB/zQsAyQ0wzOwLzexqDkWrJ7Qf8o7Xce0dsFWeeSvIBNAHHuPKiK+gFf/AoOIrQIsyriGLEq06BPA9bDseT8depKGvIzA
# DATA NrTyT7erHbzpix5WaAUfqj9brgamz6m8vVHheYF6BjLLr2X6aqyumKDv3WITY/+Q9faK4Y8EylyTLJUFCwv7VmTVbArbqIjknPbP
# DATA wFDblKpd1/oSmRx+aPWd2nVa38nU3QKuZb7Vl0JF3NUlGU88aOo+Cdn/IECTNpVJ+Utj0OlLiy5kqsxq815BCXAqCQONLP2D4fFx
# DATA jphndCO4j41O1JwBL1ESr8eN0cfeJK/nruCx4LlP9eSrh/pPGVvTiQ5XgHZrO647DDcOUft7NxNw4Ch1/cbqcFPZLnsH3BcoIIQh
# DATA 72M+qWSZo7jbQ6171DYUJtE0relFKYOWMNKWLdOJSKn3MGn4h3qCGxVztHb8nXuhlXpgVzpmQaGTnFsh4wKkw/7gTD1UN1gMMF3s
# DATA X9cLcp2yPS00xAQU17pdytVxpMQT+nTJZ6CoU2x7XnDz1P3sIpVdROUNegUy2aDcIKqKjjH820Q+hidTXcto2JNZrnrw/GRu7OaS
# DATA I6r7OgnP7WQHLR+JXQY3imcwO+spoccPyEgfqtVTz01UIBnmiQyGR8eN8zcRNmeKsMKYyakzfSBdi9GYPz9RhwS69j3c6Yn6ANgc
# DATA 2hfOQGHtd+sBbNBR+XghoEx0hqUPUMyzdhhU2AeoFOUF1w9oGvGXzY2DMBm87vKihsQAbKCUZInJxMF9bcaOkMVyum5hH6tprXWp
# DATA jUA6Ri91pe5WngRVIjzQYbUUOaiGaZm7N+OtfTtZt75JYF9R8u9ootgt65gSA8xCHujoSAygJeOjIWBiI2h4cqgE1MHojO6A7WhD
# DATA Tnz2m09xfJr1tVdzL35dxbzKj/IDHi9psyH2eQj7e5bD+Zuacz6f2PmIBvfDVjdWEJt+PRwTJdms33VdtT0zlZXHXOaWs25921ds
# DATA SLEVM2wkO5pfO1hTsb1XwiT1APiMH0TZJcvCEfYouHeEwbEylFkcNVXKDXc/XL91997u08e76NdCeb44DKJdnPTVy8bUg3k9yV8N
# DATA hs/heKKaJ0HmMaUkker3s3FK5iCUgFEfL25uz0eTw0Z6g0l/lrk8lCjygLkYT9N13kLXD4DVSc4oC5nnVEy7tTll6CEUsFzHX4ul
# DATA jK4/Q501mb/uJ2K6Ua9UYNML9Ris7yx6MZ9Skh8d08kAD1UaDUW/UhR6GNOM8hA41KZ+KPj9SHFBdqLflLTiXqVqtUSag7oN4NWl
# DATA BVcXHdyOnnNq0vpq2rtr6oYeawSltDA8XPp+ad2hrUy8LuuOEk9aBM4Wi+uO9eQMzQSlUeDhB/om1OKbUNXXOqo7GtANO20NteTu
# DATA HRAe3V1dFfKDDs62k91J1v6fn/yvd8EPkO6bxqYYudOZvC0cVbs0unVZ0Okl7yIiMhXdh/9wd3vrIWJRl15ViOBc7cZhnhoigzks
# DATA SKpE+RL0NuSl1xZmLkEAsHklDQPMqaqiy+FQqtmsPJB27X+EeFM/T8g3Hv+5tnr7zq1VN/5zbW3t9tq/xX/+fuM/t1+Ok8lYCdNz
# DATA RHQa5MnzRX82SNBecT/5NM+nGOUEB0zxEIRUQL+UM+sD9UIdSCgejQTFGx7n2BIhnPyEYBlMXKY6iuOJ/jGccga+N48MPRnlr+yP
# DATA xXw4Mr/mfRPraRPemDjS/HQKpGJlZQ9cDBOd8xD0xIR9h7OVruxsb+9pTT0hp5pyLYTRM9gk2crDjffXnz7a621/tLWx0+Mv05uT
# DATA 6dx+lK483dr0aiyQKA3437IG2hoGK1t5sL21t7P9qPdkZxuQBN3aFscvb8p0d+2BXyMs0WwCPd7d3Nu4ai0FCewPHm1ubO1duSuj
# DATA IYUEPl7/uAcV9N77ZG9jF5wibaCMeQnPlQiNU9jb2/gY5zdN95+Oh/ODlYdCmrNKf9z6rM3CNV1Zhytpd5zPX05mn4J80GaPoAGk
# DATA B5jpeV55Dx2zuqdKlhmiAZvLrexzssGDFeCZXXVhhDx5Kxuv8qNdcDvsmjPJ5zGp2jg3sVeKdmtY2RVyqcRuAqfqKplnZX+TQHEP
# DATA Vj7qA6977yzSMTUXekk33t/8GGZn387EFswExjoePIPMtSPI1KEfKWZ6CCv6bCyFYsKLGNAkmhJwgopuqpd+/ckTaMlr6AGubJHa
# DATA DcJdOk73z+2XF25faD8kew+exDvC8bhcjMwWtkPWyHcDRCc3GxZGlTmQqeQc4Wbrou9Q9uAQNKBmXMVRfwo+rD2SuelhRTJUah3/
# DATA K5Nx6VsK70AnusW4mhoa2R5Oe05JzPc1PJpLu5MNKYGb9fDVKEfYntUE8dPxxbDo4YY56hdz9/ECE4riDcq/rUnAwvWEix1xyO/m
# DATA E6hHzd84n0tXo9Qxv4JQSG2ZkBJcPITvKWhIsFJEk+ipGmJxQn9aS63nh6A/ROcDbeSmhxxsx2ZOq5lTh5XypGnd/ZBSoRrJHlmD
# DATA +vfe3bu379KtG/kVu52Q4imrmiStPmcUBbudsSbtNId/o20Pr/PgU8I9t051WAQxo1YsQvbcnSfzhof6JiN0Ks5kzQgwAE6z+Ebt
# DATA mMGwAMXGHDvuftdeQG7bhl2+bPmcPYnPlXHup5AVbkdMDNra1R1ntADCwa/hBYg1crp5J9KU0R6kC164E+12Y98mROAaS+Arrm3/
# DATA oCpoabX13YPztebdi8b3Ok37Kztfbd5eA0dE2ZqdlkBRYS5l6DlB1gYEN28VALyFAP52xgi2Ifd2GZyQxml/SkFyFKPGvpTNNLNb
# DATA DnZQjY0ij2W9ntsO4pId5ur/5i/Bs2oN1wvbKF+rGTiugfODIjqCMjSTw9lw8BxoAMbM49PuapPPHhXiCHRnk3aNn4MGGNb0FX+X
# DATA HlG7qZMfJ+e3bl04fjD85t3k3h33OJafRW9+yyc3RmH8Tc7d4DmBjqzd+o7uSbWDbLsDLrLNtbuwMQ8pqfsh9EZXVqc/D1F44k+0
# DATA G3v/dDjCMI7h9B5GoKedlFy2LOrycJq6TiHH6Tl9eJEUwASTcyx+gex+Ok9Z50FxON2kkQ6Hx6gtPUfVKeiiSPEqw+rFqMSS6gFS
# DATA /sLENIEKDH7J3UyNUyisqt1xseXFKDZbxKxznXkkaUz4WbHYhRMzP5omA6zy3FZveo1gK7ZV2W/mR12X+e6j96Q8L8YCgh/LNwGL
# DATA FoyCKi38Lp4n59ebyXVaDCBAShbQxzPLLpILp+fcRdlrJgbHSq4lN7shiBrneGW7UPWvAF9SdZwSVDm0CKuDxXosxt9Pjkf954WW
# DATA v+6rVlfAGoG+wqBhgmroM3UhBGPVyWSitU/T2XAyA0/q1trqfTVi1cEz7vN99ZXeeNdHk+v8WD09mpv8CbSkg9lkqp6f0w4H86M7
# DATA SXbH2kki5inmyPnq39sxm7fnvFGg/nNekQvZnRx9FYfFST5o6lT2R9p3i6Lp4PZvKjzN5/1kdAed/5U8+uJea3h0qqiU+s+LezRj
# DATA qvfjQWucD5+fHE5mrQImCAKQ5MP+AFxY8NlMLUCun8DQFFlQ0z0lb8Bbd+9etnFHzT6e5X21sJhjd9qHTG+t+WTSOhw+J+m7pd0N
# DATA 4fVMrRv0RTWgPjh15pnWy+6TY8JhKdkp+u2SvVJjV1x5pc6ZGl7Izqv/g/uggTU+AjObsYowewM2tsLBOjpSP0CkShWv6T3Y3tra
# DATA eLC3ub1FIdssQjjMx1aC/qp3CHHMPISwDRQfn8OHQnsMnUEnWRAq3fIxXEWg5IiqD37X6s6W4n27gAu34tGUjnoPejgfqA1HHYXy
# DATA sYRuHlfE0/Vs8FbaxBZiSaOdzkIhPRP7prcBCnl5xmXHQZxN25rx2NBedMTDoZKOgvJso9CCMeacyYa2JUajz4ZqtbvMjeHln3gT
# DATA YlduKCMppFuEBOYvbXuIt0cwQN1QFek2vImjjJgFu1TQptrmjIYyUs+6NeMMaEMuf25SvLRZU8PdaFPxNjt3e9kLvf/pYawi0yEP
# DATA jy104UBhn2eM2dDhDHF/qdTmID3Y76zd0qusL7gkThDFNkKpkV0x0K+H7EvN4shIU8IHDyd3fDwnuABCbMIPaH5zeIA8Tys03Ju/
# DATA rqlNHUKsFExiVlZtkboViQ99CWWHsPG0K0N/TJIOLnmi6qbq9Bntj4u+piGN43SQo/N4yLqfUYqWWMdRa8EyAAhlOGXGIKaH0zrC
# DATA /x7jf1PW7Yj2s/CLirKczRZY6svheDB52QDUIP7bBFitIxMZmFGrXlIA59FoAjHPGGClRvVA8bbDCcqCoHoHCK6ET3xyNOsrol60
# DATA jdLmaisfXbCq6mqt+NVWXZwENUlbk0Rd1tUskbFhCH67qLcEl5f8FTvmatVnofjdEKCxAX+5clIKnApvSlIjBaX15gedQ+3SxgLA
# DATA BCrA0+nzWR/PUkLpC3lM6C8GfsEa744OOfqEgtoCdmyiU6a2ZeKCst3YcBGYIZNaQnFFQty9tJj7TIB6Ub1qLUDwgh66dZO0WyFf
# DATA yrqy8HTRSUdgEzoUSxYrRZn3O4g1c5HGyVp0oWSjapau1iLPEfy5dveU+qCpgEwrwepWDqwAaG2jHcLg1KpIEXm128mPFwSVlXB5
# DATA fT8eNNESNZn1MR5EW6Xap5+CJWgKjj5dbIoiPxBh53j4qpu2cS+2Yuk1PNTv44FF+4a6PbRvaI3GTBopq/jTIRymgzQTTgkDSmTL
# DATA 2NQaCJE5OnNO4KSguF5OZG2+8+WFQiertyV0QnZAg+fMzvayiziraPu/gg3LLus3fbdXPQQdExou2y9PhkoGTdUzFxBJPeiUpdyi
# DATA QQfhPfo5bZvgNceBe0UwAijyNdCxBgh2vYUawzW8HihJLFe/lpRHAJY/SFYnq7duVc3P0zFEfiZP3/8oEeul65WR5tSQToMuvF7U
# DATA dZFxF3Uh6oZP/uFpe7e3ubuz8UFDf6X7iqORD0sG7H8XjvENxklH/Ou23aGUTcgTdsrQMRHsXZR03p9ucnB3phdmwDhBrd3y8tKX
# DATA 1dHQmBeuu617F1PfFEd90KDihKAwKBTrNxW3egaeY1RXVkmBYca5J5i7ajE+5dkhv9QiRkgdbZqHgkNcgmrUVJl9/iX5eCtJuZ+Z
# DATA n+eyoY41Za4BBrSY6kytsTUv/xoSkNX4Cl2C7aTHcUtttS1ADz3KXc5ety1GZsFVZyJeJzeT08Gwc5Wn/2sYQeko4k7Q3obgPfkV
# DATA rbnMT6WVsMwB2SiiVbJX4YHGGwRcSE8nL3IHuO+qHIqzZHQsMbicsUVaD6XzpTC1qF+3vhFTC1JQx/4YsqT/cTiwGajDlQyvMOup
# DATA 7kQ9vaZVFP//a0zaf4fs613gXpdg3/FJWsZUhZOuYnGI7eloH5/5HP8BNfPMc5Lhpw67f4JLwUa0BvDJfut4vfV+u3Pz4K1MM/5G
# DATA qWX6e5nPUf1VwV4unaNwcio5rr+TNHXAxkCj6sKmAn0iEcJ+dK3LtAXu3ERBjLWbqrl14Bi88Qvv9NcfzWE+mkB07nyiOjKZn2B0
# DATA L+o4ZESxorkxpyimtRZBXV3FTZxxhPw6jONGYz/C2A7EzKD4tQ/Z0S2zA2/K1IKIpfMJ8sLxWWpYkfpvJkDd0QtNHtylzBeHwbyI
# DATA R2GjEGpwd4/TMvqLxjb42hivGbczDrOz4jIhjS+QTpZJV2H1JVO1VPpwoaLQY1DesM25QM/e4JR0Vi7dI2+OwYFPzdzFZYkSm/HN
# DATA HQRt9SWGz6jkXHMh7WaslRNUb3dP3IrMsnZfy/vjxbQHegxWFJl4LOfswjvtD+ukXSWMFlIg9Q+LyWihppdwz9pt9o8gnc+8qGDa
# DATA x5ohcY/wqw5M8/zkQgAJHqmNANBxaC/bvzGDUMsip1SwLDGA4QJ+HlTgEyBUddfW1h55zJvnGdK9b03m74NDeSRiNEAFZLxT5PeP
# DATA tr7fgHYMr19CoIMpYCFLzYLp54VE/0MZy+Cv2JnB0wF6s5ldTNlD0ysWNlZjVian60bc0FAIjbA1DJ6WXaJoaqcSMzc/2Ps4y+LN
# DATA +lU4MtTDzR13TuOVkHulV1EjkMacmmC69AOkUjCyNfmUhSvXuzvLLr2uyHnl4sRWWPuOQaiAe1YxdwOdVULR8jrkHNjggEf4QDyD
# DATA IzbA+Rm3tx594mdotL+33oN8ig59qjg3ft6EqsSOs8OYrpcPL3yDpxY5C/xnPGlk1fJ36YqLo5BEd37d3RGBRq63IzxiJ5KvGMm7
# DATA Qb4lTpoO9laAolnt5h/InWiyb3g94IXCq8UAQ+bUbXl+3PqOxdPnzXV0MhwNZrxpeP9VchbLkiUHCcUx1z1VN2N9CfTeKfD4zKh9
# DATA DOlT/NsBBgXeAQ8RVzF4K90+uJEMcK5NrEZZlLgzq3tqItXF4MxZ1iKyrmYwmqNiz9puIu9gEvELOYv0FV+1jycgI+uLecHMO9Lm
# DATA LDeoMfjbWWxdwhcPlCDj+xSjloIxYkssC+R2fBmjguH+1qzgpIlzu4VGyUZsw0G8UnzD8ZlyiClGN90kOM9cR8ev3bv9nTsWfQw+
# DATA C8R9n5aRN/ZwVjTAy6KIZe8QziGMAdrUkI9j9M0ItyWjgVIVNXaigPgjKy85YiH8ja99JQxXQBB18HUDBFcDmQ/aAOFLQ2Elk0NI
# DATA KdfDoffAkayLf2Yl4Q5YDyOC1tkVYhR+PIZ6xJsCTfUk+jfg71kPsvG6IRf2eaUPPwr6IzUMtRPZcb9IWi38mpKpMzLcS8o2Bppy
# DATA Z/vhoRadaFvJONiVFiYvcybZ2+QrQrx0jA20adGbCFvcwf6hEgl+BpvVdUfVKgqsRed1P8gMaOq8f3TSY5h7MSJUz8KaX2V+d6g6
# DATA rr1yhsO9w+1i4FAWN7ak++QLfrBvQZNXm/duXaR+t6u3HQ9bf+Mt+lew4KRcOUIYHqr2Jhn6U/UHt0p7AkUiAH+AwgjkobrWLk7S
# DATA UJozOjuHxFENDlVjUe3peGjC4QMMI71U3AGNPzDoSB0Y5eIqhVgq05WIUujQqLpMRaWTI4T2KlZVSCAI3QnSSdXvoO5QA/g8Vo/H
# DATA 5HbCLpjFfucWwsXup14o8mG/OHk2Zt+dpJUvno0RjNShpbARqRpQ0WHKBpBPICNCfpSkZrOaMjAuKgGagSySjp7GEp1YDJwZDzAk
# DATA hurbv9vRUOLOhkAgRLRIQIAxKw/5c1u1ekW0jArBf3UhUGQUw1ccNzhdjI/mC0IlOjrpz4puev8PfvzOu40s9WoDE8s8L6bgM4it
# DATA quqhDq8UtJJjbhuMgHVuqhjug8UYlRWHwnYS/9RzNw7A4RVLLnOfdEGF1QfOsn2b4dv/HWoxCMISfv9Pzu+69UOHJzOQufqQhhYG
# DATA 9A4E9qFSQz8zFVOEB2O187PCv2mWbhNvq/BBtyTukjuNfQCJzxk6pa4No+Imv8STwn9b0k3dxlPVVaeK3zeZfDl4OrY54zKwn/qh
# DATA x+hntpki7W9oUrg4ftnTUccIGtgiBtK03aWn4Jrl98DvKVrkyESPlID+vtx8gfxDuT8RsKUFvxmjSfcZ/m3BdRdIOPVOHbF5aVH0
# DATA ysSyGgtd56mJTSsNajzIYRbFiOjKdDJEhzl4+w6+5c3VcdG3cT6w2AHsQBoUqXTg07fAFik/x3fyMyiC646f7js1+sjWVL6b3KpQ
# DATA jpsx69uLU2MWr3BNL3AFM4R1JsZT7TDssRoP8puEGQf8WTcT5yaGkxB7AIcLJL2oQjaDzRg2y4EcZua8jc6pM7db1A/1HIEntHOq
# DATA 6hHM2oxiTZkv4sIEl3k8MVpElxJffzokT5DO1yf8zmcQ6zLo2cpjwq05tU7pqLUiKBXKxX5SA7VgHywoCMYIE6ZxAPNHhiNyOJmK
# DATA Q8yMeNoEyH9FeTaeRxuCfBQs6Bvh2Efe0HGuvCjmRoDH0J+X6K31yl3pjwEkFKOjEM4IL+u6QynbTp6ga4HO6Jd7ATJ6affd4kEi
# DATA FCn4k1uIEyJv4lSN74SjsZhm5ILvuUnor4VrBqyerXCZJVXk5oN5TpwxOKo5uTwOnnCjYWO/TSGdgMj0ElXWkYKgqQz0zku2sF4p
# DATA iyFNhvvoIMrGEEvtic2SbMgkibYSLwWgDCvhRh4haPe+7dCEwDTTlWidjVilaeXxR+5RIpi52930kXHe+CyLQ4TdpBN/Sbrze5u3
# DATA 0i0gl9ikPEY+QRfv4kjJJFrRshL2Mj51LmVCnKb7YKtlsgEOE+OJt7089SJZYwvNdYTXoUYSOZ28AJQ0o/klaEbxgMOKHT4vEYGa
# DATA 4BSjL74MPtB1FZyC2WAPoK/AeLPMUby4eVlsX42GZjjPSzeFaRu2GPW5m0iYG06yzMWk7TgQh3BKtDTkDbaxzEEwyyplLY4M5DSE
# DATA 7OvNTiNiR5nhaJkCvrupE44PhgI4PQ1VWOEMMW6Gt44uLJNYSSPcDRnwNu6u4LAcTq2HAdp7R1PakJhnKPDRNIRXd6ubuABA9Yz+
# DATA MZRab/H8Edrls+hCWVYLvdZbOoIuiq2dJnBYvnLNtKkbPIf8pXHRuyJrw99dZnEcWhEuje9e5esuXdhn2qA92/9GWuKZVuIDki69
# DATA 4h+nl/ATWVpbuKWcqMys3BPb3bN6wN1gEupsSH9dG4ETFnvZxHywylzFrriFPae1yB6m2b65fCsbowaNV4MgFz5HGvXHpdxIs6um
# DATA 4EI1WNmKjlHy8xwLhX4gpHNDQZOOycvYX+HKwWau2WQ6RK0f4Mu1QaOFoKsN/KnxmNsDmaMTPAYAPMmvleuSzq9xl08I7z9rOf6a
# DATA LfDXbEMOgpS8ctouDLd0x0y4E8Z7eJmzDXglat/Kcl8fxh7zccj4z8ZwapPGtxC9ghBT1A80yU2Jzw+ngXNQTKFW5hVka0PpX/cD
# DATA vJcgauYaAAyAM8EU/kT9D5UQGe3bFGaZLZsWXAU1WrZqHvOynA+nF22INnRIeoTbYvFmcmf1u/fkkI3MdJwazMBnY4MT+GRSMFYg
# DATA YheohpLWcTVWoNsvSWhDrB1/whRVu+dh7mh3OSDxs4r40Mb3Ohgi+mMGu8gSH6LHhuuoVb9IQgYwk9Awd+7c5sDShFXZyfXZUeuo
# DATA r6pQw/Vqa6ni1x3KDaZSRZtf9GfDPq5GY2lwq9om3FWel4vE7U8VzzpODTYHZpFkyzvll68ciVqpsPuIaNazewlOkb7J8nbXL/1L
# DATA sEM+UrUuKQfJA23KzteaaLLjrzO/STthkc1BcB1AIZYdJ6eH3a63HE5WTtmsewj9SXDMHMOo7xaeL8mdsSNORWF4a9GGuHPFFPep
# DATA EjxCoeRa0dMIgwV3pNP+DPgo+IgT/UBuj3zB7LEO7CxfQVScqEk+oqj6w9zkhEgvcb04VuICNEm8scqER/1R21CHnI6HAfkCBud7
# DATA b1A54oWItSocg3BWuSfwPhPJ2eGzqODqiygA2pr4wkmZifQkH00dE7LjhGJtGbr3XL7sStmg967tKgql/Gz8NWApAzGAwsEuu16N
# DATA Rqw6g4YFGly0gkvgFTu1ZbGDw0tVMs0178HU2RprHG1T+Bc50mipkLey8u89CGoppI4mRyZYn6Ggj4/G8xGZ1NXLHjuB6vbhWRo6
# DATA S5miJl1h6A5qyrBP6IOdjfU97QK68/CjnWXuoWDAuKcNGG4YgufOadv/fftyuo61l3XqhCmDJCN65qQHIK5T+xhXUHq80nOYr97G
# DATA x7b4GbhuxXEIANoArIPOtMXVaz0KiNDBDx4crX4aNcpeIXKyHHyF43v0wRHxzEUHWxpCiJUhMt4VpamloliPK2Nmb8CHUu5SVw0T
# DATA kEJTpig+hT81YpYvBuCUCJ1X8X/S3rdVjk9XtqitVFgepJ5N6D2NYW8leOVfXy/jnHYJZTgbNLcm0tUvVICHYsZ9Gyzx6VAR29C/
# DATA 0cHB6TWrL+9w6/fXOAsnrew8+d5T9zUU4n4wtEmo8DdDgJ1KfTvIoh4G+HHTZoyrb7r1N+vAd22QOaF8P5Bq3Yh1yI7xp2Wbp3oD
# DATA VeyRqoms3AtvOInlE1k+mZFelLF+f1eWzLcb0FjYgJmQUtfGxroaeeaeoHqpLK5y3EgpLcTRfISUeVhofLCWEuhQubg8YYQQzgQc
# DATA XZpe5aBKvRe4I7dBt/lpflY0JIeMcYzSsM7IMPuq+XFL3asg86LbuA1RUj1oLNPVNb0ORRMm2oRqs1NUo61E8iAymmNJEjqZ3rON
# DATA 6U70jb6Bv9obW9sbW3vNxPza23j8ZO8T82Dj483dvarMguWkkg6AZxOlBVTknmKUjVsL4ZOZ3Ek6s6ZLQR2kfo01IQz9Xx0shMO1
# DATA XZuOQb2K8eu4z26p2SsaoWvOfgnyjGO58gFoosjufgz9MlCaI9fUVBYpvyQ425u2clpSAxxFGM/qRm97zV81iNtfu8vFcsf6HQfL
# DATA kSWjEd640ev08CqWza93PF8H4E9ZT+LL/rXEXCNApAYYcNH+XWh/kkStCMIPgpQAyxMAqPkDHUCA3IKaCQfOqtI6ScUDABe8aHuv
# DATA 5H17CZwV3ZqJzhviyFsLaz39FNgYIxe+varmCXvsHsbpLH8xnCyKXiRIKaqAkVgmaPCJlzKTg8aGcwMwbdcJ4VFk42VGbGEOjwHU
# DATA h9lQTLXaHTLWjvWLRChr65uJe6beR4n2YqRvnG6B9jy4gHpum6YJA80fa7TU56IEt1/cTeTbbtAcSsDuVHXleBhJxMIzNQUstUUT
# DATA X4k05aQYqEwhsH+D/7h160CDipKt1835UZ7vo1mVo8Cd6DcEWgb5BK3QgTa0mUSDIUESPQgsxViNy23KoURrnH6BPjTB4NhzQoHA
# DATA Wn08PxkxbKH6wv5pj3lKkGrdQALhzRQxCSCCIj5zdVbIVx37DcbRzkpSFflHAnGxnF1f0pzpvCfvisp8MJTIJsAD3+vBgvR6LqkM
# DATA rvPn7HnTMR4hRXFCR7yjd7twqOs4O94lkx3/UAlC1REn+qJsntxJ0Y5BLt2BSFf5TclsOPtfZF/B55k/h2R1Mvalq1wHw5L5WJ/n
# DATA q96KCaRdSjERCSa4RUavld4O866VgV665ByIz6KfWC2vMRojYnUbQ6NjOIl8DEXG+/i1s9blvdoxSeAHyS76Ch65APrQcioByapK
# DATA keJ9a64a/j4S4PIBVupWlm2eCIOou3tLPg0kYOe8RfKaYwrzKyU3x/deomzCwneye6PQTZOB+5HnRTF+vKhotX/KJGfQIpqGdwgI
# DATA qGlxmA19B/w8bYo4LvMDbTEYKDqci0YMMOVBRbdb3GhlESSerSm5JodJz1crP+5Ph/6nkJg8Xng4Rttv8EHlAHCdW+p22JqykIff
# DATA hSnqKqsJzCFlzTmR2TrjOZWNpT3HBOU6q0PXrGTH93I14t8+WVVFxjhKcq51wc2Ec57jVGmc7ePEt7wcBGp2FAnxY+aa+0puBJGY
# DATA q5RMkorREVJTG5cPy8KvHShJuK11ytOIpzss/nvpLyNTJ0+JTPtCd1AJxoBfisuDKy8GKG4cYmkvr+GQ/L54R1QiGzn4BV5P9MQy
# DATA JECNxmD9XWLBNMRVYYXbDAtRDI/bByduy9lacWK/zIay3I7yldhSIpYMfQLbzuWz5M4ZRsplb+gU7s4dY2LuryKgZFkUGUKAY0vI
# DATA eldNhdYMHN8y3vGPWWWqd6zHFSyuWqUOIo6c73t+QHaX4+ErCA1VPW7RogootBcTSMEExrmbqKedKWmlSPpHs0lhM5zMbF6XQHP0
# DATA DWhzdLOX1jVduW8wH8LfxXGZqevz4vi4eLhmUFFZ8grpDcKwlHE/kMhOIsEmHlKxT8BCwL4MxFA9/sXFBQODeTf3YFcvA3Ib6jQl
# DATA OwuYGJ+8EhrsMbcwriFy5xWULNRVc2JGT4u85BzGae2lNIl+x2ECfbJYidpj9G0+3xRKN4x2dQgem+cq6WWnDgnXzCOqssvqoE89
# DATA ABHYSxpNO5J1+DjpEHoIHohe+KkDSe6hx7qugJcAg3cqq7b2iWmAgjJJRDlUv6fZceORmvFI5wrA3Gh5GzPyZuqK6DHAy4q3+UVq
# DATA mlImpz1Qa3Ktr+5glWopGK5aESN/FSoHsdzMUzY35UGjNYzfJTSJbqhfNTFapvku0SDRTSXY0152A4xbxSJG+XeQ2QyCzeUwOaUT
# DATA 2VwWt3m5ykO6WHU6UOIvu+Z7W1sm3QvYtKkC/BFUIz108ej18G2vB9qQXo/XnFQjK9/6V/Y/dA6Hs9Wenn1dbayq/927cwf/Vf9z
# DATA /11bvXVv9a5+Rs/Vs7fvfCtZ/SYmYAEu/Kr5b/3r/B/fZLQOcEX/LuYrCFLArvCj4aG+9HjO8fopqJwK/Qs9kvSPk35xor43P+en
# DATA I/03kE/996SgFkHNK5p7glrfJ4tZ/gQA0eCn/mJmulvkR0qsMs0D5TF/n5nHC3WfUYTgwfre+qPtD3pP1vc+1OKNNbtYT7DUnI2e
# DATA Enf6o8lzCl0AD3VdBzqpJ5BH5kaidu0d/gfLPF7f2nx/Y3fPFML4GHwFnluP1unpPXqEUAKIe2ufWT/4hLJjidrR22tz6wPzjXrv
# DATA vtAf3rsT6Zwp9XDjCU7Dd1Z291SPelvrjzF+pG3y2xGTW/nD7ac7W+uPIgVaIhkqF8ZbVKQqiobY2XiwsflkzxSwNR0qwXQx5Uq2
# DATA Hz3s7e49fQ9ACtN3rg0muMlwA737Dvw3GfXHz7vX8/H1d9/BfN+IjZfPu9cRM1k9xdjydzl08p2b9POdqX4Cty0bWPPOzem779zE
# DATA 6iEwcvPhxtbe5vubGzsUdXs0OZ0OgTsj1qUGukScyztvXzz7odoaH258HCl7jE5e9+5Qmb3t729slZa6fYtKbXy8t7G1u7m9tYvW
# DATA vjb0CgNlj4qC0r3TP8WL5/jv/NWcH6MwmrZfcfmX+aE6qsNjJeCkF2r3H436RZHsqsmmq4O9RRi7QKHNBb0QV9fH1F2Kp1uNpcva
# DATA UNOb9OHTJ482H8BG/MPd7a3e9zc+cexsceRcFzWX+w4zQRDdnagdWSioCFD38GweeJ8ycnEUj9tzTKwB0NsTCL06xbeEAuVLBIz8
# DATA YS6e7uRHC4yypHWKOJAG87i59YP1R5sPcRbVHRcpK36jpwdJnAcv7aE/cfpSCfpqUmgxCLX6tfYd1A+lz55htDW+qOjY063d9fc3
# DATA euu7uxt7SILTzEl2IQm9TCkKV554zgu4vBMI+TUNf62hqkwWDMCruusjRwJ2VQzJdr31Qw1ma/7stfGgf/cuAtr2Z/MoziW8gEk4
# DATA p0jXdju9oAD72Vwgj7bjOca9bjS+11Gs9sfT2fjH/cWrH48Xox8rerG/prr149F0jn9kqtCzdvtG9j3uFdxw25vhNeiYe+HmBslM
# DATA 9H+xOD4evlLb9yVcTbRmwxKh7AorGgER7w0mKGdfet85y8p7793k1t3bNY7Aw+3H65tbsQSNhphhje2ZanE4xfVRq0WHfTgY99VP
# DATA ffb7xdFwqH7zRJVh+l7mhOruyTMqQXOpkzxcDblWAcCstoRkTffWLvQb3CWK1UkjT3nEOkw2lLWkW+fAaqdZll124qM0GnTDQaIC
# DATA x73yK8iAozc53PpMTW21004msxr7mjCe7Lb+/3tGHJgOdSnvzxXZhBdgN5+T+AvPhodqKgtUAoB+/9Wd1dUlLBsnaPeTx482t77v
# DATA BqbEE9ZUJ5dZ0phclPWtB0q83t5xG21MCorfgEs+giiTqae8yagPbmUqnqoUO3Vm66OdTXQTLBmCnbeumDcRtlIg2MGbzyZ2Zmt7
# DATA r6c+3Hig+vHJpTuCXihXz/VTu4eqvqeP1nfwulOarqdHhi6iKBjJiG3HsmpJ2mPVwcHhNkebwR9uyCN+4JqgxxQuyWc5rortnfY/
# DATA zW2SJJvTCcFm7951um3/LD9WSNFsqwFZw0ZxrKIpO+DYHLo9pHFDJ0qnFM1uPZoUmw+GfnuuqrNSnzGcWGGodIcdOoepY25XG088
# DATA 9bJLXVVveseDLrUYaM/tQCKxXGWpmbiRSH4mc3xC62RFPyoV6mDFPDpRPXRi1d1JWeoIWBqsbneFPAG8AfxkV+UHR7igHY/66Ank
# DATA zo5mNBPwK7XTQuwleP3e5ta6IkHwMmbO7YkkWdhcJtJVKdkt759GUjIYjAMqUTNplc6KIIiXfeQCGNjny9JR+XQN9TuPNh9v7oUJ
# DATA qLi3ZSmo+sfzfLZ0dLFEVRiDYvs8HE+a3hDk71OIVe2NKWtDA1s1X5lf9JH5ab6pEK5w/A8+XN/6YONhmPuqBITDITEdbxObYD/H
# DATA o0ELA9eMMNBxER5cA7swzsY3dPVxX6mmH0Sc9eYN7yOxWxqkY0Yxdn+t40G463RWtg24AGLlhu7EgD0qqUKUCmJLMdG1EkBEK1qu
# DATA KEmV2b0vI0zREtvOXRrPI6A5zGTI6eQrZH8VCQFFu9lyn/ES+nw5i+vS7RHaVeURdudbvImwUzpnAd+McnFeE9CyaZ18I6bem/bP
# DATA oAxwK4rqFSp/B8gj0OVXZ1Ssc68nysZ1Pt7c3d3c+iC83TvdZdzSru63r2q0AGrPZpQSxwWz09k7Ut0saP3gd8DisCGJWsVpKrSe
# DATA hQu4WXIoLza+QMQ6fgr8bwmX05oAZ04eqn9l2hpVfNYHB1ZqY19kzzDJdRgOESDR0LoLBiryNm7w93wu0/xFf5RmFZj2tpr24WRw
# DATA 1sSqHkzwNaHcY5Y9r1jbzbqnuO1XMHTgbzwWHkUPuu+37aUwn84a8CHh59NnX0FfZn1w0YGKje5LKrrj6urds/G8/yqqpVZ8WE3j
# DATA 5RXWkT5GNGOoGOu/zBgwyjnCdc+mFLxY6CKjAVRcopokzT4m0cNTkc9ZuLoGVpri6CQ/7etIhIKUv7iboNC+fn/gJ29033oHq9ZM
# DATA aRFq8rJgc8U+9+GgZCRQVGR2cJT78A51+46t8opdihiMVP14t1bNuKh6YR+9yVZPeK6HAwy+BIMeRYyYYBWESwYkEZz/gGuFbexD
# DATA ZQeuwtka/6SSVZfFYuaX1ZDG2tPqWq9NMGJ5CfX4aZvU0CZlhn4Om/20/2p4ujgty4ElE155ua54wrkmY7bTFYIes2Gmc20VXIAa
# DATA 3qzevreaHWTZFYiNBGBhMGacPVqmqgwkjNBjNgG8vq33KeHF6I1qLeiX6SF+4ADEjAYIuQvbzcWNIXlFxMgR4GA0So7say7ush6h
# DATA etg+UvIXNAWBtWPdKI9PDJ8bsxslffZqdRUV3LofvEv4p0+8syWQepefIA2ufH5O+v2LC6c7WrDHUQqbFxqws7oyPVXdU4TnwcaH
# DATA 248ebuz0AB194+M9ryc0cxCk1PDm1VUKp5ieinqhzVu0FWFS76zeib+KUo/ztH84WcyNTR5/3RQNXLSHmFsvR5cI3qa1NJ07G//h
# DATA qbpcPlSS6gcbu1Z8dAD0Ct6dHq4SeNGNwQcTVGIoL5t4bLN93Sf6PjL2zK64bbWSk6wJtk64SbfTWqMBcVut26NHm2BEDA35hoIe
# DATA EEEoNRR5sr5OUX2uSFjHUDVN1Mh/sII/ZBeSC3m3CRL01Hk+sOow9MYkZoT2y8AXAiaso4+AldbFEWmi24rGBaJqmsmfLCZz9kbO
# DATA DGkIDo2FqsgFOHIFXWJHUUliNZXiZHa8V4w1dTnZcCMa2CCo54r48+K0qsLq768gx+1sbAFdkGJcbO/Q8qEfl5l3NRdqieZaf02P
# DATA Qf5j+zQvs5SpvG1i0hJxTZpwuDJNxHz1/a3tj7aIsmrJyu282G/Fvq7+wGw9Yzo9Gx9JRZjQdXUjuq56OopvTP0daC5QkQRDiikc
# DATA ovrtKqWNDBgnkT1Q2lxCm/3RjhysE5G08fGDR1+7mptVPxDJVKLsZuUvDRsvJP6r49GiOHFxH6u2i2uB8HTLvirKrF2gg+blIFow
# DATA cNw+eLc3RNgE+33k40Jxox66WnQ5rxZQtB5gBHJC3CJXO6qvlrzoQiCSmppOmum8jVlwg+V+qA9Oh0c8tbIzJbsATt9k1p+dJWT9
# DATA lM6hwv0Rp70FOPrgYdqG/9xRjOQk5/SfvB1NbU1/RiKq4AotXv2jvETlyGun2ZXon/W1qAZniH3NZEJQjGJ21HPogDqUxbxXQhos
# DATA ZWvLVwENYOJLbZYYWxl6wpQzO4FfRA0JzoR/daZNB96s1KQpOsazF1eBqpMG98iJydZGob80Cgryc+wgdMGczEvjWiUmz5G6Q4qE
# DATA OfPJHPVzFKsL6OqcBZcbUrdCkeaW33fcG9UM4BKmSHK5QHs6mTYyb8Prsm6AlsOSHHtNDTLmrCDVX3pgSvkfffe1ckD1djbMmekU
# DATA aKyfCd4GQ5W//Jx4PLJw6FxvJ+oTCC9RYC4tJRVutDGUsEYXbs8FHRRZuMTvJqGHeafU4ywu3O3tbISmUf9MQWIcHHZyk0aCCxQf
# DATA AtmrqBRarNSXo8lLHWFdxJBYZHaf+fBFrtmA/t2bTxoMDg4BbmrvNbKyCax2P8LFfBOvrDILUBxqxw4MV9RkIEtthHbTjDor/14f
# DATA Zf09S1y4C8BcHf+yHOinhv2qxLgosgd4ARAtol+dSpfHK25CSx3f6jpdKS09GD7PC6DUHBXTLk76t+7ea5TX/3U4VkRBlt7A2SL2
# DATA v0s4YJSs7VfolHHNXR70gdAPhuMJHkHHJ0J+oX5mnaUes3VcHMrPoc0t7/a88jNiuObj5X08ZMQF6Vxyqu679+7evX2vaWvKljsI
# DATA 8/pgjcsbftMJskenTQC3DWx4+Ud2ZlukM67xHSm8zAStfc2LX8+Vp6Sj37gnz1c5+oD9IBil5TzhcHgPqKsV/dWQgcRRNUGp2HQJ
# DATA pweWkD2SbS5xWt3G4lGWyf4ZfQ2CBrkKG+PFLtGAHd/2GP6LJ647pkvpuxfGIGauogmT0Klecd9Ib8Ddjb0z/W5c0Sr66XBMWlnW
# DATA aqFiFtVa1mYHr9XdJrTdXc2Oah9j4/jQB+dDJAa/ucgQ923H61gL/U+CoB+jbcSCPBEHOGvuo4hhiAqwctfOfTAEYytzPojYzErb
# DATA wNXwxvvhxsfhQLFcrcAQihjYs6pPq8Vm+Wg4TpwOh0a2mIEtYq/H6io7jyUuZdSUPa/htAgMJwc33ulocgYoejENpH2r7jImetaR
# DATA gDFd4AyDYSMbuPViTWfzdBVJUhdKVQQ+ThtIfrzIkjBaxXMNzgH6B+vDLUt/X9a6CENNg4CXJ/kM4ULZl6QkY0ac7bz3dPeT0GfE
# DATA udVL2VYCS1UJ1REdXWyGpDZiPI+kIedY9NPixdFsHrylxxgmrWQW1/WbXj1SO+O9R5Dbba2Ohi5AKnOuFnUyoql5Eb+33gsWqzqt
# DATA yWUWyXhsXt5NU/UFk100RvkxREEOn5/MXUZbnBVtoMSK1pw6eRsVg128SkMOi0ePcMqGh6wFJpiD9oOHjx5x0qpFkfcQ7kCACh0v
# DATA xoxCYrYUV0FIpmqD9Oe31LbCUDfdSfNVWV5q2yFdtN2fPccegTaO+3bUQ3BS8wucP3pT8WDJ64V6f+C2Aug4EHnfdSoJ9aMw93g/
# DATA hD96Wter39KawGv8qxdRouoWG04FKBizSh9eUDrrplONWwrf6GK3MOOrH8VGU2pyxhIisB6fWjVaVGvowwIQ2mvS7+x+smty7yBN
# DATA M7+2n2xt7+0+ffLkomIN6WDw4WkcobsraP4UHzVPrAkFcymRgyQoWIq5OhwwU472Wr+3O1EzF1PeUwuLNzHNcNw3YwPUK+t7m9tb
# DATA pGvZtYil9Q9Z5IwsPVylp2fpCYqOZn1v+/Hmg542Jit+23u6tf6D9c1H4E4ufYK+keNW98gFx46WnRQz+Gdw9OSGgWLid6/EcGSO
# DATA olelPGbsFMznLKzULS33Gn+y5qPj2pDWquMYrurSY2SApkoZNNqyUKiMHbOVkMVebT+ReYtnThoFvNPI9qRr2i267a9TT5vLvU8M
# DATA ySAsFcQxFOKla/g0LixEKAToQhSRkkwNtjLdy5tJSq0VKfxthFK4zjn0RrfXFZWgLyU9B7Hfr7xgw4Iubb1H+H3NEO731h98/+kT
# DATA xL2tCkmnVISBsB5XAUwAehMsdYrcgecZOl+JbwNLdFQ1MOu/1NfskjuCczuwOD2e20jVzT9M36GhH5z8RCanh3V+OsqVpOVsoP7s
# DATA 6ATsAp0y/QMXUH2VSD8VGomvQKdgO2hUCE1G6fumdQmMYhSoFPhSbzuKNYQ7rgynpBoiw73W8iF2nK725UU9VEfoCcEpOwjS3DWi
# DATA 2gEuvVw9wAWzrL6GgE5sKiUZu7PsKXAuyRTG4G9DWbjkcERLZ5FsN2bDerQAogbk6UZy138Zkk8UW6yShydmmdTF5MtVqoZNCP7g
# DATA qfBsbENMc0HhlTNwq8mdwy64SDOZTz7NlQg5GQ2ayTh/ySiRTWZRErlDr0OMtK3YHBslXafAbtG0I+YJFmEBqQf5C5hT8Y37stat
# DATA lOYY9WGf7O5tPBYyoN4eThNqszQEehm4AOEUCbcGL5qeq8Fo/9VVN7KnbCWFGie+pU3ASrSkS4ON1toQ0U6ypulop5KehZifkph1
# DATA IpRMU+IObpnwc9r7neRNjtJF5vsOaf6k9xk5yzg8NH358iWFsMEmVGQrvlOhgHpxuThmZoje/OK+UH/zEWJ5ibMsgdggdztkRBkN
# DATA eNqUPJW/VH/DgXOmEMrsfgUz6NWqF4XPdkqHGx7gHxcyBsvsJuTN2o3XQz68kdxaNoPmC2lt1/56zspJGEJy7owCO5FMdDwcD4uT
# DATA Mnrm6EH5BiE8ZvND2Py+9IU7R+bjeh4UcZwDsUSMMoi0cnUoStB0VPvoUlTk27T7eTSZk/uCXumOoJpE1RAJKeZMzlSuqafG1z/W
# DATA 60AXsmW+FG9whioaN6o9rqJJs55FIp/pRuQyGhm9yIvctPsvyDZdFF5GJeaNS7YSVfPH6oSM0VeudM9KlSQXD81/+sWVLYBcQbPk
# DATA OL652E3kzKVjTLWYYDUFfTKSuCUnX51MXsNsh531hFTE4QytWFQ0i8vuYrAHOm+A3AUxyT28RMek6ZoCfRzZz5fwYRUOmon5QYsQ
# DATA EfmjswWLV0Ogx2Kllwha5Nq3CC5uWo3GXXmAd5ZKSvTUVI9b13mZG8fezvrW7vqDPRutpCHgYwZxe6lBqbT09uReHbgiUn3W4Rvu
# DATA xly5jDAa+VSwHSsiWs6ylOvlr6ZKlMUISbEPVvwcSM6iM0o9XTzh3OhK3nBdenXUI8suIkeLGeqwum8kQ7Gd6IXmTtCmw/ea/Nsu
# DATA f6YNk5D0C8obfxJMHxGfzuAaqrtv7pP2vNsMRyPcLHbe8Q3OTFd3YKnan+bVFXUpY6wgOitVgkiVLknuDkcMuISKgOsamLk3ko1R
# DATA sJYSJ6EHng2fYzCYe7TcT1dco3g4Lqolq970l7zt2zP2PHfkOL28MOuU04wnImoHMTciHqm8DcX7eIV+WrHRbaWZ+AfAF6XjxwTu
# DATA G94o+QNvV5eP3W7LyPUau2objci4KN9GhFHRUx91r1QcDUz11L6p0924l+ikoEDN8DxU0KJm9MjgmHHe5XZbMvFiiSo0PJcZSmQA
# DATA kgRiB+txFbbNPNj+wcbOJxBS/v6jzQd7aVZFt8xwlx+vcFjhSoaLQ7bOEpJlTrvpE+ah4o+XUsvKAX+TvJELXDMMx03qXc7FaqHP
# DATA RnjT8qyMOgrMyhKVR5S1EbY0qz+zUuFHGutwfv2WdA/4uiYthP5S8KXvnO8grDTS7DO2d61+J0mf5+N8hltSfajPiaf3MZ6KHSOw
# DATA Gd/FJcLIhb4lq0vyfNgfUbS1Pq2OGw4/LI9DMy4Z8aivy8Q5G53DZUKddQe/olgvR02jYywuH95F5g/DIBgyAFyuYoFbx8MZBpmM
# DATA ISUVl/D9JbSdH4uWJ7n2FsX/0qIrSoANuDaGTVd7XwcOMl7oFjVXN3QrFj7yhjDYIYDxu2QTdCJLrpG7rc5dktUcaKDNcxYcpCcx
# DATA v0FgFOu3DFmsqCoWElavR46huaxjzthRqad/Bco409tmCLSXvekIYuHCdeIAqnwMAZQtn72I+fK6cH5aZ+AzVde2uFIyGaykzMIK
# DATA RYguMwN4syjAbmM6Bzo2klHBgMDx8yKwjxhHxBry1bEDn+HwM8O5JMvg5LeMzyFuUD5WRzedKaI5OcX4EIw51+AA4qImTZCVqB4Q
# DATA PQ4KR67K0KbDyWQUcYXXnbBqMfOIvACoa+bGHQ0IMKgjtfVRAAe0sWtA6uyaOQ47jsHNng2ryom4mPNlzJauq7q24d+B9lrNSkxx
# DATA 7YSg03TbOBeuDX77koEpVCVVSMIUPZ9YSl7lu+WeUYFtiPAWocdClHNuIivCXu23SrJImfu/DoB6kbP6p46xynRKf+dfVsQkR6l3
# DATA DZJBCBsBxTB3r2g4lyQXpnduwIxLE0Qh8fxAkglRhJ8dXPixHnJDXXkD1dtEl1I7RvhA7JoRGUVchVouNtfvPGnrIvuXpCyaIngL
# DATA yuFzp4Gy0DfI5Cnvgc16X5lIvwrhoel/bt444X+lHajcKrF7PjxjFCdnMq4y1RWgUYTcPRkekRvxcKA+HB4P8xmacsRPRpPS3W8s
# DATA 3yQWuxMkU3giqut2Qz6eWUVmkY+0Xr9Rk9979Ib4P6dibNMQGzxSgjczLLMrWCZ+pd84N3fdoyi01qXhtST4pIOxpdsRGFs2tv/T
# DATA HCQIH9cnsP9HOGylF4Avw/puQqwkClOCuJ9dFpVy3p+pOw8GgEO/byYBXgazMipoIPVLOyDhjfAT0xPf89VCcN254w6AITwsbt05
# DATA j/6GRAFiwEJFeCnl+vO8PXs+mhw20htpll00AfmvO+qfHg76WKzjZ4Br6lwuNISYrtbHUBnnrBgL3Xkq3KWcCNeO2cY21rWjZdt4
# DATA YDTHPHY0rKBHBsuAPh113PKNcVHWOjtsSd8Mh5Q6bj9mhkp8f+oo76K+P46hwuhxrkV8ROoGn0tt+GUdHXuOBVM8CrJASvmK6eIg
# DATA FXJklPsgCUz5JhQVxyKed2XiWdnmc6SvyJis3KVnSopdGksR06SHlzUq2DSqxZ5trfR+FoVmD78u90OIFK99s/pgY2tjZ10YlL/W
# DATA y9VV7x/Wzi96RKUyL7KCi4q4Edmohpiu6UGhK8MwnUvFV6R1rz7ge1R608ycS2VVubiHVBWkj/Ek6D3Z2Hrooutae0eJlHwZ1U5o
# DATA 2ohsWBxfTa8JrqnWOO3+jpBCNliTIFRuk4+5KtK8eJ4jznhNYW0yBL6tn4E/LbWoB/ZG1nCmR4Oety5RX36+OFPjy/10bMSSbMJf
# DATA JPe1XC09Zv/64PXYaW+pvGnjteqyMN401hLZ9PpgvPedQ1/N1+j7N1QbuCoDbxqdq4c3aSWOy1inw+XskKVSAaGnA9aGGkIlwr5w
# DATA 848qeXGGrlLP8e/2+uz5Aib7Cb5pCFjpbrpJDDw5XIwHio0nivz1RwkQWc0uCiSMk8U8wXkDzRdkYIA+F22TCBlqBkTzXp8ba6St
# DATA lkRmA81l94lRJJR9QdJmZRmBxKImoa9mxqhZK7+j2WvNyO2zXn9YAgL2ckQTRsLEXG2c6tZgjq7wGW+b2h3U5LklNpHmwwjBxt/h
# DATA P/BlgRsmi6YXh9dt6Hhw/ukAh0oBdLbAz7jjgdsOvnSyb1qHAPUmxl78MloM1b9ZSV5pmeNhUzytnVc1lj9ZqM4UididSBSjU9k0
# DATA e99sBeiFt0+DeXJETncCms5sNUsngd9ElamhnX/5PNs5qzdf/uTw9307hYNkMVZ3M5hJ2DJQ9aJQVLVkThybSXROtPEEf1jjhdwC
# DATA VbMynQ3VkRDQzNR0HWzmLGAdq8sMXRHkkKAD5ymWYKaCf8OlP+yPkovhntsFJIJirq7zs6BDa4rkm+Nq0tuAMs6mdBEJAsxJPViJ
# DATA 21mdKiBtAFxcEZ+o10NVV68Hq9HrsZ8CdE3Jt/MG8hw1Yd/6/f0PuBPuI62lbE/Pvuo2VtX/7t25g/+q/zn/3lpbu33n9tv6GT1f
# DATA W3v77bvfSla/iQlYAEqFav5b/zr/52eMO79Oaq7rnbXmdRRZrnf2z68PB9c711FAnCs6o47c9eZ1zK2hHr/+2y9/8uVfvP78yz97
# DATA /cvXv/ryz7786Zc/ef3z5PXnyevfqb9+++Wfqmfqyesv4K/Xn73+rfpYCE5Qxf+hXv/z639QhX9S8lUzUf/+hWrhN1/+tSry+tfw
# DATA SjWqiqoqfwWtqf/7lXr66y9/prrxU/Xv36gPqUZV/Ldf/pV6+YvXn7dV86gKu945v64zv6hOvHNtMEHACUzV8e6zZ+N34I9kpCS1
# DATA 7rNn1/Ox+s+775zk/cG775zm8z7mVSryObxELRy+xzdw+OHxi2H+EgCY1J9aEwePXw4H85PuQEmnR3kLfzS1zaFVKKEx767Zuk7m
# DATA 82kL+MQL+PQB1dLahWxrw/lZ68lkNDw68xpgYa5VzI6SZ2mRj46fpfcTmnL/4fxslHvPhqfPnSfolNe5n0wO/1gtP78aK+YHhQ/7
# DATA Rd5SfRGPAP6lReKafRrOjtgEXv/XkxfDYoHS8zw/nEw+TTDJjpKWn5/A3eZEMaSTyWhQIEudnygJu6/Ya1KcggBOlxLIk52AXl09
# DATA V+ztNMn7BRhC5hNgru1kd74YnOG3k9lgOAaAJ8asVYIhiOanAD2Jvcat/u4T0JmDmHQMfirJj5P/sBjm8+TFZKREyHduUqF30DNo
# DATA lo9gGMMjGpnq7jH8vtkv1H4pbsLzdvHiObxD2RTKnqrqb/6/7L3rkiPHdS76KuWQZXaLAAZVuHdzRnt4k7hNUtwcSgyHqB8FoNAo
# DATA DYACq4DuaY0ngpJs6+yQ42iHT8RxHEec7dg/zn9KFrdpXagI+wW6X8FPcta3VmZWVuHS6J7unhlOSiQbKFRl5WVlri9XZn4fXXz1
# DATA 0XTCb7VT4lbKxlG0WJcemqA2yLJLPsYrivoxaQqQ9a/c8mPcgQlClN577Y7cSB+4J6CbQKSQTYSDSXjcHio4deosE0qS8/Qwntu5
# DATA +QbcIG56QD+gdZQdvHYnlN6Gt1rP9zFBKRQnX0REMsVWoTRm4TFhnTisTsK+VMt7wF90OT4KlfHhDRvS+95xlKIfc1rWXRnZTxxl
# DATA 5r4H8xAd2FPXy7fDBM29H8IeT5L0IbcN33qH8qMqFQUWiDnEo7p+XlOCUnlVzLGqhCdkZPLvfTQOqQnnwNbm6ByZOH0mzDerUfL+
# DATA vdfmdFvk4VnqHqfeODymD8kxosTQKxxzB4AAJf+M1mC4CktNah49S9Nv3nhHiJ562wJd7DRZounwsA546a5Lb53fe20YH+f5lqEh
# DATA K1tGf7lYlDpMsSleJ7CqX9OPaP4MZl9V0aVUsBCZzIbUqwvp7dJodyivsHOp7TXVri5IpQf3vpd685gytpxTJdHQMlpSpSTJBNUd
# DATA oLrfCCeDJS98jiYJzyKiUHaSezzae8M0PMGIgx2EqGFqL2Mc3jCJpCmH0QK8iDQTIQy8RN+ijGOFmSlymDJpkBDUjxFMl1q/jP2Z
# DATA 8t6Bwd17bURTAljivNijyLrsqkD0WGYbSDdXvKL06MZ7uu0LWcnl0/DMfR7Z/yKczg+B+4/DwSky5P37v3qXyr+0ms71HQxK6E/K
# DATA l5PTz1/rvL3z9hd5ezHLKzj5a/bxV3PxF3v4F8jBX7N/38m9X86734pzF4u0i28c+vPTg3jAv9h30kifZJH2oPe125SwIL2Rvbv2
# DATA n3aRgWvCvJjJSB21pLKTWXF4RjWRqoJBnLLz5UBgqSK4ehjSaBeccVhuEoUpiwZMyWmTZU0q7ICpEPE0Gnr9ZTxZoAQYHzMpMuX0
# DATA +xkeYbSl86dLgDfkHn2g8UBWBgQCB5LZ5LTmvbPQGG4AdXJ4fFQcuS2OWOfL4xoKhEN4GA5TchbRKFWGBejrWcaMSd6DKHrofUq2
# DATA gm1hepFiHE3mHPNCJr1wNEIrAZCEo2hxakr4V8kyzX20KhohncxLlzMDNfvYVhWlNe8tJWmEKkU5lnOgFeBMbYWw8YwxDN0AsYYE
# DATA IImGhwz3hJPTRTxgdENli9IF9gocURFC7OPQm+iQ1mAcDR5y6JSXiDh8WsjMf372/2SqrIgW8/6ibJDMKR3Gk1ab1bw30P4er+8z
# DATA twYV7BQlV2nhCWT1GK+IptRSI50oR26pr4cxjUWTqMI4EHopAMpSt7M859QnFtzY9AzdYWrE4yMIyrDm995MTmYC81CRsodtQBaD
# DATA vXGlrImdyi0ZQDhllXo5RrhBJIY+TjJpWuxeTBniP4yied6pw8EA2H+SoDMMBnz9CAnF4GIExRNXJnkPpJPVvPcTvm/JrUa3Ryk3
# DATA GerS9CgkOkeGx5EeJMh83sNoEy+kCJS03V2oxpZk3GzmqrfqXhk9IrCIIp5QYqYqRjx5KTTkO5RjswEqA40I9v0NZYDxcJCFWiiN
# DATA 9QnWYYgs1rzXMfjIHgY0SQq/GNHYosyV3oOTYvybmJRC+1ee5uzmbHaa4ewIk28N7F8F618D1C+CJsL733rcTx4RfPkJhHL6bKVV
# DATA uvIEDz0mxJNMJtV+RHPhOEkPsiklPX6CdB9Pw5Ss4aB+iJWSoxShn4PjMN2rVufhPEr3DwfJhB6RS4TL9g8xfh34nfmjO36t3fLk
# DATA F6S1f4j97DTkn1RP0nB+0CcLfFilsg2fhI8lmXhGHSReHEJFoLrEJlXCelE1GY2oQAe1IIimT8KDMdJ5zPcMoTrCnaRKxj94OKO+
# DATA exDMHz0RI6nEs/lyUZF9YBU8AV/zmLOo3qXvrMnfx8M4Izd8Sj/zq0eT6NEheYujWZW3Dh4MIohbH/6Yemc8Oq2q/qUv0/yUQAv8
# DATA 6kGzOX90OBdwcEA1QWOm59d8/D2UFjjw54+8jKY0Q8+qv5WKxuAxWxRrmsqrL6vWTMNhvMzUz/KlQjmQ9qieSJ7arfohTaUySmee
# DATA sEr3YakaDzCBUXVSM11M105+5bGVTRqmZpnsvFoxB5XUDxmhYtd4Fg3vYvH6R49XCsrFtxMQE1NJHFDLwKsMHyfzcECzwYNaq6VL
# DATA o+aAZBwjAghZlfBgDA+kHi1eZKMoXRMTKV3UBlO+dzmlbnFavPqYujYs5qBRalS+i2xffta2TE3zRPJB4/XeD3mKxG6ceuWP9q2L
# DATA aMrkR/srNswz6QO/Xv9mwejaZHQbrAuv39+9H+emC8utdSzD1cbW0IUo5b9iXZT8q+wG1DUPVVb5sxhxdXUQoW5XzcYpfTmoPykk
# DATA R1j9R4915upPTIVYteB365Q2GVv8k+iAkRO5qSc8PzL9+yiNh4dHNAzVGlyyQjep1+XuGhfJPLNpMOBkOkil3P/tVJuU6gj6DtT+
# DATA j7e2kS6dXwtaOlWpQMpXdERe/LGdcKdeN4/UvVqTHnky9ivjoDJuVOZqCK8ukjk9PvZl9JPXYX4FmCwJVaAPDX83ne8FtSZeXWnX
# DATA WscnlVYNX/ZpRK83VU5VnewfTggJkUkg7IoMyK80JLCGR6Vaqzda9OjhNHykyuC3B+NDlal+Qv1zSgVtcKaD3TLny3BaaVDWAq54
# DATA ZM3vXpA1ykvQQnUW381vbsib6SWeqnVKsVFOsPgk94wnqGBdtHZnMH4ST48q2fGRsRrWXDu0+qsykHC5SJ7InLjC+xXEo6uuAmE6
# DATA P6iTIVcwYdrDk17Va2NMNxkRJ2WndKGtlh0Xh8vJ9y9OomjGluzXWiVT9ustM6yYaltnuU9qHL2QuuxIXTalLoPVutS1FtTJINb6
# DATA IZpLFAvE4wKjB/xHOl6gXCv/fcLhkAtrodxPN73dC8Vzqaj+XUDgH5Whx4FBKoelbvmkhmjQY9A08I2j+FE0PPxJlWMwVO5DdMqq
# DATA j1Y+hLYH1TQqesMQbYYFlJNTFhf0GKngySc1gjSJHhyrok7YRtsVRz36j9n7hrF3OZ1lB/4o9ejfTeMbd1BO36sRcqDXcFl5iNWw
# DATA Jm/SZos6gtw9io+WaWSAZH51EHI01Eqn1g3SvH+iVLUuv1ZNJS62hW7peV/6aE0B/lLVtOq5WfPd621aPcwDUjELO3cmu1Jp+F4Z
# DATA /lp2LvlFHg2Gxbuo6tByj3doyzSa06xwr1EhO6dG2atXqGVp2Mhz9KQ2CNPhY8uzWF6nza6+bIXZMh3hsPgF+GI7HJX3evMDzP6r
# DATA g3E8Ga4Wk2+pIXxeqU2XNCl9bAMEvkIJ4XfbeHpShyfY3m+jgd7aPrUePrdokG3Svw36tw1oVWonts9CA3DMrthdNgB142CQSGk0
# DATA lDIfzBZjqZO9YLbv6bJsaolgFbU9qZm4adnWaRigYmGQMLd4Cg1IBRrHD9cKr48PSBGxSsvJdbro23zVs51fp47rVJ54sYuNUmWq
# DATA EUcPL4VewvI5T2qILRi0F9ykXeJNvJizChG1b6kJfLtEDwzW9kBOSzYVPi4MVgL37HHeUza3xQZUydh/NNfNKK2+0JDh6GTMxzIx
# DATA Wh3QpIxHUZ2jAyrK4tSUkT1hTba/FzB2raVRs+p+gQwrOha5Bmk37dLVD3FXlRdw1FvyOOYkfrwD3CjNUWjkoHlTPIge21VSno/p
# DATA 7qi7h/jdmjQKTS+PLBBlsl7fwU3Is16I6QbNB3cwkoJteOZbgG/AdKsdwvYpxfHaq+8G0Iq59OaWY1Y/ZeTcZ0ePS3ED6iDhUTk6
# DATA ItB2i22aBgpkEpkWbabbXp1Ubuia/bCEbXVPWvGtJVxQHsIFEKgkPZkU4pED35pn+U0eKaUr5BVdDt4Mw2wcFSv4h+N4OIxmPyp0
# DATA oD8TIcJwtnhC3e2xiYM9Yuhuz40wP8jf17yg69tV2d3UsUtht3B2eoIw9BOsjUgrj8JpPDk9eIMgVkJ+ufLJK+/Gfb2H/r1klnzy
# DATA SmVKfzjdYp+nuhySH44nmVVNwe72qGIpj0tRqXLQqoTX9Tu9wuyWu7CaRF3UXQ+L3pFzHKiJT55iw3b360DnDgCwbPLdPJdW77Ns
# DATA oAX/qm4ohDV4prJbfJJG7DxaXZqJbjCH2jyeTKppcnIxylaYehHNTavrYbSZ/4RB3PT/phqgFwjhcXrlXvCEf9INR0PkJJxnhErU
# DATA B3sCbVsgO+bFuLIYyrSM6+IAuSn40Z2McbENaz2pUQ6ixzySywB+4N+p+uwbrRiRBRoEMyTLxXy54JMN5cqSORXv9q9i2WYNmsUx
# DATA t3CRpI+1212HZcWi9UBnDPrJf5lGwzjcsyBam4a1/ccbgw52pKHRxtirogrF3qIwyap3YmOR0xiY7ko12TbD89ON889Sp2xg5mpX
# DATA ZXE+aYIuLR6reW50KTCmwerm/NgvXz+FbGCxoThD3LFaVgDD5ml5MNIxxpaFUvSD9+y5lG2eQQk+axi7ahfNBtsF12FFo9yN+eGw
# DATA jIRe2Kv38sYpTCgCCdOpqWbRPexe+p2Ly4PImvkPD+RkSqbcc17SzKppNFwOomF1mnCzyFfqHevWxDjxb1W+dSCbPuhDOEK/CWfx
# DATA NA8Z5X7+kBdF4jW/6GzIKR/dF6UbVvRiVDngIfiYW1PBDyvkKyt11qjAKEDNDfs0P31oZhvlm548KawY6l1b2CFIf7xH08mM1z6x
# DATA L+/gzp2Tk5PaSaOWpEd3gnq9fkdt8MIGoteTR7ix7tW9dpP+4WVfWLwnGwDpO1/0ZCDLv6f8nB/g84hcEO+ZatQbw2YPGx/vvca0
# DATA J7xb6D2/7fm9cSM47n43aB779TH9t/tdv/2TwsOjYNQYNeRhZLG4KpqRh4yevpBdmsjTZJ5LkEzU/ja+Md+MRYbbP8UvvG8u312n
# DATA Nj+Zq/ai80G+o8fsAYiGvBZ+ajbgWVXSq3vNZstr9Jpe0KpPGvXA87uNaqPe8fxmo1gxw/awH9VXa7XT8Brdxg/8TnsSBH611/IC
# DATA nx6vd4/p77tIulUPiklFo5HPdczThYdc/m80W616K8ovVk3TN1ZeilS7/nEz8Kf1auA38cpqr8eZURnxfLGKK74hCOpe0PSP/aAx
# DATA 8X3fa3V/EPS6P3mv2eh5DZ/MJ+hO/Hqn2uz8IGh3i8XrDnpRGK4k2WlRrfTGflCfVtt1+ucYH5t0udHsjn2fLrda9M8xfSzlvN/u
# DATA 15ujdTlvbrRUtX2RDPUAJxQfq0jwgbLwQ57fH6jOcqintgffaLfa/QYumOgTPcL/OzSAZvVKcPCNyI9aUedQxdgOvtHqtTud1qEg
# DATA jINv9EeD7gBPcNiZfh62G8HwUJb3Dz555UF0lETe99+h6cJH4ZiwZ+U+bx/LaCisZlEa41k9pO10O4anGnZbEmTKh/QDQZNeUAw6
# DATA dwUImNuNN1Lzm+9E1KfjsCJJl5bmDsuBMICzSqfWPD6pdCQQxgmrnXK7TO+3xrdoplpMsRwot2GeapjVB3QMvegnCnfNC6hSICff
# DATA AP8ziLGT6PEllgfytQCJAJZgkQSt6pcDNx5CtOWNGMWoQH0jmC2UtrJStIvAnYrsrdgYw4abRCpPVvv6j9HVP3kFu/dokIgHC95J
# DATA PuMNkN6fg7jMu3vPbIGsfbqM0tMHvC8gSfeyfetec/P9NA1Pa6M0me6tf+7+ZEKPWs+qvXx/GZ2C5FE/gx5ew3ZAyi3PLb1XvU9e
# DATA ObAzOI2mOOUtAmfvhfM9TtSokjNx8sPotOKNwskExr3vPQZxAP1XEhBCft5T9kAyAe3rd6iq96xMvQqus/1Do1/MOi700uVk4n3b
# DATA 25Nc1MZhhpft0yV1hZKSKwdWBg48HP0UTgOm9T/0nuDI82BMuVJvuEyKePyJXWo+nC/FVqK0j/XjmTyufzhUdVEof7ah/BXJN6xk
# DATA dhSPTrVAlqkWbLFZU5YRDomvZjI83cPked80RQQq3D/f++SVb0jk95NXKGmQFkUTiMHWcLc6nUE34tthKclxcrIxTQGjl05ztpzu
# DATA xcP9vDTvL6f9KN3jND8BvSD9WtO1WXh0qDaR7gktHBIXXgx60yev4Osd6s7x7FAfc5EzLq/kuV+myP73P3y3Jjsuv8fHQ+g7WOC8
# DATA 18HF90Ok86OK9xgJP0FjyKOh3ZHk6bcmEfNufPJKyNUQ1rD7D9w36QTfdH7RmyjHuDSYxIOH1Kew9fSjeBoly8Xe3j76ODKVRscE
# DATA KvJMUTpQmCf8qqpCsoL1Dd0KmE3g5XY9JTNsaN4bzVBwtA0eYEK9KQhD3jqmTL+rOFsojWzZn8bUkBUvOuZmu0eP8cca2Gfo75uy
# DATA MWtPNTUnRNNxmgr9ADoh8eJ0b5/Sn+GGJyqrf47s/VAOXITH0Y8okzV68K1wMN5Tmz/5RRMCzVkopHY8ulCG8BX5+eGP1Bv/TEbA
# DATA OOO/e3wDvVE/98Mf6Vai+sfueDCA7kv6cv2UOTP5/hp5lclyGGUqG/mASL/S+8wmucV9TaKPFra2viFrD7jT7p2CF9Q8UzR+vPPb
# DATA ZJgPpDg0wMhnnDd6cqizupc/vqZt2F7wPl2c66gq/XmH6qACyF0Eqmlqu3eMXECl+K639vYD74e1Gn8eVtbdYRqKEHCGYnI+eHi1
# DATA CiOZLlQRRrf8GVOtZh/6cj7Um8kLG/hVvb+utr2v3+N+KM9IWrylPVPb2XEmlADFcVTjHv5E/i2at1nwKtp48ig3cL4l081GP5lK
# DATA MQ9vbkJ5mNrQpIJGRCIrGOCTV9bt5LOzxb9LxvijZICbQZLP7UF+1yOxfFtnonzyxrZRBUFyNl4Lv2zL9oHKyyegAp0S9hBrM1nY
# DATA ZDkb6lNnQFmP/kr4bnZEk0FAH49hvGfeSxdLVqZ7ywa7OjQHKtZbFswmtxtlO7p+AFeNh+ZvaiSXG8jr09yKwRjfor+Xh3vpmu8I
# DATA J6qpfq5kZkLmlL8ttej99V9TrmEQNH5N9+hP8m5yEqVvUOXtmSqmjpAxiZt+ZeFpQkkoONs1TkzQffVDz+oQqNSi0dEF2zSYvBEk
# DATA QHTdHjSLucktkcuy7/3FX3h7Omt37+qcIFOckDEBU29376qiwH5xiyzr0Zv/jLMg3Y0/7ktZXn1VGkqBHawc6urnLzncwbd9uSNP
# DATA VuoDo2M990iK8UjaEDeYROS3fXVPyX1IWmylnMMoY8dBLa9bdE1n5H6EvmgZBYpj2nFrBy48RC9CHpWZUiXrRPaLFocbFeLY2797
# DATA jzHjJ6+8bQ6FoZu8ugfY98kr0vWo/N+S7zwH5O6+SN7Gtrq9YP9VFPjff1P7hP43e1PPkpNkwaFWL1x4Ps1YXpUE+LAZJUAPrX8P
# DATA gac7xVvzd/n8rv/4R+tBnaEdnhtMpXPLDDA/kOkOZruD2RcdzHYHsr/WB7K9wnZjdQ76uT6obSJn/HPhBODEOr79YM6se/Bs8RCy
# DATA Jvr0dn47byvmc3LP13nuF+VU40XELXaglPMvEed7r9FIW+6GepEM2TArFV1Z77JW8ORCOOFvxYPq5cUr6dKDBJUrbzqdDXQ2VBz7
# DATA 3vdW1r4YphIeKB38t57hL1wOroD5PW7aA2p38MFQewEPpYtTbCo2z8+FNyAbh3wiVluUpzZc0LSQjyMv++TXPER1PcxBKM1POR+8
# DATA SylO0pr3vXk043O+Iz67Tw+pw/xsrB6lNYbVkU16sg2BBZ9wN70ZWg2U0EzxBuzIvOOVYtyaR4DPE3O2CS0QyD7CuTRDw/OXOOYM
# DATA g8PpblaG8D5YmnCvN8NlZj+Sd8T003IO2JDVPGAp/jFjSJWMEOShHjMEUlPdhuBywhQAo2VKKGK5yobw9Txsa1Jw6M2ht4vQW9HC
# DATA HL+O49e5LGzbCBBvinfnAbawWXQQeA1imyDOMww8z47jbZu7xO4+z6arKyA5Xv9g/IFFEbUlR1/jxsYgJDiWYwK6klUUcG+6/5rE
# DATA RHUHnPF6FBpJUjPPmeEqv8JRMd7+UWvxJiLNhU3F5w1RuDgNeb9RS20miea8+6gmI/sdzmMpqxKFMOaAbztkVD9l8mkumGw2au1r
# DATA zKZERuhnHaXhC69JoFVlSt9jMmUeei3hAT/PXIA33/MPgvprdxKFCsv3tNQ9rS33+HV1E33I77oj2cqLorC6rk21CkYP5t1gYVMe
# DATA EWzgJxhIpFN6L+8JVuVUq6HwXto080sy8sTH/KI5+emF1MAdSQLzJ1Vbsk5rp5Jf0jvUzJV7FuAMMSGzBgCbmopBo3T7JZUKxC8G
# DATA UL5HzpDGZwGNOmpt9X/42GjGPZ+BonG0cSo4subdHw49PhOrYEGm3WeOIb13sYaiWD0xETCedgn6dQn0MigVIE4jDt6IXRj0tvly
# DATA MuEfl1iGJacepxr8fz+LhHlHSGyE9yfux1TFQlWvSaS0zWPBNuMsECwBsGAojZEI85o4w7SQijSTwU+zXDFen4BA3xrl4AP7EfNl
# DATA cqXxAC9Nwq3x9UfNtgN0wNkB54uAcwkgOeTskPN2OPwcMFZ+RG/jzpEJZ144VL0hh80lzkY4F8PzxoyID6MFNejsSKjtitSLoi2W
# DATA jOC3EkUBmTMlCh9iGSSX4rPYriitoLYsvjZuMP+cJnLWnZ1y3JCQmSGpBILBPiXwLYaSXSbDTkYjbP8CTR+PBZk3Tk7oZ49aSNwl
# DATA 13XNU+AClJaUu2P4XYwzyYgHBq5zi75SYlZcnKLTW4Qczbyfwl1NjKczJbKL9i4H5cIBYRwQaZ7QiJWXDJ63ylMG2RDNkqnhJOPt
# DATA YkA6KOIRYbFMj2pDarwxjWbcSlxMOeVDKcyYVBxhRIJORzJ3EhCj42XJlFDjQrELhkAFDz3NFLKlnG+GpzwSby8o2lBClWhjXcYH
# DATA Kv44iiIq1jAeMbUfze4A1EBwiD2M2IdAZrWQLRiso0y/oCviF4aA3kcs5+OxTiESZGTF2rQIDJIp6oIYRNdfnopRny5gz9gkuqWQ
# DATA H0bZmgIKrCiY8CqhqjF1QqkctzwBKzyMbIIuyF4njdaBWDRpReNIKMWFwxhn78TRCU5VZJJkvR+C/2VIlUi4kLEfig+ctyQwwU88
# DATA lIirDimz2BmseyrvFDypp9Ka6nQUp1NeHFk3t+VCfUR1I/NxaP3OcYyUYJJhW6ceZNBzvvidSfxa7qf6YHMkKKCm52EmWJhHJ+89
# DATA Te5JoyuLPTCUVpLfJoZMnechw2NMDQj4UkuHy0WMYSNMmadrqpgnmf1UBhToS0nYmBACrqspxcbS/uUsORH7RC+hLoIxEoStusBv
# DATA Jpz+AvsqUdvSF6lAc4QSeGhk3ya4xIoroPNTK2NLQzwxIl0pTxdSam6qPsJIVGFSQmpyHJDGjoxwhUG2MAzzFGF2WmaTNfMJm1bW
# DATA wvmCmb+GaP/Jk4rR0FkcQeQ3PbUVdP6/85+f/fbsq7P/ffaF0sj54uyP9P/Pz3/lnf0LNG3oh8/o31+tSuf8T/rhS7rpS9zP4jd/
# DATA PP/l2Rceffm1EdH5HSUql/krhHZ+dv7Linf+N/QcPYPboJ7zFb3p9yzj83f0g2jq/P7sy/Nf6Mz8iW75rQj1QGzHaem8ALMZDMo4
# DATA vkQDTp/+LAqk2UdRQumk8UBDsJr31qP5RPzzhEfESMaGbBzPabSYWNEIPThiFXEe5TGDfC6UTCbKP9FLNc3vVlEdLCeq9FRPcdI6
# DATA xfmNHkFuW1hnXcvcnLxObjrmVkC6/HL5gYnwTZu735Xv7NGvWWGH/Zpy64na3Apn6gR2dmy265fYwdp7xOgTjVPJQ4wMflF7CMhk
# DATA UVQApmPyJ1yPTLefLTBTLe1W1tKcSMIcSokXK/o6F5vf5oDmmp71rGR2Li6G09lxSOAmkIAW3LkiAHhJgpu35vxvxPfv5Pov6/lv
# DATA x/GLea7WQ67B8/z1rpsQ47FqgKV4iq9eU95VIQ963XSuVhJV41GdpXipEr6JpGoyVTcVT1Fge+n4dDGecipywIQraFcJHtVk+UIk
# DATA DcQTlpdZYqUWLOkL1PZCxWflmNwoPE7gFZTWjM4xXiDiJuxO6UGNGNS5usMcL4hiEWI/gBEn4Wxhh8UGydxp7DiNHaexc5MaO7t6
# DATA lZ2mObui5FuG/FdB/NcB+J3ajlPbcWo7Tm3Hqe04tR2ntuPUdpzajlPbcWo7Tm3Hqe04tR2ntuPUdpzajlPbcWo7Tm3Hqe04tR2n
# DATA tuPUdpzajlPbcWo7Tm3neVLbCVrhVdV2OqPWaPACqe2srj3vpLnDtatqD7syPX5Xu11gSGs1S7XebHeLujlR1B0pYSMcbqTsDTjR
# DATA RptpQAacaiDJMFWG32wXRXwaVOFrpJE6Ta8Z1D2o2/it3sTv1r2gXVLtafutVre/qpTTbHhNv/cDv9ccN7vHQdCa+h3fq//ArzfG
# DATA zc5xwy9mYRAMm/3+mkK0uvW8EH7QM4VoFBMIesGwtarYQxXrNTvBWNWipZ5jHlhRz2lfQT2HLdZSzyHjL6jntJrd8CrqOa1hNPJz
# DATA 9Zx20PY7Q6OeM+j2R8Nerp7Tbrf87s2r5ygbr7IZG7/QEAUd7W4LN60LVDXYj1R6xyeVLiOpwhpTazA+3Flpp/w2FeC2Q1sCMdRd
# DATA OFpwPXI7doqrcjtqotk1YBVtfMg7OcbhMDk5qHuIbtQ93ZIFgR7u16uv0GF3A807sn5SqPXSTYW1MnHnJTGcww37AVa9lVJJWhep
# DATA lXXbLSmroUa5Nt1RcstomvxdHEpVY8ZmFZ9Ca1+AEQuVZzemKoyevACFOJUdp7LjVHacyo5T2XEqO05lx6nsOJUdp7LjVHacys7L
# DATA pbITjwS/Yd0DFv/Y/ia2c1d5TOW45LcK2+L+4RNLpuex1Bsq4y4ng1NHJplX6QnI73zyyqur71BGfagdinrJ6o35LeqABt3FOPdQ
# DATA iQS9j2Nc0vMZyk9O+XSOfms5SzXvr9QZeOtQGh88Q1uTQZksVPUN9MO3t3n8a6oKg5lNUXlxqrZ4tMjLTKPjJ6+8a528M8Wg4VKV
# DATA QCa6pXM+7gi6O4K+8xH04oEwdxbdnUVfPTW4kW/zeTijXrLxQm+xyWk48scEtDDmLGdLUcS38TAKs4J0C5+IBrMllIvY02Q0nMk5
# DATA Yc2kwlvpSqdldz2DzkVgfkb4cibnU5Sg9CqEUOfCx9dn2kXkb81hULXLapW/XmFXmCB/Umzwijhc/5jzmZsrvN0W9J8Rp2OyF2dW
# DATA VW9meTeAmKnR5XOR4926wwyf9lMrDO1AlDjciQFN7mNy102E7mpI5bS+oz5vvluO1zPLHX/afCePuYpmdhBtvk/GbS4/f9pCKi8H
# DATA TTWdu+BQm80dLmYLl3vBEhA/t2ld818QreehTs8D5JOu83Kdlcg2OaxvRgFB1Wx56ZJr4z//8X+YcpQzbtX/nClKMeZMwnnOv6qW
# DATA EnlPWroERQIwWsJUDDMwwTMXNdhKY7JCFmUK53OySebXpYEZvY8msbOFHP8HH+sC/Eeah5a5qnnxQ5PMnpBxq8PiKuZl98z85LPu
# DATA GvnBahM4w2VVFFMz+uglXeBYMFsK3WsJAZRZWy/VRLmhXraB/vZ/bW4gbfTSPO+gGciQM91AH50k1EdTGtg8fcovUxCExqTlDJFI
# DATA cknzmvcOeXmAnGlyLIQUVAYmHACxwVHEwyoaSPYPq3aKNLuFaq2nbxVTgltrFzMsXLZZ/v5/bm4WNcRIqwgd6CBJaTJies5MTYTl
# DATA Mk9z+szpyrzK8smbh+hYQ4EOwuA7ojE8OVFNVMSRTM3OsLjgB63L8QIg+ulbyS7RrTVUPi5feoT71eaW0mO8NNXHYTr1eHdXPsSd
# DATA 4JqI4wyPwYVNLXNEDcPrFxjrInH3s6FQaUTMHgue6WgGERxpATUb6Ees3BEvhJMDu2Ptn1l14unbJy/GrbXO03ig//tfdvdAb8DJ
# DATA Rqm4BIsHfMq4mvKVPlRIm7tUOGH28tCbLsn/TMIU++TmoE9GRXs/EPCoHAxBJGgYSLdBiz99SxSy+yJ0lX/Ytas8SEYLrw+zD9E6
# DATA +bAGH9+nKpqCywacMQPyPJgcMCN0OPxxiP05yuIzNFbKeDyexhOcN0BNgaWCkPqny1jYasCCyMQq0oCaEfoaukqhGFdqoCIIlIim
# DATA DQLNFanue+8nOvaoOYV49qFigkkqqoxw0AkP4rphFfHP02gHvRzkLk6c24XSrhBKc5GzlyRydlm97ueC3bGw/3K7bLfMucmRLrBV
# DATA kxDlEQe1Nip3P6cskC8QadpF3ND2vsebUPFe7SXXruW9lkZ0k6L3asnVbYYdW4IvmATVPN9QYnMwqSKxI2GDPElM4CIPMinVPhUQ
# DATA nkKU29D85Q1d8ZaZyJeCFpCSwc4IKUJW5sJeYzWKn5ttMufTvBIX+PuIdM2OIBooAuPC22OowC1mQS18ozizDgydKGB1TipqM4l6
# DATA HDMhxLqQ1sK8B+jbw0Zc8G0eF+xBNrNJZfF2VXCizvIOL9yFurZQw7WXCTzaSTj46ODjzvDRtjW3DuvWYZ8SNW4EqTezDvue6H7a
# DATA TNG54uGzUaq4DZVw3vsD8+Jjg4VlTvVTLq+tbl1ZL8wXkvLlsU1ri/byhr1as+n+UqC9tJSw6alC+LcQ0970RDlMWQ6zbnquHD0r
# DATA RwU3rpwWWoE3WSGnMKdhPGR7kIWmb7+m6StVs6h7oV8ue05FS1ydM9VK5+VFcBwy1/p7NqLytO49Deo2ppKQmX71DirivKlgelro
# DATA QC+uhDgWmhashDrHSJ8ppJpM7LdEc+1PZMbJEDzSMykjIkn9x6xWLRkqUGr0DJ57Uw8kGFts9+wpghCeABjIrp76GEhcxh5ZdxxK
# DATA aJn3lVNOQNyNBRr1xJ1kteHyeeP6oHFua/neQuh46jGKWrrUwhdrgH99ULIlDshUSMm0oA34P5SI31dnf6R//3D2JWT4vvTwjWX5
# DATA voLW3x/PvoAo36o64P86+xMr/v1G3f3l2e88Fgr89dnvz//Ps9+efX7+M3r29yrR3ykJwd+d/xzX6Levzj/z6AsUCUUIEMqEyIM8
# DATA B8FC1g38kxMDfBFQf2HsHkUnhB14Ej0PQV2rRAAwqk9HoI/og7JLy4DQwIdV2ftKVjfps+aBGp77etDSY/Zyzq9BF+L0CGQMJH4S
# DATA LZbzrRKA90F14Q2XGTa7UH92AoAFvK9HidvW/1ttlptT/2OExQor+a0Feyvrmd+JTqN5HBHa0Pe/pS54YBmChHaSXrMMILOHsST0
# DATA csH+X53Roi7mlAB3bcLrlwKksQaL4NTnZ/EIgw6LwbOIM7bLpckjcOhEfHZZoDwAK6yQBrfBAlsYlkz9Lz9mavOJ3nuiDU1CqoTE
# DATA WeMG07j4aLYiC7i7WW7GOisd71mJA+5eGCcS6BDC9SEELQ14JWDwcgQBbw0U3AAm2AkSXBoR3C4gEBMtV4eBAc9Nr7oJSUCr1Gr5
# DATA a0MWtbgYhy8ennpHaThchkr0L8tXH0BjWFxjY6nB4qLEqWz6xNL8MYeesNbGtIjZPBrA8xsotpM4oPHrzMxNBc5kHx1V4AjyZWyA
# DATA 1WRUhXHyOEs2VPPAYovjs6EgB8ToWAFP5UFpq6H485QuZbyWqlpbwTdZJOTM8o2m+mre+xEE5OSCbNp7sAQMSZPl0dhbzqiZFnKG
# DATA nV+cORlBJyPoZARvUEZwZze00yTpsoD6VucIV5kiXOcMwakKOlVBpyroVAWdqqBTFXSqgk5V0KkKOlVBpyroVAWdqqBTFXSqgk5V
# DATA 0KkKOlVBpyroVAWdqqBTFXSqgk5V0KkKOlVBpyroVAWfG1XBqBMNR/4VVQX9bhA1wxdIVbC8Ar2TpmBRPK/XtMTzOnUjntcp1utw
# DATA EDWHozXqe+3AVt9r5up77d7Gus0bZurXu17gdzzfb3rdjtdrVf1W4PlNn9qLrgYdr9styfJ12r1uv7tOlq+QZd6HuZpfeqEleeh3
# DATA TH5bRYHJetQedNY8HwRB/nyjnksmdnd7viGvVPXVCvL62u35ZsvKf8Oq7x3f3+pako/NRuey7/fbdnv7ef4bO+bfthdpW368udvj
# DATA 7Y5dfFvsccfql0dU8du9y76/WHv1HV5/GZFI6SRaJFLGMkskctAJhx2/KBJpHjEikUG90W/1CiKRQb/ZabdykchBfVgfjoxIZHPQ
# DATA 7nabuUjkyB+2u6MbF4mcYTyvZg9P83UOOUJ5HF3DukNghTo05mL8YF6rEWEB+sjLaDaDaf2aPSyqwu1kauAuKuJ7KxX7To1ydlOs
# DATA LGRUL3ooXURpQX2PqpLHu9ZarW2pGnp2tajbPL2rpVg3etaKffKFQGtJ0HHLDgW1H0HKUc3oh2l0ANLLzSqNph4qpeJugX7lRq5s
# DATA bS8OppgmEzy4YiYCn4JdaopTcCqQTgXSqUA6FUinAulUIJ0KpFOBdCqQTgXSqUA6FciXTAVyVcRxGh7dBdSjUR1nzKjId+SrPsmC
# DATA SlCSi+/ZjALoVa/S02QLb2ND5J6//+onr/zHP9ZY8fD+Wp4BfmZP0g/nctgAb6Rk9k06AdL5988lnTfQ4/n40jScLUch8/TLqS45
# DATA j0jdeS5H33CoKhTJhegR3ciHPwkOZOTaCgqJhTM67vS9O31/wen7NUe43Fl8dxb/ac7ib+TjvNEz+sKImPBB5Py4t7iVbxt+zmdP
# DATA H3MbXJ3i7UCjarIw4gOyCnXuTaf7SiVR99AZB0ByQj+dhBnWzAXDaNlpFZkkp/FM1r3qinWSV4EU3yT22/Cvm/UUjVO2TeWy+bYS
# DATA MVm3r5ncB611mQ+srHcLGa/XWpuzbvy9nXV9UdnR3jA6SiOaql9QAistUwL7milBe231N+za94Mtlb+RoVP3Eli0DBAvKjun5XFZ
# DATA D5HuTKU36yPuBdiHedNifZehV8U4st4/zTu5fQOT7At9vjR3lC1kKJEnRZ7RmESeBt/cPxUpx8K4pHkHmL9Cp0bjCIFABRAx35sL
# DATA bBjGmPvxY+AQZkqNk/BUHI80J/v+TBNrHC1D8jiLKGJqcEVs8SkNcAS/cLRekYKsydEOBJ5fvwPrJa/okLVD1hcg6xJocqjaoeoC
# DATA qt6srfQ8MV8Ve0Fo6suQX30f+nuG7Qir2DnXEfPJICReMfxNIl0cTeNszhQ03kdGXYXBO/PmRIjMnUSszFrx9J4NeKVojmX8lB6B
# DATA /ZQRdVHBcYXsytxHrv/tWFEfjZM0/kliKG8Ug3/oZeEI+jpRSqCIKZhMq2TzJGdIZ4oiJo1Ss4gozE7Z846TaQRSHp5NEO6riE6G
# DATA UPHgXvLW5FhjQAgerDKqLawiKDZwbFXYMGUoYJthpPP+Loh5igMgtk4o1h7oQeYDosFEy1nIwIbsqua9Hs8S2BA9o2V2NRCYRY8W
# DATA DCR5SQUVpMbRJEPYSo2wCgKJCUz5ZZZQ6DowsbZsf2kLI0ySI13CD3GiWdpNzKowZ4uxIAv2jzgnKzK6C0LhNTlVbPk84mcPxdJy
# DATA v6E3RQr9a8b8ryNQtXMhNCMpi56yXJjHZ8Egt43qXWTbCvWB0HlJr4hOFWUWPPV8ykOYlFFYwYR+tp+3BwcAc3AaLgxhWO6PqC7I
# DATA YKmMMuFUfEpUZdjlOsH+EjZlHKFJbYM+zRAb59w8ogQWBA7jIdRga96bCXdJuD/DTAYSOAUYRxj8Uis3KwpIjKwu5H01eemHqrGX
# DATA FoO+WU8xmqTmijiJU7mgSfbV5Kz4PP9YnHrpxanCtKrOUyA1nuVjGSsWiOXmovaKZv+p3ucb5YlJeKqkw4tQJaOR8HrfGbALZbme
# DATA YTyV8ed634Btivfe174DZZpHs0E8ud638B7ut3QP0kto9gh6ve9riYDFKDJ7hqjjMZacUW8rvuvOcnJjGrRfv/mVU6J1U6vdKYPd
# DATA ROprP5G6rPTs80UhbPb03oSGabmyr13BdA3T8cX6pZOCgoJwAHMYssgrvEVe9/niUX4RKUR3lFvwChvLNQjP6ValXsxko7YyOc6n
# DATA vRXvCAzN+ZwGszAvxAQYW63MPHRAU2CbP1ZYWzFpyhalWWkeTShFEjT+FgLdgtUSejmOLiaShk1Ow7kWctipDda06AdpxBH1Aht2
# DATA FmWZ1ip8iaBbrnDVDx9GaUHe6p/PvoDq1PlnZ39UGlS/ZZmrz8//D5ar+jfv/G8hM3X261Vxq3+CWhULUkHH6rPzv/fOfnP+y7M/
# DATA nX1x/gtK9MuKd/avdMsf6PvP8N07+8qkBtWszYJXP4OuFf3XaVq9CEq2ZMN4HsEGMjCmwA5Z7llcBKGtmD3BEKEJ0JWrwQlzMglp
# DATA zDhowePSSAnzDOVSgjFO9teKRh6NHBlHurZKWL2ODbToJxEGCydgZQNQGQRuW72q3CI3p10FSuhh6b1rJavYxMyNb7LB3YxYFXm9
# DATA udr0CyvFJuFkGJ7yPkKyj4eRE6y6qN2uXafqdXQDboF5lOKsKDPW4zjeiAW25fSlR9gdXCZqFcTagqfX+0GWf5RGwzhCNBoaBTSm
# DATA RimiXflyihoX4xnBoaXUsDddZjKeCQw7FVXvQTyPVlSsdrHUzXim1PWelXrVLoVwulUOBVwZBWiZqis4/5ci8nRLjv/a/f5Obn9X
# DATA r39bTl+MsVh64+SfVWe5CfWpYhG9cTSZA50Q8IAEs8lcXuB0fLoYT7EiK0U/EFcLoneccFnwB0hLo1pkdZQGTKgZvUMAPzwmP5np
# DATA 6kiF2oy3HmBNNl0ylyLlfxobXaDt2lNqdwQiTBGWqCM+0yWOmHO/wZlLiMMCBCxPxL4gEwhRRf8fFuAF7wPUmyiUFBC/hAkUIDVF
# DATA /2BPBXCeXiNfLhLQQw1YqcsJTDmBKScwdXMCUxf5kZ3mMrtD3VtE7VcB7deD2Z2SlFOSckpSTknKKUk5JSmnJOWUpJySlFOSckpS
# DATA TknKKUk5JSmnJOWUpJySlFOSckpSTknKKUk5JSmnJOWUpJySlFOSckpSTknquVGSajea7aBzRSWp0WjUGg5eICWp4srzTjpSdqUE
# DATA ba/R6X5abVb9btfzW81qUA/or+/59E+z59HXYg0Nom6/0VrVg+p1vACqTw3Pr3enVT+gf5rqa0kIiiq5PuivE4Lye5IwlT8mx62l
# DATA jxqW9FKj1baaXukgiShRUbgqaoZRK1rJaLPje0GXit3y/EYwbXSrfrOlvq3kM+r3R2vz2Vi1r3rLa7Za43bdf89vBl6z649bmi/O
# DATA 0sBqNYNoXZKrFttuUk4b/g96zWndC1pV+sfvTgN6DTVLF5+rQZe+rP5Qemm3224Egy0vvYzUkfQQLXUknc2SOurXO34wLEodjfh/
# DATA ttQRfQ1H9YLU0cgfjvp+LnXU6VNVhUbqaBgOWr1WLnXUbbbqfuvGpY54h0mVoYetJaQyW5x9+vCEnvyXurk9GbA1jWRmsE3khz1X
# DATA /uYd1IcKQbi2CcLJ0tuqQJGV9mpAnj2sbJujh6KHu4oTaaQRlBPwLuGvtzy23XlvFCGyWtCOBXoCoTeXp9S4HbRqRzVtsX42F8cp
# DATA CTklIack5JSEnJKQUxJySkJOScgpCTklIack5JSEXnoloZHSEeKjV1Tgysnd0bfk0vh0KKuHEPshcFPJzE9ZyIiSr56aq6cRjcjq
# DATA slYfehvpsoLQ6FWqoSPWB/qYcigXT4pCROr3B5Q8/5yt/fmdGUiRABbofXzf6dr7PkoW4UTO9/Fd74WLcY3jBnujV09ezV49VTfb
# DATA OkP5SRZ3VNodlS4elbbONbkD0+7A9GYqv+fgIDXOpI5yMw9PvRC/F+jNF8x8IvaMFjAU4bCbCn4Gbd5kkpxsP+s7jR/x8eN5miQj
# DATA ff4YPOOmo5L/xVaUZRplT8FtTh4xPUVRFlQlKJ8+bnnfy5ZzDKrRUPXoODPKR4RslLBRSg4P1gk6vUm8wCJOQpOHjJmwRchkkC6n
# DATA /UNww8QzPo+dmUPVIwR7j/n87scI4RYYTFLmdBcG7WyQJPzEYDkHzbaca97GoP0GMER6KvvoPHZRedFGIFkHCyCS5FadRdEw08OZ
# DATA lDdbpAKXqR3HyWTIZ12RcyoszYGZDhytMsJvR5TlySkThZtqM20nzDpMk45T6ZoVncuAidwkWaDodKmfnEy8cJIlfDB4K0X422Te
# DATA 3HXk2Da9NUqtxmPC5j6jTa4ufXOc6VP0J7BFDM9M7jPB+V6M4zWPGdXzkXyADSkR6NHjCZ/Mxdn4rOa9wWzNbLueFqiBOVDmkSpK
# DATA Gw6xEYjTMscQFat/uLiI1J1rjvN8Qo7E8ApiOyrOv3s4SoOXUdcJp/w6cnTcOooSfrBcSONiW81cnQYWnnhz3htXJrFS4YJZ/AQ0
# DATA 9SyOkxlG84eSnsRXOEWChhO7SmJznjtMp1fjNX9diKhRddT5L01sjk543czmH6Ly0XgjBKdldLoBQvNc21IIj9AUDES9nI/gBjjN
# DATA DTMjg5qZ6nsYZuHzboDi/D4P+wYrKTaJ22MC//oc5M4TcTMKN6MozijKJuWmFW5asfP0YeP04+amFQ9QFbkcjmRHTymee27A25Ao
# DATA lUAaXebIl7d3dJEspn7ADFjmQq7OUb+KIGl9s6xnHtqjW76rv3h737wos/aDJsOFi7mKZ3ddnpstK8u9XRVUOd7ICiWTxQ65VLfn
# DATA Eq/qewFSrWTNrsxGUSF1S9Yk6Ek/F6KSO2RSP2hyaS7kuLbWuSijwbaMbhRClfkrvJXV015cNVTpanFWJDsynKVv09hCvcM7MnPx
# DATA itfuftMzdutNCVJnXqOp7jlBfJpm+TSRjo5SDJT8lJbMwvRbdLP4Rh6O+KviYZOZqRE5jZmtNh6YoQ5vjB7JmomeMmAZDJN6pFWi
# DATA MmN6Lmss0wS2mWiVydOyCoFJfz4tkdyp0weRZkHbQeX064O9nfqOw97bo/kOaH8tgfZlVXaeMREq7wDON8iuAlBbhIZJB0MdwTZ8
# DATA oVKEzSo0z5Q+9YWgFeT/XrOmUYno9boVjVaoctfqGe1AXmvto84pbPEtAnFlEo4qRkGHUdYyGyuAVbJT7BSXllW7xV8bN+69ncZY
# DATA t8EuRY4i0iVo1MePgGE4+i/nuVjtMC7CHZpAYhYYrVt2UayaQmQq/KTqIANv4VKQpwhgaFpqRVQNajHZtfP9AGtWyDnhu1LOhXbX
# DATA LKpQ7nj9wvQJ4RjVyzJKgxTHybA921otYvpUXnrCWcQtGUa33zG3fKxtlrD6L+f3AVaC1AKdnj5HRXLUsLiwx0smE7PqR3lU4pNY
# DATA gcAi2OaM0svW1etLw91pKQcRcBtAh8fSDvqHsy/Ofn/21flPz76E6M/Zb89/yaI+UA/6KWv4fEa/QV3oV6viQSsPn/3x/JeQG/rp
# DATA 2Z/OPzv7/Ow39OMvWIPodxWPPn1x9rsqPfElkvb4nq/oHnqHSAttFBOi1PGWz+kNdKMTFHr+EfX3wV/G68Q8mii1sNOKLAjikgy0
# DATA andqGh1Bf1nTOcvCv7JX49xTJm0uqEzTaLxVQ+iNcSisBhZluNMRstC1GhJuW0loXbvcnJoQbwgYJ3Nz48fqwnpNoVGcD9NvxwsT
# DATA Cb5mNSERNWa8ILEiS9HnZdcR2qXFrl1N6L4nwusQAq8ulv3ItLxE8GPsoZ16shO85r2XkAXMjBAiNeIx+N5B6YE1AubwACwL1WaX
# DATA EJ8nsukjRfhwynqMEqxj8CVijSCJLYsHbTfJzSBmTT97VtJB24vgRIOcp7+Mp9c6QVd08C9H6Oy2nPuN+PadXPvlPPvNO3Yxy9Ua
# DATA yDe63l5vuQmhoLxkINGiBLLVPC8QccNmTb35T+d3acrOh5xYTkQ3IBRgYv6d9U2wBMZqK2pLKL9lGs6odJkpt5TWJC8yQ9M5DWGz
# DATA xU6yQcBXCxzkRz1QSqOURrvc6cey3K8XtpAMk8mxiJFRAEojqSojiXwqgsoVy9MnkPlJRiJdjBeRIXoPFih2zBGPeORRr3ooaign
# DATA NFBgzyD6IG8wSFF3OiDq1IOcepBTD7pB9aDdfMqOouYXY95bBu9Xwe5PC92ddpDTDnLaQU47yGkHOe0gpx3ktIOcdpDTDnLaQU47
# DATA yGkHOe0gpx3ktIOcdpDTDnLaQU47yGkHOe0gpx3ktIOcdpDTDnLaQU476LnRDorqo/oouKJ2kN9tDFr1F0g7aHXdeSf9oCNTZN5F
# DATA WNSaGbai4ai+SWvm3muDOAX+F2GfQAqihH06TNLA9Aa+rxSGCre3680Lbrd0fihtj+7x6Leq36O/dfq31/ouXZ/4vTpda3uB36Rr
# DATA 7WqnVw2awbjZey+AYFGnO+40p36jVW22xu11OWkGmzKuBIzuHBUMqBn4yAy9YVr1vfqxSPRsqcZo1O+110sk1VfMk/LcCurjdrP+
# DATA Hkrd7LWOm/Vps96sNuv0qSxB1As7/fa6pIPLqwGJzWs1IOk+lhoQFWPQaRTVgPxOo9vs2WpAQb3ZbQ0LakBBt9Voh7kaUH80bA6H
# DATA Rg2o1ej0u1GuBjQaDUbdwU2rASlQsj7woctawlrKE2HjWnU7CvHoZrid/N6y8I+ZKK2bFOkwGua6lWatyfo/Aev/rK5HtYuZ0uDG
# DATA GqYFu3BBqMbDtHqEqTH0LOrD6Khirb3bn72gN39U+Uaj3uq0+xz2269sTql3yaR0lrN5NLisKpHGvIgerkAqa0Vu8+K4WgqXmHA1
# DATA ox+m0cEwTB9u1h7Ka7hiZ30z5ijBXrEhxk5OScgpCTklIack5JSEnJKQUxJySkJOScgpCTklIack9NIqCSmln4+sY135ee7iOa6y
# DATA DI/oBskpb6ojrS6EHQHoRlDnGUxrLObzRjJlAvSVQ958vA1LScJWFeKgSjJTx9c0IW3xoJj0UZnI6ZMW7oyzO+NcOGrjjjq7o85X
# DATA POq8kXzwZo5Avx0z1wWfpeUQZPn0rD4K/bzRbdwGH7dyLjAdsldFGY5S7g2mF1E0m2fNgJVfMSTN3bXc3C2bpNn360Wa5tYWqmt2
# DATA fqB0UaMXX3hNsKxhUZZ7coJr/dBrCQ+mNoV0m5d7PqSxT8kLsZ28didRJIFrnmhzdZFv8e54izR6yFyRFz7W4hfZMGAKQMP0ycVn
# DATA 70hpdiCqfkvbJ0zWg8m+uCzV70VhtgRpNA7WDsI0J6h+sBBKPhpJkmQhN8ixZtD6hEcge0Y86oR8Vs37Pju3SXRMRoMBEIPqVKXN
# DATA 3ViJ0ySpIR5KE4KTNe9DXgAQaCQPMN+iIvYjd3KKhqaGiBcF+mqIaRWO7cs5Ui9d4ow3jlyHOGAPDkfjz8EfSIiNbJYbP6PZ2TKb
# DATA R8J/yIzZ4Ww5giNOMZeSBKGLNIxHI1xZ9plPPYafpsRYdmcd1lMkBFSExc4E11+Xc76O3trBVwu+Orz6UuDVy3JbP2PKHl7Xzhdg
# DATA t3Nb3ydvxKCRASTj2CynomAdhWwLx/Vtk/28EHwXN0FrvWrX105tvZbT6ar01vmiv4ZjgigU9omgLMo2l5NaM/w5JUgjgpq8FESv
# DATA q3mvC28QzZKErCYKZ4AoH4NESOheMjg3lhkVBUc2N8AoQl2xJn4mDJcQ5iFQ95DeoBVDLmc439NELIbVyYTDXy7Gk0LNODDkwFBp
# DATA THXRPBfNK46dG1HUMyY0ZD1gCBcnk4nw7JcFu1U/CbOcwq/mvS063YyS1tHzFbj85mkyiIZQ4xYquiT9dBlJLOdp9Lnvx0bU2ajx
# DATA LsiDak3AabwQqWnxpB5zuXAOltzJj8LlEXnND8kNa7XACicgsESWe5S8AwaMcDRCUIxDJXnI0/jpd2bw9wvRr10qtYho2o+GIEEb
# DATA Rv2UPLKoIrMLZRJA7FDaKmUt3j+nZxQ54JBMAXFQ5hRU0CDT6ALMcYjXpBIsVeTThAGGk6gfpjXvXeAnZJOMlCo3VEJgwxADDCQR
# DATA +hMhXhszMd46IkP+mFmshRKSzaB6/Sk1fDwCz9s0wtpfPNgqRj5mVms2ntkCERyOIpsifwxRjmQ08o7IZekiyj5Jb7KkSh2EYGxk
# DATA O4a8engSnkpgSudTtWGmwzpcfewHKBmVc6qXTBi4EV9iFu5DRWsIKsyUTxYowzXmXBDWWMB+WG/E61MGoo1RZ1Vq9jTiW0ATzvrg
# DATA OVE1CKdMzyIYk1DhYyiTMP1TPKGfKzoOxQXIxXYGYZqeMnPjfaqzkON2KiFRmBfxOK3jcxwyJV9eSe9HMZdK4sSK/RIhuaMkGVrh
# DATA dnlrQh2NvOFI+lqxCa8m9o2+fMqsjzTGfPvSYt/I23WLfQsuj6WDK/7CeAbh+Gh4A6Lfr0PzXtGFqq0jN6Dx/XGJhfRG3sTi3u+i
# DATA a8gYQ35NtuVkophzvW/jU0AfG5VErBDNwzj1HiJaHK6W7iYVxb8eUx1LXCYJ0+ERYuu2vMz/q2RkvmJRF6jDfOGdfXn2L+efnf9y
# DATA VU/mn+m+3579WiRf+C5WfoEqzFdnf6CPn7OWzJcVz+jLfHn2+7PPIVfzJX6q6qe+9Ojr5zopuo1e+LPznytxGcrH+d96rDHza2jT
# DATA QIXGicq8ADKNM63ZtRKLm0cJJKCV514IwfQber4mcY8j3rYNJ6dEw5i7l+mFc+Uu4/goe9oVLmfDrSoz9/mW/M1OY6YwmzMjw22r
# DATA zKy2y81pzHABzV3fAZE41fVkVL5vCO5nI+iF/b6LNDy9TmkZ6gMZYexUCMxppgE0xjMxNIQTl9neVNeuKmMGoWFMMJ5P7AnUIfiK
# DATA p0ByHz/y2C68D3l7gIRtj7A/ct2mctE+BEe7ZvpGm82iBXOaY+8H+fBsRUNmm+VtxikrfehZ6cdsy75Tj3Eu/alcupaTuZInfzli
# DATA srfnxW/Aie/kw3d04TftwcUWy8XOt00+wx5zE5Iy5YLmyjKGcyLPOdVmFCqJGYTfmG4Aka4ZNWkmq7UohtHPELcK6YnjOGW5GDSW
# DATA lpWhkocZLuLIuFEUxmqoONZLiMicAm1xbFdSPJJtZpgm0Mf+RCJuR2nE5wGk2vVWNxVbJ+8PKgT+fqEeySH8P1dJamGGosxIlDqx
# DATA GCcW48RiblAs5gKfsZsk/IXI9lbh+ZV0qp8KnDt9GKcP4/RhnD6M04dx+jBOH8bpwzh9GKcP4/RhnD6M04dx+jBOH8bpwzh9GKcP
# DATA 4/RhnD6M04dx+jBOH8bpwzh9GKcP4/RhnD7Mc6MP0+40+836FfVhRqNRMBy9QPow5TXnndRh7Gpp1D2/1Rk3Oo3joNf8Ln0v1ki/
# DATA 0+k0h6vV2Qo8v1unCu0cB832d+l78TmyzW5f6bJwW0pbScOdig5LUOCVaPaKbdxsljLSj3qdcoJB0LhqgsN6L+i0VxLsBtebw0bT
# DATA v94cNsV0ri+HdqNQW15DHVqNcskEN7Sy1SjXkkO7Ua4lh3ajXEsO7UZpSOLX11MumeDFPeVacmg3yrXk0G6Ua8lhoVFazevtKZdM
# DATA 8OKeci05LDTKdeSw0CjXkcNWYPXlXrGV/UYpRXUhVbVfdv7tqFGS4mr3mmFzrVjaOtGxVqthiY5J+qmRBLNAik51RT8taD1dAq1u
# DATA z0qg1bt8AoUi9NpPWYTdEriMnplgNK1nJnDP0jMLm+1mIyrqmY34f7aeGX3tRaOCnlnUHYb9Ya5n1um326220TMbtgd+2M31zLqD
# DATA ZhjcuJ6ZinqoDQ1mJiTBeMKSHKCwohd6kdrMz7q8Urlm0b+YclnH7DsRgdg4rEhOSntR1iRnByJ5kaeYulr3vTgbZvqyfpecvp0m
# DATA x0fRbktFrV0Wp61Uy6vOdsxE20gx7BzIRH5l9dBvWIvE6l4/KEZhtLnyHstxOExOeCEGK251T9ucVbc9DljwrNjM5jbsp9OTWFXb
# DATA 9c0aaHadXhDRsGqrZJM8WQ6cEJoTQnNCaE4IzQmhOSE0J4TmhNCcEJoTQnNCaE4I7eUWQnusrDumhrurpMzwmQpd4SKpizi6h4qQ
# DATA 24V18y4NbGQzezCt+G79MH6NnziMX311/zEu8m2H8WjvJJ4RuiIcdjpfJN8GiP8QohjTH3A6+491D5rfZaE1FgLZawa9Zq/dCXrt
# DATA O5yl/W/xH5WF/l1gwO/T7L0RyMDr7x8Ok8fyjvIr9vr7h0+YNnOv/8P6j+7dpXftHwrlGy58k5N+1T98EhFYV1xwVl5E/40T3FP5
# DATA 2Ke7FfvofEleTw17TyR7MI676ucfJ/Fsj0crqkHow6EzvKp+lAXavb2w0qfmCF/tVwg95khelXYS392IZicxGmYS2wZ5V7oHtRu9
# DATA ScpGM0e8ljG+zAhwgBz9fo6tBLPh3iTeP5Q6Kv7Oq9I0cVdD8T2/vl+8AS5Y5ecN3FuT09NkbE+0ZJ05+umYVRyzyiqzijkM7NhV
# DATA HLvKJdlVNpJi3wDryoeg49IMIJOE+T6Ys8sQrzxbIq/bUKdjKEBXJRLkJSMuzAWydOqhfERS3wtssiuKdL4lSNe25ej8LWJ0DF9g
# DATA +viA+QeaoiRGp+7Jxej0QysacW1J6pFApM1acuyT3kJ0/aI7fWEDJgR60Y3MsPvRSTShQfSCe4O6undGELh07+7SdWze6OXcoi+s
# DATA at1fao0G8UcZoYdoaKj2DL0OgSxDiyPwvUy1w0pyu9H2MImNlyXLFFq+I5FTAf+2oEZwOOT6dBK1IJA4UzQ+VMRTTx26N2Qx9M4V
# DATA tphx457N/0NlalDDTHSjMCKza9PaqKtaYLKT2tzXgTEk9yUOdDrQuQo6c3ThUKdDndmFePKZcf09YKkhziSHuCE5CvM3oNMIkk3j
# DATA QZpYFHhLRqiK/y6k3jUbQN1ilfvOOMW8RylnqEVKmEpukEynUTqItQ9k5JpGWGnBxoWduf+4ZPN7DyRa1T9FzCzCLhO4USOgJNq/
# DATA 5Eyxl2IN/5Y677YKUVV4FpbInxQ4VZhD/5gDIHOFDz5DOi3idFT+ZLlBCAd15tdiTxPzhU6Q+lxEntYdZqC0n1oBdgiaoi9Aa0ru
# DATA i7fhQA3O32QAt+muQQLFDeoux3zzG/nXzc+wEeHuD/BhC7oUx6wRnoRQbUgCJ7EF3hVaGHs+pEOro525pAMNSka7gyPWsrqj6tKu
# DATA i5IcEO+GMf1cgsFsTemSbw/+87P/q21KUc62qlkFxRRVJRlIujgVMEb4jj0TNHk0kmQnRNO+KnDXkOeL3v3hENR49LRoAQ3Q2cj6
# DATA eaLI+snQXsGDDP/EO7IiilZMBjalt9S818NZrgo4G8qkVH56G4oweEmjTk7WqATpYydXqteS9Vyhepubq7dgi1LLwMuC4akgi3Ci
# DATA 6/k+68mQk5hXpNb0xJprLcQmgEU8jWxRtvlkybNnml8uBdGzApKK6Hv34ynqakRoLRtDrIqhNy75Ab7Ok4whes17C+KLeM0wzgbL
# DATA DA3EKcmi5HXUsulvl63fzXWreq6uVYz4NPQu8EHX6ZvY2xN6jf/4xwa0koZUJ1g8mEHP/ATyQWRbS6o7aguZ4meeTw3aQ9BC1l8G
# DATA Ec1Bat4HNGTT1Pu+GLaYLxSgWCeJzyt6CG8ceq/bd+AMoYRLeCatNnnVvO/S14gNmdr/2gz5ylW8fYQoVPPH5GhpkkFJpLqODZwd
# DATA UcevCp9TrgUG7kCyLxjTXOpQVnwyGQvkbhgp4jShkh7HhFAefB/cpTgZmDFvaWgSCWdalKoiL6PfsIQieeNKP4qF8hR6ZMdxQj1E
# DATA PRzKyPN8DB7tSw0e/20Z88qndt66EaSCyX7Jx8Gw2QAZA2lgJNMhVLuXTeI51Sd3Dh5bIHTG05s+85vqiCAYVOHVhYmVhybvKFpI
# DATA 03EVYiExS6YRLhwtIx448HQ8k4kKjUuLaxk+bt75vcF+CZpIsTFtMyxKWGNxksiALFWL0TgTCU0hSo7ilLzbCVLRdsw0trFh+KXp
# DATA Orp+qno+YUFmdcY7aWjCaUUarY/V5I7SxhPTBAu5PHfASMGyEzK8ALOWK7cIV2TZ2IYr5opU1j3qYGqBVxMJi/8WqGjBV+puY+54
# DATA 0ii1i7Sevg4hl3y25UIuLuSyRkHBRVm+/lGWjQGU50pRoXBUYNVTTmytBW8SL3DEmZlQWBITKpbKm3AIJn+Qz5NwxT5rCYbnmav8
# DATA Iv0k6+CHrEry0Zd7r9FAWu5v+uh74XhdV87yWefy5UI4keGwLCexciRd+u8ggXXI205nA50VxfKYx91sMntujzXCHNZz/IXLo1Zi
# DATA xsG9B4zJjYlABDmcnZpVq+8mJ5BDPlW2822PLywRnSJU9W3vDbo/osEUYAggJEfC38YkLJ6ywc2yE5k9LLDRzuOlY+bfj5Wiq9am
# DATA ghhtSNgM+rjgLiPg1U8eRSt6UUVreTtmwUwOQFJ1LAcLKqQ0+8uw5GTrXCasx22rXP4Ty1L+b0hOnv/KgyLl2W/Ofnf2+arCZenO
# DATA P+WCl7i/4p3/lK59Sf/96ux33vkvzn929gWewL1f4vbfiwQm3f7V2W/O/zvEKz368Bnd9ge51elYvgCQzcs47p+qA4hmrEeheXLO
# DATA I0HNk93yXraUCatsyGfdWnmQOzB8BjsTjgjMZBo1woSVOxziZFhaGPPm+S0qlq8LDZhIZTgJyyKEk05/2wKWpSa5OfVK4IBja7hX
# DATA hscq6PJT+QllguaJD5VJwgRniIhdq6Al75YYhxnHayD9owLlCsE4UctdW/Da5S3vA5ceCVYx2tEVHjaHCLBpgSAzZgnQfjMejeIB
# DATA NuRj27LsuIm0Bri+dRZRGvRzKuH+FUXLnWxwMywp9q5npWu5UyGcwKXz9U/h67W85eVd/EsSobkl937d3n0n535p335rrl3MslAN
# DATA uczlM+s3NyFyWSgjpuRhsWDYVioFQLLT+UJc4TzF0AOdunHYj3nhb5HpVqMnjo6wwPKQzCCTeTzZsVrmxnRbPLPxwJOYDBLLX6Lw
# DATA l4HxL91V4hLVaDQBMW2g/E9oqMcZNqyBKGlHnXve9roiK6ksqVoAC7IgxLlkihSkgjpEBWDlM6vOo7TKqI5aYDnlUfbQggm4EVmu
# DATA EmDbCBucBqbTwHQamDeigbmzg9lpJnMJPHx70P4qyP6agL0Tx3TimE4c04ljOnFMJ47pxDGdOKYTx3TimE4c04ljOnFMJ47pxDGd
# DATA OKYTx3TimE4c04ljOnFMJ47pxDGdOKYTx3TimE4c04ljPjfimEG7EbHm1hXFMXtR7wUSxyysPO+kjGlJvfmtXGWxUVQV65QqvCG/
# DATA S40XJcua3Xa9s6bCIbvZDsbN5rTabHp+dyxSZ5bwWFmNLBcea6yIvtWtvJYk1VbyWm9vymu/3+62wpW8BgHltdu+rrz2rLx2ulvz
# DATA qsTs1ua12e/yr8W8Nvy6F5D9Xk9eG91rsYHOoNsO/ZW8NuvXaQPNzrXYwLATDtur9trsXacNtNrXYgOddrff6a/ktdV9ehuwkqPU
# DATA mu3OuN2oH/vt73ZL8rg0oA5aVxOxo7FUi9jJsGyJ2DXbNGx0dxCxG45aRRG7ZtQc1nMRu1an3eq0jIjdoDuI+oNcxK7Ra3U7wY2L
# DATA 2GEPVVVWN7R3bVr6dZZaXZcxZ37/5XTpykHXRr7U2pagK6fM51R2i6W2t8VS9ZwwT3R1VUbFmvU0AxMFNeXqtVbU4RBTw4KT/KfB
# DATA vxtduHhGNuV1RRlOjKFZVKdTVrNOZe9qinGyYqAWcdc2gQntleMFG8XmrBbYgk1XLcbpyzl9Oacv5/TlnL6c05dz+nJOX87pyzl9
# DATA Oacv5/TlnL6c0Zdj9kYlJccxTyr0t+QrH96jr3f0ryI0x2Dzk1feUsf/huYkJA7rsZIZa7INoniyx6mzsprwZ2a1T+h/s/sL3CbJ
# DATA qh+UAJv6xuIwOt0hTbg9PsGzJvE75VQ4GevRjD2CkTtzPIjuoP3mg/bugP3X+ID9ZdkPn5uD93lgazsbIpO88WnWGXkoQhYgWB7T
# DATA 921ciM/2nP4LdmL1IvadPFB5E9yIJRaCayZGLPM4XMCKeF8J9DAZAtUq9aGMEzPUQh8sEY3hHQze0RKiYP2ItcFCi/UbvAc0WYef
# DATA 9t6mqwlI7jX7odBEsUSDYlcgu000gbOcKGdTV+QNqH4+U45z6H0xCDwNm4sezWVaoVimy6yHW5mUSl0O0Wtb/IJZtx8k5OnG6rS6
# DATA bH7V5Nvvh6BbNDT9aXQSpjhQrwhFT8KJHM0PlYF6ExSEdRI4gB6HqRBTSOaL56EXIZOkfm+5QJHMIegyR/lqHnUtG9WGmbQEq9jw
# DATA AIFNGB6+DKPQUKmHGbM0KGKtkOVp+LR6vNiSvXegenOJzGEUMRmziDS0IYEAM6PGD1MlYJBMMqXHaNR0OJn0oXeCUYjzi9P2WzL5
# DATA gbxmTSW+RCfW7VQcRnYYuYyRS1blaKkcLdVV0PFGNH5jdFXfibkPMEgIFdGTZrChGntocVfdMifibYgDS3CHRXCAHtMINQeWyu3y
# DATA wPoxMzqZC7nCbbN+kURwoy5AdgeVYIk6QbLXBJj4EoeE8PILMqyfNxk2F/IMt9ZnWPKosuyXs1zfnGcOjdmmC9Pa4xffkcjU/oXV
# DATA XFRh1t/zPAdr89y6apZ1wIxueG99zO2CHOcJmExbl6y6XpttK9fKfHSmW4U8bxREfn0ZT4aWR8No8eLqIr8nbli8ezjnoze8gK3n
# DATA UkY4mUcvPiWi2KGk+GN6KIIe131vFJ1wSJsDxwsTUQUP1hoi+aOUieqM/59Fx1rzylCAfV+N63oohOBaCFl07J9lQF7z/oqQwpDn
# DATA PTQyWsMswf4hdgYJ65rWyJRQtgyk3FmoRPJmhh6Y0tE0Q3Tg4sWmKdvXGITb3tWBcAfCVwLVK2jL4XCHw7fB6ueHNlY5O90NOAaG
# DATA vmCzwENuh3yV6YXHuatTFKWVnMWUXY0hOAVfJ/ZWwesg8blQdsK9qiAi+txIBFGyZSwyM3IYZBPn6pXVk/OXcscGBX4fRqFnEeSd
# DATA h04/eRf95BnHUPGERFM33ynhZJlC4NMW5WQdVrSCf1Cxff4VlPPauKSM5EebJSR1vYqI5P1C5B4hbTIZiNKmEZqpJJiaRkdUYyY+
# DATA y3FYkcSi/4wwd1bss2SRGd9It80WMU2YZQWC58o1740wTU9ByprMiuHxNGTNRkati/RURYmZlBV7IFPJGGLmyUzHydXkwe6k+eqP
# DATA 7iL56pLZAylefkvxTf1qFkW6wJt9uWOG0Dg1M5Gn0grNTfmSzfzW5mbWnUI1swn650systeCRwzd0O9iiAXICUWTNSXErlc5Mkuy
# DATA XrgAhCmal14k8WySnExOhRI6ZWZjDK7wRWaph9qcN/BhgBybUfGpmnB70W6tEQujzCXb8cMtYsb5eKV7rEiPKIrkNIIWK7mc2VCR
# DATA gXNLaiWwvJ8O45BmgVMGqKNocUr+dIk6jlXwKtQ9WcmNmck8L7qQd8310TKzhEPO9xFmpBxz4wgYFghjEVx76r65raC31q5XHoMf
# DATA 7DwGk8Eu6BZR1428GWtvZw9PV8ZfrW0jzQpUI0TTDDLG0TTO5sx97b3LI2bIUYJJmB6BVhrMjLNM69SfJKmMr9JXZHAdhZBIRljg
# DATA Wvrl+lI9/8Pqd3ceVpXvInwFen0UNVSOahhqBWvTJWXdG8NlosGi4FBEW/h0HMhx0JRK3zo+miHUIxNRjTARWGFqcIDOdJ4yXz2N
# DATA utLMnI/r6Hs7FOyFGFrfvNTQqmndAUyGaXiCDsK7EybxyFqoVsE1fYdCD1GIbaFUOaC9F7xj4xnMaLixNOQZLBc1j0N+Zi1bbQ8Y
# DATA pOEcdc5HQvV+Ch0he7p23VrCK7Xo7Qp4P1WE9usfU8wlMAcReft4kBUlML84/+zs87M/nH15/gv6/FPoWUK28g/056fQsTz/TF9c
# DATA J4v51dnv6f9fnP3u/O9Y7vL8b1gU8w8iiclJ/4au/IL1M3/Hypne+c/P/xYCmuc/Z3VMSvvs9+d/T0n8nP7+it5JKeCmn9IPv6Wf
# DATA 6Z5/oZd8efbH8186mcwXIlCKbWkYrtSwqCyPk84OJBbFLqxP04MKfz/CZndEUQeQrFNCLcchR65CM0UwMdfQQxRuMK55bz2aTwBf
# DATA aDBFYyHXCtDk7MBb9TPfmJD/kp6I/DkFTTuGqseM21bQXGmUm9PQZKM0d2FrIa+pqwjgiuImmXacmNsf8FcPpF3LCUjCrlNAM84k
# DATA K4geys7GCGd+Q+gHnUYLp565S9vdgHImr5Lyank8xVQXqRkDUMPTIuIjagPYMR/r996Lwmyplm+pxpYQhWJ1BbQcjZUm9pyxzpC3
# DATA iCeRClmnHC8ngDRcTlblNHczyc1Ip9zXnpWi5m7lcJKaDhfcBC7QWptXgQMvxXLqrUGB60cCOwGBS+GA24MBYpelWrDlNp+3PnUT
# DATA Opyl4nOhEaZm7UKTmbL4pmYozivnGEGMidLjtA/ScG3x0rNh/ssF+PTbUBkSy9HyldnDaDFA3HtXOc7c41uIgTKX5e5/KjhhiH15
# DATA YI0CQw3l15MU+WRNAQ/wwjflLRlWVRwf/TzLeB+Zx3u4BIvooCJ5JRRX4lFKrZM3SnDYKjTLaE5600lvOunNG5He3MnX7DQFugxo
# DATA vs0pwFVmANc1AXDSm05600lvOulNJ73ppDed9KaT3nTSm05600lvOulNJ73ppDed9KaT3nTSm05600lvOulNJ73ppDed9KaT3nTS
# DATA m05600lvOunN50Z6s9FqDtvBVaU326POqPsCSW+WFp93Et+k1GNyi95AaMZ6XJeDU1E37OUVGzSFh4p/CdpF/cLecBR1V2sZmoBB
# DATA Y+wHrU+rXa/le4Hv+fUe/2m0qt2mR/i42mtUW9VOr+oHbS/oVTuB53foS6PYGO1ut9WL5B3FPAfNIM8zvS/PczvIsyzKopZhtBrt
# DATA aFXKstPz/FZn3O1Oqn6dstf5tEeZbTeqAf3Q7lZ9v1vtVFutqt/slazFjwaRX9I87LfDURis0zxsritKU3I/UDnuWCKMTasoRRsf
# DATA dgeD/hpFRr/rNYLup912tUklafS8OpWp6/lB/dMqtUWjSSX0vZK0Yhh1mu21eWt1O3neKGGrmnuWZdSLapF+c9BsX0GpkbueVmqU
# DATA XmwpNVJeBr1dlBoLV6DUGETdaGgpNYbtYWeYKzV2hsEwtJQa/dag27hxpUbsba9ugzTkcK0Yl2Bj85BGMrYoIUo58ksz4mb3mx7+
# DATA JajhMdzIk9D+1lpilF8ZTu4Y9Q+s/K2dS3CKIBS2Y/513M1zEA1NDy0AXgiFqna/nLCihL9yUchSnbSoTujfhvxbWK1qtoxsZKf1
# DATA zbUKjwIWqcwy58uXS60FrPUSjhulGi80Bo0n11uBVEpgN9/O6ZSahmexpcmQ04F0OpBOB9LpQDodSKcD6XQgnQ6k04F0OpBOB9Lp
# DATA QDodyFGIzn3Xr4qeomw6hvgjoRkt+fhAn3c/iVQ8k+Ue95RcJC7gCUkKpvo2Nvrt+SzJOJiK9mMhETVXtVKRKxcnIySyIE9Wx+nl
# DATA qL03j6NBpE8j4owc4od9tEdRBzI/eeNOh7vT4TufDi8f0XIHxd1B8e2828/NAfIH8SPpQhXyT7NTLPnHcsjSFr4xRx4t0lR0mYkc
# DATA 6sSzD1dPPeMoKI+86uz0CKnIycwsnESXpM82rJYSeuQuTjcnU4RG7XPejjl7F+Zs3lHCpogPm+/DeInbfkB/t3Bmk1NciPzhB/Lx
# DATA ReDLNnVwSZLI1zeTRKraFILI13GKc4Rj3XBKOR8kNst4hNzJVHAeHKfzoctKU55TEHhO4pGcYE4WrAKRsWtCCArJeKOI7GgCQEQT
# DATA lkQOHnNJtCLK03BnXrVK3tixSt7SnKDkk3WFvB5OwCvAXL2cXepMfMGcuZYlHKYV9UaILtPTqCleIOF5HTTnyDXjD3VBQn+xnMxH
# DATA YrPrqBjdDy5ZLz/YXC/So5SlLIeMTHIbmYUpzUm9Gc1pPYwzLAwK6lYsSIBmIBf/AaJhk4pmolAGQoKMdUTo8xzj/fGpBjfP0Eb+
# DATA 64428kGyZA6LHy+P8vrQbNNzzT6dTEfYNAKZBhoE5pheoUOwmpGSMRoS1CBnNqCKm4yTJU681byPMCFgbgVmShBcdzQJf2KIOp6S
# DATA fTYfCi9ZPx9s4Z7Vg6rUEM2vvbm+JDX0QZocwwaozDS7OYqMdCxvkiOjCZcDsHDcn3nLGYqrRxgQBLMgKmSZJmDeB1U0Ly4/w37z
# DATA 4Y79ho1aMbdYkrXMyDBNlmAfX4KpYiLgIeUzsoj3QxVrONQjC5iWYxlKGZbZRLyhmAuN1+X6uF0q25eFoSGH2W4S7ibhO0/C3Yz7
# DATA az7j3jiZfq4p23gfi9nRIqqsvKvl3mvUocstrPdforhmW11XtlJam0PlQjjhb2X6s5V9kWIwgwQ7h+Rlp7OBzok6aXzveyvbKvUk
# DATA f5VdznqMv3BpCv59UlD2gvgEa70w49iQzJMm8Dq+kD/ER6fZ3TynvHUvEp3TjsS2ntlSJeZbAA5mA9UWoPaf//gPGkbwK8eBUNkJ
# DATA gvQW0WTCUxclNCGMXt8B/sy8I0FZ4YLVIoZgYaMZy3g57evmCr10fLoYTxWaZcDKc4OjWH4W5MdkZJg2g9TM4vzyeM8jSLoUNXKF
# DATA aiuNcsI5wwaoV6BFZiiXrjgJ0xVO3WKDsqiRAY6sWPUS0mpZyTjU5lDbzqhtxd7c2olbO7kCYtsIDm+SfJcFmkaKR5/J3FHXvBBf
# DATA 4OB99oTw24AAzvl59lrLytKJYEXGlsPCtcKahiz10+W3afzls998xdsbTC8SutePmuHMXDArDHJApCwZ7xeF7m3J+HrN37z+ojYU
# DATA 2JmVS7vk1jxssptfMfntXWd21cYL+v09zf+7SBYFk9j75kXZNomYbOdXLqjmupXvxtZsK/hqFsxkVyqvconJR7zFw3SFzJKIgoXd
# DATA e03OBKs8q+3JdlAtvyTjTyxSVXPy3QrE3pEknlL8SbAVS2nlQ4DNSv39zOwvQecz4PY9CaYapmaWHD4Zx5MoHydisNUusFcnZcpb
# DATA s9JBvTnKyZuZHlitcALiysYV2fpGULdkAnqnlTdUUn1mNNDcwRhSrbGHSrWc0v3YHpynw3zSg3AG7uA5FSDGOcUwnfNCL0eOIUWO
# DATA cOXJOBIAnw9cKBmIpnlc44UtAh01T4nZoYSGaDpbzmnoUfzBRXLpO1zvLwt6tkS4eI7Ocwhbh+sfWYPri/Ofid4VlLO+OvsXJc0F
# DATA cS5ocX2+qsD1z3TblxDoEmmts3+10qFPLLD1e7pHi2z98fyXZ/9mVLrOPqcbv+R3/eb8v7NCF046eGe/Pvvi7F/JaMKJE9x6IfA/
# DATA g3tr6wakAtME8q5TjBNsbwbHsFJrBnpyGpKYvY9Gxpmwfp8wb7gsXWja7YrSDT1CZx+HfYxTMlsXNmy2GZCd9yPMELaJbX1Md5kM
# DATA OamtAvTPR4bbVtsqtcrNaW2J2rfRf+It2dZbrTt/nFFz6xuLBnadEluhCFtpcQW1QCiFcfJaFzTXtUtrfRAS6MTPlOtWvVKv19lr
# DATA UAXQEFXzPiAHYlAPK1jwpGsczrEWrHf+L8L+ITIpctSZEaFAc0WPyBHgbEFZQ+tCc9sMU4qd51mJZ11YAKeb5dz7dbt3rZl1ea/+
# DATA cgTzbtGjX7dD38mf7+zOb8WbizUWim7H6J6nPnQTGlmFgrPET6Y02+1i0qQ7zNSi2RCLZn0g8xA7iStU0BiSPtRpYirCJIaW1Gyo
# DATA XzsK4wnilYMQWkWsLVQsFrxtaCp6Sg5OLzDHs2yOIiFESj1kV7WsPGXmDMjkfZR/VmnirehjsjmEV+ginynn0+Yc35hhhY/nsEtW
# DATA iJqHEoBNhiyZJbAgM2fFqUQPTgm8PUKkLB6G6iR7JMAwyrAPMc7GWMcMEdUYiO4KyhWPsAFxMI6mocc731mFa86+yElpOSktJ6V1
# DATA g1JaF/qgnaY6O8Ln25sFXGUScA1zACed5aSznHSWk85y0llOOstJZznpLCed5aSznHSWk85y0llOOstJZznpLCed5aSznHSWk85y
# DATA 0llOOstJZznpLCed5aSznHSWk856bqSzgmaz3rqydFZz1Bl1XiDprMKq807CWVyxnJceV5xIM9X9Ah1F2+8WK7zR622u8Xqj11wV
# DATA cuoFLEmlkrLEpTr1bq/XXycu1ZBEBnHKFFTqZW1LW6rB+eQDc92imtSw1+i01z3fau30fK/fa/fXPd9t7vJ8N+p3Qr9cCdOg2fCC
# DATA oF0lw2712LyDacNvVf3A9/haVa5Vfb9R9Zudaqfj+V3fTpo3jJbkubrD7rC3rgZZLqxk+Z2e12z4ZPB4tVcf9+ql5EzdrSTXu4IE
# DATA FnchLYElvdGSwGq02/1OcBUJrHrUi0JLAiughDq5BFYwrA+buQRW0G377d7NS2DRTKhKv+80aQ8C8pXFuFXB04jH0yl6fEDO6D5p
# DATA DKfApy6wTiDVoZV1iXjLyeNSyMTyASt3hyXYb6B4V0Hx/AHttcvzwHVzPh0l7HKUUFYHESdcs9jWLhaiuBAgc0TPnvgoIJc/Ydzg
# DATA mhW7sgzX2oiPNtRihGGTaJcJHqvsIG5sTb/4+wX1VHxRG8XhuGJh68nm542fvuA1G6Zwm2W9jIHvJMe1zXg3T+tLxrzOJpeTCyeX
# DATA nAWn8+V0vpzOl9P5cjpfTufL6Xw5nS+n8+V0vpzOl9P5esl0vmAL6oR8NDy0Vb8WWDLlikDp7oqtJ8t0EMFA2KoO4xGDTNUx77Xq
# DATA ADyLMcQK3krTBHl8UyEvdC+CPDRGp0cyJpvX3i2BaWtOwBC2gslFRdS/sK2R22FfNMdMIvSdhopPXmFcI/Dcezs/+k84+jRbMxbs
# DATA Hz5hjP44zw22Wo7iGVWHUjVjGlHF+3BsJf8GBh/qrgipVnCOcRrKGSpudby1jz3KNL/kF1n5U4S6NNTgJNT7icGn3gnOLCr0Sb9x
# DATA BsmsufZxaqeqf6Rfvr0Nd3AbUvvk5bqbl2z/cSEzQkZl8qBJGtWbcBoQ+RDUf/jEgPlPXjGJ15A3equ58CqNVVBho2vU2/NjkHfk
# DATA Rl0bfPaoXF5VXGNsW/sLl3Nd4+2WDE3m8HpKiPGy1NmeYOjBIp3QlO+v/1q+YjMgfd3/i7+Q7/Qo1eknr7zFEg+v7D/egLwV6Kah
# DATA MFs8YMS+J43qKO4dm8KV2BQci8LXm0Xhsuz2z5RdwQRgpURC1mcxuS9CmNu99zUNN5eUD7IuQW0Zby7Im/rsfs48ILnEQ9sefMD9
# DATA lrd5YVFo41OF6hCwYPW9/Kk7yKnmIeSjsRsJ7o0Sk6JCoF69ndz+uSObeAEOV/N/r1k5oUiKcd26CWWukbWqCZdlyfo4jRV0i2es
# DATA 1UjYDWDGsGQZHhBmLsuAgE9AZDZdCofDKcepK4ZAX4xRGQ8bCrxkJoz2FqcHOA5CRvTJaMHiSmnEYXRW4FKCWwz0PV4YZL7xWfSI
# DATA Y7yKWeNCHaOvxzl5k4IDdw7c7QTuSkw5jjPLcWZdAtVthI43xaX1jhA2kWGrubwKIrCZ58o+t83YeBsk9yqyoCtXF/01vRNDM47r
# DATA 28CaLpEyXOZgWYFgnSpyMuGINgsgYK2YvdtfIMR0iDFNPh2oCwpRy7eK/OGwuLrth34lqDR+RE5R52gDpbwKqtG73uFPbLJFCWJz
# DATA ixlb84dWFIADlmw4STzeSrJFeLgpwBu6h6U7V4SCN5LJmxhWbjovLo88pjxCL6Uw0jqKs6UhOJtLr6koCrP/Gh6HD2SIVWxmUFjR
# DATA YVB0E1UPzPd2MityoQlrVgiRFjskp/ixyGGC9EwkkianKhBqujsYroSAi54+wekudp3MOWWF/2qeaS54RMLIy8FiqVSYJvEUF3mj
# DATA EQirQBLHahfg7sp0VkqGkE9FbJicTy2ktYqhU8wt9Qq/CR2qOZ+xnItp578eCDV3Mw6iOoi6E0S1sYgDqA6gbgWez5rs9f1CJ5nB
# DATA 0S3iaS7K9ECWSZkAtWKpAErpvLc0DSIIFnF8h6uLfkdXGSbsq8HLyWyh4RHlC1vOZqeGD3JHBlfOrsmNKEGRFYDQUQABdVbq9xHz
# DATA W2LwWBOtUyeO1yBV2aMAA+NPSh1IIRn9Yw6uzBWmnoDkfMTpqNzJnhszLG3WKjIbH1j0Rz4XcaV1hxkS7adWICN2DsA7YmCU++Jt
# DATA CBM9UseSN99l8diKjKP5uiXlKIuPuOxv8qct2LWoDS47CWzAotTMN8HGQhtjd7V01isIsOvauKQA++MnmxXYpWJFgR2TuEhrpKug
# DATA /alWYv8IW0ap5Okyk+1ebIEz5k5VRLqYA0GZU69Ax9iEEWIDhddfEtBVjKnxoOa9GTPB6pKJdr1pnPHsUfa6YLsSq4jyJhC5xr2V
# DATA V4ZFiQESRPS6VOmzPbW0fcmCLlnB//l3v99cwwVrlIpmStc0EuJfxFXjQbwwkvf8S66+xNy3BKqFSzWZ61P3C7K2lHl8cXh1EQs+
# DATA vz/iQ+E0N5j246MldB9V6LeihzuRihL1x5DAPlP4xkP+TSbs11GjV7TVababrb4fTsUUQGWdV51YC6Y4YLCVfb7Cague6km0gCSW
# DATA 7G4yT3ss44HRi4U+TiEtK2pdMzADokMQ+qPs0OhJTaE2KJgO8uzN779dyvhE64xzT6X4dBktI11/72IGh0kbTaBzJuaTMOZgDl9Q
# DATA x80jCEC/KR2S1yTEcLLcUDlhVP0IRwu4PqkCZwghcUILeQoyvRFUFMlVotGuxfTM0H7Jinxni+0pJyF1WF6h9BZpeEx+84TKoCvz
# DATA Q3WUYKwIskMxy5QwTDTMFCigUW62YOE4pAVcIvMT6sgzMzKoUXVKo0bGc8kYFI/WsmouLreIFZ17RPNfzcIN7PdM6/WjXev1I1bg
# DATA s5arcL4x791qOSyNjrAfXA6IUEEy5TLgbXL2ekN5nnGsIkeG0WjENWyPA2E/Y/JqmqFxeEfuUeaM0VRQX4zB9seym7VUoUWQIHsW
# DATA bZBgrkj1EK7Vuwv1xI6DLWrXHw1Eg3EC/qwQ8VJqSd0QL8XCmy2jRy0R2Qp6/3T21fnfnH1x9m9nfzz/FXTvzn8KSTz671dnvz7/
# DATA pUjj/ebs8/PPzr7E37M/nn15/qtVRT07HdbK+ymr8eHZr85/gafOfkcXWW9PpPfo7x88uuWL87+j5/50/jPI6SEH/TQ6qRrpvd+d
# DATA /5z+/go/s+LeH5y03osQrRFLs/XmZcr5MEYvncm2YCg2fN/EZoT5HnCMEMMQTD+MFGR9A78/1NtJ0mgQzxXmypYYj7i3TxMm69+q
# DATA pPeG5MvqQE5Mz47SoHZuW0dvtU1uTkpPTCdfSfxQTEkoT8o3YySy1hyjkxtRy+Yd1XN16IKqQiaMeNs0mi2dnt4ObXbtknoC63ks
# DATA 56EHUWaJm/UJQOjRTfA8D2Mf5cMSmWtyokR9tMI586yJ9C8fOkCjxdMpzuhATIga24gRX8r+tsgAlzvVs5LYu7gQTmPP+fmn9PNa
# DATA Uu9K7v0lWYC5Fdd+A559J8d+Gb9+O25dTLJcA5a03rPsOjehpFcuql4UkZBqyHSTJY+Y2S4R+V/xiRURxZLFWVljFSaL42iRzPmZ
# DATA KOMD7QnBpcU4GWa7yOR9iDqUZaxyjqh6ESHgjbtU/GmMDSYJoTLs2RJHn5sLvTPMlimEwUImGKVK5nh+RYft0wj9h0t0yi0jPDii
# DATA BIjACivVaWPIwonIfQ0QrNZ6Zk4Nz6nhOTW8G1TD28V77DRX2RXs3ipuvwpsvw7U7lTxnCqeU8VzqnhOFc+p4jlVPKeK51TxnCqe
# DATA U8VzqnhOFc+p4jlVPKeK51TxnCqeU8VzqnhOFc+p4jlVPKeK51TxnCqeU8VzqnjPjSpeqx30G52rquKNRr1o+AKp4pVXnncSxiuo
# DATA vjV6lmpco94wqm9+p1PUjRsNuj1VN5TBmDyrSaKRJ9Fs1vO2CURtTw5PBb1Cep1mMGgMVhoqaPleEATjoFM/9pvNT6ttr+dX/UbL
# DATA 6wX0p17t4ku1F6xpuVVpvlZAqbXq42b7007H6/jVJtmB37xAdc4ktiITF3TWVkDXUu6jzFvG2WjlFdAovPcbzUHQbtRXstxo1z2/
# DATA 5X9apbI2yVqqHX/aalLeP60GPX3lygXwgysI3XGv0EJ30sEsobtOs9FoNncQuhuO2kWhu3DYGzRzobtOu9Vrt4zQ3bAzqPctobuO
# DATA 3/CbnVsQukOXqm7HGx67F+vWsj7cdyIaBeKwIgmXFvNWpOIavGCWL5cVk1a4ZSVIpWtoJRBZivfbaa2LwF/KqXoce6szcFLPqCWw
# DATA tUU3YdXVTBpYXpSQU2mLdN36rQJlRbtVmbW1NWMcn179qm9Tg9vBCm4KijhpNyft5qTdnLSbk3Zz0m5O2s1JuzlpNyft5qTdnLTb
# DATA SybtZou5SbH5wNZdEVIb4pTbK/vfkm+85MiyXEryLFmEE7kfPerV98LFuMYzyT2+uP8q1QCOo9J7VBBtDo6Z5Zxv3yu84458ox8z
# DATA HkUWydvYjrfn26l8LIfJrETK7ywlw8+uHDnTCmIyBTRHOtwhaneIet0h6tIxH3ec2h2nvuxx6i3Etzd1zFp6AeNg8LXLKqs5Zv0M
# DATA iTxuQ3VhqI5nK8vAV2/vaF9R2upuN+MARk4Ar57Kxyb1PdcsKGoxTGMmoGsp2QaO/cuiE7ZY8FpUzd9MfCv+FFTMxq2hGXCoWur/
# DATA guzq501+zQWTYb+9LsNdK8PB7vllpwqVNs4HZ5OuXJBJ9VDO26u+F3QgVnLoWzns2hksZm+j3sMbqkdFhjToxZV7eINRHrsxFvDC
# DATA 5EQfSH5nBJZNjCF8DD9jR4e+lxEsmVc4pkm99P9n722b3DiufE+/1qeomQkHu02giQJQeCDV1KVoPc1IMi9JW3vX0ioKQKFRIoCC
# DATA UEA327IiZOvOnZkYx3XE3YnYiIm7O7GxG7Fv9oVGtq5p2dK82C/Q/RXmk+z5n5OZlYWnBvqZZMomCRSqsvI5T57M/P/68Pr3Dz0o
# DATA aaKSxeDliVEk3nqhc0mt43Pj1AxViB0KggKEmdPTAbYTGD0qJH0cnPkTXJOjdIJ1d55SsQTTgC1iSwQAp8FZgZGXUTs4SebJ2s0d
# DATA WwwAJht6vzQZRLojepdmL/uYIfUYgMHtu43dwSpBiHbW15wMaHhxDhY7SKyzZFdbss5ufcHt1k2hsFcuD8QL5tZC8LzR189JAjL1
# DATA J2XRbcU/aPExUpgiKxmqV64q9JwocFwENnVOAem8yakL1KQWw1PXU0KcqX/IapumwCLSr4+RVjWss2p7piDNe3r0RGiaCpxK81PZ
# DATA Foswz+oc5iRdQg8bJaYDZZ+hgtGHNFKGEgKTmpQ3UBQ6+U2+wRglsxLcHOeHLPYqUY4oi3WM3zETtZjngBRV0TOaxOMCK7NzbLQq
# DATA e85C04r3Nj6ADVIERVYAjmCsiPYDLMytjvUjQFdUrHmbUtTREX9DS1x1aHaL2FASOPcKPOUreIfYLCuqTugxJsleBBWrHc8yqhNW
# DATA Fh14DCpQ1Jdl0dUvnI/xSyRgY/dJztJ0luYiSzM3TjmPqfOYnmSgXr0wpcQgVcqK4yQZsEodN4hMnrLfl6ayUCRxR9XzgjgrCjIY
# DATA QXcOzQjr00wFY8+KJ6t3ql3xMuJmFLA32UpQ6o7SJtVyI4eJnm/E2E24gMM+NjCIQLaDgq0DBROLyzatlt1p/NxMd9Fflt+vVTo5
# DATA V9Xn5XdrGc+8+XH9MWJZ/m3IcfFv+7XlKBddGIJy+ckwos5kxK7FIo4sassQ6xt+4O3ZKxnlaokuKDfiB5EikNEUBFvl+ocFstux
# DATA 97dF9aKLrxOMlwgZe0hSrHnIqY6UewgYWwdh2hMtVW2h06V+Pz0PDs6l5N/jg4Tzr0Pj1Cife5VSPveqDSv3HvFCDZLNfa3KJCiW
# DATA Aug8YTlKkcaUu8Qv3I+AL8JmXU8dwhWh0nPIrVwb3DzDguUZZjVoybO3qE+l2L055qnsSCYwWb6VZ2pdpR5Y+TaBKcXLZGw4xcPp
# DATA BEMOREv7+YkVjxgM66GaR7MrRcEzk7B97GjsX4O8q22Qd/dRBcYiK5GtD+ayb6baVcqlmewr8FSaTdQ9KYqU5qmilApin7RG7Efv
# DATA jMMDbOXVSwOsN5stDZwlz+w+fMMse295fmWjgUL4JU9CbV3rTHqTORXCjQC6T+iF+2RzGDOdLNwn1PD6Cu3UYdXhQdJhkp/Xwzqw
# DATA 91CEgplphStm+cSsyqQ00FOusyYvWvR5ZJs9mG1c08rLMy4bGCXjjGMgb6DpPHyEq8rrMvT8BtWwjs6r0KvUeM8QVVRsC2QXAk2X
# DATA lCNGbDfGyHNdS7y9aaz4XsyNVd4bNht5y/l1RXi9KA6JDOPVjSeQmLU5Xv/30bPjXx99d/QNGFvPvKPfH3199Ozofxx9w+itb+aB
# DATA Xf87/fSvR9+DsXX897jFEyTX0b8d/Yl++vb4V8f/WEA4FCaF9R399kfv+O/wU5HueEa//5rf9OzoO3rzN8dfMB4MyC5FAPs1ff0j
# DATA BUg/OWbX8+BSyaB+6DIHNg9I+pA0hg+UmqTGBY6n7Qmr30uHQhkWTQS+uI/pXzwQF6S0W7hQuzh9Dg4AFEr4KXAYeSMqb/dsK438
# DATA JOyvxHi9gZXxTnhoYuo4XravRXUQlw3yWlAqF0fyUrUwWzJ6pKplP6Z4jg9n75faqG9+J1dJzxPmBZehiolo4cvO/EjHywG91iu6
# DATA c2d6PYoy0EHGghgDkqq7LEPl4JLzUvQ22AskMsIMVTCniOH5OcTXHe/tuKNnx9S7yfRanFMqpXNkr5Mr43J7Zr6VXRXa6+RUOLSX
# DATA MwfO3xzQtK/TWQEvxWrLZVkAF2EArDX+bzj8X87oLxVzLhcs6Nc1a1QXwQGbSz6gplgbSpnzvjplBa6BUL3iJMym852J2hrBWyBY
# DATA JCQOx+ZNOihOuSw4oTiV62AtMthj9vXCH4QNOClcb9E47BeUJUcDWtyZoviiDhcjjLUx1RBeQ+5kmCeOsDYFzI4RmAcUqLg84Jyi
# DATA Ng7XTDwsUhYziN0j62ISDyPtqOLlM4SOZWiYLQWxWejFYocYEJSjhDlKmKOEXRwlbM0hZ6050Lqm8+VOA04zCziPSYAjhTlSmCOF
# DATA OVKYI4U5UpgjhTlSmCOFOVKYI4U5UpgjhTlSmCOFOVKYI4U5UpgjhTlSmCOFOVKYI4U5UpgjhTlSmCOFOVLYtSGFVVuVDv98KlJY
# DATA vRt0W88RKWxu6XktVJidL37gVfxGL6g1Z2hTNeodG9Ei2lSlITnEZSRlUGVFSiFl+X5OqWe27Mq+XXi1XP6bd+ZCD5r+BYberGWB
# DATA V5u5wCVVWeB+pWZDwHKBN7uNVqs7G3gtaJ576DnQW1VYbAIp82sZ6C1o5AKIgjBsVOaaBT3u+X5jvxr0yw3Pr59AIFteJ+qnAJBx
# DATA Y9MAMmm3OQBZEDZrawDIclcAIAs67W4pA5DV2kHUKBkAWbvbLnciC0AWVNvN5oUDyHQDXQmf2vEDTSHL3W9GR71AEKxDG8sHoXlj
# DATA WT+uc2rOkWk92sKizIJn1l0W2KkpC6RsOx7KOwvWhH02iHJvznkUxDLAczx/Md4kPyA7ASbVAo9k2XgkJVNml1kWLPQFcy8o39Fz
# DATA Leq9/cwumYl+g+25RVy0ZrOZp6FhlXk5pSxXboWZslhh7eRvnPE9GPehw5A5DJnDkDkMmcOQOQyZw5A5DJnDkDkMmcOQOQzZS4Yh
# DATA Q12gUDr9qBDxMlFnt1Rgpzt/GpHZHaW7P/+oAIfqfrTLFmwBHe0D/LSLKnnHVGg+XQbraLy1/Vnc3ZKHtj/TQVMLhQkSDtvRzpAs
# DATA 1O2ietUdO/g7rOqsD25sSfS276Ar+PDG4+wYW0dwYp9bcxzsI9Tvl1LEsY8V70X66SlKKit50MR4vKV6K+gTS/opAcPOzd2R2r2f
# DATA /giG3R1KHwJ/lX7b/oyf3h3d4TMZFCf68S/4GsVjYWpyCTZZf8dk+B2pdZjQc6PPahjl+ZtK35nyXiHh9Mkfo/zsPcYhqfz5yzFF
# DATA nwkelB9xItkntvydz5e/jklv7Sjub21RUotI8/YtNm0BeVNZQjGhJJt6QQ2JU7/Dbtztz7IKY12WuNv3UcbZXLysBqlYIlclh9RY
# DATA sP1ZlmEoOhRnTNkYv6rIeSzphnTGN2/qm3dGUzJNPlMxvy134pQd3VfgiNDE+gOcuvv3L/5JnWkENi++6W9TF0ORmAu+6G+vCBvH
# DATA I+2wH+K4JC9/zIf+eVYXPld1hCeTuk3OV2X1wJ1c7b8j9WwXM1hd9awbCuWglG9R4+lQpISF0MfVgVsZXXhtlYGbtXn11BhnSE96
# DATA isvX7i6smp/lwEw/s6pJPITKatYeVKIQFZ0kMwdcEC0+gxL3aT5k+lRdA81jMlZs5yJNwR7EQ5ouLgoUK2n0UDSTSY4Z43QmTqkz
# DATA 4fQlXnx9iU1JMtdBd4JXVnL++tU4mfdwCB5EDoiv6oPT4R5eNUkGyZhmZiuZMtdRtOL5OcJ9EaSZeY2N80bNLBIxOSVrxsstEUmV
# DATA 5hW2u35JSwMLZtPIidHL1C0Q8JR6kol82ELvT8gqK4jrSbTsEXljectqXjLCLBJwPWE99KbjCUt9xeq9Ixr5h6KfkCipDyNiv0Lo
# DATA 4yTl0RfoiH6u4TgTyplQa5pQM/2rE+1yol3W8LvU+LoOYl6vT2MwtfKyVUbK6y3RhbKbEkaeUZSgoR30ktwIJQgBPYDtePcgYoOi
# DATA Y02dUObCCj4WPaHmGPbjLhRvILoN54NISA2jqKMxY5vyU0xEFfBByWlDWr2wQEnLwVPWgacMEik61rtXn1cBUcbsRhMJfPm8/G7s
# DATA 9hFu9n3+tPxObe4ovhB/fh7QKXbubaiS34DhuFwnPyuLHMuCvXpaHJ9nRdnIhvFrnEz3ellj+IRh7yzhoXFJ0yEZj6xFlW2YRnve
# DATA T2LWtmqzeejpE/SwGqcsNjdi+V4YmxSHvWhyHpSBM+RfsFn+/ThKn3jsbLfQAtDGVXAnk16WjBNXeMo8Q9t0OAj7TyivtHwgh4fb
# DATA pn1guhnV6EVDLgMWb8MpCK8zHWtxXRqkzodpkTXDTeEM5dX5lrVqybfXaYyXfX/M1JnGpvYp24rqXBQtFTLE6tEQLAvJS5amk8WE
# DATA VNG7onSy4/0NAzGidm8YfzqNjIIiVVKa0IGVMOlh2tELuSYiXyeq4p5Dbmbd1KZ5eUId1L2e5OQHVHdYBVFLNRsMqckkSiNXIbZQ
# DATA FWrUIOHJwm0/gRTkjCmrci9k2UWF/OtHapLJ2a405Iyodzc/DF9VC65t1oJfD/tsR6ipQmSzaGAccIak0xEmYJTAcNw6VHODtugs
# DATA yk7nHY9XapC7LEc+Vmw3yrVuFEFEEVMtsiiidBS1YybCivrl+JD1DM0kfBgdnEcO2mPfphWwtDoLs6FUwVZQucbmoqbg0rRrwF0b
# DATA OntF6jHTsHYIKg9l1AEZ2DDVsYPC65FFiPqFLGMVUBY+pEoNHch9bBVTe2yuLVTlBXJtZEE4v4bza6zp18jXNOfWcG6NU64JLXWB
# DATA XJhGuaqyOforTHGq5sa7ceWsjFXeDWYyLuXY80ZvXubA7m91clFfM5Ne3tVgj5zmip71ci5l5yOxM4S+Jd2umAZhR+yCnEOCd7XQ
# DATA z2wjmV5nS21P2VZ+Ed3Ch7yhH6+QSKmnTc+ov5t5fkWOb2IYGJNxT8YLn7nDxUH4VO4oyTm5aMRH85b7TniTDKfEKtO1o6qeNlHV
# DATA 301UyydG1W+sHVXZ9oPI8qeT4qZvz2Jnrpj4VRdFz7eiV14RO7UqaPxZci6Ap3/g7d3ifYoDMrHlRjY/xoO7r4q0QpaFOBZi18Hs
# DATA Uq7OjWhwn8hx3FsSRFaRjW/Gah/m0hIHjphENBnsWKZ2TuH/P5Ft2tYTVJqYdzFKGpCOTBkOQhreAdsZ0aNkoGEGpqhA2SxWAykV
# DATA nVBNtoSSavb+WkhLDMlJv8gwS96xRW/pgIeZCE0UXpSC14l/8YsYQwq7V4bTFIL86SHZvskgzbyodsx6UX90wsLxTKlmi8e2XzVb
# DATA Bpb8lz1b9PgDfMhK/FSByVYuaZTRxKo+YsNyib0cVrnFOpyOySYmk86mHf53hhd+A9pgnkF4/Bv8PU87/Oejr5hH+Kej749+5x3/
# DATA 5+Mvj747+vb4v9CT39MnxS1kxiGIhRI4h+wxEPErYBSPv6Abvj7+B3roW9z2/dHvKRz95O+Ovgcu8RljEClIxzx8HmYYpnplEwuu
# DATA 8CCeIEfpmYLyV3KHo5EYLJxk6M4SYbKIHlApCo0AhpUheFBPqo2eURy1aTa+Cm74UG9joAGA0WoObWhNJnSBXTbccK5ULg5tqOqI
# DATA vg2cDU3c4V/m7sf2FavDfZR01Z6Wc0cbcgRyYMM45crusIbrFdu5Yw3feDrqo5cJtTNkkHSm/RDk9WTCmj073gfo+7nvyvZ58eIX
# DATA NsbTs2b/E8VhOuCeMpVtUHChJJNQr2WFQ0HHzAENT66Cy62W2ZZ1VTjDk9PgcIZupD/DSK+5hacZ4F8OT+GlDe7nP7avNbRvOLJf
# DATA zsAu1XImDyxm4VW1nIuAE86kEisAIAEpzl/cthKrzznOJigUl6aCyoG2pjdRpyge3nwt24q1RDespCF7RWfzbU0iofGyZrFLJ0mb
# DATA Vxx5PNaoOObHcS3p0Fx7mJroR9Nx4oUDxr/xkB+R2RC3YyyN52yCnAUQPcXBYgTeieCNUjuq1VohWQ9UnO9FYYoIsW3XnsAVI0Yi
# DATA e3WEUidr66qoW9NDqV+OVuhohY5WeFG0wjWHmrWmNutaxpdp45/GxD8PC9+xCh2r0LEKHavQsQodq9CxCh2r0LEKHavQsQodq9Cx
# DATA Ch2r0LEKHavQsQodq9CxCh2r0LEKHavQsQodq9CxCh2r0LEKHavw2rAKA79aDdqnZBVGna4f1Z8jVuHMwvPGpMLA9yp+ab/YbH7q
# DATA 14uVulcP6O9eJSh/Wm16Za9W9ir1/WYzl0ttv1Vpd2cxdhRWbSHGrjpHNpSTfgLwa+YBfkHFnyH4VRtZWcuxtYzgFzWisD0PTrT4
# DATA gI0gF3y50swH36wsDd0kMxd6tRSsCD04Veh2iTR8r1qt71ebA+pai9XmfrW5dk778zDCuu8Ffr1XC4KZUNpBu9VqL0RRbo4dlHaj
# DATA sYPSBC3sYK0TNOqdE7GDYbfVreWwgx36u1O2sIOdWlAPDHaw1W5XW1ULO1gOqo3KhWMHzTY1CP/vrTVfX8HtE/vWm7OLtDk+8zYz
# DATA UKqp11sRdTdxWJD4LQQYBmolrjxH68PC4twLZtzuttGoCyQ/7yZzz/NhB3g1+WOHydbp2jkUaNMJmSJGbj6ou+GsoWJhA/ORtTcX
# DATA 6BFdLXuVFnl7ZTEln7QyfJ/8l/pjz7hXEwdnsrUwmycrzJaVSWZ7wgEHHXDQAQcdcNABBx1w0AEHHXDQAQcdcNABBx1w8CUDDtp8
# DATA N0m2eDGElMZHxRH97R81SjfLpQLNLNVPB1yE2zJl05ivN+SQDB90QyO7yb+CS9ceIODI+//+N69ZwrdOFI12PqT/hqCtUbh3d0uv
# DATA fXjjA9ZS53N0vFCDQOhHCWKHpzwUYQnLHL5BXLzWIe5lOl7YShHitnkKn/hd79hH2SR1XpRO4EeObnv//uv/F5GZS/tWpVy6KVdZ
# DATA 3BNdA4LUKDOHEHNnu0862+3OdL/oZ7o3JYVdh7PeMy621Ziwd9E0zBM73nuo9ra2y0I42JWeDn9+jkZeBAVs9jD7eTPA5iUBTksA
# DATA y/tr9Vn9d5naJRVBXtONjK7Nj+F6DL1OQj+kB3xG+wGckKhaLAXUC+PxjvconrD7SQu+SwUU4fLpSI4nq8LNHd8PMymjEUQbky6f
# DATA Rc5Ec2YUbubK+UkEUzk0cjuwiS5f6eaKTsFaLcgZQ84YmjWG5npUJ3rjRG9OMqOuhxjOA6mvTLToJAZ/8UnSMoo4D412AzXDeG+o
# DATA yF9KQ03hI8c0LLQhbtHFzaIkkYbAr8I9qvE4vCGf5TtEhwZuyL6t3bJAM2Vt8NdjqM7AP5Yp2dg8GPZdiGqHw32th/uipECfRCV9
# DATA wq1mOeyL3Y4iC80fl9/L23O5Z3nMn54HeJeVFxtyVx6t4CfpXBXiyn20Cipdsa0EuPL4IBGxpmQKwZgQciwCWRmgpWiJRNTwkL1Q
# DATA Issk5iGNa/vwIv8C8izjQV69SFSKyPZLsvEuhCAM1Y5QNOq7bCjrM6fSaNTsYLGw87wAtFl4E5skS6DJMS3lgLEBC8qcMfSAJQh9
# DATA Nv7VqUvu4dol91AOmIuVrovuXdgi6AhDZgNQcewp9e+USV/RiNVxFEsojw5D8bGkj6h9UxHIJPWe5jPCY6j2RXFv2o8mCiwwVnFJ
# DATA R8nk7EWWS9nllVnWm2xYZj9ZRStT/ZKU2U8gQIR8bCUUIRsQxdJEeh1FC5rtCSOLcpc6cVxMumSNGJ5WNzoQzSk9uE1EEh53yuIO
# DATA l/QB09+YuWIaHZd+a5oenr208ml6Dorr/bWL6/0Q4HZezKC+PuNRpT3R0jeNgXq9PfjDn0SHYu23Qihoeb1kIA0Lk4Mhh8YadUOP
# DATA CmoMWhhQOeBVsQO+Gz8VfBxDE7LCnBV+O3uh5VN2aYWWjcIbltnj5WWmx3PVK4pyIK5l5SX+COzDxzBATSgVVmBfHDEsj9xW4wR7
# DATA 47x7XL5dxndRJwQRMox7Ynni2JQ3mvLhORZPGALtcg79Xhb3618i5XVL5P1IKddh+JionxThUs4HRXqAkeYk1oYI9SUeH+9CCzgU
# DATA QUIBA6pWw/0bz6wRAMxuHsriVBspKF3RvzuHNjOfkFMV0+US5s6EMXkZ/GxWEM7R5hxts442u0o5H5vzsZ1ysXGpT+6CBKdlSi4z
# DATA PYyAqNywMY2L7QqhBhdEnst5svTeE9j7vMkay08N3jfDM2H1+wmgsywU011ZlzJq3Emos9qaHLYD7S0z4C6eF6hde1vtwYmAOwkg
# DATA A9yp7xbgbiE2zpfLGhxXWhtyJ7t54C7EB2GMCQUZKsWcVzMORPVA5j3UIcz57Oolxn5hW7t3gIVM3l9ULy338vk+P/I4eoqeqGM9
# DATA Rb+seKzKj71Ndx/az1RLK9yESxF12jTFblqy1CbPL6TOdt0d9CgU7xOyPIfR4Y4t+ax0naUTgEPoIPF8bmnhWMHi9Ia1EU2TlOmO
# DATA VWfqLChOmF7xwE1BG3e8ODS4bxGPvXL3a3VtfrHaduYx4JIKrFIucb2zWjj1UVMNv1R7ctv5mgq9aSXDTqFoFfYCWfhPpesbUhz7
# DATA MlVk1ezRdAzQuyxsJynrp1oC2WtA5F4Q4zlDyFEvErXHYXdiIeTe09eKx3979P3xr45/DYjc0e/m0XH/shD/Rl++oae+PP7i+Fe4
# DATA 7NE/39DFr/nvrwCOoyvfHn11/HcGCffs6BulkA6FrxG0U2nIdpi4a2/qs2UeeqbOeH8d7ofeG51YzmKJ6L3aV8Kz3+44joYd6kD4
# DATA 20Ey7neM9Q/P93QkvlO4EsR11j9kum4Cl7ZQRNlpkC1QqJ4HT0VPqaF1ViLkXoeABmtNePy38CQcRy6bEZhO4bI5couL5uJgcj2K
# DATA DpMLMjg111d9/SSY3P1QJMEvAijHm6/IdqR/aUwQ1xVGczQYB5Rbr+jOHSgneRaymTNE5ybzKjOd0oaNmkwNpIMiy0VXFF7go+EN
# DATA /S5b23vTkBrFJKK+7cdx+qQA64eevv/gp146ihQpA8ffKW1KFWbKNhBci5M1aHOL6+hyE2dhG7wu2LnFiXHoOWc9XJD1oLF0pzYa
# DATA XgoX4uUZDBdkL6xlLmxoLVyesSCVdFFmGEPheja0i6DYWdkA0BwWiTvRCBwqMmXMQG1yiGfzS7KlnQwGU3TXWMB7BzOINjssWFIk
# DATA pXxpR/aIP47YQSHeP2RYqjbb00hPRcbXu/GYT9Gm6dqEO4C0UuWb1TAxypB9sgjH4udQv3ZprhzzAQfeEfRe8gmNaB4nr00ZmHQn
# DATA O95DHW85oKBgYbNO4Dm7Rc4KaASZ0bRgkhnyA7o4kA7uUSbHbfEec9qH4q7hvZzRkDk6OCGP1gUQmaoSlKuOeeeYd455d4HMuzVH
# DATA r1Md7Fplll/6TOM8PKqnnWc4AJ4D4DkAngPgOQCeA+A5AJ4D4DkAngPgOQCeA+A5AJ4D4DkAngPgOQCeA+A5AJ4D4DkAngPgOQCe
# DATA A+A5AJ4D4DkAngPgXRsAXtmvdCrl0wPwKs8VAG/RCvRaFDyLF1fOcHRyGi3L9/qMQmnQyGVXNWjWg2iGrFYuUwFUV5DVrFc3T/3q
# DATA RrlVrlVO/+py7dSvrjTqrWrn9K+uVE796lq5WanWT//qaunKyrpav7KyDqpXVtY1/8rKOteum43LzPBcu97s1WfN8Fy73uzVZ83w
# DATA XLve7NVnblylKyvrXLu+3LLOtevLLetcu77csrbbdTmoXWaG2+16w1efNcPtdr3hq8+a4Xa73vDVZ25cpSsra7tdX3JZ2+36ksva
# DATA bteXXNZ2u6741Us1FZqnfvVZM9xu1xu++qwZbrfrDV995sZVurKyttv1JZe13a4vuaztdn0pZW27Hsolr1Iv94Jaab8evE1f806H
# DATA eqsWVNsLH6tW6/xYpTb/WBWOjvom5piagFhweb+WC9JvVCrl+ZgEpcArB0GvXBpUAq/UK5dmcqMVREGrvhDJ3jgVTb2S0dTFn2PR
# DATA 1BulMApqeZq636z45SBHU5/hq4Om3oqa7W5GUw/KtVq1ZWjqYbPVDUsZTb3qB+1y6cJp6uwMLrZ4k77xdMpiu8aiZ97Whjis7Wdm
# DATA gehmKW7RspveqFHnDZrYnslM9PndjjX4WeU1fBBsvW0ZNWtbxlKguxXqata6FJdyWgZm2UXXCD6W0As7ycHtJv2IPyVPleLnO/Sq
# DATA AVxgS5Zgy3PBrc7DLEBPbTXV+9dk2cr8Olqw+0Ct9eoaZpYB1F7QzNNdmDlRkF/eLi2HrdsltcIdvqiusZOb/eoOqu6g6g6q7qDq
# DATA DqruoOoOqu6g6g6q7qDqDqruoOovGVQ9sxiVdsPWtrHvKNXeQ9H+yIQ/7gixirtstpX7h4wrF1GR4iDpRLuCrqCLss0WjTq7JiIT
# DATA Rdggu+UgqAV8FbM8kU1LdzUbnafGCnGufkOj1IB0RAwuiAmE2XYbEng8ULCR7JeavCCZdBAyFya+oJpz29hJaaiOtkqFWnUbxhEO
# DATA qmzd+vmH6r/bu3/1F/h3zMF8dGuvQOVqcdq5bL15OD1UBXY/2w+Hcb8f3i4XRv0pTfvT25UCJONuB5//nKPC01gTl480nv7RdG8v
# DATA SmVcZAEy7+G9924bbHw7ivtbeMPN2ez50Y7fYJr8W/HrAq1/neV/Mh3emVAkABHAoUk+gtD8+FEsUHl/p6yDROesWCIYFUTwApp6
# DATA InTIL1R1Bpp4E8jzTchc1jVIlIQg2aKA9JwJmYYsXX1tlTnFGRx3l1iyn5mJBiTSZuRp6emskm/fwcgCx9WMRg7EPlQCoORiS95w
# DATA jGUg+MtCXqDD6dQ5nbpNdOpmxFycYp1TrFug+bOcZXFdlOy80RjtlDW08nEyUnb38pJue1NI40KYaZl2mwJbDMGbjduxChrzO1Zj
# DATA 1WJVTKOdlaTLo7Xm5OjMfb3y3QcYmqhr0REXb7iWm/qZjNtKMS0jX8EGTphQDwwgUDdYximyiv6EBeoluBRavp6M+XqqewdisdCa
# DATA UmpzQGx51pOM84SyFcU5gjY+JSWGca05hHzkL+lydKKngKiJrBd6KvMwjVTLlPo43T9WdhHL7WVKt2po1Ol/ZAwpTxtSUKwD3keU
# DATA imk+LNQTlUMx61jseD/DyDn3SLs3hW6x1h9T5sqOx5OG3EAreGABoIqntpCjCmcWBRmXUOiTnht9LGNWYkSYQcX0KnOWIF2VI/dU
# DATA Fy85onp1biwmNybJSLENuK4kY1aTg/pZOh1hhMaWY+g5U11rRx2r/5+ETwSuAKuQ7RlMvkaHqlD14BIehIeZRSUDkMQevmrvccSO
# DATA TB03BruGlinGIGJ7yOG6FU9WJZvfj7d9klCmtTAYhlznaN6gE/4uPCieZdtrVUCmQeX1AoWGyqJdFCUsbI245FhKLuxQFx4bso0S
# DATA lNMJEBk6DX/SE4xMUE6zbhjQGWatzJhqTLXTppzKBupz+skhe31nIWuiDPbiC5xlo44zUJ2BuomB6szRl8ccXWpmXnNhZXuBfx5h
# DATA 1s/ZqdJi6O9Jjwck2CrKQs0eYb0ehcK6rvLLz5ea6ElAB2srh+DmeIvM3Vepg55tqfo4Wm6TV6M0s8lLHTUL+/xtUXuZPyYmrb+d
# DATA wC0lbzwctnV0lPrS3Z/MnTJjDz7ZPEuEvK1n+QunawYCpjfSaK3s15XN2NPK05w/2hhjg22xeLOyyrQ8MPM6piPLljQMThrsYY/q
# DATA 6YLBfOUNzLw5ajn4ZvAVs3Xh9WmMmj+vty2VYo7YdSLhY6heXKCIjCMyXcIWWd0K8DHT3nH6VZqCJgD3KncfDQT4TblpaMjc3FjL
# DATA N1RE5P38rIVlwEF9H0XJqE8t9ANe90BeZPMPVjNTxEWRSc7phOcNx0mIiqtBb8ZanEVKc5RV6enoqsmfMfYxe9DlqZhpMsPATgiZ
# DATA cTKWBLMU1VWp0l4RsQdjMiLbk9URu8/rDV4Ki/9QR09dlJk0W+BeiKrEeYScPBizanZyMKQpG/0UDyCHrivrwtjcl8nefGxeQpFi
# DATA x012VvxprfjZKuf8zM7PfGYDful04eL8zIYnPsvjMFi1a4n5ugz+sl75pR/eeDqSfTu8Ck6mTJRMU+1rPYFnnAVj+j3rkgH4Nk4C
# DATA MPtrA42N0f8Bd4OIWB5grG/IGMtmmjDLFVar7PhNOe6XM4jVOrxM8/jj8ntR6my2sd9+BaN4PmW8lm5Sh2+MmFCG+dZb8esnIqat
# DATA YPJ5oC+aeFZPKpZgA840r/or6B9FVS5gTwi1V8qE1ZE2j1vYaX0l402fFN3KurHljRxZBzagjoH6jpk4YneOjRqfdPKccfluYnfP
# DATA S8li0ss0dlTXYFK/oVHJ3EGMI16z0J7p5xdQbdYKpAPuh9MhzYewIJBO8oxqk/4O4DRsdvEagUUZQs8+BpkZCGnpZXa8e7i8H5O9
# DATA Yy+SsSUUPW2r1QxP1iPUUYeuomZig0coAJvDFBvWeNbBMzYxonitQhlK4zBW9CawpMOR9NQz5Zk5UFTvmG0iyWWs5R4xSJ55LnJW
# DATA 7JJHMzimBRwmXmGbBTEx06qTRIKPUjM/D5yoA1QyygxGhrYnCu9jRqGTOdkv2qzJAmZP07gNL0+cWMjso/9+/OXRH47/EVTroz8d
# DATA /+bou6Ovjn/rgZ1NP/z+6Nnxb+fp2f909P3Rn+m+vz/67vi3dPfRH+jhf6N7f3X8m4JHn76nJ3939P3xr0HRRtBC0v4V/f3s6Blz
# DATA tL+gR/6VbgFJ+48e3QVe928o2GcU7Fd4+uhritYf+UkK4mv6+ztguY+/cHTt6z8hpE4sGURFkOUEkaW5U9xXtamZAoTX52VgXi1/
# DATA oEaIUNu0BUGCsXOKzLhRP1K8MEW7ot5vrKH2zAbLjNaVFO2HeIj6oMihs3Pzvax7uGx4tlUiF0fMVrUqtWZ6fIErZjp7dysKs+76
# DATA dfrClbEV0Vh/nqhsCpfZ1bEeydTWirlJ3UvKyl6j0M6dlH2/l0CnPgTEnMbUobZfKYPZ7aSIktybULnN7QEXny9ZLNRJ7Uf9O4hr
# DATA j7dJkX2X2l6qMJXeUG9O2aT+LbdgstZ0VezrEyPvsNduWD/jsK7x1puN5i+H5/YSR/LzHMjXGsc3GsYvZRSXmmiSnu32vdKmchGA
# DATA apNG2R66LHnceSuPD5dzQXZSUhr2WCojnPQkDV1shOzJkq2sPtP0PBQy7bh3OOkNsgKz9kKGOjcUshhD8TpE6vcTz0RXwLuaucyx
# DATA GSaetJrFcN4d7x7/yALdqZCJWdFZlrBUr4qA0kkyImurpyi4k7CFDJMDdmI9ZKkygGzKr3acij6FztI2nBGOL+340o4vfYF86bWG
# DATA lLXmK2savpdju5/GdD8Hy92BpB1I2oGkHUjagaQdSNqBpB1I2oGkHUjagaQdSNqBpB1I2oGkHUjagaQdSNqBpB1I2oGkHUjagaQd
# DATA SNqBpB1I2oGkHUj62oCkq+VKGASnBEl3K91SN3iOQNJmxXkterSdH3CxBkGvVirvVyqlt+n7L2bzMQqaC/BWDc9vVHtBtbbfAN6q
# DATA kX+s7XfqHX/2sYFfDbwyPVopFf26V67QB6/SKFarXoX+T7/Viw2vWvEAz/KLlQZfK+P2wKs0vYqPu3G55DW9aqNY9u238k7IPNuq
# DATA 0gnCWmkR22pB3QgQn/q+X54FtLVqLb/VXhRKdQ7GZ1PSKnlksIRrAbxqWfWt5EnmURjUW3MxLJdrZ49h2a9kMQwq5xzDZvMcYtio
# DATA ZTGs1843hpV6+ewxrHCTuKBSrlIjOXMMq5XyxZVy4DfOHsOgFFxcKQdN/xxiWG+ccylvAtKTQUiD9GQ8s0B6zWrgV5p5kN4sNo+v
# DATA hLMgvW6nGQUZSK8WBlG9YUB67XqrQ3N0A9JrknVcaVw4SI+3fxZXWfc7lRk+3efWQ/MsupxLyG/kZz06E9jGgsuW8h6bHreK5U60
# DATA t50LeYbQ91ZE43ocFiTus87vCru+Zcmb4Xyz6/cqZJ6srbumtqPNd/bnVqykIxhPbzzKWe7GsYAjBtoXjo1hxQ2XgKqLHNDsh7PC
# DATA U16weTyfqk350kBhWF6JOpZXFm+HmnvFDmJNNqs1yycTVTcGu4TJKg7azeXQvayEC3aZrJhFzNc2lVyrGiln9+rC4akAav3SaVRW
# DATA UJvNRx0E0EEAHQTQQQAdBNBBAB0E0EEAHQTQQQAdBNBBAF8yCCDqgpoo7rJ1Wghx6LMACd9xgWXYSnckP/h02K7Ulrjzv+zixyJq
# DATA yx0ORMQjdtXwpr5S3H5eKpQL1UKN+si4O9tDqtu2t/Xj5u47/DpTEbeGhRj8t6Hu9nbVE1avt31nuDKXAJDTI1YWP/UeGSWf7t59
# DATA qt8gPRldUXbuU9Wd0X+g19lzjBGOjm1tf5bLyTt8CFjbipyh2zOpGu7epQTx8UsYozxvR/Pjc3BIwo6c/FSYPwqaeyUFwdtmcy4/
# DATA Df3whjrvh44iq5W7NOqyhKycMqb6KAy8h3LoGEkYUQfLmDuTsAlbvEDu/YV6+7ZY/ovL5oSUTJK9vX4uJYWY2jlqkSSJA/05vn9k
# DATA ikABFZNdrpXa9k/b0HlEcrcLe7mf3qJJBFXshIasiDJm2D6UQuPX0NtKr/mN0u1KpXRnb2eP7oWx+DPccI+N+i2cWiioAGUbOi5v
# DATA 67ujp6NkCMG2sP8wHIweJ/lnS/78szd3SjVEiBIypCLa2kNg+ovcDSW9eMgrm7iTPVBb8ikZbS0KsU7FJAX4QDKTBRMBd9zCh5s+
# DATA MxuTrtfgIuXE619+2LjDdXHXmsigpAuVElbgBAAJN0rCde1zNSdhZXyNYNTV4bOs7t9RVeNz3QZ4CjzBdiMuwnv3dw/iIU2sdvhU
# DATA OdfLp5Nf/lJdPIhaT+KJ/ZP0Fve3Jz0ap703xmOu3XIk3RqnkT7OIqkHv/wl5oP37lOEwoMwptkfZx/66QHGyQWVecNWlIysRiT9
# DATA ozSUO5/zbN/OEykjiXPevJg/vi6iR6LAA+lDOcXdiryIpmm6bVK/Y6ayC7o6Ph8X92lal+v0UGTmMRnytq1YUqCqFBYEiTV+esQE
# DATA ZT3HWfuatHoJRnxq5lCt07JxWjaLtGzyB62dqI0TtVlX1GapAPlFid28gXUXHl2hNjGMbNkWLXxzdQJql6EyLqYAXX6MD94WiiO9
# DATA NYiH00l0ko61ftZ0TuaCkVxWquGzktCyN0RpQpdXSVjrY74UbT6uC8X4Q3RZnN8JC2dQ6fACWk9Wmrg4KQC5P58xZj3JygnzI5ul
# DATA vGQtecNToBLfmc8I7cHJssLcmiWdH/Rn1K1Xv8tf/11+PpvxYHmjd5XXf1c59y5+sLLRuyrrv6uSexc/WN3oXdX131Wdk1q/G2z0
# DATA rmD9dwW5d/GDtY3eVVv/XbXcu/jB+kbvqq//rvqc/vvdhnmX1lcxbXipuro9fX0BxNT1UCFIF61EZI021Pc9EbQSjs7QVE46MBkh
# DATA MXsANpkn6QNILY1zXZ6E4Be8SsELeDiqg6IVDVlI1cMOAg5agMIDQwKzIkYD1WL/qYf+lWEGluyX8bZnqlI0TGHeoBXBMAgiTLEa
# DATA N9cDW0PK/PkXE3LQVjd1Wj11cjOlF3OmtCmI9cplQXlzV7bP6yIQnpb85jlzO23x0oWwzqU4WdYQ5JOHpqUKFwUy4yuwstdAHPU5
# DATA EQtcU97cy3YOauNKvJZ6viwndih3aDINFU2oJBlD655SaA3HLHIFxygZQ3iazCqyr5h/ymsvItY6kmk8b+2CDiPm6byrqYAHVEFl
# DATA yo08oadCivv0jn3sRBQq0B7YZCw/SS9nRg50+bQY+ua5CLOPNSNntGMvUzL9aiylXLV0xpIzlhYZS7muyrmZX3o381Ij6+o11XXN
# DATA p+ocsqz0ITwAQ7qPNyNlGuujMZomZIBnGtnelObH7GoeR0oDe07em5qLUQC3lMETNcXnOjTjWM5ZDfMi6uY+Gld1M+YRiUrX6Ctj
# DATA 2Ey6XS/cT+IOr34Okzhll/hYa2pLd5CBx7OEaUW3He8RDdFel0ITEfWU10nlKDEG377EJeX9iwjk0GiBU88ybaXU6KcTMdxYRg7M
# DATA 744mwiHGO957SmfbG8TtcTLqsQNG4eOisM1ueTxPOQDdanRfiz3xmbsnZFtjqNTgdaY8iiZiRqSZ9HM/wUaWCWi+sgFvFDLU0Or2
# DATA NEBvx7uHzKSg49FIgbcRBLvk7nhY2MZVRm+Hcpdd5h7OSKAvHiJ3NPpd0s2p8g7obbwyviJ574ewa4RbvJcY1XlcZXOLSgJmsRSw
# DATA xs5TqUslnySDZDxODpS+t1R/XiXXRcNV35NMHGJfZzJtQwOGMejiu8oO8WZpE4a7gaZTUWHgU5TlVel5k+X52TOGBZ45QE6fLDqe
# DATA gkSwFsUCVYrwCQapCQ9hPTIZbMOS2iQmDWzqpWIa0u1dnFBHUzDjoFQH4BAFE4AXPYkYPo+aR9k4kEJi8jRZlnuoyn2Q6Cky0yEG
# DATA ZqwpJaN0NpFiT51ECnpd6jmvXCE+kqOSC9NZjzCizYNNbiOt1esWteMYw9xSr/IqJ3J+ocSUworMy/zK/MozvtaX19Iv0qxM4zvf
# DATA 1/ByiTSajIUlzAJuROf7Nl4wecglayrrBJ2O1QmjpZzvW3npBPu+lzfM/AtvTftn9MW/uLOfDHFJb+skyTi1+Zb/cvT98d8CSHn8
# DATA j8yd/BUTLr84/u3R/wBR8ujZ0TfzgMt/YYIl8JRfeEff4h+GWX579Oz4bz1GX35x/Pf050shXKqA6UWMtfyOAv/m6M+aXslgTLrt
# DATA W1Auvzn+B/rtjw5hef3nbY9kpjVOYCSxKYxFo2S615swI0dkptXw2o8nUNeQU8RmIjYdatuFTCmMeiHDW2XAZwsmlZkbMCgwC0M+
# DATA g7qSX/mId1xQXxj3vU/IYmQjypEsszmc7gUuG2O5sGAuDmjJ9TK15o+6mgryKH8zKqu59YGquRjezpNmScYqCymoNUzZa0JNYuRI
# DATA lmuU1rmDLO+prVV9ah6HxYOw/yQjNZFZDd4O8D8qWbB12yGOG9EoO4Y8m8LrhB2MEAYaNYwiMvKxAE/18pDnBoqChPPzozmS5Qk1
# DATA b7lZsqg5XRXR8oREOJ6lG+PPMsZrmOVph/aXwjV7acP6xYzqaw3qm4zplzCkS71ckANmQL/C9nMRhMsFSfVoHkqfmD0XqmVSSS5i
# DATA WeB1zhDZHrcxziLFnNxFUeaNz+rhcSKgQOmbWlg35/iGHLdhDrW3Dtwy5+hGlFQyjPYnu7ux1c87oDk21oBF+SAVKqD30zQzoWTk
# DATA J8sNu7y7FLMYhoCgCeMhry0Z2iWsnVheoDzDKDReyLpnoSGVb7UT0Rg5iMlsOOhFHIvQY9OEN9h1I0e7dLRLR7u8QNrlOkPMWlOa
# DATA tWziyzbvT2Pdn9m4d8hLh7x0yEuHvHTIS4e8dMhLh7x0yEuHvHTIS4e8dMhLh7x0yEuHvHTIS4e8dMhLh7x0yEuHvHTIS4e8dMhL
# DATA h7x0yEuHvLw2yMtytRoGtdMiLxtRs9V9jpCXC1aeN4VfVstetVbzKN88v1Lq+6XA8+uld6v1hldv9MuNsldpzHAt6d7WPA5z4Dcr
# DATA XpkyOvCLDfq76TVrxWpQ9P1imcIPfvFe1aewG0G/Vin6pbrXqHt+uV4M6JZqsUKvbxbLQbFSnymTIKq3OvN8wApFu/6pH5SKQckr
# DATA N3yvNKlWGl5pv954u1rJh1FrNzr18nwYjaoXVEufFsulerFBkSpXiz7lBcUoQEyLjfoJZE0TuTmOnt+Q17XjMWZLbS7+GkfCa3PR
# DATA +lJzxwIqzMW3EzSq1eopaHlcfzUtT5qCRctr1YKo4q9By6t1ohwtL6p3gmYro+UF3Rpsa0PLq7SqjXJGy2vUq74fXTgtj6t9cbVh
# DATA wN79Gd80FRXOXn5uBaBtgxw7TRI9j3NT+Trv/8MfauF3TlpDWGzsLIO/WbE8mcJnQ/bkwc0ge9V5yF4WzAaQPe2AXJpHdk6rDFUY
# DATA O1X/bI9Rme00NgbMILZkG4Eeu9UCV2k5+y7L14KdVSvMiRNywhDtHHzOweccfM7B5xx8zsHnHHzOweccfM7B5xx8zsHnXiL4HKcN
# DATA pxGK2uahNL62akBjBJHkEMsNLexPPUMfQ2/Q37271Z/jO6kUb+uO7DUK5ulHMq35uYcP2zf7+UrGNX9755MkHlIAH9J/4EPdMebl
# DATA hzf0sfMsLjuTp8jXD2/8eO5EugrgJj5rUtR9s0NBh6rBT5qt5BTC3cHqFQer3YHql+RA9aZ64Vd70Jr9kpkrbR5H1M9pYe4lSQdn
# DATA iz32E5pjtkySQCArdLav+nz283BGkf8+Z632RQfJz1u1ffG5/IX67Wsck8/8tEY/PBKBOpS2lp1UlcNozDyOKAppMoggBMNHa6Wq
# DATA 8Ql45X5jIovoBubPl2cnxwuQQSZbM2vsPGeEnik8wEm3C8e0PtAsuocIXKoav2L28PkmIuJz1UQO5IaZdXI1YjVXcZrVPO8MKmdQ
# DATA LVCjyyqUE6xxgjWntaOW2msXI2TDfbpuBmRJiXYFa2D0kkmyNw5HPUtU/Mp0084BYEnj8o+VDI01em2oWSzGAAI5R8FiNfbrwXwQ
# DATA jjhzrDF/kfLtuagWf8Dy3tI3Um2EQgp6vgsQLn4Ttjq/aOhFTykfvXR47vLBLFr8zjCd9sOJqJcfquQdIKEj6sS7HvV3/f5FyBZP
# DATA WVNporkzU9YAn2kN5/veQJSnIfHd8USEXo9zNPyd77uY/vggGqcsxYSVKubbiywMs42KYUwG/HREDTI6ZzXqetaJzljQVJwheLDC
# DATA ABGD+5wlomdYk9m0TILMOybpIa0V5A0OjfkhvY3BUWYASFtR3SwHZYrymBzY9Uc1ocNMfUoGNDlxlC6RlmoDsKh1pSxdKqgCsbiU
# DATA 9wgC39HQY/DKsE0FpeWnuop6QHlfMApZieqdtaQpFp4OtVYSz4jG01YLIvlcLswkRjVJ+owvlnFANI7GUwh5eTrTjI6Xcm9G8gKz
# DATA 2B0q3dT1UI8vzvTDMijcBMRNQOYmIHkL001B3BQkPwVZOrG4ai1NxetgpkUvHDFsOMQMwxbHTiOlu6elIGfEIhm1o9UhFfooksmM
# DATA pfM4sQUgMVb2D8BPmgouZFbiUVrslJoy9V1UCvvRAqXHddU2ObWju2/y0mYW79ZhNjti7nJrGvc7RotPRYYdjfNuY3V41ALQa/S2
# DATA rPYzsAqflIWlLCD9YwbPNldYRaDHrBju2WRxVnav0NBtJSUPAVfvNVsIYJWqz6/Kxgj1cusO07PaT72acA+bGX5Yg8cYS81G3ce2
# DATA ZaIcubO30wRVHWZ4iz8tv7Pdjwctjig+LL+POuYEm7LozjfkY3bvLUnb3RlMubY1ZTXeNjUxoqwwNHOli83A0uzVGenMcg7HHTM9
# DATA 5c0PMlFV+ZjPhxkwF++kNt2B7CyQie2Ub696TwYmGbPxNpkK5cjK3Ycxs5o6EcOEqLVWxEswSNJJ/1DBL/ETrEQjxc5rNcLriocT
# DATA GQIjkcPELsm0lyg90VCg51o8loHiQyM1Sy2Xp8Xava2kMD1YZso6VAe1LjcDaxtk4Ac0J+6z7z4et2m6mGUh5qjUMQDFZXd0apYD
# DATA Twl1C5+oLTrUk93nVQK2jXlvJcz2QdLCI9T7RVKnqSiepLJopihgXBbnkV1WK9kwv5or88s0Ocmwn0Dyk9rFXmSyCt4EviefRwbB
# DATA JRm5431AY2bBY5W8mIywQ+V/UhAx6s6FEie7VcQdpjnzNGwwxi3qnEdWmY5nw4yqr8wo1YtJNr0NP46Y8/HQqlX8aqoQBxTLlB0x
# DATA 4bivVk+1bwZOBGyDC6FVKytdPM3Gz/D+7R1m/sIIS4DYky/kXADHuM/jdghJXUZX8E1X2iaDDdrkuwDRoU+jdlekRBcFcmVqm32Z
# DATA mptQ61RGWitvUZgeYnFPE+HoEbL5RXqY81NskRQYL2tGfpUVzC+vX8PeTaiIaYzsR4fsJsjqWJ9+ySwc5d0Vhx/NbqkJsicuM9aQ
# DATA IdTDs8NKL6KqRVGxtqAOjBM5iaqjZK2ICwo0wnHcXphv+YFY9tbZA7G5Itlw9/1E74LTytNsgqndaXCKqJJUlGid3zsnMcReFAdE
# DATA xhIbRROgeW2U2P8lIDHv6A9HX3mM9QL968/H/+Xoq6M/Hz2bx4j9P0ffHH1bPPoTAGDHvwaA7N+ACzv+FV3//dF39PfX9Pf3R787
# DATA +t47/lJCR9DPAB376uhPx785+vb4S/r3t3gTWGT0ZgrjKwrhKw0m+/PRV44m9hxQoIey8oN9PG2lUp9RoEdRMmJ+IwPWeWinticG
# DATA YieB8jl7GzHQWC5pJYbLd6GPzoTV+Q3Ug8QiIc/O45VUsbdgLjG7fXjocGK2D0V1BJdNE8sXyMVixOKhtYb7hq6l+pd5lthwgkOA
# DATA po/FVxnpovF58sTCiSAKemFKwyksWLJ0k27X4cTWLbVzZ4rdD/ttrDpGsgB2mAGqwwHvtOclkD6vk3hdTCU85sKx3J9Z5QBJdzCI
# DATA ePKLsYTXEeNfREzf8DpxNFmAETux0i23TnJt6eoYYiemwHHE3Oh+HqO75oltPKi/FIsilzWgn/N4vvZiyEaj+SUN5lIj7TzItltd
# DATA fdO5CJSYnVZxDKsdHL2EnsPiQz6hSIGJpS4sLBKtSPo7YLD3R6lQlThpkzB9ovaqIALxECfHcIxPZcl6KDEAjGSo3gevS8GaOhnZ
# DATA SaqNDOttbRMAPpVgox1sAqxtxWQgLLALptBdiCeL7AFlDTD4CHYAVq/SJxSYiUcM5zjXJqpffezSxh6y6WQcS5klw3Y0HqaOI+Y4
# DATA Yo4jdsEcsbVGmjVPYKxpHF+akX863+M5mPiOJuZoYo4m5mhijibmaGKOJuZoYo4m5mhijibmaGKOJuZoYo4m5mhijibmaGKOJuZo
# DATA Yo4m5mhijibmaGKOJuZoYo4m5mhi14cm1g7K86SrdWli3W41ajxHNDF72XlTjJgfVLxKs/5psVIq+pQ/9UrRD2r9YhVYLf9T368U
# DATA A8+vlj2/VPbq5WLdw124w28AA5bPuk632ax35whjAHxVS02vTO+o1r1qs9ikC2WvUUOQgRcA4+X5CLuJ11Wa+WCDWqPT6C4Ac1VK
# DATA Fpir3AwMmMsv5etDq1qvRgsCCKpWABWL7NWYrxLVRWSwcn3T5618qVTqXoXyoRx4jSL95fuDctWnPPKQuSXO4uUJsUuR7qwGQS+o
# DATA N2ZIZ+aBOdJZ7RScMm4ZhlPGjczilFE9qtfDNThlYbeS45R1y516u2Zxypq1bj3jlHUa7WqrmnHKyo1apVa/cE7ZKJqcSCnD+KLv
# DATA WwPzZTnKKuwm22nw8hiGtO15EpgJWWPOcjPdavBDL6A/5YCdjjk0l+SohKAivJ5TTaXKONbKZro78/ZylX2B7MabsW3E87QC4aXT
# DATA VcjFb8UQnrtNu8AcssshuxyyyyG7HLLLIbscssshuxyyyyG7HLLLIbteMmSXsjgsDlcnPEx33wsnvZ1uP6GJDcy+D2/gMBal/kcw
# DATA aW6pa3w+ChflK02zYKhSq2Hr88Mb90Y0wXsKF2XUP6TcuImgb1KudKciF8bHw7qWzpU6a8WrSCBlAamlD3OF6nAWNMgQpBy7CfmQ
# DATA Ng6omDNYovfnKFvu2PGmx47dceMX9bjxafBa1+AYMrvvtL9rNWVLBKxMvBceVV7A17ouh5efqzN8FwHcyh+3PmfS1kxlOC1iy3Kk
# DATA ZofIVU5nWBDIM4qAvFJd4ezqVe6+yRN81pXTOnRcfSAUOlR6c3IQ1lSfg5CeaCUHOO0c7U37kO/TsnMDyIkmXajhd6ZjrqDheKCl
# DATA 79WZeH63jsA9sq1jMn5526yOgqaEUfZ0sUjaYi3OCfxEHm9OEcsES619Thv07Lgt4ERlK8KLO2STTcctIzz5khz1tMJwdpWzq1aI
# DATA tdmVy+m6OF2XTQ2qFbiti9F7+ZthcoDuXxQHWuGeaKxBckMNbP7ly4mdA12LVyDUDhB9LacNzxN9uvrTIfQWIiXDYtxi3taTve0Z
# DATA EtCQ14Ey0I4KwnRT+nsOh0SJpi4ZejKDmOVtSzvos6lnkS05YhxhL2f24xI5e/FDAOhjC7aMsMWVBvutE+Orn8/6VX0hg3A1Sovi
# DATA bMcY23XsKK+IMHtKmNIEd3WmY4OMOiGu6lETVf09hwtbGU9/RSxnCEpqfQmtVTldRI2cq7pFSUKluvuq7DVV8VRrjLaWb3ZJepd4
# DATA X1JA469itt6SIM5GgbKYTVb7toWPlD69QryEaPZGH/ANuJ7sBswNmrVSoqexqLjwcIceR7ugPp1SLwSt8nS6txexBxrACF6ZUB1E
# DATA MgbGAlAlVpXGKMyBDgGo6GsalzDQ2Deu2h0EVMiUn7I/nooGejBQCA73DCMWClQwTlMZyTtxl6VTJqI/xMrOntrKG5n4iBw9pIk4
# DATA GgvUiTJJIpZVhqcRkfHCEdU5DHDrsp1eEGM3N4I5c9eZu0vN3TnTxlm8zuJdbsJeE4XD+6y+B83iLgaZeMgyZov5Tpovm0kBjqNB
# DATA zIiOwjLVvTeFKTg33LCw2d407gBnmA2MFBq1184UAEIe3mZN4Dw0YU7g0NxH47phmmrfEw/1P2VOAMazcUJDRzjRYy7b4QNq4FOY
# DATA UMoOCPfGkcZXzg+ZSv+QQurQUG2SA1fV3MDJ0oAQl2HPUcSacF44QYWmCN+xqe2aDBk95e1ReEcMqAHl+pIZgUi8Jfu8v0kxODU/
# DATA d6QZXtjIKaCQp9G4HWO/Yw6CKhnOBcOifZZQofKS7XhvgbPF3Sh70xja1YPNxXcxwATESrjr3o0m3M9yMmDahJMZfxsOrpnIeny4
# DATA AeyTVWm8p+UoTX+vE/kBZm2avaP6fqhMFkRzT4OJ8AjWH6mg+2mB6RipoXZqo0vMpPcRGHrKQ5hgaqMljyxjHpJasLSjTtwOpQQV
# DATA PhNZOVfTLcxZ9JTGvP7hqlS+z0eKjfnF+BKdznu801MdEpmOC/Aks8L4QBc/Tx8VKScG/ESZr0Mo8SnxT4uRxknKK1XueI+i6AlT
# DATA QuCWZZ4H8pJvVdVCK1bm+DLsPxVuCNQW4SDWjuIw5UltuDdM0jidI3OwIXaSzvfjhDomzs+sC+JWszEpmn3aegw6F0605eZWjQHu
# DATA bXZiXwAZ+j1UX70PhppriKor+u96mnIBlOj7OWc52iyVt9BlL4AU/W484VnZmLotCEEKFFIxa7jnFIHJC4BFP+jLO9FBcmqzxsXT
# DATA rM4FgKLvUQekWzx6qY7R1+Uihbdo3DlndvKLPn+zuDj01CS1sTj/DAjO0XdHXx3/+ui74388+sY7/gKIGvr6DV1+dvzbeTLOvzDq
# DATA 5l8ZapO/++iPTMnx6KdfHX199M3xP6hQ/iu4OHTt++O/xRP0qt/SL3+mF/7RO/67HGnHguk4NM5zQBZmMJvRrhVGFjy/QHoUZBuq
# DATA cIG73G0dAMp9oCyqvYgVg5/A4Sw44YlmJTJklAdRMAT3+qsJOO9GYZff4vA3uTkmt/fLpt9YhXFx6BtJWtYtct3p8jxs9laMHOZG
# DATA nuqNe4eT3uA8cTe8yZamPT3U+A7PCIDc462YuN1hb04ssXPn3WCSm7Qwx+R6pj3W2CmipsPcv/TD8UAtTWWTzzgVV/TcHmrRT2fb
# DATA VuYSVFrUi2FaR6YLHNxz+JvV9W+58ZG1o6vC3qyOuSPeuEF7g0Fbg202G6tfDl/w5YzT5zlMrzVKrz9IX/wYLdXPJNoMyJfXFi6C
# DATA VGPSI4TkdDYhev9FtomB7YleMtAwGKtMZKZLAxoGu7DDCWUKuiFSpIqx3E6mY2FTZOOrTrgcZaeXIK84+PW4NWqKnxuDQ+Nc16O3
# DATA GbdTurEz7Ud6SyQvYcGr6KWjqB1HacHEP2MXK0drPxbXa0SdbdiNJoc5V6BKB+N0GRPNKOC2JCqfIAeocYAaB6g5f0DNyQPHWnOO
# DATA dezXy7G/T2N+n9X6djAaB6NxMBoHo3EwGgejcTAaB6NxMBoHo3EwGgejcTAaB6NxMBoHo3EwGgejcTAaB6NxMBoHo3EwGgejcTAa
# DATA B6NxMBoHo7k+MJpKNap0Tguj8bvBcwWjMcvNm5JoKuWGV6mWeoyfKVc9v1p5uxKU89nR7jZKwTz/pEoJqFTrP/PLlVn+STVoVxuL
# DATA +CdcSvlgKs2mV66W/6PfLHvlcon+1L2m/6kfNLyG59fLnh/49K6KV25WPi37taJfoTIEMada9Gt0S5G+0U1VusmnB6r/sdykR8te
# DATA hUKoND714UWuelW6p1LLpasaNZq10jwgRiJUJBO+6PuNgV+lfMGLaiXgeWbS2m52mmF7UVoVeoZKMSbzQ7FrqqUgY9dUmyWrAlfl
# DATA y+GC2txpR7V29xTsGK7Ihh3DbcJix1TL9TConMiOaXU73VqOHUPxabRbFjumUmtyQMKOoU6iGUYWOyYIWpXqhbNj+tQKToTHwGn0
# DATA eXarobxYHBeVunnHHjv3yvRv44e2uV1n8yEL8mQkjc2b4c12srd4USyM62pnwfopWVgeliq9mvzJheYpi8YAZXgUNb1/jlwjRTyT
# DATA YgoTlpEXyB/jGpVkN2Bc2f4c31rjUUHUKcN8+qP+1RYmW688IC6l1axRlvmsy8+xF2bE0oAc1MZBbRzUxkFtHNTGQW0c1MZBbRzU
# DATA xkFtHNTGQW1eMqiNNgi1tM+N7ddWjWYMv9G9Pp+6UI8V0Acu7Fo9lTKrUu3ejXXvtcsm8fYdtPMPb9zP1LxwWMWScxlSDitNF0xf
# DATA 88wac/LBnRt254atky/u9LA7PXzS6eGlWpMXcqr4ddRcKM1lgZuTxVeqP3EOeunQmsObD6LoCZ9wlDZ7Sq25bGw5P7W5KOorVe6W
# DATA rJJQhmj1QeXovgDZOX3eWIHbRlSqnTG05zyaI0X9wwvQnHtniEPNE+lhU6WUDXu5mwlUX4D43GN2fak0kgmienOqEzR2FKF+3bkA
# DATA 3bmHcpQYPkAy5VSSDVzgQsqVtefex1nr0AjQoeXJCAeThcxL7IWajqNzVp9THhgjHZ9pMuaUAbLDrToh5tQsZRi6gEmuB7Ek6jNR
# DATA eJGAh4TqzGF97o12MnXNzvhQZ3SGagj7B+AWDiKWkMctWKgiQ6Pf3/HejbumORSAe+jPt0WlojpEVMZej34cR1iw6h/Kk9y9HISp
# DATA REcThZRaLddBUXlHY4M3V7SraVKBJfZ9FQC1Doqm1JcefINjdSIeOpn0aJeGlGWSATpX9HF/6iaHOPnO2wxoPGEpABqpZyV+Zkaq
# DATA hxGOA6pT3DJplTtk3DlZNv45P3nskJPOfs/sd2exv3AW+6ZIySvUAeLFfLMQvZoj+WbM8ucKjgLR86HHe3lXQCQvWT7o2stpXAQf
# DATA MhM5Om84pC0HdVoypLVJQU+bHuJYlakOMvFj4RQlPFWeKUjsapBSVLsbQWx8fSwPgwaALXQa2njP608H8TCZ0hTR2ERDquQJRGxG
# DATA Ub8PaXeMoT2luE7213DH+0lL5PbJMMGma2gp9cgkVZgD5tnot9vReAsGGt/FidGxeB92EQVBsaPKS7XGMrvY5OPzIxFvQzhMoaUe
# DATA piyhLi1EazwPIGE9XvV+dkN7uXe/JS0oJfMy5aXoHe+9JJ1o+0/EhZj9o2N9Bxkk7QvsJSjfUH8N2wDC9tSNUFVn2ZDZmLzoIjFW
# DATA z+BsNWer2SODc7a+vM7W5czJq5RwfI8XK3V9VgJsfPTaglJCWo/hCPvQbpP2kzlvCuxGYMAkO9G043DHe5CJAeIUjqi0GbQPlyE7
# DATA DUJLP5B9muw76MZtL6Xpftt4Vlq8lSzTDBTNxTU1IDnF4vjIGr+s9SEmw3A81jwhPlyC98Drs8BIVGcc52mXap0blZQ/KT+Z8mTp
# DATA HzMgornCOQ7sSMThyNPK/ZT0+1YKFhIgzeI5VxP5/KpsCVAvt+4wHaX91KsJd5iZ+w6rzxgx+329NBrDH5ooa272drIbuFUlB8vv
# DATA 2WOzh5FZ/Gn5nS2201gjeyxWir7zlqQqywcZj7W3UFagbT8fhoYVrsKVNqPl+QzHHeOE5wV/ccerHLRyYAYkxTuDTeuXpXSuQuMp
# DATA 58Q9k4DZGEtejthguw8Rx3gMIVPU+8xshb1WVJqcBZEYLWJmpjVIaRgbJJ2I/fgT2LMw/LQFJygl25kIB6SR6oxYaEgb2RPvFzTg
# DATA 7tj+1TV9qZ7ZJseWRj4pJmu0hBkAr1ju5kZEz1hO11lbdqPiySrfhiX0aHkJ6WoshfRoxD7YfAlRM+aORDzuwL5AK7NH9o+4QUNP
# DATA 6rqy+i12oFkDwfOyCiJSqwnURzHlQOliB6OyUs5eNnYKrn/BPFi3YB6E4z6Lyob9gS6YR0mXYaxDGtVYM/UAkzwaQffyc7Md795+
# DATA EmNmTHlv3PoF2/XNpTKi/gWTs46aJWJ6eObysCN+aeWR9b0blsdfLy8P3YtLefw1GSxzHdm03Z72WU0Wi4DqJKFqHHqyqlh61Evx
# DATA SgLOY9OQseO9Ta3rsEBFSGZIEvdF5XjAvVgyGIj8MxkXA2GJ0U8xctCsF5+9oLIUXf9ierhuMT2ctlqz/dnrLGKterNo+ElymPVg
# DATA Woxrx/sgpuluZ0od/Z4sRRn5ZL0qlFl4YGpTXrXDqdDxzlwWdrSvfyf25rqd2OvxuMM7BoZwAFHjGFqNpyeK173pIO4UsVDIEuOq
# DATA PHjUSdmwh7TQBJb5B6HmUmfr/DZvDyVsejsKiYwntW0CWshwD525nOYTdKrSytt/so3Rtv/MFcn7u+8nesOh1uAWk18sbl76Z6hl
# DATA SDMWZIcuZbVwejFMtOfa45Wx0NJeEuVQaP/H0b8ef3n09fFvwCoDxow+/+rom6PfH31Hf3/NeLQ/egw7e3b0p+PfzIPR/pkxal8d
# DATA /Yme/Z1Hf3GAR88KFOLRH+gbo8/of98ffWNeYpPU6KY/H32DT4qj9ntQ0fB+ee/3R/92/I+OivYcQLnNNgfe8ppMDjR21ZC5IV4s
# DATA 5NUCz4x4m1UEE0+zAAANhTuBZWSoAxA4AzrQEegGiuhK9Xg84T1jeK4rS1jGKQBPx0pyGpTl0RTEznf4NNvXx13EZdPTZgvk4hBq
# DATA NFqE/WQvQ3zxDkN++SyH+1Y3zrrpN+OJhe84P4YaTGl1bgM1NJERnLPB4dNOLq1z56e9Jxhwr0XGBXZ00by/R+OOmV4WtJGVJjgM
# DATA hYyEIYtkortTe1oxv1Gk8adQSYmyzol1vgpkU8ly5DhizyITZvUxgQEVkeA1MFhN5thqq+vlciNmppVdFWBtdfQdYM2N/+c8/msI
# DATA 2ymG/Zdiee9yhvxzH/HXGvA3GO8vfriXiphPuhnlr1fzuQhuWz7hPEhyhhjomEl16xAhFeQM43gqr5K4TgTolA5CLHyZpTdP+qVW
# DATA lMKlFY2xNMmJpoE6O7agoteJu4btRsk+9BTJZE1m21iZa7ytBkdWyKBgv0TUfoKxSaHJuI4J94pPDfNOIKHNxSnvoUonQuPipdko
# DATA nYipgHzJLIc7imIGetZkSiEMwuG0i89j20hQnlf4CdimGR8Wk6FDtjlkm0O2XSCybY3RZa2Jzjom8SXa9acx689q1TtwmwO3OXCb
# DATA A7c5cJsDtzlwmwO3OXCbA7c5cJsDtzlwmwO3OXCbA7c5cJsDtzlwmwO3OXCbA7c5cJsDtzlwmwO3OXCbA7ddG3CbH1TaldJpwW1B
# DATA txZ1nyNwW37NeVN6G9mqXqXa+LQWFCs1r1Ep+pVyn/4pl71G4Pkl+qXi+WX6VCuWK/1a0wtqXrPkleufVqp01asEXrX8tu83Py02
# DATA ipW6V/aLwUyWRs1uudOagZ759WqtUl0EPWvOl1y55FVLQS+ol/crtbfpa/4FJqw8ha1MKSjXAq/uF/3GoFite9WGVy8V/Tp9qXrV
# DATA mldr0Je1I+ZX5mIW+IDE1T8tVqhQi8iL2nsUAGLbr9CFHC2Od3LmXxZ167UlmDtVgdvxmE/YPZVKX87Qb36dQXKsalDLtwATLAUA
# DATA w8aTp0vIWk8ebjTy1b7b5e+6/2U5VBZ/rTSo3lAYG2LjuBlpbJy0SAsbFwWNahDksXF0U7Vcy2HjZkBygo1rdpoZNq7argVBPcPG
# DATA ddrtVjfDxjU7lWYpunBsHNrfydi4ijYKxCTQzyzhxyGZM/7F4Idelf5U6E8t+KEdxAwv7p0BTSUmBWwFRny991mxg77aMbenSUGp
# DATA dGfWmSfunkJj/6DAq2RLVsRUNACvGn227lLBTtXKC68yzgfj6f0UOYPEzJewq1q7+LSXM8+0U5lUpj9+oE1+9hXFE7Kw2jmQnfZh
# DATA U79cnsPPlZbz5UzuF+wcWGGKnJBAthIcR85x5BxHznHkHEfOceQcR85x5BxHznHkHEfOceReMo6csjjyHUA8pPB3Ye99eEPaHCX8
# DATA pnyHIgxnA5uYH954HI6hQsuPeHIzmtdNvkDV4k1sptvyt29SbrQHOx/Sf8N71inxN36aP4bHD78XTno7PEPf4nB+5O8ECCE73rfg
# DATA 0HimfAspLtPta9RcdmzFHaJ2h6jXOURtH21yZ6ndWeoVeslXe8ZajgYX9FnfBSetH5pzgVJHCnllNXOoVw6sKkEWPksMO/pA6TDL
# DATA Sd6IVfazw5Oj8BCTaTk8Ca2VoXVycm0N5DdF9bgljKgOCFR4dWg6dHQETvd4Hd3jdphOQyWbhk/L70SXSlmLWz+Qj8vvpQ62kySc
# DATA 0T+Rj8+DAnKWFxuKIN5fLoKoc1VEEMkoGx92oEMUDvfDNFNAxMlJal5QEG8n7DaZjkY494yNBjiM5o1FFjIFnkMOs7MXjJpatONR
# DATA q45xdHhGR4fHw874sOBFYXrIDeXsuoczabg0iUqr/p2fYqipyUqnGrbDeAozMiub9jTtUc2NWCQXZ9DlCHUoctVs5mRGBKxK2CWC
# DATA YUBB9cC9QxeRKVMrPQc+Hj5F/YC/tKWZJ2dSp84S8BwUzAdrF8xDqupFuFUOoQFuKYfyweYClcgo4tbDzUY3EAbJoOCoP0LD0bqh
# DATA OEcIxSoohkcjtg2R4ZaahggOYG1Lxre430umLD16dn3XXFIurZRO3bm9u27n9l6MnTPQ8JiOLWVkmqDQnA+7AifJSDedbjweQJx0
# DATA OvJUwSRjlmDjX0W95IASNU5a0t2NI3xl3bDpsEdGFdQNbBmPsxRJLuaXViLWILlhkTxeXiRmuJUyeTwO477opYRk1phCoe8TGCew
# DATA 3xLJ4Q5Ne2DkoWoaGuY4VM1BaVYDJqyVZjIliUzsTURY+oei9nbmgslH//q3lUfrtpUPZE5KE9R4RFXYFAxqNyxnmrrLFiEY1jyM
# DATA 83QUqh6jlMd7TPPBo8XGXIXMSkUzXImET1jUGqULz+mZi2Imxi+v1vGLICeiH3feLefdWse7ZVcx591y3q21vVhLnWAX491i4S0D
# DATA wAu9vSQRUTzt27q2+rWrfF840uDZHrA5p5bQTbFhRO1D1tdy3ia1PMNopiH23/NEVS2UbrUH28rtpRumTEpRihKqed50ZdkV4/op
# DATA 8+7aMXpu9GKDmA2kMm+rHoS85VVv5I1GvPV6x1/uIOMVJNTyRJXryKiW5f1k6kYTM/3gnGvKV4Re2D2d257vtQfL/Vj+TsAOBAos
# DATA jsZ0906Qu3/Ol6UsLOMolE03FMQbWr5wppe1zCSUH0WBDxfpVMnuK9t0yS5JE4/FPBvReDiRDem3JIgzGkBipGAwstqbrWb5eCzu
# DATA VyHGoh+YU4nus17jUHtpCzJjYBuOvSLhXhjLritsiReMFM0edjwDucvq6Y7HhVbgwc8CsrB4ZRYk9CpTbR3jdbCmRvFQMFYIkyxi
# DATA I0GIBUVWUMOhMUg6tg6leYowXwgFSnsVMZ3ugV/LOwWyNUw1bR1qCUrWq8xkJ6dsoR56ZruA3hM3YhtG42WR1S+84ZkNNc70dKbn
# DATA OqanszVfXFtzqXV4DdWq+USHOV0wb4b1LTP0LZidHCtQyMeRLBOm2grNHmLZJe58r5+69fWXfOW/5ZzO3VepB51tWPpYIMI1R7ga
# DATA csLPOrMoF8I+f5sV4Z49rifNtJ1gsiDvOhy2xfw2+ld3fzJ32o938FEhzombW0/xF07LGsLi2bEVbY/NwMEPwkOevkDP2Rhm93nJ
# DATA TiZHQ7MoCH/iHoU0OpTlRZk7gUY4Cvd57rLjPeTlrIm2oNQ9yj5DrYTLWJxxbPDMrnWFWA8nK03TOtaqBLOV6Y2noz5CTeOn2Lou
# DATA y5BSvS8d7nHpxlOGKaMKtR/196bUXdiwsn85/vL414wlA0HsGX/+E9BljA37HYhi+OX4y3lK2f9qfvzV0bdHz4Ai+ze+8LvjL4/+
# DATA hEsF7+gPR18xiuzX+I4b+HXHf09/ACL7ml4HkNkz+vkrRpl9SwF8h9+Ov6BgvgWs7PgLj8L4ii78PS4CjebYZc+FdYi08dQL/hCW
# DATA K9e19zaIpOH4CVb5wmFUgNuDZqVjnjuOQpn+YJChGSqOSvMaEvQyvOmQA2Nt8mncZzYqteiQd3PSxDKcCCQ1wlZ96sxWUssEJh3J
# DATA QOmgZbataHUYl40umymViyOXdWI5h5maO3+srnBFnaOXYdwzd1Klk5o4Pmd4Gc/z45Q3IKA58M4wHVVHMFuv1M6dYqY7m27Mz4V9
# DATA cSql7V7Umco2kb6w4yH5wSBn7sU8Vnv1/KA4iIewtcM+VW7sI7mjPb2MzhArbBxRwAJSiIfogsUMVJaRtMm+wTevWzWXmzj5pnZV
# DATA +LKVkXf0MmcBnJsFoLllmw/8L4WD6DIH/fMe89ca8jcc8S98wJf6mEu8TS+7Fs3nIrhluRR7kczRU/FIMYXbS7r5fXucDZMexXKP
# DATA 103Q6GLs0zSWESOOBuGIEy6vRR8l5waodoK6hKUWjUyS/Zo84kq994w4W7omtoxzTlUKj7JjitfJgA8giLjLDrRhQEWQIpZeBwd+
# DATA 8PInw+RATkd01OZSYKNGERd1L5mOwf5iBlXcivvIKlh3DFqh8YhxUzAWRAOB8VzmDIECOQ2TxfApxzFzHDPHMbtAjtmaI81aU541
# DATA 7OPLM/FPY+Gf0cB3IDMHMnMgMwcycyAzBzJzIDMHMnMgMwcycyAzBzJzIDMHMnMgMwcycyAzBzJzIDMHMnMgMwcycyAzBzJzIDMH
# DATA MnMgMwcyuzYgs3KjGtTLpwWZdbtht/QcgcxyK86bcsxqlCelaq9Wa+xXmtW3a7MIsnJUa3fnc7LkU1ZWe0Gjzp8rgIypz1XKWP7c
# DATA aHg+5XClWhr4jVKR/lWfff15BupFOd/plhdBvcqNuSiUA4pCqfypXy95vg8Em1f2SxMfbuPGSfiwehDW2wvfFNTmcGh+PQCXzKuU
# DATA i82q59eqgKD5AWWcX2HyW7V5wuvalVprMa3MgqgVMR0IIdAvNdprLgCZUVwykBlFyoDMBMeWtYBqpVsvr52/tQWvKpfq2asqvn+B
# DATA r6oIkU1eVa7VL/BVQdlOVaN0ga+qMYpOp6pyzhm4EVSOuzQNlZPe0YLKVcu1SqOTh8rNIuQWQuUiP6p3ggwqF3RqUaNioHLtWjtq
# DATA W1C5Cr23UbtwqJzsLizKMoMe5io8g/D06pSxXRpi/tnPzELh3oqoM4/Dwjz9rbqI/gb/Z33/oFAT/6cKeRCuB3nbqa9ya+rpWRbo
# DATA 7AKJbd7r8pnzbKqSyYXD4hZLXF9/1WpQB9bJO702s8M8dtdiqWo5GM7KqhX23Fyc89OiC7QOHWPOMeYcY84x5hxjzjHmHGPOMeYc
# DATA Y84x5hxjzjHmXjLGHOpCPKEZ/jiEFjtVsDsGO7d79zMzJxmlu1xPpJfi88u4+pHV8qXh7941zT7ubv0FP6oa7vZnikunlYsghipn
# DATA vhhxNOKuWozLO5/LqztTWXvetQP6keDucClD4DGXTpZ07HuL/vaP/OCmHyA6OrS7EkBrSvNFFKqJGcvNsgLtMIo6KXh3+hlA8kSG
# DATA IDXaS93oQDqQkZzKE7EvusQnGHPJQUbjFOOuNuvHeLFklSw+bfGEbntHFh+2tsLCfiGmQghvKkN7f/tHWzE1jdJrtdJtf7tQwqYv
# DATA bvVYf9od7N7dGtzd9avV0msf3nifqiQfseRQkUHK8OF86vYTmrMObtVK2z8sV7dpBtZhPautcuHDGyXczY/pZwY/pBvnb7qT1RzJ
# DATA ctSArZRjraoOnEe7HL8tpJ5Rg//+xT8hY9M7uHJzd1FhbsWv5gvxNT+4XdK5yaHe+Xx755MkHtKzDC6USKuPNxe8shsP47SnRFH9
# DATA QBcmTsuKw0UAiD8dQmVCcAB4nqGHWzMVpqhrxbZdLajxcD0y2bJNkbzDBU4lUdSzCnr+tVUmI7c8NJ4snM8wDpIxpA4da+UMLW6h
# DATA Q9ZsRV3pzLyLAtfnoXcmT9HPWHGUsB/pMPVDNOAiLINp1AfRnFKEU4pYrRRhHVN0ehFOL2JjvYilOqUXoiPxYDrJGgDv2tKanjKy
# DATA G1GJ6yhjdBk69mKsiIz7WKyYGeV6XMp06/X9pvMyF4zQe6l5Wy2YK+H6JXr0asBlRfoJTpYzD8kIe2+pkfckJX0TjIlSdiVT0q+W
# DATA FknpV2wp/Xq5ZGvp+8FyKX3LoEH0OeI0MaFZFVervJx+7mYr3+wg5tTyOWZ3KyVtfyzX1a9yPKvByXfWOMzagjDntPf1AUZKNx9E
# DATA vKuMYmEGoeXQrfKLypmMCYVJA6cpX27a8TGbCblyei8bz3golAnIXevyTIGcz2sfYtzkFm+/Nbt6MS+Vg48eDbRj6iZyb87/lOE9
# DATA s3JZSkeQnkxhAp5fJMK78O+J1I0yVrQlbytnGI2ZDk3oLLs/18mzGQThj9wtSoCXqjBrz0ByhvU0GG7AYg6aQbBMgyYvOmNTweb5
# DATA X4s5YZKBufkDRkK9QsG+LT0E2RCwE/kGz7+4Rd7CcPMSNy85YV6Ssz/d1MRNTU6ecVypxB3GeFRwHQlkTj9TuXvTTEQEeMCaT6at
# DATA UemFKYtcQXCKNceMCFVBlNMGoTgujRCaFmuYnVzMoBewzcbGfguP1jbAhK/5gQjPRUKYhasU7ZsSQxU6NVMaZnRR9qSfThHNPf5t
# DATA mh7SmDtkphclUDqLgoIQyfRID7QMpOfuIn2iAx31kkmyNw5HPFSPIhjSSt43HrP0mCQxP+xNQsYqv5eMRVlXjXWzcFNBJFuWn6RW
# DATA zBELh8YdGfq2A4VBxjZB1bGJ7x6rUwdAkUMf7p7w0wQr0QttvCg85CAMsNQafHurYh932KpbGflZ41FSYJACAhFODUEYKv4TA3pu
# DATA syCcwl9oTeJMWU9YtnntPVUsLXTZwieweu1Q6u+KNN3DDvthAnLrbLLETMhzY+dUFU1FJrPwAdz76s3IVzLbeiD4KmSDZAH/AGAv
# DATA Io+15DbLtsGoKaASDSUpYN7Be5tMU5UfKuCY8uHefhJ3WJKaVdoAUJAspQEqYWLsAFJrIz7pxrtTFk/pOdZ/IzQR5QCXSZmOMxbU
# DATA c8LVSVdmYdChGwySjjRuFB5fNmXl6cNzSbcLn7ouO61hLWVY8EbTFlko1nOsP8eNMOzAAvLGXIelstLYxfBifqUHEjsNOmRpp9Qm
# DATA VyXxEdDgCu41wSBiJRGEMnkh9QwxtL2ou6O0juj57rTfP1S8FRVTduOkXFEl3YMcqZCVBaVPOOglSh2ROkjsBKUiHvfQDqXA0MfP
# DATA ImrFMH3x7GlHC3O29Npq0M50fqFN501ZYVesDm3v+V8NC3uMkUDDLtmokvq+mhZ2fdSknwtJ1ZMIEtm+f83yOk+oWF4h+7yZYrOK
# DATA 4wuRYsr9xmreKFTehUZGkNSIVMyapG+7Q6OR7sTuvs/aJcIVo6kK6xPLpIneR7/jnjfjzHJG7wHJ7CHscqGRUb3J7pWZCWxa2Z2e
# DATA wMKLIUV2qG66lfSXNU+xl2Hnovry1CJc5GBciQmBK9aQnOf0x2GBsQzxaIwanUammYmCc2imq7LNhgz7Ae4iOzfnbSWbG6LFthY6
# DATA W9o8hZScmrIouTZw59bZ5my9F83Ky7BmB1FLiV/bVLP/dvTN0b8Wj//26HumjD07+u7od0wXo0/H//n4i6OvbMLY8Ze4Mg84+z9x
# DATA +ehrevgbRpR949GXr+jiM7r8HchkR197fM8fmHH2D3Lf8W8VyOwrkNToBV/Sv79VIDOOz1eI0/HfgYHGvLPfHX1PP9D9f3Rss+fF
# DATA lpVGjoanxdd5ycqQN7EORHM4URfnyVtCwU3Q6hFHauU/hcoiM+TFe5Tss5cnHGdeJYuEiOaxEmX29mw0HM7MtmmzjuKyaWYLCubi
# DATA iGbiU0nnXq6uz94uOwjM3Q+jlEagtgzYXEjnjDYT95Lo+cO1Igt/TC1wYLO1Cu/cuWb3PEvvPJsZmBrAi8YQ0pn2mcLROsTfOE2h
# DATA 3HOgnkgExc65/+CndL9omhc0p0LvdzEQE7Z/9gEv9uhif45ntmbNXG7jzDe7q6KbrZkUxzlz1sBprQGNNTudEfBSOLUu0QC4iPF/
# DATA reF/s9H/Egd/qZ9zOWGhzq6kBV0E2WwukUw3o6xK56MFxpksK3tUPVFTbwvoqeC9/fjxg0cFdbBUrQxzyfCe0THZD7yyw8nACA2n
# DATA REZTGquy1J4Hnad6zF0Xb2aqgkd5DWWwvAGAlMVtYM4yIyAPOBuNow58I3mjwDYGCtxM0Vl4MDCGbWUesFUADpWYh4Kc4vin9JqM
# DATA bsZOlfQw5aOU6p6W45s5vpnjm10o32y9sWatic9GBvLlWvynMfjPzd532DOHPXPYM4c9c9gzhz1z2DOHPXPYM4c9c9gzhz1z2DOH
# DATA PXPYM4c9c9gzhz1z2DOHPXPYM4c9c9gzhz1z2DOHPXPYM4c9uz7Ys2a1WaudFntW6da7recIeza3/rwW+owzV2UeU8KEtlUt5w6L
# DATA +bVyPtcrwnKSbG/kMq7TiIKoO4NvqjSCQFBds/imqmSxFQ95t8RD2FdZPCqzh9bKWTSqs9i6RbywmsUL85sNw6DKEdL+qtpp+PXK
# DATA fM1pVKnqNHpS56zkhbVWsx0u5KetSl5ZSGkXlLyyRfNaO3n00LklryKMrwtKXkU9vVHy6KEzJa9SLl+LRlKpNC6ukVRq/hkaSaVR
# DATA OnMjsZN37o0kl7yNGwmSd9ZGYifv3BtJLnkbNxIk76yNJPAb16KRBJXqxTUSisUZGklQr525kdjJO/dGkkvexo0EyTtrI7GTd+6N
# DATA JJe8jRsJkne6RmIDW0sNrxoE+9Var9Ks7hertUHRb9a8am2/chJAdXkjOA0Nky1dQ8Nko9miYVZatXIjOA0NsxSFXd+iYVZqUaNq
# DATA aJitdrvTaVs0TD+Qny+Whqk288rsznL2qGU3w8fkCTuZ6LZTrclr7Au2TeRCxfx1/p7ZrQrzS2YNXjLbaWCrjCya5UJVC+YrQ67x
# DATA 6ln+MT0LXLzZMLubZpN743CQW6M7KbnqmQXL8/M36JX6uTyfvzvzIi7bISkv8qWIxBUwFwiWGuZRn6ra5ZcLms0mPDCbwTvZY7Qg
# DATA Vew2nPM9z28XWsr9dLROR+t0tE5H63S0TkfrdLROR+t0tE5H63S0TkfrdLTOc6B1zqM59+KWAihidQ6mp4JjagYVXbnll6qNoF67
# DATA k5uzqMf48DAe04hDMsynI1y56ePJcvWOYmO+oY6xQz9gOOn1Dw3nihGJFBOqV29if/9WmbGIb8WvC1LxXZwzl1PKo/409SDY7KkX
# DATA 8bMqSsuev+eVgx+at2VCOzIvpTzYjxjVuUVx+BHW+LcXhWSzDK1zpk4QxgnC5ARh5g8dO3UYpw5zenWYpUrKF6kaoztryEFIe0Fx
# DATA sZIDNtrwzhtLQub66JhdBtBQhkoGfchAxiocfPUEkKB+MtfNpzlkG9wIC0GCvsUR5JtK+k6DE1xOEzTDOViC6jPCZsGSEQZFnQRv
# DATA 62/i108CIlrBmaTY10xqgpPTUt4gGWJtoAeAV1RMgq33To6vfs5E1lywYrpepq8ZU20HcTuFUCIkRzK7hbquURydVF2yQDLwZHbJ
# DATA RL1+UsxrK2K9FPJnugA9ZeLxUBXycw/9W0T6MxZiZHo/9ExUx4Tlwc2jY+R1YBtwkYYDngPw8gwLwqi5ZpsmVawWzVAT7I2k6U3B
# DATA O+hR5SPjcLwXWaGp3O12qa9tTcfwbeA5mlyNIyg0xRMt8KP81TLzSFmWm5WYqEodioHMOph2Pdvx7icDdotR11dQYj3DjtF/ykSX
# DATA 1GSuI0+EY6WLlNkyGWR2QPGajtm3qsSH1qAGvmhKMY554iYCSyYCzuZ/KWz+TUkn10Up0t4psRp58lbMI6aoJfJ6NETihqzaQ21r
# DATA EK1kn1ydvOTzpa52krr0zB6PiwCfzAtonjf8ZJEO6UIASq7s9JYYqciLAH9vwp7XJsLCO1jVc+Udr4tpbQyNDeW+FfmPcZUxCw4C
# DATA JCIan+FEylyZm+vgMB9l026NV3z78XvvFrz7jx4V1Dgs7YWHBaXlDoilzItEaHEEldBQK6myUiOVgpH9jNNs3qDBdtzA4wmG7RVE
# DATA xUfSGciGt9WwyHtWJFQl1im6ByXQoZJH5dhxgihhnQg0v2jYhiLoMKL4KT3WAtVeqq49vcwm8qx5VdaVaM58B3JC1LXgrFjTOtoK
# DATA psgGtzpgGIk/Q2CkMPtF+54N6PGhksRUsdzxHmhODWLOq2O6Iwu9bhj3p+NVNMuHEgwWrpbxLF8iC9zur50N7mzwhTa4qiTOE+88
# DATA 8Tnrbqnxfn3027lOY6TOcM6hJ55C44EXX02cYuNewoNkXnxcu9Bn6WfTEXCCO97PsEf80CBa6I7OtA0RmQHGYiNtbPztTDRme2dt
# DATA IfdMt0CaJ77efVUbfo9wzJsbNvQrUgXAlhmH6gtevWWsxIn03pMxPoowN17VFmc92RvjhMZgati9hTf8VMb0LqjNS275ACYbUila
# DATA 3Cw2jVtv4Z239PtlMJqNhjJUlQFnLB5+U+fuj9XmRK7BBQ/DSpf6/oTKjLGfVNUmHb5TjREFTwbjgpbaBucOmOK0J+F2VLSWxOO9
# DATA cEh1qmPbgiYy9zIJ/JnfJQq26WbsLyrRcQTxbl480JbXyRH5WTyeTKGozlLiVhxUAbOZx7WVJeW5TxknfROZn4xYUcXcQJU8mrBK
# DATA +ogHT8qgfl9X9dSKzy1VULdUpVvCpV+N/X6k7bws78XkCzsDGvT1LCdj+2glcUVqT3vJtN/hdinm7BCWHzaeY2ol6upSwDse25dk
# DATA AfeTwwEHQfY5eNYhxOEtGXqw6D9JWjxwKon56ZBZiCqkVUDwYXKg9Mq16RxOejr6H4xZzp7qvcfiJuLs5vUW7TdmpzNZ4xRMqL3N
# DATA 6KWos+N78AMzUjMbF0goQBb17TwxAql+CAc7DefRUN/bUazHbG1wVWLeE1e0Sk8o4vnwqxv3vvKsI2J6PSPjKvSi/kj1Z7LgafVF
# DATA LINPA2WSgyqMovAJSlh6TNQ9rFl2ogFeYM+wFFiBQpH5IGPh0QrsqZmyY2zwuVn/RP2MB2syxF8s2/7zzz/6/MPhjVd+8KL/R1kf
# DATA 9T9GhxEPp4Cqjg7P/R1Yu6xVqz9Q68Yz//qlICj/oJT994OS79dLtR94pcvIgCnaHL3+By/nf3/5l3/5cCqEiDZ1IHGHxxlUihsp
# DATA 70UuMvYjqyDe/XffoV6DlzmpfSf9Di/h0wM7FNYrIpVCtu0eH7bR3z8h+1B/TtJXePRCp9+PW566/IC+6lvG5sF02lL+GX0FR7Iw
# DATA HOjvUzJdXnnlg4f3Hjx44yE2UN+4ceMVPmPzitpg2ZV91exs2qLJZCe63U1vbPNuRpwMuQEG3y3qFW+B6nur3Y9pBnPjziuy1bqb
# DATA 7iAf4OZ7dDhsb+GhgneD5uuNG9YO1BvsFCoi9GKWWze2t7V/aSd6Gk+2/O07r8zu+8xHjc+RfaweojdQ73gw5DdnAUVt5FbB+7mK
# DATA zOJ3f1R4xfO8zyZyiuS2z9sdCoPw6evTLvY++rVKo1p4Qlbmo3hvGPZv33j0zlt/8867794opJNOnNz++Q26TsPDjcKNUTzCP+r7
# DATA R59vq+xRG1Oj8ZiGnl/+Um9UTTlA+wIvlsvG1+VZInuId3OntfTzHYwFk0Qdq1D5r6PBD77GBXXIL8HBKLz+L+Tw0E6cPgq70Ttk
# DATA F+3hkAJu30F+3cdK9jbunLnmveqVFl2+y6dtFqZBX1FxPYAhs6XiO/tGuj87tTUblPf5K6jEr7xCU2i4KT9mutFWPExHNAp/LIXO
# DATA k//t2yhiZAGvoOMSbAD+sMPWRIop1NaN4o1t/NCPhlvyICUk8Mu4hifH0Q72E/A24q3xjZ/fK/7PYfEXpWLz451bt/9D8aObN/Iv
# DATA xH/jEFO5nyFhb6D4t268M9zHaR+rJ+FnbmzzM2og3uWWnkvMtk6E3MKVZYtq/uRjnNSlmFa9H3nY0Kv+WR0HDteLnrbJ1k1lIqli
# DATA AHtz3EFvgP5oh3c/bKl3oup8jP3VW9vbuTxNKaaTcNhGVeTHCx5OD5jsVFe3qdp5/lq5o6a6CmMajVXs9PVdHc+flz6SH/SN2PMt
# DATA N/GhxBvvdKhYbqjHo+F+PE6GA7U33L6PpnPdeI/u/ezzbbnyxnBfjgTZSZ2tBGGxSzXgo89q1c/pZhOLbV1prKyxXj6TPdYv26rx
# DATA nCWTcBpaDrjwV0zWpdOIh3YOZK+YL0a+v4CjtxzJG2Tn4WkJhi+MZy88LZVmLu3eUHtW5Fr2vsXJ+ukwnY4wXNHswoqmShT+49Oe
# DATA H1PKpKfgHYNb9JqC52/PJmZxa/34I6vZfvQjehKnVk+Kmc5wu/rQc1bMOMt3aHiMhh11ANW01+lgC4WMW3ZoskHdG5/zQ9ljHYKy
# DATA h59GyZeD2hrN9w0rGoua8F9hbQmODW+gOF4/TtpPcLoG/1DlowfHhzx9Ksh8uc31EScZUHDolAWmR6b/jgoSO7Co71W0PNgymNMy
# DATA vU8tEt0R+hlcUnrmDx80S4Ziupj2Quy/kuZqer9diuww4oviyFKmy87jCLZLOD78MQsLJuNDFraLn+7eoBcPw/YUB8rNSI7Om6aq
# DATA HX1zloFUah8rK4Z7VXPLtnfLu2HXNPOI9pkn6E6SdAeEsC0dTgFXfvLxBw9/8v67/8n7pXy7//CNe4/1lzf+p/vvFrxSAqSHCZNT
# DATA Rz93Oxxa9grqng4k8tTconCQr41yTQ2UaIc7n1DBbakqc5ObZvaSiZ1wzmjFU9u1rMQdKrCtn+duw383OlxL0F3KU/hUFPcuPppc
# DATA 38lyfReHvWBd7uCvKg1IvehpYT7oYlFVCQ5d91e38bT5xm8z5rS8nKbZxc44Ge3eg8W1KNxUL9GQfbo7TOg9B0XMfGOAZFIJhUqu
# DATA iJK7wT2aKcjthQEillRF8KS2eXUoutXgO8wUPeDjZ3xRBnY+2I8KcBZMpuPoY9lCuft4PFUHr/VHsT53K6WCrJvy9e18QVotRhWq
# DATA NqLgpxpt5W9fb7jSYc70gEtb6HrdJFtiXsw+sYndS4p9oSz62fpoVT82yiTTw8kkbPfsuH40X2qL/ls3z/2Vma5O5uUN7PXz+8PO
# DATA Z34hEMuAbWjYncPJlvqm7OTbG+StNcmUSM1lL8sBZC8xv3ax5aM/0z1QtE3GzkdjRRGNB1I+NIy1o3zxeJJNu9bTP37jZ+//9N13
# DATA Tyw5epJmSYuezMor0MX1JgQctv9/9t59uY3rzBfdf/Mp2k7OdIMCGrzpYiiwQkm0zbFEcZOUnQzFoECiSSICAQQNSOLQmHLsySR7
# DATA 25WcpFKnTk3VTHZqnweQFWssX/MK0iucJznru6z7agBU7MycmvFMRHT36tXr+q3v+vtYAoCTKOFljEIRUG4pYaergyPU6m/iE546
# DATA KgaxfI0mPxcyQIWZbtEn6XthLIyid5CFD74higEvxi/iH3g150ZYBBvjNhItzEC5lNtTjugKBQzmZh9BGs5oDf8AEKuq6Ht84ldv
# DATA Xo9Q7MwxNSiTWlNhnUZ34NBuRpi6JwLvpS5oKQ8icT41+4KpcRiRbVTur4EUFm/0wI9br8gDpUPfx/uH7cFJ1ophjsRCazSAHWgI
# DATA /q0exY0GzFijEVOjafr+g6oSBxDFfpJ9F2q/2fR/S5eXxFNH/7ewsLj4X/q/v8Z/33ulOsoH1f12typYh6h/OjzudZfnXn31VQTu
# DATA oHy1YHwhwxjYGMDiC+aKXj+TSW+lA9eWZKMilLY6HUEWJmgFwUxxaUVegU+T/H3czEE3KC/bgA82MJSAL69PJAuiujweDdsddYUy
# DATA hLrKO8VaSDEeSiHZHJj6SFc/OTweUDI8dUPsN0t5ia0fDTqi8UREZRfEPZQDBY1BO0pEgvyIhp1OT32Q8gkhxnvVpHXAXQvxJ9o/
# DATA xSlSE4NMO1hUBtlPMzYFwtiQAJrjvMnv3u0fDZqt7B0APpAf9tuijigxTHRygUNZIsSkXGuOiNIGOiKL8asI4wNTKt+jw99Q3KDA
# DATA gyUM5Q0KoeAgGqNDVVyS9ZGQ0Ue1KWsAwOGnTpIMfWMIgTFDKUth1VLSpUdpO2/kpyfgL5MYfCV2M37+L8+fRs8/e/74+Z+fP3vx
# DATA 8xcfPX8ifj99/lX04h/Fj8+ffxm9+OXzpy/eF/c+i178/Pmz51+JIt88/1IUhwc/f/7Fiw9f/Fo8wre/hMtaBHIEcPbUAj4euTkU
# DATA 95ieAFOf0EXOPCDKs42eyfmh6bQu9SWHRTqRTLAeNM6t0Uk/l8+yLtg5G838oN0m/gRczuCsrS9JYY10Mq0yCseI7sQC78l9IB99
# DATA JeWmWswVrIVofd3qUYB/cERM+IgQLaFZ9oSDaf4hSJB1lB6LRE+o6eBYrICEhVBoZreXlGhZlIrlVBjF4OPDzgiQaLzPgJuy+xVd
# DATA qgfmBUxEJkGraJ5NnY8ogwP6imAuhIRm90SJ/I3DliHRW+PJYv3WTVOsv7m+tXZj587Wj+0me2K21Q/za/Z7QR6c38U08YF3vXeo
# DATA s7DzUlzAOQ5KyZu7URf3ID7kDU62ZVZQKbU4aKcYkQ1UUMsFCu/kWk0rz/asq8re2UL50uLYeF66di8tXeAbe2dL5UvLIAeZnzbI
# DATA wv9+/oXY/v8mNvkHQCA+FTv+K0ECvo6ef4KU4PmfBUn4Rjz8RhQEavC4LO6JO++Le4+j58+gxIfi9zOlxkZSSIrCDsChJHIQxEGl
# DATA PCIbcHzI3QsqM2MoWaRzdJdc8W4MHqN5rVoF2sPjqiqArV5t9ttV8a14LzzOCxcXvGH4P59/CqRPULnHQPwEQaTuiZ6KMUGSKfr/
# DATA DJ4BQfwVDsZXMF7i8vnXz78WJPGp0nULMRX1wJa2tBxb+uzF6Ad11kFj8RJcL02bH2jNM5idZ/Bh+P4TaObjWZuvSTydBS9+8+ID
# DATA IOtq8lhHYGiwUftCGmxsqKnfGyJGD/71hHPRT3rAi8Cy+Kg5dHaPVeXuldqeWZ0crVMS4E1dbWgqX3oiPzdEe4n1427J3Z9U9y6U
# DATA ErEZq3rvpY1/qIi786XqtZiVvZ56nCoEN74ugDodoTJZjO5ZnIJgn6bxmDyA9SN8ZXdpT64kMWqlKV13+1uztjYtHoz8qOi1E+F7
# DATA sJlf/Pb5V2VNAeRux53/WBR+DBWJYoIyPH8CNIDpg6hcjvWXLz4WK+wbWJ6wcsX1b4xRJSDD0E6mvi7uwU6W/TaHEN5sd3mhTh6E
# DATA KXsBB+RLsbXElEfYqc+Y2REtfvGx4HLMFrMiig0NgGxoUjt6GiJz1K3zUbpzbX01rZO7y10BqksqwCmUGEvDFdqzRBHYjLgweQbg
# DATA LUVgYS2LZQn30fwhiuHfet2n0IfyIRfO/UPpj9SNFx8GZu3rFx+KMcFlDMfSp7i2PqZ9Gz6/8HS6aj0Ty1gM2FMaSKjaW7IvPo6o
# DATA BNxUK4GnG5sdmm0hpSbD3v2sa89vsQFbkIt76eRrQRXMKl2Wnlr+IVB20bPVzfWK3owzLAjuURKvbm42Nu9s7dSXFxYX7nW31m5v
# DATA rL67+s5aY3N1Y+1W4+7WrTqnsUHu+GHzQVZbBtyHbmztwli/KRrT2Lnz9toGGiuwE8SKr2/srG1trN5q/O27O43ttRtbaztYhOXf
# DATA FIs2jrNHyTJw73b997o7W3e3dxqbW3d+9OP64r3u7dWtv7u+utG4tfbm6o0fN26tb7zdWNtYvX5r7WYdsWbRUEOzBZKry4WFZgh1
# DATA 9axBBvmGoW0lg4aHN6gMmasQV5cuXly+6E3RH4h2amJDS/PFR7TCxAoWdcFDet+eFP0B2XpyCEZ13iy9YI5wVy0mYBaXJnCDYkXB
# DATA gSiaDEzCF2LhfC3a/RRozlcvfsPMID95LHUtAcaP22uY+BJtoa/ZrMbZ2DeWq8KTXARwNnb3LP4cTN9hszeasA8UPN0kQ7Zu3q54
# DATA aw/B7PC9QpIv3VobbGxLDNtaP8sGuZBxHmSDQVvI9HGsdSGEIomqD2m57YFncfuAAgsQv0L5zEoaGu1n4EBMWhBkUkAdXHdHDZxe
# DATA /ZHboO/cBiuaYkipAjiRxTuxLfFwu1G7pi5e8ct6J9dnSGTFuSRWjqA5T2nJ//b575Gywi2gtUCKPwVVhNgKggGBSiuy9ItfW6Ta
# DATA Oo5xEqgNeJfHL/fHgXu8nQ3BhJ4HBiOntcQrkTeTrNA/lyNkGr9GvuZzaBxwD86h8jV3CP6Ia/YDADYT9pHY8IK/EAccvCSqg9MK
# DATA BuypnpLwuLNbR3HbZhl5Pgq+EG35NZ0b3AivW3QCuxPArLhsRAlWzqInqHVB49UG1F1VUNAxT4hXi7quNIpJmG7sxjdXd1avr26v
# DATA wWkU75VS+a5plEnezk5RZ1eOPO2j8z1lXeUZl4+CB62YK1imX+LMAelGYviUGBDg0eCm5qVpQgVnKUjnZ5HVcM1bcTvkTyUuK8ED
# DATA pUiDQAItgflHmmJtU7ij/K5wRpxdgLe5CroDgTiZuRu2yJ1ElGvnOCCgnXO8GsjmpI3S0tgMlras+FsbonvG9oW+kEJJcNNo2Yde
# DATA JUb52fdsKW0TkqdnYMXhLdwxhV1C42GnjfA/YvTxp5waCsCCO9hg2Xpq2Sq9JA+mkqPGxNdIjTkOfQyMm6CKS9xhQ5+uuJR2SMQG
# DATA +U+2xz602A5B7SaHC6N9mCZAVmV0R9zHzsTrm6tUAQiib3Z6+83O+uaDS/Km02rRObWGxetyxJi7V7dlk/yB5xUOUOUc0MtKRkhK
# DATA UCrhcMjlZSqWUYCBIumoK5juZF5WRLYB8PGCI433DyqMsbhJu7gmVCQUK4P0Lg4fVkgkf06KMSEnfIFK82fB4wEf0ClwVfJRT5DE
# DATA fozinUkhItJPPDW0asaBYG17OSKhQ4JH4OVPaGigGIrfAv9adDoUUDfjHJDNMiktN/ulCa3dWFGOCqhhewqyoHFwpdHz39PJ+wSb
# DATA /it88Dn39TOe1c9xJlB+uQEShurXxtrOu3e23nb4pdAQy3QdPe4vX+foXJlw8RL4zhLjeEAsdMM88RzGnpniHI8r70uaZ/ENJhCR
# DATA VfLeIAa98CX0j63NeV5DZ2OLeiutYIDV9r1asTSRPp8O8Nz/LkI5nMTTp8qQa7p+WiobJUUhJ/U+yrzPorfXflx/Z/XW3TWpJxE3
# DATA HE8dlARU/mtTKCB9JcTQY35dEAyCzkaihgndCLb8azSyfYrM1jeklfg5CuqGcMW6WdLmgOD1eTyDUIKurrI3RO4stzFbXtEtnTjA
# DATA jpgqfv5PFvtQW0pDa8wX3nU6IN7+hRK8pUe9aJlpOJUxFdqgOjfRL9ry3mbh23ZtNyRZYHJhGD9DEvdLqSPy6BjRY+jTN9R10anf
# DATA BKRavW3BUtbIj5tLFy+ZvWm1jyCasS49BFIuUtJetoZdGC1h8WA/bAeETXZwPOreh02GbHSnebLfatakRQ9zMRhxB6VytB+7+nRq
# DATA UUoxygnWZ/WLnx9nj+iXstVQJGoDOiKOVO25y8J7rzf0vXrZatahZCVE8vrEt6LOFpyaoSdgD8Yzug8ma3hBXMIJ1teWxO23VsXI
# DATA bd+9va2pLmgZ+5aVe4YIEdKgUc0l3Rhs5kwKEFw02kiO1hNc6E9oj9KCEhtBHdZkioXuVs1+QDQE+RBby6d0IY6i+AK18AI6/Dut
# DATA lHPyANEIGjQ1etzLdIp0wdgdU3Tc9GlCB3HJSCn5YtB7iKyg13bTi6FEahN0hDa57kJTiZiHZuUQfV9LUZQ4s1MC973ew2JDiTQD
# DATA IBsPzQ5yNIUzJ4nUNwYPg8cFq41f/AJOkA8F1frKILeYlLGOI1gN2SHQChxaivIBL2tx1yMWsMClnSPYl392W8kcGrUSFP2TVmGR
# DATA esXoHQ4jMtiyb5IqMOiVOO+1t3hKcdgpuF2wl/Awc29KV+9c3WHexiqouBW1ZFHtRKvW5DqoHdjEWCrA0OVDGlk7ViXofAAqLXdH
# DATA 3+3e70K0voJ95TdiJ7iI+/2DurvEjOWFqnY5GfYMwC05A3SWu0oTHDR50tH+8sexFB4e7BnH6MMrKBsaXSnu/gbCncAjbgCNQ2xP
# DATA tzwfYpkcvgK5IwZJmwhmG6k3oDVgPA1WtCunFxHm4r1SKVyl0V1nhZS0vBZ8E48CqSiAFuyaISM8bLDODtuiZQN04eWq9yj6E76K
# DATA ZF+6a+jgOW4S94GbZc2EeqdoVU541yCJ3fYhsQTGQMzypjsaoOPY5SwiMRniMC0NCiH0kV1KOkK9p/LYh6wV71nUVb5A6wgWB6qC
# DATA tnqUP9DlIexuYxwvLoHKgF9w1u5sG+r/4QOVSfI/Csr1J8EUC1H5xT9pKkaqSkHMUVYW3JkQR4E19eg40kBFIYl1tkWsvnUK2iYQ
# DATA pvZ4UNpBZCZJb+7nvQ7kUzMGiN9U9VbhxtxMh4TgyHudB5gpKG8Msk5z2H6QNYY9M04KGAGrLJpU/VAri6WvKG5lAj//ETPE2gGQ
# DATA mPgnYGHFkUVFBljvURh//ic4d0hqeYzj/cQwI8rOyk2DxMo/Dqc3GI+u34i6hbSOMv7PgZwWN9hm0+2xmuMV0M1Gw0ETgCRoJUiN
# DATA hOBrFZYMoAjB+GvbDKAJHnUhxJfyKHWap9kgjyCTa9Q8HAKOea+LCWTRT/Qqg7VQEDqhragPKUtNyMFG0zd5Ysr30tPmScc8SvUD
# DATA uk9hIZXC9wqfi8d7/iLWyDrVSOnV3Y1QOMUB39OgfpW/Zu9LYyK0GGisLNQl4gxNqd3zEOTZx1AQ0VAnfFvQpyt2/Db2S8ujsOHO
# DATA YomeFNeis7HWhEibw53tSSYHuxXoneqOLD8u5GwfI0f7DHcncLXKzV3q/JDbgG3yC3YU+QrUDE+UkYcNFE8K6C1Z2kh8/xR1bqS2
# DATA RFr81FJE2J4werJCdlEGLZI7z5MjmSsLiyjG4UnlJp2cc5bkwOdb6AjHRkbfixjVlnCZGGio3a2gs6saXsb2EvL8AwJR6nVaCrUJ
# DATA l9Oce6ZOc8IOCinA1KPa4R9BofziA9mAiidbUvS95CfkV9mFWu9fHlEsJAcvwG7uxmrMwZ6mKSf3ir5mlQJeE3hD/THbK0KjDih+
# DATA BP0jlpdnHw3r2CkeC6lqMGip5ImcFuhPKy/6QvJDnBPcNtkmrSS0lGs+p1WbITpRLmPFbqO/CcJYWGxesbJ0iqNG4ZApL2WJRK32
# DATA lv1ltxOyfJCbMR+GxV5ZAiUV+hI9ccfrPEKw38kZJF97LlXLUbuB+ZfE2YA43lkigzSMQM6OxhpgE5JSH8u5A9U/iEOmtekMT7BD
# DATA ZubKUQPAFKR6Z4yDAsUKdFK/Fz3+BE0fZDR6LN1UI599euJro2RCUHvxqs09gxCAUZ9kpZXLBQL4CyUBc3fod4NLx34cXjy6DI6U
# DATA 3Np+k4PKlE3dfUMMlg2mYEkZ64OvZAS0TTDaoxNTJ2SOJJJWo2m2MV4WnEY6Z28x+/wAwGFTjNyxYDV1PWYjB+2TJvpQFzNYRvO4
# DATA uCMhykrYkjh5/b7EqAO2YbMbjVg5I49bJLq2l4Ak6GabKXePO912fBRtRrpndq44YgqWnR25xH+07PWKxSOHdc/3jOghY4coAIBl
# DATA 9L+zP0S6af19qQXfuHNzrbG9s7qzpuJh1te2cccyEUV4IDhhuTG6X6hkLyKuU6aH8jbZqYBjrSX2KJ80h+J6sOzTykblmi+NODEO
# DATA lzlp5wBWbUeFkaovDxsY+X0lkDh0g2OVYCAdewy3SoLCqGg80w7iDx2p9YOdr+MI/E200Lt8+bKWiNUomwHiWxmhSDBycPag3Rvl
# DATA 0frt1TfXytEop8QI4A/4MDPSRXeHrPsTm6UPaJhGjYR0F/1s1Bs2o5+KJQEHO07kQ4wLH2RiaEcZRp+3EbUIsne1WIrFsIxRX4eb
# DATA czAikYCys/PQnXDP3qNSPrNLmtpBezBRkp5dApQHKb4lJpNbVjRBWK7syWzKh7bT7DYIWBL0yg3m5hPqWplGGWL+D47bmAbecOVk
# DATA zBEmCK06LGmpOOALQ0XZoCrxgalWIOlB55qQHlQq5FVsQ1gFBql52AacNpzTh81BS+sTwPZbrBImtToGm3B3JpXzGI/foQuGqfD5
# DATA kqyjFCn2WBp5I+TSngrh80PyjHG0ROgnotXjvy7wKXQsvjzYEgnLgpALIcUJOkzJnoEI5+8BLNZ7974fgIYzvect5xJSLUK7nj3/
# DATA jKzYoIQSHDUakj4MDAULLCB4YwRJqGsPKDAZ872rqeKbhb3n53b/Q17qF5JrtXsp/SydLZYp2I/enqXT0v2TnJF+juaLcFfJzOT3
# DATA T66thu6ovdy8vnpvsL+hfUT4g+K+95Kj41ZTmtWgSGYec6Rsp98A983YJei0RgZ89piJBM0V3G4CHg1Cju8nCApmuaWn4kiCOKjd
# DATA hb1oPlop7dZWHDYNKvZGBfYEPZnYvz+yVwSI2Y9xCfN0c7yR6hnojT4lbRJ3HHw/Jlkgr5LeHijFvymKIZbUL2gzWV7In7Ji/xkF
# DATA pJPGV64sjQWd29vHfMKFxRHYcF6wl2HgHZllxy3K91fNN8reF7Q1yV2nRiHDZwVzD5gtZEpm1cnYROKZ7drZPXW/ws6SE3aADgq2
# DATA be4Av6f9IZSrptUM5/to+BNDYxVSkqv7qrtx3ZHTg3KOTppt9abCrcpFx6QJNSZj9m/xu8rtCIZB3lMjYBTyu2T4IXurNPSlc/il
# DATA WN4NFKv9T6hD/DnFZjr0yTPgPFXxhC7lotwK0F5M0GFtP7izTewVQBXbm8d6SLZv5sTIaU3wRFRQMWjo3a01qe2uHC13t5jPVKXi
# DATA vmplwSh74/mvYnxoCJT365cYWPiJF8nxDZKkD/HfD54/YR7nvGPZ76NXxS4lO2Hf9Hpdtxwd9zybN68IK5Id1h9VqJcfX6uFbay4
# DATA wtXG73hj879Elz7B4MrHL3794n8w8ZbjI0Maglq3P1Nci6iAuQZwnf4AV+yHoqanPhv1hYp5YYCXekHUGLvYb25ywKABLsuMwvKS
# DATA 1D9TVah2Xll47ZIclYNjWjf4HfKvI7vbPURWu4deKwinuuePyu+sHhcsiqA2+xmefOiMiDeMPhTp7dnFYoJyXum+C4Uo9o604uqC
# DATA rht7QVgCUkai5n7JpHzskjZFZ/kvRpSuy2LLcfma19n7nh7TI11Slal0WzIzAPed7lvdx4aVPekoz9bAyXcT0SRLJWX9R/4MWDFw
# DATA mk4B9Oh+dponu/NcD39iz3wlzR4NQRU8m31Z+vKZ6nfHeqEEaai95rmbzWxcn+Hg8FXH4UA71VKp9z4j0wi6oZL1DzzCSJlfC/i6
# DATA eY1XHsqS5EOqdxwIy/4cp4IOxHpsZKomCrtxhWxYofSrFDpblKuR7V+r9wWVplclSilhUNujKv2ViU/H4qS0nOCBTz3WbvczgT+f
# DATA x/KDE6rAdgttvIjVEpzkCS4wqrE4S6bV13Rw0Z4x1FlrJrU2x/TUCq98e/fRR0vf7U7QO0DwUBDUon3Ai8bL8jj7rvaFoB/signY
# DATA c2kry/rwgxVVhqegZqjgZI/LkspztDhoh1+pezeLXHEK/AN+I53kv0azGhzuiEwRQayUGLM/gTMOhovqEPEXH8qj3cRIMJjBgBNM
# DATA mGuTm78uR2VXb/A97LsGrQhvLS7uBcXYASgmq/KVMksUnfYWu120VrLDwwwVhKLxidQcTiNXs/RIVTypT8X6Hrj4XPYH+Tzlw1o4
# DATA +1q2eFzUXQSthrlVzaMO0n0rztoPQaJCXgySVS/0NQlE79sEnYs7iADWcFIRal27p602Kc8FGDUzCqWNzQVcgVSEcTjYtF5HEaWQ
# DATA eJ9D7EAVyVcUkQKLTUc7caQah9yEQD0MGGF/30mCZa+voC/VIBPrvw0MKCxeZ0Y5e4aMKOXJ+CFOxu7CXjpQaEV4p7Ko8Itqsow5
# DATA Hca3EA1JXA2PBgQkLn//jOHQW228LeYUkgEAJrjgUR6ho1yz1cI7giHLDtv346B18vkfCncubPZfidUPjOkvMVZLzM8XFAUqNVQR
# DATA 7aBnsFFwi2AAGpRDMK330YPy16bM9KExMTwPuzyAEMmFv9wCab/XT+L9UbsDiTTQiGDYfHaO2zmTEMAJARNCD+HqwMUJkwMoFw94
# DATA POj3OmTihhNT8gpGfQPIh5p1YX0QMDHboCCvQFe0CCA4OxC8IyrsYuIDFT8GcMXiQEz9HpoQ/9DPs/n5UMCjy33pBBRwhhriUo2F
# DATA NwVKGIN+P/7+92Vsslqi5ikTorrm+aG0HdAowyxlNtGvGCX5vVCbORWIKEswV2Y97GRKr9lxs6gYp5PCUIcTWyBbF3pvzg6oN/hk
# DATA v9F+qLykXIVHb5AwFA/UhLn0zwir8H+wE0LNXeGYK5PjAKmjLLm+sb2zunFjrbHz4801mFagZmKHICEjnN4ege0fHGetUScbxGNX
# DATA a0j/Jfu9XmfK0mMqTJywNZ6SPtfrUVEVigaVChpgjLwYD9aNwpfElbEJaRfSt+TCL1mHLY8T6BG+xWNXMTk6tvYxGfA+Q5y6p4It
# DATA fcbhwZb31OTDl2BtcVtciOKrvm3E17pawaNkJlPOtE+KzajKf11Zg20XLZ8e1IzMN8hTBqiLs4Y76si2FrHWnxn8Jbxhacvgxsyq
# DATA sumM5zchxvNpGJMGzcxfcIz+FOZ6AumeRv6nEHISxQ46TZLFrC9OJA1iRNV7JkHHPLH8ILSHXkEgnDDbMnmMnlgSiwQzNKIofNu8
# DATA Nu3+CeYmAFxxVS7wr1gqRuPg15LrAcsfAfOdc8U7q/7MHsZahPQmdPiP7UAKWzhGKdfEMlXxU0Do6tKBwzfv1UkbXo5M3Wh9F4V5
# DATA Uv2V9tRDrUKsmwWMzFMBvtvwQUZ4O0BX9wyP5ps7UOyuKMW8QWHBTSL0hHSi9Z0FdblbvuCNTcXdO3Knbv1U8ztG/V4ZV9TvlXFl
# DATA RV0siwdXXmvu71l35O9F8pNTHwuTGUL1mAjz6QdGPI7Odz48RfL/mBwjfgl4KNIVQOOpf+xFSOwWTAAwwrpbZujEmfKUqEWLEL2j
# DATA 1P81128UeQny3GSNE69BO9OLCugEJyj1W7xMmjVUTGlVFmWIAgevmtSzyGhfcYd6Bc3iXQul+GfZPqu3tedVcCuMpS/WVC0+asIl
# DATA lK6CRMFLL6ij0BJiAPGioBnyxTfdNgn98cp4h35cGv8dO+jfk7HN2CwQch0AcJWMx9dnB8JZZViWGzDtRn2Fg70K7sK7FP/qfV7H
# DATA tHqwyrrhDiSSfaRbYEffwImi9BnoCBYy5NTEeSBk50/weJDHB+4r1r9qTOpKxQzw8aGECmdYNx98ZczcSnlAIW0PvBdAmGucjwec
# DATA ZiTkMAiOhHpJwpXj7YTAJBjBqZ7lLuTajJ54hZEyfwbnHbCyFR65YS22b3KERk4LB0qMktSVvaJXPF9p29igRuTAA6hkJbbzFVuZ
# DATA XfgwAMA6ywB9QwE06NTFzNIXpmZ7gtnadFLfnaeGaaoreIZ53VmmumhX8sMvDb91L/pIZV8tNiTo+AkfAwh2BFcxJQDHxgaS/gyO
# DATA ZYQ8HdhFks38ZPuHQZVn8J84b8ATOocnTAD7iz2B4ppIWEGICFGvArpP2sOiLcnmj4YNMjR5F7/slpgl1gLrcKIspME5ELjmLaDa
# DATA zHGz4aVDlmovWtMP8qBGGZZ+vKEt/XQ5O2maZt5/oqgXQc0Vrg4LVUe7peNA2Q7p023ohf7jZgYe33Vcl9CLyyFRKtpcxrzSYrP4
# DATA H2T7eJWamN7oFk6Rpz2pez1pdgUH3opA7WHkjWOnffoIuC5CMnP4K93ITdfwEOc+o8fguZDJ5arhK8FAQPL28zixGYw23ToPhvlf
# DATA ceeyxl0CljHTbdti9QElV2eBrdUgouR6/gS9bAlDjTyNJ5DMyaNGu0rJJ1CB74xnMCYh7t3LwW263LluZs6RbDnb7lmMr6zlHN7p
# DATA AJSMDvaMCwFCnKvBm75OQo0I2Zhp2iwdEby29x0ZOAKA+YLu4F4ahyifdACQmPAZVJ81IJCrQeRJBnIlHOwCxOpcofc20hj9sWDG
# DATA uho+HL6hNoT8no2fwpvBjdojnptaQwH4XI2OMS2CSPK3PJWZxsHKUprv3tPgSZJXnz1o04umUyF0OCqBmE0XgMpFCNJdn4YSZIAO
# DATA fJcN9oJMZyCdHiKRkKhszsSmo16nA92duD3ltJqux3tFzJW/EGcLHf3PGjZavGYobJSV201cD50MLMW9h11I2dht9vPj3tA3fpuY
# DATA z/GDXmd0Io8b7U41PO2Diineb3dbaC6jRtfMfINg6Kd5qkV215hpe6nQdaK3+lXgCF9KFxfZnrY1m/woB1wsh2uy5ixRUyNHP8Y2
# DATA 2QiGwTtiohukTt2bhdDonVwyqLRCE/1LNeVuQ0K4gnRVMo4siUlKV/IYbIwoC6gMgpK+lIOskzXzjHNW1+amOl464LKvRysLnqZR
# DATA ydZdsXAH7QPlECr2cO9BRnkkxcImxT03wXUDnZx55rWxjlzDSxW9xt8sFbdKxptRhJmKLeMXregyW/cFr12IkoVyKZqPkpWowoKf
# DATA uF/yBhptKYkZXDk1htMN2/S6ELOnS1l3RjmmSD8Zz9NoznZVsrCdh80jRCTlOtKBAe5cix3mVmIog0cTJbMSr9d8IGWuzGuqXg3T
# DATA 53GuEDE1TtD6zHVdEHWVRBWV5IF3u3QNH1yrNU9al1beaw5OLq2Im3hOHDmgTHp0JPKoAsnX+qKygbXqPXTnf9QnIOJEV25nw9X3
# DATA zdR/SXx0fDBI2z2dR6pKXl3qyl9rfGw0GEBde3Mqdkp9WncUUSrq7oIN+UhoSFycDNVs34VtzvGZOdMeZ8oHDX9U+oPeo1PnskJC
# DATA /cB0UDPc23xXN+3hRk5vY281ajSxmb1qwMECo1Fnc8QIO+AYnu0WpgzWHXTdQMO3jdg6yb/D6x9BhYClWHNKrC6XenO5jBQXBY/w
# DATA r20WM4sF2hBqWDnY2mBJ51NwTgmOxmql1baxuWlMkZp6DBk64AfJoJTZhQeRt0kzBwc99wTMXUgD4pR07DRf8/FkAB3k9aRkJZ1u
# DATA GHC0/klr12tm6mjofN7F76nvy6Nao38ojttoACOJaLbX+IiHMnKeUO7JDvBKiaBaosZZK3JVSwLPzCEMQzbwkTC4z+AY2q//UUWv
# DATA Vx4lN2OVsUWpCs8r3EIVhr1I5Xw7lLnCXD9At++SXTfrUgYwQ3TyBib0oioVK8ZEU/N+u9sFe3RwSTFp18NqEXY+4Gc4uQo6yXFe
# DATA uyH8BtmyvVl6q57MFhdrzrEbCy8KFsbDw2sS7Nh8UgitnBTH9pruIfJuSR6B3A0hrhBmuFex1er29BM916EP1HfziB/7Wjz8ci3g
# DATA sD7Tgin8aimwis6/kiZvGWqfG2U148o5JF82otdWxkRDo9kCT/BOICMeZwV0XW21By29SIVvhf1ymVsyuQjR15TcEVKpx8mtOPCw
# DATA 15G03pZc99BAfbpsIKQpkitDRog7qyOcwMyZUndhnvEqqNmjsk5LQ5zlzGHVuOljnymdIb5ipuUaaoA1sOdal05bsPUd3MbmHPQG
# DATA R5ioRK+vlKQwG9Rl8lJXdbcDgrp8WPLd3t0tcq7tQSGfZY1WdiwWULfMbvJSKAfiZw1M4nej7HEhPjMVW+golBGHQVCeokvlY8H3
# DATA kRLCZhATv1Nlj7PxmTX7e7Z3Asbsf4FfRF6qKOqVRshZF8rTYJpGhf96OF2yBtfnVd5/nfviB0kNmm0xI3fps+/QVxFLmV1fbTwZ
# DATA 00dbZrOHrG3/gxyNa2FX18f4Hg2BeLHMzkloXJJPaaU47gYSwtg0ACsvI9fGohCY1HCVtaEmpJKaaI0JGUeq37ppBCZLv6t0wUBU
# DATA zSplE3VJwXQeW3jX54P3LcSUb8qwybDWNIhawB7wBFvwHaASxI4Dx7nQF6hxHpZH0M9C4QV1Oonj3uN5OUyF1Qf3HC+G9cWvIZJN
# DATA JpPXGLP0xEBh0gYfXmxFaAqOY0ntXJikpikdk7t8l36aiMIIMA0E6i0j5SipHZkLRrk4r/ZPo6w56LSRx2JanNMZnTVbRnU9RHvs
# DATA Cxm+OWQEx7aovH2SibdOgDvOj5ut3kMbbzb1YRZsv9Hqv6fXaHWKz6hq839Il9EZ1pzqADuN6klwfEarIY9RG5bUhCZhF1J7N6Qy
# DATA QNiuqxaA3bXhDUJuWjUPukGLFeZGYp/kXlfIYB03w0NoaVjaAvmi3R5dX3GLaPr9+iMiwIjiDQe1A6lETitGrgMZl6KIMsSjcEDu
# DATA vyk/QSOo+hsrV9tv6N75VoXq30sjvTBBDxi6bYYhkBjK8F2cAPAgD0TbKda7C2eIjyRkFjVv68K6glCtf03gCD7e4RCUBLAYQMzW
# DATA DFBXbDekIKoTLZ1vDEycYviUCUAQdgTgU7sDLu9XC8JDWOxd0BMCKfTEEg6eiCGwawnO/1Qo0Zv7sWAZ53OJ3mlFSmkDtoJqCvHK
# DATA uq1u4ucQRpPyjJrHnScxml4qf8iE3CGOR7l04ptA0q4i+BfljRPn32fi7ucyfu4b4sEcIE28pZFyraQfrsdwt5U9KitOMEPTYFMh
# DATA VE+FzQllw3k9ujIPOXDwnwmO4Ro2Cl2+n734lcwB+wn1Vdyw09eiCw4YbwIoOTJ3Rs1uZTmS6ShqkZ8ygzPUwSBAyROyqCz0Li0s
# DATA jAs77qB2iDZJlSiieDtDYoJ6lyPypqh7DvilgB9xMKdGWaanKk41YUa84JQr/YaoyXSakMt0umvKIbuecIXjSa4UJifakOeSBqSj
# DATA c8nIBIr46YLdrVupMqbSPOnAFTJroBelYQmoaaJgGClqIUc+sJeq+Dn+RUvBihYr8KbUvPyaIslCOgNuPo+A1kSQ3utUSqWERt4c
# DATA gLIRc6YSmjtWatQFo59Ga5hADJgF8VqOoO/oCdZpMaR1HwA78CPMUaBH9zANw6z7/NY073ZzL4T5UEbQ/lYkLlfacnlVifhf8kr4
# DATA UP+z++crXupb808Ke/0bIcac/msN/4jVZqVNtxJfmTssXK297wxCAEoxKYd3hw6IkMG2mDAFqNEgGAO7W6TSarVzlH4TA9ve0G0q
# DATA gsKY9pLbhcVsotkre0HYvGDEdAVsCMxPTjchKJW/4wZ6LsuDokn0UVaucBnviP9nP0M4Qpw6XugcKsbjjx75FqS2EwYlTsUPdGL7
# DATA In7510rrgk1twF5K+IJPgN7gPoFW28rC2c0nKVcBGj6N4BTUCHJJSx2oGsAtiKtxgS+/kfU+wpEjWKVnhUm+CjmmSkUfcwUIqHBj
# DATA T5m5+QbzpTOOCx0GDTozXWirsvth2FqJHIxq1DeG0M00jtTXUlnSbQOImgJXSq6ib3KycmuIEZrXApt9GhkqwOlDHFClEK5GGJJ3
# DATA tlzO3N8CuAy5FdVjEx03rFOSiiC/s2bVkHJC13XV489NaGMQOt/H/fyRETjDCSAcbSjqJq0W0xcab6/9OLAN/nf4w09J1Qy5bemT
# DATA Qow067E0A2cIFXTSZFgAkw0yqLbHB/LKJP9koqE1SVYcmADHTZkxby1XgFqknO60MEhuyfR7N15vCSbMrtiSv2tiy1Ade8j1DwdN
# DATA Aylgd288Ift1zT7jQbJvb/YGFHbTFz80ABO6v2/e2UKI6CXxX2z7uWIFfBKKJnRzsc9OlLNU+EhkR1bLRapsgxsQwkgcK0/EIECJ
# DATA yW7+Recng7Kf6xQ0/E0YHaXY38RBYvfjpWaCNCwET2diFDtCB7HDyocxBHUV8oZhsRi8D+HyLDmYbSRL0weuZhO/UhjkC/0xbD+M
# DATA cTEw20Q4tiRETgney1tucNtjl5MJDqCllwXecmhxAMTQb13ojUmohp670ssiVQZx0L4jnMp/L//fl4UdVZlabAbXz7lN+tgvwMNA
# DATA mQl/+/z35Ygx1oJqTwve6TuADmTfZdzottNWEf6eFrl6yrOyYH8lWPuMeH2GC7hyXa9Y5fVt401DVhXvK3pX2CaEALTJ42SsP7vs
# DATA XMFSkWw8YfLpptReYjNOBTQ9x/YPH/4E8z1xpWu/lQm8qqWIGPSGghEiv0WxyWqyil1xQQHL4geZXA3ODAUMfsAvjIvr3jWYEaSR
# DATA IIwDs8KvFjMspZD+xsezDmyWIDjm1MjlXbR9p0Z4TD0G0gdOMnXQI+g+FZTcC37QRGwK1A7qLDURKKqRDf4Qd/SQiGy40Xvn6KC0
# DATA 38HEyQ6RWwbPc1l7aaj2yNNZzjhzQqLikOIKzbf85jnH/mx+XtwqR/Pzqoaxn1K9bG1HC0FLvJ2ItvY76Od/LI4QYjngVwPWm82q
# DATA 5ppLlWXBNtyDnZXIO9L6mecPKeE4oe/lKWGXHWePkuWl0pxKioB8Vwivz3lDLPHNO9s7b26tbTc2V7e3372zdRM1//QhJ3rCKHx3
# DATA e20LgyiM01I9vHndfuTW4oALHhrnbK1alRe1M9mM8Q819W7t1y6uLC9Vi2t/Y+vOxk5jbeNm4+ad26vrEL4fHw+H/VzUDUtNz0i8
# DATA ubqxdksXU0/cKrfvXm9s3r1+a/2GLmxxWKNBJ0+sWdUzD1tr90oNpKy33l2/KVq2ev3Wmmjd2hurd2/B1Aj2Y5T5Hbm9trO1fkOP
# DATA dbN10kYnE/kAZiw4s0srJa+2d9euv3Xnztu8IBpvra3exGqD64I19WKjQuQiL2bFQttblBaczz33m8NhNuhiAN5PYOAHWYrw1Bns
# DATA /BJGzdXT+e/HNkMn80by62VsBVgj09sOGeXmwSujfV2eE/s1apFHYGRlh53mUV7HKicktsX6L9QRYFXU4JOrC/jIJA7wChMDRIAA
# DATA WkADjBGf+5n0zKMLKS3zIzsAEhMjSfhXN1cSXL8a3xvc6wLu66vn8vdDwFKl8LgK7j2cJoqVovqE5exSJiQ7ALXDD7IxMktn2XT6
# DATA zVOwaIvOgRkihd9g1cqzSyvp/qUVtrLJYZF4UBRpZHlQB7LCcd140t4v2fA5/Gz3PjMM7KHVvJENhpvZCeycnz4cbo72Bd1+m6Hq
# DATA RUuMx3ApnsCVi6RL7rDvwLyTF6xldEj0g3K0c9qnn96smAP7Kaj82AESwYtl7sXHmFmAVIIaWe4xQMkAZOzP0dP4g+fPUFlNeluE
# DATA cHoWTnjKK/PwVcXY1M9ovY3vdXWD6vEZI7qKNf2qWMPba7fe2N5ZW73VeGtnZ3Mb3xRT+trKyjKv8IfN9pCATpC8JjKyrX2S9UbD
# DATA +tKCjkQ2AgwwRF4Qi9sIWkICrpjbVrMj+ExDs2TvENYzyZdJ2WToAKd8IOscgpOgFN2dwvIp1opvhDofaFqoWMAdzYBW8Y94o2c3
# DATA 8Y5C5RDrsn0ILEY2IRMZYgaIknkVrIUHx6KCtC/Wr9Le6Vo8pAzYNAvRD6wyjg/CD+rR4vLiwuWlIIH5BL0lwD3iMQi1dgaf4Ep9
# DATA HOFIVTQ+kIrko9zkdas12rrNSrqsecgkX2YXrsB/19feXN+Ibqxt7ay/sX5jdWcN76bz1/Cv4AW8Z7GRNFxUt20RX/iM1+E/+t3x
# DATA OsOyuGEGkIrqR30p3zjpz/O8k26u3W5AtxvDnmALtvB3Ao0QrEOplMos6Hqg8OCDNyl7eYPhOxr8MDloonkQJBxjOEtWDSnjCuFh
# DATA GL1H9b2ztrX+xo8bP7q48JpgL8SQibV94y3B8VhvCj6kfTI6MXIMw7s7t7Y5TgB+PlhsLLELfLMl1hwsYiAN6UlPDDE49SXAAzC1
# DATA IFvaMdiIvEI/UFUYIDEeZFx7eBzloDYcykERre2C74CQcJJ4celyuiD+bzFWJ7EmVaI/yRLE2z9K0sWy+lzFbQpkAG7m4ix4GMh3
# DATA Dg2QA/Rw0Ow3qDWJKE36xmzQkNu/rphDqE8Q3tGgSFARS9JdMVQcCFg/ywa4WPbb3eZAzGVvcMIHqVo14Icgl1+tUCzU6P0EHvk+
# DATA OP5ZMF5gOIUwl1/KvCsmIqeY8ApteMTl/3lcKpC6qOl5BgS/kxzGb67tCBIG+6i6mC4CQ/OWGJpadCZHaAz3bqiprEUHHfCDAM5H
# DATA /A8S0yE7USoVjd7SwgKQsTYqtejzgnw+SC4uLkkFZGl3cQ/W2crCQvEIGVTcPPnvbPOxb7IA6+AJ5fIAUoTTixiWV97Jsn6SsvRG
# DATA 02CTFTNDM8/B+wie/WVkwHp+Tdk+X3x8VWoLKSbpY5lAGue0HCTLmBH+3yhbDhiBkXmtkA5VuingFSf4S7QMlbfBaUIcnOyeMA9r
# DATA nc/TxvCgT6txNvkWznFZXTjNgqgQ8HRiSrkAAEjRAm7rBSEtIp8g3y+NgSZdvdc1iu7WanuF5eLAwR34nKIjtbPQ6a9qw86YA0EK
# DATA ldgSFw7jOCbKEJ2dzRlfGXXbj2rVB81BVez7qrIOVAejbhUnIgXiAt+KUJfdAF1F76DXuTp3Jr41lhoOQXJwwPVuukq2p7zTMPmL
# DATA wKeGHYelCL7ZAKmo4O3+oP1APLbflQ3NIzwj0iX+u0xFgJNcinrdq3NGF1A0zaPe4eFVtiyJhVEd5YOqoIiDjEakejw86dDz5mjY
# DATA Q19E/UoGe7GB8J0rCytRVfyTGi+0WkLybbbEPPyocoPYggqw8ZU7JM2LpZh324dCJOk8bJ7m3ltbAEMzyAaVzZ4QLk5BLGkfDNk/
# DATA svLwOOtWDga9POc7VjWdHmmRop/8Q1R9BAMAPkhVuSLw3O20IQRSnE+N/V7rlFizhavq+dGgf9AgXolOtGh5YSF3ngPNnfQcSBP+
# DATA qlWrk9YfNhHXH1UwHtvdEL24dy9Nrr3yMOt0KoiWUS2J3ohjtXsK3uNXvVegs3Ckk69H9P3RoI3/VKO6mCgsL/5fbBZBi0hns775
# DATA zqXGxtrOu3e23hZbVEOINNr9B5caGaiG8tgsfOPOxhvrb4JeDL8dt8TqRJt5vD9otwhUJOs29zsZVLEiHmBIoHUXkkcCPSubVTR6
# DATA fQTvPzMtl91sCBr9lOpOj8RWETOOTqyyorjbHMZjrkrFLZ/Z5kAoW+HeiFcW4QUbsB/7y2RZms3t7O7U/lZZuhuYXmMzGMa5K4ad
# DATA 2sSLk0/ttOFuLncu5MFg0HG3vvngUo1yQ5CXlhSFn1GSN8y8xxjUDJ+qnEXIbuZYsEULAssE7OfcEMPlH5yRyYFLPtz1391z4u17
# DATA fWnslu+TOGmuiEDurCRUGhYeL0GCnecLtKNZ5c3lqQK0NSaP+d+Edy/pd2EtB4o+AkWaEJZL/jNMX4fPQp90+jfd2m0ub+r8Yhyq
# DATA mMfbcxCYus3KtM2obvj1F9SuhlAQ4vxnowxCKch4PJJThz+DIyOdHTHjnzVKEmKfC1yI4gaoGP1FSGD704sFPbV4jz1DLGMa8Qrv
# DATA n2cyasJzRVPmZ5PVLwjIeaoiDM6TQVZlZylC94Vd8124UEwHorC+yksBV5brfoEWNSSxRTZ/GnyzjgjT3DyFbJQkTAEbT+HPH0u/
# DATA AIOLh0DsAq85dvN5KvORfvPiFxw/jxH20zwAmsNhEwziLlSZouulguR/8sWghdOolcy5CDxgmHFlAYs8qrcMWCldk6hqXPyVmE+k
# DATA mL41npCrV7e8MFXv9BMJXRxDedK0D7I9dMElkp/mB0MfJ45ve0dIwPJMJQvNzPoDmIgRg2z8PIwSkpdLe14AoIh34hHE+riH5Pse
# DATA +uneS9ML99JWO9enTDlCMw8pXAcSwhOo5EIcErJ9yxI3R5qWSpO2F+0gngkGcFe9951jMM2FmzdNudLIgGYTsN3bSqq9khkwlrVv
# DATA DTNGE7YAeGt7lDuse/C2rM+EnI0xYlq2IzdQW3Da+UnI76ItJJIh+GlZh6C8LyZxwX9LHrNFbx89bEyuwN+TsjyE8w9x2avKfxAt
# DATA BBKfuW3QL3qtExWER/Yce/1z3Z5CF2J5nIZ4IxqeXT2w4GoA+sbFsqp5wmvmiBpvul31a5ALkvxo1DxNWJaakAbHTJ4LlhAgX9Ey
# DATA gPf9EE+NEYiyW7VoQfBSZkfFnfGc5dMRYOrZD0R+Z1qqXM/Iq3Ys+EIFmKm5wLoNfyy4ooiTglx1Ylk9xuhMtO49RQXe17SGKO2j
# DATA TFP9lO1/PskK5a1W5zQMp2zYXNGZE5o9v9NlRxr0pOiSYXmbLGiRsxiMmThCrOEKv5cUMCHM7SHRNXx3ffYxJXcE67RQvZ40xzy3
# DATA VsN1A+Q6I8G45mQXJEc6h2Wy/IV8kR1wqTvto+OhFA3KfFw1QL1V51ge8GGsivtVUXkV3qtCC8CvrNXMTnqU30EWzoYHVRJdqvSU
# DATA 48J5KKABvdGwPxomzcHRCDyezDgWz6TC/pPkTcwX6WDU1W8DPkNf9DJrUL2o7CUnC/mTLSyLF0vFmnOj+h0qv/aoDwkPp/BmeleB
# DATA 6vtjm2OmjQYikmouWNNshA/uE84UmBG+w+9JXG/+Zj5siX6moCjsJ6U5NUG0BhKUsw+bEOABXJSXd8pYKlE1UqXFb1Hc5X1tyKIJ
# DATA fQwHCNC3sGv6Q0L+TNkrxu+jiqwm063dS+Yn/Y7GFvsoWUUOr5ffBRoRNzuEm8PHTimoUQpwhJi95hdkKHn+9KrsGXF9VvofLco+
# DATA bA5apB/iFsuv62dyw4sJRc87w+2F99tu3O7DO5Wf4r+ol8Di6Mp83HtodkdCJqj6dvEXDgT9AspHDxHleSS9GVoZoNwD5TJuYuoG
# DATA Uf0IcFRydnBQV1YYHFVaqJ4zB69osXAnqCpDIeA03AiyUFNbp2e72I09dxEXJ8dKaz+sAJz74kVA5Ff1vbxg93mEZ/MHaCj7R8qQ
# DATA HeyY1BTMuJSLGlSwUv1GiGGf0AxjzqWVhTLeJ/GgKUbmNVoaxpomhRuJaH4fmgdApxviXerAUlw8olurFUwD9f6LXyFo2QeugqOb
# DATA kbYPpcXUpyXqY/UlM3v1TTzOjDbPtmkRJ1B0qxyxqwIOg9iGdDzGBjoB7McK2M2bwL/GZ2fpNlqdUvZlGI8BzCBZulIGBnWh5HlW
# DATA ugE/5kc4ssL7ntjygyHVW46Wl0EQN4mYkYpArvefPLiW3GtdKN1LzT+iNqYw3GEfHpfqAoBuOwEF3k+PxKLpA7cE5m8eq6JZrmA6
# DATA PNIdutPL87QGprgsWrpyAUzKMhZ+KV1eThcvaOW8wbuEziV6bBNS8xXjaLEzvBPTQxrB/qUh7MCctN2oJS9evtx89ZK3I69GG6s7
# DATA vOb+hOmqH+PmNBJVS5YMma4JyzPQ2EPB7DwUx0pFwtMTje4echfC+7a4O/LFiOvztI2fyS6Im04C+acKffFcm47t+sFA+QnKavUu
# DATA nHPqsNQbiHlq+NnJA3t1A2zaY4DQRK0WeO3kRsw8a6HxA0GbT+ioDn693c3BhSYmyFpxRJuRaCp21NbsF4A1FxmP2NY8g+HoJhmO
# DATA ppiL1lD6gxVhW3ymG4vUm66dyS+6PtEgdB4Aab54iWrkNGE1BWvs/88GpQmcTKFJwDLxgKzyNaI/Aq36ios/gxNbRRO+BC7c1ciq
# DATA 3klDjApTidpLOJsyDyuMpJsQA4Y46DAczsoNw4yGFBbMBVs+GvZg9OiM7R0exgWGZiSFwPF9hZ4i4gjtylEQb6FnNlLDD4EPAe/s
# DATA D0zIzE8hMDPkaO1EQYew0dh/10qMV47mJ+cOgPTUOncC9hkOB+hgzZe8ZnMJYNcGF2Iw6Mwf0FiE33uJdpCSIFydVBPcMEFaA752
# DATA So2g/O7L0dvZKXnfgXsl+v5YUd16ELtxyM3f/2QCJoyMqrQtMBl90X+FUfi0bP0rscg+QTODGsmrUTFQY3hHETCVlU9csEM5OeF+
# DATA J22MTbzO7jDhzwHTHq2K/VObjOZBBmbHLvnio1RsUvJRPkVliGiit4rCPilEUg4FeTtOQjhJypSugCKU122snH/r8fLCwgKZ3R+d
# DATA 1lXgOIYzkHMilnYj9QpgJpzb6A8pvrCIX8C9IEh/AwO46rz38Ev6Lu0EShsLvokIgWcELpjPqPqVlWV5t93d7426LX5wBZ6YWeDM
# DATA OjW9NOs2QzDCsUSwEJ/wFLOjvyajtgM8hhXFpblpIcR2u5xAEKU4NmbEa9jviRa7tnNAqQ145mu88U8xIQBnZv5WmqubpuIvd9HR
# DATA NAQ9zvFe7pQGJtPHeQaMcvoEgZQvB2F5/sAe3B9Fq5vrZWt+nkG8F+H0PI5+NGie6lCkrxmaHM0Uv6RAJANsZ9rg0CQVDpYdg2PG
# DATA vU2PuMFuHap+RQW+tyzXaAhPQzxTJ/eXmJb7sb9aIhUIlEbPf+dCXlsuMOxNDaOrllBqYK7bWz6QbM3FZZIIuPhVwLsXvGtj9ebt
# DATA 9Q07+m425kSj6Ab4FA1R5iU48PKyF6GeFYcvdnpHRyRanRkuliBmEZAVsGZ9iUB0JlihRxXwZoVCywsYhAe3sKi4dTFmV1FQb/Rk
# DATA wjlMYAiPR90OMLn5sNfvZ5iXlj8PCWDolxcHW+hpKVEuGRekZQI6jb1qRp32SZv9Prs9bu9ZnPcOoWWLCytXLl6+JBp0LCRofWM8
# DATA Hs+G0yXYJOmzQV3nw6zOR1rWfUAIgIh7pqe0GkFExIO4tBdUU8F05fXdw9hwY+dgwBoeiOHXOClwfZcxUCoU2kIewuATrKFRCFsx
# DATA r1XFLFdFL6p8o6DmVgY4Fnmj162b0B2tfXao7bYQogCT+3EuoGOxQYfHp/HYQvUgSJbpL42DzaDHmJtXtGMoVhhgYMU3bt+sbL+1
# DATA dusW6vJGg05UOcy30Um9Vq2C+3IHeAsYusUq1YHIp6jaFGOCLrsLqLdgQxgu6pwASYYDyjJ8ic7fwbDRzwbtXov2Qm7Ck/g0xcMG
# DATA gUjXvnjWIgSJWBEQQ5Xeag6bEIgbXloqDL+2eCW9HL/0IiMD9fEJuqnX44uLSyf7VJsEWhBjvPN30M27OzdgHvX6ki3UzucGBs+E
# DATA z80ygf2jRjsH3eFpVLkbff/7ZxaawTiqtKybN6+PvclcnjaXSwtjk40Va7JgrGnH8MapvZYupiuVZqff7mY/pDCv2sVLl5deyy5d
# DATA 2W+1movLrx3st5YPL4kny1cuXVluHSxfXFpeXrp4eHDx8uJi1lxsLl9+7bXlK4eL+8uXr7y2fAis56z7tmhgWalsvI+qcdZhi20H
# DATA v+iKAGlAQ0yB1HRX0PKT7ESsmUofAyPoWSa25FDpwiHWgNoF107T+A+GG7jFxW7BA+Py5cv0CKgb/Foo7FDxMtEAT5WDDsINVfIZ
# DATA 2tOHw+YvWyUGDpxBAkUpMaQWiUOiKDdIkPjhX0tx6EsrjgOi+ZwYuGIgi+I3MWJLhmq7DzwfmsCrdclSgH+H9xiAna4slCMh2IwL
# DATA cbUkb2gyu2TjIx++L5h9UlH3IVYXbyr+jgLrLf7rGfGKcRB1Kd81caY8n+O9MC3w58hfvcS11M/m5+ndXcnH4Nor9H4O5sQNHIET
# DATA KL35vqT6wBkeEpKz9Ty070IshzfDwH0sBrdtmEF4uYN+8u6n1MRi3/tQLMzzHWZgi3uVj3/dH2h7VUZGMB/waikdHgt5bVB/Xbp8
# DATA ZI/aw2SQ9u5fW6gtlkrpAZr2kpJTQjwqol8Wlbk4jcosLgUYiyWbseATQqYLBQRvJ8ORJDgGgdTUWjF3Y8ev5hH5EpJapVawV+hp
# DATA wa6gp7WldHExfY2PRo+LePPOzbXrd9+Ejp2MOsM2mAch6HQBuApeefGVhdoVOA1BY1IjrYn8WR21+pPYijAX7O2RG9BUwukFvVgN
# DATA PbGw/VX1qDbAMxHvVmBQa1X4V99j17Iq/TWVqsbHJZz6mVER4q471bhY7CrO64ziTTT2bGTit8ufMNf0QUDvp1+GLyaAxaKKQ01h
# DATA YNZJtbi7Z1i1ESTV2MWBkFurEG7JmWUiM76iHsOp9fI8LPPSdYuPVto0LdlzH8sTFodgHuSyCAZUxuXIe0cIr7n1Uu+omo/6MDuI
# DATA Zxhqsk+5Qa1ehXGQ3FeoGUz2Ct4+6A0yBZQZeh3m0S61F2ZtUIEHcxhaR463T0Djh2cBBY0bz0u+FCTX7Z7ESPR6hnApxVMy7OSw
# DATA V4sOeCM0vohy4dPaYrp0RdOt0OKcOx+VocBv8v/UZIaCn9GrplVl7yAshARnMmV7yaE5b63Td8A5K3z48KGsMBQFDm10yKdBsswJ
# DATA fFn6OP42IMG13m06KLiHCu4vj0ACOWDVHNxwuHKrdnHBEeY5AApOg8isEoMV1czt6laMOgtVUME/FGi/JEICjcajUxqLR6d+cwls
# DATA vBZJPXrce9jNWkZL0fgqJ6s0o86NzZAmc3p30Ml9POWJaH/nkr7MDCln1pc3Kc01mYXsJ9R3j4eetImsCnYATuHuqN3idTgSP1P4
# DATA ZyUplZz4jWDmNklZJwo7obyMVn9NnK66bTAgS4gE+qqTktmylZSoyDrZSpxSlgWlVHC0TLdT1EIj4QOG7U0CAnNAQ020ewUvauIu
# DATA A55Goj2++XXUOAAjnwPKUEJ5GWCf/O27Ow0LehMuttZurtMvxJs0ESPhtwSCjEvoXsABmWc2Kqcod3N9a+3GjrzyUDXLIVhMuKnh
# DATA ecWVhaZrg0FLGAOUxxriGABRpuEABttZAHKZ8KcW8rgA01g406DhFso12ejwNd+T62WyABh+cOfKBCDNe+dwlvKSQ0qZTcZDBeOu
# DATA gzFRKg1mARK4TBDmhmhPhAafGQF6kP1sBKEeLmBt2YGJHSuvICvNmHd8nJkLcDxXHFwqQZ+DkZrtaduTIMol9LQaQb2fZL+oJH1V
# DATA zJsqSgiWVmhHMLmf6W35G05wyc6bX6Hv1fvBUDErITvlnsJIDZVFvS9YJmuaZf7H5uEQjtRmp9N76HotcGN7nRYwtA+d2aUaSpaM
# DATA nmB1JRM6FkZH1ODk2p1OC43i4nUKaHwFUDseTh3L5/+3cqMR48SI+jOMojFwKJuKU4XyXhLE7IE4P8UJkLWS3eSEtgP4IEF0Fl9u
# DATA 90aDA/PGzQx8J3FfGne33o05SRE6qnO+jNv4ObET0ANMjnyDWoET0FAtoh96CvjaGH3Ye4Me5B1O4v12t8UyH1qAe3nK487tWbu9
# DATA sXrj7vZOY+vOHdyLaM5TTLtorTYVo9xAlUOXYtSW6yx18hE7nZmZdLE9TLB0z9haTk8xlFD204zok/dA89l7kCX8AlX/vegOuKpD
# DATA FsDh8SDLdL7wSr/T7HYzxgCVM3rSPI32MwB0ylpptIapBSV0P1eIJTHerbnf7mDAMWN5EyovchMk44m9j3p0YNEQq2PY4x3XzmWa
# DATA cZ02jOboL82QEswlJodafgyxR/wNOzFxErpZiq7DTCBXrYfe35eqpDGbsgIAmEd3ZVh7+u7ynumaHEglEIp+l5/aXdqT6wcZDcFe
# DATA 7Kw1iHG5s7W+tj1jfTluU+kPQVUvOhLkIOs0OTUwFdc7IJXPGsMebSiZ7cnMQQbnl/tiO2/M9C4ebZbTn8LL5lbB3IJ/kLyB8P45
# DATA utYsUUSYHT9lJpJEiRg3RGW3WTnEbJLLSxBMZdcG8Yxcl3V7EY/h8Azsyona8+fC38V4pdatsYqI0Ht0IETeMRHZx+QYgw7OxZHU
# DATA tqZ7g7bvbbYDAHN/XSxWyDkK1zea/dVWi3/dHPQwoG9z0H4gJHJwF9mzTjTn/NRJM9D3zq/L2UyCzpgHjeSbatEZYro2+yUhRvWz
# DATA AS4+GDpw12w/EjWvCsmAUyA1MV9d4rCygK/pERqVuUWcNTbeCEwCtIYOHG4X/NGHDV4ZR00gzYnsMdNJWVFdVR+9J1g3rWsdz04J
# DATA zE/gUBZ/o3Lub4j6OTH1tLETK9Sg5MUFg/56Pn+iK6gpXg7Yt/Au07B2BRq2GmrhQMJiZVsc0AJDogRDWxws6Ot7MR+0cW0A1Imz
# DATA lgDCkbiEsrppHVjtnM5pHN6mnltJMY1q3HrSZvfgOIDN7ufIDMJbO5kyX3zI2Pnkcoc2ZtullA0ayTkFytLsuVTNzHA0xE4mOfzI
# DATA 1P5CeK+VLk5lRCSvQg9b6pm8CSPwjZBOTNKqOFOn3yZTy0HvB50mCYABSdPIOCcV++arhuSQtDRrXfICIzBzk1kCiQTEoRs3YbFQ
# DATA vnaMl8Rfpt7FKJoOKKYdsq2CiFXFeZvNjkhN11UZX+Cvc4WHqhXFHI6h22CRWxR1j0mupB5ZmY4sWcTDDFDjSi+XpmgRJF8N5/Sj
# DATA YUInuc0+qpm2gxOYs0YsLpwVvMGx6/htCofkdtgYM4pz4+/zymexyxIxzQIYE09BlrSsOAga36uFecPE3Ft6McqtSuXs3cvQfvzI
# DATA MUgoQHg7/RS9Yt2TUuSkZCVF9W0HhiIJjcUrzoskyaI/Do2AASMeWupWnRihy85gJPZJCCfrG0LupRigMGZhoQqkIODkc2b6AlRJ
# DATA UTM6TXktzXkijlyjtQLUO2+x6n0SWLalYvgbQ0kW2I2YWg0ZZ1nXXniPTxw3cHp68b44tp5IyHYjRy9CqroDRUeCSoQLebI/gvEk
# DATA Xlr8j4bPaVpJozLXI9MmlcRhKQPqMK0O6XH2iF3OxSpCVeCkrLZTTGnQEL4PP0tokuu3rby2mrSWFVseJrC+ghCztZPwvhsgcxMO
# DATA PFhMkhbXTTpnT37w8CkoDQ6Y8gSyrOiylVPotiJvDCUDg2H0tOBANsG/rHNZmobOiKzUIqlrkjSZ5oUpIvgv0RqqcY8N0g5LYVfO
# DATA 3J6uWFUk50/XYVQ9tkCYoC7BlIq9nQM4XivbhnW40xysdw97cMKBi0jK1wZcUgMNSZkQQ7NhE3xtEjAPlSPIPSLkXxM9qTdsgnJN
# DATA NKQ5FM3gEqJ1DY1NLWtp7J8OccQWYOqgyhR8pW30Ub4ZvR4tLiytzM8v4brAz4hbl6J5eT9EAqCPrOPilkTy4xhYmbVyVI/lzcMs
# DATA wlAG44jgN9LClkMqD2iIhi0CXHeAEH9UOEDYIX88ZUGXYUNvF0EZdMWqpPPRo+6o0+sefTcflpUXfTzvNwd5VvhtTvuEhTjJvDhd
# DATA KMGXkN9ReYw6Tj1dJ+2jgeTJSIxCs/vB0JCkGvwl8G3JmidltRVgdho4nfUltUCWy5S9kR8sLoj/uI2vvvrqdRiYiHDsSffa6R21
# DATA D8Qqw8VC0m/0cNBGxIR2d9jDhYPxlxAR+gAaLZqRpaKyOYvbRMHLPGrlJjlAWlmPFuZU5hS5B3tilyfwq7f/07rsHjnNDN6Lsadt
# DATA sUfr7ibGSF8eFkd9maFjMehg3MdE46AtF+rRopOoY4DiC2kEsYoUZXDSefl5UqGW182Bhu3qvy2k1Oa+kGNHw4xE1ThNY8x0CdUW
# DATA GTDudnGjdv1djXhgKj8nNiMOghZyK9o5CcmSMVG3CYQlUgMmbvHiLk1olVrE3RDBgXr81nD9lF+KwD3NW68bqziq0JopaoFB5jyq
# DATA pjZShAFmdjMsqU+etj/ttbswnsk8KU9Dw2gKbo72NigoTSTJlA5RUACx1FpBacweMp68IKqsMYST0E7vdhUTrzk1mbHPpkTcygCy
# DATA hzkIJ/ehTbhDF3qXFxYg4Bl41JxDmhEupNG7T4lgZtPqEZ0Qe9LoVNH0pfS5v6QdcNwej4btDgAY32+M8uZRJmczPQT70Q+sFXoh
# DATA urRSdPwaYBNidxwetg8gdUcEFSORFWzWCaFYOhvapPtB+VOeynwc4H6lVvm9oXcYCPgcC1JmYRNvnoj9r7Ht5H/fi9YeHXRGORaG
# DATA NFuwgfqD7AGMdNQakdeB3Ps5oRUAJyoPEHIBCqXugiaXrZnFsyB+tB8jcSd8ntrExXhwLBZAgvNv7An07fmbaKG3uLhIppSF3qWF
# DATA AC4xGe6ItS9aejpRmSod3m/7HUjRY1iLmkJGbIOFhl8rR5cuXly+VJy5CugN1jItbVdgJh+KERsORl2YjVZBNi4a0RSmJkvwQ+Fy
# DATA elgqdTQyFZTl+g7F+jhOAo/z9DA/7R4kspwYxG5PYngpzAdxgik3hf5piOsx9Mdy2Vi0V/wmV08DiK0fG3pndIoAIZQ3CohPKcZ+
# DATA sEtoEPp0E9cjVA6mc4DvrJtP1zfX8H42GLj3mftpn2DMNJikm2BWQrTTQbIIoU2y+P12p2MUTxUWmkJuovsoGcokpADlIYooA6GF
# DATA 4OLhuk7gJ2100rKlJzEwWdbwD2x9scpgCY4GrjqKm8QPQ7iy2FVjmTjIqJjmzXjcajePuj2x1Q9ywhmThcWnaHMtXlq+slJKOb9s
# DATA PBoeVq5ABAA0JRfsYyakQEsV5lTiflH5BMtykPA0MdKb6qAFopUQt3CjN+oQZ3UoBF9ilYFYII9n9kHrG50nVtIAHEYjFZrm2+iT
# DATA M6LXxDeaXRQ6xKHTOcWNZZw9V5Wzg7FFBFHHaM+WxJzBtvjSklrooHXqZILabNIN3inS9RH8eo1esu4NPtoxFysu7gPQtZlrwwDr
# DATA 7fdg1YTPtoKVZT7y5pBITd5t9vPjnrkpUEsq2j/q1m38Y4LHpkL1Ahplwq8MHVVGMDHs96LViHEM5LI4ad4X8iIdmACggJn1iHXD
# DATA dI/tjFbRz0aCXRJ1HWTtPrjPcH0HveMMlYWyb2m0JcYOQrai+1nWJ1Y5MPOd5qn4V5Dh3giR0aknhH+HCmbAgDaJq8bGkx2Vuru9
# DATA vTL5dzITNitctNxculEWVJ9qDBMLBcbHfkWG+m29xehybssi0x2UdeUw1KZJbmvU7SIP5BnP/qAQShVYKSZgLFQ/f2PZCRlTxFDH
# DATA Ivo7614/LELqoE6Y6X8doyjrYI3CqAzdU7ZCuPTyAONNZqO1W9crpi6Xtfcv50QC1Tu27+lZyk0rqzPGjycp+GM9EgGZQEkBhjOa
# DATA mQGlaKfafIYYYnhhV+oixSrHIaebtlrcZskneitpxS8MPitkC9xqqL69oDdB4aj+GeGaP55h+LQexxtEw8kXhqnFyeMMomntM49H
# DATA s5XUUEMhAPv3GJg1zrXI3G31hZiOEhUIFKN2fox0MGru50DtOtlREzMwgqe9XZleznigEWtVBRgBOEzFT5TSmGXJ02gjg8yc+UP0
# DATA 5UFqKYR9cPFw5a0Jp76yy2NHidMwjGqhx4VerP/iQ9BbRvlnwck1bDqcGhZgu75Gexmjz2EOPUSIfH8KcG1Ygyd3ESqjwJdK6iPn
# DATA eQ0Njjq9/SSej0vOigVdHnBYAOvbodzjniM2owR7qcsT+US5fdiAwqVJAzkR/hvBMf+sUpmDM8QTf1yfhTbNBJWi0mpAp1WGdaOH
# DATA rIIjCbVIw4jqW9MUYCh6Czv8xwlmPloRT1589OJX0kwYzOsOawwXBTpL2wTZGQDskCOLe5MlR2GidA6eRcqnIERjJ1BvNN1aZBoN
# DATA /tP8mUpl5CwNR+UBsd0J/pKhsZxbI8UTxbIPyrBA4FWC71h7hng6kKVg4zAYqgEICsqVdm+UQ7uM24KSgVrl1NtRlAkc/BV0zaZP
# DATA Aj0P64jp2Yyud5xynBNS0BU3Wdwiw6SttMOE5E5ZArsJlC6A/ZesxaWVMQoUUOXkje6chIiOK+kewsMREBzl0RPk9SvyGgXL9ydM
# DATA WCVMnNg9n8Itv6nmYGA0FQamIkJUVTyrPho0EfwmcLsi8z6MSSaUs0bjQwkHceHuj7qtDuCSzewaabbqlelLvwoqERrSwhH9nTMs
# DATA T+WgfEMw4sTOPpOJI59Q3hTjlAIXDvQlgAG1+bznjxFRGKr5Jd6T02Dg8AHwHVb0BJzSdG5YRjF+YuOYWw0MLzC5Q3kpGXRY7Br4
# DATA 1aAl6pQj9njiUP3LTBljrLH5rQJfF51GNGZIyU70lw8jcxGqhCq9HBlsAqU2U3eBWIn6OMGnIUfShjx1hmIaXJWjfu8hyH29PIcA
# DATA JWCtDpoDMkt0s4dGZSQkGE6X0eZovyNYMGR5Hh73xBekuClNh83uacS6F4g6SA2NDtXSJrhMA8AVWF/ARcaFazIWyNVrZsI7VwwX
# DATA CPM1jtIxPohpdersXo3RWTXUbOJP9p0H3QVkbcjMHPaG1hnjXVHLJYYfdYPwvTJc3Wls3byzcevH0Xt0JTl3dWPjzht3bt268669
# DATA JIch4qvUpvqTTiJCV4livEk6LfNN0negzrchJH0hPSd86DDAbs2TJP+i8CA2mPc7vdMTigjEOjmUb4Ise9Ic3EfBP96SFUf/7/u/
# DATA R0ZE5qnVPv2w1yS7JjbYvS6DizD8h4wP1RKfkUWs2GlWZROzTcoqX6aZrEx+ihxh7Nmg+D+SGo0z0sVphsfSuQw5IbjhEi1arb7/
# DATA HZ3DOLgEOluI8pSnzRbhYtAG0ZvIME1T9kg9b1UspIHIE+sZg6mEsnn4Xw29yeihkL8B/apw8sXKev7P6HoGs03I0R+QC5ofCgqF
# DATA /5dYAYCf+ksp3Rini3zP/L6bzAXBBzgZCHvR1cSt+d04wrc9gmQ2Q4Iz7O2FahXHgZ1t9BkkNP8CUWV1wOHkjxEZUwNa2rOyN6n7
# DATA RjgzjucFsIVEZugXyDPIuZM66mtUW3GHK2ofPb3qYCvjQQTzJaXEcL7olK0oxtdhBPBF3MHslwgAxcbJlkYS0BlPSVHqK0wy9T4p
# DATA fCSK22P/u4D29lQQ8DyqdJoemgi7uv9ZFPwEuATxcX4F+1KOtL8kIpZD4xC3HIJDEfKNQ4ie4HL6mlL/yqS/z1L/gzGtRY1DrN7B
# DATA FPZcKaWYeaxXNPkrwp6QuFolvy//F6LEf40Axh858QfoBSuq9CskQCG/NmjkU1qWbiyDWJx+PYPsSIg7ID+EO027FapAX9uDVnDT
# DATA iZsRqY9lxHnUxxgrtDUyrYetNRIzWtGoHeGNvxeI5dKIXOUAhJ1CLqv0m3n+sDdopcNHCGhmYOyUJRxOmRBsyjyKZRbm4AcA0dhx
# DATA XzZxI58fX0RUu0O6Ndqh2h6RxHqMoAdiupjfYKN9yY6oBoouP0zia6EixUmqlIEmrt09qrMJrWS5oSJhdnUrlBkA9QxCOjCTmsIG
# DATA f2P91to2jLDH7OruGodLwDqCRnc0U9tdJmMtj4Z9rKiPwjwJdgC9exIcdPSXvScF8Xa3lT2acua8+KgMVOcXkXZJV2QLQdNDhDyO
# DATA 98x8ZLyGcXkSYoEEHbQsQkLMaGl3XL3hwJ1a1wLZFxxlAkaDwtuGCCOthfqBmnzHcoifySgOBxUX9IojMuFQAUG3WkKzqKuw2Loi
# DATA WBqx18U4P0aYzccW76YXBTIzBfWW7EkuTMuGx6k8y7FmYsYsRH79DSPnjDzPKQB/z+XDpreumCfyBxSG41/tVQRH2swjwWB2jhru
# DATA CD27nc6Z5PB2gdcRUpCjbFqL/0jHM675fwoArtaYkTnKZloTk9eFgezqDIz3gVkXh7tAvE8E1gp9zOH49E7nHazZNe/srHpgSeJo
# DATA TlmolSl7d2vLS/bJMnUP+zFZNP/B7cwTTCti1JUACa14WqXGAvD6cY7pnmW9h6eVVnqozpm2uu514SY3umiAnFaRdzV5uD+TBss9
# DATA Kz7kJBvvo3YKuxbhS09lep/nz3yeUX7lB36Nr1fJqMXYnpX5KrPRsE4xwMfmLYMphZ4/K4M2Sunu6K1nzz8jzT5JTU+DWjm/scAI
# DATA 8Xj82wz8KOHS8uqXQvwkxpNyZyKihxr2x/QRGMpPuOSXKg7VynPhs7l/NASOpyzBPBFt+xRznkDHKW0IixAoiehRYoFQ2vAF2y+1
# DATA m0HtnWATJPjAi1+kOsMu0gFQGyo+xUizxTyMpBVh7gUXpuZeSJWDmJi8a9Fhe4DOokf4O13lZNSb+ERpgsSOrTcaggdvNErGmyCi
# DATA N2T+6iTu9bOBDDM6OO6BXqTOAIoAgoy8MCgLewwKPxw0uznkZ0QMP+BxKsxu4zvmb0L4gzTKEEggc6U2B8hWo8tIhQPWKybEFIEQ
# DATA I4IS/D4iGGIibjGm28iPK7SVOOlq+/DUuGGRLMDx824yCLp3nxtPTRv1j2SyPsD+bA8rRqZXSFACWnXjlgRRrhgZJcFYZXhN4AdZ
# DATA derclq5Ypo/FgF15VE003PChCjfAHKyCx9z48EPZD3pqDcYQIATVXGpQHD3vMlkiqRilM0RwlVUqMl73alEBGVBZWEC6IE38jJYZ
# DATA zeXs8OLF39AH0cSvKJy24saeIEBi4XOa+OLnvLAoS87EtgAIfD6hpgE7OEEQ5OAor4NSfWLfxEqb1DAKT9WzUVjS2NMVK1q7oLze
# DATA N2wtq8dTWoqrULxWQfwV8WITrWr1GBd1gxJrTvwk4sT2/vI6AF+yckKoMnrZFaVf2zO6qMvM+BXOgKEqwExwVye+x2CZ3quURW7S
# DATA Z4lS2lNS+C23esw2NJkoBEj1jJNvvUq7bbZW2hyt1+TFhalbHw81Pcsyr2Ass+Za80tPp8/tuUYaEroUP5VpyEumpzyXxT9Q2kih
# DATA DFep4gM03CIR+AKnB3yJkDqdWGKF8uEkgzVek6HBbJXCmwAbCLFymOO15KiEjNeUEcsF9cVPrUOTAa7VzxEsgZLccOdQxlbGI2GS
# DATA pBFbgs0y/DlKTiJNzLop86mbDCzJLkmMgDIqBXlsIGCa3SHUZDSUS530U/DZkgC84Uk0mDg9ieAcTc7M+CRxJ3NylXzU1+xxkEZG
# DATA t65y5M35DC02WI2av7S8Gl0k+jDIjNs0d74NUxYkbAYVGeA5zIbEhXhfGnRKkILVW7dshC7LjCizeKFASvgb5uO+BhxDJ3grobcc
# DATA ONguMGTUXp1Lk9sfzMdhxfRbjVBwz7oXQXB8ykDWAgguTEEGvZvUyxZhqDEuwmyjCQ4OocxmM1IDexKtseM9eSpWBEZecCnaXd1e
# DATA PHlxmnKHHl660YCHGcVDpBqpYmJ9rnBwrsXOIBpF8FvMnTUEt0Hv840SE1uniTMOrVFEen9CAyZ3MyTwGGdKICjjnERjouhkiN9c
# DATA zIzkkMXsbp9nEm1Z0UjumIuPDRv8oMFHch46BH2qiRf8ij4dp6ew0TXJ6Vbkgm/QWk9Ks3QqJJsba7QQ0ntiF/U6PN/B44jg5l6B
# DATA Bw1+YJ3IEya1aIwnN8KV+k2bDokLVjPOQwcC4rlLY6TnR9EGNkkCsV2I5sHVzbby8A5/Tnm0Mjoiaa3LjrVI0xn9mo65sV/lpein
# DATA P9MNQWm2FCBgLHc2QgvIBJS2SIbntD6pa+VoWg8cN1xyRW53+6OhhV6Dfj81bfIE4Y9cYGuWtyE+DPOUFJemiesE6ouRGEY2qaJl
# DATA NklNZKW2xlIzraCZtuzEz/HunW25uiLHtG1aqNTy9y01wMq3gUWNZuBklI0tyO2aYlUHBMEpA2VrMI25wPsNun8ukqIUtrVJq0eW
# DATA SqZxC0aGmyAZlSkFYHFP6aunJZ3cQi7d4NKTWurTELzgN6c0S2u1XS6sDHkWEA1JFgktzfOOIKczc9usjmu8lIe1XPleppmJtCEo
# DATA JQek96vhBDAgAImOXw27vwHvr2x4xmdNROu92YTlwmNR2RYmLhHauaJYMmlnKr6XchjRBYG7+2MLiqgp68VXXNVcKUNZdPy8QuFP
# DATA Wk0snacB0p4xYxtkDthvuxlT58r61tQpU8RzBp3B1E8j0w+fLHZ0pihMlZpE8StGiqGJbeCEVnoOpjFs7RPMfJufajwA8TslH64u
# DATA yA/JgpHBoYH0tdEw9hhH9Ja8OlXSIxsTtEp52iY4GBhBNbNAI0Mw9BfoSIlpdP1YOdWQlN0P8CLpl2WmP2uxqdd0Uyk01Ub2uWo8
# DATA VyFoFy+65FCUsXz98KJBdDHxyYGdfUqR4lD+KK3K17D9U5YI2UD900WSZXyezHTcqrR15lEykbxRjjWjP1bBIhIQSFoceGB+xs5f
# DATA XyZYVPXRbs98Fhjc4ESYN62sX67+9y85oewq1gBobRNCkCkx3JRqZjiFr77cGSjt5RbD7KX18ZiPmdkSqURU9q8K5keJPTX28z9q
# DATA n2l0lOTs2eAY+WxyHgYPVFzRh2mSSlzztJ6cMjREPLyyZo5R64VgclH5FiytGmU519TfL0VbUGVybID3bmI+KoU0trWo3RcjDNaA
# DATA tN1XXK3S8MBSax8MTeSCokFCNNQ5N/jEU3PLqvcKwI7xxTKmffFzvRSFobjMhdgfD0jb/QCkbApNmYRkTTUYISzFohx6fZzDBuXk
# DATA W5S2sJqj8InJZFgzaOjYnzK2nZvoPMGMgVxu1eOgjUqmc8Nzc+K7DVxKjQZ2v9GARdpo8ABYsWPkEzRnQDb5oECA3YSYPrVJTIfc
# DATA 4//64ldi835C8RcFDmZToxHwc4K+YEJmYGcI8MCAXEIAo+3TfJidrFEydLMTyTuwKrD15ejt7JR/AVQ5/7yzzT8QLeZvt+9s3EQ4
# DATA KLxbMuMi11E1g6mf2t2Dzqgl0fgwn1Nei7qI/oD9jwbZTwn8huLBMDR01OlE8IH0Ox6+NHr+Bx01+uJjgo5hKA8VvFK20WQ+oqhb
# DATA gy5THIud9OzFR4B6dq7Z+G//9d9/0v8EIdrvAHMhKE3aP/1OvgHYFpdWVvCv+M/9u3BpeVn9xvuLiwuLK/8tWvhrDMAIwmDE5/+T
# DATA zv+rr74KtEYcIGSAlwG6GBAr8+uRXrIN0J+DrJM1cwArozjwxXQpfW0pnZvbOQZPe7MgpsqMhsfiKEVQSA7jQijf9hGkFTnOOn2M
# DATA FjsGCgtwo+Jpb3R0PIeFlMwV7dzYrBAW8mHWBKwxNH5DJLtuIyiW4e5x80EmWpdB/AfYmlupaFs2wCD5luA69oHbALy8bk85EByY
# DATA 5ygCLz/KDkaE3wH4d8B0ExbpHOBhTzu1PRIb70zrz7E4t81Gx38lomxF0R38NP932P+XL11cdPf/0sLyf+3/v8Z/8SjPWAaJr87N
# DATA iY2QD6OzaHPQzk+aNzpt1EnQVTTGsCPc1kn8wz7erB5gmbh0ld/96cOhWQw4tofZPllhSuoL2zfubGKCszuYTBPxmP8+S3YpOVmO
# DATA O6cmUf1dr+28BtCNgn/n0AmZ08yLXOHneY09yosLgDQkqtmDFh6OugSwM8hGOZyOyaD3sMSp2GTq797D6G/+Bv6knKnOQjQwP4Sx
# DATA KbEorVVd8Fr2qC8GaHWIr3aB7Xzvvch68Dpm470JUk2p5L2fHwi5KU8FXT0CiABRCY2pvPPee5bYMtM7F6JF2Ssuykx0bseX1SgP
# DATA jtUorgnY69ME347qrwerwuuSGOnx3FwTMDAiNeJCkn7QBnEtodVVxoQyMh2rnANQbL5S/cnuQuW1ZuVw7+zKuKJ+r4wrK+piWTy4
# DATA 8lpzf8+6I38vLo2/X02HWT5M4Csw/pB1xRg4yHbSO5TJYF8hRSCkX4mhMN2WY/eDaHmpBCjAYmXAvDFE63oXdRvynKIDRrzXEpum
# DATA 3YTMcFclJqZYN5xnfOJKMstL/1MQPMHNL6JhS5v99g7suDwF5Lq73fbPRkI0jh7COVgT2xv7O47G/PFqNdrK8pH4NiY7jJp4YFdQ
# DATA bJXIeWXpTgOfwzV6KrOtQf4I6E4PEEcH2YPeAZ+jh9GgfXQ8zFM1barBYpm9ovaXvFuSM4yD7w4lu+5FSEuig+Nm9yhrXZUGXeQG
# DATA VN4mCxaBPOqpq5QoqCOmE2qv6xEUE1owhIiIDsMHtKhmtJDWJsxZOZK7tqY3LfyTdnsPE4jtWVyI5qPlSxfFv1cureA5B96wuDVq
# DATA 0W6aprSBOKzOmpsdYKF6nVZ0NGiK7pAIe9AbiJ73e5D/BHIRA1biSLBNYh4QHVxhKqZiboGlkLX1KIlyE1ZP80BBKyJ+tDXJwIO1
# DATA cZ0Oaaqxj8wGhSZU/p6JeBjjSDNRMPpSr0Nr9wzGfFzGmTjj0TMGbzy2ppmJtTiSUuA4kzOeMnHmDWDaakh4AZmoA6GFq5vrRpRZ
# DATA uykm8zZYZg47vd4ACSgthdYqpmwCnG9MlL2Ik6leFM0poPDXojPApWyCpr8GQO7ZOBILShT0viRf9j80LkXjsuECC0SoLPZ0s3PU
# DATA Exv2+ET05K1t8D3BNTSByL7RG6wTWQqS27LOa29SXu+m3FAHnWb7JL9qQpSLZtFdQPoVs0D+DboK/akz1XzYDtyBPdEBsRUOACZO
# DATA VFWdj1ajVvvwkBCQ0faASLeC5NwXK16TVUjYlAsyBntRLuE0mq9GY8s6xm0TS5d+oRGeznJYC/CAjwB+jnSzbp4DxgmI++vbPJWM
# DATA j1r7RdP/iTvHJP2S8kNdNbM3aseY42IxPiWVbss7nI161Bmtaxv7O3HK+Y6rlRqA7GNKaVYxq1prJKZGEGkJ2d0cHD2gHNV1QPiX
# DATA 40PjQrUDXKLYN4INObMXZWAke8RZAt7+CFJEJMTzXkupqndIi3wtJXb3Wpr3OyDXpTGgVEfXrkHSr9fr0WXY4576XHCx/SHkeYb1
# DATA mCjeGPG1mv1+Fc0T1MW8KhlrfqnSP4pLKbVm86iUnAV9QkUnugQwuI0Ls6bGSRyE6c3VndXrq9trjbtbt8pCwn9Ui5bKU+rZIdDu
# DATA 2+2O4I1rgvQ0FgBqud3qZM6jZXrk1TcGqpQfHGcnTeq5+HpS1KxSmmeABrzZHDTFkiJIA3xXTK0Y3hhjaQ+AptlfAgoKScDEahfc
# DATA QABqBD9tyjMJz7W5VCWNsYHbXA7kJjsnCYanDWSm/ffE6ACLBKwIkbfI7Ffsb4hSwvcmEWJznLTDwvbd69s3ttY3d9bvbDR27ry9
# DATA ttG4e3f9pl18dXOTnRrKXlKECdVtrd0VTcZKtbI4BY4iIY5L7CMnmwPZNegphy8br+KQyg2I20xQ1zSjoSyCPX7+GdxCDEXwN1A4
# DATA FL80kGfQ+PgFZnPWyA4eSkVYw/7b579H+2UYn9HFFEox5kqO3aP28AY6BESL4lgyespYfdxXJsTfR2c73E4JSTu0w+Fo71EasjO9
# DATA BMqh1VCWcvL46txfQf/T0Lv/W1UFT9b/LF68tOLqf5eXLv+X/uevpf/dRD5Kz730CMZMMKBmFfsWJQpPfWJJWVlLSGCYLpAtZkAp
# DATA L63IK1AEyd+9fA6x2sHvqdPelyY28LiQRQaZ/AWmUvVbpeyQd4bZSR/kO6pwNBBH0j6FPMpawb0FDus5VTVFMDDQArmfoecvemeT
# DATA BvewNQsAqMT71Ncb12/dufF2SWdABJzPFqU/bEH0Pae9ohyIho2WENMRFRTw0um5k0zJQAWEQul2Y317a+3NxMTctkC4ZaZRSKET
# DATA yimjDa9JvL7xzuqt9Zt8qgBShY1C5YDREviY/BCwxQx6f7aAQyUO8EzcTUrjICr4wuXLpWkt0i1p3IbT6vpaY3Nr/Z3VnTULuh6P
# DATA Jh5QnTLoopsySDkXzllO7zTz+K+VsQrv8BIJFrZSwRjuFfgU3TpwKjrqBX8ipkyCzHlByzX1XCm50XIZk28SgexK2V/5AxU2V5eU
# DATA LaaQQs7HwD2Q19CJpYWVKxi2e+8epj8yy0IAZW/QSg5KoA9bhlt8Kbj0xaXLFDlovlWaZTgoshe5KSzNXjRmciwM7uOGgESAMcW+
# DATA E4kcTEJPciGcUKJ0EdjMbDU8msnZ/Dw7csiIU4z+8KOKx97O1dXJ3OnnT1cTHi1BeVZvybHaWH1ndf3W6nVrG8vgZgqYNb+6QU+2
# DATA syEocHLz+xtORLRbmwLyR/JgAjaqz0HX4R6TiCQ+7uWokN8ftFsYxh93wbWyZKH04zdIIeq2Vtwlh11ILwG7GhJluyMt2xfKchPv
# DATA rlb+rln5e0Cd1z8baWVP0C+xUMcxKfbONegcdV4w+Hp5RjEEYteqiMyuMCIVKCcvUXRIkxem858aDJ4g4Pc372yhCzMBMCjHVNML
# DATA y/i++glZTrAd5j6m4FiMFec2ykdYlzhPRRXyVNWkQW5D8SRFyc2cb1EZAvlgaLoiM1AUlgKOgbgH11I3J68llqe8/tkoo8xFcHE4
# DATA aB4h86EKiyNXfRUxrOlr+BAOf0EbFl6G5Ngde6Uu+6KisHm1Tar7rZ2dzW2ueWvtv99d31q7GVunjtLZDvSyLsuqBaXf3LpzfQ3I
# DATA mGCzSG8hUzwLYWJ1NDzuDVgmrUXxdSFQCzKD4G2u+Pfu6jtrjdXNdTpphHiBzuLBUmokGDD0XQAMVSuYFFPcit34RxUhvTxsDlpZ
# DATA C36hS1ws9lO6IP5vMb4aLrk56AlqvRepUQVpydFawlJHBg2+R31v7uOMooS+Cr9vELhYByLNyyozY04aVIArIAEN30vxXyh3BbSq
# DATA QiKXqiFWraFyPc+Ufu0wA8IxZYwY4FmQT+4owM2TN3ctRtFXLErQRTc7NWoGXZAWDg1b8sNp7760J/H6ofiY5gE0gPQKoHYFJq++
# DATA APAko+79vL67Bw+ADFOzE+oOPkWLjKx+v9c6FYMJr1+o42M2ZV1tHyZw9/WVecxAA/+UzqxBuxpol6xYtGxMbUn7kDL0+ggUtinw
# DATA 5wneF8LwWA0zut7V0eOO8lJzcfH0QPDBVFEpHfZIr4XcnGDm9HCRH+x770lNLV6/Uq/HPbQso6WOCqVqSp3S6oHxWnDojS7OqT1r
# DATA VyEejCV2f3R20BF7UC4+XI/Q9/Fcgos7KdVfV4tZGrvrNG1I2avNfrtKxvCqMoaXroqOJ9x+eVe6uUIPWDVdCnRA4cRclZ9lA7j/
# DATA 1SJTufGuqD6vrw4GzdO0neNfRiPIS9ekYZ3/pvxXvCsa/4r9EtRTCjXX/KR4DcrtLuxdI434zC2uxhcwTDO7u7V+QwZayMpYuy4I
# DATA TikpKZWVmBdXX2Xoksjf04B2UWjijwE8UGmnoNTX5NZJ8PCf0t2gZgoPh3IkyiAgIWREoTxMpAvTH0DcdBOhFdM9ObovMWSu2qq+
# DATA eBWoDPovocggCuxnCUd5aDmABRg+dARdoTDssnSwYpaoWILyhQz+hilh4K1Jh+Xm6ptrjfXb8K/PT6FoLUX/dCcDwb45OL0pw2YS
# DATA AhiB9LAykyGuCOxyhUTww15HEGgro4EM36JHJQ4LlyoxiDjTDWbGjFSgCDgfB86Dusk+kY40cP5iKUuNGmLZE54JK/HTyzDuXkIS
# DATA tIUFKi+WRUj8d7ls/mmw/lSQ69a5O0PJjnBx6QykewivlR1gAmeI9qsw8Du6nHcflNTK3IUq9yTUHxSHf5FVcjBivKgEgrXo5ahC
# DATA sHoiBBoxsYNEdURLK6XZGs/o8pUKAWdWKn0hfaCokzGwpgmAR60oBvwoGgO8LyYUF1isB4G3XHAspN+9cqs3HfCNrLjb6qfraF+0
# DATA ZWHVr964sba93XhD7FhgbykrI8rpRHZAT6hRazA3ShHx4S8KkrVFZ614X9DjrAU69gcg0csxIe3j1Sg/bg7I+yOiBDGCAp0aWW+B
# DATA +hlO/ZQiCySIOZ0bMwwnxTnnbPgoDhwQzHdo88c1o2dxYN+LAtjh8ZzM9QJ16UYBycE8X3kio8uoGSZ6Mr7L/SYIK4l9EayoNzwG
# DATA OPyCeuyMVyzLlyN8SSfVMQcmhZogG4EU8l9RaVTlWFmAHNgKBscj+JKzGKdKDMbZeCxPEOpQzUlbuhub0DQgMJzNz0tSLDEJTFmZ
# DATA M1XKVD7qVdA0zM/T9I0DwrIxdBrZzqyY4DrOYnSYEk2XCzqGvotr+DMuR96yKfOa0UelKzeKe2ar+XmDUsZN34LivJR6iNsQ3nx3
# DATA Y/vuJqgHlKzpa4IgT5IJFKZA8MoWAh7GDoaUPWUNxC1fNZeFH3xGyZDgaCDumXoKWh3UFMrtj3C1+gAHRFdLywMNMvVM6lAyvigf
# DATA 7kJInPyyPqzovtWAV+oO/ZlxuG/c2Xjj1vqNncAwm6OLUX9n4mwbgqKjI9YKZcmmz9fkO8a4N4fDJlAvgKTwVwainMcy3aCdn9gY
# DATA B1kJD4HdM/nQb+d4UlCf0TBwoE2gZhT0xLt5sjuvvwmDXCp5u1l1AUPnuLTlMIJwN0Qf9qwsZ0jwE3xSlj6AHEVZm7Opl1qclLCK
# DATA V6ZBW8RcQAJLtFel+5dW2HKA7+3GFOkAqcwciwLh95P3ISrN+AWiCXsFvCK1Cb5Zli/g3t7zquOMqX81/3+OkP3Ww4Am23+XllYu
# DATA rzj236WV//L//6vZf7dPuwdC9u6CsRCCU8jTxvY87g3aR21MZts0s8qQC56Gvkf+Chk+zOXzaGhYd/kOZyWVxtjDg+6wIy8AUlG8
# DATA IS9V5PS3akMGgf9lrMVvr/0YFJTbd683Nu9eF4S+cfPO7dX1jXhudXt7/c2N22sbOxj5gIwIpIYZxD9JrtXI3WM3ujfcu1C65r2O
# DATA D+br6fz3Y6Bj6W2w6B10mnke3cTtSEeNPnVUUgAxLkQQu73BCTgjMcUqtPXx4WuK4UQa2cpHb0evRxcXl8ivkp2yIEXvvfzevf/j
# DATA 2vfuPVpYqNx7tHh479Hlw72YSZhnxTObHlNHG6xa5+PRMSMwjTbsEXTHN0YYMeSFSvkZbQkMnELmAhBRytHKynLQPHH+DsKb1ENV
# DATA SUp6qCRut7rNWJ0npbQDqVrZNG1J5xZ4AP9MoDorglovDgOLBtaHf2zP2npQCcCawG+B1fciWnPjNJYDhv0Tt+Cv6FiLMomBSyRk
# DATA BcRsyPoXGvycTGCgou50EicXtNgxC4+kN+yF9+CX2DcxwD4NhiUWJQaqBYYjplc7YpH4X9hlu5/4Ev9Eq9+lxbF8Uro20/deYtVz
# DATA Pk9pq9qtVRb35DKm5G5yINFyhatfPpPz0pGuKjAtKws0LWkshSu4JhFQ5wmz+l/ljq9W/k50Nm38Q2XvgrhVde+V5mnYIYXb+XvK
# DATA DByuEjKKGA430qWmT0EjFt9mpjzFj5vULJDSlGVLjc4ChADuzNJmIR2tvgEi+85bcWD7fRtuQLxHAaRmozd8A9BsnK0K3jU8ErWQ
# DATA A6tyclB9+U79i5LzOxgtLK1E8/THeNoFuCmYjUU/ibEudX7foaWloGA22/xitsXmsOn6DBlduBAtlszNBsVLdjdfbm3xfEJ9YjP8
# DATA 0OGIYHN0QH9Inin2dpC+KqkKeAbCej+e4q327pZclDe21lZ3pq3YspQ5itZX80LB+gq4pRUuNrWU/rJZ9NTYyEtCDM3Bff5mme9B
# DATA 3xprPxLdNa43rnsq0evwbrt7tH7H2aIF7bu7eXN1Z61x/e72jy1Np3zltJ11Wkz3eLbNuZVeSQhrAi5JeYKLcaJjklqahHujk55h
# DATA DhwCUyddCcLM60IF+eCKh33jzk7j9urG6ptKdaT0hRMSfpvkWqeU92i2fmQRbv0Fq0wYvu48Kwb4L8wXHoK+pNlADC2jjA0vNmeS
# DATA R1PBBBUznpLkOhajH9SRdODDElwtXipiT5y6mEGHwzvAuNABjY5Ki+XFpSvKUcn2vMLPhj5ofIz7W9R0foyNv/KS60UmaT/T0ypz
# DATA /dWIEfAfGGwBQv+N5zR4HtY11tnesYmUlREba7K/SDbN6qmMewgodmQCYVHo/MZGxUPh/2vvXZvbus50wf7MX7Etx7MBCQAvujiB
# DATA g3YoCpbZkUgekkriBtEokNgkEYMAgg1IYmROxc7p6XQlldTpmg9Tp6q7q2em5rPi2Iljx85foP7RrPey7mtvbFK0O50jdscCNtZe
# DATA 9/Wu9/q8nknFtKQ8GvZDIEX5c7i2+XBrc8dR2wYoiy/dBfPdl4Pqvgs2r9khWM4WTBbo6/Aas6dI/0jfF1xTgtqcwWwVQcsLjgi3
# DATA uGuzxBuHyoUMik6KSytrPboFGZkr5A9kK221Q01ZXrNcTxBHzW2ppb7Y9cKkEAoIut95ed7NugL7uYTvtgh8vO2oe/E3qe5GMQKf
# DATA +FYeWlPZRFueCPnAYoQoP73ghG6uXI4eSAZIw1sy9eTJ5F0kLYWiDyjt02FTag08uf3UAWdzmWWkmjj/qJvWShoMjETjLnrOOErd
# DATA snWBcSXZrUgYPi7YEvIceJWwlNgQ1Gy53FpuW87nEmevVQfhDzwVr4ly1+Jrxj76yWyErAEVXDKz1fTkYxxICUtWJMtK2vX+QL0K
# DATA 5QVDW1ddYFdpiFZcYvVKbJIV+O27EYqVJaxJipHwxUwaHr8elwsTFls4NGeOurlcF+22AwoLWQyUUTip4h5EXdrrUvmEEY34W2O5
# DATA jJNvzLXppMXbSiYgKc3bhtrTBXugtyOdGf/qatvr6+9RaQit8B7ONEkY+d6lcCQ9qrwT7PePBBaZH9dqna8yXV+N7JEeKnA+wSaZ
# DATA EvKuG071IQNsDj03/Eps06zf0mEE2ldUQEOb9aCbhJwHKtMSb7S1p5KZGMi63+VbrhJ14YLXOm9F2RhpE1GvwZzzUYL6QNZx1zgj
# DATA RHkhvC84zbS1PYzWqDoJjqDyTkgFIyBO7Megq8WcY06buD1qVAXRA0lRJeQl0YX9+KSfpujvYx2mZzEOVrBwPGghqFDoonjEPTtO
# DATA nsoGZMJSKt/vnclzqO0OHLZCmB4NDAFgJC2QhFjWQMFJSwtaRvWFZktWyTjdHFagRDKde4WQzRoXIBQm/aRB+GffmEBqwdO5mMwc
# DATA VmKYq9Nkyg9RTJJLgE5SY4Q82ZZrcBbSttC7Lb90G6qjDrX0OraLc4zvrm7cb4YIuz5RsnHqM2UGc575u89id09GPcCV62n+/9Lk
# DATA NI+UOukMmZ1dyHKMySGOl+Rqjc7Kt4MbaS6neyEi7bLCebQ4RI+l7JjBUmd3PfumzB5LbTwal0TzbqiQxzUHvf38+vCikHxIZnmV
# DATA Dc91QKJKvPfYpwAFxt7sZJwql7dkmIIzUTc96PdJ8V3B3PTDaWNFZgEv4LbIDSAxh/nfj2PPQSF0keIZeM2WJIh7UYyewSqz/Q8a
# DATA y1jGzN3HHTQrm+1jUA7W5q09nXqnOGwzMSUNZfjjtxfydpKiI5caEPcb/lFhOOCSy0sj/vE6FVo1cOOCKtSN/BpJzH6jkrYp2dl6
# DATA z5X4ZekiF4vKIiYVivQgXWT9oJAhQ2lFqjAwMJOjc/ytUhluc6sjVI+tuaNnL6fS5XopAwSoiBtLozcBdoSyXqSkEcpwrNG5vE66
# DATA w/4hcCGc5Ut7GLas7gUTd8mkTPgQDuZTXHpOC4ZpJE09SPDecvx4dTIwhxMzKiqbLFOhRs48hh17W1HXXDKcnSDYaUluGj11bScL
# DATA 2RRdoA3Fh69d1w2U9KVbDjcUYFmN7RMyAeLKwj4yxh0+oBfhRYxGM+Yzo43wziqF9wSDn3PtnkZhIb92PZnz3+SlkpnnbL2lNGJ0
# DATA 06SJHyEO0FtDuTsm4IaeCr6Z67zoUhEqk0G56lm8gjPz+Rc92nJnQ1L1L1z8Yg/NbeHF0cZVg6gqMeC6JS/8daCmW/5/J/0jxve7
# DATA UhfAfP+/m8s337zt4r8sr9x+5f/3Tfy9/triLJ0s7veHixA0MT6dHo+GNyFKbHM8rQoywflsIXS0O9RwmR4uqQUdCVicjlcgu9N1
# DATA J0fob7egvALHp+SNB5oMOLnSE09+p0Den4I0+NJugB58DGR1kEgy4OU33y/Q9CJcuHTyriAUTS+hKRU3mo7xJ0o36O4LsucjIawx
# DATA ALJWpT3AklbMl2m1pYqU1bhGAUtSKpSpbGrglS0WsiNeJaAFCVgGvxauxnhVy8JzXpWhEvpVz5Zs6qA5vt8YYgOC/i0wkuPuBPFI
# DATA VhQeCT4xIUnEA7gTdco2KdLKIdsSbrY9QKE3mFmCrARBPBzXtjsfj4LbLmc3Lg1OBReZJFKyOjGcBtstKvbUK5swG4DEN5pMacKm
# DATA 5zmzIu0+B4YyrWGo1bhLDZXojAfb4H8roZg7ZZxvsDoOg6keiZPZgFNoSjBliZMjw2m6g75gk1J90Nygs5QjKjHw8tJgKfRYxdLK
# DATA cIqXOs5SC4tJmFBXLf1HKSGTjHbQss71khwNI4bQ4KWxE2KhnBL3NnYAZMUo4uPh5GGxVOaP7F12iuXMixpK9gL0gd5qK+lfqpYp
# DATA LR05rVtO0ZZUcxUuyJmgJ88c0JOzbxb0pIAjIT0r6a5XbGdl3lQV7SoNJsFbt246A25ov2ucqm8vlbOtJyqrUwa1oPWjnH/TEWVp
# DATA LuF/jS0FCrPHYgaAUNuntcJh3Pm4OZXg79gK9ZzDHRr2RrKPSCjgEzelIp0yaCLDUq2NQxxx0YieWe2JzmF0Gp1rDnaTYbYcfCBa
# DATA fGd7c2O309y4J5+xifcx9hNS3J+5PRpyk16flI0MWLqOESWI9ofLk8EFJ+gwTXi+L0FRAW1ecGYYlF+y+knNvB7dQ5IhMdFS9v3q
# DATA HkxGaRphhgIV7K1C2KYjBDw/QN9KzGPJlf0YYPjhJ/kKx9oSBoF4TkEw+wkwvuTL2SN89O7Jfv9oNpqlHJfLUbQpezLDW1JDaU4G
# DATA BMjjD1jeeNbg/UgB72HhmCH5S0Ysfsmo58JrlvWH/cPd1CInBvdi5ThjeamSzUR3KrBuISuLCjzWB17uZTW7OQfrMIxKYLteq1Ew
# DATA DXVHwtQnHBPqqb/1KRPLpZCvVCNAugA063E2dleQdKuDaY2RPUslnHrqUcrUIJUNskkT3n8H0gBYfvfitMwGU60ETBMCVhTd1EZq
# DATA jV5HZjRuxUw2CLigBRibdczGaHGd30MwbVXV6MkQDX5YZW3CherkUrPUppyYxweTWn+0OBhNwY96UYcLe3AwlpOLMQm0laGtOSs7
# DATA SQQD0mc5yu7UInWquqw8f+r2WFCTpl5XLILfSSvk2f/5bP7ug8qL35/oNqa/uHpmvcRz9/00OQEHtZAM60SQlzzwAYlHIOVG9UAF
# DATA zlMgObThG4flL7CQ0AJPL2xg180QVKe9Hl6KzimDzS/VqlCb5fHA3hhUCqOZGwNBf3pdbLguR5TT/bLyAieoEAg2Fmw35ARFbqRh
# DATA 4G6Ir+6ZFI9KrevGS20yhDUodvygO4YsYp3RbDqeyYdTwp1qLH97SRFNHicNCxSheoKMNKwc40/sryVTQNOGrQ32sMzBFMVjlCIZ
# DATA IxM+zpD/ZSCUdDqirwiHIsFQEOLlDOwuDJ1ieJtS4hn0/cJeUyZLjHcygHiSbkrA/SU74VEM+d1mB8eRITFA8swXPzv/GHCSovOv
# DATA Xnz04kPMuAkJOj9+8XPInxmdfyyzb8YO1Dy40L8/FKQiOhx0ccSM4PQhZj1mroNfltBPCMz0CTb7+/PPAL6JWnGSdvptQaYQcL8Z
# DATA AezJsJ/0sEEDHio6/4N4/8+YCvSfAcTcr2OtO2SIUQAxkjwOd7TXTU7QPBbzA4SzMvGnPg3VyTSiy65OhqoH3/8c00T/DJOUfgRo
# DATA V2JmwrlRxQ+BiS47K6t2I9plYTNShkLa/2TIoB0gtiX9pMTh/lBuIvkINhrDcZngW3ICPsvq6q8jc+ucP4/dfKpSoPAz8pYO4/P/
# DATA SdmyxXR8cv5ctlZ6po7cWZm3yx8Q4Qs69gvMqv0cgPEr1KtPomfe8T2rw0MY/1ktMlN2M6C92NW/FBXCy4AMBslhX3xkO+PqwyWI
# DATA haZS6CQCBKdEGD2oYjFds7xYEB9SxnHWCgWFgKHX1+Bhfbpcd3hwbEuMPNuwuiWY3ueYYReykP9uPjpaxka3VGgt119mbHVJxj3b
# DATA 1JH0YBi0hnNhB5CU2+YsqKJShyZDG+GHUtky1XnqNXv4/5eVIviPigK91ETw7lCQVpVIDofRrOjcV1mFE9R7OreiQ0qMSvSmIQW6
# DATA 1sOK6w4ymuN0INCTnA6CuJygK2srrh7ym/Bbud2WWCFsvaA4pQ5ZAxkaC5WF/IgMvB3yQlQZwznXaeh+Fo0NkmTcIGRu+KhRrMxD
# DATA og0PoSwLEEmnvy1kAlXr3vNBIl6Lw5TMyh9KC56OV/JDtOCEeYcVuScuq1ZMl1SP6hbH5+7x3OApTJ3S8IlLeSEryMbmlmjDMARa
# DATA fJ22pGQ+qtXhqIqqgTGmK1DPACIM6RDmc6XHh+CaiHcWe4jACgPb5RorHDZuwfHNs1yzndAblHUyz+y/iJP6Wz6cdEnapzWQ0KQI
# DATA w7JgYuIjFdXbvFyjXAdwm9po+PMg5i2vWLDY1Xpix8MH9moruyrzAIAaf2xbRVsxnkbypINP1q/o6hfvz/oDYH60u59++4JwYLYG
# DATA zwUEmw/RphsmLbVs06l4YCntoeb+qKbEOqnCrkK2MVF/QAo8W7Dct3AhDRpV9j23EN4SdNPSbIqZB6XltDabHuCSH8KTUvzGe2+c
# DATA vNHbfePdNx6+sfP35NsW9Ppq1b/NiqYLuGYh4kMkPcLAIYuiUPGs0TyySwXNHjEYRhBrcE4qkQWtX5eHEKKSzWDOeqS22tmC7xGC
# DATA nauoHpQX8hzJqN+09aUzWbE3pbnCfpe+Mb2TWhtrptRTY7bsNozkeebhe9JNOxOC5xQVahWYxPU0ciUowbyDoQoOkSUprlrtkoBW
# DATA rf5k1sf0uWq+JbF0g5rMejXh0x0IEHYLMVNLjmZNBnE2NSr2eC2E0UzYUg7IYOvE8DGBiGmfciOJhO6/cmPvVYyUBwYurGRyvVPK
# DATA 5n4T35K1Bp2647xsdsaEnPWxMs3uOGiZGX6RGRvGdqPS1WZZTwL4sCETiOOwKmt1FTFBAt4K1tg2Ywl6YrrHg+6BIGIAmBR/61uO
# DATA t1+hsWd0zcx/ZYIjB+acdKkKG5nX1VDQ1LNVPZrRIDsNrXx9rlurMVcOXVGVBDBMvKM2h5P3VFkZfHpAiafZcJ0ktD2Xb5P0RU6N
# DATA Nw8wgv60w52WFNxYWpoin3Mvh1bWhA905g0NG6LU4yCbWrGZcuxG2RPyVEWvRzvT0XiMKGlHEok2pUe1aDWSxAsTafVT0WfOLouW
# DATA JSGLRwhaK92pxAw+RRPwvbs1b22p00rjhnxvL5GUXHyRPFQAhvi62BnVHgUQm0QV9awteh09bkCA8y8B87gbr/t+px3U1UDQT+nO
# DATA UjkcsB24ldTQLnkvWU1c6VXkXnk0Y8/88KvjpDvA6O38W+pdLGY+gSKzNOzOXOzGI0MidwDUtUS3Ynpy6toTsurPMt+gwzaZfAAv
# DATA Lvva8C4MzWBjHUhV5zv1svD0r0qzCmIQ61YRXB+UHF+Cco+0X1+xjPUHVO0Vyic5R2USh22V++Lovh9aJrn2DXE2h3LWMSAvd/3k
# DATA ypOKvSfkNlKWCzrUy1o0Z5L+Y644qXMTvPgF6BojUzN6/vmLn0fnvwOZEx9xLoLgDKACpLRSBG09oLr6CLXGX5x/BdpKUBz/CVTG
# DATA X6G6/BMewG8utDIZmokC5Dt8B3cG3VPI4EHKmavXqTDluH5dyhb6in6HA1dCQzqzmRqfdTC1XvjZ8svJiBOQVTAUrbp26ZItfqVq
# DATA VF47aMcRN/4Tbyzy9idFIYiWJQW5NUkxc5B0Vq6tTo5mQM628JeSNHKKsTc6HXFtdDpl400wMXa6/EopVlp+gvkHdUgDtkl6MOJE
# DATA AKlgV6TFDPWVko8grWcy6JGWk8K2iH1isyx8I6sf2dhY80VYN2iOk3Z2JLGxCnCqgogCX2VOGLQ8I9uE9jlMwDKbDEyNX3B4VVQc
# DATA YC9zJqFaxbAZiP47HScNlTAMDYoN+Q7+A2+lWqqEbzXDOCkoqZq7LJ6Z3sFpqZjuERYFwELk9CVuc4e7wx8N67ftN4E7WopR4T7y
# DATA mhp8OC29S4fwVVoui5fC5zhnKkCSjQVL4H9r/PxddM3l6l3vEe/idA10dFF+iQYqQfYvRGeDymoakKY2qmCmpho4I+p9Sw+rnbe0
# DATA nHzRpGnWbSPV/mZhqpoEOvzMkhx+tgwA+ETJEvhNmQKUkl/vno44JWDeF4vWQbtHp4M7oNMBotLpxAHXUyI3mV6SKjPH95PT+Xk5
# DATA wIyQOOivE3Azis//Ha/yT+n2LmgQsqyQYFd+KwqYTFnlXCHDKOcowrTacKN/9eI30AhURgZVuOT/CLVD+7VI7MTn3BtIjIRNf4zv
# DATA foiWPOThBE+ALF0lEq99SImWQFf+T0bOcOzZZ7B30ZaFbQICLUibDQjPIKcBYyueUkqk0vJfRwDXVcZ/oaB65fDv+fFfy0u3l2+7
# DATA +b9XVlbefBX/9Z8b/7WtYd4xUUcyIQQO0u578V/pW+JyEsRyvz+FVFzSyYG5vbRYDJiPGi+zJ3bYPyGMFH/5iDDMvvgXHx92ITMy
# DATA 9jEc16mx+LVuSyV2qxjOeybXVLG84Jlf7gNgRX96SgbcugX5bMe4l+K9pbj24xE40EP0NAgy70ufdvJoN9WKseFQJO2u5bJGNrLi
# DATA 5Fv1lVtthSt9MJoAgqqGAcIgdO3RSmndDDgEha/qWZvSWLKf9FIuAKmZEYZxDbab99d3drffi218JxPZieo9Goz2S/F1ie1qeSZL
# DATA j5BAwxdp3PAYsBg1O3hctgfJJlGrE1jgImlz70P7a5vb9/yEzFBTLhStWjPfEZPc5QNLZ0DjLqhxwCPtSiOd7NXzwIQGWVkjIsTH
# DATA 3DX3zBYpw2RD80F3vZEGM4qTK/CT7uOkGrSHElwHFASgfT5iwQ4+EuQJ8gS10c4Nx787JLwuEGXOioxRM+wvNdB8UYBzQwz7P0EI
# DATA KQPrFXcwBAJAZQanj0XNvEX2xiU7hYViSa+EYSzNPb27uQnwle/hpt6x3aKoDhm3y+KojUGGV2i3V0Ufc+1iPTqMyIeU9P4naBtg
# DATA 6i3DUITAlzztHsgdK5PWERl2AMHzDoLa9B3HuQzJkfk8RNs4zPDMaDv7lNhgoUbpwO7Qzc+FsM7qjiVMSdrASns4S0b11onymjVd
# DATA CirGgYvLZx79wpeD0RmG0r/fSw3rhWVUyLBgyPiHsh2gMBQ7OaXUG3dkOHMgj323eghBw8+WVyp3bp3FYcdEqKkoCV/b3NhdXd9o
# DATA bgNmZ3Njd9O+SNRGvogR5Tp0gFz4xfSQnk4L+GI+Rk8I200vwGIGxcNg0P5oMbdgSD+uYkXmNHGRkJIzPyoW+Q0kVhbVMuItMqwc
# DATA +na8QLBMICwGvPRpQg0ViowjMDaq1kcZS1EoxicID2RUWYPcdmIz+HFJLVVd24zhdAwHAYWI1IOUCwA9m/POPfLvI3ItUwHjcQhN
# DATA LjhGdmLM8HheCMHZoIcJewHAP8zmp2dBYEF9aAMq/7Dlx0yZ4sQmB3Cs/Rwq+Wg8nBpPXDYqC01wlBKNtEUGh+vYDg81I1ox6GRN
# DATA M5UxDi+VaKYB07vaFKQD5tkBIJM0b+iZ7DXyuA5wmdP2KK3JXKjx0FQC+xCEmJeFOe/utFTOw0osmjKlFMqZYsaa0syQ7z089sov
# DATA Ly0tlcv58In5E7T5Q3GFhHMlh7x/C+QmLhcEeSdi17L5wLblashhuoIhQIewM5fLoCoW5iZLLqSeDfEwCwsPmvdX14i3pDTnO1/z
# DATA /Vf0CpQYCmzvwEBdZFMtIAUeSkZ2OZ3ZtcBt5c+EBAiejccoLM/pRFZP6Shk9tAGrJ3b04uGm5YVFsVRYihrOpNEsH0gK0jXiLp0
# DATA R5ROE/keeGWfu9d4Aco/bA5EQXbgv+M7pmy8GO0F5mS8M/Pa0q4dBhxCTqa6AhHOSoHVMY15hBktOQoOb9bwMmYYhuGpk5UWrQAC
# DATA j4vKVJCR1mA6OshJpSq2Q53KfqKcQAF1pRVRRbnX1csKKF+zcHIZweSqhRI3FP5Q++tYzLxxUMhnzfTpWe8ZGFZZwE+BKRJVFcAY
# DATA sLez/vaa04swPI/mBXwHnXndU2eAWu73TDwu/Wu5WKR6kMYX8z27RES6SUEdxSReFvb5zODxYY6dQ1mkK/MkDk/auICkUVzKsPy8
# DATA W34+mgtKH77kAXNqfHXoGeUVIGkiDLh9GVHC8A5XWsZJaa5w4cidBUSLlxQrLiVSFBUnCooSVydG5AoHVyBjXFy+yPD709tjoaAk
# DATA UlwKCaCEmEgSWuTA/Beublo7cokfBSnNYtzB9y3ppWuKHUNV5hy+8uxqISwqanpllzWqBfFnicuSqVhbP6SWGFfdfZNb05qpQnyf
# DATA gzPC/In0h8L8o3nsBe6mh+v3t1d31zc3Ojubj7bXmrEVaCu9kzj8aEwQN5qoi7XV5emRu14mtR9Dmg2ChbKMlni7QeVaj84lbbMg
# DATA P/R2+muNAlQ7YwLwOKn0bw/Xdx6u7q6961sQQbfO7Qu6jJubLhjpckWrQ4iwxVfffVAxlh7aaHiQLNCClBPR1Y6tL7Jt1IF2tGnG
# DATA wjryM7rRS2Zq9AxGaAW5IFylIkwrSbX37P00Z9VJeZnqHAbuWOoej+NYoPLrnHsaIHEbGZGb2817cTZuaRGhyUXCKTJrO83tH6yr
# DATA U/g6MhRpJO5/NHtVCRlKWr7oNk8hDk5MQbQ/GT1JUXk9nk3T2oLH2bQCkUvXQwen7aWTDGlY52emvoQJ32UIMu4qqYURD2TOPAZo
# DATA 7gieHDYBHQkfaTULxMMQNPVICiLb6ox7LT5P2FNmrOR3gmwxDwDnCljwOZUsXBFjkhtOzljXtR5A8+hL27weuK+Y1jlvR64+vLt+
# DATA /9Hmox1akt3V7fvN3fhiOQKNsetEgUsyEN6jXU6uLWQcqIoYQ/TqgRA95QmgrUj8CGW/M+UjMwNGWLAC3N5wdrKv1BlosUY6EjEw
# DATA GmOwQetvKVgRiQg+TiaAo5AiphAijuGhxCg20BgpszV4HGG2bcWSYw+47cJaif8iygjLEngV2gjjWHl2RaMxJvKFAsJghkxQtprg
# DATA VSWg9vRgbJSCVduHfJnDIw3buyWWT8jfeLZgcaFHXAg6xR9Thg62DHOisYouAN5futM54JTQogkBytlF2hLws394mKB6Zn1L134C
# DATA AZcA1hl1sZ+1aANvCMHOwT7uDg13RcgRmgBcYZBIODykc7619sU73nNR8QwNRHYD89QHkiG1pAumInxHOkyH8SN6eDZUSZ910MXM
# DATA HhqvZtIwruCZ8nlknYByeHQOn67VC3XCpHd+4FmWmD8XkErpAOZrPc6uhoF+PdoVdFItCBwwcvKRdFUuH9xXjxMkvZP0uD8GxNoh
# DATA wR1JQavH+JOeZSl0W5izGrwzdIHQzVEQ68s3HgQyvEMcRRfieTvTEe4WYysUNBPoQ3EJpNGFDBxPZfthY0/Ntf6o5O/hlPRZCe0b
# DATA 5KdlPBlNHFul6strF7QvuVU5fLZGBM8GGc3wLCyX82hdkBFlgil3dxmyC1/Cu452XgByfx4wPj+0YXb8zGZmVgnawfTYjA6lRyX6
# DATA h7KjUq/MXMl2TFIRf2KA7EE6DXmjyNvX9E18CXZPj0KyedIRznDdNe8oyYn4a5kXZu/KcS76CwNNUis5x7agFeSlTG3c6CWi/Alk
# DATA hi3gJEqZTp2uZUh6mPuXqy/0eEK6l6ZUcrPw3DtCfpg5+dUarq+G0JXRB3ol1LBmw6RzRAVNsgFf3nlXvvQSNZzNPOOGhmKwNquN
# DATA EsP1BLFnDA7XewlVa4aTZzayAqbW1QX5MXiIyMzH9uj5zgn2aP7NM9efpJAXiR5lRXUong27j7v9QXefQFbiLH30lYiT2Wpq6hcm
# DATA T6QOxhycLR7tj0YD0z9diSQ59VH0cp3G2aoLAa/t+K9jrbqb+qe8arX/T+a2PwuApCoputs7ZUgYBbK8IjFNAKyBc+7iFXEyEvRu
# DATA NOwfYFZuLk+QXccAaOkV+q6qIgSiFT4uFz4qtp+/LR06nv3bCRp49e/+gSlrbmOiS8NGspErvPdzTibU5qCVBKHxM4Zk1eP3wz73
# DATA Od2wkTvyyLHGApVQGLnq1dV77ykfIb5VLQW2CifXOmsdYa6ZO8Q5MOG1E+ORpGaDkRCni+urN7eaZA2x1dbF9Owa7cHqsextRo8o
# DATA YDmPMwHUB5s5cTiStt0gBuFTexIZAhvFCsRlj+zN8tKSQpw4GA1Gk0C1pp3Y2HJ5fVW9YLAKhW4R6KNcMKnzKfuslj+brzV4xU1G
# DATA S1IluatU0IV5SxuqvqmQWEjTBxo8uboK3BSNtlMIRQF0xf5UlGN1IEBRgQkxGYPGBzOXSmXfPP7gLxYD1oZ+1RimIVRX06gSELlk
# DATA 4bl2FjZzgLZgZ33jvoRvRc290veZW5HVXZsYxwiWq153AEYiZj/BNIiIkrhOHNaS1iKp1Z0ed6eGXgGWnmvEmFHYBaSSOAJVGOoZ
# DATA pk9GVbkhdEZHaWvpymQ4uCVqjGvZ650iVHOmrgBkpTVZjFgV0asOQZw1AART/BZLfpVWwBoShbIpodwOLjRYALpuEpXhPkV6/syz
# DATA bHOLtqsMujfJXgbCCa3ftCqAjo3DNpkitThPdNAarhAqRMPo2d6QTjNm5+U58eTJ+s2l5aW94ZmZdfxkJIRSSq5Eg23xsNrUlcdi
# DATA +59Yc4cHEhT3nKDI9JWtYLY+duWlCgC5hW9E0LHGmQmIuDyD0OAbBArIE2bXitud611MpgeLWG5RbxBS0cF2oCGWzRQxatfoz+C6
# DATA QsOyl1DDH2MwsaBdDZkGGBqX66LJrapRLvmVbDK9E/ikS+acC2jkG7BjdHVKOUkYZHvkt0zbLIEa0g6lOz8rO1my+E1LmMHcSN0T
# DATA 6Q1lEq5A9u4MCvbu6k7nXnOruXGvubEr6ZnU5hSAjM7KUE+56Y2owWoY7Ticpf4CWMVKVr0ADLELN9zWUaq4XHqp6ob2t8nXKOQI
# DATA m3UHjI5F1zlgQwrqPRIypxDg3mKPJXlLRmKGTH/11+0MHhFzENEJZCoj5UoKYoAg5N1hZEwi3sNaaazoBPS6jRLgoXKaahl5iMx1
# DATA gFmHatqZ1UiGBmqJh6P44gjLGtYn/7Xi5efDMWe+aQMy25BrdO9mhuQWUwNeIraXHP67gw51wI3INbpVJguO+q48FJ08SqpGFWif
# DATA EeKrw3vzqtPy6jPYFXUzNpfPmQ7KhRJn5dD5OWN/MEAN7Vmw1v/5ELeZW6Qw5K0mx5hL0IE6KRnoRWFQLwcXN+N05GxliZuLSUNj
# DATA lcE76bCjlovcp9ZBxWqQ51evO028TRjsTsifzKS7GvCQa/WMcd6iB7XY/vSzfHzduwovWA+lr0LxAUPG/Qr55i6w4810a4HdXy5k
# DATA eNxuPtwUsjtqFdY2N95Z337YdMA37MNdd1zH6bzbd7T9hqMEPQzzQSHvcMxW6SFltK2jrPhXadvkNJe5EBRuj9TLyH5LQ7h8yrkz
# DATA j5KMPpJxvWBTRuc0aShnA4Aa5SXJKecmVnGmz/NnzjgawVhZlTXWYloANNKRp2LBF0+66kE5M66WawxsJb/vkL0WeAnc2OYON34G
# DATA g5DP5LaDsw56j7zN7F/k+qpir9MsrFTjjqwYVMkEriCwFIWgiVpueQ9IfTGr9wO4qhC0QwQ0TM3n4a0Gz7JJQi4yFXPOt8tfXKAV
# DATA ax6delyA4AzWJNCEUWo2JEHbi90gYcZGL+BAIs/gFYykyh0lj5TzTaDVwbFRZ/tchSMx5iq2Lg6NmxuSYcLm5kPmwky6MLlmKIHe
# DATA 9coiArrEXkGnU3n1G5Sy7qX9UoSxLt+2oZGywDg0R1yQG7e9ply+XG3Rl0QAM33+fVa9bLfDiiYTT156vctqjDiAEMKOgryyyphK
# DATA C82vm66hlC3KjDrOWssKU2qtUN7qpik7jsoNwWCBKPAciO8w0+I76nMQT/BAGgdSsQw6m7ZSJ+f4J3sxtZ5HTiG/jPJFF9Z1zZbZ
# DATA ttjmagV3FDsVMv47Ml2ZRbch+jt2Q0HIcWz4WO8T64rhX6x5gGcUEQbxV2n/p0n0t9Gd27dv3rmIN3pz4wcGL6SdUsGTow+K6EFp
# DATA Ev9DIAy8UTJCA6rtG3u1/O/lb1FGkzx9HcSS1B56iEnKYbNhOWyay+Q4aNqXF2VMo30t84GtPdrZ7ew8uruztr2+hSFC281HO00e
# DATA G6hDqGpBOPaGyqL3cuEwZPd0QmDMeHaOS7J4drt4WXPF8pGf3vm/rJmmgGqRljGciy5oV8mzsTPEhAbSNAWY3Im2TidaKgwTvRsw
# DATA XpYxXCSQ6FA79vZ1ff4o+PXloqiLSZkZAXIZc+MjcnBnWrIj7RZ3oO1AUNonwQqDKoikMWckQkbeaK7xQf5vj9a3XWk5qw+e8wEs
# DATA Ta8IWIet779w1kJ6LZizMJfh05zf9WdC1KqrPqPgFUikZUuMGeghwRwuZ2c5OdUyFxWSORc4OJ7zmJwswXAkk2mHaW2HCWvqRyYT
# DATA uai8RLJB15qTPfGeecAlNmf+y/6V0OIN1DZy8SgPAdeZTM7HI5qIH1BtuOkD2PB+0urAe3xY7m3+cEMc/HvNzt0Hm2vfb94TsyVu
# DATA OmDWsVbwnwfTMX5ZcPd5KLen/j0ru2fGjvH3hU6rJy93971A0dwUfnQN6sJ8EZSzM8RdyBMQuTHzNNMElSvuUFQ3jRRzfMFeJmdg
# DATA Vu2hzJEk2fKg0H5aLNFUEXveX5ANL/90FzjEX4dV6/JWqgvbw/KsWl9TVsLX4S6mjKdpIlZRfBicvoVCnxFOJKNh0gTis+nX0WAA
# DATA 7UXkUFBb+C9v8wlZtK7Olnj11sFLWievxpZoXf9Xbvvyr97r10vPYtcUJpGy591OSDJ9pkaLXOCcMc+iVjxb5eVtb5ewK+Rayr72
# DATA PF5Bp8h5iSdNp8iL2a8ubhd7GXNNYaOFn1UvR/3uh1T4BgTLXmb/lmeA48qVYQ3rKf56lrHwQhOeYWI04ORfwnh2OTOSzBTIrTgZ
# DATA l3Pz7l2FfeiyOfle2ZZybEvfdMLCTEJn5iukfTWb2BpGh9HXsX8ZKJ5UKhO/h8MvpHeIq6Usuc2Vdfyh4XYesh34EgmCQSgdKbnE
# DATA NsgpZfT0tBFLYJN4PnJJQbgSxqUIYVIsXJXMWGjqOSTSMmTYMDIFoo6BENvzUOsOD45Hk/lOnPfWt5trgGCBPiTNh1u77+k4yr6E
# DATA B7iALcOyyiiuTkJKGIMRLD8CxJUNUFZs5yX6jLYScNpVMTJq6ygf3GKhMNubPzIqpS1phLfLWOVw4LDdl4b2apcjdevLGujmw9V1
# DATA T1WJduviCK6kSe8PpiQnDSB2uiEqqDGetBQ8eRXRqiFXVMb5okXNWCIGHvWlMPIzx+4M0qvuRe7KSfQFsXJ/J3ZHp/mj9Z3dndg7
# DATA iqS6YVKTrXoh8mfpXfqH1vD9XW56/K7qmJpJwjQx6k4OjvuPE5ZsuS50u41Gw4PkLZmA3lCnvR7NhgickOgW+5A1pjvkOIwEjCmU
# DATA OGZ/AsdeO/lye1kqGdWxC7pYG1UX0tF4ZCEfJMF5AmTPhI4IVHNZZC0XqQLvCTlpi1KEn1nOYLp8/tArBMfVGb1vzIR++eBYvFjC
# DATA 98o5GOBWKjdRhK8Orb8PKOobx9PpuL6ogd7rN5co1C1UGJZZHoPaRMMEh3RIvoW6YvbbAqR5ZsfvGtGJdfCsEns+rYJf5jih4EzB
# DATA pqL6pB61LHcQ1VTZUbzHY8QFEuUP4+WVN2tL4v+W68/g6RmGyLiaeiI68MYzByyC2K3qZDTIci9xaxodHVFg87O4N+ljOmIyUlal
# DATA Dmg0lvrDZ/FJ92kVTO9QaHnphHSQT6s83vhmfOY2QDGnB8fJwftYw1TMHQw1Xnt4D7lLseuQpuJ/DxNAUrjG664nA2ZhEY2tglde
# DATA pDqvlWuC+gxLk8bfynBzTIk6qY3ef3upvlwu1w4QmKFUdkqInxg5QVQoOBro+m0k8hzYrB8I2gZUSjxYXqFg1Mm0M04m/RF40sUr
# DATA S2l8dpZ1ucKMt+RiCTFuLrAHiHb00bZQP5NB7p4TES2Lv84UHa+7xteB2zd+LIMlGIJBpc621CZkf7beeKbeEL04U29BlyB7DiyW
# DATA 9jfkIXAFumsub5GlrLUOko6rkmz25eLOyt4ADQO7jDyziAA9rK/Ulpdr3xEsyrg/TOICREEZPGF27m/ea959dB8Kn4jp64PcNj0Y
# DATA N5ZinEVJD+JvL9W/jQTv1q2bdfE/4+PirDfGXSwj4kL0Rk8T+oTVQ5Fp9clI8ZRVCIOtL8J/9TOamfoi64Et73WaM9kFmildk9wW
# DATA Zj347GweTSZmqiqZKSEsuOr9r8f9zqFetn9xHcFUSv5OcUzYbhSAvy6B4ZUtyAr6cPYSMD2ZHoGmRi1XGZqp9y+gQe3N1yhI4czW
# DATA bQYVUYVtYmduZBMhi9qQcoz2jMnL63zTT1IEFZJJfWurk6MZnNYt/KUkoe9AYdDpiNXrdMrGmzWxvztdfqUUqwh32LOEutxoxUqf
# DATA XtUw0ATSgu79MUH5TFnoYU2Gtr/MJomiy9XZZMC/sDRQBWByvMGArVJ3t/KnRFFF7BeGj0BJsspBq0i8ZmlSBbqjv1FNxBu5mAfy
# DATA KgxhNrRzZqZahe0rSkMUbmMLVWDSAcbgLk0ne9uBKEaOHpEDMxPuWlNkz4cesRxr/8ROQ0pVPcU62apCgyMDign2EB4gsKHa9Vj8
# DATA kqJJH8viP1A61YhT8K1mgykEd4qLMoFea73ZyTgtBQHGsV7ScOBHA88cv5t0MhmmYnt1uulBv88Q08zLD/J6mMSW4heN7liYlGxi
# DATA BdAVTD8nx1wMnr4CLycpl5pGrEbk9KBia7vAFxM1V25/ymot1KuOBU9PvQSKnzfFLC/gZ2Who5cynSYDg5qzFnisc3aHBABTvb3M
# DATA grs0I6c9F7zZnSVD30bzzcqRS/TKIFs5HTLwgt2+wMPLN6wppAlgEvZALzgL/M3YmLn9kNTdHb3UXV+sVePQoBLW7Yrhy6xUWcZE
# DATA gsYjRnk1sP+ZSYcisW6ccA4MtXj+cOWlaGROZoW/t7DotNkrehDzm9UXcN1hfcF0kd/0xQnRvK5YN74Hoq+coTO6Vc4+J+ReSant
# DATA IabN8qMMXrbls0ucHX09+8BJnl3CH4WaTmmiaC218xs0WIAs2dLY7tJv/ipWS7Nf7lA1qlHWOsmaTUu5RNjK33Iac0uwuqJjHTQb
# DATA dTrYpU4HzmGnwz2CNU77R8MZAiuW4GN3UNtZv7/b3H5YifT3dx9tmYnm6Tn9U6IKKhGnYrneEZLYqda1+P4vxHsvXNr5k9iFndNU
# DATA 7NUmtKJdOUHDMnqcjCfJYf9pjv+nDdVrpelVoIaFEmMGuidE4RQzortoz9lcjejR+b9E539+8bPzT89/f/6l+O8foxcfvvhIPHgu
# DATA vn724v84/zSC5y8+EsXOvzr/5Pzz8y9e/PrFP4mi8PtvovPP4Zfn+PIX55/VovP/R5R5Lqr77MVH8Pbz80+g/hcfWuUi+H9o+LPz
# DATA j8+fi5JfvvglNP7fRZE/nn8RrW6tV8XTr0Rd0NLzt6BfP3/xz1CReP6x+Pxr8e256IHT4efYYVH/+R/O/4QvYwU1V8omHe7q2lpz
# DATA Z6fzzur6A56Qfxd1fSU69an493OordC4udE/48t/FOWp0cis7sWvcEbe3d3d2qnqealEovhXOIqfiyq/5M+/Es/ptQ9Fg78Oz95z
# DATA mL3InChnOl78Ug7gz+Lrh6IULNG/iomjYtDZz1X3rTl78UtvztBlvfOOmKvOQ4jtuQsGo/UfrO42cer+34zFwwGKfv8evspl/xJm
# DATA QDyEnfccxktWFhwcdAIfGYNcurO0JLr+f8tq5Yzj9+ei42LEXoelQVJ3HDvqbNGvzn/74pdibWkPXmRbRtg9nDSczD9xr36L4/1U
# DATA fFy+E32/fzezYzo+INCvrKPzW/HhD9DPn4tyn1XwV2z+C9iYn8nvz3kacQPWI9Bvp/VF9jlMnnZPxgP0BvQ6hzuUu2YRi/+TWhC9
# DATA Elv1d7B57J5hY5+K2fw5NvyhKIx1iXXjV7/g5frixa9gp7sV4B79M47kV+d/ENX8EWeiO5uOzF6eZRNlSQbRhUpTaME/nP+bqBmW
# DATA 6bmgEp95hCNwUngx/4A7EE7iL3KOtfj4P6Lz34s1+Rnu7S9wJT4Xpb4U2+ez89/hL9T2r4Gcibo+x+WVu0xQtV+KKkUX4Ffxm9iU
# DATA H9Xg0vibV39/eX/TgeCBTr/eNpbE351bt/Bf8ef8u7Jya/mOfMbP31xeufM30dI3MQEzUL2JJv8XXf9r166tJZMphWInETspARfO
# DATA eWW18Zt0i8mTaFta4qSjF4VJYNB2/wTlWakNlt+pItLlyWcgP8nPo3QB44jAmjPo70f8GIQLWWSiKtMspXpyqj4KEjoG+WKBKmTu
# DATA WFZIsnTFMmx16GFaiVCiYSW3EAWGaTooXQfBoIIgpxyWe9jtD0BuYyLdiAUn8inQSEHrfob0UNLCraYQBIDyCpr72Yv/ztQWSDXT
# DATA SubHgFnAi+MrKChuRmLZLB7uMyS2oomPoCpR6nO82p/HLjK9wXCLwZdaMY8E/BBhLJDIEVKjNWBIQljrjqcwmtFsCg/J4qhQrW8b
# DATA bi+II052gYNRLy+LnDNDASTtGmFcSWdGvQM7425/UjoepVOG89A/VSh5kLl0aSNW/oDkfSXfZHuLeBt80/qPKUIIhVWjyjKra0TF
# DATA BmI+ynPWq3aMPTixHSBeoriZxxQ1id/jveHeZG8pnquiJYEFGR/YJHxFS/5SsBQRMnPAPAI7zeyj4D1QXvjsxT/CZgAG82N8RewS
# DATA P8/02ECSgFH5EADLSyu3ouv4z9wO/4e/95g14B2sOg8siOy8GFtVsp3IyX1mspaC5/gFMJfRw/5dlepvO+n20BMqSkcuOYKlT34y
# DATA A/cYcA4HF9pZypi1EsUYbB+wh2pqA3Roo4s1xk/gxSmekmpi/xQU/mW10NZTCmZhOhA/vb30HTTGDUfg5wCf0DcjGaJJ5dt3bqGD
# DATA DRIK1awc1aaoZWfngYw2SaMeZqxCTNN+ipgE4Cs0Zdz8t8QxATWRWMjhT5PJSGY1oOASLk8nViWs2o97oyQlfAPz2MTSEXLuSODs
# DATA iG/68NljKRhsbKLyeJQyuI2AY/wEyCLsIoc3/x2cBdhbJNE9z3fdvIr6FR2AecBTHrgrShYV0nOGthDrNxm0a9t7rnKtXn6dLrBW
# DATA tgwMchBw+CRngqj7MdxSxowKaiCePEcR6LknmxSglN9ILzihFPES6YC2ALAPYBC0+Af+TlfkT6WB6/UI1knCMKTR/mh6HG3vrOKB
# DATA ba7d21l9S1xQnCLnBFwE8deTUW826CNmjkGuxrP9Qf8AEI29TSB+EmTM2g8hesPELFDTWL4ufpL7adyFVCdk/k3TuqxT0kvtcGx0
# DATA 7rWG00juqfx3Txeh7w24DsQyfCV4n4+Q2flI6sZQYRdiel78XPphgrk2OFH6tKBlvUdeAs5c1XoJMDIlL5WRqKuGxWCRO9NRJxUF
# DATA h720hA3K5GANSg623IbUk3Jj1IajJyW5N2qz6UG5Bt9EL07GpTm0C/m9zyPUu/2RZoFF/BDjB7L6P4O0/iWpN5+/+CdUSXz44jd2
# DATA FqTAHaiCSMan8xkuw/KVxXvpa/VybBwvZwKmLIkh4gR1LMZQR6rwkIzChRGczv8nTR2yTL/DTqUO74UURfFeBpOlVD1igj8Ue/gL
# DATA 1Ir8Mfa6HvAJDnkBGy94fsAwZ7CvSzHkyDo4FjdObZyckP2o/xgSdsJXZlAGPZ2PynT/wFoM6wnloZStLsLPFuzJhfIUn/9/qOz6
# DATA FC/XTy1GDxhAm581WUJ3TsXrf0LhRs0q8okGPysGKBHSxxZ/Rr32o4YDZhMbHxAYSDFBPxVnHieJKIMz5u50dNI/4LbciVP1WLYQ
# DATA Nn8Ub1YMzQ07zVslA7EQ60ozoubGMpCNs1jZWy87lNQb9tgZpxuFZhdGnyRZXiZDkolPCVUQkiKxgC7OCeg7x3DGGxh9R67zCEN8
# DATA 2H/aiGvTQVqNA6uJcMmjtHbYA8pfMhuJn+zHaFgSJD3pnrhZs+AZGy69gRklDgez9NgJA4T20tPhQUmWEWMYjkpGNPcoVT75tOgY
# DATA 5E7nEiIVB8YQkLohx5i5VkyjFWxeWjpJpsejXoVxEBwEPjNFORWwostkJnJDIoQnvlB45+a3bwV+BnoW/W/R0mjpzTfzaOy9jR2z
# DATA z3VBC8RV/ntl7DBEP6Cm6xvrinBEaCOQthIkC3eETOVgjpmqpBohrbCroYYUkxhq5qtEOuCmHx6V4lZvmLb3hvENHKbhnSHXKxlg
# DATA RmpIgqHcVsU7ykcvmZz0pxR6X3oGv3QOBqNZ73DQBZP+uE9W7xgBA2jdyAtBFeKEP/Tu0cGIXuO31NJlvCpTQFA/KeGE24nkhJMc
# DATA BToHbKCRiMIcjVGt4oeMloDzU6WNZNuP0R1FzCiQOP4y4S8qfwdVUsOEE/PyS5z/C2wOZbilXSSuixf/SAz8F2joxfvnt2wA+ZIF
# DATA OrEHq0p99pwsmVAkdpDhTLg/OVaG5ynMUvwrbulPz/8gGgOL1YfaAPdzvPCMw2C1z+TuMiFEFtml2iBEt/bjUX9YOoyfvX8G9vPH
# DATA 4KVPrigVa/pldo8awipi7l2mNeBsbnBtuIMqkSQ7BRjBkBLO3sVgBbOdH7EVIwDUSAw6iQ1oyNqNvWr7xvf0k5oJHtl+tlKBxKFY
# DATA 23z2JUtlS4dG0/RjQRnQvznmAAnqbXwD/70RYywE7no5EDNNLK72INXooPadqyv3isuPi4+7k8VBf1+nAl4UjxctvjCrkMEryjxB
# DATA iopS0zfkSt3AAJD4hnjtRuzHgdhhZEbeIVfbYYxN1JySOrq49sTxEYtuNJCk3AAqRrsbqy0X7W51buIkw4nJlDXMIBnpFk9nBKS5
# DATA iUz1Iw4C1q5T9AW2sM6j0j04Saot2rztlkI8BaggrnA+rXE2raA66PLwJ5ATP0Ji9yeL2HGfiC2gzvrx5VqjjSVyNdoXOEyKBqL1
# DATA +RMUUT+LVtceNpW6N0Wjt7jMxsmBEBDFIpLO5GlysINJbX4yG4F/YwQ6kx76Oh5MSTeTHieDgfyd9CeCEeyO6RbDgegYyb092EN7
# DATA 4i82Iiev0cNr5rM34Nkbb3APjf1Byam4w/xvXF6Ue+FGLIMI7QSpcevRsD8VvMY9IxJiO7ENabsPdkwZeW+4eih4mQZHfFVHwCIm
# DATA 7GEXcbg0t7Y3/GEXbotgWaRNVmc4JEf0ZxcCCQSTlB6PRLlHD7vp+40lwd3tDdXsN64JQkdzeiO+tgdKIr6o7ty6dYkJwsNTaHrk
# DATA xBiTIs6VmLTuAMbU2oWaxFubw7Wu4MN73UnjelX8X7R0s7J8u760VAc6ZQ19W2wscW/+NOndSwbd053koHHzDpTaAqV8CsJAYyru
# DATA WKx/nSybbZrdpHf3tIGdT9XEOnMRCI25VFRMoYAYiSVBkSxjVOmZfIYCOsD4C8A3IfXe9FjFak4kJ2v4qraMUA5TKy2+st7Q8mWl
# DATA Wx0DWSjTmxUmkjJUoIoag484aDPXxdiPArmhrHH+j5Kn5eDJhsys7Je0KP9sgpPivgVKq3E4tMRxR1UTbrgxu9qubk1al7s1S9/V
# DATA raHGq2tHckOfTB9Yz115fGo5TUtV3fxmTFf1i7VpbCGjaUMC7dYkMyhqZim0WzNZ6HDFTngqMZrmSJjVNOu/9DBoe9etxLwwb+rS
# DATA Fh/pJgw5CjOYpAFtTS7ONYJV9GXFjC3D587mRF+Pvp8kY7RUSvyiSF7FKHFDTu/hwWAGaOcReGbsj6ZxGg0AjYAFkrTmZ0lvxdOB
# DATA DCLlY1k3JtM6zRTsyYMyjeE1zRSU+chbZeFcmmXsdJl0EfA0WSCUYWUTMbpGEubpIA3kc2f+BfyUCLDNGAnyLtav0OcQxlOQZyHz
# DATA wlcv/pHExxf/gxwzUMBE4zwImOJmdlIAkRu6aLJldaZdfsv8CXrSLuBGPse7O+xeDVe352ltKUYu5X0N1vcfE2AJJnBlFRmxZOLl
# DATA x30QVwx6oFMOSgSSJBqMjmqOy358/m+GY4uY0boQoAy/RoTk07lHE+q7HjnrdmPTJYYdFtHFZn1jvaIdKsT/s7kdInZhIA0jlVq2
# DATA 0+Xy/4ouirPDJ52jWXfS+xq9APP9/5ZXbt9Zsf3/lpduLi+98v/7hvz/dhOwbXcn/QEAPqRgaIG8oYxD9OidHwouFrPp8nVUIf17
# DATA f0hJZ8ESMaEE06d5LoCHB8Pp4AL+funxbNpXL1C8zMU8APk7YBdJBRc67FCE1xy/OXL7C3vHicvfcZS7dTvf6yIZPm48u359lMok
# DATA AeJ+fbDWWX2ALvNrhsJ3rp/dNnk0GvcY+Ih9QlbNFx+CtK0jID6TNjcMxxD//Q08FK+IZX0rCtDTQ8F0PQGcqvOPwUcG4wl+/uLX
# DATA 8VwfPjFnHeM6lPlAJAThcR/NlMYkb6HtxkLXspF+2XoNb9aedAWBlpN9+9ZSEUBNenMKyuoh9KicnVAg0Mjykgezb3R+l0o1n45t
# DATA tDpd2fv9wcAFktSt5JnTbEMaSZlawSTtOJnaaX9/5OunwRSL1tePUIcO2+ELFSAktom2cL+EJU9cM0FLHhjVyPxt1o8jLmbt++sy
# DATA 9k2S/dFo2pHktCSmrcIqsoOpEI/EIRMczWggOJkGq1w81W8V5lrWABzQbNifNjIVNN6LiA+rVVl651G7V7L3Prf8MAruQG6/kHvF
# DATA SXfyPmrW6SVCfSGwjJg1j7uIliemu4oOXj8e7YsDLgYN2Hzj0RPx0mCUpjB9g/77iVRUCllsOukO0z5ceyhYuppHMYsvr3ZkSgBL
# DATA V8lSkeFC4SF0bm/RDTFrUocI/VGqQlMhFkGeil6fsrJOj5voR9GQ6T1oBsuU1mpvmKk3tGs0NYcAKsezIiq5FnHOXHEXdvcHiaFl
# DATA 3Bql08biLJ0s7veHi5OTqHoYed2wmslS0SEiVHUGApChpjO0legRbxyomFKoi20Por5UiXmlqMsxnaUa5jm31ol6CWkjkGmSrUp/
# DATA Hr7KKMi3zptzDilApjzpyQuyElHQsugahyEkYvqEHM7fnhz3D44bxDPV8EtFcmVm4jDxOiELYvYp4ob4KsXaxI/yE4Aw2nc64QQf
# DATA PhGFsIVSLL7YZgbxwLvBuUL7qmeH5gbNNdI5iZTT9v3x8IcauvKlcB1QIpJZCnnFacotC0VOu9zPnBoD9YVo23+EWCp2fPqKo5E/
# DATA YR8pQdPektyzEY73Z4oFPv+S51DaQtT08oOqmCOriNiUbiHxyF4JWRlrSFSpOcPiCEeHaktH6Y9xWMRaqofguOkGFtNcKMcPfyC9
# DATA ftqdnHSA/oIHBW9V3HT2HVgOXYIMWS0OY4SatsDVF8QuZdK/KmiMrF+mkgPeAnRuoMKQTHAtWo2AjxMUTKKkTgB1Ff14QVUxiPrs
# DATA gG+QjJ4LeXswGgwYYKlaxdsY+0a0vVoV5If2XANxITWhE7/hDQNpRcZi95w2Vg8OZpPuAdoulkFbRgdHZyOXlKpdDqbOkCfNeAEW
# DATA wnhj3vnxeBtDo4mdFXLfiZivJ8fJkMHmOXis2x8YmstwZ+zemybVHCpR8BRnbXl9bNEtnL2QfyYO72cQ/vqxvbfPP30rIv8k9Gn+
# DATA o7TAZrIwSA/4B/nwK6gCzKTgFI0ekBYYrToZpbI9X+aVxNhheAYAoU7ZdL52jLaCSGTBd3kvxSBDCAG7oXq03QSY63vN7ULgX1wN
# DATA DSmt8dfWcr2tsKjks/pyG9SugLIft0mPaP5ukkxZK5NMChbjapbajtl8Huurnd6en/8WHdxhF/mW8c+Vlr/sufHFi2LZHQYdfAhq
# DATA g9HB+55cBo7wCGEyZAlSfNvsrG03V3ejD+jL9r0fbsvPG5vvbD54sPlDi1Mh9H7BNk5mY4DCkfgkhxOQXhzHVsTKd8BP1jd2TeyT
# DATA fCwUHw9FpgHQb3TW72+4StvvJ6f7I8Eercuelsr5kCwX6lUYocWYFTZ8zxdLYZmMOQMFmJA2xcMS/KfCTwBYpdP8UY5m2uMFNSDZ
# DATA y1sYvMnMAYuJFRODDI74H4azvpVN/75CNIQX/4gRN0Qrw9qo2DZ7mMfJMHxczJ6RA3YTNjmYrSqjg2m7wGDef0a12i8zdWiBAUqO
# DATA Iv5LszFQoppq9whcEb8mE0Cu/n956fadWzdd/f+bS6/i/7+Rv9dfU4I3ZCAfn06PR8ObC9euXXvAqdshExDtEumkVoNzwqneKY07
# DATA ZjhAODjIazAZzY6OkSNUXHNhw8BxNwWDgPp60j0gSwEAv6AeA64c+hH0voDMsg0xwen0XUEaB1cBLyBYSPUZXK2m1Gy28QFohmVt
# DATA wMZmk4Foqzah3sk2ubMV+BkujgXVAaI9Riva4QGxiYO/MOb5AmUnR4M62+s76OovODkjR8LC2oN1kJhwzQewwKRykRxGvLC2ubEr
# DATA GLHmNmBt7W5vPsDiNhsCytTJaBAv7DS3f7C+1rRlMAapwx2j1IgLjzbWdzvbm5u7mrcJOYstbD3ahhQekIg0o87q42XR8u7q/eYO
# DATA hkihFoOzu/RGT4aoyMFIKUoyyTC0lPUi5tSep/wCOHP0h2IpGbS2fyh/ORDbeSheKC88XP1R58Hm/c7d93axSSNsXqltKYXUZHQk
# DATA 5jrl7DgTudJiQwGGIqLZV6LksQ6PEadiC8In0+NoH0xs4hyJeRhTmbTC2T0kXyrZ6BTF5O6TiLehjASHM0byG+24Big1O33I+IgP
# DATA WBlFIredYMPKo4oeLnB8FGI2r/giq02MdIKsnWEXDtGezGIuOyH1D7pQlsLGqO8okYHQvNCiFpwTndSHc2jRqhOOPIiYSc/X3DzC
# DATA feNn97m/3dzZsdluZ8CUI0WuK6oU5LicnJvDEajFMAIU/lMKyN+yGmuGtdWAOR9APt8YTd+B7eBEkxkVPItxltA/hzJr4L+oTk16
# DATA q4DxLXoEEjXuJEBSR5B0hnJJDSh5cU4e90eoi5MNtLj2tkIvgJcEsRBHKsE0NECDxEZNpTYEgAPJq0lsWDAfal8oOHhPBH+ZKqQC
# DATA WtMaGJCflrAliKC1nspOlf3Rt4xRtFuyILg+nXSflpYquBRVdyx6Ztplr8oaURbqS4Nn1H6tIWqlF/EY4xqCUxqEKOw9XVqq7j1d
# DATA Ptx7+uah+PCdwzanTMOyZSGDriy1F+xB8MJAv0uBpzei1rO4q9cRawIYfSIiVFB8x3/P2uVWdeVW3W2DsxCuUpZ5UdFCKHMf5jTk
# DATA d0I+rVSLS93Iv6vuEByfFtiO8VjO09SGU70Gz8v8A+rQPOOg2hKGkilMDyvpTVXO7mP4pOO2Fc+dXeycJ6W9GA8SjrbSEzY+Rph0
# DATA 9v7kIjFPMNzylKBbdcQmvT5V9azckG0AfMNzSTxfsmJoornUzRyLOgJ5/OCS5iqtQ+n67wFWKxF1Qbn12yity8c0by2ct3o7mKZR
# DATA TwG6o5T4uKezk5KqtIUVtnPrFsShNJdGlP1Uo+icoTrRiJbqQZcPd604E9gATYpgeVE+c71+Oh50T6MuRtR1ITdDdG0pYrCBazXX
# DATA /yB/yxpegV4qW8GqGltZXx7eBpUXyTrMFeRtwm19I1qWP6yJqQe6M0iGJZrXUAYP3Lo7U8yoYZXlxHW8/VHAxibctE7J5IDo2/LS
# DATA UuAd2gDUuetYZtFsxe1SalyLxpHRjyn9hiSW9TAJdSpNBt1xCilOcLXES9auLBntHIrtkB5TQ8QPPYFNGOwJXl9lbwQQEX4CHdmW
# DATA u8toVz4yr3v/SjkT5PxgILaCxQ8ZTpZSWSw2CxF+ifAxGB0x0WdPB75zIWcqpCoKZOSUVAVTXvg5IYtGV64P0fFeIXiJ6nQtBZKx
# DATA XSz9GvOAZroZFX5/2AurV3+4vbnx4D2pU7WUrc0frT3IVbZ6CAWKFQM66WfJrLuEVZWHoFzoPEgJVvSZu1R68WoEVyTDLtVjK8Eo
# DATA +f3qXyh4PAA4IMtYCXSzUBHEjBwMIIXxYc/1gzKolFatHvY4rt/flx3c3SUSgFi2gjiPqQ4CZeGIuJ1S3AIegfLqTSeHeIPHb7xX
# DATA feOk+kZv94136288rL+x8/cxufbVjk7ojkc2oo1eCSSHQMos+EZNkZdErCJq49n0sPptiEaFkaeNmN08JA/CfZKeR/6wGI2Jd1pi
# DATA nE970xTalatbW82Ne+5WzHSwUtMNGlXqad11gM+Y/5ghqMk2JHHFlXIa8mgpzw76sVy0ZiGBQ5gkIO6ByJS/wwwiRnnnJLqVR8rk
# DATA scicYpycTErIBPCbnSk+IPCTRWeZXuVPjcnO0gxJpYkxOnR30xafK6LslhwOGpVHG6s/ENOwevdBM84kwbIv/tLMM31t3zNPgdz3
# DATA +vsGYtoXczScSFgRDHqyV/lE0ACGQEK/QcDMoHIBv0HHCaW201nf2W7eL8lKJNZGZhRLgVnUEsBseNAlQcOsn6E+LMWWbZSj3qdJ
# DATA 8r5kaLz3q/b7zhBBPdWQ9YC0UbJLB/ZopgEnf8QUDIwvKgwHOW6zJuiP+C8Yk6fo9FbaR5rdWiGBRZVo1aHYRHBtPS4CDDAVAtdv
# DATA rofBw7JJfU5vkmGPJRmYZMg2W5rEVfgDQg2IBlH7OoPSR99vvoc/xeR5rud5PznqD4cZFd1t3l/fKFwVoBdQn+DKR0APXTso3/BH
# DATA 8rQQfMF39a/ymbNfeaLi1nbz3urabvNeZPShjXewKNHiegHbqczqCyH+CBqVakwr68zzrxIQypdjLYMWSa8tymMixe+LKgCU+GTm
# DATA Xm5Ez2SLlLmzoigj52WVXwOp9pjNoSyEBk2Vj6TQD1plaApzJ8ofa0eD0X4pvi6VGq36nVugL8JCqlSw5VRwKN7bN1c0dBg1Cewn
# DATA N56jTUAQF1uVgO94pM4ws+I7JPIYbDxe6wF6Z8w3uJGQWQOraBmvt8vlKxeUYS70HWRw4/0kb0qCF1IoYfKlrqeXuaKybp3M+yrn
# DATA GmJ8jml/OEsWAoEuRgrrbPpfkHya0hGhpeLerAFxBrlIULt/2Euvl96uJ0/BOLaX3ii/XWJImE7bQI9pXy+Lgg0oXLte/padtRqM
# DATA NbWH5XpY56MpK1GfD2CfPBFb/QOkKx8wl/eBDoz8ADCW3n4/Of0ArkxQkkHM8gdpdzD9oJcidAAMprXcxpbXM2ZZHjEqvNI2PN4w
# DATA Rffetb04LgdfFR0HhQjWUI7+thHdqmcGKDk0ld5xz5THSHoHhqpBFJERaDNKz6j/iP6En+Anpu4BukBkAC8gp+tniBnZEE8rEumF
# DATA JHrjLNJ9A/8on3pqq2JcQm0Zg8LXuFThl97un5RL3dn0WBzxn6IqUWyUVr3Rps21LzZAMvlALGT/oAx7bG8HMGkm8d6yUbd5qbot
# DATA xNyGqKx1TdCst/f2rc0pnu8017abux9sre7s/HBz+94HmO7lA742O2+Le/MDUeBec2N3ffXBB6tb6/Rs9dHuu5vb63+/CmmRym6l
# DATA 3JgaTLn1D3uTvWH7RhxfbADzmYrWXrq3077+tmh1HivzwbfKcSWTOcjrxt5+cvp3xiBNCKis7/uxvQfy6i8BLI94vc3/ijpu1Krt
# DATA 6/XFRZi6dPF79faNOn1q3/ieN4ffy+/90+X9vVZrqfp2+3orqi6K/36v+r9La5H3noT0OjjuTroHEGCNwDzqmzhPWBIUpOZDiI+Y
# DATA xsC3CSKl38bDdHMlIh9H64fXGtHyypt5LKti6O6xuBhxzs6Uor676ZSQ3GvR7nGiFLaW6o40leA5Qljt6FZRAxg+5gdtLbWU/IQo
# DATA LD9S5t4p6YbhDYAckZ2FR/LzGQu3A0DsnXaUI0qH/VRK2gK/TUbw6GQ2Be/j6AG+ghj0FejnUJCjKXYYvCfISUB87U4JeD6ado8M
# DATA 0/t4lPZZVNbRnsTybDcfbqyuQcqp7ebW5s767ub2e5QXeDo96Q4XFepNVXXXtZ9lYqOJfb7ofIe9qbpTzCi+3XzQXN1pqmhPadZj
# DATA p5WSVjzFMhGTuOlqR4Irme2DS+0itrj4TDd8tig9gxZpLd5Wbh0ddN1oPHO99M8MJ3jCKUsbz+LVA7iHQC0CDhwQkAL4qI+HPW7+
# DATA BnK0FcjcLuqtrrGBsA4MefUAnsWBGN34kdiF1dUjzoutl8CUI+IzetNw/GTvnZJy8jBSZgATNknS8WiYJp4Eys+JJ1q5fYc9SUDE
# DATA VGsN158oDlZxXeJSC4gzb6OZQMXmpjKuYZVbF1AvL7NjxFHAMWI1jOrRPUKllt7JJadVUYKvfvYVcbb5472eoOnyP0Anu0dOtObE
# DATA brM36R6CraWfYn2YWtMrNBY3ukxNbZW8zMA5rwOMBbzQrbAvfsYESZYk9qaesRImQxSeFWtSxJWL/5bfFtNj1jxnED9obu8IrkEp
# DATA 3yYod09ngnSXTrpjQFTl+iToOWTy0ihJw9MSvAT7dPnWm7e+ffPOrTfJkgFPxU2EVV6mLzx31KUbUWmpUhbnoHQrquLpoHp12Kzl
# DATA TlPPtdiExa6gTzdqwicZgMKs8eMAYTzOgJ172zrFiCstUXULTcPOLiQi5F3F/L9xei1E/vCmKX54zbZ4wrEOnlb2pLjQTgWlNNLz
# DATA R4/W7/GryF7gx4In6789au7sZvcrFY/GphtKR0bMn4hbR37jJLcKCrg+x/uNHSACTmALBu62+G6byMSY83RPxRXijzZ2Vt9pdrZW
# DATA d9+NrR4Vs2vKwp5V0/fq03OmdpKeLAOalZ6h9thFw9LlswGxjE2iqqqgmsq1ZBoNqc+tpbaj9KNgUTTLmenB1RtlouurW1sdEqWQ
# DATA rQ5hfIGncyOikTB8lqlPUooaa2xGCAXoIWyV6z/oVhsgQhwCwuezO7fOpKaBNQz+kKQiAGFyKQ+QASDLZIRKg9715kruJnq4vrOz
# DATA vnFfTgDfyqClAMzXk+5BbZg84eoU/G8lYq/binS/rqXHXcF5IDfW6x8B61cO+I5l7/uKYN9J6Vqn5s8cFG9ZEeypknlwy14eA14h
# DATA g+tLTQRBdjFWyOAtCTgI7oEYqq1XDpxXEHWMHdkFJWFMwFL8eDSYnSTgCNyyXASVd2QLXydVFH6C5E1UY/8wqFwpGUcASzJxpjxO
# DATA 8EDySAiaiK5fngM2kJiitSsFiu/GLTsrL/J6XBZcyUq73DY0PeoYitU7HYPgFe/3hybEIwHCMbEpa8DHut8ku1d3IE5A/A6k6mwh
# DATA 5L1gehnAVdGSHWmHojet/c5NdR5uPtrYhYbfebC+thtIhsbVO4Y7XD2p95Kthna6fbVIRGCjATklqHc3vaRVfoqsBOoZL8IJYp++
# DATA OvGl4NOOLoJiVfo9hCNgJ8s6mnMvmveJl44ThstKohg1sfz1zAd8BcDdpNfhixQvht7sZJyWpD26nIlqwQHbpTmYr6AkECI+bGzI
# DATA VRyViL6g3kC6dUp0CxcL1wGk8AFv0z4oJkyMWxUAw8EvUfUumt6NoVF0RWhc6AhCEbH4kjk78BPqOLxOAXgHND0aVtkzYW/IzxCW
# DATA 1objLY51Edq6OvJiMeKAjQoHn7tL66WO1NgCPlRGhfAjDBYk/3WFoRFXq8PRE/GBe3PhmiY0U5k1SKEAAVIEBws6+ekpM4wG52Jo
# DATA gAAAFzDPBkCxTlXeU0EL8VJ7S+47iOns9qIpYMfQtZp0xZWN0610QJkspko8kH1x5qQhsFhNyZu+FIMpsTWprQCh0nEZmns0wV5z
# DATA GTP5jGdc3AOJyTfmsWvcsZsr0XcbNgPUiG4tfeeOwiw/1jYF1o0SjvHeBCF2UB8E7vlxu/wXxDfJlA0+j6R8NFEjVVcx2Z1OX5zY
# DATA Tkd0YXBItmUzYlk8rGVvO1VEizj6DVPOUc0hy4Vt+Y7whhxh1unee0Zl3ccJ99tTTVjTklcfv+vEJ+iQddKX9vw+o0G74fbatbhz
# DATA PnnH270vQ7sYehaYAPDSpggnNvxHym5OpQRplb0Jw09YG29jc7ezviEE8QfgDaablmoiqrkV8/cATIdXQk8LOHTxhpFqSnADMOXh
# DATA +fFiCncOnOlDGaekgIkTSzvH8wHIjRG7Ak8naR+I5LJI/a0bsiWmJM4BJfb1G2MOBspQxMVK2Fu5BelHoHgx162wusOd1MzTVoqh
# DATA KRwfLo0b5hKefJ6Kr3sBnI7lrwLvY8sNUR1SwxdR72v0ZfGPugbydCJnawNMHGFUW7b8riEhDjkWQBWOI5Pr5AF/ABZXbG2g6pZg
# DATA 1zGkK7xCvEqiTjsOCMMcxZzNEhTAZMAjCXhG/FFU1e+agQRLoHh8c2UpI04F3uG4N2yxIeMn2RejIXbobnN7+9HWrkWZVJdxZKIW
# DATA gh0XHFRd9QOQws3EAubGE0MxkxrwcJXcgfawI1DNxA7A+PwAyXDXVMCUZVwcc3AKrfmZcV354dVMRA+Ou0OfeqLOGDcAInuQCQEU
# DATA xt0DwsQJUhj5I+pMDcKZFcyVx9dt3QMHgbuPdt7z/D9PQ4FU5D3sD7MGiJfHgn3r/zQxTyCNuxxajFAt9/CfLJfO7IEYrs7k00k+
# DATA yuah75CzIS0HUWa1l9Qld9GbTYeqquBiKV9IlCVD5BA8+9Gk20sK3O3ZFB4JTpBSiaGhEsKcfxqo4ChGTzq9foq4ZRbUkjcQCCGU
# DATA /URyAQ3S1jrpDkV1PbJ54WadO46t1fvNzsP1+9voYoLDWd+2aELmGYCvGSeAfvpa9z97kxe+OecfHkMdGIrhzojP8e/eRs7dG3xZ
# DATA k0y8uNXXbK+uC7McDoGQ7c8f2CUuLLsC59b6bs6tdaH1L35jKEc2l/+iiwIC6ijMXq9D3SQ9xuLWNbOt9XV6VsxYRGNOXL2bfSYD
# DATA EdtOfo3MHZuhSiEsxlykQtapVRHmDcAADQBDE5rjyOKyw1pI8Z4CMdSqLapQ/cDoSw+7T0EJBnsACrjqOXzpLih/UCmX2R6D1MGt
# DATA otm+CnOnkCkrmXD78KDfiyWhFY+AdVD3iaVdshw9QputdEmsKmvjzWHMhLi4vdtREUTMLzX8UKeFsLunulkKsuqBgpO4ypJPtf3s
# DATA 5p2zPS4Yiuq6wBbOOOLWgJ1AExkMBQC1NrMAi2zxCpdkEK5cIrwQab70JeZcyuX6HAHTv8aKyI5k9PdADEA/wkQviwW1HoN7oKOW
# DATA kjFtpYK7tOxW2DmYJBz9hBzJfGJJ0XmIhKID/ozzArlt2A2x2IHwd7fdLyApYRLQUmJQm1GdxPdygCHJjDDEQyPPbsOcPn1zKbhv
# DATA YwkNVqMcFvuumHVVs6/5VzkHui/tEB9yJRzvS3G+Vy5HvBT7Fro8FBv2MjSZHKMCEa4qbTwBtrbWHqzrsfnpV+nGlapKxLUBn9C4
# DATA nbOa6A/BFdNaZtWLZ9JULqjP7fBN6PBG1ynpS5gnOAWHApigXn/YMN681/zBxqMHD/AX4Avk+aN8U+priIV4c3lpKcyD5xzrtc2H
# DATA Ww+au3jz20e72H7Q0DKSn9CZ0i8YR3U5Dqd/aBLB8HbiAHmCCZg/RTJcXnyWLMilGCs875tbTT7vQYaDKZMB6tEO4AEVOGOWtWXm
# DATA 6TNz1eph7J+AoJUBMoK6wTtLbuIazAfQIe0mj5PU9fb58YHXPZ07s1N2JfbUdDGpYWOOsbefMjq6LaxAF9r6JN0uGxmTEJwnqHSD
# DATA Fv0NB/g8PcEGRSQVaICeQdIVPQQ4s/3J6EkKyYlZawHQM7ADpsngtBamllnqkEyBP/vHQlaWbMbN2h4BS4yYLmPp67luJNYpYth6
# DATA 9k4poEUGbb48Ng1jo5bz28QhoxXRvp38PE6zyYQjD+EdbRa8YIhoOavaoC75+nXOeRl3H4vBo5tDXb3EruXsXKO6pN1uuKAvyCpc
# DATA M1HIBWEzeCyalDPT7Hcg5R5INuWGypGB+YG328jOjIkcO51SfzhMQkG5+BzjRBnugFylpaO1a8NlHFAELK/4IOQWYI4LkgMTeiPA
# DATA twRZdxdhW/fTwdkWrZUQUwrmhpgL4/eNu+VcrViQYZd5yKBhwWqtb2Zomez5y73drGm2dl2gU750w2v5FH0GsK5KdL0TDnDVTV24
# DATA x9z+A5QvrQtNaemlr4Mve9MvHXTlrxiSuI6lQEeTSqZofnmtc4baZR55DRuy5+lyLQ3FS+kzL2lpz+tgZufmoQteagDKsYlWHdx5
# DATA 5Gq7BLtYU+A+sdH8YXPbaej1aHOYKExdZDR+PBID7Q6AHqezw8P+QR8duyCuT8YoQogWaB1gVrpCgDvupwhq44Wim0BdJsVjdAWF
# DATA RylhFurFaRhvdgumqwUuUAbKZblexSdcezszBPzlkb3yEb4KygwZ9eYo3ZXnKwlMIUW6dH3V2nbXn5VJT3hMl1LEZ3Ii34z6PUvV
# DATA 7ankww4wlUw1/Fyd/Tejmje18n8pKvhCPO5VKuTnOC9BwLlV6EJq+NwNfFXKd0PvfhmNu6u3zrrRX9rvrBA2eY7Ouj88HIU08xxW
# DATA mgcXriORCAGocB3p8QX13PC7aUIIadfnbLnylSjOsResPZ+/ha9Ycd4J2+gNtSbtsqN6QXUcapq0ip2nLOkR8WW1OvbGvpXQDQy2
# DATA fsOY6fD9TVFqbtZoA0Rgc3OX43EsKqpLMCP2d5t3rXvSxCHAIObO+sY7m513xAHn+mBnlzPjSQIVNDd2t98za8CN7ThwOctEdzos
# DATA ks7hsHAh+d8+n3YOBmPz6ZGbuSLO/10n7qHcPh+/+CXm5foQvloeDBlykUwJ2MiBmSikeCbltmAAoH9VGZbu6MpV5W2MKGxAVGGR
# DATA kJ+5Gmvcy6yuxs+hu/Y7WapqDTKgTYm4fzJKo2d6T8MEtIgWqAMSRkJS7tD0erhyMM+RovXw2g9kYhq9TM/Ux7M6J7Z5Jis8UyEe
# DATA 4hX+LXyAz/aG11QIQHY/QlmljYvJG1D0XS0KBdstX8jVRx5MEJC2m6v33osv0pULiWWXEM8sB3veBWpxNKl8raFX75KOTiZIQ6B1
# DATA JFNelA0wBeqXeZLRpZt/PbpLWmVoj1LsIi7+SfcUxC3MuNSNhgngxo8pS4zOs1RbmKudVfuZJ7QR3ldSRSNLyW2gmF2sLpsMfk3U
# DATA +V80MbZyrEFWuTrk6oQ8c5+ef/HiVxHdpLLXlA6mGN3VEsx+V3BWFePqMqyYEuAxTI1N4+A3RZYz97N7XOEIhZf9QhuasTk6D9d3
# DATA Hq7urr0bv8wqc2IlWOR/O/+tny31D5gpFdLp/YJSCMZzFnWuuFbE5DmP1XPMrvlMXrjqTJ0PtRvIduI7/eSnIirPrd7NnuPkfzDS
# DATA 6LgOm/PT6eT7F4QtA3aiEQiJM3MUBXt9lsEuX8Kwk6uN+lqN4K8jShqLHoQhA0GEEWrYe9H+KcWYjkf94bQWbYlJgEDiaAsVLYvD
# DATA ZApCdqBWVjZAdOqogvKNaCM6GI0hr5lSdPb63aPhKJ32D0CFOR3R/XIg06JfymSfYY/vmBD2xdWgxnGYa/q6NC3ytj/5NnPLhMOh
# DATA L6VC4fUZNO3LTMImk5YtXOV+9vYyKq5pUTAAf+e9nd3mw87W6tr3IWOK9GwSguDWo904b6TBvKnGGVjDm2fLPgbDHm0Ax0j/5u28
# DATA lnD+52VsNa4pmbCVpd6gwupS6j2eODfgzUmEfjn/kEIcFIhTUvF+0k/FJBzZ4D+eSimztMoBM+w/3UH8xZKZ47K2e0wpEY8e9p+u
# DATA DytWAswavoS0il6V6QEQGKAzxVdTUzkD2kCw9vCJc11cxG0wpGjwStTt9fi8p7Ox6BVGgqgXy4F3AL2FpdPSbc8mGahbwUeJvpcw
# DATA 5p77QlPC+UNL4bSiZTPvAJHDE1GnqIZVnZ551TqEhEgwHpzKWDJxBCqIIea8tT/qndq4GlhISZwBe0Qy7HUkrmAJSmUVIjDFUrxG
# DATA EJpVAMSQGTEloGJASRmowIJYrCDEIqItxEWbfpAMj6aS4wZjFozb9TfF1/XbaWj0T9AwTSwG1mFN+TEuXtb+MwPj8zeVCQeg2TPC
# DATA bSiCPB8yRSOsALCm3UnSYbQA7A2PlvERTFBigkgQ/7mLgMQo+WAL5WzLLt57uPNuLd0EBkuat+J3Nrfvrt+719yIzwqoeKV0IbOR
# DATA go/m/eYuedviL6RmhnyxxEfE+fZw3bEVwDSjeWNfuHCIbIH2KR1BCoxPKV4EJTeF9i9m+tnm9UZpsaFqssI6dbavtqdHSWZHJTpj
# DATA Rn/ozbaEd1rMxwUn/ESQDle+vgiy7DnF5hH9nD4tXX4aacNxNO/Fe0Oh5C/ZuuWOTFGwl9r7gcjjgj3b2tx52a4NkCKrHWYQoQ4k
# DATA cPQpd6udu8W4PsKWVmGeFm3bnXSH6WEyqTbhcqNYQVa/8dtiZ9T6qSCO/alWzS1F3wWppaTLoMrSBsm9ss3MOJ8GAiKtHt47CPvp
# DATA 9KWc645hsLBQs0SEw/mZMl7oa+ACgXgnGBfPuGTbyeM+qhfOvukjG9qY2NOX3Jx4+Ba7BxRP+de5K1du3/kr2pSwYgEMBx0a9nXs
# DATA TU2pOf4fOtSSfWkTG23FCslHul/t4tt+5VJ3Q+YmJ7bw1fb+r7C9bTXuN7SxzT3t2WauYh9n89SWcHDLEg7AdPfO5qONe65w8LWq
# DATA Ra0OfYc8eJQCCI6T6VtK+p5b4p7KUyPpMV1Cl+SuozEXvVFH8IMAD2fJmObvQBPCBUitIh1zaJl8r3kopRABjVcUVB9uYeN5GAvQ
# DATA eTlk7XR/x6+l+WHLjCm4s7n2/aa5y836LI9R9LgxlU9TqYAiF52KVMMQ5joWqgerlUDXd0zHBFZU4T+dwxEmC8IEq33wh+fkmrCP
# DATA Oh3gYjqdWGY9nqToyCHOH36urU6OZgBjuIW/qExbYCHtCB7ooNMpG29CfrJOl18paRdHdN7cQg04Aw3jNyGfjcbTReWyKS03wcrM
# DATA m/bgeATIxg0COUb2UDtNOsgGCJMug07FVFQlEiaWlaEl7dxhyDjI3EKkPC+/lfX7oLufDHJ+RzNbfhPgDZpdAapNc35n9N6cEoxL
# DATA yZ3gYFYui/9Aaal/glBVvEyTWZ9trEsuuuQOuvk2n4Isvj2jfDfkVkJnW8FWQ64Q2Cs6qYJoqGaHwuo4oIUs8wa+ReYN/CgmjD/h
# DATA 6vBnXAn+jLMu0dHD7dIOMnEmAXjfbYqDn/AzzzR/41nNb8TbnRakmw3h6jZdqAE+EbpaxNbUdZVr6LAqpy2/MvOM5dSo8SfwIX7t
# DATA 9/TahFDpSS/tVlVe+JtXf6/+Xv29+nv19+rv1d+rv1d/r/5e/b36e/X36u/V36u/V3+v/l79vfq7zN//D4YWIr8AeA8A
# END_REMNACUST_HELPERS_V1
REMNACUST_INSTALLER_PAYLOAD_V1
if [[ $EUID == 0 ]]; then
    bash "$directory/installer.sh" "$@"
else
    sudo bash "$directory/installer.sh" "$@"
fi
