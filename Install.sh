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
HELPER_BUNDLE_SHA256='8682904d5e33a9e9e1a2b69f2247760f6a3da3e6c7dc9e9cfcd1cb4c1310d391'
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
NODE_SITE_MODE='' NODE_SITE_PORT='' NODE_INBOUND_PORT='' NODE_SITE_LOOPBACK=false NODE_SITE_LOOPBACK_CHOICE='' NODE_HTTP_REDIRECT=false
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
  --panel-ip IP[/CIDR]      Разрешить обычный ping ноды только с этого адреса. Порты не фильтруются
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
На сервере с установленным комплектом обновляйте ОС и Docker отдельно. Новая установка на пустом сервере выполняет apt update -y и apt upgrade -y.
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
            --panel-ipv6|--node-site-mode|--node-site-port|--node-inbound-port|--page-id|--page-operation|--panel-url|--panel-token-file|--version|--component|--directory|--compose-file|--container|--project-name|--domain|--subscription-urls|--subscription-port|--server-ip|--port|--proxy|--node-domain|--email|--tls-method|--cert-file|--key-file|--dns-credentials|--panel-ip|--backup|--source-url|--destination-url|--internal-squad|--quota-mode)
                (($#>=2)) && [[ -n $2 && $2 != --* ]] || die "Нужно значение после $1"
                case "$1" in
                    --panel-ipv6) PANEL_IPV6_MODE=$2; PANEL_IPV6_MODE_SET=true;;
                    --node-site-mode) NODE_SITE_MODE=$2;; --node-site-port) NODE_SITE_PORT=$2;; --node-inbound-port) NODE_INBOUND_PORT=$2;;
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
    if [[ -f $ROOT/registry/node.json || -f $ROOT/registry/panel.json ||
          -f $ROOT/registry/subscription-page.json || -n ${CONTAINER:-} ||
          ( $ROOT == /opt/remnacust && -S /var/run/docker.sock ) ]]; then
        info 'Обновление ОС и Docker пропущено. Выполняйте его отдельно в окно обслуживания.'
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
 for key in ['nodeDomain','nodeSiteMode','nodeSitePort','nodeInboundPort','nodeSelfstealPort','nodeHttpRedirect','panelDomain','proxy','apiPort','extraServices','version','image','ownedServices','tls','subscriptionUrls','subscriptionPage','subscriptionPort','subscriptionTokenUuid','subscriptionMigration','composeEntryPoint']:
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
        if $NODE_SITE_LOOPBACK; then
            options+=(--site-loopback)
        elif [[ $NODE_SITE_MODE == standalone && $NODE_SITE_LOOPBACK_CHOICE == no ]]; then
            options+=(--no-site-loopback)
        fi
        if $NODE_HTTP_REDIRECT; then options+=(--site-http-redirect); fi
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
    if [[ $COMPONENT == node ]]; then
        capability_options+=(--node-site-mode "${NODE_SITE_MODE:-selfsteal}" --node-site-port "${NODE_SITE_PORT:-443}" --node-inbound-port "${NODE_INBOUND_PORT:-8443}")
        if $NODE_SITE_LOOPBACK; then capability_options+=(--node-site-loopback); fi
        if $NODE_HTTP_REDIRECT; then capability_options+=(--node-http-redirect); fi
    fi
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
    local public_choice default_public=n default_selfsteal=y
    local stored_mode='' stored_loopback='' stored_redirect='' requested_site_port=$NODE_SITE_PORT default_mode=selfsteal
    NODE_SITE_LOOPBACK=false NODE_SITE_LOOPBACK_CHOICE='' NODE_HTTP_REDIRECT=false
    if [[ -n $STATE && -f $STATE ]]; then
        stored_mode=$(python3 -c 'import json,sys;s=json.load(open(sys.argv[1]));print(s.get("nodeSiteMode","selfsteal") if s.get("nodeDomain") else "")' "$STATE") || return $?
        stored_loopback=$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1])).get("nodeSelfstealPort",""))' "$STATE") || return $?
        stored_redirect=$(get nodeHttpRedirect 2>/dev/null) || stored_redirect=''
        [[ -n $NODE_SITE_PORT ]] || NODE_SITE_PORT=$(python3 -c 'import json,sys;print(json.load(open(sys.argv[1])).get("nodeSitePort",443))' "$STATE") || return $?
        [[ -n $NODE_INBOUND_PORT ]] || NODE_INBOUND_PORT=$(python3 -c 'import json,sys;print(json.load(open(sys.argv[1])).get("nodeInboundPort",8443))' "$STATE") || return $?
    fi
    if [[ -n $requested_site_port ]]; then
        default_mode=standalone
    elif [[ -n $stored_mode ]]; then
        default_mode=$stored_mode
    elif [[ -z $NODE_SITE_MODE ]] &&
         ((10#${NODE_SITE_PORT:-443} != 10#${PORT:-2222} && 10#${NODE_SITE_PORT:-443} != 10#${NODE_INBOUND_PORT:-8443})) &&
         port_free "$((10#${NODE_SITE_PORT:-443}))" >/dev/null 2>&1; then
        default_mode=standalone
    fi
    if [[ -z $NODE_SITE_MODE && -t 0 && ( $ACTION == install-node || $ACTION == migrate-remnawave-node ) ]] && ! $YES; then
        [[ $default_mode != standalone ]] || default_public=y
        if [[ $stored_loopback != 9443 ]] &&
           { [[ $stored_mode == standalone ]] || ! port_free 9443 >/dev/null 2>&1; }; then
            default_selfsteal=n
        fi
        public_choice=$(ask_yes_no 'Установить публичный HTTPS-сайт?' "$default_public") || return $?
        NODE_SITE_LOOPBACK_CHOICE=$(ask_yes_no 'Установить локальный Selfsteal (127.0.0.1:9443)?' "$default_selfsteal") || return $?
        if [[ $public_choice == yes ]]; then
            NODE_SITE_MODE=standalone
        elif [[ $NODE_SITE_LOOPBACK_CHOICE == yes ]]; then
            NODE_SITE_MODE=selfsteal
        else
            NODE_DOMAIN='' NODE_DOMAIN_CONFIRMED='' NODE_SITE_PORT='' NODE_INBOUND_PORT='' TLS_METHOD=''
            return 0
        fi
    fi
    NODE_SITE_MODE=${NODE_SITE_MODE:-$default_mode}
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
        if [[ $NODE_SITE_LOOPBACK_CHOICE != no ]]; then
            if ((10#${PORT:-2222} != 9443 && NODE_SITE_PORT != 9443 && NODE_INBOUND_PORT != 9443)) &&
               { [[ $stored_loopback == 9443 ]] || port_free 9443 >/dev/null 2>&1; }; then
                NODE_SITE_LOOPBACK=true
            elif [[ $NODE_SITE_LOOPBACK_CHOICE == yes ]]; then
                die 'Для Selfsteal нужен свободный TCP 9443. Выберите другие порты API, HTTPS-сайта и входа Xray.'
            fi
        fi
        if ((10#${PORT:-2222} != 80 && NODE_SITE_PORT != 80 && NODE_INBOUND_PORT != 80)) &&
           { [[ $stored_redirect == True ]] || port_free 80 >/dev/null 2>&1; }; then
            NODE_HTTP_REDIRECT=true
        else
            info 'TCP 80 занят или зарезервирован. Открывайте сайт по HTTPS.'
        fi
    else
        ((10#${NODE_INBOUND_PORT:-8443} != 9443)) || die 'Порт 9443 нужен локальному сайту Selfsteal. Выберите другой порт входа Xray.'
        info 'Публичный HTTPS в режиме Selfsteal начинает отвечать после настройки входа Xray в панели.'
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
            [[ -n $PANEL_IP ]] || PANEL_IP=$(ask 'IP/CIDR панели, с которого разрешён ping (Enter — без ограничения)')
        fi
        if [[ -t 0 && -z $NODE_DOMAIN ]] && ! $YES; then
            choice=$(ask_yes_no 'Настроить TLS/XHTTP на ноде?')
            case "$choice" in
                yes) NODE_DOMAIN=$(ask_confirmed_domain 'Домен ноды') || return $?; NODE_DOMAIN_CONFIRMED=$NODE_DOMAIN;;
                no) ;;
            esac
        fi
        if [[ -z $NODE_DOMAIN ]]; then
            [[ -z $TLS_METHOD$CERT_FILE$KEY_FILE$DNS_CREDENTIALS$EMAIL$NODE_SITE_PORT$NODE_INBOUND_PORT && $NODE_SITE_MODE != standalone ]] || die 'Для TLS и сайта ноды укажите --node-domain'
            return 0
        fi
        node_site_wizard || return $?
        [[ -n $NODE_DOMAIN ]] || return 0
        domain=$NODE_DOMAIN; suggested=http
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
    if [[ $COMPONENT == node && $TLS_METHOD == http ]]; then
        if $NODE_HTTP_REDIRECT; then
            info 'После установки TCP 80 будет обслуживать HTTP-редирект и проверку Let’s Encrypt.'
        elif [[ -n $PANEL_IP ]]; then
            info 'Для HTTP-01 TCP 80 временно открывается во время выпуска и продления сертификата; затем снова закрывается.'
        fi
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
    elif [[ $TLS_METHOD == http ]]; then
        if [[ $COMPONENT != node || ! -f $STATE || $(get nodeHttpRedirect 2>/dev/null) != True ]]; then port_free 80; fi
    fi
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
    rows = json.loads(subprocess.run(
        ['ip', '-j', 'address', 'show', 'scope', 'global'],
        capture_output=True, text=True, check=True, timeout=5,
    ).stdout)
except (OSError, ValueError, subprocess.SubprocessError):
    rows = []
for row in rows:
    for info in row.get('addr_info', []):
        local = info.get('local')
        if not isinstance(local, str):
            continue
        try:
            address = ipaddress.ip_address(local)
        except ValueError:
            continue
        if address.is_global:
            print(address)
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
certbot_version() {
    python3 -I -c 'import sys; print("5.12.0" if sys.version_info >= (3, 11) else "5.11.0")'
}
certbot_ready() {
    local binary=$1 version=$2 plugins actual
    [[ -x $binary ]] || return 1
    actual=$("$binary" --version 2>/dev/null) || return 1
    [[ $actual == "certbot $version" ]] || return 1
    plugins=$("$binary" plugins --authenticators --config-dir "$ACME_ROOT/config" --work-dir "$ACME_ROOT/work" --logs-dir "$ACME_ROOT/logs" 2>/dev/null) || return 1
    grep -Fxq '* dns-gcore' <<< "$plugins" && grep -Fxq '* dns-cloudflare' <<< "$plugins"
}
install_certbot_tools() {
    "$1" -I -m pip install --disable-pip-version-check --only-binary=:all: --no-deps --require-hashes -r /dev/stdin <<'TOOLS'
pip==26.3.1 --hash=sha256:5a08f47025d7d2502ca1434017098ba9ad26ab253cbfde8065aa4accc0d22afb
setuptools==84.2.1 ; python_version < "3.12" --hash=sha256:ca140b45d5325a9478f880e351484f62fef15f336462e449ca0c03c873d589c2
TOOLS
}
prepare_certbot() {
    local version environment
    version=$(certbot_version) || return 1
    environment="$ROOT/tools/certbot-$version"
    if ! certbot_ready "$environment/bin/certbot" "$version"; then
        package_step 'Пакеты для ACME' update -o APT::Update::Error-Mode=any || return $?
        package_step 'Python venv и OpenSSL' install python3-venv openssl || return $?
        step 'Среда Certbot' python3 -m venv "$environment" || return $?
        step 'Инструменты установки Certbot' install_certbot_tools "$environment/bin/python" || return $?
        step 'Certbot и DNS-плагины' "$environment/bin/python" -I -m pip install --disable-pip-version-check --only-binary=:all: \
            "acme==$version" "certbot==$version" "certbot-dns-cloudflare==$version" certbot-dns-gcore==0.1.8 || return $?
        step 'Проверка зависимостей Certbot' "$environment/bin/python" -I -m pip check || return $?
        step 'Проверка Certbot и DNS-плагинов' certbot_ready "$environment/bin/certbot" "$version" || return $?
    fi
    CERTBOT="$environment/bin/certbot"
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
        prepare_certbot || return $?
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
        local -a site_options=()
        if $NODE_SITE_LOOPBACK; then site_options+=(--node-site-loopback); fi
        if $NODE_HTTP_REDIRECT; then site_options+=(--node-http-redirect); fi
        helper node-proxy --directory "$DEPLOY" --domain "$domain" --node-site-mode "${NODE_SITE_MODE:-selfsteal}" --node-site-port "${NODE_SITE_PORT:-443}" "${site_options[@]}"
        step 'Проверка Nginx' compose run --rm --no-deps --entrypoint nginx node-nginx -t
    else step 'Проверка Caddy' compose run --rm --no-deps --entrypoint caddy caddy validate --config /etc/caddy/Caddyfile --adapter caddyfile; fi
    schedule_certificate_renewal
}
schedule_certificate_renewal() {
    local domain=${NODE_DOMAIN:-$DOMAIN} hook service renew_cli
    [[ $TLS_METHOD != auto ]] || return 0
    ACME_ROOT=${ACME_ROOT:-$ROOT/acme/$PROJECT}
    install -d -m 0700 "$ACME_ROOT"
    if [[ $TLS_METHOD != existing ]]; then
        if [[ -z $CERTBOT ]]; then
            local version
            version=$(certbot_version) || return 1
            CERTBOT="$ROOT/tools/certbot-$version/bin/certbot"
            if ! certbot_ready "$CERTBOT" "$version"; then
                CERTBOT="$ROOT/tools/certbot/bin/certbot"
                [[ -x $CERTBOT ]] || return 1
            fi
        fi
        hook="$ACME_ROOT/deploy-hook.sh"; renew_cli="$ACME_ROOT/renew.sh"
        printf '#!/usr/bin/env bash\nset -eu\nexport REMNACUST_ROOT=%q\nexec /usr/local/bin/remnacust renew-%s-certificate --yes\n' "$ROOT" "$COMPONENT" > "$hook"
        local -a renewal_hooks=() renewal_auth=()
        if [[ $COMPONENT == node && $TLS_METHOD == http && -f $STATE && $(get nodeHttpRedirect 2>/dev/null) == True ]]; then
            renewal_auth=(--cert-name "$domain" --webroot --webroot-path "$DEPLOY/acme-webroot")
        elif [[ $COMPONENT == node && $TLS_METHOD == http ]]; then
            renewal_auth=(--cert-name "$domain" --standalone)
        fi
        if [[ $COMPONENT == node && $TLS_METHOD == http && -n $PANEL_IP && " ${renewal_auth[*]} " != *' --webroot '* ]]; then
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
        { printf '#!/usr/bin/env bash\nset -eu\nexec '; printf '%q ' "${renewal_command[@]}"; printf 'renew --quiet --config-dir %q --work-dir %q --logs-dir %q --deploy-hook %q' "$ACME_ROOT/config" "$ACME_ROOT/work" "$ACME_ROOT/logs" "$hook"; if ((${#renewal_auth[@]})); then printf ' %q' "${renewal_auth[@]}"; fi; if ((${#renewal_hooks[@]})); then printf ' %q' "${renewal_hooks[@]}"; fi; printf '\n'; } > "$renew_cli"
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
    local -a site_options=()
    if [[ $PANEL_IP == managed ]]; then PANEL_IP=$(python3 -c 'import json;print(json.load(open("/etc/remnacust-node-firewall/state.json"))["panel"])') || return $?; fi
    if [[ -z $PANEL_IP ]]; then
        node_acl_without_panel || return $?
        info "IP панели не задан: правила доступа не добавляются. Доступ к TCP $PORT настройте в своём firewall."
        return 0
    fi
    if [[ -n $STATE && -f $STATE ]]; then
        https_port=$(python3 -c 'import json,sys;s=json.load(open(sys.argv[1]));print(s.get("nodeSitePort",443) if s.get("nodeSiteMode")=="standalone" else 0)' "$STATE") || return $?
    fi
    if [[ $https_port != 0 && $(get nodeHttpRedirect 2>/dev/null) == True ]]; then site_options+=(--http-redirect); fi
    local api_port inbound_port
    api_port=$(get apiPort) || return $?
    inbound_port=$(python3 -c 'import json,sys;s=json.load(open(sys.argv[1]));print(s.get("nodeInboundPort",8443) if s.get("nodeSiteMode")=="standalone" else "")' "$STATE") || return $?
    local -a control_options=(--api-port "$api_port")
    [[ -z $inbound_port ]] || control_options+=(--inbound-port "$inbound_port")
    if [[ $https_port != 0 || ( -n $NODE_SITE_MODE && ( -f /etc/ufw/applications.d/remnacust-node-site || -f /etc/remnacust-node-firewall/state.json ) ) ]]; then
        python3 -I "$HELPER_ROOT/node_firewall.py" site --https-port "$https_port" "${site_options[@]}" || return $?
    fi
    command -v nft >/dev/null || package_step 'Сетевая защита ноды' install --no-install-recommends nftables || return $?
    python3 -I "$HELPER_ROOT/node_firewall.py" apply --panel "$PANEL_IP" --https-port "$https_port" --owner-root "$ROOT" "${control_options[@]}" "${site_options[@]}" || return $?
    info "Ping разрешён с $PANEL_IP. Ограничений по портам в этом правиле нет."
    info 'Отмена ограничения: python3 /etc/remnacust-node-firewall/guard.py remove'
}
optimize_node_host() {
    [[ $COMPONENT == node && $ROOT == /opt/remnacust && $DRY_RUN == false ]] || return 0
    case "$ACTION" in install-node|upgrade-node|migrate-remnawave-node) ;; *) return 0 ;; esac
    info 'Настройка сетевых параметров хоста ноды'
    if ! bash -s -- auto >> "$LOG" 2>&1 <<'REMNACUST_NODE_OPTIMIZER'
#!/usr/bin/env bash
set -euo pipefail

action="${1:-status}"
level="${2:-balanced}"
config=/etc/sysctl.d/99-z-xera-node-optimizer.conf
state=/var/lib/xera-node-optimizer

if [[ ! -r /proc/sys/kernel/ostype ]] || [[ $(cat /proc/sys/kernel/ostype) != Linux ]]; then
    echo 'Run this command on a Linux node host.' >&2
    exit 1
fi
if [[ -f /.dockerenv ]]; then
    echo 'Run this command on the VPS host, not inside a container.' >&2
    exit 1
fi

keys=(
    net.ipv4.tcp_keepalive_time net.core.somaxconn
    net.ipv4.tcp_max_syn_backlog net.core.rmem_max net.core.wmem_max
    net.ipv4.tcp_rmem net.ipv4.tcp_wmem
    net.ipv4.tcp_congestion_control
)
declare -A baseline=()

has_key() {
    [[ -e /proc/sys/${1//./\/} ]]
}

profile() {
    case "$level" in
        none) return 0 ;;
        safe)
            cat <<'VALUES'
net.ipv4.tcp_keepalive_time=600
VALUES
            ;;
        balanced|performance)
            if [[ $level == balanced ]]; then
                cat <<'VALUES'
net.ipv4.tcp_keepalive_time=600
net.core.somaxconn=4096
net.ipv4.tcp_max_syn_backlog=4096
net.core.rmem_max=16777216
net.core.wmem_max=16777216
net.ipv4.tcp_rmem=4096 131072 16777216
net.ipv4.tcp_wmem=4096 65536 16777216
VALUES
            else
                cat <<'VALUES'
net.ipv4.tcp_keepalive_time=600
net.core.somaxconn=8192
net.ipv4.tcp_max_syn_backlog=8192
net.core.rmem_max=33554432
net.core.wmem_max=33554432
net.ipv4.tcp_rmem=4096 131072 33554432
net.ipv4.tcp_wmem=4096 65536 33554432
VALUES
            fi
            if [[ $level == performance ]] &&
                grep -qw bbr /proc/sys/net/ipv4/tcp_available_congestion_control 2>/dev/null; then
                printf '%s\n' 'net.ipv4.tcp_congestion_control=bbr'
            fi
            ;;
        *) echo 'Level must be safe, balanced or performance.' >&2; exit 2 ;;
    esac
}

load_baseline() {
    local key value
    baseline=()
    if [[ -f $state/baseline ]]; then
        while IFS='=' read -r key value; do
            [[ -n "$key" ]] && baseline[$key]=$value
        done < "$state/baseline"
    else
        while IFS='=' read -r key value; do
            [[ -n "$key" ]] && baseline[$key]=$value
        done < <(capture)
    fi
}

desired() {
    local key value current target
    while IFS='=' read -r key value; do
        if ! has_key "$key"; then
            printf 'Skipped unsupported key: %s\n' "$key" >&2
            continue
        fi
        current=${baseline[$key]:-}
        [[ -n $current ]] || continue
        case "$key" in
            net.ipv4.tcp_keepalive_time)
                (( current > value )) || continue
                ;;
            net.ipv4.tcp_rmem|net.ipv4.tcp_wmem)
                read -r -a parts <<< "$current"
                read -r -a target_parts <<< "$value"
                (( ${#parts[@]} == 3 && ${#target_parts[@]} == 3 )) || continue
                (( parts[2] < target_parts[2] )) || continue
                value="${parts[0]} ${parts[1]} ${target_parts[2]}"
                ;;
            net.ipv4.tcp_congestion_control)
                [[ $current != "$value" ]] || continue
                ;;
            *)
                (( current < value )) || continue
                ;;
        esac
        printf '%s=%s\n' "$key" "$value"
    done < <(profile)
}

capture() {
    local key
    for key in "${keys[@]}"; do
        if has_key "$key"; then
            printf '%s=%s\n' "$key" "$(sysctl -n "$key")"
        fi
    done
}

restore_runtime() {
    local key value
    while IFS='=' read -r key value; do
        [[ -n "$key" ]] || continue
        sysctl -w "$key=$value" >/dev/null || return 1
    done < "$1"
}

rollback_profile() {
    [[ -f $state/baseline && ! -L $state && ! -L $state/baseline && ! -L $state/original.conf && ! -L $config ]] || {
        echo 'No safe baseline to restore.' >&2; return 1;
    }
    if [[ ! -e $config ]]; then
        rm -rf -- "$state"
        echo 'No active XERA profile remains.'
        return 0
    fi
    [[ $(head -n 1 "$config") == '# XERA node optimizer:'* ]] || {
        echo 'The sysctl file is no longer managed by XERA; refusing to overwrite it.' >&2
        return 1
    }
    load_baseline
    local key value
    while IFS='=' read -r key value; do
        [[ -n "$key" && -v baseline[$key] ]] || continue
        sysctl -w "$key=${baseline[$key]}" >/dev/null
    done < "$config"
    if [[ -f $state/original.conf ]]; then
        cp -p "$state/original.conf" "$config"
    else
        rm -f "$config"
    fi
    rm -rf -- "$state"
    echo 'Original runtime values and sysctl configuration restored.'
}

ensure_conntrack() (
    local key=net.netfilter.nf_conntrack_max minimum=131072 current
    local conf=/etc/sysctl.d/99-z-remnacust-conntrack.conf
    local module=/etc/modules-load.d/remnacust-conntrack.conf
    local backup=/var/lib/remnacust-conntrack
    has_key "$key" || modprobe nf_conntrack || return 1
    current=$(sysctl -n "$key") || return 1
    [[ $current =~ ^[1-9][0-9]{0,9}$ ]] || return 1
    if (( current > minimum )); then
        echo "Preserved $key=$current"
        return 0
    fi
    [[ ! -L $conf && ! -L $module && ! -L $backup && ! -L $backup/original ]] || return 1
    [[ ! -e $conf || ( -f $conf && $(cat "$conf") == "$key=$minimum" ) ]] || return 1
    [[ ! -e $module || ( -f $module && $(cat "$module") == nf_conntrack ) ]] || return 1
    install -d -m 700 "$backup" || return 1
    [[ -e $backup/original ]] || printf '%s\n' "$current" > "$backup/original" || return 1
    [[ -d /etc/modules-load.d ]] || install -d /etc/modules-load.d || return 1
    [[ -d /etc/sysctl.d ]] || install -d /etc/sysctl.d || return 1
    staged='' loader='' created=false
    trap 'rm -f -- "$staged" "$loader"' EXIT
    if [[ ! -e $module ]]; then
        loader=$(mktemp /etc/modules-load.d/.remnacust.XXXXXX) || return 1
        printf '%s\n' nf_conntrack > "$loader" && chmod 644 "$loader" && ln "$loader" "$module" || return 1
        created=true
    fi
    if [[ ! -e $conf ]]; then
        if ! { staged=$(mktemp /etc/sysctl.d/.remnacust.XXXXXX) &&
            printf '%s\n' "$key=$minimum" > "$staged" && chmod 644 "$staged" && ln "$staged" "$conf"; }; then
            if $created; then rm -f -- "$module"; fi
            return 1
        fi
    fi
    if (( current < minimum )) && ! sysctl -w "$key=$minimum"; then
        if [[ -n $staged ]]; then rm -f -- "$conf"; fi
        if $created; then rm -f -- "$module"; fi
        return 1
    fi
    [[ $(sysctl -n "$key") == "$minimum" ]]
)

case "$action" in
    diagnose)
        printf 'Kernel: '; uname -sr
        printf 'Uptime: '; uptime -p
        printf 'Load: '; cat /proc/loadavg
        awk '/MemTotal:|MemAvailable:/ {printf "%s %s %s\n", $1, $2, $3}' /proc/meminfo
        if [[ -r /proc/net/sockstat ]]; then
            grep -E '^(sockets:|TCP:)' /proc/net/sockstat || true
        fi
        if command -v ss >/dev/null 2>&1; then ss -s; fi
        if command -v docker >/dev/null 2>&1; then
            docker ps --filter name=remnanode --format 'Node container: {{.Names}} {{.Status}}' 2>/dev/null || true
        fi
        ;;
    status)
        if [[ -r $config ]]; then
            head -n 1 "$config"
        else
            echo 'Profile: not applied'
        fi
        capture
        ;;
    preview)
        profile >/dev/null
        load_baseline
        echo "Profile: $level"
        if [[ $level == none ]]; then
            if [[ -f $state/baseline ]]; then
                echo 'Applying this level will restore the original values captured before XERA optimization.'
            else
                echo 'No XERA optimization is applied; nothing will change.'
            fi
            exit 0
        fi
        desired_values=$(desired)
        while IFS='=' read -r key value; do
            [[ -n "$key" ]] || continue
            printf '%s: %s -> %s\n' "$key" "$(sysctl -n "$key")" "$value"
        done <<< "$desired_values"
        if [[ -f $config && $(head -n 1 "$config") == '# XERA node optimizer:'* ]]; then
            while IFS='=' read -r key value; do
                [[ -n "$key" && -v baseline[$key] ]] || continue
                if ! grep -Fq "${key}=" <<< "$desired_values"; then
                    printf '%s: %s -> %s (restore previous profile)\n' "$key" "$(sysctl -n "$key")" "${baseline[$key]}"
                fi
            done < "$config"
        fi
        echo 'Only sysctl values change; Xray, Docker, routes, firewall and SSH are untouched.'
        ;;
    apply|auto)
        [[ $EUID -eq 0 ]] || { echo 'Root is required.' >&2; exit 1; }
        command -v flock >/dev/null || { echo 'flock is required.' >&2; exit 1; }
        exec 9>/run/xera-node-optimizer.lock
        flock -x 9
        if [[ $action == auto ]]; then
            ensure_conntrack || { echo 'Cannot confirm conntrack configuration.' >&2; exit 1; }
            if [[ -e $config || -e $state/baseline || -L $config || -L $state ]]; then
                echo 'Existing optimizer settings preserved.'
                exit 0
            fi
            level=$(awk '
                /^MemTotal:/ { total=$2 }
                /^MemAvailable:/ { available=$2 }
                END { print (total < 2097152 || available * 100 <= total * 15) ? "safe" : "balanced" }
            ' /proc/meminfo)
        fi
        if [[ $level == none ]]; then
            if [[ -f $state/baseline ]]; then rollback_profile; else echo 'No XERA optimization is applied.'; fi
            exit 0
        fi
        [[ ! -L $config && ! -L $state && ! -L $state/baseline && ! -L $state/original.conf ]] || {
            echo 'Symlink in state path.' >&2; exit 1;
        }
        if [[ -f $state/baseline && -f $config &&
            $(head -n 1 "$config") != '# XERA node optimizer:'* ]]; then
            echo 'The sysctl file is no longer managed by XERA; refusing to overwrite it.' >&2
            exit 1
        fi
        profile >/dev/null
        install -d -m 700 "$state"
        if [[ ! -e $state/baseline ]]; then
            capture > "$state/baseline"
            chmod 600 "$state/baseline"
            if [[ -e $config ]]; then
                cp -p "$config" "$state/original.conf"
            fi
        fi
        load_baseline
        previous=$(mktemp)
        staged=$(mktemp /etc/sysctl.d/.xera-node-optimizer.XXXXXX)
        plan=$(mktemp)
        trap 'rm -f "$previous" "$staged" "$plan"' EXIT
        capture > "$previous"
        if [[ -f $config ]]; then
            while IFS='=' read -r key value; do
                [[ -n "$key" && -v baseline[$key] ]] || continue
                if ! grep -Fq "${key}=" "$previous" && has_key "$key"; then
                    printf '%s=%s\n' "$key" "$(sysctl -n "$key")" >> "$previous"
                fi
            done < "$config"
        fi
        { printf '# XERA node optimizer: %s\n' "$level"; desired; } > "$staged"
        cp "$staged" "$plan"
        if [[ -f $config ]]; then
            while IFS='=' read -r key value; do
                [[ -n "$key" && -v baseline[$key] ]] || continue
                if ! grep -Fq "${key}=" "$staged"; then
                    printf '%s=%s\n' "$key" "${baseline[$key]}" >> "$plan"
                fi
            done < "$config"
        fi
        chmod 644 "$staged"
        if ! sysctl -p "$plan"; then
            restore_runtime "$previous" || true
            echo 'Apply failed; previous runtime values restored.' >&2
            exit 1
        fi
        if ! mv -f "$staged" "$config"; then
            restore_runtime "$previous" || true
            echo 'Could not save the sysctl profile; previous runtime values restored.' >&2
            exit 1
        fi
        echo "Applied $level. Run rollback to restore the original values."
        ;;
    rollback)
        [[ $EUID -eq 0 ]] || { echo 'Root is required.' >&2; exit 1; }
        command -v flock >/dev/null || { echo 'flock is required.' >&2; exit 1; }
        exec 9>/run/xera-node-optimizer.lock
        flock -x 9
        rollback_profile
        ;;
    *) echo 'Usage: optimizer.sh {diagnose|status|preview|apply|auto|rollback} [none|safe|balanced|performance]' >&2; exit 2 ;;
esac
REMNACUST_NODE_OPTIMIZER
    then
        info "Не удалось подтвердить сетевые настройки хоста. Нода установлена. Проверьте журнал $LOG"
    else
        info 'Настройки хоста проверены. Существующий профиль оптимизации сохранён при его наличии.'
    fi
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
        if [[ $COMPONENT == panel ]]; then compare_options=(--state "$STATE" --environment-source "$WORK/compose.environment.json"); fi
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
    optimize_node_host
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
import json,shlex,sys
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
files=s.get('composeFiles',[])
setup_command=''
if s.get('component')=='panel' and files and s.get('project') and s.get('mainService'):
 args=['docker','compose','--project-name',s['project'],'--project-directory',directory]
 for file in files:
  args.extend(['-f',file])
 args.extend(['exec','-T',s['mainService'],'node','/opt/app/dist/admin-setup-token.js'])
 setup_command=shlex.join(args)
for value in [directory,panel,sys.argv[3] or s.get('nodeDomain',''),s.get('apiPort') or s.get('nodePort') or s.get('port') or sys.argv[4] or env.get('NODE_PORT',''),s.get('proxy',sys.argv[5]),tls.get('method',sys.argv[6]),tls.get('certificate',sys.argv[7]),tls.get('key',sys.argv[8]),', '.join(files),', '.join(subscriptions),setup_command]:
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
            completion_row 'Пароль аккаунта:' 'От 24 символов: A–Z, a–z и цифры'
            if [[ -n ${details[10]} ]]; then
                completion_row 'Токен настройки администратора:' 'Если форма запрашивает токен, выполните команду и вставьте полученное значение'
                completion_row 'Команда на сервере:' "${details[10]}"
            fi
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
                completion_row 'Адрес API ноды:' "$address"
            done <<< "$addresses"
        else completion_row 'Адрес API ноды:' 'Публичный IP этого сервера'; fi
        completion_row 'Порт API ноды:' "TCP ${port:-2222}"
        completion_row 'Нода в панели:' 'Ноды → создать/редактировать → адрес API, порт API и профиль'
        completion_row 'Прямой хост:' 'адрес ноды и порт входа Xray'
        completion_row 'Хост в каскаде:' 'публичный адрес и порт первого прокси'
        completion_row 'PROXY protocol:' 'acceptProxyProtocol=true только когда предыдущий прокси отправляет PROXY'
        completion_row 'SSH:' 'Отдельный порт доступа к серверу; установщик его не меняет'
        [[ -z $node_domain ]] || completion_row 'TLS/XHTTP домен:' "$node_domain"
        local site_mode site_port inbound_port
        site_mode=$(python3 -c 'import json,sys;print(json.load(open(sys.argv[1])).get("nodeSiteMode","selfsteal"))' "$STATE")
        if [[ $site_mode == standalone ]]; then
            site_port=$(get nodeSitePort); inbound_port=$(get nodeInboundPort)
            completion_row 'Публичный HTTPS-сайт:' "https://$node_domain:$site_port/"
            completion_row 'Вход Xray в профиле:' "TCP $inbound_port"
            if [[ $(get nodeHttpRedirect 2>/dev/null) == True ]]; then
                completion_row 'HTTP-редирект:' "домен и IP на TCP 80 → https://$node_domain:$site_port/"
            fi
            local loopback_port
            if loopback_port=$(get nodeSelfstealPort 2>/dev/null) && [[ -n $loopback_port ]]; then
                completion_row 'Локальный HTTPS Selfsteal:' "127.0.0.1:$loopback_port"
                completion_row 'REALITY target:' "127.0.0.1:$loopback_port · xver: 0"
            else
                completion_row 'REALITY target:' "127.0.0.1:$site_port · xver: 0"
            fi
        elif site_port=$(get nodeSelfstealPort 2>/dev/null) && [[ -n $site_port ]]; then
            completion_row 'Локальный HTTPS Selfsteal:' "127.0.0.1:$site_port"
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
# DATA H4sIAAAAAAAC/+y9a3MjyXUgqs/1K2oohQHMgGi8QbJFjTls9gwtNtkm2TMac2huoapAlhpAwSiAbKrNCNvavfdGeOP6F+x9xP0D
# DATA ste61not6S90/6M9r3xVFUj2yBrHrtW2hgAqK/PkyZPnnScP9nf3Dk/2vvf7/NeEf/1ul/7CP/dvq9lutfvqN/m9P+h1v+c3v/cd
# DATA /Ftmi2AOQ37v3+e/zw9f+TvPn+8dH/mf7x3uHe8c+C9ffXawv+sfMGV4X8bzLEmnfqfub/p/EkyXwfzWbzfbPc/bTWe38+TyauFX
# DATA d2v0m38cT6bBTXAd+z+8Wixm2daTJ5fJ4mo5bITp5MlcPf2Rt3cdz2/TaewnmT+L55NksYgjf5H6IXTqB9PIj5JsMU+Gy0XsQ9th
# DATA sEgm+DCJMy8d+YsreHGchPE0i/0oDZeTeLqo+9DcD6+C6WUyvfSTBfY+TRd+MB6nN3HU8Dxf/r2cx8FkOI497/Qq9gkNo1E8T/3P
# DATA 42k8D8b+y+UQuvcPZAjoKPBH8ziuE4TjeLTQw4/SuZelo8VNMI8J9HRxFc/918k0ynyA9Sadv87qfjaLw2SUhADMrR/FWXI55SlD
# DATA J8t57IVpCpiAeQK2bwBpMMcYBptMltNkcesnU/4hgBGh02m8wH79LJ4Denw1foMnJKBlCJs/SbOFXwLgbB6EC4SHIfTxqYLLA7gW
# DATA wWtofhPc+rfpck6zj9IJQpxdqZ4I2TFBRp00fP+zW4B6upgH2aLu4YvlKOXxkukinkaMh0ugrQC+x/nxvMJ4gEOkCqRMQnEAk0kv
# DATA 58FkfR06miDgiFMkASC6IIFW2J1ZJsQLdpIsMn8JOMwAcV9dxYD5GBcqeI294isacXV8hK/OYyCUORIYDCVA1pHMvNkcpgYYOHpg
# DATA 0vbiG1gXV8ECZ+5d4f5BjFoYt3YDb4ICfH5V8DO/ZJKEHiZ+MsIugZ6yq1pdDwFzCOPkGl9ezkPsMgKimgNxTf3LeEE7h170bmBB
# DATA 4Kv1KraxVl0PD68DIn2ALWTosJMp0OmNR3DKAsFGQDh1d6+n6Y3uN0qxzwx7BvzimjyLr+Mx7ouMX8Eh7qMpGGURhwumIGJOmceb
# DATA 6QbIdhEDS/KrrZofZLDoC9rLzMLSqTMdhrLarsFMYLk9hJB4jmIIN1dJeOVfAhIzAn8cXwI4xMoyYpjCy+rW0nnQ5xPakFEyunXG
# DATA g6nuwF6GjRMhgx3C9EaAQEBjBOQ2jZDckF6JViuaMhJGi5dMYOLXMTLBDEgqwo0F7RfxfBowA9VbBUeVtajjKsP3W0/Rw00CtDkD
# DATA 3hjhSMBPAaIJkP11kIwDYJe0b5h7RNbKpF4yDdP5LAX2hRvgRTC9tRsUaBX/dxUHc9j8sA0ALV4MHSznwSV8HTJq5nG2HC9w4hZn
# DATA hM6/AFYOE6rnOKLZ2wB5hOvpssiszgvI3QKSbv0RzIrXCec4TJeLhhYHK+QAyyrE8WtaEl7LBAYUHNNkxvGCACdccwdBCNsiw02B
# DATA bRTbRtKEYX2cEEA2joOMJVfm2VtzkVpdNT5AZmlO4wgfWC+WOUQ8hMhsCdSMmCQ0xWZaNhhMDZkhB08A01IKlmcfWe5fLBPAMz3j
# DATA pUOyQTadE1sACRJuEilmYrGjkQuIwu98OZ0KbucKMx5tC34FmAR3DrCcYhsgWaBkWYYlS8/iutVhXbxAmgGOeL0SpHnuri6bvbim
# DATA ggQG3rsPeNzlUz8dRzB1EdGgT8CaoCyA9vevJ1IWjZxd8S7h5iCYgsyRKQBXOplhOz9LJrBUc/8yDcYZYQSoIslgpgAZvA0Mw0BC
# DATA qpJGtMxBwfTygNUr+X4VZB4TLG5gZPOrXxRmqfYOvEYj4iouQfijqDLanJA3MKEwQUkAL2Us+oE3JgtiY8iFkLlCDxZ/VbuPsR6y
# DATA JjVKUffDTveOX5z4O4fP/N2jw2f7p/tHhyee12z4z4DTTrljaLZ2anH5NRb2tMRqdh01vwc3IPamdeQ1YMcZiPs4APi12FkfJyD+
# DATA x8GNiLdgNqP9mVMhPaVC4i6Fxc7iSYLoWIa4sSZB9lpAj0GxJdZuQ47MWI9IXJy2oOA74jUg5ugpyH1/L4ChpAmrv1EEW5pWO/PX
# DATA QOStQas1eSHO1gj1a7hqoAKAGFojFjtESRQlsMOXMH9UEtL5ZTBNfhYohJ+m/hoLROiCIWMkKWNgNAdBh+paFMxIlccvM5AdaiHw
# DATA HQ/lHTD07Ip4BDEgFh1KwBvRXBfsAsZZgggzR74w9eI3oBXTe8xALDlEwAEqZMcGAri1wdcEJg9k2zhBBo+vIPD8aW0YsHBao4Ht
# DATA VqQBrIUgxefQAn9ZE0TEiYALom2qR5SFtjqnvj1RZOSxIBiY7Cy4BOFcxHFEBEIKF5sdIKJYLIhw8mzM3aTLccRKK2o9EbD5cAEk
# DATA C1Ao7SWBr+NEaQuwMCNcCdJNhNSQymF/YguzPrAJ6n78JoxhkeM3cbhciA2Hu9pDhgYaFJKPqE8sfkHlvg5YKcb1einzRCIAlWS8
# DATA BLaoOYXncIoqTTY1MthmG6ArKwmvVR8RNcz7WT9EwYm6A6guYPCQVk5LhXbVNbAUlJUZ2A3jsawDYOg6zhM67k/c6Ug7M2sCxBHi
# DATA KQ4uHXtI9tirMhzSuVbl2SxA5SsWu4rMO2VMBqQ6Qp/zdHl5BfxfY1REMq83yAAfTLdpNopFYrMSK4Y0ww94YUmmR7mOuXv6YRSA
# DATA DAdcz8bBLbCKnRlOap7gMh2QlnyYgtkJLEOpD/GbBRIHzZesBlm4gMebIj8hfENHk2QK34DErhOSzt4oDhbafELVXo8Muzuwxjak
# DATA NqXxtYrvLWCBWLALjoKFqBc0bZCvczRMb0nuKI7jV4VYhS7sScgLidh7ouJEygJTbDUjFsk4pT6oX8OOlSBhSK/AUEI5lICo5WXx
# DATA lSPEsO39Edp91jqAHM3IKghg2Ix4Jk0SVbaApAus84yYsZEvgQe7dVlns5oxDguD5iQzF+ppEseLjMcP5/B0zgpOq+GfsBq3C5qQ
# DATA SPM1S7NbY+PbYUMs8NGuBs4GjycObycnBm9He5PSNkgWKIaOhj+NiWtj92ZXTdPpuqhlqtPAYrYniwAZVuTvK3SZly0U8j5kJpzQ
# DATA M7AJkzAJxl6meohQiWCtLMAtmV6CjEP1WRpk/jCNYB+lRbtFD5QpLZ1xgNjH7R4uUYETk22CSBiD9b0EUwl11lgMwIxsN9gXZP0E
# DATA kxTaWRYYTpr4qbAV1YVan5PbDNf3IBnOA2RkaywNhRMbpUH2phYZIks9LUupFZIQKH3pOBaKrwY1RJ28HSkUTGFRgB/I2gB3C18H
# DATA l8zYXwQ/BRTsApNKp9q1x3qk8CKjAsAA1NyzmtPeHtZYeQcqn7JexexUmQEaYPG3ASIL4+KWBzIDfZpFWOAXyYaWi4EDDUK3FTmU
# DATA FYSIMiBIfhiTB/EA1LzjreWgWBOiwa2WwqBvAC4hVNgY2BQ1M2A4gMxQveRVX4P5H4+RsU8jYB4ZrTGjBlRRkHIKB8o6FGMNV4Ab
# DATA e9UEyeC2hlKYJ8gM26UKsMmyOmsiOHwyjudMh2zfgZ5qXITcDvaQ2bK814ABLMx72CdubqHP3RRYQzZL2RPCDMZhJInbI5GUoGg8
# DATA 9vLG5TSOldORVPdFjBiGzToeC+mMGEozU2LONQKLzFprMHJopbZbhyfK5E7YBA45W5CnhHyj6RiapWjTaU3B8WwsQC2LmczVjlPd
# DATA VjIvv1kJpTyR8fpsOZ9hz4s0ZYVbHqBNa9w46AxVHjlFucp1YimZgFWgCEQmm9wuyLgnPfOyuykZWpjVcyTPNwFuirpfto6eFviW
# DATA +qCNMn+UjEmPytIQ5XjEm1VWkx+Ku1PQzv7FOL+12GsdgfAStHGY4XYaTNgv4o2T6Wvk2cuhRo3SBbTuv9KLL06PuqeE6BB99otk
# DATA grpHFCwC5SURw5RMWCaFEVioYCktbuJ4ykj2bBgsjz1gN3PQy9ujDKtE4w4FaTVfeVLnmYde13msNoEfLBcpACzTY8urOLIznMfD
# DATA 3QeJu03zHE87MbNgomfVbvifBRlwpJfa+EBjcQesP/bq+pcUK4hK1CUiRvVYqWzoR0AZU/D4vlS+UEQzhSRgBtcpmydKc2N6WiD5
# DATA eZYfAptP4oXyq6jx4zdo3ySopQagKaADg/zRy+k4mSTYh+snVjylaN2JCQrmCejqvB7K/4U2kbEVySyV7+Q/tcAh2ceeXumJfVlT
# DATA 8jOSQEFBBx+yRbIAm4A1b9N5fn4gpqfpDZjAl+z8nnuyJujnDRIOBGhHMe6L62DMUjkzKB3eutYfLO/XYFKiSoy2TZ3QIlo/G68O
# DATA UJmJIYAJi+EXVqS13Wo7jEDcjVEjCmQlVOiOILxBP5OEidCPACRDYRwFjSjoucHFR5NpCstSJBjmvhiivAquxU85YWPN1V3Behgv
# DATA M1iGMdsVABfxceUPpegLcjrgh8mY+S22M/5PZMbiGLLoVIVp0AN4S7jwFP1neYMBt6M26ci1gtxqnrBOJnKBMeyJ+UcMS68bUQZJ
# DATA m6uldoo7QOYWzZOp+pNlhkIOV8bGBGwIWqBhfBWMR3XZ3fQT+xoSdNOyNxBBqdM2prnR1AERV8mQXBiAdtowypBnLxiHzjzqUU8j
# DATA jszEgXIy8Ucn5JPn9bpKZix44M0Gxr4V1sSlAb0zuYfJPFxOUO9Hjd4JbyOFoIYuPs/YoVBiLjBv9Fb6/gkpiOIkdaPYT9HTQiKk
# DATA 1fSQsCiqAAjHwFsWzG8BvE4DOQhGwvD9Vxw0YuP7mLfqc0TNDsin9V0C+BrVR+jzgDbiYeosG4pOII4hymXQbCMt5lFDGo1i9gDA
# DATA cFfTdJxeovgACzKgEIPBj+X2ge3uj5ZjkN5johiY7KXsC2mPhg8oXa2WEjpf7b88shjGYg52P/QZgfHK4Z52038GKJgM4fXW5mYf
# DATA d5On/N/kYlXEoYg0RncQoyh0kABDohRXc9DBYd5YxA1cDlnnKGuAaMCpSjQQlousByD6YQKSIz+IgzFfjea7bhEOzdivorXHaGc2
# DATA CkrqPEyIVIQRlwhFIl6Uzai2gh6a35osANmpl4XjIJnQTChAvxBBReLLN2kKgGDH2W6bVGQDsgYOP8dT5KpkMAIrR1XbVmhJF6nz
# DATA NidumsyZxmC3VgSZMjONzcKSeeXYhLXrNnyzX79UySS77DAzUkdWNpdtoiYlErmSOQoMCxQdP004moaIg22SLCflrHmazcCsT5fZ
# DATA mHJdPMtNBb9IjAdpOkYvvKTE3OvMeuq9juMZrhZ6r3Gz8u/MWLTS56pJqPBMbz30kiiF5FpHXCKx0zGYNFdKtzCegQlUMBlF9wAg
# DATA +AuGYKGGHH0D9Cif2lMC45I2DhhqJn6wwscFrVLlqXb93HoZOQUCB6GEDKSoaSqfUfwYpNpLgqqDp7YA9kOBf9h9s1mKzG5u3ICS
# DATA ZMDhJVRtRzHqvz2bzF4oTU50YMmjKqE323tfUEpFt8i7vbRVnYhW6Lwk3hXl8rLpVTGG2NMKgVrUbhmtStAqlsDLSPIzjODa8ryg
# DATA Rkoq+/NQrIeAqFvLdVhKioRmQZKXiMcG6IDdPxhavMbckwgzCjxv+K3GoAwwE6YsMxV4D9iSmCmf2wpuvIFSgcXKI0+QQJ9JtoJ5
# DATA gEaOQiou1tqKrbEGEwtrrGfinJRWSswf2NpcW7SWP60YrZMYH/oCoY3PMXoYDWg+zbI4U0HZwES1rJdvQAaztxsD5byx6/Yuy4lu
# DATA zQM8QBShDJgtEVNd8QOC1BYGYlxJvhXZknVYlstgHo0xgo7aMnq3r3A7oMOcHIFxlDc8OAI/TXP2k403ZWUahewmuGXvoeVVATUf
# DATA TJIEiYvlq9WhpExRFlYWA7DMlYXFR+yUimr+viXsroLsnmAIYIZ4Duu8HJ7wVoZFniIuxA/kiJ78KLbnmMid7SA1gr9yBJa0HG3Q
# DATA XgIyUUhrJq2cPOTszNOy3dV5mDoYxwpPEhWL4hlm9U0XKnDtOok4wQe06ymHbkjRcRKUHMWEuLLbAwA2JH+7ilgqpwurBxOMdqAU
# DATA 0H7zOhp2aJJimPg6HS8nkgeSLVLMOsJnTnhQiW8r3Dv11oLLSyRbjKMmClKDIpr8InMyl5SYFsg95d5kVYoEI2eRAACOopMW+q9I
# DATA qqI3jGGzI0rEN2Ui7GKcssmB4aApmVZly0cRc/h/NSPjcQyDJafgmY2HHMaW+CYaaeS76ggop29LwkNQL0QIPoelKZWAriujxJWr
# DATA 5RazGs/IrQx4LCK+t1J8WQG2CWxDoJt1zHAjblbqr8oNlldBmJamsRGHwGJEEO7qsXIObhLlYJyAzCC9ioJrV7cZ6aoszRde1XiM
# DATA racldFmrS5JPME10xpxX7nxL3rBeEfjRcs5eLdUzd+aFwJfSCUfuiT7JW6rS6YjLcMYnC+J/szkG3s0cLekp62Z1n3g462AgPUHI
# DATA 437ARMPbOJiz49RqknmWD0ipdzOWN0TIYLwTJiy1j5077Fgg8EHoY0gFIwdi7Cm5K8JWpb1ZmJHYIeWdekapvc9byjLZXgROPmAo
# DATA RLtZ6fKrl6+3x4j1H73edRWHJN0Z5O4k5Ui7eGlgG2XpVBI5OLisxkI7xo4cJJlnPE1aKSWKwSxbk0onivkqakZlt5BGGKD+J4o/
# DATA 61RCoxZndK05e3kkP8JaGJfOECo7S7EMMKVVqZxbMgYz5bJhF2wahkFG+hKbfRiexpgAGu/4G2lJnvLWWmnaUTnILPP0ZtC2midP
# DATA h0pV6w9ZY1mxcYdi69CW5HUQNHN8g7zeoFEA+quXaPnTVmHKYJzXWMFjbBl/r5sgWb6gYquw7z+4VQkq5kcemFbYGy3n7GPjlWYX
# DATA rdZgRAX3LRvyQXrKWZMWWiiZgoO1BAGF7mYlbC8r0GN9JZl4khPH21NnYAoZV9mzwvuZeBSi2HhDbmse57cyc8psVEuSk+UttuQh
# DATA m7RogCRTLwRGaXlTQeaD/qUFuzWzLKAeb1Si7SjhwJq3YgMcOwr9jcnEBYU2o1SR8lfrQusIoXIF2idjbFvOzUQHVq5YuonoZkih
# DATA HIfNHLsMNY945S5Ykv9sFsfz9UW6jn85EUqnvils0lmAZMrWNQfHYkqxYDyVxIbL4mWur2yOydXMGUfE0GU5JHarE45pF4iDQyxU
# DATA a5tHcooAdXHi+0AkllvOAgs1cnTb266BRGISOEXtUyjfNEjyThAaeJfehkMd0I3c+EKBielEHHRQo5WDsm2NALEkJmXNZcsJK/PU
# DATA RBkUOtPHW+CZL5ozLAWZpGj7xLBn7KQRzDaxZZ5qDHIumIA0rHspEis8Bws2UsGczEgpFUHVgV8SnGPuzZyBIB8tGuCwyTH7DxPm
# DATA UBmH91CjTKayrzhZUE2LWUl+snUvSpfDxWg55vx844uHhUnH14zlUXDNKfakEQTEHJ/ncoi09qDFCmUrWUlGaF7U/TUHUU4msbe4
# DATA nZG+lnIGGRCXTqUB4gzHAW9+BbvvGvkqirqUM3xxfnCfJ0EbI6AzbybpJNfUAyN4qaDkJYrfoHObpBMR84w95AA4HWaRky8IGGbZ
# DATA aJWuFO05yNViWX2QOY7bbxFQ5o1nZDkK42iJGi2jCj2segAGdzmlrkmG4y8wnqTqkWeetACkMXL7sbMpluQ96xQPzcXz1vY5d4XN
# DATA 0H3iTfRZpcjYG8zKj5vApNIoqyNlhHGE7vI65gBcpXPJ0PZfx7eMXGZ1ielbsVZCsCTPkKnOOTPF0w9ZiQ9B5aM5ACL38UqO1tCh
# DATA smy1/hU74KG3xcuWmKoX54WJBN/ARl8iK1hOiYOKauqc3GCG5SkOiSfaUk7dg+XC4AMzAXbF8Lw4PYVCfcOYjGk3SoJ0M8RUDzyo
# DATA Bau3P3ICS9MCk7Qdl4rZi7WFg3Ggy85LGclhPDbBbNya7BhLGw/DJVpLmafDeiz6AjWUtQsld2Jk+xaxS0OXnrOWmNwh+cSWXNMq
# DATA mmQYzeLFEg+5Kr3SY6uVkjaqpY5CF8KMVEL4BlrszyTRdoXGx/N2vcEKqeSgG8a23enJabRVOwwPvC4X6miZ8QFrbwr5TbwET+yy
# DATA UMO1nqYcErV0O3h7QQdVOViCStytvbNyFCmHpFh7djBOqWs64cp2UXpEddIhy43joxc1Sd2xobcsnlUTL2aoBV6uC7XD7O6UYY2a
# DATA ISVhq6gKkfNyhi5ZzhKQuAjtV7NlNBbm1kT0iUGhqroQkldAjqbl5KFOUURo8yXwlIYvCnwUk1Pi5iqeFgI0yKTi8UinFKggX4R8
# DATA LOakIJJT5nicpaWpgQCW6yQdIzp4cssxp6whs16kIWb3jUQMm6yyIJynWWZ3RMkK9+wD5ggrV1lpveT0smOBpRuHT+HQy9pHoY7U
# DATA eeqYPuCNzipLdMHP5cuuTpb18qljYnfS6Mr6A/ZMvBBVQNBGbhBgQBPIMaKI5RSDCxSIRiegpAKI9QS4GjT8HRPXOI3ZYblm/WZC
# DATA BXjoaR7b6SdI3ZInXHAf6ojL8FblpPAJAj7SRrl205gPuMxjJexMYKrhlQMhJ8ckdiNRGpVCwFEkFUAg1RG4AGdP8FEuzJViextU
# DATA ZT46Yidp204lJy/BU4KUQzbsZyuc78G8LjKkg1LYPfYqq+xsO3tURzPZ/YZPZO+R+m4iM55i5Kk6n8t9c9CnBAuqIsAlKiKctO8V
# DATA UiUwgYwFj5p2+QxWpIawK6ksSQQnEcgBdT54AWxzkkriSPkgKsYbLOQ4DrI3ctFgkJuR5pHDv7qCRgR1yq9l8lUlEpPeCBjwHhpt
# DATA YDmhNc4Wx42aYC7DuVEzSXLkJPFWgI8cQphhXeKr4uEgG8mN9riZZxSGU6UJyONamgVhRqPspQUuIZ29UKlfquRFiueGFLe1iZsP
# DATA mUgSGOZ0AJwl4Ok1pMx4UZWNCDIQXdExX0o2o4VTfdfuZRJuug494sDCM0nKIctRJSJgzAjjSHQoJFFKg/YrqRTesnB/5rd6xDxb
# DATA /fzYT1GfREf/sT5GSabJ/FoLKnNQxXIBc/hKp32AhUboAWrXrv1MK/wm326ufICFeKUn8UoV0WQ0c4gLdYuADelkwRCHNdziOsML
# DATA 6EHbVI6EhRW7TKbaaDWUCZ2Yk6P8rMyEIZtNwz/E86Pz18QvPQsbN3QELbO8fNqpwgAEuoQJgx/VYAFkMeUsGjspSPzhwip/BNV/
# DATA CSb8gYPf6dzCuLa1FZA8QFzDBLkxIw0DGEhEuYyxOZgkOB3O0BMzgtz1E6AhfMoj101TNg9FnyNcZDzeyKYgDApPpk6qmIGcsgNs
# DATA 0IOFZxB862Y3II/NnOn5VXUqNLdUwBNrvJO4Ig15DPAowXIiYpfAsLTtnBqJGgPl85k2IvU4Caa0T30oFhSblPKvPRZOpROWrHbm
# DATA T7lUrHyGBUladCSARoYcaU0c4p5OZSSlBGcsewptfRVx0VmjxrWtRKKbxhZRHpuYKEomJ5wizjZKINu8LN3GEqsrM7cCNu2Uigg6
# DATA Y3EihtWKfGTUx3RGCjWKQv0nDZ+nO/StDkkfKCtCwEcxnHxeW2Gz5HaZSDBk6M7cClXbpz6talVuvJpStkqgRjuLsq+zJWyxa0lY
# DATA WQW/8ScQsKyapiVul1W6PM3WI5WaZLpOJ9MpWfbRmzqlUAACCP/iACiQrVvbgDeDvE6GnhATRutCoievEHRwlFvRyncKCUjW3knz
# DATA u6mulCBJtZaQqjkYaiX7KD1Jl8ZADrdQKrNR2596bK0jedqRBpmsWPwgCgDajQaZE8mU/QYmC4LOTekzDqY+UG7N5LgxjY9iLQPV
# DATA V1NQMbUN7VdUKGEewJiskw5sjOvRPBmNq6Vdp4lYhJQX5p4HWgj4sV1eyS7hoXa6HeMnFrKw6owUj+7E7AdB91MAz2ZXDrtqoYPi
# DATA CyslilRtzOjjMmBkJJeqdAvRW+eeLtXGcU3LlZxX2Hzy45AXgA3VmqeVRg7SiueWnF5gWIxL9T7nDBDY7KNk6qLQPYhizqsivQZ8
# DATA xL1ucoykc086x8JFtK1x44wkVshtDTqACVFxAksnIc8vlinjQ639ph+RljJayDrQCQIhzxdghaaEc+fIzKNQ6FkotGZUmJB6g+aR
# DATA xJk1E+/hmUhFp4S1gVEyx/yPZBJrw8EINOEw0PVKelFnPlnDrBmby8uDa1Llw6WE/EyvGrsdG7ue5EsAODNt4jJQ6H4zfAGfFXaX
# DATA 62zRjjezHxFfenuhc1bqRKDGRBaURoRKg9AD0DRxLsV9zHLWhob6Ip+ZHjuSVIaFvdDW+tetI1r+X4CuRBZkqutWYOUgp1yhivwb
# DATA DdDJxUX9xfM2G+Sdm9ExG8xrFFVTAntf8NkrJ8Vf5Q7aYYsg5BIOuTNRIBg57UMBiZYBnkazk0SsM3o70xC4ZcAJybp+RzHljjzt
# DATA pA5LfCBQoSeASWXHPxCI9iywBB4sIkSsXVOGMu4DjSPreDEqExTFdMrg2Gm2yJ95L7qJtmVyg7Onc4cFYzknzBYfF4Cxdr0wcTlV
# DATA VrIIbu0udJjpmi98RI6RXDgGycQmeoSIKYODwo7n8jeU7Ipa8Y6SdtJAFOdn6Q3QMhYMBSJTqSXwCpVI0vxmxbkgN9rhyFPFnTJL
# DATA lS3aiNpoqMtR0brWD9gXLCvChUdozGzJIQLStRykuvsAXcJSRAVDBuqIDp8dTAhjw1v3NI6lL5oqVztTfw19bGgemajMGmv2dpxG
# DATA R4J4FD5MyGWX7LJQrG6ZyCpulDHZWDHnm4IxqNpQfhcrGsU+JvH8kmnGrjlFXG3VRuWsaM7gVXlQU784O0np5tANIRoEhT1XZL3W
# DATA AtuMg3M+MDVVN8BsGdychourXHqOgXD4+7aCh9jiiE76seOEAo9gLQBrjtgQWI4jjzxlRr3CUGWSLin1njUsUJXHS4RLTtPlzwqs
# DATA DJ/ZU9DEugImVGC8/HNKYl/kqo3K4TQt3uPRCBOcckqy2NPIcUoMpUxFw+Q4nI5H5g6Mo5CnU9mr1GanYIGYfp49vtmtWA94nt4G
# DATA Y4lfpVZ6Gp81MrB4Dx5cN3qFnjHWQMDdjSldTK1uAi2Fe9b5uB6vPmVv0ncKxuDBxyW6QTCodalMdc9Sy6WxYdSRiVDUWRoBS+Es
# DATA lrrJFKSqx8GYNyJiZq49V3ZpMhzHpCHR2YlWq+G/pLEzVfRsyh7CdL6mkmByCiLuJu1tpTz4soMwrmC2SqM51UvUYxiJDl2xsPFk
# DATA py0zUxnPJP+rhAEBE/ahDbUu/yanJpx2pjSLjXCJHSFfc372QNjEkVUdYmw7l3XHdZM+NMY4FhasFLUG1gVFJyv16te6kg9Yvo0C
# DATA ddZak3INqtsUVVt9XNkrJhWP8mRBjj8+wyvBqjxK6h56XUT9U5FinupKkCgcRGWocqqR2vVlh05Lxua97NluU5qQKS5Sl2VMx2um
# DATA 7JhJc1BOUk+WKFOnsumAFRXfQaSxSy6jJjqV1HEHUBDAkZl7fAjRwGwpXQF5LvSxeKy6Nx9HWN9Jc5t1ruDiGNYWw3dJcAUFokLh
# DATA cakFyo/ClZQNzhnhtLt5a5siJFwt4R41hEeXaa8iC3RTqVOKmCPNrIPqRCsRRb6lNXeKzB6mt8oF4kHTWHxPHApPFuxbkzNUGKhP
# DATA xVDhAqeUCUQlHsiKpVBmVRc+m6qeC5ov1Uo37/B41/E04MOHVKZ8KR57bmFXPqwhk0n9NVrlNUndzjlGONGANQpdnlHqg3Om94rZ
# DATA FualCMM+ak39FrONcuoqFvYAmOm825j17WkBUD6RtTI91FYRVOkCN22X3PmerpBNtaExd1Gd3I0ePIKj88QDz5Ts1YPkjgdowUwR
# DATA f7e4LzsSvIUOcaLj00o/VYehVswV5oAexdQkJptkUQzSXbKREWOdSrZHKDVEUGSV+abTHS45sDGcZLavRVfQqnb0CHWbF3mP4EXF
# DATA sD6F9COhE9oSY9tE0vaPSa3Hqns/zhOLKp+n/S8SHdHlYqSyKIoEZernSMuXyhxW0rBXcF1LwU3WuZRnhQHjQ3Jl5wg9902WO9o4
# DATA tVMvEjy6CAKGk6hZU1GBS086MGfMxL+CuiuTwziJr2OTFEF7DgtQz7NlwIlRrCbDJKexU6ITherYTW3DABQvM/M167S6bQqTpYZZ
# DATA nEtlW0ELsXnrBSOZjlpT9K+MB5E6YOfnxpmYqmUlXbRapovdqHxbDZsSFZ4OVOBcVc052zIq2M7TEhqhBHwGH6WB46JmQhbnDhaL
# DATA MmdB3CFY3SNHN8WT9fF7UlF38miBgdawLsY8IWGSzm/pBGhZoTaOvnHJOZiblcnDmdl1XYcky5srrEtnpsSUqQjAGoExbHKpQlpn
# DATA MelAbkroaqvDqnRkSrzmDWLx2JDKaoxeFEmGOHVoz0pqlAifJzGkIeqNkshpjvyRP0zdu8AAmgQQEoCz4HZCOUepCRfICE7dBCmZ
# DATA onyoUqrulhPjhaXkKsXZ4+X7Zp2sropoazZtnKvMRZQ/rrA3lHO1Tsd9bPLJM3uqkFnkCe6pNYed6URWSaWpch5bEssNEGKdp5mq
# DATA DVxjwYFBBoCDjv9xouU0Khtab1DJM89E6VDHkTPFDynmWrJ9JVCCsMXkEYi4KoEQqGFqnj5k6eIE69oL3daNX7294b8I5rBa7WZz
# DATA wNk+V7q0qeXc0+ckqLDZfKljd2I8W8kzZA5jGmJC9QHFmDQ3XYy0S8apZi3pI8DXtGI8jN38Re1Yt+OXappUaqnVbviHqX+yBO2C
# DATA GsJaH1FlsYr/nK/5YK0tV3eOnRGRVMzyq8oepLJqS6pYwqEKS2c0gNZUNhmmMERJqFPi1RBlwbRbVWkNkIhCFsfVPqDV7+owAnp8
# DATA bBbjCvYslQP86gBXlkyW40UwjblQDmfMFSpFOQ4AVc5DnctCnwRN3bwmYqXgebcdPQIgcPeACnbknUKKGyJqyVFnotzq/BpF0UnD
# DATA BQsey34oy40UH32QUes51m6Ft4C1TCxR7+USIuV8iFzNxD4/jbZhSlpf6lye4GBJm9wUShjNcftyjqTKGHMPbZkaO61OA+/4SmF+
# DATA h6Jj75tK408x19ponauvUfm2OXqCd5OG6GmkEHUUToxwGoNVNZytW32TjqfLaVjV7+c0wbE5i1oslk7ZfzSkjOTpM5lkq1nl12t0
# DATA ooMe8kVeVvxmVTFNLcDUPFi5U55u59qR0mOmDx+TNhYUqXu6kLU+BB+AjNLlu+RUaaCLWuhT3HJ9kRRqKQWGGbFdx3b1uXeJvtoH
# DATA 2/XFG5518caKK1JUQpF1HVHkaN6c8aE8DtrX8G0JUhs6+YI009ciLbFMSSFGpjQl5x4OyWMuvWdk1Q0/fMaQzQbPFEUxZXDt6he5
# DATA myzkyFR5jjplf9jnN5zyH5QTps9VFgu2qMRrM1d96IKKFujiLaSh07lfO3dK7alHoAB5Uhd5EqwQvPylc9GV43DDuaI8BXKTQgfP
# DATA wZKL5KxYYMquzaUvuazLutlG/HiPuXuJ2TnGBhFl8JdqOgIK7O48QgD6D6RKIRaOmiXzRB/HlvRVc0kRYhaB5axSfCHCY0N4jZUn
# DATA N7TQEECzoGlMRGcD+Taf6pClojBAD5eBJd0U6WIJ80fyUC2mS6ymqNMFPX2OQNJ/lbGh88X5BffIXjnCvBzC1mT344EX409nrUlU
# DATA r4XZbwQNZ88Te7J8iCuuDBKXjkrGU4B6GtC5qkznQOA7Fy4t8jTkGRoqJlVqy5DRdWvdrcTDK4PiQXIyGYjhVapCYKovcnNqML0y
# DATA MC1SZ13SBrOwmEA7b275Pj54Eqm77kZLLNbk5e+Se3gvYE9ybKOui6m8ua1k4rpzEwjdcL1BmZ1GZEWClJrFeKHe1RvKw2TUlwNa
# DATA WqXg65kgYi/FP2fn3FJNKMne9uwzH1apdhCo9huWeppT0vGUuiTEpyU5U6SPyt10SvrTpNRFk0TioDM75Insr9fQhwOYpL6S4wHI
# DATA 9L7YO97z90/8wyP/q53j453D06/950fHPjzwXx4ffX6886Lunx7R972fnO4dnvov945f7J+e7j3zP/va23n58mB/d+ezgz3/YOcr
# DATA vBfqJ7t7L0/9r77YO/SPsPuv9k/2/JPTHXxh/9D/6nj/dP/wc+pw9+jl18f7n39x6n1xdPBs75iu33oCo9OL/sud49P9vROE48v9
# DATA Z3s2TP7azgmAveZ/tX/6xdGrUw28d/QcOvna//H+4bO6v7dPHe395OXx3skJAAB9778AiPfg4f7h7sGrZwBL3f8Mejg8OvUP9mFm
# DATA 0Oz0qI6oUW1V7wgM9P9i73j3C/i689n+wT7gC+8Me75/eghDEO52GPLdVwc7x97LV8cvj072UJgiCqETQPjx/smPfZiBIPZPX+3o
# DATA jgC70MeLncPdPRzLmrMHy4TT9b8+eoXSAuZ98MxBCiJqz3+293xv93T/y706toRhTl692BN8n5xCp97OwYF/uLcL8O4cf+2f7B1/
# DATA ub9LeDjee7mzf4xY2j06PsZejg6RhPoNPnqgA2oHKt8d2cUhUs/el0gbrw4PEAvHe3/6CuaJFOK7FIJ973x+vEdItujB+2ofgMKV
# DATA 00ThM1HU6RV4YIjiayCvI//F0bP957gkQjS7R4df7n194tkYARwbct357AiR8hkAsk/wAASIIVyzZzsvdj7fO7GoAsf05NLjun/y
# DATA cm93Hz/Ac6BFWPwDRtPhCcwVlxV+kE78HVhf7AEJk9fQewWbAInvUBENjI2/2cBWzdhFgvQPjk6Q+rxnO6c7PkEMfz/bw9bHe4eA
# DATA KNpfO7u7r45hr2ELfAOgOXkFu2//kFcD50vbe//4mac2GNHs8539g1fHeaLDkY8AhdglEZ+1EtzipFb3cPH9/ecw1O4Xsmy+s42/
# DATA 9r+ApfhsD5rtPPtyn7aijANA7gtOYHbUg+ARKW/QYAMSL//Q1HdSOKJkpFbksDp9EgqbjR0SNkc2dOEWztMWJ8QwFu1nnGJBCz68
# DATA xFWVJTdeOC8fkOMEcw+Vw/iGraAlmXtk3LB2LD0FN+rwENYpHad85hcPN72h2yAyD/2mwywdY5UEKhrNygeq3Ml1MrZgL/HLOWav
# DATA SkZ2zoSZwyguIsyx9ixXiEynRGBVBxDzbmFbID9aztIbFL/ga6l2CAOc+XeqTh18jVLsENRR6T/T4Ue5mkhujpzZdzBwJW26cUrC
# DATA awLkJR1azUAUpxK8W2a5Q8J1CatlCy4mhRmeVxSO0ZnCElJNFp57JS0rObG6l5wvxrCuXbZun9bBycycRTiVVMI6ZtwH4ks2eqk6
# DATA Faf1epU6uk8mURaMcGIIr357oi8WXcgRHMo4s05f8KUzGK9UNdjHtx4pU+IMt4o/uvWWqSfqIrsiZxAp1aqIHtk4a6G5unLMRixe
# DATA eThLybfBTipV8Gi01EVtcTYj1DYBJz9ERNK7qlyeNfdKRifJpNvhPIlHGHgLdO0oia00fpS7aP6HWNzvR77/Q3o9Vacwf4QmXpKp
# DATA 7gkOe4G39C3TzrImC9+5ldlLFuXB58doukH2eEW8rkySgsFv8m3mXtU9KlwrWiiN4rzN9PRNW1cYiFKHtJTZCdsHVo7NdaVoIf9X
# DATA ytZT+35i7kc5yQ27GXl5fQlwuUpd8o26dBLHjzN+5A57ujcdTV2VFWhTrk5vdxMtH+zbc+q/GSyyMQcUjVkxsf/Dq8Vilm09eXJz
# DATA c9O4nC4b6fzyicoEevIjOsKXkSHgVKDBWi/MHSlIwteSU8F+dAnP0ymW9MILToIZJjXB3HR+hlWPMQzMRYsMKd92fI+b0tN3Ot4a
# DATA RHEpb/e6+WShpCPLEF06hm/15uxMVfG+3As+tykP+oiHKtTBVI53zJh7ndhVrSoUB/6ausqLXGZ8Ti4OokzDwDFGYOLXsaejYJFO
# DATA EOcreLig/G1mecOlvKcUmKObnrQpR5KXFAy1E4bxYiFZT+a8rrqA6SnRgD5+0FGGpQ6w5ovMfZ1DOqKRMBUD4tJbzCwRT7a5KUHd
# DATA 7xfPa5RVh7YfbE2+fo0ikFgNiquhKW5odKE1k05hXe1u3QjyXOc2uPSJRO9cL8maDP4gFqfeR3QDNGDCe3A3fO8P//4n+Qc2yP7u
# DATA XmMS/R7HaMK/frdLf+Ff/m+r22mpz/L7oN0dfM9vfhcIWKJyBUP+O13/7/s7C+fydH0Uy/OO48k0wFiQnNDmo85cRJTdoeN0sQDe
# DATA i9nc03gs58AilNOU7UY+cOrlhrTLaSQ1roiXrHcazXUMYz41Z12UlsyX5lLJCVZh5MoOudmyQYGLn8xZXL3WlbNQVC1nkqr2AoZo
# DATA N5ra2yen1LB/fh/GRtUUlMEFXQZk+khvpmCZ7+4doqLyGShsmIOdjsPj012lfhNKVJn78NaU5FNAcxANYDY5LV+dPn958FSCIJQV
# DATA CZIfEPdkqu7AvJyLK/kUk1DWOQlFj4JmG90koa6mort8ENNq0UD2vFLzZ0C3fMWsL0FzWA4bgMQnc7UmT4ZB+Bo6r9/fChYSE3of
# DATA ajalwqIlTX5yenDyBJdrHdEhsRg830O3YpJzF0vwM9nIoZt7R7LfXad3qxuNZqNZU6hWBNYA+yoz9EWLurtnlV9wSI5pIEbT5d/J
# DATA /sd7KTGBqhH+NPu34f/tZm8wcPl/q9lu9/7A/7+Lf08+9o+XVBJQFTcHq5JTKIg1gb1HtWSP+AJKXf/jKgATN8Oiv+i7CvF4Fx0w
# DATA ANb68ROvgn4ZPpdVeUoJyQt/lPnbSk+uVpBVbI2ySk09Due3M9A+8034Z9Psrf9ynmSTYHfM9Vn4m39nv/gETOUnoMYSP7oAqx4L
# DATA 5z354xk1fRLSm6bHaAjvVqs1f/tH/lvPh3+Y3Muf8B+3khvSoekhRe6qPPCnDe5Vws6fNrj3Txtg3iSLaqVRqZ01z/1PP/WbNf9H
# DATA 2/7A/9TqGv8FUTADy2OL3GDVR85BXlqfXVZqDYbk5WWt6vYswIvr8GSBaWtblCIMNkEjnl430MP82c7J3sWr4wMsjvFmy2/X7+nj
# DATA FCyNdLl4gZf2ZVt+q3kB2xUMDRCPuUcdfuT0dVeH1QOzJp4EPFsYtboKnFoji9HqexmgAdYAA6pa4XcrNURnhd19Ff+uZka587eI
# DATA /dNN7E/1z+LQnJIb0hBPVda0xi3vwM5egJJhkIhm9Q29tjefp/Nq5ZkwSzmVN1YlcrEaA17LSFvn1rfnUVG9e3e1KtIcFUjevYrD
# DATA 19Sp5CtnPIT/9s578oSVEyWyOAAe+Sd/emAq84FxTwUmAs4lpaMglOPMlXJ0bRPoTIVYWW2Bl9I56E9HVHCPHJhgzmMt4wQvwqHS
# DATA zry3SSCa+vJPsS88HRPh/bW+XKnlTxJRWTjTitOgwS6Xq210oZSG7DYzzAv1Jm4qRnql3Wz3m5utVrvZAfK5iOfBRTBGu/5C51Re
# DATA UCn5ypa1TgILITVbTrb8Smuz2YmC4UY7GHVG7Va/3Wk3u52N3qA56PSa7Y3+aDBotTbCjX443Bh2oo1W3Azbm71gMwri5mBYMTSl
# DATA Ts6q3oG4zxyyrnTDaNAeRaN4EMW9Jrwe9KLNuB+GQau90Q432v2NURj0h8Fgc9DdCJtDgKjXacabg04Y9aJBxd0mlXAU9HqDsD8c
# DATA bo7ibjQKNzfbUdCJBhutVmvUGgStzajfikYdnEx7tNHp9AZtmM3GqB20g6Bn9XfOH+/q3p1idxnf2r6NRxOWMTK9Pzk5OmxkxB6A
# DATA eqv0e92vXtT9a2KKi9tZjGUz/O3tbb8yRLJcVICPXTcWKXMVYJ5b0FgNgfRjD8A8vBGS9/4LeAhb+Spo9/rAvLjea5Wh4rFrtUaU
# DATA XMYZ7Pir+A1uIFWeWd27F0cHMWiBmYJ1FixwwLPzugqgA0Xd1YREkpHPDf0/+iM9GYYNJ8TVdCv48KOdOeiojSSjvwINPZAOqKTF
# DATA NMQegBfIs8+W6C+Ct/iDmoRDoAjUWQ7RCHXtHEC9IpQIHDXDt9CjU2WUYvFSTAumNg0sya2HKcXJGTQBbJw1Gg0cpu7zdwZEM7x4
# DATA nMWPAo7H4teEm/JrT707a3XGoBoorBncOyj/CFHOw1T8v/xL/yP6uUERjuwrUPWrlTew7VtbFZiaDEVNeHDGxvAWy+ds+4J5NBeq
# DATA 0g8aQtU+mAEVZNT9rsKnQeN2jh4nQajpse6Ix52XLy9O9naP9041nRJw69ANTmD9ulXRtOqMEyYzdOznhnoW8+/JdbUSxNk6jLh+
# DATA GU4qtDp1nlUDLJuAqA8Ea6tdU93SiyATFztgtZwGl9Vc61a77rc3au4aCX4w/StYVM+kE5lKrgN8ua7GoWJF1dp5zWzxynIx2kBs
# DATA 3nlBdjsNdc10P5sGs+wqXVQVq1SLz7ignY2rBZYbRnSGjR/8xTKe3x4HN6+mGPaqrp3sHeztnnLLCwrqPD8+emF7Ki9Y9jeks68o
# DATA q4Xb85NtpRCsOQvBRRK3SYifgA7B7zcmway6IN7WMIMq5FnbboZ3mQPtnp1VgmiSTGGpiAIu+BvusIo2Si9gdTCHLtOtSh6dn9uM
# DATA AbcHgdiAbVbF0UBbJK6S+7V1XqtZ+ojRH6oVgHQ0lkuMMYYd3grKjeph8IEOAyNv8R+52UGmVZII4YaFnC8ulkv+hg8REvy8mKc/
# DATA DaYXqqQy/nSNoWfdGD7qh+dGBhGqcICyTtULF8hm8Id5Oo7tt3F2yeUFbEsqFweK4xLPKBcxK094xjYJWBLB/jmZDjESB1vJpo8i
# DATA CZyFwRTjNHRHSBKPo+zc4sQxnmsGpkt4dXg+vy0Lsu3rXljoMP2AELXJCYQof634n5gXnua6VPLbUIhuCpqxNdCW1YThwOcCEaPr
# DATA qUOJH1HXMAn6loOY6KSyiggpMQ5rJ3Krpzpz+KmQn4HfnI65hyVUhCWEeFHj9H6ewG1KmcIPWpStYPb49g/a/tExZq98hmHKCPnc
# DATA xSzNKH2PCJK5SJ3fqeWRr8ba1nrhpw1DIeefamBAtDG14Cc9ZWI8IelEDWtqNWC4eG0YP/oItgqx6OgiWCBMLD3o23lDFSmohrWa
# DATA u3wydAPT+aUnMzD9GOCPgT0yrS309NC6aiVDMID2hUOlBUwlEa6vO35x5kJbyBmQOPkT7gP4k+8xo6BpjP2iXqO27BnWK4TvMv3z
# DATA 2nn+RZjYvfLnPwix/eCtGsKsU2Wt8kn4Cfy31vhpCtpNpV6p3TEprv3gLRHJ3dp/KMxeTChkOoptfHa7H1lcKMdmEPnAVhDUWs5D
# DATA ULIZc1yxkn9F72hXoYXeG/zqpw3hfzAaamHmiX7QAKvvEpTAFZQhY1M1n2mq2Glm668l05RmMtX8kGXT0FORRiCwLxFki38Th7Me
# DATA P0jNGORdcoQ61iDBi2XA0/jWWEEUOWMV37jzVn+zUCEbCbWLMtnqSNOatcEpRSu9qeF/zvgn1NNZ+bZ+y0HGFHkm2hy2S6Jzo+EX
# DATA KZ+6Oq/lujG0XNaVSEVUyPeUZCx0fBaW+Jhc+i5RnFApYpCoCUov9KWhyydvAQnkziDORO7ylpnh4LhDhZPUtZOTJ71lTf7OZb2l
# DATA wqDmqBGk4rOtUKZAqB6s9xs8fK2MH8hqolVHJhV3XLZ/hNgobw35j14PW+SUbzvxfI6j5yzJjNCzoWSkwMwRGETA+dPVm1h3po07
# DATA PJdb/oI0yCHK9MAypXrGBi7Zf+fksDCWpkWtGjr4D75xXrZzS36jjcfYe5gjiozEoIpGeV5SwufKFv8k3Ypg8Sv5zXaXo9i7cgM8
# DATA Z49hiLZqG+DKpg3ml9dnbd4/AG0MZsPl1aJS1FontmvuQR1NtyaJDjakeMpw30wpE+4CS35wJasLDDjCdxGhF+zQvjAjrlWKwtS4
# DATA JtHJUyo/E7yKEMtT6Y7Ktg22ariA1Iyq6hWJn3UU6r3hzvNpofOPnvz5WbD+s531P2uub16cf/KDJw1MViUDj6UsdWMhZRUl4eFF
# DATA zLBaWP7VvGwyI45guPO3/e6dGpCGUatQWz0I39hiPLihcaACdRLYZTgRb5sJUUhQwqD+iXofad383sj+Ylwp61H5c0ZZI34Di52d
# DATA AEGzCwp4PPyKZXueg7Zh/Z43YCybawRdUZefFtwX0BPVNK8++Wb+zfTJJWy6bwqoVSxTHL6qNwDljD7UYQj8n9WZdDXHzs5Z1HEJ
# DATA rEf6P6V1zvOJszw7L1l3DZsxB/KLvkoSYCWeqRHVIEiObqbVMrd8nUkApl329AwfnpcugwaTx0LKLwGYHjZyvnveJ/yo4Hn/kMm6
# DATA 8Rub7pdTBsu+MUKTqCF9/5PSPslD/9RHfKAx5OwYByok/ac6TOI2rGp0nLXOccYVUqVFPS2IgaIaSQqdXpTGbAk0VbJf70o0Hmbn
# DATA 2meXsyGtTpWwU9IjW0TpctHAwvjA+79E3kGHqy3uXGQlGU/Y6tYIO8SQu/nKh9JRNy2y6F6vODIviyt7pbBT03VkXeloEojIYykH
# DATA 7EPjcSCwRLLqOqzbHHaZBfMsruY5XBO9ZMSvLOTkQNLO1ofQ91KrJeScqcuFnuRywjRxDCDyVdFkS1JqjNK6dTJAYeq8t3KiRF9l
# DATA x35iVkQaFFatxhTfRF2TUJGO4wb9JA+syIoVHP3UN6tPJCWhVqYqerMxwQzXyxidBivaSlhWR1SNX79ukSzT6K06Nqx9quIyxhIt
# DATA VpoDVqPBsjQNdHbpoMGbZLGLqVzbfuspaJMNKfov2QWoQ2HGLsfTq7i4//b5PzEmJGPs+GIc3CLZzG6/2/yfbrvX6uXyf9qtZucP
# DATA +T/fSf7nR0+W2fzJMJk+iafX/ux2cZVOO97a2toLvpHO53K0hk74JH5mGTSkEKqDImTU4L55loavsXYS7MkGdOepMqLzS2J66jsm
# DATA s6vPo+kEeYX6+tMMb9Hmz2nGJU1wrHEyVEVJX8JX1WSu+8xuM/URKy+oz+hc9Dx4SDFR0CaAHy6Q2QIXrGJP1YsL5IEXF6gn0tXa
# DATA wL4AWtTManoYvPNjIhVW7DxEY8T4em6TSYBZk5S4msUXyJw8z4tirKM7m8WRimCDVYu5VDe1LWW1JZliiaoNQCmPLSsQQcf3gB1y
# DATA 4BfEdhV/hB5rta1z7EoFu331O10tasVdce30S6Szg+giNk+tVoM0Bp5ZhOlM5ob6kDU1viId7bREYrrnq3vGilTFnt+C7Nry7+me
# DATA vCzOGA38llVrju3M0+KFUGuDNJFV2SNZWBAdREJybURxPMMP0rqmY0bqDrREmeeSuMQ/Y2DwLUgFGh1AMtOTBmcV2INEghV0RMk8
# DATA Sx7a0wb0mSdUQESAoAU8O3es5Wt0bcVWKwaQf0b4zs4tsEpWhxrK8pCo5F+4G4z0A+Vwmsg0qmwVlFZufVbhbCR7lvkn1hSdGZBu
# DATA DvBXxQlO0dYsBtG8yCo52L/vnwgu6AZ7rPIlZw452SLjgsCYUUSMJXsqmdVRHI6DuVXGYRiP05tGwZWrskIcbLIXpIDI+0mdcFnR
# DATA a0iPtkotEN7mlTyVOD/nkTei8tLpcvYYzDkTs8iYOlhFwf8as/u2MzNEbW86Q9PlED9E2JUoxiVlgC0ijzBHfX6RzhbStzsRRcd2
# DATA s/Mz1VkJwa9omJ+o4/UT1gV6N4gmUFrVvBLy0orYqUJnJIOxs8qMlnt9HfRR/vAXyyQGg0gyVWuKFVMGX5QVmfq5DQaK5sY4DSLk
# DATA mCWjAV7xaAKM9DF0BsKTAdbbMKqy11byicku4VxBDGrh3tw+TKexTGskxfCppZyIl9cMnOMANilPXx7yeu0SsQsZ0C8H1LJCYvDt
# DATA nU0QLgh8HIYa84sw1QZPsiFSoyFNmeu5r2/lnUrkZTTWGjIcdGg+boQGnhQEveoiSua4gJVaMYrif/zIviR+yMFD6kwlLNfL+z2b
# DATA YNFj7pcPbPJrcjR3ScXO85h/gb+LUDk/t/EcTCW7Tmkl7NNbpZbwU9FLHPZESMztQCHR07kgW74/B6tNyXw0pS+UVK6iVlbXt5py
# DATA IvN2a6Mp/UZgmtNBoW2u4zVJYY+g6ltFmKQ9tby5ojP5+UY/1F1Y3MfZqQzBqj0Km4iAc/cqERXVDEW95EM3JLE/gCGvJMDPqEFK
# DATA x0TV+J3H52Mz43E1FErASgP2zjpeTqfkwWIrekWrL+JgvLiyf8EmS9yRKJ4O6XKfyhW1upUVD4m+BKrS9ZaHeTL7FkBQSsJUjf/Q
# DATA 8MN5HLw2OeO4+NkYFMRqWxh3gGVhv0SKFXfJ7s7h0eH+7s7BxcHO10evTi8Oj04vjvd2nn1dUYxSDjxfLKdYNKs6T9NF3Rx/s/mm
# DATA xSLJDkNlBGwPealxOU6HVf0i7qH1jys1VwzyXVANrOFA9lcVvsRZGMxi8yaS+ryy/k30ttW9gz+fVDjttsE+Yhm9kWQX2e0Ej3JX
# DATA a3wB50I/AMbFP94jBWoPME3BC572gNn5TzDNM3y9nGVPgArwmpN19mJU4JEGL/+2mHSNyWsEaZJG8XYzHeBJBn6QbSPvQIEE5s1F
# DATA +pq+1hzCko44WpHXgwyQqh1yMooaVdUvKjqyjo4sNEwb+J8u2JtX8ZuzrQ0rfE3zALis1/NkIgqd0AkVALGxastSMMV3BD72g0tC
# DATA mKozTTev0M0xplAy1UQBY+/aUqTJpif6xoXg9TBWsyTaKbLbZpi0XOKfSf/MH+SraE3EvM6nCkBxpSNJ+BqeilnxuqW5FHbe/uGX
# DATA Owf7zy52j168PDrcOzyV0Szvxjb5FKoEL3BQuskZNKzKuYbLNC4ld/cxEf19IL06PNl5vnfxbO/lwdHXL1aAZPWZQzHWKo0CDp9R
# DATA XLuME9ggwcoSTCgBSuyLqssIKqI5fNOYq8PAyAM27k7hv/27P0NO8E0DhY/DD8oMF8UiJO3Lr+wGUXSLKkhjSNf8rdP9nevXs2ml
# DATA rAN9yWSBz3AFDf4V+6vWzm1t1uCooNTivvAsYUG94NLDPoStnyU/i/0f+Rv+x36r2e6qPzaGTef3rvLB3uc7u18D3R0+3//84vTo
# DATA CFj/8ed7FbVR1E7FWLNR6nkX6GdJRgCzzDa/i5JziXd+zDk9jqj3XAsGoGG86dkQRFVxT34NyLvWmJOoqHzMq5kTEdyDg/acEF5F
# DATA 2Md7n++fnB5/ba2pgbWBphCoKuJTIwWmymPVuH3A55sxb0UpPrYbyXTl2q/otCRLQbxEFJpjX4zFMV6Y4DrbArlJOaomdWlxsCx+
# DATA LupzqanPgFO6GPsW6X2Xo8AK8GkJs6t5it/3d3kIcydVMhVU6EDNIk0b/g4z7ohrOWGlmGwhJU2CqfSlvEN1H70yrK7XJbOaL/BC
# DATA HwBXP7WueMoWKRqq2rfhmXxsS3W1XZvMNWukugqYyKQ/piRWZYbBs2m6TgVhZnhlbqx/AzjXCRFLlY27vs7ZvviZyZKA0NWu8oqv
# DATA 8cZZDh9pEy0ns6yqXwXxPsUyOBdBFibJNlkH/Cp7oC6UffaWVk9OtcBWsL7iflBl3KriMbX49hPLfVqWE2m8Rznh6JDWXQEolTTg
# DATA DEVs1XWQaQZLEvMymb4hw69Sq5WojKZ7Z+O7fHU1Ey54gh7FSovbpshHTo5eHe/urWKdhqfo9f5km0K1oFeJ5hREF4v4zaIKj1PU
# DATA Z7YxuLq+IT3M8IL0OaU6nS3S17GUjaVPxGEwiheh1TOvVCpnf/5NtlZ5e/e0fv4JfK1bA7Mr9mNyGPHr0E/l09z3M/OdGTRtRxr9
# DATA Pht7hfvj0fY3wmb1f4qe2rq4aS2PrQMSIPLM9nxleaAsd7feV/d6vL2yXfAIl/Tv5IU+F31KECBWxyqHJ8+9QM5I9CvclgUjxexX
# DATA PFleZAi1nBJnDaNe2+admc51uRH2dYjpkpVsnJzXo+D5eIS6aD1WO1hDqpRwlkL36Gf3WXe6kbMSKzoz2qIMbbbaPcOjGidxxIb8
# DATA DVE0maOiuNtrat74RZBLXGBl0k8JqVQ1hLAlGk80x+FftOOq9uHqKK+yWFUWs56LHSRGb8XyCVj0rN+WD0/oTZerz8vMl6r8rsxa
# DATA i93PbXvmsbrfZzu7P3718uLlzukXlVoOvBLre4W9Le3DK2hbpaaiGmozW8+zWmFrdp1VgVLj2nm5AIWIxoSPLJ69rdBJtS17YVXy
# DATA 3pYKBTcoaMy/8pLnXagVHED1YoQi/ur/kQ8DDwZ3K3aiuN1lJM7pUTMHBR50sAQrhyob7K2lYG4RDRr+g4oZu3y3eIZ3NWH312w2
# DATA nKvyFy5v5G0c06V3ANvPklnVwFfnrlYoAHkKW4kx/6NtHuFMoff8McqBaAVYffLzvWcXz14d7x9+frFzvPvF/pd5FaHEj2J7idzG
# DATA hBNlnhguxR5+/zPgKHuqtEERWcyssDwnsDjqqVYqUGjsks12r25FVnoZ/GpuLk8lnDFTwYylauXd//v+b9794v1fvf/bd7/03/3z
# DATA u9+8++27X737FX/89fv/CF/+6/ufv/8raPO/8YPfvvslfP3lu1/D37/Gv+//lhOwkLyUR8qJUql6jRJhH8fBdDm7MMZa3qHpBHsK
# DATA eRXo18l8neWB1iHzadKbM0O5rvrrOosc/kgJzAUbGBmI8ss1LHNjFUF/ewu4oFi7XfG8So1jlij27FFLe/vxx2znWs61rTLv2F3O
# DATA eiZc0moYJe38Xp8EDx3H04JNznWHlTnjmhGWhbOckh6HOfhsdlvuaco9ZM+bmQiecCmVc6XKl2Z//rbJ6ynx5uVNbuXc06+TQhpP
# DATA H+eQfsgDW7NSPeIpeQX0SMqZO0VTdwx2Un53mKSgB12i38r7udqDK46jFXvFCSvYG4YpYdsvc+t4RYowS11zltpXRFVCOPfNU8+P
# DATA Aiv7hyenOwcHe88EOAqrL/AGrPucvXU1ZQ3Nw7sCZgWdo/LO3W99eyr5gPhPMSMMerXgEZMBMUtTQu/YOCp1XX+bIBD2ReLHzPb7
# DATA /t4bPF2ZLKi60XwajJ9INUSjjHBeDV2Ok4z5UheWud8eaWUIwAFkujr+xKtTwAA2M7pZFF8rlLm/PsKZbwJ8luqbOOkPRIV29oPQ
# DATA oMonOGfWKKA6OoLVCz92sHG/G5rjjc/28eqPo+OvYXNcvDrZMxCWjUd3i2uUPRjQMJM/RT8Nb0I9onK6SIYFyK7QCrBavm48dve4
# DATA BI7a45Iz8ghmMTe8VXkA6Or73YeUzoBB+dbEZNA7myoVCvAW0nhala/EAfG7AYzGRLO2uEUrZzvrfxas/wxPgJmPF43187fNeqs9
# DATA uKvUJd9trp02SkGyBniM0Hh5fPQnsIRAMXgPjFlJyrff9kvcwPyYQjvlCQqS9fB78xU7OU2oq9g4/SGrLwxfmdPqgagda3V4KYtG
# DATA Dd+zo3YTB1G3c/mlPF7dlkLcXEo+WGmfzOhWNTxzXcXnHPaZC0tAWc2Uua4oE1hdRXS7fBd4Vvv2Jd7rQP2sGOGsqW1RTPLAAR2n
# DATA c51p3SBZpd6S5vJQxsi5aA4cc8j37XZMa2o7hrgT2dHkGylmCFTYP0DpAeQYcLMiVrsK+P0HsgVqJWa6QGKpTRLpVMa6tU9WvalW
# DATA z32Rv93/JhYHNF4BtKrEIYBJ3ljPJ5XvQlxYfEcWY0thFJ0dvCLUlj6J00CdpuEiF155TCNPQkUbTIC3NwnLRvaUeiZ6LMOdKb8a
# DATA Hh0M0Bd5sUg52x1pt5rz+dfq9zldVLTtWTwK6N41sNnHeI2ALmaIv8xVaVQ8SmiOPbBDhK5DaRQCKmpi03i5mAfjCzVB1V/Gszwj
# DATA /XMm7siVeLMDjL9PTKyiJXLx5GhQw1GzAtDz2wvN8S2qUFh5RNx56/dkcku6oV+0pnWTKaDpQrUrOZ9hc2ElWcwrH22XBQhyaClf
# DATA M7K/adFMwFA55SznvZQBEqvduD1EUYZ1VlaNxQXkmOC6MW6KTr6cQMaNzhJVkhvxS6eJuYOWBLXRkFMbXRTIQ9fzpoC1djio39Im
# DATA /0jhwglu2KJB0+JWwePnK2tMYqSlbspywLXTcDll6jMKgbNP7hW5dVYEbCq7uShTmkTq1gqrol54UFWSjG7X70I8O+/EKHS8nGnN
# DATA Cky0TH8ZLpNxxN9mS85KpYrPugFl6iJlyEjO6CJFHjt6pNW4MAbljun9g+H6WEZ1/bkmU9bN/TVQlL5WDL1yP0VCkUoRVd36TFkR
# DATA 56UWxNl91sO5V8yeksOr25YexGfwy06ZSJ7PSmD2ptcMCQZXgXNJezXKvc1tlJxV9rE+OPvozNvyY/kBllIvPl1geHxBNy/un36t
# DATA PPolmWDAJy4kOOxrwKuS3XOI0RqQdPL1WYy3GkuKjySr2/xiRZzcipFzHJnHKwEGyed3BeahqP3joWGHjwboo20bvscuxrOj3R/D
# DATA Snx5dPDqxd5jFkQp48bGxoPfJ4qUy8e1bAyZPZkeNmFFFffsmpKYdft0kiNdlcFRKgVE9VC9eO4yfpjk1/4c7ss+r6BVm+IdFdmT
# DATA SomEeSDekdCJ88VtCekBzDI3klImyVi9UzXzqpUFNcrFme64buGlfNk1CB8xDOVrnVNcVFxDv12aLrpC8lIQDjSirQcmsRp+tx3D
# DATA VPcL0tdpJmfjlYx2ZPr9IUFKu7nOS2BH+8oLxlKt4MPVMo5jU/2Brfvqrfn3qi9ly65fvkdvcgYpX0Zbiav7VTRS6liSJa45Kl35
# DATA pn5AE+M+rS4LL7taKVpNJQn+Sku9P9Fft1qhvv4uzCtHrS4PK1jJTgqBu+u2fg+Kr9o8lh/jMXpnUedUWuQHanofrHN+d/pm2Qmz
# DATA QkMTmzfqaT6oVB4F0YxInUnyHhU1shtLtER68jy8afCC5MfFBakZFxcoxy8u5Bg3VW2Y06EWruDQ2JlfLjGU85KeVKNYi7Dtiwvg
# DATA JRcXNetNDHpeBPJKFRCJ4GGhXVBstl8Su5bbTyLLo7biXfsMSXiVIpK3zx5zPOT8/m45U2Hd5FcFVFNvu0IFny6wWKFy786pcLR0
# DATA RH+wK5Xk6HB4YiiXWUMlQkj3ORotZknQS7yK/L4OxHmrZaEuVWDiyY/ox04Q+X/e/eLd37/7zfv//d2v3v03zAv5BWaMvPvv737z
# DATA 7r9y4oeUzSwejxFhWDUKZd0/OpEPP45v6VPBs35yCxOe7L3BA6jv/r93v4Wx/+r93737R4HhH2DwX8PfX/rv/yN8/G8EyT/4mI/i
# DATA v/sn+OUfMEHl/f9BKSq/afjv/u/3f4Ut6Nf/DLBDs9/CT9QTfP31+7/Fef3/lOXya5zZU//dr97/NQ787r+//8/v/un9z6Gvf6EM
# DATA GTXk+7+VATF15j9RX7+CTz9//3++/5v3f/3+7xpAF/8T1n+5isczEvnTBV4vSxrid3z/Y7/Tzt//1Rp023+o//Nd/MMCZWvkyZZ0
# DATA vLUtf60dNrvNbhSMwjgIo2aw0W11w7DX6/ba3e6oH3X7cTdqNfubYdTqBlG8MWz3B8P+MO5sjOKoH61h/uMaOY3X1EU9a3Kf4pq5
# DATA uWeNqinCD53OxmBD5UyuGTi6g83WYBQBNQTDKGiG0ajfiYZxc3MQ9EftFry1CVB1NnvRqDnoDoadeNCMW/14GHT6oyDqranbb6hf
# DATA fdVpGQiDzU4JAP04bgWdIIjDYbQxHAw3gmhjEEfDfru9Gbb6vWErirpBq9VvtVpYyiqI2t1O0B2FzbC/EW1ELgD2XXtlMGz0Br0S
# DATA IOLBcNDtBm0YZWMw3IxHvaDfDzeDdtzphjDhqNvudYaj4SgKwo3NjWYUbIYbnc3NoDvsdFubwxwQJQW/yoBpDQbdVhlKoo1esxX3
# DATA 28MRLEpn0B32o37c7/S6ne4IL1kCehk124CzzmYLENEeAa7iqNXqdAbxKAxdaJj9XAzpis1VkLR6pdSx2QHK2Gx2ukBy7aDXGw6A
# DATA ZjdaHUBTux+0wvZGZzRo9zeG/X4QdXoxYKbb7nejzcGgBZTbcSGhe+4uRAivgKS72StDSbPX6sDs2832RrC5EQadsBXADum3+gNY
# DATA kt4o3tzs9gE/7WEbQA278bAZhf14s9mF5QK6KgEkWwHBZr+URKIwbobD9mZvFI6CsLMR9MLmRh9oYbAxbDYH/WGrFQ9HYa/fjpqw
# DATA nZsbQKphczAYDgeDzV6Y2yigKgMIdFy0HArYcb1uCRhBpxkOekG3C3D0mu3hIG4Po/ZGNAiAl3SCITzrbDY3261w0BoAYnrtKIri
# DATA fmsQDwC1gwIY858Ng+kqqgCe1C6BoR31Rp3hcBj0e/2w2dwE7I/a3UF7FLaaI+BeG70wHgSD5mBzczQaDTeDzfbmYKO70YEVa7b7
# DATA bRcGun1vBFrODdjRKyBpb272+yWQhMNBvxO0O8gOBv1gMAg7sCgb0Qiwvtlvd1obUdiCP71Ov7sZBqN22O/3gYxbww3YVGG3BJIM
# DATA rK5Va9JtbZQRZwxL3Bv1N4edKAIQepsD4JKj7qDXA+Y9aAGMm6NWAEAMWz1krfFoo9kMN+IuLmYUrILiIgRmNk4vV0ADlLZZSqmt
# DATA /nC0Oer14ibIDZgoMP6NIfDNqBM2g/6wuxm3ej3gIcOoCaS6GW/0B91mP+gNh60wiFtNFxxS+C8kKTNZ3K7at91eGQOJNqMWMIaw
# DATA Bf+D/dkFnHfjXjcYxf3eoNmLWxHw1tFmqxcPojCK2q2NeLPbbG10Bu1WvBnlYFGm8QpyRaWmWQLEYLTZHQKPaIbtUSvq9eB/o1Gv
# DATA G7ebzSFspiZe/dYMgXs0N8J22O53wmFnuNkdgNrUgt2co1cuX3pBAn0VMlplZALboQuDdzZBznficLMPvL3VjDdaXdgazW43HPZC
# DATA ALXd742aANvGqLMRA2PvhAO8ii7PTG27a5W068LylnL1NkrZGAYOA5gtbKCwvwnKCPDKQT+KN3uwcfsg4Lv9brDZAWnXB9YXIyfZ
# DATA iMNWbzUgF+YiyxWoAa5QRrObzVbQjIONjVYw7HZbwNBCoI1eC37Y7A3DFmAEaHS4AQwG2FoQjpr9sA86SBsYPJLxPSBFKdrYq5h9
# DATA r1PG4VrdzWYP0BEPQyDgfgRyuN0C/grSJmy3gHME/c1+sw/Qgajut4DzIdRxtzVoN2Ej3bNUpoLhKiruNHtlehKwD9gdQMDNbhx0
# DATA A6CaAQq3QbSxAf9tApvtRoNRACw+HrSCqLvR2xxuwHKGI8DXMBjeA9LsHmmISkevVCDD/3VgM/UGQRe29kYQg8403IjiXr8HxNwZ
# DATA Re0hQNXuNaNOPxo2wzDqbcZB0NwE+g77LjiL8Upp3N0oY/xRa3MARAECF4TrsNXuAdmEYdiJkfWD6AlHG6BCAoGMulE7DoabmxG0
# DATA 7IBIHvabg06OXpajm4vLZTCPVrFaIIcyPQ0EbqsDW7YXwiYKWqPeBug8QdBvhcD0m6NRfxRuRJsAVbvbAo0u3ARdOtzotWBf9Zp5
# DATA pYS9ROuwFquVgh6o4GWLAbINhE8PxgIhB0InAB43aoPw3wyAeXT6AWClDbyu29wA3goUHIOuNohaIyARsC3W9NUHBMwaX+2ExEhf
# DATA r/nmXaLCRrvRRg5w533vD/8+xP43Cvi/wf3ffdDO8vZ/6w/2/791/d/PsFZEMPXVoYu5JLxJ+V8sHZRMJktSOOp+OhpRjTSmJz9M
# DATA 8R7B++r+8vWc6ls8n09T9eXyZ8lMfcaLbsbJUH1N0t+9OPDVcpGMdX3gYI5+Cv01nszs71wyGPMTjnd2T/HWizKHWcV7fnR0uneM
# DATA yRmVb6bf94/3Xhzu7L46Ob34Yu/g5d7xycWXrW+g2d7hM2rzfR8+XaxqtXO4+8XRMd1oTq5aPCE2H65VP53U/pxbXnz26vDZwd7F
# DATA yRc7wGW3K/YtIJUfrNW85/sHeyeYjlLJb/AK53mKqorfbLdE3mle9pujJdiXF1eMxYbvaEOWbo8cq085UaJbWra3cuHblpczUE7N
# DATA LUA4s0ZerQIWnmptjNBS4ijB3x3rmCZkCWi+07JglOgJiQHnfLdMKfxd/GT4UXusKjXvxc5PLo53vsLS8n23iAY9wgWHZ+3co9zJ
# DATA sqiKi63qGmJl7igOAY6qUxFDIkP0XF1xMuTLTepE4LpMndxWYnUq78q2bcgRX2qAGdXqslx5X4T3xetY3ba85a0sSlehWlPqP9VP
# DATA t9at0w/4/ayxfm7/VPu49mlFxUjvPeMg9xcI8xKodHEmzNe/wBsSYnWdhyRqYthnQVdHVivr6hAN5V6MEj4itljOYPNijXEMrWCE
# DATA V0ovYj2iJAN0YD1HrhxTbXGdopp3X/UBdXbTQKNKdzYqumtnHRkGvJMm4aNjc/sVvPUXcT1M03HVdAq/WjPRpbKBVGjTCTpZImzb
# DATA BMaP1SryDg0xpanKPLLm/8hv3bcYz/TNfLIcozRdxHNzRkl4LRYdmTphNvpal/a+nCeXqcrg+bKH3LYRTyPO3gG2/GCO8b65nakM
# DATA QrVQJA6TqTw821rHUz3Y/zmDhM/LSigjWFV8aGcVoch4tnO641ekgqK9MfDh7s7uF3u+LQdog6jvnfYd7QXst1Z7zMn6V9P4zYzv
# DATA DXFm6ctVRWY9cF4ssnSlHCYCyiy8d61fyIWMRseQsYJpCAqEy494Oed4efisymzI/4T5kdCngtihUXk7B6FFyrWzpixJdbhWWaud
# DATA tc41W6TiUJrd6YSWewYAgQLdlIvpNYK3WQHu3O/iZxiubu8qUyc5UNVTJsGbZLKcbCsmbzjkgwU380fLi/j/grFNpx2wYhjmpCzH
# DATA wZxqOpgz/tahc6RGHiCdwbpXgPhqfpBhsziYmLHoCrxt+ZlOIVRlJtBny6EdEg7AFeT5I+ClWmeLNPXHmGnjUkle1unrFrhORnUe
# DATA WJcs4PD4A4zeaQ/6G4/BlXRUGF9mbJ1zw571cedYxCTuibcVNmLpDm0RNnWs4m/CcBVdq+OOriuFV8/UW+cP7qtX02w5m1E2qtpR
# DATA Cu5K7V9fwjJ0aibn317WlkPlaLdqNAdZHzQkCy26cNyt9sIdM9adkj1W6Sl6qipPyX7DtSWFW58q5JIo6minfEMaux/MvFxhK6pS
# DATA 89xUOaUC8KmcQtpYORJx9cwJ0fVzWGP4aXb7l6Dh1/5SlM6/ZI3zG1A5a3J09BHi0MEuAkU1cwqy1sIiF6vQSESUkdoim0PvAPIt
# DATA 8Q54mC6wB1M95kPhVjmzLtyYnFTljhkWzMnO5NzhQsHV9H/oO42QDhTD/kA4sFCe2Q3ZcuIO7+iATACqbgdSmFgJj+BjTFuruChu
# DATA BUsWcaV4SSgDtlaXsmRSNtGRg29x9bdYhNHpeV2diU/r6CJndLZcDvC8LTd75LIxSXssVumxzwA5HF5v4ztlach9dVVREmkSduUi
# DATA Yd9OL7riL1stJCmwTpGrZhB/5hZ5BYGal/Gr+/mA63BBPDkMwY9SLqKG+6DiiBhhNR9ta4GjMXH/eeaitscXi69gPU7PRRakL7+0
# DATA xTG15iMrtUK9ebn/EiF36d1CbqFNeaWo1SSvrmac4H2lgDvrotMVxK+v2yuQDbAvc55Dpn4PkZni0fqlkuTbQge4iaxXYBMoX1Sd
# DATA NZZa3d6gVlMavZYvjiGlEA0MK+qfmSPdspK4Rz/+WGauYNjCMe6Ky6/PIbqgO8fvJGWa0+tpsasWrai1ruXbqypwfQRVtP7JMI6i
# DATA nNZvKdU5u1HOjOdsx3wFvnuMyDror2Aj2BadGMM4aEQOvgrfc4nm1tlg67zEIHSMQNoGq00+RzlSw4hyIV+R+fdXFVddLXQU7kqk
# DATA z88SOYnPntrGsN8Vq0iGrGtytfJ1yT5AB27jc/gPHl+mfZ8Of7qdpI3PcJ33j6rcd63UcgCSyhkOyvWVNxxEc3+EzNtzp5kVxJ5S
# DATA AeXMMs1CXMNs6JRMAofn0wXblfkWm0GSgW1gmSCGyRWkKg4CFcuP1QIblAekK3Ye4mqnMAcQV7f5RcxyjgjulEQkd1/qcuBnYDZK
# DATA pV/9YkNK92ovo3miRC9jD2uMPKmYcRq68sg33+R/fpwHAq8ZL5Co4LGSP+mCwsUa4dxCefyGfPU0M25SY8pSN3TcXGizblu0qlk6
# DATA qyo+V1vF3fVrDptXVzUVn2uVahrF8zKZEgYgpOxqeA+JlHS5mC3p3IAhzNoDNMzvKNK9WUG5pTJATjg+JAryXq3pKOWDRgTMaTDf
# DATA h1+qRX0OGxK91fkjQqg+YsTC33a0hboPgqDbhT9lx3Iwu5+WHN+v2whypYvFtzWn49+qxMjQKpvHWVZlvOEGJpUbKyoQVNtNXVFb
# DATA hAYLCl21DRf1IfvsQdcd9fKhVg295OfsMQHzE45EseeQCqJg44ZMXbm+tIst/6aIOCOm8EZeRuVZAvT9Zov+i1y72TxX3bD9Qg/w
# DATA CFQwvYzRO25Lsjq+4NaTtKQ5dKSgwCCa0tO4fjlHucROofb2XlrlrdaOamXamVsWdMEK7aF8oj810IHABTZYf6lpdkKxO7F/nLcr
# DATA JRqcIpOcAaPdKajv6p6+3Ds+2T86VANzZY8G+0Qf4+qTXqWQGEcz1G8lZoWWizmjzrLmPsiEczHBdwc9xoh7DCu03cT2U0UieLM2
# DATA VdpQ55mcKqArFtghHCJDU1bFWfXvGlPkcBLEyPo9lkxse1e7IjGfxngjt1Snebfk1kpT1615rAsNCz7eVgodaCYutt6Ww9vv7hVA
# DATA juurdndnbbyqddsDTrJO72CIUd3rhOxnuthu60vdFc+TcsgFF4Ba/0e6+C13ge5Ze/stm4RPbVsGkPXsftZRc14jONWNkNRabRH2
# DATA F4jsuGC2yFJM+WwMrxLfwgr+pMjbMjZV5xpNjzB/6UY2LnM0rxqorDveKM78zZtmkyNdps2KOkCPFIHmpJq6OEn3yybwPVd/iaYE
# DATA 9nGvJ6f7lIFrugHEWevuPVQYp3AC3DQuC+msrL/4aDRcxtNYXXbj5W5dLfoc9EHqe90Nqvyk62lQZwD1uT/7MGDJGUAuwfUSVKx4
# DATA fs2FtqIAM0IiC+iGL5XifEocyWCX3spVN1QPM9ebJCnhDnvqSw4DXcEA8IKuC0s1oiKaC5PDZEikUVK+KL/WVdsneH/9ONH3VpNC
# DATA jLlGAXEYKgemkpCQMvEzhuVHyZvtSkMMvHWMgiTzbWsD1VZT1u/ozNE1xw2cIo8cJqT49mPe006cbtdtr5uaav9qy91bOiHN9Nl7
# DATA 1UN50Q6hTSFNtHti/FB6UzM9aVBmmnIavaVvjb29n+yfwJaQbyDC9168PP367p4SK4Un3/d3pnTXkhX8xuubZsvhOMmuaBtkKOvN
# DATA HlD3i14lWUl3s3kagpWCh/GpfMgCtky8BKbAV/r5KrikEjuw+IOk6ZXN/ndhRvczJKAUddy9hDdxPRTCfdkF0f+6rKq0PgZOXtPh
# DATA 6gIJTrM8mswTub3C3KPykc1JrN8VcvWbSM9OZRmz/R+Nc/GhKO8ekAayUMm0K6kEw8mRjflkMY+tzWT7GlzVY6UnQ4iENrzzuuPB
# DATA tdOU6AUdrgfTsvZ7KTyQzhSt2aUD0DqgemoYI6jUtd71QMGAfA2DexsTlh7dWoK/j26ONPVh8PCCFJs/UNpAVTPQiKRqEYRAQ5Zk
# DATA bem6A6JGj8tfZZxb7zrGfKETu+ABlyxQWi81lTQhy0DTVQ9YX+UvlkbMILFaXHu4EAbT5v8iRwzyqbffff5/q9Urnv9vtfp/yP//
# DATA Lv6tra0dx1ihys+WM7qwJo6sysicwy21rAN0CmBCaASNQ1Q2RsuxfTftPen+lK7/AUn6y6HoM/qXW/0Rfa6ed7z38uhk//ToeJ8y
# DATA 3fk8kpSAQX/D5VU4byTpk3G6WIBJ/8RcYKvLxBR+yl/btLqPYmUZp7+Sx/m+xyloYGVQ5R+U3OLCnXGZm/vnqirhFH/JD0O/Q893
# DATA Ht+4SEi18Hm1WMyyrSdPLkEXWQ7RK66HO85N4s6ZrAHzUV0wHHfe/oudz7H+YO4chPiRts6a65vB+oiTf2res72dZwf7h5gDTzFc
# DATA FWiZpVlC1ZT0rQkm+6/yxxXnWrlCNNhcdi350n9coeCvKoSebzWXZlu6mQIDdlgwvsCS3FXeUphOni4o46J404su4WPda0SvIbj8
# DATA vhVO0GnaGAXCh1wwcj/imxrzcQeFVyv6YLogNdTqke8uYDgfuAnHuXG1agFyDItwGlxmpoLoJ4Xnz8iaNk284j2K1huPvJ4hnV9S
# DATA 4MtcK9HgTuQiS6v28A16T89gClKsbeTeN8jFHm1aohp1Ngs604tYKMiKvna5vMHpwlHueTvyDMydj7IVrc5r5/aCAuD5YsuXl1T0
# DATA TUZK2CmdB96aJR3k4s1g7lm8y/lTSEag6YBmKVlNOBJdGWzNyg/GWcrUThZoJi4x+D0Jsjhr5HrduU7BHgyy19jzMyo+iJ4b7gDP
# DATA ntF70JH/U8xQ5t8j7Dgej9zOylewdG6cQO/iQ56WYO+8pLiWqmBpbRxMrceTMEm4aKCYQ3czXvlcq9mesbGO/SnK2lpxA2jp2pfd
# DATA +rkSnjPz5dyNpvFL6ggPob36MSrBdRLTF6wK53L7UOvlWx86TYRTM1znVnL96zpJ6cYkhelinKBqXYKjuvrhtt/MO3JPubSlchkQ
# DATA 0xPtFDSNIKIkGlDuQXuPzF0y5PjYtrSGxnw5rZ5JQUss0ofTO69zCpg4dcNgtsALoGW6/CNGStRHBmV7Aup+p1k3gNecLBQ1YraI
# DATA oDXl4XQfn4gjVA9LAmsMz9BBFUeZnvM4mSQLNzfTyjDPjw0gWSvIS+K2kVUfIt8H24hzR9XNe3zfFl8y6oRmpRlHZs10bpN4HPFR
# DATA KLyNAN7c4vc55itjYS3CC5ZayqRPqHy9kF5F1VkMuLCiLmTupEippWZZVLh87nKeLun+BDUzGMK+8k+9qO/OlrHBdMS8x/wFMm/f
# DATA Noj27jCx+GPq3AXHWRHdu3vhYdUqvcg1PqWs7us4nglwePkBMFO1b+g3S5fJbyLEbLtZwIWDYkWc1pCWbS0JjZl7VIH8ztYLTtzw
# DATA vkxu3R8zwAfzE17KfQRWVXXVBXKShH2E9m2x+ZXj1E9VdtxOh9awrL7E171H2k5DRyFdphrhQT3Wpyai5Vdq1gXqmpMjALiuWw9C
# DATA HuXA1qSoBjA0qXt3OTOl25UdNyyRQYXex+W7TVU6XQDnDHN7z2V41pB0mA9t9vtYnM5TE2MS5z5Ml1OyNB1PpDRw9N6SjW2Gt7Rg
# DATA PmyM982BILwHpbyZV+JT6RjbklM0cvThuqMTTj9YsVd+4/yu/tG23vRbZSU5j7XMFBQB48HNE22tFo7sid0GuxlZfzyfu97eIbR7
# DATA fW840jUDSrj4g5egf9/X4m0E7yPK1jEiwbZMFI9jtGmfAk/xqQhvXbHDGRAhpQ5K7XpX1yus7nxCdXj10tRyOhsv6SfbfutxQUpL
# DATA jzjRH8vClrI8rKaYNZFZh+lyzNfnoRN+fKsU22SxanG4v1FlFxcVQH4rsN/Z3hltKgsxPNXVg+nWdMVgc5RSqX0b1/oHF+G1TaIP
# DATA KejLsgfjmnwV07ayXFe0R1ZrledlBdh6XdmQD/iylaR2y+KKS1jd1UZfSGb/r+cc1kUafo9jPFD/pT1odVz/b3PQG7T+4P/9jvy/
# DATA X0pUVecDCueQi7zY6Sq2PyosYKEzg7vP35ur23Kv+7fuvwQ77CWY3G9WeIMt36/Ua7HrT/BBZ1Jb5SwXex2282UorMRovneNNN37
# DATA DzJTYtLVcvqafG8L4InjYDKMgi3niIJl7dWwRkY+QssQKUWQ+nOPHPHzkgoZKuTNoapFcAn8KAPbRyk/cnkzzcdEyax0dkvLpwZP
# DATA VGEWvgykqOiPYXFL39P8cZ2dFKu7sLJZ5WpNTjLkigB0gsB5LJTHz2GO96mT7/7Lu19ybW9VyPsf4M9v3//8/V+/+2ehzPV3v3n3
# DATA 93iF/bt/wkLgupKHwJ9ZB/1yV1DL5Z/2mTrzTM6nPqLM/N2DM6Ba4zIDKj2OBch/88AMKHGatNO3wVmF0rrPt/yAiDRAAmXS4Dnx
# DATA Z3ORUCBLQVdw8k1CyxkuMCgH5qo+SwhKTvTUQlwxPWiWoOMNaeaM8eHeU46j8M/kjBDcOT5MDtgSbPo0OF0ok0ztLOh0brfEGx2S
# DATA hdVQfnjwLOC7/0vhleu5E9Z/8/5viKSwkjt8wvLv7/+GasK//0/w+B+p/Pw/w0v/wkcGSwroC7FYINIxBLQEgLmpO2WZgIJJ1O8i
# DATA 4QTzCXy4exDm/4KF53+DRP7u74FqEJbfcFl8LEsPlGIVpsd69+/+Gabyc/j+tyvhJZIBCOsmskCwn+XgPi/PCJPrzkZWYOmtHuVu
# DATA /S1s4rt1sEeWb9bfYod3DeDcjcufVXLpWDPlwhjdE8Syet56y1Dqun/najAeplKwYkzYgC7OoyVQJ5Osh2xMOOd7H5NlaXMjWAhY
# DATA hl+9+5f3f1eyi39RqZWdu1px5/oj0fHHEg2r8NXs+RPxZnr6wk12YHzo1JjR/uLdP8KXX77/ax//4AcgM5jdvTzr8cdeXIhNFQC8
# DATA La28AoCKBa7shD6qSNgHzxq21N/5tNd+TRPl2yH4Z5j7z9/9C/zfLx6x1v+Dvbftbiu7zgTzmb/iSu6Vi6sCIFJSqcpQoapZEquK
# DATA sURqSMpVZQrBgMSlCBcIILiAKJrmWk6cTDornk7SMx96zayenqyZr7OWU3Elju2y/4L0F+aXzNkv55x9Xu4FSKnKPZ240yXi3nPP
# DATA +9l7n/3ybCTFmNwF6Tf2jVwyNa+xN0pw9cTzELGWnhNN379u7RfqANxk9lnc7I9PR0DRb+KRuBkcBvycZuZgOj5VV6Ku/qQ7nw6Z
# DATA nFIX3jKnRHxF0gmV07MPBAbnuSwgezlCjBzxF0yIf/Lyn9Tff/fy60TN8FeYfuQXmAUEduJvXv4y+Xgw+2R+4Adwl+spxRgoxhUR
# DATA uTKJ4IBF9uk1IjhoMLUbN25f6bzwZoAB/KRik7AIqAUSHa6i1vRwFop9TkIfIHlZy5f4KmTGFZHfyji1VvCjyCj/KzLEX/AiUU4V
# DATA zoGSqIWiM6LOTIK1KnqYUK1uKIXu7r4UvTq+EZVYU7uEM+3Db06BywcMEr7VAnloX8tCHRy7lpxAOOGNi6yh46zH+Y0b+NKJiuGO
# DATA GKkEM7Ci4GHeaUHEi4eRfVeFifWmcOhaeudFjyQ0gVuy5W5QDWyBFi3ODlWjf5gC8sYYommcciuql1p8qragm9BF8Y0zAkJhoMlz
# DATA XnQ4P6j5bFwwuUBpIK3cW38bijCKvsoz49AKks1UcZDiYD9Syp+fCmwyHNUCdwBH6uQxOXLnUrWA3i2oJpRKI6P+T9jrP1UD+RsQ
# DATA H5R8F4qe6tGXiqz8FPnQL70pAfFVffXqL8VRhIfO1QjpjYFdHByddTlOloHG5J4ZRK7WYlTLoJjsfrLeUIVidE8I3l+qlSTSroh8
# DATA Wha4TB1Mpy0lP77hMHu0XqDPxfykdkKx7iYzqyj3bhkvKN/FL7+MDl6NG9bqP6Bc8ZsEMm0ByVQPfvvyX4TcADSqcOycSwb0s2ju
# DATA 6FRqIjI+ZJXgaD4our2DYjycz9gZPW020T0K3wLQZVESy695aM1ACGBYgMAJ0KACywtg6kKDQqTaHWq+WPz8HW7/nyXRif0qjY5L
# DATA j6BYqmngbV8CE4P8Y+oo/RVkQKPjdKnGsUXQWXsx7mCfIyeKGDRBanQSXp5WFmf01+NpuMuDjzVsQ9QPoXzmFdFwKlog3Oqyjjm5
# DATA xh0Nz50uHeqBCgBh9N3FVKF9Jjl0Pet0LnH4kMAYOQWo4S+AObz8RzhogoIamvs13GjwWGoRpvRCQwwOqWMZzoQYmE2nHayprCi6
# DATA riX1XH15+T7z52rU/0gM9tX/pP7+5YKVtpBOossSRUM7VYpbgad+1SFiUs0puIq+qy1e4/8Mywp3MrWsf06aGTq0V+A2ODYpQwm9
# DATA pw1RJubosk+2Kdf4X7D3Sh76neT+UElsg0NrBAUNdoEudNQWM9l71hmi75QyMj2rh0nUHQ7Hp6QD9CeurqfS3PY7xieVXVfXOheO
# DATA LV/33Z5I8wg3HHor8EWBW17CnQmzMv4jnrZ/htNVdvS0oAaeEG2n5ZVgXc59EZrcKdYd4VNJCePCvNsuWELHQ6Of6jN0EV/Wovc8
# DATA 79dIue+u6PXr1+9Dj3Bt1Dmf94ZI6ft8T2Ev+ZG2bcyOe6Cx4Og2cly01BWMJy5PMOBTnOvV4hGFsgAef+2kUA71oofBKEU/rsB6
# DATA sVJF8PrfpArjPgXT/lZbQiNVSh0apQt/oJ+HFTiJgL/7mkoGm49Unrp/wlyooJFUR24JBVWZwHIZgKhSVlTqHwJmIrHiYCtwpZiw
# DATA HntarLhRAfPkJ453W7S43ylLTQnHStPW3G/dQiVBLT0Yjg8oEQJdfUo8YIhBLgk75c3EZRlnexHjdGWVAByLK12JC5iwabUYZ1gD
# DATA P7i0qPZ7EdN8gYXu7/4QmBlYu6WJkSe35spBlMshlzmKCwSUSwgn324Gb/K9caJoteYRTwoqMEmrSIhtjh9einz2TYbXznrPqn2G
# DATA jEF0ufqsjj39feQid9VtVSW1H9xyw0JV57KFtW/oVdOg64Bf+p60zZFNIjTOtEiu/wFVQabtqF+yVvOKJSP8PwgdNs+CfOzcKzgq
# DATA plOtODiKn0I9UKrHk7GTQ59AJGK1fkV1fo52/i23g3bIddvTynJ/4rR6MjJvMbdPf2b06Q2Zi6dGxA9hdxmKFPBev26iAaU1syhO
# DATA TpKDUfNgDqgtJdUXeWk9+qbmz4y5wuqJCaqO5bPXEDZ1CWhI3qElgCLMXrFNPFFhT2mjACoSfp8t8N4lZrR7VqgbzcYLdb9bu6LP
# DATA oZPN6Pfh/wfh36t+/rfVO7fv/Jv/37fk/7c37Y0KOpTqQks5sBQjg/ifgmMcQJuQT9UN1gZ7KzoFkvN4PqOyiCuiioDPeG9YLJ/6
# DATA 7XA8OXv9pG6DZ6rz5tesN1s+klynepsOQeQm5Bn3Gbgxg2UW+8PPcESJLYdqljr8NR/h324KOTjIlJdlpBjlDAKr4LDjLbqLujQl
# DATA a1k0GIaNUaRaD5VStolRednOgPTgH2ZsQ57AeO62xEz/iaIBOlZBcW9YHSVLHoLyKnlkyAPJvJYOWp3IetIf9J6NxkqwPiSdh5Kd
# DATA EXZmNk6K4/Gp2ShI5HCjoDQ7555QABnuGLZ9q4/J8oSv6sl4QrvTiUlkAEecQsrxJe8yOgmOq36gb9rW/bNJmYbMy0qUOX82ltEq
# DATA gLfIn7L3yL+AIc9NdaJHRtkQFibvCXvwf6vLwr+Ahi1oCE2A4KbiurVF0/rodEIa7sjGLLv9MdMERwwRJbuBHuPW6/W60j5m7aPg
# DATA VkH67K99twt1HXv5O9e5AvpsoGLVDWzW7SGAhfQa5gNh8vLJTWaT93Vhc9as+3A9sbENjHMsJohcM9THCGnemzV3u5uPth9s1Ajp
# DATA eNaFd9ZnFgr+YbI6VmyxHJoenNr4a0Va4OY9xrttrn4ts2P+N7yl/lzNo7qS0r3zV+hj81vQIf0O7MuwLOoa+ms1s8Gd/Devfkr2
# DATA d7h9/zP5IaLB/tev/mPqAkF2ea75qsqz7ThZpPAobdn9CHCgFAvSSgj+OUW9Kv9MfgzTs7aGCRqfq7sWqHV5NtQDvGIS3IR+qn77
# DATA SUDi/WpZXaqa0OJQHYEBdwrlutEM4sE9gOw56FSEq2yunqC2t8bl41DYnFUA9sjRGNTqmugUTOIC+REbchWIvJ92H259z91PRndq
# DATA iuxsfBwWMW8fbO5UvN3dvu/VX6pxXZ5AwrZDqvRz2HS/kluSbORiU8YdCSv6R9RLPqJT9c47ZOAoPTyXGNjfq/1Oyp1/wCF9lbz6
# DATA cyJq4JJbPSB1nND7+5/Yf1dPBHykKB3am0GB9Cvw4FWPyOWtJhq4u6oECK+VXyaQv8M4efQmk+FZ16V29A/EZeFF3mGn+pKCRVol
# DATA eUNQjhiDDmlckKWByu/TOe7U4fl2d+fB9tbDz9VZxV9qe23c39veMQ+2tj/afvhw+1MGU5WXUD4fqtgRng7bpmNlrDlnXhx11ESa
# DATA TjGJ6NQT/YSoQ8fZ4SFB1hYvUxGTJFEREaV4mqnL0txfkpcguvr8mt0NYFcAAWZfJyC9VFzIEI5bLa5oXHsR0LvYrMKUEzaffWuH
# DATA qyeAEBywLfLo9+djJYqrqCo/HCrp0mmZY3jMlYL9FYXmAwTa7qAvQdyD6IJQryZ2ExkWKR0wqV7yPjfDdTszaaO9oY3eCN25vBVm
# DATA DA2GZ9aW1puo7yMrQl1L62SeqCqaUUolG03hgpKbT4JBFgAHXeMxAABtxGfEkeiioyDHKqe3zIS9XqkOx7olRrISVK1eBXWrZ7Jy
# DATA ZzH1mfNUp0tINP9JUch/QAkQXQd12/C5FhjDXZJJ+c7eOPwx4jzbTtqZZjssRNPA1ARzaEKIoARtqvlIY732U0OBci8CiYwp5ucy
# DATA 8pwSypBKfE3WiEQxJrAh/JocqK3ZBLkKuu7/IzoYoi8hit4YSxKKzHXqYR2cYfmvFFCaSe7CJ/sp6At2+aFxS2XM5e6xuhbqW5yJ
# DATA pwVS4XId4anNhdXcZ4EMjO/wobpnA+4F37vpI7SitW5SDhp6QkFH2pMeLj7uTVFV0IQuov1RTTt1saJd/mauZkFbqeH3RF2WT8fT
# DATA vvmtbhKLV+5vbTzFn0rliWvqQsbxNayoEgf+jDzgiUH8BDnCbxJcSCWIcNwSiOqv/hJNTv9SfgE1IGNWZVGrQd8xVk8vU52HB3sB
# DATA /vqTeQ5Ir/Dn0bT37MSmUXHAhcqWgvGKNE6aKsBeKRorBgMku/noeQ1Uspy8WwLUfJGf8VNTdSwqrTdTnYfItGn6x7UPWvkLWJH9
# DATA 5Oms81b2AewDG2qjauToGXh9o9288e9SSUYhXXYOSu4a10ooQSBFNR95dBVeEGAdJAkw5SlkNOm2oPtAQ9pmK+rKjoa9Z0Ubq6yw
# DATA J3D98I/OhKwTIWN2lbfCBviVA7WrPjep4dXFFlTggBKthB9I1I3/LXSORwOkrddgPupLZ5UjHZiHDhz4qQN2IY42wwQj4EqgIReR
# DATA c9SgjgaFv5d0KPhiRDhgMgwPDF0c7ngwGPVTvByI9xoMDkrALZR+lyRh975F2wHMXIppQa0mIL56ZpQib3wrzfZvdfwnq50rj50j
# DATA LCCC6JzGctE6p5ouWtNx6kuO9N14yisrUuAsI9oepS//K3MQcGL/GfJfFll/BSoBRYhIsP0q0b1I6MoX90LcejYYvXCSFdF+w2HJ
# DATA TYwveBdPpuMXZ2TEodPksJp68oVa+HZ62Ov3z1KrPTQUovbBe9dEctxmo5O5JIKqIypR+yAoy3Z60JhDV/FWxTcmwwlZRWnndKT2
# DATA zRhB2OnDFRfTDeTg+cgSk1GMmvDwmJAYErIpXRt1r/RfGJ4BNb8v0ma5yHC8O2DWKIAX16Tl9dDSOZiUk+yPa0+LG5jDYYpOCE+L
# DATA t7La/h/fUxS3di8LAFCFTw+Nh1Ny4j+KI+AC0NTRo1uIHEl/3+4Q3YzZQdWFAmW6VeF2PZKwQppq6YSMSE0F3hFAfYBnEKGWhLCX
# DATA 5FVC+RqJkX3HwQUVB4z7ojqDpCM9TymemiqBR/y3rulc1xTmdHJDBAGl5ohCBWVP6PuI29QIpVSeUKoCucY5aoOxKhexAHv+lvET
# DATA auKmgQaypOE/vPBUNDiPGpUQfmTh3pE5MgtHJ847dbH89PcgGoGOBOScX6AY/BVIvCjqfo3Kkl/Qky9BJv4detx8qajS36inv0HR
# DATA aZpDpE9OFOSevIoj1YKrOAUcoVrUvHn112k5pKJJGguwUPVEKBeD2wYJVsa8YRkIsPG21YqaI6ke8z0JKjcZssTup7xOQZaqUMWP
# DATA Aplh49g9WeW+aquDGMBGHxvkx8OM9k1OC4pNYPNBGjX4q/z8c4TcCeltPfOC0d6988475Q1gOoELuSKq9zo/bH+g45jMejD1aMm5
# DATA jqzaSnxWjLaDRTHd0Og5gueBlwdeh+o2p4xN5zhnT14sQWIEfMjB6Qh/W3UzCoH2TJ379JcDTrxv9xraLGyH4F6LH2jdnSesMVMh
# DATA dDycZOJgBB7rSeBafteGPRThB9PxCPU6NKPq9jujnPJFRK4vCdbheYJrivrcTPy+vobCkqBHo9AgamLHV3Jt2JQ98qdfv0iFcwwu
# DATA JUoewbJSX+DWAV2xuaU6bqDWcncVcbQBYoa6zxp8bDeSewQL6RNqb6ee8ify5XeSveNccdxiluhdB6epN58dj6cDdeoGz3MOnx3l
# DATA p9Cpe3wpo5xYZL2dAKzwbDwOM8ccaSPrYFTWBdQHTgfPEEW47R4vXBBhCzLhqbTudUHXfF+myPiB8WIn9htrHYL91Ve5smshXZ/M
# DATA XVC1qLsave85LkhROiNutLamc9VMi9btwoXXtMtfvkXLZXT+Zt8p38HQCqhWH1KwbGGvgKAzCqZ5aBB/iX5YDN2UDxJBRSqG+UO1
# DATA 6xsYSm31fPwYBUAGvORH6nB4IdG2EnuC6hykIc4UNHeU1jllnO6lpjjgsQjHkSedBoOaKR4IjDFpO+4N2LFMhFq4XnPsElGDonqs
# DATA 7DWZ3khtQImGzBwoWWg6GQ/ZpxGfqQVooDfHnJ1kHXhZqUHUsR0R7M59TnOvlWv15IbQGIKBZ3CILhSM8uO+R/fzXU0msUDHaxNJ
# DATA Z0h+ZRgDjVXS245RfCKmowlSqaDiGqBQq+K1Qx7E2OOCCa0ifCpAMXQ7+9pv/WA8HtYk4iH/TYPendEqGMLBaeP0bMNWQaEGiXcr
# DATA 0c3jZy10RlLyTD6BP2q0jaRFWgfYG5u0+wG99vf5lLvQMoOxAy54xMWFkDWgk0AMWYCGnxZxVlNX2hu8rT/yxUBPmkHeH5wskAGs
# DATA nLP0J0wSGtx28+xkmIb9q1VUgMlLm7MXcBjIlQLHje7efoksyJxc4acTGUfgcwDTafQGOThahYYnrRN2TVB1cKrqnuSKV+oH4BOC
# DATA Mqr8DUyFfw9GCHUrH5HLpeIU0/y0Nxwy2vgN/nY4Hk8OeodfyPpAf92d5jSLjtHW6K6tuEMOfDX9xqaiPJtgVKps27ASOFTAdGqU
# DATA ANgpxNdUbQG51l7eMPN/qAuarwWSFzFzyTJtwTUO1dWqFGiwXUgR8EmhKxnAP/y1daWy6+LcDdAPINJ1TNFmPzGWJ5hooM9a1EFi
# DATA PxzP+0fDHqKTps8OgRBkS7qG/YJAu1CHD7hQBuztt2gC/odk7+FuyaDUUo+nfWOAYUvmEsZSa3jSW3PpKbFfmBmBTAvFLO+hPQ5u
# DATA Bv3eUH35ejPwE/IrAsvFn8ItHa7x/vi105Tpkmsugz7vqnePdHSF6acZf805T2Z8zmHKKucD20WkIzHwxeP+39G6/3MCi8IRf7K3
# DATA 93gXoHDgjwaO/xdoeUOYE2mj+bmHqKM3Bxj/f4FOVj8zsUTlk1cCwQdjXXJ5l1td0JZ8yTaqr6vW9svQDvXzV3/hdxvtdEgqBT2D
# DATA nzVDVs3Gph++HiCyQx5TFr07d26zCPBi2juLNiJpNcni8veCpjapMLf2rm1OAzLbndgu3chkphDrgEvml9Zrhm3hJ3oYuxsPP9rd
# DATA 21h/2MUd1328vbOnpTWuUnaDzlikxVrYaT3v9oHM++G88satz5qW3bzhfKIWfYeLaCnNOaOVHQ2PNLqo+m0vdyy8FoQ5EUPyIY+O
# DATA synJ/t2bDHAlQP62O7hu99mFj4OB1aF16/Zy7kP/lYy9r/46WX+8WXdOFgADMVLQz5PPVJOBc5nFBmLnMtdLJLY1YEaq9hTe7mEQ
# DATA y5qIqP92/mKVXlj3hH9mNCfhnGAo4a8ldWVKSPR11+MBPEB3d8DQ3l291ABs/9WHy/QxSuVNzHVx3JuSRWaBHxO7McZ8klBWc+5I
# DATA ETcSqJV8aXwyIrKhYxyxL6T75fUVXpS2t3orcODAAu8re8mzA2ihrZQOxngIk1EzvhyOu4YdPcm1jORonTaW8AczvvXRqVzxosis
# DATA U4mYAFnpkymm0NhP1dj3VzuX60vQmpxlWKsHNMywLl5J8mgBwsUlMzeeQE2mK69XzEnVAIUEQAvkTst++EXHmYzqThkxa7Gc8Z8t
# DATA Elrc0FPp09RMXv49ih5/id6XPwfb9FdYnMLIyWFM+9sAku7X+Ck9Z8H15/zwVwZajqbEu3Kph2gDgZe0TKmeBXtPa5vZcO8sRjh3
# DATA xPZYCHo4Rf8PRp3/mZwa8k1GHDnrrE/+QYIFALGfT4RnHz0g50I+cQ0HQHhBrnv6HhLXD6Y1vBavjt8BX2WKZypkIgh1O0dNDN76
# DATA KQIAAcy1phGpWEvecFI1deqJ+i+4/9P2b9m7uqt1IY1yKzm/wPSXcJsyP0nB0kr2Qbk4OQbo8Zb6g7QBiBZLA+Fu0Y/sQmCbV1yQ
# DATA XcGiFr+GxW8jMnkQSzBW2PVF4mpR13M9XCBmkhHN+ibkL2ZOy0Iy13EqC6oYHMXGcK3t1x2T1qCYMzFeUDUqi6CKj3gFUs9QGbYs
# DATA VHZuBy4Cw0nQG9XFit6U9UiD/cOnH2LH2kHVJDCuQ8fa7k4gv4ajI/U3WGT4yuByhWtxys6ppUKZAVfo3HTeYcv6tKXRxLbSxVPD
# DATA KAmttKuKVsfKKyGwUD2ttCrLbjlofqzSGd6HYmQl9WzY+4xpxbrdqEXATGXGGSK4ch1AGLapk6y9gDJ4fhrkB1MNcE+jWXTdoHr5
# DATA Gl5q2bQbzWBI1ZOuIARH07w4rmmICdP7ui+j1Susp/5aGQAXcqDuEp1tu/pEPd3xKnF0cCRNtyOvBYYgphBYvof2S/Q2RDThwahZ
# DATA 5DPO/lNLOW8UWT1cmCv0fYq4KlL2VHBQwwvnXFsUjDOiax7HEo55nL4xKYDBq5XcYFPTnCMWyIRg3K7aIzef96Y3h4MDi/d+UwkK
# DATA 6fKBSf+X0aoYIYCA2n9GcSf/QMGgBpWm1F1v7+Gukp7+i1TbkLD0Fd65pBz2pXY5Vv/9jxIeEudY2zHOyRezxY6YoHEi30visvZM
# DATA qtN+mE8hHbAqw/PfKp0aZO/aD5MvFgJGFYxuw8GP8n7XbJd93gTVC1rtr+INhtgibgCR1Pemprq8IZ0xB/tltSOHG9lOF9Vdimzv
# DATA qjEC7prYmx2RcxmihcREORWHE2qG7p6Xkt2saJeb/wM0ItykhZriBwanib14jeJS7yCeVxPy6H9nvHvhwmxf7lOFHc8tGGpAdiBL
# DATA chXqbuOEky8Z+fVffF80jHz8C1T1fg0BGvpa86vKEDE+0vfIE811t+UogJK5dlJpvjizp2AR/d43VLQTrWL/FsGIORZTM2+Zt526
# DATA 2vctMrOOOiq+RrzOnjNmiVkZzfsCyNxyGkwhaTb2frrLPXC3uGNRfoSDtWl0xFZ/kIOVCMWe6v3OKkbzITebBf6ihJKLvaSzcKlI
# DATA WxP4gza0nzl7BW60wAI4YiS+vXy0Q2fluF/Sy1X1WBwXzhxrhDM1peHbcrstC9FYeB2jClGsdyNYZV2+JNLv5/3HsEHxO+ADXgmy
# DATA 8quN5QqhUHp/gedEPRFSy+Do0gJcyartSPdTBoLzHFV1aoX/mSxonk4CIaoRKSHUdHy9DOv+JWPnuyB2gcHJGpYiI48N2H+jhQD8
# DATA 3NHPQkn2aLEr6O0Nqk07UggJ03uB9QT3Ey+kPgzMuIx/CjbtZW0p7d7rO6ugFM9bGv+y9xJ9MKXgVCNn/SZ4oiy4qYgLlXCFAt9N
# DATA g3YRKKmFXiO+bK4Z2dV4LHAAjv7vTdl3oBuLNpqplZUe1RqWKyhYXGdrnajV8Qc36+pk1VuJJMzSd0Bcb40PiaoxZxz1mIGnHdj3
# DATA 6ksvjuuMUrISni4FZTbd97oZRZPS21I0Qk0PaOvjza3Pulvrjza6n6zvfpKFERiRbepQe8Sai5RzKxrmz3qHZ5eaSW1g6s4OJyVA
# DATA HaHlNKrhEg+NUEsdqnPHrjQ5i+KEg4grxVkw4sqPfPi5d6m7B2yCMQqYlbz6OxOFCoZGp7jRqH+JoohUomvNuh+OwbkcUZn/SxSO
# DATA /0x6M1QspqORNDZAx4gZt9cuMp3/t2ndVIzeD3h3IXN5UcBWbCS7phDtdJBqbNtbx7dlVb7LxHYYM2VAiCLP6h6JiShG8WKP23bx
# DATA NcZJTsCuvak+c1iJB3QOj/ZNyY6cKdh7errIRzgLlVHEgBdro1DK9Ng3ce8GRdE1CJUbWblYPICp6qHmsip4F2tXgsvNfHZ4E2u9
# DATA CRU1+zdXVyP1O2TbtlHqaT6QKG3YlsOwSDdtYwGLLkBadw/mKL0jZNjarXfvPR1dQrEViTNF7zJKpMpZo8jnCilQNMJUvWB6Rweu
# DATA so/edYi1WUSXa2aSBAztIXpiVi2Ls9hQvnGaHzDMsaHx2w82uuv3FYl/vL73yQJfBmwzsBSGyjdnD8NH3DEbEBTl3G5jsBfKuxDf
# DATA Ke6sQdlY0CbTJBHIu1AoqpMh0FKsdHn9PHfBj9gwDcnoUrLj9ENdB3qHxwVPMtaL2xDVse/Y+IG0OOZyJ5rrPP1oZ3trr7ux9aD7
# DATA YPvR+uYWKBulb4QY+eP1rY2Htph+Y9UfYL2Ha66Dy6EeepNIwV0ArqGI4wL/h07m0FZowbu06UGHrgLsT+CTFOzltfayjgnunO2n
# DATA u08+7D5+8uHDzft6KnRDGFAbgk6EMmVZ2Nr+iOIbzLzsu0YvVPWPkOyh6ue09zxvRCC/TeTbihBUg70a2TjC4yO6b7igtjrK60ib
# DATA cPTkHaYtHdU898W2cVwrJz0lCx3483VC0dy/e+uOT8aTiENgHSnKQoc10O6WyYAR2TGr6L/rXinZf6l3pc0tUelFGB2t25w/XNOz
# DATA UGPlqLRK9VaXVrToBseno7zvNBgLUJJaM/eLevyYZHXHltrJxEFYgL51ZRIWI0CdlStQqW+TTJxHqFmrgpZduEvN2ywgoY80/m/p
# DATA wsdLQ5hrCfXBtSMHG5vHRSCDtVZev43FC/VNcDaXWJn2yzrJQUzsatTZR48m/JXhVqLvY7FWXGolUFVrck4Bo7oHGPfLAcYCMu2B
# DATA 8ZAUzMLLPEEsVMQbc528fcizqd8VPMl4HpadUBKszBdUD/m1tRPppkTGWqPspDLQQQy7qRbbevPZOPWDfV/fG0bWWxpGJNOM8rBs
# DATA QeMT5oUSYcV6bMuEFCEPK3VP54bbusdXjs8Ioo++dJO5f3Wv7OakoTA8RVFq3fn0bkU5uo3/FTeetmPkV4yAA+noH5S+wVul7fuu
# DATA hPBH+XQ2OAKaypu8XXPonTwM2YJta8hDZTO7Yl8V7bTO0CWlVNYSksz6CzqnqtQ1W1bzGHEKtdNI2EO1C+/rKttBIxitiCaGNnfU
# DATA 89TGpqvHILXjSN3KJgWpoT8xMVKdeRXqPpIL340b/KlHtnAmpNO4DDaupUfz4fDwGJyAJvkJnKnJdPBcETj8mZVGxUY8TtRfTtTk
# DATA 0r7lvvM7Obx2ywA9Y8iZ9EkIJmkqYhAX87sKy8WUJH+znrU6lYgDXA7NXwhEODvjtkv5dUYACxh26CnpCcKna4bkXp05u0HFJ1eU
# DATA ERZVdDVxoWz2YjfhMkFALmPHwnFxL6sDmO2X/oV5ibFeay/R/4hLK7VqYzjogWsK5VY9BNAI+NQXqD/xPDNFE/pHthLPXheXuali
# DATA V+rWfbqa2L2kFSwunC9ejErR/TvJQ8SDo3Qe8wKgViDTKPGJIpnMD9SIkic7DxPCjKdMsgzrRhi9aoaneVE0l9NKUbj+sxwE0CFl
# DATA KB0xCeDNSx75pZg1/NkCyORSyMIysztX62V4GvUnirdI+ih3hK4LvX60OX3j0db6p+vfB0Uq6MfU1FH8UEzvhMuiG8kcVFhFGZYc
# DATA UdlW5xEhkK75+9KO1/xlte91WKjjeSssdaQi1cClNDalLRftV8+hT1G9XiDfoG12ScTrGNy1YXmm0hLk6yiBNR9lJa79Pi23H3RC
# DATA fu3VhowEXNMNaBvje9iOfQfySiKujcXhQaO5OuGDqUVLYqGY4PdezBjmUnHuM6YDFpDJ1ANeKBTmA94h5nHDZIFxIEcGo37+ghBH
# DATA stg866GeThVNsHA8noO5TBtOdjIPc0gCaEnsoYVwO5SQkCESnL6YQaZ4FWEkdvjbQf+IFTOY1ZTekPNF5QXvDz39DvLGEqvKvFOO
# DATA FcPD9GpStKFRysFUDWbqzG3OUIiV32U+IFocvcd3utIBeAZ6ikT+uOcOSrJafyN0dJmLmsleTih444RwBpwwXXS8j2YArJH0vbfI
# DATA okFTDbdwftuJ5VkuYmSZN1yA9wRxXxODxHSYN9QhneYStKmfTwrz42A+GPYZ60pdL1CtAt56FUCmN2r7aaPPSRJ4mihChapE13DU
# DATA gd6ghNBuLhlvggJuWzZbUemNmHivf1YFssR4lTnHQ+mAthrZBcphZzjr5z5kNctf5IfzWe9giFhZm2k0sRm4wxMmGO4s01JzonYe
# DATA rAy0T5ONlonGhLThSKDAEmEcL0vMEJRZkkydXEljalAFwjwjNi1cU00opoOsU6pdxuMByjKez9q3V1dZRU2pIMWHu+bPDTfn42Vc
# DATA dKWTJrnoSgic5OWvyP2joWP+X/006gNuAXR+qcFKKS8Te5f/EypywA/91+qoY144vC4y5VPyJBBGmQiJ4zPLExsQ1aPoyQ7dw+HQ
# DATA DXNaSagz7zegWrqRc3BlFs0tw/XxHUUE0q2DeON+Ftmvkfg7mbRFHUxY1Y7ttherh83aSL3URJZlS/PwJQ0ski8L6CuON8VQt9fn
# DATA 0lfjvNMTOoGKC0o6mbomG0m0hn3MJ43j8BnZhzQiitd3cvfwdzcNoiDmJC6atF48llgOPMn0NbPmKrjSzFEOCfBNF2UyuM+YwC/r
# DATA dUAVRKB5eRiMnWoT48R8MKje5nyEDu8ngwJudd3xF+1FUPGubEPV1AUAL2Puep2wWLx13b8TyndEZDuSEkqcOul5n9kkUbarCwUk
# DATA N7rbEoe2Sw4i0hs5XZC0xlxJ7cIu6pCXp0pBqzhi4JYLmhTho85J08EOJdyX2yMH7WxpR+OojOKIe4jGhKfQbULm9uIBCI0sY8Z9
# DATA kZ/JjEmXJOQ2DY8IhzfzuAzoG0MsaKuBjkL8Z/T2BJb1HxzLwTd/Wq2eIUCw5gMqkbJdQGsuUK1p1Q1ca/tkYdkgsSB3p5MTDJEt
# DATA frYoK1gzAVfUl18iGoR2DdVuu5C10YR9OFabKx8YR6C6DG1xPc2wC2wMRHUlmbg8QupnKmf7RxP0yd1Jb6BZZGAcQjZnH9YJlZkK
# DATA OyiziwwcnjqKxEGbELck93f5sttk3yyQUephP6KTA/9Hyb5vMFFyjaedaJJzUS3rRJQe5I4wYwX4uZ7ylrcC9UTOAcfmIocXj7Om
# DATA CIRUX6g5lSUhpY4scRFcdJY/7Np1l1QLBkg7MsvOZhWNGLVElCnqXqFMVTdSnk3k6TCErORWpgHhr+n7fpwAhGJTVPxjsUgLf9i1
# DATA CNQ11RSgrWQLpsbKX2R3lHJX3fU/uGxVr1eHkUbdegKlkht25YibHc6aIMXB8qZ9ihYrSdV7cmYw4opB0CuQg+n/K76KXsfqFjvM
# DATA FeH1mFVscFoppG2kjgzvYgC3XEYf7W7m4wZfRHHcWTlrjmhIZlpl6Ousgo2BjZVi51PAhvjQQR1zPzPeAeVw7FSTP1Kjj/Mm1i8X
# DATA rZaSp1P0lehniUG1bG5MLejYwT+uMFXup683WbquNzZdi89Zlbhdhtu+pLI0Il+YIMq2dgFvRW/LjPkOQdt4A9Z3Ykc7iLmo0MaB
# DATA 6mmsTv6h865Saau+xlgMLHXTBl9imV6/N5kxyr4XllmaSmwZbUNpXnNHV2uSm3N6SvxRE+xJ4uIY2Ymlq9AG44kpZVCf5Rycbx7k
# DATA r8vxEWXdyd7UMpJ2w9V1QLFZ6iQvilyAg+0WarHSbBGEldZzBR7Ty3OtZfViRhpaXi2GEFWBVswV6Iyg6nOLqEgXk9ZERMWSSreg
# DATA pu6wdzaeY+S2I4SEbHJJWhKwylKpJHqXgiVdWW4Z+Ubxofp+A/9UXETcth0VrXsJN5mUDRtaKpXya0KMs0HtvBStzx7TVjSrh7cg
# DATA sYQGHqafwfwLYEGzpZy13gziJqo0vZ4pcvdI36eWcXklL846wxQ+6k3k9WlR0oRMZ9l9nk8HR2cYH8+kqLWMKotvumbZOp63aUzV
# DATA 5aiAW+GW7ikZGem17YxkAlmF0t9y52uGO2s8n2hXnESOXp06V3V8jLSkIoOwE1DlMjb1oJbe7E0GNyE70k3K3ZGSlwG0QfvipkYE
# DATA nQDWGUUMDAcHzWn+J0pEnjXRjNiltzXvHbLsT9SMD9W7c50JqJ/3+pzCCqf2ZKwmYjwaHNZA1792izAWT48hdVNQ4D3zuVCX+boT
# DATA sMZxh5vwD/m/aYvX2xmoMhSrUzNXRO7ZbFOOrYwrdxrPkZJ7gli1wI1DTXD8o4Nx/8xN16N7ikq82trqrTvJjQT/UbNVniDKS64G
# DATA 9QpkrMhbnfKVWoPDW1V635bkXTsoHo7V8VkH1y0waNURHaQioRSpjayGCRWFoN9Di97PTfJocssmlJ+vX/305a8JveVLTAb98ncY
# DATA ef8VKBEjdxJvDZgH8T5FhVQT7I9VGi5KKUawYEpqn+ZhsnV0WlOMUZVKIHV2WiRPnmw+aPqiY43Su6AnG2TaxfYPOajqzuqdrIos
# DATA LL/54oOube/iMOtiyuvuVKhh4GNfmusVNkgIj2QxzPNJ7RYzyrjWl5NCECrCbz1gHsLv0XpeXs2fvPwn9fffvfyaTcCQaYGw+sIs
# DATA 3zHohV+b1JU6Wx+Za1/D7HtNyDmLTQP/q8Ud+urVXwGAhJ9cE0YXs9eHnK5c7jJW6G9N8BoUEwDHQjcCm9gefRIUfSWFAAVvgJY8
# DATA 9bTm+FmTTGn4p6OuxiegULXBVpGKdS/TSMdN9dVVmGlzDFW0QZasAmxWDWLmwlxvDXmiGpo5xM02yVGnBXJQVQr/bq5Pn81h+zzG
# DATA NzUh37a73f74sNvNxJdN8Lns8Se11PQsBceOMXjUtPe1UcvYtHReO+m1oF0WxGjUr8HoaGxgYWMNqlsmxfEDbF37MW4y4PRKjOtL
# DATA y2j8WyupON1FeYUvpX4sFzstV1arJLCGkTptvctGJVVXDrfFxgn1zNZdllNmibrQ6ye7V1aGE7JwMaxNRwB3yfRXoC+x+fhkPpur
# DATA m+xZVx3x4bwYPM+7z6bj+aQW/zjeKV1KDad3iJsvJS3ATK0pwO4qUa6dOhlQ0iXrB5+wyiaOwOmqsg0eLdz9GW+kqIWJxBZPvesx
# DATA FR1qZSVqKFrtUPW1G7cDG7gxwAuRTe8A9CH1rFBsYsqc+JpYN0CMtwE87KfGZfEfKF3UModGj8YulnvNI23A5DThAAmEiHRlRjRu
# DATA MifG50yPm+MMIUEjOc64vURQhoQaqWAvupMS02wAvt2c5w4/oVu9Owb+TYvAP/iyz79sxCM/MChv8jc5DuJvmT0pTHoHQpw/934G
# DATA PFuthQaK5MOzxVykoHJWRQGamvxLki9ZgSD/MgchaVOPDkezoSOCOO4IHr+kax0R7jGwuHFBFy/UFqJzJKVgr6VK4oKzXYci2937
# DATA Oxvre8mP6cfOg0939N9b2x9tP3y4/WmdUl/bZuhuVzSP+tiAbVWN6DTFqx204AqwOJrmEbyowX/q/OTh9v3vdTc+c68NrrQTCZSm
# DATA PYc3tP78RMlrUjG1aAtqFVM9yUcFxCj0isPBoM2exmAJHc3atzIQINTCdtGptNvF3d/twu7tdlProV0Mno3mJ7jg8Gdv2Nzd/Hhv
# DATA Y+dRPbG/P3nyWHoX0nP6p0YV1JNh7+Sg30tudFsJOb0OZjV9uXQEVZJopFxZk9cJc8f4Xn5GV4nIrYrE590zxUVPNl4MZsJVwAN0
# DATA zqkyg+5zn0M7cJ9zS54YnumA0pd/b68a5jJp7h2Bt07U7XSBqynCi0rIMwHN9DsAY1LU7A/+7X+/x/+d9KY/OlA0aHL2zbWxqv53
# DATA 984d/Ff9z/v39u0779zVz/j5O+/cvfsHyeq3MQFzcMpXTf4rXf/vXLs5L6Y3Dwajm/noeTI5Uxx+dHvl+vXrO3mvr2gHbo+0QDBB
# DATA RNPBkAnU4hTJ7FhJ08+OY2GKqnxT1bLC/FLf6fRvMI8CxQLq15/pp8/yGepS+CfgsQ0HB/oncBT997hYQZ8puJSrIpotw61LF5ma
# DATA xhTF1n9Cm/pvqdrxnjl9dbW25ul80Kc+MPHVfUAlg+IY415fManDoRpQYtwCSBNi1Azm6qsGzToZJb9A9LXiPZyAWDUxgWiMQV+9
# DATA aItYG/KgQmGCA/lsSMiK9FL2FeX0VGboAp5WzPqDUXNQ9Gazs1ro5+mOIH1EvsyJCCFU1U4HEAhCUv54hInRe5TB5kR/30pcGZ27
# DATA xEvf5H9rNGzkdzRy4lqD0WQ+0y/N9G6NtVnZV7GDkk2/Y007D40ivuhNl4vX4O6Kt3YlAU3A9AXi7UnxTE2/Og5qy9eTUX6q2lg4
# DATA P9CwqV/98UNEvL0HBwePyxEF9KGuE4Io7WDWJwPbw253MBrMul3uGSnqx1+ojZA62EjW8ECqExPRCn11YhSaxeGxkga0n+85WUAM
# DATA VMmFUbHaEFiwwzbhxNtfsEan4B2Ev9TkTc/oz6Np7xlshqjjqzdHT9Sznp0DlF3H85k4A2q+Td265jQ+nnZbA8mgCcv23gx07dY7
# DATA zVX1/9ZgsEOItYYy8KPVWksvlunxTn4ynjGtK7R2hyJ0aGl7CVac7O5+kszmIxgZHAYokcogvuFRE9cS/8IFpRVsTpWsN5hg6hBe
# DATA afcr3ofowflZ46Px9LQ37ef9xuPpGJxmE7uc8q36C97ZGbigubOpC5eYIE4gdeF2aCnDlzigILrb8yePnQGCQdUZGFHYoV3N4Im+
# DATA AXAMhROOhrDUYl7Az3iCQdUiOPomu+PduCHn0cnNahfD3Qtcdj9dn6seTgc/YiwKUDZ/mKuL9RRpmv3cXvp6M4B49f3F0YhVipjJ
# DATA H9X8A80u6/Ax0kWYFloTcdfCt1mTy2bxcdyH+OHRrLHHCTbciXrROD09hdifk4ZplTLc2BbDmXXcNhQPyRWFhm01hbjk2m2BkQQn
# DATA 9eONPbasr2VLeHqrjRLusB2xe2B+wIKLWwcmsA3/MWS7bci3AzoU2sPw+iz2NV3TkSFo++idRQZSjQ7AYC6OefL2LW2cFDbKMhMl
# DATA ZAPhirLk/cT/dpHl0CdeIMLp3ijSMlaX2umzvMRRkdmysLPqnsTc4C9lMDR+kCRBRC19VRZj9zjJGr395dUMNO7Ore/Wk7dXb8F/
# DATA bsN/7lwQhi1v2PeSW/GmpVlP0RD9QVa6+gE2xKKFwc2cHPUGw7zfQo6RaAdwO4hMBm9GFqIWtVfWkz3avDHrZcXk/d5nRX0yylGX
# DATA zBNzD0zI4DxzoooeJo+3d/dgV6DHrB/VCp1Tt7uTCYXJWcOcUKDgm3pSQ7yKI7XRZ5njV1LMh3CI+7OmvrEg+qVXdR0KwLMfqdab
# DATA 89lhTC1WWtmgGANh7c2osiajadTSHwDrfWt1tbW66gXNUF3N2Y/AKhUPPTTNcVldK33TjnaYzxd/0St0iZpfumn7nNn+cldVp38g
# DATA bMyj5/lUyaEF+MAXfzLv9UGmG896qDxuAyBPbzAiG5RxjYebn8PiCZgAr53kTaHFUQHowneZqZrV+XCI6Ypq03R/vfGDXuNHq43v
# DATA dhud89v123cv1Dde3HypfEoib3+cE7M+GsxQeu/bzE8JzYO3Mae5+hAD5lZ08M286J70Jiig0J0IBJT1+3ub399AA4i6eam7EziQ
# DATA pQ82d9c/fLjxAOWwwYm6T+Ljh5uPNvfoaf5iAnZFeLrx2ePNHXo6HnWPKUeurcJkrbVzx65MJp2a7d3CGRl9MRqfjrReINE1kbkL
# DATA elqHdsBDHnTAtkngxl0sQEiHq1ndKwGfdWfT3tHR4FCXkcu6mrzXpibgj++urr6z9t3v3nr7zjt3Vr/73TV9a8FS2INIoUWj2xyh
# DATA 53bCvVB7dw432MIsIvjIPztD2Swysi7s3llXF6NBpKMxPU+z5nwyUbKwReHT9ZkbytZ2d2djV1FftZYP1j+Hfz7d2Pge/Ptoe2vv
# DATA E/jj8431HXlZKVuoQrU2nkKcATaf2G6R/1hvCocOYRw6QY+AC2BD0oxvRm/7ec/UY8AX4LPkID8cAwCIKSiPAafWoR23DzO5r7dk
# DATA pyN3q32MHTK72xo7/Ma3t7qfbD98APWfFYk+A/fQHvmcjivwtT5ryM0NDtDu81NLRyyBIu8KQ6Pwc1xtid7zg3w6Vgy0NyoSCPXG
# DATA A8vwPZJUNJONF8e9eYHBH4eHlDDiRP1OqIGED3jTueDCZn6/7TdqDpyazbUgNQPNM+4pS2E0+biIBwfiwphCFbEH1GyDzpmLzM1b
# DATA 5JrcI57vob9kO3puadKhUrtv7lmwquRoPpvjUo3AWlgk6IBt9Uryeh3bqtYaCN2u2ENPCvBYozSeSqBJfqQW956Sl2fqWk9dPOmd
# DATA JarVEfGC3hBxVpJiAgK/ph29Z+iWvOKw4nPLtlrsNa+3eIvXwND2dbjAWjmDzgO9SikToaVB/Fhbdm4pYtdYu9W4vbZ363br7e+q
# DATA //tBAFuTck8fwmp+CKHPqj0m4c67XU04WmZiwXsGWdgm0MdRb7gLfB3hx0Bcxdzw4OBXQ36fZQGwXipMguCLb0aiSCFj4aYxzkXa
# DATA 5363N0sDMW1fv10n2HZ/7sS3IrvzAGGKbAv8LJX5I+eCmLYhzKLGpbKkodb0+RCimnHWxj8k34XiuNcfn0LUcyGGYau5DPmegGbn
# DATA cDxsibPAIhdqXRkEjLTPws1Cf6ekLkw3Wddx8xBLXLO9Jv8L/PlELRzonWpiKFrTZwf4WD/BknKoXvGisEVdpBTdN836eD6DTF/u
# DATA fUErvLn0vq6F/D9plI6YDLVHooWrNdqmb1YN6aXHsdma7ay5LeieuqeBriGZmzMA+vguyjbqtk8l4NftW8v0+bHuq9HHOqKqFFM5
# DATA KE39iaLqNOfk3C7p5KNEQ4RTFJgKgqWK92xrnIRbWGp2ZUZJIfU7EE3lWm0rywqHuK56r4lH1kSEXKFO1cib6s/9xlrH3yeV14a1
# DATA u/W7d+DeoJrLllkYiR1Aalyt7+slxTGYiWBHkM6YE9GFXtM8geHypFgF7jsMeJ4fhNe3uuFsxtcS87fyTQxsM6N+3ufRfCe5b5Ym
# DATA UUKR2iwzVFFqD8Ykf67GcHqcU/0nqLlBDtwD3Dlw1gIJhi/keH8kSjTIh32UMp0rmz04IVlxKQdSUz1ayy/rMQZWxrk6higy6j31
# DATA yiFJ/EbPC1kR9DYD/1uQavRbhOD379s4+XhpNXjyUfa9jrnnrkkOZeqVRQKzna1bTc7g2QjZ0XmhZpZ2gqvaKJzs9AX5wyBKoDk8
# DATA USaOgMAXckMBx7M9jH7UQaKlu2UD0jT56UKjtd5k4Fy9NZlUz7VWt4baJwiWhcgbNDPfPDhr6L2DcToOTQCRzAQQ9o5yMIxZM4EE
# DATA L7KmTxmcYaykTrZSC/NCQ1HLovZgl3gMjcPEZwEukzpaOvaqQD0zyotg30HLzn6HMrvUcS4tjx4fHRW5UJOv1pM18oJwK9WYfgvn
# DATA 6gOqsa01h/QTQcL+EIU784aqdxkbyrhxICt8RUC9+yn+cvN2Oy9wc+MXYXAMFLQqHESagswyy1FVnH52PtDIx+oyh4ZoXKF7pA3U
# DATA D3sJAoYm6t49GPdTL7YU3M0Z8Xife9MJw6xDlVNGMI2+mai83w/mZCzJWRSjpjG8tUDoROiDySTuBfXmI/ByrcX6kd2judB3F/jh
# DATA rCjIFFgCYQFwSdw+Hyih+AufFToTAt0U1bwfq6VMnaLdKfWwaY0s5xf1Xgu6F690A6vgOygovXMwTrFOA8M7HFR/9m9qUMsakuOc
# DATA B9fSp5U3bov6cOFQDCyigRIZK9LqkjFgk/xL57PJfFaW4bzMnkzeMKbLqA2ANTgAW7Kq52AM3jRQGw/Slm1HGld0bTx8rg1/pixj
# DATA xBAyecEQl+j8r8Ho6okPIDM4Et/LQaEL9OisJt4qXgD1Z8uoVNW41A0+ATvBGVxknAnQ0ZRF8/BYdagmiKzoGm+nNvhK0PjpSdd4
# DATA O0jJVxRzOBLY34W7DWFb33+yu9ddf7zZ3dv+3sYWENcdQIw/hHUBiwSZhxOToluriNtOVY/Wd37w4fpW98nuxg4k60UNHutMe30l
# DATA PKkajEuPSCRsxPh4dY/Xd3c/3d55IKvTn0CfxOQYpwL+aVgGSGiGZ2BfbmJRcyxYPaH/lHe6lmntgq3yyF9BJgA8hC5VRHwBr/4F
# DATA BpRbBViUcQ1YlGjQJwBPY9nzfjrwJA15GYFtaOWfdlu7ntMXXazQCj5Uf7ZYDUyfU3l7o8LzAvWIEaV2G8BYXTFB37vFJsb+IevF
# DATA DKMWha1OlsqChYV9K7JqNoVtVET1TnpnYKitS9Wua32JTA4/tPpO7Yat72TqbgHXMt/qS2FD7uqSjCce1HWfhOwf4oWYyqT8paEU
# DATA 9aVFFzJVZkvzXkEJcCoJyo8s/f3B0VGO0H10I7iHjY7VnAEvURKvx43RX5+Z7XnKXcFjwXOf6slXD/WfMs6qFR3uRRYEo7rDcGNS
# DATA te94PQEHjlI3cqwON5XtsnfAfYECwiHyHmZtSxY5nbs91LpHbUNhEk3Tml6UMmgJ1m7ZMp2IlHoPk4Z/qCe4UR9hjkx/515opR7Y
# DATA lY5YUGgl51bIuADpsNc/Uw/VDRaDjef71/WCXKecanMNNwLFtW6XMuIcKvGEPl3wGSjqFNueFdw8dT+7SGUXUXmDXoFMNigDj6qi
# DATA ZQz/fnZeOC5Y1yIa9niaqx48O54Zu7nkiOq+TsJzM9lBy0dil8GNL+pPz7pK6PGDO9IHavXUcxMhSoZ5IoPh0XExH0zsz5kirDBm
# DATA cupM70vXYjTmz47VIYGufYA7PVEfAJtD+8IZKKz9bt2HDTosHy8EF4rOsPQBinnWDoMKu4NKUV5w/YCmEX/ZDFQImcLrLi9qSAzA
# DATA BkqpzJhMdO5pM3aELJbTdYteWk1rrUttBJk0eqkrdbfyJKgS4YEOq6XIQTVMy9y9GW/tO8m69U0C+4qSf4djxW5Zx5QYkB7yQEdH
# DATA YgCwGR0OAHkeofmTAyWg9odndAdsRhtyYvVff4rj06yvvZp78esq5lV+lO/zeEmbDXHwA9jf0xzO38Sc89nYzkcU6AG2urGCpB3N
# DATA E8IxUSrb5buuq7ZnprLymMvcYtatb/uKDSm2YoaNZEfzawcyLbb3SpikHgCf8U6UXbIsHGGPgntHGBwrQ5nFUVOl3HD3k/Vbb9/d
# DATA ffJoF/1aKJseh0E0i+OeelmbeGjFx/mL/uAZHE9U8yTIPCaUilX9fjpKyRyEEjDq48XN7dlwfFBLbzDpzzKXhxJF7jMX42m6zlvo
# DATA egdYneSMspB5TsW0W5tThh5CAct1/LVYyOh6U9RZk/nrXiKmG/VKBTY9V4/B+s6iF/MpJfnRMR338VClUViCKyEShEHWKA+BQ23q
# DATA wwLcixQXZCf6TUkr7lVqqZZIc7BsA3h1acDVRQMdoOcch56319QNPdYISmkhVID0/dK6Q1uZeF3WHSWeNAjkLxZxHuvJGZoJyqPb
# DATA gw/0TajBN6Gqr3W8eTTUHHbaGmrJ3TsgPHp7dVXIDzps3E52K1n7f3/yv7wNfoB03zQ2xcidzmRH4gjdhZGyiwJYL3kXEVGu6D78
# DATA R7vbWw8QUr30qkIE52o3DvPUEBnM40JSJcqXoLchL72mMHMJAoDNK2kY0HpVFW0Oh1LNZuVBuWv/PcSu+tl4vv34z3du3Vnz4j/X
# DATA 1tbu3P63+M/fb/zn9ukoGY+UMD1DdK9+njyb96b9BO0V95Iv8nyCUU5wwBQPQbAH9Es5sz5Qz9WBhOLRSFC84XEmOxHCyU8IMMLE
# DATA ZaqjOBrrH4MJ57l8/cjQ42H+wv6YzwZD82vWM7GeNumTiSPNTyZAKlZW9sDFMNGZRUFPTDiIOFvpys729p7W1BMAsCnXQEhFg5qS
# DATA rTzY+Gj9ycO97vanWxs7Xf4yvTmezOxH6cqTrU2vxgKJUp//LWugqSHRspX721t7O9sPu493tgFV0q1tfnR6UyaVbPb9GmGJpmPo
# DATA 8e7m3sZVaylIYL//cHNja+/KXRkOKCTw0fpnXaig++Hnexu74BRpA2XMS3iuRGicwu7exmc4v2m6/2Q0mHVWHghpzir9ceuzNgvX
# DATA dAXBcNujfHY6nn4B8kGTPYL6kOViqud5hXJJtU+ULDNAAzaXW9nnlJ6dFeCZbXVhhGyUKxsv8sNdcDtsmzPJ5zGp2jg3sVeKdmt4
# DATA 4hVyqcRuAqdqK5lnZX+TsJ07K5/2gNd9eBbpmJoLvaQbH21+BrOzb2diC2YCYx07TyE/9BASzuhHipkewIo+HUmhmLAn+jSJpgSc
# DATA oKKd6qVff/wYWvIauo8rW6R2g3CXjtL9c/vlhdsX2g/J3v3H8Y5wPC4XI7OF7ZA18t0IM8JhVJkDn0vOEbFMcih7cAgaUDOu4rA3
# DATA AR/WLsnc9LAi5TC1jv+VCen0LYV3oBPdYlxNDY1sDiZdpyRm1RuYjH4rbkgJ3KwHL4Y5AgqtJpgGAF8Mii5umMNeMXMfzzFtL96g
# DATA /NuaBK9cT7jYIYf8bj6GetT8jfKZdDVKHfMrCIXUVmbydKqlBWOmqsQE0BPqqx4ovSM9Xe9kMERX4MHkLkYxpq2UzP4WxXUwSWWb
# DATA R+ogkF1+AH07Rxp/kZyfrySYZp5lS/iNlyCQGkFNdTwea7lTiZTjKfhQNdZW1T0ErLhnuN8ms3vqq8HhyYQ+zdV1qKGjv344V48n
# DATA 6sbDRZ7frS50caF7BL+pQ4PBEd79rw/H17lF9fSc5uEiKWBfJOc4+gv7vj8dT2R9RxQ7XDJG/bZ6lKo29X9AVPTCUZpgnNradD7M
# DATA tTFOGJTgEKWjoxnFvlD4MX5AIHw5PMD10KfT3ca6piYtJQb+YWKJsmqL1K1IfOjv5h0CetB6ud6IvFcxaXWi6qbqNChQb1TQRRHi
# DATA RY7Sfo6eEOG2ekrY07GO4xGkHZqCcgenzNzu9HAah/jfI/xvyoRKtJ+FX1SU5Qxjh+qyeDoY9cenNQiB5b+Nt+A60qO+GbXqJXkj
# DATA Hw7H4MCP3oJqVPfzqRINkWCAHAnx5AmTy+Rwqq7TOScrp3l57eXHotElpJysr7EHrrYPBFVR07Y1Tsan4LdHsvQAzNLIlkGjq/gE
# DATA 2Z01Zy8U8RsAJh1AlTUtoVYSRm+KXqp//LS4Yc+/+vH0HPQyOAnqAqv4Beh1mo+UVLn5cHNrozT5ZmxqCpxsb9JT3BmMH7lwzljt
# DATA IXZQzGlSRNI8majLPB7ZhDLX8EShjQVs6RojgmgJ2lFnBR2MRGfLakrg17JNX3MR0CCJRkK+eILim8EqOkhUEF53WcK7lxwNe88K
# DATA zZrvKYL3VATCU71qgXO4c8x9bkJ8YnY4Sfp4pfj3tjGioLKuLDzERFAwGJDO3oLFSmFrpO9ifOZFGj8+0YWSjapZulqLPEfw59rb
# DATA J9QHTWwkLC+LKOyMBNB2xtUKHbqrvKuktLGTH80pvDzh8jo0ol/H29t42kMfKn2Ta558AbenCSjH29gUeUthVKoSidppE/diIwZP
# DATA 7KHuHfUt2h7U7aHtQWs0ZhLdzFvj9mQ6SDPhlDCBvLaMhSZGWJnhmXMCxwX5wnMOQ/OdZ8pRxThPqS2hc3EitiOlZe8CwkQNUUa6
# DATA i/JEo1yNIvu7q/Vz+81FGqRy1rkZpqJqRw6U95K3uOa31O1YHaCnJoU7dpSzD8ouct/bV7ig1pMbVUMEnqPoguy19uwYjGZOWKot
# DATA Ar/uvv327berdrD2pKDrlXCcVD0Hvy7UVjRPjweKE6TqmRsFrR6UJlqmyQh8+vRz2vfBaw7+8Iqg21/kayDEtUz9052rMVxDlCp1
# DATA xczVrwXlMeryD5PV8eqtW1Xz82QE7t7Jk48+TcQ66npleAk1pFN4ClV3Pusx2IouRN3w+Rc8be52N3d3Nj6u6a90X3E08mHJgP3v
# DATA wjG+xjg5CMwOBG2EcPWkNKb+JJCviTNo6JexR6zd8jKdltVR0+FnruXbjaZR3xTq7pvXxCFGeTatfdBSpCH7YH+18d3O+Vr97Qs+
# DATA 0HUeUlZJ5WFSuFuYX2A+OuGLPtmLixixZtJDR9GLTiVORDXWL0P3vEQTwDPVESSYceB284nOCBZTqKSlX0O2iCW+Qpu9XYo4sJCt
# DATA VqT2tmLEsm1x6CTuBeYYywDpOx0MO1d5Ur+BEZSOIu6l4O0M3pxvaM1lMgFWrpocunBPrxO/uyIfM+pauAucjJ/nDgO7KjdhSNyW
# DATA JREVShgtCLD/AYbQwqMstI6CgwC9g1+3tLM5MtlJjLfiVxPDUq2zA9WyDItF9SRPE30Wso//frilGWicg5j1VBewrl7TKj7w3xpD
# DATA 9d8hU3sfeNolWG18khaxWmFFV4wPwXecqNKnvjr9PjXz1NNi81NHhf0Yl4ItETVgmL3G0Xrjo2brZuetTCuxa5aTKt5at7+yDzKf
# DATA tfqrgr1cOEfh5FSyXn8naeqAje2vdTxcI6BPJFjYj661mbbABZ8oyElvQphNVM2tjo7urYMXE37hnf7lR3OQD8fgPj8bq46MZ8fo
# DATA fo9aGunyr2huzGrBtNZCHKp7vwkEiJBfh3HcqO1HGFtHzIxOwCiZHZg7Uxvln87GyAtHZ6lhReq/mUBdRDORPLgLmS8Og3kRj8JN
# DATA W7yAu3uclsMzdfDRN8Z4zbidcZidFRcOaXyBdLJIugqrL5mqhdKHG8uNJj15nTfnAk3vwSlprVy6R94cg4VNzdzFZYkSGxWMPQ3u
# DATA 53V2YoQDq273LMlkmbi7ZyuXXEi7GZdK4KS3uyduRWaZJbBh3hvNJ90JZpwlREntMOmqN9Q7k8dd5siiIErSVvUOivFwrqaXgAma
# DATA TTY+kYJpVlQw7SPNkLhH+FULpnl2fCGQPkzKcYT2uDEFX+gip7xdLDEUGWmJOhUBRIgl17a1NYce8+Z5htycW+PZR+DxEXHpDmA7
# DATA GJAI+f3Dre/VoB3D6xcQ6GAKWMhSs2D6eSHhOVDGMgGSdmbwdICSbmoXU/bQ9IqFDTB9BifW6boRN3SsUi1sDaMbZJco3MGpxMzN
# DATA 9/c+y7J4s34Vjgz1YHPHndN4JRSH7VVUC6QxpyaYLv0AqRSMbE0+ZeHKdb/IskuvK3JeuTixFebjClPrnVUEV6WzSmHuXoecAxsc
# DATA 8AgfiKdrwQY4Gcv21sPP/XQs9vfWh5A8xaFPFefGBzatyuIyPYgplvnwwjd4apGzwH9G41pWLX+Xrrg4Ckl05y+7OyLYZcvtCI/Y
# DATA CXRkI3nXKBTcwdHl0HIomi3d/H25Ew08rtcDXii8WvTRp1XdlmdHjXct4CVvrsPjwbA/5U3D+6+Ss1iWLDlIKI5xFzhCVDdjcfz0
# DATA 3inw+EypffS5VfzbQe4B3oFJ0IFvBG8lCDE3kgEQnXGmKgvjcGZ1T02kuhicOctaRNbVDEZzVOxZ0826GEwifiFnkb7iq/bRGGRk
# DATA fTEvmHlH2pzmJqwTfzuLrUv44oESZHxkWdRSMIhTiRWAsEYuYwAw3N+aAJw8Dm630AJai204cCiMbzg+Uw4xRffDm4S3k+vwlbW7
# DATA t9+9Y+EB4LNA3PdpGXRu0htMC8xrXcTgdQWmPIP01DUmywiD6MJtyXA9VMUSO1FgcJBJmdLVY3yqr30lkCWA+HEAsAKIJYNpmbsZ
# DATA icnva3wAOR+6OPQueM208U/niEu4HsrCjpA9y+wKMQrfYUo94k2BzgYk+tfg72kXUm/Z/YrGefO8qlkS9IdqGGonsqdWkTQa+DVl
# DATA vmTohlNKBwCmPGf74aEWnWhayTjYlRbHInMm2dvkK0K8dEwQIgU7triD/UMlEvwMNmvquH9pFQXWopNwdjKDajTrHR53GYdSjAjV
# DATA s7DmV5nfHaqOa6+c4XDvcLvo2ZfFTTDpPqGZdfYtqtlq/e6ti9TvdvW242Hrb7xFfwMLTsqVQ4yTpWpvkldBqv7gVmlPoEgE0VlQ
# DATA GCPtVNeaxXEaSnNGZ+eQOKrBoWosqj0ZDUy8ShBkrJeKO6ADhPotqQMjsPzSGOgyXYkoBUncQWdORUm/hc9q4HuvWFUhI7V0J0gn
# DATA tXwHdYdqwOexejwmtxH2B37ut24hntN+6sUKHPSK46cjdhRKGvn86QjRghxaChuRqgEVHWKqgnwCkKX5YZKazWrKwLioBGgGskgm
# DATA SxpLdGIhSBhuNW1T3/7bLY3152wIRCpBiwREALDykD+3VatXRMuoEPxXFwJFRjF4wY69k/nocDansOHD4960aKf3/vDH771fy1Kv
# DATA NjCxzPJiAn6Q2KqqHurwSkErOYJPo4u6c1MF/6waFmPYJBwK20n8U8/d6LyVcjqZ6OWw5H/4gbNs32F8xX+HWgzCmIHf/6Pze9n6
# DATA ocPjKchcPcgTBQN6D9JcoFJDPzMVZ/icwRT5WeHfNEu3ibdV+KBbEne5naaPkZJdJOxwzVAsdYEYFkCy0BdXPYBjc0jekB4Omc2H
# DATA q99z9lv1Z+Pt5tpac9V7cqupAwEvJJQWzwgI6aSVoAf7qx2oXndZvFjrMLy1ohdplAidTkEsniJ+ox+VgO50mylynZomwvOj064O
# DATA SEA8EZMW20wPPbVAPtyZFgyB28uQ5OjGGYFMD++9RJZUN79bl6QSNJE6jjPRR2hfVtvy2zDd5c81dK2eVjh/hyZdsD+ly/QLZERK
# DATA YIRRpw34zYHmenbh3waoBIDN0TwqMjQrLYreuFhWAzpqsG21oGYeuLc8wlE/f5G0gzmm7XA8QDdGKPKeXJSWiyOI04nFcOvRyEj3
# DATA BZ++BUZbZ03FpjRFcHPip/tOjT5GH5VvcxfjVgQzcH3Nc2rM4hWumSUvlxpgtYlDV3uLezzZAy8kqc+BsdPNxNmuYbnERwEuBnkU
# DATA 6trNYDMGAHDA01iK2UY/5KnbLeqHeo4hdCZjtT6IsEp6v+PCBFoPPOD6LiNF495kQN5xrW/uljBTDOMLdd+xlcduAYbsOKWjZp2g
# DATA VHiB8OFZ1YJ9PKfQCCN1mcYBlhQ5s0CjNxWH0X9xAFhA8ifE4GfRhgBZl29E5hbhxxBqiB9eFHN1wmPoz0v0en/lrvRGAHekruID
# DATA AtRDrYbuUMpGpsfog6Fzk8jc0tqRhK5mTvEA0lnekMh/BpFGNT9hL5P3rZOJo9qZZBR/4fmT6K+FDwusnq1wkclZZBmBeU6cMTg6
# DATA TLk8DjJajZqiHE26kIZSN71E3X6kIKh0AwX9gi2sV8qi4ZGHQ3QQZWOIJSnCZkmIZpJEW4mXAvDSFFuVRwjavWc7NCZYoHQlWmct
# DATA VmlaefyRe5RIsO52N31kxAo+y+IQYTfpxF+S7vze5q10C8glNsnbkE+QhqI4VIKJ1kithL2MT51LmTDi/B4YtZlsgGfJaOxtL08P
# DATA S2brQnMd4YmtYyJPxs8B78GoyAlkRjwAR09fOyBjm+vgPaQ1BBMCbWu7mmDBbLAH0FdgvFnmaKhchGnbV6PKGsxKfAxMstoxGrih
# DATA 9zVeLOSGoSIMm6gdqJuI3zudjVPdsOsOyTGjQ4oB6Jo4M+2IK6wuWk/yEWauytiggD9IOev2OKA5tC5aJPNmvLbInTPLKgU+XGKT
# DATA 1YW96NnFR2xrM2It2MB3N3X+xv5A4FCmocIxXCYOLfY2kxvlLraTkTAHjB8Wdy5x+B5nKsFE23uHEzoVCNseeNQa6q+71U7ceOrl
# DATA XDRioF/e4vkjtMtng7WzbCkwMG/pKBI8tnaaymL5yjXTjgng5+UvjQuGEFkb/u4yi+MQrHBpfGc4X9PsoujRBu3a/tfSEj/CEo+d
# DATA dKFC5ii9hFfPwtrCLcVue7yz4t4/4Z7VA24Hk7DMhvTXtRa4zLFPVMxjrsyx74pb2HMxjOxhmu2bi7eyMUHReDWmXOGzxWFvVMoS
# DATA Nc+sC1a4BD9d0eFrfto4wXWCmwI3FDTpGCiNtRzuPWyUnI4nA2RzANfRBP0jYljV8KeGt2v2Zcoj8O9QjCeoleuSrspxB91pPuyd
# DATA NRzv2gZ41zYB0jUlH6qmi2oonWcT7oTx9V7kGgU+pNoTttwzi6EcfFgH/rM2mNgcnBDfmjZTlAbUDzSgTkgSGEwCV66Y+rPMh8vW
# DATA hlcQ3Q/wNWOt1x10/ZjAn6iJohIiQWiTInCzRdOCq6BGyzboI16W88HkogmBqCthmmWHpGPxenJn9bt35ZCN4HaUGgiWpyMDu/J4
# DATA XDD0SgHKFtVQ0jiqhl5x+yUJbQg74U+Yomp3PfgJ7dwIJH5aETpc+6CF0cM/ZhyGLIB3sCFXatUvkpABqOpt6PGdO7c55jhhw0Ny
# DATA fXrYOOypKtRwvdoaqvh1h3KDYVvR5ue96aCHq1FbGPestgl3leflInH7U8WzjtLDGVMdTMrDfhKUrrNyJGqlwu5jTtOu3UtwivR1
# DATA mre7funfxB3yAdFsKcM0AG3KztfqaGDVqbP9Ju2ERTbHHVKYTlD6rjxOTg/bbW85nCRHsln3EPqT4BilBlFPOzxfkjtjR5yKwsjn
# DATA ogk4B4op7lMleIRCybWipxEGC85jJ70p8FHw6Cf6gdwe+YLZYy3YWb6WqjhWk3xIKA4HuYHYTS9xvThS4gI0SbyxyuBK/VHbUAfz
# DATA jgYB+QIG5/vaUDnihQhdJdy4cFa5J/A+E7ku4bOS66QrogAGVuILJ2UG7eN8OHEM/o7LkLX/6N5z+TJlR43eu5bGKDLd09E3AE0H
# DATA xAAKB7vsejW4m+oMWjdocNEKLgH/5tSWxQ4OL1XJNC95D6bOLrHG0TaFN5gjjZYKeSsr/95D9JNC6nB8aHAcGFnv6HA0G5IDhHrZ
# DATA ZZdd3T48S0PXNlPUZH8JnXdNGfbgvb+zsb6nHXZ3Hny6s8iZF6wod7UVxQ0a8Zxvbfu/b89b1w36si64MGWA2axnTvpr4jo1j3AF
# DATA pX8yPYf56m58ZoufgaNdHKICUC/ATulMW1zH16XwFR2qUrieVvpp1JJ9hTjXcrAfjsbSB0eEoRctbGkAAXGGyHhXlLqWimI9roxw
# DATA vgEfSrlLXTVM+BBNmaL4FKxWi5nf2pSFzt7p2qtX8VbTvtJVbmpXNuutVJg/pJ5NKF+NdXEleOVfXy/jSngJjTxbVbfG0jEz1MKH
# DATA YsY9G9ryxUAR29Ab1YFI6tarL+9w6/fXOAsnrew8+b5u9xLW5OwHQxuHVgczBNip1LdOFvV1wI/rNgHH8vZjf7P2fScLCbHve35U
# DATA 60as+3yMPy3aPNUbqGKPVE1k5V54zUksn8jyyYz0ooz1+7uyZL7d8NPChjeFlHppLLarkWfuCaqXyqJgR7WUUHYPZ0OkzINCg9M1
# DATA lECHysXF+LtCOBOAiGl6lYMq9V7gPN4E3eYX+VlRkxwyxjFKg3Ajw+yp5kcNda+CRDZu4zagDHzYFunq6l6HovlnbH6K6Qmq0VYi
# DATA aWUYZL4kp4fMltRE9Gh9o6/hr+bG1vbG1l49Mb/2Nh493vvcPNj4bHN3rypRSzmppAPgGWZpARW5p4hy41tD0HUGil4nKnIpKIMy
# DATA Ag6gjsKWLLxuUENIR08MwJ58fhAAWQk02wrwjt8DxJVqEiT+AFUD7yEOAFGlLYKKB+AaKFZ7r6R0vQBziGRkWlU/cSXWSsk2bT5N
# DATA L9Wm8dh+PhjPi24kgCR63ZI4E6jejZcyk4OqRY6scbYHQlfIxstMVsL4xV86lmXn1YpAVrKgbgEbdF+3EzROx3rjWandKdMOXrEP
# DATA racXZNAR4Ql4Epb7KNF+WfSNM2pQxQXSrOeIRme67SIVO0N4TaRTIONogwl0AfUkGrgFdLgT2EmwGhcFohxjcYnTIJBSxhjId04R
# DATA 61irj0gmoxst2FjYP+25StlWrBE0wB/ycRyc/elrRfza4rBLThU+XkJk7nFjdLvoJNF1T2wgQ56zubdlzJDWb6SVSKAx92i23F6p
# DATA 13b3tsS2vYgDnqGA5RxDd2rYFO2cv05EH+wfxrY8MYQuF54zz2chizbtFeoEZzYsUrIyzhFA+tqfn0zYspn560lqV6NgvYo8FJYk
# DATA d5jXEQsJJ1sGLURALgIxytvhQoQK9C+uasJYOhCBt4nRlzEoNj5glckFl5Y4q63pAqJEdtG/lchJ0xuGUZDlhi0F2PZNEGr4+0g3
# DATA ywdYeSFYtOARur7sjiv5VOLIOTnMMF3ZlRKZ4XsvKRbFOTiZvFA0pUHjvuPxK4kXYVy0TiplatVvEO1D3Ra4nDfYEZ2+A66Z1kW4
# DATA g/mBikKMORvMRCMG465T0e0GN1pZBAllY0LOe2GCs9WFHzc0WY0nCrNVofBdVZu6rfsdgZRm8cKDEZo5gg+qGghUdmXT5sR66iRn
# DATA VDaW6QxzkungmrZZ0FBRg9IR5ZtGEaksWtJBfgMBvlWelivdYZHNSycR6ZfciTJ9K92EZOw0fikEPldkCkCXONrHin3hkPy+eMdA
# DATA ApE44cZeT0y6borgXaIxDDRzDiSfUzeGJ1xDLER+oW4fnOgB+q5SVbpIibZYkfZGlGkRVZbe3k3nwlByTwjjNbLX9Ap0544h7DB6
# DATA 76g0lgElLWwJ2diqqdDaAeJbRrfDP2Nqueod61FeC4NUeS2Ng1L7pj9IMHE0eAEBSqrHDVpUgVz0fDzoF2ieuokm66ni/IUit9Nx
# DATA YVMqTItmqTLhW7jg62YvrX64ct9gPoTB07GZLmv0dIycHgwRVFQGbC/NgYwiFzcERnYSCQ9xn9p9wgEB+dQggtRiG5gZoNZPHeni
# DATA 1nYEwen2tmgOHSrVLBMKzoMB3w3OkatMM59ZTGgXnnnBAYoTyUtphXwSajKtC3pWiY5hlBs+wxMaDgyWcigVK1YrCV1rGdqr3WOv
# DATA nI9OVlZt8BWzBAUlHHo5/LSnJHC9tuvxoLQKEMhoeetZ+3p32uiWQ6nZ22giZUKw890djsq6yDYPZnRZFvDmNntlKns64v5qvZHB
# DATA LoafLJvr0nihaEfKNaPZEhaKEvJDN7U3TXc87QUJ+V6AQ8U2Rfm07OLn7R2ZpSpgKqaKJTIgc9Ljf335X9GbDbblN5T7d2H+37XV
# DATA W3dX3/by/67eeufOv+X//Tb+5yfl1b+L2eXy8x6CwqGIZuuFpOnqe/NzdjK8ZN7eevJ4Ps0fA95OSRrf/FBJE0U0de+ZeQxJ0xUp
# DATA uL++t/5w++Pu4/W9T7SkYVX21nSdmrPRVZJHbzh+Rr6W4FKn69DJZm9xplmZcPbR+tbmRxu7ezYjLTj04iswNT9cp6d36RHGPuoc
# DATA tXfvhPlsISWLqB3N05tbH5tv1Hv3hf7w7p1I50ypBxuPcRreXdndUz3qbq0/QofXpkmBRAR/5Y+2n+xsrT+MFGiI/IFcGKX+SFXk
# DATA vrmzcX9j8/GeKWBrOugdfjGfcCXbDx90d/eefAhmwvS9a/0xbjLcQO+/B/9Nhr3Rs/b1fHT9/fcA8B8xg4p81r6OkJzqKQbDvc+x
# DATA Hu/dpJ/vTfQTuB1YT+D3bk7ef+8mVg+RHJsPNrb2Nj/a3NihMKHD8clkABwNodQ0jhrCqN155+LpD9TW+GTjs0jZI8Tgv3uHyuxt
# DATA f29jq7TU7VtUauOzvY2t3c3trV20FDWhVxjZc1gU+O8P6Z/i+TP8d/Zixo9RLkybL7j8aX6gjurgSDH79ELt/sNhT12Rd9Vk043S
# DATA Xi6NrrjQoWTdELbRh2xcCNdYDdXI2jvTm/TBk8cPN+/DRvyj3e2t7vc2PnfsInFgRheUkfsOM0EIsK2odVAoVAiv8eBsFrjLMDBm
# DATA FO7VC3NbAv+xKwAgWWisSaQ5ludh5A9y8XQnP5xjWAitU8TjJZjHza3vrz/cfICzqK52SFnxGz09SOI89FIPM8NmC86cXCsAdcEY
# DATA p+rX2ruoz0ifPsXwMHxR0bEnW7vrH21013d3N/aQBKeZg6UuCb1Mjwe3ijikOtxZCeP2mkZX1QAfBmQdUD7e9oHJILw9BpS43viB
# DATA xko0f3abeNC/+zbiJfamsyiMGryASTin0JxmM72giMDpTADbNdPox143ah+0FKv98WQ6+nFv/uLHo/nwx4pe7K+pbv14OJnhH5kq
# DATA 9LTZvJF9wL3CbJ+b4ZXgiHvhQs9nJlyxmB8dDV6o7XuaQ4IavtBbIpRdYUUjGLXd/hgl7UvvO2dZee+9n9x6+/YSR+DB9qP1za1Y
# DATA IjBDzLDG5hTyYk9wfdRq0WEf9Ec99VOf/V5xOBio3zxRZZCRlzmhunvyjEpMRs59TcPVQDUV+J5qS0jWdHftQr/BXaJYnTRKlIfY
# DATA wWRDWUu6dYqVZppl2WUnPkqjQZcZ4GA7TmlvIMGC3uRw7zM1NdVOOx5Pl9jXBEpht/X/3xMuwHQ8U8LSTJFNeAG21BmJv/BscKCm
# DATA skBFBOijX9xZXV3AsnGCdj9/9HBz63uuJ208H0J17oIFjclFWd+6r8Tr7R230dq4IIdTuOYjRieZJsqbjLoRVmZ6qMrgsMxsfbqz
# DATA iZ5dJUOw89YW8yb8bAv0xnn92cTObG3vddWHG/dVPz6/dEfQA+HqqSSW7qGq78nD9R287pRmg+iSYYYoCoZeYNuxpC2S9ljNbHC4
# DATA zdHmaNUb8oh3siDTtT3LcW1n96T3RW5zcNiUIQjR9/bbTrftn+XHCimabTUga9gojlU0ZQccm0O3hzRu6ETplKKZqEuTYtMN0G/P
# DATA u3Ba6i+EEysMa+6wQ8cgdcztauOJ56zR1FX1pnvUb1OLgYLaDiTifF6W+YMbiaT/MMcntKZV9KNSZw1WN8oFLYPr3Emp9OiqjK6z
# DATA u0KeAN4Afi6V8oMj3I8oE3rbmx3NaMbgpminhdhL8PrDza11RYLgZcz82BU5WLC5TGRDUbJb3juJIH6boEwqsWROFA26LYiXfeRG
# DATA XNrni7Kd+HQN9TsPNx9t7oX5Tbi3ZRlOekezfLpwdLE8KOhGb/s8GI3r3hDk7xMIrumOCBS8hq2ar8wv+sj8NN9UCFc4/vufrG99
# DATA vPEgTK1SEjXskJiWt4lNunbHAq+FgWtGGGi5IamuQVjYJOMbuvq4r1TTDyLOevOG95HYLQ2yfaIYu7/W8oBvdbYU2wZcALFyQ3di
# DATA kciVVCFKBbGlmOhaGfGsFS1XlKTKknpcRpiiJbadu3QAckBzmMmQk8QbZH8V+aZEu9ni2KkS+nw5Y+XC7RHaGOURdudbvImwUzpn
# DATA Ad+McnFeE9CyaZ18Labem/TOoAxwK4J4Eyp/J/I40OVXJ+xa5l5PlI3rfLS5u7u59XF4u3e6y0Brbd1vX9VoEV+eTinjgou+M82P
# DATA BgDZnepmQesHvwMWhw1JmA361uhZuICbhIHSruILhNjhp8D/FnA5rQlw5uSB+ldmRVDFp70hJoeGNhCFnbtlcjcwfhNguBBie6+Y
# DATA ketpjb/nc5nmz3vDNKtAArbVNAHGso5V3R/ja8IGxmA3r1jTTeqkuO0bGDrwNx4Lj6IL3ffb9jLkTqY1+JBQh+mzN9CXaQ+8ZaBi
# DATA o/uSiu64unr3bDTrvYhqqRUfVtN4eYV1pI8RzRgqxnqnGSNcOEd42bMpBS8WushoABWXqCZJs485mvBU5DMWrq6BlaY4PM5Peto7
# DATA vSDlL+4mKLSv33f88En3rXewlpopLUKNTws2V+xzHzolI4GiAg/bUe7DO9TtO7bKK3YpYjBS9ePdWjXjwgCFffQmWz3huR70MV4O
# DATA DHoURWACGBDfEUKfcf4DrhW2sQ+VdVyFszX+SSWrLovFzC+rIY21p9W1XptgxPLyNfHTJqmhDdC4fg6b/aT3YnAyPylLsSLzqXip
# DATA VHjCuSZjttMVgh6zZqZzbRXckGrerN6+u5p1suwKxEZGjDN6JM4eLVMVbjtDCphNAK9v631KAe56o1oL+mV6iB84Ee3DPmIEwnYL
# DATA 87Q48VGEkBSNkCL7mgsUqUeoHjYPlfwFTUEs5Eg3yuMTw+fG7EZJn75YXUUFt+4H7xL+6RPvbAEG0OUnSKNBnp+Tfv/iwumOFuxx
# DATA lMLmhQbsbFmZnqruKsJzf+OT7YcPNna6AOe68dme1xOaOYhYqXnz6iqFU0zqQb3Q5i3aijCpd1bvxF9Fqcd52jsYz2fGJo+/booG
# DATA LpoDTN2Uo0sEb9OlNJ07G//DE3W5fKAk1Y83dq346CD+FLw7PSAI8KMDwG40h6K8bEJonTRD9om+j4w8sytuW63kJGuCrRNu0s10
# DATA qdGAuK3W7eHDTTAihoZ8Q0E7RBBKDUWerK8zoJ4rEtYyVE0TNfIgrOAP2YXkQt5tggQ9dZ47Vh2GHozEjNB+GfhCwIS19BGw0ro4
# DATA InV0W9EomlRNPfmT+XjGjsGZIQ3BobHR9rlAc6ygSwy2LEmsplKZSRgFe8VYUxeTDdcDnw2Ceq6IP89Pqiqs/v4KctzOxhbQBSnG
# DATA xfYOLR/6cZl5V3Ohlmim9df0GOQ/tk/zMkuZytsmBhiDa9KEw5VpIuar721tf7pFlFVLVm7nxX4r9nX1HbP1jOn0bHQoFWFC19WO
# DATA 6LqW01F8a+rvQHOBiiQYUkzhENVvVyltZLAwieyB0uYS2uxPd+RgnQiajc/uP/zG1dys+oHImxJlNyt/adh4IfFfHQ3nxbELVFW1
# DATA XVwLhKdb9lVRZu0CHTQvB9GCvuP2wbu9JiIY2O8jHxWKG3XR1aLNCS6AonUB1IjzLRa52lE9teRFu5bWgcC30kxnu8qCGyz3Q31w
# DATA MjjkqZWdKdkFcPrG0970LCHrp3QOFe6POO0NAP4FD9Mm/OeOYiTH+Qs2tNC6mNrq/oxEVMEVWrzlj/IClSOvnWZXon9h0u14YH7s
# DATA ayYTgmIU08OuQwfUoSxm3RLSYClbU74KaAATX2qzxNjKsAOmnNkJ/CJqSHAm/M2ZNg1MY6VJU3SMZy+uAlUnDe6RJpczh6rSKCg6
# DATA LcgnD4/L88kbO8g0P1R3SIHwPxvPUD9HsaUAB8sJBLkhdSsUyQH5fcu9UU0h7n2CJJcLNCfjSS3zNrwu68ZKOSzJsdcsQcacFaT6
# DATA Sw9MKf+j775RDgiJ6wc5M50CjfVTwdsw37r45WcS4pGFQ+d6W1GfQHiJAnNpKalwo42B+UUjLuigyMIlfj8JPcxbpR5nceFub2cj
# DATA NI36ZwqQ/HHYyU0aCS5QfAhkr6JSaLFSXw7HpzoiuIihcMh0BLPB81yzAf27OxvXGM0UYsjU3qtlZRNY7X6Ei/k6XlllFqA4zIod
# DATA GK6oSZmS2ojiuhl1Vv69Psr6e5a4cBeAuTr+ZTnIyxL2qxLjooA79gIgGkS/WpUuj1fchJY6vtV2ulJauj94lhdAqTkqplkc9269
# DATA fbdWXv834VgRBdh5DWeL2P8u4YBRsrZv0Cnjmrs86AOhHwxGYzyCjk+E/EL9zFoLPWaXcXEoP4c2La/b88rPiOGajxf38YARAqRz
# DATA yYm67wJQ4926rSlb7CDM64M1tpbK9/06E2SPTnM+AR+2Gja8+CM7sw3SGS/xHSm8zAStfcOLv5wrT0lHv3VPnjc5+oD9IH6g5Tzh
# DATA cHgPqKsV/VWT8c9RNUGp2HQJpweWkD2SbS5xWt3G4lGWyf4ZfQ2C3LgKG+PFLgFNHd/2GF6JJ647pkvpuxfGIGauogmxV1WvuG+k
# DATA N+Duxt6ZfteuaBX9YjAirSxrtVAxi2ota7OD1+puE9rurmZHtY+x8Q4nZ3fgIxAUwW8uMsR92/FlrIX+J0HQj9E2YkGeiA7Omvso
# DATA YhiiAqzctXMfDMHYypwPIjaz0jZwNbzxfrLxWThQLLdUYAhFDOxZ1afVYrN8NBglTodDI1vMwBax12N1lZ3HEpcyasqeL+G0CAwn
# DATA BzfeyXB8BpBqMQ2kfavuMiZ61pGAMb/RFINhIxu48XxNpx9zFUlSF0pVBD5OG0h+vMiSMFrFcw3OIb0j1odblv6+rHURhpoGAS+P
# DATA 8ylCRbIvSQnEd5ztfPhk9/PQZ8S51UvZVgIhVQnVER1dbIakNmI0i+RN5Vj0k+L54XQWvKXHGCatZBbX9ZtePVQ748OHkIxmbRkN
# DATA XYCs5VwtlknhouZF/N76MFisahz2yyzS1fPEdFVfEDi9NsyPIApy8Ox45jLa4qxoAiVWtObESTSlGOz8RZrFM9wTrtbggLXABHPQ
# DATA vP/g4UPOsjEv8i7CHQh8n6P5iHFIzJbiKgjdUm2Q3uyW2lYWAlJ10nxVlkjTdkgXbfamz7BHoI3jvh12EbDS/ALnj+5EPFjweq7e
# DATA d9xWACkGIu/bTiWhfhTmHu+H8EdX63r1W1oTeI1/dSNKVN1izakABWNW6cMLyr9Zd6pxS+EbXewWpqhbLU2gzgDpfTE+tWq0qNbQ
# DATA hwUgtNfkC9j9fNckC0CaZn5tP97a3tt98vjxRcUa0sHgw1M7RHdX0PwpPmqeWBMKJn8gB0lQsBQzdThgphzttX5vd6JmLqa8pxYW
# DATA b2Ka4bhvxgaoV9b3Nre3SNeyK/JiL33IImdk4eEqPT0LT1B0NOt7248273e1MVnx2+6TrfXvr28+BHdy6RP0rRy3ZY9ccOxo2Ukx
# DATA g38GR09uGCgmfndLDEfmKHpVymPGTsF8zsJK3dJyr/Enaz6aqw1prTqO4aouPEYGaqqUQaMtC4XK2DFbCVns1fYTmbd45qRRwDuN
# DATA bE+6pt2im/46dbW53PvEkAzCUkH4PiFeuoZP48JChEKALkQRFMnUYCvTvbyZpNRakcLfRiiF65xDb3R7bVEJ+lLScxD7/coLNizo
# DATA 0tZ7hN8vGcL94fr97z15jDitVSHplDspENbjKoAxYEaCpU6RO/A8Q+cr8W1giY6qBqa9U33NLrkjOLcDi9PjuY1U3fzDjAsiU7VN
# DATA sWLSMFjnp8NcSVrOBupND4/BLtAq0z9wAdVXifRToZF4AzoF20GjQqgzYt23rUtgFKNApcCXettRrCHccWU4JdUQGe61lg+x43S1
# DATA Ly/qoTpCTwhOWSfIdFyLage49GL1ABfMsuU1BHRiUynJ2J1lT4FzSaYwBn8bysIlhyNaOoskKDEb1qMFEDUgTzeSu95pSD5RbLFK
# DATA Hp6YRVIXky9XqRo2IfiDp8KzsQ0xzQWFV07BrSZ3DrvgIvVkNv4iVyLkeNivJ6P8lBFP68yiJHKHXocYaVux+RVKuk6B3aJpR8wT
# DATA LMICKPfz5zCn4hv35VK3Uppj1Id9vru38UjIgHp7OE2ozVIT6GXgAoRTJNwavGh6rgaj/VdX3ciespUUapz4ljYBK9GSLg02WmtD
# DATA RFvJmqajrUp6Vg+EL0nMWhFKpilxC7dM+Dnt/VbyOkfpIvN9hzR/0vuMnGUcHpqenp5SCBtsQkW24jsVCqgXl4tjZobozS/uC/U3
# DATA HyGWlzhpD4gNcrdDloxhn6dNyVP5qfobDpwzhVBm9w3MoFerXhQ+2ykdbniAf1zIGCyzm5A3azdeD/nwRnJr0QyaL6S1XfvrOSsn
# DATA YQjJuTMK7EQy0dFgNCiOy+iZowflG4TwmM0PYPP70hfuHJnL6VlQxHEOxBIxyiAygS1DUYKmo9pHl6Ii36bdz6PJnFwN9Ep3BNUk
# DATA qoZISDGnnqRydT01vv5xuQ60IcfgqXiDM1TRuFHtcRV1mvUsEvlMNyKX0cjoRV7kut1/QXrMoohm01m0laiaH6oTMkJfudI9K1WS
# DATA XDw0/+kXV7YAcgX1kuP4+mI3kTOXjjHVYoJVF/TJSOKWnLw5mXwJsx121hNSEYcztGJR0Swuu4vBdjRcvtwFMck9vETHpOklBfo4
# DATA sp8v4cMqdOqJ+UGLEBH5o7MFi7eEQI/FSi8RtMhL3yK4uGk1GnflAd5ZKinRU1M9bl3nZW4cezvrW7vr9/dstJKGQ48ZxO2lBqXS
# DATA 0tuTe3Xgikj1uQzfcDfmymWE0cingu1YEdFyloVcL38xUaIsRkiKfRBkT3cWncHf6eIJ50ZX8prr0l1GPbLoInI4n6IOq/1aMhTb
# DATA iZ5r7gRtOnyvzr/t8mfaMAlJqqC88SfBTA7x6Qyuobr75j5pz7vNyDPEzWLnHd/gzLR1Bxaq/WleXVGXknwKorNSJYhU6ZLk7nDE
# DATA gEuoCLiuvpl7I9kYBWspcRJ64OngGQaDuUfL/XTFNYqH46JasupNf8nbvj1jz3JHjtPLC7NOObh4IqJ2EHMj4pHK21C8j1fopxUb
# DATA 3VbqiX8AfFE6fkzgvuGNkj/wdnX52O22jFyvsau20YiMi/JtRBgVPfVR90rF0cBUT+2bOt2Ne4lOCgpUD89DBS2qR48MjhnnXW63
# DATA BRMvlqhCw3OZoUQGIEkgdnA5rsK2mfvb39/Y+RxCyj96uHl/L82q6JYZ7uLjFQ4rXMlwccjWWUKyzGk3fcL0S/zxQmpZOeBvkzdy
# DATA gWuG4bipmsu52FLosxHetDiLoI4Cs7JE5RFlbYQtzerPrFT4kcY6nF+/Jd0Dvq5JC6G/FHzpO+c7CCuNNPuM7V2r30nSZ/kon+KW
# DATA VB/qc+LpfYynYssIbMZ3cYEwcqFvyeqSPBv0hhRtrU+r44bDD8vj0IxLRjzq6zJxzkbncJlQZ93BNxTr5ahpdIzF5cO7yPxhGARD
# DATA BoDLVSxw62gwxSCTEaRn4hK+v4S282PR8gTH3qL4X1p0RQmwAdfGsOlq7+vAQcYL3aLmlg3dioWPvCYMdghg/D7ZBJ3Ikmvkbqtz
# DATA l2RLDjTQ5jkLDtKTmN8gMIr1W4YsVlQVCwlbrkeOobmsY87YUamnfwXKONPbegi0l73uCGLhwsvEAVT5GAIoWz59HvPldeH8tM7A
# DATA Z6qubXGlZDJYSZmFFYoQXWYG8GZegN3GdA50bCSjggGB4+dFYB8xjog15M2xA5/h8DPDuSTL4GStjM8hblA+Vkc7nSqiOT7B+BCM
# DATA OdfgAOKiJk2QlageED0OCkeuytAmSLYXcYXXnbBqMfOIvACoa+bGHQ0IMKgjS+ujAA5oY9eA1Nk1cxx2HIObPRtWlRNxMefLmC29
# DATA rOrahn8H2ms1KzHFtROCTtNt41y4NvjtSwamUJVUIQlT9HxiKXmVb5d7RgW2IcJbhB4LUc65iawIe7XfKskiZe7/OgDqec7qn2WM
# DATA VaZT+jv/siImOUq9lyAZhLARUAxz94qGc0lyYXrnBsy4NEEUEs87kkyIIvysc+HHesgNdeUNtNwmupTaMcIHYteMyCjiKtRysXn5
# DATA zpO2LrJ/ScqiKYK3oBw+dxooC33b77gubfXlvjKRfhXCQ93/3Lxxwv9KO1C5VWL3fHjGKE7OZFxlqitAowi5ezw4JDfiQV99ODga
# DATA 5FM05YifjCalu19bvEksdidIpvBEVNduh3w8s4rMIh9qvX5tSX7v0Rvi/5yKsUlDrPFICd7MsMy2YJn4lX7j3Nx1j6LQWpeG15Lg
# DATA kw7Glm5HYGzZ2P4vcpAgfFyfwP4f4bCVXgC+DOu7CbGSKEwJ4n52WVTKWW+q7jwYAA79vpkEeBnMyqiggdQv7YCEN8JPTE98z1cL
# DATA wXXnjjsAhvCwuHXnPPobEgWIAQsV4aVM48/y5vTZcHxQS2+kWXZRB+S/9rB3ctDvYbGWnwGurnO50BBiulofQ2WUs2IsdOepcJdy
# DATA IlxbZhvbWNeWlm3jgdEc89jSsIIeGSwD+nTUcYs3xkVZ6+ywJX0zHFLquP2YGSrx/VlGeRf1/XEMFUaPcy3iI7Js8LnUhl/W0bHr
# DATA WDDFoyALpJSvmC72UyFHRrkPksCUb0JRcSzieVcmnpVtPkf6iozJyl16pqTYpbEUMWV4eFmjgnWjWuza1krvZ1Fo9vDrcj+ESPGl
# DATA b1Yfb2xt7KwLg/I3erm66v3D2vlFj6hU5kVWcFERNyIb1RDTS3pQ6MowTOdS8RXpslcf8D0qvWlmzqWyqlzcQ6oK0sd4EnQfb2w9
# DATA cNF1rb2jREq+jGonNG1ENiyOb0mvCa5pqXHa/R0hhWywJkGo3CYfc1WkefE8R5zxmsLaZAh8Wz8Df1pqUQ/stazhTI/6XW9dor78
# DATA fHGmxhf76diIJdmEv0jua7laesz+9cHrsdPeQnnTxmsty8J401hLZN3rg/Hedw59NV+j719TbeCqDLxpdK4e3qSVOC5jnQ6Xs0OW
# DATA SgWEng5YG2oIlQj73M0/quTFKbpKPcO/m+vTZ3OY7Mf4piZgpdvpJjHw5GA+6is2nijy1xsmQGQ1uyiQMI7nswTnDTRfkIEB+lw0
# DATA TSJkqBkQzbs9bqyWNhoSmQ00l+3HRpFQ9gVJm5VlBBKLmoSemhmjZq38jmavMSW3z+X6wxIQsJdDmjASJmZq41S3BnN0hc942yzd
# DATA QU2eG2ITaT6MEGz8Hf4DXxa4YbJoenF43YSOB+efDnCoFEBnC/yMOx647eBLJ/umdQhQb2LsxS+jxVD9m5XklZY5HjbF09p5VWP5
# DATA k7nqTJGI3YlEMTqVdbP3zVaAXnj7NJgnR+R0J6DuzFa9dBL4TVSZGtr5F8+znbPl5sufHP6+Z6ewn8xH6m4GMwlbBqqeF4qqlsyJ
# DATA YzOJzok2nuAPa7yQW6BqVibTgToSApqZml4GmzkLWMfqIkNXBDkk6MB5iiWYqeDfcOkP+6PkYrjntgGJoJip6/w06NCaIvnmuJr0
# DATA NqCMsyldRIIAc1I7K3E7q1MFpA2AiyviE3W7qOrqdmE1ul32U4CuKfl2VkOeoybsD35//wPuhPtIaymbk7M33caq+t/dO3fwX/U/
# DATA 599ba2u379x+Rz+j52tr77zz9h8kq9/GBMwBpUI1/wf/Ov/nZ4w7v05qruuttfp1FFmut/bPrw/611vXUUCcKTqjjtz1+nXMraEe
# DATA v/zbVz959Rcvf/nqz15+9fJXr/7s1U9f/eTlz5OXv0xe/k799dtXf6qeqScvv4a/Xn758rfqYyE4QRX/p3r9zy//QRX+SclX9UT9
# DATA +xeqhd+8+mtV5OWv4ZVqVBVVVf4KWlP/9yv19Nevfqa68VP179+oD6lGVfy3r/5KvfzFy182VfOoCrveOr+uM7+oTrx3rT9GwAlM
# DATA 1fH+06ej9+CPZKgktfbTp9fzkfrP++8d573++++d5LMe5lUq8hm8RC0cvsc3cPjh8fNBfgoATOpPrYmDx6eD/uy43VfS6WHewB91
# DATA bXNoFEpozNtrtq7j2WzSAD7xHD69T7U0diHb2mB21ng8Hg4Oz7wGWJhrFNPD5Gla5MOjp+m9hKbcfzg7G+bes8HJM+cJOuW17iXj
# DATA gx+q5edXI8X8oPBBr8gbqi/iEcC/NEhcs0/D2RGbwOv/evJ8UMxRep7lB+PxFwkm2VHS8rNjuNscK4Z0PB72C2Sps2MlYfcUe02K
# DATA ExDA6VICebIT0Kur54q9nSR5rwBDyGwMzLWZ7M7m/TP8djztD0YA8MSYtUowBNH8/2PvbZccOa5r0VcphyyxWwNggMJ398zwDL8k
# DATA HpMUzaHEcIj8UQAKjdIAKLAK6B5oPBGUZFv3hBxXJ3wjruI64h7H+XH/U7J4zENJVIT9At2v4Ce5e+2dmZVV+Gh0T3fPDCclkg0U
# DATA qrLyY2fulTsz15qAepJzzaZ+733EzAGThtin4v2t99eLKJx7x/GYIOSd23LTHd4ZlIRjFCPqS8kou0N8vx2kZC/pbVyvpMdH+I2x
# DATA Ke6dUPK36eKtR5Mxv9VOiVspHYXhfF16aIJKP00v+BivKOrHpClA1r9yy09wByYIYXLvzm25kT5wT0A3gUghmwgHk/C4PVRw6tRZ
# DATA xpQk5+lhNLNz8y24Qdz0gH5A6yg7uHM7kN6Gt1rP9zBByRUnW0REMvlWoTSmwTFhnSgoj4OeVMu7wF90OToKlPHhDRvS+8FxmKAf
# DATA c1rWXSnZTxSm5r4HswAd2FPXi7fDBM29H8AeT+LkIbcN33qb8qMqFQUWiDnAo7p+7ihBqawqZlhVwhMyMtXufTgKqAlnwNbm6ByZ
# DATA OH0mzDetUPK1e3dmdFvo4VnqHktvFBzTh/gYUWLoFY64A0CAkn9GazBchaXGFY+epek3b7wjRE+9bY4utowXaDo8rANeuuvSW2f3
# DATA 7gyi4yzfMjSkRcvoLebzQofJN8VrBFb1a3ohzZ/B7KsqupAKFiLj6YB6dS69XRrtNuUVdi61vaba1QWpdP/eDxJvFlHGFjOqJBpa
# DATA hguqlDgeo7p9VPfrwbi/4IXP4TjmWUQYyE5yj0d7b5AEJxhxsIMQNUztZYzDG8ShNOUgnIMXkWYihIEX6FuUcawwM0UOUyb1Y4L6
# DATA EYLpUusXsT9T3tswuHt3hjQlgCXO8j2KrMuuCkSPZbaBdDPFK0qPbryn2z6XlUw+Dc/c55H9O8Fkdgjcfxz0l8iQ9+//5l0o/9Jq
# DATA Ote3MSihPylfTk4/e63z9s7bn+ftxSwv4eSv2MdfzsWf7+FfIAd/xf59J/d+Me9+I85dLNIuvnHoz08P4gH/fN9JI32chtqD3tdu
# DATA U8KC9Eb27tp/2kUGrgmyYsZDddSSyk5mxeEZ1USqCvpRws6XA4GFiuDqYUijXXDKYblxGCQsGjAhp02WNS6xA6ZCRJNw4PUW0XiO
# DATA EmB8TKXIlNMfpniE0ZbOny4B3pB59L7GA2kREAgciKfjZcV7e64xXB/q5PD4qDhyWxyxzpbHNRQIBvAwHKbkLKJRygwL0NfTlBmT
# DATA vAdh+ND7lGwF28L0IsUoHM845oVMesFwiFYCIAmG4XxpSvg38SLJfLQqGiGd1EsWUwM1e9hWFSYV700laYQqRTkWM6AV4ExthbDx
# DATA lDEM3QCxhhggiYaHFPcE4+U86jO6obKFyRx7BY6oCAH2cehNdEirPwr7Dzl0yktEHD7NZeY/P/t/UlVWRIt5f1Haj2eUDuNJq80q
# DATA 3utof4/X95lbgwq2RMlVWngCWT3GK8IJtdRQJ8qRW+rrQURj0TgsMQ6EXgqAstTtNMs59Yk5NzY9Q3eYGvH4CIIyrNm9N+KTqcA8
# DATA VKTsYeuTxWBvXCFrYqdySwoQTlmlXo4Rrh+KoY/iVJoWuxcThvgPw3CWdeqg3wf2H8foDP0+Xz9CQhG4GEHxxJVJ3gPppBXvvZjv
# DATA W3Cr0e1hwk2GujQ9ConOkOFRqAcJMp93MdpEcykCJW13F6qxBRk3m7nqrbpXho8ILKKIJ5SYqYohT15yDfk25dhsgEpBI4J9fwMZ
# DATA YDwcZKEWSiJ9gnUQIIsV7zUMPrKHAU2SwC+GNLYoc6X34KQY/yYmpdD+pac5uzmbnWY4O8LkGwP7l8H6VwD186CJ8P53H/fiRwRf
# DATA fgqhnB5baZmuPMFDjwnxxONxuRfSXDiKk4N0QkmPniDdx5MgIWs4qB5ipeQoQejn4DhI9srlWTALk/3DfjymR+QS4bL9Q4xfB7X2
# DATA 7NHtWqXV9OQXpLV/iP3sNOSflE+SYHbQIwt8WKayDZ4EjyWZaEodJJofQkWgvMAmVcJ6YTkeDqlABxXfDydPgoMR0nnM9wygOsKd
# DATA pEzG3384pb574M8ePREjKUXT2WJekn1gJTwBX/OYs6jepe+syN/HgyglN7ykn/nVw3H46JC8xdG0zFsHD/ohxK0Pf0K9Mxouy6p/
# DATA 6cs0PyXQAr960GjMHh3OBBwcUE3QmOnVKjX8PZQWOKjNHnkpTWkGnlV/KxWNwWM6z9c0lVdfVq2ZBINokaqf5UuJciDtUT6RPLWa
# DATA 1UOaSqWUzixmle7DQjUeYAKj6qRiupiunezKYyubNExNU9l5tWIOKqkfM0LFrvE0HNzF4vUnj1cKysW3ExATU0kcUMvAqwwex7Og
# DATA T7PBg0qzqUuj5oBkHEMCCGmZ8GAED6QezV9koyhcExMpXNQGU7x3MaFuscxffUxdGxZzUC80Kt9Fti8/a1umpnki+aDxeu/HPEVi
# DATA N0698pN96yKaMv5kf8WGeSZ9UKtWv50zuhYZ3Qbrwuv3d+/HmenCcitty3C1sdV1IQr5L1kXJf8quz51zUOVVf4sRlxeHUSo25XT
# DATA UUJfDqpPcskRVv/ksc5c9YmpEKsWap0qpU3GFv00PGDkRG7qCc+PTP8+SqLB4RENQ5U6lyzXTapVubvCRTLPbBoMOJk2Uin2fzvV
# DATA BqU6hL4Dtf/jrW2kS1er+E2dqlQg5Ss8Ii/+2E64Xa2aR6pepUGPPBnVSiO/NKqXZmoIL8/jGT0+qsnoJ6/D/AowWRIqQR8a/m4y
# DATA 2/MrDby61Ko0j09KzQq+7NOIXm2onKo62T8cExIik0DYFRmQX2lIYA2PUrlSrTfp0cNJ8EiVodbqjw5Vpnox9c8JFbTOmfZ3y1xN
# DATA htNSnbLmc8Uja7XOOVmjvPhNVGf+3fzmuryZXuKpWqcU68UE809yz3iCCtZFa7X7oyfR5KiUHh8Zq2HNtUOrvyoDCRbz+InMiUu8
# DATA X0E8uuoqEKar+VUy5BImTHt40it7LYzpJiPipOyUzrXVouPicDn5/vlJGE7ZkmuVZsGUa9WmGVZMta2z3CcVjl5IXbalLhtSl/5q
# DATA Xepa86tkEGv9EM0l8gXicYHRA/4jHc9XrpX/PuFwyLm1UOynm97uBeK5VFT/LiDwJ0XocWCQymGhWz6pIBr0GDQNfOMwehQODn9a
# DATA 5hgMlfsQnbJcQysfQtuDahoVvWGINsMCyskpiwt6jFTw5JMKQZpYD45lUSdsoe3yox79x+x9w9i7mEzTg9ow8ejfTeMbd1BO36sQ
# DATA cqDXcFl5iNWwJmvSRpM6gtw9jI4WSWiAZHa1H3A01Eqn0vGTrH+iVJUOv1ZNJc63hU7h+Zr00YoC/IWqaVYzs+a719u0epgHpHwW
# DATA du5MdqXS8L0y/DXtXPKLPBoM83dR1aHlHu/Qlkk4o1nhXr1Edk6NslctUcvSsJHl6EmlHySDx5ZnsbxOi1190QrTRTLEYfFz8MV2
# DATA OCrv9WYHmP2X+6NoPFgtJt9SQfi8VJksaFL62AYIfIUSwu+28XSlDk+wvd9GA921fWo9fG7SINugf+v0bwvQqtBObJ+5BuCYXb67
# DATA bADqxsEgkcJoKGU+mM5HUid7/nTf02XZ1BL+Kmp7UjFx06Kt0zBAxcIgYW7xFBqQCjSOH64VXh8fkCJilZaTa3fQt/mqZzu/dhXX
# DATA qTzRfBcbpcpUI44eXnK9hOVznlQQWzBoz79Ou8SbeDFnFSJq31IR+HaBHuiv7YGclmwqfJwbrATu2eO8p2xuiw2okrH/aKybUVp9
# DATA oS7D0cmIj2VitDqgSRmPojpHB1SU+dKUkT1hRba/5zB2palRs+p+vgwrOha5Bmk37NJVD3FXmRdw1FuyOOY4erwD3CjMUWjkoHlT
# DATA 1A8f21VSnI/p7qi7h/jdijQKTS+PLBBlsl7dwU3Is16A6QbNB3cwkpxteOabj2/AdKsdwvYp+fHaq+4G0PK59GaWY1Y/peTcp0eP
# DATA C3ED6iDBUTE6ItB2i22aBvJlEpnkbabTWp1UbuiavaCAbXVPWvGtBVxQHMIFEKgkPZkU4pGDmjXPqjV4pJSukFV0MXgzCNJRmK/g
# DATA H4+iwSCcfpLrQH8hQoTBdP6EuttjEwd7xNDdnhthfpC9r3FO17ersrOpYxfCbsF0eYIw9BOsjUgrD4NJNF4evE4QKya/XPr4lXei
# DATA nt5D/248jT9+pTShP5xuvs9TXQ7ID0fj1Komf3d7VLGUx4WoVDFoVcDr+p1ebnbLXVhNos7rrod578g59tXEJ0uxbrv7daBzBwBY
# DATA NPlOlkur91k20IR/VTfkwho8U9ktPkkjdhatLsxEN5hDZRaNx+UkPjkfZStMPQ9nptX1MNrIfsIgbvp/Qw3Qc4TwOL1iL3jCP+mG
# DATA oyFyHMxSQiXqgz2Bti2QHfN8VJoPZFrGdXGA3OT86E7GON+GtZ5UKAfhYx7JZQA/qN0u19g3WjEiCzQIZogX89lizicbipUlcyre
# DATA 7V/Gss0aNItjbsE8Th5rt7sOy4pF64HOGPST/zIJB1GwZ0G0Fg1r+483Bh3sSEO9hbFXRRXyvUVhklXvxMYipzEw3ZVqsm2G56cb
# DATA 55+FTlnHzNWuyvx80gRdmjxW89zoQmBMg9XN+bFfvn4KWcdiQ36GuGO1rACGzdNyf6hjjE0LpegH79lzKds8/QJ81jB21S4adbYL
# DATA rsOSRrkb88NhGQm9sFfvZo2Tm1D4EqZTU828e9i99DsXlweRNfMfHsjJlEy5Z7ykmZaTcLDoh4PyJOZmka/UO9atiXHi3y1990A2
# DATA fdCHYIh+E0yjSRYyyvz8IS+KRGt+0dmQUz66L0o3LOnFqGLAQ/Axt6aCH1bIV1bqrFGBUYCaG/ZofvrQzDaKNz15klsx1Lu2sEOQ
# DATA /niPJuMpr31iX97B7dsnJyeVk3olTo5u+9Vq9bba4IUNRK/Fj3Bj1at6rQb9w8u+sHhPNgDSd77oyUCWfU/4uZqPz0NyQbxnql6t
# DATA DxpdbHy8d4dpT3i30Lu1llfrjur+cef7fuO4Vh3Rfzvfr7V+mnt46A/rw7o8jCzmV0VT8pDh0xeyQxN5msxzCeKx2t/GN2abschw
# DATA e0v8wvvmst11avOTuWovOh9kO3rMHoBwwGvhS7MBz6qSbtVrNJpevdvw/GZ1XK/6Xq1TL9erba/WqOcrZtAa9MLqaq226169U/9R
# DATA rd0a+36t3G16fo0er3aO6e87SLpZ9fNJhcNhjeuYpwsPufzfajSb1WaYXSybpq+vvBSpdmrHDb82qZb9WgOvLHe7nBmVEa8mVnHJ
# DATA N/h+1fMbteOaXx/XajWv2fmR3+389N1GvevVa2Q+fmdcq7bLjfaP/FYnX7xOvxsGwUqS7SbVSndU86uTcqtK/xzjY4Mu1xudUa1G
# DATA l5tN+ueYPhZy3mv1qo3hupw3Nlqq2r5IhnqAE4qPVST4QFn4Ic/vD1RnOdRT24NvtZqtXh0XTPSJHuH/HRpAs3rFP/hWWAubYftQ
# DATA xdgOvtXsttrt5qEgjINv9Yb9Th9PcNiZfh606v7gUJb3Dz5+5UF4FIfeD9+m6cKHwYiwZ+k+bx9LaSgsp2ES4Vk9pO10O4anCnZb
# DATA EmTKhvQDQZOenw86dwQImNuNN1Lzm++F1KejoCRJF5bmDouBMICzUrvSOD4ptSUQxgmrnXK7TO+3xrdopppPsRgot2GeapjVB3QM
# DATA Pe8ncnfNcqhSICffAP/Tj7CT6PEFlgeytQCJABZgkQStqhcDNx5CtMWNGPmoQHUjmM2VtrRStPPAnYrsrdgYw4brRCpPVvv6T9DV
# DATA P34Fu/dokIj6c95JPuUNkN5fgrjMu3vPbIGsfLoIk+UD3hcQJ3vpvnWvufl+kgTLyjCJJ3vrn7s/HtOj1rNqL99fhUuQPOpn0MMr
# DATA 2A5IueW5pXfL+/iVAzuDk3CCU94icPZuMNvjRI0qORMnPwyXJW8YjMcw7n3vMYgD6L+SgBDy856yB5IJaF+/TVW9Z2XqFrjO9g+N
# DATA fjHruNBLF+Ox96q3J7mojIIUL9unS+oKJSVXDqwMHHg4+imcBkzrf+g9wZHn/ohypd5wkRTx+BO71Hw4X4qtRGkf68dTeVz/cKjq
# DATA Ilf+dEP5S5JvWMn0KBoutUCWqRZssVlTliEOia9mMljuYfK8b5oiBBXuX+59/Mq3JPL78SuUNEiLwjHEYCu4W53OoBvx7bCQ5Cg+
# DATA 2ZimgNELpzldTPaiwX5WmvcWk16Y7HGaH4NekH6t6NrMPTpQm0j3hBYOiQsvBr3p41fw9TZ152h6qI+5yBmXV7LcLxJk/4cfvFOR
# DATA HZc/4OMh9B0scN5r4OL7MdL5pOQ9RsJP0BjyaGB3JHn6zXHIvBsfvxJwNQQV7P4D900yxjedX/QmyjEu9cdR/yH1KWw9/TCahPFi
# DATA vre3jz6OTCXhMYGKLFOUDhTmCb+qqpCsYH1DtwJmE3i5XU/xFBua94ZTFBxtgweYUG8CwpA3jynT7yjOFkojXfQmETVkyQuPudnu
# DATA 0WP8sQL2Gfr7hmzM2lNNzQnRdJymQj+CTkg0X+7tU/pT3PBEZfUvkb0fy4GL4Dj8hDJZoQffDPqjPbX5k180JtCcBkJqx6MLZQhf
# DATA kZ8ff6Le+BcyAkYp/93jG+iN+rkff6Jbieofu+PBALov6cv1JXNm8v0V8irjxSBMVTayAZF+pfeZTXLz+5pEHy1sbX1D1h5wp91b
# DATA ghfUPJM3frzzVTLMB1IcGmDkM84bPTnUWd3LHl/TNmwveJ8uzlVUlf68Q3VQAeQuAtU0td07Ri6gUnzXW3v7gffjSoU/D0rr7jAN
# DATA RQg4RTE5Hzy8WoWRTOeqCKNb9oypVrMPfTEb6M3kuQ38qt5fU9ve1+9xP5RnJC3e0p6q7ew4E0qA4jiscA9/Iv/mzdsseOVtPH6U
# DATA GTjfkupmo59MpZiHNzehPExtaFJBIyKRFQzw8SvrdvLZ2eLfJWP8UTLAzSDJZ/Ygv+uRWL6tM1E+eWPbqIIgGRuvhV+2ZftA5eVj
# DATA UIFOCHuItZksbLKcDfWpM6CsR38lfDc9oskgoI/HMN4z76WLBSvTvWWDXR2aAxXrLQtmk9mNsh1dP4CrxkPzNzWSyw3k9WluxWCM
# DATA b9Hfi8O9dM23hRPVVD9XMjMhc8qvSi16f/u3lGsYBI1fkz36E78Tn4TJ61R5e6aKqSOkTOKmX5l7mlASCs52jRMTdF/10LM6BCo1
# DATA b3R0wTYNJm8ECRBdtwfNfG4yS+Sy7Hvf+Y63p7N2967OCTLFCRkTMPV2964qCuwXt8iyHr35LzgL0t34476U5dYtaSgFdrByqKuf
# DATA v2RwB9/25Y4sWakPjI7VzCMpxiNpQ9xgEpHf9tU9BfchabGVcg7DlB0Htbxu0TWdkfsR+qJlFCiOacetHTj3EL0IeVRmSpWsE9nP
# DATA WxxuVIhjb//uPcaMH7/yljkUhm5yaw+w7+NXpOtR+b8r33kOyN19Hr+FbXV7/v4tFPjff1f5mP43fUPPkuN4zqFWL5h7NZqx3JIE
# DATA +LAZJUAPrX8Pgafb+Vuzd9X4Xf/xG+tBnaEdnutPpHPLDDA7kOkOZruD2ecdzHYHsr/RB7K93HZjdQ76uT6obSJn/HPuBODYOr79
# DATA YMase/Bs0QCyJvr0dnY7byvmc3LP13nuF+VU43nELXaglPMvEed7d2ikLXZDvUiGbJiVio6sd1kreHIhGPO3/EH14uKVdOl+jMqV
# DATA Ny2nfZ0NFce+94OVtS+GqYQHCgf/rWf4C5eDK2B2j5v2gNodfDDUXsBDyXyJTcXm+ZnwBqSjgE/Eaovy1IYLmhbyceRFj/yah6iu
# DATA hzkIpfkp54N3KUVxUvF+MAunfM53yGf36SF1mJ+N1aO0RrA6sklPtiGw4BPupjdDq4ESmiregB2Zd7xCjFvzCPB5Ys42oQUC2Uc4
# DATA l2ZoeP4Kx5xhcDjdzcoQ3vsLE+71prjM7Efyjoh+WswAG9KKByzFP6YMqeIhgjzUYwZAaqrbEFyOmQJguEgIRSxW2RC+mYdtTQoO
# DATA vTn0dh56y1uY49dx/DoXhW0bAeJ18e48wBY2iw4Cr0FsE8R5hoHn2XG8bXOX2N3n2XR1OSTH6x+MP7Aoorbk6Gvc2BiEBMdyTEBX
# DATA sooC7k3270hMVHfAKa9HoZEkNfOcGa6yKxwV4+0flSZvItJc2FR83hCFi5OA9xs11WaScMa7jyoyst/mPBayKlEIYw74tkNG9VMm
# DATA n+aCyWa90rrCbEpkhH7WURq+cEcCrSpT+h6TKfPQnZgH/CxzPt58r3bgV+/cjhUqLN7TVPc0t9xTq6qb6EN2123JVlYUhdV1bapV
# DATA MHow6wZzm/KIYAM/wUAimdB7eU+wKqdaDYX30qaZXZKRJzrmF83IT8+lBm5LEpg/qdqSdVo7leyS3qFmrtyzAGeACZk1ANjUVAwa
# DATA pdsvqFQgfjGA8l1yhjQ+C2jUUWur/8PHhlPu+QwUjaONEsGRFe/+YODxmVgFC1LtPjMM6b2DNRTF6omJgPG0C9CvS6CXQakAcRpx
# DATA 8EbswqC3zRbjMf+4wDIsOfUo0eD/h2kozDtCYiO8P1EvoioWqnpNIqVtHgu2KWeBYAmABUNpjESY10QppoVUpKkMfprlivH6GAT6
# DATA 1igHH9gLmS+TK40HeGkSbo1vPmq2HaADzg44nwecCwDJIWeHnLfD4eeAsfJDeht3jlQ484KB6g0ZbC5wNsK5GJ43ZkR8GM6pQadH
# DATA Qm2Xp14UbbF4CL8VKwrIjClR+BCLILkQn8V2RWkFtWXxzqjO/HOayFl3dspxXUJmhqQSCAb7lMC3GEh2mQw7Hg6x/Qs0fTwWpN4o
# DATA PqGfPWohcZdc1xVPgQtQWlLujuF3Mc7EQx4YuM4t+kqJWXFx8k5vHnA0834CdzU2ns6UyC7aOxyUC/qEcUCkeUIjVlYyeN4yTxlk
# DATA QzRLpgbjlLeLAemgiEeExVI9qg2o8UY0mnErcTHllA+lMGVScYQRCTodydxJQIyOl8UTQo1zxS4YABU89DRTyJZyvhEseSTeXlC0
# DATA oYQq0ca6jA9U/HEYhlSsQTRkaj+a3QGogeAQexixD4HMai5bMFhHmX5BV8QvDAG9D1nOx2OdQiTIyIq1aREYJFPUBTGIrrdYilEv
# DATA 57BnbBLdUsgPwnRNAQVW5Ex4lVDVmDqhVI5bnoAVHkY2Rhdkr5OE60AsmrSkcSSU4oJBhLN34ugEpyoySbLeD8D/MqBKJFzI2A/F
# DATA B85bEJjgJx5KxFWHlFnsDNY9kXcKntRTaU11OoySCS+OrJvbcqE+pLqR+Ti0fmc4RkowybCtUw8y6Dlb/E4lfi33U32wORIUUNPz
# DATA IBUszKOT964m96TRlcUeGEoryW8TQ6bO85DhMaYGBHyppYPFPMKwESTM0zVRzJPMfioDCvSlJGxMCAHX1ZRiY2n/ahqfiH2il1AX
# DATA wRgJwlZd4DdiTn+OfZWobemLVKAZQgk8NLJvE1xixRXQ+amVsaUhGhuRroSnCwk1N1UfYSSqMCkhNTkOSGNHRrDCIJsbhnmKMF0W
# DATA 2WTNfMKmlbVwvmDmbyDaf/KkZDR05kcQ+U2WtoLO/3f2i9Pfn359+r9Ov1AaOV+c/on+//nZr73Tf4WmDf3wGf3761XpnP9BP3xJ
# DATA N32J+1n85k9nvzr9wqMvvzUiOl9RonKZv0Jo5+dnvyp5Z39Hz9EzuA3qOV/Tm/7AMj7/QD+Ips4fTr88+6XOzJ/plt+LUA/EdpyW
# DATA zgswm8GgjONLNOD06M88R5p9FMaUThL1NQSreG8+mo3FP495RAxlbEhH0YxGi7EVjdCDI1YRZ2EWM8jmQvF4rPwTvVTT/G4V1cFy
# DATA okpP9RQnrZOf3+gR5KaFdda1zPXJ62SmY24FpMsuFx8YC9+0ufsd+c4e/YoVdtivKbceq82tcKZOYGfHZrt6iR2svYeMPtE4pSzE
# DATA yOAXtYeATBqGOWA6In/C9ch0++kcM9XCbmUtzYkkzKGUaL6ir3O++W0OaK7pWc9KZuf8YjidHYcErgMJaMGdSwKAlyS4eWPO/1p8
# DATA /06u/6Ke/2Ycv5jnaj1kGjzPX++6DjEeqwZYiif/6jXlXRXyoNdNZmolUTUe1VmClyrhm1CqJlV1U/IUBbaXjJbz0YRTkQMmXEG7
# DATA SvCoJssWImkgHrO8zAIrtWBJn6O25yo+K8fkhsFxDK+gtGZ0jvECETdhd0oPasSgztUdZnhBFIsQ+wGMOAmmczss1o9nTmPHaew4
# DATA jZ3r1NjZ1avsNM3ZFSXfMOS/DOK/CsDv1Hac2o5T23FqO05tx6ntOLUdp7bj1Hac2o5T23FqO05tx6ntOLUdp7bj1Hac2o5T23Fq
# DATA O05tx6ntOLUdp7bj1Hac2o5T23FqO8+T2o7fDC6rttMeNof9F0htZ3XteSfNHa5dVXvYlenxu1qtHENas1Go9Uark9fNCcPOUAkb
# DATA 4XAjZa/PidZbTAPS51R9SYapMmqNVl7Ep04VvkYaqd3wGn7Vg7pNrdkd1zpVz28VVHtatWaz01tVymnUvUat+6NatzFqdI59vzmp
# DATA tWte9Ue1an3UaB/Xa/ks9P1Bo9dbU4hmp5oVouZ3TSHq+QT8rj9orir2UMV6jbY/UrVoqeeYB1bUc1qXUM9hi7XUc8j4c+o5zUYn
# DATA uIx6TnMQDmuZek7Lb9XaA6Oe0+/0hoNupp7TajVrnetXz1E2XmYzNn6hLgo62t3mbloXqKqzHyl1j09KHUZSuTWmZn90uLPSTvFt
# DATA KsBth7YEYqi7cLTgauR27BRX5XbURLNjwCra+JB3coyCQXxyUPUQ3ah6uiVzAj3cr1dfocPuBpq3Zf0kV+uFm3JrZeLOC2I4hxv2
# DATA A6x6K6WStC5SK+u2W1JWQ41ybbqjZJbRMPk7P5SqxozNKj651j4HI+Yqz25MVRg9eQEKcSo7TmXHqew4lR2nsuNUdpzKjlPZcSo7
# DATA TmXHqew4lZ2XS2UnGgp+w7oHLP6x/U1s567ymMpxyW8ltsX9wyeWTM9jqTdUxl1OBqeOTDK36AnI73z8yq3VdyijPtQORb1k9cbs
# DATA FnVAg+5inHuoRILewzEu6fkM5cdLPp2j31rMUsX7G3UG3jqUxgfP0NZkUCYLZX0D/fDqNo9/RVVhMLMpKi9OVeaP5lmZaXT8+JV3
# DATA rJN3phg0XKoSyES3cM7HHUF3R9B3PoKePxDmzqK7s+irpwY38m0+D2fUCzae6y02OQ1H/piAFsacZmwpivg2GoRBmpNu4RPRYLaE
# DATA chF7mpSGMzknrJlUeCtd4bTsrmfQuQjMzwhfzuR8ihKUXoUQ6kz4+HpMu4j8rTkMqnZZrfLXK+wKE+RPig1eEYfrHzM+c3OFt9uC
# DATA /jPkdEz2otSq6s0s7wYQMzW6fM5zvFt3mOHTfmqFoR2IEoc7MaDJfUzuuonQXQ2pnNb31OfNd8vxema540+b7+QxV9HM9sPN98m4
# DATA zeXnT1tI5eWgqaZzFxxqs7nDxWzhcs9ZAuLnNq1r9gui9TzU6XmAfNJ1XqyzAtkmh/XNKCComi0vWXBt/Odv/rspRzHjVv3PmKIU
# DATA Y844mGX8q2opkfekJQtQJACjxUzFMAUTPHNRg600IitkUaZgNiObZH5dGpjR+2gSO53L8X/wsc7Bf6R5aJmrmhc/NMnsCRm3Oiyu
# DATA Yl52z8xOPuuukR2sNoEzXFZFMTWjj17SBY4Fs6XQvZYQQJG19UJNlBnqRRvo7//n5gbSRi/N8zaagQw51Q304UlMfTShgc3Tp/xS
# DATA BUFoTFpMEYkklzSreG+TlwfImcTHQkhBZWDCARAbHIU8rKKBZP+waqdQs1uo1nr6VjEluLF2McPCRZvlH//H5mZRQ4y0itCB9uOE
# DATA JiOm50zVRFgu8zSnx5yuzKssn7xZgI41EOggDL5DGsPjE9VEeRzJ1OwMi3N+0LoczQGin76V7BLdWENl4/KFR7hfb24pPcZLU30U
# DATA JBOPd3dlQ9wJrok4zuAYXNjUMkfUMLx+gbEuFHc/HQiVRsjsseCZDqcQwZEWULOBXsjKHdFcODmwO9b+mVUnnr59smLcWOs8jQf6
# DATA v/91dw/0OpxsmIhLsHjAJ4yrKV/JQ4W0uUsFY2YvD7zJgvzPOEiwT24G+mRUtPcjAY/KwRBEgoaBdBu0+NO3RC67L0JX+addu8qD
# DATA eDj3ejD7AK2TDWvw8T2qogm4bMAZ0yfPg8kBM0IHg58E2J+jLD5FYyWMx6NJNMZ5A9QUWCoIqX+6iIStBiyITKwiDagZoa+gq+SK
# DATA cakGyoNAiWjaINBckeq+916sY4+aU4hnHyomGCeiyggHHfMgrhtWEf88jXbQy0Hu4sS5XSjtEqE0Fzl7SSJnF9Xrfi7YHXP7L7fL
# DATA dsucmxzpHFs1CVEecVBro3L3c8oC+QKRpp3HDW3ve7wOFe/VXnLlWt5raUQ3KXqvllzdZtixJfiCSVDFqxlKbA4mlSR2JGyQJ7EJ
# DATA XGRBJqXapwLCE4hyG5q/rKFL3iIV+VLQAlIy2BkhRUiLXNhrrEbxc7NNZnyal+ICfw+RrukRRANFYFx4ewwVuMUsqIVvFGfWgaET
# DATA BazOSEVtJlGPYyaEWOfSWpj3AH172IgLvs3jnD3IZjapLN6uCk7UadbhhbtQ1xZquPIygUc7CQcfHXzcGT7atubWYd067FOixo0g
# DATA 9XrWYd8V3U+bKTpTPHw2ShU3oRLOe39gXnxsMLfMqX7K5LXVrSvrhdlCUrY8tmlt0V7esFdrNt1fCLQXlhI2PZUL/+Zi2pueKIYp
# DATA i2HWTc8Vo2fFqODGldNcK/AmK+QU5jSIBmwPstD06h1NX6maRd0L/XLZcypa4uqcqVY6Ly6C45C51t+zEZWnde9pULcxlYTM9Kt3
# DATA UBHnTQWTZa4DvbgS4lhomrMS6gwjfaqQajy23xLOtD+RGSdD8FDPpIyIJPUfs1q1YKhAqdEzeO4NPZBgbLHds6cIQngCYCC7euoj
# DATA IHEZe2TdcSChZd5XTjkBcTcWaNQTt+PVhsvmjeuDxpmtZXsLoeOpxyhq6UILn68B/s1ByZY4IFMhxZOcNuB/VyJ+X5/+if794+mX
# DATA kOH70sM3luX7Glp/fzr9AqJ8q+qA//P0z6z49zt195enX3ksFPjb0z+c/Z+nvz/9/Ozn9OwfVKJfKQnBr85+gWv029dnn3n0BYqE
# DATA IgQIZULkQZ6DYCHrBv7ZiQG+CKg/N3YPwxPCDjyJngWgrlUiABjVJ0PQR/RA2aVlQGjgw6rsfSWrG/dY80ANzz09aOkxezHj16AL
# DATA cXoEMvoSPwnni9lWCcD7oLrwBosUm12oPzsBwBze16PETev/rTbL9an/McJihZXs1py9FfXMb4fLcBaFhDb0/W+qCx5YhiChHSdX
# DATA LAPI7GEsCb2Ys/9XZ7SoizklwF2b8OqlAGmswSI49flpNMSgw2LwLOKM7XJJ/AgcOiGfXRYoD8AKK6TBrT/HFoYFU//Lj6nafKL3
# DATA nmhDk5AqIXHWuME0LjqarsgC7m6Wm7HOSsd7VuKAuxfGiQQ6hHB1CEFLA14KGLwcQcAbAwXXgAl2ggQXRgQ3CwjERIvVYWDAc9Or
# DATA rkMS0Cq1Wv7akEUtLsbhi4dL7ygJBotAif6l2eoDaAzza2wsNZhflFjKpk8szR9z6AlrbUyLmM7CPjy/gWI7iQMav87M3FTgVPbR
# DATA UQUOIV/GBliOh2UYJ4+zZEMVDyy2OD4bCHJAjI4V8FQelLYaij9L6FLKa6mqtRV8k0VCzizfaKqv4r0XQkBOLsimvQcLwJAkXhyN
# DATA vMWUmmkuZ9j5xamTEXQygk5G8BplBHd2QztNki4KqG90jnCZKcJVzhCcqqBTFXSqgk5V0KkKOlVBpyroVAWdqqBTFXSqgk5V0KkK
# DATA OlVBpyroVAWdqqBTFXSqgk5V0KkKOlVBpyroVAWdqqBTFXSqgk5V8LlRFQzb4WBYu6SqYK3jh43gBVIVLK5A76QpmBfP6zYs8bx2
# DATA 1YjntfP1OuiHjcFwjfpey7fV9xqZ+l6ru7Fus4aZ1Kodz6+1vVqt4XXaXrdZrjV9r9aoUXvRVb/tdToFWb52q9vpddbJ8uWyzPsw
# DATA V/NLL7QkD2ttk99mXmCyGrb67TXP+76fPV+vZpKJnd2er8srVX01/ay+dnu+0bTyX7fqe8f3NzuW5GOj3r7o+2stu71rWf7rO+bf
# DATA thdpW368sdvjrbZdfFvsccfql0dU8Vvdi74/X3vVHV5/EZFI6SRaJFLGMkskst8OBu1aXiTSPGJEIv1qvdfs5kQi/V6j3WpmIpH9
# DATA 6qA6GBqRyEa/1ek0MpHIYW3Q6gyvXSRyivG8nD5cZusccoTyOLyCdQffCnVozMX4wbxWI8Ic9JGX0WwG0/o1e1hUhdvJVMBdlMf3
# DATA Vir2nRrl7KZYmcuoXvRQuojSgvoeVSWPd621SstSNfTsalG3eXpXS75u9KwV++RzgdaCoOOWHQpqP4KUo5zSD5PwAKSXm1UaTT2U
# DATA CsXdAv2KjVza2l4cTDFNJnhwxUwEPvm71BSn4FQgnQqkU4F0KpBOBdKpQDoVSKcC6VQgnQqkU4F0KpAvmQrkqojjJDi6C6hHozrO
# DATA mFGRb8tXfZIFlaAkF9+1GQXQq27R02QLb2FD5F5t/9bHr/zHbyqseHh/Lc8AP7Mn6QczOWyAN1Iy+yYdH+n8++eSzuvo8Xx8aRJM
# DATA F8OAefrlVJecR6TuPJOjbzhUFYjkQviIbuTDnwQHUnJtOYXE3Bkdd/renb4/5/T9miNc7iy+O4v/NGfxN/JxXusZfWFEjPkgcnbc
# DATA W9zKq4af89nTx9wEV6d4O9ComiwM+YCsQp17k8m+UknUPXTKAZCM0E8nYYY1c8EwWrabeSbJSTSVda+qYp3kVSDFN4n9NvzrZj1F
# DATA 45RtU7lovq1ETNbtayb3fnNd5n0r651cxquV5uasG39vZ11fVHa0NwiPkpCm6ueUwErLlMC+ZkrQWlv9dbv2a/6Wyt/I0Kl7CSxa
# DATA BogXlZ3T8rish0h3JtKb9RH3HOzDvGm+vsvQqyIcWe8ts05u38Ak+0KfL80dpnMZSuRJkWc0JpGlwTf3liLlmBuXNO8A81fo1Ggc
# DATA IRCoACLmezOBDYMIcz9+DBzCTKlxEizF8Uhzsu9PNbHG0SIgjzMPQ6YGV8QWn9IAR/ALR+sVKciaHO1A4PnNO7Be8IoOWTtkfQ6y
# DATA LoAmh6odqs6h6s3aSs8T81W+FwSmvgz51Q+hv2fYjrCKnXEdMZ8MQuIlw98k0sXhJEpnTEHjfWjUVRi8M29OiMjcScjKrCVP79mA
# DATA VwpnWMZP6BHYTxFR5xUcV8iuzH3k+t+KFPXRKE6in8aG8kYx+AdeGgyhrxMmBIqYgsm0SjqLM4Z0pihi0ig1iwiDdMmedxRPQpDy
# DATA 8GyCcF9JdDKEigf3krcmxxoBQvBglVJtYRVBsYFjq8KGKUMO2wxCnfd3QMyTHwCxdUKx9kAPMhsQDSZaTAMGNmRXFe+1aBrDhugZ
# DATA LbOrgcA0fDRnIMlLKqggNY7GKcJWaoRVEEhMYMIvs4RC14GJtWX7K1sYYRwf6RJ+gBPN0m5iVrk5W4QFWbB/RBlZkdFdEAqv8VKx
# DATA 5fOInz4US8v8ht4UKfSvKfO/DkHVzoXQjKQsespyYR6fBYPcNqp3nm4r1PtC5yW9Ilwqyix46tmEhzApo7CCCf1sL2sPDgBm4DSY
# DATA G8KwzB9RXZDBUhllwqn4lKjKsMt1jP0lbMo4QpPYBr1MERvn3DyiBOYEDqMB1GAr3hsxd0m4P8NMBhI4BRiHGPwSKzcrCkiMrM7l
# DATA fTV56QWqsRcWg75ZTzGapOaKOImlXNAk+2pyln+ef8xPvfTiVG5aVeUpkBrPsrGMFQvEcjNRe0Wz/1TvqxnliXGwVNLheaiS0kh4
# DATA te/02YWyXM8gmsj4c7VvwDbFe+9p34EyzcJpPxpf7Vt4D/ebugfpJTR7BL3a9zVFwGIYmj1D1PEYS06pt+XfdXsxvjYN2m/e/Mop
# DATA 0bqp1e6UwW4i9Y2fSF1Uevb5ohA2e3qvQ8O0WNlXrmC6hun4fP3ScU5BQTiAOQyZ5xXeIq/7fPEov4gUojvKLXi5jeUahGd0q1Iv
# DATA ZrJRWZkcZ9PekncEhuZsToNZmBdgAoytVmYe2qcpsM0fK6ytmDSl88KsNIsmFCIJGn8LgW7Oagm9HIfnE0nDJifBTAs57NQGa1r0
# DATA /STkiHqODTsN01RrFb5E0C1TuOoFD8MkJ2/1L6dfQHXq7LPTPykNqt+zzNXnZ/8Hy1X9b+/s7yEzdfrbVXGrf4ZaFQtSQcfqs7N/
# DATA 9E5/d/ar0z+ffnH2S0r0y5J3+m90yx/p+8/x3Tv92qQG1azNglc/h64V/ddpWr0ISrZkw3gewQYyMKbADljuWVwEoa2IPcEAoQnQ
# DATA lavBCXMyCWlMOWjB49JQCfMM5FKMMU7214pGHo0cKUe6tkpYvYYNtOgnIQYLJ2BlA1AZBG5avarYItenXQVK6EHhvWslq9jEzI1v
# DATA sMFdj1gVeb2Z2vQLK8Um4XgQLHkfIdnHw9AJVp3XbleuU/UaugG3wCxMcFaUGetxHG/IAtty+tIj7A4uE7UKYm3B0+v9IMs/SsJB
# DATA FCIaDY0CGlPDBNGubDlFjYvRlODQQmrYmyxSGc8Ehi1F1bsfzcIVFatdLHUznil0vWelXrVLIZxulUMBl0YBWqbqEs7/pYg83ZDj
# DATA v3K/v5Pb39Xr35TTF2PMl944+WfVWa5DfSpfRG8UjmdAJwQ8IMFsMpcVOBkt56MJVmSl6AfiakH0jhMuc/4AaWlUi6yO0oAJNaO3
# DATA CeAHx+QnU10diVCb8dYDrMkmC+ZSpPxPIqMLtF17Su2OQIQpxBJ1yGe6xBFz7jc4cwlxWICA5YnYF6QCIcro/4McvOB9gHoThZIC
# DATA 4pcwgQKkpugf7KkAztNr5It5DHqoPit1OYEpJzDlBKauT2DqPD+y01xmd6h7g6j9MqD9ajC7U5JySlJOScopSTklKack5ZSknJKU
# DATA U5JySlJOScopSTklKack5ZSknJKUU5JySlJOScopSTklKack5ZSknJKUU5JySlJOScopST03SlKteqPlty+pJDUcDpuD/gukJJVf
# DATA ed5JR8quFL/l1dudT8uNcq3T8WrNRtmv+vS35tXon0bXo6/5GuqHnV69uaoH1W17PlSf6l6t2pmUaz7901BfC0JQVMnVfm+dEFSt
# DATA KwlT+SNy3Fr6qG5JL9WbLavplQ6SiBLlhavCRhA2w5WMNto1z+9QsZtere5P6p1yrdFU31byGfZ6w7X5rK/aV7XpNZrNUatae7fW
# DATA 8L1GpzZqar44SwOr2fDDdUmuWmyrQTmt137UbUyqnt8s0z+1zsSn11CzdPC57Hfoy+oPhZd2Oq2639/y0otIHUkP0VJH0tksqaNe
# DATA tV3zB3mpoyH/z5Y6oq/BsJqTOhrWBsNeLZM6aveoqgIjdTQI+s1uM5M66jSa1Vrz2qWOeIdJmaGHrSWkMpuffdbgCT35L3VzezJg
# DATA axrJzGCbyA97ruzNO6gP5YJwLROEk6W3VYEiK+3VgDx7WNk2Rw+FD3cVJ9JIwy8m4F3AX295bLvz3ihCZLWgHQv0BEJvLk+hcdto
# DATA 1bZq2nz9bC6OUxJySkJOScgpCTklIack5JSEnJKQUxJySkJOScgpCb30SkJDpSPER6+owKWTu8PvyqXRciCrhxD7IXBTSs1PacCI
# DATA kq8uzdVlSCOyuqzVh95CuqwgNLxFNXTE+kAfUQ7l4kleiEj9/oCS55/TtT+/PQUpEsACvY/vW66978N4HozlfB/f9W4wH1U4brA3
# DATA vHVyK721VDfbOkPZSRZ3VNodlc4flbbONbkD0+7A9GYqv+fgIDXOpA4zMw+WXoDfc/Tmc2Y+EXtGCxiKcNhNCT+DNm88jk+2n/Wd
# DATA RI/4+PEsieOhPn8MnnHTUcn/YivKIgnTp+A2J4+YLFGUOVUJyqePW9730sUMg2o4UD06So3yESEbJWyUkMODdYJObxzNsYgT0+Qh
# DATA ZSZsETLpJ4tJ7xDcMNGUz2On5lD1EMHeYz6/+xFCuDkGk4Q53YVBO+3HMT/RX8xAsy3nmrcxaL8ODJEsZR+dxy4qK9oQJOtgAUSS
# DATA 3KrTMBykejiT8qbzROAyteMoHg/4rCtyToWlOTDTgaNVhvjtiLI8XjJRuKk203bCrMM06TiVrlnRuQyYyI3jOYpOl3rxydgLxmnM
# DATA B4O3UoS/RebNXUeObdNbw8RqPCZs7jHa5OrSN0epPkV/AlvE8MzkPmOc78U4XvGYUT0byfvYkBKCHj0a88lcnI1PK97rzNbMtutp
# DATA gRqYA2UeqaK0wQAbgTgtcwxRsfoH8/NI3bnmOM8n5EgMryC2o+L8u4ejNHgZdZ1gwq8jR8etoyjh+4u5NC621czUaWDhiTfnvXFl
# DATA HCkVLpjFT0FTz+I4qWE0fyjpSXyFUyRoOLarJDLnuYNkcjle89eEiBpVR53/wsTm6IRXzWz+ASofjTdEcFpGp2sgNM+0LYXwCE3B
# DATA QNTL+AiugdPcMDMyqJmqvodhFj7vGijO7/Owb7CSYpO4OSbwb85B7iwRN6NwM4r8jKJoUm5a4aYVO08fNk4/rm9a8QBVkcnhSHb0
# DATA lOK55wa8CYlSCaTRZY58eXtH58li6gfMgGUuZOoc1csIklY3y3pmoT265fv6i7f37fMyaz9oMpy7mKl4dtbludG0stzdVUGV442s
# DATA UDKe75BLdXsm8aq+5yDVStbsyqznFVK3ZE2CnvRzLiq5Qyb1gyaX5kKGayvt8zLqb8voRiFUmb/CW1k97cVVQ5WuFqV5siPDWfoW
# DATA jS3UO7wjMxcvea3Otz1jt96EIHXq1RvqnhPEp2mWTxPp8CjBQMlPacksTL9FN4tv5OGIvyoeNpmZGpHTiNlqo74Z6vDG8JGsmegp
# DATA A5bBMKlHWgUqM6bnssYyTWCbilaZPC2rEJj0Z9MSyZ06fRBqFrQdVE6/Odjbqe847L09mu+A9jcSaF9UZecZE6HyDuBsg+wqALVF
# DATA aJh0MNARbMMXKkXYrELzTOlTXwhaQf7vFWsaFYher1rRaIUqd62e0Q7ktdY+6ozCFt9CEFfGwbBkFHQYZS3SkQJYBTvFTnFpWbVb
# DATA /M6ofu+tJMK6DXYpchSRLkGjPnoEDMPRfznPxWqHUR7u0AQSs8Bw3bKLYtUUIlPhJ1UHGXgLl4I8eQBD01IrompQi8mune8HWLNC
# DATA zgnfFXIutLtmUYVyx+sXpk8Ix6hellEapDhOhu3Z1moR06fy0hPOIm7JMLr9jrnlY23TmNV/Ob8PsBKkFuj09DnMk6MG+YU9XjIZ
# DATA m1U/yqMSn8QKBBbBNmeUXrauXl8a7k5LOYiAWx86PJZ20D+dfnH6h9Ovz352+iVEf05/f/YrFvWBetDPWMPnM/oN6kK/XhUPWnn4
# DATA 9E9nv4Lc0M9O/3z22ennp7+jH3/JGkRflTz69MXpV2V64ksk7fE9X9M99A6RFtooJkSp4y2f0xvoRico9Pwj6h+Cv4zXiXk0UWph
# DATA y5IsCOKSDLRqd2oSHkF/WdM5y8K/slfj3BMmbc6pTNNovFVD6PVRIKwGFmW40xGy0LUaEm5aSWhdu1yfmhBvCBjFM3PjR+rCek2h
# DATA YZQN029FcxMJvmI1IRE1ZrwgsSJL0edl1xHapcWuXE3ovifC6xACL88XvdC0vETwI+yhnXiyE7zivRuTBUyNECI14jH43kHpgTUC
# DATA 5vAALAvUZpcAn8ey6SNB+HDCeowSrGPwJWKNIIktigdtN8nNIGZNP3tW0kHbi+BEg5ynv4in1zpBl3TwL0fo7Kac+7X49p1c+8U8
# DATA +/U7djHL1RrINrreXG+5DqGgrGQg0aIE0tU8zxFxw2ZNvflP53dhys6HnFhORDcgFGAi/p31TbAExmoraksov2USTKl0qSm3lNYk
# DATA LzJDkxkNYdP5TrJBwFdzHORHPVBKw4RGu8zpR7Lcrxe2kAyTybGIkVEASkKpKiOJvBRB5ZLl6WPI/MRDkS7Gi8gQvQdzFDviiEc0
# DATA 9KhXPRQ1lBMaKLBnEH2QNxgkqDsdEHXqQU49yKkHXaN60G4+ZUdR8/Mx7w2D98tg96eF7k47yGkHOe0gpx3ktIOcdpDTDnLaQU47
# DATA yGkHOe0gpx3ktIOcdpDTDnLaQU47yGkHOe0gpx3ktIOcdpDTDnLaQU47yGkHOe0gpx303GgHhdVhdehfUjuo1qn3m9UXSDtodd15
# DATA J/2gI1Nk3kWY15oZNMPBsLpJa+benX6UAP+LsI8vBVHCPm0maWB6g1pNKQzlbm9VG+fcbun8UNoe3ePRb+Val/5W6d9u8/t0fVzr
# DATA Vulay/NrDbrWKre7Zb/hjxrdd30IFrU7o3ZjUqs3y43mqLUuJw1/U8aVgNHto5wBNfwaMkNvmJRrXvVYJHq2VGM47HVb6yWSqivm
# DATA SXlu+tVRq1F9F6VudJvHjeqkUW2UG1X6VJQg6gbtXmtd0v7F1YDE5rUakHQfSw2IitFv1/NqQLV2vdPo2mpAfrXRaQ5yakB+p1lv
# DATA BZkaUG84aAwGRg2oWW/3OmGmBjQc9oed/nWrASlQsj7woctawFrKE2HjWnk7CvHoZrid7N6i8I+ZKK2bFOkwGua6pUalwfo/Puv/
# DATA rK5HtfKZ0uDGGqYFu3BBqMaDpHyEqTH0LKqD8Khkrb3bnz2/O3tU+la92my3ehz22y9tTql7waR0ltNZ2L+oKpHGvIgerkAqa0Vu
# DATA 8+K4WgqXmHA5pR8m4cEgSB5u1h7KarhkZ30z5ijAXrEhxk5OScgpCTklIack5JSEnJKQUxJySkJOScgpCTklIack9NIqCSmlnw+t
# DATA Y13Zee78Oa6iDI/oBskpb6ojrS6EHQHoRlDn6U8qLObzejxhAvSVQ958vA1LScJWFeCgSjxVx9c0IW3+oJj0UZnI6ZMW7oyzO+Oc
# DATA O2rjjjq7o86XPOq8kXzweo5AvxUx1wWfpeUQZPH0rD4K/bzRbdwEH7dyLjAdsldFGY5S7vUn51E0m2fNgJVdMSTNnbXc3E2bpLlW
# DATA q+ZpmptbqK7Z+YHSRY1efOGOYFnDoiz3ZATX+qE7MQ+mNoV0i5d7PqCxT8kLsZ3cuR0rksA1T7S4usi3eLe9eRI+ZK7Icx9r8ots
# DATA GDABoGH65Pyzt6U0OxBVv6ntEybrwWRfXJbqd8MgXYA0Ggdr+0GSEVQ/mAslH40kcTyXG+RYM2h9giOQPSMedUI+q+L9kJ3bODwm
# DATA o8EAiEF1otLmbqzEaeLEEA8lMcHJivcBLwAINJIHmG9REfuRO1mioakhonmOvhpiWrlj+3KO1EsWOOONI9cBDtiDw9H4c/AHEmIj
# DATA m+XGT2l2tkhnofAfMmN2MF0M4YgTzKUkQegiDaLhEFcWPeZTj+CnKTGW3VmH9RQJARVhvjPB9TflnK+jt3bw1YKvDq++FHj1otzW
# DATA z5iyh9e1swXY7dzW98kbMWhkAMk4Ns2oKFhHId3CcX3TZD8vBN/FddBar9r1lVNbr+V0uiy9dbbor+GYIAqFfUIoi7LNZaTWDH+W
# DATA BGlEUJOXguh1Fe814Q2iWZKQ1YTBFBDlI5AICd1LCufGMqOi4MjmBhhFqCvSxM+E4WLCPATqHtIbtGLIxQznB5qIxbA6mXD4y8V4
# DATA kqsZB4YcGCqMqS6a56J5+bFzI4p6xoSGrAcM4eJ4PBae/aJgt+onQZpR+FW8t0Snm1HSOnq+HJffLIn74QBq3EJFFyefLkKJ5TyN
# DATA Pvf9yIg6GzXeOXlQrQk4ieYiNS2e1GMuF87Bgjv5UbA4Iq/5AblhrRZY4gQElshyj5J3wIARDIcIinGoJAt5Gj/99hT+fi76tQul
# DATA FhFOeuEAJGiDsJeQRxZVZHahTAKIHUpbpazF+2f0jCIHHJApIA7KnIIKGqQaXYA5DvGaRIKlinyaMMBgHPaCpOK9A/yEbJKRUuUG
# DATA SghsEGCAgSRCbyzEayMmxltHZMgfU4u1UEKyKVSvP6WGj4bgeZuEWPuL+lvFyEfMas3GM50jgsNRZFPkjyDKEQ+H3hG5LF1E2Sfp
# DATA jRdUqf0AjI1sx5BXD06CpQSmdD5VG6Y6rMPVx36AklE5p3pJhYEb8SVm4T5UtIagwkz4ZIEyXGPOOWGNOeyH9Ua8HmUg3Bh1VqVm
# DATA TyO+BTThrA+eEVWDcMr0LIIxMRU+gjIJ0z9FY/q5pONQXIBMbKcfJMmSmRvvU50FHLdTCYnCvIjHaR2f44Ap+bJKei+MuFQSJ1bs
# DATA lwjJHcXxwAq3y1tj6mjkDYfS1/JNeDmxb/TlJbM+0hjz6oXFvpG3qxb7FlweSQdX/IXRFMLx4eAaRL9fg+a9ogtVW0euQeP7owIL
# DATA 6bW8icW930HXkDGG/Jpsy0lFMedq38angD4yKolYIZoFUeI9RLQ4WC3ddSqKfzOmOpa4TBwkgyPE1m15mf9Xych8zaIuUIf5wjv9
# DATA 8vRfzz47+9Wqnsy/0H2/P/2tSL7wXaz8AlWYr0//SB8/Zy2ZL0ue0Zf58vQPp59DruZL/FTWT33p0dfPdVJ0G73w52e/UOIylI+z
# DATA v/dYY+a30KaBCo0TlXkBZBqnWrNrJRY3C2NIQCvPPReC6df1fE3iHke8bRtOTomGMXcv0wtnyl3G8VH2tCtcTAdbVWbu8y3Zm53G
# DATA TG42Z0aGm1aZWW2X69OY4QKau74HInGq6/GweN8A3M9G0Av7fedJsLxKaRnqAylh7EQIzGmmATTGMzE0hBOX2d5UV64qYwahQUQw
# DATA nk/sCdQh+IqnQHIfPfLYLrwPeHuAhG2PsD9y3aZy0T4ER7tm+kabTcM5c5pj7wf58HRFQ2ab5W3GKSt96Fnpx2zLvlOPcS79qVy6
# DATA lpO5lCd/OWKyN+fFr8GJ7+TDd3Th1+3BxRaLxc62TT7DHnMdkjLFgmbKMoZzIss51WYYKIkZhN+YbgCRrik1aSqrtSiG0c8Qtwrp
# DATA ieMoYbkYNJaWlaGSByku4si4URTGaqg41guIyCyBtji2KykeyTYzTBPoY28sEbejJOTzAFLtequbiq2T9wcVAn8/V4/kEP6fqySx
# DATA MENeZiRMnFiME4txYjHXKBZzjs/YTRL+XGR7o/D8UjrVTwXOnT6M04dx+jBOH8bpwzh9GKcP4/RhnD6M04dx+jBOH8bpwzh9GKcP
# DATA 4/RhnD6M04dx+jBOH8bpwzh9GKcP4/RhnD6M04dx+jBOH+a50YdptRu9RvWS+jDD4dAfDF8gfZjimvNO6jB2tdSrXq3ZHtXb9WO/
# DATA 2/g+fc/XSK/dbjcGq9XZ9L1ap0oV2j72G63v0/f8c2SbnZ7SZeG2lLaShluKDouf45VodPNt3GgUMtILu+1igr5fv2yCg2rXb7dW
# DATA Euz4V5vDeqN2tTlsiOlcXQ7tRqG2vII6tBrlggluaGWrUa4kh3ajXEkO7Ua5khzajVKXxK+up1wwwfN7ypXk0G6UK8mh3ShXksNc
# DATA ozQbV9tTLpjg+T3lSnKYa5SryGGuUa4ih03f6svdfCvX6oUU1YVE1X7R+bfCekGKq9VtBI21YmnrRMeazbolOibpJ0YSzAIpOtUV
# DATA /TS/+XQJNDtdK4Fm9+IJ5IrQbT1lEXZL4CJ6ZoLRtJ6ZwD1LzyxotBr1MK9nNuT/2Xpm9LUbDnN6ZmFnEPQGmZ5Zu9dqNVtGz2zQ
# DATA 6teCTqZn1uk3Av/a9cxU1ENtaDAzIQnGE5bkAIUVvdCL1GZ+1uGVyjWL/vmUizpm3wsJxEZBSXJS2IuyJjk7EMmLPPnU1brv+dkw
# DATA 05f1u+T07TQ5Pgp3Wypq7rI4baVaXHW2YybaRvJhZ18m8iurh7W6tUis7q35+SiMNlfeYzkKBvEJL8Rgxa3qaZuz6rbLAQueFZvZ
# DATA 3Ib9dHoSq2q7ulkDza7TcyIaVm0VbJIny74TQnNCaE4IzQmhOSE0J4TmhNCcEJoTQnNCaE4IzQmhvdxCaI+VdUfUcHeVlBk+U6FL
# DATA XCR1EUf3UBFyu7Bu3qWBjWxmD6YV3a0eRnf4icPo1q39x7jItx1Gw72TaEroinDYcjaPXwWI/wCiGJMfcTr7j3UPmt1loTUWAtlr
# DATA +N1Gt9X2u63bnKX97/IflYXeXWDAH9Lsve7LwFvbPxzEj+UdxVfs9fYPnzBt5l7vx9VP7t2ld+0fCuUbLnybk75VO3wSElhXXHBW
# DATA XkT/jRPcU/nYp7sV++hsQV5PDXtPJHswjrvq55/E0XSPRyuqQejDoTPcUj/KAu3eXlDqUXMEt3olQo8ZklelHUd3N6LZcYSGGUe2
# DATA Qd6V7kHtRm+SstHMEa9ljC8zAhwgR7+fYSvBdLA3jvYPpY7yv/OqNE3c1VB8r1bdz98AF6zy8zrurcjpaTK2J1qyzhz9dMwqjlll
# DATA lVnFHAZ27CqOXeWC7CobSbGvgXXlA9BxaQaQccx8H8zZZYhXni2R102o0zEUoKsSCfLiIRfmHFk69VA2IqnvOTbZFUW6miVI17Ll
# DATA 6GpbxOgYvsD08QHzDzRFQYxO3ZOJ0emHVjTiWpLUI4FIm7Xk2Ce9iej6eXfWhA2YEOh5NzLD7ocn4ZgG0XPu9avq3ilB4MK9u0vX
# DATA sXmjl3OLvrCqdX+lNRrEH6WEHsKBodoz9DoEsgwtjsD3ItUOK8ntRtvDJDZeGi8SaPkORU4F/NuCGsHhkOnTSdSCQOJU0fhQEZee
# DATA OnRvyGLonStsMaP6PZv/h8pUp4YZ60ZhRGbXprVRV7XAeCe1uW8CY0jmSxzodKBzFXRm6MKhToc603Px5DPj+nvAUkOcSQ5xQ3IU
# DATA 5m9ApxEkm0T9JLYo8BaMUBX/XUC9a9qHusUq951xilmPUs5Qi5QwlVw/nkzCpB9pH8jINQmx0oKNCztz/3HJZvceSLSqt0TMLMQu
# DATA E7hRI6Ak2r/kTLGXYg3/ljrvtgpRVXgWlsifFDhVmEP/mAEgc4UPPkM6LeR0VP5kuUEIB3Xm12JPE/OFTpD6nEee1h1moLSfWgF2
# DATA CJqiL0BrSu6LtuFADc7fYAC36a5+DMUN6i7HfPPr2dfNz7AR4e738WELuhTHrBGehFBtSAInsQXe5VoYez6kQ6ujnZmkAw1KRruD
# DATA I9ayuqPq0q6LghwQ74Yx/VyCwWxNyYJv9//zs/+rZUpRzLaqWQXFFFUlGUgyXwoYI3zHngmaPBpJshOiaV8ZuGvA80Xv/mAAajx6
# DATA WrSA+uhsZP08UWT9ZGiv4EGGf+IdWRFFKyYDm9JbKt5rwTRTBZwOZFIqP70FRRi8pF4lJ2tUgvSxk0vVa8F6LlG9jc3Vm7NFqWXg
# DATA ZcHwVJB5MNb1fJ/1ZMhJzEpSa3pizbUWYBPAPJqEtijbbLzg2TPNLxeC6FkBSUX0vfvRBHU1JLSWjiBWxdAbl2o+vs7ilCF6xXsT
# DATA 4ot4zSBK+4sUDcQpyaLkVdSy6W8Xrd/Ndat6rq5VjPg09M7xQdfpG9jbE3j1//hNHVpJA6oTLB5MoWd+Avkgsq0F1R21hUzxU69G
# DATA DdpF0ELWX/ohzUEq3vs0ZNPU+74YtpgvFKBYJ4nPK3oIbxx6r9l34AyhhEt4Jq02eVW879PXkA2Z2v/KDPnSVbx9hMhV80fkaGmS
# DATA QUkkuo4NnB1Sxy8Ln1OmBQbuQLIvGNNM6lBWfFIZC+RuGCniNIGSHseEUB58D9ylOBmYMm9pYBIJplqUqiQvo9+whCJ540o/ioTy
# DATA FHpkx1FMPUQ9HMjI83wMHq0LDR5/vYh45VM7b90IUsFkv+TjYNhsgIyBNDCS6RCq3UvH0YzqkzsHjy0QOuPpTY/5TXVEEAyq8OrC
# DATA xMpDk3cUzqXpuAqxkJjGkxAXjhYhDxx4OprKRIXGpfmVDB/X7/xeZ78ETaTImLYZFiWsMT+JZUCWqsVonIqEphAlh1FC3u0EqWg7
# DATA ZhrbyDD80nQdXT9RPZ+wILM64500NOG0Io3Wx2pyR2njiUmMhVyeO2CkYNkJGV6AWYuVm4crsmxswxVzRSrrHnUwtcCriYTFfwtU
# DATA tOArdbcRdzxplMp5Wk/fhJBLNttyIRcXclmjoOCiLN/8KMvGAMpzpaiQOyqw6inHttaCN47mOOLMTCgsiQkVS+VNOASTPcjnSbhi
# DATA n7UEw/PMVX6efpJ18ENWJfnoy707NJAW+5s++p47XteRs3zWuXy5EIxlOCzKSawcSZf+249hHfK25bSvs6JYHrO4m01mz+2xRpjD
# DATA eo6/cHnUSszIv/eAMbkxEYggB9OlWbX6fnwCOeSlsp1XPb6wQHSKUNWr3ut0f0iDKcAQQEiGhF/FJCyasMFN0xOZPcyx0c7jpWPm
# DATA 34+UoqvWpoIYbUDYDPq44C4j4NWLH4UrelF5a3krYsFMDkBSdSz6cyqkNPvLsORk61zGrMdtq1z+M8tS/i9ITp792oMi5envTr86
# DATA /XxV4bJw558zwUvcX/LOfkbXvqT/fn36lXf2y7Ofn36BJ3Dvl7j9DyKBSbd/ffq7s/8G8UqPPnxGt/1RbnU6li8AZPNSjvsn6gCi
# DATA GetRaJ6c80hQ8WS3vJcuZMIqG/JZt1Ye5A4Mn8HOhCMCU5lGDTFh5Q6HOBmWFka8eX6LiuVrQgMmUhlOwjIP4aTT37SAZaFJrk+9
# DATA Ejjg2BruleGxCrr8VHxCmaB54gNlkjDBKSJiVypoybslRkHK8RpI/6hAuUIwTtRy1xa8cnnL+8ClR4JVjHZ0iYfNAQJsWiDIjFkC
# DATA tN+IhsOojw352LYsO25CrQGub52GlAb9nEi4f0XRcicb3AxL8r3rWela7lQIJ3DpfP1T+Hotb3lxF/+SRGhuyL1ftXffyblf2Lff
# DATA mGsXs8xVQyZz+cz6zXWIXObKiCl5kC8YtpVKAZDsZDYXVzhLMPRAp24U9CJe+JunutXoiaMjLLA8JDNIZR5PdqyWuTHdFs9sPPA4
# DATA IoPE8pco/KVg/Et2lbhENRpNQEwbKP9jGupxhg1rIEraUeeet72uyEoqSyrnwIIsCHEumSIFqaAOUQFY+UzLszApM6qjFlhMeJQ9
# DATA tGACbkSWywTYNsIGp4HpNDCdBua1aGDu7GB2mslcAA/fHLS/DLK/ImDvxDGdOKYTx3TimE4c04ljOnFMJ47pxDGdOKYTx3TimE4c
# DATA 04ljOnFMJ47pxDGdOKYTx3TimE4c04ljOnFMJ47pxDGdOKYTx3TimM+NOKbfqoesuXVJccxu2H2BxDFzK887KWNaUm+1ZqayWM+r
# DATA irULFV6X36XG85JljU6r2l5T4ZDdbPmjRmNSbjS8WmckUmeW8FhRjSwTHquviL5VrbwWJNVW8lptbcprr9fqNIOVvPo+5bXTuqq8
# DATA dq28tjtb86rE7NbmtdHr8K/5vNZrVc8n+72avNY7V2ID7X6nFdRW8tqoXqUNNNpXYgODdjBordpro3uVNtBsXYkNtFudXru3ktdm
# DATA 5+ltwEqOUmu02qNWvXpca32/U5DHpQG137yciB2NpVrEToZlS8Su0aJho7ODiN1g2MyL2DXCxqCaidg1261mu2lE7PqdftjrZyJ2
# DATA 9W6z0/avXcQOe6jKsrqhvWvD0q+z1Oo6jDmz+y+mS1cMutazpdaWBF05ZT6nslsstbUtlqrnhFmiq6syKtaspxmYKKgpV7e5og6H
# DATA mBoWnOQ/df7d6MJFU7IpryPKcGIMjbw6nbKadSp7l1OMkxUDtYi7tglMaK8YL9goNme1wBZsumoxTl/O6cs5fTmnL+f05Zy+nNOX
# DATA c/pyTl/O6cs5fTmnL+f05Yy+HLM3Kik5jnlSob8rX/nwHn29rX8VoTkGmx+/8qY6/jcwJyFxWI+VzFiTrR9G4z1OnZXVhD8zrXxM
# DATA /5ven+M2SVb9oATY1DcWh9HpDmjC7fEJnjWJ3y6mwslYj6bsEYzcmeNBdAftNx+0dwfsv8EH7C/KfvjcHLzPAlvb2RCZ5I1Ps07J
# DATA QxGyAMHyiL5v40J8tuf0X7ATq+ex72SByuvgRiywEFwxMWKRx+EcVsT7SqCHyRCoVqkPpZyYoRZ6f4FoDO9g8I4WEAXrhawNFlis
# DATA 3+A9oMk6/LT3Fl2NQXKv2Q+FJoolGhS7AtltrAmc5UQ5m7oib0D185lynEPviUHgadhc+Ggm0wrFMl1kPdzKpFTocohe2+IXzLr9
# DATA ICZPN1Kn1WXzqybffi8A3aKh6U/CkyDBgXpFKHoSjOVofqAM1BujIKyTwAH0KEiEmEIynz8PPQ+YJPUHizmKZA5BFznKV/Ooa9mo
# DATA NkylJVjFhgcIbMLw8GUQBoZKPUiZpUERawUsT8On1aP5luy9DdWbC2QOo4jJmEWkoQ0JBJgpNX6QKAGDeJwqPUajpsPJJA+9E4xC
# DATA nF+ctt+SyfflNWsq8SU6sW6n4jCyw8hFjFywKkdL5WipLoOON6Lxa6Or+l7EfYBBQqCInjSDDdXYQ4u76oY5EW9CHFiCOyyCA/SY
# DATA hKg5sFRulwfWj5nRyVzIFG4b1fMkgutVAbI7qARL1AmSvSbAxJc4JISXn5Nh/bzJsLmQZbi5PsOSR5XlWjHL1c155tCYbbowrT1+
# DATA 8W2JTO2fW815FWb9PcuzvzbPzctmWQfM6IZ318fczslxloDJtHXJquu12bZyrcxHZ7qZy/NGQeTXFtF4YHk0jBYvri7yu+KGxbsH
# DATA Mz56wwvYei5lhJN59OJTIoodSoo/oodC6HHd94bhCYe0OXA8NxFV8GCtIZI/Spiozvj/aXisNa8MBdgP1biuh0IIrgWQRcf+WQbk
# DATA Fe9vCCkMeN5DI6M1zBLsH2BnkLCuaY1MCWXLQMqdhUokb2bogSkdTTNEBy6ab5qyfYNBuO1dHQh3IHwlUL2CthwOdzh8G6x+fmhj
# DATA lbPT3YBjYOgLNgs85HbIV5leeJy5OkVRWspYTNnVGIJT8HVibxW8DhKfCWUn3KsKIqLPDUUQJV1EIjMjh0E2ca5eWj05eyl3bFDg
# DATA 92AUehZB3nng9JN30U+ecgwVT0g0dfOdEk6WKQQ+bVFO1mFFK/gHFdvnX0E5q40Lykh+uFlCUteriEjez0XuEdImk4EobRKimQqC
# DATA qUl4RDVm4rMchxVJLPrPEHNnxT5LFpnyjXTbdB7RhFlWIHiuXPFeD5JkCVLWeJoPjycBazYyap0nSxUlZlJW7IFMJGOImcdTHSdX
# DATA kwe7k2arP7qLZKtLZg+kePktxTf1q1kU6QJv9uWOGUDj1MxEnkorNDPlCzbzm5ubWXcK1cwm6J8tycheCx4xdEO/gyEWICcQTdaE
# DATA ELte5UgtyXrhAhCmaF56kcTTcXwyXgoldMLMxhhc4YvMUg+1OW/gwwA5MqPiUzXh9qLdWCPmRpkLtuMHW8SMs/FK91iRHlEUyUkI
# DATA LVZyOdOBIgPnltRKYFk/HUQBzQInDFCH4XxJ/nSBOo5U8CrQPVnJjZnJPC+6kHfN9NFSs4RDzvcRZqQcc+MIGBYIIxFce+q+ua2g
# DATA N9aulx6DH+w8BpPBzukWUdcNvSlrb6cPlyvjr9a2kWYFqhGiaQYZo3ASpTPmvvbe4REz4CjBOEiOQCsNZsZpqnXqT+JExlfpKzK4
# DATA DgNIJCMscCX9cn2pnv9h9fs7D6vKdxG+Ar0+ihooRzUItIK16ZKy7o3hMtZgUXAooi18Og7kOGhKpW8dHU0R6pGJqEaYCKwwNThA
# DATA ZzJLmK+eRl1pZs7HVfS9HQr2Qgytb1xoaNW07gAmgyQ4QQfh3QnjaGgtVKvgmr5DoYcwwLZQqhzQ3gvesfEMZjTcWBry9Bfzisch
# DATA P7OWrbYH9JNghjrnI6F6P4WOkD1du24t4aVa9GYFvJ8qQvvNjylmEpj9kLx91E/zEphfnH12+vnpH0+/PPslff4Z9CwhW/lH+vMz
# DATA 6FiefaYvrpPF/Pr0D/T/L06/OvsHlrs8+zsWxfyjSGJy0r+jK79k/cyvWDnTO/vF2d9DQPPsF6yOSWmf/uHsHymJX9DfX9M7KQXc
# DATA 9DP64ff0M93zr/SSL0//dPYrJ5P5QgRKsS0Nw5UaFpXlcdLpgcSi2IX1aHpQ4u9H2OyOKGofknVKqOU44MhVYKYIJuYaeIjC9UcV
# DATA 781HszHgCw2maCzkWgGajB14q37m62PyX9ITkT+noGnHUPWYcdMKmiuNcn0ammyU5i5sLeQ1dRUBXFHcJNOOYnP7A/7qgbRrMQZJ
# DATA 2FUKaEapZAXRQ9nZGOLMbwD9oGU4d+qZu7TdNShn8iopr5ZHE0x1kZoxADU8zUM+otaHHfOxfu/dMEgXavmWamwBUShWV0DL0Vhp
# DATA Ys8p6wx582gcqpB1wvFyAkiDxXhVTnM3k9yMdIp97Vkpau5WDiep6XDBdeACrbV5GTjwUiyn3hgUuHoksBMQuBAOuDkYIHZZqAVb
# DATA bvN561PXocNZKD4XGmFq1i40mSmKb2qG4qxyjhHEGCs9TvsgDdcWLz0b5r9MgE+/DZUhsRwtX5k+DOd9xL13lePMPL6FGChzaeb+
# DATA J4ITBtiXB9YoMNRQfj1JkU/W5PAAL3xT3uJBWcXx0c/TlPeRebyHS7CIDiqSV0JxJR6l1Dp5owSHrQKzjOakN530ppPevBbpzZ18
# DATA zU5ToIuA5pucAlxmBnBVEwAnvemkN530ppPedNKbTnrTSW866U0nvemkN530ppPedNKbTnrTSW866U0nvemkN530ppPedNKbTnrT
# DATA SW866U0nvemkN530ppPefG6kN+vNxqDlX1Z6szVsDzsvkPRmYfF5J/FNSj0it+j1hWasy3XZX4q6YTerWL8hPFT8i9/K6xd2B8Ow
# DATA s1rL0AT066Oa3/y03PGaNc+vebVql//Um+VOwyN8XO7Wy81yu1uu+S3P75bbvldr05d6vjFanU6zG8o78nn2G36WZ3pflueWn2VZ
# DATA lEUtw2jWW+GqlGW769Wa7VGnMy7XqpS99qddymyrXvbph1anXKt1yu1ys1muNboFa6mF/bBW0DzstYJh4K/TPGysK0pDct9XOW5b
# DATA IowNqyh5Gx90+v3eGkXGWser+51PO61yg0pS73pVKlPHq/nVT8vUFvUGlbDmFaQVg7DdaK3NW7PTzvJGCVvV3LUso5pXi6w1+o3W
# DATA JZQauetppUbpxZZSI+Wl391FqTF3BUqNftgJB5ZSY9AatAeZUmN74A8CS6mx1ux36teu1Ii97eVtkIYcrhXjEmxsHtJIxhYlRCmH
# DATA tcKMuNH5tod/CWp4DDeyJLS/tZYY5VeGkztG/X0rf2vnEpwiCIXtmH8Vd/McREPTQwuA50Khqt0vJqwo4a9MFLJQJ02qE/q3Lv/m
# DATA VqsaTSMb2W5+e63Co4BFKrPM+bLlUmsBa72E40apxnONQePJ9VYgleLbzbdzOoWm4VlsYTLkdCCdDqTTgXQ6kE4H0ulAOh1IpwPp
# DATA dCCdDqTTgXQ6kE4Hchigc9+tlUVPUTYdQ/yR0IyWfHygz7ufhCqeyXKPe0ouEhfwhCQFU30LG/32aizJ2J+I9mMuETVXtVKRK+cn
# DATA IySyIE9Wx+nlqL03i8J+qE8j4owc4oc9tEdeBzI7eeNOh7vT4TufDi8e0XIHxd1B8e2828/NAfIH0SPpQiXyT9MllvwjOWRpC9+Y
# DATA I48WaSq6zFgOdeLZh6unnnEUlEdedXZ6iFTkZGYajMML0mcbVksJPXIXp5vjCUKj9jlvx5y9C3M27yhhU8SHzfdhvMRtP6K/Wziz
# DATA ySnORf7wffn4IvBlmzq4IEnka5tJIlVtCkHkazjFOcSxbjiljA8Sm2U8Qu5kKjgPjtP50GWlKc8SBJ7jaCgnmOM5q0Ck7JoQgkIy
# DATA 3jAkOxoDENGEJZaDx1wSrYjyNNyZl62S13eskjc1Jyj5ZF0hrwVj8AowVy9nlzoTXzBnrmUJh2lFvSGiy/Q0aooXSHheB805cs34
# DATA Q12Q0F8kJ/OR2PQqKkb3gwvWy48214v0KGUpiwEjk8xGpkFCc1JvSnNaD+MMC4OCuhULEqAZyMR/gGjYpMKpKJSBkCBlHRH6PMN4
# DATA f7zU4OYZ2sh/3dFG3o8XzGHxk8VRVh+abXqm2afjyRCbRiDTQIPADNMrdAhWM1IyRgOCGuTM+lRx41G8wIm3ivchJgTMrcBMCYLr
# DATA jsbBTw1Rx1Oyz2ZD4QXr5/0t3LN6UJUaovm1N9OXpIbeT+Jj2ACVmWY3R6GRjuVNcmQ0waIPFo77U28xRXH1CAOCYBZEhSzTGMz7
# DATA oIrmxeVn2G8+2LHfsFEr5hZLspYZGSbxAuzjCzBVjAU8JHxGFvF+qGINBnpkAdNyJEMpwzKbiDcQc6HxulgfN0tl+7IwNGQw203C
# DATA 3SR850m4m3F/w2fcGyfTzzVlG+9jMTtaRJWVd7Xcu0MdutjCev8limu21XVkK6W1OVQuBGP+VqQ/W9kXKQbTj7FzSF62nPZ1TtRJ
# DATA 43s/WNlWqSf5q+xy1mP8hUuT8+/jnLIXxCdY64UZxwZknjSB1/GF7CE+Os3u5jnlrXuR6Jx2JLb1zJYqMd8ccDAbqLYAtf/8zT9p
# DATA GMGvHPlCZScI0puH4zFPXZTQhDB6fQ/4M/WOBGUFc1aLGICFjWYso8Wkp5sr8JLRcj6aKDTLgJXnBkeR/CzIj8nIMG0GqZnF+eXx
# DATA nkeQdClq5BLVVhJmhHOGDVCvQIvMUCZdcRIkK5y6+QZlUSMDHFmx6iWk1bKScajNobadUduKvbm1E7d2cgnEthEcXif5Lgs0DRWP
# DATA PpO5o655IT7HwfvsCeG3AQGc8/PstZaVpRPBiowtB7lruTUNWeqny2/R+Mtnv/mKt9efnCd0rx81w5m5YFYY5IBIUTK+lhe6tyXj
# DATA q5Xa5vUXtaHAzqxc2iW35mGT3eyKyW/3KrOrNl7Q7+9q/t95PM+ZxN63z8u2ScRkO7tyTjVXrXzXt2ZbwVezYCa7UnmVS0w+5C0e
# DATA piuklkQULOzeHTkTrPKstifbQbXskow/kUhVzch3KxB7W5J4SvEnwVYspZUNATYr9Q9Ts78Enc+A23clmGqYmlly+GQUjcNsnIjA
# DATA VjvHXp2EKW/NSgf15jAjb2Z6YLXCCYgrG1dk6xtB3YIJ6J1W3kBJ9ZnRQHMHY0i1xh4q1WJC92N7cJYO80n3gym4g2dUgAjnFINk
# DATA xgu9HDmGFDnClSejUAB8NnChZCCa5nGNF7YIdFQ8JWaHEhqi6XQxo6FH8QfnyaVvc72/LOjZEuHiOTrPIWwdrt+wBtcXZz8XvSso
# DATA Z319+q9KmgviXNDi+nxVgetf6LYvIdAl0lqn/2alQ59YYOsPdI8W2frT2a9O/7dR6Tr9nG78kt/1u7P/xgpdOOngnf729IvTfyOj
# DATA CcZOcOuFwP8M7q2tG5AKTGLIu04wTrC9GRzDSq0p6MlpSGL2PhoZp8L6fcK84bJ0oWm3S0o39AidfRT0ME7JbF3YsNlmQHbeCzFD
# DATA 2Ca29RHdZTLkpLZy0D8bGW5abavQKtentSVq30b/ibdkW2+17vxJSs2tb8wb2FVKbAUibKXFFdQCoRTGyWud01xXLq31fkCgEz9T
# DATA rpvVUrVaZa9BFUBDVMV7nxyIQT2sYMGTrlEww1qw3vk/D3qHyKTIUadGhALNFT4iR4CzBUUNrXPNbTNMyXeeZyWedW4BnG6Wc+9X
# DATA 7d61ZtbFvfrLEcy7QY9+1Q59J3++szu/EW8u1pgruh2je5760HVoZOUKzhI/qdJst4tJk+4gVYtmAyya9YDMA+wkLlFBI0j6UKeJ
# DATA qAjjCFpS04F+7TCIxohX9gNoFbG2UL5Y8LaBqegJOTi9wBxN0xmKhBAp9ZBd1bKylJkzIJX3Uf5ZpYm3oo/I5hBeoYt8ppxPm3N8
# DATA Y4oVPp7DLlghahZIADYesGSWwILUnBWnEj1YEnh7hEhZNAjUSfZQgGGYYh9ilI6wjhkgqtEX3RWUKxpiA2J/FE4Cj3e+swrXjH2R
# DATA k9JyUlpOSusapbTO9UE7TXV2hM83Nwu4zCTgCuYATjrLSWc56SwnneWks5x0lpPOctJZTjrLSWc56SwnneWks5x0lpPOctJZTjrL
# DATA SWc56SwnneWks5x0lpPOctJZTjrLSWc56SwnnfXcSGf5jUa1eWnprMawPWy/QNJZuVXnnYSzuGI5L12uOJFmqtZydBStWidf4fVu
# DATA d3ONV+vdxqqQU9dnSSqVlCUu1a52ut3eOnGpuiTSjxKmoFIva1naUnXOJx+Y6+TVpAbderu17vlmc6fnu71uq7fu+U5jl+c7Ya8d
# DATA 1IqVMPEbdc/3W2Uy7GaXzduf1GvNcs2veXytLNfKtVq9XGu0y+22V+vU7KR5w2hBnqsz6Ay662qQ5cIKlt/ueo16jQwer/aqo261
# DATA kJypu5XkupeQwOIupCWwpDdaElj1VqvX9i8jgVUNu2FgSWD5lFA7k8DyB9VBI5PA8jutWqt7/RJYNBMq0+87Tdp9n3xlPm6V8zTi
# DATA 8XSKHh+QM7pPGsMp8KkLrBNIdGhlXSLeYvy4EDKxfMDK3UEB9hso3lFQPHtAe+3iPHDdnE9HCTscJZTVQcQJ1yy2tfKFyC8EyBzR
# DATA syc+CshlTxg3uGbFrijDtTbiow01H2HYJNplgscqO4gbW9Mv/n5OPeVf1EJxOK6Y23qy+Xnjp895zYYp3GZZL2PgO8lxbTPezdP6
# DATA gjGvs8nF+NzJJWfB6Xw5nS+n8+V0vpzOl9P5cjpfTufL6Xw5nS+n8+V0vl4ynS/YgjohHw4ObdWvOZZMuSJQurti6/Ei6YcwELaq
# DATA w2jIIFN1zHvNKgDPfASxgjeTJEYe31DIC92LIA+N0cmRjMnmtXcLYNqaEzCELWFyURL1L2xr5HbYF80xkwh9p6Hi41cY1wg8997K
# DATA jv4Tjl6ma8aC/cMnjNEfZ7nBVsthNKXqUKpmTCOqeB+OreRfx+BD3RUh1RLOMU4COUPFrY639rBHmeaX/CIrf4pQl4YanIR6Lzb4
# DATA 1DvBmUWFPuk3ziCZNdc+Tu2U9Y/0y6vbcAe3IbVPVq67Wcn2H+cyI2RUJg+apFG9CacBkQ9B/YdPDJj/+BWTeAV5o7eaC7dorIIK
# DATA G12j3p4dg7wtN+ra4LNHxfKq4hpj29pfuJzrGm+3ZGgyh9dTQoyXpc72BEP358mYpnx/+7fyFZsB6ev+d74j3+lRqtOPX3mTJR5e
# DATA 2X+8AXkr0E1DYTp/wIh9TxrVUdw7NoVLsSk4FoVvNovCRdntnym7ggnASomErM9icp8HMLd772kabi4pH2RdgNoy2lyQN/TZ/Yx5
# DATA QHKJh7Y9+ID7LW/zwqLQxqdy1SFgwep72VO3kVPNQ8hHYzcS3BslJkWFQL16O7n9c0c28QIcrub/XrFyQp4U46p1E4pcI2tVEy7K
# DATA kvVREinoFk1Zq5GwG8CMYckyPCDMXJYCAZ+AyGyyEA6HJcepS4ZAX4xRGQ8bCrxkKoz2FqcHOA4CRvTxcM7iSknIYXRW4FKCWwz0
# DATA PV4YZL7xafiIY7yKWeNcHaNvxjl5k4IDdw7c7QTuCkw5jjPLcWZdANVthI7XxaX1thA2kWGrubwKIrCZZ8o+N83YeBMk9yqyoCtX
# DATA F/2O3omhGcf1bWBNl0gZLnOwLEewThU5HnNEmwUQsFbM3u07CDEdYkyTTwfqgkLU8q0kfzgsrm77ca3kl+qfkFPUOdpAKa+CavSu
# DATA t/kTm2xegtjcYsbW7KEVBWCfJRtOYo+3kmwRHm4I8IbuYeHOFaHgjWTyJoaVmc6LyyOPKY/QSymMtI7ibGEIzmbSa0qKwuy/BsfB
# DATA AxliFZsZFFZ0GBTdRNUD872dTPNcaMKaFUCkxQ7JKX4scpggPROJpPFSBUJNdwfDlRBw0dMnON3FrpM5p6zwX8UzzQWPSBh50Z8v
# DATA lArTOJrgIm80AmEVSOJY7QLcXanOSsEQsqmIDZOzqYW0Vj50irmlXuE3oUM15zOWcz7t/DcDoWZuxkFUB1F3gqg2FnEA1QHUrcDz
# DATA WZO9vpfrJFM4unk0yUSZHsgyKROgliwVQCmd96amQQTBIo7vcHXR7+gqg5h9NXg5mS00OKJ8YcvZdGn4IHdkcOXsmtyIEhRZAQgd
# DATA BRBQZ6V+HzK/JQaPNdE6deJ4DVKVPQowMP6k1IEUktE/ZuDKXGHqCUjOh5yOyp3suTHD0matIrPxgUV/5HMeV1p3mCHRfmoFMmLn
# DATA ALwjBka5L9qGMNEjdSx5810Wj63IOJqvW1IO0+iIy/4Gf9qCXfPa4LKTwAYsSs18E2zMtTF2V0tnvYQAu66NCwqwP36yWYFdKlYU
# DATA 2DGJC7VGugraL7US+4fYMkolTxapbPdiC5wyd6oi0sUcCMqcegU6wiaMABsovN6CgK5iTI36Fe+NiAlWF0y0602ilGePstcF25VY
# DATA RZQ3gcg17q28MixKDJAgotclSp/tqaXtCxZ0wQr+z3/4w+YazlmjVDRTuiahEP8irhr1o7mRvOdfMvUl5r4lUC1cqvFMn7qfk7Ul
# DATA zOOLw6vzSPD5/SEfCqe5waQXHS2g+6hCvyU93IlUlKg/BgT2mcI3GvBvMmG/ihq9pK1O0t1s9b1gIqYAKuus6sRaMMUBg63s8xVW
# DATA W/BUj8M5JLFkd5N52mMZD4xeLPSxhLSsqHVNwQyIDkHoj7JDoyc1hdqgYDrIsze/v76Q8YnWGeeeSvHpIlyEuv7ewQwOkzaaQGdM
# DATA zCdBxMEcvqCOm4cQgH5DOiSvSYjhpJmhcsKo+iGOFnB9UgVOEULihObyFGR6Q6gokqtEo12J6Zmh/YIV+fYW21NOQuqwuELpzZPg
# DATA mPzmCZVBV+YH6ijBSBFkB2KWCWGYcJAqUECj3HTOwnFIC7hE5ifUkadmZFCj6oRGjZTnkhEoHq1l1Uxcbh4pOveQ5r+ahRvY75nW
# DATA 64e71uuHrMBnLVfhfGPWu9VyWBIeYT+4HBChgqTKZcDbZOz1hvI85VhFhgzD4ZBr2B4Hgl7K5NU0Q+PwjtyjzBmjqaC+CIPtT2Q3
# DATA a6FC8yBB9izaIMFckeohXKt3F+qJHQdb1K4/Goj6oxj8WQHipdSSuiFeioU3W0aPWiK0FfT++fTrs787/eL0f5/+6ezX0L07+xkk
# DATA 8ei/X5/+9uxXIo33u9PPzz47/RJ/T/90+uXZr1cV9ex0WCvvZ6zGh2e/Pvslnjr9ii6y3p5I79HfP3p0yxdn/0DP/fns55DTQw56
# DATA SXhSNtJ7X539gv7+Gj+z4t4fnbTeixCtEUuz9eZlyvkwQi+dyrZgKDb80MRmhPkecIwQwwBMP4wUZH0Dvz/U20mSsB/NFOZKFxiP
# DATA uLdPYibr36qk97rky+pATkzPjtKgdm5aR2+1Ta5PSk9MJ1tJ/EBMSShPijdjJLLWHMOTa1HL5h3VM3XogqpCJox42yScLpye3g5t
# DATA duWSegLreSznoQdRZomb9QhA6NFN8DwPYx9mwxKZa3yiRH20wjnzrIn0Lx86QKNFkwnO6EBMiBrbiBFfyP62yAAXO9Wzktg7vxBO
# DATA Y8/5+af081pS71Lu/SVZgLkR134Nnn0nx34Rv34zbl1MslgDlrTes+w616GkVyyqXhSRkGrAdJMFj5jaLhH5X/GJJRHFksVZWWMV
# DATA JovjcB7P+Jkw5QPtMcGl+SgepLvI5H2AOpRlrGKOqHoRIeCNu1T8SYQNJjGhMuzZEkefmQu9M0gXCYTBAiYYpUrmeH5Jh+2TEP2H
# DATA S7TklhEeHFECRGCFleq0MaTBWOS++ghWaz0zp4bn1PCcGt41quHt4j12mqvsCnZvFLdfBrZfBWp3qnhOFc+p4jlVPKeK51TxnCqe
# DATA U8VzqnhOFc+p4jlVPKeK51TxnCqeU8VzqnhOFc+p4jlVPKeK51TxnCqeU8VzqnhOFc+p4jlVvOdGFa/Z8nv19mVV8YbDbjh4gVTx
# DATA iivPOwnj5VTf6l1LNa5erRvVt1q7ndeNG/Y7XVU3lMGIPKtJop4l0WhUs7bxRW1PDk/53Vx67Ybfr/dXGspv1jzf90d+u3pcazQ+
# DATA Lbe8bq1cqze9rk9/quUOvpS7/pqWW5Xma/qUWrM6arQ+bbe9dq3cIDuoNc5RnTOJrcjE+e21FdCxlPso85Zx1ptZBdRz7/1Wo++3
# DATA 6tWVLNdbVa/WrH1aprI2yFrK7dqk2aC8f1r2u/rKpQtQ8y8hdMe9QgvdSQezhO7ajXq90dhB6G4wbOWF7oJBt9/IhO7arWa31TRC
# DATA d4N2v9qzhO7atXqt0b4BoTt0qfJ2vOGxe7FuLerDfS+kUSAKSpJwYTFvRSquzgtm2XJZPmmFW1aCVLqGVgKRhXi/nda6CPyFnKrH
# DATA sbcqAyf1jFoCW1t0E1ZdzaSB5XkJOZW2SNet3ypQVLRblVlbWzPG8enVr+o2NbgdrOC6oIiTdnPSbk7azUm7OWk3J+3mpN2ctJuT
# DATA dnPSbk7azUm7vWTSbraYmxSbD2zdFSG1AU65vbL/XfnGS44sy6Ukz+J5MJb70aNuvRvMRxWeSe7xxf1bVAM4jkrvUUG0GThmFjO+
# DATA fS/3jtvyjX5MeRSZx29hO95ezU7lIzlMZiVSfGchGX525ciZVhCTKaA50uEOUbtD1OsOUReO+bjj1O449UWPU28hvr2uY9bSCxgH
# DATA g69dVlnNMetnSORxE6oLA3U8W1kGvnp7R/uK0lZ3uykHMDICePVUNjap75lmQV6LYRIxAV1TyTZw7F8WnbDFgteiKrXNxLfiT0HF
# DATA bNwamgGHqv9/9t62x5Hjyvf0a32KnBkYXWWRbCbJ5INa1bqttp5mJLlvd9vau5ZWSJLJYqpJJsUkq7osC5CtO3dmMMYa2B1ggYu7
# DATA O1jsAvtmX2js0bUsW5oX+wWqvsJ8kj3/cyIiI/lUZD13d8jubjKZGRnPceJExP8n+X9KdPXzJr7mgomwX18W4aYV4crm8eVBFZQ2
# DATA jgdHk66cEkn1UKbbq77nOBALMfStGDbtCOajt5L3cF+1qMiIBj27uIf7bOXxMMYAL0xO9IHkd3pQ2UQfwsfwUx7o0PZSMkvGBfZp
# DATA UisdwOs/OPKgpIlKFoOXJ0aReOuFziW1js+NUzNUIXYpCAoQZk5fB9hJYPSokPRxcOZPcE2O0inW3XlKxRJMQ7aILREAnAZnBUZe
# DATA Ru3iJJknazd3bDEAmGzo/dJkGOmO6F2avRxghtRnAAa37w52B6sEIdpZX3M6oOH5OVjsILHOkl1vyTq79Tm3W7eFwl67PBAvmFsL
# DATA wYtG3yAnCcjUn5RFtxX/oM3HSGGKrGWoXruq0DOiwHEZ2NQFBaSLJqcuUZNaDk/dTAlxrv4hq22aAotIvz5BWtWwzqrtmYI07+nR
# DATA E6FZKnAqzU9lWyzCPKt7lJN0CT1slJgNlX2GCkYf0kgZSghMalLeQFHo5Df5BmOUzEtwc5wfstirRDmiLNYxfsdM1GKeA1JURc9o
# DATA Gk8KrMzOsdGq7DkLTSve2/gANkgRFFkBOIKxJtoPsDC3PtaPAF1RseZtSlFXR/wNLXHVpdktYkNJ4Nwr8JSv4B1hs6yoOqHHmCb7
# DATA EVSsSp5lVCesLDr0GFSgqC+roqtfuBjjF0jAxu6TnKXpLM1llmZunHIeU+cxPc1AvX5hSolBqpQVJ0kyZJU6bhCZPOVgIE1lqUhi
# DATA SdXzgjgrCjIYQXcOzQjr00wFY8+KJ6t3ql3xMuJ2FLA32UpQ6o7SJtVyI4eJnm/M2E24gMMBNjCIQLaDgm0CBROLyzatVt1p/NxM
# DATA d9FfVt+vVTo5V9Xn1XdrGc+8+XHzMWJZ/m3JcfFf8eurUS66MATl8pNRRJ3JmF2LRRxZ1JYh1jf8wNu3VzIqtTJdUG7EDyJFIKMp
# DATA CLbKDY4KZLdj72+b6kUPX6cYLxEy9pCkWPOQUx0p9xAwtg7DtC9aqtpCp0uDQXoRHJwryb/HhwnnX5fGqXE+96rlfO7VmlbuPeKF
# DATA GiSb+1qVSVAsBdB5ynKUIo0pd4lfeBABX4TNup46hCtCpReQW7k2uH2GBaszzGrQkmdvUZ9KsXtzwlPZsUxgsnyrzNW6aiOw8m0K
# DATA U4qXydhwikezKYYciJYO8hMrHjEY1kM1j2ZXioJnJmEH2NE4uAF5V98i7+6jCkxEViJbH8xl31y1q1bKc9lX4Kk0m6j7UhQpzVNF
# DATA KRXEPmmN2I/enYSH2MqrlwZYbzZbGjhPntl9+JZZ9t7q/MpGA4XwS56E2rrWmfQmcyqEGwF0n9ALD8jmMGY6WbhPqOENFNqpy6rD
# DATA w6TLJD+vj3Vg76EIBTPTClfM8olZlUlpoKdcZ01etOiLyDZ7MNu6plVWZ1w2MErGGcdA3kDTefgIV5XXZeT5TaphXZ1XoVet854h
# DATA qqjYFsguBJouKUeM2G6Mkee6lnj7s1jxvZgbq7w3bDbylvObivB6XhwSGcarF08hMWtzvP7v429Ofn383fHXYGx94x3/6/Hvjr85
# DATA /u/HXzN66+tFYNf/Tj/9y/H3YGyd/D1u8QTJdfxvx3+in749+dXJPxYQDoVJYX1Hv/3RO/k7/FSkO76h33/Nb/rm+Dt689cnXzAe
# DATA DMguRQD7NX39IwVIPzlm17PgUsmgfugyhzYPSPqQNIYPlJqkxgVOZp0pq99Lh0IZFk0FvniA6V88FBektFu4UHs4fQ4OABRK+Clw
# DATA GHkjKm/37CiN/CQcrMV4vYGV8W54ZGLqOF62r0V1EFcN8lpSKpdH8lK1MFsyeqSq5SCmeE6O5u+X2qhvfidXSS8S5gWXoYqJaOHL
# DATA zvxIx8sBvTYrugtnej2KMtBBxoKYAJKquyxD5eCS81L0NtgLJDLCDFUwp4jh+TnC15L3dtzVs2Pq3WR6Lc4pldIFstfplXG1PbPY
# DATA yq4L7XV6Khzay5kDF28OaNrX2ayAF2K15aosgMswADYa/7cc/q9m9JeKuZALFvTrhjWqy+CALSQfUFOsDaXMeV+fsgLXQKhecRLm
# DATA 0/nOVG2N4C0QLBIShxPzJh0Up1wWnFCcynWwERnsMft64Q/CBpwUrrdoEg4KypKjAS3uzlB8UZeLEcbahGoIryF3M8wTR1ibAmbH
# DATA CMwDClRcHnBOURuHayYeFSmLGcTukXUxjUeRdlTx8hlCxzI0zJaC2Cz0YrFDDAjKUcIcJcxRwi6PErbhkLPRHGhT0/lqpwFnmQVc
# DATA xCTAkcIcKcyRwhwpzJHCHCnMkcIcKcyRwhwpzJHCHCnMkcIcKcyRwhwpzJHCHCnMkcIcKcyRwhwpzJHCHCnMkcIcKcyRwhwp7MaQ
# DATA wmrtapd/PhMprNELeu1niBS2sPS8ESrMzhc/8Kp+sx/UW3O0qTr1js1oGW2q2pQc4jKSMqixIqWQsnw/p9QzX3YV3y68ei7/zTtz
# DATA oQct/xJDb9WzwGutXOCSqixwv1q3IWC5wFu9Zrvdmw+8HrQuPPQc6K0mLDaBlPn1DPQWNHMBREEYNqsLzYIe93y/eVALBpWm5zdO
# DATA IZCtrhONMwDIuLFpAJm02xyALAhb9Q0AZLkrAJAF3U6vnAHI6p0gapYNgKzT61S6kQUgC2qdVuvSAWS6ga6FT5X8QFPIcveb0VEv
# DATA EASb0MbyQWjeWNaP65xacGRaj7axKLPkmU2XBUp1ZYFUbMdDpbRkTdhngyj35pxHQSwDPMfzF+NN8gOyE2BSLfFIVoxHUjJlfpll
# DATA yUJfsPCCyh0916Le28/skrnoN9meW8ZFa7VaeRoaVplXU8py5VaYK4s11k7+xjnfg3EfOgyZw5A5DJnDkDkMmcOQOQyZw5A5DJnD
# DATA kDkMmcOQvWAYMtQFCqU7iAoRLxN198oFdrrzpzGZ3VG69/OPCnCoHkR7bMEW0NE+wE97qJJ3TIXm02WwjiY7u5/FvR15aPczHTS1
# DATA UJgg4agTlUZkoe4W1avu2MHfYVVnfXBjR6K3ewddwYe3HmfH2LqCE/vcmuNgH6F+v5Qijn2seS/ST09RUlnJgybGkx3VW0GfWNJP
# DATA CRh1X94bq9376Y9g2N2h9CHwV+m33c/46b3xHT6TQXGiH/+Cr1E8lqYml2CT9XdMht+RWocJPTf6rIZRnr+p9J0p7xUSTp/8McrP
# DATA 3mMcksqfv5xQ9JngQfkRJ5J9Ysvf+Xz165j01oniwc4OJbWINO/eZtMWkDeVJRQTSrKpF9SQOPUlduPufpZVGOuyxN2+jzLO5uJl
# DATA NUjFErkqOaTGgt3PsgxD0aE4Y8rG+FVFzmNJN6QzfvllfXNpPCPT5DMV81fkTpyyo/sKHBGaWH+AU3f//sU/qTONwObFL/u71MVQ
# DATA JBaCL/q7a8LG8Ug77Ic4LsnLH4uhf57Vhc9VHeHJpG6Ti1VZPXAnV/vvSD3bwwxWVz3rhkIlKOdb1GQ2EilhIfRxdeBWRhdeW2fg
# DATA Zm1ePTXBGdLTnuLytbsLq+ZnOTDXz6xrEg+hspq1B5UoREUnycwBl0SLz6DEA5oPmT5V10DzmIwVu7lIU7CH8Yimi8sCxUoaPRTN
# DATA ZZJjxjidiTPqTDh9iedfX2JbksxN0J3glZWcv349TuY9HIIHkQPiq/rgdLiPV02TYTKhmdlapsxNFK14do5wXwZpZlFj46JRM8tE
# DATA TM7ImvFyS0RSpXmF7a5f1tLAgtk0cmL0MnULBDylnmQiH7bQ+xOyygriehIte0TeWN6ympeMMYsEXE9YD/3ZZMpSX7F675hG/pHo
# DATA JyRK6sOI2K8R+jhNefQ5OqKfazjOhHIm1IYm1Fz/6kS7nGiXNfyuNL5ugpjX67MYTK28bJWR8npLdKHspoSRZxwlaGiH/SQ3QglC
# DATA QA9gJe8eRGxQdKypE8pcWMHHoifUHMNB3IPiDUS34XwQCalRFHU1ZmxbfoqJqAI+KDltSKsXlihpOXjKJvCUYSJFx3r36vM6IMqE
# DATA 3WgigS+fV9+N3T7Czb7Pn1bfqc0dxRfiz88COsXOvS1V8pswHFfr5GdlkWNZsFdPi+PzrCgb2TB+TZLZfj9rDJ8w7J0lPDQuaTYi
# DATA 45G1qLIN02jPB0nM2lYdNg89fYIeVuOMxebGLN8LY5PisB9NL4IycI78C7bLvx9H6ROPne0WWgDauAruZNLLknHiCk+ZZ2ibDofh
# DATA 4AnllZYP5PBw22wATDejGr1oxGXA4m04BeF1ZxMtrkuD1MUwLbJmuC2cobI+37JWLfn2Oo3xsu+PmTqz2NQ+ZVtRnYuilUKGWD0a
# DATA gWUhecnSdLKYkCp6V5ROS97fMBAj6vRH8aezyCgoUiWlCR1YCdM+ph39kGsi8nWqKu4F5GbWTW2bl6fUQd3rSU5+QHWHVRC1VLPB
# DATA kJpMojRyFWILVaFGDRKeLNzOE0hBzpmyKvdCll1UyL9BpCaZnO1KQ86Ievfyw/B1teD6di349XDAdoSaKkQ2iwbGAWdIOhtjAkYJ
# DATA DCftIzU36IjOoux0Lnm8UoPcZTnyiWK7Ua71oggiiphqkUURpeOoEzMRVtQvJ0esZ2gm4aPo8CJy0B77tq2A5fVZmA2lCraCyjUx
# DATA FzUFl6ZdQ+7a0NkrUo+ZhnVCUHkoow7JwIapjh0UXp8sQtQvZBmrgLLwIVVq6EAeYKuY2mNzY6Eqz5FrIwvC+TWcX2NDv0a+pjm3
# DATA hnNrnHFNaKUL5NI0ylWVzdFfYYpTNTfejWtnZazzbjCTcSXHnjd68zIHdn+rk4v6mpn08q4Ge+Q0V/Ssl3MpOx+JnSH0Len1xDQI
# DATA u2IX5BwSvKuFfmYbyfQ6O2p7yq7yi+gWPuIN/XiFREo9bXpG/d3M86tyfBPDwISMezJe+MwdLg7Dp3JHWc7JRWM+mrfad8KbZDgl
# DATA VpluHFX1tImq/m6iWjk1qn5z46jKth9Elj+dFjd9exY7c8XEr7Yser4Vvcqa2KlVQePPknMBPP0Db+8271MckoktN7L5MRnefVWk
# DATA FbIsxLEQuw5ml3J1bkyD+1SO496WILKKbHwzVvswl1Y4cMQkoslg1zK1cwr//4ls046eoNLEvIdR0oB0ZMpwGNLwDtjOmB4lAw0z
# DATA MEUFymaxGkip6IRqsiWUVLP310JaYkhOBkWGWfKOLXpLFzzMRGii8KIUvG78i1/EGFLYvTKapRDkT4/I9k2GaeZFtWPWjwbjUxaO
# DATA 50o1Wzy2/arZMrDkv+zZoscf4ENW4mcKTLZySaOMplb1ERuWS+zFsMot1uFsQjYxmXQ27fC/Mbzwa9AG8wzCk9/g70Xa4X89/op5
# DATA hH86/v74997Jfz758vi7429P/gs9+T19UtxCZhyCWCiBc8geAxG/Akbx5Au64Xcn/0APfYvbvj/+VwpHP/n74++BS/yGMYgUpGMe
# DATA PgszDFO9sokFV3gQT5Cj9ExB+Su5w9FIDBZOMnRniTBZRA+oFIVGAMPKEDyoJ9VGzziOOjQbXwc3fKi3MdAAwGg1hza0JhO6wK4a
# DATA brhQKpeHNlR1RN8GzoYm7vAvC/dj+4rV4T5KempPy4WjDTkCObBhnHJld1jDzYrtwrGGbzwdD9DLhNoZMky6s0EI8noyZc2ekvcB
# DATA +n7uu7J9Xrz4hY3x9KzZ/0RxmA25p0xlGxRcKMk01GtZ4UjQMQtAw9Or4GqrZb5lXRfO8PQ0OJyhG+nPMdJrbuFZBvgXw1N4ZYP7
# DATA xY/tGw3tW47sVzOwS7WcywOLWXhdLecy4IRzqcQKAEhAivMXd6zE6nOO8wkKxaWpoHKgrelN1CmKhzdfy7ZiLdENK2nEXtH5fNuQ
# DATA SGi8rFns0mnS4RVHHo81Ko75cVxLujTXHqUm+tFsknjhkPFvPORHZDbEnRhL4zmbIGcBRE9xsBiBdyN4o9SOarVWSNYDFed7UZgi
# DATA QmzbdaZwxYiRyF4dodTJ2roq6vbsSOqXoxU6WqGjFV4WrXDDoWajqc2mlvFV2vhnMfEvwsJ3rELHKnSsQscqdKxCxyp0rELHKnSs
# DATA QscqdKxCxyp0rELHKnSsQscqdKxCxyp0rELHKnSsQscqdKxCxyp0rELHKnSsQscqvDGswsCv1YLOGVmFUbfnR41niFU4t/C8Nakw
# DATA 8L2qXz4otlqf+o1iteE1Avq7Xw0qn9ZaXsWrV7xq46DVyuVSx29XO715jB2FVV+KsastkA3lpJ8A/Fp5gF9Q9ecIfrVmVtZybC0j
# DATA +EXNKOwsghMtPmAzyAVfqbbywbeqK0M3ycyFXisHa0IPzhS6XSJN36vVGge11pC61mKtdVBrbZzT/iKMsOF7gd/o14NgLpRO0Gm3
# DATA O0tRlNtjB6XdaOygNEELO1jvBs1G91TsYNhr9+o57GCX/u5WLOxgtx40AoMdbHc6tXbNwg5WglqzeunYQbNNDcL/+xvN19dw+8S+
# DATA 9RbsIm2Oz73NDJRq6vVWRN1NHBYkfksBhoFaiass0PqwsLjwgjm3u2006gLJz7vJ3PN82AFeXf7YYbJ1unEOBdp0QqaIkZsP6m44
# DATA b6hY2MB8ZO3NBXpEV8te5WXeXllMySetAt8n/6X+2DPu9cTBuWwtzOfJGrNlbZLZnnDAQQccdMBBBxx0wEEHHHTAQQccdMBBBxx0
# DATA wEEHHHzBgIM2302SLV4MIaXxUXFEf/dHzfLLlXKBZpbqp0Muwl2ZsmnM1xtySIYPuqGRvcy/gkvXGSLgyPv//jevVca3bhSNSx/S
# DATA fyPQ1ijcu3vl1z689QFrqfM5Ol6oQSD0owRR4ikPRVjCModvEBevfYR7mY4XtlOEuGuewid+1zv2UTZJnRelU/iRo1e8f//1/4vI
# DATA LKR9p1opvyxXWdwTXQOC1CgzhxBzZ7tPO9vtznQ/72e6tyWF3YSz3nMutvWYsHfRNMwTJe89VHtb22UpHOxaT4c/O0cjL4MCNn+Y
# DATA /aIZYIuSAGclgOX9tfqs/rtM7ZKKIK/pRUbX5sdwPYZeN6Ef0kM+o/0ATkhULZYC6ofxpOQ9iqfsftKC71IBRbh8Npbjyapwc8f3
# DATA w0zKaAzRxqTHZ5Ez0Zw5hZuFcn4SwVQOjdwObKKrV7q5plOwVgtyxpAzhuaNoYUe1YneONGb08yomyGG80DqKxMtuonBX3yStI0i
# DATA zkOj3UDNMN4fKfKX0lBT+MgJDQsdiFv0cLMoSaQh8Ktwj2o8Dm/IZ/kO0aGBG3Jga7cs0UzZGPz1GKoz8I9lSjY2D4Z9F6La4XBf
# DATA m+G+KCnQJ1FJn3KrWQ37YrejyELzx9X38vZc7lke86dnAd5l5cWW3JVHa/hJOleFuHIfrYJKV2wrAa48PkxErCmZQTAmhByLQFaG
# DATA aClaIhE1PGQvlMgyiXlI49oBvMi/gDzLZJhXLxKVIrL9kmy8CyEIQ7UjFI36HhvK+sypNBo1O1gu7LwoAG0W3sQmyRJockxLOWBs
# DATA wIIyZww9YAlCn49/deaSe7hxyT2UA+Zipeuiexe2CDrCkNkAVBz7Sv07ZdJXNGZ1HMUSyqPDUHws6SNq31QEMkm9p/mM8BiqfVHc
# DATA mw6iqQILTFRc0nEyPX+R5VJ2dWWW9SZbltlP1tHKVL8kZfYTCBAhH9sJRcgGRLE0kV5H0YJm+8LIotylThwXkx5ZI4an1YsORXNK
# DATA D25TkYTHnbK4wyV9yPQ3Zq6YRsel356lR+cvrXyanoHien/j4no/BLidFzOor894VGlftPRNY6Bebx/+8CfRkVj77RAKWl4/GUrD
# DATA wuRgxKGxRt3Io4KagBYGVA54VeyA78VPBR/H0ISsMOeF385faPmUXVmhZaPwlmX2eHWZ6fFc9YqiHIhrWXmJPwL78DEMUBNKhRU4
# DATA EEcMyyN31DjB3jjvHpdvj/Fd1AlBhAzjnlieODbljWd8eI7FE0ZAu1xAv5fF/eaXSGXTEnk/Usp1GD6m6idFuJTzQZEeYKQ5ibUh
# DATA Qn2Jx8e70AKORJBQwICq1XD/xjNrBACzm4eyONVGCkpX9O8uoM0sJuRMxXS1hLlzYUxeBD+bFYRztDlH27yjza5SzsfmfGxnXGxc
# DATA 6ZO7JMFpmZLLTA8jICo3bEzjYrtGqMElkedyniy99wT2Pm+yxvJTk/fN8ExY/X4K6CwLxXRX1qWMGnca6qy+IYftUHvLDLiL5wVq
# DATA 195OZ3gq4E4CyAB36rsFuFuKjfPlsgbHlTeG3MluHrgL8UEYY0JBhkox59WcA1E9kHkPdQgLPrtGmbFf2NbuHWIhk/cXNcqrvXy+
# DATA z488jp6iJ+paT9Evax6r8WNv091H9jO18ho34UpEnTZNsZuWLLXpswups113h30KxfuELM9RdFSyJZ+VrrN0AnAIHSaezy0tnChY
# DATA nN6wNqZpkjLdsepMnQXFCdMrHrgpaOOOF4cG9y3isVfufq2uzS9W2848BlxSgVUrZa53VgunPmqm4ZdqT24nX1OhN61k2CkUrcJe
# DATA IAv/qXR9I4rjQKaKrJo9nk0AepeF7SRl/VRLIHsDiNxzYjxnCDnqRaLOJOxNLYTce/pa8eRvj78/+dXJrwGRO/79Ijrun5fi3+jL
# DATA 1/TUlydfnPwKlz3652u6+Dv++yuA4+jKt8dfnfydQcJ9c/y1UkiHwtcY2qk0ZDtM3I039dkyDz1TZ7y/Dg9C741uLGexRPRe7Svh
# DATA 2W9vEkejLnUg/O0wmQy6xvqH53s2Ft8pXAniOhscMV03gUtbKKLsNMgWKFTPg6eip9TQumsRcq9DQIO1Jjz+W3gSjiOXzQhMp3DV
# DATA HLnlRXN5MLk+RYfJBRmcmuurvn4aTO5+KJLglwGU481XZDvSvzQmiOsKozkajAPKbVZ0Fw6UkzwL2cwZoXOTeZWZTmnDRk2mhtJB
# DATA keWiKwov8NHwhn6Xre39WUiNYhpR3/bjOH1SgPVDT99/8FMvHUeKlIHj75Q2pQozYxsIrsXpBrS55XV0tYmztA3eFOzc8sQ49Jyz
# DATA Hi7JetBYujMbDS+EC/HqDIZLshc2Mhe2tBauzliQSrosM4yhcDMb2mVQ7KxsAGgOi8TdaAwOFZkyZqA2OcSz+RXZ0kmGwxm6ayzg
# DATA vYMZRIcdFiwpklK+dCJ7xJ9E7KAQ7x8yLFWb7WmkpyLj6714wqdo03Rjwh1AWqnyzWqYGGXIAVmEE/FzqF97NFeO+YAD7wh6L/mE
# DATA RjSPk9ehDEx605L3UMdbDigoWNi8E3jBbpGzAhpBZjQtmGSG/IAuDqSD+5TJcUe8x5z2kbhreC9nNGKODk7Io3UBRKaqBOWqY945
# DATA 5p1j3l0i827D0etMB7vWmeVXPtO4CI/qWecZDoDnAHgOgOcAeA6A5wB4DoDnAHgOgOcAeA6A5wB4DoDnAHgOgOcAeA6A5wB4DoDn
# DATA AHgOgOcAeA6A5wB4DoDnAHgOgOcAeDcGgFfxq91q5ewAvOozBcBbtgK9EQXP4sVVMhydnEbL8r0xp1AaNHPZVQtajSCaI6tVKlQA
# DATA tTVkNevVrTO/ullpV+rVs7+6Uj/zq6vNRrvWPfurq9Uzv7peaVVrjbO/ula+trKuNa6trIPatZV13b+2ss6161bzKjM81663e/V5
# DATA MzzXrrd79XkzPNeut3v1uRtX+drKOteur7asc+36ass6166vtqztdl0J6leZ4Xa73vLV581wu11v+erzZrjdrrd89bkbV/naytpu
# DATA 11dc1na7vuKyttv1FZe13a6rfu1KTYXWmV993gy32/WWrz5vhtvtestXn7txla+trO12fcVlbbfrKy5ru11fSVnbrodK2as2Kv2g
# DATA Xj5oBG/T17zTodGuB7XO0sdqtQY/Vq0vPlaDo6OxjTmmJiAWXN6v54L0m9VqZTEmQTnwKkHQr5SH1cAr9yvludxoB1HQbixFsjfP
# DATA RFOvZjR18edYNPVmOYyCep6m7reqfiXI0dTn+OqgqbejVqeX0dSDSr1eaxuaethq98JyRlOv+UGnUr50mjo7g4tt3qRvPJ2y2K6x
# DATA 6Jm3tSkOa/uZeSC6WYpbtuymN2o0eIMmtmcyE31xt2MdflZ5DR8E22xbRt3alrES6G6Fup61LsWlnJaBWXbRNYKPJfTDbnL4Sot+
# DATA xJ+yp0rx8xK9aggX2Iol2MpCcOvzMAvQU1tN9f41WbYyv46X7D5Qa726hpllALUXNPN0F+ZOFOSXt8urYet2Sa1xhy+ra+zkZr+6
# DATA g6o7qLqDqjuouoOqO6i6g6o7qLqDqjuouoOqO6j6CwZVzyxGpd2ws2vsO0q191C0PzLhjztCrOIum23lwRHjykVUpDhMutGeoCvo
# DATA omyzRaPOronIRBE2yF4lCOoBX8UsT2TT0j3NRuepsUKcq9/QKDUgHRGDC2IKYba9pgQeDxVsJPulLi9Ipl2EzIWJL6jm3DZKKQ3V
# DATA 0U65UK/twjjCQZWd2z//UP33yt5f/QX+nXAwH93eL1C5Wpx2LltvEU4PVYG9zw7CUTwYhK9UCuPBjKb96SvVAiTjXgk+/zlHhaex
# DATA Ji4faTz9o9n+fpTKuMgCZN7De++9YrDxnSge7OANL89nz49KfpNp8m/Frwu0/nWW/8l0eOdCkQBEAIcm+QhC8+PHsUDl/VJFB4nO
# DATA WbFEMCqI4AU09UTokF+o6gw08aaQ55uSuaxrkCgJQbJFAek5EzINWbr62jpzijM47q2wZD8zEw1IpM3J09LTWSXfvYORBY6rOY0c
# DATA iH2oBEDJxZa84RjLQPCXhbxAh9Opczp12+jUzYm5OMU6p1i3RPNnNcvipijZeeMJ2ilraOXjZKTs7uUl3fZnkMaFMNMq7TYFthiB
# DATA Nxt3YhU05nesxqrFqphGOy9Jl0drLcjRmfv6lbsPMDRR16IjLt5wLTf1Mxm3lWJaRr6CDZwwoR4YQKBusIxTZBX9KQvUS3AptHw9
# DATA GfP1VPcOxGKhNaXU5oDY8qwnGecJZSuKcwRtfEpKDONacwj5yF/S4+hETwFRE1kv9FTmYRqpVin1cbp/rOwiltvLlG7V0KjT/8gY
# DATA Up42pKBYB7yPKBXTfFioJyqHYtaxKHk/w8i58EinP4NusdYfU+ZKyeNJQ26gFTywAFDFU1vIUYUzi4KMSyj0Sc+NPpYxKzEizKBi
# DATA epU5S5Cuy5F7qouXHFG9OjcWkxvTZKzYBlxXkgmryUH9LJ2NMUJjyzH0nKmudaKu1f9PwycCV4BVyPYMJl/jI1WoenAJD8OjzKKS
# DATA AUhiD1+19zhiR6aOG4NdQ8sUYxCxPeRw3Yqn65LN78fbPkko09oYDEOuczRv0Al/Fx4Uz7LttSog06DyeoFCQ2XRLooSFrbGXHIs
# DATA JRd2qQuPDdlGCcrpBIgMnYY/6QlGJiinWTcM6AyzVmZMNabaaVNOZQP1OYPkiL2+85A1UQZ7/gXOslHHGajOQN3GQHXm6Itjjq40
# DATA M2+4sLK9wL+IMBvk7FRpMfT3tM8DEmwVZaFmj7Bej0Jh3VT55WdLTfQ0oIO1lUNwc7xF5u6r1EHPt1R9HC23yatZntvkpY6ahQP+
# DATA tqy9LB4Tk9bfSeCWkjcejTo6Okp96e5PFk6ZsQefbJ4VQt7Ws/yF0zUHAdMbabRW9uvKZuxr5WnOH22MscG2XLxZWWVaHph5HbOx
# DATA ZUsaBicN9rBH9XTBYL7yBmbeHLUcfHP4ivm68PosRs1f1NuWSrFA7DqV8DFSLy5QRCYRmS5hm6xuBfiYa+84/SpNQROA+9W7j4YC
# DATA /KbcNDRkbm6s5RsqIvJBftbCMuCgvo+jZDygFvoBr3sgL7L5B6uZKeKiyCTndMLzhuM0RMXVoDdjLc4jpTnKqvR0dNXkzxj7mD3o
# DATA 8lTMNJlhYCeEzDgZS4JZiuqqVGmvidiDCRmRnen6iN3n9QYvhcV/pKOnLspMmi1wL0RV4jxCTh5OWDU7ORzRlI1+ioeQQ9eVdWls
# DATA 7stkbzE2L6BIseMmOyv+rFb8fJVzfmbnZz63Ab9yunB5fmbDE5/ncRis2o3EfF0Ff1mv/NIPbzwdy74dXgUnUyZKZqn2tZ7CM86C
# DATA Mf2edckAfJunAZj9jYHGxuj/gLtBRCwPMNY3ZIxlM02Y5wqrVXb8phz3qxnEah1epnn8cfW9KHU229hvv4ZRvJgyXks3qcM3Rkwo
# DATA w3znrfj1UxHTVjD5PNAXTTxrpxVLsAVnmlf9FfSPoioXsCeE2itlwvpIm8ct7LS+kvGmT4tuddPY8kaOrAMbUsdAfcdcHLE7x0aN
# DATA T7t5zrh8N7G756VkMellGjuqGzCp39CoZO4gJhGvWWjP9LMLqDZrBdIBD8LZiOZDWBBIp3lGtUl/F3AaNrt4jcCiDKFnn4DMDIS0
# DATA 9DIl7x4uH8Rk79iLZGwJRU87ajXDk/UIddShp6iZ2OARCsDmKMWGNZ518IxNjCheq1CG0iSMFb0JLOlwLD31XHlmDhTVO2abSHIZ
# DATA a7lHDJJnkYucFbvk0RyOaQmHiVfY5kFMzLTqJpHgo9TMzwMn6hCVjDKDkaGdqcL7mFHodE728zZrsoDZszTuwMsTJxYy+/i/nXx5
# DATA /IeTfwTV+vhPJ785/u74q5PfemBn0w//evzNyW8X6dn/dPz98Z/pvr8//u7kt3T38R/o4X+je3918puCR5++pyd/f/z9ya9B0UbQ
# DATA QtL+Ff39zfE3zNH+gh75F7oFJO0/enQXeN2/oWC/oWC/wtPHv6No/ZGfpCB+R39/Byz3yReOrn3zJ4TUiSXDqAiynCCyNHeK+6oO
# DATA NVOA8Aa8DMyr5Q/UCBFqm7YgSDB2TpEZNx5EihemaFfU+0001J7ZYJnRupai/RAPUR8UOXR2br6XdQ9XDc+2SuTyiNmqVqXWTI8v
# DATA cMVM5+9uR2HWXb9OX7gytiMa6y8SlU3hMrs61iOZ2lqxMKl7QVnZGxTahZOy7/cT6NSHgJjTmDrS9itlMLudFFGSexMqt4U94OLz
# DATA JYuFOqmDaHAHce3zNimy71LbSxWm0hvqzSnb1L/VFkzWmq6LfX1q5B322g3r5xzWNd56u9H8xfDcXuFIfpED+Ubj+FbD+JWM4lIT
# DATA TdKz3b7X2lQuA1Bt0ijbQ1cljztv5fHhci7ITkpKwz5LZYTTvqShh42QfVmyldVnmp6HQqad9I+m/WFWYNZeyFDnhkIWYyjehEj9
# DATA fuKZ6Ap4VzOXOTajxJNWsxzOW/Lu8Y8s0J0KmZgVnWUJS/WqCCidJmOytvqKgjsN28gwOWAn1kOWKgPIpvzqxKnoU+gs7cAZ4fjS
# DATA ji/t+NKXyJfeaEjZaL6yoeF7Nbb7WUz3C7DcHUjagaQdSNqBpB1I2oGkHUjagaQdSNqBpB1I2oGkHUjagaQdSNqBpB1I2oGkHUja
# DATA gaQdSNqBpB1I2oGkHUjagaQdSNqBpG8MSLpWqYZBcEaQdK/aK/eCZwgkbVacN6JH2/kBF2sQ9OvlykG1Wn6bvv9iPh+joLUEb9X0
# DATA /GatH9TqB03grZr5xzp+t9H15x8b+rXAq9Cj1XLRb3iVKn3wqs1ireZV6f/0W6PY9GpVD/Asv1ht8rUKbg+8asur+rgbl8tey6s1
# DATA ixXffivvhMyzrardIKyXl7GtltSNAPFpHPiVeUBbu972251lodQWYHw2Ja2aRwZLuBbAq55V32qeZB6FQaO9EMNKpX7+GFb8ahbD
# DATA oHrBMWy1LiCGzXoWw0b9YmNYbVTOH8MqN4lLKuUaNZJzx7BWrVxeKQd+8/wxDMrB5ZVy0PIvIIaN5gWX8jYgPRmENEhPxjMLpNeq
# DATA BX61lQfpzWPz+Eo4D9LrdVtRkIH06mEQNZoGpNdptLs0RzcgvRZZx9XmpYP0ePtncZ11X6rO8ek+tx5aZNHlXEJ+Mz/r0ZnANhZc
# DATA tpT32PS4U6x0o/3dXMhzhL63IhrX47AgcZ93flfZ9S1L3gznm1+/VyHzZG3TNbWSNt/Zn1u1ko5gPL3xKGe5G8cCjhhoXzg2hhW3
# DATA XAKqLXNAsx/OCk95wRbxfKo25UsDhWF5JRpYXlm+HWrhFSXEmmxWa5ZPJqpuDHYJk1UcdFqroXtZCRfsMlkzi1isbSq5VjVSzu71
# DATA hcNTAdT6ldOorKC2m486CKCDADoIoIMAOgiggwA6CKCDADoIoIMAOgiggwC+YBBA1AU1Udxj67QQ4tBnARK+kwLLsJXvSH7w6bA9
# DATA qS1x93/aw49F1JY7HIiIR+yp4U19pbj9vFyoFGqFOvWRcW++h1S37e7qx83dd/h1piLujAox+G8j3e3tqSesXm/3zmhtLgEgp0es
# DATA LH7qPTJKPt27+1S/QXoyuqLs3KeqO6P/QK+z5xhjHB3b2f0sl5N3+BCwthU5Q3fnUjXau0sJ4uOXMEZ53o7mx+fgkISSnPxUmD8K
# DATA mnslBcHbZXMuPw398JY674eOIquVezTqsoSsnDKm+igMvIdy6BhJGFMHy5g7k7ApW7xA7v2FevuuWP7Ly+aUlEyT/f1BLiWFmNo5
# DATA apEkiQP9Ob5/ZIpAARWTPa6V2vZPO9B5RHJ3C/u5n96iSQRV7ISGrIgyZtQ5kkLj19Dbyq/5zfIr1Wr5zn5pn+6Fsfgz3HCPjfod
# DATA nFooqABlGzou7+q7o6fjZATBtnDwMByOHyf5Z8v+4rMvl8p1RIgSMqIi2tlHYPqL3A0lvXjEK5u4kz1QO/IpGe8sC7FBxSQF+EAy
# DATA kwUTAXfcwYeXfWY2Jj2vyUXKide//LB5h+vinjWRQUkXqmWswAkAEm6UhOva52pOwsr4GsGoq8NnWd2/o6rG57oN8BR4iu1GXIT3
# DATA 7u8dxiOaWJX4VDnXy6fTX/5SXTyM2k/iqf2T9Bb3d6d9Gqe9NyYTrt1yJN0ap5E+ziKpB7/8JeaD9+5ThMLDMKbZH2cf+ukhxskl
# DATA lXnLVpSMrUYk/aM0lDuf82zfzhMpI4lz3rxYPL4uokeiwAPpQznF3Y68iKZpum1Sv2Omsku6Oj4fFw9oWpfr9FBk5jEZ8natWFKg
# DATA qhSWBIk1fnrEBGU9x1n7mrR6CUZ8auZQrdOycVo2y7Rs8getnaiNE7XZVNRmpQD5ZYndvIF1Fx5doTYximzZFi18c30CalehMi6m
# DATA AF1+jA/eDoojvT2MR7NpdJqOtX7WdE7mgpFcVqrh85LQsjdEaUJX1klY62O+FG0+rgvF+CN0WZzfCQtnUOnwAlpfVpq4OCkAuT+f
# DATA MWY9ycoJ8yObpbxkLXnDU6Ay35nPCO3BybLC3JolnR/059St17/L3/xdfj6b8WBlq3dVNn9XJfcufrC61buqm7+rmnsXP1jb6l21
# DATA zd9VW5Bavxts9a5g83cFuXfxg/Wt3lXf/F313Lv4wcZW72ps/q7Ggv773aZ5l9ZXMW14pbq6PX19DsTU9VAhSBetRGSNNtT3PRG0
# DATA Eo7O0FROOjAZITF7ADaZJ+lDSC1Ncl2ehOAXvGrBC3g4aoCiFY1YSNXDDgIOWoDCQ0MCsyJGA9Vy/6mH/pVhBpbsl/G2Z6pSNExh
# DATA 3qAVwTAIIkyxGrfXA9tAyvzZFxNy0FY3dVo/dXIzpedzprQtiPXaZUF5c1e2z+syEJ6W/OYFcztt8dKlsM6VOFnWEOSTh6alChcF
# DATA MuNrsLI3QBz1GREL3FDe3Mt2DmrjSryWer4sJ3Yod2gyDRVNqCQZQ+ueUmgNJyxyBccoGUN4mswqsq+Yf8prLyLWOpZpPG/tgg4j
# DATA 5um8q6mAB1RBZcqNPKGnQooH9I4D7EQUKtA+2GQsP0kvZ0YOdPm0GPr2uQizjzUj57Rjr1Iy/XospVy1dMaSM5aWGUu5rsq5mV94
# DATA N/NKI+v6NdV1zafqHLKs9BE8ACO6jzcjZRrr4wmaJmSA5xrZ/ozmx+xqnkRKA3tB3puai1EAt5TBEzXF5zo051jOWQ2LIurmPhpX
# DATA dTPmEYlK1+grY9hMej0vPEjiLq9+jpI4ZZf4RGtqS3eQgcezhGlFt5L3iIZor0ehiYh6yuukcpQYg+9A4pLy/kUEcmS0wKlnmbVT
# DATA avSzqRhuLCMH5ndXE+EQ45L3ntLZ9oZxZ5KM++yAUfi4KOywWx7PUw5Atxrd13JPfObuCdnWGCk1eJ0pj6KpmBFpJv08SLCRZQqa
# DATA r2zAG4cMNbS6PQ3QK3n3kJkUdDweK/A2gmCX3B0PC9u4yujtUO6yy9zDGQn0xSPkjka/S7o5Vd4hvY1Xxtck7/0Qdo1wi/cTozqP
# DATA q2xuUUnALJYC1th5KnWp5NNkmEwmyaHS95bqz6vkumi46nuSiSPs60xmHWjAMAZdfFfZId4sbcJwN9B0KioMfIqyvC49b7I8P3vG
# DATA sMCzAMgZkEXHU5AI1qJYoEoRPsEgNeUhrE8mg21YUpvEpIFNvVRMQ7q9hxPqaApmHJTqAByiYALwoicRw+dR8ygbh1JITJ4my3If
# DATA VXkAEj1FZjbCwIw1pWSczidS7KnTSEGvSz3nlSvER3JUcmE27xFGtHmwyW2ktXrdonYcY5hb6VVe50TOL5SYUliTeZlfmV95ztf6
# DATA 8lr6RZqVaXwX+xpeLpFGk7GwhFnAjehi38YLJg+5ZE1lnaLTsTphtJSLfSsvnWDf9+qGmX/h7dngnL7453f2kyEu6W3dJJmkNt/y
# DATA n4+/P/lbAClP/pG5k79iwuUXJ789/u8gSh5/c/z1IuDyn5lgCTzlF97xt/iHYZbfHn9z8rceoy+/OPl7+vOlEC5VwPQixlp+R4F/
# DATA ffxnTa9kMCbd9i0ol1+f/AP99keHsLz587ZHMtOaJDCS2BTGolEy2+9PmZEjMtNqeB3EU6hryCliMxGbjbTtQqYURr2Q4a0y4LMF
# DATA k8rMDRgUmIUhn0Fdy698xDsuqC+MB94nZDGyEeVIltkcTvcCV42xXFowlwe05HqZWvNHXU0FeZS/GZXV3PpA1VwMbxdJsyRjlYUU
# DATA 1Bqm7DWhJjF2JMsNSuvCQZb31NaqATWPo+JhOHiSkZrIrAZvB/gflSzYup0Qx41olJ1Ank3hdcIuRggDjRpFERn5WICnennEcwNF
# DATA QcL5+fECyfKUmrfaLFnWnK6LaHlKIhzP0o3x5xnjNczyrEP7C+GavbJh/XJG9Y0G9W3G9CsY0qVeLskBM6BfY/u5DMLlkqR6NA+l
# DATA T8yeC9UyqSQXsSzwOmeIbI87GGeRYk7usijzxmf18CQRUKD0TW2sm3N8Q47bKIfa2wRumXN0I0oqGUb7k93d2OrnHdIcG2vAonyQ
# DATA ChXQ+2mamVAy8pPlhl3ePYpZDENA0ITxiNeWDO0S1k4sL1CeYRQaL2Tds9CQyrfajWiMHMZkNhz2I45F6LFpwhvsepGjXTrapaNd
# DATA XiLtcpMhZqMpzUY28VWb92ex7s9t3DvkpUNeOuSlQ1465KVDXjrkpUNeOuSlQ1465KVDXjrkpUNeOuSlQ1465KVDXjrkpUNeOuSl
# DATA Q1465KVDXjrkpUNeOuSlQ17eGORlpVYLg/pZkZfNqNXuPUPIyyUrz9vCL2sVr1ave5Rvnl8tD/xy4PmN8ru1RtNrNAeVZsWrNue4
# DATA lnRvexGHOfRbVa9CGR34xSb93fJa9WItKPp+sULhB794r+ZT2M1gUK8W/XLDazY8v9IoBnRLrVil17eKlaBYbcyVSRA12t1FPmCV
# DATA ot341A/KxaDsVZq+V57Wqk2vfNBovl2r5sOod5rdRmUxjGbNC2rlT4uVcqPYpEhVakWf8oJiFCCmxWbjFLKmidwCR89vyus68QSz
# DATA pQ4Xf50j4XW4aH2puRMBFebi2w2atVrtDLQ8rr+alidNwaLltetBVPU3oOXVu1GOlhc1ukGrndHygl4dtrWh5VXbtWYlo+U1GzXf
# DATA jy6dlsfVvrjeMGDv/pxvmooKZy8/twLQtkGOnSaJXsS5qXxd9P/hD7XwO6etISw3dlbB36xYnk7hsyF78uB2kL3aImQvC2YLyJ52
# DATA QK7MIzunVYYqjJ2qf7bHqMJ2GhsDZhBbsY1Aj91qgau8mn2X5WvBzqo15sQpOWGIdg4+5+BzDj7n4HMOPufgcw4+5+BzDj7n4HMO
# DATA Pufgcy8QfI7ThtMIRW3zUBpfWzegMYJIcojlhpb2p56hj6E3GOzd3Rks8J1Uind1R/YaBfP0I5nW/NzDh92XB/lKxjV/t/RJEo8o
# DATA gA/pP/Ch7hjz8sNb+th5FpfS9Cny9cNbP144ka4CeBmfNSnqvtmhoEPV4CfNVnIK4e5g9ZqD1e5A9QtyoHpbvfDrPWjNfsnMlbaI
# DATA IxrktDD3k6SLs8Ue+wnNMVsmSSCQNTrb130++1k4o8h/X7BW+7KD5Bet2r78XP5S/fYNjslnflqjHx6JQB1KW8tOqsphNGYeRxSF
# DATA NBlGEILho7VS1fgEvHK/MZFFdAPz58uzk+MFyCCTrZk1dp4zQs8UHuCk14NjWh9oFt1DBC5VjV8xf/h8GxHxhWoiB3LDzDq5HrGa
# DATA 6zjNap53BpUzqJao0WUVygnWOMGas9pRK+21yxGy4T5dNwOypES7gjUw+sk02Z+E474lKn5tumkXALCkcfnHSobGGr221CwWYwCB
# DATA XKBgsRr79WA+DMecOdaYv0z59kJUiz9geW/pG6k2QiEFPd8lCBe/CVudXzTyoqeUj146unD5YBYtfmeUzgbhVNTLj1TyDpHQMXXi
# DATA PY/6u8HgMmSLZ6ypNNXcmRlrgM+1hot9byDK05D47noiQq/HORr+LvZdTH98EE1SlmLCShXz7UUWhtlGxTAmA342pgYZXbAadSPr
# DATA ROcsaCrOEDxYYYCIwX3BEtFzrMlsWiZB5h2T9JDWCvKGR8b8kN7G4CgzAKStqG6WgzJFeUwO7PqjmtBRpj4lA5qcOEpXSEt1AFjU
# DATA ulKWLhVUgVhcynsEge9o5DF4ZdShgtLyUz1FPaC8LxiFrET1zlrSFAtPR1oriWdEk1m7DZF8LhdmEqOaJAPGF8s4IBpHkxmEvDyd
# DATA aUbHS7k3I3mBWewOlW7qZqjH52f6YRkUbgLiJiALE5C8hemmIG4Kkp+CrJxYXLeWpuJ1MNOiH44ZNhxihmGLY6eR0t3TUpBzYpGM
# DATA 2tHqkAp9FMlkxtJ5nNoCkBgrB4fgJ80EFzIv8SgtdkZNmfouKoWDaInS46Zqm5za8d03eWkzi3f7KJsdMXe5PYsHXaPFpyLDjsZF
# DATA t7E6PGoB6DV6W1b7GViFT8rCUhaQ/jGDZ5srrCLQZ1YM92yyOCu7V2jotpKSh4Cr95otBLBK1edXZWOEerl1h+lZ7adeTbiHzQw/
# DATA rMFjjKVmo+5j2zJRjtz522mCqg4zvMWfVt/ZGcTDNkcUH1bfRx1zgk1ZdOcb8jG797ak7e4cplzbmrIab5uaGFHWGJq50sVmYGn2
# DATA 6ox0ZjmHk66ZnvLmB5moqnzM58McmIt3UpvuQHYWyMR2xrfXvCdDk4z5eJtMhXJk9e7DmFlN3YhhQtRaq+IlGCbpdHCk4Jf4CVai
# DATA kWLntRrhdcWjqQyBkchhYpdk2k+Unmgo0HMtHstA8ZGRmqWWy9Ni7d5WUpgeLDNlHaqDWlebgfUtMvADmhMP2HcfTzo0XcyyEHNU
# DATA 6hiA4rI7OjXLgaeEuoVP1BYd6snu8yoB28a8txJm+zBp4xHq/SKp01QUT1JZNFMUMC6Li8guq5VsmV+ttfllmpxk2E8g+UntYj8y
# DATA WQVvAt+TzyOD4JKMLHkf0JhZ8FglLyYj7Ej5nxREjLpzocTJbhVxh2nOPA0bjHGLuheRVabj2TKjGmszSvVikk1vw48j5nw8smoV
# DATA v5oqxCHFMmVHTDgZqNVT7ZuBEwHb4EJo1cpKF0+z8TO8f/tHmb8wwhIg9uQLORfAMe7zuB1CUpfRFXzTtbbJYIs2+S5AdOjTqN0V
# DATA KdFFgVyZ2mZfpuYm1DqVkdbKWxSmR1jc00Q4eoRsfpEe5vwUWyQFxsuakV9nBfMrm9ewdxMqYhojB9ERuwmyOjagXzILR3l3xeFH
# DATA s1tqguyJy4w1ZAj18Oyw0ouoalFUrC2oA+NETqLqKFkr4oICjXASd5bmW34glr119kBsrkg23H0/0bvgtPI0m2BqdxqcIqokFSVa
# DATA 53fpNIbY8+KAyFhi42gKNK+NEvu/BCTmHf/h+CuPsV6gf/355L8cf3X85+NvFjFi/8/x18ffFo//BADYya8BIPs34MJOfkXX//X4
# DATA O/r7d/T398e/P/7eO/lSQkfQ3wA69tXxn05+c/ztyZf072/xJrDI6M0UxlcUwlcaTPbn468cTewZoECPZOUH+3g6SqU+o0CPo2TM
# DATA /EYGrPPQTm1PDMRuAuVz9jZioLFc0koMl+9CH50Jq/MbqAeJRUKencdrqWJvwVxidvvoyOHEbB+K6giumiaWL5DLxYjFI2sN9w1d
# DATA S/Uviyyx0RSHAE0fi68y0kWTi+SJhVNBFPTDlIZTWLBk6Sa9nsOJbVpqF84Uux8OOlh1jGQB7CgDVIdD3mnPSyADXifxephKeMyF
# DATA Y7k/s8oBku5wGPHkF2MJryPGv4iYvuF142i6BCN2aqVbbZ3k2tL1McROTYHjiLnR/SJGd80T23pQfyEWRa5qQL/g8XzjxZCtRvMr
# DATA GsylRtp5kG23uv6mcxkoMTut4hhWOzj6CT2HxYd8QpECE0tdWFgkWpP0d8BgH4xToSpx0qZh+kTtVUEE4hFOjuEYn8qSzVBiABjJ
# DATA UH0AXpeCNXUzspNUGxnWO9omAHwqwUY72ARY24rJQFhiF8yguxBPl9kDyhpg8BHsAKxepU8oMBOPGM5xrk1UvwbYpY09ZLPpJJYy
# DATA S0adaDJKHUfMccQcR+ySOWIbjTQbnsDY0Di+MiP/bL7HCzDxHU3M0cQcTczRxBxNzNHEHE3M0cQcTczRxBxNzNHEHE3M0cQcTczR
# DATA xBxNzNHEHE3M0cQcTczRxBxNzNHEHE3M0cQcTczRxG4OTawTVBZJV5vSxHq9WtR8hmhi9rLzthgxP6h61Vbj02K1XPQpfxrVoh/U
# DATA B8UasFr+p75fLQaeX6t4frniNSrFhoe7cIffBAYsn3XdXqvV6C0QxgD4qpVbXoXeUWt4tVaxRRcqXrOOIAMvAMbL8xF2C6+rtvLB
# DATA BvVmt9lbAuaqli0wV6UVGDCXX87Xh3atUYuWBBDUrACqFtmruVglasvIYJXGts9b+VKtNrwq5UMl8JpF+sv3h5WaT3nkIXPLnMWr
# DATA E2KXIt1ZC4J+0GjOkc7MAwuks/oZOGXcMgynjBuZxSmjetRohBtwysJeNccp61W6jU7d4pS16r1GxinrNju1di3jlFWa9Wq9cemc
# DATA snE0PZVShvFF37cB5stylFXZTVZq8vIYhrTdRRKYCVljznIz3VrwQy+gP5WAnY45NJfkqISgIryZU02lyjjWKma6O/f2So19gezG
# DATA m7NtxPO0BuGl01XIxW/NEJ67TbvAHLLLIbscssshuxyyyyG7HLLLIbscssshuxyyyyG7XjBkl7I4LA5XNzxK994Lp/1Sb5DQxAZm
# DATA 34e3cBiLUv8jmDS31TU+H4WL8pWmWTBUqdWw9fnhrXtjmuA9hYsyGhxRbryMoF+mXOnNRC6Mj4f1LJ0rddaKV5FAygJSSx/mCtXh
# DATA LGiQIUg5dhPyIW0cUDFnsETvz1G23LHjbY8du+PGz+tx47PgtW7AMWR232l/13rKlghYmXgvPaq8hK91Uw4vP1Nn+C4DuJU/bn3B
# DATA pK25ynBWxJblSM0OkauczrAgkGcUAXmlusLZ1a/efZMn+Kwrp3XouPpAKHSk9ObkIKypPochPdFODnHaOdqfDSDfp2XnhpATTXpQ
# DATA w+/OJlxBw8lQS9+rM/H8bh2Be2Rbx2T88rZZHQVNCaPs6WGRtM1anFP4iTzenCKWCZZaB5w26NlxW8CJynaEF3fJJptN2kZ48gU5
# DATA 6mmF4ewqZ1etEWuzK5fTdXG6LtsaVGtwW5ej9/I3o+QQ3b8oDrTDfdFYg+SGGtj8q5cTuwC6Fq9AqB0g+lpOG54n+nT1pyPoLURK
# DATA hsW4xbydJ/u7cySgEa8DZaAdFYTppvT3HA6JEk1dMvRkhjHL25ZL6LOpZ5EtOWIcYS9n9uMKOXvxQwDoYwu2jLHFlQb7nVPjq5/P
# DATA +lV9IYNwNcvL4mzHGNt17CiviTB7SpjSBHd1pmODjDolrupRE1X9PYcLWxtPf00s5whKan0JrVU5XUSNnKu6RUlCpbr7quw1VfFU
# DATA a4y2lm92SXqX+EBSQOOvYrbeliDOR4GymE1W+7aFj5Q+vUK8hGj2Rh/wDbie7AbMDZq1UqKnsai48HCHHke7oD6dUS8ErfJ0tr8f
# DATA sQcawAhemVAdRDIBxgJQJVaVxijMgY4AqBhoGpcw0Ng3rtodBFTIlJ+xP56KBnowUAgO9w0jFgpUME5TGcm7cY+lU6aiP8TKzp7a
# DATA yhuZ+IgcPaSJOBpL1IkySSKWVYanEZHxwjHVOQxwm7KdnhNjNzeCOXPXmbsrzd0F08ZZvM7iXW3C3hCFw/usvgfN4h4GmXjEMmbL
# DATA +U6aL5tJAU6iYcyIjsIq1b03hSm4MNywsNn+LO4CZ5gNjBQatdfuDABCHt7mTeA8NGFB4NDcR+O6YZpq3xMP9T9lTgDGs0lCQ0c4
# DATA 1WMu2+FDauAzmFDKDgj3J5HGVy4OmUr/kELq0lBtkgNX1cLAydKAEJdhz1HEmnBeOEWFpgjfsantmgwZPeXtUXhHDKgB5fqKGYFI
# DATA vCUHvL9JMTg1P3esGV7YyCmgkKfRpBNjv2MOgioZzgXDon2WUKHykpW8t8DZ4m6UvWkM7erD5uK7GGACYiXcde9GU+5nORkwbcLp
# DATA nL8NB9dMZD0+3AD2ybo03tNylKa/14n8ALM2zd5RfT9UJguiuafBRHgE649U0IO0wHSM1FA7tdElZtL7CAw95RFMMLXRkkeWCQ9J
# DATA bVjaUTfuhFKCCp+JrFyo6RbmLHpKY97gaF0q3+cjxcb8YnyJTuc93umpDonMJgV4kllhfKiLn6ePipQTA36izNcRlPiU+KfFSOMk
# DATA 5ZUqS96jKHrClBC4ZZnngbzkW1W10IqVOb4M+0+FGwK1RTiItaM4THlSG+6PkjROF8gcbIidpvP9OKGOifMz64K41WxNimafth6D
# DATA LoQTbbm5VWOAe5ud2JdAhn4P1Vfvg6HmGqLqiv67nqZcAiX6fs5ZjjZL5S102UsgRb8bT3lWNqFuC0KQAoVUzBruOUVg8hJg0Q8G
# DATA 8k50kJzarHHxNKt7CaDoe9QB6RaPXqpr9HW5SOEtmnQvmJ38vM/fLC4OPTVNbSzOfwUE5/i7469Ofn383ck/Hn/tnXwBRA19/Zou
# DATA f3Py20Uyzj8z6uZfGGqTv/v4j0zJ8einXx3/7vjrk39QofzP4OLQte9P/hZP0Kt+S7/8mV74R+/k73KkHQum49A4zwBZmMFsRrtW
# DATA GFnw/ALpUZBtqMIF7nG3dQgo96GyqPYjVgx+Aoez4ISnmpXIkFEeRMEQ3B+sJ+C8G4U9fovD3+TmmNzer5p+YxXG5aFvJGlZt8h1
# DATA p8fzsPlbMXKYG3mqN+kfTfvDi8Td8CZbmvb0UeO7PCMAco+3YuJ2h705tcQunHeDSW7SxhyT65n2WGOniJoOc/8yCCdDtTSVTT7j
# DATA VFzRC3uoRT+dbVuZS1BpUS+GaR2ZLnBwL+Bv1te/1cZH1o6uC3uzPuaOeOMG7S0GbQ222W6sfjF8wVczTl/kML3RKL35IH35Y7RU
# DATA P5NoMyBfXVu4DFKNSY8QktP5hOj9F9kmBrYn+slQw2CsMpGZLg1oGOzCLieUKeiGSJEqxnInmU2ETZGNrzrhcpSdXoK84uA349ao
# DATA KX5uDA6Nc12P3mbcTunG7mwQ6S2RvIQFr6KXjqNOHKUFE/+MXawcrYNYXK8RdbZhL5oe5VyBKh2M02VMNKOAO5KofIIcoMYBahyg
# DATA 5uIBNacPHBvNOTaxX6/G/j6L+X1e69vBaByMxsFoHIzGwWgcjMbBaByMxsFoHIzGwWgcjMbBaByMxsFoHIzGwWgcjMbBaByMxsFo
# DATA HIzGwWgcjMbBaByMxsFoHIzm5sBoqrWo2j0rjMbvBc8UjMYsN29LoqlWml61Vu4zfqZS8/xa9e1qUMlnR6fXLAeL/JMaJaBaa/zM
# DATA r1Tn+Se1oFNrLuOfcCnlg6m2Wl6lVvmPfqviVSpl+tPwWv6nftD0mp7fqHh+4NO7ql6lVf204teLfpXKEMScWtGv0y1F+kY31egm
# DATA nx6o/cdKix6teFUKodr81IcXuebV6J5qPZeuWtRs1cuLgBiJUJFM+KLvN4d+jfIFL6qXgeeZS2un1W2FnWVpVegZKsWYzA/FrqmV
# DATA g4xdU2uVrQpcky9HS2pztxPVO70zsGO4Iht2DLcJix1TqzTCoHoqO6bd6/bqOXYMxafZaVvsmGq9xQEJO4Y6iVYYWeyYIGhXa5fO
# DATA jhlQKzgVHgOn0efZrYbyYnFcVOoWHXvs3KvQv80f2uZ2g82HLMjTkTQ2b4Y328ne4mWxMK6r0pL1U7KwPCxVenX5kwvNUxaNAcrw
# DATA KGp6/xy5Rop4LsUUJiwjL5A/xjUqyW7CuLL9Ob61xqOCaFCG+fRH/astTLZeeUBcSavZoCzzWZefYy/NiJUBOaiNg9o4qI2D2jio
# DATA jYPaOKiNg9o4qI2D2jiojYPavGBQG20QammfW7uvrRvNGH6je30+daEeK6APXNq1eiplVqXauxvr3muPTeLdO2jnH966n6l54bCK
# DATA JecyohxWmi6YvuaZNebkgzs37M4NWydf3Olhd3r4tNPDK7UmL+VU8euouVCaywI3J4uvVX/iAvTSoTWHNx9G0RM+4Sht9oxac9nY
# DATA cnFqc1E0UKrcbVkloQzR6oPK0X0JsnP6vLECt42pVLsTaM95NEeKBkeXoDn3zgiHmqfSw6ZKKRv2ci8TqL4E8bnH7PpSaSQTRPXm
# DATA VCdo7ChC/bp7CbpzD+UoMXyAZMqpJBu4wKWUK2vPvY+z1qERoEPLkxEOJguZl9gLNZtEF6w+pzwwRjo+02TMKQNkh1t1QsypWcow
# DATA dAHTXA9iSdRnovAiAQ8J1bnD+twblTJ1ze7kSGd0hmoIB4fgFg4jlpDHLVioIkNjMCh578Y90xwKwD0MFtuiUlEdISoTr08/TiIs
# DATA WA2O5EnuXg7DVKKjiUJKrZbroKi8o7HBmyva1TSpwBL7gQqAWgdFU+pLH77BiToRD51MerRHQ8oqyQCdK/q4P3WTI5x8520GNJ6w
# DATA FACN1PMSP3Mj1cMIxwHVKW6ZtModMu6cLhv/jJ88dshJZ79n9ruz2J87i31bpOQ16gDxYr5ZiF7PkXwzZvlzBUeB6PnI4728ayCS
# DATA VywfdOPlNC6DD5mJHF00HNKWgzorGdLapKCnTQ9xrMpUB5n4sXCKEp6qzBUkdjVIKardjSA2vj6Rh0EDwBY6DW285w1mw3iUzGiK
# DATA aGyiEVXyBCI242gwgLQ7xtC+Ulwn+2tU8n7SFrl9Mkyw6RpaSn0ySRXmgHk2+u12NN6CgcZ3cWJ0LN6HXURBUOyo8lKtscwuNvn4
# DATA /EjE2xCOUmiphylLqEsL0RrPQ0hYT9a9n93QXu7db0kLSsm8THkpuuS9l6RTbf+JuBCzf3Ss7yCDpH2BvQTlG+qvYRtA2J66Earq
# DATA LBsyH5PnXSTG6hmcreZsNXtkcM7WF9fZupo5eZ0Sju/xYqWuz0qAjY9eW1BKSOsxHOEA2m3SfjLnTYHdCAyYZCeadhyWvAeZGCBO
# DATA 4YhKm0H7cBmy0yC09APZp8m+g17c8VKa7neMZ6XNW8kyzUDRXNxQA5JTLI6PrPHLWh9iMgonE80T4sMleA+8PkuMRHXGcZF2qda5
# DATA UUn5k/KTKU+W/jEDIpornOPAjkQcjjyt3E/JYGClYCkB0iyeczWRz6/KlgD1cusO01HaT72acIeZue+w+owRczDQS6Mx/KGJsubm
# DATA bye7gVtVcrj6nn02exiZxZ9W39lmO401sidipeg7b0uqsnyQ8Vh7C2UF2vbzYWhY4ypcazNans9w0jVOeF7wF3e8ykErB+ZAUrwz
# DATA 2LR+WUrnKjSZcU7cMwmYj7Hk5ZgNtvsQcYwnEDJFvc/MVthrRaXJWRCJ0SJmZlqDlIaxYdKN2I8/hT0Lw09bcIJSsp2JcEAaqc6I
# DATA hYa0kT31fkEDbsn2r27oS/XMNjm2NPJJMVmjJcwAeMVyNzciesZyus7bslsVT1b5tiyhR6tLSFdjKaRHY/bB5kuImjF3JOJxB/YF
# DATA Wpl9sn/EDRp6UteV1W+xA80aCJ6XVRCRWk2gPoopB0oXOxiVlXL+srFTcPML5sGmBfMgnAxYVDYcDHXBPEp6DGMd0ajGmqmHmOTR
# DATA CLqfn5uVvHsHSYyZMeW9cesXbNc3l8qY+hdMzrpqlojp4bnLw474lZVH1vduWR5/vbo8dC8u5fHXZLAsdGSzTmc2YDVZLAKqk4Sq
# DATA cejJqmLpUS/FKwk4j01DRsl7m1rXUYGKkMyQJB6IyvGQe7FkOBT5ZzIuhsISo59i5KBZLz5/QWUpuvnF9HDTYno4a7fn+7PXWcRa
# DATA 9WbR6JPkKOvBtBhXyfsgpulud0Yd/b4sRRn5ZL0qlFl4YGpTXnXCmdDxzl0WdrRvfif25qad2OvxpMs7BkZwAFHjGFmNpy+K1/3Z
# DATA MO4WsVDIEuOqPHjUSdmwh7TQFJb5B6HmUmfr/DZvDyVsejsKiYwntW0CWshwD527nBYTdKbSytt/so3Rtv/MFcn7u+8nesOh1uAW
# DATA k18sbl76Z6hlSDMWZIcuZbVwejlMtGfa45Wx0NJ+EuVQaP/H8b+cfHn8u5PfgFUGjBl9/tXx18f/evwd/f07xqP90WPY2TfHfzr5
# DATA zSIY7b8yRu2r4z/Rs7/36C8O8PibAoV4/Af6xugz+t/3x1+bl9gkNbrpz8df45PiqP0rqGh4v7z3++N/O/lHR0V7BqDcZpsDb3lN
# DATA pocau2rI3BAvFvJqgWdGvM0qgomnWQCAhsKdwDIy1AEInAEd6Bh0A0V0pXo8mfKeMTzXkyUs4xSAp2MtOQ3K8mgKYuc7fJrt6+Mu
# DATA 4qrpafMFcnkINRotwkGynyG+eIchv3yew327F2fd9Jvx1MJ3XBxDDaa0OreBGprICM7Z4PBpp5fWhfPT3hMMuNcm4wI7umje36dx
# DATA x0wvC9rIShMchkJGwpBFMtHdqT2tmN8o0vhTqKREWefEOl8FsqlkOXISsWeRCbP6mMCQikjwGhispgtstfX1crURM9fKrguwtj76
# DATA DrDmxv8LHv81hO0Mw/4Lsbx3NUP+hY/4Gw34W4z3lz/cS0XMJ92M8jer+VwGty2fcB4kOUMMdMykun2EkApyhnEyk1dJXKcCdEqH
# DATA IRa+zNKbJ/1SO0rh0oomWJrkRNNAnR1bUNHrxj3DdqNkH3mKZLIhs22izDXeVoMjK2RQsF8i6jzB2KTQZFzHhHvFp4Z5J5DQ5uKU
# DATA 91ClU6Fx8dJslE7FVEC+ZJbDHUUxAz1rOqMQhuFo1sPniW0kKM8r/ARs00yOisnIIdscss0h2y4R2bbB6LLRRGcTk/gK7fqzmPXn
# DATA teoduM2B2xy4zYHbHLjNgdscuM2B2xy4zYHbHLjNgdscuM2B2xy4zYHbHLjNgdscuM2B2xy4zYHbHLjNgdscuM2B2xy4zYHbbgy4
# DATA zQ+qnWr5rOC2oFePes8QuC2/5rwtvY1sVa9aa35aD4rVutesFv1qZUD/VCpeM/D8Mv1S9fwKfaoXK9VBveUFda9V9iqNT6s1uupV
# DATA A69Wedv3W58Wm8Vqw6v4xWAuS6NWr9Jtz0HP/EatXq0tg561FkuuUvZq5aAfNCoH1frb9DX/AhNWnsJWoRRU6oHX8It+c1isNbxa
# DATA 02uUi36DvtS8Wt2rN+nLxhHzqwsxC3xA4hqfFqtUqEXkRf09CgCxHVTpQo4Wxzs58y+Leo36CsydqsCdeMIn7J5Kpa9k6De/wSA5
# DATA VjWo51uACZYCgGHjydNlZK0nDzeb+Wrf6/F33f+yHCqLv1abVG8ojC2xcdyMNDZOWqSFjYuCZi0I8tg4uqlWqeewcXMgOcHGtbqt
# DATA DBtX69SDoJFh47qdTruXYeNa3WqrHF06Ng7t73RsXFUbBWIS6GdW8OOQzDn/YvBDr0Z/qvSnHvzQDmKOF/fOkKYS0wK2AiO+3vus
# DATA 2EFf7Zjb06SgXL4z78wTd0+heXBY4FWyFStiKhqAV40/23SpoFSz8sKrTvLBeHo/Rc4gMfMl7KrWLj7t5cwz7VQmVeiPH2iTn31F
# DATA 8ZQsrE4OZKd92NQvVxbwc+XVfDmT+wU7B9aYIqckkK0Ex5FzHDnHkXMcOceRcxw5x5FzHDnHkXMcOceRcxy5F4wjpyyOfAcQjyj8
# DATA Pdh7H96SNkcJf1m+QxGGs4FNzA9vPQ4nUKHlRzy5Gc3rZb5A1eJNbKbb8XdfptzoDEsf0n+je9Yp8Td+mj+Gxw+/F077JZ6h73A4
# DATA P/JLAULIjvctOTSeKd9Cist0+xo1lx1bcYeo3SHqTQ5R20eb3Flqd5Z6jV7y9Z6xlqPBBX3Wd8lJ64fmXKDUkUJeWc0c6pUDq0qQ
# DATA hc8Sw44+VDrMcpI3YpX97PDkODzCZFoOT0JrZWSdnNxYA/lNUT1uCyOqCwIVXh2aDh0dgdM93kT3uBOms1DJpuHT6jvRpVLW4tYP
# DATA 5OPqe6mD7SYJZ/RP5OOzoICc5cWWIoj3V4sg6lwVEUQyyiZHXegQhaODMM0UEHFykpoXFMQ7CbtNZuMxzj1jowEOo3kTkYVMgeeQ
# DATA w+zsBaOmFpU8atUxjg7P6ejweNidHBW8KEyPuKGcX/dwLg1XJlFp1b+LUww1NVnpVMN2mMxgRmZl05mlfaq5EYvk4gy6HKEORa6a
# DATA zZzMiIBVCbtEMAwoqD64d+giMmVqpefAx8NnqB/wl7Y18+Rc6tRZAp6Bgvlg44J5SFW9CLfKETTALeVQPthcoBIZR9x6uNnoBsIg
# DATA GRQc9UdoOFo3FOcIoVgFxfBozLYhMtxS0xDBAaxtyfgWD/rJjKVHz6/vmkvKlZXSmTu3dzft3N6LsXMGGh6ziaWMTBMUmvNhV+A0
# DATA Geum04snQ4iTzsaeKphkwhJs/KuolxxSoiZJW7q7SYSvrBs2G/XJqIK6gS3jcZ4iycX8ykrEGiS3LJLHq4vEDLdSJo8nYTwQvZSQ
# DATA zBpTKPR9CuME9lsiOdylaQ+MPFRNQ8OchKo5KM1qwIS10kymJJGJvYkIy+BI1N7OXTD56N/8tvJo07bygcxJaYIaj6kKm4JB7Ybl
# DATA TFN32SIEw5qHcZ6OQtVjnPJ4j2k+eLTYmKuQWalohiuR8CmLWqN04Tk9d1HMxfjF1Tp+HuRE9OPOu+W8W5t4t+wq5rxbzru1sRdr
# DATA pRPscrxbLLxlAHiht58kIoqnfVs3Vr92ne8LRxo82wO24NQSuik2jKh9yPpaztuklmcYzTTC/nueqKqF0p3OcFe5vXTDlEkpSlFC
# DATA Nc+briy7Ylw/Fd5dO0HPjV5sGLOBVOFt1cOQt7zqjbzRmLdel/zVDjJeQUItT1S5jo1qWd5Ppm40MdMPLrimfEXohd3TfcXzvc5w
# DATA tR/LLwXsQKDA4mhCd5eC3P0LvixlYRlHoWy6oSDe0PKFc72sZSah/CgKfLhIp0p2X9mmS3ZJmngs5tmYxsOpbEi/LUGc0wASIwWD
# DATA kdXebDXLxxNxvwoxFv3Agkr0gPUaR9pLW5AZA9tw7BUJ98NYdl1hS7xgpGj2UPIM5C6rpyWPC63Ag58FZGHxyixI6FWm2jrG62BN
# DATA jeORYKwQJlnERoIQC4qsoIZDY5B0bB9J8xRhvhAKlPYqYjrbB7+Wdwpka5hq2jrSEpSsV5nJTs7YQj3yzHYBvSduzDaMxssiq597
# DATA wzMbapzp6UzPTUxPZ2s+v7bmSuvwBqpV84kOc7pg0QwbWGboWzA7OVagkE8iWSZMtRWaPcSyS9z53jx165sv+cp/yzmdu69SDzrf
# DATA sPSxQIRrjnA15YSfdWZRLoQD/jYvwj1/XE+aaSfBZEHedTTqiPlt9K/u/mThtB/v4KNCXBA3t57iL5yWDYTFs2Mr2h6bg4Mfhkc8
# DATA fYGeszHM7vOSnUyORmZREP7EfQppfCTLizJ3Ao1wHB7w3KXkPeTlrKm2oNQ9yj5DrYTLWJxxbPDMr3WFWA8nK03TOjaqBPOV6Y2n
# DATA 4wFCTeOn2Louy5BSva8c7nHlxlOGKaMKdRAN9mfUXdiwsn8++fLk14wlA0HsG/78J6DLGBv2exDF8MvJl4uUsv/V/Pir42+PvwGK
# DATA 7N/4wu9Pvjz+Ey4VvOM/HH/FKLJf4ztu4Ned/D39AYjsd/Q6gMy+oZ+/YpTZtxTAd/jt5AsK5lvAyk6+8CiMr+jC3+Mi0GiOXfZM
# DATA WIdIG0+94A9huXJde18BkTScPMEqXziKCnB70Kx0wnPHcSjTHwwyNEPFUWleQ4JehjcbcWCsTT6LB8xGpRYd8m5OmliGU4GkRtiq
# DATA T53ZWmqZwKQjGSgdtMy2Fa0O46rRZXOlcnnksm4s5zBTc+eP1RWuqAv0Mox75k6qdFITJxcML+N5fpzyBgQ0B94ZpqPqCGabldqF
# DATA U8x0Z9OL+blwIE6ltNOPujPZJjIQdjwkPxjkzL2Yx2qvnh8Uh/EItnY4oMqNfSR3tKeX0RlihU0iClhACvEIXbCYgcoykjY5MPjm
# DATA TavmahMn39SuC1+2NvKOXuYsgAuzADS3bPuB/4VwEF3loH/RY/5GQ/6WI/6lD/hSH3OJt+llN6L5XAa3LJdiL5I5eioeKaZwe0kv
# DATA v2+Ps2Hap1ju87oJGl2MfZrGMmLE0TAcc8Llteij5NwA1U5Ql7DUopFJsl+TR1yp954RZ0s3xJZxzqlK4VF2zPA6GfABBBF32aE2
# DATA DKgIUsTS6+LAD17+ZJQcyumIrtpcCmzUOOKi7iezCdhfzKCK2/EAWQXrjkErNB4xbgrGgmggMJ7LnCFQIKdRshw+5ThmjmPmOGaX
# DATA yDHbcKTZaMqzgX18dSb+WSz8cxr4DmTmQGYOZOZAZg5k5kBmDmTmQGYOZOZAZg5k5kBmDmTmQGYOZOZAZg5k5kBmDmTmQGYOZOZA
# DATA Zg5k5kBmDmTmQGYOZOZAZjcGZFZp1oJG5awgs14v7JWfIZBZbsV5W45ZnfKkXOvX682Daqv2dn0eQVaJ6p3eYk6WfcrKWj9oNvhz
# DATA FZAx9blGGcufm03Ppxyu1spDv1ku0r/qs68/z0G9KOe7vcoyqFeluRCFSkBRKFc+9Rtlz/eBYPMqfnnqw23cPA0f1gjCRmfpm4L6
# DATA Ag7NbwTgknnVSrFV8/x6DRA0P6CM86tMfqu1Tnldp1pvL6eVWRC1IqYDIQT6pUZ7rSUgM4pLBjKjSBmQmeDYshZQq/YalY3zt77k
# DATA VZVyI3tV1fcv8VVVIbLJqyr1xiW+KqjYqWqWL/FVdUbR6VRVLzgDt4LKcZemoXLSO1pQuVqlXm1281C5eYTcUqhc5EeNbpBB5YJu
# DATA PWpWDVSuU+9EHQsqV6X3NuuXDpWT3YVFWWbQw1yVZxCeXp0ytktTzD/7mXko3FsRdeZxWFikv9WW0d/g/2wcHBbq4v9UIQ/DzSBv
# DATA pcY6t6aenmWBzi+Q2Oa9Lp8Fz6YqmVw4LG6xwvX1V+0mdWDdvNNrOzvMY3ctlqpWg+GsrFpjzy3EOT8tukTr0DHmHGPOMeYcY84x
# DATA 5hxjzjHmHGPOMeYcY84x5hxj7gVjzKEuxFOa4U9CaLFTBbtjsHN7dz8zc5Jxusf1RHopPr+Mqx9ZLV8a/t5d0+zj3s5f8KOq4e5+
# DATA prh0WrkIYqhy5osRR2PuqsW4vPO5vLo7k7XnPTugHwnuDpcyBB5z6WRJx7636O/+yA9e9gNER4d2VwJoz2i+iEI1MWO5WVagHUVR
# DATA NwXvTj8DSJ7IEKRGe6kXHUoHMpZTeSL2RZf4BGMuOchonGLc02b9BC+WrJLFpx2e0O2WZPFhZycsHBRiKoTwZWVoH+z+aCemplF+
# DATA rV5+xd8tlLHpi1s91p/2hnt3d4Z39/xarfzah7fepyrJRyw5VGSQMnw4n3qDhOasw9v18u4PK7VdmoF1Wc9qp1L48FYZd/Nj+pnh
# DATA D+nGxZvuZDVHshw1YCflWKuqA+fRHsdvB6ln1OC/f/FPyNj0Dq68vLesMHfiV/OF+JofvFLWucmh3vl8t/RJEo/oWQYXSqTVx5eX
# DATA vLIXj+K0r0RR/UAXJk7LisNFAIg/HUFlQnAAeJ6hhztzFaaoa8WuXS2o8XA9MtmyS5G8wwVOJVHUswp6/rV1JiO3PDSeLJzPMA6S
# DATA MaQOHWvlDC1uoUPWbEVd6cy8iwLX56FL06foZ6w4StiPdJj6IRpwEZbBNOqDaE4pwilFrFeKsI4pOr0IpxextV7ESp3SS9GReDCb
# DATA Zg2Ad21pTU8Z2Y2oxE2UMboKHXsxVkTGfSJWzJxyPS5luvX6ftN5mQtG6L3cekUtmCvh+hV69GrAZUX6KU6WMw/JCHvvqJH3NCV9
# DATA E4yJUnYlU9KvlZdJ6VdtKf1GpWxr6fvBail9y6BB9DniNDGhWRVXq7ycfu5mK9/sIBbU8jlmd6tlbX+s1tWvcTxrwel31jnM+pIw
# DATA F7T39QFGSjcfRLyrjGJhBqHl0K3yi8qZjAmFSQOnKV9u2vExnwm5cnovG894KJQJyF3r8lyBXMxrH2Lc5BZvvzW7ejkvlYOPHg20
# DATA E+omcm/O/5ThPbNyWUlHkJ5MYQKeXSTCu/DvidSNMla0JW8rZxiNmS5N6Cy7P9fJsxkE4Y/cLUqAl6owa89Acob1NBhuwGIOmkGw
# DATA SoMmLzpjU8EW+V/LOWGSgbn5A0ZCvULBvi09BNkQsFP5Bs++uEXewnDzEjcvOWVekrM/3dTETU1On3Fcq8QdxnhUcB0JZM4gU7l7
# DATA 00xEBHjAmk+mrVHphSmLXEFwijXHjAhVQZTThqE4Lo0QmhZrmJ9czKEXsM3Gxn4Lj9Y2wISv+YEIz0VCmIWrFO2bEkMVOjVTGmZ0
# DATA Ufakn84QzX3+bZYe0Zg7YqYXJVA6i4KCEMn0SA+0DKTn7iJ9ogMd95Npsj8JxzxUjyMY0kreN56w9JgkMT/sTUPGKr+XTERZV411
# DATA 83BTQSRblp+kVswRC4fGHRn6tkOFQcY2QdWxie8eq1OHQJFDH+6e8NMEK9EPbbwoPOQgDLDUGnx762Ifd9mqWxv5eeNRUmCQAgIR
# DATA Tg1BGCr+UwN67rAgnMJfaE3iTFlPWLZ57T1VLG102cInsHrtUOrvmjTdww77UQJy63yyxEzIc2MXVBVNRSaz8AHc++rNyFcy2/og
# DATA +Cpkg2QB/wBgLyKPteQOy7bBqCmgEo0kKWDewXubzFKVHyrgmPLh3kESd1mSmlXaAFCQLKUBKmFi7BBSa2M+6ca7U5ZP6TnWfyM0
# DATA EeUAl0mZjjMW1HPC1UlPZmHQoRsOk640bhQeXzZl5enDc0mvB5+6LjutYS1lWPDGszZZKNZzrD/HjTDswgLyJlyHpbLS2MXwYn6l
# DATA BxI7DTpkaafUJtcl8RHQ4AruNcUgYiURhDJ5IfUMMbS9qLujtI7p+d5sMDhSvBUVU3bjpFxRJd3DHKmQlQWlTzjsJ0odkTpI7ASl
# DATA Ip700Q6lwNDHzyNqxTB9/uxpRwtztvTGatDOdH6uTedtWWHXrA5t7/lfDwt7jJFAwy7ZqJL6vp4WdnPUpJ8JSdXTCBLZvn/N8rpI
# DATA qFheIfuimWLziuNLkWLK/cZq3ihU3oVGRpDUiFTMmmRgu0Ojse7E7r7P2iXCFaOpCusTy6SJ3ke/454348xyRu8ByewR7HKhkVG9
# DATA ye6VmQlsWtmdnsDCiyFFdqRuup0MVjVPsZdh56L68tQiXOZgXIsJgSvWkJwX9MdhgbEM8XiCGp1GppmJgnNopquyzYYM+yHuIjs3
# DATA 520lmxuixbYWOlvaPIWUnJqxKLk2cBfW2RZsvefNysuwZodRW4lf21Sz/+X46+N/KZ787fH3TBn75vi7498zXYw+nfznky+Ov7IJ
# DATA Yydf4soi4Oz/xOXj39HDXzOi7GuPvnxFF7+hy9+BTHb8O4/v+QMzzv5B7jv5rQKZfQWSGr3gS/r3twpkxvH5CnE6+Tsw0Jh39vvj
# DATA 7+kHuv+Pjm32rNiy0sjR8LT4Oi9ZGfIm1oFoDifq4jx5Syi4KVo94kit/KdQWWSGvHiPkgP28oSTzKtkkRDRPNaizN6ej4bDmdk2
# DATA bdZRXDXNbEnBXB7RTHwq6cLL1fX522UHgbn7YZTSCNSRAZsL6YLRZuJeEj1/uFZk4Y+pBQ5stlHhXTjX7J5n6Z1nMwNTA3jRGEI6
# DATA swFTONpH+BunKZR7DtQTiaDYOfcf/JTuF03zguZU6P0uBmLC9s8B4MUeXRws8Mw2rJmrbZzFZndddLMNk+I4Z84aOKs1oLFmZzMC
# DATA Xgin1hUaAJcx/m80/G83+l/h4C/1cyEnLNTZtbSgyyCbLSSS6WaUVelitMA4k2Vlj6onauorAnoqeG8/fvzgUUEdLFUrw1wyvGd0
# DATA QvYDr+xwMjBCwymR0ZQmqiy150HnqR5zN8WbmargUV5DGSxvACBlcQeYs8wIyAPOxpOoC99I3iiwjYECN1N0Fh4MjFFHmQdsFYBD
# DATA JeahIKc4/im9JqObsVMlPUr5KKW6p+34Zo5v5vhml8o322ys2Wjis5WBfLUW/1kM/guz9x32zGHPHPbMYc8c9sxhzxz2zGHPHPbM
# DATA Yc8c9sxhzxz2zGHPHPbMYc8c9sxhzxz2zGHPHPbMYc8c9sxhzxz2zGHPHPbMYc9uDvasVWvV62fFnlV7jV77GcKeLaw/b4Q+48xV
# DATA mceUMKFt1Sq5w2J+vZLP9aqwnCTbm7mM6zajIOrN4ZuqzSAQVNc8vqkmWWzFQ94t8RD2VRaP6vyhtUoWjdo8tm4ZL6xu8cL8VtMw
# DATA qHKEtL+qdZt+o7pYc5o1qjrNvtQ5K3lhvd3qhEv5aeuSVxFS2iUlr2LRvDZOHj10YcmrCuPrkpJXVU9vlTx66FzJq1YqN6KRVKvN
# DATA y2sk1bp/jkZSbZbP3Ujs5F14I8klb+tGguSdt5HYybvwRpJL3taNBMk7byMJ/OaNaCRBtXZ5jYRicY5GEjTq524kdvIuvJHkkrd1
# DATA I0HyzttI7ORdeCPJJW/rRoLkna2R2MDWctOrBcFBrd6vtmoHxVp9WPRbda9WP6ieBlBd3QjOQsNkS9fQMNlotmiY1Xa90gzOQsMs
# DATA R2HPt2iY1XrUrBkaZrvT6XY7Fg3TD+Tny6Vhqs28MruznD1q2c3wMXnCTia67VRr8Rr7km0TuVAxf128Z36rwuKSWZOXzEpNbJWR
# DATA RbNcqGrBfG3IdV49yz+mZ4HLNxtmd9Nscn8SDnNrdKclVz2zZHl+8Qa9Ur+Q54t3Z17EVTsk5UW+FJG4AhYCwVLDIupTVbv8ckGr
# DATA 1YIHZjt4J3uMlqSK3YYLvufF7UIruZ+O1ulonY7W6WidjtbpaJ2O1ulonY7W6WidjtbpaJ2O1nkBtM5FNOd+3FYARazOwfRUcEzN
# DATA oKIrt/1yrRk06ndycxb1GB8exmMacUiG+WyMKy/7eLJSu6PYmG+oY+zQDxhN+4Mjw7liRCLFhOrVm9jfv1NhLOJb8euCVHwX58zl
# DATA lPJ4MEs9CDZ76kX8rIrSqufveZXgh+ZtmdCOzEspDw4iRnXuUBx+hDX+3WUh2SxD65ypE4RxgjA5QZjFQ8dOHcapw5xdHWalkvJl
# DATA qsbozhpyENJeUFys5ICNNrzzxpKQuTk6ZlcBNJShkkEfMpCxCgdfPQUkqJ/MdfNpDtkGN8JSkKBvcQT5prK+0+AEV9MEzXAOlqD6
# DATA jLBZsGSMQVEnwdv5m/j104CIVnAmKfY1k5rg9LRUtkiGWBvoAeAVFZNg573T46ufM5E1F6yYbpbpG8ZU20HcTiGUCMmRzG6hrmsc
# DATA R6dVlyyQDDyZXTJRb5wW8/qaWK+E/JkuQE+ZeDxUhfzMQ/+Wkf6MhRiZ3g89E9UxYXlw8+gaeR3YBlyk4ZDnALw8w4Iwaq7ZoUkV
# DATA q0Uz1AR7I2l6U/AO+1T5yDic7EdWaCp3ez3qa9uzCXwbeI4mV5MICk3xVAv8KH+1zDxSluVmJSaqUkdiILMOpl3PSt79ZMhuMer6
# DATA CkqsZ9Q1+k+Z6JKazHXliXCidJEyWyaDzA4pXrMJ+1aV+NAG1MDnTSnGMU/cRGDFRMDZ/C+Ezb8t6eSmKEXaOyXWI0/einnEFLVE
# DATA Xo+GSNyIVXuobQ2jteyT65OXfLbU1U5Tl57b43EZ4JNFAc2Lhp8s0yFdCkDJlZ3eEiMVeRng703Y89pEWHoHq3quveN1Ma2NobGl
# DATA 3Lci/zGuMmbBQYBEROMznEqZK3NzExzmo2zarfGKbz9+792Cd//Ro4Iah6W98LCgtNwBsZR5kQgtjqESGmolVVZqpFIwsp9xms0b
# DATA NNiOG3g8xbC9hqj4SDoD2fC2HhZ5z4qEqsQ6RfegBDpS8qgcO04QJawbgeYXjTpQBB1FFD+lx1qg2kvVta+X2USeNa/KuhbNme9A
# DATA Tom6FpwVa1pHW8EU2eBWBwwj8WcIjBRmv2jfswE9OVKSmCqWJe+B5tQg5rw6pjuy0OuF8WA2WUezfCjBYOFqFc/yBbLA7f7a2eDO
# DATA Bl9qg6tK4jzxzhOfs+5WGu83R7+d6zRG6gznHHriKTQeePHVxCk27iU8SObFx7ULfZ5+NhsDJ1jyfoY94kcG0UJ3dGcdiMgMMRYb
# DATA aWPjb2eiMds7Gwu5Z7oF0jzx9e6r2vB7hGPe3LChX5EqALbMOFRf8OptYyVOpfeeTvBRhLnxqo4468nemCQ0BlPD7i+94acypvdA
# DATA bV5xywcw2ZBK0eJmsWncehvvvK3fL4PRfDSUoaoMOGPx8Ju6d3+sNidyDS54GFZ61PcnVGaM/aSqNu3ynWqMKHgyGBe01DY4d8AU
# DATA p30Jt6uitSIe74UjqlNd2xY0kbmXSeDP/S5RsE03Y39RiU4iiHfz4oG2vE6PyM/iyXQGRXWWErfioAqYzTyurSwpz33KJBmYyPxk
# DATA zIoq5gaq5NGUVdLHPHhSBg0GuqqnVnxuq4K6rSrdCi79euz3I23nZXkvJl/YHdKgr2c5GdtHK4krUnvaT2aDLrdLMWdHsPyw8RxT
# DATA K1FXlwIueWxfkgU8SI6GHATZ5+BZhxCHt2TowaL/JGnzwKkk5mcjZiGqkNYBwUfJodIr16ZzOO3r6H8wYTl7qvcei5uIs5vXW7Tf
# DATA mJ3OZI1TMKH2NqOXos6O78EPzEjNbFwgoQBZ1LfzxAik+hEc7DScRyN9b1exHrO1wXWJeU9c0So9oYjnw69u3PvKs46I6fWMjKvQ
# DATA jwZj1Z/JgqfVF7EMPg2USQ6qMI7CJyhh6TFR97Bm2Y2GeIE9w1JgBQpF5oOMhUcrsKdmyo6xwedm/RP1Mx5uyBB/vmz7zz//6PMP
# DATA R7de+sHz/h9lfTT4GB1GPJoBqjo+uvB3YO2yXqv9QK0bz/3rl4Og8oNy9t8Pyr7fKNd/4JWvIgNmaHP0+h+8mP/95V/+5cOZECI6
# DATA 1IHEXR5nUClupbwXucjYj6yCePfffYd6DV7mpPadDLq8hE8PlCisl0QqhWzbfT5so79/Qvah/pykL/HohU5/ELc9dfkBfdW3TMyD
# DATA 6ayt/DP6Co5kYTjQ32dkurz00gcP7z148MZDbKC+devWS3zG5iW1wbIn+6rZ2bRDk8lu9EovvbXLuxlxMuQWGHy3qVe8Darv7c4g
# DATA phnMrTsvyVbrXlpCPsDN9+ho1NnBQwXvFs3Xm7esHai32ClUROjFLLdu7e5q/1IpehpPd/zdOy/N7/vMR43PkX2sHqI3UO94OOI3
# DATA ZwFFHeRWwfu5iszyd39UeMnzvM+mcorkFZ+3OxSG4dPXZz3sffTr1Wat8ISszEfx/igcvHLr0Ttv/c077757q5BOu3Hyys9v0XUa
# DATA Hm4Vbo3jMf5R3z/6fFdlj9qYGk0mNPT88pd6o2rKAdoXeLFcNr6uzhLZQ7yXO62ln+9iLJgm6liFyn8dDX7wNS6oI34JDkbh9X8h
# DATA h4dKcfoo7EXvkF20j0MKuL2E/LqPlexd3Dl3zXvVKy+7fJdP2yxNg76i4noIQ2ZHxXf+jXR/dmprPijv85dQiV96iabQcFN+zHSj
# DATA nXiUjmkU/lgKnSf/u6+giJEFvIKOS7AB+EOJrYkUU6idW8Vbu/hhEI125EFKSOBXcA1PTqIS9hPwNuKdya2f3yv+j2HxF+Vi6+PS
# DATA 7Vf+Q/Gjl2/lX4j/JiGmcj9Dwt5A8e/cemd0gNM+Vk/Cz9za5WfUQLzHLT2XmF2dCLmFK8sO1fzpxzipSzGteT/ysKFX/bM+Dhyu
# DATA Fz3tkK2bykRSxQD25qSL3gD9UYl3P+yod6LqfIz91Tu7u7k8TSmm03DUQVXkxwseTg+Y7FRXd6naef5GuaOmugpjGk1U7PT1PR3P
# DATA n5c/kh/0jdjzLTfxocRb73SpWG6px6PRQTxJRkO1N9y+j6ZzvXif7v3s81258sboQI4E2UmdrwRhsUc14KPP6rXP6WYTi11daays
# DATA sV4+lz3WL7uq8Zwnk3AaWg648FdM1qXTiEd2DmSvWCxGvr+Ao7ccyVtk5+FpCYYvTOYvPC2X5y7t3VJ7VuRa9r7lyfrpKJ2NMVzR
# DATA 7MKKpkoU/uPTnh9TyqSn4B2DO/SagufvzidmeWv9+COr2X70I3oSp1ZPi5nOcLv60HNWzDjLSzQ8RqOuOoBq2utsuINCxi0lmmxQ
# DATA 98bn/FD2WIeg7OGnUfKVoL5B833DisayJvxXWFuCY8MbKo7Xj5POE5yuwT9U+ejByRFPnwoyX+5wfcRJBhQcOmWB6ZHpX1JBYgcW
# DATA 9b2KlgdbBnNapvepRaI7Qj+DS0rP/OGDZslQTBfTfoj9V9JcTe+3R5EdRXxRHFnKdCk9jmC7hJOjH7OwYDI5YmG7+OneLXrxKOzM
# DATA cKDcjOTovGmq2tU3ZxlIpfaxsmK4VzW37Hq3vVt2TTOPaJ95gu4kSUsghO3ocAq48pOPP3j4k/ff/U/eL+Xb/Ydv3Husv7zxP9x/
# DATA t+CVEyA9TJicOvq51+XQsldQ93QokafmFoXDfG2Ua2qgRDssfUIFt6OqzMvcNLOXTO2Ec0YrntqeZSWWqMB2fp67Df/d6nItQXcp
# DATA T+FTUdy7+GhyvZTl+h4Oe8G6LOGvGg1I/ehpYTHoYlFVCQ5d91ev4Gnzjd9mzGl5OU2zi91JMt67B4trWbipXqIh+3RvlNB7DouY
# DATA +cYAyaQSCpVcESV3i3s0U5C7SwNELKmK4Elt8+pQdKvBd5gpesDHz/iiDOx8sB8V4CyYzibRx7KFcu/xZKYOXuuPYn3uVcsFWTfl
# DATA 67v5grRajCpUbUTBTzXeyd++2XClw5zrAVe20M26SbbEvJh9YlO7lxT7Qln08/XRqn5slEmmh9Np2Onbcf1osdSW/bdpnvtrM12d
# DATA zMsb2Jvn94fdz/5/9t59ua3rzBfsv/kU245Pb0DChTfJMhTYTUtMzLYscUjKTppiUCCxSSIGAQQbkMSm2eVLp5MzSSWTrtTUVFd1
# DATA 90mdeQBZsWLFsZ1XkF5hnmS+27qvDYBKnO6Z0zmnLWLvtdd9feu7/r6lyhXmDIiHRr6zPy7JL+GTGxeYW0vI5E4F00twAKYR/fYQ
# DATA XT56HnmAbuuJDbsxZYlGJ7w+cI0dZO7yJDxNTevrm+vv3r5769bMlYMvQUqKfWnW64paru8ggENZJAC8iUqyjUkoQsqtJOza2uiI
# DATA tPqb9EaWjothLF+rLe9BBqgK0w1jUr4X1sYo+oZY+OgXUAx5MfmQ/sFPc+mEQ7ApbqNkhBksV5P+VBL+RQKGcLMPMQ1nsk7/IBCr
# DATA ruhbcuPXb76ZkNiZU2pQIbW2wrqW3MFLu51Q6p4EvZf6qKU8SOB+ag+BqfEYkW1S7q+jFJbeHqAft9mRB1qHvk/PD7ujk6yT4hrB
# DATA Rmu1kB1oAf/WTNJWC1es1Uq507x8/0lViSOMYj/Jvgm133z6v5XFK6tXff3f4uLS6n/p//4S//vWS/VJPqrvd/t1YB2S4en4eNBf
# DATA WXj55ZcJuIPz1aLxhQ1jaGNAiy+aKwbDTCW9VQ5cW4qNSkja6vWALEzRCqKZ4uqq+oU+Terv43aOukH1s4v4YCNLCfji+kS2IOqf
# DATA x5Nxt6d/kQyhf+W9Yi0kzIdWSLZHtj7S10+Oj0ecDE8/gPPmKC+p95NRDzrPRFQNAZ6RHAg0huwoCQvyE552vj3NRSo3BMz3mk3r
# DATA kLsG8SfZP6Ul0gtDTDtaVEbZDzMxBeLcsACa07qpdu8Oj0btTvYuAh+ohsO+6CsKpolvLnQoK4GYlBvNEVPayEBUMfmUYHxwSdV3
# DATA fPlbihsSeKiEpbwhIRQdRFNyqErLqj4WMoakNhUNADr8NFmS4TbGGBgzVrIUVa0kXX5V6+at/PQE/WVKFl9Jw0yf/euzJ8mzz589
# DATA evbHZ0+ff/T8Z88ew99Pnn2ZPP9H+OP3z/6QPP/JsyfPP4RnnyfPP3r29NmXUOTrZ3+A4vjio2dfPP/k+S/gFX39B/zZSFCOQM6e
# DATA eyDXo3SH4x5rJ8jUl/hHLjwgybOtgc35kem0qfQlh0U6kQxYD57nzuRkmKt3WR/tnK12ftDtMn+CLmd41zaXlbDGOplOhYRjQncS
# DATA gffkfSQfQy3l1oyYC6wF9L7pjCjCP3giJjYCoiV2y11wNM0/QAmySdJjkeiJNR0cww4oiRCK3ewPSmXeFuViORVnMfr6sDdBJJqg
# DATA GXRT9lsxpQZoXqBEZAq0itfZ1vlAGZrQl4C5AAnNHYkW+VuHHUuid+ZTxPqtm7ZYf3Nja/3Gzp2t77tdDsRsZxx2a+53UR5cvqU0
# DATA 8ZFvg294sHjyarSBc5qUcrB2kz6dQXopB5xty6Kg0mpx1E4JIhuqoFYKFN6lNxpGebbn/KrunS1Wri6dW+/Lb9yrlS/Lg72z5crV
# DATA FZSD7KYtsvA/n30Bx/93cMg/RgLxGZz4L4EEfJU8+5QowbM/Akn4Gl5+DQWRGjyqwDN48iE8e5Q8e4olPoG/n2o1NpFCVhT2EA6l
# DATA pCYBLirtEdnC60OdXlSZWVMpIp2nu5SKd1P0GM0b9TrSHplXXQEe9Xp72K1DW+lefJ4XrywG0/B/PPsMSR9QuUdI/IAg8vBgpDAn
# DATA RDJh/E/xHRLEn9JkfInzBT+fffXsKyCJT7SuG8RU0gM72tJK6uizl5JvN0UHTcXL+Ht51vpgb57i6jzFhrH9x9jNR/N235B4vgue
# DATA //L5x0jW9eKJjsDSYJP2hTXY1FFbvzcmjB76NxDOYZz8QjaBY/HRa+idHqfK3WuNPbs6NVunLMDbutrYUr7wQv7eEu0V1o9/JHd/
# DATA UN+7XC7BYaybs1dr/UMVnl4q199IRdkbqMe5QnTj6yOo0xEpk2F2z9IaCva1WnrOHsDmFX2yu7yndhLMWnnG0P3xNpyjzZuHIj+q
# DATA Zu8k9B0e5ue/evZlxVAAddrp5D+Cwo+wIigGlOHZY6QBQh+gcjXXf3j+c9hhX+P2xJ0Lv39pzSoDGcZOMo91aQ9Pshq3PYX4Zbcv
# DATA G3X6JMw4CzQhf4CjBUue0KA+F2YHevz858Dl2D0WRZQYGhDZ0KZ2/DZG5nhYF6N0Fzr6elmnD1eGglSXVYAzKDGVxl9kz4IieBhp
# DATA Y8oK4FeawOJehm2Jz8n8AcXo32YzpNCH6qUUzsNL6Tc8jOefRFbtq+efwJzQNsZr6TPaWz/ncxu/v+h2uu68g20ME/aEJxKrDrbs
# DATA 858nXAIf6p0gy03djq02SKml8eD9rO+ub7EBG8jFvdr030AV7Cp9lp57/glSdhjZ2uZG1RzGOTaEjKiUrm1utjbvbO00VxaXFu/1
# DATA t9bfub323tq7663Ntdvrt1p3t241JY0NcccP2vezxgriPvRT5xSm5kvoTGvnztvrt8lYQYNgVnzj9s761u21W62/fW+ntb1+Y2t9
# DATA h4qI/Fujoq3j7GFpBbl3t/57/Z2tu9s7rc2tO9/7fnPpXv+dta2/e3PtduvW+nfXbny/dWvj9tut9dtrb95av9kkrFky1PBqoeTq
# DATA c2GxFSJdvWiQUb4RaFvFoNHljSpD4Srg19UrV1auBEv070w7DbHhrfn8Z7zDYAdDXfiSv3cXxTSges8OwaTOm2cUwhHu6s2EzOLy
# DATA FG4QdhReiNBlZBK+gI3zFfT7CdKcL5//UphBefNI6VoijJ/01zLxlYyFvuGyGmfnobFcF57mIkCrsbvn8Odo+o6bvcmEfaDh6aYZ
# DATA sk33duGrPQKzo+8KSb5ya22Jsa1k2daGWTbKQca5n41GXZDp09ToQhhFklQfynI7QM/i7gEHFhB+hfaZVTQ02c/QgZi1IMSkoDq4
# DATA 6c8aOr2GM3eb23kHrWiaIeUK8EaGb1JX4pF+k3ZN/3gpLBvcXJ8TkYV7CXYO0JwnvOV/9ezXRFnxEdJaJMWfoSoCjgIwIFhpVZV+
# DATA /guHVDvXMS0C94Geyvzl4TzIiLezMZrQ88hk5LyXZCfKYVIVhvdyQkzjV8TX/B47h9yDd6l8JQPCf+C3+AEgm4nnCA488BdwweFH
# DATA UB3eVjhhT8ySxOdd3DqK+zbPzMtV8AX05Rd8b0gngmHxDewvgLDiqhNl3DlLgaDWR41XF1F3dUGgY4EQrzd1U2sUS3G6sZveXNtZ
# DATA e3Ntex1vo3SvXFPf2kaZ0tvZKensKkmgffTa09ZVWXH1KnrRwlrhNv0DrRySbiKGT5gBQR4NHxpemhcUOEsgnZ8nTscNbyX9UH9q
# DATA cVkLHiRFWgQSaQmuP9EU55jiE+13RSvinQJ6LFXwEwzEyezTsMXuJFCum9OEoHbO82pgm5MxSitjM1rasuK2bsPwrOOLY2GFEnDT
# DATA ZNnHUZWs8vOf2XKty0iegYGVprfwxBQOiYyHvS7B/8Ds059qaTgAC59Qh1XvuWdr/JG6mMqeGpM+YzXmeawxNG6iKq7kTxv5dKXl
# DATA Wo9FbJT/VH/cS0vsENxvdriw+kdpAlRV1nDgOQ0m3dhc4wpQEP1ub7Df7m1s3r+qHnq9hsHpPQyfqxkT7l4/Vl0KJ152OEKVS0Cv
# DATA KBkxKUG5TNOhtpetWCYBBovUJn1gukuXVEVsG0AfL7zS5PyQwpiK27RLaiJFQrEyyJzi+GVFRPIjVoyBnPAFKc2fRq8HesG3wHXF
# DATA Rz0mEvtzEu9sCpGwfuKJpVWzLgTn2KsZiV0SMgMvfkNjB2EqfoX8a9HtUEDdrHtAdcumtNLtFya0bmehHBfQ0/YEZUHr4qolz37N
# DATA N+9j6vpP6cXvZayfy6r+nlaC5JcbKGHocd1e33nvztbbHr8Um2KVrmMg45XfOTlXlqR4GX1nmXE8YBa6Zd94HmMvTHFO11XQkuFZ
# DATA QoMJRmSVgy+YQS/8iPxjGwuB19DZuUO9tVYwwmqHXq1UmklfSAdk7f85ITmcxdMn2pBru346KhstRREn9SHJvE+Tt9e/33x37dbd
# DATA daUngQeepw5JAjr/tS0UsL4SY+gpvy4KBlFnI6hhyjCiPf+KjGyfEbP1NWslPiJB3RKuRDfL2hwUvH6fziGUkKurGg2TO8dtzJVX
# DATA TE+nTrAnpsKf/7uIfaQt5am11oueegOAr3+sBW/lUQ89sw2nKqbCGFQXpvpFO97bIny7ru2WJItMLk7j50TifqJ0RAEdY3qMY/qa
# DATA hw6D+mVEqjXHFi1lrfy4vXzlqj2aTvcIoxmbykOgJkXKxsvWsguTJSwd7cftgHjIDo4n/ffxkBEb3Wuf7HfaDWXRo1wMVtxBuZLs
# DATA p74+nXtU4xjlEtXnjEveH2cP+S9tq+FI1BYOBK5U47krwvtgMA69esVq1uNkJUzyhsy3ks4WnZpxJGgPpjt6iCZr/AB+4g02NJbE
# DATA 7bfWYOa2776zbaguahmHjpV7jggR1qBxzWXTGermXAoQ2jTGSE7WE9roj/mM8oaCg6AvazbF4nDr9jgwGoJ9iJ3tU76cJkl6mXt4
# DATA mRz+vV6qNblPaAQtXhoz7xW+Rfpo7E45Om72MpGDuGKktHwxGjwgVjDou+3FUGa1CTlC21x3oakE1qFdPSTf13KSlLzVKaP73uBB
# DATA saFEmQGIjcduRzmawpVTROpri4eh60LUxs9/jDfIJ0C1vrTILSVlbNIM1mN2CLICx7aieiHbGp4GxAI3uLJzRMfyL34vhUPjXqKi
# DATA f9ouLFKvWKOjaSQGW41NUQUBvYL73niL1zgOu4ZuF+IlPM78h8rVO9dPhLdxCmpuRW9ZUjvxrrW5Du4HdTFVCjBy+VBG1p5TCTkf
# DATA oErLP9F3++/3MVpfw77KF6kXXCTj/nbT32LW9iJVu1oMdwXwkVoBvst9pQlNmrrp+HyF81iOTw+NTGL08ROSDa2hFA//NsGd4Cvp
# DATA AM9D6i63uh9SlRy+irkjRqUuE8wuUW9Ea6B4GqpoVy0vIcyle+VyvEpruN4OKRt5LfolXQVKUYA92LVDRmTacJ8ddqFnI3Lhlar3
# DATA OPoTWyWyr9w1TPCcdEnGIN1yVkJ/U7Qrp3xrkcR+95BZAmsi5vnSnw3UcexKFpGUDXGUloaEEG5kl5OO8Oi5PI0h66R7DnVVH/A+
# DATA ws1BqqCtAecP9HkId9gUx0tboDqSD7y9O9+B+r/lQhWS/I9AuX4LTDGIys//yVAxVlUCMSdZGbgzEEeRNQ3oONFATSGZdXZFrKFz
# DATA C7omEKH2dFG6QWQ2SW/v54Me5lOzJki+1PXW8cHCXJcEcOSD3n3KFJS3RlmvPe7ez1rjgR0nhYyAU5ZMqmGolcPSVzW3MoWf/5kw
# DATA xMYBkJn4x2hhpZklRQZa70kYf/ZbvHdYanlE8/3YMiOqwapDQ8QqvA5nd5iurl9C3SCtk4z/EZLT4g67bLo7VwuyA/rZZDxqI5AE
# DATA 7wSlkQC+VmPJIIoQzr+xzSCa4FEfQ3w5j1KvfZqN8gQzuSbtwzHimA/6lECW/ESvC1gLB6Ez2opuSFtqYg42hr6pG1N9Vzttn/Ts
# DATA q9S84OccFlIt/K7wPbzeCzexQdapJ1qv7h+EwiWO+J5G9avSmnsurYUwYqC1s0iXSCs0o/bAQ1BWn0JBoKNe+DbQp2tu/DaNy8ij
# DATA eODOUoWelDaSs3OjCVE2hzvb00wObi/IO9WfWXldyNk+Io72KZ1O5Gq1m7vS+RG3gcfkx+Io8iWqGR5rI48YKB4X0Fu2tLH4/hnp
# DATA 3FhtSbT4iaOIcD1hzGLF7KICWqROXiBHClcWF1Gsy5PLTbs5FxzJQe632BVOnUy+lQiqLeMyCdBQt18lZ1c9vYLtBfL8fQZRGvQ6
# DATA GrWJttOCf6fOcsKOCinI1JPa4R9Rofz8Y9WBaiBbcvS94idUq+JCbc6vzCgVUpMXYTd3Uz3naE8zlFNGxa05pZDXRN7QNOZ6RRjU
# DATA Ac2PkH/Eysr8s+FcO8VzoVQNFi1VPJHXA9O09qIvJD/MOeFjm20ySkJHuRZyWo05ohPVNtbsNvmbEIyFw+YVK0tnOGoUTpn2UlZI
# DATA 1PpsuS37g1Dlo9yM/TIu9qoSJKlwS/zGn6+LCMHhIOeQfN211D0n7QblX4K7gXC8s5IK0rACOXsGa0BMSFp9rNYOVf8oDtnWpjO6
# DATA wQ6FmaskLQRTUOqdc5oULFagk/o1jPhTMn2w0eiRclNNQvbpcaiNUglB3c2rD/ccQgBFfbKVVm0XDOAvlATs02G+jW4d93V885gy
# DATA NFPqaIddjipTNs3wLTFYdZiDJVWsD32SMdA2w2hPTmydkD2TRFqtrrnGeFVwFumcv8fi84MAh22YuWNgNU09didH3ZM2+VAXM1hW
# DATA 96S4JyGqSsSSOH3/vsCsI7Zhu59MRDmjrlsiuq6XgCLodp85d4+/3G58FB9GfmYPrjhiCredG7kk/xjZ6yWHR47rnu9Z0UPWCdEA
# DATA ACvkf+c2xLpp077Sgt++c3O9tb2ztrOu42E21rfpxAoRJXggvGGlM2ZcpGQvIq4zlofzNrmpgFOjJQ4onzKH0n5w7NPaRuWbL604
# DATA MQmXOenmCFbtRoWxqi+PGxjley2QeHRDYpVwIj17jPRKgcLoaDzbDhJOHav1o4Nv0gz8dbI4ePXVV41ErGfZDhDfyhhFQpCDs/vd
# DATA wSRPNt5Z++56JZnknBgB/QEfZFa66P5YdH9wWIaIhmnVyEh3yY8mg3E7+SFsCbzYaSEfUFz4KIOpnWQUfd4l1CLM3tURKZbCMiZD
# DATA E24uwYhMAireySN3wj33jCr5zC1pawfdySRJen4JUF2k9BUspvSsaIGoXCWQ2bQPba/dbzGwJOqVW8LNl3hoFZ5ljPk/OO5SGnjL
# DATA lVMwR4QgdJq4pZXiQH5YKsoWV0kvbLUCSw8m14TyoNIhr3AMcRdYpOZBF3HaaE0ftEcdo09A22+xSpjV6hRsIsOZVi5gPP6ZXDBs
# DATA hc8f2DrKkWKPlJE3IS7tCQifn7BnjKclIj8Rox7/RYFPoWfxlclWSFgOhFwMKQ7oMCd7RiKcf4CwWB/ceyUCDWd7zzvOJaxaxH49
# DATA ffY5W7FRCQUcNRmSPolMhQgsKHhTBElsaPc5MJnyveulkoeFo5f37vhjXuqXS2807tX4z/LZUoWD/fjreQat3D/ZGekjMl/Eh8pm
# DATA pnB8am+1zEDd7RaMNfhC/A3dKyKcFP+7F5wdv5ryvAZFNvPYM+U6/Ua4b8EuIac1NuCLx0wCNBe43RJ6NIAcPywRKJjjll6DKwnj
# DATA oHYX95JLyWp5t7HqsWlYcTAreCb4zdTx/Ua8IlDMfkRbWJZb4o30yFBv9Blrk2Tg6PsxzQJ5nfX2SCl+pykGbKkf82FyvJA/E8X+
# DATA Uw5IZ42v2lkGCzp3j4/9RgrDFdjyPnC3YeQblWXHLyrP1+wvKkELxprk71OrkOWzQrkH7B4KJXPqFGwieOe6dvZP/VbEWXLKCTBB
# DATA wa7NHeH3jD+EdtV0uuG1T4Y/mBqnkJZc/U/9g+vPnJmUCwzS7muwFH5VPjomL6i1GPO3Jd9qtyOcBvVMz4BVKByS5Ycc7NJYSxfw
# DATA S3G8GzhW+59Ih/gRx2Z69Ckw4DzR8YQ+5eLcCthfStDhHD98ss3sFUIVu4fHecm2b+HE2GkNeCIuqBk08u42mtRuX82Wf1rsd7pS
# DATA eK57WTDLwXz+G8wPT4H2fv0DBRZ+GkRyfE0k6RP678fPHguPc9G5HA7Jq2KXk52Ib3qzaXpOjnuBzVt2hBPJjvuPKzTbT37rjW3t
# DATA uMLdJt8Ec/M/YEifUnDlo+e/eP7fhXir+VEhDVGt2x85rgUqEK4BXac/ph37CdT0JGSjvtAxLwLw0iyIGhMX+81NCRi0wGWFUVhZ
# DATA VvpnrorUzquLr11Vs3JwzPuG2mH/Ora73SNktXvktUJwqnvhrPyzM+KCTRHVZj+lm4+cEemBNYYivb24WExRzmvdd6EQJd6RTlxd
# DATA 1HVjLwpLwMpI0twv25RPXNJm6Cz/1YrS9VlsNS9fyT77MNBjBqRLqTK1bktlBpCx83Nn+NSxSiAd5dk6OvluEppkuayt/8SfISuG
# DATA TtM1BD16PzvNS7uXpB5pYs/+pJY9HKMqeD77svLls9XvnvVCC9JYeyNwN5vbuD7HxRGqjuOBdrqnSu99xqYRckNl6x96hLEyvxHx
# DATA dQs6rz2UFcnHVO80EY79Oa0BHUjN3KhUTRx24wvZuEP5r3LsbtGuRq5/rTkXXJo/VSiljEHtzqryV2Y+nYqz0nKKBz6P2LjdzwX+
# DATA fBHLDy2oBtsttPESVkt0kae4wOjO0irZVl/bwcV4xvBgnZU02hzbUyu+893Tx42Wv9mTYE4A8FAY1GJ8wIvmy/E4+6bOBdAPccVE
# DATA 7LlaJ8uG+IcoqixPQcNQ4c2eVhSVl2hx1A6/1AweFrniFPgH/FI5yX9FZjW83AmZIsFYKZiz36IzDoWLmhDx55+oq93GSLCYwYgT
# DATA TJxrU4e/qWZl1xzwPRq7Aa2IHy0pHgTFuAEoNqvypTZLFN32DrtdtFeyw8OMFITQ+ZLSHM4iV/OMSFc8bUzF+h788Xs1HuLztA9r
# DATA 4eob2eJR0XAJtBrXVnePB8jPnTjrMASJCwUxSE69ONZSJHrfJehS3EMEcKaTi3DvugNjtanJWqBRM+NQ2tTewFVMRZjGg02bTRJR
# DATA Con3BcQOUpF8yREpuNlMtJNEqknITQzUw4IRDs+dIlju/or6Uo0y2P9dZEBx83orKtkzVESpLMbf0GLsLu7VRhqtiJ5UlzR+UUOV
# DATA sZfDaovQkODX+GjEQOLq7x8JHHqnS49hTTEZAGKCA4/ykBzl2p0OPQGGLDvsvp9GrZPP/r3w5OJh/ynsfmRMf0KxWrA+X3AUqNJQ
# DATA JXyCnuJBoSNCAWhYjsC0PiQPyl/YMtMn1sLIOuzKBGIkF/3lF6gNB8NSuj/p9jCRBhkRLJvPznE3FxKCOCFoQhgQXB26OFFyAO3i
# DATA ga9Hw0GPTdx4YypewapvhPlQsz7uDwYmFhsU5hXoQ48QgrOHwTtQYZ8SH+j4MYQrhguxFo7QhvjHcZ5duhQLePS5L5OAAu9QS1xq
# DATA iPCmQQlT1O+nr7yiYpP1FrVvmRjVte8Pre3ATllmKbuLYcUkye/F+iypQKAsw1zZ9YiTKX/mxs2SYpxvCksdzmyB6l3suwU3oN7i
# DATA k8NOh6HyinIVXr1RwlA8UVPWMrwjnML/yW4IvXaFc65NjiOijqrkxu3tnbXbN9ZbO9/fXMdlRWoGJ4QIGeP0Dhhs/+A460x62Sg9
# DATA 97WG/L/S/mDQm7H1hAozJ+zMp6LPzWZSVIWmQeWCDlgzD/MhulFsCX5Zh5BPIbelNn7ZuWxlnlCP8Ge8djWTY2JrH7EB73PCqXsC
# DATA bOlTCQ92vKemX74Ma0vH4nKSXg9tI6HW1QkeZTOZdqZ9XGxG1f7r2hrsumiF9KBhZb4hnjJCXbw93NNXtrOJjf7M4i/xC0dbhg/m
# DATA VpXNZjy/jjGeT+KYNGRm/kJi9Gcw11NI9yzyP4OQsyh20GuzLOa0OJU0wIzq72yCTnli5UXsDL1EQDhxtmX6HD12JBYFZmhFUYS2
# DATA eWPa/S2uTQS44rra4F+KVEzGwa8U14OWPwbmu+CO93b9mTuNjYToTezyP3cDKVzhmKRcG8tUx08hoWsqB47QvNdkbXglsXWjzV0S
# DATA 5ln1V97TL40KsWkXsDJPRfhuyweZ4O0QXT0wPNpf7mCxu1BKeIPCgptM6BnpxOg7C+ryj3zBF5uau/fkTtP7meZ3ivq9dl7Vf6+e
# DATA V1f1jxV4ce219v6e80T9vcR+crqxOJlhVI+pMJ9hYMSj5GL3wxMi/4/YMeIniIeiXAEMnvrPgwiJ3YIFQEbYDMsOnTjTnhKNZAmj
# DATA d7T6v+H7jRIvwZ6bonGSPehmetEBnegEpf+Gj1mzRoopo8riDFHo4NVQehYV7QtPeFTYLTm1WEr+rLh39bbxvIoehXPlizVTi0+a
# DATA cAWlqyFR6GcQ1FFoCbGAeEnQjPni226bjP547XyH/7h6/nfioH9PxTZTt1DI9QDAdTKeUJ8dCWdVYVl+wLQf9RUP9ip4it9y/GvQ
# DATA vIlpDWCVTcc9SCT3SnfAjr7GG0XrM8gRLGbIacB9ALLzp3Q9qOuDzpXoXw0mdbVqB/iEUEKFK2y6j74ydm6lPKKQdic+CCDMDc7H
# DATA fUkzEnMYREdCsyXxl+ftRMAkFMGp3+U+5NqcnniFkTJ/ROcdtLIVXrlxLXZocsROzgoHKlkleSh7RZ8EvtKusUHPyEEAUClKbK8V
# DATA V5ld+DICwDrPBH3NATTk1CXM0he2ZnuK2dp2Ut+9xB0zVBd4hktmsEJ1ya4Uhl9afutB9JHOvlpsSDDxEyEGEJ4IqWJGAI6LDaT8
# DATA GTzLCHs6iIukmPnZ9o+Tqu7g30regMd8D09ZAPEXe4zFDZFwghAJol4HdJ90x0VHUswfLRdkaPopftEjMU+sBdXhRVkog3MkcC3Y
# DATA QI2542bjW4ct1UG0ZhjkwZ2yLP30wFj6+ef8pGmWef+xpl4MNVe4OxxUHeOWThPlOqTPtqEX+o/bGXhC13FTwmwuj0TpaHMV88qb
# DATA zeF/iO2TXWpjepNbOEeeDpTu9aTdBw68k6Daw8obJ0773Ai6LmIyc/xXuZHbruExzn1Oj8ELIZOrXSO/gIHA5O0XcWKzGG1+dBEM
# DATA 87/gyRWNuwIsE6bbtcWaC0rtzgJbq0VE2fX8MXnZMoYaexpPIZnTZ41PlZZPsILQGc9iTGLce5CD23a5893MvCvZcbbdcxhfVcsF
# DATA vNMRKJkc7AUXAoU4X4M3e5/EOhGzMfOyOToi/GzvGzJwRADzge7QWTqPUT7lAKAw4TOsPmthIFeLyZMK5CpJsAsSqwuF3rtIY/yP
# DATA AzPWN/Dh2IY+EKo9Fz9FDoMftcc8N/eGA/ClGhNjWgSRFB55LjOLg1WlDN+9Z8CTFK8+f9BmEE2nQ+hoViIxmz4AlY8QZIY+CyXI
# DATA Ah34JjscBJnOQToDRCKQqFzOxKWjwaAjw516PNWy2q7He0XMVbgR5wsd/V81bLR4z3DYqCi327QfehlaigcP+piysd8e5seDcWj8
# DATA tjGf0/uD3uREXTfGnWp8OkQVU7rf7XfIXMadbtj5BtHQz+vUSNyhCdP2QqHrTG/Np8gRvpAuLnE9bRsu+dEOuFSO9mTD26K2Ro7/
# DATA OHfJRjQM3hMT/SB1Ht48hMac5LJFpTWa6J+qKfc7EsMV5F9l68pSmKT8S12DrQlnAVVBUMqXcpT1snaeSc7qxsJMx0sPXPb1ZHUx
# DATA 0DRq2boPG3fUPdAOoXCGB/czziMJG5sV99IF3w10euaZ185N5Br91NFr0ma5uFcq3owjzHRsmXzoRJe5ui/87HJSWqyUk0tJaTWp
# DATA iuAHz8vBRJMtpWQHV86M4fTDNoMhpOLpUjGD0Y4pyk8m8DRacF2VHGzncfuIEEmljtrIAndupB5zqzCU0aOJk1nB540QSFkqC7pq
# DATA dsPsdVwoRExNS2R9lrouQ11lqKJauh88Lr9BL95otE86V1c/aI9Orq7CQ7onjjxQJjM7CnlUg+QbfVHFwloNXvrrPxkyEHHJVO5m
# DATA wzXP7dR/pfTo+GBU6w5MHqk6e3XpX+Fek2ujJQDqxptTs1O6aTNQQqlo+hs25iNhIHFpMXS3Qxe2Bc9n5sx4nGkfNPqjOhwNHp56
# DATA P6ss1I9sBzXLvS10dTMebuz0dh7sRoMmNrdXDTpYUDTqfI4YcQccy7PdwZShuqOuG2T4dhFbp/l3BONjqBC0FBtOSdTlSm+utpHm
# DATA ovAV/euaxexikT7EOlaJ9jZa0msK7yngaJxeOn07tw+NLVLziDFDB/7BMihndpFJlGPSztFBz78Bcx/SgDklEzstv+V6soAO8map
# DATA 7CSdbllwtOFN69ZrZ+pomXzexd/p9tVVbdA/NMdtdUCQRAzbazUSoIxcJJR7ugO8ViLonuh5Nopc3ZPIO3sK45ANciWM3hdwDOPX
# DATA /7Bq9qvMkp+xyjqiXEXgFe6gCuNZ5HKhHcreYb4foD92xa7bdWkDmCU6BRMT+1CXSjVjYqj5sNvvoz06uqWEtJtpdQi7XPBz3FwF
# DATA g5Q4r90YfoPq2d48o9Vv5ouLtdfYj4WHgoXx8PiZAju23xRCK5eKY3tt9xD1tKyuQBkGiCuMGR5U7PS6O/tGz03oA4/dvuLPQy0e
# DATA tdyIOKzPtWEKWy1HdtHFd9L0I8P986Os5tw5h+zLxvTayZhoaTQ76Anei2TEk6yAvqut8aDlD7nwrbhfrnBLNhcBY62xO0JN6XFy
# DATA Jw487nWkrLdl3z00Up8pGwlpStTOUBHi3u6IJzDzltTfmGeyCxrurGzw1oC7XDishnT9PGRK54ivmGu7xjrgTOyF9qXXF+p9j46x
# DATA vQaD0RElKjH7q8ZSmAvqMn2r67q7EUFdvSyHbu/+EbnQ8eCQz4pBKzuGDdSviJu8EsqR+DkTUwqHUQm4kJCZSh10FM6IIyAoT8il
# DATA 8hHwfayEcBnEUjioSsDZhMya257rnUAx+19Qi8RLFUW98gx5+0J7GszSqMi/AU6XqsH3eVXPX5exhEFSo3YXVuQuN/sut0pYyuL6
# DATA 6uLJ2D7aKps9Zm377+xo3Ii7uj6i73gK4MOKOCeRcUm95Z3iuRsoCGPbAKy9jHwbi0Zg0tNVMYaamEpqqjUmZhyp/9lNI7hY5lut
# DATA C0aialepumhKAtN57OBdXwzetxBTvq3CJuNa0yhqgXjAM2zBN4BKkHoOHBdCX+DOBVgeUT8LjRfU65U8957Ay2EmrD665wQxrM9/
# DATA gZFsKpm8wZjlNxYKkzH4yGYrQlPwHEsaF8IktU3plNzlm/TTJBRGhGlgUG8VKcdJ7dhcMMnhvto/TbL2qNclHktocc53dNbuWNUN
# DATA CO1xCDJ8eywIjl2ovHuSwVcnyB3nx+3O4IGLN1sLYRZcv9H6f6TXaH2Gz6ju839Kl9E59pwegDiNmkXwfEbrMY9RF5bUhiYRF1L3
# DATA NNRUgLBbVyMCu+vCG8TctBoBdIMRK+yDJD7Jgz7IYD0/w0NsazjaAvWh2x9TX3GPePnD+hMmwITijRe1B6nETitWrgMVl6KJMsaj
# DATA SEDu77SfoBVU/bWTq+2X/Oxiu0KP74WRXoSgRwzdLsMQSQxl+S5OAXhQF6LrFBs8xTskRBKyi9qPTWFTQazWvyRwhFzveAkqAlgM
# DATA IOZqBngorhtSFNWJt87XFiZOMXzKFCAINwLwiTsAn/drROEhHPYu6glBFHpqCQ9PxBLYjQQXNhVL9OY3Fi3jNVcyJ61IKW3BVnBN
# DATA MV7Z9NVP/BzDaNKeUZfo5CmMphfKHzIld4jnUa6c+KaQtOsE/sV54+D++xye/l7Fz33NPJgHpEmPDFKuk/TD9xjud7KHFc0JZmQa
# DATA bGuE6pmwObFsOK8n1y5hDhz6zxTHcAMbRS7fT5//VOWA/ZTHCg/c9LXkgoPGmwhKjsqd0XB7WUlUOopGEqbMkAx1OAlY8oQtKouD
# DATA q4uL54UD91A7oE9KJUoo3t6U2KDelYS9KZqBA3454kcczalRUempilNN2BEvtORavwE12U4TapvOdk05FNcTqfB8miuFzYm21L1k
# DATA AOn4XrIygRJ+OrC7TSdVxkyapxy4YmYN8qK0LAENQxQsI0Uj5siH9lIdPyd/8VZwosUKvCkNL7+uSTJIZ8jN5wnSmgTTe50qqZTR
# DATA yNsjVDZSzlRGc6dKrbpw9mvJOiUQQ2YBPssJ9J08wXodgbQeImAHNSIcBXl0j2txmPWQ35rl3W6fhTgfKgjafxaJy5e2fF5VIf6X
# DATA gxIh1P/8/vmal/qz+SfFvf6tEGNJ/7VO/8Buc9KmO4mv7BMWr9Y9dxYhQKWYksP7Yw9EyGJbbJgC0mgwjIE7LFZpdbo5Sb8lC9ve
# DATA 0m1qgiKY9orbxc1so9lre0HcvGDFdEVsCMJPzjYhaJW/5wZ6IcuDpkncqChXpExwxf9LmCGcIE49L3QJFZP5J498B1LbC4OCW/Fj
# DATA k9i+iF/+hda6UFdbeJZK8kNugMHofQatdpWF85tPalIFavgMglNUIyglHXWg7oD0IK2nBb78Vtb7hGaOYZWeFib5KuSYqlVzzRUg
# DATA oOKDPW3mlgfCl845L3wZtPjO9KGtKn7DeLRKajLqydCaQj/TOFFfR2XJjy0gag5cKfuKvunJyp0pJmheB2z2SWKpAGdPcUSVwrga
# DATA cUje+XI5y3gL4DLUUdSvbXTcuE5JKYLCwdpVY8oJU9f1gD+3oY1R6PyQzvPPrMAZSQDhaUNJN+n0mFtovb3+/cgx+J/xhp+wqhlz
# DATA 23KTIEba9TiagTOCCjppCyyAzQZZVDvgA2Vnsn8y09CGIiseTIDnpiyYt44rQCPRTndGGGS3ZP57N93oABPmVuzI3w04MlzHHnH9
# DATA 41HbQgrY3Tufkv264d7xKNl3NwcjDrsZwh8GgInc3zfvbBFE9DL8L3X9XKkCuQmhC/0cztmJdpaKX4niyOq4SFVccANGGElT7YkY
# DATA BSix2c0/6f4UUPYL3YKWv4mgoxT7m3hI7GG81FyQhoXg6UKMUk/oYHZY+zDGoK5i3jAiFqP3If48Kx3MN5Pl2RPXcIlfOQ7yRf4Y
# DATA rh/GeTEw21Q4tlKMnDK8V7Dd8HHALpemOICWXxR4y6PFERDDsHexL6ahGgbuSi+KVBnFQfuGcCr/o/x/XxR2VGdqcRncMOc262O/
# DATA QA8DbSb81bNfVxLBWIuqPR14p28AOlB8l+mgu05bRfh7RuQaaM/KgvNVotrnxOuzXMC163rVKW8eW19asip8r+ldYZ8IAtAlj9Ox
# DATA /tyyCwVbRbHxjMlnutJ4gcM4E9D0Asc/fvkzzPfUnW78Vqbwqo4iYjQYAyPEfotwyBqqil34wQHL8AebXC3OjAQMeSEfnBfXvWsx
# DATA I0QjURhHZkU+LWZYyjH9TYhnHTksUXDMmZHLu2T7rlnhMc0USR86yTRRj2DGVFByL9qgjdgUqR3VWXohSFRjG/whnegxE9l4p/cu
# DATA MEBlv8OFUwNitwxZ54rx0tD9UbezWnHhhKDimOKKzLfy5QXn/uzSJXhUSS5d0jWchynVK85xdBC04OsS9HXYIz//Y7hCmOXAv1q4
# DATA 31xWNTdcqiqLtuEBnqySeqKsn3n+gBOOM/peXmPssuPsYWllubygkyIQ3xXD6/O+gC2+eWd757tb69utzbXt7ffubN0kzT835EVP
# DATA WIXvbq9vURCFdVvqlzffdF/5tXjggofWPduo19WPxpnqxvnfGOrd2W9cWV1ZrhfX/p2tO7d3Wuu3b7Zu3nlnbQPD99Pj8XiYQ924
# DATA 1cyKpJtrt9dvmWL6jV/l9t03W5t337y1ccMUdjisyaiXl5xVNSuPR2v3WgOlrLfe27gJPVt789Y69G79O2t3b+HSAPsxycKBvLO+
# DATA s7Vxw8x1u3PSJScT9QJXLLqyy6vloLb31t98686dt2VDtN5aX7tJ1Ub3hWjq4aBi5KJsZs1Cu0eUN1zIPQ/b43E26lMA3g9w4kdZ
# DATA jeCpMzz5ZYqaa9YuvZK6DJ3KGymfV6gXaI2sveORUekefjLZN+UlsV+rkQQERlV22Gsf5U2qckpiW6r/cpMAVqGGkFxdplc2ccBP
# DATA hBgQAgTSAp5givjcz5RnHv9Q0rK8cgMgKTGSgn/1cyXh75fTe6N7fcR9fflC/n4EWKoVHtfRvUfSRIlS1Nywkl3KhmRHoHb8g22M
# DATA wtI5Np1h+xQt2jA4NEPU8G+0auXZ1dXa/tVVsbKpaVF4UBxp5HhQR7LCSd10075fduFz5N3u+8IwiIdW+0Y2Gm9mJ3hyfvhgvDnZ
# DATA B7r9tkDVQ0+s1/gT3uAvH0mX3WHfxXVnL1jH6FAyLyrJzumQ/wxWxZ7Yz1DlJw6QBF6sci8+oswCrBI0yHKPEEoGIWM/Ik/jj589
# DATA JWU1620JwulpPOGp7MzDlzVj0zzj/XZ+r2861EzPBNEV9vTLsIe31299Z3tnfe1W662dnc1t+hKW9LXV1ZUFqmrtxjtQ39rOW/A0
# DATA rd9vj+q97n5dS7L19sFJVn2Q7Y8Gg3G6cPu7G7e/17q9Bt+8tbZN35BBckQ69ZyMn639CYj9Yv2+srR8HXY3nC/rPJH4hnYckN06
# DATA JTfCFUHUcBGr2QH8M0rTdAH20G5S3U4ivRtN+nWqrZYPDt5P9q6jzZDhT/ABUMTmK6+U4H5P6ihH1PvZuD7pdx/qQ/oSm4AOk/S/
# DATA 5UggXn7lFfnw5eSDBK6mYVJd/xHMDLWyW9vDt6+8kloNUedPkmp1dgdF170A/z97mB0kdXHnIraMfCRr+XFC5ZPqEcKCZicDECwO
# DATA D6+nCzAVe/Ys4sq0KK14yQei0Vq5UclzfkYfNWdJkYKDVA7/9bYDPh4NUgOJgwgZjIgj3wbNyvPQ5TpoVU2//A7QP0rqRZCVyPqC
# DATA jCdxmvkpOYCgx8cjlNNjPtJ4HqqLS5qCKkg0qf/kfayeXBgWB69euVJJqCtuKvWTbNxG6DsYsfqOXR3U+OA8wIU2Kg1Q9QvULmPo
# DATA YZKM1cfoFoG4xS+BoEkCOBbiabCLaM+JxeXleQctCgW0rj3yxg8PZszAwTE0WaLBKyPng3Z3zFuAWLGSioLtnmSDybi5vCgdw+vQ
# DATA juF0MmoTugbwGe8Q3hHrxuBa6LR7IKJaSmmqRLtg4gUrampVAeuqLYhor42sd4g+xT0qRw3FqGFBg7Girt0TS0eBl0IBwOr4TXqi
# DATA MXvg1uoeogCSTclTSIgiUDKvoy/BwTFUUBvC7aZ1+6aW4CRhVxeTbztlPA+lbzeTpZWlxVeX5z5KtqtSeI/xztquGvQwHedLWVVQ
# DATA N2P1xvi+iAo/ax8KQ6hyj1fxf2+uw+WT3Fjf2tn4zsaNtZ11elq79Ab9C5JC8C6tqCaJ89x21g+bCQb8m3A4wWBEU2cZCZUZ6+FQ
# DATA aT/wHoSLoCZOTXneq22uv9PCYbfGAxAatujvEnYCBItyudbpHmW5mgLqNbHF+CXc5+jTIOA+LXkJtxo5DyCRt6az7NRQE9QxYpWT
# DATA D7i+d9e3Nr7z/db3riy+BqQepgw2+Y23QB5yvgQppXsyObEykOO3O7e2JYoI/7y/1FqWAJl2B/YcbmIkBjW4tQZjdPkt4f0i9IGp
# DATA yzFakJlAIBkMin9bV+aGWAmvjdoE/Hi34aGsjmMOOgiPIZyAmkYYXx99kQb9UildWn61tgj/bynVnL0hZzADpWXE73hYqi1VdLeq
# DATA fpcxo3g7B97yQYGfDXZCTeuDUXvY4h6V4Au2YQD/pIhGUwucWCcwc5NRkfLD3DHOXuNPkA4Os2xE22y/22+PYBcMRifCoOv9hteO
# DATA 2rjFzbiZQRiY9kN0KnYgAtEpA0PofqJyOtlov7BdqkwuKOfHR2m5sDU1hDzDW6FXOky/u74DRBBPYn2ptoQC01swTY3kTM3WOT67
# DATA oZe2kRz00M8KJSv4P0x8SeJKuTxtJpcXF5EYdklxzl0AIny/BEysMnKUd5f2cI+uLi5Ony2+TBi8yJEMtaQqMsedbRE4bOFjA30w
# DATA fenDSGZ57rhjujcRHQbconkvy4al2rIJInIL8oK65M3OIy+r+SFB/P8hscCHv+KcxCjgYIDfzo1N8otCvr32Q2BjCSAJCFOFmyyX
# DATA JenLHyUhABLZn6u0LyHFRbPI7zjrF7IrxO5W2RakOBElQqAtsmR0QXkXnb+gTXGzuoTnS9iA1vhgSLuf/M2E32j1BoMhepJx6GAl
# DATA QcamhZYhvH6deMJZer1xL2+1O51Rlufsy5KipNGYLbUAXU3IltVCXeXgYNAzkXh6QPGENa4CQhd25O/IYJmblm9nsUV6qxxSyCiu
# DATA VnIW++Rc+W0HzjCWAUzFxP2EWIkv/dv1a8fa5UypUjhDPxaJaC82lAiMUwib7zDdbcC14Dx12MNgHlDUcKZYh9Y628Y6hG6XhFk8
# DATA NBdJo2BqqC96n/QI9g/FZzkwhynnH6LHZ9LA+XUUSfHykwfkFGt3QIWnMmdwgZr1N3z9zNkQK7+1RlDtf5Nyp4YkAKTk1Cp/NGmT
# DATA svsQBFhlj38F3+DVYwh4OTk7U4Lr6vLS9eRcO01AcTyV/M0/XEp+cGZ35Bzae6PUYKfZ8huvxCpCNQJz6XywaX60kGYfecdvINwa
# DATA hhGBc3NtcUoCFZKuJB72qVbfPUooM8oTTGDoZBGSqNmfC4fNx0Lds9aRaE/Gx4NRd3xqzT+xtLpXq6srbPY5TM3s6kORWhKLnosR
# DATA rg3vBJi8BWvDqJN2bdHfMXYpOnYFRYS/IcV0TqoMW0Wxurp6fQEWaGFG67HmnPppHsx4C9s+M3vynKocsPUn+YfkB/V7tQdZr1cl
# DATA bCjWfIGw1etl/aOs7uJ0v6J6yhZ0IMxnrv5EeuAcz9NhRrrlOpyWbt8q0M3b+xgCwYIb9NR6OUbGjRwbX5mMuklzdXGVX8r50AOo
# DATA W/t+ZfFaoqwlZ3rLnL8yyn40yVDfMOrSucCZN2eDIQ89Fd9ls1EuJ+4+OQsJD80p0Dp9leUJyQm1Zfl3RVYGiowy8sY9BnILvOv7
# DATA mR72jC0DZ9rbMmd+Bwr2hL/42AtbBI/c1VCzK3Wb/ltfttCsUPD1cNS9D6/db2dMD67d8sz5wG1Xn+SjOkzfKGOWon48Punxe1j3
# DATA AQXzmE8yZClbhH8P+yipw39q1gedTusYpByY1O9Vb7DkXEU9ePUOm8OAA8n73cPDpN170D7Ng6+2EMdxlI2qm4Ne9+AUFZDdg7EE
# DATA GFUfHGf96sFokOfyxKlG7+Mf/ENSf4gTgE78dfucHfS6iCECAllrf9A5Ze3FojkqR6PhQYvVCSzCwTlYzL33KFRMe4/cNf0FR2ca
# DATA A0ddJAYufhxhFPfu1UpvvGSRFLqaOln/FMMvr8dPsHfe8T91PvVyYPG8Liyw0XNj892rrdvrO+/d2Xob7zTdxVZ3eP9qK0Pbap7a
# DATA hW/cuf2dje+iYZnaTjuwO8npNN0fdTuMypf1iRxBFavwQhhj6ylmXydG2q6iNRhS9qsz2/Wvn43RJabGddeO4KjAipMuU1WU9tvj
# DATA 9Fyq0sA/Z64/HZatymjgkyX8wM14ReMVeUD5ndrGfUxZhf3vVJS/rh12MYdnqQzFcvS0AZfVW/aLLIBuVYUCHDlmHDY2719tcHI1
# DATA DnNQtqSnnCWZUldLEhfJP6C9rdnxzHMBhR5Etgk6oEpHrJhZVG5zBIR6uRt+u+cBVg2GyltUfc/qV3tHRJLPlmKlcePJFuS8TfKD
# DATA HNGc8vb21AhHBtTS/t+Ub6+ab3EvR4o+RO6y3eMRuO8o/zO9izXpjW+2u6i9vXnwS2msYpnvwMN25jGr8DHjuvGvP6F2PYVAiHNg
# DATA JzAWmb0vJ2rp6M/ozKhoIUqZ7cySylElBS4naQt1CuEm5GxVs4tFQx3kjD2lZCA841U5P09ni6+2Pqsgov2JDtEtwuyLpcfQ6Q2L
# DATA 0mPgqfkmfJBnI7k5rcpWoJ3l+y+TSxqR2CKnWZ58uw5PGvIkIZ5nS2mESEYFYSfiJ/+EtFJoiX/+YwGgIoiqWS60IEq20aPUx/rV
# DATA dL1ckD1bfRh1EbRqZX9IkiEtP0hVwCGP+itL6DQ1QVXnxa2kciOl3Na5HzIU7bl3G13kRhIjY5hE1wTxuVMX3SL5aX4wDoGW5XFw
# DATA hURcN7lkoZ+maYAymVOUepjIXOW0kNKBGy16sngBvbA/7hH5vkeBbvdqtcv3akqeE9JLflKkUxqPFAY+UsnFNKZBDl2zpDvKN6s8
# DATA 7XjxCZKVkAxIevShdznlifMTD2tfdIUIZGc8Co6S7q9iBqxtHbqTWbOJRwDDHQPKHVesB0c2ZELOzglySPUjt2APadnlTcxxuat0
# DATA Ks4lqJ7DIi6GX6lrtujrowet6RWEZ1KVRzysMW17Xfm3k8VI5mC/D+bDoHdQQXxmL3DWf2/6UxiDp67TGG/E07NrJhZ9ddHAtlTR
# DATA NU/5zJ5R60t/qGENakOyI7pepynb0hDS6Jype8ERAtQnRgYI2o/x1AThoYbVSBbRVcQaKDw5X3CcoiNMvThSq3ZmXOuhl6Q+sRhM
# DATA EGGmFiL7Nt5YdEcxJ4XJnmFbPSIDAFmPSDkKXNRHbGsiyEBCcFE3eYxkhblvds09jdOpOrZQdOfEVi8cdMWTBgMpumyFr04XtLT7
# DATA El4hznTFvysVMCHC7RHRtYLfQvaxxv68zm2hRz1tjWVtnY6bDqh9xoJxw0vPzZEoHsvkONyHIjsmdul1j47HSjSoyHXVQvVWU4Lh
# DATA yXkPnpMDH35Xxx5gYAa7yBHggyqcjQ/Esa7ObwVYSaYCOzCYjIeTcak9OppgyIAdCB74EUgAEofjyY/aaNI3XyPA2RBGmbW4XrEy
# DATA oqpX/SkuBUtXLFdl3wBsVb/D5dcfDjFj+AzezJwqtMr+3OWY+aChiKS7iw4nLkSejIlWCu3k32B7KjGOtJmPOzDOGioKh6Xygl4g
# DATA 3gMlkrMP2xghjVxUkLjV2ipJPdGl4W8o7vO+LubnlDHGI2y5LRqaaQjkz5q4lYdj1NBE7N3kjlL4yXCgqcM+KlZR8KlUu0gj0naP
# DATA gSfl2ilHNUoRjpDSP/6YbfjPnlxXI2Ouz8mfaUTZB+1Rh/VD0mPVunmnDjwsKBnALb9xOW+7aXdIzr0/pP+SXoKKUyzg8eCBPRzl
# DATA 2afr26W/aCL4L6R8/JLSpEyU918nuy9OltZDyn0G1U8QiDAXh0D9y8GR4EoL1XP25BVtFhkEV2UpBLyOW9ZGvbRNfrdLw9jzN3Fx
# DATA dtla42+qmA9p6QqmtNL1vbhg9/uE7uaPyUPjH5G3e/5RdGBKUzDnVi7qUMFODTsB0z6lG9aaa3+KMh+YURtm5jXeGtaeZoUbi2jh
# DATA GNoHSKdb8C0PYDktntGttSrlUf3w+U8J9fdjX8HRz1jbR9JiLaQlurHmshHAPktu0nVm9Xm+Q5uIj30lEW8+mgY4hnw9pha8F57H
# DATA KjqItZF/Tc/OattkdaqJu9/5OaKBlZavVZBBXSwHoUl+xLzdiIQmB+3BkR+Nud5KsrKCgrhNxKxcXmq//+D+G6V7ncvlezX7H6hN
# DATA KIwMOMwvwXVhhhs3gxs9rx3Bphkit4S+XTJXRatcpXzSrDv0l1fWaR1NcVmyfO0y+jIpMKnl2spKbemyUc5bvEvsXhLvf4eQ2p9Y
# DATA V4szXGF6WCM4vDrGE5iztpu05MXbV7qvPwpO5PXk9tqO7Lnf4j5HlQB5bzEHAL8US0ZM15TtGensITA7D+Baqar8Tkyj+4cyhPi5
# DATA LR6O+jCR+gJt4+dqCPDwiasIeaLhyy906MRBLIo0NUVZrb/Fe05fluYACU+Nf/byyFm9jfbtc8SgJ60WuqnmFuiUaKGpgajNJ3ZV
# DATA R1vv9nP0FU055wNc0TaUgwZfcTX7BdlOioxHYmuew3B0kw1HM8xF6yT94Y5wLT6zjUX6S9/OFBbdmGoQukgGFvnxAtWoZaJqCvbY
# DATA /5cNSlM4mUKTgGPiYX/VJxSn9xiPLhV/ije2huN4AWDl64lTvUUYtO1Bpb1goHrEJ1QCsJ9RDqfY5P6MZzWjKRFAC4wSQkOKCObA
# DATA lk/GA5w9vmMHh4dpgaGZSCFyfF+SpwhcoX01C/AVhTYSNfwE+RAMb/zYxpz/jJzcIpGKHoxQDFxYQlyczNKV5NL05Fu7e2Ur1ofG
# DATA jJcDDrARSl7zuQSIa4OP0R2Nho1oLOLfvUA/tFdypDqlJrhhZzmIuIxrNYIOXK0kb2en7ESOsQTk++O4N5pJ7KexONmwSXTqLmVc
# DATA pWuBybjF8BOBsTay9U9hk31KZgY9k9eTYqTz+IliZFedJpPnvJ1znMo30sfUBrzvj0vSHDLtyRqcn8Z0ODw2MHt2yec/Q4dZDuM5
# DATA JWUIdDHYRXGfFCYph0DejksxoFFtStdIazrEJNXRLs10ZXFxkc3uD0+bGnmJYvzYy51K+1AXBTht3mNyxIcWlqgFOgtA+luEgKD8
# DATA 7TkgWD/lk0APyfmWAjBT7Yyd2u+4+tXVFfW0298fTPodeXGN31yyP/G9/XUsY9zlv3vodcWQWbtLdvxiPDQT9+9j2RkSQmeorxta
# DATA ZodiOu07zvslN+srQ/qQecjp7kvNGZ37NXkTUYw6536wfJBJ645pITy35DmvBt+Uj1knZg/VWYw/51Cj/tjf1FAKAZfcPnuxr9pK
# DATA YB2/yIoVdikSqWiyM31G6dOesFblz9Jd0zWNVrNLcSixRE0SA+Wf38jJDbPiYEYnboJTOq1E3e4lNuX5z5K1zY2Ksz5PER2DUU0f
# DATA Jd8btU8NcMNXkshJglIItsGCJp1+CqPoCgVZ4OYMoRGZ1OQvsERrvR+dg2kvfqKDniP9D4/WtcWpvTWdhYLzdKwg5mHOjcYbvnDj
# DATA 6ZFxqgULcWV2DNNfePJrybN/9pMtOb5jEteBO1Ufx5qV7cu9KyNpvn1EYJV7hVrFTGsg9LXWbr6zcdvFfZmP3pn8LREG34BjBzgP
# DATA Ht51Md52MXBOb3B0xDqJM8s3GfUTDKGMMs1QYd+egQzxsIpu4FhoZZHgX/ARFYVHV1LxsUa94EClOgcaNkIPqXTS76F0mI8Hw2HW
# DATA Ie0KN4+pR/mvAIGp0EVZ5VcQRMqODSV8HlQz6XVPuuIw3R9If8/SfHCIPVtaXL125dWr0KHj9qhjHpyfn8+HEA3yhXJ24qELF9gU
# DATA XjDr32fseULcNktaTzBW9n5a3ovqdymcs7nrxLtJYFGDOMn4Z/cHvckJZgwQ9M0qB0Czaz060xtQTkb1zxt1WOU6jKIuDwpq7mQY
# DATA gJe3Bv2mDRrZ2RdP9H6HwPEorbxkoT2GAzo+Pk3PHTxJBgOd/dF5tBv8+uA4A9byLB3DDkP05fTGOzer22+t37pFSvDJqJdUD/Nt
# DATA iu5o1Ovo999DphynbqnOdVDODbIJwJyQr/siKfzEgkybOmcozPGoSyjPV5kDHY1bw2zUHXT4LOQ2MGZIUwJUSsRYGmLAH2MXppqA
# DATA WDYoxCJBCKj41tIAcI2l12rI8r/gJmPPjuMTiu9opleWlk/2uTYF8QdzvPN3OMy7OzdwHc3+Uj00URsW+uuU5uZZwOFRq5uj0v00
# DATA qd5NXnnlzMHRO0+qHefhzTfPg8VcmbWWy4vnZSdCLy+Yaz4xcnAar9WWa8vVdm/Y7Wd/w0AAjXa2uNq+sri8kl3rHHQODq+2s+zV
# DATA 1SurywftlWvZUnYF6Mlr++3OtWvXslf3lw/3X3vtYHllef9q++rK/vISmsrmPbdFEyvWGOt7simJ8QeOHf7FvziSFk0rDOHFT4GW
# DATA n2QnsGeqQ4oo4ncZHMmxNiJhkA73C397XZN/KE7HLw6nhS6MV199lV8hdcO/FgsHVLxNDLRw9aBHQLfVfI7+DPGy+dN2iYVAbpFA
# DATA KAVT6pA4IorqgESJH/3raNxDMd/z3LXfMwNXDKFY/CXF2Koodv9F4HwW+bSpWAp0jApeI6TwtcUKhsaeFyI6K97QFhzYOM7Or18I
# DATA +6Tx3mJiAz3U/B1Dujn811PmFdMo3m++ayMcB876e3FaEK5RuHuZa2meXbrE3+4qPob2XmHYQCMWMxC5AqdQevt7RfWRMzzkHELO
# DATA +9i5i7EcwQoj97EUPbZxBuHFLvrpp5+kGUKuS+PUIz3M0Ij9slz/ZjzY97oKKRI+4OVyDRHmSqPm68pXKnvYHZdGtcH7byw2lsrl
# DATA 2gHZxEtlrwS8KqJfDpW5MovKLC1HGItll7GQGwJpDx5xzB3l5dZVBMcikIZaa+bu3HNIe8hOuKyPbBScFX5bcCr4bWO5trRUe02u
# DATA xoCL+O6dm+tv3v0uDuxk0ht30a6OMCGLyFXIzkuvYQA69hbIR4OViurP+qQznMZWxLng4IzcwK5yhhjC3SMXRup/Xb9CML6KzEgV
# DATA J7VRx/+aZ+KTWed/bWuE1bhK5HVmVUQZv7xq/CxgOkDyjAO1TNaTxM4cpv7EteYGMW8c/2U5MWOaEoZIUUsYWXXWye/uWe4glJ7D
# DATA OsWRpMFOITqSc8tEdmBSM8Vb68V5WOGlmw4frTUxRrKXMVambA5gHtS2iEYip5Uk+AaE19z5aHBUzydDXB1C0o91OaTcaI+q4zwo
# DATA 7ivWDSF7BV8fDEaZTtEQ+xzX0S21F2dtSBmKaxjbR3uBssvXntJdwLA91vtyKAWpfbunwF2CkREUX/GSjHs5ntWiC94CMyqiXPS2
# DATA sVRbWQLiZUhXbH8uTGO7Y2Cr03YaYxKxZ7WhQwwrQP5qnbr43VEhokjTSd8Lzt1Fa519RC5Y4YMHD1SFMXwF7ONeJCbCV7JGAtGi
# DATA +yCy64ohXn0YMU1L7RpflHCf/zmyZJm+zs6TFSTKCrdlJKc68pBeKi385Vftp8qizEeRPFk8icLDCUJnw6YjfsWkTNEFbRyeaNYR
# DATA ti5L9pOHpzwXD0/D7nL+rUaijCXp4EE/61g9JXcKtVjlOZWB4lhgc813R708TDE0FQD/QmKhnTT0zGl5k8KOxeXBfcNjD5j7aYfX
# DATA qWAHAVLuIsQu78MJ/FnD/6yWymUvIiuazFwdvqlSWDnCdTjjtQFum64lg81dCry2ydpvxyBW5iIbbBDzSjlmshkGnkZsuFjsLSi1
# DATA JYVoCzjOcO79yQbY6dYYxxSrzGPlwuZdWF5sP2aLieXqsJPM6awedrojROEpmTgR+ZzULSjF5AjEWeJ0iHgW//a9nZaT8QJ/bK3f
# DATA 3OC/KM2DnagB/1b5F9IyOSVJGPeZmwwDyt3c2Fq/saN+BcksKrFsFPjQZMWBX04SGzcHkwI/QSVapxXRwrBz0gU9yShlgSlopQcN
# DATA XKy06w054kQ6AMwM6V6QgZa0DX10We11/z5DON52ZyF0s2JzcdN8hG42ndI0YGTiwlX0cbvnJyCQ7uqmlXEapoQbI9qsRzMFlbNg
# DATA DsS1D5UCLWA1UJ5uefmS3CSIucp33Ij5y6GtO0qbJN1gZKKbM3eBFQ8gnXDz6jVCF94XyZ9oOUBfKIeiMvVfwEvW95XT2cNUIGwU
# DATA cCMaDHsANI5yVxTkUFOp1X1sjqlJ1ebOnYWIbBjj56f6qXgJds71IXYStAdcxplNQ84XilEFVLqsaIh+dxaF5YtBJe3SM2hIohoX
# DATA l+RWYd10Uc794cT02Y7eKgo7pJImcdlLzWTqRV3INgSJH63LLuwg9iNSunxBmALWMuvE4iZ44Jcci/BHiUX4klyJP4xGPlPwIY0d
# DATA RZNEBx4q9+ITytFg77j9DFYe6G37cIz8ZLvXGzwInfAUAHSMhNgwWYNeB8XQB9625kbKjnKtRC1qj4ZpLdjQtry62QNJAxysvoNX
# DATA HasscIn4v7TrKEymoNDOMdWNJNK4nTsJNznMR2Nh7jMTHLEZm3zeOYtk7ottQoTG6AkCwktNPcnxM/inTp4TE0sSLDmDc1KnA2DP
# DATA gTXIOqXd0gmvNDotYzi3/NweTEYH9oObGQZbED23nm69l0pacIpskwy171BzQEHJZVxtXJajc9q/Ld0j/sPsYPltbV6cy9GghzlQ
# DATA 0/1uvyO6LmJJBnlNFlr6s/7O7bUbd7d3Wlt37hANJzcGrYuA3hoXGVKHcOU4pJSshLpoVb0SL3XLhYr7IxedGZl4CfFbwh5Q47Qh
# DATA ANQzBU0uH3D130ruYGzb+DiD/xtleE8op5Zhr90HUVRUA9LiSfs02c8QATLr1JL1+xkI7CpZplRIJSlAvr3f7RFCiWTP4zxYfN5J
# DATA sQV3BtkPkdoSuNd4IDSti+FJCyrjKLsH8Rr9qTmJVZZ6qRdzyhg3LNUYHcaQ3k1NVU5xGTB0XAkS2s3Uh4RAl7RWU1WAKR0pvgn3
# DATA nnm6smfHMs1PAvjr5T21f0jGAMliZ73FMsudrY317Tnry+mYKj8wrnrJU4yNsh4c2/uUgZqKmxNQU+9a4wEfKJVf3ZQhTj34sJu3
# DATA 5vrWZe6dDHXSK1xb9DFVDyihZk6X/jKHkLsB1/eMqbRKCjc6ENXddvUQAajPVpYx+tqtDQEQpC7n8RKxb/EV2FULtReuRXiK6Zfe
# DATA t9YuYkIf0IEYeUcjN2KnEQg7Gb8LoVdcC99tPr7viP0T5fo3YbPCWpBB8UZ7uNbpyF83RwNCANgcde93exm6ye05V6jHoRhuj7zu
# DATA w7q8wwR0xr5oFL/dSM4oT0p7WK5NhsNsRJsPpw7jO7oPoea1zZZKOt4eUmueCIQZJwJCo3Mlw13jApThImBv+MKRfuE/5rKhX9ZV
# DATA E0ksrEas+CKpqKmrTz4Alt/YmM7npwR2EzSVxW1UL9wG1M/DnDl3sEMtSl5cMOqfHPInpoKG5paRQY6fMoODW2A4aJBxAYV6sSGk
# DATA EesXpia1rGTRgqGdq4HXv/XbQrSFu5bTbBFxCVUIVpiPArWZ2ylX4uH1e51JDXexVY1fT63dPziOZEPE+BYnG1IyT/a1559Itkp2
# DATA NSbfGjcsQVQbpQsqIspz6hzwKsQWHEAjgR1Ugj41MnO8iAfyEew+jLT41IoGUd7UARjlU/UQZ+BrkP9s0qo5U2/cNlMrKDkHvTYr
# DATA DiIaCrJ08JfKtGR/aokqpY5hrUMVF+VKt0sQkUDgGushbpZxe3TEmU75L1vlahWtjRgEJ62zfa1O6zaf/wR33VRltSCtS4WHuhfF
# DATA HI6lExNVDRT1r0mppJk4ucUdWSQAGdLzyh+XZ2ifFF+N9/TDcYlvcpd91CvtRjMKZ03gnbQq9EDAbqhtxk+QfrigdJpzk/Zl54vY
# DATA 5ci0dgEC0WFUBt5WgppC3zXivGHJPltmM6qjyuXc0ytYwPLKs3fqJGtuwnf+xHmmpMhp6YGL6tuOTEUpNhcveR+yJEt+iDwDlsIi
# DATA ttWdOgnSQ5xgWexTanmnDZB7OWg4DnJcqGQqiFD9vTB9EaqkqRnfprKXFgIRR+3RRgFMbrBZzTmJbNtyMV6epVyNnEbcmcw4q7r2
# DATA 4md86ryhs+fzD+HaeqwSmSFrzPFjXxEGuz9RfCUI2acrjZIbCS8N/8fT53WtbNI4NBPb5F1K41IG1mEbNWvHmaSyxV1EKmR9bZCN
# DATA Xv7eTTc65Ok51VJPmVn5Of5ZJov/kH0Bd8VDz5DWimbL4wQ2VCwfDDAbIQnvuxEyN+XCw82kaHHTpnPu4kcvn4LS6HiubiDHe0j1
# DATA cgbd1uRNsOdwMqyRFlzINlqocy8ry/MZk5VGonRNiibzughFRL9N3kMNGbFF2nEr7KqV2zMV64rU+pk6rKrPHdRGrAuYUjjbOaLp
# DATA drJt3Ic77dFG/3CANxy6xtXkt4Wv2CI7dQZiqGSwLaHBuJJgPk+Qf224xcG4jco16AhlypUS0LuWSWahamntn45pxhZx6bDKGsaI
# DATA uHDl8jB5PVlaXF69dGmZ9gU1A4+uJpfU8xgJwDGKjkt6YpL8om0w6+SkHsvbh1lCIVx2bib+olbYc0yPiR0xOIeYCAZzjjwsnCAa
# DATA UDifqqDPsJGXH1AGU7Eu6TV61J/0Bv2jb6ZhVXlR4/mwPcqzwrYl0ToVSjgbCtwubJ8G+Z2Ux6TjNMt10j0aKZ6MxSjy6jkYW5JU
# DATA S1pCn76sfVLRRwFXp0XL2VzWG2QFDRqYjoVfLC3C/6SPL7/88ps4MQknvmHda29w1D2AXUabhaXf5MGoSxBL3f54QBuHABsQQuI+
# DATA dhq6kdWgsgWH2yTBy75q1SE5IFrZTBYXdF5RdQYHcMpL+Ndg/4dNNTz2FBx9kNJIu3BGm/4hJmgQmRZPfZmphKvBa6Zx2JfLzWTJ
# DATA RUttc+pn1ghSFTWSwVnn5SshuJbX7YnG4xp+DVJqex/k2Mk4Y1E1rdVSygbbDrJfmh10t08HtR+eagIQRRgnbJi7kUZRjqUX3ZyF
# DATA ZMWY6MeM2pboCYNHsrnLU3qlN3E/RnCwnrA3Uj/nbGY0cPvR69YuTqq8Z4p6YJG5gKrpg5RQYK3bDUfqU7ct5hnE+SxdYuVpbBpt
# DATA wc3T3kYFpakkOcsP2kOkALDVOlFpzJ0yWbyoqdmawmnw6Hf7mok3nNqwfYqgaR4lkl5GoMDsSXATzC8uIkIK8qi5YKBE0s3P1Oox
# DATA nYAzaQ2qaPlq3Nyf0g+8bo8n424PMx6835rk7aNMrWbtEO1H33Z26OXk6mrR9WuhU8HpODzsHmCuL0yN9z4RWWCzThj22jvQNt2P
# DATA yp/qVpbrgM4r9yocDX8jmQMusCFVZnP48gTOvwHDVf/7VrL+8KA3yakwJqLGAzQcZfdxppPOhL1V1NnP2asKOVF1gbBb1kIkuTV2
# DATA ueKsLN0F6cP9lIg7A/o1pm7Gg2PYACVaf+tMkLffXyeLg6WlJTalLA6uLkYSGbDhjln7oq1nkn/r0vHztt/DpLiWtagNMmIXLTTy
# DATA WSW5euXKytWCXM5Cb6iW4hTNhSv5AGZsPJr0cTU6BTmqeUZruDRZiRqKlzPTUm2SkamgrNR3CPvjuBR5ndcO89P+QUmVg0nsDxTo
# DATA pwaJghtMO4IMT2Ncj6U/VtvGob3wN3uSW8itaK0xXmPodoJCqBwUFJ8o5WtVPM6jWOmbtB+xcjSdI9530367sblOz7PRyH8u3E/3
# DATA hLAi0CTdRrMSwaOPSksY0qmKv9/t9aziNQ2eqr1b+TlJhjLJhAcGRbSB0PFFDIDgp/CTLpx5xdGTWG6F6/QPHn3YZbgFJyNfHSVd
# DATA kpcxIHoaqrVNPCh1Snxuve5020f9ARz1g5yBSVVhaIoP19LVlWur5VonoxTp6WR8WL2GkU/YlRzYR07um0ZbxEr8FnXIgSr3oN0d
# DATA lxQE/rJFP4RWYrzWjcGkx5zVIQi+zCojsSAezx6D0Td6b5wsQzSNgV8R8m3c5Jxwd+mNdp+EDrh0eqd0sKy757p2drCOCBB1inLv
# DATA KJA66ksoLemNjlqnXgbUZpMfyElRXs8YNmCNUnRv2GjP3qy0uQ9Q12bvDQvdfzjAXRO/2wp2lv0qWEPxP+63h/nxwD4UpCWF/k/6
# DATA TTdhAufT4ELNAhplA6+NPVWGb5wQD5O1RPBb1LY4ab8P8iJfmAgcQzngmXXbh3nD6FbaDj+aALsEdR1k3SG6z0h9B4PjjJSFamy1
# DATA ZAvmjkCf3s+yIbPKkZXvtU/hv0CGBxNKpcIjYcBcUjBj0gibuBowXTVQpbvb26uwS7EwYfPml1CHy3TKwfbVnRFiodF7xa/IUr9t
# DATA dASO1u9ZYrsRi64cp9o2yW1N+n3igQLj2b9rSHONbv4VqlIL1c9fO3ZCwVKy1LGULkZ0r58UIRTxIGzPcc8oKjpYqzApQ/e0rRB/
# DATA otwiKZpZ4KOHwkYbt66XbF2uaO9fzIkEq/ds3xam4BeEMaBAtqJWVm+OH01T8KdmJiIygZYCLGc0O2Va0Ul1+QyYYvxgV+kiYZfT
# DATA lPNDVy3usuRTvZWM4hcnXxSyBW41XN9e1JugcFb/SPkdfj7H9Bk9TjCJlnM4TlNHss1aRNM5ZwGP5iqpsYbCjC3fEiT3NDcic78z
# DATA BDGdJCoUKCbd/JjoYNLez5Ha9bKjNqVsxiAbtzKznelCY9aqjvApeJnCnySlCcuS15LbGeblzh+QLw9RSxD20cXDl7em3PraLk8D
# DATA ZU7DMqrFXhd6sf5rmLPGMco/jS6uZdO5zs5QCNj5FdnLBK6Wku4SpPSHM5Du4xo8dYpIGYW+VEofeUn20OioN9gvpZfSsrdjUZeH
# DATA HBbmAejhmpUCYValFXBIFs5bSb3Rbh9uBoLytImcmi+E0LT/mDz/R/KO+AM6QzwO5/Vp7NBMUSlqrQYOGtaa835bIxQVHEuoRRpG
# DATA Ut/apgBL0Vs44N9MMfPxjnj8/GfPf6rMhDHHF9pjtCnIWdolyN4E0IA8WTxYLDULU6Vz9CzSPgUxGjuFepPp1iHTZPCf5c9UrhBn
# DATA aTkqjzIF4DrKNCSAJOOq0Y3i2AdV1DHyKtFvnDPDPB3KUnhwBD3dCl5D5Up3MMmxX9ZjoGSoVjkNThSxhsgxlEzNtk8Cv4/riPnd
# DATA nK53XLglGaz4l3QZHrFh0lXadY+yfOyVZZCvSOmCPEGKtbi6ek4CBVY5/aB7NyHB6Su6R7CYDIDJiXeBvH7JXqNo+f5UCKvGyv0l
# DATA wl8G2x2dBK3JoEBKircnZLw6vKs/HLUJ9CvyuKoSRZ2zTKhWjeeHMxTTxt2f9Ds9xGOc2zXS7tVLs7d+HVUiPKWFM/rP3rQ8UZPy
# DATA NecdYXb2qco0/ZgTrVm3FLpwkC8BTqjL5z17RCkIsJqf0DO1DBb+KAJ+UkWP0SnNJJOXtAeP3cQnTgfjG0ydUNlKFh2GU4N/tXiL
# DATA euWYPZ46Vf86V4o5Z25+pbO1wKApfQO8EPorl5G9CXUGtkFe06FkfTvXJ4qVpI8DPo04ki4mtrUU0+iqnAwHD1DuG+Q5xo0ha3XQ
# DATA HrFZop89sCpjIcFyukw2J/s9YMGI5XlwPIAWlLipTIft/mkiuheMOqhZGh2upcuQyxbiO7K+mEiBNq7NWBBXb5iJ4F6xXCDszyRK
# DATA x2qQ8vA1xb2aovoapNmkP8V3HnUXmOYpY5NBw7dAUCgTablg+kk3iO1V8Ned1tbNO7dvfT/5gH8pzl0/uH3nO3du3brznrslxzHi
# DATA q9Wmpkkvc7GvRLG+ZJ2W/SXrO0jn2wJJH6Tnklw6gsjfCCTJPyk8SAzmw97g9IQjSYuioL1vTtqj90nwT7dUxcn/8+GviRFRie2N
# DATA Tz+eNcWuwQG71xdQJYE9UiHJRuKz0o4WO83q9KOuSVkn2Lazm6qm2BHGXQ0VD04Ju80d6Sd2wNfKuYw4IXzgEy3eraH/Hd/DNLkc
# DATA G16IbpfX2h3GA+IDYg6RZZrmdNNm3epUyGQuKTnvBEQqlv4rbDX2paAmY8In8quixYed9exfyPUMV5tTTXzMLmhhCDEW/h+wAxA3
# DATA +idKurFuF/Wd3b6f/Y2wTSR7mHjRNTD3wm6a0NcBQbK7obBf9vZitcJ14KYnh9vqa/LP+8QKOJzeGJMxPaHlPSfdo35uhcHTfF5G
# DATA W0hih36hPEOcO6ujviK1lQy4qs/Rk+sePj9dRLheSkpU55DSIlMyMrz2a2JFsVrHGaAP6QSLXyKC3Fs3Wy1RSQHoloRSX1JWyg9Z
# DATA 4aPQKx+F7SLK5RMg4HlS7bUDkCRxdf8jFPwUuQRoXD6hsVQS4y9JKU6wc5ToBINDCepSQoge03bCWXiSqGxyz57WwgZT3osGf11/
# DATA gzLVU6mUc9I9Mjua/RXxTCg8wXI4lv+T0sp8RcDtP/PiD8gLFqoMK2QgtbA27OQT3pZ+LANszrCeUXYE4g7KD/FB82nFKsjX9qAT
# DATA PXTwMGH1sUIqSIYUY0W2RqH1eLQmsKJVAwoUP/h7kVgug0RYiUB3asTG6rCd5w8Go05t/JCAHC3osIpC+aowMFdFZrEiwhz+gfha
# DATA btyXS9zY5ycUEfXp0DBZTjB8QCSpHivogZku4TfEaF92Q7iRoquGWXwtVKR4WRgz1MR1+0dNMaGVHTdUIsy+boVTCZGeAaQDOws6
# DATA HvDvbNxa38YZDphdM1zrcolYR8joTmZqd8hsrJXZcK8V3SiuE7AD5N1Tokknf9l7ShDv9jvZwxl3zvOfVZDq/DgxLumabFHijRgh
# DATA T9M9O4Gp7GHanox0ocBWHYsQiBkd445rDhy6U5taMF2Tp0ygaFD82hJhlLXQvNCL71kOqZmM43BIccGfeCITTRUSdKcnvIqmCoet
# DATA K0K9grMO8/yI4IUfObyb2RTEzBTUW3YXuTCPK12n6i6nmpkZc7K6mDYsaCF1n3MA/p7Ph83uXTFPFE4oTse/ubsIr7S5Z0JAPD01
# DATA 3BF5dnuDs8nhOwVeR0RBjrJZPf4NX8+05/8pAjTdEEbmKJtrT0zfFxaitTcxQQPzbg5/gwRNRPYKN+ZxfOakywk27Fpwd9YDiBe4
# DATA mmsi1MqpLu82Vpbdm2XmGQ5jsnj9o8dZFph3xKSvABI66axKrQ0QjOMCyz3Pfo8vK+/0WJ1zHXUz6sJDbg3RAneuE+9q83B/ZA2W
# DATA f1d8IomaPiTtFA0toY+eqHyAz56GPKNq5dthja/X2aglmMbVS3Vho3GfUoCPy1tGcxA+e1pBbZTW3fFXT599zpp9lpqeRLVyYWeR
# DATA EZL5+N0c/CjjccvuV0L8NMaTk20Tooee9kfcCE7lp1LyDzoO1cnvE7K5v7EEjiciwTyGvn1GebNw4JwuSUQIkkTMLIlAqGz4wPYr
# DATA 7WZUewdsggIfeP5jJQuJ7Z3UhppPsfJyCg+jaEWce6GNabgXVuUQPpqcWnLYHpGz6BH9XVsbHU2wqU16ozVBcGKbrRbw4K1W2foS
# DATA RfRWWz4ppYNhNlJhRgfHA9SLNAWfFTEaiRdGZeFAkmGMR+1+jgmdCSIUeZyqsNv0jf03A4jCLwokUMnV2yNiq8llpCoB61UbmozB
# DATA 1wnYCv8+Yvh1Jm4ppRnKj6t8lCRLe/fw1HrgkCyECQ0eSvKH4Ll0nrs2GR6p7L6ISNwdV63U8JiYCbXq1iMFHl+1UlCjscrymqAG
# DATA RXXqPVauWLaPxUhceXRNPN3YUFU6YE9WwWvpfPylGge/dSZjjAilei0NKI5Zd5VdmVWMyhkiusuqVRWve72ogAqoLCygXJCmNmNk
# DATA Rns7e7x4cRsWjOS0VjS+X3FnTwh/tfA9L3zxe9lYnB1sal8w+UU+paaRODhhEOToKG+iUn3q2GCnTesYh6ea1SgsaZ3pqhOtXVDe
# DATA nBuxljXTGT2lXQifVQl/BT5sk1WtmdKmbnEm7qlNEgz14E+vAwFlqyeMKmO2XVHi1T1riLmXBXFmK5L5R1eAWR6KF4G+Eyze4FNK
# DATA Oztnswot90VnCC+TqgL8fYFKmGa7m6Nw1P5AKd/bdPIUuTTm3IbOp3zu5+uly1sHXV5anEmE6Ho1+02lRE5JKSTpmnSN/Hb2Sl1o
# DATA pjGlVvFbNK0ZwVN89qUs/YOlc4P2gr9qmiMxgKF81RS4X9BHFnisiWrWeCNeHnvrMxWkLPYxeohYhxi1R+npy55yyvpMm9N89HJq
# DATA agO7jJjRm2u312+1Njbfvdq6vb7z3p2ttxVkkx94HUs2L8goQhwNdky0W5ZnSdnLAU4Jw5MM08vlDivNUlQpJWgb0neTP5iF4WoP
# DATA h+HhyWSvtONP0HtMIY3HF9FiJ80iopt2S4OB5yV/MadXKUxHw50HZe7066okwZrP0WOL6WmEWyuo0c8FEoe78bvmr7dlVGvv90hZ
# DATA h8gS82GCEfKYgb8CUrB265aLFeYYNFUeRRKNGQnEfj000Gfkju/Dr+vjglPG/TWZoaX/0YxIDrqA0wmNa29GEU1PwjkgOwgGRkkg
# DATA cXTTRtlhNDdBaJhvNtHVIpZbck5q4C6iM3dyJk9hR1AMiJTi09UfpNM3py0BmenlBy18mXFkRs1gZkytzxdTLrTZBc6jCAhM+MQW
# DATA 8D38vTwoC7H1ujjn1FpFlB8qdmD6MGOil3WnRMJDLkg0pgpxliJAitkxJaqYO+yLLKIrtVrpdXNobNySFy25kvPYJRhSTfohn5jb
# DATA cXYSMVOTWm5NLuQB7/VSeZ5BxbQE1h4txLOfOkSzDy928XjKAPus4IuWvHBu5CmLWjTH0zvh6x9s6xJz1E43LkIHIooCn8YoH5Si
# DATA A2yTBGa7CFdEqptv59ETaU771gpOI+vPK57dytAZ85mJ/nE/la0YJqA0HSG5uhwhYCIBt2IbyMbSdkhG4D4/bWiVZNYIPIdgdoru
# DATA 9oeTsYOjQx5IDWN8RTGUnXEbjt8jvYzzlBwhZ4jrFOpLMSFWPr+ibTZNYeXk16BSc+2guY7s1Obk9M63XX2RY9YxLVSvheeWO+DA
# DATA qFNRqxu0GBXrCEq/Ztj3EctwxkS5ulRrLeh5i59fiKRo1XFj2u5RpUqzuAUrlVeUjKqkGLi5Z4w10NdO76GUbknpaT0NaQj9kC9n
# DATA dMvo130urIKZQgiXSRWJbc2LzqAklPT7rK9r+qkua7Xzg5RaU2lDVEqOSO/X45muUACCgV+PO+Ih76+tiVazNrb23nzCcuG1qK0c
# DATA U7cIn1woVpp2MjXfy8na+AfDzIdzi4qoGfslVFw1fClD25bCBGrxJp0uli/SAWVZmbMPKgv3n7sbM9fKaWvmkmniOYfOYGbTxPRj
# DATA k8Uu1xwPqpPraH7FyqU2tQ+Suc+swSyGTfJf5acGmQD+rrE3WR/lh9KilUuiRfS11bLOmMQWl4M6db41F520zokwp7g6WOE984A0
# DATA Y1j2F+TSSYnMw6g93ZGaOELQj9KwonKtOptNf2a6ykGyLsbQdeu9Doa7ciWiiFS5TfFnKaQAbmY9TX1j6eyMHcHkDJglkZmPdNq7
# DATA pteAel5JnNx8VjHneTnQA83K6wdiL+X8oXIPsn20g5eG/s0B0+k4aNqXR9GmZ/tyeF+qi4bel+ZiIHTGUftynEqwOT2mNQVOwSKi
# DATA Fl6hsRd2M3S76GQDFYac1Y32B/a7yN6J7jP7oZ2wsRJJk1i8X8KFn71p/gx3uVvFOoLjbWLYOOcKnVHNHPzK9RfjFpSPgxUdMS05
# DATA UtPN+aHqFKQnBDCPy5WRpJXTDCJUCFPvzZuCz8Y1oO+mZnHifOVT5eDZlo4Y5F0syx00FktoV5yHqyljjmNszVge+tIWE4PEZQHL
# DATA PTczrlTn2v5cpfxEM3JAT+twYPZ59hsT7UAuzn+kWNmP0aX56fQMKkE6AH2fzpLs00awoSXlWeyyjd8ksQ+i6dDVV0i4GpSxqWS4
# DATA pbAUE3id4rmFfvcl+1U5ZuFoJN0hrA1az2rdoZYCtUYUCU4XCJ+FOVI0SYRjHKQRDcxCquq9AphySVSKCZvCLE1FAWQ+Mw5U8j5b
# DATA h+6jVoqDyqZh0HMNVvBZseqD/LUuYLP1EjEr23HDU5CmbGJvWDf0ebhk4vVSTLWEAkm5tUDitCqZLT0uLEC7LdpKrRYNv9XCTdpq
# DATA yQQ4UZ/szWfncA3hvBB1jdC4GtOYdHXG/+35T+HwfsqRUwWuoTPjiKg5oEzI2zeR/WeoEgssjaDHtk/zcXay/rA7Li05gyiZ/LOV
# DATA 5O3sVP7CJAPyp85USzhPf7t95/ZNAnLzc9Z+K9kgVSYlbev2D3qTjsLRpExseSPpE24LjT8ZZT9k2CqO5KSg7kmvl2ADtW94+mrJ
# DATA s3838d7Pf86gTwLCo8POKi4O1M84Xt6iyxyB5qYrfP4zxCu80Gr81f+v/geHa7+HVy2cntrw9BtpA5FWrq6u0r/wP//fxasrK/pv
# DATA er60tLi0+lfJ4l9iAiYYlAXN/9X/mv97+eWX8fwAUWQnDBUuTuHZKtsj66a7CEQ7ynpZO0foPEYlWKot115bri0s7Bxj3IddkBL+
# DATA JuNjuB4IolSCCglYunuESW6Os96QYhePKTP4/QzfDiZHxwtUSMvTyc6NzSojcx9mbUS+I64dcRVMH9G4gE+PgZeE3mUYjYT+Bp0a
# DATA 9C0bEWRDB27SfbxBEb2xP9BOJAf23UAw4A+zgwmjySAaI7KgjIy7gOjss26igGykO7PGcwx3kd3p9C9EaJyYzoMf5v8B5//Vq1eW
# DATA /PO/vLjyX+f/L/G/dJJnwlen1xcW4CDk4+Qs2Rx185P2jV6XtDj8KzmnIDg61qX0b4b0sH5AZdLydfn2hw/GdjHkQh5k+2yJK+sW
# DATA tm/c2aR0e3cotSuhg/99VtrlVHk5nZyGyjHhxxDkDQQSBZ5UAnlUhr0gjkre5w2JbygugBw+VLOHPTyc9BnuaZRNcrwdS6PBg7Ik
# DATA BhS8VniS/PVf4z81yZvo4GvYDVGkVAqljboTPwMBEyZobUyf9pGV+uCDxHnxOqXWvomcerkcfJ8fgCyQ14CuHiFgBVTCc6qefPCB
# DATA w4rP9c3lZEmNSooKY5i70Y4NzsrkdEpqQpbxtERfJ83Xo1XR7zLM9PnCQhsRWRI94yAd3u+iCFLi3VWh9EYqObBaA1Ruv1T/we5i
# DATA 9bV29XDv7Np5Vf+9el5d1T9W4MW119r7e84T9ffS8vkr9do4y8clbAXnH3MAWROHuXcGhyo18UusGcZkQCkW5sdq7r6drCyXEZMa
# DATA dgaumwAGb/RJXlf3FF8w8F0HDk23jXkKryuEVtg3vJem7yS7vPJBRmEKXT0TnrZae9jdwROX1xBH8W6/+6MJiHvJA7wHG3C8abzn
# DATA ybk0Xq8nW1k+gbYp9WbSpgu7SqKYwnGsKJcqbI726KnK/YfZTHA4A8S/HWX3Bwdyjx4mo+7R8Tiv6WXTHYZt9pI+X+ppWa0wTb4/
# DATA laLESoiWJAfH7f5R1rmujPrEDegsYg5IB8d38FA5bVUPlhNrb5oZhAUtmELC58fpQ1rUsHrIexPXrJKoU9swhxb/U+sPHpQw0mxp
# DATA MbmUrFy9Av+9dnWV7jn0iKaj0Uh2a7UaHyAJ8nTWZgdZqEGvkxyN2jAcFstA8oeRDweYjQczYyNy5wTYJlgHwqrXCJ81WFtkKVRt
# DATA A07p3cbd0z7QQJ+EZu4sMvJgXdqn41OVgL47EjYotqDq77mIhzWPvBIFs690Fbx3z3DOzyu0Emcye9bknZ87yyzEGq6kGnKcpTNZ
# DATA MrjzRrhsDSK8iJPVw0DXtc0NSyvYbcNivoPWucPeYDAiAspbobNGCcQQdZ7Sti/RYuoPoTsFFP6N5AxRUttoG2lgWoHsPIENBQWD
# DATA ltTHYUPn5eS8YrlBIxGqwJlu944GcGCPT2Akb22j/xHtoSlE9juD0QaTpSi5RZjpfod0jTblDR6qA3XQa3dP8us2YD50i58i7jSs
# DATA Avu4mCpMU2e6+3gcZAB7MAA4CgcIWghV1S8la0mne3jIeNxkrSHcZSA578OON2QV04flQMbwLKotXEsu1ZNzx0IqfYOty3+RIwbf
# DATA 5bgX8IVcAfKe6GbTvgesG5DO15/zVrIadc6Lof9TT45N+hXlx7oa9mj0ibHnxWF8yjr5W3A5W/XoO9rUdh6exBn3O+1W7gCxjzU2
# DATA D1COv84ElgaItAKQb4+O7nPG9Cbmm1Dzw/PCtSN4J5wbYEPO3E0ZmckBc5ZoKppgwpIS87xv1Liqd1kz+kaN2d03avmwh3JdLUXM
# DATA 9OSNNzAF3evN5FU846HlptMejjHrOO7HkuaNCe2tPRzWSeXOQ8zrirGWj6rDo7Rc495sHpVLZ1GzBQyiz3CX27QxG3qe4CKs3Vzb
# DATA WXtzbXu9dXfrVgUk/IeNZLkyo54dhpB/p9sD3rgBpKe1iMDf3U4v816t8KugvnOkSvnBcXbS5pFD66WibpVreYbY1JvtURu2FANs
# DATA 0LewtDC9KUV2HyBNc1tCCoop6WC3AzcQAb6hpm15piRrbW9VRWNcGEGfA7kpDmrA8HSRzHT/nhkdZJGQFWHyltjjSsMDUS7Js2mE
# DATA 2J4n47SyfffN7RtbG5s7G3dut3buvL1+u3X37sZNt/ja5qY4tlSCFB1TqttavwtdpkqNArSGHEWJOS44R15uEdbV81sJprc+pSlV
# DATA B5COGVDXWsZTWQTC/exzfESInuhzolFRfmLhIJFB7QvKLW5wRgLMlLjW+FfPfk02uThaqI9wVaO4OzV3D7vjG+QhkizBtWSNVJAj
# DATA ZaxCiF8hh0s6TiWWdviE49U+4KR4Z2YLVGK7oaLk5PPrC38B/U/LnP4/qyp4uv5n6crVVV//u7L86n/pf/5S+t9N4qPM2iuvcMpL
# DATA hGpWOLckUQTqE0fKyjoggVHySrECIaW8uqp+oSJI/T3IFyhzAPq+9br7ymyEviSqyChTf6H5T/+tE8ioJ+PsZIjyHVc4GcGVtM9h
# DATA r6pWdAjCy3pBV81RLAL7wS6I5P1NHvqswT3szANHq9Bnze/bb966c+PtssnHiaizHU7G2UEsCEnCxhk5Lbsj4/cTRi2i9/N7L7WX
# DATA hVGJhWrbrY3trfXvlmwEeAcSXuW9xYROsQxHxphYSjduv7t2a+Om3CqIm+JionnQyAyFpxpCtlhSMJwt0lTBBZ7B01L5PIpRv/jq
# DATA q+VZPTI9ab2Dt9Wb663NrY1313bWnUQKdDXJhJoEVlf8BFbawXTBCXzglaf/OvnT6IlskWhhJzGR5TJAb8lVgZaipz8IF2LGIqgM
# DATA LLxda4E7rXRabWP2umLIZyX7a++Ywu6akqrHHFYq2UFkBOo3DmJ5cfUahW7fu0fJuOyyGEQ7GHVKB2XUh63gI/kJXPrS8qscPWp/
# DATA VZ5nOji6m7gpKi2eIbZfFwV4SkdQIqC48tAxQk0mY3n5gGIkUfp4gHbuJJnN0tmlS+KcoByuKAIo9Lc6D06uqU7m+gWSJ8VnCyjP
# DATA 2i01V7fX3l3buLX2pnOMVYA7B03brd7mN9vZGBU4ud3+bS8q3q9Np5Ug8mDDh+rmcOj4TEhEKT0e5KSQ3x91OwTlkPbR17bs5Iyg
# DATA Nlgh6vcWnrLTNiY7wVONadv9mVb9i+VcSnfXqn/Xrv495kAwf7Zq1T2gX7BRz1NW7F1o0gV5oGDyzfZMUnTYbNQpT4BGLNUQsbJF
# DATA yclK/bBd4fRkyAIhv795Z4vc2BmEQ/uv255FVvv6T8y5Q/2wzzEHSBNegPRRvaK64D6FKtStakiDOobwpkaSm73eUBnBShE8gSYz
# DATA WBS3As0BPMPfSjenfitkWfX7R5OM82jhj8NR+4iYD10YrlzdKiGqc2v0Ei9/oA2LL0Jy3IG91FRj0ZH4stum1f3Wzs7mttS8tf6/
# DATA 3d3YWr+ZOreO1tmOzLauqKqB0m9u3XlzHckYsFmst1AJx0GYWJuMjwcjkUkbSfomCNRAZghK0Bf/3lt7d721trnBNw2IFxQwEC2l
# DATA Z0Lga99D+Fq9g1kxJb3YTb9XBenlQXvUyTr4F7l5pXCeaovw/5bS6/GSm6MBUOu9RM8qSkue1hK3OjFo2B6Pvb1PK0oS+hr+fYOh
# DATA 7nqINlDReUJz1qAiZAULaPRdjf6L5a6hVhUkcqUaEtUaKdfzTOvXDjMkHDPmSODGgXzKQDH5gTjqpyT6wqZEXXS71+Bu8A/WwpFh
# DATA SzVcG7yv7EmyfzhGqn2AHWC9AqpdkclrLiJEzaT/ft7c3cMXSIa52yUeDr0li4yqfn/QOYXJxM8vN+m1mLKudw9L+PT11UuUDwn/
# DATA Uz5zJu16pF+qYujZOfelNsQEtm9OUGFbQ/68RM9BGD7X00zuZE3yIuMs6VIc3h4AH8wVlWvjAeu1iJsDZs5MF/t2fvCB0tTS75ea
# DATA zXRAlmWy1HGhml5Sr7R+YX0WnXpriAv6zLpVwItzlUkiOTvowRlUm4/2I479fKFEm7tUbr6uN7Mydjd52Yiy19vDbp2N4XVtDC9f
# DATA h4GXpP/qqXLdxBGIarocGYDGCrqumhUDeNhqkanc+haqz5tro1H7tNbN6V9BpMjLbyjDuvxbk3/hW+j8S+5HWE851l27SfgMy+0u
# DATA 7r3BGvG5e1xPL1OobnZ3a+OGCk1RlYl2HQhOuVTWKitYF19fZemS2IfRgvfR2PaPEMpSa6ew1FfsqsjJCj7jp1HNFF0OlQTKEDwm
# DATA 5ufhrGCsCzMNEIq/jRdMycc83RdMma+2ai5dRypD/kskMkCB/awkcTFGDhABRi4doCscil9RDlbCEhVLUKGQIW3YEgY9mnZZbq59
# DATA d7218Q7+N+SnSLRWon9tJ0PBvj06vakCjUoMMoPJilVeTdoRNOQqi+CHgx4QaCe/hgrh41dlgQZQKjGMOjQdFsaMVaCU/iCN3AdN
# DATA m31iHWnk/qVSjho1xrKXZCWcNGQvwrgH6XHIFhapvFgWYfHf57LlT4v154JSt8kkG0u9RZvL5MPdI4i17IDSiWPEZ1XSEJAbdf9+
# DATA We/MXaxyTwFPYnH8L7FKHk5Q4GnP0CaDnFQIzkhAoIGFHZX0QIy0Up6v85LroFplGNdqdQjSB4k6mcC82nCM3IvimJSiOaDnsKC0
# DATA wVIzCXLkonOhfMm1q7jtVG7laN7Wf/rO40VHFnf92o0b69vbre/AiUX2lnOEkpzOZAf1hAa5iDL1FBGf/7e9d29u67ryRPtvfopj
# DATA OZ4DUAD40MMOHLRDUbDMjkRySCqOG0RQIAGSiEEAwQElMTSnYmd6Ol1JJTVd949bU9Xd1ffeun8rjh07dux8BeobzV6P/d7n4ICi
# DATA 3ekMkVgEzmM/11577fX4La5RsKwt2mvF+4IfdzugY38CJ3o5JqR9fDNKjtpj8v6IKF2R4ECnRg5m4H6GozolbIMTxJzO1BqGFOMM
# DATA iHYgFTvDC+E7tPjjqtGzOLDuxQPY4fM5mXkIytKNApaDWeeSgoybo2aYWN74LvebYMwk/kmwoOHkCJIzpJRj51/js3wpwpd0iidz
# DATA YCpQEuTGkIf8V1RSXzlWFigLtoIBEgnC5izGqRKDcXZ+LncQ6lDVSaLbsMLR4MBwNj8vWXEojI3zpgYi2UrR/DxN33ngsGwMnUY3
# DATA NAsmyJazGB2mRNMlQcfQd/Eb/pyXIo9sSkwzeqt0z43imtlqvt+iBIbTl6DYL6Ue4hGEuD9e3368CeoBddb0NUGQtcsEi1NAiCUL
# DATA BREj6ULKnpKGhZevmmThB1RRai7YGkh6pp6CVgc1hXL5I3iy3sABX9jS8kCDTD2T2pSMGuXNBoR5yZr1ZkXXrQa8UnP4T87hXt1Y
# DATA f/vh2upOYJjN0cVItjOxt01A0dEXtEI526n6qnzHGPf2ZNIG7gWwJD5lIOZ+LJNf2tmyjXGQhfAQ2D2TN/12nmcFqhkNAwfaApSM
# DATA Bz3xblJozOs6YZCLRW81qy5gOBg/bTmMIOQR8YemlXMPGX4B75SkDyBHBlbnbO6liJPSpzFlGrxFzAWkU0V7VWXv7m22HOB7jZgi
# DATA HSCxnmNRoGwS5H2ISjN+gXhCM0VWpDZBnSX5Aq7tplcc5+/91vz/OerzysOAsu2/y8u3X7/t2H+Xb1/7/39r9t/t08G+OHsPwFgI
# DATA wSnkaWN7Hg/HvcMeplZumzmOyAVPJ2JA+QoFPsws9WxiWHf5CufIlcbYg/3BpC9/AKymeEP+VNHAV2pDhgP/ZazFP6i/BwpKP/Z9
# DATA bmV7e+3B+qP6+g5GPqAgAomKxvGPC29Vyd2jEe1OmjeLb3mv4435WmX+OzHwscojsOjt99tJEt3H5Uhbjd51VIoKMS7EEAfD8TE4
# DATA IzHHSrX18eZrHsOJNbKVj96O/ja6s7RMfpXslAUJo3eT3d3X3np199niYnn32dLB7rPXD5oxszDPimc2PaaOtli1ztujY0ZgHm3Y
# DATA I+iKb4ww4qJTlfI5bQkMnkPmAoR4iW7fvhU0T8zeQXiTeqgKqZAeqhD3OoN2rPaTYqUPiYPZNG2dzq2AeP5agOKsqGBNHAYeEdCH
# DATA v23nbT2oBIAmsC6w+t5Ba25cieWAYf/EJfgrOtahvHbgEgk5KjE3t/6GBj8nLx2oqPv9gpOZXKyYxWfSG/bmB/BNrJsYoL/GkyIf
# DATA JcaqBYYjplc6orf4NTTY7idq4q9o9bu7dC7vFN/KVd8lqJ6zy0pbVaNaXmpKMqZUg3Ig0XKF1C/vyXnpS1cVmJbbizQtlVgeruA3
# DATA HQF11jqr/wvc8ZXy34vOVlr/rdy8KS4tuNeK8zTskFBw9p6yAIdUQkYRw+FGutSMKGjEktvMBLxYucnNAgl2+WypcWeAEcCVPG0W
# DATA p6OVt+HIvvNOHFh+V+EGxGsU4HfWh5O3Af/HWargXcMjUQ05sFrgNdiXb9S/qDC7g9Hi8u1onv4YdwcAOQazseSn1NZPze47tLwc
# DATA PJjlm1/M/dmetF2fIaMLN6OlornY4PGi3c3L0RbPJ5QnFsP3HYkIFkcf9IfkmWIvB+mrUlEBz8BY34+neKu9uyWJcnWrvrIzjWJL
# DATA 8syRRl/tmyn0FXBLSyU2RUovN4ueGhtlSYih2X+f6yzxNehbq/4j0V3j9/o9TyV6D97tDQ7XNpwlmtK+x5v3V3bqrXuPt9+zNJ3y
# DATA ldNet99hvsezbc6t9EpCqA5wSUoKSIyZjkmKNAnLRafgw4xMBKhPuhJMNaAfSslOmD7s6xs7rUcr6ysPlOpI6Qsz0s+b7Fpd93m2
# DATA vmUxbl2D9UwYwnAWigH5C7PXh+BPaTYQUcp4xgZOmzPZo6lggoIZI0hKHUvR92rIOvBmEX4t3U0TT5yyWECHzTsguNAGjY5KS6Wl
# DATA 5TeUo5LteYXVhio0KuP+pjWdb2Pj37gkvZAOvhad6WmVmSerJAj4NwyxAOEfz+c03CCWda7UO9REyhGKjTXFX2SbZvH0jLsJKHEk
# DATA g7EogEljoeKm4JlUTEvK40EvBLyTPYarG482N7YdtW2As/inO9bjUuSMVM8Xg+q+GavX4hBMZwMGC/R1uI3ZQ6Rv0u8515SgiDOY
# DATA sSRoecEeIYm7Nkvccei5kEHRSbjKNt6WpEkre4m8QbbSRjNUleU1y+UEscHcmhrqh10uDAqhgKD7HT8TLitAzwV8t0EA9E1H3Yv3
# DATA pLobjxF4xbfy0JzKKppyRcgLliCEz4IkdGv5cvxACkAaEJS5Jw8mU5G0FIo24GmfFptSa+DK7SUO4JgrLCPXxPFH3bRW0mBgJBp3
# DATA 0XPGUeoWrQ2MC0mvRULL8YMNcZ4DrxI+JdYEN1sqNpaalvO5xI5rVOHwB56KN8RzN+IbBh399GSIogE9uGhmLOrIy9iRAj5ZkiIr
# DATA add7ffUqPC8E2qpqArtKQ7TiIqtXYpOtwL3vRXisLGBJ8hgJP8wU9vGrcTE3Y7EPh+bIUTOXqqLeZkBhIR8DZRQOqtgHUZf2qlQ+
# DATA YUQj3qstFXHwjbE2nbSYrGQSmsI0MtSeLtgCTY60Zvytq2nPr0+j0hBaYhpONUmo1NLan1V6VHkr2G8fHVhktmardt7KdHkVskd6
# DATA yNDZDJvOlEIeM53qQwbYDH5u+JXYptkQRiloX1EBDXWGMUblONAzDfFGU3sqmcmhrP1dvuUqUedm3NaZFGVlpE1EvQZLzodd1Aey
# DATA jrvCWUGKc2G64KTnFnkYtVFxEhxB5R6RCkZAnNiLQVeLeeecOpE8KlQE8QPJUSWMI/GFvfi4lyTo72MtprMYOytEOO60OKhQ6KK4
# DATA xC076j6TFcj0ufR8r3Mu16G2O3DYCmF61DAEgJG04CTEZw08OOnTgj6j+odm66ySsro5rEAdyXT+HUI2q83AKEz+SZ3w174xgFSD
# DATA p3MxhTksxDBXJ90JX8RjkpwCdJIipNotOQfnIW0Lvdvwn25CcdSghp7HZn6J8Z2V9Qf1EGPXK0pWTm2m7HDONZ/6LHH3eNgBXLmO
# DATA lv8vzU6zWKmT0pLF2bk0x5gM5nhJqdZEhOa3g4Q0VdKdiUm7onAWLw7xY3l2TBGp05uevlOm96UyGo4Kono3VMiTmoPefn55uFFI
# DATA OST1eZUR0XVAokK899inAA+MnZPjUaJc3rqDBJyJ2sl+r0eKb4jSA5CS2rLMSZ/DbZErQGYO478Xx56DQmgjxTXwin2SIOlFCXqG
# DATA qMz2P6gsZRpTqY8baBZ2sodBOViaN/e06p3HgczEkNSU4Y/fnsuiJMVHLtUhbjf8UWE44JLLUyP+eI0KzRq4cUERakd+hU7MfqWS
# DATA t6mzs/Wee+KXT+fZWFQmOalQpAvJAusHxRkylFqmDB0DMzk6x98uFGE3txpC5diaO7r2cipdLpeygICKuLY4fB1gRyjzSUIaoRTH
# DATA Gp3P7bg96B2AFMKZ3rSHYcNqXjB5m0zMhRdhYT7DqefUcJhK1NSDBPctx49XJ4RzJDGjoKIpMuWq5NwT2LG1JbXNdQcnxwh2WpBE
# DATA o4eu6WSim6ALtKH48LXruoKC3nSL4YoCIqtBPiETIM4s0JHR7/ACnUUWMSpNGc+UOsKUVQjTBAN6c+meRmEuu3Q9mNPf5KmS2Qdt
# DATA vaU0YrSTbh2/QhygN4eSOsbghp4IuZnLnHWqCJXJ4FzVNFnBGfnsjR5tuScDUvXPzb6xh8Y29+Ro46rBVNUxYN46L/x1IIFb/n/H
# DATA vUPG97tSF8Bs/79bS7dev+Pivywt37n2//s2Pq++snCSjBf2eoMFCJoYnU6OhoNbECW2MZqUBZvgnMYQOtoeaLhMD5fUgo4ELE7H
# DATA K5Dd6drjQ/S3m1NegaNT8sYDTQasXOmJJ39TIO/P4DT40m6AHnwMZCqQSDLg5TfdL9D0Ipy7dAK3IBRNp0tDKnY0HeNPnK7f3hNs
# DATA z0dCWGUAZK1Ke4hPWjFfptWWClJW4woFLMlToUzPUgGvbDGRLfEqAS1IwDK4m7sY41V9Fp7yqgyV0K96tmRTB83x/UYXaxD0b4GR
# DATA HLXHiEeyrPBI8IoJSSIuwJ6o0/bJI63ssn3CTbcHKPQGM/ONlfSGu+PadqfjUXDdxfTKpcEp5yTTiZSsTgynwXaLkj30yibMBiDx
# DATA iwZTmrDpesaoSLvPvqFMqxlqNW5STaWG487W+G8pFHOnjPM1VsdhMNVjsTJrsArNE0xR4uTIcJp2vyfEpEQvNDfoLOGISgy8vDRY
# DATA Cl1WsbQynOKllrPUwmJiIdRVS/9RSjIkox30WWe+IHvDiCHUeWnshFgo54n769sAsmI84uPhZGGxlKb37B12iuXsmxpKdgb+QG81
# DATA 1elfqpYpkR85rVtO0dap5ipckFNBT84c0JPzbxf0JIcjIV0r6KaXbGdlJqqSdpUGk+Dt27ecDte03zUO1RuLxXTricpUlMItaP4o
# DATA S+JkSJm6C/ivQVKgMHsiRgAYtb1aSxzGnY2bUwrex1qo5RzuULMJyV4ioYBPJErFOmXQRIqlWhuHOOKiFp1Z9YnGYXQarWsOdpNh
# DATA thx8IGp8e2tjfadVX7+vk/GhGfcJtlO8Vjx3WzTgKr02KRsZiHQtI0oQ7Q+XZ4NzTtBh0uXxvgRHBbR5IZlhUH7BaidV82p0H1mG
# DATA xERL2PervT8eJkmEGQpUsLcKYZsMEfB8H30rMfMnF/YTgOGHW/IVjrUlDAJxnYJg9rog+JIvZ4fw0dvHe73Dk+FJwnG5HEWbsCcz
# DATA vCU1lOZgQIA83sDnjWs1pkcKeA8fjhmSv2DE4heMcmaes7QPtg+pqUFODO7GynHGclMlm4luVGDeQlYWFXisF7ykZTW6GQvrIIxK
# DATA YLteq14wD3V7wtwnHBPqqb/1KhPTpZCvVCXAugA060k6dleQdauFafWRPUslnHriccrEYJU1skkT3n8L0gBYfvditZz0J1oJmHQJ
# DATA WFE0UxupNXodmdG4FjOBHuCC5hBs1jDDoCV1fh/BtFVRw6cDNPhhkZUxP1Qll5rFJuV5PNofV3rDhf5wAn7UCzpc2IODsZxcjEEg
# DATA Uoa6pszsuCsEkB6fo+xGLVCjykvK86dq9wU1aep1JSL4jbRCnv3b59OpDwrPv3+i25j+4eqZ9RRPpftJ9xgc1EJnWCeCvOCBD0g8
# DATA AnluVBdU4DwFkkMdvnFY3oGJhBp4eIGAXTdDUJ12OrgpOqsMiF+qVaE0y+OBvTHoKYxmrvUF/+m0seKq7FFG84vKC5ygQiDYWIjd
# DATA kOcSpZGagbshfrprUlwqNOaNl5pkCKtR7Ph+ewRZxFrDk8noRF6cEO5UbemNRcU0uZ/ULVCE6gEyUotyjD+Jv9aZAqo2bG1AwzIH
# DATA UxSP8BTJGJnw9QTlXwZCSSZD+olwKBIMBSFezsHuwtAphrcpJZ5B3y9sNWVnxHgnA4in204IuL9gJzyKIb/byf5RZJwYICHki59f
# DATA fAw4SdHF1y8+evEhZpGEpJMfv/gF5ISMLj6WGSVjB2oeXOjfHwhWER3029hjRnD6EDP5stTBL0voJwRm+gSr/cPF5wDfRLU4iSj9
# DATA uiBTCLjfDAH2ZNCDjMWiQgMeKrr4TLz/Z0xv+U8AYu6XsdoeMMQogBhJGYcb2ml3j9E8FvMFhLMy8ac+DZXJPKLNrk6Gqgff/wJT
# DATA H/8cE29+BGhXYmTC+T7FjcBAF52ZVdSIdlkgRspQSPRPhgyiAEGWdEsdh3sDSUTyEhAaw3GZ4FtyAD5Pa+pvIpN0Lp7Hbo5QeaDw
# DATA s8wWDuKL/0UZoMVwfHLxXNZWOFNL7rzI5PIZInxBw36JmaKfAzB+iVr1SXTmLd/zKlyE/p9XIjMNNQPaC6r+lSgQXgZkMEh4+uIj
# DATA 2xlXLy7BLDSXQicRYDgFwuhBFYvpmuXFgviQMo6zVigoBAy9vgYPy9PPtQf7R/aJkUcbZrcAw/scs8ZCZu3fT0dHSyF0S4XWcP1l
# DATA RlaTZNyzzR1JD4ZBazgWdgBJsWmOgnpU6tBkaCPcKBQtU52nXrO7/39baW//qDjQSw0EU4eCtCpFsjuMZkXrvswqnKDe09kVHVZi
# DATA FKKJhhToWg8rtjvI0o3DgUBPcjgI4nKMrqyNuHzAb8K9YrMpsULYekFxSi2yBjI0FioL+RIZeFvkhaiyYHOu09D+LCrrd7ujGiFz
# DATA w1eNYmUuEm14CGVZgEg6/WsuFahat54XEslaHKZkFv5IWvB0vJIfogUrzFusKD3xs2rG9JPqUtWS+FwazwyewtQpNZ+5FOfSgmxs
# DATA aYkIhiHQ4nkiSSl8lMuDYRlVAyNMV6CuAUQY8iHM50qXD8A1Efcs9hCBGQaxyzVWOGLcnOObZ7lmO6E3eNZJXbP/LFbq73hx0iZp
# DATA r9ZAQpM8AsuciYmPXFSTebFCuQ5gN7XR8KdBzFtesWCxq3QExcMX9moruirzAIAaf21ajzY403xTHqmsu+jqF++d9Pog/Gh3P/32
# DATA jHBgtgbPBQSbDtGmKyYttazTKbhvKe2h5N6woo51UoVdhmxjovzAKfB8znLfwok0eFTR99xCeEvQTUuzKWYelJbTyslkH6f8AK4U
# DATA 4tfee+34tc7Oa++89ui17b8n37ag11ej+gYrmmZwzULEh0h6hIFDFkWh4lqjcWSXCho9EjCMINbgmJQiC1q/KhchRCWbwZzVSJHa
# DATA +ZzvEYKNK6kWFOeyHMmo3UT60pks35vSXGG/S7+Y30mtjTVS6qoxWnYdRvI8c/E9bSetMcFzigK1Ckziehq5EtTBvIWhCg6TpVNc
# DATA udymA1q5/NOTHqbPVeMtmaUb1GSWqxmfbkCAsVuImfrkaJZkMGdTo2L310IYTYUt5YAMtk4MnhCImPYpN5JI6PYrN/ZOyUh5YODC
# DATA SiHXW6Vs7jfxLVlr0Ko6zstmY0zIWR8r02yOg5aZ4heZQjC2G5UuNs16EsCHDZlAHIdVWaqriAky8EawxKYZS9ARwz3qt/cFEwPA
# DATA pPg733G8/XL1PaVpZv4rExw5MOakS1XYyDyvhoKmmq7q0YIG2Wlo5qtT3VqNsXL4iiokgGHiLbUpkrynykqR0wNKPC2G6yShzaly
# DATA m+Qvcmi8cYAe9CYtbrTk4MbU0hD5knsxNLMmfKAzbmjYEE89CYqpJVsox2YUvUOeKujVaHsyHI0QJe1QItEmdKkSrUSSeWEirV4i
# DATA 2szZZdGyJM7iEYLWSncqMYLP0AR8/17Fm1tqtNK4odzb6UpOLn5IGSoAQzwvKKPcoQBik6minrVBr6PHDRzg/E3AXO7G677faQt1
# DATA NRD0U7i7WAwHbAd2JdW1S+5LVhVXuhW5Wx6N2JkffnXUbfcxejt7l3oHHzOvwCMnSdidOd+OR4ZEbgCoa4lvxXTl1LUnpJWfZr5B
# DATA h20y+QBeXPq24W0YWsDGMpCrTnfq5cPTvyjNKhyDWLeK4Pqg5PgKlHuk/fqaz1ifoWovVz7JKSqTOGyr3BNL9/3QNMm5r4m1OZCj
# DATA jgF5mfMnZ55U7B1xbiNlueBDnbRJcwbp36ceJ3Vughe/BF1jZGpGL7548Yvo4vdw5sRLnIsgOAKoACks50FbD6iuPkKt8ZcXX4O2
# DATA EhTHfwKV8deoLv+EO/DbmWYmRTORg32H9+BWv30KGTxIOXP1OhXmHPPz8myht+i3OXAl1KVzW6jxRQdT64XfLb+clDgBWQRD0apt
# DATA lzbZ/FuqRuW1g3ac48Z/4I5F3v6kKISjZUFBbo0TzBwknZUrK+PDE2Bnm3inII2cou+1VktsG61W0XgTTIytNr9SiJWWn2D+QR1S
# DATA AzJJ9oecCCAR4oq0mKG+UsoRpPXs9juk5aSwLRKf2CwLv8jqRzY21nwR1g2a46SdHVlsrAKcynBEgZ8yJwxanlFsQvscJmA5GfdN
# DATA jV+we2VUHGArMwahXMawGYj+Ox11ayphGBoUa/Id/ANvJfpUCb8qhnFScFI1dmkyM72Dw1Iy3SMsDoAPkdOX2M0d6Q5vGtZv228C
# DATA KVoeo8Jt5Dk15HCaepcP4as0XZYshddxzFSAJBsLFsH/1rj9PXTN5eJd7xFv43QNdLRRfoUGKsH2Z+KzQWU1dUhzG/VgqqYaJCNq
# DATA fUN3q5k1tZx80eRp1m4j1f7mw1Q0HejwO5/k8LtlAMAr6iyBv5QpQCn5NfW0xCoB876YtBbaPVotpIBWC5hKqxUHXE+J3aR6SarM
# DATA HD/onk7PywFmhK6D/joGN6P44t9wK/+Udu+cBiHLCgl25TejgMmUVc4lMoxyjiJMqw07+tcvfguVQGFkUIVN/o9QOtRfiQQlPufW
# DATA QGIkrPpjfPdDtOShDCdkAhTpSpF47UNKtAS68n80coZjyz4H2kVbFtYJCLRw2qxBeAY5DRikeEopkQpLfx0BXFcZ/4UH1SuHf8+O
# DATA /1pavLN0x83/vby8/Pp1/Nd/bPzXloZ5x0Qd3TEhcJB234v/St4Um5Nglnu9CaTikk4OLO0l+WLAfNR4mT2xxf4JYaT4y0eEYfbF
# DATA v/j4sJnMyNjGcFynxuLXui2V2K1kOO+ZUlPJ8oJnebkHgBW9ySkZcKsW5LMd416Idxfjyk+G4EAP0dNwkHlf+rSTR7upVowNhyJp
# DATA dy0WNbKRFSffqC7fbipc6f3hGBBUNQwQBqFrj1ZK62bAISh8Vc/alMRS/KSXMgFIzYwwjGuwVX+wtr2z9V5s4zuZyE5U7mF/uFeI
# DATA 5yW2q+WZLD1CAhXPUrnhMWAJanbwuKwPkk2iVicwwXnS5j6A+lc3tu77CZmhpEwoWjVnviMmucsHps6Axp1T/YBL2pVGOtmr64EB
# DATA DYqyRkSIj7lr0swmKcNkRdNBd72eBjOKkyvw0/aTbjloDyW4DngQgPZ5iQUb+FiwJ8gT1EQ7Nyz/9oDwuuAoc56nj1pgf6mOZh8F
# DATA ODfEoPdThJAysF6RgiEQAAozJH181MxbZBMu2SksFEt6JQxjadL0zsYGwFe+h0S9bbtFURkybpePozYGGW6h7U4Zfcy1i/XwICIf
# DATA UtL7H6NtgLm3DEMRB77us/a+pFiZtI7YsAMInrUQFNG3HOcyZEfm9RBv4zDDc6Pu9FVig4UaTweoQ1c/FcI6rTnWYUryBlbaw1oy
# DATA irdWlFet6VJQMhZcXDz3+Be+HIzOMJT+vU5iWC8so0KKBUPGPxTtAIWBoOSEUm/cleHMgTz27fIBBA2fLS2X7t4+j8OOiVBSXha+
# DATA urG+s7K2Xt8CzM76+s6GvZEoQp7FiDIPDSAXfjE8pKfTB3wxHsOnhO2mJ2AhheNhMGhvuJD5YEg/rmJFplQxS0jJuR8Vi/IGMiuL
# DATA axnxFilWDr07zhAsEwiLAS99GlBDhSLjCAxC1fooYypyxfgE4YGMIiuQ204Qgx+X1FDFNc0YTsdwEFCISD1IMQfQsznu3CJ/PyLX
# DATA MhUwHofQ5IJ9ZCfGFI/nuRCcDXqYsBcA/GExPzkPAgvqRRtQ+YctP2bKFCc2OYBj7edQyUbj4dR4YrNRWWiCvZRopA0yOMxjPdzV
# DATA lGjFoJM1jVRKP7xUoqkGTG9rU5AOmGcHgEySrK6nitco4zrAZU7dw6Qic6HGA1MJ7EMQYl4Wlrzbk0IxCysxb8qUQihnihlrSiND
# DATA vvdw2Xt+aXFxsVjMhk/MHqCNd8UWEs6VHPL+zZGbuJgT5J2YXcOWA5uWqyGH6QqBAB3Czl0pg4qYm5osOZd6NiTDzM09rD9YWSXZ
# DATA ktKcb3/D+1/eLVBiKLC9AwN1UUy1gBS4KynZ5XRm1xy7lT8SEiD4ZDTCw/KURqS1lJZCagttwNqpLZ013LSosCgOu4aypjXuCrEP
# DATA zgrSNaIq3RGl00S2B17Rl+41XoDyD5sCUZAe+O/4jikbL0Z7gTkZ98ysurRrhwGHkJGpLkeEs1JgtUxjHmFGS4mCw5s1vIwZhmF4
# DATA 6qSlRcuBwOOiMuUUpDWYjg5yUqmK7VCnop8oJ/CA2tLyqKLc7eplDyjf8OHkMgeTqz6UuKHwB9pfxxLmjYVCPmumT89ax8CwSgN+
# DATA CgyRKCoHxoBNzvrXK04rwvA8WhbwHXSmNU+tAaq51zHxuPTdYr5I9SCPz+d7domIdJODOopJ3Czs9Zki48MYO4syT1OmnTi808YM
# DATA J438pwzLz7vh56OZ8fThnzxgTI2fDj+jvAJ0mggDbl/mKGF4hyst47gw9XDhnDtzHC1e8lhxqSNF3uNEzqPE1R0jMg8HV3DGmP18
# DATA keL3p8ljLudJJP8pJIASYiJJ6CMH5r9wddPakUvcFKw0TXAH37duJ1lV4hiqMqfIledXC2FRUsMrm6xRLUg+67oimYq19UNqSXDV
# DATA zTelNa2ZyiX3OTgjLJ9IfyjMP5olXiA1PVp7sLWys7ax3treeLy1Wo+tQFvpncThRyOCuNFMXcytfp4uufNlcvsRpNkgWCjLaIm7
# DATA GxSu9ej8pG0W5Isepb9Sy8G1UwYAl5NK//ZobfvRys7qO74FEXTrXL/gy0jctMFIlyuaHUKEzT/77oWSMfVQR82DZIEa5DkRXe3Y
# DATA +iLrRh1oS5tmLKwjP6MbvWSmRk8RhJZRCsJZyiO00qn2vk1PU2adlJeJzmHg9qXqyTiOBSq7zKmrARK3kRG5vlW/H6fjluY5NLlI
# DATA OHlGbbu+9cM1tQpfRYEiicT+j2avMiFDScsX7eYJxMGJIYj2xsOnCSqvRyeTpDLnSTaNQOTSfGjhNL10kiEN6/TM1Jcw4bsCQcpe
# DATA JbUw4oLMmccAzS0hkwMR0JLwkVbTQDyMg6buSU5kW51xr8HrCVvKgpX8TZAt5gLgXAFzvqSShitiDHLNyRnrutYDaB79aJrbA7cV
# DATA 0zpnUeTKo3trDx5vPN6mKdlZ2XpQ34lnyxFo9F0nClyUgfAe73JybaHgQEXEGKJXDYToKU8AbUXiS3j2O1c+MicgCAtRgOsbnBzv
# DATA KXUGWqyRj0QMjMYYbFD7mwpWRCKCj7pjwFFIEFMIEcdwUWIUG2iMlNkaPI4w27YSybEFXHdurcR/EmWEZQm8Cm2Esaw8u6JRGTP5
# DATA XAFhMEImKFtFyKoSUHuyPzKeglnbg3yZg0MN27sppk+cv3FtweRCi/ghaBR/TRg62DLMicpK+gHw/tKNzgCnhBpNCFDOLtKUgJ+9
# DATA g4MuqmfWNnXpxxBwCWCdURvbWYnWcYcQ4hzQcXtguCtCjtAuwBUGmYQjQzrrW2tfvOU9FRXP0ECkVzBNfSAFUut0wVyE90hH6DBu
# DATA oodnTT3piw76MbOFxqupPIwLOFM+j6wTUA6PzuLTpXqhTpj0zg88SzvmTwWkUjqA6VqP86sRoF+NdgSfVBMCC4ycfCRfldMH+9WT
# DATA LrLecXLUGwFi7YDgjuRBq8P4k55lKbRbmKMa3DP0A6GdIyfWl288CGR4hziKNsTztiZDpBaDFHKaCfSiuATS6FwKjqey/bCxp+Ja
# DATA f1Ty93BK+rSE9jXy0zKuDMeOrVK15ZUZ7UtuUY6crRHB00FGUzwLi8UsXhcURJlhSuouQnbhS3jXEeUFIPenAePzRRtmx89sZmaV
# DATA IAqmy2Z0KF0q0B/KjkqtMnMl2zFJefyJAbIH+TTkjSJvX9M38SXEPd0LKeZJRzjDddfco6Qk4s9lVpi9e45z0V8YaJJqyVi2Oa0g
# DATA L2Vq40ovEeVPIDNsAaejlOnU6VqGpIe5v7n6hx7vkO6lKZXSLFz3lpAfZk5+tYbrq3HoSmkDvRKqWIth0jmihCbZgC/vtC1feoka
# DATA zmaecUNDMVjEaqPEcDlB7BlDwvVeQtWa4eSZjqyAqXX1g3wZPERk5mO797znBFs0feeZ6k+Sy4tE97KkGhSfDNpP2r1+e49AVuI0
# DATA ffSVHCfT1dTULkyeSA2MOThbXNobDvumf7o6kmSUR9HLVepnoyoOeE3Hfx1L1c3Ut7KK1f4/qWR/HgBJVafodueUIWEUyPKyxDQB
# DATA sAbOuYtbxPFQ8LvhoLePWbn5eYLsOgJAS++h76kiQiBa4eUy81Kx/fzt06Hj2b/VRQOvvu8vmKKWNsb6aSAkG7nCez9jZUJpDlpJ
# DATA EBo/pUtWOX477HWf0QwbuSOLHWssUAmFkaleXbn/nvIR4l3VUmCrcHKts9YR5lq4Q5wDE167a1yS3Kw/FMfp/Prqjc06WUNstXU+
# DATA PbtGe7BaLFub0iIKWM6STAD1wRZOHImkaVeIQfhUn0SGwEqxALHZo3iztLioECf2h/3hOFCsaSc2SC6rraoVDFah0C0CbZQTJnU+
# DATA RV/U8kfzlRrPuCloSa4kqUoFXZi7tKHqm4gTC2n6QIMnZ1eBm6LRdgKhKICu2JuI51gdCFBUYELsjkDjg5lLpbJvmnzwF4sBa0O/
# DATA agzTEKqraVQJHLnkw1PtLGzmAG3B9tr6Awnfipp7pe8zSZHVXRsYxwiWq067D0YiFj/BNIiIkjhPHNaSVCKp1Z0ctSeGXgGmnkvE
# DATA mFGgAlJJHIIqDPUMk6fDsiQIndFR2lraMhkOkkSFcS07nVOEak7VFcBZaVU+RqKKaFWLIM5qAIIp7sVSXqUZsLpEoWzqUG4HFxoi
# DATA AG03XZXhPkF+fuZZtrlG21UG3ZtkKwPhhNY9rQqgZeOITeaRWqwnWmg19xAqjobR2e6AVjNm5+Ux8c6T1VuLS4u7g3Mz6/jxUBxK
# DATA KbkSdbbB3WpSU54I8j+2xg4XJCjuOUGR6Stbwmx97MpLBQByC++IoGONUxMQ8fMMQoNvECggD5hdKpI7l7vQnewv4HMLmkBIRQfk
# DATA QF0smiliFNXo7+C6Qt2yp1DDH2MwseBdNZkGGCqX86LZrSpRTvmVEJmmBF7pUjjnBzTyDdgx2jqlnGQMsj7yWyYy60IJSYvSnZ8X
# DATA nSxZ/KZ1mMHcSO1j6Q1lMq5A9u4UDvbOynbrfn2zvn6/vr4j+ZnU5uSAjE7LUE+56Y2owXIY7TicpX4GrGJ1Vp0BhtiFG27qKFWc
# DATA Lj1VVUP7W+dtFHKEnbT7jI5F2zlgQwruPRRnTnGAe5M9luQuGYkRMv3VX7UzeEQsQUTHkKmMlCsJHAMEI28PImMQcR/WSmPFJ6DV
# DATA TTwBHiinqYaRh8icBxh1KKaZWowUaKCUeDCMZ0dY1rA+2a/lf346HHPqmzYgsw25RvtuakhuPjXgJWJ7yeG/3W9RA9yIXKNZRbLg
# DATA qN/KQ9HJo6RKVIH2KSG+Orw3qzh9Xj0Dqqiasbm8znRQLjxxXgytn3P2BwPU0I4Fa/0fD3GbSiK5IW81O8Zcgg7UScFALwqDejm4
# DATA uCmrI4OUJW4uJg2NVQbvbosdtVzkPjUPKlaDPL867UnXI8Jgc0L+ZCbf1YCHXKpnjPMmPajF9oefz8fz3lY4YzmUvgqPDxgy7hfI
# DATA O3cOijfTrQWov5jL8LhVf7Qhzu6oVVjdWH97betR3QHfsBd31XEdp/Vu79H2G44S9CAsB4W8wzFbpYeU0bSWspJfpW2T01xmQlC4
# DATA LVIvo/gtDeHyKufOPOymtJGM6zmrMhqnWUMxHQDUeF6ynGJmYhVn+Dx/5pSlEYyVVVljLaEFQCOd81Qs5OJxW10opsbVcokBUvLb
# DATA DtlrQZZAwjYp3LgNBiFfyG0GRx30HlnE7G/keqtir9M0rFRjjywZXMkEriCwFIWgiVpuuQ9IfTGr9wO4qhC0Qww0zM2n4a0G17LJ
# DATA QmYZiinr25UvZqjFGkenHBcgOEU0CVRhPHUyoIO2F7tBhxkbvYADiTyDVzCSKrOX3FPON4FWB8dGne5zFY7EmKrYmh0aNzMkw4TN
# DATA zYbMhZF0YXLNUAJN9coiArrETk6nU7n1G5yy6qX9UoyxKt+2oZHSwDi0RJxTGre9ply5XJHoSyKAmT7/vqhetOthRZOJJy+93mUx
# DATA RhxACGFHQV5Zz5hKCy2vm66hlC3KjDpOm8sSc2qtUN5sJwk7jkqCYLBAPPDsi98w0uI36nMQT3BfGgcSMQ06m7ZSJ2f4J3sxtZ5H
# DATA Ti6/jOKsE+u6ZstsW2xztYI78q0KGf8dma7MotkQ/R27oSDkODZ4ounE2mL4jjUOcI0iwiD+Kun9rBv9bXT3zp1bd2fxRq+v/9CQ
# DATA hbRTKnhy9EAR3S+M4x8HwsBrBSM0oNy8uVvJ/l38DmU0ydLXQSxJ5ZGHmKQcNmuWw6Y5TY6Dpr15UcY0omuZD2z18fZOa/vxve3V
# DATA rbVNDBHaqj/ernPfQB1CRQvGsTtQFr2XC4chu6cTAmPGs3NckiWz248XtVQsL/npnf/TmmlyqBZpGsO56IJ2lSwbO0NMaCBN8wCT
# DATA OdDW6kRLhWGidwPGizKGiw4kOtSOvX1dnz8Kfn25KOp8p8yUALmUsfERObgxDdmQZoMb0HQgKO2VYIVB5UTSmNITcUZer6/yQv6v
# DATA j9e23NNyWhs85wOYmk4esA5b3z9z1kJ6LZizMFPg05Lf/Jk4alVVm/HgFUikZZ8YU9BDgjlczs8zcqqlTiokc86xcDznMTlYQuDo
# DATA jict5rUtZqyJH5lM7KL0EskGXWtO+sB75gGX2Zz7L/tbQoMJqGnk4lEeAq4zmRyPxzQQP6TSkOgD2PB+0urAe7xY7m+8uy4W/v16
# DATA 697DjdUf1O+L0RI7HQjrWCr4z4PpGH/MuXQeyu2p76dl90yhGJ8udFo9ubm77wUezUzhR9ugfpg3gmJ6hriZPAFRGjNXMw1QseR2
# DATA RTXTSDHHG+xlcgamlR7KHEknW+4U2k/zJZrKY8/7C7LhZa/uHIv4m7BqXd5KNbM9LMuq9Q1lJXwV9mLKeJp0xSyKL/3TN/HQZ4QT
# DATA yWiYpAvx2XR32O9DfRE5FFTm/tPbfEIWrauzJV69dfCS1smrsSVa2/+V2778rXd+vnAWu6YwiZQ9bXdClukLNfrIBc4Z0yxq+bNV
# DATA Xt72dgm7Qqal7BvP4xV0ipyWeNJ0ipzNfjW7XexlzDW5jRZ+Vr0M9bsfUuEbECx7mX0vywDHhSvDGpaT//U0Y+FMA55iYjTg5F/C
# DATA eHY5M5LMFMi1OBmXM/PuXYV96LI5+a5tSxm2pW87YWEqozPzFRJdnYxtDaMj6OvYvxQUT3oqFb+Hwy+kd4irpSy41RV1/KHhdh6y
# DATA HfgnEgSDUDpScomtkVPK8NlpLZbAJvF05JKccCWMSxHCpJi7qjNjrqHnkEjLkGHDyOSIOgZGbI9DpT3YPxqOpztx3l/bqq8CggX6
# DATA kNQfbe68p+MoexIeYAZbhmWVUVKdhJQwOiNEfgSIKxqgrFjPS7QZbSXgtKtiZBTpKB/cfKEwWxs/MgolkjTC22Wscjhw2G5LTXu1
# DATA y5665aV1dOPRypqnqkS7dX4EV9Kk9/oTOif1IXa6JgqoMJ60PHjyLKJVQ86ojPNFi5oxRQw86p/CyM8cm9NPrroVmTMn0RfEzP2d
# DATA oI5W/Udr2zvbsbcUSXXDrCZd9ULsz9K79A6s7vtUbnr8ruiYmnGXeWLUHu8f9Z50+WTLZaHbbTQc7HfflAnoDXXaq9HJAIETurrG
# DATA HmSNaQ84DqMLxhRKHLM3hmWvnXy5vjSVjGrYjC7WRtG5dDQeW8gGSXCuANszoSMCxVwWWctFqsB9Qg7agjzCn1jOYPr57K6XCI6r
# DATA NXzfGAn98v6ReLGA7xUzMMCtVG7iEd46tP4+oKivHU0mo+qCBnqv3lqkULfQwzDNchlUxhomOKRD8i3UJbPdFiDNmR2/a0QnVsGz
# DATA StB8Uga/zFGXgjOFmIrqk2rUsNxBVFVFR/EejxAXSDx/EC8tv15ZFP9bqp7B1XMMkXE19cR04I0zByyCxK3yeNhPcy9xSxoeHlJg
# DATA 81ncGfcwHTEZKctSBzQcSf3hWXzcflYG0zs8tLR4TDrIZ2Xub3wrPncroJjT/aPu/vtYwkSMHXQ1Xn10H6VLQXXIU/Hfgy4gKdzg
# DATA edeDAaOwgMZWISsvUJk3ihXBfQaFce1vZbg5pkQdV4bvv7VYXSoWK/sIzFAoOk+IW4ycIAoUEg00/Q4yeQ5s1hcEbwMuJS4sLVMw
# DATA 6njSGnXHvSF40sXLi0l8fp62ucKIN+RkiWPcVGAPONrRV9tCfSaD3D0nIpoWf54pOl43jbcDt218WQZLMASDSp1tqU3I/my9cabe
# DATA EK04V29BkyB7DkyW9jfkLnABummubJGmrLUWko6rkmL25eLOil4HDQO7jDyzmABdrC5XlpYq3xUiyqg36MY5mIIyeMLoPNi4X7/3
# DATA +AE8fCyGrwfntsn+qLYY4yhKfhC/sVh9Axne7du3quI/4+vCSWeEVCwj4kL8Rg8T+oRVQ5Fp1fFQyZRlCIOtLsC/+hqNTHWB9cCW
# DATA 9zqNmWwCjZQuSZKFWQ5eO5/Gk0mYKkthShwWXPX+N+N+53Av27+4imAqBZ9SHBO2GwXgz0uge0ULsoK+nL8ETE+qR6CpUctUhqbq
# DATA /XNoUDvTNQrycGbrNoOKqNw2sXM3somQRW1IOUZ7xuTlVd7pxwmCCsmkvpWV8eEJrNZNvFOQ0HegMGi1xOy1WkXjzYqg71abXynE
# DATA KsIdaJZQl2uNWOnTyxoGmkBa0L0/JiifCR96WJOh7S8n467iy+WTcZ/v8GmgDMDkuIOBWKX2buVPiUcVQS8MH4EnyTIHrSLzOkm6
# DATA ZeA7+heVRLKRi3kgt8IQZkMzY2TKZSBf8TRE4dY2UQUmHWAM6dJ0srcdiGKU6BE5MDXhrjVE9njoHsu+9o7tNKRU1DMsk60q1Dky
# DATA oJhgD+EOghiqXY/FnQRN+vgs/oGnE404Bb8qNphCkFJclAn0WuucHI+SQhBgHMslDQd+NfDM8bfJJ7uDRJBXq53s93oMMc2yfD+r
# DATA hd3YUvyi0R0fJiWbmAF0BdPXyTEXg6evwMtJnktNI1YtclpQsrVd4IuJmiu3PUU1F+pVx4Knh14CxU8bYj4v4HdloaOXUp0mA52a
# DATA Mhe4rDOoQwKAqdZeZsJdnpFRnwve7I6SoW+j8WblyCVaZbCtjAYZeMFuW+Di5SvWHNIEMAl7oOccBf5lEGZmOyR3d3svddez1Wos
# DATA GlTCuk0xfJmVKssYSNB4xHheDdA/C+nwSKwrJ5wDQy2e3V25KRqZk1nh700sOm128i7E7Gr1Blx1RF8wXWRXPTsjmtYUa8f3QPSV
# DATA M3RKs4rp64TcKym1PcS0WX6Uwc22eH6JtaO3Zx84ybNL+L1QwylNFI3FZnaFhgiQdrY0yF36zV/FbGnxy+2qRjVKmydZsmkplwhb
# DATA 2SSnMbeEqCsa1kKzUauFTWq1YB22WtwimOOkdzg4QWDFAnxt9yvbaw926luPSpH+/c7jTTPRPF2nPwUqoBRxKpb5ljiJnWpdi+//
# DATA QrL33KWdP0lc2D5NBK3WoRbtygkaluGT7mjcPeg9y/D/tKF6rTS9CtQwV2LMQPPEUTjBjOgu2nO6VCNadPHP0cWfX/z84tOLP1x8
# DATA Jf79Y/TiwxcfiQvPxc/PX/yPi08juP7iI/HYxdcXn1x8cfHli9+8+EfxKNz/bXTxBdx5ji9/efF5Jbr4f8Uzz0Vxn7/4CN5+fvEJ
# DATA lP/iQ+u5CP4PFX9+8fHFc/HkVy9+BZX/d/HIHy++jFY218ri6teiLKjp+ZvQrl+8+CcoSFz/WHz/jfj1XLTAafBzbLAo/+Kziz/h
# DATA y1hAxT1lkw53ZXW1vr3dentl7SEPyL+Jsr4WjfpU/P0CSsvVb670z/jyH8XzVGlkFvfi1zgi7+zsbG6X9biUIvH419iLX4giv+Lv
# DATA vxbX6bUPRYW/CY/ecxi9yBwoZzhe/Ep24M/i54fiKZiifxEDR49BY79QzbfG7MWvvDFDl/XW22KsWo8gtuceGIzWfriyU8eh+/9S
# DATA Jg87KNr9B/gpp/0rGAFxESjvOfSXrCzYOWgEXjI6uXh3cVE0/f+RxcoRx9/PRcNFj70GS4Okbjg21CHRry9+9+JXYm6JBmchywib
# DATA h4OGg/knbtXvsL+fiq9Ld6Mf9O6lNkzHBwTalbZ0fie+fAbt/IV47vMS3sXqvwTC/Fz+fs7DiARYjUC/nVQX2Oew+6x9POqjN6DX
# DATA OKRQbprFLP4vqkG0SpDq74F47JZhZZ+K0fwFVvyheBjLEvPGr37J0/Xli18DpbsFII3+GXvy64vPRDF/xJFon0yGZivP05myZIPo
# DATA QqU5tJAfLv5VlAzT9Fxwic89xhFYKTyZnyEFwkr8ZcayFl//Z3TxBzEnP0fa/hJn4gvx1FeCfD6/+D3eobp/A+xMlPUFTq+kMsHV
# DATA fiWKFE2Au+KeIMqPKrBp/M315y/vM+kLGej0m61jUXzu3r6Nf8XH+bu8fHvprrzG119fWr77N9HitzEAJ6B6E1X+Hzr/N27cWO2O
# DATA JxSK3Y3YSQmkcM4rq43fpFvsPo22pCVOOnpRmAQGbfeO8TwrtcHyNxVEujx5Dc5P8vswmcM4IrDm9Ht7EV+Gw4V8ZKwK0yKlunKq
# DATA vgoWOoLzxRwVyNKxLJDO0iXLsNWii0kpwhMNK7nFUWCQJP3CPBwMSghyymG5B+1eH85tzKRrsZBEPgUeKXjdz5EfSl64WRcHAeC8
# DATA gud+/uK/M7cFVs28kuUxEBZw4/gaHhQ7I4lslgz3OTJbUcVHUJR46gvc2p/HLjK9IXCLzhcaMfcE/BChL5DIEVKj1aBL4rDWHk2g
# DATA N8OTCVwki6NCtb5juL0gjjjZBfaHnawscs4IBZC0K4RxJZ0ZNQW2Ru3euHA0TCYM56FvlSh5kDl1SS1W/oDkfSXfZHuLeBt803pP
# DATA KEIID6tGkUVW14iCDcR8PM9Zr9ox9uDEto94iWJnHlHUJP6Odwe7493FeKqKlg4sKPgAkfAWLeVLIVJEKMyB8AjiNIuPQvbA88Ln
# DATA L/4BiAEEzI/xFUElfp7pkYEkAb3yIQCWFpdvR/P4Z2qD/92nPRYNmIJV40EEkY0XfStLsRMluc9N0VLIHL8E4TJ61LunUv1tddsd
# DATA 9ISKkqHLjmDquz89AfcYcA4HF9qThDFrJYox2D6AhiqKAFpE6GKO8Rt4cYqrpJrYOwWFf1FNtHWVglmYD8TP7ix+F41xgyH4OcA3
# DATA 9M3oDtCk8sbd2+hgg4xCVSt7tSFK2d5+KKNNkqiDGasQ07SXICYB+ApNGDf/TbFMQE0kJnLws+54KLMaUHAJP08rViWs2os7w25C
# DATA +AbmsomlI+TUnsDaEb/04rP7kjPY2ETl8ThlkIxAYvwE2CJQkSOb/x7WAtAWneieZ7tuXkX5ig/AOOAqD+wVBYsL6TFDW4h1Twbt
# DATA 2vaeq5yrl5+nGebKPgPDOQgkfDpnwlH3Y9iljBEV3EBceY5HoOfe2SQHp/xWWsEJpUiWSPpEAiA+gEHQkh/4N22RP5MGrlcjmCcJ
# DATA w5BEe8PJUbS1vYILtr56f3vlTbFBcYqcY3ARxLvHw85Jv4eYOQa7Gp3s9Xv7gGjsEYG4JdiYRQ8hfsPMLFDSSL4ubkl6GrUh1QmZ
# DATA f5OkKsuU/FI7HBuNe6XmVJK5Kv/N00XofQO2AzENXwvZ5yMUdj6SujFU2IWEnhe/kH6YYK4NDpReLWhZ75CXgDNWlU4XBJmCl8pI
# DATA lFXBx2CSW5NhKxEPDjpJASuUycFqlBxsqQmpJyVhVAbDpwVJG5WTyX6xAr9EK45HhSm8C+W9LyLUu/2RRoGP+CHBD87q/wSn9a9I
# DATA vfn8xT+iSuLDF7+1syAF9kAVRDI6nS5wGZavNNlLb6uXE+N4OrtgypIYIk5Qx0IMZSQKD8l4ODeC08X/oqFDken32KjEkb2QoyjZ
# DATA yxCylKpHDPCHgoa/RK3IH2Ov6QGf4JAXsPGC5wcMYwZ0XYghR9b+kdhxKqPuMdmPek8gYSf8ZAGl39H5qEz3DyzFsJ5QHkpZ6wLc
# DATA tmBPZspTfPH/o7LrU9xcP7UEPRAAbXnWFAndMRWv/wkPN2pUUU405FnRQYmQPrLkM2q1HzUcMJvY+IAgQIoB+plY8zhIxBmcPrcn
# DATA w+PePtflDpwqx7KFsPkjf7Wia27YadYsGYiFWFaSEjU3koFsnMXKJr30UFKv2yOnn24Umv0w+iTJ52UyJJn4lFAFISkSH9DFOgF9
# DATA 5wjWeA2j78h1HmGID3rPanFl0k/KcWA2ES55mFQOOsD5C2Yl8dO9GA1LgqV328du1iy4xoZLr2PGEwf9k+TICQOE+pLTwX5BPiP6
# DATA MBgWjGjuYaJ88mnSMcid1iVEKvaNLiB3Q4kxda6YRyvYvKRw3J0cDTslxkFwEPjMFOX0gBVdJjORGydCuOIfCu/eeuN24Dbws+i/
# DATA RIvDxddfz+Kx99e3zTZXBS8QW/kflLHDOPoBN11bX1OMI0IbgbSVIFu4K85UDuaYqUqqENIKuxpqSDGJoWa+SqwDdvrBYSFudAZJ
# DATA c3cQ38RuGt4Zcr66fcxIDUkwlNuqeEf56HXHx70Jhd4XzuBOa78/POkc9Ntg0h/1yOodI2AAzRt5IaiHOOEPvXu4P6TX+C01dSmv
# DATA yhQQ1E5KOOE2onvMSY4CjQMx0EhEYfbGKFbJQ0ZNIPmpp41k20/QHUWMKLA4/jHmHyp/BxVSwYQT0/JLXPwzEIcy3BIVie3ixT+Q
# DATA AP8lGnpx//kdG0C+4gOdoMGyUp89J0smPBI7yHAm3J/sK8Pz5BYp/gVJ+tOLz0RlYLH6UBvgfoEbnrEYrPqZ3V0mhMhiu1QahOhW
# DATA fjLsDQoH8dn752A/fwJe+uSKUrKGX2b3qCCsIubeZV4DzuaG1IYUVIok28khCIaUcDYVgxXMdn7EWowAUCMx6Dg2oCErN3fLzZvf
# DATA 11cqJnhk82y5BIlDsbTp4kuaypYWjebpR4IzoH9zzAES1Nr4Jv69GWMsBFK97IiZJhZnu59odFB7z9WFe4/LrwtP2uOFfm9PpwJe
# DATA EJcXLLkw7SFDVpR5ghQXpapvypm6iQEg8U3x2s3YjwOxw8iMvEOutsPomyg5IXV0fu2J4yMW3awhS7kJXIyoG4st5m1ueWriJMOJ
# DATA yTxrmEEy0i2e1gic5sYy1Y9YCFi6TtEXIGGdR6W9f9wtN4h4mw2FeApQQVzgdF7jEK3gOujy8Cc4J36EzO5PFrPjNpFYQI3148u1
# DATA RhufyNRoz7CYFA9E6/MneET9PFpZfVRX6t4Ejd5iMxt198UBUUwi6Uyedfe3ManNT0+G4N8Ygc6kg76O+xPSzSRH3X5f3if9iRAE
# DATA 2yPaxbAjOkZydxdoaFd8YiNy8gZdvGFeew2uvfYat9CgD0pOxQ3mv3FxQdLCzVgGEdoJUuPG40FvImSN+0YkxFbXNqTtPNw2z8i7
# DATA g5UDIcvUOOKrPAQRscsedhGHS3Ntu4N327BbBJ9F3mQ1hkNyRHt2IJBACEnJ0VA89/hRO3m/tiiku92BGv3aDcHoaExvxjd2QUnE
# DATA G9Xd27cvMUC4eHINjxwYY1DEuhKD1u5Dnxo7UJJ4a2Ow2hZyeKc9rs2Xxf+ixVulpTvVxcUq8Cmr61uCsMS++bNu53633z7d7u7X
# DATA bt2FpzZBKZ/AYaA2EXsslr9Gls0mjW63c++0ho1P1MA6YxEIjblUVEyugBiJJUGRLCNU6ZlyhgI6wPgLwDch9d7kSMVqjqUka/iq
# DATA NoxQDlMrLX6y3tDyZaVdHQNZKNObFSaSMFSgihqDr9hpM9fFyI8Cuamscf5NKdNy8GRNZlb2n7Q4/8kYB8V9C5RWo3BoieOOqgbc
# DATA cGN2tV3tirQutyuWvqtdQY1X247khjaZPrCeu/Lo1HKalqq66dWYruqz1WmQkFG1cQJtV6QwKErmU2i7YorQ4YKd8FQSNM2esKhp
# DATA ln/pbhB5V63EvDBuatMWX2knDDkKM5ikAW1NLs4VglX0z4opJMPrzpZEX41+0O2O0FIp8YsiuRXjiRtyeg/2+yeAdh6BZ8becBIn
# DATA UR/QCPhAklT8LOmNeNKXQaS8LKvGYFqrmYI9uVOmMbyihYIiL3nrWViX5jN2ukzaCHiYLBDKsLKJBF0jCfOknwTyubP8An5KBNhm
# DATA 9ARlF+sutDmE8RSUWci88PWLf6Dj44v/SY4ZeMBE4zwcMMXO7KQAIjd0UWXDakyz+KZ5C1rSzOFGPsW7O+xeDVu352ltKUYu5X0N
# DATA 1vefEGAJJnBlFRmJZOLlJz04rhj8QKcclAgk3ag/PKw4Lvvxxb8aji1iRKviAGX4NSIkn8492qW2656zbjc2XWLYYRFdbNbW10ra
# DATA oUL8n83tELELHakZqdTSnS6X/k90UTw5eNo6PGmPO9+gF2C2/9/S8p27y7b/39LiraXFa/+/b8n/b6cLtu32uNcHwIcEDC2QN5Rx
# DATA iB6//a6QYjGbLm9HJdK/9waUdBYsEWNKMH2a5QJ4sD+Y9Gfw90uOTiY99QLFy8zmAci/AbtIKrjQYYcivKb4zZHbX9g7Tmz+jqPc
# DATA 7TvZXhfdwZPa2fz8MJFJAsT++nC1tfIQXeZXDYXvVD+7LfJoNPYx8BH7hKyaLz6E07aOgPhc2twwHEP8+1u4KF4R0/pmFOCnB0Lo
# DATA ego4VRcfg48MxhP84sVv4qk+fGLMWsZ2KPOBSAjCox6aKY1B3kTbjYWuZSP9svUa3qw8bQsGLQf7zu3FPICa9OYElNUDaFExPaFA
# DATA oJKlRQ9m32j8Dj1Vfzay0ep0Ye/3+n0XSFLXkmVOsw1pdMrUCiZpx0nVTvv0ka2fBlMsWl8/Qh06kMOXKkBIkIm2cL+EJU9sM0FL
# DATA HhjVyPxtlo89zmft++sy9o27e8PhpCXZaUEMW4lVZPsTcTwSi0xINMO+kGRqrHLxVL9lGGtZAkhAJ4PepJaqoPFeRHxYrcrSlEf1
# DATA XgntfWH5YeSkQK4/l3vFcXv8PmrW6SVCfSGwjJg1jzuIlieGu4wOXj8Z7okFLjoN2Hyj4VPxUn+YJDB8/d77XamoFGexybg9SHqw
# DATA 7eHB0tU8ilF8ebUjcwKYulKaigwnChehs3uLZohRkzpEaI9SFZoKsQjyVHR6lJV1clRHP4qaTO9BI1iktFa7g1S9oV2iqTkEUDke
# DATA FVHIjYhz5oq9sL3X7xpaxs1hMqktnCTjhb3eYGF8HJUPIq8ZVjVpKjpEhCqfwAHIUNMZ2kr0iDcWVEwp1AXZw1FfqsS8p6jJMa2l
# DATA CuY5t+aJWglpI1BokrVKfx7eyijIt8rEOYUVoFDe7cgNshRR0LJoGochdMXwiXM4/3p61Ns/qpHMVMEfJSmVmYnDxOuELIjZp0ga
# DATA 4q0USxM35TcAYbT3dMIJPngqHsIaCrH4YZsZxAVvB+cC7a2eHZprNNbI5yRSTtP3x8MbFXTlS2A7oEQkJwnkFachtywUGfVyOzNK
# DATA DJQX4m3/HhKp2PHpa45G/oR9pARPe1NKz0Y43p8pFvjiKx5DaQtRw8sXymKMrEcEUboPiUv2TMjCWEOinprSLY5wdLi2dJT+GLtF
# DATA oqW6CI6bbmAxjYVy/PA70ukl7fFxC/gveFAwqSLR2XtgMbQJMmS1WIwRatoCW18Qu5RZ/4rgMbJ8mUoOZAvQuYEKQwrBlWglAjlO
# DATA cDCJkjoG1FX04wVVRT/qsQO+wTI6LuTt/rDfZ4Clchl3Y2wb8fZyWbAforka4kJqRifu4Q4DaUVGgnpOayv7+yfj9j7aLpZAW0YL
# DATA R2cjl5yqWQymzpArzXgBJsJ4Y9r68WQbQ6OJjRXnvmMxXk+PugMGm+fgsXavb2guw42xW2+aVDO4RM5VnEbyetmiWzh7If9cLN7P
# DATA Ifz1Y5u2Lz59MyL/JPRp/qO0wKaKMMgP+Ia8+DUUAWZScIpGD0gLjFatjELRHi9zS2LsMFwDgFCnbDrfOEZbTiSy4LtMSzGcIcQB
# DATA u6ZatFUHmOv79a1c4F9cDHUpqfDPxlK1qbCo5LXqUhPUroCyHzdJj2jeN1mmLJVZJgWLcTGLTcdsPk301U5vzy9+hw7uQEW+ZfwL
# DATA peUvem588YKYdkdABx+CSn+4/753LgNHeIQwGfAJUvzaaK1u1Vd2og/ox9b9d7fk9/WNtzcePtx415JUCL1fiI3jkxFA4Uh8koMx
# DATA nF4cx1bEynfAT9bWd0zsk2wsFB8PRaYB0G+01h6su0rbH3RP94ZCPFqTLS0UsyFZZmpVGKHFGBU2fE8/lsI0GWMGCjBx2hQXC/BP
# DATA ia8AsEqr/qMMzbQnC2pAspe3MHiDmQEWEyshBgUc8R+Gs76Zzv++RjSEF/+AETfEK8PaqNg2e5jLyTB8zGbPyAC7CZsczFqV0cG0
# DATA XWAw7z+hWu1XqTq0QAelRBH/pdkYKFFNuX0IrojfkAkgU/+/tHjn7u1brv7/9cXr+P9v5fPqK+rgDRnIR6eTo+Hg1tyNGzcecup2
# DATA yAREVCKd1CqwTjjVO6VxxwwHCAcHeQ3Gw5PDI5QIldSc2zBw1E7AIKB+Hrf3yVIAwC+ox4Ath26C3heQWbYgJjiZvCNYY/8q4AWE
# DATA CKm+g6vVhKpNNz4Az7CsDVjZybgv6qqMqXWyTm5sCW7DxjGnGkC8x6hFOzwgNnHwDmOez1F2cjSos72+ha7+QpIzciTMrT5cgxMT
# DATA znkfJphULlLCiOdWN9Z3hCBW3wKsrZ2tjYf4uC2GgDJ1POzHc9v1rR+urdbtMxiD1CHFKDXi3OP1tZ3W1sbGjpZtQs5ic5uPtyCF
# DATA ByQiTSmz/GRJ1Lyz8qC+jSFSqMXg7C6d4dMBKnIwUoqSTDIMLWW9iDm15ym/AM4cvYGYSgat7R3IO/uCnAfiheLco5UftR5uPGjd
# DATA e28HqzTC5pXallJIjYeHYqwTzo4zljMtCAowFBHNvhR1n+jwGLEqNiF8MjmK9sDEJtaRGIcRPZOUOLuHlEulGJ3gMbn9NGIylJHg
# DATA sMbo/EYUVwOlZqsHGR/xAiuj6MhtJ9iw8qiihwssH4WYzTO+wGoTI50ga2fYhUPUJ7OYy0ZI/YN+KE1hY5R32JWB0DzRohQcE53U
# DATA h3No0awTjjwcMbsdX3PzGOnGz+7zYKu+vW2L3U6HKUeKnFdUKch+OTk3B0NQi2EEKPxTCJy/ZTHWCGurAUs+gHy+Ppy8DeTgRJMZ
# DATA BZzFOEron0OZNfAvqlO7nRXA+BYtghM1UhIgqSNIOkO5JAaUvFgnT3pD1MXJChpcelOhF8BLglmIJdXFNDTAgwShJlIbAsCB5NUk
# DATA CBbMh9oXChbeUyFfJgqpgOa0AgbkZwWsCSJorauyUUW/9w2jF82GfBBcn47bzwqLJZyKstsXPTLNoldkhTgLtaXGI2q/VhOl0ou4
# DATA jHEOwSkNQhR2ny0ulnefLR3sPnv9QHz57kGTU6bhs0VxBl1ebM7ZneCJgXYXAldvRo2zuK3nEUsCGH1iIvSg+I1/z5vFRnn5dtWt
# DATA g7MQrlCWeVHQXChzH+Y05HdCPq1UisvdyL+r6jAcnxfYjvH4nKepDad6Da6X6QvU4XnGQrVPGOpMYXpYSW+qYnobwysdyVZcd6jY
# DATA WU9KezHqdznaSg/Y6Ahh0tn7kx+JeYBhl6cE3aohNuv1uapn5YZsA+AbnsnieZMVXRPVJW7mWNQRyOUHmzQXaS1K138PsFqJqQvO
# DATA rd/G07q8TOPWwHGrNoNpGvUQoDtKgZd7cnJcUIU2sMBmZtmCORSm8oiin2oUnTNUI2rRYjXo8uHOFWcC66NJESwvymeu00tG/fZp
# DATA 1MaIujbkZohuLEYMNnCj4vofZJOs4RXopbIVoqpBynrz8AhUbiRrMFaQtwnJ+ma0JG+siqEHvtPvDgo0rqEMHki62xPMqGE9y4nr
# DATA mPzxgI1VuGmduuN94m9Li4uBd4gAqHHz+MyCWYvbpMTYFo0loy9T+g3JLKthFuoU2u23RwmkOMHZEi9ZVFkw6jkQ5JAcUUUkDz0F
# DATA Igy2BLevotcDiAg/hoZsSeoy6pWXzO3e31LOBTvf7wtSsOQhw8lSKosFsRDjlwgf/eEhM332dOA9F3KmQqqiQEZOyVUw5YWfEzJv
# DATA dOXaAB3vFYKXKE6XkiMZ22zp11gGNNPNqPD7g05Yvfru1sb6w/ekTtVSttZ/tPowU9nqIRQoUQz4pJ8ls+oyVvU8BOVC4+GUYEWf
# DATA uVOlJ69CcEUy7FJdthKMkt+vvkPB4wHAAfmMlUA3DRVBjMh+H1IYH3RcPyiDS2nV6kGH4/p9umwhdRfoAMRnK4jzmOggUD4ckbRT
# DATA iBsgI1Bevcn4AHfw+LX3yq8dl1/r7Lz2TvW1R9XXtv8+Jte+yuEx7fEoRjTRK4HOIZAyC35RVeQlEauI2vhkclB+A6JRoedJLWY3
# DATA DymDcJuk55HfLUZjYkrrGuvTJppcVLmyuVlfv++SYqqDlRpu0KhSS6uuA3zK+McMQU22IYkrrpTTkEdLeXbQzWLeksUJHMIkAXEP
# DATA jkzZFGYwMco7J9GtPFYml0XqEOPgpHJCZoDf7kjxAoFbFp9lfpU9NKY4SyMklSZG79DdTVt8roizW+dw0Kg8Xl/5oRiGlXsP63Eq
# DATA C5Zt8admmulr6765CiTd69/riGmfz9FwLGFFMOjJnuVjwQMYAgn9BgEzg54L+A06TiiV7dba9lb9QUEWIrE2UqNYcoyiPgGcDPbb
# DATA dNAwy2eoD0uxZRvlqPVJt/u+FGi898v2+04XQT1Vk+XAaaNgPx2g0VQDTnaPKRgYX1QYDrLfZknQHvEvGJMn6PRW2EOe3VimA4t6
# DATA olGFx8ZCauvwIyAA00Pg+s3lMHhYOqvPaE130OGTDAwyZJstjOMyfIBRA6JB1JxnUProB/X38FZMnud6nPe6h73BIKWge/UHa+u5
# DATA iwL0AmoTbPkI6KFLB+Ub3iRPCyEXfE/fldcceuWBihtb9fsrqzv1+5HRhibuweKJBpcL2E5FVl+I44/gUYnGtLLWPN+VgFD+OdYy
# DATA aNHptUF5TOTxe1YFgDo+mbmXa9GZrJEyd5YUZ+S8rPJnINUeizmUhdDgqfKSPPSDVhmqwtyJ8mblsD/cK8TzUqnRqN69DfoifEg9
# DATA Faw5ERKK9/atZQ0dRlWC+MmVZ2gTEMTFViXgOx6rM8ys+A4deQwxHrf1AL8zxhvcSMisgUU0jNebxeKVH5RhLPQeZEjjvW7WkAQ3
# DATA pFDC5EttTy+zRaXtOqn7VcY2xPgck97gpDsXCHQxUlin8/+c7NM8HRFaKtJmBZgznIsEt/vxbjJfeKvafQbGsd3kZvGtAkPCtJoG
# DATA ekxzvigerMHDlfnid+ys1WCsqTwqVsM6H81Zift8AHTyVJD6B8hXPmAp7wMdGPkBYCy99X739APYMkFJBjHLHyTt/uSDToLQAdCZ
# DATA xlITa15LGWW5xOjh5abh8YYpundv7MZxMfiqaDgoRLCEYvS3teh2NTVAyeGp9I67pjxB0lswVAyiiAxBm1E4o/Yj+hN+g1vM3QN8
# DATA gdgAbkBO088RM7ImrpYk0gud6I21SPsN/FE+9VRXydiEmjIGhbdxqcIvvNU7LhbaJ5MjscR/hqpEQSiNaq1JxLUnCKA7/kBMZG+/
# DATA CDS2uw2YNON4d8ko29xU3RpirkMU1rgheNZbu3sWcYrr2/XVrfrOB5sr29vvbmzd/wDTvXzA22brLbFvfiAeuF9f31lbefjByuYa
# DATA XVt5vPPOxtba369AWqSiWyhXpjpTbPx4d7w7aN6M49k6MF2oaOwmu9vN+bdErdNEmQ++U4xLqcJBVjN297qnf2d00oSASvu9F9s0
# DATA kFV+AWB5xOtN/ivKuFkpN+erCwswdMnC96vNm1X61rz5fW8Mv5/d+mdLe7uNxmL5reZ8IyoviH+/X/5v0lrkvSchvfaP2uP2PgRY
# DATA IzCP+iXWEz4JClLzIsRHTGKQ2wST0m/jYrq1HJGPo3XjlVq0tPx6lsiqBLr7fFyMOGdnQlHf7WRCSO6VaOeoqxS2luqONJXgOUJY
# DATA 7ehWUQEYPpYHbS21PPmJo7D8Spl7J6QbhjcAckQ2Fi7J7+d8uO0DYu+kpRxRWuynUtAW+C0ygkfHJxPwPo4e4iuIQV+Cdg4EO5pg
# DATA g8F7gpwExM/2hIDno0n70DC9j4ZJj4/KOtqTRJ6t+qP1lVVIObVV39zYXtvZ2HqP8gJPJsftwYJCvSmr5rr2s1RsNEHnC85voE3V
# DATA nHxG8a36w/rKdl1Fe0qzHjutFLTiKZaJmMROVzkUUsnJHrjULmCNC2e64vMF6Rm0QHPxlnLraKHrRu3M9dI/N5zgCacsqZ3FK/uw
# DATA D4FaBBw4ICAF8FGfDDpc/U2UaEuQuV2UW15lA2EVBPLyPlyLAzG68WNBheWVQ86LrafAPEfE5/Sm4fjJ3jsF5eRhpMwAIWzcTUbD
# DATA QdL1TqB8nWSi5Tt32ZMEjphqrmH7E4+DVVw/cakJxJG30UygYJOojG1Y5dYF1MvLUIxYCthHLIZRPdqHqNTSlFxwahVP8NbPviIO
# DATA mT/Z7QieLv8BPtk+dKI1x3adnXH7AGwtvQTLw9Sa3kMjsaPL1NTWk5fpOOd1gL6AF7oV9sXXmCHJJ0m8qabMhCkQhUfFGhSx5eLf
# DATA 4ltieMySp3Tih/WtbSE1KOXbGM/dkxPBugvH7REgqnJ5EvQcMnlplKTBaQFeAjpduv367Tdu3b39Olky4KrYibDIy7SFx46adDMq
# DATA LJaKYh0UbkdlXB1Urg6btdxpqpkWm/CxK+jTjZrwcQqgMGv8OEAYlzNg596xVjHiSktU3VzDsL0DiQiZqlj+N1avhcgfJpr8i9es
# DATA iwccy+BhZU+KmSgVlNLIzx8/XrvPr6J4gV9zrqz/+ri+vZPerkRcGpluKC0ZMX8sdh35i5PcKijg6hTvN3aACDiBzRm42+K3bSIT
# DATA fc7SPeVXiD9e3155u97aXNl5J7ZalM+uKR/2rJq+V58eM0VJerAMaFa6htpjFw1LP58OiGUQiSqqhGoq15JpVKS+NxabjtKPgkXR
# DATA LGemB1dvFImvr2xutugohWJ1COMLPJ1rEfWE4bNMfZJS1Fh9M0IoQA9hq1x/rGutwRHiABA+z+7ePpeaBtYw+F2SigCEyaU8QAaA
# DATA LLMRehr0rreWM4no0dr29tr6AzkAvCuDlgIwX4/b+5VB9ykXp+B/SxF73Zak+3UlOWoLyQOlsU7vEES/YsB3LJ3uS0J8J6Vrlao/
# DATA d1C8ZUFAUwVz4Ra9PAY8Q4bUl5gIguxirJDBGxJwENwDMVRbzxw4ryDqGDuyC07CmICF+Mmwf3LcBUfghuUiqLwjG/g6qaLwGyRv
# DATA ohJ7B0HlSsFYAvgkM2fK4wQXpIyEoIno+uU5YAOLyVu6UqD4btyysXIjr8ZFIZUsN4tNQ9OjlqGYvdMRHLzivd7AhHgkQDhmNkUN
# DATA +Fj1q2T36hbECYj7wKrO50LeC6aXAWwVDdmQZih606J3rqr1aOPx+g5U/PbDtdWdQDI0Lt4x3OHsSb2XrDVE6fbWIhGBjQrkkKDe
# DATA 3fSSVvkp0hKop7wIK4h9+qokl4JPO7oIilnpdRCOgJ0sq2jOnTXvE08dJwyXhUQxamL557kP+AqAu91OizdS3Bg6J8ejpCDt0cVU
# DATA VAsO2C5MwXwFJYE44gNhQ67iqED8BfUG0q1Tolu4WLgOIIUPeJv0QDFhYtyqABgOfonK99D0bnSNoitC/UJHEIqIxZfM0YFbqOPw
# DATA GgXgHVD1cFBmz4TdAV9DWFobjjc/1kWIdHXkxULEARslDj53p9ZLHamxBXyojBLhRxgiSPbrCkMjLpcHw6fiC7dm5pLGNFKpJchD
# DATA AQKkCAkWdPKTUxYYDcnF0AABAC5gnvWBY52qvKeCF+Km9qakO4jpbHeiCWDH0LbabYstG4db6YBSRUyVeCB948xIQ2CJmlI2fSkB
# DATA U2JrUl0BRqXjMrT0aIK9Zgpm8hqPuNgHuqbcmCWuccNuLUffq9kCUC26vfjduwqz/EjbFFg3SjjGu2OE2EF9ELjnx83iX5DcJFM2
# DATA +DKS8tFEjVRVxWS3Wj2xYlst0YT+AdmWzYhlcbGSTnbqEX3E0W+Y5xxVHYpcWJfvCG+cI8wy3X3PKKz9pMvt9lQT1rBklcfvOvEJ
# DATA OmSd9KUdv81o0K65rXYt7pxP3vF278nQLoaeBSEAvLQpwokN/5Gym9NTgrXK1oThJyzCW9/Yaa2ti4P4Q/AG01VLNRGV3Ij5dwCm
# DATA w3tCDws4dDHBSDUluAGY5+Hp8WIKdw6c6UMZp+QBEweWKMfzAciMEbsCTydpH4jktEj9rRuyJYYkzgAl9vUbIw4GSlHExeqwt3wb
# DATA 0o/A4/lct8LqDndQU1dbIYaqsH84NW6YS3jweSi+6QlwGpY9C0zHlhuiWqSGL6Kma/Rl8Ze6BvJ0ImcrfUwcYRRbtPyuISEOORZA
# DATA EY4jk+vkAR8Ai8s3N1B0Q4jrGNIVniGeJVGmHQeEYY5izE66eACTAY90wDPij6KyftcMJFgExePry4spcSrwDse9YY01GT/Jvhg1
# DATA QaE79a2tx5s7FmdSTcaeiVIIdlxIUFXVDkAKNxMLmIQnumImNeDuqnMH2sMOQTUTOwDj0wMkw01TAVOWcXHEwSk05+fGduWHVzMT
# DATA 3T9qD3zuiTpjJABE9iATAiiM2/uEiRPkMPIm6kwNxpkWzJUl123eBweBe4+33/P8P09DgVTkPex3swKIl0dCfOv9rGuuQOp3MTQZ
# DATA oVLu4580l870jhiuzuTTST7K5qJvkbMhTQdxZkVLapObdWfToaoquFieLyTKknHkEDL74bjd6ebY29M5PDKcIKcSXUMlhDn+1FEh
# DATA UQyftjq9BHHLLKglryMQQijbiewCKiTSOm4PRHEdsnkhsU7tx+bKg3rr0dqDLXQxwe6sbVk8IXUNwM+UFUC3vlH6Z2/y3Dvn9MVj
# DATA qANDMdwp8Tn+3lvL2HuDL2uWiRu3+pnu1TWzyOEwCFn/9I5dYsOyC3B2re9l7FozzX/+HUM5srnyF20UEFBHYfZ6Hqom6zEmt6qF
# DATA ba2v06NixiIaY+Lq3ew1GYjYdvJrpFJsiiqFsBgzkQpZp1ZGmDcAAzQADE1ojkNLyg5rIcV7CsRQq7aoQHWD0ZcetZ+BEgxoAB5w
# DATA 1XP40j1Q/qBSLrU+BqmDXUWLfSWWTiFTVnfM9cOFXieWjFZcAtFB7SeWdsly9AgRW+GSWFUW4U0RzMRxcWunpSKIWF6q+aFOc2F3
# DATA T7Wz5BTVAw+O4zKffMrNs1t3z3f5wVBU1wwknLLErQ47gSYyGAoAam1hASbZkhUuKSBc+YlwJtZ86U3M2ZSL1SkHTH8by3N2JKO/
# DATA B2IA+hFmemkiqHUZ3AMdtZSMaSvkpNKiW2Brf9zl6CeUSKYzS4rOQyQUHfBnrBfIbcNuiPkWhE/ddruApYRZQEMdg5qM6iR+FwMC
# DATA SWqEIS4auXZr5vDpnUvBfRtTaIgaxfCx74pFVzX6Wn6VY6Db0gzJIVci8b6U5Hvl54iXEt9Cm4cSw16GJ5NjVCDCVaWNJ8DWxurD
# DATA Nd03P/0q7bhSVYm4NuATGjczZhP9Ibhgmsu0cnFNmsoF9b0Z3gkd2Wiekr6EZYJTcCiAAer0BjXjzfv1H64/fvgQ74BcINcf5ZtS
# DATA P0MixOtLi4thGTxjWa9uPNp8WN/Bnd9e2vnoQUPLSHlCZ0qfMY7qchJO78BkgmFy4gB5ggmYPkQyXF58lyLIpQQrXO8bm3Ve70GB
# DATA gzmTAerRDOAB5VhjlrXlxNNnZqrVw9g/gYNWCsgI6gbvLrqJazAfQIu0m9xPUtfb68cHXvd07ixO2YXYQ9PGpIa1KcbeXsLo6PZh
# DATA BZrQ1CvpTtHImITgPEGlG9ToExzg83SEGBTRqUAD9PS7bdFCgDPbGw+fJpCcmLUWAD0DFDDp9k8rYW6Zpg5JPfCn38xlZUkX3Czy
# DATA CFhixHAZU1/NdCOxVhHD1rN3Sg4tMmjz5bKpGYRazK4Tu4xWRHt38vM4nYzHHHkI72iz4IwhosW0YoO65Pl5znkZt5+IzqObQ1W9
# DATA xK7l7FyjmqTdbvhB/yCrcM3EQy4ImyFj0aCcm2a/fXnugWRTbqgcGZgfetRGdmZM5NhqFXqDQTcUlIvXMU6U4Q7IVVo6Wrs2XMYB
# DATA RcDykg9CbgHmuCA5MKA3A3JLUHR3EbZ1Ox2cbVFbATGlYGxIuDDur98rZmrFggK7zEMGFQtRa20jRctkj1/m7mYNs0V1gUb5pxue
# DATA y2foM4BllaL5VjjAVVc1c4u5/od4vrQ2NKWll74O/tmb7rTQlb9knMR1LAU6mpRSj+aX1zqnqF2msdewIXuaLtfSULyUPvOSlvas
# DATA BqY2bhq64KU6oBybaNbBnUfOtsuw81UF7hPr9XfrW05Fr0Ybg67C1EVB4ydD0dF2H/hxcnJw0NvvoWMXxPXJGEUI0QKtA4xKWxzg
# DATA jnoJgtp4oegmUJfJ8RhdQeFRSpiFan4exsRuwXQ1wAXKQLksVst4hUtvpoaAvzyyVzbCV84zQ0q5GUp35flKB6aQIl26vmptu+vP
# DATA yqwn3KdLKeJTJZFvR/2epur2VPJhB5hSqhp+qs7+21HNm1r5vxQVfC4Z9yoV8lOclyDg3HpoJjV8JgFflfLd0LtfRuPu6q3TdvSX
# DATA 9jvLhU2eobPuDQ6GIc08h5VmwYXrSCRCAMpdRnI0o54b7psmhJB2fQrJFa9EcY6tYO35dBK+YsV5K2yjN9SaRGWH1ZzqONQ0aRU7
# DATA D1m3Q8yX1erYGntXQjcwIP2aMdLh/Zui1Nys0QaIwMbGDsfjWFxUP8GC2N9t3LP2SROHAIOYW2vrb2+03hYLnMsDyi6mxpMECqiv
# DATA 72y9Z5aAhO04cDnTRHs6TJLO4TA30/nfXp92DgaD+HTPzVwRF/+mE/dQbp+PX/wK83J9CD8tD4aUc5FMCVjLgJnIpXgm5bYQAKB9
# DATA ZRmW7ujKVeFNjCisQVRhnpCfqRprpGVWV+P30F773TRVtQYZ0KZEpJ+Up9EzvaNhAhrEC9QCCSMhKXdoej1cOJjnSNF6cOOHMjGN
# DATA nqYz9fW8yoltzmSB5yrEQ7zC98IL+Hx3cEOFAKS3I5RV2tiYvA5F39NHoWC9xZlcfeTChAPSVn3l/nvxLE2Z6Vh2ieOZ5WDPVKAm
# DATA R7PKV2p69i7p6GSCNARqRzblRdmAUKDuTDsZXbr6V6N7pFWG+ijFLuLiH7dP4biFGZfa0aALuPEjyhKj8yxV5qZqZxU984DWwnQl
# DATA VTTyKUkGStjF4tLZ4DfEnf9ZM2MrxxpklatCrk7IM/fpxZcvfh3RTipbTelg8vFdfYLZawvJqmRsXYYVUwI8hrmxaRz8tthyKj27
# DATA yxWWUHjaZyJoxuZoPVrbfrSys/pO/DKzzImVYJL/9eJ3frbUzzBTKqTT+yWlEIynTOrU41oek+c0Uc8xu2YLeeGiU3U+VG8g24nv
# DATA 9JOdiqg4tXg3e46T/8FIo+M6bE5Pp5PtXxC2DNiJRiAkzsxRFGz1eYq4fAnDTqY26hs1gr+KKGl89CAMGQgijFDD3on2TinGdDTs
# DATA DSaVaFMMAgQSR5uoaFkYdCdwyA6UysoGiE4dlvB8I+qI9ocjyGumFJ2dXvtwMEwmvX1QYU6GtL/sy7TolzLZp9jjWyaEfX41qLEc
# DATA ppq+Ls2LPPIn32aumXA49KaUK7w+had9lcrYZNKyuaukZ4+WUXFNk4IB+Nvvbe/UH7U2V1Z/ABlTpGeTOAhuPt6Js3oazJtqrIFV
# DATA 3Hk27WUw6BABOEb61+9k1YTjPy1jq7FNyYStfOoNKqwupd7jgXMD3pxE6JfzD8klQcFxSirej3uJGIRDG/zHUymlPq1ywAx6z7YR
# DATA f7Fg5ris7BxRSsTDR71na4OSlQCzgi8hr6JXZXoABAZoTfDVxFTOgDYQrD284lwXF7EbDCgavBS1Ox1e78nJSLQKI0HUi8XAO4De
# DATA wqfTwh3PJhkoW8FHibYXMOae20JDwvlDC+G0okUz7wCxw2NRpiiGVZ2eedVahIRIMOqfylgysQRKiCHmvLU37JzauBr4kDpxBuwR
# DATA 3UGnJXEFC/BU2kMEpliIVwlCswyAGDIjpgRUDCgpAwVYEIslhFhEtIU4b9UPu4PDiZS4wZgF/Xb9TfF1/XYS6v1TNEyTiIFlWEN+
# DATA hJOXRn9mYHw2UZlwAFo8I9yGPMjzIVM0wgqAaNoed1uMFoCt4d4yPoIJSkwQCeKfewhIjCcfrKGYbtnFfQ8p7/biLRCwpHkrfntj
# DATA 697a/fv19fg8h4pXni5kNlLw0XxQ3yFvW7xDambIF0tyRJxtD9cNWwZMMxo39oULh8jmqJ/SESQg+BTiBVByU2j/QqqfbVZrlBYb
# DATA iiYrrFNm82pbethNbahEZ0xpD73ZlPBOC9m44ISfCKfD5W8ugix9TLF6RD+nb4uXH0YiOI7mnb01FEr+krVb7sgUBXsp2g9EHuds
# DATA 2ebG9ss2rY8cWVGYwYRakMDR59yNZiaJcXmELa3CPC3etjNuD5KD7rhch82NYgVZ/cZvC8qo9BLBHHsTrZpbjL4Hp5aCfgZVljZI
# DATA 7pURM+N8GgiINHu47yDsp9OWYqY7hiHCQskSEQ7HZ8J4oa+ACwTinWBcPOOSbXWf9FC9cP5tL9kQYWJLX5I4cfEttPcpnvKvkyqX
# DATA 79z9KyJKmLEAhoMODfsmaFNzao7/hwY1ZFuaJEZbsULykm5XMz/ZL19qb0glchILr8n7PwN522rcb4mwTZr2bDNXQcfpMrV1OLht
# DATA HQ7AdPf2xuP1++7h4BtVi1oN+i558CgFECwn07eU9D23xT6VpUbSfbqELsmdR2MsOsOWkAcBHs46Y5r3gSeEHyC1inTMoWnyvebh
# DATA KYUIaLyioPqQhI3rYSxA5+WQtdO9jz8L08OWGVNwe2P1B3WTys3yLI9R9LgxlU8TqYAiF52SVMMQ5jo+VA0WK4Gu75qOCayowj+t
# DATA gyEmC8IEqz3wh+fkmkBHrRZIMa1WLLMejxN05BDrD79XVsaHJwBjuIl3VKYtsJC2hAy032oVjTchP1mrza8UtIsjOm9uogacgYbx
# DATA lzifDUeTBeWyKS03wcLMnXb/aAjIxjUCOUbxUDtNOsgGCJMug07FUJQlEiY+K0NLmpndkHGQmQ+R8rz4Ztr9fnuv28+4j2a27CrA
# DATA GzS9AFSbZtxn9N6MJxiXkhvBwaz8LP6Bp6X+CUJVcTPtnvTYxrrooktuo5tv/RmcxbdOKN8NuZXQ2law1ZArBGhFJ1UQFVXsUFgd
# DATA BzSXZt7At8i8gV/FgPE3nB3+jjPB33HUJTp6uF6iIBNnEoD33ao4+Am/80jzLx7V7Eo86rQg3WwIV7fqXBXwitDFIramLqtYQYdV
# DATA OWzZhZlrLKNEjT+BF/Fnr6PnJoRKT3ppt6ji3N9cf64/15/rz/Xn+nP9uf5cf64/15/rz/Xn+nP9uf5cf64/15/rz/Xn+nP9uf5c
# DATA f64/15/rz/Xn+nP9uf5cf64/15/rz/Xn+uN+/jc5RYr3AKAPAA==
# END_REMNACUST_HELPERS_V1
REMNACUST_INSTALLER_PAYLOAD_V1
if [[ $EUID == 0 ]]; then
    bash "$directory/installer.sh" "$@"
else
    sudo bash "$directory/installer.sh" "$@"
fi
