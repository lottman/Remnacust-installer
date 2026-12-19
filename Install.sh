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
HELPER_BUNDLE_SHA256='15d1aebf85659a9e4687b03149ce6b1f787f589c2be7041710dd12d8b87cfe83'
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
# DATA r/nmXaLCRrvRbsMLd973/vDvQ+x/o4D/G9z/3QftLG//t/5g//9b1//9DGtFBFNfHbqYS8KblP/F0kHJZLIkhaPup6MR1UhjevLD
# DATA FO8RvK/uL1/Pqb7F8/k0VV8uf5bM1Ge86GacDNXXJP3diwNfLRfJWNcHDubop9Bf48nM/s4lgzE/4Xhn9xRvvShzmFW850dHp3vH
# DATA mJxR+Wb6ff9478Xhzu6rk9OLL/YOXu4dn1x82foGmu0dPqM23/fh08WqVjuHu18cHdON5uSqxRNi8+Fa9dNJ7c+55cVnrw6fHexd
# DATA nHyxA1x2u2LfAlL5wVrNe75/sHeC6SiV/AavcJ6nqKr4zXZL5J3mZb85WoJ9eXHFWGz4jjZk6fbIsfqUEyW6pWV7Kxe+bXk5A+XU
# DATA 3AKEM2vk1Spg4anWxggtJY4S/N2xjmlCloDmOy0LRomekBhwznfLlMLfxU+GH7XHqlLzXuz85OJ45yssLd93i2jQI1xweNbOPcqd
# DATA LIuquNiqriFW5o7iEOCoOhUxJDJEz9UVJ0O+3KROBK7L1MltJVan8q5s24Yc8aUGmFGtLsuV90V4X7yO1W3LW97KonQVqjWl/lP9
# DATA dGvdOv2A388a6+f2T7WPa59WVIz03jMOcn+BMC+BShdnwnz9C7whIVbXeUiiJoZ9FnR1ZLWyrg7RUO7FKOEjYovlDDYv1hjH0ApG
# DATA eKX0ItYjSjJAB9Zz5Mox1RbXKap591UfUGc3DTSqdGejort21pFhwDtpEj46NrdfwVt/EdfDNB1XTafwqzUTXSobSIU2naCTJcK2
# DATA TWD8WK0i79AQU5qqzCNr/o/81n2L8UzfzCfLMUrTRTw3Z5SE12LRkakTZqOvdWnvy3lymaoMni97yG0b8TTi7B1gyw/mGO+b25nK
# DATA IFQLReIwmcrDs611PNWD/Z8zSPi8rIQyglXFh3ZWEYqMZzunO35FKijaGwMf7u7sfrHn23KANoj63mnf0V7Afmu1x5ysfzWN38z4
# DATA 3hBnlr5cVWTWA+fFIktXymEioMzCe9f6hVzIaHQMGSuYhqBAuPyIl3OOl4fPqsyG/E+YHwl9KogdGpW3cxBapFw7a8qSVIdrlbXa
# DATA Wetcs0UqDqXZnU5ouWcAECjQTbmYXiN4mxXgzv0ufobh6vauMnWSA1U9ZRK8SSbLybZi8oZDPlhwM3+0vIj/LxjbdNoBK4ZhTspy
# DATA HMyppoM5428dOkdq5AHSGax7BYiv5gcZNouDiRmLrsDblp/pFEJVZgJ9thzaIeEAXEGePwJeqnW2SFN/jJk2LpXkZZ2+boHrZFTn
# DATA gXXJAg6PP8Donfagv/EYXElHhfFlxtY5N+xZH3eORUzinnhbYSOW7tAWYVPHKv4mDFfRtTru6LpSePVMvXX+4L56Nc2Wsxllo6od
# DATA peCu1P71JSxDp2Zy/u1lbTlUjnarRnOQ9UFDstCiC8fdai/cMWPdKdljlZ6ip6rylOw3XFtSuPWpQi6Joo52yjeksfvBzMsVtqIq
# DATA Nc9NlVMqAJ/KKaSNlSMRV8+cEF0/hzWGn2a3fwkafu0vRen8S9Y4vwGVsyZHRx8hDh3sIlBUM6cgay0scrEKjUREGaktsjn0DiDf
# DATA Eu+Ah+kCezDVYz4UbpUz68KNyUlV7phhwZzsTM4dLhRcTf+HvtMI6UAx7A+EAwvlmd2QLSfu8I4OyASg6nYghYmV8Ag+xrS1iovi
# DATA VrBkEVeKl4QyYGt1KUsmZRMdOfgWV3+LRRidntfVmfi0ji5yRmfL5QDP23KzRy4bk7THYpUe+wyQw+H1Nr5TlobcV1cVJZEmYVcu
# DATA Evbt9KIr/rLVQpIC6xS5agbxZ26RVxCoeRm/up8PuA4XxJPDEPwo5SJquA8qjogRVvPRthY4GhP3n2cuant8sfgK1uP0XGRB+vJL
# DATA WxxTaz6yUivUm5f7LxFyl94t5BbalFeKWk3y6mrGCd5XCrizLjpdQfz6ur0C2QD7Muc5ZOr3EJkpHq1fKkm+LXSAm8h6BTaB8kXV
# DATA WWOp1e0NajWl0Wv54hhSCtHAsKL+mTnSLSuJe/Tjj2XmCoYtHOOuuPz6HKILunP8TlKmOb2eFrtq0Ypa61q+vaoC10dQReufDOMo
# DATA ymn9llKdsxvlzHjOdsxX4LvHiKyD/go2gm3RiTGMg0bk4KvwPZdobp0Nts5LDELHCKRtsNrkc5QjNYwoF/IVmX9/VXHV1UJH4a5E
# DATA +vwskZP47KltDPtdsYpkyLomVytfl+wDdOA2Pof/4PFl2vfp8KfbSdr4DNd5/6jKfddKLQcgqZzhoFxfecNBNPdHyLw9d5pZQewp
# DATA FVDOLNMsxDXMhk7JJHB4Pl2wXZlvsRkkGdgGlglimFxBquIgULH8WC2wQXlAumLnIa52CnMAcXWbX8Qs54jgTklEcvelLgd+Bmaj
# DATA VPrVLzakdK/2MponSvQy9rDGyJOKGaehK498803+58d5IPCa8QKJCh4r+ZMuKFysEc4tlMdvyFdPM+MmNaYsdUPHzYU267ZFq5ql
# DATA s6ric7VV3F2/5rB5dVVT8blWqaZRPC+TKWEAQsquhveQSEmXi9mSzg0Ywqw9QMP8jiLdmxWUWyoD5ITjQ6Ig79WajlI+aETAnAbz
# DATA ffilWtTnsCHRW50/IoTqI0Ys/G1HW6j7IAi6XfhTdiwHs/tpyfH9uo0gV7pYfFtzOv6tSowMrbJ5nGVVxhtuYFK5saICQbXd1BW1
# DATA RWiwoNBV23BRH7LPHnTdUS8fatXQS37OHhMwP+FIFHsOqSAKNm7I1JXrS7vY8m+KiDNiCm/kZVSeJUDfb7bov8i1m81z1Q3bL/QA
# DATA j0AF08sYveO2JKvjC249SUuaQ0cKCgyiKT2N65dzlEvsFGpv76VV3mrtqFamnbllQRes0B7KJ/pTAx0IXGCD9ZeaZicUuxP7x3m7
# DATA UqLBKTLJGTDanYL6ru7py73jk/2jQzUwV/ZosE/0Ma4+6VUKiXE0Q/1WYlZouZgz6ixr7oNMOBcTfHfQY4y4x7BC201sP1Ukgjdr
# DATA U6UNdZ7JqQK6YoEdwiEyNGVVnFX/rjFFDidBjKzfY8nEtne1KxLzaYw3ckt1mndLbq00dd2ax7rQsODjbaXQgWbiYuttObz97l4B
# DATA 5Li+and31sarWrc94CTr9A6GGNW9Tsh+povttr7UXfE8KYdccAGo9X+ki99yF+ietbffskn41LZlAFnP7mcdNec1glPdCEmt1RZh
# DATA f4HIjgtmiyzFlM/G8CrxLazgT4q8LWNTda7R9Ajzl25k4zJH86qByrrjjeLM37xpNjnSZdqsqAP0SBFoTqqpi5N0v2wC33P1l2hK
# DATA YB/3enK6Txm4phtAnLXu3kOFcQonwE3jspDOyvqLj0bDZTyN1WU3Xu7W1aLPQR+kvtfdoMpPup4GdQZQn/uzDwOWnAHkElwvQcWK
# DATA 59dcaCsKMCMksoBu+FIpzqfEkQx26a1cdUP1MHO9SZIS7rCnvuQw0BUMAC/ourBUIyqiuTA5TIZEGiXli/JrXbV9gvfXjxN9bzUp
# DATA xJhrFBCHoXJgKgkJKRM/Y1h+lLzZrjTEwFvHKEgy37Y2UG01Zf2Ozhxdc9zAKfLIYUKKbz/mPe3E6Xbd9rqpqfavtty9pRPSTJ+9
# DATA Vz2UF+0Q2hTSRLsnxg+lNzXTkwZlpimn0Vv61tjb+8n+CWwJ+QYifO/Fy9Ov7+4psVJ48n1/Z0p3LVnBb7y+abYcjpPsirZBhrLe
# DATA 7AF1v+hVkpV0N5unIVgpeBifyocsYMvES2AKfKWfr4JLKrEDiz9Iml7Z7H8XZnQ/QwJKUcfdS3gT10Mh3JddEP2vy6pK62Pg5DUd
# DATA ri6Q4DTLo8k8kdsrzD0qH9mcxPpdIVe/ifTsVJYx2//ROBcfivLuAWkgC5VMu5JKMJwc2ZhPFvPY2ky2r8FVPVZ6MoRIaMM7rzse
# DATA XDtNiV7Q4XowLWu/l8ID6UzRml06AK0DqqeGMYJKXetdDxQMyNcwuLcxYenRrSX4++jmSFMfBg8vSLH5A6UNVDUDjUiqFkEINGRJ
# DATA 1pauOyBq9Lj8Vca59a5jzBc6sQsecMkCpfVSU0kTsgw0XfWA9VX+YmnEDBKrxbWHC2Ewbf4vcsQgn3r73ef/t1q94vn/Vqv/h/z/
# DATA 7+Lf2tracYwVqvxsOaMLa+LIqozMOdxSyzpApwAmhEbQOERlY7Qc23fT3pPuT+n6H5CkvxyKPqN/udUf0efqecd7L49O9k+Pjvcp
# DATA 053PI0kJGPQ3XF6F80aSPhmniwWY9E/MBba6TEzhp/y1Tav7KFaWcforeZzve5yCBlYGVf5ByS0u3BmXubl/rqoSTvGX/DD0O/R8
# DATA 5/GNi4RUC59Xi8Us23ry5BJ0keUQveJ6uOPcJO6cyRowH9UFw3Hn7b/Y+RzrD+bOQYgfaeusub4ZrI84+afmPdvbeXawf4g58BTD
# DATA VYGWWZolVE1J35pgsv8qf1xxrpUrRIPNZdeSL/3HFQr+qkLo+VZzabalmykwYIcF4wssyV3lLYXp5OmCMi6KN73oEj7WvUb0GoLL
# DATA 71vhBJ2mjVEgfMgFI/cjvqkxH3dQeLWiD6YLUkOtHvnuAobzgZtwnBtXqxYgx7AIp8FlZiqIflJ4/oysadPEK96jaL3xyOsZ0vkl
# DATA Bb7MtRIN7kQusrRqD9+g9/QMpiDF2kbufYNc7NGmJapRZ7OgM72IhYKs6GuXyxucLhzlnrcjz8Dc+Shb0eq8dm4vKACeL7Z8eUlF
# DATA 32SkhJ3SeeCtWdJBLt4M5p7Fu5w/hWQEmg5olpLVhCPRlcHWrPxgnKVM7WSBZuISg9+TIIuzRq7XnesU7MEge409P6Pig+i54Q7w
# DATA 7Bm9Bx35P8UMZf49wo7j8cjtrHwFS+fGCfQuPuRpCfbOS4prqQqW1sbB1Ho8CZOEiwaKOXQ345XPtZrtGRvr2J+irK0VN4CWrn3Z
# DATA rZ8r4TkzX87daBq/pI7wENqrH6MSXCcxfcGqcC63D7VevvWh00Q4NcN1biXXv66TlG5MUpguxgmq1iU4qqsfbvvNvCP3lEtbKpcB
# DATA MT3RTkHTCCJKogHlHrT3yNwlQ46PbUtraMyX0+qZFLTEIn04vfM6p4CJUzcMZgu8AFqmyz9ipER9ZFC2J6Dud5p1A3jNyUJRI2aL
# DATA CFpTHk738Yk4QvWwJLDG8AwdVHGU6TmPk0mycHMzrQzz/NgAkrWCvCRuG1n1IfJ9sI04d1TdvMf3bfElo05oVppxZNZM5zaJxxEf
# DATA hcLbCODNLX6fY74yFtYivGCppUz6hMrXC+lVVJ3FgAsr6kLmToqUWmqWRYXL5y7n6ZLuT1AzgyHsK//Ui/rubBkbTEfMe8xfIPP2
# DATA bYNo7w4Tiz+mzl1wnBXRvbsXHlat0otc41PK6r6O45kAh5cfADNV+4Z+s3SZ/CZCzLabBVw4KFbEaQ1p2daS0Ji5RxXI72y94MQN
# DATA 78vk1v0xA3wwP+Gl3EdgVVVXXSAnSdhHaN8Wm185Tv1UZcftdGgNy+pLfN17pO00dBTSZaoRHtRjfWoiWn6lZl2grjk5AoDruvUg
# DATA 5FEObE2KagBDk7p3lzNTul3ZccMSGVTofVy+21Sl0wVwzjC391yGZw1Jh/nQZr+Pxek8NTEmce7DdDklS9PxREoDR+8t2dhmeEsL
# DATA 5sPGeN8cCMJ7UMqbeSU+lY6xLTlFI0cfrjs64fSDFXvlN87v6h9t602/VVaS81jLTEERMB7cPNHWauHInthtsJuR9cfzuevtHUK7
# DATA 1/eGI10zoISLP3gJ+vd9Ld5G8D6ibB0jEmzLRPE4Rpv2KfAUn4rw1hU7nAERUuqg1K53db3C6s4nVIdXL00tp7Pxkn6y7bceF6S0
# DATA 9IgT/bEsbCnLw2qKWROZdZgux3x9Hjrhx7dKsU0WqxaH+xtVdnFRAeS3Avud7Z3RprIQw1NdPZhuTVcMNkcpldq3ca1/cBFe2yT6
# DATA kIK+LHswrslXMW0ry3VFe2S1VnleVoCt15UN+YAvW0lqtyyuuITVXW30hWT2/3rOYV2k4fc4xgP1X9qDVsf1/zYHvUHrD/7f78j/
# DATA +6VEVXU+oHAOuciLna5i+6PCAhY6M7j7/L25ui33un/r/kuww16Cyf1mhTfY8v1KvRa7/gQfdCa1Vc5ysddhO1+GwkqM5nvXSNO9
# DATA /yAzJSZdLaevyfe2AJ44DibDKNhyjihY1l4Na2TkI7QMkVIEqT/3yBE/L6mQoULeHKpaBJfAjzKwfZTyI5c303xMlMxKZ7e0fGrw
# DATA RBVm4ctAior+GBa39D3NH9fZSbG6CyubVa7W5CRDrghAJwicx0J5/BzmeJ86+e6/vPsl1/ZWhbz/Af789v3P3//1u38Wylx/95t3
# DATA f49X2L/7JywErit5CPyZddAvdwW1XP5pn6kzz+R86iPKzN89OAOqNS4zoNLjWID8Nw/MgBKnSTt9G5xVKK37fMsPiEgDJFAmDZ4T
# DATA fzYXCQWyFHQFJ98ktJzhAoNyYK7qs4Sg5ERPLcQV04NmCTrekGbOGB/uPeU4Cv9MzgjBnePD5IAtwaZPg9OFMsnUzoJO53ZLvNEh
# DATA WVgN5YcHzwK++78UXrmeO2H9N+//hkgKK7nDJyz//v5vqCb8+/8Ej/+Rys//M7z0L3xksKSAvhCLBSIdQ0BLAJibulOWCSiYRP0u
# DATA Ek4wn8CHuwdh/i9YeP43SOTv/h6oBmH5DZfFx7L0QClWYXqsd//un2EqP4fvf7sSXiIZgLBuIgsE+1kO7vPyjDC57mxkBZbe6lHu
# DATA 1t/CJr5bB3tk+Wb9LXZ41wDO3bj8WSWXjjVTLozRPUEsq+ettwylrvt3rgbjYSoFK8aEDejiPFoCdTLJesjGhHO+9zFZljY3goWA
# DATA ZfjVu395/3clu/gXlVrZuasVd64/Eh1/LNGwCl/Nnj8Rb6anL9xkB8aHTo0Z7S/e/SN8+eX7v/bxD34AMoPZ3cuzHn/sxYXYVAHA
# DATA 29LKKwCoWODKTuijioR98KxhS/2dT3vt1zRRvh2Cf4a5//zdv8D//eJ/sPe23W1l15lgPvNXXMm9cnFVAERKKlUZKlQ1S2JVMZZI
# DATA DUm5qkwhGJC4FOECAQQXEEXTXMuJk0lnxdNJeuZDr5nV05M183XWciquxLFd9l+Q/sL8kjn75Zyzz8u9AClVuacTd7pE3HvueT97
# DATA 77Nfnr3EWiMpxuQuSL+xb+SSqXmNvVGCqyeeh4i19Jxo+v51a79QB+Ams8/iZn98OgKKfhOPxM3gMODnNDMH0/GpuhJ19Sfd+XTI
# DATA 5JS68JY5JeIrkk6onJ59IDA4z2UB2csRYuSIv2BC/JOX/6T+/ruXXydqhr/C9CO/wCwgsBN/8/KXyceD2SfzAz+Au1xPKcZAMa6I
# DATA yJVJBAcssk+vEcFBg6nduHH7SueFNwMM4CcVm4RFQC2Q6HAVtaaHs1DscxL6AMnLWr7EVyEzroj8VsaptYIfRUb5X5Eh/oIXiXKq
# DATA cA6URC0UnRF1ZhKsVdHDhGp1Qyl0d/el6NXxjajEmtolnGkffnMKXD5gkPCtFshD+1oW6uDYteQEwglvXGQNHWc9zm/cwJdOVAx3
# DATA xEglmIEVBQ/zTgsiXjyM7LsqTKw3hUPX0jsveiShCdySLXeDamALtGhxdqga/cMUkDfGEE3jlFtRvdTiU7UF3YQuim+cERAKA02e
# DATA 86LD+UHNZ+OCyQVKA2nl3vrbUIRR9FWeGYdWkGymioMUB/uRUv78VGCT4agWuAM4UiePyZE7l6oF9G5BNaFUGhn1f8Je/6kayN+A
# DATA +KDku1D0VI++VGTlp8iHfulNCYiv6qtXfymOIjx0rkZIbwzs4uDorMtxsgw0JvfMIHK1FqNaBsVk95P1hioUo3tC8P5SrSSRdkXk
# DATA 07LAZepgOm0p+fENh9mj9QJ9LuYntROKdTeZWUW5d8t4QfkufvlldPBq3LBW/wHlit8kkGkLSKZ68NuX/yLkBqBRhWPnXDKgn0Vz
# DATA R6dSE5HxIasER/NB0e0dFOPhfMbO6Gmzie5R+BaALouSWH7NQ2sGQgDDAgROgAYVWF4AUxcaFCLV7lDzxeLn73D7/yyJTuxXaXRc
# DATA egTFUk0Db/sSmBjkH1NH6a8gAxodp0s1ji2CztqLcQf7HDlRxKAJUqOT8PK0sjijvx5Pw10efKxhG6J+COUzr4iGU9EC4VaXdczJ
# DATA Ne5oeO506VAPVAAIo+8upgrtM8mh61mnc4nDhwTGyClADX8BzOHlP8JBExTU0Nyv4UaDx1KLMKUXGmJwSB3LcCbEwGw67WBNZUXR
# DATA dS2p5+rLy/eZP1ej/kdisK/+J/X3LxestIV0El2WKBraqVLcCjz1qw4Rk2pOwVX0XW3xGv9nWFa4k6ll/XPSzNChvQK3wbFJGUro
# DATA PW2IMjFHl32yTbnG/4K9V/LQ7yT3h0piGxxaIyhosAt0oaO2mMnes84QfaeUkelZPUyi7nA4PiUdoD9xdT2V5rbfMT6p7Lq61rlw
# DATA bPm67/ZEmke44dBbgS8K3PIS7kyYlfEf8bT9M5yusqOnBTXwhGg7La8E63Lui9DkTrHuCJ9KShgX5t12wRI6Hhr9VJ+hi/iyFr3n
# DATA eb9Gyn13Ra9fv34feoRro875vDdESt/newp7yY+0bWN23AONBUe3keOipa5gPHF5ggGf4lyvFo8olAXw+GsnhXKoFz0MRin6cQXW
# DATA i5Uqgtf/JlUY9ymY9rfaEhqpUurQKF34A/08rMBJBPzd11Qy2Hyk8tT9E+ZCBY2kOnJLKKjKBJbLAESVsqJS/xAwE4kVB1uBK8WE
# DATA 9djTYsWNCpgnP3G826LF/U5Zako4Vpq25n7rFioJaunBcHxAiRDo6lPiAUMMcknYKW8mLss424sYpyurBOBYXOlKXMCETavFOMMa
# DATA +MGlRbXfi5jmCyx0f/eHwMzA2i1NjDy5NVcOolwOucxRXCCgXEI4+XYzeJPvjRNFqzWPeFJQgUlaRUJsc/zwUuSzbzK8dtZ7Vu0z
# DATA ZAyiy9Vndezp7yMXuatuqyqp/eCWGxaqOpctrH1Dr5oGXQf80vekbY5sEqFxpkVy/Q+oCjJtR/2StZpXLBnh/0HosHkW5GPnXsFR
# DATA MZ1qxcFR/BTqgVI9noydHPoEIhGr9Suq83O082+5HbRDrtueVpb7E6fVk5F5i7l9+jOjT2/IXDw1In4Iu8tQpID3+nUTDSitmUVx
# DATA cpIcjJoHc0BtKam+yEvr0Tc1f2bMFVZPTFB1LJ+9hrCpS0BD8g4tARRh9opt4okKe0obBVCR8PtsgfcuMaPds0LdaDZeqPvd2hV9
# DATA Dp1sRr8P/z8I/17187+t3rl959/8/74l/7+9aW9U0KFUF1rKgaUYGcT/FBzjANqEfKpusDbYW9EpkJzH8xmVRVwRVQR8xnvDYvnU
# DATA b4fjydnrJ3UbPFOdN79mvdnykeQ61dt0CCI3Ic+4z8CNGSyz2B9+hiNKbDlUs9Thr/kI/3ZTyMFBprwsI8UoZxBYBYcdb9Fd1KUp
# DATA WcuiwTBsjCLVeqiUsk2Myst2BqQH/zBjG/IExnO3JWb6TxQN0LEKinvD6ihZ8hCUV8kjQx5I5rV00OpE1pP+oPdsNFaC9SHpPJTs
# DATA jLAzs3FSHI9PzUZBIocbBaXZOfeEAshwx7DtW31Mlid8VU/GE9qdTkwiAzjiFFKOL3mX0UlwXPUDfdO27p9NyjRkXlaizPmzsYxW
# DATA AbxF/pS9R/4FDHluqhM9MsqGsDB5T9iD/1tdFv4FNGxBQ2gCBDcV160tmtZHpxPScEc2Ztntj5kmOGKIKNkN9Bi3Xq/XlfYxax8F
# DATA twrSZ3/tu12o69jL37nOFdBnAxWrbmCzbg8BLKTXMB8Ik5dPbjKbvK8Lm7Nm3YfriY1tYJxjMUHkmqE+Rkjz3qy52918tP1go0ZI
# DATA x7MuvLM+s1DwD5PVsWKL5dD04NTGXyvSAjfvMd5tc/VrmR3zv+Et9edqHtWVlO6dv0Ifm9+CDul3YF+GZVHX0F+rmQ3u5L959VOy
# DATA v8Pt+5/JDxEN9r9+9R9TFwiyy3PNV1WebcfJIoVHacvuR4ADpViQVkLwzynqVfln8mOYnrU1TND4XN21QK3Ls6Ee4BWT4Cb0U/Xb
# DATA TwIS71fL6lLVhBaH6ggMuFMo141mEA/uAWTPQaciXGVz9QS1vTUuH4fC5qwCsEeOxqBW10SnYBIXyI/YkKtA5P20+3Dre+5+MrpT
# DATA U2Rn4+OwiHn7YHOn4u3u9n2v/lKN6/IEErYdUqWfw6b7ldySZCMXmzLuSFjRP6Je8hGdqnfeIQNH6eG5xMD+Xu13Uu78Aw7pq+TV
# DATA nxNRA5fc6gGp44Te3//E/rt6IuAjRenQ3gwKpF+BB696RC5vNdHA3VUlQHit/DKB/B3GyaM3mQzPui61o38gLgsv8g471ZcULNIq
# DATA yRuCcsQYdEjjgiwNVH6fznGnDs+3uzsPtrcefq7OKv5S22vj/t72jnmwtf3R9sOH258ymKq8hPL5UMWO8HTYNh0rY8058+KooybS
# DATA dIpJRKee6CdEHTrODg8JsrZ4mYqYJImKiCjF00xdlub+krwE0dXn1+xuALsCCDD7OgHppeJChnDcanFF49qLgN7FZhWmnLD57Fs7
# DATA XD0BhOCAbZFHvz8fK1FcRVX54VBJl07LHMNjrhTsryg0HyDQdgd9CeIeRBeEejWxm8iwSOmASfWS97kZrtuZSRvtDW30RujO5a0w
# DATA Y2gwPLO2tN5EfR9ZEepaWifzRFXRjFIq2WgKF5TcfBIMsgA46BqPAQBoIz4jjkQXHQU5Vjm9ZSbs9Up1ONYtMZKVoGr1KqhbPZOV
# DATA O4upz5ynOl1CovlPikL+A0qA6Dqo24bPtcAY7pJMynf2xuGPEefZdtLONNthIZoGpiaYQxNCBCVoU81HGuu1nxoKlHsRSGRMMT+X
# DATA keeUUIZU4muyRiSKMYEN4dfkQG3NJshV0HX/H9HBEH0JUfTGWJJQZK5TD+vgDMt/pYDSTHIXPtlPQV+wyw+NWypjLneP1bVQ3+JM
# DATA PC2QCpfrCE9tLqzmPgtkYHyHD9U9G3Av+N5NH6EVrXWTctDQEwo60p70cPFxb4qqgiZ0Ee2PatqpixXt8jdzNQvaSg2/J+qyfDqe
# DATA 9s1vdZNYvHJ/a+Mp/lQqT1xTFzKOr2FFlTjwZ+QBTwziJ8gRfpPgQipBhOOWQFR/9ZdocvqX8guoARmzKotaDfqOsXp6meo8PNgL
# DATA 8NefzHNAeoU/j6a9Zyc2jYoDLlS2FIxXpHHSVAH2StFYMRgg2c1Hz2ugkuXk3RKg5ov8jJ+aqmNRab2Z6jxEpk3TP6590MpfwIrs
# DATA J09nnbeyD2Af2FAbVSNHz8DrG+3mjX+XSjIK6bJzUHLXuFZCCQIpqvnIo6vwggDrIEmAKU8ho0m3Bd0HGtI2W1FXdjTsPSvaWGWF
# DATA PYHrh390JmSdCBmzq7wVNsCvHKhd9blJDa8utqACB5RoJfxAom78b6FzPBogbb0G81FfOqsc6cA8dODATx2wC3G0GSYYAVcCDbmI
# DATA nKMGdTQo/L2kQ8EXI8IBk2F4YOjicMeDwaif4uVAvNdgcFACbqH0uyQJu/ct2g5g5lJMC2o1AfHVM6MUeeNbabZ/q+M/We1ceewc
# DATA YQERROc0lovWOdV00ZqOU19ypO/GU15ZkQJnGdH2KH35X5mDgBP7z5D/ssj6K1AJKEJEgu1Xie5FQle+uBfi1rPB6IWTrIj2Gw5L
# DATA bmJ8wbt4Mh2/OCMjDp0mh9XUky/UwrfTw16/f5Za7aGhELUP3rsmkuM2G53MJRFUHVGJ2gdBWbbTg8Ycuoq3Kr4xGU7IKko7pyO1
# DATA b8YIwk4frriYbiAHz0eWmIxi1ISHx4TEkJBN6dqoe6X/wvAMqPl9kTbLRYbj3QGzRgG8uCYtr4eWzsGknGR/XHta3MAcDlN0Qnha
# DATA vJXV9v/4nqK4tXtZAIAqfHpoPJySE/9RHAEXgKaOHt1C5Ej6+3aH6GbMDqouFCjTrQq365GEFdJUSydkRGoq8I4A6gM8gwi1JIS9
# DATA JK8SytdIjOw7Di6oOGDcF9UZJB3peUrx1FQJPOK/dU3nuqYwp5MbIggoNUcUKih7Qt9H3KZGKKXyhFIVyDXOURuMVbmIBdjzt4yf
# DATA UBM3DTSQJQ3/4YWnosF51KiE8CML947MkVk4OnHeqYvlp78H0Qh0JCDn/ALF4K9A4kVR92tUlvyCnnwJMvHv0OPmS0WV/kY9/Q2K
# DATA TtMcIn1yoiD35FUcqRZcxSngCNWi5s2rv07LIRVN0liAhaonQrkY3DZIsDLmDctAgI23rVbUHEn1mO9JULnJkCV2P+V1CrJUhSp+
# DATA FMgMG8fuySr3VVsdxAA2+tggPx5mtG9yWlBsApsP0qjBX+XnnyPkTkhv65kXjPbunXfeKW8A0wlcyBVRvdf5YfsDHcdk1oOpR0vO
# DATA dWTVVuKzYrQdLIrphkbPETwPvDzwOlS3OWVsOsc5e/JiCRIj4EMOTkf426qbUQi0Z+rcp78ccOJ9u9fQZmE7BPda/EDr7jxhjZkK
# DATA oePhJBMHI/BYTwLX8rs27KEIP5iOR6jXoRlVt98Z5ZQvInJ9SbAOzxNcU9TnZuL39TUUlgQ9GoUGURM7vpJrw6bskT/9+kUqnGNw
# DATA KVHyCJaV+gK3DuiKzS3VcQO1lruriKMNEDPUfdbgY7uR3CNYSJ9Qezv1lD+RL7+T7B3niuMWs0TvOjhNvfnseDwdqFM3eJ5z+Owo
# DATA P4VO3eNLGeXEIuvtBGCFZ+NxmDnmSBtZB6OyLqA+cDp4hijCbfd44YIIW5AJT6V1rwu65vsyRcYPjBc7sd9Y6xDsr77KlV0L6fpk
# DATA 7oKqRd3V6H3PcUGK0hlxo7U1natmWrRuFy68pl3+8i1aLqPzN/tO+Q6GVkC1+pCCZQt7BQSdUTDNQ4P4S/TDYuimfJAIKlIxzB+q
# DATA Xd/AUGqr5+PHKAAy4CU/UofDC4m2ldgTVOcgDXGmoLmjtM4p43QvNcUBj0U4jjzpNBjUTPFAYIxJ23FvwI5lItTC9Zpjl4gaFNVj
# DATA Za/J9EZqA0o0ZOZAyULTyXjIPo34TC1AA7055uwk68DLSg2iju2IYHfuc5p7rVyrJzeExhAMPINDdKFglB/3Pbqf72oyiQU6XptI
# DATA OkPyK8MYaKyS3naM4hMxHU2QSgUV1wCFWhWvHfIgxh4XTGgV4VMBiqHb2dd+6wfj8bAmEQ/5bxr07oxWwRAOThunZxu2Cgo1SLxb
# DATA iW4eP2uhM5KSZ/IJ/FGjbSQt0jrA3tik3Q/otb/Pp9yFlhmMHXDBIy4uhKwBnQRiyAI0/LSIs5q60t7gbf2RLwZ60gzy/uBkgQxg
# DATA 5ZylP2GS0OC2m2cnwzTsX62iAkxe2py9gMNArhQ4bnT39ktkQebkCj+dyDgCnwOYTqM3yMHRKjQ8aZ2wa4Kqg1NV9yRXvFI/AJ8Q
# DATA lFHlb2Aq/HswQqhb+YhcLhWnmOanveGQ0cZv8LfD8Xhy0Dv8QtYH+uvuNKdZdIy2RndtxR1y4KvpNzYV5dkEo1Jl24aVwKECplOj
# DATA BMBOIb6magvItfbyhpn/Q13QfC2QvIiZS5ZpC65xqK5WpUCD7UKKgE8KXckA/uGvrSuVXRfnboB+AJGuY4o2+4mxPMFEA33Wog4S
# DATA ++F43j8a9hCdNH12CIQgW9I17BcE2oU6fMCFMmBvv0UT8D8kew93Swallno87RsDDFsylzCWWsOT3ppLT4n9wswIZFooZnkP7XFw
# DATA M+j3hurL15uBn5BfEVgu/hRu6XCN98evnaZMl1xzGfR5V717pKMrTD/N+GvOeTLjcw5TVjkf2C4iHYmBLx73/47W/Z8TWBSO+JO9
# DATA vce7AIUDfzRw/L9AyxvCnEgbzc89RB29OcD4/wt0svqZiSUqn7wSCD4Y65LLu9zqgrbkS7ZRfV21tl+Gdqifv/oLv9top0NSKegZ
# DATA /KwZsmo2Nv3w9QCRHfKYsujduXObRYAX095ZtBFJq0kWl78XNLVJhbm1d21zGpDZ7sR26UYmM4VYB1wyv7ReM2wLP9HD2N14+NHu
# DATA 3sb6wy7uuO7j7Z09La1xlbIbdMYiLdbCTut5tw9k3g/nlTdufda07OYN5xO16DtcREtpzhmt7Gh4pNFF1W97uWPhtSDMiRiSD3l0
# DATA nE1J9u/eZIArAfK33cF1u88ufBwMrA6tW7eXcx/6r2TsffXXyfrjzbpzsgAYiJGCfp58ppoMnMssNhA7l7leIrGtATNStafwdg+D
# DATA WNZERP238xer9MK6J/wzozkJ5wRDCX8tqStTQqKvux4P4AG6uwOG9u7qpQZg+68+XKaPUSpvYq6L496ULDIL/JjYjTHmk4SymnNH
# DATA iriRQK3kS+OTEZENHeOIfSHdL6+v8KK0vdVbgQMHFnhf2UueHUALbaV0MMZDmIya8eVw3DXs6EmuZSRH67SxhD+Y8a2PTuWKF0Vm
# DATA nUrEBMhKn0wxhcZ+qsa+v9q5XF+C1uQsw1o9oGGGdfFKkkcLEC4umbnxBGoyXXm9Yk6qBigkAFogd1r2wy86zmRUd8qIWYvljP9s
# DATA kdDihp5Kn6Zm8vLvUfT4S/S+/DnYpr/C4hRGTg5j2t8GkHS/xk/pOQuuP+eHvzLQcjQl3pVLPUQbCLykZUr1LNh7WtvMhntnMcK5
# DATA I7bHQtDDKfp/MOr8z+TUkG8y4shZZ33yDxIsAIj9fCI8++gBORfyiWs4AMILct3T95C4fjCt4bV4dfwO+CpTPFMhE0Go2zlqYvDW
# DATA TxEACGCuNY1IxVryhpOqqVNP1H/B/Z+2f8ve1V2tC2mUW8n5Baa/hNuU+UkKllayD8rFyTFAj7fUH6QNQLRYGgh3i35kFwLbvOKC
# DATA 7AoWtfg1LH4bkcmDWIKxwq4vEleLup7r4QIxk4xo1jchfzFzWhaSuY5TWVDF4Cg2hmttv+6YtAbFnInxgqpRWQRVfMQrkHqGyrBl
# DATA obJzO3ARGE6C3qguVvSmrEca7B8+/RA71g6qJoFxHTrWdncC+TUcHam/wSLDVwaXK1yLU3ZOLRXKDLhC56bzDlvWpy2NJraVLp4a
# DATA RklopV1VtDpWXgmBhepppVVZdstB82OVzvA+FCMrqWfD3mdMK9btRi0CZiozzhDBlesAwrBNnWTtBZTB89MgP5hqgHsazaLrBtXL
# DATA 1/BSy6bdaAZDqp50BSE4mubFcU1DTJje130ZrV5hPfXXygC4kAN1l+hs29Un6umOV4mjgyNpuh15LTAEMYXA8j20X6K3IaIJD0bN
# DATA Ip9x9p9aynmjyOrhwlyh71PEVZGyp4KDGl4459qiYJwRXfM4lnDM4/SNSQEMXq3kBpua5hyxQCYE43bVHrn5vDe9ORwcWLz3m0pQ
# DATA SJcPTPq/jFbFCAEE1P4zijv5BwoGNag0pe56ew93lfT0X6TahoSlr/DOJeWwL7XLsfrvf5TwkDjH2o5xTr6YLXbEBI0T+V4Sl7Vn
# DATA Up32w3wK6YBVGZ7/VunUIHvXfph8sRAwqmB0Gw5+lPe7Zrvs8yaoXtBqfxVvMMQWcQOIpL43NdXlDemMOdgvqx053Mh2uqjuUmR7
# DATA V40RcNfE3uyInMsQLSQmyqk4nFAzdPe8lOxmRbvc/B+gEeEmLdQUPzA4TezFaxSXegfxvJqQR/87490LF2b7cp8q7HhuwVADsgNZ
# DATA kqtQdxsnnHzJyK//4vuiYeTjX6Cq92sI0NDXml9Vhojxkb5Hnmiuuy1HAZTMtZNK88WZPQWL6Pe+oaKdaBX7twhGzLGYmnnLvO3U
# DATA 1b5vkZl11FHxNeJ19pwxS8zKaN4XQOaW02AKSbOx99Nd7oG7xR2L8iMcrE2jI7b6gxysRCj2VO93VjGaD7nZLPAXJZRc7CWdhUtF
# DATA 2prAH7Sh/czZK3CjBRbAESPx7eWjHTorx/2SXq6qx+K4cOZYI5ypKQ3fltttWYjGwusYVYhivRvBKuvyJZF+P+8/hg2K3wEf8EqQ
# DATA lV9tLFcIhdL7Czwn6omQWgZHlxbgSlZtR7qfMhCc56iqUyv8z2RB83QSCFGNSAmhpuPrZVj3Lxk73wWxCwxO1rAUGXlswP4bLQTg
# DATA 545+FkqyR4tdQW9vUG3akUJImN4LrCe4n3gh9WFgxmX8U7BpL2tLafde31kFpXje0viXvZfogykFpxo56zfBE2XBTUVcqIQrFPhu
# DATA GrSLQEkt9BrxZXPNyK7GY4EDcPR/b8q+A91YtNFMraz0qNawXEHB4jpb60Stjj+4WVcnq95KJGGWvgPiemt8SFSNOeOoxww87cC+
# DATA V196cVxnlJKV8HQpKLPpvtfNKJqU3paiEWp6QFsfb2591t1af7TR/WR995MsjMCIbFOH2iPWXKScW9Ewf9Y7PLvUTGoDU3d2OCkB
# DATA 6ggtp1ENl3hohFrqUJ07dqXJWRQnHERcKc6CEVd+5MPPvUvdPWATjFHArOTV35koVDA0OsWNRv1LFEWkEl1r1v1wDM7liMr8X6Jw
# DATA /GfSm6FiMR2NpLEBOkbMuL12ken8v03rpmL0fsC7C5nLiwK2YiPZNYVop4NUY9veOr4tq/JdJrbDmCkDQhR5VvdITEQxihd73LaL
# DATA rzFOcgJ27U31mcNKPKBzeLRvSnbkTMHe09NFPsJZqIwiBrxYG4VSpse+iXs3KIquQajcyMrF4gFMVQ81l1XBu1i7Elxu5rPDm1jr
# DATA Taio2b+5uhqp3yHbto1ST/OBRGnDthyGRbppGwtYdAHSunswR+kdIcPWbr177+noEoqtSJwpepdRIlXOGkU+V0iBohGm6gXTOzpw
# DATA lX30rkOszSK6XDOTJGBoD9ETs2pZnMWG8o3T/IBhjg2N336w0V2/r0j84/W9Txb4MmCbgaUwVL45exg+4o7ZgKAo53Ybg71Q3oX4
# DATA TnFnDcrGgjaZJolA3oVCUZ0MgZZipcvr57kLfsSGaUhGl5Idpx/qOtA7PC54krFe3Iaojn3Hxg+kxTGXO9Fc5+lHO9tbe92NrQfd
# DATA B9uP1je3QNkofSPEyB+vb208tMX0G6v+AOs9XHMdXA710JtECu4CcA1FHBf4P3Qyh7ZCC96lTQ86dBVgfwKfpGAvr7WXdUxw52w/
# DATA 3X3yYffxkw8fbt7XU6EbwoDaEHQilCnLwtb2RxTfYOZl3zV6oap/hGQPVT+nved5IwL5bSLfVoSgGuzVyMYRHh/RfcMFtdVRXkfa
# DATA hKMn7zBt6ajmuS+2jeNaOekpWejAn68Tiub+3Vt3fDKeRBwC60hRFjqsgXa3TAaMyI5ZRf9d90rJ/ku9K21uiUovwuho3eb84Zqe
# DATA hRorR6VVqre6tKJFNzg+HeV9p8FYgJLUmrlf1OPHJKs7ttROJg7CAvStK5OwGAHqrFyBSn2bZOI8Qs1aFbTswl1q3mYBCX2k8X9L
# DATA Fz5eGsJcS6gPrh052Ng8LgIZrLXy+m0sXqhvgrO5xMq0X9ZJDmJiV6POPno04a8MtxJ9H4u14lIrgapak3MKGNU9wLhfDjAWkGkP
# DATA jIekYBZe5glioSLemOvk7UOeTf2u4EnG87DshJJgZb6gesivrZ1INyUy1hplJ5WBDmLYTbXY1pvPxqkf7Pv63jCy3tIwIplmlIdl
# DATA CxqfMC+UCCvWY1smpAh5WKl7Ojfc1j2+cnxGEH30pZvM/at7ZTcnDYXhKYpS686ndyvK0W38r7jxtB0jv2IEHEhH/6D0Dd4qbd93
# DATA JYQ/yqezwRHQVN7k7ZpD7+RhyBZsW0MeKpvZFfuqaKd1hi4ppbKWkGTWX9A5VaWu2bKax4hTqJ1Gwh6qXXhfV9kOGsFoRTQxtLmj
# DATA nqc2Nl09BqkdR+pWNilIDf2JiZHqzKtQ95Fc+G7c4E89soUzIZ3GZbBxLT2aD4eHx+AENMlP4ExNpoPnisDhz6w0KjbicaL+cqIm
# DATA l/Yt953fyeG1WwboGUPOpE9CMElTEYO4mN9VWC6mJPmb9azVqUQc4HJo/kIgwtkZt13KrzMCWMCwQ09JTxA+XTMk9+rM2Q0qPrmi
# DATA jLCooquJC2WzF7sJlwkCchk7Fo6Le1kdwGy/9C/MS4z1WnuJ/kdcWqlVG8NBD1xTKLfqIYBGwKe+QP2J55kpmtA/spV49rq4zE0V
# DATA u1K37tPVxO4lrWBx4XzxYlSK7t9JHiIeHKXzmBcAtQKZRolPFMlkfqBGlDzZeZgQZjxlkmVYN8LoVTM8zYuiuZxWisL1n+UggA4p
# DATA Q+mISQBvXvLIL8Ws4c8WQCaXQhaWmd25Wi/D06g/UbxF0ke5I3Rd6PWjzekbj7bWP13/PihSQT+mpo7ih2J6J1wW3UjmoMIqyrDk
# DATA iMq2Oo8IgXTN35d2vOYvq32vw0Idz1thqSMVqQYupbEpbblov3oOfYrq9QL5Bm2zSyJex+CuDcszlZYgX0cJrPkoK3Ht92m5/aAT
# DATA 8muvNmQk4JpuQNsY38N27DuQVxJxbSwODxrN1QkfTC1aEgvFBL/3YsYwl4pznzEdsIBMph7wQqEwH/AOMY8bJguMAzkyGPXzF4Q4
# DATA ksXmWQ/1dKpogoXj8RzMZdpwspN5mEMSQEtiDy2E26GEhAyR4PTFDDLFqwgjscPfDvpHrJjBrKb0hpwvKi94f+jpd5A3llhV5p1y
# DATA rBgepleTog2NUg6majBTZ25zhkKs/C7zAdHi6D2+05UOwDPQUyTyxz13UJLV+huho8tc1Ez2ckLBGyeEM+CE6aLjfTQDYI2k771F
# DATA Fg2aariF89tOLM9yESPLvOECvCeI+5oYJKbDvKEO6TSXoE39fFKYHwfzwbDPWFfqeoFqFfDWqwAyvVHbTxt9TpLA00QRKlQluoaj
# DATA DvQGJYR2c8l4ExRw27LZikpvxMR7/bMqkCXGq8w5HkoHtNXILlAOO8NZP/chq1n+Ij+cz3oHQ8TK2kyjic3AHZ4wwXBnmZaaE7Xz
# DATA YGWgfZpstEw0JqQNRwIFlgjjeFlihqDMkmTq5EoaU4MqEOYZsWnhmmpCMR1knVLtMh4PUJbxfNa+vbrKKmpKBSk+3DV/brg5Hy/j
# DATA oiudNMlFV0LgJC9/Re4fDR3z/+qnUR9wC6DzSw1WSnmZ2Lv8n1CRA37ov1ZHHfPC4XWRKZ+SJ4EwykRIHJ9ZntiAqB5FT3boHg6H
# DATA bpjTSkKdeb8B1dKNnIMrs2huGa6P7ygikG4dxBv3s8h+jcTfyaQt6mDCqnZst71YPWzWRuqlJrIsW5qHL2lgkXxZQF9xvCmGur0+
# DATA l74a552e0AlUXFDSydQ12UiiNexjPmkch8/IPqQRUby+k7uHv7tpEAUxJ3HRpPXiscRy4Emmr5k1V8GVZo5ySIBvuiiTwX3GBH5Z
# DATA rwOqIALNy8Ng7FSbGCfmg0H1NucjdHg/GRRwq+uOv2gvgop3ZRuqpi4AeBlz1+uExeKt6/6dUL4jItuRlFDi1EnP+8wmibJdXSgg
# DATA udHdlji0XXIQkd7I6YKkNeZKahd2UYe8PFUKWsURA7dc0KQIH3VOmg52KOG+3B45aGdLOxpHZRRH3EM0JjyFbhMytxcPQGhkGTPu
# DATA i/xMZky6JCG3aXhEOLyZx2VA3xhiQVsNdBTiP6O3J7Cs/+BYDr7502r1DAGCNR9QiZTtAlpzgWpNq27gWtsnC8sGiQW5O52cYIhs
# DATA 8bNFWcGaCbiivvwS0SC0a6h224WsjSbsw7HaXPnAOALVZWiL62mGXWBjIKorycTlEVI/UznbP5qgT+5OegPNIgPjELI5+7BOqMxU
# DATA 2EGZXWTg8NRRJA7ahLglub/Ll90m+2aBjFIP+xGdHPg/SvZ9g4mSazztRJOci2pZJ6L0IHeEGSvAz/WUt7wVqCdyDjg2Fzm8eJw1
# DATA RSCk+kLNqSwJKXVkiYvgorP8Ydeuu6RaMEDakVl2NqtoxKglokxR9wplqrqR8mwiT4chZCW3Mg0If03f9+MEIBSbouIfi0Va+MOu
# DATA RaCuqaYAbSVbMDVW/iK7o5S76q7/wWWrer06jDTq1hMoldywK0fc7HDWBCkOljftU7RYSarekzODEVcMgl6BHEz/X/FV9DpWt9hh
# DATA rgivx6xig9NKIW0jdWR4FwO45TL6aHczHzf4IorjzspZc0RDMtMqQ19nFWwMbKwUO58CNsSHDuqY+5nxDiiHY6ea/JEafZw3sX65
# DATA aLWUPJ2ir0Q/SwyqZXNjakHHDv5xhalyP329ydJ1vbHpWnzOqsTtMtz2JZWlEfnCBFG2tQt4K3pbZsx3CNrGG7C+EzvaQcxFhTYO
# DATA VE9jdfIPnXeVSlv1NcZiYKmbNvgSy/T6vcmMUfa9sMzSVGLLaBtK85o7ulqT3JzTU+KPmmBPEhfHyE4sXYU2GE9MKYP6LOfgfPMg
# DATA f12OjyjrTvamlpG0G66uA4rNUid5UeQCHGy3UIuVZosgrLSeK/CYXp5rLasXM9LQ8moxhKgKtGKuQGcEVZ9bREW6mLQmIiqWVLoF
# DATA NXWHvbPxHCO3HSEkZJNL0pKAVZZKJdG7FCzpynLLyDeKD9X3G/in4iLitu2oaN1LuMmkbNjQUqmUXxNinA1q56VoffaYtqJZPbwF
# DATA iSU08DD9DOZfAAuaLeWs9WYQN1Gl6fVMkbtH+j61jMsreXHWGabwUW8ir0+LkiZkOsvu83w6ODrD+HgmRa1lVFl80zXL1vG8TWOq
# DATA LkcF3Aq3dE/JyEivbWckE8gqlP6WO18z3Fnj+US74iRy9OrUuarjY6QlFRmEnYAql7GpB7X0Zm8yuAnZkW5S7o6UvAygDdoXNzUi
# DATA 6ASwzihiYDg4aE7zP1Ei8qyJZsQuva1575Blf6JmfKjenetMQP281+cUVji1J2M1EePR4LAGuv61W4SxeHoMqZuCAu+Zz4W6zNed
# DATA gDWOO9yEf8j/TVu83s5AlaFYnZq5InLPZptybGVcudN4jpTcE8SqBW4caoLjHx2M+2duuh7dU1Ti1dZWb91JbiT4j5qt8gRRXnI1
# DATA qFcgY0Xe6pSv1Boc3qrS+7Yk79pB8XCsjs86uG6BQauO6CAVCaVIbWQ1TKgoBP0eWvR+bpJHk1s2ofx8/eqnL39N6C1fYjLol7/D
# DATA yPuvQIkYuZN4a8A8iPcpKqSaYH+s0nBRSjGCBVNS+zQPk62j05pijKpUAqmz0yJ58mTzQdMXHWuU3gU92SDTLrZ/yEFVd1bvZFVk
# DATA YfnNFx90bXsXh1kXU153p0INAx/70lyvsEFCeCSLYZ5PareYUca1vpwUglARfusB8xB+j9bz8mr+5OU/qb//7uXXbAKGTAuE1Rdm
# DATA +Y5BL/zapK7U2frIXPsaZt9rQs5ZbBr4Xy3u0Fev/goAJPzkmjC6mL0+5HTlcpexQn9rgtegmAA4FroR2MT26JOg6CspBCh4A7Tk
# DATA qac1x8+aZErDPx11NT4BhaoNtopUrHuZRjpuqq+uwkybY6iiDbJkFWCzahAzF+Z6a8gT1dDMIW62SY46LZCDqlL4d3N9+mwO2+cx
# DATA vqkJ+bbd7fbHh91uJr5sgs9ljz+ppaZnKTh2jMGjpr2vjVrGpqXz2kmvBe2yIEajfg1GR2MDCxtrUN0yKY4fYOvaj3GTAadXYlxf
# DATA Wkbj31pJxekuyit8KfVjudhpubJaJYE1jNRp6102Kqm6crgtNk6oZ7buspwyS9SFXj/ZvbIynJCFi2FtOgK4S6a/An2Jzccn89lc
# DATA 3WTPuuqID+fF4HnefTYdzye1+MfxTulSaji9Q9x8KWkBZmpNAXZXiXLt1MmAki5ZP/iEVTZxBE5XlW3waOHuz3gjRS1MJLZ46l2P
# DATA qehQKytRQ9Fqh6qv3bgd2MCNAV6IbHoHoA+pZ4ViE1PmxNfEugFivA3gYT81Lov/QOmiljk0ejR2sdxrHmkDJqcJB0ggRKQrM6Jx
# DATA kzkxPmd63BxnCAkayXHG7SWCMiTUSAV70Z2UmGYD8O3mPHf4Cd3q3THwb1oE/sGXff5lIx75gUF5k7/JcRB/y+xJYdI7EOL8ufcz
# DATA 4NlqLTRQJB+eLeYiBZWzKgrQ1ORfknzJCgT5lzkISZt6dDiaDR0RxHFH8PglXeuIcI+BxY0LunihthCdIykFey1VEhec7ToU2e7e
# DATA 39lY30t+TD92Hny6o//e2v5o++HD7U/rlPraNkN3u6J51McGbKtqRKcpXu2gBVeAxdE0j+BFDf5T5ycPt+9/r7vxmXttcKWdSKA0
# DATA 7Tm8ofXnJ0pek4qpRVtQq5jqST4qIEahVxwOBm32NAZL6GjWvpWBAKEWtotOpd0u7v5uF3Zvt5taD+1i8Gw0P8EFhz97w+bu5sd7
# DATA GzuP6on9/cmTx9K7kJ7TPzWqoJ4MeycH/V5yo9tKyOl1MKvpy6UjqJJEI+XKmrxOmDvG9/IzukpEblUkPu+eKS56svFiMBOuAh6g
# DATA c06VGXSf+xzagfucW/LE8EwHlL78e3vVMJdJc+8IvHWibqcLXE0RXlRCnglopt8BGJOiZn/wb//7Pf7vpDf90YGiQZOzb66NVfW/
# DATA u3fu4L/qf96/t2/feeeufsbP33nn7t0/SFa/jQmYg1O+avJf6fp/59rNeTG9eTAY3cxHz5PJmeLwo9sr169f38l7fUU7cHukBYIJ
# DATA IpoOhkygFqdIZsdKmn52HAtTVOWbqpYV5pf6Tqd/g3kUKBZQv/5MP32Wz1CXwj8Bj204ONA/gaPov8fFCvpMwaVcFdFsGW5dusjU
# DATA NKYotv4T2tR/S9WO98zpq6u1NU/ngz71gYmv7gMqGRTHGPf6ikkdDtWAEuMWQJoQo2YwV181aNbJKPkFoq8V7+EExKqJCURjDPrq
# DATA RVvE2pAHFQoTHMhnQ0JWpJeyryinpzJDF/C0YtYfjJqDojebndVCP093BOkj8mVORAihqnY6gEAQkvLHI0yM3qMMNif6+1biyujc
# DATA JV76Jv9bo2Ejv6ORE9cajCbzmX5ppndrrM3KvoodlGz6HWvaeWgU8UVvuly8BndXvLUrCWgCpi8Qb0+KZ2r61XFQW76ejPJT1cbC
# DATA +YGGTf3qjx8i4u09ODh4XI4ooA91nRBEaQezPhnYHna7g9Fg1u1yz0hRP/5CbYTUwUayhgdSnZiIVuirE6PQLA6PlTSg/XzPyQJi
# DATA oEoujIrVhsCCHbYJJ97+gjU6Be8g/KUmb3pGfx5Ne89gM0QdX705eqKe9ewcoOw6ns/EGVDzberWNafx8bTbGkgGTVi292aga7fe
# DATA aa6q/7cGgx1CrDWUgR+t1lp6sUyPd/KT8YxpXaG1OxShQ0vbS7DiZHf3k2Q2H8HI4DBAiVQG8Q2PmriW+BcuKK1gc6pkvcEEU4fw
# DATA Srtf8T5ED87PGh+Np6e9aT/vNx5Px+A0m9jllG/VX/DOzsAFzZ1NXbjEBHECqQu3Q0sZvsQBBdHdnj957AwQDKrOwIjCDu1qBk/0
# DATA DYBjKJxwNISlFvMCfsYTDKoWwdE32R3vxg05j05uVrsY7l7gsvvp+lz1cDr4EWNRgLL5w1xdrKdI0+zn9tLXmwHEq+8vjkasUsRM
# DATA /qjmH2h2WYePkS7CtNCaiLsWvs2aXDaLj+M+xA+PZo09TrDhTtSLxunpKcT+nDRMq5ThxrYYzqzjtqF4SK4oNGyrKcQl124LjCQ4
# DATA qR9v7LFlfS1bwtNbbZRwh+2I3QPzAxZc3DowgW34jyHbbUO+HdCh0B6G12exr+majgxB20fvLDKQanQABnNxzJO3b2njpLBRlpko
# DATA IRsIV5Ql7yf+t4sshz7xAhFO90aRlrG61E6f5SWOisyWhZ1V9yTmBn8pg6HxgyQJImrpq7IYu8dJ1ujtL69moHF3bn23nry9egv+
# DATA cxv+c+eCMGx5w76X3Io3Lc16ioboD7LS1Q+wIRYtDG7m5Kg3GOb9FnKMRDuA20FkMngzshC1qL2ynuzR5o1ZLysm7/c+K+qTUY66
# DATA ZJ6Ye2BCBueZE1X0MHm8vbsHuwI9Zv2oVuicut2dTChMzhrmhAIF39STGuJVHKmNPsscv5JiPoRD3J819Y0F0S+9qutQAJ79SLXe
# DATA nM8OY2qx0soGxRgIa29GlTUZTaOW/gBY71urq63VVS9ohupqzn4EVql46KFpjsvqWumbdrTDfL74i16hS9T80k3b58z2l7uqOv0D
# DATA YWMePc+nSg4twAe++JN5rw8y3XjWQ+VxGwB5eoMR2aCMazzc/BwWT8AEeO0kbwotjgpAF77LTNWszodDTFdUm6b7640f9Bo/Wm18
# DATA t9vonN+u3757ob7x4uZL5VMSefvjnJj10WCG0nvfZn5KaB68jTnN1YcYMLeig2/mRfekN0EBhe5EIKCs39/b/P4GGkDUzUvdncCB
# DATA LH2wubv+4cONByiHDU7UfRIfP9x8tLlHT/MXE7ArwtONzx5v7tDT8ah7TDlybRUma62dO3ZlMunUbO8Wzsjoi9H4dKT1Aomuicxd
# DATA 0NM6tAMe8qADtk0CN+5iAUI6XM3qXgn4rDub9o6OBoe6jFzW1eS9NjUBf3x3dfWdte9+99bbd965s/rd767pWwuWwh5ECi0a3eYI
# DATA PbcT7oXau3O4wRZmEcFH/tkZymaRkXVh9866uhgNIh2N6XmaNeeTiZKFLQqfrs/cULa2uzsbu4r6qrV8sP45/PPpxsb34N9H21t7
# DATA n8Afn2+s78jLStlCFaq18RTiDLD5xHaL/Md6Uzh0COPQCXoEXAAbkmZ8M3rbz3umHgO+AJ8lB/nhGABATEF5DDi1Du24fZjJfb0l
# DATA Ox25W+1j7JDZ3dbY4Te+vdX9ZPvhA6j/rEj0GbiH9sjndFyBr/VZQ25ucIB2n59aOmIJFHlXGBqFn+NqS/SeH+TTsWKgvVGRQKg3
# DATA HliG75GkoplsvDjuzQsM/jg8pIQRJ+p3Qg0kfMCbzgUXNvP7bb9Rc+DUbK4FqRlonnFPWQqjycdFPDgQF8YUqog9oGYbdM5cZG7e
# DATA ItfkHvF8D/0l29FzS5MOldp9c8+CVSVH89kcl2oE1sIiQQdsq1eS1+vYVrXWQOh2xR56UoDHGqXxVAJN8iO1uPeUvDxT13rq4knv
# DATA LFGtjogX9IaIs5IUExD4Ne3oPUO35BWHFZ9bttVir3m9xVu8Boa2r8MF1soZdB7oVUqZCC0N4sfasnNLEbvG2q3G7bW9W7dbb39X
# DATA /d8PAtialHv6EFbzQwh9Vu0xCXfe7WrC0TITC94zyMI2gT6OesNd4OsIPwbiKuaGBwe/GvL7LAuA9VJhEgRffDMSRQoZCzeNcS7S
# DATA Pve7vVkaiGn7+u06wbb7cye+FdmdBwhTZFvgZ6nMHzkXxLQNYRY1LpUlDbWmz4cQ1YyzNv4h+S4Ux73++BSingsxDFvNZcj3BDQ7
# DATA h+NhS5wFFrlQ68ogYKR9Fm4W+jsldWG6ybqOm4dY4prtNflf4M8nauFA71QTQ9GaPjvAx/oJlpRD9YoXhS3qIqXovmnWx/MZZPpy
# DATA 7wta4c2l93Ut5P9Jo3TEZKg9Ei1crdE2fbNqSC89js3WbGfNbUH31D0NdA3J3JwB0Md3UbZRt30qAb9u31qmz491X40+1hFVpZjK
# DATA QWnqTxRVpzkn53ZJJx8lGiKcosBUECxVvGdb4yTcwlKzKzNKCqnfgWgq12pbWVY4xHXVe008siYi5Ap1qkbeVH/uN9Y6/j6pvDas
# DATA 3a3fvQP3BtVctszCSOwAUuNqfV8vKY7BTAQ7gnTGnIgu9JrmCQyXJ8UqcN9hwPP8ILy+1Q1nM76WmL+Vb2Jgmxn18z6P5jvJfbM0
# DATA iRKK1GaZoYpSezAm+XM1htPjnOo/Qc0NcuAe4M6BsxZIMHwhx/sjUaJBPuyjlOlc2ezBCcmKSzmQmurRWn5ZjzGwMs7VMUSRUe+p
# DATA Vw5J4jd6XsiKoLcZ+N+CVKPfIgS/f9/GycdLq8GTj7Lvdcw9d01yKFOvLBKY7WzdanIGz0bIjs4LNbO0E1zVRuFkpy/IHwZRAs3h
# DATA iTJxBAS+kBsKOJ7tYfSjDhIt3S0bkKbJTxcarfUmA+fqrcmkeq61ujXUPkGwLETeoJn55sFZQ+8djNNxaAKIZCaAsHeUg2HMmgkk
# DATA eJE1fcrgDGMldbKVWpgXGopaFrUHu8RjaBwmPgtwmdTR0rFXBeqZUV4E+w5advY7lNmljnNpefT46KjIhZp8tZ6skReEW6nG9Fs4
# DATA Vx9QjW2tOaSfCBL2hyjcmTdUvcvYUMaNA1nhKwLq3U/xl5u323mBmxu/CINjoKBV4SDSFGSWWY6q4vSz84FGPlaXOTRE4wrdI22g
# DATA fthLEDA0UffuwbiferGl4G7OiMf73JtOGGYdqpwygmn0zUTl/X4wJ2NJzqIYNY3hrQVCJ0IfTCZxL6g3H4GXay3Wj+wezYW+u8AP
# DATA Z0VBpsASCAuAS+L2+UAJxV/4rNCZEOimqOb9WC1l6hTtTqmHTWtkOb+o91rQvXilG1gF30FB6Z2DcYp1Ghje4aD6s39Tg1rWkBzn
# DATA PLiWPq28cVvUhwuHYmARDZTIWJFWl4wBm+RfOp9N5rOyDOdl9mTyhjFdRm0ArMEB2JJVPQdj8KaB2niQtmw70riia+Phc234M2UZ
# DATA I4aQyQuGuETnfw1GV098AJnBkfheDgpdoEdnNfFW8QKoP1tGparGpW7wCdgJzuAi40yAjqYsmofHqkM1QWRF13g7tcFXgsZPT7rG
# DATA 20FKvqKYw5HA/i7cbQjb+v6T3b3u+uPN7t729za2gLjuAGL8IawLWCTIPJyYFN1aRdx2qnq0vvODD9e3uk92N3YgWS9q8Fhn2usr
# DATA 4UnVYFx6RCJhI8bHq3u8vrv76fbOA1md/gT6JCbHOBXwT8MyQEIzPAP7chOLmmPB6gn9p7zTtUxrF2yVR/4KMgHgIXSpIuILePUv
# DATA MKDcKsCijGvAokSDPgF4Gsue99OBJ2nIywhsQyv/tNva9Zy+6GKFVvCh+rPFamD6nMrbGxWeF6hHjCi12wDG6ooJ+t4tNjH2D1kv
# DATA Zhi1KGx1slQWLCzsW5FVsylsoyKqd9I7A0NtXap2XetLZHL4odV3ajdsfSdTdwu4lvlWXwobcleXZDzxoK77JGT/EC/EVCblLw2l
# DATA qC8tupCpMlua9wpKgFNJUH5k6e8Pjo5yhO6jG8E9bHSs5gx4iZJ4PW6M/vrMbM9T7goeC577VE++eqj/lHFWrehwL7IgGNUdhhuT
# DATA qn3H6wk4cJS6kWN1uKlsl70D7gsUEA6R9zBrW7LI6dztodY9ahsKk2ia1vSilEFLsHbLlulEpNR7mDT8Qz3BjfoIc2T6O/dCK/XA
# DATA rnTEgkIrObdCxgVIh73+mXqobrAYbDzfv64X5DrlVJtruBEornW7lBHnUIkn9OmCz0BRp9j2rODmqfvZRSq7iMob9ApkskEZeFQV
# DATA LWP497PzwnHBuhbRsMfTXPXg2fHM2M0lR1T3dRKem8kOWj4SuwxufFF/etZVQo8f3JE+UKunnpsIUTLMExkMj46L+WBif84UYYUx
# DATA k1Nnel+6FqMxf3asDgl07QPc6Yn6ANgc2hfOQGHtd+s+bNBh+XghuFB0hqUPUMyzdhhU2B1UivKC6wc0jfjLZqBCyBRed3lRQ2IA
# DATA NlBKZcZkonNPm7EjZLGcrlv00mpaa11qI8ik0UtdqbuVJ0GVCA90WC1FDqphWubuzXhr30nWrW8S2FeU/DscK3bLOqbEgPSQBzo6
# DATA EgOAzehwAMjzCM2fHCgBtT88oztgM9qQE6v/+lMcn2Z97dXci19XMa/yo3yfx0vabIiDH8D+nuZw/ibmnM/Gdj6iQA+w1Y0VJO1o
# DATA nhCOiVLZLt91XbU9M5WVx1zmFrNufdtXbEixFTNsJDuaXzuQabG9V8Ik9QD4jHei7JJl4Qh7FNw7wuBYGcosjpoq5Ya7n6zfevvu
# DATA 7pNHu+jXQtn0OAyiWRz31MvaxEMrPs5f9AfP4HiimidB5jGhVKzq99NRSuYglIBRHy9ubs+G44NaeoNJf5a5PJQocp+5GE/Tdd5C
# DATA 1zvA6iRnlIXMcyqm3dqcMvQQCliu46/FQkbXm6LOmsxf9xIx3ahXKrDpuXoM1ncWvZhPKcmPjum4j4cqjcISXAmRIAyyRnkIHGpT
# DATA HxbgXqS4IDvRb0paca9SS7VEmoNlG8CrSwOuLhroAD3nOPS8vaZu6LFGUEoLoQKk75fWHdrKxOuy7ijxpEEgf7GI81hPztBMUB7d
# DATA Hnygb0INvglVfa3jzaOh5rDT1lBL7t4B4dHbq6tCftBh43ayW8na//uT/+Vt8AOk+6axKUbudCY7EkfoLoyUXRTAesm7iIhyRffh
# DATA P9rd3nqAkOqlVxUiOFe7cZinhshgHheSKlG+BL0Neek1hZlLEABsXknDgNarqmhzOJRqNisPyl377yF21c/G8+3Hf75z686aF/+5
# DATA trZ25/a/xX/+fuM/t09HyXikhOkZonv18+TZvDftJ2ivuJd8kecTjHKCA6Z4CII9oF/KmfWBeq4OJBSPRoLiDY8z2YkQTn5CgBEm
# DATA LlMdxdFY/xhMOM/l60eGHg/zF/bHfDYYml+znon1tEmfTBxpfjIBUrGysgcuhonOLAp6YsJBxNlKV3a2t/e0pp4AgE25BkIqGtSU
# DATA bOXBxkfrTx7udbc/3drY6fKX6c3xZGY/SleebG16NRZIlPr8b1kDTQ2Jlq3c397a29l+2H28sw2okm5t86PTmzKpZLPv1whLNB1D
# DATA j3c39zauWktBAvv9h5sbW3tX7spwQCGBj9Y/60IF3Q8/39vYBadIGyhjXsJzJULjFHb3Nj7D+U3T/Sejwayz8kBIc1bpj1uftVm4
# DATA pisIhtse5bPT8fQLkA+a7BHUhywXUz3PK5RLqn2iZJkBGrC53Mo+p/TsrADPbKsLI2SjXNl4kR/ugtth25xJPo9J1ca5ib1StFvD
# DATA E6+QSyV2EzhVW8k8K/ubhO3cWfm0B7zuw7NIx9Rc6CXd+GjzM5idfTsTWzATGOvYeQr5oYeQcEY/Usz0AFb06UgKxYQ90adJNCXg
# DATA BBXtVC/9+uPH0JLX0H1c2SK1G4S7dJTun9svL9y+0H5I9u4/jneE43G5GJktbIeske9GmBEOo8oc+FxyjohlkkPZg0PQgJpxFYe9
# DATA CfiwdknmpocVKYepdfyvTEinbym8A53oFuNqamhkczDpOiUxq97AZPRbcUNK4GY9eDHMEVBoNcE0APhiUHRxwxz2ipn7eI5pe/EG
# DATA 5d/WJHjlesLFDjnkd/Mx1KPmb5TPpKtR6phfQSiktjKTp1MtLRgzVSUmgJ5QX/VA6R3p6XongyG6Ag8mdzGKMW2lZPa3KK6DSSrb
# DATA PFIHgezyA+jbOdL4i+T8fCXBNPMsW8JvvASB1AhqquPxWMudSqQcT8GHqrG2qu4hYMU9w/02md1TXw0OTyb0aa6uQw0d/fXDuXo8
# DATA UTceLvL8bnWhiwvdI/hNHRoMjvDuf304vs4tqqfnNA8XSQH7IjnH0V/Y9/3peCLrO6LY4ZIx6rfVo1S1qf8DoqIXjtIE49TWpvNh
# DATA ro1xwqAEhygdHc0o9oXCj/EDAuHL4QGuhz6d7jbWNTVpKTHwDxNLlFVbpG5F4kN/N+8Q0IPWy/VG5L2KSasTVTdVp0GBeqOCLooQ
# DATA L3KU9nP0hAi31VPCno51HI8g7dAUlDs4ZeZ2p4fTOMT/HuF/UyZUov0s/KKiLGcYO1SXxdPBqD8+rUEILP9tvAXXkR71zahVL8kb
# DATA +XA4Bgd+9BZUo7qfT5VoiAQD5EiIJ0+YXCaHU3WdzjlZOc3Lay8/Fo0uIeVkfY09cLV9IKiKmratcTI+Bb89kqUHYJZGtgwaXcUn
# DATA yO6sOXuhiN8AMOkAqqxpCbWSMHpT9FL946fFDXv+1Y+n56CXwUlQF1jFL0Cv03ykpMrNh5tbG6XJN2NTU+Bke5Oe4s5g/MiFc8Zq
# DATA D7GDYk6TIpLmyURd5vHIJpS5hicKbSxgS9cYEURL0I46K+hgJDpbVlMCv5Zt+pqLgAZJNBLyxRMU3wxW0UGigvC6yxLeveRo2HtW
# DATA aNZ8TxG8pyIQnupVC5zDnWPucxPiE7PDSdLHK8W/t40RBZV1ZeEhJoKCwYB09hYsVgpbI30X4zMv0vjxiS6UbFTN0tVa5DmCP9fe
# DATA PqE+aGIjYXlZRGFnJIC2M65W6NBd5V0lpY2d/GhO4eUJl9ehEf063t7G0x76UOmbXPPkC7g9TUA53samyFsKo1KVSNROm7gXGzF4
# DATA Yg9176hv0fagbg9tD1qjMZPoZt4atyfTQZoJp4QJ5LVlLDQxwsoMz5wTOC7IF55zGJrvPFOOKsZ5Sm0JnYsTsR0pLXsXECZqiDLS
# DATA XZQnGuVqFNnfXa2f228u0iCVs87NMBVVO3KgvJe8xTW/pW7H6gA9NSncsaOcfVB2kfvevsIFtZ7cqBoi8BxFF2SvtWfHYDRzwlJt
# DATA Efh19+23b79dtYO1JwVdr4TjpOo5+HWhtqJ5ejxQnCBVz9woaPWgNNEyTUbg06ef074PXnPwh1cE3f4iXwMhrmXqn+5cjeEaolSp
# DATA K2aufi0oj1GXf5isjldv3aqanycjcPdOnnz0aSLWUdcrw0uoIZ3CU6i681mPwVZ0IeqGz7/gaXO3u7m7s/FxTX+l+4qjkQ9LBux/
# DATA F47xNcbJQWB2IGgjhKsnpTH1J4F8TZxBQ7+MPWLtlpfptKyOmg4/cy3fbjSN+qZQd9+8Jg4xyrNp7YOWIg3ZB/urje92ztfqb1/w
# DATA ga7zkLJKKg+Twt3C/ALz0Qlf9MleXMSINZMeOopedCpxIqqxfhm65yWaAJ6pjiDBjAO3m090RrCYQiUt/RqyRSzxFdrs7VLEgYVs
# DATA tSK1txUjlm2LQydxLzDHWAZI3+lg2LnKk/oNjKB0FHEvBW9n8OZ8Q2sukwmwctXk0IV7ep343RX5mFHXwl3gZPw8dxjYVbkJQ+K2
# DATA LImoUMJoQYD9DzCEFh5loXUUHAToHfy6pZ3NkclOYrwVv5oYlmqdHaiWZVgsqid5muizkH3898MtzUDjHMSsp7qAdfWaVvGB/9YY
# DATA qv8Omdr7wNMuwWrjk7SI1QorumJ8CL7jRJU+9dXp96mZp54Wm586KuzHuBRsiagBw+w1jtYbHzVbNztvZVqJXbOcVPHWuv2VfZD5
# DATA rNVfFezlwjkKJ6eS9fo7SVMHbGx/rePhGgF9IsHCfnStzbQFLvhEQU56E8JsompudXR0bx28mPAL7/QvP5qDfDgG9/nZWHVkPDtG
# DATA 93vU0kiXf0VzY1YLprUW4lDd+00gQIT8OozjRm0/wtg6YmZ0AkbJ7MDcmdoo/3Q2Rl44OksNK1L/zQTqIpqJ5MFdyHxxGMyLeBRu
# DATA 2uIF3N3jtByeqYOPvjHGa8btjMPsrLhwSOMLpJNF0lVYfclULZQ+3FhuNOnJ67w5F2h6D05Ja+XSPfLmGCxsauYuLkuU2Khg7Glw
# DATA P6+zEyMcWHW7Z0kmy8TdPVu55ELazbhUAie93T1xKzLLLIEN895oPulOMOMsIUpqh0lXvaHemTzuMkcWBVGStqp3UIyHczW9BEzQ
# DATA bLLxiRRMs6KCaR9phsQ9wq9aMM2z4wuB9GFSjiO0x40p+EIXOeXtYomhyEhL1KkIIEIsubatrTn0mDfPM+Tm3BrPPgKPj4hLdwDb
# DATA wYBEyO8fbn2vBu0YXr+AQAdTwEKWmgXTzwsJz4EylgmQtDODpwOUdFO7mLKHplcsbIDpMzixTteNuKFjlWphaxjdILtE4Q5OJWZu
# DATA vr/3WZbFm/WrcGSoB5s77pzGK6E4bK+iWiCNOTXBdOkHSKVgZGvyKQtXrvtFll16XZHzysWJrTAfV5ha76wiuCqdVQpz9zrkHNjg
# DATA gEf4QDxdCzbAyVi2tx5+7qdjsb+3PoTkKQ59qjg3PrBpVRaX6UFMscyHF77BU4ucBf4zGteyavm7dMXFUUiiO3/Z3RHBLltuR3jE
# DATA TqAjG8m7RqHgDo4uh5ZD0Wzp5u/LnWjgcb0e8ELh1aKPPq3qtjw7arxrAS95cx0eD4b9KW8a3n+VnMWyZMlBQnGMu8ARoroZi+On
# DATA 906Bx2dK7aPPreLfDnIP8A5Mgg58I3grQYi5kQyA6IwzVVkYhzOre2oi1cXgzFnWIrKuZjCao2LPmm7WxWAS8Qs5i/QVX7WPxiAj
# DATA 64t5wcw70uY0N2Gd+NtZbF3CFw+UIOMjy6KWgkGcSqwAhDVyGQOA4f7WBODkcXC7hRbQWmzDgUNhfMPxmXKIKbof3iS8nVyHr6zd
# DATA vf3uHQsPAJ8F4r5Py6Bzk95gWmBe6yIGrysw5Rmkp64xWUYYRBduS4broSqW2IkCg4NMypSuHuNTfe0rgSwBxI8DgBVALBlMy9zN
# DATA SEx+X+MDyPnQxaF3wWumjX86R1zC9VAWdoTsWWZXiFH4DlPqEW8KdDYg0b8Gf0+7kHrL7lc0zpvnVc2SoD9Uw1A7kT21iqTRwK8p
# DATA 8yVDN5xSOgAw5TnbDw+16ETTSsbBrrQ4Fpkzyd4mXxHipWOCECnYscUd7B8qkeBnsFlTx/1LqyiwFp2Es5MZVKNZ7/C4yziUYkSo
# DATA noU1v8r87lB1XHvlDId7h9tFz74sboJJ9wnNrLNvUc1W63dvXaR+t6u3HQ9bf+Mt+htYcFKuHGKcLFV7k7wKUvUHt0p7AkUiiM6C
# DATA whhpp7rWLI7TUJozOjuHxFENDlVjUe3JaGDiVYIgY71U3AEdINRvSR0YgeWXxkCX6UpEKUjiDjpzKkr6LXxWA997xaoKGamlO0E6
# DATA qeU7qDtUAz6P1eMxuY2wP/Bzv3UL8Zz2Uy9W4KBXHD8dsaNQ0sjnT0eIFuTQUtiIVA2o6BBTFeQTgCzND5PUbFZTBsZFJUAzkEUy
# DATA WdJYohMLQcJwq2mb+vbfbmmsP2dDIFIJWiQgAoCVh/y5rVq9IlpGheC/uhAoMorBC3bsncxHh7M5hQ0fHvemRTu994c/fu/9WpZ6
# DATA tYGJZZYXE/CDxFZV9VCHVwpayRF8Gl3UnZsq+GfVsBjDJuFQ2E7in3ruRuetlNPJRC+HJf/DD5xl+w7jK/471GIQxgz8/h+d38vW
# DATA Dx0eT0Hm6kGeKBjQe5DmApUa+pmpOMPnDKbIzwr/plm6TbytwgfdkrjL7TR9jJTsImGHa4ZiqQvEsACShb646gEcm0PyhvRwyGw+
# DATA XP2es9+qPxtvN9fWmqvek1tNHQh4IaG0eEZASCetBD3YX+1A9brL4sVah+GtFb1Io0TodApi8RTxG/2oBHSn20yR69Q0EZ4fnXZ1
# DATA QALiiZi02GZ66KkF8uHOtGAI3F6GJEc3zghkenjvJbKkuvnduiSVoInUcZyJPkL7stqW34bpLn+uoWv1tML5OzTpgv0pXaZfICNS
# DATA AiOMOm3Abw4017ML/zZAJQBsjuZRkaFZaVH0xsWyGtBRg22rBTXzwL3lEY76+YukHcwxbYfjAboxQpH35KK0XBxBnE4shluPRka6
# DATA L/j0LTDaOmsqNqUpgpsTP913avQx+qh8m7sYtyKYgetrnlNjFq9wzSx5udQAq00cutpb3OPJHnghSX0OjJ1uJs52DcslPgpwMcij
# DATA UNduBpsxAIADnsZSzDb6IU/dblE/1HMMoTMZq/VBhFXS+x0XJtB64AHXdxkpGvcmA/KOa31zt4SZYhhfqPuOrTx2CzBkxykdNesE
# DATA pcILhA/Pqhbs4zmFRhipyzQOsKTImQUavak4jP6LA8ACkj8hBj+LNgTIunwjMrcIP4ZQQ/zwopirEx5Df16i1/srd6U3ArgjdRUf
# DATA EKAeajV0h1I2Mj1GHwydm0TmltaOJHQ1c4oHkM7yhkT+M4g0qvkJe5m8b51MHNXOJKP4C8+fRH8tfFhg9WyFi0zOIssIzHPijMHR
# DATA YcrlcZDRatQU5WjShTSUuukl6vYjBUGlGyjoF2xhvVIWDY88HKKDKBtDLEkRNktCNJMk2kq8FICXptiqPELQ7j3boTHBAqUr0Tpr
# DATA sUrTyuOP3KNEgnW3u+kjI1bwWRaHCLtJJ/6SdOf3Nm+lW0AusUnehnyCNBTFoRJMtEZqJexlfOpcyoQR5/fAqM1kAzxLRmNve3l6
# DATA WDJbF5rrCE9sHRN5Mn4OeA9GRU4gM+IBOHr62gEZ21wH7yGtIZgQaFvb1QQLZoM9gL4C480yR0PlIkzbvhpV1mBW4mNgktWO0cAN
# DATA va/xYiE3DBVh2ETtQN1E/N7pbJzqhl13SI4ZHVIMQNfEmWlHXGF10XqSjzBzVcYGBfxBylm3xwHNoXXRIpk347VF7pxZVinw4RKb
# DATA rC7sRc8uPmJbmxFrwQa+u6nzN/YHAocyDRWO4TJxaLG3mdwod7GdjIQ5YPywuHOJw/c4Uwkm2t47nNCpQNj2wKPWUH/drXbixlMv
# DATA 56IRA/3yFs8foV0+G6ydZUuBgXlLR5HgsbXTVBbLV66ZdkwAPy9/aVwwhMja8HeXWRyHYIVL4zvD+ZpmF0WPNmjX9r+WlvgRlnjs
# DATA pAsVMkfpJbx6FtYWbil22+OdFff+CfesHnA7mIRlNqS/rrXAZY59omIec2WOfVfcwp6LYWQP02zfXLyVjQmKxqsx5QqfLQ57o1KW
# DATA qHlmXbDCJfjpig5f89PGCa4T3BS4oaBJx0BprOVw72Gj5HQ8GSCbA7iOJugfEcOqhj81vF2zL1MegX+HYjxBrVyXdFWOO+hO82Hv
# DATA rOF41zbAu7YJkK4p+VA1XVRD6TybcCeMr/ci1yjwIdWesOWeWQzl4MM68J+1wcTm4IT41rSZojSgfqABdUKSwGASuHLF1J9lPly2
# DATA NryC6H6Arxlrve6g68cE/kRNFJUQCUKbFIGbLZoWXAU1WrZBH/GynA8mF00IRF0J0yw7JB2L15M7q9+9K4dsBLej1ECwPB0Z2JXH
# DATA 44KhVwpQtqiGksZRNfSK2y9JaEPYCX/CFFW768FPaOdGIPHTitDh2gctjB7+MeMwZAG8gw25Uqt+kYQMQFVvQ4/v3LnNMccJGx6S
# DATA 69PDxmFPVaGG69XWUMWvO5QbDNuKNj/vTQc9XI3awrhntU24qzwvF4nbnyqedZQezpjqYFIe9pOgdJ2VI1ErFXYfc5p27V6CU6Sv
# DATA 07zd9Uv/Ju6QD4hmSxmmAWhTdr5WRwOrTp3tN2knLLI57pDCdILSd+VxcnrYbnvL4SQ5ks26h9CfBMcoNYh62uH5ktwZO+JUFEY+
# DATA F03AOVBMcZ8qwSMUSq4VPY0wWHAeO+lNgY+CRz/RD+T2yBfMHmvBzvK1VMWxmuRDQnE4yA3EbnqJ68WREhegSeKNVQZX6o/ahjqY
# DATA dzQIyBcwON/XhsoRL0ToKuHGhbPKPYH3mch1CZ+VXCddEQUwsBJfOCkzaB/nw4lj8Hdchqz9R/eey5cpO2r03rU0RpHpno6+AWg6
# DATA IAZQONhl16vB3VRn0LpBg4tWcAn4N6e2LHZweKlKpnnJezB1dok1jrYpvMEcabRUyFtZ+fceop8UUofjQ4PjwMh6R4ej2ZAcINTL
# DATA Lrvs6vbhWRq6tpmiJvtL6LxryrAH7/2djfU97bC78+DTnUXOvGBFuautKG7QiOd8a9v/fXveum7Ql3XBhSkDzGY9c9JfE9epeYQr
# DATA KP2T6TnMV3fjM1v8DBzt4hAVgHoBdkpn2uI6vi6Fr+hQlcL1tNJPo5bsK8S5loP9cDSWPjgiDL1oYUsDCIgzRMa7otS1VBTrcWWE
# DATA 8w34UMpd6qphwodoyhTFp2C1Wsz81qYsdPZO1169irea9pWuclO7sllvpcL8IfVsQvlqrIsrwSv/+noZV8JLaOTZqro1lo6ZoRY+
# DATA FDPu2dCWLwaK2IbeqA5EUrdefXmHW7+/xlk4aWXnyfd1u5ewJmc/GNo4tDqYIcBOpb51sqivA35ctwk4lrcf+5u17ztZSIh93/Oj
# DATA Wjdi3edj/GnR5qneQBV7pGoiK/fCa05i+USWT2akF2Ws39+VJfPthp8WNrwppNRLY7FdjTxzT1C9VBYFO6qlhLJ7OBsiZR4UGpyu
# DATA oQQ6VC4uxt8VwpkAREzTqxxUqfcC5/Em6Da/yM+KmuSQMY5RGoQbGWZPNT9qqHsVJLJxG7cBZeDDtkhXV/c6FM0/Y/NTTE9QjbYS
# DATA SSvDIPMlOT1ktqQmokfrG30NfzU3trY3tvbqifm1t/Ho8d7n5sHGZ5u7e1WJWspJJR0AzzBLC6jIPUWUG98agq4zUPQ6UZFLQRmU
# DATA EXAAdRS2ZOF1gxpCOnpiAPbk84MAyEqg2VaAd/weIK5UkyDxB6gaeA9xAIgqbRFUPADXQLHaeyWl6wWYQyQj06r6iSuxVkq2afNp
# DATA eqk2jcf288F4XnQjASTR65bEmUD1bryUmRxULXJkjbM9ELpCNl5mshLGL/7SsSw7r1YEspIFdQvYoPu6naBxOtYbz0rtTpl28Ip9
# DATA aD29IIOOCE/Ak7DcR4n2y6JvnFGDKi6QZj1HNDrTbRep2BnCayKdAhlHG0ygC6gn0cAtoMOdwE6C1bgoEOUYi0ucBoGUMsZAvnOK
# DATA WMdafUQyGd1owcbC/mnPVcq2Yo2gAf6Qj+Pg7E9fK+LXFoddcqrw8RIic48bo9tFJ4mue2IDGfKczb0tY4a0fiOtRAKNuUez5fZK
# DATA vba7tyW27UUc8AwFLOcYulPDpmjn/HUi+mD/MLbliSF0ufCceT4LWbRpr1AnOLNhkZKVcY4A0tf+/GTCls3MX09SuxoF61XkobAk
# DATA ucO8jlhIONkyaCECchGIUd4OFyJUoH9xVRPG0oEIvE2MvoxBsfEBq0wuuLTEWW1NFxAlsov+rUROmt4wjIIsN2wpwLZvglDD30e6
# DATA WT7AygvBogWP0PVld1zJpxJHzslhhunKrpTIDN97SbEozsHJ5IWiKQ0a9x2PX0m8COOidVIpU6t+g2gf6rbA5bzBjuj0HXDNtC7C
# DATA HcwPVBRizNlgJhoxGHedim43uNHKIkgoGxNy3gsTnK0u/LihyWo8UZitCoXvqtrUbd3vCKQ0ixcejNDMEXxQ1UCgsiubNifWUyc5
# DATA o7KxTGeYk0wH17TNgoaKGpSOKN80ikhl0ZIO8hsI8K3ytFzpDotsXjqJSL/kTpTpW+kmJGOn8Ush8LkiUwC6xNE+VuwLh+T3xTsG
# DATA EojECTf2emLSdVME7xKNYaCZcyD5nLoxPOEaYiHyC3X74EQP0HeVqtJFSrTFirQ3okyLqLL09m46F4aSe0IYr5G9plegO3cMYYfR
# DATA e0elsQwoaWFLyMZWTYXWDhDfMrod/hlTy1XvWI/yWhikymtpHJTaN/1BgomjwQsIUFI9btCiCuSi5+NBv0Dz1E00WU8V5y8UuZ2O
# DATA C5tSYVo0S5UJ38IFXzd7afXDlfsG8yEMno7NdFmjp2Pk9GCIoKIyYHtpDmQUubghMLKTSHiI+9TuEw4IyKcGEaQW28DMALV+6kgX
# DATA t7YjCE63t0Vz6FCpZplQcB4M+G5wjlxlmvnMYkK78MwLDlCcSF5KK+STUJNpXdCzSnQMo9zwGZ7QcGCwlEOpWLFaSehay9Be7R57
# DATA 5Xx0srJqg6+YJSgo4dDL4ac9JYHrtV2PB6VVgEBGy1vP2te700a3HErN3kYTKROCne/ucFTWRbZ5MKPLsoA3t9krU9nTEfdX640M
# DATA djH8ZNlcl8YLRTtSrhnNlrBQlJAfuqm9abrjaS9IyPcCHCq2KcqnZRc/b+/ILFUBUzFVLJEBmZMe/+vL/4rebLAtv6Hcvwvz/66t
# DATA 3rq7+raX/3f11jt3/i3/77fxPz8pr/5dzC6Xn/cQFA5FNFsvJE1X35ufs5PhJfP21pPH82n+GPB2StL45odKmiiiqXvPzGNImq5I
# DATA wf31vfWH2x93H6/vfaIlDauyt6br1JyNrpI8esPxM/K1BJc6XYdONnuLM83KhLOP1rc2P9rY3bMZacGhF1+BqfnhOj29S48w9lHn
# DATA qL17J8xnCylZRO1ont7c+th8o967L/SHd+9EOmdKPdh4jNPw7srunupRd2v9ETq8Nk0KJCL4K3+0/WRna/1hpEBD5A/kwij1R6oi
# DATA 982djfsbm4/3TAFb00Hv8Iv5hCvZfvigu7v35EMwE6bvXeuPcZPhBnr/PfhvMuyNnrWv56Pr778HgP+IGVTks/Z1hORUTzEY7n2O
# DATA 9XjvJv18b6KfwO3AegK/d3Py/ns3sXqI5Nh8sLG1t/nR5sYOhQkdjk8mA+BoCKWmcdQQRu3OOxdPf6C2xicbn0XKHiEG/907VGZv
# DATA +3sbW6Wlbt+iUhuf7W1s7W5ub+2ipagJvcLInsOiwH9/SP8Uz5/hv7MXM36McmHafMHlT/MDdVQHR4rZpxdq9x8Oe+qKvKsmm26U
# DATA 9nJpdMWFDiXrhrCNPmTjQrjGaqhG1t6Z3qQPnjx+uHkfNuIf7W5vdb+38bljF4kDM7qgjNx3mAlCgG1FrYNCoUJ4jQdns8BdhoEx
# DATA o3CvXpjbEviPXQEAyUJjTSLNsTwPI3+Qi6c7+eEcw0JonSIeL8E8bm59f/3h5gOcRXW1Q8qK3+jpQRLnoZd6mBk2W3Dm5FoBqAvG
# DATA OFW/1t5FfUb69CmGh+GLio492dpd/2iju767u7GHJDjNHCx1Sehlejy4VcQh1eHOShi31zS6qgb4MCDrgPLxtg9MBuHtMaDE9cYP
# DATA NFai+bPbxIP+3bcRL7E3nUVh1OAFTMI5heY0m+kFRQROZwLYrplGP/a6UfugpVjtjyfT0Y978xc/Hs2HP1b0Yn9NdevHw8kM/8hU
# DATA oafN5o3sA+4VZvvcDK8ER9wLF3o+M+GKxfzoaPBCbd/THBLU8IXeEqHsCisawajt9scoaV963znLynvv/eTW27eXOAIPth+tb27F
# DATA EoEZYoY1NqeQF3uC66NWiw77oD/qqZ/67PeKw8FA/eaJKoOMvMwJ1d2TZ1RiMnLuaxquBqqpwPdUW0KyprtrF/oN7hLF6qRRojzE
# DATA DiYbylrSrVOsNNMsyy478VEaDbrMAAfbcUp7AwkW9CaHe5+pqal22vF4usS+JlAKu63//55wAabjmRKWZopswguwpc5I/IVngwM1
# DATA lQUqIkAf/eLO6uoClo0TtPv5o4ebW99zPWnj+RCqcxcsaEwuyvrWfSVeb++4jdbGBTmcwjUfMTrJNFHeZNSNsDLTQ1UGh2Vm69Od
# DATA TfTsKhmCnbe2mDfhZ1ugN87rzyZ2Zmt7r6s+3Liv+vH5pTuCHghXTyWxdA9VfU8eru/gdac0G0SXDDNEUTD0AtuOJW2RtMdqZoPD
# DATA bY42R6vekEe8kwWZru1Zjms7uye9L3Kbg8OmDEGIvrffdrpt/yw/VkjRbKsBWcNGcayiKTvg2By6PaRxQydKpxTNRF2aFJtugH57
# DATA 3oXTUn8hnFhhWHOHHToGqWNuVxtPPGeNpq6qN92jfptaDBTUdiAR5/OyzB/cSCT9hzk+oTWtoh+VOmuwulEuaBlc505KpUdXZXSd
# DATA 3RXyBPAG8HOplB8c4X5EmdDb3uxoRjMGN0U7LcRegtcfbm6tKxIEL2Pmx67IwYLNZSIbipLd8t5JBPHbBGVSiSVzomjQbUG87CM3
# DATA 4tI+X5TtxKdrqN95uPlocy/Mb8K9Lctw0jua5dOFo4vlQUE3etvnwWhc94Ygf59AcE13RKDgNWzVfGV+0Ufmp/mmQrjC8d//ZH3r
# DATA 440HYWqVkqhhh8S0vE1s0rU7FngtDFwzwkDLDUl1DcLCJhnf0NXHfaWafhBx1ps3vI/EbmmQ7RPF2P21lgd8q7Ol2DbgAoiVG7oT
# DATA i0SupApRKogtxUTXyohnrWi5oiRVltTjMsIULbHt3KUDkAOaw0yGnCTeIPuryDcl2s0Wx06V0OfLGSsXbo/QxiiPsDvf4k2EndI5
# DATA C/hmlIvzmoCWTevkazH13qR3BmWAWxHEm1D5O5HHgS6/OmHXMvd6omxc56PN3d3NrY/D273TXQZaa+t++6pGi/jydEoZF1z0nWl+
# DATA NADI7lQ3C1o/+B2wOGxIwmzQt0bPwgXcJAyUdhVfIMQOPwX+t4DLaU2AMycP1L8yK4IqPu0NMTk0tIEo7Nwtk7uB8ZsAw4UQ23vF
# DATA jFxPa/w9n8s0f94bplkFErCtpgkwlnWs6v4YXxM2MAa7ecWablInxW3fwNCBv/FYeBRd6L7ftpchdzKtwYeEOkyfvYG+THvgLQMV
# DATA G92XVHTH1dW7Z6NZ70VUS634sJrGyyusI32MaMZQMdY7zRjhwjnCy55NKXix0EVGA6i4RDVJmn3M0YSnIp+xcHUNrDTF4XF+0tPe
# DATA 6QUpf3E3QaF9/b7jh0+6b72DtdRMaRFqfFqwuWKf+9ApGQkUFXjYjnIf3qFu37FVXrFLEYORqh/v1qoZFwYo7KM32eoJz/Wgj/Fy
# DATA YNCjKAITwID4jhD6jPMfcK2wjX2orOMqnK3xTypZdVksZn5ZDWmsPa2u9doEI5aXr4mfNkkNbYDG9XPY7Ce9F4OT+UlZihWZT8VL
# DATA pcITzjUZs52uEPSYNTOda6vghlTzZvX23dWsk2VXIDYyYpzRI3H2aJmqcNsZUsBsAnh9W+9TCnDXG9Va0C/TQ/zAiWgf9hEjELZb
# DATA mKfFiY8ihKRohBTZ11ygSD1C9bB5qOQvaApiIUe6UR6fGD43ZjdK+vTF6ioquHU/eJfwT594ZwswgC4/QRoN8vyc9PsXF053tGCP
# DATA oxQ2LzRgZ8vK9FR1VxGe+xufbD98sLHTBTjXjc/2vJ7QzEHESs2bV1cpnGJSD+qFNm/RVoRJvbN6J/4qSj3O097BeD4zNnn8dVM0
# DATA cNEcYOqmHF0ieJsupenc2fgfnqjL5QMlqX68sWvFRwfxp+Dd6QFBgB8dAHajORTlZRNC66QZsk/0fWTkmV1x22olJ1kTbJ1wk26m
# DATA S40GxG21bg8fboIRMTTkGwraIYJQaijyZH2dAfVckbCWoWqaqJEHYQV/yC4kF/JuEyToqfPcseow9GAkZoT2y8AXAiaspY+AldbF
# DATA Eamj24pG0aRq6smfzMczdgzODGkIDo2Nts8FmmMFXWKwZUliNZXKTMIo2CvGmrqYbLge+GwQ1HNF/Hl+UlVh9fdXkON2NraALkgx
# DATA LrZ3aPnQj8vMu5oLtUQzrb+mxyD/sX2al1nKVN42McAYXJMmHK5MEzFffW9r+9MtoqxasnI7L/Zbsa+r75itZ0ynZ6NDqQgTuq52
# DATA RNe1nI7iW1N/B5oLVCTBkGIKh6h+u0ppI4OFSWQPlDaX0GZ/uiMH60TQbHx2/+E3ruZm1Q9E3pQou1n5S8PGC4n/6mg4L45doKqq
# DATA 7eJaIDzdsq+KMmsX6KB5OYgW9B23D97tNRHBwH4f+ahQ3KiLrhZtTnABFK0LoEacb7HI1Y7qqSUv2rW0DgS+lWY621UW3GC5H+qD
# DATA k8EhT63sTMkugNM3nvamZwlZP6VzqHB/xGlvAPAveJg24T93FCM5zl+woYXWxdRW92ckogqu0OItf5QXqBx57TS7Ev0Lk27HA/Nj
# DATA XzOZEBSjmB52HTqgDmUx65aQBkvZmvJVQAOY+FKbJcZWhh0w5cxO4BdRQ4Iz4W/OtGlgGitNmqJjPHtxFag6aXCPNLmcOVSVRkHR
# DATA aUE+eXhcnk/e2EGm+aG6QwqE/9l4hvo5ii0FOFhOIMgNqVuhSA7I71vujWoKce8TJLlcoDkZT2qZt+F1WTdWymFJjr1mCTLmrCDV
# DATA X3pgSvkfffeNckBIXD/ImekUaKyfCt6G+dbFLz+TEI8sHDrX24r6BMJLFJhLS0mFG20MzC8acUEHRRYu8ftJ6GHeKvU4iwt3ezsb
# DATA oWnUP1OA5I/DTm7SSHCB4kMgexWVQouV+nI4PtURwUUMhUOmI5gNnueaDejf3dm4xmimEEOm9l4tK5vAavcjXMzX8coqswDFYVbs
# DATA wHBFTcqU1EYU182os/Lv9VHW37PEhbsAzNXxL8tBXpawX5UYFwXcsRcA0SD61ap0ebziJrTU8a2205XS0v3Bs7wASs1RMc3iuHfr
# DATA 7bu18vq/CceKKMDOazhbxP53CQeMkrV9g04Z19zlQR8I/WAwGuMRdHwi5BfqZ9Za6DG7jItD+Tm0aXndnld+RgzXfLy4jweMECCd
# DATA S07UfReAGu/WbU3ZYgdhXh+ssbVUvu/XmSB7dJrzCfiw1bDhxR/ZmW2QzniJ70jhZSZo7Rte/OVceUo6+q178rzJ0QfsB/EDLecJ
# DATA h8N7QF2t6K+ajH+OqglKxaZLOD2whOyRbHOJ0+o2Fo+yTPbP6GsQ5MZV2Bgvdglo6vi2x/BKPHHdMV1K370wBjFzFU2Ivap6xX0j
# DATA vQF3N/bO9Lt2RavoF4MRaWVZq4WKWVRrWZsdvFZ3m9B2dzU7qn2MjXc4ObsDH4GgCH5zkSHu244vYy30PwmCfoy2EQvyRHRw1txH
# DATA EcMQFWDlrp37YAjGVuZ8ELGZlbaBq+GN95ONz8KBYrmlAkMoYmDPqj6tFpvlo8EocTocGtliBraIvR6rq+w8lriUUVP2fAmnRWA4
# DATA ObjxTobjM4BUi2kg7Vt1lzHRs44EjPmNphgMG9nAjedrOv2Yq0iSulCqIvBx2kDy40WWhNEqnmtwDukdsT7csvT3Za2LMNQ0CHh5
# DATA nE8RKpJ9SUogvuNs58Mnu5+HPiPOrV7KthIIqUqojujoYjMktRGjWSRvKseinxTPD6ez4C09xjBpJbO4rt/06qHaGR8+hGQ0a8to
# DATA 6AJkLedqsUwKFzUv4vfWh8FiVeOwX2aRrp4npqv6gsDptWF+BFGQg2fHM5fRFmdFEyixojUnTqIpxWDnL9IsnuGecLUGB6wFJpiD
# DATA 5v0HDx9ylo15kXcR7kDg+xzNR4xDYrYUV0HolmqD9Ga31LayEJCqk+arskSatkO6aLM3fYY9Am0c9+2wi4CV5hc4f3Qn4sGC13P1
# DATA vuO2AkgxEHnfdioJ9aMw93g/hD+6Wter39KawGv8qxtRouoWa04FKBizSh9eUP7NulONWwrf6GK3MEXdamkCdQZI74vxqVWjRbWG
# DATA PiwAob0mX8Du57smWQDSNPNr+/HW9t7uk8ePLyrWkA4GH57aIbq7guZP8VHzxJpQMPkDOUiCgqWYqcMBM+Vor/V7uxM1czHlPbWw
# DATA eBPTDMd9MzZAvbK+t7m9RbqWXZEXe+lDFjkjCw9X6elZeIKio1nf2360eb+rjcmK33afbK1/f33zIbiTS5+gb+W4LXvkgmNHy06K
# DATA GfwzOHpyw0Ax8btbYjgyR9GrUh4zdgrmcxZW6paWe40/WfPRXG1Ia9VxDFd14TEyUFOlDBptWShUxo7ZSshir7afyLzFMyeNAt5p
# DATA ZHvSNe0W3fTXqavN5d4nhmQQlgrC9wnx0jV8GhcWIhQCdCGKoEimBluZ7uXNJKXWihT+NkIpXOcceqPba4tK0JeSnoPY71desGFB
# DATA l7beI/x+yRDuD9fvf+/JY8RprQpJp9xJgbAeVwGMATMSLHWK3IHnGTpfiW8DS3RUNTDtneprdskdwbkdWJwez22k6uYfZlwQmapt
# DATA ihWThsE6Px3mStJyNlBvengMdoFWmf6BC6i+SqSfCo3EG9Ap2A4aFUKdEeu+bV0CoxgFKgW+1NuOYg3hjivDKamGyHCvtXyIHaer
# DATA fXlRD9URekJwyjpBpuNaVDvApRerB7hgli2vIaATm0pJxu4sewqcSzKFMfjbUBYuORzR0lkkQYnZsB4tgKgBebqR3PVOQ/KJYotV
# DATA 8vDELJK6mHy5StWwCcEfPBWejW2IaS4ovHIKbjW5c9gFF6kns/EXuRIhx8N+PRnlp4x4WmcWJZE79DrESNuKza9Q0nUK7BZNO2Ke
# DATA YBEWQLmfP4c5Fd+4L5e6ldIcoz7s8929jUdCBtTbw2lCbZaaQC8DFyCcIuHW4EXTczUY7b+66kb2lK2kUOPEt7QJWImWdGmw0Vob
# DATA ItpK1jQdbVXSs3ogfEli1opQMk2JW7hlws9p77eS1zlKF5nvO6T5k95n5Czj8ND09PSUQthgEyqyFd+pUEC9uFwcMzNEb35xX6i/
# DATA +QixvMRJe0BskLsdsmQM+zxtSp7KT9XfcOCcKYQyu29gBr1a9aLw2U7pcMMD/ONCxmCZ3YS8WbvxesiHN5Jbi2bQfCGt7dpfz1k5
# DATA CUNIzp1RYCeSiY4Go0FxXEbPHD0o3yCEx2x+AJvfl75w58hcTs+CIo5zIJaIUQaRCWwZihI0HdU+uhQV+Tbtfh5N5uRqoFe6I6gm
# DATA UTVEQoo59SSVq+up8fWPy3WgDTkGT8UbnKGKxo1qj6uo06xnkchnuhG5jEZGL/Ii1+3+C9JjFkU0m86irUTV/FCdkBH6ypXuWamS
# DATA 5OKh+U+/uLIFkCuolxzH1xe7iZy5dIypFhOsuqBPRhK35OTNyeRLmO2ws56QijicoRWLimZx2V0MtqPh8uUuiEnu4SU6Jk0vKdDH
# DATA kf18CR9WoVNPzA9ahIjIH50tWLwlBHosVnqJoEVe+hbBxU2r0bgrD/DOUkmJnprqces6L3Pj2NtZ39pdv79no5U0HHrMIG4vNSiV
# DATA lt6e3KsDV0Sqz2X4hrsxVy4jjEY+FWzHioiWsyzkevmLiRJlMUJS7IMge7qz6Az+ThdPODe6ktdcl+4y6pFFF5HD+RR1WO3XkqHY
# DATA TvRccydo0+F7df5tlz/ThklIUgXljT8JZnKIT2dwDdXdN/dJe95tRp4hbhY77/gGZ6atO7BQ7U/z6oq6lORTEJ2VKkGkSpckd4cj
# DATA BlxCRcB19c3cG8nGKFhLiZPQA08HzzAYzD1a7qcrrlE8HBfVklVv+kve9u0Ze5Y7cpxeXph1ysHFExG1g5gbEY9U3obifbxCP63Y
# DATA 6LZST/wD4IvS8WMC9w1vlPyBt6vLx263ZeR6jV21jUZkXJRvI8Ko6KmPulcqjgamemrf1Olu3Et0UlCgengeKmhRPXpkcMw473K7
# DATA LZh4sUQVGp7LDCUyAEkCsYPLcRW2zdzf/v7GzucQUv7Rw837e2lWRbfMcBcfr3BY4UqGi0O2zhKSZU676ROmX+KPF1LLygF/m7yR
# DATA C1wzDMdN1VzOxZZCn43wpsVZBHUUmJUlKo8oayNsaVZ/ZqXCjzTW4fz6Leke8HVNWgj9peBL3znfQVhppNlnbO9a/U6SPstH+RS3
# DATA pPpQnxNP72M8FVtGYDO+iwuEkQt9S1aX5NmgN6Roa31aHTccflgeh2ZcMuJRX5eJczY6h8uEOusOvqFYL0dNo2MsLh/eReYPwyAY
# DATA MgBcrmKBW0eDKQaZjCA9E5fw/SW0nR+Llic49hbF/9KiK0qADbg2hk1Xe18HDjJe6BY1t2zoVix85DVhsEMA4/fJJuhEllwjd1ud
# DATA uyRbcqCBNs9ZcJCexPwGgVGs3zJksaKqWEjYcj1yDM1lHXPGjko9/StQxpne1kOgvex1RxALF14mDqDKxxBA2fLp85gvrwvnp3UG
# DATA PlN1bYsrJZPBSsosrFCE6DIzgDfzAuw2pnOgYyMZFQwIHD8vAvuIcUSsIW+OHfgMh58ZziVZBidrZXwOcYPysTra6VQRzfEJxodg
# DATA zLkGBxAXNWmCrET1gOhxUDhyVYY2QbK9iCu87oRVi5lH5AVAXTM37mhAgEEdWVofBXBAG7sGpM6umeOw4xjc7NmwqpyIizlfxmzp
# DATA ZVXXNvw70F6rWYkprp0QdJpuG+fCtcFvXzIwhaqkCkmYoucTS8mrfLvcMyqwDRHeIvRYiHLOTWRF2Kv9VkkWKXP/1wFQz3NW/yxj
# DATA rDKd0t/5lxUxyVHqvQTJIISNgGKYu1c0nEuSC9M7N2DGpQmikHjekWRCFOFnnQs/1kNuqCtvoOU20aXUjhE+ELtmREYRV6GWi83L
# DATA d560dZH9S1IWTRG8BeXwudNAWejbfsd1aasv95WJ9KsQHur+5+aNE/5X2oHKrRK758MzRnFyJuMqU10BGkXI3ePBIbkRD/rqw8HR
# DATA IJ+iKUf8ZDQp3f3a4k1isTtBMoUnorp2O+TjmVVkFvlQ6/VrS/J7j94Q/+dUjE0aYo1HSvBmhmW2BcvEr/Qb5+auexSF1ro0vJYE
# DATA n3QwtnQ7AmPLxvZ/kYME4eP6BPb/CIet9ALwZVjfTYiVRGFKEPezy6JSznpTdefBAHDo980kwMtgVkYFDaR+aQckvBF+Ynrie75a
# DATA CK47d9wBMISHxa0759HfkChADFioCC9lGn+WN6fPhuODWnojzbKLOiD/tYe9k4N+D4u1/AxwdZ3LhYYQ09X6GCqjnBVjoTtPhbuU
# DATA E+HaMtvYxrq2tGwbD4zmmMeWhhX0yGAZ0Kejjlu8MS7KWmeHLemb4ZBSx+3HzFCJ788yyruo749jqDB6nGsRH5Flg8+lNvyyjo5d
# DATA x4IpHgVZIKV8xXSxnwo5Msp9kASmfBOKimMRz7sy8axs8znSV2RMVu7SMyXFLo2liCnDw8saFawb1WLXtlZ6P4tCs4dfl/shRIov
# DATA fbP6eGNrY2ddGJS/0cvVVe8f1s4vekSlMi+ygouKuBHZqIaYXtKDQleGYTqXiq9Il736gO9R6U0zcy6VVeXiHlJVkD7Gk6D7eGPr
# DATA gYuua+0dJVLyZVQ7oWkjsmFxfEt6TXBNS43T7u8IKWSDNQlC5Tb5mKsizYvnOeKM1xTWJkPg2/oZ+NNSi3pgr2UNZ3rU73rrEvXl
# DATA 54szNb7YT8dGLMkm/EVyX8vV0mP2rw9ej532FsqbNl5rWRbGm8ZaIuteH4z3vnPoq/kaff+aagNXZeBNo3P18CatxHEZ63S4nB2y
# DATA VCog9HTA2lBDqETY527+USUvTtFV6hn+3VyfPpvDZD/GNzUBK91ON4mBJwfzUV+x8USRv94wASKr2UWBhHE8nyU4b6D5ggwM0Oei
# DATA aRIhQ82AaN7tcWO1tNGQyGyguWw/NoqEsi9I2qwsI5BY1CT01MwYNWvldzR7jSm5fS7XH5aAgL0c0oSRMDFTG6e6NZijK3zG22bp
# DATA Dmry3BCbSPNhhGDj7/Af+LLADZNF04vD6yZ0PDj/dIBDpQA6W+Bn3PHAbQdfOtk3rUOAehNjL34ZLYbq36wkr7TM8bApntbOqxrL
# DATA n8xVZ4pE7E4kitGprJu9b7YC9MLbp8E8OSKnOwF1Z7bqpZPAb6LK1NDOv3ie7ZwtN1/+5PD3PTuF/WQ+UnczmEnYMlD1vFBUtWRO
# DATA HJtJdE608QR/WOOF3AJVszKZDtSRENDM1PQy2MxZwDpWFxm6IsghQQfOUyzBTAX/hkt/2B8lF8M9tw1IBMVMXeenQYfWFMk3x9Wk
# DATA twFlnE3pIhIEmJPaWYnbWZ0qIG0AXFwRn6jbRVVXtwur0e2ynwJ0Tcm3sxryHDVhf/D7+x9wJ9xHWkvZnJy96TZW1f/u3rmD/6r/
# DATA Of/eWlu7fef2O/oZPV9be+edt/8gWf02JmAOKBWq+T/41/k/P2Pc+XVSc11vrdWvo8hyvbV/fn3Qv966jgLiTNEZdeSu169jbg31
# DATA +OXfvvrJq794+ctXf/byq5e/evVnr3766icvf568/GXy8nfqr9+++lP1TD15+TX89fLLl79VHwvBCar4P9Xrf375D6rwT0q+qifq
# DATA 379QLfzm1V+rIi9/Da9Uo6qoqvJX0Jr6v1+pp79+9TPVjZ+qf/9GfUg1quK/ffVX6uUvXv6yqZpHVdj11vl1nflFdeK9a/0xAk5g
# DATA qo73nz4dvQd/JEMlqbWfPr2ej9R/3n/vOO/133/vJJ/1MK9Skc/gJWrh8D2+gcMPj58P8lMAYFJ/ak0cPD4d9GfH7b6STg/zBv6o
# DATA a5tDo1BCY95es3Udz2aTBvCJ5/DpfaqlsQvZ1gazs8bj8XBweOY1wMJco5geJk/TIh8ePU3vJTTl/sPZ2TD3ng1OnjlP0CmvdS8Z
# DATA H/xQLT+/GinmB4UPekXeUH0RjwD+pUHimn0azo7YBF7/15Png2KO0vMsPxiPv0gwyY6Slp8dw93mWDGk4/GwXyBLnR0rCbun2GtS
# DATA nIAATpcSyJOdgF5dPVfs7STJewUYQmZjYK7NZHc275/ht+NpfzACgCfGrFWC4f/H3tsuOXJc16KvUg5ZYrcGwACF7+6Z4Rl+STwm
# DATA KZpDieEQ+aMAFBqlAVBgFdA90HgiKMm27gk5rk74RlzFdcQ9jvPj/qdk8ZiHkqgI+wW6X8FPcvfaOzMrq/DR6J7unhlOSiQbKFRl
# DATA 5cfO3Ct3Zq4FaD4B9STnmk393vuImQMmDbFPxftb768XUTj3juMxQcg7t+WmO7wzKAnHKEbUl5JRdof4fjtIyV7S27heSY+P8Btj
# DATA U9w7oeRv08VbjyZjfqudErdSOgrD+br00ASVfppe8DFeUdSPSVOArH/llp/gDkwQwuTendtyI33gnoBuApFCNhEOJuFxe6jg1Kmz
# DATA jClJztPDaGbn5ltwg7jpAf2A1lF2cOd2IL0Nb7We72GCkitOtoiIZPKtQmlMg2PCOlFQHgc9qZZ3gb/ocnQUKOPDGzak94PjMEE/
# DATA 5rSsu1KynyhMzX0PZgE6sKeuF2+HCZp7P4A9nsTJQ24bvvU25UdVKgosEHOAR3X93FGCUllVzLCqhCdkZKrd+3AUUBPOgK3N0Tky
# DATA cfpMmG9aoeRr9+7M6LbQw7PUPZbeKDimD/ExosTQKxxxB4AAJf+M1mC4CkuNKx49S9Nv3nhHiJ562xxdbBkv0HR4WAe8dNelt87u
# DATA 3RlEx1m+ZWhIi5bRW8znhQ6Tb4rXCKzq1/RCmj+D2VdVdCEVLETG0wH16lx6uzTabcor7Fxqe021qwtS6f69HyTeLKKMLWZUSTS0
# DATA DBdUKXE8RnX7qO7Xg3F/wQufw3HMs4gwkJ3kHo/23iAJTjDiYAchapjayxiHN4hDacpBOAcvIs1ECAMv0Lco41hhZoocpkzqxwT1
# DATA IwTTpdYvYn+mvLdhcPfuDGlKAEuc5XsUWZddFYgey2wD6WaKV5Qe3XhPt30uK5l8Gp65zyP7d4LJ7BC4/zjoL5Eh79//zbtQ/qXV
# DATA dK5vY1BCf1K+nJx+9lrn7Z23P8/bi1lewslfsY+/nIs/38O/QA7+iv37Tu79Yt79Rpy7WKRdfOPQn58exAP++b6TRvo4DbUHva/d
# DATA poQF6Y3s3bX/tIsMXBNkxYyH6qgllZ3MisMzqolUFfSjhJ0vBwILFcHVw5BGu+CUw3LjMEhYNGBCTpssa1xiB0yFiCbhwOstovEc
# DATA JcD4mEqRKac/TPEIoy2dP10CvCHz6H2NB9IiIBA4EE/Hy4r39lxjuD7UyeHxUXHktjhinS2PaygQDOBhOEzJWUSjlBkWoK+nKTMm
# DATA eQ/C8KH3KdkKtoXpRYpROJ5xzAuZ9ILhEK0EQBIMw/nSlPBv4kWS+WhVNEI6qZcspgZq9rCtKkwq3ptK0ghVinIsZkArwJnaCmHj
# DATA KWMYugFiDTFAEg0PKe4Jxst51Gd0Q2ULkzn2ChxREQLs49Cb6JBWfxT2H3LolJeIOHyay8x/fvb/pKqsiBbz/qK0H88oHcaTVptV
# DATA vNfR/h6v7zO3BhVsiZKrtPAEsnqMV4QTaqmhTpQjt9TXg4jGonFYYhwIvRQAZanbaZZz6hNzbmx6hu4wNeLxEQRlWLN7b8QnU4F5
# DATA qEjZw9Yni8HeuELWxE7llhQgnLJKvRwjXD8UQx/FqTQtdi8mDPEfhuEs69RBvw/sP47RGfp9vn6EhCJwMYLiiSuTvAfSSSveezHf
# DATA t+BWo9vDhJsMdWl6FBKdIcOjUA8SZD7vYrSJ5lIEStruLlRjCzJuNnPVW3WvDB8RWEQRTygxUxVDnrzkGvJtyrHZAJWCRgT7/gYy
# DATA wHg4yEItlET6BOsgQBYr3msYfGQPA5okgV8MaWxR5krvwUkx/k1MSqH9S09zdnM2O81wdoTJNwb2L4P1rwDq50ET4f3vPu7Fjwi+
# DATA /BRCOT220jJdeYKHHhPiicfjci+kuXAUJwfphJIePUG6jydBQtZwUD3ESslRgtDPwXGQ7JXLs2AWJvuH/XhMj8glwmX7hxi/Dmrt
# DATA 2aPbtUqr6ckvSGv/EPvZacg/KZ8kweygRxb4sExlGzwJHksy0ZQ6SDQ/hIpAeYFNqoT1wnI8HFKBDiq+H06eBAcjpPOY7xlAdYQ7
# DATA SZmMv/9wSn33wJ89eiJGUoqms8W8JPvASngCvuYxZ1G9S99Zkb+PB1FKbnhJP/Orh+Pw0SF5i6NpmbcOHvRDiFsf/oR6ZzRcllX/
# DATA 0pdpfkqgBX71oNGYPTqcCTg4oJqgMdOrVWr4eygtcFCbPfJSmtIMPKv+Vioag8d0nq9pKq++rFozCQbRIlU/y5cS5UDao3wieWo1
# DATA q4c0lUopnVnMKt2HhWo8wARG1UnFdDFdO9mVx1Y2aZiaprLzasUcVFI/ZoSKXeNpOLiLxetPHq8UlItvJyAmppI4oJaBVxk8jmdB
# DATA n2aDB5VmU5dGzQHJOIYEENIy4cEIHkg9mr/IRlG4JiZSuKgNpnjvYkLdYpm/+pi6NizmoF5oVL6LbF9+1rZMTfNE8kHj9d6PeYrE
# DATA bpx65Sf71kU0ZfzJ/ooN80z6oFatfjtndC0yug3Whdfv796PM9OF5VbaluFqY6vrQhTyX7IuSv5Vdn3qmocqq/xZjLi8OohQtyun
# DATA o4S+HFSf5JIjrP7JY5256hNTIVYt1DpVSpuMLfppeMDIidzUE54fmf59lESDwyMahip1Llmum1SrcneFi2Se2TQYcDJtpFLs/3aq
# DATA DUp1CH0Hav/HW9tIl65W8Zs6ValAyld4RF78sZ1wu1o1j1S9SoMeeTKqlUZ+aVQvzdQQXp7HM3p8VJPRT16H+RVgsiRUgj40/N1k
# DATA tudXGnh1qVVpHp+UmhV82acRvdpQOVV1sn84JiREJoGwKzIgv9KQwBoepXKlWm/So4eT4JEqQ63VHx2qTPVi6p8TKmidM+3vlrma
# DATA DKelOmXN54pH1mqdc7JGefGbqM78u/nNdXkzvcRTtU4p1osJ5p/knvEEFayL1mr3R0+iyVEpPT4yVsOaa4dWf1UGEizm8ROZE5d4
# DATA v4J4dNVVIExX86tkyCVMmPbwpFf2WhjTTUbESdkpnWurRcfF4XLy/fOTMJyyJdcqzYIp16pNM6yYaltnuU8qHL2QumxLXTakLv3V
# DATA utS15lfJINb6IZpL5AvE4wKjB/xHOp6vXCv/fcLhkHNrodhPN73dC8Rzqaj+XUDgT4rQ48AglcNCt3xSQTToMWga+MZh9CgcHP60
# DATA zDEYKvchOmW5hlY+hLYH1TQqesMQbYYFlJNTFhf0GKngyScVgjSxHhzLok7YQtvlRz36j9n7hrF3MZmmB7Vh4tG/m8Y37qCcvlch
# DATA 5ECv4bLyEKthTdakjSZ1BLl7GB0tktAAyexqP+BoqJVOpeMnWf9EqSodfq2aSpxvC53C8zXpoxUF+AtV06xmZs13r7dp9TAPSPks
# DATA 7NyZ7Eql4Xtl+GvaueQXeTQY5u+iqkPLPd6hLZNwRrPCvXqJ7JwaZa9aopalYSPL0ZNKP0gGjy3PYnmdFrv6ohWmi2SIw+Ln4Ivt
# DATA cFTe680OMPsv90fReLBaTL6lgvB5qTJZ0KT0sQ0Q+AolhN9t4+lKHZ5ge7+NBrpr+9R6+NykQbZB/9bp3xagVaGd2D5zDcAxu3x3
# DATA 2QDUjYNBIoXRUMp8MJ2PpE72/Om+p8uyqSX8VdT2pGLipkVbp2GAioVBwtziKTQgFWgcP1wrvD4+IEXEKi0n1+6gb/NVz3Z+7Squ
# DATA U3mi+S42SpWpRhw9vOR6CcvnPKkgtmDQnn+ddok38WLOKkTUvqUi8O0CPdBf2wM5LdlU+Dg3WAncs8d5T9ncFhtQJWP/0Vg3o7T6
# DATA Ql2Go5MRH8vEaHVAkzIeRXWODqgo86UpI3vCimx/z2HsSlOjZtX9fBlWdCxyDdJu2KWrHuKuMi/gqLdkccxx9HgHuFGYo9DIQfOm
# DATA qB8+tqukOB/T3VF3D/G7FWkUml4eWSDKZL26g5uQZ70A0w2aD+5gJDnb8Mw3H9+A6VY7hO1T8uO1V90NoOVz6c0sx6x+Ssm5T48e
# DATA F+IG1EGCo2J0RKDtFts0DeTLJDLJ20yntTqp3NA1e0EB2+qetOJbC7igOIQLIFBJejIpxCMHNWueVWvwSCldIavoYvBmEKSjMF/B
# DATA Px5Fg0E4/STXgf5ChAiD6fwJdbfHJg72iKG7PTfC/CB7X+Ocrm9XZWdTxy6E3YLp8gRh6CdYG5FWHgaTaLw8eJ0gVkx+ufTxK+9E
# DATA Pb2H/t14Gn/8SmlCfzjdfJ+nuhyQH47GqVVN/u72qGIpjwtRqWLQqoDX9Tu93OyWu7CaRJ3XXQ/z3pFz7KuJT5Zi3Xb360DnDgCw
# DATA aPKdLJdW77NsoAn/qm7IhTV4prJbfJJG7CxaXZiJbjCHyiwaj8tJfHI+ylaYeh7OTKvrYbSR/YRB3PT/hhqg5wjhcXrFXvCEf9IN
# DATA R0PkOJilhErUB3sCbVsgO+b5qDQfyLSM6+IAucn50Z2Mcb4Naz2pUA7CxzySywB+ULtdrrFvtGJEFmgQzBAv5rPFnE82FCtL5lS8
# DATA 27+MZZs1aBbH3IJ5nDzWbncdlhWL1gOdMegn/2USDqJgz4JoLRrW9h9vDDrYkYZ6C2Oviirke4vCJKveiY1FTmNguivVZNsMz083
# DATA zj8LnbKOmatdlfn5pAm6NHms5rnRhcCYBqub82O/fP0Uso7FhvwMccdqWQEMm6fl/lDHGJsWStEP3rPnUrZ5+gX4rGHsql006mwX
# DATA XIcljXI35ofDMhJ6Ya/ezRonN6HwJUynppp597B76XcuLg8ia+Y/PJCTKZlyz3hJMy0n4WDRDwflSczNIl+pd6xbE+PEv1v67oFs
# DATA +qAPwRD9JphGkyxklPn5Q14Uidb8orMhp3x0X5RuWNKLUcWAh+Bjbk0FP6yQr6zUWaMCowA1N+zR/PShmW0Ub3ryJLdiqHdtYYcg
# DATA /fEeTcZTXvvEvryD27dPTk4qJ/VKnBzd9qvV6m21wQsbiF6LH+HGqlf1Wg36h5d9YfGebACk73zRk4Es+57wczUfn4fkgnjPVL1a
# DATA HzS62Ph47w7TnvBuoXdrLa/WHdX94873/cZxrTqi/3a+X2v9NPfw0B/Wh3V5GFnMr4qm5CHDpy9khybyNJnnEsRjtb+Nb8w2Y5Hh
# DATA 9pb4hffNZbvr1OYnc9VedD7IdvSYPQDhgNfCl2YDnlUl3arXaDS9erfh+c3quF71vVqnXq5X216tUc9XzKA16IXV1Vpt1716p/6j
# DATA Wrs19v1audv0/Bo9Xu0c0993kHSz6ueTCofDGtcxTxcecvm/1Wg2q80wu1g2TV9feSlS7dSOG35tUi37tQZeWe52OTMqI15NrOKS
# DATA b/D9quc3asc1vz6u1Wpes/Mjv9v56buNeter18h8/M64Vm2XG+0f+a1OvnidfjcMgpUk202qle6o5lcn5VaV/jnGxwZdrjc6o1qN
# DATA Ljeb9M8xfSzkvNfqVRvDdTlvbLRUtX2RDPUAJxQfq0jwgbLwQ57fH6jOcqintgffajVbvToumOgTPcL/OzSAZvWKf/CtsBY2w/ah
# DATA irEdfKvZbbXbzUNBGAff6g37nT6e4LAz/Txo1f3BoSzvH3z8yoPwKA69H75N04UPgxFhz9J93j6W0lBYTsMkwrN6SNvpdgxPFey2
# DATA JMiUDekHgiY9Px907ggQMLcbb6TmN98LqU9HQUmSLizNHRYDYQBnpXalcXxSaksgjBNWO+V2md5vjW/RTDWfYjFQbsM81TCrD+gY
# DATA et5P5O6a5VClQE6+Af6nH2En0eMLLA9kawESASzAIglaVS8GbjyEaIsbMfJRgepGMJsrbWmlaOeBOxXZW7Exhg3XiVSerPb1n6Cr
# DATA f/wKdu/RIBH157yTfMobIL2/BHGZd/ee2QJZ+XQRJssHvC8gTvbSfetec/P9JAmWlWEST/bWP3d/PKZHrWfVXr6/CpcgedTPoIdX
# DATA sB2QcstzS++W9/ErB3YGJ+EEp7xF4OzdYLbHiRpVciZOfhguS94wGI9h3PveYxAH0H8lASHk5z1lDyQT0L5+m6p6z8rULXCd7R8a
# DATA /WLWcaGXLsZj71VvT3JRGQUpXrZPl9QVSkquHFgZOPBw9FM4DZjW/9B7giPP/RHlSr3hIini8Sd2qflwvhRbidI+1o+n8rj+4VDV
# DATA Ra786YbylyTfsJLpUTRcaoEsUy3YYrOmLEMcEl/NZLDcw+R53zRFCCrcv9z7+JVvSeT341coaZAWhWOIwVZwtzqdQTfi22EhyVF8
# DATA sjFNAaMXTnO6mOxFg/2sNO8tJr0w2eM0Pwa9IP1a0bWZe3SgNpHuCS0cEhdeDHrTx6/g623qztH0UB9zkTMur2S5XyTI/g8/eKci
# DATA Oy5/wMdD6DtY4LzXwMX3Y6TzScl7jISfoDHk0cDuSPL0m+OQeTc+fiXgaggq2P0H7ptkjG86v+hNlGNc6o+j/kPqU9h6+mE0CePF
# DATA fG9vH30cmUrCYwIVWaYoHSjME35VVSFZwfqGbgXMJvByu57iKTY07w2nKDjaBg8wod4EhCFvHlOm31GcLZRGuuhNImrIkhcec7Pd
# DATA o8f4YwXsM/T3DdmYtaeamhOi6ThNhX4EnZBovtzbp/SnuOGJyupfIns/lgMXwXH4CWWyQg++GfRHe2rzJ79oTKA5DYTUjkcXyhC+
# DATA Ij8//kS98S9kBIxS/rvHN9Ab9XM//kS3EtU/dseDAXRf0pfrS+bM5Psr5FXGi0GYqmxkAyL9Su8zm+Tm9zWJPlrY2vqGrD3gTru3
# DATA BC+oeSZv/Hjnq2SYD6Q4NMDIZ5w3enKos7qXPb6mbdhe8D5dnKuoKv15h+qgAshdBKppart3jFxApfiut/b2A+/HlQp/HpTW3WEa
# DATA ihBwimJyPnh4tQojmc5VEUa37BlTrWYf+mI20JvJcxv4Vb2/pra9r9/jfijPSFq8pT1V29lxJpQAxXFY4R7+RP7Nm7dZ8MrbePwo
# DATA M3C+JdXNRj+ZSjEPb25CeZja0KSCRkQiKxjg41fW7eSzs8W/S8b4o2SAm0GSz+xBftcjsXxbZ6J88sa2UQVBMjZeC79sy/aBysvH
# DATA oAKdEPYQazNZ2GQ5G+pTZ0BZj/5K+G56RJNBQB+PYbxn3ksXC1ame8sGuzo0ByrWWxbMJrMbZTu6fgBXjYfmb2oklxvI69PcisEY
# DATA 36K/F4d76ZpvCyeqqX6uZGZC5pRflVr0/vZvKdcwCBq/Jnv0J34nPgmT16ny9kwVU0dImcRNvzL3NKEkFJztGicm6L7qoWd1CFRq
# DATA 3ujogm0aTN4IEiC6bg+a+dxklshl2fe+8x1vT2ft7l2dE2SKEzImYOrt7l1VFNgvbpFlPXrzX3AWpLvxx30py61b0lAK7GDlUFc/
# DATA f8ngDr7tyx1ZslIfGB2rmUdSjEfShrjBJCK/7at7Cu5D0mIr5RyGKTsOanndoms6I/cj9EXLKFAc045bO3DuIXoR8qjMlCpZJ7Kf
# DATA tzjcqBDH3v7de4wZP37lLXMoDN3k1h5g38evSNej8n9XvvMckLv7PH4L2+r2/P1bKPC//67yMf1v+oaeJcfxnEOtXjD3ajRjuSUJ
# DATA 8GEzSoAeWv8eAk+387dm76rxu/7jN9aDOkM7PNefSOeWGWB2INMdzHYHs887mO0OZH+jD2R7ue3G6hz0c31Q20TO+OfcCcCxdXz7
# DATA wYxZ9+DZogFkTfTp7ex23lbM5+Ser/PcL8qpxvOIW+xAKedfIs737tBIW+yGepEM2TArFR1Z77JW8ORCMOZv+YPqxcUr6dL9GJUr
# DATA b1pO+zobKo597wcra18MUwkPFA7+W8/wFy4HV8DsHjftAbU7+GCovYCHkvkSm4rN8zPhDUhHAZ+I1RblqQ0XNC3k48iLHvk1D1Fd
# DATA D3MQSvNTzgfvUoripOL9YBZO+ZzvkM/u00PqMD8bq0dpjWB1ZJOebENgwSfcTW+GVgMlNFW8ATsy73iFGLfmEeDzxJxtQgsEso9w
# DATA Ls3Q8PwVjjnD4HC6m5UhvPcXJtzrTXGZ2Y/kHRH9tJgBNqQVD1iKf0wZUsVDBHmoxwyA1FS3IbgcMwXAcJEQilissiF8Mw/bmhQc
# DATA enPo7Tz0lrcwx6/j+HUuCts2AsTr4t15gC1sFh0EXoPYJojzDAPPs+N42+YusbvPs+nqckiO1z8Yf2BRRG3J0de4sTEICY7lmICu
# DATA ZBUF3Jvs35GYqO6AU16PQiNJauY5M1xlVzgqxts/Kk3eRKS5sKn4vCEKFycB7zdqqs0k4Yx3H1VkZL/NeSxkVaIQxhzwbYeM6qdM
# DATA Ps0Fk816pXWF2ZTICP2sozR84Y4EWlWm9D0mU+ahOzEP+FnmfLz5Xu3Ar965HStUWLynqe5pbrmnVlU30YfsrtuSrawoCqvr2lSr
# DATA YPRg1g3mNuURwQZ+goFEMqH38p5gVU61GgrvpU0zuyQjT3TML5qRn55LDdyWJDB/UrUl67R2KtklvUPNXLlnAc4AEzJrALCpqRg0
# DATA SrdfUKlA/GIA5bvkDGl8FtCoo9ZW/4ePDafc8xkoGkcbJYIjK979wcDjM7EKFqTafWYY0nsHayiK1RMTAeNpF6Bfl0Avg1IB4jTi
# DATA 4I3YhUFvmy3GY/5xgWVYcupRosH/D9NQmHeExEZ4f6JeRFUsVPWaRErbPBZsU84CwRIAC4bSGIkwr4lSTAupSFMZ/DTLFeP1MQj0
# DATA rVEOPrAXMl8mVxoP8NIk3BrffNRsO0AHnB1wPg84FwCSQ84OOW+Hw88BY+WH9DbuHKlw5gUD1Rsy2FzgbIRzMTxvzIj4MJxTg06P
# DATA hNouT70o2mLxEH4rVhSQGVOi8CEWQXIhPovtitIKasvinVGd+ec0kbPu7JTjuoTMDEklEAz2KYFvMZDsMhl2PBxi+xdo+ngsSL1R
# DATA fEI/e9RC4i65riueAhegtKTcHcPvYpyJhzwwcJ1b9JUSs+Li5J3ePOBo5v0E7mpsPJ0pkV20dzgoF/QJ44BI84RGrKxk8LxlnjLI
# DATA hmiWTA3GKW8XA9JBEY8Ii6V6VBtQ441oNONW4mLKKR9KYcqk4ggjEnQ6krmTgBgdL4snhBrnil0wACp46GmmkC3lfCNY8ki8vaBo
# DATA QwlVoo11GR+o+OMwDKlYg2jI1H40uwNQA8Eh9jBiHwKZ1Vy2YLCOMv2CrohfGAJ6H7Kcj8c6hUiQkRVr0yIwSKaoC2IQXW+xFKNe
# DATA zmHP2CS6pZAfhOmaAgqsyJnwKqGqMXVCqRy3PAErPIxsjC7IXicJ14FYNGlJ40goxQWDCGfvxNEJTlVkkmS9H4D/ZUCVSLiQsR+K
# DATA D5y3IDDBTzyUiKsOKbPYGax7Iu8UPKmn0prqdBglE14cWTe35UJ9SHUj83Fo/c5wjJRgkmFbpx5k0HO2+J1K/Frup/pgcyQooKbn
# DATA QSpYmEcn711N7kmjK4s9MJRWkt8mhkyd5yHDY0wNCPhSSweLeYRhI0iYp2uimCeZ/VQGFOhLSdiYEAKuqynFxtL+1TQ+EftEL6Eu
# DATA gjEShK26wG/EnP4c+ypR29IXqUAzhBJ4aGTfJrjEiiug81MrY0tDNDYiXQlPFxJqbqo+wkhUYVJCanIckMaOjGCFQTY3DPMUYbos
# DATA ssma+YRNK2vhfMHM30C0/+RJyWjozI8g8pssbQWd/+/sF6e/P/369H+dfqE0cr44/RP9//OzX3un/wpNG/rhM/r316vSOf+DfviS
# DATA bvoS97P4zZ/OfnX6hUdffmtEdL6iROUyf4XQzs/PflXyzv6OnqNncBvUc76mN/2BZXz+gX4QTZ0/nH559kudmT/TLb8XoR6I7Tgt
# DATA nRdgNoNBGceXaMDp0Z95jjT7KIwpnSTqawhW8d58NBuLfx7ziBjK2JCOohmNFmMrGqEHR6wizsIsZpDNheLxWPkneqmm+d0qqoPl
# DATA RJWe6ilOWic/v9EjyE0L66xrmeuT18lMx9wKSJddLj4wFr5pc/c78p09+hUr7LBfU249Vptb4UydwM6OzXb1EjtYew8ZfaJxSlmI
# DATA kcEvag8BmTQMc8B0RP6E65Hp9tM5ZqqF3cpamhNJmEMp0XxFX+d889sc0FzTs56VzM75xXA6Ow4JXAcS0II7lwQAL0lw88ac/7X4
# DATA /p1c/0U9/804fjHP1XrINHiev951HWI8Vg2wFE/+1WvKuyrkQa+bzNRKomo8qrMEL1XCN6FUTarqpuQpCmwvGS3nowmnIgdMuIJ2
# DATA leBRTZYtRNJAPGZ5mQVWasGSPkdtz1V8Vo7JDYPjGF5Bac3oHOMFIm7C7pQe1IhBnas7zPCCKBYh9gMYcRJM53ZYrB/PnMaO09hx
# DATA GjvXqbGzq1fZaZqzK0q+Ych/GcR/FYDfqe04tR2ntuPUdpzajlPbcWo7Tm3Hqe04tR2ntuPUdpzajlPbcWo7Tm3Hqe04tR2ntuPU
# DATA dpzajlPbcWo7Tm3Hqe04tR2ntuPUdp4ntR2/GVxWbac9bA77L5Dazura806aO1y7qvawK9Pjd7VaOYa0ZqNQ641WJ6+bE4adoRI2
# DATA wuFGyl6fE623mAakz6n6kgxTZdQarbyIT50qfI00UrvhNfyqB3WbWrM7rnWqnt8qqPa0as1mp7eqlNOoe41a90e1bmPU6Bz7fnNS
# DATA a9e86o9q1fqo0T6u1/JZ6PuDRq+3phDNTjUrRM3vmkLU8wn4XX/QXFXsoYr1Gm1/pGrRUs8xD6yo57QuoZ7DFmup55Dx59Rzmo1O
# DATA cBn1nOYgHNYy9ZyW36q1B0Y9p9/pDQfdTD2n1WrWOtevnqNsvMxmbPxCXRR0tLvN3bQuUFVnP1LqHp+UOoykcmtMzf7ocGelneLb
# DATA VIDbDm0JxFB34WjB1cjt2Cmuyu2oiWbHgFW08SHv5BgFg/jkoOohulH1dEvmBHq4X6++QofdDTRvy/pJrtYLN+XWysSdF8RwDjfs
# DATA B1j1VkolaV2kVtZtt6Sshhrl2nRHySyjYfJ3fihVjRmbVXxyrX0ORsxVnt2YqjB68gIU4lR2nMqOU9lxKjtOZcep7DiVHaey41R2
# DATA nMqOU9lxKjsvl8pONBT8hnUPWPxj+5vYzl3lMZXjkt9KbIv7h08smZ7HUm+ojLucDE4dmWRu0ROQ3/n4lVur71BGfagdinrJ6o3Z
# DATA LeqABt3FOPdQiQS9h2Nc0vMZyo+XfDpHv7WYpYr3N+oMvHUojQ+eoa3JoEwWyvoG+uHVbR7/iqrCYGZTVF6cqswfzbMy0+j48Svv
# DATA WCfvTDFouFQlkIlu4ZyPO4LujqDvfAQ9fyDMnUV3Z9FXTw1u5Nt8Hs6oF2w811tschqO/DEBLYw5zdhSFPFtNAiDNCfdwieiwWwJ
# DATA 5SL2NCkNZ3JOWDOp8Fa6wmnZXc+gcxGYnxG+nMn5FCUovQoh1Jnw8fWYdhH5W3MYVO2yWuWvV9gVJsifFBu8Ig7XP2Z85uYKb7cF
# DATA /WfI6ZjsRalV1ZtZ3g0gZmp0+ZzneLfuMMOn/dQKQzsQJQ53YkCT+5jcdROhuxpSOa3vqc+b75bj9cxyx58238ljrqKZ7Yeb75Nx
# DATA m8vPn7aQystBU03nLjjUZnOHi9nC5Z6zBMTPbVrX7BdE63mo0/MA+aTrvFhnBbJNDuubUUBQNVtesuDa+M/f/HdTjmLGrfqfMUUp
# DATA xpxxMMv4V9VSIu9JSxagSABGi5mKYQomeOaiBltpRFbIokzBbEY2yfy6NDCj99EkdjqX4//gY52D/0jz0DJXNS9+aJLZEzJudVhc
# DATA xbzsnpmdfNZdIztYbQJnuKyKYmpGH72kCxwLZkuhey0hgCJr64WaKDPUizbQ3//PzQ2kjV6a5200Axlyqhvow5OY+mhCA5unT/ml
# DATA CoLQmLSYIhJJLmlW8d4mLw+QM4mPhZCCysCEAyA2OAp5WEUDyf5h1U6hZrdQrfX0rWJKcGPtYoaFizbLP/6Pzc2ihhhpFaED7ccJ
# DATA TUZMz5mqibBc5mlOjzldmVdZPnmzAB1rINBBGHyHNIbHJ6qJ8jiSqdkZFuf8oHU5mgNEP30r2SW6sYbKxuULj3C/3txSeoyXpvoo
# DATA SCYe7+7KhrgTXBNxnMExuLCpZY6oYXj9AmNdKO5+OhAqjZDZY8EzHU4hgiMtoGYDvZCVO6K5cHJgd6z9M6tOPH37ZMW4sdZ5Gg/0
# DATA f//r7h7odTjZMBGXYPGATxhXU76Shwppc5cKxsxeHniTBfmfcZBgn9wM9MmoaO9HAh6VgyGIBA0D6TZo8adviVx2X4Su8k+7dpUH
# DATA 8XDu9WD2AVonG9bg43tURRNw2YAzpk+eB5MDZoQOBj8JsD9HWXyKxkoYj0eTaIzzBqgpsFQQUv90EQlbDVgQmVhFGlAzQl9BV8kV
# DATA 41INlAeBEtG0QaC5ItV9771Yxx41pxDPPlRMME5ElREOOuZBXDesIv55Gu2gl4PcxYlzu1DaJUJpLnL2kkTOLqrX/VywO+b2X26X
# DATA 7ZY5NznSObZqEqI84qDWRuXu55QF8gUiTTuPG9re93gdKt6rveTKtbzX0ohuUvReLbm6zbBjS/AFk6CKVzOU2BxMKknsSNggT2IT
# DATA uMiCTEq1TwWEJxDlNjR/WUOXvEUq8qWgBaRksDNCipAWubDXWI3i52abzPg0L8UF/h4iXdMjiAaKwLjw9hgqcItZUAvfKM6sA0Mn
# DATA ClidkYraTKIex0wIsc6ltTDvAfr2sBEXfJvHOXuQzWxSWbxdFZyo06zDC3ehri3UcOVlAo92Eg4+Ovi4M3y0bc2tw7p12KdEjRtB
# DATA 6vWsw74rup82U3SmePhslCpuQiWc9/7AvPjYYG6ZU/2UyWurW1fWC7OFpGx5bNPaor28Ya/WbLq/EGgvLCVseioX/s3FtDc9UQxT
# DATA FsOsm54rRs+KUcGNK6e5VuBNVsgpzGkQDdgeZKHp1TuavlI1i7oX+uWy51S0xNU5U610XlwExyFzrb9nIypP697ToG5jKgmZ6Vfv
# DATA oCLOmwomy1wHenElxLHQNGcl1BlG+lQh1XhsvyWcaX8iM06G4KGeSRkRSeo/ZrVqwVCBUqNn8NwbeiDB2GK7Z08RhPAEwEB29dRH
# DATA QOIy9si640BCy7yvnHIC4m4s0KgnbserDZfNG9cHjTNby/YWQsdTj1HU0oUWPl8D/JuDki1xQKZCiic5bcD/rkT8vj79E/37x9Mv
# DATA IcP3pYdvLMv3NbT+/nT6BUT5VtUB/+fpn1nx73fq7i9Pv/JYKPC3p384+z9Pf3/6+dnP6dk/qES/UhKCX539Atfot6/PPvPoCxQJ
# DATA RQgQyoTIgzwHwULWDfyzEwN8EVB/buwehieEHXgSPQtAXatEADCqT4agj+iBskvLgNDAh1XZ+0pWN+6x5oEannt60NJj9mLGr0EX
# DATA 4vQIZPQlfhLOF7OtEoD3QXXhDRYpNrtQf3YCgDm8r0eJm9b/W22W61P/Y4TFCivZrTl7K+qZ3w6X4SwKCW3o+99UFzywDEFCO06u
# DATA WAaQ2cNYEnoxZ/+vzmhRF3NKgLs24dVLAdJYg0Vw6vPTaIhBh8XgWcQZ2+WS+BE4dEI+uyxQHoAVVkiDW3+OLQwLpv6XH1O1+UTv
# DATA PdGGJiFVQuKscYNpXHQ0XZEF3N0sN2OdlY73rMQBdy+MEwl0COHqEIKWBrwUMHg5goA3BgquARPsBAkujAhuFhCIiRarw8CA56ZX
# DATA XYckoFVqtfy1IYtaXIzDFw+X3lESDBaBEv1Ls9UH0Bjm19hYajC/KLGUTZ9Ymj/m0BPW2pgWMZ2FfXh+A8V2Egc0fp2ZuanAqeyj
# DATA owocQr6MDbAcD8swTh5nyYYqHlhscXw2EOSAGB0r4Kk8KG01FH+W0KWU11JVayv4JouEnFm+0VRfxXsvhICcXJBNew8WgCFJvDga
# DATA eYspNdNczrDzi1MnI+hkBJ2M4DXKCO7shnaaJF0UUN/oHOEyU4SrnCE4VUGnKuhUBZ2qoFMVdKqCTlXQqQo6VUGnKuhUBZ2qoFMV
# DATA dKqCTlXQqQo6VUGnKuhUBZ2qoFMVdKqCTlXQqQo6VUGnKuhUBZ2q4HOjKhi2w8GwdklVwVrHDxvBC6QqWFyB3klTMC+e121Y4nnt
# DATA qhHPa+frddAPG4PhGvW9lm+r7zUy9b1Wd2PdZg0zqVU7nl9re7Vaw+u0vW6zXGv6Xq1Ro/aiq37b63QKsnztVrfT66yT5ctlmfdh
# DATA ruaXXmhJHtbaJr/NvMBkNWz122ue930/e75ezSQTO7s9X5dXqvpq+ll97fZ8o2nlv27V947vb3YsycdGvX3R99dadnvXsvzXd8y/
# DATA bS/Stvx4Y7fHW227+LbY447VL4+o4re6F31/vvaqO7z+IiKR0km0SKSMZZZIZL8dDNq1vEikecSIRPrVeq/ZzYlE+r1Gu9XMRCL7
# DATA 1UF1MDQikY1+q9NpZCKRw9qg1Rleu0jkFON5OX24zNY55AjlcXgF6w6+FerQmIvxg3mtRoQ56CMvo9kMpvVr9rCoCreTqYC7KI/v
# DATA rVTsOzXK2U2xMpdRveihdBGlBfU9qkoe71prlZalaujZ1aJu8/Sulnzd6Fkr9snnAq0FQcctOxTUfgQpRzmlHybhAUgvN6s0mnoo
# DATA FYq7BfoVG7m0tb04mGKaTPDgipkIfPJ3qSlOwalAOhVIpwLpVCCdCqRTgXQqkE4F0qlAOhVIpwLpVCBfMhXIVRHHSXB0F1CPRnWc
# DATA MaMi35av+iQLKkFJLr5rMwqgV92ip8kW3sKGyL3a/q2PX/mP31RY8fD+Wp4BfmZP0g9mctgAb6Rk9k06PtL5988lndfR4/n40iSY
# DATA LoYB8/TLqS45j0jdeSZH33CoKhDJhfAR3ciHPwkOpOTacgqJuTM67vS9O31/zun7NUe43Fl8dxb/ac7ib+TjvNYz+sKIGPNB5Oy4
# DATA t7iVVw0/57Onj7kJrk7xdqBRNVkY8gFZhTr3JpN9pZKoe+iUAyAZoZ9Owgxr5oJhtGw380ySk2gq615VxTrJq0CKbxL7bfjXzXqK
# DATA xinbpnLRfFuJmKzb10zu/ea6zPtW1ju5jFcrzc1ZN/7ezrq+qOxobxAeJSFN1c8pgZWWKYF9zZSgtbb663bt1/wtlb+RoVP3Eli0
# DATA DBAvKjun5XFZD5HuTKQ36yPuOdiHedN8fZehV0U4st5bZp3cvoFJ9oU+X5o7TOcylMiTIs9oTCJLg2/uLUXKMTcuad4B5q/QqdE4
# DATA QiBQAUTM92YCGwYR5n78GDiEmVLjJFiK45HmZN+famKNo0VAHmcehkwNrogtPqUBjuAXjtYrUpA1OdqBwPObd2C94BUdsnbI+hxk
# DATA XQBNDlU7VJ1D1Zu1lZ4n5qt8LwhMfRnyqx9Cf8+wHWEVO+M6Yj4ZhMRLhr9JpIvDSZTOmILG+9CoqzB4Z96cEJG5k5CVWUue3rMB
# DATA rxTOsIyf0COwnyKizis4rpBdmfvI9b8VKeqjUZxEP40N5Y1i8A+8NBhCXydMCBQxBZNplXQWZwzpTFHEpFFqFhEG6ZI97yiehCDl
# DATA 4dkE4b6S6GQIFQ/uJW9NjjUChODBKqXawiqCYgPHVoUNU4YcthmEOu/vgJgnPwBi64Ri7YEeZDYgGky0mAYMbMiuKt5r0TSGDdEz
# DATA WmZXA4Fp+GjOQJKXVFBBahyNU4St1AirIJCYwIRfZgmFrgMTa8v2V7Ywwjg+0iX8ACeapd3ErHJztggLsmD/iDKyIqO7IBRe46Vi
# DATA y+cRP30olpb5Db0pUuhfU+Z/HYKqnQuhGUlZ9JTlwjw+Cwa5bVTvPN1WqPeFzkt6RbhUlFnw1LMJD2FSRmEFE/rZXtYeHADMwGkw
# DATA N4RhmT+iuiCDpTLKhFPxKVGVYZfrGPtL2JRxhCaxDXqZIjbOuXlECcwJHEYDqMFWvDdi7pJwf4aZDCRwCjAOMfglVm5WFJAYWZ3L
# DATA +2ry0gtUYy8sBn2znmI0Sc0VcRJLuaBJ9tXkLP88/5ifeunFqdy0qspTIDWeZWMZKxaI5Wai9opm/6neVzPKE+NgqaTD81AlpZHw
# DATA at/pswtluZ5BNJHx52rfgG2K997TvgNlmoXTfjS+2rfwHu43dQ/SS2j2CHq172uKgMUwNHuGqOMxlpxSb8u/6/ZifG0atN+8+ZVT
# DATA onVTq90pg91E6hs/kbqo9OzzRSFs9vReh4ZpsbKvXMF0DdPx+fql45yCgnAAcxgyzyu8RV73+eJRfhEpRHeUW/ByG8s1CM/oVqVe
# DATA zGSjsjI5zqa9Je8IDM3ZnAazMC/ABBhbrcw8tE9TYJs/VlhbMWlK54VZaRZNKEQSNP4WAt2c1RJ6OQ7PJ5KGTU6CmRZy2KkN1rTo
# DATA +0nIEfUcG3YapqnWKnyJoFumcNULHoZJTt7qX06/gOrU2Wenf1IaVL9nmavPz/4Plqv6397Z30Nm6vS3q+JW/wy1Khakgo7VZ2f/
# DATA 6J3+7uxXp38+/eLsl5TolyXv9N/olj/S95/ju3f6tUkNqlmbBa9+Dl0r+q/TtHoRlGzJhvE8gg1kYEyBHbDcs7gIQlsRe4IBQhOg
# DATA K1eDE+ZkEtKYctCCx6WhEuYZyKUYY5zsrxWNPBo5Uo50bZWweg0baNFPQgwWTsDKBqAyCNy0elWxRa5PuwqU0IPCe9dKVrGJmRvf
# DATA YIO7HrEq8noztekXVopNwvEgWPI+QrKPh6ETrDqv3a5cp+o1dANugVmY4KwoM9bjON6QBbbl9KVH2B1cJmoVxNqCp9f7QZZ/lISD
# DATA KEQ0GhoFNKaGCaJd2XKKGhejKcGhhdSwN1mkMp4JDFuKqnc/moUrKla7WOpmPFPoes9KvWqXQjjdKocCLo0CtEzVJZz/SxF5uiHH
# DATA f+V+fye3v6vXvymnL8aYL71x8s+qs1yH+lS+iN4oHM+ATgh4QILZZC4rcDJazkcTrMhK0Q/E1YLoHSdc5vwB0tKoFlkdpQETakZv
# DATA E8APjslPpro6EqE2460HWJNNFsylSPmfREYXaLv2lNodgQhTiCXqkM90iSPm3G9w5hLisAAByxOxL0gFQpTR/wc5eMH7APUmCiUF
# DATA xC9hAgVITdE/2FMBnKfXyBfzGPRQfVbqcgJTTmDKCUxdn8DUeX5kp7nM7lD3BlH7ZUD71WB2pyTllKSckpRTknJKUk5JyilJOSUp
# DATA pyTllKSckpRTknJKUk5JyilJOSUppyTllKSckpRTknJKUk5JyilJOSUppyTllKSckpRTknpulKRa9UbLb19SSWo4HDYH/RdISSq/
# DATA 8ryTjpRdKX7Lq7c7n5Yb5Vqn49WajbJf9elvzavRP42uR1/zNdQPO716c1UPqtv2fKg+1b1atTMp13z6p6G+FoSgqJKr/d46Iaha
# DATA VxKm8kfkuLX0Ud2SXqo3W1bTKx0kESXKC1eFjSBshisZbbRrnt+hYje9Wt2f1DvlWqOpvq3kM+z1hmvzWV+1r2rTazSbo1a19m6t
# DATA 4XuNTm3U1HxxlgZWs+GH65JctdhWg3Jar/2o25hUPb9Zpn9qnYlPr6Fm6eBz2e/Ql9UfCi/tdFp1v7/lpReROpIeoqWOpLNZUke9
# DATA arvmD/JSR0P+ny11RF+DYTUndTSsDYa9WiZ11O5RVQVG6mgQ9JvdZiZ11Gk0q7XmtUsd8Q6TMkMPW0tIZTY/+6zBE3ryX+rm9mTA
# DATA 1jSSmcE2kR/2XNmbd1AfygXhWiYIJ0tvqwJFVtqrAXn2sLJtjh4KH+4qTqSRhl9MwLuAv97y2HbnvVGEyGpBOxboCYTeXJ5C47bR
# DATA qm3VtPn62VwcpyTklISckpBTEnJKQk5JyCkJOSUhpyTklISckpBTEnrplYSGSkeIj15RgUsnd4fflUuj5UBWDyH2Q+CmlJqf0oAR
# DATA JV9dmqvLkEZkdVmrD72FdFlBaHiLauiI9YE+ohzKxZO8EJH6/QElzz+na39+ewpSJIAFeh/ft1x734fxPBjL+T6+691gPqpw3GBv
# DATA eOvkVnprqW62dYaykyzuqLQ7Kp0/Km2da3IHpt2B6c1Ufs/BQWqcSR1mZh4svQC/5+jN58x8IvaMFjAU4bCbEn4Gbd54HJ9sP+s7
# DATA iR7x8eNZEsdDff4YPOOmo5L/xVaURRKmT8FtTh4xWaIoc6oSlE8ft7zvpYsZBtVwoHp0lBrlI0I2StgoIYcH6wSd3jiaYxEnpslD
# DATA ykzYImTSTxaT3iG4YaIpn8dOzaHqIYK9x3x+9yOEcHMMJglzuguDdtqPY36iv5iBZlvONW9j0H4dGCJZyj46j11UVrQhSNbBAogk
# DATA uVWnYThI9XAm5U3nicBlasdRPB7wWVfknApLc2CmA0erDPHbEWV5vGSicFNtpu2EWYdp0nEqXbOicxkwkRvHcxSdLvXik7EXjNOY
# DATA DwZvpQh/i8ybu44c26a3honVeEzY3GO0ydWlb45SfYr+BLaI4ZnJfcY434txvOIxo3o2kvexISUEPXo05pO5OBufVrzXma2ZbdfT
# DATA AjUwB8o8UkVpgwE2AnFa5hiiYvUP5ueRunPNcZ5PyJEYXkFsR8X5dw9HafAy6jrBhF9Hjo5bR1HC9xdzaVxsq5mp08DCE2/Oe+PK
# DATA OFIqXDCLn4KmnsVxUsNo/lDSk/gKp0jQcGxXSWTOcwfJ5HK85q8JETWqjjr/hYnN0Qmvmtn8A1Q+Gm+I4LSMTtdAaJ5pWwrhEZqC
# DATA gaiX8RFcA6e5YWZkUDNVfQ/DLHzeNVCc3+dh32AlxSZxc0zg35yD3FkibkbhZhT5GUXRpNy0wk0rdp4+bJx+XN+04gGqIpPDkezo
# DATA KcVzzw14ExKlEkijyxz58vaOzpPF1A+YActcyNQ5qpcRJK1ulvXMQnt0y/f1F2/v2+dl1n7QZDh3MVPx7KzLc6NpZbm7q4IqxxtZ
# DATA oWQ83yGX6vZM4lV9z0GqlazZlVnPK6RuyZoEPennXFRyh0zqB00uzYUM11ba52XU35bRjUKoMn+Ft7J62ourhipdLUrzZEeGs/Qt
# DATA Gluod3hHZi5e8lqdb3vGbr0JQerUqzfUPSeIT9MsnybS4VGCgZKf0pJZmH6LbhbfyMMRf1U8bDIzNSKnEbPVRn0z1OGN4SNZM9FT
# DATA BiyDYVKPtApUZkzPZY1lmsA2Fa0yeVpWITDpz6Ylkjt1+iDULGg7qJx+c7C3U99x2Ht7NN8B7W8k0L6oys4zJkLlHcDZBtlVAGqL
# DATA 0DDpYKAj2IYvVIqwWYXmmdKnvhC0gvzfK9Y0KhC9XrWi0QpV7lo9ox3Ia6191BmFLb6FIK6Mg2HJKOgwylqkIwWwCnaKneLSsmq3
# DATA +J1R/d5bSYR1G+xS5CgiXYJGffQIGIaj/3Kei9UOozzcoQkkZoHhumUXxaopRKbCT6oOMvAWLgV58gCGpqVWRNWgFpNdO98PsGaF
# DATA nBO+K+RcaHfNogrljtcvTJ8QjlG9LKM0SHGcDNuzrdUipk/lpSecRdySYXT7HXPLx9qmMav/cn4fYCVILdDp6XOYJ0cN8gt7vGQy
# DATA Nqt+lEclPokVCCyCbc4ovWxdvb403J2WchABtz50eCztoH86/eL0D6dfn/3s9EuI/pz+/uxXLOoD9aCfsYbPZ/Qb1IV+vSoetPLw
# DATA 6Z/OfgW5oZ+d/vnss9PPT39HP/6SNYi+Knn06YvTr8r0xJdI2uN7vqZ76B0iLbRRTIhSx1s+pzfQjU5Q6PlH1D8EfxmvE/NootTC
# DATA liVZEMQlGWjV7tQkPIL+sqZzloV/Za/GuSdM2pxTmabReKuG0OujQFgNLMpwpyNkoWs1JNy0ktC6drk+NSHeEDCKZ+bGj9SF9ZpC
# DATA wygbpt+K5iYSfMVqQiJqzHhBYkWWos/LriO0S4tduZrQfU+E1yEEXp4veqFpeYngR9hDO/FkJ3jFezcmC5gaIURqxGPwvYPSA2sE
# DATA zOEBWBaozS4BPo9l00eC8OGE9RglWMfgS8QaQRJbFA/abpKbQcyafvaspIO2F8GJBjlPfxFPr3WCLungX47Q2U0592vx7Tu59ot5
# DATA 9ut37GKWqzWQbXS9ud5yHUJBWclAokUJpKt5niPihs2aevOfzu/ClJ0PObGciG5AKMBE/Dvrm2AJjNVW1JZQfsskmFLpUlNuKa1J
# DATA XmSGJjMawqbznWSDgK/mOMiPeqCUhgmNdpnTj2S5Xy9sIRkmk2MRI6MAlIRSVUYSeSmCyiXL08eQ+YmHIl2MF5Eheg/mKHbEEY9o
# DATA 6FGveihqKCc0UGDPIPogbzBIUHc6IOrUg5x6kFMPukb1oN18yo6i5udj3hsG75fB7k8L3Z12kNMOctpBTjvIaQc57SCnHeS0g5x2
# DATA kNMOctpBTjvIaQc57SCnHeS0g5x2kNMOctpBTjvIaQc57SCnHeS0g5x2kNMOctpBTjvoudEOCqvD6tC/pHZQrVPvN6svkHbQ6rrz
# DATA TvpBR6bIvIswrzUzaIaDYXWT1sy9O/0oAf4XYR9fCqKEfdpM0sD0BrWaUhjK3d6qNs653dL5obQ9usej38q1Lv2t0r/d5vfp+rjW
# DATA rdK1lufXGnStVW53y37DHzW67/oQLGp3Ru3GpFZvlhvNUWtdThr+powrAaPbRzkDavg1ZIbeMCnXvOqxSPRsqcZw2Ou21kskVVfM
# DATA k/Lc9KujVqP6Lkrd6DaPG9VJo9ooN6r0qShB1A3avda6pP2LqwGJzWs1IOk+lhoQFaPfrufVgGrteqfRtdWA/Gqj0xzk1ID8TrPe
# DATA CjI1oN5w0BgMjBpQs97udcJMDWg47A87/etWA1KgZH3gQ5e1gLWUJ8LGtfJ2FOLRzXA72b1F4R8zUVo3KdJhNMx1S41Kg/V/fNb/
# DATA WV2PauUzpcGNNUwLduGCUI0HSfkIU2PoWVQH4VHJWnu3P3t+d/ao9K16tdlu9Tjst1/anFL3gknpLKezsH9RVSKNeRE9XIFU1orc
# DATA 5sVxtRQuMeFySj9MwoNBkDzcrD2U1XDJzvpmzFGAvWJDjJ2ckpBTEnJKQk5JyCkJOSUhpyTklISckpBTEnJKQk5J6KVVElJKPx9a
# DATA x7qy89z5c1xFGR7RDZJT3lRHWl0IOwLQjaDO059UWMzn9XjCBOgrh7z5eBuWkoStKsBBlXiqjq9pQtr8QTHpozKR0yct3Blnd8Y5
# DATA d9TGHXV2R50vedR5I/ng9RyBfitirgs+S8shyOLpWX0U+nmj27gJPm7lXGA6ZK+KMhyl3OtPzqNoNs+aASu7YkiaO2u5uZs2SXOt
# DATA Vs3TNDe3UF2z8wOlixq9+MIdwbKGRVnuyQiu9UN3Yh5MbQrpFi/3fEBjn5IXYju5cztWJIFrnmhxdZFv8W578yR8yFyR5z7W5BfZ
# DATA MGACQMP0yflnb0tpdiCqflPbJ0zWg8m+uCzV74ZBugBpNA7W9oMkI6h+MBdKPhpJ4nguN8ixZtD6BEcge0Y86oR8VsX7ITu3cXhM
# DATA RoMBEIPqRKXN3ViJ08SJIR5KYoKTFe8DXgAQaCQPMN+iIvYjd7JEQ1NDRPMcfTXEtHLH9uUcqZcscMYbR64DHLAHh6Px5+APJMRG
# DATA NsuNn9LsbJHOQuE/ZMbsYLoYwhEnmEtJgtBFGkTDIa4sesynHsFPU2Isu7MO6ykSAirCfGeC62/KOV9Hb+3gqwVfHV59KfDqRbmt
# DATA nzFlD69rZwuw27mt75M3YtDIAJJxbJpRUbCOQrqF4/qmyX5eCL6L66C1XrXrK6e2XsvpdFl662zRX8MxQRQK+4RQFmWby0itGf4s
# DATA CdKIoCYvBdHrKt5rwhtEsyQhqwmDKSDKRyARErqXFM6NZUZFwZHNDTCKUFekiZ8Jw8WEeQjUPaQ3aMWQixnODzQRi2F1MuHwl4vx
# DATA JFczDgw5MFQYU100z0Xz8mPnRhT1jAkNWQ8YwsXxeCw8+0XBbtVPgjSj8Kt4b4lON6OkdfR8OS6/WRL3wwHUuIWKLk4+XYQSy3ka
# DATA fe77kRF1Nmq8c/KgWhNwEs1Falo8qcdcLpyDBXfyo2BxRF7zA3LDWi2wxAkILJHlHiXvgAEjGA4RFONQSRbyNH767Sn8/Vz0axdK
# DATA LSKc9MIBSNAGYS8hjyyqyOxCmQQQO5S2SlmL98/oGUUOOCBTQByUOQUVNEg1ugBzHOI1iQRLFfk0YYDBOOwFScV7B/gJ2SQjpcoN
# DATA lBDYIMAAA0mE3liI10ZMjLeOyJA/phZroYRkU6hef0oNHw3B8zYJsfYX9beKkY+Y1ZqNZzpHBIejyKbIH0GUIx4OvSNyWbqIsk/S
# DATA Gy+oUvsBGBvZjiGvHpwESwlM6XyqNkx1WIerj/0AJaNyTvWSCgM34kvMwn2oaA1BhZnwyQJluMacc8Iac9gP6414PcpAuDHqrErN
# DATA nkZ8C2jCWR88I6oG4ZTpWQRjYip8BGUSpn+KxvRzScehuACZ2E4/SJIlMzfepzoLOG6nEhKFeRGP0zo+xwFT8mWV9F4YcakkTqzY
# DATA LxGSO4rjgRVul7fG1NHIGw6lr+Wb8HJi3+jLS2Z9pDHm1QuLfSNvVy32Lbg8kg6u+AujKYTjw8E1iH6/Bs17RReqto5cg8b3RwUW
# DATA 0mt5E4t7v4OuIWMM+TXZlpOKYs7Vvo1PAX1kVBKxQjQLosR7iGhxsFq661QU/2ZMdSxxmThIBkeIrdvyMv+vkpH5mkVdoA7zhXf6
# DATA 5em/nn129qtVPZl/oft+f/pbkXzhu1j5BaowX5/+kT5+zloyX5Y8oy/z5ekfTj+HXM2X+Kmsn/rSo6+f66ToNnrhz89+ocRlKB9n
# DATA f++xxsxvoU0DFRonKvMCyDROtWbXSixuFsaQgFaeey4E06/r+ZrEPY542zacnBINY+5ephfOlLuM46PsaVe4mA62qszc51uyNzuN
# DATA mdxszowMN60ys9ou16cxwwU0d30PROJU1+Nh8b4BuJ+NoBf2+86TYHmV0jLUB1LC2IkQmNNMA2iMZ2JoCCcus72prlxVxgxCg4hg
# DATA PJ/YE6hD8BVPgeQ+euSxXXgf8PYACdseYX/kuk3lon0IjnbN9I02m4Zz5jTH3g/y4emKhsw2y9uMU1b60LPSj9mWface41z6U7l0
# DATA LSdzKU/+csRkb86LX4MT38mH7+jCr9uDiy0Wi51tm3yGPeY6JGWKBc2UZQznRJZzqs0wUBIzCL8x3QAiXVNq0lRWa1EMo58hbhXS
# DATA E8dRwnIxaCwtK0MlD1JcxJFxoyiM1VBxrBcQkVkCbXFsV1I8km1mmCbQx95YIm5HScjnAaTa9VY3FVsn7w8qBP5+rh7JIfw/V0li
# DATA YYa8zEiYOLEYJxbjxGKuUSzmHJ+xmyT8ucj2RuH5pXSqnwqcO30Ypw/j9GGcPozTh3H6ME4fxunDOH0Ypw/j9GGcPozTh3H6ME4f
# DATA xunDOH0Ypw/j9GGcPozTh3H6ME4fxunDOH0Ypw/j9GGcPsxzow/Tajd6jeol9WGGw6E/GL5A+jDFNeed1GHsaqlXvVqzPaq368d+
# DATA t/F9+p6vkV673W4MVquz6Xu1TpUqtH3sN1rfp+/558g2Oz2ly8JtKW0lDbcUHRY/xyvR6ObbuNEoZKQXdtvFBH2/ftkEB9Wu326t
# DATA JNjxrzaH9UbtanPYENO5uhzajUJteQV1aDXKBRPc0MpWo1xJDu1GuZIc2o1yJTm0G6UuiV9dT7lgguf3lCvJod0oV5JDu1GuJIe5
# DATA Rmk2rranXDDB83vKleQw1yhXkcNco1xFDpu+1Ze7+Vau1QspqguJqv2i82+F9YIUV6vbCBprxdLWiY41m3VLdEzST4wkmAVSdKor
# DATA +ml+8+kSaHa6VgLN7sUTyBWh23rKIuyWwEX0zASjaT0zgXuWnlnQaDXqYV7PbMj/s/XM6Gs3HOb0zMLOIOgNMj2zdq/VaraMntmg
# DATA 1a8FnUzPrNNvBP6165mpqIfa0GBmQhKMJyzJAQoreqEXqc38rMMrlWsW/fMpF3XMvhcSiI2CkuSksBdlTXJ2IJIXefKpq3Xf87Nh
# DATA pi/rd8np22lyfBTutlTU3GVx2kq1uOpsx0y0jeTDzr5M5FdWD2t1a5FY3Vvz81EYba68x3IUDOITXojBilvV0zZn1W2XAxY8Kzaz
# DATA uQ376fQkVtV2dbMGml2n50Q0rNoq2CRPln0nhOaE0JwQmhNCc0JoTgjNCaE5ITQnhOaE0JwQmhNCe7mF0B4r646o4e4qKTN8pkKX
# DATA uEjqIo7uoSLkdmHdvEsDG9nMHkwruls9jO7wE4fRrVv7j3GRbzuMhnsn0ZTQFeGw5WwevwoQ/wFEMSY/4nT2H+seNLvLQmssBLLX
# DATA 8LuNbqvtd1u3OUv73+U/Kgu9u8CAP6TZe92Xgbe2fziIH8s7iq/Y6+0fPmHazL3ej6uf3LtL79o/FMo3XPg2J32rdvgkJLCuuOCs
# DATA vIj+Gye4p/KxT3cr9tHZgryeGvaeSPZgHHfVzz+Jo+kej1ZUg9CHQ2e4pX6UBdq9vaDUo+YIbvVKhB4zJK9KO47ubkSz4wgNM45s
# DATA g7wr3YPajd4kZaOZI17LGF9mBDhAjn4/w1aC6WBvHO0fSh3lf+dVaZq4q6H4Xq26n78BLljl53XcW5HT02RsT7RknTn66ZhVHLPK
# DATA KrOKOQzs2FUcu8oF2VU2kmJfA+vKB6Dj0gwg45j5PpizyxCvPFsir5tQp2MoQFclEuTFQy7MObJ06qFsRFLfc2yyK4p0NUuQrmXL
# DATA 0dW2iNExfIHp4wPmH2iKghiduicTo9MPrWjEtSSpRwKRNmvJsU96E9H18+6sCRswIdDzbmSG3Q9PwjENoufc61fVvVOCwIV7d5eu
# DATA Y/NGL+cWfWFV6/5KazSIP0oJPYQDQ7Vn6HUIZBlaHIHvRaodVpLbjbaHSWy8NF4k0PIdipwK+LcFNYLDIdOnk6gFgcSpovGhIi49
# DATA dejekMXQO1fYYkb1ezb/D5WpTg0z1o3CiMyuTWujrmqB8U5qc98ExpDMlzjQ6UDnKujM0IVDnQ51pufiyWfG9feApYY4kxzihuQo
# DATA zN+ATiNINon6SWxR4C0YoSr+u4B617QPdYtV7jvjFLMepZyhFilhKrl+PJmEST/SPpCRaxJipQUbF3bm/uOSze49kGhVb4mYWYhd
# DATA JnCjRkBJtH/JmWIvxRr+LXXebRWiqvAsLJE/KXCqMIf+MQNA5goffIZ0WsjpqPzJcoMQDurMr8WeJuYLnSD1OY88rTvMQGk/tQLs
# DATA EDRFX4DWlNwXbcOBGpy/wQBu0139GIob1F2O+ebXs6+bn2Ejwt3v48MWdCmOWSM8CaHakAROYgu8y7Uw9nxIh1ZHOzNJBxqUjHYH
# DATA R6xldUfVpV0XBTkg3g1j+rkEg9makgXf7v/nZ/9Xy5SimG1VswqKKapKMpBkvhQwRviOPRM0eTSSZCdE074ycNeA54ve/cEA1Hj0
# DATA tGgB9dHZyPp5osj6ydBewYMM/8Q7siKKVkwGNqW3VLzXgmmmCjgdyKRUfnoLijB4Sb1KTtaoBOljJ5eq14L1XKJ6G5urN2eLUsvA
# DATA y4LhqSDzYKzr+T7ryZCTmJWk1vTEmmstwCaAeTQJbVG22XjBs2eaXy4E0bMCkoroe/ejCepqSGgtHUGsiqE3LtV8fJ3FKUP0ivcm
# DATA xBfxmkGU9hcpGohTkkXJq6hl098uWr+b61b1XF2rGPFp6J3jg67TN7C3J/Dq//GbOrSSBlQnWDyYQs/8BPJBZFsLqjtqC5nip16N
# DATA GrSLoIWsv/RDmoNUvPdpyKap930xbDFfKECxThKfV/QQ3jj0XrPvwBlCCZfwTFpt8qp436evIRsytf+VGfKlq3j7CJGr5o/I0dIk
# DATA g5JIdB0bODukjl8WPqdMCwzcgWRfMKaZ1KGs+KQyFsjdMFLEaQIlPY4JoTz4HrhLcTIwZd7SwCQSTLUoVUleRr9hCUXyxpV+FAnl
# DATA KfTIjqOYeoh6OJCR5/kYPFoXGjz+ehHxyqd23roRpILJfsnHwbDZABkDaWAk0yFUu5eOoxnVJ3cOHlsgdMbTmx7zm+qIIBhU4dWF
# DATA iZWHJu8onEvTcRViITGNJyEuHC1CHjjwdDSViQqNS/MrGT6u3/m9zn4JmkiRMW0zLEpYY34Sy4AsVYvROBUJTSFKDqOEvNsJUtF2
# DATA zDS2kWH4pek6un6iej5hQWZ1xjtpaMJpRRqtj9XkjtLGE5MYC7k8d8BIwbITMrwAsxYrNw9XZNnYhivmilTWPepgaoFXEwmL/xao
# DATA aMFX6m4j7njSKJXztJ6+CSGXbLblQi4u5LJGQcFFWb75UZaNAZTnSlEhd1Rg1VOOba0FbxzNccSZmVBYEhMqlsqbcAgme5DPk3DF
# DATA PmsJhueZq/w8/STr4IesSvLRl3t3aCAt9jd99D13vK4jZ/msc/lyIRjLcFiUk1g5ki79tx/DOuRty2lfZ0WxPGZxN5vMnttjjTCH
# DATA 9Rx/4fKolZiRf+8BY3JjIhBBDqZLs2r1/fgEcshLZTuvenxhgegUoapXvdfp/pAGU4AhgJAMCb+KSVg0YYObpicye5hjo53HS8fM
# DATA vx8pRVetTQUx2oCwGfRxwV1GwKsXPwpX9KLy1vJWxIKZHICk6lj051RIafaXYcnJ1rmMWY/bVrn8Z5al/F+QnDz7tQdFytPfnX51
# DATA +vmqwmXhzj9ngpe4v+Sd/YyufUn//fr0K+/sl2c/P/0CT+DeL3H7H0QCk27/+vR3Z/8N4pUeffiMbvuj3Op0LF8AyOalHPdP1AFE
# DATA M9aj0Dw555Gg4slueS9dyIRVNuSzbq08yB0YPoOdCUcEpjKNGmLCyh0OcTIsLYx48/wWFcvXhAZMpDKchGUewkmnv2kBy0KTXJ96
# DATA JXDAsTXcK8NjFXT5qfiEMkHzxAfKJGGCU0TErlTQkndLjIKU4zWQ/lGBcoVgnKjlri145fKW94FLjwSrGO3oEg+bAwTYtECQGbME
# DATA aL8RDYdRHxvysW1ZdtyEWgNc3zoNKQ36OZFw/4qi5U42uBmW5HvXs9K13KkQTuDS+fqn8PVa3vLiLv4lidDckHu/au++k3O/sG+/
# DATA MdcuZpmrhkzm8pn1m+sQucyVEVPyIF8wbCuVAiDZyWwurnCWYOiBTt0o6EW88DdPdavRE0dHWGB5SGaQyjye7Fgtc2O6LZ7ZeOBx
# DATA RAaJ5S9R+EvB+JfsKnGJajSagJg2UP7HNNTjDBvWQJS0o849b3tdkZVUllTOgQVZEOJcMkUKUkEdogKw8pmWZ2FSZlRHLbCY8Ch7
# DATA aMEE3IgslwmwbYQNTgPTaWA6Dcxr0cDc2cHsNJO5AB6+OWh/GWR/RcDeiWM6cUwnjunEMZ04phPHdOKYThzTiWM6cUwnjunEMZ04
# DATA phPHdOKYThzTiWM6cUwnjunEMZ04phPHdOKYThzTiWM6cUwnjunEMZ8bcUy/VQ9Zc+uS4pjdsPsCiWPmVp53Usa0pN5qzUxlsZ5X
# DATA FWsXKrwuv0uN5yXLGp1Wtb2mwiG72fJHjcak3Gh4tc5IpM4s4bGiGlkmPFZfEX2rWnktSKqt5LXa2pTXXq/VaQYrefV9ymundVV5
# DATA 7Vp5bXe25lWJ2a3Na6PX4V/zea3Xqp5P9ns1ea13rsQG2v1OK6it5LVRvUobaLSvxAYG7WDQWrXXRvcqbaDZuhIbaLc6vXZvJa/N
# DATA ztPbgJUcpdZotUetevW41vp+pyCPSwNqv3k5ETsaS7WInQzLlohdo0XDRmcHEbvBsJkXsWuEjUE1E7FrtlvNdtOI2PU7/bDXz0Ts
# DATA 6t1mp+1fu4gd9lCVZXVDe9eGpV9nqdV1GHNm919Ml64YdK1nS60tCbpyynxOZbdYamtbLFXPCbNEV1dlVKxZTzMwUVBTrm5zRR0O
# DATA MTUsOMl/6vy70YWLpmRTXkeU4cQYGnl1OmU161T2LqcYJysGahF3bROY0F4xXrBRbM5qgS3YdNVinL6c05dz+nJOX87pyzl9Oacv
# DATA 5/TlnL6c05dz+nJOX87pyxl9OWZvVFJyHPOkQn9XvvLhPfp6W/8qQnMMNj9+5U11/G9gTkLisB4rmbEmWz+MxnucOiurCX9mWvmY
# DATA /je9P8dtkqz6QQmwqW8sDqPTHdCE2+MTPGsSv11MhZOxHk3ZIxi5M8eD6A7abz5o7w7Yf4MP2F+U/fC5OXifBba2syEyyRufZp2S
# DATA hyJkAYLlEX3fxoX4bM/pv2AnVs9j38kCldfBjVhgIbhiYsQij8M5rIj3lUAPkyFQrVIfSjkxQy30/gLRGN7B4B0tIArWC1kbLLBY
# DATA v8F7QJN1+GnvLboag+Resx8KTRRLNCh2BbLbWBM4y4lyNnVF3oDq5zPlOIfeE4PA07C58NFMphWKZbrIeriVSanQ5RC9tsUvmHX7
# DATA QUyebqROq8vmV02+/V4AukVD05+EJ0GCA/WKUPQkGMvR/EAZqDdGQVgngQPoUZAIMYVkPn8eeh4wSeoPFnMUyRyCLnKUr+ZR17JR
# DATA bZhKS7CKDQ8Q2ITh4csgDAyVepAyS4Mi1gpYnoZPq0fzLdl7G6o3F8gcRhGTMYtIQxsSCDBTavwgUQIG8ThVeoxGTYeTSR56JxiF
# DATA OL84bb8lk+/La9ZU4kt0Yt1OxWFkh5GLGLlgVY6WytFSXQYdb0Tj10ZX9b2I+wCDhEARPWkGG6qxhxZ31Q1zIt6EOLAEd1gEB+gx
# DATA CVFzYKncLg+sHzOjk7mQKdw2qudJBNerAmR3UAmWqBMke02AiS9xSAgvPyfD+nmTYXMhy3BzfYYljyrLtWKWq5vzzKEx23RhWnv8
# DATA 4tsSmdo/t5rzKsz6e5Znf22em5fNsg6Y0Q3vro+5nZPjLAGTaeuSVddrs23lWpmPznQzl+eNgsivLaLxwPJoGC1eXF3kd8UNi3cP
# DATA Znz0hhew9VzKCCfz6MWnRBQ7lBR/RA+F0OO67w3DEw5pc+B4biKq4MFaQyR/lDBRnfH/0/BYa14ZCrAfqnFdD4UQXAsgi479swzI
# DATA K97fEFIY8LyHRkZrmCXYP8DOIGFd0xqZEsqWgZQ7C5VI3szQA1M6mmaIDlw03zRl+waDcNu7OhDuQPhKoHoFbTkc7nD4Nlj9/NDG
# DATA KmenuwHHwNAXbBZ4yO2QrzK98DhzdYqitJSxmLKrMQSn4OvE3ip4HSQ+E8pOuFcVRESfG4ogSrqIRGZGDoNs4ly9tHpy9lLu2KDA
# DATA 78Eo9CyCvPPA6Sfvop885RgqnpBo6uY7JZwsUwh82qKcrMOKVvAPKrbPv4JyVhsXlJH8cLOEpK5XEZG8n4vcI6RNJgNR2iREMxUE
# DATA U5PwiGrMxGc5DiuSWPSfIebOin2WLDLlG+m26TyiCbOsQPBcueK9HiTJEqSs8TQfHk8C1mxk1DpPlipKzKSs2AOZSMYQM4+nOk6u
# DATA Jg92J81Wf3QXyVaXzB5I8fJbim/qV7Mo0gXe7MsdM4DGqZmJPJVWaGbKF2zmNzc3s+4UqplN0D9bkpG9Fjxi6IZ+B0MsQE4gmqwJ
# DATA IXa9ypFakvXCBSBM0bz0Iomn4/hkvBRK6ISZjTG4wheZpR5qc97AhwFyZEbFp2rC7UW7sUbMjTIXbMcPtogZZ+OV7rEiPaIokpMQ
# DATA WqzkcqYDRQbOLamVwLJ+OogCmgVOGKAOw/mS/OkCdRyp4FWge7KSGzOTeV50Ie+a6aOlZgmHnO8jzEg55sYRMCwQRiK49tR9c1tB
# DATA b6xdLz0GP9h5DCaDndMtoq4belPW3k4fLlfGX61tI80KVCNE0wwyRuEkSmfMfe29wyNmwFGCcZAcgVYazIzTVOvUn8SJjK/SV2Rw
# DATA HQaQSEZY4Er65fpSPf/D6vd3HlaV7yJ8BXp9FDVQjmoQaAVr0yVl3RvDZazBouBQRFv4dBzIcdCUSt86Opoi1CMTUY0wEVhhanCA
# DATA zmSWMF89jbrSzJyPq+h7OxTshRha37jQ0Kpp3QFMBklwgg7CuxPG0dBaqFbBNX2HQg9hgG2hVDmgvRe8Y+MZzGi4sTTk6S/mFY9D
# DATA fmYtW20P6CfBDHXOR0L1fgodIXu6dt1awku16M0KeD9VhPabH1PMJDD7IXn7qJ/mJTC/OPvs9PPTP55+efZL+vwz6FlCtvKP9Odn
# DATA 0LE8+0xfXCeL+fXpH+j/X5x+dfYPLHd59ncsivlHkcTkpH9HV37J+plfsXKmd/aLs7+HgObZL1gdk9I+/cPZP1ISv6C/v6Z3Ugq4
# DATA 6Wf0w+/pZ7rnX+klX57+6exXTibzhQiUYlsahis1LCrL46TTA4lFsQvr0fSgxN+PsNkdUdQ+JOuUUMtxwJGrwEwRTMw18BCF648q
# DATA 3puPZmPAFxpM0VjItQI0GTvwVv3M18fkv6QnIn9OQdOOoeox46YVNFca5fo0NNkozV3YWshr6ioCuKK4SaYdxeb2B/zVA2nXYgyS
# DATA sKsU0IxSyQqih7KzMcSZ3wD6Qctw7tQzd2m7a1DO5FVSXi2PJpjqIjVjAGp4mod8RK0PO+Zj/d67YZAu1PIt1dgColCsroCWo7HS
# DATA xJ5T1hny5tE4VCHrhOPlBJAGi/GqnOZuJrkZ6RT72rNS1NytHE5S0+GC68AFWmvzMnDgpVhOvTEocPVIYCcgcCEccHMwQOyyUAu2
# DATA 3Obz1qeuQ4ezUHwuNMLUrF1oMlMU39QMxVnlHCOIMVZ6nPZBGq4tXno2zH+ZAJ9+GypDYjlavjJ9GM77iHvvKseZeXwLMVDm0sz9
# DATA TwQnDLAvD6xRYKih/HqSIp+syeEBXvimvMWDsorjo5+nKe8j83gPl2ARHVQkr4TiSjxKqXXyRgkOWwVmGc1JbzrpTSe9eS3Smzv5
# DATA mp2mQBcBzTc5BbjMDOCqJgBOetNJbzrpTSe96aQ3nfSmk9500ptOetNJbzrpTSe96aQ3nfSmk9500ptOetNJbzrpTSe96aQ3nfSm
# DATA k9500ptOetNJbzrpTSe9+dxIb9abjUHLv6z0ZmvYHnZeIOnNwuLzTuKblHpEbtHrC81Yl+uyvxR1w25WsX5DeKj4F7+V1y/sDoZh
# DATA Z7WWoQno10c1v/lpueM1a55f82rVLv+pN8udhkf4uNytl5vldrdc81ue3y23fa/Wpi/1fGO0Op1mN5R35PPsN/wsz/S+LM8tP8uy
# DATA KItahtGst8JVKct216s126NOZ1yuVSl77U+7lNlWvezTD61OuVbrlNvlZrNca3QL1lIL+2GtoHnYawXDwF+nedhYV5SG5L6vcty2
# DATA RBgbVlHyNj7o9Pu9NYqMtY5X9zufdlrlBpWk3vWqVKaOV/Orn5apLeoNKmHNK0grBmG70Vqbt2anneWNEraquWtZRjWvFllr9But
# DATA Syg1ctfTSo3Siy2lRspLv7uLUmPuCpQa/bATDiylxqA1aA8ypcb2wB8EllJjrdnv1K9dqRF728vbIA05XCvGJdjYPKSRjC1KiFIO
# DATA a4UZcaPzbQ//EtTwGG5kSWh/ay0xyq8MJ3eM+vtW/tbOJThFEArbMf8q7uY5iIamhxYAz4VCVbtfTFhRwl+ZKGShTppUJ/RvXf7N
# DATA rVY1mkY2st389lqFRwGLVGaZ82XLpdYC1noJx41Sjecag8aT661AKsW3m2/ndApNw7PYwmTI6UA6HUinA+l0IJ0OpNOBdDqQTgfS
# DATA 6UA6HUinA+l0IJ0O5DBA575bK4ueomw6hvgjoRkt+fhAn3c/CVU8k+Ue95RcJC7gCUkKpvoWNvrt1ViSsT8R7cdcImquaqUiV85P
# DATA RkhkQZ6sjtPLUXtvFoX9UJ9GxBk5xA97aI+8DmR28sadDnenw3c+HV48ouUOiruD4tt5t5+bA+QPokfShUrkn6ZLLPlHcsjSFr4x
# DATA Rx4t0lR0mbEc6sSzD1dPPeMoKI+86uz0EKnIycw0GIcXpM82rJYSeuQuTjfHE4RG7XPejjl7F+Zs3lHCpogPm+/DeInbfkR/t3Bm
# DATA k1Oci/zh+/LxReDLNnVwQZLI1zaTRKraFILI13CKc4hj3XBKGR8kNst4hNzJVHAeHKfzoctKU54lCDzH0VBOMMdzVoFI2TUhBIVk
# DATA vGFIdjQGIKIJSywHj7kkWhHlabgzL1slr+9YJW9qTlDyybpCXgvG4BVgrl7OLnUmvmDOXMsSDtOKekNEl+lp1BQvkPC8Dppz5Jrx
# DATA h7ogob9ITuYjselVVIzuBxeslx9trhfpUcpSFgNGJpmNTIOE5qTelOa0HsYZFgYFdSsWJEAzkIn/ANGwSYVTUSgDIUHKOiL0eYbx
# DATA /nipwc0ztJH/uqONvB8vmMPiJ4ujrD402/RMs0/HkyE2jUCmgQaBGaZX6BCsZqRkjAYENciZ9anixqN4gRNvFe9DTAiYW4GZEgTX
# DATA HY2Dnxqijqdkn82GwgvWz/tbuGf1oCo1RPNrb6YvSQ29n8THsAEqM81ujkIjHcub5MhogkUfLBz3p95iiuLqEQYEwSyIClmmMZj3
# DATA QRXNi8vPsN98sGO/YaNWzC2WZC0zMkziBdjHF2CqGAt4SPiMLOL9UMUaDPTIAqblSIZShmU2EW8g5kLjdbE+bpbK9mVhaMhgtpuE
# DATA u0n4zpNwN+P+hs+4N06mn2vKNt7HYna0iCor72q5d4c6dLGF9f5LFNdsq+vIVkprc6hcCMb8rUh/trIvUgymH2PnkLxsOe3rnKiT
# DATA xvd+sLKtUk/yV9nlrMf4C5cm59/HOWUviE+w1gszjg3IPGkCr+ML2UN8dJrdzXPKW/ci0TntSGzrmS1VYr454GA2UG0Bav/5m3/S
# DATA MIJfOfKFyk4QpDcPx2OeuiihCWH0+h7wZ+odCcoK5qwWMQALG81YRotJTzdX4CWj5Xw0UWiWASvPDY4i+VmQH5ORYdoMUjOL88vj
# DATA PY8g6VLUyCWqrSTMCOcMG6BegRaZoUy64iRIVjh18w3KokYGOLJi1UtIq2Ul41CbQ207o7YVe3NrJ27t5BKIbSM4vE7yXRZoGioe
# DATA fSZzR13zQnyOg/fZE8JvAwI45+fZay0rSyeCFRlbDnLXcmsastRPl9+i8ZfPfvMVb68/OU/oXj9qhjNzwawwyAGRomR8LS90b0vG
# DATA Vyu1zesvakOBnVm5tEtuzcMmu9kVk9/uVWZXbbyg39/V/L/zeJ4zib1vn5dtk4jJdnblnGquWvmub822gq9mwUx2pfIql5h8yFs8
# DATA TFdILYkoWNi9O3ImWOVZbU+2g2rZJRl/IpGqmpHvViD2tiTxlOJPgq1YSisbAmxW6h+mZn8JOp8Bt+9KMNUwNbPk8MkoGofZOBGB
# DATA rXaOvToJU96alQ7qzWFG3sz0wGqFExBXNq7I1jeCugUT0DutvIGS6jOjgeYOxpBqjT1UqsWE7sf24Cwd5pPuB1NwB8+oABHOKQbJ
# DATA jBd6OXIMKXKEK09GoQD4bOBCyUA0zeMaL2wR6Kh4SswOJTRE0+liRkOP4g/Ok0vf5np/WdCzJcLFc3SeQ9g6XL9hDa4vzn4ueldQ
# DATA zvr69F+VNBfEuaDF9fmqAte/0G1fQqBLpLVO/81Khz6xwNYf6B4tsvWns1+d/m+j0nX6Od34Jb/rd2f/jRW6cNLBO/3t6Ren/0ZG
# DATA E4yd4NYLgf8Z3FtbNyAVmMSQd51gnGB7MziGlVpT0JPTkMTsfTQyToX1+4R5w2XpQtNul5Ru6BE6+yjoYZyS2bqwYbPNgOy8F2KG
# DATA sE1s6yO6y2TISW3loH82Mty02lahVa5Pa0vUvo3+E2/Jtt5q3fmTlJpb35g3sKuU2ApE2EqLK6gFQimMk9c6p7muXFrr/YBAJ36m
# DATA XDerpWq1yl6DKoCGqIr3PjkQg3pYwYInXaNghrVgvfN/HvQOkUmRo06NCAWaK3xEjgBnC4oaWuea22aYku88z0o869wCON0s596v
# DATA 2r1rzayLe/WXI5h3gx79qh36Tv58Z3d+I95crDFXdDtG9zz1oevQyMoVnCV+UqXZbheTJt1BqhbNBlg06wGZB9hJXKKCRpD0oU4T
# DATA URHGEbSkpgP92mEQjRGv7AfQKmJtoXyx4G0DU9ETcnB6gTmapjMUCSFS6iG7qmVlKTNnQCrvo/yzShNvRR+RzSG8Qhf5TDmfNuf4
# DATA xhQrfDyHXbBC1CyQAGw8YMksgQWpOStOJXqwJPD2CJGyaBCok+yhAMMwxT7EKB1hHTNAVKMvuisoVzTEBsT+KJwEHu98ZxWuGfsi
# DATA J6XlpLSclNY1Smmd64N2mursCJ9vbhZwmUnAFcwBnHSWk85y0llOOstJZznpLCed5aSznHSWk85y0llOOstJZznpLCed5aSznHSW
# DATA k85y0llOOstJZznpLCed5aSznHSWk85y0llOOuu5kc7yG41q89LSWY1he9h+gaSzcqvOOwlnccVyXrpccSLNVK3l6ChatU6+wuvd
# DATA 7uYar9a7jVUhp67PklQqKUtcql3tdLu9deJSdUmkHyVMQaVe1rK0peqcTz4w18mrSQ269XZr3fPN5k7Pd3vdVm/d853GLs93wl47
# DATA qBUrYeI36p7vt8pk2M0um7c/qdea5Zpf8/haWa6Va7V6udZol9ttr9ap2UnzhtGCPFdn0Bl019Ugy4UVLL/d9Rr1Ghk8Xu1VR91q
# DATA ITlTdyvJdS8hgcVdSEtgSW+0JLDqrVav7V9GAqsadsPAksDyKaF2JoHlD6qDRiaB5XdatVb3+iWwaCZUpt93mrT7PvnKfNwq52nE
# DATA 4+kUPT4gZ3SfNIZT4FMXWCeQ6NDKukS8xfhxIWRi+YCVu4MC7DdQvKOgePaA9trFeeC6OZ+OEnY4Siirg4gTrllsa+ULkV8IkDmi
# DATA Z098FJDLnjBucM2KXVGGa23ERxtqPsKwSbTLBI9VdhA3tqZf/P2cesq/qIXicFwxt/Vk8/PGT5/zmg1TuM2yXsbAd5Lj2ma8m6f1
# DATA BWNeZ5OL8bmTS86C0/lyOl9O58vpfDmdL6fz5XS+nM6X0/lyOl9O58vpfL1kOl+wBXVCPhwc2qpfcyyZckWgdHfF1uNF0g9hIGxV
# DATA h9GQQabqmPeaVQCe+QhiBW8mSYw8vqGQF7oXQR4ao5MjGZPNa+8WwLQ1J2AIW8LkoiTqX9jWyO2wL5pjJhH6TkPFx68wrhF47r2V
# DATA Hf0nHL1M14wF+4dPGKM/znKDrZbDaErVoVTNmEZU8T4cW8m/jsGHuitCqiWcY5wEcoaKWx1v7WGPMs0v+UVW/hShLg01OAn1Xmzw
# DATA qXeCM4sKfdJvnEEya659nNop6x/pl1e34Q5uQ2qfrFx3s5LtP85lRsioTB40SaN6E04DIh+C+g+fGDD/8Ssm8QryRm81F27RWAUV
# DATA NrpGvT07BnlbbtS1wWePiuVVxTXGtrW/cDnXNd5uydBkDq+nhBgvS53tCYbuz5MxTfn+9m/lKzYD0tf973xHvtOjVKcfv/ImSzy8
# DATA sv94A/JWoJuGwnT+gBH7njSqo7h3bAqXYlNwLArfbBaFi7LbP1N2BROAlRIJWZ/F5D4PYG733tM03FxSPsi6ALVltLkgb+iz+xnz
# DATA gOQSD2178AH3W97mhUWhjU/lqkPAgtX3sqduI6eah5CPxm4kuDdKTIoKgXr1dnL7545s4gU4XM3/vWLlhDwpxlXrJhS5RtaqJlyU
# DATA JeujJFLQLZqyViNhN4AZw5JleECYuSwFAj4BkdlkIRwOS45TlwyBvhijMh42FHjJVBjtLU4PcBwEjOjj4ZzFlZKQw+iswKUEtxjo
# DATA e7wwyHzj0/ARx3gVs8a5OkbfjHPyJgUH7hy42wncFZhyHGeW48y6AKrbCB2vi0vrbSFsIsNWc3kVRGAzz5R9bpqx8SZI7lVkQVeu
# DATA LvodvRNDM47r28CaLpEyXOZgWY5gnSpyPOaINgsgYK2Yvdt3EGI6xJgmnw7UBYWo5VtJ/nBYXN3241rJL9U/Iaeoc7SBUl4F1ehd
# DATA b/MnNtm8BLG5xYyt2UMrCsA+SzacxB5vJdkiPNwQ4A3dw8KdK0LBG8nkTQwrM50Xl0ceUx6hl1IYaR3F2cIQnM2k15QUhdl/DY6D
# DATA BzLEKjYzKKzoMCi6iaoH5ns7mea50IQ1K4BIix2SU/xY5DBBeiYSSeOlCoSa7g6GKyHgoqdPcLqLXSdzTlnhv4pnmgsekTDyoj9f
# DATA KBWmcTTBRd5oBMIqkMSx2gW4u1KdlYIhZFMRGyZnUwtprXzoFHNLvcJvQodqzmcs53za+W8GQs3cjIOoDqLuBFFtLOIAqgOoW4Hn
# DATA syZ7fS/XSaZwdPNokokyPZBlUiZALVkqgFI6701NgwiCRRzf4eqi39FVBjH7avByMltocET5wpaz6dLwQe7I4MrZNbkRJSiyAhA6
# DATA CiCgzkr9PmR+Swwea6J16sTxGqQqexRgYPxJqQMpJKN/zMCVucLUE5CcDzkdlTvZc2OGpc1aRWbjA4v+yOc8rrTuMEOi/dQKZMTO
# DATA AXhHDIxyX7QNYaJH6ljy5rssHluRcTRft6QcptERl/0N/rQFu+a1wWUngQ1YlJr5JtiYa2PsrpbOegkBdl0bFxRgf/xkswK7VKwo
# DATA sGMSF2qNdBW0X2ol9g+xZZRKnixS2e7FFjhl7lRFpIs5EJQ59Qp0hE0YATZQeL0FAV3FmBr1K94bEROsLpho15tEKc8eZa8Ltiux
# DATA iihvApFr3Ft5ZViUGCBBRK9LlD7bU0vbFyzoghX8n//wh801nLNGqWimdE1CIf5FXDXqR3Mjec+/ZOpLzH1LoFq4VOOZPnU/J2tL
# DATA mMcXh1fnkeDz+0M+FE5zg0kvOlpA91GFfkt6uBOpKFF/DAjsM4VvNODfZMJ+FTV6SVudpLvZ6nvBREwBVNZZ1Ym1YIoDBlvZ5yus
# DATA tuCpHodzSGLJ7ibztMcyHhi9WOhjCWlZUeuaghkQHYLQH2WHRk9qCrVBwXSQZ29+f30h4xOtM849leLTRbgIdf29gxkcJm00gc6Y
# DATA mE+CiIM5fEEdNw8hAP2GdEhekxDDSTND5YRR9UMcLeD6pAqcIoTECc3lKcj0hlBRJFeJRrsS0zND+wUr8u0ttqechNRhcYXSmyfB
# DATA MfnNEyqDrswP1FGCkSLIDsQsE8Iw4SBVoIBGuemcheOQFnCJzE+oI0/NyKBG1QmNGinPJSNQPFrLqpm43DxSdO4hzX81Czew3zOt
# DATA 1w93rdcPWYHPWq7C+casd6vlsCQ8wn5wOSBCBUmVy4C3ydjrDeV5yrGKDBmGwyHXsD0OBL2UyatphsbhHblHmTNGU0F9EQbbn8hu
# DATA 1kKF5kGC7Fm0QYK5ItVDuFbvLtQTOw62qF1/NBD1RzH4swLES6kldUO8FAtvtowetURoK+j98+nXZ393+sXp/z7909mvoXt39jNI
# DATA 4tF/vz797dmvRBrvd6efn312+iX+nv7p9MuzX68q6tnpsFbez1iND89+ffZLPHX6FV1kvT2R3qO/f/Toli/O/oGe+/PZzyGnhxz0
# DATA kvCkbKT3vjr7Bf39NX5mxb0/Omm9FyFaI5Zm683LlPNhhF46lW3BUGz4oYnNCPM94BghhgGYfhgpyPoGfn+ot5MkYT+aKcyVLjAe
# DATA cW+fxEzWv1VJ73XJl9WBnJieHaVB7dy0jt5qm1yflJ6YTraS+IGYklCeFG/GSGStOYYn16KWzTuqZ+rQBVWFTBjxtkk4XTg9vR3a
# DATA 7Mol9QTW81jOQw+izBI36xGA0KOb4Hkexj7MhiUy1/hEifpohXPmWRPpXz50gEaLJhOc0YGYEDW2ESO+kP1tkQEudqpnJbF3fiGc
# DATA xp7z80/p57Wk3qXc+0uyAHMjrv0aPPtOjv0ifv1m3LqYZLEGLGm9Z9l1rkNJr1hUvSgiIdWA6SYLHjG1XSLyv+ITSyKKJYuzssYq
# DATA TBbH4Tye8TNhygfaY4JL81E8SHeRyfsAdSjLWMUcUfUiQsAbd6n4kwgbTGJCZdizJY4+Mxd6Z5AuEgiDBUwwSpXM8fySDtsnIfoP
# DATA l2jJLSM8OKIEiMAKK9VpY0iDsch99RGs1npmTg3PqeE5NbxrVMPbxXvsNFfZFezeKG6/DGy/CtTuVPGcKp5TxXOqeE4Vz6niOVU8
# DATA p4rnVPGcKp5TxXOqeE4Vz6niOVU8p4rnVPGcKp5TxXOqeE4Vz6niOVU8p4rnVPGcKp5TxXOqeM+NKl6z5ffq7cuq4g2H3XDwAqni
# DATA FVeedxLGy6m+1buWaly9Wjeqb7V2O68bN+x3uqpuKIMReVaTRD1LotGoZm3ji9qeHJ7yu7n02g2/X++vNJTfrHm+74/8dvW41mh8
# DATA Wm553Vq5Vm96XZ/+VMsdfCl3/TUttyrN1/QptWZ11Gh92m577Vq5QXZQa5yjOmcSW5GJ89trK6BjKfdR5i3jrDezCqjn3vutRt9v
# DATA 1asrWa63ql6tWfu0TGVtkLWU27VJs0F5/7Tsd/WVSxeg5l9C6I57hRa6kw5mCd21G/V6o7GD0N1g2MoL3QWDbr+RCd21W81uq2mE
# DATA 7gbtfrVnCd21a/Vao30DQnfoUuXteMNj92LdWtSH+15Io0AUlCThwmLeilRcnRfMsuWyfNIKt6wEqXQNrQQiC/F+O611EfgLOVWP
# DATA Y29VBk7qGbUEtrboJqy6mkkDy/MSciptka5bv1WgqGi3KrO2tmaM49OrX9VtanA7WMF1QREn7eak3Zy0m5N2c9JuTtrNSbs5aTcn
# DATA 7eak3Zy0m5N2e8mk3WwxNyk2H9i6K0JqA5xye2X/u/KNlxxZlktJnsXzYCz3o0fdejeYjyo8k9zji/u3qAZwHJXeo4JoM3DMLGZ8
# DATA +17uHbflG/2Y8igyj9/Cdry9mp3KR3KYzEqk+M5CMvzsypEzrSAmU0BzpMMdonaHqNcdoi4c83HHqd1x6osep95CfHtdx6ylFzAO
# DATA Bl+7rLKaY9bPkMjjJlQXBup4trIMfPX2jvYVpa3udlMOYGQE8OqpbGxS3zPNgrwWwyRiArqmkm3g2L8sOmGLBa9FVWqbiW/Fn4KK
# DATA 2bg1NMP/z97b9jhyXPmefq1PkTMDo6ssks0kmXxQq1q31dbTjCT37W5be9fSCkkyWUw1yaSYZFWXZQGydefODMZYA7sDLHBxdweL
# DATA XWDf7AuNPbqWZUvzYr9A1VeYT7Lnf05EZCSfiqzn7g7Z3U0mMyPjOU6ciPj/cKha8v+U6OrnTXzNBRNhv74swk0rwpXN48uDKiht
# DATA HA+OJl05JZLqoUy3V33PcSAWYuhbMWzaEcxHbyXv4b5qUZERDXp2cQ/32crjYYwBXpic6APJ7/Sgsok+hI/hpzzQoe2lZJaMC+zT
# DATA pFY6gNd/cORBSROVLAYvT4wi8dYLnUtqHZ8bp2aoQuxSEBQgzJy+DrCTwOhRIenj4Myf4JocpVOsu/OUiiWYhmwRWyIAOA3OCoy8
# DATA jNrFSTJP1m7u2GIAMNnQ+6XJMNId0bs0eznADKnPAAxu3x3sDlYJQrSzvuZ0QMPzc7DYQWKdJbveknV263Nut24Lhb12eSBeMLcW
# DATA gheNvkFOEpCpPymLbiv+QZuPkcIUWctQvXZVoWdEgeMysKkLCkgXTU5doia1HJ66mRLiXP1DVts0BRaRfn2CtKphnVXbMwVp3tOj
# DATA J0KzVOBUmp/KtliEeVb3KCfpEnrYKDEbKvsMFYw+pJEylBCY1KS8gaLQyW/yDcYomZfg5jg/ZLFXiXJEWaxj/I6ZqMU8B6Soip7R
# DATA NJ4UWJmdY6NV2XMWmla8t/EBbJAiKLICcARjTbQfYGFufawfAbqiYs3blKKujvgbWuKqS7NbxIaSwLlX4ClfwTvCZllRdUKPMU32
# DATA I6hYlTzLqE5YWXToMahAUV9WRVe/cDHGL5CAjd0nOUvTWZrLLM3cOOU8ps5jepqBev3ClBKDVCkrTpJkyCp13CAyecrBQJrKUpHE
# DATA kqrnBXFWFGQwgu4cmhHWp5kKxp4VT1bvVLviZcTtKGBvspWg1B2lTarlRg4TPd+YsZtwAYcDbGAQgWwHBdsECiYWl21arbrT+LmZ
# DATA 7qK/rL5fq3RyrqrPq+/WMp558+PmY8Sy/NuS4+K/4tdXo1x0YQjK5SejiDqTMbsWiziyqC1DrG/4gbdvr2RUamW6oNyIH0SKQEZT
# DATA EGyVGxwVyG7H3t821Ysevk4xXiJk7CFJseYhpzpS7iFgbB2GaV+0VLWFTpcGg/QiODhXkn+PDxPOvy6NU+N87lXL+dyrNa3ce8QL
# DATA NUg297Uqk6BYCqDzlOUoRRpT7hK/8CACvgibdT11CFeESi8gt3JtcPsMC1ZnmNWgJc/eoj6VYvfmhKeyY5nAZPlWmat11UZg5dsU
# DATA phQvk7HhFI9mUww5EC0d5CdWPGIwrIdqHs2uFAXPTMIOsKNxcAPyrr5F3t1HFZiIrES2PpjLvrlqV62U57KvwFNpNlH3pShSmqeK
# DATA UiqIfdIasR+9OwkPsZVXLw2w3my2NHCePLP78C2z7L3V+ZWNBgrhlzwJtXWtM+lN5lQINwLoPqEXHpDNYcx0snCfUMMbKLRTl1WH
# DATA h0mXSX5eH+vA3kMRCmamFa6Y5ROzKpPSQE+5zpq8aNEXkW32YLZ1TauszrhsYJSMM46BvIGm8/ARriqvy8jzm1TDujqvQq9a5z1D
# DATA VFGxLZBdCDRdUo4Ysd0YI891LfH2Z7HiezE3Vnlv2GzkLec3FeH1vDgkMoxXL55CYtbmeP3fx9+c/Pr4u+Ovwdj6xjv+1+PfHX9z
# DATA /N+Pv2b01teLwK7/nX76l+Pvwdg6+Xvc4gmS6/jfjv9EP3178quTfywgHAqTwvqOfvujd/J3+KlId3xDv/+a3/TN8Xf05q9PvmA8
# DATA GJBdigD2a/r6RwqQfnLMrmfBpZJB/dBlDm0ekPQhaQwfKDVJjQuczDpTVr+XDoUyLJoKfPEA0794KC5IabdwofZw+hwcACiU8FPg
# DATA MPJGVN7u2VEa+Uk4WIvxegMr493wyMTUcbxsX4vqIK4a5LWkVC6P5KVqYbZk9EhVy0FM8Zwczd8vtVHf/E6ukl4kzAsuQxUT0cKX
# DATA nfmRjpcDem1WdBfO9HoUZaCDjAUxASRVd1mGysEl56XobbAXSGSEGapgThHD83OEryXv7birZ8fUu8n0WpxTKqULZK/TK+Nqe2ax
# DATA lV0X2uv0VDi0lzMHLt4c0LSvs1kBL8Rqy1VZAJdhAGw0/m85/F/N6C8VcyEXLOjXDWtUl8EBW0g+oKZYG0qZ874+ZQWugVC94iTM
# DATA p/OdqdoawVsgWCQkDifmTTooTrksOKE4letgIzLYY/b1wh+EDTgpXG/RJBwUlCVHA1rcnaH4oi4XI4y1CdUQXkPuZpgnjrA2BcyO
# DATA EZgHFKi4POCcojYO10w8KlIWM4jdI+tiGo8i7aji5TOEjmVomC0FsVnoxWKHGBCUo4Q5SpijhF0eJWzDIWejOdCmpvPVTgPOMgu4
# DATA iEmAI4U5UpgjhTlSmCOFOVKYI4U5UpgjhTlSmCOFOVKYI4U5UpgjhTlSmCOFOVKYI4U5UpgjhTlSmCOFOVKYI4U5UpgjhTlS2I0h
# DATA hdXa1S7/fCZSWKMX9NrPEClsYel5I1SYnS9+4FX9Zj+ot+ZoU3XqHZvRMtpUtSk5xGUkZVBjRUohZfl+Tqlnvuwqvl149Vz+m3fm
# DATA Qg9a/iWG3qpngddaucAlVVngfrVuQ8Bygbd6zXa7Nx94PWhdeOg50FtNWGwCKfPrGegtaOYCiIIwbFYXmgU97vl+86AWDCpNz2+c
# DATA QiBbXScaZwCQcWPTADJptzkAWRC26hsAyHJXACALup1eOQOQ1TtB1CwbAFmn16l0IwtAFtQ6rdalA8h0A10Lnyr5gaaQ5e43o6Ne
# DATA IAg2oY3lg9C8sawf1zm14Mi0Hm1jUWbJM5suC5TqygKp2I6HSmnJmrDPBlHuzTmPglgGeI7nL8ab5AdkJ8CkWuKRrBiPpGTK/DLL
# DATA koW+YOEFlTt6rkW9t5/ZJXPRb7I9t4yL1mq18jQ0rDKvppTlyq0wVxZrrJ38jXO+B+M+dBgyhyFzGDKHIXMYMochcxgyhyFzGDKH
# DATA IXMYMoche8EwZKgLFEp3EBUiXibq7pUL7HTnT2Myu6N07+cfFeBQPYj22IItoKN9gJ/2UCXvmArNp8tgHU12dj+Lezvy0O5nOmhq
# DATA oTBBwlEnKo3IQt0tqlfdsYO/w6rO+uDGjkRv9w66gg9vPc6OsXUFJ/a5NcfBPkL9filFHPtY816kn56ipLKSB02MJzuqt4I+saSf
# DATA EjDqvrw3Vrv30x/BsLtD6UPgr9Jvu5/x03vjO3wmg+JEP/4FX6N4LE1NLsEm6++YDL8jtQ4Tem70WQ2jPH9T6TtT3isknD75Y5Sf
# DATA vcc4JJU/fzmh6DPBg/IjTiT7xJa/8/nq1zHprRPFg50dSmoRad69zaYtIG8qSygmlGRTL6ghcepL7Mbd/SyrMNZlibt9H2WczcXL
# DATA apCKJXJVckiNBbufZRmGokNxxpSN8auKnMeSbkhn/PLL+ubSeEamyWcq5q/InThlR/cVOCI0sf4Ap+7+/Yt/Umcagc2LX/Z3qYuh
# DATA SCwEX/R314SN45F22A9xXJKXPxZD/zyrC5+rOsKTSd0mF6uyeuBOrvbfkXq2hxmsrnrWDYVKUM63qMlsJFLCQujj6sCtjC68ts7A
# DATA zdq8emqCM6SnPcXla3cXVs3PcmCun1nXJB5CZTVrDypRiIpOkpkDLokWn0GJBzQfMn2qroHmMRkrdnORpmAP4xFNF5cFipU0eiia
# DATA yyTHjHE6E2fUmXD6Es+/vsS2JJmboDvBKys5f/16nMx7OAQPIgfEV/XB6XAfr5omw2RCM7O1TJmbKFrx7BzhvgzSzKLGxkWjZpaJ
# DATA mJyRNePlloikSvMK212/rKWBBbNp5MToZeoWCHhKPclEPmyh9ydklRXE9SRa9oi8sbxlNS8ZYxYJuJ6wHvqzyZSlvmL13jGN/CPR
# DATA T0iU1IcRsV8j9HGa8uhzdEQ/13CcCeVMqA1NqLn+1Yl2OdEua/hdaXzdBDGv12cxmFp52Soj5fWW6ELZTQkjzzhK0NAO+0luhBKE
# DATA gB7ASt49iNig6FhTJ5S5sIKPRU+oOYaDuAfFG4huw/kgElKjKOpqzNi2/BQTUQV8UHLakFYvLFHScvCUTeApw0SKjvXu1ed1QJQJ
# DATA u9FEAl8+r74bu32Em32fP62+U5s7ii/En58FdIqde1uq5DdhOK7Wyc/KIseyYK+eFsfnWVE2smH8miSz/X7WGD5h2DtLeGhc0mxE
# DATA xiNrUWUbptGeD5KYta06bB56+gQ9rMYZi82NWb4XxibFYT+aXgRl4Bz5F2yXfz+O0iceO9sttAC0cRXcyaSXJePEFZ4yz9A2HQ7D
# DATA wRPKKy0fyOHhttkAmG5GNXrRiMuAxdtwCsLrziZaXJcGqYthWmTNcFs4Q2V9vmWtWvLtdRrjZd8fM3Vmsal9yraiOhdFK4UMsXo0
# DATA AstC8pKl6WQxIVX0riidlry/YSBG1OmP4k9nkVFQpEpKEzqwEqZ9TDv6IddE5OtUVdwLyM2sm9o2L0+pg7rXk5z8gOoOqyBqqWaD
# DATA ITWZRGnkKsQWqkKNGiQ8WbidJ5CCnDNlVe6FLLuokH+DSE0yOduVhpwR9e7lh+HrasH17Vrw6+GA7Qg1VYhsFg2MA86QdDbGBIwS
# DATA GE7aR2pu0BGdRdnpXPJ4pQa5y3LkE8V2o1zrRRFEFDHVIosiSsdRJ2YirKhfTo5Yz9BMwkfR4UXkoD32bVsBy+uzMBtKFWwFlWti
# DATA LmoKLk27hty1obNXpB4zDeuEoPJQRh2SgQ1THTsovD5ZhKhfyDJWAWXhQ6rU0IE8wFYxtcfmxkJVniPXRhaE82s4v8aGfo18TXNu
# DATA DefWOOOa0EoXyKVplKsqm6O/whSnam68G9fOyljn3WAm40qOPW/05mUO7P5WJxf1NTPp5V0N9shpruhZL+dSdj4SO0PoW9LriWkQ
# DATA dsUuyDkkeFcL/cw2kul1dtT2lF3lF9EtfMQb+vEKiZR62vSM+ruZ51fl+CaGgQkZ92S88Jk7XByGT+WOspyTi8Z8NG+174Q3yXBK
# DATA rDLdOKrqaRNV/d1EtXJqVP3mxlGVbT+ILH86LW769ix25oqJX21Z9HwrepU1sVOrgsafJecCePoH3t5t3qc4JBNbbmTzYzK8+6pI
# DATA K2RZiGMhdh3MLuXq3JgG96kcx70tQWQV2fhmrPZhLq1w4IhJRJPBrmVq5xT+/xPZph09QaWJeQ+jpAHpyJThMKThHbCdMT1KBhpm
# DATA YIoKlM1iNZBS0QnVZEsoqWbvr4W0xJCcDIoMs+QdW/SWLniYidBE4UUpeN34F7+IMaSwe2U0SyHInx6R7ZsM08yLasesHw3Gpywc
# DATA z5Vqtnhs+1WzZWDJf9mzRY8/wIesxM8UmGzlkkYZTa3qIzYsl9iLYZVbrMPZhGxiMuls2uF/Y3jh16AN5hmEJ7/B34u0w/96/BXz
# DATA CP90/P3x772T/3zy5fF3x9+e/Bd68nv6pLiFzDgEsVAC55A9BiJ+BYziyRd0w+9O/oEe+ha3fX/8rxSOfvL3x98Dl/gNYxApSMc8
# DATA fBZmGKZ6ZRMLrvAgniBH6ZmC8ldyh6ORGCycZOjOEmGyiB5QKQqNAIaVIXhQT6qNnnEcdWg2vg5u+FBvY6ABgNFqDm1oTSZ0gV01
# DATA 3HChVC4PbajqiL4NnA1N3OFfFu7H9hWrw32U9NSelgtHG3IEcmDDOOXK7rCGmxXbhWMN33g6HqCXCbUzZJh0Z4MQ5PVkypo9Je8D
# DATA 9P3cd2X7vHjxCxvj6Vmz/4niMBtyT5nKNii4UJJpqNeywpGgYxaAhqdXwdVWy3zLui6c4elpcDhDN9KfY6TX3MKzDPAvhqfwygb3
# DATA ix/bNxratxzZr2Zgl2o5lwcWs/C6Ws5lwAnnUokVAJCAFOcv7liJ1ecc5xMUiktTQeVAW9ObqFMUD2++lm3FWqIbVtKIvaLz+bYh
# DATA kdB4WbPYpdOkwyuOPB5rVBzz47iWdGmuPUpN9KPZJPHCIePfeMiPyGyIOzGWxnM2Qc4CiJ7iYDEC70bwRqkd1WqtkKwHKs73ojBF
# DATA hNi260zhihEjkb06QqmTtXVV1O3ZkdQvRyt0tEJHK7wsWuGGQ81GU5tNLeOrtPHPYuJfhIXvWIWOVehYhY5V6FiFjlXoWIWOVehY
# DATA hY5V6FiFjlXoWIWOVehYhY5V6FiFjlXoWIWOVehYhY5V6FiFjlXoWIWOVehYhY5VeGNYhYFfqwWdM7IKo27PjxrPEKtwbuF5a1Jh
# DATA 4HtVv3xQbLU+9RvFasNrBPR3vxpUPq21vIpXr3jVxkGrlculjt+udnrzGDsKq74UY1dbIBvKST8B+LXyAL+g6s8R/GrNrKzl2FpG
# DATA 8IuaUdhZBCdafMBmkAu+Um3lg29VV4ZukpkLvVYO1oQenCl0u0SavlerNQ5qrSF1rcVa66DW2jin/UUYYcP3Ar/RrwfBXCidoNNu
# DATA d5aiKLfHDkq70dhBaYIWdrDeDZqN7qnYwbDX7tVz2MEu/d2tWNjBbj1oBAY72O50au2ahR2sBLVm9dKxg2abGoT/9zear6/h9ol9
# DATA 6y3YRdocn3ubGSjV1OutiLqbOCxI/JYCDAO1EldZoPVhYXHhBXNud9to1AWSn3eTuef5sAO8uvyxw2TrdOMcCrTphEwRIzcf1N1w
# DATA 3lCxsIH5yNqbC/SIrpa9ysu8vbKYkk9aBb5P/kv9sWfc64mDc9lamM+TNWbL2iSzPeGAgw446ICDDjjogIMOOOiAgw446ICDDjjo
# DATA gIMOOPiCAQdtvpskW7wYQkrjo+KI/u6PmuWXK+UCzSzVT4dchLsyZdOYrzfkkAwfdEMje5l/BZeuM0TAkff//W9eq4xv3Sgalz6k
# DATA /0agrVG4d/fKr3146wPWUudzdLxQg0DoRwmixFMeirCEZQ7fIC5e+wj3Mh0vbKcIcdc8hU/8rnfso2ySOi9Kp/AjR694//7r/xeR
# DATA WUj7TrVSflmusrgnugYEqVFmDiHmznafdrbbnel+3s90b0sKuwlnvedcbOsxYe+iaZgnSt57qPa2tstSONi1ng5/do5GXgYFbP4w
# DATA +0UzwBYlAc5KAMv7a/VZ/XeZ2iUVQV7Ti4yuzY/hegy9bkI/pId8RvsBnJCoWiwF1A/jScl7FE/Z/aQF36UCinD5bCzHk1Xh5o7v
# DATA h5mU0RiijUmPzyJnojlzCjcL5fwkgqkcGrkd2ERXr3RzTadgrRbkjCFnDM0bQws9qhO9caI3p5lRN0MM54HUVyZadBODv/gkaRtF
# DATA nIdGu4GaYbw/UuQvpaGm8JETGhY6ELfo4WZRkkhD4FfhHtV4HN6Qz/IdokMDN+TA1m5ZopmyMfjrMVRn4B/LlGxsHgz7LkS1w+G+
# DATA NsN9UVKgT6KSPuVWsxr2xW5HkYXmj6vv5e253LM85k/PArzLyostuSuP1vCTdK4KceU+WgWVrthWAlx5fJiIWFMyg2BMCDkWgawM
# DATA 0VK0RCJqeMheKJFlEvOQxrUDeJF/AXmWyTCvXiQqRWT7Jdl4F0IQhmpHKBr1PTaU9ZlTaTRqdrBc2HlRANosvIlNkiXQ5JiWcsDY
# DATA gAVlzhh6wBKEPh//6swl93DjknsoB8zFStdF9y5sEXSEIbMBqDj2lfp3yqSvaMzqOIollEeHofhY0kfUvqkIZJJ6T/MZ4TFU+6K4
# DATA Nx1EUwUWmKi4pONkev4iy6Xs6sos6022LLOfrKOVqX5JyuwnECBCPrYTipANiGJpIr2OogXN9oWRRblLnTguJj2yRgxPqxcdiuaU
# DATA HtymIgmPO2Vxh0v6kOlvzFwxjY5Lvz1Lj85fWvk0PQPF9f7GxfV+CHA7L2ZQX5/xqNK+aOmbxkC93j784U+iI7H22yEUtLx+MpSG
# DATA hcnBiENjjbqRRwU1AS0MqBzwqtgB34ufCj6OoQlZYc4Lv52/0PIpu7JCy0bhLcvs8eoy0+O56hVFORDXsvISfwT24WMYoCaUCitw
# DATA II4YlkfuqHGCvXHePS7fHuO7qBOCCBnGPbE8cWzKG8/48ByLJ4yAdrmAfi+L+80vkcqmJfJ+pJTrMHxM1U+KcCnngyI9wEhzEmtD
# DATA hPoSj493oQUciSChgAFVq+H+jWfWCABmNw9lcaqNFJSu6N9dQJtZTMiZiulqCXPnwpi8CH42KwjnaHOOtnlHm12lnI/N+djOuNi4
# DATA 0id3SYLTMiWXmR5GQFRu2JjGxXaNUINLIs/lPFl67wnsfd5kjeWnJu+b4Zmw+v0U0FkWiumurEsZNe401Fl9Qw7bofaWGXAXzwvU
# DATA rr2dzvBUwJ0EkAHu1HcLcLcUG+fLZQ2OK28MuZPdPHAX4oMwxoSCDJVizqs5B6J6IPMe6hAWfHaNMmO/sK3dO8RCJu8vapRXe/l8
# DATA nx95HD1FT9S1nqJf1jxW48fepruP7Gdq5TVuwpWIOm2aYjctWWrTZxdSZ7vuDvsUivcJWZ6j6KhkSz4rXWfpBOAQOkw8n1taOFGw
# DATA OL1hbUzTJGW6Y9WZOguKE6ZXPHBT0MYdLw4N7lvEY6/c/Vpdm1+stp15DLikAqtWylzvrBZOfdRMwy/VntxOvqZCb1rJsFMoWoW9
# DATA QBb+U+n6RhTHgUwVWTV7PJsA9C4L20nK+qmWQPYGELnnxHjOEHLUi0SdSdibWgi59/S14snfHn9/8quTXwMid/z7RXTcPy/Fv9GX
# DATA r+mpL0++OPkVLnv0z9d08Xf891cAx9GVb4+/Ovk7g4T75vhrpZAOha8xtFNpyHaYuBtv6rNlHnqmznh/HR6E3hvdWM5iiei92lfC
# DATA s9/eJI5GXepA+NthMhl0jfUPz/dsLL5TuBLEdTY4YrpuApe2UETZaZAtUKieB09FT6mhddci5F6HgAZrTXj8t/AkHEcumxGYTuGq
# DATA OXLLi+byYHJ9ig6TCzI4NddXff00mNz9UCTBLwMox5uvyHakf2lMENcVRnM0GAeU26zoLhwoJ3kWspkzQucm8yozndKGjZpMDaWD
# DATA IstFVxRe4KPhDf0uW9v7s5AaxTSivu3HcfqkAOuHnr7/4KdeOo4UKQPH3yltShVmxjYQXIvTDWhzy+voahNnaRu8Kdi55Ylx6Dln
# DATA PVyS9aCxdGc2Gl4IF+LVGQyXZC9sZC5saS1cnbEglXRZZhhD4WY2tMug2FnZANAcFom70RgcKjJlzEBtcohn8yuypZMMhzN011jA
# DATA ewcziA47LFhSJKV86UT2iD+J2EEh3j9kWKo229NIT0XG13vxhE/RpunGhDuAtFLlm9UwMcqQA7IIJ+LnUL/2aK4c8wEH3hH0XvIJ
# DATA jWgeJ69DGZj0piXvoY63HFBQsLB5J/CC3SJnBTSCzGhaMMkM+QFdHEgH9ymT4454jzntI3HX8F7OaMQcHZyQR+sCiExVCcpVx7xz
# DATA zDvHvLtE5t2Go9eZDnatM8uvfKZxER7Vs84zHADPAfAcAM8B8BwAzwHwHADPAfAcAM8B8BwAzwHwHADPAfAcAM8B8BwAzwHwHADP
# DATA AfAcAM8B8BwAzwHwHADPAfAcAM8B8G4MAK/iV7vVytkBeNVnCoC3bAV6IwqexYurZDg6OY2W5XtjTqE0aOayqxa0GkE0R1arVKgA
# DATA amvIatarW2d+dbPSrtSrZ391pX7mV1ebjXate/ZXV6tnfnW90qrWGmd/da18bWVda1xbWQe1ayvrun9tZZ1r163mVWZ4rl1v9+rz
# DATA ZniuXW/36vNmeK5db/fqczeu8rWVda5dX21Z59r11ZZ1rl1fbVnb7boS1K8yw+12veWrz5vhdrve8tXnzXC7XW/56nM3rvK1lbXd
# DATA rq+4rO12fcVlbbfrKy5ru11X/dqVmgqtM7/6vBlut+stX33eDLfb9ZavPnfjKl9bWdvt+orL2m7XV1zWdru+krK2XQ+VsldtVPpB
# DATA vXzQCN6mr3mnQ6NdD2qdpY/Vag1+rFpffKwGR0djG3NMTUAsuLxfzwXpN6vVymJMgnLgVYKgXykPq4FX7lfKc7nRDqKg3ViKZG+e
# DATA iaZezWjq4s+xaOrNchgF9TxN3W9V/UqQo6nP8dVBU29HrU4vo6kHlXq91jY09bDV7oXljKZe84NOpXzpNHV2BhfbvEnfeDplsV1j
# DATA 0TNva1Mc1vYz80B0sxS3bNlNb9Ro8AZNbM9kJvribsc6/KzyGj4Ittm2jLq1LWMl0N0KdT1rXYpLOS0Ds+yiawQfS+iH3eTwlRb9
# DATA iD9lT5Xi5yV61RAusBVLsJWF4NbnYRagp7aa6v1rsmxlfh0v2X2g1np1DTPLAGovaObpLsydKMgvb5dXw9btklrjDl9W19jJzX51
# DATA B1V3UHUHVXdQdQdVd1B1B1V3UHUHVXdQdQdVd1D1FwyqnlmMSrthZ9fYd5Rq76Fof2TCH3eEWMVdNtvKgyPGlYuoSHGYdKM9QVfQ
# DATA Rdlmi0adXRORiSJskL1KENQDvopZnsimpXuajc5TY4U4V7+hUWpAOiIGF8QUwmx7TQk8HirYSPZLXV6QTLsImQsTX1DNuW2UUhqq
# DATA o51yoV7bhXGEgyo7t3/+ofrvlb2/+gv8O+FgPrq9X6BytTjtXLbeIpweqgJ7nx2Eo3gwCF+pFMaDGU3701eqBUjGvRJ8/nOOCk9j
# DATA TVw+0nj6R7P9/SiVcZEFyLyH9957xWDjO1E82MEbXp7Pnh+V/CbT5N+KXxdo/ess/5Pp8M6FIgGIAA5N8hGE5sePY4HK+6WKDhKd
# DATA s2KJYFQQwQto6onQIb9Q1Rlo4k0hzzclc1nXIFESgmSLAtJzJmQasnT1tXXmFGdw3FthyX5mJhqQSJuTp6Wns0q+ewcjCxxXcxo5
# DATA EPtQCYCSiy15wzGWgeAvC3mBDqdT53TqttGpmxNzcYp1TrFuiebPapbFTVGy88YTtFPW0MrHyUjZ3ctLuu3PII0LYaZV2m0KbDEC
# DATA bzbuxCpozO9YjVWLVTGNdl6SLo/WWpCjM/f1K3cfYGiirkVHXLzhWm7qZzJuK8W0jHwFGzhhQj0wgEDdYBmnyCr6Uxaol+BSaPl6
# DATA Mubrqe4diMVCa0qpzQGx5VlPMs4TylYU5wja+JSUGMa15hDykb+kx9GJngKiJrJe6KnMwzRSrVLq43T/WNlFLLeXKd2qoVGn/5Ex
# DATA pDxtSEGxDngfUSqm+bBQT1QOxaxjUfJ+hpFz4ZFOfwbdYq0/psyVkseThtxAK3hgAaCKp7aQowpnFgUZl1Dok54bfSxjVmJEmEHF
# DATA 9CpzliBdlyP3VBcvOaJ6dW4sJjemyVixDbiuJBNWk4P6WTobY4TGlmPoOVNd60Rdq/+fhk8ErgCrkO0ZTL7GR6pQ9eASHoZHmUUl
# DATA A5DEHr5q73HEjkwdNwa7hpYpxiBie8jhuhVP1yWb34+3fZJQprUxGIZc52jeoBP+LjwonmXba1VApkHl9QKFhsqiXRQlLGyNueRY
# DATA Si7sUhceG7KNEpTTCRAZOg1/0hOMTFBOs24Y0BlmrcyYaky106acygbqcwbJEXt95yFrogz2/AucZaOOM1CdgbqNgerM0RfHHF1p
# DATA Zt5wYWV7gX8RYTbI2anSYujvaZ8HJNgqykLNHmG9HoXCuqnyy8+WmuhpQAdrK4fg5niLzN1XqYOeb6n6OFpuk1ezPLfJSx01Cwf8
# DATA bVl7WTwmJq2/k8AtJW88GnV0dJT60t2fLJwyYw8+2TwrhLytZ/kLp2sOAqY30mit7NeVzdjXytOcP9oYY4NtuXizssq0PDDzOmZj
# DATA y5Y0DE4a7GGP6umCwXzlDcy8OWo5+ObwFfN14fVZjJq/qLctlWKB2HUq4WOkXlygiEwiMl3CNlndCvAx195x+lWagiYA96t3Hw0F
# DATA +E25aWjI3NxYyzdUROSD/KyFZcBBfR9HyXhALfQDXvdAXmTzD1YzU8RFkUnO6YTnDcdpiIqrQW/GWpxHSnOUVenp6KrJnzH2MXvQ
# DATA 5amYaTLDwE4ImXEylgSzFNVVqdJeE7EHEzIiO9P1EbvP6w1eCov/SEdPXZSZNFvgXoiqxHmEnDycsGp2cjiiKRv9FA8hh64r69LY
# DATA 3JfJ3mJsXkCRYsdNdlb8Wa34+Srn/MzOz3xuA37ldOHy/MyGJz7P4zBYtRuJ+boK/rJe+aUf3ng6ln07vApOpkyUzFLtaz2FZ5wF
# DATA Y/o965IB+DZPAzD7GwONjdH/AXeDiFgeYKxvyBjLZpowzxVWq+z4TTnuVzOI1Tq8TPP44+p7UepstrHffg2jeDFlvJZuUodvjJhQ
# DATA hvnOW/HrpyKmrWDyeaAvmnjWTiuWYAvONK/6K+gfRVUuYE8ItVfKhPWRNo9b2Gl9JeNNnxbd6qax5Y0cWQc2pI6B+o65OGJ3jo0a
# DATA n3bznHH5bmJ3z0vJYtLLNHZUN2BSv6FRydxBTCJes9Ce6WcXUG3WCqQDHoSzEc2HsCCQTvOMapP+LuA0bHbxGoFFGULPPgGZGQhp
# DATA 6WVK3j1cPojJ3rEXydgSip521GqGJ+sR6qhDT1EzscEjFIDNUYoNazzr4BmbGFG8VqEMpUkYK3oTWNLhWHrqufLMHCiqd8w2keQy
# DATA 1nKPGCTPIhc5K3bJozkc0xIOE6+wzYOYmGnVTSLBR6mZnwdO1CEqGWUGI0M7U4X3MaPQ6Zzs523WZAGzZ2ncgZcnTixk9vF/O/ny
# DATA +A8n/wiq9fGfTn5z/N3xVye/9cDOph/+9fibk98u0rP/6fj74z/TfX9//N3Jb+nu4z/Qw/9G9/7q5DcFjz59T0/+/vj7k1+Doo2g
# DATA haT9K/r7m+NvmKP9BT3yL3QLSNp/9Ogu8Lp/Q8F+Q8F+haePf0fR+iM/SUH8jv7+Dljuky8cXfvmTwipE0uGURFkOUFkae4U91Ud
# DATA aqYA4Q14GZhXyx+oESLUNm1BkGDsnCIzbjyIFC9M0a6o95toqD2zwTKjdS1F+yEeoj4ocujs3Hwv6x6uGp5tlcjlEbNVrUqtmR5f
# DATA 4IqZzt/djsKsu36dvnBlbEc01l8kKpvCZXZ1rEcytbViYVL3grKyNyi0Cydl3+8n0KkPATGnMXWk7VfKYHY7KaIk9yZUbgt7wMXn
# DATA SxYLdVIH0eAO4trnbVJk36W2lypMpTfUm1O2qX+rLZisNV0X+/rUyDvstRvWzzmsa7z1dqP5i+G5vcKR/CIH8o3G8a2G8SsZxaUm
# DATA mqRnu32vtalcBqDapFG2h65KHnfeyuPD5VyQnZSUhn2WyginfUlDDxsh+7JkK6vPND0PhUw76R9N+8OswKy9kKHODYUsxlC8CZH6
# DATA /cQz0RXwrmYuc2xGiSetZjmct+Td4x9ZoDsVMjErOssSlupVEVA6TcZkbfUVBXcatpFhcsBOrIcsVQaQTfnViVPRp9BZ2oEzwvGl
# DATA HV/a8aUvkS+90ZCy0XxlQ8P3amz3s5juF2C5O5C0A0k7kLQDSTuQtANJO5C0A0k7kLQDSTuQtANJO5C0A0k7kLQDSTuQtANJO5C0
# DATA A0k7kLQDSTuQtANJO5C0A0k7kLQDSd8YkHStUg2D4Iwg6V61V+4FzxBI2qw4b0SPtvMDLtYg6NfLlYNqtfw2ff/FfD5GQWsJ3qrp
# DATA +c1aP6jVD5rAWzXzj3X8bqPrzz829GuBV6FHq+Wi3/AqVfrgVZvFWs2r0v/pt0ax6dWqHuBZfrHa5GsV3B541ZZX9XE3Lpe9lldr
# DATA Fiu+/VbeCZlnW1W7QVgvL2NbLakbAeLTOPAr84C2dr3ttzvLQqktwPhsSlo1jwyWcC2AVz2rvtU8yTwKg0Z7IYaVSv38Maz41SyG
# DATA QfWCY9hqXUAMm/Usho36xcaw2qicP4ZVbhKXVMo1aiTnjmGtWrm8Ug785vljGJSDyyvloOVfQAwbzQsu5W1AejIIaZCejGcWSK9V
# DATA C/xqKw/Sm8fm8ZVwHqTX67aiIAPp1cMgajQNSK/TaHdpjm5Aei2yjqvNSwfp8fbP4jrrvlSd49N9bj20yKLLuYT8Zn7WozOBbSy4
# DATA bCnvselxp1jpRvu7uZDnCH1vRTSux2FB4j7v/K6y61uWvBnON79+r0Lmydqma2olbb6zP7dqJR3BeHrjUc5yN44FHDHQvnBsDCtu
# DATA uQRUW+aAZj+cFZ7ygi3i+VRtypcGCsPySjSwvLJ8O9TCK0qINdms1iyfTFTdGOwSJqs46LRWQ/eyEi7YZbJmFrFY21RyrWqknN3r
# DATA C4enAqj1K6dRWUFtNx91EEAHAXQQQAcBdBBABwF0EEAHAXQQQAcBdBBABwF8wSCAqAtqorjH1mkhxKHPAiR8JwWWYSvfkfzg02F7
# DATA Ulvi7v+0hx+LqC13OBARj9hTw5v6SnH7eblQKdQKdeoj4958D6lu293Vj5u77/DrTEXcGRVi8N9GutvbU09Yvd7undHaXAJATo9Y
# DATA WfzUe2SUfLp396l+g/RkdEXZuU9Vd0b/gV5nzzHGODq2s/tZLifv8CFgbStyhu7OpWq0d5cSxMcvYYzyvB3Nj8/BIQklOfmpMH8U
# DATA NPdKCoK3y+Zcfhr64S113g8dRVYr92jUZQlZOWVM9VEYeA/l0DGSMKYOljF3JmFTtniB3PsL9fZdsfyXl80pKZkm+/uDXEoKMbVz
# DATA 1CJJEgf6c3z/yBSBAiome1wrte2fdqDziOTuFvZzP71Fkwiq2AkNWRFlzKhzJIXGr6G3lV/zm+VXqtXynf3SPt0LY/FnuOEeG/U7
# DATA OLVQUAHKNnRc3tV3R0/HyQiCbeHgYTgcP07yz5b9xWdfLpXriBAlZERFtLOPwPQXuRtKevGIVzZxJ3ugduRTMt5ZFmKDikkK8IFk
# DATA JgsmAu64gw8v+8xsTHpek4uUE69/+WHzDtfFPWsig5IuVMtYgRMAJNwoCde1z9WchJXxNYJRV4fPsrp/R1WNz3Ub4CnwFNuNuAjv
# DATA 3d87jEc0sSrxqXKul0+nv/ylungYtZ/EU/sn6S3u7077NE57b0wmXLvlSLo1TiN9nEVSD375S8wH792nCIWHYUyzP84+9NNDjJNL
# DATA KvOWrSgZW41I+kdpKHc+59m+nSdSRhLnvHmxeHxdRI9EgQfSh3KKux15EU3TdNukfsdMZZd0dXw+Lh7QtC7X6aHIzGMy5O1asaRA
# DATA VSksCRJr/PSICcp6jrP2NWn1Eoz41MyhWqdl47RslmnZ5A9aO1EbJ2qzqajNSgHyyxK7eQPrLjy6Qm1iFNmyLVr45voE1K5CZVxM
# DATA Abr8GB+8HRRHensYj2bT6DQda/2s6ZzMBSO5rFTD5yWhZW+I0oSurJOw1sd8Kdp8XBeK8Ufosji/ExbOoNLhBbS+rDRxcVIAcn8+
# DATA Y8x6kpUT5kc2S3nJWvKGp0BlvjOfEdqDk2WFuTVLOj/oz6lbr3+Xv/m7/Hw248HKVu+qbP6uSu5d/GB1q3dVN39XNfcufrC21btq
# DATA m7+rtiC1fjfY6l3B5u8Kcu/iB+tbvau++bvquXfxg42t3tXY/F2NBf33u03zLq2vYtrwSnV1e/r6HIip66FCkC5aicgabajveyJo
# DATA JRydoamcdGAyQmL2AGwyT9KHkFqa5Lo8CcEveNWCF/Bw1ABFKxqxkKqHHQQctACFh4YEZkWMBqrl/lMP/SvDDCzZL+Ntz1SlaJjC
# DATA vEErgmEQRJhiNW6vB7aBlPmzLybkoK1u6rR+6uRmSs/nTGlbEOu1y4Ly5q5sn9dlIDwt+c0L5nba4qVLYZ0rcbKsIcgnD01LFS4K
# DATA ZMbXYGVvgDjqMyIWuKG8uZftHNTGlXgt9XxZTuxQ7tBkGiqaUEkyhtY9pdAaTljkCo5RMobwNJlVZF8x/5TXXkSsdSzTeN7aBR1G
# DATA zNN5V1MBD6iCypQbeUJPhRQP6B0H2IkoVKB9sMlYfpJezowc6PJpMfTtcxFmH2tGzmnHXqVk+vVYSrlq6YwlZywtM5ZyXZVzM7/w
# DATA buaVRtb1a6rrmk/VOWRZ6SN4AEZ0H29GyjTWxxM0TcgAzzWy/RnNj9nVPImUBvaCvDc1F6MAbimDJ2qKz3VozrGcsxoWRdTNfTSu
# DATA 6mbMIxKVrtFXxrCZ9HpeeJDEXV79HCVxyi7xidbUlu4gA49nCdOKbiXvEQ3RXo9CExH1lNdJ5SgxBt+BxCXl/YsI5MhogVPPMmun
# DATA 1OhnUzHcWEYOzO+uJsIhxiXvPaWz7Q3jziQZ99kBo/BxUdhhtzyepxyAbjW6r+We+MzdE7KtMVJq8DpTHkVTMSPSTPp5kGAjyxQ0
# DATA X9mANw4Zamh1exqgV/LuITMp6Hg8VuBtBMEuuTseFrZxldHbodxll7mHMxLoi0fIHY1+l3RzqrxDehuvjK9J3vsh7BrhFu8nRnUe
# DATA V9ncopKAWSwFrLHzVOpSyafJMJlMkkOl7y3Vn1fJddFw1fckE0fY15nMOtCAYQy6+K6yQ7xZ2oThbqDpVFQY+BRleV163mR5fvaM
# DATA YYFnAZAzIIuOpyARrEWxQJUifIJBaspDWJ9MBtuwpDaJSQObeqmYhnR7DyfU0RTMOCjVAThEwQTgRU8ihs+j5lE2DqWQmDxNluU+
# DATA qvIAJHqKzGyEgRlrSsk4nU+k2FOnkYJel3rOK1eIj+So5MJs3iOMaPNgk9tIa/W6Re04xjC30qu8zomcXygxpbAm8zK/Mr/ynK/1
# DATA 5bX0izQr0/gu9jW8XCKNJmNhCbOAG9HFvo0XTB5yyZrKOkWnY3XCaCkX+1ZeOsG+79UNM//C27PBOX3xz+/sJ0Nc0tu6STJJbb7l
# DATA Px9/f/K3AFKe/CNzJ3/FhMsvTn57/N9BlDz+5vjrRcDlPzPBEnjKL7zjb/EPwyy/Pf7m5G89Rl9+cfL39OdLIVyqgOlFjLX8jgL/
# DATA +vjPml7JYEy67VtQLr8++Qf67Y8OYXnz522PZKY1SWAksSmMRaNktt+fMiNHZKbV8DqIp1DXkFPEZiI2G2nbhUwpjHohw1tlwGcL
# DATA JpWZGzAoMAtDPoO6ll/5iHdcUF8YD7xPyGJkI8qRLLM5nO4FrhpjubRgLg9oyfUyteaPupoK8ih/MyqrufWBqrkY3i6SZknGKgsp
# DATA qDVM2WtCTWLsSJYblNaFgyzvqa1VA2oeR8XDcPAkIzWRWQ3eDvA/KlmwdTshjhvRKDuBPJvC64RdjBAGGjWKIjLysQBP9fKI5waK
# DATA goTz8+MFkuUpNW+1WbKsOV0X0fKURDiepRvjzzPGa5jlWYf2F8I1e2XD+uWM6hsN6tuM6VcwpEu9XJIDZkC/xvZzGYTLJUn1aB5K
# DATA n5g9F6plUkkuYlngdc4Q2R53MM4ixZzcZVHmjc/q4UkioEDpm9pYN+f4hhy3UQ61twncMufoRpRUMoz2J7u7sdXPO6Q5NtaARfkg
# DATA FSqg99M0M6Fk5CfLDbu8exSzGIaAoAnjEa8tGdolrJ1YXqA8wyg0Xsi6Z6EhlW+1G9EYOYzJbDjsRxyL0GPThDfY9SJHu3S0S0e7
# DATA vETa5SZDzEZTmo1s4qs2789i3Z/buHfIS4e8dMhLh7x0yEuHvHTIS4e8dMhLh7x0yEuHvHTIS4e8dMhLh7x0yEuHvHTIS4e8dMhL
# DATA h7x0yEuHvHTIS4e8dMhLh7y8McjLSq0WBvWzIi+bUavde4aQl0tWnreFX9YqXq1e9yjfPL9aHvjlwPMb5XdrjabXaA4qzYpXbc5x
# DATA Lene9iIOc+i3ql6FMjrwi036u+W16sVaUPT9YoXCD37xXs2nsJvBoF4t+uWG12x4fqVRDOiWWrFKr28VK0Gx2pgrkyBqtLuLfMAq
# DATA RbvxqR+Ui0HZqzR9rzytVZte+aDRfLtWzYdR7zS7jcpiGM2aF9TKnxYr5UaxSZGq1Io+5QXFKEBMi83GKWRNE7kFjp7flNd14glm
# DATA Sx0u/jpHwutw0fpScycCKszFtxs0a7XaGWh5XH81LU+agkXLa9eDqOpvQMurd6McLS9qdINWO6PlBb06bGtDy6u2a81KRstrNmq+
# DATA H106LY+rfXG9YcDe/TnfNBUVzl5+bgWgbYMcO00SvYhzU/m66P/DH2rhd05bQ1hu7KyCv1mxPJ3CZ0P25MHtIHu1RcheFswWkD3t
# DATA gFyZR3ZOqwxVGDtV/2yPUYXtNDYGzCC2YhuBHrvVAld5Nfsuy9eCnVVrzIlTcsIQ7Rx8zsHnHHzOweccfM7B5xx8zsHnHHzOwecc
# DATA fM7B514g+BynDacRitrmoTS+tm5AYwSR5BDLDS3tTz1DH0NvMNi7uzNY4DupFO/qjuw1CubpRzKt+bmHD7svD/KVjGv+bumTJB5R
# DATA AB/Sf+BD3THm5Ye39LHzLC6l6VPk64e3frxwIl0F8DI+a1LUfbNDQYeqwU+areQUwt3B6jUHq92B6hfkQPW2euHXe9Ca/ZKZK20R
# DATA RzTIaWHuJ0kXZ4s99hOaY7ZMkkAga3S2r/t89rNwRpH/vmCt9mUHyS9atX35ufyl+u0bHJPP/LRGPzwSgTqUtpadVJXDaMw8jigK
# DATA aTKMIATDR2ulqvEJeOV+YyKL6Abmz5dnJ8cLkEEmWzNr7DxnhJ4pPMBJrwfHtD7QLLqHCFyqGr9i/vD5NiLiC9VEDuSGmXVyPWI1
# DATA 13Ga1TzvDCpnUC1Ro8sqlBOscYI1Z7WjVtprlyNkw326bgZkSYl2BWtg9JNpsj8Jx31LVPzadNMuAGBJ4/KPlQyNNXptqVksxgAC
# DATA uUDBYjX268F8GI45c6wxf5ny7YWoFn/A8t7SN1JthEIKer5LEC5+E7Y6v2jkRU8pH710dOHywSxa/M4onQ3CqaiXH6nkHSKhY+rE
# DATA ex71d4PBZcgWz1hTaaq5MzPWAJ9rDRf73kCUpyHx3fVEhF6PczT8Xey7mP74IJqkLMWElSrm24ssDLONimFMBvxsTA0yumA16kbW
# DATA ic5Z0FScIXiwwgARg/uCJaLnWJPZtEyCzDsm6SGtFeQNj4z5Ib2NwVFmAEhbUd0sB2WK8pgc2PVHNaGjTH1KBjQ5cZSukJbqALCo
# DATA daUsXSqoArG4lPcIAt/RyGPwyqhDBaXlp3qKekB5XzAKWYnqnbWkKRaejrRWEs+IJrN2GyL5XC7MJEY1SQaML5ZxQDSOJjMIeXk6
# DATA 04yOl3JvRvICs9gdKt3UzVCPz8/0wzIo3ATETUAWJiB5C9NNQdwUJD8FWTmxuG4tTcXrYKZFPxwzbDjEDMMWx04jpbunpSDnxCIZ
# DATA taPVIRX6KJLJjKXzOLUFIDFWDg7BT5oJLmRe4lFa7IyaMvVdVAoH0RKlx03VNjm147tv8tJmFu/2UTY7Yu5yexYPukaLT0WGHY2L
# DATA bmN1eNQC0Gv0tqz2M7AKn5SFpSwg/WMGzzZXWEWgz6wY7tlkcVZ2r9DQbSUlDwFX7zVbCGCVqs+vysYI9XLrDtOz2k+9mnAPmxl+
# DATA WIPHGEvNRt3HtmWiHLnzt9MEVR1meIs/rb6zM4iHbY4oPqy+jzrmBJuy6M435GN2721J2905TLm2NWU13jY1MaKsMTRzpYvNwNLs
# DATA 1RnpzHIOJ10zPeXNDzJRVfmYz4c5MBfvpDbdgewskIntjG+veU+GJhnz8TaZCuXI6t2HMbOauhHDhKi1VsVLMEzS6eBIwS/xE6xE
# DATA I8XOazXC64pHUxkCI5HDxC7JtJ8oPdFQoOdaPJaB4iMjNUstl6fF2r2tpDA9WGbKOlQHta42A+tbZOAHNCcesO8+nnRouphlIeao
# DATA 1DEAxWV3dGqWA08JdQufqC061JPd51UCto15byXM9mHSxiPU+0VSp6konqSyaKYoYFwWF5FdVivZMr9aa/PLNDnJsJ9A8pPaxX5k
# DATA sgreBL4nn0cGwSUZWfI+oDGz4LFKXkxG2JHyPymIGHXnQomT3SriDtOceRo2GOMWdS8iq0zHs2VGNdZmlOrFJJvehh9HzPl4ZNUq
# DATA fjVViEOKZcqOmHAyUKun2jcDJwK2wYXQqpWVLp5m42d4//aPMn9hhCVA7MkXci6AY9zncTuEpC6jK/ima22TwRZt8l2A6NCnUbsr
# DATA UqKLArkytc2+TM1NqHUqI62VtyhMj7C4p4lw9AjZ/CI9zPkptkgKjJc1I7/OCuZXNq9h7yZUxDRGDqIjdhNkdWxAv2QWjvLuisOP
# DATA ZrfUBNkTlxlryBDq4dlhpRdR1aKoWFtQB8aJnETVUbJWxAUFGuEk7izNt/xALHvr7IHYXJFsuPt+onfBaeVpNsHU7jQ4RVRJKkq0
# DATA zu/SaQyx58UBkbHExtEUaF4bJfZ/CUjMO/7D8VceY71A//rzyX85/ur4z8ffLGLE/p/jr4+/LR7/CQCwk18DQPZvwIWd/Iqu/+vx
# DATA d/T37+jv749/f/y9d/KlhI6gvwF07KvjP5385vjbky/p39/iTWCR0ZspjK8ohK80mOzPx185mtgzQIEeycoP9vF0lEp9RoEeR8mY
# DATA +Y0MWOehndqeGIjdBMrn7G3EQGO5pJUYLt+FPjoTVuc3UA8Si4Q8O4/XUsXegrnE7PbRkcOJ2T4U1RFcNU0sXyCXixGLR9Ya7hu6
# DATA lupfFllioykOAZo+Fl9lpIsmF8kTC6eCKOiHKQ2nsGDJ0k16PYcT27TULpwpdj8cdLDqGMkC2FEGqA6HvNOel0AGvE7i9TCV8JgL
# DATA x3J/ZpUDJN3hMOLJL8YSXkeMfxExfcPrxtF0CUbs1Eq32jrJtaXrY4idmgLHEXOj+0WM7pontvWg/kIsilzVgH7B4/nGiyFbjeZX
# DATA NJhLjbTzINtudf1N5zJQYnZaxTGsdnD0E3oOiw/5hCIFJpa6sLBItCbp74DBPhinQlXipE3D9Inaq4IIxCOcHMMxPpUlm6HEADCS
# DATA ofoAvC4Fa+pmZCepNjKsd7RNAPhUgo12sAmwthWTgbDELphBdyGeLrMHlDXA4CPYAVi9Sp9QYCYeMZzjXJuofg2wSxt7yGbTSSxl
# DATA low60WSUOo6Y44g5jtglc8Q2Gmk2PIGxoXF8ZUb+2XyPF2DiO5qYo4k5mpijiTmamKOJOZqYo4k5mpijiTmamKOJOZqYo4k5mpij
# DATA iTmamKOJOZqYo4k5mpijiTmamKOJOZqYo4k5mpijid0cmlgnqCySrjalifV6taj5DNHE7GXnbTFiflD1qq3Gp8VquehT/jSqRT+o
# DATA D4o1YLX8T32/Wgw8v1bx/HLFa1SKDQ934Q6/CQxYPuu6vVar0VsgjAHwVSu3vAq9o9bwaq1iiy5UvGYdQQZeAIyX5yPsFl5XbeWD
# DATA DerNbrO3BMxVLVtgrkorMGAuv5yvD+1aoxYtCSCoWQFULbJXc7FK1JaRwSqNbZ+38qVabXhVyodK4DWL9JfvDys1n/LIQ+aWOYtX
# DATA J8QuRbqzFgT9oNGcI52ZBxZIZ/UzcMq4ZRhOGTcyi1NG9ajRCDfglIW9ao5T1qt0G526xSlr1XuNjFPWbXZq7VrGKas069V649I5
# DATA ZeNoeiqlDOOLvm8DzJflKKuym6zU5OUxDGm7iyQwE7LGnOVmurXgh15AfyoBOx1zaC7JUQlBRXgzp5pKlXGsVcx0d+7tlRr7AtmN
# DATA N2fbiOdpDcJLp6uQi9+aITx3m3aBOWSXQ3Y5ZJdDdjlkl0N2OWSXQ3Y5ZJdDdjlkl0N2vWDILmVxWByubniU7r0XTvul3iChiQ3M
# DATA vg9v4TAWpf5HMGluq2t8PgoX5StNs2CoUqth6/PDW/fGNMF7ChdlNDii3HgZQb9MudKbiVwYHw/rWTpX6qwVryKBlAWklj7MFarD
# DATA WdAgQ5By7CbkQ9o4oGLOYInen6NsuWPH2x47dseNn9fjxmfBa92AY8jsvtP+rvWULRGwMvFeelR5CV/rphxefqbO8F0GcCt/3PqC
# DATA SVtzleGsiC3LkZodIlc5nWFBIM8oAvJKdYWzq1+9+yZP8FlXTuvQcfWBUOhI6c3JQVhTfQ5DeqKdHOK0c7Q/G0C+T8vODSEnmvSg
# DATA ht+dTbiChpOhlr5XZ+L53ToC98i2jsn45W2zOgqaEkbZ08MiaZu1OKfwE3m8OUUsEyy1Djht0LPjtoATle0IL+6STTabtI3w5Aty
# DATA 1NMKw9lVzq5aI9ZmVy6n6+J0XbY1qNbgti5H7+VvRskhun9RHGiH+6KxBskNNbD5Vy8ndgF0LV6BUDtA9LWcNjxP9OnqT0fQW4iU
# DATA DItxi3k7T/Z350hAI14HykA7KgjTTenvORwSJZq6ZOjJDGOWty2X0GdTzyJbcsQ4wl7O7McVcvbihwDQxxZsGWOLKw32O6fGVz+f
# DATA 9av6QgbhapaXxdmOMbbr2FFeE2H2lDClCe7qTMcGGXVKXNWjJqr6ew4Xtjae/ppYzhGU1PoSWqtyuogaOVd1i5KESnX3VdlrquKp
# DATA 1hhtLd/skvQu8YGkgMZfxWy9LUGcjwJlMZus9m0LHyl9eoV4CdHsjT7gG3A92Q2YGzRrpURPY1Fx4eEOPY52QX06o14IWuXpbH8/
# DATA Yg80gBG8MqE6iGQCjAWgSqwqjVGYAx0BUDHQNC5hoLFvXLU7CKiQKT9jfzwVDfRgoBAc7htGLBSoYJymMpJ34x5Lp0xFf4iVnT21
# DATA lTcy8RE5ekgTcTSWqBNlkkQsqwxPIyLjhWOqcxjgNmU7PSfGbm4Ec+auM3dXmrsLpo2zeJ3Fu9qEvSEKh/dZfQ+axT0MMvGIZcyW
# DATA 8500XzaTApxEw5gRHYVVqntvClNwYbhhYbP9WdwFzjAbGCk0aq/dGQCEPLzNm8B5aMKCwKG5j8Z1wzTVvice6n/KnACMZ5OEho5w
# DATA qsdctsOH1MBnMKGUHRDuTyKNr1wcMpX+IYXUpaHaJAeuqoWBk6UBIS7DnqOINeG8cIoKTRG+Y1PbNRkyesrbo/COGFADyvUVMwKR
# DATA eEsOeH+TYnBqfu5YM7ywkVNAIU+jSSfGfsccBFUynAuGRfssoULlJSt5b4Gzxd0oe9MY2tWHzcV3McAExEq4696NptzPcjJg2oTT
# DATA OX8bDq6ZyHp8uAHsk3VpvKflKE1/rxP5AWZtmr2j+n6oTBZEc0+DifAI1h+poAdpgekYqaF2aqNLzKT3ERh6yiOYYGqjJY8sEx6S
# DATA 2rC0o27cCaUEFT4TWblQ0y3MWfSUxrzB0bpUvs9Hio35xfgSnc57vNNTHRKZTQrwJLPC+FAXP08fFSknBvxEma8jKPEp8U+LkcZJ
# DATA yitVlrxHUfSEKSFwyzLPA3nJt6pqoRUrc3wZ9p8KNwRqi3AQa0dxmPKkNtwfJWmcLpA52BA7Tef7cUIdE+dn1gVxq9maFM0+bT0G
# DATA XQgn2nJzq8YA9zY7sS+BDP0eqq/eB0PNNUTVFf13PU25BEr0/ZyzHG2WylvospdAin43nvKsbELdFoQgBQqpmDXcc4rA5CXAoh8M
# DATA 5J3oIDm1WePiaVb3EkDR96gD0i0evVTX6OtykcJbNOleMDv5eZ+/WVwcemqa2lic/woIzvF3x1+d/Pr4u5N/PP7aO/kCiBr6+jVd
# DATA /ubkt4tknH9m1M2/MNQmf/fxH5mS49FPvzr+3fHXJ/+gQvmfwcWha9+f/C2eoFf9ln75M73wj97J3+VIOxZMx6FxngGyMIPZjHat
# DATA MLLg+QXSoyDbUIUL3ONu6xBQ7kNlUe1HrBj8BA5nwQlPNSuRIaM8iIIhuD9YT8B5Nwp7/BaHv8nNMbm9XzX9xiqMy0PfSNKybpHr
# DATA To/nYfO3YuQwN/JUb9I/mvaHF4m74U22NO3po8Z3eUYA5B5vxcTtDntzaoldOO8Gk9ykjTkm1zPtscZOETUd5v5lEE6Gamkqm3zG
# DATA qbiiF/ZQi34627Yyl6DSol4M0zoyXeDgXsDfrK9/q42PrB1dF/Zmfcwd8cYN2lsM2hpss91Y/WL4gq9mnL7IYXqjUXrzQfryx2ip
# DATA fibRZkC+urZwGaQakx4hJKfzCdH7L7JNDGxP9JOhhsFYZSIzXRrQMNiFXU4oU9ANkSJVjOVOMpsImyIbX3XC5Sg7vQR5xcFvxq1R
# DATA U/zcGBwa57oevc24ndKN3dkg0lsieQkLXkUvHUedOEoLJv4Zu1g5WgexuF4j6mzDXjQ9yrkCVToYp8uYaEYBdyRR+QQ5QI0D1DhA
# DATA zcUDak4fODaac2xiv16N/X0W8/u81reD0TgYjYPROBiNg9E4GI2D0TgYjYPROBiNg9E4GI2D0TgYjYPROBiNg9E4GI2D0TgYjYPR
# DATA OBiNg9E4GI2D0TgYjYPROBjNzYHRVGtRtXtWGI3fC54pGI1Zbt6WRFOtNL1qrdxn/Eyl5vm16tvVoJLPjk6vWQ4W+Sc1SkC11viZ
# DATA X6nO809qQafWXMY/4VLKB1NttbxKrfIf/VbFq1TK9KfhtfxP/aDpNT2/UfH8wKd3Vb1Kq/ppxa8X/SqVIYg5taJfp1uK9I1uqtFN
# DATA Pj1Q+4+VFj1a8aoUQrX5qQ8vcs2r0T3Vei5dtajZqpcXATESoSKZ8EXfbw79GuULXlQvA88zl9ZOq9sKO8vSqtAzVIoxmR+KXVMr
# DATA Bxm7ptYqWxW4Jl+OltTmbieqd3pnYMdwRTbsGG4TFjumVmmEQfVUdky71+3Vc+wYik+z07bYMdV6iwMSdgx1Eq0wstgxQdCu1i6d
# DATA HTOgVnAqPAZOo8+zWw3lxeK4qNQtOvbYuVehf5s/tM3tBpsPWZCnI2ls3gxvtpO9xctiYVxXpSXrp2RheViq9OryJxeapywaA5Th
# DATA UdT0/jlyjRTxXIopTFhGXiB/jGtUkt2EcWX7c3xrjUcF0aAM8+mP+ldbmGy98oC4klazQVnmsy4/x16aESsDclAbB7VxUBsHtXFQ
# DATA Gwe1cVAbB7VxUBsHtXFQGwe1ecGgNtog1NI+t3ZfWzeaMfxG9/p86kI9VkAfuLRr9VTKrEq1dzfWvdcem8S7d9DOP7x1P1PzwmEV
# DATA S85lRDmsNF0wfc0za8zJB3du2J0btk6+uNPD7vTwaaeHV2pNXsqp4tdRc6E0lwVuThZfq/7EBeilQ2sObz6Moid8wlHa7Bm15rKx
# DATA 5eLU5qJooFS527JKQhmi1QeVo/sSZOf0eWMFbhtTqXYn0J7zaI4UDY4uQXPunREONU+lh02VUjbs5V4mUH0J4nOP2fWl0kgmiOrN
# DATA qU7Q2FGE+nX3EnTnHspRYvgAyZRTSTZwgUspV9aeex9nrUMjQIeWJyMcTBYyL7EXajaJLlh9TnlgjHR8psmYUwbIDrfqhJhTs5Rh
# DATA 6AKmuR7EkqjPROFFAh4SqnOH9bk3KmXqmt3Jkc7oDNUQDg7BLRxGLCGPW7BQRYbGYFDy3o17pjkUgHsYLLZFpaI6QlQmXp9+nERY
# DATA sBocyZPcvRyGqURHE4WUWi3XQVF5R2ODN1e0q2lSgSX2AxUAtQ6KptSXPnyDE3UiHjqZ9GiPhpRVkgE6V/Rxf+omRzj5ztsMaDxh
# DATA KQAaqeclfuZGqocRjgOqU9wyaZU7ZNw5XTb+GT957JCTzn7P7HdnsT93Fvu2SMlr1AHixXyzEL2eI/lmzPLnCo4C0fORx3t510Ak
# DATA r1g+6MbLaVwGHzITObpoOKQtB3VWMqS1SUFPmx7iWJWpDjLxY+EUJTxVmStI7GqQUlS7G0FsfH0iD4MGgC10Gtp4zxvMhvEomdEU
# DATA 0dhEI6rkCURsxtFgAGl3jKF9pbhO9teo5P2kLXL7ZJhg0zW0lPpkkirMAfNs9NvtaLwFA43v4sToWLwPu4iCoNhR5aVaY5ldbPLx
# DATA +ZGItyEcpdBSD1OWUJcWojWeh5Cwnqx7P7uhvdy735IWlJJ5mfJSdMl7L0mn2v4TcSFm/+hY30EGSfsCewnKN9RfwzaAsD11I1TV
# DATA WTZkPibPu0iM1TM4W83ZavbI4JytL66zdTVz8jolHN/jxUpdn5UAGx+9tqCUkNZjOMIBtNuk/WTOmwK7ERgwyU407TgseQ8yMUCc
# DATA whGVNoP24TJkp0Fo6QeyT5N9B72446U03e8Yz0qbt5JlmoGiubihBiSnWBwfWeOXtT7EZBROJponxIdL8B54fZYYieqM4yLtUq1z
# DATA o5LyJ+UnU54s/WMGRDRXOMeBHYk4HHlauZ+SwcBKwVICpFk852oin1+VLQHq5dYdpqO0n3o14Q4zc99h9Rkj5mCgl0Zj+EMTZc3N
# DATA 3052A7eq5HD1Pfts9jAyiz+tvrPNdhprZE/EStF33pZUZfkg47H2FsoKtO3nw9CwxlW41ma0PJ/hpGuc8LzgL+54lYNWDsyBpHhn
# DATA sGn9spTOVWgy45y4ZxIwH2PJyzEbbPch4hhPIGSKep+ZrbDXikqTsyASo0XMzLQGKQ1jw6QbsR9/CnsWhp+24ASlZDsT4YA0Up0R
# DATA Cw1pI3vq/YIG3JLtX93Ql+qZbXJsaeSTYrJGS5gB8Irlbm5E9IzldJ23ZbcqnqzybVlCj1aXkK7GUkiPxuyDzZcQNWPuSMTjDuwL
# DATA tDL7ZP+IGzT0pK4rq99iB5o1EDwvqyAitZpAfRRTDpQudjAqK+X8ZWOn4OYXzINNC+ZBOBmwqGw4GOqCeZT0GMY6olGNNVMPMcmj
# DATA EXQ/PzcrefcOkhgzY8p749Yv2K5vLpUx9S+YnHXVLBHTw3OXhx3xKyuPrO/dsjz+enV56F5cyuOvyWBZ6Mhmnc5swGqyWARUJwlV
# DATA 49CTVcXSo16KVxJwHpuGjJL3NrWuowIVIZkhSTwQleMh92LJcCjyz2RcDIUlRj/FyEGzXnz+gspSdPOL6eGmxfRw1m7P92evs4i1
# DATA 6s2i0SfJUdaDaTGukvdBTNPd7ow6+n1ZijLyyXpVKLPwwNSmvOqEM6Hjnbss7Gjf/E7szU07sdfjSZd3DIzgAKLGMbIaT18Ur/uz
# DATA YdwtYqGQJcZVefCok7JhD2mhKSzzD0LNpc7W+W3eHkrY9HYUEhlPatsEtJDhHjp3OS0m6Eyllbf/ZBujbf+ZK5L3d99P9IZDrcEt
# DATA Jr9Y3Lz0z1DLkGYsyA5dymrh9HKYaM+0xytjoaX9JMqh0P6P4385+fL4dye/AasMGDP6/Kvjr4//9fg7+vt3jEf7o8ews2+O/3Ty
# DATA m0Uw2n9ljNpXx3+iZ3/v0V8c4PE3BQrx+A/0jdFn9L/vj782L7FJanTTn4+/xifFUftXUNHwfnnv98f/dvKPjor2DEC5zTYH3vKa
# DATA TA81dtWQuSFeLOTVAs+MeJtVBBNPswAADYU7gWVkqAMQOAM60DHoBoroSvV4MuU9Y3iuJ0tYxikAT8dachqU5dEUxM53+DTb18dd
# DATA xFXT0+YL5PIQajRahINkP0N88Q5Dfvk8h/t2L8666TfjqYXvuDiGGkxpdW4DNTSREZyzweHTTi+tC+envScYcK9NxgV2dNG8v0/j
# DATA jpleFrSRlSY4DIWMhCGLZKK7U3taMb9RpPGnUEmJss6Jdb4KZFPJcuQkYs8iE2b1MYEhFZHgNTBYTRfYauvr5WojZq6VXRdgbX30
# DATA HWDNjf8XPP5rCNsZhv0XYnnvaob8Cx/xNxrwtxjvL3+4l4qYT7oZ5W9W87kMbls+4TxIcoYY6JhJdfsIIRXkDONkJq+SuE4F6JQO
# DATA Qyx8maU3T/qldpTCpRVNsDTJiaaBOju2oKLXjXuG7UbJPvIUyWRDZttEmWu8rQZHVsigYL9E1HmCsUmhybiOCfeKTw3zTiChzcUp
# DATA 76FKp0Lj4qXZKJ2KqYB8ySyHO4piBnrWdEYhDMPRrIfPE9tIUJ5X+AnYppkcFZORQ7Y5ZJtDtl0ism2D0WWjic4mJvEV2vVnMevP
# DATA a9U7cJsDtzlwmwO3OXCbA7c5cJsDtzlwmwO3OXCbA7c5cJsDtzlwmwO3OXCbA7c5cJsDtzlwmwO3OXCbA7c5cJsDtzlwmwO33Rhw
# DATA mx9UO9XyWcFtQa8e9Z4hcFt+zXlbehvZql611vy0HhSrda9ZLfrVyoD+qVS8ZuD5Zfql6vkV+lQvVqqDessL6l6r7FUan1ZrdNWr
# DATA Bl6t8rbvtz4tNovVhlfxi8FclkatXqXbnoOe+Y1avVpbBj1rLZZcpezVykE/aFQOqvW36Wv+BSasPIWtQimo1AOv4Rf95rBYa3i1
# DATA ptcoF/0Gfal5tbpXb9KXjSPmVxdiFviAxDU+LVapUIvIi/p7FABiO6jShRwtjndy5l8W9Rr1FZg7VYE78YRP2D2VSl/J0G9+g0Fy
# DATA rGpQz7cAEywFAMPGk6fLyFpPHm4289W+1+Pvuv9lOVQWf602qd5QGFti47gZaWyctEgLGxcFzVoQ5LFxdFOtUs9h4+ZAcoKNa3Vb
# DATA GTau1qkHQSPDxnU7nXYvw8a1utVWObp0bBza3+nYuKo2CsQk0M+s4MchmXP+xeCHXo3+VOlPPfihHcQcL+6dIU0lpgVsBUZ8vfdZ
# DATA sYO+2jG3p0lBuXxn3pkn7p5C8+CwwKtkK1bEVDQArxp/tulSQalm5YVXneSD8fR+ipxBYuZL2FWtXXzay5ln2qlMqtAfP9AmP/uK
# DATA 4ilZWJ0cyE77sKlfrizg58qr+XIm9wt2DqwxRU5JIFsJjiPnOHKOI+c4co4j5zhyjiPnOHKOI+c4co4j5zhyLxhHTlkc+Q4gHlH4
# DATA e7D3PrwlbY4S/rJ8hyIMZwObmB/eehxOoELLj3hyM5rXy3yBqsWb2Ey34+++TLnRGZY+pP9G96xT4m/8NH8Mjx9+L5z2SzxD3+Fw
# DATA fuSXAoSQHe9bcmg8U76FFJfp9jVqLju24g5Ru0PUmxyito82ubPU7iz1Gr3k6z1jLUeDC/qs75KT1g/NuUCpI4W8spo51CsHVpUg
# DATA C58lhh19qHSY5SRvxCr72eHJcXiEybQcnoTWysg6ObmxBvKbonrcFkZUFwQqvDo0HTo6Aqd7vInucSdMZ6GSTcOn1XeiS6Wsxa0f
# DATA yMfV91IH200SzuifyMdnQQE5y4stRRDvrxZB1LkqIohklE2OutAhCkcHYZopIOLkJDUvKIh3EnabzMZjnHvGRgMcRvMmIguZAs8h
# DATA h9nZC0ZNLSp51KpjHB2e09Hh8bA7OSp4UZgecUM5v+7hXBquTKLSqn8XpxhqarLSqYbtMJnBjMzKpjNL+1RzIxbJxRl0OUIdilw1
# DATA mzmZEQGrEnaJYBhQUH1w79BFZMrUSs+Bj4fPUD/gL21r5sm51KmzBDwDBfPBxgXzkKp6EW6VI2iAW8qhfLC5QCUyjrj1cLPRDYRB
# DATA Mig46o/QcLRuKM4RQrEKiuHRmG1DZLilpiGCA1jbkvEtHvSTGUuPnl/fNZeUKyulM3du727aub0XY+cMNDxmE0sZmSYoNOfDrsBp
# DATA MtZNpxdPhhAnnY09VTDJhCXY+FdRLzmkRE2StnR3kwhfWTdsNuqTUQV1A1vG4zxFkov5lZWINUhuWSSPVxeJGW6lTB5Pwnggeikh
# DATA mTWmUOj7FMYJ7LdEcrhL0x4YeaiahoY5CVVzUJrVgAlrpZlMSSITexMRlsGRqL2du2Dy0b/5beXRpm3lA5mT0gQ1HlMVNgWD2g3L
# DATA mabuskUIhjUP4zwdharHOOXxHtN88GixMVchs1LRDFci4VMWtUbpwnN67qKYi/GLq3X8PMiJ6Medd8t5tzbxbtlVzHm3nHdrYy/W
# DATA SifY5Xi3WHjLAPBCbz9JRBRP+7ZurH7tOt8XjjR4tgdswakldFNsGFH7kPW1nLdJLc8wmmmE/fc8UVULpTud4a5ye+mGKZNSlKKE
# DATA ap43XVl2xbh+Kry7doKeG73YMGYDqcLbqochb3nVG3mjMW+9LvmrHWS8goRanqhyHRvVsryfTN1oYqYfXHBN+YrQC7un+4rne53h
# DATA aj+WXwrYgUCBxdGE7i4FufsXfFnKwjKOQtl0Q0G8oeUL53pZy0xC+VEU+HCRTpXsvrJNl+ySNPFYzLMxjYdT2ZB+W4I4pwEkRgoG
# DATA I6u92WqWjyfifhViLPqBBZXoAes1jrSXtiAzBrbh2CsS7oex7LrClnjBSNHsoeQZyF1WT0seF1qBBz8LyMLilVmQ0KtMtXWM18Ga
# DATA GscjwVghTLKIjQQhFhRZQQ2HxiDp2D6S5inCfCEUKO1VxHS2D34t7xTI1jDVtHWkJShZrzKTnZyxhXrkme0Cek/cmG0YjZdFVj/3
# DATA hmc21DjT05mem5ieztZ8fm3NldbhDVSr5hMd5nTBohk2sMzQt2B2cqxAIZ9EskyYais0e4hll7jzvXnq1jdf8pX/lnM6d1+lHnS+
# DATA YeljgQjXHOFqygk/68yiXAgH/G1ehHv+uJ40006CyYK862jUEfPb6F/d/cnCaT/ewUeFuCBubj3FXzgtGwiLZ8dWtD02Bwc/DI94
# DATA +gI9Z2OY3eclO5kcjcyiIPyJ+xTS+EiWF2XuBBrhODzguUvJe8jLWVNtQal7lH2GWgmXsTjj2OCZX+sKsR5OVpqmdWxUCeYr0xtP
# DATA xwOEmsZPsXVdliGlel853OPKjacMU0YV6iAa7M+ou7BhZf988uXJrxlLBoLYN/z5T0CXMTbs9yCK4ZeTLxcpZf+r+fFXx98efwMU
# DATA 2b/xhd+ffHn8J1wqeMd/OP6KUWS/xnfcwK87+Xv6AxDZ7+h1AJl9Qz9/xSizbymA7/DbyRcUzLeAlZ184VEYX9GFv8dFoNEcu+yZ
# DATA sA6RNp56wR/CcuW69r4CImk4eYJVvnAUFeD2oFnphOeO41CmPxhkaIaKo9K8hgS9DG824sBYm3wWD5iNSi065N2cNLEMpwJJjbBV
# DATA nzqztdQygUlHMlA6aJltK1odxlWjy+ZK5fLIZd1YzmGm5s4fqytcURfoZRj3zJ1U6aQmTi4YXsbz/DjlDQhoDrwzTEfVEcw2K7UL
# DATA p5jpzqYX83PhQJxKaacfdWeyTWQg7HhIfjDImXsxj9VePT8oDuMRbO1wQJUb+0juaE8vozPECptEFLCAFOIRumAxA5VlJG1yYPDN
# DATA m1bN1SZOvqldF75sbeQdvcxZABdmAWhu2fYD/wvhILrKQf+ix/yNhvwtR/xLH/ClPuYSb9PLbkTzuQxuWS7FXiRz9FQ8Ukzh9pJe
# DATA ft8eZ8O0T7Hc53UTNLoY+zSNZcSIo2E45oTLa9FHybkBqp2gLmGpRSOTZL8mj7hS7z0jzpZuiC3jnFOVwqPsmOF1MuADCCLuskNt
# DATA GFARpIil18WBH7z8ySg5lNMRXbW5FNioccRF3U9mE7C/mEEVt+MBsgrWHYNWaDxi3BSMBdFAYDyXOUOgQE6jZDl8ynHMHMfMccwu
# DATA kWO24Uiz0ZRnA/v46kz8s1j45zTwHcjMgcwcyMyBzBzIzIHMHMjMgcwcyMyBzBzIzIHMHMjMgcwcyMyBzBzIzIHMHMjMgcwcyMyB
# DATA zBzIzIHMHMjMgcwcyMyBzG4MyKzSrAWNyllBZr1e2Cs/QyCz3IrzthyzOuVJudav15sH1Vbt7fo8gqwS1Tu9xZws+5SVtX7QbPDn
# DATA KiBj6nONMpY/N5ueTzlcrZWHfrNcpH/VZ19/noN6Uc53e5VlUK9KcyEKlYCiUK586jfKnu8DweZV/PLUh9u4eRo+rBGEjc7SNwX1
# DATA BRya3wjAJfOqlWKr5vn1GiBofkAZ51eZ/FZrnfK6TrXeXk4rsyBqRUwHQgj0S432WktAZhSXDGRGkTIgM8GxZS2gVu01Khvnb33J
# DATA qyrlRvaqqu9f4quqQmSTV1XqjUt8VVCxU9UsX+Kr6oyi06mqXnAGbgWV4y5NQ+Wkd7SgcrVKvdrs5qFy8wi5pVC5yI8a3SCDygXd
# DATA etSsGqhcp96JOhZUrkrvbdYvHSonuwuLssygh7kqzyA8vTplbJemmH/2M/NQuLci6szjsLBIf6sto7/B/9k4OCzUxf+pQh6Gm0He
# DATA So11bk09PcsCnV8gsc17XT4Lnk1VMrlwWNxihevrr9pN6sC6eafXdnaYx+5aLFWtBsNZWbXGnluIc35adInWoWPMOcacY8w5xpxj
# DATA zDnGnGPMOcacY8w5xpxjzDnG3AvGmENdiKc0w5+E0GKnCnbHYOf27n5m5iTjdI/rifRSfH4ZVz+yWr40/L27ptnHvZ2/4EdVw939
# DATA THHptHIRxFDlzBcjjsbcVYtxeedzeXV3JmvPe3ZAPxLcHS5lCDzm0smSjn1v0d/9kR+87AeIjg7trgTQntF8EYVqYsZys6xAO4qi
# DATA bgrenX4GkDyRIUiN9lIvOpQOZCyn8kTsiy7xCcZccpDROMW4p836CV4sWSWLTzs8odstyeLDzk5YOCjEVAjhy8rQPtj90U5MTaP8
# DATA Wr38ir9bKGPTF7d6rD/tDffu7gzv7vm1Wvm1D2+9T1WSj1hyqMggZfhwPvUGCc1Zh7fr5d0fVmq7NAPrsp7VTqXw4a0y7ubH9DPD
# DATA H9KNizfdyWqOZDlqwE7KsVZVB86jPY7fDlLPqMF//+KfkLHpHVx5eW9ZYe7Er+YL8TU/eKWsc5NDvfP5bumTJB7RswwulEirjy8v
# DATA eWUvHsVpX4mi+oEuTJyWFYeLABB/OoLKhOAA8DxDD3fmKkxR14pdu1pQ4+F6ZLJllyJ5hwucSqKoZxX0/GvrTEZueWg8WTifYRwk
# DATA Y0gdOtbKGVrcQoes2Yq60pl5FwWuz0OXpk/Rz1hxlLAf6TD1QzTgIiyDadQH0ZxShFOKWK8UYR1TdHoRTi9ia72IlTqll6Ij8WA2
# DATA zRoA79rSmp4yshtRiZsoY3QVOvZirIiM+0SsmDnlelzKdOv1/abzMheM0Hu59YpaMFfC9Sv06NWAy4r0U5wsZx6SEfbeUSPvaUr6
# DATA JhgTpexKpqRfKy+T0q/aUvqNStnW0veD1VL6lkGD6HPEaWJCsyquVnk5/dzNVr7ZQSyo5XPM7lbL2v5Yratf43jWgtPvrHOY9SVh
# DATA Lmjv6wOMlG4+iHhXGcXCDELLoVvlF5UzGRMKkwZOU77ctONjPhNy5fReNp7xUCgTkLvW5bkCuZjXPsS4yS3efmt29XJeKgcfPRpo
# DATA J9RN5N6c/ynDe2blspKOID2ZwgQ8u0iEd+HfE6kbZaxoS95WzjAaM12a0Fl2f66TZzMIwh+5W5QAL1Vh1p6B5AzraTDcgMUcNINg
# DATA lQZNXnTGpoIt8r+Wc8IkA3PzB4yEeoWCfVt6CLIhYKfyDZ59cYu8heHmJW5ecsq8JGd/uqmJm5qcPuO4Vok7jPGo4DoSyJxBpnL3
# DATA ppmICPCANZ9MW6PSC1MWuYLgFGuOGRGqgiinDUNxXBohNC3WMD+5mEMvYJuNjf0WHq1tgAlf8wMRnouEMAtXKdo3JYYqdGqmNMzo
# DATA ouxJP50hmvv82yw9ojF3xEwvSqB0FgUFIZLpkR5oGUjP3UX6RAc67ifTZH8SjnmoHkcwpJW8bzxh6TFJYn7Ym4aMVX4vmYiyrhrr
# DATA 5uGmgki2LD9JrZgjFg6NOzL0bYcKg4xtgqpjE989VqcOgSKHPtw94acJVqIf2nhReMhBGGCpNfj21sU+7rJVtzby88ajpMAgBQQi
# DATA nBqCMFT8pwb03GFBOIW/0JrEmbKesGzz2nuqWNrosoVPYPXaodTfNWm6hx32owTk1vlkiZmQ58YuqCqaikxm4QO499Wbka9ktvVB
# DATA 8FXIBskC/gHAXkQea8kdlm2DUVNAJRpJUsC8g/c2maUqP1TAMeXDvYMk7rIkNau0AaAgWUoDVMLE2CGk1sZ80o13pyyf0nOs/0Zo
# DATA IsoBLpMyHWcsqOeEq5OezMKgQzccJl1p3Cg8vmzKytOH55JeDz51XXZaw1rKsOCNZ22yUKznWH+OG2HYhQXkTbgOS2WlsYvhxfxK
# DATA DyR2GnTI0k6pTa5L4iOgwRXca4pBxEoiCGXyQuoZYmh7UXdHaR3T873ZYHCkeCsqpuzGSbmiSrqHOVIhKwtKn3DYT5Q6InWQ2AlK
# DATA RTzpox1KgaGPn0fUimH6/NnTjhbmbOmN1aCd6fxcm87bssKuWR3a3vO/Hhb2GCOBhl2yUSX1fT0t7OaoST8TkqqnESSyff+a5XWR
# DATA ULG8QvZFM8XmFceXIsWU+43VvFGovAuNjCCpEamYNcnAdodGY92J3X2ftUuEK0ZTFdYnlkkTvY9+xz1vxpnljN4Dktkj2OVCI6N6
# DATA k90rMxPYtLI7PYGFF0OK7EjddDsZrGqeYi/DzkX15alFuMzBuBYTAlesITkv6I/DAmMZ4vEENTqNTDMTBefQTFdlmw0Z9kPcRXZu
# DATA zttKNjdEi20tdLa0eQopOTVjUXJt4C6ssy3Yes+blZdhzQ6jthK/tqlm/8vx18f/Ujz52+PvmTL2zfF3x79nuhh9OvnPJ18cf2UT
# DATA xk6+xJVFwNn/icvHv6OHv2ZE2dceffmKLn5Dl78Dmez4dx7f8wdmnP2D3HfyWwUy+wokNXrBl/TvbxXIjOPzFeJ08ndgoDHv7PfH
# DATA 39MPdP8fHdvsWbFlpZGj4WnxdV6yMuRNrAPRHE7UxXnyllBwU7R6xJFa+U+hssgMefEeJQfs5QknmVfJIiGieaxFmb09Hw2HM7Nt
# DATA 2qyjuGqa2ZKCuTyimfhU0oWXq+vzt8sOAnP3wyilEagjAzYX0gWjzcS9JHr+cK3Iwh9TCxzYbKPCu3Cu2T3P0jvPZgamBvCiMYR0
# DATA ZgOmcLSP8DdOUyj3HKgnEkGxc+4/+CndL5rmBc2p0PtdDMSE7Z8DwIs9ujhY4JltWDNX2ziLze666GYbJsVxzpw1cFZrQGPNzmYE
# DATA vBBOrSs0AC5j/N9o+N9u9L/CwV/q50JOWKiza2lBl0E2W0gk080oq9LFaIFxJsvKHlVP1NRXBPRU8N5+/PjBo4I6WKpWhrlkeM/o
# DATA hOwHXtnhZGCEhlMioylNVFlqz4POUz3mboo3M1XBo7yGMljeAEDK4g4wZ5kRkAecjSdRF76RvFFgGwMFbqboLDwYGKOOMg/YKgCH
# DATA SsxDQU5x/FN6TUY3Y6dKepTyUUp1T9vxzRzfzPHNLpVvttlYs9HEZysD+Wot/rMY/Bdm7zvsmcOeOeyZw5457JnDnjnsmcOeOeyZ
# DATA w5457JnDnjnsmcOeOeyZw5457JnDnjnsmcOeOeyZw5457JnDnjnsmcOeOeyZw57dHOxZq9aq18+KPav2Gr32M4Q9W1h/3gh9xpmr
# DATA Mo8pYULbqlVyh8X8eiWf61VhOUm2N3MZ121GQdSbwzdVm0EgqK55fFNNstiKh7xb4iHsqywe1flDa5UsGrV5bN0yXljd4oX5raZh
# DATA UOUIaX9V6zb9RnWx5jRrVHWafalzVvLCervVCZfy09YlryKktEtKXsWieW2cPHrowpJXFcbXJSWvqp7eKnn00LmSV61UbkQjqVab
# DATA l9dIqnX/HI2k2iyfu5HYybvwRpJL3taNBMk7byOxk3fhjSSXvK0bCZJ33kYS+M0b0UiCau3yGgnF4hyNJGjUz91I7ORdeCPJJW/r
# DATA RoLknbeR2Mm78EaSS97WjQTJO1sjsYGt5aZXC4KDWr1fbdUOirX6sOi36l6tflA9DaC6uhGchYbJlq6hYbLRbNEwq+16pRmchYZZ
# DATA jsKeb9Ewq/WoWTM0zHan0+12LBqmH8jPl0vDVJt5ZXZnOXvUspvhY/KEnUx026nW4jX2JdsmcqFi/rp4z/xWhcUlsyYvmZWa2Coj
# DATA i2a5UNWC+dqQ67x6ln9MzwKXbzbM7qbZ5P4kHObW6E5LrnpmyfL84g16pX4hzxfvzryIq3ZIyot8KSJxBSwEgqWGRdSnqnb55YJW
# DATA qwUPzHbwTvYYLUkVuw0XfM+L24VWcj8drdPROh2t09E6Ha3T0TodrdPROh2t09E6Ha3T0TodrfMCaJ2LaM79uK0Ailidg+mp4Jia
# DATA QUVXbvvlWjNo1O/k5izqMT48jMc04pAM89kYV1728WSldkexMd9Qx9ihHzCa9gdHhnPFiESKCdWrN7G/f6fCWMS34tcFqfguzpnL
# DATA KeXxYJZ6EGz21Iv4WRWlVc/f8yrBD83bMqEdmZdSHhxEjOrcoTj8CGv8u8tCslmG1jlTJwjjBGFygjCLh46dOoxThzm7OsxKJeXL
# DATA VI3RnTXkIKS9oLhYyQEbbXjnjSUhc3N0zK4CaChDJYM+ZCBjFQ6+egpIUD+Z6+bTHLINboSlIEHf4gjyTWV9p8EJrqYJmuEcLEH1
# DATA GWGzYMkYg6JOgrfzN/HrpwERreBMUuxrJjXB6WmpbJEMsTbQA8ArKibBznunx1c/ZyJrLlgx3SzTN4yptoO4nUIoEZIjmd1CXdc4
# DATA jk6rLlkgGXgyu2Si3jgt5vU1sV4J+TNdgJ4y8XioCvmZh/4tI/0ZCzEyvR96JqpjwvLg5tE18jqwDbhIwyHPAXh5hgVh1FyzQ5Mq
# DATA VotmqAn2RtL0puAd9qnykXE42Y+s0FTu9nrU17ZnE/g28BxNriYRFJriqRb4Uf5qmXmkLMvNSkxUpY7EQGYdTLuelbz7yZDdYtT1
# DATA FZRYz6hr9J8y0SU1mevKE+FE6SJltkwGmR1SvGYT9q0q8aENqIHPm1KMY564icCKiYCz+V8Im39b0slNUYq0d0qsR568FfOIKWqJ
# DATA vB4NkbgRq/ZQ2xpGa9kn1ycv+Wypq52mLj23x+MywCeLApoXDT9ZpkO6FICSKzu9JUYq8jLA35uw57WJsPQOVvVce8frYlobQ2NL
# DATA uW9F/mNcZcyCgwCJiMZnOJUyV+bmJjjMR9m0W+MV33783rsF7/6jRwU1Dkt74WFBabkDYinzIhFaHEMlNNRKqqzUSKVgZD/jNJs3
# DATA aLAdN/B4imF7DVHxkXQGsuFtPSzynhUJVYl1iu5BCXSk5FE5dpwgSlg3As0vGnWgCDqKKH5Kj7VAtZeqa18vs4k8a16VdS2aM9+B
# DATA nBJ1LTgr1rSOtoIpssGtDhhG4s8QGCnMftG+ZwN6cqQkMVUsS94DzalBzHl1THdkodcL48Fsso5m+VCCwcLVKp7lC2SB2/21s8Gd
# DATA Db7UBleVxHninSc+Z92tNN5vjn4712mM1BnOOfTEU2g88OKriVNs3Et4kMyLj2sX+jz9bDYGTrDk/Qx7xI8MooXu6M46EJEZYiw2
# DATA 0sbG385EY7Z3NhZyz3QLpHni691XteH3CMe8uWFDvyJVAGyZcai+4NXbxkqcSu89neCjCHPjVR1x1pO9MUloDKaG3V96w09lTO+B
# DATA 2rzilg9gsiGVosXNYtO49TbeeVu/Xwaj+WgoQ1UZcMbi4Td17/5YbU7kGlzwMKz0qO9PqMwY+0lVbdrlO9UYUfBkMC5oqW1w7oAp
# DATA TvsSbldFa0U83gtHVKe6ti1oInMvk8Cf+12iYJtuxv6iEp1EEO/mxQNteZ0ekZ/Fk+kMiuosJW7FQRUwm3lcW1lSnvuUSTIwkfnJ
# DATA mBVVzA1UyaMpq6SPefCkDBoMdFVPrfjcVgV1W1W6FVz69djvR9rOy/JeTL6wO6RBX89yMraPVhJXpPa0n8wGXW6XYs6OYPlh4zmm
# DATA VqKuLgVc8ti+JAt4kBwNOQiyz8GzDiEOb8nQg0X/SdLmgVNJzM9GzEJUIa0Dgo+SQ6VXrk3ncNrX0f9gwnL2VO89FjcRZzevt2i/
# DATA MTudyRqnYELtbUYvRZ0d34MfmJGa2bhAQgGyqG/niRFI9SM42Gk4j0b63q5iPWZrg+sS8564olV6QhHPh1/duPeVZx0R0+sZGVeh
# DATA Hw3Gqj+TBU+rL2IZfBookxxUYRyFT1DC0mOi7mHNshsN8QJ7hqXAChSKzAcZC49WYE/NlB1jg8/N+ifqZzzckCH+fNn2n3/+0ecf
# DATA jm699IPn/T/K+mjwMTqMeDQDVHV8dOHvwNplvVb7gVo3nvvXLwdB5Qfl7L8flH2/Ua7/wCtfRQbM0Obo9T94Mf/7y7/8y4czIUR0
# DATA qAOJuzzOoFLcSnkvcpGxH1kF8e6/+w71GrzMSe07GXR5CZ8eKFFYL4lUCtm2+3zYRn//hOxD/TlJX+LRC53+IG576vID+qpvmZgH
# DATA 01lb+Wf0FRzJwnCgv8/IdHnppQ8e3nvw4I2H2EB969atl/iMzUtqg2VP9lWzs2mHJpPd6JVeemuXdzPiZMgtMPhuU694G1Tf251B
# DATA TDOYW3dekq3WvbSEfICb79HRqLODhwreLZqvN29ZO1BvsVOoiNCLWW7d2t3V/qVS9DSe7vi7d16a3/eZjxqfI/tYPURvoN7xcMRv
# DATA zgKKOsitgvdzFZnl7/6o8JLneZ9N5RTJKz5vdygMw6evz3rY++jXq81a4QlZmY/i/VE4eOXWo3fe+pt33n33ViGdduPklZ/fous0
# DATA PNwq3BrHY/yjvn/0+a7KHrUxNZpMaOj55S/1RtWUA7Qv8GK5bHxdnSWyh3gvd1pLP9/FWDBN1LEKlf86Gvzga1xQR/wSHIzC6/9C
# DATA Dg+V4vRR2IveIbtoH4cUcHsJ+XUfK9m7uHPumveqV152+S6ftlmaBn1FxfUQhsyOiu/8G+n+7NTWfFDe5y+hEr/0Ek2h4ab8mOlG
# DATA O/EoHdMo/LEUOk/+d19BESMLeAUdl2AD8IcSWxMpplA7t4q3dvHDIBrtyIOUkMCv4BqenEQl7CfgbcQ7k1s/v1f8H8PiL8rF1sel
# DATA 26/8h+JHL9/KvxD/TUJM5X6GhL2B4t+59c7oAKd9rJ6En7m1y8+ogXiPW3ouMbs6EXILV5YdqvnTj3FSl2Ja837kYUOv+md9HDhc
# DATA L3raIVs3lYmkigHszUkXvQH6oxLvfthR70TV+Rj7q3d2d3N5mlJMp+Gog6rIjxc8nB4w2amu7lK18/yNckdNdRXGNJqo2Onrezqe
# DATA Py9/JD/oG7HnW27iQ4m33ulSsdxSj0ejg3iSjIZqb7h9H03nevE+3fvZ57ty5Y3RgRwJspM6XwnCYo9qwEef1Wuf080mFru60lhZ
# DATA Y718LnusX3ZV4zlPJuE0tBxw4a+YrEunEY/sHMhesViMfH8BR285krfIzsPTEgxfmMxfeFouz13au6X2rMi17H3Lk/XTUTobY7ii
# DATA 2YUVTZUo/MenPT+mlElPwTsGd+g1Bc/fnU/M8tb68UdWs/3oR/QkTq2eFjOd4Xb1oeesmHGWl2h4jEZddQDVtNfZcAeFjFtKNNmg
# DATA 7o3P+aHssQ5B2cNPo+QrQX2D5vuGFY1lTfivsLYEx4Y3VByvHyedJzhdg3+o8tGDkyOePhVkvtzh+oiTDCg4dMoC0yPTv6SCxA4s
# DATA 6nsVLQ+2DOa0TO9Ti0R3hH4Gl5Se+cMHzZKhmC6m/RD7r6S5mt5vjyI7iviiOLKU6VJ6HMF2CSdHP2ZhwWRyxMJ28dO9W/TiUdiZ
# DATA 4UC5GcnRedNUtatvzjKQSu1jZcVwr2pu2fVue7fsmmYe0T7zBN1JkpZACNvR4RRw5Scff/DwJ++/+5+8X8q3+w/fuPdYf3njf7j/
# DATA bsErJ0B6mDA5dfRzr8uhZa+g7ulQIk/NLQqH+doo19RAiXZY+oQKbkdVmZe5aWYvmdoJ54xWPLU9y0osUYHt/Dx3G/671eVagu5S
# DATA nsKnorh38dHkeinL9T0c9oJ1WcJfNRqQ+tHTwmLQxaKqEhy67q9ewdPmG7/NmNPycppmF7uTZLx3DxbXsnBTvURD9uneKKH3HBYx
# DATA 840BkkklFCq5IkruFvdopiB3lwaIWFIVwZPa5tWh6FaD7zBT9ICPn/FFGdj5YD8qwFkwnU2ij2UL5d7jyUwdvNYfxfrcq5YLsm7K
# DATA 13fzBWm1GFWo2oiCn2q8k799s+FKhznXA65soZt1k2yJeTH7xKZ2Lyn2hbLo5+ujVf3YKJNMD6fTsNO34/rRYqkt+2/TPPfXZro6
# DATA mZc3sDfP7w+7/z97777c1nXmC/bffIptx6c3IOHCm2QZCuymJSZmW5Y4JGUnTTEokNgkEYMAgg1IYtPs8qXTyZmkkklXamqqq7r7
# DATA pM48gKxYseLYzitIrzBPMt9t3dcGQCVO98zpnNMWsffa676+9V1/39lS5QpzBsRDI9/ZH5fkl/DJjQvMrSVkcqeC6SU4ANOIfnuI
# DATA Lh89jzxAt/XEht2YskSjE14fuMYOMnd5Ep6mpvX1zfV3b9+9dWvmysGXICXFvjTrdUUt13cQwKEsEgDeRCXZxiQUIeVWEnZtbXRE
# DATA Wv1NeiNLx8Uwlq/VlvcgA1SF6YYxKd8La2MUfUMsfPQLKIa8mHxI/+CnuXTCIdgUt1EywgyWq0l/Kgn/IgFDuNmHmIYzWad/EIhV
# DATA V/QtufHrN99MSOzMKTWokFpbYV1L7uCl3U4odU+C3kt91FIeJHA/tYfA1HiMyDYp99dRCktvD9CP2+zIA61D36fnh93RSdZJcY1g
# DATA o7VayA60gH9rJmmrhSvWaqXcaV6+/6SqxBFGsZ9k34Tabz7938rildWrvv5vcXFp9b/0f3+J/33rpfokH9X3u/06sA7J8HR8POiv
# DATA LLz88ssE3MH5atH4woYxtDGgxRfNFYNhppLeKgeuLcVGJSRt9XpAFqZoBdFMcXVV/UKfJvX3cTtH3aD62UV8sJGlBHxxfSJbEPXP
# DATA 48m429O/SIbQv/JesRYS5kMrJNsjWx/p6yfHxyNOhqcfwHlzlJfU+8moB51nIqqGAM9IDgQaQ3aUhAX5CU87357mIpUbAuZ7zaZ1
# DATA yF2D+JPsn9IS6YUhph0tKqPsh5mYAnFuWADNad1Uu3eHR6N2J3sXgQ9Uw2Ff9BUF08Q3FzqUlUBMyo3miCltZCCqmHxKMD64pOo7
# DATA vvwtxQ0JPFTCUt6QEIoOoik5VKVlVR8LGUNSm4oGAB1+mizJcBtjDIwZK1mKqlaSLr+qdfNWfnqC/jIli6+kYabP/vXZk+TZ588e
# DATA Pfvjs6fPP3r+s2eP4e8nz75Mnv8j/PH7Z39Inv/k2ZPnH8Kzz5PnHz17+uxLKPL1sz9AcXzx0bMvnn/y/Bfwir7+A/5sJChHIGfP
# DATA PZDrUbrDcY+1E2TqS/wjFx6Q5NnWwOb8yHTaVPqSwyKdSAasB89zZ3IyzNW7rI92zlY7P+h2mT9BlzO8a5vLSlhjnUynQsIxoTuJ
# DATA wHvyPpKPoZZya0bMBdYCet90RhThHzwRExsB0RK75S44muYfoATZJOmxSPTEmg6OYQeURAjFbvYHpTJvi3KxnIqzGH192JsgEk3Q
# DATA DLop+62YUgM0L1AiMgVaxets63ygDE3oS8BcgITmjkSL/K3DjiXRO/MpYv3WTVusv7mxtX5j587W990uB2K2Mw67Nfe7KA8u31Ka
# DATA +Mi3wTc8WDx5NdrAOU1KOVi7SZ/OIL2UA862ZVFQabU4aqcEkQ1VUCsFCu/SGw2jPNtzflX3zhYrV5fOrfflN+7Vypflwd7ZcuXq
# DATA CspBdtMWWfifz76A4/87OOQfI4H4DE78l0ACvkqefUqU4NkfgSR8DS+/hoJIDR5V4Bk8+RCePUqePcUSn8DfT7Uam0ghKwp7CIdS
# DATA UpMAF5X2iGzh9aFOL6rMrKkUkc7TXUrFuyl6jOaNeh1pj8yrrgCPer097NahrXQvPs+LVxaDafg/nn2GpA+o3CMkfkAQeXgwUpgT
# DATA Ipkw/qf4DgniT2kyvsT5gp/Pvnr2FZDEJ1rXDWIq6YEdbWkldfTZS8m3m6KDpuJl/L08a32wN09xdZ5iw9j+Y+zmo3m7b0g83wXP
# DATA f/n8YyTrevFER2BpsEn7whps6qit3xsTRg/9GwjnME5+IZvAsfjoNfROj1Pl7rXGnl2dmq1TFuBtXW1sKV94IX9vifYK68c/krs/
# DATA qO9dLpfgMNbN2au1/qEKTy+V62+kouwN1ONcIbrx9RHU6YiUyTC7Z2kNBftaLT1nD2Dzij7ZXd5TOwlmrTxj6P54G87R5s1DkR9V
# DATA s3cS+g4P8/NfPfuyYiiAOu108h9B4UdYERQDyvDsMdIAoQ9QuZrrPzz/Oeywr3F74s6F37+0ZpWBDGMnmce6tIcnWY3bnkL8stuX
# DATA jTp9EmacBZqQP8DRgiVPaFCfC7MDPX7+c+By7B6LIkoMDYhsaFM7fhsjczysi1G6Cx19vazThytDQarLKsAZlJhK4y+yZ0ERPIy0
# DATA MWUF8CtNYHEvw7bE52T+gGL0b7MZUuhD9VIK5+Gl9BsexvNPIqv21fNPYE5oG+O19BntrZ/zuY3fX3Q7XXfewTaGCXvCE4lVB1v2
# DATA +c8TLoEP9U6Q5aZux1YbpNTSePB+1nfXt9iADeTiXm36b6AKdpU+S889/wQpO4xsbXOjag7jHBtCRlRK1zY3W5t3tnaaK4tLi/f6
# DATA W+vv3F57b+3d9dbm2u31W627W7eaksaGuOMH7ftZYwVxH/qpcwpT8yV0prVz5+3122SsoEEwK75xe2d96/bardbfvrfT2l6/sbW+
# DATA Q0VE/q1R0dZx9rC0gty7W/+9/s7W3e2d1ubWne99v7l0r//O2tbfvbl2u3Vr/btrN77furVx++3W+u21N2+t32wS1iwZani1UHL1
# DATA ubDYCpGuXjTIKN8ItK1i0OjyRpWhcBXw6+qVKytXgiX6d6adhtjw1nz+M95hsIOhLnzJ37uLYhpQvWeHYFLnzTMK4Qh39WZCZnF5
# DATA CjcIOwovROgyMglfwMb5Cvr9BGnOl89/KcygvHmkdC0Rxk/6a5n4SsZC33BZjbPz0FiuC09zEaDV2N1z+HM0fcfN3mTCPtDwdNMM
# DATA 2aZ7u/DVHoHZ0XeFJF+5tbbE2FaybGvDLBvlIOPcz0ajLsj0aWp0IYwiSaoPZbkdoGdx94ADCwi/QvvMKhqa7GfoQMxaEGJSUB3c
# DATA 9GcNnV7DmbvN7byDVjTNkHIFeCPDN6kr8Ui/Sbumf7wUlg1urs+JyMK9BDsHaM4T3vK/evZroqz4CGktkuLPUBUBRwEYEKy0qko/
# DATA /4VDqp3rmBaB+0BPZf7ycB5kxNvZGE3oeWQyct5LshPlMKkKw3s5IabxK+Jrfo+dQ+7Bu1S+kgHhP/Bb/ACQzcRzBAce+Au44PAj
# DATA qA5vK5ywJ2ZJ4vMubh3FfZtn5uUq+AL68gu+N6QTwbD4BvYXQFhx1Yky7pylQFDro8ari6i7uiDQsUCI15u6qTWKpTjd2E1vru2s
# DATA vbm2vY63UbpXrqlvbaNM6e3slHR2lSTQPnrtaeuqrLh6Fb1oYa1wm/6BVg5JNxHDJ8yAII+GDw0vzQsKnCWQzs8Tp+OGt5J+qD+1
# DATA uKwFD5IiLQKJtATXn2iKc0zxifa7ohXxTgE9lir4CQbiZPZp2GJ3EijXzWlCUDvneTWwzckYpZWxGS1tWXFbt2F41vHFsbBCCbhp
# DATA suzjqEpW+fnPbLnWZSTPwMBK01t4YgqHRMbDXpfgf2D26U+1NByAhU+ow6r33LM1/khdTGVPjUmfsRrzPNYYGjdRFVfyp418utJy
# DATA rcciNsp/qj/upSV2CO43O1xY/aM0AaoqazjwnAaTbmyucQUoiH63N9hv9zY2719VD71ew+D0HobP1YwJd68fqy6FEy87HKHKJaBX
# DATA lIyYlKBcpulQ28tWLJMAg0Vqkz4w3aVLqiK2DaCPF15pcn5IYUzFbdolNZEioVgZZE5x/LIiIvkRK8ZATviClOZPo9cDveBb4Lri
# DATA ox4Tif05iXc2hUhYP/HE0qpZF4Jz7NWMxC4JmYEXv6GxgzAVv0L+teh2KKBu1j2gumVTWun2CxNat7NQjgvoaXuCsqB1cdWSZ7/m
# DATA m/cxdf2n9OL3MtbPZVV/TytB8ssNlDD0uG6v77x3Z+ttj1+KTbFK1zGQ8crvnJwrS1K8jL6zzDgeMAvdsm88j7EXpjin6ypoyfAs
# DATA ocEEI7LKwRfMoBd+RP6xjYXAa+js3KHeWisYYbVDr1YqzaQvpAOy9v+ckBzO4ukTbci1XT8dlY2WooiT+pBk3qfJ2+vfb767duvu
# DATA utKTwAPPU4ckAZ3/2hYKWF+JMfSUXxcFg6izEdQwZRjRnn9FRrbPiNn6mrUSH5GgbglXoptlbQ4KXr9P5xBKyNVVjYbJneM25sor
# DATA pqdTJ9gTU+HP/13EPtKW8tRa60VPvQHA1z/WgrfyqIee2YZTFVNhDKoLU/2iHe9tEb5d13ZLkkUmF6fxcyJxP1E6ooCOMT3GMX3N
# DATA Q4dB/TIi1Zpji5ayVn7cXr5y1R5Np3uE0YxN5SFQkyJl42Vr2YXJEpaO9uN2QDxkB8eT/vt4yIiN7rVP9jvthrLoUS4GK+6gXEn2
# DATA U1+fzj2qcYxyiepzxiXvj7OH/Je21XAkagsHAleq8dwV4X0wGIdevWI163GyEiZ5Q+ZbSWeLTs04ErQH0x09RJM1fgA/8QYbGkvi
# DATA 9ltrMHPbd9/ZNlQXtYxDx8o9R4QIa9C45rLpDHVzLgUIbRpjJCfrCW30x3xGeUPBQdCXNZticbh1exwYDcE+xM72KV9OkyS9zD28
# DATA TA7/Xi/VmtwnNIIWL42Z9wrfIn00dqccHTd7mchBXDFSWr4YDR4QKxj03fZiKLPahByhba670FQC69CuHpLvazlJSt7qlNF9b/Cg
# DATA 2FCizADExmO3oxxN4copIvW1xcPQdSFq4+c/xhvkE6BaX1rklpIyNmkG6zE7BFmBY1tRvZBtDU8DYoEbXNk5omP5F7+XwqFxL1HR
# DATA P20XFqlXrNHRNBKDrcamqIKAXsF9b7zFaxyHXUO3C/ESHmf+Q+Xqnesnwts4BTW3orcsqZ1419pcB/eDupgqBRi5fCgja8+phJwP
# DATA UKXln+i7/ff7GK2vYV/li9QLLpJxf7vpbzFre5GqXS2GuwL4SK0A3+W+0oQmTd10fL7CeSzHp4dGJjH6+AnJhtZQiod/m+BO8JV0
# DATA gOchdZdb3Q+pSg5fxdwRo1KXCWaXqDeiNVA8DVW0q5aXEObSvXI5XqU1XG+HlI28Fv2SrgKlKMAe7NohIzJtuM8Ou9CzEbnwStV7
# DATA HP2JrRLZV+4aJnhOuiRjkG45K6G/KdqVU761SGK/e8gsgTUR83zpzwbqOHYli0jKhjhKS0NCCDeyy0lHePRcnsaQddI9h7qqD3gf
# DATA 4eYgVdDWgPMH+jyEO2yK46UtUB3JB97ene9A/d9yoQpJ/kegXL8FphhE5ef/ZKgYqyqBmJOsDNwZiKPImgZ0nGigppDMOrsi1tC5
# DATA BV0TiFB7uijdIDKbpLf380EP86lZEyRf6nrr+GBhrksCOPJB7z5lCspbo6zXHnfvZ63xwI6TQkbAKUsm1TDUymHpq5pbmcLP/0wY
# DATA YuMAyEz8Y7Sw0sySIgOt9ySMP/st3jsstTyi+X5smRHVYNWhIWIVXoezO0xX1y+hbpDWScb/CMlpcYddNt2dqwXZAf1sMh61EUiC
# DATA d4LSSABfq7FkEEUI59/YZhBN8KiPIb6cR6nXPs1GeYKZXJP24RhxzAd9SiBLfqLXBayFg9AZbUU3pC01MQcbQ9/Ujam+q522T3r2
# DATA VWpe8HMOC6kWflf4Hl7vhZvYIOvUE61X9w9C4RJHfE+j+lVpzT2X1kIYMdDaWaRLpBWaUXvgISirT6Eg0FEvfBvo0zU3fpvGZeRR
# DATA PHBnqUJPShvJ2bnRhCibw53taSYHtxfknerPrLwu5GwfEUf7lE4ncrXazV3p/IjbwGPyY3EU+RLVDI+1kUcMFI8L6C1b2lh8/4x0
# DATA bqy2JFr8xFFEuJ4wZrFidlEBLVInL5AjhSuLiyjW5cnlpt2cC47kIPdb7AqnTibfSgTVlnGZBGio26+Ss6ueXsH2Ann+PoMoDXod
# DATA jdpE22nBv1NnOWFHhRRk6knt8I+oUH7+sepANZAtOfpe8ROqVXGhNudXZpQKqcmLsJu7qZ5ztKcZyimj4tacUshrIm9oGnO9Igzq
# DATA gOZHyD9iZWX+2XCuneK5UKoGi5YqnsjrgWlae9EXkh/mnPCxzTYZJaGjXAs5rcYc0YlqG2t2m/xNCMbCYfOKlaUzHDUKp0x7KSsk
# DATA an223Jb9QajyUW7GfhkXe1UJklS4JX7jz9dFhOBwkHNIvu5a6p6TdoPyL8HdQDjeWUkFaViBnD2DNSAmJK0+VmuHqn8Uh2xr0xnd
# DATA YIfCzFWSFoIpKPXOOU0KFivQSf0aRvwpmT7YaPRIuakmIfv0ONRGqYSg7ubVh3sOIYCiPtlKq7YLBvAXSgL26TDfRreO+zq+eUwZ
# DATA mil1tMMuR5Upm2b4lhisOszBkirWhz7JGGibYbQnJ7ZOyJ5JIq1W11xjvCo4i3TO32Px+UGAwzbM3DGwmqYeu5Oj7kmbfKiLGSyr
# DATA e1LckxBVJWJJnL5/X2DWEduw3U8mopxR1y0RXddLQBF0u8+cu8dfbjc+ig8jP7MHVxwxhdvOjVySf4zs9ZLDI8d1z/es6CHrhGgA
# DATA gBXyv3MbYt20aV9pwW/fubne2t5Z21nX8TAb69t0YoWIEjwQ3rDSGTMuUrIXEdcZy8N5m9xUwKnREgeUT5lDaT849mlto/LNl1ac
# DATA mITLnHRzBKt2o8JY1ZfHDYzyvRZIPLohsUo4kZ49RnqlQGF0NJ5tBwmnjtX60cE3aQb+OlkcvPrqq0Yi1rNsB4hvZYwiIcjB2f3u
# DATA YJInG++sfXe9kkxyToyA/oAPMitddH8suj84LENEw7RqZKS75EeTwbid/BC2BF7stJAPKC58lMHUTjKKPu8SahFm7+qIFEthGZOh
# DATA CTeXYEQmARXv5JE74Z57RpV85pa0tYPuZJIkPb8EqC5S+goWU3pWtEBUrhLIbNqHttfutxhYEvXKLeHmSzy0Cs8yxvwfHHcpDbzl
# DATA yimYI0IQOk3c0kpxID8sFWWLq6QXtlqBpQeTa0J5UOmQVziGuAssUvOgizhttKYP2qOO0Seg7bdYJcxqdQo2keFMKxcwHv9MLhi2
# DATA wucPbB3lSLFHysibEJf2BITPT9gzxtMSkZ+IUY//osCn0LP4ymQrJCwHQi6GFAd0mJM9IxHOP0BYrA/uvRKBhrO95x3nElYtYr+e
# DATA PvucrdiohAKOmgxJn0SmQgQWFLwpgiQ2tPscmEz53vVSycPC0ct7d/wxL/XLpTca92r8Z/lsqcLBfvz1PINW7p/sjPQRmS/iQ2Uz
# DATA Uzg+tbdaZqDudgvGGnwh/obuFRFOiv/dC86OX015XoMim3nsmXKdfiPct2CXkNMaG/DFYyYBmgvcbgk9GkCOH5YIFMxxS6/BlYRx
# DATA ULuLe8mlZLW821j12DSsOJgVPBP8Zur4fiNeEShmP6ItLMst8UZ6ZKg3+oy1STJw9P2YZoG8znp7pBS/0xQDttSP+TA5XsifiWL/
# DATA KQeks8ZX7SyDBZ27x8d+I4XhCmx5H7jbMPKNyrLjF5Xna/YXlaAFY03y96lVyPJZodwDdg+Fkjl1CjYRvHNdO/unfiviLDnlBJig
# DATA YNfmjvB7xh9Cu2o63fDaJ8MfTI1TSEuu/qf+wfVnzkzKBQZp9zVYCr8qHx2TF9RajPnbkm+12xFOg3qmZ8AqFA7J8kMOdmmspQv4
# DATA pTjeDRyr/U+kQ/yIYzM9+hQYcJ7oeEKfcnFuBewvJehwjh8+2Wb2CqGK3cPjvGTbt3Bi7LQGPBEX1AwaeXcbTWq3r2bLPy32O10p
# DATA PNe9LJjlYD7/DeaHp0B7v/6BAgs/DSI5viaS9An99+Nnj4XHuehcDofkVbHLyU7EN73ZND0nx73A5i07wolkx/3HFZrtJ7/1xrZ2
# DATA XOFuk2+CufkfMKRPKbjy0fNfPP/vQrzV/KiQhqjW7Y8c1wIVCNeArtMf0479BGp6ErJRX+iYFwF4aRZEjYmL/eamBAxa4LLCKKws
# DATA K/0zV0Vq59XF166qWTk45n1D7bB/Hdvd7hGy2j3yWiE41b1wVv7ZGXHBpohqs5/SzUfOiPTAGkOR3l5cLKYo57Xuu1CIEu9IJ64u
# DATA 6rqxF4UlYGUkae6XbconLmkzdJb/akXp+iy2mpevZJ99GOgxA9KlVJlat6UyA8jY+bkzfOpYJZCO8mwdnXw3CU2yXNbWf+LPkBVD
# DATA p+kagh69n53mpd1LUo80sWd/UssejlEVPJ99Wfny2ep3z3qhBWmsvRG4m81tXJ/j4ghVx/FAO91Tpfc+Y9MIuaGy9Q89wliZ34j4
# DATA ugWd1x7KiuRjqneaCMf+nNaADqRmblSqJg678YVs3KH8Vzl2t2hXI9e/1pwLLs2fKpRSxqB2Z1X5KzOfTsVZaTnFA59HbNzu5wJ/
# DATA vojlhxZUg+0W2ngJqyW6yFNcYHRnaZVsq6/t4GI8Y3iwzkoabY7tqRXf+e7p40bL3+xJMCcAeCgMajE+4EXz5XicfVPnAuiHuGIi
# DATA 9lytk2VD/EMUVZanoGGo8GZPK4rKS7Q4aodfagYPi1xxCvwDfqmc5L8isxpe7oRMkWCsFMzZb9EZh8JFTYj480/U1W5jJFjMYMQJ
# DATA Js61qcPfVLOyaw74Ho3dgFbEj5YUD4Ji3AAUm1X5Upslim57h90u2ivZ4WFGCkLofElpDmeRq3lGpCueNqZifQ/++L0aD/F52oe1
# DATA cPWNbPGoaLgEWo1rq7vHA+TnTpx1GILEhYIYJKdeHGspEr3vEnQp7iECONPJRbh33YGx2tRkLdComXEobWpv4CqmIkzjwabNJoko
# DATA hcT7AmIHqUi+5IgU3Gwm2kki1STkJgbqYcEIh+dOESx3f0V9qUYZ7P8uMqC4eb0VlewZKqJUFuNvaDF2F/dqI41WRE+qSxq/qKHK
# DATA 2MthtUVoSPBrfDRiIHH1948EDr3TpcewppgMADHBgUd5SI5y7U6HngBDlh1230+j1sln/154cvGw/xR2PzKmP6FYLVifLzgKVGmo
# DATA Ej5BT/Gg0BGhADQsR2BaH5IH5S9smekTa2FkHXZlAjGSi/7yC9SGg2Ep3Z90e5hIg4wIls1n57ibCwlBnBA0IQwIrg5dnCg5gHbx
# DATA wNej4aDHJm68MRWvYNU3wnyoWR/3BwMTiw0K8wr0oUcIwdnD4B2osE+JD3T8GMIVw4VYC0doQ/zjOM8uXYoFPPrcl0lAgXeoJS41
# DATA RHjToIQp6vfTV15Rscl6i9q3TIzq2veH1nZgpyyzlN3FsGKS5PdifZZUIFCWYa7sesTJlD9z42ZJMc43haUOZ7ZA9S723YIbUG/x
# DATA yWGnw1B5RbkKr94oYSieqClrGd4RTuH/ZDeEXrvCOdcmxxFRR1Vy4/b2ztrtG+utne9vruOyIjWDE0KEjHF6Bwy2f3CcdSa9bJSe
# DATA +1pD/l9pfzDozdh6QoWZE3bmU9HnZjMpqkLToHJBB6yZh/kQ3Si2BL+sQ8inkNtSG7/sXLYyT6hH+DNeu5rJMbG1j9iA9znh1D0B
# DATA tvSphAc73lPTL1+GtaVjcTlJr4e2kVDr6gSPsplMO9M+Ljajav91bQ12XbRCetCwMt8QTxmhLt4e7ukr29nERn9m8Zf4haMtwwdz
# DATA q8pmM55fxxjPJ3FMGjIzfyEx+jOY6ymkexb5n0HIWRQ76LVZFnNanEoaYEb1dzZBpzyx8iJ2hl4iIJw42zJ9jh47EosCM7SiKELb
# DATA vDHt/hbXJgJccV1t8C9FKibj4FeK60HLHwPzXXDHe7v+zJ3GRkL0Jnb5n7uBFK5wTFKujWWq46eQ0DWVA0do3muyNryS2LrR5i4J
# DATA 86z6K+/pl0aF2LQLWJmnIny35YNM8HaIrh4YHu0vd7DYXSglvEFhwU0m9Ix0YvSdBXX5R77gi03N3Xtyp+n9TPM7Rf1eO6/qv1fP
# DATA q6v6xwq8uPZae3/PeaL+XmI/Od1YnMwwqsdUmM8wMOJRcrH74QmR/0fsGPETxENRrgAGT/3nQYTEbsECICNshmWHTpxpT4lGsoTR
# DATA O1r93/D9RomXYM9N0TjJHnQzveiATnSC0n/Dx6xZI8WUUWVxhih08GooPYuK9oUnPCrslpxaLCV/Vty7ett4XkWPwrnyxZqpxSdN
# DATA uILS1ZAo9DMI6ii0hFhAvCRoxnzxbbdNRn+8dr7Df1w9/ztx0L+nYpupWyjkegDgOhlPqM+OhLOqsCw/YNqP+ooHexU8xW85/jVo
# DATA 3sS0BrDKpuMeJJJ7pTtgR1/jjaL1GeQIFjPkNOA+ANn5U7oe1PVB50r0rwaTulq1A3xCKKHCFTbdR18ZO7dSHlFIuxMfBBDmBufj
# DATA vqQZiTkMoiOh2ZL4y/N2ImASiuDU73Ifcm1OT7zCSJk/ovMOWtkKr9y4Fjs0OWInZ4UDlaySPJS9ok8CX2nX2KBn5CAAqBQltteK
# DATA q8wufBkBYJ1ngr7mABpy6hJm6Qtbsz3FbG07qe9e4o4Zqgs8wyUzWKG6ZFcKwy8tv/Ug+khnXy02JJj4iRADCE+EVDEjAMfFBlL+
# DATA DJ5lhD0dxEVSzPxs+8dJVXfwbyVvwGO+h6csgPiLPcbihkg4QYgEUa8Duk+646IjKeaPlgsyNP0Uv+iRmCfWgurwoiyUwTkSuBZs
# DATA oMbccbPxrcOW6iBaMwzy4E5Zln56YCz9/HN+0jTLvP9YUy+GmivcHQ6qjnFLp4lyHdJn29AL/cftDDyh67gpYTaXR6J0tLmKeeXN
# DATA 5vA/xPbJLrUxvcktnCNPB0r3etLuAwfeSVDtYeWNE6d9bgRdFzGZOf6r3Mht1/AY5z6nx+CFkMnVrpFfwEBg8vaLOLFZjDY/ugiG
# DATA +V/w5IrGXQGWCdPt2mLNBaV2Z4Gt1SKi7Hr+mLxsGUONPY2nkMzps8anSssnWEHojGcxJjHuPcjBbbvc+W5m3pXsONvuOYyvquUC
# DATA 3ukIlEwO9oILgUKcr8GbvU9inYjZmHnZHB0Rfrb3DRk4IoD5QHfoLJ3HKJ9yAFCY8BlWn7UwkKvF5EkFcpUk2AWJ1YVC712kMf7H
# DATA gRnrG/hwbEMfCNWei58ih8GP2mOem3vDAfhSjYkxLYJICo88l5nFwapShu/eM+BJilefP2gziKbTIXQ0K5GYTR+AykcIMkOfhRJk
# DATA gQ58kx0OgkznIJ0BIhFIVC5n4tLRYNCR4U49nmpZbdfjvSLmKtyI84WO/q8aNlq8ZzhsVJTbbdoPvQwtxYMHfUzZ2G8P8+PBODR+
# DATA 25jP6f1Bb3KirhvjTjU+HaKKKd3v9jtkLuNON+x8g2jo53VqJO7QhGl7odB1prfmU+QIX0gXl7ietg2X/GgHXCpHe7LhbVFbI8d/
# DATA nLtkIxoG74mJfpA6D28eQmNOctmi0hpN9E/VlPsdieEK8q+ydWUpTFL+pa7B1oSzgKogKOVLOcp6WTvPJGd1Y2Gm46UHLvt6sroY
# DATA aBq1bN2HjTvqHmiHUDjDg/sZ55GEjc2Ke+mC7wY6PfPMa+cmco1+6ug1abNc3CsVb8YRZjq2TD50ostc3Rd+djkpLVbKyaWktJpU
# DATA RfCD5+VgosmWUrKDK2fGcPphm8EQUvF0qZjBaMcU5ScTeBotuK5KDrbzuH1EiKRSR21kgTs3Uo+5VRjK6NHEyazg80YIpCyVBV01
# DATA u2H2Oi4UIqamJbI+S12Xoa4yVFEt3Q8el9+gF2802iedq6sftEcnV1fhId0TRx4ok5kdhTyqQfKNvqhiYa0GL/31nwwZiLhkKnez
# DATA 4Zrnduq/Unp0fDCqdQcmj1Sdvbr0r3CvybXREgB1482p2SndtBkooVQ0/Q0b85EwkLi0GLrboQvbguczc2Y8zrQPGv1RHY4GD0+9
# DATA n1UW6ke2g5rl3ha6uhkPN3Z6Ow92o0ETm9urBh0sKBp1PkeMuAOO5dnuYMpQ3VHXDTJ8u4it0/w7gvExVAhaig2nJOpypTdX20hz
# DATA UfiK/nXNYnaxSB9iHatEexst6TWF9xRwNE4vnb6d24fGFql5xJihA/9gGZQzu8gkyjFp5+ig59+AuQ9pwJySiZ2W33I9WUAHebNU
# DATA dpJOtyw42vCmdeu1M3W0TD7v4u90++qqNugfmuO2OiBIIobttRoJUEYuEso93QFeKxF0T/Q8G0Wu7knknT2FccgGuRJG7ws4hvHr
# DATA f1g1+1Vmyc9YZR1RriLwCndQhfEscrnQDmXvMN8P0B+7YtfturQBzBKdgomJfahLpZoxMdR82O330R4d3VJC2s20OoRdLvg5bq6C
# DATA QUqc124Mv0H1bG+e0eo388XF2mvsx8JDwcJ4ePxMgR3bbwqhlUvFsb22e4h6WlZXoAwDxBXGDA8qdnrdnX2j5yb0gcduX/HnoRaP
# DATA Wm5EHNbn2jCFrZYju+jiO2n6keH++VFWc+6cQ/ZlY3rtZEy0NJod9ATvRTLiSVZA39XWeNDyh1z4VtwvV7glm4uAsdbYHaGm9Di5
# DATA Ewce9zpS1tuy7x4aqc+UjYQ0JWpnqAhxb3fEE5h5S+pvzDPZBQ13VjZ4a8BdLhxWQ7p+HjKlc8RXzLVdYx1wJvZC+9LrC/W+R8fY
# DATA XoPB6IgSlZj9VWMpzAV1mb7Vdd3diKCuXpZDt3f/iFzoeHDIZ8WglR3DBupXxE1eCeVI/JyJKYXDqARcSMhMpQ46CmfEERCUJ+RS
# DATA +Qj4PlZCuAxiKRxUJeBsQmbNbc/1TqCY/S+oReKliqJeeYa8faE9DWZpVOTfAKdL1eD7vKrnr8tYwiCpUbsLK3KXm32XWyUsZXF9
# DATA dfFkbB9tlc0es7b9d3Y0bsRdXR/RdzwF8GFFnJPIuKTe8k7x3A0UhLFtANZeRr6NRSMw6emqGENNTCU11RoTM47U/+ymEVws863W
# DATA BSNRtatUXTQlgek8dvCuLwbvW4gp31Zhk3GtaRS1QDzgGbbgG0AlSD0HjguhL3DnAiyPqJ+Fxgvq9Uqee0/g5TATVh/dc4IY1ue/
# DATA wEg2lUzeYMzyGwuFyRh8ZLMVoSl4jiWNC2GS2qZ0Su7yTfppEgojwjQwqLeKlOOkdmwumORwX+2fJll71OsSjyW0OOc7Omt3rOoG
# DATA hPY4BBm+PRYExy5U3j3J4KsT5I7z43Zn8MDFm62FMAuu32j9P9JrtD7DZ1T3+T+ly+gce04PQJxGzSJ4PqP1mMeoC0tqQ5OIC6l7
# DATA GmoqQNitqxGB3XXhDWJuWo0AusGIFfZBEp/kQR9ksJ6f4SG2NRxtgfrQ7Y+pr7hHvPxh/QkTYELxxovag1RipxUr14GKS9FEGeNR
# DATA JCD3d9pP0Aqq/trJ1fZLfnaxXaHH98JIL0LQI4Zul2GIJIayfBenADyoC9F1ig2e4h0SIgnZRe3HprCpIFbrXxI4Qq53vAQVASwG
# DATA EHM1AzwU1w0piurEW+drCxOnGD5lChCEGwH4xB2Az/s1ovAQDnsX9YQgCj21hIcnYgnsRoILm4olevMbi5bxmiuZk1aklLZgK7im
# DATA GK9s+uonfo5hNGnPqEt08hRG0wvlD5mSO8TzKFdOfFNI2nUC/+K8cXD/fQ5Pf6/i575mHswD0qRHBinXSfrhewz3O9nDiuYEMzIN
# DATA tjVC9UzYnFg2nNeTa5cwBw79Z4pjuIGNIpfvp89/qnLAfspjhQdu+lpywUHjTQQlR+XOaLi9rCQqHUUjCVNmSIY6nAQsecIWlcXB
# DATA 1cXF88KBe6gd0CelEiUUb29KbFDvSsLeFM3AAb8c8SOO5tSoqPRUxakm7IgXWnKt34CabKcJtU1nu6YciuuJVHg+zZXC5kRb6l4y
# DATA gHR8L1mZQAk/HdjdppMqYybNUw5cMbMGeVFaloCGIQqWkaIRc+RDe6mOn5O/eCs40WIF3pSGl1/XJBmkM+Tm8wRpTYLpvU6VVMpo
# DATA 5O0RKhspZyqjuVOlVl04+7VknRKIIbMAn+UE+k6eYL2OQFoPEbCDGhGOgjy6x7U4zHrIb83ybrfPQpwPFQTtP4vE5UtbPq+qEP/L
# DATA QYkQ6n9+/3zNS/3Z/JPiXv9WiLGk/1qnf2C3OWnTncRX9gmLV+ueO4sQoFJMyeH9sQciZLEtNkwBaTQYxsAdFqu0Ot2cpN+ShW1v
# DATA 6TY1QRFMe8Xt4ma20ey1vSBuXrBiuiI2BOEnZ5sQtMrfcwO9kOVB0yRuVJQrUia44v8lzBBOEKeeF7qEisn8k0e+A6nthUHBrfix
# DATA SWxfxC//QmtdqKstPEsl+SE3wGD0PoNWu8rC+c0nNakCNXwGwSmqEZSSjjpQd0B6kNbTAl9+K+t9QjPHsEpPC5N8FXJM1aq55goQ
# DATA UPHBnjZzywPhS+ecF74MWnxn+tBWFb9hPFolNRn1ZGhNoZ9pnKivo7LkxxYQNQeulH1F3/Rk5c4UEzSvAzb7JLFUgLOnOKJKYVyN
# DATA OCTvfLmcZbwFcBnqKOrXNjpuXKekFEHhYO2qMeWEqet6wJ/b0MYodH5I5/lnVuCMJIDwtKGkm3R6zC203l7/fuQY/M94w09Y1Yy5
# DATA bblJECPtehzNwBlBBZ20BRbAZoMsqh3wgbIz2T+ZaWhDkRUPJsBzUxbMW8cVoJFopzsjDLJbMv+9m250gAlzK3bk7wYcGa5jj7j+
# DATA 8ahtIQXs7p1PyX7dcO94lOy7m4MRh90M4Q8DwETu75t3tggiehn+l7p+rlSB3ITQhX4O5+xEO0vFr0RxZHVcpCouuAEjjKSp9kSM
# DATA ApTY7OafdH8KKPuFbkHL30TQUYr9TTwk9jBeai5Iw0LwdCFGqSd0MDusfRhjUFcxbxgRi9H7EH+elQ7mm8ny7IlruMSvHAf5In8M
# DATA 1w/jvBiYbSocWylGThneK9hu+Dhgl0tTHEDLLwq85dHiCIhh2LvYF9NQDQN3pRdFqozioH1DOJX/Uf6/Lwo7qjO1uAxumHOb9bFf
# DATA oIeBNhP+6tmvK4lgrEXVng680zcAHSi+y3TQXaetIvw9I3INtGdlwfkqUe1z4vVZLuDadb3qlDePrS8tWRW+1/SusE8EAeiSx+lY
# DATA f27ZhYKtoth4xuQzXWm8wGGcCWh6geMfv/wZ5nvqTjd+K1N4VUcRMRqMgRFiv0U4ZA1VxS784IBl+INNrhZnRgKGvJAPzovr3rWY
# DATA EaKRKIwjsyKfFjMs5Zj+JsSzjhyWKDjmzMjlXbJ916zwmGaKpA+dZJqoRzBjKii5F23QRmyK1I7qLL0QJKqxDf6QTvSYiWy803sX
# DATA GKCy3+HCqQGxW4asc8V4aej+qNtZrbhwQlBxTHFF5lv58oJzf3bpEjyqJJcu6RrOw5TqFec4Ogha8HUJ+jrskZ//MVwhzHLgXy3c
# DATA by6rmhsuVZVF2/AAT1ZJPVHWzzx/wAnHGX0vrzF22XH2sLSyXF7QSRGI74rh9XlfwBbfvLO9892t9e3W5tr29nt3tm6S5p8b8qIn
# DATA rMJ3t9e3KIjCui31y5tvuq/8WjxwwUPrnm3U6+pH40x14/xvDPXu7DeurK4s14tr/87Wnds7rfXbN1s377yztoHh++nxeDzMoW7c
# DATA amZF0s212+u3TDH9xq9y++6brc27b97auGEKOxzWZNTLS86qmpXHo7V7rYFS1lvvbdyEnq29eWsderf+nbW7t3BpgP2YZOFA3lnf
# DATA 2dq4Yea63TnpkpOJeoErFl3Z5dVyUNt762++defO27IhWm+tr92kaqP7QjT1cFAxclE2s2ah3SPKGy7knoft8Tgb9SkA7wc48aOs
# DATA RvDUGZ78MkXNNWuXXkldhk7ljZTPK9QLtEbW3vHIqHQPP5nsm/KS2K/VSAICoyo77LWP8iZVOSWxLdV/uUkAq1BDSK4u0yubOOAn
# DATA QgwIAQJpAU8wRXzuZ8ozj38oaVleuQGQlBhJwb/6uZLw98vpvdG9PuK+vnwhfz8CLNUKj+vo3iNpokQpam5YyS5lQ7IjUDv+wTZG
# DATA Yekcm86wfYoWbRgcmiFq+DdatfLs6mpt/+qqWNnUtCg8KI40cjyoI1nhpG66ad8vu/A58m73fWEYxEOrfSMbjTezEzw5P3ww3pzs
# DATA A91+W6DqoSfWa/wJb/CXj6TL7rDv4rqzF6xjdCiZF5Vk53TIfwarYk/sZ6jyEwdIAi9WuRcfUWYBVgkaZLlHCCWDkLEfkafxx8+e
# DATA krKa9bYE4fQ0nvBUdubhy5qxaZ7xfju/1zcdaqZngugKe/pl2MPb67e+s72zvnar9dbOzuY2fQlL+trq6soCVbV24x2ob23nLXia
# DATA 1u+3R/Ved7+uJdl6++Akqz7I9keDwThduP3djdvfa91eg2/eWtumb8ggOSKdek7Gz9b+BMR+sX5fWVq+Drsbzpd1nkh8QzsOyG6d
# DATA khvhiiBquIjV7AD+GaVpugB7aDepbieR3o0m/TrVVssHB+8ne9fRZsjwJ/gAKGLzlVdKcL8ndZQj6v1sXJ/0uw/1IX2JTUCHSfrf
# DATA ciQQL7/yinz4cvJBAlfTMKmu/whmhlrZre3h21deSa2GqPMnSbU6u4Oi616A/589zA6SurhzEVtGPpK1/Dih8kn1CGFBs5MBCBaH
# DATA h9fTBZiKPXsWcWValFa85APRaK3cqOQ5P6OPmrOkSMFBKof/etsBH48GqYHEQYQMRsSRb4Nm5Xnoch20qqZffgfoHyX1IshKZH1B
# DATA xpM4zfyUHEDQ4+MRyukxH2k8D9XFJU1BFSSa1H/yPlZPLgyLg1evXKkk1BU3lfpJNm4j9B2MWH3Hrg5qfHAe4EIblQao+gVqlzH0
# DATA MEnG6mN0i0Dc4pdA0CQBHAvxNNhFtOfE4vLyvIMWhQJa1x5544cHM2bg4BiaLNHglZHzQbs75i1ArFhJRcF2T7LBZNxcXpSO4XVo
# DATA x3A6GbUJXQP4jHcI74h1Y3AtdNo9EFEtpTRVol0w8YIVNbWqgHXVFkS010bWO0Sf4h6Vo4Zi1LCgwVhR1+6JpaPAS6EAYHX8Jj3R
# DATA mD1wa3UPUQDJpuQpJEQRKJnX0Zfg4BgqqA3hdtO6fVNLcJKwq4vJt50ynofSt5vJ0srS4qvLcx8l21UpvMd4Z21XDXqYjvOlrCqo
# DATA m7F6Y3xfRIWftQ+FIVS5x6v4vzfX4fJJbqxv7Wx8Z+PG2s46Pa1deoP+BUkheJdWVJPEeW4764fNBAP+TTicYDCiqbOMhMqM9XCo
# DATA tB94D8JFUBOnpjzv1TbX32nhsFvjAQgNW/R3CTsBgkW5XOt0j7JcTQH1mthi/BLuc/RpEHCflryEW42cB5DIW9NZdmqoCeoYscrJ
# DATA B1zfu+tbG9/5fut7VxZfA1IPUwab/MZbIA85X4KU0j2ZnFgZyPHbnVvbEkWEf95fai1LgEy7A3sONzESgxrcWoMxuvyW8H4R+sDU
# DATA 5RgtyEwgkAwGxb+tK3NDrITXRm0Cfrzb8FBWxzEHHYTHEE5ATSOMr4++SIN+qZQuLb9aW4T/t5Rqzt6QM5iB0jLidzws1ZYqultV
# DATA v8uYUbydA2/5oMDPBjuhpvXBqD1scY9K8AXbMIB/UkSjqQVOrBOYucmoSPlh7hhnr/EnSAeHWTaibbbf7bdHsAsGoxNh0PV+w2tH
# DATA bdziZtzMIAxM+yE6FTsQgeiUgSF0P1E5nWy0X9guVSYXlPPjo7Rc2JoaQp7hrdArHabfXd8BIognsb5UW0KB6S2YpkZypmbrHJ/d
# DATA 0EvbSA566GeFkhX8Hya+JHGlXJ42k8uLi0gMu6Q45y4AEb5fAiZWGTnKu0t7uEdXFxenzxZfJgxe5EiGWlIVmePOtggctvCxgT6Y
# DATA vvRhJLM8d9wx3ZuIDgNu0byXZcNSbdkEEbkFeUFd8mbnkZfV/JAg/v+QWODDX3FOYhRwMMBv58Ym+UUh3177IbCxBJAEhKnCTZbL
# DATA kvTlj5IQAInsz1Xal5Diolnkd5z1C9kVYnerbAtSnIgSIdAWWTK6oLyLzl/QprhZXcLzJWxAa3wwpN1P/mbCb7R6g8EQPck4dLCS
# DATA IGPTQssQXr9OPOEsvd64l7fanc4oy3P2ZUlR0mjMllqAriZky2qhrnJwMOiZSDw9oHjCGlcBoQs78ndksMxNy7ez2CK9VQ4pZBRX
# DATA KzmLfXKu/LYDZxjLAKZi4n5CrMSX/u36tWPtcqZUKZyhH4tEtBcbSgTGKYTNd5juNuBacJ467GEwDyhqOFOsQ2udbWMdQrdLwiwe
# DATA moukUTA11Be9T3oE+4fisxyYw5TzD9HjM2ng/DqKpHj5yQNyirU7oMJTmTO4QM36G75+5myIld9aI6j2v0m5U0MSAFJyapU/mrRJ
# DATA 2X0IAqyyx7+Cb/DqMQS8nJydKcF1dXnpenKunSagOJ5K/uYfLiU/OLM7cg7tvVFqsNNs+Y1XYhWhGoG5dD7YND9aSLOPvOM3EG4N
# DATA w4jAubm2OCWBCklXEg/7VKvvHiWUGeUJJjB0sghJ1OzPhcPmY6HuWetItCfj48GoOz615p9YWt2r1dUVNvscpmZ29aFILYlFz8UI
# DATA 14Z3AkzegrVh1Em7tujvGLsUHbuCIsLfkGI6J1WGraJYXV29vgALtDCj9VhzTv00D2a8hW2fmT15TlUO2PqT/EPyg/q92oOs16sS
# DATA NhRrvkDY6vWy/lFWd3G6X1E9ZQs6EOYzV38iPXCO5+kwI91yHU5Lt28V6ObtfQyBYMENemq9HCPjRo6Nr0xG3aS5urjKL+V86AHU
# DATA rX2/sngtUdaSM71lzl8ZZT+aZKhvGHXpXODMm7PBkIeeiu+y2SiXE3efnIWEh+YUaJ2+yvKE5ITasvy7IisDRUYZeeMeA7kF3vX9
# DATA TA97xpaBM+1tmTO/AwV7wl987IUtgkfuaqjZlbpN/60vW2hWKPh6OOreh9futzOmB9dueeZ84LarT/JRHaZvlDFLUT8en/T4Paz7
# DATA gIJ5zCcZspQtwr+HfZTU4T8164NOp3UMUg5M6veqN1hyrqIevHqHzWHAgeT97uFh0u49aJ/mwVdbiOM4ykbVzUGve3CKCsjuwVgC
# DATA jKoPjrN+9WA0yHN54lSj9/EP/iGpP8QJQCf+un3ODnpdxBABgay1P+icsvZi0RyVo9HwoMXqBBbh4Bws5t57FCqmvUfumv6CozON
# DATA gaMuEgMXP44winv3aqU3XrJICl1Nnax/iuGX1+Mn2Dvv+J86n3o5sHheFxbY6Lmx+e7V1u31nffubL2Nd5ruYqs7vH+1laFtNU/t
# DATA wjfu3P7OxnfRsExtpx3YneR0mu6Puh1G5cv6RI6gilV4IYyx9RSzrxMjbVfRGgwp+9WZ7frXz8boElPjumtHcFRgxUmXqSpK++1x
# DATA ei5VaeCfM9efDstWZTTwyRJ+4Ga8ovGKPKD8Tm3jPqaswv53Kspf1w67mMOzVIZiOXragMvqLftFFkC3qkIBjhwzDhub9682OLka
# DATA hzkoW9JTzpJMqasliYvkH9De1ux45rmAQg8i2wQdUKUjVswsKrc5AkK93A2/3fMAqwZD5S2qvmf1q70jIslnS7HSuPFkC3LeJvlB
# DATA jmhOeXt7aoQjA2pp/2/Kt1fNt7iXI0UfInfZ7vEI3HeU/5nexZr0xjfbXdTe3jz4pTRWscx34GE785hV+Jhx3fjXn1C7nkIgxDmw
# DATA ExiLzN6XE7V09Gd0ZlS0EKXMdmZJ5aiSApeTtIU6hXATcraq2cWioQ5yxp5SMhCe8aqcn6ezxVdbn1UQ0f5Eh+gWYfbF0mPo9IZF
# DATA 6THw1HwTPsizkdycVmUr0M7y/ZfJJY1IbJHTLE++XYcnDXmSEM+zpTRCJKOCsBPxk39CWim0xD//sQBQEUTVLBdaECXb6FHqY/1q
# DATA ul4uyJ6tPoy6CFq1sj8kyZCWH6Qq4JBH/ZUldJqaoKrz4lZSuZFSbuvcDxmK9ty7jS5yI4mRMUyia4L43KmLbpH8ND8Yh0DL8ji4
# DATA QiKum1yy0E/TNECZzClKPUxkrnJaSOnAjRY9WbyAXtgf94h836NAt3u12uV7NSXPCeklPynSKY1HCgMfqeRiGtMgh65Z0h3lm1We
# DATA drz4BMlKSAYkPfrQu5zyxPmJh7UvukIEsjMeBUdJ91cxA9a2Dt3JrNnEI4DhjgHljivWgyMbMiFn5wQ5pPqRW7CHtOzyJua43FU6
# DATA FecSVM9hERfDr9Q1W/T10YPW9ArCM6nKIx7WmLa9rvzbyWIkc7DfB/Nh0DuoID6zFzjrvzf9KYzBU9dpjDfi6dk1E4u+umhgW6ro
# DATA mqd8Zs+o9aU/1LAGtSHZEV2v05RtaQhpdM7UveAIAeoTIwME7cd4aoLwUMNqJIvoKmINFJ6cLzhO0RGmXhypVTszrvXQS1KfWAwm
# DATA iDBTC5F9G28suqOYk8Jkz7CtHpEBgKxHpBwFLuojtjURZCAhuKibPEaywtw3u+aexulUHVsounNiqxcOuuJJg4EUXbbCV6cLWtp9
# DATA Ca8QZ7ri35UKmBDh9ojoWsFvIftYY39e57bQo562xrK2TsdNB9Q+Y8G44aXn5kgUj2VyHO5DkR0Tu/S6R8djJRpU5LpqoXqrKcHw
# DATA 5LwHz8mBD7+rYw8wMINd5AjwQRXOxgfiWFfntwKsJFOBHRhMxsPJuNQeHU0wZMAOBA/8CCQAicPx5EdtNOmbrxHgbAijzFpcr1gZ
# DATA UdWr/hSXgqUrlquybwC2qt/h8usPh5gxfAZvZk4VWmV/7nLMfNBQRNLdRYcTFyJPxkQrhXbyb7A9lRhH2szHHRhnDRWFw1J5QS8Q
# DATA 74ESydmHbYyQRi4qSNxqbZWknujS8DcU93lfF/NzyhjjEbbcFg3NNATyZ03cysMxamgi9m5yRyn8ZDjQ1GEfFaso+FSqXaQRabvH
# DATA wJNy7ZSjGqUIR0jpH3/MNvxnT66rkTHX5+TPNKLsg/aow/oh6bFq3bxTBx4WlAzglt+4nLfdtDsk594f0n9JL0HFKRbwePDAHo7y
# DATA 7NP17dJfNBH8F1I+fklpUibK+6+T3RcnS+sh5T6D6icIRJiLQ6D+5eBIcKWF6jl78oo2iwyCq7IUAl7HLWujXtomv9ulYez5m7g4
# DATA u2yt8TdVzIe0dAVTWun6Xlyw+31Cd/PH5KHxj8jbPf8oOjClKZhzKxd1qGCnhp2AaZ/SDWvNtT9FmQ/MqA0z8xpvDWtPs8KNRbRw
# DATA DO0DpNMt+JYHsJwWz+jWWpXyqH74/KeE+vuxr+DoZ6ztI2mxFtIS3Vhz2QhgnyU36Tqz+jzfoU3Ex76SiDcfTQMcQ74eUwveC89j
# DATA FR3E2si/pmdntW2yOtXE3e/8HNHASsvXKsigLpaD0CQ/Yt5uREKTg/bgyI/GXG8lWVlBQdwmYlYuL7Xff3D/jdK9zuXyvZr9D9Qm
# DATA FEYGHOaX4Loww42bwY2e145g0wyRW0LfLpmrolWuUj5p1h36yyvrtI6muCxZvnYZfZkUmNRybWWltnTZKOct3iV2L4n3v0NI7U+s
# DATA q8UZrjA9rBEcXh3jCcxZ201a8uLtK93XHwUn8npye21H9txvcZ+jSoC8t5gDgF+KJSOma8r2jHT2EJidB3CtVFV+J6bR/UMZQvzc
# DATA Fg9HfZhIfYG28XM1BHj4xFWEPNHw5Rc6dOIgFkWamqKs1t/iPacvS3OAhKfGP3t55KzeRvv2OWLQk1YL3VRzC3RKtNDUQNTmE7uq
# DATA o613+zn6iqac8wGuaBvKQYOvuJr9gmwnRcYjsTXPYTi6yYajGeaidZL+cEe4Fp/ZxiL9pW9nCotuTDUIXSQDi/x4gWrUMlE1BXvs
# DATA /8sGpSmcTKFJwDHxsL/qE4rTe4xHl4o/xRtbw3G8ALDy9cSp3iIM2vag0l4wUD3iEyoB2M8oh1Nscn/Gs5rRlAigBUYJoSFFBHNg
# DATA yyfjAc4e37GDw8O0wNBMpBA5vi/JUwSu0L6aBfiKQhuJGn6CfAiGN35sY85/Rk5ukUhFD0YoBi4sIS5OZulKcml68q3dvbIV60Nj
# DATA xssBB9gIJa/5XALEtcHH6I5Gw0Y0FvHvXqAf2is5Up1SE9ywsxxEXMa1GkEHrlaSt7NTdiLHWALy/XHcG80k9tNYnGzYJDp1lzKu
# DATA 0rXAZNxi+InAWBvZ+qewyT4lM4OeyetJMdJ5/EQxsqtOk8lz3s45TuUb6WNqA973xyVpDpn2ZA3OT2M6HB4bmD275POfocMsh/Gc
# DATA kjIEuhjsorhPCpOUQyBvx6UY0Kg2pWukNR1ikupol2a6sri4yGb3h6dNjbxEMX7s5U6lfaiLApw27zE54kMLS9QCnQUg/S1CQFD+
# DATA 9hwQrJ/ySaCH5HxLAZipdsZO7Xdc/erqinra7e8PJv2OvLjGby7Zn/je/jqWMe7y3z30umLIrN0lO34xHpqJ+/ex7AwJoTPU1w0t
# DATA s0MxnfYd5/2Sm/WVIX3IPOR096XmjM79mryJKEadcz9YPsikdce0EJ5b8pxXg2/Kx6wTs4fqLMafc6hRf+xvaiiFgEtun73YV20l
# DATA sI5fZMUKuxSJVDTZmT6j9GlPWKvyZ+mu6ZpGq9mlOJRYoiaJgfLPb+TkhllxMKMTN8EpnVaibvcSm/L8Z8na5kbFWZ+niI7BqKaP
# DATA ku+N2qcGuOErSeQkQSkE22BBk04/hVF0hYIscHOG0IhMavIXWKK13o/OwbQXP9FBz5H+h0fr2uLU3prOQsF5OlYQ8zDnRuMNX7jx
# DATA 9Mg41YKFuDI7hukvPPm15Nk/+8mWHN8xievAnaqPY83K9uXelZE03z4isMq9Qq1ipjUQ+lprN9/ZuO3ivsxH70z+lgiDb8CxA5wH
# DATA D++6GG+7GDinNzg6Yp3EmeWbjPoJhlBGmWaosG/PQIZ4WEU3cCy0skjwL/iIisKjK6n4WKNecKBSnQMNG6GHVDrp91A6zMeD4TDr
# DATA kHaFm8fUo/xXgMBU6KKs8isIImXHhhI+D6qZ9LonXXGY7g+kv2dpPjjEni0trl678upV6NBxe9QxD87Pz+dDiAb5Qjk78dCFC2wK
# DATA L5j17zP2PCFumyWtJxgrez8t70X1uxTO2dx14t0ksKhBnGT8s/uD3uQEMwYI+maVA6DZtR6d6Q0oJ6P65406rHIdRlGXBwU1dzIM
# DATA wMtbg37TBo3s7Isner9D4HiUVl6y0B7DAR0fn6bnDp4kg4HO/ug82g1+fXCcAWt5lo5hhyH6cnrjnZvV7bfWb90iJfhk1Euqh/k2
# DATA RXc06nX0++8hU45Tt1TnOijnBtkEYE7I132RFH5iQaZNnTMU5njUJZTnq8yBjsatYTbqDjp8FnIbGDOkKQEqJWIsDTHgj7ELU01A
# DATA LBsUYpEgBFR8a2kAuMbSazVk+V9wk7Fnx/EJxXc00ytLyyf7XJuC+IM53vk7HObdnRu4jmZ/qR6aqA0L/XVKc/Ms4PCo1c1R6X6a
# DATA VO8mr7xy5uDonSfVjvPw5pvnwWKuzFrL5cXzshOhlxfMNZ8YOTiN12rLteVquzfs9rO/YSCARjtbXG1fWVxeya51DjoHh1fbWfbq
# DATA 6pXV5YP2yrVsKbsC9OS1/Xbn2rVr2av7y4f7r712sLyyvH+1fXVlf3kJTWXzntuiiRVrjPU92ZTE+APHDv/iXxxJi6YVhvDip0DL
# DATA T7IT2DPVIUUU8bsMjuRYG5EwSIf7hb+9rsk/FKfjF4fTQhfGq6++yq+QuuFfi4UDKt4mBlq4etAjoNtqPkd/hnjZ/Gm7xEIgt0gg
# DATA lIIpdUgcEUV1QKLEj/51NO6hmO957trvmYErhlAs/pJibFUUu/8icD6LfNpULAU6RgWvEVL42mIFQ2PPCxGdFW9oCw5sHGfn1y+E
# DATA fdJ4bzGxgR5q/o4h3Rz+6ynzimkU7zfftRGOA2f9vTgtCNco3L3MtTTPLl3ib3cVH0N7rzBsoBGLGYhcgVMovf29ovrIGR5yDiHn
# DATA fezcxViOYIWR+1iKHts4g/BiF/3000/SDCHXpXHqkR5maMR+Wa5/Mx7se12FFAkf8HK5hghzpVHzdeUrlT3sjkuj2uD9NxYbS+Vy
# DATA 7YBs4qWyVwJeFdEvh8pcmUVllpYjjMWyy1jIDYG0B4845o7ycusqgmMRSEOtNXN37jmkPWQnXNZHNgrOCr8tOBX8trFcW1qqvSZX
# DATA Y8BFfPfOzfU3734XB3Yy6Y27aFdHmJBF5Cpk56XXMAAdewvko8FKRfVnfdIZTmMr4lxwcEZuYFc5Qwzh7pELI/W/rl8hGF9FZqSK
# DATA k9qo43/NM/HJrPO/tjXCalwl8jqzKqKMX141fhYwHSB5xoFaJutJYmcOU3/iWnODmDeO/7KcmDFNCUOkqCWMrDrr5Hf3LHcQSs9h
# DATA neJI0mCnEB3JuWUiOzCpmeKt9eI8rPDSTYeP1poYI9nLGCtTNgcwD2pbRCOR00oSfAPCa+58NDiq55Mhrg4h6ce6HFJutEfVcR4U
# DATA 9xXrhpC9gq8PBqNMp2iIfY7r6Jbai7M2pAzFNYzto71A2eVrT+kuYNge6305lILUvt1T4C7ByAiKr3hJxr0cz2rRBW+BGRVRLnrb
# DATA WKqtLAHxMqQrtj8XprHdMbDVaTuNMYnYs9rQIYYVIH+1Tl387qgQUaTppO8F5+6itc4+Ihes8MGDB6rCGL4C9nEvEhPhK1kjgWjR
# DATA fRDZdcUQrz6MmKaldo0vSrjP/xxZskxfZ+fJChJlhdsyklMdeUgvlRb+8qv2U2VR5qNIniyeROHhBKGzYdMRv2JSpuiCNg5PNOsI
# DATA W5cl+8nDU56Lh6dhdzn/ViNRxpJ08KCfdayekjuFWqzynMpAcSywuea7o14ephiaCoB/IbHQThp65rS8SWHH4vLgvuGxB8z9tMPr
# DATA VLCDACl3EWKX9+EE/qzhf1ZL5bIXkRVNZq4O31QprBzhOpzx2gC3TdeSweYuBV7bZO23YxArc5ENNoh5pRwz2QwDTyM2XCz2FpTa
# DATA kkK0BRxnOPf+ZAPsdGuMY4pV5rFyYfMuLC+2H7PFxHJ12EnmdFYPO90RovCUTJyIfE7qFpRicgTiLHE6RDyLf/veTsvJeIE/ttZv
# DATA bvBflObBTtSAf6v8C2mZnJIkjPvMTYYB5W5ubK3f2FG/gmQWlVg2CnxosuLALyeJjZuDSYGfoBKt04poYdg56YKeZJSywBS00oMG
# DATA Llba9YYccSIdAGaGdC/IQEvahj66rPa6f58hHG+7sxC6WbG5uGk+QjebTmkaMDJx4Sr6uN3zExBId3XTyjgNU8KNEW3Wo5mCylkw
# DATA B+Lah0qBFrAaKE+3vHxJbhLEXOU7bsT85dDWHaVNkm4wMtHNmbvAigeQTrh59RqhC++L5E+0HKAvlENRmfov4CXr+8rp7GEqEDYK
# DATA uBENhj0AGke5KwpyqKnU6j42x9SkanPnzkJENozx81P9VLwEO+f6EDsJ2gMu48ymIecLxagCKl1WNES/O4vC8sWgknbpGTQkUY2L
# DATA S3KrsG66KOf+cGL6bEdvFYUdUkmTuOylZjL1oi5kG4LEj9ZlF3YQ+xEpXb4gTAFrmXVicRM88EuORfijxCJ8Sa7EH0Yjnyn4kMaO
# DATA okmiAw+Ve/EJ5Wiwd9x+BisP9LZ9OEZ+st3rDR6ETngKADpGQmyYrEGvg2LoA29bcyNlR7lWoha1R8O0FmxoW17d7IGkAQ5W38Gr
# DATA jlUWuET8X9p1FCZTUGjnmOpGEmnczp2Emxzmo7Ew95kJjtiMTT7vnEUy98U2IUJj9AQB4aWmnuT4GfxTJ8+JiSUJlpzBOanTAbDn
# DATA wBpkndJu6YRXGp2WMZxbfm4PJqMD+8HNDIMtiJ5bT7feSyUtOEW2SYbad6g5oKDkMq42LsvROe3flu4R/2F2sPy2Ni/O5WjQwxyo
# DATA 6X633xFdF7Ekg7wmCy39WX/n9tqNu9s7ra07d4iGkxuD1kVAb42LDKlDuHIcUkpWQl20ql6Jl7rlQsX9kYvOjEy8hPgtYQ+ocdoQ
# DATA AOqZgiaXD7j6byV3MLZtfJzB/40yvCeUU8uw1+6DKCqqAWnxpH2a7GeIAJl1asn6/QwEdpUsUyqkkhQg397v9gihRLLncR4sPu+k
# DATA 2II7g+yHSG0J3Gs8EJrWxfCkBZVxlN2DeI3+1JzEKku91Is5ZYwblmqMDmNI76amKqe4DBg6rgQJ7WbqQ0KgS1qrqSrAlI4U34R7
# DATA zzxd2bNjmeYnAfz18p7aPyRjgGSxs95imeXO1sb69pz15XRMlR8YV73kKcZGWQ+O7X3KQE3FzQmoqXet8YAPlMqvbsoQpx582M1b
# DATA c33rMvdOhjrpFa4t+piqB5RQM6dLf5lDyN2A63vGVFolhRsdiOpuu3qIANRnK8sYfe3WhgAIUpfzeInYt/gK7KqF2gvXIjzF9Evv
# DATA W2sXMaEP6ECMvKORG7HTCISdjN+F0Cuuhe82H993xP6Jcv2bsFlhLcigeKM9XOt05K+bowEhAGyOuve7vQzd5PacK9TjUAy3R173
# DATA YV3eYQI6Y180it9uJGeUJ6U9LNcmw2E2os2HU4fxHd2HUPPaZkslHW8PqTVPBMKMEwGh0bmS4a5xAcpwEbA3fOFIv/Afc9nQL+uq
# DATA iSQWViNWfJFU1NTVJx8Ay29sTOfzUwK7CZrK4jaqF24D6udhzpw72KEWJS8uGPVPDvkTU0FDc8vIIMdPmcHBLTAcNMi4gEK92BDS
# DATA iPULU5NaVrJowdDO1cDr3/ptIdrCXctptoi4hCoEK8xHgdrM7ZQr8fD6vc6khrvYqsavp9buHxxHsiFifIuTDSmZJ/va808kWyW7
# DATA GpNvjRuWIKqN0gUVEeU5dQ54FWILDqCRwA4qQZ8amTlexAP5CHYfRlp8akWDKG/qAIzyqXqIM/A1yH82adWcqTdum6kVlJyDXpsV
# DATA BxENBVk6+EtlWrI/tUSVUsew1qGKi3Kl2yWISCBwjfUQN8u4PTriTKf8l61ytYrWRgyCk9bZvlandZvPf4K7bqqyWpDWpcJD3Yti
# DATA DsfSiYmqBor616RU0kyc3OKOLBKADOl55Y/LM7RPiq/Ge/rhuMQ3ucs+6pV2oxmFsybwTloVeiBgN9Q24ydIP1xQOs25Sfuy80Xs
# DATA cmRauwCB6DAqA28rQU2h7xpx3rBkny2zGdVR5XLu6RUsYHnl2Tt1kjU34Tt/4jxTUuS09MBF9W1HpqIUm4uXvA9ZkiU/RJ4BS2ER
# DATA 2+pOnQTpIU6wLPYptbzTBsi9HDQcBzkuVDIVRKj+Xpi+CFXS1IxvU9lLC4GIo/ZoowAmN9is5pxEtm25GC/PUq5GTiPuTGacVV17
# DATA 8TM+dd7Q2fP5h3BtPVaJzJA15vixrwiD3Z8ovhKE7NOVRsmNhJeG/+Pp87pWNmkcmolt8i6lcSkD67CNmrXjTFLZ4i4iFbK+NshG
# DATA L3/vphsd8vScaqmnzKz8HP8sk8V/yL6Au+KhZ0hrRbPlcQIbKpYPBpiNkIT33QiZm3Lh4WZStLhp0zl38aOXT0FpdDxXN5DjPaR6
# DATA OYNua/Im2HM4GdZICy5kGy3UuZeV5fmMyUojUbomRZN5XYQiot8m76GGjNgi7bgVdtXK7ZmKdUVq/UwdVtXnDmoj1gVMKZztHNF0
# DATA O9k27sOd9mijfzjAGw5d42ry28JXbJGdOgMxVDLYltBgXEkwnyfIvzbc4mDcRuUadIQy5UoJ6F3LJLNQtbT2T8c0Y4u4dFhlDWNE
# DATA XLhyeZi8niwtLq9eurRM+4KagUdXk0vqeYwE4BhFxyU9MUl+0TaYdXJSj+XtwyyhEC47NxN/USvsOabHxI4YnENMBIM5Rx4WThAN
# DATA KJxPVdBn2MjLDyiDqViX9Bo96k96g/7RN9Owqryo8XzYHuVZYduSaJ0KJZwNBW4Xtk+D/E7KY9JxmuU66R6NFE/GYhR59RyMLUmq
# DATA JS2hT1/WPqnoo4Cr06LlbC7rDbKCBg1Mx8Ivlhbhf9LHl19++U2cmIQT37DutTc46h7ALqPNwtJv8mDUJYilbn88oI1DgA0IIXEf
# DATA Ow3dyGpQ2YLDbZLgZV+16pAcEK1sJosLOq+oOoMDOOUl/Guw/8OmGh57Co4+SGmkXTijTf8QEzSITIunvsxUwtXgNdM47MvlZrLk
# DATA oqW2OfUzawSpihrJ4Kzz8pUQXMvr9kTjcQ2/Bim1vQ9y7GScsaia1mopZYNtB9kvzQ6626eD2g9PNQGIIowTNszdSKMox9KLbs5C
# DATA smJM9GNGbUv0hMEj2dzlKb3Sm7gfIzhYT9gbqZ9zNjMauP3odWsXJ1XeM0U9sMhcQNX0QUoosNbthiP1qdsW8wzifJYusfI0No22
# DATA 4OZpb6OC0lSSnOUH7SFSANhqnag05k6ZLF7U1GxN4TR49Lt9zcQbTm3YPkXQNI8SSS8jUGD2JLgJ5hcXESEFedRcMFAi6eZnavWY
# DATA TsCZtAZVtHw1bu5P6Qdet8eTcbeHGQ/eb03y9lGmVrN2iPajbzs79HJydbXo+rXQqeB0HB52DzDXF6bGe5+ILLBZJwx77R1om+5H
# DATA 5U91K8t1QOeVexWOhr+RzAEX2JAqszl8eQLn34Dhqv99K1l/eNCb5FQYE1HjARqOsvs400lnwt4q6uzn7FWFnKi6QNgtayGS3Bq7
# DATA XHFWlu6C9OF+SsSdAf0aUzfjwTFsgBKtv3UmyNvvr5PFwdLSEptSFgdXFyOJDNhwx6x90dYzyb916fh52+9hUlzLWtQGGbGLFhr5
# DATA rJJcvXJl5WpBLmehN1RLcYrmwpV8ADM2Hk36uBqdghzVPKM1XJqsRA3Fy5lpqTbJyFRQVuo7hP1xXIq8zmuH+Wn/oKTKwST2Bwr0
# DATA U4NEwQ2mHUGGpzGux9Ifq23j0F74mz3JLeRWtNYYrzF0O0EhVA4Kik+U8rUqHudRrPRN2o9YOZrOEe+7ab/d2Fyn59lo5D8X7qd7
# DATA QlgRaJJuo1mJ4NFHpSUM6VTF3+/2elbxmgZP1d6t/JwkQ5lkwgODItpA6PgiBkDwU/hJF8684uhJLLfCdfoHjz7sMtyCk5GvjpIu
# DATA ycsYED0N1domHpQ6JT63Xne67aP+AI76Qc7ApKowNMWHa+nqyrXVcq2TUYr0dDI+rF7DyCfsSg7sIyf3TaMtYiV+izrkQJV70O6O
# DATA SwoCf9miH0IrMV7rxmDSY87qEARfZpWRWBCPZ4/B6Bu9N06WIZrGwK8I+TZuck64u/RGu09CB1w6vVM6WNbdc107O1hHBIg6Rbl3
# DATA FEgd9SWUlvRGR61TLwNqs8kP5KQor2cMG7BGKbo3bLRnb1ba3Aeoa7P3hoXuPxzgronfbQU7y34VrKH4H/fbw/x4YB8K0pJC/yf9
# DATA ppswgfNpcKFmAY2ygdfGnirDN06Ih8laIvgtaluctN8HeZEvTASOoRzwzLrtw7xhdCtthx9NgF2Cug6y7hDdZ6S+g8FxRspCNbZa
# DATA sgVzR6BP72fZkFnlyMr32qfwXyDDgwmlUuGRMGAuKZgxaYRNXA2Yrhqo0t3t7VXYpViYsHnzS6jDZTrlYPvqzgix0Oi94ldkqd82
# DATA OgJH6/cssd2IRVeOU22b5LYm/T7xQIHx7N81pLlGN/8KVamF6uevHTuhYClZ6lhKFyO610+KEIp4ELbnuGcUFR2sVZiUoXvaVog/
# DATA UW6RFM0s8NFDYaONW9dLti5XtPcv5kSC1Xu2bwtT8AvCGFAgW1ErqzfHj6Yp+FMzExGZQEsBljOanTKt6KS6fAZMMX6wq3SRsMtp
# DATA yvmhqxZ3WfKp3kpG8YuTLwrZArcarm8v6k1QOKt/pPwOP59j+oweJ5hEyzkcp6kj2WYtoumcs4BHc5XUWENhxpZvCZJ7mhuRud8Z
# DATA gphOEhUKFJNufkx0MGnv50jtetlRm1I2Y5CNW5nZznShMWtVR/gUvEzhT5LShGXJa8ntDPNy5w/Il4eoJQj76OLhy1tTbn1tl6eB
# DATA MqdhGdVirwu9WP81zFnjGOWfRhfXsulcZ2coBOz8iuxlAldLSXcJUvrDGUj3cQ2eOkWkjEJfKqWPvCR7aHTUG+yX0ktp2duxqMtD
# DATA DgvzAPRwzUqBMKvSCjgkC+etpN5otw83A0F52kROzRdCaNp/TJ7/I3lH/AGdIR6H8/o0dmimqBS1VgMHDWvNeb+tEYoKjiXUIg0j
# DATA qW9tU4Cl6C0c8G+mmPl4Rzx+/rPnP1VmwpjjC+0x2hTkLO0SZG8CaECeLB4slpqFqdI5ehZpn4IYjZ1Cvcl065BpMvjP8mcqV4iz
# DATA tByVR5kCcB1lGhJAknHV6EZx7IMq6hh5leg3zplhng5lKTw4gp5uBa+hcqU7mOTYL+sxUDJUq5wGJ4pYQ+QYSqZm2yeB38d1xPxu
# DATA Ttc7LtySDFb8S7oMj9gw6SrtukdZPvbKMshXpHRBniDFWlxdPSeBAqucftC9m5Dg9BXdI1hMBsDkxLtAXr9kr1G0fH8qhFVj5f4S
# DATA 4S+D7Y5OgtZkUCAlxdsTMl4d3tUfjtoE+hV5XFWJos5ZJlSrxvPDGYpp4+5P+p0e4jHO7Rpp9+ql2Vu/jioRntLCGf1nb1qeqEn5
# DATA mvOOMDv7VGWafsyJ1qxbCl04yJcAJ9Tl8549ohQEWM1P6JlaBgt/FAE/qaLH6JRmkslL2oPHbuITp4PxDaZOqGwliw7DqcG/WrxF
# DATA vXLMHk+dqn+dK8WcMze/0tlaYNCUvgFeCP2Vy8jehDoD2yCv6VCyvp3rE8VK0scBn0YcSRcT21qKaXRVToaDByj3DfIc48aQtTpo
# DATA j9gs0c8eWJWxkGA5XSabk/0esGDE8jw4HkALStxUpsN2/zQR3QtGHdQsjQ7X0mXIZQvxHVlfTKRAG9dmLIirN8xEcK9YLhD2ZxKl
# DATA YzVIefia4l5NUX0N0mzSn+I7j7oLTPOUscmg4VsgKJSJtFww/aQbxPYq+OtOa+vmndu3vp98wL8U564f3L7znTu3bt15z92S4xjx
# DATA 1WpT06SXudhXolhfsk7L/pL1HaTzbYGkD9JzSS4dQeRvBJLknxQeJAbzYW9wesKRpEVR0N43J+3R+yT4p1uq4uT/+fDXxIioxPbG
# DATA px/PmmLX4IDd6wuoksAeqZBkI/FZaUeLnWZ1+lHXpKwTbNvZTVVT7AjjroaKB6eE3eaO9BM74GvlXEacED7wiRbv1tD/ju9hmlyO
# DATA DS9Et8tr7Q7jAfEBMYfIMk1zummzbnUqZDKXlJx3AiIVS/8Vthr7UlCTMeET+VXR4sPOevYv5HqGq82pJj5mF7QwhBgL/w/YAYgb
# DATA /RMl3Vi3i/rObt/P/kbYJpI9TLzoGph7YTdN6OuAINndUNgve3uxWuE6cNOTw231NfnnfWIFHE5vjMmYntDynpPuUT+3wuBpPi+j
# DATA LSSxQ79QniHOndVRX5HaSgZc1efoyXUPn58uIlwvJSWqc0hpkSkZGV77NbGiWK3jDNCHdILFLxFB7q2brZaopAB0S0KpLykr5Yes
# DATA 8FHolY/CdhHl8gkQ8Dyp9toBSJK4uv8RCn6KXAI0Lp/QWCqJ8ZekFCfYOUp0gsGhBHUpIUSPaTvhLDxJVDa5Z09rYYMp70WDv66/
# DATA QZnqqVTKOekemR3N/op4JhSeYDkcy/9JaWW+IuD2n3nxB+QFC1WGFTKQWlgbdvIJb0s/lgE2Z1jPKDsCcQflh/ig+bRiFeRre9CJ
# DATA Hjp4mLD6WCEVJEOKsSJbo9B6PFoTWNGqAQWKH/y9SCyXQSKsRKA7NWJjddjO8weDUac2fkhAjhZ0WEWhfFUYmKsis1gRYQ7/QHwt
# DATA N+7LJW7s8xOKiPp0aJgsJxg+IJJUjxX0wEyX8BtitC+7IdxI0VXDLL4WKlK8LIwZauK6/aOmmNDKjhsqEWZft8KphEjPANKBnQUd
# DATA D/h3Nm6tb+MMB8yuGa51uUSsI2R0JzO1O2Q21spsuNeKbhTXCdgB8u4p0aSTv+w9JYh3+53s4Yw75/nPKkh1fpwYl3RNtijxRoyQ
# DATA p+mencBU9jBtT0a6UGCrjkUIxIyOccc1Bw7dqU0tmK7JUyZQNCh+bYkwylpoXujF9yyH1EzGcTikuOBPPJGJpgoJutMTXkVThcPW
# DATA FaFewVmHeX5E8MKPHN7NbApiZgrqLbuLXJjHla5TdZdTzcyMOVldTBsWtJC6zzkAf8/nw2b3rpgnCicUp+Pf3F2EV9rcMyEgnp4a
# DATA 7og8u73B2eTwnQKvI6IgR9msHv+Gr2fa8/8UAZpuCCNzlM21J6bvCwvR2puYoIF5N4e/QYImInuFG/M4PnPS5QQbdi24O+sBxAtc
# DATA zTURauVUl3cbK8vuzTLzDIcxWbz+0eMsC8w7YtJXAAmddFal1gYIxnGB5Z5nv8eXlXd6rM65jroZdeEht4ZogTvXiXe1ebg/sgbL
# DATA vys+kURNH5J2ioaW0EdPVD7AZ09DnlG18u2wxtfrbNQSTOPqpbqw0bhPKcDH5S2jOQifPa2gNkrr7virp88+Z80+S01Polq5sLPI
# DATA CMl8/G4OfpTxuGX3KyF+GuPJybYJ0UNP+yNuBKfyUyn5Bx2H6uT3Cdnc31gCxxORYB5D3z6jvFk4cE6XJCIESSJmlkQgVDZ8YPuV
# DATA djOqvQM2QYEPPP+xkoXE9k5qQ82nWHk5hYdRtCLOvdDGNNwLq3IIH01OLTlsj8hZ9Ij+rq2NjibY1Ca90ZogOLHNVgt48FarbH2J
# DATA InqrLZ+U0sEwG6kwo4PjAepFmoLPihiNxAujsnAgyTDGo3Y/x4TOBBGKPE5V2G36xv6bAUThFwUSqOTq7RGx1eQyUpWA9aoNTcbg
# DATA 6wRshX8fMfw6E7eU0gzlx1U+SpKlvXt4aj1wSBbChAYPJflD8Fw6z12bDI9Udl9EJO6Oq1ZqeEzMhFp165ECj69aKajRWGV5TVCD
# DATA ojr1HitXLNvHYiSuPLomnm5sqCodsCer4LV0Pv5SjYPfOpMxRoRSvZYGFMesu8quzCpG5QwR3WXVqorXvV5UQAVUFhZQLkhTmzEy
# DATA o72dPV68uA0LRnJaKxrfr7izJ4S/WvieF774vWwszg42tS+Y/CKfUtNIHJwwCHJ0lDdRqT51bLDTpnWMw1PNahSWtM501YnWLihv
# DATA zo1Yy5rpjJ7SLoTPqoS/Ah+2yarWTGlTtzgT99QmCYZ68KfXgYCy1RNGlTHbrijx6p41xNzLgjizFcn8oyvALA/Fi0DfCRZv8Cml
# DATA nZ2zWYWW+6IzhJdJVQH+vkAlTLPdzVE4an+glO9tOnmKXBpzbkPnUz738/XS5a2DLi8tziRCdL2a/aZSIqekFJJ0TbpGfjt7pS40
# DATA 05hSq/gtmtaM4Ck++1KW/sHSuUF7wV81zZEYwFC+agrcL+gjCzzWRDVrvBEvj731mQpSFvsYPUSsQ4zao/T0ZU85ZX2mzWk+ejk1
# DATA tYFdRszozbXb67daG5vvXm3dXt95787W2wqyyQ+8jiWbF2QUIY4GOybaLcuzpOzlAKeE4UmG6eVyh5VmKaqUErQN6bvJH8zCcLWH
# DATA w/DwZLJX2vEn6D2mkMbji2ixk2YR0U27pcHA85K/mNOrFKaj4c6DMnf6dVWSYM3n6LHF9DTCrRXU6OcCicPd+F3z19syqrX3e6Ss
# DATA Q2SJ+TDBCHnMwF8BKVi7dcvFCnMMmiqPIonGjARivx4a6DNyx/fh1/VxwSnj/prM0NL/aEYkB13A6YTGtTejiKYn4RyQHQQDoySQ
# DATA OLppo+wwmpsgNMw3m+hqEcstOSc1cBfRmTs5k6ewIygGRErx6eoP0umb05aAzPTygxa+zDgyo2YwM6bW54spF9rsAudRBAQmfGIL
# DATA +B7+Xh6Uhdh6XZxzaq0iyg8VOzB9mDHRy7pTIuEhFyQaU4U4SxEgxeyYElXMHfZFFtGVWq30ujk0Nm7Ji5ZcyXnsEgypJv2QT8zt
# DATA ODuJmKlJLbcmF/KA93qpPM+gYloCa48W4tlPHaLZhxe7eDxlgH1W8EVLXjg38pRFLZrj6Z3w9Q+2dYk5aqcbF6EDEUWBT2OUD0rR
# DATA AbZJArNdhCsi1c238+iJNKd9awWnkfXnFc9uZeiM+cxE/7ifylYME1CajpBcXY4QMJGAW7ENZGNpOyQjcJ+fNrRKMmsEnkMwO0V3
# DATA +8PJ2MHRIQ+khjG+ohjKzrgNx++RXsZ5So6QM8R1CvWlmBArn1/RNpumsHLya1CpuXbQXEd2anNyeufbrr7IMeuYFqrXwnPLHXBg
# DATA 1Kmo1Q1ajIp1BKVfM+z7iGU4Y6JcXaq1FvS8xc8vRFK06rgxbfeoUqVZ3IKVyitKRlVSDNzcM8Ya6Gun91BKt6T0tJ6GNIR+yJcz
# DATA umX06z4XVsFMIYTLpIrEtuZFZ1ASSvp91tc1/VSXtdr5QUqtqbQhKiVHpPfr8UxXKADBwK/HHfGQ99fWRKtZG1t7bz5hufBa1FaO
# DATA qVuETy4UK007mZrv5WRt/INh5sO5RUXUjP0SKq4avpShbUthArV4k04XyxfpgLKszNkHlYX7z92NmWvltDVzyTTxnENnMLNpYvqx
# DATA yWKXa44H1cl1NL9i5VKb2gfJ3GfWYBbDJvmv8lODTAB/19ibrI/yQ2nRyiXRIvraallnTGKLy0GdOt+ai05a50SYU1wdrPCeeUCa
# DATA MSz7C3LppETmYdSe7khNHCHoR2lYUblWnc2mPzNd5SBZF2PouvVeB8NduRJRRKrcpvizFFIAN7Oepr6xdHbGjmByBsySyMxHOu1d
# DATA 02tAPa8kTm4+q5jzvBzogWbl9QOxl3L+ULkH2T7awUtD/+aA6XQcNO3Lo2jTs305vC/VRUPvS3MxEDrjqH05TiXYnB7TmgKnYBFR
# DATA C6/Q2Au7GbpddLKBCkPO6kb7A/tdZO9E95n90E7YWImkSSzeL+HCz940f4a73K1iHcHxNjFsnHOFzqhmDn7l+otxC8rHwYqOmJYc
# DATA qenm/FB1CtITApjH5cpI0sppBhEqhKn35k3BZ+Ma0HdTszhxvvKpcvBsS0cM8i6W5Q4aiyW0K87D1ZQxxzG2ZiwPfWmLiUHisoDl
# DATA npsZV6pzbX+uUn6iGTmgp3U4MPs8+42JdiAX5z9SrOzH6NL8dHoGlSAdgL5PZ0n2aSPY0JLyLHbZxm+S2AfRdOjqKyRcDcrYVDLc
# DATA UliKCbxO8dxCv/uS/aocs3A0ku4Q1gatZ7XuUEuBWiOKBKcLhM/CHCmaJMIxDtKIBmYhVfVeAUy5JCrFhE1hlqaiADKfGQcqeZ+t
# DATA Q/dRK8VBZdMw6LkGK/isWPVB/loXsNl6iZiV7bjhKUhTNrE3rBv6PFwy8XopplpCgaTcWiBxWpXMlh4XFqDdFm2lVouG32rhJm21
# DATA ZAKcqE/25rNzuIZwXoi6RmhcjWlMujrj//b8p3B4P+XIqQLX0JlxRNQcUCbk7ZvI/jNUiQWWRtBj26f5ODtZf9gdl5acQZRM/tlK
# DATA 8nZ2Kn9hkgH5U2eqJZynv92+c/smAbn5OWu/lWyQKpOStnX7B71JR+FoUia2vJH0CbeFxp+Msh8ybBVHclJQ96TXS7CB2jc8fbXk
# DATA 2b+beO/nP2fQJwHh0WFnFRcH6mccL2/RZY5Ac9MVPv8Z4hVeaDX+6v9X/4PDtd/DqxZOT214+o20gUgrV1dX6V/4n//v4tWVFf03
# DATA PV9aWlxa/atk8S8xARMMyoLm/+p/zf+9/PLLeH6AKLIThgoXp/Bsle2RddNdBKIdZb2snSN0HqMSLNWWa68t1xYWdo4x7sMuSAl/
# DATA k/ExXA8EUSpBhQQs3T3CJDfHWW9IsYvHlBn8foZvB5Oj4wUqpOXpZOfGZpWRuQ+zNiLfEdeOuAqmj2hcwKfHwEtC7zKMRkJ/g04N
# DATA +paNCLKhAzfpPt6giN7YH2gnkgP7biAY8IfZwYTRZBCNEVlQRsZdQHT2WTdRQDbSnVnjOYa7yO50+hciNE5M58EP8/+A8//q1StL
# DATA /vlfXlz5r/P/l/hfOskz4avT6wsLcBDycXKWbI66+Un7Rq9LWhz+lZxTEBwd61L6N0N6WD+gMmn5unz7wwdjuxhyIQ+yfbbElXUL
# DATA 2zfubFK6vTuU2pXQwf8+K+1yqrycTk5D5ZjwYwjyBgKJAk8qgTwqw14QRyXv84bENxQXQA4fqtnDHh5O+gz3NMomOd6OpdHgQVkS
# DATA AwpeKzxJ/vqv8Z+a5E108DXshihSKoXSRt2Jn4GACRO0NqZP+8hKffBB4rx4nVJr30ROvVwOvs8PQBbIa0BXjxCwAirhOVVPPvjA
# DATA YcXn+uZysqRGJUWFMczdaMcGZ2VyOiU1Ict4WqKvk+br0arodxlm+nxhoY2ILImecZAO73dRBCnx7qpQeiOVHFitASq3X6r/YHex
# DATA +lq7erh3du28qv9ePa+u6h8r8OLaa+39PeeJ+ntp+fyVem2c5eMStoLzjzmArInD3DuDQ5Wa+CXWDGMyoBQL82M1d99OVpbLiEkN
# DATA OwPXTQCDN/okr6t7ii8Y+K4Dh6bbxjyF1xVCK+wb3kvTd5JdXvkgozCFrp4JT1utPezu4InLa4ijeLff/dEExL3kAd6DDTjeNN7z
# DATA 5Fwar9eTrSyfQNuUejNp04VdJVFM4ThWlEsVNkd79FTl/sNsJjicAeLfjrL7gwO5Rw+TUffoeJzX9LLpDsM2e0mfL/W0rFaYJt+f
# DATA SlFiJURLkoPjdv8o61xXRn3iBnQWMQekg+M7eKictqoHy4m1N80MwoIWTCHh8+P0IS1qWD3kvYlrVknUqW2YQ4v/qfUHD0oYaba0
# DATA mFxKVq5egf9eu7pK9xx6RNPRaCS7tVqND5AEeTprs4Ms1KDXSY5GbRgOi2Ug+cPIhwPMxoOZsRG5cwJsE6wDYdVrhM8arC2yFKq2
# DATA Aaf0buPuaR9ooE9CM3cWGXmwLu3T8alKQN8dCRsUW1D191zEw5pHXomC2Ve6Ct67Zzjn5xVaiTOZPWvyzs+dZRZiDVdSDTnO0pks
# DATA Gdx5I1y2BhFexMnqYaDr2uaGpRXstmEx30Hr3GFvMBgRAeWt0FmjBGKIOk9p25doMfWH0J0CCv9GcoYoqW20jTQwrUB2nsCGgoJB
# DATA S+rjsKHzcnJesdygkQhV4Ey3e0cDOLDHJzCSt7bR/4j20BQi+53BaIPJUpTcIsx0v0O6RpvyBg/VgTrotbsn+XUbMB+6xU8RdxpW
# DATA gX1cTBWmqTPdfTwOMoA9GAAchQMELYSq6peStaTTPTxkPG6y1hDuMpCc92HHG7KK6cNyIGN4FtUWriWX6sm5YyGVvsHW5b/IEYPv
# DATA ctwL+EKuAHlPdLNp3wPWDUjn6895K1mNOufF0P+pJ8cm/YryY10NezT6xNjz4jA+ZZ38LbicrXr0HW1qOw9P4oz7nXYrd4DYxxqb
# DATA ByjHX2cCSwNEWgHIt0dH9zljehPzTaj54Xnh2hG8E84NsCFn7qaMzOSAOUs0FU0wYUmJed43alzVu6wZfaPG7O4btXzYQ7muliJm
# DATA evLGG5iC7vVm8iqe8dBy02kPx5h1HPdjSfPGhPbWHg7rpHLnIeZ1xVjLR9XhUVqucW82j8qls6jZAgbRZ7jLbdqYDT1PcBHWbq7t
# DATA rL25tr3eurt1qwIS/sNGslyZUc8OQ8i/0+0Bb9wA0tNaRODvbqeXea9W+FVQ3zlSpfzgODtp88ih9VJRt8q1PENs6s32qA1bigE2
# DATA 6FtYWpjelCK7D5CmuS0hBcWUdLDbgRuIAN9Q07Y8U5K1treqojEujKDPgdwUBzVgeLpIZrp/z4wOskjIijB5S+xxpeGBKJfk2TRC
# DATA bM+TcVrZvvvm9o2tjc2djTu3Wzt33l6/3bp7d+OmW3xtc1McWypBio4p1W2t34UuU6VGAVpDjqLEHBecIy+3COvq+a0E01uf0pSq
# DATA A0jHDKhrLeOpLALhfvY5PiJET/Q50agoP7FwkMig9gXlFjc4IwFmSlxr/KtnvyabXBwt1Ee4qlHcnZq7h93xDfIQSZbgWrJGKsiR
# DATA MlYhxK+QwyUdpxJLO3zC8WofcFK8M7MFKrHdUFFy8vn1hb+A/qdlTv+fVRU8Xf+zdOXqqq//XVl+9b/0P38p/e8m8VFm7ZVXOOUl
# DATA QjUrnFuSKAL1iSNlZR2QwCh5pViBkFJeXVW/UBGk/h7kC5Q5AH3fet19ZTZCXxJVZJSpv9D8p//WCWTUk3F2MkT5jiucjOBK2uew
# DATA V1UrOgThZb2gq+YoFoH9YBdE8v4mD33W4B525oGjVeiz5vftN2/dufF22eTjRNTZDifj7CAWhCRh44yclt2R8fsJoxbR+/m9l9rL
# DATA wqjEQrXt1sb21vp3SzYCvAMJr/LeYkKnWIYjY0wspRu33127tXFTbhXETXEx0TxoZIbCUw0hWywpGM4WaargAs/gaal8HsWoX3z1
# DATA 1fKsHpmetN7B2+rN9dbm1sa7azvrTiIFuppkQk0Cqyt+AivtYLrgBD7wytN/nfxp9ES2SLSwk5jIchmgt+SqQEvR0x+ECzFjEVQG
# DATA Ft6utcCdVjqttjF7XTHks5L9tXdMYXdNSdVjDiuV7CAyAvUbB7G8uHqNQrfv3aNkXHZZDKIdjDqlgzLqw1bwkfwELn1p+VWOHrW/
# DATA Ks8zHRzdTdwUlRbPENuviwI8pSMoEVBceegYoSaTsbx8QDGSKH08QDt3ksxm6ezSJXFOUA5XFAEU+ludByfXVCdz/QLJk+KzBZRn
# DATA 7Zaaq9tr765t3Fp70znGKsCdg6btVm/zm+1sjAqc3G7/thcV79em00oQebDhQ3VzOHR8JiSilB4PclLI74+6HYJySPvoa1t2ckZQ
# DATA G6wQ9XsLT9lpG5Od4KnGtO3+TKv+xXIupbtr1b9rV/8ecyCYP1u16h7QL9io5ykr9i406YI8UDD5ZnsmKTpsNuqUJ0AjlmqIWNmi
# DATA 5GSlftiucHoyZIGQ39+8s0Vu7AzCof3Xbc8iq339J+bcoX7Y55gDpAkvQPqoXlFdcJ9CFepWNaRBHUN4UyPJzV5vqIxgpQieQJMZ
# DATA LIpbgeYAnuFvpZtTvxWyrPr9o0nGebTwx+GofUTMhy4MV65ulRDVuTV6iZc/0IbFFyE57sBeaqqx6Eh82W3T6n5rZ2dzW2reWv/f
# DATA 7m5srd9MnVtH62xHZltXVNVA6Te37ry5jmQM2CzWW6iE4yBMrE3Gx4ORyKSNJH0TBGogMwQl6It/7629u95a29zgmwbECwoYiJbS
# DATA MyHwte8hfK3ewayYkl7spt+rgvTyoD3qZB38i9y8UjhPtUX4f0vp9XjJzdEAqPVeomcVpSVPa4lbnRg0bI/H3t6nFSUJfQ3/vsFQ
# DATA dz1EG6joPKE5a1ARsoIFNPquRv/FctdQqwoSuVINiWqNlOt5pvVrhxkSjhlzJHDjQD5loJj8QBz1UxJ9YVOiLrrda3A3+Adr4ciw
# DATA pRquDd5X9iTZPxwj1T7ADrBeAdWuyOQ1FxGiZtJ/P2/u7uELJMPc7RIPh96SRUZVvz/onMJk4ueXm/RaTFnXu4clfPr66iXKh4T/
# DATA KZ85k3Y90i9VMfTsnPtSG2IC2zcnqLCtIX9eoucgDJ/raSZ3siZ5kXGWdCkObw+AD+aKyrXxgPVaxM0BM2emi307P/hAaWrp90vN
# DATA ZjogyzJZ6rhQTS+pV1q/sD6LTr01xAV9Zt0q4MW5yiSRnB304AyqzUf7Ecd+vlCizV0qN1/Xm1kZu5u8bETZ6+1ht87G8Lo2hpev
# DATA w8BL0n/1VLlu4ghENV2ODEBjBV1XzYoBPGy1yFRufQvV58210ah9Wuvm9K8gUuTlN5RhXf6tyb/wLXT+JfcjrKcc667dJHyG5XYX
# DATA 995gjfjcPa6nlylUN7u7tXFDhaaoykS7DgSnXCprlRWsi6+vsnRJ7MNowftobPtHCGWptVNY6it2VeRkBZ/x06hmii6HSgJlCB4T
# DATA 8/NwVjDWhZkGCMXfxgum5GOe7gumzFdbNZeuI5Uh/yUSGaDAflaSuBgjB4gAI5cO0BUOxa8oBythiYolqFDIkDZsCYMeTbssN9e+
# DATA u97aeAf/G/JTJFor0b+2k6Fg3x6d3lSBRiUGmcFkxSqvJu0IGnKVRfDDQQ8ItJNfQ4Xw8auyQAMolRhGHZoOC2PGKlBKf5BG7oOm
# DATA zT6xjjRy/1IpR40aY9lLshJOGrIXYdyD9DhkC4tUXiyLsPjvc9nyp8X6c0Gp22SSjaXeos1l8uHuEcRadkDpxDHisyppCMiNun+/
# DATA rHfmLla5p4AnsTj+l1glDyco8LRnaJNBTioEZyQg0MDCjkp6IEZaKc/Xecl1UK0yjGu1OgTpg0SdTGBebThG7kVxTErRHNBzWFDa
# DATA YKmZBDly0blQvuTaVdx2KrdyNG/rP33n8aIji7t+7caN9e3t1nfgxCJ7yzlCSU5nsoN6QoNcRJl6/t/23r25revKE+2/+SmO5XgO
# DATA QAHgQw87cNAORcEyOxLJIak4bhBBgQRIIgYBBAeUxNCcip3p6XQlldR03T9uTVV3V9976/6tOHbs2LHzFahvNHs99nufgwOKdqcz
# DATA RGIROI/9XHvttdfjt9KYD9coWNYW7bXifcGPux3QsT+BE70cE9I+vhklR+0xeX9ElK5IcKBTIwczcD/DUZ0StsEJYk5nag1DinEG
# DATA RDuQip3hhfAdWvxx1ehZHFj34gHs8PmczDwEZelGAcvBrHNJQcbNUTNMLG98l/tNMGYS/yRY0HByBMkZUsqx86/xWb4U4Us6xZM5
# DATA MBUoCXJjyEP+KyqprxwrC5QFW8EAiQRhcxbjVInBODs/lzsIdajqJNFtWOFocGA4m5+XrDgUxsZ5UwORbKVofp6m7zxwWDaGTqMb
# DATA mgUTZMtZjA5ToumSoGPou/gNf85LkUc2JaYZvVW650ZxzWw1329RAsPpS1Dsl1IP8QhC3B+vbz/eBPWAOmv6miDI2mWCxSkgxJKF
# DATA goiRdCFlT0nDwstXTbLwA6ooNRdsDSQ9U09Bq4OaQrn8ETxZb+CAL2xpeaBBpp5JbUpGjfJmA8K8ZM16s6LrVgNeqTn8J+dwr26s
# DATA v/1wbXUnMMzm6GIk25nY2yag6OgLWqGc7VR9Vb5jjHt7MmkD9wJYEp8yEHM/lskv7WzZxjjIQngI7J7Jm347z7MC1YyGgQNtAUrG
# DATA g554Nyk05nWdMMjForeaVRcwHIyfthxGEPKI+EPTyrmHDL+Ad0rSB5AjA6tzNvdSxEnp05gyDd4i5gLSqaK9qrJ39zZbDvC9RkyR
# DATA DpBYz7EoUDYJ8j5EpRm/QDyhmSIrUpugzpJ8Add20yuO8/d+a/7/HPV55WFA2fbf5eXbr9927L/Lt6/9/781++/26WBfnL0HYCyE
# DATA 4BTytLE9j4fj3mEPUyu3zRxH5IKnEzGgfIUCH2aWejYxrLt8hXPkSmPswf5g0pc/AFZTvCF/qmjgK7Uhw4H/MtbiH9TfAwWlH/s+
# DATA t7K9vfZg/VF9fQcjH1AQgURF4/jHhbeq5O7RiHYnzZvFt7zX8cZ8rTL/nRj4WOURWPT2++0kie7jcqStRu86KkWFGBdiiIPh+Bic
# DATA kZhjpdr6ePM1j+HEGtnKR29HfxvdWVomv0p2yoKE0bvJ7u5rb726+2xxsbz7bOlg99nrB82YWZhnxTObHlNHW6xa5+3RMSMwjzbs
# DATA EXTFN0YYcdGpSvmctgQGzyFzAUK8RLdv3wqaJ2bvILxJPVSFVEgPVYh7nUE7VvtJsdKHxMFsmrZO51ZAPH8tQHFWVLAmDgOPCOjD
# DATA 37bzth5UAkATWBdYfe+gNTeuxHLAsH/iEvwVHetQXjtwiYQclZibW39Dg5+Tlw5U1P1+wclMLlbM4jPpDXvzA/gm1k0M0F/jSZGP
# DATA EmPVAsMR0ysd0Vv8Ghps9xM18Ve0+t1dOpd3im/lqu8SVM/ZZaWtqlEtLzUlGVOqQTmQaLlC6pf35Lz0pasKTMvtRZqWSiwPV/Cb
# DATA joA6a53V/wXu+Er570VnK63/Vm7eFJcW3GvFeRp2SCg4e09ZgEMqIaOI4XAjXWpGFDRiyW1mAl6s3ORmgQS7fLbUuDPACOBKnjaL
# DATA 09HK23Bk33knDiy/q3AD4jUK8Dvrw8nbgP/jLFXwruGRqIYcWC3wGuzLN+pfVJjdwWhx+XY0T3+MuwOAHIPZWPJTauunZvcdWl4O
# DATA HszyzS/m/mxP2q7PkNGFm9FS0Vxs8HjR7ublaIvnE8oTi+H7jkQEi6MP+kPyTLGXg/RVqaiAZ2Cs78dTvNXe3ZJEubpVX9mZRrEl
# DATA eeZIo6/2zRT6CrilpRKbIqWXm0VPjY2yJMTQ7L/PdZb4GvStVf+R6K7xe/2epxK9B+/2BodrG84STWnf4837Kzv11r3H2+9Zmk75
# DATA ymmv2+8w3+PZNudWeiUhVAe4JCUFJMZMxyRFmoTlolPwYUYmAtQnXQmmGtAPpWQnTB/29Y2d1qOV9ZUHSnWk9IUZ6edNdq2u+zxb
# DATA 37IYt67BeiYMYTgLxYD8hdnrQ/CnNBuIKGU8YwOnzZns0VQwQcGMESSljqXoezVkHXizCL+W7qaJJ05ZLKDD5h0QXGiDRkelpdLS
# DATA 8hvKUcn2vMJqQxUalXF/05rOt7Hxb1ySXkgHX4vO9LTKzJNVEgT8G4ZYgPCP53MabhDLOlfqHWoi5QjFxpriL7JNs3h6xt0ElDiS
# DATA wVgUwKSxUHFT8EwqpiXl8aAXAt7JHsPVjUebG9uO2jbAWfzTHetxKXJGqueLQXXfjNVrcQimswGDBfo63MbsIdI36feca0pQxBnM
# DATA WBK0vGCPkMRdmyXuOPRcyKDoJFxlG29L0qSVvUTeIFtpoxmqyvKa5XKC2GBuTQ31wy4XBoVQQND9jp8JlxWg5wK+2yAA+qaj7sV7
# DATA Ut2Nxwi84lt5aE5lFU25IuQFSxDCZ0ESurV8OX4gBSANCMrckweTqUhaCkUb8LRPi02pNXDl9hIHcMwVlpFr4vijbloraTAwEo27
# DATA 6DnjKHWL1gbGhaTXIqHl+MGGOM+BVwmfEmuCmy0VG0tNy/lcYsc1qnD4A0/FG+K5G/ENg45+ejJE0YAeXDQzFnXkZexIAZ8sSZGV
# DATA tOu9vnoVnhcCbVU1gV2lIVpxkdUrsclW4N73IjxWFrAkeYyEH2YK+/jVuJibsdiHQ3PkqJlLVVFvM6CwkI+BMgoHVeyDqEt7VSqf
# DATA MKIR79WWijj4xlibTlpMVjIJTWEaGWpPF2yBJkdaM/7W1bTn16dRaQgtMQ2nmiRUamntzyo9qrwV7LePDiwyW7NVO29lurwK2SM9
# DATA ZOhshk1nSiGPmU71IQNsBj83/Eps02wIoxS0r6iAhjrDGKNyHOiZhnijqT2VzORQ1v4u33KVqHMzbutMirIy0iaiXoMl58Mu6gNZ
# DATA x13hrCDFuTBdcNJzizyM2qg4CY6gco9IBSMgTuzFoKvFvHNOnUgeFSqC+IHkqBLGkfjCXnzcSxL097EW01mMnRUiHHdaHFQodFFc
# DATA 4pYddZ/JCmT6XHq+1zmX61DbHThshTA9ahgCwEhacBLiswYenPRpQZ9R/UOzdVZJWd0cVqCOZDr/DiGb1WZgFCb/pE74a98YQKrB
# DATA 07mYwhwWYpirk+6EL+IxSU4BOkkRUu2WnIPzkLaF3m34TzehOGpQQ89jM7/E+M7K+oN6iLHrFSUrpzZTdjjnmk99lrh7POwArlxH
# DATA y/+XZqdZrNRJacni7FyaY0wGc7ykVGsiQvPbQUKaKunOxKRdUTiLF4f4sTw7pojU6U1P3ynT+1IZDUcFUb0bKuRJzUFvP7883Cik
# DATA HJL6vMqI6DogUSHee+xTgAfGzsnxKFEub91BAs5E7WS/1yPFN0TpAUhJbVnmpM/htsgVIDOH8d+LY89BIbSR4hp4xT5JkPSiBD1D
# DATA VGb7H1SWMo2p1McNNAs72cOgHCzNm3ta9c7jQGZiSGrK8Mdvz2VRkuIjl+oQtxv+qDAccMnlqRF/vEaFZg3cuKAItSO/Qidmv1LJ
# DATA 29TZ2XrPPfHLp/NsLCqTnFQo0oVkgfWD4gwZSi1Tho6BmRyd428XirCbWw2hcmzNHV17OZUul0tZQEBFXFscvg6wI5T5JCGNUIpj
# DATA jc7ndtwe9A5ACuFMb9rDsGE1L5i8TSbmwouwMJ/h1HNqOEwlaupBgvuW48erE8I5kphRUNEUmXJVcu4J7NjaktrmuoOTYwQ7LUii
# DATA 0UPXdDLRTdAF2lB8+Np1XUFBb7rFcEUBkdUgn5AJEGcW6Mjod3iBziKLGJWmjGdKHWHKKoRpggG9uXRPozCXXboezOlv8lTJ7IO2
# DATA 3lIaMdpJt45fIQ7Qm0NJHWNwQ0+E3MxlzjpVhMpkcK5qmqzgjHz2Ro+23JMBqfrnZt/YQ2Obe3K0cdVgquoYMG+dF/46kMAt/7/j
# DATA 3iHj+12pC2C2/9+tpVuv33HxX5aW71z7/30bn1dfWThJxgt7vcECBE2MTidHw8EtiBLbGE3Kgk1wTmMIHW0PNFymh0tqQUcCFqfj
# DATA FcjudO3xIfrbzSmvwNEpeeOBJgNWrvTEk78pkPdncBp8aTdADz4GMhVIJBnw8pvuF2h6Ec5dOoFbEIqm06UhFTuajvEnTtdv7wm2
# DATA 5yMhrDIAslalPcQnrZgv02pLBSmrcYUCluSpUKZnqYBXtpjIlniVgBYkYBnczV2M8ao+C095VYZK6Fc9W7Kpg+b4fqOLNQj6t8BI
# DATA jtpjxCNZVngkeMWEJBEXYE/UafvkkVZ22T7hptsDFHqDmfnGSnrD3XFtu9PxKLjuYnrl0uCUc5LpREpWJ4bTYLtFyR56ZRNmA5D4
# DATA RYMpTdh0PWNUpN1n31Cm1Qy1GjepplLDcWdr/LcUirlTxvkaq+MwmOqxWJk1WIXmCaYocXJkOE273xNiUqIXmht0lnBEJQZeXhos
# DATA hS6rWFoZTvFSy1lqYTGxEOqqpf8oJRmS0Q76rDNfkL1hxBDqvDR2QiyU88T99W0AWTEe8fFwsrBYStN79g47xXL2TQ0lOwN/oLea
# DATA 6vQvVcuUyI+c1i2naOtUcxUuyKmgJ2cO6Mn5twt6ksORkK4VdNNLtrMyE1VJu0qDSfD27VtOh2va7xqH6o3FYrr1RGUqSuEWNH+U
# DATA JXEypEzdBfzXIClQmD0RIwCM2l6tJQ7jzsbNKQXvYy3Ucg53qNmEZC+RUMAnEqVinTJoIsVSrY1DHHFRi86s+kTjMDqN1jUHu8kw
# DATA Ww4+EDW+vbWxvtOqr9/XyfjQjPsE2yleK567LRpwlV6blI0MRLqWESWI9ofLs8E5J+gw6fJ4X4KjAtq8kMwwKL9gtZOqeTW6jyxD
# DATA YqIl7PvV3h8PkyTCDAUq2FuFsE2GCHi+j76VmPmTC/sJwPDDLfkKx9oSBoG4TkEwe10QfMmXs0P46O3jvd7hyfAk4bhcjqJN2JMZ
# DATA 3pIaSnMwIEAeb+DzxrUa0yMFvIcPxwzJXzBi8QtGOTPPWdoH24fU1CAnBndj5ThjuamSzUQ3KjBvISuLCjzWC17SshrdjIV1EEYl
# DATA sF2vVS+Yh7o9Ye4Tjgn11N96lYnpUshXqhJgXQCa9SQduyvIutXCtPrInqUSTj3xOGVisMoa2aQJ778FaQAsv3uxWk76E60ETLoE
# DATA rCiaqY3UGr2OzGhci5lAD3BBcwg2a5hh0JI6v49g2qqo4dMBGvywyMqYH6qSS81ik/I8Hu2PK73hQn84AT/qBR0u7MHBWE4uxiAQ
# DATA KUNdU2Z23BUCSI/PUXajFqhR5SXl+VO1+4KaNPW6EhH8Rlohz/7t8+nUB4Xn3z/RbUz/cPXMeoqn0v2kewwOaqEzrBNBXvDAByQe
# DATA gTw3qgsqcJ4CyaEO3zgs78BEQg08vEDArpshqE47HdwUnVUGxC/VqlCa5fHA3hj0FEYz1/qC/3TaWHFV9iij+UXlBU5QIRBsLMRu
# DATA yHOJ0kjNwN0QP901KS4VGvPGS00yhNUodny/PYIsYq3hyWR0Ii9OCHeqtvTGomKa3E/qFihC9QAZqUU5xp/EX+tMAVUbtjagYZmD
# DATA KYpHeIpkjEz4eoLyLwOhJJMh/UQ4FAmGghAv52B3YegUw9uUEs+g7xe2mrIzYryTAcTTbScE3F+wEx7FkN/tZP8oMk4MkBDyxc8v
# DATA PgacpOji6xcfvfgQs0hC0smPX/wCckJGFx/LjJKxAzUPLvTvDwSriA76bewxIzh9iJl8WerglyX0EwIzfYLV/uHic4BvolqcRJR+
# DATA XZApBNxvhgB7MuhBxmJRoQEPFV18Jt7/M6a3/CcAMffLWG0PGGIUQIykjMMN7bS7x2gei/kCwlmZ+FOfhspkHtFmVydD1YPvf4Gp
# DATA j3+OiTc/ArQrMTLhfJ/iRmCgi87MKmpEuywQI2UoJPonQwZRgCBLuqWOw72BJCJ5CQiN4bhM8C05AJ+nNfU3kUk6F89jN0eoPFD4
# DATA WWYLB/HF/6IM0GI4Prl4LmsrnKkld15kcvkMEb6gYb/ETNHPARi/RK36JDrzlu95FS5C/88rkZmGmgHtBVX/ShQILwMyGCQ8ffGR
# DATA 7YyrF5dgFppLoZMIMJwCYfSgisV0zfJiQXxIGcdZKxQUAoZeX4OH5enn2oP9I/vEyKMNs1uA4X2OWWMhs/bvp6OjpRC6pUJruP4y
# DATA I6tJMu7Z5o6kB8OgNRwLO4Ck2DRHQT0qdWgytBFuFIqWqc5Tr9nd/7+ttLd/VBzopQaCqUNBWpUi2R1Gs6J1X2YVTlDv6eyKDisx
# DATA CtFEQwp0rYcV2x1k6cbhQKAnORwEcTlGV9ZGXD7gN+FesdmUWCFsvaA4pRZZAxkaC5WFfIkMvC3yQlRZsDnXaWh/FpX1u91RjZC5
# DATA 4atGsTIXiTY8hLIsQCSd/jWXClStW88LiWQtDlMyC38kLXg6XskP0YIV5i1WlJ74WTVj+kl1qWpJfC6NZwZPYeqUms9cinNpQTa2
# DATA tEQEwxBo8TyRpBQ+yuXBsIyqgRGmK1DXACIM+RDmc6XLB+CaiHsWe4jADIPY5RorHDFuzvHNs1yzndAbPOukrtl/Fiv1d7w4aZO0
# DATA V2sgoUkegWXOxMRHLqrJvFihXAewm9po+NMg5i2vWLDYVTqC4uELe7UVXZV5AECNvzatRxucab4pj1TWXXT1i/dOen0QfrS7n357
# DATA RjgwW4PnAoJNh2jTFZOWWtbpFNy3lPZQcm9YUcc6qcIuQ7YxUX7gFHg+Z7lv4UQaPKroe24hvCXopqXZFDMPSstp5WSyj1N+AFcK
# DATA 8WvvvXb8WmfntXdee/Ta9t+Tb1vQ66tRfYMVTTO4ZiHiQyQ9wsAhi6JQca3ROLJLBY0eCRhGEGtwTEqRBa1flYsQopLNYM5qpEjt
# DATA fM73CMHGlVQLinNZjmTUbiJ96UyW701prrDfpV/M76TWxhopddUYLbsOI3meufietpPWmOA5RYFaBSZxPY1cCepg3sJQBYfJ0imu
# DATA XG7TAa1c/ulJD9PnqvGWzNINajLL1YxPNyDA2C3ETH1yNEsymLOpUbH7ayGMpsKWckAGWycGTwhETPuUG0kkdPuVG3unZKQ8MHBh
# DATA pZDrrVI295v4lqw1aFUd52WzMSbkrI+VaTbHQctM8YtMIRjbjUoXm2Y9CeDDhkwgjsOqLNVVxAQZeCNYYtOMJeiI4R712/uCiQFg
# DATA Uvyd7zjefrn6ntI0M/+VCY4cGHPSpSpsZJ5XQ0FTTVf1aEGD7DQ089Wpbq3GWDl8RRUSwDDxltoUSd5TZaXI6QElnhbDdZLQ5lS5
# DATA TfIXOTTeOEAPepMWN1pycGNqaYh8yb0YmlkTPtAZNzRsiKeeBMXUki2UYzOK3iFPFfRqtD0ZjkaIknYokWgTulSJViLJvDCRVi8R
# DATA bebssmhZEmfxCEFrpTuVGMFnaAK+f6/izS01WmncUO7tdCUnFz+kDBWAIZ4XlFHuUACxyVRRz9qg19HjBg5w/iZgLnfjdd/vtIW6
# DATA Ggj6KdxdLIYDtgO7kuraJfclq4or3YrcLY9G7MwPvzrqtvsYvZ29S72Dj5lX4JGTJOzOnG/HI0MiNwDUtcS3Yrpy6toT0spPM9+g
# DATA wzaZfAAvLn3b8DYMLWBjGchVpzv18uHpX5RmFY5BrFtFcH1QcnwFyj3Sfn3NZ6zPULWXK5/kFJVJHLZV7oml+35omuTc18TaHMhR
# DATA x4C8zPmTM08q9o44t5GyXPChTtqkOYP071OPkzo3wYtfgq4xMjWjF1+8+EV08Xs4c+IlzkUQHAFUgBSW86CtB1RXH6HW+MuLr0Fb
# DATA CYrjP4HK+GtUl3/CHfjtTDOTopnIwb7De3Cr3z6FDB6knLl6nQpzjvl5ebbQW/TbHLgS6tK5LdT4ooOp9cLvll9OSpyALIKhaNW2
# DATA S5ts/i1Vo/LaQTvOceM/cMcib39SFMLRsqAgt8YJZg6SzsqVlfHhCbCzTbxTkEZO0fdaqyW2jVaraLwJJsZWm18pxErLTzD/oA6p
# DATA AZkk+0NOBJAIcUVazFBfKeUI0np2+x3SclLYFolPbJaFX2T1Ixsba74I6wbNcdLOjiw2VgFOZTiiwE+ZEwYtzyg2oX0OE7CcjPum
# DATA xi/YvTIqDrCVGYNQLmPYDET/nY66NZUwDA2KNfkO/oG3En2qhF8VwzgpOKkauzSZmd7BYSmZ7hEWB8CHyOlL7OaOdIc3Deu37TeB
# DATA FC2PUeE28pwacjhNvcuH8FWaLkuWwus4ZipAko0Fi+B/a9z+HrrmcvGu94i3cboGOtoov0IDlWD7M/HZoLKaOqS5jXowVVMNkhG1
# DATA vqG71cyaWk6+aPI0a7eRan/zYSqaDnT4nU9y+N0yAOAVdZbAX8oUoJT8mnpaYpWAeV9MWgvtHq0WUkCrBUyl1YoDrqfEblK9JFVm
# DATA jh90T6fn5QAzQtdBfx2Dm1F88W+4lX9Ku3dOg5BlhQS78ptRwGTKKucSGUY5RxGm1YYd/esXv4VKoDAyqMIm/0coHeqvRIISn3Nr
# DATA IDESVv0xvvshWvJQhhMyAYp0pUi89iElWgJd+T8aOcOxZZ8D7aItC+sEBFo4bdYgPIOcBgxSPKWUSIWlv44ArquM/8KD6pXDv2fH
# DATA fy0t3lm64+b/Xl5efv06/us/Nv5rS8O8Y6KO7pgQOEi778V/JW+KzUkwy73eBFJxSScHlvaSfDFgPmq8zJ7YYv+EMFL85SPCMPvi
# DATA X3x82ExmZGxjOK5TY/Fr3ZZK7FYynPdMqalkecGzvNwDwIre5JQMuFUL8tmOcS/Eu4tx5SdDcKCH6Gk4yLwvfdrJo91UK8aGQ5G0
# DATA uxaLGtnIipNvVJdvNxWu9P5wDAiqGgYIg9C1RyuldTPgEBS+qmdtSmIpftJLmQCkZkYYxjXYqj9Y297Zei+28Z1MZCcq97A/3CvE
# DATA 8xLb1fJMlh4hgYpnqdzwGLAENTt4XNYHySZRqxOY4Dxpcx9A/asbW/f9hMxQUiYUrZoz3xGT3OUDU2dA486pfsAl7UojnezV9cCA
# DATA BkVZIyLEx9w1aWaTlGGyoumgu15PgxnFyRX4aftJtxy0hxJcBzwIQPu8xIINfCzYE+QJaqKdG5Z/e0B4XXCUOc/TRy2wv1RHs48C
# DATA nBti0PspQkgZWK9IwRAIAIUZkj4+auYtsgmX7BQWiiW9EoaxNGl6Z2MD4CvfQ6Lett2iqAwZt8vHURuDDLfQdqeMPubaxXp4EJEP
# DATA Ken9j9E2wNxbhqGIA1/3WXtfUqxMWkds2AEEz1oIiuhbjnMZsiPzeoi3cZjhuVF3+iqxwUKNpwPUoaufCmGd1hzrMCV5AyvtYS0Z
# DATA xVsryqvWdCkoGQsuLp57/AtfDkZnGEr/XicxrBeWUSHFgiHjH4p2gMJAUHJCqTfuynDmQB77dvkAgobPlpZLd2+fx2HHRCgpLwtf
# DATA 3VjfWVlbr28BZmd9fWfD3kgUIc9iRJmHBpALvxge0tPpA74Yj+FTwnbTE7CQwvEwGLQ3XMh8MKQfV7EiU6qYJaTk3I+KRXkDmZXF
# DATA tYx4ixQrh94dZwiWCYTFgJc+DaihQpFxBAahan2UMRW5YnyC8EBGkRXIbSeIwY9LaqjimmYMp2M4CChEpB6kmAPo2Rx3bpG/H5Fr
# DATA mQoYj0NocsE+shNjisfzXAjOBj1M2AsA/rCYn5wHgQX1og2o/MOWHzNlihObHMCx9nOoZKPxcGo8sdmoLDTBXko00gYZHOaxHu5q
# DATA SrRi0MmaRiqlH14q0VQDpre1KUgHzLMDQCZJVtdTxWuUcR3gMqfuYVKRuVDjgakE9iEIMS8LS97tSaGYhZWYN2VKIZQzxYw1pZEh
# DATA 33u47D2/tLi4WCxmwydmD9DGu2ILCedKDnn/5shNXMwJ8k7MrmHLgU3L1ZDDdIVAgA5h566UQUXMTU2WnEs9G5Jh5uYe1h+srJJs
# DATA SWnOt7/h/S/vFigxFNjegYG6KKZaQArclZTscjqza47dyh8JCRB8MhrhYXlKI9JaSkshtYU2YO3Uls4ablpUWBSHXUNZ0xp3hdgH
# DATA ZwXpGlGV7ojSaSLbA6/oS/caL0D5h02BKEgP/Hd8x5SNF6O9wJyMe2ZWXdq1w4BDyMhUlyPCWSmwWqYxjzCjpUTB4c0aXsYMwzA8
# DATA ddLSouVA4HFRmXIK0hpMRwc5qVTFdqhT0U+UE3hAbWl5VFHudvWyB5Rv+HBymYPJVR9K3FD4A+2vYwnzxkIhnzXTp2etY2BYpQE/
# DATA BYZIFJUDY8AmZ/3rFacVYXgeLQv4DjrTmqfWANXc65h4XPpuMV+kepDH5/M9u0REuslBHcUkbhb2+kyR8WGMnUWZpynTThzeaWOG
# DATA k0b+U4bl593w89HMePrwTx4wpsZPh59RXgE6TYQBty9zlDC8w5WWcVyYerhwzp05jhYveay41JEi73Ei51Hi6o4RmYeDKzhjzH6+
# DATA SPH70+Qxl/Mkkv8UEkAJMZEk9JED81+4umntyCVuClaaJriD71u3k6wqcQxVmVPkyvOrhbAoqeGVTdaoFiSfdV2RTMXa+iG1JLjq
# DATA 5pvSmtZM5ZL7HJwRlk+kPxTmH80SL5CaHq092FrZWdtYb21vPN5arcdWoK30TuLwoxFB3GimLuZWP0+X3Pkyuf0I0mwQLJRltMTd
# DATA DQrXenR+0jYL8kWP0l+p5eDaKQOAy0mlf3u0tv1oZWf1Hd+CCLp1rl/wZSRu2mCkyxXNDiHC5p9990LJmHqoo+ZBskAN8pyIrnZs
# DATA fZF1ow60pU0zFtaRn9GNXjJTo6cIQssoBeEs5RFa6VR736anKbNOystE5zBw+1L1ZBzHApVd5tTVAInbyIhc36rfj9NxS/Mcmlwk
# DATA nDyjtl3f+uGaWoWvokCRRGL/R7NXmZChpOWLdvME4uDEEER74+HTBJXXo5NJUpnzJJtGIHJpPrRwml46yZCGdXpm6kuY8F2BIGWv
# DATA kloYcUHmzGOA5paQyYEIaEn4SKtpIB7GQVP3JCeyrc641+D1hC1lwUr+JsgWcwFwroA5X1JJwxUxBrnm5Ix1XesBNI9+NM3tgduK
# DATA aZ2zKHLl0b21B483Hm/TlOysbD2o78Sz5Qg0+q4TBS7KQHiPdzm5tlBwoCJiDNGrBkL0lCeAtiLxJTz7nSsfmRMQhIUowPUNTo73
# DATA lDoDLdbIRyIGRmMMNqj9TQUrIhHBR90x4CgkiCmEiGO4KDGKDTRGymwNHkeYbVuJ5NgCrju3VuI/iTLCsgRehTbCWFaeXdGojJl8
# DATA roAwGCETlK0iZFUJqD3ZHxlPwaztQb7MwaGG7d0U0yfO37i2YHKhRfwQNIq/JgwdbBnmRGUl/QB4f+lGZ4BTQo0mBChnF2lKwM/e
# DATA wUEX1TNrm7r0Ywi4BLDOqI3trETruEMIcQ7ouD0w3BUhR2gX4AqDTMKRIZ31rbUv3vKeiopnaCDSK5imPpACqXW6YC7Ce6QjdBg3
# DATA 0cOzpp70RQf9mNlC49VUHsYFnCmfR9YJKIdHZ/HpUr1QJ0x65weepR3zpwJSKR3AdK3H+dUI0K9GO4JPqgmBBUZOPpKvyumD/epJ
# DATA F1nvODnqjQCxdkBwR/Kg1WH8Sc+yFNotzFEN7hn6gdDOkRPryzceBDK8QxxFG+J5W5MhUotBCjnNBHpRXAJpdC4Fx1PZftjYU3Gt
# DATA Pyr5ezglfVpC+xr5aRlXhmPHVqna8sqM9iW3KEfO1ojg6SCjKZ6FxWIWrwsKoswwJXUXIbvwJbzriPICkPvTgPH5og2z42c2M7NK
# DATA EAXTZTM6lC4V6A9lR6VWmbmS7ZikPP7EANmDfBryRpG3r+mb+BLinu6FFPOkI5zhumvuUVIS8ecyK8zePce56C8MNEm1ZCzbnFaQ
# DATA lzK1caWXiPInkBm2gNNRynTqdC1D0sPc31z9Q493SPfSlEppFq57S8gPMye/WsP11Th0pbSBXglVrMUw6RxRQpNswJd32pYvvUQN
# DATA ZzPPuKGhGCxitVFiuJwg9owh4XovoWrNcPJMR1bA1Lr6Qb4MHiIy87Hde95zgi2avvNM9SfJ5UWie1lSDYpPBu0n7V6/vUcgK3Ga
# DATA PvpKjpPpampqFyZPpAbGHJwtLu0Nh33TP10dSTLKo+jlKvWzURUHvKbjv46l6mbqW1nFav+fVLI/D4CkqlN0u3PKkDAKZHlZYpoA
# DATA WAPn3MUt4ngo+N1w0NvHrNz8PEF2HQGgpffQ91QRIRCt8HKZeanYfv726dDx7N/qooFX3/cXTFFLG2P9NBCSjVzhvZ+xMqE0B60k
# DATA CI2f0iWrHL8d9rrPaIaN3JHFjjUWqITCyFSvrtx/T/kI8a5qKbBVOLnWWesIcy3cIc6BCa/dNS5JbtYfiuN0fn31xmadrCG22jqf
# DATA nl2jPVgtlq1NaREFLGdJJoD6YAsnjkTStCvEIHyqTyJDYKVYgNjsUbxZWlxUiBP7w/5wHCjWtBMbJJfVVtUKBqtQ6BaBNsoJkzqf
# DATA oi9q+aP5So1n3BS0JFeSVKWCLsxd2lD1TcSJhTR9oMGTs6vATdFoO4FQFEBX7E3Ec6wOBCgqMCF2R6DxwcylUtk3TT74i8WAtaFf
# DATA NYZpCNXVNKoEjlzy4al2FjZzgLZge239gYRvRc290veZpMjqrg2MYwTLVafdByMRi59gGkRESZwnDmtJKpHU6k6O2hNDrwBTzyVi
# DATA zChQAakkDkEVhnqGydNhWRKEzugobS1tmQwHSaLCuJadzilCNafqCuCstCofI1FFtKpFEGc1AMEU92Ipr9IMWF2iUDZ1KLeDCw0R
# DATA gLabrspwnyA/P/Ms21yj7SqD7k2ylYFwQuueVgXQsnHEJvNILdYTLbSaewgVR8PobHdAqxmz8/KYeOfJ6q3FpcXdwbmZdfx4KA6l
# DATA lFyJOtvgbjWpKU8E+R9bY4cLEhT3nKDI9JUtYbY+duWlAgC5hXdE0LHGqQmI+HkGocE3CBSQB8wuFcmdy13oTvYX8LkFTSCkogNy
# DATA oC4WzRQximr0d3BdoW7ZU6jhjzGYWPCumkwDDJXLedHsVpUop/xKiExTAq90KZzzAxr5BuwYbZ1STjIGWR/5LROZdaGEpEXpzs+L
# DATA TpYsftM6zGBupPax9IYyGVcge3cKB3tnZbt1v75ZX79fX9+R/Exqc3JARqdlqKfc9EbUYDmMdhzOUj8DVrE6q84AQ+zCDTd1lCpO
# DATA l56qqqH9rfM2CjnCTtp9Rsei7RywIQX3HoozpzjAvckeS3KXjMQImf7qr9oZPCKWIKJjyFRGypUEjgGCkbcHkTGIuA9rpbHiE9Dq
# DATA Jp4AD5TTVMPIQ2TOA4w6FNNMLUYKNFBKPBjGsyMsa1if7NfyPz8djjn1TRuQ2YZco303NSQ3nxrwErG95PDf7reoAW5ErtGsIllw
# DATA 1G/loejkUVIlqkD7lBBfHd6bVZw+r54BVVTN2FxeZzooF544L4bWzzn7gwFqaMeCtf6Ph7hNJZHckLeaHWMuQQfqpGCgF4VBvRxc
# DATA 3JTVkUHKEjcXk4bGKoN3t8WOWi5yn5oHFatBnl+d9qTrEWGwOSF/MpPvasBDLtUzxnmTHtRi+8PP5+N5byucsRxKX4XHBwwZ9wvk
# DATA nTsHxZvp1gLUX8xleNyqP9oQZ3fUKqxurL+9tvWo7oBv2Iu76riO03q392j7DUcJehCWg0Le4Zit0kPKaFpLWcmv0rbJaS4zISjc
# DATA FqmXUfyWhnB5lXNnHnZT2kjG9ZxVGY3TrKGYDgBqPC9ZTjEzsYozfJ4/c8rSCMbKqqyxltACoJHOeSoWcvG4rS4UU+NqucQAKflt
# DATA h+y1IEsgYZsUbtwGg5Av5DaDow56jyxi9jdyvVWx12kaVqqxR5YMrmQCVxBYikLQRC233AekvpjV+wFcVQjaIQYa5ubT8FaDa9lk
# DATA IbMMxZT17coXM9RijaNTjgsQnCKaBKownjoZ0EHbi92gw4yNXsCBRJ7BKxhJldlL7innm0Crg2OjTve5CkdiTFVszQ6NmxmSYcLm
# DATA ZkPmwki6MLlmKIGmemURAV1iJ6fTqdz6DU5Z9dJ+KcZYlW/b0EhpYBxaIs4pjdteU65crkj0JRHATJ9/X1Qv2vWwosnEk5de77IY
# DATA Iw4ghLCjIK+sZ0ylhZbXTddQyhZlRh2nzWWJObVWKG+2k4QdRyVBMFggHnj2xW8YafEb9TmIJ7gvjQOJmAadTVupkzP8k72YWs8j
# DATA J5dfRnHWiXVds2W2Lba5WsEd+VaFjP+OTFdm0WyI/o7dUBByHBs80XRibTF8xxoHuEYRYRB/lfR+1o3+Nrp7586tu7N4o9fXf2jI
# DATA QtopFTw5eqCI7hfG8Y8DYeC1ghEaUG7e3K1k/y5+hzKaZOnrIJak8shDTFIOmzXLYdOcJsdB0968KGMa0bXMB7b6eHuntf343vbq
# DATA 1tomhght1R9v17lvoA6hogXj2B0oi97LhcOQ3dMJgTHj2TkuyZLZ7ceLWiqWl/z0zv9pzTQ5VIs0jeFcdEG7SpaNnSEmNJCmeYDJ
# DATA HGhrdaKlwjDRuwHjRRnDRQcSHWrH3r6uzx8Fv75cFHW+U2ZKgFzK2PiIHNyYhmxIs8ENaDoQlPZKsMKgciJpTOmJOCOv11d5If/X
# DATA x2tb7mk5rQ2e8wFMTScPWIet7585ayG9FsxZmCnwaclv/kwctaqqzXjwCiTSsk+MKeghwRwu5+cZOdVSJxWSOedYOJ7zmBwsIXB0
# DATA x5MW89oWM9bEj0wmdlF6iWSDrjUnfeA984DLbM79l/0tocEE1DRy8SgPAdeZTI7HYxqIH1JpSPQBbHg/aXXgPV4s9zfeXRcL/369
# DATA de/hxuoP6vfFaImdDoR1LBX858F0jD/mXDoP5fbU99Oye6ZQjE8XOq2e3Nzd9wKPZqbwo21QP8wbQTE9Q9xMnoAojZmrmQaoWHK7
# DATA oppppJjjDfYyOQPTSg9ljqSTLXcK7af5Ek3lsef9Bdnwsld3jkX8TVi1Lm+lmtkelmXV+oayEr4KezFlPE26YhbFl/7pm3joM8KJ
# DATA ZDRM0oX4bLo77PehvogcCipz/+ltPiGL1tXZEq/eOnhJ6+TV2BKt7f/KbV/+1js/XziLXVOYRMqetjshy/SFGn3kAueMaRa1/Nkq
# DATA L297u4RdIdNS9o3n8Qo6RU5LPGk6Rc5mv5rdLvYy5prcRgs/q16G+t0PqfANCJa9zL6XZYDjwpVhDcvJ/3qasXCmAU8xMRpw8i9h
# DATA PLucGUlmCuRanIzLmXn3rsI+dNmcfNe2pQzb0redsDCV0Zn5ComuTsa2htER9HXsXwqKJz2Vit/D4RfSO8TVUhbc6oo6/tBwOw/Z
# DATA DvwTCYJBKB0pucTWyCll+Oy0Fktgk3g6cklOuBLGpQhhUsxd1Zkx19BzSKRlyLBhZHJEHQMjtseh0h7sHw3H0504769t1VcBwQJ9
# DATA SOqPNnfe03GUPQkPMIMtw7LKKKlOQkoYnREiPwLEFQ1QVqznJdqMthJw2lUxMop0lA9uvlCYrY0fGYUSSRrh7TJWORw4bLelpr3a
# DATA ZU/d8tI6uvFoZc1TVaLdOj+CK2nSe/0JnZP6EDtdEwVUGE9aHjx5FtGqIWdUxvmiRc2YIgYe9U9h5GeOzeknV92KzJmT6Ati5v5O
# DATA UEer/qO17Z3t2FuKpLphVpOueiH2Z+ldegdW930qNz1+V3RMzbjLPDFqj/ePek+6fLLlstDtNhoO9rtvygT0hjrt1ehkgMAJXV1j
# DATA D7LGtAcch9EFYwoljtkbw7LXTr5cX5pKRjVsRhdro+hcOhqPLWSDJDhXgO2Z0BGBYi6LrOUiVeA+IQdtQR7hTyxnMP18dtdLBMfV
# DATA Gr5vjIR+ef9IvFjA94oZGOBWKjfxCG8dWn8fUNTXjiaTUXVBA71Xby1SqFvoYZhmuQwqYw0THNIh+RbqktluC5DmzI7fNaITq+BZ
# DATA JWg+KYNf5qhLwZlCTEX1STVqWO4gqqqio3iPR4gLJJ4/iJeWX68siv8tVc/g6jmGyLiaemI68MaZAxZB4lZ5POynuZe4JQ0PDymw
# DATA +SzujHuYjpiMlGWpAxqOpP7wLD5uPyuD6R0eWlo8Jh3kszL3N74Vn7sVUMzp/lF3/30sYSLGDroarz66j9KloDrkqfjvQReQFG7w
# DATA vOvBgFFYQGOrkJUXqMwbxYrgPoPCuPa3MtwcU6KOK8P331qsLhWLlX0EZigUnSfELUZOEAUKiQaafgeZPAc26wuCtwGXEheWlikY
# DATA dTxpjbrj3hA86eLlxSQ+P0/bXGHEG3KyxDFuKrAHHO3oq22hPpNB7p4TEU2LP88UHa+bxtuB2za+LIMlGIJBpc621CZkf7beOFNv
# DATA iFacq7egSZA9ByZL+xtyF7gA3TRXtkhT1loLScdVSTH7cnFnRa+DhoFdRp5ZTIAuVpcrS0uV7woRZdQbdOMcTEEZPGF0Hmzcr997
# DATA /AAePhbD14Nz22R/VFuMcRQlP4jfWKy+gQzv9u1bVfGf8XXhpDNCKpYRcSF+o4cJfcKqoci06nioZMoyhMFWF+BffY1GprrAemDL
# DATA e53GTDaBRkqXJMnCLAevnU/jySRMlaUwJQ4Lrnr/m3G/c7iX7V9cRTCVgk8pjgnbjQLw5yXQvaIFWUFfzl8CpifVI9DUqGUqQ1P1
# DATA /jk0qJ3pGgV5OLN1m0FFVG6b2Lkb2UTIojakHKM9Y/LyKu/04wRBhWRS38rK+PAEVusm3ilI6DtQGLRaYvZaraLxZkXQd6vNrxRi
# DATA FeEONEuoy7VGrPTpZQ0DTSAt6N4fE5TPhA89rMnQ9peTcVfx5fLJuM93+DRQBmBy3MFArFJ7t/KnxKOKoBeGj8CTZJmDVpF5nSTd
# DATA MvAd/YtKItnIxTyQW2EIs6GZMTLlMpCveBqicGubqAKTDjCGdGk62dsORDFK9IgcmJpw1xoiezx0j2Vfe8d2GlIq6hmWyVYV6hwZ
# DATA UEywh3AHQQzVrsfiToImfXwW/8DTiUacgl8VG0whSCkuygR6rXVOjkdJIQgwjuWShgO/Gnjm+Nvkk91BIsir1U72ez2GmGZZvp/V
# DATA wm5sKX7R6I4Pk5JNzAC6gunr5JiLwdNX4OUkz6WmEasWOS0o2dou8MVEzZXbnqKaC/WqY8HTQy+B4qcNMZ8X8Luy0NFLqU6TgU5N
# DATA mQtc1hnUIQHAVGsvM+Euz8iozwVvdkfJ0LfReLNy5BKtMthWRoMMvGC3LXDx8hVrDmkCmIQ90HOOAv8yCDOzHZK7u72XuuvZajUW
# DATA DSph3aYYvsxKlWUMJGg8YjyvBuifhXR4JNaVE86BoRbP7q7cFI3Myazw9yYWnTY7eRdidrV6A646oi+YLrKrnp0RTWuKteN7IPrK
# DATA GTqlWcX0dULulZTaHmLaLD/K4GZbPL/E2tHbsw+c5Nkl/F6o4ZQmisZiM7tCQwRIO1sa5C795q9itrT45XZVoxqlzZMs2bSUS4St
# DATA bJLTmFtC1BUNa6HZqNXCJrVasA5bLW4RzHHSOxycILBiAb62+5XttQc79a1HpUj/fufxpplonq7TnwIVUIo4Fct8S5zETrWuxfd/
# DATA Idl77tLOnyQubJ8mglbrUIt25QQNy/BJdzTuHvSeZfh/2lC9VppeBWqYKzFmoHniKJxgRnQX7TldqhEtuvjn6OLPL35+8enFHy6+
# DATA Ev/+MXrx4YuPxIXn4ufnL/7HxacRXH/xkXjs4uuLTy6+uPjyxW9e/KN4FO7/Nrr4Au48x5e/vPi8El38v+KZ56K4z198BG8/v/gE
# DATA yn/xofVcBP+Hij+/+PjiuXjyqxe/gsr/u3jkjxdfRiuba2Vx9WtRFtT0/E1o1y9e/BMUJK5/LL7/Rvx6LlrgNPg5NliUf/HZxZ/w
# DATA ZSyg4p6ySYe7srpa395uvb2y9pAH5N9EWV+LRn0q/n4BpeXqN1f6Z3z5j+J5qjQyi3vxaxyRd3Z2NrfLelxKkXj8a+zFL0SRX/H3
# DATA X4vr9NqHosLfhEfvOYxeZA6UMxwvfiU78Gfx80PxFEzRv4iBo8egsV+o5ltj9uJX3pihy3rrbTFWrUcQ23MPDEZrP1zZqePQ/X8p
# DATA k4cdFO3+A/yU0/4VjIC4CJT3HPpLVhbsHDQCLxmdXLy7uCia/v/IYuWI4+/nouGix16DpUFSNxwb6pDo1xe/e/ErMbdEg7OQZYTN
# DATA w0HDwfwTt+p32N9Pxdelu9EPevdSG6bjAwLtSls6vxNfPoN2/kI893kJ72L1XwJhfi5/P+dhRAKsRqDfTqoL7HPYfdY+HvXRG9Br
# DATA HFIoN81iFv8X1SBaJUj190A8dsuwsk/FaP4CK/5QPIxliXnjV7/k6fryxa+B0t0CkEb/jD359cVnopg/4ki0TyZDs5Xn6UxZskF0
# DATA odIcWsgPF/8qSoZpei64xOce4wisFJ7Mz5ACYSX+MmNZi6//M7r4g5iTnyNtf4kz8YV46itBPp9f/B7vUN2/AXYmyvoCp1dSmeBq
# DATA vxJFiibAXXFPEOVHFdg0/ub685f3mfSFDHT6zdaxKD53b9/Gv+Lj/F1evr10V17j668vLd/9m2jx2xiAE1C9iSr/D53/GzdurHbH
# DATA EwrF7kbspARSOOeV1cZv0i12n0Zb0hInHb0oTAKDtnvHeJ6V2mD5mwoiXZ68Bucn+X2YzGEcEVhz+r29iC/D4UI+MlaFaZFSXTlV
# DATA XwULHcH5Yo4KZOlYFkhn6ZJl2GrRxaQU4YmGldziKDBIkn5hHg4GJQQ55bDcg3avD+c2ZtK1WEginwKPFLzu58gPJS/crIuDAHBe
# DATA wXM/f/HfmdsCq2ZeyfIYCAu4cXwND4qdkUQ2S4b7HJmtqOIjKEo89QVu7c9jF5neELhF5wuNmHsCfojQF0jkCKnRatAlcVhrjybQ
# DATA m+HJBC6SxVGhWt8x3F4QR5zsAvvDTlYWOWeEAkjaFcK4ks6MmgJbo3ZvXDgaJhOG89C3SpQ8yJy6pBYrf0DyvpJvsr1FvA2+ab0n
# DATA FCGEh1WjyCKra0TBBmI+nuesV+0Ye3Bi20e8RLEzjyhqEn/Hu4Pd8e5iPFVFSwcWFHyASHiLlvKlECkiFOZAeARxmsVHIXvgeeHz
# DATA F/8AxAAC5sf4iqASP8/0yECSgF75EABLi8u3o3n8M7XB/+7THosGTMGq8SCCyMaLvpWl2ImS3OemaClkjl+CcBk96t1Tqf62uu0O
# DATA ekJFydBlRzD13Z+egHsMOIeDC+1Jwpi1EsUYbB9AQxVFAC0idDHH+A28OMVVUk3snYLCv6gm2rpKwSzMB+Jndxa/i8a4wRD8HOAb
# DATA +mZ0B2hSeePubXSwQUahqpW92hClbG8/lNEmSdTBjFWIadpLEJMAfIUmjJv/plgmoCYSEzn4WXc8lFkNKLiEn6cVqxJW7cWdYTch
# DATA fANz2cTSEXJqT2DtiF968dl9yRlsbKLyeJwySEYgMX4CbBGoyJHNfw9rAWiLTnTPs103r6J8xQdgHHCVB/aKgsWF9JihLcS6J4N2
# DATA bXvPVc7Vy8/TDHNln4HhHAQSPp0z4aj7MexSxogKbiCuPMcj0HPvbJKDU34rreCEUiRLJH0iARAfwCBoyQ/8m7bIn0kD16sRzJOE
# DATA YUiiveHkKNraXsEFW1+9v73yptigOEXOMbgI4t3jYeek30PMHINdjU72+r19QDT2iEDcEmzMoocQv2FmFihpJF8XtyQ9jdqQ6oTM
# DATA v0lSlWVKfqkdjo3GvVJzKslclf/m6SL0vgHbgZiGr4Xs8xEKOx9J3Rgq7EJCz4tfSD9MMNcGB0qvFrSsd8hLwBmrSqcLgkzBS2Uk
# DATA yqrgYzDJrcmwlYgHB52kgBXK5GA1Sg621ITUk5IwKoPh04KkjcrJZL9YgV+iFcejwhTehfLeFxHq3f5Io8BH/JDgB2f1f4LT+lek
# DATA 3nz+4h9RJfHhi9/aWZACe6AKIhmdThe4DMtXmuylt9XLiXE8nV0wZUkMESeoYyGGMhKFh2Q8nBvB6eJ/0dChyPR7bFTiyF7IUZTs
# DATA ZQhZStUjBvhDQcNfolbkj7HX9IBPcMgL2HjB8wOGMQO6LsSQI2v/SOw4lVH3mOxHvSeQsBN+soDS7+h8VKb7B5ZiWE8oD6WsdQFu
# DATA W7AnM+Upvvj/Udn1KW6un1qCHgiAtjxrioTumIrX/4SHGzWqKCca8qzooERIH1nyGbXajxoOmE1sfEAQIMUA/UyseRwk4gxOn9uT
# DATA 4XFvn+tyB06VY9lC2PyRv1rRNTfsNGuWDMRCLCtJiZobyUA2zmJlk156KKnX7ZHTTzcKzX4YfZLk8zIZkkx8SqiCkBSJD+hinYC+
# DATA cwRrvIbRd+Q6jzDEB71ntbgy6SflODCbCJc8TCoHHeD8BbOS+OlejIYlwdK77WM3axZcY8Ol1zHjiYP+SXLkhAFCfcnpYL8gnxF9
# DATA GAwLRjT3MFE++TTpGORO6xIiFftGF5C7ocSYOlfMoxVsXlI47k6Ohp0S4yA4CHxminJ6wIouk5nIjRMhXPEPhXdvvXE7cBv4WfRf
# DATA osXh4uuvZ/HY++vbZpurgheIrfwPythhHP2Am66trynGEaGNQNpKkC3cFWcqB3PMVCVVCGmFXQ01pJjEUDNfJdYBO/3gsBA3OoOk
# DATA uTuIb2I3De8MOV/dPmakhiQYym1VvKN89Lrj496EQu8LZ3Cntd8fnnQO+m0w6Y96ZPWOETCA5o28ENRDnPCH3j3cH9Jr/JaaupRX
# DATA ZQoIaiclnHAb0T3mJEeBxoEYaCSiMHtjFKvkIaMmkPzU00ay7SfojiJGFFgc/xjzD5W/gwqpYMKJafklLv4ZiEMZbomKxHbx4h9I
# DATA gP8SDb24//yODSBf8YFO0GBZqc+ekyUTHokdZDgT7k/2leF5cosU/4Ik/enFZ6IysFh9qA1wv8ANz1gMVv3M7i4TQmSxXSoNQnQr
# DATA Pxn2BoWD+Oz9c7CfPwEvfXJFKVnDL7N7VBBWEXPvMq8BZ3NDakMKKkWS7eQQBENKOJuKwQpmOz9iLUYAqJEYdBwb0JCVm7vl5s3v
# DATA 6ysVEzyyebZcgsShWNp08SVNZUuLRvP0I8EZ0L855gAJam18E//ejDEWAqledsRME4uz3U80Oqi95+rCvcfl14Un7fFCv7enUwEv
# DATA iMsLllyY9pAhK8o8QYqLUtU35UzdxACQ+KZ47Wbsx4HYYWRG3iFX22H0TZSckDo6v/bE8RGLbtaQpdwELkbUjcUW8za3PDVxkuHE
# DATA ZJ41zCAZ6RZPawROc2OZ6kcsBCxdp+gLkLDOo9LeP+6WG0S8zYZCPAWoIC5wOq9xiFZwHXR5+BOcEz9CZvcni9lxm0gsoMb68eVa
# DATA o41PZGq0Z1hMigei9fkTPKJ+Hq2sPqordW+CRm+xmY26++KAKCaRdCbPuvvbmNTmpydD8G+MQGfSQV/H/QnpZpKjbr8v75P+RAiC
# DATA 7RHtYtgRHSO5uws0tCs+sRE5eYMu3jCvvQbXXnuNW2jQByWn4gbz37i4IGnhZiyDCO0EqXHj8aA3EbLGfSMSYqtrG9J2Hm6bZ+Td
# DATA wcqBkGVqHPFVHoKI2GUPu4jDpbm23cG7bdgtgs8ib7IawyE5oj07EEgghKTkaCiee/yonbxfWxTS3e5AjX7thmB0NKY34xu7oCTi
# DATA jeru7duXGCBcPLmGRw6MMShiXYlBa/ehT40dKEm8tTFYbQs5vNMe1+bL4n/R4q3S0p3q4mIV+JTV9S1BWGLf/Fm3c7/bb59ud/dr
# DATA t+7CU5uglE/gMFCbiD0Wy18jy2aTRrfbuXdaw8YnamCdsQiExlwqKiZXQIzEkqBIlhGq9Ew5QwEdYPwF4JuQem9ypGI1x1KSNXxV
# DATA G0Yoh6mVFj9Zb2j5stKujoEslOnNChNJGCpQRY3BV+y0meti5EeB3FTWOP+mlGk5eLImMyv7T1qc/2SMg+K+BUqrUTi0xHFHVQNu
# DATA uDG72q52RVqX2xVL39WuoMarbUdyQ5tMH1jPXXl0ajlNS1Xd9GpMV/XZ6jRIyKjaOIG2K1IYFCXzKbRdMUXocMFOeCoJmmZPWNQ0
# DATA y790N4i8q1ZiXhg3tWmLr7QThhyFGUzSgLYmF+cKwSr6Z8UUkuF1Z0uir0Y/6HZHaKmU+EWR3IrxxA05vQf7/RNAO4/AM2NvOImT
# DATA qA9oBHwgSSp+lvRGPOnLIFJellVjMK3VTMGe3CnTGF7RQkGRl7z1LKxL8xk7XSZtBDxMFghlWNlEgq6RhHnSTwL53Fl+AT8lAmwz
# DATA eoKyi3UX2hzCeArKLGRe+PrFP9Dx8cX/JMcMPGCicR4OmGJndlIAkRu6qLJhNaZZfNO8BS1p5nAjn+LdHXavhq3b87S2FCOX8r4G
# DATA 6/tPCLAEE7iyioxEMvHykx4cVwx+oFMOSgSSbtQfHlYcl/344l8NxxYxolVxgDL8GhGST+ce7VLbdc9ZtxubLjHssIguNmvrayXt
# DATA UCH+z+Z2iNiFjtSMVGrpTpdL/ye6KJ4cPG0dnrTHnW/QCzDb/29p+c7dZdv/b2nx1tLitf/ft+T/t9MF23Z73OsD4EMChhbIG8o4
# DATA RI/ffldIsZhNl7ejEunfewNKOguWiDElmD7NcgE82B9M+jP4+yVHJ5OeeoHiZWbzAOTfgF0kFVzosEMRXlP85sjtL+wdJzZ/x1Hu
# DATA 9p1sr4vu4EntbH5+mMgkAWJ/fbjaWnmILvOrhsJ3qp/dFnk0GvsY+Ih9QlbNFx/CaVtHQHwubW4YjiH+/S1cFK+IaX0zCvDTAyF0
# DATA PQWcqouPwUcG4wl+8eI38VQfPjFmLWM7lPlAJAThUQ/NlMYgb6LtxkLXspF+2XoNb1aetgWDloN95/ZiHkBNenMCyuoBtKiYnlAg
# DATA UMnSogezbzR+h56qPxvZaHW6sPd7/b4LJKlryTKn2YY0OmVqBZO046Rqp336yNZPgykWra8foQ4dyOFLFSAkyERbuF/Ckie2maAl
# DATA D4xqZP42y8ce57P2/XUZ+8bdveFw0pLstCCGrcQqsv2JOB6JRSYkmmFfSDI1Vrl4qt8yjLUsASSgk0FvUktV0HgvIj6sVmVpyqN6
# DATA r4T2vrD8MHJSINefy73iuD1+HzXr9BKhvhBYRsyaxx1EyxPDXUYHr58M98QCF50GbL7R8Kl4qT9MEhi+fu/9rlRUirPYZNweJD3Y
# DATA 9vBg6WoexSi+vNqROQFMXSlNRYYThYvQ2b1FM8SoSR0itEepCk2FWAR5Kjo9yso6OaqjH0VNpvegESxSWqvdQare0C7R1BwCqByP
# DATA iijkRsQ5c8Ve2N7rdw0t4+YwmdQWTpLxwl5vsDA+jsoHkdcMq5o0FR0iQpVP4ABkqOkMbSV6xBsLKqYU6oLs4agvVWLeU9TkmNZS
# DATA BfOcW/NErYS0ESg0yVqlPw9vZRTkW2XinMIKUCjvduQGWYooaFk0jcMQumL4xDmcfz096u0f1UhmquCPkpTKzMRh4nVCFsTsUyQN
# DATA 8VaKpYmb8huAMNp7OuEEHzwVD2ENhVj8sM0M4oK3g3OB9lbPDs01GmvkcxIpp+n74+GNCrryJbAdUCKSkwTyitOQWxaKjHq5nRkl
# DATA BsoL8bZ/D4lU7Pj0NUcjf8I+UoKnvSmlZyMc788UC3zxFY+htIWo4eULZTFG1iOCKN2HxCV7JmRhrCFRT03pFkc4OlxbOkp/jN0i
# DATA 0VJdBMdNN7CYxkI5fvgd6fSS9vi4BfwXPCiYVJHo7D2wGNoEGbJaLMYINW2BrS+IXcqsf0XwGFm+TCUHsgXo3ECFIYXgSrQSgRwn
# DATA OJhESR0D6ir68YKqoh/12AHfYBkdF/J2f9jvM8BSuYy7MbaNeHu5LNgP0VwNcSE1oxP3cIeBtCIjQT2ntZX9/ZNxex9tF0ugLaOF
# DATA o7ORS07VLAZTZ8iVZrwAE2G8MW39eLKNodHExopz37EYr6dH3QGDzXPwWLvXNzSX4cbYrTdNqhlcIucqTiN5vWzRLZy9kH8uFu/n
# DATA EP76sU3bF5++GZF/Evo0/1FaYFNFGOQHfENe/BqKADMpOEWjB6QFRqtWRqFoj5e5JTF2GK4BQKhTNp1vHKMtJxJZ8F2mpRjOEOKA
# DATA XVMt2qoDzPX9+lYu8C8uhrqUVPhnY6naVFhU8lp1qQlqV0DZj5ukRzTvmyxTlsosk4LFuJjFpmM2nyb6aqe35xe/Qwd3oCLfMv6F
# DATA 0vIXPTe+eEFMuyOggw9BpT/cf987l4EjPEKYDPgEKX5ttFa36is70Qf0Y+v+u1vy+/rG2xsPH268a0kqhN4vxMbxyQigcCQ+ycEY
# DATA Ti+OYyti5TvgJ2vrOyb2STYWio+HItMA6Ddaaw/WXaXtD7qne0MhHq3JlhaK2ZAsM7UqjNBijAobvqcfS2GajDEDBZg4bYqLBfin
# DATA xFcAWKVV/1GGZtqTBTUg2ctbGLzBzACLiZUQgwKO+A/DWd9M539fIxrCi3/AiBvilWFtVGybPczlZBg+ZrNnZIDdhE0OZq3K6GDa
# DATA LjCY959QrfarVB1aoINSooj/0mwMlKim3D4EV8RvyASQqf9fWrxz9/YtV///+uJ1/P+38nn1FXXwhgzko9PJ0XBwa+7GjRsPOXU7
# DATA ZAIiKpFOahVYJ5zqndK4Y4YDhIODvAbj4cnhEUqESmrObRg4aidgEFA/j9v7ZCkA4BfUY8CWQzdB7wvILFsQE5xM3hGssX8V8AJC
# DATA hFTfwdVqQtWmGx+AZ1jWBqzsZNwXdVXG1DpZJze2BLdh45hTDSDeY9SiHR4Qmzh4hzHP5yg7ORrU2V7fQld/IckZORLmVh+uwYkJ
# DATA 57wPE0wqFylhxHOrG+s7QhCrbwHW1s7WxkN83BZDQJk6Hvbjue361g/XVuv2GYxB6pBilBpx7vH62k5ra2NjR8s2IWexuc3HW5DC
# DATA AxKRppRZfrIkat5ZeVDfxhAp1GJwdpfO8OkAFTkYKUVJJhmGlrJexJza85RfAGeO3kBMJYPW9g7knX1BzgPxQnHu0cqPWg83HrTu
# DATA vbeDVRph80ptSymkxsNDMdYJZ8cZy5kWBAUYiohmX4q6T3R4jFgVmxA+mRxFe2BiE+tIjMOInklKnN1DyqVSjE7wmNx+GjEZykhw
# DATA WGN0fiOKq4FSs9WDjI94gZVRdOS2E2xYeVTRwwWWj0LM5hlfYLWJkU6QtTPswiHqk1nMZSOk/kE/lKawMco77MpAaJ5oUQqOiU7q
# DATA wzm0aNYJRx6OmN2Or7l5jHTjZ/d5sFXf3rbFbqfDlCNFziuqFGS/nJybgyGoxTACFP4pBM7fshhrhLXVgCUfQD5fH07eBnJwosmM
# DATA As5iHCX0z6HMGvgX1andzgpgfIsWwYkaKQmQ1BEknaFcEgNKXqyTJ70h6uJkBQ0uvanQC+AlwSzEkupiGhrgQYJQE6kNAeBA8moS
# DATA BAvmQ+0LBQvvqZAvE4VUQHNaAQPyswLWBBG01lXZqKLf+4bRi2ZDPgiuT8ftZ4XFEk5F2e2LHplm0SuyQpyF2lLjEbVfq4lS6UVc
# DATA xjiH4JQGIQq7zxYXy7vPlg52n71+IL5896DJKdPw2aI4gy4vNufsTvDEQLsLgas3o8ZZ3NbziCUBjD4xEXpQ/Ma/581io7x8u+rW
# DATA wVkIVyjLvChoLpS5D3Ma8jshn1YqxeVu5N9VdRiOzwtsx3h8ztPUhlO9BtfL9AXq8DxjodonDHWmMD2spDdVMb2N4ZWOZCuuO1Ts
# DATA rCelvRj1uxxtpQdsdIQw6ez9yY/EPMCwy1OCbtUQm/X6XNWzckO2AfANz2TxvMmKronqEjdzLOoI5PKDTZqLtBal678HWK3E1AXn
# DATA 1m/jaV1epnFr4LhVm8E0jXoI0B2lwMs9OTkuqEIbWGAzs2zBHApTeUTRTzWKzhmqEbVosRp0+XDnijOB9dGkCJYX5TPX6SWjfvs0
# DATA amNEXRtyM0Q3FiMGG7hRcf0PsknW8Ar0UtkKUdUgZb15eAQqN5I1GCvI24RkfTNakjdWxdAD3+l3BwUa11AGDyTd7Qlm1LCe5cR1
# DATA TP54wMYq3LRO3fE+8belxcXAO0QA1Lh5fGbBrMVtUmJsi8aS0Zcp/YZkltUwC3UK7fbbowRSnOBsiZcsqiwY9RwIckiOqCKSh54C
# DATA EQZbgttX0esBRIQfQ0O2JHUZ9cpL5nbvbynngp3v9wUpWPKQ4WQplcWCWIjxS4SP/vCQmT57OvCeCzlTIVVRICOn5CqY8sLPCZk3
# DATA unJtgI73CsFLFKdLyZGMbbb0aywDmulmVPj9QSesXn13a2P94XtSp2opW+s/Wn2YqWz1EAqUKAZ80s+SWXUZq3oegnKh8XBKsKLP
# DATA 3KnSk1chuCIZdqkuWwlGye9X36Hg8QDggHzGSqCbhoogRmS/DymMDzquH5TBpbRq9aDDcf0+XbaQugt0AOKzFcR5THQQKB+OSNop
# DATA xA2QESiv3mR8gDt4/Np75deOy691dl57p/rao+pr238fk2tf5fCY9ngUI5rolUDnEEiZBb+oKvKSiFVEbXwyOSi/AdGo0POkFrOb
# DATA h5RBuE3S88jvFqMxMaV1jfVpE00uqlzZ3Kyv33dJMdXBSg03aFSppVXXAT5l/GOGoCbbkMQVV8ppyKOlPDvoZjFvyeIEDmGSgLgH
# DATA R6ZsCjOYGOWdk+hWHiuTyyJ1iHFwUjkhM8Bvd6R4gcAti88yv8oeGlOcpRGSShOjd+jupi0+V8TZrXM4aFQer6/8UAzDyr2H9TiV
# DATA Bcu2+FMzzfS1dd9cBZLu9e91xLTP52g4lrAiGPRkz/Kx4AEMgYR+g4CZQc8F/AYdJ5TKdmtte6v+oCALkVgbqVEsOUZRnwBOBvtt
# DATA OmiY5TPUh6XYso1y1Pqk231fCjTe+2X7faeLoJ6qyXLgtFGwnw7QaKoBJ7vHFAyMLyoMB9lvsyRoj/gXjMkTdHor7CHPbizTgUU9
# DATA 0ajCY2MhtXX4ERCA6SFw/eZyGDwsndVntKY76PBJBgYZss0WxnEZPsCoAdEgas4zKH30g/p7eCsmz3M9znvdw95gkFLQvfqDtfXc
# DATA RQF6AbUJtnwE9NClg/INb5KnhZALvqfvymsOvfJAxY2t+v2V1Z36/choQxP3YPFEg8sFbKciqy/E8UfwqERjWllrnu9KQCj/HGsZ
# DATA tOj02qA8JvL4PasCQB2fzNzLtehM1kiZO0uKM3JeVvkzkGqPxRzKQmjwVHlJHvpBqwxVYe5EebNy2B/uFeJ5qdRoVO/eBn0RPqSe
# DATA CtacCAnFe/vWsoYOoypB/OTKM7QJCOJiqxLwHY/VGWZWfIeOPIYYj9t6gN8Z4w1uJGTWwCIaxuvNYvHKD8owFnoPMqTxXjdrSIIb
# DATA Uihh8qW2p5fZotJ2ndT9KmMbYnyOSW9w0p0LBLoYKazT+X9O9mmejggtFWmzAswZzkWC2/14N5kvvFXtPgPj2G5ys/hWgSFhWk0D
# DATA PaY5XxQP1uDhynzxO3bWajDWVB4Vq2Gdj+asxH0+ADp5Kkj9A+QrH7CU94EOjPwAMJbeer97+gFsmaAkg5jlD5J2f/JBJ0HoAOhM
# DATA Y6mJNa+ljLJcYvTwctPweMMU3bs3duO4GHxVNBwUIlhCMfrbWnS7mhqg5PBUesddU54g6S0YKgZRRIagzSicUfsR/Qm/wS3m7gG+
# DATA QGwANyCn6eeIGVkTV0sS6YVO9MZapP0G/iifeqqrZGxCTRmDwtu4VOEX3uodFwvtk8mRWOI/Q1WiIJRGtdYk4toTBNAdfyAmsrdf
# DATA BBrb3QZMmnG8u2SUbW6qbg0x1yEKa9wQPOut3T2LOMX17frqVn3ng82V7e13N7buf4DpXj7gbbP1ltg3PxAP3K+v76ytPPxgZXON
# DATA rq083nlnY2vt71cgLVLRLZQrU50pNn68O94dNG/G8WwdmC5UNHaT3e3m/Fui1mmizAffKcalVOEgqxm7e93TvzM6aUJApf3ei20a
# DATA yCq/ALA84vUm/xVl3KyUm/PVhQUYumTh+9XmzSp9a978vjeG389u/bOlvd1GY7H8VnO+EZUXxL/fL/83aS3y3pOQXvtH7XF7HwKs
# DATA EZhH/RLrCZ8EBal5EeIjJjHIbYJJ6bdxMd1ajsjH0brxSi1aWn49S2RVAt19Pi5GnLMzoajvdjIhJPdKtHPUVQpbS3VHmkrwHCGs
# DATA dnSrqAAMH8uDtpZanvzEUVh+pcy9E9INwxsAOSIbC5fk93M+3PYBsXfSUo4oLfZTKWgL/BYZwaPjkwl4H0cP8RXEoC9BOweCHU2w
# DATA weA9QU4C4md7QsDz0aR9aJjeR8Okx0dlHe1JIs9W/dH6yiqknNqqb25sr+1sbL1HeYEnk+P2YEGh3pRVc137WSo2mqDzBec30KZq
# DATA Tj6j+Fb9YX1lu66iPaVZj51WClrxFMtETGKnqxwKqeRkD1xqF7DGhTNd8fmC9AxaoLl4S7l1tNB1o3bmeumfG07whFOW1M7ilX3Y
# DATA h0AtAg4cEJAC+KhPBh2u/iZKtCXI3C7KLa+ygbAKAnl5H67FgRjd+LGgwvLKIefF1lNgniPic3rTcPxk752CcvIwUmaAEDbuJqPh
# DATA IOl6J1C+TjLR8p277EkCR0w117D9icfBKq6fuNQE4sjbaCZQsElUxjascusC6uVlKEYsBewjFsOoHu1DVGppSi44tYoneOtnXxGH
# DATA zJ/sdgRPl/8An2wfOtGaY7vOzrh9ALaWXoLlYWpN76GR2NFlamrryct0nPM6QF/AC90K++JrzJDkkyTeVFNmwhSIwqNiDYrYcvFv
# DATA 8S0xPGbJUzrxw/rWtpAalPJtjOfuyYlg3YXj9ggQVbk8CXoOmbw0StLgtAAvAZ0u3X799hu37t5+nSwZcFXsRFjkZdrCY0dNuhkV
# DATA FktFsQ4Kt6Myrg4qV4fNWu401UyLTfjYFfTpRk34OAVQmDV+HCCMyxmwc+9YqxhxpSWqbq5h2N6BRIRMVSz/G6vXQuQPE03+xWvW
# DATA xQOOZfCwsifFTJQKSmnk548fr93nV1G8wK85V9Z/fVzf3klvVyIujUw3lJaMmD8Wu478xUluFRRwdYr3GztABJzA5gzcbfHbNpGJ
# DATA PmfpnvIrxB+vb6+8XW9truy8E1stymfXlA97Vk3fq0+PmaIkPVgGNCtdQ+2xi4aln08HxDKIRBVVQjWVa8k0KlLfG4tNR+lHwaJo
# DATA ljPTg6s3isTXVzY3W3SUQrE6hPEFns61iHrC8FmmPkkpaqy+GSEUoIewVa4/1rXW4AhxAAifZ3dvn0tNA2sY/C5JRQDC5FIeIANA
# DATA ltkIPQ1611vLmUT0aG17e239gRwA3pVBSwGYr8ft/cqg+5SLU/C/pYi9bkvS/bqSHLWF5IHSWKd3CKJfMeA7lk73JSG+k9K1StWf
# DATA OyjesiCgqYK5cIteHgOeIUPqS0wEQXYxVsjgDQk4CO6BGKqtZw6cVxB1jB3ZBSdhTMBC/GTYPznugiNww3IRVN6RDXydVFH4DZI3
# DATA UYm9g6BypWAsAXySmTPlcYILUkZC0ER0/fIcsIHF5C1dKVB8N27ZWLmRV+OikEqWm8WmoelRy1DM3ukIDl7xXm9gQjwSIBwzm6IG
# DATA fKz6VbJ7dQviBMR9YFXncyHvBdPLALaKhmxIMxS9adE7V9V6tPF4fQcqfvvh2upOIBkaF+8Y7nD2pN5L1hqidHtrkYjARgVySFDv
# DATA bnpJq/wUaQnUU16EFcQ+fVWSS8GnHV0Exaz0OghHwE6WVTTnzpr3iaeOE4bLQqIYNbH889wHfAXA3W6nxRspbgydk+NRUpD26GIq
# DATA qgUHbBemYL6CkkAc8YGwIVdxVCD+gnoD6dYp0S1cLFwHkMIHvE16oJgwMW5VAAwHv0Tle2h6N7pG0RWhfqEjCEXE4kvm6MAt1HF4
# DATA jQLwDqh6OCizZ8LugK8hLK0Nx5sf6yJEujryYiHigI0SB5+7U+uljtTYAj5URonwIwwRJPt1haERl8uD4VPxhVszc0ljGqnUEuSh
# DATA AAFShAQLOvnJKQuMhuRiaIAAABcwz/rAsU5V3lPBC3FTe1PSHcR0tjvRBLBjaFvttsWWjcOtdECpIqZKPJC+cWakIbBETSmbvpSA
# DATA KbE1qa4Ao9JxGVp6NMFeMwUzeY1HXOwDXVNuzBLXuGG3lqPv1WwBqBbdXvzuXYVZfqRtCqwbJRzj3TFC7KA+CNzz42bxL0hukikb
# DATA fBlJ+WiiRqqqYrJbrZ5Ysa2WaEL/gGzLZsSyuFhJJzv1iD7i6DfMc46qDkUurMt3hDfOEWaZ7r5nFNZ+0uV2e6oJa1iyyuN3nfgE
# DATA HbJO+tKO32Y0aNfcVrsWd84n73i792RoF0PPghAAXtoU4cSG/0jZzekpwVpla8LwExbhrW/stNbWxUH8IXiD6aqlmohKbsT8OwDT
# DATA 4T2hhwUcuphgpJoS3ADM8/D0eDGFOwfO9KGMU/KAiQNLlOP5AGTGiF2Bp5O0D0RyWqT+1g3ZEkMSZ4AS+/qNEQcDpSjiYnXYW74N
# DATA 6Ufg8XyuW2F1hzuoqautEENV2D+cGjfMJTz4PBTf9AQ4DcueBaZjyw1RLVLDF1HTNfqy+EtdA3k6kbOVPiaOMIotWn7XkBCHHAug
# DATA CMeRyXXygA+AxeWbGyi6IcR1DOkKzxDPkijTjgPCMEcxZiddPIDJgEc64BnxR1FZv2sGEiyC4vH15cWUOBV4h+PesMaajJ9kX4ya
# DATA oNCd+tbW480dizOpJmPPRCkEOy4kqKpqByCFm4kFTMITXTGTGnB31bkD7WGHoJqJHYDx6QGS4aapgCnLuDji4BSa83Nju/LDq5mJ
# DATA 7h+1Bz73RJ0xEgAie5AJARTG7X3CxAlyGHkTdaYG40wL5sqS6zbvg4PAvcfb73n+n6ehQCryHva7WQHEyyMhvvV+1jVXIPW7GJqM
# DATA UCn38U+aS2d6RwxXZ/LpJB9lc9G3yNmQpoM4s6IltcnNurPpUFUVXCzPFxJlyThyCJn9cNzudHPs7ekcHhlOkFOJrqESwhx/6qiQ
# DATA KIZPW51egrhlFtSS1xEIIZTtRHYBFRJpHbcHorgO2byQWKf2Y3PlQb31aO3BFrqYYHfWtiyekLoG4GfKCqBb3yj9szd57p1z+uIx
# DATA 1IGhGO6U+Bx/761l7L3BlzXLxI1b/Uz36ppZ5HAYhKx/escusWHZBTi71vcydq2Z5j//jqEc2Vz5izYKCKijMHs9D1WT9RiTW9XC
# DATA ttbX6VExYxGNMXH1bvaaDERsO/k1Uik2RZVCWIyZSIWsUysjzBuAARoAhiY0x6ElZYe1kOI9BWKoVVtUoLrB6EuP2s9ACQY0AA+4
# DATA 6jl86R4of1Apl1ofg9TBrqLFvhJLp5Apqzvm+uFCrxNLRisugeig9hNLu2Q5eoSIrXBJrCqL8KYIZuK4uLXTUhFELC/V/FCnubC7
# DATA p9pZcorqgQfHcZlPPuXm2a2757v8YCiqawYSTlniVoedQBMZDAUAtbawAJNsyQqXFBCu/EQ4E2u+9CbmbMrF6pQDpr+N5Tk7ktHf
# DATA AzEA/QgzvTQR1LoM7oGOWkrGtBVyUmnRLbC1P+5y9BNKJNOZJUXnIRKKDvgz1gvktmE3xHwLwqduu13AUsIsoKGOQU1GdRK/iwGB
# DATA JDXCEBeNXLs1c/j0zqXgvo0pNESNYvjYd8Wiqxp9Lb/KMdBtaYbkkCuReF9K8r3yc8RLiW+hzUOJYS/Dk8kxKhDhqtLGE2BrY/Xh
# DATA mu6bn36VdlypqkRcG/AJjZsZs4n+EFwwzWVaubgmTeWC+t4M74SObDRPSV/CMsEpOBTAAHV6g5rx5v36D9cfP3yId0AukOuP8k2p
# DATA nyER4vWlxcWwDJ6xrFc3Hm0+rO/gzm8v7Xz0oKFlpDyhM6XPGEd1OQmnd2AywTA5cYA8wQRMHyIZLi++SxHkUoIVrveNzTqv96DA
# DATA wZzJAPVoBvCAcqwxy9py4ukzM9XqYeyfwEErBWQEdYN3F93ENZgPoEXaTe4nqevt9eMDr3s6dxan7ELsoWljUsPaFGNvL2F0dPuw
# DATA Ak1o6pV0p2hkTEJwnqDSDWr0CQ7weTpCDIroVKABevrdtmghwJntjYdPE0hOzFoLgJ4BCph0+6eVMLdMU4ekHvjTb+aysqQLbhZ5
# DATA BCwxYriMqa9mupFYq4hh69k7JYcWGbT5ctnUDEItZteJXUYror07+XmcTsZjjjyEd7RZcMYQ0WJasUFd8vw857yM209E59HNoape
# DATA Ytdydq5RTdJuN/ygf5BVuGbiIReEzZCxaFDOTbPfvjz3QLIpN1SODMwPPWojOzMmcmy1Cr3BoBsKysXrGCfKcAfkKi0drV0bLuOA
# DATA ImB5yQchtwBzXJAcGNCbAbklKLq7CNu6nQ7OtqitgJhSMDYkXBj31+8VM7ViQYFd5iGDioWotbaRomWyxy9zd7OG2aK6QKP80w3P
# DATA 5TP0GcCyStF8KxzgqquaucVc/0M8X1obmtLSS18H/+xNd1royl8yTuI6lgIdTUqpR/PLa51T1C7T2GvYkD1Nl2tpKF5Kn3lJS3tW
# DATA A1MbNw1d8FIdUI5NNOvgziNn22XY+aoC94n1+rv1LaeiV6ONQVdh6qKg8ZOh6Gi7D/w4OTk46O330LEL4vpkjCKEaIHWAUalLQ5w
# DATA R70EQW28UHQTqMvkeIyuoPAoJcxCNT8PY2K3YLoa4AJloFwWq2W8wqU3U0PAXx7ZKxvhK+eZIaXcDKW78nylA1NIkS5dX7W23fVn
# DATA ZdYT7tOlFPGpksi3o35PU3V7KvmwA0wpVQ0/VWf/7ajmTa38X4oKPpeMe5UK+SnOSxBwbj00kxo+k4CvSvlu6N0vo3F39dZpO/pL
# DATA +53lwibP0Fn3BgfDkGaew0qz4MJ1JBIhAOUuIzmaUc8N900TQki7PoXkileiOMdWsPZ8OglfseK8FbbRG2pNorLDak51HGqatIqd
# DATA h6zbIebLanVsjb0roRsYkH7NGOnw/k1Ram7WaANEYGNjh+NxLC6qn2BB7O827ln7pIlDgEHMrbX1tzdab4sFzuUBZRdT40kCBdTX
# DATA d7beM0tAwnYcuJxpoj0dJknncJib6fxvr087B4NBfLrnZq6Ii3/TiXsot8/HL36Febk+hJ+WB0PKuUimBKxlwEzkUjyTclsIANC+
# DATA sgxLd3TlqvAmRhTWIKowT8jPVI010jKrq/F7aK/9bpqqWoMMaFMi0k/K0+iZ3tEwAQ3iBWqBhJGQlDs0vR4uHMxzpGg9uPFDmZhG
# DATA T9OZ+npe5cQ2Z7LAcxXiIV7he+EFfL47uKFCANLbEcoqbWxMXoei7+mjULDe4kyuPnJhwgFpq75y/714lqbMdCy7xPHMcrBnKlCT
# DATA o1nlKzU9e5d0dDJBGgK1I5vyomxAKFB3pp2MLl39q9E90ipDfZRiF3Hxj9uncNzCjEvtaNAF3PgRZYnReZYqc1O1s4qeeUBrYbqS
# DATA Khr5lCQDJexicels8Bvizv+smbGVYw2yylUhVyfkmfv04ssXv45oJ5WtpnQw+fiuPsHstYVkVTK2LsOKKQEew9zYNA5+W2w5lZ7d
# DATA 5QpLKDztMxE0Y3O0Hq1tP1rZWX0nfplZ5sRKMMn/evE7P1vqZ5gpFdLp/ZJSCMZTJnXqcS2PyXOaqOeYXbOFvHDRqTofqjeQ7cR3
# DATA +slORVScWrybPcfJ/2Ck0XEdNqen08n2LwhbBuxEIxASZ+YoCrb6PEVcvoRhJ1Mb9Y0awV9FlDQ+ehCGDAQRRqhh70R7pxRjOhr2
# DATA BpNKtCkGAQKJo01UtCwMuhM4ZAdKZWUDRKcOS3i+EXVE+8MR5DVTis5Or304GCaT3j6oMCdD2l/2ZVr0S5nsU+zxLRPCPr8a1FgO
# DATA U01fl+ZFHvmTbzPXTDgcelPKFV6fwtO+SmVsMmnZ3FXSs0fLqLimScEA/O33tnfqj1qbK6s/gIwp0rNJHAQ3H+/EWT0N5k011sAq
# DATA 7jyb9jIYdIgAHCP963eyasLxn5ax1dimZMJWPvUGFVaXUu/xwLkBb04i9Mv5h+SSoOA4JRXvx71EDMKhDf7jqZRSn1Y5YAa9Z9uI
# DATA v1gwc1xWdo4oJeLho96ztUHJSoBZwZeQV9GrMj0AAgO0JvhqYipnQBsI1h5eca6Li9gNBhQNXoranQ6v9+RkJFqFkSDqxWLgHUBv
# DATA 4dNp4Y5nkwyUreCjRNsLGHPPbaEh4fyhhXBa0aKZd4DY4bEoUxTDqk7PvGotQkIkGPVPZSyZWAIlxBBz3tobdk5tXA18SJ04A/aI
# DATA 7qDTkriCBXgq7SECUyzEqwShWQZADJkRUwIqBpSUgQIsiMUSQiwi2kKct+qH3cHhRErcYMyCfrv+pvi6fjsJ9f4pGqZJxMAyrCE/
# DATA wslLoz8zMD6bqEw4AC2eEW5DHuT5kCkaYQVANG2Puy1GC8DWcG8ZH8EEJSaIBPHPPQQkxpMP1lBMt+zivoeUd3vxFghY0rwVv72x
# DATA dW/t/v36enyeQ8UrTxcyGyn4aD6o75C3Ld4hNTPkiyU5Is62h+uGLQOmGY0b+8KFQ2Rz1E/pCBIQfArxAii5KbR/IdXPNqs1SosN
# DATA RZMV1imzebUtPeymNlSiM6a0h95sSninhWxccMJPhNPh8jcXQZY+plg9op/Tt8XLDyMRHEfzzt4aCiV/ydotd2SKgr0U7Qcij3O2
# DATA bHNj+2Wb1keOrCjMYEItSODoc+5GM5PEuDzCllZhnhZv2xm3B8lBd1yuw+ZGsYKsfuO3BWVUeolgjr2JVs0tRt+DU0tBP4MqSxsk
# DATA 98qImXE+DQREmj3cdxD202lLMdMdwxBhoWSJCIfjM2G80FfABQLxTjAunnHJtrpPeqheOP+2l2yIMLGlL0mcuPgW2vsUT/nXSZXL
# DATA d+7+FRElzFgAw0GHhn0TtKk5Ncf/Q4Masi1NEqOtWCF5SbermZ/sly+1N6QSOYmF1+T9n4G8bTXut0TYJk17tpmroON0mdo6HNy2
# DATA Dgdgunt74/H6ffdw8I2qRa0GfZc8eJQCCJaT6VtK+p7bYp/KUiPpPl1Cl+TOozEWnWFLyIMAD2edMc37wBPCD5BaRTrm0DT5XvPw
# DATA lEIENF5RUH1Iwsb1MBag83LI2unex5+F6WHLjCm4vbH6g7pJ5WZ5lscoetyYyqeJVECRi05JqmEIcx0fqgaLlUDXd03HBFZU4Z/W
# DATA wRCTBWGC1R74w3NyTaCjVgukmFYrllmPxwk6coj1h98rK+PDE4Ax3MQ7KtMWWEhbQgbab7WKxpuQn6zV5lcK2sURnTc3UQPOQMP4
# DATA S5zPhqPJgnLZlJabYGHmTrt/NARk4xqBHKN4qJ0mHWQDhEmXQadiKMoSCROflaElzcxuyDjIzIdIeV58M+1+v73X7WfcRzNbdhXg
# DATA DZpeAKpNM+4zem/GE4xLyY3gYFZ+Fv/A01L/BKGquJl2T3psY1100SW30c23/gzO4lsnlO+G3EpobSvYasgVArSikyqIiip2KKyO
# DATA A5pLM2/gW2TewK9iwPgbzg5/x5ng7zjqEh09XC9RkIkzCcD7blUc/ITfeaT5F49qdiUedVqQbjaEq1t1rgp4RehiEVtTl1WsoMOq
# DATA HLbswsw1llGixp/Ai/iz19FzE0KlJ720W1Rx7m+uP9ef68/15/pz/bn+XH+uP9ef68/15/pz/bn+XH+uP9ef68/15/pz/bn+XH+u
# DATA P9ef68/15/pz/bn+XH+uP9ef68/15/pz/XE//xucotCfAKAPAA==
# END_REMNACUST_HELPERS_V1
REMNACUST_INSTALLER_PAYLOAD_V1
if [[ $EUID == 0 ]]; then
    bash "$directory/installer.sh" "$@"
else
    sudo bash "$directory/installer.sh" "$@"
fi
