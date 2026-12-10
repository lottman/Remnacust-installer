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
HELPER_BUNDLE_SHA256='1b5ce0f62a6d8b5287ac8bdcb78de22d2eff24520e571ec118b4a4e02c04eaa6'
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
NODE_SITE_MODE='' NODE_SITE_PORT='' NODE_INBOUND_PORT=''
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
    local choice default_mode=selfsteal default_choice=2
    if [[ -n $STATE && -f $STATE ]]; then
        default_mode=$(python3 -c 'import json,sys;s=json.load(open(sys.argv[1]));print(s.get("nodeSiteMode","selfsteal") if s.get("nodeDomain") else "selfsteal")' "$STATE") || return $?
        [[ $default_mode != standalone ]] || default_choice=1
        [[ -n $NODE_SITE_PORT ]] || NODE_SITE_PORT=$(python3 -c 'import json,sys;print(json.load(open(sys.argv[1])).get("nodeSitePort",443))' "$STATE") || return $?
        [[ -n $NODE_INBOUND_PORT ]] || NODE_INBOUND_PORT=$(python3 -c 'import json,sys;print(json.load(open(sys.argv[1])).get("nodeInboundPort",8443))' "$STATE") || return $?
    fi
    if [[ -z $NODE_SITE_MODE && -t 0 && ( $ACTION == install-node || $ACTION == migrate-remnawave-node ) ]] && ! $YES; then
        printf '\n  Сайт ноды\n  1  Публичный HTTPS-сайт (все интерфейсы)\n  2  Selfsteal через Xray (локальный HTTPS 127.0.0.1:9443)\n'
        choice=$(ask 'Режим сайта' "$default_choice") || return $?
        case "$choice" in 1) NODE_SITE_MODE=standalone;; 2) NODE_SITE_MODE=selfsteal;; *) die 'Выберите 1 или 2';; esac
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
    if [[ $https_port != 0 || ( -n $NODE_SITE_MODE && ( -f /etc/ufw/applications.d/remnacust-node-site || -f /etc/remnacust-node-firewall/state.json ) ) ]]; then
        python3 -I "$HELPER_ROOT/node_firewall.py" site --https-port "$https_port" || return $?
    fi
    command -v nft >/dev/null || package_step 'Сетевая защита ноды' install --no-install-recommends nftables || return $?
    python3 -I "$HELPER_ROOT/node_firewall.py" apply --panel "$PANEL_IP" --https-port "$https_port" --owner-root "$ROOT" "${control_options[@]}" || return $?
    info "Ping разрешён с $PANEL_IP. Ограничений по портам в этом правиле нет."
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
            completion_row 'Публичный HTTPS-сайт:' "https://$node_domain:$site_port/"
            completion_row 'Вход Xray в панели:' "TCP $inbound_port — задайте этот порт в профиле"
            completion_row 'REALITY target:' "127.0.0.1:$site_port · xver: 0"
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
# DATA H4sIAAAAAAAC/+y9a3MjyXUgqs/1K2oohQHMgGgAxINgixpz2OwZWmyyTbJnNObQ3EJVgSw1gIJRANlUmxG2tXvvjfDG9S/Y+4j7
# DATA B2Svda31WtJf6P5He175qiqQ7JE1jl2rbQ0BVFbmyZMnzztPHuzv7h2e7H3v9/mvCf96nQ79hX/u31az3Wr31G/ye6/f7XzPb37v
# DATA O/i3zBbBHIb83r/Pf58fvvJ3nj/fOz7yP9873DveOfBfvvrsYH/XP2DK8L6M51mSTv2Nuj/w/ySYLoP5rd9utruet5vObufJ5dXC
# DATA r+7W6Df/OJ5Mg5vgOvZ/eLVYzLKtJ08uk8XVctgI08mTuXr6I2/vOp7fptPYTzJ/Fs8nyWIRR/4i9UPo1A+mkR8l2WKeDJeL2Ie2
# DATA w2CRTPBhEmdeOvIXV/DiOAnjaRb7URouJ/F0UfehuR9eBdPLZHrpJwvsfZou/GA8Tm/iqOF5vvx7OY+DyXAce97pVewTGkajeJ76
# DATA n8fTeB6M/ZfLIXTvH8gQ0FHgj+ZxXCcIx/FooYcfpXMvS0eLm2AeE+jp4iqe+6+TaZT5AOtNOn+d1f1sFofJKAkBmFs/irPkcspT
# DATA hk6W89gL0xQwAfMEbN8A0mCOMQw2mSynyeLWT6b8QwAjQqfTeIH9+lk8B/T4avwGT0hAyxA2f5JmC78EwNk8CBcID0Po41MFlwdw
# DATA LYLX0PwmuPVv0+WcZh+lE4Q4u1I9EbJjgow6afj+Z7cA9XQxD7JF3cMXy1HK4yXTRTyNGA+XQFsBfI/z43mF8QCHSBVImYTiACaT
# DATA Xs6Dyfo6dDRBwBGnSAJAdEECrbA7s0yIF+wkWWT+EnCYAeK+uooB8zEuVPAae8VXNOLq+AhfncdAKHMkMBhKgKwjmXmzOUwNMHD0
# DATA wKTtxTewLq6CBc7cu8L9gxi1MG7tBt4EBfj8quBnfskkCT1M/GSEXQI9ZVe1uh4C5hDGyTW+vJyH2GUERDUH4pr6l/GCdg696N3A
# DATA gsBX61VsY626Hh5eB0T6AFvI0GEnU6DTG4/glAWCjYBw6u5eT9Mb3W+UYp8Z9gz4xTV5Fl/HY9wXGb+CQ9xHUzDKIg4XTEHEnDKP
# DATA N9MNkO0iBpbkV1s1P8hg0Re0l5mFpVNnOgxltV2DmcByewgh8RzFEG6ukvDKvwQkZgT+OL4EcIiVZcQwhZfVraXzoM8ntCGjZHTr
# DATA jAdT3YG9DBsnQgY7hOmNAIGAxgjIbRohuSG9Eq1WNGUkjBYvmcDEr2NkghmQVIQbC9ov4vk0YAaqtwqOKmtRx1WG77eeooebBGhz
# DATA BrwxwpGAnwJEEyD76yAZB8Auad8w94islUm9ZBqm81kK7As3wItgems3KNAq/u8qDuaw+WEbAFq8GDpYzoNL+Dpk1MzjbDle4MQt
# DATA zgidfwGsHCZUz3FEs7cB8gjX02WRWZ0XkLsFJN36I5gVrxPOcZguFw0tDlbIAZZViOPXtCS8lgkMKDimyYzjBQFOuOYOghC2RYab
# DATA Atsoto2kCcP6OCGAbBwHGUuuzLO35iK1ump8gMzSnMYRPrBeLHOIeAiR2RKoGTFJaIrNtGwwmBoyQw6eAKalFCzPPrLcv1gmgGd6
# DATA xkuHZINsOie2ABIk3CRSzMRiRyMXEIXf+XI6FdzOFWY82hb8CjAJ7hxgOcU2QLJAybIMS5aexXWrw7p4gTQDHPF6JUjz3F1dNntx
# DATA TQUJDLx3H/C4y6d+Oo5g6iKiQZ+ANUFZAO3vX0+kLBo5u+Jdws1BMAWZI1MArnQyw3Z+lkxgqeb+ZRqMM8IIUEWSwUwBMngbGIaB
# DATA hFQljWiZg4Lp5QGrV/L9Ksg8JljcwMjmV78ozFLtHXiNRsRVXILwR1FltDkhb2BCYYKSAF7KWPQDb0wWxMaQCyFzhR4s/qp2H2M9
# DATA ZE1qlKLuh53uHb848XcOn/m7R4fP9k/3jw5PPK/Z8J8Bp51yx9Bs7dTi8mss7GmJ1ew21Pwe3IDYm9aR14AdZyDu4wDg12JnfZyA
# DATA +B8HNyLegtmM9mdOhfSUCom7FBY7iycJomMZ4saaBNlrAT0GxZZYuw05MmM9InFx2oKC74jXgJijpyD3/b0AhpImrP5GEWxpWu3M
# DATA XwORtwat1uSFOFsj1K/hqoEKAGJojVjsECVRlMAOX8L8UUlI55fBNPlZoBB+mvprLBChC4aMkaSMgdEcBB2qa1EwI1Uev8xAdqiF
# DATA wHc8lHfA0LMr4hHEgFh0KAFvRHNdsAsYZwkizBz5wtSL34BWTO8xA7HkEAEHqJAdGwjg1gZfE5g8kG3jBBk8voLA86e1YcDCaY0G
# DATA tluRBrAWghSfQwv8ZU0QEScCLoi2qR5RFtrqnPr2RJGRx4JgYLKz4BKEcxHHEREIKVxsdoCIYrEgwsmzMXeTLscRK62o9UTA5sMF
# DATA kCxAobSXBL6OE6UtwMKMcCVINxFSQyqH/YktzPrAJqj78ZswhkWO38ThciE2HO5qDxkaaFBIPqI+sfgFlfs6YKUY1+ulzBOJAFSS
# DATA 8RLYouYUnsMpqjTZ1Mhgm22ArqwkvFZ9RNQw72f9EAUn6g6guoDBQ1o5LRXaVdfAUlBWZmA3jMeyDoCh6zhP6Lg/cacj7cysCRBH
# DATA iKc4uHTsIdljr8pwSOdalWezAJWvWOwqMu+UMRmQ6gh9ztPl5RXwf41REcm83iADfDDdptkoFonNSqwY0gw/4IUlmR7lOubu6YdR
# DATA ADIccD0bB7fAKnZmOKl5gst0QFryYQpmJ7AMpT7EbxZIHDRfshpk4QIeb4r8hPANHU2SKXwDErtOSDp7ozhYaPMJVXs9MuzuwBrb
# DATA kNqUxtcqvreABWLBLjgKFqJe0LRBvs7RML0luaM4jl8VYhW6sCchLyRi74mKEykLTLHVjFgk45T6oH4NO1aChCG9AkMJ5VACopaX
# DATA xVeOEMO290do91nrAHI0I6sggGEz4pk0SVTZApIusM4zYsZGvgQe7NZlnc1qxjgsDJqTzFyop0kcLzIeP5zD0zkrOK2Gf8Jq3C5o
# DATA QiLN1yzNbo2Nb4cNscBHuxo4GzyeOLydnBi8He1NStsgWaAYOhr+NCaujd2bXTVNp+uilqlOA4vZniwCZFiRv6/QZV62UMj7kJlw
# DATA Qs/AJkzCJBh7meohQiWCtbIAt2R6CTIO1WdpkPnDNIJ9lBbtFj1QprR0xgFiH7d7uEQFTky2CSJhDNb3Ekwl1FljMQAzst1gX5D1
# DATA E0xSaGdZYDhp4qfCVlQXan1ObjNc34NkOA+Qka2xNBRObJQG2ZtaZIgs9bQspVZIQqD0peNYKL4a1BB18nakUDCFRQF+IGsD3C18
# DATA HVwyY38R/BRQsAtMKp1q1x7rkcKLjAoAA1Bzz2pOe3tYY+UdqHzKehWzU2UGaIDF3waILIyLWx7IDPRpFmGBXyQbWi4GDjQI3Vbk
# DATA UFYQIsqAIPlhTB7EA1DzjreWg2JNiAa3WgqDvgG4hFBhY2BT1MyA4QAyQ/WSV30N5n88RsY+jYB5ZLTGjBpQRUHKKRwo61CMNVwB
# DATA buxVEySD2xpKYZ4gM2yXKsAmy+qsieDwyTieMx2yfQd6qnERcjvYQ2bL8l4DBrAw72GfuLmFPndTYA3ZLGVPCDMYh5Ekbo9EUoKi
# DATA 8djLG5fTOFZOR1LdFzFiGDbreCykM2IozUyJOdcILDJrrcHIoZXabh2eKJM7YRM45GxBnhLyjaZjaJaiTac1BcezsQC1LGYyVztO
# DATA dVvJvPxmJZTyRMbrs+V8hj0v0pQVbnmANq1x46AzVHnkFOUq14mlZAJWgSIQmWxyuyDjnvTMy+6mZGhhVs+RPN8EuCnqftk6elrg
# DATA W+qDNsr8UTImPSpLQ5TjEW9WWU1+KO5OQTv7F+P81mKvdQTCS9DGYYbbaTBhv4g3TqavkWcvhxo1ShfQuv9KL744PeqeEqJD9Nkv
# DATA kgnqHlGwCJSXRAxTMmGZFEZgoYKltLiJ4ykj2bNhsDz2gN3MQS9vjzKsEo07FKTVfOVJnWceel3nsdoEfrBcpACwTI8tr+LIznAe
# DATA D3cfJO42zXM87cTMgomeVbvhfxZkwJFeauMDjcUdsP7Yq+tfUqwgKlGXiBjVY6WyoR8BZUzB4/tS+UIRzRSSgBlcp2yeKM2N6WmB
# DATA 5OdZfghsPokXyq+ixo/foH2ToJYagKaADgzyRy+n42SSYB+un1jxlKJ1JyYomCegq/N6KP8X2kTGViSzVL6T/9QCh2Qfe3qlJ/Zl
# DATA TcnPSAIFBR18yBbJAmwC1rxN5/n5gZiepjdgAl+y83vuyZqgnzdIOBCgHcW4L66DMUvlzKB0eOtaf7C8X4NJiSox2jZ1Qoto/Wy8
# DATA OkBlJoYAJiyGX1iR1nar7TACcTdGjSiQlVChO4LwBv1MEiZCPwKQDIVxFDSioOcGFx9NpiksS5FgmPtiiPIquBY/5YSNNVd3Beth
# DATA vMxgGcZsVwBcxMeVP5SiL8jpgB8mY+a32M74P5EZi2PIolMVpkEP4C3hwlP0n+UNBtyO2qQj1wpyq3nCOpnIBcawJ+YfMSy9bkQZ
# DATA JG2ultop7gCZWzRPpupPlhkKOVwZGxOwIWiBhvFVMB7VZXfTT+xrSNBNy95ABKVO25jmRlMHRFwlQ3JhANppwyhDnr1gHDrzqEc9
# DATA jTgyEwfKycQfnZBPntfrKpmx4IE3Gxj7VlgTlwb0zuQeJvNwOUG9HzV6J7yNFIIauvg8Y4dCibnAvNFb6fsnpCCKk9SNYj9FTwuJ
# DATA kFbTQ8KiqAIgHANvWTC/BfA2GshBMBKG77/ioBEb38e8VZ8janZAPq3vEsDXqD5Cnwe0EQ9TZ9lQdAJxDFEug2YbaTGPGtJoFLMH
# DATA AIa7mqbj9BLFB1iQAYUYDH4stw9sd3+0HIP0HhPFwGQvZV9IezR8QOlqtZTQ+Wr/5ZHFMBZzsPuhzwiMVw73tJv+M0DBZAivtwaD
# DATA Hu4mT/m/ycWqiEMRaYzuIEZR6CABhkQpruagg8O8sYgbuByyzlHWANGAU5VoICwXWQ9A9MMEJEd+EAdjvhrNd90iHJqxX0Vrj9HO
# DATA bBSU1HmYEKkIIy4RikS8KJtRbQU9NL81WQCyUy8Lx0EyoZlQgH4hgorEl2/SFADBjrPdNqnIBmQNHH6Op8hVyWAEVo6qtq3Qki5S
# DATA 521O3DSZM43Bbq0IMmVmGpuFJfPKsQlr12n4Zr9+qZJJdtlhZqSOrGwu20RNSiRyJXMUGBYoOn6acDQNEQfbJFlOylnzNJuBWZ8u
# DATA szHluniWmwp+kRgP0nSMXnhJibnXmfXUex3HM1wt9F7jZuXfmbFopc9Vk1Dhmd566CVRCsm1jrhEYqdjMGmulG5hPH0TqGAyiu4B
# DATA QPAXDMFCDTn6BuhRPrWnBMYlbRww1Ez8YIWPC1qlylPt+rn1MnIKBA5CCRlIUdNUPqP4MUi1lwRVB09tAeyHAv+w+2azFJnd3LgB
# DATA JcmAw0uo2o5i1H+7Npm9UJqc6MCSR1VCb7b3vqCUim6Rd3tpqzoRrdB5SbwryuVl06tiDLGnFQK1qJ0yWpWgVSyBl5HkZxjBteV5
# DATA QY2UVPbnoVgPAVG3luuwlBQJzYIkLxGPDdABu38wtHiNuScRZhR43vBbjUEZYCZMWWYq8B6wJTFTPrcV3Hh9pQKLlUeeIIE+k2wF
# DATA 8wCNHIVUXKy1FVtjDSYW1ljPxDkprZSYP7C1ubZoLX9aMVonMT70BUIbn2P0MBrQfJplcaaCsoGJalkv34AMZm83Bsp5Y9ftXZYT
# DATA 3ZoHeIAoQhkwWyKmuuIHBKktDMS4knwrsiXrsCyXwTwaYwQdtWX0bl/hdkCHOTkC4yhveHAEfprm7Ccbb8rKNArZTXDL3kPLqwJq
# DATA PpgkCRIXy1erQ0mZoiysLAZgmSsLi4/YKRXV/H1L2F0F2T3BEMAM8RzWeTk84a0MizxFXIgfyBE9+VFszzGRO9tBagR/5QgsaTna
# DATA oL0EZKKQ1kxaOXnI2ZmnZbur8zB1MI4VniQqFsUzzOqbLlTg2nUScYIPaNdTDt2QouMkKDmKCXFltwcAbEj+dhWxVE4XVg8mGO1A
# DATA KaD95nU07NAkxTDxdTpeTiQPJFukmHWEz5zwoBLfVrh36q0Fl5dIthhHTRSkBkU0+UXmZC4pMS2Qe8q9yaoUCUbOIgEAHEUnLfRf
# DATA kVRFbxjDZkeUiG/KRNjFOGWTA8NBUzKtypaPIubw/2pGxuMYBktOwTMbDzmMLfFNNNLId9URUE7PloSHoF6IEHwOS1MqAV1XRokr
# DATA V8stZjWekVsZ8FhEfHel+LICbBPYhkA365jhRtys1F+VGyyvgjAtTWMjDoHFiCDc1WPlHNwkysE4AZlBehUF165uM9JVWZovvKrx
# DATA GFtPS+iyVpckn2Ca6Iw5r9z5lrxhvSLwo+WcvVqqZ+7MC4EvpROO3BN9krdUpdMRl+GMTxbE/2ZzDLybOVrSU9bN6j7xcNbBQHqC
# DATA kMf9gImGt3EwZ8ep1STzLB+QUu9mLG+IkMF4J0xYah87d9ixQOCD0MeQCkYOxNhTcleErUp7szAjsUPKO/WMUnuft5Rlsr0InHzA
# DATA UIh2s9LlVy9fb48R6z96vesqDkm6M8jdScqRdvHSwDbK0qkkcnBwWY2FdowdOUgyz3iatFJKFINZtiaVThTzVdSMym4hjTBA/U8U
# DATA f9aphEYtzuhac/bySH6EtTAunSFUdpZiGWBKq1I5t2QMZsplwy7YNAyDjPQlNvswPI0xATTe8TfSkjzlrbXStKNykFnm6c2gbTVP
# DATA ng6VqtYbssayYuMOxdahLcnrIGjm+AZ5vUGjAPRXL9Hyp63ClME4r7GCx9gy/l43QbJ8QcVWYd9/cKsSVMyPPDCtsDdaztnHxivN
# DATA LlqtwYgK7ls25IP0lLMmLbRQMgUHawkCCt3NStheVqDH+koy8SQnjrenzsAUMq6yZ4X3M/EoRLHxhtzWPM5vZeaU2aiWJCfLW2zJ
# DATA QzZp0QBJpl4IjNLypoLMB/1LC3ZrZllAPd6oRNtRwoE1b8UGOHYU+huTiQsKbUapIuWv1oXWEULlCrRPxti2nJuJDqxcsXQT0c2Q
# DATA QjkOmzl2GWoe8cpdsCT/2SyO5+uLdB3/ciKUTn1T2KSzAMmUrWsOjsWUYsF4KokNl8XLXF/ZHJOrmTOOiKHLckjsVicc0y4QB4dY
# DATA qNY2j+QUAerixPeBSCy3nAUWauTotrddA4nEJHCK2qdQvmmQ5J0gNPAuvQ2HOqAbufGFAhPTiTjooEYrB2XbGgFiSUzKmsuWE1bm
# DATA qYkyKHSmj7fAM180Z1gKMknR9olhz9hJI5htYss81RjkXDABaVj3UiRWeA4WbKSCOZmRUiqCqgO/JDjH3Js5A0E+WjTAYZNj9h8m
# DATA zKEyDu+hRplMZV9xsqCaFrOS/GTrXpQuh4vRcsz5+cYXDwuTjq8Zy6PgmlPsSSMIiDk+z+UQae1BixXKVrKSjNC8qPtrDqKcTGJv
# DATA cTsjfS3lDDIgLp1KA8QZjgPe/Ap23zXyVRR1KWf44vzgPk+CNkZAZ95M0kmuqQdG8FJByUsUv0HnNkknIuYZe8gBcDrMIidfEDDM
# DATA stEqXSnac5CrxbL6IHMct98ioMwbz8hyFMbREjVaRhV6WPUADO5ySl2TDMdfYDxJ1SPPPGkBSGPk9mNnUyzJe9YpHpqL563tc+4K
# DATA m6H7xJvos0qRsTeYlR83gUmlUVZHygjjCN3ldcwBuErnkqHtv45vGbnM6hLTt2KthGBJniFTnXNmiqcfshIfgspHcwBE7uOVHK2h
# DATA Q2XZav0rdsBDb4uXLTFVL84LEwm+gY2+RFawnBIHFdXUObnBDMtTHBJPtKWcugfLhcEHZgLsiuF5cXoKhfqGMRnTbpQE6WaIqR54
# DATA UAtWb3/kBJamBSZpOy4VsxdrCwfjQJedlzKSw3hsgtm4NdkxljYehku0ljJPh/VY9AVqKGsXSu7EyPYtYpeGLj1nLTG5Q/KJLbmm
# DATA VTTJMJrFiyUeclV6pcdWKyVtVEsdhS6EGamE8A202J9Jou0KjY/n7XqDFVLJQTeMbbvTk9Noq3YYHnhdLtTRMuMD1t4U8pt4CZ7Y
# DATA ZaGGaz1NOSRq6Xbw9oIOqnKwBJW4W3tn5ShSDkmx9uxgnFLXdMKV7aL0iOqkQ5Ybx0cvapK6Y0NvWTyrJl7MUAu8XBdqh9ndKcMa
# DATA NUNKwlZRFSLn5QxdspwlIHER2q9my2gszK2J6BODQlV1ISSvgBxNy8lDnaKI0OZL4CkNXxT4KCanxM1VPC0EaJBJxeORTilQQb4I
# DATA +VjMSUEkp8zxOEtLUwMBLNdJOkZ08OSWY05ZQ2a9SEPM7huJGDZZZUE4T7PM7oiSFe7ZB8wRVq6y0nrJ6WXHAks3Dp/CoZe1j0Id
# DATA qfPUMX3AG51VluiCn8uXXZ0s6+VTx8TupNGV9QfsmXghqoCgjdwgwIAmkGNEEcspBhcoEI1OQEkFEOsJcNVv+DsmrnEas8NyzfrN
# DATA hArw0NM8ttNPkLolT7jgPtQRl+GtyknhEwR8pI1y7aYxH3CZx0rYmcBUwysHQk6OSexGojQqhYCjSCqAQKojcAHOnuCjXJgrxfY2
# DATA qMp8dMRO0radSk5egqcEKYds2M9WON+DeV1kSAelsHvsVVbZ2Xb2qI5msvsNn8jeI/XdRGY8xchTdT6X++agTwkWVEWAS1REOGnf
# DATA K6RKYAIZCx417fIZrEgNYVdSWZIITiKQA+p88ALY5iSVxJHyQVSMN1jIcRxkb+SiwSA3I80jh391BY0I6pRfy+SrSiQmvREw4D00
# DATA 2sByQmucLY4bNcFchnOjZpLkyEnirQAfOYQww7rEV8XDQTaSG+1xM88oDKdKE5DHtTQLwoxG2UsLXEI6e6FSv1TJixTPDSluaxM3
# DATA HzKRJDDM6QA4S8DTa0iZ8aIqGxFkILqiY76UbEYLp/qu3csk3HQdesSBhWeSlEOWo0pEwJgRxpHoUEiilAbtV1IpvGXh/sxvdYl5
# DATA tnr5sZ+iPomO/mN9jJJMk/m1FlTmoIrlAubwlU77AAuN0APUrl37mVb4Tb7dXPkAC/FKT+KVKqLJaOYQF+oWARvSyYIhDmu4xXWG
# DATA F9CDtqkcCQsrdplMtdFqKBM6MSdH+VmZCUM2m4Z/iOdH56+JX3oWNm7oCFpmefm0U4UBCHQJEwY/qsECyGLKWTR2UpD4w4VV/giq
# DATA /xJM+AMHv9O5hXFtaysgeYC4hglyY0YaBjCQiHIZY3MwSXA6nKEnZgS56ydAQ/iUR66bpmweij5HuMh4vJFNQRgUnkydVDEDOWUH
# DATA 2KAHC88g+NbNbkAemznT86vqVGhuqYAn1ngncUUa8hjgUYLlRMQugWFp2zk1EjUGyuczbUTqcRJMaZ/6UCwoNinlX3ssnEonLFnt
# DATA zJ9yqVj5DAuStOhIAI0MOdKaOMQ9ncpISgnOWPYU2voq4qKzRo1rW4lEN40tojw2MVGUTE44RZxtlEC2eVm6jSVWV2ZuBWzaKRUR
# DATA dMbiRAyrFfnIqI/pjBRqFIX6Txo+T3foWx2SPlBWhICPYjj5vLbCZsntMpFgyNCduRWqtk99WtWq3Hg1pWyVQI12FmVfZ0vYYteS
# DATA sLIKfuNPIGBZNU1L3C6rdHmarUcqNcl0nU6mU7Lsozd1SqEABBD+xQFQIFu3tgFvBnmdDD0hJozWhURPXiHo4Ci3opXvFBKQrL2T
# DATA 5ndTXSlBkmotIVVzMNRK9lF6ki6NgRxuoVRmo7Y/9dhaR/K0Iw0yWbH4QRQAtJsNMieSKfsNTBYEnZvSZxxMfaDcmslxYxofxVoG
# DATA qq+moGJqG9qvqFDCPIAxWScd2BjXo3kyGldLu04TsQgpL8w9D7QQ8GO7vJJdwkPtdDvGTyxkYdUZKR7didkPgu6nAJ7Nrhx21UIH
# DATA xRdWShSp2pjRx2XAyEguVekWorfOPV2qjeOalis5r7D55MchLwAbqjVPK40cpBXPLTm9wLAYl+p9zhkgsNlHydRFoXsQxZxXRXoN
# DATA +Ih73eQYSeeedI6Fi2hb48YZSayQ2xp0ABOi4gSWTkKeXyxTxodae00/Ii1ltJB1oBMEQp4vwApNCefOkZlHodCzUGjNqDAh9QbN
# DATA I4kzaybewzORik4JawOjZI75H8kk1oaDEWjCYaDrlfSiznyyhlkzNpeXB9ekyodLCfmZXjV2N2zsepIvAeDMtInLQKH7zfAFfFbY
# DATA Xa6zRTvezH5EfOnthc5ZqROBGhNZUBoRKg1CD0DTxLkU9zHLWRsa6ot8ZnrsSFIZFvZCW+tft45o+X8BuhJZkKmuW4GVg5xyhSry
# DATA bzRAJxcX9RfPGzTIOzejYzaY1yiqpgT2vuCzV06Kv8odtMMWQcglHHJnokAwctqHAhItAzyNZieJWGf0dqYhcMuAE5J1/Y5iyh15
# DATA 2kkdlvhAoEJPAJPKjn8gEO1ZYAk8WESIWLumDGXcBxpH1vFiVCYoiumUwbHTbJE/8150E23L5AZnT+cOC8ZyTpgtPi4AY+16YeJy
# DATA qqxkEdzaXegw0zVf+IgcI7lwDJKJTfQIEVMGB4Udz+VvKNkVteIdJe2kgSjOz9IboGUsGApEplJL4BUqkaT5zYpzQW60w5Gnijtl
# DATA lipbtBG10VCXo6J1rR+wL1hWhAuP0JjZkkMEpGs5SHX3AbqEpYgKhgzUER0+O5gQxoa37mkcS180Va52pv4a+tjQPDJRmTXW7O04
# DATA jY4E8Sh8mJDLLtlloVjdMpFV3ChjsrFizjcFY1C1ofwuVjSKfUzi+SXTjF1zirjaqo3KWdGcwavyoKZ+cXaS0s2hG0I0CAp7rsh6
# DATA rQW2GQfnfGBqqm6A2TK4OQ0XV7n0HAPh8PdtBQ+xxRGd9GPHCQUewVoA1hyxIbAcRx55yox6haHKJF1S6j1rWKAqj5cIl5ymy58V
# DATA WBk+s6egiXUFTKjAePnnlMS+yFUblcNpWrzHoxEmOOWUZLGnkeOUGEqZiobJcTgdj8wdGEchT6eyV6nNTsECMf08e3yzW7Ee8Dy9
# DATA DcYSv0qt9DQ+a2Rg8R48uG70Cj1jrIGAuxtTupha3QRaCves83E9Xn3K3qTvFIzBg49LdINgUOtSmeqepZZLY8OoIxOhqLM0ApbC
# DATA WSx1kylIVY+DMW9ExMxce67s0mQ4jklDorMTrVbDf0ljZ6ro2ZQ9hOl8TSXB5BRE3E3a20p58GUHYVzBbJVGc6qXqMcwEh26YmHj
# DATA yU5bZqYynkn+VwkDAibsQxtqXf5NTk047UxpFhvhEjtCvub87IGwiSOrOsTYdi7rjusmfWiMcSwsWClqDawLik5W6tWvdSUfsHwb
# DATA BeqstSblGlS3Kaq2+riyV0wqHuXJghx/fIZXglV5lNQ99LqI+qcixTzVlSBROIjKUOVUI7Xryw6dlozNe9mz3aY0IVNcpC7LmI7X
# DATA TNkxk+agnKSeLFGmTmXTASsqvoNIY5dcRk10KqnjDqAggCMz9/gQooHZUroC8lzoY/FYdW8+jrC+k+Y261zBxTGsLYbvkuAKCkSF
# DATA wuNSC5QfhSspG5wzwml389Y2RUi4WsI9agiPLtNeRRboplKnFDFHmlkH1YlWIop8S2vuFJk9TG+VC8SDprH4njgUnizYtyZnqDBQ
# DATA n4qhwgVOKROISjyQFUuhzKoufDZVPRc0X6qVbt7h8a7jacCHD6lM+VI89tzCrnxYQyaT+mu0ymuSup1zjHCiAWsUujyj1AfnTO8V
# DATA sy3MSxGGfdSa+i1mG+XUVSzsATDTebcx69vTAqB8ImtleqitIqjSBW7aLrnzPV0hm2pDY+6iOrkbPXgER+eJB54p2asHyR0P0IKZ
# DATA Iv5ucV92JHgLHeJEx6eVfqoOQ62YK8wBPYqpSUw2yaIYpLtkIyPGOpVsj1BqiKDIKvNNpztccmBjOMlsX4uuoFXd0CPUbV7kPYIX
# DATA FcP6FNKPhE5oS4xtE0nbPya1Hqvu/ThPLKp8nva/SHREl4uRyqIoEpSpnyMtXypzWEnDXsF1LQU3WedSnhUGjA/JlZ0j9Nw3We5o
# DATA 49ROvUjw6CIIGE6iZk1FBS496cCcMRP/CuquTA7jJL6OTVIE7TksQD3PlgEnRrGaDJOcxk6JThSqYze1DQNQvMzM16zT6rYpTJYa
# DATA ZnEulW0FLcTmrReMZDpqTdG/Mh5E6oCdnxtnYqqWlXTRapkudqPybTVsSlR4OlCBc1U152zLqGA7T0tohBLwGXyUBo6LmglZnDtY
# DATA LMqcBXGHYHWPHN0UT9bH70lF3cmjBQZaw7oY84SESTq/pROgZYXaOPrGJedgblYmD2dm13UdkixvrrAunZkSU6YiAGsExrDJpQpp
# DATA ncWkA7kpoautDqvSkSnxmjeIxWNDKqsxelEkGeLUoT0rqVEifJ7EkIaoN0oipznyR/4wde8CA2gSQEgAzoLbCeUcpSZcICM4dROk
# DATA ZIryoUqpultOjBeWkqsUZ4+X75t1sroqoq3ZtHGuMhdR/rjC3lDO1Tod97HJJ8/sqUJmkSe4p9YcdqYTWSWVpsp5bEksN0CIdZ5m
# DATA qjZwjQUHBhkADjr+x4mW06hsaL1BJc88E6VDHUfOFD+kmGvJ9pVACcIWk0cg4qoEQqCGqXn6kKWLE6xrL3RbN3719qb/IpjDarWb
# DATA zT5n+1zp0qaWc0+fk6DCZvOljt2J8Wwlz5A5jGmICdUHFGPS3HQx0i4Zp5q1pI8AX9OK8TB28xe1Y92OX6ppUqmlVrvhH6b+yRK0
# DATA C2oIa31ElcUq/nO+5oO1tlzdOXZGRFIxy68qe5DKqi2pYgmHKiyd0QBaU9lkmMIQJaFOiVdDlAXTblWlNUAiClkcV/uAVr+rwwjo
# DATA 8bFZjCvYs1QO8KsDXFkyWY4XwTTmQjmcMVeoFOU4AFQ5D3UuC30SNHXzmoiVgufddvQIgMDdAyrYkXcKKW6IqCVHnYlyq/NrFEUn
# DATA DRcseCz7oSw3Unz0QUat51i7Fd4C1jKxRL2XS4iU8yFyNRP7/DTahilpfalzeYKDJW1yUyhhNMftyzmSKmPMPbRlauy0Nhp4x1cK
# DATA 8zsUHXvfVBp/irnWRutcfY3Kt83RE7ybNERPI4Woo3BihNMYrKrhbN3qm3Q8XU7Dqn4/pwmOzVnUYrF0yv6jIWUkT5/JJFvNKr9e
# DATA oxMd9JAv8rLiN6uKaWoBpubByp3ydDvXjpQeM334mLSxoEjd04Ws9SH4AGSULt8lp0oDXdRCn+KW64ukUEspMMyI7Tq2q8+9S/TV
# DATA PtiuL97wrIs3VlyRohKKrOuIIkfz5owP5XHQvoZvS5Da0MkXpJm+FmmJZUoKMTKlKTn3cEgec+k9I6tu+OEzhmw2eKYoiimDa1e/
# DATA yN1kIUemynPUKfvDPr/hlP+gnDB9rrJYsEUlXpu56kMXVLRAF28hDZ3O/dq5U2pPPQIFyJM6yJNgheDlL52LrhyHG84V5SmQmxQ6
# DATA eA6WXCRnxQJTdm0ufcllXdbNNuLHe8zdS8zOMTaIKIO/VNMRUGB35xEC0H8gVQqxcNQsmSf6OLakr5pLihCzCCxnleILER4bwmus
# DATA PLmhhYYAmgVNYyI6G8i3+VSHLBWFAXq4DCzppkgXS5g/kodqMV1iNUWdLujpcwSS/quMDZ0vzi+4R/bKEeblELYmux8PvBh/OmtN
# DATA onotzH4jaDh7ntiT5UNccWWQuHRUMp4C1NOAzlVlOgcC37lwaZGnIc/QUDGpUluGjK5b624lHl4ZFA+Sk8lADK9SFQJTfZGbU4Pp
# DATA lYFpkTrrkjaYhcUE2nlzy/fxwZNI3XU3WmKxJi9/l9zDewF7kmMbdV1M5c1tJRPXnZtA6IbrDcrsNCIrEqTULMYL9a7eUB4mo74c
# DATA 0NIqBV/PBBF7Kf45O+eWakJJ9rZnn/mwSrWDQLXfsNTTnJKOp9QlIT4tyZkifVTuplPSnyalLpokEged2SFPZH/dhj4cwCT1lRwP
# DATA QKb3xd7xnr9/4h8e+V/tHB/vHJ5+7T8/Ovbhgf/y+Ojz450Xdf/0iL7v/eR07/DUf7l3/GL/9HTvmf/Z197Oy5cH+7s7nx3s+Qc7
# DATA X+G9UD/Z3Xt56n/1xd6hf4Tdf7V/suefnO7gC/uH/lfH+6f7h59Th7tHL78+3v/8i1Pvi6ODZ3vHdP3WExidXvRf7hyf7u+dIBxf
# DATA 7j/bs2Hy13ZOAOw1/6v90y+OXp1q4L2j59DJ1/6P9w+f1f29fepo7ycvj/dOTgAA6Hv/BUC8Bw/3D3cPXj0DWOr+Z9DD4dGpf7AP
# DATA M4Nmp0d1RI1qq3pHYKD/F3vHu1/A153P9g/2AV94Z9jz/dNDGIJwt8OQ77462Dn2Xr46fnl0sofCFFEInQDCj/dPfuzDDASxf/pq
# DATA R3cE2IU+Xuwc7u7hWNacPVgmnK7/9dErlBYw74NnDlIQUXv+s73ne7un+1/u1bElDHPy6sWe4PvkFDr1dg4O/MO9XYB35/hr/2Tv
# DATA +Mv9XcLD8d7Lnf1jxNLu0fEx9nJ0iCTUa/DRAx1QO1D57sguDpF69r5E2nh1eIBYON7701cwT6QQ36UQ7Hvn8+M9QrJFD95X+wAU
# DATA rpwmCp+Jok6vwANDFF8DeR35L46e7T/HJRGi2T06/HLv6xPPxgjg2JDrzmdHiJTPAJB9ggcgQAzhmj3bebHz+d6JRRU4pieXHtf9
# DATA k5d7u/v4AZ4DLcLiHzCaDk9grris8IN04u/A+mIPSJi8ht4r2ARIfIeKaGBs/M0GtmrGLhKkf3B0gtTnPds53fEJYvj72R62Pt47
# DATA BETR/trZ3X11DHsNW+AbAM3JK9h9+4e8Gjhf2t77x888tcGIZp/v7B+8Os4THY58BCjELon4rJXgFie1uoeL7+8/h6F2v5Bl851t
# DATA /LX/BSzFZ3vQbOfZl/u0FWUcAHJfcAKzox4Ej0h5/QYbkHj5h6a+k8IRJSO1IofV6ZNQ2GzskLA5sqELt3CetjghhrFoP+MUC1rw
# DATA 4SWuqiy58cJ5+YAcJ5h7qBzGN2wFLcncI+OGtWPpKbhRh4ewTuk45TO/eLjpDd0GkXnoNx1m6RirJFDRaFY+UOVOrpOxBXuJX84x
# DATA e1UysnMmzBxGcRFhjrVnuUJkOiUCqzqAmHcL2wL50XKW3qD4BV9LtUMY4My/U3Xq4GuUYoegjkr/mQ4/ytVEcnPkzL6DgStp041T
# DATA El4TIC/p0GoGojiV4N0yyx0SrktYLVtwMSnM8LyicIzOFJaQarLw3CtpWcmJ1b3kfDGGde2ydfu0Dk5m5izCqaQS1jHjPhBfstFL
# DATA 1ak4rder1NF9MomyYIQTQ3j12xN9sehCjuBQxpl1+oIvncF4parBPr71SJkSZ7hV/NGtt0w9URfZFTmDSKlWRfTIxlkLzdWVYzZi
# DATA 8crDWUq+DXZSqYJHo6UuaouzGaG2CTj5ISKS3lXl8qy5VzI6SSbdDudJPMLAW6BrR0lspfGj3EXzP8Tifj/y/R/S66k6hfkjNPGS
# DATA THVPcNgLvKVvmXaWNVn4zq3MXrIoDz4/RtMNsscr4nVlkhQMfpNvM/eq7lHhWtFCaRTnbaanb9q6wkCUOqSlzE7YPrBybK4rRQv5
# DATA v1K2ntr3E3M/yklu2M3Iy+tLgMtV6pJv1KWTOH6c8SN32NO96WjqqqxAm3J1erubaPlg355T/81gkY05oGjMion9H14tFrNs68mT
# DATA m5ubxuV02Ujnl09UJtCTH9ERvowMAacCDdZ6Ye5IQRK+lpwK9qNLeJ5OsaQXXnASzDCpCeam8zOseoxhYC5aZEj5tuN73JSevtPx
# DATA 1iCKS3m7180nCyUdWYbo0jF8qzdnZ6qK9+Ve8LlNedBHPFShDqZyvGPG3OvErmpVoTjw19RVXuQy43NycRBlGgaOMQITv449HQWL
# DATA dII4X8HDBeVvM8sbLuU9pcAc3fSkTTmSvKRgqJ0wjBcLyXoy53XVBUxPiQb08YMNZVjqAGu+yNzXOaQjGglTMSAuvcXMEvFkm5sS
# DATA 1P1+8bxGWXVo+8HW5OvXKAKJ1aC4GprihkYXWjPpFNbV7taNIM91boNLn0j0zvWSrMngD2Jx6n1EN0ADJrwHd8P3/vDvf5J/YIPs
# DATA 7+41JtHvcYwm/Ot1OvQX/uX/tjobLfVZfu+3O/3v+c3vAgFLVK5gyH+n6/99f2fhXJ6uj2J53nE8mQYYC5IT2nzUmYuIsjt0nC4W
# DATA wHsxm3saj+UcWIRymrLdyAdOvdyQdjmNpMYV8ZL1jUZzHcOYT81ZF6Ul86W5VHKCVRi5skNutmxQ4OIncxZXr3XlLBRVy5mkqr2A
# DATA IdqNpvb2ySk17J/fh7FRNQVlcEGXAZk+0pspWOa7e4eoqHwGChvmYKfj8Ph0V6nfhBJV5j68NSX5FNAcRAOYTU7LV6fPXx48lSAI
# DATA ZUWC5AfEPZmqOzAv5+JKPsUklHVOQtGjoNlGN0moq6noLh/EtFo0kD2v1PwZ0C1fMetL0ByWwwYg8clcrcmTYRC+hs7r97eChcSE
# DATA 3oeaTamwaEmTn5wenDzB5VpHdEgsBs/30K2Y5NzFEvxMNnLo5t6R7HfX6d3qZqPZaNYUqhWBNcC+ygx90aLu7lnlFxySYxqI0XT5
# DATA d7L/8V5KTKBqhD/N/m34f7vZ7fdd/t9qttvdP/D/7+Lfk4/94yWVBFTFzcGq5BQKYk1g71Et2SO+gFLX/7gKwMTNsOgv+q5CPN5F
# DATA BwyAtX78xKugX4bPZVWeUkLywh9l/rbSk6sVZBVbo6xSU4/D+e0MtM98E/7ZNHvrv5wn2STYHXN9Fv7m39kvPgFT+QmoscSPLsCq
# DATA x8J5T/54Rk2fhPSm6TEawrvVas3f/pH/1vPhHyb38if8x63khnRoekiRuyoP/GmDe5Ww86cN7v3TBpg3yaJaaVRqZ81z/9NP/WbN
# DATA /9G23/c/tbrGf0EUzMDy2CI3WPWRc5CX1meXlVqDIXl5Wau6PQvw4jo8WWDa2halCINN0Iin1w30MH+2c7J38er4AItjvNny2/V7
# DATA +jgFSyNdLl7gpX3Zlt9qXsB2BUMDxGPu0QY/cvq6q8PqgVkTTwKeLYxaXQVOrZHFaPW9DNAAa4ABVa3wu5UaorPC7r6Kf1czo9z5
# DATA W8T+6Sb2p/pncWhOyQ1piKcqa1rjlndgZy9AyTBIRLP6hl7bm8/TebXyTJilnMobqxK5WI0Br2WkrXPr2/OoqN69u1oVaY4KJO9e
# DATA xeFr6lTylTMewn975z15wsqJElkcAI/8kz89MJX5wLinAhMB55LSURDKceZKObq2CXSmQqystsBL6Rz0pyMquEcOTDDnsZZxghfh
# DATA UGln3tskEE19+afYF56OifD+Wl+u1PIniagsnGnFadBgl8vVNrpQSkN2mxnmhXoTNxUjvdJutnvNQavVbm4A+VzE8+AiGKNdf6Fz
# DATA Ki+olHxly1ongYWQmi0nW36lNWhuRMFwsx2MNkbtVq+90W52Nja7/WZ/o9tsb/ZG/X6rtRlu9sLh5nAj2mzFzbA96AaDKIib/WHF
# DATA 0JQ6Oat6B+I+c8i60gmjfnsUjeJ+FHeb8HrQjQZxLwyDVnuzHW62e5ujMOgNg/6g39kMm0OAqLvRjAf9jTDqRv2Ku00q4Sjodvth
# DATA bzgcjOJONAoHg3YUbET9zVarNWr1g9Yg6rWi0QZOpj3a3Njo9tswm81RO2gHQdfq75w/3tW9O8XuMr61fRuPJixjZHp/cnJ02MiI
# DATA PQD1Vun3ul+9qPvXxBQXt7MYy2b429vbfmWIZLmoAB+7bixS5irAPLegsRoC6ccegHl4IyTv/RfwELbyVdDu9oB5cb3XKkPFY9dq
# DATA jSi5jDPY8VfxG9xAqjyzuncvjg5i0AIzBessWOCAZ+d1FUAHirqrCYkkI58b+n/0R3oyDBtOiKvpVvDhRztz0FEbSUZ/BRp6IB1Q
# DATA SYtpiD0AL5Bnny3RXwRv8Qc1CYdAEaizHKIR6to5gHpFKBE4aoZvoUenyijF4qWYFkxtGliSWw9TipMzaALYOGs0GjhM3efvDIhm
# DATA ePE4ix8FHI/Frwk35deeenfW6oxBNVBYM7h3UP4RopyHqfh/+Zf+R/RzgyIc2Veg6lcrb2Dbt7YqMDUZiprw4IyN4S2Wz9n2BfNo
# DATA LlSlHzSEqj0wAyrIqHsdhU+Dxu0cPU6CUNNj3RGPOy9fXpzs7R7vnWo6JeDWoRucwPp1q6Jp1RknTGbo2M8N9Szm35PraiWIs3UY
# DATA cf0ynFRodeo8qwZYNgFRHwjWVrumuqUXQSYudsBqOQ0uq7nWrXbdb2/W3DUS/GD6V7ConkknMpVcB/hyXY1DxYqqtfOa2eKV5WK0
# DATA idi884Lsdhrqmul+Ng1m2VW6qCpWqRafcUE7G1cLLDeM6AwbP/iLZTy/PQ5uXk0x7FVdO9k72Ns95ZYXFNR5fnz0wvZUXrDsb0hn
# DATA X1FWC7fnJ9tKIVhzFoKLJG6TED8BHYLfb0yCWXVBvK1hBlXIs7bdDO8yB9o9O6sE0SSZwlIRBVzwN9xhFW2UXsDqYA5dpluVPDo/
# DATA txkDbg8CsQHbrIqjgbZIXCX3a+u8VrP0EaM/VCsA6WgslxhjDDu8FZQb1cPgAx0GRt7iP3Kzg0yrJBHCDQs5X1wsl/wNHyIk+Hkx
# DATA T38aTC9USWX86RpDz7oxfNQPz40MIlThAGWdqhcukM3gD/N0HNtv4+ySywvYllQuDhTHJZ5RLmJWnvCMbRKwJIL9czIdYiQOtpJN
# DATA H0USOAuDKcZp6I6QJB5H2bnFiWM81wxMl/Dq8Hx+WxZk29e9sNBh+gEhapMTCFH+WvE/MS88zXWp5LehEN0UNGNroC2rCcOBzwUi
# DATA RtdThxI/oq5hEvQtBzHRSWUVEVJiHNZO5FZPdebwUyE/A785HXMPS6gISwjxosbp/TyB25QyhR+0KFvB7PHtH7T9o2PMXvkMw5QR
# DATA 8rmLWZpR+h4RJHOROr9TyyNfjbWt9cJPG4ZCzj/VwIBoY2rBT3rKxHhC0oka1tRqwHDx2jB+9BFsFWLR0UWwQJhYetC384YqUlAN
# DATA azV3+WToBqbzS09mYPoxwB8De2RaW+jpoXXVSoZgAO0Lh0oLmEoiXF93/OLMhbaQMyBx8ifcB/An32NGQdMY+0W9Rm3ZM6xXCN9l
# DATA +ue18/yLMLF75c9/EGL7wVs1hFmnylrlk/AT+G+t8dMUtJtKvVK7Y1Jc+8FbIpK7tf9QmL2YUMh0FNv47HY/srhQjs0g8oGtIKi1
# DATA nIegZDPmuGIl/4re0a5CC703+NVPG8L/YDTUwswT/aABVt8lKIErKEPGpmo+01Sx08zWX0umKc1kqvkhy6ahpyKNQGBfIsgW/yYO
# DATA Zz1+kJoxyLvkCHWsQYIXy4Cn8a2xgihyxiq+ceet/mahQjYSahdlstWRpjVrg1OKVnpTw/+c8U+op7Pybf2Wg4wp8ky0OWyXROdG
# DATA wy9SPnV1Xst1Y2i5rCuRiqiQ7ynJWOj4LCzxMbn0XaI4oVLEIFETlF7oS0OXT94CEsidQZyJ3OUtM8PBcYcKJ6lrJydPesua/J3L
# DATA ekuFQc1RI0jFZ1uhTIFQPVjvN3j4Whk/kNVEq45MKu64bP8IsVHeGvIfvR62yCnfduL5HEfPWZIZoWdDyUiBmSMwiIDzp6s3se5M
# DATA G3d4Lrf8BWmQQ5TpgWVK9YwNXLL/zslhYSxNi1o1dPAffOO8bOeW/EYbj7H3MEcUGYlBFY3yvKSEz5Ut/km6FcHiV/Kb7S5HsXfl
# DATA BnjOHsMQbdU2wJVNG8wvr8/avH8A2hjMhsurRaWotU5s19yDOppuTRIdbEjxlOG+mVIm3AWW/OBKVhcYcITvIkIv2KF9YUZcqxSF
# DATA qXFNopOnVH4meBUhlqfSHZVtG2zVcAGpGVXVKxI/6yjUe8Od59NC5x89+fOzYP1nO+t/1lwfXJx/8oMnDUxWJQOPpSx1YyFlFSXh
# DATA 4UXMsFpY/tW8bDIjjmC487e9zp0akIZRq1BbPQjf2GI8uKFxoAJ1EthlOBFvmwlRSFDCoP6Jeh9p3fzeyP5iXCnrUflzRlkjfgOL
# DATA nZ0AQbMLCng8/Iple56DtmH9njdgLJtrBF1Rl58W3BfQE9U0rz75Zv7N9MklbLpvCqhVLFMcvqo3AOWMPtRhCPyf1Zl0NcfOzlnU
# DATA cQmsR/o/pXXO84mzPDsvWXcNmzEH8ou+ShJgJZ6pEdUgSI5uptUyt3ydSQCmXfb0DB+ely6DBpPHQsovAZgeNnK+e94n/Kjgef+Q
# DATA ybrxG5vul1MGy74xQpOoIX3/k9I+yUP/1Ed8oDHk7BgHKiT9pzpM4jasanSctc5xxhVSpUU9LYiBohpJCp1elMZsCTRVsl/vSjQe
# DATA ZufaZ5ezIa1OlbBT0iNbROly0cDC+MD7v0TeQYerLe5cZCUZT9jq1gg7xJC7+cqH0lE3LbLoXq84Mi+LK3ulsFPTdWRd6WgSiMhj
# DATA KQfsQ+NxILBEsuo6rNscdpkF8yyu5jlcE71kxK8s5ORA0s7Wh9D3Uqsl5Jypy4We5HLCNHEMIPJV0WRLUmqM0rp1MkBh6ry3cqJE
# DATA X2XHfmJWRBoUVq3GFN9EXZNQkY7jBv0kD6zIihUc/dQ3q08kJaFWpip6szHBDNfLGJ0GK9pKWFZHVI1fv26RLNPorTo2rH2q4jLG
# DATA Ei1WmgNWo8GyNA10dumgwZtksYupXNt+6ylokw0p+i/ZBahDYcYux9OruLj/9vk/MSYkY+z4YhzcItnMbr/b/J9Ou9vq5vJ/2q3m
# DATA xh/yf76T/M+Pniyz+ZNhMn0ST6/92e3iKp1ueGtray/4Rjqfy9EaOuGT+Jll0JBCqA6KkFGD++ZZGr7G2kmwJxvQnafKiM4viemp
# DATA 75jMrj6PphPkFerrTzO8RZs/pxmXNMGxxslQFSV9CV9Vk7nuM7vN1EesvKA+o3PR8+AhxURBmwB+uEBmC1ywij1VLy6QB15coJ5I
# DATA V2sD+wJoUTOr6WHwzo+JVFix8xCNEePruU0mAWZNUuJqFl8gc/I8L4qxju5sFkcqgg1WLeZS3dS2lNWWZIolqjYApTy2rEAEHd8D
# DATA dsiBXxDbVfwReqzVts6xKxXs9tXvdLWoFXfFtdMvkc4OoovYPLVaDdIYeGYRpjOZG+pD1tT4inS00xKJ6Z6v7hkrUhV7fguya8u/
# DATA p3vysjhjNPBbVq05tjNPixdCrQ3SRFZlj2RhQXQQCcm1EcXxDD9I65qOGak70BJlnkviEv+MgcG3IBVodADJTE8anFVgDxIJVtAR
# DATA JfMseWhPG9BnnlABEQGCFvDs3LGWr9G1FVutGED+GeE7O7fAKlkdaijLQ6KSf+FuMNIPlMNpItOoslVQWrn1WYWzkexZ5p9YU3Rm
# DATA QLo5wF8VJzhFW7MYRPMiq+Rg/75/IrigG+yxypecOeRki4wLAmNGETGW7KlkVkdxOA7mVhmHYTxObxoFV67KCnGwyV6QAiLvJ3XC
# DATA ZUWvIT3aKrVAeJtX8lTi/JxH3ojKS6fL2WMw50zMImPqYBUF/2vM7tvOzBC1vekMTZdD/BBhV6IYl5QBtog8whz1+UU6W0jf7kQU
# DATA HdvNzs9UZyUEv6JhfqKO109YF+jdIJpAaVXzSshLK2KnCp2RDMbOKjNa7vV10Ef5w18skxgMIslUrSlWTBl8UVZk6uc2GCiaG+M0
# DATA iJBjlowGeMWjCTDSx9AZCE8GWG/DqMpeW8knJruEcwUxqIV7c/swncYyrZEUw6eWciJeXjNwjgPYpDx9ecjrtUvELmRAvxxQywqJ
# DATA wbd3NkG4IPBxGGrML8JUGzzJhkiNhjRlrue+vpV3KpGX0VhryHDQofm4ERp4UhD0qosomeMCVmrFKIr/8SP7kvghBw+pM5WwXC/v
# DATA 92yCRY+5Xz6wya/J0dwlFTvPY/4F/i5C5fzcxnMwlew6pZWwT2+VWsJPRS9x2BMhMbcDhURP54Js+f4crDYl89GUvlBSuYpaWV3f
# DATA asqJzNutzab0G4FpTgeFtrmO1ySFPYKqbxVhkvbU8uaKzuTnG/1Qd2FxH2enMgSr9ihsIgLO3atEVFQzFPWSD92QxP4AhrySAD+j
# DATA BikdE1Xjdx6fj82Mx9VQKAErDdg763g5nZIHi63oFa2+iIPx4sr+BZsscUeieDqky30qV9TqVlY8JPoSqErXWx7myexbAEEpCVM1
# DATA /kPDD+dx8NrkjOPiZ2NQEKttYdwBloX9EilW3CW7O4dHh/u7OwcXBztfH706vTg8Or043tt59nVFMUo58HyxnGLRrOo8TRd1c/zN
# DATA 5psWiyQ7DJURsD3kpcblOB1W9Yu4h9Y/rtRcMch3QTWwhgPZX1X4EmdhMIvNm0jq88r6N9HbVucO/nxS4bTbBvuIZfRGkl1ktxM8
# DATA yl2t8QWcC/0AGBf/eI8UqD3ANAUveNoDZuc/wTTP8PVylj0BKsBrTtbZi1GBRxq8/Nti0jUmrxGkSRrF2820jycZ+EG2jbwDBRKY
# DATA Nxfpa/pacwhLOuJoRV4PMkCqdsjJKGpUVb+o6Mg6OrLQMG3gfzpgb17Fb862Nq3wNc0D4LJez5OJKHRCJ1QAxMaqLUvBFN8R+NgP
# DATA Lglhqs403bxCN8eYQslUEwWMvWtLkSabnugbF4LXw1jNkminyG6bYdJyiX8m/TN/kK+iNRHzOp8qAMWVjiTha3gqZsXrluZS2Hn7
# DATA h1/uHOw/u9g9evHy6HDv8FRGs7wb2+RTqBK8wEHpJmfQsCrnGi7TuJTc3cdE9PeB9OrwZOf53sWzvZcHR1+/WAGS1WcOxVirNAo4
# DATA fEZx7TJOYIMEK0swoQQosS+qLiOoiObwTWOuDgMjD9i8O4X/9u7+DDnBNw0UPg4/KDNcFIuQtC+/shtE0S2qII0hXfO3Tvd3rl/P
# DATA ppWyDvQlkwU+wxU0+Ffsr1o7t7VZg6OCUov7wrOEBfWCSw/7ELZ+lvws9n/kb/of+61mu6P+2Bg2nd+7ygd7n+/sfg10d/h8//OL
# DATA 06MjYP3Hn+9V1EZROxVjzUap512gnyUZAcwy2/wuSs4l3vkx5/Q4ot5zLRiAhvGmZ0MQVcU9+TUg71pjTqKi8jGvZk5EcA8O2nNC
# DATA eBVhH+99vn9yevy1taYG1gaaQqCqiE+NFJgqj1Xj9gGfb8a8FaX42G4k05Vrv6LTkiwF8RJRaI59MRbHeGGC62wL5CblqJrUpcXB
# DATA svi5qM+lpj4DTuli7Fuk912OAivApyXMruYpft/f5SHMnVTJVFChAzWLNG34O8y4I67lhJVisoWUNAmm0pfyDtV99Mqwul6XzGq+
# DATA wAt9AFz91LriKVukaKhq34Zn8rEt1dV2bTLXrJHqKmAik/6YkliVGQbPpuk6FYSZ4ZW5sf4N4FwnRCxVNu76Omf74mcmSwJCV7vK
# DATA K77GG2c5fKRNtJzMsqp+FcT7FMvgXARZmCTbZB3wq+yBulD22VtaPTnVAlvB+or7QZVxq4rH1OLbTyz3aVlOpPEe5YSjQ1p3BaBU
# DATA 0oAzFLFV10GmGSxJzMtk+oYMv0qtVqIymu6dje/y1dVMuOAJehQrLW6bIh85OXp1vLu3inUanqLX+5NtCtWCXiWaUxBdLOI3iyo8
# DATA TlGf2cbg6vqm9DDDC9LnlOp0tkhfx1I2lj4Rh8EoXoRWz7xSqZz9+TfZWuXt3dP6+SfwtW4NzK7Yj8lhxK9DP5VPc9/PzHdm0LQd
# DATA afT7bOwV7o9H298Im9X/KXpq6+KmtTy2DkiAyDPb85XlgbLc3Xpf3evx9sp2wSNc0r+TF/pc9ClBgFgdqxyePPcCOSPRr3BbFowU
# DATA s1/xZHmRIdRySpw1jHptm3dmOtflRtjXIaZLVrJxcl6PgufjEeqi9VjtYA2pUsJZCt2jn91n3elGzkqs6MxoizK02Wr3DI9qnMQR
# DATA G/I3RNFkjoribq+peeMXQS5xgZVJPyWkUtUQwpZoPNEch3/Rjqvah6ujvMpiVVnMei52kBi9FcsnYNGzfls+PKE3Xa4+LzNfqvK7
# DATA Mmstdj+37ZnH6n6f7ez++NXLi5c7p19UajnwSqzvFfa2tA+voG2VmopqqM1sPc9qha3ZdVYFSo1r5+UCFCIaEz6yePa2QifVtuyF
# DATA Vcl7WyoU3KCgMf/KS553oVZwANWLEYr4q/9HPgzc79+t2InidpeROKdHzRwUeNDBEqwcqmywt5aCuUU0aPgPKmbs8t3iGd7VhN1f
# DATA s9lwrspfuLyRt3FMl94BbD9LZlUDX527WqEA5ClsJcb8j7Z5hDOF3vPHKAeiFWD1yc/3nl08e3W8f/j5xc7x7hf7X+ZVhBI/iu0l
# DATA chsTTpR5YrgUe/j9z4Cj7KnSBkVkMbPC8pzA4qinWqlAobFLNtu9uhVZ6WXwq7m5PJVwxkwFM5aqlXf/7/u/efeL93/1/m/f/dJ/
# DATA 98/vfvPut+9+9e5X/PHX7/8jfPmv73/+/q+gzf/GD3777pfw9Zfvfg1//xr/vv9bTsBC8lIeKSdKpeo1SoR9HAfT5ezCGGt5h6YT
# DATA 7CnkVaBfJ/N1lgdah8ynSW/ODOW66q/rLHL4IyUwF2xgZCDKL9ewzI1VBP3tLeCCYu12xfMqNY5ZotizRy3t7ccfs51rOde2yrxj
# DATA dznrmXBJq2GUtPN7fRI8dBxPCzY51x1W5oxrRlgWznJKehzm4LPZbbmnKfeQPW9mInjCpVTOlSpfmv352yavp8Sblze5lXNPv04K
# DATA aTx9nEP6IQ9szUr1iKfkFdAjKWfuFE3dMdhJ+d1hkoIedIl+K+/nag+uOI5W7BUnrGBvGKaEbb/MreMVKcIsdc1Zal8RVQnh3DdP
# DATA PT8KrOwfnpzuHBzsPRPgKKy+wBuw7nP21tWUNTQP7wqYFXSOyjt3v/XtqeQD4j/FjDDo1YJHTAbELE0JvWPjqNR1/W2CQNgXiR8z
# DATA 2+/7e2/wdGWyoOpG82kwfiLVEI0ywnk1dDlOMuZLXVjmfnuklSEAB5Dp6vgTr04BA9jM6GZRfK1Q5v76CGe+CfBZqm/ipD8QFdrZ
# DATA D0KDKp/gnFmjgOroCFYv/NjBxv1uaI43PtvHqz+Ojr+GzXHx6mTPQFg2Ht0trlH2YEDDTP4U/TS8CfWIyukiGRYgu0IrwGr5uvHY
# DATA 3eMSOGqPS87II5jF3PBW5QGgq+93H1I6AwblWxOTQe9sqlQowFtI42lVvhIHxO8GMBoTzdriFq2c7az/WbD+MzwBZj5eNNbP3zbr
# DATA rXb/rlKXfLe5dtooBcka4DFC4+Xx0Z/AEgLF4D0wZiUp337bL3ED82MK7ZQnKEjWw+/NV+zkNKGuYuP0h6y+MHxlTqsHonas1eGl
# DATA LBo1fM+O2k0cRN3O5ZfyeHVbCnFzKflgpX0yo1vV8Mx1FZ9z2GcuLAFlNVPmuqJMYHUV0e3yXeBZ7duXeK8D9bNihLOmtkUxyQMH
# DATA dJzOdaZ1g2SVekuay0MZI+eiOXDMId+32zGtqe0Y4k5kR5NvpJghUGH/AKUHkGPAzYpY7Srg9x/IFqiVmOkCiaU2SaRTGevWPln1
# DATA plo990X+dv+bWBzQeAXQqhKHACZ5Yz2fVL4LcWHxHVmMLYVRdHbwilBb+iROA3WahotceOUxjTwJFW0wAd7eJCwb2VPqmeixDHem
# DATA /Gp4dDBAX+TFIuVsd6Tdas7nX6vf53RR0bZn8Sige9fAZh/jNQK6mCH+MlelUfEooTn2wA4Rug6lUQioqIlN4+ViHowv1ARVfxnP
# DATA 8oz0z5m4I1fizQ4w/j4xsYqWyMWTo0ENR80KQM9vLzTHt6hCYeURceet35PJLemGftGa1k2mgKYL1a7kfIbNhZVkMa98tF0WIMih
# DATA pXzNyP6mRTMBQ+WUs5z3UgZIrHbj9hBFGdZZWTUWF5BjguvGuCk6+XICGTc6S1RJbsQvG03MHbQkqI2GnNrookAeup43Bay1w0H9
# DATA ljb5RwoXTnDDFg2aFrcKHj9fWWMSIy11U5YDrp2GyylTn1EInH1yr8itsyJgU9nNRZnSJFK3VlgV9cKDqpJkdLt+F+LZeSdGoePl
# DATA TGtWYKJl+stwmYwj/jZbclYqVXzWDShTFylDRnJGFyny2NEjrcaFMSh3TO8fDNfHMqrrzzWZsm7ur4Gi9LVi6JX7KRKKVIqo6tZn
# DATA yoo4L7Ugzu6zHs69YvaUHF7dtvQgPoNfdspE8nxWArM3vWZIMLgKnEvaq1HubW6j5Kyyj/XB2Udn3pYfyw+wlHrx6QLD4wu6eXH/
# DATA 9Gvl0S/JBAM+cSHBYV8DXpXsnkOM1oCkk6/PYrzVWFJ8JFnd5hcr4uRWjJzjyDxeCTBIPr8rMA9F7R8PDTt8NEAfbdvwPXYxnh3t
# DATA /hhW4sujg1cv9h6zIEoZNzY2Hvw+UaRcPq5lY8jsyfSwCSuquGfXlMSs26eTHOmqDI5SKSCqh+rFc5fxwyS/9udwX/Z5Ba3aFO+o
# DATA yJ5USiTMA/GOhE6cL25LSA9glrmRlDJJxuqdqplXrSyoUS7OdMd1Cy/ly65B+IhhKF/rnOKi4hr67dJ00RWSl4JwoBFtPTCJ1fC7
# DATA 7Rimul+Qvk4zORuvZLQj0+8PCVLazXVeAjvaV14wlmoFH66WcRyb6g9s3Vdvzb9XfSlbdv3yPXqTM0j5MtpKXN2vopFSx5Iscc1R
# DATA 6co39QOaGPdpdVl42dVK0WoqSfBXWur9if661Qr19XdhXjlqdXlYwUp2UgjcXbf1e1B81eax/BiP0TuLOqfSIj9Q0/tgnfO70zfL
# DATA TpgVGprYvFFP80Gl8iiIZkTqTJL3qKiR3ViiJdKT5+FNgxckPy4uSM24uEA5fnEhx7ipasOcDrVwBYfGzvxyiaGcl/SkGsVahG1f
# DATA XAAvubioWW9i0PMikFeqgEgEDwvtgmKz/ZLYtdx+ElketRXv2mdIwqsUkbx99pjjIef3d8uZCusmvyqgmnrbFSr4dIHFCpV7d06F
# DATA o6Uj+oNdqSRHh8MTQ7nMGioRQrrP0WgxS4Je4lXk93UgzlstC3WpAhNPfkQ/doLI//PuF+/+/t1v3v/v73717r9hXsgvMGPk3X9/
# DATA 95t3/5UTP6RsZvF4jAjDqlEo6/7RiXz4cXxLnwqe9ZNbmPBk7w0eQH33/737LYz9V+//7t0/Cgz/AIP/Gv7+0n//H+HjfyNI/sHH
# DATA fBT/3T/BL/+ACSrv/w9KUflNw3/3f7//K2xBv/5ngB2a/RZ+op7g66/f/y3O6/+nLJdf48ye+u9+9f6vceB3//39f373T+9/Dn39
# DATA C2XIqCHf/60MiKkz/4n6+hV8+vn7//P937z/6/d/1wC6+J+w/stVPJ6RyJ8u8HpZ0hC/4/sfexvtXq7+T6vfaf2h/s938Q8LlK2R
# DATA J1vS8da2/LVRv7MRDVtREA1aw1EYxr14M+h2hv3BcNCPht2gF3U73WEwGvSanWG32Q43+xtRJwriuDMIwmgN8x/XyGm8pi7qWZP7
# DATA FNfMzT1rVE0RftjY2OxvqpzJNQNHpz9o9UcRUEMwjIJmGI16AFfcHPSD3qjdgrcGYbe7MehGo2a/0x9uxP1m3OrFw2CjNwqi7pq6
# DATA /Yb61VedloHQH2yUANCL41awEQRxOIw2h/3hZhBt9uNo2Gu3B2Gr1wUcRZ2g1eq1Wi0sZRVE7c5G0BmFzbC3GW1GLgD2XXtlMGx2
# DATA +90SIOL+sN/pBG0YZbM/HMQjwH8vHATteKMTwoSjTru7MRwNR1EQbg42m1EwCDc3BoOgM9zotAbDHBAlBb/KgGn1YQ+WoSTa7DZb
# DATA ca89HMGibPQ7w17Ui3sb3c5GZ4SXLEXNYNRsA842Bi1ARHsEuIqjVmtjox8DLbnQMPu5GNIVm6sgaXVLqWOwAZQxaG504qjXDrrd
# DATA Yb/ZiTZbG4Cmdi9ohe3NjVG/3dsc9npBtNGNATOddq8TDfr91iCMNlxI6J67CxHCKyDpDLplKGl2Wxsw+3azvRkMNsNgI2wFvbjT
# DATA a/X6sCTdUTwYdHqAn/awDaCGnXjYjMJePGh2YLmArkoAyVZAMOiVkkgUxs1w2B50R+EoCDdgs4bNzR7QQn9z2Gz2e8NWK4aN3O21
# DATA o2Yz2GxuAqmGzX5/OOz3B90wt1FAVQYQ6LhoORR4h1a7BAxYkHYwijfh+bAVtwdYx20Y9NpN2DGjjeagtbmx0eqMIthGsGJhFLRg
# DATA OwMCwl6zF7Wbm3kw5j8bBtNVVNFpdcpgaEfd0cZwCMN2e2GzOQDsj9qdfnsUtpqjTme02Q3jftBv9geD0Wg0HASD9qC/2dncgBVr
# DATA tnttFwa6fW8EWs4N2NErIGnDKpbRZ3ej3QcC3ez1e+1+s9vtR+1oc9AeRf1ha9jebLdao86o224NRoNBNNwMu01gsbCVYUMDDbdG
# DATA JZBkYHWtWpNOa7OMOGNY4u6oNxhuRFG/H3YHfeCSo06/2w1h+7SG/d5g1ApawEFaXWSt8Wiz2Qw3406wAQw36KyA4iIEZjZOL1dA
# DATA A5Q2KKXUVm84Goy63bgZRPEQ8N7f3BwC34w2wmbQG3YGcavbBR4yjJpAqoMYsNdp9oLucNgKg7jVdMEhhf9CkjKTxe2qfdvpli1Q
# DATA NIhawBjCFvwP9mcHtmYn7naAgntdWLC4FcFSjAatbtyPwihqtzbjQacJRNxvt+JBlINFmcYrNm63vVEGA6zEYBgAnkctGAj+bQJy
# DATA NhD3YQd2Uwx7F1hsFA2A00bRZhyPeqPuAETCaDDsDpo5GLh66QXJ81W4aJVRCeyGThfY2CAMgQDDQQ9Ye6sZb7Y6sDOanU447Ib9
# DATA 0aDd646aMezU0cZmDHx9I+zjTXR5XmqbXauEXQdWt5Spt1HIxjBwGPQ2wqC9EfYGoFrAJuv3onjQhX3bA/ne6XWCwQYIux5wvrgd
# DATA IXLCVnc1IBfmHssVqAGmUEayg2YraMbB5mYrGHY6rfYmcNtW1G3BD4PuMGwBRoBEh5vAX1r9MAhHzV7YAxWkDfwdqfgekKIUTeyV
# DATA JLNRxuBanUGzC+iIhyHQby8CMdxuBaMNEDZhuzXsAdpALesBdCCpey1gfAh13Gn1203YR/cslSlguIrnbjS7ZWoScA/YHO1Rq9mJ
# DATA g04AVNNH2daPNjfhv03gsp2oPwpAvYn7rSDqbHYHw01YznAE+BoGw3tAmt0jDFHn6JbKY/i/jQg2Uz/owM7eDGJQmYabUdztdYGY
# DATA N0ZRewhQtbvNaKMXDWGvRbCngqA5APoOey44i/FKYdzZ7JWxldagD0QB8hZk67DV7gLZhGEIfH0EYqnfDEebIA+BQEadqB0HQ+D+
# DATA 0HIDJPKw1+xv5OhlObq5uFwG82gVpwVyKFPTRhsgXWHLdkPYREFr1N0ElScIeq0QeH5zBGwk3IwGAFW70wKFLhyAKh1udluwr7rN
# DATA vE7CTqJ1WIt7dALQwMsWYwBLDIsBY4XBCGRO0AWO0QbBNwiAeWz0AsBKexgCm98E1goUHIOq1o9aIyCRKFY6gSfArPHNTkiM9PWa
# DATA L94lKmy0G60BvHDnfe8P/z7I/jcK+L/B/d890M7y9j/odn+w//9t6/9+hrUigqmvDl3MJeFNyv9i6aBkMlmSxlH309GIaqQxPflh
# DATA ivcI3lf3l6/nVN/i+Xyaqi+XP0tm6jNedDNOhuprkv7uxYGvlotkrOsDB3P0U+iv8WRmf+eSwZifcLyze4q3XpQ5zCre86Oj071j
# DATA TM6ofDP9vn+89+JwZ/fVyenFF3sHL/eOTy6+bH0DzfYOn1Gb7/vw6WJVq53D3S+OjulGc3LV4gmx+XCt+umk9ufc8uKzV4fPDvYu
# DATA Tr7YATa7XbFvAan8YK3mPd8/2DvBdJRKfoNXOM9TVFX8Zrsl8k7zst8cNcG+vLhiLDZ8RxuydHvkWH3KyRLd0rK9lQvftrycgXJ6
# DATA bgHCmTXyah2w8FSrY4SWEkcJ/u5YxzQhS0LznZYFo0RPSAw457tlSuHv4ifDj9pjVal5L3Z+cnG88xWWlu+5RTToES44PGvnHuVO
# DATA lkVVXGxV1xArc0dxCHBUnYoYEhmi5+qKkyFfblInAtdl6uS2EqtTeVe2bUOO+FIDzKhWl+XK+yK9L17H6rblLW9lUboK1ZpS/6l+
# DATA urVunX7A72eN9XP7p9rHtU8rKkZ67xkHub9AmJdApYszYb7+Bd6QEKvrPCRRE8M+C7o6slpZV4doKPdilPARscVyBpsXa4xjaAUj
# DATA vFJ6EesRJRmgA+s5cuWYaovrFNW8+6oPqLObBhpVurNR0V0768gw4J00CR8dm9uv4K2/iOthmo6rplP41ZqJLpUNpEKbTtDJEmHb
# DATA JjB+rFaRd2iIKU1V5pE1/0d+677FeKZv5pPlGKXpIp6bM0rCa7HoyNQJs9HXurT35Ty5TFUGz5c95LaNeBpx9g6w5QdzjPfN7Uxl
# DATA EKqFInGYTOXh2dY6nurB/s8ZJHxeVkIZwariQzurCEXGs53THb8iFRTtjYEPd3d2v9jzbTlAG0R932jf0V7Afmu1x5ysfzWN38z4
# DATA 3hBnlr5cVWTWA+fFIktXymEioMzCe9f6hVzIaHQMGSuYhqBAuPyIl3OOl4fPqsyG/E+YHwl9KogdGpW3cxBapFw7a8qSVIdrlbXa
# DATA Wetcs0UqDqXZnU5ouWcAECjQTbmYXiN4mxXgzr0Ofobh6vauMnWSA1U9ZRK8SSbLybZi8oZDPlhwM3+0vIj/LxjbdNoBK4ZhTspy
# DATA HMyppoM5428dOkdq5AHSGax7BYiv5gcZNouDiRmLrsDblp/pFEJVZgJ9thzaIeEAXEGePwJeqnW2SFN/jJk2LpXkZZ2+boHrZFTn
# DATA gXXJAg6PP8DoG+1+b/MxuJKOCuPLjK1zbtizPu4ci5jEPfG2wlYs3aEtwqaOVfxNGK6ia3Xc0XWl8OqZeuv8wX31apotZzPKRlU7
# DATA SsFdqf3rS1iGTs3k/NvL2nKoHO1WjeYg64OGZKFFF4671V64Y8a6U7LHKj1FT1XlKdlvuLakcOtThVwSRR3tlG9IY/eDmZcrbEVV
# DATA ap6bKqdUAD6VU0gbK0cirp45Ibp+DmsMP81u/xI0/NpfitL5l6xxfgMqZ02Ojj5CHDrYRaCoZk5B1lpY5GIVGomIMlJbZHPoHUDO
# DATA Jd4BD9MF9mCqx3wo3Cpn1oUbk5Oq3DHDgjnZmZw7XCi4mv4PfacR0oFi2B8IBxbKM7shW07c4R0dkAlA1e1AChMr4RF8jGlrFRfF
# DATA rWDJIq4ULwllwNbqUpZMyiY6cvAtrv4WizA6Pa+rM/FpHV3kjM6WywGet+Vmj1w2JmmPxSo99hkgh8PrbXynLA25r64qSiJNwq5c
# DATA JOzb6UVX/GWrhSQF1ily1Qziz9wiryBQ8zJ+dT8fcB0uiCeHIfhRykXUcB9UHBEjrOajbS1wNCbuP89c1Pb4YvEVrMfpuciC9OWX
# DATA tjim1nxkpVaoNy/3XyLkLr1byC20Ka8UtZrk1dWME7yvFHBnXXS6gvj1dXsFsgH2Zc5zyNTvITJTPFq/VJJ8W+gAN5H1CmwC5Yuq
# DATA s8ZSq9sb1GpKo9fyxTGkFKKBYUX9M3OkW1YS9+jHH8vMFQxbOMZdcfn1OUQXdOf4naRMc3o9LXbVohW11rV8e1UFroegitY/GcZR
# DATA lNP6LaU6ZzfKmfGc7ZivwHePEVkH/RVsBNuiE2MYB43IwVfhey7R3Drrb52XGISOEUjbYLXJ5yhHahhRLuQrMv/equKqq4WOwl2J
# DATA 9PlZIifx2VPbGPY6YhXJkHVNrla+LtkH6MBtfA7/wePLtO/T4U+3k7TxGa7z/lGV+66VWg5AUjnDQbm+8oaDaO6PkHl77jSzgthT
# DATA KqCcWaZZiGuYDZ2SSeDwfLpguzLfYjNIMrANLBPEMLmCVMVBoGL5sVpgg/KAdMWNh7jaKcwBxNVtfhGznCOCOyURyd2Xuhz4GZiN
# DATA UulXv9iQ0r3ay2ieKNHL2MMaI08qZpyGrjzyzTf5nx/ngcBrxgskKnis5E+6oHCxRji3UB6/IV89zYyb1Jiy1A0dNxfarNsWrWqW
# DATA zqqKz9VWcXf9msPm1VVNxedapZpG8bxMpoQBCCm7Gt5DIiVdLmZLOjdgCLP2AA3zO4p0b1ZQbqkMkBOOD4mCvFdrOkr5oBEBcxrM
# DATA 9+GXalGfw4ZEb3X+iBCqjxix8LcdbaHugyDodOBP2bEczO6nJcf36zaCXOli8W3N6fi3KjEytMrmcZZVGW+4gUnlxooKBNV2U1fU
# DATA FqHBgkJXbcNFfcg+e9B1R718qFVDL/k5e0zA/IQjUew5pIIo2LghU1euL+1iy78pIs6IKbyRl1F5lgB9v9mi/yLXbjbPVTdsv9AD
# DATA PAIVTC9j9I7bkqyOL7j1JC1pDh0pKDCIpvQ0rl/OUS6xU6i9vZdWeau1o1qZduaWBV2wQnson+hPDXQgcIEN1l9qmp1Q7E7sH+ft
# DATA SokGp8gkZ8Bodwrqu7qnL/eOT/aPDtXAXNmjwT7Rx7j6pFcpJMbRDPVbiVmh5WLOqLOsuQ8y4VxM8N1BjzHiHsMKbTex/VSRCN6s
# DATA TZU21HkmpwroigV2CIfI0JRVcVb9u8YUOZwEMbJ+jyUT297VrkhMqDHeyC3Vad4tubXS1HVrHutCw4KPt5VCB5qJi6235fD2u3sF
# DATA kOP6qt3dWRuvat32gJOs0zsYYlT3OiH7mS622/pSd8XzpBxywQWg1v+RLn7LXaB71t5+yybhU9uWAWQ9u5911JzXCE51IyS1VluE
# DATA /QUiOy6YLbIUUz4bw6vEt7CCPynytoxN1blG0yPMX7qRjcsczasGKuuON4ozf/Om2eRIl2mzog7QI0WgOammLk7S/bIJfM/VX6Ip
# DATA gX3c7crpPmXgmm4Acda6ew8VximcADeNy0I6K+svPhoNl/E0VpfdeLlbV4s+B32Q+l53gyo/6Xoa1BlAfe7PPgxYcgaQS3C9BBUr
# DATA nl9zoa0owIyQyAK64UulOJ8SRzLYpbdy1Q3Vw8z1JklKuMOe+pLDQFcwALyg68JSjaiI5sLkMBkSaZSUL8qvddX2Cd5fP070vdWk
# DATA EGOuUUAchsqBqSQkpEz8jGH5UfJmu9IQA28doyDJfNvaQLXVlPU7OnN0zXEDp8gjhwkpvv2Y97QTp9Nx2+umptq/2nL3lk5IM332
# DATA XvVQXrRDaFNIE+2eGD+U3tRMTxqUmaacRm/pW2Nv7yf7J7Al5BuI8L0XL0+/vrunxErhyff9nSndtWQFv/H6ptlyOE6yK9oGGcp6
# DATA swfU/aJXSVbS3WyehmCl4GF8Kh+ygC0TL4Ep8JV+vgouqcQOLP4gaXpls/9dmNH9DAkoRR13L+FNXA+FcF92QfS/LqsqrY+Bk9d0
# DATA uLpAgtMsjybzRG6vMPeofGRzEut3hVz9JtKzU1nGbP9H41x8KMq7B6SBLFQy7UoqwXByZGM+WcxjazPZvgZX9VjpyRAioQ3vvO54
# DATA cO00JXpBh+vBtKz9XgoPpDNFa3bpALQOqJ4axggqda13PVAwIF/D4N7GhKVHt5bg76ObI019GDy8IMXmD5Q2UNUMNCKpWgQh0JAl
# DATA WVu67oCo0ePyVxnn1ruOMV/oxC54wCULlNZLTSVNyDLQdNUD1lf5i6URM0isFtceLoTBtPm/yBmDfOrtd5//32p12/1C/n+r94f8
# DATA /+/i39ra2nGMFar8bDmjC2viyKqMzDncUss6QKcAJoRG0DhEZWO0HNt3096T7k/p+h+QpL8cij6jf7nVH9Hn6nnHey+PTvZPj473
# DATA KdOdDyRJCRj0N1xehfNGkj4Zp4sFmPRPzAW2ukxM4af8tU2r+yhWlnH6K3mc73ucggZWBlX+QcktLtwZl7m5f66qEk7xl/ww9Dv0
# DATA fOfxjYuEVAufV4vFLNt68uQSdJHlEL3ierjj3CTunMkaMB/VBcNx5+2/2Pkc6w/mzkGIH2nrrLk+CNZHnPxT857t7Tw72D/EHHiK
# DATA 4apAyyzNEqqmpG9NMNl/lT+uONfKFaLB5rJryZf+4woFf1Uh9HyruTTb0s0UGLDDgvEFluSu8pbCdPJ0QRkXxZtedAkf614jeg3B
# DATA 5fetcIJO08YoED7kgpH7Ed/UmI87KLxa0QfTBamhVo98dwHD+cBNOM6Nq1ULkGNYhNPgMjMVRD8pPH9G1rRp4hXvUbTeeOT1DOn8
# DATA kgJf5lqJBnciF1latYdv0Ht6BlOQYm0j975BLvZo0xLVqLNZ0JlexEJBVvS1y+UNTheOcs/bkWdg7nyUrWh1Xju3FxQAzxdbvryk
# DATA om8yUsJO6Tzw1izpIBdvBnPP4l3On0IyAk0HNEvJasKR6Mpga1Z+MM5SpnayQDNxicHvSZDFWSPX6851CvZgkL3Gnp9R8UH03HAH
# DATA ePaM3oOO/J9ihjL/HmHH8Xjkdla+gqVz4wR6Fx/ytAR75yXFtVQFS2vjYGo9noRJwkUDxRy6m/HK51rN9oyNdexPUdbWihtAS9e+
# DATA 7NbPlfCcmS/nbjSNX1JHeAjt1Y9RCa6TmL5gVTiX24daL9/6sNFEODXDdW4l17+uk5RuTFKYLsYJqtYlOKqrH277zbwj95RLWyqX
# DATA ATE90U5B0wgiSqIB5R6098jcJUOOj21La2jMl9PqmRS0xCJ9OL3zOqeAiVM3DGYLvABapss/YqREfWRQtieg7m806wbwmpOFokbM
# DATA FhG0pjyczuMTcYTqYUlgjeEZOqjiKNNzHieTZOHmZloZ5vmxASRrBXlJ3Day6kPk+2Abce6ounmP79viS0ad0Kw048ismc5tEo8j
# DATA PgqFtxHAm1v8Psd8ZSysRXjBUkuZ9AmVrxfSq6g6iwEXVtSFzJ0UKbXULIsKl89dztMl3Z+gZgZD2Ff+qRf13dkyNpiOmPeYv0Dm
# DATA 7dsG0d4dJhZ/TJ274Dgront3LzysWqUXucanlNV9HcczAQ4vPwBmqvYN/WbpMvlNhJhtNwu4cFCsiNMa0rKtJaExc48qkN/ZesGJ
# DATA G96Xya37Ywb4YH7CS7mPwKqqrrpATpKwj9C+LTa/cpz6qcqO2+nQGpbVl/i690jbaegopMtUIzyox/rURLT8Ss26QF1zcgQA13Xr
# DATA QcijHNiaFNUAhiZ17y5npnS7suOGJTKo0Pu4fLepSqcL4Jxhbu+5DM8akg7zoc1+H4vTeWpiTOLch+lySpam44mUBo7eW7KxzfCW
# DATA FsyHjfG+ORCE96CUN/NKfCodY1tyikaOPlx3dMLpByv2ym+c39U/2tabfqusJOexlpmCImA8uHmirdXCkT2x22A3I+uP53PX2zuE
# DATA dq/vDUe6ZkAJF3/wEvTv+1q8jeB9RNk6RiTYlonicYw27VPgKT4V4a0rdjgDIqTUQald7+p6hdWdT6gOr16aWk5n4yX9ZNtvPS5I
# DATA aekRJ/pjWdhSlofVFLMmMuswXY75+jx0wo9vlWKbLFYtDvc3quziogLIbwX2O9s7o01lIYanunow3ZquGGyOUiq1b+Na/+AivLZJ
# DATA 9CEFfVn2YFyTr2LaVpbrivbIaq3yvKwAW68rG/IBX7aS1G5ZXHEJq7va6AvJ7P/1nMO6SMPvcYwH6r+0+60N1//b7Hf7f6j/+l35
# DATA f7+UqKrOBxTOIRd5sdNVbH9UWMBCZwZ3n783V7flXvdv3X8JdthLMLnfrPAGW75fqddi15/gg86ktspZLvY6bOfLUFiJ0XzvGmm6
# DATA 9x9kpsSkq+X0NfneFsATx8FkGAVbzhEFy9qrYY2MfISWIVKKIPXnHjni5yUVMlTIm0NVi+AS+FEGto9SfuTyZpqPiZJZ6eyWlk8N
# DATA nqjCLHwZSFHRH8Pilr6n+eM6OylWd2Fls8rVmpxkyBUB6ASB81goj5/DHO9TJ9/9l3e/5NreqpD3P8Cf377/+fu/fvfPQpnr737z
# DATA 7u/xCvt3/4SFwHUlD4E/sw765a6glss/7TN15pmcT31Emfm7B2dAtcZlBlR6HAuQ/+aBGVDiNGmnb4OzCqV1n2/5ARFpgATKpMFz
# DATA 4s/mIqFAloKu4OSbhJYzXGBQDsxVfZYQlJzoqYW4YnrQLEHHG9LMGePDvaccR+GfyRkhuHN8mBywJdj0aXC6UCaZ2lnQ6dxuiTc6
# DATA JAurofzw4FnAd/+XwivXcyes/+b93xBJYSV3+ITl39//DdWEf/+f4PE/Uvn5f4aX/oWPDJYU0BdisUCkYwhoCQBzU3fKMgEFk6jX
# DATA QcIJ5hP4cPcgzP8FC8//Bon83d8D1SAsv+Gy+FiWHijFKkyP9e7f/TNM5efw/W9XwkskAxDWTWSBYD/LwX1enhEm152NrMDSWz3K
# DATA 3fpb2MR362CPLN+sv8UO7xrAuRuXP6vk0rFmyoUxuieIZfW89Zah1IX/ztVgPEylYMWYsAFdnEdLoE4mWQ/ZmHDO9z4my9LmRrAQ
# DATA sAy/evcv7/+uZBf/olIrO3e14s71R6LjjyUaVuGr2fMn4s309IWb7MD40Kkxo/3Fu3+EL798/9c+/sEPQGYwu3t51uOPvbgQmyoA
# DATA eFtaeQUAFQtc2Ql9VJGwD541bKm/82mv/ZomyrdD8M8w95+/+xf4v188Yq2JFdPlLsS//wd7b9vcRnalCfZn/oqUPNGJVIEgKalU
# DATA LkiQhyWxqjglkRqSclWZYmNAICnCAgE0EhBFy4xwt7u3p6O9092z+2F2ImZnO3a/boRdbberbZcdsb9A+gvzS/a83febCZBSlWd6
# DATA 7OkpEZk37/s959zz8hzqG7tkKl5jbpTo6knnIWItfck0ff+qsV/AAVgR9lms9EanQ6ToK3QkVoLDQJ/zzBxORqdwJWqrT9qzyUDI
# DATA KXfhHX1KrK9YOuFyavaRwNA8lwVkL0aIiSP+XAjxj179E/z996++SmCGf0HpR35OWUBwJ/7m1ZfJR/3px7NDP4C7XE9pjYFjXAmR
# DATA K7MRHKjIPr8mBAcFpnbt2o1LnRfZDDiAH1VsEhEBlUCiwlVgTbvTUOxzEvogycuavsRXITMuWfmttFNrBT+KjPK/EkP8uSwS51SR
# DATA HCgJLBSfETgzCdUK9DDhWt1QCtXdfVv0OvCNqMyaWiWcaR9/SwpcOWCY8K0WyEP7ShY6oLEryQmFE9m4xBoOnPV4ee0avXSiYqQj
# DATA WiqhDKwkeOh3ShDx4mHsvkNhZr0pHrqm2nnRI4lN0JZsuhtUAVuQRUuyQ9X4H6GAsjEGZBrn3IrwUolP1RZ0HbpofeOMgFEYePKc
# DATA FweSH1R/NiqEXJA0kFburb8LRRigr/aZcWgFy2ZQHKU43I+c8ufHFjYZjWqOO4AjdcqYHLlzoVpQ7xZUE0qlkVH/R+r1n8FA/hbF
# DATA B5DvQtETHn0BZOXHxIe+9KYExVf46vVfWUcRHzpXI6I3Gnaxf3TWljhZARqz90w/crW2RrUIisnux+vLUChG9yzB+wtYSSbtQOTT
# DATA ssBl7mA6aYL8+JbD7Ml6QT4Xs5PaCce668ysVrlvl/GC8l386ovo4GHcuFb/nuSK3ySYaQtJJjz47at/tuQGpFGFY+dcMKBfRHNH
# DATA p1KzIuNDVomO5v2i3TksRoPZVJzR00aD3KPoLQJdFiWx/IqH1jSEAIUFWDgBClRgcQEMLjQkRMLugPkS8fN3tP1/kkQn9hdpdFxq
# DATA BMVCTSNv+wKZGOYfg6P015gBjY/ThRqnFlFn7cW4o32OnShi0ASp1kl4eVpFnFFfjybhLg8+VrANUT+E8pkHouFUNEe4VWUdc3JN
# DATA OhqeO1U61AMVCMLou4tBoX0hOXw9Ozi4wOEjAqPlFKSGP0fm8Oof8aBZFFTT3K/wRkPHUokwpRcaZnBEHctwJqyBmXTawZraFUXX
# DATA taSeyy+v3Gf+Akb9j8xgX/8v8PeXc1baQDpZXbZRNJRTpXUr8NSvKkTMVnNaXEXd1eav8X/CZcU7GSzrX7Bmhg/tJbgNjc2WoSy9
# DATA pwlRZubosk+xKdfkX7T32jz0W8m9AUhs/a4xgqIGuyAXOm5LmOxt4wzRc0ppmV7UwyzqDgajU9YB+hNXV1Opb/sH2idVXFfXDs4d
# DATA W77quzmR+hFtOPJWkIuCtLyAOxNlZfxHOm2/xNNVdvSUoIaeEC2n5aVgXV76IjS7U6w7widICaNCv9suREKnQ6OeqjN0Hl/WovM8
# DATA 79VYue+u6NWrV+9hj2ht4JzPOgOi9D25p4iX/FDZNqbHHdRYSHQbOy4a6orGE5cnaPApyfVq8IhCWYCOv3JSKId6UcMQlKIfVmC9
# DATA GKkieP0HqUK7T+G0v9OyoZEqpQ6F0kU/yM/DCJxMwL/9hkoGk4/UPnX/RLlQUSMJR24BBVWZwHIRgKhSVlTqH4JmImvF0VbgSjFh
# DATA Pea0GHGjAubJTxzvtmhwv1ORmhKJleatud+8TkqCWno4GB1yIgS++pR4wDCDXBB2ypuJizLO1jzG6coqATiWVLoUFzBx0yoxTrMG
# DATA eXBhUe33Iqb5Agvf3/0hCDMwdksdI89uzZWDKJdDLnIU5wgoFxBOvtkM3ux740TRKs0jnRRSYLJWkRHbHD+8lPjs2wyvnXaeVvsM
# DATA aYPoYvUZHXv6+8hF7qrbqkoqP7jFhkWqzkULK9/Qy6ZBVwG//D1rmyObxNI48yK5/gdcBZu2o37JSs1rLRnj/2HosH4W5GOXXuFR
# DATA 0Z1qxsFR/BTqgVI9noydHfosRCJR61dU5+dol9/2dlAOuW57SlnuT5xST0bmLeb26c+MOr0hc/HUiPQh7i5NkQLe69fNNKC0ZhHF
# DATA 2UmyP2wczhC1paT6Ii+tR93U/JnRV1g1MUHVsXz2CsKmbgMasndoCaCIsFdqk05U2FPeKIiKRN9nc7x3mRntnhVwo9l4Afe7tUv6
# DATA HDrZjH4f/n9rqzdvrPn531dv3lz9g//fN+T/tzfpDAs+lHCh5RxYwMgw/qeQGAfUJuQTuMGaYG+gUyg5j2ZTLku4IlAEfcY7g2Lx
# DATA 1G/d0fjszZO69Z9C5/WvaWe6eCS5SvU2GaDIzcgz7jN0Y0bLLPVHntGIElOO1Cx1/Gs2pL/dFHJ4kDkvyxAY5RQDq/Cw0y26Tbo0
# DATA kLUMGozAxgCpVkPllG3WqLxsZ0h66A89toFMYDx3W6Kn/wRogIpVAO6NqwOyZBeVV8lDTR5Y5jV00OhE1pNev/N0OALBuss6D5Cd
# DATA CXZmOkqK49Gp3ihE5GijkDQ7k55wABntGLF9w8dseaJX9WQ05t3pxCQKgCNNIef4su8yKgmOq37gb1rG/bPBmYb0y0qUOX82FtEq
# DATA oLfIn4n3yD+jIc9NdaJGxtkQ5ibvCXvw/8Bl4Z9RwxY0RCZAdFNx3dqiaX1UOiEFd2Rilt3+6GnCI0aIku1Aj3H9zXpdaR8z9lF0
# DATA q2B99le+2wVcx179znWuwD5rqFi4gU3bHQKwsL2G5UDovHz2JjPJ+9q4OWvGfbiemNgGwTm2JohdM+BjgjTvTBu77c2H2/c3aox0
# DATA PG3jO+MziwX/OFkdAVssh6ZHpzb5GkgL3rxHdLfN4dciO+Y/0y31pzCPcCXle+evyMfmt6hD+h3al3FZ4Br6a5jZ4E7+m9c/Zvs7
# DATA 3r5/yX6IZLD/9ev/kLpAkG2Za7mqymw7ThYpPkqbZj8iHCjHgjQThn9OSa8qP5Mf4vSsrVGCxudw10K1rswGPKArJsNNqKfw208C
# DATA Eu9X0+hSYUKLLhyBvnSK5LrhFOPBPYDsGepULFfZHJ6Qtrcm5eNQ2JJVAPfI0QjV6oroFELiAvmRGnIViLKfdh9sfeLuJ6071UV2
# DATA Nj4Ki+i39zd3Kt7ubt/z6i/VuC5OIHHbEVX6KW66X9lbkm3k1qaMOxJW9I+pl/2IT9V777GBo/TwXGBg/wD7nZU7P6Mh/SJ5/RdM
# DATA 1NAlt3pAcJzI+/ufxH9XTQR+BJSO7M2oQPoVevDCI3Z5q1kN3FoFAcJr5csE83doJ4/OeDw4a7vUjv/BuCy6yDvsVF1SqEizJG8I
# DATA yREj1CGNCrY0cPl9PscHdXy+3d65v7314HM4q/QLttfGvb3tHf1ga/vD7QcPtj8VMFX7EirnA4od0ekwbTpWxppz5q2jTppI3Skh
# DATA EQf1RD1h6nDg7PCQICuLl65ISJJVEROleJqpi9LcL9lLkFx9fi3uBrgrkACLrxOSXi5uyRCOWy2taFx7EdC72KzilDM2n3lrhqsm
# DATA gBEcqC326PfnYymKqwiVdwcgXTotSwyPvlKIv6Kl+UCBtt3v2SDuQXRBqFezdhMbFjkdMKte8p40I3U7M2mivbGNzpDcubwVFgwN
# DATA gWdWltYV0vexFaGupHU2T1QVzTilkommcEHJ9SfBIAuEg67JGBCANuIz4kh00VGwY5XTW2HCXq+gw7FuWSNZCqqGV0Hd8Myu3FlM
# DATA deY81ekCEs1/BAr5M5IAyXVQtY2fK4Ex3CWZLd+ZG4c/Rppn00kz02KHxWganJpgDnUIEZbgTTUbKqzXXqopUO5FILExRf9cRJ4D
# DATA oYyoxFdsjUiAMaEN4dfsQG3MJsRVyHX/H8nBkHwJSfSmWJJQZK5zD+voDCt/pYjSzHIXPdlPUV+wKw+1W6pgLreP4VqobnE6nhZJ
# DATA hct1LE9tKQxznwUyML2jh3DPRtwLuXfzR2RFa65wDhp+wkFHypMeLz7uTREqaGAXyf4I085drGhXvpnBLCgrNf4ew2X5dDTp6d9w
# DATA k5i/cn9n4in+zFaeuKYuYhxf4YqCOPDn7AHPDOJHxBF+k9BCgiAicUsoqr/+KzI5/XP5BVSDjBmVRa2GfadYPbVMdRke7gX8609n
# DATA OSK94p9Hk87TE5NGxQEXKlsKwStSOGlQQLxSFFYMBUi28+HzGqpkJXm3DVDzLD+Tp7rqWFRaZwqdx8i0Sfonte808xe4IvvJk+nB
# DATA O9l3cB+YUBuoUaJn8PW1VuPav0ptMorpsnNUctekVkYJQimq8dCjq/iCAeswSYAuzyGjSbuJ3Uca0tJbUVV2NOg8LVpUZYU9QerH
# DATA f1QmZJUImbKrvBM2IK8cqF34XCZ8PBm9OGP1N/fDOaT15Fl/2Gul3U6vd5YavYue29p37lyx0oo2lg8yd3K5Op7f2neCsmLhRF0j
# DATA ejSRPCqypqYhNT+B+3A0JLQ09eGSi4aFEsRsaJZhGFsHGZ4sgZ78TdspTPVK/UWO7VjzXSvhkIupJVsGZ41DH5/2h47Puzp0skNw
# DATA Uk6yP6k9Ka4R+v2EzLdPiney2v6f3Ia9WrudBdCRljcEj0eSGdI/cJZoAXjq+NF1wtzjv28c8I6LWZBAFCNuuGo5rA5tQBY/tznt
# DATA QwspBkES0KeC8R5CwEC2x3OmOyYB33IQFa1TJ32BztBtLn2ZciQqV4KP5G9V00tVU5gNxw2uQnyPIw6ysnvC30ccTobE32VCuQo6
# DATA by9Jj0ZVubHe1PN3tIdFgzYNNpAly/7Dc+9yS/Oo8NwoW3u4d+zsgoWjTZSdOp/z/AMyFbxdIof4OQkQv0BZgYSEr+ia+XN+8gVK
# DATA E78jX4UvQKL4W3j6G2I6kxxjJHKmILftSwxdZPASw6EapFDSb17/TVoORqfTbSKgTj2x1DKBnMYsSSuGjRIOCWDL6JP0kYTHImFi
# DATA 5Tq3UJCyPMjvEypHiZVpfRx1z65yH9o6IPRUrckKMotRLnCVZp6aoOaDBFT4V/n5l9iiE9Z4eYpZrfd47733yhsgIPZze0Wg9yqz
# DATA Zq+vIkD0egj1aNpzHVm1pfis6HuiMDHV0PA5wY6hfZwEybrJxmES4c3EB5JKsNSMH0pYLwGHVsmUIUSZrnOf/3JgXffNXiNtr+kQ
# DATA 3gjoA6X18GDFhKkwrhhNMnMwht30ZBcl+SiTCAk//cloSDdinlG4N0w5G3cRkYhKwhxknlDAg8/1xO8rAR6XhHzBLN2LInZymVEm
# DATA IbtH/vSrF6nlVkBLSVrOYFm5LyivYVdMVp4DN8RlMSnPOtoIzsHdF90ntRvJ2kCF1Ak1cr13bY58+a1k7zgHjltME7Xr8DR1ZtPj
# DATA 0aQPp67/PJfAw2F+ip26LeIsZxNiu9cYAVmno1GYc+NImaf6w7IukCZl0n9K+Kst93jRglhadB3Yx+tet+ia7wUSGT8yXurE/vLa
# DATA AQOmKiG4TKBmwVNL0dCi6mpUUnacN6J0xroLmJpeQjNNXrdzF5jQLH/5FrXJn9sd+WbfKX9ATulYrTqkaBOgXiFBF/xA/dDNg26h
# DATA j6ZykBhkDxjm92HXL1MQqtGQyGMSAAUqUB7B4fCCSU0l5gTVxb3dOlPY3FFal2RbqpeK4qCvFx5HmXQeDN3pZSA4xqTlGIapY5nl
# DATA pO76G4kxuYZF1VjF3yy9lhpXfAU22AdZaDIeDcQbjJ7BAiyTHXwm7oUOMKete1Fe8RHUw31JEK7UEvXkmqVrQdV4v0vGZ8FHcd+T
# DATA 4+6uIpNU4MBrk0hnSH5tB3Aeq01vD7TKiNDwtHt/BRVX0G5KialcmTA6mRbM0sfgpxacgGpnX3n8Ho5Gg5qNFSd/86B3p7wKmnBI
# DATA wi0127hVSKgh4t1MVPP0WZPcOECeycf4R423kW3LU6HJ2prnfsCv/X0+kS409WDMgAsZcXFuyRrYSSSGIkDjT4PVqagr7w3Z1h/6
# DATA YqAnzRDvD04WygBGzln4EyEJy9J24+xkkIb9q1VUQGkfG9MXeBjYCE3jJkdZv0QW5Jyt8HCIjCOw1uJ0ar1Bji4qocpeadNc5X0d
# DATA 3VHaJznwSvUArekko9q/kanI7/6QQELtR+ysBpxikp92BgP7lqmVeEZ6YU+mmnpjcvKdjSk8z65KcwY8I8hDapwJ1Skkt06lCr7S
# DATA WlxD/X/CfetXaCF//Vdi5/mFc6/SdybdFt7KSG8HpVCV52IroHGeb1gYB/83xqfETLMj6pNBNNJ1ylVlPtEqeNSYIrlVkgvR7sFo
# DATA 1jsadAimMX3axXOdLegj83NGLyJlJgLkaNSr35It7GfJ3oPdkkHB/h9NeloTLSadBaxGRgOvdtrCU2K+0DOCkPPFNO+QYQIF/V5n
# DATA AF++2Qz8iB0sUIX7Z3jpxlu5P37lPaK75NoNsM+78O6hcjPX/czi9jIeJI5+wQEuNj68/n8h6uqvqkb3RaiS/unrv/RHTSp7OvvW
# DATA icafNU0n9NLyD/9iG5mjR5xQ6+bNG8LTXkw6Z9FGbOLDwqX9e05Tm1xYWvu2aW7eWpA508w8vcBAnJfuBLDZpTPuUwsovJjZqpsx
# DATA nZMh6cb85fuvbEp4/TfJ+qPNurNYCDshOBQ/TT6DmgPXBYM8Ia4LsoDFcWfC2tM51lpx1ohZXokQO/JMxFiGtbLFkGqySlk5Xyla
# DATA ymeofnklbluljQRuqAkNLLAxG4HMDKBJvmEsn4wGOBk1bbFyjFJm9My0BK/KmKYWsHprD8LoVC55vvLGdGZNgF3p4wkBhe+nMPb9
# DATA 1YOL9SVozZ5lXKv7PMywLllJttvh8ZCSmes1CZPpMuOKOakaoEXceIHcadkPvzhwJqO6U5qnzD+D/8ngvcSVspWW20by6h+Iqv4V
# DATA +Zj8FM2Dv6DiHCzHZnFlVUS8wK/oU34uXOmn8vBXGkCHp8STp+Ah6SvxJS9TqmbBCGEtPRuuQKI5r8OTY4F24RT9vxRb9+f21LAH
# DATA FqHlGJdEtoJapOiw0302G1v+C/yAXSjkxC07MIlzMvry95I4WuWGRo8sO4m0UYHSrYkkdPZzJJhWpRUgKta0xZcUpg6ewH/RyZG3
# DATA f9PI1SVp1s8pyReKSvonX4aacH2FH+NjBFhtwh8suRMmHg9EusU/snMLwbVC+nXZV1TEslMhMCh52/Brn6tXc2vPkcIRerKAb7Ji
# DATA 29gL4T7vtGwJF8rrdk4V/aPYGK60vLq94C+6muHLD2UOU88sENZpXZDdqnlZ8qMjYEeoaWyJ64lDQa/EqaAkmwj5K43ype60w8LU
# DATA zkyjqe5spw8FrGBpW1wVC2xBr4SFjuZpW6CsmJtJrV51F76HxVj779lm9gXlQnQWUU2XnspMMKOlchVSELap0q68wDK0B5fZvlsN
# DATA ecujmScAcr0ijZdq7M0G06gS9aRtHaajSV4c11TQqe593Zdn6hVWAX+tdEg3u1S1mSa13Iu1mu54lTQ63Py625HXFqoQgQov3kPz
# DATA JVpVGd65P2wU+VTyAdRSySTB2jwX+IJs+og+QR8349nf6SWfIH6WZp7Zh0o4Zh/+RicFRD8XdoxJdXMOCw3Sb9MeWXnemawM+ocG
# DATA AXYFmGq6uKvy/60vV5phMnTrT9gT9WccHqLj1LXPqa+xgEs6SBr/xb69sWDxC4ptt2WWL5QTEvz3P9iAUTTHSj/3MkVlDBKZwz6l
# DATA b0glNR9zJHMm4bR38wkmCIQyMv/N0qkhVtjptTHzuRLCLWA1VCYP+j/Ie229XfZlE1QvaLUd1hsMsxbaAFaavxVFdWVDOmMO9svq
# DATA gT3cyHY6r+5SZHtXjRGRWKy9eWBlYUT/YWuinIrDCdVDd89LyW4G2uUiguOdV5o04BPyQCM30GQbT229g2RedRCE/51K/kiXS/Ny
# DATA nyskvA9ZQHWhInZgl5Qq4B7gBJgt6Av+X3wfC4qF+EtSBX6FLpvqCvCrSqdxOdK32cPit4J9+ROW6NkvsGSuneRaL87MKZhHv/c1
# DATA FT2IVrF/nYFFHEuAnrfM205t5dMRmVkHVj2+RrLOnpNRibmEzFYWtKnhNJRUSm/s/XRXeuBuccdS8pAGa4D1ra1+P0d1KaeXr9zv
# DATA ovTRH0qzWeAHxbh51Es+CxeKvdGuwKRM/omzV/D2hyxAfEjj28vHP3JWTvple29Bj63jIrnktHAGUxq+LbdHiABNhdcpzoAEaDem
# DATA xa7Ll0R6vbz3CDcofYd8wCvB1ivYWK4QiqX351gE64kltfSPLizAlazaju1WJdAwngOWAlv+X1mV7N3fCbSSYidDrcBXi7DuLwVN
# DATA 14W1YV3fzynODzHQf2v0y5GRxwbsv1FCAH3umPKxpFhqzQp6e4NrUwZCS8L0XlA9wf3EC7ILHW0vYnelpj0c99LuvbkRlqR42dL0
# DATA l7mXqINpC041dkJtoIV1zk3FulBZJn70SdLxr4FC19xgavFlc+0plnogc0GmnWYCy+UiW0LfpuWaX61TuIRKwXH5s1t0PRP1SjiZ
# DATA cQI3I/WtkmDUFY6WSwE+kRbIGVg2zx0wSRasqZ5om0972h1LNOAFYiD/cwxJFCjTFrbre4T+1LsU3EYyI1FvQope/72Oa0DjglNc
# DATA ay+/IFZmKyyVFtN3U5XsQKQ4/ZKEqz93A6SM5kfbvmgnV5tb8AtVYnfjwYe7exvrD9of7+092m0/2t7ZW0QKPNJWl+RlVV3nRvH7
# DATA S0E4t9S+2mL6a+LdP1WkmUg6VZLsqpEBM/DDpFygNZl4tAFp7t+w5kuFNsT2ljH6L6paMwTApb3SihWWMPdg1VlVavqQLq6VkS74
# DATA /me6IdtXnv3ReqGES74ucf0OmzMsHsh17DtWECTkjkHB8U19mX64s721197Yut++v/1wfXMLr5i29cga+aP1rY0Hpph6Y4RetG9w
# DATA onQrPgseepPIrqoYZIV5dastRF5KemzBY9Vq0KExRSwuPm2kXl5pLWq6cecMZPjHH7QfPf7gweY9NRWqIQoPCIOPXKjEKifc/SF7
# DATA a+l52XdVnaTgGZIilgT+087zfDkC/ab9eJc0OFZkr0Y2jmUTi+4bKahSzdlsrcV4CjYvbNmWY8923dKW5IWIZiUXD4ag6RIT1aSa
# DATA pC65CJ4RqhJtCgj4uBZprm6RH6dn4S3AuSaU3gUuLLyqBkenw7znNBhzZrRvIu4X9fgmzOqOfvogs7bZnBjnSxOI2PE+WLoEDfgm
# DATA D+HLCK1oVlCKc3epZZsFBOqhQlkqXfh4aXSJLznbtHZs4DNouVb8dXPpzduYv1BfB99wBQDdflknxeFRTJ0H+2RRpV8ZbSX+PuaX
# DATA KaWWguu/IpbsXK56QDECEoxgBabf1x4aFin28D2ZQVmxCVLnuc7OCfuv17YovvZ8KDuhLLboL7getqu3Ett8ygpwfYHkMthB8umr
# DATA Foo6s+ko9QMD3tzCaNdb6qNoJ3ORYZmC2ibt+SlSxWpsi/grkta31AlLGm6pHl/a9S1wbfzCTZn3i9sleRh02Jx3eUqNO4HarSSl
# DATA tui/lqWv5RhOgBGI0y3/Q7ItWgBbvj0wxLPOJ5j9HWiqbPJWzaF39mHI5mxbTR4qm9m19lXRSusS5lhKZQ0hyYy/gnOqSl3D7Goe
# DATA ceJHMcSFPYRdeE9V2QoaIc9mUtu0pKOepxg1XT0GO3CdqFvZpBA19CcmRqozr0LVR3ZAuHZNPvXIFs2E7bRmBybUUsy82D1Gw+o4
# DATA P8EzNZ70nwOBo59ZqQd9xIoHfzku2Qv7tvnOd+xw0y6DTYnhk/AnIWSHrkgCPvXvqrhPXZJt+B2jySsRB6QcqRQJ7mF6Jm2X8uuM
# DATA g7HIp9lTUnK4b1sPyb2YCoZkxSeXlBHmVXQ5caFs9mL3zDJBwF7GAxO6L72sDnYwX/rX0QXGeqW1QP8jEencqvEh5Qeuella9XBW
# DATA IoHqz0g74Xm7WE2oH9lSPEdAXObmil2pW/XpcmL3XAWmMqjHhPP5i1Epun8reUDYEQyaOisksT1jBqVFMp4dwoiSxzsPEkbm43w9
# DATA AgHBSEgww5O8KBqL6Xw4tAcTSU7yAeeBGQoJkM3LHoGl8a3y2RxgqtIsG2WmDKnWw9Ee9sbAW2z6aO8IVRdZUpWJYuPh1vqn69/d
# DATA aLP2CaaO/ZdjWh1aFtVI5mDvAGVYcERlW11GRHBF+u8LO7PJl9X+bGGhA88CtNCRilSDl9LYlDZdTCU1hz5F9fMJI9/gbXZBXLEY
# DATA qJhmebrSEnyxKIHVH4X0J07LzQcHIb/2aiNGgu5+GuBBYgFNx76F2TsoBtbE7BYEY3Kc9ycmslqEYobqeDEVSBzg3GdCB0zwtq4H
# DATA LXvsZowWN/14WWPtOuGJlAeaoxOz2DyroZ5OgCaY0F3Pac9OzsZxt158sh1sb8cpzw3N5bQPEn/l9EUPMqWriODd4d9OpGCsmEYG
# DATA 4yQSgsqdF7I/1PQ7oJQLrKrwTnus5J6uVpOjHbRSjjOywpnbnJIQa3+X+eAJ8Uhf35CtbJQ6TJ1F/rg1lCRZpb+xdHSZi7AjlmMS
# DATA vGlCBGc4TMoV76MegGgkfYs42wt4qvEWLm8PYtmsihhZlg0XxIaj3/lYR21382U4pJPcDvDu5eNC/zic9Qc9iYuH6wWpVdADogL0
# DATA 6FptP13uCRSlTBN7/XKV5G5HOtBrnHbLRez1JijgtmWzFZXemIl3emdVAdkqobd4cyuH+hqp1pshBqqBrG9AN2r7iB2fv8i7s2nn
# DATA cEBx9ZtpFD4eXQwZP4B2lm6pMYadl1EiabUOpPdfHrM2nAgUdgapBKYbogCGOsHjj2bT1o3VVVEgczoMq4O7+s8NN+/FRZySbLcU
# DATA dkqyo1+TV79iY+ayikx7/eOo15uJnf1SwQ4xNrX40/0TqVnQ8+7XcBAJG58uc0KXQNpDsmWDQUv0Rjm4I9Mkjq044FsyHolBzvOM
# DATA dea9ZayW78sSepFF8XWlPpWl3oQNrKPw4X4W2U2RaAOD27owk1zQgmEzPisOXQJKyD//zdng5Vjb5IS3OLAZmxClrk3EpgqDHqXF
# DATA onH4nOIDHhEH5DkQxPLdiob3oNRKRYOnXKXhjUD521xVcUOpQirNHO2LhYTjQr4EFwbtrW6M5lxBBCdLhiFARgbft4igo3C9jdmQ
# DATA vPRO+gVem9qjZ151oRuVKzxwNXULDUsAsLxOGGCsuurfCcM2c86pCLK1dXBsd8HMYF2brs6VQNzwLXO+W+6JjohH7DPA4pCQfdiF
# DATA bVLSLk5YglZpxMiO5jRpxbw4J015aJawN2mPvcoyrWybRweiQoAjT1EkOZ1CtwkbolwGYKk8Be3hWX5mAz9fkBYbNGEr3k3P4yKQ
# DATA DRJDqdTyKnTil+RihFzn3zuq+a//tJqLfAAnJwfUhq1z0eWkQLUqUzVwpeWThUU924MUJA60OYWu/mQeuHkjsfOwK+8u8RXD5BPa
# DATA V9Uxi1z6wDiy10Voiwu2TV0QaxvpA9mG5BFSP+GaGBgaqLBtjzt9xSID6wuxOfOwzhBpXNiBfJpnQfD0PSzRmbw+JSnMypfd5CwT
# DATA mYozKPlhKBKtOEz2fYsEyOne9b/BvjG1LJLRVOz9U9Ewv1RT3vRWoJ7YcyABRcThrcdZw4regC9gTu2SiAxslzgPbhKLH3aV5ZXv
# DATA 7hrVLjLLzma1GtH3/ihTVL0imaqupTyTj8RhCFnJtUehM15RF+o4AQjFpqj4J2KREv6oaxHcOa4pCKfO5kyNkb/YsGfLXXXXwH/R
# DATA qt6sDi2NuvUEWhvXV9wRNw8EwtQWB8ub9ilarCRX78mZwYgrBsGvUA7m/w98lSCL25N8kAPh9ZhVbHBK66KMkI4M7wJyNV1GH+1u
# DATA 5oN4nUdBFUX7qY9oSGaaZVCIouOMoYmUAlmyB7H1oQMr4n6mze/l2Ihckz9SrfDyJtYvF62Wc8CRAt3uZ4nFsmxudC3kOSE/LjFV
# DATA 7qdvNlmqrrc2XfPPWZW4XQaiuKA2MiJf6MiPlvJgbkZvywLAiJFmdANWd2JH/UZJqMiIQPpfqs7+w07Ui2mOlX54JZ92V6jUiokY
# DATA oTKdXmc8FchLL5Ykfj9cUNtQmp7NUYbqHG2SZYN+1Cz2ZAfza9lJpKvsbc0jqxdcZQMWm6YOlHfkBhqsd6gJSrN5EBNKVxQEvC3O
# DATA NhbVLQUMzUhFWtrzSW5ULoqJPJZX/YKaq6Cm9qBzNppRzJbDyUNes+CBDPhNKWuPXkhwWZYWWwoRyz+A7zfoTyDF1pXVUVW6N1md
# DATA VUnT8oXSKr0hyp5O51eGaWOOXjOKU+stSAyi00O+0cg4AXhWtpBL0dvBpSK9oNczuJs8VJeSRRwz2dewLmA+Dztj+w4yDwY008kN
# DATA Odc1KfaZnDQX0QfJdVEv24HnExnTFzl61Ga4pTsgaBI1Np2xL3xZhfLbsLgrmsWpSP5oV5zUJF6dKm9VfIy8pFY2ISeoxuUO8KCW
# DATA rnTG/RXE+15hNNqUbeHYBu+LFYWbNUaUE/Zrt/IHN8jY1ea3Ne8d8b2PYcYH8O6lwrbu5Z2egLLT1J6MYCJGw363hgrzteuMUHR6
# DATA jGDkQYE7+vNmecZ3zndJXeKEfuSlpSw/71LqS2BXMHOxBOtWdKa/Mq7wpv0bSoRta9UCZwOY4PhHh6PemQtArXpKmrAa5qOVtLQ4
# DATA W+WQ5166AKzXwsSIvOW9p1rDw1tVet+UlF3bLx6M4Piso4MRGnbqFBdcAZHOuhejpiFtGyrJyLL1U51Iip2HVTrcH2OK3d8yuAuG
# DATA cP+OYiZ/gZq4iGDvrYHwIDsvdgPtcFVqIgbJZ0AQEH0neZh4jVyrgDFCqQTTaKVF8vjx5v2GLxdK9mHytwI6xO13JfTn5urNrIos
# DATA LL754oOube/SMOvWlNfdqYBh2ImwjU24MKEsdCSLQZ6Pa9eFUcZVpxysKfGsv/VC8jlyXylLZTV/9Oqf4O+/f/WVmEIRapVRemKZ
# DATA oMOg2V/rZCwq/wSbLd/A/HnFknPm69f/d4M48IvXf42hv366GBxdGtHRhpyuXO7S1thvTPDqF2OExah1Jk8Lk+QOfyF9lZTnLaWj
# DATA Tj3VM33WYHsU/enofOkJaiVNSFCkYtXLNNJxXX11FXraHGsPb5AFq0DDzzIzc8tsbaxhVjU8c4QuqdP9TArioFCK/m6sT57OcPs8
# DATA ojc1S75ttdu9UbfdzqwvG+gZ2JFPaqnuWYoODiP0+2jtK8uQNgypTA229V6Z7q3RUI7po5EGhIs1CDdFxHusE9h46xGn2QROD2Jc
# DATA zzYvxr81korTXSctZj0m1FZ3CSSwZS11mnoXjZ2prhwvh8sn3DNTdxmo9AJ1kW9KdrusjCAyS7Gq2uCuri6yKSa0pT2T8gV8Ckvh
# DATA 2e9UqNfTfLlP4rmB5MXdmnqGBbEaOLkHo91AodIEPeDuJ49cKkv/YOmiljkUYzhy8Tdr3kFDkqu2MfJDJhmVEPXSZM5k2JkeF3Se
# DATA oKkioPPSXmLt04QbqSB2qpM2Jmgf/WEljwB9wndMdwzymxdBfsjVU36ZKDF5oNFG7N8c4ky/bTDvMKkAJcH25j4rJ3UchqbIh00y
# DATA bFJikQ87KwOrtI66w+nAYWGOTdijt6WZuEljRC5gnJSulgLHhq5kkpT73s7G+p5Kwb1z/9MdPx13nZOBmWb4blA0jnrUgJ0XOj1N
# DATA 6WqALbgCEI2mcYQvavifujx5sH3vk/bGZ67Y6XLLSDgo7xKS8Huzk3FhE/65m0apKOpJPizQE7tTdPv9lvhTojlqOG1dz5ABwcK2
# DATA yXWu3ab92m7jfmu3U+OHWvSfDmcntOD4Z2fQ2N38aG9j52E9Mb8/fvzI9tLi5/xPjSvQWSivteGaT659/WlNXU4cQYc5oi2X1Gxx
# DATA VMuon+RnLIpGpHIWv3bPgAqfbLzoTy17rQcFmHNlGofmnjiw0z6XljwxLlNhc6/+wYiq+jKi5dbAZSLqvjfHZY+AqWwgFIGFwTDK
# DATA 3736klAm/+gP/7vg/046kx8cAt0Yn319bazC/27dvEn/wv+8f2/cuPneLfVMnr/33q1bf5SsfhMTMEN3YWjyf9L1/9aVlVkxWTns
# DATA D1fy4fNkfAZ8dHhj6erVqzt5pwfnnbYH3NERFohgPsiZm27uRTI9noxmT49jAVRQvgG1LAmPU3K8+o12JaQySLF6U/UUru50f5af
# DATA cI07hgu3+olcQP09KpbI2QQvYlBEsVKUtFWRiW4MqKz6E9tUf9vXee+Z01dXU6efzvo97oMQTNUHulgClYfbMjCW7gAGlGh7Kt9+
# DATA 9dVSX3dg0HIP12nAxRACUsPJGBMr9Xvwws55xK4nJABIiJFxVl+y3Tur85lTXC3woWLa6w8b/aIznZ7VQgc5dwTpQ3YCTazgJqh2
# DATA 0kcXdZalR0NK79ZhvPIT9X0zcSVh6ZIsfUP+rfGwiUfxyJnT9Ifj2VS91NO7NdrJWUXuq1VRsaLeiXZVhsaxKPymLcVreF+hmxpI
# DATA LWM0d6AQeVI8hemH4wBbvo7JHaGNufODDev64Q80Xee923hw6LgccagR6bcwvMsMZn3cNz1st/vD/rTdlp6xcnb0DDZC6qC2GGUz
# DATA X5d1rB321XHulvzuykHyJWu9NYjCuVarmeA8tL25Ke/dhPecFZ7/VFnhox6D3hw9hmcdMwckb45mU+sMwHzrulXNaXw8rZaCuCCz
# DATA hem9Huja9fcaq/D/1nCwlEEcy+CPZnMtPV+kxzv5yWgqtK5QN3qOTuCl7SScmnx39+NkOhviyPAwYInUDi8aHDVoLekvWlBeQZ3V
# DATA fQXldnrhfiX7kFzfPlv+cDQ57Ux6eW/50WSE3oaJWU77LfyF78wMnPPcmaQuC0yQpAs4dzu0kLHDOqAobpvzZx87DVFB6hJUnIsn
# DATA MKZ/VFK7OJ87UWKUMMqaF3TQHFO4pxW2uSJ+TNeu2fN47iAN68Vw94KU3U/XOdnrDyRKHhWMH+RwfZ0QTTOf+zmlfUdbMlyU5iKV
# DATA j2r+gRZfX/yY6CJOC6+JdT+it1lDymbxcdzjJOTLewKn7E7Ui+XT01PKubmsW2U8c9NiOLOOqR54SA4UGrfVBCMmazcs9BY8qR9t
# DATA 7Ik1dS1bwEUWNkq4w3as3YPzg1Y72jo4gS38jybbLU2+HTiU0AZCV15rX/PVmhiCsondnGcUc7PduyapG9eVQcqyS5WZpRD7WSrK
# DATA kruJ/+08a5FPvFCEU73BHMRwEZ08zUs8vIQtO8lduScx/+ELGYm0AxlLEFHrTpWVMMRhddGB9P7yakYad/P6+/Xk3dXr+J8b+J+b
# DATA 51RMbdg7yfV407YpB2iI+iArXf0gan3ewtBmTo46/UHeaxLHSJTnrBlEZgeuRRaiFrVR1ZM93rwxi1XF5P3eZwU+GeaksZWJuY1m
# DATA Q3SYOIGi3eTR9u4e7gpyNfQj+rBzcLs7GXN8kTHGhLnaaxRJfwQbfeokdMyL2QAPcW/aUDcWwuXzqq5jAXz2A2i9MZt2Y6qs0sr6
# DATA xYgTHHNlDYnzr6XfQ9b7zupqc3XVizbguhrTH6AlIh6zpZuTsqpW/qYV7bCcL/miU6gSNb90w/Q5M/2VrkKnv2fZFYfP8wnIoQU6
# DATA Dxd/Ouv0UKYbTTuc/BWhQjr9IdsdtE8x3vwcFi+5XbEWtqArcdSCmpC7zARmdTYYEDh9bZLury9/r7P8g9Xl99vLBy9v1G/cOodv
# DATA vIjeUvmURd7eKGdmfdSfkvTeMzj/Cc+DtzEnOXxIkUZWzuf2SWdMAgrfiVBAWb+3t/ndDTIzwM0L7k7oNJTe39xd/+DBxn2Sw/on
# DATA cJ+kxw82H27u8dP8xRhtSfh047NHmzv8dDRsH3P2MFOFzudl5k7cV3TyDNO7uTMyfDYcnQ6VXiBRNS0xLMcJojNCOz1KnM6LLq5Z
# DATA wI3bVIAx2FazulcCP2tPJ52jo35XlbGXdTW50+Im8I/3V1ffW3v//evv3nzv5ur776+pWwuVoh5ECs0b3eaQXF4T6QXs3RneYAu9
# DATA iOhc/PSMZLPIyNq4e6dtVYwHkQ5H/DzNGrPxGGRhgw+m6tM3lK3t9s7GLlBfWMv765/jP59ubHyC/z7c3tr7GP/4fGN9x76slC1U
# DATA Aa2NJuigTc0nplvsM9SZ4KEj9ICDoEfIBagh23SrR2/6eVvXo9D86bPkMO+OEJpAF7SPgUCz847bx5ncV1vy4MDereYxdUjvbmOg
# DATA 8Bvf3mp/vP3gPtZ/ViTqDNwmq99zPq7I13qi1dY3OIRFz08NHTEEii3qmkZxTlZcbRtX5Hv5ZAQMtDMsEoyRpQMrwCI2qWgkGy+O
# DATA O7OCvOa7XU67cgK/E24gkQPecC64uJnvtvxG9YGD2VzzfWdknmlPGQqjyMd5PKqKFkYXqnDa5maX+Zw59ye1Ra7Ye8TzN/OXbEfN
# DATA LU86Vmr2zW0Do5MczaYzWqoh2uSKhJxujV7Jvl7Htqqx4GG3K/bQ4wK9lDhpEwg0yQ9gcW+DvDyFaz138aRzlkCrQ+YFnQEhQCTF
# DATA GAV+RTs6T8kVdclhxS8N22qKp7Ta4irFvabt63iBNXIGnwd+lXLeGUOD5LGyxlwHYre8dn35xtre9RvNd9+H//teAKiRSk8f4Gp+
# DATA gDGj0J6QcOfdriIcTT2x6DFBLGwT6eOwM9hFvk7ASCiuUtZMdOqqEb/PsgDyK7XMeOh/rUcCpFBQOtMY52Ltc6/dmaaBmLav3q4z
# DATA oLQ/d9a3Vi6/PgGomBbkWWpnC5pZxLSF7vE1KZUly7CmzwcYDkqzNvo+ewgUx53e6BTDRQtrGKaai5DvMWp2uqNB0zoLInKR1lXg
# DATA iVj7bDkzqO9A6qLkQnUVcIxBmDXTa/ZyoJ+PYeFQ71SzhqI0fWaAj9QTKmkP1SteFKaoCzGh+qZYn8ynH8zi3ReUwltK76ta2OeP
# DATA R5n5mUMiYZbVGm3dN6OGdFWOVm4+M2tuC6qn7mnga0jmopljH79Nsg3c9rkE/rpxfZE+P1J91fpYR1S1xVSJ5oE/SVSd5JKK0SWd
# DATA cpR4iHiKAlNBsFTxnm2NknAL25pdO3+QJfU7MDjlWm0jy1pOUG14r4hH1iDsTkudqjAB4c/95bUDf59UXhvWbtVv3cR7AzSXLbIw
# DATA dtA1q3GVvq+TFMdoJsIdwTrjQf600z2LeMrKBIbLk1IVtO8oUnR2GF7f6pqzaf86ytYlNzG0zQx7eU9G863knl6aBIQi2CxTUlEq
# DATA r7Ukfw5jOD3Ouf4T0twQB+4gIha6RKEEIxdyuj8yJerngx5Jmc6VzRyckKy4lIOoqRqt4Zf1GAMr41wHmigKHjf3yiFJ8kbNC1sR
# DATA 1DZDn0uUatRbAgf379s0+XRp1UjXUfa9TllkrtgcStdrFwnMdqZumJz+0yGxo5cFzCzvBFe1UTi5SAv2YSH8Mn14okycoErP7Q2F
# DATA HM/0MPrRAREt1S0ThKTITxsbrXXGfefqrcgkPFda3RppnzDKEKMtyMy8cni2rPYOxWY4NAFFMh001jnK0TBmzAQ26osxfdoO+dpK
# DATA aivkLXwMHgosC+zBNvMYHoeVXPcQj5aKtylIz0zyItp3yLKDKbjZloFzaXj06OioyC01+Wo9WWMvCLdShTY2d66+wzW2lOaQfxK6
# DATA 0h+TcKffcPUuYyMZN44ARK8YQnQ/pV9ulkbnBW1u+iIMiMCCRoVDED2Y82IxqkrTL84HCpMVLnNkiKYVus3aQPWwkxCUYQL37v6o
# DATA l3rxhOhiLFis+9KbgzA+NVQ5ZQwg55uJyvt9f8bGklxEMW6aQhoLAnXDPui8kV4wZj5EX9JarB/ZbZ4LdXfBH5mfSZVKUDw1LYnb
# DATA 50MQip/5rNCZEOymVc3dWC1l6hTlAqmGzWtkOL9V75Wge/FKN6gKuYOi0jtH45ToNMil38EbF/+mZW5ZYRm8lME11WmVjdvkPpw7
# DATA FIOKKJC42dBz7KcgPfYJnU3Hs2lZPssyezJ7w+gukzYA1+AQbclQz+EIvWmwtrQkUbnTONC10eC5MvzpsgKuwZjJhcD7kcO3QvGq
# DATA Jz7yRv/I+t4eFDkaD89q1lvgBVh/tohKFcYFN/gE7QRneJFxJkBF0BWN7jF0qGYRWatrsp1a6CvB4+cnbe3tYEu+VjGHI6H93XK3
# DATA YdTde49399rrjzbbe9ufbGwhcd1RiVvJB4rNw4lOyKhUxC2nqofrO9/7YH2r/Xh3Y2dr/SGpX5TOtNMD4Qlq0C49VjJKLcbHq3u0
# DATA vrv76fbOfbs69Qn2yZoc7VQgPzXLQAlN8wzqywoV1cdC1BPqT/tO19StnYtVnvgrygQYx97mipgv0NW/oCBiowCLMq6+iBLL/Ani
# DATA ehj2vJ/2PUnDvozgNjTyT6ulHLz5izZVaAQfrj+brwbmz7m8uVHRecF6enaWX8P0YayumKDu3dYmpv4R620X/R9YKHN1tlQWIizs
# DATA G5FVsSlqoyKSc9w5Q0Nt3VbtutaXyOTIQ6PvVK7T6k4Gdwu8lvlWXw4VcVeXZTzrQV31yZL9DwI0aV2ZLX8pDDp1aVGFdJXZwrzX
# DATA ogQ0lYyBxpb+Xv/oKCfMM74R3KZGRzBnyEtA4vW4MfnY6+T10hU6FjL3qZp8eKj+tGNrmtHhWqDdyo7rDsONQ1T+3vUEHThKXb+p
# DATA OtpUpsveAfcFCgxhyDuUTyqZ5yju9lDpHpUNRUg0T2t6XsqgbRhpw5b5RKTce5w0+gOe0EalHK1Nf+eeK6Ue2pWORFBoJi+NkHGO
# DATA 0mGndwYP4QZLAaaz/atqQa5ytqeZgpjA4kq3y7k6uiCe8KdzPkNFHbDtaSHNc/ez89TuIilvyCtQyAbnBoEqmtrwbxL5aJ7Mdc2j
# DATA YY8mOfTg6fFU281tjgj3dRaeG8kOWT4SswxuFE9vctYGoccPyEjvw+rBcx0VyIZ5JoPh0XHj/HWEzRkQVhwzO3Wm92zXYjLmT4/h
# DATA kGDXvkM7PYEPkM2RfeEMFdZ+t+7hBh2UjxcDyqzOiPSBinnRDqMK+4CUorLg6gFPI/0yuXEIJkPW3b6oETFAGygnWRIycXBbmbEj
# DATA ZLGcrhvYx2paa1xqI5CO0UtdqbuVJ0GVCA98WA1FDqoRWubuzXhr30rWjW8S2ldA/h2MgN2KjinRwCzsgU6OxAhaMuz2ERObQMOT
# DATA QxBQe4MzvgM2og058dlvPsXxaVbXXsW95HUV8yo/yvdkvKzNxtjnPu7vSY7nb6zP+XRk5iMa3I9bXVtBTPr1cEycZHPxrquqzZmp
# DATA rDzmMjefdavbPrAhYCt62ER2FL92sKZie6+ESaoByBk/iLJLkYUj7NHi3hEGJ8pQYXHcVCk33P14/fq7t3YfP9wlvxbO8yVhEI3i
# DATA uAMva2MP5vU4f9HrP8XjSWqehJjHmJNEwu8nw5TNQSQBkz7eurk9HYwOa+k1If1Z5vJQpsg94WIyTVdlC109QFZnc0a7kH7OxZRb
# DATA m1OGH2IBw3X8tZjL6DoT0lmz+et2Yk036ZUKanoGj9H6LqKX8CmQ/PiYjnp0qNJoKPqlotDDmGaSh9ChNvVDwW9HiltkJ/pNSSvu
# DATA VWqhllhzsGgDdHVZxquLCm4nzzmYtA5Me2sNbuixRkhKC8PDbd8vpTs0lVmvy7oD4skyg7PF4rpjPTkjM0FpFHj4gboJLctNqOpr
# DATA FdUdDejGnbZGWnL3DoiP3l1dteQHFZxtJruZrP23H/1v76IfIN83tU0xcqfTeVskqnZudOu8oNML3kWsyFRyH/43u9tb9wmLuvSq
# DATA wgTncjcO/VQTGcphwVIlyZeot2EvvYZl5rIIADUP0jDCnEIVLQmHgmaz8kDatX8J8aZ+npBvPv7zvdWb79104z/X1tZuvvuH+M/f
# DATA b/zn9ukwGQ1BmJ4SolMvT57OOpNeQvaK28mzPB9TlBMeMOAhBKlAfilnxgfqORxILB6NBKUbnuTYskI45QnDMui4TDiKw5H60R9L
# DATA Br43jww9HuQvzI/ZtD/Qv6YdHetpEt7oONL8ZIykYmlpD10ME5XzEPXEjH1Hs5Uu7Wxv7ylNPSOn6nLLBKOnsUmypfsbH64/frDX
# DATA 3v50a2OnLV+mK6Px1HyULj3e2vRqLIgo9eTfsgYaCgYrW7q3vbW3s/2g/WhnG5EE3dpmR6crdrq7Rs+vEZdoMsIe727ubVy2loIF
# DATA 9nsPNje29i7dlUGfQwIfrn/WxgraH3y+t7GLTpEmUEa/xOcgQtMUtvc2PqP5TdP9x8P+9GDpviXNGaU/bX3RZtGaLq3jlbQ1zKen
# DATA o8kzlA8a4hHUw/QAEzXPSx+QY1brBGSZPhmwpdzSviQbPFhCntmCCyPmyVvaeJF3d9HtsKXPpJzHpGrjrFCvgHYrWNkldqmkbiKn
# DATA aoHMs7S/yaC4B0ufdpDXfXAW6RjMhVrSjQ83P8PZ2TczsYUzQbGOB08wc+0AM3WoR8BMD3FFnwxtoZjxIno8iboEnqCilaqlX3/0
# DATA CFvyGrpHK1ukZoNIl47S/Zfmy3O3L7wfkr17j+IdkXhcKcZmC9MhY+S7hqKTmw2LosocyFR2jnCzdfF3JHtICBpSM6mi2xmjD2ub
# DATA ZW5+WJEMlVun/9rJuNQtRXagE92iXU01jWz0x22nJOX76nentt3JhJTgzbr/YpATbM9qQvjp9KJftGnDdDvF1H08o4SidIPyb2s2
# DATA YOF6IsW6EvK7+Qjrgfkb5lPb1Sh1zK8oFHJbmc4gCEuLxkyoRAfQM9KnGii/Yz1d56Q/IFfg/vgWRTGmzZTN/ga5sz9O7TaP4CCw
# DATA Xb6PfXtJNP48eflyKaEE2CJb4m+6BKHUiGqq49FIyZ0gUo4m6EO1vLYK9xC04p7RfhtPb8NX/e7JmD/N4Tq0rKK/vj+Dx2O48UiR
# DATA 57eqC52fqx7hb+5Qv39Ed/+rg9FVaRGevuR5OE8K3BfJSxr9uXnfm4zGdn1HHDtcMkb1tnqUUBv8HxIVtXCcwJSmtjaZDXJljLMM
# DATA SniI0uHRlGNfOPyYPmDgtRwf0Hqo0+luY1VTg5eSAv8Ikb+s2iJ1K7I+9HfzDgM9KL1cZ8jeq5RON4G6uToF5NMZFnxRxHiRo7SX
# DATA kydEuK2eMN5wrON0BCUxPSp3aMr07U4NZ7lL/z2i/6ZCqKz2s/CLirKSmqkLl8XT/rA3Oq1hCKz8rb0F14ke9fSooZfsjdwdjNCB
# DATA n7wFYVT38gmIhkQwUI7EePJEyGXSncB1Opc0yjwvb7z8VDS6hJwt8g32wOX2gUVVYNq2RsnoFP32WJbuo1ma2DJqdIFPsN1ZcfYC
# DATA iF8fkd8QXqxhCDVIGJ0Jean+yZPimjn/8OPJS9TL0CTABRb4Bep1Gg9Bqtx8sLm1UZp4MDY1BU22N+kp7QzBDJw7Z6L2sHZQzGnS
# DATA iqR5PIbLPB3ZhFN+yESRjQVt6QojgmkJ2VGnBR+MRKUZathgn2WbvuailmH2gYR98SyKrwcLdJCpIL5ui4R3OzkadJ4WijXfBoL3
# DATA xAqE53phgXO8c8x8bsJ8YtodJz26Uvxr0xhTULuuLDzETFAoGJDP3pzFSnFrpN+m+MzzNH58ogtlNwqzdLkWZY7wz7V3T7gPitjY
# DATA UKwioogzEsLRaVcrcuiu8q6ypY2d/IiTu5MXleU/ddSr0+1tNOmQD5W6yTVOnuHtaYzK8RY1xd5SFJUKIlErbdBeXI5B0npIeUc9
# DATA g5CHdXsIedgaj5lFN/1Wuz3pDvJMOCV0IK8pY+BoCVZmcOacwFHBvvCS/E1/55lyoJgkeDQlVBJDRFCUbGiELyLYiZJDunWJe59Z
# DATA VjxWVq2Zcozoc555HdVpiuCvW+++e+Pdqg2gHBH4dmL5HUIP0S2KLvuN0+M+ENIUnrlBxPCgNEcrDzpwiVPPedsEryV2witCXnOR
# DATA r5GO1TL4pz2DMVwhkCe4oeXwa055Clr842R1tHr9etX8PB6it3Ty+MNPE2u9VL12dAY3FCZ6P8mnHcEqUYW4Gz75x6eN3fbm7s7G
# DATA RzX1leorjcZ+WDJg/7twjG8wTj7iX/d9lxxuOVrLTBkZ8/COyIka/elmpxBnenEGtOFg7bqXy7GsjpqKE3NN1G7YC3xTwCU1r/GE
# DATA kMyZ7q8uv3/wcq3+7vkKcKsnaG3hurJKCowzLj0hvPfZ8ERmh225RYyQItyXPude5ChzCa5RUWXxk7HJxztJKv3M/NwwNTjWjPac
# DATA Up5yld0otublXyNo/wJfkRndTHoc68dUa6UpNpx90bYkmpFWXYj4InjmTgfDzlWe/q9hBKWjiDsOeBtC9uRbWnMb0130nTofKF6d
# DATA 68RSikvyQK1BRfH8ZPQ8d8AuLsuhBFm2aYhBhV6Euk/+weQSQFGt+CgLDZZos+d3+Ou68v8mxj2O8Wv6aqzZtPE/4FoWYdtEQWWa
# DATA +LOQJf3L4cB6oA5X0rxCryfcidpqTaso/n9vTNp/R+zrLnKvC7Dv+CTNY6qWYRtYHOHhOIGeT3yOf4+beeIpluWpw+4f0VKIcaCG
# DATA fLKzfLS+/GGjuXLwTqYYf80w0Np3mnXzK/tO5nNUf1Wol3PnKJycSo7r7yRFHaix/bUDD2oI6ROLEOajKy2hLXjnZgpy0hkzjBJX
# DATA c/1ABdzW0bGIvvBO/+KjOcwHI/Ron46gI6PpMXnEk+LE9sIHmhszJAitNaiDcBXXvvkR8uswjmu1/QhjO7BmhsSvfUp2rpkdWiBT
# DATA E3ifTkfEC4dnqWZF8N/MAkIky419cOcyXxqG8CIZhZuCdQ539zitREyqeKCvjfHqcTvj0DsrLhPy+ALpZJ50FVZfMlVzpQ83vJqs
# DATA bPYNW58LsoYHp6S5dOEeeXOMRi+YufOLEiXR8+s7CErHdfErxAMLwrNIMllccl5wIc1mXCiPjtrunrgVmWWRwAZ5Zzgbt8eUzJNB
# DATA HpUPo3N28Z3OSW2nKuK4RlYgmZTehBXQaIg9iHU+06KCaR8phiQ9oq+aOM3T43MLfEOnTya0jWsTdE8uck6fJBJDkbHi5qAipofg
# DATA 3VqmtsbAY94yz5gicWs0/RCdMCJe1gGShmAEEb9/sPVJDdvRvH4OgQ6mQIQsmAXdz3MbMYNkLB2zaGaGTgfqzSZmMe0e6l6JsIHW
# DATA yODEOl3X4oYKH6qFrVHAgd0ljkBwKtFz8929z7Is3qxfhSND3d/ccec0XgmHRnsV1QJpzKkpoSTv/ICoFI5szX4qwpXrEZFlF15X
# DATA 4rz24sRWWI4rTq13VgnvlM8qR557HXIObHDAI3wgnvWEGpCcJttbDz73s5qY31sfYA4Shz5VnBsfa7QqGcrkMKbrlcOL39CpJc6C
# DATA /xmOalm1/F264tZRSKI7f9HdEYETW2xHeMTOAizWkneNo7MdaFuJ9sai2cLN37N3okas9XogC0VXix65mcJteXq0/G2DQSmbq3vc
# DATA H/Qmsmlk/1VyFsOSbQ4SimPSBQnaVM0YaD21dwo6PhNun9xggX87YDrIOyifNPKN4K2NCyyNZIgNp/2byiIrnFndg4mEi8GZs6xF
# DATA ZF31YBRHpZ413OR3wSTSF/Ys8ldy1T4aoYysLuaFMO9Im5NcR1rSb2exVQlfPABBxgd7JS2F4CqVWBYY/uMiRgXN/Y1ZwUmt4HaL
# DATA jJK12IZDH7/4hpMz5RBT8ghcYQicXEWUrN268e2bJmIfPwvEfZ+WYefGnf6koPTCRQzx1oJ5F9ycuoJJGVJcW7gtBUGHq1hgJ1qw
# DATA GGzl5azhFDLqa18Z9whRdxxMqgD1SMNM5m5iWHbFGh1iGoY2Db2Njiwt+tM54jaCDifDJhSdRXaFNQrfhwkeyaYg+z+L/jX8e9LG
# DATA DFZmv5K9XD+vapYF/QEMA3aiOE8VyfIyfc0JCAVN4ZQR+lFT7mw/OtRWJxpGMg52pYGWyJxJ9jb5kiVeOsYGKxM2tbhD/SMlEv4M
# DATA NmvqeGQpFQXVonIhHmQaaGja6R63BRrSGhGpZ3HNLzO/O1yd1F45w+HekXbJ2S6LG1vSfQYYO9g3QGOr9VvXz1O/29XbToatvvEW
# DATA /S0sOCtXuhS6ytWusKE/hT+kVd4TJBJhwBQWpuA36FqjOE5DaU7r7BwSxzU4VE1EtcfDvg4hCeJ+1VJJB1TMTq9p68AYv740LLlM
# DATA V2KVwlzaqDPnoqzfomc1dIcHVlXYwVOqE6yTWryDqkM15PNUPR2TG4TEgz/3m9cJYmk/9dz3DzvF8ZOh+O4ky/nsyZAAfBxaihuR
# DATA q0EVHcGconyCKKJ5N0n1ZtVlcFxcAjUDWSSFI48lOrEYt4u3mpaub//dpoLfczYEgYeQRQKd8kV5KJ+bquEV0zIuhP9VhVCRUfRf
# DATA iK/teDbsTmccyds97kyKVnr7j394524tS73a0MQyzYsxuiZSq1A91uGVwlZywoMmr3HnpoouUzUqJkhGNBSxk/inXrpx8E4qGV6i
# DATA l8OS/9EHzrJ9SyAP/xVpMRj2BX//O+f3ovVjh0cTlLk6mLoJB3QHM0+QUkM90xVn9FzwDeVZ4d80S7eJt1XkoBsSd8GdJq6GzOc0
# DATA nYJrw6BYkZd0UuRvQ7q523SqWnCq5H1dyJcTg2qa0y4D+6nvrk9+Zpsp0f6aIoWzo9O28tQnoA2dI1h3l5+ia5bfA7+nZJFjEz1R
# DATA Av77YvOF8g/ny6Egx2X8LXHNqs/47zJed5GEc+/giE1Li5LzJ5VV+IEK2zk2rTyoYS/HWbRGxFem4z45zOHbO/RWNlfTRayj+aBi
# DATA B7gDeVCs0sFP30FbpP05vbM/wyK07vTpvlOjjwbH5VvJ9QrluB6zur04NWbxCtfUAlcwQ1xnZjzVfskeq/Fg8liYcQDTVDNxbqI5
# DATA CbMHdLgg0ksqZD3YTELNHZguYc7b5PE6cbvF/YDnFKylMxCfTnDWJrRKii/SwgSXeToxSkS3Jb7OuM+eIM2vT/idAh18BmK8qTwm
# DATA 3OpT65SOWiuCUqFc7AOBwoJ9NGMnfC1M6MYRAJMYjoV7risO48ziUKOIGc/YtE+jDSGGqwj6Wjj2o9UUmIwsir4R0DH05yV6a710
# DATA VzpDBNaBG2afodvosq46lIrt5BG5FqgsGHbmYeUfwTcOp3gAHmwL/uwWQpiWCjtRnCfuGt8JR2MxztjT33OTUF9brhm4eqbCeZZU
# DATA K58FznPijMFRzdnL42Bw1bgpzgakCinQbt1LUllHCqKmMtA7z9nCaqUM7hob7qODKBtDLB0ONcuyoZAk3kqyFIjMBcKNfYSw3dum
# DATA QyMGoEmXonXWYpWmlcefuEeJYOZud91HwUaQs2wdIuomn/gL0p3f27yVbgF7iXWaMOITfPEuuiCTKEXLUtjL+NS5lIlim2+jrVbI
# DATA BjpMDEfe9vLUi2yNLRTXsbwOVfTdyeg5IgtozS/DmVgP0CPUv/TaUbR1dIpRF98xw4O1XAWnxWyoB9hXZLxZ5iheXCxj01etoelP
# DATA 89JNodvGLcZ9biV2aKgkJpNitu04EIdoSpQ05A22Ns9BMMsqZS2aXZ26Q3y9xWnE2lF6OEqmwO9WVJK+Xt8CG0xDFVY4QxI/6q2j
# DATA G8psraQW7voCEhV3V3BYjqSjoGzKe90xb0jC5g58NDXhVd1qJW7Q7GJG/xiyk7d4/gjN8pmI3CxbCPHJWzoO942tnSJwVL5yzZSp
# DATA Gz2H/KVxI94jayPfXWRxHFoRLo3vXuXrLl2oNN6gbdP/WlrimVbiA5LOveIfpRfwE5lbW7ilxBFMdla5J7a7Z9WAW8EkLLIh/XWt
# DATA BU5Y4mUT88EqcxW75Bb2nNYie5hne2X+VtZGDR6vAg4rfI406AxLuZFiV3WLCy3AypZUjJKfG8xS6AdCujQUNOmYvLT9Fa8cYuaa
# DATA jMZ90vohJkMDNVoEVFSjnwrDrNGz89qgxwCIn0GtUpft/Bp3+Zzkg87ZsuOvuYz+mg3E7UzZK6fhQtfZ7piJdEJ7D89ztkGvROVb
# DATA We7rI/H6fuy+/Fnrj02iRdQRpY2U+D38IJPcWBKkjwPnoJhCrcwryNRG0r/qB3ovYdQMCPQ3yZlgjH+S/odLWFkgGxxmmc2bFloF
# DATA GK1YNY9kWV72x+cNjDZcCnPpOiSditeTm6vv37KHrGWmo1TjbDwZamyNR6NC8DUK1HNAQ8nyUTW+htsvm9CG2AL+hAFVu+VhDCh3
# DATA OSTxk4r40Np3mhQi+kMJts+CGH4TrgOrfp6EDACqN/GlN2/ekMDSRFTZydVJd7nbgSpguF5ty1D8qkO50VQKtPl5Z9Lv0GrU5ga3
# DATA wjaRrsq8nCduf6p41lHanQrVocwrYnnnnIyVI4GVCrtPiSvbZi/hKVI3Wdnu6qV/CXbIRwrrkkosPtKm7OVanUx2Kj+y36SZsMjm
# DATA uMm6yjH+XX2cnB62Wt5yOJls7GbdQ+hPgmPm6Ed9t+h82dyZOuJUFIa3Fg0MZgemuM+V0BEKJdeKnkYYLLojnXQmyEfRR5zpB3F7
# DATA 4gt6jzVxZ/kKouIYJrnLofqHucZRTS9wvTgCcQGbZN5YZcLj/sA2VCGnw35AvpDB+d4bXI55IeETWY5BNKvSE3yfWQkN8bOo4OqL
# DATA KAh0lPjCSZmJ9DgfjB0TsuOEYmwZqvdSvuxKWeP3ru0qCj/2ZPg14I8hMcDCwS67Wo3gBZ0hwwIPLlrBBTC+nNqy2MGRpSqZ5gXv
# DATA wdzZBdY42qblX+RIo6VC3tLSv/Zg22whdTDq6mB9gU876g6nAzapw8u2OIGq9vFZGjpL6aI6xUfoDqrLiE/ovZ2N9T3lArpz/9Od
# DATA ee6haMC4pQwYbhiC585p2v99+3K6jrUXderEKUNgXjVztgcgrVPjiFbQ9njl5zhf7Y3PTPEzdN2K4xAgtAFaB51pi6vX2hwQoYIf
# DATA Ctd3Rz2NGmUvETlZjugi8T3q4FjxzEWTWupjiJUmMt4Vpa6koliPK2Nmr+GHttwFVw0dkMJTBhSfw59qMctXi1ONmTtda/Uy/k/K
# DATA +7bK8enSFrWlCsuDrWez9J7asLcUvPKvrxdxTruAMlwMmlsj29UvVICHYsZtEyzxrA/ENvRvdHBw2vXqyzve+v01zsJJKztPvvfU
# DATA 7UQ0OfvB0Eahwl8PAXcq9+0gi3oY0Md1k2VhcdOtv1l7vmuDjaPu+4FU60aMQ3aMP83bPNUbqGKPVE1k5V54w0ksn8jyyYz0ooz1
# DATA +7uyZL7dgMbCBMyElHphwK3LkWfpCamXyuIqh7WUoVS70wFR5n6hEMiWQaAj5eJ8kFVLOLNQ79L0MgfV1nuhO3IDdZvP8rOiZnPI
# DATA GMcoDeuMDLMDzQ+X4V6F2Urcxk2IEvSgNk9XV/c6FE0yYpIQTE5IjbYUyR0iSOIliRvslDgNgghWN/oa/WpsbG1vbO3VE/1rb+Ph
# DATA o73P9YONzzZ396qycZSTSj4Ank2UFxDIPccoa7cWxifTeOMqG41LQQV5D8HeVFyvzcLrGoeCdfTMAMzJt7FJK3Affg+IS9AkivYB
# DATA IANdOByUmkqjAxcPcBlIfvZe2WL0HJQaFoZ5+fw0hFQrp0402RG9xIna2fd5fzQr2pHYg+i9yoYoID1uvJSeHNIhSlCGsw8I9cBu
# DATA vMw2ZVm55Evli0N1O6/cMSkvp1g7xt0JE5ZYrue0Jxf7KFHOSfyN0y1UigVypeeNxaer5QLDOkN4Q2BJJKhkDQlu5fUkGpSDFPEg
# DATA sFhQNW6Efzmk3QLb1ULBGFGQ1kuORubM5x6ulB25ZiCjwv4pz01ObmHMkQG2jB+j72wgXz/h1xaH1HGq8GPhI3NPG6Pdxnlot90j
# DATA FUhzL8Xw2tQGQeM80UxsVDv37DTdXsFrs3ub1rY9dwUd9+i07P3NiF7hqfBs/d5eUNZjt9BBcMLCIiXz6GxYIle92clYLIKZP/us
# DATA rtSKycvIEWHJfKgO4GXFKQYRtt3HI3ADgfjh7UdL9Aj0Fu6VXlsICJ60QXFwMVAsOQ6VmdcWltSqrdAWWITdRV+atydNbRiBiLU3
# DATA bCn6sK+6h+HvE5UrH2ClID1vwSNUeNEdV/KpjejlJHiiXE6XyvJE772MQYyj7KQ5IpGOB037TsYPkiIBaihdTiq0pbfMlIp0Qugl
# DATA vSy+0/wd8ri0bjnn6x+kYKPon/7UakSjjR1UdHtZGq0sQlRyecz+ZmH2p9XKj+Fe6n+KGZrihftDUugHH1Q1ECinygbqxMmpnE1c
# DATA Npa4iVIsKSjvll6CUCVB0genzyURpCzSzEHNQgm2WZ5lKN0RkchDx4/0y947djZKvgrYcaecMtwIVK5IEgDWSDSJEavCIfl98Tau
# DATA DeLghGp6PdHZhzn6cYHG8K7nHiE5WW6gSLiGVIjdld0+OC7q/F2lUnCeumi+yuitqI0iShu1vRuOQF4ih4dBAdkb+r+5cyfwX/ur
# DATA B15yL8dhnmQjaokYz6qu0Gi841tGtSM/Ywqo6h3r0UoDIVN5L4uDBPtGLsTLP+q/wCgY6PEyL6qF+vJ81O8VZIhZIePsBHh1kXS6
# DATA k1FhEOInRaP0Nv0N3HBVsxe+f1+6bzgflmnPsQ4uat5zzHkehAtWVIbTbRu+BIErbvKK7CRm93Hv0X3GUECJUqMp1GIbWBigUtAc
# DATA qeLGSoKBveY2pg8dqY8MEwrOgwYuLWUC5FMw53jESeCFlB4+gdRpoS1qVYkboFUD/kgs/QDF2zh0SBSElWSsuQhlVW6el06eZVdW
# DATA bbi0ZgkL2pDQ5cC83hXb9T6ux+OaKuDxouWNh+ib3TGjW46kWG+jWUD0pXRe+ZssSLjf3iauzKfNB9NfhcpBzAfSK5ub8hCRBVTd
# DATA Jeefry5v++B713mWoT1P+Yp9QuJf2U3IW2Q7p01As3UVC+RLlRSp/xLyP5KjE+6cryn359z8n2ur12+tvuvl/1y9/t7NP+T//Cb+
# DATA 5yflVL+L6cXyc3bxhl5Es3VK+nL9c3oyuGDeznryaDbJHyG4R0kaz7wLDLqIpu48048xaTIc7nvre+sPtj9qP1rf+1gxb6NDNlbN
# DATA VJ+NNjDzzmD0lN3w0NtK1aGSTV6XTJN2wsmH61ubH27s7pmMlOjrSa/QCvlgnZ/e4kcUFqdyVN66GeazxEwPVu1kudzc+kh/A+/d
# DATA F+rDWzcjndOl7m88omn49tLuHvSovbX+kHwhGzpXC5PwpX+z/Xhna/1BpMCylT9MCpOYHKmKPft2Nu5tbD7a0wVMTYed7rPZWCrZ
# DATA fnC/vbv3+AME3EnvXOmNaJPRBrp7B/+bDDrDp62r+fDq3TuILk4AJUU+bV0l/D94SnFSdyUM4M4K/7wzVk9QnDZOondWxnfvrFD1
# DATA 6OS/eX9ja2/zw82NHY4g6Y5Oxn3kUYTbpECbCLPp5nvnT74HW+Pjjc8iZY8I8PvWTS6zt/3JxlZpqRvXudTGZ3sbW7ub21u7ZLpo
# DATA YK8o6KNbFPTv9/mf4jnlTm9MX0zlMYlaaeOFlD/ND+Go9o+AfafnsPu7gw7cKXdhsvkKZm5jWh1aqCijdogR5+PDzcWGq8aFE3WX
# DATA 7k16//GjB5v3cCNi1vD2JxufO6r/OAqciwAnfceZYLjJZtRcZWkgGBzu8GwaeFIICl8UW9KLgFoAbK5toc2p3Oo2rFU8X3o92cm7
# DATA M4oYKM2fHszj5tZ31x9s3qdZhNsSUVb6Rk0PkTgPKtFDMjDZQjMnsQMCEAigIvxa+zYpANInTyhyiF5UdOzx1u76hxvt9d3djT0i
# DATA wWnmADfbhN5Oj4UCfRy/Ga+BDKh5RUE5KtgFjeiM2Avv+ihIiMMQQ2VbX/6eAmbTf7YbdNDff5fA2TqTaRSzCV/gJLzkqI1GIz3n
# DATA YLHJ1ELRaqTRj71u1L7TBFb7w/Fk+MPO7MUPh7PBD4Fe7K9Bt344GE/pjwwKPWk0rmXfkV5Rtr/NUMg/kl64ONeZjmQrZkdH/Rew
# DATA fU9zzIYhd2RDhLJLrGgEELPdG5HsfOF95yyr7L27yfV3byxwBO5vP1zf3IolG9LEjGpsTDAv7pjWB1aLD3u/N+zAT3X2O0W334ff
# DATA MlFl+HQXOaGqe/YZtQHgJPctD1fBh1SACcKWsFnTrbVz9YZ2CbA6W4tfHn2Fk41lDelW+RwaaZZlF534KI1G5V8Auuu4Mb0FNHe1
# DATA yfEmp2tqwE47Hk0W2NeMV2C29f/o6O44HU9BWJoC2cQXaC6csviLz/qHMJUF6QpQgfvi5urqHJZNE7T7+cMHm1ufuE6WcfD1aqD0
# DATA OY3Zi7K+dQ/E6+0dt9HaqGBfRLy4EyAg6/LLm4w6nlXCylfBxS8yW5/ubJKrUckQzLy1rHmzXDALCtx789mkzmxt77Xhw4170I/P
# DATA L9wRMrJfHrd+4R5CfY8frO/QdacUer7NlgymKOSVT23HMkTYtMcoO4PDrY+2BDJes4/4QRZkujVnOa5obJ90nuUG8N/kJyDgtHff
# DATA dbpt/iw/VkTRTKsBWaNGaaxWU2bAsTl0e8jjxk6UTinZVdo8KQbbnH977m6TUpcYmljLEuUOO/R9gWNuVptOvGSN5a7Cm/ZRr8Ut
# DATA BrphM5CIX3JZmgFpJJJrQB+f0PxU0Y9KdTGaqTgXrB135U5KpdNSZeCV2RX2CZAN4CduKD84locNZ0JuebOjGM0I/ebMtDB7CV5/
# DATA sLm1DiQIX8bsdW0r4QM1l1mpF0B2yzsnEXhhHa/HJRZMwKAQfi3iZR65wXjm+bzUCj5dI/3Og82Hm3thMgXpbVk6hc7RNJ/MHV0s
# DATA 6QI5Xps+94ejujcE+/cJxl20h4xAXKNW9Vf6F3+kf+pvKoQrGv+9j9e3Ptq4H+ZxKAkodUhM09vEOl2zY7JWwsAVLQw03WhF14Jq
# DATA mfniG7r6uC9V0w8mzmrzhveR2C0NUwuSGLu/1vTgSFVqBtMGXgCpck13YkGqlVQhSgWppZjoWhkMqxQtl5SkyjIIXESY4iU2nbtw
# DATA bGpAcyKpyd8K+6tIbmO1m80PqymhzxezJ87dHqHV0D7C7nxbbyLslM9ZwDejXFzWBLVsSidfi6n3xp0zLIPcitG/LJW/E5Qa6PKr
# DATA swMtcq9nyiZ1Ptzc3d3c+ii83TvdFQyuluq3r2o0YCBPJgzv7gKz6OTVqlnU+uHvgMVRQzYCg8rzLHoWKeAivnOOR3pB6CvyFPnf
# DATA HC6nNAHOnNyHf20Idig+6QwoEy22sW8hQWugeIH2QXgPstiigYp9NWvyvZzLNH/eGaRZBT6rqaZxOOqd1amqeyN6zYitFB7lFWu4
# DATA GWSA276FoSN/k7HIKNrYfb9tLx3neFLDDxkLlj97C32ZdNABBSvWui9b0R1XV++eDaedF1EtNfBhmMaLK6wjfYxoxkgx1jnNBPzA
# DATA OcKLnk1b8BKhi40GWHGJapI1+5QQhk5FPhXh6gpaaYrucX7SUQ7YBSt/aTdhoX31/sAPuHPfegdroZlSItTotBBzxb704aBkJFjU
# DATA Qil2lPv4jnT7jq3ykl2KGIygfrpbQzMuQkzYR2+y4YnMdb9HAVxo0GNHee2jT9B/GBVL8x9wrbCNfazswFU4G+OfrWRVZamY/mU0
# DATA pLH2lLrWaxONWF5yGHnaYDW0hn9Wz3Gzn3Re9E9mJ2X5HOzkDV7eBplwqUmb7VSFqMes6elcA9kGoRTdWb1xazU7yLJLEBs7mFiA
# DATA BWn2eJmq0LQl2lxvAnx9Q+1Tjn1WG9VY0C/SQ/rACXYe9Ag+DrebGwPN8ooVAsTgOdEgILavuRiCaoTwsNEF+QubwuC8oWpUxmcN
# DATA XxozGyV98mJ1lRTcqh+yS+SnT7yzOfAwF58gBRT48iXr98/Pne4owZ5Gadm8yICdLSrTc9VtIDz3Nj7efnB/Y6eNSJ8bn+15PeGZ
# DATA wxCPmjevrlI4pVQL3Atl3uKtiJN6c/Vm/FWUerxMO4ej2VTb5OnXitXAeaNPeWJycomQbbqQpnNn498+hsvlfZBUP9rYNeKjAwZT
# DATA yO70MALQM26IHoaoEiN5Wcd06u3rPlH3kaFndqVtq5ScbE0wdeJNupEuNBoUt2HdHjzYRCNiaMjXFPSACUKpociT9VW6xZdAwpqa
# DATA qimixj6BFfwhO7e5kHebYEEPzvOBUYeRTyIzI7JfBr4QOGFNdQSMtG4dkTq5rSiARa6mnvzpbDQVX9tMk4bg0Jj47NwC+qugS4LD
# DATA a5NYRaUkMYvsFW1NnU82XJd1MQiquWL+PDupqrD6+0vIcTsbW0gXbDEutnd4+ciPS887zAUs0VTpr/kxyn9in5ZltmUqb5toKAWp
# DATA SREOV6aJmK8+2dr+dIspq5Ks3M5b+63YV9Uf6K2nTadnw66tCLN0Xa2IrmsxHcU3pv4ONBekSMIhxRQOUf12ldLGjodlkT1Q2lxA
# DATA m/3pjj1YJ+Rk47N7D752NbeofjBUpUTZLcpfHjZdSPxXR4NZcexiGFVtF9cC4emWfVWUXrtABy3LwbSg57h9yG6vWUEB4veRDwvg
# DATA Rm1ytWhJjgikaG3Eu5HkbkUOO6oDS160amkdCXwzzVQOoiy4wUo/4IOTflem1u5MyS7A0zeadChtOZ0AyznUcn+kaV9GTFj0MG3g
# DATA f24CIznOJZWVbEddW92fkYgquEKLt/hRnqNylLVT7MrqX5jhNx57HvtayIRFMYpJt+3QATiUxbRdQhoMZWvYrwIaIMSX2ywxtkpk
# DATA vS6nd4K8iBoSnAl/e6ZNjeBXadK0OiazF1eBwknDe6ROHCuxnTwKDosMklfj4/Lk1doOMsm7cIe0wN+noynp5zgYE5FCJaObNAS3
# DATA Qitlm7xvujeqCUaJj4nkSoHGeDSuZd6GV2Xd8COHJTn2mgXImLOCXH/pgSnlf/zd18oBJdk3N6oShVudweTO1i8/v4uMLBx6NIn4
# DATA YqnGvZTjsjF0xnHPBR0VWbTEd5PQw7xZ6nEWF+72djZC06h/phDknYadrPBIaIHiQ2B7FZcii1U8EXk8PCoHGaz/PFdsQP1uT0c1
# DATA AbrE8C3Ye7WsbAKr3Y9oMd/EK6vMAhRHEjEDoxXV2TRSE4Jb16POyr9XR1l9LxIX7QI0V8e/LMcxWcB+VWJctJBwvQCIZaZfzUqX
# DATA x0tuQkMd32k5XSkt3es/zQuk1BIV0yiOO9ffvVUrr//rcKyIYsi8gbNF7H8XcMAoWdu36JRxxV0e8oFQD/rDER1BxyfC/gJ+Zs25
# DATA HrOLuDiUn0OTJ9XteeVnzHD1x/P7eCgh9bZzyQncdxHa71bd1JTNdxCW9aEamwslF36TCTJHpzEbow9bjRqe/5GZ2WXWGS/wHSu8
# DATA 9AStfc2Lv5grT0lHv3FPnrc5+oD9EKCd4TzhcGQPwNWK/6rZmZqiaoJSsekCTg8iIXskW1/ilLpNxKMss/un9TWECuMqbLQXuw2B
# DATA 6fi2xwA+PHHdMV3avnthDGLmKpoIrRN6JX1jvYF0N/ZO97t2Savos/6QtbKi1SLFLKm1jM0OX8PdJrTdXc6Oah5T4/TQxx4jnAG/
# DATA ucgQ903HF7EW+p8EQT9a20gFZSIOaNbcRxHDEBcQ5a6Z+2AI2lbmfBCxmZW2Qavhjffjjc/CgVK5hQJDOGJgz6g+jRZb5KP+MHE6
# DATA HBrZYga2iL2eqqvsPJW4kFHT7vkCTovIcHJ04x0PRmeIQRbTQJq3cJfR0bOOBEypbyYUDBvZwMvP11RmKleRZOtCuYrAx2mDyI8X
# DATA WRJGq3iuwTlm/qP6aMvy3xe1LuJQ0yDg5VE+ITRE8SUpQX+Os50PHu9+HvqMOLd6W7a1kYOqhOqIji42Q7Y2YjiNpNSUWPST4nl3
# DATA Mg3e8mMKkwaZxXX95lcPYGd88ADzlKwtoqELoKicq8Ui2T1gXqzfWx8Ei1UN0X2RRbp8CpE29IUwtWuD/AijIPtPj6cuoy3OigZS
# DATA YqA1J04OImCwsxdpFs87zkBU/UPRAjPMQePe/QcPJAHDrMjbBHdgQeYczYaCLKK3lFTBAI6wQTrT67CtKNRNdVJ/VZkI3Wmg0Zk8
# DATA pR6hNk761m0TJqP+hc4f7bH1YM7rGbw/cFtB7BeMvG85lYT6UZx7uh/iH22l61VveU3wNf3VjihRVYs1pwISjEWljy84NWPdqcYt
# DATA RW9UseucXb00rbVAaves8cGq8aIaQx8VwNBeDSW/+/muxpEnmqZ/bT/a2t7bffzo0XnFGvLBkMNT65K7K2r+gI/qJ8aEQnkB2EES
# DATA FSzFFA4HzpSjvVbvzU5UzEWX99TC1puYZjjum7GB6pX1vc3tLda17Fopkxc+ZJEzMvdwlZ6euScoOpr1ve2Hm/faypgM/Lb9eGv9
# DATA u+ubD9Cd3PYJ+kaO26JHLjh2vOysmKE/g6NnbxgsZv1ulxiO9FH0qrSPmTgFyzkLK3VL23tNPlnz4U9NSGvVcQxXde4x0uBRpQya
# DATA bFkkVMaO2VLIYi+3n9i8JTNnGwW80yj2pCvKLbrhr1Nbmcu9TzTJYCwVQsSzxEvX8KldWJhQWKALUchBNjWYylQvV5KUWytS/FsL
# DATA pXidc+iNaq9lVUK+lPwcxX6/8kIMC6q08R6R9wuGcH+wfu+Tx48I2LQqJJ3T6gTCelwFMEKQRbTUAblDzzNyvrK+DSzRUdXApHOq
# DATA rtkldwTndmBwejy3kaqbf5gCwEpibJJy6LwAxvmpm4Ok5WygzqR7jHaBZpn+QQpAX22knwqNxFvQKZgOahVCXTDovmldgqAYBSoF
# DATA udSbjlIN4Y4rwymphshwr7VyiB2nq337oh6qI9SE0JQdBElwa1HtgJSerx6Qglm2uIaAT2xqSzJmZ5lT4FySOYzB34Z24ZLDES2d
# DATA RTJm6A3r0QKMGrBPN5G7zmlIPklsMUoemZh5UpeQL1epGjZh8QdPhWdiG2KaCw6vnKBbTe4cdouL1JPp6FkOIuRo0Ksnw/xUQETr
# DATA wqJs5A61DjHStmRSCJR0nQO7raYdMc9iEQZxuJc/xzm1vnFfLnQr5Tkmfdjnu3sbDy0ZUG0PpwnYLDULvQxdgGiKLLcGL5peqqFo
# DATA /9VVN7KnbCUtNU58S+uAlWhJlwZrrbUmos1kTdHRZiU9qwfCl03MmhFKpihxk7ZM+Dnv/WbyJkfpPPN9hxR/UvuMnWUcHpqenp5y
# DATA CBtuQiBb8Z2KBeDFxeKYhSF680v7Av6WIyTykmSRQbHB3u2YCGLQk2kDeSo/hb/xwDlTiGV238IMerWqRZGznfLhxgf0x7kdg6V3
# DATA E/Fm5cbrIR9eS67Pm0H9hW1tV/56zsrZMITs3BkFdmKZ6Kg/7BfHZfTM0YPKDcLymM0PcfP70hftHDu50NOgiOMcSCVilMFKTbUI
# DATA RQmajmofXYpKfJt3v4wmc5Ib8CvVEVKTQA2RkGLJSsjl6mpqfP3jYh1oYVa6U+sNzVBF41q1J1XUedazSOQz34hcRmNHL8oi183+
# DATA CzInFkU0Ycy8rcTVfB9OyJB85Ur3rK2SlOKh+U+9uLQFUCqolxzHNxe7mZy5dEyolhCsukWftCRuyMnbk8kXMNtRZz0hlXA4QysW
# DATA F83isrs12AOFQG/vgpjkHl6iY9L0ggJ9HNnPl/BxFQ7qif7BixAR+aOzhYu3gEBPxUovEbzIC98ipLhuNRp35QHeGSppo6ematyq
# DATA zovcOPZ21rd21+/tmWglBXAeM4ibSw1JpaW3J/fqIBWx6nMRvuFuzKWLCKORTy22Y0REw1nmcr38xRhEWYqQtPZBkFjbWXSBc+eL
# DATA J54bVckbrkt7EfXIvItIdzYhHVbrjWQosRM9V9wJ23T4Xl1+m+XPlGESszphee1PQskR4tMZXENV9/V90px3k8JmQJvFzDu9oZlp
# DATA qQ7MVfvzvLqiLmedtIjOUpUgUqVLsneHIwZcQEUgdfX03GvJRitYS4mTpQee9J9SMJh7tNxPl1yjeDguriWr3vQXvO2bM/Y0d+Q4
# DATA tbw465y0SiYiagfRNyIZqX0bivfxEv00YqPbSj3xD4AvSsePCd43vFHKB96uLh+72ZaR6zV11TQakXFJvo0Io1ZPfdS9UnE0MNVz
# DATA +7pOd+NeoJMWBaqH56GCFtWjR4bGTPNub7c5E28tUYWG5yJDiQzAJoHUwcW4ithm7m1/d2Pncwwp//DB5r29NKuiW3q4849XOKxw
# DATA JcPFYVtnCcnSp133iTIaycdzqWXlgL9J3igFrmiG4+YOLudiC6HPRnjT/LR7KgrMyBKVR1S0Eaa0qD+zUuHHNtbR/PotqR7Idc22
# DATA EPpLIZe+l3IHEaWRYp+xvWv0O0n6NB/mE9qS8KE6J57eR3sqNrXApn0X5wgj5+qWDJfkab8z4GhrdVodNxx5WB6Hpl0y4lFfF4lz
# DATA 1jqHi4Q6qw6+pVgvR02jYiwuHt7F5g/NIAQyAF2uYoFbR/0JBZkMMeGSlPD9JZSdn4qW5/D1FsX/0qAr2gAbeG0Mm672vg4cZLzQ
# DATA LW5u0dCtWPjIG8JghwDGd9km6ESWXGF3W5W7JFtwoIE2z1lwlJ6s+Q0Co0S/pcliRVWxkLDFeuQYmss65oydlHrqV6CM072th0B7
# DATA 2ZuOIBYuvEgcQJWPIYKy5ZPnMV9eF85P6Qx8puraFpdKJkOUlFlYoRWiK8wA38wwR32qO4c6NpZR0YAg8fNWYB8zjog15O2xA5/h
# DATA yDPNuWyWIdlNBZ/DukH5WB2tdAJEc3RC8SEUc67AAayLmm2CrET1wOhxVDhKVZo2HY5Gg4grvOqEUYvpR+wFwF3TN+5oQIBGHVlY
# DATA H4VwQBu7GqTOrJnjsOMY3MzZMKqciIu5XMZM6UVV1yb8O9Bew6zEFNdOCDpPt4lzkdrwty8Z6EJVUoVNmKLnk0rZV/lWuWdUYBti
# DATA vEXssSXKOTeRJcte7bfKskiZ+78KgHqei/pnEWOV7pT6zr+sWJMcpd4LkAxG2Agohr57RcO5bHKhe+cGzLg0wSpkPT+wyYRVRJ4d
# DATA nPuxHvaGuvQGWmwTXUjtGOEDsWtGZBRxFWq52Lx451lbF9m/LGXxFOFbVA6/dBooC33bP3Bd2uqLfaUj/SqEh7r/uX7jhP+VdqBy
# DATA q8Tu+fhMUJycybjMVFeARjFy96jfZTfifg8+7B/18wmZcqyfgialul+bv0kMdidKpvjEqq7VCvl4ZhSZRT5Qev3agvzeozfM/yUV
# DATA Y4OHWJORMryZZpkti2XSV+qNc3NXPYpCa10YXssGn3QwtlQ7FsaWie1/lqME4eP6BPb/CIet9ALwZVjfTUiURGFKEPezi6JSTjsT
# DATA uPNQADj2eyUJ8DKElXFBDalf2gEb3og+0T3xPV8NBNfNm+4ABMLD4Na9lNFfs1GABLAQCC8n736aNyZPB6PDWnotzbLzOiL/tQad
# DATA k8Neh4o1/QxwdZXLhYcQ09X6GCrDXBRjoTtPhbuUE+Ha1NvYxLo2lWwbD4yWmMemghX0yGAZ0Kejjpu/Mc7LWheHLds3wyGljtuP
# DATA nqES359FlHdR3x/HUKH1OFciPiKLBp/b2vCLOjq2HQum9SjIAmnLV0IXe6klR0a5D5HAVG5CUXEs4nlXJp6VbT5H+oqMychdaqZs
# DATA sUthKVIS8PCyxgXrWrXYNq2V3s+i0Ozh1+V+CJHiC9+sPtrY2thZtwzKX+vl6rL3D2Pnt3rEpTIvskKKWnEjdqMKYnpBDwpVGYXp
# DATA XCi+Il306oO+R6U3zcy5VFaVi3tIVUH6aE+C9qONrfsuuq6xd5RIyRdR7YSmjciGpfEt6DUhNS00TrO/I6RQDNYsCJXb5GOuijwv
# DATA nueIM15dWJkMkW+rZ+hPyy2qgb2RNVzoUa/trUvUl18uztz4fD8dE7FkN+EvkvvaXi01Zv/64PXYaW+uvGnitRZlYbJpjCWy7vVB
# DATA e+87h76ar/H3b6g2cFUG3jQ6Vw9v0kocl6lOh8uZIdtKBYKeDlgbaQhBhH3u5h8FeXFCrlJP6e/G+uTpDCf7Eb2pWbDSrXSTGXhy
# DATA OBv2gI0nQP46gwSJrGIXBRHG0Wya0Lyh5gszMGCfi4ZOhIw1I6J5uyON1dLlZRuZDTWXrUdakVD2BUublWUsJBaYhA7MjFazVn7H
# DATA s7c8YbfPxfojEhCyly5PGAsTU9g41a3hHF3iM9k2C3dQkedlaxMpPkwQbPId/YNfFrRhsmh6cXzdwI4H558PcKgUIGcL+kw6Hrjt
# DATA 0Esn+6ZxCIA3Mfbil1FiqPotSvJKy5wMm+NpzbzCWP50Bp0pEmt3ElGMTmVd7329FbAX3j4N5skROd0JqDuzVS+dBHkTVaaGdv75
# DATA 82zmbLH58idHvu+YKewlsyHczXAmcctg1bMCqGrJnDg2k+icKOMJ/TDGC3sLVM3KeNKHI2FBM3PTi2AzZwHrWJ1n6IoghwQdeJlS
# DATA CWEq9Dde+sP+gFyM99wWIhEUU7jOT4IOrQHJ18dVp7dBZZxJ6WIlCNAn9WApbmd1qsC0AXhxJXyidptUXe02rka7LX4K2DWQb6c1
# DATA 4jkwYX/0+/sfcifaR0pL2Rifve02VuF/t27epH/hf86/19fWbty88Z56xs/X1t57790/Sla/iQmYIUoFNP9H/3P+z88Y9/Iqq7mu
# DATA NtfqV0lkudrcf3m137vavEoC4hToDBy5q/WrlFsDHr/6u9c/ev2Xr758/eevfvHqV6///PWPX//o1U+TV18mr34Hf/329Z/BM3jy
# DATA 6iv869UXr34LH1uCE1bxf8HrX776GRT+UclX9QT+/Uto4Tev/waKvPo1voJGoShU+StsDf7vV/D0169/At34Mfz7t/Ah1wjFf/v6
# DATA r+Hlz1992YDmSRV2tfnyqsr8Ap24c6U3IsAJStVx98mT4R38IxmApNZ68uRqPoT/3L1znHd6d++c5NMO5VUq8im+JC0cvac3ePjx
# DATA 8fN+fooATPCn0sTh49N+b3rc6oF02s2X6Udd2RyWCxAa89aaqet4Oh0vI594jp/e41qWdzHbWn96tvxoNOh3z7wGRJhbLibd5Ela
# DATA 5IOjJ+nthKfcfzg9G+Tes/7JU+cJOeU1byejw+/D8surITA/LHzYKfJl6Iv1COFflllcM0/D2bE2gdf/9eR5v5iR9DzND0ejZwkl
# DATA 2QFp+ekx3m2OgSEdjwa9gljq9Bgk7A6w16Q4QQGcLyWYJztBvTo8B/Z2kuSdAg0h0xEy10ayO531zujb0aTXHyLAk2DWgmCIovkJ
# DATA Qk9Sr2mr332EOnMUk47QTyX5YfJvZ/18mjwfDUCEvLPChe6QZ9AkH+Aw+l0eGXT3CH+vdArYL8UKPm8Uz5/iO5JNsewJVL8CD995
# DATA cTKgVu2aaJWK4zyfxurDJWh0i+KCn5FFUX3GS4Fg/UGR72MJvCDkk7t3Vrgg/EEnAY8JJimkLULKJPzcJhVUOxyWAVRJfXrWH9u9
# DATA +RayQSy0Cy9wdWQf3Fnp8GnDVq3vD/GC4gzHGBGxGndVoI5h5znIOv3O8qBzyNPyEOUveNx/2pHNhy2U1Lf9PJ/gOaa6rFIF7J9+
# DATA Xuhyu+MOHuBEnvvFcQvqsju4H09Hk2e0NlR0Bfojk4oDZhGzh5+q+bkjCaXMVIzRqoRfMGVau7t33IElHKNsrUPnYIvD3yDzDRtQ
# DATA /drdO2Molif4LRyPs+S48xz+GD1HLTHmKzymA4AJKOk1rgaJq7hTR40EvoXrNznegUQPp22KR+xsNMOlw4+VwksdXWh1fPdOr//c
# DATA 9JtJQ+HvjMPZdOodGHcpPgBhVTVzmMP9GZF9ZaK9WtAQORr24FQ79S2yaCvQV9znPNuRaZcHPOnX725PknEfOjYbwyQBaTmawaSM
# DATA RgOc7us43fc6g+6MDJ9HgxHdIvIOe5InRO2T3qRzihQHPQhxhmG99OZIeqOcl7KXTxEXEW4iIAPP8GxBx9HCTBA5BJnUHYGo30dl
# DATA Os/6RfafHu8Kbri7d47gSoA7ceyeKNhd9lSg9phvG1ivyXgF9UHBu2rtna6Y9Gn4zTpR9j/unIxvo9z/vNM9ww4l/98vkwv1n1dN
# DATA 9XoFiRKeJ+HlwPRNs3/g9n/g9vO4PW/LSzD5t8zjL8fi53P4/4EY/Fvm7wux94tx92+EufOOtIevGfp/PyeICP583gmUflTkioOu
# DATA K7bJakFokbi74p/2kFGu6Zhhjo4k1BLGDtuK1DOyRDIF3f6EmC8pAr2JoOkhkUax4ILUcoO8M6GkASfAtGFnDerEgGEQ/ZO8lxzO
# DATA +oMpjgDpY8FDhp4+LvATkrZU/9QIsAXD0btKHih8gYDFgdFwcNZINqdKhutidnLk+DhxwLZIY23M40oU6PSQw5CakrqIi7JMYgGe
# DATA 9aIgxKRkN8+fJX8KewXdwpSR4jgfjEnnhZ1MOkdHuEookHSO8umZHuHno9nE8GgZGkg6RTKZDbWoeYhuVfmkkWxISiOcUhzHbIzS
# DATA CsqZahfiHi9IhoECmKxhhEISkIcCy3QGZ9N+l6QbGFs+maKvwFMYQgf9OJQTHdbVPc67z0h1SiYiUp86nflvP/o/ChkraovJv6jo
# DATA jsZQD8mT1po1knu4/gnZ9wlbAwZ2hiOXuvAL7OpzbCI/gZU6UpWS5hbOeqcPtGiQ10kOxHwpKCjz3A5Nz+FMTGmx4RsooWckoRAE
# DATA 2Vjju/dHp0MW83Ai2YetCzsGfeO8rvE+5SIFCuHQVTjlSOG6OW/041HBS4veixMS8Z/l+dgc6k63i7L/YISHodul50+xoj5iMSLE
# DATA E00mcA+sp2gkWyMqN6NVg+L5hJYM51KfKKx0jB0+zhWRgO3z8P9n712bHDnOO9+vUg5ZZrcIYFCFezdnuMObxDVJcTmUGBsiXxSA
# DATA QqM0uLEK6B5oPBGUZFu7IcfRhk/EcYQjdh0bcc57ShbtMSVSEesv0P0V/EnO83+ezKyswqXRPd09t5RINlCoysp7Pvlk5v+H3iae
# DATA SxIoaLu5UI4tqHJzNVetVbfK6AEZi0jiCQVmsmLAk5dcQb5LMTYboFLIiGDfX186GA8HWaiEklifYO2HiGLFewOdj+xhQJEkGBcj
# DATA 6ltUdaX34KQY/yZVSln7l57m7DbY7DTD2dFMvjFj/zK2/hWY+nmjiez97z3sTh+Q+fIzgHK6XEvLdOURHnpIFs90NCp3I5oLx9Pk
# DATA IB1T0MNHCPfhOEyoNhxUD7FScpTA9XNwHCZ75fIsnEXJ/mFvOqJH5BLZZfuH6L8O/NbswS2/0mx48gvC2j/Efnbq8k/KJ0k4O+hS
# DATA DbxfprT1H4UPJZh4Qg0knh+CIlBeYJMq2XpReToYUIIOKkEQjR+FB0OE85Dv6YM6wo2kTJW/d39CbfcgmD14JJWkFE9mi3lJ9oGV
# DATA 8ATGmoccRfUufWdF/j7sxykNw0v6mV89GEUPDmm0OJqUeevgQS8C3Prwp9Q648GyrNqXvkzzUzJaMK4e1OuzB4czMQ4OKCeoz/T8
# DATA io+/h1ICB/7sgZfSlKbvWfm3ktHoPCbzfE5TevVlVZpJ2I8XqfpZvpQoBlIe5ROJU7NRPaSpVErhzKZM6T4sZOMBJjAqTyqmienc
# DATA ya48tKJJ3dQklZ1XK9VBBfUTtlCxazyN+rexeP3Zw5WEcvLtAKSKqSAOqGQwqvQfTmdhj2aDB5VGQ6dGzQGpcgzIQEjLZA/GGIHU
# DATA o/mLXCkK16SKFC7qClO8dzGmZrHMX31ITRs15qBWKFS+i+q+/KzrMhXNI4kH9dd7P+EpEg/j1Co/27cuoiinn+2v1GGeSR/41ep3
# DATA c5WuSZVuQ+3C6/d3b8dZ1UXNrbSsiqsrW00nohD/knVR4q+iG1DTPFRR5c9SicurnQg1u3I6TOjLQfVRLjiy1T97qCNXfWQyxMoF
# DATA v12lsKmyxT+LDthyomHqEc+PTPs+SuL+4RF1Q5UapyzXTKpVubvCSTLPbOoMOJgWQim2fzvUOoU6AN+Byv/h1jLSqfMrQUOHKhlI
# DATA 8YqOaBR/aAfcqlbNI1WvUqdHHg390jAoDWulmerCy/PpjB4f+tL7yeswv4KZLAGVwIfGeDee7QWVOl5dalYaxyelRgVf9qlHr9ZV
# DATA TFWe7B+OyBKiKgG3KyIgv1KXwAyPUrlSrTXo0cNx+EClwW/2hocqUt0ptc8xJbTGkQ52i5wv3WmpRlELOOMRNb99TtQoLkED2Zl/
# DATA N7+5Jm+ml3gq1ynEWjHA/JPcMh4hg3XSmq3e8FE8Piqlx0em1jBz7dBqr6qChIv59JHMiUu8X0FGdNVUAKbzgypV5BImTHt40it7
# DATA TfTpJiIySNkhnVtXiwMXu8tp7J+fRNGEa7JfaRSqsl9tmG7FZNu6mvuowt4LycuW5GVd8jJYzUuda0GVKsTacYjmEvkEcb/A1gP+
# DATA Iw0vUEMr/33E7pBzc6HYTje93Qtl5FJe/dswgT8rmh4HxlI5LDTLRxV4gx5CpoFvHMQPov7hz8rsg6F0H6JRln2U8iHYHpTTyOgN
# DATA XbTpFpBODlmGoIcIBU8+qpBJM9WdY1nohE2UXb7Xo/+YvW/oexfjSXrgDxKP/t3Uv3ED5fC9ClkO9BpOK3ex2qzJirTeoIYgdw/i
# DATA o0USGUMyu9oL2RtqhVNpB0nWPpGqSptfq6YS59eFduF5X9poRRn8haxpVLNqzXevr9PqYe6Q8lHYuTHZmUrd90r317BjyS/yqDPM
# DATA 30VZh5J7uENZJtGMZoV7tRLVcyqUvWqJSpa6jSxGjyq9MOk/tEYWa9Rp8lBfrIXpIhngsPg59sV2c1Te680OMPsv94bxqL+aTL6l
# DATA Avd5qTJe0KT0oW0g8BUKCL/blacjeXiC7f22NdBZ26bWm88N6mTr9G+N/m3CtCqUE9fPXAGwzy7fXDYY6maAQSCF3lDSfDCZDyVP
# DATA 9oLJvqfTsqkkglWr7VHF+E2LdZ26AUoWOglzi6esAclAM/BjaMWojw8IEb5Ka5BrtdG2+apnD36tKq5TeuL5LnWUMlP1OLp7ybUS
# DATA xuc8qsC3YKy94DrrJd7EizmrJqIeWypivl2gBQZrWyCHJZsKH+Y6KzH37H7eU3VuSx1QKePxo75uRmm1hZp0RydDPpaJ3uqAJmXc
# DATA i+oYHVBS5kuTRh4JK7L9PWdjVxraalbNL5BuRfsi11jadTt11UPcVeYFHPWWzI85ih/uYG4U5ijUc9C8Ke5FD+0sKc7HdHPUzUPG
# DATA 3YoUCk0vjywjykS9usMwIc96IaYbNB/coZLk6oZnvgX4BptutUHYY0q+v/aquxlo+Vh6M2tgVj+lNLhPjh4W/AbUQMKjondETNst
# DATA ddMUUCCTyCRfZ9rN1UnlhqbZDQu2rW5JK2NrwS4oduFiEKggPZkU4pED35pn+XXuKaUpZBlddN70w3QY5TP4J8O4348mn+Ua0J8J
# DATA iDCczB9Rc3to/GAP2HS350aYH2Tvq5/T9O2sbG9q2AW3WzhZnsAN/QhrI1LKg3Acj5YHb5KJNaVxufTpK+/FXb2H/v3pZPrpK6Ux
# DATA /eFw822e8rJP43A8Sq1sCnavj8qX8rDglSo6rQr2un6nl5vdchNWk6jzmuthfnTkGAdq4pOFWLOH+3VG5w4GYLHKt7NYWq3PqgMN
# DATA jK/qhpxbg2cqu/knqcfOvNWFmeiG6lCZxaNROZmenG9lK5t6Hs1MqetutJ79hE7ctP+66qDncOFxeMVW8Ih/0gVHXeQonKVklagP
# DATA 9gTaroE8MM+HpXlfpmWcFweITW4c3akyzrfZWo8qFIPoIffk0oEf+LfKPo+Nlo/IMhrEZpgu5rPFnE82FDNL5lS827+MZZs11iyO
# DATA uYXzafJQD7vrbFmp0bqjMxX60X8aR/043LNMtCZ1a/sPNzodbE9DrYm+V3kV8q1F2SSroxNXFjmNgemuZJNdZ3h+unH+WWiUNcxc
# DATA 7azMzyeN06XBfTXPjS5kjGljdXN87Jevn0LWsNiQnyHumC0rBsPmaXkw0D7GhmWl6Afv2HMpu3oGBfNZm7Gr9aJe43rBeVjSVu7G
# DATA +LBbRlwvPKp3ssLJTSgCcdOpqWZ+eNg99TsnlzuRNfMf7sipKpl0z3hJMy0nUX/Ri/rl8ZSLRb5S61i3JsaBf6/0vQPZ9EEfwgHa
# DATA TTiJx5nLKBvnD3lRJF7zi46GnPLRbVGaYUkvRhUdHmIfc2kq88Ny+cpKndUrsBWg5oZdmp/eN7ON4k2PHuVWDPWuLewQpD/eg/Fo
# DATA wmuf2Jd3cOvWyclJ5aRWmSZHt4JqtXpLbfDCBqI3pg9wY9Wres06/cPLvqjxnmwApO980ZOOLPue8HN+gM8DGoJ4z1StWuvXO9j4
# DATA eOc1lj3h3ULv+03P7wxrwXH7B0H92K8O6b/tH/jNn+UeHgSD2qAmDyOK+VXRlEbI6MkT2aaJPE3mOQXTkdrfxjdmm7Go4naX+IX3
# DATA zWW769TmJ3PVXnQ+yHb0mD0AUZ/XwpdmA56VJZ2qV683vFqn7gWN6qhWDTy/XSvXqi3Pr9fyGdNv9rtRdTVXWzWv1q792G81R0Hg
# DATA lzsNL/Dp8Wr7mP6+h6Ab1SAfVDQY+JzHPF24z+n/Tr3RqDai7GLZFH1t5aUIte0f1wN/XC0Hfh2vLHc6HBkVEc+XWnHJNwRB1Qvq
# DATA /rEf1Ea+73uN9o+DTvtn79drHa/mU/UJ2iO/2irXWz8Omu188tq9ThSGK0G2GpQrnaEfVMflZpX+OcbHOl2u1dtD36fLjQb9c0wf
# DATA CzHvNrvV+mBdzOsba6ravkgV9QAnFB8qT/CBquGHPL8/UI3lUE9tD77TbDS7NVww3id6hP93aAya1SvBwXciP2pErUPlYzv4TqPT
# DATA bLUah2JhHHynO+i1e3iC3c70c79ZC/qHsrx/8Okr96KjaeT96F2aLnwcDsn2LN3l7WMpdYXlNEpiPKu7tJ1uR/dUwW5LMpmyLv1A
# DATA rEkvyDud22IImNvNaKTmN9+PqE3HYUmCLizNHRYdYTDOSq1K/fik1BJHGAesdsrtMr3f6t+imWo+xKKj3DbzVMGsPqB96PlxInfX
# DATA LGdVisnJN2D86cXYSfTwAssD2VqAeAALZpE4raoXM248uGiLGzHyXoHqRmM2l9rSStLOM+6UZ2+ljrHZcJ2WyqPVtv5TNPVPX8Hu
# DATA Peok4t6cd5JPeAOk9+cQLvNu3zFbICufL6JkeY/3BUyTvXTfutfcfDdJwmVlkEzHe+ufuzsa0aPWs2ov319GS4g86mfQwivYDkix
# DATA 5bml96r36SsHdgTH0RinvAVw9n442+NADZWchZPvR8uSNwhHI1Tufe8hhAPovxKACPLznrJ7Egmwr9+lrN6zIvUqtM72Dw2/mDku
# DATA 9NLFaOS97u1JLCrDMMXL9umSukJByZUDKwIHHo5+iqYBy/ofeo9w5Lk3pFipN1wkRDz+yE41H86XZCso7UP9eCqP6x8OVV7k0p9u
# DATA SH9J4o1aMjmKB0sNyDLZgi02a9IywCHx1UiGyz1MnvdNUUSQwv3zvU9f+Y54fj99hYKGaFE0Agy2grvV6Qy6Ed8OC0EOpycbwxRj
# DATA 9MJhThbjvbi/n6Xmg8W4GyV7HOankBekXys6N3OP9tUm0j2RhUPgootBb/r0FXy9Rc05nhzqYy5yxuWVLPaLBNH/0UfvVWTH5Q/5
# DATA eAh9hwqc9wa0+H6CcD4reQ8R8CMUhjwa2g1Jnn57FLHuxqevhJwNYQW7/6B9k4zwTccXrYlijEu9Udy7T20KW08/jsfRdDHf29tH
# DATA G0ekkuiYjIosUhQOCPNkv6qskKhgfUOXAmYTeLmdT9MJNjTvDSZIOMoGD7Cg3hiCIW8fU6TfU5otFEa66I5jKsiSFx1zsd2hx/hj
# DATA Beoz9Pct2Zi1p4qaA6LpOE2FfgxOSDxf7u1T+BPc8EhF9c8RvZ/IgYvwOPqMIlmhB98Oe8M9tfmTXzQiozkNRdSOexeKEL4iPj/5
# DATA TL3xz6QHjFP+u8c30Bv1cz/5TJcS5T92x0MBdF/Cl+tL1szk+ys0qowW/ShV0cg6RPqV3mc2yc3vahF9lLC19Q1Ru8eNdm8JXVDz
# DATA TL7y452vU8W8J8mhDkY+47zRo0Md1b3s8TVlw/UF79PJuYqs0p93yA5KgNxFRjVNbfeOEQtQim97a28/8H5SqfDnfmndHaagyAJO
# DATA kUyOB3evVmIk0rksQu+WPWOy1exDX8z6ejN5bgO/yvc31Lb39XvcD+UZCYu3tKdqOzvOhJJBcRxVuIU/kn/z1dsseOXr+PRBVsH5
# DATA llQXG/1kMsU8vLkI5WEqQxMKChGBrNgAn76ybiefHS3+XSLGHyUCXAwSfFYf5HfdE8u3dVWUT97YdVSZIJkar2W/bIv2gYrLp5AC
# DATA HZPtIbXNRGFTzdmQnzoCqvbor2TfTY5oMgjTx2Mz3jPvpYuFWqZby4Z6dWgOVKyvWag2Wb1RdUfnD8xVM0LzN9WTyw006tPcio0x
# DATA vkV/L3b30jTfFU1Uk/2cyayEzCG/Lrno/dVfUaxRIaj/Gu/Rn+l705MoeZMyb89kMTWElEXc9CtzT5OVhIRzvcaJCbqveuhZDQKZ
# DATA mq90dMGuGizeCBEgum53mvnYZDWR07Lv/cVfeHs6ardv65ggUhyQqQIm327fVklB/cUtsqxHb/4zjoI0N/64L2l59VUpKGXsYOVQ
# DATA Zz9/ycwdfNuXO7JgJT/QO1azEUkpHkkZ4gYTiPy2r+4pDB8SFtdSjmGU8sBBJa9LdE1j5HaEtmhVCiTHlOPWBpx7iF6EOKpqSpms
# DATA A9nP1zjcqCyOvf3bd9hm/PSVd8yhMDSTV/dg9n36ijQ9Sv/35DvPAbm5z6fvYFvdXrD/KhL8f35X+ZT+N3lLz5Kn0zm7Wr1w7vk0
# DATA Y3lVAuDDZhQAPbT+PWQ83crfmr3L53f9+z9YD+oI7fBcbyyNW2aA2YFMdzDbHcw+72C2O5D9Qh/I9nLbjdU56Gf6oLbxnPHPuROA
# DATA I+v49r0Zq+5hZIv7wJro09vZ7bytmM/JPVvnuZ+XU43nCbfYjlKOv3ic77xGPW2xGepFMkTDrFS0Zb3LWsGTC+GIv+UPqhcXr6RJ
# DATA 96bIXHnTctLT0VB+7Ds/XFn7YjOV7IHCwX/rGf7C6eAMmN3hoj2gcoceDJUX7KFkvsSmYvP8THQD0mHIJ2J1jfLUhguaFvJx5EWX
# DATA xjUPXl0PcxAK83OOB+9SiqdJxfvhLJrwOd8Bn92nh9Rhfq6sHoU1RK2jOunJNgQGPuFuejNYDRTQROkG7Ki84xV83FpHgM8Tc7TJ
# DATA WiAj+wjn0owMz1/imDMqHE53MxnC+3Bh3L3eBJdZ/UjeEdNPixnMhrTiwZbiH1M2qaYDOHmoxfRhqalmQ+bylCUABouErIjFqhrC
# DATA i3nY1oTgrDdnvZ1nveVrmNPXcfo6FzXbNhqI16W7cw9b2Cw5CLwGvk0I5xkFnqen8bZtuMTuPs+Wq8tZcrz+wfYHFkXUlhx9jQsb
# DATA nZDYsewT0JmsvIB74/3XxCeqG+CE16NQSBKaec50V9kV9orx9o9KgzcRaS1sSj5viMLFccj7jRpqM0k0491HFenZb3EcC1EVL4Sp
# DATA Dvi2Q0T1Uyae5oKJZq3SvMJoimeEftZeGr7wmjhaVaT0PSZS5qHXptzhZ5EL8OY7/kFQfe3WVFmFxXsa6p7Glnv8qrqJPmR33ZJo
# DATA ZUlRtrrOTbUKRg9mzWBuSx6R2cBPsCGRjOm9vCdYpVOthmL00lUzuyQ9T3zML5rROD2XHLglQWD+pHJL1mntULJLeoeauXLHMjhD
# DATA TMisDsCWpmKjUZr9glIF4RdjUL5PgyH1z2I0aq+11f4xxkYTbvlsKJqBNk7Ejqx4d/t9j8/EKrMg1cNnZkN672ENRal6YiJgRtoF
# DATA 5NfF0ctGqRji1OPgjdiFQW+bLUYj/nGBZVga1ONEG/8/SiNR3hERG9H9ibsxZbFI1WsRKV3nsWCbchTILIFhwaY0eiLMa+IU00JK
# DATA 0kQ6P61yxfb6CAL6Vi+HMbAbsV4mZxp38FIkXBovvtVsD4DOcHaG83mGc8FAcpazs5y3m8PPgGLlx/Q2bhypaOaFfdUaMrO5oNmI
# DATA wcXovLEi4v1oTgU6ORJpu7z0orDFpgOMW1MlAZkpJYoeYtFILvhnsV1RSkFtWXxtWGP9OS3krBs7xbgmLjMjUgkLBvuUoLcYSnRZ
# DATA DHs6GGD7F2T6uC9IveH0hH72qIRkuOS8rnjKuICkJcXuGOMu+pnpgDsGznNLvlJ8Vpyc/KA3D9mbeTfBcDUyI51JkZ2099gpF/bI
# DATA xoGQ5gn1WFnKMPKWecogG6IZmRqOUt4uBksHSTwiWyzVvVqfCm9IvRmXEidTTvlQCBMWFYcbkUynI5k7iRGj/WXTMVmNc6UuGMIq
# DATA uO9ppZAt6XwrXHJPvD2hKENxVaKMdRrvKf/jIIooWf14wNJ+NLuDoQaBQ+xhxD4EqlZz2YLBHGX6BU0Rv7AJ6H3MOB+POYUIkC0r
# DATA ZtPCMUhVUSfEWHTdxVIq9XKO+oxNolsS+VGUrkmgmBW5KrwqqGqqOlmp7Lc8gSo8KtkITZBHnSRaZ8SiSEvajgQpLuzHOHsnA53Y
# DATA qUpMkmrvR9B/6VMmkl3Ith+SDztvQcYEP3FfPK7apcywM9TusbxT7Ek9ldZSp4M4GfPiyLq5LSfqY8obmY+D9TvDMVIyk4zaOrUg
# DATA Yz1ni9+p+K/lfsoPro5kCqjpeZiKLcy9k/e+Fvek3pVhD2xKK+S38SFT47nP5jGmBmT4UkmHi3mMbiNMWKdrrJQnWf1UOhTwpcRt
# DATA TBYCrqspxcbU/uVkeiL1E62Emgj6SAi26gS/NeXw59hXidyWtkgJmsGVwF0jj21il1h+BTR+KmVsaYhHBtKV8HQhoeKm7CMbiTJM
# DATA UkhFjgPS2JERrijI5rphniJMlkU1WTOfsGVlLTtfbOYX0Np/9KhkGDrzI0B+k6VN0Pn/zn55+vvTb0//5fQrxcj56vQb+v+XZ7/x
# DATA Tv8ZTBv64Qv69zer6Jz/RT88ppse436G33xz9uvTrzz68lsD0fmaApXL/BWgnV+c/brknf01PUfP4DbQc76lN/2BMT5/Sz8IU+cP
# DATA p4/PfqUj8ye65fcC6gFsx7F0noPZDDplHF+iDqdLf+Y50eyjaErhJHFPm2AV7+0Hs5GMzyPuESPpG9JhPKPeYmR5I3TniFXEWZT5
# DATA DLK50HQ0UuMTvVTL/G6F6mA5UYWnWopD6+TnN7oHuWmwzrqSuT68TlZ1zK0w6bLLxQdGojdt7n5PvvOIfsWEHR7X1LA+VZtbMZg6
# DATA wM6OxXb1iB2svUdsfaJwSpmLkY1f5B4cMmkU5QzTIY0nnI8st5/OMVMt7FbWaE4EYQ6lxPMVvs751W+zQ3NNy3pamJ3zk+E4O84S
# DATA uA5LQAN3LmkAvCTOzRsb/K9l7N9p6L/oyH8zA79Uz9V8yBg8z17rug4Yj5UDjOLJv3pNeldBHvS68UytJKrCozxL8FIFvokka1KV
# DATA NyVPSWB7yXA5H445FDlgwhm0K4JHFVm2EEkd8YjxMgus1EIlfY7cniv/rByTG4THU4wKijWjY4wXCNyEh1N6UFsM6lzdYWYvCLEI
# DATA vh+YESfhZG67xXrTmWPsOMaOY+xcJ2Nn11Flp2nOrlbyDZv8l7H4r8Lgd7QdR9txtB1H23G0HUfbcbQdR9txtB1H23G0HUfbcbQd
# DATA R9txtB1H23G0HUfbcbQdR9txtB1H23G0HUfbcbQdR9txtB1H23mWaDtBI7wsbac1aAx6zxFtZ3XteSfmDueuyj3syvT4Xc1mTiGt
# DATA US/ker3ZznNzoqg9UGAjHG6k6PU40FqTZUB6HGogwbBUhl9v5iE+NcrwNWikVt2rB1UPdBu/0Rn57aoXNAvUnqbfaLS7q6Sces2r
# DATA +50f+536sN4+DoLG2G/5XvXHfrU2rLeOa34+Cr2gX+921ySi0a5mifCDjklELR9A0An6jVViD2WsV28FQ5WLFj3HPLBCz2legp7D
# DATA Ndai51Dlz9FzGvV2eBl6TqMfDfyMntMMmn6rb+g5vXZ30O9k9Jxms+G3r5+eo+p4mauxGRdqQtDRw23upnWOqhqPI6XO8UmpzZZU
# DATA bo2p0Rse7kzaKb5NObht15aYGOouHC24GtyOHeIqbkdNNNvGWEUZH/JOjmHYn54cVD14N6qeLskcoIfb9eortNvdmOYtWT/J5Xrh
# DATA ptxamQznBRjO4Yb9AKujlaIkrfPUyrrtlpBVV6OGNt1QsppRN/E735Wq+ozNFJ9caZ9jI+Yyzy5MlRg9eYEV4ig7jrLjKDuOsuMo
# DATA O46y4yg7jrLjKDuOsuMoO46y83JRduKB2G9Y90CNf2h/k7pzW42YauCS30pcF/cPH1mYnoeSb8iM2xwMTh2ZYF6lJ4Df+fSVV1ff
# DATA oSr1oR5Q1EtWb8xuUQc06C62cw8VJOgDHOOSls+m/GjJp3P0W4tRqnj/VZ2Btw6l8cEzlDVVKBOFsr6Bfnh924h/RVlhbGaTVF6c
# DATA qswfzLM0U+/46SvvWSfvTDKou1QpkIlu4ZyPO4LujqDvfAQ9fyDMnUV3Z9FXTw1u1Nt8Fs6oF+p4rrXY4jTs+WMBWlTmNFNLUcK3
# DATA cT8K0xy6hU9EQ9kS5CIeaVLqzuScsFZS4a10hdOyu55B5ySwPiPGchbnU5Kg9Cq4UGeix9dl2UXEb81hULXLalW/XtmuqIL8SanB
# DATA K+Fw/WOmZ26u8HZbyH9GHI6JXpxaWb1Z5d0YxCyNLp/zGu/WHab7tJ9aUWiHRYnDnejQ5D4Wd90k6K66VA7r++rz5rvleD2r3PGn
# DATA zXdyn6tkZnvR5vuk3+b086ctovJy0FTLuYsdaqu5Y4jZouWeqwnwn9uyrtkv8NZzV6fnAfJJ53kxzwpim+zWN72AWNVc85IF58Z/
# DATA /MP/MOkoRtzK/xlLlKLPGYWzTH9VLSXynrRkAYkE2GhTlmKYQAmetaihVhpTLWQoUzibUZ1kfV3qmNH6aBI7mcvxf+ixzqF/pHVo
# DATA WauaFz+0yOwJVW51WFz5vOyWmZ181k0jO1htHGe4rJJickYfvaQL7AvmmkL3WiCAomrrhYooq6gXLaC/+d+bC0hXeimed1EMVJFT
# DATA XUAfn0ypjSbUsXn6lF+qTBDqkxYTeCJpSJpVvHdplIeRM54eiyAFpYEFByBscBRxt4oCkv3DqpwirW6hSuvJS8Wk4MbKxXQLFy2W
# DATA v/tfm4tFdTFSKiIH2psmNBkxLWeiJsJymac5XdZ0ZV1l+eTNQjSsvpgOouA7oD58eqKKKG9HsjQ7m8W5cdC6HM9hRD95KdkpurGC
# DATA yvrlC/dwv9lcUrqPl6L6JEzGHu/uyrq4E1wTOE7/GFrYVDJHVDC8foG+LpLhftIXKY2I1WOhMx1NAMGRElCzgW7E5I54Lpoc2B1r
# DATA /8zUiScvnywZN1Y6TzIC/T//vPsI9CYG2SiRIcHSAR+zXU3xSu4rS5ubVDhi9fLQGy9o/BmFCfbJzSCfjIz2fizGoxpgyEQCw0Ca
# DATA DUr8yUsiF93noan8/a5N5d50MPe6qPYhSifr1jDGdymLxtCygWZMj0YeTA5YETrs/zTE/hxV41MUVsL2eDyORzhvgJyCSgVZ6p8v
# DATA YlGrgQoiC6tIAWpF6CtoKrlkXKqA8kageDRtI9Bckey+88FU+x61phDPPpRPcJoIlRED9JQ7cV2wSvjnSdhBL4e4i4NzO1faJVxp
# DATA znP2knjOLsrrfibUHXP7L7dju2XOTQPpHFs1yaI8YqfWRnL3M6oC+RyJpp2nDW3ve7wOivdqK7lylvdaGdFNRO/VlKvbjDq2OF8w
# DATA Cap4vpHEZmdSSXxHogZ5MjWOi8zJpKh9yiE8BpTbyPxlBV3yFqngSyELSMFgZ4QkIS1qYa+pNUqfm+tkpqd5KS3wD+DpmhwBGiiA
# DATA cdHtMVLglrKgBt8ozawDIycKszoTFbWVRD32mZDFOpfSwrwH1reHjbjQ2zzO1QfZzCaZxdtVoYk6yRq8aBfq3EIOV14m49EOwpmP
# DATA znzc2Xy065pbh3XrsE9oNW40Uq9nHfZ94X7aStEZ8fDpkCpughLOe39QvfjYYG6ZU/2U4bXVrSvrhdlCUrY8tmlt0V7esFdrNt1f
# DATA cLQXlhI2PZVz/+Z82pueKLopi27WTc8VvWdFr+DGldNcKfAmK8QU1akf97k+yELT669p+UpVLOpe8Mtlz6mwxNU5U006Ly6C45C5
# DATA 5u/ZFpWnuffUqds2lbjM9Kt3oIjzpoLxMteAnl+EOBaa5kxCnaGnT5WlOh3Zb4lmejyRGSeb4JGeSRmIJLUfs1q1YFOBQqNn8Nxb
# DATA uiNB32IPz54SCOEJgDHZ1VOfwBKXvkfWHfviWuZ95RQTCHdjgUY9cWu6WnDZvHG90zira9neQnA8dR9FJV0o4fMZ4C+OlWzBAVkK
# DATA aTrOsQH/h4L4fXv6Df37x9PHwPA99vCNsXzfgvX3zelXgPKt0gH/9+mfmPj3O3X349OvPQYF/vb0D2f/1+nvT788+wU9+wcV6NcK
# DATA Ifj12S9xjX779uwLj76ASCggQJAJEQd5DsBC5gb+ycEAnwerP9d3D6ITsh14Ej0LIV2rIADo1ccDyEd0IdmlMSDU8WFV9q7C6k67
# DATA zDxQ3XNXd1q6z17M+DVoQhweGRk98Z9E88VsKwLwLqQuvP4ixWYXas8OAJiz93UvcdP8v9ViuT76H1tYTFjJbs3VtyLP/Fa0jGZx
# DATA RNaGvv9tdcGDyhAQ2tPkijGArB7GSOjFnMd/dUaLmpgjAe5ahFePAqS+Bovg1OYn8QCdDsPgGeKM7XLJ9AE0dCI+uyymPAxW1ELq
# DATA 3HpzbGFYsPS//JiqzSd674muaOJSJUucGTeYxsVHkxUs4O7VcrOts9LwnhYccPfEOEigsxCuzkLQaMBLGQYvhxPwxoyCa7AJdjIJ
# DATA LmwR3KxBIFW0mB3GDHhmWtV1IAGtVKvlrw1R1HAxdl/cX3pHSdhfhAr6l2arD5AxzK+xMWowvyixlE2fWJo/ZtcT1tpYFjGdRT2M
# DATA /MYU2wkOaMZ1VuamBKeyj44ycAB8GVfA8nRQRuXkfpbqUMWDii2Oz4ZiOcBHxwQ8FQfFVkPyZwldSnktVZW2Mt9kkZAjyzea7Kt4
# DATA H0QAyMkF2bR3bwEzJJkujobeYkLFNJcz7Pzi1GEEHUbQYQSvESO48zC00yTpogb1jc4RLjNFuMoZgqMKOqqgowo6qqCjCjqqoKMK
# DATA Oqqgowo6qqCjCjqqoKMKOqqgowo6qqCjCjqqoKMKOqqgowo6qqCjCjqqoKMKOqqgowo6quAzQxWMWlF/4F+SKui3g6gePkdUweIK
# DATA 9E5MwTw8r1O34HmtqoHntfL52u9F9f5gDX2vGdj0vXpG32t2NuZtVjBjv9r2Ar/l+X7da7e8TqPsNwLPr/tUXnQ1aHntdgHL12p2
# DATA 2t32OixfLsq8D3M1vvRCC3not0x8G3nAZDVq9lprng+CIHu+Vs2Qie3dnq/JK1V+NYIsv3Z7vt6w4l+z8nvH9zfaFvKxXmtd9P1+
# DATA 0y5vP4t/bcf42/VFypYfr+/2eLNlJ9+GPe6Y/fKISn6zc9H353OvusPrLwKJlEaiIZHSl1mQyF4r7Lf8PCTSPGIgkUG11m10cpDI
# DATA oFtvNRsZJLJX7Vf7AwOJrPea7XY9g0QO/H6zPbh2SOQE/Xk5vb/M1jnkCOVxdAXrDoHl6tA2F9sP5rXaIsyZPvIyms1gWr9mD4vK
# DATA cDuYCrSL8va9FYp9p7ZydiNW5iKqFz0UF1FKUN+jsuThrrlWaVpUQ8/OFnWbp3e15PNGz1qxTz7naC0AHbfsUFD7ESQd5ZR+GEcH
# DATA EL3cTGk0+VAqJHeL6Vcs5NLW8mJniikysQdXqomYT8EuOcUhOAqko0A6CqSjQDoKpKNAOgqko0A6CqSjQDoKpKNAvmQUyFWI4zg8
# DATA ug1Tj3p1nDGjJN+Sr/okCzJBIRfftxUF0KpepaepLryDDZF7/v6rn77y7/9QYeLh3bU6A/zMnoQfzuSwAd5IweybcAKE83++lHDe
# DATA RIvn40vjcLIYhKzTL6e65DwiNeeZHH3DoapQkAvRA7qRD3+SOZDS0JYjJObO6LjT9+70/Tmn79cc4XJn8d1Z/Cc5i79Rj/Naz+iL
# DATA IuKUDyJnx71lWHnd6HM+ffmYm9DqlNEOMqomCgM+IKuszr3xeF9REnULnbADJBP000GYbs1cMIqWrUZeSXIcT2Tdq6pUJ3kVSOlN
# DATA Yr8N/7qZp2gGZbuqXDTeViAm6vY1E/ugsS7ygRX1di7i1Upjc9TNeG9HXV9U9WivHx0lEU3Vz0mBFZZJgX3NpKC5Nvtrdu77wZbM
# DATA 36jQqVsJarR0EM+rOqc14jIPke5MpDXrI+45sw/zpvn6JkOvinFkvbvMGrl9A4vsi3y+FHeUzqUrkScFz2iqRBYG39xdCsox1y9p
# DATA 3QHWr9ChUT9CRqAyEDHfm4nZ0I8x9+PHoCHMkhon4VIGHilOHvtTLaxxtAhpxJlHEUuDK2GLz6mDI/MLR+uVKMiaGO0g4PniHVgv
# DATA jIrOsnaW9TmWdcFocla1s6pzVvVmttKzpHyVbwWhyS8jfvUj8PeM2hFWsTOtI9aTgUu8ZPSbBF0cjeN0xhI03seGrsLGO+vmRPDM
# DATA nURMZi15es8GRqVohmX8hB5B/Sla1HmC44rYlbmPhv53YiV9NJwm8c+mRvJGKfiHXhoOwNeJEjKKWILJlEo6m2YK6SxRxKJRahYR
# DATA hemSR97hdBxBlIdnE2T3lYSTIVI8uJdGaxpYY5gQ3FmllFtYRVBq4NiqsGHKkLNt+pGO+3sQ5sl3gNg6oVR7wIPMOkRjEy0mIRs2
# DATA VK8q3hvxZIo6RM9ozK42BCbRgzkbkrykggxS/eg0hdtK9bDKBJIqMOaXWaDQdcbE2rT9pQ1GGE2PdAo/wolmKTepVrk5W4wFWah/
# DATA xJlYkeEuiITXaKnU8rnHT+9LTcvGDb0pUuRfU9Z/HUCqnROhFUkZesq4MI/PggG3jeydp9sS9aHIeUmriJZKMgsj9WzMXZikUVTB
# DATA RH62m5UHOwAz4zScG8GwbDyivKAKS2mUCafSU6Iswy7XEfaXcFXGEZrErtDLFL5xjs0DCmBOxmHcBw224r015SaJ4c8ok0EEThmM
# DATA A3R+iRWbFQISW1bn6r6auHRDVdgLS0HfrKcYJqm5IoPEUi5okX01Ocs/zz/mp156cSo3raryFEj1Z1lfxsQCqbkZ1F7J7D/R+3xD
# DATA nhiFS4UOz5sqKfWEV/vOgIdQxvX047H0P1f7BmxTvPOBHjuQplk06cWjq30L7+F+W7cgvYRm96BX+76GACwGkdkzRA2PbckJtbb8
# DATA u24tRtfGoH3x5leOROumVrtLBruJ1As/kbooevbZkhA2e3qvg2FazOwrJ5iuUTo+n186yhEURAOY3ZB5XeEteN1nS0f5eZQQ3RG3
# DATA 4OU2lmsjPJNblXwxk43KyuQ4m/aWvCMoNGdzGszCvBATYGy1MvPQHk2Bbf1YUW3FpCmdF2almTeh4EnQ9rcI6OZqLVkvx9H5QtKo
# DATA k+NwpkEOO5XBmhL9MInYo55Tw06jNNWswpfIdMsIV93wfpTk8Fb/dPoVqFNnX5x+oxhUv2fM1Zdn/41xVf/mnf0NMFOnv12FW/0j
# DATA aFUMpALH6ouzv/NOf3f269M/nX519isK9HHJO/1XuuWP9P0X+O6dfmtCAzVrM/DqF+Ba0X8d0+p5INlSHcbzcDZQBWMJ7JBxzzJE
# DATA kLUV80jQh2sCcuWqc8KcTFwaE3ZacL80UGCevlyaoo+T/bXCyKOeI2VP11aE1RvYQIt2EqGzcAAr2wCVTuCm6VXFErk+dhUkofuF
# DATA 965FVnEVMze+xRXuemBVNOrN1KZf1FJsEp72wyXvI6T6cT9ywKrzyu3KOVVvoBlwCcyiBGdFWbEex/EGDNiW05ce2e7QMlGrINYW
# DATA PL3eD7H8oyTqxxG80WAUUJ8aJfB2Zcspql+MJ2QOLSSHvfEilf5MzLClUL178SxaoVjtUlM32zOFpve06FW7JMJxq5wVcGkrQGOq
# DATA LjH4vxSepxsa+K983N9p2N911L+pQV8qYz71ZpB/Wo3lOuhT+SR6w2g0g3VChgcQzCZyWYKT4XI+HGNFVpJ+IEMthN5xwmXOH4CW
# DATA RrbI6ih1mKAZvUsGfnhM42SqsyMRaTPeeoA12WTBWooU/3FsuEDb2VNqdwQ8TBGWqCM+0yUDMcd+w2AuLg7LIGA8EY8FqZgQZbT/
# DATA fs684H2AehOFQgHxS1hAAagp+gd7KmDn6TXyxXwKeagek7ocYMoBphxg6voAU+eNIzvNZXY3dW/Qar+M0X41NrsjSTmSlCNJOZKU
# DATA I0k5kpQjSTmSlCNJOZKUI0k5kpQjSTmSlCNJOZKUI0k5kpQjSTmSlCNJOZKUI0k5kpQjSTmSlCNJOZLUM0OSatbqzaB1SZLUYDBo
# DATA 9HvPEUkqv/K8E0fKzpSg6dVa7c/L9bLfbnt+o14OqgH99T2f/ql3PPqaz6Fe1O7WGqs8qE7LC0B9qnl+tT0u+wH9U1dfCyAoyuRq
# DATA r7sOBOV3JGBKf0wDt0Yf1Sz0Uq3RtIpecZAESpQHV0X1MGpEKxGtt3wvaFOyG55fC8a1dtmvN9S3lXhG3e5gbTxrq/Wr2vDqjcaw
# DATA WfXf9+uBV2/7w4bWi7MYWI16EK0LcrXGNusU05r/4059XPWCRpn+8dvjgF5DxdLG53LQpi+rPxRe2m43a0Fvy0svgjqSFqJRR9LY
# DATA LNRRt9ryg34edTTg/9moI/oaDqo51NHA7w+6foY6anUpq0KDOuqHvUankaGO2vVG1W9cO+qId5iU2fSwWUIqsvnZp4+R0JP/UjO3
# DATA JwM200hmBtsgPzxyZW/egT6Uc8I1jRNOlt5WAUVW2KsOeR5hZdscPRTd3xVOpC2NoBiAd4Hxestj2wfvjRAiqwRtX6AnJvTm9BQK
# DATA t4VSbamizefP5uQ4kpAjCTmSkCMJOZKQIwk5kpAjCTmSkCMJOZKQIwm99CShgeII8dErSnDp5Pbge3JpuOzL6iFgP2TclFLzUxqy
# DATA RclXl+bqMqIeWV3W9KF3EC4ThAavUg4dMR/oE4qhXDzJg4jU7/coeP45XfvzuxOIIsFYoPfxfcu19308nYcjOd/Hd70fzocV9hvs
# DATA DV49eTV9dalutjlD2UkWd1TaHZXOH5W2zjW5A9PuwPRmKb9n4CA1zqQOsmoeLr0Qv+fkzeesfCL1GSVgJMJRb0r4GbJ5o9H0ZPtZ
# DATA 33H8gI8fz5LpdKDPH0Nn3DRUGn+xFWWRROkTaJvTiJgskZQ5ZQnSp49b3vXSxQydatRXLTpODfmILBsFNkpowEPthJzeKJ5jEWdK
# DATA k4eUlbAFZNJLFuPuIbRh4gmfx07NoeoBnL3HfH73E7hwcwomCWu6i4J22ptO+YneYgaZbTnXvE1B+03YEMlS9tF5PERlSRtAZB0q
# DATA gAiSS3USRf1Ud2eS3nSeiLlM5Ticjvp81hUxp8TSHJjlwFEqA/x2RFEeLVko3GSbKTtR1mGZdJxK16ronAZM5EbTOZJOl7rTk5EX
# DATA jtIpHwzeKhH+DlVvbjpybJveGiVW4bFgc5etTc4ufXOc6lP0J6iL6J5Z3GeE873oxyseK6pnPXkPG1IiyKPHIz6Zi7PxacV7k9Wa
# DATA ue56GlCD6kCRR6hIbdjHRiAOyxxDVKr+4fw8UXfOOY7zCQ0kRlcQ21Fx/t3DURq8jJpOOObX0UDHpaMk4XuLuRQuttXM1Glg0Yk3
# DATA 571xZRQrCheqxc8gU89wnNQomt+X8MS/wiGSaTiysyQ257nDZHw5XfM3RIgaWUeN/8LC5miEV61s/hEyH4U3gHNaeqdrEDTP2JYi
# DATA eISiYEPUy/QIrkHT3CgzslEzUW0P3SzGvGuQOL/L3b6xlZSaxM0pgb84B7mzQNyMws0o8jOKYpVy0wo3rdh5+rBx+nF904p7yIoM
# DATA hyPR0VOKZ14b8CYQpeJIo8vs+fL2js7DYuoHTIdlLmR0juplgKTVzVjPzLVHt/xAf/H2vnteZO0HTYRzFzOKZ3tdnOsNK8qdXQmq
# DATA 7G9kQslovkMs1e0Z4lV9z5lUK1GzM7OWJ6RuiZo4PennnFdyh0jqB00szYXMrq20zotosC2iG0GoMn/FaGW1tOeXhipNLU7zYkdG
# DATA s/Qd6luodXhHZi5e8prt73qm3npjMqlTr1ZX95zAP02zfJpIR0cJOkp+SiOzMP0WbhbfyN0Rf1U6bDIzNZDTmNVq457p6vDG6IGs
# DATA megpA5bBMKlHWAUpM5bnsvoyLWCbCqtMnpZVCEz6s2mJxE6dPoi0CtoOlNMXx/Z29B1ne2/35jtD+4U0tC9K2XnKQqi8AzjbILtq
# DATA gNoQGhYdDLUH2+iFShI2U2ieqnzqcyEryP+9YqZRQej1qolGK1K5a3lGO4jXWvuoMwlbfIsgXDkNByVD0GEra5EOlYFVqKfYKS4l
# DATA q3aLvzas3XknibFug12K7EWkS2DUxw9gw7D3X85zMe0wzps7NIHELDBat+yiVDVFyFT0SdVBBt7CpUyevAFD01LLo2qsFhNdO973
# DATA sGaFmJN9V4i5yO6aRRWKHa9fmDYhGqN6WUYxSHGcDNuzrdUilk/lpSecRdwSYTT7HWPLx9omU6b/cnzvYSVILdDp6XOUF0cN8wt7
# DATA vGQyMqt+FEcFn8QKBBbBNkeUXrYuX18a7U6LHESGWw8cHosd9PenX53+4fTbs5+fPgb05/T3Z79mqA/oQT9nhs8X9BvoQr9ZhQet
# DATA PHz6zdmvgRv6+emfzr44/fL0d/Tjr5hB9HXJo09fnX5dpiceI2iP7/mW7qF3CFpoI0yIQsdbvqQ30I0OKPTsW9Q/gn4ZrxNzb6Jo
# DATA YcuSLAjiknS0andqEh2Bv6zlnGXhX9VXM7gnLNqco0xTb7yVIfTmMBRVA0sy3HGELOtadQk3TRJaVy7XRxPiDQHD6czc+Im6sJ4p
# DATA NIizbvqdeG48wVdMExKoMdsL4iuyiD4vO0dolxK7cprQXU/A6wCBl+eLbmRKXjz4MfbQjj3ZCV7x3p9SDZgYECIV4jH03iHpgTUC
# DATA 1vCAWRaqzS4hPo9k00cC9+GYeYzirGPjS2CNEIktwoO2V8nNRsyadva00EHbk+CgQW6kv8hIrzlBlxzgXw7X2U0N7tcytu80tF9s
# DATA ZL/+gV2q5WoOZBtdb661XAcoKEsZRLQogHQ1znN43LBZU2/+0/FdmLTzISfGiegCBAEm5t+Zb4IlMKatqC2h/JZxOKHUpSbdkloT
# DATA vGCGxjPqwibznbBBsK/mOMiPfKCQBgn1dtmgH8tyv17YQjAsJscQI0MASiLJKoNEXgpQuWSN9FNgfqYDQRfjRVQRvXtzJDtmj0c8
# DATA 8KhV3Rcaygl1FNgziDbIGwwS5J12iDp6kKMHOXrQNdKDdhtTdoSan2/z3rDxfhnb/UlNd8cOcuwgxw5y7CDHDnLsIMcOcuwgxw5y
# DATA 7CDHDnLsIMcOcuwgxw5y7CDHDnLsIMcOcuwgxw5y7CDHDnLsIMcOcuwgxw5y7KBnhh0UVQfVQXBJdpDfrvUa1eeIHbS67rwTP+jI
# DATA JJl3EeZZM/1G1B9UN7Fm7rzWixPY/wL2CSQhCuzTYpEGljfwfUUYyt3erNbPud3i/FDYHt3j0W9lv0N/q/Rvp/EDuj7yO1W61vQC
# DATA v07XmuVWpxzUg2G9834AYFGrPWzVx36tUa43hs11MakHmyKuAEa3jnIVqB74iAy9YVz2veqxIHq2ZGM06Haa6xFJ1ZXqSXFuBNVh
# DATA s159H6mudxrH9eq4Xq2X61X6VEQQdcJWt7ku6ODiNCCp85oGJM3HogFRMnqtWp4G5Ldq7XrHpgEF1Xq70c/RgIJ2o9YMMxpQd9Cv
# DATA 9/uGBtSotbrtKKMBDQa9Qbt33TQgZZSsd3zotBZsLTUSYeNaebsV4tHNGHaye4vgHzNRWjcp0m40zHVL9Uqd+T8B839W16Oa+Uhp
# DATA 48bqpsV24YRQjodJ+QhTY/Asqv3oqGStvdufvaAze1D6Tq3aaDW77PbbL20OqXPBoHSU01nUuyiVSNu88B6umFTWitzmxXG1FC4+
# DATA 4XJKP4yjg36Y3N/MHspyuGRHfbPNUTB7pQ6x7eRIQo4k5EhCjiTkSEKOJORIQo4k5EhCjiTkSEKOJPTSkoQU6edj61hXdp47f46r
# DATA iOERbpCc8qY80nQh7AhAMwKdpzeuMMznzemYBdBXDnnz8TYsJYlaVYiDKtOJOr6mBWnzB8WkjcpETp+0cGec3Rnn3FEbd9TZHXW+
# DATA 5FHnjeKD13ME+p2YtS74LC27IIunZ/VR6GdNbuMm9LjV4IKqQ/VVSYYjlXu98XkSzeZZ02FlV4xIc3utNnfDFmn2/WpeprmxReqa
# DATA Bz9Iuqjeiy+8JrasUVGWezKBa/3Qa1PuTG0J6SYv93xEfZ/CC3E9ee3WVIkErnmiydlFY4t3y5sn0X3Wijz3sQa/yDYDxjBoWD45
# DATA /+wtSc0OQtVv6/qJKuuhyj6/KtXvR2G6gGg0Dtb2wiQTqL43F0k+6kmm07ncIMeaIesTHkHsGf6oExqzKt6PeHAbRcdUadABolMd
# DATA q7C5GSs4zTQxwkPJlMzJivcRLwCIaSQPsN6iEvaj4WSJgqaCiOc5+WrAtHLH9uUcqZcscMYbR65DHLCHhqMZz6EfSBYb1Vku/JRm
# DATA Z4t0Fon+IStmh5PFAANxgrmUBAguUj8eDHBl0WU99RjjNAXG2J11tp4SIaAkzHcWuH5Rzvk6eWtnvlrmq7NXXwp79aLa1k9ZsofX
# DATA tbMF2O3a1ndpNGKjkQ1ItmPTTIqCOQrpFo3rmxb7eS70Lq5D1nq1Xl+5tPVaTafLyltni/7aHBOLQtk+EciiXOcyUWs2f5Zk0ghQ
# DATA k5eC6HUV7w3RDaJZkojVROEEJsonEBESuZcUgxtjRoXgyNUNZhRZXbEWfiYbbko2Dxl19+kNmhhysYrzQy3EYlSdjDv85VI8yeWM
# DATA M4acMVToU503z3nz8n3nRivqKQsaMg8Y4OLpaCQ6+0Vgt2onYZpJ+FW8d4TTzVbSOnm+nJbfLJn2oj5o3CJFN00+X0Tiy3kSPvfd
# DATA 2ECdDY13TiOoZgKO47mgpmUk9VjLhWOw4EZ+FC6OaNT8iIZhTQsscQBilshyj8I7oMMIBwM4xdhVkrk8zTj97gTj/Vz4tQtFi4jG
# DATA 3agPEbR+1E1oRBYqMg+hLAKIHUpbUdYy+mfyjIIDDqkqwA/KmoLKNEi1dQHlOPhrEnGWKvFpsgH6o6gbJhXvPdhPiCZVUsrcUIHA
# DATA +iE6GCARuiMRXhuyMN46IUP+mFqqheKSTUG9/pwKPh5A520cYe0v7m2FkQ9Z1Zorz2QODw57kU2SPwGUYzoYeEc0ZOkkyj5Jb7Sg
# DATA TO2FUGzkegy8engSLsUxpeOpyjDVbh3OPh4HKBgVc8qXVBS44V9iFe5DJWsIKcyETxaoimuqcw6sMUf9Yd6I16UIRBu9zirVPNLI
# DATA 2AKZcOaDZ0LVEJwyLYvMmCklPgaZhOWf4hH9XNJ+KE5ABtvphUmyZOXGu5RnIfvtVEBCmBd4nOb4HIcsyZdl0gdRzKkSP7FSv4RL
# DATA 7mg67VvudnnrlBoajYYDaWv5Irwc7Bttecmqj9THvH5h2DfidtWwb7HLY2ngSr8wngAcH/WvAfr9Bpj3Si5UbR25Bsb3JwUV0mt5
# DATA E8O930PTkD6GxjXZlpMKMedq38angD4xlESsEM3COPHuw1scrqbuOoniL8ZUx4LLTMOkfwTfuo2X+Z8KI/MtQ11Ah/nKO318+s9n
# DATA X5z9epUn80903+9PfyvIF76LyS+gwnx7+kf6+CWzZB6XPMOXeXz6h9Mvgat5jJ/K+qnHHn39UgdFt9ELf3H2SwWXoXic/Y3HjJnf
# DATA gk0DCo2DyjwHmMaJZnat+OJm0RQIaDVyz0Vg+k09XxO/xxFv28Ygp6BhrN3L8sIZucsMfBQ9PRQuJv2tlJm7fEv2ZseYyc3mTM9w
# DATA 05SZ1XK5PsYMJ9Dc9X0IiVNejwbF+/rQfjZAL+z3nSfh8irRMtQGUrKxExEwp5kGrDGeiaEgHFxme1FdOVXGdEL9mMx4PrEnpg6Z
# DATA r3gKIvfxA4/rhfcRbw8Qt+0R9keu21Qu7ENotGulb5TZJJqzpjn2ftAYnq4wZLbVvM12ykobelr8mG3Rd/QYN6Q/0ZCucTKXGslf
# DATA Dp/szY3i1zCI7zSG7ziEX/cILnWxmOxs2+RTbDHXgZQpJjQjyxjNiSzmlJtRqBAzcL+x3AA8XRMq0lRWa5EMw8+QYRXoieM4YVwM
# DATA CktjZSjlYYqLODJuiMJYDZWB9QIQmSWsLfbtSohHss0M0wT62B2Jx+0oifg8gGS73uqmfOs0+kMKgb+fyyM5xPjPWZJYNkMeMxIl
# DATA DhbjYDEOFnONsJhzxozdkPDnWrY3ap5filP9RMa548M4Pozjwzg+jOPDOD6M48M4Pozjwzg+jOPDOD6M48M4Pozjwzg+jOPDOD6M
# DATA 48M4Pozjwzg+jOPDOD6M48M4Pozjwzg+zDPDh2m26t169ZJ8mMFgEPQHzxEfprjmvBMdxs6WWtXzG61hrVU7Djr1H9D3fI50W61W
# DATA vb+anY3A89tVytDWcVBv/oC+55+jutnuKi4Ll6WUlRTcUjgsQU5Xot7Jl3G9XohIN+q0igEGQe2yAfarnaDVXAmwHVxtDGt1/2pj
# DATA WJeqc3UxtAuFyvIK8tAqlAsGuKGUrUK5khjahXIlMbQL5UpiaBdKTQK/upZywQDPbylXEkO7UK4khnahXEkMc4XSqF9tS7lggOe3
# DATA lCuJYa5QriKGuUK5ihg2Aqstd/Kl7NcKIaoLicr94uDfjGoFFFezUw/ra2Fp66BjjUbNgo5J+IlBgllGig51hZ8WNJ4sgEa7YwXQ
# DATA 6Fw8gFwSOs0nTMJuAVyEZyY2muaZibln8czCerNei/I8swH/z+aZ0ddONMjxzKJ2P+z2M55Zq9tsNpqGZ9Zv9vywnfHM2r16GFw7
# DATA z0x5PdSGBjMTEmc82ZLsoLC8F3qR2szP2rxSuWbRPx9ykWP2/YiM2DgsSUwKe1HWBGc7InmRJx+6Wvc9Pxpm+rJ+l5y+nSbHR9Fu
# DATA S0WNXRanrVCLq862z0TXkbzbOZCJ/MrqoV+zFonVvX6Q98Lo6sp7LIdhf3rCCzFYcat6us5ZedthhwXPis1sbsN+Oj2JVbld3cxA
# DATA s/P0HI+GlVuFOsmT5cCB0BwIzYHQHAjNgdAcCM2B0BwIzYHQHAjNgdAcCO3lBqE9VLU7poK7rVBm+EyJLnGS1EUc3UNGyO2iunmb
# DATA OjaqM3uoWvHt6mH8Gj9xGL/66v5DXOTbDuPB3kk8IeuK7LDlbD59HUb8R4BijH/M4ew/1C1odptBawwC2asHnXqn2Qo6zVscpf3v
# DATA 8R8Vhe5t2IA/otl7LZCO198/7E8fyjuKr9jr7h8+YtnMve5Pqp/duU3v2j8UyTdc+C4H/ap/+CgiY11pwVlxEf4bB7in4rFPdyv1
# DATA 0dmCRj3V7T2S6KFy3FY//3QaT/a4t6IcBB8OjeFV9aMs0O7thaUuFUf4ardE1mNmyavUjuLbG63ZUYyCGcV2hbwtzYPKjd4kaaOZ
# DATA I17LNr7MCHCAHO1+hq0Ek/7eKN4/lDzK/86r0jRxV13xHb+6n78BQ7CKz5u4tyKnp6myPdLIOnP00ymrOGWVVWUVcxjYqas4dZUL
# DATA qqtsFMW+BtWVjyDHpRVARlPW+2DNLiO88nSFvG6CTsemAF0VT5A3HXBizsHSqYeyHkl9z6nJrhDpfAtI17RxdP4WGB2bL6j6+ID5
# DATA B4qiAKNT92QwOv3QCiOuKUE9EBNpM0uOx6S34V0/705f1IDJAj3vRlbY/fgkGlEnes69QVXdOyETuHDv7ug6rt5o5Vyizy217i81
# DATA o0HGo5Ssh6hvpPaMvA4ZWUYWR8z3otQOk+R2k+1hERsvnS4SsHwHglOB/rZYjdBwyPh04rUgI3GiZHwoiUtPHbo3YjH0zhW1mGHt
# DATA jq3/Q2mqUcGMdKGwRWbnprVRV5XAaCfa3IugGJKNJc7odEbnqtGZWRfO6nRWZ3quPfnUtP7uMWqII8kubiBHUf2N0WmAZOO4l0wt
# DATA CbwFW6hK/y6k1jXpgW6xqn1nBsWsRanBUENKWEquNx2Po6QX6zGQLdckwkoLNi7srP3HKZvduSfequ4SPrMIu0wwjBqAkrB/aTDF
# DATA Xoo1+lvqvNuqiarcs6iJ/EkZp8rm0D9mBpC5wgefgU6LOBwVP1luEMFBHfm1tqfx+YITpD7nLU/rDtNR2k+tGHZwmqItgDUl98Xb
# DATA 7EBtnL/FBtymu3pTEDeouRzzzW9mXzc/w5UId3+ID1usSxmYtYUnLlTbJMEgscW8y5Uw9nxIg1ZHOzOkA3VKht3BHmtZ3VF5aedF
# DATA AQfEu2FMOxdnMNemZMG3B//xxf/dNKkoRlvlrDLFlFQlVZBkvhRjjOw7HpnA5NGWJA9CNO0rw+7q83zRu9vvQxqPnhYWUA+NjWo/
# DATA TxSZnwz2Ch5k809GRyaiaGIybFN6S8V7I5xkVMBJXyal8tM7IMLgJbUqDbKGEqSPnVwqXwu15xLZW9+cvbm6KLkMe1lseErIPBzp
# DATA fL7LPBkaJGYlyTU9seZcC7EJYB6PIxvKNhstePZM88uFWPRMQFIefe9uPEZeDchaS4eAVbHpjUt+gK+zacomesV7G/BFvKYfp71F
# DATA igLikGRR8ipy2bS3i+bv5rxVLVfnKnp86nrn+KDz9C3s7Qm92r//Qw2spD7lCRYPJuCZnwAfRHVrQXlHZSFT/NTzqUA7cFrI+ksv
# DATA ojlIxfuQumyaet+Vii3VFwQo5iTxeUUP7o1D7w37DpwhFHcJz6TVJq+K9wP6GnFFpvK/sop86Sze3kPksvkTGmhpkkFBJDqPjTk7
# DATA oIZfFj2njAUG7UCqX6hMM8lDWfFJpS+Qu1FJ4acJFXocE0J58ANol+JkYMq6paEJJJxoKFVJXka/YQlF4saZfhSL5Cl4ZMfxlFqI
# DATA ejiUnufZ6DyaF+o8/ssi5pVPPXjrQpAMpvpLYxwqNldAtoG0YSTTIWS7l47iGeUnNw7uWwA64+lNl/VNtUcQCqoY1UWJlbsm7yia
# DATA S9FxFmIhMZ2OI1w4WkTcceDpeCITFeqX5lfSfVz/4Pcmj0tgIsWmaptuUdwa85OpdMiSteiNU0FoilByFCc0up0gFF2PWcY2Ngq/
# DATA NF1H009UyydbkFWd8U7qmnBakXrrYzW5o7DxxHiKhVyeO6CnYOyEdC+wWYuZmzdXZNnYNlfMFcmsO9TA1AKvFhKW8VtMRct8peY2
# DATA 5IYnhVI5j/X0IrhcstmWc7k4l8sagoLzsrz4XpaNDpRniqiQOyqwOlKObNaCN4rnOOLMSiiMxATFUo0m7ILJHuTzJJyxTxvB8Cxr
# DATA lZ/HT7IOfsiqJB99ufMadaTF9qaPvueO17XlLJ91Ll8uhCPpDos4iZUj6dJ+e1PUDnnbctLTUVEqj5nfzRaz5/JYA+awnuMvnB61
# DATA EjMM7txjm9xUEUCQw8nSrFr9YHoCHPJS1Z3XPb6wgHeKrKrXvTfp/og6UxhDMEIyS/h1TMLiMVe4SXois4c5Ntp5vHTM+vuxIrpq
# DATA NhVgtCHZZuDjQruMDK/u9EG0wovK15Z3YgZmsgOSsmPRm1MipdhfhiUnm3M5ZR63Tbn8R8ZS/guQk2e/8UCkPP3d6denX64SLgt3
# DATA /ikDXuL+knf2c7r2mP777enX3tmvzn5x+hWewL2PcfsfBIFJt397+ruz/w54pUcfvqDb/ii3Oo7lc2CyeSn7/RN1ANH09Ug0T865
# DATA J6h4slveSxcyYZUN+cytlQe5AWPM4MGEPQITmUYNMGHlBgc/GZYWhrx5fgvF8g2RARNUhkNY5k04afQ3DbAsFMn10SthBxxb3b2q
# DATA eExBl5+KT6gqaJ74SFVJVMEJPGJXCrTk3RLDMGV/DdA/ylGuLBgHtdy1BK8cb3kXdumR2CqGHV3ibrMPB5sGBJk+Swztt+LBIO5h
# DATA Qz62LcuOm0gzwPWtk4jCoJ8TcfevEC13qoObzZJ863paXMudEuEAl26sf4KxXuMtLz7EvyQemhsa3q96dN9pcL/w2H5jQ7tUy1w2
# DATA ZJjLp9ZurgNymUsjpuRhPmHYVioJQLDj2VyGwlmCrgecumHYjXnhb57qUqMnjo6wwHKfqkEq83iqx2qZG9NtGZnNCDyKqUJi+UsI
# DATA fykU/5JdEZfIRsMExLSB4j+irh5n2LAGotCOOva87XUFK6lqUjlnLMiCEMeSJVIQCvIQGYCVz7Q8i5IyW3VUAosx97KHlpmAGxHl
# DATA MhlsG80Gx8B0DEzHwLwWBubOA8xOM5kL2MM3Z9pfxrK/IsPewTEdHNPBMR0c08ExHRzTwTEdHNPBMR0c08ExHRzTwTEdHNPBMR0c
# DATA 08ExHRzTwTEdHNPBMR0c08ExHRzTwTEdHNPBMR0c85mBYwbNWsTMrUvCMTtR5zmCY+ZWnnciY1qoN7+RURZreapYq5DhNfldcjyP
# DATA LKu3m9XWmgwHdrMZDOv1cble9/z2UFBnFnisSCPLwGO1Fehb1YprAam2Etdqc1Ncu91muxGuxDUIKK7t5lXFtWPFtdXeGlcFs1sb
# DATA 13q3zb/m41rzq15A9fdq4lprX0kdaPXazdBfiWu9epV1oN66kjrQb4X95mp9rXeusg40mldSB1rNdrfVXYlro/3kdcAKjkKrN1vD
# DATA Zq167Dd/0C7gcalD7TUuB7GjvlRD7KRbtiB29SZ1G+0dIHb9QSMPsatH9X41g9g1Ws1Gq2Egdr12L+r2MohdrdNot4Jrh9hhD1VZ
# DATA Vjf06Fq3+HUWra7NNmd2/8W4dEWnay1bam2K05VD5nMqu/lSm9t8qXpOmAW6uiqjfM16moGJgppydRordDj41LDgJP+p8e+GCxdP
# DATA qE55bSHDSWWo5+l0qtaso+xdjhgnKwZqEXdtERjXXtFfsBE2Z5XAFtt0tcY4vpzjyzm+nOPLOb6c48s5vpzjyzm+nOPLOb6c48s5
# DATA vpzhy7F6o0LJsc+TEv09+cqH9+jrLf2rgObY2Pz0lbfV8b++OQmJw3pMMmMmWy+KR3scOpPVRD8zrXxK/5vcneM2CVb9oABs6hvD
# DATA YXS4fZpwe3yCZ03gt4qhcDDWoymPCAZ35nQQ3UH7zQft3QH7F/iA/UXVD5+Zg/eZY2u7GiKLvPFp1gmNUGRZQGB5SN+3aSE+3XP6
# DATA z9mJ1fPUdzJH5XVoIxZUCK5YGLGo43COKuJdBehhMQTKVWpDKQdmpIU+XMAbwzsYvKMFoGDdiNlgoaX6Dd0DmqxjnPbeoatTiNxr
# DATA 9UORiWJEg1JXoHo71QLOcqKcq7oSb0D285lynEPvSoXA06hz0YOZTCuUynRR9XCrklKhycF7bcMvWHX73pRGuqE6rS6bX7X49gch
# DATA 5BaNTH8SnYQJDtQrQdGTcCRH80NVQb0REsKcBHagx2EiwhQS+fx56HnIIqk/XMyRJHMIuqhRvhpHncuG2jCRkmCKDXcQ2ITh4Us/
# DATA Co2UepiySoMS1goZT8On1eP5lui9C+rNBSKHXsREzBLS0BUJApgpFX6YKIDBdJQqHqOh6XAwyX3vBL0Qxxen7bdE8kN5zZpMfIlO
# DATA rNuhOBvZ2chFG7lQq5wslZOluox1vNEavza5qu/H3AbYSAiV0JNWsKEcu29pV92wJuJNwIHFucMQHFiPSYScg0rldjywfsz0TuZC
# DATA RritV89DBNeqYsjuQAkWrxOQvcbBxJfYJYSXnxNh/byJsLmQRbixPsISRxVlvxjl6uY4s2vMrrqoWnv84lvimdo/N5vzFGb9PYtz
# DATA sDbOjctGWTvM6Ib31/vczolxFoCJtHXJyuu10bZiraqPjnQjF+eNQOQ3FvGob41o6C2eXy7y+zIMy+gezvjoDS9g67mUASdz78Wn
# DATA RJQ6lCR/SA9F4HHd9QbRCbu02XE8Nx5V6GCtEZI/Sliozoz/k+hYM6+MBNiPVL+uu0IA10Jg0bF/lg3yivdfyVLo87yHekarmyWz
# DATA v4+dQaK6phmZ4sqWjpQbC6VI3symB6Z0NM0QDlw83zRle4GNcHt0dUa4M8JXHNUr1pazw50dvs2sfnZkY9Vgp5sB+8DQFmwVeOB2
# DATA aKwyrfA4G+qURGkpUzHlocYInEKvE3urMOog8JlIdmJ4VU5EtLmBAFHSRSyYGTkMsklz9dL05Oyl3LAhgd9FpdCzCBqd+46fvAs/
# DATA ecI+VDwh3tTNd4o7WaYQ+LSFnKzdipbzDxTbZ5+gnOXGBTGSH29GSOp8FYjk3ZznHi5tqjKA0iYRiqkATE2iI8ox459lP6wgseg/
# DATA A8ydlfos1ciUb6TbJvOYJsyyAsFz5Yr3ZpgkS4iyTid593gSMrORrdZ5slReYhZlxR7IRCIGn/l0ov3kavJgN9Js9Uc3kWx1yeyB
# DATA lFF+S/JN/moVRbrAm325YYZgnJqZyBOxQrOqfMFifntzMetGoYrZOP2zJRnZa8E9hi7o99DFwsgJhcmakMWuVzlSC1kvWgCiFM1L
# DATA LxJ4OpqejJYiCZ2wsjE6V4xFZqmHypw38KGDHJpe8YmKcHvSbqwQc73MBcvxoy0w46y/0i1W0CNKIjmJwGKlIWfSV2LgXJKaBJa1
# DATA 034c0ixwzAbqIJovaTxdII9j5bwKdUtWuDEzmedFFxpdMz5aapZwaPB9gBkp+9zYA4YFwliAa0/cNrcl9MbK9dJ98L2d+2CqsHO6
# DATA Rei6kTdh9nZ6f7nS/2q2jRQrrBoRmmYjYxiN43TG2tfee9xjhuwlGIXJEWSlocw4STWn/mSaSP8qbUU610EIRDLcAlfSLten6tnv
# DATA Vn+wc7eqxi6yryCvj6SGaqDqh5pgbZqkrHuju5xqY1HsUHhb+HQcxHFQlIpvHR9N4OqRiai2MOFYYWlwGJ3JLGG9eup1pZg5HlfR
# DATA 9nZI2HPRtb51oa5Vy7rDMOkn4QkaCO9OGMUDa6FaOdf0Hcp6iEJsC6XMgey92Du2PYMZDReWNnl6i3nFY5efWctW2wN6SThDnvOR
# DATA UL2fQnvInqxct6bwUiV6swDvJ/LQvvg+xQyB2YtotI97aR6B+dXZF6dfnv7x9PHZr+jzz8GzBLbyj/Tn5+BYnn2hL67DYn57+gf6
# DATA /1enX5/9LeMuz/6aoZh/FCQmB/07uvIr5md+zeRM7+yXZ38DgObZL5mOSWGf/uHs7yiIX9Lf39A7KQTc9HP64ff0M93zz/SSx6ff
# DATA nP3aYTKfC0cptqWhu1Ldoqp5HHR6IL4oHsK6ND0o8fcjbHaHF7UHZJ0CtRyH7LkKzRTB+FxDD1643rDivf1gNoL5Qp0pCguxVgZN
# DATA pg68lZ/55ojGL2mJiJ8jaNo+VN1n3DRBc6VQro+hyZXS3IWthbymrjyAK8RNqtrx1Nx+j796EO1ajCASdpUAzTiVqMB7KDsbI5z5
# DATA DcEPWkZzR8/cpeyugZzJq6S8Wh6PMdVFaKYCqO5pHvERtR7qMR/r996PwnShlm8pxxaAQjFdASVHfaXxPafMGfLm8ShSLuuE/eVk
# DATA IPUXo1Wc5m5VcrOlU2xrT4uouVs6HFLT2QXXYRdo1uZlzIGXYjn1xkyBq7cEdjIELmQH3JwZIPWykAs2bvNZa1PXweEsJJ8TDTc1
# DATA swtNZIrwTa1QnGXOMZwYI8XjtA/ScG7x0rNR/ssAfPptyAzx5Wh8ZXo/mvfg994Vx5mN+JbFQJFLs+F/LHZCH/vyoBoFhRqKrych
# DATA 8smanD3AC98Ut2m/rPz4aOdpyvvIPN7DJbaIdirSqITkij9K0Tp5owS7rUKzjObQmw696dCb14Le3Gms2WkKdBGj+SanAJeZAVzV
# DATA BMChNx1606E3HXrToTcdetOhNx1606E3HXrToTcdetOhNx1606E3HXrToTcdetOhNx1606E3HXrToTcdetOhNx1606E3HXrzmUFv
# DATA 1hr1fjO4LHqzOWgN2s8RerOw+LwTfJNCj2lY9HoiM9bhvOwthW7YyTI2qIsOFf8SNPP8wk5/ELVXcxlMwKA29IPG5+W21/C9wPf8
# DATA aof/1Brldt0j+7jcqZUb5Van7AdNL+iUW4Hnt+hLLV8YzXa70YnkHfk4B/UgizO9L4tzM8iiLGRRq2I0as1oFWXZ6nh+ozVst0dl
# DATA v0rRa33eocg2a+WAfmi2y77fLrfKjUbZr3cKtcWPepFfYB52m+EgDNYxD+vrklKX2PdUjFsWhLFuJSVfx/vtXq+7hsjot71a0P68
# DATA 3SzXKSW1jlelNLU9P6h+XqayqNUphb5XQCuGUaveXBu3RruVxY0CtrK5Y9WMap4W6dd79eYlSI3c9DSpUVqxRWqkuPQ6u5Aac1dA
# DATA agyidtS3SI1hs9/qZ6TGVj/ohxap0W/02rVrJzVib3t5m0lDA67l4xLb2DykLRkbSohUDvzCjLje/q6Hf8nU8NjcyILQ4621xCi/
# DATA sjm5o9c/sOK3di7BIUJQ2Pb5V3E3z0G0aXpoGeA5V6gq94uBFcX9lUEhC3nSoDyhf2vyb261qt4w2MhW47trCY9iLFKaZc6XLZda
# DATA C1jrEY4bUY3nVgZtT66vBZIpgV18O4dTKBqexRYmQ44D6TiQjgPpOJCOA+k4kI4D6TiQjgPpOJCOA+k4kI4DOQjRuG/7ZeEpyqZj
# DATA wB/JmtHIx3v6vPtJpPyZjHvcU7hIXMATEhSq6jvY6LfnM5KxNxb2Yy4QNVe1QpEr5wcjIrIQT1bH6eWovTeLo16kTyPijBz8h12U
# DATA R54DmZ28cafD3enwnU+HF49ouYPi7qD4dt3tZ+YA+b34gTShEo1PkyWW/GM5ZGmDb8yRR0s0FU1mJIc68ez91VPPOArKPa86Oz1A
# DATA KHIyMw1H0QXls42qpbgeuYnTzdMxXKP2OW+nnL2LcjbvKOGqiA+b70N/idt+TH+3aGbToDgX/OGH8vF50Ms2eXBBkcg3NotEqtwU
# DATA gcg3cIpzgGPdGJQyPUhslvHIcqeqgvPgOJ0PLitNeZYQ8BzFAznBPJ0zBSLloQkuKATjDSKqRyMYRDRhmcrBY06JJqI8iXbmZbPk
# DATA zR2z5G2tCUpjss6QN8IRdAVYq5ejS42JL5gz17KEw7Ki3gDeZXoaOcULJDyvA3OOhmb8oSZI1l8sJ/MR2OQqMka3gwvmy48354u0
# DATA KFVTFn22TLI6MgkTmpN6E5rTeuhnGAwK6VYsSEBmIIP/wKLhKhVNhFAGQYKUOSL0eYb+/nipjZunWEf+84515MPpgjUsfro4yvJD
# DATA q03PtPr0dDzAphFgGqgTmGF6hQbBNCOFMeqTqUGDWY8ybjScLnDireJ9jAkBayuwUoLYdUej8GdGqOMJ1WezrvCC+fPhFu1Z3alK
# DATA DtH82pvpS5JDHybTY9QBSjPNbo4ig47lTXJUacJFDyocdyfeYoLk6h4GAsEMRAWWaQTlfUhF8+LyU2w3H+3YbrhSK+UWC1nLigzj
# DATA 6QLq4wsoVYzEeEj4jCz8/aBi9fu6Z4HScixdKZtlthBvKNWF+utiftyslO3LotCQmdluEu4m4TtPwt2M+wWfcW+cTD/Tkm28j8Xs
# DATA aBEqK+9qufMaNehiCev9l0iu2VbXlq2U1uZQuRCO+FtR/mxlX6RUmN4UO4fkZctJT8dEnTS+88OVbZV6kr+qLmc9xl84NbnxfZQj
# DATA ewE+wawXVhzrU/WkCbz2L2QP8dFpHm6eUd2650nOaUdhW89sqZLqmzMczAaqLYbaf/zD32szgl85DETKTixIbx6NRjx1UaAJUfT6
# DATA PuzP1DsSKyucMy2iDxU2mrEMF+OuLq7QS4bL+XCsrFk2WHlucBTLz2L5sRgZps0QNbM0vzze8wiRLiWNXKLcSqJMcM6oAeoVaMEM
# DATA ZeiKkzBZ0dTNFyhDjYzhyMSql1BWywrGWW3OatvZalupb27txK2dXMJi22gcXqf4LgOaBkpHn8Xckde8EJ/T4H36gvDbDAGc8/Ps
# DATA tZaVpROxFdm27Oeu5dY0ZKmfLr9D/S+f/eYr3l5vfB7oXj9qujNzwawwyAGRIjLez4PubWR8teJvXn9RGwrsyMqlXWJrHjbRza6Y
# DATA +HauMrpq4wX9/r7W/51P57kqsffd86JtAjHRzq6ck81VK961rdFW5qtZMJNdqbzKJVU+4i0epimkFiIKNezOa3ImWMVZbU+2nWrZ
# DATA Jel/YkFVzWjsVkbsLQniCeFPYlsxSivrAmxV6h+lZn8JGp8xbt8XZ6pRambk8MkwHkVZPxFDrXaOvToJS96alQ5qzVEm3szywGqF
# DATA EyaubFyRrW9k6haqgN5p5fUVqs/0Blo7GF2q1fdQqhZjuh/bg7NwWE+6F06gHTyjBMQ4pxgmM17oZc8xUORwV54MIzHgs44LKYPQ
# DATA NPdrvLBFRkfFUzA7pNAITaeLGXU9Sj84Ly59i/P9ZbGeLQgXz9F5DmFzuP6BGVxfnf1CeFcgZ317+s8KzQU4F1hcX64SuP6JbnsM
# DATA QJegtU7/1QqHPjFg6w90j4ZsfXP269N/M5Su0y/pxsf8rt+d/XcmdOGkg3f629OvTv+VKk04csCt58L+Z+Pe2roBVGAyBd51jH6C
# DATA 65uxY5jUmkKenLokVu+jnnEiqt8nrBsuSxdadrukuKFHaOzDsIt+SmbroobNdQZi590IM4RtsK1P6C4TIYfaypn+Wc9w07StQqlc
# DATA H2tLaN+G/8Rbsq23Wnf+NKXi1jfmK9hVIrZCAVtpuIJaIJTEOLzWOcV15WitD0MyOvEzxbpRLVWrVR41KAOoi6p4H9IAYqweJljw
# DATA pGsYzrAWrHf+z8PuISIpOOrUQChQXNEDGghwtqDI0Dq3um02U/KN52nBs85NgONmueH9qod3zcy6+Kj+cjjzbnBEv+oBfafxfOfh
# DATA /EZGc6mNuaTbPrpnqQ1dByMrl3BG/KSK2W4nkybdYaoWzfpYNOvCMg+xk7hECY2B9KFGE1MSRjFYUpO+fu0gjEfwV/ZCsIqYLZRP
# DATA Fkbb0GT0mAY4vcAcT9IZkgQXKbWQXWlZWcisGZDK+yj+TGnirehDqnNwr9BFPlPOp83ZvzHBCh/PYRdMiJqF4oCd9hmZJWZBas6K
# DATA U4ruLcl4ewBPWdwP1Un2SAzDKMU+xDgdYh0zhFejJ9wVpCseYANibxiNQ493vjOFa8ZjkUNpOZSWQ2ldI0rr3DFop6nOjubzzc0C
# DATA LjMJuII5gENnOXSWQ2c5dJZDZzl0lkNnOXSWQ2c5dJZDZzl0lkNnOXSWQ2c5dJZDZzl0lkNnOXSWQ2c5dJZDZzl0lkNnOXSWQ2c5
# DATA dNYzg84K6vVq49LorPqgNWg9R+is3KrzTuAszliOS4czTtBMVT8nR9H02/kMr3U6m3O8WuvUV0FOnYCRVCooCy7VqrY7ne46uFRN
# DATA AunFCUtQqZc1LbZUjePJB+baeZpUv1NrNdc932js9Hyn22l21z3fru/yfDvqtkK/mAnjoF7zgqBZpord6HD1DsY1v1H2A9/ja2W5
# DATA Vvb9Wtmvt8qtlue3fTto3jBawHO1++1+Z10OMi6sUPNbHa9e86nC49VeddipFoIzebcSXOcSCCxuQhqBJa3RQmDVms1uK7gMAqsa
# DATA daLQQmAFFFArQ2AF/Wq/niGwgnbTb3auH4FFM6Ey/b7TpD0IaKzM+61yI42MeDpEjw/IGe6TtuGU8akTrANItGtlXSDeYvSw4DKx
# DATA xoCVu8OC2W9M8bYyxbMH9KhdnAeum/NpL2GbvYSyOgg/4ZrFtmY+EfmFAJkjevbERxly2RNmGFyzYlfEcK31+OiKmvcwbIJ2Geex
# DATA ig78xtb0i7+fk0/5FzWRHPYr5raebH7ejNPnvGbDFG4z1stU8J1wXNsq7+ZpfaEyr6uTi9G5k0uOguN8Oc6X43w5zpfjfDnOl+N8
# DATA Oc6X43w5zpfjfDnO10vG+UJdUCfko/6hTf2aY8mUMwKpuy11fbpIehEqCNeqw3jARqZqmHcaVRg88yFgBW8nyRRxfEtZXmheZPJQ
# DATA H50cSZ9sXnu7YExbcwI2YUuYXJSE/oVtjVwO+8IcM4HQd+oqPn2F7Roxz713sqP/ZEcv0zV9wf7hI7bRH2axwVbLQTyh7FBUM5YR
# DATA VboPx1bwb6LzoeYKl2oJ5xjHoZyh4lLHW7vYo0zzS36RFT8lqEtdDU5CfTA19ql3gjOLyvqk3ziCVK0593Fqp6x/pF9e32Z3cBlS
# DATA +WTpup2lbP9hLjIiRmXioEUa1ZtwGhDxEKv/8JEx5j99xQReQdzorebCq9RXgcJG16i1Z8cgb8mNOjf47FExvSq5prJtbS+cznWF
# DATA t1swNJnD6ykgtpclz/bEhu7NkxFN+f7qr+QrNgPS1/2/+Av5To9Snn76ytuMeHhl/+EGy1sZ3dQVpvN7bLHvSaE6iXunpnApNQWn
# DATA ovBiqyhcVN3+qaorGAespEjE+iwl93mI6nbnAy3DzSnlg6wLSFvGmxPylj67nykPSCzx0LYH73G75W1eWBTa+FQuO8RYsNpe9tQt
# DATA xFTrEPLR2I0C94bEpKQQqFVvF7d/5sQmnoPD1fzfKyYn5EUxrpqbUNQaWUtNuKhK1idJrEy3eMKsRrLdYMwYlSyjA8LKZSks4BMI
# DATA mY0XouGwZD91yQjoS2VUlYcrCkbJVBTtLU0PaByEbNFPB3OGKyURu9GZwKWAW2zoe7wwyHrjk+gB+3iVssa5HKMX45y8CcEZd864
# DATA 28m4KyjlOM0sp5l1Aatuo+l4XVpa74pgE1VsNZdXTgSu5hnZ56YVG29C5F55FnTm6qS/pndiaMVxfRtU08VThsvsLMsJrFNGjkbs
# DATA 0WYAAtaKeXT7C7iYDtGnyacDdUFZ1PKtJH/YLa5u+4lfCkq1z2hQ1DHaICmvnGr0rnf5E1fZPILY3GL61uyhFQJwwMiGk6nHW0m2
# DATA gIfrYniDe1i4cwUUvFFM3viwsqrz/OrIY8oj8lLKRloncbYwAmczaTUlJWH2n8Pj8J50sUrNDIQV7QZFM1H5wHpvJ5O8FpqoZoWA
# DATA tNguOaWPRQMmRM8EkTRaKkeoae5QuBIBLnr6BKe7eOhkzSnL/VfxTHFhRCQbedGbLxSFaRSPcZE3GkGwCiJxTLuAdleqo1KoCNlU
# DATA xDaTs6mFlFbedYq5pV7hN65DNeczNed82fkXw0LNhhlnojoTdScT1bZFnIHqDNSthufTFnv9INdIJhjo5vE4gzLdk2VSFkAtWRRA
# DATA SZ33tpZBhMAiju9wdtHvaCr9KY/V0OVktdDwiOKFLWeTpdGD3FHBlaNrYiMkKKoFEHQUg4AaK7X7iPUt0Xms8dapE8drLFXZo4AK
# DATA xp8UHUhZMvrHzLgyV1h6Asj5iMNRsZM9N6Zb2swqMhsfGPojn/N2pXWH6RLtp1ZMRuwcwOiIjlHui7dZmGiR2pe8+S5Lx1Ywjubr
# DATA lpCjND7itL/Fn7bYrnk2uOwksA0WRTPfZDbmyhi7q6WxXgLArnPjggD2h482E9glY4XAjklcpBnpymm/1CT2j7FllFKeLFLZ7sU1
# DATA cMLaqUpIF3MgkDn1CnSMTRghNlB43QUZukoxNe5VvLdiFlhdsNCuN45Tnj3KXhdsV2KKKG8CkWvcWnllWEgMQBDR6xLFZ3titH2h
# DATA Bl0wg//jb/+wOYdztVEymiVdk0iEf+FXjXvx3CDv+ZeMvsTat2RUi5bqdKZP3c+ptiWs44vDq/NY7PO7Az4UTnODcTc+WoD7qFy/
# DATA Jd3dCSpK6I8hGfss4Rv3+TeZsF9Fjl6yro7T3erqB+FYqgKkrLOsk9qCKQ4UbGWfr6jaQqd6FM2BxJLdTeZpjzEe6L0Y9LEEWlZo
# DATA XRMoA6JBkPVH0aHek4pCbVAwDeTpV7//cqHKJ6wzjj2l4vNFtIh0/r2HGRwmbTSBzpSYT8KYnTl8QR03jwCAfksaJK9JSMVJs4rK
# DATA ASPrBzhawPlJGTiBC4kDmstTwPRGoCjSUIlCu5KqZ7r2C2bku1vqnhokJA+LK5TePAmPadw8oTTozPxIHSUYKoHsUKplQjZM1E+V
# DATA UUC93GTO4DiEBbtE5ifUkCemZ1C96ph6jZTnkjEkHq1l1QwuN4+VnHtE81+twg3b76nm68e75uvHTOCzlqtwvjFr3Wo5LImOsB9c
# DATA DohQQlI1ZGC0ydTrjeR5yr6KzDKMBgPOYbsfCLspi1fTDI3dO3KPqs7oTcXqi9HZ/lR2sxYyNG8kyJ5F20gwVyR7yK7Vuwv1xI6d
# DATA LWrXH3VEveEU+lkh/KVUkrogXoqFNxujRyUR2QS9fzz99uyvT786/bfTb85+A+7d2c+BxKP/fnv627NfCxrvd6dfnn1x+hh/T785
# DATA fXz2m1Winh0Os/J+zjQ+PPvt2a/w1OnXdJF5e4Leo79/9OiWr87+lp7709kvgNNDDLpJdFI26L2vz35Jf3+Dn5m490eH1nsevDVS
# DATA 02zevEw578dopRPZFgxiw4+Mb0aU72GOkcXQh9IPWwqyvoHf7+vtJEnUi2fK5koX6I+4tY+nLNa/laT3psTLakAOpmd7aZA7N83R
# DATA Wy2T60PpSdXJVhI/kqokkifFm9ETWWuO0cm10LJ5R/VMHbqgrJAJI942jiYLx9PbocyuHKknZj335dz1wMssfrMuGRC6dxN7nrux
# DATA j7Nuiarr9ERBfTThnHXWBP3Lhw5QaPF4jDM6gAlRYRsY8YXq3xYMcLFRPS3E3vmJcIw9N84/4TivkXqXGt5fkgWYGxnar2Fk32lg
# DATA v8i4fjPDulTJYg5YaL2n2XSug6RXTKpeFBGXashyk4URMbWHRMR/ZUwsCRRLFmdljVWULI6j+XTGz0QpH2ifkrk0H0776S6YvI+Q
# DATA h7KMVYwRZS88BLxxl5I/jrHBZEpWGfZsyUCfVRd6Z5guEoDBQhYYpUxmf35Ju+2TCO2HU7TkkhEdHCEBwrHCpDpdGdJwJLivHpzV
# DATA mmfmaHiOhudoeNdIw9tl9NhprrKrsXujdvtlzParsNodFc9R8RwVz1HxHBXPUfEcFc9R8RwVz1HxHBXPUfEcFc9R8RwVz1HxHBXP
# DATA UfEcFc9R8RwVz1HxHBXPUfEcFc9R8RwVz1HxnhkqXqMZdGuty1LxBoNO1H+OqHjFleedwHg56lutY1HjatWaob75rVaeGzfotTsq
# DATA byiCMY2sJohaFkS9Xs3KJhDanhyeCjq58Fr1oFfrrRRU0PC9IAiGQat67Nfrn5ebXscv+7WG1wnoT7XcxpdyJ1hTcqtovkZAoTWq
# DATA w3rz81bLa/nlOtUDv34Odc4EtoKJC1prM6Btkfso8lblrDWyDKjl3vudei9o1qorUa41q57f8D8vU1rrVFvKLX/cqFPcPy8HHX3l
# DATA 0gnwg0uA7rhVaNCdNDALdNeq12r1+g6gu/6gmQfdhf1Or56B7lrNRqfZMKC7fqtX7Vqgu5Zf8+utGwDdoUmVt9sbHg8v1q1FPtz3
# DATA I+oF4rAkARcW81ZQcTVeMMuWy/JBK7tlxUmlc2jFEVnw99thrfPAX2hQ9dj3VmXDST2jlsDWJt24VVcjaczyPEJOhS3ouvVbBYpE
# DATA u1XM2tqcMQOfXv2qbqPB7VALrssUcWg3h3ZzaDeHdnNoN4d2c2g3h3ZzaDeHdnNoN4d2e8nQbjbMTZLNB7ZuC0itj1Nur+x/T77x
# DATA kiNjuRTybDoPR3I/WtSr74fzYYVnknt8cf9VygEcR6X3KCfaDBozixnfvpd7xy35Rj+m3IvMp+9gO96eb4fyiRwmswIpvrMQDD+7
# DATA cuRME8RkCmiOdLhD1O4Q9bpD1IVjPu44tTtOfdHj1FuEb6/rmLW0AraDodcuq6zmmPVTFPK4CepCXx3PVjUDX729o30laaub3YQd
# DATA GJkAvHoq65vU94xZkGcxjGMWoGsobAP7/mXRCVsseC2q4m8WvpXxFFLMZlhDMeBQteT/OdHVz5v4mgsmwn5zXYTbVoSD3ePLgyoo
# DATA bRwPjiZdOSeS6qFMt1d9z3EgVmLoWzFs2xHMR28j7+FN1aIiIxr0/OIe3mQrj4cxBnhhcqIPJL87gMom+hA+hp/yQIe2l5JZMiux
# DATA T5Na6Qhe/9HSg5ImKlkMXp4YReKtFzqX1Do+N07NUIXYpyAoQJg5Qx1gbwqjR4Wkj4Mzf4JrcpTOse7OUyqWYBqzRWyJAOA0OCsw
# DATA 8jJqHyfJPFm7ObTFAGCyofdLp+NId0Tv0ezlGDOkIQMwuH33sDtYJQjRzvqa8wENL87BYgeJdZbsdkvW2a0vuN16USjsU5cH4gVz
# DATA ayF41egb5SQBmfqTsui24h90+RgpTJGtDNWnrir0nChwXAc2dUUB6arJqWvUpNbDU3dTQizUP2S1TVNgEek3EqRVDeus2p4pSPOe
# DATA Hj0RWqQCp9L8VLbFIsyz+sucpEvoYaPEYqzsM1Qw+pBGylBCYFKT8gaKQie/wzcYo6Qowc1x/ojFXiXKEWWxjvG7ZqIW8xyQoip6
# DATA RvM4KbEyO8dGq7LnLDSteG/jA9ggRVBkBeAIxpZof4iFue2xvgfoioo1b1OK+jrib2uJqz7NbhEbSgLnXomnfCVvic2youqEHmM+
# DATA PYqgYlXxLKN6ysqiY49BBYr6sim6+oWrMX6JBGzsPslZms7SXGdp5sYp5zF1HtPzDNSnL0wpMUiVsmIynY5ZpY4bRCZPORpJU1kr
# DATA klhR9bwkzoqSDEbQnUMzwvo0U8HYs+LJ6p1qV7yMeDEK2DtsJSh1R2mTarmRw0TPN2PsJlzA4QgbGEQg20HBdoGCicVlm1ab7jR+
# DATA bqa76C+b79cqnZyr6vPmu7WMZ978ePYxYln+XZDj4h/4zc0oF10YgnL54SSizmTGrsUyjixqyxDrG37DO7JXMoJ6lS4oN+InkSKQ
# DATA 0RQEW+VGyxLZ7dj726V6McDXOcZLhIw9JCnWPORUR8o9BIytkzAdipaqttDp0miUXgUH50by7+OTKedfn8apWT73atV87tXbVu7d
# DATA 44UaJJv7WpVJUCwF0HnOcpQijSl3iV94FAFfhM26njqEK0KlV5BbuTZ48QxrbM4wq0FLnn2f+lSK3TsJT2VnMoHJ8i0o1Lpaq2Hl
# DATA 2xymFC+TseEUTxZzDDkQLR3lJ1Y8YjCsh2oeza4UBc9Mwo6xo3H0DORd8wJ59yaqQCKyEtn6YC77CtWuFlQL2VfiqTSbqEdSFCnN
# DATA U0UpFcQ+aY3Yj95PwhNs5dVLA6w3my0NPEme2X34BbPs/c35lY0GCuE3vR9q61pn0jvMqRBuBNB9Qi88JpvDmOlk4d6nhjdSaKc+
# DATA qw6Pp30m+XlDrAN7H4lQMDOtcMUsn5hVmZQGesp11uRFi76KbLMHswvXtGBzxmUDo2SccQzkDTSdh/dwVXldJp7fphrW13kVerUm
# DATA 7xmiioptgexCoOmScsSI7cYYea5rU+9oESu+F3NjlfeGzUbecv6sIrxeFIdEhvEaxHNIzNocr//39PHZL06/Of0KjK3H3unvT393
# DATA +vj0X06/YvTWV6vArv9JP/329Fswts7+G27xBMl1+qfTP9BPX5/9/OzXJYRDYVJY39Bv/+ad/Qo/lemOx/T7L/hNj0+/oTd/dfYF
# DATA 48GA7FIEsF/Q13+jAOknx+x6HlwqGdQPXebY5gFJH5LG8IFSk9S4wGTRm7P6vXQolGHRXOCLx5j+xWNxQUq7hQt1gNPn4ABAoYSf
# DATA AoeRN6Lyds+e0sifhqOtGK+3sTLeD5cmpo7jZftaVAdx0yCvNaVyfSQvVQuzJaN7qlqOYopnsizeL7VR3/xurpJeJcwLLkMVE9HC
# DATA l535/z9779rkxnHme85rfYqyHY7uNgEQhTtINXUo6jqjCw9JWTsraRkFoNAoEUBBKKCbbVkRkjVzZibGcbyxOxEbMXF2JzbOi32z
# DATA Lzi2dSzLlvxivwD6K8wn2ef/PJlZWbg1+sommbJJAoWqrLznk09m/n+hjpcDem1WdOfO9LofpqCDlAUxBiRVd1mGysEl5yXobbAX
# DATA SGSEGapgThHD83OIrwXvraijZ8fUu8n0WpxTKqULZK/jK+Nqe2axlT0ttNfxqXBoL2cOnL85oGlfp7MCXojVlsuyAC7CANho/D/h
# DATA 8H85o79UzIVcsKBfV6xRXQQHbCH5gJpibShhzvv6lOW4BkL1ipMwn863J2prBG+BYJGQKBibN+mgOOWy4ITiVK6DjchgD9jXC38Q
# DATA NuAkcL2F46CfU5YcDWhRZ4riCztcjDDWxlRDeA25k2KeOMLaFDA7RmAeUKDi8oBzito4XDPRME9ZzCB2j6yLSTQMtaOKl88QOpah
# DATA YbbkxGahF4sdYkBQjhLmKGGOEnZxlLANh5yN5kCbms6XOw04zSzgPCYBjhTmSGGOFOZIYY4U5khhjhTmSGGOFOZIYY4U5khhjhTm
# DATA SGGOFOZIYY4U5khhjhTmSGGOFOZIYY4U5khhjhTmSGGOFOZIYVeGFFZplTv886lIYfVutdt6hkhhC0vPG6HC7Hzxq17Zb/SqteYc
# DATA bapGvWMjXEabKjckh7iMpAwqrEgppCzfzyj1zJddybcLr5bJf/POTOjVpn+BoTdraeCVZiZwSVUauF+u2RCwTODNbqPV6s4HXqs2
# DATA zz30DOitIiw2gZT5tRT0Vm1kAgirQdAoLzQLetzz/cZ+pdovNTy/fgyBbHWdqJ8CQMaNTQPIpN1mAGTVoFnbAECWuQIAWbXT7hZT
# DATA AFmtXQ0bRQMga3fbpU5oAciqlXazeeEAMt1A18KnCn5VU8gy95vRUS8QVDehjWWD0LyxtB/XObXgyLQebWFRZskzmy4LFGrKAinZ
# DATA jodSYcmasM8GUebNGY+CWAZ4jucvxpvkV8lOgEm1xCNZMh5JyZT5ZZYlC33VhReUbuq5FvXefmqXzEW/wfbcMi5as9nM0tCwyrya
# DATA UpYpt9xcWayxdrI3zvkejPvQYcgchsxhyByGzGHIHIbMYcgchsxhyByGzGHIHIbsBcOQoS5QKJ1+mAt5maizW8yx050/jcjsDpPd
# DATA jz7JwaG6H+6yBZtDR3sXP+2iSt40FZpPl8E6Gm/vfB51t+Whnc910NRCYYIEw3ZYGJKFupNXr7ppB3+TVZ31wY1tid7OTXQFH289
# DATA SI+xdQQn9oU1x8E+Qv1+KUUc+1jzXqSfnqKkspIHTYzH26q3gj6xpJ8SMOxc2x2p3fvJz2DY3aT0IfCX6bedz/np3dFNPpNBcaIf
# DATA f8TXKB5LU5NJsMn6mybDb0qtw4SeG31awyjP31D6zpT3CgmnT/4Y5WfvAQ5JZc9fjin6TPCg/IhiyT6x5W9+sfp1THprh1F/e5uS
# DATA mkead66zaQvIm8oSigkl2dQLakic+gK7cXc+TyuMdVnibt9HGWdz8dIapGKJXJUcUmPBzudphqHoUJwRZWP0siLnsaQb0hldu6Zv
# DATA LoymZJp8rmJ+Q+7EKTu6L8cRoYn1hzh19x9f/os60whsXnTN36EuhiKxEHze31kTNo5H2mHfw3FJXv5YDP2LtC58oeoITyZ1m1ys
# DATA yuqBm5naf1Pq2S5msLrqWTfkStVitkWNp0OREhZCH1cHbmV04ZV1Bm7a5tVTY5whPe4pLl+7u7BqfpoDc/3MuiZxDyqraXtQiUJU
# DATA dJLMHHBJtPgMStSn+ZDpU3UNNI/JWLGTiTQFexANabq4LFCspNFD4VwmOWaM05k4pc6E05d4/vUlTkqSuQq6E7yykvHXr8fJvItD
# DATA 8CByQHxVH5wO9vCqSTyIxzQzW8uUuYqiFc/OEe6LIM0samycN2pmmYjJKVkzXmaJSKo0r7Dd8otaGlgwm0ZOjF6mboGAp9STVOTD
# DATA Fnp/RFZZTlxPomWPyBvLW1bz4hFmkYDrCeuhNx1PWOorUu8d0cg/FP2EWEl9GBH7NUIfxymPPkdH9DMNx5lQzoTa0ISa61+daJcT
# DATA 7bKG35XG11UQ83p1GoGplZWtMlJeb4oulN2UMPKMwhgN7aAXZ0YoQQjoAazg3YaIDYqONXUCmQsr+Fj4iJpj0I+6ULyB6DacDyIh
# DATA NQzDjsaMnZSfYiKqgA9KThvS6rklSloOnrIJPGUQS9Gx3r36vA6IMmY3mkjgy+fVd2O3j3Cz7/Cn1Xdqc0fxhfjzs4BOsXPvhCr5
# DATA DRiOq3Xy07LIsCzYq6fF8XlWlI5sGL/G8XSvlzaGTxn2zhIeGpc0HZLxyFpU6YZptOf9OGJtqzabh54+QQ+rccpicyOW74WxSXHY
# DATA CyfnQRk4Q/5VT5Z/r4XJI4+d7RZaANq4Cu5k0suSceIKT5hnaJsOB0H/EeWVlg/k8HDbtA9MN6MavXDIZcDibTgF4XWmYy2uS4PU
# DATA +TAt0mZ4UjhDaX2+pa1a8u1VGuNl3x8zdaaRqX3KtqI6F4YrhQyxejQEy0LykqXpZDEhUfSuMJkUvL9hIEbY7g2jz6ahUVCkSkoT
# DATA OrASJj1MO3oB10Tk60RV3HPIzbSbOmleHlMHda8nOfkh1R1WQdRSzQZDajKJ0shViC1UhRo1SHiycNuPIAU5Z8qq3AtYdlEh//qh
# DATA mmRytisNOSPq3c0Ow0+rBddO1oJfDfpsR6ipQmizaGAccIYk0xEmYJTAYNw6VHODtugsyk7ngscrNchdliMfK7Yb5Vo3DCGiiKkW
# DATA WRRhMgrbERNhRf1yfMh6hmYSPgwPziMH7bHvpBWwuD4L06FUwVZQucbmoqbg0rRrwF0bOntF6jHTsHYAKg9l1AEZ2DDVsYPC65FF
# DATA iPqFLGMVUBY+pEoNHch9bBVTe2yuLFTlOXJtpEE4v4bza2zo18jWNOfWcG6NU64JrXSBXJhGuaqyGforTHGq5sa78dRZGeu8G8xk
# DATA XMmx543evMyB3d/q5KK+Zia9vKvBHjnNFT3r5VxKz0diZwh9i7tdMQ2CjtgFGYcE72qhn9lGMr3OttqesqP8IrqFD3lDP14hkVJP
# DATA m55Rfzfz/LIc38QwMCbjnowXPnOHi4PgsdxRlHNy4YiP5q32nfAmGU6JVaYbR1U9baKqv5uolo6Nqt/YOKqy7QeR5U/HxU3fnsbO
# DATA XDHxqyyLnm9Fr7QmdmpV0Piz5FwAT//A27vO+xQHZGLLjWx+jAe3XhZphTQLcSzEroPppUydG9HgPpHjuNcliLQiG9+M1T7MpRUO
# DATA HDGJaDLYsUztjML/35Jt2tYTVJqYdzFKGpCOTBkOAhreAdsZ0aNkoGEGpqhA6SxWAykVnVBNtoSSavb+WkhLDMlxP88wS96xRW/p
# DATA gIcZC00UXpSc14l+8YsIQwq7V4bTBIL8ySHZvvEgSb2odsx6YX90zMLxXKmmi8e2XzVdBpb8lz1b9PhdfEhL/FSByVYuaZThxKo+
# DATA YsNyib0YVrnFOpyOySYmk86mHf43hhd+A9pglkF49Gv8vUg7/NfZE+YR/mn2w+x33tHfHX09+3723dF/oSd/oE+KW8iMQxALJXAO
# DATA 2WMg4hNgFI++pBt+e/RP9NB3uO2H2e8pHP3k72Y/AJf4LWMQKUjHPHwWZhimeqUTC67wIJ4gR+mZnPJXcoejkRgsnGTozhJhsoju
# DATA UikKjQCGlSF4UE+qjZ5RFLZpNr4ObnhPb2OgAYDRag5taE0mdIFdNtxwoVQuDm2o6oi+DZwNTdzhXxbux/YVq8O9H3fVnpZzRxty
# DATA BDJgwyjhyu6whpsV27ljDV9/POqjlwm0M2QQd6b9AOT1eMKaPQXvQ/T93Hel+7x48Qsb4+lZs/+J4jAdcE+ZyDYouFDiSaDXsoKh
# DATA oGMWgIbHV8HVVst8y3paOMPj0+Bwhm6kP8NIr7mFpxngXwxP4aUN7uc/tm80tJ9wZL+cgV2q5VweWMzCp9VyLgJOOJdKrACABKQ4
# DATA f1HbSqw+5zifoEBcmgoqB9qa3kSdoHh487VsK9YS3bCShuwVnc+3DYmExsuaxi6ZxG1eceTxWKPimB/HtaRDc+1hYqIfTsexFwwY
# DATA /8ZDfkhmQ9SOsDSesQkyFkD4GAeLEXgnhDdK7ahWa4VkPVBxvhsGCSLEtl17AleMGIns1RFKnaytq6JuTQ+lfjlaoaMVOlrhRdEK
# DATA NxxqNprabGoZX6aNfxoT/zwsfMcqdKxCxyp0rELHKnSsQscqdKxCxyp0rELHKnSsQscqdKxCxyp0rELHKnSsQscqdKxCxyp0rELH
# DATA KnSsQscqdKxCxyp0rMIrwyqs+pVKtX1KVmHY6fph/RliFc4tPJ+YVFj1vbJf3M83m5/59Xy57tWr9HevXC19Vml6Ja9W8sr1/WYz
# DATA k0ttv1Vud+cxdhRWbSnGrrJANpSTfgLwa2YBftWyP0fwqzTSspZjaynBL2yEQXsRnGjxARvVTPClcjMbfLO8MnSTzEzolWJ1TejV
# DATA U4Vul0jD9yqV+n6lOaCuNV9p7leaG+e0vwgjrPte1a/3atXqXCjtarvVai9FUZ4cOyjtRmMHpQla2MFap9qod47FDgbdVreWwQ52
# DATA 6O9OycIOdmrVetVgB1vtdqVVsbCDpWqlUb5w7KDZpgbh/72N5utruH1i33oLdpE2x+feZgZKNfV6M6TuJgpyEr+lAMOqWokrLdD6
# DATA sLC48II5t7ttNOoCyc67ydzzfNgBXk3+2GGydbpxDlW16YRMESM3G9StYN5QsbCB2cjamwv0iK6WvYrLvL2ymJJNWgm+T/5L/bFn
# DATA 3OuJg3PZmpvPkzVmy9oksz3hgIMOOOiAgw446ICDDjjogIMOOOiAgw446ICDDjj4ggEHbb6bJFu8GEJK46PiiP7OzxrFa6VijmaW
# DATA 6qcDLsIdmbJpzNfrckiGD7qhkV3jX8Glaw8QcOj9f/+H1yziWycMR4WP6b8haGsU7q3d4isfb33IWup8jo4XahAI/ShBFHjKQxGW
# DATA sMzhG8TFax3iXqbjBa0EIe6Yp/CJ3/W2fZRNUueFyQR+5PCG9x+/+n8RmYW0b5dLxWtylcU90TUgSI0ycwgxd7b7uLPd7kz3836m
# DATA +6SksKtw1nvOxbYeE/YOmoZ5ouC9i2pva7sshYM91dPhz87RyIuggM0fZj9vBtiiJMBpCWBZf60+q/8OU7ukIshruqHRtXkNrsfA
# DATA 68T0Q3LAZ7TvwgmJqsVSQL0gGhe8+9GE3U9a8F0qoAiXT0dyPFkVbub4fpBKGY0g2hh3+SxyKpozp3CzUM6PQpjKgZHbgU10+Uo3
# DATA T+kUrNWCnDHkjKF5Y2ihR3WiN0705jgz6mqI4dyV+spEi05s8Befxi2jiHPPaDdQM4z2hor8pTTUFD5yTMNCG+IWXdwsShJJAPwq
# DATA 3KMaj8Mb8lm+Q3Ro4Ibs29otSzRTNgZ/PYDqDPxjqZKNzYNh34Wodjjc12a4L0oK9ElU0ifcalbDvtjtKLLQ/HH1vbw9l3uWB/zp
# DATA WYB3WXlxQu7K/TX8JJ2rQly5g1ZBpSu2lQBXHhzEItYUTyEYE0CORSArA7QULZGIGh6wF0pkmcQ8pHFtH17kX0CeZTzIqheJShHZ
# DATA fnE63gUQhKHaEYhGfZcNZX3mVBqNmh0sF3ZeFIA2C29ik6QJNDmmpRwwNmBBmTOGHrAEoc/Gvzp1yd3buOTuyQFzsdJ10b0DWwQd
# DATA YcBsACqOPaX+nTDpKxyxOo5iCWXRYSg+lvQRtW8qApmk3tZ8RngM1b4o7k374USBBcYqLskonpy9yDIpu7wyS3uTE5bZ++toZapf
# DATA kjJ7HwJEyMdWTBGyAVEsTaTXUbSg2Z4wsih3qRPHxbhL1ojhaXXDA9Gc0oPbRCThcacs7nBJHzD9jZkrptFx6bemyeHZSyubpmeg
# DATA uN7buLjeCwBu58UM6utTHlXSEy190xio19uDP/xReCjWfiuAgpbXiwfSsDA5GHJorFE39KigxqCFAZUDXhU74LvRY8HHMTQhLcx5
# DATA 4bezF1o2ZZdWaOkofMIye7C6zPR4rnpFUQ7EtbS8xB+BffgYBqgJJcIK7IsjhuWR22qcYG+cd5vLt8v4LuqEIEKGcU8sTxyb8kZT
# DATA PjzH4glDoF3Ood9L4371S6S0aYm8FyrlOgwfE/WTIlzK+aBQDzDSnMTaEKG+2OPjXWgBhyJIKGBA1Wq4f+OZNQKA2c1DWZRoIwWl
# DATA K/p359BmFhNyqmK6XMLcmTAmL4KfzQrCOdqco23e0WZXKedjcz62Uy42rvTJXZDgtEzJZaaHERCVGzamcbE9RajBBZHnMp4svfcE
# DATA 9j5vssbyU4P3zfBMWP1+DOgsDcV0V9allBp3HOqstiGH7UB7ywy4i+cFatfedntwLOBOAkgBd+q7Bbhbio3z5bIGxxU3htzJbh64
# DATA C/FBGGNCQYZKMefVnANRPZB6D3UICz67epGxX9jW7h1gIZP3F9WLq718vs+PPAgfoyfqWE/RL2seq/Bjb9Hdh/YzleIaN+FKRJ02
# DATA TbGbliy1ybMLqbNddwc9CsX7lCzPYXhYsCWfla6zdAJwCB3Ens8tLRgrWJzesDaiaZIy3bHqTJ0FxQnTKx64KWjjjheHBvct4rFX
# DATA 7n6trs0vVtvOPAZcUoGVS0Wud1YLpz5qquGXak9uO1tToTetZNgpFK3CniML/7F0fUOKY1+miqyaPZqOAXqXhe04Yf1USyB7A4jc
# DATA c2I8pwg56kXC9jjoTiyE3Lv6Wv7o72c/HH119CtA5Ga/W0TH/dtS/Bt9+Yae+vroy6OvcNmjf76hi7/lv58AHEdXvps9OfoHg4T7
# DATA dvaNUkiHwtcI2qk0ZDtM3JU39dkyDzxTZ7y/DvYD7/VOJGexRPRe7Svh2W93HIXDDnUg/O0gHvc7xvqH53s6Et8pXAniOusfMl03
# DATA hktbKKLsNEgXKFTPg6fCx9TQOmsRcq9CQIO1Jjz+W3gSjiOXzghMp3DZHLnlRXNxMLkeRYfJBSmcmuurvn4cTO5OIJLgFwGU481X
# DATA ZDvSvzQmiOsKozkajAPKbVZ05w6UkzwL2MwZonOTeZWZTmnDRk2mBtJBkeWiKwov8NHwhn6Xre29aUCNYhJS3/ZalDzKwfqhp+/c
# DATA /cBLRqEiZeD4O6VNqcJM2QaCa3GyAW1ueR1dbeIsbYNXBTu3PDEOPeeshwuyHjSW7tRGwwvhQrw8g+GC7IWNzIUTWguXZyxIJV2W
# DATA GcZQuJoN7SIodlY2ADSHReJOOAKHikwZM1CbHOLZ/IpsaceDwRTdNRbw3sYMos0OC5YUSShf2qE94o9DdlCI9w8ZlqjN9jTSU5Hx
# DATA 9W405lO0SbIx4Q4grUT5ZjVMjDJknyzCsfg51K9dmitHfMCBdwS9G39KI5rHyWtTBsbdScG7p+MtBxQULGzeCbxgt8hZAY0gM5oW
# DATA TDJDfkAXB9LBPcrkqC3eY077UNw1vJczHDJHByfk0boAIlNVgnLVMe8c884x7y6Qebfh6HWqg13rzPJLn2mch0f1tPMMB8BzADwH
# DATA wHMAPAfAcwA8B8BzADwHwHMAPAfAcwA8B8BzADwHwHMAPAfAcwA8B8BzADwHwHMAPAfAcwA8B8BzADwHwHMAvCsDwCv55U65dHoA
# DATA XvmZAuAtW4HeiIJn8eJKKY5OTqOl+V6fUyitNjLZVak269VwjqxWKlEBVNaQ1axXN0/96kapVaqVT//qUu3Ury436q1K5/SvLpdP
# DATA /epaqVmu1E//6krxqZV1pf7UyrpaeWplXfOfWlln2nWzcZkZnmnXJ3v1WTM8065P9uqzZnimXZ/s1WduXMWnVtaZdn25ZZ1p15db
# DATA 1pl2fbllbbfrUrV2mRlut+sTvvqsGW636xO++qwZbrfrE776zI2r+NTK2m7Xl1zWdru+5LK22/Ull7Xdrst+5VJNheapX33WDLfb
# DATA 9QlffdYMt9v1CV995sZVfGplbbfrSy5ru11fclnb7fpSytp2PZSKXrle6lVrxf169S36mnU61Fu1aqW99LFKpc6PlWuLj1Xg6Kif
# DATA xBxTExALLu/XMkH6jXK5tBiTarHqlarVXqk4KFe9Yq9UnMuNVjWstupLkeyNU9HUyylNXfw5Fk29UQzCai1LU/ebZb9UzdDU5/jq
# DATA oKm3wma7m9LUq6VardIyNPWg2eoGxZSmXvGr7VLxwmnq7AzOt3iTvvF0ymK7xqKn3taGOKztZ+aB6GYpbtmym96oUecNmtieyUz0
# DATA xd2ONfhZ5TV8EGyzbRk1a1vGSqC7Fep61roUl3JaVs2yi64RfCyhF3TigxtN+hF/ip4qxS8K9KoBXGArlmBLC8Gtz8M0QE9tNdX7
# DATA 12TZyvw6WrL7QK316hpmlgHUXtDU052bO1GQXd4uroat2yW1xh2+rK6xk5v96g6q7qDqDqruoOoOqu6g6g6q7qDqDqruoOoOqu6g
# DATA 6i8YVD21GJV2w/aOse8o1d490f5IhT9uCrGKu2y2lfuHjCsXUZH8IO6Eu4KuoIuyzRaNOr0mIhN52CC7pWq1VuWrmOWJbFqyq9no
# DATA PDVWiHP1GxqlBqQjYnBBTCDMttuQwKOBgo2kv9TkBfGkg5C5MPEF1ZzbRiGhoTrcLuZqlR0YRziosn39o4/Vfzd2f/Ij/DvmYD65
# DATA vpejcrU47Vy23iKcHqoCu5/vB8Oo3w9ulHKj/pSm/cmNcg6ScTeqX3zEUeFprInLJxpPf3+6txcmMi6yAJl37/a7Nww2vh1G/W28
# DATA 4dp89vys4DeYJv9m9KpA619l+Z9Uh3cuFAlABHBoko8gND9+FAlU3i+UdJDonBVLBKOCCF5AU0+EDvmFqs5AE28Ceb4Jmcu6BomS
# DATA ECRbFJCeMyHVkKWrr6wzpziDo+4KS/ZzM9GARNqcPC09nVbynZsYWeC4mtPIgdiHSgCUXGzJG46xDAQ/zmUFOpxOndOpO4lO3ZyY
# DATA i1Osc4p1SzR/VrMsroqSnTcao52yhlY2TkbK7nZW0m1vCmlcCDOt0m5TYIsheLNRO1JBY37HaqxarIpptPOSdFm01oIcnbmvV7p1
# DATA F0MTdS064uIN13JTP5dxWymmpeQr2MAxE+qBAQTqBss4eVbRn7BAvQSXQMvXkzFfT3VvQiwWWlNKbQ6ILc96knGeULaiOIfQxqek
# DATA RDCuNYeQj/zFXY5O+BgQNZH1Qk9lHqaRapVSH6f7NWUXsdxeqnSrhkad/vvGkPK0IQXFOuB9RKmY5sNCPVE5FLGORcH7OUbOhUfa
# DATA vSl0i7X+mDJXCh5PGjIDreCBBYAqntpchiqcWhRkXEKhT3pu9LGMWYkQYQYV06vMWYJkXY7cVl285Ijq1bmxmNyYxCPFNuC6Eo9Z
# DATA TQ7qZ8l0hBEaW46h50x1rR12rP5/EjwSuAKsQrZnMPkaHapC1YNLcBAcphaVDEASe/iqvQchOzJ13BjsGlimGIOI7SGH61Y0WZds
# DATA fj/e9mlMmdbCYBhwnaN5g074O/CgeJZtr1UBmQaV1QsUGiqLdlGUsLA14pJjKbmgQ114ZMg2SlBOJ0Bk6DT8SU8wUkE5zbphQGeQ
# DATA tjJjqjHVTptyKhuoz+nHh+z1nYesiTLY8y9wlo46zkB1BupJDFRnjr445uhKM/OKCyvbC/yLCLN+xk6VFkN/T3o8IMFWURZq+gjr
# DATA 9SgU1lWVX3621ESPAzpYWzkEN8dbZG69TB30fEvVx9Eym7waxblNXuqoWdDnb8vay+IxMWn97RhuKXnj4bCto6PUl269v3DKjD34
# DATA ZPOsEPK2nuUvnK45CJjeSKO1sl9VNmNPK09z/mhjjA225eLNyirT8sDM65iOLFvSMDhpsIc9qqcLBvOVNTCz5qjl4JvDV8zXhVen
# DATA EWr+ot62VIoFYtexhI+henGOIjIOyXQJWmR1K8DHXHvH6VdpCpoA3Cvfuj8Q4DflpqEhc3NjLd9AEZH3s7MWlgEH9X0UxqM+tdAP
# DATA ed0DeZHOP1jNTBEXRSY5oxOeNRwnASquBr0Za3EeKc1RVqWno6smf8bYx+xBl6dipskMAzshZMbJWBLMUlRXpUp7TcTujsmIbE/W
# DATA R+wOrzd4CSz+Qx09dVFm0myBewGqEucRcvJgzKrZ8cGQpmz0UzSAHLqurEtjc0cme4uxeQFFih032Vnxp7Xi56uc8zM7P/OZDfiV
# DATA 04WL8zMbnvg8j8Ng1a4k5usy+Mt65Zd+eP3xSPbt8Co4mTJhPE20r/UYnnEajOn3rEsG4Ns4DsDsbww0Nkb/h9wNImJZgLG+IWUs
# DATA m2nCPFdYrbLjN+W4X80gVuvwMs3jj6vvRamz2cZ++zWM4sWU8Vq6SR2+MWJCGebbb0avHouYtoLJ5oG+aOJZOa5YqifgTPOqv4L+
# DATA UVTlAvaEUHulTFgfafO4hZ3WV1Le9HHRLW8aW97IkXZgA+oYqO+YiyN259io8UknyxmX7yZ2t72ELCa9TGNHdQMm9esalcwdxDjk
# DATA NQvtmX52AdVmrUA64H4wHdJ8CAsCySTLqDbp7wBOw2YXrxFYlCH07GOQmYGQll6m4N3G5f2I7B17kYwtofBxW61meLIeoY46dBU1
# DATA Exs8AgHYHCbYsMazDp6xiRHFaxXKUBoHkaI3gSUdjKSnnivP1IGiesd0E0kmYy33iEHyLHKR02KXPJrDMS3hMPEK2zyIiZlWnTgU
# DATA fJSa+XngRB2gklFmMDK0PVF4HzMKHc/Jft5mTRYwe5pEbXh5othCZs/+29HXsz8c/TOo1rM/Hf169v3sydFvPLCz6Yffz749+s0i
# DATA PftfZj/M/kz3/ePs+6Pf0N2zP9DDf6F7vzr6dc6jTz/Qk7+b/XD0K1C0EbSQtL+iv7+dfcsc7S/pkX+nW0DS/qNHd4HX/WsK9lsK
# DATA 9gmenv2WovVHfpKC+C39/T2w3EdfOrr21Z8QUicWD8I8yHKCyNLcKe6r2tRMAcLr8zIwr5bfVSNEoG3anCDB2DlFZtyoHypemKJd
# DATA Ue831lB7ZoOlRutaivY9PER9UOjQ2Zn5Xto9XDY82yqRiyNmq1qVWDM9vsAVM5m/uxUGaXf9Kn3hytgKaaw/T1Q2hcvs6kiPZGpr
# DATA xcKk7gVlZW9QaOdOyr7Ti6FTHwBiTmPqUNuvlMHsdlJESe5NqNwW9oCLz5csFuqk9sP+TcS1x9ukyL5LbC9VkEhvqDennKT+rbZg
# DATA 0tb0tNjXx0beYa/dsH7GYV3jrU82mr8YnttLHMnPcyDfaBw/0TB+KaO41EST9HS371NtKhcBqDZplO2hq5LHnbfy+HA552QnJaVh
# DATA j6UygklP0tDFRsieLNnK6jNNzwMh0457h5PeIC0way9koHNDIYsxFG9CpH4v9kx0Bbyrmcscm2HsSatZDucteLf5RxboToRMzIrO
# DATA soSlelUElEziEVlbPUXBnQQtZJgcsBPrIU2VAWRTfrWjRPQpdJa24YxwfGnHl3Z86QvkS280pGw0X9nQ8L0c2/00pvs5WO4OJO1A
# DATA 0g4k7UDSDiTtQNIOJO1A0g4k7UDSDiTtQNIOJO1A0g4k7UDSDiTtQNIOJO1A0g4k7UDSDiTtQNIOJO1A0g4k7UDSVwYkXSmVg2r1
# DATA lCDpbrlb7FafIZC0WXHeiB5t5wdcrNVqr1Ys7ZfLxbfo+y/m8zGsNpfgrRqe36j0qpXafgN4q0b2sbbfqXf8+ccGfqXqlejRcjHv
# DATA 171SmT545Ua+UvHK9H/6rZ5veJWyB3iWny83+FoJt1e9ctMr+7gbl4te06s08iXffivvhMyyrcqdalArLmNbLakbVcSnvu+X5gFt
# DATA rVrLb7WXhVJZgPHZlLRyFhks4VoAr1pafctZknkYVOuthRiWSrWzx7Dkl9MYVsvnHMNm8xxi2KilMazXzjeG5Xrp7DEsc5O4oFKu
# DATA UCM5cwwr5dLFlXLVb5w9htVi9eJKudr0zyGG9cY5l/JJQHoyCGmQnoxnFkivWan65WYWpDePzeMrwTxIr9tphtUUpFcLqmG9YUB6
# DATA 7XqrQ3N0A9JrknVcblw4SI+3f+bXWfeF8hyf7gvroUUWXcYl5Deysx6dCWxjwWVLeY9Nj9v5Uifc28mEPEfoezOkcT0KchL3eed3
# DATA mV3fsuTNcL759XsVMk/WNl1TK2jznf25ZSvpCMbTG48ylrtxLOCIgfaFY2NY/oRLQJVlDmj2w1nhKS/YIp5P1aZsaaAwLK9EHcsr
# DATA y7dDLbyigFiTzWrN8slE1Y3BLmGyiqvt5mroXlrCObtM1swiFmubSq5VjZSze33h8FQAtX7lNCotqJPNRx0E0EEAHQTQQQAdBNBB
# DATA AB0E0EEAHQTQQQAdBNBBAF8wCCDqgpoo7rJ1mgtw6DMHCd9xjmXYijclP/h02K7Ulqjzv+zixzxqy00ORMQjdtXwpr5S3D4q5kq5
# DATA Sq5GfWTUne8h1W07O/pxc/dNfp2piNvDXAT+21B3e7vqCavX27k5XJtLAMjpESuNn3qPjJKPd2891m+QnoyuKDv3serO6D/Q6+w5
# DATA xghHx7Z3Ps/k5E0+BKxtRc7QnblUDXdvUYL4+CWMUZ63o/nxOTgkoSAnPxXmj4LmXklB8HbYnMtOQz/eUuf90FGktXKXRl2WkJVT
# DATA xlQfhYF3Tw4dIwkj6mAZc2cSNmGLF8i9H6m374jlv7xsjknJJN7b62dSkouonaMWSZI40I/w/RNTBAqoGO9yrdS2f9KGziOSu5Pb
# DATA y/z0Jk0iqGLHNGSFlDHD9qEUGr+G3lZ8xW8Ub5TLxZt7hT26F8biz3HDbTbqt3FqIacClG3ouLyj7w4fj+IhBNuC/r1gMHoQZ58t
# DATA +ovPXisUa4gQJWRIRbS9h8D0F7kbSnrRkFc2cSd7oLblUzzaXhZinYpJCvCuZCYLJgLuuI0P13xmNsZdr8FFyonXv/y0cZPr4q41
# DATA kUFJ58pFrMAJABJulJjr2hdqTsLK+BrBqKvD52ndv6mqxhe6DfAUeILtRlyEt+/sHkRDmlgV+FQ518vHk1/+Ul08CFuPoon9k/QW
# DATA d3YmPRqnvdfHY67dciTdGqeRPs4iqQe//CXmg7fvUISCgyCi2R9nH/rpAcbJJZX5hK0oHlmNSPpHaSg3v+DZvp0nUkYS56x5sXh8
# DATA XUSPRIEH0odyirsVeiFN03TbpH7HTGWXdHV8Pi7q07Qu0+mhyMxjMuTtWLGkQFUpLAkSa/z0iAnKeo6z9hVp9RKM+NTMoVqnZeO0
# DATA bJZp2WQPWjtRGydqs6mozUoB8osSu3kd6y48ukJtYhjasi1a+ObpCahdhsq4mAJ0+QE+eNsojuT6IBpOJ+FxOtb6WdM5mQtGclmp
# DATA hs9LQsveEKUJXVonYa2P+VK0+bguFOMP0WVxfscsnEGlwwtoPVlp4uKkAOT+bMaY9SQrJ8yPbJbykrXkDU+BinxnNiO0ByfNCnNr
# DATA mnR+0J9Tt17/Ln/zd/nZbMaDpRO9q7T5u0qZd/GD5RO9q7z5u8qZd/GDlRO9q7L5uyoLUuu3qid6V3Xzd1Uz7+IHayd6V23zd9Uy
# DATA 7+IH6yd6V33zd9UX9N9vNcy7tL6KacMr1dXt6etzIKauhwpBumglImu0ob7vkaCVcHSGpnLSgckIidkDsMk8SR9Aammc6fIkBD/n
# DATA lXNelYejOiha4ZCFVD3sIOCgBSg8MCQwK2I0UC33n3roXxlmYMl+GW97qipFwxTmDVoRDIMgwhSr8eR6YBtImT/7YkIO2uqmTuun
# DATA Tm6m9HzOlE4KYn3qsqC8uSvd53URCE9LfvOcuZ22eOlSWOdKnCxrCPLJQ9NShYsCmfE1WNkrII76jIgFbihv7qU7B7VxJV5LPV+W
# DATA EzuUOzSZhoomVJKMoXVbKbQGYxa5gmOUjCE8TWYV2VfMP+W1FxFrHck0nrd2QYcR83Te1ZTDA6qgUuVGntBTIUV9esc+diIKFWgP
# DATA bDKWn6SXMyMHunxaDP3kuQizjzUj57RjL1My/elYSplq6YwlZywtM5YyXZVzM7/wbuaVRtbT11TXNZ+qc8Cy0ofwAAzpPt6MlGqs
# DATA j8ZompABnmtke1OaH7OreRwqDewFeW9qLkYB3FIGj9UUn+vQnGM5YzUsiqib+2hc1c2YRyQqXaOvjGEz7na9YD+OOrz6OYyjhF3i
# DATA Y62pLd1BCh5PE6YV3QrefRqivS6FJiLqCa+TylFiDL59iUvC+xcRyKHRAqeeZdpKqNFPJ2K4sYwcmN8dTYRDjAveu0pn2xtE7XE8
# DATA 6rEDRuHjwqDNbnk8TzkA3Wp0X8s98am7J2BbY6jU4HWm3A8nYkYkqfRzP8ZGlglovrIBbxQw1NDq9jRAr+DdRmZS0NFopMDbCIJd
# DATA cjc9LGzjKqO3A7nLLnMPZyTQFw+ROxr9LunmVHkH9DZeGV+TvPcC2DXCLd6Ljeo8rrK5RSUBs1gKWGPnqdSlkk/iQTwexwdK31uq
# DATA P6+S66Lhqu9JJg6xrzOetqEBwxh08V2lh3jTtAnD3UDTqagw8CnK8rr0vMHy/OwZwwLPAiCnTxYdT0FCWItigSpF+BiD1ISHsB6Z
# DATA DLZhSW0SkwY29RIxDen2Lk6ooymYcVCqA3CIggnAix6FDJ9HzaNsHEghMXmaLMs9VOU+SPQUmekQAzPWlOJRMp9IsaeOIwW9KvWc
# DATA V64QH8lRyYXpvEcY0ebBJrOR1up189pxjGFupVd5nRM5u1BiSmFN5qV+ZX7lGV/ry2vpF2lWpvGd72t4uUQaTcrCEmYBN6LzfRsv
# DATA mNzjkjWVdYJOx+qE0VLO9628dIJ936sbZvaF16f9M/rin9/ZT4q4pLd14nic2HzLf5v9cPT3AFIe/TNzJ79iwuWXR7+Z/Q8QJWff
# DATA zr5ZBFz+GxMsgaf80pt9h38YZvnd7Nujv/cYffnl0T/Sn6+FcKkCphcx1vJ7Cvyb2Z81vZLBmHTbd6BcfnP0T/TbHx3C8urP2+7L
# DATA TGscw0hiUxiLRvF0rzdhRo7ITKvhtR9NoK4hp4jNRGw61LYLmVIY9QKGt8qAzxZMIjM3YFBgFgZ8BnUtv/I+77igvjDqe5+SxchG
# DATA lCNZpnM43QtcNsZyacFcHNCS62VizR91NRXkUfZmVFZz611VczG8nSfNkoxVFlJQa5iy14SaxMiRLDcorXMHWd5WW6v61DwO8wdB
# DATA /1FKaiKzGrwd4H9UsmDrtgMcN6JRdgx5NoXXCToYIQw0ahiGZORjAZ7q5SHPDRQFCefnRwsky2Nq3mqzZFlzelpEy2MS4XiWbow/
# DATA yxivYZanHdpfCNfspQ3rFzOqbzSon2RMv4QhXerlkhwwA/pTbD8XQbhcklSP5qH0idlzgVomleQiljle5wyQ7VEb4yxSzMldFmXe
# DATA +KweHscCCpS+qYV1c45vwHEbZlB7m8AtM45uREklw2h/srsbW/28A5pjYw1YlA8SoQJ6HySpCSUjP1lu2OXdpZhFMAQETRgNeW3J
# DATA 0C5h7UTyAuUZRqHxQtZtCw2pfKudkMbIQURmw0Ev5FgEHpsmvMGuGzrapaNdOtrlBdIuNxliNprSbGQTX7Z5fxrr/szGvUNeOuSl
# DATA Q1465KVDXjrkpUNeOuSlQ1465KVDXjrkpUNeOuSlQ1465KVDXjrkpUNeOuSlQ1465KVDXjrkpUNeOuSlQ1465OWVQV6WKpWgWjst
# DATA 8rIRNlvdZwh5uWTl+aTwy0rJq9RqHuWb55eLfb9Y9fx68Z1KveHVG/1So+SVG3NcS7q3tYjDHPjNsleijK76+Qb93fSatXylmvf9
# DATA fInCr/7i3YpPYTeq/Vo57xfrXqPu+aV6vkq3VPJlen0zX6rmy/W5MqmG9VZnkQ9YpmjXP/OrxXy16JUavlecVMoNr7hfb7xVKWfD
# DATA qLUbnXppMYxGxatWip/lS8V6vkGRKlXyPuUFxaiKmOYb9WPImiZyCxw9vyGva0djzJbaXPw1joTX5qL1peaOBVSYiW+n2qhUKqeg
# DATA 5XH91bQ8aQoWLa9Vq4ZlfwNaXq0TZmh5Yb1TbbZSWl61W4NtbWh55ValUUppeY16xffDC6flcbXPrzcM2Ls/55umosLZyy+sALRt
# DATA kGGnSaIXcW4qXxf9f/hDLfzmcWsIy42dVfA3K5bHU/hsyJ48eDLIXmURspcGcwLInnZArswjO6dVhiqMnap/tseoxHYaGwNmEFux
# DATA jUCP3WqBq7iafZfma87OqjXmxDE5YYh2Dj7n4HMOPufgcw4+5+BzDj7n4HMOPufgcw4+5+BzLxB8jtOG0wh5bfNQGl9ZN6Axgkhy
# DATA iOWGlvannqGPoTfo797a7i/wnVSKd3RH9goF8/gTmdZ85OHDzrV+tpJxzd8pfBpHQwrgY/oPfKibxrz8eEsfO0/jUpg8Rr5+vPXa
# DATA wol0FcA1fNakqDtmh4IOVYOfNFvJKYS7g9VrDla7A9UvyIHqk+qFP92D1uyXTF1piziifkYLcy+OOzhb7LGf0ByzZZIEAlmjs/20
# DATA z2c/C2cU+e9z1mpfdpD8vFXbl5/LX6rfvsEx+dRPa/TDQxGoQ2lr2UlVOYzGzIOQopDEgxBCMHy0Vqoan4BX7jcmsohuYPZ8eXpy
# DATA PAcZZLI108bOc0bomcIDHHe7cEzrA82ie4jAparxK+YPn59ERHyhmsiB3CC1Tp6OWM3TOM1qnncGlTOolqjRpRXKCdY4wZrT2lEr
# DATA 7bWLEbLhPl03A7KkRLuCNTB68STeGwejniUq/tR0084BYEnj8mtKhsYavU6oWSzGAAI5R8FiNfbrwXwQjDhzrDF/mfLtuagWf8jy
# DATA 3tI3Um2EQgp6vgsQLn4Dtjq/aOiFjykfvWR47vLBLFr89jCZ9oOJqJcfquQdIKEj6sS7HvV3/f5FyBZPWVNporkzU9YAn2sN5/ve
# DATA qihPQ+K744kIvR7naPg733cx/fFuOE5YigkrVcy3F1kYZhvlg4gM+OmIGmR4zmrU9bQTnbOgqTgD8GCFASIG9zlLRM+xJtNpmQSZ
# DATA dUzSQ1oryBscGvNDehuDo0wBkLaiulkOShXlMTmw649qQoep+pQMaHLiKFkhLdUGYFHrSlm6VFAFYnEp7z4EvsOhx+CVYZsKSstP
# DATA dRX1gPI+ZxSyYtU7a0lTLDwdaq0knhGNp60WRPK5XJhJjGoS9xlfLOOAaByNpxDy8nSmGR0v5d4M5QVmsTtQuqmboR6fn+mHZVC4
# DATA CYibgCxMQLIWppuCuClIdgqycmLxtLU0Fa+DmRa9YMSw4QAzDFscOwmV7p6WgpwTi2TUjlaHVOijUCYzls7jxBaAxFjZPwA/aSq4
# DATA kHmJR2mxU2rK1HdRKeyHS5QeN1Xb5NSObr3BS5tpvFuH6eyIucutadTvGC0+FRl2NC66jdXhUQtAr9HbstrPwCp8UhaWsoD0jyk8
# DATA 21xhFYEes2K4Z5PFWdm9QkO3lZQsBFy912whgFWqPr8sGyPUy607TM9qP/VyzD1savhhDR5jLDUbdR/blrFy5M7fThNUdZjhTf60
# DATA +s52Pxq0OKL4sPo+6phjbMqiO1+Xj+m91yVtt+Yw5drWlNV429TEiLLG0MyULjYDS7NXZ6RTyzkYd8z0lDc/yERV5WM2H+bAXLyT
# DATA 2nQHsrNAJrZTvr3iPRqYZMzH22QqlCPLt+5FzGrqhAwTotZaFi/BIE4m/UMFv8RPsBKNFDuv1QivKxpOZAgMRQ4TuySTXqz0RAOB
# DATA nmvxWAaKD43ULLVcnhZr97aSwvRgmSnrUB3UutwMrJ0gAz+kOXGffffRuE3TxTQLMUeljgEoLrujU7MceEqoW/hUbdGhnuwOrxKw
# DATA bcx7K2G2D+IWHqHeL5Q6TUXxKJFFM0UB47I4j+yyWskJ86u5Nr9Mk5MMex+Sn9Qu9kKTVfAm8D3ZPDIILsnIgvchjZk5j1XyIjLC
# DATA DpX/SUHEqDsXSpzsVhF3mObM07DBGLewcx5ZZTqeE2ZUfW1GqV5Msukt+HHEnI+GVq3iV1OFOKBYJuyICcZ9tXqqfTNwImAbXACt
# DATA Wlnp4mk2fob3b+8w9ReGWALEnnwh5wI4xn0et0NI6jK6gm96qm2yeoI2+Q5AdOjTqN3lKdF5gVyZ2mZfpuYm1DqVkdbKWxgkh1jc
# DATA 00Q4eoRsfpEe5vwUWyQBxsuakT/NCuaXNq9h78RUxDRG9sNDdhOkdaxPv6QWjvLuisOPZrfUBNkTlxpryBDq4dlhpRdR1aKoWFtQ
# DATA B8aJnFjVUbJWxAUFGuE4ai/Nt+xALHvr7IHYXJFsuPVerHfBaeVpNsHU7jQ4RVRJKkq0zu/CcQyx58UBkbLERuEEaF4bJfbfBSTm
# DATA zf4we+Ix1gv0rz8f/ZfZk9mfZ98uYsT+n9k3s+/ysz8BAHb0KwDI/gJc2NFXdP33s+/p79/S3z/Mfjf7wTv6WkJH0N8COvZk9qej
# DATA X8++O/qa/v0N3gQWGb2ZwnhCITzRYLI/z544mtgzQIEeysoP9vG0lUp9SoEehfGI+Y0MWOehndqeGIidGMrn7G3EQGO5pJUYLt+F
# DATA PjoVVuc3UA8SiYQ8O4/XUsXehLnE7PbhocOJ2T4U1RFcNk0sWyAXixGLhtYa7uu6lupfFlliwwkOAZo+Fl9lpAvH58kTCyaCKOgF
# DATA CQ2nsGDJ0o27XYcT27TUzp0pdifot7HqGMoC2GEKqA4GvNOel0D6vE7idTGV8JgLx3J/ZpUDJN3BIOTJL8YSXkeMfhEyfcPrROFk
# DATA CUbs2Eq32jrJtKWnxxA7NgWOI+ZG9/MY3TVP7MSD+guxKHJZA/o5j+cbL4acaDS/pMFcaqSdB+l2q6ffdC4CJWanVRzDagdHL6bn
# DATA sPiQTShSYGKpCwuLRGuS/jYY7P1RIlQlTtokSB6pvSqIQDTEyTEc41NZshlKDAAjGar3wetSsKZOSnaSaiPDelvbBIBPxdhoB5sA
# DATA a1sRGQhL7IIpdBeiyTJ7QFkDDD6CHYDVq+QRBWbiEcE5zrWJ6lcfu7Sxh2w6GUdSZvGwHY6HieOIOY6Y44hdMEdso5FmwxMYGxrH
# DATA l2bkn873eA4mvqOJOZqYo4k5mpijiTmamKOJOZqYo4k5mpijiTmamKOJOZqYo4k5mpijiTmamKOJOZqYo4k5mpijiTmamKOJOZqY
# DATA o4k5mtjVoYm1q6VF0tWmNLFutxI2niGamL3sfFKMmF8te+Vm/bN8uZj3KX/q5bxfrfXzFWC1/M98v5yven6l5PnFklcv5ese7sId
# DATA fgMYsGzWdbrNZr27QBgD4KtSbHolekel7lWa+SZdKHmNGoKselVgvDwfYTfxunIzG2y11ug0ukvAXOWiBeYqNasGzOUXs/WhValX
# DATA wiUBVCtWAGWL7NVYrBKVZWSwUv2kz1v5Ui7XvTLlQ6nqNfL0l+8PShWf8shD5hY5i1cnxC5FurNSrfaq9cYc6cw8sEA6q52CU8Yt
# DATA w3DKuJFZnDKqR/V6sAGnLOiWM5yybqlTb9csTlmz1q2nnLJOo11pVVJOWalRK9fqF84pG4WTYyllGF/0fRtgvixHWZndZIUGL49h
# DATA SNtZJIGZkDXmLDPTrVR/6lXpT6nKTscMmktyVEJQEd7MqaZSZRxrJTPdnXt7qcK+QHbjzdk24nlag/DS6cpl4rdmCM/cpl1gDtnl
# DATA kF0O2eWQXQ7Z5ZBdDtnlkF0O2eWQXQ7Z5ZBdLxiyS1kcFoerExwmu+8Gk16h249pYgOz7+MtHMai1P8MJs11dY3PR+GifKVpFgxV
# DATA ajVsfX68dXtEE7zHcFGG/UPKjWsI+hrlSncqcmF8PKxr6Vyps1a8igRSFpBa+jBXoA5nQYMMQcqxm4APaeOAijmDJXp/jrLljh2f
# DATA 9NixO278vB43Pg1e6wocQ2b3nfZ3radsiYCViffSo8pL+FpX5fDyM3WG7yKAW9nj1udM2pqrDKdFbFmO1PQQucrpFAsCeUYRkFeq
# DATA K5xdvfKtN3iCz7pyWoeOqw+EQodKb04OwprqcxDQE634AKedw71pH/J9WnZuADnRuAs1/M50zBU0GA+09L06E8/v1hG4TbZ1RMYv
# DATA b5vVUdCUMMqeLhZJW6zFOYGfyOPNKWKZYKm1z2mDnh23BZyobIV4cYdssum4ZYQnX5CjnlYYzq5ydtUasTa7cjldF6frclKDag1u
# DATA 62L0Xv5mGB+g+xfFgVawJxprkNxQA5t/+XJi50DX4hUItQNEX8tow/NEn65+MITeQqhkWIxbzNt+tLczRwIa8jpQCtpRQZhuSn/P
# DATA 4JAo0dQlQ09mELG8bbGAPpt6FtmSI8YR9nKmP66Qsxc/BIA+tmDLCFtcabDfPja++vm0X9UXUghXo7gsznaMsV3HjvKaCLOnhClN
# DATA cFenOjbIqGPiqh41UdXfM7iwtfH018RyjqCk1pfQWpXTRdTIuapblCRUqlsvy15TFU+1xmhr+aaXpHeJ9iUFNP4qZut1CeJsFCiL
# DATA 2WS1b1v4SOnTK8RLgGZv9AFfh+vJbsDcoFkrJXwciYoLD3focbQL6rMp9ULQKk+me3she6ABjOCVCdVBxGNgLABVYlVpjMIc6BCA
# DATA ir6mcQkDjX3jqt1BQIVM+Sn746looAcDheBgzzBioUAF4zSRkbwTdVk6ZSL6Q6zs7KmtvKGJj8jRQ5qIo7FEnSiVJGJZZXgaERkv
# DATA GFGdwwC3KdvpOTF2MyOYM3edubvS3F0wbZzF6yze1SbsFVE4vMPqe9As7mKQiYYsY7ac76T5sqkU4DgcRIzoyK1S3XtDmIILww0L
# DATA m+1Now5whunASKFRe+1MASDk4W3eBM5CExYEDs19NK4bpqn2PfFQ/wFzAjCejWMaOoKJHnPZDh9QA5/ChFJ2QLA3DjW+cnHIVPqH
# DATA FFKHhmqTHLiqFgZOlgaEuAx7jkLWhPOCCSo0RfimTW3XZMjwMW+PwjsiQA0o11fMCETiLd7n/U2Kwan5uSPN8MJGTgGFPA7H7Qj7
# DATA HTMQVMlwLhgW7bOECpWXrOC9Cc4Wd6PsTWNoVw82F9/FABMQK+GueyeccD/LyYBpE0zm/G04uGYi6/HhBrBP1qXxtpajNP29TuSH
# DATA mLVp9o7q+6EymRPNPQ0mwiNYf6SC7ic5pmMkhtqpjS4xk95DYOgpD2GCqY2WPLKMeUhqwdIOO1E7kBJU+Exk5UJNtzBn4WMa8/qH
# DATA 61L5Hh8pNuYX40t0Om/zTk91SGQ6zsGTzArjA138PH1UpJwI8BNlvg6hxKfEPy1GGicpq1RZ8O6H4SOmhMAtyzwP5CXfqqqFVqzM
# DATA 8GXYfyrcEKgtwkGsHcVBwpPaYG8YJ1GyQOZgQ+w4ne8HMXVMnJ9pF8St5sSkaPZp6zHoXDjRlptbNQa4t9mJfQFk6HdRffU+GGqu
# DATA Aaqu6L/racoFUKLvZJzlaLNU3kKXvQBS9DvRhGdlY+q2IAQpUEjFrOGeUwQmLwAWfbcv70QHyalNGxdPszoXAIq+TR2QbvHopTpG
# DATA X5eLFN6iceec2cnP+/zN4uLQU5PExuL8KyA4s+9nT45+Nfv+6J9n33hHXwJRQ1+/ocvfHv1mkYzzb4y6+XeG2mTvnv2RKTke/fTV
# DATA 7Lezb47+SYXyX8HFoWs/HP09nqBX/YZ++TO98I/e0T9kSDsWTMehcZ4BsjCD2Yx2rTCy4PkF0iMn21CFC9zlbusAUO4DZVHthawY
# DATA /AgOZ8EJTzQrkSGjPIiCIbjXX0/AeScMuvwWh7/JzDG5vV82/cYqjItD30jS0m6R606X52Hzt2LkMDfyVG/cO5z0BueJu+FNtjTt
# DATA 6aHGd3hGAOQeb8XE7Q57c2yJnTvvBpPcuIU5Jtcz7bHGThE1Heb+pR+MB2ppKp18Rom4ohf2UIt+Otu2Mpeg0qJeDNM6Ml3g4F7A
# DATA 36yvf6uNj7QdPS3szfqYO+KNG7RPMGhrsM3JxuoXwxd8OeP0eQ7TG43Smw/SFz9GS/UziTYD8uW1hYsg1Zj0CCE5mU+I3n+RbmJg
# DATA e6IXDzQMxioTmenSgIbBLuhwQpmCbogUiWIst+PpWNgU6fiqEy5H2eklyCsOfjNujZriZ8bgwDjX9ehtxu2EbuxM+6HeEslLWPAq
# DATA eskobEdhkjPxT9nFytHaj8T1GlJnG3TDyWHGFajSwThdxkQzCrgticomyAFqHKDGAWrOH1Bz/MCx0ZxjE/v1cuzv05jfZ7W+HYzG
# DATA wWgcjMbBaByMxsFoHIzGwWgcjMbBaByMxsFoHIzGwWgcjMbBaByMxsFoHIzGwWgcjMbBaByMxsFoHIzGwWgcjMbBaK4OjKZcCcud
# DATA 08Jo/G71mYLRmOXmk5JoyqWGV64Ue4yfKVU8v1J+q1wtZbOj3W0Uq4v8kwoloFyp/9wvlef5J5Vqu9JYxj/hUsoGU242vVKl9J/9
# DATA ZskrlYr0p+41/c/8asNreH695PlVn95V9krN8mclv5b3y1SGIOZU8n6NbsnTN7qpQjf59EDlP5ea9GjJK1MI5cZnPrzIFa9C95Rr
# DATA mXRVwkazVlwExEiE8mTC532/MfArlC94Ua0IPM9cWtvNTjNoL0urQs9QKUZkfih2TaVYTdk1lWbRqsAV+XK4pDZ32mGt3T0FO4Yr
# DATA smHHcJuw2DGVUj2olo9lx7S6nW4tw46h+DTaLYsdU641OSBhx1An0QxCix1TrbbKlQtnx/SpFRwLj4HT6Iv0VkN5sTguKnWLjj12
# DATA 7pXo38ZPbXO7zuZDGuTxSBqbN8Ob7WRv8bJYGNdVYcn6KVlYHpYqvZr8yYTmKYvGAGV4FDW9f4ZcI0U8l2IKE5aRV5U/xjUqyW7A
# DATA uLL9Ob61xqOCqFOG+fRH/astTLZeeUBcSavZoCyzWZedYy/NiJUBOaiNg9o4qI2D2jiojYPaOKiNg9o4qI2D2jiojYPavGBQG20Q
# DATA ammfrZ1X1o1mDL/RvT6fulCP5dAHLu1aPZUyq1Lt3op077XLJvHOTbTzj7fupGpeOKxiybkMKYeVpgumr1lmjTn54M4Nu3PD1skX
# DATA d3rYnR4+7vTwSq3JCzlV/CpqLpTm0sDNyeKnqj9xDnrp0JrDmw/C8BGfcJQ2e0qtuXRsOT+1uTDsK1XulqySUIZo9UHl6L4A2Tl9
# DATA 3liB20ZUqp0xtOc8miOF/cML0Jx7e4hDzRPpYROllA17uZsKVF+A+NwDdn2pNJIJonpzqhM0duShft25AN25e3KUGD5AMuVUkg1c
# DATA 4ELKlbXn3sNZ68AI0KHlyQgHk4XMS+yFmo7Dc1afUx4YIx2fajJmlAHSw606IebULGUYuoBJpgexJOpTUXiRgIeE6txhfe6NCqm6
# DATA Zmd8qDM6RTUE/QNwCwchS8jjFixUkaHR7xe8d6KuaQ454B76i21RqagOEZWx16MfxyEWrPqH8iR3LwdBItHRRCGlVst1UFTe0djg
# DATA zRXtappUYIl9XwVArYOiKfWlB9/gWJ2Ih04mPdqlIWWVZIDOFX3cn7rJIU6+8zYDGk9YCoBG6nmJn7mR6l6I44DqFLdMWuUOGXeO
# DATA l41/xk8eO+Sks99T+91Z7M+dxX5SpORT1AHixXyzEL2eI/lGxPLnCo4C0fOhx3t510AkL1k+6MrLaVwEHzIVOTpvOKQtB3VaMqS1
# DATA SUFPm+7hWJWpDjLxY+EUJTxVmitI7GqQUlS7G0FsfHUsD4MGgC10Gtp42+tPB9EwntIU0dhEQ6rkMURsRmG/D2l3jKE9pbhO9tew
# DATA 4L3fErl9Mkyw6RpaSj0ySRXmgHk2+u12NN6EgcZ3cWJ0LN6DXURBUOyo8lKtscwuNvn4/EjI2xAOE2ipBwlLqEsL0RrPA0hYj9e9
# DATA n93QXubdb0oLSsi8THgpuuC9GycTbf+JuBCzf3SsbyKDpH2BvQTlG+qvYRtA2J66EarqLBsyH5PnXSTG6hmcreZsNXtkcM7WF9fZ
# DATA upo5+TQlHN/lxUpdn5UAGx+9tqCUkNZjOMI+tNuk/aTOmxy7ERgwyU407TgseHdTMUCcwhGVNoP24TJkp0Fg6QeyT5N9B92o7SU0
# DATA 3W8bz0qLt5KlmoGiubihBiSnWBwfaeOXtT7EZBiMx5onxIdL8B54fZYYieqM4yLtUq1zo5LyJ+UnU54s/WMKRDRXOMeBHQk5HHla
# DATA uZ/ift9KwVICpFk852oin1+WLQHq5dYdpqO0n3o55g4zdd9h9RkjZr+vl0Yj+ENjZc3N3052A7eq+GD1PXts9jAyiz+tvrPFdhpr
# DATA ZI/FStF3XpdUpfkg47H2FsoKtO3nw9CwxlW41ma0PJ/BuGOc8LzgL+54lYNWDsyBpHhnsGn9spTOVWg85Zy4bRIwH2PJyxEbbHcg
# DATA 4hiNIWSKep+arbDX8kqTMycSo3nMzLQGKQ1jg7gTsh9/AnsWhp+24ASlZDsT4YA0Up0hCw1pI3vi/YIG3ILtX93Ql+qZbXJsaWST
# DATA YrJGS5gB8Irlbm5E9IzldJ23ZU9UPGnlO2EJ3V9dQroaSyHdH7EPNltC1Iy5IxGPO7Av0Mrskf0jbtDAk7qurH6LHWjWQPC8rIKI
# DATA 1GoM9VFMOVC62MGorJSzl42dgqtfMHc3LZi7wbjPorJBf6AL5n7cZRjrkEY11kw9wCSPRtC97Nys4N3ejyPMjCnvjVs/Z7u+uVRG
# DATA 1L9gctZRs0RMD89cHnbEL6080r73hOXx16vLQ/fiUh5/TQbLQkc2bbenfVaTxSKgOkmoGoeerCqWHvVSvJKA89g0ZBS8t6h1Heao
# DATA CMkMiaO+qBwPuBeLBwORfybjYiAsMfopQg6a9eKzF1SaoqtfTPc2LaZ701Zrvj97lUWsVW8WDj+ND9MeTItxFbwPI5rudqbU0e/J
# DATA UpSRT9arQqmFB6Y25VU7mAod78xlYUf76ndib2zaib0ajTu8Y2AIBxA1jqHVeHqieN2bDqJOHguFLDGuyoNHnYQNe0gLTWCZfxho
# DATA LnW6zm/z9lDCprejkMh4UtsmoIUM99CZy2kxQacqraz9J9sYbfvPXJG8v/VerDccag1uMfnF4ualf4ZaBjRjQXboUlYLpxfDRHum
# DATA PV4pCy3pxWEGhfZ/zf796OvZb49+DVYZMGb0+avZN7Pfz76nv3/LeLQ/egw7+3b2p6NfL4LR/pUxak9mf6Jnf+fRXxzg7NschTj7
# DATA A31j9Bn974fZN+YlNkmNbvrz7Bt8Uhy134OKhvfLe3+Y/eXonx0V7RmAcpttDrzlNZ4caOyqIXNDvFjIqzmeGfE2qxAmnmYBABoK
# DATA dwLLyFAHIHAGdKAj0A0U0ZXq8XjCe8bwXFeWsIxTAJ6OteQ0KMujKYid7/Bptq+Pu4jLpqfNF8jFIdRotAj68V6K+OIdhvzyeQ73
# DATA 9W6UdtNvRBML33F+DDWY0urcBmpoLCM4Z4PDpx1fWufOT3tXMOBei4wL7OiieX+Pxh0zvcxpIyuJcRgKGQlDFslEd6f2tGJ+o0jj
# DATA j6GSEqadE+t85cimkuXIccieRSbM6mMCAyoiwWtgsJossNXW18vVRsxcK3tagLX10XeANTf+n/P4ryFspxj2X4jlvcsZ8s99xN9o
# DATA wD/BeH/xw71UxGzSzSh/tZrPRXDbsgnnQZIzxEDHTKpbhwgpJ2cYx1N5lcR1IkCnZBBg4cssvXnSL7XCBC6tcIylSU40DdTpsQUV
# DATA vU7UNWw3Svahp0gmGzLbxspc4201OLJCBgX7JcL2I4xNCk3GdUy4V3xqmHcCCW0uSngPVTIRGhcvzYbJREwF5EtqOdxUFDPQsyZT
# DATA CmEQDKddfB7bRoLyvMJPwDbN+DAfDx2yzSHbHLLtApFtG4wuG010NjGJL9GuP41Zf1ar3oHbHLjNgdscuM2B2xy4zYHbHLjNgdsc
# DATA uM2B2xy4zYHbHLjNgdscuM2B2xy4zYHbHLjNgdscuM2B2xy4zYHbHLjNgdscuO3KgNv8arldLp4W3Fbt1sLuMwRuy645n5TeRraq
# DATA V640PqtV8+Wa1yjn/XKpT/+USl6j6vlF+qXs+SX6VMuXyv1a06vWvGbRK9U/K1foqleuepXSW77f/CzfyJfrXsnPV+eyNGx2S53W
# DATA HPTMr1dq5coy6FlzseRKRa9SrPaq9dJ+ufYWfc2+wISVpbCVKAWlWtWr+3m/MchX6l6l4dWLeb9OXypepebVGvRl44j55YWYVX1A
# DATA 4uqf5ctUqHnkRe1dCgCx7ZfpQoYWxzs5sy8Lu/XaCsydqsDtaMwn7B5LpS+l6De/ziA5VjWoZVuACZYCgGHjydNFZK0nDzca2Wrf
# DATA 7fJ33f+yHCqLv5YbVG8ojBNi47gZaWyctEgLGxdWG5VqNYuNo5sqpVoGGzcHkhNsXLPTTLFxlXatWq2n2LhOu93qpti4ZqfcLIYX
# DATA jo1D+zseG1fWRoGYBPqZFfw4JHPOv1j9qVehP2X6U6v+1A5ijhf39oCmEpMctgIjvt57rNhBX+2Y29OkarF4c96ZJ+6eXGP/IMer
# DATA ZCtWxFQ0AK8afb7pUkGhYuWFVx5ng/H0foqMQWLmS9hVrV182suZZdqpTCrRH7+qTX72FUUTsrDaGZCd9mFTv1xawM8VV/PlTO7n
# DATA 7BxYY4ock0C2EhxHznHkHEfOceQcR85x5BxHznHkHEfOceQcR85x5F4wjpyyOLIdQDSk8Hdh7328JW2OEn5NvkMRhrOBTcyPtx4E
# DATA Y6jQ8iOe3IzmdY0vULV4A5vptv2da5Qb7UHhY/pveNs6Jf76B9ljePzwu8GkV+AZ+jaH8zO/UEUI6fG+JYfGU+VbSHGZbl+j5tJj
# DATA K+4QtTtEvckhavtokztL7c5Sr9FLfrpnrOVocE6f9V1y0vqeORcodSSXVVYzh3rlwKoSZOGzxLCjD5QOs5zkDVllPz08OQoOMZmW
# DATA w5PQWhlaJyc31kB+Q1SPW8KI6oBAhVcHpkNHR+B0jzfRPW4HyTRQsmn4tPpOdKmUtbj1Q/m4+l7qYDtxzBn9vnx8FhSQ07w4oQji
# DATA ndUiiDpXRQSRjLLxYQc6RMFwP0hSBUScnKTmBQXxdsxuk+lohHPP2GiAw2jeWGQhE+A55DA7e8GoqYUFj1p1hKPDczo6PB52xoc5
# DATA LwySQ24oZ9c9nEvDpUlUWvXv/BRDTU1WOtWwHcZTmJFp2bSnSY9qbsgiuTiDLkeoA5GrZjMnNSJgVcIuEQwDCqoH7h26iFSZWuk5
# DATA 8PHwKeoH/KUtzTw5kzp1moBnoGA+3Lhg7lFVz8OtcggNcEs5lA8256hERiG3Hm42uoEwSAYFR/0RGo7WDcU5QihWQTE8HLFtiAy3
# DATA 1DREcABrWzK+Rf1ePGXp0bPru2aScmmldOrO7Z1NO7d3I+ycgYbHdGwpI9MEheZ82BU4iUe66XSj8QDipNORpwomHrMEG/8q6iUH
# DATA lKhx3JLubhziK+uGTYc9MqqgbmDLeJylSDIxv7QSsQbJExbJg9VFYoZbKZMH4yDqi15KQGaNKRT6PoFxAvstlhzu0LQHRh6qpqFh
# DATA jgPVHJRmNWDCWmkmVZJIxd5EhKV/KGpvZy6YbPSvflu5v2lb+VDmpDRBjUZUhU3BoHbDcqapu2wRgmHNwzhPR6HqMUp4vMc0Hzxa
# DATA bMxVyKxENMOVSPiERa1RuvCcnrko5mL84modPw9yIvpx591y3q1NvFt2FXPeLefd2tiLtdIJdjHeLRbeMgC8wNuLYxHF076tK6tf
# DATA u873hSMNnu0BW3BqCd0UG0bUPmR9LeNtUsszjGYaYv89T1TVQul2e7Cj3F66YcqkFKUooZrnTVeWXjGunxLvrh2j50YvNojYQCrx
# DATA tupBwFte9UbecMRbrwv+agcZryChlseqXEdGtSzrJ1M3mpjpBxdcU74i9MLu6dzwfK89WO3H8gtVdiBQYFE4prsL1cz9C74sZWEZ
# DATA R6FsuqEgXtfyhXO9rGUmofwoCny4SKdKdl/Zpkt6SZp4JObZiMbDiWxIvy5BnNEAEiMFg5HV3mw1ywdjcb8KMRb9wIJKdJ/1Gofa
# DATA S5uTGQPbcOwVCfaCSHZdYUu8YKRo9lDwDOQuracFjwstx4OfBWRh8co0SOhVJto6xutgTY2ioWCsECZZxEaCEAuKrKCGQ2OQdGwd
# DATA SvMUYb4ACpT2KmIy3QO/lncKpGuYato61BKUrFeZyk5O2UI99Mx2Ab0nbsQ2jMbLIqufe8MzHWqc6elMz01MT2drPr+25krr8Aqq
# DATA VfOJDnO6YNEM61tm6JswOzlWoJCPQ1kmTLQVmj7Eskvc+V49deurL/nKf8s5nVsvUw8637D0sUCEa45wNeSEn3VmUS4Eff42L8I9
# DATA f1xPmmk7xmRB3nU4bIv5bfSvbr2/cNqPd/BRIS6Im1tP8RdOywbC4umxFW2PzcHBD4JDnr5Az9kYZnd4yU4mR0OzKAh/4h6FNDqU
# DATA 5UWZO4FGOAr2ee5S8O7xctZEW1DqHmWfoVbCZSzOODZ45te6AqyHk5WmaR0bVYL5yvT641EfoSbRY2xdl2VIqd6XDve4dOMpxZRR
# DATA hdoP+3tT6i5sWNm/HX199CvGkoEg9i1//hPQZYwN+x2IYvjl6OtFStn/bn78avbd7FugyP7CF3539PXsT7iU82Z/mD1hFNmv8B03
# DATA 8OuO/pH+AET2W3odQGbf0s9PGGX2HQXwPX47+pKC+Q6wsqMvPQrjCV34R1wEGs2xy54J6xBp46kX/CEsV65r7w0QSYPxI6zyBcMw
# DATA B7cHzUrHPHccBTL9wSBDM1QcleY1JOhleNMhB8ba5NOoz2xUatEB7+akiWUwEUhqiK361JmtpZYJTDqUgdJBy2xb0eowLhtdNlcq
# DATA F0cu60RyDjMxd76mrnBFXaCXYdwzd1Klk5o4Pmd4Gc/zo4Q3IKA58M4wHVVHMNus1M6dYqY7m27EzwV9cSol7V7Ymco2kb6w4yH5
# DATA wSBn7sU8Vnv1/Gp+EA1hawd9qtzYR3JTe3oZnSFW2DikgAWkEA3RBYsZqCwjaZN9g2/etGquNnGyTe1p4cvWRt7Ry5wFcG4WgOaW
# DATA nXzgfyEcRJc56J/3mL/RkH/CEf/CB3ypj5nE2/SyK9F8LoJblkmxF8ocPRGPFFO4vbib3bfH2TDpUSz3eN0EjS7CPk1jGTHiaBCM
# DATA OOHyWvRRcm6AaieoS1hq0cgk2a/JI67Ue8+IsyUbYss451Sl8Cg7pnidDPgAgoi77EAbBlQECWLpdXDgBy9/NIwP5HRER20uBTZq
# DATA FHJR9+LpGOwvZlBFraiPrIJ1x6AVGo8YNwVjQTQQGM9lzhAokNMwXg6fchwzxzFzHLML5JhtONJsNOXZwD6+PBP/NBb+GQ18BzJz
# DATA IDMHMnMgMwcycyAzBzJzIDMHMnMgMwcycyAzBzJzIDMHMnMgMwcycyAzBzJzIDMHMnMgMwcycyAzBzJzIDMHMnMgsysDMis1KtV6
# DATA 6bQgs2436BafIZBZZsX5pByzGuVJsdKr1Rr75Wblrdo8gqwU1trdxZws+pSVlV61UefPZUDG1OcKZSx/bjQ8n3K4XCkO/EYxT/+q
# DATA z77+PAf1opzvdEvLoF6lxkIUSlWKQrH0mV8ver4PBJtX8osTH27jxnH4sHo1qLeXvqlaW8Ch+fUquGReuZRvVjy/VgEEza9Sxvll
# DATA Jr9Vmse8rl2utZbTyiyIWh7TgQAC/VKjveYSkBnFJQWZUaQMyExwbGkLqJS79dLG+Vtb8qpSsZ6+quz7F/iqshDZ5FWlWv0CX1Ut
# DATA 2alqFC/wVTVG0elUlc85A08EleMuTUPlpHe0oHKVUq3c6GShcvMIuaVQudAP651qCpWrdmpho2ygcu1aO2xbULkyvbdRu3ConOwu
# DATA zMsygx7myjyD8PTqlLFdGmL+2c/MQ+HeDKkzj4LcIv2tsoz+Bv9nff8gVxP/pwp5EGwGeSvU17k19fQsDXR+gcQ273X5LHg2Vclk
# DATA wmFxixWur5+0GtSBdbJOr5PZYR67a7FUtRoMZ2XVGntuIc7ZadEFWoeOMecYc44x5xhzjjHnGHOOMecYc44x5xhzjjHnGHMvGGMO
# DATA dSGa0Ax/HECLnSrYTYOd2731uZmTjJJdrifSS/H5ZVz9xGr50vB3b5lmH3W3f8SPqoa787ni0mnlIoihypkvRhyNuKsW4/LmF/Lq
# DATA zlTWnnftgH4muDtcShF4zKWTJR373ry/8zO/es2vIjo6tFsSQGtK80UUqokZy82yAu0wDDsJeHf6GUDyRIYgMdpL3fBAOpCRnMoT
# DATA sS+6xCcYM8lBRuMU464268d4sWSVLD5t84RupyCLD9vbQW4/F1EhBNeUob2/87PtiJpG8ZVa8Ya/kyti0xe3eqw/7Q52b20Pbu36
# DATA lUrxlY+33qMqyUcsOVRkkDJ8OJ+6/ZjmrIPrteLOT0uVHZqBdVjParuU+3iriLv5Mf3M4Kd04+JNN9OaI1mOGrCdcKxV1YHzaJfj
# DATA t43UM2rwP778F2RschNXru0uK8zt6OVsIb7iV28UdW5yqDe/2Cl8GkdDepbBhRJp9fHakld2o2GU9JQoql/VhYnTsuJwEQDiB0Oo
# DATA TAgOAM8z9HB7rsLkda3YsasFNR6uRyZbdiiSN7nAqSTyelZBz7+yzmTklofGk4bzOcZBMobUoWOtnKHFLXTImq2oK52Zd1Hg+jx0
# DATA YfIY/YwVRwn7vg5TP0QDLsIymEZ9EM0pRTiliPVKEdYxRacX4fQiTqwXsVKn9EJ0JO5OJ2kD4F1bWtNTRnYjKnEVZYwuQ8dejBWR
# DATA cR+LFTOnXI9LqW69vt90XuaCEXovNm+oBXMlXL9Cj14NuKxIP8HJcuYhGWHvbTXyHqekb4IxUUqvpEr6leIyKf2yLaVfLxVtLX2/
# DATA ulpK3zJoEH2OOE1MaFbF1Sorp5+52co3O4gFtXyO2a1yUdsfq3X1KxzPSvX4O2scZm1JmAva+/oAI6WbDyLeUkaxMIPQcuhW+UXl
# DATA TMqEwqSB05QtN+34mM+ETDm9m45nPBTKBOSWdXmuQM7ntfcwbnKLt9+aXr2Yl8rBR48G2jF1E5k3Z39K8Z5puaykI0hPpjABzy4S
# DATA 4R3490TqRhkr2pK3lTOMxkyHJnSW3Z/p5NkMgvBH5hYlwEtVmLVnIDnDehoMN2AxB80gWKVBkxWdsalgi/yv5ZwwycDM/AEjoV6h
# DATA YN+WHoJsCNixfINnX9wia2G4eYmblxwzL8nYn25q4qYmx884nqrEHcZ4VHAdCWROP1W5e8NMRAR4wJpPpq1R6QUJi1xBcIo1x4wI
# DATA VU6U0waBOC6NEJoWa5ifXMyhF7DNxsZ+C4/WNsCEr/mhCM+FQpiFqxTtmxJDFToxUxpmdFH2JJ9NEc09/m2aHNKYO2SmFyVQOouc
# DATA ghDJ9EgPtAyk5+4ieaQDHfXiSbw3DkY8VI9CGNJK3jcas/SYJDE77E0Cxiq/G49FWVeNdfNwU0EkW5afpFbMEQuHxh0Z+rYDhUHG
# DATA NkHVsYnvHqtTB0CRQx/utvDTBCvRC2y8KDzkIAyw1Bp8e+tiH3XYqlsb+XnjUVJgkAICEU4MQRgq/hMDem6zIJzCX2hN4lRZT1i2
# DATA We09VSwtdNnCJ7B67UDq75o03cYO+2EMcut8ssRMyHJjF1QVTUUms/Au3PvqzchXMtt6IPgqZINkAf8AYC8ij7XkNsu2wajJoRIN
# DATA JSlg3sF7G08TlR8q4Ijy4fZ+HHVYkppV2gBQkCylASpmYuwAUmsjPunGu1OWT+k51n8jNBHlAJdJmY4zFtQzwtVxV2Zh0KEbDOKO
# DATA NG4UHl82ZeXpw3Nxtwufui47rWEtZZjzRtMWWSjWc6w/x40w6MAC8sZch6Wy0tjF8GJ+pQcSOw06ZGkn1CbXJfE+0OAK7jXBIGIl
# DATA EYQyeSH1DBG0vai7o7SO6PnutN8/VLwVFVN24yRcUSXdgwypkJUFpU846MVKHZE6SOwEpSIe99AOpcDQx88jasUwff7saUcLc7b0
# DATA xmrQznR+rk3nk7LCnrI6tL3nfz0s7AFGAg27ZKNK6vt6WtjVUZN+JiRVjyNIpPv+NcvrPKFiWYXs82aKzSuOL0WKKfcbq3mjUHkX
# DATA GhlBUiMSMWvivu0ODUe6E7v1HmuXCFeMpiqsTyyTJnof/Y573ohSyxm9BySzh7DLhUZG9Sa9V2YmsGlld3oMCy+CFNmhuul63F/V
# DATA PMVehp2L6stTi2CZg3EtJgSuWENyXtAfhwXGMsSjMWp0EppmJgrOgZmuyjYbMuwHuIvs3Iy3lWxuiBbbWuhsafMUUnJqyqLk2sBd
# DATA WGdbsPWeNysvxZodhC0lfm1Tzf632Tezf88f/f3sB6aMfTv7fvY7povRp6O/O/py9sQmjB19jSuLgLP/G5dnv6WHv2FE2TcefXlC
# DATA F7+ly9+DTDb7rcf3/IEZZ/8k9x39RoHMnoCkRi/4mv79jQKZcXyeIE5H/wAGGvPOfjf7gX6g+//o2GbPii0rjRwNT4uv85KVIW9i
# DATA HYjmcKIuzpO3mIKboNUjjtTKP4DKIjPkxXsU77OXJxinXiWLhIjmsRZl9tZ8NBzOzLZp047ismlmSwrm4ohm4lNJFl6urs/fLjsI
# DATA zN33woRGoLYM2FxI54w2E/eS6PnDtSILf0wtcGCzjQrv3Llmtz1L7zydGZgawIvGENKZ9pnC0TrE3zhNodxzoJ5IBMXOuXP3A7pf
# DATA NM1zmlOh97sYiAnbP/uAF3t0sb/AM9uwZq62cRab3dOim22YFMc5c9bAaa0BjTU7nRHwQji1LtEAuIjxf6Ph/2Sj/yUO/lI/F3LC
# DATA Qp09lRZ0EWSzhUQy3YyyKlmMFhhnsqzsUfVETb0hoKec99aDB3fv59TBUrUyzCXDe0bHZD/wyg4nAyM0nBIpTWmsylJ7HnSe6jF3
# DATA U7yZqQoe5TWUwbIGAFIWtYE5S42ALOBsNA478I1kjQLbGMhxM0Vn4cHAGLaVecBWAThUYh4Kcorjn9BrUroZO1WSw4SPUqp7Wo5v
# DATA 5vhmjm92oXyzzcaajSY+JzKQL9fiP43Bf272vsOeOeyZw5457JnDnjnsmcOeOeyZw5457JnDnjnsmcOeOeyZw5457JnDnjnsmcOe
# DATA OeyZw5457JnDnjnsmcOeOeyZw5457NnVwZ41K81a7bTYs3K33m09Q9izhfXnjdBnnLkq85gSJrStSilzWMyvlbK5XhaWk2R7I5Nx
# DATA nUZYDbtz+KZyo1oVVNc8vqkiWWzFQ94t8RD2VRqP8vyhtVIajco8tm4ZL6xm8cL8ZsMwqDKEtJ9UOg2/Xl6sOY0KVZ1GT+qclbyg
# DATA 1mq2g6X8tHXJKwkp7YKSV7JoXhsnjx46t+SVhfF1Qckrq6dPlDx66EzJK5dKV6KRlMuNi2sk5Zp/hkZSbhTP3Ejs5J17I8kk78SN
# DATA BMk7ayOxk3fujSSTvBM3EiTvrI2k6jeuRCOplisX10goFmdoJNV67cyNxE7euTeSTPJO3EiQvLM2Ejt5595IMsk7cSNB8k7XSGxg
# DATA a7HhVarV/UqtV25W9vOV2iDvN2tepbZfPg6guroRnIaGyZauoWGy0WzRMMutWqlRPQ0NsxgGXd+iYZZrYaNiaJitdrvTaVs0TL8q
# DATA P18sDVNt5pXZneXsUctuho/JE3Yy0W2nWpPX2Jdsm8iEivnr4j3zWxUWl8wavGRWaGCrjCyaZUJVC+ZrQ67x6ln2MT0LXL7ZML2b
# DATA ZpN742CQWaM7LrnqmSXL84s36JX6hTxfvDv1Iq7aISkv8qWIxBWwEAiWGhZRn6raZZcLms0mPDAng3eyx2hJqthtuOB7XtwutJL7
# DATA 6WidjtbpaJ2O1ulonY7W6WidjtbpaJ2O1ulonY7W6Wid50DrXERz7kUtBVDE6hxMTwXH1AwqunLdL1Ya1XrtZmbOoh7jw8N4TCMO
# DATA yTCfjnDlmo8nS5Wbio35ujrGDv2A4aTXPzScK0YkUkyoXr2B/f3bJcYivhm9KkjFd3DOXE4pj/rTxINgs6dexM+qKK16/rZXqv7U
# DATA vC0V2pF5KeXBfsiozm2Kw8+wxr+zLCSbZWidM3WCME4QJiMIs3jo2KnDOHWY06vDrFRSvkjVGN1ZQw5C2guKi5UcsNGGd95YEjJX
# DATA R8fsMoCGMlQy6EMGMlbh4KvHgAT1k5luPskg2+BGWAoS9C2OIN9U1HcanOBqmqAZzsESVJ8RNguWjDAo6iR4238TvXocENEKziTF
# DATA vmZSUz0+LaUTJEOsDfQA8IqKSbD97vHx1c+ZyJoLVkw3y/QNY6rtIG6nEEqE5Ehqt1DXNYrC46pLGkgKnkwvmajXj4t5bU2sV0L+
# DATA TBegp0w8HqpCfuahf8tIf8ZCDE3vh56J6piwPLh5dIy8DmwDLtJgwHMAXp5hQRg112zTpIrVohlqgr2RNL3JeQc9qnxkHI73Qis0
# DATA lbvdLvW1rekYvg08R5OrcQiFpmiiBX6Uv1pmHgnLcrMSE1WpQzGQWQfTrmcF7048YLcYdX05JdYz7Bj9p1R0SU3mOvJEMFa6SKkt
# DATA k0JmBxSv6Zh9q0p8aANq4POmFOOYJ24isGIi4Gz+F8LmPynp5KooRdo7JdYjT96MeMQUtURej4ZI3JBVe6htDcK17JOnJy/5bKmr
# DATA HacuPbfH4yLAJ4sCmucNP1mmQ7oUgJIpO70lRiryMsDfG7DntYmw9A5W9Vx7x6tiWhtD44Ry34r8x7jKiAUHARIRjc9gImWuzM1N
# DATA cJj302m3xiu+9eDdd3Lenfv3c2oclvbCw4LScgfEUuZFIrQ4gkpooJVUWamRSsHIfkZJOm/QYDtu4NEEw/YaouJ96Qxkw9t6WORt
# DATA KxKqEusU3YYS6FDJo3LsOEGUsE4Iml84bEMRdBhS/JQea45qL1XXnl5mE3nWrCrrWjRntgM5JupacFasaR1tBVNkg1sdMAzFnyEw
# DATA Upj9on3PBvT4UEliqlgWvLuaU4OY8+qY7sgCrxtE/el4Hc3yngSDhatVPMsXyAK3+2tngzsbfKkNriqJ88Q7T3zGultpvF8d/Xau
# DATA 0xipU5xz4Imn0HjgxVcTJdi4F/MgmRUf1y70efrZdAScYMH7OfaIHxpEC93RmbYhIjPAWGykjY2/nYnGbO9sLOSe6hZI88TXWy9r
# DATA w+8+jnlzw4Z+RaIA2DLjUH3By9eNlTiR3nsyxkcR5sar2uKsJ3tjHNMYTA27t/SGD2RM74LavOKWD2GyIZWixc1i07j1Ot55Xb9f
# DATA BqP5aChDVRlwxuLhN3VuvaY2J3INznkYVrrU98dUZoz9pKo26fCdaozIeTIY57TUNjh3wBQnPQm3o6K1Ih7vBkOqUx3bFjSRuZ1K
# DATA 4M/9LlGwTTdjf1GJjkOId/Pigba8jo/Iz6PxZApFdZYSt+KgCpjNPK6tLCnPfco47pvIvD9iRRVzA1XycMIq6SMePCmD+n1d1RMr
# DATA PtdVQV1XlW4Fl3499vu+tvPSvBeTL+gMaNDXs5yU7aOVxBWpPenF036H26WYs0NYfth4jqmVqKtLARc8ti/JAu7HhwMOguxz8KwD
# DATA iMNbMvRg0X8at3jgVBLz0yGzEFVI64Dgw/hA6ZVr0zmY9HT0PxyznD3Ve4/FTcTZzest2m/MTmeyximYQHub0UtRZ8f34AdmpKY2
# DATA LpBQgCzq23liBFL9EA52Gs7Dob63o1iP6drgusS8K65olZ5AxPPhVzfufeVZR8T0ekbKVeiF/ZHqz2TB0+qLWAafBso4A1UYhcEj
# DATA lLD0mKh7WLPshAO8wJ5hKbAChSLzQcbCoxXYUzNlx9jgc7P+ifoZDTZkiD9ftv0XX3zyxcfDrZf+6nn/j7I+7D9EhxENp4Cqjg7P
# DATA /R1Yu6xVKn+l1o3n/vWL1Wrpr4rpf39V9P16sfZXXvEyMmCKNkev/6sX878f//jH96ZCiGhTBxJ1eJxBpdhKeC9ynrEfaQXx7rzz
# DATA NvUavMxJ7Tvud3gJnx4oUFgviVQK2bZ7fNhGf/+U7EP9OU5e4tELnX4/annq8l36qm8ZmweTaUv5Z/QVHMnCcKC/T8l0eemlD+/d
# DATA vnv39XvYQL21tfUSn7F5SW2w7Mq+anY2bdNkshPe6CZbO7ybESdDtsDgu0694nVQfa+3+xHNYLZuviRbrbtJAfkAN9/9w2F7Gw/l
# DATA vC2arze2rB2oW+wUyiP0fJpbWzs72r9UCB9Hk21/5+ZL8/s+s1Hjc2QP1UP0BuodD4b85jSgsI3cynkfqcgsf/cnuZc8z/t8IqdI
# DATA bvi83SE3CB6/Ou1i76NfKzcquUdkZd6P9oZB/8bW/bff/Ju333lnK5dMOlF846Mtuk7Dw1ZuaxSN8I/6/skXOyp71MbUcDymoeeX
# DATA v9QbVRMO0L7Ai+Wy8XV1lsge4t3MaS39fAdjwSRWxypU/uto8IOvcEEd8ktwMAqv/5EcHipEyf2gG75NdtEeDing9gLy6w5Wsndw
# DATA 59w172WvuOzyLT5tszQN+oqK6wEMmW0V3/k30v3pqa35oLwvXkIlfuklmkLDTfmQ6Ubb0TAZ0Sj8UAqdJ/87N1DEyAJeQccl2AD8
# DATA ocDWRIIp1PZWfmsHP/TD4bY8SAmp+iVcw5PjsID9BLyNeHu89dHt/P8c5H9RzDcfFq7f+E/5T65tZV+I/8YBpnI/R8JeR/Fvb709
# DATA 3MdpH6sn4We2dvgZNRDvckvPJGZHJ0Ju4cqyTTV/8hAndSmmFe9nHjb0qn/Wx4HD9cLHbbJ1E5lIqhjA3hx30BugPyrw7odt9U5U
# DATA nYfYX729s5PJ04RiOgmGbVRFfjzn4fSAyU51dYeqnedvlDtqqqswpuFYxU5f39Xx/Kj4ifygb8Seb7mJDyVuvd2hYtlSj4fD/Wgc
# DATA Dwdqb7h9H03nutEe3fv5Fzty5fXhvhwJspM6XwmCfJdqwCef1ypf0M0mFju60lhZY718LnusX3ZU4zlLJuE0tBxw4a+YrEunEQ3t
# DATA HEhfsViMfH8OR285kltk5+FpCYYvjOcvPC4W5y7tbqk9K3Itfd/yZH0wTKYjDFc0u7CiqRKF//i050NKmfQUvGNwm16T8/yd+cQs
# DATA b60PP7Ga7Sc/oydxavW4mOkMt6sPPWfFjLO8QMNjOOyoA6imvU4H2yhk3FKgyQZ1b3zOD2WPdQjKHn4aJV+q1jZovq9b0VjWhH+C
# DATA tSU4NryB4ni9Frcf4XQN/qHKRw+OD3n6lJP5cpvrI04yoODQKQtMj0z/ggoSO7Co71W0PNgymNMyvU8tEt0U+hlcUnrmDx80S4Zi
# DATA upj0Auy/kuZqer9diuww5IviyFKmS+FBCNslGB++xsKC8fiQhe2ix7tb9OJh0J7iQLkZydF501S1o29OM5BK7aGyYrhXNbfseNe9
# DATA LbummUe0zzxGdxInBRDCtnU4OVx5/+GH995/752/9X4p3+7ce/32A/3l9f/pzjs5rxgD6WHC5NTRz90Oh5a+grqnA4k8NbcwGGRr
# DATA o1xTAyXaYeFTKrhtVWWucdNMXzKxE84ZrXhqu5aVWKAC2/4ocxv+2+pwLUF3KU/hU17cu/hocr2Q5vouDnvBuizgrwoNSL3wcW4x
# DATA 6HxeVQkOXfdXN/C0+cZvM+a0vJym2fnOOB7t3obFtSzcRC/RkH26O4zpPQd5zHwjgGQSCYVKLo+S2+IezRTkztIAEUuqInhS27w6
# DATA FN1q8B1mih7w8TO+KAM7G+wnOTgLJtNx+FC2UO4+GE/VwWv9UazP3XIxJ+umfH0nW5BWi1GFqo0o+KlG29nbNxuudJhzPeDKFrpZ
# DATA N8mWmBexT2xi95JiXyiLfr4+WtWPjTLJ9GAyCdo9O66fLJbasv82zXN/baark3lZA3vz/P6487mfq4plwDY07M7hZFt9U3byjRPk
# DATA rTXJlEgtZC/LAaQvMb92seWjP9c9ULRNxi5GY00RjQdSPjSMtcNs8XiSTbvW06+9/vP3PnjnnWNLjp6kWdKyJ9PyquriegMCDjtq
# DATA BoCRaFtVY54UoefWM+zC7fEee/Xv8i+q6OQ2nOV7GKjfaQ6QV0Y3pUnvvbAqxqpn2IRf+gTdBltMPcj/4NFERSLTYfO5je10MoP7
# DATA Cio+OU++8QRDWbOPgeH0Xud/IMRqAvqJGvGvv/aqx9POhNGgqqu1HdYF730M2oHH6B4Pu5eG8FK2PRqfghEZNXOGyH127r+OWdjW
# DATA ezH2cac1sm186C2+3o3Gg7CzhTKiivbwIcyBh2S/7XpbDx+ixB4+3JJIS/FdUVfiGKfYB+FFuP028/+V6iX6dc7/Vyz6vvP/XcZ/
# DATA P/nR9Wkyvt6KhtfJdPBGh5NePCy/9OMf/5iFO4RXi8UXWRjDGgNWfLFcEY9CDb3VG7juaTPK49lWv0/dwhqvIJYpahX9DXua9Ode
# DATA kMA3qL9G0AcbW07A0/sTZQXRfO1NJ1HffOM5hPmW9Fd7ISk/jEMyGNv+yHn/5KQ3FhieuUDtLeO85NhPx32KvHSiOgl0jeeB1Mfw
# DATA OoonE/mpZLuMnulAqkYIyu/bdl8H65qmP17rkIvIFAwb7VhRGYefhmopEHkjE9CEy02/94PR3jjohD+H8IF+8WJczBBF2SQjFzaU
# DATA bdM0KUk9R9LTLkmIvk09yjI+KFL9nAz+luOGJzx8h+W84UkoNohu8YaqrR0dnkwyRuw2VR4AbPjZlZmMvGOCgzETPZfioPVMV34q
# DATA RMnD5HCA/TLbll3Jydya/Z+zb7zZH2ZPZn+ZfXv01dE/z35Ln7+Z/dk7+jv68MfZn7yjf5h9c/QlXfuDd/TV7NvZn+mWH2Z/otvx
# DATA w1ez746+Pvqv9BM//Sd8veFhHgHLXmKghkcVHTn3WBjAqN+WL4myAXk++zC2LT9eOt3V/pLuKp9ISKaH5HNnOhgl+rdwiHXOh0HS
# DATA jiKxT7DlDGPtbklP1sQn08nx5JjVndSEd/AI3cfIzHIL6TSXTAuK/W4mRUvsh7kpJl5CU0tEK1vgWJo/wAxyl2ePq6aeCKndoxqw
# DATA rSahiOYw3t6RarGzep6KXFz6c7c/hRLNwmuwTXn+LeldMZYXGESmRauknG2fD93DGfojMi5ohpZNiZnyP+x2rBl9Jj/VtP7ea/a0
# DATA /rW3771+58H79/42G+WFaXYmHfbbss8ttcHVs4yJX/LswjOSWLS8AlfghDNlZ6HspkNug/yjauCytqwcVMYtDu+UUmSDC6q8wuG9
# DATA /cqN1Hn2SeZb/pPPi7ma/4X1+84rHxd2rqkLn3xeytXKmAfZr7a6hf8++46a//+gRv4rdBC/pxb/Z+oCvvdm/849wewv1CX8QD/+
# DATA QDeiN3iSo2t05Uu69sSbfYs7vqbP3xo3NneF4ijsQw5lW2cCDVRmR+RDDB+69cJlZmWlmtLN+S5VwB9tYcdocuP6dfQ9Kl9NAGjq
# DATA 14NRdJ3etfXJ8nwuVosL2fC/zn6Pro96uSfo/KhDlORRSilPuMuk9H+L39Ah/iNnxp+RX/R19v3se+oSvzG+bpqmsh844y3N/f/s
# DATA vXtzW8eVL3r+5qfYdnJnAxIAPvUwFNihJNrmWA9ekrInQzEokNgkEYMAgg1I4tCYcuLJJOfGlVSmUrduTdXMnNS9H0BRoonixM5X
# DATA sL7C+SS316O7Vz82ACp25tw7k3PGIvbu3c/Vq1evx2+ljj57OflWg3XQWLwMv1dmrQ/05gWszgtoGNp/Bt18Om/3LYuns+Dlz1/+
# DATA ENi6WTzWEQgNNmpfSIONHZX6vRFi9OC/weVcjZNeMBE4Fh+zht7ucarcu17fl9Xp2TqjC7zU1caW8pUX8vfiaq+xfvwtuffdxf3L
# DATA 5ZLajIt279Waf19VTy+VF99KWdkbqMepQnDj6wGo0zEqk9Xsnqc1uNjXaumEPIDtK/xkb2VfU5KatfKMofvjrTtbm4gHIz+qlnYS
# DATA /A4288tffPnHiuUAerfjzn+qCj+FilQxxRm+fAY8gPmDqlzP9R9efqoo7AsgT6Bc9fvnYlYJyDC2k2msy/uwk/W45RTCl50eE+r0
# DATA SZixF3BC/qC2llryBAf1OxZ2VI9ffqqkHNljVkSxoQGQDSW3o7cxNkfDuhinu9DWN8s6fbg8FOC6pAKcwYmxNPxCe5YqApsRCZNX
# DATA AL4yDBZoWZElPEfzhyqG/zYaIYc+0i+5cB4eSr+iYbz8JLJqn7/8RM0JkjEcS79F2vqU9m38/MLT6YbzTpGxmrDnNJFQdUCyLz9N
# DATA qAQ8NJTAy43djq22uqWWRv0Ps567vsUGbMUuHtam/1ZcQVbpi/TU80+As6uRrW9tVu1mnIMgeESldH1rq7l1f3u3sbq0vPSwt71x
# DATA 9976B+vvbzS31u9t3Gk+2L7T4DQ2KB0/bj3K6quA+9BLnV2Y2i9VZ5q799/buIfGChwEieKb93Y3tu+t32n+9Qe7zZ2NW9sbu1iE
# DATA 7781LNo8yZ6UVkF6d+t/2NvdfrCz29zavv8332ksP+zdXd/+25vr95p3Nt5Zv/Wd5p3Ne+81N+6t37yzcbuBWLNoqKHVgpurL4XF
# DATA Vgh19axBhvsNQ9tqAQ0Pb1AZslShfl29cmX1SrBE/0a80zIbIs2XPyUKUxSs6oKX9L27KLYB3XtyCEZ13jyjYIlwzxATCIsrU6RB
# DATA RVFwIKoug5DwmSKcz1W/nwPP+ePLn7MwyG+eal1LRPDj/goTX8la6OuuqHE+CY3lpvA0FwFcjb19Rz4H03fc7I0m7EMDTzfNkG27
# DATA t6e+2kcwO/yukOVrt9YmG9tKwrY2yLJhru44j7LhsKPu9GlqdSGEIomqD2257YNnceeQAgsQv8L4zGoemhxk4EBMWhAUUkAd3PBn
# DATA DZxew5m7R+3cBSuaEUipAjiR1Tepe+PhfqN2zfx4LSwbnFy/QyarziVFOYrnPCeS/8WXv0TOCo+A1wIr/i2oItRWUAIIVFrVpV/+
# DATA zGHVznGMi0B9wKc8f3k4DzzinWwEJvQ8Mhk50RJTIm8mXWF4LicoNH6Ocs3voXMgPXiHyuc8IPhH/WY/ABAzYR+pDa/kC3XAwUeq
# DATA OjitYMKe2yWJzzu7dRT3bZ6Z56PgM9WXn9G5wZ0IhkUnsL8ALIrrTpSBcpaDi1oPNF4dQN01BRUfCy7xhqgbRqNYivONvfT2+u76
# DATA zfWdDTiN0v1yTX8rjTKl97Iz1NlVkkD76LVnrKu84vpV9KBVawVk+gdcOWDdyAyfkwACMho8tLI0LaiSLBXr/F3idNzKVtwP/ae5
# DATA LpuLB94iBYMEXgLrjzzF2abwxPhd4Yp4uwAfcxX0BAJxMrkbtsmdRJXr5DghoJ3zvBrI5mSN0trYDJa2rLite2p4YvvCWEihpKRp
# DATA tOzDqEqi/Px7tlzrEJJnYGDF6S3cMYVDQuNht4PwP2r28U+9NBSABU+ww7r31LN1+kgfTGVPjYmfkRpzEmsMjJugiiv504Y+XWm5
# DATA 1qUrNtz/dH/cQ4vtENRvcrgQ/cM0AboqMRz1HAeTbm6tUwVwEX2n2z9odTe3Hl3VD71eq8EZGlaf6xlj6d481l0KJ54pHKDKOaCX
# DATA lYyQlKBcxunQ5CUVy3iBgSK1cU8J3aVLuiKyDYCPFxxpvH9QYYzFJe/imlCRUKwMsrs4flghk/wBKcbUPeEzVJq/iB4P+IJOgRta
# DATA jnqGLPZTvN5JDpGQfuK50KqJA8HZ9npGYocEz8Crn9DQQTUVvwD5teh0KOBu4hzQ3ZKclrv9yozW7awqRwXMtD2Hu6A4uGrJl7+k
# DATA k/cZdv0n+OL3PNbf8ar+HlcC7y+34IZhxnVvY/eD+9vvefJSbIp1uo4+j5d/5+hcWeLiZfCdJcHxkETopjzxPMGeheIcj6ugJSuz
# DATA hAYTiMgqB1+QgF74EfrH1hcCr6HzicO9jVYwImqHXq1YmlhfyAd47f8pwXs4XU+fG0OudP10VDbmFoWS1Md4532RvLfxncb763ce
# DATA bGg9iXrgeergTcDkv5aXAtJXQgw95teFi0HU2UjVMGUY0Z5/jka236Kw9QVpJX6AF3VxuWLdLGlz4OL1+3SOSwm6uurRELtz3Mbc
# DATA +4rt6dQJ9q6p6s//g699qC2lqRXrhU+9Aaivf2Qu3tqjXvVMGk51TIU1qC5M9Yt2vLf58u26toubLAi5MI2/Qxb3Y60jCvgY8WMY
# DATA 0xc0dDWon0dutXbbgqWsmZ+0Vq5claNpd44hmrGhPQRqXKRsvWyFXRgtYenwIG4HhE12eDLufQibDMXobuv0oN2qa4se5mIQcQfl
# DATA SnKQ+vp06lGNYpRLWJ8zLn5/kj2hv4ythiJRmzAQdaRaz12+vPf7o9Crl61mXUpWQixvQHIr6mzBqRlGAvZgPKMHYLKGD9RPOMEG
# DATA 1pK48+66mrmdB3d3LNcFLePAsXLPESFCGjSquWw7g92cSwGCRGON5Gg9QUJ/RnuUCEptBHNYkykWhrsoxwHREORD7JBP+XKaJOll
# DATA 6uFldPj3eqnX5BGiETRpaey8V+gU6YGxO6XouNnLhA7iWpAy94th/zGKgkHfpRdDmdQm6Agtpe5CU4lah1b1CH1fy0lS8lanDO57
# DATA /cfFhhJtBkAxHrodlWgKV04zqS+EDIPHBauNX/4ITpBPFNf6o2C3mJSxgTO4GLNDoBU4Ror6BZO1ehowCyBwbeeIjuWf/V6yhEa9
# DATA BEX/NCosUq+I0eE0ooCtx6a5AoNeqfPeeovXKA67Bm4X7CU8yvyH2tU7N09YtnEKGmnFkCyqnYhqpdRB/cAuploBhi4f2sjadSpB
# DATA 5wNQafk7+kHvwx5E6xvYV/4i9YKLeNzfavgkJsgLVe16MdwVgEd6Begs95UmOGn6pKP9Fc5jOT49ODKO0YdP8G4ohlI8/HsIdwKv
# DATA uAM0D6m73Pp8SHVy+CrkjhiWOsQwO8i9Aa0B42mwoj29vIgwl+6Xy/EqxXA9Cinb+1r0SzwKtKIAerAnQ0Z42oDOjjqqZ0N04eWq
# DATA 9yn6E1pFtq/dNWzwHHeJx8DdclbCfFNElVO+FSyx1zkikUBMxDxf+rMBOo49ziKSkiEO09LgJYQa2aOkIzR6Ko9jyNrpvsNd9QdE
# DATA R0AcqAra7lP+QF+GcIeNcbxIAtUhf+DR7nwb6v/hA5VZ8j8ozvUbJRSrq/LLf7RcjFSVipnjXVlJZ+o6CqJpwMeRBxoOSaKze8Ua
# DATA OKegawJhbo8HpRtEJll66yDvdyGfmpgg/tLUuwgPFuY6JJRE3u8+wkxBeXOYdVujzqOsOerLOCkQBJyyaFINQ60ckb5qpJUp8vxP
# DATA WSC2DoAkxD8DCyvOLCoywHqPl/EvfwPnDt1anuJ8PxNmRD1YvWmQWYXH4ewO49H1c1W3uq3jHf8HwE6LO+yK6e5cLTAF9LLxaNgC
# DATA IAmiBK2RUHKtwZIBFCGYf2ubATTB4x6E+FIepW7rLBvmCWRyTVpHI8Ax7/cwgSz6id5gsBYKQie0FdOQsdTEHGwsf9Mnpv6udtY6
# DATA 7cqj1L6g5xQWUi38rvC9er0fErFF1llMjF7d3wiFSxzxPY3qV7k1d1+KhbDXQEFZqEvEFZpRe+AhyKuPoSCqo174tuJP1934bRyX
# DATA vY/ChjtPNXpSWk/OJ1YTom0O93emmRzcXqB3qj+z/LpQsn2KEu0L3J0g1Ro3d63zQ2kDtsmP2FHkj6BmeGaMPGygeFbAb8nSRtf3
# DATA 36LOjdSWyIufO4oI1xPGLlbMLsqgRXrnBfdIlsriVxRxeFK5aSfngnNz4PMtdoRjJ5NvJIxqS7hMDDTU6VXR2dVML2N7qfv8IwJR
# DATA 6nfbBrUJyWnBP1NnOWFHLykg1KPa4R9Aofzyh7oD1eBuSdH3Wp7QrbILtd2/PKNYSE9eRNzcS82cgz3Nck4eFbXmlAJZE2RD25jr
# DATA FWFRB4w8gv4Rq6vzz4Zz7BTPhVY1CF6qZSKvB7Zp40VfyH5IcoLHUmyySkJHuRZKWvU5ohM1GRtxG/1NEMbCEfOKlaUzHDUKp8x4
# DATA KWskarO33Jb9QejyUWlGvoxfe3UJvKlQS/TGn6+LXILDQc5x83XX0vQctRuYf0mdDYjjnZV0kIYI5OxarAE2IRn1sV47UP3DdUha
# DATA m87xBDtiYa6SNAFMQat3JjgpUKxAJ/VLNeJfo+mDjEZPtZtqEopPz0JtlE4I6hKv2dxzXAIw6pOstJpcIIC/8CYgd4f9Nko67us4
# DATA 8dgyOFN6a4ddjipTtuzwxTVYd5iCJXWsD36SEdA2wWiPT6VOSM4kslbRNdcYrwvOYp3z95h9fgDgsKVm7kSJmrYe2clh57SFPtTF
# DATA ApboHhf3boi6ErYkTqffV5h1wDZs9ZIxK2f0cYtM1/US0Axd9ply9/jL7cZH0WakZ3JwxRFTQHZu5BL/Y+9erzkyclz3/FBED4kd
# DATA YgAAVtH/zm2IdNO2fa0Fv3f/9kZzZ3d9d8PEw2xu7OCOZSaK8EBwwnJn7LhQyV7EXGcsD+VtclMBp1ZLHHA+bQ5FenDs08ZG5Zsv
# DATA RZwYh8ucdnIAq3ajwkjVl8cNjPy9uZB4fINjlWAiPXsM90qDwphoPGkHCaeO1PrRwTdwBv4qWepfu3bN3ojNLMsA8e2MUCQYOTh7
# DATA 1OmP82Tz7vo7G5VknFNiBPAHfJyJdNG9Eev+1GYZABqmqJGQ7pLvj/ujVvI9RRJwsONCPsa48GGmpnacYfR5B1GLIHtXm2+xGJYx
# DATA Hthwcw5GJBZQ8XYeuhPuu3tU38/cklI76E4m3qTnvwHqgxS/UovJPStaICxXCe5sxoe22+o1CVgS9MpNluZLNLQKzTLE/B+edDAN
# DATA vHDlZMwRZgjtBpC0VhzwD6GibFKV+EKqFej2YHNNaA8qE/KqtiFQgWA1jzuA04Zr+rg1bFt9Ath+i1XCpFbHYBMezrRygeDxT+iC
# DATA IRU+fyDrKEWKPdVG3gSltOfq8vkJecZ4WiL0E7Hq8Z8V+BR6Fl+ebI2E5UDIxZDiFB+mZM/AhPOPABbro4ffjEDDSe95x7mEVIvQ
# DATA rxdf/o6s2KCEUhI1GpI+iUwFX1jg4o0RJLGhPaLAZMz3bpaKHxaOnt+74495qV8uvVV/WKM/y+fLFQr2o6/nGbR2/yRnpB+g+SI+
# DATA VDIzhePTtNW0A3XJLRhr8AX7G7pHRDgp/nevODt+NeV5DYpk5pEz5Tr9RqRvxi5BpzUy4LPHTKJ4rpJ2S+DRoO7xgxKCgjlu6TV1
# DATA JEEc1N7SfnIpWSvv1dc8MQ0qDmYF9gS9mTq+X7FXBFyznyIJ83JzvJEZGeiNfkvaJB44+H5Ms0DeIL09cIp/NxxDkdSPaDM5Xsi/
# DATA ZcX+CwpIJ42vpiyLBZ2720e+4cLqCGx6H7hkGPlGZ9nxi/LzdflFJWjBWpN8OhWFhM8K5h6QPWRO5tTJ2ETqneva2TvzW2FnySk7
# DATA wAYFuzZ3gN+z/hDGVdPphtc+Gv7U1DiFzM3V/9TfuP7M2Um5wCBlX4Ol8Kvy0TFpQcVizN8Wf2vcjmAa9DMzA6JQOCThhxxQaayl
# DATA C/ilON4NFKv9j6hD/AHFZnr8KTDgPDfxhD7notwK0F9M0OFsP3iyQ+IVQBW7m8d5SbZvlsTIaU3JRFTQCGjo3W01qZ2eni1/t8h3
# DATA plL13PSyYJaD+fxXNT80Bcb79Q8YWPjrIJLjC2RJn+B/f/jlM5ZxLjqXgwF6VexRshP2TW80bM/RcS+weTNFOJHsQH9UoSU//m0I
# DATA W1BcIbXxN8Hc/A81pF9jcOXTlz97+d+Zeev50SENUa3bnyiuRVXAUgO4Tv8QKfYTVdPzUIz6zMS8MMBLoyBqjF3st7Y4YFCAy7Kg
# DATA sLqi9c9UFaqd15beuKpn5fCE6AbbIf86srs9RGS1h+i1gnCq++Gs/JMz4gKiiGqzX+DJh86I+ECMoUhvzy4WU5TzRvddeIli70gn
# DATA ri7qurEfhSUgZSRq7lck52OXtBk6y38RUbq+iK3n5XOms48DPWbAurQq0+i2dGYAHjs9d4aPHasEt6M82wAn3y1EkyyXjfUf5TMQ
# DATA xcBpugagRx9mZ3lp7xLXw03sy09q2ZMRqILnsy9rXz6pfvesF+YiDbXXA3ezuY3rcxwcoeo4Hmhneqr13udkGkE3VLL+gUcYKfPr
# DATA EV+3oPPGQ1mzfEj1jhPh2J/TmuIDqZ0bnaqJwm78SzZQKP1Vjp0txtXI9a+1+4JK06capZQwqN1Z1f7KJKdjcVJaTvHApxFbt/u5
# DATA wJ8vYvnBBTVgu4U2XsRqiS7yFBcY01lcJWn1lQ4u1jOGBuuspNXmSE+tOOW7u48aLX+9O8HuACVDQVCL9QEvmi/H4+zr2heKf7Ar
# DATA JmDP1dpZNoA/WFElPAWtQAUne1rRXJ6jxUE7/FojeFjkilPgH/Bz7ST/OZrV4HBHZIoEYqXUnP0GnHEwXNSGiL/8RB/tEiNBCIMR
# DATA J5i41KY3f0PPyp7d4Ps4dgtaEd9aXDwIinEDUKSo8kdjlig67R1xu4hWsqOjDBWEqvMlrTmcxa7mGZGpeNqYivU98OP3ejwo5xkf
# DATA 1sLVt3eLp0XDRdBqWFvTPRogPXfirMMQJCoUxCA59cJYS5HofZehc3EPEcCZTipCvev0rdWmxmsBRs2MQmlTScBVSEWYxoNNGw28
# DATA ohQy7wtcO1BF8keKSAFis9FOHKnGITcxUA8BIxzuO82wXPqK+lINM0X/HRBAgXi9FeXsGTqilBfj27gYe0v7taFBK8In1WWDX1TX
# DATA ZeRyiLYQDUn9Gh0PCUhc//19hkNvd/CxWlNIBgCY4EpGeYKOcq12G58ogSw76nyYRq2TX/5b4c6Fzf4TRf0gmP4YY7XU+nxGUaBa
# DATA Q5XQDnoBGwW3CAagQTkE0/oYPSh/Ju9Mn4iF4XXY4wmESC78yy9QG/QHpfRg3OlCIg00Igibz+5JJ2cWAjghYELoI1wduDhhcgDj
# DATA 4gGvh4N+l0zccGJqWUHUN4R8qFkP6IOAidkGBXkFeqpHAMHZheAdVWEPEx+Y+DGAK1YHYi0coYT4h3GeX7oUC3j0pS+bgALOUHFd
# DATA qvPlzYASpqDfT7/5TR2bbEhUnjIxrivPD6PtgE4Js5TsYlgx3uT3Y33mVCCqLMFcyXrYyZQ+c+NmUTFOJ4VQh5NYoHsX+27BDagX
# DATA cnLY6TBUXnOuwqM3yhiKJ2rKWoZnhFP4f7ETwqxd4Zwbk+MQuaMuuXlvZ3f93q2N5u53tjZgWYGbqR2CjIxwevsEtn94krXH3WyY
# DATA TnytIf2vdNDvd2eQHnNhkoSd+dT8udFIiqowPKhc0AEx82o+WDcKLalfYhPSLqS2NOGXncOW5wn0CF/hsWuEHBtb+5QMeL9DnLrn
# DATA Six9weHBjvfU9MOXYG1xW1xO0huhbSTUujrBo2QmM860z4rNqMZ/3ViDXRetkB/UReYblCkj3MWj4a45sh0itvozIV/CF462DB7M
# DATA rSqbLXh+ERM8n8cxadDM/BnH6M8Qrqew7lnsfwYjp6vYYbdFdzGnxamsQc2o+U4ydMwTyy9ie+g1BMKJiy3T5+iZc2PRYIYiiiK0
# DATA zVvT7m9gbSLAFTc0gf+Rb8VoHPxcSz1g+SNgvgtSvEf15+401hPkN7HDf+IGUriXY7zlSixTEz8FjK6hHThC816DtOGVROpGG3t4
# DATA mSfVX3nfvLQqxIYsIDJPReRu4YOM8HaArh4YHuWXu1DsgSrFskFhwS1i9IR0YvWdBXX5W77giy0j3Xv3Ttv7meZ3jPq9Pqmav9cm
# DATA 1TXzY1W9uP5G62DfeaL/XiY/OdNYnM0QqsdUmM8wMOJpcrHz4Tmy/6fkGPFjwEPRrgAWT/3TIEJir2ABQBC2w5KhE+fGU6KeLEP0
# DATA jlH/132/UZQlyHOTNU5Mg26mFxPQCU5Q5m/1MWnWUDFlVVmUIQocvOpaz6KjfdUTGhV0i3ctlOI/K+5ZvWM9r6JbYaJ9sWZq8VET
# DATA rqF0DSQK/gyCOgotIQKIFy+aMV986bZJ6I/XJ7v0x9XJ37KD/kMd24zdgkuuBwBukvGE+uxIOKsOy/IDpv2or3iwV8FT+JbiX4Pm
# DATA bUxrAKtsO+5BIrlHugN29AWcKEafgY5gMUNOXZ0H6u78azwe9PGB+4r1rxaTulqVAT4hlFDhCtvug6+MzK2URxTS7sQHAYS5xfl4
# DATA xGlGYg6D4EhoSRJ+ed5OCEyCEZzmXe5Drs3piVcYKfMncN4BK1vhkRvXYocmR+jkrHCgkihJQ9kv+iTwlXaNDWZGDgOASlZie624
# DATA yuzClxEA1nkm6AsKoEGnLhaWPpOa7Slma+mkvneJOma5rpIZLtnBMtdFu1IYfin81oPoI5N9tdiQYOMnQgwg2BFcxYwAHBcbSPsz
# DATA eJYR8nRgF0k285PtHyZVn8G/4bwBz+gcnrIA7C/2DIpbJuEEISJEvQnoPu2MirYkmz+aLsjQ9F38qltinlgLrMOLstAG50jgWkBA
# DATA 9bnjZuOkQ5bqIFozDPKgTglLPz6wln76OT9rmmXef2a4F0HNFVKHg6pj3dJxolyH9Nk29EL/cZmBJ3QdtyUscXksykSb65hXIjZH
# DATA /kGxj6lUYnqjWzhFnva17vW01VMSeDsBtYfIG8dO+9QIuC5CMnP4V7uRS9fwmOQ+p8fghZDJNdXwLyVAQPL2izixCUGbHl0Ew/wv
# DATA uHNZ464By1jodm2x9oDS1FlgaxVMlFzPn6GXLWGokafxFJY5fdZoV5n7CVQQOuMJwSQmvQc5uKXLne9m5h3JjrPtviP46lou4J0O
# DATA QMnoYM+4EHCJ8zV4s+kk1omYjZmWzdERwWf7X5OBIwKYr/gO7qVJjPNpBwCNCZ9B9VkTArmaxJ50IFeJg12AWV0o9N5FGqN/HJix
# DATA noUPhzbMhtDtufgpvBn8qD2Suak3FIDP1dgY0yKIpHDLU5lZEqwuZeXufQuepGX1+YM2g2g6E0KHsxKJ2fQBqHyEIDv0WShBAnTg
# DATA 6+xwEGQ6B+sMEInUjcqVTFw+Ggw6Mtyp21Mvq3Q93i8SrkJCnC909D9r2GgxzVDYKCu3W0gP3Qwsxf3HPUjZ2GsN8pP+KDR+S8zn
# DATA 9FG/Oz7Vx411pxqdDUDFlB50em00l1Gn6zLfIBj6aZ3qiTs0FtpeKXSd+K39FCTCV9LFJa6nbd1lP8YBF8shTdY9EpUaOfpj4rKN
# DATA aBi8d030g9RpePMwGruTy4JLGzTRP1dT7nckhitIv8riyNKYpPRLH4PNMWUB1UFQ2pdymHWzVp5xzur6wkzHSw9c9s1kbSnQNJq7
# DATA dU8R7rBzaBxC1R7uP8ooj6QibFLccxd8N9DpmWfemNjINfxpote4zXJxr3S8GUWYmdgy/tCJLnN1X/DZ5aS0VCknl5LSWlLli596
# DATA Xg4mGm0pJRlcOTOG0w/bDIaQsqdLxQ7GOKZoP5nA02jBdVVysJ1HrWNEJOU6akMB7lxPPeFWYyiDRxMls1Kf10MgZa4s6Kqlhtnr
# DATA uFCImJqW0PrMdV1WdZVVFdXSo+Bx+S188Va9ddq+uvZRa3h6dU09xHPi2ANlsrOjkUcNSL7VF1UE1mrw0l//8YCAiEu2cjcbrn0u
# DATA U/+V0uOTw2Gt07d5pBbJq8v8CmmNj40mA6hbb04jTpmm7UARpaLhE2zMR8JC4uJimG6HLmwLns/MufU4Mz5o+Ed1MOw/OfN+VulS
# DATA P5QOasK9LXR1sx5u5PQ2CajRoonN7VUDDhYYjTqfI0bcAUd4tjuYMlh31HUDDd8uYus0/45gfAQVApZiKymxulzrzTUZGSkKXuG/
# DATA rllMFov0IdaxSrS30ZJeU3BOKYnG6aXTt4ncNPJKTSOGDB3wB91BKbMLTyJvk1YODnr+CZj7kAYkKdnYaf7Nx5MAOsgbpbKTdLop
# DATA 4GjDk9atV2bqaNp83sXfmfb1UW3RP4zELTrASCJW7BWNBCgjFwnlnu4Ab5QIpidmnq0i1/Qk8k5OYRyygY+E4YcMjmH9+p9ULb3y
# DATA LPkZq8QWpSoCr3AHVRj2IpUL7VCSwnw/QH/sWlyXdRkDmLg6BRMT+9CUSo1gYrn5oNPrgT06SlLM2u20OoydD/g5Tq6CQXKc114M
# DATA v0H3bH+e0Zo388XFyjX2Y+FVwcJ4ePhMgx3LN4XQyqXi2F7pHqKflvURyMNQ1xXCDA8qdnrdmX2i5zb0gcYuj/hJqMXDlusRh/W5
# DATA CKaw1XKEii5OSdO3DPXPj7Kak3KOyJeN+LWTMVFoNNvgCd6NZMTjrIC+q631oKUPqfCduF8uS0tSilBjrZE7Qk3rcXInDjzudaSt
# DATA t2XfPTRSny0bCWlKNGXoCHGPOuIJzLwl9QnznKmg7s7KJpGGOstZwqpz1yehUDpHfMVc5BrrgDOxF6JLry/Y+y5uY7kG/eExJiqx
# DATA 9FWjW5gL6jKd1E3dnchFXb8sh27v/ha50PagkM+KRSs7UQTUq7CbvL6UA/NzJqYUDqMSSCGhMJU66CiUEYdBUJ6jS+VTJfeREsIV
# DATA EEvhoCqBZBMKa257rncCxux/hi2iLFUU9Uoz5NGF8TSYpVHhfwOcLl2D7/Oqn7/JYwmDpIatjlqRB9Ts+9QqYimz66uLJyN9tHU2
# DATA e8ja9t/J0bged3V9it/RFKgPK+ychMYl/ZYoxXM30BDG0gBsvIx8G4tBYDLTVbGGmphKaqo1JmYcWfzKTSOwWPZbowsGpiqr1F20
# DATA JZXQeeLgXV8M3rcQU76lwybjWtMoagF7wBNswdeASpB6DhwXQl+gzgVYHlE/C4MX1O2WPPeewMthJqw+uOcEMawvfwaRbDqZvMWY
# DATA pTcChckafJjYitAUPMeS+oUwSaUpHZO7fJ1+mojCCDANBOqtI+UoqR2ZC8a5Oq8OzpKsNex2UMZiXpzTGZ212qK6PqI9DtQdvjVi
# DATA BMeOqrxzmqmvTkE6zk9a7f5jF2+2FsIsuH6ji/+RXqOLM3xGTZ//l3QZnYPmzADYadQuguczuhjzGHVhSSU0CbuQuruhpgOE3brq
# DATA EdhdF94g5qZVD6Ab7LVCbiT2Se731B2s62d4iJGGoy3QH7r9sfUV94iWP6w/IQaMKN5wUHuQSuS0InId6LgUw5QhHoUDcv/d+AmK
# DATA oOovnFxtP6dnF6MKM75XRnphhh4xdLsCQyQxlPBdnALwoA9E1yk2eApnSIgkJIvKx7awrSBW618SOIKPdzgENQMsBhBzNQM0FNcN
# DATA KYrqRKTzhcDEKYZPmQIE4UYAPncH4Mt+9Sg8hCPeRT0hkENPLeHhiYgLu73BhU3FEr35jUXLeM2V7E4rUkoL2AqqKSYr2776iZ9j
# DATA GE3GM+oS7jyN0fRK+UOm5A7xPMq1E98UlnYDwb8ob5w6/36nnv5ex899QTKYB6SJjyxSrpP0w/cY7rWzJxUjCWZoGmwZhOqZsDmx
# DATA bDhvJtcvQQ4c/M8Ux3ALG4Uu3y9e/kTngP01jVU9cNPXogsOGG8iKDk6d0bd7WUl0eko6kmYMoMz1MEkQMlTsqgs9a8uLU0KB+6h
# DATA dqg+aZUoonh7UyJBvSsJeVM0Agf8csSPOJpTo6LTUxWnmpARL7jkRr+hapJOE5pMZ7umHLHrCVc4meZKISXRpj6XLCAdnUsiEyji
# DATA pytxt+GkypjJ87QDV8ysgV6UwhJQt0xBGCnqMUc+sJea+Dn+i0jBiRYr8Ka0svyGYcnqdgbSfJ4Ar0kgvdeZvpUSGnlrCMpGzJlK
# DATA aO5YqagLZr+WbGACMRAW1Gc5gr6jJ1i3zZDWAwDswEZYokCP7lEtDrMeyluzvNvlXojLoYyg/ZXcuPzbli+rasT/clAihPqf3z/f
# DATA yFJfmX9S3OtfhBhz+q8N/EdRm5M23Ul8JXdYvFp33wlGAEoxfQ/vjTwQISG2SJgC1GgQjIE7LFJptTs53n5LAtte6DYNQ2FMey3t
# DATA AjFLNHtjL4ibF0RMV8SGwPLkbBOCUfl7bqAXsjwYnkSNsnKFywRH/D+HGcIR4tTzQudQMZ5/9Mh3ILW9MCh1Kv7QJrYvkpd/ZrQu
# DATA 2NUm7KUS/+AToD/8kECrXWXh/OaTGlcBGj6L4BTVCHJJRx1oOsA9SBfTAl9+kfU+wZkjWKUXhUm+CiWmatUecwUIqPBg35i5+QHL
# DATA pXPOCx0GTTozfWirit8wbK2SnozFZCCm0M80jtzXUVnSYwFETYErZV/RNz1ZuTPFCM3rgM0+T4QKcPYUR1QphKsRh+SdL5czj7cA
# DATA LkNvRfNaouPGdUpaERQOVlYNKSdsXTcC+VxCG8Ol82Pczz8VgTOcAMLThqJu0ukxtdB8b+M7kW3wf8cbfk6qZshtS02qa6Ssx9EM
# DATA nCNU0GmLYQGkGCS4diAHMmWSfzLx0LpmKx5MgOemzJi3jitAPTFOd/YySG7J9PdeutlWQphbsXP/rqstQ3Xso9Q/GrYEUsDe/mRK
# DATA 9uu6e8bDzb6z1R9S2M1A/WEBmND9fev+NkJEr6j/pa6fK1bAJ6HqQi9X++zUOEvFj0R2ZHVcpCouuAEhjKSp8USMApRIcfPPOj8Z
# DATA lP1Cp6DwN2F0lGJ/Ew+JPYyXmgvSsBA8nZlR6l06SBw2PowxqKuYNwxfi8H7EH6elw7nm8ny7Imru8yvHAf5Qn8M1w9jUgzMNhWO
# DATA rRRjpwTvFZAbPA7E5dIUB9DyqwJvebw4AmIY9i72xTRUw8Bd6VWRKqM4aF8TTuV/lP/vq8KOmkwtroAb5twmfexn4GFgzIS/+PKX
# DATA lYQx1qJqTwfe6WuADmTfZdzortNWEf6evXL1jWdlwf4qYe1z4vUJF3Djul51ytvH4ktxV1XfG35X2CeEAHTZ43SsP7fsQgGpaDGe
# DATA MPlsV+qvsBlnAppeYPvHD3+C+Z5K6dZvZYqs6igihv2REoTIb1FtsrquYk/9oIBl9QeZXIVkhhcMfsEfTIrr3hPCCPJIuIyDsMKf
# DATA Fgss5Zj+JsSzjmyWKDjmzMjlPbR910R4TCMF1gdOMg3QI9gxFZTcjzYoEZsitYM6yywEXtXIBn+EO3pETDbe6f0LDFDb72Dh9IDI
# DATA LYPXuWK9NEx/9OmsV5wlIVVxTHGF5lv+8oJzf37pknpUSS5dMjVMwpTqFWc7Ogha6uuS6uugi37+J+oIIZED/moCvbmiam6lVF0W
# DATA bMN92Fkl/URbP/P8MSUcJ/S9vEbYZSfZk9LqSnnBJEVAuSuG1+d9oUh86/7O7jvbGzvNrfWdnQ/ub99GzT815EVPiMIPdja2MYhC
# DATA nJbm5e2b7iu/Fg9c8Eics/XFRf2jfq67Mfm25d7tg/qVtdWVxeLa396+f2+3uXHvdvP2/bvrmxC+n56MRoNc1Q2kZlck3Vq/t3HH
# DATA FjNv/Cp3Htxsbj24eWfzli3sSFjjYTcvOatqVx621t71Otyy3v1g87bq2frNOxuqdxtvrz+4A0ujxI9xFg7k7sbu9uYtO9et9mkH
# DATA nUz0C1ix6MqurJWD2j7YuPnu/fvvMUE0391Yv43VRumCNfVqo0LkIhOzEaHdLUoEF0rPg9ZolA17GID3XZj4YVZDeOoMdn4Zo+Ya
# DATA tUvfTF2BTueN5M8r2AuwRtbuemyUuwefjA9seU7s16wnAYPRlR11W8d5A6ucktgW67/cQIBVVUPIri7jK8kc4BNmBogAAbyAJhgj
# DATA Pg8y7ZlHP/RtmV+5AZCYGEnDv/q5kuD36+nD4cMe4L6+fiF/PwQsNQqPG+Dew2miWClqT1jOLiUh2QGoHf4gGyOLdI5NZ9A6A4u2
# DATA GhyYIWrwN1i18uzqWu3g6hpb2fS0aDwoijRyPKgjWeG4bjxpPyy78Dn8bu9DFhjYQ6t1KxuOtrJT2DnfezzaGh8ovv0eQ9WrnojX
# DATA 8FO9gV8+ki65w74P605esI7RoWRfVJLdswH9GayKnNjfgsqPHSARvFjnXnyKmQVIJWiR5Z4ClAxAxv4APY1/+OULVFaT3hYhnF7E
# DATA E54yZR69bgSbxjnR2+Rhz3aokZ4zoqui6dcVDe9s3Hl7Z3dj/U7z3d3drR38Ui3pG2trq0zhj1udEQGdIHst6ci2zmnWH48aK0s2
# DATA ElkEGGCIvGIWdxG0hC64am3bra6SM4Vmyd0hrGfSH5OySegAZzSQdY/ASVBf3b3C+i3Wil/EBh/pWqxYxB1NQKuER7wY2W18YlA5
# DATA FF12jkDEyKZkIkPMAFUyXwRr4eGJqqA2UPRrtHe2lgApAzbNUvItp4zng/CtRrK8urx0bSXKYH6N3hLgHvEULrVuBp8opT5NcKaq
# DATA Fh/IRPJRbvKG0xtr3WYlXdY6YpavswtX4X83N97ZvJfc2tje3Xx789b67gY+rV16C/9VskDwLhVJw1V1Ow7zhWaCAf8qHE4wGL6L
# DATA CzOAVlQ/Gej7jZf+PM+7ta2Nu00YdnPUV2LBNv5dgk4o0aFcruks6Hai8OCDLyl7eZPhO5r8snTYQvMg3HDEdJadGmqMK4SHYfIR
# DATA 1ff+xvbm299p/s2VpTeUeKGmTNH2rXeVxON8qeSQzun4VOQYhm937+xwnAD8+Wi5ucIu8K22ojkgYmANtdO+mmJw6iuBDMDcgmxp
# DATA J2AjCgp9y1QhQGICyLjO6CTJQW040pOietsD3wF1wymlyyvXakvq/y2n5iS2rEqNp7QC8fZPSrXlimmu6ncFMgC3cnUWPI7kO4cO
# DATA 6Al6PGwNmtSbkipN+sZs2NTbv2GEQ6hPMd7xsOiiokjSpxgqDgxskGVDJJaDTq81VGvZH57yQWqoBvwQNPnVC6+FFr2fwCM/Bsc/
# DATA B8YLDKcQ5vJjnXdFInKqBa/Shkdc/h+k5YJbF3U9z4Dhd0tH6Tsbu4qFwT5aXK4tg0DzrpqaenKuZ2gCz26Zpawnh13wgwDJR/0f
# DATA JKZDcaJcLpq9laUlYGMdVGpR84p9PipdWV7RCsjy3vI+0Nna0lLxDAkuLk/++zt87EsRYBM8oXwZQF/hLBEDeeXdLBuUanx7o2Vw
# DATA 2YrM0Mxr8DGCZ/8hEbCen1O2z5ef3tDaQopJ+lQnkMY1rUTZMmaE/3fKlgNGYBReq6RD1W4K+IsT/JXsHSrvgNOEOjjZPeES0Dqf
# DATA p83R4YCocb77LZzjurp4mgVVIeDppJRyAQCQkiXc1kvqtohygv6+PAGedONhTxTdq9f3C8ulkYM70pzhI/Xz2OlvasPByIkghUrq
# DATA XBeO0jQlzpCcny+IVsa9zpP64qPWcFHt+0VjHVgcjnuLuBA1YC7QVoK67CboKvqH/e6NhXPV1kRrOBTLwQm3u+kG2Z7yblPKF5Gm
# DATA Rl1PpIh+2YRbUcHXg2HnkXrtfqs7mid4RtRW+N9VKgKS5ErS791YEEPAq2me9I+ObrBlSRHG4jgfLiqOOMxoRhZPRqddet8aj/ro
# DATA i2g/yWAvNhG+c21pLVlU/6mJD9ptdfNttdU6/E31FokFVRDjq/fpNq9IMe91jtSVpPu4dZYHX20DDM0wG1a3+upycQbXks7hiP0j
# DATA q49Psl71cNjPc37iVNPtkxYp+e7fJ4tPYALAB2lRUwSeu90OhECq86l50G+fkWi2dMO8Px4ODpskK9GJlqwuLeXee+C5094Da8K/
# DATA 6ouL0+gPu4j0RxVMJu4w1CgePqyV3nrtcdbtVhEtY7GsRqOO1d4ZeI/fCD6BwcKRTr4eyTfHww7+ZzFpqIXC8ur/q82ieBHpbDa3
# DATA 3r/avLex+8H97ffUFrUQIs3O4NHVZgaqoTyVhW/dv/f25jugF8O207aiTrSZpwfDTptARbJe66CbQRVr6gWGBDpPIXkk8LOKrKLZ
# DATA HyB4/7m0XPayEWj0a1R37VhtFbXi6MSqK0p7rVE64apM3PK5aw6EslUejfpkGT5wAftxvMyWtdncze5O/W9XtLuB9BqbwzDOQxF2
# DATA aokXp9+6acP9XO5cKIDBoONuc+vR1TrlhiAvLX0VfkFJ3jDzHmNQM3yqcRYhu5lnwVY9iJAJ2M+5I8LlH5yRyYFLv9wLv9334u37
# DATA A23s1t/TdVJSRCR3VilWGgiPSZBg5/kH2tGc8pI8TYC2xeSR/5vy7VX7LdBypOgTUKSpy3I5fIfp6/BdrElvfLOt3ZK8afDLaaxi
# DATA nu/AQWDmNqvQNqO64a8/o3YzhYoR598fZxBKQcbjsV46/DM6M9rZETP+ObOkIfa5wOUkbYKKMSRCAtufXSzqqcV77AViGdOMV3n/
# DATA vNBRE4ErmjE/S1G/ICDnuYkwuEgGWZOdpQjdF3bN1+FCMRuIwmmVSQEpy3e/QIsastgimz9NvqwjwTQ3zyEbJV2mQIyn8OdPtV+A
# DATA kOIhELvAa47dfJ7rfKRfvPwRx89jhP0sD4DWaNQCg7gPVWb4erkg+Z/+MGrhFLWSOReBB4QZVxdw2KP5SsBK2ZpUVZPiVlI+kVJq
# DATA azIlV6/teWGq3tknEro4xvKkWR9kd+qiJJKf5YejECeOHwdHSMTyTCULzcy2AUzEiEE2YR5GDcnLpQMvAFDEe/EIij4eIvt+iH66
# DATA D2u1yw9r7U5uT5lKgmYeUrgONYQncMmlNHbJDi1L3B1tWipP2160g3glGMDdjD50jsE0F37eNONKowOaJWB7sJVMf7UwIMg6tIaJ
# DATA 2YQtAN7aAeeO6x6CLRsKIecTjJjW/cgFagsuO7+J+V101I1kBH5aziGon6tFXAq/0sds0dfHj5vTKwj3pC4P4fwjJHtT+beSpUji
# DATA M78P9sOgd6qC+MxeYK//3van0IVYH6cx2YimZ89OLLgagL5xuWJqnvKZnFHxpT/UsAZNkORHY9ZpCllaRhqdM30uOJcA/Ym9AwTt
# DATA x2RqjEDUw6onS0qWkgNVTyYLjk9HRKhnPxDdzqxUuYGR1+xY8IWKCFMLEbqNNxalKJKkIFedIqunGJ2J1r3nqMD7nGiI0j7qNNXP
# DATA 2f4XsqxY3mpzTsN06o4tFJ05sdULB13xboPBLbosLG/TL1rkLAZzpo4QZ7ri35UKhBCW9pDpCt/dUHyskTuCc1qYUU9bY15bp+O2
# DATA A5rO6GJc97ILkiOdJzI5/kLhlR1wqbud45ORvhpU+LhqgnqrwbE84MO4qJ4vqsoX4btF6AH4lbVb2Wmf8jvowtnocJGuLov0luPC
# DATA eSqgA/3xaDAelVrD4zF4PMk4lsCkwv6T5E3MP2rDcc9+DfgMAzXKrEn1orKXnCz0n2xhWb5SLtaci+p3qfzGkwEkPJwhm9ldBarv
# DATA T12JmTYaXJFMd8Ga5iJ88JhwpcCM8DW2p3G9uc181FbjrIGicFAqL5gFIhoo4T37qAUBHiBFBXmnBKkki4kprf5WxX3Z14UsmjLG
# DATA eIAAtYVDsw2p+2eNvWLCMZrIajLduqNkeTIcaOqIj1pU5PB63S7wiLTVJdwcPnbKUY1SRCLE7DU/IkPJl89v6JGR1Oek/7FX2cet
# DATA YZv0Q9xj3bp9pze8WlD0vBNuL7zf9tLOAL6pfg//i3oJLI6uzCf9x3I4GjLB1LeHf+FE0F/A+eglojyPtTdDOwOUe+Bc4iGmblDV
# DATA jwFHJWcHB/PLCYOjSgvVc3LyioiFB0FVCYWA13ERZGGWtkHv9nAY+z4RFyfHqtW/XQU49+UrgMhv6nv1i93vEzybf4iGsn+gDNnR
# DATA gWlNwZykXNShAkoNO6GmfUo3xJprKwtlvC+lw5aamTeINARNk8KNrmjhGFqHwKeb6lsawEpaPKPb61VMA/Xxy58gaNkPfQVHLyNt
# DATA H94WayEvMY01VmT26tt4nIk+z7dpESdQDauSsKsCToPahnQ8pgKdAPZjFezmLZBf0/Pz2g5anWrsyzCZAJhBaeV6BQTUpXLgWekH
# DATA /MhGOLIiaE9t+eGI6q0kq6twEZdMTKQi0PT+3UdvlR62L5cf1uQ/qjbmMDzgEB6X6gKAbjcBBT6vHSuiGYC0BOZvnquiVa5iOjzS
# DATA HfrLy+u0Aaa4LFm5fhlMyjoWfqW2ulpbvmyV80J2iZ1L9NplpPITcbS4Gd5J6CGN4ODqCHZgTtpu1JIXky9333wU7Mgbyb31Xaa5
# DATA 32C66qe4OUWiai2SodA1hTwjnT1Sws5jdaxUNTw98ejeEQ8hvm+Lh6M/TLi+QNv4Oz0E9dBLIP/coC9eaNOxXT8aKD9FWW2+hXPO
# DATA HJZ2A7FMDX9288hevQc27QlAaKJWC7x2chEzz1pobCBq84kd1dHWO70cXGhSgqxVR7SMRDOxo65mvwCsuch4xLbmOQxHt8lwNMNc
# DATA tIG3P6AI1+Iz21hkvvTtTGHRzakGoYsASPOPV6hGLxNWU0Bj/182KE2RZApNAo6JB+4qnyP6I/CqP3LxF3Bim2jCV8CFu5E41Xtp
# DATA iFFhqlF7CWdT52GFmfQTYsAURx2G41m5YZrRkMIXcyWWj0d9mD06Y/tHR2mBoRlZIUh8f0RPEXWE9vQsqK/QMxu54Scgh4B39g8l
# DATA ZOZvITAz5mjtRUHHsNHYf9dJjFdJLk3PHQDpqW3uBBwzHA4wwHp485rPJYBdG3yIwagzf0RjEf/uFfpBSoJ4dVpNcEuCtEZ87Ywa
# DATA wfjdV5L3sjPyvgP3SvT9caK67ST20pibf9hkCUwYGVXpWmAyajH8hFH47N36J4rIfo1mBjOTN5JioMb4jiJgKiefuBKHcnLC/Vr6
# DATA mEq8zt6oxM2B0J6sq/1Tn47mQQZmzy758qc1tUnJR/kMlSGqiwEVxX1SiKUcKfZ2UorhJBlTugGKMF63qXH+baSrS0tLZHZ/ctYw
# DATA geMYzkDOiVjaj9QrgJnwHqM/pGphGVvAvaBYfxMDuBq897Al+5R2AqWNBd9EhMATgQvyHVW/traqn3Z6B/1xr80vrsMbmQVO1mn5
# DATA paxbhmDEY4mAEJ/xErOjv2WjrgM8hhWl5YVZIcRuv7xAEKM4FisSdOyXxIt92zmg1EY88y3e+G8xIQBnZv5Kumu7ZuIv99DRNAY9
# DATA zvFe/pJGFjPEeQaMcmqCQMpXo7A8/8Ye3D9N1rc2K876vIB4L8LpeZr8zbB1ZkORPmdocjRT/JgCkQTYzqzJoUUqnCw3BkfGvc2O
# DATA uMFhHZlxJQW+t3yvsRCe4npmTu4/YFrupyG1JCYQqJZ8+U8+5LXjAsPe1DC7hoRqAnPd3fKRZGs+LpNGwMVWAe9eya7N9dt3N++5
# DATA 0XfzCScWRTcip1iIsiDBQZCXvQj1rDh8sds/Pqar1blwsYRrFgFZgWg20AhE50oUelIFb1YotLqEQXjwCIuqR1dSdhUF9UZfJ5zD
# DATA BIbwetzrgpCbj/qDQYZ5abl5SABDfwVxsIWelhrlknFB2hLQaRJUM+52Tjvs99nrc3/P07x/BD1bXlq7fuXaVdWhE3WDtg8mk8l8
# DATA OF1KTNI+GzR0PswafKRlvUeEAIi4Z3ZJFxOIiHiUlvejaipYrryxd5QKN3YOBqzjgRj/jJMCN/YYA6VKoS3kIQw+wRYahbAV8/qi
# DATA WuVFNYpFflBQczsDHIu82e81JHRH+4AdantthCjA5H6cC+hEbdDRyVk6cVA9CJJl9keTaDfoNebmVf0YKQoDDKz01t3b1Z13N+7c
# DATA QV3eeNhNqkf5Djqp1xcXwX25C7IFTN3yItWByKeo2lRzgi67S6i3YEMYEnVOgCSjIWUZvkrn73DUHGTDTr9NeyGX8CQhTwmwQSDS
# DATA daDetQlBIjUMRKjS261RCwJx46RlwvDry9dr19JXJjIyUJ+copt6I72yvHJ6QLVpoAU1x7t/C8N8sHsL1tHSl+6hdT4XGDxTmptn
# DATA AQfHzU4OusOzpPog+eY3zx00g0lSbTsPb9+cBIu5OmstV5YmUoxVNFkw17RjeOPU36gt19aqre6g08u+TWFe9StXr628kV29ftBu
# DATA t5ZX3zg8aK8eXVVvVq9fvb7aPly9srK6unLl6PDKteXlrLXcWr32xhur14+WD1avXX9j9QhEz3n3bdHEslJZfI+qcdZhq20Hf9Ev
# DATA AqQBDTEFUtNTxctPs1NFM9UBBkbQu0xtyZHRhUOsAfULfntd438w3MAvrnYLHhjXrl2jV8Dd4K+lwgEVk4kFeKoedhFuqJrP0Z8B
# DATA HDZ/HpUIHDjBAlUpNaUOi0OmqDdIlPnhv47iMLyteA6I8j0JcMVAFsVfYsSWDtX2XwQ+NJFPG1qkAP+O4DUAO11fqiTqYjMpxNXS
# DATA sqEUdsnGRz58n7H4ZKLuY6IuPjTyHQXWO/LXC5IV0yjqUr4ncaYCn+P9OC8I1yikXpJaGueXLtG3e1qOQdor9H6O5sSNHIFTOL38
# DATA XnN9kAyPCMnZeR/bdzGRI1hhkD6Wo9s2LiC82kE/ffdTamK170MoFpb5jjKwxb3Ox78dD/R9UUdGsBzwerk2OlH3tWHjTe3ykT3p
# DATA jErDWv/Dt5bqy+Vy7RBNe6WyV0K9KuJfDpe5MovLLK9EBIsVV7DgE0KnCwUEby/DkWY4gkFabm2Eu4nnV/OEfAlJrVIv2Cv0tmBX
# DATA 0Nv6Sm15ufYGH42BFPHO/dsbNx+8AwM7HXdHHTAPQtDpEkgVTHnp9aX6dTgNQWNSJ62J/nNx3B5MEyviUnCwR25BVwmnF/RidfTE
# DATA wv4vmlf1IZ6J+LQKk1pfhP/aZ+xatkj/SqWqaFzDqZ+LihB33avGx2I3cV7nFG9isWcTid+u/4S1pgYBvZ/+Er6YABaLKg6zhJFV
# DATA J9Xi3r6waiNIqtjFkZBbpxBuybnvRDK+opHCqfXqMizL0g1HjjbaNHuz5zFWphCHEh40WUQDKtNKEnyjLq+581H/eDEfD2B1EM8w
# DATA 1uWQc4NafRHmQUtfsW4w2yv4+rA/zAxQZuxzWEe31H5ctEEFHqxhjI48b5+Ixg/PAgoaF+/L4S1I0+2+xkgMRoZwKcVLMurmsFeL
# DATA DngRGl/EufBtfbm2ct3yrRhxLlyMy1DgN/l/WjZDwc/oVdNeZO8gLIQMZzpne8WpuWits3fABSt8/PixrjAWBQ599NinYFlyAV+V
# DATA P06+Ckhwq3ebDQoeoIKH5BFJIAeimocbDr/8qn1ccIR5joCC0ySyqMRgRXW5Xf2KUWdhChr4hwLtl0ZIoNl4ckZz8eQs7C6BjdcT
# DATA rUdP+497WVv0FI2verHKc+rc2AwphdMHw24e4ilPRfu70O1LZkg5d1reojTXZBZy39DYAxl62iZyKtgFOIUH406b6XCs/qzBf9ZK
# DATA 5bIXvxHN3KY569TLTiwvozNeidPVcA0GZAnRQF8NUjI7tpIyFdkkW4lXyrGglAuOltl2inpsJkLAsP1pQGAeaKhEuzfwohJ3GfA0
# DATA Stbjmz9HjQMI8jmgDJUoLwPsk7/+YLfpQG/Cj+2N25v0F+JNSsRI+FsDQaZldC/ggMxzF5VTlbu9ub1xa1f/ClA1KzFYTHho4XnV
# DATA LwdN1wWD1jAGeB9rqmMArjJNDzDYzQKQ64Q/9ZjHBZjG4pkGhVso1+Siw9dDT65XyQIg/OAulAlAm/cu4CwVJIfUdzYdDxWNu47G
# DATA RJk0mAVI4DpBmB+iPRUafG4E6GH2/TGEeviAtRUPJnZivIKcNGPB8XEuCXCyUBxcqkGfo5GanVnbkyDKNfS0mUG7n/S4qCS1qtbN
# DATA FCUESye0I5rcT3pb/pwTXLLz5h/R9+rjaKiYk5Cdck9hpIbJoj5QIpOzzDr/Y+toBEdqq9vtP/a9Friz/W4bBNrH3upSDWXnjl7C
# DATA 6soSOhZmR9Xg5dqdzQtFcfU5BTS+Bqgdj2fO5Zf/l3GjUfPEiPpzzKKYOLybqlOF8l4SxOyhOj/VCZC1S3ulU9oO4IME0Vn8c6c/
# DATA Hh7KB7cz8J3EfSmebn+QcpIidFTnfBl3sTm1E9ADTM98k3qBC9A0PaI/7BLwbzH7sPeGfcg7XEoPOr023/nQAtzPazzv3J+Nu/fW
# DATA bz3Y2W1u37+PexHNeUZoV721pmK8N1DlMKQUteU2S51+xU5nMpMu9ocZlh0ZW8vpLYYS6nHKiD79DDSf/UdZiT+g6r+R3AdXdcgC
# DATA ODoZZpnNF14ddFu9XsYYoHpFT1tnyUEGgE5Zu5ZsYGpBDd3PFWJJjHdrHXS6GHDMWN6EyovSBN3x1N5HPTqIaIjVMerzjuvkOs24
# DATA TRtGa/TnZkiJ5hLTU60bQ+yRcMNOTZyEbpZq6LASKFXbqQ/3pSkpVlNXAADz6K4MtGefru5L1+RIKoFY9Ltuam9lX9MPChpKvNjd
# DATA aJLgcn97c2Nnzvpy3KbaH4KqXvZukMOs2+LUwFTc7oCaftcc9WlD6WxPMgcZnF/+h528Ode3eLQ5Tn8GL5t7BWsL/kH6AcL75+ha
# DATA s0IRYW78lEwkiTdi3BDVvVb1CLNJrq5AMJVbG8Qzcl3O42U8huMrsKcXaj9ci3AX4y9Dt4KKiNEHfCDG3jER2afkGIMOzsWR1K6m
# DATA +x5t37tsBwDh/qYiVsg5Cr9vtQbr7Tb/dXvYx4C+rWHnkbqRg7vIvnOieeenTZqBvndhXd5mUnxGHjRabqon54jp2hqU1TVqkA2R
# DATA +GDqwF2z80TVvK5uBpwCqYX56kqeKAv4mgGjMZlb1Fnj4o3AIkBv6MDhfsE/9rDBX+KoiaQ50SNmPqkrapjqk4+U6GZ1rZP5OYFs
# DATA AqeyuI3qhdtQ9XNi6llzpyhUcPLiglF/vVA+sRXUjSwH4lt8l1lYuwINWx21cHDDYmVbGtECQ6IEoS2OFgz1vZgPWvwWAHXqrCWA
# DATA cGQusaxuVgdWv6BzGoe3mfdOUkxRjV9PrdU7PIlgs4c5MqPw1l6mzJefMHY+udyhjdl1KWWDRumCF8ry/LlUZWY4mmIvkxw2MnO8
# DATA EN7rpIszGRHJqzDAlnqhH8IMfKFuJ5K1GsnUG7cUajno/bDbogtg5KYpMs5pxb78VNwcSm0rWpeDwAjM3CRLIJOAOHTxEIiF8rVj
# DATA vCT+JfUuomhtSDHtkG0VrliLuG7z2RGp67Yq0QK3zhUemV4USzhCt8FXblXUPya5kkbiZDpy7iIBZoCZV/q4PEOLoOVqOKefjEp0
# DATA krvio1lpNziBJWvE4sJVwQccu45tUzgk98PFmDGSG7fPlM/XLueKKQtgTDwFWRJZcRA0flePy4YlubcsMeqtSuXc3cvQfvzKM0gY
# DATA QHg3/RR94jzTt8hpyUqK6tuJTEUpNheveR/STRb9cWgGBIx4jNSdOjFCl53B6NqnIZycNtS9l2KA4piFhSqQgoCT37PQF+FKhpvR
# DATA acq0tBBccTSN1gtQ7wJitfskQrblYvgboSSL7EZMrYaCs65rP77Hp84bOD29/FgdW880ZLvI0YuQqv5E0ZFgEuFCnuyfwnySLK3+
# DATA j6bP61rZojI3EmmTKqXxWwbUIa0OtZPsCbucKypCVeC0rLYzTGnQEX4Of5bRJDfoOHltLWutGLE8zmBDBSFma6fL+16EzU058ICY
# DATA NC9uSD7nLn708CkoDQ6Y+gRyrOi6lzP4tmFvDCUDkyFGWnAgS/Av51zWpqFzYiv1ROuaNE+mdWGOCP5LREN1HrFg7UAKe3rl9m3F
# DATA piK9frYOUfXEAWGCupRQqvZ2DuB47WwH6HC3NdzsHfXhhAMXkRr/FnBJTTQkZeoamo1a4GtTAvNQJYHcI+r+K9GT+qMWKNdUR1oj
# DATA 1Q0uoXrXtNjUupbmwdkIZ2wJlg6qrIGvtIs+yg+TN5PlpZW1S5dWkC6wGfXoanJJP4+xABgj67i4J4luHAMrs3aO6rG8dZQlGMog
# DATA jgj+olbYc0jlAR2xsEWA6w4Q4k8KJwgHFM6nLugLbOjtojiDrdiU9Bo97o27/d7x19Owrryo8XzQGuZZYduc9gkLcZJ5dbpQgi91
# DATA f0flMeo47XKddo6HWiajaxSa3Q9H4ibV5JbAtyVrnVbMVoDVaeJyNlYMgaxWKHsjv1heUv/jPr7++us3YWISwrEn3Wu3f9w5VFSG
# DATA xEK33+TxsIOICZ3eqI+Eg/GXEBH6CDqtupHVVGULjrSJFy951OpNcoi8spEsLZjMKXoP9tUuL8Ff/YPvNfTwyGlm+FGKI+2oPdrw
# DATA NzFG+vK0eOrLDB2LQQfjvyYeB3253EiWvUQdQ7y+kEYQq6jhHZx0XmGeVKjlTTnRsF3Dr9UttXWg7rHjUUZX1bRWSzHTJVRbZMB4
# DATA 0MON2gt3NeKBmfyc2I00ClrIvejkdEnWgol5TCAsiZkw9YiJuzylV4aIezGGA/WEveH6Kb8UgXvKR28KKk6qRDNFPRBsLuBqZiMl
# DATA GGDmdsO59enT9nv9Tg/ms3SJlKexaZQXN097G70oTWXJlA5RcQBFau3obcydMl68KKqsmMJpaKcPekaIt5KaztjnciLuZQTZQ07C
# DATA 6YfQJ9yhS/1rS0sQ8Awyas4hzQgX0ux/SIlg5tPqEZ9Qe1IMqmj5atTcn9MPOG5PxqNOFwCMP2yO89ZxplezdgT2o285FHo5ubpW
# DATA dPwKsAm1O46OOoeQuiOBipHJKjHrlFAsvQ0t+X70/qlPZT4OcL9Sr8LR0DcMBHwBgtRZ2NSXp2r/W2w7/b9vJBtPDrvjHAtDmi3Y
# DATA QINh9ghmOmmPyetA7/2c0ApAEtUHCLkAxVJ3QZcrzsriWZA+OUiRuRM+T30qMR6eKAIo4fqLPYG+PX+VLPWXl5fJlLLUv7oUwSUm
# DATA wx2J9kWkZxOVmdLx/XbQhRQ9wlrUUnfEDlho+LNKcvXKldWrxZmrgN9gLbPSdkVW8rGasdFw3IPVaBdk46IZrcHSZCVsKF7OTku1
# DATA gUamgrJc35Gij5NS5HVeO8rPeoclXU5NYq+vMbwM5oM6wYybwuAsJvUI/bEmG4f3qr/J1VMAsQ1SoXdGpwi4hPJGgetTDWM/2CU0
# DATA Cn26hfQIlYPpHOA7G/Lt5tYGPs+GQ/85Sz+dU4yZBpN0C8xKiHY6LC1DaJMu/mGn2xXFawYLzSA30XO8GeokpADloYoYA6GD4BLg
# DATA uk6RJ1100oqjJxGYLBv4D2x9RWVAguOhr47iLvHLGK4sDlWQiYeMimnexOt2p3Xc66utfpgTzpgurJqizbV8dfX6WrnG+WXT8eio
# DATA eh0iAKAruRIfM3ULdFRhXiV+i8YnWJeDhKclkd7UBi0Qr4S4hVv9cZckqyN18SVRGZgFynhyDFbf6L1xkgbgNIpUaFZuoybnRK9J
# DATA b7V6eOlQh073DDeWOHtuGGcHsUUUU8doz7bGnMG+hLclQ+igdepmitts0QPeKdr1Efx6xShZ9waNdiWxInEfgq5N0oYA6x30gWri
# DATA Z1sBZclXwRoSq8l7rUF+0pebArWkqv/jXsPFPyZ4bCrUKOBREn5l5Kkyoolhv5GsJ4xjoMnitPWhui/SgQkACphZj0Q3TPfYyYiK
# DATA vj9W4pKq6zDrDMB9hus77J9kqCzUY6sl22ruIGQr+TDLBiQqR1a+2zpT/1VsuD9GZHQaCeHfoYIZMKAlc7XYeHqgWne3v18h/04W
# DATA wuaFi9aby3bKgeoznWFmYcD42K9IqN8224wu5/cske6grCuHqZYmue1xr4cyUGA8+zeDUGrASjEBY6H6+QvHTsiYIkIdi+jvrHv9
# DATA pAipgwYh0/96RlHWwYrCqAzdN7ZC+BnkAcaHLEZbt67XpC6Xtfev5kQC1Xu279lZyqWV1Zvjp9MU/KmdicidwNwChDOazIBStFNd
# DATA OUNNMXywp3WRispxyumhqxZ3RfKp3kpW8QuTzwrZArcaqm8/6k1QOKt/QrjmT+eYPqvHCSZROPnCNLU5eZxgms4+C2Q0V0kNNRQC
# DATA sH+DgVnT3F6Ze+2BuqbjjQouFONOfoJ8MGkd5MDtutlxCzMwgqe9W5klZzzQSLRaBBgBOEzVn3hLY5ElryX3MsjMmT9GXx7kluqy
# DATA Dy4e/n1ryqlv7PI4UJI0hFEt9rrQi/VfQgh6xyj/Irq4wqbDqWEBtutztJcx+hzm0EOEyI9nANfGNXh6F6EyCnyptD7yEtPQ8Ljb
# DATA Pyill9KyR7GgywMJC2B9u5R7PHDEZpTgIHV5Sb8xbh8uoHB52kROhf9GcMw/mVTm4AzxLJzXF7FNM0WlaLQaMGiTYV2MkFVwdEMt
# DATA 0jCi+laaAoSit3DAv5pi5iOKePbypy9/os2E0bzuQGNIFOgs7TJkbwJwQN5dPFgsPQtTb+fgWWR8CmI8dgr3RtOtw6bR4D/Ln6lc
# DATA QclSOCoPSewu4V86NJZza9TwRHHsgzosEGSV6DfOniGZDu5SsHEYDFUAgoJypdMf59Av8VhxMlCrnAU7ijKBg7+CrVn6JND7uI6Y
# DATA 3s3pescpxzkhBf3iLqtHZJh0lXaYkNwrS2A3kdIFsP9atLi6NsELBVQ5faN7JyGi42q+h/BwBARHefQUe/0jeY2C5fvXzFg1TJza
# DATA Pb+FR2FX5WRgNBUGpiJC1KJ6t/hk2ELwm8jjqs77MKE7oV41mh9KOIiEezDutbuASza3a6Ts1WuzSX8RVCI0pYUz+k/etDzXk/IF
# DATA wYiTOPtCJ458RnlTxCkFLhzoSwAT6sp5Xz5FRGGo5sf4TC+DwOED4Dus6Bk4pdncsIxi/MzFMXc6GCcwvUOZlAQfVrsG/moSiXrl
# DATA SDyeOlX/MlfGGGdufmHA19WgEY0ZUrIT/+XDSBKhSajSz1HAJlBqmboLrpWoj1NyGkokHchTJxTT4KqcDPqP4d7Xz3MIUALR6rA1
# DATA JLNEL3ssKqNLgnC6TLbGB10lgqHI8/ikr1rQ101tOmz1zhLWvUDUQU1odKiWDsFlCgBXEH0BFxkJVwoWKNVbYSI4V4QLhPyMo3RE
# DATA g5hWp8Hu1RidVUfNJv7JvvOgu4CsDZnMYS+0zhjvilouNf2oG4T2KvDrfnP79v17d76TfES/tORuHty7//b9O3fuf+CS5CjGfI3a
# DATA 1DbpJSL0lSjiS9JpyS9J34E636a66avbc4kPHQbYrQc3yT8rPIgN5oNu/+yUIgKxTg7lm3KXPW0NP8SLf7qtK07+58e/REFE56m1
# DATA Pv2w17S4pjbYwx6DizD8h44PtTc+kUWs2GnWZBNzTcomX6ZMVqabIkcYdzUo/o9ujeKM9HGa4bV2LkNJCB74TIuoNfS/o3MYJ5dA
# DATA ZwtRnvJaq024GLRB7CYSpmnKHmnXbRELWSDykvOOwVRi2TzCVmNfMnoo5G9AvypcfEVZX/4zup7BahNy9A/JBS0MBYXC/0NRAOCn
# DATA /ljfbsTpor+T7fvJXBB8gJOBsBddXT26tJcm+HXAkGQ3NDjD/n6sVnUcuNlGX0BC888QVdYGHE5vjNiYmdDyvpO9yTwX4cw4n5fB
# DATA FpLI0C+4z6DkTuqoz1FtxQOumn30/IaHrYwHEayXviXG80XX2IoiWocZwA9xB7NfIgAUi5OtlmhAZzwlVak/YpKpj0nho1Hcnobt
# DATA Atrbc8XA86TabQVoIuzq/idV8NcgJajG+RMcSyWx/pKIWA6dQ9xyCA5FyDcOIXqG5PQ5pf7VSX9f1MIGU6JFi0NsvsEU9lwppZh5
# DATA aima/BVhT2hcrXI4lv8TUeI/RwDjn3rxB+gFq6oMKyRAobA26ORzIks/lkERZ1jPMDtW1x24P8QHTbsVqkBf28N2dNOphwmpj3XE
# DATA eTLAGCu0NTKvh601Vitatagd8Y2/H4nlsohclQiEnUEuqw5aef64P2zXRk8Q0Exg7FQ0HE6FEGwqPIsVvszBHwBE48Z9ucyNfH7C
# DATA K6LZHdqt0Q3VDpgk1iOCHkjoYnmDjfZlN6IaOLpumK6vhYoUL6lSBpq4Tu+4wSa0suOGiozZ161QZgDUM6jbgUxqChv87c07Gzsw
# DATA w4Gwa4crDpeIdQSN7mimdodMxlqeDfdYMY3COilxAL17Sjjp6C/7UF/EO7129mTGmfPypxXgOj9KrEu6YVsImh5j5Gm6L/ORMQ0j
# DATA eRJigQYddCxC6prRtu64dsOBO7WtBbIveMoEjAaFr8UVRlsL7Quz+J7lEJvJKA4HFRf0iXdlwqkChu70hFbRVuGIdUWwNGqvq3l+
# DATA ijCbTx3ZzRIFCjMF9ZbdRS5My4bHqT7LsWYSxhxEftuGyDmjz3MKwN/35bDZvSuWicIJhen4V5eK4EibeyYYzM5Twx2jZ7c3OMkO
# DATA 7xZ4HSEHOc5m9fhXdDwjzf9jBHC1zoLMcTYXTUynC4Hs6k1M0MC8xOETSNBEhFaoMU/iszudd7AV14KzczEAS1JHc40vtTpl7159
# DATA dcU9WWbu4TAmi9Y/up15gYkixj0NkNBOZ1UqCCAYxwWWex56jy8rUXqszrm2uh114SYXQxQgp4sou0oZ7k+kwfLPik84ycbHqJ3C
# DATA oSX40XOd3ufLF6HMqFv5Vljjm4tk1GJsz+qlRRajgU4xwMeVLaMphb58UQFtlNHd0Vcvvvwdafbp1vQ8qpULOwuCEM/Hv88hjxIu
# DATA LVO/vsRPEzwpdyYiephpf0qNwFT+mkv+wcShOnkuQjH3V+LC8ZxvMM9U336LOU9g4JQ2hK8QeBOxs8QXQm3DV2K/1m5GtXdKTNDg
# DATA Ay9/VLMZdpEPgNrQyCkizRbLMJpXxKUXJEwrvZAqBzExedeiw/YQnUWP8e/aOiej3sI3RhOkdmyj2VQyeLNZFl/CFb2p81eX0v4g
# DATA G+owo8OTPuhFGgygCCDIKAuDsrDPoPCjYauXQ35GxPADGafK4jZ+I/8mhD9IowyBBDpXamuIYjW6jFQ5YL0qIaYIhBgRlODvY4Ih
# DATA JuaWYrqN/KRKW4mTrnaOzsQDh2UBjl/wkEHQg+fceeraeHCsk/UB9mdnVBWZXiFBCWjVxSMNolwVGSXBWCW8JrBBVp16j7UrlvSx
# DATA GLIrj6mJphsaqnIH5GQVvObOx1/qcdBbZzJGACFo1tKC4th118kSScWonSGiVFat6njdG0UFdEBlYQHtgjS1GXtnlOTsyeLFbdiD
# DATA aGorBqetuLOnCJBY+J4Wvvg9ExZlyZnaFwCBz6fUNGQHJwiCHB7nDVCqTx2borRpHaPwVLsahSXFnq460doF5e2+YWtZI53RU6RC
# DATA 9VkV8VfUhy20qjVSJOomJdac2iTixPb//DoAX7J6SqgyluyK0q/tiyHaMnO2whkwTAWYCe7G1O8YLDP4lLLITWuWOKW7JIVt+dVj
# DATA tqHpTCHCqudcfOdT2m3z9dKVaIMuLy/N3Pp4qNlV1nkFU50111lfejt7bS8005DQpfitTkNelp7yXBb/gdIihTL8qhk5wMItEoMv
# DATA cHrAjwip04slNigfXjJY8ZkODWarFD4E2ECIlcMcr2VPJSQ+M0YsH9QXm9qELgNca5gjWAMl+eHOsYytjEfCLMkitkS7Jfw5yl4i
# DATA Tcy6qfOpSwGW7i6lFAFlTAryVCBgyuEQajIayrVO+jn4bGkA3vgiCiHOLiI4R5MzM74p+Ys5vUo+6uvuPGgjo19XJQnWfI4eC1Gj
# DATA HpJWUKOPRB8HmfG75q+3MGVBwmZQkQGew3xIXIj3ZUGnFCtYv3PHRehyzIg6ixdeSAl/Q74eWMAxdIJ3EnrriYPtAlNG/bW5NLn/
# DATA 0XwcTky/0wkD92xHEQXHpwxkbYDgwhRkMLppo2wThhrjIsw3m+DgEMtsNic3cBfRmTvek2eKIjDygkvR7ur10+nEKe8ddnrpQRNe
# DATA ZhQPUbNIFVPr8y8HFyJ2BtEogt9i6ayppA36nh+Umdl6XZxzakUR7f0JHZg+zNiFR5wpkaCMCzKNqVcncf3mYjKSQxdzh32RRXTv
# DATA iiK5Y64aGzX5RZOP5Dx2CIZcE3/wJ/Z0nJ3Cxtakl9uwC35AtF4qzzOo2N1c0GghpPfUIVo6vNjB413B5V6BF01+4ZzIUxa1aI6n
# DATA d8K/9UubDl0XnG5chA9Eruc+j9GeH0UbWLIEErsQzYOrm4/y8Ak3ZzxaGR2RtNYVz1pk+Yz9zMbcuJ8yKYbpz2xH8DZbjjAwvnc2
# DATA YwQkAaUdlhE4rU8bWiWZNQLPDZdckTu9wXjkoNeg30/dmjzh8kcusHXH2xBfxmVKikuzzHUK98VIDJFNqojMpqmJnNTWWGouCppr
# DATA y05tjnfvfOTqXzlmbdNCpVa4b6kDTr4NLCq6gYtREVuQ+zXDqg4IgjMmytVgirXA5016fiGWYhS29WnUo0uVZkkLIsNNlI3qlAJA
# DATA 3DPGGmhJp/eQSze59LSehjwEf/CXM7pltdq+FFaBPAuIhqSLxEjzojPI6cz8PpvjGn/qw1pTfpBpZipviN6SI7f3G/EEMHABUgO/
# DATA EXd/A9nf2PBEsxLRen++y3LhsWhsC1NJhHauKlaatjON3Es5jOgHgbuHcwuKqBn0Eiqu6v4tw1h0wrxC8SadLpYv0gFtz5izDzoH
# DATA 7FfdjZlr5bQ1c8kM85xDZzCzaRT6ocliR2eKwjSpSYy8IlIMTe0DJ7SyazBLYOucYubb/MziAai/a+TD1YP7Q2lJZHBoIn9tNsUe
# DATA 44jeclCnSXrkYoIuUp62KQ4GIqhmHmhkCIb+DB0pMY1uGCtnOlJj9wP8URpUdKY/h9jMZ7arFJrqIvvcEO9NCNqVKz47VGUcXz/8
# DATA 0SS+WArZgZt9yrDiWP4oq8q3sP0zSIRsoOHpotkyvi/NddyatHXyKJnK3ijHmhiPU7CIBUSSFkdeyGbc/PUVgkU1jfb68l1kcqML
# DATA IR86Wb98/e+fc0K5VWwA0NoWhCBTYrgZ1cxxCt94tTNQ28sdgTlI6xMIH3OLJVqJaOxfVcyPkgZq7C9/ZX2m0VGSs2eDY+SL6XkY
# DATA AlBxwx9m3VTSeqD15JShMeYRlJU5Rp0PoslF9VdAWnXKcm65f1iKtqDJ5NgE792SfFWOaWzrSWegZhisAbXOwEi1RsMDpNY5HEnk
# DATA gqJJQjTUBT/4JFBz66r3C8CO8cMKpn0Jc70UhaH4woXaH49I2/0IbtkUmjINyZpqECEsxVc59Pq4gA3Ky7eobWF1T+GTksmwLnjo
# DATA JFwytp1LdJ5oxkAutx5I0KKS2dLwwoJqt4mk1Gzi8JtNINJmkyfAiR0jn6AFAdkUggIBdhNi+tSnCR16j//ry5+ozftrir8ocDCb
# DATA GY2AzSn+ggmZQZwhwAMBuYQARjtn+Sg73aBk6HIQpfeBKrD3leS97Iz/Aqhy/vP+Dv+BaDF/vXP/3m2Eg8KnZRkXuYmqGUz91Okd
# DATA dsdtjcaH+ZzyetJD9AccfzLMvkfgNxQPhqGh4243gQZqX/P01ZIv/81Gjb78lKBjGMrDBK9UXDSZn1LUreDLFMfiJj17+VNAPbvQ
# DATA avy3//rff9L/KUZ00AXhQnGa2uDsa2kDsC2urq3hv+p//r9LV1dXzd/4fHl5aXntvyVLf4kJGEMYjGr+P+n6v/7668Br1AFCBngd
# DATA oIsBsTq/HuklOwD9Ocy6WSsHsDKKA1+urdTeWKktLOyegKe9LIipMpPRiTpKERSSw7gQyrdzDGlFTrLuAKPFToDDAtyoetsfH58s
# DATA YCFz50p2b21VCQv5KGsB1hgavyGS3fYRFMvw9KT1KFO9yyD+A2zN7ZrqWzbEIPm2kjoOQNoAvLxe3zgQHMpzFIGXn2SHY8LvAPw7
# DATA ELoJi3QB8LBnndoBi013Z43nRJ3bstPpX4gpO1F0h9/L/wP2/7WrV5b9/b+ytPpf+/8v8b90nGd8B0lvLCyojZCPkvNka9jJT1u3
# DATA uh3USdCvZIJhR7itS+m3B/hw8RDLpOUb/O33Ho9kMZDYHmcHZIUpmxZ2bt3fwgRn9zGZJuIx/11W2qPkZDnunLpG9fe9tvM6QDcq
# DATA +Z1DJ3ROsyByhd/ndfYoLy4AtyFVzT708GjcI4CdYTbO4XQsDfuPy5yKTaf+7j9O/uqv4J8aZ6pzEA1kQxibkqrSVtUFn2VPBmqC
# DATA 1kf4aQ/Ezo8+SpwXb2I23ttwqymXg+/zQ3VvymuKrx4DRICqhOZUP/noI+faMtc3l5NlPSouykJ07saX1SkPjtMprgnE67MSfp00
# DATA 3oxWhb/LaqYnCwstwMBIzIyrm/SjDlzXSkRdFUwoo9Ox6jUAxeZri9/dW6q+0aoe7Z9fn1TN32uT6pr5sapeXH+jdbDvPNF/L69M
# DATA vrlYG2X5qAStwPxD1hUxcZDtpH+kk8G+RopASL+SQmF6rOfuW8nqShlQgBVlwLoxROtmD3Ub+pyiA0Z911abptOCzHA3NCamohvO
# DATA Mz6VkmR57X8KF09w80to2mqtQWcXdlxeA+S6B73O98fqapw8hnOwrrY3jneSTLjxxcVkO8vHqm1Mdpi08MCu4rVVI+dVtDsNNIc0
# DATA eqazrUH+CBhOHxBHh9mj/iGfo0fJsHN8MsprZtlMhxWZvWb2l35a1iuMk+9PJbvuJchLksOTVu84a9/QBl2UBkzeJgcWgTzqaaiU
# DATA KKirlhNqb9gZVAtaMIWIiA7TB7yoLnpItAlrVkn0rq3bTQv/qfX6j0sQ27O8lFxKVq9eUf+9fnUNzznwhsWtUU/2arUabSAOq3PW
# DATA ZhdEqH63nRwPW2o4dIU97A/VyAd9yH8CuYgBK3GsxCa1DogObjAVa2ptQaTQtfUpiXILqKd1aKAVET/aWWSQwTpIpyNaahwji0Gx
# DATA BdV/z8U8xDzSShTMvtbrEO2ew5xPKrgS5zx7YvImE2eZmVmrI6kGEmfpnJdMnXlDWLY6Ml5AJupCaOH61qaIMuu01GLeBcvMUbff
# DATA HyIDJVJor2PKJsD5xkTZy7iY5kPVnQIO/1ZyDriULdD01wHIPZskiqBUwaAl/XHY0KScTCrCBRaYUEXt6Vb3uK827MmpGsm7O+B7
# DATA gjQ0hcm+3R9uEluKstuKzWsvOW/wUG+ow26rc5rfkBDlqlv0FJB+1SqQf4OtwjZ1broP24EHsK8GoLbCIcDEqaoWLyXrSbtzdEQI
# DATA yGh7QKRbxXI+VBRv2SokbMoVG4O9qEm4llxaTCaOdYz7pkiX/kIjPJ3lQAvwgo8Afo98syHPAXEC4v76Kk8l0aizXyz/n7pzJOvX
# DATA nB/qqsvRmB0j58URfMom3VZwOIt6zBlta5uEO3HG+Y7USh1A8bFGaVYxq1p7rJZGMWkN2d0aHj+iHNUNQPjX80PzQrUDXKLaN0oM
# DATA OXeJMjKTfZIsAW9/DCkiSiTzvlWjqt4nLfJbNRJ336rlgy7c62opoFQnb70FSb/ebCTXYI8H6nMlxQ5GkOcZ6LFkZGPE12oNBoto
# DATA nqAh5otasOaPqoPjtFyj3mwdl0vnUZ9QNYgeAQzuIGHWzTypg7B2e313/eb6zkbzwfadirrhP6knK5UZ9ewSaPfdTlfJxnXFeppL
# DATA ALXcaXcz79UqvQrqmwBXyg9PstMWjVy1XirqVrmWZ4AGvNUathRJEaQBfquWVk1virG0h8DT3JaAg0ISMEXtShqIQI1g0/I+U+K1
# DATA lqSqeYwL3OZLILfZOUkJPB1gM52/I0EHRCQQRYi9JXJcabghyiV+No0Ry3myDgs7D27u3Nre3NrdvH+vuXv/vY17zQcPNm+7xde3
# DATA ttipoRIkRZhS3fbGA9VlrNQqi2sgUZRI4lL7yMvmQHYNesvhy+JTnFK9AXGbKe5ay2gqi2CPv/wdPEIMRfA3MDgUPxbIM2h8/Ayz
# DATA OVtkhwClIq5h/8WXv0T7ZRyf0ccUqmHMlZ67J53RLXQISJbVsSRGylh9PFZmxN9EZzvcTiW67dAOh6O9T2nIzi0JVGLUUNH35MmN
# DATA hb+A/qdpd/9Xqgqerv9ZvnJ1zdf/rq5c+y/9z19K/7uFcpRde+0RjJlgQM2q9i3eKAL1iXPLytrqBobpAtliBpzy6pr+BYog/Xc/
# DATA X0CsdvB76nYOtIkNPC50kWGm/wJTqfnbpOzQT0bZ6QDud1TheKiOpAMKedS1gnsLHNYLpmqKYGCgBXI/Q89f9M4mDe5Rex4AUI33
# DATA aX/fu3nn/q33yjYDIuB8tin9YRui7zntFeVAFDZaQkxHVFDAS6f3XjIlgQoIhWo7zc2d7Y13ShJz2wHh1plGIYVOLKeMNbyW0s17
# DATA 76/f2bzNpwogVbgoVB4YLYGP6YZALGbQ+/MlnCp1gGfqaak8iaKCL127Vp7VI9uT5l04rW5uNLe2N99f391woOvxaOIJtSmDrvgp
# DATA g4xz4YLj9E4rj/91MlbhEyaRaGEnFYxwr8C36NaBS9E1H4QLMWMRdM4LItda4ErJndZkTL5JBLKr7/7GH6iwu7ak7jGFFHI+Bh6B
# DATA /g2DWFlau45huw8fYvojWRYCKPvDdumwDPqwVXjEP5WUvrxyjSIH5VfleaaDIntRmsLS7EUjk2NhcB93BG4EGFMcOpHoyST0JB/C
# DATA CW+UPgKbzFbDs1k6v3SJHTl0xClGf4RRxZNg59rqdO70i6eric+W4jzrd/Rc3Vt/f33zzvpNZxvr4GYKmJWt3qM3O9kIFDi5bP+e
# DATA FxHt12aA/JE9SMBG0xwMHZ4xiyilJ/0cFfIHw04bw/jTHrhWlh2UfmyDFKJ+b9VTctiF9BKwqyFRtj/Tun+xLDfp3nr1b1vVvwPU
# DATA eftns1bdV/xLEeokJcXehSado84LJt+SZ5JCIHZ9EZHZDUakAeVkEkWHNP1DOv+ZyeAFAnl/6/42ujATAINxTJVeWKJ98ydkOcF+
# DATA yH1MwbEYK8591K+wLnWeqir0qWpZg96G6k0Nb25yvVVlCOSDoemGzUBRIAWcA/UMfmvdnP6tsTz17++PM8pcBD+Ohq1jFD5MYXXk
# DATA mlYRw5paw5dw+CvesPQqLMcd2GsNPRYThc3UNq3ud3d3t3a45u2N//3B5vbG7dQ5dYzOdmjJuqKrVpx+a/v+zQ1gY0rMIr2FTvGs
# DATA LhPr49FJf8h30nqS3lQXasVmELzNv/59sP7+RnN9a5NOGnW9QGfxaCkzEwwY+gEAhhoKJsUU92Iv/Zuqur08bg3bWRv+Qpe4VO2n
# DATA 2pL6f8vpjXjJrWFfcev9xMwq3JY8rSWQOgpo0B6NvXWAK4o39HX4+xaBi3Uh0rxiMjPmpEEFuAK6oOF3NfwvlLsOWlV1I9eqIVat
# DATA oXI9z4x+7SgDxjFjjhjgWbFPHijAzZM3dz3Fq68iStBFt7p16gb9IC0cGrZ0w7X+h9qexPRD8TGtQ+gA6RVA7QpCXmMJ4EnGvQ/z
# DATA xt4+vAA2TN0u0XDwLVpkdPUH/faZmkz4/HIDX7Mp60bnqARP31y7hBlo4D/lc2fSbkT6pStWPZtQX2oDSBl6cwwK2xrI5yV8ri7D
# DATA EzPN6HrXQI87ykvNxdXbQyUHU0Xl2qhPei2U5pQwZ6eL/GA/+khravH3a41G2kfLMlrqqFDNLKlX2rwQn0WnXgxxwexZtwr1YqKx
# DATA +5Pzw67ag5r4kB5h7JOFEhJ3qdx40xCzNnY3aNmQsy+2Bp1FMoYvGmN4+YYaeIn7r59qN1cYAaumy5EBGJyYG7pZNoCHrRaZysW3
# DATA qvq8sT4cts5qnRz/ZTSCvPyWNqzzvzX+V32rOv+a+xHUU451VzapPoNye0v7b5FGfO4eL6aXMUwze7C9eUsHWujKWLuuGE65VDYq
# DATA K7Uuvr5K6JLI31NAuxg08acAHmi0U1Dqc3LrJHj439LTqGYKD4dKosogICFkRKE8TKQLsw0gbrpEaMV0T57uS02Zr7ZqLN8ALoP+
# DATA S3hlUAUOshJHedh7AF9g+NBRfIXCsCvawYpFouIbVHjJ4DbkDQMfTTsst9bf2Whu3oX/hvIUXq311b+2m8HFvjU8u63DZkoEMALp
# DATA YXUmQ6QIHHKVruBH/a5i0E5GAx2+Ra/KHBauVWIQcWY7zIIZqUARcD6NnAcNKT6RjjRy/mIpR40aE9lLvBJO4qdXEdyDhCRoC4tU
# DATA XnwXoeu/L2Xzn0L0p4Jct83dGUt2hMRlM5DuI7xWdogJnCHar8rA7+hy3ntUNpS5B1Xua6g/KA7/RVHJw4gJohII1qKfowrBGYm6
# DATA 0KiFHZbMQOxtpTxf5xldvlol4MxqdaBuH3jVyRhYUwLgUS+KAT+K5gCfqwVFAkvtJPCWi86F9rs3bvXSAV9kxd0xf/qO9kVbFqh+
# DATA /datjZ2d5ttqx4J4S1kZ8Z5ObAf0hBa1BnOjFDEfblGxrG06a9X3ih9nbdCxP4IbvZ4T0j7eSPKT1pC8PxJKEKM40JnIegvcTzj1
# DATA U4osuEEs2NyYcTgpzjnnwkdx4IASvmObP62LkaWRfa8K4IAnCzrXC9RlOwUsB/N85SUdXUbdkOjJ+C2PmyCsNPZFtKL+6ATg8Avq
# DATA cTNe8V2+kuBHNqmOnJga1ATZCPQl/zWTRlXPlQPIgb1gcDyCLzlPcanUZJxPJvoEoQHVvbSle6mEpoELw/mlS5oVa0wCeVfmTJU6
# DATA lY/5FDQNly7R8k0il2UxdRbZTlZMcB3nKTpMqa5rgk5h7Oo3/DOpJAHZVJhm7FHp3xvVM9lrft+klHGzt6A6L7Ue4i6ENz+4t/Ng
# DATA C9QD5q4ZaoIgT5IECjMgeBUHAQ9jB2PKnooF4tafSrIIg88oGRIcDSQ900hBq4OaQr39Ea7WHuCA6OpoeaBDUs9kDiXRon65ByFx
# DATA umV7WNFzpwOvNTz+M+d037p/7+07m7d2I9MsZxej/s7V2TYCRUdX0Qplyabm6/obMe+t0agF3AsgKULKQJTzVKcbdPMTi3nQlfAU
# DATA uCPTL8N+TqYF9YmOgQNtCWrGi576Ni/tXbJtwiSXy8FuNkPA0Dku7TiMINwN8Yd9J8sZMvwSvqloH0COoqwvuNzLECclrGLKFLxF
# DATA rQUksER7Ve3g6hpbDvC7vZQiHSCVmWdRIPx+8j5EpRl/QDxhv0BWpD5BmxX9Ae7t/aA6zpj6F/P/5wjZrzwMaLr9d2Vl7dqaZ/9d
# DATA Wfsv//+/mP1356x3qO7ePTAWQnAKedq4nsf9Yee4g8lsWzKrDLngWeh7lK9Q4MNcPk9GwrrLTzgrqTbGHh32Rl39AyAV1Rf6p4mc
# DATA /kptyHDhfxVr8Xsb3wEF5c6Dm82tBzcVo2/evn93ffNeurC+s7P5zr27G/d2MfIBBRFIDTNMv1t6q07uHnvJw9H+5fJbwef44lKj
# DATA dumbKfCx2l2w6B12W3me3MbtSEeNPXVMUgA1L8QQe/3hKTgjMccqtPXx4Suv4cQa2cpHXydvJleWV8ivkp2yIEXvw/zhw//trW88
# DATA fLK0VH34ZPno4ZNrR/sps7DAiie7ntJAm6xa5+PRMyMwjxb2CHoSGiNEDHmhUn5OWwIDp5C5AK4olWRtbTVqnrj4AOFLGqGppEZ6
# DATA qFLaafdaqTlPyrUupGpl07RzO3fAA/jPElTnRFBb4hBYNEAf4bE9b+9BJQA0gW2B1fcKWnPTWqonDMenHsG/amBtyiQGLpGQFRCz
# DATA Idu/0ODnZQIDFXW3W/JyQasds/REe8Ne/gj+UvsmBdin4ajMV4mh6YFwxAxqRyySsIU9tvuplvhPtPpdXZ7oN+W35mrvFaie83lq
# DATA W9Vevbq8r8mYkrvpiUTLFVK/fqfXpatdVWBZ1pZoWWqpvlzBb7oC2jxhzvgXeeDr1b9Vg601/766f1k9WvSflS/RtEMKt4uPlAU4
# DATA pBIyigiHG+1SM6CgEUdukylPsXHJzSIpTfluadFZgBHAk3n6rG5H62/DlX333TSy/b4KNyDeowBSc68/ehvQbLytCt41PBP1mAOr
# DATA cXIwY/la/YtKF3cwWlpZSy7RP+JtD+CmYDWWwyTGttTFfYdWVqIXs/nWF7MttkYt32dIDOFyslyWmw2Kl91hvhpt8XpCfWozfNuT
# DATA iGBzdEF/SJ4p7nbQvio1E/AMjPXDdIa32gfbmihvbW+s786i2Iq+cxTRV+tyAX1F3NIKic2Q0p+3ioEaG2VJiKE5/JDbrPAzGFtz
# DATA 42/UcMXvezcDlehN+LbTO968723Rgv492Lq9vrvRvPlg5zuOplN/ctbJum3me7zacm21VxLCmoBLUl5CYpzqmGRIk3BvbNIzzIFD
# DATA YOqkK0GYeVuoIB9c8bTfu7/bvLt+b/0dozoy+sIpCb8lu7Yp5QOebV85jNu24JSJw9ddhGJA/sJ84THoS1oNxNASZVx4sQXJHqWC
# DATA CSpmPCUtdSwn32og68CXZfi1fLVIPPHqYgEdDu+I4EIHNDoqLVeWV64bRyXX8wqbjTUoGuPxFnWdX2Pnr78ivegk7ed2WXWuvzoJ
# DATA AuELIRYg9N9kwYLnYV0Tm+0du0hZGbGzUvxFtimrpzL+IWDEkSmMxaDzi42Kh0JgUpGWlAe9TgykaPoc3rp/d+v+jqe2jXCW8HYX
# DATA zXdfjqr7Lti8FYdgOfdgskBfh8eYO0X2Jf1e8E0Jhjij2SqilhccEZK4b7PEE4fKxQyKXopLJ2s9ugWJzBX6BdlK9/ZjTTles1xP
# DATA FEfNb2nP/HDrhUkhFBB0vwvyvMu6IvRcwm/3CHx831P34jut7sZrBD4JrTy0prqJfb0j9ANHEKL89EoSWl15NX6gBSALb8nckyeT
# DATA qUhbClUf8LZPm82oNXDndnIPnM0XlpFr4vyjbtoqaTAwEo276DnjKXXLzgHGlRS3omH4uOCeus+BVwnfEhuKmy2X95b3HedzjbO3
# DATA V4fLH3gqvq7KvZ6+Lujo++M+igZUcElmq2nrxziQEpasaJGVtOudrvkUyiuBtm66wK7SEK24xOqVVLIVePetBK+VJaxJXyPhh0wa
# DATA nn4jLc/NWNzLoZw56uZyXbW7H1FY6GKgjMJJVecg6tK+oZVPGNGI7xrLZZx8MdfSSYvJSicgKc0iQ+vpgj2w5Eh7Jjy69t31DWlU
# DATA G0IrTMOFJgmR711fjrRHVbCDw/7RhUXnx3Va56PM1lcje2SACjydYdOdEvKuC6f6mAF2Cj8XfiWuaTZs6SgB7SsqoKHNetRNQs8D
# DATA ldlTX+xbTyWZGMg53/VXvhJ14YLHOpOiboy0iajXYMn5OEN9IOu4a5wRorwQpwtOM+2Qh2iNqtPgCCbvhFYwAuLEQQq6Wsw55rWJ
# DATA 5FGjKogfaI6qIS+JLxykp508R38fZzOdpzhYJcLxoNVFhUIX1SPu2Un2RDegE5ZS+U57ovehtTtw2AphejQwBICRtOAmxHcNvDjZ
# DATA 24K9o4aXZueuUrC7OazAXMls7hVCNmtcgFFI/kmDCPe+mEBqIdC5SGEOKxHm6jwb8UO8JuklQCepAUKebOs1mMS0LfTtXlh6H6qj
# DATA Du3ZddyfX2J8d/3eOxsxxm53lG6c+kyZwbxnIfU54u5pvw24cm0r/78yO53GSr10hizOLhQ5xkxhjq8o1YrO6q+jhDRT0r0Qk/ZF
# DATA 4Wm8OMaP9d2xQKQu7nrxSVk8ltqgPyip5v1QoUBqjnr7hfXhQaHlkMLyJhue74BElQTfsU8BXhjb49NBblzesl4OzkSt/LDTIcV3
# DATA BXPT90aNFZ0FfA63RW4AmTnM/0GaBg4KsYMU98Br7k2CpBcj6AlRme1/0FjBMhZSH3dQVjY+wKAcrC1Ye9r1XnEgMzUlDWP4468X
# DATA plGS4SOvNCDuN/xjwnDAJZeXRv0TdCq2auDGBVWYE/k1ujGHjWreZu7Oznf+jV+XnudgMVnEtEKRHuSLrB9Ud8hYWpEqDAzM5Ogc
# DATA v1Yqw2nudITqcTV39OzPU+lyvZQBAlTEjaX+NYAdoawXOWmEChxrbC6v01avcwRSCGf5sh6Ge073oom7dFImfAgb8wkuPacFwzSS
# DATA Ug8SPbc8P16bDMyTxERFZSkyzdXIJBDYsbcVc8xlvfEpgp2WNNHYqdv3spCN0AVaKD5C7bptoGQP3XK8oYjIKsgnZgLElQU6EuOO
# DATA b9CLyCKi0YL5LGgjTlmlOE0w+DnXHmgUFqbXbidz9pe8VDrznKu31EaMVp5t4J8QBxisoaaOIbih50pu5jovulSEyiQ4V71IVvBm
# DATA fvpBj7bccY9U/QsXP9hjczv34ljjqmCq5hpwybkv/P8DNd3x/zvtHDO+31fqAjjd/291efXaFR//ZXnlyn/5//0l/veN1xbH+XDx
# DATA oNNbhKCJwdnopN9bhSix+4NRVbEJzmcLoaOt/7e9d29u5LruRfM3P0VrZJ0GZgDwMQ/JkBGZQ0IjxjMkQ3IkKyCCAoEmCQsEEDQw
# DATA MzTFW5aU3Dhll10ndf+4daqSVO49df4ey5I1kiz5K5Df6Oz12M/e3WhyKMXJIWwNgX7s59prr70evzXQcJkJXFILOhKwOB2vQHan
# DATA a48P0N9uTnkFjo7JGw80GbBypSee/E2BvD+H0+BLuwEm4GMgq4NEkgEvv9l+gaYX4dylk3d5oWi6EQ2p2NF0jD9xun57T7C9JBLC
# DATA CgMga1XaQ3zSivkyrbZUkLIaVyhgSZ4KZSqbCnhli4lsiVcJaEEClsHd3MUYr+qz8IxXZaiEfjVhSzZ10Bzfb3SxBkH/FhjJYXuM
# DATA eCRLCo8Er5iQJOIC7Ik6ZZs80sou2yfcdHuAQm8wswRZCYK4O65tdzYeBdddTK9cGpxyTjKdSMnqxHAabLco2UOvbMJsABK/aDCl
# DATA CZuuZ4yKtPt0DGVazVCrcZNqKtEZd7bGf0u+mDtlnK+xOg6DqR6LlVmDVWieYIoSJ0eG07T7PSEmxXqhuUFnMUdUYuDlpcFS6LKK
# DATA pZXhFC+1nKUWFpMwoa5a+o9SQiYZ7aDPOjcLsjeMGEKdl8ZOiIVynlhd3waQFeORJB5OFhZLaXbP3mGnWM68qKFkL8Af6K2mOv1L
# DATA 1TKlpSOndcsp2jrVXIULciroyYkDenL6/YKe5HAkpGsF3fSS7azMRFXSrtJgErxz57bT4Zr2u8ahemOhmG49UVmdUrgFzR/l/JsM
# DATA KUtzAf81SAoUZk/ECACjtldricO4s3FzSt77WAu1nMMdajYh2UvEF/CJRKlYpwyaSLFUa+MQR1zUghOrPtE4jE6jdc3BbjLMloMP
# DATA RI1vb22s77Tq66vyGpt4n2A7IcX9qduiAVeZaJOykYFI1zKiBNH+cHk2OOcEHcYRj/clOCqgzQvJDIPyC1Y7qZpXg1VkGRITLWbf
# DATA r3ZnPIzjADMUqGBvFcI2GSLgeQd9KzGPJRf2M4Dhh1vyFY61JQwCcZ2CYPYiEHzJl7NL+Ojto73ewXQ4jTkul6NoY/ZkhrekhtIc
# DATA DAiQxxv4vHGtxvRIAe/+wzFD8heMWPyCUc6F5yztg+1DamqQE4O7sXKcsdxUyWaiG+WZN5+VRQUe6wUvaVmNbsbC2vejEtiu16oX
# DATA zEPdnjD38ceEJtTfepWJ6VLIV6oSYF0AmvUkHbvLy7rVwrT6yJ6lEk49TnDK2GCVNbJJE95/C9IAWH73YrVM+xOtBIwjAlYUzdRG
# DATA ao1eR2Y0rsVMNgi4oDkEmzXMxmhJnT9GMG1V1PDpAA1+WGRlzA9VyaVmoUk5MQ8740pvON8fTsCPel6HCyfgYCwnF2MQiJShrhkz
# DATA O46EANLjc5TdqHlqVHlRef5U7b6gJk29rkSEZCOtkOfk7dPZ1AeF598/0W1M/3D1zHqKZ9L9JDoCBzXfGdaJIC8kwAckHoE8N6oL
# DATA KnCeAsmhjqRxWN6BiYQaeHiBgF03Q1Cddru4KTqrDIhfqlWhNMvjgb0x6CmMZq71Bf/ptrHiquxRRvOLygucoEIg2FiI3ZATFKWR
# DATA moG7IX66a1JcKjRuGi81yRBWo9jxTnsEWcRaw+lkNJUXJ4Q7VVt8Y0ExTe4ndQsUoXqAjDSsHONP4q91poCqDVsb0LDMwRSEIzxF
# DATA MkYmfJ2i/MtAKPFkSD8RDkWCoSDEyynYXRg6xfA2pcQz6PuFraZMlhjvZADxRO2YgPsLdsKjEPK7TTuHgXFigOSZ5784+xRwkoKz
# DATA b88/Pv8IM25Cgs5Pzz+B/JnB2acy+2boQM2DC/0HA8Eqgv1+G3vMCE4fYdZjljr4ZQn9hMBMn2G1fzh7AfBNVIuTtDNZF2QKAfeb
# DATA IcCeDHpRFys04KGCsy/E+3/CVKD/BCDmyTJW2gOGGAUQIynjcEO77egIzWMhX0A4KxN/6nNfmcwj2uzqZKh68P2vME30LzBJ6ceA
# DATA diVGxp8bVdzwDHTRmVlFjWiXBWKkDIVE/2TIIAoQZEm31HG4N5BEJC8BoTEclwm+JQfgRVpTfxOYpHP2PHTzqcoDRTIjb2E/PPsf
# DATA lC1bDMdnZ89lbYUTteROi0wuXyDCFzTsl5hV+zkA45eoVZ8FJ4nle1qFi9D/00pgpuxmQHtB1b8SBcLLgAwGyWHPP7adcfXiEsxC
# DATA cyl0EgGGUyCMHlSxmK5ZiViQJKSM46zlCwoBQ29Sg4fl6efag86hfWLk0YbZLcDwPscMu5CF/Pez0dFSCN1SoTVcf5mR1SQZ92xz
# DATA R9KDYdAajoUdQFJsmqOgHpU6NBnaCDcKRctUl1Cv2d3/f60UwV8qDvRSA8HUoSCtSoHsDqNZ0bovswrHq/d0dkWHlRiFaKIhBbrW
# DATA w4rtDjKa43Ag0JMcDoK4HKMrayMs7/ObcK/YbEqsELZeUJxSi6yBDI2FykK+RAbeFnkhqozhnOvUtz+LyvpRNKoRMjd81ShW5iLR
# DATA hgdflgWIpNO/5lKBqnXreSGRrMVhSmbhj6QFT8crJUO0YIUlFitKT/ysmjH9pLpUtSQ+l8Yzg6cwdUotyVyKc2lBNra0RATDEGjh
# DATA TSJJKXyUy4NhGVUDI0xXoK4BRBjyIcznSpf3wTUR9yz2EIEZBrHLNVY4Ytyc45tnuWY7oTd41klds/8sVurveHHSJmmvVk9CkzwC
# DATA y5yJiY9cVJN5sUK5DmA3tdHwZ0HMW16xYLGrdAXFwxf2aiu6KnMPgBp/bVqPNkJcjeRJB9+su+jqF+5Ne30QfrS7n377gnBgtgbP
# DATA BQSbDdGmKyYttazTKbhvKe2h5N6woo51UoVdhmxjonzPKfB0znLfwok0eFQx6bmF8Jagm5ZmU8w8KC2nlemkg1O+D1cK4Wvvv3b0
# DATA WnfntXdee/Ta9t+Qb5vX66tRfYMVTRdwzULEh0B6hIFDFkWh4lqjcWSXCho9EjCMIFbvmJQCC1q/KhchRCWbwZzVQJHa6VzSIwQb
# DATA V1ItKM5lOZJRu4n0pTNZvjelucJ+l34xv5NaG2uk1FVjtOw6jOR55uJ72o5bY4LnFAVqFZjE9TRyJaiDeQtDFRwmS6e4crlNB7Ry
# DATA +e+mPUyfq8ZbMks3qMksVzM+3QAPY7cQM/XJ0SzJYM6mRsXur4UwmgpbygEZbJ0YPCEQMe1TbiSR0O1XbuzdkpHywMCFlUJuYpWy
# DATA ud/Et2StQavqOC+bjTEhZ5NYmWZzHLTMFL/IFIKx3ah0sWnWEw8+rM8E4jisylJdRYyXgTe8JTbNWIKuGO5Rv90RTAwAk8If/MDx
# DATA 9svV95SmmfmvTHBkz5iTLlVhI/O8GgqaarqqRwsaZKehma/OdGs1xsrhK6oQD4ZJYqnNkOQTqqwUOd2jxNNiuE4S2pwpt0n+Iocm
# DATA MQ7Qg96kxY2WHNyYWhqipORe9M2sCR/ojBsaNsRTT7xiaskWyrEZxcQhTxX0arA9GY5GiJJ2IJFoY7pUCZYDybwwkVYvFm3m7LJo
# DATA WRJn8QBBa6U7lRjBZ2gCXr1fScwtNVpp3FDu7UaSk4sfUobywBDfFJRR7lIAsclUUc/aoNfR4wYOcMlNwFzuxutJv9MW6mog6Kdw
# DATA b6HoD9j27Eqqa5fcl6wqrnQrcrc8GrGTZPjVYdTuY/R29i71Dj5mXoFHprHfnTnfjkeGRG4AqGuJb4V05di1J6SVn2a+QYdtMvkA
# DATA Xlz6tpHYMLSAjWUgV53t1MuHp39RmlU4BrFuFcH1QcnxDSj3SPv1LZ+xvkDVXq58kjNUJqHfVrknlu4HvmmSc18Ta3MgRx0D8jLn
# DATA T848qdi74txGynLBh7ppk+YM0r/PPE7q3ATnvwRdY2BqRs++Ov8kOPs9nDnxEuci8I4AKkAKS3nQ1j2qq49Ra/z12begrQTF8R9B
# DATA Zfwtqss/4w789kIzk6KZyMG+/Xtwq98+hgwepJy5ep0Kc46bN+XZQm/Rb3Pgiq9Lp7ZQkxQdTK0Xfrf8clLiBGQRDEWrtl3aZPNv
# DATA qRqV1w7acY4b/4E7Fnn7k6IQjpYFBbk1jjFzkHRWriyPD6bAzjbxTkEaOUXfa62W2DZaraLxJpgYW21+pRAqLT/B/IM6pAZkEneG
# DATA nAggFuKKtJihvlLKEaT1jPpd0nJS2BaJT2yWhV9k9SMbG2u+COsGzXHSzo4sNlQBTmU4osBPmRMGLc8oNqF9DhOwTMd9U+Pn7V4Z
# DATA FQfYyoxBKJcxbAai/45HUU0lDEODYk2+g3/grVifKuFXxTBOCk6qxi5NZqZ3cFhKpnuExQHwIXL6Eru5I93hTcP6bftNIEXLY5S/
# DATA jTynhhxOU+/yIXyVpsuSpfA6jpkKkGRjwQL43xq3f4SuuVy86z2S2DhdAx1tlN+ggUqw/QvxWa+ymjqkuY16MFVTDZIRtb6hu9XM
# DATA mlpOvmjyNGu3kWp/82Eqmg50+J1PcvjdMgDgFXWWwF/KFKCU/Jp6WmKVgHlfTFoL7R6tFlJAqwVMpdUKPa6nxG5SvSRVZo6fRMez
# DATA 83KAGSFy0F/H4GYUnv0bbuWf0+6d0yBkWSHBrvxm4DGZssq5RIZRzlGEabVhR//2/LdQCRRGBlXY5L+E0qH+SiAo8Tm3BhIjYdWf
# DATA 4rsfoSUPZTghE6BIVwrEax9RoiXQlf+jkTMcW/YCaBdtWVgnINDCabMG4RnkNGCQ4jGlRCos/tcI4LrK+C88qF45/Ht2/Nfiwt3F
# DATA u27+76Wlpdev47/+Y+O/tjTMOybqiMaEwEHa/UT8V/ym2JwEs9zrTSAVl3RyYGkvzhcDlkSNl9kTW+yf4EeKv3xEGGZf/LOPD7uQ
# DATA GRnb6I/r1Fj8WrelEruVDOc9U2oqWV7wLC/3ALCiNzkmA27Vgny2Y9wL4e5CWPnZEBzoIXoaDjIfSJ928mg31Yqh4VAk7a7FokY2
# DATA suLkG9WlO02FK90ZjgFBVcMAYRC69miltG4GHILCV01Ym+JQip/0UiYAqZkRhnENtuoP1rZ3tt4PbXwnE9mJyj3oD/cK4U2J7Wp5
# DATA JkuPEE/FF6nc8BiwBDU7eFzWB8kmUavjmeA8aXMfQP0rG1uryYTMUFImFK2as6QjJrnLe6bOgMadU/2AS9qVRjrZq+ueAfWKskZE
# DATA SBJz16SZTVKGyYpmg+4meurNKE6uwE/bT6Ky1x5KcB3wIADt8xLzNvCxYE+QJ6iJdm5Y/u0B4XXBUeY0Tx+1wP5SHc0+CnBuiEHv
# DATA 7xBCysB6RQqGQAAozJD08VEzb5FNuGSnsFAs6RU/jKVJ0zsbGwBf+T4S9bbtFkVlyLhdPo7aGGS4hba7ZfQx1y7Ww/2AfEhJ73+E
# DATA tgHm3jIMRRz4omftjqRYmbSO2LADCJ61EBTRtxznMmRH5nUfb+Mww1Oj7vRVYoOFGk97qENXPxPCOq051mFK8gZW2sNaMoq3VlSi
# DATA WtOloGQsuLB4muBf+LI3OsNQ+ve6sWG9sIwKKRYMGf9QtAMUBoKSY0q9cU+GM3vy2LfL+xA0fLK4VLp35zT0OyZCSXlZ+MrG+s7y
# DATA 2np9CzA76+s7G/ZGogj5IkaUm9AAcuEXw0N6On3AF+MxfErYbnoC5lM4HgaD9obzmQ/69OMqVmRGFRcJKTlNRsWivIHMyuJaRrxF
# DATA ipVD744XCJbxhMWAlz4NqKFCkXEEBqFqfZQxFblifLzwQEaRFchtJ4ghGZfUUMU1zRhOx3DgUYhIPUgxB9CzOe7couR+RK5lKmA8
# DATA 9KHJefvITowpHs9zPjgb9DBhLwD4w2J+fOoFFtSL1qPy91t+zJQpTmyyB8c6mUMlG42HU+OJzUZlofH2UqKRNsjgcBPr4a6mRCt6
# DATA naxppFL6kUglmmrATGxtCtIB8+wAkEmc1fVU8RplXAe4zKl7GFdkLtRwYCqBkxCEmJeFJe/2pFDMwkrMmzKl4MuZYsaa0siQ7z1c
# DATA Tjy/uLCwUCxmwydmD9DGe2IL8edK9nn/5shNXMwJ8k7MrmHLgU3L1ZDDdIVAgA5hp66UQUXMzUyWnEs965Nh5uYe1h8sr5BsSWnO
# DATA t7/j/S/vFigxFNjegYG6KKZaQArclZTscjqza47dKjkSEiB4OhrhYXlGI9JaSkshtYU2YO3Mll403LSosCgOIkNZ0xpHQuyDs4J0
# DATA jahKd0TpNJHtgVdMSvcaL0D5h82AKEgP/Hd8x5SNF6O9wJyMe2ZWXdq1w4BDyMhUlyPCWSmwWqYxjzCjpUTB4c0aXsYMwzA8ddLS
# DATA ouVA4HFRmXIK0hpMRwc5qVTFdqhTMZkox/OA2tLyqKLc7eplDyjf8eHkMgeTqz6UuKHw+9pfxxLmjYVCPmumT89a18CwSgN+8gyR
# DATA KCoHxoBNzvrXK04r/PA8WhZIOujMap5aA1Rzr2vicem7xXyR6l4en8/37BIR6SYHdRSTuFnY6zNFxocxdhZlnqbMOnEkThsXOGnk
# DATA P2VYft6NZD6aC54+kicPGFPjp8PPKK8AnSb8gNuXOUoY3uFKyzguzDxcOOfOHEeLlzxWXOpIkfc4kfMocXXHiMzDwRWcMS5+vkjx
# DATA +9PkMZfzJJL/FOJBCTGRJPSRA/NfuLpp7cglbgpWmia4g+9b1I1XlDiGqswZcuXp1UJYlNTwyiZrVAuSzyJXJFOxtsmQWhJcdfNN
# DATA aU1rpnLJfQ7OCMsn0h8K849miRdITY/WHmwt76xtrLe2Nx5vrdRDK9BWeidx+NGIIG40Uxdzq5+nS+58mdx+BGk2CBbKMlri7gaF
# DATA az06P2mbBfligtJfqeXg2ikDgMtJpX97tLb9aHln5Z2kBRF061y/4MtI3LTBSJcrmh1ChM0/++6FkjH1UEctAckCNchzIrrasfVF
# DATA 1o060JY2zVhYR8mMbvSSmRo9RRBaQikIZymP0Eqn2lWbnmbMOikvY53DwO1LNSHjOBao7DJnrgZI3EZG5PpWfTVMxy3Nc2hykXDy
# DATA jNp2fevdNbUKX0WBIg7E/o9mrzIhQ0nLF+3mMcTBiSEI9sbDpzEqr0fTSVyZS0g2DU/k0k3fwmkm0kn6NKyzM1NfwoTvCgQpe5XU
# DATA wogLMmceAzS3hEwOREBLIom0mgbiYRw0dU9yItvqjHsNXk/YUhas5G+CbDEXAOcKmEtKKmm4IsYg15ycsa5rPYDm0Y+muT1wWzGt
# DATA cxZFLj+6v/bg8cbjbZqSneWtB/Wd8GI5Ao2+60SBCzIQPsG7nFxbKDhQESGG6FU9IXrKE0BbkfgSnv1OlY/MFARhIQpwfYPp0Z5S
# DATA Z6DFGvlIwMBojMEGtb+pYEUkIvgoGgOOQoyYQog4hosSo9hAY6TM1uBxhNm2lUiOLeC6c2sl/pMoIyxL4FVoI4xllbArGpUxk88V
# DATA EAYjZIKyVYSsKgG1J52R8RTM2h7kyxwcaNjeTTF94vyNawsmF1rED0Gj+GvM0MGWYU5UVtIPgPeXbnQGOCXUaEKAcnaRpgT87O3v
# DATA R6ieWdvUpR9BwCWAdQZtbGclWMcdQohzQMftgeGuCDlCI4Ar9DIJR4Z01rfWviSW90xUPEMDkV7BLPWBFEit0wVzEd4jHaHDuIke
# DATA njX1ZFJ00I+ZLTReTeVhXMCJ8nlknYByeHQWny41EeqESe+SgWdpx/yZgFRKBzBb63F6NQL0q8GO4JNqQmCBkZOP5Kty+mC/ehIh
# DATA 6x3Hh70RINYOCO5IHrS6jD+ZsCz5dgtzVL17hn7At3PkxPpKGg88Gd4hjqIN8bytyRCpxSCFnGYCvSgugTQ6l4LjqWw/bOypuNYf
# DATA lfzdn5I+LaF9jfy0jCvDsWOrVG155YL2JbcoR87WiODpIKMpnoXFYhav8wqizDAldRchu/AlvOuI8jyQ+7OA8fmiDbOTzGxmZpUg
# DATA CqbLZnQoXSrQH8qOSq0ycyXbMUl5/IkBsgf5NOSNIm9f0zfxJcQ93Qsp5klHOMN119yjpCSSnMusMHv3HOeivzDQJNWSsWxzWkFe
# DATA ytTGlV4iyp9AZtgCTkcp06nTtQxJD/Pk5po89CQO6Yk0pVKaheuJJZQMMye/WsP11Th0pbSBXvFVrMUw6RxRQpOsx5d31pYvvUQN
# DATA Z7OEcUNDMVjEaqPEcDle7BlDwk28hKo1w8kzHVkBU+vqB/kyeIjIzMd273nP8bZo9s4z058klxeJ7mVJNSicDtpP2r1+e49AVsI0
# DATA ffSVHCfT1dTULkyeSA0MOThbXNobDvumf7o6kmSUR9HLVepnoyoOeE3Hfx1L1c3Ut7KK1f4/qWR/6gFJVafodveYIWEUyPKSxDQB
# DATA sAbOuYtbxNFQ8LvhoNfBrNz8PEF2HQKgZeKhH6kifCBa/uVy4aVi+/nbp0PHs38rQgOvvp9cMEUtbYz100BINnJF4v2MlQmlOWgl
# DATA Xmj8lC5Z5STbYa/7jGbYyB1Z7FhjgUoojEz16vLq+8pHiHdVS4Gtwsm1zlpHmGvhDnEOTHjtyLgkuVl/KI7T+fXVG5t1sobYaut8
# DATA enaN9mC1WLY2pUUUsJwlmQDqgy2cOBJJ064Qg/CpPokMgZViAWKzR/FmcWFBIU50hv3h2FOsaSc2SC6rraoVDFah0C08bZQTJnU+
# DATA xaSolRzNV2o846agJbmSpCoVdGHu0oaqbyJOLKTpAw2enF0FbopG2wmEogC6Ym8inmN1IEBRgQkxGoHGBzOXSmXfLPngzxYD1oZ+
# DATA 1RimPlRX06jiOXLJh2faWdjMAdqC7bX1BxK+FTX3St9nkiKruzYwjhEsV912H4xELH6CaRARJXGeOKwlrgRSqzs5bE8MvQJMPZeI
# DATA MaNABaSSOABVGOoZJk+HZUkQOqOjtLW0ZTIcJIkK41p2u8cI1ZyqK4Cz0op8jEQV0aoWQZzVAART3AulvEozYHWJQtnUodwOLjRE
# DATA ANpuIpXhPkZ+fpKwbHONtqsMujfJVnrCCa17WhVAy8YRm8wjtVhPtNBq7iFUHA2Dk90BrWbMzstjkjhPVm8vLC7sDk7NrONHQ3Eo
# DATA peRK1NkGd6tJTXkiyP/IGjtckKC45wRFpq9sCbP1sSsvFQDILbwjgo41TE1AxM8zCA2+QaCAPGB2qUjuXO58NOnM43PzmkBIRQfk
# DATA QF0smiliFNXo7+C6Qt2yp1DDH2MwseBdNZkGGCqX86LZrSpRTvmVEJmmBF7pUjjnBzTyDdgx2jqlnGQMsj7yWyYyi6CEuEXpzk+L
# DATA TpYsftM6zGBupPaR9IYyGZcne3cKB3tnebu1Wt+sr6/W13ckP5PanByQ0WkZ6ik3vRE1WPajHfuz1F8Aq1idVS8AQ+zCDTd1lCpO
# DATA l56qqqH9rfM2CjnCpu0+o2PRdg7YkIJ7D8WZUxzg3mSPJblLBmKETH/1V+0MHgFLEMERZCoj5UoMxwDByNuDwBhE3Ie10ljxCWh1
# DATA E0+A+8ppqmHkITLnAUYdimmmFiMFGiglHAzDiyMsa1if7NfyPz8bjjn1TRuQ2YZco303NSQ3nxrwErG95PDf7reoAW5ErtGsIllw
# DATA 1G/loejkUVIlqkD7lBBfHd6bVZw+r54AVVTN2FxeZzooF544LfrWzyn7gwFqaNeCtf6Ph7hNJZHckLeaHWMuQQfqpGCgF/lBvRxc
# DATA 3JTVkUHKEjcXk4aGKoN31GJHLRe5T82DitUgz69uexIliNDbHJ8/mcl3NeAhl5owxiUm3avFTg4/n49vJrbCC5ZD6avw+IAh48kC
# DATA eefOQfFmujUP9RdzGR636o82xNkdtQorG+tvr209qjvgG/birjqu47Te7T3afsNRgu775SCfdzhmq0wgZTStpazkV2nb5DSXmRAU
# DATA bovUyyh+S0O4vMq5Mw+ilDaScT1nVUbjNGsopgOAGs9LllPMTKziDF/CnzllaXhjZVXWWEtoAdBI5zwVCrl43FYXiqlxtVyih5SS
# DATA bYfstSBLIGGbFG7cBoNQUshtekcd9B5ZxJzcyPVWxV6naVipxh5ZMriSCVxBYCkKQRO13HIfkPpiVu97cFUhaIcYqJ+bz8Jb9a5l
# DATA k4VcZChmrG9XvrhALdY4OuW4AMEpoomnCuOp6YAO2onYDTrM2OgFHEiUMHh5I6kye8k95XwTaHVwbNTpPlf+SIyZiq2LQ+NmhmSY
# DATA sLnZkLkwki5MrhlKoKleWURAl9jN6XQqt36DU1YTab8UY6zKt21opDQwDi0R55TGba8pVy5XJPqSCGCmz39SVC/a9bCiycSTl17v
# DATA shgjDsCHsKMgr6xnTKWFltdN11DKFmVGHafNZYk5tVYob7bjmB1HJUEwWCAeeDriN4y0+I36HMQT7EjjQCymQWfTVurkDP/kRExt
# DATA wiMnl19G8aIT67pmy2xbbHO1gjvyrQoZ/x2Yrsyi2RD9HbqhIOQ4Nnii6cTaYviONQ5wjSLCIP4q7v08Cv4yuHf37u17F/FGr6+/
# DATA a8hC2ikVPDl6oIjuF8bh33rCwGsFIzSg3Ly1W8n+XfwBZTTJ0tdBLEnlUQIxSTls1iyHTXOaHAdNe/OijGlE1zIf2Mrj7Z3W9uP7
# DATA 2ytba5sYIrRVf7xd576BOoSKFoxjd6Asei8XDkN2TycExoxn57gkS2a3Hy9qqVheSqZ3/k9rpsmhWqRp9Oei89pVsmzsDDGhgTTN
# DATA A0zmQFurEy0VhoneDRgvyhguOpDoUDv29nV9/ij49eWiqPOdMlMC5FLGJonIwY1pyIY0G9yApgNBaa8EKwwqJ5LGjJ6IM/J6fYUX
# DATA 8l8/XttyT8tpbUg4H8DUdPOAddj6/gtnLaTXvDkLMwU+LfndPBFHrapqMx68PIm07BNjCnqIN4fL6WlGTrXUSYVkzjkWTsJ5TA6W
# DATA EDii8aTFvLbFjDVORiYTuyi9RLJB15qTPvAJ84DLbE6TLye3hAYTUNPIxaM8BFxnMjkej2kg3qXSkOg92PDJpNWe93ixrG68ty4W
# DATA /mq9df/hxspP6qtitMROB8I6lgr+82A6xh9zLp37cnvq+2nZPVMoJkkXOq2e3Nzd9zyPZqbwo21QP8wbQTE9Q9yFPAFRGjNXMw1Q
# DATA seR2RTXTSDHHG+xlcgamle7LHEknW+4U2k/zJZrKY8/7M7LhZa/uHIv4u7BqXd5KdWF7WJZV6zvKSvgq7MWU8TSOxCyKL/3jN/HQ
# DATA Z4QTyWiYOIL4bLo77PehvoAcCipz/+ltPj6L1tXZEq/eOnhJ6+TV2BKt7f/KbV/JrffmzcJJ6JrCJFL2rN0JWWZSqNFHLnDOmGVR
# DATA y5+t8vK2t0vYFTItZd95Hi+vU+SsxJOmU+TF7FcXt4u9jLkmt9EimVUvQ/2eDKlIGhAse5l9L8sAx4UrwxqWk//1NGPhhQY8xcRo
# DATA wMm/hPHscmYkmSmQa3EyLmfm3bsK+9Blc/Jd25YybEvfd8LCVEZn5iskupqObQ2jI+jr2L8UFE96KhW/h8MvpHeIq6UsuNUVdfyh
# DATA 4Xbusx0kTyQIBqF0pOQSWyOnlOGz41oogU3C2cglOeFKGJfCh0kxd1VnxlxDzyGRliHDhpHJEXUMjNgeh0p70Dkcjmc7ca6ubdVX
# DATA AMECfUjqjzZ33tdxlD0JD3ABW4ZllVFSnYSUMDojRH4EiCsaoKxYz0u0GW0l4LSrYmQU6Sgf3HyhMFsbPzUKJZI0wttlrLI/cNhu
# DATA S017tcueuuWldXTj0fJaQlWJduv8CK6kSe/1J3RO6kPsdE0UUGE8aXnw5FlEq4acURnnixY1Y4oYeDR5CiM/c2xOP77qVmTOnERf
# DATA EDP3V4I6WvWfrm3vbIeJpUiqG2Y16aoXYn+W3qW3b3U/SeWmx++yjqkZR8wTg/a4c9h7EvHJlstCt9tgOOhEb8oE9IY67dVgOkDg
# DATA hEjX2IOsMe0Bx2FEYEyhxDF7Y1j22smX60tTyaiGXdDF2ig6l44mwRayQRKcK8D2TOgITzGXRdZykSpwn5CDNi+P8FPLGUw/n931
# DATA EsFxtYYfGCOhX+4cihcL+F4xAwPcSuUmHuGtQ+vvPYr62uFkMqrOa6D36u0FCnXzPQzTLJdBZaxhgn06pKSFumS22wKkObHjd43o
# DATA xCp4Vgmaj8vglzmKKDhTiKmoPqkGDcsdRFVVdBTv4QhxgcTz++Hi0uuVBfG/xeoJXD3FEBlXU09MB944ccAiSNwqj4f9NPcSt6Th
# DATA wQEFNp+E3XEP0xGTkbIsdUDDkdQfnoRH7WdlML3DQ4sLR6SDfFbm/oa3w1O3Aoo57RxGnQ+whIkYO+hquPJoFaVLQXXIU/Hf/QiQ
# DATA FG7wvOvBgFGYR2OrkJXnqcwbxYrgPoPCuPaXMtwcU6KOK8MP3lqoLhaLlQ4CMxSKzhPiFiMniAKFRANNv4tMngOb9QXB24BLiQuL
# DATA SxSMOp60RtG4NwRPunBpIQ5PT9M2VxjxhpwscYybCewBRzv6aluoT2SQe8KJiKYlOc8UHa+bxtuB2za+LIMlGIJBpc621CZkf7be
# DATA OFFviFacqregSZA9ByZL+xtyF7gA3TRXtkhT1loLScdVSTH7cnFnxUQHDQO7jDyzmABdrC5VFhcrPxQiyqg3iMIcTEEZPGF0Hmys
# DATA 1u8/fgAPH4nh68G5bdIZ1RZCHEXJD8I3FqpvIMO7c+d2VfxnfJ2fdkdIxTIizsdv9DChT1jVF5lWHQ+VTFmGMNjqPPyrr9HIVOdZ
# DATA D2x5r9OYySbQSOmSJFmY5eC101k8mYSpshSmxGHBVe9/N+53Dvey/YurCKZSSFKKY8J2owCS8+LpXtGCrKAvpy8B05PqEWhq1DKV
# DATA oal6/xwa1O5sjYI8nNm6Ta8iKrdN7NSNbCJkURtSjtGeMXl5lXf6cYygQjKpb2V5fDCF1bqJdwoS+g4UBq2WmL1Wq2i8WRH03Wrz
# DATA K4VQRbgDzRLqcq0RKn16WcNAE0gLuveHBOUz4UMPazK0/WU6jhRfLk/Hfb7Dp4EyAJPjDgZildq7lT8lHlUEvTB8BJ4kyxy0isxr
# DATA Gkdl4Dv6F5VEspGLeSC3Qh9mQzNjZMplIF/xNETh1jZRBSYdYAzp0nSytx2IQpToETkwNeGuNUT2eOgey772juw0pFTUMyyTrSrU
# DATA OTKgmGAP/g6CGKpdj8WdGE36+Cz+gadjjTgFvyo2mIKXUlyUCfRa606PRnHBCzCO5ZKGA78aeOb42+ST0SAW5NVqx51ejyGmWZbv
# DATA Z7UwCi3FLxrd8WFSsokZQFcwfZ0cczF4+gq8nOS51DRi1QKnBSVb2wW+mKi5cttTVHOhXnUseHroJVD8rCHm8wJ+VxY6einVadLT
# DATA qRlzgcs6gzokAJhq7WUm3OUZGfW54M3uKBn6NhpvVo5colUG28pokIEX7LYFLl6+Ys0hTQATvwd6zlHgXwZhZrZDcne391J3fbFa
# DATA jUWDSli3KYYvs1JlGQMJGo8Qz6se+mchHR4JdeWEc2CoxbO7KzdFI3MyK/wTE4tOm928CzG7Wr0BVx3RF0wX2VVfnBHNaoq14ydA
# DATA 9JUzdEqziunrhNwrKbU9xLRZfpTezbZ4eom1o7fnJHBSwi6R7IUaTmmiaCw0sys0RIC0s6VB7tJv/ipmS4tfblc1qlHaPMmSTUu5
# DATA RNjKJjmNuSVEXdGwFpqNWi1sUqsF67DV4hbBHMe9g8EUgRUL8LXdr2yvPdipbz0qBfr3O483zUTzdJ3+FKiAUsCpWG62xEnsWOta
# DATA kv4vJHvPXdr5k8SF7eNY0GodatGunKBhGT6JRuNov/csw//Thuq10vQqUMNciTE9zRNH4Rgzortoz+lSjWjR2T8HZ386/8XZ52d/
# DATA OPtG/PtlcP7R+cfiwnPx88X5/332eQDXzz8Wj519e/bZ2VdnX5//5vwfxaNw/7fB2Vdw5zm+/PXZi0pw9v+LZ56L4l6cfwxvPz/7
# DATA DMo//8h6LoD/Q8Uvzj49ey6e/Ob8V1D534tHvjz7OljeXCuLq9+KsqCm529Cuz45/ycoSFz/VHz/jfj1XLTAafBzbLAo/+yLsz/i
# DATA y1hAxT1lkw53eWWlvr3dent57SEPyL+Jsr4Vjfpc/P0KSsvVb670T/jyl+J5qjQwizv/NY7IOzs7m9tlPS6lQDz+LfbiE1HkN/z9
# DATA 1+I6vfaRqPA3/tF7DqMXmAPlDMf5r2QH/iR+fiSegin6FzFw9Bg09ivVfGvMzn+VGDN0WW+9Lcaq9Qhie+6DwWjt3eWdOg7d/0yZ
# DATA POygaPcf4Kec9m9gBMRFoLzn0F+ysmDnoBF4yejkwr2FBdH0/08WK0ccfz8XDRc9TjRYGiR1w7GhDol+e/a781+JuSUavAhZBtg8
# DATA HDQczD9yq36H/f1cfF28F/ykdz+1YTo+wNOutKXzO/HlC2jnJ+K5FyW8i9V/DYT5Qv5+zsOIBFgNQL8dV+fZ5zB61j4a9dEbMNE4
# DATA pFBumsUs/h+qQbRKkOrvgXjslmFln4vR/AQr/kg8jGWJeeNXv+bp+vr810DpbgFIo3/Cnvz67AtRzJc4Eu3pZGi28jSdKUs2iC5U
# DATA mkML+eHsX0XJME3PBZd4kWAcnpXCk/kFUiCsxF9mLGvx9b8HZ38Qc/ILpO2vcSa+Ek99I8jnxdnv8Q7V/RtgZ6Ksr3B6JZUJrvYr
# DATA UaRoAtwV9wRRflyBTeMvrj9/fp9JX8hAx99tHQvic+/OHfwrPs7fpaU7i/fkNb7++uLSvb8IFr6PAZiC6k1U+X/o/N+4cWMlGk8o
# DATA FDsK2EkJpHDOK6uN36RbjJ4GW9ISJx29KEwCg7Z7R3ieldpg+ZsKIl2evAbnJ/l9GM9hHBFYc/q9vYAvw+FCPjJWhWmRUl05Vl8F
# DATA Cx3B+WKOCmTpWBZIZ+mSZdhq0cW4FOCJhpXc4igwiON+4SYcDEoIcsphufvtXh/Obcyka6GQRD4HHil43S+QH0peuFkXBwHgvILn
# DATA vjj/e+a2wKqZV7I8BsICbhzfwoNiZySRzZLhXiCzFVV8DEWJp77Crf156CLTGwK36HyhEXJPwA8R+gKJHCE1Wg26JA5r7dEEejOc
# DATA TuAiWRwVqvVdw+0FccTJLtAZdrOyyDkj5EHSrhDGlXRm1BTYGrV748LhMJ4wnIe+VaLkQebUxbVQ+QOS95V8k+0t4m3wTes9oQgh
# DATA PKwaRRZZXSMKNhDz8TxnvWrH2IMTWwfxEsXOPKKoSfwd7g52x7sL4UwVLR1YUPABIuEtWsqXQqQIUJgD4RHEaRYfheyB54UX5/8A
# DATA xAAC5qf4iqCSZJ7pkYEkAb1KQgAsLizdCW7in5kN/vck7bFowBSsGg8iiGy86FtZip0oyb0wRUshc/wShMvgUe++SvW3FbW76AkV
# DATA xEOXHcHUR383BfcYcA4HF9ppzJi1EsUYbB9AQxVFAC0idDHH+A28OMVVUk3sHYPCv6gm2rpKwSzMB8Jndxd+iMa4wRD8HOAb+mZE
# DATA AzSpvHHvDjrYIKNQ1cpebYhStrcfymiTOOhixirENO3FiEkAvkITxs1/UywTUBOJiRz8PBoPZVYDCi7h52nFqoRVe2F3GMWEb2Au
# DATA m1A6Qs7sCawd8UsvPrsvOYONTVSeBKf0khFIjJ8BWwQqcmTz38NaANqiE93zbNfNqyhf8QEYB1zlnr2iYHEhPWZoC7HuyaBd295z
# DATA lXP18vN0gbmyz8BwDgIJn86ZcNT9FHYpY0QFNxBXnuMR6HnibJKDU34vreCEUiRLxH0iARAfwCBoyQ/8m7bIn0sD16sBzJOEYYiD
# DATA veHkMNjaXsYFW19Z3V5+U2xQnCLnCFwE8e7RsDvt9xAzx2BXo+lev9cBROMEEYhbgo1Z9ODjN8zMPCWN5OvilqSnURtSnZD5N46r
# DATA skzJL7XDsdG4V2pOJZmr8t8Sugi9b8B2IKbhWyH7fIzCzsdSN4YKO5/Qc/6J9MMEc613oPRqQct6l7wEnLGqdCMQZAqJVEairAo+
# DATA BpPcmgxbsXhw0I0LWKFMDlaj5GCLTUg9KQmjMhg+LUjaqEwnnWIFfolWHI0KM3gXyntfBah3+5JGgY/4PsEPzur/BKf1b0i9+fz8
# DATA H1El8dH5b+0sSJ49UAWRjI5nC1yG5StN9tLb6uXEOJ7OCExZEkPECeqYD6GMWOEhGQ/nRnA6+x80dCgy/R4bFTuyF3IUJXsZQpZS
# DATA 9YgB/kjQ8NeoFfkyTDTd4xPs8wI2Xkj4AcOYAV0XQsiR1TkUO05lFB2R/aj3BBJ2wk8WUPpdnY/KdP/AUgzrCeWhlLXOw20L9uRC
# DATA eYrP/hcquz7HzfVzS9ADAdCWZ02R0B1T8fof8XCjRhXlREOeFR2UCOkjSz6jViejhj1mExsfEARIMUA/F2seB4k4g9Pn9mR41Otw
# DATA Xe7AqXIsWwibP/JXK7rmhp1mzZKBWIhlxSlRcyMZyMZZrGzSSw8lTXR75PTTjUKzH0afJPm8TIYkE58SqiAkReIDulgnoO8cwRqv
# DATA YfQduc4jDPF+71ktrEz6cTn0zCbCJQ/jyn4XOH/BrCR8uheiYUmw9Kh95GbNgmtsuEx0zHhivz+ND50wQKgvPh50CvIZ0YfBsGBE
# DATA cw9j5ZNPk45B7rQuIVKxb3QBuRtKjKlzxTxawebFhaNocjjslhgHwUHgM1OU0wNWdJnMRG6cCOFK8lB47/Ybdzy3gZ8F/y1YGC68
# DATA /noWj11d3zbbXBW8QGzlf1DGDuPoB9x0bX1NMY4AbQTSVoJs4Z44UzmYY6YqqUJIK+xqqCHFJIaa+SqxDtjpBweFsNEdxM3dQXgL
# DATA u2l4Z8j5ivqYkRqSYCi3VfGO8tGLxke9CYXeF07gTqvTH067+/02mPRHPbJ6hwgYQPNGXgjqIU74Q+8edIb0Gr+lpi7lVZkCgtpJ
# DATA CSfcRkRHnOTI0zgQA41EFGZvjGKVPGTUBJKfetpItv0E3VHEiAKL4x9j/qHyd1AhFUw4MSu/xNk/A3Eowy1Rkdguzv+BBPiv0dCL
# DATA +8/v2ADyDR/oBA2WlfrsOVky4ZHQQYYz4f5kXxmeJ7dI8S9I0p+ffSEqA4vVR9oA9wlueMZisOpndneZECKL7VJpEKJb+dmwNyjs
# DATA hycfnIL9/Al46ZMrSskafpndo4Kwiph7l3kNOJsbUhtSUCmQbCeHIOhTwtlUDFYw2/kRazECQI3EoOPQgIas3NotN2/9WF+pmOCR
# DATA zZOlEiQOxdJmiy9pKltaNJqnHwrOgP7NIQdIUGvDW/j3VoixEEj1siNmmlic7X6s0UHtPVcXnnhcfp1/0h7P93t7OhXwvLg8b8mF
# DATA aQ8ZsqLME6S4KFV9S87ULQwACW+J126FyTgQO4zMyDvkajuMvomSY1JH59eeOD5iwa0aspRbwMWIurHYYt7mlmcmTjKcmMyzhhkk
# DATA I93iaY3AaW4sU/2IhYCl6xR9HhLWeVTanaOo3CDibTYU4ilABXGBs3mNQ7SC66DLwx/hnPgxMrs/WsyO20RiATU2GV+uNdr4RKZG
# DATA +wKLSfFAtD5/hkfUF8HyyqO6UvfGaPQWm9ko6ogDophE0pk8izrbmNTm76ZD8G8MQGfSRV/HzoR0M/Fh1O/L+6Q/EYJge0S7GHZE
# DATA x0ju7gIN7YpPaERO3qCLN8xrr8G1117jFhr0QcmpuMH8NyzOS1q4FcogQjtBath4POhNhKyxakRCbEW2IW3n4bZ5Rt4dLO8LWabG
# DATA EV/lIYiIEXvYBRwuzbXtDt5rw27hfRZ5k9UYDskR7dmBQAIhJMWHQ/Hc40ft+IPagpDudgdq9Gs3BKOjMb0V3tgFJRFvVPfu3LnE
# DATA AOHiyTU8cmCMQRHrSgxauw99auxASeKtjcFKW8jh3fa4drMs/hcs3C4t3q0uLFSBT1ld3xKEJfbNn0fd1ajfPt6OOrXb9+CpTVDK
# DATA x3AYqE3EHovlr5Fls0mjG3XvH9ew8bEaWGcsPKExl4qKyRUQI7EkKJJlhCo9U85QQAcYfwH4JqTemxyqWM2xlGQNX9WGEcphaqXF
# DATA T9YbWr6stKtjIAtlerPCRGKGClRRY/AVO23muhglo0BuKWtc8qaUaTl4siYzKyeftDj/dIyD4r4FSquRP7TEcUdVA264MbvarnZF
# DATA WpfbFUvf1a6gxqttR3JDm0wf2IS78ujYcpqWqrrZ1Ziu6her0yAho2rjBNquSGFQlMyn0HbFFKH9BTvhqSRomj1hUdMs/9LdIPKu
# DATA Wol5YdzUpi2+0k7ocxRmMEkD2ppcnCsEq5g8K6aQDK87WxJ9NfhJFI3QUinxiwK5FeOJG3J6Dzr9KaCdB+CZsTechHHQBzQCPpDE
# DATA lWSW9EY46csgUl6WVWMwrdVMwZ7cKdMYXtFCQZGXvPUsrEvzGTtdJm0EPEwWCKVf2USCrpGEedKPPfncWX4BPyUCbDN6grKLdRfa
# DATA 7MN48sosZF749vwf6Ph4/t/JMQMPmGichwOm2JmdFEDkhi6qbFiNaRbfNG9BS5o53MhneHf73ath6054WluKkUt5X4P1/WcEWIIJ
# DATA XFlFRiKZePlJD44rBj/QKQclAkkU9IcHFcdlPzz7V8OxRYxoVRygDL9GhOTTuUcjarvuOet2Q9Mlhh0W0cVmbX2tpB0qxP/Z3A4R
# DATA u9CRmpFKLd3pcvH/RBfF6f7T1sG0Pe5+h16A2f5/i0t37y3Z/n+LC7cXF679/74n/7+dCGzb7XGvD4APMRhaIG8o4xA9fvs9IcVi
# DATA Nl3ejkqkf+8NKOksWCLGlGD6OMsFcL8zmPQv4O8XH04nPfUCxctczAOQfwN2kVRwocMORXjN8Jsjtz+/d5zY/B1HuTt3s70uosGT
# DATA 2snNm8NYJgkQ++vDldbyQ3SZXzEUvjP97LbIo9HYx8BH7DOyap5/BKdtHQHxQtrcMBxD/PtbuCheEdP6ZuDhp/tC6HoKOFVnn4KP
# DATA DMYTfHL+m3CmD58Ys5axHcp8IBKC8LCHZkpjkDfRdmOha9lIv2y9hjcrT9uCQcvBvntnIQ+gJr05AWX1AFpUTE8o4KlkcSEBs280
# DATA foeeqj8b2Wh1urAPev2+CySpa8kyp9mGNDplagWTtOOkaqeT9JGtnwZTLFpfP0YdOpDD1ypASJCJtnC/hCVPbDNeSx4Y1cj8bZaP
# DATA Pc5n7fuvZewbR3vD4aQl2WlBDFuJVWSdiTgeiUUmJJphX0gyNVa5JFS/ZRhrWQJIQNNBb1JLVdAkXkR8WK3K0pRH9V4J7X1l+WHk
# DATA pECuP5d7xVF7/AFq1uklQn0hsIyQNY87iJYnhruMDl4/G+6JBS46Ddh8o+FT8VJ/GMcwfP3eB5FUVIqz2GTcHsQ92PbwYOlqHsUo
# DATA vrzakTkBTF0pTUWGE4WL0Nm9RTPEqEkdIrRHqQpNhVgAeSq6PcrKOjmsox9FTab3oBEsUlqr3UGq3tAu0dQcAqgcj4oo5EbAOXPF
# DATA Xtje60eGlnFzGE9q89N4PL/XG8yPj4LyfpBohlVNmooOEaHKUzgAGWo6Q1uJHvHGggophbogezjqS5VY4ilqckhrqYJ5zq15olZC
# DATA 2ggUmmSt0p+HtzIK8q0ycc5gBSiUR125QZYCCloWTeMwhEgMnziH86+nh73OYY1kpgr+KEmpzEwcJl4nZEHMPkXSEG+lWJq4Kb8B
# DATA CKO9pxNO8P5T8RDWUAjFD9vMIC4kdnAu0N7q2aG5RmONfE4i5TST/nh4o4KufDFsB5SIZBpDXnEacstCkVEvtzOjRE95Pt727z6R
# DATA ih2fvuVo5M/YR0rwtDel9GyE4/2JYoHPvuExlLYQNbx8oSzGyHpEEKX7kLhkz4QsjDUk6qkZ3eIIR4drS0fpT7FbJFqqi+C46QYW
# DATA 01gox49kR7q9uD0+agH/BQ8KJlUkOnsPLPo2QYasFosxQE2bZ+vzYpcy618WPEaWL1PJgWwBOjdQYUghuBIsByDHCQ4mUVLHgLqK
# DATA frygqugHPXbAN1hG14W87Qz7fQZYKpdxN8a2EW8vlwX7IZqrIS6kZnTiHu4wkFZkJKjnuLbc6UzH7Q7aLhZBW0YLR2cjl5yqWfSm
# DATA zpArzXgBJsJ4Y9b6Scg2hkYTGyvOfUdivJ4eRgMGm+fgsXavb2gu/Y2xW2+aVDO4RM5VnEbyetmiWzh7If9CLN4XEP76qU3bZ5+/
# DATA GZB/Evo0fyktsKkiDPIDviEvfgtFgJkUnKLRA9ICo1Uro1C0x8vckhg7DNcAINQpm853jtGWE4nM+y7TUghnCHHArqkWbdUB5nq1
# DATA vpUL/IuLoS7FFf7ZWKw2FRaVvFZdbILaFVD2wybpEc37JsuUpTLLpGAxLmah6ZjNZ4m+2unt+dnv0MEdqChpGf9KafmLCTe+cF5M
# DATA uyOggw9BpT/sfJA4l4EjPEKYDPgEKX5ttFa26ss7wYf0Y2v1vS35fX3j7Y2HDzfesyQVQu8XYuN4OgIoHIlPsj+G04vj2IpY+Q74
# DATA ydr6jol9ko2FksRDkWkA9ButtQfrrtL2J9Hx3lCIR2uypYViNiTLhVrlR2gxRoUN37OPpTBNxpiBAkycNsXFAvxT4isArNKq/zRD
# DATA M52QBTUg2ctbGBKDmQEWEyohBgUc8R+Gs76Zzv++RTSE83/AiBvilX5tVGibPczlZBg+LmbPyAC78ZsczFqV0cG0XWAw7z+hWu1X
# DATA qTo0TwelRBH+udkYKFFNuX0ArojfkQkgU/+/uHD33p3brv7/9YXr+P/v5fPqK+rgDRnIR8eTw+Hg9tyNGzcecup2yAREVCKd1Cqw
# DATA TjjVO6VxxwwHCAcHeQ3Gw+nBIUqESmrObRg4bMdgEFA/j9odshQA8AvqMWDLoZug9wVkli2ICY4n7wjW2L8KeAEhQqrv4Go1oWrT
# DATA jQ/AMyxrA1Y2HfdFXZUxtU7WyY0twW3YOOZUA4j3GLVohwfEJvbeYczzOcpOjgZ1tte30NVfSHJGjoS5lYdrcGLCOe/DBJPKRUoY
# DATA 4dzKxvqOEMTqW4C1tbO18RAft8UQUKaOh/1wbru+9e7aSt0+gzFIHVKMUiPOPV5f22ltbWzsaNnG5yw2t/l4C1J4QCLSlDLLTxZF
# DATA zTvLD+rbGCKFWgzO7tIdPh2gIgcjpSjJJMPQUtaLkFN7HvML4MzRG4ipZNDa3r680xHkPBAvFOceLf+09XDjQev++ztYpRE2r9S2
# DATA lEJqPDwQYx1zdpyxnGlBUIChiGj2pSB6osNjxKrYhPDJ+DDYAxObWEdiHEb0TFzi7B5SLpVidIzH5PbTgMlQRoLDGqPzG1FcDZSa
# DATA rR5kfMQLrIyiI7edYMPKo4oeLrB8FGI2z/g8q02MdIKsnWEXDlGfzGIuGyH1D/qhNIWNUd5BJAOheaJFKTgmOqkP59CiWScceThi
# DATA Rt2k5uYx0k0yu8+Drfr2ti12Ox2mHClyXlGlIPvl5NwcDEEthhGg8E/Bc/6WxVgjrK0GLPkA8vn6cPI2kIMTTWYUcBLiKKF/DmXW
# DATA wL+oTo26y4DxLVoEJ2qkJEBSR5B0hnKJDSh5sU6e9Iaoi5MVNLj0pkIvgJcEsxBLKsI0NMCDBKHGUhsCwIHk1SQIFsyH2hcKFt5T
# DATA IV/GCqmA5rQCBuRnBawJImitq7JRxWTvG0Yvmg35ILg+HbWfFRZKOBVlty96ZJrFRJEV4izUlhqPqP1aTZRKL+IyxjkEpzQIUdh9
# DATA trBQ3n22uL/77PV98eWH+01OmYbPFsUZdGmhOWd3gicG2l3wXL0VNE7Ctp5HLAlg9ImJ0IPiN/49bRYb5aU7VbcOzkK4TFnmRUFz
# DATA vsx9mNOQ3/H5tFIpLncj/66qw3CSvMB2jMfnEppaf6pX73qZvUAdnmcsVPuEoc4UpoeV9KYqprfRv9KRbMV1h4qd9aS0F6N+xNFW
# DATA esBGhwiTzt6f/EjIAwy7PCXoVg2xWW+Sqyas3JBtAHzDM1k8b7Kia6K62M0cizoCufxgk+YirUXp+u8BVisxdcG59dt4WpeXadwa
# DATA OG7VpjdNox4CdEcp8HKPp0cFVWgDC2xmli2YQ2EmjygmU42ic4ZqRC1YqHpdPty54kxgfTQpguVF+cx1e/Go3z4O2hhR14bcDMGN
# DATA hYDBBm5UXP+DbJI1vAITqWyFqGqQst48EgQqN5I1GCvI24RkfStYlDdWxNAD3+lHgwKNqy+DB5Lu9gQzaljPcuI6Jn88YGMVblqn
# DATA aNwh/ra4sOB5hwiAGncTn5k3a3GbFBvborFk9GVKvyGZZdXPQp1Co357FEOKE5wt8ZJFlQWjnn1BDvEhVUTy0FMgQm9LcPsqJnoA
# DATA EeFH0JAtSV1GvfKSud0nt5RTwc47fUEKljxkOFlKZbEgFmL8EuGjPzxgps+eDrznQs5USFXkycgpuQqmvEjmhMwbXbk2QMd7heAl
# DATA itOl5EjGdrH0aywDmulmVPj9ftevXn1va2P94ftSp2opW+s/XXmYqWxNIBQoUQz4ZDJLZtVlrOp5CMqFxsMpwYo+c6dKT16F4Ipk
# DATA 2KW6bCUYJb9ffYeCxz2AA/IZK4FuGiqCGJFOH1IY73ddPyiDS2nV6n6X4/qTdNlC6i7QAYjPVhDnMdFBoHw4ImmnEDZARqC8epPx
# DATA Pu7g4Wvvl187Kr/W3Xntneprj6qvbf9NSK59lYMj2uNRjGiiVwKdQyBlFvyiqshLIlQRteF0sl9+A6JRoedxLWQ3DymDcJuk51Gy
# DATA W4zGxJQWGevTJppcVLm8uVlfX3VJMdXBSg03aFSppVXXAT5l/EOGoCbbkMQVV8ppyKOlPDvoZjFvyeIEDmGSgLgHR6ZsCjOYGOWd
# DATA k+hWCVYml0XqEOPgpHJCZoDf70jxAoFbFp9lfpU9NKY4SyMklSZG79DdTVt8roizW+dw0Kg8Xl9+VwzD8v2H9TCVBcu2JKdmlulr
# DATA a9VcBZLu9e91xLTP52g4lrAiGPRkz/KR4AEMgYR+g4CZQc95/AYdJ5TKdmtte6v+oCALkVgbqVEsOUZRnwCmg06bDhpm+Qz1YSm2
# DATA bKMctT6Oog+kQJN4v2y/73QR1FM1WQ6cNgr20x4aTTXgZPeYgoHxRYXhIPttlgTtEf+CMXmCTm+FPeTZjSU6sKgnGlV4bCykti4/
# DATA AgIwPQSu31wOg4els/qM1kSDLp9kYJAh22xhHJbhA4waEA2C5k0GpQ9+Un8fb4Xkea7HeS866A0GKQXdrz9YW89dFKAXUJtgy0dA
# DATA D106KN/wJnlaCLngR/quvObQKw9U2Niqry6v7NRXA6MNTdyDxRMNLhewnYqsvhDHH8GjYo1pZa15visBoZLnWMugRafXBuUxkcfv
# DATA iyoA1PHJzL1cC05kjZS5s6Q4I+dllT89qfZYzKEshAZPlZfkoR+0ylAV5k6UNysH/eFeIbwplRqN6r07oC/Ch9RT3ppjIaEk3r69
# DATA pKHDqEoQP7nyDG0CgrjYqgR8J8HqDDMrvkNHHkOMx23dw++M8QY3EjJrYBEN4/VmsXjlB2UYC70HGdJ4L8oaEu+G5EuYfKnt6WW2
# DATA qLRdJ3W/ytiGGJ9j0htMozlPoIuRwjqd/+dkn+bpiNBSkTYrwJzhXCS43d/uxjcLb1WjZ2Ac241vFd8qMCRMq2mgxzRvFsWDNXi4
# DATA crP4AztrNRhrKo+KVb/OR3NW4j4fAp08FaT+IfKVD1nK+1AHRn4IGEtvfRAdfwhbJijJIGb5w7jdn3zYjRE6ADrTWGxizWspoyyX
# DATA GD281DQ83jBF9+6N3TAsel8VDQeFCJZQDP6yFtyppgYoOTyV3nHXVEKQTCwYKgZRRIagzSicUPsR/Qm/wS3m7h6+QGwANyCn6aeI
# DATA GVkTV0sS6YVO9MZapP0G/iifeqqrZGxCTRmDwtu4VOEX3uodFQvt6eRQLPGfoypREEqjWmsSce0JAojGH4qJ7HWKQGO724BJMw53
# DATA F42yzU3VrSHkOkRhjRuCZ721u2cRp7i+XV/Zqu98uLm8vf3extbqh5ju5UPeNltviX3zQ/HAan19Z2354YfLm2t0bfnxzjsbW2t/
# DATA swxpkYpuoVyZ6kyx8be7491B81YYXqwDs4WKxm68u928+ZaodZYo8+EPimEpVTjIasbuXnT8V0YnTQiotN97oU0DWeUXAJZHvN7k
# DATA v6KMW5Vy82Z1fh6GLp7/cbV5q0rfmrd+nBjDH2e3/tni3m6jsVB+q3mzEZTnxb8/Lv9f0lqUeE9CenUO2+N2BwKsEZhH/RLrCZ8E
# DATA Bal5EeIjJiHIbYJJ6bdxMd1eCsjH0brxSi1YXHo9S2RVAt0qHxcDztkZU9R3O54Qknsl2DmMlMLWUt2RphI8RwirHd0qKgDDx/Kg
# DATA raWWJz9xFJZfKXPvhHTD8AZAjsjGwiX5/ZQPt31A7J20lCNKi/1UCtoCv0VG8OBoOgHv4+AhvoIY9CVo50Cwowk2GLwnyElA/GxP
# DATA CHg+mLQPDNP7aBj3+Kisoz1J5NmqP1pfXoGUU1v1zY3ttZ2NrfcpL/BkctQezCvUm7Jqrms/S8VGE3Q+7/wG2lTNyWcU36o/rC9v
# DATA 11W0pzTrsdNKQSueQpmISex0lQMhlUz3wKV2HmucP9EVn85Lz6B5mou3lFtHC103aieul/6p4QRPOGVx7SRc7sA+BGoRcOCAgBTA
# DATA R30y6HL1t1CiLUHmdlFueYUNhFUQyMsduBZ6YnTDx4IKy8sHnBdbT4F5jghP6U3D8ZO9dwrKycNImQFC2DiKR8NBHCVOoHydZKKl
# DATA u/fYkwSOmGquYfsTj4NVXD9xqQnEkbfRTKBgk6iMbVjl1gXUy8tQjFgK2EcshlE92geo1NKUXHBqFU/w1s++Ig6ZP9ntCp4u/wE+
# DATA 2T5wojXHdp3dcXsfbC29GMvD1JqJh0ZiR5epqa0nL9NxzusAfQEvdCvsi68xQ5JPknhTTZkJUyDyj4o1KGLLxb/Ft8TwmCXP6MS7
# DATA 9a1tITUo5dsYz92TqWDdhaP2CBBVuTwJeg6ZvDRK0uC4AC8BnS7eef3OG7fv3XmdLBlwVexEWORl2sJjR026FRQWSkWxDgp3gjKu
# DATA DipXh81a7jTVTIuN/9jl9elGTfg4BVCYNX4cIIzLGbBz71qrGHGlJapurmHY3oFEhExVLP8bq9dC5PcTTf7Fa9bFA45l8LCyJ8WF
# DATA KBWU0sjPHz9eW+VXUbzArzlX1l8/rm/vpLcrFpdGphtKS0bMH4ldR/7iJLcKCrg6w/uNHSA8TmBzBu62+G2byESfs3RP+RXij9e3
# DATA l9+utzaXd94JrRbls2vKhxNWzaRXnx4zRUl6sAxoVrqG2mMXDUs/nw6IZRCJKqqEairXkmlUpL43FpqO0o+CRdEsZ6YHV28Uia8v
# DATA b2626CiFYrUP4ws8nWsB9YThs0x9klLUWH0zQihAD2GrXP9W11qDI8Q+IHye3LtzKjUNrGFIdkkqAhAml/IAGQCyzEboadC73l7K
# DATA JKJHa9vba+sP5ADwrgxaCsB8PWp3KoPoKRen4H9LAXvdlqT7dSU+bAvJA6Wxbu8ARL+ix3csne5LQnwnpWuVqj91ULxlQUBTBXPh
# DATA FhN5DHiGDKkvNhEE2cVYIYM3JOAguAdiqLaeOXBeQdQxdmQXnIQxAQvhk2F/ehSBI3DDchFU3pENfJ1UUfgNkjdRib19r3KlYCwB
# DATA fJKZM+VxggtSRkLQRHT9SjhgA4vJW7pSoCTduGVj5UZeDYtCKllqFpuGpkctQzF7xyM4eIV7vYEJ8UiAcMxsihrwsZqskt2rWxAn
# DATA IO4Dqzqd83kvmF4GsFU0ZEOavuhNi965qtajjcfrO1Dx2w/XVnY8ydC4eMdwh7Mn9V6yVh+l21uLRAQ2KpBDgnp300ta5adIS6Ce
# DATA 8iKsIPbpq5JcCj7t6CIoZqXXRTgCdrKsojn3onmfeOo4YbgsJAhRE8s/T5OArwC4G3VbvJHixtCdHo3igrRHF1NRLThguzAD8xWU
# DATA BOKID4QNuYqDAvEX1BtIt06JbuFi4TqAFEnA27gHigkT41YFwHDwS1C+j6Z3o2sUXeHrFzqCUEQsvmSODtxCHUeiUQDeAVUPB2X2
# DATA TNgd8DWEpbXhePNjXfhIV0dezAccsFHi4HN3ahOpIzW2QBIqo0T4EYYIkv26wtAIy+XB8Kn4wq25cEljGqnUEuShAAFShAQLOvnJ
# DATA MQuMhuRiaIAAABcwz/rAsY5V3lPBC3FTe1PSHcR0trvBBLBjaFuN2mLLxuFWOqBUEVMlHkjfODPSEFiippRNX0rAlNiaVJeHUem4
# DATA DC09mmCvmYKZvMYjLvaByJQbs8Q1btjtpeBHNVsAqgV3Fn54T2GWH2qbAutGCcd4d4wQO6gPAvf8sFn8M5KbZMqGpIykfDRRI1VV
# DATA MdmtVk+s2FZLNKG/T7ZlM2JZXKykk516RB9x9BvmOUdVhyIX1pV0hDfOEWaZ7r5nFNZ+EnG7E6oJa1iyyuN3nfgEHbJO+tJuss1o
# DATA 0K65rXYt7pxP3vF278nQLoaeBSEAvLQpwokN/4Gym9NTgrXK1vjhJyzCW9/Yaa2ti4P4Q/AG01VLNRGV3Aj5twemI/GEHhZw6GKC
# DATA kWpKcAMwz8Oz48UU7hw40/syTskDJg4sUU7CByAzRuwKPJ2kfSCQ0yL1t27IlhiSMAOUOKnfGHEwUIoiLlSHvaU7kH4EHs/nuuVX
# DATA d7iDmrraCiFUhf3DqXHDXPyDz0PxXU+A07DsWWA6ttwQ1SI1fBE1XaMvS3KpayBPJ3K20sfEEUaxRcvvGhLikGMBFOE4MrlOHvAB
# DATA sLh8cwNFN4S4jiFd/hniWRJl2nFAGOYoxmwa4QFMBjzSAc+IPwrK+l0zkGABFI+vLy2kxKnAOxz3hjXWZPwk+2LUBIXu1Le2Hm/u
# DATA WJxJNRl7Jkoh2HEhQVVVOwAp3EwsYBKe6IqZ1IC7q84daA87ANVM6ACMzw6Q9DdNBUxZxsURB6fQnJ8a21UyvJqZaOewPUhyT9QZ
# DATA IwEgsgeZEEBh3O4QJo6Xw8ibqDM1GGdaMFeWXLe5Cg4C9x9vv5/w/zz2BVKR93CymxVAvDwU4lvv55G5AqnfRd9k+EpZxT9pLp3p
# DATA HTFcncmnk3yUzUXfImdDmg7izIqW1CZ30Z1Nh6qq4GJ5vpAoS8aRQ8jsB+N2N8qxt6dzeGQ4Xk4luoZKCHP8qaNCohg+bXV7MeKW
# DATA WVBLiY5ACKFsJ7ILqJBI66g9EMV1yeaFxDqzH5vLD+qtR2sPttDFBLuztmXxhNQ1AD9TVgDd+k7pn73Jc++csxePoQ70xXCnxOck
# DATA 995axt7rfVmzTNy41c90r64LixwOg5D1z+7YJTYsuwBn1/pRxq51ofnPv2MoRzZX/qKNAgLqKMxez0PVZD3G5Fa1sK31dXpUzFhE
# DATA Y0xcvZu9Jj0R205+jVSKTVGlEBZjJlIh69TKCPMGYIAGgKEJzXFgSdl+LaR4T4EYatUWFahuMPrSo/YzUIIBDcADrnoOX7oPyh9U
# DATA yqXWxyB1sKtosa/E0ilkyorGXD9c6HVDyWjFJRAd1H5iaZcsRw8fsRUuiVVlEd4MwUwcF7d2WiqCiOWlWjLUac7v7ql2lpyiuufB
# DATA cVjmk0+5eXL73ukuP+iL6roACacscavDTqCJDIYCgFpbWIBJtmSFSwoIV34ivBBrvvQm5mzKxeqMA2ZyG8tzdiSjfwLEAPQjzPTS
# DATA RFDrMrgHOmopGdNWyEmlRbfAVmcccfQTSiSzmSVF5yESig74M9YL5LZhN8R8CyJJ3Xa7gKX4WUBDHYOajOokfhc9AklqhCEuGrl2
# DATA a+bw6Z1LwX0bU2iIGkX/se+KRVc1+lp+lWOg29L0ySFXIvG+lOR75eeIlxLffJuHEsNehieTY5QnwlWljSfA1sbKwzXdt2T6Vdpx
# DATA paoScW3AJzRsZswm+kNwwTSXaeXimjSVC+p7078TOrLRTUr64pcJjsGhAAao2xvUjDdX6++uP374EO+AXCDXH+WbUj99IsTriwsL
# DATA fhk8Y1mvbDzafFjfwZ3fXtr56EFDy0h5QmdKv2Ac1eUknN6+yQT95MQB8gQTMHuIZLi8+C5FkEsJVrjeNzbrvN69AgdzJgPUo+nB
# DATA A8qxxixryzShz8xUq/uxfzwHrRSQEdQN3ltwE9dgPoAWaTe5n6Sut9dPEng9oXNnccouxB6aNiY1rM0w9vZiRke3DyvQhKZeSXeL
# DATA RsYkBOfxKt2gxiTBAT5PV4hBAZ0KNEBPP2qLFgKc2d54+DSG5MSstQDoGaCASdQ/rvi5ZZo6JPXAn34zl5UlXXCzyMNjiRHDZUx9
# DATA NdONxFpFDFvP3ik5tMigzZfLpmYQajG7TuwyWhHt3SmZx2k6HnPkIbyjzYIXDBEtphXr1SXfvMk5L8P2E9F5dHOoqpfYtZyda1ST
# DATA tNsNP5g8yCpcM/GQC8JmyFg0KKem2a8jzz2QbMoNlSMD88MEtZGdGRM5tlqF3mAQ+YJy8TrGiTLcAblKS0dr14bLOKAIWF5KgpBb
# DATA gDkuSA4M6C2P3OIV3V2Ebd1OB2db1FZATCkYGxIujPvr94uZWjGvwC7zkEHFQtRa20jRMtnjl7m7WcNsUZ2nUcnTDc/lM/QZwLJK
# DATA wc2WP8BVV3XhFnP9D/F8aW1oSksvfR2SZ2+600JX/pJxEtexFOhoUko9ml9e65yidpnFXv2G7Fm6XEtD8VL6zEta2rMamNq4WeiC
# DATA l+qAcmyiWQd3HjnbLsPOVxW4T6zX36tvORW9GmwMIoWpi4LGz4aio+0+8ON4ur/f6/TQsQvi+mSMIoRogdYBRqUtDnCHvRhBbRKh
# DATA 6CZQl8nxGF1B4VFKmIVqfh7GxG7BdDXABcpAuSxWy3iFS2+mhoC/PLJXNsJXzjNDSrkZSnfl+UoHJp8iXbq+am2768/KrMffp0sp
# DATA 4lMlke9H/Z6m6k6o5P0OMKVUNfxMnf33o5o3tfJ/Lir4XDLuVSrkZzgvQcC59dCF1PCZBHxVyndD734Zjburt07b0V/a7ywXNnmG
# DATA zro32B/6NPMcVpoFF64jkQgBKHcZ8eEF9dxw3zQh+LTrM0iueCWKc2wFa89nk/AVK85bfhu9odYkKjuo5lTHoaZJq9h5yKIuMV9W
# DATA q2Nr7F0J3cCA9GvGSPv3b4pSc7NGGyACGxs7HI9jcVH9BAtif7Vx39onTRwCDGJura2/vdF6WyxwLg8ou5gaT+IpoL6+s/W+WQIS
# DATA tuPA5UwT7ekwSTqHw9yFzv/2+rRzMBjEp3tu5oo4+zeduIdy+3x6/ivMy/UR/LQ8GFLORTIlYC0DZiKX4pmU20IAgPaVZVi6oytX
# DATA hTcxorAGUYV5Qn5maqyRllldjd99e+0P01TVGmRAmxKRflKeRs/0roYJaBAvUAvEj4Sk3KHpdX/hYJ4jRev+jXdlYho9TSfq62mV
# DATA E9ucyAJPVYiHeIXv+Rfw6e7ghgoBSG+HL6u0sTElOhT8SB+FvPUWL+TqIxcmHJC26sur74cXacqFjmWXOJ5ZDvZMBWpyNKt8paZn
# DATA 75KOTiZIg6d2ZFOJKBsQCtSdWSejS1f/anCftMpQH6XYRVz8o/YxHLcw41I7GESAGz+iLDE6z1JlbqZ2VtEzD2jNT1dSRSOfkmSg
# DATA hF0sLp0Nfkfc+Z81M7ZyrEFWuSrk6oQ8c5+ffX3+64B2UtlqSgeTj+/qE8xeW0hWJWPrMqyYEuDRz41N4+D3xZZT6dldrrCE/NN+
# DATA IYJmbI7Wo7XtR8s7K++ELzPLnFgJJvlfz36XzJb6BWZKhXR6v6QUguGMSZ15XMtj8pwl6jlm12whz190qs6H6vVkO0k6/WSnIirO
# DATA LN7NnuPkfzDS6LgOm7PT6WT7F/gtA3aiEQiJM3MUeVt9miIuX8Kwk6mN+k6N4K8iShofPQhDBoIIA9Swd4O9Y4oxHQ17g0kl2BSD
# DATA AIHEwSYqWuYH0QQO2Z5SWdkA0anDEp5vRB1BZziCvGZK0dnttQ8Gw3jS64AKczKk/aUj06JfymSfYo9vmRD2+dWgxnKYafq6NC9K
# DATA kD/5NnPNhMOhN6Vc4fUpPO2bVMYmk5bNXSU9J2gZFdc0KRiAv/3+9k79UWtzeeUnkDFFejaJg+Dm450wq6fevKnGGljBnWfTXgaD
# DATA LhGAY6R//W5WTTj+szK2GtuUTNjKp16vwupS6j0eODfgzUmEfjn/kFwSFBynpOL9qBeLQTiwwX8SKqXUp1UOmEHv2TbiLxbMHJeV
# DATA nUNKiXjwqPdsbVCyEmBW8CXkVfSqTA+AwACtCb4am8oZ0AaCtYdXnOviInaDAUWDl4J2t8vrPZ6ORKswEkS9WPS8A+gtfDot3E3Y
# DATA JD1lK/go0fYCxtxzW2hIOH9owZ9WtGjmHSB2eCTKFMWwqjNhXrUWISESjPrHMpZMLIESYog5b+0Nu8c2rgY+pE6cHntENOi2JK5g
# DATA AZ5Ke4jAFAvhCkFolgEQQ2bElICKHiWlpwALYrGEEIuIthDmrfphNDiYSIkbjFnQb9ffFF/Xb8e+3j9FwzSJGFiGNeSHOHlp9GcG
# DATA xmcTlQkHoMUzwm3IgzzvM0UjrACIpu1x1GK0AGwN95bxEUxQYoJIEP/cR0BiPPlgDcV0yy7ue0h5dxZug4AlzVvh2xtb99dWV+vr
# DATA 4WkOFa88XchspOCj+aC+Q962eIfUzJAvluSIMNserhu2BJhmNG7sC+cPkc1RP6UjiEHwKYTzoOSm0P75VD/brNYoLTYUTVZYp8zm
# DATA 1bb0IEptqERnTGkPvdmU8E7z2bjghJ8Ip8Ol7y6CLH1MsXpEP6dvC5cfRiI4jua9eGsolPwla7fckSkK9lK074k8ztmyzY3tl21a
# DATA HzmyojCDCbUggWOSczeamSTG5RG2tArztHjbzrg9iPejcbkOmxvFCrL6jd8WlFHpxYI59iZaNbcQ/AhOLQX9DKosbZDcKyNmxvk0
# DATA EBBp9nDfQdhPpy3FTHcMQ4SFkiUiHI7PhPFCXwEXCMQ7wbh4xiXbip70UL1w+n0vWR9hYktfkjhx8c23OxRP+V+TKpfu3vsvRJQw
# DATA Yx4MBx0a9l3QpubUHP8PDWrItjRJjLZiheQl3a5mfrJfutTekErkJBZek/d/BvK21bjfE2GbNJ2wzVwFHafL1Nbh4I51OADT3dsb
# DATA j9dX3cPBd6oWtRr0Q/LgUQogWE6mbynpe+6IfSpLjaT7dAldkjuPxlh0hy0hDwI8nHXGNO8DT/A/QGoV6ZhD05T0moenFCKg8YqC
# DATA 6kMSNq77sQCdl33WTvc+/izMDltmTMHtjZWf1E0qN8uzPEbR48ZUPk2kAopcdEpSDUOY6/hQ1VusBLq+ZzomsKIK/7T2h5gsCBOs
# DATA 9sAfnpNrAh21WiDFtFqhzHo8jtGRQ6w//F5ZHh9MAcZwE++oTFtgIW0JGajTahWNNyE/WavNrxS0iyM6b26iBpyBhvGXOJ8NR5N5
# DATA 5bIpLTfewsydtnM4BGTjGoEco3ionSYdZAOESZdBp2IoyhIJE5+VoSXNzG7IOMjMh0h5Xnwz7X6/vRf1M+6jmS27CvAGTS8A1aYZ
# DATA 9xm9N+MJxqXkRnAwKz+Lf+BpqX+CUFXcTKNpj22sCy665Da6+dafwVl8a0r5bsithNa2gq2GXCFAKzqpgqioYofC6jiguTTzBr5F
# DATA 5g38KgaMv+Hs8HecCf6Ooy7R0f31EgWZOJMAvO9WxcFP+J1Hmn/xqGZXkqBOC9LNhnB1q85VAa8IXSxia+qyihV0WJXDll2YucYy
# DATA StT4E3gRf/a6em58qPSkl3aLKs79xfXn+nP9uf5cf64/15/rz/Xn+nP9uf5cf64/15/rz/Xn+nP9uf5cf64/15/rz/Xn+nP9uf5c
# DATA f64/15/rz/Xn+nP9uf5cf64/15/rz/Xn+iM//xtBPK1uAHgPAA==
# END_REMNACUST_HELPERS_V1
REMNACUST_INSTALLER_PAYLOAD_V1
if [[ $EUID == 0 ]]; then
    bash "$directory/installer.sh" "$@"
else
    sudo bash "$directory/installer.sh" "$@"
fi
