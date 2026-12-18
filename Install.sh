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
HELPER_BUNDLE_SHA256='f4b293386edadae91b20dce2a5af2a43f8685fccc9b3767bf09b0072c00b99d6'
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
# DATA H4sIAAAAAAAC/+y9a3MjyXUgqs/1K2oohQGMQDTeINmixhw2e4ZWN9km2TMac2hsoapAlhpAwSiAbKrNCNvavfdGeOP6F+x9xP0D
# DATA tte61not+S90/6M9r3xVFUjOyBrHrtW2hgAqK/PkyZPnnSdfHO4fHJ0efO93+a8J//rdLv2Ff+7fVrPdavfVb/J7f9Drfs9vfu87
# DATA +LfKlsEChvzev89/nx299veePz84OfY/Ozg6ONl74b96/emLw33/BVOG90W8yJJ05nfq/rb/R8FsFSxu/Xaz3fO8/XR+u0gur5Z+
# DATA db9Gv/kn8XQW3ATXsf+jq+Vynu08eXKZLK9Wo0aYTp8s1NMfewfX8eI2ncV+kvnzeDFNlss48pepH0KnfjCL/CjJlotktFrGPrQd
# DATA Bctkig+TOPPSsb+8ghcnSRjPstiP0nA1jWfLug/N/fAqmF0ms0s/WWLvs3TpB5NJehNHDc/z5d+rRRxMR5PY886uYp/QMB7Hi9T/
# DATA LJ7Fi2Div1qNoHv/hQwBHQX+eBHHdYJwEo+XevhxuvCydLy8CRYxgZ4ur+KF/yaZRZkPsN6kizdZ3c/mcZiMkxCAufWjOEsuZzxl
# DATA 6GS1iL0wTQETME/A9g0gDeYYw2DT6WqWLG/9ZMY/BDAidDqLl9ivn8ULQI+vxm/whAS0DGHzp2m29EsAnC+CcInwMIQ+PlVweQDX
# DATA MngDzW+CW/82XS1o9lE6RYizK9UTITsmyKiThu9/egtQz5aLIFvWPXyxHKU8XjJbxrOI8XAJtBXA9zg/nlcYD3CIVIGUSSgOYDLp
# DATA 5SKYbm5CR1MEHHGKJABEFyTQCrszy4R4wU6SZeavAIcZIO7LqxgwH+NCBW+wV3xFI66Oj/DVRQyEskACg6EEyDqSmTdfwNQAA8cP
# DATA TNpefAPr8ipY4sy9K9w/iFEL49Zu4E1QgM+vCn4Wl0yS0MPUT8bYJdBTdlWr6yFgDmGcXOPLq0WIXUZAVAsgrpl/GS9p59CL3g0s
# DATA CHy1XsU21qrr4eF1QKQPsIUMHXYyAzq98QhOWSDYCAin7u7NLL3R/UYp9plhz4BfXJNn8XU8wX2R8Ss4xH00BaMs43DJFETMKfN4
# DATA M90A2S5jYEl+tVXzgwwWfUl7mVlYOnOmw1BW2zWYCSy3hxASz1EM4eYqCa/8S0BiRuBP4ksAh1hZRgxTeFndWjoP+nxCGzJKxrfO
# DATA eDDVPdjLsHEiZLAjmN4YEAhojIDcZhGSG9Ir0WpFU0bCaPGSKUz8OkYmmAFJRbixoP0yXswCZqB6q+CoshZ1XGX4fusperhJgDbn
# DATA wBsjHAn4KUA0BbK/DpJJAOyS9g1zj8hamdRLZmG6mKfAvnADvAxmt3aDAq3i/67iYAGbH7YBoMWLoYPVIriEryNGzSLOVpMlTtzi
# DATA jND558DKYUL1HEc0exsgj3A9XRaZ1XkBuVtA0q0/hlnxOuEcR+lq2dDiYI0cYFmFOH5DS8JrmcCAgmOazCReEuCEa+4gCGFbZLgp
# DATA sI1i20iaMKyPEwLIJnGQseTKPHtrLlOrq8Y3kFma0zjCB9aLZQ4RDyEyWwE1IyYJTbGZlg0GU0NmyMETwLSUguU5RJb7Z6sE8EzP
# DATA eOmQbJBN58QWQIKEm0SKmVjsaOwCovC7WM1mgtuFwoxH24JfASbBnQMsZ9gGSBYoWZZhxdKzuG51WBcvkGaAI16vBGmeu6vLZi+u
# DATA qSCBgffuAx53+cxPJxFMXUQ06BOwJigLoP3964mURSNnV7xLuDkIpiBzZArAlU7n2M7Pkiks1cK/TINJRhgBqkgymClABm8DwzCQ
# DATA kKqkES1zUDC9esHqlXy/CjKPCRY3MLL59S8Ks1R7B16jEXEVVyD8UVQZbU7IG5hQmKAkgJcyFv3AG5MlsTHkQshcoQeLv6rdx1gP
# DATA WZMap6j7YacHJy9P/b2jZ/7+8dGzw7PD46NTz2s2/GfAaWfcMTTbOLO4/AYLe1piNbuOmt+DGxB70zryBrDjDMR9HAD8WuxsThIQ
# DATA /5PgRsRbMJ/T/sypkJ5SIXGXwmJn8TRBdKxC3FjTIHsjoMeg2BJrtyFHZqxHJC5OW1DwHfEaEHP0FOS+fxDAUNKE1d8ogi1Nq535
# DATA GyDyNqDVhrwQZxuE+g1cNVABQAxtEIsdoSSKEtjhK5g/Kgnp4jKYJT8PFMLPUn+DBSJ0wZAxkpQxMF6AoEN1LQrmpMrjlznIDrUQ
# DATA +I6H8g4YenZFPIIYEIsOJeCNaK4LdgHjLEGEmSNfmHnxW9CK6T1mIJYcIuAAFbJjAwHc2uAbApMHsm2SIIPHVxB4/rQxClg4bdDA
# DATA divSADZCkOILaIG/bAgi4kTABdE20yPKQludU9+eKDLyWBAMTHYeXIJwLuI4IgIhhYvNDhBRLBZEOHk25m7S1SRipRW1ngjYfLgE
# DATA kgUolPaSwNdJorQFWJgxrgTpJkJqSOWwP7GFWR/YBHU/fhvGsMjx2zhcLcWGw13tIUMDDQrJR9QnFr+gcl8HrBTjer2SeSIRgEoy
# DATA WQFb1JzCczhFlSabGhlssw3QlZWE16qPiBrm/awfouBE3QFUFzB4SCunpUK76hpYCsrKDOyGyUTWATB0HecJHfcn7nSknbk1AeII
# DATA 8QwHl449JHvsVRkO6UKr8mwWoPIVi11F5p0yJgNSHaHPRbq6vAL+rzEqIpnXG2SAD6bbLBvHIrFZiRVDmuEHvLAk06Ncx9w9/TAO
# DATA QIYDrueT4BZYxd4cJ7VIcJlekJZ8lILZCSxDqQ/x2yUSB82XrAZZuIDHmyE/IXxDR9NkBt+AxK4Tks7eOA6W2nxC1V6PDLs7sMY2
# DATA pDaj8bWK7y1hgViwC46CpagXNG2Qrws0TG9J7iiO41eFWIUu7EnIC4nYe6LiRMoCU2w1IxbJOKU+qF/DjpUgYUivwFBCOZSAqOVl
# DATA 8ZUjxLDtwzHafdY6gBzNyCoIYNiMeCZNElW2gKQLrPOcmLGRL4EHu3VVZ7OaMQ4Lg+YkMxfqaRrHy4zHDxfwdMEKTqvhn7Iatw+a
# DATA kEjzDUuz22Dj22FDLPDRrgbOBo+nDm8nJwZvR3uT0jZIliiGjkc/i4lrY/dmV83S2aaoZarTwGK2p8sAGVbkHyp0mZctFPI+ZCac
# DATA 0DOwCZMwCSZepnqIUIlgrSzALZlegoxD9VkaZP4ojWAfpUW7RQ+UKS2dcYDYx+0erlCBE5NtikiYgPW9AlMJddZYDMCMbDfYF2T9
# DATA BNMU2lkWGE6a+KmwFdWFWp/T2wzX90UyWgTIyDZYGgonNkqD7E0tMkSWelqWUiskIVD60kksFF8Naog6eTtSKJjBogA/kLUB7ha+
# DATA CS6Zsb8MfgYo2Acmlc60a4/1SOFFRgWAAai5ZzWnvT2qsfIOVD5jvYrZqTIDNMDibwNEFsbFLQ9kBvo0i7DAL5INLRcDBxqEbity
# DATA KCsIEWVAkPwwJg/iAah5z9vIQbEhRINbLYVB3wJcQqiwMbApambAcACZoXrJq74B8z+eIGOfRcA8MlpjRg2ooiDlFA6UdSjGGq4A
# DATA N/aqCZLBbQ2lME+QGbZLFWCTZXXWRHD4ZBIvmA7ZvgM91bgIuR3sIbNlea8BA1ia97BP3NxCn/spsIZsnrInhBmMw0gSt0ciKUHR
# DATA ZOLljctZHCunI6nuyxgxDJt1MhHSGTOUZqbEnGsEFpm11mDk0Epttw5PlMmdsAkccr4kTwn5RtMJNEvRptOaguPZWIJaFjOZqx2n
# DATA uq1kXn6zEkp5IpPN+Woxx56XacoKtzxAm9a4cdAZqjxyinKV68RSMgGrQBGITDa5XZBxT3rmZXdTMrQwq+dInm8D3BR1v2wdPS3w
# DATA LfVBG2X+OJmQHpWlIcrxiDerrCY/FHenoJ39i3F+a7HXOgLhJWjjMMPtLJiyX8SbJLM3yLNXI40apQto3X+tF1+cHnVPCdER+uyX
# DATA yRR1jyhYBspLIoYpmbBMCmOwUMFSWt7E8YyR7NkwWB57wG7moJe3RxlWicYdCtJqvvKkLjIPva6LWG0CP1gtUwBYpseWV3FkZziP
# DATA h7sPEneb5jmedmJmwVTPqt3wPw0y4EivtPGBxuIeWH/s1fUvKVYQlahLRIzqsVLZ0I+AMqbg8X2lfKGIZgpJwAyuUzZPlObG9LRE
# DATA 8vMsPwQ2n8ZL5VdR48dv0b5JUEsNQFNABwb5o1ezSTJNsA/XT6x4StG6ExMUzBPQ1Xk9lP8LbSJjK5JZKt/Jf2qBQ7KPPb3SE/uy
# DATA ZuRnJIGCgg4+ZMtkCTYBa96m8/z8QEzP0hswgS/Z+b3wZE3QzxskHAjQjmLcF9fBhKVyZlA6unWtP1jer8CkRJUYbZs6oUW0fjZe
# DATA HaAyE0MAExbDL6xIa7vVdhiBuJugRhTISqjQHUF4g34mCROhHwFIhsI4ChpR0HODi48m0xSWpUgwzH0xRHkVXIufcsrGmqu7gvUw
# DATA WWWwDBO2KwAu4uPKH0rRF+R0wA+TCfNbbGf8n8iMxTFk0akK06AH8JZw4Sn6z/IGA25HbdKRawW51SJhnUzkAmPYE/OPGJZeN6IM
# DATA kjZXK+0Ud4DMLZonU/WnqwyFHK6MjQnYELRAo/gqmIzrsrvpJ/Y1JOimZW8gglKnbUxzo6kDIq6SEbkwAO20YZQhz14wDp151KOe
# DATA RhyZiQPlZOKPTsgnz+t1lcxZ8MCbDYx9K6yJSwN6Z3IPk0W4mqLejxq9E95GCkENXXyesUOhxFxg3uit9P1TUhDFSepGsZ+ip4VE
# DATA SKvpIWFRVAEQjoG3LFjcAnidBnIQjITh+685aMTG9wlv1eeImj2QT5v7BPA1qo/Q5wvaiEeps2woOoE4RiiXQbONtJhHDWk8jtkD
# DATA AMNdzdJJeoniAyzIgEIMBj+W2we2uz9eTUB6T4hiYLKXsi+kPRo+oHS1WkrofHn46thiGMsF2P3QZwTGK4d72k3/GaBgOoLXW9vb
# DATA fdxNnvJ/k4tVEYci0hjdQYyi0EECDIlSXM1BB4d5YxE3cDlknaOsAaIBpyrRQFgush6A6EcJSI78IA7GfDWa77pFODRjv4rWHqOd
# DATA 2SgoqYswIVIRRlwiFIl4UTaj2gp6aH5rsgBkp14WToJkSjOhAP1SBBWJL9+kKQCCHWe7bVKRDcgaOPwcz5CrksEIrBxVbVuhJV2k
# DATA ztucuGmyYBqD3VoRZMrMNDYLS+aVYxPWrtvwzX79QiWT7LPDzEgdWdlctomalEjkSuYoMCxQdPw04WgaIg62SbKalrPmWTYHsz5d
# DATA ZRPKdfEsNxX8IjEepOkYvfCSEnOvM+up9yaO57ha6L3Gzcq/M2PRSp+rJqHCM7v10EuiFJJrHXGJxE7HYNJCKd3CeAYmUMFkFN0D
# DATA gOAvGIGFGnL0DdCjfGpPCYxL2jhgqJn4wRofF7RKlafa9XPrZeQUCByEEjKQomapfEbxY5BqLwmqDp7aAtgPBf5h983nKTK7hXED
# DATA SpIBh5dQtR3HqP/2bDJ7qTQ50YElj6qE3mzvfUEpFd0i7/bSVnUiWqHzknhXlMvLplfFGGJPKwRqUbtltCpBq1gCL2PJzzCCa8fz
# DATA ghopqezPQ7EeAqJuLddhKSkSmgVJXiIeG6ADdv9gaPEac08izCjwvNG3GoMywEyYssxU4D1gS2KmfG4ruPEGSgUWK488QQJ9JtkK
# DATA 5gEaOQqpuFgba7bGBkwsrLGeiXNSWikxf2BrC23RWv60YrROYnzoC4Q2PsfoYTSg+TTL4kwFZQMT1bJevgEZzN5uDJTzxq7buywn
# DATA ujUP8ABRhDJgtkRMdcUPCFJbGIhxJflWZEvWYVkug0U0wQg6asvo3b7C7YAOc3IExlHe8OAI/CzN2U823pSVaRSym+CWvYeWVwXU
# DATA fDBJEiQulq9Wh5IyRVlYWQzAMlcWFh+xUyqq+YeWsLsKsnuCIYAZ4jms83J4wlsbFnmKuBA/kCN68qPYnmMid7aD1Aj+2hFY0nK0
# DATA QXsJyEQhrZm0cvKQszNPy3ZX52HqYBwrPElULIrnmNU3W6rAtesk4gQf0K5nHLohRcdJUHIUE+LKbg8A2Ij87SpiqZwurB5MMdqB
# DATA UkD7zeto2KFJimHi63SymkoeSLZMMesInznhQSW+rXDvzNsILi+RbDGOmihIDYpo8svMyVxSYlog95R7k1UpEoycRQIAOIpOWui/
# DATA IqmK3iiGzY4oEd+UibCLccomB4aDZmRalS0fRczh/9WMjMcxDFacgmc2HnIYW+KbaKSR76ojoJy+LQmPQL0QIfgclqZUArqujBJX
# DATA rpZbzGo8I7cy4LGI+N5a8WUF2KawDYFuNjHDjbhZqb8qN1heBWFamsVGHAKLEUG4r8fKObhJlINxAjKD9CoKrl3dZqSrsjRfelXj
# DATA MbaeltBlrS5JPsEs0RlzXrnzLXnLekXgR6sFe7VUz9yZFwJfSqccuSf6JG+pSqcjLsMZnyyI/83mGHg3C7SkZ6yb1X3i4ayDgfQE
# DATA IY/7ARMNb+NgwY5Tq0nmWT4gpd7NWd4QIYPxTpiw1D527rBjgcAHoY8hFYwciLGn5K4IW5X2ZmFGYoeUd+oZpfY+bynLZHsROPmA
# DATA oRDtZq3Lr16+3h4j1n/0etdVHJJ0Z5C705Qj7eKlgW2UpTNJ5ODgshoL7Rg7cpBknvE0aaWUKAazbE0qnSjm66gZld1CGmGA+p8o
# DATA /qxTCY1anNG15uzlkfwIa2FcOkOo7CzFMsCUVqVybskYzJTLhl2waRgGGelLbPZheBpjAmi842+kJXnKW2ulaUflILPM05tB22qe
# DATA PB0pVa0/Yo1lzcYdia1DW5LXQdDM8Q3yeoNGAeivXqLlT1uFKYNxXmMFj7Fl/L1ugmT5goqtwr7/4FYlqJgfeWBaYW+8WrCPjVea
# DATA XbRagxEV3LdsyAfpKWdNWmihZAoO1hIEFLqbl7C9rECP9bVk4klOHG9PnYEpZFxlzwrvZ+JRiGLjDbmteZzfyswps1EtSU6Wt9iS
# DATA h2zSogGSzLwQGKXlTQWZD/qXFuzWzLKAerxRibbjhANr3poNcOIo9DcmExcU2oxSRcpfrQutI4TKFWifjLFtOTcTHVi5Yukmopsh
# DATA hXIcNnPsMtQ84rW7YEX+s3kcLzaX6Sb+5UQonfqmsElnAZIZW9ccHIspxYLxVBIbLouXub6yBSZXM2ccE0OX5ZDYrU44pl0gDg6x
# DATA UK1tHskpAtTFie8DkVhuOQss1MjRbW+7BhKJSeAUtU+hfNMgyTtBaOBdehuOdEA3cuMLBSamE3HQQY1WDsq2DQLEkpiUNZetpqzM
# DATA UxNlUOhMH2+JZ75ozrAUZJKi7RPDnrGTRjDbxJZ5qjHIuWAK0rDupUis8Bws2EgFczIjpVQEVQd+SXBOuDdzBoJ8tGiAwybH7D9M
# DATA mENlHN5DjTKZyb7iZEE1LWYl+cnWvShdjZbj1YTz840vHhYmnVwzlsfBNafYk0YQEHN8nssh0tqDFiuUrWQlGaF5Ufc3HEQ5mcTe
# DATA 8nZO+lrKGWRAXDqVBogznAS8+RXsvmvkqyjqSs7wxfnBfZ4EbYyAzryZpJNcUw+M4JWCkpcofovObZJORMxz9pAD4HSYRU6+IGCY
# DATA ZaNVulK05yBXi2X1QeY4br9lQJk3npHlKIyjFWq0jCr0sOoBGNzVjLomGY6/wHiSqkeeedICkMbI7cfOpliS96xTPDQXz9s45NwV
# DATA NkMPiTfRZ5UiY28wKz9uCpNKo6yOlBHGEbrL65gDcJUuJEPbfxPfMnKZ1SWmb8VaCcGSPEOmOufMFE8/ZCU+BJWP5gCI3McrOVpD
# DATA h8qy9fpX7ICH3hYvW2GqXpwXJhJ8Axt9haxgNSMOKqqpc3KDGZanOCSeaEs5dQ+WC4MPzATYFcPz4vQUCvWNYjKm3SgJ0s0IUz3w
# DATA oBas3uHYCSzNCkzSdlwqZi/WFg7GgS47L2Ush/HYBLNxa7JjLG08DFdoLWWeDuux6AvUUNYulNyJse1bxC4NXXrOWmJyh+QTW3JN
# DATA q2iSYTSPlys85Kr0So+tVkraqJY6Cl0IM1IJ4RtosT+XRNs1Gh/P2/UGK6SSg24U23anJ6fR1u0wPPC6WqqjZcYHrL0p5DfxEjyx
# DATA y0IN13qWckjU0u3g7SUdVOVgCSpxt/bOylGkHJJi7dnBOKWu6YQr20XpEdVJhyw3To5f1iR1x4besnjWTbyYoRZ4uS7UDrO7U4Y1
# DATA aoaUhK2iKkTOqzm6ZDlLQOIitF/NltFYWFgT0ScGharqQkheATmalpOHOkURoc2XwFMavijwUUxOiZureFYI0CCTiidjnVKggnwR
# DATA 8rGYk4JITpnjcZaWpgYCWK6TdILo4MmtJpyyhsx6mYaY3TcWMWyyyoJwkWaZ3RElK9yzD5gjrF1lpfWS08uOBZZuHD6FQy9rH4U6
# DATA UuepY/qANzqrLNEFP5cvuz5Z1sunjondSaMr6w/YM/FCVAFBG7lBgAFNIMeIIlYzDC5QIBqdgJIKINYT4GrQ8PdMXOMsZoflhvWb
# DATA CRXgoadFbKefIHVLnnDBfagjLqNblZPCJwj4SBvl2s1iPuCyiJWwM4GphlcOhJwck9iNRGlUCgFHkVQAgVRH4AKcPcFHuTBXiu1t
# DATA UJX56IidpG07lZy8BE8JUg7ZsJ+tcL4H87rIkA5KYffYq6yys+3sUR3NZPcbPpG9R+q7icx4ipGn6nwu981BnxIsqIoAl6iIcNK+
# DATA V0iVwAQyFjxq2uUzWJMawq6ksiQRnEQgB9T54AWwzWkqiSPlg6gYb7CU4zjI3shFg0FuRppHDv/qGhoR1Cm/lslXlUhMeiNgwHto
# DATA tIHlhNY4Wxw3aoK5DOdGzSTJkZPEWwM+cghhhnWJr4qHg2wkN9rjZp5RGE6VJiCPa2kWhBmNspeWuIR09kKlfqmSFymeG1Lc1iZu
# DATA PmQiSWCY0wFwloCn15Ay40VVNiLIQHRFx3wp2YwWTvVdu5dJuOk69IgDC88kKYcsR5WIgDEjjCPRoZBEKQ3ar6RSeMvC/Znf6hHz
# DATA bPXzYz9FfRId/Sf6GCWZJotrLajMQRXLBczhK532ARYaoQeoXbv2M63wm3y7hfIBFuKVnsQrVUST0cwhLtQtAjakkyVDHNZwi+sM
# DATA L6AHbVM5EhZW7DKZaaPVUCZ0Yk6O8rMyE4ZsNg3/CM+PLt4Qv/QsbNzQEbTM8vJppwoDEOgSJgx+VIMFkMWUs2jspCDxhwur/BFU
# DATA /yWY8gcOfqcLC+Pa1lZA8gBxDRPkJow0DGAgEeUyxhZgkuB0OENPzAhy10+BhvApj1w3Tdk8FH2OcJHxeGObgjAoPJ05qWIGcsoO
# DATA sEEPlp5B8K2b3YA8NnOm51fVqdDcUgFPrPFO4oo05DHAowSrqYhdAsPStnNqJGoMlM9n2ojU4ySY0j71oVhQbFLKv/ZYOJVOWLLa
# DATA mT/lUrHyGRYkadGRABoZcqQNcYh7OpWRlBKcsewptPVVxEVnjRrXthKJbhpbRHlsYqIomZxwijjbKIFs87J0G0usrs3cCti0Uyoi
# DATA 6IzFiRhWK/KRUR/TGSnUKAr1nzR8nu7QtzokfaCsCAEfxXDyeW2FzZLbZSLBkKE7cytUbZ/6tKpVufFqStkqgRrtLMq+zlawxa4l
# DATA YWUd/MafQMCyapqWuF3W6fI0W49UapLpOp1Mp2TZR2/qlEIBCCD8iwOgQLZubQPeDPI6GXpCTBitC4mevELQwVFuRSvfKyQgWXsn
# DATA ze+mulKCJNVaQqrmYKiV7KP0JF0aAzncUqnMRm1/6rG1juRpRxpksmLxgygAaLcaZE4kM/YbmCwIOjelzziY+kC5NZPjxjQ+irUM
# DATA VF9NQcXUNrRfUaGEeQBjsk46sDGuR/NkNK6Wdp0mYhFSXph7Hmgp4Md2eSW7hIfa6XaMn1jI0qozUjy6E7MfBN1PATybXznsqoUO
# DATA is+tlChStTGjj8uAkZFcqtItRW9deLpUG8c1LVdyXmHzyY9DXgA2VGueVho5SCueW3J6gWExKdX7nDNAYLOPk5mLQvcgijmvivQa
# DATA 8BH3uskxks496RwLF9G2xo0zllghtzXoACZExQksnYQ8v1imjA+19pt+RFrKeCnrQCcIhDxfghWaEs6dIzOPQqFnodCaUWFC6g2a
# DATA RxJn1ky8h2ciFZ0S1gbGyQLzP5JprA0HI9CEw0DXa+lFnflkDbNmbC4vD65JlQ9XEvIzvWrsdmzsepIvAeDMtYnLQKH7zfAFfFbY
# DATA Xa6zRTvezH5EfOnthc5ZqROBGhNZUBoRKg1CD0DTxLkU9zHLWRsa6ot8ZnrsSFIZlvZCW+tft45o+X8GuhJZkKmuW4GVg5xyhSry
# DATA bzRAJxcX9RfP226Qd25Ox2wwr1FUTQnsfc5nr5wUf5U7aIctgpBLOOTORIFg5LQPBSRaBngazU4Ssc7o7c1C4JYBJyTr+h3FlDvy
# DATA tJM6LPGBQIWeACaVHf9AINqzwBJ4sIgQsXZNGcq4DzSOrOPFqExQFNMpg2On2SJ/5r3oJtqWyQ3Ons4dFozlnDBbfFwAxtr1wsTl
# DATA VFnJIri1u9Bhpmu+8BE5RnLhGCQTm+gRIqYMDgo7nsvfULIrasV7StpJA1Gcn6U3QMtYMBSITKWWwCtUIknzmzXngtxohyNPFXfK
# DATA LFW2aCNqo6EuR0XrWj9gX7CsCBceoTGzFYcISNdykOruA3QJSxEVDBmoIzp8djAhjI1u3dM4lr5oqlztzfwN9LGheWSiMhus2dtx
# DATA Gh0J4lH4MCGXXbLLQrG6ZSKruFEmZGPFnG8KxqBqQ/ldrGgU+5jGi0umGbvmFHG1dRuVs6I5g1flQc384uwkpZtDN4RoEBT2XJH1
# DATA WgtsMw7O+cDUVN0As2VwcxournLpOQbC4e/bCh5iiyM66ceOEwo8grUArDliQ2A1iTzylBn1CkOVSbqi1HvWsEBVnqwQLjlNlz8r
# DATA sDZ8Zk9BE+samFCB8fLPKYl9mas2KofTtHiPx2NMcMopyWJPI8cpMZQyFQ2T43A6Hpk7MI5Cnk5lr1ObnYIFYvp59vhmt2I94EV6
# DATA G0wkfpVa6Wl81sjA4j14cN3oFXrGWAMBdzemdDG1ugm0FO7Z5ON6vPqUvUnfKRiDBx9X6AbBoNalMtU9Sy2XxoZRRyZCUWdpBCyF
# DATA s1jqJlOQqh4HE96IiJmF9lzZpclwHJOGRGcnWq2G/4rGzlTRsxl7CNPFhkqCySmIuJu0t5Xy4MsOwriC2SqN5lQvUY9hJDp0xcLG
# DATA k522ykxlPJP8rxIGBEzYhzbUuvybnJpw2pnSLDbCJXaEfM352QNhE0dWdYiJ7VzWHddN+tAE41hYsFLUGlgXFJ2s1Ktf60o+YPk2
# DATA CtRZa03KNahuM1Rt9XFlr5hUPM6TBTn++AyvBKvyKKl76HUR9U9Finmqa0GicBCVocqpRmrXlx06LRmb97Jnu01pQqa4SF2WMZ1s
# DATA mLJjJs1BOUk9WaJMncqmA1ZUfAeRxi65jJroVFLHHUBBAEdmHvAhRAOzpXQF5LnQx+Kx6t5iEmF9J81tNrmCi2NYWwzfJcE1FIgK
# DATA hcelFig/CldSNjhnhNPu5q1tipBwtYR71BAeXaa9jizQTaVOKWKONLMOqhOtRBT5ljbcKTJ7mN0qF4gHTWPxPXEoPFmyb03OUGGg
# DATA PhVDhQucUiYQlXggK5ZCmVVd+Gymei5ovlQr3bzD413Hs4APH1KZ8pV47LmFXfmwhkwm9TdolTckdTvnGOFEA9YodHlGqQ/Omd5r
# DATA ZluYlyIM+6g19VvMNsqpq1jYA2Cm824T1rdnBUD5RNba9FBbRVClC9y0XXLne7pCNtWGxtxFdXI3evAIjs4TDzxTslcPkjseoAUz
# DATA Rfzd4r7sSPCWOsSJjk8r/VQdhlozV5gDehRTk5hskkUxSHfJRkaMdSrZHqHUEEGRVeabTne45MDGcJLZvhZdQava0SPUbV7kPYIX
# DATA FcP6FNKPhE5oS0xsE0nbPya1Hqvu/SRPLKp8nva/SHREl4uRyqIoEpSpnyMtXypzWEnDXsF1LQU3WedSnhUGjA/JlZ0j9Nw3We5o
# DATA 49ROvUjw6CIIGE6iZk1FBS496cCcMRP/CuquTA6TJL6OTVIE7TksQL3IVgEnRrGaDJOcxU6JThSqEze1DQNQvMzM16zT6rYpTJYa
# DATA ZnGulG0FLcTmrReMZDpqTdG/Mh5E6oCdnxtnYqqWlXTRapkudqPybTVsSlR4OlCBc1U152zLqGA7z0pohBLwGXyUBo6LmglZnDtY
# DATA LMqcBXGHYHWPHN0UT9bH70lF3cujBQbawLoYi4SESbq4pROgZYXaOPrGJedgblYmD2dm13UdkixvrrAunZkSU6YiAGsExrDJpQpp
# DATA ncWkA7kpoeutDqvSkSnxmjeIxWNDKqsxelEkGeLUoT0rqVEifJ7EkEaoN0oipznyR/4wde8CA2gSQEgAzoPbKeUcpSZcICM4dROk
# DATA ZIryoUqpultOjBeWkqsUZ4+X75t1sroqoq3ZtHGuMhdR/rjC3lDO1Tod97HJJ8/sqUJmkSe4p9YcdqYTWSWVpsp5bEksN0CIdZ5m
# DATA qjZwjQUHBhkADjr+x4mWs6hsaL1BJc88E6VDHUfOFD+kmGvJ9pVACcIWk0cg4qoEQqCGqXn6kKWLE6xrL3RbN3719pb/MljAarWb
# DATA zQFn+1zp0qaWc0+fk6DCZouVjt2J8Wwlz5A5jGmICdUHFGPS3HQx1i4Zp5q1pI8AX9OK8Sh28xe1Y92OX6ppUqmlVrvhH6X+6Qq0
# DATA C2oIa31MlcUq/nO+5oO1tlzdOXZGRFIxy68qe5DKqq2oYgmHKiyd0QBaU9lkmMIQJaFOiVdDlAXTblWlNUAiClkcV/uA1r+rwwjo
# DATA 8bFZjCvYs1QO8KsDXFkyXU2WwSzmQjmcMVeoFOU4AFQ5D3UuC30SNHXzmoiVgufddvQIgMDdAyrYkXcKKW6IqCVHnYlyq/NrFEUn
# DATA DRcseCz7oSw3Unz0QUat51i7Fd4C1jK1RL2XS4iU8yFyNRP7/DTaRilpfalzeYKDJW1yUyhhvMDtyzmSKmPMPbRlauy0Og284yuF
# DATA +R2Jjn1oKo0/xVxro3Wuv0bl2+boCd5NGqKnkULUUTgxwmkMVtVwtm71TTqeLqdhVb9f0AQn5ixqsVg6Zf/RkDKSp89kkq1mlV+v
# DATA 0YkOesgXeVnxm3XFNLUAU/Ng5U55up1rR0qPmT58TNpYUKTu6ULW+hB8ADJKl++SU6WBLmqhT3HL9UVSqKUUGGbEdh3b9efeJfpq
# DATA H2zXF2941sUba65IUQlF1nVEkaN5c8aH8jhoX8O3JUht6OQL0szeiLTEMiWFGJnSlJx7OCSPufSekXU3/PAZQzYbPFMUxZTBtatf
# DATA 5G6ykCNT5TnqlP1hn99wyn9QTpg+V1ks2KISr81c9aELKlqgi7eQhk7nfu3cKbWnHoEC5Eld5EmwQvDyF85FV47DDeeK8hTITQod
# DATA PAdLLpKzYoEpu7aQvuSyLutmG/HjPebuJWbnGBtElMFfqukIKLC78wgB6D+QKoVYOGqeLBJ9HFvSV80lRYhZBJazSvGFCI8N4TVW
# DATA ntzQQkMAzYKmMRWdDeTbYqZDlorCAD1cBpZ0U6SLFcwfyUO1mK2wmqJOF/T0OQJJ/1XGhs4X5xfcI3vlCPNyCNuQ3Y8HXow/nbUm
# DATA Ub2WZr8RNJw9T+zJ8iGuuTJIXDoqGU8B6mlAF6oynQOB71y4tMzTkGdoqJhUqS1DRtetdbcSD68MigfJyWQghlepCoGpvsjNqcH0
# DATA ysC0SJ11SRvMwmIC7by95fv44Emk7robr7BYk5e/S+7hvYA9ybGNui6m8va2konrzk0gdMP1BmV2GpEVCVJqFuOFeldvKA+TUV9e
# DATA 0NIqBV/PBBF7Kf45O+eWakJJ9rZnn/mwSrWDQLXfsNTTnJKOp9QlIT4tyZkifVTuplPSnyalLpokEged2SFPZH+9hj4cwCT1pRwP
# DATA QKb3+cHJgX946h8d+1/unZzsHZ195T8/PvHhgf/q5Pizk72Xdf/smL4f/PTs4OjMf3Vw8vLw7Ozgmf/pV97eq1cvDvf3Pn1x4L/Y
# DATA +xLvhfrp/sGrM//Lzw+O/GPs/svD0wP/9GwPXzg88r88OTw7PPqMOtw/fvXVyeFnn595nx+/eHZwQtdvPYHR6UX/1d7J2eHBKcLx
# DATA xeGzAxsmf2PvFMDe8L88PPv8+PWZBt47fg6dfOX/5PDoWd0/OKSODn766uTg9BQAgL4PXwLEB/Dw8Gj/xetnAEvd/xR6ODo+818c
# DATA wsyg2dlxHVGj2qreERjo/+XByf7n8HXv08MXh4AvvDPs+eHZEQxBuNtjyPdfv9g78V69Pnl1fHqAwhRRCJ0Awk8OT3/iwwwEsX/8
# DATA ek93BNiFPl7uHe0f4FjWnD1YJpyu/9Xxa5QWMO8XzxykIKIO/GcHzw/2zw6/OKhjSxjm9PXLA8H36Rl06u29eOEfHewDvHsnX/mn
# DATA BydfHO4THk4OXu0dniCW9o9PTrCX4yMkoX6Djx7ogNoLle+O7OIIqefgC6SN10cvEAsnB3/8GuaJFOK7FIJ97312ckBItujB+/IQ
# DATA gMKV00ThM1HU6RV4YIjiKyCvY//l8bPD57gkQjT7x0dfHHx16tkYARwbct379BiR8ikAckjwAASIIVyzZ3sv9z47OLWoAsf05NLj
# DATA un/66mD/ED/Ac6BFWPwXjKajU5grLiv8IJ34e7C+2AMSJq+h9xo2ARLfkSIaGBt/s4GtmrGLBOm/OD5F6vOe7Z3t+QQx/P30AFuf
# DATA HBwBomh/7e3vvz6BvYYt8A2A5vQ17L7DI14NnC9t78OTZ57aYESzz/cOX7w+yRMdjnwMKMQuifisleAWp7W6h4vvHz6HofY/l2Xz
# DATA nW38lf85LMWnB9Bs79kXh7QVZRwA8lBwArOjHgSPSHmDBhuQePmHpr7TwhElI7Uih9Xpk1DYbOKQsDmyoQu3cJ62OCFGsWg/kxQL
# DATA WvDhJa6qLLnxwnn5gBwnmHuoHMY3bAWtyNwj44a1Y+kpuFGHh7BO6STlM794uOkt3QaReeg3HWXpBKskUNFoVj5Q5U6uk4kFe4lf
# DATA zjF7VTKycybMHEZxEWGOtWe5QmQ6JQKrOoCYdwvbAvnRcpbeoPg5X0u1RxjgzL8zdergK5RiR6COSv+ZDj/K1URyc+TcvoOBK2nT
# DATA jVMSXhMgL+nQagaiOJXg3SrLHRKuS1gtW3IxKczwvKJwjM4UlpBqsvTcK2lZyYnVveR8MYZ17bJ1+7QOTmbmLMKZpBLWMeM+EF+y
# DATA 0UvVqTit16vU0UMyibJgjBNDePXbU32x6FKO4FDGmXX6gi+dwXilqsE+ufVImRJnuFX80a23TD1RF9kVOYNIqVZF9MjG2QjN1ZUT
# DATA NmLxysN5Sr4NdlKpgkfjlS5qi7MZo7YJOPkRIpLeVeXyrLlXMjpJJt2OFkk8xsBboGtHSWyl8ePcRfM/wuJ+P/b9H9HrqTqF+WM0
# DATA 8ZJMdU9w2Au8o2+ZdpY1WfrOrcxesiwPPj9G0w2yxyvidWWSFAx+k2+z8KruUeFa0UJpFOdtpqdv2rrCQJQ6pKXMTtg+sHJsritF
# DATA C/m/Urae2vcTcz/KSW7YzdjL60uAy3Xqkm/UpdM4fpzxI3fY073paOqqrECbcnV6u5to+WDfnlP/zWCRjTmgaMyKif0fXS2X82zn
# DATA yZObm5vG5WzVSBeXT1Qm0JMf0xG+jAwBpwIN1nph7khBEr6WnAr2o0t4kc6wpBdecBLMMakJ5qbzM6x6jGFgLlpkSPm243vclJ6+
# DATA 0/HWIIpLebvXzSdLJR1ZhujSMXyrN2dnqor35V7whU150Ec8UqEOpnK8Y8bc68SualWhOPA31FVe5DLjc3JxEGUaBo4xAhO/jj0d
# DATA BYt0gjhfwcMF5W8zyxsu5T2lwBzd9KRNOZK8pGConTCKl0vJejLnddUFTE+JBvTxg44yLHWANV9k7qsc0hGNhKkYEJfeYmaJeLLN
# DATA TQnqfr94UaOsOrT9YGvy9WsUgcRqUFwNTXFDowttmHQK62p360aQ5zq3waVPJHrneknWZPAHsTj1PqIboAET3oO74Xu///c/yT+w
# DATA QQ73DxrT6Hc4RhP+9btd+gv/8n9b3U5LfZbfB+3u4Ht+87tAwAqVKxjy3+n6f9/fWzqXp+ujWJ53Ek9nAcaC5IQ2H3XmIqLsDp2k
# DATA yyXwXszmnsUTOQcWoZymbDfygVMvN6RdziKpcUW8ZLPTaG5iGPOpOeuitGS+NJdKTrAKI1d2yM2WDQpc/HTB4uqNrpyFomo1l1S1
# DATA lzBEu9HU3j45pYb98/swNqqmoAwu6TIg00d6MwPLfP/gCBWVT0FhwxzsdBKenO0r9ZtQosrch7emJJ8CmoNoALPJafny7PmrF08l
# DATA CEJZkSD5AXFPZuoOzMuFuJLPMAllk5NQ9ChottFNEupqKrrLBzGtFg1kz2s1fwZ0x1fM+hI0h9WoAUh8slBr8mQUhG+g8/r9rWAh
# DATA MaH3oWYzKixa0uSnZy9On+BybSI6JBaD53voVkxy7mIJfiYbOXRz70j2u5v0bnWr0Ww0awrVisAaYF9lhr5oUfcPrPILDskxDcRo
# DATA uvw72f94LyUmUDXCn2X/Nvy/3ewNBi7/bzXb7d7v+f938e/Jx/7JikoCquLmYFVyCgWxJrD3qJbsMV9Aqet/XAVg4mZY9Bd9VyEe
# DATA 76IDBsBaP37iVdAvw+eyKk8pIXnpjzN/V+nJ1Qqyip1xVqmpx+Hidg7aZ74J/2yavfNfLZJsGuxPuD4Lf/Pv7BefgKn8BNRY4kdD
# DATA sOqxcN6TP5xT0ychvWl6jEbwbrVa83d/7L/zfPiHyb38Cf9xK7khHZoeUeSuygN/0uBeJez8SYN7/6QB5k2yrFYaldp588L/5BO/
# DATA WfN/vOsP/E+srvFfEAVzsDx2yA1WfeQc5KXN+WWl1mBIXl3Wqm7PAry4Dk+XmLa2QynCYBM04tl1Az3Mn+6dHgxfn7zA4hhvd/x2
# DATA /Z4+zsDSSFfLl3hpX7bjt5pD2K5gaIB4zD3q8COnr7s6rB6YNfE04NnCqNV14NQaWYxW36sADbAGGFDVCr9bqSE6K+zuq/h3NTPK
# DATA nb9D7J9uYn+qfxaH5ozckIZ4qrKmNW55B3b2EpQMg0Q0q2/otYPFIl1UK8+EWcqpvIkqkYvVGPBaRto6t749j4rq3burVZHmqEDy
# DATA /lUcvqFOJV854yH8d3fekyesnCiRxQHwyD/94xemMh8Y91RgIuBcUjoKQjnOXClH1zaBzlSIldUWeCldgP50TAX3yIEJ5jzWMk7w
# DATA Ihwq7cx7mwSiqS//FPvC0zER3l/ry5Va/jQRlYUzrTgNGuxyudpGF0ppyG4zw7xUb+KmYqRX2s12v7ndarWbHSCfYbwIhsEE7fqh
# DATA zqkcUin5yo61TgILITVbTXf8Smu72YmC0VY7GHfG7Va/3Wk3u52t3qA56PSa7a3+eDBotbbCrX442hp1oq1W3Azb271gOwri5mBU
# DATA MTSlTs6q3oG4zx2yrnTDaNAeR+N4EMW9Jrwe9KLtuB+GQau91Q632v2tcRj0R8Fge9DdCpsjgKjXacbbg04Y9aJBxd0mlXAc9HqD
# DATA sD8abY/jbjQOt7fbUdCJBlutVmvcGgSt7ajfisYdnEx7vNXp9AZtmM3WuB20g6Bn9XfBH+/q3p1idxnf2r6LRxNWMTK9Pzo9Pmpk
# DATA xB6Aeqv0e92vDuv+NTHF5e08xrIZ/u7url8ZIVkuK8DHrhvLlLkKMM8daKyGQPqxB2Ae3gjJe/85PIStfBW0e31gXlzvtcpQ8di1
# DATA WiNKLuMMdvxV/BY3kCrPrO7di6MXMWiBmYJ1HixxwPOLugqgA0Xd1YREkrHPDf0/+AM9GYYNJ8TVdCv48KO9BeiojSSjvwINPZAO
# DATA qKTFLMQegBfIs09X6C+Ct/iDmoRDoAjUeQ7RCHXtAkC9IpQIHDXDt9CjU2WUYvFSTAumNg0sya2HKcXJOTQBbJw3Gg0cpu7zdwZE
# DATA M7x4ksWPAo7H4teEm/JrT707a3UmoBoorBncOyj/CFHOw1T8P/9z/yP6uUERjuxLUPWrlbew7Vs7FZiaDEVNeHDGxugWy+fs+oJ5
# DATA NBeq0g8aQtU+mAEVZNT9rsKnQeNujh6nQajpse6Ix71Xr4anB/snB2eaTgm4TegGJ7B53apoWnXGCZM5OvZzQz2L+ffkuloJ4mwT
# DATA Rty8DKcVWp06z6oBlk1A1AeCtdWuqW7pRZCJyz2wWs6Cy2qudatd99tbNXeNBD+Y/hUsq+fSiUwl1wG+XFfjULGiau2iZrZ4ZbUc
# DATA byE277wgu52Fuma6n82CeXaVLquKVarFZ1zQzsbVAssNIzqjxg/+bBUvbk+Cm9czDHtVN04PXhzsn3HLIQV1np8cv7Q9lUOW/Q3p
# DATA 7EvKauH2/GRXKQQbzkJwkcRdEuKnoEPw+41pMK8uibc1zKAKeda2m+Nd5kC75+eVIJomM1gqooAhf8MdVtFG6RBWB3PoMt2q5NHF
# DATA hc0YcHsQiA3YZlUcDbRF4iq5X1sXtZqljxj9oVoBSMcTucQYY9jhraDcqB4GH+gwMPIW/5GbHWRaJYkQbljIxXK4WvE3fIiQ4Ofl
# DATA Iv1ZMBuqksr40zWGnnVj+KgfXhgZRKjCAco6VS8Mkc3gD4t0Ettv4+ySyyFsSyoXB4rjCs8oFzErT3jGNglYEsH+OZmNMBIHW8mm
# DATA jyIJnIfBDOM0dEdIEk+i7MLixDGeawamS3h1eD6/LQuy6+teWOgw/YAQtckJhCh/rfg/NC88zXWp5LehEN0UNGNroB2rCcOBzwUi
# DATA RtdThxI/oq5hEvQtBzHRSWUdEVJiHNZO5FZPdebwUyE/A785HXMPS6gISwjxosbZ/TyB25QyhR+0KFvB7PHdH7T94xPMXvkUw5QR
# DATA 8rnhPM0ofY8IkrlInd+p5ZGvxtrVeuEnDUMhF59oYEC0MbXgJz1lYjwh6UQNa2o1YLh4bRg/+gi2CrHoaBgsESaWHvTtoqGKFFTD
# DATA Ws1dPhm6gen80pMZmH4M8MfAHpnWFnp6aF21kiEYQPvCodICppII19cdvzhzoS3kDEic/An3AfzJ95hR0DTGflGvUVv2HOsVwneZ
# DATA /kXtIv8iTOxe+fMfhNh+8E4NYdapslH5YfhD+G+t8bMUtJtKvVK7Y1Lc+ME7IpK7jf9QmL2YUMh0FNv49PYwsrhQjs0g8oGtIKi1
# DATA nIegZDPmuGIl/4re0a5CC703+NVPGsL/YDTUwswT/aABVt8lKIFrKEPGpmo+s1Sx08zWX0umKc1kqvkhy6ahpyKNQGBfIsgW/yYO
# DATA Zz1+kJoxyLviCHWsQYIXy4Cn8a2xgihyxiq+ceet/2ahQjYSahdlstWRpjVrg1OKVnpTw/+c80+op7Pybf2Wg4wp8ly0OWyXRBdG
# DATA wy9SPnV1Uct1Y2i5rCuRiqiQHyjJWOj4PCzxMbn0XaI4oVLEIFETlF7oS0OXT94CEsidQZyJ3OUtM8PBcYcKJ6lrJydPesea/J3L
# DATA ekuFQc1RI0jFZ1uhTIFQPVjvN3j4Whk/kNVEq45MKu64bP8IsVHeGvIfvR62yCnfduL5nETPWZIZoWdDyUiBmSMwiICLp+s3se5M
# DATA G3d4Lrf8BWmQQ5TpgWVK9ZwNXLL/LshhYSxNi1o1dPAffOOibOeW/EYbj7H3MEcUGYlBFY3yvKSEz5Ud/km6FcHiV/Kb7S5HsXfl
# DATA BnjOHsMQbdU2wJVNGywur8/bvH8A2hjMhsurZaWotU5t19yDOppuTRIdbEjxlOG+mVEm3BBLfnAlqyEGHOG7iNAhO7SHZsSNSlGY
# DATA GtckOnlK5WeCVxFieSrdUdm2wVYNF5CaUVW9IvGzjkK9N9x5Pi10/tGTPz0PNn++t/knzc3t4cUPf/CkgcmqZOCxlKVuLKSsoyQ8
# DATA vIgZVkvLv5qXTWbEMQx38a7fvVMD0jBqFWrrB+EbW4wHNzQOVKBOArsMJ+JtMyEKCUoY1D9R7yOtm98b2Z9NKmU9Kn/OOGvEb2Gx
# DATA s1MgaHZBAY+HX7Fsz3PQNqzf8waMZXONoSvq8pOC+wJ6oprm1SdfL76ePbmETfd1AbWKZYrDV/UGoJzThzoMgf+zOpOuFtjZBYs6
# DATA LoH1SP+ntM55PnGW5xcl665hM+ZAftHXSQKsxDMzohoEyfHNrFrmlq8zCcC0y56e48OL0mXQYPJYSPklANPDRs53z/uEHxU8799k
# DATA sm78xqb71YzBsm+M0CRqSN//YWmf5KF/6iM+0BhydowDFZL+Ux0mcRtWNTrOWxc44wqp0qKeFsRAUY0khU4vSmO+Apoq2a93JRoP
# DATA s3Pts8vZkFanStgp6ZEto3S1bGBhfOD9XyDvoMPVFncuspKMJ2x1a4QdYsjdfOVD6aibFll0r1ccmZfFlb1W2KnpOrKudDQJROSx
# DATA lAP2ofE4EFgiWXUd1l0Ou8yDRRZX8xyuiV4y4lcWcnIgaWfrQ+h7pdUScs7U5UJPcjlhmjgGEPmqaLIlKTVGad06GaAwdd5bOVGi
# DATA r7JjPzErIg0Kq1Zjim+irkmoSCdxg36SB1ZkxQqOfuKb1SeSklArUxW92ZhihutljE6DNW0lLKsjqsavX7dIlmn0Vh0b1j5VcRlj
# DATA iRYrzQGr0WBZmgY6u3TQ4G2y3MdUrl2/9RS0yYYU/ZfsAtShMGOX4+lVXNx/+/yfGBOSMXY8nAS3SDbz2+82/6fb7rV6ufyfdqvZ
# DATA +X3+z3eS//nRk1W2eDJKZk/i2bU/v11epbOOt7Gx8ZJvpPO5HK2hEz6Jn1kGDSmE6qAIGTW4b56l4RusnQR7sgHdeaqM6OKSmJ76
# DATA jsns6vN4NkVeob7+LMNbtPlzmnFJExxrkoxUUdJX8FU1Weg+s9tMfcTKC+ozOhc9Dx5STBS0CeCHS2S2wAWr2FN1OEQeOByinkhX
# DATA awP7AmhRM6vpYfDOj6lUWLHzEI0R4+u5TacBZk1S4moWD5E5eZ4XxVhHdz6PIxXBBqsWc6luajvKaksyxRJVG4BSHltWIIKO7wE7
# DATA 5MAviO0q/gg91mo7F9iVCnb76ne6WtSKu+La6ZdIZwfRRWyeWq0HaQI8swjTucwN9SFranxFOtppicR0L9b3jBWpij2/A9m149/T
# DATA PXlZnDEa+C2r1hzbmafFC6HWBmkiq7JHsrAgOoiE5NqI4niOH6R1TceM1B1oiTLPJXGJf8bA4DuQCjQ6gGSmJw3OK7AHiQQr6IiS
# DATA eZY8tKcN6DNPqICIAEELeH7hWMvX6NqKrVYMIP+M8J1fWGCVrA41lOUhUcm/cDcY6QfK4TSRWVTZKSit3Pq8wtlI9izzT6wpOjMg
# DATA 3Rzgr4oTnKKtWQyieZlVcrB/3z8VXNAN9ljlS84ccrJFxgWBMaOIGEv2VDKrozicBAurjMMonqQ3jYIrV2WFONhkL0gBkfeTOuGy
# DATA oteQHu2UWiC8zSt5KnF+ziNvTOWl09X8MZhzJmaRMXWwjoL/NWb3bWdmiNredIamyyF+iLArUYxLygBbRB5hjvpimM6X0rc7EUXH
# DATA drOLc9VZCcGvaZifqOP1E9YFejeIJlBa1bwS8tKK2KlCZySDsbPKnJZ7cxP0Uf7wZ6skBoNIMlVrihVTBl+UFZn6hQ0GiubGJA0i
# DATA 5JglowFe8WgCjPQxdAbCkwHW2zCqstdW8onJLuFcQQxq4d7cPUpnsUxrLMXwqaWciJfXDJyTADYpT18e8nrtE7ELGdAvL6hlhcTg
# DATA uzubIFwQ+DgMNeYXYaoNnmRDpEZDmjLXc1/fyTuVyMtorDVkOOjQfNwIDTwpCHrVMEoWuICVWjGK4n/8yL4kfsjBQ+pMJSzXy/s9
# DATA n2LRY+6XD2zya3I0d0XFzvOYf4m/i1C5uLDxHMwku05pJezTW6eW8FPRSxz2REjM7UAh0bOFIFu+PwerTcl8NKWHSipXUSur61tN
# DATA OZF5t7XVlH4jMM3poNAu1/GaprBHUPWtIkzSnlreXNGZ/HyjH+kuLO7j7FSGYN0ehU1EwLl7lYiKaoaiXvJNNySxP4AhryTAz6hB
# DATA SsdE1fidx+djM5NJNRRKwEoD9s46Wc1m5MFiK3pNq8/jYLK8sn/BJivckSiejuhyn8oVtbqVFQ+JvgSq0vWWh3ky+xZAUErCTI3/
# DATA 0PCjRRy8MTnjuPjZBBTEalsYd4BlYb9AihV3yf7e0fHR4f7ei+GLva+OX58Nj47PhicHe8++qihGKQeeh6sZFs2qLtJ0WTfH32y+
# DATA abFIssNQGQHbQ15qXE7SUVW/iHto8+NKzRWDfBdUA2s4kP1VhS9xFgbz2LyJpL6obH4dvWt17+DPDyucdttgH7GM3kiyYXY7xaPc
# DATA 1RpfwLnUD4Bx8Y/3SIHaA0xT8IKnPWB2/hNM8wzfrObZE6ACvOZkk70YFXikwcu/LSZdY/oGQZqmUbzbTAd4koEfZLvIO1AggXkz
# DATA TN/Q15pDWNIRRyvyepABUrVDTkZRo6r6RUVHNtGRhYZpA//TBXvzKn57vrNlha9pHgCX9XqeTEShEzqhAiA2Vm1ZCqb4nsDHfnBJ
# DATA CFN1punmFbo5xhRKppooYOxdW4o02fRE37gQvB7GapZEO0V2uwyTlkv8M+mf+YN8Fa2JmNf5VAEornQkCV/DUzFrXrc0l8LOOzz6
# DATA Yu/F4bPh/vHLV8dHB0dnMprl3dgln0KV4AUOSjc5g4ZVudBwmcal5O4+JqK/D6TXR6d7zw+Gzw5evTj+6uUakKw+cyjGWqVRwOEz
# DATA imuXcQIbJFhZggklQIl9UXUZQUU0h68bC3UYGHnA1t0Z/Ld/9yfICb5uoPBx+EGZ4aJYhKR9+ZX9IIpuUQVpjOiav026v3Pzej6r
# DATA lHWgL5ks8BmuoMG/Yn/V2oWtzRocFZRa3BeeJSyoF1x62Iew9bPk57H/Y3/L/9hvNdtd9cfGsOn83lV+cfDZ3v5XQHdHzw8/G54d
# DATA HwPrP/nsoKI2itqpGGs2Sj3vAv0syQhgltnmd1FyLvHOjwWnxxH1XmjBADSMNz0bgqgq7smvAXnXGgsSFZWPeTVzIoJ7cNCeE8Lr
# DATA CPvk4LPD07OTr6w1NbA20BQCVUV8aqTAVHmsGrcP+Hwz5q0oxcd2I5muXPsVnZZkKYiXiEJz7IuxOMZLE1xnWyA3KUfVpC4tDpbF
# DATA z0V9LjX1GXBKF2PfIr3vchRYAT4tYXY1T/H7/j4PYe6kSmaCCh2oWaZpw99jxh1xLSesFJMtpaRJMJO+lHeo7qNXhtX1umRW8wVe
# DATA 6APg6qfWFU/ZMkVDVfs2PJOPbamutmuTuWaNVFcBE5n0x5TEqswweDZLN6kgzByvzI31bwDnJiFipbJxNzc52xc/M1kSELraVV7x
# DATA Nd44y+EjbaLVdJ5V9asg3mdYBmcYZGGS7JJ1wK+yB2qo7LN3tHpyqgW2gvUV94Mq41YVj6nFt59Y7tOynEjjPcoJR4e07gpAqaQB
# DATA Zyhiq66DTDNYkpiXyewtGX6VWq1EZTTdOxvf5avrmXDBE/QoVlrcNkU+cnr8+mT/YB3rNDxFr/cPdylUC3qVaE5BNFzGb5dVeJyi
# DATA PrOLwdXNLelhjhekLyjV6XyZvomlbCx9Ig6DUbwIrZ5FpVI5/9Ovs43Ku7un9Ysfwte6NTC7Yj8mhxG/Dv1UPsl9PzffmUHTdqTR
# DATA 77Ox17g/Hm1/I2xW/2foqa2Lm9by2DogASLPbc9XlgfKcnfrfXWvx9sr2wWPcEn/Vl7oC9GnBAFidaxzePLcC+SMRL/GbVkwUsx+
# DATA xZPlRYZQyylx1jDqtV3emelClxthX4eYLlnJxsl5PQqej0eoi9ZjtYM1pEoJZyl0j352n3WnGzkrsaYzoy3K0Gar3TM8qnESR2zI
# DATA 3xBFkzkqiru9puaNXwS5xAXWJv2UkEpVQwhbovFEcxz+RTuuat9cHeVVFqvKYtYLsYPE6K1YPgGLnvXb8uEJvely9UWZ+VKV35VZ
# DATA a7H7hW3PPFb3+3Rv/yevXw1f7Z19XqnlwCuxvtfY29I+vIK2VWoqqqE2s/U8qxW2ZjdZFSg1rp2XC1CIaEz4yOL5uwqdVNuxF1Yl
# DATA 7+2oUHCDgsb8Ky953oVawQFUL0Yo4q/+H/gw8GBwt2YnittdRuKcHjVzUOBBB0uwcqiywd5ZCuYO0aDhP6iYsct3h2d4VxN2f81m
# DATA w4Uqf+HyRt7GMV16B7D9PJlXDXx17mqNApCnsLUY8z/a5RHOFXovHqMciFaA1Sc/O3g2fPb65PDos+Heyf7nh1/kVYQSP4rtJXIb
# DATA E06UeWK4FHv4/U+Boxyo0gZFZDGzwvKcwOKop1qpQKGxSzbbvboVWell8Ku5uTyVcMZMBTOWqpX3/++Hv3r/tx/+4sNfv/+l//6f
# DATA 3v/m/b+8/9X7X/HHX3/4j/Dlv374xYe/gDb/Gz/4l/e/hK+/fP9r+PuX+PfDX3MCFpKX8kg5USpVr1Ei7JM4mK3mQ2Os5R2aTrCn
# DATA kFeBfp3M11keaB0ynya9OTOU66q/rrPI4Y+UwFywgZGBKL9cwzI31hH0t7eAC4q12xXPq9Q4Zolizx61tHcff8x2ruVc2ynzjt3l
# DATA rGfCJa2GUdIu7vVJ8NBxPCvY5Fx3WJkzrhlhWTirGelxmIPPZrflnqbcQ/a8mYngCZdSOVeqfGn25++avJ4Sb17e5FbOPf06KaTx
# DATA 7HEO6Yc8sDUr1SOekVdAj6ScuTM0dSdgJ+V3h0kKetAl+q28n+s9uOI4WrNXnLCCvWGYEnb9MreOV6QIs9Q1Z6l9RVQlhHPfPPX8
# DATA KLByeHR6tvfixcEzAY7C6ku8Aes+Z29dTVlD8/CugFlB56i8c/c7355KvkH8p5gRBr1a8IjJgJilKaF3bBKVuq6/TRAI+yLxY2b7
# DATA ff/gLZ6uTJZU3WgxCyZPpBqiUUY4r4Yux0kmfKkLy9xvj7QyBOAAMl0df+LVKWAAmxndLIqvFcrcXx/hzDcBPkv1TZz0B6JCO/tB
# DATA aFDlE1wwaxRQHR3B6oUfO9i43w3N8cZnh3j1x/HJV7A5hq9PDwyEZePR3eIaZQ8GNMzkz9BPw5tQj6icLpJhAbIrtAKslq8bj909
# DATA LoGj9rjkjDyCWcyNblUeALr6fvshpTNgUL41MRn0zqZKhQK8hTSeVeUrcUD8bgCjMdGsLW7Ryvne5p8Emz/HE2Dm47CxefGuWW+1
# DATA B3eVuuS7LbTTRilI1gCPERqvTo7/CJYQKAbvgTErSfn2u36JG5gfU2inPEFBsh5+Z75iJ6cJdRUbpz9i9YXhK3NaPRC1Y60OL2XR
# DATA qOF7dtRu4iDqbi6/lMer21KIm0vJByvtkxnduobnrqv4gsM+C2EJKKuZMjcVZQKrq4hul+8Cz2rfvsJ7HaifNSOcN7UtikkeOKDj
# DATA dK4zrRskq9Rb0lweyhi5EM2BYw75vt2OaU1txxB3IjuafCPFDIEK+wcoPYAcA25WxHpXAb//QLZArcRMF0gstUkincpYt/bJujfV
# DATA 6rkv8rf738TigMYrgFaVOAQwyRvr+aTyXYgLi+/IYuwojKKzg1eE2tIncRqo0zRc5MIrj2nkSahogwnw9iZh2cieUs9Ej2W4c+VX
# DATA w6ODAfoih8uUs92Rdqs5n3+tfp/TRUXbnsXjgO5dA5t9gtcI6GKG+MtClUbFo4Tm2AM7ROg6lEYhoKImNotXy0UwGaoJqv4ynuU5
# DATA 6Z9zcUeuxZsdYPxdYmIdLZGLJ0eDGo6aFYBe3A41x7eoQmHlEXHnnd+RyS3phn7RmtZNZoCmoWpXcj7D5sJKsphXPtotCxDk0FK+
# DATA ZmR/06KZgKFyylnOeykDJFa7cXuIogzrrKwaiwvIMcFNY9wUnXw5gYwbnSWqJDfil04TcwctCWqjIac2uiiQh67nTQFr7XBQv6VN
# DATA /pHChRPcsEWDpsWdgsfPV9aYxEhL3ZTlgGun4WrG1GcUAmef3Cty66wI2FR2MyxTmkTq1gqrol54UFWSjG7X70I8O+/EKHS8mmvN
# DATA Cky0TH8ZrZJJxN/mK85KpYrPugFl6iJlyEjO6CJFHjt6pNW4MAbljun9G8P1sYzq+nNNpqyb+2ugKH2tGHrlfoqEIpUiqrr1ubIi
# DATA LkotiPP7rIcLr5g9JYdXdy09iM/gl50ykTyftcAczK4ZEgyuAueS9mqUe5vbKDmvHGJ9cPbRmbflx/IDLKVefLrA8GRINy8enn2l
# DATA PPolmWDAJ4YSHPY14FXJ7jnCaA1IOvn6LMZbjSXFR5LVbX6xJk5uxcg5jszjlQCD5PPbAvNQ1P7x0LDDRwP00a4N32MX49nx/k9g
# DATA Jb44fvH65cFjFkQp48bGxoPfp4qUy8e1bAyZPZkeNmFFFffsmpKYdft0kiNdlcFRKgVE9VC9eO4yfjPJr/053Jd9XkGrNsU7KrIn
# DATA lRIJ80C8I6ET58vbEtIDmGVuJKVMkrF6p2rmVSsLapSLM91x3cJL+bJrED5iGMrXOqe4qLiGfrs0XXSN5KUgHGhEOw9MYj38bjuG
# DATA qe4XpK/TTM7GKxntyPT7Q4KUdnOdl8CO9pUXjKVawTdXyziOTfUHdu6rt+bfq76ULbt++R69yRmkfBltJa7uV9FIqWNJlrjmqHTl
# DATA m/oBTYz7tLosvOxqpWg1lST4Ky31/kR/3WqN+vrbMK8ctbo8rGAlOykE7q7b+R0ovmrzWH6Mx+idRZ1TaZHfUNP7xjrnd6dvlp0w
# DATA KzQ0sXmjnuaDSuVREM2I1Jkk71FRI7uxREukJ8/DmwaHJD+GQ1IzhkOU48OhHOOmqg0LOtTCFRwae4vLFYZyXtGTahRrEbY7HAIv
# DATA GQ5r1psY9BwG8koVEIngYaFdUGx2XxG7lttPIsujtuZd+wxJeJUiknfPH3M85OL+bjlTYdPkVwVUU2+3QgWfhlisULl3F1Q4Wjqi
# DATA P9iVSnJ0ODwxlMusoRIhpPscjRazJOglXkV+XwfivPWyUJcqMPHkR/RjJ4j8P+//9v3fvf/Nh//9/a/e/zfMC/lbzBh5/9/f/+b9
# DATA f+XEDymbWTweI8KwahTKun98Kh9+Et/Sp4Jn/fQWJjw9eIsHUN//f+//Bcb+iw9/8/4fBIa/h8F/DX9/6X/4j/DxvxEkf+9jPor/
# DATA /h/hl7/HBJUP/welqPym4b//vz/8BbagX/8zwA7N/gV+op7g668//DXO6/+nLJdf48ye+u9/9eEvceD3//3Df37/jx9+AX39M2XI
# DATA qCE//LUMiKkz/4n6+hV8+sWH//PDX334yw9/0wC6+J+w/stVPJmTyJ8t8XpZ0hC/4/sf+512/v6v1qDb/n39n+/iHxYo2yBPtqTj
# DATA bez4G+2w2W12o2AcxkEYNYOtbqsbhr1et9fudsf9qNuPu1Gr2d8Oo1Y3iOKtUbs/GPVHcWdrHEf9aAPzHzfIabyhLurZkPsUN8zN
# DATA PRtUTRF+6HS2BlsqZ3LDwNEdbLcG4wioIRhFQTOMxv1ONIqb24OgP2634K1tgKqz3YvGzUF3MOrEg2bc6sejoNMfB1FvQ91+Q/3q
# DATA q07LQBhsd0oA6MdxK+gEQRyOoq3RYLQVRFuDOBr12+3tsNXvjVpR1A1arX6r1cJSVkHU7naC7jhshv2taCtyAbDv2iuDYas36JUA
# DATA EQ9Gg243aMMoW4PRdjzuBf1+uB204043hAlH3XavMxqPxlEQbm1vNaNgO9zqbG8H3VGn29oe5YAoKfhVBkxrMOi2ylASbfWarbjf
# DATA Ho1hUTqD7qgf9eN+p9ftdMd4yRLQy7jZBpx1tluAiPYYcBVHrVanM4jHYehCw+xnOKIrNtdB0uqVUsd2Byhju9npAsm1g15vNACa
# DATA 3Wp1AE3tftAK21ud8aDd3xr1+0HU6cWAmW673422B4MWUG7HhYTuuRuKEF4DSXe7V4aSZq/Vgdm3m+2tYHsrDDphK4Ad0m/1B7Ak
# DATA vXG8vd3tA37aozaAGnbjUTMK+/F2swvLBXRVAki2BoLtfimJRGHcDEft7d44HAdhZyvohc2tPtDCYGvUbA76o1YrHo3DXr8dNWE7
# DATA N7eAVMPmYDAaDQbbvTC3UUBVBhDouGg5FLDjet0SMIJOMxz0gm4X4Og126NB3B5F7a1oEAAv6QQjeNbZbm63W+GgNQDE9NpRFMX9
# DATA 1iAeAGoHBTAWPx8Fs3VUATypXQJDO+qNO6PRKOj3+mGzuQ3YH7e7g/Y4bDXHwL22emE8CAbNwfb2eDwebQfb7e3BVnerAyvWbPfb
# DATA Lgx0+94YtJwbsKPXQNLe3u73SyAJR4N+J2h3kB0M+sFgEHZgUbaiMWB9u9/utLaisAV/ep1+dzsMxu2w3+8DGbdGW7Cpwm4JJBlY
# DATA XevWpNvaKiPOGJa4N+5vjzpRBCD0tgfAJcfdQa8HzHvQAhi3x60AgBi1esha4/FWsxluxV1czChYB8UwBGY2SS/XQAOUtl1Kqa3+
# DATA aLw97vXiJsgNmCgw/q0R8M2oEzaD/qi7Hbd6PeAho6gJpLodb/UH3WY/6I1GrTCIW00XHFL4h5KUmSxv1+3bbq+MgUTbUQsYQ9iC
# DATA /8H+7ALOu3GvG4zjfm/Q7MWtCHjreLvViwdRGEXt1la83W22tjqDdivejnKwKNN4DbmiUtMsAWIw3u6OgEc0w/a4FfV68L/xuNeN
# DATA 283mCDZTE69+a4bAPZpbYTts9zvhqDPa7g5AbWrBbs7RK5cvHZJAX4eMVhmZwHbowuCdbZDznTjc7gNvbzXjrVYXtkaz2w1HvRBA
# DATA bfd74ybAtjXubMXA2DvhAK+iyzNT2+5aJ+26sLylXL2NUjaGgcMAZgsbKOxvgzICvHLQj+LtHmzcPgj4br8bbHdA2vWB9cXISbbi
# DATA sNVbD8jQXGS5BjXAFcpodrvZCppxsLXVCkbdbgsYWgi00WvBD9u9UdgCjACNjraAwQBbC8Jxsx/2QQdpA4NHMr4HpChFG3sds+91
# DATA yjhcq7vd7AE64lEIBNyPQA63W8BfQdqE7RZwjqC/3W/2AToQ1f0WcD6EOu62Bu0mbKR7lspUMFxHxZ1mr0xPAvYBuwMIuNmNg24A
# DATA VDNA4TaItrbgv01gs91oMA6AxceDVhB1t3rboy1YznAM+BoFo3tAmt8jDVHp6JUKZPi/Dmym3iDowtbeCmLQmUZbUdzr94CYO+Oo
# DATA PQKo2r1m1OlHo2YYRr3tOAia20DfYd8FZzlZK427W2WMP2ptD4AoQOCCcB212j0gmzAMOzGyfhA94XgLVEggkHE3asfBaHs7gpYd
# DATA EMmjfnPQydHLanwzvFwFi2gdqwVyKNPTQOC2OrBleyFsoqA17m2BzhME/VYITL85HvfH4Va0DVC1uy3Q6MJt0KXDrV4L9lWvmVdK
# DATA 2Eu0CWuxXinogQpethgg20D49GAsEHIgdALgceM2CP/tAJhHpx8AVtrA67rNLeCtQMEx6GqDqDUGEgHbYkNffUDAbPDVTkiM9PWa
# DATA b94lKmy0G+12a8O78773+3/fxP43Cvi/wf3ffdDO8vZ/6/f2/791/d9PsVZEMPPVoYuFJLxJ+V8sHZRMpytSOOp+Oh5TjTSmJz9M
# DATA 8R7B++r+8vWc6lu8WMxS9eXy58lcfcaLbibJSH1N0t++OPDVaplMdH3gYIF+Cv01ns7t71wyGPMTTvb2z/DWizKHWcV7fnx8dnCC
# DATA yRmVr2ff908OXh7t7b8+PRt+fvDi1cHJ6fCL1tfQ7ODoGbX5vg+fhuta7R3tf358Qjeak6sWT4gtRhvVT6a1P+WWw09fHz17cTA8
# DATA /XwPuOxuxb4FpPKDjZr3/PDFwSmmo1TyG7zCeZ6iquI32y2Rd5qX/eZoCfblxRVjseE72pCl2yMn6lNOlOiWlu2tXPi25eUMlFNz
# DATA CxDOrZHXq4CFp1obI7SUOErwd8c6pglZAprvtCwYJXpCYsA53y1TCn8XPxl+1B6rSs17uffT4cnel1havu8W0aBHuODwrJ17lDtZ
# DATA FlVxsVVdQ6zMHcUhwFF1KmJIZIieqytORny5SZ0IXJepk9tKrE7lXdm2DTniSw0wo1pdlivvi/AevonVbcs73tqidBWqNaX+U/1k
# DATA Z9M6/YDfzxubF/ZPtY9rn1RUjPTeMw5yf4EwL4FKF2fCfP0h3pAQq+s8JFETwz5LujqyWtlUh2go92Kc8BGx5WoOmxdrjGNoBSO8
# DATA UnoR6xElGaAD6zly5Zhqi+sU1bz7qg+os5sGGlW6s1HRXTvryDDgnTQJHx1b2K/grb+I61GaTqqmU/jVmokulQ2kQptO0MkSYdcm
# DATA MH6sVpF3aIgpTVXmkTX/x37rvsV4pm/mk+UYp+kyXpgzSsJrsejIzAmz0de6tPflPLlMVQbPlz3kto14FnH2DrDlB3OMD83tTGUQ
# DATA qoUicZjM5OH5ziae6sH+LxgkfF5WQhnBquJDO6sIRcazvbM9vyIVFO2NgQ/39/Y/P/BtOUAbRH3vtO9oL2C/tdpjTta/nsVv53xv
# DATA iDNLX64qMuuB82KRpSvlMBFQZuG9a/1SLmQ0OoaMFcxCUCBcfsTLucDLw+dVZkP+D5kfCX0qiB0albdzEFqkXDtvypJURxuVjdp5
# DATA 60KzRSoOpdmdTmi5ZwAQKNBNuZjeIHibFeDO/S5+huHq9q4ydZIDVT1lGrxNpqvprmLyhkM+WHAzf7S8iP/PGdt02gErhmFOymoS
# DATA LKimgznjbx06R2rkAdI5rHsFiK/mBxk2i4OpGYuuwNuVn+kUQlVmAn22HNoh4QBcQZ4/Al6qdbZMU3+CmTYuleRlnb5ugetkVBeB
# DATA dckCDo8/wOid9qC/9RhcSUeF8WXG1jk37Fkfd45FTOKeeFdhI5bu0BZhU8cq/iYMV9G1Ou7oulJ49Vy9dfHgvno9y1bzOWWjqh2l
# DATA 4K7U/vUlLEOnZnLx7WVtOVSOdqtGc5D1jYZkoUUXjrvVXrhjxrpTsscqPUVPVeUp2W+4tqRw61OFXBJFHe2Ub0hj94OZlytsRVVq
# DATA npsqp1QAPpVTSBsrRyKunjkhunkBaww/zW//HDT82p+L0vnnrHF+DSpnTY6OPkIcOthFoKhmTkHWWljkYhUaiYgyUltkc+gdQL4l
# DATA 3gEP0wX2YKrHfFO4Vc6sCzcmJ1W5Y4YFc7IzOXe4VHA1/R/5TiOkA8WwvyEcWCjP7IZsNXWHd3RAJgBVtwMpTKyER/Axpq11XBS3
# DATA giWLuFK8JJQBW6tLWTIpm+jIwXe4+jsswuj0vK7OxKd1dJEzOlsuB3jelZs9ctmYpD0Wq/TYZ4AcDq+38Z2yNOS+uqooiTQJu3KR
# DATA sG+nF13xl60WkhRYp8hVM4g/c4u8gkDNy/jV/XzAdbggnhyG4EcpF1HDfVBxRIywmo92tcDRmLj/PHNR2+OLxdewHqfnIgvSl1/a
# DATA 4pha85GVWqHevNx/iZC79G4ht9CmvFLUepJXVzNO8b5SwJ110eka4tfX7RXIBtiXOc8hU7+HyEzxaP1SSfJtoQPcRNYrsAmUL6rO
# DATA Gkutbm9QqymNXssXx5BSiAaGNfXPzJFuWUncox9/LDNXMOzgGHfF5dfnEF3QneN3kjLN6fW02FWLVtRa1/LtVRW4PoIqWv90FEdR
# DATA Tuu3lOqc3ShnxnO2Y74C3z1GZB30V7ARbItOjGEcNCIHX4XvuURz63ywc1FiEDpGIG2D9SafoxypYUS5kK/I/PvriquuFzoKdyXS
# DATA 5+eJnMRnT21j1O+KVSRD1jW5Wvm6ZB+gA7fxGfwHjy/Tvk9HP9tN0sanuM6Hx1Xuu1ZqOQBJ5QwH5frKGw6iuT9C5h2408wKYk+p
# DATA gHJmmWYhrmE2dEomgcPz6YLdymKHzSDJwDawTBHD5ApSFQeBiuXHaoENygPSFTsPcbUzmAOIq9v8ImY5RwR3SiKSuy91OfAzMBul
# DATA 0q9+sSGle7WX0TxRopexhzVGnlTMOA1deeTrr/M/P84DgdeMF0hU8FjJn3RB4WKNcGGhPH5LvnqaGTepMWWpGzpuhtqs2xWtap7O
# DATA q4rP1dZxd/2aw+bVVU3F51qlmkXxokymhAEIKbsa3kMiJV0t5ys6N2AIs/YADfM7inRv1lBuqQyQE44PiYK8V2s2TvmgEQFzFiwO
# DATA 4ZdqUZ/DhkRvdf6IEKqPGLHwdx1toe6DIOh24U/ZsRzM7qclx/frNoJc6WLxbc3p+LcqMTK0yhZxllUZb7iBSeXGigoE1W5TV9QW
# DATA ocGCQldtw0V9yD570HVHvXxTq4Ze8nP2mID5Q45EseeQCqJg44ZMXbm+tIst/6aIOCOm8EZeRuV5AvT9dof+i1y72bxQ3bD9Qg/w
# DATA CFQwu4zRO25Lsjq+4NaTtKQ5dKSgwCCa0tO4fjlHucROofb2XlrnrdaOamXamVsWdMEK7aF8oj810IHABTZYf6lpdkKxO7F/nLcr
# DATA JRqcIpOcAaPdKajv6p6+ODg5PTw+UgNzZY8G+0Qf4+qTXqWQGEcz1G8lZoWWizmjzrLmvpEJ52KC7w56jBH3GFZou4ntp4pE8GZt
# DATA qrShzjM5VUDXLLBDOESGpqyKs+rfNabI4SSIkfV7LJnY9q52RWI+jfFG7qhO827JnbWmrlvzWBcaFny8qxQ60ExcbL0dh7ff3SuA
# DATA HNdX7e7O2nhV67YHnGSd3sEQo7rXCdnPbLnb1pe6K54n5ZALLgC1/o908VvuAt2z9vZbNgmf2rYMIOvZ/ayj5rxGcKobIam12iLs
# DATA LxDZMWS2yFJM+WwMrxLfwhr+pMjbMjZV5xpNjzB/6UY2LnO0qBqorDveKM789dtmkyNdps2aOkCPFIHmpJq6OEn3yybwPVd/iaYE
# DATA 9nGvJ6f7lIFrugHEWevuPVQYp3AC3DQuC+msrb/4aDRcxrNYXXbj5W5dLfoc9EHqe90Nqvyk62lQZwD1uT/7MGDJGUAuwfUKVKx4
# DATA cc2FtqIAM0IiC+iGL5XifEocyWCX3spVN1QPM9ebJCnhDnvqSw4DXcEA8IKuC0s1piKaS5PDZEikUVK+KL/WVdsneH/9ONH31pNC
# DATA jLlGAXEYKgemkpCQMvEzhuXHydvdSkMMvE2MgiSLXWsD1dZT1m/pzNE1xw2cIo8cJqT49mPe006cbtdtr5uaav9qy91bOiHN9Nl7
# DATA 1UN50Q6hTSFNtHti/FB6UzM9aVBmmnIavaNvjYODnx6ewpaQbyDCD16+Ovvq7p4SK4Un3/f3ZnTXkhX8xuub5qvRJMmuaBtkKOvN
# DATA HlD3i14lWUl380UagpWCh/GpfMgStky8AqbAV/r5KrikEjuw+IOk6ZXN/rdhRvczJKAUddy9hDdxPRTCfdkF0f+6rKq0PgZOXtPh
# DATA +gIJTrM8mswTub3C3KPykc1JrN8VcvWbSM9OZRmz/R+Nc/GhKO8ekAayUMm0K6kEw8mRjcV0uYitzWT7GlzVY60nQ4iENrzzuuPB
# DATA tdOU6AUdrgfTsvY7KTyQzhWt2aUD0DqgemoYI6jUtd71QMGAfA2DexsTlh7dWoK/j26ONPXN4OEFKTZ/oLSBqmagEUnVIgiBhizJ
# DATA 2tJ1B0SNnpS/yji33nWM+UIndsEDLlmgtF5qKmlCloGmqx6wvspfLI2YQWK1uPZwIQymzf9FjhjkU2+/+/z/VqtXPP/favV/n///
# DATA Xfzb2Ng4ibFClZ+t5nRhTRxZlZE5h1tqWQfoFMCE0Agah6hsjFcT+27ae9L9KV3/GyTpr0aiz+hfbvVH9Ll63snBq+PTw7Pjk0PK
# DATA dOfzSFICBv0Nl1fhopGkTybpcgkm/RNzga0uE1P4KX9t0/o+ipVlnP5KHuf7nqSggZVBlX9QcosLd8Zlbu6fq6qEU/wlPwz9Dj3f
# DATA eXzjIiHVwufVcjnPdp48uQRdZDVCr7ge7iQ3iTtnsgbMR3XBcNx5hy/3PsP6g7lzEOJH2jlvbm4Hm2NO/ql5zw72nr04PMIceIrh
# DATA qkDLPM0Sqqakb00w2X+VP6w418oVosHmsmvJl/7DCgV/VSH0fKuFNNvRzRQYsMOCyRBLcld5S2E6ebqkjIviTS+6hI91rxG9huDy
# DATA +1Y4QadpYxQIH3LByMOIb2rMxx0UXq3og+mC1FCrR767gOF84CYc58bVqgXICSzCWXCZmQqiPyw8f0bWtGniFe9RtN545PUM6eKS
# DATA Al/mWokGdyIXWVq1h2/Qe3oOU5BibWP3vkEu9mjTEtWos1nQuV7EQkFW9LXL5Q1OF45yz9uRZ2DufJStaHVeu7AXFADPF1u+vKSi
# DATA bzJSwk7pPPDWLOkgF28Gc8/iXc6fQjICTQc0S8lqwpHoymBrVn4wyVKmdrJAM3GJwe9JkMVZI9fr3nUK9mCQvcGen1HxQfTccAd4
# DATA 9ozeg478n2GGMv8eYcfxZOx2Vr6CpXPjBHoXH/K0BHsXJcW1VAVLa+Ngaj2ehEnCZQPFHLqb8crnWs32jE107E9R1s6aG0BL177s
# DATA 1s+18JybLxduNI1fUkd4CO3Vj1EJrpOYHrIqnMvtQ62Xb33oNBFOzXCdW8n1r5skpRvTFKaLcYKqdQmO6upHu34z78g949KWymVA
# DATA TE+0U9A0goiSaEC5B+09MnfJkONj19IaGovVrHouBS2xSB9O76LOKWDi1A2D+RIvgJbp8o8YKVEfGZTdKaj7nWbdAF5zslDUiNky
# DATA gtaUh9N9fCKOUD0sCawxPEMHVRxles6TZJos3dxMK8M8PzaAZK0gL4nbRlZ9hHwfbCPOHVU37/F9W3zJqBOalWYcmTXTuU3iScRH
# DATA ofA2Anhzh9/nmK+MhbUIhyy1lEmfUPl6Ib2KqrMYcGFFXcjcSZFSS82yqHD53OUiXdH9CWpmMIR95Z96Ud+dLWOD6Yh5j/kLZN69
# DATA axDt3WFi8cfUuQuOsyK6d/fCw6pVepFrfEpZ3TdxPBfg8PIDYKZq39Bvli6T30SI2XazgAsHxYo4rSEt21oSGjP3qAL5na0XnLjh
# DATA fZncuj9mgA/mJ7yS+wisquqqC+QkCfsI7dti8yvHqZ+q7LidDq1hWX+Jr3uPtJ2GjkK6TDXCg3qsT01Fy6/UrAvUNSdHAHBddx6E
# DATA PMqBrUlRDWBoUvfucmZKtys7blgigwq9T8p3m6p0ugTOGeb2nsvwrCHpMB/a7PexOJ2nJsYkzn2UrmZkaTqeSGng6L0lG9sMb2nB
# DATA fNgY75sDQXgPSnkzr8Wn0jF2Jado7OjDdUcnnH1jxV75jfO7+se7etPvlJXkPNEyU1AEjAc3T7SzXjiyJ3YX7GZk/fFi4Xp7R9Du
# DATA zb3hSNcMKOHiD16C/n1fi7cxvI8o28SIBNsyUTyJ0aZ9CjzFpyK8dcUO50CElDootetdXa+wuosp1eHVS1PL6Wy8pD/c9VuPC1Ja
# DATA esSp/lgWtpTlYTXFrInMOkxXE74+D53wk1ul2CbLdYvD/Y0r+7ioAPI7gf3O9s5oU1mI4amuHky3pisGm6OUSu3buNa/cRFe2yT6
# DATA JgV9WfZgXJOvYtpVluua9shqrfK8rABbrysb8gFftpLUbllccQmru9roC8ns//Wcw7pIw+9wjAfqv7QHrY7r/20OeoPW7/2/35H/
# DATA 9wuJqup8QOEccpEXO13F9keFBSx0ZnD3+XtzdVvudf/W/Vdgh70Ck/vtGm+w5fuVei12/Qk+6Exqq5zlYq/Dbr4MhZUYzfeukaZ7
# DATA /0FmSky6Ws3ekO9tCTxxEkxHUbDjHFGwrL0a1sjIR2gZIqUIUn/ukSN+XlIhQ4W8OVS1DC6BH2Vg+yjlRy5vpvmYKJmVzm5p+dTg
# DATA iSrMwpeBFBX9CSxu6XuaP26yk2J9F1Y2q1ytyUmGXBGAThA4j4Xy+DnM8T518v1/ef9Lru2tCnn/Pfz5lw+/+PCX7/9JKHPz/W/e
# DATA /x1eYf/+H7EQuK7kIfBn1kG/3BXUcvmnfabOPJPzqY8oM3/34Ayo1rjMgEqPYwHy3zwwA0qcJu30XXBeobTuix0/ICINkECZNHhO
# DATA /NlcJBTIUtAVnHyT0GqOCwzKgbmqzxKCkhM9sxBXTA+aJ+h4Q5o5Z3y495TjKPwzOSMEd44PkwO2BJs+DU4XyiQzOws6Xdgt8UaH
# DATA ZGk1lB8ePAv4/v9SeOV67oT133z4KyIprOQOn7D8+4e/oprwH/4TPP4HKj//T/DSP/ORwZIC+kIsFoh0DAEtAWBu6k5ZJqBgGvW7
# DATA SDjBYgof7h6E+b9g4fnfIJG//zugGoTlN1wWH8vSA6VYhemx3v37f4Kp/AK+//VaeIlkAMK6iSwQ7Oc5uC/KM8LkurOxFVh6p0e5
# DATA 23wHm/huE+yR1dvNd9jhXQM4d+Py55VcOtZcuTDG9wSxrJ533jGUuu7fhRqMh6kUrBgTNqCL82gJ1Mkk6yEbE8753sdkWdrcCBYC
# DATA luFX7//5w9+U7OK/rdTKzl2tuXP9kej4Q4mGVfhq9vyJeDM9feEmOzC+6dSY0f7t+3+AL7/88Jc+/sEPQGYwu3t51uOPvbgQmyoA
# DATA eFtaeQUAFQtc2wl9VJGwbzxr2FJ/49Ne+zVNlG+H4J9h7r94/8//g7237W4ru84E85m/4krulYurAiBSUqnKUKGqWRKrirFEakjK
# DATA VWUKwYDEpQgXCCC4gCia5lpOnEw6K55O0jMfes2snp6sma+zVqViJ47tsv+C9Bfml8zZL+ecfV7uBUipyj2duNMl4t5zz/vZe5/9
# DATA 8mz1/75cYq2RFGNyF6Tf2DdyydS8xt4owdUTz0PEWnpONH3/urVfqANwk9lncbM/Ph0BRb+JR+JmcBjwc5qZg+n4VF2JuvqT7nw6
# DATA ZHJKXXjLnBLxFUknVE7PPhAYnOeygOzlCDFyxJ8zIf7Jy39Sf//dy68TNcO/wPQjP8csILATf/Pyl8nHg9kn8wM/gLtcTynGQDGu
# DATA iMiVSQQHLLJPrxHBQYOp3bhx+0rnhTcDDOAnFZuERUAtkOhwFbWmh7NQ7HMS+gDJy1q+xFchM66I/FbGqbWCH0VG+V+RIf6cF4ly
# DATA qnAOlEQtFJ0RdWYSrFXRw4RqdUMpdHf3pejV8Y2oxJraJZxpH35zClw+YJDwrRbIQ/taFurg2LXkBMIJb1xkDR1nPc5v3MCXTlQM
# DATA d8RIJZiBFQUP804LIl48jOy7KkysN4VD19I7L3okoQncki13g2pgC7RocXaoGv3DFJA3xhBN45RbUb3U4lO1Bd2ELopvnBEQCgNN
# DATA nvOiw/lBzWfjgskFSgNp5d7621CEUfRVnhmHVpBspoqDFAf7kVL+/FRgk+GoFrgDOFInj8mRO5eqBfRuQTWhVBoZ9X/CXv+pGsjf
# DATA gPig5LtQ9FSPvlJk5afIh37pTQmIr+qrV38pjiI8dK5GSG8M7OLg6KzLcbIMNCb3zCBytRajWgbFZPeT9YYqFKN7QvD+Sq0kkXZF
# DATA 5NOywGXqYDptKfnxDYfZo/UCfS7mJ7UTinU3mVlFuXfLeEH5Ln75VXTwatywVv8B5YrfJJBpC0imevDbl/8i5AagUYVj51wyoJ9F
# DATA c0enUhOR8SGrBEfzQdHtHRTj4XzGzuhps4nuUfgWgC6Lklh+zUNrBkIAwwIEToAGFVheAFMXGhQi1e5Q88Xi5+9w+/8siU7sL9Lo
# DATA uPQIiqWaBt72FTAxyD+mjtJfQQY0Ok6XahxbBJ21F+MO9jlyoohBE6RGJ+HlaWVxRn89noa7PPhYwzZE/RDKZ14RDaeiBcKtLuuY
# DATA k2vc0fDc6dKhHqgAEEbfXUwV2meSQ9ezTucShw8JjJFTgBr+HJjDy3+EgyYoqKG5X8ONBo+lFmFKLzTE4JA6luFMiIHZdNrBmsqK
# DATA outaUs/Vl5fvM3+uRv2PxGBf/U/q718uWGkL6SS6LFE0tFOluBV46lcdIibVnIKr6Lva4jX+z7CscCdTy/rnpJmhQ3sFboNjkzKU
# DATA 0HvaEGViji77ZJtyjf8Fe6/kod9J7g+VxDY4tEZQ0GAX6EJHbTGTvWedIfpOKSPTs3qYRN3hcHxKOkB/4up6Ks1tv2N8Utl1da1z
# DATA 4djydd/tiTSPcMOhtwJfFLjlJdyZMCvjP+Jp+2c4XWVHTwtq4AnRdlpeCdbl3BehyZ1i3RE+lZQwLsy77YIldDw0+qk+QxfxZS16
# DATA z/N+jZT77opev379PvQI10ad83lviJS+z/cU9pIfadvG7LgHGguObiPHRUtdwXji8gQDPsW5Xi0eUSgL4PHXTgrlUC96GIxS9OMK
# DATA rBcrVQSv/02qMO5TMO1vtSU0UqXUoVG68Af6eViBkwj4u6+pZLD5SOWp+yfMhQoaSXXkllBQlQkslwGIKmVFpf4hYCYSKw62AleK
# DATA Ceuxp8WKGxUwT37ieLdFi/udstSUcKw0bc391i1UEtTSg+H4gBIh0NWnxAOGGOSSsFPeTFyWcbYXMU5XVgnAsbjSlbiACZtWi3GG
# DATA NfCDS4tqvxcxzRdY6P7uD4GZgbVbmhh5cmuuHES5HHKZo7hAQLmEcPLtZvAm3xsnilZrHvGkoAKTtIqE2Ob44aXIZ99keO2s96za
# DATA Z8gYRJerz+rY099HLnJX3VZVUvvBLTcsVHUuW1j7hl41DboO+KXvSdsc2SRC40yL5PofUBVk2o76JWs1r1gywv+D0GHzLMjHzr2C
# DATA o2I61YqDo/gp1AOlejwZOzn0CUQiVutXVOfnaOffcjtoh1y3Pa0s9ydOqycj8xZz+/RnRp/ekLl4akT8EHaXoUgB7/XrJhpQWjOL
# DATA 4uQkORg1D+aA2lJSfZGX1qNvav7MmCusnpig6lg+ew1hU5eAhuQdWgIowuwV28QTFfaUNgqgIuH32QLvXWJGu2eFutFsvFD3u7Ur
# DATA +hw62Yx+H/5/EP696ud/W71z+86/+f99S/5/e9PeqKBDqS60lANLMTKI/yk4xgG0CflU3WBtsLeiUyA5j+czKou4IqoI+Iz3hsXy
# DATA qd8Ox5Oz10/qNnimOm9+zXqz5SPJdaq36RBEbkKecZ+BGzNYZrE//AxHlNhyqGapw1/zEf7tppCDg0x5WUaKUc4gsAoOO96iu6hL
# DATA U7KWRYNh2BhFqvVQKWWbGJWX7QxID/5hxjbkCYznbkvM9J8oGqBjFRT3htVRsuQhKK+SR4Y8kMxr6aDViawn/UHv2WisBOtD0nko
# DATA 2RlhZ2bjpDgen5qNgkQONwpKs3PuCQWQ4Y5h27f6mCxP+KqejCe0O52YRAZwxCmkHF/yLqOT4LjqB/qmbd0/m5RpyLysRJnzZ2MZ
# DATA rQJ4i/wpe4/8Cxjy3FQnemSUDWFh8p6wB/+3uiz8C2jYgobQBAhuKq5bWzStj04npOGObMyy2x8zTXDEEFGyG+gxbr1eryvtY9Y+
# DATA Cm4VpM/+2ne7UNexl79znSugzwYqVt3AZt0eAlhIr2E+ECYvn9xkNnlfFzZnzboP1xMb28A4x2KCyDVDfYyQ5r1Zc7e7+Wj7wUaN
# DATA kI5nXXhnfWah4B8mq2PFFsuh6cGpjb9WpAVu3mO82+bq1zI75n/DW+qXah7VlZTunb9CH5vfgg7pd2BfhmVR19Bfq5kN7uS/efVT
# DATA sr/D7fufyQ8RDfa/fvUfUxcIsstzzVdVnm3HySKFR2nL7keAA6VYkFZC8M8p6lX5Z/JjmJ61NUzQ+FzdtUCty7OhHuAVk+Am9FP1
# DATA 208CEu9Xy+pS1YQWh+oIDLhTKNeNZhAP7gFkz0GnIlxlc/UEtb01Lh+HwuasArBHjsagVtdEp2ASF8iP2JCrQOT9tPtw63vufjK6
# DATA U1NkZ+PjsIh5+2Bzp+Lt7vZ9r/5SjevyBBK2HVKlL2HT/UpuSbKRi00ZdySs6B9RL/mITtU775CBo/TwXGJgf6/2Oyl3/gGH9Ivk
# DATA 1Z8TUQOX3OoBqeOE3t//xP67eiLgI0Xp0N4MCqRfgQevekQubzXRwN1VJUB4rfwygfwdxsmjN5kMz7outaN/IC4LL/IOO9WXFCzS
# DATA KskbgnLEGHRI44IsDVR+n85xpw7Pt7s7D7a3Hn6uzir+Uttr4/7e9o55sLX90fbDh9ufMpiqvITy+VDFjvB02DYdK2PNOfPiqKMm
# DATA 0nSKSUSnnugnRB06zg4PCbK2eJmKmCSJiogoxdNMXZbm/pK8BNHV59fsbgC7Aggw+zoB6aXiQoZw3GpxRePai4DexWYVppyw+exb
# DATA O1w9AYTggG2RR78/HytRXEVV+eFQSZdOyxzDY64U7K8oNB8g0HYHfQniHkQXhHo1sZvIsEjpgEn1kve5Ga7bmUkb7Q1t9EbozuWt
# DATA MGNoMDyztrTeRH0fWRHqWlon80RV0YxSKtloCheU3HwSDLIAOOgajwEAaCM+I45EFx0FOVY5vWUm7PVKdTjWLTGSlaBq9SqoWz2T
# DATA lTuLqc+cpzpdQqL5T4pC/gNKgOg6qNuGz7XAGO6STMp39sbhjxHn2XbSzjTbYSGaBqYmmEMTQgQlaFPNRxrrtZ8aCpR7EUhkTDE/
# DATA l5HnlFCGVOJrskYkijGBDeHX5EBtzSbIVdB1/x/RwRB9CVH0xliSUGSuUw/r4AzLf6WA0kxyFz7ZT0FfsMsPjVsqYy53j9W1UN/i
# DATA TDwtkAqX6whPbS6s5j4LZGB8hw/VPRtwL/jeTR+hFa11k3LQ0BMKOtKe9HDxcW+KqoImdBHtj2raqYsV7fI3czUL2koNvyfqsnw6
# DATA nvbNb3WTWLxyf2vjKf5UKk9cUxcyjq9hRZU48GfkAU8M4ifIEX6T4EIqQYTjlkBUf/WXaHL6l/ILqAEZsyqLWg36jrF6epnqPDzY
# DATA C/DXn8xzQHqFP4+mvWcnNo2KAy5UthSMV6Rx0lQB9krRWDEYINnNR89roJLl5N0SoOaL/IyfmqpjUWm9meo8RKZN0z+ufdDKX8CK
# DATA 7CdPZ523sg9gH9hQG1UjR8/A6xvt5o1/l0oyCumyc1By17hWQgkCKar5yKOr8IIA6yBJgClPIaNJtwXdBxrSNltRV3Y07D0r2lhl
# DATA hT2B64d/dCZknQgZs6u8FTbArxyoXfW5SQ2vLragAgeUaCX8QKJu/G+hczwaIG29BvNRXzqrHOnAPHTgwE8dsAtxtBkmGAFXAg25
# DATA iJyjBnU0KPy9pEPBFyPCAZNheGDo4nDHg8Gon+LlQLzXYHBQAm6h9LskCbv3LdoOYOZSTAtqNQHx1TOjFHnjW2m2f6vjP1ntXHns
# DATA HGEBEUTnNJaL1jnVdNGajlNfcqTvxlNeWZECZxnR9ih9+V+Zg4AT+8+Q/7LI+itQCShCRILtLxLdi4SufHEvxK1ng9ELJ1kR7Tcc
# DATA ltzE+IJ38WQ6fnFGRhw6TQ6rqSdfqIVvp4e9fv8stdpDQyFqH7x3TSTHbTY6mUsiqDqiErUPgrJspweNOXQVb1V8YzKckFWUdk5H
# DATA at+MEYSdPlxxMd1ADp6PLDEZxagJD48JiSEhm9K1UfdK/4XhGVDz+yJtlosMx7sDZo0CeHFNWl4PLZ2DSTnJ/rj2tLiBORym6ITw
# DATA tHgrq+3/8T1FcWv3sgAAVfj00Hg4JSf+ozgCLgBNHT26hciR9PftDtHNmB1UXShQplsVbtcjCSukqZZOyIjUVOAdAdQHeAYRakkI
# DATA e0leJZSvkRjZdxxcUHHAuC+qM0g60vOU4qmpEnjEf+uaznVNYU4nN0QQUGqOKFRQ9oS+j7hNjVBK5QmlKpBrnKM2GKtyEQuw528Z
# DATA P6EmbhpoIEsa/sMLT0WD86hRCeFHFu4dmSOzcHTivFMXy09/D6IR6EhAzvk5isG/AIkXRd2vUVnyc3ryFcjEv0OPm68UVfob9fQ3
# DATA KDpNc4j0yYmC3JNXcaRacBWngCNUi5o3r/46LYdUNEljARaqngjlYnDbIMHKmDcsAwE23rZaUXMk1WO+J0HlJkOW2P2U1ynIUhWq
# DATA +FEgM2wcuyer3FdtdRAD2Ohjg/x4mNG+yWlBsQlsPkijBn+Vn3+OkDshva1nXjDau3feeae8AUwncCFXRPVe54ftD3Qck1kPph4t
# DATA OdeRVVuJz4rRdrAophsaPUfwPPDywOtQ3eaUsekc5+zJiyVIjIAPOTgd4W+rbkYh0J6pc5/+csCJ9+1eQ5uF7RDca/EDrbvzhDVm
# DATA KoSOh5NMHIzAYz0JXMvv2rCHIvxgOh6hXodmVN1+Z5RTvojI9SXBOjxPcE1Rn5uJ39fXUFgS9GgUGkRN7PhKrg2bskf+9OsXqXCO
# DATA waVEySNYVuoL3DqgKza3VMcN1FruriKONkDMUPdZg4/tRnKPYCF9Qu3t1FP+RL78TrJ3nCuOW8wSvevgNPXms+PxdKBO3eB5zuGz
# DATA o/wUOnWPL2WUE4ustxOAFZ6Nx2HmmCNtZB2MyrqA+sDp4BmiCLfd44ULImxBJjyV1r0u6JrvyxQZPzBe7MR+Y61DsL/6Kld2LaTr
# DATA k7kLqhZ1V6P3PccFKUpnxI3W1nSummnRul248Jp2+cu3aLmMzt/sO+U7GFoB1epDCpYt7BUQdEbBNA8N4i/RD4uhm/JBIqhIxTB/
# DATA qHZ9A0OprZ6PH6MAyICX/EgdDi8k2lZiT1CdgzTEmYLmjtI6p4zTvdQUBzwW4TjypNNgUDPFA4ExJm3HvQE7lolQC9drjl0ialBU
# DATA j5W9JtMbqQ0o0ZCZAyULTSfjIfs04jO1AA305pizk6wDLys1iDq2I4Lduc9p7rVyrZ7cEBpDMPAMDtGFglF+3Pfofr6rySQW6Hht
# DATA IukMya8MY6CxSnrbMYpPxHQ0QSoVVFwDFGpVvHbIgxh7XDChVYRPBSiGbmdf+60fjMfDmkQ85L9p0LszWgVDODhtnJ5t2Coo1CDx
# DATA biW6efyshc5ISp7JJ/BHjbaRtEjrAHtjk3Y/oNf+Pp9yF1pmMHbABY+4uBCyBnQSiCEL0PDTIs5q6kp7g7f1R74Y6EkzyPuDkwUy
# DATA gJVzlv6ESUKD226enQzTsH+1igoweWlz9gIOA7lS4LjR3dsvkQWZkyv8dCLjCHwOYDqN3iAHR6vQ8KR1wq4Jqg5OVd2TXPFK/QB8
# DATA QlBGlb+BqfDvwQihbuUjcrlUnGKan/aGQ0Ybv8HfDsfjyUHv8AtZH+ivu9OcZtEx2hrdtRV3yIGvpt/YVJRnE4xKlW0bVgKHCphO
# DATA jRIAO4X4mqotINfayxtm/g91QfO1QPIiZi5Zpi24xqG6WpUCDbYLKQI+KXQlA/iHv7auVHZdnLsB+gFEuo4p2uwnxvIEEw30WYs6
# DATA SOyH43n/aNhDdNL02SEQgmxJ17CfE2gX6vABF8qAvf0WTcD/kOw93C0ZlFrq8bRvDDBsyVzCWGoNT3prLj0l9gszI5BpoZjlPbTH
# DATA wc2g3xuqL19vBn5CfkVgufhTuKXDNd4fv3aaMl1yzWXQ51317pGOrjD9NOOvOefJjM85TFnlfGC7iHQkBr543P87Wve/JLAoHPEn
# DATA e3uPdwEKB/5o4Ph/jpY3hDmRNpovPUQdvTnA+P9zdLL6mYklKp+8Egg+GOuSy7vc6oK25Cu2UX1dtbZfhXaoL1/9hd9ttNMhqRT0
# DATA DH7WDFk1G5t++HqAyA55TFn07ty5zSLAi2nvLNqIpNUki8vfC5rapMLc2ru2OQ3IbHdiu3Qjk5lCrAMumV9arxm2hZ/oYexuPPxo
# DATA d29j/WEXd1z38fbOnpbWuErZDTpjkRZrYaf1vNsHMu+H88obtz5rWnbzhvOJWvQdLqKlNOeMVnY0PNLoouq3vdyx8FoQ5kQMyYc8
# DATA Os6mJPt3bzLAlQD52+7gut1nFz4OBlaH1q3by7kP/Vcy9r7662T98WbdOVkADMRIQV8mn6kmA+cyiw3EzmWul0hsa8CMVO0pvN3D
# DATA IJY1EVH/7fzFKr2w7gn/zGhOwjnBUMJfS+rKlJDo667HA3iA7u6Aob27eqkB2P6rD5fpY5TKm5jr4rg3JYvMAj8mdmOM+SShrObc
# DATA kSJuJFAr+dL4ZERkQ8c4Yl9I98vrK7wobW/1VuDAgQXeV/aSZwfQQlspHYzxECajZnw5HHcNO3qSaxnJ0TptLOEPZnzro1O54kWR
# DATA WacSMQGy0idTTKGxn6qx7692LteXoDU5y7BWD2iYYV28kuTRAoSLS2ZuPIGaTFder5iTqgEKCYAWyJ2W/fCLjjMZ1Z0yYtZiOeM/
# DATA WyS0uKGn0qepmbz8exQ9/hK9L78E2/QvsDiFkZPDmPa3ASTdr/FTes6C65f88FcGWo6mxLtyqYdoA4GXtEypngV7T2ub2XDvLEY4
# DATA d8T2WAh6OEX/D0ad/5mcGvJNRhw566xP/kGCBQCxn0+EZx89IOdCPnENB0B4Qa57+h4S1w+mNbwWr47fAV9limcqZCIIdTtHTQze
# DATA +ikCAAHMtaYRqVhL3nBSNXXqifovuP/T9m/Zu7qrdSGNcis5v8D0l3CbMj9JwdJK9kG5ODkG6PGW+oO0AYgWSwPhbtGP7EJgm1dc
# DATA kF3Boha/hsVvIzJ5EEswVtj1ReJqUddzPVwgZpIRzfom5C9mTstCMtdxKguqGBzFxnCt7dcdk9agmDMxXlA1Kougio94BVLPUBm2
# DATA LFR2bgcuAsNJ0BvVxYrelPVIg/3Dpx9ix9pB1SQwrkPH2u5OIL+GoyP1N1hk+MrgcoVrccrOqaVCmQFX6Nx03mHL+rSl0cS20sVT
# DATA wygJrbSrilbHyishsFA9rbQqy245aH6s0hneh2JkJfVs2PuMacW63ahFwExlxhkiuHIdQBi2qZOsvYAyeH4a5AdTDXBPo1l03aB6
# DATA +Rpeatm0G81gSNWTriAER9O8OK5piAnT+7ovo9UrrKf+WhkAF3Kg7hKdbbv6RD3d8SpxdHAkTbcjrwWGIKYQWL6H9kv0NkQ04cGo
# DATA WeQzzv5TSzlvFFk9XJgr9H2KuCpS9lRwUMML51xbFIwzomsexxKOeZy+MSmAwauV3GBT05wjFsiEYNyu2iM3n/emN4eDA4v3flMJ
# DATA CunygUn/l9GqGCGAgNp/RnEn/0DBoAaVptRdb+/hrpKe/otU25Cw9Au8c0k57Cvtcqz++x8lPCTOsbZjnJMvZosdMUHjRL6XxGXt
# DATA mVSn/TCfQjpgVYbnv1U6NcjetR8mXywEjCoY3YaDH+X9rtku+7wJqhe02l/FGwyxRdwAIqnvTU11eUM6Yw72y2pHDjeynS6quxTZ
# DATA 3lVjBNw1sTc7IucyRAuJiXIqDifUDN09LyW7WdEuN/8HaES4SQs1xQ8MThN78RrFpd5BPK8m5NH/znj3woXZvtynCjueWzDUgOxA
# DATA luQq1N3GCSdfMvLrv/i+aBj5+Beo6v0aAjT0teZXlSFifKTvkSea627LUQAlc+2k0nxxZk/BIvq9b6hoJ1rF/i2CEXMspmbeMm87
# DATA dbXvW2RmHXVUfI14nT1nzBKzMpr3BZC55TSYQtJs7P10l3vgbnHHovwIB2vT6Iit/iAHKxGKPdX7nVWM5kNuNgv8RQklF3tJZ+FS
# DATA kbYm8AdtaD9z9grcaIEFcMRIfHv5aIfOynG/pJer6rE4Lpw51ghnakrDt+V2WxaisfA6RhWiWO9GsMq6fEmk38/7j2GD4nfAB7wS
# DATA ZOVXG8sVQqH0/gLPiXoipJbB0aUFuJJV25HupwwE5zmq6tQK/zNZ0DydBEJUI1JCqOn4ehnW/UvGzndB7AKDkzUsRUYeG7D/RgsB
# DATA +Lmjn4WS7NFiV9DbG1SbdqQQEqb3AusJ7ideSH0YmHEZ/xRs2svaUtq913dWQSmetzT+Ze8l+mBKwalGzvpN8ERZcFMRFyrhCgW+
# DATA mwbtIlBSC71GfNlcM7Kr8VjgABz935uy70A3Fm00UysrPao1LFdQsLjO1jpRq+MPbtbVyaq3EkmYpe+AuN4aHxJVY8446jEDTzuw
# DATA 79WXXhzXGaVkJTxdCspsuu91M4ompbelaISaHtDWx5tbn3W31h9tdD9Z3/0kCyMwItvUofaINRcp51Y0zJ/1Ds8uNZPawNSdHU5K
# DATA gDpCy2lUwyUeGqGWOlTnjl1pchbFCQcRV4qzYMSVH/nwpXepuwdsgjEKmJW8+jsThQqGRqe40ah/haKIVKJrzbofjsG5HFGZ/0sU
# DATA jv9MejNULKajkTQ2QMeIGbfXLjKd/7dp3VSM3g94dyFzeVHAVmwku6YQ7XSQamzbW8e3ZVW+y8R2GDNlQIgiz+oeiYkoRvFij9t2
# DATA 8TXGSU7Arr2pPnNYiQd0Do/2TcmOnCnYe3q6yEc4C5VRxIAXa6NQyvTYN3HvBkXRNQiVG1m5WDyAqeqh5rIqeBdrV4LLzXx2eBNr
# DATA vQkVNfs3V1cj9Ttk27ZR6mk+kCht2JbDsEg3bWMBiy5AWncP5ii9I2TY2q137z0dXUKxFYkzRe8ySqTKWaPI5wopUDTCVL1gekcH
# DATA rrKP3nWItVlEl2tmkgQM7SF6YlYti7PYUL5xmh8wzLGh8dsPNrrr9xWJf7y+98kCXwZsM7AUhso3Zw/DR9wxGxAU5dxuY7AXyrsQ
# DATA 3ynurEHZWNAm0yQRyLtQKKqTIdBSrHR5/Tx3wY/YMA3J6FKy4/RDXQd6h8cFTzLWi9sQ1bHv2PiBtDjmciea6zz9aGd7a6+7sfWg
# DATA +2D70frmFigbpW+EGPnj9a2Nh7aYfmPVH2C9h2uug8uhHnqTSMFdAK6hiOMC/4dO5tBWaMG7tOlBh64C7E/gkxTs5bX2so4J7pzt
# DATA p7tPPuw+fvLhw837eip0QxhQG4JOhDJlWdja/ojiG8y87LtGL1T1j5DsoerntPc8b0Qgv03k24oQVIO9Gtk4wuMjum+4oLY6yutI
# DATA m3D05B2mLR3VPPfFtnFcKyc9JQsd+PN1QtHcv3vrjk/Gk4hDYB0pykKHNdDulsmAEdkxq+i/614p2X+pd6XNLVHpRRgdrducP1zT
# DATA s1Bj5ai0SvVWl1a06AbHp6O87zQYC1CSWjP3i3r8mGR1x5baycRBWIC+dWUSFiNAnZUrUKlvk0ycR6hZq4KWXbhLzdssIKGPNP5v
# DATA 6cLHS0OYawn1wbUjBxubx0Ugg7VWXr+NxQv1TXA2l1iZ9ss6yUFM7GrU2UePJvyV4Vai72OxVlxqJVBVa3JOAaO6Bxj3ywHGAjLt
# DATA gfGQFMzCyzxBLFTEG3OdvH3Is6nfFTzJeB6WnVASrMwXVA/5tbUT6aZExlqj7KQy0EEMu6kW23rz2Tj1g31f3xtG1lsaRiTTjPKw
# DATA bEHjE+aFEmHFemzLhBQhDyt1T+eG27rHV47PCKKPvnKTuf/iXtnNSUNheIqi1Lrz6d2KcnQb/ytuPG3HyK8YAQfS0T8ofYO3Stv3
# DATA XQnhj/LpbHAENJU3ebvm0Dt5GLIF29aQh8pmdsW+KtppnaFLSqmsJSSZ9Rd0TlWpa7as5jHiFGqnkbCHahfe11W2g0YwWhFNDG3u
# DATA qOepjU1Xj0Fqx5G6lU0KUkN/YmKkOvMq1H0kF74bN/hTj2zhTEincRlsXEuP5sPh4TE4AU3yEzhTk+nguSJw+DMrjYqNeJyov5yo
# DATA yaV9y33nd3J47ZYBesaQM+mTEEzSVMQgLuZ3FZaLKUn+Zj1rdSoRB7gcmr8QiHB2xm2X8uuMABYw7NBT0hOET9cMyb06c3aDik+u
# DATA KCMsquhq4kLZ7MVuwmWCgFzGjoXj4l5WBzDbL/0L8xJjvdZeov8Rl1Zq1cZw0APXFMqtegigEfCpL1B/4nlmiib0j2wlnr0uLnNT
# DATA xa7Urft0NbF7SStYXDhfvBiVovt3koeIB0fpPOYFQK1AplHiE0UymR+oESVPdh4mhBlPmWQZ1o0wetUMT/OiaC6nlaJw/Wc5CKBD
# DATA ylA6YhLAm5c88ksxa/izBZDJpZCFZWZ3rtbL8DTqTxRvkfRR7ghdF3r9aHP6xqOt9U/Xvw+KVNCPqamj+KGY3gmXRTeSOaiwijIs
# DATA OaKyrc4jQiBd8/elHa/5y2rf67BQx/NWWOpIRaqBS2lsSlsu2q+eQ5+ier1AvkHb7JKI1zG4a8PyTKUlyNdRAms+ykpc+31abj/o
# DATA hPzaqw0ZCbimG9A2xvewHfsO5JVEXBuLw4NGc3XCB1OLlsRCMcHvvZgxzKXi3GdMBywgk6kHvFAozAe8Q8zjhskC40CODEb9/AUh
# DATA jmSxedZDPZ0qmmDheDwHc5k2nOxkHuaQBNCS2EML4XYoISFDJDh9MYNM8SrCSOzwt4P+EStmMKspvSHni8oL3h96+h3kjSVWlXmn
# DATA HCuGh+nVpGhDo5SDqRrM1JnbnKEQK7/LfEC0OHqP73SlA/AM9BSJ/HHPHZRktf5G6OgyFzWTvZxQ8MYJ4Qw4YbroeB/NAFgj6Xtv
# DATA kUWDphpu4fy2E8uzXMTIMm+4AO8J4r4mBonpMG+oQzrNJWhTP58U5sfBfDDsM9aVul6gWgW89SqATG/U9tNGn5Mk8DRRhApVia7h
# DATA qAO9QQmh3Vwy3gQF3LZstqLSGzHxXv+sCmSJ8SpzjofSAW01sguUw85w1s99yGqWv8gP57PewRCxsjbTaGIzcIcnTDDcWaal5kTt
# DATA PFgZaJ8mGy0TjQlpw5FAgSXCOF6WmCEosySZOrmSxtSgCoR5RmxauKaaUEwHWadUu4zHA5RlPJ+1b6+usoqaUkGKD3fNnxtuzsfL
# DATA uOhKJ01y0ZUQOMnLX5H7R0PH/L/6adQH3ALo/FKDlVJeJvYu/ydU5IAf+q/VUce8cHhdZMqn5EkgjDIREsdnlic2IKpH0ZMduofD
# DATA oRvmtJJQZ95vQLV0I+fgyiyaW4br4zuKCKRbB/HG/SyyXyPxdzJpizqYsKod220vVg+btZF6qYksy5bm4UsaWCRfFtBXHG+KoW6v
# DATA z6WvxnmnJ3QCFReUdDJ1TTaSaA37mE8ax+Ezsg9pRBSv7+Tu4e9uGkRBzElcNGm9eCyxHHiS6WtmzVVwpZmjHBLgmy7KZHCfMYFf
# DATA 1uuAKohA8/IwGDvVJsaJ+WBQvc35CB3eTwYF3Oq64y/ai6DiXdmGqqkLAF7G3PU6YbF467p/J5TviMh2JCWUOHXS8z6zSaJsVxcK
# DATA SG50tyUObZccRKQ3crogaY25ktqFXdQhL0+VglZxxMAtFzQpwkedk6aDHUq4L7dHDtrZ0o7GURnFEfcQjQlPoduEzO3FAxAaWcaM
# DATA +yI/kxmTLknIbRoeEQ5v5nEZ0DeGWNBWAx2F+M/o7Qks6z84loNv/rRaPUOAYM0HVCJlu4DWXKBa06obuNb2ycKyQWJB7k4nJxgi
# DATA W/xsUVawZgKuqC+/QjQI7Rqq3XYha6MJ+3CsNlc+MI5AdRna4nqaYRfYGIjqSjJxeYTUz1TO9o8m6JO7k95As8jAOIRszj6sEyoz
# DATA FXZQZhcZODx1FImDNiFuSe7v8mW3yb5ZIKPUw35EJwf+j5J932Ci5BpPO9Ek56Ja1okoPcgdYcYK8HM95S1vBeqJnAOOzUUOLx5n
# DATA TREIqb5QcypLQkodWeIiuOgsf9i16y6pFgyQdmSWnc0qGjFqiShT1L1CmapupDybyNNhCFnJrUwDwl/T9/04AQjFpqj4x2KRFv6w
# DATA axGoa6opQFvJFkyNlb/I7ijlrrrrf3DZql6vDiONuvUESiU37MoRNzucNUGKg+VN+xQtVpKq9+TMYMQVg6BXIAfT/1d8Fb2O1S12
# DATA mCvC6zGr2OC0UkjbSB0Z3sUAbrmMPtrdzMcNvojiuLNy1hzRkMy0ytDXWQUbAxsrxc6ngA3xoYM65n5mvAPK4dipJn+kRh/nTaxf
# DATA LlotJU+n6CvRzxKDatncmFrQsYN/XGGq3E9fb7J0XW9suhafsypxuwy3fUllaUS+MEGUbe0C3orelhnzHYK28Qas78SOdhBzUaGN
# DATA A9XTWJ38Q+ddpdJWfY2xGFjqpg2+xDK9fm8yY5R9LyyzNJXYMtqG0rzmjq7WJDfn9JT4oybYk8TFMbITS1ehDcYTU8qgPss5ON88
# DATA yF+X4yPKupO9qWUk7Yar64Bis9RJXhS5AAfbLdRipdkiCCut5wo8ppfnWsvqxYw0tLxaDCGqAq2YK9AZQdXnFlGRLiatiYiKJZVu
# DATA QU3dYe9sPMfIbUcICdnkkrQkYJWlUkn0LgVLurLcMvKN4kP1/Qb+qbiIuG07Klr3Em4yKRs2tFQq5deEGGeD2nkpWp89pq1oVg9v
# DATA QWIJDTxMP4P5F8CCZks5a70ZxE1UaXo9U+Tukb5PLePySl6cdYYpfNSbyOvToqQJmc6y+zyfDo7OMD6eSVFrGVUW33TNsnU8b9OY
# DATA qstRAbfCLd1TMjLSa9sZyQSyCqW/5c7XDHfWeD7RrjiJHL06da7q+BhpSUUGYSegymVs6kEtvdmbDG5CdqSblLsjJS8DaIP2xU2N
# DATA CDoBrDOKGBgODprT/E+UiDxrohmxS29r3jtk2Z+oGR+qd+c6E1A/7/U5hRVO7clYTcR4NDisga5/7RZhLJ4eQ+qmoMB75nOhLvN1
# DATA J2CN4w434R/yf9MWr7czUGUoVqdmrojcs9mmHFsZV+40niMl9wSxaoEbh5rg+EcH4/6Zm65H9xSVeLW11Vt3khsJ/qNmqzxBlJdc
# DATA DeoVyFiRtzrlK7UGh7eq9L4tybt2UDwcq+OzDq5bYNCqIzpIRUIpUhtZDRMqCkG/hxa9L03yaHLLJpSfr1/99OWvCb3lK0wG/fJ3
# DATA GHn/C1AiRu4k3howD+J9igqpJtgfqzRclFKMYMGU1D7Nw2Tr6LSmGKMqlUDq7LRInjzZfND0RccapXdBTzbItIvtH3JQ1Z3VO1kV
# DATA WVh+88UHXdvexWHWxZTX3alQw8DHvjTXK2yQEB7JYpjnk9otZpRxrS8nhSBUhN96wDyE36P1vLyaP3n5T+rvv3v5NZuAIdMCYfWF
# DATA Wb5j0Au/NqkrdbY+Mte+htn3mpBzFpsG/leLO/SLV38FABJ+ck0YXcxeH3K6crnLWKG/NcFrUEwAHAvdCGxie/RJUPSVFAIUvAFa
# DATA 8tTTmuNnTTKl4Z+OuhqfgELVBltFKta9TCMdN9VXV2GmzTFU0QZZsgqwWTWImQtzvTXkiWpo5hA32yRHnRbIQVUp/Lu5Pn02h+3z
# DATA GN/UhHzb7nb748NuNxNfNsHnssef1FLTsxQcO8bgUdPe10YtY9PSee2k14J2WRCjUb8Go6OxgYWNNahumRTHD7B17ce4yYDTKzGu
# DATA Ly2j8W+tpOJ0F+UVvpT6sVzstFxZrZLAGkbqtPUuG5VUXTncFhsn1DNbd1lOmSXqQq+f7F5ZGU7IwsWwNh0B3CXTX4G+xObjk/ls
# DATA rm6yZ111xIfzYvA87z6bjueTWvzjeKd0KTWc3iFuvpS0ADO1pgC7q0S5dupkQEmXrB98wiqbOAKnq8o2eLRw92e8kaIWJhJbPPWu
# DATA x1R0qJWVqKFotUPV127cDmzgxgAvRDa9A9CH1LNCsYkpc+JrYt0AMd4G8LCfGpfFf6B0UcscGj0au1juNY+0AZPThAMkECLSlRnR
# DATA uMmcGJ8zPW6OM4QEjeQ44/YSQRkSaqSCvehOSkyzAfh2c547/IRu9e4Y+DctAv/gyz7/shGP/MCgvMnf5DiIv2X2pDDpHQhx/tz7
# DATA GfBstRYaKJIPzxZzkYLKWRUFaGryL0m+ZAWC/MschKRNPToczYaOCOK4I3j8kq51RLjHwOLGBV28UFuIzpGUgr2WKokLznYdimx3
# DATA 7+9srO8lP6YfOw8+3dF/b21/tP3w4fandUp9bZuhu13RPOpjA7ZVNaLTFK920IIrwOJomkfwogb/qfOTh9v3v9fd+My9NrjSTiRQ
# DATA mvYc3tD68xMlr0nF1KItqFVM9SQfFRCj0CsOB4M2exqDJXQ0a9/KQIBQC9tFp9JuF3d/twu7t9tNrYd2MXg2mp/ggsOfvWFzd/Pj
# DATA vY2dR/XE/v7kyWPpXUjP6Z8aVVBPhr2Tg34vudFtJeT0OpjV9OXSEVRJopFyZU1eJ8wd43v5GV0lIrcqEp93zxQXPdl4MZgJVwEP
# DATA 0Dmnygy6z30O7cB9zi15YnimA0pf/r29apjLpLl3BN46UbfTBa6mCC8qIc8ENNPvAIxJUbM/+Lf//R7/d9Kb/uhA0aDJ2TfXxqr6
# DATA 3907d/Bf9T/v39u377xzVz/j5++8c/fuHySr38YEzMEpXzX5r3T9v3Pt5ryY3jwYjG7mo+fJ5Exx+NHtlevXr+/kvb6iHbg90gLB
# DATA BBFNB0MmUItTJLNjJU0/O46FKaryTVXLCvNLfafTv8E8ChQLqF9/pp8+y2eoS+GfgMc2HBzon8BR9N/jYgV9puBSropotgy3Ll1k
# DATA ahpTFFv/CW3qv6Vqx3vm9NXV2pqn80Gf+sDEV/cBlQyKY4x7fcWkDodqQIlxCyBNiFEzmKuvGjTrZJT8AtHXivdwAmLVxASiMQZ9
# DATA 9aItYm3IgwqFCQ7ksyEhK9JL2VeU01OZoQt4WjHrD0bNQdGbzc5qoZ+nO4L0EfkyJyKEUFU7HUAgCEn54xEmRu9RBpsT/X0rcWV0
# DATA 7hIvfZP/rdGwkd/RyIlrDUaT+Uy/NNO7NdZmZV/FDko2/Y417Tw0iviiN10uXoO7K97alQQ0AdMXiLcnxTM1/eo4qC1fT0b5qWpj
# DATA 4fxAw6Z+9ccPEfH2HhwcPC5HFNCHuk4IorSDWZ8MbA+73cFoMOt2uWekqB9/oTZC6mAjWcMDqU5MRCv01YlRaBaHx0oa0H6+52QB
# DATA MVAlF0bFakNgwQ7bhBNvf8EanYJ3EP5Skzc9oz+Ppr1nsBmijq/eHD1Rz3p2DlB2Hc9n4gyo+TZ165rT+HjabQ0kgyYs23sz0LVb
# DATA 7zRX1f9bg8EOIdYaysCPVmstvVimxzv5yXjGtK7Q2h2K0KGl7SVYcbK7+0kym49gZHAYoEQqg/iGR01cS/wLF5RWsDlVst5ggqlD
# DATA eKXdr3gfogfnZ42PxtPT3rSf9xuPp2Nwmk3scsq36i94Z2fggubOpi5cYoI4gdSF26GlDF/igILobs+fPHYGCAZVZ2BEYYd2NYMn
# DATA +gbAMRROOBrCUot5AT/jCQZVi+Dom+yOd+OGnEcnN6tdDHcvcNn9dH2uejgd/IixKEDZ/GGuLtZTpGn2c3vp680A4tX3F0cjVili
# DATA Jn9U8w80u6zDx0gXYVpoTcRdC99mTS6bxcdxH+KHR7PGHifYcCfqReP09BRif04aplXKcGNbDGfWcdtQPCRXFBq21RTikmu3BUYS
# DATA nNSPN/bYsr6WLeHprTZKuMN2xO6B+QELLm4dmMA2/MeQ7bYh3w7oUGgPw+uz2Nd0TUeGoO2jdxYZSDU6AIO5OObJ27e0cVLYKMtM
# DATA lJANhCvKkvcT/9tFlkOfeIEIp3ujSMtYXWqnz/ISR0Vmy8LOqnsSc4O/lMHQ+EGSBBG19FVZjN3jJGv09pdXM9C4O7e+W0/eXr0F
# DATA /7kN/7lzQRi2vGHfS27Fm5ZmPUVD9AdZ6eoH2BCLFgY3c3LUGwzzfgs5RqIdwO0gMhm8GVmIWtReWU/2aPPGrJcVk/d7nxX1yShH
# DATA XTJPzD0wIYPzzIkqepg83t7dg12BHrN+VCt0Tt3uTiYUJmcNc0KBgm/qSQ3xKo7URp9ljl9JMR/CIe7PmvrGguiXXtV1KADPfqRa
# DATA b85nhzG1WGllg2IMhLU3o8qajKZRS38ArPet1dXW6qoXNEN1NWc/AqtUPPTQNMdlda30TTvaYT5f/EWv0CVqfumm7XNm+8tdVZ3+
# DATA gbAxj57nUyWHFuADX/zJvNcHmW4866HyuA2APL3BiGxQxjUebn4OiydgArx2kjeFFkcFoAvfZaZqVufDIaYrqk3T/fXGD3qNH602
# DATA vtttdM5v12/fvVDfeHHzpfIpibz9cU7M+mgwQ+m9bzM/JTQP3sac5upDDJhb0cE386J70puggEJ3IhBQ1u/vbX5/Aw0g6ual7k7g
# DATA QJY+2Nxd//DhxgOUwwYn6j6Jjx9uPtrco6f5iwnYFeHpxmePN3fo6XjUPaYcubYKk7XWzh27Mpl0arZ3C2dk9MVofDrSeoFE10Tm
# DATA LuhpHdoBD3nQAdsmgRt3sQAhHa5mda8EfNadTXtHR4NDXUYu62ryXpuagD++u7r6ztp3v3vr7Tvv3Fn97nfX9K0FS2EPIoUWjW5z
# DATA hJ7bCfdC7d053GALs4jgI//sDGWzyMi6sHtnXV2MBpGOxvQ8zZrzyUTJwhaFT9dnbihb292djV1FfdVaPlj/HP75dGPje/Dvo+2t
# DATA vU/gj8831nfkZaVsoQrV2ngKcQbYfGK7Rf5jvSkcOoRx6AQ9Ai6ADUkzvhm97ec9U48BX4DPkoP8cAwAIKagPAacWod23D7M5L7e
# DATA kp2O3K32MXbI7G5r7PAb397qfrL98AHUf1Yk+gzcQ3vkczquwNf6rCE3NzhAu89PLR2xBIq8KwyNws9xtSV6zw/y6Vgx0N6oSCDU
# DATA Gw8sw/dIUtFMNl4c9+YFBn8cHlLCiBP1O6EGEj7gTeeCC5v5/bbfqDlwajbXgtQMNM+4pyyF0eTjIh4ciAtjClXEHlCzDTpnLjI3
# DATA b5Frco94vof+ku3ouaVJh0rtvrlnwaqSo/lsjks1AmthkaADttUryet1bKtaayB0u2IPPSnAY43SeCqBJvmRWtx7Sl6eqWs9dfGk
# DATA d5aoVkfEC3pDxFlJigkI/Jp29J6hW/KKw4rPLdtqsde83uItXgND29fhAmvlDDoP9CqlTISWBvFjbdm5pYhdY+1W4/ba3q3brbe/
# DATA q/7vBwFsTco9fQir+SGEPqv2mIQ773Y14WiZiQXvGWRhm0AfR73hLvB1hB8DcRVzw4ODXw35fZYFwHqpMAmCL74ZiSKFjIWbxjgX
# DATA aZ/73d4sDcS0ff12nWDb/bkT34rszgOEKbIt8LNU5o+cC2LahjCLGpfKkoZa0+dDiGrGWRv/kHwXiuNef3wKUc+FGIat5jLkewKa
# DATA ncPxsCXOAotcqHVlEDDSPgs3C/2dkrow3WRdx81DLHHN9pr8L/DnE7VwoHeqiaFoTZ8d4GP9BEvKoXrFi8IWdZFSdN806+P5DDJ9
# DATA ufcFrfDm0vu6FvL/pFE6YjLUHokWrtZom75ZNaSXHsdma7az5rage+qeBrqGZG7OAOjjuyjbqNs+lYBft28t0+fHuq9GH+uIqlJM
# DATA 5aA09SeKqtOck3O7pJOPEg0RTlFgKgiWKt6zrXESbmGp2ZUZJYXU70A0lWu1rSwrHOK66r0mHlkTEXKFOlUjb6o/9xtrHX+fVF4b
# DATA 1u7W796Be4NqLltmYSR2AKlxtb6vlxTHYCaCHUE6Y05EF3pN8wSGy5NiFbjvMOB5fhBe3+qGsxlfS8zfyjcxsM2M+nmfR/Od5L5Z
# DATA mkQJRWqzzFBFqT0Yk/y5GsPpcU71n6DmBjlwD3DnwFkLJBi+kOP9kSjRIB/2Ucp0rmz24IRkxaUcSE31aC2/rMcYWBnn6hiiyKj3
# DATA 1CuHJPEbPS9kRdDbDPxvQarRbxGC379v4+TjpdXgyUfZ9zrmnrsmOZSpVxYJzHa2bjU5g2cjZEfnhZpZ2gmuaqNwstMX5A+DKIHm
# DATA 8ESZOAICX8gNBRzP9jD6UQeJlu6WDUjT5KcLjdZ6k4Fz9dZkUj3XWt0aap8gWBYib9DMfPPgrKH3DsbpODQBRDITQNg7ysEwZs0E
# DATA ErzImj5lcIaxkjrZSi3MCw1FLYvag13iMTQOE58FuEzqaOnYqwL1zCgvgn0HLTv7HcrsUse5tDx6fHRU5EJNvlpP1sgLwq1UY/ot
# DATA nKsPqMa21hzSTwQJ+0MU7swbqt5lbCjjxoGs8BUB9e6n+MvN2+28wM2NX4TBMVDQqnAQaQoyyyxHVXH62flAIx+ryxwaonGF7pE2
# DATA UD/sJQgYmqh792DcT73YUnA3Z8Tjfe5NJwyzDlVOGcE0+mai8n4/mJOxJGdRjJrG8NYCoROhDyaTuBfUm4/Ay7UW60d2j+ZC313g
# DATA h7OiIFNgCYQFwCVx+3yghOIvfFboTAh0U1TzfqyWMnWKdqfUw6Y1spxf1Hst6F680g2sgu+goPTOwTjFOg0M73BQ/dm/qUEta0iO
# DATA cx5cS59W3rgt6sOFQzGwiAZKZKxIq0vGgE3yL53PJvNZWYbzMnsyecOYLqM2ANbgAGzJqp6DMXjTQG08SFu2HWlc0bXx8Lk2/Jmy
# DATA jBFDyOQFQ1yi878Go6snPoDM4Eh8LweFLtCjs5p4q3gB1J8to1JV41I3+ATsBGdwkXEmQEdTFs3DY9WhmiCyomu8ndrgK0Hjpydd
# DATA 4+0gJV9RzOFIYH8X7jaEbX3/ye5ed/3xZndv+3sbW0BcdwAx/hDWBSwSZB5OTIpurSJuO1U9Wt/5wYfrW90nuxs7kKwXNXisM+31
# DATA lfCkajAuPSKRsBHj49U9Xt/d/XR754GsTn8CfRKTY5wK+KdhGSChGZ6BfbmJRc2xYPWE/lPe6VqmtQu2yiN/BZkA8BC6VBHxBbz6
# DATA FxhQbhVgUcY1YFGiQZ8API1lz/vpwJM05GUEtqGVf9pt7XpOX3SxQiv4UP3ZYjUwfU7l7Y0KzwvUI0aU2m0AY3XFBH3vFpsY+4es
# DATA FzOMWhS2OlkqCxYW9q3IqtkUtlER1TvpnYGhti5Vu671JTI5/NDqO7Ubtr6TqbsFXMt8qy+FDbmrSzKeeFDXfRKyf4gXYiqT8peG
# DATA UtSXFl3IVJktzXsFJcCpJCg/svT3B0dHOUL30Y3gHjY6VnMGvERJvB43Rn99ZrbnKXcFjwXPfaonXz3Uf8o4q1Z0uBdZEIzqDsON
# DATA SdW+4/UEHDhK3cixOtxUtsveAfcFCgiHyHuYtS1Z5HTu9lDrHrUNhUk0TWt6UcqgJVi7Zct0IlLqPUwa/qGe4EZ9hDky/Z17oZV6
# DATA YFc6YkGhlZxbIeMCpMNe/0w9VDdYDDae71/XC3KdcqrNNdwIFNe6XcqIc6jEE/p0wWegqFNse1Zw89T97CKVXUTlDXoFMtmgDDyq
# DATA ipYx/PvZeeG4YF2LaNjjaa568Ox4ZuzmkiOq+zoJz81kBy0fiV0GN76oPz3rKqHHD+5IH6jVU89NhCgZ5okMhkfHxXwwsT9nirDC
# DATA mMmpM70vXYvRmD87VocEuvYB7vREfQBsDu0LZ6Cw9rt1HzbosHy8EFwoOsPSByjmWTsMKuwOKkV5wfUDmkb8ZTNQIWQKr7u8qCEx
# DATA ABsopTJjMtG5p83YEbJYTtctemk1rbUutRFk0uilrtTdypOgSoQHOqyWIgfVMC1z92a8te8k69Y3CewrSv4djhW7ZR1TYkB6yAMd
# DATA HYkBwGZ0OADkeYTmTw6UgNofntEdsBltyInVf/0pjk+zvvZq7sWvq5hX+VG+z+MlbTbEwQ9gf09zOH8Tc85nYzsfUaAH2OrGCpJ2
# DATA NE8Ix0SpbJfvuq7anpnKymMuc4tZt77tKzak2IoZNpIdza8dyLTY3ithknoAfMY7UXbJsnCEPQruHWFwrAxlFkdNlXLD3U/Wb719
# DATA d/fJo130a6FsehwG0SyOe+plbeKhFR/nL/qDZ3A8Uc2TIPOYUCpW9fvpKCVzEErAqI8XN7dnw/FBLb3BpD/LXB5KFLnPXIyn6Tpv
# DATA oesdYHWSM8pC5jkV025tThl6CAUs1/HXYiGj601RZ03mr3uJmG7UKxXY9Fw9Bus7i17Mp5TkR8d03MdDlUZhCa6ESBAGWaM8BA61
# DATA qQ8LcC9SXJCd6DclrbhXqaVaIs3Bsg3g1aUBVxcNdICecxx63l5TN/RYIyilhVAB0vdL6w5tZeJ1WXeUeNIgkL9YxHmsJ2doJiiP
# DATA bg8+0DehBt+Eqr7W8ebRUHPYaWuoJXfvgPDo7dVVIT/osHE72a1k7f/9yf/yNvgB0n3T2BQjdzqTHYkjdBdGyi4KYL3kXUREuaL7
# DATA 8B/tbm89QEj10qsKEZyr3TjMU0NkMI8LSZUoX4Lehrz0msLMJQgANq+kYUDrVVW0ORxKNZuVB+Wu/fcQu+pn4/n24z/fuXVnzYv/
# DATA XFtbu3P73+I/f7/xn9uno2Q8UsL0DNG9+nnybN6b9hO0V9xLvsjzCUY5wQFTPATBHtAv5cz6QD1XBxKKRyNB8YbHmexECCc/IcAI
# DATA E5epjuJorH8MJpzn8vUjQ4+H+Qv7Yz4bDM2vWc/EetqkTyaOND+ZAKlYWdkDF8NEZxYFPTHhIOJspSs729t7WlNPAMCmXAMhFQ1q
# DATA SrbyYOOj9ScP97rbn25t7HT5y/TmeDKzH6UrT7Y2vRoLJEp9/resgaaGRMtW7m9v7e1sP+w+3tkGVEm3tvnR6U2ZVLLZ92uEJZqO
# DATA oce7m3sbV62lIIH9/sPNja29K3dlOKCQwEfrn3Whgu6Hn+9t7IJTpA2UMS/huRKhcQq7exuf4fym6f6T0WDWWXkgpDmr9Metz9os
# DATA XNMVBMNtj/LZ6Xj6BcgHTfYI6kOWi6me5xXKJdU+UbLMAA3YXG5ln1N6dlaAZ7bVhRGyUa5svMgPd8HtsG3OJJ/HpGrj3MReKdqt
# DATA 4YlXyKUSuwmcqq1knpX9TcJ27qx82gNe9+FZpGNqLvSSbny0+RnMzr6diS2YCYx17DyF/NBDSDijHylmegAr+nQkhWLCnujTJJoS
# DATA cIKKdqqXfv3xY2jJa+g+rmyR2g3CXTpK98/tlxduX2g/JHv3H8c7wvG4XIzMFrZD1sh3I8wIh1FlDnwuOUfEMsmh7MEhaEDNuIrD
# DATA 3gR8WLskc9PDipTD1Dr+Vyak07cU3oFOdItxNTU0sjmYdJ2SmFVvYDL6rbghJXCzHrwY5ggotJpgGgB8MSi6uGEOe8XMfTzHtL14
# DATA g/JvaxK8cj3hYocc8rv5GOpR8zfKZ9LVKHXMryAUUluZydOplhaMmaoSE0BPqK96oPSO9HS9k8EQXYEHk7sYxZi2UjL7WxTXwSSV
# DATA bR6pg0B2+QH07Rxp/EVyfr6SYJp5li3hN16CQGoENdXxeKzlTiVSjqfgQ9VYW1X3ELDinuF+m8zuqa8GhycT+jRX16GGjv764Vw9
# DATA nqgbDxd5fre60MWF7hH8pg4NBkd4978+HF/nFtXTc5qHi6SAfZGc4+gv7Pv+dDyR9R1R7HDJGPXb6lGq2tT/AVHRC0dpgnFqa9P5
# DATA MNfGOGFQgkOUjo5mFPtC4cf4AYHw5fAA10OfTncb65qatJQY+IeJJcqqLVK3IvGhv5t3COhB6+V6I/JexaTViaqbqtOgQL1RQRdF
# DATA iBc5Svs5ekKE2+opYU/HOo5HkHZoCsodnDJzu9PDaRzif4/wvykTKtF+Fn5RUZYzjB2qy+LpYNQfn9YgBJb/Nt6C60iP+mbUqpfk
# DATA jXw4HIMDP3oLqlHdz6dKNESCAXIkxJMnTC6Tw6m6TuecrJzm5bWXH4tGl5Bysr7GHrjaPhBURU3b1jgZn4LfHsnSAzBLI1sGja7i
# DATA E2R31py9UMRvAJh0AFXWtIRaSRi9KXqp/vHT4oY9/+rH03PQy+AkqAus4heg12k+UlLl5sPNrY3S5JuxqSlwsr1JT3FnMH7kwjlj
# DATA tYfYQTGnSRFJ82SiLvN4ZBPKXMMThTYWsKVrjAiiJWhHnRV0MBKdLaspgV/LNn3NRUCDJBoJ+eIJim8Gq+ggUUF43WUJ715yNOw9
# DATA KzRrvqcI3lMRCE/1qgXO4c4x97kJ8YnZ4STp45Xi39vGiILKurLwEBNBwWBAOnsLFiuFrZG+i/GZF2n8+EQXSjaqZulqLfIcwZ9r
# DATA b59QHzSxkbC8LKKwMxJA2xlXK3TorvKuktLGTn40p/DyhMvr0Ih+HW9v42kPfaj0Ta558gXcniagHG9jU+QthVGpSiRqp03ci40Y
# DATA PLGHunfUt2h7ULeHtget0ZhJdDNvjduT6SDNhFPCBPLaMhaaGGFlhmfOCRwX5AvPOQzNd54pRxXjPKW2hM7FidiOlJa9CwgTNUQZ
# DATA 6S7KE41yNYrs767Wz+03F2mQylnnZpiKqh05UN5L3uKa31K3Y3WAnpoU7thRzj4ou8h9b1/hglpPblQNEXiOoguy19qzYzCaOWGp
# DATA tgj8uvv227ffrtrB2pOCrlfCcVL1HPy6UFvRPD0eKE6QqmduFLR6UJpomSYj8OnTz2nfB685+MMrgm5/ka+BENcy9U93rsZwDVGq
# DATA 1BUzV78WlMeoyz9MVsert25Vzc+TEbh7J08++jQR66jrleEl1JBO4SlU3fmsx2AruhB1w+df8LS5293c3dn4uKa/0n3F0ciHJQP2
# DATA vwvH+Brj5CAwOxC0EcLVk9KY+pNAvibOoKFfxh6xdsvLdFpWR02Hn7mWbzeaRn1TqLtvXhOHGOXZtPZBS5GG7IP91cZ3O+dr9bcv
# DATA +EDXeUhZJZWHSeFuYX6B+eiEL/pkLy5ixJpJDx1FLzqVOBHVWL8M3fMSTQDPVEeQYMaB280nOiNYTKGSln4N2SKW+Apt9nYp4sBC
# DATA tlqR2tuKEcu2xaGTuBeYYywDpO90MOxc5Un9BkZQOoq4l4K3M3hzvqE1l8kEWLlqcujCPb1O/O6KfMyoa+EucDJ+njsM7KrchCFx
# DATA W5ZEVChhtCDA/gcYQguPstA6Cg4C9A5+3dLO5shkJzHeil9NDEu1zg5UyzIsFtWTPE30Wcg+/vvhlmagcQ5i1lNdwLp6Tav4wH9r
# DATA DNV/h0ztfeBpl2C18UlaxGqFFV0xPgTfcaJKn/rq9PvUzFNPi81PHRX2Y1wKtkTUgGH2GkfrjY+arZudtzKtxK5ZTqp4a93+yj7I
# DATA fNbqrwr2cuEchZNTyXr9naSpAza2v9bxcI2APpFgYT+61mbaAhd8oiAnvQlhNlE1tzo6urcOXkz4hXf6lx/NQT4cg/v8bKw6Mp4d
# DATA o/s9ammky7+iuTGrBdNaC3Go7v0mECBCfh3GcaO2H2FsHTEzOgGjZHZg7kxtlH86GyMvHJ2lhhWp/2YCdRHNRPLgLmS+OAzmRTwK
# DATA N23xAu7ucVoOz9TBR98Y4zXjdsZhdlZcOKTxBdLJIukqrL5kqhZKH24sN5r05HXenAs0vQenpLVy6R55cwwWNjVzF5clSmxUMPY0
# DATA uJ/X2YkRDqy63bMkk2Xi7p6tXHIh7WZcKoGT3u6euBWZZZbAhnlvNJ90J5hxlhAltcOkq95Q70wed5kji4IoSVvVOyjGw7maXgIm
# DATA aDbZ+EQKpllRwbSPNEPiHuFXLZjm2fGFQPowKccR2uPGFHyhi5zydrHEUGSkJepUBBAhllzb1tYcesyb5xlyc26NZx+Bx0fEpTuA
# DATA 7WBAIuT3D7e+V4N2DK9fQKCDKWAhS82C6eeFhOdAGcsESNqZwdMBSrqpXUzZQ9MrFjbA9BmcWKfrRtzQsUq1sDWMbpBdonAHpxIz
# DATA N9/f+yzL4s36VTgy1IPNHXdO45VQHLZXUS2QxpyaYLr0A6RSMLI1+ZSFK9f9Issuva7IeeXixFaYjytMrXdWEVyVziqFuXsdcg5s
# DATA cMAjfCCergUb4GQs21sPP/fTsdjfWx9C8hSHPlWcGx/YtCqLy/Qgpljmwwvf4KlFzgL/GY1rWbX8Xbri4igk0Z2/7O6IYJcttyM8
# DATA YifQkY3kXaNQcAdHl0PLoWi2dPP35U408LheD3ih8GrRR59WdVueHTXetYCXvLkOjwfD/pQ3De+/Ss5iWbLkIKE4xl3gCFHdjMXx
# DATA 03unwOMzpfbR51bxbwe5B3gHJkEHvhG8lSDE3EgGQHTGmaosjMOZ1T01kepicOYsaxFZVzMYzVGxZ00362IwifiFnEX6iq/aR2OQ
# DATA kfXFvGDmHWlzmpuwTvztLLYu4YsHSpDxkWVRS8EgTiVWAMIauYwBwHB/awJw8ji43UILaC224cChML7h+Ew5xBTdD28S3k6uw1fW
# DATA 7t5+946FB4DPAnHfp2XQuUlvMC0wr3URg9cVmPIM0lPXmCwjDKILtyXD9VAVS+xEgcFBJmVKV4/xqb72lUCWAOLHAcAKIJYMpmXu
# DATA ZiQmv6/xAeR86OLQu+A108Y/nSMu4XooCztC9iyzK8QofIcp9Yg3BTobkOhfg7+nXUi9ZfcrGufN86pmSdAfqmGoncieWkXSaODX
# DATA lPmSoRtOKR0AmPKc7YeHWnSiaSXjYFdaHIvMmWRvk68I8dIxQYgU7NjiDvYPlUjwM9isqeP+pVUUWItOwtnJDKrRrHd43GUcSjEi
# DATA VM/Cml9lfneoOq69cobDvcPtomdfFjfBpPuEZtbZt6hmq/W7ty5Sv9vV246Hrb/xFv0NLDgpVw4xTpaqvUleBan6g1ulPYEiEURn
# DATA QWGMtFNdaxbHaSjNGZ2dQ+KoBoeqsaj2ZDQw8SpBkLFeKu6ADhDqt6QOjMDyS2Ogy3QlohQkcQedORUl/RY+q4HvvWJVhYzU0p0g
# DATA ndTyHdQdqgGfx+rxmNxG2B/4ud+6hXhO+6kXK3DQK46fjthRKGnk86cjRAtyaClsRKoGVHSIqQryCUCW5odJajarKQPjohKgGcgi
# DATA mSxpLNGJhSBhuNW0TX37b7c01p+zIRCpBC0SEAHAykP+3FatXhEto0LwX10IFBnF4AU79k7mo8PZnMKGD49706Kd3vvDH7/3fi1L
# DATA vdrAxDLLiwn4QWKrqnqowysFreQIPo0u6s5NFfyzaliMYZNwKGwn8U89d6PzVsrpZKKXw5L/4QfOsn2H8RX/HWoxCGMGfv+Pzu9l
# DATA 64cOj6cgc/UgTxQM6D1Ic4FKDf3MVJzhcwZT5GeFf9Ms3SbeVuGDbknc5XaaPkZKdpGwwzVDsdQFYlgAyUJfXPUAjs0heUN6OGQ2
# DATA H65+z9lv1Z+Nt5tra81V78mtpg4EvJBQWjwjIKSTVoIe7K92oHrdZfFircPw1opepFEidDoFsXiK+I1+VAK6022myHVqmgjPj067
# DATA OiAB8URMWmwzPfTUAvlwZ1owBG4vQ5KjG2cEMj289xJZUt38bl2SStBE6jjORB+hfVlty2/DdJc/19C1elrh/B2adMH+lC7TL5AR
# DATA KYERRp024DcHmuvZhX8boBIANkfzqMjQrLQoeuNiWQ3oqMG21YKaeeDe8ghH/fxF0g7mmLbD8QDdGKHIe3JRWi6OIE4nFsOtRyMj
# DATA 3Rd8+hYYbZ01FZvSFMHNiZ/uOzX6GH1Uvs1djFsRzMD1Nc+pMYtXuGaWvFxqgNUmDl3tLe7xZA+8kKQ+B8ZONxNnu4blEh8FuBjk
# DATA UahrN4PNGADAAU9jKWYb/ZCnbreoH+o5htCZjNX6IMIq6f2OCxNoPfCA67uMFI17kwF5x7W+uVvCTDGML9R9x1YeuwUYsuOUjpp1
# DATA glLhBcKHZ1UL9vGcQiOM1GUaB1hS5MwCjd5UHEb/xQFgAcmfEIOfRRsCZF2+EZlbhB9DqCF+eFHM1QmPoT8v0ev9lbvSGwHckbqK
# DATA DwhQD7UaukMpG5keow+Gzk0ic0trRxK6mjnFA0hneUMi/xlEGtX8hL1M3rdOJo5qZ5JR/IXnT6K/Fj4ssHq2wkUmZ5FlBOY5ccbg
# DATA 6DDl8jjIaDVqinI06UIaSt30EnX7kYKg0g0U9Au2sF4pi4ZHHg7RQZSNIZakCJslIZpJEm0lXgrAS1NsVR4haPee7dCYYIHSlWid
# DATA tVilaeXxR+5RIsG62930kREr+CyLQ4TdpBN/Sbrze5u30i0gl9gkb0M+QRqK4lAJJlojtRL2Mj51LmXCiPN7YNRmsgGeJaOxt708
# DATA PSyZrQvNdYQnto6JPBk/B7wHoyInkBnxABw9fe2AjG2ug/eQ1hBMCLSt7WqCBbPBHkBfgfFmmaOhchGmbV+NKmswK/ExMMlqx2jg
# DATA ht7XeLGQG4aKMGyidqBuIn7vdDZOdcOuOyTHjA4pBqBr4sy0I66wumg9yUeYuSpjgwL+IOWs2+OA5tC6aJHMm/HaInfOLKsU+HCJ
# DATA TVYX9qJnFx+xrc2ItWAD393U+Rv7A4FDmYYKx3CZOLTY20xulLvYTkbCHDB+WNy5xOF7nKkEE23vHU7oVCBse+BRa6i/7lY7ceOp
# DATA l3PRiIF+eYvnj9Aunw3WzrKlwMC8paNI8NjaaSqL5SvXTDsmgJ+XvzQuGEJkbfi7yyyOQ7DCpfGd4XxNs4uiRxu0a/tfS0v8CEs8
# DATA dtKFCpmj9BJePQtrC7cUu+3xzop7/4R7Vg+4HUzCMhvSX9da4DLHPlExj7kyx74rbmHPxTCyh2m2by7eysYERePVmHKFzxaHvVEp
# DATA S9Q8sy5Y4RL8dEWHr/lp4wTXCW4K3FDQpGOgNNZyuPewUXI6ngyQzQFcRxP0j4hhVcOfGt6u2Zcpj8C/QzGeoFauS7oqxx10p/mw
# DATA d9ZwvGsb4F3bBEjXlHyomi6qoXSeTbgTxtd7kWsU+JBqT9hyzyyGcvBhHfjP2mBic3BCfGvaTFEaUD/QgDohSWAwCVy5YurPMh8u
# DATA WxteQXQ/wNeMtV530PVjAn+iJopKiAShTYrAzRZNC66CGi3boI94Wc4Hk4smBKKuhGmWHZKOxevJndXv3pVDNoLbUWogWJ6ODOzK
# DATA 43HB0CsFKFtUQ0njqBp6xe2XJLQh7IQ/YYqq3fXgJ7RzI5D4aUXocO2DFkYP/5hxGLIA3sGGXKlVv0hCBqCqt6HHd+7c5pjjhA0P
# DATA yfXpYeOwp6pQw/Vqa6ji1x3KDYZtRZuf96aDHq5GbWHcs9om3FWel4vE7U8VzzpKD2dMdTApD/tJULrOypGolQq7jzlNu3YvwSnS
# DATA 12ne7vqlfxN3yAdEs6UM0wC0KTtfq6OBVafO9pu0ExbZHHdIYTpB6bvyODk9bLe95XCSHMlm3UPoT4JjlBpEPe3wfEnujB1xKgoj
# DATA n4sm4BwoprhPleARCiXXip5GGCw4j530psBHwaOf6Adye+QLZo+1YGf5WqriWE3yIaE4HOQGYje9xPXiSIkL0CTxxiqDK/VHbUMd
# DATA zDsaBOQLGJzva0PliBcidJVw48JZ5Z7A+0zkuoTPSq6TrogCGFiJL5yUGbSP8+HEMfg7LkPW/qN7z+XLlB01eu9aGqPIdE9H3wA0
# DATA HRADKBzssuvV4G6qM2jdoMFFK7gE/JtTWxY7OLxUJdO85D2YOrvEGkfbFN5gjjRaKuStrPx7D9FPCqnD8aHBcWBkvaPD0WxIDhDq
# DATA ZZdddnX78CwNXdtMUZP9JXTeNWXYg/f+zsb6nnbY3Xnw6c4iZ16wotzVVhQ3aMRzvrXt/749b1036Mu64MKUAWaznjnpr4nr1DzC
# DATA FZT+yfQc5qu78ZktfgaOdnGICkC9ADulM21xHV+Xwld0qErhelrpp1FL9hXiXMvBfjgaSx8cEYZetLClAQTEGSLjXVHqWiqK9bgy
# DATA wvkGfCjlLnXVMOFDNGWK4lOwWi1mfmtTFjp7p2uvXsVbTftKV7mpXdmst1Jh/pB6NqF8NdbFleCVf329jCvhJTTybFXdGkvHzFAL
# DATA H4oZ92xoyxcDRWxDb1QHIqlbr768w63fX+MsnLSy8+T7ut1LWJOzHwxtHFodzBBgp1LfOlnU1wE/rtsEHMvbj/3N2vedLCTEvu/5
# DATA Ua0bse7zMf60aPNUb6CKPVI1kZV74TUnsXwiyycz0osy1u/vypL5dsNPCxveFFLqpbHYrkaeuSeoXiqLgh3VUkLZPZwNkTIPCg1O
# DATA 11ACHSoXF+PvCuFMACKm6VUOqtR7gfN4E3SbX+RnRU1yyBjHKA3CjQyzp5ofNdS9ChLZuI3bgDLwYVukq6t7HYrmn7H5KaYnqEZb
# DATA iaSVYZD5kpweMltSE9Gj9Y2+hr+aG1vbG1t79cT82tt49Hjvc/Ng47PN3b2qRC3lpJIOgGeYpQVU5J4iyo1vDUHXGSh6najIpaAM
# DATA ygg4gDoKW7LwukENIR09MQB78vlBAGQl0GwrwDt+DxBXqkmQ+ANUDbyHOABElbYIKh6Aa6BY7b2S0vUCzCGSkWlV/cSVWCsl27T5
# DATA NL1Um8Zj+/lgPC+6kQCS6HVL4kygejdeykwOqhY5ssbZHghdIRsvM1kJ4xd/6ViWnVcrAlnJgroFbNB93U7QOB3rjWeldqdMO3jF
# DATA PrSeXpBBR4Qn4ElY7qNE+2XRN86oQRUXSLOeIxqd6baLVOwM4TWRToGMow0m0AXUk2jgFtDhTmAnwWpcFIhyjMUlToNAShljIN85
# DATA RaxjrT4imYxutGBjYf+05yplW7FG0AB/yMdxcPanrxXxa4vDLjlV+HgJkbnHjdHtopNE1z2xgQx5zubeljFDWr+RViKBxtyj2XJ7
# DATA pV7b3dsS2/YiDniGApZzDN2pYVO0c/46EX2wfxjb8sQQulx4zjyfhSzatFeoE5zZsEjJyjhHAOlrf34yYctm5q8nqV2NgvUq8lBY
# DATA ktxhXkcsJJxsGbQQAbkIxChvhwsRKtC/uKoJY+lABN4mRl/GoNj4gFUmF1xa4qy2pguIEtlF/1YiJ01vGEZBlhu2FGDbN0Go4e8j
# DATA 3SwfYOWFYNGCR+j6sjuu5FOJI+fkMMN0ZVdKZIbvvaRYFOfgZPJC0ZQGjfuOx68kXoRx0TqplKlVv0G0D3Vb4HLeYEd0+g64ZloX
# DATA 4Q7mByoKMeZsMBONGIy7TkW3G9xoZREklI0JOe+FCc5WF37c0GQ1nijMVoXCd1Vt6rbudwRSmsULD0Zo5gg+qGogUNmVTZsT66mT
# DATA nFHZWKYzzEmmg2vaZkFDRQ1KR5RvGkWksmhJB/kNBPhWeVqudIdFNi+dRKRfcifK9K10E5Kx0/ilEPhckSkAXeJoHyv2hUPy++Id
# DATA AwlE4oQbez0x6bopgneJxjDQzDmQfE7dGJ5wDbEQ+YW6fXCiB+i7SlXpIiXaYkXaG1GmRVRZens3nQtDyT0hjNfIXtMr0J07hrDD
# DATA 6L2j0lgGlLSwJWRjq6ZCaweIbxndDv+MqeWqd6xHeS0MUuW1NA5K7Zv+IMHE0eAFBCipHjdoUQVy0fPxoF+geeommqynivMXitxO
# DATA x4VNqTAtmqXKhG/hgq+bvbT64cp9g/kQBk/HZrqs0dMxcnowRFBRGbC9NAcyilzcEBjZSSQ8xH1q9wkHBORTgwhSi21gZoBaP3Wk
# DATA i1vbEQSn29uiOXSoVLNMKDgPBnw3OEeuMs18ZjGhXXjmBQcoTiQvpRXySajJtC7oWSU6hlFu+AxPaDgwWMqhVKxYrSR0rWVor3aP
# DATA vXI+OllZtcFXzBIUlHDo5fDTnpLA9dqux4PSKkAgo+WtZ+3r3WmjWw6lZm+jiZQJwc53dzgq6yLbPJjRZVnAm9vslans6Yj7q/VG
# DATA BrsYfrJsrkvjhaIdKdeMZktYKErID93U3jTd8bQXJOR7AQ4V2xTl07KLn7d3ZJaqgKmYKpbIgMxJj//15X9FbzbYlt9Q7t+F+X/X
# DATA Vm/dXX3by/+7euudO/+W//fb+J+flFf/LmaXy897CAqHIpqtF5Kmq+/Nz9nJ8JJ5e+vJ4/k0fwx4OyVpfPNDJU0U0dS9Z+YxJE1X
# DATA pOD++t76w+2Pu4/X9z7RkoZV2VvTdWrORldJHr3h+Bn5WoJLna5DJ5u9xZlmZcLZR+tbmx9t7O7ZjLTg0IuvwNT8cJ2e3qVHGPuo
# DATA c9TevRPms4WULKJ2NE9vbn1svlHv3Rf6w7t3Ip0zpR5sPMZpeHdld0/1qLu1/ggdXpsmBRIR/JU/2n6ys7X+MFKgIfIHcmGU+iNV
# DATA kfvmzsb9jc3He6aAremgd/jFfMKVbD980N3de/IhmAnT9671x7jJcAO9/x78Nxn2Rs/a1/PR9fffA8B/xAwq8ln7OkJyqqcYDPc+
# DATA x3q8d5N+vjfRT+B2YD2B37s5ef+9m1g9RHJsPtjY2tv8aHNjh8KEDscnkwFwNIRS0zhqCKN2552Lpz9QW+OTjc8iZY8Qg//uHSqz
# DATA t/29ja3SUrdvUamNz/Y2tnY3t7d20VLUhF5hZM9hUeC/P6R/iufP8N/Zixk/Rrkwbb7g8qf5gTqqgyPF7NMLtfsPhz11Rd5Vk003
# DATA Snu5NLriQoeSdUPYRh+ycSFcYzVUI2vvTG/SB08eP9y8Dxvxj3a3t7rf2/jcsYvEgRldUEbuO8wEIcC2otZBoVAhvMaDs1ngLsPA
# DATA mFG4Vy/MbQn8x64AgGShsSaR5lieh5E/yMXTnfxwjmEhtE4Rj5dgHje3vr/+cPMBzqK62iFlxW/09CCJ89BLPcwMmy04c3KtANQF
# DATA Y5yqX2vvoj4jffoUw8PwRUXHnmztrn+00V3f3d3YQxKcZg6WuiT0Mj0e3CrikOpwZyWM22saXVUDfBiQdUD5eNsHJoPw9hhQ4nrj
# DATA Bxor0fzZbeJB/+7biJfYm86iMGrwAibhnEJzms30giICpzMBbNdMox973ah90FKs9seT6ejHvfmLH4/mwx8rerG/prr14+Fkhn9k
# DATA qtDTZvNG9gH3CrN9boZXgiPuhQs9n5lwxWJ+dDR4obbvaQ4JavhCb4lQdoUVjWDUdvtjlLQvve+cZeW9935y6+3bSxyBB9uP1je3
# DATA YonADDHDGptTyIs9wfVRq0WHfdAf9dRPffZ7xeFgoH7zRJVBRl7mhOruyTMqMRk59zUNVwPVVOB7qi0hWdPdtQv9BneJYnXSKFEe
# DATA YgeTDWUt6dYpVppplmWXnfgojQZdZoCD7TilvYEEC3qTw73P1NRUO+14PF1iXxMohd3W/39PuADT8UwJSzNFNuEF2FJnJP7Cs8GB
# DATA msoCFRGgj35xZ3V1AcvGCdr9/NHDza3vuZ608XwI1bkLFjQmF2V9674Sr7d33EZr44IcTuGajxidZJoobzLqRliZ6aEqg8Mys/Xp
# DATA ziZ6dpUMwc5bW8yb8LMt0Bvn9WcTO7O1vddVH27cV/34/NIdQQ+Eq6eSWLqHqr4nD9d38LpTmg2iS4YZoigYeoFtx5K2SNpjNbPB
# DATA 4TZHm6NVb8gj3smCTNf2LMe1nd2T3he5zcFhU4YgRN/bbzvdtn+WHyukaLbVgKxhozhW0ZQdcGwO3R7SuKETpVOKZqIuTYpNN0C/
# DATA Pe/Caam/EE6sMKy5ww4dg9Qxt6uNJ56zRlNX1ZvuUb9NLQYKajuQiPN5WeYPbiSS/sMcn9CaVtGPSp01WN0oF7QMrnMnpdKjqzK6
# DATA zu4KeQJ4A/i5VMoPjnA/okzobW92NKMZg5uinRZiL8HrDze31hUJgpcx82NX5GDB5jKRDUXJbnnvJIL4bYIyqcSSOVE06LYgXvaR
# DATA G3Fpny/KduLTNdTvPNx8tLkX5jfh3pZlOOkdzfLpwtHF8qCgG73t82A0rntDkL9PILimOyJQ8Bq2ar4yv+gj89N8UyFc4fjvf7K+
# DATA 9fHGgzC1SknUsENiWt4mNunaHQu8FgauGWGg5YakugZhYZOMb+jq475STT+IOOvNG95HYrc0yPaJYuz+WssDvtXZUmwbcAHEyg3d
# DATA iUUiV1KFKBXElmKia2XEs1a0XFGSKkvqcRlhipbYdu7SAcgBzWEmQ04Sb5D9VeSbEu1mi2OnSujz5YyVC7dHaGOUR9idb/Emwk7p
# DATA nAV8M8rFeU1Ay6Z18rWYem/SO4MywK0I4k2o/J3I40CXX52wa5l7PVE2rvPR5u7u5tbH4e3e6S4DrbV1v31Vo0V8eTqljAsu+s40
# DATA PxoAZHeqmwWtH/wOWBw2JGE26FujZ+ECbhIGSruKLxBih58C/1vA5bQmwJmTB+pfmRVBFZ/2hpgcGtpAFHbulsndwPhNgOFCiO29
# DATA YkaupzX+ns9lmj/vDdOsAgnYVtMEGMs6VnV/jK8JGxiD3bxiTTepk+K2b2DowN94LDyKLnTfb9vLkDuZ1uBDQh2mz95AX6Y98JaB
# DATA io3uSyq64+rq3bPRrPciqqVWfFhN4+UV1pE+RjRjqBjrnWaMcOEc4WXPphS8WOgiowFUXKKaJM0+5mjCU5HPWLi6Blaa4vA4P+lp
# DATA 7/SClL+4m6DQvn7f8cMn3bfewVpqprQINT4t2Fyxz33olIwEigo8bEe5D+9Qt+/YKq/YpYjBSNWPd2vVjAsDFPbRm2z1hOd60Md4
# DATA OTDoURSBCWBAfEcIfcb5D7hW2MY+VNZxFc7W+CeVrLosFjO/rIY01p5W13ptghHLy9fET5ukhjZA4/o5bPaT3ovByfykLMWKzKfi
# DATA pVLhCeeajNlOVwh6zJqZzrVVcEOqebN6++5q1smyKxAbGTHO6JE4e7RMVbjtDClgNgG8vq33KQW4641qLeiX6SF+4ES0D/uIEQjb
# DATA LczT4sRHEUJSNEKK7GsuUKQeoXrYPFTyFzQFsZAj3SiPTwyfG7MbJX36YnUVFdy6H7xL+KdPvLMFGECXnyCNBnl+Tvr9iwunO1qw
# DATA x1EKmxcasLNlZXqquqsIz/2NT7YfPtjY6QKc68Zne15PaOYgYqXmzaurFE4xqQf1Qpu3aCvCpN5ZvRN/FaUe52nvYDyfGZs8/rop
# DATA GrhoDjB1U44uEbxNl9J07mz8D0/U5fKBklQ/3ti14qOD+FPw7vSAIMCPDgC70RyK8rIJoXXSDNkn+j4y8syuuG21kpOsCbZOuEk3
# DATA 06VGA+K2WreHDzfBiBga8g0F7RBBKDUUebK+zoB6rkhYy1A1TdTIg7CCP2QXkgt5twkS9NR57lh1GHowEjNC+2XgCwET1tJHwErr
# DATA 4ojU0W1Fo2hSNfXkT+bjGTsGZ4Y0BIfGRtvnAs2xgi4x2LIksZpKZSZhFOwVY01dTDZcD3w2COq5Iv48P6mqsPr7K8hxOxtbQBek
# DATA GBfbO7R86Mdl5l3NhVqimdZf02OQ/9g+zcssZSpvmxhgDK5JEw5XpomYr763tf3pFlFWLVm5nRf7rdjX1XfM1jOm07PRoVSECV1X
# DATA O6LrWk5H8a2pvwPNBSqSYEgxhUNUv12ltJHBwiSyB0qbS2izP92Rg3UiaDY+u//wG1dzs+oHIm9KlN2s/KVh44XEf3U0nBfHLlBV
# DATA 1XZxLRCebtlXRZm1C3TQvBxEC/qO2wfv9pqIYGC/j3xUKG7URVeLNie4AIrWBVAjzrdY5GpH9dSSF+1aWgcC30ozne0qC26w3A/1
# DATA wcngkKdWdqZkF8DpG09707OErJ/SOVS4P+K0NwD4FzxMm/CfO4qRHOcv2NBC62Jqq/szElEFV2jxlj/KC1SOvHaaXYn+hUm344H5
# DATA sa+ZTAiKUUwPuw4dUIeymHVLSIOlbE35KqABTHypzRJjK8MOmHJmJ/CLqCHBmfA3Z9o0MI2VJk3RMZ69uApUnTS4R5pczhyqSqOg
# DATA 6LQgnzw8Ls8nb+wg0/xQ3SEFwv9sPEP9HMWWAhwsJxDkhtStUCQH5Pct90Y1hbj3CZJcLtCcjCe1zNvwuqwbK+WwJMdeswQZc1aQ
# DATA 6i89MKX8j777RjkgJK4f5Mx0CjTWTwVvw3zr4pefSYhHFg6d621FfQLhJQrMpaWkwo02BuYXjbiggyILl/j9JPQwb5V6nMWFu72d
# DATA jdA06p8pQPLHYSc3aSS4QPEhkL2KSqHFSn05HJ/qiOAihsIh0xHMBs9zzQb07+5sXGM0U4ghU3uvlpVNYLX7ES7m63hllVmA4jAr
# DATA dmC4oiZlSmojiutm1Fn59/oo6+9Z4sJdAObq+JflIC9L2K9KjIsC7tgLgGgQ/WpVujxecRNa6vhW2+lKaen+4FleAKXmqJhmcdy7
# DATA 9fbdWnn934RjRRRg5zWcLWL/u4QDRsnavkGnjGvu8qAPhH4wGI3xCDo+EfIL9TNrLfSYXcbFofwc2rS8bs8rPyOGaz5e3McDRgiQ
# DATA ziUn6r4LQI1367ambLGDMK8P1thaKt/360yQPTrN+QR82GrY8OKP7Mw2SGe8xHek8DITtPYNL/5yrjwlHf3WPXne5OgD9oP4gZbz
# DATA hMPhPaCuVvRXTcY/R9UEpWLTJZweWEL2SLa5xGl1G4tHWSb7Z/Q1CHLjKmyMF7sENHV822N4JZ647pgupe9eGIOYuYomxF5VveK+
# DATA kd6Auxt7Z/pdu6JV9IvBiLSyrNVCxSyqtazNDl6ru01ou7uaHdU+xsY7nJzdgY9AUAS/ucgQ923Hl7EW+p8EQT9G24gFeSI6OGvu
# DATA o4hhiAqwctfOfTAEYytzPojYzErbwNXwxvvJxmfhQLHcUoEhFDGwZ1WfVovN8tFglDgdDo1sMQNbxF6P1VV2Hktcyqgpe76E0yIw
# DATA nBzceCfD8RlAqsU0kPatusuY6FlHAsb8RlMMho1s4MbzNZ1+zFUkSV0oVRH4OG0g+fEiS8JoFc81OIf0jlgfbln6+7LWRRhqGgS8
# DATA PM6nCBXJviQlEN9xtvPhk93PQ58R51YvZVsJhFQlVEd0dLEZktqI0SySN5Vj0U+K54fTWfCWHmOYtJJZXNdvevVQ7YwPH0IymrVl
# DATA NHQBspZztVgmhYuaF/F768Ngsapx2C+zSFfPE9NVfUHg9NowP4IoyMGz45nLaIuzogmUWNGaEyfRlGKw8xdpFs9wT7hagwPWAhPM
# DATA QfP+g4cPOcvGvMi7CHcg8H2O5iPGITFbiqsgdEu1QXqzW2pbWQhI1UnzVVkiTdshXbTZmz7DHoE2jvt22EXASvMLnD+6E/Fgweu5
# DATA et9xWwGkGIi8bzuVhPpRmHu8H8IfXa3r1W9pTeA1/tWNKFF1izWnAhSMWaUPLyj/Zt2pxi2Fb3SxW5iibrU0gToDpPfF+NSq0aJa
# DATA Qx8WgNBeky9g9/NdkywAaZr5tf14a3tv98njxxcVa0gHgw9P7RDdXUHzp/ioeWJNKJj8gRwkQcFSzNThgJlytNf6vd2JmrmY8p5a
# DATA WLyJaYbjvhkboF5Z39vc3iJdy67Ii730IYuckYWHq/T0LDxB0dGs720/2rzf1cZkxW+7T7bWv7+++RDcyaVP0Ldy3JY9csGxo2Un
# DATA xQz+GRw9uWGgmPjdLTEcmaPoVSmPGTsF8zkLK3VLy73Gn6z5aK42pLXqOIaruvAYGaipUgaNtiwUKmPHbCVksVfbT2Te4pmTRgHv
# DATA NLI96Zp2i27669TV5nLvE0MyCEsF4fuEeOkaPo0LCxEKAboQRVAkU4OtTPfyZpJSa0UKfxuhFK5zDr3R7bVFJehLSc9B7PcrL9iw
# DATA oEtb7xF+v2QI94fr97/35DHitFaFpFPupEBYj6sAxoAZCZY6Re7A8wydr8S3gSU6qhqY9k71NbvkjuDcDixOj+c2UnXzDzMuiEzV
# DATA NsWKScNgnZ8OcyVpORuoNz08BrtAq0z/wAVUXyXST4VG4g3oFGwHjQqhzoh137YugVGMApUCX+ptR7GGcMeV4ZRUQ2S411o+xI7T
# DATA 1b68qIfqCD0hOGWdINNxLaod4NKL1QNcMMuW1xDQiU2lJGN3lj0FziWZwhj8bSgLlxyOaOkskqDEbFiPFkDUgDzdSO56pyH5RLHF
# DATA Knl4YhZJXUy+XKVq2ITgD54Kz8Y2xDQXFF45Bbea3DnsgovUk9n4i1yJkONhv56M8lNGPK0zi5LIHXodYqRtxeZXKOk6BXaLph0x
# DATA T7AIC6Dcz5/DnIpv3JdL3UppjlEf9vnu3sYjIQPq7eE0oTZLTaCXgQsQTpFwa/Ci6bkajPZfXXUje8pWUqhx4lvaBKxES7o02Git
# DATA DRFtJWuajrYq6Vk9EL4kMWtFKJmmxC3cMuHntPdbyescpYvM9x3S/EnvM3KWcXhoenp6SiFssAkV2YrvVCigXlwujpkZoje/uC/U
# DATA 33yEWF7ipD0gNsjdDlkyhn2eNiVP5afqbzhwzhRCmd03MINerXpR+GyndLjhAf5xIWOwzG5C3qzdeD3kwxvJrUUzaL6Q1nbtr+es
# DATA nIQhJOfOKLATyURHg9GgOC6jZ44elG8QwmM2P4DN70tfuHNkLqdnQRHHORBLxCiDyAS2DEUJmo5qH12Kinybdj+PJnNyNdAr3RFU
# DATA k6gaIiHFnHqSytX11Pj6x+U60IYcg6fiDc5QReNGtcdV1GnWs0jkM92IXEYjoxd5ket2/wXpMYsimk1n0Vaian6oTsgIfeVK96xU
# DATA SXLx0PynX1zZAsgV1EuO4+uL3UTOXDrGVIsJVl3QJyOJW3Ly5mTyJcx22FlPSEUcztCKRUWzuOwuBtvRcPlyF8Qk9/ASHZOmlxTo
# DATA 48h+voQPq9CpJ+YHLUJE5I/OFizeEgI9Fiu9RNAiL32L4OKm1WjclQd4Z6mkRE9N9bh1nZe5ceztrG/trt/fs9FKGg49ZhC3lxqU
# DATA SktvT+7VgSsi1ecyfMPdmCuXEUYjnwq2Y0VEy1kWcr38xUSJshghKfZBkD3dWXQGf6eLJ5wbXclrrkt3GfXIoovI4XyKOqz2a8lQ
# DATA bCd6rrkTtOnwvTr/tsufacMkJKmC8safBDM5xKczuIbq7pv7pD3vNiPPEDeLnXd8gzPT1h1YqPaneXVFXUryKYjOSpUgUqVLkrvD
# DATA EQMuoSLguvpm7o1kYxSspcRJ6IGng2cYDOYeLffTFdcoHo6LasmqN/0lb/v2jD3LHTlOLy/MOuXg4omI2kHMjYhHKm9D8T5eoZ9W
# DATA bHRbqSf+AfBF6fgxgfuGN0r+wNvV5WO32zJyvcau2kYjMi7KtxFhVPTUR90rFUcDUz21b+p0N+4lOikoUD08DxW0qB49MjhmnHe5
# DATA 3RZMvFiiCg3PZYYSGYAkgdjB5bgK22bub39/Y+dzCCn/6OHm/b00q6JbZriLj1c4rHAlw8UhW2cJyTKn3fQJ0y/xxwupZeWAv03e
# DATA yAWuGYbjpmou52JLoc9GeNPiLII6CszKEpVHlLURtjSrP7NS4Uca63B+/ZZ0D/i6Ji2E/lLwpe+c7yCsNNLsM7Z3rX4nSZ/lo3yK
# DATA W1J9qM+Jp/cxnootI7AZ38UFwsiFviWrS/Js0BtStLU+rY4bDj8sj0MzLhnxqK/LxDkbncNlQp11B99QrJejptExFpcP7yLzh2EQ
# DATA DBkALlexwK2jwRSDTEaQnolL+P4S2s6PRcsTHHuL4n9p0RUlwAZcG8Omq72vAwcZL3SLmls2dCsWPvKaMNghgPH7ZBN0Ikuukbut
# DATA zl2SLTnQQJvnLDhIT2J+g8Ao1m8ZslhRVSwkbLkeOYbmso45Y0elnv4VKONMb+sh0F72uiOIhQsvEwdQ5WMIoGz59HnMl9eF89M6
# DATA A5+purbFlZLJYCVlFlYoQnSZGcCbeQF2G9M50LGRjAoGBI6fF4F9xDgi1pA3xw58hsPPDOeSLIOTtTI+h7hB+Vgd7XSqiOb4BOND
# DATA MOZcgwOIi5o0QVaiekD0OCgcuSpDmyDZXsQVXnfCqsXMI/ICoK6ZG3c0IMCgjiytjwI4oI1dA1Jn18xx2HEMbvZsWFVOxMWcL2O2
# DATA 9LKqaxv+HWiv1azEFNdOCDpNt41z4drgty8ZmEJVUoUkTNHziaXkVb5d7hkV2IYIbxF6LEQ55yayIuzVfqski5S5/+sAqOc5q3+W
# DATA MVaZTunv/MuKmOQo9V6CZBDCRkAxzN0rGs4lyYXpnRsw49IEUUg870gyIYrws86FH+shN9SVN9Bym+hSascIH4hdMyKjiKtQy8Xm
# DATA 5TtP2rrI/iUpi6YI3oJy+NxpoCz0bb/jurTVl/vKRPpVCA91/3Pzxgn/K+1A5VaJ3fPhGaM4OZNxlamuAI0i5O7x4JDciAd99eHg
# DATA aJBP0ZQjfjKalO5+bfEmsdidIJnCE1Fdux3y8cwqMot8qPX6tSX5vUdviP9zKsYmDbHGIyV4M8My24Jl4lf6jXNz1z2KQmtdGl5L
# DATA gk86GFu6HYGxZWP7v8hBgvBxfQL7f4TDVnoB+DKs7ybESqIwJYj72WVRKWe9qbrzYAA49PtmEuBlMCujggZSv7QDEt4IPzE98T1f
# DATA LQTXnTvuABjCw+LWnfPob0gUIAYsVISXMo0/y5vTZ8PxQS29kWbZRR2Q/9rD3slBv4fFWn4GuLrO5UJDiOlqfQyVUc6KsdCdp8Jd
# DATA yolwbZltbGNdW1q2jQdGc8xjS8MKemSwDOjTUcct3hgXZa2zw5b0zXBIqeP2Y2aoxPdnGeVd1PfHMVQYPc61iI/IssHnUht+WUfH
# DATA rmPBFI+CLJBSvmK62E+FHBnlPkgCU74JRcWxiOddmXhWtvkc6SsyJit36ZmSYpfGUsSU4eFljQrWjWqxa1srvZ9FodnDr8v9ECLF
# DATA l75ZfbyxtbGzLgzK3+jl6qr3D2vnFz2iUpkXWcFFRdyIbFRDTC/pQaErwzCdS8VXpMtefcD3qPSmmTmXyqpycQ+pKkgf40nQfbyx
# DATA 9cBF17X2jhIp+TKqndC0EdmwOL4lvSa4pqXGafd3hBSywZoEoXKbfMxVkebF8xxxxmsKa5Mh8G39DPxpqUU9sNeyhjM96ne9dYn6
# DATA 8vPFmRpf7KdjI5ZkE/4iua/laukx+9cHr8dOewvlTRuvtSwL401jLZF1rw/Ge9859NV8jb5/TbWBqzLwptG5eniTVuK4jHU6XM4O
# DATA WSoVEHo6YG2oIVQi7HM3/6iSF6foKvUM/26uT5/NYbIf45uagJVup5vEwJOD+aiv2HiiyF9vmACR1eyiQMI4ns8SnDfQfEEGBuhz
# DATA 0TSJkKFmQDTv9rixWtpoSGQ20Fy2HxtFQtkXJG1WlhFILGoSempmjJq18juavcaU3D6X6w9LQMBeDmnCSJiYqY1T3RrM0RU+422z
# DATA dAc1eW6ITaT5MEKw8Xf4D3xZ4IbJounF4XUTOh6cfzrAoVIAnS3wM+544LaDL53sm9YhQL2JsRe/jBZD9W9Wklda5njYFE9r51WN
# DATA 5U/mqjNFInYnEsXoVNbN3jdbAXrh7dNgnhyR052AujNb9dJJ4DdRZWpo5188z3bOlpsvf3L4+56dwn4yH6m7GcwkbBmoel4oqloy
# DATA J47NJDon2niCP6zxQm6BqlmZTAfqSAhoZmp6GWzmLGAdq4sMXRHkkKAD5ymWYKaCf8OlP+yPkovhntsGJIJipq7z06BDa4rkm+Nq
# DATA 0tuAMs6mdBEJAsxJ7azE7axOFZA2AC6uiE/U7aKqq9uF1eh22U8Buqbk21kNeY6asD/4/f0PuBPuI62lbE7O3nQbq+p/d+/cwX/V
# DATA /5x/b62t3b5z+x39jJ6vrb3zztt/kKx+GxMwB5QK1fwf/Ov8n58x7vw6qbmut9bq11Fkud7aP78+6F9vXUcBcabojDpy1+vXMbeG
# DATA evzyb1/95NVfvPzlqz97+YuXv3r1Z69++uonL79MXv4yefk79ddvX/2peqaevPwa/nr51cvfqo+F4ARV/J/q9T+//AdV+CclX9UT
# DATA 9e9fqBZ+8+qvVZGXv4ZXqlFVVFX5K2hN/d+v1NNfv/qZ6sZP1b9/oz6kGlXx3776K/Xy5y9/2VTNoyrseuv8us78ojrx3rX+GAEn
# DATA MFXH+0+fjt6DP5KhktTaT59ez0fqP++/d5z3+u+/d5LPephXqchn8BK1cPge38Dhh8fPB/kpADCpP7UmDh6fDvqz43ZfSaeHeQN/
# DATA 1LXNoVEooTFvr9m6jmezSQP4xHP49D7V0tiFbGuD2Vnj8Xg4ODzzGmBhrlFMD5OnaZEPj56m9xKacv/h7GyYe88GJ8+cJ+iU17qX
# DATA jA9+qJafX40U84PCB70ib6i+iEcA/9Igcc0+DWdHbAKv/+vJ80ExR+l5lh+Mx18kmGRHScvPjuFuc6wY0vF42C+Qpc6OlYTdU+w1
# DATA KU5AAKdLCeTJTkCvrp4r9naS5L0CDCGzMTDXZrI7m/fP8NvxtD8YAcDT/8fe2y45clzXoq9SDllitwbAAIXv7pnhGX5JPCYpmkOJ
# DATA 4RD5owAUGqUBUGAV0D3QeCIoybbuCTmuTvhGXMV1xD2O8+P+p2TxmIeSqAj7BbpfwU9y99o7Myur8NHonu6eGU5KJBsoVGXlx87c
# DATA K3dmrqU4awkYAppPQD3JuWZTv/c+YuaASUPsU/H+1vvrRRTOveN4TBDyzm256Q7vDErCMYoR9aVklN0hvt8OUrKX9DauV9LjI/zG
# DATA 2BT3Tij523Tx1qPJmN9qp8StlI7CcL4uPTRBpZ+mF3yMVxT1Y9IUIOtfueUnuAMThDC5d+e23EgfuCegm0CkkE2Eg0l43B4qOHXq
# DATA LGNKkvP0MJrZufkW3CBuekA/oHWUHdy5HUhvw1ut53uYoOSKky0iIpl8q1Aa0+CYsE4UlMdBT6rlXeAvuhwdBcr48IYN6f3gOEzQ
# DATA jzkt666U7CcKU3Pfg1mADuyp68XbYYLm3g9gjydx8pDbhm+9TflRlYoCC8Qc4FFdP3eUoFRWFTOsKuEJGZlq9z4cBdSEM2Brc3SO
# DATA TJw+E+abVij52r07M7ot9PAsdY+lNwqO6UN8jCgx9ApH3AEgQMk/ozUYrsJS44pHz9L0mzfeEaKn3jZHF1vGCzQdHtYBL9116a2z
# DATA e3cG0XGWbxka0qJl9BbzeaHD5JviNQKr+jW9kObPYPZVFV1IBQuR8XRAvTqX3i6NdpvyCjuX2l5T7eqCVLp/7weJN4soY4sZVRIN
# DATA LcMFVUocj1HdPqr79WDcX/DC53Ac8ywiDGQnucejvTdIghOMONhBiBqm9jLG4Q3iUJpyEM7Bi0gzEcLAC/QtyjhWmJkihymT+jFB
# DATA /QjBdKn1i9ifKe9tGNy9O0OaEsASZ/keRdZlVwWixzLbQLqZ4hWlRzfe022fy0omn4Zn7vPI/p1gMjsE7j8O+ktkyPv3f/MulH9p
# DATA NZ3r2xiU0J+ULyenn73WeXvn7c/z9mKWl3DyV+zjL+fiz/fwL5CDv2L/vpN7v5h3vxHnLhZpF9849OenB/GAf77vpJE+TkPtQe9r
# DATA tylhQXoje3ftP+0iA9cEWTHjoTpqSWUns+LwjGoiVQX9KGHny4HAQkVw9TCk0S445bDcOAwSFg2YkNMmyxqX2AFTIaJJOPB6i2g8
# DATA RwkwPqZSZMrpD1M8wmhL50+XAG/IPHpf44G0CAgEDsTT8bLivT3XGK4PdXJ4fFQcuS2OWGfL4xoKBAN4GA5TchbRKGWGBejracqM
# DATA Sd6DMHzofUq2gm1hepFiFI5nHPNCJr1gOEQrAZAEw3C+NCX8m3iRZD5aFY2QTuoli6mBmj1sqwqTivemkjRClaIcixnQCnCmtkLY
# DATA eMoYhm6AWEMMkETDQ4p7gvFyHvUZ3VDZwmSOvQJHVIQA+zj0Jjqk1R+F/YccOuUlIg6f5jLzn5/9P6kqK6LFvL8o7cczSofxpNVm
# DATA Fe91tL/H6/vMrUEFW6LkKi08gawe4xXhhFpqqBPlyC319SCisWgclhgHQi8FQFnqdprlnPrEnBubnqE7TI14fARBGdbs3hvxyVRg
# DATA HipS9rD1yWKwN66QNbFTuSUFCKesUi/HCNcPxdBHcSpNi92LCUP8h2E4yzp10O8D+49jdIZ+n68fIaEIXIygeOLKJO+BdNKK917M
# DATA 9y241ej2MOEmQ12aHoVEZ8jwKNSDBJnPuxhtorkUgZK2uwvV2IKMm81c9VbdK8NHBBZRxBNKzFTFkCcvuYZ8m3JsNkCloBHBvr+B
# DATA DDAeDrJQCyWRPsE6CJDFivcaBh/Zw4AmSeAXQxpblLnSe3BSjH8Tk1Jo/9LTnN2czU4znB1h8o2B/ctg/SuA+nnQRHj/u4978SOC
# DATA Lz+FUE6PrbRMV57goceEeOLxuNwLaS4cxclBOqGkR0+Q7uNJkJA1HFQPsVJylCD0c3AcJHvl8iyYhcn+YT8e0yNyiXDZ/iHGr4Na
# DATA e/bodq3SanryC9LaP8R+dhryT8onSTA76JEFPixT2QZPgseSTDSlDhLND6EiUF5gkyphvbAcD4dUoIOK74eTJ8HBCOk85nsGUB3h
# DATA TlIm4+8/nFLfPfBnj56IkZSi6WwxL8k+sBKegK95zFlU79J3VuTv40GUkhte0s/86uE4fHRI3uJoWuatgwf9EOLWhz+h3hkNl2XV
# DATA v/Rlmp8SaIFfPWg0Zo8OZwIODqgmaMz0apUa/h5KCxzUZo+8lKY0A8+qv5WKxuAxnedrmsqrL6vWTIJBtEjVz/KlRDmQ9iifSJ5a
# DATA zeohTaVSSmcWs0r3YaEaDzCBUXVSMV1M10525bGVTRqmpqnsvFoxB5XUjxmhYtd4Gg7uYvH6k8crBeXi2wmIiakkDqhl4FUGj+NZ
# DATA 0KfZ4EGl2dSlUXNAMo4hAYS0THgwggdSj+YvslEUromJFC5qgyneu5hQt1jmrz6mrg2LOagXGpXvItuXn7UtU9M8kXzQeL33Y54i
# DATA sRunXvnJvnURTRl/sr9iwzyTPqhVq9/OGV2LjG6DdeH1+7v348x0YbmVtmW42tjquhCF/Jesi5J/lV2fuuahyip/FiMurw4i1O3K
# DATA 6SihLwfVJ7nkCKt/8lhnrvrEVIhVC7VOldImY4t+Gh4wciI39YTnR6Z/HyXR4PCIhqFKnUuW6ybVqtxd4SKZZzYNBpxMG6kU+7+d
# DATA aoNSHULfgdr/8dY20qWrVfymTlUqkPIVHpEXf2wn3K5WzSNVr9KgR56MaqWRXxrVSzM1hJfn8YweH9Vk9JPXYX4FmCwJlaAPDX83
# DATA me35lQZeXWpVmscnpWYFX/ZpRK82VE5VnewfjgkJkUkg7IoMyK80JLCGR6lcqdab9OjhJHikylBr9UeHKlO9mPrnhApa50z7u2Wu
# DATA JsNpqU5Z87nikbVa55ysUV78Jqoz/25+c13eTC/xVK1TivVigvknuWc8QQXrorXa/dGTaHJUSo+PjNWw5tqh1V+VgQSLefxE5sQl
# DATA 3q8gHl11FQjT1fwqGXIJE6Y9POmVvRbGdJMRcVJ2SufaatFxcbicfP/8JAynbMm1SrNgyrVq0wwrptrWWe6TCkcvpC7bUpcNqUt/
# DATA tS51rflVMoi1fojmEvkC8bjA6AH/kY7nK9fKf59wOOTcWij2001v9wLxXCqqfxcQ+JMi9DgwSOWw0C2fVBANegyaBr5xGD0KB4c/
# DATA LXMMhsp9iE5ZrqGVD6HtQTWNit4wRJthAeXklMUFPUYqePJJhSBNrAfHsqgTttB2+VGP/mP2vmHsXUym6UFtmHj076bxjTsop+9V
# DATA CDnQa7isPMRqWJM1aaNJHUHuHkZHiyQ0QDK72g84GmqlU+n4SdY/UapKh1+rphLn20Kn8HxN+mhFAf5C1TSrmVnz3ettWj3MA1I+
# DATA Czt3JrtSafheGf6adi75RR4Nhvm7qOrQco93aMsknNGscK9eIjunRtmrlqhladjIcvSk0g+SwWPLs1hep8WuvmiF6SIZ4rD4Ofhi
# DATA OxyV93qzA8z+y/1RNB6sFpNvqSB8XqpMFjQpfWwDBL5CCeF323i6Uocn2N5vo4Hu2j61Hj43aZBt0L91+rcFaFVoJ7bPXANwzC7f
# DATA XTYAdeNgkEhhNJQyH0znI6mTPX+67+mybGoJfxW1PamYuGnR1mkYoGJhkDC3eAoNSAUaxw/XCq+PD0gRsUrLybU76Nt81bOdX7uK
# DATA 61SeaL6LjVJlqhFHDy+5XsLyOU8qiC0YtOdfp13iTbyYswoRtW+pCHy7QA/01/ZATks2FT7ODVYC9+xx3lM2t8UGVMnYfzTWzSit
# DATA vlCX4ehkxMcyMVod0KSMR1GdowMqynxpysiesCLb33MYu9LUqFl1P1+GFR2LXIO0G3bpqoe4q8wLOOotWRxzHD3eAW4U5ig0ctC8
# DATA KeqHj+0qKc7HdHfU3UP8bkUahaaXRxaIMlmv7uAm5FkvwHSD5oM7GEnONjzzzcc3YLrVDmH7lPx47VV3A2j5XHozyzGrn1Jy7tOj
# DATA x4W4AXWQ4KgYHRFou8U2TQP5MolM8jbTaa1OKjd0zV5QwLa6J6341gIuKA7hAghUkp5MCvHIQc2aZ9UaPFJKV8gquhi8GQTpKMxX
# DATA 8I9H0WAQTj/JdaC/ECHCYDp/Qt3tsYmDPWLobs+NMD/I3tc4p+vbVdnZ1LELYbdgujxBGPoJ1kaklYfBJBovD14niBWTXy59/Mo7
# DATA UU/voX83nsYfv1Ka0B9ON9/nqS4H5IejcWpVk7+7PapYyuNCVKoYtCrgdf1OLze75S6sJlHnddfDvHfkHPtq4pOlWLfd/TrQuQMA
# DATA LJp8J8ul1fssG2jCv6obcmENnqnsFp+kETuLVhdmohvMoTKLxuNyEp+cj7IVpp6HM9PqehhtZD9hEDf9v6EG6DlCeJxesRc84Z90
# DATA w9EQOQ5mKaES9cGeQNsWyI55PirNBzIt47o4QG5yfnQnY5xvw1pPKpSD8DGP5DKAH9Rul2vsG60YkQUaBDPEi/lsMeeTDcXKkjkV
# DATA 7/YvY9lmDZrFMbdgHiePtdtdh2XFovVAZwz6yX+ZhIMo2LMgWouGtf3HG4MOdqSh3sLYq6IK+d6iMMmqd2JjkdMYmO5KNdk2w/PT
# DATA jfPPQqesY+ZqV2V+PmmCLk0eq3ludCEwpsHq5vzYL18/haxjsSE/Q9yxWlYAw+ZpuT/UMcamhVL0g/fsuZRtnn4BPmsYu2oXjTrb
# DATA BddhSaPcjfnhsIyEXtird7PGyU0ofAnTqalm3j3sXvqdi8uDyJr5Dw/kZEqm3DNe0kzLSThY9MNBeRJzs8hX6h3r1sQ48e+Wvnsg
# DATA mz7oQzBEvwmm0SQLGWV+/pAXRaI1v+hsyCkf3RelG5b0YlQx4CH4mFtTwQ8r5CsrddaowChAzQ17ND99aGYbxZuePMmtGOpdW9gh
# DATA SH+8R5PxlNc+sS/v4Pbtk5OTykm9EidHt/1qtXpbbfDCBqLX4ke4sepVvVaD/uFlX1i8JxsA6Ttf9GQgy74n/FzNx+chuSDeM1Wv
# DATA 1geNLjY+3rvDtCe8W+jdWsurdUd1/7jzfb9xXKuO6L+d79daP809PPSH9WFdHkYW86uiKXnI8OkL2aGJPE3muQTxWO1v4xuzzVhk
# DATA uL0lfuF9c9nuOrX5yVy1F50Psh09Zg9AOOC18KXZgGdVSbfqNRpNr95teH6zOq5Xfa/WqZfr1bZXa9TzFTNoDXphdbVW23Wv3qn/
# DATA qNZujX2/Vu42Pb9Gj1c7x/T3HSTdrPr5pMLhsMZ1zNOFh1z+bzWazWozzC6WTdPXV16KVDu144Zfm1TLfq2BV5a7Xc6MyohXE6u4
# DATA 5Bt8v+r5jdpxza+Pa7Wa1+z8yO92fvpuo9716jUyH78zrlXb5Ub7R36rky9ep98Ng2AlyXaTaqU7qvnVSblVpX+O8bFBl+uNzqhW
# DATA o8vNJv1zTB8LOe+1etXGcF3OGxstVW1fJEM9wAnFxyoSfKAs/JDn9weqsxzqqe3Bt1rNVq+OCyb6RI/w/w4NoFm94h98K6yFzbB9
# DATA qGJsB99qdlvtdvNQEMbBt3rDfqePJzjsTD8PWnV/cCjL+wcfv/IgPIpD74dv03Thw2BE2LN0n7ePpTQUltMwifCsHtJ2uh3DUwW7
# DATA LQkyZUP6gaBJz88HnTsCBMztxhup+c33QurTUVCSpAtLc4fFQBjAWaldaRyflNoSCOOE1U65Xab3W+NbNFPNp1gMlNswTzXM6gM6
# DATA hp73E7m7ZjlUKZCTb4D/6UfYSfT4AssD2VqARAALsEiCVtWLgRsPIdriRox8VKC6EczmSltaKdp54E5F9lZsjGHDdSKVJ6t9/Sfo
# DATA 6h+/gt17NEhE/TnvJJ/yBkjvL0Fc5t29Z7ZAVj5dhMnyAe8LiJO9dN+619x8P0mCZWWYxJO99c/dH4/pUetZtZfvr8IlSB71M+jh
# DATA FWwHpNzy3NK75X38yoGdwUk4wSlvETh7N5jtcaJGlZyJkx+Gy5I3DMZjGPe+9xjEAfRfSUAI+XlP2QPJBLSv36aq3rMydQtcZ/uH
# DATA Rr+YdVzopYvx2HvV25NcVEZBipft0yV1hZKSKwdWBg48HP0UTgOm9T/0nuDIc39EuVJvuEiKePyJXWo+nC/FVqK0j/XjqTyufzhU
# DATA dZErf7qh/CXJN6xkehQNl1ogy1QLttisKcsQh8RXMxks9zB53jdNEYIK9y/3Pn7lWxL5/fgVShqkReEYYrAV3K1OZ9CN+HZYSHIU
# DATA n2xMU8DohdOcLiZ70WA/K817i0kvTPY4zY9BL0i/VnRt5h4dqE2ke0ILh8SFF4Pe9PEr+HqbunM0PdTHXOSMyytZ7hcJsv/DD96p
# DATA yI7LH/DxEPoOFjjvNXDx/RjpfFLyHiPhJ2gMeTSwO5I8/eY4ZN6Nj18JuBqCCnb/gfsmGeObzi96E+UYl/rjqP+Q+hS2nn4YTcJ4
# DATA Md/b20cfR6aS8JhARZYpSgcK84RfVVVIVrC+oVsBswm83K6neIoNzXvDKQqOtsEDTKg3AWHIm8eU6XcUZwulkS56k4gasuSFx9xs
# DATA 9+gx/lgB+wz9fUM2Zu2ppuaEaDpOU6EfQSckmi/39in9KW54orL6l8jej+XARXAcfkKZrNCDbwb90Z7a/MkvGhNoTgMhtePRhTKE
# DATA r8jPjz9Rb/wLGQGjlP/u8Q30Rv3cjz/RrUT1j93xYADdl/Tl+pI5M/n+CnmV8WIQpiob2YBIv9L7zCa5+X1Noo8Wtra+IWsPuNPu
# DATA LcELap7JGz/e+SoZ5gMpDg0w8hnnjZ4c6qzuZY+vaRu2F7xPF+cqqkp/3qE6qAByF4FqmtruHSMXUCm+6629/cD7caXCnweldXeY
# DATA hiIEnKKYnA8eXq3CSKZzVYTRLXvGVKvZh76YDfRm8twGflXvr6lt7+v3uB/KM5IWb2lP1XZ2nAklQHEcVriHP5F/8+ZtFrzyNh4/
# DATA ygycb0l1s9FPplLMw5ubUB6mNjSpoBGRyAoG+PiVdTv57Gzx75Ix/igZ4GaQ5DN7kN/1SCzf1pkon7yxbVRBkIyN18Iv27J9oPLy
# DATA MahAJ4Q9xNpMFjZZzob61BlQ1qO/Er6bHtFkENDHYxjvmffSxYKV6d6ywa4OzYGK9ZYFs8nsRtmOrh/AVeOh+ZsayeUG8vo0t2Iw
# DATA xrfo78XhXrrm28KJaqqfK5mZkDnlV6UWvb/9W8o1DILGr8ke/YnfiU/C5HWqvD1TxdQRUiZx06/MPU0oCQVnu8aJCbqveuhZHQKV
# DATA mjc6umCbBpM3ggSIrtuDZj43mSVyWfa973zH29NZu3tX5wSZ4oSMCZh6u3tXFQX2i1tkWY/e/BecBelu/HFfynLrljSUAjtYOdTV
# DATA z18yuINv+3JHlqzUB0bHauaRFOORtCFuMInIb/vqnoL7kLTYSjmHYcqOg1pet+iazsj9CH3RMgoUx7Tj1g6ce4hehDwqM6VK1ons
# DATA 5y0ONyrEsbd/9x5jxo9fecscCkM3ubUH2PfxK9L1qPzfle88B+TuPo/fwra6PX//Fgr877+rfEz/m76hZ8lxPOdQqxfMvRrNWG5J
# DATA AnzYjBKgh9a/h8DT7fyt2btq/K7/+I31oM7QDs/1J9K5ZQaYHch0B7PdwezzDma7A9nf6APZXm67sToH/Vwf1DaRM/45dwJwbB3f
# DATA fjBj1j14tmgAWRN9eju7nbcV8zm55+s894tyqvE84hY7UMr5l4jzvTs00ha7oV4kQzbMSkVH1rusFTy5EIz5W/6genHxSrp0P0bl
# DATA ypuW077Ohopj3/vBytoXw1TCA4WD/9Yz/IXLwRUwu8dNe0DtDj4Yai/goWS+xKZi8/xMeAPSUcAnYrVFeWrDBU0L+Tjyokd+zUNU
# DATA 18MchNL8lPPBu5SiOKl4P5iFUz7nO+Sz+/SQOszPxupRWiNYHdmkJ9sQWPAJd9ObodVACU0Vb8COzDteIcateQT4PDFnm9ACgewj
# DATA nEszNDx/hWPOMDic7mZlCO/9hQn3elNcZvYjeUdEPy1mgA1pxQOW4h9ThlTxEEEe6jEDIDXVbQgux0wBMFwkhCIWq2wI38zDtiYF
# DATA h94cejsPveUtzPHrOH6di8K2jQDxunh3HmALm0UHgdcgtgniPMPA8+w43ra5S+zu82y6uhyS4/UPxh9YFFFbcvQ1bmwMQoJjOSag
# DATA K1lFAfcm+3ckJqo74JTXo9BIkpp5zgxX2RWOivH2j0qTNxFpLmwqPm+IwsVJwPuNmmozSTjj3UcVGdlvcx4LWZUohDEHfNsho/op
# DATA k09zwWSzXmldYTYlMkI/6ygNX7gjgVaVKX2PyZR56E7MA36WOR9vvlc78Kt3bscKFRbvaap7mlvuqVXVTfQhu+u2ZCsrisLqujbV
# DATA Khg9mHWDuU15RLCBn2AgkUzovbwnWJVTrYbCe2nTzC7JyBMd84tm5KfnUgO3JQnMn1RtyTqtnUp2Se9QM1fuWYAzwITMGgBsaioG
# DATA jdLtF1QqEL8YQPkuOUManwU06qi11f/hY8Mp93wGisbRRongyIp3fzDw+EysggWpdp8ZhvTewRqKYvXERMB42gXo1yXQy6BUgDiN
# DATA OHgjdmHQ22aL8Zh/XGAZlpx6lGjw/8M0FOYdIbER3p+oF1EVC1W9JpHSNo8F25SzQLAEwIKhNEYizGuiFNNCKtJUBj/NcsV4fQwC
# DATA fWuUgw/shcyXyZXGA7w0CbfGNx812w7QAWcHnM8DzgWA5JCzQ87b4fBzwFj5Ib2NO0cqnHnBQPWGDDYXOBvhXAzPGzMiPgzn1KDT
# DATA I6G2y1MvirZYPITfihUFZMaUKHyIRZBciM9iu6K0gtqyeGdUZ/45TeSsOzvluC4hM0NSCQSDfUrgWwwku0yGHQ+H2P4Fmj4eC1Jv
# DATA FJ/Qzx61kLhLruuKp8AFKC0pd8fwuxhn4iEPDFznFn2lxKy4OHmnNw84mnk/gbsaG09nSmQX7R0OygV9wjgg0jyhESsrGTxvmacM
# DATA siGaJVODccrbxYB0UMQjwmKpHtUG1HgjGs24lbiYcsqHUpgyqTjCiASdjmTuJCBGx8viCaHGuWIXDIAKHnqaKWRLOd8IljwSby8o
# DATA 2lBClWhjXcYHKv44DEMq1iAaMrUfze4A1EBwiD2M2IdAZjWXLRiso0y/oCviF4aA3ocs5+OxTiESZGTF2rQIDJIp6oIYRNdbLMWo
# DATA l3PYMzaJbinkB2G6poACK3ImvEqoakydUCrHLU/ACg8jG6MLstdJwnUgFk1a0jgSSnHBIMLZO3F0glMVmSRZ7wfgfxlQJRIuZOyH
# DATA 4gPnLQhM8BMPJeKqQ8osdgbrnsg7BU/qqbSmOh1GyYQXR9bNbblQH1LdyHwcWr8zHCMlmGTY1qkHGfScLX6nEr+W+6k+2BwJCqjp
# DATA eZAKFubRyXtXk3vS6MpiDwylleS3iSFT53nI8BhTAwK+1NLBYh5h2AgS5umaKOZJZj+VAQX6UhI2JoSA62pKsbG0fzWNT8Q+0Uuo
# DATA i2CMBGGrLvAbMac/x75K1Lb0RSrQDKEEHhrZtwkuseIK6PzUytjSEI2NSFfC04WEmpuqjzASVZiUkJocB6SxIyNYYZDNDcM8RZgu
# DATA i2yyZj5h08paOF8w8zcQ7T95UjIaOvMjiPwmS1tB5/87+8Xp70+/Pv1fp18ojZwvTv9E///87Nfe6b9C04Z++Iz+/fWqdM7/oB++
# DATA pJu+xP0sfvOns1+dfuHRl98aEZ2vKFG5zF8htPPzs1+VvLO/o+foGdwG9Zyv6U1/YBmff6AfRFPnD6dfnv1SZ+bPdMvvRagHYjtO
# DATA S+cFmM1gUMbxJRpwevRnniPNPgpjSieJ+hqCVbw3H83G4p/HPCKGMjako2hGo8XYikbowRGriLMwixlkc6F4PFb+iV6qaX63iupg
# DATA OVGlp3qKk9bJz2/0CHLTwjrrWub65HUy0zG3AtJll4sPjIVv2tz9jnxnj37FCjvs15Rbj9XmVjhTJ7CzY7NdvcQO1t5DRp9onFIW
# DATA YmTwi9pDQCYNwxwwHZE/4Xpkuv10jplqYbeyluZEEuZQSjRf0dc53/w2BzTX9KxnJbNzfjGczo5DAteBBLTgziUBwEsS3Lwx538t
# DATA vn8n139Rz38zjl/Mc7UeMg2e5693XYcYj1UDLMWTf/Wa8q4KedDrJjO1kqgaj+oswUuV8E0oVZOquil5igLbS0bL+WjCqcgBE66g
# DATA XSV4VJNlC5E0EI9ZXmaBlVqwpM9R23MVn5VjcsPgOIZXUFozOsd4gYibsDulBzViUOfqDjO8IIpFiP0ARpwE07kdFuvHM6ex4zR2
# DATA nMbOdWrs7OpVdprm7IqSbxjyXwbxXwXgd2o7Tm3Hqe04tR2ntuPUdpzajlPbcWo7Tm3Hqe04tR2ntuPUdpzajlPbcWo7Tm3Hqe04
# DATA tR2ntuPUdpzajlPbcWo7Tm3Hqe04tZ3nSW3HbwaXVdtpD5vD/guktrO69ryT5g7Xrqo97Mr0+F2tVo4hrdko1Hqj1cnr5oRhZ6iE
# DATA jXC4kbLX50TrLaYB6XOqviTDVBm1Risv4lOnCl8jjdRueA2/6kHdptbsjmudque3Cqo9rVqz2emtKuU06l6j1v1RrdsYNTrHvt+c
# DATA 1No1r/qjWrU+arSP67V8Fvr+oNHrrSlEs1PNClHzu6YQ9XwCftcfNFcVe6hivUbbH6latNRzzAMr6jmtS6jnsMVa6jlk/Dn1nGaj
# DATA E1xGPac5CIe1TD2n5bdq7YFRz+l3esNBN1PPabWatc71q+coGy+zGRu/UBcFHe1uczetC1TV2Y+UuscnpQ4jqdwaU7M/OtxZaaf4
# DATA NhXgtkNbAjHUXThacDVyO3aKq3I7aqLZMWAVbXzIOzlGwSA+Oah6iG5UPd2SOYEe7terr9BhdwPN27J+kqv1wk25tTJx5wUxnMMN
# DATA +wFWvZVSSVoXqZV12y0pq6FGuTbdUTLLaJj8nR9KVWPGZhWfXGufgxFzlWc3piqMnrwAhTiVHaey41R2nMqOU9lxKjtOZcep7DiV
# DATA Haey41R2nMrOy6WyEw0Fv2HdAxb/2P4mtnNXeUzluOS3Etvi/uETS6bnsdQbKuMuJ4NTRyaZW/QE5Hc+fuXW6juUUR9qh6Jesnpj
# DATA dos6oEF3Mc49VCJB7+EYl/R8hvLjJZ/O0W8tZqni/Y06A28dSuODZ2hrMiiThbK+gX54dZvHv6KqMJjZFJUXpyrzR/OszDQ6fvzK
# DATA O9bJO1MMGi5VCWSiWzjn446guyPoOx9Bzx8Ic2fR3Vn01VODG/k2n4cz6gUbz/UWm5yGI39MQAtjTjO2FEV8Gw3CIM1Jt/CJaDBb
# DATA QrmIPU1Kw5mcE9ZMKryVrnBadtcz6FwE5meEL2dyPkUJSq9CCHUmfHw9pl1E/tYcBlW7rFb56xV2hQnyJ8UGr4jD9Y8Zn7m5wttt
# DATA Qf8Zcjome1FqVfVmlncDiJkaXT7nOd6tO8zwaT+1wtAORInDnRjQ5D4md91E6K6GVE7re+rz5rvleD2z3PGnzXfymKtoZvvh5vtk
# DATA 3Oby86ctpPJy0FTTuQsOtdnc4WK2cLnnLAHxc5vWNfsF0Xoe6vQ8QD7pOi/WWYFsk8P6ZhQQVM2Wlyy4Nv7zN//dlKOYcav+Z0xR
# DATA ijFnHMwy/lW1lMh70pIFKBKA0WKmYpiCCZ65qMFWGpEVsihTMJuRTTK/Lg3M6H00iZ3O5fg/+Fjn4D/SPLTMVc2LH5pk9oSMWx0W
# DATA VzEvu2dmJ59118gOVpvAGS6ropia0Ucv6QLHgtlS6F5LCKDI2nqhJsoM9aIN9Pf/c3MDaaOX5nkbzUCGnOoG+vAkpj6a0MDm6VN+
# DATA qYIgNCYtpohEkkuaVby3ycsD5EziYyGkoDIw4QCIDY5CHlbRQLJ/WLVTqNktVGs9fauYEtxYu5hh4aLN8o//Y3OzqCFGWkXoQPtx
# DATA QpMR03OmaiIsl3ma02NOV+ZVlk/eLEDHGgh0EAbfIY3h8YlqojyOZGp2hsU5P2hdjuYA0U/fSnaJbqyhsnH5wiPcrze3lB7jpak+
# DATA CpKJx7u7siHuBNdEHGdwDC5sapkjahhev8BYF4q7nw6ESiNk9ljwTIdTiOBIC6jZQC9k5Y5oLpwc2B1r/8yqE0/fPlkxbqx1nsYD
# DATA /d//ursHeh1ONkzEJVg84BPG1ZSv5KFC2tylgjGzlwfeZEH+Zxwk2Cc3A30yKtr7kYBH5WAIIkHDQLoNWvzpWyKX3Rehq/zTrl3l
# DATA QTycez2YfYDWyYY1+PgeVdEEXDbgjOmT58HkgBmhg8FPAuzPURaforESxuPRJBrjvAFqCiwVhNQ/XUTCVgMWRCZWkQbUjNBX0FVy
# DATA xbhUA+VBoEQ0bRBorkh133sv1rFHzSnEsw8VE4wTUWWEg455ENcNq4h/nkY76OUgd3Hi3C6UdolQmoucvSSRs4vqdT8X7I65/Zfb
# DATA Zbtlzk2OdI6tmoQojziotVG5+zllgXyBSNPO44a29z1eh4r3ai+5ci3vtTSimxS9V0uubjPs2BJ8wSSo4tUMJTYHk0oSOxI2yJPY
# DATA BC6yIJNS7VMB4QlEuQ3NX9bQJW+RinwpaAEpGeyMkCKkRS7sNVaj+LnZJjM+zUtxgb+HSNf0CKKBIjAuvD2GCtxiFtTCN4oz68DQ
# DATA iQJWZ6SiNpOoxzETQqxzaS3Me4C+PWzEBd/mcc4eZDObVBZvVwUn6jTr8MJdqGsLNVx5mcCjnYSDjw4+7gwfbVtz67BuHfYpUeNG
# DATA kHo967Dviu6nzRSdKR4+G6WKm1AJ570/MC8+Nphb5lQ/ZfLa6taV9cJsISlbHtu0tmgvb9irNZvuLwTaC0sJm57KhX9zMe1NTxTD
# DATA lMUw66bnitGzYlRw48pprhV4kxVyCnMaRAO2B1loevWOpq9UzaLuhX657DkVLXF1zlQrnRcXwXHIXOvv2YjK07r3NKjbmEpCZvrV
# DATA O6iI86aCyTLXgV5cCXEsNM1ZCXWGkT5VSDUe228JZ9qfyIyTIXioZ1JGRJL6j1mtWjBUoNToGTz3hh5IMLbY7tlTBCE8ATCQXT31
# DATA EZC4jD2y7jiQ0DLvK6ecgLgbCzTqidvxasNl88b1QePM1rK9hdDx1GMUtXShhc/XAP/moGRLHJCpkOJJThvwvysRv69P/0T//vH0
# DATA S8jwfenhG8vyfQ2tvz+dfgFRvlV1wP95+mdW/PuduvvL0688Fgr87ekfzv7P09+ffn72c3r2DyrRr5SE4Fdnv8A1+u3rs888+gJF
# DATA QhEChDIh8iDPQbCQdQP/7MQAXwTUnxu7h+EJYQeeRM8CUNcqEQCM6pMh6CN6oOzSMiA08GFV9r6S1Y17rHmghueeHrT0mL2Y8WvQ
# DATA hTg9Ahl9iZ+E88VsqwTgfVBdeINFis0u1J+dAGAO7+tR4qb1/1ab5frU/xhhscJKdmvO3op65rfDZTiLQkIb+v431QUPLEOQ0I6T
# DATA K5YBZPYwloRezNn/qzNa1MWcEuCuTXj1UoA01mARnPr8NBpi0GExeBZxxna5JH4EDp2Qzy4LlAdghRXS4NafYwvDgqn/5cdUbT7R
# DATA e0+0oUlIlZA4a9xgGhcdTVdkAXc3y81YZ6XjPStxwN0L40QCHUK4OoSgpQEvBQxejiDgjYGCa8AEO0GCCyOCmwUEYqLF6jAw4Lnp
# DATA VdchCWiVWi1/bciiFhfj8MXDpXeUBINFoET/0mz1ATSG+TU2lhrML0osZdMnluaPOfSEtTamRUxnYR+e30CxncQBjV9nZm4qcCr7
# DATA 6KgCh5AvYwMsx8MyjJPHWbKhigcWWxyfDQQ5IEbHCngqD0pbDcWfJXQp5bVU1doKvskiIWeWbzTVV/HeCyEgJxdk096DBWBIEi+O
# DATA Rt5iSs00lzPs/OLUyQg6GUEnI3iNMoI7u6GdJkkXBdQ3Oke4zBThKmcITlXQqQo6VUGnKuhUBZ2qoFMVdKqCTlXQqQo6VUGnKuhU
# DATA BZ2qoFMVdKqCTlXQqQo6VUGnKuhUBZ2qoFMVdKqCTlXQqQo6VUGnKvjcqAqG7XAwrF1SVbDW8cNG8AKpChZXoHfSFMyL53Ublnhe
# DATA u2rE89r5eh30w8ZguEZ9r+Xb6nuNTH2v1d1Yt1nDTGrVjufX2l6t1vA6ba/bLNeavldr1Ki96Krf9jqdgixfu9Xt9DrrZPlyWeZ9
# DATA mKv5pRdakoe1tslvMy8wWQ1b/faa533fz56vVzPJxM5uz9fllaq+mn5WX7s932ha+a9b9b3j+5sdS/KxUW9f9P21lt3etSz/9R3z
# DATA b9uLtC0/3tjt8VbbLr4t9rhj9csjqvit7kXfn6+96g6vv4hIpHQSLRIpY5klEtlvB4N2LS8SaR4xIpF+td5rdnMikX6v0W41M5HI
# DATA fnVQHQyNSGSj3+p0GplI5LA2aHWG1y4SOcV4Xk4fLrN1DjlCeRxewbqDb4U6NOZi/GBeqxFhDvrIy2g2g2n9mj0sqsLtZCrgLsrj
# DATA eysV+06NcnZTrMxlVC96KF1EaUF9j6qSx7vWWqVlqRp6drWo2zy9qyVfN3rWin3yuUBrQdBxyw4FtR9BylFO6YdJeADSy80qjaYe
# DATA SoXiboF+xUYubW0vDqaYJhM8uGImAp/8XWqKU3AqkE4F0qlAOhVIpwLpVCCdCqRTgXQqkE4F0qlAOhXIl0wFclXEcRIc3QXUo1Ed
# DATA Z8yoyLflqz7JgkpQkovv2owC6FW36GmyhbewIXKvtn/r41f+4zcVVjy8v5ZngJ/Zk/SDmRw2wBspmX2Tjo90/v1zSed19Hg+vjQJ
# DATA pothwDz9cqpLziNSd57J0TccqgpEciF8RDfy4U+CAym5tpxCYu6Mjjt9707fn3P6fs0RLncW353Ff5qz+Bv5OK/1jL4wIsZ8EDk7
# DATA 7i1u5VXDz/ns6WNugqtTvB1oVE0WhnxAVqHOvclkX6kk6h465QBIRuinkzDDmrlgGC3bzTyT5CSayrpXVbFO8iqQ4pvEfhv+dbOe
# DATA onHKtqlcNN9WIibr9jWTe7+5LvO+lfVOLuPVSnNz1o2/t7OuLyo72huER0lIU/VzSmClZUpgXzMlaK2t/rpd+zV/S+VvZOjUvQQW
# DATA LQPEi8rOaXlc1kOkOxPpzfqIew72Yd40X99l6FURjqz3llknt29gkn2hz5fmDtO5DCXypMgzGpPI0uCbe0uRcsyNS5p3gPkrdGo0
# DATA jhAIVAAR872ZwIZBhLkfPwYOYabUOAmW4nikOdn3p5pY42gRkMeZhyFTgytii09pgCP4haP1ihRkTY52IPD85h1YL3hFh6wdsj4H
# DATA WRdAk0PVDlXnUPVmbaXnifkq3wsCU1+G/OqH0N8zbEdYxc64jphPBiHxkuFvEunicBKlM6ag8T406ioM3pk3J0Rk7iRkZdaSp/ds
# DATA wCuFMyzjJ/QI7KeIqPMKjitkV+Y+cv1vRYr6aBQn0U9jQ3mjGPwDLw2G0NcJEwJFTMFkWiWdxRlDOlMUMWmUmkWEQbpkzzuKJyFI
# DATA eXg2QbivJDoZQsWDe8lbk2ONACF4sEqptrCKoNjAsVVhw5Qhh20Goc77OyDmyQ+A2DqhWHugB5kNiAYTLaYBAxuyq4r3WjSNYUP0
# DATA jJbZ1UBgGj6aM5DkJRVUkBpH4xRhKzXCKggkJjDhl1lCoevAxNqy/ZUtjDCOj3QJP8CJZmk3MavcnC3CgizYP6KMrMjoLgiF13ip
# DATA 2PJ5xE8fiqVlfkNvihT615T5X4egaudCaEZSFj1luTCPz4JBbhvVO0+3Fep9ofOSXhEuFWUWPPVswkOYlFFYwYR+tpe1BwcAM3Aa
# DATA zA1hWOaPqC7IYKmMMuFUfEpUZdjlOsb+EjZlHKFJbINepoiNc24eUQJzAofRAGqwFe+NmLsk3J9hJgMJnAKMQwx+iZWbFQUkRlbn
# DATA 8r6avPQC1dgLi0HfrKcYTVJzRZzEUi5okn01Ocs/zz/mp156cSo3raryFEiNZ9lYxooFYrmZqL2i2X+q99WM8sQ4WCrp8DxUSWkk
# DATA vNp3+uxCWa5nEE1k/LnaN2Cb4r33tO9AmWbhtB+Nr/YtvIf7Td2D9BKaPYJe7fuaImAxDM2eIep4jCWn1Nvy77q9GF+bBu03b37l
# DATA lGjd1Gp3ymA3kfrGT6QuKj37fFEImz2916FhWqzsK1cwXcN0fL5+6TinoCAcwByGzPMKb5HXfb54lF9ECtEd5Ra83MZyDcIzulWp
# DATA FzPZqKxMjrNpb8k7AkNzNqfBLMwLMAHGViszD+3TFNjmjxXWVkya0nlhVppFEwqRBI2/hUA3Z7WEXo7D84mkYZOTYKaFHHZqgzUt
# DATA +n4SckQ9x4adhmmqtQpfIuiWKVz1godhkpO3+pfTL6A6dfbZ6Z+UBtXvWebq87P/g+Wq/rd39veQmTr97aq41T9DrYoFqaBj9dnZ
# DATA P3qnvzv71emfT784+yUl+mXJO/03uuWP9P3n+O6dfm1Sg2rWZsGrn0PXiv7rNK1eBCVbsmE8j2ADGRhTYAcs9ywugtBWxJ5ggNAE
# DATA 6MrV4IQ5mYQ0phy04HFpqIR5BnIpxhgn+2tFI49GjpQjXVslrF7DBlr0kxCDhROwsgGoDAI3rV5VbJHr064CJfSg8N61klVsYubG
# DATA N9jgrkesirzeTG36hZVik3A8CJa8j5Ds42HoBKvOa7cr16l6Dd2AW2AWJjgryoz1OI43ZIFtOX3pEXYHl4laBbG24On1fpDlHyXh
# DATA IAoRjYZGAY2pYYJoV7acosbFaEpwaCE17E0WqYxnAsOWourdj2bhiorVLpa6Gc8Uut6zUq/apRBOt8qhgEujAC1TdQnn/1JEnm7I
# DATA 8V+539/J7e/q9W/K6Ysx5ktvnPyz6izXoT6VL6I3CsczoBMCHpBgNpnLCpyMlvPRBCuyUvQDcbUgescJlzl/gLQ0qkVWR2nAhJrR
# DATA 2wTwg2Pyk6mujkSozXjrAdZkkwVzKVL+J5HRBdquPaV2RyDCFGKJOuQzXeKIOfcbnLmEOCxAwPJE7AtSgRBl9P9BDl7wPkC9iUJJ
# DATA AfFLmEABUlP0D/ZUAOfpNfLFPAY9VJ+VupzAlBOYcgJT1ycwdZ4f2WkuszvUvUHUfhnQfjWY3SlJOSUppyTllKSckpRTknJKUk5J
# DATA yilJOSUppyTllKSckpRTknJKUk5JyilJOSUppyTllKSckpRTknJKUk5JyilJOSUppyTllKSeGyWpVr3R8tuXVJIaDofNQf8FUpLK
# DATA rzzvpCNlV4rf8urtzqflRrnW6Xi1ZqPsV336W/Nq9E+j69HXfA31w06v3lzVg+q2PR+qT3WvVu1MyjWf/mmorwUhKKrkar+3Tgiq
# DATA 1pWEqfwROW4tfVS3pJfqzZbV9EoHSUSJ8sJVYSMIm+FKRhvtmud3qNhNr1b3J/VOudZoqm8r+Qx7veHafNZX7ava9BrN5qhVrb1b
# DATA a/heo1MbNTVfnKWB1Wz44bokVy221aCc1ms/6jYmVc9vlumfWmfi02uoWTr4XPY79GX1h8JLO51W3e9veelFpI6kh2ipI+lsltRR
# DATA r9qu+YO81NGQ/2dLHdHXYFjNSR0Na4Nhr5ZJHbV7VFWBkToaBP1mt5lJHXUazWqtee1SR7zDpMzQw9YSUpnNzz5r8ISe/Je6uT0Z
# DATA sDWNZGawTeSHPVf25h3Uh3JBuJYJwsnS26pAkZX2akCePaxsm6OHwoe7ihNppOEXE/Au4K+3PLbdeW8UIbJa0I4FegKhN5en0Lht
# DATA tGpbNW2+fjYXxykJOSUhpyTklISckpBTEnJKQk5JyCkJOSUhpyTklIReeiWhodIR4qNXVODSyd3hd+XSaDmQ1UOI/RC4KaXmpzRg
# DATA RMlXl+bqMqQRWV3W6kNvIV1WEBreoho6Yn2gjyiHcvEkL0Skfn9AyfPP6dqf356CFAlggd7H9y3X3vdhPA/Gcr6P73o3mI8qHDfY
# DATA G946uZXeWqqbbZ2h7CSLOyrtjkrnj0pb55rcgWl3YHozld9zcJAaZ1KHmZkHSy/A7zl68zkzn4g9owUMRTjspoSfQZs3Hscn28/6
# DATA TqJHfPx4lsTxUJ8/Bs+46ajkf7EVZZGE6VNwm5NHTJYoypyqBOXTxy3ve+lihkE1HKgeHaVG+YiQjRI2SsjhwTpBpzeO5ljEiWny
# DATA kDITtgiZ9JPFpHcIbphoyuexU3Ooeohg7zGf3/0IIdwcg0nCnO7CoJ3245if6C9moNmWc83bGLRfB4ZIlrKPzmMXlRVtCJJ1sAAi
# DATA SW7VaRgOUj2cSXnTeSJwmdpxFI8HfNYVOafC0hyY6cDRKkP8dkRZHi+ZKNxUm2k7YdZhmnScStes6FwGTOTG8RxFp0u9+GTsBeM0
# DATA 5oPBWynC3yLz5q4jx7bprWFiNR4TNvcYbXJ16ZujVJ+iP4EtYnhmcp8xzvdiHK94zKiejeR9bEgJQY8ejflkLs7GpxXvdWZrZtv1
# DATA tEANzIEyj1RR2mCAjUCcljmGqFj9g/l5pO5cc5znE3IkhlcQ21Fx/t3DURq8jLpOMOHXkaPj1lGU8P3FXBoX22pm6jSw8MSb8964
# DATA Mo6UChfM4qegqWdxnNQwmj+U9CS+wikSNBzbVRKZ89xBMrkcr/lrQkSNqqPOf2Fic3TCq2Y2/wCVj8YbIjgto9M1EJpn2pZCeISm
# DATA YCDqZXwE18BpbpgZGdRMVd/DMAufdw0U5/d52DdYSbFJ3BwT+DfnIHeWiJtRuBlFfkZRNCk3rXDTip2nDxunH9c3rXiAqsjkcCQ7
# DATA ekrx3HMD3oREqQTS6DJHvry9o/NkMfUDZsAyFzJ1juplBEmrm2U9s9Ae3fJ9/cXb+/Z5mbUfNBnOXcxUPDvr8txoWlnu7qqgyvFG
# DATA VigZz3fIpbo9k3hV33OQaiVrdmXW8wqpW7ImQU/6OReV3CGT+kGTS3Mhw7WV9nkZ9bdldKMQqsxf4a2snvbiqqFKV4vSPNmR4Sx9
# DATA i8YW6h3ekZmLl7xW59uesVtvQpA69eoNdc8J4tM0y6eJdHiUYKDkp7RkFqbfopvFN/JwxF8VD5vMTI3IacRstVHfDHV4Y/hI1kz0
# DATA lAHLYJjUI60ClRnTc1ljmSawTUWrTJ6WVQhM+rNpieROnT4INQvaDiqn3xzs7dR3HPbeHs13QPsbCbQvqrLzjIlQeQdwtkF2FYDa
# DATA IjRMOhjoCLbhC5UibFaheab0qS8ErSD/94o1jQpEr1etaLRClbtWz2gH8lprH3VGYYtvIYgr42BYMgo6jLIW6UgBrIKdYqe4tKza
# DATA LX5nVL/3VhJh3Qa7FDmKSJegUR89Aobh6L+c52K1wygPd2gCiVlguG7ZRbFqCpGp8JOqgwy8hUtBnjyAoWmpFVE1qMVk1873A6xZ
# DATA IeeE7wo5F9pds6hCueP1C9MnhGNUL8soDVIcJ8P2bGu1iOlTeekJZxG3ZBjdfsfc8rG2aczqv5zfB1gJUgt0evoc5slRg/zCHi+Z
# DATA jM2qH+VRiU9iBQKLYJszSi9bV68vDXenpRxEwK0PHR5LO+ifTr84/cPp12c/O/0Soj+nvz/7FYv6QD3oZ6zh8xn9BnWhX6+KB608
# DATA fPqns19Bbuhnp38+++z089Pf0Y+/ZA2ir0oeffri9KsyPfElkvb4nq/pHnqHSAttFBOi1PGWz+kNdKMTFHr+EfUPwV/G68Q8mii1
# DATA sGVJFgRxSQZatTs1CY+gv6zpnGXhX9mrce4JkzbnVKZpNN6qIfT6KBBWA4sy3OkIWehaDQk3rSS0rl2uT02INwSM4pm58SN1Yb2m
# DATA 0DDKhum3ormJBF+xmpCIGjNekFiRpejzsusI7dJiV64mdN8T4XUIgZfni15oWl4i+BH20E482Qle8d6NyQKmRgiRGvEYfO+g9MAa
# DATA AXN4AJYFarNLgM9j2fSRIHw4YT1GCdYx+BKxRpDEFsWDtpvkZhCzpp89K+mg7UVwokHO01/E02udoEs6+JcjdHZTzv1afPtOrv1i
# DATA nv36HbuY5WoNZBtdb663XIdQUFYykGhRAulqnueIuGGzpt78p/O7MGXnQ04sJ6IbEAowEf/O+iZYAmO1FbUllN8yCaZUutSUW0pr
# DATA kheZocmMhrDpfCfZIOCrOQ7yox4opWFCo13m9CNZ7tcLW0iGyeRYxMgoACWhVJWRRF6KoHLJ8vQxZH7ioUgX40VkiN6DOYodccQj
# DATA GnrUqx6KGsoJDRTYM4g+yBsMEtSdDog69SCnHuTUg65RPWg3n7KjqPn5mPeGwftlsPvTQnenHeS0g5x2kNMOctpBTjvIaQc57SCn
# DATA HeS0g5x2kNMOctpBTjvIaQc57SCnHeS0g5x2kNMOctpBTjvIaQc57SCnHeS0g5x2kNMOem60g8LqsDr0L6kdVOvU+83qC6QdtLru
# DATA vJN+0JEpMu8izGvNDJrhYFjdpDVz704/SoD/RdjHl4IoYZ82kzQwvUGtphSGcre3qo1zbrd0fihtj+7x6LdyrUt/q/Rvt/l9uj6u
# DATA dat0reX5tQZda5Xb3bLf8EeN7rs+BIvanVG7ManVm+VGc9Ral5OGvynjSsDo9lHOgBp+DZmhN0zKNa96LBI9W6oxHPa6rfUSSdUV
# DATA 86Q8N/3qqNWovotSN7rN40Z10qg2yo0qfSpKEHWDdq+1Lmn/4mpAYvNaDUi6j6UGRMXot+t5NaBau95pdG01IL/a6DQHOTUgv9Os
# DATA t4JMDag3HDQGA6MG1Ky3e50wUwMaDvvDTv+61YAUKFkf+NBlLWAt5Ymwca28HYV4dDPcTnZvUfjHTJTWTYp0GA1z3VKj0mD9H5/1
# DATA f1bXo1r5TGlwYw3Tgl24IFTjQVI+wtQYehbVQXhUstbe7c+e3509Kn2rXm22Wz0O++2XNqfUvWBSOsvpLOxfVJVIY15ED1cglbUi
# DATA t3lxXC2FS0y4nNIPk/BgECQPN2sPZTVcsrO+GXMUYK/YEGMnpyTklISckpBTEnJKQk5JyCkJOSUhpyTklISckpBTEnpplYSU0s+H
# DATA 1rGu7Dx3/hxXUYZHdIPklDfVkVYXwo4AdCOo8/QnFRbzeT2eMAH6yiFvPt6GpSRhqwpwUCWequNrmpA2f1BM+qhM5PRJC3fG2Z1x
# DATA zh21cUed3VHnSx513kg+eD1HoN+KmOuCz9JyCLJ4elYfhX7e6DZugo9bOReYDtmrogxHKff6k/Moms2zZsDKrhiS5s5abu6mTdJc
# DATA q1XzNM3NLVTX7PxA6aJGL75wR7CsYVGWezKCa/3QnZgHU5tCusXLPR/Q2KfkhdhO7tyOFUngmidaXF3kW7zb3jwJHzJX5LmPNflF
# DATA NgyYANAwfXL+2dtSmh2Iqt/U9gmT9WCyLy5L9bthkC5AGo2Dtf0gyQiqH8yFko9Gkjieyw1yrBm0PsERyJ4Rjzohn1XxfsjObRwe
# DATA k9FgAMSgOlFpczdW4jRxYoiHkpjgZMX7gBcABBrJA8y3qIj9yJ0s0dDUENE8R18NMa3csX05R+olC5zxxpHrAAfsweFo/Dn4Awmx
# DATA kc1y46c0O1uks1D4D5kxO5guhnDECeZSkiB0kQbRcIgrix7zqUfw05QYy+6sw3qKhICKMN+Z4Pqbcs7X0Vs7+GrBV4dXXwq8elFu
# DATA 62dM2cPr2tkC7HZu6/vkjRg0MoBkHJtmVBSso5Bu4bi+abKfF4Lv4jporVft+sqprddyOl2W3jpb9NdwTBCFwj4hlEXZ5jJSa4Y/
# DATA S4I0IqjJS0H0uor3mvAG0SxJyGrCYAqI8hFIhITuJYVzY5lRUXBkcwOMItQVaeJnwnAxYR4CdQ/pDVox5GKG8wNNxGJYnUw4/OVi
# DATA PMnVjANDDgwVxlQXzXPRvPzYuRFFPWNCQ9YDhnBxPB4Lz35RsFv1kyDNKPwq3lui080oaR09X47Lb5bE/XAANW6hoouTTxehxHKe
# DATA Rp/7fmREnY0a75w8qNYEnERzkZoWT+oxlwvnYMGd/ChYHJHX/IDcsFYLLHECAktkuUfJO2DACIZDBMU4VJKFPI2ffnsKfz8X/dqF
# DATA UosIJ71wABK0QdhLyCOLKjK7UCYBxA6lrVLW4v0zekaRAw7IFBAHZU5BBQ1SjS7AHId4TSLBUkU+TRhgMA57QVLx3gF+QjbJSKly
# DATA AyUENggwwEASoTcW4rURE+OtIzLkj6nFWigh2RSq159Sw0dD8LxNQqz9Rf2tYuQjZrVm45nOEcHhKLIp8kcQ5YiHQ++IXJYuouyT
# DATA 9MYLqtR+AMZGtmPIqwcnwVICUzqfqg1THdbh6mM/QMmonFO9pMLAjfgSs3AfKlpDUGEmfLJAGa4x55ywxhz2w3ojXo8yEG6MOqtS
# DATA s6cR3wKacNYHz4iqQThlehbBmJgKH0GZhOmfojH9XNJxKC5AJrbTD5JkycyN96nOAo7bqYREYV7E47SOz3HAlHxZJb0XRlwqiRMr
# DATA 9kuE5I7ieGCF2+WtMXU08oZD6Wv5Jryc2Df68pJZH2mMefXCYt/I21WLfQsuj6SDK/7CaArh+HBwDaLfr0HzXtGFqq0j16Dx/VGB
# DATA hfRa3sTi3u+ga8gYQ35NtuWkophztW/jU0AfGZVErBDNgijxHiJaHKyW7joVxb8ZUx1LXCYOksERYuu2vMz/q2RkvmZRF6jDfOGd
# DATA fnn6r2efnf1qVU/mX+i+35/+ViRf+C5WfoEqzNenf6SPn7OWzJclz+jLfHn6h9PPIVfzJX4q66e+9Ojr5zopuo1e+POzXyhxGcrH
# DATA 2d97rDHzW2jTQIXGicq8ADKNU63ZtRKLm4UxJKCV554LwfTrer4mcY8j3rYNJ6dEw5i7l+mFM+Uu4/goe9oVLqaDrSoz9/mW7M1O
# DATA YyY3mzMjw02rzKy2y/VpzHABzV3fA5E41fV4WLxvAO5nI+iF/b7zJFhepbQM9YGUMHYiBOY00wAa45kYGsKJy2xvqitXlTGD0CAi
# DATA GM8n9gTqEHzFUyC5jx55bBfeB7w9QMK2R9gfuW5TuWgfgqNdM32jzabhnDnNsfeDfHi6oiGzzfI245SVPvSs9GO2Zd+pxziX/lQu
# DATA XcvJXMqTvxwx2Zvz4tfgxHfy4Tu68Ov24GKLxWJn2yafYY+5DkmZYkEzZRnDOZHlnGozDJTEDMJvTDeASNeUmjSV1VoUw+hniFuF
# DATA 9MRxlLBcDBpLy8pQyYMUF3Fk3CgKYzVUHOsFRGSWQFsc25UUj2SbGaYJ9LE3lojbURLyeQCpdr3VTcXWyfuDCoG/n6tHcgj/z1WS
# DATA WJghLzMSJk4sxonFOLGYaxSLOcdn7CYJfy6yvVF4fimd6qcC504fxunDOH0Ypw/j9GGcPozTh3H6ME4fxunDOH0Ypw/j9GGcPozT
# DATA h3H6ME4fxunDOH0Ypw/j9GGcPozTh3H6ME4fxunDOH0Ypw/z3OjDtNqNXqN6SX2Y4XDoD4YvkD5Mcc15J3UYu1rqVa/WbI/q7fqx
# DATA 3218n77na6TXbrcbg9XqbPperVOlCm0f+43W9+l7/jmyzU5P6bJwW0pbScMtRYfFz/FKNLr5Nm40Chnphd12MUHfr182wUG167db
# DATA Kwl2/KvNYb1Ru9ocNsR0ri6HdqNQW15BHVqNcsEEN7Sy1ShXkkO7Ua4kh3ajXEkO7UapS+JX11MumOD5PeVKcmg3ypXk0G6UK8lh
# DATA rlGajavtKRdM8PyeciU5zDXKVeQw1yhXkcOmb/Xlbr6Va/VCiupComq/6PxbYb0gxdXqNoLGWrG0daJjzWbdEh2T9BMjCWaBFJ3q
# DATA in6a33y6BJqdrpVAs3vxBHJF6Laesgi7JXARPTPBaFrPTOCepWcWNFqNepjXMxvy/2w9M/raDYc5PbOwMwh6g0zPrN1rtZoto2c2
# DATA aPVrQSfTM+v0G4F/7XpmKuqhNjSYmZAE4wlLcoDCil7oRWozP+vwSuWaRf98ykUds++FBGKjoCQ5KexFWZOcHYjkRZ586mrd9/xs
# DATA mOnL+l1y+naaHB+Fuy0VNXdZnLZSLa462zETbSP5sLMvE/mV1cNa3VokVvfW/HwURpsr77EcBYP4hBdisOJW9bTNWXXb5YAFz4rN
# DATA bG7Dfjo9iVW1Xd2sgWbX6TkRDau2CjbJk2XfCaE5ITQnhOaE0JwQmhNCc0JoTgjNCaE5ITQnhOaE0F5uIbTHyrojari7SsoMn6nQ
# DATA JS6Suoije6gIuV1YN+/SwEY2swfTiu5WD6M7/MRhdOvW/mNc5NsOo+HeSTQldEU4bDmbx68CxH8AUYzJjzid/ce6B83ustAaC4Hs
# DATA Nfxuo9tq+93Wbc7S/nf5j8pC7y4w4A9p9l73ZeCt7R8O4sfyjuIr9nr7h0+YNnOv9+PqJ/fu0rv2D4XyDRe+zUnfqh0+CQmsKy44
# DATA Ky+i/8YJ7ql87NPdin10tiCvp4a9J5I9GMdd9fNP4mi6x6MV1SD04dAZbqkfZYF2by8o9ag5glu9EqHHDMmr0o6juxvR7DhCw4wj
# DATA 2yDvSvegdqM3Sdlo5ojXMsaXGQEOkKPfz7CVYDrYG0f7h1JH+d95VZom7moovler7udvgAtW+Xkd91bk9DQZ2xMtWWeOfjpmFces
# DATA ssqsYg4DO3YVx65yQXaVjaTY18C68gHouDQDyDhmvg/m7DLEK8+WyOsm1OkYCtBViQR58ZALc44snXooG5HU9xyb7IoiXc0SpGvZ
# DATA cnS1LWJ0DF9g+viA+QeaoiBGp+7JxOj0QysacS1J6pFApM1acuyT3kR0/bw7a8IGTAj0vBuZYffDk3BMg+g59/pVde+UIHDh3t2l
# DATA 69i80cu5RV9Y1bq/0hoN4o9SQg/hwFDtGXodAlmGFkfge5Fqh5XkdqPtYRIbL40XCbR8hyKnAv5tQY3gcMj06SRqQSBxqmh8qIhL
# DATA Tx26N2Qx9M4VtphR/Z7N/0NlqlPDjHWjMCKza9PaqKtaYLyT2tw3gTEk8yUOdDrQuQo6M3ThUKdDnem5ePKZcf09YKkhziSHuCE5
# DATA CvM3oNMIkk2ifhJbFHgLRqiK/y6g3jXtQ91ilfvOOMWsRylnqEVKmEquH08mYdKPtA9k5JqEWGnBxoWduf+4ZLN7DyRa1VsiZhZi
# DATA lwncqBFQEu1fcqbYS7GGf0udd1uFqCo8C0vkTwqcKsyhf8wAkLnCB58hnRZyOip/stwghIM682uxp4n5QidIfc4jT+sOM1DaT60A
# DATA OwRN0RegNSX3RdtwoAbnbzCA23RXP4biBnWXY7759ezr5mfYiHD3+/iwBV2KY9YIT0KoNiSBk9gC73ItjD0f0qHV0c5M0oEGJaPd
# DATA wRFrWd1RdWnXRUEOiHfDmH4uwWC2pmTBt/v/+dn/1TKlKGZb1ayCYoqqkgwkmS8FjBG+Y88ETR6NJNkJ0bSvDNw14Pmid38wADUe
# DATA PS1aQH10NrJ+niiyfjK0V/Agwz/xjqyIohWTgU3pLRXvtWCaqQJOBzIplZ/egiIMXlKvkpM1KkH62Mml6rVgPZeo3sbm6s3ZotQy
# DATA 8LJgeCrIPBjrer7PejLkJGYlqTU9seZaC7AJYB5NQluUbTZe8OyZ5pcLQfSsgKQi+t79aIK6GhJaS0cQq2LojUs1H19nccoQveK9
# DATA CfFFvGYQpf1FigbilGRR8ipq2fS3i9bv5rpVPVfXKkZ8Gnrn+KDr9A3s7Qm8+n/8pg6tpAHVCRYPptAzP4F8ENnWguqO2kKm+KlX
# DATA owbtImgh6y/9kOYgFe99GrJp6n1fDFvMFwpQrJPE5xU9hDcOvdfsO3CGUMIlPJNWm7wq3vfpa8iGTO1/ZYZ86SrePkLkqvkjcrQ0
# DATA yaAkEl3HBs4OqeOXhc8p0wIDdyDZF4xpJnUoKz6pjAVyN4wUcZpASY9jQigPvgfuUpwMTJm3NDCJBFMtSlWSl9FvWEKRvHGlH0VC
# DATA eQo9suMoph6iHg5k5Hk+Bo/WhQaPv15EvPKpnbduBKlgsl/ycTBsNkDGQBoYyXQI1e6l42hG9cmdg8cWCJ3x9KbH/KY6IggGVXh1
# DATA YWLlock7CufSdFyFWEhM40mIC0eLkAcOPB1NZaJC49L8SoaP63d+r7NfgiZSZEzbDIsS1pifxDIgS9ViNE5FQlOIksMoIe92glS0
# DATA HTONbWQYfmm6jq6fqJ5PWJBZnfFOGppwWpFG62M1uaO08cQkxkIuzx0wUrDshAwvwKzFys3DFVk2tuGKuSKVdY86mFrg1UTC4r8F
# DATA KlrwlbrbiDueNErlPK2nb0LIJZttuZCLC7msUVBwUZZvfpRlYwDluVJUyB0VWPWUY1trwRtHcxxxZiYUlsSEiqXyJhyCyR7k8yRc
# DATA sc9aguF55io/Tz/JOvghq5J89OXeHRpIi/1NH33PHa/ryFk+61y+XAjGMhwW5SRWjqRL/+3HsA5523La11lRLI9Z3M0ms+f2WCPM
# DATA YT3HX7g8aiVm5N97wJjcmAhEkIPp0qxafT8+gRzyUtnOqx5fWCA6RajqVe91uj+kwRRgCCAkQ8KvYhIWTdjgpumJzB7m2Gjn8dIx
# DATA 8+9HStFVa1NBjDYgbAZ9XHCXEfDqxY/CFb2ovLW8FbFgJgcgqToW/TkVUpr9ZVhysnUuY9bjtlUu/5llKf8XJCfPfu1BkfL0d6df
# DATA nX6+qnBZuPPPmeAl7i95Zz+ja1/Sf78+/co7++XZz0+/wBO490vc/geRwKTbvz793dl/g3ilRx8+o9v+KLc6HcsXALJ5Kcf9E3UA
# DATA 0Yz1KDRPznkkqHiyW95LFzJhlQ35rFsrD3IHhs9gZ8IRgalMo4aYsHKHQ5wMSwsj3jy/RcXyNaEBE6kMJ2GZh3DS6W9awLLQJNen
# DATA XgkccGwN98rwWAVdfio+oUzQPPGBMkmY4BQRsSsVtOTdEqMg5XgNpH9UoFwhGCdquWsLXrm85X3g0iPBKkY7usTD5gABNi0QZMYs
# DATA AdpvRMNh1MeGfGxblh03odYA17dOQ0qDfk4k3L+iaLmTDW6GJfne9ax0LXcqhBO4dL7+KXy9lre8uIt/SSI0N+Ter9q77+TcL+zb
# DATA b8y1i1nmqiGTuXxm/eY6RC5zZcSUPMgXDNtKpQBIdjKbiyucJRh6oFM3CnoRL/zNU91q9MTRERZYHpIZpDKPJztWy9yYbotnNh54
# DATA HJFBYvlLFP5SMP4lu0pcohqNJiCmDZT/MQ31OMOGNRAl7ahzz9teV2QllSWVc2BBFoQ4l0yRglRQh6gArHym5VmYlBnVUQssJjzK
# DATA HlowATciy2UCbBthg9PAdBqYTgPzWjQwd3YwO81kLoCHbw7aXwbZXxGwd+KYThzTiWM6cUwnjunEMZ04phPHdOKYThzTiWM6cUwn
# DATA junEMZ04phPHdOKYThzTiWM6cUwnjunEMZ04phPHdOKYThzTiWM6ccznRhzTb9VD1ty6pDhmN+y+QOKYuZXnnZQxLam3WjNTWazn
# DATA VcXahQqvy+9S43nJskanVW2vqXDIbrb8UaMxKTcaXq0zEqkzS3isqEaWCY/VV0TfqlZeC5JqK3mttjbltddrdZrBSl59n/LaaV1V
# DATA XrtWXtudrXlVYnZr89rodfjXfF7rtarnk/1eTV7rnSuxgXa/0wpqK3ltVK/SBhrtK7GBQTsYtFbttdG9Shtotq7EBtqtTq/dW8lr
# DATA s/P0NmAlR6k1Wu1Rq149rrW+3ynI49KA2m9eTsSOxlItYifDsiVi12jRsNHZQcRuMGzmRewaYWNQzUTsmu1Ws900Inb9Tj/s9TMR
# DATA u3q32Wn71y5ihz1UZVnd0N61YenXWWp1Hcac2f0X06UrBl3r2VJrS4KunDKfU9ktltraFkvVc8Is0dVVGRVr1tMMTBTUlKvbXFGH
# DATA Q0wNC07ynzr/bnThoinZlNcRZTgxhkZenU5ZzTqVvcspxsmKgVrEXdsEJrRXjBdsFJuzWmALNl21GKcv5/TlnL6c05dz+nJOX87p
# DATA yzl9Oacv5/TlnL6c05dz+nJGX47ZG5WUHMc8qdDfla98eI++3ta/itAcg82PX3lTHf8bmJOQOKzHSmasydYPo/Eep87KasKfmVY+
# DATA pv9N789xmySrflACbOobi8PodAc04fb4BM+axG8XU+FkrEdT9ghG7szxILqD9psP2rsD9t/gA/YXZT98bg7eZ4Gt7WyITPLGp1mn
# DATA 5KEIWYBgeUTft3EhPttz+i/YidXz2HeyQOV1cCMWWAiumBixyONwDivifSXQw2QIVKvUh1JOzFALvb9ANIZ3MHhHC4iC9ULWBgss
# DATA 1m/wHtBkHX7ae4uuxiC51+yHQhPFEg2KXYHsNtYEznKinE1dkTeg+vlMOc6h98Qg8DRsLnw0k2mFYpkush5uZVIqdDlEr23xC2bd
# DATA fhCTpxup0+qy+VWTb78XgG7R0PQn4UmQ4EC9IhQ9CcZyND9QBuqNURDWSeAAehQkQkwhmc+fh54HTJL6g8UcRTKHoIsc5at51LVs
# DATA VBum0hKsYsMDBDZhePgyCANDpR6kzNKgiLUClqfh0+rRfEv23obqzQUyh1HEZMwi0tCGBALMlBo/SJSAQTxOlR6jUdPhZJKH3glG
# DATA Ic4vTttvyeT78po1lfgSnVi3U3EY2WHkIkYuWJWjpXK0VJdBxxvR+LXRVX0v4j7AICFQRE+awYZq7KHFXXXDnIg3IQ4swR0WwQF6
# DATA TELUHFgqt8sD68fM6GQuZAq3jep5EsH1qgDZHVSCJeoEyV4TYOJLHBLCy8/JsH7eZNhcyDLcXJ9hyaPKcq2Y5ermPHNozDZdmNYe
# DATA v/i2RKb2z63mvAqz/p7l2V+b5+Zls6wDZnTDu+tjbufkOEvAZNq6ZNX12mxbuVbmozPdzOV5oyDya4toPLA8GkaLF1cX+V1xw+Ld
# DATA gxkfveEFbD2XMsLJPHrxKRHFDiXFH9FDIfS47nvD8IRD2hw4npuIKniw1hDJHyVMVGf8/zQ81ppXhgLsh2pc10MhBNcCyKJj/ywD
# DATA 8or3N4QUBjzvoZHRGmYJ9g+wM0hY17RGpoSyZSDlzkIlkjcz9MCUjqYZogMXzTdN2b7BINz2rg6EOxC+EqheQVsOhzscvg1WPz+0
# DATA scrZ6W7AMTD0BZsFHnI75KtMLzzOXJ2iKC1lLKbsagzBKfg6sbcKXgeJz4SyE+5VBRHR54YiiJIuIpGZkcMgmzhXL62enL2UOzYo
# DATA 8HswCj2LIO88cPrJu+gnTzmGiickmrr5TgknyxQCn7YoJ+uwohX8g4rt86+gnNXGBWUkP9wsIanrVUQk7+ci9whpk8lAlDYJ0UwF
# DATA wdQkPKIaM/FZjsOKJBb9Z4i5s2KfJYtM+Ua6bTqPaMIsKxA8V654rwdJsgQpazzNh8eTgDUbGbXOk6WKEjMpK/ZAJpIxxMzjqY6T
# DATA q8mD3Umz1R/dRbLVJbMHUrz8luKb+tUsinSBN/tyxwygcWpmIk+lFZqZ8gWb+c3Nzaw7hWpmE/TPlmRkrwWPGLqh38EQC5ATiCZr
# DATA Qohdr3KklmS9cAEIUzQvvUji6Tg+GS+FEjphZmMMrvBFZqmH2pw38GGAHJlR8amacHvRbqwRc6PMBdvxgy1ixtl4pXusSI8oiuQk
# DATA hBYruZzpQJGBc0tqJbCsnw6igGaBEwaow3C+JH+6QB1HKngV6J6s5MbMZJ4XXci7ZvpoqVnCIef7CDNSjrlxBAwLhJEIrj1139xW
# DATA 0Btr10uPwQ92HoPJYOd0i6jrht6UtbfTh8uV8Vdr20izAtUI0TSDjFE4idIZc1977/CIGXCUYBwkR6CVBjPjNNU69SdxIuOr9BUZ
# DATA XIcBJJIRFriSfrm+VM//sPr9nYdV5bsIX4FeH0UNlKMaBFrB2nRJWffGcBlrsCg4FNEWPh0Hchw0pdK3jo6mCPXIRFQjTARWmBoc
# DATA oDOZJcxXT6OuNDPn4yr63g4FeyGG1jcuNLRqWncAk0ESnKCD8O6EcTS0FqpVcE3fodBDGGBbKFUOaO8F79h4BjMabiwNefqLecXj
# DATA kJ9Zy1bbA/pJMEOd85FQvZ9CR8ierl23lvBSLXqzAt5PFaH95scUMwnMfkjePuqneQnML84+O/389I+nX579kj7/DHqWkK38I/35
# DATA GXQszz7TF9fJYn59+gf6/xenX539A8tdnv0di2L+USQxOenf0ZVfsn7mV6yc6Z394uzvIaB59gtWx6S0T/9w9o+UxC/o76/pnZQC
# DATA bvoZ/fB7+pnu+Vd6yZenfzr7lZPJfCECpdiWhuFKDYvK8jjp9EBiUezCejQ9KPH3I2x2RxS1D8k6JdRyHHDkKjBTBBNzDTxE4fqj
# DATA ivfmo9kY8IUGUzQWcq0ATcYOvFU/8/Ux+S/picifU9C0Y6h6zLhpBc2VRrk+DU02SnMXthbymrqKAK4obpJpR7G5/QF/9UDatRiD
# DATA JOwqBTSjVLKC6KHsbAxx5jeAftAynDv1zF3a7hqUM3mVlFfLowmmukjNGIAanuYhH1Hrw475WL/3bhikC7V8SzW2gCgUqyug5Wis
# DATA NLHnlHWGvHk0DlXIOuF4OQGkwWK8Kqe5m0luRjrFvvasFDV3K4eT1HS44DpwgdbavAwceCmWU28MClw9EtgJCFwIB9wcDBC7LNSC
# DATA Lbf5vPWp69DhLBSfC40wNWsXmswUxTc1Q3FWOccIYoyVHqd9kIZri5eeDfNfJsCn34bKkFiOlq9MH4bzPuLeu8pxZh7fQgyUuTRz
# DATA /xPBCQPsywNrFBhqKL+epMgna3J4gBe+KW/xoKzi+Ojnacr7yDzewyVYRAcVySuhuBKPUmqdvFGCw1aBWUZz0ptOetNJb16L9OZO
# DATA vmanKdBFQPNNTgEuMwO4qgmAk9500ptOetNJbzrpTSe96aQ3nfSmk9500ptOetNJbzrpTSe96aQ3nfSmk9500ptOetNJbzrpTSe9
# DATA 6aQ3nfSmk9500ptOetNJbz430pv1ZmPQ8i8rvdkatoedF0h6s7D4vJP4JqUekVv0+kIz1uW67C9F3bCbVazfEB4q/sVv5fULu4Nh
# DATA 2FmtZWgC+vVRzW9+Wu54zZrn17xatct/6s1yp+ERPi536+Vmud0t1/yW53fLbd+rtelLPd8YrU6n2Q3lHfk8+w0/yzO9L8tzy8+y
# DATA LMqilmE0661wVcqy3fVqzfao0xmXa1XKXvvTLmW2VS/79EOrU67VOuV2udks1xrdgrXUwn5YK2ge9lrBMPDXaR421hWlIbnvqxy3
# DATA LRHGhlWUvI0POv1+b40iY63j1f3Op51WuUElqXe9KpWp49X86qdlaot6g0pY8wrSikHYbrTW5q3ZaWd5o4Stau5allHNq0XWGv1G
# DATA 6xJKjdz1tFKj9GJLqZHy0u/uotSYuwKlRj/shANLqTFoDdqDTKmxPfAHgaXUWGv2O/VrV2rE3vbyNkhDDteKcQk2Ng9pJGOLEqKU
# DATA w1phRtzofNvDvwQ1PIYbWRLa31pLjPIrw8kdo/6+lb+1cwlOEYTCdsy/irt5DqKh6aEFwHOhUNXuFxNWlPBXJgpZqJMm1Qn9W5d/
# DATA c6tVjaaRjWw3v71W4VHAIpVZ5nzZcqm1gLVewnGjVOO5xqDx5HorkErx7ebbOZ1C0/AstjAZcjqQTgfS6UA6HUinA+l0IJ0OpNOB
# DATA dDqQTgfS6UA6HUinAzkM0Lnv1sqipyibjiH+SGhGSz4+0OfdT0IVz2S5xz0lF4kLeEKSgqm+hY1+ezWWZOxPRPsxl4iaq1qpyJXz
# DATA kxESWZAnq+P0ctTem0VhP9SnEXFGDvHDHtojrwOZnbxxp8Pd6fCdT4cXj2i5g+LuoPh23u3n5gD5g+iRdKES+afpEkv+kRyytIVv
# DATA zJFHizQVXWYshzrx7MPVU884Csojrzo7PUQqcjIzDcbhBemzDaulhB65i9PN8QShUfuct2PO3oU5m3eUsCniw+b7MF7ith/R3y2c
# DATA 2eQU5yJ/+L58fBH4sk0dXJAk8rXNJJGqNoUg8jWc4hziWDecUsYHic0yHiF3MhWcB8fpfOiy0pRnCQLPcTSUE8zxnFUgUnZNCEEh
# DATA GW8Ykh2NAYhowhLLwWMuiVZEeRruzMtWyes7VsmbmhOUfLKukNeCMXgFmKuXs0udiS+YM9eyhMO0ot4Q0WV6GjXFCyQ8r4PmHLlm
# DATA /KEuSOgvkpP5SGx6FRWj+8EF6+VHm+tFepSylMWAkUlmI9MgoTmpN6U5rYdxhoVBQd2KBQnQDGTiP0A0bFLhVBTKQEiQso4IfZ5h
# DATA vD9eanDzDG3kv+5oI+/HC+aw+MniKKsPzTY90+zT8WSITSOQaaBBYIbpFToEqxkpGaMBQQ1yZn2quPEoXuDEW8X7EBMC5lZgpgTB
# DATA dUfj4KeGqOMp2WezofCC9fP+Fu5ZPahKDdH82pvpS1JD7yfxMWyAykyzm6PQSMfyJjkymmDRBwvH/am3mKK4eoQBQTALokKWaQzm
# DATA fVBF8+LyM+w3H+zYb9ioFXOLJVnLjAyTeAH28QWYKsYCHhI+I4t4P1SxBgM9soBpOZKhlGGZTcQbiLnQeF2sj5ulsn1ZGBoymO0m
# DATA 4W4SvvMk3M24v+Ez7o2T6eeaso33sZgdLaLKyrta7t2hDl1sYb3/EsU12+o6spXS2hwqF4IxfyvSn63sixSD6cfYOSQvW077Oifq
# DATA pPG9H6xsq9ST/FV2Oesx/sKlyfn3cU7ZC+ITrPXCjGMDMk+awOv4QvYQH51md/Oc8ta9SHROOxLbemZLlZhvDjiYDVRbgNp//uaf
# DATA NIzgV458obITBOnNw/GYpy5KaEIYvb4H/Jl6R4KygjmrRQzAwkYzltFi0tPNFXjJaDkfTRSaZcDKc4OjSH4W5MdkZJg2g9TM4vzy
# DATA eM8jSLoUNXKJaisJM8I5wwaoV6BFZiiTrjgJkhVO3XyDsqiRAY6sWPUS0mpZyTjU5lDbzqhtxd7c2olbO7kEYtsIDq+TfJcFmoaK
# DATA R5/J3FHXvBCf4+B99oTw24AAzvl59lrLytKJYEXGloPctdyahiz10+W3aPzls998xdvrT84TutePmuHMXDArDHJApCgZX8sL3duS
# DATA 8dVKbfP6i9pQYGdWLu2SW/OwyW52xeS3e5XZVRsv6Pd3Nf/vPJ7nTGLv2+dl2yRisp1dOaeaq1a+61uzreCrWTCTXam8yiUmH/IW
# DATA D9MVUksiChZ2746cCVZ5VtuT7aBadknGn0ikqmbkuxWIvS1JPKX4k2ArltLKhgCblfqHqdlfgs5nwO27Ekw1TM0sOXwyisZhNk5E
# DATA YKudY69OwpS3ZqWDenOYkTczPbBa4QTElY0rsvWNoG7BBPROK2+gpPrMaKC5gzGkWmMPlWoxofuxPThLh/mk+8EU3MEzKkCEc4pB
# DATA MuOFXo4cQ4oc4cqTUSgAPhu4UDIQTfO4xgtbBDoqnhKzQwkN0XS6mNHQo/iD8+TSt7neXxb0bIlw8Ryd5xC2DtdvWIPri7Ofi94V
# DATA lLO+Pv1XJc0FcS5ocX2+qsD1L3TblxDoEmmt03+z0qFPLLD1B7pHi2z96exXp//bqHSdfk43fsnv+t3Zf2OFLpx08E5/e/rF6b+R
# DATA 0QRjJ7j1QuB/BvfW1g1IBSYx5F0nGCfY3gyOYaXWFPTkNCQxex+NjFNh/T5h3nBZutC02yWlG3qEzj4KehinZLYubNhsMyA774WY
# DATA IWwT2/qI7jIZclJbOeifjQw3rbZVaJXr09oStW+j/8Rbsq23Wnf+JKXm1jfmDewqJbYCEbbS4gpqgVAK4+S1zmmuK5fWej8g0Imf
# DATA KdfNaqlarbLXoAqgIarivU8OxKAeVrDgSdcomGEtWO/8nwe9Q2RS5KhTI0KB5gofkSPA2YKihta55rYZpuQ7z7MSzzq3AE43y7n3
# DATA q3bvWjPr4l795Qjm3aBHv2qHvpM/39md34g3F2vMFd2O0T1Pfeg6NLJyBWeJn1RpttvFpEl3kKpFswEWzXpA5gF2EpeooBEkfajT
# DATA RFSEcQQtqelAv3YYRGPEK/sBtIpYWyhfLHjbwFT0hBycXmCOpukMRUKIlHrIrmpZWcrMGZDK+yj/rNLEW9FHZHMIr9BFPlPOp805
# DATA vjHFCh/PYResEDULJAAbD1gyS2BBas6KU4keLAm8PUKkLBoE6iR7KMAwTLEPMUpHWMcMENXoi+4KyhUNsQGxPwongcc731mFa8a+
# DATA yElpOSktJ6V1jVJa5/qgnaY6O8Lnm5sFXGYScAVzACed5aSznHSWk85y0llOOstJZznpLCed5aSznHSWk85y0llOOstJZznpLCed
# DATA 5aSznHSWk85y0llOOstJZznpLCed5aSznHSWk856bqSz/Eaj2ry0dFZj2B62XyDprNyq807CWVyxnJcuV5xIM1VrOTqKVq2Tr/B6
# DATA t7u5xqv1bmNVyKnrsySVSsoSl2pXO91ub524VF0S6UcJU1Cpl7Usbak655MPzHXyalKDbr3dWvd8s7nT891et9Vb93ynscvznbDX
# DATA DmrFSpj4jbrn+60yGXazy+btT+q1Zrnm1zy+VpZr5VqtXq412uV226t1anbSvGG0IM/VGXQG3XU1yHJhBctvd71GvUYGj1d71VG3
# DATA WkjO1N1Kct1LSGBxF9ISWNIbLQmseqvVa/uXkcCqht0wsCSwfEqonUlg+YPqoJFJYPmdVq3VvX4JLJoJlen3nSbtvk++Mh+3ynka
# DATA 8Xg6RY8PyBndJ43hFPjUBdYJJDq0si4RbzF+XAiZWD5g5e6gAPsNFO8oKJ49oL12cR64bs6no4QdjhLK6iDihGsW21r5QuQXAmSO
# DATA 6NkTHwXksieMG1yzYleU4Vob8dGGmo8wbBLtMsFjlR3Eja3pF38/p57yL2qhOBxXzG092fy88dPnvGbDFG6zrJcx8J3kuLYZ7+Zp
# DATA fcGY19nkYnzu5JKz4HS+nM6X0/lyOl9O58vpfDmdL6fz5XS+nM6X0/lyOl8vmc4XbEGdkA8Hh7bq1xxLplwRKN1dsfV4kfRDGAhb
# DATA 1WE0ZJCpOua9ZhWAZz6CWMGbSRIjj28o5IXuRZCHxujkSMZk89q7BTBtzQkYwpYwuSiJ+he2NXI77IvmmEmEvtNQ8fErjGsEnntv
# DATA ZUf/CUcv0zVjwf7hE8boj7PcYKvlMJpSdShVM6YRVbwPx1byr2Pwoe6KkGoJ5xgngZyh4lbHW3vYo0zzS36RlT9FqEtDDU5CvRcb
# DATA fOqd4MyiQp/0G2eQzJprH6d2yvpH+uXVbbiD25DaJyvX3axk+49zmREyKpMHTdKo3oTTgMiHoP7DJwbMf/yKSbyCvNFbzYVbNFZB
# DATA hY2uUW/PjkHelht1bfDZo2J5VXGNsW3tL1zOdY23WzI0mcPrKSHGy1Jne4Kh+/NkTFO+v/1b+YrNgPR1/zvfke/0KNXpx6+8yRIP
# DATA r+w/3oC8FeimoTCdP2DEvieN6ijuHZvCpdgUHIvCN5tF4aLs9s+UXcEEYKVEQtZnMbnPA5jbvfc0DTeXlA+yLkBtGW0uyBv67H7G
# DATA PCC5xEPbHnzA/Za3eWFRaONTueoQsGD1veyp28ip5iHko7EbCe6NEpOiQqBevZ3c/rkjm3gBDlfzf69YOSFPinHVuglFrpG1qgkX
# DATA Zcn6KIkUdIumrNVI2A1gxrBkGR4QZi5LgYBPQGQ2WQiHw5Lj1CVDoC/GqIyHDQVeMhVGe4vTAxwHASP6eDhncaUk5DA6K3ApwS0G
# DATA +h4vDDLf+DR8xDFexaxxro7RN+OcvEnBgTsH7nYCdwWmHMeZ5TizLoDqNkLH6+LSelsIm8iw1VxeBRHYzDNln5tmbLwJknsVWdCV
# DATA q4t+R+/E0Izj+jawpkukDJc5WJYjWKeKHI85os0CCFgrZu/2HYSYDjGmyacDdUEhavlWkj8cFle3/bhW8kv1T8gp6hxtoJRXQTV6
# DATA 19v8iU02L0FsbjFja/bQigKwz5INJ7HHW0m2CA83BHhD97Bw54pQ8EYyeRPDykznxeWRx5RH6KUURlpHcbYwBGcz6TUlRWH2X4Pj
# DATA 4IEMsYrNDAorOgyKbqLqgfneTqZ5LjRhzQog0mKH5BQ/FjlMkJ6JRNJ4qQKhpruD4UoIuOjpE5zuYtfJnFNW+K/imeaCRySMvOjP
# DATA F0qFaRxNcJE3GoGwCiRxrHYB7q5UZ6VgCNlUxIbJ2dRCWisfOsXcUq/wm9ChmvMZyzmfdv6bgVAzN+MgqoOoO0FUG4s4gOoA6lbg
# DATA +azJXt/LdZIpHN08mmSiTA9kmZQJUEuWCqCUzntT0yCCYBHHd7i66Hd0lUHMvhq8nMwWGhxRvrDlbLo0fJA7Mrhydk1uRAmKrACE
# DATA jgIIqLNSvw+Z3xKDx5ponTpxvAapyh4FGBh/UupACsnoHzNwZa4w9QQk50NOR+VO9tyYYWmzVpHZ+MCiP/I5jyutO8yQaD+1Ahmx
# DATA cwDeEQOj3BdtQ5jokTqWvPkui8dWZBzN1y0ph2l0xGV/gz9twa55bXDZSWADFqVmvgk25toYu6uls15CgF3XxgUF2B8/2azALhUr
# DATA CuyYxIVaI10F7Zdaif1DbBmlkieLVLZ7sQVOmTtVEeliDgRlTr0CHWETRoANFF5vQUBXMaZG/Yr3RsQEqwsm2vUmUcqzR9nrgu1K
# DATA rCLKm0DkGvdWXhkWJQZIENHrEqXP9tTS9gULumAF/+c//GFzDeesUSqaKV2TUIh/EVeN+tHcSN7zL5n6EnPfEqgWLtV4pk/dz8na
# DATA EubxxeHVeST4/P6QD4XT3GDSi44W0H1Uod+SHu5EKkrUHwMC+0zhGw34N5mwX0WNXtJWJ+lutvpeMBFTAJV1VnViLZjigMFW9vkK
# DATA qy14qsfhHJJYsrvJPO2xjAdGLxb6WEJaVtS6pmAGRIcg9EfZodGTmkJtUDAd5Nmb319fyPhE64xzT6X4dBEuQl1/72AGh0kbTaAz
# DATA JuaTIOJgDl9Qx81DCEC/IR2S1yTEcNLMUDlhVP0QRwu4PqkCpwghcUJzeQoyvSFUFMlVotGuxPTM0H7Binx7i+0pJyF1WFyh9OZJ
# DATA cEx+84TKoCvzA3WUYKQIsgMxy4QwTDhIFSigUW46Z+E4pAVcIvMT6shTMzKoUXVCo0bKc8kIFI/WsmomLjePFJ17SPNfzcIN7PdM
# DATA 6/XDXev1Q1bgs5arcL4x691qOSwJj7AfXA6IUEFS5TLgbTL2ekN5nnKsIkOG4XDINWyPA0EvZfJqmqFxeEfuUeaM0VRQX4TB9iey
# DATA m7VQoXmQIHsWbZBgrkj1EK7Vuwv1xI6DLWrXHw1E/VEM/qwA8VJqSd0QL8XCmy2jRy0R2gp6/3z69dnfnX5x+r9P/3T2a+jenf0M
# DATA knj0369Pf3v2K5HG+93p52efnX6Jv6d/Ov3y7Nerinp2OqyV9zNW48OzX5/9Ek+dfkUXWW9PpPfo7x89uuWLs3+g5/589nPI6SEH
# DATA vSQ8KRvpva/OfkF/f42fWXHvj05a70WI1oil2XrzMuV8GKGXTmVbMBQbfmhiM8J8DzhGiGEAph9GCrK+gd8f6u0kSdiPZgpzpQuM
# DATA R9zbJzGT9W9V0ntd8mV1ICemZ0dpUDs3raO32ibXJ6UnppOtJH4gpiSUJ8WbMRJZa47hybWoZfOO6pk6dEFVIRNGvG0SThdOT2+H
# DATA NrtyST2B9TyW89CDKLPEzXoEIPToJnieh7EPs2GJzDU+UaI+WuGcedZE+pcPHaDRoskEZ3QgJkSNbcSIL2R/W2SAi53qWUnsnV8I
# DATA p7Hn/PxT+nktqXcp9/6SLMDciGu/Bs++k2O/iF+/GbcuJlmsAUta71l2netQ0isWVS+KSEg1YLrJgkdMbZeI/K/4xJKIYsnirKyx
# DATA CpPFcTiPZ/xMmPKB9pjg0nwUD9JdZPI+QB3KMlYxR1S9iBDwxl0q/iTCBpOYUBn2bImjz8yF3hmkiwTCYAETjFIlczy/pMP2SYj+
# DATA wyVacssID44oASKwwkp12hjSYCxyX30Eq7WemVPDc2p4Tg3vGtXwdvEeO81VdgW7N4rbLwPbrwK1O1U8p4rnVPGcKp5TxXOqeE4V
# DATA z6niOVU8p4rnVPGcKp5TxXOqeE4Vz6niOVU8p4rnVPGcKp5TxXOqeE4Vz6niOVU8p4rnVPGcKt5zo4rXbPm9evuyqnjDYTccvECq
# DATA eMWV552E8XKqb/WupRpXr9aN6lut3c7rxg37na6qG8pgRJ7VJFHPkmg0qlnb+KK2J4en/G4uvXbD79f7Kw3lN2ue7/sjv109rjUa
# DATA n5ZbXrdWrtWbXtenP9VyB1/KXX9Ny61K8zV9Sq1ZHTVan7bbXrtWbpAd1BrnqM6ZxFZk4vz22groWMp9lHnLOOvNrALqufd+q9H3
# DATA W/XqSpbrrapXa9Y+LVNZG2Qt5XZt0mxQ3j8t+1195dIFqPmXELrjXqGF7qSDWUJ37Ua93mjsIHQ3GLbyQnfBoNtvZEJ37Vaz22oa
# DATA obtBu1/tWUJ37Vq91mjfgNAdulR5O97w2L1Ytxb14b4X0igQBSVJuLCYtyIVV+cFs2y5LJ+0wi0rQSpdQyuByEK8305rXQT+Qk7V
# DATA 49hblYGTekYtga0tugmrrmbSwPK8hJxKW6Tr1m8VKCrarcqsra0Z4/j06ld1mxrcDlZwXVDESbs5aTcn7eak3Zy0m5N2c9JuTtrN
# DATA Sbs5aTcn7eak3V4yaTdbzE2KzQe27oqQ2gCn3F7Z/6584yVHluVSkmfxPBjL/ehRt94N5qMKzyT3+OL+LaoBHEel96gg2gwcM4sZ
# DATA 376Xe8dt+UY/pjyKzOO3sB1vr2an8pEcJrMSKb6zkAw/u3LkTCuIyRTQHOlwh6jdIep1h6gLx3zccWp3nPqix6m3EN9e1zFr6QWM
# DATA g8HXLqus5pj1MyTyuAnVhYE6nq0sA1+9vaN9RWmru92UAxgZAbx6Khub1PdMsyCvxTCJmICuqWQbOPYvi07YYsFrUZXaZuJb8aeg
# DATA Yv7/2XvbHkeOK9/Tr/UpcmZgdJVFspkkkw9qVeu22nqakeS+3W1r71paIUkmi6kmmRSTrOqyLEC27tyZwRhrYHeABS7u7mCxC+yb
# DATA faGxR9eybGle7Beo+grzSfb8z4mIjORTkfXc3SG7u8lkZmQ8x4kTEf+fGdZQDDhULfl/SnT18ya+5oKJsF9fFuGmFeHK5vHlQRWU
# DATA No4HR5OunBJJ9VCm26u+5zgQCzH0rRg27Qjmo7eS93BftajIiAY9u7iH+2zl8TDGAC9MTvSB5Hd6UNlEH8LH8FMe6ND2UjJLxgX2
# DATA aVIrHcDrPzjyoKSJShaDlydGkXjrhc4ltY7PjVMzVCF2KQgKEGZOXwfYSWD0qJD0cXDmT3BNjtIp1t15SsUSTEO2iC0RAJwGZwVG
# DATA Xkbt4iSZJ2s3d2wxAJhs6P3SZBjpjuhdmr0cYIbUZwAGt+8OdgerBCHaWV9zOqDh+TlY7CCxzpJdb8k6u/U5t1u3hcJeuzwQL5hb
# DATA C8GLRt8gJwnI1J+URbcV/6DNx0hhiqxlqF67qtAzosBxGdjUBQWkiyanLlGTWg5P3UwJca7+IattmgKLSL8+QVrVsM6q7ZmCNO/p
# DATA 0ROhWSpwKs1PZVsswjyre5STdAk9bJSYDZV9hgpGH9JIGUoITGpS3kBR6OQ3+QZjlMxLcHOcH7LYq0Q5oizWMX7HTNRingNSVEXP
# DATA aBpPCqzMzrHRquw5C00r3tv4ADZIERRZATiCsSbaD7Awtz7WjwBdUbHmbUpRV0f8DS1x1aXZLWJDSeDcK/CUr+AdYbOsqDqhx5gm
# DATA +xFUrEqeZVQnrCw69BhUoKgvq6KrX7gY4xdIwMbuk5yl6SzNZZZmbpxyHlPnMT3NQL1+YUqJQaqUFSdJMmSVOm4QmTzlYCBNZalI
# DATA YknV84I4KwoyGEF3Ds0I69NMBWPPiierd6pd8TLidhSwN9lKUOqO0ibVciOHiZ5vzNhNuIDDATYwiEC2g4JtAgUTi8s2rVbdafzc
# DATA THfRX1bfr1U6OVfV59V3axnPvPlx8zFiWf5tyXHxX/Hrq1EuujAE5fKTUUSdyZhdi0UcWdSWIdY3/MDbt1cyKrUyXVBuxA8iRSCj
# DATA KQi2yg2OCmS3Y+9vm+pFD1+nGC8RMvaQpFjzkFMdKfcQMLYOw7QvWqraQqdLg0F6ERycK8m/x4cJ51+XxqlxPveq5Xzu1ZpW7j3i
# DATA hRokm/talUlQLAXQecpylCKNKXeJX3gQAV+EzbqeOoQrQqUXkFu5Nrh9hgWrM8xq0JJnb1GfSrF7c8JT2bFMYLJ8q8zVumojsPJt
# DATA ClOKl8nYcIpHsymGHIiWDvITKx4xGNZDNY9mV4qCZyZhB9jROLgBeVffIu/uowpMRFYiWx/MZd9ctatWynPZV+CpNJuo+1IUKc1T
# DATA RSkVxD5pjdiP3p2Eh9jKq5cGWG82Wxo4T57ZffiWWfbe6vzKRgOF8EuehNq61pn0JnMqhBsBdJ/QCw/I5jBmOlm4T6jhDRTaqcuq
# DATA w8OkyyQ/r491YO+hCAUz0wpXzPKJWZVJaaCnXGdNXrToi8g2ezDbuqZVVmdcNjBKxhnHQN5A03n4CFeV12Xk+U2qYV2dV6FXrfOe
# DATA Iaqo2BbILgSaLilHjNhujJHnupZ4+7NY8b2YG6u8N2w28pbzm4rwel4cEhnGqxdPITFrc7z+7+NvTn59/N3x12BsfeMd/+vx746/
# DATA Of7vx18zeuvrRWDX/04//cvx92Bsnfw9bvEEyXX8b8d/op++PfnVyT8WEA6FSWF9R7/90Tv5O/xUpDu+od9/zW/65vg7evPXJ18w
# DATA HgzILkUA+zV9/SMFSD85Ztez4FLJoH7oMoc2D0j6kDSGD5SapMYFTmadKavfS4dCGRZNBb54gOlfPBQXpLRbuFB7OH0ODgAUSvgp
# DATA cBh5Iypv9+wojfwkHKzFeL2BlfFueGRi6jhetq9FdRBXDfJaUiqXR/JStTBbMnqkquUgpnhOjubvl9qob34nV0kvEuYFl6GKiWjh
# DATA y878SMfLAb02K7oLZ3o9ijLQQcaCmACSqrssQ+XgkvNS9DbYCyQywgxVMKeI4fk5wteS93bc1bNj6t1kei3OKZXSBbLX6ZVxtT2z
# DATA 2MquC+11eioc2suZAxdvDmja19msgBditeWqLIDLMAA2Gv+3HP6vZvSXirmQCxb064Y1qsvggC0kH1BTrA2lzHlfn7IC10CoXnES
# DATA 5tP5zlRtjeAtECwSEocT8yYdFKdcFpxQnMp1sBEZ7DH7euEPwgacFK63aBIOCsqSowEt7s5QfFGXixHG2oRqCK8hdzPME0dYmwJm
# DATA xwjMAwpUXB5wTlEbh2smHhUpixnE7pF1MY1HkXZU8fIZQscyNMyWgtgs9GKxQwwIylHCHCXMUcIujxK24ZCz0RxoU9P5aqcBZ5kF
# DATA XMQkwJHCHCnMkcIcKcyRwhwpzJHCHCnMkcIcKcyRwhwpzJHCHCnMkcIcKcyRwhwpzJHCHCnMkcIcKcyRwhwpzJHCHCnMkcIcKezG
# DATA kMJq7WqXfz4TKazRC3rtZ4gUtrD0vBEqzM4XP/CqfrMf1FtztKk69Y7NaBltqtqUHOIykjKosSKlkLJ8P6fUM192Fd8uvHou/807
# DATA c6EHLf8SQ2/Vs8BrrVzgkqoscL9atyFgucBbvWa73ZsPvB60Ljz0HOitJiw2gZT59Qz0FjRzAURBGDarC82CHvd8v3lQCwaVpuc3
# DATA TiGQra4TjTMAyLixaQCZtNscgCwIW/UNAGS5KwCQBd1Or5wByOqdIGqWDYCs0+tUupEFIAtqnVbr0gFkuoGuhU+V/EBTyHL3m9FR
# DATA LxAEm9DG8kFo3ljWj+ucWnBkWo+2sSiz5JlNlwVKdWWBVGzHQ6W0ZE3YZ4Mo9+acR0EsAzzH8xfjTfIDshNgUi3xSFaMR1IyZX6Z
# DATA ZclCX7DwgsodPdei3tvP7JK56DfZnlvGRWu1WnkaGlaZV1PKcuVWmCuLNdZO/sY534NxHzoMmcOQOQyZw5A5DJnDkDkMmcOQOQyZ
# DATA w5A5DJnDkL1gGDLUBQqlO4gKES8TdffKBXa686cxmd1RuvfzjwpwqB5Ee2zBFtDRPsBPe6iSd0yF5tNlsI4mO7ufxb0deWj3Mx00
# DATA tVCYIOGoE5VGZKHuFtWr7tjB32FVZ31wY0eit3sHXcGHtx5nx9i6ghP73JrjYB+hfr+UIo59rHkv0k9PUVJZyYMmxpMd1VtBn1jS
# DATA TwkYdV/eG6vd++mPYNjdofQh8Ffpt93P+Om98R0+k0Fxoh//gq9RPJamJpdgk/V3TIbfkVqHCT03+qyGUZ6/qfSdKe8VEk6f/DHK
# DATA z95jHJLKn7+cUPSZ4EH5ESeSfWLL3/l89euY9NaJ4sHODiW1iDTv3mbTFpA3lSUUE0qyqRfUkDj1JXbj7n6WVRjrssTdvo8yzubi
# DATA ZTVIxRK5KjmkxoLdz7IMQ9GhOGPKxvhVRc5jSTekM375ZX1zaTwj0+QzFfNX5E6csqP7ChwRmlh/gFN3//7FP6kzjcDmxS/7u9TF
# DATA UCQWgi/6u2vCxvFIO+yHOC7Jyx+LoX+e1YXPVR3hyaRuk4tVWT1wJ1f770g928MMVlc964ZCJSjnW9RkNhIpYSH0cXXgVkYXXltn
# DATA 4GZtXj01wRnS057i8rW7C6vmZzkw18+saxIPobKatQeVKERFJ8nMAZdEi8+gxAOaD5k+VddA85iMFbu5SFOwh/GIpovLAsVKGj0U
# DATA zWWSY8Y4nYkz6kw4fYnnX19iW5LMTdCd4JWVnL9+PU7mPRyCB5ED4qv64HS4j1dNk2EyoZnZWqbMTRSteHaOcF8GaWZRY+OiUTPL
# DATA REzOyJrxcktEUqV5he2uX9bSwILZNHJi9DJ1CwQ8pZ5kIh+20PsTssoK4noSLXtE3ljespqXjDGLBFxPWA/92WTKUl+xeu+YRv6R
# DATA 6CckSurDiNivEfo4TXn0OTqin2s4zoRyJtSGJtRc/+pEu5xolzX8rjS+boKY1+uzGEytvGyVkfJ6S3Sh7KaEkWccJWhoh/0kN0IJ
# DATA QkAPYCXvHkRsUHSsqRPKXFjBx6In1BzDQdyD4g1Et+F8EAmpURR1NWZsW36KiagCPig5bUirF5YoaTl4yibwlGEiRcd69+rzOiDK
# DATA hN1oIoEvn1ffjd0+ws2+z59W36nNHcUX4s/PAjrFzr0tVfKbMBxX6+RnZZFjWbBXT4vj86woG9kwfk2S2X4/awyfMOydJTw0Lmk2
# DATA IuORtaiyDdNozwdJzNpWHTYPPX2CHlbjjMXmxizfC2OT4rAfTS+CMnCO/Au2y78fR+kTj53tFloA2rgK7mTSy5Jx4gpPmWdomw6H
# DATA 4eAJ5ZWWD+TwcNtsAEw3oxq9aMRlwOJtOAXhdWcTLa5Lg9TFMC2yZrgtnKGyPt+yVi359jqN8bLvj5k6s9jUPmVbUZ2LopVChlg9
# DATA GoFlIXnJ0nSymJAqeleUTkve3zAQI+r0R/Gns8goKFIlpQkdWAnTPqYd/ZBrIvJ1qiruBeRm1k1tm5en1EHd60lOfkB1h1UQtVSz
# DATA wZCaTKI0chViC1WhRg0SnizczhNIQc6Zsir3QpZdVMi/QaQmmZztSkPOiHr38sPwdbXg+nYt+PVwwHaEmipENosGxgFnSDobYwJG
# DATA CQwn7SM1N+iIzqLsdC55vFKD3GU58oliu1Gu9aIIIoqYapFFEaXjqBMzEVbULydHrGdoJuGj6PAictAe+7atgOX1WZgNpQq2gso1
# DATA MRc1BZemXUPu2tDZK1KPmYZ1QlB5KKMOycCGqY4dFF6fLELUL2QZq4Cy8CFVauhAHmCrmNpjc2OhKs+RayMLwvk1nF9jQ79GvqY5
# DATA t4Zza5xxTWilC+TSNMpVlc3RX2GKUzU33o1rZ2Ws824wk3Elx543evMyB3Z/q5OL+pqZ9PKuBnvkNFf0rJdzKTsfiZ0h9C3p9cQ0
# DATA CLtiF+QcEryrhX5mG8n0Ojtqe8qu8ovoFj7iDf14hURKPW16Rv3dzPOrcnwTw8CEjHsyXvjMHS4Ow6dyR1nOyUVjPpq32nfCm2Q4
# DATA JVaZbhxV9bSJqv5uolo5Nap+c+OoyrYfRJY/nRY3fXsWO3PFxK+2LHq+Fb3KmtipVUHjz5JzATz9A2/vNu9THJKJLTey+TEZ3n1V
# DATA pBWyLMSxELsOZpdydW5Mg/tUjuPeliCyimx8M1b7MJdWOHDEJKLJYNcytXMK//+JbNOOnqDSxLyHUdKAdGTKcBjS8A7YzpgeJQMN
# DATA MzBFBcpmsRpIqeiEarIllFSz99dCWmJITgZFhlnyji16Sxc8zERoovCiFLxu/ItfxBhS2L0ymqUQ5E+PyPZNhmnmRbVj1o8G41MW
# DATA judKNVs8tv2q2TKw5L/s2aLHH+BDVuJnCky2ckmjjKZW9REblkvsxbDKLdbhbEI2MZl0Nu3wvzG88GvQBvMMwpPf4O9F2uF/Pf6K
# DATA eYR/Ov7++PfeyX8++fL4u+NvT/4LPfk9fVLcQmYcglgogXPIHgMRvwJG8eQLuuF3J/9AD32L274//lcKRz/5++PvgUv8hjGIFKRj
# DATA Hj4LMwxTvbKJBVd4EE+Qo/RMQfkrucPRSAwWTjJ0Z4kwWUQPqBSFRgDDyhA8qCfVRs84jjo0G18HN3yotzHQAMBoNYc2tCYTusCu
# DATA Gm64UCqXhzZUdUTfBs6GJu7wLwv3Y/uK1eE+SnpqT8uFow05AjmwYZxyZXdYw82K7cKxhm88HQ/Qy4TaGTJMurNBCPJ6MmXNnpL3
# DATA Afp+7ruyfV68+IWN8fSs2f9EcZgNuadMZRsUXCjJNNRrWeFI0DELQMPTq+Bqq2W+ZV0XzvD0NDicoRvpzzHSa27hWQb4F8NTeGWD
# DATA +8WP7RsN7VuO7FczsEu1nMsDi1l4XS3nMuCEc6nECgBIQIrzF3esxOpzjvMJCsWlqaByoK3pTdQpioc3X8u2Yi3RDStpxF7R+Xzb
# DATA kEhovKxZ7NJp0uEVRx6PNSqO+XFcS7o01x6lJvrRbJJ44ZDxbzzkR2Q2xJ0YS+M5myBnAURPcbAYgXcjeKPUjmq1VkjWAxXne1GY
# DATA IkJs23WmcMWIkcheHaHUydq6Kur27Ejql6MVOlqhoxVeFq1ww6Fmo6nNppbxVdr4ZzHxL8LCd6xCxyp0rELHKnSsQscqdKxCxyp0
# DATA rELHKnSsQscqdKxCxyp0rELHKnSsQscqdKxCxyp0rELHKnSsQscqdKxCxyp0rELHKrwxrMLAr9WCzhlZhVG350eNZ4hVOLfwvDWp
# DATA MPC9ql8+KLZan/qNYrXhNQL6u18NKp/WWl7Fq1e8auOg1crlUsdvVzu9eYwdhVVfirGrLZAN5aSfAPxaeYBfUPXnCH61ZlbWcmwt
# DATA I/hFzSjsLIITLT5gM8gFX6m28sG3qitDN8nMhV4rB2tCD84Uul0iTd+r1RoHtdaQutZirXVQa22c0/4ijLDhe4Hf6NeDYC6UTtBp
# DATA tztLUZTbYwel3WjsoDRBCztY7wbNRvdU7GDYa/fqOexgl/7uVizsYLceNAKDHWx3OrV2zcIOVoJas3rp2EGzTQ3C//sbzdfXcPvE
# DATA vvUW7CJtjs+9zQyUaur1VkTdTRwWJH5LAYaBWomrLND6sLC48II5t7ttNOoCyc+7ydzzfNgBXl3+2GGydbpxDgXadEKmiJGbD+pu
# DATA OG+oWNjAfGTtzQV6RFfLXuVl3l5ZTMknrQLfJ/+l/tgz7vXEwblsLcznyRqzZW2S2Z5wwEEHHHTAQQccdMBBBxx0wEEHHHTAQQcc
# DATA dMBBBxx8wYCDNt9Nki1eDCGl8VFxRH/3R83yy5VygWaW6qdDLsJdmbJpzNcbckiGD7qhkb3Mv4JL1xki4Mj7//43r1XGt24UjUsf
# DATA 0n8j0NYo3Lt75dc+vPUBa6nzOTpeqEEg9KMEUeIpD0VYwjKHbxAXr32Ee5mOF7ZThLhrnsInftc79lE2SZ0XpVP4kaNXvH//9f+L
# DATA yCykfadaKb8sV1ncE10DgtQoM4cQc2e7Tzvb7c50P+9nurclhd2Es95zLrb1mLB30TTMEyXvPVR7W9tlKRzsWk+HPztHIy+DAjZ/
# DATA mP2iGWCLkgBnJYDl/bX6rP67TO2SiiCv6UVG1+bHcD2GXjehH9JDPqP9AE5IVC2WAuqH8aTkPYqn7H7Sgu9SAUW4fDaW48mqcHPH
# DATA 98NMymgM0cakx2eRM9GcOYWbhXJ+EsFUDo3cDmyiq1e6uaZTsFYLcsaQM4bmjaGFHtWJ3jjRm9PMqJshhvNA6isTLbqJwV98krSN
# DATA Is5Do91AzTDeHynyl9JQU/jICQ0LHYhb9HCzKEmkIfCrcI9qPA5vyGf5DtGhgRtyYGu3LNFM2Rj89RiqM/CPZUo2Ng+GfRei2uFw
# DATA X5vhvigp0CdRSZ9yq1kN+2K3o8hC88fV9/L2XO5ZHvOnZwHeZeXFltyVR2v4STpXhbhyH62CSldsKwGuPD5MRKwpmUEwJoQci0BW
# DATA hmgpWiIRNTxkL5TIMol5SOPaAbzIv4A8y2SYVy8SlSKy/ZJsvAshCEO1IxSN+h4byvrMqTQaNTtYLuy8KABtFt7EJskSaHJMSzlg
# DATA bMCCMmcMPWAJQp+Pf3Xmknu4cck9lAPmYqXronsXtgg6wpDZAFQc+0r9O2XSVzRmdRzFEsqjw1B8LOkjat9UBDJJvaf5jPAYqn1R
# DATA 3JsOoqkCC0xUXNJxMj1/keVSdnVllvUmW5bZT9bRylS/JGX2EwgQIR/bCUXIBkSxNJFeR9GCZvvCyKLcpU4cF5MeWSOGp9WLDkVz
# DATA Sg9uU5GEx52yuMMlfcj0N2aumEbHpd+epUfnL618mp6B4np/4+J6PwS4nRczqK/PeFRpX7T0TWOgXm8f/vAn0ZFY++0QClpePxlK
# DATA w8LkYMShsUbdyKOCmoAWBlQOeFXsgO/FTwUfx9CErDDnhd/OX2j5lF1ZoWWj8JZl9nh1menxXPWKohyIa1l5iT8C+/AxDFATSoUV
# DATA OBBHDMsjd9Q4wd447x6Xb4/xXdQJQYQM455Ynjg25Y1nfHiOxRNGQLtcQL+Xxf3ml0hl0xJ5P1LKdRg+puonRbiU80GRHmCkOYm1
# DATA IUJ9icfHu9ACjkSQUMCAqtVw/8YzawQAs5uHsjjVRgpKV/TvLqDNLCbkTMV0tYS5c2FMXgQ/mxWEc7Q5R9u8o82uUs7H5nxsZ1xs
# DATA XOmTuyTBaZmSy0wPIyAqN2xM42K7RqjBJZHncp4svfcE9j5vssbyU5P3zfBMWP1+CugsC8V0V9aljBp3GuqsviGH7VB7ywy4i+cF
# DATA atfeTmd4KuBOAsgAd+q7Bbhbio3z5bIGx5U3htzJbh64C/FBGGNCQYZKMefVnANRPZB5D3UICz67RpmxX9jW7h1iIZP3FzXKq718
# DATA vs+PPI6eoifqWk/RL2seq/Fjb9PdR/YztfIaN+FKRJ02TbGbliy16bMLqbNdd4d9CsX7hCzPUXRUsiWfla6zdAJwCB0mns8tLZwo
# DATA WJzesDamaZIy3bHqTJ0FxQnTKx64KWjjjheHBvct4rFX7n6trs0vVtvOPAZcUoFVK2Wud1YLpz5qpuGXak9uJ19ToTetZNgpFK3C
# DATA XiAL/6l0fSOK40CmiqyaPZ5NAHqXhe0kZf1USyB7A4jcc2I8Zwg56kWiziTsTS2E3Hv6WvHkb4+/P/nVya8BkTv+/SI67p+X4t/o
# DATA y9f01JcnX5z8Cpc9+udruvg7/vsrgOPoyrfHX538nUHCfXP8tVJIh8LXGNqpNGQ7TNyNN/XZMg89U2e8vw4PQu+NbixnsUT0Xu0r
# DATA 4dlvbxJHoy51IPztMJkMusb6h+d7NhbfKVwJ4jobHDFdN4FLWyii7DTIFihUz4OnoqfU0LprEXKvQ0CDtSY8/lt4Eo4jl80ITKdw
# DATA 1Ry55UVzeTC5PkWHyQUZnJrrq75+GkzufiiS4JcBlOPNV2Q70r80JojrCqM5GowDym1WdBcOlJM8C9nMGaFzk3mVmU5pw0ZNpobS
# DATA QZHloisKL/DR8IZ+l63t/VlIjWIaUd/24zh9UoD1Q0/ff/BTLx1HipSB4++UNqUKM2MbCK7F6Qa0ueV1dLWJs7QN3hTs3PLEOPSc
# DATA sx4uyXrQWLozGw0vhAvx6gyGS7IXNjIXtrQWrs5YkEq6LDOMoXAzG9plUOysbABoDovE3WgMDhWZMmagNjnEs/kV2dJJhsMZumss
# DATA 4L2DGUSHHRYsKZJSvnQie8SfROygEO8fMixVm+1ppKci4+u9eMKnaNN0Y8IdQFqp8s1qmBhlyAFZhBPxc6hfezRXjvmAA+8Iei/5
# DATA hEY0j5PXoQxMetOS91DHWw4oKFjYvBN4wW6RswIaQWY0LZhkhvyALg6kg/uUyXFHvMec9pG4a3gvZzRijg5OyKN1AUSmqgTlqmPe
# DATA OeadY95dIvNuw9HrTAe71pnlVz7TuAiP6lnnGQ6A5wB4DoDnAHgOgOcAeA6A5wB4DoDnAHgOgOcAeA6A5wB4DoDnAHgOgOcAeA6A
# DATA 5wB4DoDnAHgOgOcAeA6A5wB4DoDnAHg3BoBX8avdauXsALzqMwXAW7YCvREFz+LFVTIcnZxGy/K9MadQGjRz2VULWo0gmiOrVSpU
# DATA ALU1ZDXr1a0zv7pZaVfq1bO/ulI/86urzUa71j37q6vVM7+6XmlVa42zv7pWvrayrjWurayD2rWVdd2/trLOtetW8yozPNeut3v1
# DATA eTM81663e/V5MzzXrrd79bkbV/nayjrXrq+2rHPt+mrLOteur7as7XZdCepXmeF2u97y1efNcLtdb/nq82a43a63fPW5G1f52sra
# DATA btdXXNZ2u77isrbb9RWXtd2uq37tSk2F1plffd4Mt9v1lq8+b4bb7XrLV5+7cZWvraztdn3FZW236ysua7tdX0lZ266HStmrNir9
# DATA oF4+aARv09e806HRrge1ztLHarUGP1atLz5Wg6OjsY05piYgFlzer+eC9JvVamUxJkE58CpB0K+Uh9XAK/cr5bncaAdR0G4sRbI3
# DATA z0RTr2Y0dfHnWDT1ZjmMgnqepu63qn4lyNHU5/jqoKm3o1anl9HUg0q9XmsbmnrYavfCckZTr/lBp1K+dJo6O4OLbd6kbzydstiu
# DATA seiZt7UpDmv7mXkgulmKW7bspjdqNHiDJrZnMhN9cbdjHX5WeQ0fBNtsW0bd2paxEuhuhbqetS7FpZyWgVl20TWCjyX0w25y+EqL
# DATA fsSfsqdK8fMSvWoIF9iKJdjKQnDr8zAL0FNbTfX+NVm2Mr+Ol+w+UGu9uoaZZQC1FzTzdBfmThTkl7fLq2HrdkmtcYcvq2vs5Ga/
# DATA uoOqO6i6g6o7qLqDqjuouoOqO6i6g6o7qLqDqjuo+gsGVc8sRqXdsLNr7DtKtfdQtD8y4Y87QqziLptt5cER48pFVKQ4TLrRnqAr
# DATA 6KJss0Wjzq6JyEQRNsheJQjqAV/FLE9k09I9zUbnqbFCnKvf0Cg1IB0RgwtiCmG2vaYEHg8VbCT7pS4vSKZdhMyFiS+o5tw2SikN
# DATA 1dFOuVCv7cI4wkGVnds//1D998reX/0F/p1wMB/d3i9QuVqcdi5bbxFOD1WBvc8OwlE8GISvVArjwYym/ekr1QIk414JPv85R4Wn
# DATA sSYuH2k8/aPZ/n6UyrjIAmTew3vvvWKw8Z0oHuzgDS/PZ8+PSn6TafJvxa8LtP51lv/JdHjnQpEARACHJvkIQvPjx7FA5f1SRQeJ
# DATA zlmxRDAqiOAFNPVE6JBfqOoMNPGmkOebkrmsa5AoCUGyRQHpORMyDVm6+to6c4ozOO6tsGQ/MxMNSKTNydPS01kl372DkQWOqzmN
# DATA HIh9qARAycWWvOEYy0Dwl4W8QIfTqXM6ddvo1M2JuTjFOqdYt0TzZzXL4qYo2XnjCdopa2jl42Sk7O7lJd32Z5DGhTDTKu02BbYY
# DATA gTcbd2IVNOZ3rMaqxaqYRjsvSZdHay3I0Zn7+pW7DzA0UdeiIy7ecC039TMZt5ViWka+gg2cMKEeGECgbrCMU2QV/SkL1EtwKbR8
# DATA PRnz9VT3DsRioTWl1OaA2PKsJxnnCWUrinMEbXxKSgzjWnMI+chf0uPoRE8BURNZL/RU5mEaqVYp9XG6f6zsIpbby5Ru1dCo0//I
# DATA GFKeNqSgWAe8jygV03xYqCcqh2LWsSh5P8PIufBIpz+DbrHWH1PmSsnjSUNuoBU8sABQxVNbyFGFM4uCjEso9EnPjT6WMSsxIsyg
# DATA YnqVOUuQrsuRe6qLlxxRvTo3FpMb02Ss2AZcV5IJq8lB/SydjTFCY8sx9JyprnWirtX/T8MnAleAVcj2DCZf4yNVqHpwCQ/Do8yi
# DATA kgFIYg9ftfc4YkemjhuDXUPLFGMQsT3kcN2Kp+uSze/H2z5JKNPaGAxDrnM0b9AJfxceFM+y7bUqINOg8nqBQkNl0S6KEha2xlxy
# DATA LCUXdqkLjw3ZRgnK6QSIDJ2GP+kJRiYop1k3DOgMs1ZmTDWm2mlTTmUD9TmD5Ii9vvOQNVEGe/4FzrJRxxmozkDdxkB15uiLY46u
# DATA NDNvuLCyvcC/iDAb5OxUaTH097TPAxJsFWWhZo+wXo9CYd1U+eVnS030NKCDtZVDcHO8Rebuq9RBz7dUfRwtt8mrWZ7b5KWOmoUD
# DATA /rasvSweE5PW30nglpI3Ho06OjpKfenuTxZOmbEHn2yeFULe1rP8hdM1BwHTG2m0Vvbrymbsa+Vpzh9tjLHBtly8WVllWh6YeR2z
# DATA sWVLGgYnDfawR/V0wWC+8gZm3hy1HHxz+Ir5uvD6LEbNX9TblkqxQOw6lfAxUi8uUEQmEZkuYZusbgX4mGvvOP0qTUETgPvVu4+G
# DATA Avym3DQ0ZG5urOUbKiLyQX7WwjLgoL6Po2Q8oBb6Aa97IC+y+QermSniosgk53TC84bjNETF1aA3Yy3OI6U5yqr0dHTV5M8Y+5g9
# DATA 6PJUzDSZYWAnhMw4GUuCWYrqqlRpr4nYgwkZkZ3p+ojd5/UGL4XFf6Sjpy7KTJotcC9EVeI8Qk4eTlg1Ozkc0ZSNfoqHkEPXlXVp
# DATA bO7LZG8xNi+gSLHjJjsr/qxW/HyVc35m52c+twG/crpweX5mwxOf53EYrNqNxHxdBX9Zr/zSD288Hcu+HV4FJ1MmSmap9rWewjPO
# DATA gjH9nnXJAHybpwGY/Y2Bxsbo/4C7QUQsDzDWN2SMZTNNmOcKq1V2/KYc96sZxGodXqZ5/HH1vSh1NtvYb7+GUbyYMl5LN6nDN0ZM
# DATA KMN856349VMR01Yw+TzQF008a6cVS7AFZ5pX/RX0j6IqF7AnhNorZcL6SJvHLey0vpLxpk+LbnXT2PJGjqwDG1LHQH3HXByxO8dG
# DATA jU+7ec64fDexu+elZDHpZRo7qhswqd/QqGTuICYRr1loz/SzC6g2awXSAQ/C2YjmQ1gQSKd5RrVJfxdwGja7eI3AogyhZ5+AzAyE
# DATA tPQyJe8eLh/EZO/Yi2RsCUVPO2o1w5P1CHXUoaeomdjgEQrA5ijFhjWedfCMTYwoXqtQhtIkjBW9CSzpcCw99Vx5Zg4U1Ttmm0hy
# DATA GWu5RwySZ5GLnBW75NEcjmkJh4lX2OZBTMy06iaR4KPUzM8DJ+oQlYwyg5GhnanC+5hR6HRO9vM2a7KA2bM07sDLEycWMvv4v518
# DATA efyHk38E1fr4Tye/Of7u+KuT33pgZ9MP/3r8zclvF+nZ/3T8/fGf6b6/P/7u5Ld09/Ef6OF/o3t/dfKbgkefvqcnf3/8/cmvQdFG
# DATA 0ELS/hX9/c3xN8zR/oIe+Re6BSTtP3p0F3jdv6Fgv6Fgv8LTx7+jaP2Rn6Qgfkd/fwcs98kXjq598yeE1Iklw6gIspwgsjR3ivuq
# DATA DjVTgPAGvAzMq+UP1AgRapu2IEgwdk6RGTceRIoXpmhX1PtNNNSe2WCZ0bqWov0QD1EfFDl0dm6+l3UPVw3Ptkrk8ojZqlal1kyP
# DATA L3DFTOfvbkdh1l2/Tl+4MrYjGusvEpVN4TK7OtYjmdpasTCpe0FZ2RsU2oWTsu/3E+jUh4CY05g60vYrZTC7nRRRknsTKreFPeDi
# DATA 8yWLhTqpg2hwB3Ht8zYpsu9S20sVptIb6s0p29S/1RZM1pqui319auQd9toN6+cc1jXeervR/MXw3F7hSH6RA/lG4/hWw/iVjOJS
# DATA E03Ss92+19pULgNQbdIo20NXJY87b+Xx4XIuyE5KSsM+S2WE076koYeNkH1ZspXVZ5qeh0KmnfSPpv1hVmDWXshQ54ZCFmMo3oRI
# DATA /X7imegKeFczlzk2o8STVrMczlvy7vGPLNCdCpmYFZ1lCUv1qggonSZjsrb6ioI7DdvIMDlgJ9ZDlioDyKb86sSp6FPoLO3AGeH4
# DATA 0o4v7fjSl8iX3mhI2Wi+sqHhezW2+1lM9wuw3B1I2oGkHUjagaQdSNqBpB1I2oGkHUjagaQdSNqBpB1I2oGkHUjagaQdSNqBpB1I
# DATA 2oGkHUjagaQdSNqBpB1I2oGkHUjagaRvDEi6VqmGQXBGkHSv2iv3gmcIJG1WnDeiR9v5ARdrEPTr5cpBtVp+m77/Yj4fo6C1BG/V
# DATA 9PxmrR/U6gdN4K2a+cc6frfR9ecfG/q1wKvQo9Vy0W94lSp98KrNYq3mVen/9Fuj2PRqVQ/wLL9YbfK1Cm4PvGrLq/q4G5fLXsur
# DATA NYsV334r74TMs62q3SCsl5exrZbUjQDxaRz4lXlAW7ve9tudZaHUFmB8NiWtmkcGS7gWwKueVd9qnmQehUGjvRDDSqV+/hhW/GoW
# DATA w6B6wTFstS4ghs16FsNG/WJjWG1Uzh/DKjeJSyrlGjWSc8ewVq1cXikHfvP8MQzKweWVctDyLyCGjeYFl/I2ID0ZhDRIT8YzC6TX
# DATA qgV+tZUH6c1j8/hKOA/S63VbUZCB9OphEDWaBqTXabS7NEc3IL0WWcfV5qWD9Hj7Z3GddV+qzvHpPrceWmTR5VxCfjM/69GZwDYW
# DATA XLaU99j0uFOsdKP93VzIc4S+tyIa1+OwIHGfd35X2fUtS94M55tfv1ch82Rt0zW1kjbf2Z9btZKOYDy98ShnuRvHAo4YaF84NoYV
# DATA t1wCqi1zQLMfzgpPecEW8XyqNuVLA4VheSUaWF5Zvh1q4RUlxJpsVmuWTyaqbgx2CZNVHHRaq6F7WQkX7DJZM4tYrG0quVY1Us7u
# DATA 9YXDUwHU+pXTqKygtpuPOgiggwA6CKCDADoIoIMAOgiggwA6CKCDADoIoIMAvmAQQNQFNVHcY+u0EOLQZwESvpMCy7CV70h+8Omw
# DATA Paktcfd/2sOPRdSWOxyIiEfsqeFNfaW4/bxcqBRqhTr1kXFvvodUt+3u6sfN3Xf4daYi7owKMfhvI93t7aknrF5v985obS4BIKdH
# DATA rCx+6j0ySj7du/tUv0F6Mrqi7Nynqjuj/0Cvs+cYYxwd29n9LJeTd/gQsLYVOUN351I12rtLCeLjlzBGed6O5sfn4JCEkpz8VJg/
# DATA Cpp7JQXB22VzLj8N/fCWOu+HjiKrlXs06rKErJwypvooDLyHcugYSRhTB8uYO5OwKVu8QO79hXr7rlj+y8vmlJRMk/39QS4lhZja
# DATA OWqRJIkD/Tm+f2SKQAEVkz2uldr2TzvQeURydwv7uZ/eokkEVeyEhqyIMmbUOZJC49fQ28qv+c3yK9Vq+c5+aZ/uhbH4M9xwj436
# DATA HZxaKKgAZRs6Lu/qu6On42QEwbZw8DAcjh8n+WfL/uKzL5fKdUSIEjKiItrZR2D6i9wNJb14xCubuJM9UDvyKRnvLAuxQcUkBfhA
# DATA MpMFEwF33MGHl31mNiY9r8lFyonXv/yweYfr4p41kUFJF6plrMAJABJulITr2udqTsLK+BrBqKvDZ1ndv6Oqxue6DfAUeIrtRlyE
# DATA 9+7vHcYjmliV+FQ518un01/+Ul08jNpP4qn9k/QW93enfRqnvTcmE67dciTdGqeRPs4iqQe//CXmg/fuU4TCwzCm2R9nH/rpIcbJ
# DATA JZV5y1aUjK1GJP2jNJQ7n/Ns384TKSOJc968WDy+LqJHosAD6UM5xd2OvIimabptUr9jprJLujo+HxcPaFqX6/RQZOYxGfJ2rVhS
# DATA oKoUlgSJNX56xARlPcdZ+5q0eglGfGrmUK3TsnFaNsu0bPIHrZ2ojRO12VTUZqUA+WWJ3byBdRceXaE2MYps2RYtfHN9AmpXoTIu
# DATA pgBdfowP3g6KI709jEezaXSajrV+1nRO5oKRXFaq4fOS0LI3RGlCV9ZJWOtjvhRtPq4LxfgjdFmc3wkLZ1Dp8AJaX1aauDgpALk/
# DATA nzFmPcnKCfMjm6W8ZC15w1OgMt+ZzwjtwcmywtyaJZ0f9OfUrde/y9/8XX4+m/FgZat3VTZ/VyX3Ln6wutW7qpu/q5p7Fz9Y2+pd
# DATA tc3fVVuQWr8bbPWuYPN3Bbl38YP1rd5V3/xd9dy7+MHGVu9qbP6uxoL++92meZfWVzFteKW6uj19fQ7E1PVQIUgXrURkjTbU9z0R
# DATA tBKOztBUTjowGSExewA2mSfpQ0gtTXJdnoTgF7xqwQt4OGqAohWNWEjVww4CDlqAwkNDArMiRgPVcv+ph/6VYQaW7JfxtmeqUjRM
# DATA Yd6gFcEwCCJMsRq31wPbQMr82RcTctBWN3VaP3VyM6Xnc6a0LYj12mVBeXNXts/rMhCelvzmBXM7bfHSpbDOlThZ1hDkk4empQoX
# DATA BTLja7CyN0Ac9RkRC9xQ3tzLdg5q40q8lnq+LCd2KHdoMg0VTagkGUPrnlJoDScscgXHKBlDeJrMKrKvmH/Kay8i1jqWaTxv7YIO
# DATA I+bpvKupgAdUQWXKjTyhp0KKB/SOA+xEFCrQPthkLD9JL2dGDnT5tBj69rkIs481I+e0Y69SMv16LKVctXTGkjOWlhlLua7KuZlf
# DATA eDfzSiPr+jXVdc2n6hyyrPQRPAAjuo83I2Ua6+MJmiZkgOca2f6M5sfsap5ESgN7Qd6bmotRALeUwRM1xec6NOdYzlkNiyLq5j4a
# DATA V3Uz5hGJStfoK2PYTHo9LzxI4i6vfo6SOGWX+ERrakt3kIHHs4RpRbeS94iGaK9HoYmIesrrpHKUGIPvQOKS8v5FBHJktMCpZ5m1
# DATA U2r0s6kYbiwjB+Z3VxPhEOOS957S2faGcWeSjPvsgFH4uCjssFsez1MOQLca3ddyT3zm7gnZ1hgpNXidKY+iqZgRaSb9PEiwkWUK
# DATA mq9swBuHDDW0uj0N0Ct595CZFHQ8HivwNoJgl9wdDwvbuMro7VDussvcwxkJ9MUj5I5Gv0u6OVXeIb2NV8bXJO/9EHaNcIv3E6M6
# DATA j6tsblFJwCyWAtbYeSp1qeTTZJhMJsmh0veW6s+r5LpouOp7kokj7OtMZh1owDAGXXxX2SHeLG3CcDfQdCoqDHyKsrwuPW+yPD97
# DATA xrDAswDIGZBFx1OQCNaiWKBKET7BIDXlIaxPJoNtWFKbxKSBTb1UTEO6vYcT6mgKZhyU6gAcomAC8KInEcPnUfMoG4dSSEyeJsty
# DATA H1V5ABI9RWY2wsCMNaVknM4nUuyp00hBr0s955UrxEdyVHJhNu8RRrR5sMltpLV63aJ2HGOYW+lVXudEzi+UmFJYk3mZX5lfec7X
# DATA +vJa+kWalWl8F/saXi6RRpOxsIRZwI3oYt/GCyYPuWRNZZ2i07E6YbSUi30rL51g3/fqhpl/4e3Z4Jy++Od39pMhLult3SSZpDbf
# DATA 8p+Pvz/5WwApT/6RuZO/YsLlFye/Pf7vIEoef3P89SLg8p+ZYAk85Rfe8bf4h2GW3x5/c/K3HqMvvzj5e/rzpRAuVcD0IsZafkeB
# DATA f338Z02vZDAm3fYtKJdfn/wD/fZHh7C8+fO2RzLTmiQwktgUxqJRMtvvT5mRIzLTangdxFOoa8gpYjMRm4207UKmFEa9kOGtMuCz
# DATA BZPKzA0YFJiFIZ9BXcuvfMQ7LqgvjAfeJ2QxshHlSJbZHE73AleNsVxaMJcHtOR6mVrzR11NBXmUvxmV1dz6QNVcDG8XSbMkY5WF
# DATA FNQapuw1oSYxdiTLDUrrwkGW99TWqgE1j6PiYTh4kpGayKwGbwf4H5Us2LqdEMeNaJSdQJ5N4XXCLkYIA40aRREZ+ViAp3p5xHMD
# DATA RUHC+fnxAsnylJq32ixZ1pyui2h5SiIcz9KN8ecZ4zXM8qxD+wvhmr2yYf1yRvWNBvVtxvQrGNKlXi7JATOgX2P7uQzC5ZKkejQP
# DATA pU/MngvVMqkkF7Es8DpniGyPOxhnkWJO7rIo88Zn9fAkEVCg9E1trJtzfEOO2yiH2tsEbplzdCNKKhlG+5Pd3djq5x3SHBtrwKJ8
# DATA kAoV0PtpmplQMvKT5YZd3j2KWQxDQNCE8YjXlgztEtZOLC9QnmEUGi9k3bPQkMq32o1ojBzGZDYc9iOOReixacIb7HqRo1062qWj
# DATA XV4i7XKTIWajKc1GNvFVm/dnse7Pbdw75KVDXjrkpUNeOuSlQ1465KVDXjrkpUNeOuSlQ1465KVDXjrkpUNeOuSlQ1465KVDXjrk
# DATA pUNeOuSlQ1465KVDXjrkpUNe3hjkZaVWC4P6WZGXzajV7j1DyMslK8/bwi9rFa9Wr3uUb55fLQ/8cuD5jfK7tUbTazQHlWbFqzbn
# DATA uJZ0b3sRhzn0W1WvQhkd+MUm/d3yWvViLSj6frFC4Qe/eK/mU9jNYFCvFv1yw2s2PL/SKAZ0S61Ypde3ipWgWG3MlUkQNdrdRT5g
# DATA laLd+NQPysWg7FWavlee1qpNr3zQaL5dq+bDqHea3UZlMYxmzQtq5U+LlXKj2KRIVWpFn/KCYhQgpsVm4xSyponcAkfPb8rrOvEE
# DATA s6UOF3+dI+F1uGh9qbkTARXm4tsNmrVa7Qy0PK6/mpYnTcGi5bXrQVT1N6Dl1btRjpYXNbpBq53R8oJeHba1oeVV27VmJaPlNRs1
# DATA 348unZbH1b643jBg7/6cb5qKCmcvP7cC0LZBjp0miV7Eual8XfT/4Q+18DunrSEsN3ZWwd+sWJ5O4bMhe/LgdpC92iJkLwtmC8ie
# DATA dkCuzCM7p1WGKoydqn+2x6jCdhobA2YQW7GNQI/daoGrvJp9l+Vrwc6qNebEKTlhiHYOPufgcw4+5+BzDj7n4HMOPufgcw4+5+Bz
# DATA Dj7n4HMvEHyO04bTCEVt81AaX1s3oDGCSHKI5YaW9qeeoY+hNxjs3d0ZLPCdVIp3dUf2GgXz9COZ1vzcw4fdlwf5SsY1f7f0SRKP
# DATA KIAP6T/woe4Y8/LDW/rYeRaX0vQp8vXDWz9eOJGuAngZnzUp6r7ZoaBD1eAnzVZyCuHuYPWag9XuQPULcqB6W73w6z1ozX7JzJW2
# DATA iCMa5LQw95Oki7PFHvsJzTFbJkkgkDU629d9PvtZOKPIf1+wVvuyg+QXrdq+/Fz+Uv32DY7JZ35aox8eiUAdSlvLTqrKYTRmHkcU
# DATA hTQZRhCC4aO1UtX4BLxyvzGRRXQD8+fLs5PjBcggk62ZNXaeM0LPFB7gpNeDY1ofaBbdQwQuVY1fMX/4fBsR8YVqIgdyw8w6uR6x
# DATA mus4zWqedwaVM6iWqNFlFcoJ1jjBmrPaUSvttcsRsuE+XTcDsqREu4I1MPrJNNmfhOO+JSp+bbppFwCwpHH5x0qGxhq9ttQsFmMA
# DATA gVygYLEa+/VgPgzHnDnWmL9M+fZCVIs/YHlv6RupNkIhBT3fJQgXvwlbnV808qKnlI9eOrpw+WAWLX5nlM4G4VTUy49U8g6R0DF1
# DATA 4j2P+rvB4DJki2esqTTV3JkZa4DPtYaLfW8gytOQ+O56IkKvxzka/i72XUx/fBBNUpZiwkoV8+1FFobZRsUwJgN+NqYGGV2wGnUj
# DATA 60TnLGgqzhA8WGGAiMF9wRLRc6zJbFomQeYdk/SQ1gryhkfG/JDexuAoMwCkrahuloMyRXlMDuz6o5rQUaY+JQOanDhKV0hLdQBY
# DATA 1LpSli4VVIFYXMp7BIHvaOQxeGXUoYLS8lM9RT2gvC8YhaxE9c5a0hQLT0daK4lnRJNZuw2RfC4XZhKjmiQDxhfLOCAaR5MZhLw8
# DATA nWlGx0u5NyN5gVnsDpVu6maox+dn+mEZFG4C4iYgCxOQvIXppiBuCpKfgqycWFy3lqbidTDToh+OGTYcYoZhi2OnkdLd01KQc2KR
# DATA jNrR6pAKfRTJZMbSeZzaApAYKweH4CfNBBcyL/EoLXZGTZn6LiqFg2iJ0uOmapuc2vHdN3lpM4t3+yibHTF3uT2LB12jxaciw47G
# DATA RbexOjxqAeg1eltW+xlYhU/KwlIWkP4xg2ebK6wi0GdWDPdssjgru1do6LaSkoeAq/eaLQSwStXnV2VjhHq5dYfpWe2nXk24h80M
# DATA P6zBY4ylZqPuY9syUY7c+dtpgqoOM7zFn1bf2RnEwzZHFB9W30cdc4JNWXTnG/Ixu/e2pO3uHKZc25qyGm+bmhhR1hiaudLFZmBp
# DATA 9uqMdGY5h5OumZ7y5geZqKp8zOfDHJiLd1Kb7kB2FsjEdsa317wnQ5OM+XibTIVyZPXuw5hZTd2IYULUWqviJRgm6XRwpOCX+AlW
# DATA opFi57Ua4XXFo6kMgZHIYWKXZNpPlJ5oKNBzLR7LQPGRkZqllsvTYu3eVlKYHiwzZR2qg1pXm4H1LTLwA5oTD9h3H086NF3MshBz
# DATA VOoYgOKyOzo1y4GnhLqFT9QWHerJ7vMqAdvGvLcSZvswaeMR6v0iqdNUFE9SWTRTFDAui4vILquVbJlfrbX5ZZqcZNhPIPlJ7WI/
# DATA MlkFbwLfk88jg+CSjCx5H9CYWfBYJS8mI+xI+Z8URIy6c6HEyW4VcYdpzjwNG4xxi7oXkVWm49kyoxprM0r1YpJNb8OPI+Z8PLJq
# DATA Fb+aKsQhxTJlR0w4GajVU+2bgRMB2+BCaNXKShdPs/EzvH/7R5m/MMISIPbkCzkXwDHu87gdQlKX0RV807W2yWCLNvkuQHTo06jd
# DATA FSnRRYFcmdpmX6bmJtQ6lZHWylsUpkdY3NNEOHqEbH6RHub8FFskBcbLmpFfZwXzK5vXsHcTKmIaIwfREbsJsjo2oF8yC0d5d8Xh
# DATA R7NbaoLsicuMNWQI9fDssNKLqGpRVKwtqAPjRE6i6ihZK+KCAo1wEneW5lt+IJa9dfZAbK5INtx9P9G74LTyNJtgancanCKqJBUl
# DATA Wud36TSG2PPigMhYYuNoCjSvjRL7vwQk5h3/4fgrj7FeoH/9+eS/HH91/OfjbxYxYv/P8dfH3xaP/wQA2MmvASD7N+DCTn5F1//1
# DATA +Dv6+3f09/fHvz/+3jv5UkJH0N8AOvbV8Z9OfnP87cmX9O9v8SawyOjNFMZXFMJXGkz25+OvHE3sGaBAj2TlB/t4OkqlPqNAj6Nk
# DATA zPxGBqzz0E5tTwzEbgLlc/Y2YqCxXNJKDJfvQh+dCavzG6gHiUVCnp3Ha6lib8FcYnb76MjhxGwfiuoIrpomli+Qy8WIxSNrDfcN
# DATA XUv1L4sssdEUhwBNH4uvMtJFk4vkiYVTQRT0w5SGU1iwZOkmvZ7DiW1aahfOFLsfDjpYdYxkAewoA1SHQ95pz0sgA14n8XqYSnjM
# DATA hWO5P7PKAZLucBjx5BdjCa8jxr+ImL7hdeNougQjdmqlW22d5NrS9THETk2B44i50f0iRnfNE9t6UH8hFkWuakC/4PF848WQrUbz
# DATA KxrMpUbaeZBtt7r+pnMZKDE7reIYVjs4+gk9h8WHfEKRAhNLXVhYJFqT9HfAYB+MU6EqcdKmYfpE7VVBBOIRTo7hGJ/Kks1QYgAY
# DATA yVB9AF6XgjV1M7KTVBsZ1jvaJgB8KsFGO9gEWNuKyUBYYhfMoLsQT5fZA8oaYPAR7ACsXqVPKDATjxjOca5NVL8G2KWNPWSz6SSW
# DATA MktGnWgySh1HzHHEHEfskjliG400G57A2NA4vjIj/2y+xwsw8R1NzNHEHE3M0cQcTczRxBxNzNHEHE3M0cQcTczRxBxNzNHEHE3M
# DATA 0cQcTczRxBxNzNHEHE3M0cQcTczRxBxNzNHEHE3M0cRuDk2sE1QWSVeb0sR6vVrUfIZoYvay87YYMT+oetVW49NitVz0KX8a1aIf
# DATA 1AfFGrBa/qe+Xy0Gnl+reH654jUqxYaHu3CH3wQGLJ913V6r1egtEMYA+KqVW16F3lFreLVWsUUXKl6zjiADLwDGy/MRdguvq7by
# DATA wQb1ZrfZWwLmqpYtMFelFRgwl1/O14d2rVGLlgQQ1KwAqhbZq7lYJWrLyGCVxrbPW/lSrTa8KuVDJfCaRfrL94eVmk955CFzy5zF
# DATA qxNilyLdWQuCftBozpHOzAMLpLP6GThl3DIMp4wbmcUpo3rUaIQbcMrCXjXHKetVuo1O3eKUteq9RsYp6zY7tXYt45RVmvVqvXHp
# DATA nLJxND2VUobxRd+3AebLcpRV2U1WavLyGIa03UUSmAlZY85yM91a8EMvoD+VgJ2OOTSX5KiEoCK8mVNNpco41ipmujv39kqNfYHs
# DATA xpuzbcTztAbhpdNVyMVvzRCeu027wByyyyG7HLLLIbscssshuxyyyyG7HLLLIbscssshu14wZJeyOCwOVzc8SvfeC6f9Um+Q0MQG
# DATA Zt+Ht3AYi1L/I5g0t9U1Ph+Fi/KVplkwVKnVsPX54a17Y5rgPYWLMhocUW68jKBfplzpzUQujI+H9SydK3XWileRQMoCUksf5grV
# DATA 4SxokCFIOXYT8iFtHFAxZ7BE789Rttyx422PHbvjxs/rceOz4LVuwDFkdt9pf9d6ypYIWJl4Lz2qvISvdVMOLz9TZ/guA7iVP259
# DATA waStucpwVsSW5UjNDpGrnM6wIJBnFAF5pbrC2dWv3n2TJ/isK6d16Lj6QCh0pPTm5CCsqT6HIT3RTg5x2jnanw0g36dl54aQE016
# DATA UMPvziZcQcPJUEvfqzPx/G4dgXtkW8dk/PK2WR0FTQmj7OlhkbTNWpxT+Ik83pwilgmWWgecNujZcVvAicp2hBd3ySabTdpGePIF
# DATA OeppheHsKmdXrRFrsyuX03Vxui7bGlRrcFuXo/fyN6PkEN2/KA60w33RWIPkhhrY/KuXE7sAuhavQKgdIPpaThueJ/p09acj6C1E
# DATA SobFuMW8nSf7u3MkoBGvA2WgHRWE6ab09xwOiRJNXTL0ZIYxy9uWS+izqWeRLTliHGEvZ/bjCjl78UMA6GMLtoyxxZUG+51T46uf
# DATA z/pVfSGDcDXLy+Jsxxjbdewor4kwe0qY0gR3daZjg4w6Ja7qURNV/T2HC1sbT39NLOcISmp9Ca1VOV1EjZyrukVJQqW6+6rsNVXx
# DATA VGuMtpZvdkl6l/hAUkDjr2K23pYgzkeBsphNVvu2hY+UPr1CvIRo9kYf8A24nuwGzA2atVKip7GouPBwhx5Hu6A+nVEvBK3ydLa/
# DATA H7EHGsAIXplQHUQyAcYCUCVWlcYozIGOAKgYaBqXMNDYN67aHQRUyJSfsT+eigZ6MFAIDvcNIxYKVDBOUxnJu3GPpVOmoj/Eys6e
# DATA 2sobmfiIHD2kiTgaS9SJMkkillWGpxGR8cIx1TkMcJuynZ4TYzc3gjlz15m7K83dBdPGWbzO4l1twt4QhcP7rL4HzeIeBpl4xDJm
# DATA y/lOmi+bSQFOomHMiI7CKtW9N4UpuDDcsLDZ/izuAmeYDYwUGrXX7gwAQh7e5k3gPDRhQeDQ3EfjumGaat8TD/U/ZU4AxrNJQkNH
# DATA ONVjLtvhQ2rgM5hQyg4I9yeRxlcuDplK/5BC6tJQbZIDV9XCwMnSgBCXYc9RxJpwXjhFhaYI37Gp7ZoMGT3l7VF4RwyoAeX6ihmB
# DATA SLwlB7y/STE4NT93rBle2MgpoJCn0aQTY79jDoIqGc4Fw6J9llCh8pKVvLfA2eJulL1pDO3qw+biuxhgAmIl3HXvRlPuZzkZMG3C
# DATA 6Zy/DQfXTGQ9PtwA9sm6NN7TcpSmv9eJ/ACzNs3eUX0/VCYLormnwUR4BOuPVNCDtMB0jNRQO7XRJWbS+wgMPeURTDC10ZJHlgkP
# DATA SW1Y2lE37oRSggqfiaxcqOkW5ix6SmPe4GhdKt/nI8XG/GJ8iU7nPd7pqQ6JzCYFeJJZYXyoi5+nj4qUEwN+oszXEZT4lPinxUjj
# DATA JOWVKkveoyh6wpQQuGWZ54G85FtVtdCKlTm+DPtPhRsCtUU4iLWjOEx5Uhvuj5I0ThfIHGyInabz/TihjonzM+uCuNVsTYpmn7Ye
# DATA gy6EE225uVVjgHubndiXQIZ+D9VX74Oh5hqi6or+u56mXAIl+n7OWY42S+UtdNlLIEW/G095VjahbgtCkAKFVMwa7jlFYPISYNEP
# DATA BvJOdJCc2qxx8TSrewmg6HvUAekWj16qa/R1uUjhLZp0L5id/LzP3ywuDj01TW0szn8FBOf4u+OvTn59/N3JPx5/7Z18AUQNff2a
# DATA Ln9z8ttFMs4/M+rmXxhqk7/7+I9MyfHop18d/+7465N/UKH8z+Di0LXvT/4WT9Crfku//Jle+Efv5O9ypB0LpuPQOM8AWZjBbEa7
# DATA VhhZ8PwC6VGQbajCBe5xt3UIKPehsqj2I1YMfgKHs+CEp5qVyJBRHkTBENwfrCfgvBuFPX6Lw9/k5pjc3q+afmMVxuWhbyRpWbfI
# DATA dafH87D5WzFymBt5qjfpH037w4vE3fAmW5r29FHjuzwjAHKPt2Lidoe9ObXELpx3g0lu0sYck+uZ9lhjp4iaDnP/MggnQ7U0lU0+
# DATA 41Rc0Qt7qEU/nW1bmUtQaVEvhmkdmS5wcC/gb9bXv9XGR9aOrgt7sz7mjnjjBu0tBm0NttlurH4xfMFXM05f5DC90Si9+SB9+WO0
# DATA VD+TaDMgX11buAxSjUmPEJLT+YTo/RfZJga2J/rJUMNgrDKRmS4NaBjswi4nlCnohkiRKsZyJ5lNhE2Rja864XKUnV6CvOLgN+PW
# DATA qCl+bgwOjXNdj95m3E7pxu5sEOktkbyEBa+il46jThylBRP/jF2sHK2DWFyvEXW2YS+aHuVcgSodjNNlTDSjgDuSqHyCHKDGAWoc
# DATA oObiATWnDxwbzTk2sV+vxv4+i/l9XuvbwWgcjMbBaByMxsFoHIzGwWgcjMbBaByMxsFoHIzGwWgcjMbBaByMxsFoHIzGwWgcjMbB
# DATA aByMxsFoHIzGwWgcjMbBaByM5ubAaKq1qNo9K4zG7wXPFIzGLDdvS6KpVppetVbuM36mUvP8WvXtalDJZ0en1ywHi/yTGiWgWmv8
# DATA zK9U5/kntaBTay7jn3Ap5YOptlpepVb5j36r4lUqZfrT8Fr+p37Q9Jqe36h4fuDTu6pepVX9tOLXi36VyhDEnFrRr9MtRfpGN9Xo
# DATA Jp8eqP3HSoserXhVCqHa/NSHF7nm1eieaj2XrlrUbNXLi4AYiVCRTPii7zeHfo3yBS+ql4HnmUtrp9VthZ1laVXoGSrFmMwPxa6p
# DATA lYOMXVNrla0KXJMvR0tqc7cT1Tu9M7BjuCIbdgy3CYsdU6s0wqB6Kjum3ev26jl2DMWn2Wlb7JhqvcUBCTuGOolWGFnsmCBoV2uX
# DATA zo4ZUCs4FR4Dp9Hn2a2G8mJxXFTqFh177Nyr0L/NH9rmdoPNhyzI05E0Nm+GN9vJ3uJlsTCuq9KS9VOysDwsVXp1+ZMLzVMWjQHK
# DATA 8Chqev8cuUaKeC7FFCYsIy+QP8Y1Ksluwriy/Tm+tcajgmhQhvn0R/2rLUy2XnlAXEmr2aAs81mXn2MvzYiVATmojYPaOKiNg9o4
# DATA qI2D2jiojYPaOKiNg9o4qI2D2rxgUBttEGppn1u7r60bzRh+o3t9PnWhHiugD1zatXoqZVal2rsb695rj03i3Tto5x/eup+peeGw
# DATA iiXnMqIcVpoumL7mmTXm5IM7N+zODVsnX9zpYXd6+LTTwyu1Ji/lVPHrqLlQmssCNyeLr1V/4gL00qE1hzcfRtETPuEobfaMWnPZ
# DATA 2HJxanNRNFCq3G1ZJaEM0eqDytF9CbJz+ryxAreNqVS7E2jPeTRHigZHl6A5984Ih5qn0sOmSikb9nIvE6i+BPG5x+z6UmkkE0T1
# DATA 5lQnaOwoQv26ewm6cw/lKDF8gGTKqSQbuMCllCtrz72Ps9ahEaBDy5MRDiYLmZfYCzWbRBesPqc8MEY6PtNkzCkDZIdbdULMqVnK
# DATA MHQB01wPYknUZ6LwIgEPCdW5w/rcG5Uydc3u5EhndIZqCAeH4BYOI5aQxy1YqCJDYzAoee/GPdMcCsA9DBbbolJRHSEqE69PP04i
# DATA LFgNjuRJ7l4Ow1Sio4lCSq2W66CovKOxwZsr2tU0qcAS+4EKgFoHRVPqSx++wYk6EQ+dTHq0R0PKKskAnSv6uD91kyOcfOdtBjSe
# DATA sBQAjdTzEj9zI9XDCMcB1SlumbTKHTLunC4b/4yfPHbISWe/Z/a7s9ifO4t9W6TkNeoA8WK+WYhez5F8M2b5cwVHgej5yOO9vGsg
# DATA klcsH3Tj5TQugw+ZiRxdNBzSloM6KxnS2qSgp00PcazKVAeZ+LFwihKeqswVJHY1SCmq3Y0gNr4+kYdBA8AWOg1tvOcNZsN4lMxo
# DATA imhsohFV8gQiNuNoMIC0O8bQvlJcJ/trVPJ+0ha5fTJMsOkaWkp9MkkV5oB5NvrtdjTegoHGd3FidCzeh11EQVDsqPJSrbHMLjb5
# DATA +PxIxNsQjlJoqYcpS6hLC9Eaz0NIWE/WvZ/d0F7u3W9JC0rJvEx5KbrkvZekU23/ibgQs390rO8gg6R9gb0E5Rvqr2EbQNieuhGq
# DATA 6iwbMh+T510kxuoZnK3mbDV7ZHDO1hfX2bqaOXmdEo7v8WKlrs9KgI2PXltQSkjrMRzhANpt0n4y502B3QgMmGQnmnYclrwHmRgg
# DATA TuGISptB+3AZstMgtPQD2afJvoNe3PFSmu53jGelzVvJMs1A0VzcUAOSUyyOj6zxy1ofYjIKJxPNE+LDJXgPvD5LjER1xnGRdqnW
# DATA uVFJ+ZPykylPlv4xAyKaK5zjwI5EHI48rdxPyWBgpWApAdIsnnM1kc+vypYA9XLrDtNR2k+9mnCHmbnvsPqMEXMw0EujMfyhibLm
# DATA 5m8nu4FbVXK4+p59NnsYmcWfVt/ZZjuNNbInYqXoO29LqrJ8kPFYewtlBdr282FoWOMqXGszWp7PcNI1Tnhe8Bd3vMpBKwfmQFK8
# DATA M9i0fllK5yo0mXFO3DMJmI+x5OWYDbb7EHGMJxAyRb3PzFbYa0WlyVkQidEiZmZag5SGsWHSjdiPP4U9C8NPW3CCUrKdiXBAGqnO
# DATA iIWGtJE99X5BA27J9q9u6Ev1zDY5tjTySTFZoyXMAHjFcjc3InrGcrrO27JbFU9W+bYsoUerS0hXYymkR2P2weZLiJoxdyTicQf2
# DATA BVqZfbJ/xA0aelLXldVvsQPNGgiel1UQkVpNoD6KKQdKFzsYlZVy/rKxU3DzC+bBpgXzIJwMWFQ2HAx1wTxKegxjHdGoxpqph5jk
# DATA 0Qi6n5+blbx7B0mMmTHlvXHrF2zXN5fKmPoXTM66apaI6eG5y8OO+JWVR9b3blkef726PHQvLuXx12SwLHRks05nNmA1WSwCqpOE
# DATA qnHoyapi6VEvxSsJOI9NQ0bJe5ta11GBipDMkCQeiMrxkHuxZDgU+WcyLobCEqOfYuSgWS8+f0FlKbr5xfRw02J6OGu35/uz11nE
# DATA WvVm0eiT5CjrwbQYV8n7IKbpbndGHf2+LEUZ+WS9KpRZeGBqU151wpnQ8c5dFna0b34n9uamndjr8aTLOwZGcABR4xhZjacvitf9
# DATA 2TDuFrFQyBLjqjx41EnZsIe00BSW+Qeh5lJn6/w2bw8lbHo7ComMJ7VtAlrIcA+du5wWE3Sm0srbf7KN0bb/zBXJ+7vvJ3rDodbg
# DATA FpNfLG5e+meoZUgzFmSHLmW1cHo5TLRn2uOVsdDSfhLlUGj/x/G/nHx5/LuT34BVBowZff7V8dfH/3r8Hf39O8aj/dFj2Nk3x386
# DATA +c0iGO2/Mkbtq+M/0bO/9+gvDvD4mwKFePwH+sboM/rf98dfm5fYJDW66c/HX+OT4qj9K6hoeL+89/vjfzv5R0dFewag3GabA295
# DATA TaaHGrtqyNwQLxbyaoFnRrzNKoKJp1kAgIbCncAyMtQBCJwBHegYdANFdKV6PJnynjE815MlLOMUgKdjLTkNyvJoCmLnO3ya7evj
# DATA LuKq6WnzBXJ5CDUaLcJBsp8hvniHIb98nsN9uxdn3fSb8dTCd1wcQw2mtDq3gRqayAjO2eDwaaeX1oXz094TDLjXJuMCO7po3t+n
# DATA ccdMLwvayEoTHIZCRsKQRTLR3ak9rZjfKNL4U6ikRFnnxDpfBbKpZDlyErFnkQmz+pjAkIpI8BoYrKYLbLX19XK1ETPXyq4LsLY+
# DATA +g6w5sb/Cx7/NYTtDMP+C7G8dzVD/oWP+BsN+FuM95c/3EtFzCfdjPI3q/lcBrctn3AeJDlDDHTMpLp9hJAKcoZxMpNXSVynAnRK
# DATA hyEWvszSmyf9UjtK4dKKJlia5ETTQJ0dW1DR68Y9w3ajZB95imSyIbNtosw13laDIytkULBfIuo8wdik0GRcx4R7xaeGeSeQ0Obi
# DATA lPdQpVOhcfHSbJROxVRAvmSWwx1FMQM9azqjEIbhaNbD54ltJCjPK/wEbNNMjorJyCHbHLLNIdsuEdm2weiy0URnE5P4Cu36s5j1
# DATA 57XqHbjNgdscuM2B2xy4zYHbHLjNgdscuM2B2xy4zYHbHLjNgdscuM2B2xy4zYHbHLjNgdscuM2B2xy4zYHbHLjNgdscuM2B224M
# DATA uM0Pqp1q+azgtqBXj3rPELgtv+a8Lb2NbFWvWmt+Wg+K1brXrBb9amVA/1QqXjPw/DL9UvX8Cn2qFyvVQb3lBXWvVfYqjU+rNbrq
# DATA VQOvVnnb91ufFpvFasOr+MVgLkujVq/Sbc9Bz/xGrV6tLYOetRZLrlL2auWgHzQqB9X62/Q1/wITVp7CVqEUVOqB1/CLfnNYrDW8
# DATA WtNrlIt+g77UvFrdqzfpy8YR86sLMQt8QOIanxarVKhF5EX9PQoAsR1U6UKOFsc7OfMvi3qN+grMnarAnXjCJ+yeSqWvZOg3v8Eg
# DATA OVY1qOdbgAmWAoBh48nTZWStJw83m/lq3+vxd93/shwqi79Wm1RvKIwtsXHcjDQ2TlqkhY2LgmYtCPLYOLqpVqnnsHFzIDnBxrW6
# DATA rQwbV+vUg6CRYeO6nU67l2HjWt1qqxxdOjYO7e90bFxVGwViEuhnVvDjkMw5/2LwQ69Gf6r0px780A5ijhf3zpCmEtMCtgIjvt77
# DATA rNhBX+2Y29OkoFy+M+/ME3dPoXlwWOBVshUrYioagFeNP9t0qaBUs/LCq07ywXh6P0XOIDHzJeyq1i4+7eXMM+1UJlXojx9ok599
# DATA RfGULKxODmSnfdjUL1cW8HPl1Xw5k/sFOwfWmCKnJJCtBMeRcxw5x5FzHDnHkXMcOceRcxw5x5FzHDnHkXMcuReMI6csjnwHEI8o
# DATA /D3Yex/ekjZHCX9ZvkMRhrOBTcwPbz0OJ1Ch5Uc8uRnN62W+QNXiTWym2/F3X6bc6AxLH9J/o3vWKfE3fpo/hscPvxdO+yWeoe9w
# DATA OD/ySwFCyI73LTk0ninfQorLdPsaNZcdW3GHqN0h6k0OUdtHm9xZaneWeo1e8vWesZajwQV91nfJSeuH5lyg1JFCXlnNHOqVA6tK
# DATA kIXPEsOOPlQ6zHKSN2KV/ezw5Dg8wmRaDk9Ca2VknZzcWAP5TVE9bgsjqgsCFV4dmg4dHYHTPd5E97gTprNQyabh0+o70aVS1uLW
# DATA D+Tj6nupg+0mCWf0T+Tjs6CAnOXFliKI91eLIOpcFRFEMsomR13oEIWjgzDNFBBxcpKaFxTEOwm7TWbjMc49Y6MBDqN5E5GFTIHn
# DATA kMPs7AWjphaVPGrVMY4Oz+no8HjYnRwVvChMj7ihnF/3cC4NVyZRadW/i1MMNTVZ6VTDdpjMYEZmZdOZpX2quRGL5OIMuhyhDkWu
# DATA ms2czIiAVQm7RDAMKKg+uHfoIjJlaqXnwMfDZ6gf8Je2NfPkXOrUWQKegYL5YOOCeUhVvQi3yhE0wC3lUD7YXKASGUfcerjZ6AbC
# DATA IBkUHPVHaDhaNxTnCKFYBcXwaMy2ITLcUtMQwQGsbcn4Fg/6yYylR8+v75pLypWV0pk7t3c37dzei7FzBhoes4mljEwTFJrzYVfg
# DATA NBnrptOLJ0OIk87GniqYZMISbPyrqJccUqImSVu6u0mEr6wbNhv1yaiCuoEt43GeIsnF/MpKxBoktyySx6uLxAy3UiaPJ2E8EL2U
# DATA kMwaUyj0fQrjBPZbIjncpWkPjDxUTUPDnISqOSjNasCEtdJMpiSRib2JCMvgSNTezl0w+ejf/LbyaNO28oHMSWmCGo+pCpuCQe2G
# DATA 5UxTd9kiBMOah3GejkLVY5zyeI9pPni02JirkFmpaIYrkfApi1qjdOE5PXdRzMX4xdU6fh7kRPTjzrvlvFubeLfsKua8W867tbEX
# DATA a6UT7HK8Wyy8ZQB4obefJCKKp31bN1a/dp3vC0caPNsDtuDUEropNoyofcj6Ws7bpJZnGM00wv57nqiqhdKdznBXub10w5RJKUpR
# DATA QjXPm64su2JcPxXeXTtBz41ebBizgVThbdXDkLe86o280Zi3Xpf81Q4yXkFCLU9UuY6NalneT6ZuNDHTDy64pnxF6IXd033F873O
# DATA cLUfyy8F7ECgwOJoQneXgtz9C74sZWEZR6FsuqEg3tDyhXO9rGUmofwoCny4SKdKdl/Zpkt2SZp4LObZmMbDqWxIvy1BnNMAEiMF
# DATA g5HV3mw1y8cTcb8KMRb9wIJK9ID1GkfaS1uQGQPbcOwVCffDWHZdYUu8YKRo9lDyDOQuq6cljwutwIOfBWRh8cosSOhVpto6xutg
# DATA TY3jkWCsECZZxEaCEAuKrKCGQ2OQdGwfSfMUYb4QCpT2KmI62we/lncKZGuYato60hKUrFeZyU7O2EI98sx2Ab0nbsw2jMbLIquf
# DATA e8MzG2qc6elMz01MT2drPr+25krr8AaqVfOJDnO6YNEMG1hm6FswOzlWoJBPIlkmTLUVmj3Eskvc+d48deubL/nKf8s5nbuvUg86
# DATA 37D0sUCEa45wNeWEn3VmUS6EA/42L8I9f1xPmmknwWRB3nU06oj5bfSv7v5k4bQf7+CjQlwQN7ee4i+clg2ExbNjK9oem4ODH4ZH
# DATA PH2BnrMxzO7zkp1MjkZmURD+xH0KaXwky4sydwKNcBwe8Nyl5D3k5ayptqDUPco+Q62Ey1iccWzwzK91hVgPJytN0zo2qgTzlemN
# DATA p+MBQk3jp9i6LsuQUr2vHO5x5cZThimjCnUQDfZn1F3YsLJ/Pvny5NeMJQNB7Bv+/Cegyxgb9nsQxfDLyZeLlLL/1fz4q+Nvj78B
# DATA iuzf+MLvT748/hMuFbzjPxx/xSiyX+M7buDXnfw9/QGI7Hf0OoDMvqGfv2KU2bcUwHf47eQLCuZbwMpOvvAojK/owt/jItBojl32
# DATA TFiHSBtPveAPYblyXXtfAZE0nDzBKl84igpwe9CsdMJzx3Eo0x8MMjRDxVFpXkOCXoY3G3FgrE0+iwfMRqUWHfJuTppYhlOBpEbY
# DATA qk+d2VpqmcCkIxkoHbTMthWtDuOq0WVzpXJ55LJuLOcwU3Pnj9UVrqgL9DKMe+ZOqnRSEycXDC/jeX6c8gYENAfeGaaj6ghmm5Xa
# DATA hVPMdGfTi/m5cCBOpbTTj7oz2SYyEHY8JD8Y5My9mMdqr54fFIfxCLZ2OKDKjX0kd7Snl9EZYoVNIgpYQArxCF2wmIHKMpI2OTD4
# DATA 5k2r5moTJ9/Urgtftjbyjl7mLIALswA0t2z7gf+FcBBd5aB/0WP+RkP+liP+pQ/4Uh9zibfpZTei+VwGtyyXYi+SOXoqHimmcHtJ
# DATA L79vj7Nh2qdY7vO6CRpdjH2axjJixNEwHHPC5bXoo+TcANVOUJew1KKRSbJfk0dcqfeeEWdLN8SWcc6pSuFRdszwOhnwAQQRd9mh
# DATA NgyoCFLE0uviwA9e/mSUHMrpiK7aXAps1Djiou4nswnYX8ygitvxAFkF645BKzQeMW4KxoJoIDCey5whUCCnUbIcPuU4Zo5j5jhm
# DATA l8gx23Ck2WjKs4F9fHUm/lks/HMa+A5k5kBmDmTmQGYOZOZAZg5k5kBmDmTmQGYOZOZAZg5k5kBmDmTmQGYOZOZAZg5k5kBmDmTm
# DATA QGYOZOZAZg5k5kBmDmTmQGY3BmRWadaCRuWsILNeL+yVnyGQWW7FeVuOWZ3ypFzr1+vNg2qr9nZ9HkFWieqd3mJOln3Kylo/aDb4
# DATA cxWQMfW5RhnLn5tNz6ccrtbKQ79ZLtK/6rOvP89BvSjnu73KMqhXpbkQhUpAUShXPvUbZc/3gWDzKn556sNt3DwNH9YIwkZn6ZuC
# DATA +gIOzW8E4JJ51UqxVfP8eg0QND+gjPOrTH6rtU55Xadaby+nlVkQtSKmAyEE+qVGe60lIDOKSwYyo0gZkJng2LIWUKv2GpWN87e+
# DATA 5FWVciN7VdX3L/FVVSGyyasq9cYlviqo2Klqli/xVXVG0elUVS84A7eCynGXpqFy0jtaULlapV5tdvNQuXmE3FKoXORHjW6QQeWC
# DATA bj1qVg1UrlPvRB0LKlel9zbrlw6Vk92FRVlm0MNclWcQnl6dMrZLU8w/+5l5KNxbEXXmcVhYpL/VltHf4P9sHBwW6uL/VCEPw80g
# DATA b6XGOremnp5lgc4vkNjmvS6fBc+mKplcOCxuscL19VftJnVg3bzTazs7zGN3LZaqVoPhrKxaY88txDk/LbpE69Ax5hxjzjHmHGPO
# DATA MeYcY84x5hxjzjHmHGPOMeYcY+4FY8yhLsRTmuFPQmixUwW7Y7Bze3c/M3OScbrH9UR6KT6/jKsfWS1fGv7eXdPs497OX/CjquHu
# DATA fqa4dFq5CGKocuaLEUdj7qrFuLzzuby6O5O15z07oB8J7g6XMgQec+lkSce+t+jv/sgPXvYDREeHdlcCaM9ovohCNTFjuVlWoB1F
# DATA UTcF704/A0ieyBCkRnupFx1KBzKWU3ki9kWX+ARjLjnIaJxi3NNm/QQvlqySxacdntDtlmTxYWcnLBwUYiqE8GVlaB/s/mgnpqZR
# DATA fq1efsXfLZSx6YtbPdaf9oZ7d3eGd/f8Wq382oe33qcqyUcsOVRkkDJ8OJ96g4TmrMPb9fLuDyu1XZqBdVnPaqdS+PBWGXfzY/qZ
# DATA 4Q/pxsWb7mQ1R7IcNWAn5VirqgPn0R7HbwepZ9Tgv3/xT8jY9A6uvLy3rDB34lfzhfiaH7xS1rnJod75fLf0SRKP6FkGF0qk1ceX
# DATA l7yyF4/itK9EUf1AFyZOy4rDRQCIPx1BZUJwAHieoYc7cxWmqGvFrl0tqPFwPTLZskuRvMMFTiVR1LMKev61dSYjtzw0niyczzAO
# DATA kjGkDh1r5QwtbqFD1mxFXenMvIsC1+ehS9On6GesOErYj3SY+iEacBGWwTTqg2hOKcIpRaxXirCOKTq9CKcXsbVexEqd0kvRkXgw
# DATA m2YNgHdtaU1PGdmNqMRNlDG6Ch17MVZExn0iVsyccj0uZbr1+n7TeZkLRui93HpFLZgr4foVevRqwGVF+ilOljMPyQh776iR9zQl
# DATA fROMiVJ2JVPSr5WXSelXbSn9RqVsa+n7wWopfcugQfQ54jQxoVkVV6u8nH7uZivf7CAW1PI5ZnerZW1/rNbVr3E8a8Hpd9Y5zPqS
# DATA MBe09/UBRko3H0S8q4xiYQah5dCt8ovKmYwJhUkDpylfbtrxMZ8JuXJ6LxvPeCiUCchd6/JcgVzMax9i3OQWb781u3o5L5WDjx4N
# DATA tBPqJnJvzv+U4T2zcllJR5CeTGECnl0kwrvw74nUjTJWtCVvK2cYjZkuTegsuz/XybMZBOGP3C1KgJeqMGvPQHKG9TQYbsBiDppB
# DATA sEqDJi86Y1PBFvlfyzlhkoG5+QNGQr1Cwb4tPQTZELBT+QbPvrhF3sJw8xI3LzllXpKzP93UxE1NTp9xXKvEHcZ4VHAdCWTOIFO5
# DATA e9NMRAR4wJpPpq1R6YUpi1xBcIo1x4wIVUGU04ahOC6NEJoWa5ifXMyhF7DNxsZ+C4/WNsCEr/mBCM9FQpiFqxTtmxJDFTo1Uxpm
# DATA dFH2pJ/OEM19/m2WHtGYO2KmFyVQOouCghDJ9EgPtAyk5+4ifaIDHfeTabI/Ccc8VI8jGNJK3jeesPSYJDE/7E1Dxiq/l0xEWVeN
# DATA dfNwU0EkW5afpFbMEQuHxh0Z+rZDhUHGNkHVsYnvHqtTh0CRQx/unvDTBCvRD228KDzkIAyw1Bp8e+tiH3fZqlsb+XnjUVJgkAIC
# DATA EU4NQRgq/lMDeu6wIJzCX2hN4kxZT1i2ee09VSxtdNnCJ7B67VDq75o03cMO+1ECcut8ssRMyHNjF1QVTUUms/AB3PvqzchXMtv6
# DATA IPgqZINkAf8AYC8ij7XkDsu2wagpoBKNJClg3sF7m8xSlR8q4Jjy4d5BEndZkppV2gBQkCylASphYuwQUmtjPunGu1OWT+k51n8j
# DATA NBHlAJdJmY4zFtRzwtVJT2Zh0KEbDpOuNG4UHl82ZeXpw3NJrwefui47rWEtZVjwxrM2WSjWc6w/x40w7MIC8iZch6Wy0tjF8GJ+
# DATA pQcSOw06ZGmn1CbXJfER0OAK7jXFIGIlEYQyeSH1DDG0vai7o7SO6fnebDA4UrwVFVN246RcUSXdwxypkJUFpU847CdKHZE6SOwE
# DATA pSKe9NEOpcDQx88jasUwff7saUcLc7b0xmrQznR+rk3nbVlh16wObe/5Xw8Le4yRQMMu2aiS+r6eFnZz1KSfCUnV0wgS2b5/zfK6
# DATA SKhYXiH7opli84rjS5Fiyv3Gat4oVN6FRkaQ1IhUzJpkYLtDo7HuxO6+z9olwhWjqQrrE8ukid5Hv+OeN+PMckbvAcnsEexyoZFR
# DATA vcnulZkJbFrZnZ7AwoshRXakbrqdDFY1T7GXYeei+vLUIlzmYFyLCYEr1pCcF/THYYGxDPF4ghqdRqaZiYJzaKarss2GDPsh7iI7
# DATA N+dtJZsbosW2Fjpb2jyFlJyasSi5NnAX1tkWbL3nzcrLsGaHUVuJX9tUs//l+Ovjfyme/O3x90wZ++b4u+PfM12MPp3855Mvjr+y
# DATA CWMnX+LKIuDs/8Tl49/Rw18zouxrj758RRe/ocvfgUx2/DuP7/kDM87+Qe47+a0CmX0Fkhq94Ev697cKZMbx+QpxOvk7MNCYd/b7
# DATA 4+/pB7r/j45t9qzYstLI0fC0+DovWRnyJtaBaA4n6uI8eUsouClaPeJIrfynUFlkhrx4j5ID9vKEk8yrZJEQ0TzWoszeno+Gw5nZ
# DATA Nm3WUVw1zWxJwVwe0Ux8KunCy9X1+dtlB4G5+2GU0gjUkQGbC+mC0WbiXhI9f7hWZOGPqQUObLZR4V041+yeZ+mdZzMDUwN40RhC
# DATA OrMBUzjaR/gbpymUew7UE4mg2Dn3H/yU7hdN84LmVOj9LgZiwvbPAeDFHl0cLPDMNqyZq22cxWZ3XXSzDZPiOGfOGjirNaCxZmcz
# DATA Al4Ip9YVGgCXMf5vNPxvN/pf4eAv9XMhJyzU2bW0oMsgmy0kkulmlFXpYrTAOJNlZY+qJ2rqKwJ6KnhvP3784FFBHSxVK8NcMrxn
# DATA dEL2A6/scDIwQsMpkdGUJqostedB56keczfFm5mq4FFeQxksbwAgZXEHmLPMCMgDzsaTqAvfSN4osI2BAjdTdBYeDIxRR5kHbBWA
# DATA QyXmoSCnOP4pvSajm7FTJT1K+Siluqft+GaOb+b4ZpfKN9tsrNlo4rOVgXy1Fv9ZDP4Ls/cd9sxhzxz2zGHPHPbMYc8c9sxhzxz2
# DATA zGHPHPbMYc8c9sxhzxz2zGHPHPbMYc8c9sxhzxz2zGHPHPbMYc8c9sxhzxz2zGHPbg72rFVr1etnxZ5Ve41e+xnCni2sP2+EPuPM
# DATA VZnHlDChbdUqucNifr2Sz/WqsJwk25u5jOs2oyDqzeGbqs0gEFTXPL6pJllsxUPeLfEQ9lUWj+r8obVKFo3aPLZuGS+sbvHC/FbT
# DATA MKhyhLS/qnWbfqO6WHOaNao6zb7UOSt5Yb3d6oRL+WnrklcRUtolJa9i0bw2Th49dGHJqwrj65KSV1VPb5U8euhcyatWKjeikVSr
# DATA zctrJNW6f45GUm2Wz91I7ORdeCPJJW/rRoLknbeR2Mm78EaSS97WjQTJO28jCfzmjWgkQbV2eY2EYnGORhI06uduJHbyLryR5JK3
# DATA dSNB8s7bSOzkXXgjySVv60aC5J2tkdjA1nLTqwXBQa3er7ZqB8VafVj0W3WvVj+ongZQXd0IzkLDZEvX0DDZaLZomNV2vdIMzkLD
# DATA LEdhz7domNV61KwZGma70+l2OxYN0w/k58ulYarNvDK7s5w9atnN8DF5wk4muu1Ua/Ea+5JtE7lQMX9dvGd+q8LiklmTl8xKTWyV
# DATA kUWzXKhqwXxtyHVePcs/pmeByzcbZnfTbHJ/Eg5za3SnJVc9s2R5fvEGvVK/kOeLd2dexFU7JOVFvhSRuAIWAsFSwyLqU1W7/HJB
# DATA q9WCB2Y7eCd7jJakit2GC77nxe1CK7mfjtbpaJ2O1ulonY7W6WidjtbpaJ2O1ulonY7W6WidjtZ5AbTORTTnftxWAEWszsH0VHBM
# DATA zaCiK7f9cq0ZNOp3cnMW9RgfHsZjGnFIhvlsjCsv+3iyUruj2JhvqGPs0A8YTfuDI8O5YkQixYTq1ZvY379TYSziW/HrglR8F+fM
# DATA 5ZTyeDBLPQg2e+pF/KyK0qrn73mV4IfmbZnQjsxLKQ8OIkZ17lAcfoQ1/t1lIdksQ+ucqROEcYIwOUGYxUPHTh3GqcOcXR1mpZLy
# DATA ZarG6M4achDSXlBcrOSAjTa888aSkLk5OmZXATSUoZJBHzKQsQoHXz0FJKifzHXzaQ7ZBjfCUpCgb3EE+aayvtPgBFfTBM1wDpag
# DATA +oywWbBkjEFRJ8Hb+Zv49dOAiFZwJin2NZOa4PS0VLZIhlgb6AHgFRWTYOe90+OrnzORNResmG6W6RvGVNtB3E4hlAjJkcxuoa5r
# DATA HEenVZcskAw8mV0yUW+cFvP6mlivhPyZLkBPmXg8VIX8zEP/lpH+jIUYmd4PPRPVMWF5cPPoGnkd2AZcpOGQ5wC8PMOCMGqu2aFJ
# DATA FatFM9QEeyNpelPwDvtU+cg4nOxHVmgqd3s96mvbswl8G3iOJleTCApN8VQL/Ch/tcw8UpblZiUmqlJHYiCzDqZdz0re/WTIbjHq
# DATA +gpKrGfUNfpPmeiSmsx15YlwonSRMlsmg8wOKV6zCftWlfjQBtTA500pxjFP3ERgxUTA2fwvhM2/LenkpihF2jsl1iNP3op5xBS1
# DATA RF6PhkjciFV7qG0No7Xsk+uTl3y21NVOU5ee2+NxGeCTRQHNi4afLNMhXQpAyZWd3hIjFXkZ4O9N2PPaRFh6B6t6rr3jdTGtjaGx
# DATA pdy3Iv8xrjJmwUGARETjM5xKmStzcxMc5qNs2q3xim8/fu/dgnf/0aOCGoelvfCwoLTcAbGUeZEILY6hEhpqJVVWaqRSMLKfcZrN
# DATA GzTYjht4PMWwvYao+Eg6A9nwth4Wec+KhKrEOkX3oAQ6UvKoHDtOECWsG4HmF406UAQdRRQ/pcdaoNpL1bWvl9lEnjWvyroWzZnv
# DATA QE6JuhacFWtaR1vBFNngVgcMI/FnCIwUZr9o37MBPTlSkpgqliXvgebUIOa8OqY7stDrhfFgNllHs3wowWDhahXP8gWywO3+2tng
# DATA zgZfaoOrSuI88c4Tn7PuVhrvN0e/nes0RuoM5xx64ik0Hnjx1cQpNu4lPEjmxce1C32efjYbAydY8n6GPeJHBtFCd3RnHYjIDDEW
# DATA G2lj429nojHbOxsLuWe6BdI88fXuq9rwe4Rj3tywoV+RKgC2zDhUX/DqbWMlTqX3nk7wUYS58aqOOOvJ3pgkNAZTw+4vveGnMqb3
# DATA QG1eccsHMNmQStHiZrFp3Hob77yt3y+D0Xw0lKGqDDhj8fCbund/rDYncg0ueBhWetT3J1RmjP2kqjbt8p1qjCh4MhgXtNQ2OHfA
# DATA FKd9CberorUiHu+FI6pTXdsWNJG5l0ngz/0uUbBNN2N/UYlOIoh38+KBtrxOj8jP4sl0BkV1lhK34qAKmM08rq0sKc99yiQZmMj8
# DATA ZMyKKuYGquTRlFXSxzx4UgYNBrqqp1Z8bquCuq0q3Qou/Xrs9yNt52V5LyZf2B3SoK9nORnbRyuJK1J72k9mgy63SzFnR7D8sPEc
# DATA UytRV5cCLnlsX5IFPEiOhhwE2efgWYcQh7dk6MGi/yRp88CpJOZnI2YhqpDWAcFHyaHSK9emczjt6+h/MGE5e6r3HoubiLOb11u0
# DATA 35idzmSNUzCh9jajl6LOju/BD8xIzWxcIKEAWdS388QIpPoRHOw0nEcjfW9XsR6ztcF1iXlPXNEqPaGI58Ovbtz7yrOOiOn1jIyr
# DATA 0I8GY9WfyYKn1RexDD4NlEkOqjCOwicoYekxUfewZtmNhniBPcNSYAUKReaDjIVHK7CnZsqOscHnZv0T9TMebsgQf75s+88//+jz
# DATA D0e3XvrB8/4fZX00+BgdRjyaAao6Prrwd2Dtsl6r/UCtG8/965eDoPKDcvbfD8q+3yjXf+CVryIDZmhz9PofvJj//eVf/uXDmRAi
# DATA OtSBxF0eZ1ApbqW8F7nI2I+sgnj3332Heg1e5qT2nQy6vIRPD5QorJdEKoVs230+bKO/f0L2of6cpC/x6IVOfxC3PXX5AX3Vt0zM
# DATA g+msrfwz+gqOZGE40N9nZLq89NIHD+89ePDGQ2ygvnXr1kt8xuYltcGyJ/uq2dm0Q5PJbvRKL721y7sZcTLkFhh8t6lXvA2q7+3O
# DATA IKYZzK07L8lW615aQj7AzffoaNTZwUMF7xbN15u3rB2ot9gpVEToxSy3bu3uav9SKXoaT3f83Tsvze/7zEeNz5F9rB6iN1DveDji
# DATA N2cBRR3kVsH7uYrM8nd/VHjJ87zPpnKK5BWftzsUhuHT12c97H3069VmrfCErMxH8f4oHLxy69E7b/3NO+++e6uQTrtx8srPb9F1
# DATA Gh5uFW6N4zH+Ud8/+nxXZY/amBpNJjT0/PKXeqNqygHaF3ixXDa+rs4S2UO8lzutpZ/vYiyYJupYhcp/HQ1+8DUuqCN+CQ5G4fV/
# DATA IYeHSnH6KOxF75BdtI9DCri9hPy6j5XsXdw5d8171Ssvu3yXT9ssTYO+ouJ6CENmR8V3/o10f3Zqaz4o7/OXUIlfeomm0HBTfsx0
# DATA o514lI5pFP5YCp0n/7uvoIiRBbyCjkuwAfhDia2JFFOonVvFW7v4YRCNduRBSkjgV3ANT06iEvYT8Dbincmtn98r/o9h8RflYuvj
# DATA 0u1X/kPxo5dv5V+I/yYhpnI/Q8LeQPHv3HpndIDTPlZPws/c2uVn1EC8xy09l5hdnQi5hSvLDtX86cc4qUsxrXk/8rChV/2zPg4c
# DATA rhc97ZCtm8pEUsUA9uaki94A/VGJdz/sqHei6nyM/dU7u7u5PE0pptNw1EFV5McLHk4PmOxUV3ep2nn+RrmjproKYxpNVOz09T0d
# DATA z5+XP5If9I3Y8y038aHEW+90qVhuqcej0UE8SUZDtTfcvo+mc714n+797PNdufLG6ECOBNlJna8EYbFHNeCjz+q1z+lmE4tdXWms
# DATA rLFePpc91i+7qvGcJ5NwGloOuPBXTNal04hHdg5kr1gsRr6/gKO3HMlbZOfhaQmGL0zmLzwtl+cu7d1Se1bkWva+5cn66SidjTFc
# DATA 0ezCiqZKFP7j054fU8qkp+Adgzv0moLn784nZnlr/fgjq9l+9CN6EqdWT4uZznC7+tBzVsw4y0s0PEajrjqAatrrbLiDQsYtJZps
# DATA UPfG5/xQ9liHoOzhp1HylaC+QfN9w4rGsib8V1hbgmPDGyqO14+TzhOcrsE/VPnowckRT58KMl/ucH3ESQYUHDplgemR6V9SQWIH
# DATA FvW9ipYHWwZzWqb3qUWiO0I/g0tKz/zhg2bJUEwX036I/VfSXE3vt0eRHUV8URxZynQpPY5gu4STox+zsGAyOWJhu/jp3i168Sjs
# DATA zHCg3Izk6LxpqtrVN2cZSKX2sbJiuFc1t+x6t71bdk0zj2ifeYLuJElLIITt6HAKuPKTjz94+JP33/1P3i/l2/2Hb9x7rL+88T/c
# DATA f7fglRMgPUyYnDr6udfl0LJXUPd0KJGn5haFw3xtlGtqoEQ7LH1CBbejqszL3DSzl0zthHNGK57anmUllqjAdn6euw3/3epyLUF3
# DATA KU/hU1Hcu/hocr2U5foeDnvBuizhrxoNSP3oaWEx6GJRVQkOXfdXr+Bp843fZsxpeTlNs4vdSTLeuweLa1m4qV6iIft0b5TQew6L
# DATA mPnGAMmkEgqVXBEld4t7NFOQu0sDRCypiuBJbfPqUHSrwXeYKXrAx8/4ogzsfLAfFeAsmM4m0ceyhXLv8WSmDl7rj2J97lXLBVk3
# DATA 5eu7+YK0WowqVG1EwU813snfvtlwpcOc6wFXttDNukm2xLyYfWJTu5cU+0JZ9PP10ap+bJRJpofTadjp23H9aLHUlv23aZ77azNd
# DATA nczLG9ib5/f/z967L7d1nfmC/TefYtvx6Q1IuPAmWYYCu2mJidmWJQ5J2UlTDAokNknEIIBgA5LYNLt86XRyJqlk0pWamuqq7j6p
# DATA Mw8gK1asOLbzCtIrzJPMd1v3tQFQidM9czrntEXsvfa6r2991993r3O2VLnCnAHx0Mh39scl+SV8cuMCc2sJmdypYHoJDsA0ot8e
# DATA ostHzyMP0G09sWE3pizR6ITXB66xg8xdnoSnqWl9fXP93dt3b92auXLwJUhJsS/Nel1Ry/UdBHAoiwSAN1FJtjEJRUi5lYRdWxsd
# DATA kVZ/k97I0nExjOVrteU9yABVYbphTMr3wtoYRd8QCx/9AoohLyYf0j/4aS6dcAg2xW2UjDCD5WrSn0rCv0jAEG72IabhTNbpHwRi
# DATA 1RV9S278+s03ExI7c0oNKqTWVljXkjt4abcTSt2ToPdSH7WUBwncT+0hMDUeI7JNyv11lMLS2wP04zY78kDr0Pfp+WF3dJJ1Ulwj
# DATA 2GitFrIDLeDfmknaauGKtVopd5qX7z+pKnGEUewn2Teh9ptP/7eyeGX1qq//W1xcWv0v/d9f4n/feqk+yUf1/W6/DqxDMjwdHw/6
# DATA Kwsvv/wyAXdwvlo0vrBhDG0MaPFFc8VgmKmkt8qBa0uxUQlJW70ekIUpWkE0U1xdVb/Qp0n9fdzOUTeofnYRH2xkKQFfXJ/IFkT9
# DATA 83gy7vb0L5Ih9K+8V6yFhPnQCsn2yNZH+vrJ8fGIk+HpB3DeHOUl9X4y6kHnmYiqIcAzkgOBxpAdJWFBfsLTzrenuUjlhoD5XrNp
# DATA HXLXIP4k+6e0RHphiGlHi8oo+2EmpkCcGxZAc1o31e7d4dGo3cneReAD1XDYF31FwTTxzYUOZSUQk3KjOWJKGxmIKiafEowPLqn6
# DATA ji9/S3FDAg+VsJQ3JISig2hKDlVpWdXHQsaQ1KaiAUCHnyZLMtzGGANjxkqWoqqVpMuvat28lZ+eoL9MyeIraZjps3999iR59vmz
# DATA R8/++Ozp84+e/+zZY/j7ybMvk+f/CH/8/tkfkuc/efbk+Yfw7PPk+UfPnj77Eop8/ewPUBxffPTsi+efPP8FvKKv/4A/GwnKEcjZ
# DATA cw/kepTucNxj7QSZ+hL/yIUHJHm2NbA5PzKdNpW+5LBIJ5IB68Hz3JmcDHP1LuujnbPVzg+6XeZP0OUM79rmshLWWCfTqZBwTOhO
# DATA IvCevI/kY6il3JoRc4G1gN43nRFF+AdPxMRGQLTEbrkLjqb5ByhBNkl6LBI9saaDY9gBJRFCsZv9QanM26JcLKfiLEZfH/YmiEQT
# DATA NINuyn4rptQAzQuUiEyBVvE62zofKEMT+hIwFyChuSPRIn/rsGNJ9M58ili/ddMW629ubK3f2Lmz9X23y4GY7YzDbs39LsqDy7eU
# DATA Jj7ybfANDxZPXo02cE6TUg7WbtKnM0gv5YCzbVkUVFotjtopQWRDFdRKgcK79EbDKM/2nF/VvbPFytWlc+t9+Y17tfJlebB3tly5
# DATA uoJykN20RRb+57Mv4Pj/Dg75x0ggPoMT/yWQgK+SZ58SJXj2RyAJX8PLr6EgUoNHFXgGTz6EZ4+SZ0+xxCfw91OtxiZSyIrCHsKh
# DATA lNQkwEWlPSJbeH2o04sqM2sqRaTzdJdS8W6KHqN5o15H2iPzqivAo15vD7t1aCvdi8/z4pXFYBr+j2efIekDKvcIiR8QRB4ejBTm
# DATA hEgmjP8pvkOC+FOajC9xvuDns6+efQUk8YnWdYOYSnpgR1taSR199lLy7abooKl4GX8vz1of7M1TXJ2n2DC2/xi7+Wje7hsSz3fB
# DATA 818+/xjJul480RFYGmzSvrAGmzpq6/fGhNFD/wbCOYyTX8gmcCw+eg290+NUuXutsWdXp2brlAV4W1cbW8oXXsjfW6K9wvrxj+Tu
# DATA D+p7l8slOIx1c/ZqrX+owtNL5fobqSh7A/U4V4hufH0EdToiZTLM7llaQ8G+VkvP2QPYvKJPdpf31E6CWSvPGLo/3oZztHnzUORH
# DATA 1eydhL7Dw/z8V8++rBgKoE47nfxHUPgRVgTFgDI8e4w0QOgDVK7m+g/Pfw477Gvcnrhz4fcvrVllIMPYSeaxLu3hSVbjtqcQv+z2
# DATA ZaNOn4QZZ4Em5A9wtGDJExrU58LsQI+f/xy4HLvHoogSQwMiG9rUjt/GyBwP62KU7kJHXy/r9OHKUJDqsgpwBiWm0viL7FlQBA8j
# DATA bUxZAfxKE1jcy7At8TmZP6AY/dtshhT6UL2Uwnl4Kf2Gh/H8k8iqffX8E5gT2sZ4LX1Ge+vnfG7j9xfdTtedd7CNYcKe8ERi1cGW
# DATA ff7zhEvgQ70TZLmp27HVBim1NB68n/Xd9S02YAO5uFeb/huogl2lz9Jzzz9Byg4jW9vcqJrDOMeGkBGV0rXNzdbmna2d5sri0uK9
# DATA /tb6O7fX3lt7d721uXZ7/Vbr7tatpqSxIe74Qft+1lhB3Id+6pzC1HwJnWnt3Hl7/TYZK2gQzIpv3N5Z37q9dqv1t+/ttLbXb2yt
# DATA 71ARkX9rVLR1nD0srSD37tZ/r7+zdXd7p7W5ded7328u3eu/s7b1d2+u3W7dWv/u2o3vt25t3H67tX577c1b6zebhDVLhhpeLZRc
# DATA fS4stkKkqxcNMso3Am2rGDS6vFFlKFwF/Lp65crKlWCJ/p1ppyE2vDWf/4x3GOxgqAtf8vfuopgGVO/ZIZjUefOMQjjCXb2ZkFlc
# DATA nsINwo7CCxG6jEzCF7BxvoJ+P0Ga8+XzXwozKG8eKV1LhPGT/lomvpKx0DdcVuPsPDSW68LTXARoNXb3HP4cTd9xszeZsA80PN00
# DATA Q7bp3i58tUdgdvRdIclXbq0tMbaVLNvaMMtGOcg497PRqAsyfZoaXQijSJLqQ1luB+hZ3D3gwALCr9A+s4qGJvsZOhCzFoSYFFQH
# DATA N/1ZQ6fXcOZuczvvoBVNM6RcAd7I8E3qSjzSb9Ku6R8vhWWDm+tzIrJwL8HOAZrzhLf8r579migrPkJai6T4M1RFwFEABgQrrarS
# DATA z3/hkGrnOqZF4D7QU5m/PJwHGfF2NkYTeh6ZjJz3kuxEOUyqwvBeTohp/Ir4mt9j55B78C6Vr2RA+A/8Fj8AZDPxHMGBB/4CLjj8
# DATA CKrD2won7IlZkvi8i1tHcd/mmXm5Cr6AvvyC7w3pRDAsvoH9BRBWXHWijDtnKRDU+qjx6iLqri4IdCwQ4vWmbmqNYilON3bTm2s7
# DATA a2+uba/jbZTulWvqW9soU3o7OyWdXSUJtI9ee9q6KiuuXkUvWlgr3KZ/oJVD0k3E8AkzIMij4UPDS/OCAmcJpPPzxOm44a2kH+pP
# DATA LS5rwYOkSItAIi3B9Sea4hxTfKL9rmhFvFNAj6UKfoKBOJl9GrbYnQTKdXOaENTOeV4NbHMyRmllbEZLW1bc1m0YnnV8cSysUAJu
# DATA miz7OKqSVX7+M1uudRnJMzCw0vQWnpjCIZHxsNcl+B+YffpTLQ0HYOET6rDqPfdsjT9SF1PZU2PSZ6zGPI81hsZNVMWV/Gkjn660
# DATA XOuxiI3yn+qPe2mJHYL7zQ4XVv8oTYCqyhoOPKfBpBuba1wBCqLf7Q32272NzftX1UOv1zA4vYfhczVjwt3rx6pL4cTLDkeocgno
# DATA FSUjJiUol2k61PayFcskwGCR2qQPTHfpkqqIbQPo44VXmpwfUhhTcZt2SU2kSChWBplTHL+siEh+xIoxkBO+IKX50+j1QC/4Friu
# DATA +KjHRGJ/TuKdTSES1k88sbRq1oXgHHs1I7FLQmbgxW9o7CBMxa+Qfy26HQqom3UPqG7ZlFa6/cKE1u0slOMCetqeoCxoXVy15Nmv
# DATA +eZ9TF3/Kb34vYz1c1nV39NKkPxyAyUMPa7b6zvv3dl62+OXYlOs0nUMZLzyOyfnypIUL6PvLDOOB8xCt+wbz2PshSnO6boKWjI8
# DATA S2gwwYiscvAFM+iFH5F/bGMh8Bo6O3eot9YKRljt0KuVSjPpC+mArP0/JySHs3j6RBtybddPR2WjpSjipD4kmfdp8vb695vvrt26
# DATA u670JPDA89QhSUDnv7aFAtZXYgw95ddFwSDqbAQ1TBlGtOdfkZHtM2K2vmatxEckqFvClehmWZuDgtfv0zmEEnJ1VaNhcue4jbny
# DATA iunp1An2xFT4838XsY+0pTy11nrRU28A8PWPteCtPOqhZ7bhVMVUGIPqwlS/aMd7W4Rv17XdkmSRycVp/JxI3E+UjiigY0yPcUxf
# DATA 89BhUL+MSLXm2KKlrJUft5evXLVH0+keYTRjU3kI1KRI2XjZWnZhsoSlo/24HRAP2cHxpP8+HjJio3vtk/1Ou6EsepSLwYo7KFeS
# DATA /dTXp3OPahyjXKL6nHHJ++PsIf+lbTUcidrCgcCVajx3RXgfDMahV69YzXqcrIRJ3pD5VtLZolMzjgTtwXRHD9FkjR/AT7zBhsaS
# DATA uP3WGszc9t13tg3VRS3j0LFyzxEhwho0rrlsOkPdnEsBQpvGGMnJekIb/TGfUd5QcBD0Zc2mWBxu3R4HRkOwD7GzfcqX0yRJL3MP
# DATA L5PDv9dLtSb3CY2gxUtj5r3Ct0gfjd0pR8fNXiZyEFeMlJYvRoMHxAoGfbe9GMqsNiFHaJvrLjSVwDq0q4fk+1pOkpK3OmV03xs8
# DATA KDaUKDMAsfHY7ShHU7hyikh9bfEwdF2I2vj5j/EG+QSo1pcWuaWkjE2awXrMDkFW4NhWVC9kW8PTgFjgBld2juhY/sXvpXBo3EtU
# DATA 9E/bhUXqFWt0NI3EYKuxKaogoFdw3xtv8RrHYdfQ7UK8hMeZ/1C5euf6ifA2TkHNregtS2on3rU218H9oC6mSgFGLh/KyNpzKiHn
# DATA A1Rp+Sf6bv/9Pkbra9hX+SL1gotk3N9u+lvM2l6kaleL4a4APlIrwHe5rzShSVM3HZ+vcB7L8emhkUmMPn5CsqE1lOLh3ya4E3wl
# DATA HeB5SN3lVvdDqpLDVzF3xKjUZYLZJeqNaA0UT0MV7arlJYS5dK9cjldpDdfbIWUjr0W/pKtAKQqwB7t2yIhMG+6zwy70bEQuvFL1
# DATA Hkd/YqtE9pW7hgmeky7JGKRbzkrob4p25ZRvLZLY7x4yS2BNxDxf+rOBOo5dySKSsiGO0tKQEMKN7HLSER49l6cxZJ10z6Gu6gPe
# DATA R7g5SBW0NeD8gT4P4Q6b4nhpC1RH8oG3d+c7UP+3XKhCkv8RKNdvgSkGUfn5PxkqxqpKIOYkKwN3BuIosqYBHScaqCkks86uiDV0
# DATA bkHXBCLUni5KN4jMJunt/XzQw3xq1gTJl7reOj5YmOuSAI580LtPmYLy1ijrtcfd+1lrPLDjpJARcMqSSTUMtXJY+qrmVqbw8z8T
# DATA htg4ADIT/xgtrDSzpMhA6z0J489+i/cOSy2PaL4fW2ZENVh1aIhYhdfh7A7T1fVLqBukdZLxP0JyWtxhl01352pBdkA/m4xHbQSS
# DATA 4J2gNBLA12osGUQRwvk3thlEEzzqY4gv51HqtU+zUZ5gJtekfThGHPNBnxLIkp/odQFr4SB0RlvRDWlLTczBxtA3dWOq72qn7ZOe
# DATA fZWaF/ycw0Kqhd8VvofXe+EmNsg69UTr1f2DULjEEd/TqH5VWnPPpbUQRgy0dhbpEmmFZtQeeAjK6lMoCHTUC98G+nTNjd+mcRl5
# DATA FA/cWarQk9JGcnZuNCHK5nBne5rJwe0Feaf6MyuvCznbR8TRPqXTiVytdnNXOj/iNvCY/FgcRb5ENcNjbeQRA8XjAnrLljYW3z8j
# DATA nRurLYkWP3EUEa4njFmsmF1UQIvUyQvkSOHK4iKKdXlyuWk354IjOcj9FrvCqZPJtxJBtWVcJgEa6var5Oyqp1ewvUCev88gSoNe
# DATA R6M20XZa8O/UWU7YUSEFmXpSO/wjKpSff6w6UA1kS46+V/yEalVcqM35lRmlQmryIuzmbqrnHO1phnLKqLg1pxTymsgbmsZcrwiD
# DATA OqD5EfKPWFmZfzaca6d4LpSqwaKliifyemCa1l70heSHOSd8bLNNRknoKNdCTqsxR3Si2saa3SZ/E4KxcNi8YmXpDEeNwinTXsoK
# DATA iVqfLbdlfxCqfJSbsV/GxV5VgiQVbonf+PN1ESE4HOQckq+7lrrnpN2g/EtwNxCOd1ZSQRpWIGfPYA2ICUmrj9XaoeofxSHb2nRG
# DATA N9ihMHOVpIVgCkq9c06TgsUKdFK/hhF/SqYPNho9Um6qScg+PQ61USohqLt59eGeQwigqE+20qrtggH8hZKAfTrMt9Gt476Obx5T
# DATA hmZKHe2wy1FlyqYZviUGqw5zsKSK9aFPMgbaZhjtyYmtE7Jnkkir1TXXGK8KziKd8/dYfH4Q4LANM3cMrKapx+7kqHvSJh/qYgbL
# DATA 6p4U9yREVYlYEqfv3xeYdcQ2bPeTiShn1HVLRNf1ElAE3e4z5+7xl9uNj+LDyM/swRVHTOG2cyOX5B8je73k8Mhx3fM9K3rIOiEa
# DATA AGCF/O/chlg3bdpXWvDbd26ut7Z31nbWdTzMxvo2nVghogQPhDesdMaMi5TsRcR1xvJw3iY3FXBqtMQB5VPmUNoPjn1a26h886UV
# DATA JybhMifdHMGq3agwVvXlcQOjfK8FEo9uSKwSTqRnj5FeKVAYHY1n20HCqWO1fnTwTZqBv04WB6+++qqRiPUs2wHiWxmjSAhycHa/
# DATA O5jkycY7a99drySTnBMjoD/gg8xKF90fi+4PDssQ0TCtGhnpLvnRZDBuJz+ELYEXOy3kA4oLH2UwtZOMos+7hFqE2bs6IsVSWMZk
# DATA aMLNJRiRSUDFO3nkTrjnnlEln7klbe2gO5kkSc8vAaqLlL6CxZSeFS0QlasEMpv2oe21+y0GlkS9cku4+RIPrcKzjDH/B8ddSgNv
# DATA uXIK5ogQhE4Tt7RSHMgPS0XZ4irpha1WYOnB5JpQHlQ65BWOIe4Ci9Q86CJOG63pg/aoY/QJaPstVgmzWp2CTWQ408oFjMc/kwuG
# DATA rfD5A1tHOVLskTLyJsSlPQHh8xP2jPG0ROQnYtTjvyjwKfQsvjLZCgnLgZCLIcUBHeZkz0iE8w8QFuuDe69EoOFs73nHuYRVi9iv
# DATA p88+Zys2KqGAoyZD0ieRqRCBBQVviiCJDe0+ByZTvne9VPKwcPTy3h1/zEv9cumNxr0a/1k+W6pwsB9/Pc+glfsnOyN9ROaL+FDZ
# DATA zBSOT+2tlhmou92CsQZfiL+he0WEk+J/94Kz41dTntegyGYee6Zcp98I9y3YJeS0xgZ88ZhJgOYCt1tCjwaQ44clAgVz3NJrcCVh
# DATA HNTu4l5yKVkt7zZWPTYNKw5mBc8Ev5k6vt+IVwSK2Y9oC8tyS7yRHhnqjT5jbZIMHH0/plkgr7PeHinF7zTFgC31Yz5MjhfyZ6LY
# DATA f8oB6azxVTvLYEHn7vGx30hhuAJb3gfuNox8o7Ls+EXl+Zr9RSVowViT/H1qFbJ8Vij3gN1DoWROnYJNBO9c187+qd+KOEtOOQEm
# DATA KNi1uSP8nvGH0K6aTje89snwB1PjFNKSq/+pf3D9mTOTcoFB2n0NlsKvykfH5AW1FmP+tuRb7XaE06Ce6RmwCoVDsvyQg10aa+kC
# DATA fimOdwPHav8T6RA/4thMjz4FBpwnOp7Qp1ycWwH7Swk6nOOHT7aZvUKoYvfwOC/Z9i2cGDutAU/EBTWDRt7dRpPa7avZ8k+L/U5X
# DATA Cs91LwtmOZjPf4P54SnQ3q9/oMDCT4NIjq+JJH1C//342WPhcS46l8MheVXscrIT8U1vNk3PyXEvsHnLjnAi2XH/cYVm+8lvvbGt
# DATA HVe42+SbYG7+BwzpUwqufPT8F8//uxBvNT8qpCGqdfsjx7VABcI1oOv0x7RjP4GanoRs1Bc65kUAXpoFUWPiYr+5KQGDFrisMAor
# DATA y0r/zFWR2nl18bWralYOjnnfUDvsX8d2t3uErHaPvFYITnUvnJV/dkZcsCmi2uyndPORMyI9sMZQpLcXF4spynmt+y4UosQ70omr
# DATA i7pu7EVhCVgZSZr7ZZvyiUvaDJ3lv1pRuj6LreblK9lnHwZ6zIB0KVWm1m2pzAAydn7uDJ86VgmkozxbRyffTUKTLJe19Z/4M2TF
# DATA 0Gm6hqBH72eneWn3ktQjTezZn9Syh2NUBc9nX1a+fLb63bNeaEEaa28E7mZzG9fnuDhC1XE80E73VOm9z9g0Qm6obP1DjzBW5jci
# DATA vm5B57WHsiL5mOqdJsKxP6c1oAOpmRuVqonDbnwhG3co/1WO3S3a1cj1rzXngkvzpwqllDGo3VlV/srMp1NxVlpO8cDnERu3+7nA
# DATA ny9i+aEF1WC7hTZewmqJLvIUFxjdWVol2+prO7gYzxgerLOSRptje2rFd757+rjR8jd7EswJAB4Kg1qMD3jRfDkeZ9/UuQD6Ia6Y
# DATA iD1X62TZEP8QRZXlKWgYKrzZ04qi8hItjtrhl5rBwyJXnAL/gF8qJ/mvyKyGlzshUyQYKwVz9lt0xqFwURMi/vwTdbXbGAkWMxhx
# DATA golzberwN9Ws7JoDvkdjN6AV8aMlxYOgGDcAxWZVvtRmiaLb3mG3i/ZKdniYkYIQOl9SmsNZ5GqeEemKp42pWN+DP36vxkN8nvZh
# DATA LVx9I1s8KhougVbj2uru8QD5uRNnHYYgcaEgBsmpF8daikTvuwRdinuIAM50chHuXXdgrDY1WQs0amYcSpvaG7iKqQjTeLBps0ki
# DATA SiHxvoDYQSqSLzkiBTebiXaSSDUJuYmBelgwwuG5UwTL3V9RX6pRBvu/iwwobl5vRSV7hooolcX4G1qM3cW92kijFdGT6pLGL2qo
# DATA MvZyWG0RGhL8Gh+NGEhc/f0jgUPvdOkxrCkmA0BMcOBRHpKjXLvToSfAkGWH3ffTqHXy2b8Xnlw87D+F3Y+M6U8oVgvW5wuOAlUa
# DATA qoRP0FM8KHREKAANyxGY1ofkQfkLW2b6xFoYWYddmUCM5KK//AK14WBYSvcn3R4m0iAjgmXz2Tnu5kJCECcETQgDgqtDFydKDqBd
# DATA PPD1aDjosYkbb0zFK1j1jTAfatbH/cHAxGKDwrwCfegRQnD2MHgHKuxT4gMdP4ZwxXAh1sIR2hD/OM6zS5diAY8+92USUOAdaolL
# DATA DRHeNChhivr99JVXVGyy3qL2LROjuvb9obUd2CnLLGV3MayYJPm9WJ8lFQiUZZgrux5xMuXP3LhZUozzTWGpw5ktUL2LfbfgBtRb
# DATA fHLY6TBUXlGuwqs3ShiKJ2rKWoZ3hFP4P9kNodeucM61yXFE1FGV3Li9vbN2+8Z6a+f7m+u4rEjN4IQQIWOc3gGD7R8cZ51JLxul
# DATA 577WkP9X2h8MejO2nlBh5oSd+VT0udlMiqrQNKhc0AFr5mE+RDeKLcEv6xDyKeS21MYvO5etzBPqEf6M165mckxs7SM24H1OOHVP
# DATA gC19KuHBjvfU9MuXYW3pWFxO0uuhbSTUujrBo2wm0860j4vNqNp/XVuDXRetkB40rMw3xFNGqIu3h3v6ynY2sdGfWfwlfuFoy/DB
# DATA 3Kqy2Yzn1zHG80kck4bMzF9IjP4M5noK6Z5F/mcQchbFDnptlsWcFqeSBphR/Z1N0ClPrLyInaGXCAgnzrZMn6PHjsSiwAytKIrQ
# DATA Nm9Mu7/FtYkAV1xXG/xLkYrJOPiV4nrQ8sfAfBfc8d6uP3OnsZEQvYld/uduIIUrHJOUa2OZ6vgpJHRN5cARmvearA2vJLZutLlL
# DATA wjyr/sp7+qVRITbtAlbmqQjfbfkgE7wdoqsHhkf7yx0sdhdKCW9QWHCTCT0jnRh9Z0Fd/pEv+GJTc/ee3Gl6P9P8TlG/186r+u/V
# DATA 8+qq/rECL6691t7fc56ov5fYT043FiczjOoxFeYzDIx4lFzsfnhC5P8RO0b8BPFQlCuAwVP/eRAhsVuwAMgIm2HZoRNn2lOikSxh
# DATA 9I5W/zd8v1HiJdhzUzROsgfdTC86oBOdoPTf8DFr1kgxZVRZnCEKHbwaSs+ion3hCY8KuyWnFkvJnxX3rt42nlfRo3CufLFmavFJ
# DATA E66gdDUkCv0MgjoKLSEWEC8JmjFffNttk9Efr53v8B9Xz/9OHPTvqdhm6hYKuR4AuE7GE+qzI+GsKizLD5j2o77iwV4FT/Fbjn8N
# DATA mjcxrQGssum4B4nkXukO2NHXeKNofQY5gsUMOQ24D0B2/pSuB3V90LkS/avBpK5W7QCfEEqocIVN99FXxs6tlEcU0u7EBwGEucH5
# DATA uC9pRmIOg+hIaLYk/vK8nQiYhCI49bvch1yb0xOvMFLmj+i8g1a2wis3rsUOTY7YyVnhQCWrJA9lr+iTwFfaNTboGTkIACpFie21
# DATA 4iqzC19GAFjnmaCvOYCGnLqEWfrC1mxPMVvbTuq7l7hjhuoCz3DJDFaoLtmVwvBLy289iD7S2VeLDQkmfiLEAMITIVXMCMBxsYGU
# DATA P4NnGWFPB3GRFDM/2/5xUtUd/FvJG/CY7+EpCyD+Yo+xuCESThAiQdTrgO6T7rjoSIr5o+WCDE0/xS96JOaJtaA6vCgLZXCOBK4F
# DATA G6gxd9xsfOuwpTqI1gyDPLhTlqWfHhhLP/+cnzTNMu8/1tSLoeYKd4eDqmPc0mmiXIf02Tb0Qv9xOwNP6DpuSpjN5ZEoHW2uYl55
# DATA szn8D7F9skttTG9yC+fI04HSvZ60+8CBdxJUe1h548RpnxtB10VMZo7/Kjdy2zU8xrnP6TF4IWRytWvkFzAQmLz9Ik5sFqPNjy6C
# DATA Yf4XPLmicVeAZcJ0u7ZYc0Gp3Vlga7WIKLuePyYvW8ZQY0/jKSRz+qzxqdLyCVYQOuNZjEmMew9ycNsud76bmXclO862ew7jq2q5
# DATA gHc6AiWTg73gQqAQ52vwZu+TWCdiNmZeNkdHhJ/tfUMGjghgPtAdOkvnMcqnHAAUJnyG1WctDORqMXlSgVwlCXZBYnWh0HsXaYz/
# DATA cWDG+gY+HNvQB0K15+KnyGHwo/aY5+becAC+VGNiTIsgksIjz2VmcbCqlOG79wx4kuLV5w/aDKLpdAgdzUokZtMHoPIRgszQZ6EE
# DATA WaAD32SHgyDTOUhngEgEEpXLmbh0NBh0ZLhTj6daVtv1eK+IuQo34nyho/+rho0W7xkOGxXldpv2Qy9DS/HgQR9TNvbbw/x4MA6N
# DATA 3zbmc3p/0JucqOvGuFONT4eoYkr3u/0Omcu40w073yAa+nmdGok7NGHaXih0nemt+RQ5whfSxSWup23DJT/aAZfK0Z5seFvU1sjx
# DATA H+cu2YiGwXtioh+kzsObh9CYk1y2qLRGE/1TNeV+R2K4gvyrbF1ZCpOUf6lrsDXhLKAqCEr5Uo6yXtbOM8lZ3ViY6Xjpgcu+nqwu
# DATA BppGLVv3YeOOugfaIRTO8OB+xnkkYWOz4l664LuBTs8889q5iVyjnzp6TdosF/dKxZtxhJmOLZMPnegyV/eFn11OSouVcnIpKa0m
# DATA VRH84Hk5mGiypZTs4MqZMZx+2GYwhFQ8XSpmMNoxRfnJBJ5GC66rkoPtPG4fESKp1FEbWeDOjdRjbhWGMno0cTIr+LwRAilLZUFX
# DATA zW6YvY4LhYipaYmsz1LXZairDFVUS/eDx+U36MUbjfZJ5+rqB+3RydVVeEj3xJEHymRmRyGPapB8oy+qWFirwUt//SdDBiIumcrd
# DATA bLjmuZ36r5QeHR+Mat2BySNVZ68u/Svca3JttARA3XhzanZKN20GSigVTX/DxnwkDCQuLYbudujCtuD5zJwZjzPtg0Z/VIejwcNT
# DATA 72eVhfqR7aBmubeFrm7Gw42d3s6D3WjQxOb2qkEHC4pGnc8RI+6AY3m2O5gyVHfUdYMM3y5i6zT/jmB8DBWClmLDKYm6XOnN1TbS
# DATA XBS+on9ds5hdLNKHWMcq0d5GS3pN4T0FHI3TS6dv5/ahsUVqHjFm6MA/WAblzC4yiXJM2jk66Pk3YO5DGjCnZGKn5bdcTxbQQd4s
# DATA lZ2k0y0Ljja8ad167UwdLZPPu/g73b66qg36h+a4rQ4Ikohhe61GApSRi4RyT3eA10oE3RM9z0aRq3sSeWdPYRyyQa6E0fsCjmH8
# DATA +h9WzX6VWfIzVllHlKsIvMIdVGE8i1wutEPZO8z3A/THrth1uy5tALNEp2BiYh/qUqlmTAw1H3b7fbRHR7eUkHYzrQ5hlwt+jpur
# DATA YJAS57Ubw29QPdubZ7T6zXxxsfYa+7HwULAwHh4/U2DH9ptCaOVScWyv7R6inpbVFSjDAHGFMcODip1ed2ff6LkJfeCx21f8eajF
# DATA o5YbEYf1uTZMYavlyC66+E6afmS4f36U1Zw755B92ZheOxkTLY1mBz3Be5GMeJIV0He1NR60/CEXvhX3yxVuyeYiYKw1dkeoKT1O
# DATA 7sSBx72OlPW27LuHRuozZSMhTYnaGSpC3Nsd8QRm3pL6G/NMdkHDnZUN3hpwlwuH1ZCun4dM6RzxFXNt11gHnIm90L70+kK979Ex
# DATA ttdgMDqiRCVmf9VYCnNBXaZvdV13NyKoq5fl0O3dPyIXOh4c8lkxaGXHsIH6FXGTV0I5Ej9nYkrhMCoBFxIyU6mDjsIZcQQE5Qm5
# DATA VD4Cvo+VEC6DWAoHVQk4m5BZc9tzvRMoZv8LapF4qaKoV54hb19oT4NZGhX5N8DpUjX4Pq/q+esyljBIatTuworc5Wbf5VYJS1lc
# DATA X108GdtHW2Wzx6xt/50djRtxV9dH9B1PAXxYEeckMi6pt7xTPHcDBWFsG4C1l5FvY9EITHq6KsZQE1NJTbXGxIwj9T+7aQQXy3yr
# DATA dcFIVO0qVRdNSWA6jx2864vB+xZiyrdV2GRcaxpFLRAPeIYt+AZQCVLPgeNC6AvcuQDLI+pnofGCer2S594TeDnMhNVH95wghvX5
# DATA LzCSTSWTNxiz/MZCYTIGH9lsRWgKnmNJ40KYpLYpnZK7fJN+moTCiDANDOqtIuU4qR2bCyY53Ff7p0nWHvW6xGMJLc75js7aHau6
# DATA AaE9DkGGb48FwbELlXdPMvjqBLnj/LjdGTxw8WZrIcyC6zda/4/0Gq3P8BnVff5P6TI6x57TAxCnUbMIns9oPeYx6sKS2tAk4kLq
# DATA noaaChB262pEYHddeIOYm1YjgG4wYoV9kMQnedAHGaznZ3iIbQ1HW6A+dPtj6ivuES9/WH/CBJhQvPGi9iCV2GnFynWg4lI0UcZ4
# DATA FAnI/Z32E7SCqr92crX9kp9dbFfo8b0w0osQ9Iih22UYIomhLN/FKQAP6kJ0nWKDp3iHhEhCdlH7sSlsKojV+pcEjpDrHS9BRQCL
# DATA AcRczQAPxXVDiqI68db52sLEKYZPmQIE4UYAPnEH4PN+jSg8hMPeRT0hiEJPLeHhiVgCu5HgwqZiid78xqJlvOZK5qQVKaUt2Aqu
# DATA KcYrm776iZ9jGE3aM+oSnTyF0fRC+UOm5A7xPMqVE98UknadwL84bxzcf5/D09+r+LmvmQfzgDTpkUHKdZJ++B7D/U72sKI5wYxM
# DATA g22NUD0TNieWDef15NolzIFD/5niGG5go8jl++nzn6ocsJ/yWOGBm76WXHDQeBNByVG5MxpuLyuJSkfRSMKUGZKhDicBS56wRWVx
# DATA cHVx8bxw4B5qB/RJqUQJxdubEhvUu5KwN0UzcMAvR/yIozk1Kio9VXGqCTvihZZc6zegJttpQm3T2a4ph+J6IhWeT3OlsDnRlrqX
# DATA DCAd30tWJlDCTwd2t+mkyphJ85QDV8ysQV6UliWgYYiCZaRoxBz50F6q4+fkL94KTrRYgTel4eXXNUkG6Qy5+TxBWpNgeq9TJZUy
# DATA Gnl7hMpGypnKaO5UqVUXzn4tWacEYsgswGc5gb6TJ1ivI5DWQwTsoEaEoyCP7nEtDrMe8luzvNvtsxDnQwVB+88icfnSls+rKsT/
# DATA clAihPqf3z9f81J/Nv+kuNe/FWIs6b/W6R/YbU7adCfxlX3C4tW6584iBKgUU3J4f+yBCFlsiw1TQBoNhjFwh8UqrU43J+m3ZGHb
# DATA W7pNTVAE015xu7iZbTR7bS+ImxesmK6IDUH4ydkmBK3y99xAL2R50DSJGxXlipQJrvh/CTOEE8Sp54UuoWIy/+SR70Bqe2FQcCt+
# DATA bBLbF/HLv9BaF+pqC89SSX7IDTAYvc+g1a6ycH7zSU2qQA2fQXCKagSlpKMO1B2QHqT1tMCX38p6n9DMMazS08IkX4UcU7VqrrkC
# DATA BFR8sKfN3PJA+NI554UvgxbfmT60VcVvGI9WSU1GPRlaU+hnGifq66gs+bEFRM2BK2Vf0Tc9WbkzxQTN64DNPkksFeDsKY6oUhhX
# DATA Iw7JO18uZxlvAVyGOor6tY2OG9cpKUVQOFi7akw5Yeq6HvDnNrQxCp0f0nn+mRU4IwkgPG0o6SadHnMLrbfXvx85Bv8z3vATVjVj
# DATA bltuEsRIux5HM3BGUEEnbYEFsNkgi2oHfKDsTPZPZhraUGTFgwnw3JQF89ZxBWgk2unOCIPslsx/76YbHWDC3Iod+bsBR4br2COu
# DATA fzxqW0gBu3vnU7JfN9w7HiX77uZgxGE3Q/jDADCR+/vmnS2CiF6G/6WunytVIDchdKGfwzk70c5S8StRHFkdF6mKC27ACCNpqj0R
# DATA owAlNrv5J92fAsp+oVvQ8jcRdJRifxMPiT2Ml5oL0rAQPF2IUeoJHcwOax/GGNRVzBtGxGL0PsSfZ6WD+WayPHviGi7xK8dBvsgf
# DATA w/XDOC8GZpsKx1aKkVOG9wq2Gz4O2OXSFAfQ8osCb3m0OAJiGPYu9sU0VMPAXelFkSqjOGjfEE7lf5T/74vCjupMLS6DG+bcZn3s
# DATA F+hhoM2Ev3r260oiGGtRtacD7/QNQAeK7zIddNdpqwh/z4hcA+1ZWXC+SlT7nHh9lgu4dl2vOuXNY+tLS1aF7zW9K+wTQQC65HE6
# DATA 1p9bdqFgqyg2njH5TFcaL3AYZwKaXuD4xy9/hvmeutON38oUXtVRRIwGY2CE2G8RDllDVbELPzhgGf5gk6vFmZGAIS/kg/Piunct
# DATA ZoRoJArjyKzIp8UMSzmmvwnxrCOHJQqOOTNyeZds3zUrPKaZIulDJ5km6hHMmApK7kUbtBGbIrWjOksvBIlqbIM/pBM9ZiIb7/Te
# DATA BQao7He4cGpA7JYh61wxXhq6P+p2VisunBBUHFNckflWvrzg3J9dugSPKsmlS7qG8zClesU5jg6CFnxdgr4Oe+TnfwxXCLMc+FcL
# DATA 95vLquaGS1Vl0TY8wJNVUk+U9TPPH3DCcUbfy2uMXXacPSytLJcXdFIE4rtieH3eF7DFN+9s73x3a327tbm2vf3ena2bpPnnhrzo
# DATA Cavw3e31LQqisG5L/fLmm+4rvxYPXPDQumcb9br60ThT3Tj/G0O9O/uNK6sry/Xi2r+zdef2Tmv99s3WzTvvrG1g+H56PB4Pc6gb
# DATA t5pZkXRz7fb6LVNMv/Gr3L77Zmvz7pu3Nm6Ywg6HNRn18pKzqmbl8WjtXmuglPXWexs3oWdrb95ah96tf2ft7i1cGmA/Jlk4kHfW
# DATA d7Y2bpi5bndOuuRkol7gikVXdnm1HNT23vqbb92587ZsiNZb62s3qdrovhBNPRxUjFyUzaxZaPeI8oYLuedhezzORn0KwPsBTvwo
# DATA qxE8dYYnv0xRc83apVdSl6FTeSPl8wr1Aq2RtXc8Mirdw08m+6a8JPZrNZKAwKjKDnvto7xJVU5JbEv1X24SwCrUEJKry/TKJg74
# DATA iRADQoBAWsATTBGf+5nyzOMfSlqWV24AJCVGUvCvfq4k/P1yem90r4+4ry9fyN+PAEu1wuM6uvdImihRipobVrJL2ZDsCNSOf7CN
# DATA UVg6x6YzbJ+iRRsGh2aIGv6NVq08u7pa27+6KlY2NS0KD4ojjRwP6khWOKmbbtr3yy58jrzbfV8YBvHQat/IRuPN7ARPzg8fjDcn
# DATA +0C33xaoeuiJ9Rp/whv85SPpsjvsu7ju7AXrGB1K5kUl2Tkd8p/BqtgT+xmq/MQBksCLVe7FR5RZgFWCBlnuEULJIGTsR+Rp/PGz
# DATA p6SsZr0tQTg9jSc8lZ15+LJmbJpnvN/O7/VNh5rpmSC6wp5+Gfbw9vqt72zvrK/dar21s7O5TV/Ckr62urqyQFWt3XgH6lvbeQue
# DATA pvX77VG9192va0m23j44yaoPsv3RYDBOF25/d+P291q31+Cbt9a26RsySI5Ip56T8bO1PwGxX6zfV5aWr8PuhvNlnScS39COA7Jb
# DATA p+RGuCKIGi5iNTuAf0Zpmi7AHtpNqttJpHejSb9OtdXywcH7yd51tBky/Ak+AIrYfOWVEtzvSR3liHo/G9cn/e5DfUhfYhPQYZL+
# DATA txwJxMuvvCIfvpx8kMDVNEyq6z+CmaFWdmt7+PaVV1KrIer8SVKtzu6g6LoX4P9nD7ODpC7uXMSWkY9kLT9OqHxSPUJY0OxkAILF
# DATA 4eH1dAGmYs+eRVyZFqUVL/lANForNyp5zs/oo+YsKVJwkMrhv952wMejQWogcRAhgxFx5NugWXkeulwHrarpl98B+kdJvQiyEllf
# DATA kPEkTjM/JQcQ9Ph4hHJ6zEcaz0N1cUlTUAWJJvWfvI/VkwvD4uDVK1cqCXXFTaV+ko3bCH0HI1bfsauDGh+cB7jQRqUBqn6B2mUM
# DATA PUySsfoY3SIQt/glEDRJAMdCPA12Ee05sbi8PO+gRaGA1rVH3vjhwYwZODiGJks0eGXkfNDujnkLECtWUlGw3ZNsMBk3lxelY3gd
# DATA 2jGcTkZtQtcAPuMdwjti3RhcC512D0RUSylNlWgXTLxgRU2tKmBdtQUR7bWR9Q7Rp7hH5aihGDUsaDBW1LV7Yuko8FIoAFgdv0lP
# DATA NGYP3FrdQxRAsil5CglRBErmdfQlODiGCmpDuN20bt/UEpwk7Opi8m2njOeh9O1msrSytPjq8txHyXZVCu8x3lnbVYMepuN8KasK
# DATA 6mas3hjfF1HhZ+1DYQhV7vEq/u/Ndbh8khvrWzsb39m4sbazTk9rl96gf0FSCN6lFdUkcZ7bzvphM8GAfxMOJxiMaOosI6EyYz0c
# DATA Ku0H3oNwEdTEqSnPe7XN9XdaOOzWeABCwxb9XcJOgGBRLtc63aMsV1NAvSa2GL+E+xx9GgTcpyUv4VYj5wEk8tZ0lp0aaoI6Rqxy
# DATA 8gHX9+761sZ3vt/63pXF14DUw5TBJr/xFshDzpcgpXRPJidWBnL8dufWtkQR4Z/3l1rLEiDT7sCew02MxKAGt9ZgjC6/JbxfhD4w
# DATA dTlGCzITCCSDQfFv68rcECvhtVGbgB/vNjyU1XHMQQfhMYQTUNMI4+ujL9KgXyqlS8uv1hbh/y2lmrM35AxmoLSM+B0PS7Wliu5W
# DATA 1e8yZhRv58BbPijws8FOqGl9MGoPW9yjEnzBNgzgnxTRaGqBE+sEZm4yKlJ+mDvG2Wv8CdLBYZaNaJvtd/vtEeyCwehEGHS93/Da
# DATA URu3uBk3MwgD036ITsUORCA6ZWAI3U9UTicb7Re2S5XJBeX8+CgtF7amhpBneCv0Sofpd9d3gAjiSawv1ZZQYHoLpqmRnKnZOsdn
# DATA N/TSNpKDHvpZoWQF/4eJL0lcKZenzeTy4iISwy4pzrkLQITvl4CJVUaO8u7SHu7R1cXF6bPFlwmDFzmSoZZURea4sy0Chy18bKAP
# DATA pi99GMkszx13TPcmosOAWzTvZdmwVFs2QURuQV5Ql7zZeeRlNT8kiP8/JBb48FeckxgFHAzw27mxSX5RyLfXfghsLAEkAWGqcJPl
# DATA siR9+aMkBEAi+3OV9iWkuGgW+R1n/UJ2hdjdKtuCFCeiRAi0RZaMLijvovMXtCluVpfwfAkb0BofDGn3k7+Z8But3mAwRE8yDh2s
# DATA JMjYtNAyhNevE084S6837uWtdqczyvKcfVlSlDQas6UWoKsJ2bJaqKscHAx6JhJPDyiesMZVQOjCjvwdGSxz0/LtLLZIb5VDChnF
# DATA 1UrOYp+cK7/twBnGMoCpmLifECvxpX+7fu1Yu5wpVQpn6MciEe3FhhKBcQph8x2muw24FpynDnsYzAOKGs4U69BaZ9tYh9DtkjCL
# DATA h+YiaRRMDfVF75Mewf6h+CwH5jDl/EP0+EwaOL+OIilefvKAnGLtDqjwVOYMLlCz/oavnzkbYuW31giq/W9S7tSQBICUnFrljyZt
# DATA UnYfggCr7PGv4Bu8egwBLydnZ0pwXV1eup6ca6cJKI6nkr/5h0vJD87sjpxDe2+UGuw0W37jlVhFqEZgLp0PNs2PFtLsI+/4DYRb
# DATA wzAicG6uLU5JoELSlcTDPtXqu0cJZUZ5ggkMnSxCEjX7c+Gw+Vioe9Y6Eu3J+Hgw6o5Prfknllb3anV1hc0+h6mZXX0oUkti0XMx
# DATA wrXhnQCTt2BtGHXSri36O8YuRceuoIjwN6SYzkmVYasoVldXry/AAi3MaD3WnFM/zYMZb2HbZ2ZPnlOVA7b+JP+Q/KB+r/Yg6/Wq
# DATA hA3Fmi8Qtnq9rH+U1V2c7ldUT9mCDoT5zNWfSA+c43k6zEi3XIfT0u1bBbp5ex9DIFhwg55aL8fIuJFj4yuTUTdpri6u8ks5H3oA
# DATA dWvfryxeS5S15ExvmfNXRtmPJhnqG0ZdOhc48+ZsMOShp+K7bDbK5cTdJ2ch4aE5BVqnr7I8ITmhtiz/rsjKQJFRRt64x0BugXd9
# DATA P9PDnrFl4Ex7W+bM70DBnvAXH3thi+CRuxpqdqVu03/ryxaaFQq+Ho669+G1++2M6cG1W545H7jt6pN8VIfpG2XMUtSPxyc9fg/r
# DATA PqBgHvNJhixli/DvYR8ldfhPzfqg02kdg5QDk/q96g2WnKuoB6/eYXMYcCB5v3t4mLR7D9qnefDVFuI4jrJRdXPQ6x6cogKyezCW
# DATA AKPqg+OsXz0YDfJcnjjV6H38g39I6g9xAtCJv26fs4NeFzFEQCBr7Q86p6y9WDRH5Wg0PGixOoFFODgHi7n3HoWKae+Ru6a/4OhM
# DATA Y+Coi8TAxY8jjOLevVrpjZcskkJXUyfrn2L45fX4CfbOO/6nzqdeDiye14UFNnpubL57tXV7fee9O1tv452mu9jqDu9fbWVoW81T
# DATA u/CNO7e/s/FdNCxT22kHdic5nab7o26HUfmyPpEjqGIVXghjbD3F7OvESNtVtAZDyn51Zrv+9bMxusTUuO7aERwVWHHSZaqK0n57
# DATA nJ5LVRr458z1p8OyVRkNfLKEH7gZr2i8Ig8ov1PbuI8pq7D/nYry17XDLubwLJWhWI6eNuCyest+kQXQrapQgCPHjMPG5v2rDU6u
# DATA xmEOypb0lLMkU+pqSeIi+Qe0tzU7nnkuoNCDyDZBB1TpiBUzi8ptjoBQL3fDb/c8wKrBUHmLqu9Z/WrviEjy2VKsNG482YKct0l+
# DATA kCOaU97enhrhyIBa2v+b8u1V8y3u5UjRh8hdtns8Avcd5X+md7EmvfHNdhe1tzcPfimNVSzzHXjYzjxmFT5mXDf+9SfUrqcQCHEO
# DATA 7ATGIrP35UQtHf0ZnRkVLUQps51ZUjmqpMDlJG2hTiHchJytanaxaKiDnLGnlAyEZ7wq5+fpbPHV1mcVRLQ/0SG6RZh9sfQYOr1h
# DATA UXoMPDXfhA/ybCQ3p1XZCrSzfP9lckkjElvkNMuTb9fhSUOeJMTzbCmNEMmoIOxE/OSfkFYKLfHPfywAVARRNcuFFkTJNnqU+li/
# DATA mq6XC7Jnqw+jLoJWrewPSTKk5QepCjjkUX9lCZ2mJqjqvLiVVG6klNs690OGoj33bqOL3EhiZAyT6JogPnfqolskP80PxiHQsjwO
# DATA rpCI6yaXLPTTNA1QJnOKUg8TmaucFlI6cKNFTxYvoBf2xz0i3/co0O1erXb5Xk3Jc0J6yU+KdErjkcLARyq5mMY0yKFrlnRH+WaV
# DATA px0vPkGyEpIBSY8+9C6nPHF+4mHti64QgeyMR8FR0v1VzIC1rUN3Mms28QhguGNAueOK9eDIhkzI2TlBDql+5BbsIS27vIk5LneV
# DATA TsW5BNVzWMTF8Ct1zRZ9ffSgNb2C8Eyq8oiHNaZtryv/drIYyRzs98F8GPQOKojP7AXO+u9Nfwpj8NR1GuONeHp2zcSiry4a2JYq
# DATA uuYpn9kzan3pDzWsQW1IdkTX6zRlWxpCGp0zdS84QoD6xMgAQfsxnpogPNSwGskiuopYA4Un5wuOU3SEqRdHatXOjGs99JLUJxaD
# DATA CSLM1EJk38Ybi+4o5qQw2TNsq0dkACDrESlHgYv6iG1NBBlICC7qJo+RrDD3za65p3E6VccWiu6c2OqFg6540mAgRZet8NXpgpZ2
# DATA X8IrxJmu+HelAiZEuD0iulbwW8g+1tif17kt9KinrbGsrdNx0wG1z1gwbnjpuTkSxWOZHIf7UGTHxC697tHxWIkGFbmuWqjeakow
# DATA PDnvwXNy4MPv6tgDDMxgFzkCfFCFs/GBONbV+a0AK8lUYAcGk/FwMi61R0cTDBmwA8EDPwIJQOJwPPlRG0365msEOBvCKLMW1ytW
# DATA RlT1qj/FpWDpiuWq7BuArep3uPz6wyFmDJ/Bm5lThVbZn7scMx80FJF0d9HhxIXIkzHRSqGd/BtsTyXGkTbzcQfGWUNF4bBUXtAL
# DATA xHugRHL2YRsjpJGLChK3WlslqSe6NPwNxX3e18X8nDLGeIQtt0VDMw2B/FkTt/JwjBqaiL2b3FEKPxkONHXYR8UqCj6VahdpRNru
# DATA MfCkXDvlqEYpwhFS+scfsw3/2ZPramTM9Tn5M40o+6A96rB+SHqsWjfv1IGHBSUDuOU3LudtN+0Oybn3h/Rf0ktQcYoFPB48sIej
# DATA PPt0fbv0F00E/4WUj19SmpSJ8v7rZPfFydJ6SLnPoPoJAhHm4hCofzk4ElxpoXrOnryizSKD4KoshYDXccvaqJe2ye92aRh7/iYu
# DATA zi5ba/xNFfMhLV3BlFa6vhcX7H6f0N38MXlo/CPyds8/ig5MaQrm3MpFHSrYqWEnYNqndMNac+1PUeYDM2rDzLzGW8Pa06xwYxEt
# DATA HEP7AOl0C77lASynxTO6tValPKofPv8pof5+7Cs4+hlr+0harIW0RDfWXDYC2GfJTbrOrD7Pd2gT8bGvJOLNR9MAx5Cvx9SC98Lz
# DATA WEUHsTbyr+nZWW2brE41cfc7P0c0sNLytQoyqIvlIDTJj5i3G5HQ5KA9OPKjMddbSVZWUBC3iZiVy0vt9x/cf6N0r3O5fK9m/wO1
# DATA CYWRAYf5JbguzHDjZnCj57Uj2DRD5JbQt0vmqmiVq5RPmnWH/vLKOq2jKS5Llq9dRl8mBSa1XFtZqS1dNsp5i3eJ3Uvi/e8QUvsT
# DATA 62pxhitMD2sEh1fHeAJz1naTlrx4+0r39UfBibye3F7bkT33W9znqBIg7y3mAOCXYsmI6ZqyPSOdPQRm5wFcK1WV34lpdP9QhhA/
# DATA t8XDUR8mUl+gbfxcDQEePnEVIU80fPmFDp04iEWRpqYoq/W3eM/py9IcIOGp8c9eHjmrt9G+fY4Y9KTVQjfV3AKdEi00NRC1+cSu
# DATA 6mjr3X6OvqIp53yAK9qGctDgK65mvyDbSZHxSGzNcxiObrLhaIa5aJ2kP9wRrsVntrFIf+nbmcKiG1MNQhfJwCI/XqAatUxUTcEe
# DATA +/+yQWkKJ1NoEnBMPOyv+oTi9B7j0aXiT/HG1nAcLwCsfD1xqrcIg7Y9qLQXDFSP+IRKAPYzyuEUm9yf8axmNCUCaIFRQmhIEcEc
# DATA 2PLJeICzx3fs4PAwLTA0EylEju9L8hSBK7SvZgG+otBGooafIB+C4Y0f25jzn5GTWyRS0YMRioELS4iLk1m6klyannxrd69sxfrQ
# DATA mPFywAE2QslrPpcAcW3wMbqj0bARjUX8uxfoh/ZKjlSn1AQ37CwHEZdxrUbQgauV5O3slJ3IMZaAfH8c90Yzif00FicbNolO3aWM
# DATA q3QtMBm3GH4iMNZGtv4pbLJPycygZ/J6Uox0Hj9RjOyq02TynLdzjlP5RvqY2oD3/XFJmkOmPVmD89OYDofHBmbPLvn8Z+gwy2E8
# DATA p6QMgS4Guyjuk8Ik5RDI23EpBjSqTekaaU2HmKQ62qWZriwuLrLZ/eFpUyMvUYwfe7lTaR/qogCnzXtMjvjQwhK1QGcBSH+LEBCU
# DATA vz0HBOunfBLoITnfUgBmqp2xU/sdV7+6uqKedvv7g0m/Iy+u8ZtL9ie+t7+OZYy7/HcPva4YMmt3yY5fjIdm4v59LDtDQugM9XVD
# DATA y+xQTKd9x3m/5GZ9ZUgfMg853X2pOaNzvyZvIopR59wPlg8yad0xLYTnljzn1eCb8jHrxOyhOovx5xxq1B/7mxpKIeCS22cv9lVb
# DATA CazjF1mxwi5FIhVNdqbPKH3aE9aq/Fm6a7qm0Wp2KQ4llqhJYqD88xs5uWFWHMzoxE1wSqeVqNu9xKY8/1mytrlRcdbnKaJjMKrp
# DATA o+R7o/apAW74ShI5SVAKwTZY0KTTT2EUXaEgC9ycITQik5r8BZZorfejczDtxU900HOk/+HRurY4tbems1Bwno4VxDzMudF4wxdu
# DATA PD0yTrVgIa7MjmH6C09+LXn2z36yJcd3TOI6cKfq41izsn25d2UkzbePCKxyr1CrmGkNhL7W2s13Nm67uC/z0TuTvyXC4Btw7ADn
# DATA wcO7LsbbLgbO6Q2OjlgncWb5JqN+giGUUaYZKuzbM5AhHlbRDRwLrSwS/As+oqLw6EoqPtaoFxyoVOdAw0boIZVO+j2UDvPxYDjM
# DATA OqRd4eYx9Sj/FSAwFbooq/wKgkjZsaGEz4NqJr3uSVccpvsD6e9Zmg8OsWdLi6vXrrx6FTp03B51zIPz8/P5EKJBvlDOTjx04QKb
# DATA wgtm/fuMPU+I22ZJ6wnGyt5Py3tR/S6FczZ3nXg3CSxqECcZ/+z+oDc5wYwBgr5Z5QBodq1HZ3oDysmo/nmjDqtch1HU5UFBzZ0M
# DATA A/Dy1qDftEEjO/viid7vEDgepZWXLLTHcEDHx6fpuYMnyWCgsz86j3aDXx8cZ8BanqVj2GGIvpzeeOdmdfut9Vu3SAk+GfWS6mG+
# DATA TdEdjXod/f57yJTj1C3VuQ7KuUE2AZgT8nVfJIWfWJBpU+cMhTkedQnl+SpzoKNxa5iNuoMOn4XcBsYMaUqASokYS0MM+GPswlQT
# DATA EMsGhVgkCAEV31oaAK6x9FoNWf4X3GTs2XF8QvEdzfTK0vLJPtemIP5gjnf+Dod5d+cGrqPZX6qHJmrDQn+d0tw8Czg8anVzVLqf
# DATA JtW7ySuvnDk4eudJteM8vPnmebCYK7PWcnnxvOxE6OUFc80nRg5O47Xacm252u4Nu/3sbxgIoNHOFlfbVxaXV7JrnYPOweHVdpa9
# DATA unpldfmgvXItW8quAD15bb/duXbtWvbq/vLh/muvHSyvLO9fbV9d2V9eQlPZvOe2aGLFGmN9TzYlMf7AscO/+BdH0qJphSG8+CnQ
# DATA 8pPsBPZMdUgRRfwugyM51kYkDNLhfuFvr2vyD8Xp+MXhtNCF8eqrr/IrpG7412LhgIq3iYEWrh70COi2ms/RnyFeNn/aLrEQyC0S
# DATA CKVgSh0SR0RRHZAo8aN/HY17KOZ7nrv2e2bgiiEUi7+kGFsVxe6/CJzPIp82FUuBjlHBa4QUvrZYwdDY80JEZ8Ub2oIDG8fZ+fUL
# DATA YZ803ltMbKCHmr9jSDeH/3rKvGIaxfvNd22E48BZfy9OC8I1Cncvcy3Ns0uX+NtdxcfQ3isMG2jEYgYiV+AUSm9/r6g+coaHnEPI
# DATA eR87dzGWI1hh5D6Wosc2ziC82EU//fSTNEPIdWmceqSHGRqxX5br34wH+15XIUXCB7xcriHCXGnUfF35SmUPu+PSqDZ4/43FxlK5
# DATA XDsgm3ip7JWAV0X0y6EyV2ZRmaXlCGOx7DIWckMg7cEjjrmjvNy6iuBYBNJQa83cnXsOaQ/ZCZf1kY2Cs8JvC04Fv20s15aWaq/J
# DATA 1RhwEd+9c3P9zbvfxYGdTHrjLtrVESZkEbkK2XnpNQxAx94C+WiwUlH9WZ90htPYijgXHJyRG9hVzhBDuHvkwkj9r+tXCMZXkRmp
# DATA 4qQ26vhf80x8Muv8r22NsBpXibzOrIoo45dXjZ8FTAdInnGglsl6ktiZw9SfuNbcIOaN478sJ2ZMU8IQKWoJI6vOOvndPcsdhNJz
# DATA WKc4kjTYKURHcm6ZyA5MaqZ4a704Dyu8dNPho7Umxkj2MsbKlM0BzIPaFtFI5LSSBN+A8Jo7Hw2O6vlkiKtDSPqxLoeUG+1RdZwH
# DATA xX3FuiFkr+Drg8Eo0ykaYp/jOrql9uKsDSlDcQ1j+2gvUHb52lO6Cxi2x3pfDqUgtW/3FLhLMDKC4iteknEvx7NadMFbYEZFlIve
# DATA NpZqK0tAvAzpiu3PhWlsdwxsddpOY0wi9qw2dIhhBchfrVMXvzsqRBRpOul7wbm7aK2zj8gFK3zw4IGqMIavgH3ci8RE+ErWSCBa
# DATA dB9Edl0xxKsPI6ZpqV3jixLu8z9HlizT19l5soJEWeG2jORURx7SS6WFv/yq/VRZlPkokieLJ1F4OEHobNh0xK+YlCm6oI3DE806
# DATA wtZlyX7y8JTn4uFp2F3Ov9VIlLEkHTzoZx2rp+ROoRarPKcyUBwLbK757qiXhymGpgLgX0gstJOGnjktb1LYsbg8uG947AFzP+3w
# DATA OhXsIEDKXYTY5X04gT9r+J/VUrnsRWRFk5mrwzdVCitHuA5nvDbAbdO1ZLC5S4HXNln77RjEylxkgw1iXinHTDbDwNOIDReLvQWl
# DATA tqQQbQHHGc69P9kAO90a45hilXmsXNi8C8uL7cdsMbFcHXaSOZ3Vw053hCg8JRMnIp+TugWlmByBOEucDhHP4t++t9NyMl7gj631
# DATA mxv8F6V5sBM14N8q/0JaJqckCeM+c5NhQLmbG1vrN3bUryCZRSWWjQIfmqw48MtJYuPmYFLgJ6hE67QiWhh2TrqgJxmlLDAFrfSg
# DATA gYuVdr0hR5xIB4CZId0LMtCStqGPLqu97t9nCMfb7iyEblZsLm6aj9DNplOaBoxMXLiKPm73/AQE0l3dtDJOw5RwY0Sb9WimoHIW
# DATA zIG49qFSoAWsBsrTLS9fkpsEMVf5jhsxfzm0dUdpk6QbjEx0c+YusOIBpBNuXr1G6ML7IvkTLQfoC+VQVKb+C3jJ+r5yOnuYCoSN
# DATA Am5Eg2EPgMZR7oqCHGoqtbqPzTE1qdrcubMQkQ1j/PxUPxUvwc65PsROgvaAyzizacj5QjGqgEqXFQ3R786isHwxqKRdegYNSVTj
# DATA 4pLcKqybLsq5P5yYPtvRW0Vhh1TSJC57qZlMvagL2YYg8aN12YUdxH5ESpcvCFPAWmadWNwED/ySYxH+KLEIX5Ir8YfRyGcKPqSx
# DATA o2iS6MBD5V58Qjka7B23n8HKA71tH46Rn2z3eoMHoROeAoCOkRAbJmvQ66AY+sDb1txI2VGulahF7dEwrQUb2pZXN3sgaYCD1Xfw
# DATA qmOVBS4R/5d2HYXJFBTaOaa6kUQat3Mn4SaH+WgszH1mgiM2Y5PPO2eRzH2xTYjQGD1BQHipqSc5fgb/1MlzYmJJgiVncE7qdADs
# DATA ObAGWae0WzrhlUanZQznlp/bg8nowH5wM8NgC6Ln1tOt91JJC06RbZKh9h1qDigouYyrjctydE77t6V7xH+YHSy/rc2Lczka9DAH
# DATA arrf7XdE10UsySCvyUJLf9bfub124+72Tmvrzh2i4eTGoHUR0FvjIkPqEK4ch5SSlVAXrapX4qVuuVBxf+SiMyMTLyF+S9gDapw2
# DATA BIB6pqDJ5QOu/lvJHYxtGx9n8H+jDO8J5dQy7LX7IIqKakBaPGmfJvsZIkBmnVqyfj8DgV0ly5QKqSQFyLf3uz1CKJHseZwHi887
# DATA KbbgziD7IVJbAvcaD4SmdTE8aUFlHGX3IF6jPzUnscpSL/ViThnjhqUao8MY0rupqcopLgOGjitBQruZ+pAQ6JLWaqoKMKUjxTfh
# DATA 3jNPV/bsWKb5SQB/vbyn9g/JGCBZ7Ky3WGa5s7Wxvj1nfTkdU+UHxlUveYqxUdaDY3ufMlBTcXMCaupdazzgA6Xyq5syxKkHH3bz
# DATA 1lzfusy9k6FOeoVriz6m6gEl1Mzp0l/mEHI34PqeMZVWSeFGB6K6264eIgD12coyRl+7tSEAgtTlPF4i9i2+ArtqofbCtQhPMf3S
# DATA +9baRUzoAzoQI+9o5EbsNAJhJ+N3IfSKa+G7zcf3HbF/olz/JmxWWAsyKN5oD9c6Hfnr5mhACACbo+79bi9DN7k95wr1OBTD7ZHX
# DATA fViXd5iAztgXjeK3G8kZ5UlpD8u1yXCYjWjz4dRhfEf3IdS8ttlSScfbQ2rNE4Ew40RAaHSuZLhrXIAyXATsDV840i/8x1w29Mu6
# DATA aiKJhdWIFV8kFTV19ckHwPIbG9P5/JTAboKmsriN6oXbgPp5mDPnDnaoRcmLC0b9k0P+xFTQ0NwyMsjxU2ZwcAsMBw0yLqBQLzaE
# DATA NGL9wtSklpUsWjC0czXw+rd+W4i2cNdymi0iLqEKwQrzUaA2czvlSjy8fq8zqeEutqrx66m1+wfHkWyIGN/iZENK5sm+9vwTyVbJ
# DATA rsbkW+OGJYhqo3RBRUR5Tp0DXoXYggNoJLCDStCnRmaOF/FAPoLdh5EWn1rRIMqbOgCjfKoe4gx8DfKfTVo1Z+qN22ZqBSXnoNdm
# DATA xUFEQ0GWDv5SmZbsTy1RpdQxrHWo4qJc6XYJIhIIXGM9xM0ybo+OONMp/2WrXK2itRGD4KR1tq/Vad3m85/grpuqrBakdanwUPei
# DATA mMOxdGKiqoGi/jUplTQTJ7e4I4sEIEN6Xvnj8gztk+Kr8Z5+OC7xTe6yj3ql3WhG4awJvJNWhR4I2A21zfgJ0g8XlE5zbtK+7HwR
# DATA uxyZ1i5AIDqMysDbSlBT6LtGnDcs2WfLbEZ1VLmce3oFC1heefZOnWTNTfjOnzjPlBQ5LT1wUX3bkakoxebiJe9DlmTJD5FnwFJY
# DATA xLa6UydBeogTLIt9Si3vtAFyLwcNx0GOC5VMBRGqvxemL0KVNDXj21T20kIg4qg92iiAyQ02qzknkW1bLsbLs5SrkdOIO5MZZ1XX
# DATA XvyMT503dPZ8/iFcW49VIjNkjTl+7CvCYPcniq8EIft0pVFyI+Gl4f94+ryulU0ah2Zim7xLaVzKwDpso2btOJNUtriLSIWsrw2y
# DATA 0cvfu+lGhzw9p1rqKTMrP8c/y2TxH7Iv4K546BnSWtFseZzAhorlgwFmIyThfTdC5qZceLiZFC1u2nTOXfzo5VNQGh3P1Q3keA+p
# DATA Xs6g25q8CfYcToY10oIL2UYLde5lZXk+Y7LSSJSuSdFkXhehiOi3yXuoISO2SDtuhV21cnumYl2RWj9Th1X1uYPaiHUBUwpnO0c0
# DATA 3U62jftwpz3a6B8O8IZD17ia/LbwFVtkp85ADJUMtiU0GFcSzOcJ8q8NtzgYt1G5Bh2hTLlSAnrXMsksVC2t/dMxzdgiLh1WWcMY
# DATA EReuXB4mrydLi8urly4t076gZuDR1eSSeh4jAThG0XFJT0ySX7QNZp2c1GN5+zBLKITLzs3EX9QKe47pMbEjBucQE8FgzpGHhRNE
# DATA AwrnUxX0GTby8gPKYCrWJb1Gj/qT3qB/9M00rCovajwftkd5Vti2JFqnQglnQ4Hbhe3TIL+T8ph0nGa5TrpHI8WTsRhFXj0HY0uS
# DATA aklL6NOXtU8q+ijg6rRoOZvLeoOsoEED07Hwi6VF+J/08eWXX34TJybhxDese+0NjroHsMtos7D0mzwYdQliqdsfD2jjEGADQkjc
# DATA x05DN7IaVLbgcJskeNlXrTokB0Qrm8nigs4rqs7gAE55Cf8a7P+wqYbHnoKjD1IaaRfOaNM/xAQNItPiqS8zlXA1eM00DvtyuZks
# DATA uWipbU79zBpBqqJGMjjrvHwlBNfyuj3ReFzDr0FKbe+DHDsZZyyqprVaStlg20H2S7OD7vbpoPbDU00AogjjhA1zN9IoyrH0opuz
# DATA kKwYE/2YUdsSPWHwSDZ3eUqv9CbuxwgO1hP2RurnnM2MBm4/et3axUmV90xRDywyF1A1fZASCqx1u+FIfeq2xTyDOJ+lS6w8jU2j
# DATA Lbh52tuooDSVJGf5QXuIFAC2WicqjblTJosXNTVbUzgNHv1uXzPxhlMbtk8RNM2jRNLLCBSYPQlugvnFRURIQR41FwyUSLr5mVo9
# DATA phNwJq1BFS1fjZv7U/qB1+3xZNztYcaD91uTvH2UqdWsHaL96NvODr2cXF0tun4tdCo4HYeH3QPM9YWp8d4nIgts1gnDXnsH2qb7
# DATA UflT3cpyHdB55V6Fo+FvJHPABTakymwOX57A+TdguOp/30rWHx70JjkVxkTUeICGo+w+znTSmbC3ijr7OXtVISeqLhB2y1qIJLfG
# DATA LleclaW7IH24nxJxZ0C/xtTNeHAMG6BE62+dCfL2++tkcbC0tMSmlMXB1cVIIgM23DFrX7T1TPJvXTp+3vZ7mBTXsha1QUbsooVG
# DATA PqskV69cWblakMtZ6A3VUpyiuXAlH8CMjUeTPq5GpyBHNc9oDZcmK1FD8XJmWqpNMjIVlJX6DmF/HJcir/PaYX7aPyipcjCJ/YEC
# DATA /dQgUXCDaUeQ4WmM67H0x2rbOLQX/mZPcgu5Fa01xmsM3U5QCJWDguITpXytisd5FCt9k/YjVo6mc8T7btpvNzbX6Xk2GvnPhfvp
# DATA nhBWBJqk22hWInj0UWkJQzpV8fe7vZ5VvKbBU7V3Kz8nyVAmmfDAoIg2EDq+iAEQ/BR+0oUzrzh6EsutcJ3+waMPuwy34GTkq6Ok
# DATA S/IyBkRPQ7W2iQelTonPrdedbvuoP4CjfpAzMKkqDE3x4Vq6unJttVzrZJQiPZ2MD6vXMPIJu5ID+8jJfdNoi1iJ36IOOVDlHrS7
# DATA 45KCwF+26IfQSozXujGY9JizOgTBl1llJBbE49ljMPpG742TZYimMfArQr6Nm5wT7i690e6T0AGXTu+UDpZ191zXzg7WEQGiTlHu
# DATA HQVSR30JpSW90VHr1MuA2mzyAzkpyusZwwasUYruDRvt2ZuVNvcB6trsvWGh+w8HuGvid1vBzrJfBWso/sf99jA/HtiHgrSk0P9J
# DATA v+kmTOB8GlyoWUCjbOC1safK8I0T4mGylgh+i9oWJ+33QV7kCxOBYygHPLNu+zBvGN1K2+FHE2CXoK6DrDtE9xmp72BwnJGyUI2t
# DATA lmzB3BHo0/tZNmRWObLyvfYp/BfI8GBCqVR4JAyYSwpmTBphE1cDpqsGqnR3e3sVdikWJmze/BLqcJlOOdi+ujNCLDR6r/gVWeq3
# DATA jY7A0fo9S2w3YtGV41TbJrmtSb9PPFBgPPt3DWmu0c2/QlVqofr5a8dOKFhKljqW0sWI7vWTIoQiHoTtOe4ZRUUHaxUmZeiethXi
# DATA T5RbJEUzC3z0UNho49b1kq3LFe39izmRYPWe7dvCFPyCMAYUyFbUyurN8aNpCv7UzEREJtBSgOWMZqdMKzqpLp8BU4wf7CpdJOxy
# DATA mnJ+6KrFXZZ8qreSUfzi5ItCtsCthuvbi3oTFM7qHym/w8/nmD6jxwkm0XIOx2nqSLZZi2g65yzg0VwlNdZQmLHlW4LknuZGZO53
# DATA hiCmk0SFAsWkmx8THUza+zlSu1521KaUzRhk41ZmtjNdaMxa1RE+BS9T+JOkNGFZ8lpyO8O83PkD8uUhagnCPrp4+PLWlFtf2+Vp
# DATA oMxpWEa12OtCL9Z/DXPWOEb5p9HFtWw619kZCgE7vyJ7mcDVUtJdgpT+cAbSfVyDp04RKaPQl0rpIy/JHhod9Qb7pfRSWvZ2LOry
# DATA kMPCPAA9XLNSIMyqtAIOycJ5K6k32u3DzUBQnjaRU/OFEJr2H5Pn/0jeEX9AZ4jH4bw+jR2aKSpFrdXAQcNac95va4SigmMJtUjD
# DATA SOpb2xRgKXoLB/ybKWY+3hGPn//s+U+VmTDm+EJ7jDYFOUu7BNmbABqQJ4sHi6VmYap0jp5F2qcgRmOnUG8y3Tpkmgz+s/yZyhXi
# DATA LC1H5VGmAFxHmYYEkGRcNbpRHPugijpGXiX6jXNmmKdDWQoPjqCnW8FrqFzpDiY59st6DJQM1SqnwYki1hA5hpKp2fZJ4PdxHTG/
# DATA m9P1jgu3JIMV/5IuwyM2TLpKu+5Rlo+9sgzyFSldkCdIsRZXV89JoMAqpx907yYkOH1F9wgWkwEwOfEukNcv2WsULd+fCmHVWLm/
# DATA RPjLYLujk6A1GRRISfH2hIxXh3f1h6M2gX5FHldVoqhzlgnVqvH8cIZi2rj7k36nh3iMc7tG2r16afbWr6NKhKe0cEb/2ZuWJ2pS
# DATA vua8I8zOPlWZph9zojXrlkIXDvIlwAl1+bxnjygFAVbzE3qmlsHCH0XAT6roMTqlmWTykvbgsZv4xOlgfIOpEypbyaLDcGrwrxZv
# DATA Ua8cs8dTp+pf50ox58zNr3S2Fhg0pW+AF0J/5TKyN6HOwDbIazqUrG/n+kSxkvRxwKcRR9LFxLaWYhpdlZPh4AHKfYM8x7gxZK0O
# DATA 2iM2S/SzB1ZlLCRYTpfJ5mS/BywYsTwPjgfQghI3lemw3T9NRPeCUQc1S6PDtXQZctlCfEfWFxMp0Ma1GQvi6g0zEdwrlguE/ZlE
# DATA 6VgNUh6+prhXU1RfgzSb9Kf4zqPuAtM8ZWwyaPgWCAplIi0XTD/pBrG9Cv6609q6eef2re8nH/AvxbnrB7fvfOfOrVt33nO35DhG
# DATA fLXa1DTpZS72lSjWl6zTsr9kfQfpfFsg6YP0XJJLRxD5G4Ek+SeFB4nBfNgbnJ5wJGlRFLT3zUl79D4J/umWqjj5fz78NTEiKrG9
# DATA 8enHs6bYNThg9/oCqiSwRyok2Uh8VtrRYqdZnX7UNSnrBNt2dlPVFDvCuKuh4sEpYbe5I/3EDvhaOZcRJ4QPfKLFuzX0v+N7mCaX
# DATA Y8ML0e3yWrvDeEB8QMwhskzTnG7arFudCpnMJSXnnYBIxdJ/ha3GvhTUZEz4RH5VtPiws579C7me4WpzqomP2QUtDCHGwv8DdgDi
# DATA Rv9ESTfW7aK+s9v3s78RtolkDxMvugbmXthNE/o6IEh2NxT2y95erFa4Dtz05HBbfU3+eZ9YAYfTG2Mypie0vOeke9TPrTB4ms/L
# DATA aAtJ7NAvlGeIc2d11FektpIBV/U5enLdw+eniwjXS0mJ6hxSWmRKRobXfk2sKFbrOAP0IZ1g8UtEkHvrZqslKikA3ZJQ6kvKSvkh
# DATA K3wUeuWjsF1EuXwCBDxPqr12AJIkru5/hIKfIpcAjcsnNJZKYvwlKcUJdo4SnWBwKEFdSgjRY9pOOAtPEpVN7tnTWthgynvR4K/r
# DATA b1CmeiqVck66R2ZHs78ingmFJ1gOx/J/UlqZrwi4/Wde/AF5wUKVYYUMpBbWhp18wtvSj2WAzRnWM8qOQNxB+SE+aD6tWAX52h50
# DATA oocOHiasPlZIBcmQYqzI1ii0Ho/WBFa0akCB4gd/LxLLZZAIKxHoTo3YWB228/zBYNSpjR8SkKMFHVZRKF8VBuaqyCxWRJjDPxBf
# DATA y437cokb+/yEIqI+HRomywmGD4gk1WMFPTDTJfyGGO3Lbgg3UnTVMIuvhYoULwtjhpq4bv+oKSa0suOGSoTZ161wKiHSM4B0YGdB
# DATA xwP+nY1b69s4wwGza4ZrXS4R6wgZ3clM7Q6ZjbUyG+61ohvFdQJ2gLx7SjTp5C97Twni3X4nezjjznn+swpSnR8nxiVdky1KvBEj
# DATA 5Gm6ZycwlT1M25ORLhTYqmMRAjGjY9xxzYFDd2pTC6Zr8pQJFA2KX1sijLIWmhd68T3LITWTcRwOKS74E09koqlCgu70hFfRVOGw
# DATA dUWoV3DWYZ4fEbzwI4d3M5uCmJmCesvuIhfmcaXrVN3lVDMzY05WF9OGBS2k7nMOwN/z+bDZvSvmicIJxen4N3cX4ZU290wIiKen
# DATA hjsiz25vcDY5fKfA64goyFE2q8e/4euZ9vw/RYCmG8LIHGVz7Ynp+8JCtPYmJmhg3s3hb5Cgiche4cY8js+cdDnBhl0L7s56APEC
# DATA V3NNhFo51eXdxsqye7PMPMNhTBavf/Q4ywLzjpj0FUBCJ51VqbUBgnFcYLnn2e/xZeWdHqtzrqNuRl14yK0hWuDOdeJdbR7uj6zB
# DATA 8u+KTyRR04eknaKhJfTRE5UP8NnTkGdUrXw7rPH1Ohu1BNO4eqkubDTuUwrwcXnLaA7CZ08rqI3Sujv+6umzz1mzz1LTk6hWLuws
# DATA MkIyH7+bgx9lPG7Z/UqIn8Z4crJtQvTQ0/6IG8Gp/FRK/kHHoTr5fUI29zeWwPFEJJjH0LfPKG8WDpzTJYkIQZKImSURCJUNH9h+
# DATA pd2Mau+ATVDgA89/rGQhsb2T2lDzKVZeTuFhFK2Icy+0MQ33wqocwkeTU0sO2yNyFj2iv2tro6MJNrVJb7QmCE5ss9UCHrzVKltf
# DATA oojeassnpXQwzEYqzOjgeIB6kabgsyJGI/HCqCwcSDKM8ajdzzGhM0GEIo9TFXabvrH/ZgBR+EWBBCq5entEbDW5jFQlYL1qQ5Mx
# DATA +DoBW+HfRwy/zsQtpTRD+XGVj5Jkae8enloPHJKFMKHBQ0n+EDyXznPXJsMjld0XEYm746qVGh4TM6FW3XqkwOOrVgpqNFZZXhPU
# DATA oKhOvcfKFcv2sRiJK4+uiacbG6pKB+zJKngtnY+/VOPgt85kjBGhVK+lAcUx666yK7OKUTlDRHdZtarida8XFVABlYUFlAvS1GaM
# DATA zGhvZ48XL27DgpGc1orG9yvu7Anhrxa+54Uvfi8bi7ODTe0LJr/Ip9Q0EgcnDIIcHeVNVKpPHRvstGkd4/BUsxqFJa0zXXWitQvK
# DATA m3Mj1rJmOqOntAvhsyrhr8CHbbKqNVPa1C3OxD21SYKhHvzpdSCgbPWEUWXMtitKvLpnDTH3siDObEUy/+gKMMtD8SLQd4LFG3xK
# DATA aWfnbFah5b7oDOFlUlWAvy9QCdNsd3MUjtofKOV7m06eIpfGnNvQ+ZTP/Xy9dHnroMtLizOJEF2vZr+plMgpKYUkXZOukd/OXqkL
# DATA zTSm1Cp+i6Y1I3iKz76UpX+wdG7QXvBXTXMkBjCUr5oC9wv6yAKPNVHNGm/Ey2NvfaaClMU+Rg8R6xCj9ig9fdlTTlmfaXOaj15O
# DATA TW1glxEzenPt9vqt1sbmu1dbt9d33ruz9baCbPIDr2PJ5gUZRYijwY6JdsvyLCl7OcApYXiSYXq53GGlWYoqpQRtQ/pu8gezMFzt
# DATA 4TA8PJnslXb8CXqPKaTx+CJa7KRZRHTTbmkw8LzkL+b0KoXpaLjzoMydfl2VJFjzOXpsMT2NcGsFNfq5QOJwN37X/PW2jGrt/R4p
# DATA 6xBZYj5MMEIeM/BXQArWbt1yscIcg6bKo0iiMSOB2K+HBvqM3PF9+HV9XHDKuL8mM7T0P5oRyUEXcDqhce3NKKLpSTgHZAfBwCgJ
# DATA JI5u2ig7jOYmCA3zzSa6WsRyS85JDdxFdOZOzuQp7AiKAZFSfLr6g3T65rQlIDO9/KCFLzOOzKgZzIyp9fliyoU2u8B5FAGBCZ/Y
# DATA Ar6Hv5cHZSG2XhfnnFqriPJDxQ5MH2ZM9LLulEh4yAWJxlQhzlIESDE7pkQVc4d9kUV0pVYrvW4OjY1b8qIlV3IeuwRDqkk/5BNz
# DATA O85OImZqUsutyYU84L1eKs8zqJiWwNqjhXj2U4do9uHFLh5PGWCfFXzRkhfOjTxlUYvmeHonfP2DbV1ijtrpxkXoQERR4NMY5YNS
# DATA dIBtksBsF+GKSHXz7Tx6Is1p31rBaWT9ecWzWxk6Yz4z0T/up7IVwwSUpiMkV5cjBEwk4FZsA9lY2g7JCNznpw2tkswagecQzE7R
# DATA 3f5wMnZwdMgDqWGMryiGsjNuw/F7pJdxnpIj5AxxnUJ9KSbEyudXtM2mKayc/BpUaq4dNNeRndqcnN75tqsvcsw6poXqtfDccgcc
# DATA GHUqanWDFqNiHUHp1wz7PmIZzpgoV5dqrQU9b/HzC5EUrTpuTNs9qlRpFrdgpfKKklGVFAM394yxBvra6T2U0i0pPa2nIQ2hH/Ll
# DATA jG4Z/brPhVUwUwjhMqkisa150RmUhJJ+n/V1TT/VZa12fpBSayptiErJEen9ejzTFQpAMPDrcUc85P21NdFq1sbW3ptPWC68FrWV
# DATA Y+oW4ZMLxUrTTqbmezlZG/9gmPlwblERNWO/hIqrhi9laNtSmEAt3qTTxfJFOqAsK3P2QWXh/nN3Y+ZaOW3NXDJNPOfQGcxsmph+
# DATA bLLY5ZrjQXVyHc2vWLnUpvZBMveZNZjFsEn+q/zUIBPA3zX2Juuj/FBatHJJtIi+tlrWGZPY4nJQp8635qKT1jkR5hRXByu8Zx6Q
# DATA ZgzL/oJcOimReRi1pztSE0cI+lEaVlSuVWez6c9MVzlI1sUYum6918FwV65EFJEqtyn+LIUUwM2sp6lvLJ2dsSOYnAGzJDLzkU57
# DATA 1/QaUM8riZObzyrmPC8HeqBZef1A7KWcP1TuQbaPdvDS0L85YDodB0378ija9GxfDu9LddHQ+9JcDITOOGpfjlMJNqfHtKbAKVhE
# DATA 1MIrNPbCboZuF51soMKQs7rR/sB+F9k70X1mP7QTNlYiaRKL90u48LM3zZ/hLnerWEdwvE0MG+dcoTOqmYNfuf5i3ILycbCiI6Yl
# DATA R2q6OT9UnYL0hADmcbkykrRymkGECmHqvXlT8Nm4BvTd1CxOnK98qhw829IRg7yLZbmDxmIJ7YrzcDVlzHGMrRnLQ1/aYmKQuCxg
# DATA uedmxpXqXNufq5SfaEYO6GkdDsw+z35joh3IxfmPFCv7Mbo0P52eQSVIB6Dv01mSfdoINrSkPItdtvGbJPZBNB26+goJV4MyNpUM
# DATA txSWYgKvUzy30O++ZL8qxywcjaQ7hLVB61mtO9RSoNaIIsHpAuGzMEeKJolwjIM0ooFZSFW9VwBTLolKMWFTmKWpKIDMZ8aBSt5n
# DATA 69B91EpxUNk0DHquwQo+K1Z9kL/WBWy2XiJmZTtueArSlE3sDeuGPg+XTLxeiqmWUCAptxZInFYls6XHhQVot0VbqdWi4bdauElb
# DATA LZkAJ+qTvfnsHK4hnBeirhEaV2Mak67O+L89/ykc3k85cqrANXRmHBE1B5QJefsmsv8MVWKBpRH02PZpPs5O1h92x6UlZxAlk3+2
# DATA krydncpfmGRA/tSZagnn6W+379y+SUBufs7abyUbpMqkpG3d/kFv0lE4mpSJLW8kfcJtofEno+yHDFvFkZwU1D3p9RJsoPYNT18t
# DATA efbvJt77+c8Z9ElAeHTYWcXFgfoZx8tbdJkj0Nx0hc9/hniFF1qNv/r/1f/gcO338KqF01Mbnn4jbSDSytXVVfoX/uf/u3h1ZUX/
# DATA Tc+XlhaXVv8qWfxLTMAEg7Kg+b/6X/N/L7/8Mp4fIIrshKHCxSk8W2V7ZN10F4FoR1kva+cInceoBEu15dpry7WFhZ1jjPuwC1LC
# DATA 32R8DNcDQZRKUCEBS3ePMMnNcdYbUuziMWUGv5/h28Hk6HiBCml5Otm5sVllZO7DrI3Id8S1I66C6SMaF/DpMfCS0LsMo5HQ36BT
# DATA g75lI4Js6MBNuo83KKI39gfaieTAvhsIBvxhdjBhNBlEY0QWlJFxFxCdfdZNFJCNdGfWeI7hLrI7nf6FCI0T03nww/w/4Py/evXK
# DATA kn/+lxdX/uv8/yX+l07yTPjq9PrCAhyEfJycJZujbn7SvtHrkhaHfyXnFARHx7qU/s2QHtYPqExavi7f/vDB2C6GXMiDbJ8tcWXd
# DATA wvaNO5uUbu8OpXYldPC/z0q7nCovp5PTUDkm/BiCvIFAosCTSiCPyrAXxFHJ+7wh8Q3FBZDDh2r2sIeHkz7DPY2ySY63Y2k0eFCW
# DATA xICC1wpPkr/+a/ynJnkTHXwNuyGKlEqhtFF34mcgYMIErY3p0z6yUh98kDgvXqfU2jeRUy+Xg+/zA5AF8hrQ1SMErIBKeE7Vkw8+
# DATA cFjxub65nCypUUlRYQxzN9qxwVmZnE5JTcgynpbo66T5erQq+l2GmT5fWGgjIkuiZxykw/tdFEFKvLsqlN5IJQdWa4DK7ZfqP9hd
# DATA rL7Wrh7unV07r+q/V8+rq/rHCry49lp7f895ov5eWj5/pV4bZ/m4hK3g/GMOIGviMPfO4FClJn6JNcOYDCjFwvxYzd23k5XlMmJS
# DATA w87AdRPA4I0+yevqnuILBr7rwKHptjFP4XWF0Ar7hvfS9J1kl1c+yChMoatnwtNWaw+7O3ji8hriKN7td380AXEveYD3YAOON433
# DATA PDmXxuv1ZCvLJ9A2pd5M2nRhV0kUUziOFeVShc3RHj1Vuf8wmwkOZ4D4t6Ps/uBA7tHDZNQ9Oh7nNb1susOwzV7S50s9LasVpsn3
# DATA p1KUWAnRkuTguN0/yjrXlVGfuAGdRcwB6eD4Dh4qp63qwXJi7U0zg7CgBVNI+Pw4fUiLGlYPeW/imlUSdWob5tDif2r9wYMSRpot
# DATA LSaXkpWrV+C/166u0j2HHtF0NBrJbq1W4wMkQZ7O2uwgCzXodZKjURuGw2IZSP4w8uEAs/FgZmxE7pwA2wTrQFj1GuGzBmuLLIWq
# DATA bcApvdu4e9oHGuiT0MydRUYerEv7dHyqEtB3R8IGxRZU/T0X8bDmkVeiYPaVroL37hnO+XmFVuJMZs+avPNzZ5mFWMOVVEOOs3Qm
# DATA SwZ33giXrUGEF3Gyehjoura5YWkFu21YzHfQOnfYGwxGREB5K3TWKIEYos5T2vYlWkz9IXSngMK/kZwhSmobbSMNTCuQnSewoaBg
# DATA 0JL6OGzovJycVyw3aCRCFTjT7d7RAA7s8QmM5K1t9D+iPTSFyH5nMNpgshQltwgz3e+QrtGmvMFDdaAOeu3uSX7dBsyHbvFTxJ2G
# DATA VWAfF1OFaepMdx+PgwxgDwYAR+EAQQuhqvqlZC3pdA8PGY+brDWEuwwk533Y8YasYvqwHMgYnkW1hWvJpXpy7lhIpW+wdfkvcsTg
# DATA uxz3Ar6QK0DeE91s2veAdQPS+fpz3kpWo855MfR/6smxSb+i/FhXwx6NPjH2vDiMT1knfwsuZ6sefUeb2s7Dkzjjfqfdyh0g9rHG
# DATA 5gHK8deZwNIAkVYA8u3R0X3OmN7EfBNqfnheuHYE74RzA2zImbspIzM5YM4STUUTTFhSYp73jRpX9S5rRt+oMbv7Ri0f9lCuq6WI
# DATA mZ688QamoHu9mbyKZzy03HTawzFmHcf9WNK8MaG9tYfDOqnceYh5XTHW8lF1eJSWa9ybzaNy6SxqtoBB9Bnucps2ZkPPE1yEtZtr
# DATA O2tvrm2vt+5u3aqAhP+wkSxXZtSzwxDy73R7wBs3gPS0FhH4u9vpZd6rFX4V1HeOVCk/OM5O2jxyaL1U1K1yLc8Qm3qzPWrDlmKA
# DATA DfoWlhamN6XI7gOkaW5LSEExJR3sduAGIsA31LQtz5Rkre2tqmiMCyPocyA3xUENGJ4ukpnu3zOjgywSsiJM3hJ7XGl4IMoleTaN
# DATA ENvzZJxWtu++uX1ja2NzZ+PO7dbOnbfXb7fu3t246RZf29wUx5ZKkKJjSnVb63ehy1SpUYDWkKMoMccF58jLLcK6en4rwfTWpzSl
# DATA 6gDSMQPqWst4KotAuJ99jo8I0RN9TjQqyk8sHCQyqH1BucUNzkiAmRLXGv/q2a/JJhdHC/URrmoUd6fm7mF3fIM8RJIluJaskQpy
# DATA pIxVCPEr5HBJx6nE0g6fcLzaB5wU78xsgUpsN1SUnHx+feEvoP9pmdP/Z1UFT9f/LF25uurrf1eWX/0v/c9fSv+7SXyUWXvlFU55
# DATA iVDNCueWJIpAfeJIWVkHJDBKXilWIKSUV1fVL1QEqb8H+QJlDkDft153X5mN0JdEFRll6i80/+m/dQIZ9WScnQxRvuMKJyO4kvY5
# DATA 7FXVig5BeFkv6Ko5ikVgP9gFkby/yUOfNbiHnXngaBX6rPl9+81bd268XTb5OBF1tsPJODuIBSFJ2Dgjp2V3ZPx+wqhF9H5+76X2
# DATA sjAqsVBtu7WxvbX+3ZKNAO9Awqu8t5jQKZbhyBgTS+nG7XfXbm3clFsFcVNcTDQPGpmh8FRDyBZLCoazRZoquMAzeFoqn0cx6hdf
# DATA fbU8q0emJ6138LZ6c721ubXx7trOupNIga4mmVCTwOqKn8BKO5guOIEPvPL0Xyd/Gj2RLRIt7CQmslwG6C25KtBS9PQH4ULMWASV
# DATA gYW3ay1wp5VOq23MXlcM+axkf+0dU9hdU1L1mMNKJTuIjED9xkEsL65eo9Dte/coGZddFoNoB6NO6aCM+rAVfCQ/gUtfWn6Vo0ft
# DATA r8rzTAdHdxM3RaXFM8T266IAT+kISgQUVx46RqjJZCwvH1CMJEofD9DOnSSzWTq7dEmcE5TDFUUAhf5W58HJNdXJXL9A8qT4bAHl
# DATA Wbul5ur22rtrG7fW3nSOsQpw56Bpu9Xb/GY7G6MCJ7fbv+1Fxfu16bQSRB5s+FDdHA4dnwmJKKXHg5wU8vujboegHNI++tqWnZwR
# DATA 1AYrRP3ewlN22sZkJ3iqMW27P9Oqf7GcS+nuWvXv2tW/xxwI5s9WrboH9As26nnKir0LTbogDxRMvtmeSYoOm4065QnQiKUaIla2
# DATA KDlZqR+2K5yeDFkg5Pc372yRGzuDcGj/dduzyGpf/4k5d6gf9jnmAGnCC5A+qldUF9ynUIW6VQ1pUMcQ3tRIcrPXGyojWCmCJ9Bk
# DATA BoviVqA5gGf4W+nm1G+FLKt+/2iScR4t/HE4ah8R86ELw5WrWyVEdW6NXuLlD7Rh8UVIjjuwl5pqLDoSX3bbtLrf2tnZ3Jaat9b/
# DATA t7sbW+s3U+fW0TrbkdnWFVU1UPrNrTtvriMZAzaL9RYq4TgIE2uT8fFgJDJpI0nfBIEayAxBCfri33tr76631jY3+KYB8YICBqKl
# DATA 9EwIfO17CF+rdzArpqQXu+n3qiC9PGiPOlkH/yI3rxTOU20R/t9Sej1ecnM0AGq9l+hZRWnJ01riVicGDdvjsbf3aUVJQl/Dv28w
# DATA 1F0P0QYqOk9ozhpUhKxgAY2+q9F/sdw11KqCRK5UQ6JaI+V6nmn92mGGhGPGHAncOJBPGSgmPxBH/ZREX9iUqItu9xrcDf7BWjgy
# DATA bKmGa4P3lT1J9g/HSLUPsAOsV0C1KzJ5zUWEqJn038+bu3v4Askwd7vEw6G3ZJFR1e8POqcwmfj55Sa9FlPW9e5hCZ++vnqJ8iHh
# DATA f8pnzqRdj/RLVQw9O+e+1IaYwPbNCSpsa8ifl+g5CMPneprJnaxJXmScJV2Kw9sD4IO5onJtPGC9FnFzwMyZ6WLfzg8+UJpa+v1S
# DATA s5kOyLJMljouVNNL6pXWL6zPolNvDXFBn1m3CnhxrjJJJGcHPTiDavPRfsSxny+UaHOXys3X9WZWxu4mLxtR9np72K2zMbyujeHl
# DATA 6zDwkvRfPVWumzgCUU2XIwPQWEHXVbNiAA9bLTKVW99C9XlzbTRqn9a6Of0riBR5+Q1lWJd/a/IvfAudf8n9COspx7prNwmfYbnd
# DATA xb03WCM+d4/r6WUK1c3ubm3cUKEpqjLRrgPBKZfKWmUF6+LrqyxdEvswWvA+Gtv+EUJZau0UlvqKXRU5WcFn/DSqmaLLoZJAGYLH
# DATA xPw8nBWMdWGmAULxt/GCKfmYp/uCKfPVVs2l60hlyH+JRAYosJ+VJC7GyAEiwMilA3SFQ/ErysFKWKJiCSoUMqQNW8KgR9Muy821
# DATA 7663Nt7B/4b8FInWSvSv7WQo2LdHpzdVoFGJQWYwWbHKq0k7goZcZRH8cNADAu3k11AhfPyqLNAASiWGUYemw8KYsQqU0h+kkfug
# DATA abNPrCON3L9UylGjxlj2kqyEk4bsRRj3ID0O2cIilRfLIiz++1y2/Gmx/lxQ6jaZZGOpt2hzmXy4ewSxlh1QOnGM+KxKGgJyo+7f
# DATA L+uduYtV7ingSSyO/yVWycMJCjztGdpkkJMKwRkJCDSwsKOSHoiRVsrzdV5yHVSrDONarQ5B+iBRJxOYVxuOkXtRHJNSNAf0HBaU
# DATA NlhqJkGOXHQulC+5dhW3ncqtHM3b+k/febzoyOKuX7txY317u/UdOLHI3nKOUJLTmeygnvD/be/dm9u6rjzR/puf4liO5wAUAD70
# DATA sAMH7VAULLMjkRySiuMGERRIgCRiEEBwQEkMzanYmZ5OV1JJTdf949ZUdXf1vbfu34pjx44dO1+B+kaz12O/9zk4oGh3OkMkFoHz
# DATA 2M+11157PX5LIxdhpp405sM1Cpa1RXuteF/w424HdOxP4EQvx4S0j29GyVF7TN4fEaUrEhzo1MjBDNzPcFSnhG1wgpjTmVrDkGKc
# DATA AdEOpGJneCF8hxZ/XDV6FgfWvXgAO3w+JzMPQVm6UcByMOtcUpBxc9QME8sb3+V+E4yZxD8JFjScHEFyhpRy7PxrfJYvRfiSTvFk
# DATA DkwFSoLcGPKQ/4pK6ivHygJlwVYwQCJB2JzFOFViMM7Oz+UOQh2qOkl0G1Y4GhwYzubnJSsOhbFx3tRAJFspmp+n6TsPHJaNodPo
# DATA hmbBBNlyFqPDlGi6JOgY+i5+w5/zUuSRTYlpRm+V7rlRXDNbzfdblMBw+hIU+6XUQzyCEPfH69uPN0E9oM6aviYIsnaZYHEKCLFk
# DATA oSBiJF1I2VPSsPDyVZMs/IAqSs0FWwNJz9RT0OqgplAufwRP1hs44AtbWh5okKlnUpuSUaO82YAwL1mz3qzoutWAV2oO/8k53Ksb
# DATA 628/XFvdCQyzOboYyXYm9rYJKDr6glYoZztVX5XvGOPenkzawL0AlsSnDMTcj2XySztbtjEOshAeArtn8qbfzvOsQDWjYeBAW4CS
# DATA 8aAn3k0KjXldJwxyseitZtUFDAfjpy2HEYQ8Iv7QtHLuIcMv4J2S9AHkyMDqnM29FHFS+jSmTIO3iLmAdKpor6rs3b3NlgN8rxFT
# DATA pAMk1nMsCpRNgrwPUWnGLxBPaKbIitQmqLMkX8C13fSK4/y935r/P0d9XnkYULb9d3n59uu3Hfvv8u1r//9vzf67fTrYF2fvARgL
# DATA ITiFPG1sz+PhuHfYw9TKbTPHEbng6UQMKF+hwIeZpZ5NDOsuX+EcudIYe7A/mPTlD4DVFG/Inyoa+EptyHDgv4y1+Af190BB6ce+
# DATA z61sb689WH9UX9/ByAcURCBR0Tj+ceGtKrl7NKLdSfNm8S3vdbwxX6vMfycGPlZ5BBa9/X47SaL7uBxpq9G7jkpRIcaFGOJgOD4G
# DATA ZyTmWKm2Pt58zWM4sUa28tHb0d9Gd5aWya+SnbIgYfRusrv72luv7j5bXCzvPls62H32+kEzZhbmWfHMpsfU0Rar1nl7dMwIzKMN
# DATA ewRd8Y0RRlx0qlI+py2BwXPIXIAQL9Ht27eC5onZOwhvUg9VIRXSQxXiXmfQjtV+Uqz0IXEwm6at07kVEM9fC1CcFRWsicPAIwL6
# DATA 8LftvK0HlQDQBNYFVt87aM2NK7EcMOyfuAR/Rcc6lNcOXCIhRyXm5tbf0ODn5KUDFXW/X3Ayk4sVs/hMesPe/AC+iXUTA/TXeFLk
# DATA o8RYtcBwxPRKR/QWv4YG2/1ETfwVrX53l87lneJbueq7BNVzdllpq2pUy0tNScaUalAOJFqukPrlPTkvfemqAtNye5GmpRLLwxX8
# DATA piOgzlpn9X+BO75S/nvR2Urrv5WbN8WlBfdacZ6GHRIKzt5TFuCQSsgoYjjcSJeaEQWNWHKbmYAXKze5WSDBLp8tNe4MMAK4kqfN
# DATA 4nS08jYc2XfeiQPL7yrcgHiNAvzO+nDyNuD/OEsVvGt4JKohB1YLvAb78o36FxVmdzBaXL4dzdMf4+4AIMdgNpb8lNr6qdl9h5aX
# DATA gwezfPOLuT/bk7brM2R04Wa0VDQXGzxetLt5Odri+YTyxGL4viMRweLog/6QPFPs5SB9VSoq4BkY6/vxFG+1d7ckUa5u1Vd2plFs
# DATA SZ450uirfTOFvgJuaanEpkjp5WbRU2OjLAkxNPvvc50lvgZ9a9V/JLpr/F6/56lE78G7vcHh2oazRFPa93jz/spOvXXv8fZ7lqZT
# DATA vnLa6/Y7zPd4ts25lV5JCNUBLklJAYkx0zFJkSZhuegUfJiRiQD1SVeCqQb0QynZCdOHfX1jp/VoZX3lgVIdKX1hRvp5k12r6z7P
# DATA 1rcsxq1rsJ4JQxjOQjEgf2H2+hD8Kc0GIkoZz9jAaXMmezQVTFAwYwRJqWMp+l4NWQfeLMKvpbtp4olTFgvosHkHBBfaoNFRaam0
# DATA tPyGclSyPa+w2lCFRmXc37Sm821s/BuXpBfSwdeiMz2tMvNklQQB/4YhFiD84/mchhvEss6VeoeaSDlCsbGm+Its0yyennE3ASWO
# DATA ZDAWBTBpLFTcFDyTimlJeTzohYB3ssdwdePR5sa2o7YNcBb/dMd6XIqcker5YlDdN2P1WhyC6WzAYIG+Drcxe4j0Tfo955oSFHEG
# DATA M5YELS/YIyRx12aJOw49FzIoOglX2cbbkjRpZS+RN8hW2miGqrK8ZrmcIDaYW1ND/bDLhUEhFBB0v+NnwmUF6LmA7zYIgL7pqHvx
# DATA nlR34zECr/hWHppTWUVTrgh5wRKE8FmQhG4tX44fSAFIA4Iy9+TBZCqSlkLRBjzt02JTag1cub3EARxzhWXkmjj+qJvWShoMjETj
# DATA LnrOOErdorWBcSHptUhoOX6wIc5z4FXCp8Sa4GZLxcZS03I+l9hxjSoc/sBT8YZ47kZ8w6Cjn54MUTSgBxfNjEUdeRk7UsAnS1Jk
# DATA Je16r69eheeFQFtVTWBXaYhWXGT1SmyyFbj3vQiPlQUsSR4j4YeZwj5+NS7mZiz24dAcOWrmUlXU2wwoLORjoIzCQRX7IOrSXpXK
# DATA J4xoxHu1pSIOvjHWppMWk5VMQlOYRoba0wVboMmR1oy/dTXt+fVpVBpCS0zDqSYJlVpa+7NKjypvBfvtowOLzNZs1c5bmS6vQvZI
# DATA Dxk6m2HTmVLIY6ZTfcgAm8HPDb8S2zQbwigF7SsqoKHOMMaoHAd6piHeaGpPJTM5lLW/y7dcJercjNs6k6KsjLSJqNdgyfmwi/pA
# DATA 1nFXOCtIcS5MF5z03CIPozYqToIjqNwjUsEIiBN7MehqMe+cUyeSR4WKIH4gOaqEcSS+sBcf95IE/X2sxXQWY2eFCMedFgcVCl0U
# DATA l7hlR91nsgKZPpee73XO5TrUdgcOWyFMjxqGADCSFpyE+KyBByd9WtBnVP/QbJ1VUlY3hxWoI5nOv0PIZrUZGIXJP6kT/to3BpBq
# DATA 8HQupjCHhRjm6qQ74Yt4TJJTgE5ShFS7JefgPKRtoXcb/tNNKI4a1NDz2MwvMb6zsv6gHmLsekXJyqnNlB3OueZTnyXuHg87gCvX
# DATA 0fL/pdlpFit1UlqyODuX5hiTwRwvKdWaiND8dpCQpkq6MzFpVxTO4sUhfizPjikidXrT03fK9L5URsNRQVTvhgp5UnPQ288vDzcK
# DATA KYekPq8yIroOSFSI9x77FOCBsXNyPEqUy1t3kIAzUTvZ7/VI8Q1RegBSUluWOelzuC1yBcjMYfz34thzUAhtpLgGXrFPEiS9KEHP
# DATA EJXZ/geVpUxjKvVxA83CTvYwKAdL8+aeVr3zOJCZGJKaMvzx23NZlKT4yKU6xO2GPyoMB1xyeWrEH69RoVkDNy4oQu3Ir9CJ2a9U
# DATA 8jZ1drbec0/88uk8G4vKJCcVinQhWWD9oDhDhlLLlKFjYCZH5/jbhSLs5lZDqBxbc0fXXk6ly+VSFhBQEdcWh68D7AhlPklII5Ti
# DATA WKPzuR23B70DkEI405v2MGxYzQsmb5OJufAiLMxnOPWcGg5TiZp6kOC+5fjx6oRwjiRmFFQ0RaZclZx7Aju2tqS2ue7g5BjBTguS
# DATA aPTQNZ1MdBN0gTYUH752XVdQ0JtuMVxRQGQ1yCdkAsSZBToy+h1eoLPIIkalKeOZUkeYsgphmmBAby7d0yjMZZeuB3P6mzxVMvug
# DATA rbeURox20q3jV4gD9OZQUscY3NATITdzmbNOFaEyGZyrmiYrOCOfvdGjLfdkQKr+udk39tDY5p4cbVw1mKo6Bsxb54W/DiRwy//v
# DATA uHfI+H5X6gKY7f93a+nW63dc/Jel5TvX/n/fxufVVxZOkvHCXm+wAEETo9PJ0XBwC6LENkaTsmATnNMYQkfbAw2X6eGSWtCRgMXp
# DATA eAWyO117fIj+dnPKK3B0St54oMmAlSs98eRvCuT9GZwGX9oN0IOPgUwFEkkGvPym+wWaXoRzl07gFoSi6XRpSMWOpmP8idP123uC
# DATA 7flICKsMgKxVaQ/xSSvmy7TaUkHKalyhgCV5KpTpWSrglS0msiVeJaAFCVgGd3MXY7yqz8JTXpWhEvpVz5Zs6qA5vt/oYg2C/i0w
# DATA kqP2GPFIlhUeCV4xIUnEBdgTddo+eaSVXbZPuOn2AIXeYGa+sZLecHdc2+50PAquu5heuTQ45ZxkOpGS1YnhNNhuUbKHXtmE2QAk
# DATA ftFgShM2Xc8YFWn32TeUaTVDrcZNqqnUcNzZGv8thWLulHG+xuo4DKZ6LFZmDVaheYIpSpwcGU7T7veEmJToheYGnSUcUYmBl5cG
# DATA S6HLKpZWhlO81HKWWlhMLIS6auk/SkmGZLSDPuvMF2RvGDGEOi+NnRAL5Txxf30bQFaMR3w8nCwsltL0nr3DTrGcfVNDyc7AH+it
# DATA pjr9S9UyJfIjp3XLKdo61VyFC3Iq6MmZA3py/u2CnuRwJKRrBd30ku2szERV0q7SYBK8ffuW0+Ga9rvGoXpjsZhuPVGZilK4Bc0f
# DATA ZUmcDClTdwH/NUgKFGZPxAgAo7ZXa4nDuLNxc0rB+1gLtZzDHWo2IdlLJBTwiUSpWKcMmkixVGvjEEdc1KIzqz7ROIxOo3XNwW4y
# DATA zJaDD0SNb29trO+06uv3dTI+NOM+wXaK14rnbosGXKXXJmUjA5GuZUQJov3h8mxwzgk6TLo83pfgqIA2LyQzDMovWO2kal6N7iPL
# DATA kJhoCft+tffHwySJMEOBCvZWIWyTIQKe76NvJWb+5MJ+AjD8cEu+wrG2hEEgrlMQzF4XBF/y5ewQPnr7eK93eDI8STgul6NoE/Zk
# DATA hrekhtIcDAiQxxv4vHGtxvRIAe/hwzFD8heMWPyCUc7Mc5b2wfYhNTXIicHdWDnOWG6qZDPRjQrMW8jKogKP9YKXtKxGN2NhHYRR
# DATA CWzXa9UL5qFuT5j7hGNCPfW3XmViuhTylaoEWBeAZj1Jx+4Ksm61MK0+smephFNPPE6ZGKyyRjZpwvtvQRoAy+9erJaT/kQrAZMu
# DATA ASuKZmojtUavIzMa12Im0ANc0ByCzRpmGLSkzu8jmLYqavh0gAY/LLIy5oeq5FKz2KQ8j0f740pvuNAfTsCPekGHC3twMJaTizEI
# DATA RMpQ15SZHXeFANLjc5TdqAVqVHlJef5U7b6gJk29rkQEv5FWyLN/+3w69UHh+fdPdBvTP1w9s57iqXQ/6R6Dg1roDOtEkBc88AGJ
# DATA RyDPjeqCCpynQHKowzcOyzswkVADDy8QsOtmCKrTTgc3RWeVAfFLtSqUZnk8sDcGPYXRzLW+4D+dNlZclT3KaH5ReYETVAgEGwux
# DATA G/JcojRSM3A3xE93TYpLhca88VKTDGE1ih3fb48gi1hreDIZnciLE8Kdqi29saiYJveTugWKUD1ARmpRjvEn8dc6U0DVhq0NaFjm
# DATA YIriEZ4iGSMTvp6g/MtAKMlkSD8RDkWCoSDEyznYXRg6xfA2pcQz6PuFrabsjBjvZADxdNsJAfcX7IRHMeR3O9k/iowTAySEfPHz
# DATA i48BJym6+PrFRy8+xCySkHTy4xe/gJyQ0cXHMqNk7EDNgwv9+wPBKqKDfht7zAhOH2ImX5Y6+GUJ/YTATJ9gtX+4+Bzgm6gWJxGl
# DATA XxdkCgH3myHAngx6kLFYVGjAQ0UXn4n3/4zpLf8JQMz9MlbbA4YYBRAjKeNwQzvt7jGax2K+gHBWJv7Up6EymUe02dXJUPXg+19g
# DATA 6uOfY+LNjwDtSoxMON+nuBEY6KIzs4oa0S4LxEgZCon+yZBBFCDIkm6p43BvIIlIXgJCYzguE3xLDsDnaU39TWSSzsXz2M0RKg8U
# DATA fpbZwkF88b8oA7QYjk8unsvaCmdqyZ0XmVw+Q4QvaNgvMVP0cwDGL1GrPonOvOV7XoWL0P/zSmSmoWZAe0HVvxIFwsuADAYJT198
# DATA ZDvj6sUlmIXmUugkAgynQBg9qGIxXbO8WBAfUsZx1goFhYCh19fgYXn6ufZg/8g+MfJow+wWYHifY9ZYyKz9++noaCmEbqnQGq6/
# DATA zMhqkox7trkj6cEwaA3Hwg4gKTbNUVCPSh2aDG2EG4WiZarz1Gt29/9vK+3tHxUHeqmBYOpQkFalSHaH0axo3ZdZhRPUezq7osNK
# DATA jEI00ZACXethxXYHWbpxOBDoSQ4HQVyO0ZW1EZcP+E24V2w2JVYIWy8oTqlF1kCGxkJlIV8iA2+LvBBVFmzOdRran0Vl/W53VCNk
# DATA bviqUazMRaIND6EsCxBJp3/NpQJV69bzQiJZi8OUzMIfSQuejlfyQ7RghXmLFaUnflbNmH5SXapaEp9L45nBU5g6peYzl+JcWpCN
# DATA LS0RwTAEWjxPJCmFj3J5MCyjamCE6QrUNYAIQz6E+Vzp8gG4JuKexR4iMMMgdrnGCkeMm3N88yzXbCf0Bs86qWv2n8VK/R0vTtok
# DATA 7dUaSGiSR2CZMzHxkYtqMi9WKNcB7KY2Gv40iHnLKxYsdpWOoHj4wl5tRVdlHgBQ469N69EGZ5pvyiOVdRdd/eK9k14fhB/t7qff
# DATA nhEOzNbguYBg0yHadMWkpZZ1OgX3LaU9lNwbVtSxTqqwy5BtTJQfOAWez1nuWziRBo8q+p5bCG8JumlpNsXMg9JyWjmZ7OOUH8CV
# DATA Qvzae68dv9bZee2d1x69tv335NsW9PpqVN9gRdMMrlmI+BBJjzBwyKIoVFxrNI7sUkGjRwKGEcQaHJNSZEHrV+UihKhkM5izGilS
# DATA O5/zPUKwcSXVguJcliMZtZtIXzqT5XtTmivsd+kX8zuptbFGSl01Rsuuw0ieZy6+p+2kNSZ4TlGgVoFJXE8jV4I6mLcwVMFhsnSK
# DATA K5fbdEArl3960sP0uWq8JbN0g5rMcjXj0w0IMHYLMVOfHM2SDOZsalTs/loIo6mwpRyQwdaJwRMCEdM+5UYSCd1+5cbeKRkpDwxc
# DATA WCnkequUzf0mviVrDVpVx3nZbIwJOetjZZrNcdAyU/wiUwjGdqPSxaZZTwL4sCETiOOwKkt1FTFBBt4Iltg0Ywk6YrhH/fa+YGIA
# DATA mBR/5zuOt1+uvqc0zcx/ZYIjB8acdKkKG5nn1VDQVNNVPVrQIDsNzXx1qlurMVYOX1GFBDBMvKU2RZL3VFkpcnpAiafFcJ0ktDlV
# DATA bpP8RQ6NNw7Qg96kxY2WHNyYWhoiX3IvhmbWhA90xg0NG+KpJ0ExtWQL5diMonfIUwW9Gm1PhqMRoqQdSiTahC5VopVIMi9MpNVL
# DATA RJs5uyxalsRZPELQWulOJUbwGZqA79+reHNLjVYaN5R7O13JycUPKUMFYIjnBWWUOxRAbDJV1LM26HX0uIEDnL8JmMvdeN33O22h
# DATA rgaCfgp3F4vhgO3ArqS6dsl9yariSrcid8ujETvzw6+Ouu0+Rm9n71Lv4GPmFXjkJAm7M+fb8ciQyA0AdS3xrZiunLr2hLTy08w3
# DATA 6LBNJh/Ai0vfNrwNQwvYWAZy1elOvXx4+helWYVjEOtWEVwflBxfgXKPtF9f8xnrM1Tt5conOUVlEodtlXti6b4fmiY59zWxNgdy
# DATA 1DEgL3P+5MyTir0jzm2kLBd8qJM2ac4g/fvU46TOTfDil6BrjEzN6MUXL34RXfwezpx4iXMRBEcAFSCF5Txo6wHV1UeoNf7y4mvQ
# DATA VoLi+E+gMv4a1eWfcAd+O9PMpGgmcrDv8B7c6rdPIYMHKWeuXqfCnGN+Xp4t9Bb9NgeuhLp0bgs1vuhgar3wu+WXkxInIItgKFq1
# DATA 7dImm39L1ai8dtCOc9z4D9yxyNufFIVwtCwoyK1xgpmDpLNyZWV8eALsbBPvFKSRU/S91mqJbaPVKhpvgomx1eZXCrHS8hPMP6hD
# DATA akAmyf6QEwEkQlyRFjPUV0o5grSe3X6HtJwUtkXiE5tl4RdZ/cjGxpovwrpBc5y0syOLjVWAUxmOKPBT5oRByzOKTWifwwQsJ+O+
# DATA qfELdq+MigNsZcYglMsYNgPRf6ejbk0lDEODYk2+g3/grUSfKuFXxTBOCk6qxi5NZqZ3cFhKpnuExQHwIXL6Eru5I93hTcP6bftN
# DATA IEXLY1S4jTynhhxOU+/yIXyVpsuSpfA6jpkKkGRjwSL43xq3v4euuVy86z3ibZyugY42yq/QQCXY/kx8Nqispg5pbqMeTNVUg2RE
# DATA rW/objWzppaTL5o8zdptpNrffJiKpgMdfueTHH63DAB4RZ0l8JcyBSglv6aellglYN4Xk9ZCu0erhRTQagFTabXigOspsZtUL0mV
# DATA meMH3dPpeTnAjNB10F/H4GYUX/wbbuWf0u6d0yBkWSHBrvxmFDCZssq5RIZRzlGEabVhR//6xW+hEiiMDKqwyf8RSof6K5GgxOfc
# DATA GkiMhFV/jO9+iJY8lOGETIAiXSkSr31IiZZAV/6PRs5wbNnnQLtoy8I6AYEWTps1CM8gpwGDFE8pJVJh6a8jgOsq47/woHrl8O/Z
# DATA 8V9Li3eW7rj5v5eXl1+/jv/6j43/2tIw75ioozsmBA7S7nvxX8mbYnMSzHKvN4FUXNLJgaW9JF8MmI8aL7Mnttg/IYwUf/mIMMy+
# DATA +BcfHzaTGRnbGI7r1Fj8WrelEruVDOc9U2oqWV7wLC/3ALCiNzklA27Vgny2Y9wL8e5iXPnJEBzoIXoaDjLvS5928mg31Yqx4VAk
# DATA 7a7FokY2suLkG9Xl202FK70/HAOCqoYBwiB07dFKad0MOASFr+pZm5JYip/0UiYAqZkRhnENtuoP1rZ3tt6LbXwnE9mJyj3sD/cK
# DATA 8bzEdrU8k6VHSKDiWSo3PAYsQc0OHpf1QbJJ1OoEJjhP2twHUP/qxtZ9PyEzlJQJRavmzHfEJHf5wNQZ0Lhzqh9wSbvSSCd7dT0w
# DATA oEFR1ogI8TF3TZrZJGWYrGg66K7X02BGcXIFftp+0i0H7aEE1wEPAtA+L7FgAx8L9gR5gppo54bl3x4QXhccZc7z9FEL7C/V0eyj
# DATA AOeGGPR+ihBSBtYrUjAEAkBhhqSPj5p5i2zCJTuFhWJJr4RhLE2a3tnYAPjK95Cot223KCpDxu3ycdTGIMMttN0po4+5drEeHkTk
# DATA Q0p6/2O0DTD3lmEo4sDXfdbelxQrk9YRG3YAwbMWgiL6luNchuzIvB7ibRxmeG7Unb5KbLBQ4+kAdejqp0JYpzXHOkxJ3sBKe1hL
# DATA RvHWivKqNV0KSsaCi4vnHv/Cl4PRGYbSv9dJDOuFZVRIsWDI+IeiHaAwEJScUOqNuzKcOZDHvl0+gKDhs6Xl0t3b53HYMRFKysvC
# DATA VzfWd1bW1utbgNlZX9/ZsDcSRcizGFHmoQHkwi+Gh/R0+oAvxmP4lLDd9AQspHA8DAbtDRcyHwzpx1WsyJQqZgkpOfejYlHeQGZl
# DATA cS0j3iLFyqF3xxmCZQJhMeClTwNqqFBkHIFBqFofZUxFrhifIDyQUWQFctsJYvDjkhqquKYZw+kYDgIKEakHKeYAejbHnVvk70fk
# DATA WqYCxuMQmlywj+zEmOLxPBeCs0EPE/YCgD8s5ifnQWBBvWgDKv+w5cdMmeLEJgdwrP0cKtloPJwaT2w2KgtNsJcSjbRBBod5rIe7
# DATA mhKtGHSyppFK6YeXSjTVgOltbQrSAfPsAJBJktX1VPEaZVwHuMype5hUZC7UeGAqgX0IQszLwpJ3e1IoZmEl5k2ZUgjlTDFjTWlk
# DATA yPceLnvPLy0uLhaL2fCJ2QO08a7YQsK5kkPevzlyExdzgrwTs2vYcmDTcjXkMF0hEKBD2LkrZVARc1OTJedSz4ZkmLm5h/UHK6sk
# DATA W1Ka8+1veP/LuwVKDAW2d2CgLoqpFpACdyUlu5zO7Jpjt/JHQgIEn4xGeFie0oi0ltJSSG2hDVg7taWzhpsWFRbFYddQ1rTGXSH2
# DATA wVlBukZUpTuidJrI9sAr+tK9xgtQ/mFTIArSA/8d3zFl48VoLzAn456ZVZd27TDgEDIy1eWIcFYKrJZpzCPMaClRcHizhpcxwzAM
# DATA T520tGg5EHhcVKacgrQG09FBTipVsR3qVPQT5QQeUFtaHlWUu1297AHlGz6cXOZgctWHEjcU/kD761jCvLFQyGfN9OlZ6xgYVmnA
# DATA T4EhEkXlwBiwyVn/esVpRRieR8sCvoPOtOapNUA19zomHpe+W8wXqR7k8fl8zy4RkW5yUEcxiZuFvT5TZHwYY2dR5mnKtBOHd9qY
# DATA 4aSR/5Rh+Xk3/Hw0M54+/JMHjKnx0+FnlFeAThNhwO3LHCUM73ClZRwXph4unHNnjqPFSx4rLnWkyHucyHmUuLpjRObh4ArOGLOf
# DATA L1L8/jR5zOU8ieQ/hQRQQkwkCX3kwPwXrm5aO3KJm4KVpgnu4PvW7SSrShxDVeYUufL8aiEsSmp4ZZM1qgXJZ11XJFOxtn5ILQmu
# DATA uvmmtKY1U7nkPgdnhOUT6Q+F+UezxAukpkdrD7ZWdtY21lvbG4+3VuuxFWgrvZM4/GhEEDeaqYu51c/TJXe+TG4/gjQbBAtlGS1x
# DATA d4PCtR6dn7TNgnzRo/RXajm4dsoA4HJS6d8erW0/WtlZfce3IIJunesXfBmJmzYY6XJFs0OIsPln371QMqYe6qh5kCxQgzwnoqsd
# DATA W19k3agDbWnTjIV15Gd0o5fM1OgpgtAySkE4S3mEVjrV3rfpacqsk/Iy0TkM3L5UPRnHsUBllzl1NUDiNjIi17fq9+N03NI8hyYX
# DATA CSfPqG3Xt364plbhqyhQJJHY/9HsVSZkKGn5ot08gTg4MQTR3nj4NEHl9ehkklTmPMmmEYhcmg8tnKaXTjKkYZ2emfoSJnxXIEjZ
# DATA q6QWRlyQOfMYoLklZHIgAloSPtJqGoiHcdDUPcmJbKsz7jV4PWFLWbCSvwmyxVwAnCtgzpdU0nBFjEGuOTljXdd6AM2jH01ze+C2
# DATA YlrnLIpceXRv7cHjjcfbNCU7K1sP6jvxbDkCjb7rRIGLMhDe411Ori0UHKiIGEP0qoEQPeUJoK1IfAnPfufKR+YEBGEhCnB9g5Pj
# DATA PaXOQIs18pGIgdEYgw1qf1PBikhE8FF3DDgKCWIKIeIYLkqMYgONkTJbg8cRZttWIjm2gOvOrZX4T6KMsCyBV6GNMJaVZ1c0KmMm
# DATA nysgDEbIBGWrCFlVAmpP9kfGUzBre5Avc3CoYXs3xfSJ8zeuLZhcaBE/BI3irwlDB1uGOVFZST8A3l+60RnglFCjCQHK2UWaEvCz
# DATA d3DQRfXM2qYu/RgCLgGsM2pjOyvROu4QQpwDOm4PDHdFyBHaBbjCIJNwZEhnfWvti7e8p6LiGRqI9AqmqQ+kQGqdLpiL8B7pCB3G
# DATA TfTwrKknfdFBP2a20Hg1lYdxAWfK55F1Asrh0Vl8ulQv1AmT3vmBZ2nH/KmAVEoHMF3rcX41AvSr0Y7gk2pCYIGRk4/kq3L6YL96
# DATA 0kXWO06OeiNArB0Q3JE8aHUYf9KzLIV2C3NUg3uGfiC0c+TE+vKNB4EM7xBH0YZ43tZkiNRikEJOM4FeFJdAGp1LwfFUth829lRc
# DATA 649K/h5OSZ+W0L5GflrGleHYsVWqtrwyo33JLcqRszUieDrIaIpnYbGYxeuCgigzTEndRcgufAnvOqK8AOT+NGB8vmjD7PiZzcys
# DATA EkTBdNmMDqVLBfpD2VGpVWauZDsmKY8/MUD2IJ+GvFHk7Wv6Jr6EuKd7IcU86QhnuO6ae5SURPy5zAqzd89xLvoLA01SLRnLNqcV
# DATA 5KVMbVzpJaL8CWSGLeB0lDKdOl3LkPQw9zdX/9DjHdK9NKVSmoXr3hLyw8zJr9ZwfTUOXSltoFdCFWsxTDpHlNAkG/DlnbblSy9R
# DATA w9nMM25oKAaLWG2UGC4niD1jSLjeS6haM5w805EVMLWufpAvg4eIzHxs9573nGCLpu88U/1JcnmR6F6WVIPik0H7SbvXb+8RyEqc
# DATA po++kuNkupqa2oXJE6mBMQdni0t7w2Hf9E9XR5KM8ih6uUr9bFTFAa/p+K9jqbqZ+lZWsdr/J5XszwMgqeoU3e6cMiSMAllelpgm
# DATA ANbAOXdxizgeCn43HPT2MSs3P0+QXUcAaOk99D1VRAhEK7xcZl4qtp+/fTp0PPu3umjg1ff9BVPU0sZYPw2EZCNXeO9nrEwozUEr
# DATA CULjp3TJKsdvh73uM5phI3dksWONBSqhMDLVqyv331M+QryrWgpsFU6uddY6wlwLd4hzYMJrd41Lkpv1h+I4nV9fvbFZJ2uIrbbO
# DATA p2fXaA9Wi2VrU1pEActZkgmgPtjCiSORNO0KMQif6pPIEFgpFiA2exRvlhYXFeLE/rA/HAeKNe3EBslltVW1gsEqFLpFoI1ywqTO
# DATA p+iLWv5ovlLjGTcFLcmVJFWpoAtzlzZUfRNxYiFNH2jw5OwqcFM02k4gFAXQFXsT8RyrAwGKCkyI3RFofDBzqVT2TZMP/mIxYG3o
# DATA V41hGkJ1NY0qgSOXfHiqnYXNHKAt2F5bfyDhW1Fzr/R9JimyumsD4xjBctVp98FIxOInmAYRURLnicNakkoktbqTo/bE0CvA1HOJ
# DATA GDMKVEAqiUNQhaGeYfJ0WJYEoTM6SltLWybDQZKoMK5lp3OKUM2pugI4K63Kx0hUEa1qEcRZDUAwxb1Yyqs0A1aXKJRNHcrt4EJD
# DATA BKDtpqsy3CfIz888yzbXaLvKoHuTbGUgnNC6p1UBtGwcsck8Uov1RAut5h5CxdEwOtsd0GrG7Lw8Jt55snprcWlxd3BuZh0/HopD
# DATA KSVXos42uFtNasoTQf7H1tjhggTFPScoMn1lS5itj115qQBAbuEdEXSscWoCIn6eQWjwDQIF5AGzS0Vy53IXupP9BXxuQRMIqeiA
# DATA HKiLRTNFjKIa/R1cV6hb9hRq+GMMJha8qybTAEPlcl40u1Ulyim/EiLTlMArXQrn/IBGvgE7RlunlJOMQdZHfstEZl0oIWlRuvPz
# DATA opMli9+0DjOYG6l9LL2hTMYVyN6dwsHeWdlu3a9v1tfv19d3JD+T2pwckNFpGeopN70RNVgOox2Hs9TPgFWszqozwBC7cMNNHaWK
# DATA 06Wnqmpof+u8jUKOsJN2n9GxaDsHbEjBvYfizCkOcG+yx5LcJSMxQqa/+qt2Bo+IJYjoGDKVkXIlgWOAYOTtQWQMIu7DWmms+AS0
# DATA uoknwAPlNNUw8hCZ8wCjDsU0U4uRAg2UEg+G8ewIyxrWJ/u1/M9Ph2NOfdMGZLYh12jfTQ3JzacGvERsLzn8t/staoAbkWs0q0gW
# DATA HPVbeSg6eZRUiSrQPiXEV4f3ZhWnz6tnQBVVMzaX15kOyoUnzouh9XPO/mCAGtqxYK3/4yFuU0kkN+StZseYS9CBOikY6EVhUC8H
# DATA FzdldWSQssTNxaShscrg3W2xo5aL3KfmQcVqkOdXpz3pekQYbE7In8zkuxrwkEv1jHHepAe12P7w8/l43tsKZyyH0lfh8QFDxv0C
# DATA eefOQfFmurUA9RdzGR636o82xNkdtQqrG+tvr209qjvgG/birjqu47Te7T3afsNRgh6E5aCQdzhmq/SQMprWUlbyq7RtcprLTAgK
# DATA t0XqZRS/pSFcXuXcmYfdlDaScT1nVUbjNGsopgOAGs9LllPMTKziDJ/nz5yyNIKxsiprrCW0AGikc56KhVw8bqsLxdS4Wi4xQEp+
# DATA 2yF7LcgSSNgmhRu3wSDkC7nN4KiD3iOLmP2NXG9V7HWahpVq7JElgyuZwBUElqIQNFHLLfcBqS9m9X4AVxWCdoiBhrn5NLzV4Fo2
# DATA WcgsQzFlfbvyxQy1WOPolOMCBKeIJoEqjKdOBnTQ9mI36DBjoxdwIJFn8ApGUmX2knvK+SbQ6uDYqNN9rsKRGFMVW7ND42aGZJiw
# DATA udmQuTCSLkyuGUqgqV5ZRECX2MnpdCq3foNTVr20X4oxVuXbNjRSGhiHlohzSuO215QrlysSfUkEMNPn3xfVi3Y9rGgy8eSl17ss
# DATA xogDCCHsKMgr6xlTaaHlddM1lLJFmVHHaXNZYk6tFcqb7SRhx1FJEAwWiAeeffEbRlr8Rn0O4gnuS+NAIqZBZ9NW6uQM/2Qvptbz
# DATA yMnll1GcdWJd12yZbYttrlZwR75VIeO/I9OVWTQbor9jNxSEHMcGTzSdWFsM37HGAa5RRBjEXyW9n3Wjv43u3rlz6+4s3uj19R8a
# DATA spB2SgVPjh4oovuFcfzjQBh4rWCEBpSbN3cr2b+L36GMJln6OoglqTzyEJOUw2bNctg0p8lx0LQ3L8qYRnQt84GtPt7eaW0/vre9
# DATA urW2iSFCW/XH23XuG6hDqGjBOHYHyqL3cuEwZPd0QmDMeHaOS7JkdvvxopaK5SU/vfN/WjNNDtUiTWM4F13QrpJlY2eICQ2kaR5g
# DATA MgfaWp1oqTBM9G7AeFHGcNGBRIfasbev6/NHwa8vF0Wd75SZEiCXMjY+Igc3piEb0mxwA5oOBKW9EqwwqJxIGlN6Is7I6/VVXsj/
# DATA 9fHalntaTmuD53wAU9PJA9Zh6/tnzlpIrwVzFmYKfFrymz8TR62qajMevAKJtOwTYwp6SDCHy/l5Rk611EmFZM45Fo7nPCYHSwgc
# DATA 3fGkxby2xYw18SOTiV2UXiLZoGvNSR94zzzgMptz/2V/S2gwATWNXDzKQ8B1JpPj8ZgG4odUGhJ9ABveT1odeI8Xy/2Nd9fFwr9f
# DATA b917uLH6g/p9MVpipwNhHUsF/3kwHeOPOZfOQ7k99f207J4pFOPThU6rJzd3973Ao5kp/Ggb1A/zRlBMzxA3kycgSmPmaqYBKpbc
# DATA rqhmGinmeIO9TM7AtNJDmSPpZMudQvtpvkRTeex5f0E2vOzVnWMRfxNWrctbqWa2h2VZtb6hrISvwl5MGU+TrphF8aV/+iYe+oxw
# DATA IhkNk3QhPpvuDvt9qC8ih4LK3H96m0/IonV1tsSrtw5e0jp5NbZEa/u/ctuXv/XOzxfOYtcUJpGyp+1OyDJ9oUYfucA5Y5pFLX+2
# DATA ysvb3i5hV8i0lH3jebyCTpHTEk+aTpGz2a9mt4u9jLkmt9HCz6qXoX73Qyp8A4JlL7PvZRnguHBlWMNy8r+eZiycacBTTIwGnPxL
# DATA GM8uZ0aSmQK5FifjcmbevauwD102J9+1bSnDtvRtJyxMZXRmvkKiq5OxrWF0BH0d+5eC4klPpeL3cPiF9A5xtZQFt7qijj803M5D
# DATA tgP/RIJgEEpHSi6xNXJKGT47rcUS2CSejlySE66EcSlCmBRzV3VmzDX0HBJpGTJsGJkcUcfAiO1xqLQH+0fD8XQnzvtrW/VVQLBA
# DATA H5L6o82d93QcZU/CA8xgy7CsMkqqk5ASRmeEyI8AcUUDlBXreYk2o60EnHZVjIwiHeWDmy8UZmvjR0ahRJJGeLuMVQ4HDtttqWmv
# DATA dtlTt7y0jm48WlnzVJVot86P4Eqa9F5/QuekPsRO10QBFcaTlgdPnkW0asgZlXG+aFEzpoiBR/1TGPmZY3P6yVW3InPmJPqCmLm/
# DATA E9TRqv9obXtnO/aWIqlumNWkq16I/Vl6l96B1X2fyk2P3xUdUzPuMk+M2uP9o96TLp9suSx0u42Gg/3umzIBvaFOezU6GSBwQlfX
# DATA 2IOsMe0Bx2F0wZhCiWP2xrDstZMv15emklENm9HF2ig6l47GYwvZIAnOFWB7JnREoJjLImu5SBW4T8hBW5BH+BPLGUw/n931EsFx
# DATA tYbvGyOhX94/Ei8W8L1iBga4lcpNPMJbh9bfBxT1taPJZFRd0EDv1VuLFOoWehimWS6DyljDBId0SL6FumS22wKkObPjd43oxCp4
# DATA VgmaT8rglznqUnCmEFNRfVKNGpY7iKqq6Cje4xHiAonnD+Kl5dcri+J/S9UzuHqOITKupp6YDrxx5oBFkLhVHg/7ae4lbknDw0MK
# DATA bD6LO+MepiMmI2VZ6oCGI6k/PIuP28/KYHqHh5YWj0kH+azM/Y1vxeduBRRzun/U3X8fS5iIsYOuxquP7qN0KagOeSr+e9AFJIUb
# DATA PO96MGAUFtDYKmTlBSrzRrEiuM+gMK79rQw3x5So48rw/bcWq0vFYmUfgRkKRecJcYuRE0SBQqKBpt9BJs+BzfqC4G3ApcSFpWUK
# DATA Rh1PWqPuuDcET7p4eTGJz8/TNlcY8YacLHGMmwrsAUc7+mpbqM9kkLvnRETT4s8zRcfrpvF24LaNL8tgCYZgUKmzLbUJ2Z+tN87U
# DATA G6IV5+otaBJkz4HJ0v6G3AUuQDfNlS3SlLXWQtJxVVLMvlzcWdHroGFgl5FnFhOgi9XlytJS5btCRBn1Bt04B1NQBk8YnQcb9+v3
# DATA Hj+Ah4/F8PXg3DbZH9UWYxxFyQ/iNxarbyDDu337VlX8Z3xdOOmMkIplRFyI3+hhQp+waigyrToeKpmyDGGw1QX4V1+jkakusB7Y
# DATA 8l6nMZNNoJHSJUmyMMvBa+fTeDIJU2UpTInDgqve/2bc7xzuZfsXVxFMpeBTimPCdqMA/HkJdK9oQVbQl/OXgOlJ9Qg0NWqZytBU
# DATA vX8ODWpnukZBHs5s3WZQEZXbJnbuRjYRsqgNKcdoz5i8vMo7/ThBUCGZ1LeyMj48gdW6iXcKEvoOFAatlpi9VqtovFkR9N1q8yuF
# DATA WEW4A80S6nKtESt9elnDQBNIC7r3xwTlM+FDD2sytP3lZNxVfLl8Mu7zHT4NlAGYHHcwEKvU3q38KfGoIuiF4SPwJFnmoFVkXidJ
# DATA twx8R/+ikkg2cjEP5FYYwmxoZoxMuQzkK56GKNzaJqrApAOMIV2aTva2A1GMEj0iB6Ym3LWGyB4P3WPZ196xnYaUinqGZbJVhTpH
# DATA BhQT7CHcQRBDteuxuJOgSR+fxT/wdKIRp+BXxQZTCFKKizKBXmudk+NRUggCjGO5pOHArwaeOf42+WR3kAjyarWT/V6PIaZZlu9n
# DATA tbAbW4pfNLrjw6RkEzOArmD6OjnmYvD0FXg5yXOpacSqRU4LSra2C3wxUXPltqeo5kK96ljw9NBLoPhpQ8znBfyuLHT0UqrTZKBT
# DATA U+YCl3UGdUgAMNXay0y4yzMy6nPBm91RMvRtNN6sHLlEqwy2ldEgAy/YbQtcvHzFmkOaACZhD/Sco8C/DMLMbIfk7m7vpe56tlqN
# DATA RYNKWLcphi+zUmUZAwkajxjPqwH6ZyEdHol15YRzYKjFs7srN0UjczIr/L2JRafNTt6FmF2t3oCrjugLpovsqmdnRNOaYu34Hoi+
# DATA coZOaVYxfZ2QeyWltoeYNsuPMrjZFs8vsXb09uwDJ3l2Cb8XajiliaKx2Myu0BAB0s6WBrlLv/mrmC0tfrld1ahGafMkSzYt5RJh
# DATA K5vkNOaWEHVFw1poNmq1sEmtFqzDVotbBHOc9A4HJwisWICv7X5le+3BTn3rUSnSv995vGkmmqfr9KdABZQiTsUy3xInsVOta/H9
# DATA X0j2nru08yeJC9uniaDVOtSiXTlBwzJ80h2Nuwe9Zxn+nzZUr5WmV4Ea5kqMGWieOAonmBHdRXtOl2pEiy7+Obr484ufX3x68YeL
# DATA r8S/f4xefPjiI3Hhufj5+Yv/cfFpBNdffCQeu/j64pOLLy6+fPGbF/8oHoX7v40uvoA7z/HlLy8+r0QX/6945rko7vMXH8Hbzy8+
# DATA gfJffGg9F8H/oeLPLz6+eC6e/OrFr6Dy/y4e+ePFl9HK5lpZXP1alAU1PX8T2vWLF/8EBYnrH4vvvxG/nosWOA1+jg0W5V98dvEn
# DATA fBkLqLinbNLhrqyu1re3W2+vrD3kAfk3UdbXolGfir9fQGm5+s2V/hlf/qN4niqNzOJe/BpH5J2dnc3tsh6XUiQe/xp78QtR5Ff8
# DATA /dfiOr32oajwN+HRew6jF5kD5QzHi1/JDvxZ/PxQPAVT9C9i4OgxaOwXqvnWmL34lTdm6LLeeluMVesRxPbcA4PR2g9Xduo4dP9f
# DATA yuRhB0W7/wA/5bR/BSMgLgLlPYf+kpUFOweNwEtGJxfvLi6Kpv8/slg54vj7uWi46LHXYGmQ1A3Hhjok+vXF7178Sswt0eAsZBlh
# DATA 83DQcDD/xK36Hfb3U/F16W70g9691Ibp+IBAu9KWzu/El8+gnb8Qz31ewrtY/ZdAmJ/L3895GJEAqxHot5PqAvscdp+1j0d99Ab0
# DATA GocUyk2zmMX/RTWIVglS/T0Qj90yrOxTMZq/wIo/FA9jWWLe+NUvebq+fPFroHS3AKTRP2NPfn3xmSjmjzgS7ZPJ0GzleTpTlmwQ
# DATA Xag0hxbyw8W/ipJhmp4LLvG5xzgCK4Un8zOkQFiJv8xY1uLr/4wu/iDm5OdI21/iTHwhnvpKkM/nF7/HO1T3b4CdibK+wOmVVCa4
# DATA 2q9EkaIJcFfcE0T5UQU2jb+5/vzlfSZ9IQOdfrN1LIrP3du38a/4OH+Xl28v3ZXX+PrrS8t3/yZa/DYG4ARUb6LK/0Pn/8aNG6vd
# DATA 8YRCsbsROymBFM55ZbXxm3SL3afRlrTESUcvCpPAoO3eMZ5npTZY/qaCSJcnr8H5SX4fJnMYRwTWnH5vL+LLcLiQj4xVYVqkVFdO
# DATA 1VfBQkdwvpijAlk6lgXSWbpkGbZadDEpRXiiYSW3OAoMkqRfmIeDQQlBTjks96Dd68O5jZl0LRaSyKfAIwWv+znyQ8kLN+viIACc
# DATA V/Dcz1/8d+a2wKqZV7I8BsICbhxfw4NiZySRzZLhPkdmK6r4CIoST32BW/vz2EWmNwRu0flCI+aegB8i9AUSOUJqtBp0SRzW2qMJ
# DATA 9GZ4MoGLZHFUqNZ3DLcXxBEnu8D+sJOVRc4ZoQCSdoUwrqQzo6bA1qjdGxeOhsmE4Tz0rRIlDzKnLqnFyh+QvK/km2xvEW+Db1rv
# DATA CUUI4WHVKLLI6hpRsIGYj+c561U7xh6c2PYRL1HszCOKmsTf8e5gd7y7GE9V0dKBBQUfIBLeoqV8KUSKCIU5EB5BnGbxUcgeeF74
# DATA /MU/ADGAgPkxviKoxM8zPTKQJKBXPgTA0uLy7Wge/0xt8L/7tMeiAVOwajyIILLxom9lKXaiJPe5KVoKmeOXIFxGj3r3VKq/rW67
# DATA g55QUTJ02RFMffenJ+AeA87h4EJ7kjBmrUQxBtsH0FBFEUCLCF3MMX4DL05xlVQTe6eg8C+qibauUjAL84H42Z3F76IxbjAEPwf4
# DATA hr4Z3QGaVN64exsdbJBRqGplrzZEKdvbD2W0SRJ1MGMVYpr2EsQkAF+hCePmvymWCaiJxEQOftYdD2VWAwou4edpxaqEVXtxZ9hN
# DATA CN/AXDaxdISc2hNYO+KXXnx2X3IGG5uoPB6nDJIRSIyfAFsEKnJk89/DWgDaohPd82zXzasoX/EBGAdc5YG9omBxIT1maAux7smg
# DATA Xdvec5Vz9fLzNMNc2WdgOAeBhE/nTDjqfgy7lDGighuIK8/xCPTcO5vk4JTfSis4oRTJEkmfSADEBzAIWvID/6Yt8mfSwPVqBPMk
# DATA YRiSaG84OYq2tldwwdZX72+vvCk2KE6Rcwwugnj3eNg56fcQM8dgV6OTvX5vHxCNPSIQtwQbs+ghxG+YmQVKGsnXxS1JT6M2pDoh
# DATA 82+SVGWZkl9qh2Ojca/UnEoyV+W/eboIvW/AdiCm4Wsh+3yEws5HUjeGCruQ0PPiF9IPE8y1wYHSqwUt6x3yEnDGqtLpgiBT8FIZ
# DATA ibIq+BhMcmsybCXiwUEnKWCFMjlYjZKDLTUh9aQkjMpg+LQgaaNyMtkvVuCXaMXxqDCFd6G890WEerc/0ijwET8k+MFZ/Z/gtP4V
# DATA qTefv/hHVEl8+OK3dhakwB6ogkhGp9MFLsPylSZ76W31cmIcT2cXTFkSQ8QJ6liIoYxE4SEZD+dGcLr4XzR0KDL9HhuVOLIXchQl
# DATA exlCllL1iAH+UNDwl6gV+WPsNT3gExzyAjZe8PyAYcyArgsx5MjaPxI7TmXUPSb7Ue8JJOyEnyyg9Ds6H5Xp/oGlGNYTykMpa12A
# DATA 2xbsyUx5ii/+f1R2fYqb66eWoAcCoC3PmiKhO6bi9T/h4UaNKsqJhjwrOigR0keWfEat9qOGA2YTGx8QBEgxQD8Tax4HiTiD0+f2
# DATA ZHjc2+e63IFT5Vi2EDZ/5K9WdM0NO82aJQOxEMtKUqLmRjKQjbNY2aSXHkrqdXvk9NONQrMfRp8k+bxMhiQTnxKqICRF4gO6WCeg
# DATA 7xzBGq9h9B25ziMM8UHvWS2uTPpJOQ7MJsIlD5PKQQc4f8GsJH66F6NhSbD0bvvYzZoF19hw6XXMeOKgf5IcOWGAUF9yOtgvyGdE
# DATA HwbDghHNPUyUTz5NOga507qESMW+0QXkbigxps4V82gFm5cUjruTo2GnxDgIDgKfmaKcHrCiy2QmcuNECFf8Q+HdW2/cDtwGfhb9
# DATA l2hxuPj661k89v76ttnmquAFYiv/gzJ2GEc/4KZr62uKcURoI5C2EmQLd8WZysEcM1VJFUJaYVdDDSkmMdTMV4l1wE4/OCzEjc4g
# DATA ae4O4pvYTcM7Q85Xt48ZqSEJhnJbFe8oH73u+Lg3odD7whncae33hyedg34bTPqjHlm9YwQMoHkjLwT1ECf8oXcP94f0Gr+lpi7l
# DATA VZkCgtpJCSfcRnSPOclRoHEgBhqJKMzeGMUqecioCSQ/9bSRbPsJuqOIEQUWxz/G/EPl76BCKphwYlp+iYt/BuJQhluiIrFdvPgH
# DATA EuC/REMv7j+/YwPIV3ygEzRYVuqz52TJhEdiBxnOhPuTfWV4ntwixb8gSX968ZmoDCxWH2oD3C9wwzMWg1U/s7vLhBBZbJdKgxDd
# DATA yk+GvUHhID57/xzs50/AS59cUUrW8MvsHhWEVcTcu8xrwNnckNqQgkqRZDs5BMGQEs6mYrCC2c6PWIsRAGokBh3HBjRk5eZuuXnz
# DATA +/pKxQSPbJ4tlyBxKJY2XXxJU9nSotE8/UhwBvRvjjlAglob38S/N2OMhUCqlx0x08TibPcTjQ5q77m6cO9x+XXhSXu80O/t6VTA
# DATA C+LygiUXpj1kyIoyT5DiolT1TTlTNzEAJL4pXrsZ+3EgdhiZkXfI1XYYfRMlJ6SOzq89cXzEops1ZCk3gYsRdWOxxbzNLU9NnGQ4
# DATA MZlnDTNIRrrF0xqB09xYpvoRCwFL1yn6AiSs86i094+75QYRb7OhEE8BKogLnM5rHKIVXAddHv4E58SPkNn9yWJ23CYSC6ixfny5
# DATA 1mjjE5ka7RkWk+KBaH3+BI+on0crq4/qSt2boNFbbGaj7r44IIpJJJ3Js+7+Nia1+enJEPwbI9CZdNDXcX9CupnkqNvvy/ukPxGC
# DATA YHtEuxh2RMdI7u4CDe2KT2xETt6gizfMa6/Btdde4xYa9EHJqbjB/DcuLkhauBnLIEI7QWrceDzoTYSscd+IhNjq2oa0nYfb5hl5
# DATA d7ByIGSZGkd8lYcgInbZwy7icGmubXfwbht2i+CzyJusxnBIjmjPDgQSCCEpORqK5x4/aifv1xaFdLc7UKNfuyEYHY3pzfjGLiiJ
# DATA eKO6e/v2JQYIF0+u4ZEDYwyKWFdi0Np96FNjB0oSb20MVttCDu+0x7X5svhftHirtHSnurhYBT5ldX1LEJbYN3/W7dzv9tun2939
# DATA 2q278NQmKOUTOAzUJmKPxfLXyLLZpNHtdu6d1rDxiRpYZywCoTGXiorJFRAjsSQokmWEKj1TzlBABxh/AfgmpN6bHKlYzbGUZA1f
# DATA 1YYRymFqpcVP1htavqy0q2MgC2V6s8JEEoYKVFFj8BU7bea6GPlRIDeVNc6/KWVaDp6syczK/pMW5z8Z46C4b4HSahQOLXHcUdWA
# DATA G27MrrarXZHW5XbF0ne1K6jxatuR3NAm0wfWc1cenVpO01JVN70a01V9tjoNEjKqNk6g7YoUBkXJfAptV0wROlywE55KgqbZExY1
# DATA zfIv3Q0i76qVmBfGTW3a4ivthCFHYQaTNKCtycW5QrCK/lkxhWR43dmS6KvRD7rdEVoqJX5RJLdiPHFDTu/Bfv8E0M4j8MzYG07i
# DATA JOoDGgEfSJKKnyW9EU/6MoiUl2XVGExrNVOwJ3fKNIZXtFBQ5CVvPQvr0nzGTpdJGwEPkwVCGVY2kaBrJGGe9JNAPneWX8BPiQDb
# DATA jJ6g7GLdhTaHMJ6CMguZF75+8Q90fHzxP8kxAw+YaJyHA6bYmZ0UQOSGLqpsWI1pFt80b0FLmjncyKd4d4fdq2Hr9jytLcXIpbyv
# DATA wfr+EwIswQSurCIjkUy8/KQHxxWDH+iUgxKBpBv1h4cVx2U/vvhXw7FFjGhVHKAMv0aE5NO5R7vUdt1z1u3GpksMOyyii83a+lpJ
# DATA O1SI/7O5HSJ2oSM1I5VautPl0v+JLoonB09bhyftcecb9ALM9v9bWr5zd9n2/1tavLW0eO3/9y35/+10wbbdHvf6APiQgKEF8oYy
# DATA DtHjt98VUixm0+XtqET6996Aks6CJWJMCaZPs1wAD/YHk/4M/n7J0cmkp16geJnZPAD5N2AXSQUXOuxQhNcUvzly+wt7x4nN33GU
# DATA u30n2+uiO3hSO5ufHyYySYDYXx+utlYeosv8qqHwnepnt0UejcY+Bj5in5BV88WHcNrWERCfS5sbhmOIf38LF8UrYlrfjAL89EAI
# DATA XU8Bp+riY/CRwXiCX7z4TTzVh0+MWcvYDmU+EAlBeNRDM6UxyJtou7HQtWykX7Zew5uVp23BoOVg37m9mAdQk96cgLJ6AC0qpicU
# DATA CFSytOjB7BuN36Gn6s9GNlqdLuz9Xr/vAknqWrLMabYhjU6ZWsEk7Tip2mmfPrL102CKRevrR6hDB3L4UgUICTLRFu6XsOSJbSZo
# DATA yQOjGpm/zfKxx/msfX9dxr5xd284nLQkOy2IYSuximx/Io5HYpEJiWbYF5JMjVUunuq3DGMtSwAJ6GTQm9RSFTTei4gPq1VZmvKo
# DATA 3iuhvS8sP4ycFMj153KvOG6P30fNOr1EqC8ElhGz5nEH0fLEcJfRwesnwz2xwEWnAZtvNHwqXuoPkwSGr997vysVleIsNhm3B0kP
# DATA tj08WLqaRzGKL692ZE4AU1dKU5HhROEidHZv0QwxalKHCO1RqkJTIRZBnopOj7KyTo7q6EdRk+k9aASLlNZqd5CqN7RLNDWHACrH
# DATA oyIKuRFxzlyxF7b3+l1Dy7g5TCa1hZNkvLDXGyyMj6PyQeQ1w6omTUWHiFDlEzgAGWo6Q1uJHvHGgoophbogezjqS5WY9xQ1Oaa1
# DATA VME859Y8USshbQQKTbJW6c/DWxkF+VaZOKewAhTKux25QZYiCloWTeMwhK4YPnEO519Pj3r7RzWSmSr4oySlMjNxmHidkAUx+xRJ
# DATA Q7yVYmnipvwGIIz2nk44wQdPxUNYQyEWP2wzg7jg7eBcoL3Vs0NzjcYa+ZxEymn6/nh4o4KufAlsB5SI5CSBvOI05JaFIqNebmdG
# DATA iYHyQrzt30MiFTs+fc3RyJ+wj5TgaW9K6dkIx/szxQJffMVjKG0hanj5QlmMkfWIIEr3IXHJnglZGGtI1FNTusURjg7Xlo7SH2O3
# DATA SLRUF8Fx0w0sprFQjh9+Rzq9pD0+bgH/BQ8KJlUkOnsPLIY2QYasFosxQk1bYOsLYpcy618RPEaWL1PJgWwBOjdQYUghuBKtRCDH
# DATA CQ4mUVLHgLqKfrygquhHPXbAN1hGx4W83R/2+wywVC7jboxtI95eLgv2QzRXQ1xIzejEPdxhIK3ISFDPaW1lf/9k3N5H28USaMto
# DATA 4ehs5JJTNYvB1BlypRkvwEQYb0xbP55sY2g0sbHi3HcsxuvpUXfAYPMcPNbu9Q3NZbgxdutNk2oGl8i5itNIXi9bdAtnL+Sfi8X7
# DATA OYS/fmzT9sWnb0bkn4Q+zX+UFthUEQb5Ad+QF7+GIsBMCk7R6AFpgdGqlVEo2uNlbkmMHYZrABDqlE3nG8doy4lEFnyXaSmGM4Q4
# DATA YNdUi7bqAHN9v76VC/yLi6EuJRX+2ViqNhUWlbxWXWqC2hVQ9uMm6RHN+ybLlKUyy6RgMS5msemYzaeJvtrp7fnF79DBHajIt4x/
# DATA obT8Rc+NL14Q0+4I6OBDUOkP99/3zmXgCI8QJgM+QYpfG63VrfrKTvQB/di6/+6W/L6+8fbGw4cb71qSCqH3C7FxfDICKByJT3Iw
# DATA htOL49iKWPkO+Mna+o6JfZKNheLjocg0APqN1tqDdVdp+4Pu6d5QiEdrsqWFYjYky0ytCiO0GKPChu/px1KYJmPMQAEmTpviYgH+
# DATA KfEVAFZp1X+UoZn2ZEENSPbyFgZvMDPAYmIlxKCAI/7DcNY30/nf14iG8OIfMOKGeGVYGxXbZg9zORmGj9nsGRlgN2GTg1mrMjqY
# DATA tgsM5v0nVKv9KlWHFuiglCjivzQbAyWqKbcPwRXxGzIBZOr/lxbv3L19y9X/v754Hf//rXxefUUdvCED+eh0cjQc3Jq7cePGQ07d
# DATA DpmAiEqkk1oF1gmneqc07pjhAOHgIK/BeHhyeIQSoZKacxsGjtoJGATUz+P2PlkKAPgF9Riw5dBN0PsCMssWxAQnk3cEa+xfBbyA
# DATA ECHVd3C1mlC16cYH4BmWtQErOxn3RV2VMbVO1smNLcFt2DjmVAOI9xi1aIcHxCYO3mHM8znKTo4GdbbXt9DVX0hyRo6EudWHa3Bi
# DATA wjnvwwSTykVKGPHc6sb6jhDE6luAtbWztfEQH7fFEFCmjof9eG67vvXDtdW6fQZjkDqkGKVGnHu8vrbT2trY2NGyTchZbG7z8Rak
# DATA 8IBEpClllp8siZp3Vh7UtzFECrUYnN2lM3w6QEUORkpRkkmGoaWsFzGn9jzlF8CZozcQU8mgtb0DeWdfkPNAvFCce7Tyo9bDjQet
# DATA e+/tYJVG2LxS21IKqfHwUIx1wtlxxnKmBUEBhiKi2Zei7hMdHiNWxSaETyZH0R6Y2MQ6EuMwomeSEmf3kHKpFKMTPCa3n0ZMhjIS
# DATA HNYYnd+I4mqg1Gz1IOMjXmBlFB257QQbVh5V9HCB5aMQs3nGF1htYqQTZO0Mu3CI+mQWc9kIqX/QD6UpbIzyDrsyEJonWpSCY6KT
# DATA +nAOLZp1wpGHI2a342tuHiPd+Nl9HmzVt7dtsdvpMOVIkfOKKgXZLyfn5mAIajGMAIV/CoHztyzGGmFtNWDJB5DP14eTt4EcnGgy
# DATA o4CzGEcJ/XMoswb+RXVqt7MCGN+iRXCiRkoCJHUESWcol8SAkhfr5ElviLo4WUGDS28q9AJ4STALsaS6mIYGeJAg1ERqQwA4kLya
# DATA BMGC+VD7QsHCeyrky0QhFdCcVsCA/KyANUEErXVVNqro975h9KLZkA+C69Nx+1lhsYRTUXb7okemWfSKrBBnobbUeETt12qiVHoR
# DATA lzHOITilQYjC7rPFxfLus6WD3WevH4gv3z1ocso0fLYozqDLi805uxM8MdDuQuDqzahxFrf1PGJJAKNPTIQeFL/x73mz2Cgv3666
# DATA dXAWwhXKMi8Kmgtl7sOchvxOyKeVSnG5G/l3VR2G4/MC2zEen/M0teFUr8H1Mn2BOjzPWKj2CUOdKUwPK+lNVUxvY3ilI9mK6w4V
# DATA O+tJaS9G/S5HW+kBGx0hTDp7f/IjMQ8w7PKUoFs1xGa9Plf1rNyQbQB8wzNZPG+yomuiusTNHIs6Arn8YJPmIq1F6frvAVYrMXXB
# DATA ufXbeFqXl2ncGjhu1WYwTaMeAnRHKfByT06OC6rQBhbYzCxbMIfCVB5R9FONonOGakQtWqwGXT7cueJMYH00KYLlRfnMdXrJqN8+
# DATA jdoYUdeG3AzRjcWIwQZuVFz/g2ySNbwCvVS2QlQ1SFlvHh6Byo1kDcYK8jYhWd+MluSNVTH0wHf63UGBxjWUwQNJd3uCGTWsZzlx
# DATA HZM/HrCxCjetU3e8T/xtaXEx8A4RADVuHp9ZMGtxm5QY26KxZPRlSr8hmWU1zEKdQrv99iiBFCc4W+IliyoLRj0HghySI6qI5KGn
# DATA QITBluD2VfR6ABHhx9CQLUldRr3ykrnd+1vKuWDn+31BCpY8ZDhZSmWxIBZi/BLhoz88ZKbPng6850LOVEhVFMjIKbkKprzwc0Lm
# DATA ja5cG6DjvULwEsXpUnIkY5st/RrLgGa6GRV+f9AJq1ff3dpYf/ie1Klaytb6j1YfZipbPYQCJYoBn/SzZFZdxqqeh6BcaDycEqzo
# DATA M3eq9ORVCK5Ihl2qy1aCUfL71XcoeDwAOCCfsRLopqEiiBHZ70MK44OO6wdlcCmtWj3ocFy/T5ctpO4CHYD4bAVxHhMdBMqHI5J2
# DATA CnEDZATKqzcZH+AOHr/2Xvm14/JrnZ3X3qm+9qj62vbfx+TaVzk8pj0exYgmeiXQOQRSZsEvqoq8JGIVURufTA7Kb0A0KvQ8qcXs
# DATA 5iFlEG6T9Dzyu8VoTExpXWN92kSTiypXNjfr6/ddUkx1sFLDDRpVamnVdYBPGf+YIajJNiRxxZVyGvJoKc8OulnMW7I4gUOYJCDu
# DATA wZEpm8IMJkZ55yS6lcfK5LJIHWIcnFROyAzw2x0pXiBwy+KzzK+yh8YUZ2mEpNLE6B26u2mLzxVxduscDhqVx+srPxTDsHLvYT1O
# DATA ZcGyLf7UTDN9bd03V4Gke/17HTHt8zkajiWsCAY92bN8LHgAQyCh3yBgZtBzAb9Bxwmlst1a296qPyjIQiTWRmoUS45R1CeAk8F+
# DATA mw4aZvkM9WEptmyjHLU+6XbflwKN937Zft/pIqinarIcOG0U7KcDNJpqwMnuMQUD44sKw0H22ywJ2iP+BWPyBJ3eCnvIsxvLdGBR
# DATA TzSq8NhYSG0dfgQEYHoIXL+5HAYPS2f1Ga3pDjp8koFBhmyzhXFchg8wakA0iJrzDEof/aD+Ht6KyfNcj/Ne97A3GKQUdK/+YG09
# DATA d1GAXkBtgi0fAT106aB8w5vkaSHkgu/pu/KaQ688UHFjq35/ZXWnfj8y2tDEPVg80eByAdupyOoLcfwRPCrRmFbWmue7EhDKP8da
# DATA Bi06vTYoj4k8fs+qAFDHJzP3ci06kzVS5s6S4oycl1X+DKTaYzGHshAaPFVekod+0CpDVZg7Ud6sHPaHe4V4Xio1GtW7t0FfhA+p
# DATA p4I1J0JC8d6+tayhw6hKED+58gxtAoK42KoEfMdjdYaZFd+hI48hxuO2HuB3xniDGwmZNbCIhvF6s1i88oMyjIXegwxpvNfNGpLg
# DATA hhRKmHyp7elltqi0XSd1v8rYhhifY9IbnHTnAoEuRgrrdP6fk32apyNCS0XarABzhnOR4HY/3k3mC29Vu8/AOLab3Cy+VWBImFbT
# DATA QI9pzhfFgzV4uDJf/I6dtRqMNZVHxWpY56M5K3GfD4BOngpS/wD5ygcs5X2gAyM/AIylt97vnn4AWyYoySBm+YOk3Z980EkQOgA6
# DATA 01hqYs1rKaMslxg9vNw0PN4wRffujd04LgZfFQ0HhQiWUIz+thbdrqYGKDk8ld5x15QnSHoLhopBFJEhaDMKZ9R+RH/Cb3CLuXuA
# DATA LxAbwA3Iafo5YkbWxNWSRHqhE72xFmm/gT/Kp57qKhmbUFPGoPA2LlX4hbd6x8VC+2RyJJb4z1CVKAilUa01ibj2BAF0xx+Iiezt
# DATA F4HGdrcBk2Yc7y4ZZZubqltDzHWIwho3BM96a3fPIk5xfbu+ulXf+WBzZXv73Y2t+x9gupcPeNtsvSX2zQ/EA/fr6ztrKw8/WNlc
# DATA o2srj3fe2dha+/sVSItUdAvlylRnio0f7453B82bcTxbB6YLFY3dZHe7Of+WqHWaKPPBd4pxKVU4yGrG7l739O+MTpoQUGm/92Kb
# DATA BrLKLwAsj3i9yX9FGTcr5eZ8dWEBhi5Z+H61ebNK35o3v++N4fezW/9saW+30Vgsv9Wcb0TlBfHv98v/TVqLvPckpNf+UXvc3ocA
# DATA awTmUb/EesInQUFqXoT4iEkMcptgUvptXEy3liPycbRuvFKLlpZfzxJZlUB3n4+LEefsTCjqu51MCMm9Eu0cdZXC1lLdkaYSPEcI
# DATA qx3dKioAw8fyoK2llic/cRSWXylz74R0w/AGQI7IxsIl+f2cD7d9QOydtJQjSov9VAraAr9FRvDo+GQC3sfRQ3wFMehL0M6BYEcT
# DATA bDB4T5CTgPjZnhDwfDRpHxqm99Ew6fFRWUd7ksizVX+0vrIKKae26psb22s7G1vvUV7gyeS4PVhQqDdl1VzXfpaKjSbofMH5DbSp
# DATA mpPPKL5Vf1hf2a6raE9p1mOnlYJWPMUyEZPY6SqHQio52QOX2gWsceFMV3y+ID2DFmgu3lJuHS103aiduV7654YTPOGUJbWzeGUf
# DATA 9iFQi4ADBwSkAD7qk0GHq7+JEm0JMreLcsurbCCsgkBe3odrcSBGN34sqLC8csh5sfUUmOeI+JzeNBw/2XunoJw8jJQZIISNu8lo
# DATA OEi63gmUr5NMtHznLnuSwBFTzTVsf+JxsIrrJy41gTjyNpoJFGwSlbENq9y6gHp5GYoRSwH7iMUwqkf7EJVampILTq3iCd762VfE
# DATA IfMnux3B0+U/wCfbh0605tiuszNuH4CtpZdgeZha03toJHZ0mZraevIyHee8DtAX8EK3wr74GjMk+SSJN9WUmTAFovCoWIMitlz8
# DATA W3xLDI9Z8pRO/LC+tS2kBqV8G+O5e3IiWHfhuD0CRFUuT4KeQyYvjZI0OC3AS0CnS7dfv/3Grbu3XydLBlwVOxEWeZm28NhRk25G
# DATA hcVSUayDwu2ojKuDytVhs5Y7TTXTYhM+dgV9ulETPk4BFGaNHwcI43IG7Nw71ipGXGmJqptrGLZ3IBEhUxXL/8bqtRD5w0STf/Ga
# DATA dfGAYxk8rOxJMROlglIa+fnjx2v3+VUUL/BrzpX1Xx/Xt3fS25WISyPTDaUlI+aPxa4jf3GSWwUFXJ3i/cYOEAEnsDkDd1v8tk1k
# DATA os9Zuqf8CvHH69srb9dbmys778RWi/LZNeXDnlXT9+rTY6YoSQ+WAc1K11B77KJh6efTAbEMIlFFlVBN5VoyjYrU98Zi01H6UbAo
# DATA muXM9ODqjSLx9ZXNzRYdpVCsDmF8gadzLaKeMHyWqU9Sihqrb0YIBeghbJXrj3WtNThCHADC59nd2+dS08AaBr9LUhGAMLmUB8gA
# DATA kGU2Qk+D3vXWciYRPVrb3l5bfyAHgHdl0FIA5utxe78y6D7l4hT8bylir9uSdL+uJEdtIXmgNNbpHYLoVwz4jqXTfUmI76R0rVL1
# DATA 5w6KtywIaKpgLtyil8eAZ8iQ+hITQZBdjBUyeEMCDoJ7IIZq65kD5xVEHWNHdsFJGBOwED8Z9k+Ou+AI3LBcBJV3ZANfJ1UUfoPk
# DATA TVRi7yCoXCkYSwCfZOZMeZzggpSREDQRXb88B2xgMXlLVwoU341bNlZu5NW4KKSS5WaxaWh61DIUs3c6goNXvNcbmBCPBAjHzKao
# DATA AR+rfpXsXt2COAFxH1jV+VzIe8H0MoCtoiEb0gxFb1r0zlW1Hm08Xt+Bit9+uLa6E0iGxsU7hjucPan3krWGKN3eWiQisFGBHBLU
# DATA u5te0io/RVoC9ZQXYQWxT1+V5FLwaUcXQTErvQ7CEbCTZRXNubPmfeKp44ThspAoRk0s/zz3AV8BcLfbafFGihtD5+R4lBSkPbqY
# DATA imrBAduFKZivoCQQR3wgbMhVHBWIv6DeQLp1SnQLFwvXAaTwAW+THigmTIxbFQDDwS9R+R6a3o2uUXRFqF/oCEIRsfiSOTpwC3Uc
# DATA XqMAvAOqHg7K7JmwO+BrCEtrw/Hmx7oIka6OvFiIOGCjxMHn7tR6qSM1toAPlVEi/AhDBMl+XWFoxOXyYPhUfOHWzFzSmEYqtQR5
# DATA KECAFCHBgk5+csoCoyG5GBogAMAFzLM+cKxTlfdU8ELc1N6UdAcxne1ONAHsGNpWu22xZeNwKx1QqoipEg+kb5wZaQgsUVPKpi8l
# DATA YEpsTaorwKh0XIaWHk2w10zBTF7jERf7QNeUG7PENW7YreXoezVbAKpFtxe/e1dhlh9pmwLrRgnHeHeMEDuoDwL3/LhZ/AuSm2TK
# DATA Bl9GUj6aqJGqqpjsVqsnVmyrJZrQPyDbshmxLC5W0slOPaKPOPoN85yjqkORC+vyHeGNc4RZprvvGYW1n3S53Z5qwhqWrPL4XSc+
# DATA QYesk76047cZDdo1t9WuxZ3zyTve7j0Z2sXQsyAEgJc2RTix4T9SdnN6SrBW2Zow/IRFeOsbO621dXEQfwjeYLpqqSaikhsx/w7A
# DATA dHhP6GEBhy4mGKmmBDcA8zw8PV5M4c6BM30o45Q8YOLAEuV4PgCZMWJX4Okk7QORnBapv3VDtsSQxBmgxL5+Y8TBQCmKuFgd9pZv
# DATA Q/oReDyf61ZY3eEOaupqK8RQFfYPp8YNcwkPPg/FNz0BTsOyZ4Hp2HJDVIvU8EXUdI2+LP5S10CeTuRspY+JI4xii5bfNSTEIccC
# DATA KMJxZHKdPOADYHH55gaKbghxHUO6wjPEsyTKtOOAMMxRjNlJFw9gMuCRDnhG/FFU1u+agQSLoHh8fXkxJU4F3uG4N6yxJuMn2Rej
# DATA Jih0p7619Xhzx+JMqsnYM1EKwY4LCaqq2gFI4WZiAZPwRFfMpAbcXXXuQHvYIahmYgdgfHqAZLhpKmDKMi6OODiF5vzc2K788Gpm
# DATA ovtH7YHPPVFnjASAyB5kQgCFcXufMHGCHEbeRJ2pwTjTgrmy5LrN++AgcO/x9nue/+dpKJCKvIf9blYA8fJIiG+9n3XNFUj9LoYm
# DATA I1TKffyT5tKZ3hHD1Zl8OslH2Vz0LXI2pOkgzqxoSW1ys+5sOlRVBRfL84VEWTKOHEJmPxy3O90ce3s6h0eGE+RUomuohDDHnzoq
# DATA JIrh01anlyBumQW15HUEQghlO5FdQIVEWsftgSiuQzYvJNap/dhceVBvPVp7sIUuJtidtS2LJ6SuAfiZsgLo1jdK/+xNnnvnnL54
# DATA DHVgKIY7JT7H33trGXtv8GXNMnHjVj/TvbpmFjkcBiHrn96xS2xYdgHOrvW9jF1rpvnPv2MoRzZX/qKNAgLqKMxez0PVZD3G5Fa1
# DATA sK31dXpUzFhEY0xcvZu9JgMR205+jVSKTVGlEBZjJlIh69TKCPMGYIAGgKEJzXFoSdlhLaR4T4EYatUWFahuMPrSo/YzUIIBDcAD
# DATA rnoOX7oHyh9UyqXWxyB1sKtosa/E0ilkyuqOuX640OvEktGKSyA6qP3E0i5Zjh4hYitcEqvKIrwpgpk4Lm7ttFQEEctLNT/UaS7s
# DATA 7ql2lpyieuDBcVzmk0+5eXbr7vkuPxiK6pqBhFOWuNVhJ9BEBkMBQK0tLMAkW7LCJQWEKz8RzsSaL72JOZtysTrlgOlvY3nOjmT0
# DATA 90AMQD/CTC9NBLUug3ugo5aSMW2FnFRadAts7Y+7HP2EEsl0ZknReYiEogP+jPUCuW3YDTHfgvCp224XsJQwC2ioY1CTUZ3E72JA
# DATA IEmNMMRFI9duzRw+vXMpuG9jCg1Roxg+9l2x6KpGX8uvcgx0W5ohOeRKJN6Xknyv/BzxUuJbaPNQYtjL8GRyjApEuKq08QTY2lh9
# DATA uKb75qdfpR1XqioR1wZ8QuNmxmyiPwQXTHOZVi6uSVO5oL43wzuhIxvNU9KXsExwCg4FMECd3qBmvHm//sP1xw8f4h2QC+T6o3xT
# DATA 6mdIhHh9aXExLINnLOvVjUebD+s7uPPbSzsfPWhoGSlP6EzpM8ZRXU7C6R2YTDBMThwgTzAB04dIhsuL71IEuZRghet9Y7PO6z0o
# DATA cDBnMkA9mgE8oBxrzLK2nHj6zEy1ehj7J3DQSgEZQd3g3UU3cQ3mA2iRdpP7Sep6e/34wOuezp3FKbsQe2jamNSwNsXY20sYHd0+
# DATA rEATmnol3SkaGZMQnCeodIMafYIDfJ6OEIMiOhVogJ5+ty1aCHBme+Ph0wSSE7PWAqBngAIm3f5pJcwt09QhqQf+9Ju5rCzpgptF
# DATA HgFLjBguY+qrmW4k1ipi2Hr2TsmhRQZtvlw2NYNQi9l1YpfRimjvTn4ep5PxmCMP4R1tFpwxRLSYVmxQlzw/zzkv4/YT0Xl0c6iq
# DATA l9i1nJ1rVJO02w0/6B9kFa6ZeMgFYTNkLBqUc9Psty/PPZBsyg2VIwPzQ4/ayM6MiRxbrUJvMOiGgnLxOsaJMtwBuUpLR2vXhss4
# DATA oAhYXvJByC3AHBckBwb0ZkBuCYruLsK2bqeDsy1qKyCmFIwNCRfG/fV7xUytWFBgl3nIoGIhaq1tpGiZ7PHL3N2sYbaoLtAo/3TD
# DATA c/kMfQawrFI03woHuOqqZm4x1/8Qz5fWhqa09NLXwT97050WuvKXjJO4jqVAR5NS6tH88lrnFLXLNPYaNmRP0+VaGoqX0mde0tKe
# DATA 1cDUxk1DF7xUB5RjE806uPPI2XYZdr6qwH1ivf5ufcup6NVoY9BVmLooaPxkKDra7gM/Tk4ODnr7PXTsgrg+GaMIIVqgdYBRaYsD
# DATA 3FEvQVAbLxTdBOoyOR6jKyg8SgmzUM3Pw5jYLZiuBrhAGSiXxWoZr3DpzdQQ8JdH9spG+Mp5ZkgpN0Pprjxf6cAUUqRL11etbXf9
# DATA WZn1hPt0KUV8qiTy7ajf01Tdnko+7ABTSlXDT9XZfzuqeVMr/5eigs8l416lQn6K8xIEnFsPzaSGzyTgq1K+G3r3y2jcXb112o7+
# DATA 0n5nubDJM3TWvcHBMKSZ57DSLLhwHYlECEC5y0iOZtRzw33ThBDSrk8hueKVKM6xFaw9n07CV6w4b4Vt9IZak6jssJpTHYeaJq1i
# DATA 5yHrdoj5slodW2PvSugGBqRfM0Y6vH9TlJqbNdoAEdjY2OF4HIuL6idYEPu7jXvWPmniEGAQc2tt/e2N1ttigXN5QNnF1HiSQAH1
# DATA 9Z2t98wSkLAdBy5nmmhPh0nSORzmZjr/2+vTzsFgEJ/uuZkr4uLfdOIeyu3z8YtfYV6uD+Gn5cGQci6SKQFrGTATuRTPpNwWAgC0
# DATA ryzD0h1duSq8iRGFNYgqzBPyM1VjjbTM6mr8Htprv5umqtYgA9qUiPST8jR6pnc0TECDeIFaIGEkJOUOTa+HCwfzHClaD278UCam
# DATA 0dN0pr6eVzmxzZks8FyFeIhX+F54AZ/vDm6oEID0doSyShsbk9eh6Hv6KBSstziTq49cmHBA2qqv3H8vnqUpMx3LLnE8sxzsmQrU
# DATA 5GhW+UpNz94lHZ1MkIZA7cimvCgbEArUnWkno0tX/2p0j7TKUB+l2EVc/OP2KRy3MONSOxp0ATd+RFlidJ6lytxU7ayiZx7QWpiu
# DATA pIpGPiXJQAm7WFw6G/yGuPM/a2Zs5ViDrHJVyNUJeeY+vfjyxa8j2kllqykdTD6+q08we20hWZWMrcuwYkqAxzA3No2D3xZbTqVn
# DATA d7nCEgpP+0wEzdgcrUdr249WdlbfiV9mljmxEkzyv178zs+W+hlmSoV0er+kFILxlEmdelzLY/KcJuo5ZtdsIS9cdKrOh+oNZDvx
# DATA nX6yUxEVpxbvZs9x8j8YaXRch83p6XSy/QvClgE70QiExJk5ioKtPk8Rly9h2MnURn2jRvBXESWNjx6EIQNBhBFq2DvR3inFmI6G
# DATA vcGkEm2KQYBA4mgTFS0Lg+4EDtmBUlnZANGpwxKeb0Qd0f5wBHnNlKKz02sfDobJpLcPKszJkPaXfZkW/VIm+xR7fMuEsM+vBjWW
# DATA w1TT16V5kUf+5NvMNRMOh96UcoXXp/C0r1IZm0xaNneV9OzRMiquaVIwAH/7ve2d+qPW5srqDyBjivRsEgfBzcc7cVZPg3lTjTWw
# DATA ijvPpr0MBh0iAMdI//qdrJpw/KdlbDW2KZmwlU+9QYXVpdR7PHBuwJuTCP1y/iG5JCg4TknF+3EvEYNwaIP/eCql1KdVDphB79k2
# DATA 4i8WzByXlZ0jSol4+Kj3bG1QshJgVvAl5FX0qkwPgMAArQm+mpjKGdAGgrWHV5zr4iJ2gwFFg5eidqfD6z05GYlWYSSIerEYeAfQ
# DATA W/h0Wrjj2SQDZSv4KNH2Asbcc1toSDh/aCGcVrRo5h0gdngsyhTFsKrTM69ai5AQCUb9UxlLJpZACTHEnLf2hp1TG1cDH1InzoA9
# DATA ojvotCSuYAGeSnuIwBQL8SpBaJYBEENmxJSAigElZaAAC2KxhBCLiLYQ5636YXdwOJESNxizoN+uvym+rt9OQr1/ioZpEjGwDGvI
# DATA j3Dy0ujPDIzPJioTDkCLZ4TbkAd5PmSKRlgBEE3b426L0QKwNdxbxkcwQYkJIkH8cw8BifHkgzUU0y27uO8h5d1evAUCljRvxW9v
# DATA bN1bu3+/vh6f51DxytOFzEYKPpoP6jvkbYt3SM0M+WJJjoiz7eG6YcuAaUbjxr5w4RDZHPVTOoIEBJ9CvABKbgrtX0j1s81qjdJi
# DATA Q9FkhXXKbF5tSw+7qQ2V6Iwp7aE3mxLeaSEbF5zwE+F0uPzNRZCljylWj+jn9G3x8sNIBMfRvLO3hkLJX7J2yx2ZomAvRfuByOOc
# DATA Ldvc2H7ZpvWRIysKM5hQCxI4+py70cwkMS6PsKVVmKfF23bG7UFy0B2X67C5Uawgq9/4bUEZlV4imGNvolVzi9H34NRS0M+gytIG
# DATA yb0yYmacTwMBkWYP9x2E/XTaUsx0xzBEWChZIsLh+EwYL/QVcIFAvBOMi2dcsq3ukx6qF86/7SUbIkxs6UsSJy6+hfY+xVP+dVLl
# DATA 8p27f0VECTMWwHDQoWHfBG1qTs3x/9CghmxLk8RoK1ZIXtLtauYn++VL7Q2pRE5i4TV5/2cgb1uN+y0RtknTnm3mKug4Xaa2Dge3
# DATA rcMBmO7e3ni8ft89HHyjalGrQd8lDx6lAILlZPqWkr7nttinstRIuk+X0CW582iMRWfYEvIgwMNZZ0zzPvCE8AOkVpGOOTRNvtc8
# DATA PKUQAY1XFFQfkrBxPYwF6Lwcsna69/FnYXrYMmMKbm+s/qBuUrlZnuUxih43pvJpIhVQ5KJTkmoYwlzHh6rBYiXQ9V3TMYEVVfin
# DATA dTDEZEGYYLUH/vCcXBPoqNUCKabVimXW43GCjhxi/eH3ysr48ARgDDfxjsq0BRbSlpCB9lutovEm5CdrtfmVgnZxROfNTdSAM9Aw
# DATA /hLns+FosqBcNqXlJliYudPuHw0B2bhGIMcoHmqnSQfZAGHSZdCpGIqyRMLEZ2VoSTOzGzIOMvMhUp4X30y732/vdfsZ99HMll0F
# DATA eIOmF4Bq04z7jN6b8QTjUnIjOJiVn8U/8LTUP0GoKm6m3ZMe21gXXXTJbXTzrT+Ds/jWCeW7IbcSWtsKthpyhQCt6KQKoqKKHQqr
# DATA 44Dm0swb+BaZN/CrGDD+hrPD33Em+DuOukRHD9dLFGTiTALwvlsVBz/hdx5p/sWjml2JR50WpJsN4epWnasCXhG6WMTW1GUVK+iw
# DATA KoctuzBzjWWUqPEn8CL+7HX03IRQ6Ukv7RZVnPub68/15/pz/bn+XH+uP9ef68/15/pz/bn+XH+uP9ef68/15/pz/bn+XH+uP9ef
# DATA 68/15/pz/bn+XH+uP9ef68/15/pz/bn+XH/cz/8GkWiBTgCgDwA=
# END_REMNACUST_HELPERS_V1
REMNACUST_INSTALLER_PAYLOAD_V1
if [[ $EUID == 0 ]]; then
    bash "$directory/installer.sh" "$@"
else
    sudo bash "$directory/installer.sh" "$@"
fi
