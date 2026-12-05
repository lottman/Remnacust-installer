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
HELPER_BUNDLE_SHA256='e036318416f247a0efc03967615be36b33550872722d264358ab64479a6855f4'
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
# DATA L94lKmy0G7Aj17w773t/+PdB9r9RwP8N7v/ugXaWt/9Bt/uD/f9vW//3M6wVEUx9dehiLglvUv4XSwclk8mSNI66n45GVCON6ckP
# DATA U7xH8L66v3w9p/oWz+fTVH25/FkyU5/xoptxMlRfk/R3Lw58tVwkY10fOJijn0J/jScz+zuXDMb8hOOd3VO89aLMYVbxnh8dne4d
# DATA Y3JG5Zvp9/3jvReHO7uvTk4vvtg7eLl3fHLxZesbaLZ3+IzafN+HTxerWu0c7n5xdEw3mpOrFk+IzYdr1U8ntT/nlhefvTp8drB3
# DATA cfLFDrDZ7Yp9C0jlB2s17/n+wd4JpqNU8hu8wnmeoqriN9stkXeal/3mqAn25cUVY7HhO9qQpdsjx+pTTpbolpbtrVz4tuXlDJTT
# DATA cwsQzqyRV+uAhadaHSO0lDhK8HfHOqYJWRKa77QsGCV6QmLAOd8tUwp/Fz8ZftQeq0rNe7Hzk4vjna+wtHzPLaJBj3DB4Vk79yh3
# DATA siyq4mKruoZYmTuKQ4Cj6lTEkMgQPVdXnAz5cpM6EbguUye3lVidyruybRtyxJcaYEa1uixX3hfpffE6Vrctb3kri9JVqNaU+k/1
# DATA 06116/QDfj9rrJ/bP9U+rn1aUTHSe884yP0FwrwEKl2cCfP1L/CGhFhd5yGJmhj2WdDVkdXKujpEQ7kXo4SPiC2WM9i8WGMcQysY
# DATA 4ZXSi1iPKMkAHVjPkSvHVFtcp6jm3Vd9QJ3dNNCo0p2Niu7aWUeGAe+kSfjo2Nx+BW/9RVwP03RcNZ3Cr9ZMdKlsIBXadIJOlgjb
# DATA NoHxY7WKvENDTGmqMo+s+T/yW/ctxjN9M58sxyhNF/HcnFESXotFR6ZOmI2+1qW9L+fJZaoyeL7sIbdtxNOIs3eALT+YY7xvbmcq
# DATA g1AtFInDZCoPz7bW8VQP9n/OIOHzshLKCFYVH9pZRSgynu2c7vgVqaBobwx8uLuz+8Web8sB2iDq+0b7jvYC9lurPeZk/atp/GbG
# DATA 94Y4s/TlqiKzHjgvFlm6Ug4TAWUW3rvWL+RCRqNjyFjBNAQFwuVHvJxzvDx8VmU25H/C/EjoU0Hs0Ki8nYPQIuXaWVOWpDpcq6zV
# DATA zlrnmi1ScSjN7nRCyz0DgECBbsrF9BrB26wAd+518DMMV7d3lamTHKjqKZPgTTJZTrYVkzcc8sGCm/mj5UX8f8HYptMOWDEMc1KW
# DATA 42BONR3MGX/r0DlSIw+QzmDdK0B8NT/IsFkcTMxYdAXetvxMpxCqMhPos+XQDgkH4Ary/BHwUq2zRZr6Y8y0cakkL+v0dQtcJ6M6
# DATA D6xLFnB4/AFG32j3e5uPwZV0VBhfZmydc8Oe9XHnWMQk7om3FbZi6Q5tETZ1rOJvwnAVXavjjq4rhVfP1FvnD+6rV9NsOZtRNqra
# DATA UQruSu1fX8IydGom599e1pZD5Wi3ajQHWR80JAstunDcrfbCHTPWnZI9VukpeqoqT8l+w7UlhVufKuSSKOpop3xDGrsfzLxcYSuq
# DATA UvPcVDmlAvCpnELaWDkScfXMCdH1c1hj+Gl2+5eg4df+UpTOv2SN8xtQOWtydPQR4tDBLgJFNXMKstbCIher0EhElJHaIptD7wBy
# DATA LvEOeJgusAdTPeZD4VY5sy7cmJxU5Y4ZFszJzuTc4ULB1fR/6DuNkA4Uw/5AOLBQntkN2XLiDu/ogEwAqm4HUphYCY/gY0xbq7go
# DATA bgVLFnGleEkoA7ZWl7JkUjbRkYNvcfW3WITR6XldnYlP6+giZ3S2XA7wvC03e+SyMUl7LFbpsc8AORxeb+M7ZWnIfXVVURJpEnbl
# DATA ImHfTi+64i9bLSQpsE6Rq2YQf+YWeQWBmpfxq/v5gOtwQTw5DMGPUi6ihvug4ogYYTUfbWuBozFx/3nmorbHF4uvYD1Oz0UWpC+/
# DATA tMUxteYjK7VCvXm5/xIhd+ndQm6hTXmlqNUkr65mnOB9pYA766LTFcSvr9srkA2wL3OeQ6Z+D5GZ4tH6pZLk20IHuImsV2ATKF9U
# DATA nTWWWt3eoFZTGr2WL44hpRANDCvqn5kj3bKSuEc//lhmrmDYwjHuisuvzyG6oDvH7yRlmtPrabGrFq2ota7l26sqcD0EVbT+yTCO
# DATA opzWbynVObtRzoznbMd8Bb57jMg66K9gI9gWnRjDOGhEDr4K33OJ5tZZf+u8xCB0jEDaBqtNPkc5UsOIciFfkfn3VhVXXS10FO5K
# DATA pM/PEjmJz57axrDXEatIhqxrcrXydck+QAdu43P4Dx5fpn2fDn+6naSNz3Cd94+q3Het1HIAksoZDsr1lTccRHN/hMzbc6eZFcSe
# DATA UgHlzDLNQlzDbOiUTAKH59MF25X5FptBkoFtYJkghskVpCoOAhXLj9UCG5QHpCtuPMTVTmEOIK5u84uY5RwR3CmJSO6+1OXAz8Bs
# DATA lEq/+sWGlO7VXkbzRIlexh7WGHlSMeM0dOWRb77J//w4DwReM14gUcFjJX/SBYWLNcK5hfL4DfnqaWbcpMaUpW7ouLnQZt22aFWz
# DATA dFZVfK62irvr1xw2r65qKj7XKtU0iudlMiUMQEjZ1fAeEinpcjFb0rkBQ5i1B2iY31Gke7OCcktlgJxwfEgU5L1a01HKB40ImNNg
# DATA vg+/VIv6HDYkeqvzR4RQfcSIhb/taAt1HwRBpwN/yo7lYHY/LTm+X7cR5EoXi29rTse/VYmRoVU2j7OsynjDDUwqN1ZUIKi2m7qi
# DATA tggNFhS6ahsu6kP22YOuO+rlQ60aesnP2WMC5icciWLPIRVEwcYNmbpyfWkXW/5NEXFGTOGNvIzKswTo+80W/Re5drN5rrph+4Ue
# DATA 4BGoYHoZo3fclmR1fMGtJ2lJc+hIQYFBNKWncf1yjnKJnULt7b20ylutHdXKtDO3LOiCFdpD+UR/aqADgQtssP5S0+yEYndi/zhv
# DATA V0o0OEUmOQNGu1NQ39U9fbl3fLJ/dKgG5soeDfaJPsbVJ71KITGOZqjfSswKLRdzRp1lzX2QCedigu8OeowR9xhWaLuJ7aeKRPBm
# DATA baq0oc4zOVVAVyywQzhEhqasirPq3zWmyOEkiJH1eyyZ2PaudkViQo3xRm6pTvNuya2Vpq5b81gXGhZ8vK0UOtBMXGy9LYe3390r
# DATA gBzXV+3uztp4Veu2B5xknd7BEKO61wnZz3Sx3daXuiueJ+WQCy4Atf6PdPFb7gLds/b2WzYJn9q2DCDr2f2so+a8RnCqGyGptdoi
# DATA 7C8Q2XHBbJGlmPLZGF4lvoUV/EmRt2Vsqs41mh5h/tKNbFzmaF41UFl3vFGc+Zs3zSZHukybFXWAHikCzUk1dXGS7pdN4Huu/hJN
# DATA CezjbldO9ykD13QDiLPW3XuoME7hBLhpXBbSWVl/8dFouIynsbrsxsvdulr0OeiD1Pe6G1T5SdfToM4A6nN/9mHAkjOAXILrJahY
# DATA 8fyaC21FAWaERBbQDV8qxfmUOJLBLr2Vq26oHmauN0lSwh321JccBrqCAeAFXReWakRFNBcmh8mQSKOkfFF+rau2T/D++nGi760m
# DATA hRhzjQLiMFQOTCUhIWXiZwzLj5I325WGGHjrGAVJ5tvWBqqtpqzf0Zmja44bOEUeOUxI8e3HvKedOJ2O2143NdX+1Za7t3RCmumz
# DATA 96qH8qIdQptCmmj3xPih9KZmetKgzDTlNHpL3xp7ez/ZP4EtId9AhO+9eHn69d09JVYKT77v70zpriUr+I3XN82Ww3GSXdE2yFDW
# DATA mz2g7he9SrKS7mbzNAQrBQ/jU/mQBWyZeAlMga/081VwSSV2YPEHSdMrm/3vwozuZ0hAKeq4ewlv4noohPuyC6L/dVlVaX0MnLym
# DATA w9UFEpxmeTSZJ3J7hblH5SObk1i/K+TqN5GencoyZvs/GufiQ1HePSANZKGSaVdSCYaTIxvzyWIeW5vJ9jW4qsdKT4YQCW1453XH
# DATA g2unKdELOlwPpmXt91J4IJ0pWrNLB6B1QPXUMEZQqWu964GCAfkaBvc2Jiw9urUEfx/dHGnqw+DhBSk2f6C0gapmoBFJ1SIIgYYs
# DATA ydrSdQdEjR6Xv8o4t951jPlCJ3bBAy5ZoLReaippQpaBpqsesL7KXyyNmEFitbj2cCEMps3/Rc4Y5FNvv/v8/1ar2+4X8v9bvT/k
# DATA /38X/9bW1o5jrFDlZ8sZXVgTR1ZlZM7hllrWAToFMCE0gsYhKhuj5di+m/aedH9K1/+AJP3lUPQZ/cut/og+V8873nt5dLJ/enS8
# DATA T5nufCBJSsCgv+HyKpw3kvTJOF0swKR/Yi6w1WViCj/lr21a3UexsozTX8njfN/jFDSwMqjyD0puceHOuMzN/XNVlXCKv+SHod+h
# DATA 5zuPb1wkpFr4vFosZtnWkyeXoIssh+gV18Md5yZx50zWgPmoLhiOO2//xc7nWH8wdw5C/EhbZ831QbA+4uSfmvdsb+fZwf4h5sBT
# DATA DFcFWmZpllA1JX1rgsn+q/xxxblWrhANNpddS770H1co+KsKoedbzaXZlm6mwIAdFowvsCR3lbcUppOnC8q4KN70okv4WPca0WsI
# DATA Lr9vhRN0mjZGgfAhF4zcj/imxnzcQeHVij6YLkgNtXrkuwsYzgduwnFuXK1agBzDIpwGl5mpIPpJ4fkzsqZNE694j6L1xiOvZ0jn
# DATA lxT4MtdKNLgTucjSqj18g97TM5iCFGsbufcNcrFHm5aoRp3Ngs70IhYKsqKvXS5vcLpwlHvejjwDc+ejbEWr89q5vaAAeL7Y8uUl
# DATA FX2TkRJ2SueBt2ZJB7l4M5h7Fu9y/hSSEWg6oFlKVhOORFcGW7Pyg3GWMrWTBZqJSwx+T4Iszhq5XneuU7AHg+w19vyMig+i54Y7
# DATA wLNn9B505P8UM5T59wg7jscjt7PyFSydGyfQu/iQpyXYOy8prqUqWFobB1Pr8SRMEi4aKObQ3YxXPtdqtmdsrGN/irK2VtwAWrr2
# DATA Zbd+roTnzHw5d6Np/JI6wkNor36MSnCdxPQFq8K53D7UevnWh40mwqkZrnMruf51naR0Y5LCdDFOULUuwVFd/XDbb+Yduadc2lK5
# DATA DIjpiXYKmkYQURINKPegvUfmLhlyfGxbWkNjvpxWz6SgJRbpw+md1zkFTJy6YTBb4AXQMl3+ESMl6iODsj0BdX+jWTeA15wsFDVi
# DATA toigNeXhdB6fiCNUD0sCawzP0EEVR5me8ziZJAs3N9PKMM+PDSBZK8hL4raRVR8i3wfbiHNH1c17fN8WXzLqhGalGUdmzXRuk3gc
# DATA 8VEovI0A3tzi9znmK2NhLcILllrKpE+ofL2QXkXVWQy4sKIuZO6kSKmlZllUuHzucp4u6f4ENTMYwr7yT72o786WscF0xLzH/AUy
# DATA b982iPbuMLH4Y+rcBcdZEd27e+Fh1Sq9yDU+pazu6zieCXB4+QEwU7Vv6DdLl8lvIsRsu1nAhYNiRZzWkJZtLQmNmXtUgfzO1gtO
# DATA 3PC+TG7dHzPAB/MTXsp9BFZVddUFcpKEfYT2bbH5lePUT1V23E6H1rCsvsTXvUfaTkNHIV2mGuFBPdanJqLlV2rWBeqakyMAuK5b
# DATA D0Ie5cDWpKgGMDSpe3c5M6XblR03LJFBhd7H5btNVTpdAOcMc3vPZXjWkHSYD232+1iczlMTYxLnPkyXU7I0HU+kNHD03pKNbYa3
# DATA tGA+bIz3zYEgvAelvJlX4lPpGNuSUzRy9OG6oxNOP1ixV37j/K7+0bbe9FtlJTmPtcwUFAHjwc0Tba0WjuyJ3Qa7GVl/PJ+73t4h
# DATA tHt9bzjSNQNKuPiDl6B/39fibQTvI8rWMSLBtkwUj2O0aZ8CT/GpCG9dscMZECGlDkrtelfXK6zufEJ1ePXS1HI6Gy/pJ9t+63FB
# DATA SkuPONEfy8KWsjysppg1kVmH6XLM1+ehE358qxTbZLFqcbi/UWUXFxVAfiuw39neGW0qCzE81dWD6dZ0xWBzlFKpfRvX+gcX4bVN
# DATA og8p6MuyB+OafBXTtrJcV7RHVmuV52UF2Hpd2ZAP+LKVpHbL4opLWN3VRl9IZv+v5xzWRRp+j2M8UP+l3W9tuP7fZr/b/0P91+/K
# DATA //ulRFV1PqBwDrnIi52uYvujwgIWOjO4+/y9ubot97p/6/5LsMNegsn9ZoU32PL9Sr0Wu/4EH3QmtVXOcrHXYTtfhsJKjOZ710jT
# DATA vf8gMyUmXS2nr8n3tgCeOA4mwyjYco4oWNZeDWtk5CO0DJFSBKk/98gRPy+pkKFC3hyqWgSXwI8ysH2U8iOXN9N8TJTMSme3tHxq
# DATA 8EQVZuHLQIqK/hgWt/Q9zR/X2Umxugsrm1Wu1uQkQ64IQCcInMdCefwc5nifOvnuv7z7Jdf2VoW8/wH+/Pb9z9//9bt/Fspcf/eb
# DATA d3+PV9i/+ycsBK4reQj8mXXQL3cFtVz+aZ+pM8/kfOojyszfPTgDqjUuM6DS41iA/DcPzIASp0k7fRucVSit+3zLD4hIAyRQJg2e
# DATA E382FwkFshR0BSffJLSc4QKDcmCu6rOEoORETy3EFdODZgk63pBmzhgf7j3lOAr/TM4IwZ3jw+SALcGmT4PThTLJ1M6CTud2S7zR
# DATA IVlYDeWHB88Cvvu/FF65njth/Tfv/4ZICiu5wycs//7+b6gm/Pv/BI//kcrP/zO89C98ZLCkgL4QiwUiHUNASwCYm7pTlgkomES9
# DATA DhJOMJ/Ah7sHYf4vWHj+N0jk7/4eqAZh+Q2Xxcey9EApVmF6rHf/7p9hKj+H73+7El4iGYCwbiILBPtZDu7z8owwue5sZAWW3upR
# DATA 7tbfwia+Wwd7ZPlm/S12eNcAzt24/Fkll441Uy6M0T1BLKvnrbcMpS78d64G42EqBSvGhA3o4jxaAnUyyXrIxoRzvvcxWZY2N4KF
# DATA gGX41bt/ef93Jbv4F5Va2bmrFXeuPxIdfyzRsApfzZ4/EW+mpy/cZAfGh06NGe0v3v0jfPnl+7/28Q9+ADKD2d3Lsx5/7MWF2FQB
# DATA wNvSyisAqFjgyk7oo4qEffCsYUv9nU977dc0Ub4dgn+Guf/83b/A//3iEWtNrJgudyH+/T/Ye9vmNrIrTbA/81ek5IlOpAoESUml
# DATA ckGCPCyJVcUpidSQlKvKFBsDAkkRFgigkYAoWmaEu929PR3tne6e3Q+zEzE727H7dSPsartdbbvsiP0F0l+YX7Ln7b7fTICUqjzT
# DATA Y09Pici8ed/vOeeel+dQ39glU/Eac6NEV086DxFr6Uum6ftXjf0CDsCKsM9ipTc6HSJFX6EjsRIcBvqcZ+ZwMjqFK1FbfdKeTQZC
# DATA TrkL7+hTYn3F0gmXU7OPBIbmuSwgezFCTBzx50KIf/Tqn+Dvv3/1VQIz/AtKP/JzygKCO/E3r75MPupPP54d+gHc5XpKawwc40qI
# DATA XJmN4EBF9vk1ITgoMLVr125c6rzIZsAB/Khik4gIqAQSFa4Ca9qdhmKfk9AHSV7W9CW+CplxycpvpZ1aK/hRZJT/lRjiz2WROKeK
# DATA 5EBJYKH4jMCZSahWoIcJ1+qGUqju7tui14FvRGXW1CrhTPv4W1LgygHDhG+1QB7aV7LQAY1dSU4onMjGJdZw4KzHy2vX6KUTFSMd
# DATA 0VIJZWAlwUO/U4KIFw9j9x0KM+tN8dA11c6LHklsgrZk092gCtiCLFqSHarG/wgFlI0xINM451aEl0p8qrag69BF6xtnBIzCwJPn
# DATA vDiQ/KD6s1Eh5IKkgbRyb/1dKMIAfbXPjEMrWDaD4ijF4X7klD8/trDJaFRz3AEcqVPG5MidC9WCeregmlAqjYz6P1Kv/wwG8rco
# DATA PoB8F4qe8OgLICs/Jj70pTclKL7CV6//yjqK+NC5GhG90bCL/aOztsTJCtCYvWf6kau1NapFUEx2P15fhkIxumcJ3l/ASjJpByKf
# DATA lgUucwfTSRPkx7ccZk/WC/K5mJ3UTjjWXWdmtcp9u4wXlO/iV19EBw/jxrX69yRX/CbBTFtIMuHBb1/9syU3II0qHDvnggH9Ipo7
# DATA OpWaFRkfskp0NO8X7c5hMRrMpuKMnjYa5B5FbxHosiiJ5Vc8tKYhBCgswMIJUKACiwtgcKEhIRJ2B8yXiJ+/o+3/kyQ6sb9Io+NS
# DATA IygWahp52xfIxDD/GBylv8YMaHycLtQ4tYg6ay/GHe1z7EQRgyZItU7Cy9Mq4oz6ejQJd3nwsYJtiPohlM88EA2nojnCrSrrmJNr
# DATA 0tHw3KnSoR6oQBBG310MCu0LyeHr2cHBBQ4fERgtpyA1/Dkyh1f/iAfNoqCa5n6FNxo6lkqEKb3QMIMj6liGM2ENzKTTDtbUrii6
# DATA riX1XH555T7zFzDqf2QG+/p/gb+/nLPSBtLJ6rKNoqGcKq1bgad+VSFitprT4irqrjZ/jf8TLiveyWBZ/4I1M3xoL8FtaGy2DGXp
# DATA PU2IMjNHl32KTbkm/6K91+ah30ruDUBi63eNERQ12AW50HFbwmRvG2eInlNKy/SiHmZRdzAYnbIO0J+4uppKfds/0D6p4rq6dnDu
# DATA 2PJV382J1I9ow5G3glwUpOUF3JkoK+M/0mn7JZ6usqOnBDX0hGg5LS8F6/LSF6HZnWLdET5BShgV+t12IRI6HRr1VJ2h8/iyFp3n
# DATA ea/Gyn13Ra9evXoPe0RrA+d81hkQpe/JPUW85IfKtjE97qDGQqLb2HHRUFc0nrg8QYNPSa5Xg0cUygJ0/JWTQjnUixqGoBT9sALr
# DATA xUgVwes/SBXafQqn/Z2WDY1UKXUolC76QX4eRuBkAv7tN1QymHyk9qn7J8qFihpJOHILKKjKBJaLAESVsqJS/xA0E1krjrYCV4oJ
# DATA 6zGnxYgbFTBPfuJ4t0WD+52K1JRIrDRvzf3mdVIS1NLDweiQEyHw1afEA4YZ5IKwU95MXJRxtuYxTldWCcCxpNKluICJm1aJcZo1
# DATA yIMLi2q/FzHNF1j4/u4PQZiBsVvqGHl2a64cRLkccpGjOEdAuYBw8s1m8GbfGyeKVmke6aSQApO1iozY5vjhpcRn32Z47bTztNpn
# DATA SBtEF6vP6NjT30cuclfdVlVS+cEtNixSdS5aWPmGXjYNugr45e9Z2xzZJJbGmRfJ9T/gKti0HfVLVmpea8kY/w9Dh/WzIB+79AqP
# DATA iu5UMw6O4qdQD5Tq8WTs7NBnIRKJWr+iOj9Hu/y2t4NyyHXbU8pyf+KUejIybzG3T39m1OkNmYunRqQPcXdpihTwXr9upgGlNYso
# DATA zk6S/WHjcIaoLSXVF3lpPeqm5s+MvsKqiQmqjuWzVxA2dRvQkL1DSwBFhL1Sm3Siwp7yRkFUJPo+m+O9y8xo96yAG83GC7jfrV3S
# DATA 59DJZvT78P9bW715Y83P/7568+bqH/z/viH/v71JZ1jwoYQLLefAAkaG8T+FxDigNiGfwA3WBHsDnULJeTSbclnCFYEi6DPeGRSL
# DATA p37rjsZnb57Urf8UOq9/TTvTxSPJVaq3yQBFbkaecZ+hGzNaZqk/8oxGlJhypGap41+zIf3tppDDg8x5WYbAKKcYWIWHnW7RbdKl
# DATA gaxl0GAENgZItRoqp2yzRuVlO0PSQ3/osQ1kAuO52xI9/SdAA1SsAnBvXB2QJbuovEoeavLAMq+hg0Ynsp70+p2nwxEI1l3WeYDs
# DATA TLAz01FSHI9O9UYhIkcbhaTZmfSEA8hox4jtGz5myxO9qiejMe9OJyZRABxpCjnHl32XUUlwXPUDf9My7p8NzjSkX1aizPmzsYhW
# DATA Ab1F/ky8R/4ZDXluqhM1Ms6GMDd5T9iD/wcuC/+MGragITIBopuK69YWTeuj0gkpuCMTs+z2R08THjFClGwHeozrb9brSvuYsY+i
# DATA WwXrs7/y3S7gOvbqd65zBfZZQ8XCDWza7hCAhe01LAdC5+WzN5lJ3tfGzVkz7sP1xMQ2CM6xNUHsmgEfE6R5Z9rYbW8+3L6/UWOk
# DATA 42kb3xmfWSz4x8nqCNhiOTQ9OrXJ10Ba8OY9orttDr8W2TH/mW6pP4V5hCsp3zt/RT42v0Ud0u/QvozLAtfQX8PMBnfy37z+Mdvf
# DATA 8fb9S/ZDJIP9r1//h9QFgmzLXMtVVWbbcbJI8VHaNPsR4UA5FqSZMPxzSnpV+Zn8EKdnbY0SND6HuxaqdWU24AFdMRluQj2F334S
# DATA kHi/mkaXChNadOEI9KVTJNcNpxgP7gFkz1CnYrnK5vCEtL01KR+HwpasArhHjkaoVldEpxASF8iP1JCrQJT9tPtg6xN3P2ndqS6y
# DATA s/FRWES/vb+5U/F2d/ueV3+pxnVxAonbjqjST3HT/crekmwjtzZl3JGwon9MvexHfKree48NHKWH5wID+wfY76zc+RkN6RfJ679g
# DATA ooYuudUDguNE3t//JP67aiLwI6B0ZG9GBdKv0IMXHrHLW81q4NYqCBBeK18mmL9DO3l0xuPBWduldvwPxmXRRd5hp+qSQkWaJXlD
# DATA SI4YoQ5pVLClgcvv8zk+qOPz7fbO/e2tB5/DWaVfsL027u1t7+gHW9sfbj94sP2pgKnal1A5H1DsiE6HadOxMtacM28dddJE6k4J
# DATA iTioJ+oJU4cDZ4eHBFlZvHRFQpKsipgoxdNMXZTmfsleguTq82txN8BdgQRYfJ2Q9HJxS4Zw3GppRePai4DexWYVp5yx+cxbM1w1
# DATA AYzgQG2xR78/H0tRXEWovDsA6dJpWWJ49JVC/BUtzQcKtO1+zwZxD6ILQr2atZvYsMjpgFn1kvekGanbmUkT7Y1tdIbkzuWtsGBo
# DATA CDyzsrSukL6PrQh1Ja2zeaKqaMYplUw0hQtKrj8JBlkgHHRNxoAAtBGfEUeii46CHauc3goT9noFHY51yxrJUlA1vArqhmd25c5i
# DATA qjPnqU4XkGj+I1DIn5EESK6Dqm38XAmM4S7JbPnO3Dj8MdI8m06amRY7LEbT4NQEc6hDiLAEb6rZUGG99lJNgXIvAomNKfrnIvIc
# DATA CGVEJb5ia0QCjAltCL9mB2pjNiGuQq77/0gOhuRLSKI3xZKEInOde1hHZ1j5K0WUZpa76Ml+ivqCXXmo3VIFc7l9DNdCdYvT8bRI
# DATA KlyuY3lqS2GY+yyQgekdPYR7NuJeyL2bPyIrWnOFc9DwEw46Up70ePFxb4pQQQO7SPZHmHbuYkW78s0MZkFZqfH3GC7Lp6NJT/+G
# DATA m8T8lfs7E0/xZ7byxDV1EeP4ClcUxIE/Zw94ZhA/Io7wm4QWEgQRiVtCUf31X5HJ6Z/LL6AaZMyoLGo17DvF6qllqsvwcC/gX386
# DATA yxHpFf88mnSenpg0Kg64UNlSCF6RwkmDAuKVorBiKECynQ+f11AlK8m7bYCaZ/mZPNVVx6LSOlPoPEamTdI/qX2nmb/AFdlPnkwP
# DATA 3sm+g/vAhNpAjRI9g6+vtRrX/lVqk1FMl52jkrsmtTJKEEpRjYceXcUXDFiHSQJ0eQ4ZTdpN7D7SkJbeiqqyo0HnadGiKivsCVI/
# DATA /qMyIatEyJRd5Z2wAXnlQO3C5zLh48noxRmrv7kfziGtJ8/6w14r7XZ6vbPU6F303Na+c+eKlVa0sXyQuZPL1fH81r4TlBULJ+oa
# DATA 0aOJ5FGRNTUNqfkJ3IejIaGlqQ+XXDQslCBmQ7MMw9g6yPBkCfTkb9pOYapX6i9ybMea71oJh1xMLdkyOGsc+vi0P3R83tWhkx2C
# DATA k3KS/UntSXGN0O8nZL59UryT1fb/5Dbs1drtLICOtLwheDySzJD+gbNEC8BTx4+uE+Ye/33jgHdczIIEohhxw1XLYXVoA7L4uc1p
# DATA H1pIMQiSgD4VjPcQAgayPZ4z3TEJ+JaDqGidOukLdIZuc+nLlCNRuRJ8JH+rml6qmsJsOG5wFeJ7HHGQld0T/j7icDIk/i4TylXQ
# DATA eXtJejSqyo31pp6/oz0sGrRpsIEsWfYfnnuXW5pHhedG2drDvWNnFywcbaLs1Pmc5x+QqeDtEjnEz0mA+AXKCiQkfEXXzJ/zky9Q
# DATA mvgd+Sp8ARLF38LT3xDTmeQYI5EzBbltX2LoIoOXGA7VIIWSfvP6b9JyMDqdbhMBdeqJpZYJ5DRmSVoxbJRwSABbRp+kjyQ8FgkT
# DATA K9e5hYKU5UF+n1A5SqxM6+Ooe3aV+9DWAaGnak1WkFmMcoGrNPPUBDUfJKDCv8rPv8QWnbDGy1PMar3He++9V94AAbGf2ysCvVeZ
# DATA NXt9FQGi10OoR9Oe68iqLcVnRd8ThYmphobPCXYM7eMkSNZNNg6TCG8mPpBUgqVm/FDCegk4tEqmDCHKdJ37/JcD67pv9hppe02H
# DATA 8EZAHyithwcrJkyFccVokpmDMeymJ7soyUeZREj46U9GQ7oR84zCvWHK2biLiERUEuYg84QCHnyuJ35fCfC4JOQLZuleFLGTy4wy
# DATA Cdk98qdfvUgttwJaStJyBsvKfUF5DbtisvIcuCEui0l51tFGcA7uvug+qd1I1gYqpE6okeu9a3Pky28le8c5cNximqhdh6epM5se
# DATA jyZ9OHX957kEHg7zU+zUbRFnOZsQ273GCMg6HY3CnBtHyjzVH5Z1gTQpk/5Twl9tuceLFsTSouvAPl73ukXXfC+QyPiR8VIn9pfX
# DATA DhgwVQnBZQI1C55aioYWVVejkrLjvBGlM9ZdwNT0Eppp8rqdu8CEZvnLt6hN/tzuyDf7TvkDckrHatUhRZsA9QoJuuAH6oduHnQL
# DATA fTSVg8Qge8Awvw+7fpmCUI2GRB6TAChQgfIIDocXTGoqMSeoLu7t1pnC5o7SuiTbUr1UFAd9vfA4yqTzYOhOLwPBMSYtxzBMHcss
# DATA J3XX30iMyTUsqsYq/mbptdS44iuwwT7IQpPxaCDeYPQMFmCZ7OAzcS90gDlt3Yvyio+gHu5LgnCllqgn1yxdC6rG+10yPgs+ivue
# DATA HHd3FZmkAgdem0Q6Q/JrO4DzWG16e6BVRoSGp937K6i4gnZTSkzlyoTRybRglj4GP7XgBFQ7+8rj93A0GtRsrDj5mwe9O+VV0IRD
# DATA Em6p2catQkINEe9mopqnz5rkxgHyTD7GP2q8jWxbngpN1tY89wN+7e/ziXShqQdjBlzIiItzS9bATiIxFAEafxqsTkVdeW/Itv7Q
# DATA FwM9aYZ4f3CyUAYwcs7CnwhJWJa2G2cngzTsX62iAkr72Ji+wMPARmgaNznK+iWyIOdshYdDZByBtRanU+sNcnRRCVX2SpvmKu/r
# DATA 6I7SPsmBV6oHaE0nGdX+jUxFfveHBBJqP2JnNeAUk/y0MxjYt0ytxDPSC3sy1dQbk5PvbEzheXZVmjPgGUEeUuNMqE4huXUqVfCV
# DATA 1uIa6v8T7lu/Qgv5678SO88vnHuVvjPptvBWRno7KIWqPBdbAY3zfMPCOPi/MT4lZpodUZ8MopGuU64q84lWwaPGFMmtklyIdg9G
# DATA s97RoEMwjenTLp7rbEEfmZ8zehEpMxEgR6Ne/ZZsYT9L9h7slgwK9v9o0tOaaDHpLGA1Mhp4tdMWnhLzhZ4RhJwvpnmHDBMo6Pc6
# DATA A/jyzWbgR+xggSrcP8NLN97K/fEr7xHdJddugH3ehXcPlZu57mcWt5fxIHH0Cw5wsfHh9f8LUVd/VTW6L0KV9E9f/6U/alLZ09m3
# DATA TjT+rGk6oZeWf/gX28gcPeKEWjdv3hCe9mLSOYs2YhMfFi7t33Oa2uTC0tq3TXPz1oLMmWbm6QUG4rx0J4DNLp1xn1pA4cXMVt2M
# DATA 6ZwMSTfmL99/ZVPC679J1h9t1p3FQtgJwaH4afIZ1By4LhjkCXFdkAUsjjsT1p7OsdaKs0bM8kqE2JFnIsYyrJUthlSTVcrK+UrR
# DATA Uj5D9csrcdsqbSRwQ01oYIGN2QhkZgBN8g1j+WQ0wMmoaYuVY5Qyo2emJXhVxjS1gNVbexBGp3LJ85U3pjNrAuxKH08IKHw/hbHv
# DATA rx5crC9Ba/Ys41rd52GGdclKst0Oj4eUzFyvSZhMlxlXzEnVAC3ixgvkTst++MWBMxnVndI8Zf4Z/E8G7yWulK203DaSV/9AVPWv
# DATA yMfkp2ge/AUV52A5NosrqyLiBX5Fn/Jz4Uo/lYe/0gA6PCWePAUPSV+JL3mZUjULRghr6dlwBRLNeR2eHAu0C6fo/6XYuj+3p4Y9
# DATA sAgtx7gkshXUIkWHne6z2djyX+AH7EIhJ27ZgUmck9GXv5fE0So3NHpk2UmkjQqUbk0kobOfI8G0Kq0AUbGmLb6kMHXwBP6LTo68
# DATA /ZtGri5Js35OSb5QVNI/+TLUhOsr/BgfI8BqE/5gyZ0w8Xgg0i3+kZ1bCK4V0q/LvqIilp0KgUHJ24Zf+1y9mlt7jhSO0JMFfJMV
# DATA 28ZeCPd5p2VLuFBet3Oq6B/FxnCl5dXtBX/R1QxffihzmHpmgbBO64LsVs3Lkh8dATtCTWNLXE8cCnolTgUl2UTIX2mUL3WnHRam
# DATA dmYaTXVnO30oYAVL2+KqWGALeiUsdDRP2wJlxdxMavWqu/A9LMbaf882sy8oF6KziGq69FRmghktlauQgrBNlXblBZahPbjM9t1q
# DATA yFsezTwBkOsVabxUY282mEaVqCdt6zAdTfLiuKaCTnXv6748U6+wCvhrpUO62aWqzTSp5V6s1XTHq6TR4ebX3Y68tlCFCFR48R6a
# DATA L9GqyvDO/WGjyKeSD6CWSiYJ1ua5wBdk00f0Cfq4Gc/+Ti/5BPGzNPPMPlTCMfvwNzopIPq5sGNMqptzWGiQfpv2yMrzzmRl0D80
# DATA CLArwFTTxV2V/299udIMk6Fbf8KeqD/j8BAdp659Tn2NBVzSQdL4L/btjQWLX1Bsuy2zfKGckOC//8EGjKI5Vvq5lykqY5DIHPYp
# DATA fUMqqfmYI5kzCae9m08wQSCUkflvlk4NscJOr42Zz5UQbgGroTJ50P9B3mvr7bIvm6B6QavtsN5gmLXQBrDS/K0oqisb0hlzsF9W
# DATA D+zhRrbTeXWXItu7aoyIxGLtzQMrCyP6D1sT5VQcTqgeunteSnYz0C4XERzvvNKkAZ+QBxq5gSbbeGrrHSTzqoMg/O9U8ke6XJqX
# DATA +1wh4X3IAqoLFbEDu6RUAfcAJ8BsQV/w/+L7WFAsxF+SKvArdNlUV4BfVTqNy5G+zR4WvxXsy5+wRM9+gSVz7STXenFmTsE8+r2v
# DATA qehBtIr96wws4lgC9Lxl3nZqK5+OyMw6sOrxNZJ19pyMSswlZLayoE0Np6GkUnpj76e70gN3izuWkoc0WAOsb231+zmqSzm9fOV+
# DATA F6WP/lCazQI/KMbNo17yWbhQ7I12BSZl8k+cvYK3P2QB4kMa314+/pGzctIv23sLemwdF8klp4UzmNLwbbk9QgRoKrxOcQYkQLsx
# DATA LXZdviTS6+W9R7hB6TvkA14Jtl7BxnKFUCy9P8ciWE8sqaV/dGEBrmTVdmy3KoGG8RywFNjy/8qqZO/+TqCVFDsZagW+WoR1fylo
# DATA ui6sDev6fk5xfoiB/lujX46MPDZg/40SAuhzx5SPJcVSa1bQ2xtcmzIQWhKm94LqCe4nXpBd6Gh7EbsrNe3huJd2782NsCTFy5am
# DATA v8y9RB1MW3CqsRNqAy2sc24q1oXKMvGjT5KOfw0UuuYGU4svm2tPsdQDmQsy7TQTWC4X2RL6Ni3X/GqdwiVUCo7Ln92i65moV8LJ
# DATA jBO4GalvlQSjrnC0XArwibRAzsCyee6ASbJgTfVE23za0+5YogEvEAP5n2NIokCZtrBd3yP0p96l4DaSGYl6E1L0+u91XAMaF5zi
# DATA Wnv5BbEyW2GptJi+m6pkByLF6ZckXP25GyBlND/a9kU7udrcgl+oErsbDz7c3dtYf9D+eG/v0W770fbO3iJS4JG2uiQvq+o6N4rf
# DATA XwrCuaX21RbTXxPv/qkizUTSqZJkV40MmIEfJuUCrcnEow1Ic/+GNV8qtCG2t4zRf1HVmiEALu2VVqywhLkHq86qUtOHdHGtjHTB
# DATA 9z/TDdm+8uyP1gslXPJ1iet32Jxh8UCuY9+xgiAhdwwKjm/qy/TDne2tvfbG1v32/e2H65tbeMW0rUfWyB+tb208MMXUGyP0on2D
# DATA E6Vb8Vnw0JtEdlXFICvMq1ttIfJS0mMLHqtWgw6NKWJx8Wkj9fJKa1HTjTtnIMM//qD96PEHDzbvqalQDVF4QBh85EIlVjnh7g/Z
# DATA W0vPy76r6iQFz5AUsSTwn3ae58sR6Dftx7ukwbEiezWycSybWHTfSEGVas5may3GU7B5Ycu2HHu265a2JC9ENCu5eDAETZeYqCbV
# DATA JHXJRfCMUJVoU0DAx7VIc3WL/Dg9C28BzjWh9C5wYeFVNTg6HeY9p8GYM6N9E3G/qMc3YVZ39NMHmbXN5sQ4X5pAxI73wdIlaMA3
# DATA eQhfRmhFs4JSnLtLLdssIFAPFcpS6cLHS6NLfMnZprVjA59By7Xir5tLb97G/IX6OviGKwDo9ss6KQ6PYuo82CeLKv3KaCvx9zG/
# DATA TCm1FFz/FbFk53LVA4oRkGAEKzD9vvbQsEixh+/JDMqKTZA6z3V2Tth/vbZF8bXnQ9kJZbFFf8H1sF29ldjmU1aA6wskl8EOkk9f
# DATA tVDUmU1HqR8Y8OYWRrveUh9FO5mLDMsU1DZpz0+RKlZjW8RfkbS+pU5Y0nBL9fjSrm+Ba+MXbsq8X9wuycOgw+a8y1Nq3AnUbiUp
# DATA tUX/tSx9LcdwAoxAnG75H5Jt0QLY8u2BIZ51PsHs70BTZZO3ag69sw9DNmfbavJQ2cyuta+KVlqXMMdSKmsISWb8FZxTVeoaZlfz
# DATA iBM/iiEu7CHswnuqylbQCHk2k9qmJR31PMWo6eox2IHrRN3KJoWooT8xMVKdeRWqPrIDwrVr8qlHtmgmbKc1OzChlmLmxe4xGlbH
# DATA +QmeqfGk/xwIHP3MSj3oI1Y8+MtxyV7Yt813vmOHm3YZbEoMn4Q/CSE7dEUS8Kl/V8V96pJsw+8YTV6JOCDlSKVIcA/TM2m7lF9n
# DATA HIxFPs2ekpLDfdt6SO7FVDAkKz65pIwwr6LLiQtlsxe7Z5YJAvYyHpjQfelldbCD+dK/ji4w1iutBfofiUjnVo0PKT9w1cvSqoez
# DATA EglUf0baCc/bxWpC/ciW4jkC4jI3V+xK3apPlxO75yowlUE9JpzPX4xK0f1byQPCjmDQ1Fkhie0ZMygtkvHsEEaUPN55kDAyH+fr
# DATA EQgIRkKCGZ7kRdFYTOfDoT2YSHKSDzgPzFBIgGxe9ggsjW+Vz+YAU5Vm2SgzZUi1Ho72sDcG3mLTR3tHqLrIkqpMFBsPt9Y/Xf/u
# DATA Rpu1TzB17L8c0+rQsqhGMgd7ByjDgiMq2+oyIoIr0n9f2JlNvqz2ZwsLHXgWoIWOVKQavJTGprTpYiqpOfQpqp9PGPkGb7ML4orF
# DATA QMU0y9OVluCLRQms/iikP3Fabj44CPm1VxsxEnT30wAPEgtoOvYtzN5BMbAmZrcgGJPjvD8xkdUiFDNUx4upQOIA5z4TOmCCt3U9
# DATA aNljN2O0uOnHyxpr1wlPpDzQHJ2YxeZZDfV0AjTBhO56Tnt2cjaOu/Xik+1geztOeW5oLqd9kPgrpy96kCldRQTvDv92IgVjxTQy
# DATA GCeREFTuvJD9oabfAaVcYFWFd9pjJfd0tZoc7aCVcpyRFc7c5pSEWPu7zAdPiEf6+oZsZaPUYeos8setoSTJKv2NpaPLXIQdsRyT
# DATA 4E0TIjjDYVKueB/1AEQj6VvE2V7AU423cHl7EMtmVcTIsmy4IDYc/c7HOmq7my/DIZ3kdoB3Lx8X+sfhrD/oSVw8XC9IrYIeEBWg
# DATA R9dq++lyT6AoZZrY65erJHc70oFe47RbLmKvN0EBty2braj0xky80zurCshWCb3Fm1s51NdItd4MMVANZH0DulHbR+z4/EXenU07
# DATA hwOKq99Mo/Dx6GLI+AG0s3RLjTHsvIwSSat1IL3/8pi14USgsDNIJTDdEAUw1AkefzSbtm6srooCmdNhWB3c1X9uuHkvLuKUZLul
# DATA sFOSHf2avPoVGzOXVWTa6x9Hvd5M7OyXCnaIsanFn+6fSM2Cnne/hoNI2Ph0mRO6BNIeki0bDFqiN8rBHZkmcWzFAd+S8UgMcp5n
# DATA rDPvLWO1fF+W0Issiq8r9aks9SZsYB2FD/ezyG6KRBsY3NaFmeSCFgyb8Vlx6BJQQv75b84GL8faJie8xYHN2IQodW0iNlUY9Cgt
# DATA Fo3D5xQf8Ig4IM+BIJbvVjS8B6VWKho85SoNbwTK3+aqihtKFVJp5mhfLCQcF/IluDBob3VjNOcKIjhZMgwBMjL4vkUEHYXrbcyG
# DATA 5KV30i/w2tQePfOqC92oXOGBq6lbaFgCgOV1wgBj1VX/Thi2mXNORZCtrYNjuwtmBuvadHWuBOKGb5nz3XJPdEQ8Yp8BFoeE7MMu
# DATA bJOSdnHCErRKI0Z2NKdJK+bFOWnKQ7OEvUl77FWWaWXbPDoQFQIceYoiyekUuk3YEOUyAEvlKWgPz/IzG/j5grTYoAlb8W56HheB
# DATA bJAYSqWWV6ETvyQXI+Q6/95RzX/9p9Vc5AM4OTmgNmydiy4nBapVmaqBKy2fLCzq2R6kIHGgzSl09SfzwM0biZ2HXXl3ia8YJp/Q
# DATA vqqOWeTSB8aRvS5CW1ywbeqCWNtIH8g2JI+Q+gnXxMDQQIVte9zpKxYZWF+IzZmHdYZI48IO5NM8C4Kn72GJzuT1KUlhVr7sJmeZ
# DATA yFScQckPQ5FoxWGy71skQE73rv8N9o2pZZGMpmLvn4qG+aWa8qa3AvXEngMJKCIObz3OGlb0BnwBc2qXRGRgu8R5cJNY/LCrLK98
# DATA d9eodpFZdjar1Yi+90eZouoVyVR1LeWZfCQOQ8hKrj0KnfGKulDHCUAoNkXFPxGLlPBHXYvgznFNQTh1NmdqjPzFhj1b7qq7Bv6L
# DATA VvVmdWhp1K0n0Nq4vuKOuHkgEKa2OFjetE/RYiW5ek/ODEZcMQh+hXIw/3/gqwRZ3J7kgxwIr8esYoNTWhdlhHRkeBeQq+ky+mh3
# DATA Mx/E6zwKqijaT31EQzLTLINCFB1nDE2kFMiSPYitDx1YEfczbX4vx0bkmvyRaoWXN7F+uWi1nAOOFOh2P0sslmVzo2shzwn5cYmp
# DATA cj99s8lSdb216Zp/zqrE7TIQxQW1kRH5Qkd+tJQHczN6WxYARow0oxuwuhM76jdKQkVGBNL/UnX2H3aiXkxzrPTDK/m0u0KlVkzE
# DATA CJXp9DrjqUBeerEk8fvhgtqG0vRsjjJU52iTLBv0o2axJzuYX8tOIl1lb2seWb3gKhuw2DR1oLwjN9BgvUNNUJrNg5hQuqIg4G1x
# DATA trGobilgaEYq0tKeT3KjclFM5LG86hfUXAU1tQeds9GMYrYcTh7ymgUPZMBvSll79EKCy7K02FKIWP4BfL9BfwIptq6sjqrSvcnq
# DATA rEqali+UVukNUfZ0Or8yTBtz9JpRnFpvQWIQnR7yjUbGCcCzsoVcit4OLhXpBb2ewd3kobqULOKYyb6GdQHzedgZ23eQeTCgmU5u
# DATA yLmuSbHP5KS5iD5Irot62Q48n8iYvsjRozbDLd0BQZOosemMfeHLKpTfhsVd0SxORfJHu+KkJvHqVHmr4mPkJbWyCTlBNS53gAe1
# DATA dKUz7q8g3vcKo9GmbAvHNnhfrCjcrDGinLBfu5U/uEHGrja/rXnviO99DDM+gHcvFbZ1L+/0BJSdpvZkBBMxGva7NVSYr11nhKLT
# DATA YwQjDwrc0Z83yzO+c75L6hIn9CMvLWX5eZdSXwK7gpmLJVi3ojP9lXGFN+3fUCJsW6sWOBvABMc/Ohz1zlwAatVT0oTVMB+tpKXF
# DATA 2SqHPPfSBWC9FiZG5C3vPdUaHt6q0vumpOzafvFgBMdnHR2M0LBTp7jgCoh01r0YNQ1p21BJRpatn+pEUuw8rNLh/hhT7P6WwV0w
# DATA hPt3FDP5C9TERQR7bw2EB9l5sRtoh6tSEzFIPgOCgOg7ycPEa+RaBYwRSiWYRistksePN+83fLlQsg+TvxXQIW6/K6E/N1dvZlVk
# DATA YfHNFx90bXuXhlm3przuTgUMw06EbWzChQlloSNZDPJ8XLsujDKuOuVgTYln/a0Xks+R+0pZKqv5o1f/BH///auvxBSKUKuM0hPL
# DATA BB0Gzf5aJ2NR+SfYbPkG5s8rlpwzX7/+vxvEgV+8/msM/fXTxeDo0oiONuR05XKXtsZ+Y4JXvxgjLEatM3lamCR3+Avpq6Q8bykd
# DATA deqpnumzBtuj6E9H50tPUCtpQoIiFateppGO6+qrq9DT5lh7eIMsWAUafpaZmVtma2MNs6rhmSN0SZ3uZ1IQB4VS9HdjffJ0htvn
# DATA Eb2pWfJtq93ujbrtdmZ92UDPwI58Ukt1z1J0cBih30drX1mGtGFIZWqwrffKdG+NhnJMH400IFysQbgpIt5jncDGW484zSZwehDj
# DATA erZ5Mf6tkVSc7jppMesxoba6SyCBLWup09S7aOxMdeV4OVw+4Z6ZustApReoi3xTsttlZQSRWYpV1QZ3dXWRTTGhLe2ZlC/gU1gK
# DATA z36nQr2e5st9Es8NJC/u1tQzLIjVwMk9GO0GCpUm6AF3P3nkUln6B0sXtcyhGMORi79Z8w4akly1jZEfMsmohKiXJnMmw870uKDz
# DATA BE0VAZ2X9hJrnybcSAWxU520MUH76A8reQToE75jumOQ37wI8kOunvLLRInJA402Yv/mEGf6bYN5h0kFKAm2N/dZOanjMDRFPmyS
# DATA YZMSi3zYWRlYpXXUHU4HDgtzbMIevS3NxE0aI3IB46R0tRQ4NnQlk6Tc93Y21vdUCu6d+5/u+Om465wMzDTDd4OicdSjBuy80Olp
# DATA SlcDbMEVgGg0jSN8UcP/1OXJg+17n7Q3PnPFTpdbRsJBeZeQhN+bnYwLm/DP3TRKRVFP8mGBntidotvvt8SfEs1Rw2nreoYMCBa2
# DATA Ta5z7Tbt13Yb91u7nRo/1KL/dDg7oQXHPzuDxu7mR3sbOw/rifn98eNHtpcWP+d/alyBzkJ5rQ3XfHLt609r6nLiCDrMEW25pGaL
# DATA o1pG/SQ/Y1E0IpWz+LV7BlT4ZONFf2rZaz0owJwr0zg098SBnfa5tOSJcZkKm3v1D0ZU1ZcRLbcGLhNR9705LnsETGUDoQgsDIZR
# DATA /u7Vl4Qy+Ud/+N8F/3fSmfzgEOjG+Ozra2MV/nfr5k36F/7n/Xvjxs33bqln8vy9927d+qNk9ZuYgBm6C0OT/5Ou/7eurMyKycph
# DATA f7iSD58n4zPgo8MbS1evXt3JOz0477Q94I6OsEAE80HO3HRzL5Lp8WQ0e3ocC6CC8g2oZUl4nJLj1W+0KyGVQYrVm6qncHWn+7P8
# DATA hGvcMVy41U/kAurvUbFEziZ4EYMiipWipK2KTHRjQGXVn9im+tu+znvPnL66mjr9dNbvcR+EYKo+0MUSqDzcloGxdAcwoETbU/n2
# DATA q6+W+roDg5Z7uE4DLoYQkBpOxphYqd+DF3bOI3Y9IQFAQoyMs/qS7d5Znc+c4mqBDxXTXn/Y6Bed6fSsFjrIuSNIH7ITaGIFN0G1
# DATA kz66qLMsPRpSercO45WfqO+biSsJS5dk6Rvyb42HTTyKR86cpj8cz6bqpZ7erdFOzipyX62KihX1TrSrMjSOReE3bSlew/sK3dRA
# DATA ahmjuQOFyJPiKUw/HAfY8nVM7ghtzJ0fbFjXD3+g6Trv3caDQ8fliEONSL+F4V1mMOvjvulhu90f9qfttvSMlbOjZ7ARUge1xSib
# DATA +bqsY+2wr45zt+R3Vw6SL1nrrUEUzrVazQTnoe3NTXnvJrznrPD8p8oKH/UY9OboMTzrmDkgeXM0m1pnAOZb161qTuPjabUUxAWZ
# DATA LUzv9UDXrr/XWIX/t4aDpQziWAZ/NJtr6fkiPd7JT0ZToXWFutFzdAIvbSfh1OS7ux8n09kQR4aHAUukdnjR4KhBa0l/0YLyCuqs
# DATA 7isot9ML9yvZh+T69tnyh6PJaWfSy3vLjyYj9DZMzHLab+EvfGdm4JznziR1WWCCJF3AuduhhYwd1gFFcducP/vYaYgKUpeg4lw8
# DATA gTH9o5LaxfnciRKjhFHWvKCD5pjCPa2wzRXxY7p2zZ7HcwdpWC+Guxek7H66zslefyBR8qhg/CCH6+uEaJr53M8p7TvakuGiNBep
# DATA fFTzD7T4+uLHRBdxWnhNrPsRvc0aUjaLj+MeJyFf3hM4ZXeiXiyfnp5Szs1l3SrjmZsWw5l1TPXAQ3Kg0LitJhgxWbthobfgSf1o
# DATA Y0+sqWvZAi6ysFHCHbZj7R6cH7Ta0dbBCWzhfzTZbmny7cChhDYQuvJa+5qv1sQQlE3s5jyjmJvt3jVJ3biuDFKWXarMLIXYz1JR
# DATA ltxN/G/nWYt84oUinOoN5iCGi+jkaV7i4SVs2Unuyj2J+Q9fyEikHchYgohad6qshCEOq4sOpPeXVzPSuJvX368n765ex//cwP/c
# DATA PKdiasPeSa7Hm7ZNOUBD1AdZ6eoHUevzFoY2c3LU6Q/yXpM4RqI8Z80gMjtwLbIQtaiNqp7s8eaNWawqJu/3PivwyTAnja1MzG00
# DATA G6LDxAkU7SaPtnf3cFeQq6Ef0Yedg9vdyZjji4wxJszVXqNI+iPY6FMnoWNezAZ4iHvThrqxEC6fV3UdC+CzH0Drjdm0G1NllVbW
# DATA L0ac4Jgra0icfy39HrLed1ZXm6urXrQB19WY/gAtEfGYLd2clFW18jetaIflfMkXnUKVqPmlG6bPmemvdBU6/T3Lrjh8nk9ADi3Q
# DATA ebj401mnhzLdaNrh5K8IFdLpD9nuoH2K8ebnsHjJ7Yq1sAVdiaMW1ITcZSYwq7PBgMDpa5N0f335e53lH6wuv99ePnh5o37j1jl8
# DATA 40X0lsqnLPL2Rjkz66P+lKT3nsH5T3gevI05yeFDijSycj63TzpjElD4ToQCyvq9vc3vbpCZAW5ecHdCp6H0/ubu+gcPNu6THNY/
# DATA gfskPX6w+XBzj5/mL8ZoS8KnG5892tzhp6Nh+5izh5kqdD4vM3fivqKTZ5jezZ2R4bPh6HSo9AKJqmmJYTlOEJ0R2ulR4nRedHHN
# DATA Am7cpgKMwbaa1b0S+Fl7OukcHfW7qoy9rKvJnRY3gX+8v7r63tr7719/9+Z7N1fff39N3VqoFPUgUmje6DaH5PKaSC9g787wBlvo
# DATA RUTn4qdnJJtFRtbG3Tttq2I8iHQ44udp1piNxyALG3wwVZ++oWxtt3c2doH6wlreX/8c//l0Y+MT/Pfh9tbex/jH5xvrO/ZlpWyh
# DATA CmhtNEEHbWo+Md1in6HOBA8doQccBD1CLkAN2aZbPXrTz9u6HoXmT58lh3l3hNAEuqB9DASanXfcPs7kvtqSBwf2bjWPqUN6dxsD
# DATA hd/49lb74+0H97H+syJRZ+A2Wf2e83FFvtYTrba+wSEsen5q6IghUGxR1zSKc7Liatu4It/LJyNgoJ1hkWCMLB1YARaxSUUj2Xhx
# DATA 3JkV5DXf7XLalRP4nXADiRzwhnPBxc18t+U3qg8czOaa7zsj80x7ylAYRT7O41FVtDC6UIXTNje7zOfMuT+pLXLF3iOev5m/ZDtq
# DATA bnnSsVKzb24bGJ3kaDad0VIN0SZXJOR0a/RK9vU6tlWNBQ+7XbGHHhfopcRJm0CgSX4Ai3sb5OUpXOu5iyedswRaHTIv6AwIASIp
# DATA xijwK9rReUquqEsOK35p2FZTPKXVFlcp7jVtX8cLrJEz+Dzwq5TzzhgaJI+VNeY6ELvltevLN9b2rt9ovvs+/N/3AkCNVHr6AFfz
# DATA A4wZhfaEhDvvdhXhaOqJRY8JYmGbSB+HncEu8nUCRkJxlbJmolNXjfh9lgWQX6llxkP/az0SIIWC0pnGOBdrn3vtzjQNxLR99Xad
# DATA AaX9ubO+tXL59QlAxbQgz1I7W9DMIqYtdI+vSaksWYY1fT7AcFCatdH32UOgOO70RqcYLlpYwzDVXIR8j1Gz0x0NmtZZEJGLtK4C
# DATA T8TaZ8uZQX0HUhclF6qrgGMMwqyZXrOXA/18DAuHeqeaNRSl6TMDfKSeUEl7qF7xojBFXYgJ1TfF+mQ+/WAW776gFN5Sel/Vwj5/
# DATA PMrMzxwSCbOs1mjrvhk1pKtytHLzmVlzW1A9dU8DX0MyF80c+/htkm3gts8l8NeN64v0+ZHqq9bHOqKqLaZKNA/8SaLqJJdUjC7p
# DATA lKPEQ8RTFJgKgqWK92xrlIRb2Nbs2vmDLKnfgcEp12obWdZygmrDe0U8sgZhd1rqVIUJCH/uL68d+Puk8tqwdqt+6ybeG6C5bJGF
# DATA sYOuWY2r9H2dpDhGMxHuCNYZD/Knne5ZxFNWJjBcnpSqoH1HkaKzw/D6VtecTfvXUbYuuYmhbWbYy3symm8l9/TSJCAUwWaZkopS
# DATA ea0l+XMYw+lxzvWfkOaGOHAHEbHQJQolGLmQ0/2RKVE/H/RIynSubObghGTFpRxETdVoDb+sxxhYGec60ERR8Li5Vw5JkjdqXtiK
# DATA oLYZ+lyiVKPeEji4f9+myadLq0a6jrLvdcoic8XmULpeu0hgtjN1w+T0nw6JHb0sYGZ5J7iqjcLJRVqwDwvhl+nDE2XiBFV6bm8o
# DATA 5Himh9GPDohoqW6ZICRFftrYaK0z7jtXb0Um4bnS6tZI+4RRhhhtQWbmlcOzZbV3KDbDoQkokumgsc5RjoYxYyawUV+M6dN2yNdW
# DATA Ulshb+Fj8FBgWWAPtpnH8Dis5LqHeLRUvE1BemaSF9G+Q5YdTMHNtgycS8OjR0dHRW6pyVfryRp7QbiVKrSxuXP1Ha6xpTSH/JPQ
# DATA lf6YhDv9hqt3GRvJuHEEIHrFEKL7Kf1yszQ6L2hz0xdhQAQWNCocgujBnBeLUVWafnE+UJiscJkjQzSt0G3WBqqHnYSgDBO4d/dH
# DATA vdSLJ0QXY8Fi3ZfeHITxqaHKKWMAOd9MVN7v+zM2luQiinHTFNJYEKgb9kHnjfSCMfMh+pLWYv3IbvNcqLsL/sj8TKpUguKpaUnc
# DATA Ph+CUPzMZ4XOhGA3rWruxmopU6coF0g1bF4jw/mteq8E3YtXukFVyB0Uld45GqdEp0Eu/Q7euPg3LXPLCsvgpQyuqU6rbNwm9+Hc
# DATA oRhURIHEzYaeYz8F6bFP6Gw6nk3L8lmW2ZPZG0Z3mbQBuAaHaEuGeg5H6E2DtaUlicqdxoGujQbPleFPlxVwDcZMLgTejxy+FYpX
# DATA PfGRN/pH1vf2oMjReHhWs94CL8D6s0VUqjAuuMEnaCc4w4uMMwEqgq5odI+hQzWLyFpdk+3UQl8JHj8/aWtvB1vytYo5HAnt75a7
# DATA DaPu3nu8u9def7TZ3tv+ZGMLieuOStxKPlBsHk50QkalIm45VT1c3/neB+tb7ce7Gztb6w9J/aJ0pp0eCE9Qg3bpsZJRajE+Xt2j
# DATA 9d3dT7d37tvVqU+wT9bkaKcC+alZBkpommdQX1aoqD4Wop5Qf9p3uqZu7Vys8sRfUSbAOPY2V8R8ga7+BQURGwVYlHH1RZRY5k8Q
# DATA 18Ow5/2070ka9mUEt6GRf1ot5eDNX7SpQiP4cP3ZfDUwf87lzY2KzgvW07Oz/BqmD2N1xQR177Y2MfWPWG+76P/AQpmrs6WyEGFh
# DATA 34isik1RGxWRnOPOGRpq67Zq17W+RCZHHhp9p3KdVncyuFvgtcy3+nKoiLu6LONZD+qqT5bsfxCgSevKbPlLYdCpS4sqpKvMFua9
# DATA FiWgqWQMNLb09/pHRzlhnvGN4DY1OoI5Q14CEq/HjcnHXievl67QsZC5T9Xkw0P1px1b04wO1wLtVnZcdxhuHKLy964n6MBR6vpN
# DATA 1dGmMl32DrgvUGAIQ96hfFLJPEdxt4dK96hsKEKieVrT81IGbcNIG7bMJyLl3uOk0R/whDYq5Wht+jv3XCn10K50JIJCM3lphIxz
# DATA lA47vTN4CDdYCjCd7V9VC3KVsz3NFMQEFle6Xc7V0QXxhD+d8xkq6oBtTwtpnrufnad2F0l5Q16BQjY4NwhU0dSGf5PIR/Nkrmse
# DATA DXs0yaEHT4+n2m5uc0S4r7Pw3Eh2yPKRmGVwo3h6k7M2CD1+QEZ6H1YPnuuoQDbMMxkMj44b568jbM6AsOKY2akzvWe7FpMxf3oM
# DATA hwS79h3a6Ql8gGyO7AtnqLD2u3UPN+igfLwYUGZ1RqQPVMyLdhhV2AekFJUFVw94GumXyY1DMBmy7vZFjYgB2kA5yZKQiYPbyowd
# DATA IYvldN3APlbTWuNSG4F0jF7qSt2tPAmqRHjgw2ooclCN0DJ3b8Zb+1aybnyT0L4C8u9gBOxWdEyJBmZhD3RyJEbQkmG3j5jYBBqe
# DATA HIKA2huc8R2wEW3Iic9+8ymOT7O69iruJa+rmFf5Ub4n42VtNsY+93F/T3I8f2N9zqcjMx/R4H7c6toKYtKvh2PiJJuLd11Vbc5M
# DATA ZeUxl7n5rFvd9oENAVvRwyayo/i1gzUV23slTFINQM74QZRdiiwcYY8W944wOFGGCovjpkq54e7H69ffvbX7+OEu+bVwni8Jg2gU
# DATA xx14WRt7MK/H+Yte/ykeT1LzJMQ8xpwkEn4/GaZsDiIJmPTx1s3t6WB0WEuvCenPMpeHMkXuCReTaboqW+jqAbI6mzPahfRzLqbc
# DATA 2pwy/BALGK7jr8VcRteZkM6azV+3E2u6Sa9UUNMzeIzWdxG9hE+B5MfHdNSjQ5VGQ9EvFYUexjSTPIQOtakfCn47UtwiO9FvSlpx
# DATA r1ILtcSag0UboKvLMl5dVHA7ec7BpHVg2ltrcEOPNUJSWhgebvt+Kd2hqcx6XdYdEE+WGZwtFtcd68kZmQlKo8DDD9RNaFluQlVf
# DATA q6juaEA37rQ10pK7d0B89O7qqiU/qOBsM9nNZO2//eh/exf9APm+qW2KkTudztsiUbVzo1vnBZ1e8C5iRaaS+/C/2d3euk9Y1KVX
# DATA FSY4l7tx6KeayFAOC5YqSb5EvQ176TUsM5dFAKh5kIYR5hSqaEk4FDSblQfSrv1LiDf184R88/Gf763efO+mG/+5trZ2890/xH/+
# DATA fuM/t0+HyWgIwvSUEJ16efJ01pn0ErJX3E6e5fmYopzwgAEPIUgF8ks5Mz5Qz+FAYvFoJCjd8CTHlhXCKU8YlkHHZcJRHI7Uj/5Y
# DATA MvC9eWTo8SB/YX7Mpv2B/jXt6FhPk/BGx5HmJ2MkFUtLe+himKich6gnZuw7mq10aWd7e09p6hk5VZdbJhg9jU2SLd3f+HD98YO9
# DATA 9vanWxs7bfkyXRmNp+ajdOnx1qZXY0FEqSf/ljXQUDBY2dK97a29ne0H7Uc724gk6NY2OzpdsdPdNXp+jbhEkxH2eHdzb+OytRQs
# DATA sN97sLmxtXfprgz6HBL4cP2zNlbQ/uDzvY1ddIo0gTL6JT4HEZqmsL238RnNb5ruPx72pwdL9y1pzij9aeuLNovWdGkdr6StYT49
# DATA HU2eoXzQEI+gHqYHmKh5XvqAHLNaJyDL9MmALeWW9iXZ4MES8swWXBgxT97Sxou8u4tuhy19JuU8JlUbZ4V6BbRbwcousUsldRM5
# DATA VQtknqX9TQbFPVj6tIO87oOzSMdgLtSSbny4+RnOzr6ZiS2cCYp1PHiCmWsHmKlDPQJmeogr+mRoC8WMF9HjSdQl8AQVrVQt/fqj
# DATA R9iS19A9WtkiNRtEunSU7r80X567feH9kOzdexTviMTjSjE2W5gOGSPfNRSd3GxYFFXmQKayc4SbrYu/I9lDQtCQmkkV3c4YfVjb
# DATA LHPzw4pkqNw6/ddOxqVuKbIDnegW7WqqaWSjP247JSnfV787te1OJqQEb9b9F4OcYHtWE8JPpxf9ok0bptsppu7jGSUUpRuUf1uz
# DATA AQvXEynWlZDfzUdYD8zfMJ/arkapY35FoZDbynQGQVhaNGZCJTqAnpE+1UD5HevpOif9AbkC98e3KIoxbaZs9jfInf1xard5BAeB
# DATA 7fJ97NtLovHnycuXSwklwBbZEn/TJQilRlRTHY9GSu4EkXI0QR+q5bVVuIegFfeM9tt4ehu+6ndPxvxpDtehZRX99f0ZPB7DjUeK
# DATA PL9VXej8XPUIf3OH+v0juvtfHYyuSovw9CXPw3lS4L5IXtLoz8373mQ0tus74tjhkjGqt9WjhNrg/5CoqIXjBKY0tbXJbJArY5xl
# DATA UMJDlA6Pphz7wuHH9AEDr+X4gNZDnU53G6uaGryUFPhHiPxl1RapW5H1ob+bdxjoQenlOkP2XqV0ugnUzdUpIJ/OsOCLIsaLHKW9
# DATA nDwhwm31hPGGYx2nIyiJ6VG5Q1Omb3dqOMtd+u8R/TcVQmW1n4VfVJSV1ExduCye9oe90WkNQ2Dlb+0tuE70qKdHDb1kb+TuYIQO
# DATA /OQtCKO6l09ANCSCgXIkxpMnQi6T7gSu07mkUeZ5eePlp6LRJeRskW+wBy63DyyqAtO2NUpGp+i3x7J0H83SxJZRowt8gu3OirMX
# DATA QPz6iPyG8GINQ6hBwuhMyEv1T54U18z5hx9PXqJehiYBLrDAL1Cv03gIUuXmg82tjdLEg7GpKWiyvUlPaWcIZuDcORO1h7WDYk6T
# DATA ViTN4zFc5unIJpzyQyaKbCxoS1cYEUxLyI46LfhgJCrNUMMG+yzb9DUXtQyzDyTsi2dRfD1YoINMBfF1WyS828nRoPO0UKz5NhC8
# DATA J1YgPNcLC5zjnWPmcxPmE9PuOOnRleJfm8aYgtp1ZeEhZoJCwYB89uYsVopbI/02xWeep/HjE10ou1GYpcu1KHOEf669e8J9UMTG
# DATA hmIVEUWckRCOTrtakUN3lXeVLW3s5Eec3J28qCz/qaNenW5vo0mHfKjUTa5x8gxvT2NUjreoKfaWoqhUEIlaaYP24nIMktZDyjvq
# DATA GYQ8rNtDyMPWeMwsuum32u1Jd5BnwimhA3lNGQNHS7AygzPnBI4K9oWX5G/6O8+UA8UkwaMpoZIYIoKiZEMjfBHBTpQc0q1L3PvM
# DATA suKxsmrNlGNEn/PM66hOUwR/3Xr33RvvVm0A5YjAtxPL7xB6iG5RdNlvnB73gZCm8MwNIoYHpTlaedCBS5x6ztsmeC2xE14R8pqL
# DATA fI10rJbBP+0ZjOEKgTzBDS2HX3PKU9DiHyero9Xr16vm5/EQvaWTxx9+mljrpeq1ozO4oTDR+0k+7QhWiSrE3fDJPz5t7LY3d3c2
# DATA Pqqpr1RfaTT2w5IB+9+FY3yDcfIR/7rvu+Rwy9FaZsrImId3RE7U6E83O4U404szoA0Ha9e9XI5lddRUnJhronbDXuCbAi6peY0n
# DATA hGTOdH91+f2Dl2v1d89XgFs9QWsL15VVUmCccekJ4b3PhicyO2zLLWKEFOG+9Dn3IkeZS3CNiiqLn4xNPt5JUuln5ueGqcGxZrTn
# DATA lPKUq+xGsTUv/xpB+xf4iszoZtLjWD+mWitNseHsi7Yl0Yy06kLEF8EzdzoYdq7y9H8NIygdRdxxwNsQsiff0prbmO6i79T5QPHq
# DATA XCeWUlySB2oNKornJ6PnuQN2cVkOJciyTUMMKvQi1H3yDyaXAIpqxUdZaLBEmz2/w1/Xlf83Me5xjF/TV2PNpo3/AdeyCNsmCirT
# DATA xJ+FLOlfDgfWA3W4kuYVej3hTtRWa1pF8f97Y9L+O2Jfd5F7XYB9xydpHlO1DNvA4ggPxwn0fOJz/HvczBNPsSxPHXb/iJZCjAM1
# DATA 5JOd5aP15Q8bzZWDdzLF+GuGgda+06ybX9l3Mp+j+qtCvZw7R+HkVHJcfycp6kCN7a8deFBDSJ9YhDAfXWkJbcE7N1OQk86YYZS4
# DATA musHKuC2jo5F9IV3+hcfzWE+GKFH+3QEHRlNj8kjnhQnthc+0NyYIUForUEdhKu49s2PkF+HcVyr7UcY24E1MyR+7VOyc83s0AKZ
# DATA msD7dDoiXjg8SzUrgv9mFhAiWW7sgzuX+dIwhBfJKNwUrHO4u8dpJWJSxQN9bYxXj9sZh95ZcZmQxxdIJ/Okq7D6kqmaK3244dVk
# DATA ZbNv2PpckDU8OCXNpQv3yJtjNHrBzJ1flCiJnl/fQVA6rotfIR5YEJ5FksnikvOCC2k240J5dNR298StyCyLBDbIO8PZuD2mZJ4M
# DATA 8qh8GJ2zi+90Tmo7VRHHNbICyaT0JqyARkPsQazzmRYVTPtIMSTpEX3VxGmeHp9b4Bs6fTKhbVyboHtykXP6JJEYiowVNwcVMT0E
# DATA 79YytTUGHvOWecYUiVuj6YfohBHxsg6QNAQjiPj9g61PatiO5vVzCHQwBSJkwSzofp7biBkkY+mYRTMzdDpQbzYxi2n3UPdKhA20
# DATA RgYn1um6FjdU+FAtbI0CDuwucQSCU4mem+/ufZZl8Wb9KhwZ6v7mjjun8Uo4NNqrqBZIY05NCSV55wdEpXBka/ZTEa5cj4gsu/C6
# DATA Eue1Fye2wnJccWq9s0p4p3xWOfLc65BzYIMDHuED8awn1IDkNNneevC5n9XE/N76AHOQOPSp4tz4WKNVyVAmhzFdrxxe/IZOLXEW
# DATA /M9wVMuq5e/SFbeOQhLd+Yvujgic2GI7wiN2FmCxlrxrHJ3tQNtKtDcWzRZu/p69EzVirdcDWSi6WvTIzRRuy9Oj5W8bDErZXN3j
# DATA /qA3kU0j+6+SsxiWbHOQUByTLkjQpmrGQOupvVPQ8Zlw++QGC/zbAdNB3kH5pJFvBG9tXGBpJENsOO3fVBZZ4czqHkwkXAzOnGUt
# DATA IuuqB6M4KvWs4Sa/CyaRvrBnkb+Sq/bRCGVkdTEvhHlH2pzkOtKSfjuLrUr44gEIMj7YK2kpBFepxLLA8B8XMSpo7m/MCk5qBbdb
# DATA ZJSsxTYc+vjFN5ycKYeYkkfgCkPg5CqiZO3WjW/fNBH7+Fkg7vu0DDs37vQnBaUXLmKItxbMu+Dm1BVMypDi2sJtKQg6XMUCO9GC
# DATA xWArL2cNp5BRX/vKuEeIuuNgUgWoRxpmMncTw7Ir1ugQ0zC0aehtdGRp0Z/OEbcRdDgZNqHoLLIrrFH4PkzwSDYF2f9Z9K/h35M2
# DATA ZrAy+5Xs5fp5VbMs6A9gGLATxXmqSJaX6WtOQChoCqeM0I+acmf70aG2OtEwknGwKw20ROZMsrfJlyzx0jE2WJmwqcUd6h8pkfBn
# DATA sFlTxyNLqSioFpUL8SDTQEPTTve4LdCQ1ohIPYtrfpn53eHqpPbKGQ73jrRLznZZ3NiS7jPA2MG+ARpbrd+6fp763a7edjJs9Y23
# DATA 6G9hwVm50qXQVa52hQ39KfwhrfKeIJEIA6awMAW/QdcaxXEaSnNaZ+eQOK7BoWoiqj0e9nUISRD3q5ZKOqBidnpNWwfG+PWlYcll
# DATA uhKrFObSRp05F2X9Fj2roTs8sKrCDp5SnWCd1OIdVB2qIZ+n6umY3CAkHvy537xOEEv7qee+f9gpjp8MxXcnWc5nT4YE4OPQUtyI
# DATA XA2q6AjmFOUTRBHNu0mqN6sug+PiEqgZyCIpHHks0YnFuF281bR0ffvvNhX8nrMhCDyELBLolC/KQ/ncVA2vmJZxIfyvKoSKjKL/
# DATA Qnxtx7NhdzrjSN7ucWdStNLbf/zDO3drWerVhiaWaV6M0TWRWoXqsQ6vFLaSEx40eY07N1V0mapRMUEyoqGIncQ/9dKNg3dSyfAS
# DATA vRyW/I8+cJbtWwJ5+K9Ii8GwL/j73zm/F60fOzyaoMzVwdRNOKA7mHmClBrqma44o+eCbyjPCv+mWbpNvK0iB92QuAvuNHE1ZD6n
# DATA 6RRcGwbFirykkyJ/G9LN3aZT1YJTJe/rQr6cGFTTnHYZ2E99d33yM9tMifbXFCmcHZ22lac+AW3oHMG6u/wUXbP8Hvg9JYscm+iJ
# DATA EvDfF5svlH84Xw4FOS7jb4lrVn3Gf5fxuosknHsHR2xaWpScP6mswg9U2M6xaeVBDXs5zqI1Ir4yHffJYQ7f3qG3srmaLmIdzQcV
# DATA O8AdyINilQ5++g7aIu3P6Z39GRahdadP950afTQ4Lt9Krlcox/WY1e3FqTGLV7imFriCGeI6M+Op9kv2WI0Hk8fCjAOYppqJcxPN
# DATA SZg9oMMFkV5SIevBZhJq7sB0CXPeJo/Xidst7gc8p2AtnYH4dIKzNqFVUnyRFia4zNOJUSK6LfF1xn32BGl+fcLvFOjgMxDjTeUx
# DATA 4VafWqd01FoRlArlYh8IFBbsoxk74WthQjeOAJjEcCzcc11xGGcWhxpFzHjGpn0abQgxXEXQ18KxH62mwGRkUfSNgI6hPy/RW+ul
# DATA u9IZIrAO3DD7DN1Gl3XVoVRsJ4/ItUBlwbAzDyv/CL5xOMUD8GBb8Ge3EMK0VNiJ4jxx1/hOOBqLccae/p6bhPracs3A1TMVzrOk
# DATA WvkscJ4TZwyOas5eHgeDq8ZNcTYgVUiBdutekso6UhA1lYHeec4WVitlcNfYcB8dRNkYYulwqFmWDYUk8VaSpUBkLhBu7COE7d42
# DATA HRoxAE26FK2zFqs0rTz+xD1KBDN3u+s+CjaCnGXrEFE3+cRfkO783uatdAvYS6zThBGf4It30QWZRClalsJexqfOpUwU23wbbbVC
# DATA NtBhYjjytpenXmRrbKG4juV1qKLvTkbPEVlAa34ZzsR6gB6h/qXXjqKto1OMuviOGR6s5So4LWZDPcC+IuPNMkfx4mIZm75qDU1/
# DATA mpduCt02bjHucyuxQ0MlMZkUs23HgThEU6KkIW+wtXkOgllWKWvR7OrUHeLrLU4j1o7Sw1EyBX63opL09foW2GAaqrDCGZL4UW8d
# DATA 3VBmayW1cNcXkKi4u4LDciQdBWVT3uuOeUMSNnfgo6kJr+pWK3GDZhcz+seQnbzF80dols9E5GbZQohP3tJxuG9s7RSBo/KVa6ZM
# DATA 3eg55C+NG/EeWRv57iKL49CKcGl89ypfd+lCpfEGbZv+19ISz7QSH5B07hX/KL2An8jc2sItJY5gsrPKPbHdPasG3AomYZEN6a9r
# DATA LXDCEi+bmA9WmavYJbew57QW2cM82yvzt7I2avB4FXBY4XOkQWdYyo0Uu6pbXGgBVrakYpT83GCWQj8Q0qWhoEnH5KXtr3jlEDPX
# DATA ZDTuk9YPMRkaqNEioKIa/VQYZo2endcGPQZA/Axqlbps59e4y+ckH3TOlh1/zWX012wgbmfKXjkNF7rOdsdMpBPae3iesw16JSrf
# DATA ynJfH4nX92P35c9af2wSLaKOKG2kxO/hB5nkxpIgfRw4B8UUamVeQaY2kv5VP9B7CaNmQKC/Sc4EY/yT9D9cwsoC2eAwy2zetNAq
# DATA wGjFqnkky/KyPz5vYLThUphL1yHpVLye3Fx9/5Y9ZC0zHaUaZ+PJUGNrPBoVgq9RoJ4DGkqWj6rxNdx+2YQ2xBbwJwyo2i0PY0C5
# DATA yyGJn1TEh9a+06QQ0R9KsH0WxPCbcB1Y9fMkZABQvYkvvXnzhgSWJqLKTq5OusvdDlQBw/VqW4biVx3KjaZSoM3PO5N+h1ajNje4
# DATA FbaJdFXm5Txx+1PFs47S7lSoDmVeEcs752SsHAmsVNh9SlzZNnsJT5G6ycp2Vy/9S7BDPlJYl1Ri8ZE2ZS/X6mSyU/mR/SbNhEU2
# DATA x03WVY7x7+rj5PSw1fKWw8lkYzfrHkJ/EhwzRz/qu0Xny+bO1BGnojC8tWhgMDswxX2uhI5QKLlW9DTCYNEd6aQzQT6KPuJMP4jb
# DATA E1/Qe6yJO8tXEBXHMMldDtU/zDWOanqB68URiAvYJPPGKhMe9we2oQo5HfYD8oUMzvfe4HLMCwmfyHIMolmVnuD7zEpoiJ9FBVdf
# DATA REGgo8QXTspMpMf5YOyYkB0nFGPLUL2X8mVXyhq/d21XUfixJ8OvAX8MiQEWDnbZ1WoEL+gMGRZ4cNEKLoDx5dSWxQ6OLFXJNC94
# DATA D+bOLrDG0TYt/yJHGi0V8paW/rUH22YLqYNRVwfrC3zaUXc4HbBJHV62xQlUtY/P0tBZShfVKT5Cd1BdRnxC7+1srO8pF9Cd+5/u
# DATA zHMPRQPGLWXAcMMQPHdO0/7v25fTday9qFMnThkC86qZsz0AaZ0aR7SCtscrP8f5am98ZoqfoetWHIcAoQ3QOuhMW1y91uaACBX8
# DATA ULi+O+pp1Ch7icjJckQXie9RB8eKZy6a1FIfQ6w0kfGuKHUlFcV6XBkzew0/tOUuuGrogBSeMqD4HP5Ui1m+WpxqzNzpWquX8X9S
# DATA 3rdVjk+XtqgtVVgebD2bpffUhr2l4JV/fb2Ic9oFlOFi0Nwa2a5+oQI8FDNum2CJZ30gtqF/o4OD065XX97x1u+vcRZOWtl58r2n
# DATA bieiydkPhjYKFf56CLhTuW8HWdTDgD6umywLi5tu/c3a810bbBx13w+kWjdiHLJj/Gne5qneQBV7pGoiK/fCG05i+USWT2akF2Ws
# DATA 39+VJfPtBjQWJmAmpNQLA25djjxLT0i9VBZXOaylDKXanQ6IMvcLhUC2DAIdKRfng6xawpmFepemlzmott4L3ZEbqNt8lp8VNZtD
# DATA xjhGaVhnZJgdaH64DPcqzFbiNm5ClKAHtXm6urrXoWiSEZOEYHJCarSlSO4QQRIvSdxgp8RpEESwutHX6FdjY2t7Y2uvnuhfexsP
# DATA H+19rh9sfLa5u1eVjaOcVPIB8GyivIBA7jlGWbu1MD6ZxhtX2WhcCirIewj2puJ6bRZe1zgUrKNnBmBOvo1NWoH78HtAXIImUbQP
# DATA ABnowuGg1FQaHbh4gMtA8rP3yhaj56DUsDDMy+enIaRaOXWiyY7oJU7Uzr7P+6NZ0Y7EHkTvVTZEAelx46X05JAOUYIynH1AqAd2
# DATA 42W2KcvKJV8qXxyq23nljkl5OcXaMe5OmLDEcj2nPbnYR4lyTuJvnG6hUiyQKz1vLD5dLRcY1hnCGwJLIkEla0hwK68n0aAcpIgH
# DATA gcWCqnEj/Msh7RbYrhYKxoiCtF5yNDJnPvdwpezINQMZFfZPeW5ycgtjjgywZfwYfWcD+foJv7Y4pI5ThR8LH5l72hjtNs5Du+0e
# DATA qUCaeymG16Y2CBrniWZio9q5Z6fp9gpem93btLbtuSvouEenZe9vRvQKT4Vn6/f2grIeu4UOghMWFimZR2fDErnqzU7GYhHM/Nln
# DATA daVWTF5GjghL5kN1AC8rTjGIsO0+HoEbCMQPbz9aokegt3Cv9NpCQPCkDYqDi4FiyXGozLy2sKRWbYW2wCLsLvrSvD1pasMIRKy9
# DATA YUvRh33VPQx/n6hc+QArBel5Cx6hwovuuJJPbUQvJ8ET5XK6VJYneu9lDGIcZSfNEYl0PGjadzJ+kBQJUEPpclKhLb1lplSkE0Iv
# DATA 6WXxnebvkMeldcs5X/8gBRtF//SnViMabeygotvL0mhlEaKSy2P2NwuzP61Wfgz3Uv9TzNAUL9wfkkI/+KCqgUA5VTZQJ05O5Wzi
# DATA srHETZRiSUF5t/QShCoJkj44fS6JIGWRZg5qFkqwzfIsQ+mOiEQeOn6kX/besbNR8lXAjjvllOFGoHJFkgCwRqJJjFgVDsnvi7dx
# DATA bRAHJ1TT64nOPszRjws0hnc99wjJyXIDRcI1pELsruz2wXFR5+8qlYLz1EXzVUZvRW0UUdqo7d1wBPISOTwMCsje0P/NnTuB/9pf
# DATA PfCSezkO8yQbUUvEeFZ1hUbjHd8yqh35GVNAVe9Yj1YaCJnKe1kcJNg3ciFe/lH/BUbBQI+XeVEt1Jfno36vIEPMChlnJ8Cri6TT
# DATA nYwKgxA/KRqlt+lv4Iarmr3w/fvSfcP5sEx7jnVwUfOeY87zIFywojKcbtvwJQhccZNXZCcxu497j+4zhgJKlBpNoRbbwMIAlYLm
# DATA SBU3VhIM7DW3MX3oSH1kmFBwHjRwaSkTIJ+COccjTgIvpPTwCaROC21Rq0rcAK0a8Edi6Qco3sahQ6IgrCRjzUUoq3LzvHTyLLuy
# DATA asOlNUtY0IaELgfm9a7YrvdxPR7XVAGPFy1vPETf7I4Z3XIkxXobzQKiL6Xzyt9kQcL99jZxZT5tPpj+KlQOYj6QXtnclIeILKDq
# DATA Ljn/fHV52wffu86zDO15ylfsExL/ym5C3iLbOW0Cmq2rWCBfqqRI/ZeQ/5EcnXDnfE25P+fm/1xbvX5r9V0v/+fq9fdu/iH/5zfx
# DATA Pz8pp/pdTC+Wn7OLN/Qimq1T0pfrn9OTwQXzdtaTR7NJ/gjBPUrSeOZdYNBFNHXnmX6MSZPhcN9b31t/sP1R+9H63seKeRsdsrFq
# DATA pvpstIGZdwajp+yGh95Wqg6VbPK6ZJq0E04+XN/a/HBjd89kpERfT3qFVsgH6/z0Fj+isDiVo/LWzTCfJWZ6sGony+Xm1kf6G3jv
# DATA vlAf3roZ6ZwudX/jEU3Dt5d296BH7a31h+QL2dC5WpiEL/2b7cc7W+sPIgWWrfxhUpjE5EhV7Nm3s3FvY/PRni5gajrsdJ/NxlLJ
# DATA 9oP77d29xx8g4E5650pvRJuMNtDdO/jfZNAZPm1dzYdX795BdHECKCnyaesq4f/BU4qTuithAHdW+OedsXqC4rRxEr2zMr57Z4Wq
# DATA Ryf/zfsbW3ubH25u7HAESXd0Mu4jjyLcJgXaRJhNN987f/I92Bofb3wWKXtEgN+3bnKZve1PNrZKS924zqU2Ptvb2Nrd3N7aJdNF
# DATA A3tFQR/doqB/v8//FM8pd3pj+mIqj0nUShsvpPxpfghHtX8E7Ds9h93fHXTgTrkLk81XMHMb0+rQQkUZtUOMOB8fbi42XDUunKi7
# DATA dG/S+48fPdi8hxsRs4a3P9n43FH9x1HgXAQ46TvOBMNNNqPmKksDweBwh2fTwJNCUPii2JJeBNQCYHNtC21O5Va3Ya3i+dLryU7e
# DATA nVHEQGn+9GAeN7e+u/5g8z7NItyWiLLSN2p6iMR5UIkekoHJFpo5iR0QgEAAFeHX2rdJAZA+eUKRQ/SiomOPt3bXP9xor+/ubuwR
# DATA CU4zB7jZJvR2eiwU6OP4zXgNZEDNKwrKUcEuaERnxF5410dBQhyGGCrb+vL3FDCb/rPdoIP+/rsEztaZTKOYTfgCJ+ElR200Guk5
# DATA B4tNphaKViONfux1o/adJrDaH44nwx92Zi9+OJwNfgj0Yn8NuvXDwXhKf2RQ6EmjcS37jvSKsv1thkL+kfTCxbnOdCRbMTs66r+A
# DATA 7XuaYzYMuSMbIpRdYkUjgJjt3ohk5wvvO2dZZe/dTa6/e2OBI3B/++H65lYs2ZAmZlRjY4J5cce0PrBafNj7vWEHfqqz3ym6/T78
# DATA lokqw6e7yAlV3bPPqA0AJ7lvebgKPqQCTBC2hM2abq2dqze0S4DV2Vr88ugrnGwsa0i3yufQSLMsu+jER2k0Kv8C0F3HjektoLmr
# DATA TY43OV1TA3ba8WiywL5mvAKzrf9HR3fH6XgKwtIUyCa+QHPhlMVffNY/hKksSFeACtwXN1dX57BsmqDdzx8+2Nz6xHWyjIOvVwOl
# DATA z2nMXpT1rXsgXm/vuI3WRgX7IuLFnQABWZdf3mTU8awSVr4KLn6R2fp0Z5NcjUqGYOatZc2b5YJZUODem88mdWZre68NH27cg358
# DATA fuGOkJH98rj1C/cQ6nv8YH2Hrjul0PNttmQwRSGvfGo7liHCpj1G2Rkcbn20JZDxmn3ED7Ig0605y3FFY/uk8yw3gP8mPwEBp737
# DATA rtNt82f5sSKKZloNyBo1SmO1mjIDjs2h20MeN3aidErJrtLmSTHY5vzbc3eblLrE0MRalih32KHvCxxzs9p04iVrLHcV3rSPei1u
# DATA MdANm4FE/JLL0gxII5FcA/r4hOanin5UqovRTMW5YO24K3dSKp2WKgOvzK6wT4BsAD9xQ/nBsTxsOBNyy5sdxWhG6DdnpoXZS/D6
# DATA g82tdSBB+DJmr2tbCR+oucxKvQCyW945icAL63g9LrFgAgaF8GsRL/PIDcYzz+elVvDpGul3Hmw+3NwLkylIb8vSKXSOpvlk7uhi
# DATA SRfI8dr0uT8c1b0h2L9PMO6iPWQE4hq1qr/Sv/gj/VN/UyFc0fjvfby+9dHG/TCPQ0lAqUNimt4m1umaHZO1EgauaGGg6UYruhZU
# DATA y8wX39DVx32pmn4wcVabN7yPxG5pmFqQxNj9taYHR6pSM5g28AJIlWu6EwtSraQKUSpILcVE18pgWKVouaQkVZZB4CLCFC+x6dyF
# DATA Y1MDmhNJTf5W2F9Fchur3Wx+WE0Jfb6YPXHu9githvYRdufbehNhp3zOAr4Z5eKyJqhlUzr5Wky9N+6cYRnkVoz+Zan8naDUQJdf
# DATA nR1okXs9Uzap8+Hm7u7m1kfh7d7prmBwtVS/fVWjAQN5MmF4dxeYRSevVs2i1g9/ByyOGrIRGFSeZ9GzSAEX8Z1zPNILQl+Rp8j/
# DATA 5nA5pQlw5uQ+/GtDsEPxSWdAmWixjX0LCVoDxQu0D8J7kMUWDVTsq1mT7+VcpvnzziDNKvBZTTWNw1HvrE5V3RvRa0ZspfAor1jD
# DATA zSAD3PYtDB35m4xFRtHG7vtte+k4x5MafshYsPzZW+jLpIMOKFix1n3Ziu64unr3bDjtvIhqqYEPwzReXGEd6WNEM0aKsc5pJuAH
# DATA zhFe9GzagpcIXWw0wIpLVJOs2aeEMHQq8qkIV1fQSlN0j/OTjnLALlj5S7sJC+2r9wd+wJ371jtYC82UEqFGp4WYK/alDwclI8Gi
# DATA Fkqxo9zHd6Tbd2yVl+xSxGAE9dPdGppxEWLCPnqTDU9krvs9CuBCgx47ymsffYL+w6hYmv+Aa4Vt7GNlB67C2Rj/bCWrKkvF9C+j
# DATA IY21p9S1XptoxPKSw8jTBquhNfyzeo6b/aTzon8yOynL52Anb/DyNsiES03abKcqRD1mTU/nGsg2CKXozuqNW6vZQZZdgtjYwcQC
# DATA LEizx8tUhaYt0eZ6E+DrG2qfcuyz2qjGgn6RHtIHTrDzoEfwcbjd3BhollesECAGz4kGAbF9zcUQVCOEh40uyF/YFAbnDVWjMj5r
# DATA +NKY2Sjpkxerq6TgVv2QXSI/feKdzYGHufgEKaDAly9Zv39+7nRHCfY0SsvmRQbsbFGZnqtuA+G5t/Hx9oP7GzttRPrc+GzP6wnP
# DATA HIZ41Lx5dZXCKaVa4F4o8xZvRZzUm6s346+i1ONl2jkczabaJk+/VqwGzht9yhOTk0uEbNOFNJ07G//2MVwu74Ok+tHGrhEfHTCY
# DATA QnanhxGAnnFD9DBElRjJyzqmU29f94m6jww9syttW6XkZGuCqRNv0o10odGguA3r9uDBJhoRQ0O+pqAHTBBKDUWerK/SLb4EEtbU
# DATA VE0RNfYJrOAP2bnNhbzbBAt6cJ4PjDqMfBKZGZH9MvCFwAlrqiNgpHXriNTJbUUBLHI19eRPZ6Op+NpmmjQEh8bEZ+cW0F8FXRIc
# DATA XpvEKioliVlkr2hr6nyy4bqsi0FQzRXz59lJVYXV319CjtvZ2EK6YItxsb3Dy0d+XHreYS5giaZKf82PUf4T+7Qssy1TedtEQylI
# DATA TYpwuDJNxHz1ydb2p1tMWZVk5Xbe2m/Fvqr+QG89bTo9G3ZtRZil62pFdF2L6Si+MfV3oLkgRRIOKaZwiOq3q5Q2djwsi+yB0uYC
# DATA 2uxPd+zBOiEnG5/de/C1q7lF9YOhKiXKblH+8rDpQuK/OhrMimMXw6hqu7gWCE+37Kui9NoFOmhZDqYFPcftQ3Z7zQoKEL+PfFgA
# DATA N2qTq0VLckQgRWsj3o0kdyty2FEdWPKiVUvrSOCbaaZyEGXBDVb6AR+c9LsytXZnSnYBnr7RpENpy+kEWM6hlvsjTfsyYsKih2kD
# DATA /3MTGMlxLqmsZDvq2ur+jERUwRVavMWP8hyVo6ydYldW/8IMv/HY89jXQiYsilFMum2HDsChLKbtEtJgKFvDfhXQACG+3GaJsVUi
# DATA 63U5vRPkRdSQ4Ez42zNtagS/SpOm1TGZvbgKFE4a3iN14liJ7eRRcFhkkLwaH5cnr9Z2kEnehTukBf4+HU1JP8fBmIgUKhndpCG4
# DATA FVop2+R9071RTTBKfEwkVwo0xqNxLfM2vCrrhh85LMmx1yxAxpwV5PpLD0wp/+PvvlYOKMm+uVGVKNzqDCZ3tn75+V1kZOHQo0nE
# DATA F0s17qUcl42hM457LuioyKIlvpuEHubNUo+zuHC3t7MRmkb9M4Ug7zTsZIVHQgsUHwLbq7gUWaziicjj4VE5yGD957liA+p3ezqq
# DATA CdAlhm/B3qtlZRNY7X5Ei/kmXlllFqA4kogZGK2ozqaRmhDcuh51Vv69Osrqe5G4aBeguTr+ZTmOyQL2qxLjooWE6wVALDP9ala6
# DATA PF5yExrq+E7L6Upp6V7/aV4gpZaomEZx3Ln+7q1aef1fh2NFFEPmDZwtYv+7gANGydq+RaeMK+7ykA+EetAfjugIOj4R9hfwM2vO
# DATA 9ZhdxMWh/ByaPKluzys/Y4arP57fx0MJqbedS07gvovQfrfqpqZsvoOwrA/V2FwoufCbTJA5Oo3ZGH3YatTw/I/MzC6zzniB71jh
# DATA pSdo7Wte/MVceUo6+o178rzN0QfshwDtDOcJhyN7AK5W/FfNztQUVROUik0XcHoQCdkj2foSp9RtIh5lmd0/ra8hVBhXYaO92G0I
# DATA TMe3PQbw4YnrjunS9t0LYxAzV9FEaJ3QK+kb6w2ku7F3ut+1S1pFn/WHrJUVrRYpZkmtZWx2+BruNqHt7nJ2VPOYGqeHPvYY4Qz4
# DATA zUWGuG86voi10P8kCPrR2kYqKBNxQLPmPooYhriAKHfN3AdD0LYy54OIzay0DVoNb7wfb3wWDpTKLRQYwhEDe0b1abTYIh/1h4nT
# DATA 4dDIFjOwRez1VF1l56nEhYyads8XcFpEhpOjG+94MDpDDLKYBtK8hbuMjp51JGBKfTOhYNjIBl5+vqYyU7mKJFsXylUEPk4bRH68
# DATA yJIwWsVzDc4x8x/VR1uW/76odRGHmgYBL4/yCaEhii9JCfpznO188Hj389BnxLnV27KtjRxUJVRHdHSxGbK1EcNpJKWmxKKfFM+7
# DATA k2nwlh9TmDTILK7rN796ADvjgweYp2RtEQ1dAEXlXC0Wye4B82L93vogWKxqiO6LLNLlU4i0oS+EqV0b5EcYBdl/ejx1GW1xVjSQ
# DATA EgOtOXFyEAGDnb1Is3jecQai6h+KFphhDhr37j94IAkYZkXeJrgDCzLnaDYUZBG9paQKBnCEDdKZXodtRaFuqpP6q8pE6E4Djc7k
# DATA KfUItXHSt26bMBn1L3T+aI+tB3Nez+D9gdsKYr9g5H3LqSTUj+Lc0/0Q/2grXa96y2uCr+mvdkSJqlqsORWQYCwqfXzBqRnrTjVu
# DATA KXqjil3n7Oqlaa0FUrtnjQ9WjRfVGPqoAIb2aij53c93NY480TT9a/vR1vbe7uNHj84r1pAPhhyeWpfcXVHzB3xUPzEmFMoLwA6S
# DATA qGAppnA4cKYc7bV6b3aiYi66vKcWtt7ENMNx34wNVK+s721ub7GuZddKmbzwIYuckbmHq/T0zD1B0dGs720/3LzXVsZk4Lftx1vr
# DATA 313ffIDu5LZP0Ddy3BY9csGx42VnxQz9GRw9e8NgMet3u8RwpI+iV6V9zMQpWM5ZWKlb2t5r8smaD39qQlqrjmO4qnOPkQaPKmXQ
# DATA ZMsioTJ2zJZCFnu5/cTmLZk52yjgnUaxJ11RbtENf53aylzufaJJBmOpECKeJV66hk/twsKEwgJdiEIOsqnBVKZ6uZKk3FqR4t9a
# DATA KMXrnENvVHstqxLypeTnKPb7lRdiWFCljfeIvF8whPuD9XufPH5EwKZVIemcVicQ1uMqgBGCLKKlDsgdep6R85X1bWCJjqoGJp1T
# DATA dc0uuSM4twOD0+O5jVTd/MMUAFYSY5OUQ+cFMM5P3RwkLWcDdSbdY7QLNMv0D1IA+moj/VRoJN6CTsF0UKsQ6oJB903rEgTFKFAp
# DATA yKXedJRqCHdcGU5JNUSGe62VQ+w4Xe3bF/VQHaEmhKbsIEiCW4tqB6T0fPWAFMyyxTUEfGJTW5IxO8ucAueSzGEM/ja0C5ccjmjp
# DATA LJIxQ29YjxZg1IB9uoncdU5D8klii1HyyMTMk7qEfLlK1bAJiz94KjwT2xDTXHB45QTdanLnsFtcpJ5MR89yECFHg149GeanAiJa
# DATA FxZlI3eodYiRtiWTQqCk6xzYbTXtiHkWizCIw738Oc6p9Y37cqFbKc8x6cM+393beGjJgGp7OE3AZqlZ6GXoAkRTZLk1eNH0Ug1F
# DATA +6+uupE9ZStpqXHiW1oHrERLujRYa601EW0ma4qONivpWT0Qvmxi1oxQMkWJm7Rlws957zeTNzlK55nvO6T4k9pn7Czj8ND09PSU
# DATA Q9hwEwLZiu9ULAAvLhbHLAzRm1/aF/C3HCGRlySLDIoN9m7HRBCDnkwbyFP5KfyNB86ZQiyz+xZm0KtVLYqc7ZQPNz6gP87tGCy9
# DATA m4g3KzdeD/nwWnJ93gzqL2xru/LXc1bOhiFk584osBPLREf9Yb84LqNnjh5UbhCWx2x+iJvfl75o59jJhZ4GRRznQCoRowxWaqpF
# DATA KErQdFT76FJU4tu8+2U0mZPcgF+pjpCaBGqIhBRLVkIuV1dT4+sfF+tAC7PSnVpvaIYqGteqPamizrOeRSKf+UbkMho7elEWuW72
# DATA X5A5sSiiCWPmbSWu5vtwQobkK1e6Z22VpBQPzX/qxaUtgFJBveQ4vrnYzeTMpWNCtYRg1S36pCVxQ07enky+gNmOOusJqYTDGVqx
# DATA uGgWl92twR4oBHp7F8Qk9/ASHZOmFxTo48h+voSPq3BQT/QPXoSIyB+dLVy8BQR6KlZ6ieBFXvgWIcV1q9G4Kw/wzlBJGz01VeNW
# DATA dV7kxrG3s761u35vz0QrKYDzmEHcXGpIKi29PblXB6mIVZ+L8A13Yy5dRBiNfGqxHSMiGs4yl+vlL8YgylKEpLUPgsTazqILnDtf
# DATA PPHcqErecF3ai6hH5l1EurMJ6bBabyRDiZ3oueJO2KbD9+ry2yx/pgyTmNUJy2t/EkqOEJ/O4Bqquq/vk+a8mxQ2A9osZt7pDc1M
# DATA S3Vgrtqf59UVdTnrpEV0lqoEkSpdkr07HDHgAioCqaun515LNlrBWkqcLD3wpP+UgsHco+V+uuQaxcNxcS1Z9aa/4G3fnLGnuSPH
# DATA qeXFWeekVTIRUTuIvhHJSO3bULyPl+inERvdVuqJfwB8UTp+TPC+4Y1SPvB2dfnYzbaMXK+pq6bRiIxL8m1EGLV66qPulYqjgame
# DATA 29d1uhv3Ap20KFA9PA8VtKgePTI0Zpp3e7vNmXhriSo0PBcZSmQANgmkDi7GVcQ2c2/7uxs7n2NI+YcPNu/tpVkV3dLDnX+8wmGF
# DATA KxkuDts6S0iWPu26T5TRSD6eSy0rB/xN8kYpcEUzHDd3cDkXWwh9NsKb5qfdU1FgRpaoPKKijTClRf2ZlQo/trGO5tdvSfVArmu2
# DATA hdBfCrn0vZQ7iCiNFPuM7V2j30nSp/kwn9CWhA/VOfH0PtpTsakFNu27OEcYOVe3ZLgkT/udAUdbq9PquOHIw/I4NO2SEY/6ukic
# DATA s9Y5XCTUWXXwLcV6OWoaFWNx8fAuNn9oBiGQAehyFQvcOupPKMhkiAmXpITvL6Hs/FS0PIevtyj+lwZd0QbYwGtj2HS193XgIOOF
# DATA bnFzi4ZuxcJH3hAGOwQwvss2QSey5Aq726rcJdmCAw20ec6Co/RkzW8QGCX6LU0WK6qKhYQt1iPH0FzWMWfspNRTvwJlnO5tPQTa
# DATA y950BLFw4UXiAKp8DBGULZ88j/nyunB+SmfgM1XXtrhUMhmipMzCCq0QXWEG+GaGOepT3TnUsbGMigYEiZ+3AvuYcUSsIW+PHfgM
# DATA R55pzmWzDMluKvgc1g3Kx+popRMgmqMTig+hmHMFDmBd1GwTZCWqB0aPo8JRqtK06XA0GkRc4VUnjFpMP2IvAO6avnFHAwI06sjC
# DATA +iiEA9rY1SB1Zs0chx3H4GbOhlHlRFzM5TJmSi+qujbh34H2GmYlprh2QtB5uk2ci9SGv33JQBeqkipswhQ9n1TKvsq3yj2jAtsQ
# DATA 4y1ijy1RzrmJLFn2ar9VlkXK3P9VANTzXNQ/ixirdKfUd/5lxZrkKPVegGQwwkZAMfTdKxrOZZML3Ts3YMalCVYh6/mBTSasIvLs
# DATA 4NyP9bA31KU30GKb6EJqxwgfiF0zIqOIq1DLxebFO8/ausj+ZSmLpwjfonL4pdNAWejb/oHr0lZf7Csd6VchPNT9z/UbJ/yvtAOV
# DATA WyV2z8dnguLkTMZlproCNIqRu0f9LrsR93vwYf+on0/IlGP9FDQp1f3a/E1isDtRMsUnVnWtVsjHM6PILPKB0uvXFuT3Hr1h/i+p
# DATA GBs8xJqMlOHNNMtsWSyTvlJvnJu76lEUWuvC8Fo2+KSDsaXasTC2TGz/sxwlCB/XJ7D/RzhspReAL8P6bkKiJApTgrifXRSVctqZ
# DATA wJ2HAsCx3ytJgJchrIwLakj90g7Y8Eb0ie6J7/lqILhu3nQHIBAeBrfupYz+mo0CJICFQHg5effTvDF5Ohgd1tJraZad1xH5rzXo
# DATA nBz2OlSs6WeAq6tcLjyEmK7Wx1AZ5qIYC915KtylnAjXpt7GJta1qWTbeGC0xDw2FaygRwbLgD4dddz8jXFe1ro4bNm+GQ4pddx+
# DATA 9AyV+P4soryL+v44hgqtx7kS8RFZNPjc1oZf1NGx7VgwrUdBFkhbvhK62EstOTLKfYgEpnITiopjEc+7MvGsbPM50ldkTEbuUjNl
# DATA i10KS5GSgIeXNS5Y16rFtmmt9H4WhWYPvy73Q4gUX/hm9dHG1sbOumVQ/lovV5e9fxg7v9UjLpV5kRVS1IobsRtVENMLelCoyihM
# DATA 50LxFemiVx/0PSq9aWbOpbKqXNxDqgrSR3sStB9tbN130XWNvaNESr6Iaic0bUQ2LI1vQa8JqWmhcZr9HSGFYrBmQajcJh9zVeR5
# DATA 8TxHnPHqwspkiHxbPUN/Wm5RDeyNrOFCj3ptb12ivvxycebG5/vpmIgluwl/kdzX9mqpMfvXB6/HTntz5U0Tr7UoC5NNYyyRda8P
# DATA 2nvfOfTVfI2/f0O1gasy8KbRuXp4k1biuEx1OlzODNlWKhD0dMDaSEMIIuxzN/8oyIsTcpV6Sn831idPZzjZj+hNzYKVbqWbzMCT
# DATA w9mwB2w8AfLXGSRIZBW7KIgwjmbThOYNNV+YgQH7XDR0ImSsGRHN2x1prJYuL9vIbKi5bD3SioSyL1jarCxjIbHAJHRgZrSatfI7
# DATA nr3lCbt9LtYfkYCQvXR5wliYmMLGqW4N5+gSn8m2WbiDijwvW5tI8WGCYJPv6B/8sqANk0XTi+PrBnY8OP98gEOlADlb0GfS8cBt
# DATA h1462TeNQwC8ibEXv4wSQ9VvUZJXWuZk2BxPa+YVxvKnM+hMkVi7k4hidCrreu/rrYC98PZpME+OyOlOQN2ZrXrpJMibqDI1tPPP
# DATA n2czZ4vNlz858n3HTGEvmQ3hboYziVsGq54VQFVL5sSxmUTnRBlP6IcxXthboGpWxpM+HAkLmpmbXgSbOQtYx+o8Q1cEOSTowMuU
# DATA SghTob/x0h/2B+RivOe2EImgmMJ1fhJ0aA1Ivj6uOr0NKuNMShcrQYA+qQdLcTurUwWmDcCLK+ETtduk6mq3cTXabfFTwK6BfDut
# DATA Ec+BCfuj39//kDvRPlJaysb47G23sQr/u3XzJv0L/3P+vb62duPmjffUM36+tvbee+/+UbL6TUzADFEqoPk/+p/zf37GuJdXWc11
# DATA tblWv0oiy9Xm/sur/d7V5lUSEKdAZ+DIXa1fpdwa8PjV373+0eu/fPXl6z9/9YtXv3r9569//PpHr36avPoyefU7+Ou3r/8MnsGT
# DATA V1/hX6++ePVb+NgSnLCK/wte//LVz6Dwj0q+qifw719CC795/TdQ5NWv8RU0CkWhyl9ha/B/v4Knv379E+jGj+Hfv4UPuUYo/tvX
# DATA fw0vf/7qywY0T6qwq82XV1XmF+jEnSu9EQFOUKqOu0+eDO/gH8kAJLXWkydX8yH85+6d47zTu3vnJJ92KK9SkU/xJWnh6D29wcOP
# DATA j5/381MEYII/lSYOH5/2e9PjVg+k026+TD/qyuawXIDQmLfWTF3H0+l4GfnEc/z0HteyvIvZ1vrTs+VHo0G/e+Y1IMLccjHpJk/S
# DATA Ih8cPUlvJzzl/sPp2SD3nvVPnjpPyCmveTsZHX4fll9eDYH5YeHDTpEvQ1+sRwj/sszimnkazo61Cbz+ryfP+8WMpOdpfjgaPUso
# DATA yQ5Iy0+P8W5zDAzpeDToFcRSp8cgYXeAvSbFCQrgfCnBPNkJ6tXhObC3kyTvFGgImY6QuTaS3emsd0bfjia9/hABngSzFgRDFM1P
# DATA EHqSek1b/e4j1JmjmHSEfirJD5N/O+vn0+T5aAAi5J0VLnSHPIMm+QCH0e/yyKC7R/h7pVPAfilW8HmjeP4U35FsimVPoPoVePjO
# DATA i5MBtWrXRKtUHOf5NFYfLkGjWxQX/IwsiuozXgoE6w+KfB9L4AUhn9y9s8IF4Q86CXhMMEkhbRFSJuHnNqmg2uGwDKBK6tOz/tju
# DATA zbeQDWKhXXiBqyP74M5Kh08btmp9f4gXFGc4xoiI1birAnUMO89B1ul3lgedQ56Whyh/weP+045sPmyhpL7t5/kEzzHVZZUqYP/0
# DATA 80KX2x138AAn8twvjltQl93B/Xg6mjyjtaGiK9AfmVQcMIuYPfxUzc8dSShlpmKMViX8ginT2t294w4s4Rhlax06B1sc/gaZb9iA
# DATA 6tfu3hlDsTzBb+F4nCXHnefwx+g5aokxX+ExHQBMQEmvcTVIXMWdOmok8C1cv8nxDiR6OG1TPGJnoxkuHX6sFF7q6EKr47t3ev3n
# DATA pt9MGgp/ZxzOplPvwLhL8QEIq6qZwxzuz4jsKxPt1YKGyNGwB6faqW+RRVuBvuI+59mOTLs84Em/fnd7koz70LHZGCYJSMvRDCZl
# DATA NBrgdF/H6b7XGXRnZPg8GozoFpF32JM8IWqf9CadU6Q46EGIMwzrpTdH0hvlvJS9fIq4iHATARl4hmcLOo4WZoLIIcik7ghE/T4q
# DATA 03nWL7L/9HhXcMPdvXMEVwLciWP3RMHusqcCtcd828B6TcYrqA8K3lVr73TFpE/Db9aJsv9x52R8G+X+553uGXYo+f9+mVyo/7xq
# DATA qtcrSJTwPAkvB6Zvmv0Dt/8Dt5/H7XlbXoLJv2UefzkWP5/D/w/E4N8yf1+IvV+Mu38jzJ13pD18zdD/+zlBRPDn806g9KMiVxx0
# DATA XbFNVgtCi8TdFf+0h4xyTccMc3QkoZYwdthWpJ6RJZIp6PYnxHxJEehNBE0PiTSKBReklhvknQklDTgBpg07a1AnBgyD6J/kveRw
# DATA 1h9McQRIHwseMvT0cYGfkLSl+qdGgC0Yjt5V8kDhCwQsDoyGg7NGsjlVMlwXs5Mjx8eJA7ZFGmtjHleiQKeHHIbUlNRFXJRlEgvw
# DATA rBcFISYlu3n+LPlT2CvoFqaMFMf5YEw6L+xk0jk6wlVCgaRzlE/P9Ag/H80mhkfL0EDSKZLJbKhFzUN0q8onjWRDUhrhlOI4ZmOU
# DATA VlDOVLsQ93hBMgwUwGQNIxSSgDwUWKYzOJv2uyTdwNjyyRR9BZ7CEDrox6Gc6LCu7nHefUaqUzIRkfrU6cx/+9H/UchYUVtM/kVF
# DATA dzSGekietNaskdzD9U/Ivk/YGjCwMxy51IVfYFefYxP5CazUkaqUNLdw1jt9oEWDvE5yIOZLQUGZ53Zoeg5nYkqLDd9ACT0jCYUg
# DATA yMYa370/Oh2ymIcTyT5sXdgx6BvndY33KRcpUAiHrsIpRwrXzXmjH48KXlr0XpyQiP8sz8fmUHe6XZT9ByM8DN0uPX+KFfURixEh
# DATA nmgygXtgPUUj2RpRuRmtGhTPJ7RkOJf6RGGlY+zwca6IBGyfh/8/e+/a5Mhx3vl+lXLIMrtFAIMq3Ls5wx3eJK5JisuhxNgQ+aIA
# DATA FBqlwY1VQPdA44mgJNvaDTmONnwijiMcsevYiHPeU7JojymRilh/ge6v4E9ynv/zZGZlFS6N7unuuaVEsoFCVVbe88knM/8/9Dbx
# DATA XJJAQdvNhXJsQZWbq7lqrbpVRg/IWEQSTygwkxUDnrzkCvJdirHZAJVCRgT7/vrSwXg4yEIllMT6BGs/RBQr3hvofGQPA4okwbgY
# DATA Ud+iqiu9ByfF+DepUsrav/Q0Z7fBZqcZzo5m8o0Z+5ex9a/A1M8bTWTvf+9hd/qAzJefAZTT5VpapiuP8NBDsnimo1G5G9FcOJ4m
# DATA B+mYgh4+QrgPx2FCteGgeoiVkqMErp+D4zDZK5dn4SxK9g970xE9IpfILts/RP914LdmD275lWbDk18Q1v4h9rNTl39SPknC2UGX
# DATA auD9MqWt/yh8KMHEE2og8fwQFIHyAptUydaLytPBgBJ0UAmCaPwoPBginId8Tx/UEW4kZar8vfsTarsHwezBI6kkpXgyW8xLsg+s
# DATA hCcw1jzkKKp36Tsr8vdhP05pGF7Sz/zqwSh6cEijxdGkzFsHD3oR4NaHP6XWGQ+WZdW+9GWan5LRgnH1oF6fPTiciXFwQDlBfabn
# DATA V3z8PZQSOPBnD7yUpjR9z8q/lYxG5zGZ53Oa0qsvq9JMwn68SNXP8qVEMZDyKJ9InJqN6iFNpVIKZzZlSvdhIRsPMIFReVIxTUzn
# DATA TnbloRVN6qYmqey8WqkOKqifsIWKXeNp1L+NxevPHq4klJNvByBVTAVxQCWDUaX/cDoLezQbPKg0Gjo1ag5IlWNABkJaJnswxgik
# DATA Hs1f5EpRuCZVpHBRV5jivYsxNYtl/upDatqoMQe1QqHyXVT35Wddl6loHkk8qL/e+wlPkXgYp1b52b51EUU5/Wx/pQ7zTPrAr1a/
# DATA m6t0Tap0G2oXXr+/ezvOqi5qbqVlVVxd2Wo6EYX4l6yLEn8V3YCa5qGKKn+WSlxe7USo2ZXTYUJfDqqPcsGRrf7ZQx256iOTIVYu
# DATA +O0qhU2VLf5ZdMCWEw1Tj3h+ZNr3URL3D4+oG6rUOGW5ZlKtyt0VTpJ5ZlNnwMG0EEqx/duh1inUAfgOVP4Pt5aRTp1fCRo6VMlA
# DATA ild0RKP4QzvgVrVqHql6lTo98mjol4ZBaVgrzVQXXp5PZ/T40JfeT16H+RXMZAmoBD40xrvxbC+o1PHqUrPSOD4pNSr4sk89erWu
# DATA YqryZP9wRJYQVQm4XREB+ZW6BGZ4lMqVaq1Bjx6OwwcqDX6zNzxUkepOqX2OKaE1jnSwW+R86U5LNYpawBmPqPntc6JGcQkayM78
# DATA u/nNNXkzvcRTuU4h1ooB5p/klvEIGayT1mz1ho/i8VEpPT4ytYaZa4dWe1UVJFzMp49kTlzi/QoyoqumAjCdH1SpIpcwYdrDk17Z
# DATA a6JPNxGRQcoO6dy6Why42F1OY//8JIomXJP9SqNQlf1qw3QrJtvW1dxHFfZeSF62JC/rkpfBal7qXAuqVCHWjkM0l8gniPsFth7w
# DATA H2l4gRpa+e8jdoecmwvFdrrp7V4oI5fy6t+GCfxZ0fQ4MJbKYaFZPqrAG/QQMg184yB+EPUPf1ZmHwyl+xCNsuyjlA/B9qCcRkZv
# DATA 6KJNt4B0csgyBD1EKHjyUYVMmqnuHMtCJ2yi7PK9Hv3H7H1D37sYT9IDf5B49O+m/o0bKIfvVchyoNdwWrmL1WZNVqT1BjUEuXsQ
# DATA Hy2SyBiS2dVeyN5QK5xKO0iy9olUVdr8WjWVOL8utAvP+9JGK8rgL2RNo5pVa757fZ1WD3OHlI/Czo3JzlTqvle6v4YdS36RR51h
# DATA /i7KOpTcwx3KMolmNCvcq5WonlOh7FVLVLLUbWQxelTphUn/oTWyWKNOk4f6Yi1MF8kAh8XPsS+2m6PyXm92gNl/uTeMR/3VZPIt
# DATA FbjPS5XxgialD20Dga9QQPjdrjwdycMTbO+3rYHO2ja13nxuUCdbp39r9G8TplWhnLh+5gqAfXb55rLBUDcDDAIp9IaS5oPJfCh5
# DATA shdM9j2dlk0lEaxabY8qxm9arOvUDVCy0EmYWzxlDUgGmoEfQytGfXxAiPBVWoNcq422zVc9e/BrVXGd0hPPd6mjlJmqx9HdS66V
# DATA MD7nUQW+BWPtBddZL/EmXsxZNRH12FIR8+0CLTBY2wI5LNlU+DDXWYm5Z/fznqpzW+qAShmPH/V1M0qrLdSkOzoZ8rFM9FYHNCnj
# DATA XlTH6ICSMl+aNPJIWJHt7zkbu9LQVrNqfoF0K9oXucbSrtupqx7irjIv4Ki3ZH7MUfxwB3OjMEehnoPmTXEvemhnSXE+ppujbh4y
# DATA 7lakUGh6eWQZUSbq1R2GCXnWCzHdoPngDpUkVzc88y3AN9h0qw3CHlPy/bVX3c1Ay8fSm1kDs/oppcF9cvSw4DegBhIeFb0jYtpu
# DATA qZumgAKZRCb5OtNurk4qNzTNbliwbXVLWhlbC3ZBsQsXg0AF6cmkEI8c+NY8y69zTylNIcvoovOmH6bDKJ/BPxnG/X40+SzXgP5M
# DATA QIThZP6ImttD4wd7wKa7PTfC/CB7X/2cpm9nZXtTwy643cLJ8gRu6EdYG5FSHoTjeLQ8eJNMrCmNy6VPX3kv7uo99O9PJ9NPXymN
# DATA 6Q+Hm2/zlJd9GofjUWplU7B7fVS+lIcFr1TRaVWw1/U7vdzslpuwmkSd11wP86MjxzhQE58sxJo93K8zOncwAItVvp3F0mp9Vh1o
# DATA YHxVN+TcGjxT2c0/ST125q0uzEQ3VIfKLB6Nysn05HwrW9nU82hmSl13o/XsJ3Tipv3XVQc9hwuPwyu2gkf8ky446iJH4Swlq0R9
# DATA sCfQdg3kgXk+LM37Mi3jvDhAbHLj6E6Vcb7N1npUoRhED7knlw78wL9V9nlstHxEltEgNsN0MZ8t5nyyoZhZMqfi3f5lLNussWZx
# DATA zC2cT5OHethdZ8tKjdYdnanQj/7TOOrH4Z5lojWpW9t/uNHpYHsaak30vcqrkG8tyiZZHZ24sshpDEx3JZvsOsPz043zz0KjrGHm
# DATA amdlfj5pnC4N7qt5bnQhY0wbq5vjY798/RSyhsWG/Axxx2xZMRg2T8uDgfYxNiwrRT94x55L2dUzKJjP2oxdrRf1GtcLzsOStnI3
# DATA xofdMuJ64VG9kxVObkIRiJtOTTXzw8Puqd85udyJrJn/cEdOVcmke8ZLmmk5ifqLXtQvj6dcLPKVWse6NTEO/Hul7x3Ipg/6EA7Q
# DATA bsJJPM5cRtk4f8iLIvGaX3Q05JSPbovSDEt6Maro8BD7mEtTmR+Wy1dW6qxega0ANTfs0vz0vpltFG969Ci3Yqh3bWGHIP3xHoxH
# DATA E177xL68g1u3Tk5OKie1yjQ5uhVUq9VbaoMXNhC9MX2AG6te1WvW6R9e9kWN92QDIH3ni550ZNn3hJ/zA3we0BDEe6Zq1Vq/3sHG
# DATA xzuvsewJ7xZ63296fmdYC47bPwjqx351SP9t/8Bv/iz38CAY1AY1eRhRzK+KpjRCRk+eyDZN5GkyzymYjtT+Nr4x24xFFbe7xC+8
# DATA by7bXac2P5mr9qLzQbajx+wBiPq8Fr40G/CsLOlUvXq94dU6dS9oVEe1auD57Vq5Vm15fr2Wz5h+s9+Nqqu52qp5tXbtx36rOQoC
# DATA v9xpeIFPj1fbx/T3PQTdqAb5oKLBwOc85unCfU7/d+qNRrURZRfLpuhrKy9FqG3/uB7442o58Ot4ZbnT4cioiHi+1IpLviEIql5Q
# DATA 94/9oDbyfd9rtH8cdNo/e79e63g1n6pP0B751Va53vpx0Gznk9fudaIwXAmy1aBc6Qz9oDouN6v0zzE+1ulyrd4e+j5dbjTon2P6
# DATA WIh5t9mt1gfrYl7fWFPV9kWqqAc4ofhQeYIPVA0/5Pn9gWosh3pqe/CdZqPZreGC8T7RI/y/Q2PQrF4JDr4T+VEjah0qH9vBdxqd
# DATA ZqvVOBQL4+A73UGv3cMT7Hamn/vNWtA/lOX9g09fuRcdTSPvR+/SdOHjcEi2Z+kubx9LqSssp1ES41ndpe10O7qnCnZbksmUdekH
# DATA Yk16Qd7p3BZDwNxuRiM1v/l+RG06DksSdGFp7rDoCINxVmpV6scnpZY4wjhgtVNul+n9Vv8WzVTzIRYd5baZpwpm9QHtQ8+PE7m7
# DATA ZjmrUkxOvgHjTy/GTqKHF1geyNYCxANYMIvEaVW9mHHjwUVb3IiR9wpUNxqzudSWVpJ2nnGnPHsrdYzNhuu0VB6ttvWfoql/+gp2
# DATA 71EnEffmvJN8whsgvT+HcJl3+47ZAln5fBEly3u8L2Ca7KX71r3m5rtJEi4rg2Q63lv/3N3RiB61nlV7+f4yWkLkUT+DFl7BdkCK
# DATA Lc8tvVe9T185sCM4jsY45S2As/fD2R4HaqjkLJx8P1qWvEE4GqFy73sPIRxA/5UARJCf95Tdk0iAff0uZfWeFalXoXW2f2j4xcxx
# DATA oZcuRiPvdW9PYlEZhiletk+X1BUKSq4cWBE48HD0UzQNWNb/0HuEI8+9IcVKveEiIeLxR3aq+XC+JFtBaR/qx1N5XP9wqPIil/50
# DATA Q/pLEm/UkslRPFhqQJbJFmyxWZOWAQ6Jr0YyXO5h8rxviiKCFO6f7336ynfE8/vpKxQ0RIuiEWCwFdytTmfQjfh2WAhyOD3ZGKYY
# DATA oxcOc7IY78X9/Sw1HyzG3SjZ4zA/hbwg/VrRuZl7tK82ke6JLBwCF10MetOnr+DrLWrO8eRQH3ORMy6vZLFfJIj+jz56ryI7Ln/I
# DATA x0PoO1TgvDegxfcThPNZyXuIgB+hMOTR0G5I8vTbo4h1Nz59JeRsCCvY/Qftm2SEbzq+aE0UY1zqjeLefWpT2Hr6cTyOpov53t4+
# DATA 2jgilUTHZFRkkaJwQJgn+1VlhUQF6xu6FDCbwMvtfJpOsKF5bzBBwlE2eIAF9cYQDHn7mCL9ntJsoTDSRXccU0GWvOiYi+0OPcYf
# DATA K1Cfob9vycasPVXUHBBNx2kq9GNwQuL5cm+fwp/ghkcqqn+O6P1EDlyEx9FnFMkKPfh22Bvuqc2f/KIRGc1pKKJ23LtQhPAV8fnJ
# DATA Z+qNfyY9YJzy3z2+gd6on/vJZ7qUKP+xOx4KoPsSvlxfsmYm31+hUWW06EepikbWIdKv9D6zSW5+V4voo4StrW+I2j1utHtL6IKa
# DATA Z/KVH+98nSrmPUkOdTDyGeeNHh3qqO5lj68pG64veJ9OzlVklf68Q3ZQAuQuMqppart3jFiAUnzbW3v7gfeTSoU/90vr7jAFRRZw
# DATA imRyPLh7tRIjkc5lEXq37BmTrWYf+mLW15vJcxv4Vb6/oba9r9/jfijPSFi8pT1V29lxJpQMiuOowi38kfybr95mwStfx6cPsgrO
# DATA t6S62Ognkynm4c1FKA9TGZpQUIgIZMUG+PSVdTv57Gjx7xIx/igR4GKQ4LP6IL/rnli+rauifPLGrqPKBMnUeC37ZVu0D1RcPoUU
# DATA 6JhsD6ltJgqbas6G/NQRULVHfyX7bnJEk0GYPh6b8Z55L10s1DLdWjbUq0NzoGJ9zUK1yeqNqjs6f2CumhGav6meXG6gUZ/mVmyM
# DATA 8S36e7G7l6b5rmiimuznTGYlZA75dclF76/+imKNCkH913iP/kzfm55EyZuUeXsmi6khpCzipl+Ze5qsJCSc6zVOTNB91UPPahDI
# DATA 1Hylowt21WDxRogA0XW708zHJquJnJZ97y/+wtvTUbt9W8cEkeKATBUw+Xb7tkoK6i9ukWU9evOfcRSkufHHfUnLq69KQSljByuH
# DATA Ovv5S2bu4Nu+3JEFK/mB3rGajUhK8UjKEDeYQOS3fXVPYfiQsLiWcgyjlAcOKnldomsaI7cjtEWrUiA5phy3NuDcQ/QixFFVU8pk
# DATA Hch+vsbhRmVx7O3fvsM246evvGMOhaGZvLoHs+/TV6TpUfq/J995DsjNfT59B9vq9oL9V5Hg//O7yqf0v8lbepY8nc7Z1eqFc8+n
# DATA GcurEgAfNqMA6KH17yHj6Vb+1uxdPr/r3//BelBHaIfnemNp3DIDzA5kuoPZ7mD2eQez3YHsF/pAtpfbbqzOQT/TB7WN54x/zp0A
# DATA HFnHt+/NWHUPI1vcB9ZEn97ObudtxXxO7tk6z/28nGo8T7jFdpRy/MXjfOc16mmLzVAvkiEaZqWiLetd1gqeXAhH/C1/UL24eCVN
# DATA ujdF5sqblpOejobyY9/54craF5upZA8UDv5bz/AXTgdnwOwOF+0BlTv0YKi8YA8l8yU2FZvnZ6IbkA5DPhGra5SnNlzQtJCPIy+6
# DATA NK558Op6mINQmJ9zPHiXUjxNKt4PZ9GEz/kO+Ow+PaQO83Nl9SisIWod1UlPtiEw8Al305vBaqCAJko3YEflHa/g49Y6AnyemKNN
# DATA 1gIZ2Uc4l2ZkeP4Sx5xR4XC6m8kQ3ocL4+71JrjM6kfyjph+WsxgNqQVD7YU/5iySTUdwMlDLaYPS001GzKXpywBMFgkZEUsVtUQ
# DATA XszDtiYEZ7056+086y1fw5y+jtPXuajZttFAvC7dnXvYwmbJQeA18G1COM8o8Dw9jbdtwyV293m2XF3OkuP1D7Y/sCiituToa1zY
# DATA 6ITEjmWfgM5k5QXcG++/Jj5R3QAnvB6FQpLQzHOmu8qusFeMt39UGryJSGthU/J5QxQujkPeb9RQm0miGe8+qkjPfovjWIiqeCFM
# DATA dcC3HSKqnzLxNBdMNGuV5hVGUzwj9LP20vCF18TRqiKl7zGRMg+9NuUOP4tcgDff8Q+C6mu3psoqLN7TUPc0ttzjV9VN9CG765ZE
# DATA K0uKstV1bqpVMHowawZzW/KIzAZ+gg2JZEzv5T3BKp1qNRSjl66a2SXpeeJjftGMxum55MAtCQLzJ5Vbsk5rh5Jd0jvUzJU7lsEZ
# DATA YkJmdQC2NBUbjdLsF5QqCL8Yg/J9GgypfxajUXutrfaPMTaacMtnQ9EMtHEidmTFu9vve3wmVpkFqR4+MxvSew9rKErVExMBM9Iu
# DATA IL8ujl42SsUQpx4Hb8QuDHrbbDEa8Y8LLMPSoB4n2vj/URqJ8o6I2IjuT9yNKYtFql6LSOk6jwXblKNAZgkMCzal0RNhXhOnmBZS
# DATA kibS+WmVK7bXRxDQt3o5jIHdiPUyOdO4g5ci4dJ48a1mewB0hrMznM8znAsGkrOcneW83Rx+BhQrP6a3ceNIRTMv7KvWkJnNBc1G
# DATA DC5G540VEe9HcyrQyZFI2+WlF4UtNh1g3JoqCchMKVH0EItGcsE/i+2KUgpqy+Jrwxrrz2khZ93YKcY1cZkZkUpYMNinBL3FUKLL
# DATA YtjTwQDbvyDTx31B6g2nJ/SzRyUkwyXndcVTxgUkLSl2xxh30c9MB9wxcJ5b8pXis+Lk5Ae9ecjezLsJhquRGelMiuykvcdOubBH
# DATA Ng6ENE+ox8pShpG3zFMG2RDNyNRwlPJ2MVg6SOIR2WKp7tX6VHhD6s24lDiZcsqHQpiwqDjciGQ6HcncSYwY7S+bjslqnCt1wRBW
# DATA wX1PK4VsSedb4ZJ74u0JRRmKqxJlrNN4T/kfB1FEyerHA5b2o9kdDDUIHGIPI/YhULWayxYM5ijTL2iK+IVNQO9jxvl4zClEgGxZ
# DATA MZsWjkGqijohxqLrLpZSqZdz1GdsEt2SyI+idE0CxazIVeFVQVVT1clKZb/lCVThUclGaII86iTROiMWRVrSdiRIcWE/xtk7GejE
# DATA TlViklR7P4L+S58ykexCtv2QfNh5CzIm+In74nHVLmWGnaF2j+WdYk/qqbSWOh3EyZgXR9bNbTlRH1PeyHwcrN8ZjpGSmWTU1qkF
# DATA Ges5W/xOxX8t91N+cHUkU0BNz8NUbGHunbz3tbgn9a4Me2BTWiG/jQ+ZGs99No8xNSDDl0o6XMxjdBthwjpdY6U8yeqn0qGALyVu
# DATA Y7IQcF1NKTam9i8n0xOpn2gl1ETQR0KwVSf4rSmHP8e+SuS2tEVK0AyuBO4aeWwTu8TyK6DxUyljS0M8MpCuhKcLCRU3ZR/ZSJRh
# DATA kkIqchyQxo6McEVBNtcN8xRhsiyqyZr5hC0ra9n5YjO/gNb+o0clw9CZHwHymyxtgs7/d/bL09+ffnv6L6dfKUbOV6ff0P+/PPuN
# DATA d/rPYNrQD1/Qv79ZRef8L/rhMd30GPcz/Oabs1+ffuXRl98aiM7XFKhc5q8A7fzi7Ncl7+yv6Tl6BreBnvMtvekPjPH5W/pBmDp/
# DATA OH189isdmT/RLb8XUA9gO46l8xzMZtAp4/gSdThd+jPPiWYfRVMKJ4l72gSreG8/mI1kfB5xjxhJ35AO4xn1FiPLG6E7R6wizqLM
# DATA Z5DNhaajkRqf6KVa5ncrVAfLiSo81VIcWic/v9E9yE2DddaVzPXhdbKqY26FSZddLj4wEr1pc/d78p1H9Csm7PC4pob1qdrcisHU
# DATA AXZ2LLarR+xg7T1i6xOFU8pcjGz8IvfgkEmjKGeYDmk84Xxkuf10jplqYbeyRnMiCHMoJZ6v8HXOr36bHZprWtbTwuycnwzH2XGW
# DATA wHVYAhq4c0kD4CVxbt7Y4H8tY/9OQ/9FR/6bGfileq7mQ8bgefZa13XAeKwcYBRP/tVr0rsK8qDXjWdqJVEVHuVZgpcq8E0kWZOq
# DATA vCl5SgLbS4bL+XDMocgBE86gXRE8qsiyhUjqiEeMl1lgpRYq6XPk9lz5Z+WY3CA8nmJUUKwZHWO8QOAmPJzSg9piUOfqDjN7QYhF
# DATA 8P3AjDgJJ3PbLdabzhxjxzF2HGPnOhk7u44qO01zdrWSb9jkv4zFfxUGv6PtONqOo+042o6j7TjajqPtONqOo+042o6j7TjajqPt
# DATA ONqOo+042o6j7TjajqPtONqOo+042o6j7TjajqPtONqOo+042s6zRNsJGuFlaTutQWPQe45oO6trzzsxdzh3Ve5hV6bH72o2cwpp
# DATA jXoh1+vNdp6bE0XtgQIb4XAjRa/HgdaaLAPS41ADCYalMvx6Mw/xqVGGr0EjtepePah6oNv4jc7Ib1e9oFmg9jT9RqPdXSXl1Gte
# DATA 3e/82O/Uh/X2cRA0xn7L96o/9qu1Yb11XPPzUegF/Xq3uyYRjXY1S4QfdEwiavkAgk7Qb6wSeyhjvXorGKpctOg55oEVek7zEvQc
# DATA rrEWPYcqf46e06i3w8vQcxr9aOBn9Jxm0PRbfUPP6bW7g34no+c0mw2/ff30HFXHy1yNzbhQE4KOHm5zN61zVNV4HCl1jk9Kbbak
# DATA cmtMjd7wcGfSTvFtysFtu7bExFB34WjB1eB27BBXcTtqotk2xirK+JB3cgzD/vTkoOrBu1H1dEnmAD3crldfod3uxjRvyfpJLtcL
# DATA N+XWymQ4L8BwDjfsB1gdrRQlaZ2nVtZtt4Ssuho1tOmGktWMuonf+a5U1WdspvjkSvscGzGXeXZhqsToyQusEEfZcZQdR9lxlB1H
# DATA 2XGUHUfZcZQdR9lxlB1H2XGUnZeLshMPxH7Dugdq/EP7m9Sd22rEVAOX/Fbiurh/+MjC9DyUfENm3OZgcOrIBPMqPQH8zqevvLr6
# DATA DlWpD/WAol6yemN2izqgQXexnXuoIEEf4BiXtHw25UdLPp2j31qMUsX7r+oMvHUojQ+eoaypQpkolPUN9MPr20b8K8oKYzObpPLi
# DATA VGX+YJ6lmXrHT195zzp5Z5JB3aVKgUx0C+d83BF0dwR95yPo+QNh7iy6O4u+empwo97ms3BGvVDHc63FFqdhzx8L0KIyp5laihK+
# DATA jftRmObQLXwiGsqWIBfxSJNSdybnhLWSCm+lK5yW3fUMOieB9RkxlrM4n5IEpVfBhToTPb4uyy4ifmsOg6pdVqv69cp2RRXkT0oN
# DATA XgmH6x8zPXNzhbfbQv4z4nBM9OLUyurNKu/GIGZpdPmc13i37jDdp/3UikI7LEoc7kSHJvexuOsmQXfVpXJY31efN98tx+tZ5Y4/
# DATA bb6T+1wlM9uLNt8n/Tannz9tEZWXg6Zazl3sUFvNHUPMFi33XE2A/9yWdc1+gbeeuzo9D5BPOs+LeVYQ22S3vukFxKrmmpcsODf+
# DATA 4x/+h0lHMeJW/s9YohR9ziicZfqraimR96QlC0gkwEabshTDBErwrEUNtdKYaiFDmcLZjOok6+tSx4zWR5PYyVyO/0OPdQ79I61D
# DATA y1rVvPihRWZPqHKrw+LK52W3zOzks24a2cFq4zjDZZUUkzP66CVdYF8w1xS61wIBFFVbL1REWUW9aAH9zf/eXEC60kvxvItioIqc
# DATA 6gL6+GRKbTShjs3Tp/xSZYJQn7SYwBNJQ9Ks4r1LozyMnPH0WAQpKA0sOABhg6OIu1UUkOwfVuUUaXULVVpPXiomBTdWLqZbuGix
# DATA /N3/2lwsqouRUhE50N40ocmIaTkTNRGWyzzN6bKmK+sqyydvFqJh9cV0EAXfAfXh0xNVRHk7kqXZ2SzOjYPW5XgOI/rJS8lO0Y0V
# DATA VNYvX7iH+83mktJ9vBTVJ2Ey9nh3V9bFneCawHH6x9DCppI5ooLh9Qv0dZEM95O+SGlErB4LneloAgiOlICaDXQjJnfEc9HkwO5Y
# DATA +2emTjx5+WTJuLHSeZIR6P/5591HoDcxyEaJDAmWDviY7WqKV3JfWdrcpMIRq5eH3nhB488oTLBPbgb5ZGS092MxHtUAQyYSGAbS
# DATA bFDiT14Sueg+D03l73dtKvemg7nXRbUPUTpZt4YxvktZNIaWDTRjejTyYHLAitBh/6ch9ueoGp+isBK2x+NxPMJ5A+QUVCrIUv98
# DATA EYtaDVQQWVhFClArQl9BU8kl41IFlDcCxaNpG4HmimT3nQ+m2veoNYV49qF8gtNEqIwYoKfcieuCVcI/T8IOejnEXRyc27nSLuFK
# DATA c56zl8RzdlFe9zOh7pjbf7kd2y1zbhpI59iqSRblETu1NpK7n1EVyOdINO08bWh73+N1ULxXW8mVs7zXyohuInqvplzdZtSxxfmC
# DATA SVDF840kNjuTSuI7EjXIk6lxXGROJkXtUw7hMaDcRuYvK+iSt0gFXwpZQAoGOyMkCWlRC3tNrVH63FwnMz3NS2mBfwBP1+QI0EAB
# DATA jItuj5ECt5QFNfhGaWYdGDlRmNWZqKitJOqxz4Qs1rmUFuY9sL49bMSF3uZxrj7IZjbJLN6uCk3USdbgRbtQ5xZyuPIyGY92EM58
# DATA dObjzuajXdfcOqxbh31Cq3GjkXo967DvC/fTVorOiIdPh1RxE5Rw3vuD6sXHBnPLnOqnDK+tbl1ZL8wWkrLlsU1ri/byhr1as+n+
# DATA gqO9sJSw6amc+zfn0970RNFNWXSzbnqu6D0regU3rpzmSoE3WSGmqE79uM/1QRaaXn9Ny1eqYlH3gl8ue06FJa7OmWrSeXERHIfM
# DATA NX/Ptqg8zb2nTt22qcRlpl+9A0WcNxWMl7kG9PwixLHQNGcS6gw9faos1enIfks00+OJzDjZBI/0TMpAJKn9mNWqBZsKFBo9g+fe
# DATA 0h0J+hZ7ePaUQAhPAIzJrp76BJa49D2y7tgX1zLvK6eYQLgbCzTqiVvT1YLL5o3rncZZXcv2FoLjqfsoKulCCZ/PAH9xrGQLDshS
# DATA SNNxjg34PxTE79vTb+jfP54+BobvsYdvjOX7Fqy/b06/ApRvlQ74v0//xMS/36m7H59+7TEo8Lenfzj7v05/f/rl2S/o2T+oQL9W
# DATA CMGvz36Ja/Tbt2dfePQFREIBAYJMiDjIcwAWMjfwTw4G+DxY/bm+exCdkO3Ak+hZCOlaBQFArz4eQD6iC8kujQGhjg+rsncVVnfa
# DATA ZeaB6p67utPSffZixq9BE+LwyMjoif8kmi9mWxGAdyF14fUXKTa7UHt2AMCcva97iZvm/60Wy/XR/9jCYsJKdmuuvhV55reiZTSL
# DATA I7I29P1vqwseVIaA0J4mV4wBZPUwRkIv5jz+qzNa1MQcCXDXIrx6FCD1NVgEpzY/iQfodBgGzxBnbJdLpg+goRPx2WUx5WGwohZS
# DATA 59abYwvDgqX/5cdUbT7Re090RROXKlnizLjBNC4+mqxgAXevlpttnZWG97TggLsnxkECnYVwdRaCRgNeyjB4OZyAN2YUXINNsJNJ
# DATA cGGL4GYNAqmixewwZsAz06quAwlopVotf22IooaLsfvi/tI7SsL+IlTQvzRbfYCMYX6NjVGD+UWJpWz6xNL8MbuesNbGsojpLOph
# DATA 5Dem2E5wQDOuszI3JTiVfXSUgQPgy7gClqeDMion97NUhyoeVGxxfDYUywE+OibgqTgothqSP0voUsprqaq0lfkmi4QcWb7RZF/F
# DATA +yACQE4uyKa9ewuYIcl0cTT0FhMqprmcYecXpw4j6DCCDiN4jRjBnYehnSZJFzWob3SOcJkpwlXOEBxV0FEFHVXQUQUdVdBRBR1V
# DATA 0FEFHVXQUQUdVdBRBR1V0FEFHVXQUQUdVdBRBR1V0FEFHVXQUQUdVdBRBR1V0FEFHVXQUQWfGapg1Ir6A/+SVEG/HUT18DmiChZX
# DATA oHdiCubheZ26Bc9rVQ08r5XP134vqvcHa+h7zcCm79Uz+l6zszFvs4IZ+9W2F/gtz/frXrvldRplvxF4ft2n8qKrQctrtwtYvlaz
# DATA 0+6212H5clHmfZir8aUXWshDv2Xi28gDJqtRs9da83wQBNnztWqGTGzv9nxNXqnyqxFk+bXb8/WGFf+ald87vr/RtpCP9Vrrou/3
# DATA m3Z5+1n8azvG364vUrb8eH23x5stO/k27HHH7JdHVPKbnYu+P5971R1efxFIpDQSDYmUvsyCRPZaYb/l5yGR5hEDiQyqtW6jk4NE
# DATA Bt16q9nIIJG9ar/aHxhIZL3XbLfrGSRy4Peb7cG1QyIn6M/L6f1lts4hRyiPoytYdwgsV4e2udh+MK/VFmHO9JGX0WwG0/o1e1hU
# DATA htvBVKBdlLfvrVDsO7WVsxuxMhdRveihuIhSgvoelSUPd821StOiGnp2tqjbPL2rJZ83etaKffI5R2sB6Lhlh4LajyDpKKf0wzg6
# DATA gOjlZkqjyYdSIblbTL9iIZe2lhc7U0yRiT24Uk3EfAp2ySkOwVEgHQXSUSAdBdJRIB0F0lEgHQXSUSAdBdJRIB0F8iWjQK5CHMfh
# DATA 0W2YetSr44wZJfmWfNUnWZAJCrn4vq0ogFb1Kj1NdeEdbIjc8/df/fSVf/+HChMP767VGeBn9iT8cCaHDfBGCmbfhBMgnP/zpYTz
# DATA Jlo8H18ah5PFIGSdfjnVJecRqTnP5OgbDlWFglyIHtCNfPiTzIGUhrYcITF3Rsedvnen7885fb/mCJc7i+/O4j/JWfyNepzXekZf
# DATA FBGnfBA5O+4tw8rrRp/z6cvH3IRWp4x2kFE1URjwAVllde6Nx/uKkqhb6IQdIJmgnw7CdGvmglG0bDXySpLjeCLrXlWlOsmrQEpv
# DATA Evtt+NfNPEUzKNtV5aLxtgIxUbevmdgHjXWRD6yot3MRr1Yam6Nuxns76vqiqkd7/egoiWiqfk4KrLBMCuxrJgXNtdlfs3PfD7Zk
# DATA /kaFTt1KUKOlg3he1TmtEZd5iHRnIq1ZH3HPmX2YN83XNxl6VYwj691l1sjtG1hkX+TzpbijdC5diTwpeEZTJbIw+ObuUlCOuX5J
# DATA 6w6wfoUOjfoRMgKVgYj53kzMhn6MuR8/Bg1hltQ4CZcy8Ehx8tifamGNo0VII848ilgaXAlbfE4dHJlfOFqvREHWxGgHAc8X78B6
# DATA YVR0lrWzrM+xrAtGk7OqnVWds6o3s5WeJeWrfCsITX4Z8asfgb9n1I6wip1pHbGeDFziJaPfJOjiaBynM5ag8T42dBU23lk3J4Jn
# DATA 7iRiMmvJ03s2MCpFMyzjJ/QI6k/Ros4THFfErsx9NPS/Eyvpo+E0iX82NZI3SsE/9NJwAL5OlJBRxBJMplTS2TRTSGeJIhaNUrOI
# DATA KEyXPPIOp+MIojw8myC7ryScDJHiwb00WtPAGsOE4M4qpdzCKoJSA8dWhQ1Thpxt04903N+DME++A8TWCaXaAx5k1iEam2gxCdmw
# DATA oXpV8d6IJ1PUIXpGY3a1ITCJHszZkOQlFWSQ6kenKdxWqodVJpBUgTG/zAKFrjMm1qbtL20wwmh6pFP4EU40S7lJtcrN2WIsyEL9
# DATA I87Eigx3QSS8Rkulls89fnpfalo2buhNkSL/mrL+6wBS7ZwIrUjK0FPGhXl8Fgy4bWTvPN2WqA9FzktaRbRUklkYqWdj7sIkjaIK
# DATA JvKz3aw82AGYGafh3AiGZeMR5QVVWEqjTDiVnhJlGXa5jrC/hKsyjtAkdoVepvCNc2weUABzMg7jPmiwFe+tKTdJDH9GmQwicMpg
# DATA HKDzS6zYrBCQ2LI6V/fVxKUbqsJeWAr6Zj3FMEnNFRkklnJBi+yryVn+ef4xP/XSi1O5aVWVp0CqP8v6MiYWSM3NoPZKZv+J3ucb
# DATA 8sQoXCp0eN5USaknvNp3BjyEMq6nH4+l/7naN2Cb4p0P9NiBNM2iSS8eXe1beA/327oF6SU0uwe92vc1BGAxiMyeIWp4bEtOqLXl
# DATA 33VrMbo2Bu2LN79yJFo3tdpdMthNpF74idRF0bPPloSw2dN7HQzTYmZfOcF0jdLx+fzSUY6gIBrA7IbM6wpvwes+WzrKz6OE6I64
# DATA BS+3sVwb4ZncquSLmWxUVibH2bS35B1BoTmb02AW5oWYAGOrlZmH9mgKbOvHimorJk3pvDArzbwJBU+Ctr9FQDdXa8l6OY7OF5JG
# DATA nRyHMw1y2KkM1pToh0nEHvWcGnYapalmFb5EpltGuOqG96Mkh7f6p9OvQJ06++L0G8Wg+j1jrr48+2+Mq/o37+xvgJk6/e0q3Oof
# DATA QatiIBU4Vl+c/Z13+ruzX5/+6fSrs19RoI9L3um/0i1/pO+/wHfv9FsTGqhZm4FXvwDXiv7rmFbPA8mW6jCeh7OBKhhLYIeMe5Yh
# DATA gqytmEeCPlwTkCtXnRPmZOLSmLDTgvulgQLz9OXSFH2c7K8VRh71HCl7urYirN7ABlq0kwidhQNY2QaodAI3Ta8qlsj1sasgCd0v
# DATA vHctsoqrmLnxLa5w1wOrolFvpjb9opZik/C0Hy55HyHVj/uRA1adV25Xzql6A82AS2AWJTgryor1OI43YMC2nL70yHaHlolaBbG2
# DATA 4On1fojlHyVRP47gjQajgPrUKIG3K1tOUf1iPCFzaCE57I0XqfRnYoYtherdi2fRCsVql5q62Z4pNL2nRa/aJRGOW+WsgEtbARpT
# DATA dYnB/6XwPN3QwH/l4/5Ow/6uo/5NDfpSGfOpN4P802os10GfyifRG0ajGawTMjyAYDaRyxKcDJfz4RgrspL0AxlqIfSOEy5z/gC0
# DATA NLJFVkepwwTN6F0y8MNjGidTnR2JSJvx1gOsySYL1lKk+I9jwwXazp5SuyPgYYqwRB3xmS4ZiDn2GwZzcXFYBgHjiXgsSMWEKKP9
# DATA 93PmBe8D1JsoFAqIX8ICCkBN0T/YUwE7T6+RL+ZTyEP1mNTlAFMOMOUAU9cHmDpvHNlpLrO7qXuDVvtljParsdkdScqRpBxJypGk
# DATA HEnKkaQcScqRpBxJypGkHEnKkaQcScqRpBxJypGkHEnKkaQcScqRpBxJypGkHEnKkaQcScqRpBxJypGknhmSVLNWbwatS5KkBoNB
# DATA o997jkhS+ZXnnThSdqYETa/Wan9erpf9dtvzG/VyUA3or+/59E+949HXfA71ona31ljlQXVaXgDqU83zq+1x2Q/on7r6WgBBUSZX
# DATA e911ICi/IwFT+mMauDX6qGahl2qNplX0ioMkUKI8uCqqh1EjWoloveV7QZuS3fD8WjCutct+vaG+rcQz6nYHa+NZW61f1YZXbzSG
# DATA zar/vl8PvHrbHza0XpzFwGrUg2hdkKs1tlmnmNb8H3fq46oXNMr0j98eB/QaKpY2PpeDNn1Z/aHw0na7WQt6W156EdSRtBCNOpLG
# DATA ZqGOutWWH/TzqKMB/89GHdHXcFDNoY4Gfn/Q9TPUUatLWRUa1FE/7DU6jQx11K43qn7j2lFHvMOkzKaHzRJSkc3PPn2MhJ78l5q5
# DATA PRmwmUYyM9gG+eGRK3vzDvShnBOuaZxwsvS2Ciiywl51yPMIK9vm6KHo/q5wIm1pBMUAvAuM11se2z54b4QQWSVo+wI9MaE3p6dQ
# DATA uC2UaksVbT5/NifHkYQcSciRhBxJyJGEHEnIkYQcSciRhBxJyJGEHEnopScJDRRHiI9eUYJLJ7cH35NLw2VfVg8B+yHjppSan9KQ
# DATA LUq+ujRXlxH1yOqypg+9g3CZIDR4lXLoiPlAn1AM5eJJHkSkfr9HwfPP6dqf351AFAnGAr2P71uuve/j6Twcyfk+vuv9cD6ssN9g
# DATA b/Dqyavpq0t1s80Zyk6yuKPS7qh0/qi0da7JHZh2B6Y3S/k9AwepcSZ1kFXzcOmF+D0nbz5n5ROpzygBIxGOelPCz5DNG42mJ9vP
# DATA +o7jB3z8eJZMpwN9/hg646ah0viLrSiLJEqfQNucRsRkiaTMKUuQPn3c8q6XLmboVKO+atFxashHZNkosFFCAx5qJ+T0RvEcizhT
# DATA mjykrIQtIJNeshh3D6ENE0/4PHZqDlUP4Ow95vO7n8CFm1MwSVjTXRS00950yk/0FjPIbMu55m0K2m/ChkiWso/O4yEqS9oAIutQ
# DATA AUSQXKqTKOqnujuT9KbzRMxlKsfhdNTns66IOSWW5sAsB45SGeC3I4ryaMlC4SbbTNmJsg7LpONUulZF5zRgIjeazpF0utSdnoy8
# DATA cJRO+WDwVonwd6h6c9ORY9v01iixCo8Fm7tsbXJ26ZvjVJ+iP0FdRPfM4j4jnO9FP17xWFE968l72JASQR49HvHJXJyNTyvem6zW
# DATA zHXX04AaVAeKPEJFasM+NgJxWOYYolL1D+fnibpzznGcT2ggMbqC2I6K8+8ejtLgZdR0wjG/jgY6Lh0lCd9bzKVwsa1mpk4Di068
# DATA Oe+NK6NYUbhQLX4GmXqG46RG0fy+hCf+FQ6RTMORnSWxOc8dJuPL6Zq/IULUyDpq/BcWNkcjvGpl84+Q+Si8AZzT0jtdg6B5xrYU
# DATA wSMUBRuiXqZHcA2a5kaZkY2aiWp76GYx5l2DxPld7vaNraTUJG5OCfzFOcidBeJmFG5GkZ9RFKuUm1a4acXO04eN04/rm1bcQ1Zk
# DATA OByJjp5SPPPagDeBKBVHGl1mz5e3d3QeFlM/YDoscyGjc1QvAyStbsZ6Zq49uuUH+ou3993zIms/aCKcu5hRPNvr4lxvWFHu7EpQ
# DATA ZX8jE0pG8x1iqW7PEK/qe86kWomanZm1PCF1S9TE6Uk/57ySO0RSP2hiaS5kdm2ldV5Eg20R3QhClfkrRiurpT2/NFRpanGaFzsy
# DATA mqXvUN9CrcM7MnPxktdsf9cz9dYbk0mderW6uucE/mma5dNEOjpK0FHyUxqZhem3cLP4Ru6O+KvSYZOZqYGcxqxWG/dMV4c3Rg9k
# DATA zURPGbAMhkk9wipImbE8l9WXaQHbVFhl8rSsQmDSn01LJHbq9EGkVdB2oJy+OLa3o+8423u7N98Z2i+koX1Rys5TFkLlHcDZBtlV
# DATA A9SG0LDoYKg92EYvVJKwmULzVOVTnwtZQf7vFTONCkKvV000WpHKXcsz2kG81tpHnUnY4lsE4cppOCgZgg5bWYt0qAysQj3FTnEp
# DATA WbVb/LVh7c47SYx1G+xSZC8iXQKjPn4AG4a9/3Kei2mHcd7coQkkZoHRumUXpaopQqaiT6oOMvAWLmXy5A0YmpZaHlVjtZjo2vG+
# DATA hzUrxJzsu0LMRXbXLKpQ7Hj9wrQJ0RjVyzKKQYrjZNieba0WsXwqLz3hLOKWCKPZ7xhbPtY2mTL9l+N7DytBaoFOT5+jvDhqmF/Y
# DATA 4yWTkVn1ozgq+CRWILAItjmi9LJ1+frSaHda5CAy3Hrg8FjsoL8//er0D6ffnv389DGgP6e/P/s1Q31AD/o5M3y+oN9AF/rNKjxo
# DATA 5eHTb85+DdzQz0//dPbF6Zenv6Mff8UMoq9LHn366vTrMj3xGEF7fM+3dA+9Q9BCG2FCFDre8iW9gW50QKFn36L+EfTLeJ2YexNF
# DATA C1uWZEEQl6SjVbtTk+gI/GUt5ywL/6q+msE9YdHmHGWaeuOtDKE3h6GoGliS4Y4jZFnXqku4aZLQunK5PpoQbwgYTmfmxk/UhfVM
# DATA oUGcddPvxHPjCb5impBAjdleEF+RRfR52TlCu5TYldOE7noCXgcIvDxfdCNT8uLBj7GHduzJTvCK9/6UasDEgBCpEI+h9w5JD6wR
# DATA sIYHzLJQbXYJ8Xkkmz4SuA/HzGMUZx0bXwJrhEhsER60vUpuNmLWtLOnhQ7angQHDXIj/UVGes0JuuQA/3K4zm5qcL+WsX2nof1i
# DATA I/v1D+xSLVdzINvoenOt5TpAQVnKIKJFAaSrcZ7D44bNmnrzn47vwqSdDzkxTkQXIAgwMf/OfBMsgTFtRW0J5beMwwmlLjXpltSa
# DATA 4AUzNJ5RFzaZ74QNgn01x0F+5AOFNEiot8sG/ViW+/XCFoJhMTmGGBkCUBJJVhkk8lKAyiVrpJ8C8zMdCLoYL6KK6N2bI9kxezzi
# DATA gUet6r7QUE6oo8CeQbRB3mCQIO+0Q9TRgxw9yNGDrpEetNuYsiPU/Hyb94aN98vY7k9qujt2kGMHOXaQYwc5dpBjBzl2kGMHOXaQ
# DATA Ywc5dpBjBzl2kGMHOXaQYwc5dpBjBzl2kGMHOXaQYwc5dpBjBzl2kGMHOXaQYwc9M+ygqDqoDoJLsoP8dq3XqD5H7KDVdeed+EFH
# DATA Jsm8izDPmuk3ov6guok1c+e1XpzA/hewTyAJUWCfFos0sLyB7yvCUO72ZrV+zu0W54fC9ugej34r+x36W6V/O40f0PWR36nStaYX
# DATA +HW61iy3OuWgHgzrnfcDAIta7WGrPvZrjXK9MWyui0k92BRxBTC6dZSrQPXAR2ToDeOy71WPBdGzJRujQbfTXI9Iqq5UT4pzI6gO
# DATA m/Xq+0h1vdM4rlfH9Wq9XK/SpyKCqBO2us11QQcXpwFJndc0IGk+Fg2IktFr1fI0IL9Va9c7Ng0oqNbbjX6OBhS0G7VmmNGAuoN+
# DATA vd83NKBGrdVtRxkNaDDoDdq966YBKaNkveNDp7Vga6mRCBvXytutEI9uxrCT3VsE/5iJ0rpJkXajYa5bqlfqzP8JmP+zuh7VzEdK
# DATA GzdWNy22CyeEcjxMykeYGoNnUe1HRyVr7d3+7AWd2YPSd2rVRqvZZbfffmlzSJ0LBqWjnM6i3kWpRNrmhfdwxaSyVuQ2L46rpXDx
# DATA CZdT+mEcHfTD5P5m9lCWwyU76pttjoLZK3WIbSdHEnIkIUcSciQhRxJyJCFHEnIkIUcSciQhRxJyJKGXliSkSD8fW8e6svPc+XNc
# DATA RQyPcIPklDflkaYLYUcAmhHoPL1xhWE+b07HLIC+csibj7dhKUnUqkIcVJlO1PE1LUibPygmbVQmcvqkhTvj7M44547auKPO7qjz
# DATA JY86bxQfvJ4j0O/ErHXBZ2nZBVk8PauPQj9rchs3ocetBhdUHaqvSjIcqdzrjc+TaDbPmg4ru2JEmttrtbkbtkiz71fzMs2NLVLX
# DATA PPhB0kX1XnzhNbFljYqy3JMJXOuHXptyZ2pLSDd5uecj6vsUXojryWu3pkokcM0TTc4uGlu8W948ie6zVuS5jzX4RbYZMIZBw/LJ
# DATA +WdvSWp2EKp+W9dPVFkPVfb5Val+PwrTBUSjcbC2FyaZQPW9uUjyUU8ync7lBjnWDFmf8Ahiz/BHndCYVfF+xIPbKDqmSoMOEJ3q
# DATA WIXNzVjBaaaJER5KpmROVryPeAFATCN5gPUWlbAfDSdLFDQVRDzPyVcDppU7ti/nSL1kgTPeOHId4oA9NBzNeA79QLLYqM5y4ac0
# DATA O1uks0j0D1kxO5wsBhiIE8ylJEBwkfrxYIAriy7rqccYpykwxu6ss/WUCAElYb6zwPWLcs7XyVs789UyX529+lLYqxfVtn7Kkj28
# DATA rp0twG7Xtr5LoxEbjWxAsh2bZlIUzFFIt2hc37TYz3Ohd3Edstar9frKpa3XajpdVt46W/TX5phYFMr2iUAW5TqXiVqz+bMkk0aA
# DATA mrwURK+reG+IbhDNkkSsJgonMFE+gYiQyL2kGNwYMyoER65uMKPI6oq18DPZcFOyeciou09v0MSQi1WcH2ohFqPqZNzhL5fiSS5n
# DATA nDHkjKFCn+q8ec6bl+87N1pRT1nQkHnAABdPRyPR2S8Cu1U7CdNMwq/ivSOcbraS1snz5bT8Zsm0F/VB4xYpumny+SISX86T8Lnv
# DATA xgbqbGi8cxpBNRNwHM8FNS0jqcdaLhyDBTfyo3BxRKPmRzQMa1pgiQMQs0SWexTeAR1GOBjAKcaukszlacbpdycY7+fCr10oWkQ0
# DATA 7kZ9iKD1o25CI7JQkXkIZRFA7FDairKW0T+TZxQccEhVAX5Q1hRUpkGqrQsox8Ffk4izVIlPkw3QH0XdMKl478F+QjSpklLmhgoE
# DATA 1g/RwQCJ0B2J8NqQhfHWCRnyx9RSLRSXbArq9edU8PEAOm/jCGt/cW8rjHzIqtZceSZzeHDYi2yS/AmgHNPBwDuiIUsnUfZJeqMF
# DATA ZWovhGIj12Pg1cOTcCmOKR1PVYapdutw9vE4QMGomFO+pKLADf8Sq3AfKllDSGEmfLJAVVxTnXNgjTnqD/NGvC5FINrodVap5pFG
# DATA xhbIhDMfPBOqhuCUaVlkxkwp8THIJCz/FI/o55L2Q3ECMthOL0ySJSs33qU8C9lvpwISwrzA4zTH5zhkSb4skz6IYk6V+ImV+iVc
# DATA ckfTad9yt8tbp9TQaDQcSFvLF+HlYN9oy0tWfaQ+5vULw74Rt6uGfYtdHksDV/qF8QTg+Kh/DdDvN8C8V3KhauvINTC+PymokF7L
# DATA mxju/R6ahvQxNK7JtpxUiDlX+zY+BfSJoSRihWgWxol3H97icDV110kUfzGmOhZcZhom/SP41m28zP9UGJlvGeoCOsxX3unj038+
# DATA ++Ls16s8mX+i+35/+ltBvvBdTH4BFebb0z/Sxy+ZJfO45Bm+zOPTP5x+CVzNY/xU1k899ujrlzoouo1e+IuzXyq4DMXj7G88Zsz8
# DATA FmwaUGgcVOY5wDRONLNrxRc3i6ZAQKuRey4C02/q+Zr4PY542zYGOQUNY+1elhfOyF1m4KPo6aFwMelvpczc5VuyNzvGTG42Z3qG
# DATA m6bMrJbL9TFmOIHmru9DSJzyejQo3teH9rMBemG/7zwJl1eJlqE2kJKNnYiAOc00YI3xTAwF4eAy24vqyqkyphPqx2TG84k9MXXI
# DATA fMVTELmPH3hcL7yPeHuAuG2PsD9y3aZyYR9Co10rfaPMJtGcNc2x94PG8HSFIbOt5m22U1ba0NPix2yLvqPHuCH9iYZ0jZO51Ej+
# DATA cvhkb24Uv4ZBfKcxfMch/LpHcKmLxWRn2yafYou5DqRMMaEZWcZoTmQxp9yMQoWYgfuN5Qbg6ZpQkaayWotkGH6GDKtATxzHCeNi
# DATA UFgaK0MpD1NcxJFxQxTGaqgMrBeAyCxhbbFvV0I8km1mmCbQx+5IPG5HScTnASTb9VY35Vun0R9SCPz9XB7JIcZ/zpLEshnymJEo
# DATA cbAYB4txsJhrhMWcM2bshoQ/17K9UfP8UpzqJzLOHR/G8WEcH8bxYRwfxvFhHB/G8WEcH8bxYRwfxvFhHB/G8WEcH8bxYRwfxvFh
# DATA HB/G8WEcH8bxYRwfxvFhHB/G8WEcH8bxYZ4ZPkyzVe/Wq5fkwwwGg6A/eI74MMU1553oMHa21Kqe32gNa63acdCp/4C+53Ok22q1
# DATA 6v3V7GwEnt+uUoa2joN68wf0Pf8c1c12V3FZuCylrKTglsJhCXK6EvVOvozr9UJEulGnVQwwCGqXDbBf7QSt5kqA7eBqY1ir+1cb
# DATA w7pUnauLoV0oVJZXkIdWoVwwwA2lbBXKlcTQLpQriaFdKFcSQ7tQahL41bWUCwZ4fku5khjahXIlMbQL5UpimCuURv1qW8oFAzy/
# DATA pVxJDHOFchUxzBXKVcSwEVhtuZMvZb9WCFFdSFTuFwf/ZlQroLianXpYXwtLWwcdazRqFnRMwk8MEswyUnSoK/y0oPFkATTaHSuA
# DATA RufiAeSS0Gk+YRJ2C+AiPDOx0TTPTMw9i2cW1pv1WpTnmQ34fzbPjL52okGOZxa1+2G3n/HMWt1ms9E0PLN+s+eH7Yxn1u7Vw+Da
# DATA eWbK66E2NJiZkDjjyZZkB4XlvdCL1GZ+1uaVyjWL/vmQixyz70dkxMZhSWJS2IuyJjjbEcmLPPnQ1brv+dEw05f1u+T07TQ5Pop2
# DATA Wypq7LI4bYVaXHW2fSa6juTdzoFM5FdWD/2atUis7vWDvBdGV1feYzkM+9MTXojBilvV03XOytsOOyx4Vmxmcxv20+lJrMrt6mYG
# DATA mp2n53g0rNwq1EmeLAcOhOZAaA6E5kBoDoTmQGgOhOZAaA6E5kBoDoTmQGgvNwjtoardMRXcbYUyw2dKdImTpC7i6B4yQm4X1c3b
# DATA 1LFRndlD1YpvVw/j1/iJw/jVV/cf4iLfdhgP9k7iCVlXZIctZ/Pp6zDiPwIUY/xjDmf/oW5Bs9sMWmMQyF496NQ7zVbQad7iKO1/
# DATA j/+oKHRvwwb8Ec3ea4F0vP7+YX/6UN5RfMVed//wEctm7nV/Uv3szm161/6hSL7hwnc56Ff9w0cRGetKC86Ki/DfOMA9FY99ulup
# DATA j84WNOqpbu+RRA+V47b6+afTeLLHvRXlIPhwaAyvqh9lgXZvLyx1qTjCV7slsh4zS16ldhTf3mjNjmIUzCi2K+RtaR5UbvQmSRvN
# DATA HPFatvFlRoAD5Gj3M2wlmPT3RvH+oeRR/ndelaaJu+qK7/jV/fwNGIJVfN7EvRU5PU2V7ZFG1pmjn05ZxSmrrCqrmMPATl3Fqatc
# DATA UF1loyj2NaiufAQ5Lq0AMpqy3gdrdhnhlacr5HUTdDo2BeiqeIK86YATcw6WTj2U9Ujqe05NdoVI51tAuqaNo/O3wOjYfEHVxwfM
# DATA P1AUBRiduieD0emHVhhxTQnqgZhIm1lyPCa9De/6eXf6ogZMFuh5N7LC7scn0Yg60XPuDarq3gmZwIV7d0fXcfVGK+cSfW6pdX+p
# DATA GQ0yHqVkPUR9I7Vn5HXIyDKyOGK+F6V2mCS3m2wPi9h46XSRgOU7EJwK9LfFaoSGQ8anE68FGYkTJeNDSVx66tC9EYuhd66oxQxr
# DATA d2z9H0pTjQpmpAuFLTI7N62NuqoERjvR5l4ExZBsLHFGpzM6V43OzLpwVqezOtNz7cmnpvV3j1FDHEl2cQM5iupvjE4DJBvHvWRq
# DATA SeAt2EJV+nchta5JD3SLVe07MyhmLUoNhhpSwlJyvel4HCW9WI+BbLkmEVZasHFhZ+0/Ttnszj3xVnWX8JlF2GWCYdQAlIT9S4Mp
# DATA 9lKs0d9S591WTVTlnkVN5E/KOFU2h/4xM4DMFT74DHRaxOGo+MlygwgO6sivtT2NzxecIPU5b3lad5iO0n5qxbCD0xRtAawpuS/e
# DATA Zgdq4/wtNuA23dWbgrhBzeWYb34z+7r5Ga5EuPtDfNhiXcrArC08caHaJgkGiS3mXa6EsedDGrQ62pkhHahTMuwO9ljL6o7KSzsv
# DATA Cjgg3g1j2rk4g7k2JQu+PfiPL/7vpklFMdoqZ5UppqQqqYIk86UYY2Tf8cgEJo+2JHkQomlfGXZXn+eL3t1+H9J49LSwgHpobFT7
# DATA eaLI/GSwV/Agm38yOjIRRROTYZvSWyreG+EkowJO+jIplZ/eAREGL6lVaZA1lCB97ORS+VqoPZfI3vrm7M3VRcll2Mtiw1NC5uFI
# DATA 5/Nd5snQIDErSa7piTXnWohNAPN4HNlQttlowbNnml8uxKJnApLy6Ht34zHyakDWWjoErIpNb1zyA3ydTVM20Sve24Av4jX9OO0t
# DATA UhQQhySLkleRy6a9XTR/N+etark6V9HjU9c7xwedp29hb0/o1f79H2pgJfUpT7B4MAHP/AT4IKpbC8o7KguZ4qeeTwXagdNC1l96
# DATA Ec1BKt6H1GXT1PuuVGypviBAMSeJzyt6cG8cem/Yd+AMobhLeCatNnlVvB/Q14grMpX/lVXkS2fx9h4il82f0EBLkwwKItF5bMzZ
# DATA ATX8sug5ZSwwaAdS/UJlmkkeyopPKn2B3I1KCj9NqNDjmBDKgx9AuxQnA1PWLQ1NIOFEQ6lK8jL6DUsoEjfO9KNYJE/BIzuOp9RC
# DATA 1MOh9DzPRufRvFDn8V8WMa986sFbF4JkMNVfGuNQsbkCsg2kDSOZDiHbvXQUzyg/uXFw3wLQGU9vuqxvqj2CUFDFqC5KrNw1eUfR
# DATA XIqOsxALiel0HOHC0SLijgNPxxOZqFC/NL+S7uP6B783eVwCEyk2Vdt0i+LWmJ9MpUOWrEVvnApCU4SSozih0e0Eoeh6zDK2sVH4
# DATA pek6mn6iWj7ZgqzqjHdS14TTitRbH6vJHYWNJ8ZTLOTy3AE9BWMnpHuBzVrM3Ly5IsvGtrlirkhm3aEGphZ4tZCwjN9iKlrmKzW3
# DATA ITc8KZTKeaynF8Hlks22nMvFuVzWEBScl+XF97JsdKA8U0SF3FGB1ZFyZLMWvFE8xxFnVkJhJCYolmo0YRdM9iCfJ+GMfdoIhmdZ
# DATA q/w8fpJ18ENWJfnoy53XqCMttjd99D13vK4tZ/msc/lyIRxJd1jESawcSZf225uidsjblpOejopSecz8braYPZfHGjCH9Rx/4fSo
# DATA lZhhcOce2+SmigCCHE6WZtXqB9MT4JCXqu687vGFBbxTZFW97r1J90fUmcIYghGSWcKvYxIWj7nCTdITmT3MsdHO46Vj1t+PFdFV
# DATA s6kAow3JNgMfF9plZHh1pw+iFV5Uvra8EzMwkx2QlB2L3pwSKcX+Miw52ZzLKfO4bcrlPzKW8l+AnDz7jQci5envTr8+/XKVcFm4
# DATA 808Z8BL3l7yzn9O1x/Tfb0+/9s5+dfaL06/wBO59jNv/IAhMuv3b09+d/XfAKz368AXd9ke51XEsnwOTzUvZ75+oA4imr0eieXLO
# DATA PUHFk93yXrqQCatsyGdurTzIDRhjBg8m7BGYyDRqgAkrNzj4ybC0MOTN81solm+IDJigMhzCMm/CSaO/aYBloUiuj14JO+DY6u5V
# DATA xWMKuvxUfEJVQfPER6pKogpO4BG7UqAl75YYhin7a4D+UY5yZcE4qOWuJXjleMu7sEuPxFYx7OgSd5t9ONg0IMj0WWJovxUPBnEP
# DATA G/KxbVl23ESaAa5vnUQUBv2ciLt/hWi5Ux3cbJbkW9fT4lrulAgHuHRj/ROM9RpvefEh/iXx0NzQ8H7Vo/tOg/uFx/YbG9qlWuay
# DATA IcNcPrV2cx2Qy1waMSUP8wnDtlJJAIIdz+YyFM4SdD3g1A3DbswLf/NUlxo9cXSEBZb7VA1SmcdTPVbL3Jhuy8hsRuBRTBUSy19C
# DATA +Euh+JfsirhENhomIKYNFP8RdfU4w4Y1EIV21LHnba8rWElVk8o5Y0EWhDiWLJGCUJCHyACsfKblWZSU2aqjEliMuZc9tMwE3Igo
# DATA l8lg22g2OAamY2A6Bua1MDB3HmB2mslcwB6+OdP+Mpb9FRn2Do7p4JgOjungmA6O6eCYDo7p4JgOjungmA6O6eCYDo7p4JgOjung
# DATA mA6O6eCYDo7p4JgOjungmA6O6eCYDo7p4JgOjungmM8MHDNo1iJmbl0SjtmJOs8RHDO38rwTGdNCvfmNjLJYy1PFWoUMr8nvkuN5
# DATA ZFm93ay21mQ4sJvNYFivj8v1uue3h4I6s8BjRRpZBh6rrUDfqlZcC0i1lbhWm5vi2u02241wJa5BQHFtN68qrh0rrq321rgqmN3a
# DATA uNa7bf41H9eaX/UCqr9XE9da+0rqQKvXbob+Slzr1ausA/XWldSBfivsN1fra71zlXWg0bySOtBqtrut7kpcG+0nrwNWcBRavdka
# DATA NmvVY7/5g3YBj0sdaq9xOYgd9aUaYifdsgWxqzep22jvALHrDxp5iF09qverGcSu0Wo2Wg0Dseu1e1G3l0Hsap1GuxVcO8QOe6jK
# DATA srqhR9e6xa+zaHVttjmz+y/GpSs6XWvZUmtTnK4cMp9T2c2X2tzmS9VzwizQ1VUZ5WvW0wxMFNSUq9NYocPBp4YFJ/lPjX83XLh4
# DATA QnXKawsZTipDPU+nU7VmHWXvcsQ4WTFQi7hri8C49or+go2wOasEttimqzXG8eUcX87x5RxfzvHlHF/O8eUcX87x5RxfzvHlHF/O
# DATA 8eUMX47VGxVKjn2elOjvyVc+vEdfb+lfBTTHxuanr7ytjv/1zUlIHNZjkhkz2XpRPNrj0JmsJvqZaeVT+t/k7hy3SbDqBwVgU98Y
# DATA DqPD7dOE2+MTPGsCv1UMhYOxHk15RDC4M6eD6A7abz5o7w7Yv8AH7C+qfvjMHLzPHFvb1RBZ5I1Ps05ohCLLAgLLQ/q+TQvx6Z7T
# DATA f85OrJ6nvpM5Kq9DG7GgQnDFwohFHYdzVBHvKkAPiyFQrlIbSjkwIy304QLeGN7B4B0tAAXrRswGCy3Vb+ge0GQd47T3Dl2dQuRe
# DATA qx+KTBQjGpS6AtXbqRZwlhPlXNWVeAOyn8+U4xx6VyoEnkadix7MZFqhVKaLqodblZQKTQ7eaxt+warb96Y00g3VaXXZ/KrFtz8I
# DATA IbdoZPqT6CRMcKBeCYqehCM5mh+qCuqNkBDmJLADPQ4TEaaQyOfPQ89DFkn94WKOJJlD0EWN8tU46lw21IaJlARTbLiDwCYMD1/6
# DATA UWik1MOUVRqUsFbIeBo+rR7Pt0TvXVBvLhA59CImYpaQhq5IEMBMqfDDRAEMpqNU8RgNTYeDSe57J+iFOL44bb8lkh/Ka9Zk4kt0
# DATA Yt0OxdnIzkYu2siFWuVkqZws1WWs443W+LXJVX0/5jbARkKohJ60gg3l2H1Lu+qGNRFvAg4szh2G4MB6TCLkHFQqt+OB9WOmdzIX
# DATA MsJtvXoeIrhWFUN2B0qweJ2A7DUOJr7ELiG8/JwI6+dNhM2FLMKN9RGWOKoo+8UoVzfHmV1jdtVF1drjF98Sz9T+udmcpzDr71mc
# DATA g7Vxblw2ytphRje8v97ndk6MswBMpK1LVl6vjbYVa1V9dKQbuThvBCK/sYhHfWtEQ2/x/HKR35dhWEb3cMZHb3gBW8+lDDiZey8+
# DATA JaLUoST5Q3ooAo/rrjeITtilzY7jufGoQgdrjZD8UcJCdWb8n0THmnllJMB+pPp13RUCuBYCi479s2yQV7z/SpZCn+c91DNa3SyZ
# DATA /X3sDBLVNc3IFFe2dKTcWChF8mY2PTClo2mGcODi+aYp2wtshNujqzPCnRG+4qhesbacHe7s8G1m9bMjG6sGO90M2AeGtmCrwAO3
# DATA Q2OVaYXH2VCnJEpLmYopDzVG4BR6ndhbhVEHgc9EshPDq3Iios0NBIiSLmLBzMhhkE2aq5emJ2cv5YYNCfwuKoWeRdDo3Hf85F34
# DATA yRP2oeIJ8aZuvlPcyTKFwKct5GTtVrScf6DYPvsE5Sw3LoiR/HgzQlLnq0Ak7+Y893BpU5UBlDaJUEwFYGoSHVGOGf8s+2EFiUX/
# DATA GWDurNRnqUamfCPdNpnHNGGWFQieK1e8N8MkWUKUdTrJu8eTkJmNbLXOk6XyErMoK/ZAJhIx+MynE+0nV5MHu5Fmqz+6iWSrS2YP
# DATA pIzyW5Jv8lerKNIF3uzLDTME49TMRJ6IFZpV5QsW89ubi1k3ClXMxumfLcnIXgvuMXRBv4cuFkZOKEzWhCx2vcqRWsh60QIQpWhe
# DATA epHA09H0ZLQUSeiElY3RuWIsMks9VOa8gQ8d5ND0ik9UhNuTdmOFmOtlLliOH22BGWf9lW6xgh5REslJBBYrDTmTvhID55LUJLCs
# DATA nfbjkGaBYzZQB9F8SePpAnkcK+dVqFuywo2ZyTwvutDomvHRUrOEQ4PvA8xI2efGHjAsEMYCXHvitrktoTdWrpfug+/t3AdThZ3T
# DATA LULXjbwJs7fT+8uV/lezbaRYYdWI0DQbGcNoHKcz1r723uMeM2QvwShMjiArDWXGSao59SfTRPpXaSvSuQ5CIJLhFriSdrk+Vc9+
# DATA t/qDnbtVNXaRfQV5fSQ1VANVP9QEa9MkZd0b3eVUG4tih8LbwqfjII6DolR86/hoAlePTES1hQnHCkuDw+hMZgnr1VOvK8XM8biK
# DATA trdDwp6LrvWtC3WtWtYdhkk/CU/QQHh3wigeWAvVyrmm71DWQxRiWyhlDmTvxd6x7RnMaLiwtMnTW8wrHrv8zFq22h7QS8IZ8pyP
# DATA hOr9FNpD9mTlujWFlyrRmwV4P5GH9sX3KWYIzF5Eo33cS/MIzK/Ovjj98vSPp4/PfkWffw6eJbCVf6Q/PwfH8uwLfXEdFvPb0z/Q
# DATA /786/frsbxl3efbXDMX8oyAxOejf0ZVfMT/zayZneme/PPsbADTPfsl0TAr79A9nf0dB/JL+/obeSSHgpp/TD7+nn+mef6aXPD79
# DATA 5uzXDpP5XDhKsS0N3ZXqFlXN46DTA/FF8RDWpelBib8fYbM7vKg9IOsUqOU4ZM9VaKYIxucaevDC9YYV7+0HsxHMF+pMUViItTJo
# DATA MnXgrfzMN0c0fklLRPwcQdP2oeo+46YJmiuFcn0MTa6U5i5sLeQ1deUBXCFuUtWOp+b2e/zVg2jXYgSRsKsEaMapRAXeQ9nZGOHM
# DATA bwh+0DKaO3rmLmV3DeRMXiXl1fJ4jKkuQjMVQHVP84iPqPVQj/lYv/d+FKYLtXxLObYAFIrpCig56iuN7zllzpA3j0eRclkn7C8n
# DATA A6m/GK3iNHerkpstnWJbe1pEzd3S4ZCazi64DrtAszYvYw68FMupN2YKXL0lsJMhcCE74ObMAKmXhVywcZvPWpu6Dg5nIfmcaLip
# DATA mV1oIlOEb2qF4ixzjuHEGCkep32QhnOLl56N8l8G4NNvQ2aIL0fjK9P70bwHv/euOM5sxLcsBopcmg3/Y7ET+tiXB9UoKNRQfD0J
# DATA kU/W5OwBXvimuE37ZeXHRztPU95H5vEeLrFFtFORRiUkV/xRitbJGyXYbRWaZTSH3nToTYfevBb05k5jzU5ToIsYzTc5BbjMDOCq
# DATA JgAOvenQmw696dCbDr3p0JsOvenQmw696dCbDr3p0JsOvenQmw696dCbDr3p0JsOvenQmw696dCbDr3p0JsOvenQmw696dCbzwx6
# DATA s9ao95vBZdGbzUFr0H6O0JuFxeed4JsUekzDotcTmbEO52VvKXTDTpaxQV10qPiXoJnnF3b6g6i9mstgAga1oR80Pi+3vYbvBb7n
# DATA Vzv8p9Yot+se2cflTq3cKLc6ZT9oekGn3Ao8v0VfavnCaLbbjU4k78jHOagHWZzpfVmcm0EWZSGLWhWjUWtGqyjLVsfzG61huz0q
# DATA +1WKXuvzDkW2WSsH9EOzXfb9drlVbjTKfr1TqC1+1Iv8AvOw2wwHYbCOeVhfl5S6xL6nYtyyIIx1Kyn5Ot5v93rdNURGv+3Vgvbn
# DATA 7Wa5Timpdbwqpant+UH18zKVRa1OKfS9AloxjFr15tq4NdqtLG4UsJXNHatmVPO0SL/eqzcvQWrkpqdJjdKKLVIjxaXX2YXUmLsC
# DATA UmMQtaO+RWoMm/1WPyM1tvpBP7RIjX6j165dO6kRe9vL20waGnAtH5fYxuYhbcnYUEKkcuAXZsT19nc9/EumhsfmRhaEHm+tJUb5
# DATA lc3JHb3+gRW/tXMJDhGCwrbPv4q7eQ6iTdNDywDPuUJVuV8MrCjurwwKWciTBuUJ/VuTf3OrVfWGwUa2Gt9dS3gUY5HSLHO+bLnU
# DATA WsBaj3DciGo8tzJoe3J9LZBMCezi2zmcQtHwLLYwGXIcSMeBdBxIx4F0HEjHgXQcSMeBdBxIx4F0HEjHgXQcyEGIxn3bLwtPUTYd
# DATA A/5I1oxGPt7T591PIuXPZNzjnsJF4gKekKBQVd/BRr89n5GMvbGwH3OBqLmqFYpcOT8YEZGFeLI6Ti9H7b1ZHPUifRoRZ+TgP+yi
# DATA PPIcyOzkjTsd7k6H73w6vHhEyx0UdwfFt+tuPzMHyO/FD6QJlWh8miyx5B/LIUsbfGOOPFqiqWgyIznUiWfvr556xlFQ7nnV2ekB
# DATA QpGTmWk4ii4on21ULcX1yE2cbp6O4Rq1z3k75exdlLN5RwlXRXzYfB/6S9z2Y/q7RTObBsW54A8/lI/Pg162yYMLikS+sVkkUuWm
# DATA CES+gVOcAxzrxqCU6UFis4xHljtVFZwHx+l8cFlpyrOEgOcoHsgJ5umcKRApD01wQSEYbxBRPRrBIKIJy1QOHnNKNBHlSbQzL5sl
# DATA b+6YJW9rTVAak3WGvBGOoCvAWr0cXWpMfMGcuZYlHJYV9QbwLtPTyCleIOF5HZhzNDTjDzVBsv5iOZmPwCZXkTG6HVwwX368OV+k
# DATA RamasuizZZLVkUmY0JzUm9Cc1kM/w2BQSLdiQQIyAxn8BxYNV6loIoQyCBKkzBGhzzP098dLbdw8xTryn3esIx9OF6xh8dPFUZYf
# DATA Wm16ptWnp+MBNo0A00CdwAzTKzQIphkpjFGfTA0azHqUcaPhdIETbxXvY0wIWFuBlRLErjsahT8zQh1PqD6bdYUXzJ8Pt2jP6k5V
# DATA cojm195MX5Ic+jCZHqMOUJppdnMUGXQsb5KjShMuelDhuDvxFhMkV/cwEAhmICqwTCMo70MqmheXn2K7+WjHdsOVWim3WMhaVmQY
# DATA TxdQH19AqWIkxkPCZ2Th7wcVq9/XPQuUlmPpStkss4V4Q6ku1F8X8+NmpWxfFoWGzMx2k3A3Cd95Eu5m3C/4jHvjZPqZlmzjfSxm
# DATA R4tQWXlXy53XqEEXS1jvv0Ryzba6tmyltDaHyoVwxN+K8mcr+yKlwvSm2DkkL1tOejom6qTxnR+ubKvUk/xVdTnrMf7CqcmN76Mc
# DATA 2QvwCWa9sOJYn6onTeC1fyF7iI9O83DzjOrWPU9yTjsK23pmS5VU35zhYDZQbTHU/uMf/l6bEfzKYSBSdmJBevNoNOKpiwJNiKLX
# DATA 92F/pt6RWFnhnGkRfaiw0YxluBh3dXGFXjJczodjZc2ywcpzg6NYfhbLj8XIMG2GqJml+eXxnkeIdClp5BLlVhJlgnNGDVCvQAtm
# DATA KENXnITJiqZuvkAZamQMRyZWvYSyWlYwzmpzVtvOVttKfXNrJ27t5BIW20bj8DrFdxnQNFA6+izmjrzmhficBu/TF4TfZgjgnJ9n
# DATA r7WsLJ2Irci2ZT93LbemIUv9dPkd6n/57Ddf8fZ64/NA9/pR052ZC2aFQQ6IFJHxfh50byPjqxV/8/qL2lBgR1Yu7RJb87CJbnbF
# DATA xLdzldFVGy/o9/e1/u98Os9Vib3vnhdtE4iJdnblnGyuWvGubY22Ml/NgpnsSuVVLqnyEW/xME0htRBRqGF3XpMzwSrOanuy7VTL
# DATA Lkn/EwuqakZjtzJib0kQTwh/EtuKUVpZF2CrUv8oNftL0PiMcfu+OFONUjMjh0+G8SjK+okYarVz7NVJWPLWrHRQa44y8WaWB1Yr
# DATA nDBxZeOKbH0jU7dQBfROK6+vUH2mN9DawehSrb6HUrUY0/3YHpyFw3rSvXAC7eAZJSDGOcUwmfFCL3uOgSKHu/JkGIkBn3VcSBmE
# DATA prlf44UtMjoqnoLZIYVGaDpdzKjrUfrBeXHpW5zvL4v1bEG4eI7Ocwibw/UPzOD66uwXwrsCOevb039WaC7AucDi+nKVwPVPdNtj
# DATA ALoErXX6r1Y49IkBW3+gezRk65uzX5/+m6F0nX5JNz7md/3u7L8zoQsnHbzT355+dfqvVGnCkQNuPRf2Pxv31tYNoAKTKfCuY/QT
# DATA XN+MHcOk1hTy5NQlsXof9YwTUf0+Yd1wWbrQstslxQ09QmMfhl30UzJbFzVsrjMQO+9GmCFsg219QneZCDnUVs70z3qGm6ZtFUrl
# DATA +lhbQvs2/Cfekm291brzpykVt74xX8GuErEVCthKwxXUAqEkxuG1zimuK0drfRiS0YmfKdaNaqlarfKoQRlAXVTF+5AGEGP1MMGC
# DATA J13DcIa1YL3zfx52DxFJwVGnBkKB4ooe0ECAswVFhta51W2zmZJvPE8LnnVuAhw3yw3vVz28a2bWxUf1l8OZd4Mj+lUP6DuN5zsP
# DATA 5zcymkttzCXd9tE9S23oOhhZuYQz4idVzHY7mTTpDlO1aNbHolkXlnmIncQlSmgMpA81mpiSMIrBkpr09WsHYTyCv7IXglXEbKF8
# DATA sjDahiajxzTA6QXmeJLOkCS4SKmF7ErLykJmzYBU3kfxZ0oTb0UfUp2De4Uu8plyPm3O/o0JVvh4DrtgQtQsFAfstM/ILDELUnNW
# DATA nFJ0b0nG2wN4yuJ+qE6yR2IYRin2IcbpEOuYIbwaPeGuIF3xABsQe8NoHHq8850pXDMeixxKy6G0HErrGlFa545BO011djSfb24W
# DATA cJlJwBXMARw6y6GzHDrLobMcOsuhsxw6y6GzHDrLobMcOsuhsxw6y6GzHDrLobMcOsuhsxw6y6GzHDrLobMcOsuhsxw6y6GzHDrL
# DATA obOeGXRWUK9XG5dGZ9UHrUHrOUJn5VaddwJnccZyXDqccYJmqvo5OYqm385neK3T2Zzj1Vqnvgpy6gSMpFJBWXCpVrXd6XTXwaVq
# DATA EkgvTliCSr2sabGlahxPPjDXztOk+p1aq7nu+UZjp+c73U6zu+75dn2X59tRtxX6xUwYB/WaFwTNMlXsRoerdzCu+Y2yH/geXyvL
# DATA tbLv18p+vVVutTy/7dtB84bRAp6r3W/3O+tykHFhhZrf6nj1mk8VHq/2qsNOtRCcybuV4DqXQGBxE9IILGmNFgKr1mx2W8FlEFjV
# DATA qBOFFgIroIBaGQIr6Ff79QyBFbSbfrNz/QgsmgmV6fedJu1BQGNl3m+VG2lkxNMhenxAznCftA2njE+dYB1Aol0r6wLxFqOHBZeJ
# DATA NQas3B0WzH5jireVKZ49oEft4jxw3ZxPewnb7CWU1UH4CdcstjXzicgvBMgc0bMnPsqQy54ww+CaFbsihmutx0dX1LyHYRO0yziP
# DATA VXTgN7amX/z9nHzKv6iJ5LBfMbf1ZPPzZpw+5zUbpnCbsV6mgu+E49pWeTdP6wuVeV2dXIzOnVxyFBzny3G+HOfLcb4c58txvhzn
# DATA y3G+HOfLcb4c58txvl4yzhfqgjohH/UPberXHEumnBFI3W2p69NF0otQQbhWHcYDNjJVw7zTqMLgmQ8BK3g7SaaI41vK8kLzIpOH
# DATA +ujkSPpk89rbBWPamhOwCVvC5KIk9C9sa+Ry2BfmmAmEvlNX8ekrbNeIee69kx39Jzt6ma7pC/YPH7GN/jCLDbZaDuIJZYeimrGM
# DATA qNJ9OLaCfxOdDzVXuFRLOMc4DuUMFZc63trFHmWaX/KLrPgpQV3qanAS6oOpsU+9E5xZVNYn/cYRpGrNuY9TO2X9I/3y+ja7g8uQ
# DATA yidL1+0sZfsPc5ERMSoTBy3SqN6E04CIh1j9h4+MMf/pKybwCuJGbzUXXqW+ChQ2ukatPTsGeUtu1LnBZ4+K6VXJNZVta3vhdK4r
# DATA vN2CockcXk8Bsb0sebYnNnRvnoxoyvdXfyVfsRmQvu7/xV/Id3qU8vTTV95mxMMr+w83WN7K6KauMJ3fY4t9TwrVSdw7NYVLqSk4
# DATA FYUXW0Xhour2T1VdwThgJUUi1mcpuc9DVLc7H2gZbk4pH2RdQNoy3pyQt/TZ/Ux5QGKJh7Y9eI/bLW/zwqLQxqdy2SHGgtX2sqdu
# DATA IaZah5CPxm4UuDckJiWFQK16u7j9Myc28Rwcrub/XjE5IS+KcdXchKLWyFpqwkVVsj5JYmW6xRNmNZLtBmPGqGQZHRBWLkthAZ9A
# DATA yGy8EA2HJfupS0ZAXyqjqjxcUTBKpqJob2l6QOMgZIt+OpgzXCmJ2I3OBC4F3GJD3+OFQdYbn0QP2MerlDXO5Ri9GOfkTQjOuHPG
# DATA 3U7GXUEpx2lmOc2sC1h1G03H69LSelcEm6hiq7m8ciJwNc/IPjet2HgTIvfKs6AzVyf9Nb0TQyuO69ugmi6eMlxmZ1lOYJ0ycjRi
# DATA jzYDELBWzKPbX8DFdIg+TT4dqAvKopZvJfnDbnF120/8UlCqfUaDoo7RBkl55VSjd73Ln7jK5hHE5hbTt2YPrRCAA0Y2nEw93kqy
# DATA BTxcF8Mb3MPCnSug4I1i8saHlVWd51dHHlMekZdSNtI6ibOFETibSaspKQmz/xweh/eki1VqZiCsaDcomonKB9Z7O5nktdBENSsE
# DATA pMV2ySl9LBowIXomiKTRUjlCTXOHwpUIcNHTJzjdxUMna05Z7r+KZ4oLIyLZyIvefKEoTKN4jIu80QiCVRCJY9oFtLtSHZVCRcim
# DATA IraZnE0tpLTyrlPMLfUKv3EdqjmfqTnny86/GBZqNsw4E9WZqDuZqLYt4gxUZ6BuNTyfttjrB7lGMsFAN4/HGZTpniyTsgBqyaIA
# DATA Suq8t7UMIgQWcXyHs4t+R1PpT3mshi4nq4WGRxQvbDmbLI0e5I4KrhxdExshQVEtgKCjGATUWKndR6xvic5jjbdOnTheY6nKHgVU
# DATA MP6k6EDKktE/ZsaVucLSE0DORxyOip3suTHd0mZWkdn4wNAf+Zy3K607TJdoP7ViMmLnAEZHdIxyX7zNwkSL1L7kzXdZOraCcTRf
# DATA t4QcpfERp/0t/rTFds2zwWUngW2wKJr5JrMxV8bYXS2N9RIAdp0bFwSwP3y0mcAuGSsEdkziIs1IV077pSaxf4wto5TyZJHKdi+u
# DATA gRPWTlVCupgDgcypV6BjbMIIsYHC6y7I0FWKqXGv4r0Vs8DqgoV2vXGc8uxR9rpguxJTRHkTiFzj1sorw0JiAIKIXpcoPtsTo+0L
# DATA NeiCGfwff/uHzTmcq42S0SzpmkQi/Au/atyL5wZ5z79k9CXWviWjWrRUpzN96n5OtS1hHV8cXp3HYp/fHfChcJobjLvx0QLcR+X6
# DATA LenuTlBRQn8MydhnCd+4z7/JhP0qcvSSdXWc7lZXPwjHUhUgZZ1lndQWTHGgYCv7fEXVFjrVo2gOJJbsbjJPe4zxQO/FoI8l0LJC
# DATA 65pAGRANgqw/ig71nlQUaoOCaSBPv/r9lwtVPmGdcewpFZ8vokWk8+89zOAwaaMJdKbEfBLG7MzhC+q4eQQA9FvSIHlNQipOmlVU
# DATA DhhZP8DRAs5PysAJXEgc0FyeAqY3AkWRhkoU2pVUPdO1XzAj391S99QgIXlYXKH05kl4TOPmCaVBZ+ZH6ijBUAlkh1ItE7Jhon6q
# DATA jALq5SZzBschLNglMj+hhjwxPYPqVcfUa6Q8l4wh8Wgtq2ZwuXms5Nwjmv9qFW7Yfk81Xz/eNV8/ZgKftVyF841Z61bLYUl0hP3g
# DATA ckCEEpKqIQOjTaZebyTPU/ZVZJZhNBhwDtv9QNhNWbyaZmjs3pF7VHVGbypWX4zO9qeym7WQoXkjQfYs2kaCuSLZQ3at3l2oJ3bs
# DATA bFG7/qgj6g2n0M8K4S+lktQF8VIsvNkYPSqJyCbo/ePpt2d/ffrV6b+dfnP2G3Dvzn4OJB7999vT3579WtB4vzv98uyL08f4e/rN
# DATA 6eOz36wS9exwmJX3c6bx4dlvz36Fp06/povM2xP0Hv39o0e3fHX2t/Tcn85+AZweYtBNopOyQe99ffZL+vsb/MzEvT86tN7z4K2R
# DATA mmbz5mXKeT9GK53ItmAQG35kfDOifA9zjCyGPpR+2FKQ9Q38fl9vJ0miXjxTNle6QH/ErX08ZbH+rSS9NyVeVgNyMD3bS4PcuWmO
# DATA 3mqZXB9KT6pOtpL4kVQlkTwp3oyeyFpzjE6uhZbNO6pn6tAFZYVMGPG2cTRZOJ7eDmV25Ug9Meu5L+euB15m8Zt1yYDQvZvY89yN
# DATA fZx1S1RdpycK6qMJ56yzJuhfPnSAQovHY5zRAUyICtvAiC9U/7ZggIuN6mkh9s5PhGPsuXH+Ccd5jdS71PD+kizA3MjQfg0j+04D
# DATA +0XG9ZsZ1qVKFnPAQus9zaZzHSS9YlL1ooi4VEOWmyyMiKk9JCL+K2NiSaBYsjgra6yiZHEczaczfiZK+UD7lMyl+XDaT3fB5H2E
# DATA PJRlrGKMKHvhIeCNu5T8cYwNJlOyyrBnSwb6rLrQO8N0kQAMFrLAKGUy+/NL2m2fRGg/nKIll4zo4AgJEI4VJtXpypCGI8F99eCs
# DATA 1jwzR8NzNDxHw7tGGt4uo8dOc5Vdjd0btdsvY7ZfhdXuqHiOiueoeI6K56h4jornqHiOiueoeI6K56h4jornqHiOiueoeI6K56h4
# DATA jornqHiOiueoeI6K56h4jornqHiOiueoeI6K98xQ8RrNoFtrXZaKNxh0ov5zRMUrrjzvBMbLUd9qHYsaV6vWDPXNb7Xy3LhBr91R
# DATA eUMRjGlkNUHUsiDq9WpWNoHQ9uTwVNDJhdeqB71ab6WggobvBUEwDFrVY79e/7zc9Dp+2a81vE5Af6rlNr6UO8GakltF8zUCCq1R
# DATA Hdabn7daXssv16ke+PVzqHMmsBVMXNBamwFti9xHkbcqZ62RZUAt997v1HtBs1ZdiXKtWfX8hv95mdJap9pSbvnjRp3i/nk56Ogr
# DATA l06AH1wCdMetQoPupIFZoLtWvVar13cA3fUHzTzoLux3evUMdNdqNjrNhgHd9Vu9atcC3bX8ml9v3QDoDk2qvN3e8Hh4sW4t8uG+
# DATA H1EvEIclCbiwmLeCiqvxglm2XJYPWtktK04qnUMrjsiCv98Oa50H/kKDqse+tyobTuoZtQS2NunGrboaSWOW5xFyKmxB163fKlAk
# DATA 2q1i1tbmjBn49OpXdRsNbodacF2miEO7ObSbQ7s5tJtDuzm0m0O7ObSbQ7s5tJtDuzm020uGdrNhbpJsPrB1W0BqfZxye2X/e/KN
# DATA lxwZy6WQZ9N5OJL70aJefT+cDys8k9zji/uvUg7gOCq9RznRZtCYWcz49r3cO27JN/ox5V5kPn0H2/H2fDuUT+QwmRVI8Z2FYPjZ
# DATA lSNnmiAmU0BzpMMdonaHqNcdoi4c83HHqd1x6osep94ifHtdx6ylFbAdDL12WWU1x6yfopDHTVAX+up4tqoZ+OrtHe0rSVvd7Cbs
# DATA wMgE4NVTWd+kvmfMgjyLYRyzAF1DYRvY9y+LTthiwWtRFX+z8K2Mp5BiNsMaigGHqiX/z4muft7E11wwEfab6yLctiIc7B5fHlRB
# DATA aeN4cDTpyjmRVA9lur3qe44DsRJD34ph245gPnobeQ9vqhYVGdGg5xf38CZbeTyMMcALkxN9IPndAVQ20YfwMfyUBzq0vZTMklmJ
# DATA fZrUSkfw+o+WHpQ0Ucli8PLEKBJvvdC5pNbxuXFqhirEPgVBAcLMGeoAe1MYPSokfRyc+RNck6N0jnV3nlKxBNOYLWJLBACnwVmB
# DATA kZdR+zhJ5snazaEtBgCTDb1fOh1HuiN6j2Yvx5ghDRmAwe27h93BKkGIdtbXnA9oeHEOFjtIrLNkt1uyzm59we3Wi0Jhn7o8EC+Y
# DATA WwvBq0bfKCcJyNSflEW3Ff+gy8dIYYpsZag+dVWh50SB4zqwqSsKSFdNTl2jJrUenrqbEmKh/iGrbZoCi0i/kSCtalhn1fZMQZr3
# DATA 9OiJ0CIVOJXmp7ItFmGe1V/mJF1CDxslFmNln6GC0Yc0UoYSApOalDdQFDr5Hb7BGCVFCW6O80cs9ipRjiiLdYzfNRO1mOeAFFXR
# DATA M5rHSYmV2Tk2WpU9Z6FpxXsbH8AGKYIiKwBHMLZE+0MszG2P9T1AV1SseZtS1NcRf1tLXPVpdovYUBI490o85St5S2yWFVUn9Bjz
# DATA 6VEEFauKZxnVU1YWHXsMKlDUl03R1S9cjfFLJGBj90nO0nSW5jpLMzdOOY+p85ieZ6A+fWFKiUGqlBWT6XTMKnXcIDJ5ytFImspa
# DATA kcSKquclcVaUZDCC7hyaEdanmQrGnhVPVu9Uu+JlxItRwN5hK0GpO0qbVMuNHCZ6vhljN+ECDkfYwCAC2Q4KtgsUTCwu27TadKfx
# DATA czPdRX/ZfL9W6eRcVZ83361lPPPmx7OPEcvy74IcF//Ab25GuejCEJTLDycRdSYzdi2WcWRRW4ZY3/Ab3pG9khHUq3RBuRE/iRSB
# DATA jKYg2Co3WpbIbsfe3y7ViwG+zjFeImTsIUmx5iGnOlLuIWBsnYTpULRUtYVOl0aj9Co4ODeSfx+fTDn/+jROzfK5V6vmc6/etnLv
# DATA Hi/UINnc16pMgmIpgM5zlqMUaUy5S/zCowj4ImzW9dQhXBEqvYLcyrXBi2dYY3OGWQ1a8uz71KdS7N5JeCo7kwlMlm9BodbVWg0r
# DATA 3+YwpXiZjA2neLKYY8iBaOkoP7HiEYNhPVTzaHalKHhmEnaMHY2jZyDvmhfIuzdRBRKRlcjWB3PZV6h2taBayL4ST6XZRD2Sokhp
# DATA nipKqSD2SWvEfvR+Ep5gK69eGmC92Wxp4EnyzO7DL5hl72/Or2w0UAi/6f1QW9c6k95hToVwI4DuE3rhMdkcxkwnC/c+NbyRQjv1
# DATA WXV4PO0zyc8bYh3Y+0iEgplphStm+cSsyqQ00FOusyYvWvRVZJs9mF24pgWbMy4bGCXjjGMgb6DpPLyHq8rrMvH8NtWwvs6r0Ks1
# DATA ec8QVVRsC2QXAk2XlCNGbDfGyHNdm3pHi1jxvZgbq7w3bDbylvNnFeH1ojgkMozXIJ5DYtbmeP2/p4/PfnH6zelXYGw99k5/f/q7
# DATA 08en/3L6FaO3vloFdv1P+um3p9+CsXX233CLJ0iu0z+d/oF++vrs52e/LiEcCpPC+oZ++zfv7Ff4qUx3PKbff8Fvenz6Db35q7Mv
# DATA GA8GZJcigP2Cvv4bBUg/OWbX8+BSyaB+6DLHNg9I+pA0hg+UmqTGBSaL3pzV76VDoQyL5gJfPMb0Lx6LC1LaLVyoA5w+BwcACiX8
# DATA FDiMvBGVt3v2lEb+NBxtxXi9jZXxfrg0MXUcL9vXojqImwZ5rSmV6yN5qVqYLRndU9VyFFM8k2XxfqmN+uZ3c5X0KmFecBmqmIgW
# DATA vuzM///Ze9cmN44z33Ne61OU7XB0twmAKNxBqqlDUdcZXXhIytpZScsoAIVGiQAKQgHdbMuKkKyZMzMxjuON3YnYiImzO7FxXuyb
# DATA fcGxrWNZtuQX+wXQX2E+yT7/58nMysKt0Vc2yZRNEihUZeU9n3wy8/8Ldbwc0Guzojt3ptf9MAUdpCyIMSCpussyVA4uOS9Bb4O9
# DATA QCIjzFAFc4oYnp9DfC14b0UdPTum3k2m1+KcUildIHsdXxlX2zOLrexpob2OT4VDezlz4PzNAU37Op0V8EKstlyWBXARBsBG4/8J
# DATA h//LGf2lYi7kggX9umKN6iI4YAvJB9QUa0MJc97XpyzHNRCqV5yE+XS+PVFbI3gLBIuERMHYvEkHxSmXBScUp3IdbEQGe8C+XviD
# DATA sAEngestHAf9nLLkaECLOlMUX9jhYoSxNqYawmvInRTzxBHWpoDZMQLzgAIVlwecU9TG4ZqJhnnKYgaxe2RdTKJhqB1VvHyG0LEM
# DATA DbMlJzYLvVjsEAOCcpQwRwlzlLCLo4RtOORsNAfa1HS+3GnAaWYB5zEJcKQwRwpzpDBHCnOkMEcKc6QwRwpzpDBHCnOkMEcKc6Qw
# DATA RwpzpDBHCnOkMEcKc6QwRwpzpDBHCnOkMEcKc6QwRwpzpDBHCrsypLBKq9zhn09FCqt3q93WM0QKW1h63ggVZueLX/XKfqNXrTXn
# DATA aFM16h0b4TLaVLkhOcRlJGVQYUVKIWX5fkapZ77sSr5deLVM/pt3ZkKvNv0LDL1ZSwOvNDOBS6rSwP1yzYaAZQJvdhutVnc+8Fq1
# DATA ee6hZ0BvFWGxCaTMr6Wgt2ojE0BYDYJGeaFZ0OOe7zf2K9V+qeH59WMIZKvrRP0UADJubBpAJu02AyCrBs3aBgCyzBUAyKqddreY
# DATA Ashq7WrYKBoAWbvbLnVCC0BWrbSbzQsHkOkGuhY+VfCrmkKWud+MjnqBoLoJbSwbhOaNpf24zqkFR6b1aAuLMkue2XRZoFBTFkjJ
# DATA djyUCkvWhH02iDJvzngUxDLAczx/Md4kv0p2AkyqJR7JkvFISqbML7MsWeirLrygdFPPtaj39lO7ZC76DbbnlnHRms1mloaGVebV
# DATA lLJMueXmymKNtZO9cc73YNyHDkPmMGQOQ+YwZA5D5jBkDkPmMGQOQ+YwZA5D5jBkLxiGDHWBQun0w1zIy0Sd3WKOne78aURmd5js
# DATA fvRJDg7V/XCXLdgcOtq7+GkXVfKmqdB8ugzW0Xh75/Oouy0P7Xyug6YWChMkGLbDwpAs1J28etVNO/ibrOqsD25sS/R2bqIr+Hjr
# DATA QXqMrSM4sS+sOQ72Eer3Syni2Mea9yL99BQllZU8aGI83la9FfSJJf2UgGHn2u5I7d5PfgbD7ialD4G/TL/tfM5P745u8pkMihP9
# DATA +CO+RvFYmppMgk3W3zQZflNqHSb03OjTGkZ5/obSd6a8V0g4ffLHKD97D3BIKnv+ckzRZ4IH5UcUS/aJLX/zi9WvY9JbO4z629uU
# DATA 1DzSvHOdTVtA3lSWUEwoyaZeUEPi1BfYjbvzeVphrMsSd/s+yjibi5fWIBVL5KrkkBoLdj5PMwxFh+KMKBujlxU5jyXdkM7o2jV9
# DATA c2E0JdPkcxXzG3InTtnRfTmOCE2sP8Spu//48l/UmUZg86Jr/g51MRSJheDz/s6asHE80g77Ho5L8vLHYuhfpHXhC1VHeDKp2+Ri
# DATA VVYP3MzU/ptSz3Yxg9VVz7ohV6oWsy1qPB2KlLAQ+rg6cCujC6+sM3DTNq+eGuMM6XFPcfna3YVV89McmOtn1jWJe1BZTduDShSi
# DATA opNk5oBLosVnUKI+zYdMn6proHlMxoqdTKQp2INoSNPFZYFiJY0eCucyyTFjnM7EKXUmnL7E868vcVKSzFXQneCVlYy/fj1O5l0c
# DATA ggeRA+Kr+uB0sIdXTeJBPKaZ2VqmzFUUrXh2jnBfBGlmUWPjvFEzy0RMTsma8TJLRFKleYXtll/U0sCC2TRyYvQydQsEPKWepCIf
# DATA ttD7I7LKcuJ6Ei17RN5Y3rKaF48wiwRcT1gPvel4wlJfkXrviEb+oegnxErqw4jYrxH6OE559Dk6op9pOM6EcibUhibUXP/qRLuc
# DATA aJc1/K40vq6CmNer0whMraxslZHyelN0oeymhJFnFMZoaAe9ODNCCUJAD2AF7zZEbFB0rKkTyFxYwcfCR9Qcg37UheINRLfhfBAJ
# DATA qWEYdjRm7KT8FBNRBXxQctqQVs8tUdJy8JRN4CmDWIqO9e7V53VAlDG70UQCXz6vvhu7fYSbfYc/rb5TmzuKL8SfnwV0ip17J1TJ
# DATA b8BwXK2Tn5ZFhmXBXj0tjs+zonRkw/g1jqd7vbQxfMqwd5bw0Lik6ZCMR9aiSjdMoz3vxxFrW7XZPPT0CXpYjVMWmxuxfC+MTYrD
# DATA Xjg5D8rAGfKverL8ey1MHnnsbLfQAtDGVXAnk16WjBNXeMI8Q9t0OAj6jyivtHwgh4fbpn1guhnV6IVDLgMWb8MpCK8zHWtxXRqk
# DATA zodpkTbDk8IZSuvzLW3Vkm+v0hgv+/6YqTONTO1TthXVuTBcKWSI1aMhWBaSlyxNJ4sJiaJ3hcmk4P0NAzHCdm8YfTYNjYIiVVKa
# DATA 0IGVMOlh2tELuCYiXyeq4p5Dbqbd1Enz8pg6qHs9yckPqe6wCqKWajYYUpNJlEauQmyhKtSoQcKThdt+BCnIOVNW5V7AsosK+dcP
# DATA 1SSTs11pyBlR7252GH5aLbh2shb8atBnO0JNFUKbRQPjgDMkmY4wAaMEBuPWoZobtEVnUXY6FzxeqUHushz5WLHdKNe6YQgRRUy1
# DATA yKIIk1HYjpgIK+qX40PWMzST8GF4cB45aI99J62AxfVZmA6lCraCyjU2FzUFl6ZdA+7a0NkrUo+ZhrUDUHkoow7IwIapjh0UXo8s
# DATA QtQvZBmrgLLwIVVq6EDuY6uY2mNzZaEqz5FrIw3C+TWcX2NDv0a2pjm3hnNrnHJNaKUL5MI0ylWVzdBfYYpTNTfejafOyljn3WAm
# DATA 40qOPW/05mUO7P5WJxf1NTPp5V0N9shpruhZL+dSej4SO0PoW9ztimkQdMQuyDgkeFcL/cw2kul1ttX2lB3lF9EtfMgb+vEKiZR6
# DATA 2vSM+ruZ55fl+CaGgTEZ92S88Jk7XBwEj+WOopyTC0d8NG+174Q3yXBKrDLdOKrqaRNV/d1EtXRsVP3GxlGVbT+ILH86Lm769jR2
# DATA 5oqJX2VZ9HwreqU1sVOrgsafJecCePoH3t513qc4IBNbbmTzYzy49bJIK6RZiGMhdh1ML2Xq3IgG94kcx70uQaQV2fhmrPZhLq1w
# DATA 4IhJRJPBjmVqZxT+/5Zs07aeoNLEvItR0oB0ZMpwENDwDtjOiB4lAw0zMEUFSmexGkip6IRqsiWUVLP310JaYkiO+3mGWfKOLXpL
# DATA BzzMWGii8KLkvE70i19EGFLYvTKcJhDkTw7J9o0HSepFtWPWC/ujYxaO50o1XTy2/arpMrDkv+zZosfv4kNa4qcKTLZySaMMJ1b1
# DATA ERuWS+zFsMot1uF0TDYxmXQ27fC/MbzwG9AGswzCo1/j70Xa4b/OnjCP8E+zH2a/847+7ujr2fez747+Cz35A31S3EJmHIJYKIFz
# DATA yB4DEZ8Ao3j0Jd3w26N/ooe+w20/zH5P4egnfzf7AbjEbxmDSEE65uGzMMMw1SudWHCFB/EEOUrP5JS/kjscjcRg4SRDd5YIk0V0
# DATA l0pRaAQwrAzBg3pSbfSMorBNs/F1cMN7ehsDDQCMVnNoQ2syoQvssuGGC6VycWhDVUf0beBsaOIO/7JwP7avWB3u/bir9rScO9qQ
# DATA I5ABG0YJV3aHNdys2M4da/j641EfvUygnSGDuDPtByCvxxPW7Cl4H6Lv574r3efFi1/YGE/Pmv1PFIfpgHvKRLZBwYUSTwK9lhUM
# DATA BR2zADQ8vgqutlrmW9bTwhkenwaHM3Qj/RlGes0tPM0A/2J4Ci9tcD//sX2jof2EI/vlDOxSLefywGIWPq2WcxFwwrlUYgUAJCDF
# DATA +YvaVmL1Ocf5BAXi0lRQOdDW9CbqBMXDm69lW7GW6IaVNGSv6Hy+bUgkNF7WNHbJJG7ziiOPxxoVx/w4riUdmmsPExP9cDqOvWDA
# DATA +Dce8kMyG6J2hKXxjE2QsQDCxzhYjMA7IbxRake1Wisk64GK890wSBAhtu3aE7hixEhkr45Q6mRtXRV1a3oo9cvRCh2t0NEKL4pW
# DATA uOFQs9HUZlPL+DJt/NOY+Odh4TtWoWMVOlahYxU6VqFjFTpWoWMVOlahYxU6VqFjFTpWoWMVOlahYxU6VqFjFTpWoWMVOlahYxU6
# DATA VqFjFTpWoWMVOlahYxVeGVZh1a9Uqu1TsgrDTtcP688Qq3Bu4fnEpMKq75X94n6+2fzMr+fLda9epb975Wrps0rTK3m1kleu7zeb
# DATA mVxq+61yuzuPsaOwaksxdpUFsqGc9BOAXzML8KuW/TmCX6WRlrUcW0sJfmEjDNqL4ESLD9ioZoIvlZvZ4JvllaGbZGZCrxSra0Kv
# DATA nip0u0Qavlep1PcrzQF1rflKc7/S3Din/UUYYd33qn69V6tW50JpV9utVnspivLk2EFpNxo7KE3Qwg7WOtVGvXMsdjDotrq1DHaw
# DATA Q393ShZ2sFOr1qsGO9hqtyutioUdLFUrjfKFYwfNNjUI/+9tNF9fw+0T+9ZbsIu0OT73NjNQqqnXmyF1N1GQk/gtBRhW1UpcaYHW
# DATA h4XFhRfMud1to1EXSHbeTeae58MO8Gryxw6TrdONc6iqTSdkihi52aBuBfOGioUNzEbW3lygR3S17FVc5u2VxZRs0krwffJf6o89
# DATA 415PHJzL1tx8nqwxW9Ymme0JBxx0wEEHHHTAQQccdMBBBxx0wEEHHHTAQQccdMDBFww4aPPdJNnixRBSGh8VR/R3ftYoXisVczSz
# DATA VD8dcBHuyJRNY75el0MyfNANjewa/wouXXuAgEPv//s/vGYR3zphOCp8TP8NQVujcG/tFl/5eOtD1lLnc3S8UINA6EcJosBTHoqw
# DATA hGUO3yAuXusQ9zIdL2glCHHHPIVP/K637aNskjovTCbwI4c3vP/41f+LyCykfbtcKl6Tqyzuia4BQWqUmUOIubPdx53tdme6n/cz
# DATA 3SclhV2Fs95zLrb1mLB30DTMEwXvXVR7W9tlKRzsqZ4Of3aORl4EBWz+MPt5M8AWJQFOSwDL+mv1Wf13mNolFUFe0w2Nrs1rcD0G
# DATA XiemH5IDPqN9F05IVC2WAuoF0bjg3Y8m7H7Sgu9SAUW4fDqS48mqcDPH94NUymgE0ca4y2eRU9GcOYWbhXJ+FMJUDozcDmyiy1e6
# DATA eUqnYK0W5IwhZwzNG0MLPaoTvXGiN8eZUVdDDOeu1FcmWnRig7/4NG4ZRZx7RruBmmG0N1TkL6WhpvCRYxoW2hC36OJmUZJIAuBX
# DATA 4R7VeBzekM/yHaJDAzdk39ZuWaKZsjH46wFUZ+AfS5VsbB4M+y5EtcPhvjbDfVFSoE+ikj7hVrMa9sVuR5GF5o+r7+XtudyzPOBP
# DATA zwK8y8qLE3JX7q/hJ+lcFeLKHbQKKl2xrQS48uAgFrGmeArBmAByLAJZGaClaIlE1PCAvVAiyyTmIY1r+/Ai/wLyLONBVr1IVIrI
# DATA 9ovT8S6AIAzVjkA06rtsKOszp9Jo1OxgubDzogC0WXgTmyRNoMkxLeWAsQELypwx9IAlCH02/tWpS+7exiV3Tw6Yi5Wui+4d2CLo
# DATA CANmA1Bx7Cn174RJX+GI1XEUSyiLDkPxsaSPqH1TEcgk9bbmM8JjqPZFcW/aDycKLDBWcUlG8eTsRZZJ2eWVWdqbnLDM3l9HK1P9
# DATA kpTZ+xAgQj62YoqQDYhiaSK9jqIFzfaEkUW5S504LsZdskYMT6sbHojmlB7cJiIJjztlcYdL+oDpb8xcMY2OS781TQ7PXlrZND0D
# DATA xfXexsX1XgBwOy9mUF+f8qiSnmjpm8ZAvd4e/OGPwkOx9lsBFLS8XjyQhoXJwZBDY426oUcFNQYtDKgc8KrYAd+NHgs+jqEJaWHO
# DATA C7+dvdCyKbu0QktH4ROW2YPVZabHc9UrinIgrqXlJf4I7MPHMEBNKBFWYF8cMSyP3FbjBHvjvNtcvl3Gd1EnBBEyjHtieeLYlDea
# DATA 8uE5Fk8YAu1yDv1eGverXyKlTUvkvVAp12H4mKifFOFSzgeFeoCR5iTWhgj1xR4f70ILOBRBQgEDqlbD/RvPrBEAzG4eyqJEGyko
# DATA XdG/O4c2s5iQUxXT5RLmzoQxeRH8bFYQztHmHG3zjja7Sjkfm/OxnXKxcaVP7oIEp2VKLjM9jICo3LAxjYvtKUINLog8l/Fk6b0n
# DATA sPd5kzWWnxq8b4Znwur3Y0BnaSimu7IupdS441BntQ05bAfaW2bAXTwvULv2ttuDYwF3EkAKuFPfLcDdUmycL5c1OK64MeROdvPA
# DATA XYgPwhgTCjJUijmv5hyI6oHUe6hDWPDZ1YuM/cK2du8AC5m8v6heXO3l831+5EH4GD1Rx3qKflnzWIUfe4vuPrSfqRTXuAlXIuq0
# DATA aYrdtGSpTZ5dSJ3tujvoUSjep2R5DsPDgi35rHSdpROAQ+gg9nxuacFYweL0hrURTZOU6Y5VZ+osKE6YXvHATUEbd7w4NLhvEY+9
# DATA cvdrdW1+sdp25jHgkgqsXCpyvbNaOPVRUw2/VHty29maCr1pJcNOoWgV9hxZ+I+l6xtSHPsyVWTV7NF0DNC7LGzHCeunWgLZG0Dk
# DATA nhPjOUXIUS8StsdBd2Ih5N7V1/JHfz/74eiro18BIjf73SI67t+W4t/oyzf01NdHXx59hcse/fMNXfwt//0E4Di68t3sydE/GCTc
# DATA t7NvlEI6FL5G0E6lIdth4q68qc+WeeCZOuP9dbAfeK93IjmLJaL3al8Jz3674ygcdqgD4W8H8bjfMdY/PN/TkfhO4UoQ11n/kOm6
# DATA MVzaQhFlp0G6QKF6HjwVPqaG1lmLkHsVAhqsNeHx38KTcBy5dEZgOoXL5sgtL5qLg8n1KDpMLkjh1Fxf9fXjYHJ3ApEEvwigHG++
# DATA ItuR/qUxQVxXGM3RYBxQbrOiO3egnORZwGbOEJ2bzKvMdEobNmoyNZAOiiwXXVF4gY+GN/S7bG3vTQNqFJOQ+rbXouRRDtYPPX3n
# DATA 7gdeMgoVKQPH3yltShVmyjYQXIuTDWhzy+voahNnaRu8Kti55Ylx6DlnPVyQ9aCxdKc2Gl4IF+LlGQwXZC9sZC6c0Fq4PGNBKumy
# DATA zDCGwtVsaBdBsbOyAaA5LBJ3whE4VGTKmIHa5BDP5ldkSzseDKborrGA9zZmEG12WLCkSEL50g7tEX8csoNCvH/IsERttqeRnoqM
# DATA r3ejMZ+iTZKNCXcAaSXKN6thYpQh+2QRjsXPoX7t0lw54gMOvCPo3fhTGtE8Tl6bMjDuTgrePR1vOaCgYGHzTuAFu0XOCmgEmdG0
# DATA YJIZ8gO6OJAO7lEmR23xHnPah+Ku4b2c4ZA5Ojghj9YFEJmqEpSrjnnnmHeOeXeBzLsNR69THexaZ5Zf+kzjPDyqp51nOACeA+A5
# DATA AJ4D4DkAngPgOQCeA+A5AJ4D4DkAngPgOQCeA+A5AJ4D4DkAngPgOQCeA+A5AJ4D4DkAngPgOQCeA+A5AJ4D4F0ZAF7JL3fKpdMD
# DATA 8MrPFABv2Qr0RhQ8ixdXSnF0chotzff6nEJptZHJrkq1Wa+Gc2S1UokKoLKGrGa9unnqVzdKrVKtfPpXl2qnfnW5UW9VOqd/dbl8
# DATA 6lfXSs1ypX76V1eKT62sK/WnVtbVylMr65r/1Mo6066bjcvM8Ey7Ptmrz5rhmXZ9slefNcMz7fpkrz5z4yo+tbLOtOvLLetMu77c
# DATA ss6068sta7tdl6q1y8xwu12f8NVnzXC7XZ/w1WfNcLtdn/DVZ25cxadW1na7vuSyttv1JZe13a4vuaztdl32K5dqKjRP/eqzZrjd
# DATA rk/46rNmuN2uT/jqMzeu4lMra7tdX3JZ2+36ksvabteXUta266FU9Mr1Uq9aK+7Xq2/R16zTod6qVSvtpY9VKnV+rFxbfKwCR0f9
# DATA JOaYmoBYcHm/lgnSb5TLpcWYVItVr1St9krFQbnqFXul4lxutKphtVVfimRvnIqmXk5p6uLPsWjqjWIQVmtZmrrfLPulaoamPsdX
# DATA B029FTbb3ZSmXi3VapWWoakHzVY3KKY09YpfbZeKF05TZ2dwvsWb9I2nUxbbNRY99bY2xGFtPzMPRDdLccuW3fRGjTpv0MT2TGai
# DATA L+52rMHPKq/hg2CbbcuoWdsyVgLdrVDXs9aluJTTsmqWXXSN4GMJvaATH9xo0o/4U/RUKX5RoFcN4AJbsQRbWghufR6mAXpqq6ne
# DATA vybLVubX0ZLdB2qtV9cwswyg9oKmnu7c3ImC7PJ2cTVs3S6pNe7wZXWNndzsV3dQdQdVd1B1B1V3UHUHVXdQdQdVd1B1B1V3UHUH
# DATA VX/BoOqpxai0G7Z3jH1HqfbuifZHKvxxU4hV3GWzrdw/ZFy5iIrkB3En3BV0BV2UbbZo1Ok1EZnIwwbZLVWrtSpfxSxPZNOSXc1G
# DATA 56mxQpyr39AoNSAdEYMLYgJhtt2GBB4NFGwk/aUmL4gnHYTMhYkvqObcNgoJDdXhdjFXq+zAOMJBle3rH32s/rux+5Mf4d8xB/PJ
# DATA 9b0clavFaeey9Rbh9FAV2P18PxhG/X5wo5Qb9ac07U9ulHOQjLtR/eIjjgpPY01cPtF4+vvTvb0wkXGRBci8e7ffvWGw8e0w6m/j
# DATA Ddfms+dnBb/BNPk3o1cFWv8qy/+kOrxzoUgAIoBDk3wEofnxo0ig8n6hpINE56xYIhgVRPACmnoidMgvVHUGmngTyPNNyFzWNUiU
# DATA hCDZooD0nAmphixdfWWdOcUZHHVXWLKfm4kGJNLm5Gnp6bSS79zEyALH1ZxGDsQ+VAKg5GJL3nCMZSD4cS4r0OF06pxO3Ul06ubE
# DATA XJxinVOsW6L5s5plcVWU7LzRGO2UNbSycTJSdrezkm57U0jjQphplXabAlsMwZuN2pEKGvM7VmPVYlVMo52XpMuitRbk6Mx9vdKt
# DATA uxiaqGvRERdvuJab+rmM20oxLSVfwQaOmVAPDCBQN1jGybOK/oQF6iW4BFq+noz5eqp7E2Kx0JpSanNAbHnWk4zzhLIVxTmENj4l
# DATA JYJxrTmEfOQv7nJ0wseAqImsF3oq8zCNVKuU+jjdrym7iOX2UqVbNTTq9N83hpSnDSko1gHvI0rFNB8W6onKoYh1LArezzFyLjzS
# DATA 7k2hW6z1x5S5UvB40pAZaAUPLABU8dTmMlTh1KIg4xIKfdJzo49lzEqECDOomF5lzhIk63LkturiJUdUr86NxeTGJB4ptgHXlXjM
# DATA anJQP0umI4zQ2HIMPWeqa+2wY/X/k+CRwBVgFbI9g8nX6FAVqh5cgoPgMLWoZACS2MNX7T0I2ZGp48Zg18AyxRhEbA85XLeiybpk
# DATA 8/vxtk9jyrQWBsOA6xzNG3TC34EHxbNse60KyDSorF6g0FBZtIuihIWtEZccS8kFHerCI0O2UYJyOgEiQ6fhT3qCkQrKadYNAzqD
# DATA tJUZU42pdtqUU9lAfU4/PmSv7zxkTZTBnn+Bs3TUcQaqM1BPYqA6c/TFMUdXmplXXFjZXuBfRJj1M3aqtBj6e9LjAQm2irJQ00dY
# DATA r0ehsK6q/PKzpSZ6HNDB2sohuDneInPrZeqg51uqPo6W2eTVKM5t8lJHzYI+f1vWXhaPiUnrb8dwS8kbD4dtHR2lvnTr/YVTZuzB
# DATA J5tnhZC39Sx/4XTNQcD0Rhqtlf2qshl7Wnma80cbY2ywLRdvVlaZlgdmXsd0ZNmShsFJgz3sUT1dMJivrIGZNUctB98cvmK+Lrw6
# DATA jVDzF/W2pVIsELuOJXwM1YtzFJFxSKZL0CKrWwE+5to7Tr9KU9AE4F751v2BAL8pNw0NmZsba/kGioi8n521sAw4qO+jMB71qYV+
# DATA yOseyIt0/sFqZoq4KDLJGZ3wrOE4CVBxNejNWIvzSGmOsio9HV01+TPGPmYPujwVM01mGNgJITNOxpJglqK6KlXaayJ2d0xGZHuy
# DATA PmJ3eL3BS2DxH+roqYsyk2YL3AtQlTiPkJMHY1bNjg+GNGWjn6IB5NB1ZV0amzsy2VuMzQsoUuy4yc6KP60VP1/lnJ/Z+ZnPbMCv
# DATA nC5cnJ/Z8MTneRwGq3YlMV+XwV/WK7/0w+uPR7Jvh1fByZQJ42mifa3H8IzTYEy/Z10yAN/GcQBmf2OgsTH6P+RuEBHLAoz1DSlj
# DATA 2UwT5rnCapUdvynH/WoGsVqHl2kef1x9L0qdzTb2269hFC+mjNfSTerwjRETyjDffjN69VjEtBVMNg/0RRPPynHFUj0BZ5pX/RX0
# DATA j6IqF7AnhNorZcL6SJvHLey0vpLypo+LbnnT2PJGjrQDG1DHQH3HXByxO8dGjU86Wc64fDexu+0lZDHpZRo7qhswqV/XqGTuIMYh
# DATA r1loz/SzC6g2awXSAfeD6ZDmQ1gQSCZZRrVJfwdwGja7eI3AogyhZx+DzAyEtPQyBe82Lu9HZO/Yi2RsCYWP22o1w5P1CHXUoauo
# DATA mdjgEQjA5jDBhjWedfCMTYwoXqtQhtI4iBS9CSzpYCQ99Vx5pg4U1Tumm0gyGWu5RwySZ5GLnBa75NEcjmkJh4lX2OZBTMy06sSh
# DATA 4KPUzM8DJ+oAlYwyg5Gh7YnC+5hR6HhO9vM2a7KA2dMkasPLE8UWMnv2346+nv3h6J9BtZ796ejXs+9nT45+44GdTT/8fvbt0W8W
# DATA 6dn/Mvth9me67x9n3x/9hu6e/YEe/gvd+9XRr3MeffqBnvzd7IejX4GijaCFpP0V/f3t7FvmaH9Jj/w73QKS9h89ugu87l9TsN9S
# DATA sE/w9Oy3FK0/8pMUxG/p7++B5T760tG1r/6EkDqxeBDmQZYTRJbmTnFf1aZmChBen5eBebX8rhohAm3T5gQJxs4pMuNG/VDxwhTt
# DATA inq/sYbaMxssNVrXUrTv4SHqg0KHzs7M99Lu4bLh2VaJXBwxW9WqxJrp8QWumMn83a0wSLvrV+kLV8ZWSGP9eaKyKVxmV0d6JFNb
# DATA KxYmdS8oK3uDQjt3UvadXgyd+gAQcxpTh9p+pQxmt5MiSnJvQuW2sAdcfL5ksVAntR/2byKuPd4mRfZdYnupgkR6Q7055ST1b7UF
# DATA k7amp8W+PjbyDnvthvUzDusab32y0fzF8Nxe4kh+ngP5RuP4iYbxSxnFpSaapKe7fZ9qU7kIQLVJo2wPXZU87ryVx4fLOSc7KSkN
# DATA eyyVEUx6koYuNkL2ZMlWVp9peh4ImXbcO5z0BmmBWXshA50bClmMoXgTIvV7sWeiK+BdzVzm2AxjT1rNcjhvwbvNP7JAdyJkYlZ0
# DATA liUs1asioGQSj8ja6ikK7iRoIcPkgJ1YD2mqDCCb8qsdJaJPobO0DWeE40s7vrTjS18gX3qjIWWj+cqGhu/l2O6nMd3PwXJ3IGkH
# DATA knYgaQeSdiBpB5J2IGkHknYgaQeSdiBpB5J2IGkHknYgaQeSdiBpB5J2IGkHknYgaQeSdiBpB5J2IGkHknYgaQeSvjIg6UqpHFSr
# DATA pwRJd8vdYrf6DIGkzYrzRvRoOz/gYq1We7Viab9cLr5F338xn49htbkEb9Xw/EalV63U9hvAWzWyj7X9Tr3jzz828CtVr0SPlot5
# DATA v+6VyvTBKzfylYpXpv/Tb/V8w6uUPcCz/Hy5wddKuL3qlZte2cfduFz0ml6lkS/59lt5J2SWbVXuVINacRnbakndqCI+9X2/NA9o
# DATA a9Vafqu9LJTKAozPpqSVs8hgCdcCeNXS6lvOkszDoFpvLcSwVKqdPYYlv5zGsFo+5xg2m+cQw0YtjWG9dr4xLNdLZ49hmZvEBZVy
# DATA hRrJmWNYKZcurpSrfuPsMawWqxdXytWmfw4xrDfOuZRPAtKTQUiD9GQ8s0B6zUrVLzezIL15bB5fCeZBet1OM6ymIL1aUA3rDQPS
# DATA a9dbHZqjG5Bek6zjcuPCQXq8/TO/zrovlOf4dF9YDy2y6DIuIb+RnfXoTGAbCy5byntsetzOlzrh3k4m5DlC35shjetRkJO4zzu/
# DATA y+z6liVvhvPNr9+rkHmytumaWkGb7+zPLVtJRzCe3niUsdyNYwFHDLQvHBvD8idcAqosc0CzH84KT3nBFvF8qjZlSwOFYXkl6lhe
# DATA Wb4dauEVBcSabFZrlk8mqm4MdgmTVVxtN1dD99ISztllsmYWsVjbVHKtaqSc3esLh6cCqPUrp1FpQZ1sPuoggA4C6CCADgLoIIAO
# DATA AugggA4C6CCADgLoIIAOAviCQQBRF9REcZet01yAQ585SPiOcyzDVrwp+cGnw3altkSd/2UXP+ZRW25yICIesauGN/WV4vZRMVfK
# DATA VXI16iOj7nwPqW7b2dGPm7tv8utMRdwe5iLw34a629tVT1i93s7N4dpcAkBOj1hp/NR7ZJR8vHvrsX6D9GR0Rdm5j1V3Rv+BXmfP
# DATA MUY4Ora983kmJ2/yIWBtK3KG7sylarh7ixLExy9hjPK8Hc2Pz8EhCQU5+akwfxQ090oKgrfD5lx2Gvrxljrvh44irZW7NOqyhKyc
# DATA Mqb6KAy8e3LoGEkYUQfLmDuTsAlbvEDu/Ui9fUcs/+Vlc0xKJvHeXj+TklxE7Ry1SJLEgX6E75+YIlBAxXiXa6W2/ZM2dB6R3J3c
# DATA XuanN2kSQRU7piErpIwZtg+l0Pg19LbiK36jeKNcLt7cK+zRvTAWf44bbrNRv41TCzkVoGxDx+UdfXf4eBQPIdgW9O8Fg9GDOPts
# DATA 0V989lqhWEOEKCFDKqLtPQSmv8jdUNKLhryyiTvZA7Utn+LR9rIQ61RMUoB3JTNZMBFwx218uOYzszHueg0uUk68/uWnjZtcF3et
# DATA iQxKOlcuYgVOAJBwo8Rc175QcxJWxtcIRl0dPk/r/k1VNb7QbYCnwBNsN+IivH1n9yAa0sSqwKfKuV4+nvzyl+riQdh6FE3sn6S3
# DATA uLMz6dE47b0+HnPtliPp1jiN9HEWST345S8xH7x9hyIUHAQRzf44+9BPDzBOLqnMJ2xF8chqRNI/SkO5+QXP9u08kTKSOGfNi8Xj
# DATA 6yJ6JAo8kD6UU9yt0AtpmqbbJvU7Ziq7pKvj83FRn6Z1mU4PRWYekyFvx4olBapKYUmQWOOnR0xQ1nOcta9Iq5dgxKdmDtU6LRun
# DATA ZbNMyyZ70NqJ2jhRm01FbVYKkF+U2M3rWHfh0RVqE8PQlm3RwjdPT0DtMlTGxRSgyw/wwdtGcSTXB9FwOgmP07HWz5rOyVwwkstK
# DATA NXxeElr2hihN6NI6CWt9zJeizcd1oRh/iC6L8ztm4QwqHV5A68lKExcnBSD3ZzPGrCdZOWF+ZLOUl6wlb3gKVOQ7sxmhPThpVphb
# DATA 06Tzg/6cuvX6d/mbv8vPZjMeLJ3oXaXN31XKvIsfLJ/oXeXN31XOvIsfrJzoXZXN31VZkFq/VT3Ru6qbv6uaeRc/WDvRu2qbv6uW
# DATA eRc/WD/Ru+qbv6u+oP9+q2HepfVVTBteqa5uT1+fAzF1PVQI0kUrEVmjDfV9jwSthKMzNJWTDkxGSMwegE3mSfoAUkvjTJcnIfg5
# DATA r5zzqjwc1UHRCocspOphBwEHLUDhgSGBWRGjgWq5/9RD/8owA0v2y3jbU1UpGqYwb9CKYBgEEaZYjSfXA9tAyvzZFxNy0FY3dVo/
# DATA dXIzpedzpnRSEOtTlwXlzV3pPq+LQHha8pvnzO20xUuXwjpX4mRZQ5BPHpqWKlwUyIyvwcpeAXHUZ0QscEN5cy/dOaiNK/Fa6vmy
# DATA nNih3KHJNFQ0oZJkDK3bSqE1GLPIFRyjZAzhaTKryL5i/imvvYhY60im8by1CzqMmKfzrqYcHlAFlSo38oSeCinq0zv2sRNRqEB7
# DATA YJOx/CS9nBk50OXTYugnz0WYfawZOacde5mS6U/HUspUS2csOWNpmbGU6aqcm/mFdzOvNLKevqa6rvlUnQOWlT6EB2BI9/FmpFRj
# DATA fTRG04QM8Fwj25vS/JhdzeNQaWAvyHtTczEK4JYyeKym+FyH5hzLGathUUTd3Efjqm7GPCJR6Rp9ZQybcbfrBftx1OHVz2EcJewS
# DATA H2tNbekOUvB4mjCt6Fbw7tMQ7XUpNBFRT3idVI4SY/DtS1wS3r+IQA6NFjj1LNNWQo1+OhHDjWXkwPzuaCIcYlzw3lU6294gao/j
# DATA UY8dMAofFwZtdsvjecoB6Faj+1ruiU/dPQHbGkOlBq8z5X44ETMiSaWf+zE2skxA85UNeKOAoYZWt6cBegXvNjKTgo5GIwXeRhDs
# DATA krvpYWEbVxm9Hchddpl7OCOBvniI3NHod0k3p8o7oLfxyvia5L0XwK4RbvFebFTncZXNLSoJmMVSwBo7T6UulXwSD+LxOD5Q+t5S
# DATA /XmVXBcNV31PMnGIfZ3xtA0NGMagi+8qPcSbpk0Y7gaaTkWFgU9Rltel5w2W52fPGBZ4FgA5fbLoeAoSwloUC1QpwscYpCY8hPXI
# DATA ZLANS2qTmDSwqZeIaUi3d3FCHU3BjINSHYBDFEwAXvQoZPg8ah5l40AKicnTZFnuoSr3QaKnyEyHGJixphSPkvlEij11HCnoVann
# DATA vHKF+EiOSi5M5z3CiDYPNpmNtFavm9eOYwxzK73K65zI2YUSUwprMi/1K/Mrz/haX15Lv0izMo3vfF/DyyXSaFIWljALuBGd79t4
# DATA weQel6yprBN0OlYnjJZyvm/lpRPs+17dMLMvvD7tn9EX//zOflLEJb2tE8fjxOZb/tvsh6O/B5Dy6J+ZO/kVEy6/PPrN7H+AKDn7
# DATA dvbNIuDy35hgCTzll97sO/zDMMvvZt8e/b3H6Msvj/6R/nwthEsVML2IsZbfU+DfzP6s6ZUMxqTbvgPl8pujf6Lf/ugQlld/3nZf
# DATA ZlrjGEYSm8JYNIqne70JM3JEZloNr/1oAnUNOUVsJmLTobZdyJTCqBcwvFUGfLZgEpm5AYMCszDgM6hr+ZX3eccF9YVR3/uULEY2
# DATA ohzJMp3D6V7gsjGWSwvm4oCWXC8Ta/6oq6kgj7I3o7KaW++qmovh7TxplmSsspCCWsOUvSbUJEaOZLlBaZ07yPK22lrVp+ZxmD8I
# DATA +o9SUhOZ1eDtAP+jkgVbtx3guBGNsmPIsym8TtDBCGGgUcMwJCMfC/BULw95bqAoSDg/P1ogWR5T81abJcua09MiWh6TCMezdGP8
# DATA WcZ4DbM87dD+QrhmL21Yv5hRfaNB/SRj+iUM6VIvl+SAGdCfYvu5CMLlkqR6NA+lT8yeC9QyqSQXsczxOmeAbI/aGGeRYk7usijz
# DATA xmf18DgWUKD0TS2sm3N8A47bMIPa2wRumXF0I0oqGUb7k93d2OrnHdAcG2vAonyQCBXQ+yBJTSgZ+clywy7vLsUsgiEgaMJoyGtL
# DATA hnYJayeSFyjPMAqNF7JuW2hI5VvthDRGDiIyGw56Icci8Ng04Q123dDRLh3t0tEuL5B2uckQs9GUZiOb+LLN+9NY92c27h3y0iEv
# DATA HfLSIS8d8tIhLx3y0iEvHfLSIS8d8tIhLx3y0iEvHfLSIS8d8tIhLx3y0iEvHfLSIS8d8tIhLx3y0iEvHfLSIS+vDPKyVKkE1dpp
# DATA kZeNsNnqPkPIyyUrzyeFX1ZKXqVW8yjfPL9c7PvFqufXi+9U6g2v3uiXGiWv3JjjWtK9rUUc5sBvlr0SZXTVzzfo76bXrOUr1bzv
# DATA 50sUfvUX71Z8CrtR7dfKeb9Y9xp1zy/V81W6pZIv0+ub+VI1X67PlUk1rLc6i3zAMkW7/plfLearRa/U8L3ipFJueMX9euOtSjkb
# DATA Rq3d6NRLi2E0Kl61UvwsXyrW8w2KVKmS9ykvKEZVxDTfqB9D1jSRW+Do+Q15XTsaY7bU5uKvcSS8NhetLzV3LKDCTHw71UalUjkF
# DATA LY/rr6blSVOwaHmtWjUs+xvQ8mqdMEPLC+udarOV0vKq3Rpsa0PLK7cqjVJKy2vUK74fXjgtj6t9fr1hwN79Od80FRXOXn5hBaBt
# DATA gww7TRK9iHNT+bro/8MfauE3j1tDWG7srIK/WbE8nsJnQ/bkwZNB9iqLkL00mBNA9rQDcmUe2TmtMlRh7FT9sz1GJbbT2Bgwg9iK
# DATA bQR67FYLXMXV7Ls0X3N2Vq0xJ47JCUO0c/A5B59z8DkHn3PwOQefc/A5B59z8DkHn3PwOQefe4Hgc5w2nEbIa5uH0vjKugGNEUSS
# DATA Qyw3tLQ/9Qx9DL1Bf/fWdn+B76RSvKM7slcomMefyLTmIw8fdq71s5WMa/5O4dM4GlIAH9N/4EPdNOblx1v62Hkal8LkMfL1463X
# DATA Fk6kqwCu4bMmRd0xOxR0qBr8pNlKTiHcHaxec7DaHah+QQ5Un1Qv/OketGa/ZOpKW8QR9TNamHtx3MHZYo/9hOaYLZMkEMgane2n
# DATA fT77WTijyH+fs1b7soPk563avvxc/lL99g2Oyad+WqMfHopAHUpby06qymE0Zh6EFIUkHoQQguGjtVLV+AS8cr8xkUV0A7Pny9OT
# DATA 4znIIJOtmTZ2njNCzxQe4LjbhWNaH2gW3UMELlWNXzF/+PwkIuIL1UQO5AapdfJ0xGqexmlW87wzqJxBtUSNLq1QTrDGCdac1o5a
# DATA aa9djJAN9+m6GZAlJdoVrIHRiyfx3jgY9SxR8aemm3YOAEsal19TMjTW6HVCzWIxBhDIOQoWq7FfD+aDYMSZY435y5Rvz0W1+EOW
# DATA 95a+kWojFFLQ812AcPEbsNX5RUMvfEz56CXDc5cPZtHit4fJtB9MRL38UCXvAAkdUSfe9ai/6/cvQrZ4yppKE82dmbIG+FxrON/3
# DATA VkV5GhLfHU9E6PU4R8Pf+b6L6Y93w3HCUkxYqWK+vcjCMNsoH0RkwE9H1CDDc1ajrqed6JwFTcUZgAcrDBAxuM9ZInqONZlOyyTI
# DATA rGOSHtJaQd7g0Jgf0tsYHGUKgLQV1c1yUKooj8mBXX9UEzpM1adkQJMTR8kKaak2AItaV8rSpYIqEItLefch8B0OPQavDNtUUFp+
# DATA qquoB5T3OaOQFaveWUuaYuHpUGsl8YxoPG21IJLP5cJMYlSTuM/4YhkHRONoPIWQl6czzeh4KfdmKC8wi92B0k3dDPX4/Ew/LIPC
# DATA TUDcBGRhApK1MN0UxE1BslOQlROLp62lqXgdzLToBSOGDQeYYdji2EmodPe0FOScWCSjdrQ6pEIfhTKZsXQeJ7YAJMbK/gH4SVPB
# DATA hcxLPEqLnVJTpr6LSmE/XKL0uKnaJqd2dOsNXtpM4906TGdHzF1uTaN+x2jxqciwo3HRbawOj1oAeo3eltV+Blbhk7KwlAWkf0zh
# DATA 2eYKqwj0mBXDPZsszsruFRq6raRkIeDqvWYLAaxS9fll2RihXm7dYXpW+6mXY+5hU8MPa/AYY6nZqPvYtoyVI3f+dpqgqsMMb/Kn
# DATA 1Xe2+9GgxRHFh9X3UcccY1MW3fm6fEzvvS5puzWHKde2pqzG26YmRpQ1hmamdLEZWJq9OiOdWs7BuGOmp7z5QSaqKh+z+TAH5uKd
# DATA 1KY7kJ0FMrGd8u0V79HAJGM+3iZToRxZvnUvYlZTJ2SYELXWsngJBnEy6R8q+CV+gpVopNh5rUZ4XdFwIkNgKHKY2CWZ9GKlJxoI
# DATA 9FyLxzJQfGikZqnl8rRYu7eVFKYHy0xZh+qg1uVmYO0EGfghzYn77LuPxm2aLqZZiDkqdQxAcdkdnZrlwFNC3cKnaosO9WR3eJWA
# DATA bWPeWwmzfRC38Aj1fqHUaSqKR4ksmikKGJfFeWSX1UpOmF/Ntfllmpxk2PuQ/KR2sRearII3ge/J5pFBcElGFrwPaczMeaySF5ER
# DATA dqj8TwoiRt25UOJkt4q4wzRnnoYNxriFnfPIKtPxnDCj6mszSvVikk1vwY8j5nw0tGoVv5oqxAHFMmFHTDDuq9VT7ZuBEwHb4AJo
# DATA 1cpKF0+z8TO8f3uHqb8wxBIg9uQLORfAMe7zuB1CUpfRFXzTU22T1RO0yXcAokOfRu0uT4nOC+TK1Db7MjU3odapjLRW3sIgOcTi
# DATA nibC0SNk84v0MOen2CIJMF7WjPxpVjC/tHkNeyemIqYxsh8espsgrWN9+iW1cJR3Vxx+NLulJsieuNRYQ4ZQD88OK72IqhZFxdqC
# DATA OjBO5MSqjpK1Ii4o0AjHUXtpvmUHYtlbZw/E5opkw633Yr0LTitPswmmdqfBKaJKUlGidX4XjmOIPS8OiJQlNgonQPPaKLH/LiAx
# DATA b/aH2ROPsV6gf/356L/Mnsz+PPt2ESP2/8y+mX2Xn/0JALCjXwFA9hfgwo6+ouu/n31Pf/+W/v5h9rvZD97R1xI6gv4W0LEnsz8d
# DATA /Xr23dHX9O9v8CawyOjNFMYTCuGJBpP9efbE0cSeAQr0UFZ+sI+nrVTqUwr0KIxHzG9kwDoP7dT2xEDsxFA+Z28jBhrLJa3EcPku
# DATA 9NGpsDq/gXqQSCTk2Xm8lir2JswlZrcPDx1OzPahqI7gsmli2QK5WIxYNLTWcF/XtVT/ssgSG05wCND0sfgqI104Pk+eWDARREEv
# DATA SGg4hQVLlm7c7Tqc2Kaldu5MsTtBv41Vx1AWwA5TQHUw4J32vATS53USr4uphMdcOJb7M6scIOkOBiFPfjGW8Dpi9IuQ6RteJwon
# DATA SzBix1a61dZJpi09PYbYsSlwHDE3up/H6K55Yice1F+IRZHLGtDPeTzfeDHkRKP5JQ3mUiPtPEi3Wz39pnMRKDE7reIYVjs4ejE9
# DATA h8WHbEKRAhNLXVhYJFqT9LfBYO+PEqEqcdImQfJI7VVBBKIhTo7hGJ/Kks1QYgAYyVC9D16XgjV1UrKTVBsZ1tvaJgB8KsZGO9gE
# DATA WNuKyEBYYhdMobsQTZbZA8oaYPAR7ACsXiWPKDATjwjOca5NVL/62KWNPWTTyTiSMouH7XA8TBxHzHHEHEfsgjliG400G57A2NA4
# DATA vjQj/3S+x3Mw8R1NzNHEHE3M0cQcTczRxBxNzNHEHE3M0cQcTczRxBxNzNHEHE3M0cQcTczRxBxNzNHEHE3M0cQcTczRxBxNzNHE
# DATA HE3M0cSuDk2sXS0tkq42pYl1u5Ww8QzRxOxl55NixPxq2Ss365/ly8W8T/lTL+f9aq2frwCr5X/m++V81fMrJc8vlrx6KV/3cBfu
# DATA 8BvAgGWzrtNtNuvdBcIYAF+VYtMr0Tsqda/SzDfpQslr1BBk1asC4+X5CLuJ15Wb2WCrtUan0V0C5ioXLTBXqVk1YC6/mK0PrUq9
# DATA Ei4JoFqxAihbZK/GYpWoLCODleonfd7Kl3K57pUpH0pVr5Gnv3x/UKr4lEceMrfIWbw6IXYp0p2VarVXrTfmSGfmgQXSWe0UnDJu
# DATA GYZTxo3M4pRRParXgw04ZUG3nOGUdUudertmccqatW495ZR1Gu1Kq5JyykqNWrlWv3BO2SicHEspw/ii79sA82U5ysrsJis0eHkM
# DATA Q9rOIgnMhKwxZ5mZbqX6U69Kf0pVdjpm0FySoxKCivBmTjWVKuNYK5np7tzbSxX2BbIbb862Ec/TGoSXTlcuE781Q3jmNu0Cc8gu
# DATA h+xyyC6H7HLILofscsguh+xyyC6H7HLILofsesGQXcrisDhcneAw2X03mPQK3X5MExuYfR9v4TAWpf5nMGmuq2t8PgoX5StNs2Co
# DATA Uqth6/PjrdsjmuA9hosy7B9SblxD0NcoV7pTkQvj42FdS+dKnbXiVSSQsoDU0oe5AnU4CxpkCFKO3QR8SBsHVMwZLNH7c5Qtd+z4
# DATA pMeO3XHj5/W48WnwWlfgGDK777S/az1lSwSsTLyXHlVewte6KoeXn6kzfBcB3Moetz5n0tZcZTgtYstypKaHyFVOp1gQyDOKgLxS
# DATA XeHs6pVvvcETfNaV0zp0XH0gFDpUenNyENZUn4OAnmjFBzjtHO5N+5Dv07JzA8iJxl2o4XemY66gwXigpe/VmXh+t47AbbKtIzJ+
# DATA edusjoKmhFH2dLFI2mItzgn8RB5vThHLBEutfU4b9Oy4LeBEZSvEiztkk03HLSM8+YIc9bTCcHaVs6vWiLXZlcvpujhdl5MaVGtw
# DATA Wxej9/I3w/gA3b8oDrSCPdFYg+SGGtj8y5cTOwe6Fq9AqB0g+lpGG54n+nT1gyH0FkIlw2LcYt72o72dORLQkNeBUtCOCsJ0U/p7
# DATA BodEiaYuGXoyg4jlbYsF9NnUs8iWHDGOsJcz/XGFnL34IQD0sQVbRtjiSoP99rHx1c+n/aq+kEK4GsVlcbZjjO06dpTXRJg9JUxp
# DATA grs61bFBRh0TV/Woiar+nsGFrY2nvyaWcwQltb6E1qqcLqJGzlXdoiShUt16WfaaqniqNUZbyze9JL1LtC8poPFXMVuvSxBno0BZ
# DATA zCarfdvCR0qfXiFeAjR7ow/4OlxPdgPmBs1aKeHjSFRceLhDj6NdUJ9NqReCVnky3dsL2QMNYASvTKgOIh4DYwGoEqtKYxTmQIcA
# DATA VPQ1jUsYaOwbV+0OAipkyk/ZH09FAz0YKAQHe4YRCwUqGKeJjOSdqMvSKRPRH2JlZ09t5Q1NfESOHtJEHI0l6kSpJBHLKsPTiMh4
# DATA wYjqHAa4TdlOz4mxmxnBnLnrzN2V5u6CaeMsXmfxrjZhr4jC4R1W34NmcReDTDRkGbPlfCfNl02lAMfhIGJER26V6t4bwhRcGG5Y
# DATA 2GxvGnWAM0wHRgqN2mtnCgAhD2/zJnAWmrAgcGjuo3HdME2174mH+g+YE4DxbBzT0BFM9JjLdviAGvgUJpSyA4K9cajxlYtDptI/
# DATA pJA6NFSb5MBVtTBwsjQgxGXYcxSyJpwXTFChKcI3bWq7JkOGj3l7FN4RAWpAub5iRiASb/E+729SDE7Nzx1phhc2cgoo5HE4bkfY
# DATA 75iBoEqGc8GwaJ8lVKi8ZAXvTXC2uBtlbxpDu3qwufguBpiAWAl33TvhhPtZTgZMm2Ay52/DwTUTWY8PN4B9si6Nt7UcpenvdSI/
# DATA xKxNs3dU3w+VyZxo7mkwER7B+iMVdD/JMR0jMdRObXSJmfQeAkNPeQgTTG205JFlzENSC5Z22InagZSgwmciKxdquoU5Cx/TmNc/
# DATA XJfK9/hIsTG/GF+i03mbd3qqQyLTcQ6eZFYYH+ji5+mjIuVEgJ8o83UIJT4l/mkx0jhJWaXKgnc/DB8xJQRuWeZ5IC/5VlUttGJl
# DATA hi/D/lPhhkBtEQ5i7SgOEp7UBnvDOImSBTIHG2LH6Xw/iKlj4vxMuyBuNScmRbNPW49B58KJttzcqjHAvc1O7AsgQ7+L6qv3wVBz
# DATA DVB1Rf9dT1MugBJ9J+MsR5ul8ha67AWQot+JJjwrG1O3BSFIgUIqZg33nCIweQGw6Lt9eSc6SE5t2rh4mtW5AFD0beqAdItHL9Ux
# DATA +rpcpPAWjTvnzE5+3udvFheHnpokNhbnXwHBmX0/e3L0q9n3R/88+8Y7+hKIGvr6DV3+9ug3i2Scf2PUzb8z1CZ79+yPTMnx6Kev
# DATA Zr+dfXP0TyqU/wouDl374ejv8QS96jf0y5/phX/0jv4hQ9qxYDoOjfMMkIUZzGa0a4WRBc8vkB452YYqXOAud1sHgHIfKItqL2TF
# DATA 4EdwOAtOeKJZiQwZ5UEUDMG9/noCzjth0OW3OPxNZo7J7f2y6TdWYVwc+kaSlnaLXHe6PA+bvxUjh7mRp3rj3uGkNzhP3A1vsqVp
# DATA Tw81vsMzAiD3eCsmbnfYm2NL7Nx5N5jkxi3MMbmeaY81doqo6TD3L/1gPFBLU+nkM0rEFb2wh1r009m2lbkElRb1YpjWkekCB/cC
# DATA /mZ9/VttfKTt6Glhb9bH3BFv3KB9gkFbg21ONla/GL7gyxmnz3OY3miU3nyQvvgxWqqfSbQZkC+vLVwEqcakRwjJyXxC9P6LdBMD
# DATA 2xO9eKBhMFaZyEyXBjQMdkGHE8oUdEOkSBRjuR1Px8KmSMdXnXA5yk4vQV5x8Jtxa9QUPzMGB8a5rkdvM24ndGNn2g/1lkhewoJX
# DATA 0UtGYTsKk5yJf8ouVo7WfiSu15A626AbTg4zrkCVDsbpMiaaUcBtSVQ2QQ5Q4wA1DlBz/oCa4weOjeYcm9ivl2N/n8b8Pqv17WA0
# DATA DkbjYDQORuNgNA5G42A0DkbjYDQORuNgNA5G42A0DkbjYDQORuNgNA5G42A0DkbjYDQORuNgNA5G42A0DkbjYDQORnN1YDTlSlju
# DATA nBZG43erzxSMxiw3n5REUy41vHKl2GP8TKni+ZXyW+VqKZsd7W6jWF3kn1QoAeVK/ed+qTzPP6lU25XGMv4Jl1I2mHKz6ZUqpf/s
# DATA N0teqVSkP3Wv6X/mVxtew/PrJc+v+vSusldqlj8r+bW8X6YyBDGnkvdrdEuevtFNFbrJpwcq/7nUpEdLXplCKDc+8+FFrngVuqdc
# DATA y6SrEjaateIiIEYilCcTPu/7jYFfoXzBi2pF4Hnm0tpudppBe1laFXqGSjEi80OxayrFasquqTSLVgWuyJfDJbW50w5r7e4p2DFc
# DATA kQ07htuExY6plOpBtXwsO6bV7XRrGXYMxafRblnsmHKtyQEJO4Y6iWYQWuyYarVVrlw4O6ZPreBYeAycRl+ktxrKi8VxUalbdOyx
# DATA c69E/zZ+apvbdTYf0iCPR9LYvBnebCd7i5fFwriuCkvWT8nC8rBU6dXkTyY0T1k0BijDo6jp/TPkGiniuRRTmLCMvKr8Ma5RSXYD
# DATA xpXtz/GtNR4VRJ0yzKc/6l9tYbL1ygPiSlrNBmWZzbrsHHtpRqwMyEFtHNTGQW0c1MZBbRzUxkFtHNTGQW0c1MZBbRzU5gWD2miD
# DATA UEv7bO28sm40Y/iN7vX51IV6LIc+cGnX6qmUWZVq91ake69dNol3bqKdf7x1J1XzwmEVS85lSDmsNF0wfc0ya8zJB3du2J0btk6+
# DATA uNPD7vTwcaeHV2pNXsip4ldRc6E0lwZuThY/Vf2Jc9BLh9Yc3nwQho/4hKO02VNqzaVjy/mpzYVhX6lyt2SVhDJEqw8qR/cFyM7p
# DATA 88YK3DaiUu2MoT3n0Rwp7B9egObc20Mcap5ID5sopWzYy91UoPoCxOcesOtLpZFMENWbU52gsSMP9evOBejO3ZOjxPABkimnkmzg
# DATA AhdSrqw99x7OWgdGgA4tT0Y4mCxkXmIv1HQcnrP6nPLAGOn4VJMxowyQHm7VCTGnZinD0AVMMj2IJVGfisKLBDwkVOcO63NvVEjV
# DATA NTvjQ53RKaoh6B+AWzgIWUIet2ChigyNfr/gvRN1TXPIAffQX2yLSkV1iKiMvR79OA6xYNU/lCe5ezkIEomOJgoptVqug6LyjsYG
# DATA b65oV9OkAkvs+yoAah0UTakvPfgGx+pEPHQy6dEuDSmrJAN0rujj/tRNDnHynbcZ0HjCUgA0Us9L/MyNVPdCHAdUp7hl0ip3yLhz
# DATA vGz8M37y2CEnnf2e2u/OYn/uLPaTIiWfog4QL+abhej1HMk3IpY/V3AUiJ4PPd7LuwYiecnyQVdeTuMi+JCpyNF5wyFtOajTkiGt
# DATA TQp62nQPx6pMdZCJHwunKOGp0lxBYleDlKLa3Qhi46tjeRg0AGyh09DG215/OoiG8ZSmiMYmGlIljyFiMwr7fUi7YwztKcV1sr+G
# DATA Be/9lsjtk2GCTdfQUuqRSaowB8yz0W+3o/EmDDS+ixOjY/Ee7CIKgmJHlZdqjWV2scnH50dC3oZwmEBLPUhYQl1aiNZ4HkDCerzu
# DATA /eyG9jLvflNaUELmZcJL0QXv3TiZaPtPxIWY/aNjfRMZJO0L7CUo31B/DdsAwvbUjVBVZ9mQ+Zg87yIxVs/gbDVnq9kjg3O2vrjO
# DATA 1tXMyacp4fguL1bq+qwE2PjotQWlhLQewxH2od0m7Sd13uTYjcCASXaiacdhwbubigHiFI6otBm0D5chOw0CSz+QfZrsO+hGbS+h
# DATA 6X7beFZavJUs1QwUzcUNNSA5xeL4SBu/rPUhJsNgPNY8IT5cgvfA67PESFRnHBdpl2qdG5WUPyk/mfJk6R9TIKK5wjkO7EjI4cjT
# DATA yv0U9/tWCpYSIM3iOVcT+fyybAlQL7fuMB2l/dTLMXeYqfsOq88YMft9vTQawR8aK2tu/nayG7hVxQer79ljs4eRWfxp9Z0tttNY
# DATA I3ssVoq+87qkKs0HGY+1t1BWoG0/H4aGNa7CtTaj5fkMxh3jhOcFf3HHqxy0cmAOJMU7g03rl6V0rkLjKefEbZOA+RhLXo7YYLsD
# DATA EcdoDCFT1PvUbIW9lleanDmRGM1jZqY1SGkYG8SdkP34E9izMPy0BScoJduZCAekkeoMWWhIG9kT7xc04BZs/+qGvlTPbJNjSyOb
# DATA FJM1WsIMgFcsd3Mjomcsp+u8LXui4kkr3wlL6P7qEtLVWArp/oh9sNkSombMHYl43IF9gVZmj+wfcYMGntR1ZfVb7ECzBoLnZRVE
# DATA pFZjqI9iyoHSxQ5GZaWcvWzsFFz9grm7acHcDcZ9FpUN+gNdMPfjLsNYhzSqsWbqASZ5NILuZedmBe/2fhxhZkx5b9z6Odv1zaUy
# DATA ov4Fk7OOmiVienjm8rAjfmnlkfa9JyyPv15dHroXl/L4azJYFjqyabs97bOaLBYB1UlC1Tj0ZFWx9KiX4pUEnMemIaPgvUWt6zBH
# DATA RUhmSBz1ReV4wL1YPBiI/DMZFwNhidFPEXLQrBefvaDSFF39Yrq3aTHdm7Za8/3ZqyxirXqzcPhpfJj2YFqMq+B9GNF0tzOljn5P
# DATA lqKMfLJeFUotPDC1Ka/awVToeGcuCzvaV78Te2PTTuzVaNzhHQNDOICocQytxtMTxevedBB18lgoZIlxVR486iRs2ENaaALL/MNA
# DATA c6nTdX6bt4cSNr0dhUTGk9o2AS1kuIfOXE6LCTpVaWXtP9nGaNt/5ork/a33Yr3hUGtwi8kvFjcv/TPUMqAZC7JDl7JaOL0YJtoz
# DATA 7fFKWWhJLw4zKLT/a/bvR1/Pfnv0a7DKgDGjz1/Nvpn9fvY9/f1bxqP90WPY2bezPx39ehGM9q+MUXsy+xM9+zuP/uIAZ9/mKMTZ
# DATA H+gbo8/ofz/MvjEvsUlqdNOfZ9/gk+Ko/R5UNLxf3vvD7C9H/+yoaM8AlNtsc+Atr/HkQGNXDZkb4sVCXs3xzIi3WYUw8TQLANBQ
# DATA uBNYRoY6AIEzoAMdgW6giK5Uj8cT3jOG57qyhGWcAvB0rCWnQVkeTUHsfIdPs3193EVcNj1tvkAuDqFGo0XQj/dSxBfvMOSXz3O4
# DATA r3ejtJt+I5pY+I7zY6jBlFbnNlBDYxnBORscPu340jp3ftq7ggH3WmRcYEcXzft7NO6Y6WVOG1lJjMNQyEgYskgmuju1pxXzG0Ua
# DATA fwyVlDDtnFjnK0c2lSxHjkP2LDJhVh8TGFARCV4Dg9Vkga22vl6uNmLmWtnTAqytj74DrLnx/5zHfw1hO8Ww/0Is713OkH/uI/5G
# DATA A/4JxvuLH+6lImaTbkb5q9V8LoLblk04D5KcIQY6ZlLdOkRIOTnDOJ7KqySuEwE6JYMAC19m6c2TfqkVJnBphWMsTXKiaaBOjy2o
# DATA 6HWirmG7UbIPPUUy2ZDZNlbmGm+rwZEVMijYLxG2H2FsUmgyrmPCveJTw7wTSGhzUcJ7qJKJ0Lh4aTZMJmIqIF9Sy+GmopiBnjWZ
# DATA UgiDYDjt4vPYNhKU5xV+ArZpxof5eOiQbQ7Z5pBtF4hs22B02Wiis4lJfIl2/WnM+rNa9Q7c5sBtDtzmwG0O3ObAbQ7c5sBtDtzm
# DATA wG0O3ObAbQ7c5sBtDtzmwG0O3ObAbQ7c5sBtDtzmwG0O3ObAbQ7c5sBtDtzmwG1XBtzmV8vtcvG04LZqtxZ2nyFwW3bN+aT0NrJV
# DATA vXKl8Vmtmi/XvEY575dLffqnVPIaVc8v0i9lzy/Rp1q+VO7Xml615jWLXqn+WblCV71y1auU3vL95mf5Rr5c90p+vjqXpWGzW+q0
# DATA 5qBnfr1SK1eWQc+aiyVXKnqVYrVXrZf2y7W36Gv2BSasLIWtRCko1ape3c/7jUG+UvcqDa9ezPt1+lLxKjWv1qAvG0fMLy/ErOoD
# DATA Elf/LF+mQs0jL2rvUgCIbb9MFzK0ON7JmX1Z2K3XVmDuVAVuR2M+YfdYKn0pRb/5dQbJsapBLdsCTLAUAAwbT54uIms9ebjRyFb7
# DATA bpe/6/6X5VBZ/LXcoHpDYZwQG8fNSGPjpEVa2Liw2qhUq1lsHN1UKdUy2Lg5kJxg45qdZoqNq7Rr1Wo9xcZ12u1WN8XGNTvlZjG8
# DATA cGwc2t/x2LiyNgrEJNDPrODHIZlz/sXqT70K/SnTn1r1p3YQc7y4twc0lZjksBUY8fXeY8UO+mrH3J4mVYvFm/POPHH35Br7Bzle
# DATA JVuxIqaiAXjV6PNNlwoKFSsvvPI4G4yn91NkDBIzX8Kuau3i017OLNNOZVKJ/vhVbfKzryiakIXVzoDstA+b+uXSAn6uuJovZ3I/
# DATA Z+fAGlPkmASyleA4co4j5zhyjiPnOHKOI+c4co4j5zhyjiPnOHKOI/eCceSUxZHtAKIhhb8Le+/jLWlzlPBr8h2KMJwNbGJ+vPUg
# DATA GEOFlh/x5GY0r2t8garFG9hMt+3vXKPcaA8KH9N/w9vWKfHXP8gew+OH3w0mvQLP0Lc5nJ/5hSpCSI/3LTk0nirfQorLdPsaNZce
# DATA W3GHqN0h6k0OUdtHm9xZaneWeo1e8tM9Yy1Hg3P6rO+Sk9b3zLlAqSO5rLKaOdQrB1aVIAufJYYdfaB0mOUkb8gq++nhyVFwiMm0
# DATA HJ6E1srQOjm5sQbyG6J63BJGVAcEKrw6MB06OgKne7yJ7nE7SKaBkk3Dp9V3okulrMWtH8rH1fdSB9uJY87o9+Xjs6CAnObFCUUQ
# DATA 76wWQdS5KiKIZJSNDzvQIQqG+0GSKiDi5CQ1LyiIt2N2m0xHI5x7xkYDHEbzxiILmQDPIYfZ2QtGTS0seNSqIxwdntPR4fGwMz7M
# DATA eWGQHHJDObvu4VwaLk2i0qp/56cYamqy0qmG7TCewoxMy6Y9TXpUc0MWycUZdDlCHYhcNZs5qREBqxJ2iWAYUFA9cO/QRaTK1ErP
# DATA gY+HT1E/4C9taebJmdSp0wQ8AwXz4cYFc4+qeh5ulUNogFvKoXywOUclMgq59XCz0Q2EQTIoOOqP0HC0bijOEUKxCorh4YhtQ2S4
# DATA paYhggNY25LxLer34ilLj55d3zWTlEsrpVN3bu9s2rm9G2HnDDQ8pmNLGZkmKDTnw67ASTzSTacbjQcQJ52OPFUw8Zgl2PhXUS85
# DATA oESN45Z0d+MQX1k3bDrskVEFdQNbxuMsRZKJ+aWViDVInrBIHqwuEjPcSpk8GAdRX/RSAjJrTKHQ9wmME9hvseRwh6Y9MPJQNQ0N
# DATA cxyo5qA0qwET1kozqZJEKvYmIiz9Q1F7O3PBZKN/9dvK/U3byocyJ6UJajSiKmwKBrUbljNN3WWLEAxrHsZ5OgpVj1HC4z2m+eDR
# DATA YmOuQmYlohmuRMInLGqN0oXn9MxFMRfjF1fr+HmQE9GPO++W825t4t2yq5jzbjnv1sZerJVOsIvxbrHwlgHgBd5eHIsonvZtXVn9
# DATA 2nW+Lxxp8GwP2IJTS+im2DCi9iHraxlvk1qeYTTTEPvveaKqFkq324Md5fbSDVMmpShFCdU8b7qy9Ipx/ZR4d+0YPTd6sUHEBlKJ
# DATA t1UPAt7yqjfyhiPeel3wVzvIeAUJtTxW5ToyqmVZP5m60cRMP7jgmvIVoRd2T+eG53vtwWo/ll+osgOBAovCMd1dqGbuX/BlKQvL
# DATA OApl0w0F8bqWL5zrZS0zCeVHUeDDRTpVsvvKNl3SS9LEIzHPRjQeTmRD+nUJ4owGkBgpGIys9marWT4Yi/tViLHoBxZUovus1zjU
# DATA XtqczBjYhmOvSLAXRLLrClviBSNFs4eCZyB3aT0teFxoOR78LCALi1emQUKvMtHWMV4Ha2oUDQVjhTDJIjYShFhQZAU1HBqDpGPr
# DATA UJqnCPMFUKC0VxGT6R74tbxTIF3DVNPWoZagZL3KVHZyyhbqoWe2C+g9cSO2YTReFln93Bue6VDjTE9nem5iejpb8/m1NVdah1dQ
# DATA rZpPdJjTBYtmWN8yQ9+E2cmxAoV8HMoyYaKt0PQhll3izvfqqVtffclX/lvO6dx6mXrQ+YaljwUiXHOEqyEn/Kwzi3Ih6PO3eRHu
# DATA +eN60kzbMSYL8q7DYVvMb6N/dev9hdN+vIOPCnFB3Nx6ir9wWjYQFk+PrWh7bA4OfhAc8vQFes7GMLvDS3YyORqaRUH4E/copNGh
# DATA LC/K3Ak0wlGwz3OXgnePl7Mm2oJS9yj7DLUSLmNxxrHBM7/WFWA9nKw0TevYqBLMV6bXH4/6CDWJHmPruixDSvW+dLjHpRtPKaaM
# DATA KtR+2N+bUndhw8r+7ejro18xlgwEsW/585+ALmNs2O9AFMMvR18vUsr+d/PjV7PvZt8CRfYXvvC7o69nf8KlnDf7w+wJo8h+he+4
# DATA gV939I/0ByCy39LrADL7ln5+wiiz7yiA7/Hb0ZcUzHeAlR196VEYT+jCP+Ii0GiOXfZMWIdIG0+94A9huXJde2+ASBqMH2GVLxiG
# DATA Obg9aFY65rnjKJDpDwYZmqHiqDSvIUEvw5sOOTDWJp9GfWajUosOeDcnTSyDiUBSQ2zVp85sLbVMYNKhDJQOWmbbilaHcdnosrlS
# DATA uThyWSeSc5iJufM1dYUr6gK9DOOeuZMqndTE8TnDy3ieHyW8AQHNgXeG6ag6gtlmpXbuFDPd2XQjfi7oi1MpaffCzlS2ifSFHQ/J
# DATA DwY5cy/msdqr51fzg2gIWzvoU+XGPpKb2tPL6AyxwsYhBSwghWiILljMQGUZSZvsG3zzplVztYmTbWpPC1+2NvKOXuYsgHOzADS3
# DATA 7OQD/wvhILrMQf+8x/yNhvwTjvgXPuBLfcwk3qaXXYnmcxHcskyKvVDm6Il4pJjC7cXd7L49zoZJj2K5x+smaHQR9mkay4gRR4Ng
# DATA xAmX16KPknMDVDtBXcJSi0YmyX5NHnGl3ntGnC3ZEFvGOacqhUfZMcXrZMAHEETcZQfaMKAiSBBLr4MDP3j5o2F8IKcjOmpzKbBR
# DATA o5CLuhdPx2B/MYMqakV9ZBWsOwat0HjEuCkYC6KBwHguc4ZAgZyG8XL4lOOYOY6Z45hdIMdsw5FmoynPBvbx5Zn4p7Hwz2jgO5CZ
# DATA A5k5kJkDmTmQmQOZOZCZA5k5kJkDmTmQmQOZOZCZA5k5kJkDmTmQmQOZOZCZA5k5kJkDmTmQmQOZOZCZA5k5kJkDmV0ZkFmpUanW
# DATA S6cFmXW7Qbf4DIHMMivOJ+WY1ShPipVerdbYLzcrb9XmEWSlsNbuLuZk0aesrPSqjTp/LgMypj5XKGP5c6Ph+ZTD5Upx4DeKefpX
# DATA ffb15zmoF+V8p1taBvUqNRaiUKpSFIqlz/x60fN9INi8kl+c+HAbN47Dh9WrQb299E3V2gIOza9XwSXzyqV8s+L5tQogaH6VMs4v
# DATA M/mt0jzmde1yrbWcVmZB1PKYDgQQ6Jca7TWXgMwoLinIjCJlQGaCY0tbQKXcrZc2zt/akleVivX0VWXfv8BXlYXIJq8q1eoX+Kpq
# DATA yU5Vo3iBr6oxik6nqnzOGXgiqBx3aRoqJ72jBZWrlGrlRicLlZtHyC2FyoV+WO9UU6hctVMLG2UDlWvX2mHbgsqV6b2N2oVD5WR3
# DATA YV6WGfQwV+YZhKdXp4zt0hDzz35mHgr3ZkideRTkFulvlWX0N/g/6/sHuZr4P1XIg2AzyFuhvs6tqadnaaDzCyS2ea/LZ8GzqUom
# DATA Ew6LW6xwff2k1aAOrJN1ep3MDvPYXYulqtVgOCur1thzC3HOTosu0Dp0jDnHmHOMOceYc4w5x5hzjDnHmHOMOceYc4w5x5h7wRhz
# DATA qAvRhGb44wBa7FTBbhrs3O6tz82cZJTscj2RXorPL+PqJ1bLl4a/e8s0+6i7/SN+VDXcnc8Vl04rF0EMVc58MeJoxF21GJc3v5BX
# DATA d6ay9rxrB/Qzwd3hUorAYy6dLOnY9+b9nZ/51Wt+FdHRod2SAFpTmi+iUE3MWG6WFWiHYdhJwLvTzwCSJzIEidFe6oYH0oGM5FSe
# DATA iH3RJT7BmEkOMhqnGHe1WT/GiyWrZPFpmyd0OwVZfNjeDnL7uYgKIbimDO39nZ9tR9Q0iq/Uijf8nVwRm7641WP9aXewe2t7cGvX
# DATA r1SKr3y89R5VST5iyaEig5Thw/nU7cc0Zx1crxV3flqq7NAMrMN6Vtul3MdbRdzNj+lnBj+lGxdvupnWHMly1IDthGOtqg6cR7sc
# DATA v22knlGD//HlvyBjk5u4cm13WWFuRy9nC/EVv3qjqHOTQ735xU7h0zga0rMMLpRIq4/XlryyGw2jpKdEUf2qLkyclhWHiwAQPxhC
# DATA ZUJwAHieoYfbcxUmr2vFjl0tqPFwPTLZskORvMkFTiWR17MKev6VdSYjtzw0njSczzEOkjGkDh1r5QwtbqFD1mxFXenMvIsC1+eh
# DATA C5PH6GesOErY93WY+iEacBGWwTTqg2hOKcIpRaxXirCOKTq9CKcXcWK9iJU6pReiI3F3OkkbAO/a0pqeMrIbUYmrKGN0GTr2YqyI
# DATA jPtYrJg55XpcSnXr9f2m8zIXjNB7sXlDLZgr4foVevRqwGVF+glOljMPyQh7b6uR9zglfROMiVJ6JVXSrxSXSemXbSn9eqloa+n7
# DATA 1dVS+pZBg+hzxGliQrMqrlZZOf3MzVa+2UEsqOVzzG6Vi9r+WK2rX+F4VqrH31njMGtLwlzQ3tcHGCndfBDxljKKhRmElkO3yi8q
# DATA Z1ImFCYNnKZsuWnHx3wmZMrp3XQ846FQJiC3rMtzBXI+r72HcZNbvP3W9OrFvFQOPno00I6pm8i8OftTivdMy2UlHUF6MoUJeHaR
# DATA CO/AvydSN8pY0Za8rZxhNGY6NKGz7P5MJ89mEIQ/MrcoAV6qwqw9A8kZ1tNguAGLOWgGwSoNmqzojE0FW+R/LeeESQZm5g8YCfUK
# DATA Bfu29BBkQ8CO5Rs8++IWWQvDzUvcvOSYeUnG/nRTEzc1OX7G8VQl7jDGo4LrSCBz+qnK3RtmIiLAA9Z8Mm2NSi9IWOQKglOsOWZE
# DATA qHKinDYIxHFphNC0WMP85GIOvYBtNjb2W3i0tgEmfM0PRXguFMIsXKVo35QYqtCJmdIwo4uyJ/lsimju8W/T5JDG3CEzvSiB0lnk
# DATA FIRIpkd6oGUgPXcXySMd6KgXT+K9cTDioXoUwpBW8r7RmKXHJInZYW8SMFb53XgsyrpqrJuHmwoi2bL8JLVijlg4NO7I0LcdKAwy
# DATA tgmqjk1891idOgCKHPpwt4WfJliJXmDjReEhB2GApdbg21sX+6jDVt3ayM8bj5ICgxQQiHBiCMJQ8Z8Y0HObBeEU/kJrEqfKesKy
# DATA zWrvqWJpocsWPoHVawdSf9ek6TZ22A9jkFvnkyVmQpYbu6CqaCoymYV34d5Xb0a+ktnWA8FXIRskC/gHAHsReawlt1m2DUZNDpVo
# DATA KEkB8w7e23iaqPxQAUeUD7f346jDktSs0gaAgmQpDVAxE2MHkFob8Uk33p2yfErPsf4boYkoB7hMynScsaCeEa6OuzILgw7dYBB3
# DATA pHGj8PiyKStPH56Lu1341HXZaQ1rKcOcN5q2yEKxnmP9OW6EQQcWkDfmOiyVlcYuhhfzKz2Q2GnQIUs7oTa5Lon3gQZXcK8JBhEr
# DATA iSCUyQupZ4ig7UXdHaV1RM93p/3+oeKtqJiyGyfhiirpHmRIhawsKH3CQS9W6ojUQWInKBXxuId2KAWGPn4eUSuG6fNnTztamLOl
# DATA N1aDdqbzc206n5QV9pTVoe09/+thYQ8wEmjYJRtVUt/X08Kujpr0MyGpehxBIt33r1le5wkVyypknzdTbF5xfClSTLnfWM0bhcq7
# DATA 0MgIkhqRiFkT9213aDjSndit91i7RLhiNFVhfWKZNNH76Hfc80aUWs7oPSCZPYRdLjQyqjfpvTIzgU0ru9NjWHgRpMgO1U3X4/6q
# DATA 5in2MuxcVF+eWgTLHIxrMSFwxRqS84L+OCwwliEejVGjk9A0M1FwDsx0VbbZkGE/wF1k52a8rWRzQ7TY1kJnS5unkJJTUxYl1wbu
# DATA wjrbgq33vFl5KdbsIGwp8Wubava/zb6Z/Xv+6O9nPzBl7NvZ97PfMV2MPh393dGXsyc2Yezoa1xZBJz937g8+y09/A0jyr7x6MsT
# DATA uvgtXf4eZLLZbz2+5w/MOPsnue/oNwpk9gQkNXrB1/TvbxTIjOPzBHE6+gcw0Jh39rvZD/QD3f9HxzZ7VmxZaeRoeFp8nZesDHkT
# DATA 60A0hxN1cZ68xRTcBK0ecaRW/gFUFpkhL96jeJ+9PME49SpZJEQ0j7Uos7fmo+FwZrZNm3YUl00zW1IwF0c0E59KsvBydX3+dtlB
# DATA YO6+FyY0ArVlwOZCOme0mbiXRM8frhVZ+GNqgQObbVR45841u+1ZeufpzMDUAF40hpDOtM8UjtYh/sZpCuWeA/VEIih2zp27H9D9
# DATA omme05wKvd/FQEzY/tkHvNiji/0FntmGNXO1jbPY7J4W3WzDpDjOmbMGTmsNaKzZ6YyAF8KpdYkGwEWM/xsN/ycb/S9x8Jf6uZAT
# DATA FursqbSgiyCbLSSS6WaUVclitMA4k2Vlj6onauoNAT3lvLcePLh7P6cOlqqVYS4Z3jM6JvuBV3Y4GRih4ZRIaUpjVZba86DzVI+5
# DATA m+LNTFXwKK+hDJY1AJCyqA3MWWoEZAFno3HYgW8kaxTYxkCOmyk6Cw8GxrCtzAO2CsChEvNQkFMc/4Rek9LN2KmSHCZ8lFLd03J8
# DATA M8c3c3yzC+WbbTbWbDTxOZGBfLkW/2kM/nOz9x32zGHPHPbMYc8c9sxhzxz2zGHPHPbMYc8c9sxhzxz2zGHPHPbMYc8c9sxhzxz2
# DATA zGHPHPbMYc8c9sxhzxz2zGHPHPbMYc+uDvasWWnWaqfFnpW79W7rGcKeLaw/b4Q+48xVmceUMKFtVUqZw2J+rZTN9bKwnCTbG5mM
# DATA 6zTCatidwzeVG9WqoLrm8U0VyWIrHvJuiYewr9J4lOcPrZXSaFTmsXXLeGE1ixfmNxuGQZUhpP2k0mn49fJizWlUqOo0elLnrOQF
# DATA tVazHSzlp61LXklIaReUvJJF89o4efTQuSWvLIyvC0peWT19ouTRQ2dKXrlUuhKNpFxuXFwjKdf8MzSScqN45kZiJ+/cG0kmeSdu
# DATA JEjeWRuJnbxzbySZ5J24kSB5Z20kVb9xJRpJtVy5uEZCsThDI6nWa2duJHbyzr2RZJJ34kaC5J21kdjJO/dGkkneiRsJkne6RmID
# DATA W4sNr1Kt7ldqvXKzsp+v1AZ5v1nzKrX98nEA1dWN4DQ0TLZ0DQ2TjWaLhllu1UqN6mlomMUw6PoWDbNcCxsVQ8NstdudTtuiYfpV
# DATA +fliaZhqM6/M7ixnj1p2M3xMnrCTiW471Zq8xr5k20QmVMxfF++Z36qwuGTW4CWzQgNbZWTRLBOqWjBfG3KNV8+yj+lZ4PLNhund
# DATA NJvcGweDzBrdcclVzyxZnl+8Qa/UL+T54t2pF3HVDkl5kS9FJK6AhUCw1LCI+lTVLrtc0Gw24YE5GbyTPUZLUsVuwwXf8+J2oZXc
# DATA T0frdLROR+t0tE5H63S0TkfrdLROR+t0tE5H63S0TkfrPAda5yKacy9qKYAiVudgeio4pmZQ0ZXrfrHSqNZrNzNzFvUYHx7GYxpx
# DATA SIb5dIQr13w8WarcVGzM19UxdugHDCe9/qHhXDEikWJC9eoN7O/fLjEW8c3oVUEqvoNz5nJKedSfJh4Emz31In5WRWnV87e9UvWn
# DATA 5m2p0I7MSykP9kNGdW5THH6GNf6dZSHZLEPrnKkThHGCMBlBmMVDx04dxqnDnF4dZqWS8kWqxujOGnIQ0l5QXKzkgI02vPPGkpC5
# DATA OjpmlwE0lKGSQR8ykLEKB189BiSon8x080kG2QY3wlKQoG9xBPmmor7T4ARX0wTNcA6WoPqMsFmwZIRBUSfB2/6b6NXjgIhWcCYp
# DATA 9jWTmurxaSmdIBlibaAHgFdUTILtd4+Pr37ORNZcsGK6WaZvGFNtB3E7hVAiJEdSu4W6rlEUHldd0kBS8GR6yUS9flzMa2tivRLy
# DATA Z7oAPWXi8VAV8jMP/VtG+jMWYmh6P/RMVMeE5cHNo2PkdWAbcJEGA54D8PIMC8KouWabJlWsFs1QE+yNpOlNzjvoUeUj43C8F1qh
# DATA qdztdqmvbU3H8G3gOZpcjUMoNEUTLfCj/NUy80hYlpuVmKhKHYqBzDqYdj0reHfiAbvFqOvLKbGeYcfoP6WiS2oy15EngrHSRUpt
# DATA mRQyO6B4TcfsW1XiQxtQA583pRjHPHETgRUTAWfzvxA2/0lJJ1dFKdLeKbEeefJmxCOmqCXyejRE4oas2kNtaxCuZZ88PXnJZ0td
# DATA 7Th16bk9HhcBPlkU0Dxv+MkyHdKlAJRM2ektMVKRlwH+3oA9r02EpXewqufaO14V09oYGieU+1bkP8ZVRiw4CJCIaHwGEylzZW5u
# DATA gsO8n067NV7xrQfvvpPz7ty/n1PjsLQXHhaUljsgljIvEqHFEVRCA62kykqNVApG9jNK0nmDBttxA48mGLbXEBXvS2cgG97WwyJv
# DATA W5FQlVin6DaUQIdKHpVjxwmihHVC0PzCYRuKoMOQ4qf0WHNUe6m69vQym8izZlVZ16I5sx3IMVHXgrNiTetoK5giG9zqgGEo/gyB
# DATA kcLsF+17NqDHh0oSU8Wy4N3VnBrEnFfHdEcWeN0g6k/H62iW9yQYLFyt4lm+QBa43V87G9zZ4EttcFVJnCfeeeIz1t1K4/3q6Ldz
# DATA ncZIneKcA088hcYDL76aKMHGvZgHyaz4uHahz9PPpiPgBAvez7FH/NAgWuiOzrQNEZkBxmIjbWz87Uw0ZntnYyH3VLdAmie+3npZ
# DATA G373ccybGzb0KxIFwJYZh+oLXr5urMSJ9N6TMT6KMDde1RZnPdkb45jGYGrYvaU3fCBjehfU5hW3fAiTDakULW4Wm8at1/HO6/r9
# DATA MhjNR0MZqsqAMxYPv6lz6zW1OZFrcM7DsNKlvj+mMmPsJ1W1SYfvVGNEzpPBOKeltsG5A6Y46Um4HRWtFfF4NxhSnerYtqCJzO1U
# DATA An/ud4mCbboZ+4tKdBxCvJsXD7TldXxEfh6NJ1MoqrOUuBUHVcBs5nFtZUl57lPGcd9E5v0RK6qYG6iShxNWSR/x4EkZ1O/rqp5Y
# DATA 8bmuCuq6qnQruPTrsd/3tZ2X5r2YfEFnQIO+nuWkbB+tJK5I7UkvnvY73C7FnB3C8sPGc0ytRF1dCrjgsX1JFnA/PhxwEGSfg2cd
# DATA QBzekqEHi/7TuMUDp5KYnw6ZhahCWgcEH8YHSq9cm87BpKej/+GY5eyp3nssbiLObl5v0X5jdjqTNU7BBNrbjF6KOju+Bz8wIzW1
# DATA cYGEAmRR384TI5Dqh3Cw03AeDvW9HcV6TNcG1yXmXXFFq/QEIp4Pv7px7yvPOiKm1zNSrkIv7I9UfyYLnlZfxDL4NFDGGajCKAwe
# DATA oYSlx0Tdw5plJxzgBfYMS4EVKBSZDzIWHq3AnpopO8YGn5v1T9TPaLAhQ/z5su2/+OKTLz4ebr30V8/7f5T1Yf8hOoxoOAVUdXR4
# DATA 7u/A2mWtUvkrtW48969frFZLf1VM//urou/Xi7W/8oqXkQFTtDl6/V+9mP/9+Mc/vjcVQkSbOpCow+MMKsVWwnuR84z9SCuId+ed
# DATA t6nX4GVOat9xv8NL+PRAgcJ6SaRSyLbd48M2+vunZB/qz3HyEo9e6PT7UctTl+/SV33L2DyYTFvKP6Ov4EgWhgP9fUqmy0svfXjv
# DATA 9t27r9/DBuqtra2X+IzNS2qDZVf2VbOzaZsmk53wRjfZ2uHdjDgZsgUG33XqFa+D6nu93Y9oBrN18yXZat1NCsgHuPnuHw7b23go
# DATA 523RfL2xZe1A3WKnUB6h59Pc2trZ0f6lQvg4mmz7Ozdfmt/3mY0anyN7qB6iN1DveDDkN6cBhW3kVs77SEVm+bs/yb3ked7nEzlF
# DATA csPn7Q65QfD41WkXex/9WrlRyT0iK/N+tDcM+je27r/95t+8/c47W7lk0oniGx9t0XUaHrZyW6NohH/U90++2FHZozamhuMxDT2/
# DATA /KXeqJpwgPYFXiyXja+rs0T2EO9mTmvp5zsYCyaxOlah8l9Hgx98hQvqkF+Cg1F4/Y/k8FAhSu4H3fBtsov2cEgBtxeQX3ewkr2D
# DATA O+eueS97xWWXb/Fpm6Vp0FdUXA9gyGyr+M6/ke5PT23NB+V98RIq8Usv0RQabsqHTDfajobJiEbhh1LoPPnfuYEiRhbwCjouwQbg
# DATA DwW2JhJMoba38ls7+KEfDrflQUpI1S/hGp4chwXsJ+BtxNvjrY9u5//nIP+LYr75sHD9xn/Kf3JtK/tC/DcOMJX7ORL2Oop/e+vt
# DATA 4T5O+1g9CT+ztcPPqIF4l1t6JjE7OhFyC1eWbar5k4c4qUsxrXg/87ChV/2zPg4crhc+bpOtm8hEUsUA9ua4g94A/VGBdz9sq3ei
# DATA 6jzE/urtnZ1MniYU00kwbKMq8uM5D6cHTHaqqztU7Tx/o9xRU12FMQ3HKnb6+q6O50fFT+QHfSP2fMtNfChx6+0OFcuWejwc7kfj
# DATA eDhQe8Pt+2g614326N7Pv9iRK68P9+VIkJ3U+UoQ5LtUAz75vFb5gm42sdjRlcbKGuvlc9lj/bKjGs9ZMgmnoeWAC3/FZF06jWho
# DATA 50D6isVi5PtzOHrLkdwiOw9PSzB8YTx/4XGxOHdpd0vtWZFr6fuWJ+uDYTIdYbii2YUVTZUo/MenPR9SyqSn4B2D2/SanOfvzCdm
# DATA eWt9+InVbD/5GT2JU6vHxUxnuF196DkrZpzlBRoew2FHHUA17XU62EYh45YCTTaoe+Nzfih7rENQ9vDTKPlStbZB833disayJvwT
# DATA rC3BseENFMfrtbj9CKdr8A9VPnpwfMjTp5zMl9tcH3GSAQWHTllgemT6F1SQ2IFFfa+i5cGWwZyW6X1qkeim0M/gktIzf/igWTIU
# DATA 08WkF2D/lTRX0/vtUmSHIV8UR5YyXQoPQtguwfjwNRYWjMeHLGwXPd7dohcPg/YUB8rNSI7Om6aqHX1zmoFUag+VFcO9qrllx7vu
# DATA bdk1zTyifeYxupM4KYAQtq3DyeHK+w8/vPf+e+/8rfdL+Xbn3uu3H+gvr/9Pd97JecUYSA8TJqeOfu52OLT0FdQ9HUjkqbmFwSBb
# DATA G+WaGijRDgufUsFtqypzjZtm+pKJnXDOaMVT27WsxAIV2PZHmdvw31aHawm6S3kKn/Li3sVHk+uFNNd3cdgL1mUBf1VoQOqFj3OL
# DATA Qefzqkpw6Lq/uoGnzTd+mzGn5eU0zc53xvFo9zYsrmXhJnqJhuzT3WFM7znIY+YbASSTSChUcnmU3Bb3aKYgd5YGiFhSFcGT2ubV
# DATA oehWg+8wU/SAj5/xRRnY2WA/ycFZMJmOw4eyhXL3wXiqDl7rj2J97paLOVk35es72YK0WowqVG1EwU812s7evtlwpcOc6wFXttDN
# DATA ukm2xLyIfWITu5cU+0JZ9PP10ap+bJRJpgeTSdDu2XH9ZLHUlv23aZ77azNdnczLGtib5/fHnc/9XFUsA7ahYXcOJ9vqm7KTb5wg
# DATA b61JpkRqIXtZDiB9ifm1iy0f/bnugaJtMnYxGmuKaDyQ8qFhrB1mi8eTbNq1nn7t9Z+/98E77xxbcvQkzZKWPZmWV1UX1xsQcNhR
# DATA MwCMRNuqGvOkCD23nmEXbo/32Kt/l39RRSe34Szfw0D9TnOAvDK6KU1674VVMVY9wyb80ifoNthi6kH+B48mKhKZDpvPbWynkxnc
# DATA V1DxyXnyjScYypp9DAyn9zr/AyFWE9BP1Ih//bVXPZ52JowGVV2t7bAueO9j0A48Rvd42L00hJey7dH4FIzIqJkzRO6zc/91zMK2
# DATA 3ouxjzutkW3jQ2/x9W40HoSdLZQRVbSHD2EOPCT7bdfbevgQJfbw4ZZEWorviroSxzjFPggvwu23mf+vVC/Rr3P+v2LR953/7zL+
# DATA +8mPrk+T8fVWNLxOpoM3Opz04mH5pR//+Mcs3CG8Wiy+yMIY1hiw4ovlingUauit3sB1T5tRHs+2+n3qFtZ4BbFMUavob9jTpD/3
# DATA ggS+Qf01gj7Y2HICnt6fKCuI5mtvOon65hvPIcy3pL/aC0n5YRySwdj2R877Jye9scDwzAVqbxnnJcd+Ou5T5KUT1UmgazwPpD6G
# DATA 11E8mchPJdtl9EwHUjVCUH7ftvs6WNc0/fFah1xEpmDYaMeKyjj8NFRLgcgbmYAmXG76vR+M9sZBJ/w5hA/0ixfjYoYoyiYZubCh
# DATA bJumSUnqOZKedklC9G3qUZbxQZHq52Twtxw3POHhOyznDU9CsUF0izdUbe3o8GSSMWK3qfIAYMPPrsxk5B0THIyZ6LkUB61nuvJT
# DATA IUoeJocD7JfZtuxKTubW7P+cfePN/jB7MvvL7Nujr47+efZb+vzN7M/e0d/Rhz/O/uQd/cPsm6Mv6dofvKOvZt/O/ky3/DD7E92O
# DATA H76afXf09dF/pZ/46T/h6w0P8whY9hIDNTyq6Mi5x8IARv22fEmUDcjz2Yexbfnx0umu9pd0V/lEQjI9JJ8708Eo0b+FQ6xzPgyS
# DATA dhSJfYItZxhrd0t6siY+mU6OJ8es7qQmvINH6D5GZpZbSKe5ZFpQ7HczKVpiP8xNMfESmloiWtkCx9L8AWaQuzx7XDX1REjtHtWA
# DATA bTUJRTSH8faOVIud1fNU5OLSn7v9KZRoFl6Dbcrzb0nvirG8wCAyLVol5Wz7fOgeztAfkXFBM7RsSsyU/2G3Y83oM/mppvX3XrOn
# DATA 9a+9fe/1Ow/ev/e32SgvTLMz6bDfln1uqQ2unmVM/JJnF56RxKLlFbgCJ5wpOwtlNx1yG+QfVQOXtWXloDJucXinlCIbXFDlFQ7v
# DATA 7VdupM6zTzLf8p98XszV/C+s33de+biwc01d+OTzUq5WxjzIfrXVLfz32XfU/P8HNfJfoYP4PbX4P1MX8L03+3fuCWZ/oS7hB/rx
# DATA B7oRvcGTHF2jK1/StSfe7Fvc8TV9/ta4sbkrFEdhH3Io2zoTaKAyOyIfYvjQrRcuMysr1ZRuznepAv5oCztGkxvXr6PvUflqAkBT
# DATA vx6Mouv0rq1PludzsVpcyIb/dfZ7dH3Uyz1B50cdoiSPUkp5wl0mpf9b/IYO8R85M/6M/KKvs+9n31OX+I3xddM0lf3AGW9p7v9n
# DATA 792b2zqufNHzNz/FtpM7G5AA8KmHocAOJdE2x3rwkpQ9GYpBgcQmiRgEEGxAEofGlBNPJjk3rqQylbp1a6pm5qTu/QCKEk0UJ3a+
# DATA gvUVzie5vR7dvfqxAVCxM+femZwzFrF3736uXr16PX4rdfTZy8m3GqyDxuJl+L0ya32gNy9gdV5Aw9D+M+jm03m7b1k8nQUvf/7y
# DATA h8DWzeKxjkBosFH7Qhps7KjU740Qowf/DS7napz0gonAsfiYNfR2j1Pl3vX6vqxOz9YZXeClrja2lK+8kL8XV3uN9eNvyb3vLu5f
# DATA LpfUZly0e6/W/PuqenqpvPhWysreQD1OFYIbXw9AnY5Rmaxm9zytwcW+Vksn5AFsX+Eneyv7mpLUrJVnDN0fb93Z2kQ8GPlRtbST
# DATA 4HewmV/+4ss/ViwH0Lsdd/5TVfgpVKSKKc7w5TPgAcwfVOV6rv/w8lNFYV8AeQLlqt8/F7NKQIaxnUxjXd6HnazHLacQvuz0mFCn
# DATA T8KMvYAT8ge1tdSSJzio37Gwo3r88lMl5cgesyKKDQ2AbCi5Hb2NsTka1sU43YW2vlnW6cPloQDXJRXgDE6MpeEX2rNUEdiMSJi8
# DATA AvCVYbBAy4os4TmaP1Qx/LfRCDn0kX7JhfPwUPoVDePlJ5FV+/zlJ2pOkIzhWPot0tantG/j5xeeTjecd4qM1YQ9p4mEqgOSfflp
# DATA QiXgoaEEXm7sdmy11S21NOp/mPXc9S02YCt28bA2/bfiCrJKX6Snnn8CnF2NbH1rs2o34xwEwSMqpetbW82t+9u7jdWl5aWHve2N
# DATA u/fWP1h/f6O5tX5v407zwfadBqexQen4cetRVl8F3Ide6uzC1H6pOtPcvf/exj00VuAgSBTfvLe7sX1v/U7zrz/Ybe5s3Nre2MUi
# DATA fP+tYdHmSfaktArSu1v/w97u9oOd3ebW9v2/+U5j+WHv7vr2395cv9e8s/HO+q3vNO9s3nuvuXFv/eadjdsNxJpFQw2tFtxcfSks
# DATA tkKoq2cNMtxvGNpWC2h4eIPKkKUK9evqlSurV4Il+jfinZbZEGm+/ClRmKJgVRe8pO/dRbEN6N6TQzCq8+YZBUuEe4aYQFhcmSIN
# DATA KoqCA1F1GYSEzxThfK76/Rx4zh9f/pyFQX7zVOtaIoIf91eY+ErWQl93RY3zSWgsN4WnuQjgauztO/I5mL7jZm80YR8aeLpphmzb
# DATA vT311T6C2eF3hSxfu7U22dhWEra1QZYNc3XHeZQNhx11p09TqwshFElUfWjLbR88izuHFFiA+BXGZ1bz0OQgAwdi0oKgkALq4IY/
# DATA a+D0Gs7cPWrnLljRjEBKFcCJrL5J3RsP9xu1a+bHa2HZ4OT6HTJZdS4pylE85zmR/C++/CVyVngEvBZY8W9BFaG2ghJAoNKqLv3y
# DATA Zw6rdo5jXATqAz7l+cvDeeAR72QjMKHnkcnIiZaYEnkz6QrDczlBofFzlGt+D50D6cE7VD7nAcE/6jf7AYCYCftIbXglX6gDDj5S
# DATA 1cFpBRP23C5JfN7ZraO4b/PMPB8Fn6m+/IzODe5EMCw6gf0FYFFcd6IMlLMcXNR6oPHqAOquKaj4WHCJN0TdMBrFUpxv7KW313fX
# DATA b67vbMBplO6Xa/pbaZQpvZedoc6ukgTaR689Y13lFdevogetWisg0z/gygHrRmb4nAQQkNHgoZWlaUGVZKlY5+8Sp+NWtuJ+6D/N
# DATA ddlcPPAWKRgk8BJYf+QpzjaFJ8bvClfE2wX4mKugJxCIk8ndsE3uJKpcJ8cJAe2c59VANidrlNbGZrC0ZcVt3VPDE9sXxkIKJSVN
# DATA o2UfRlUS5effs+Vah5A8AwMrTm/hjikcEhoPux2E/1Gzj3/qpaEALHiCHda9p56t00f6YCp7akz8jNSYk1hjYNwEVVzJnzb06UrL
# DATA tS5dseH+p/vjHlpsh6B+k8OF6B+mCdBVieGo5ziYdHNrnSqAi+g73f5Bq7u59eiqfuj1Wg3O0LD6XM8YS/fmse5SOPFM4QBVzgG9
# DATA rGSEpATlMk6HJi+pWMYLDBSpjXtK6C5d0hWRbQB8vOBI4/2DCmMsLnkX14SKhGJlkN3F8cMKmeQPSDGm7gmfodL8RfR4wBd0CtzQ
# DATA ctQzZLGf4vVOcoiE9BPPhVZNHAjOttczEjskeAZe/YSGDqqp+AXIr0WnQwF3E+eA7pbktNztV2a0bmdVOSpgpu053AXFwVVLvvwl
# DATA nbzPsOs/wRe/57H+jlf197gSeH+5BTcMM657G7sf3N9+z5OXYlOs03X0ebz8O0fnyhIXL4PvLAmOhyRCN+WJ5wn2LBTneFwFLVmZ
# DATA JTSYQERWOfiCBPTCj9A/tr4QeA2dTxzubbSCEVE79GrF0sT6Qj7Aa/9PCd7D6Xr63Bhypeuno7IxtyiUpD7GO++L5L2N7zTeX7/z
# DATA YEPrSdQDz1MHbwIm/7W8FJC+EmLoMb8uXAyizkaqhinDiPb8czSy/RaFrS9IK/EDvKiLyxXrZkmbAxev36dzXErQ1VWPhtid4zbm
# DATA 3ldsT6dOsHdNVX/+H3ztQ20pTa1YL3zqDUB9/SNz8dYe9apn0nCqYyqsQXVhql+0473Nl2/XtV3cZEHIhWn8HbK4H2sdUcDHiB/D
# DATA mL6goatB/Txyq7XbFixlzfyktXLlqhxNu3MM0YwN7SFQ4yJl62Ur7MJoCUuHB3E7IGyyw5Nx70PYZChGd1unB+1WXVv0MBeDiDso
# DATA V5KD1NenU49qFKNcwvqccfH7k+wJ/WVsNRSJ2oSBqCPVeu7y5b3fH4VevWw161KyEmJ5A5JbUWcLTs0wErAH4xk9AJM1fKB+wgk2
# DATA sJbEnXfX1cztPLi7Y7kuaBkHjpV7jggR0qBRzWXbGezmXAoQJBprJEfrCRL6M9qjRFBqI5jDmkyxMNxFOQ6IhiAfYod8ypfTJEkv
# DATA Uw8vo8O/10u9Jo8QjaBJS2PnvUKnSA+M3SlFx81eJnQQ14KUuV8M+49RFAz6Lr0YyqQ2QUdoKXUXmkrUOrSqR+j7Wk6Skrc6ZXDf
# DATA 6z8uNpRoMwCK8dDtqERTuHKaSX0hZBg8Llht/PJHcIJ8orjWHwW7xaSMDZzBxZgdAq3AMVLUL5is1dOAWQCBaztHdCz/7PeSJTTq
# DATA JSj6p1FhkXpFjA6nEQVsPTbNFRj0Sp331lu8RnHYNXC7YC/hUeY/1K7euXnCso1T0EgrhmRR7URUK6UO6gd2MdUKMHT50EbWrlMJ
# DATA Oh+ASsvf0Q96H/YgWt/AvvIXqRdcxOP+VsMnMUFeqGrXi+GuADzSK0Bnua80wUnTJx3tr3Aey/HpwZFxjD58gndDMZTi4d9DuBN4
# DATA xR2geUjd5dbnQ6qTw1chd8Sw1CGG2UHuDWgNGE+DFe3p5UWEuXS/XI5XKYbrUUjZ3teiX+JRoBUF0IM9GTLC0wZ0dtRRPRuiCy9X
# DATA vU/Rn9Aqsn3trmGD57hLPAbulrMS5psiqpzyrWCJvc4RiQRiIub50p8N0HHscRaRlAxxmJYGLyHUyB4lHaHRU3kcQ9ZO9x3uqj8g
# DATA OgLiQFXQdp/yB/oyhDtsjONFEqgO+QOPdufbUP8PH6jMkv9Bca7fKKFYXZVf/qPlYqSqVMwc78pKOlPXURBNAz6OPNBwSBKd3SvW
# DATA wDkFXRMIc3s8KN0gMsnSWwd5vwv51MQE8Zem3kV4sDDXIaEk8n73EWYKypvDrNsadR5lzVFfxkmBIOCURZNqGGrliPRVI61Mked/
# DATA ygKxdQAkIf4ZWFhxZlGRAdZ7vIx/+Rs4d+jW8hTn+5kwI+rB6k2DzCo8Dmd3GI+un6u61W0d7/g/AHZa3GFXTHfnaoEpoJeNR8MW
# DATA AEkQJWiNhJJrDZYMoAjB/FvbDKAJHvcgxJfyKHVbZ9kwTyCTa9I6GgGOeb+HCWTRT/QGg7VQEDqhrZiGjKUm5mBj+Zs+MfV3tbPW
# DATA aVcepfYFPaewkGrhd4Xv1ev9kIgtss5iYvTq/kYoXOKI72lUv8qtuftSLIS9BgrKQl0irtCM2gMPQV59DAVRHfXCtxV/uu7Gb+O4
# DATA 7H0UNtx5qtGT0npyPrGaEG1zuL8zzeTg9gK9U/2Z5deFku1TlGhf4O4Eqda4uWudH0obsE1+xI4ifwQ1wzNj5GEDxbMCfkuWNrq+
# DATA /xZ1bqS2RF783FFEuJ4wdrFidlEGLdI7L7hHslQWv6KIw5PKTTs5F5ybA59vsSMcO5l8I2FUW8JlYqChTq+Kzq5mehnbS93nHxGI
# DATA Ur/bNqhNSE4L/pk6ywk7ekkBoR7VDv8ACuWXP9QdqAZ3S4q+1/KEbpVdqO3+5RnFQnryIuLmXmrmHOxplnPyqKg1pxTImiAb2sZc
# DATA rwiLOmDkEfSPWF2dfzacY6d4LrSqQfBSLRN5PbBNGy/6QvZDkhM8lmKTVRI6yrVQ0qrPEZ2oydiI2+hvgjAWjphXrCyd4ahROGXG
# DATA S1kjUZu95bbsD0KXj0oz8mX82qtL4E2FWqI3/nxd5BIcDnKOm6+7lqbnqN3A/EvqbEAc76ykgzREIGfXYg2wCcmoj/XageofrkPS
# DATA 2nSOJ9gRC3OVpAlgClq9M8FJgWIFOqlfqhH/Gk0fZDR6qt1Uk1B8ehZqo3RCUJd4zeae4xKAUZ9kpdXkAgH8hTcBuTvst1HScV/H
# DATA iceWwZnSWzvsclSZsmWHL67BusMULKljffCTjIC2CUZ7fCp1QnImkbWKrrnGeF1wFuucv8fs8wMAhy01cydK1LT1yE4OO6ct9KEu
# DATA FrBE97i4d0PUlbAlcTr9vsKsA7Zhq5eMWTmjj1tkuq6XgGboss+Uu8dfbjc+ijYjPZODK46YArJzI5f4H3v3es2RkeO654ciekjs
# DATA EAMAsIr+d25DpJu27Wst+L37tzeaO7vruxsmHmZzYwd3LDNRhAeCE5Y7Y8eFSvYi5jpjeShvk5sKOLVa4oDzaXMo0oNjnzY2Kt98
# DATA KeLEOFzmtJMDWLUbFUaqvjxuYOTvzYXE4xscqwQT6dljuFcaFMZE40k7SDh1pNaPDr6BM/BXyVL/2rVr9kZsZlkGiG9nhCLByMHZ
# DATA o05/nCebd9ff2agk45wSI4A/4ONMpIvujVj3pzbLANAwRY2EdJd8f9wftZLvKZKAgx0X8jHGhQ8zNbXjDKPPO4haBNm72nyLxbCM
# DATA 8cCGm3MwIrGAirfz0J1w392j+n7mlpTaQXcy8SY9/w1QH6T4lVpM7lnRAmG5SnBnMz603VavScCSoFdusjRfoqFVaJYh5v/wpINp
# DATA 4IUrJ2OOMENoN4CkteKAfwgVZZOqxBdSrUC3B5trQntQmZBXtQ2BCgSredwBnDZc08etYdvqE8D2W6wSJrU6BpvwcKaVCwSPf0IX
# DATA DKnw+QNZRylS7Kk28iYopT1Xl89PyDPG0xKhn4hVj/+swKfQs/jyZGskLAdCLoYUp/gwJXsGJpx/BLBYHz38ZgQaTnrPO84lpFqE
# DATA fr348ndkxQYllJKo0ZD0SWQq+MICF2+MIIkN7REFJmO+d7NU/LBw9PzeHX/MS/1y6a36wxr9WT5frlCwH309z6C1+yc5I/0AzRfx
# DATA oZKZKRyfpq2mHahLbsFYgy/Y39A9IsJJ8b97xdnxqynPa1AkM4+cKdfpNyJ9M3YJOq2RAZ89ZhLFc5W0WwKPBnWPH5QQFMxxS6+p
# DATA IwnioPaW9pNLyVp5r77miWlQcTArsCfozdTx/Yq9IuCa/RRJmJeb443MyEBv9FvSJvHAwfdjmgXyBuntgVP8u+EYiqR+RJvJ8UL+
# DATA LSv2X1BAOml8NWVZLOjc3T7yDRdWR2DT+8Alw8g3OsuOX5Sfr8svKkEL1prk06koJHxWMPeA7CFzMqdOxiZS71zXzt6Z3wo7S07Z
# DATA ATYo2LW5A/ye9YcwrppON7z20fCnpsYpZG6u/qf+xvVnzk7KBQYp+xoshV+Vj45JCyoWY/62+FvjdgTToJ+ZGRCFwiEJP+SASmMt
# DATA XcAvxfFuoFjtf0Qd4g8oNtPjT4EB57mJJ/Q5F+VWgP5igg5n+8GTHRKvAKrY3TzOS7J9syRGTmtKJqKCRkBD726rSe309Gz5u0W+
# DATA M5Wq56aXBbMczOe/qvmhKTDer3/AwMJfB5EcXyBL+gT/+8Mvn7GMc9G5HAzQq2KPkp2wb3qjYXuOjnuBzZspwolkB/qjCi358W9D
# DATA 2ILiCqmNvwnm5n+oIf0agyufvvzZy//OzFvPjw5piGrd/kRxLaoClhrAdfqHSLGfqJqeh2LUZybmhQFeGgVRY+xiv7XFAYMCXJYF
# DATA hdUVrX+mqlDtvLb0xlU9K4cnRDfYDvnXkd3tISKrPUSvFYRT3Q9n5Z+cERcQRVSb/QJPPnRGxAdiDEV6e3axmKKcN7rvwksUe0c6
# DATA cXVR1439KCwBKSNRc78iOR+7pM3QWf6LiNL1RWw9L58znX0c6DED1qVVmUa3pTMD8NjpuTN87FgluB3l2QY4+W4hmmS5bKz/KJ+B
# DATA KAZO0zUAPfowO8tLe5e4Hm5iX35Sy56MQBU8n31Z+/JJ9btnvTAXaai9HribzW1cn+PgCFXH8UA701Ot9z4n0wi6oZL1DzzCSJlf
# DATA j/i6BZ03Hsqa5UOqd5wIx/6c1hQfSO3c6FRNFHbjX7KBQumvcuxsMa5Grn+t3RdUmj7VKKWEQe3OqvZXJjkdi5PScooHPo3Yut3P
# DATA Bf58EcsPLqgB2y208SJWS3SRp7jAmM7iKkmrr3RwsZ4xNFhnJa02R3pqxSnf3X3UaPnr3Ql2BygZCoJarA940Xw5Hmdf175Q/INd
# DATA MQF7rtbOsgH8wYoq4SloBSo42dOK5vIcLQ7a4dcawcMiV5wC/4Cfayf5z9GsBoc7IlMkECul5uw34IyD4aI2RPzlJ/polxgJQhiM
# DATA OMHEpTa9+Rt6VvbsBt/HsVvQivjW4uJBUIwbgCJFlT8as0TRae+I20W0kh0dZaggVJ0vac3hLHY1z4hMxdPGVKzvgR+/1+NBOc/4
# DATA sBauvr1bPC0aLoJWw9qa7tEA6bkTZx2GIFGhIAbJqRfGWopE77sMnYt7iADOdFIR6l2nb602NV4LMGpmFEqbSgKuQirCNB5s2mjg
# DATA FaWQeV/g2oEqkj9SRAoQm4124kg1DrmJgXoIGOFw32mG5dJX1JdqmCn674AACsTrrShnz9ARpbwY38bF2Fvarw0NWhE+qS4b/KK6
# DATA LiOXQ7SFaEjq1+h4SEDi+u/vMxx6u4OP1ZpCMgDABFcyyhN0lGu12/hECWTZUefDNGqd/PLfCncubPafKOoHwfTHGKul1uczigLV
# DATA GqqEdtAL2Ci4RTAADcohmNbH6EH5M3ln+kQsDK/DHk8gRHLhX36B2qA/KKUH404XEmmgEUHYfHZPOjmzEMAJARNCH+HqwMUJkwMY
# DATA Fw94PRz0u2TihhNTywqiviHkQ816QB8ETMw2KMgr0FM9AgjOLgTvqAp7mPjAxI8BXLE6EGvhCCXEP4zz/NKlWMCjL33ZBBRwhorr
# DATA Up0vbwaUMAX9fvrNb+rYZEOi8pSJcV15fhhtB3RKmKVkF8OK8Sa/H+szpwJRZQnmStbDTqb0mRs3i4pxOimEOpzEAt272HcLbkC9
# DATA kJPDToeh8ppzFR69UcZQPFFT1jI8I5zC/4udEGbtCufcmByHyB11yc17O7vr925tNHe/s7UBywrcTO0QZGSE09snsP3Dk6w97mbD
# DATA dOJrDel/pYN+vzuD9JgLkyTszKfmz41GUlSF4UHlgg6ImVfzwbpRaEn9EpuQdiG1pQm/7By2PE+gR/gKj10j5NjY2qdkwPsd4tQ9
# DATA V2LpCw4Pdrynph++BGuL2+Jykt4IbSOh1tUJHiUzmXGmfVZsRjX+68Ya7LpohfygLjLfoEwZ4S4eDXfNke0QsdWfCfkSvnC0ZfBg
# DATA blXZbMHzi5jg+TyOSYNm5s84Rn+GcD2Fdc9i/zMYOV3FDrstuos5LU5lDWpGzXeSoWOeWH4R20OvIRBOXGyZPkfPnBuLBjMUURSh
# DATA bd6adn8DaxMBrrihCfyPfCtG4+DnWuoByx8B812Q4j2qP3ensZ4gv4kd/hM3kMK9HOMtV2KZmvgpYHQN7cARmvcapA2vJFI32tjD
# DATA yzyp/sr75qVVITZkAZF5KiJ3Cx9khLcDdPXA8Ci/3IViD1Qplg0KC24RoyekE6vvLKjL3/IFX2wZ6d67d9rezzS/Y9Tv9UnV/L02
# DATA qa6ZH6vqxfU3Wgf7zhP99zL5yZnG4myGUD2mwnyGgRFPk4udD8+R/T8lx4gfAx6KdgWweOqfBhESewULAIKwHZYMnTg3nhL1ZBmi
# DATA d4z6v+77jaIsQZ6brHFiGnQzvZiATnCCMn+rj0mzhoopq8qiDFHg4FXXehYd7aue0KigW7xroRT/WXHP6h3reRXdChPtizVTi4+a
# DATA cA2layBR8GcQ1FFoCRFAvHjRjPniS7dNQn+8PtmlP65O/pYd9B/q2GbsFlxyPQBwk4wn1GdHwll1WJYfMO1HfcWDvQqewrcU/xo0
# DATA b2NaA1hl23EPEsk90h2woy/gRDH6DHQEixly6uo8UHfnX+PxoI8P3Fesf7WY1NWqDPAJoYQKV9h2H3xlZG6lPKKQdic+CCDMLc7H
# DATA I04zEnMYBEdCS5Lwy/N2QmASjOA073Ifcm1OT7zCSJk/gfMOWNkKj9y4Fjs0OUInZ4UDlURJGsp+0SeBr7RrbDAzchgAVLIS22vF
# DATA VWYXvowAsM4zQV9QAA06dbGw9JnUbE8xW0sn9b1L1DHLdZXMcMkOlrku2pXC8Evhtx5EH5nsq8WGBBs/EWIAwY7gKmYE4LjYQNqf
# DATA wbOMkKcDu0iymZ9s/zCp+gz+DecNeEbn8JQFYH+xZ1DcMgknCBEh6k1A92lnVLQl2fzRdEGGpu/iV90S88RaYB1elIU2OEcC1wIC
# DATA qs8dNxsnHbJUB9GaYZAHdUpY+vGBtfTTz/lZ0yzz/jPDvQhqrpA6HFQd65aOE+U6pM+2oRf6j8sMPKHruC1hictjUSbaXMe8ErE5
# DATA 8g+KfUylEtMb3cIp8rSvda+nrZ6SwNsJqD1E3jh22qdGwHURkpnDv9qNXLqGxyT3OT0GL4RMrqmGfykBApK3X8SJTQja9OgiGOZ/
# DATA wZ3LGncNWMZCt2uLtQeUps4CW6tgouR6/gy9bAlDjTyNp7DM6bNGu8rcT6CC0BlPCCYx6T3IwS1d7nw3M+9Idpxt9x3BV9dyAe90
# DATA AEpGB3vGhYBLnK/Bm00nsU7EbMy0bI6OCD7b/5oMHBHAfMV3cC9NYpxPOwBoTPgMqs+aEMjVJPakA7lKHOwCzOpCofcu0hj948CM
# DATA 9Sx8OLRhNoRuz8VP4c3gR+2RzE29oQB8rsbGmBZBJIVbnsrMkmB1KSt371vwJC2rzx+0GUTTmRA6nJVIzKYPQOUjBNmhz0IJEqAD
# DATA X2eHgyDTOVhngEikblSuZOLy0WDQkeFO3Z56WaXr8X6RcBUS4nyho/9Zw0aLaYbCRlm53UJ66GZgKe4/7kHKxl5rkJ/0R6HxW2I+
# DATA p4/63fGpPm6sO9XobAAqpvSg02ujuYw6XZf5BsHQT+tUT9yhsdD2SqHrxG/tpyARvpIuLnE9besu+zEOuFgOabLukajUyNEfE5dt
# DATA RMPgvWuiH6ROw5uH0didXBZc2qCJ/rmacr8jMVxB+lUWR5bGJKVf+hhsjikLqA6C0r6Uw6ybtfKMc1bXF2Y6Xnrgsm8ma0uBptHc
# DATA rXuKcIedQ+MQqvZw/1FGeSQVYZPinrvgu4FOzzzzxsRGruFPE73GbZaLe6XjzSjCzMSW8YdOdJmr+4LPLielpUo5uZSU1pIqX/zU
# DATA 83Iw0WhLKcngypkxnH7YZjCElD1dKnYwxjFF+8kEnkYLrquSg+08ah0jIinXURsKcOd66gm3GkMZPJoomZX6vB4CKXNlQVctNcxe
# DATA x4VCxNS0hNZnruuyqqusqqiWHgWPy2/hi7fqrdP21bWPWsPTq2vqIZ4Txx4ok50djTxqQPKtvqgisFaDl/76jwcERFyylbvZcO1z
# DATA mfqvlB6fHA5rnb7NI7VIXl3mV0hrfGw0GUDdenMacco0bQeKKBUNn2BjPhIWEhcXw3Q7dGFb8Hxmzq3HmfFBwz+qg2H/yZn3s0qX
# DATA +qF0UBPubaGrm/VwI6e3SUCNFk1sbq8acLDAaNT5HDHiDjjCs93BlMG6o64baPh2EVun+XcE4yOoELAUW0mJ1eVab67JyEhR8Ar/
# DATA dc1islikD7GOVaK9jZb0moJzSkk0Ti+dvk3kppFXahoxZOiAP+gOSpldeBJ5m7RycNDzT8DchzQgScnGTvNvPp4E0EHeKJWdpNNN
# DATA AUcbnrRuvTJTR9Pm8y7+zrSvj2qL/mEkbtEBRhKxYq9oJEAZuUgo93QHeKNEMD0x82wVuaYnkXdyCuOQDXwkDD9kcAzr1/+kaumV
# DATA Z8nPWCW2KFUReIU7qMKwF6lcaIeSFOb7Afpj1+K6rMsYwMTVKZiY2IemVGoEE8vNB51eD+zRUZJi1m6n1WHsfMDPcXIVDJLjvPZi
# DATA +A26Z/vzjNa8mS8uVq6xHwuvChbGw8NnGuxYvimEVi4Vx/ZK9xD9tKyPQB6Guq4QZnhQsdPrzuwTPbehDzR2ecRPQi0etlyPOKzP
# DATA RTCFrZYjVHRxSpq+Zah/fpTVnJRzRL5sxK+djIlCo9kGT/BuJCMeZwX0XW2tBy19SIXvxP1yWVqSUoQaa43cEWpaj5M7ceBxryNt
# DATA vS377qGR+mzZSEhToilDR4h71BFPYOYtqU+Y50wFdXdWNok01FnOEladuz4JhdI54ivmItdYB5yJvRBden3B3ndxG8s16A+PMVGJ
# DATA pa8a3cJcUJfppG7q7kQu6vplOXR797fIhbYHhXxWLFrZiSKgXoXd5PWlHJifMzGlcBiVQAoJhanUQUehjDgMgvIcXSqfKrmPlBCu
# DATA gFgKB1UJJJtQWHPbc70TMGb/M2wRZamiqFeaIY8ujKfBLI0K/xvgdOkafJ9X/fxNHksYJDVsddSKPKBm36dWEUuZXV9dPBnpo62z
# DATA 2UPWtv9Ojsb1uKvrU/yOpkB9WGHnJDQu6bdEKZ67gYYwlgZg42Xk21gMApOZroo11MRUUlOtMTHjyOJXbhqBxbLfGl0wMFVZpe6i
# DATA LamEzhMH7/pi8L6FmPItHTYZ15pGUQvYA55gC74GVILUc+C4EPoCdS7A8oj6WRi8oG635Ln3BF4OM2H1wT0niGF9+TOIZNPJ5C3G
# DATA LL0RKEzW4MPEVoSm4DmW1C+ESSpN6Zjc5ev000QURoBpIFBvHSlHSe3IXDDO1Xl1cJZkrWG3gzIW8+Kczuis1RbV9RHtcaDu8K0R
# DATA Izh2VOWd00x9dQrScX7Savcfu3iztRBmwfUbXfyP9BpdnOEzavr8v6TL6Bw0ZwbATqN2ETyf0cWYx6gLSyqhSdiF1N0NNR0g7NZV
# DATA j8DuuvAGMTetegDdYK8VciOxT3K/p+5gXT/DQ4w0HG2B/tDtj62vuEe0/GH9CTFgRPGGg9qDVCKnFZHrQMelGKYM8SgckPvvxk9Q
# DATA BFV/4eRq+zk9uxhVmPG9MtILM/SIodsVGCKJoYTv4hSAB30guk6xwVM4Q0IkIVlUPraFbQWxWv+SwBF8vMMhqBlgMYCYqxmgobhu
# DATA SFFUJyKdLwQmTjF8yhQgCDcC8Lk7AF/2q0fhIRzxLuoJgRx6agkPT0Rc2O0NLmwqlujNbyxaxmuuZHdakVJawFZQTTFZ2fbVT/wc
# DATA w2gynlGXcOdpjKZXyh8yJXeI51GunfimsLQbCP5FeePU+fc79fT3On7uC5LBPCBNfGSRcp2kH77HcK+dPakYSTBD02DLIFTPhM2J
# DATA ZcN5M7l+CXLg4H+mOIZb2Ch0+X7x8ic6B+yvaazqgZu+Fl1wwHgTQcnRuTPqbi8riU5HUU/ClBmcoQ4mAUqekkVlqX91aWlSOHAP
# DATA tUP1SatEEcXbmxIJ6l1JyJuiETjglyN+xNGcGhWdnqo41YSMeMElN/oNVZN0mtBkOts15YhdT7jCyTRXCimJNvW5ZAHp6FwSmUAR
# DATA P12Juw0nVcZMnqcduGJmDfSiFJaAumUKwkhRjznygb3UxM/xX0QKTrRYgTelleU3DEtWtzOQ5vMEeE0C6b3O9K2U0MhbQ1A2Ys5U
# DATA QnPHSkVdMPu1ZAMTiIGwoD7LEfQdPcG6bYa0HgBgBzbCEgV6dI9qcZj1UN6a5d0u90JcDmUE7a/kxuXftnxZVSP+l4MSIdT//P75
# DATA Rpb6yvyT4l7/IsSY039t4D+K2py06U7iK7nD4tW6+04wAlCK6Xt4b+SBCAmxRcIUoEaDYAzcYZFKq93J8fZbEtj2QrdpGApj2mtp
# DATA F4hZotkbe0HcvCBiuiI2BJYnZ5sQjMrfcwO9kOXB8CRqlJUrXCY44v85zBCOEKeeFzqHivH8o0e+A6nthUGpU/GHNrF9kbz8M6N1
# DATA wa42YS+V+AefAP3hhwRa7SoL5zef1LgK0PBZBKeoRpBLOupA0wHuQbqYFvjyi6z3Cc4cwSq9KEzyVSgxVav2mCtAQIUH+8bMzQ9Y
# DATA Lp1zXugwaNKZ6UNbVfyGYWuV9GQsJgMxhX6mceS+jsqSHgsgagpcKfuKvunJyp0pRmheB2z2eSJUgLOnOKJKIVyNOCTvfLmcebwF
# DATA cBl6K5rXEh03rlPSiqBwsLJqSDlh67oRyOcS2hgunR/jfv6pCJzhBBCeNhR1k06PqYXmexvfiWyD/zve8HNSNUNuW2pSXSNlPY5m
# DATA 4Byhgk5bDAsgxSDBtQM5kCmT/JOJh9Y1W/FgAjw3Zca8dVwB6olxurOXQXJLpr/30s22EsLcip37d11tGapjH6X+0bAlkAL29idT
# DATA sl/X3TMebvadrf6Qwm4G6g8LwITu71v3txEiekX9L3X9XLECPglVF3q52menxlkqfiSyI6vjIlVxwQ0IYSRNjSdiFKBEipt/1vnJ
# DATA oOwXOgWFvwmjoxT7m3hI7GG81FyQhoXg6cyMUu/SQeKw8WGMQV3FvGH4Wgzeh/DzvHQ430yWZ09c3WV+5TjIF/pjuH4Yk2Jgtqlw
# DATA bKUYOyV4r4Dc4HEgLpemOICWXxV4y+PFERDDsHexL6ahGgbuSq+KVBnFQfuacCr/o/x/XxV21GRqcQXcMOc26WM/Aw8DYyb8xZe/
# DATA rCSMsRZVezrwTl8DdCD7LuNGd522ivD37JWrbzwrC/ZXCWufE69PuIAb1/WqU94+Fl+Ku6r63vC7wj4hBKDLHqdj/bllFwpIRYvx
# DATA hMlnu1J/hc04E9D0Ats/fvgTzPdUSrd+K1NkVUcRMeyPlCBEfotqk9V1FXvqBwUsqz/I5CokM7xg8Av+YFJc954QRpBHwmUchBX+
# DATA tFhgKcf0NyGedWSzRMExZ0Yu76HtuybCYxopsD5wkmmAHsGOqaDkfrRBidgUqR3UWWYh8KpGNvgj3NEjYrLxTu9fYIDafgcLpwdE
# DATA bhm8zhXrpWH6o09nveIsCamKY4orNN/ylxec+/NLl9SjSnLpkqlhEqZUrzjb0UHQUl+XVF8HXfTzP1FHCIkc8FcT6M0VVXMrpeqy
# DATA YBvuw84q6Sfa+pnnjynhOKHv5TXCLjvJnpRWV8oLJikCyl0xvD7vC0XiW/d3dt/Z3thpbq3v7Hxwf/s2av6pIS96QhR+sLOxjUEU
# DATA 4rQ0L2/fdF/5tXjggkfinK0vLuof9XPdjcm3LfduH9SvrK2uLBbX/vb2/Xu7zY17t5u3799d34Tw/fRkNBrkqm4gNbsi6db6vY07
# DATA tph541e58+Bmc+vBzTubt2xhR8IaD7t5yVlVu/Kwtfau1+GW9e4Hm7dVz9Zv3tlQvdt4e/3BHVgaJX6Ms3Agdzd2tzdv2blutU87
# DATA 6GSiX8CKRVd2Za0c1PbBxs13799/jwmi+e7G+m2sNkoXrKlXGxUiF5mYjQjtblEiuFB6HrRGo2zYwwC878LED7MawlNnsPPLGDXX
# DATA qF36ZuoKdDpvJH9ewV6ANbJ212Oj3D34ZHxgy3Niv2Y9CRiMruyo2zrOG1jllMS2WP/lBgKsqhpCdnUZX0nmAJ8wM0AECOAFNMEY
# DATA 8XmQac88+qFvy/zKDYDExEga/tXPlQS/X08fDh/2APf19Qv5+yFgqVF43AD3Hk4TxUpRe8JydikJyQ5A7fAH2RhZpHNsOoPWGVi0
# DATA 1eDADFGDv8GqlWdX12oHV9fYyqanReNBUaSR40EdyQrHdeNJ+2HZhc/hd3sfssDAHlqtW9lwtJWdws753uPR1vhA8e33GKpe9US8
# DATA hp/qDfzykXTJHfZ9WHfygnWMDiX7opLsng3oz2BV5MT+FlR+7ACJ4MU69+JTzCxAKkGLLPcUoGQAMvYH6Gn8wy9foLKa9LYI4fQi
# DATA nvCUKfPodSPYNM6J3iYPe7ZDjfScEV0VTb+uaHhn487bO7sb63ea7+7ubu3gl2pJ31hbW2UKf9zqjAjoBNlrSUe2dU6z/njUWFmy
# DATA kcgiwABD5BWzuIugJXTBVWvbbnWVnCk0S+4OYT2T/piUTUIHOKOBrHsEToL66u4V1m+xVvwiNvhI12LFIu5oAlolPOLFyG7jE4PK
# DATA oeiycwQiRjYlExliBqiS+SJYCw9PVAW1gaJfo72ztQRIGbBplpJvOWU8H4RvNZLl1eWlaytRBvNr9JYA94incKl1M/hEKfVpgjNV
# DATA tfhAJpKPcpM3nN5Y6zYr6bLWEbN8nV24Cv+7ufHO5r3k1sb27ubbm7fWdzfwae3SW/ivkgWCd6lIGq6q23GYLzQTDPhX4XCCwfBd
# DATA XJgBtKL6yUDfb7z053nerW1t3G3CsJujvhILtvHvEnRCiQ7lck1nQbcThQcffEnZy5sM39Hkl6XDFpoH4YYjprPs1FBjXCE8DJOP
# DATA qL73N7Y33/5O82+uLL2hxAs1ZYq2b72rJB7nSyWHdE7HpyLHMHy7e2eH4wTgz0fLzRV2gW+1Fc0BEQNrqJ321RSDU18JZADmFmRL
# DATA OwEbUVDoW6YKARITQMZ1RidJDmrDkZ4U1dse+A6oG04pXV65VltS/285NSexZVVqPKUViLd/UqotV0xzVb8rkAG4lauz4HEk3zl0
# DATA QE/Q42Fr0KTelFRp0jdmw6be/g0jHEJ9ivGOh0UXFUWSPsVQcWBggywbIrEcdHqtoVrL/vCUD1JDNeCHoMmvXngttOj9BB75MTj+
# DATA OTBeYDiFMJcf67wrEpFTLXiVNjzi8v8gLRfcuqjreQYMv1s6St/Z2FUsDPbR4nJtGQSad9XU1JNzPUMTeHbLLGU9OeyCHwRIPur/
# DATA IDEdihPlctHsrSwtARvroFKLmlfs81HpyvKKVkCW95b3gc7WlpaKZ0hwcXny39/hY1+KAJvgCeXLAPoKZ4kYyCvvZtmgVOPbGy2D
# DATA y1ZkhmZeg48RPPsPiYD1/Jyyfb789IbWFlJM0qc6gTSuaSXKljEj/L9TthwwAqPwWiUdqnZTwF+c4K9k71B5B5wm1MHJ7gmXgNb5
# DATA PG2ODgdEjfPdb+Ec19XF0yyoCgFPJ6WUCwCAlCzhtl5St0WUE/T35QnwpBsPe6LoXr2+X1gujRzckeYMH6mfx05/UxsORk4EKVRS
# DATA 57pwlKYpcYbk/HxBtDLudZ7UFx+1hotq3y8a68DicNxbxIWoAXOBthLUZTdBV9E/7HdvLJyrtiZaw6FYDk643U03yPaUd5tSvog0
# DATA Nep6IkX0yybcigq+Hgw7j9Rr91vd0TzBM6K2wv+uUhGQJFeSfu/GghgCXk3zpH90dIMtS4owFsf5cFFxxGFGM7J4Mjrt0vvWeNRH
# DATA X0T7SQZ7sYnwnWtLa8mi+k9NfNBuq5tvq63W4W+qt0gsqIIYX71Pt3lFinmvc6SuJN3HrbM8+GobYGiG2bC61VeXizO4lnQOR+wf
# DATA WX18kvWqh8N+nvMTp5pun7RIyXf/Pll8AhMAPkiLmiLw3O12IARSnU/Ng377jESzpRvm/fFwcNgkWYlOtGR1aSn33gPPnfYeWBP+
# DATA VV9cnEZ/2EWkP6pgMnGHoUbx8GGt9NZrj7Nut4poGYtlNRp1rPbOwHv8RvAJDBaOdPL1SL45HnbwP4tJQy0Ullf/X20WxYtIZ7O5
# DATA 9f7V5r2N3Q/ub7+ntqiFEGl2Bo+uNjNQDeWpLHzr/r23N98BvRi2nbYVdaLNPD0YdtoEKpL1WgfdDKpYUy8wJNB5CskjgZ9VZBXN
# DATA /gDB+8+l5bKXjUCjX6O6a8dqq6gVRydWXVHaa43SCVdl4pbPXXMglK3yaNQny/CBC9iP42W2rM3mbnZ36n+7ot0NpNfYHIZxHoqw
# DATA U0u8OP3WTRvu53LnQgEMBh13m1uPrtYpNwR5aemr8AtK8oaZ9xiDmuFTjbMI2c08C7bqQYRMwH7OHREu/+CMTA5c+uVe+O2+F2/f
# DATA H2hjt/6erpOSIiK5s0qx0kB4TIIEO88/0I7mlJfkaQK0LSaP/N+Ub6/ab4GWI0WfgCJNXZbL4TtMX4fvYk1645tt7ZbkTYNfTmMV
# DATA 83wHDgIzt1mFthnVDX/9GbWbKVSMOP/+OINQCjIej/XS4Z/RmdHOjpjxz5klDbHPBS4naRNUjCEREtj+7GJRTy3eYy8Qy5hmvMr7
# DATA 54WOmghc0Yz5WYr6BQE5z02EwUUyyJrsLEXovrBrvg4XitlAFE6rTApIWb77BVrUkMUW2fxp8mUdCaa5eQ7ZKOkyBWI8hT9/qv0C
# DATA hBQPgdgFXnPs5vNc5yP94uWPOH4eI+xneQC0RqMWGMR9qDLD18sFyf/0h1ELp6iVzLkIPCDMuLqAwx7NVwJWytakqpoUt5LyiZRS
# DATA W5MpuXptzwtT9c4+kdDFMZYnzfogu1MXJZH8LD8chThx/Dg4QiKWZypZaGa2DWAiRgyyCfMwakheLh14AYAi3otHUPTxENn3Q/TT
# DATA fVirXX5Ya3dye8pUEjTzkMJ1qCE8gUsupbFLdmhZ4u5o01J52vaiHcQrwQDuZvShcwymufDzphlXGh3QLAHbg61k+quFAUHWoTVM
# DATA zCZsAfDWDjh3XPcQbNlQCDmfYMS07kcuUFtw2flNzO+io24kI/DTcg5B/Vwt4lL4lT5mi74+ftycXkG4J3V5COcfIdmbyr+VLEUS
# DATA n/l9sB8GvVMVxGf2Anv997Y/hS7E+jiNyUY0PXt2YsHVAPSNyxVT85TP5IyKL/2hhjVogiQ/GrNOU8jSMtLonOlzwbkE6E/sHSBo
# DATA PyZTYwSiHlY9WVKylByoejJZcHw6IkI9+4Hodmalyg2MvGbHgi9URJhaiNBtvLEoRZEkBbnqFFk9xehMtO49RwXe50RDlPZRp6l+
# DATA zva/kGXF8labcxqmU3dsoejMia1eOOiKdxsMbtFlYXmbftEiZzGYM3WEONMV/65UIISwtIdMV/juhuJjjdwRnNPCjHraGvPaOh23
# DATA HdB0RhfjupddkBzpPJHJ8RcKr+yAS93tHJ+M9NWgwsdVE9RbDY7lAR/GRfV8UVW+CN8tQg/Ar6zdyk77lN9BF85Gh4t0dVmktxwX
# DATA zlMBHeiPR4PxqNQaHo/B40nGsQQmFfafJG9i/lEbjnv2a8BnGKhRZk2qF5W95GSh/2QLy/KVcrHmXFS/S+U3ngwg4eEM2czuKlB9
# DATA f+pKzLTR4IpkugvWNBfhg8eEKwVmhK+xPY3rzW3mo7YaZw0UhYNSecEsENFACe/ZRy0I8AApKsg7JUglWUxMafW3Ku7Lvi5k0ZQx
# DATA xgMEqC0cmm1I3T9r7BUTjtFEVpPp1h0ly5PhQFNHfNSiIofX63aBR6StLuHm8LFTjmqUIhIhZq/5ERlKvnx+Q4+MpD4n/Y+9yj5u
# DATA DdukH+Ie69btO73h1YKi551we+H9tpd2BvBN9Xv4X9RLYHF0ZT7pP5bD0ZAJpr49/Asngv4CzkcvEeV5rL0Z2hmg3APnEg8xdYOq
# DATA fgw4Kjk7OJhfThgcVVqonpOTV0QsPAiqSigEvI6LIAuztA16t4fD2PeJuDg5Vq3+7SrAuS9fAUR+U9+rX+x+n+DZ/EM0lP0DZciO
# DATA DkxrCuYk5aIOFVBq2Ak17VO6IdZcW1ko430pHbbUzLxBpCFomhRudEULx9A6BD7dVN/SAFbS4hndXq9iGqiPX/4EQct+6Cs4ehlp
# DATA +/C2WAt5iWmssSKzV9/G40z0eb5NiziBaliVhF0VcBrUNqTjMRXoBLAfq2A3b4H8mp6f13bQ6lRjX4bJBMAMSivXKyCgLpUDz0o/
# DATA 4Ec2wpEVQXtqyw9HVG8lWV2Fi7hkYiIVgab37z56q/Swfbn8sCb/UbUxh+EBh/C4VBcAdLsJKPB57VgRzQCkJTB/81wVrXIV0+GR
# DATA 7tBfXl6nDTDFZcnK9ctgUtax8Cu11dXa8mWrnBeyS+xcotcuI5WfiKPFzfBOQg9pBAdXR7ADc9J2o5a8mHy5++ajYEfeSO6t7zLN
# DATA /QbTVT/FzSkSVWuRDIWuKeQZ6eyREnYeq2OlquHpiUf3jngI8X1bPBz9YcL1BdrG3+khqIdeAvnnBn3xQpuO7frRQPkpymrzLZxz
# DATA 5rC0G4hlavizm0f26j2waU8AQhO1WuC1k4uYedZCYwNRm0/sqI623unl4EKTEmStOqJlJJqJHXU1+wVgzUXGI7Y1z2E4uk2Goxnm
# DATA og28/QFFuBaf2cYi86VvZwqLbk41CF0EQJp/vEI1epmwmgIa+/+yQWmKJFNoEnBMPHBX+RzRH4FX/ZGLv4AT20QTvgIu3I3Eqd5L
# DATA Q4wKU43aSzibOg8rzKSfEAOmOOowHM/KDdOMhhS+mCuxfDzqw+zRGds/OkoLDM3ICkHi+yN6iqgjtKdnQX2FntnIDT8BOQS8s38o
# DATA ITN/C4GZMUdrLwo6ho3G/rtOYrxKcml67gBIT21zJ+CY4XCAAdbDm9d8LgHs2uBDDEad+SMai/h3r9APUhLEq9NqglsSpDXia2fU
# DATA CMbvvpK8l52R9x24V6LvjxPVbSexl8bc/MMmS2DCyKhK1wKTUYvhJ4zCZ+/WP1FE9ms0M5iZvJEUAzXGdxQBUzn5xJU4lJMT7tfS
# DATA x1TidfZGJW4OhPZkXe2f+nQ0DzIwe3bJlz+tqU1KPspnqAxRXQyoKO6TQizlSLG3k1IMJ8mY0g1QhPG6TY3zbyNdXVpaIrP7k7OG
# DATA CRzHcAZyTsTSfqReAcyE9xj9IVULy9gC7gXF+psYwNXgvYct2ae0EyhtLPgmIgSeCFyQ76j6tbVV/bTTO+iPe21+cR3eyCxwsk7L
# DATA L2XdMgQjHksEhPiMl5gd/S0bdR3gMawoLS/MCiF2++UFghjFsViRoGO/JF7s284BpTbimW/xxn+LCQE4M/NX0l3bNRN/uYeOpjHo
# DATA cY738pc0spghzjNglFMTBFK+GoXl+Tf24P5psr61WXHW5wXEexFOz9Pkb4atMxuK9DlDk6OZ4scUiCTAdmZNDi1S4WS5MTgy7m12
# DATA xA0O68iMKynwveV7jYXwFNczc3L/AdNyPw2pJTGBQLXky3/yIa8dFxj2pobZNSRUE5jr7paPJFvzcZk0Ai62Cnj3SnZtrt++u3nP
# DATA jb6bTzixKLoROcVClAUJDoK87EWoZ8Xhi93+8TFdrc6FiyVcswjICkSzgUYgOlei0JMqeLNCodUlDMKDR1hUPbqSsqsoqDf6OuEc
# DATA JjCE1+NeF4TcfNQfDDLMS8vNQwIY+iuIgy30tNQol4wL0paATpOgmnG3c9phv89en/t7nub9I+jZ8tLa9SvXrqoOnagbtH0wmUzm
# DATA w+lSYpL22aCh82HW4CMt6z0iBEDEPbNLuphARMSjtLwfVVPBcuWNvaNUuLFzMGAdD8T4Z5wUuLHHGChVCm0hD2HwCbbQKIStmNcX
# DATA 1SovqlEs8oOCmtsZ4FjkzX6vIaE72gfsUNtrI0QBJvfjXEAnaoOOTs7SiYPqQZAssz+aRLtBrzE3r+rHSFEYYGClt+7eru68u3Hn
# DATA DuryxsNuUj3Kd9BJvb64CO7LXZAtYOqWF6kORD5F1aaaE3TZXUK9BRvCkKhzAiQZDSnL8FU6f4ej5iAbdvpt2gu5hCcJeUqADQKR
# DATA rgP1rk0IEqlhIEKV3m6NWhCIGyctE4ZfX75eu5a+MpGRgfrkFN3UG+mV5ZXTA6pNAy2oOd79Wxjmg91bsI6WvnQPrfO5wOCZ0tw8
# DATA Czg4bnZy0B2eJdUHyTe/ee6gGUySatt5ePvmJFjM1VlrubI0kWKsosmCuaYdwxun/kZtubZWbXUHnV72bQrzql+5em3ljezq9YN2
# DATA u7W8+sbhQXv16Kp6s3r96vXV9uHqlZXV1ZUrR4dXri0vZ63l1uq1N95YvX60fLB67fobq0cges67b4smlpXK4ntUjbMOW207+It+
# DATA ESANaIgpkJqeKl5+mp0qmqkOMDCC3mVqS46MLhxiDahf8NvrGv+D4QZ+cbVb8MC4du0avQLuBn8tFQ6omEwswFP1sItwQ9V8jv4M
# DATA 4LD586hE4MAJFqhKqSl1WBwyRb1BoswP/3UUh+FtxXNAlO9JgCsGsij+EiO2dKi2/yLwoYl82tAiBfh3BK8B2On6UiVRF5tJIa6W
# DATA lg2lsEs2PvLh+4zFJxN1HxN18aGR7yiw3pG/XpCsmEZRl/I9iTMV+Bzvx3lBuEYh9ZLU0ji/dIm+3dNyDNJeofdzNCdu5Aicwunl
# DATA 95rrg2R4REjOzvvYvouJHMEKg/SxHN22cQHh1Q766bufUhOrfR9CsbDMd5SBLe51Pv7teKDvizoyguWA18u10Ym6rw0bb2qXj+xJ
# DATA Z1Qa1vofvrVUXy6Xa4do2iuVvRLqVRH/crjMlVlcZnklIlisuIIFnxA6XSggeHsZjjTDEQzScmsj3E08v5on5EtIapV6wV6htwW7
# DATA gt7WV2rLy7U3+GgMpIh37t/euPngHRjY6bg76oB5EIJOl0CqYMpLry/Vr8NpCBqTOmlN9J+L4/ZgmlgRl4KDPXILuko4vaAXq6Mn
# DATA FvZ/0byqD/FMxKdVmNT6IvzXPmPXskX6VypVReMaTv1cVIS46141Pha7ifM6p3gTiz2bSPx2/SesNTUI6P30l/DFBLBYVHGYJYys
# DATA OqkW9/aFVRtBUsUujoTcOoVwS859J5LxFY0UTq1Xl2FZlm44crTRptmbPY+xMoU4lPCgySIaUJlWkuAbdXnNnY/6x4v5eACrg3iG
# DATA sS6HnBvU6oswD1r6inWD2V7B14f9YWaAMmOfwzq6pfbjog0q8GANY3TkeftENH54FlDQuHhfDm9Bmm73NUZiMDKESyleklE3h71a
# DATA dMCL0PgizoVv68u1leuWb8WIc+FiXIYCv8n/07IZCn5Gr5r2InsHYSFkONM52ytOzUVrnb0DLljh48ePdYWxKHDoo8c+BcuSC/iq
# DATA /HHyVUCCW73bbFDwABU8JI9IAjkQ1TzccPjlV+3jgiPMcwQUnCaRRSUGK6rL7epXjDoLU9DAPxRovzRCAs3GkzOaiydnYXcJbLye
# DATA aD162n/cy9qip2h81YtVnlPnxmZIKZw+GHbzEE95KtrfhW5fMkPKudPyFqW5JrOQ+4bGHsjQ0zaRU8EuwCk8GHfaTIdj9WcN/rNW
# DATA Kpe9+I1o5jbNWadedmJ5GZ3xSpyuhmswIEuIBvpqkJLZsZWUqcgm2Uq8Uo4FpVxwtMy2U9RjMxEChu1PAwLzQEMl2r2BF5W4y4Cn
# DATA UbIe3/w5ahxAkM8BZahEeRlgn/z1B7tNB3oTfmxv3N6kvxBvUiJGwt8aCDIto3sBB2Seu6icqtztze2NW7v6V4CqWYnBYsJDC8+r
# DATA fjloui4YtIYxwPtYUx0DcJVpeoDBbhaAXCf8qcc8LsA0Fs80KNxCuSYXHb4eenK9ShYA4Qd3oUwA2rx3AWepIDmkvrPpeKho3HU0
# DATA JsqkwSxAAtcJwvwQ7anQ4HMjQA+z748h1MMHrK14MLET4xXkpBkLjo9zSYCTheLgUg36HI3U7MzangRRrqGnzQza/aTHRSWpVbVu
# DATA pighWDqhHdHkftLb8uec4JKdN/+IvlcfR0PFnITslHsKIzVMFvWBEpmcZdb5H1tHIzhSW91u/7HvtcCd7XfbINA+9laXaig7d/QS
# DATA VleW0LEwO6oGL9fubF4oiqvPKaDxNUDteDxzLr/8v4wbjZonRtSfYxbFxOHdVJ0qlPeSIGYP1fmpToCsXdorndJ2AB8kiM7inzv9
# DATA 8fBQPridge8k7kvxdPuDlJMUoaM658u4i82pnYAeYHrmm9QLXICm6RH9YZeAf4vZh7037EPe4VJ60Om1+c6HFuB+XuN55/5s3L23
# DATA fuvBzm5z+/593ItozjNCu+qtNRXjvYEqhyGlqC23Wer0K3Y6k5l0sT/MsOzI2FpObzGUUI9TRvTpZ6D57D/KSvwBVf+N5D64qkMW
# DATA wNHJMMtsvvDqoNvq9TLGANUreto6Sw4yAHTK2rVkA1MLauh+rhBLYrxb66DTxYBjxvImVF6UJuiOp/Y+6tFBREOsjlGfd1wn12nG
# DATA bdowWqM/N0NKNJeYnmrdGGKPhBt2auIkdLNUQ4eVQKnaTn24L01JsZq6AgCYR3dloD37dHVfuiZHUgnEot91U3sr+5p+UNBQ4sXu
# DATA RpMEl/vbmxs7c9aX4zbV/hBU9bJ3gxxm3RanBqbidgfU9LvmqE8bSmd7kjnI4PzyP+zkzbm+xaPNcfozeNncK1hb8A/SDxDeP0fX
# DATA mhWKCHPjp2QiSbwR44ao7rWqR5hNcnUFgqnc2iCeketyHi/jMRxfgT29UPvhWoS7GH8ZuhVURIw+4AMx9o6JyD4lxxh0cC6OpHY1
# DATA 3fdo+95lOwAI9zcVsULOUfh9qzVYb7f5r9vDPgb0bQ07j9SNHNxF9p0TzTs/bdIM9L0L6/I2k+Iz8qDRclM9OUdM19agrK5Rg2yI
# DATA xAdTB+6anSeq5nV1M+AUSC3MV1fyRFnA1wwYjcncos4aF28EFgF6QwcO9wv+sYcN/hJHTSTNiR4x80ldUcNUn3ykRDera53Mzwlk
# DATA EziVxW1UL9yGqp8TU8+aO0WhgpMXF4z664Xyia2gbmQ5EN/iu8zC2hVo2OqohYMbFivb0ogWGBIlCG1xtGCo78V80OK3AKhTZy0B
# DATA hCNziWV1szqw+gWd0zi8zbx3kmKKavx6aq3e4UkEmz3MkRmFt/YyZb78hLHzyeUObcyuSykbNEoXvFCW58+lKjPD0RR7meSwkZnj
# DATA hfBeJ12cyYhIXoUBttQL/RBm4At1O5Gs1Uim3rilUMtB74fdFl0AIzdNkXFOK/blp+LmUGpb0bocBEZg5iZZApkExKGLh0AslK8d
# DATA 4yXxL6l3EUVrQ4pph2yrcMVaxHWbz45IXbdViRa4da7wyPSiWMIRug2+cqui/jHJlTQSJ9ORcxcJMAPMvNLH5RlaBC1Xwzn9ZFSi
# DATA k9wVH81Ku8EJLFkjFheuCj7g2HVsm8IhuR8uxoyR3Lh9pny+djlXTFkAY+IpyJLIioOg8bt6XDYsyb1liVFvVSrn7l6G9uNXnkHC
# DATA AMK76afoE+eZvkVOS1ZSVN9OZCpKsbl4zfuQbrLoj0MzIGDEY6Tu1IkRuuwMRtc+DeHktKHuvRQDFMcsLFSBFASc/J6FvghXMtyM
# DATA TlOmpYXgiqNptF6AehcQq90nEbItF8PfCCVZZDdiajUUnHVd+/E9PnXewOnp5cfq2HqmIdtFjl6EVPUnio4EkwgX8mT/FOaTZGn1
# DATA fzR9XtfKFpW5kUibVCmN3zKgDml1qJ1kT9jlXFERqgKnZbWdYUqDjvBz+LOMJrlBx8lra1lrxYjlcQYbKggxWztd3vcibG7KgQfE
# DATA pHlxQ/I5d/Gjh09BaXDA1CeQY0XXvZzBtw17YygZmAwx0oIDWYJ/OeeyNg2dE1upJ1rXpHkyrQtzRPBfIhqq84gFawdS2NMrt28r
# DATA NhXp9bN1iKonDggT1KWEUrW3cwDHa2c7QIe7reFm76gPJxy4iNT4t4BLaqIhKVPX0GzUAl+bEpiHKgnkHlH3X4me1B+1QLmmOtIa
# DATA qW5wCdW7psWm1rU0D85GOGNLsHRQZQ18pV30UX6YvJksL62sXbq0gnSBzahHV5NL+nmMBcAYWcfFPUl04xhYmbVzVI/lraMswVAG
# DATA cUTwF7XCnkMqD+iIhS0CXHeAEH9SOEE4oHA+dUFfYENvF8UZbMWmpNfocW/c7feOv56GdeVFjeeD1jDPCtvmtE9YiJPMq9OFEnyp
# DATA +zsqj1HHaZfrtHM81DIZXaPQ7H44EjepJrcEvi1Z67RitgKsThOXs7FiCGS1Qtkb+cXykvof9/H111+/CROTEI496V67/ePOoaIy
# DATA JBa6/SaPhx1ETOj0Rn0kHIy/hIjQR9Bp1Y2spipbcKRNvHjJo1ZvkkPklY1kacFkTtF7sK92eQn+6h98r6GHR04zw49SHGlH7dGG
# DATA v4kx0penxVNfZuhYDDoY/zXxOOjL5Uay7CXqGOL1hTSCWEUN7+Ck8wrzpEItb8qJhu0afq1uqa0DdY8djzK6qqa1WoqZLqHaIgPG
# DATA gx5u1F64qxEPzOTnxG6kUdBC7kUnp0uyFkzMYwJhScyEqUdM3OUpvTJE3IsxHKgn7A3XT/mlCNxTPnpTUHFSJZop6oFgcwFXMxsp
# DATA wQAztxvOrU+ftt/rd3own6VLpDyNTaO8uHna2+hFaSpLpnSIigMoUmtHb2PulPHiRVFlxRROQzt90DNCvJXUdMY+lxNxLyPIHnIS
# DATA Tj+EPuEOXepfW1qCgGeQUXMOaUa4kGb/Q0oEM59Wj/iE2pNiUEXLV6Pm/px+wHF7Mh51ugBg/GFznLeOM72atSOwH33LodDLydW1
# DATA ouNXgE2o3XF01DmE1B0JVIxMVolZp4Ri6W1oyfej9099KvNxgPuVehWOhr5hIOALEKTOwqa+PFX732Lb6f99I9l4ctgd51gY0mzB
# DATA BhoMs0cw00l7TF4Heu/nhFYAkqg+QMgFKJa6C7pccVYWz4L0yUGKzJ3weepTifHwRBFACddf7An07fmrZKm/vLxMppSl/tWlCC4x
# DATA Ge5ItC8iPZuozJSO77eDLqToEdailrojdsBCw59VkqtXrqxeLc5cBfwGa5mVtiuyko/VjI2G4x6sRrsgGxfNaA2WJithQ/Fydlqq
# DATA DTQyFZTl+o4UfZyUIq/z2lF+1jss6XJqEnt9jeFlMB/UCWbcFAZnMalH6I812Ti8V/1Nrp4CiG2QCr0zOkXAJZQ3Clyfahj7wS6h
# DATA UejTLaRHqBxM5wDf2ZBvN7c28Hk2HPrPWfrpnGLMNJikW2BWQrTTYWkZQpt08Q873a4oXjNYaAa5iZ7jzVAnIQUoD1XEGAgdBJcA
# DATA 13WKPOmik1YcPYnAZNnAf2DrKyoDEhwPfXUUd4lfxnBlcaiCTDxkVEzzJl63O63jXl9t9cOccMZ0YdUUba7lq6vX18o1zi+bjkdH
# DATA 1esQAQBdyZX4mKlboKMK8yrxWzQ+wbocJDwtifSmNmiBeCXELdzqj7skWR2piy+JysAsUMaTY7D6Ru+NkzQAp1GkQrNyGzU5J3pN
# DATA eqvVw0uHOnS6Z7ixxNlzwzg7iC2imDpGe7Y15gz2JbwtGUIHrVM3U9xmix7wTtGuj+DXK0bJujdotCuJFYn7EHRtkjYEWO+gD1QT
# DATA P9sKKEu+CtaQWE3eaw3yk77cFKglVf0f9xou/jHBY1OhRgGPkvArI0+VEU0M+41kPWEcA00Wp60P1X2RDkwAUMDMeiS6YbrHTkZU
# DATA 9P2xEpdUXYdZZwDuM1zfYf8kQ2WhHlst2VZzByFbyYdZNiBRObLy3daZ+q9iw/0xIqPTSAj/DhXMgAEtmavFxtMD1bq7/f0K+Xey
# DATA EDYvXLTeXLZTDlSf6QwzCwPGx35FQv222WZ0Ob9niXQHZV05TLU0yW2Pez2UgQLj2b8ZhFIDVooJGAvVz184dkLGFBHqWER/Z93r
# DATA J0VIHTQImf7XM4qyDlYURmXovrEVws8gDzA+ZDHaunW9JnW5rL1/NScSqN6zfc/OUi6trN4cP52m4E/tTETuBOYWIJzRZAaUop3q
# DATA yhlqiuGDPa2LVFSOU04PXbW4K5JP9Vayil+YfFbIFrjVUH37UW+Cwln9E8I1fzrH9Fk9TjCJwskXpqnNyeME03T2WSCjuUpqqKEQ
# DATA gP0bDMya5vbK3GsP1DUdb1RwoRh38hPkg0nrIAdu182OW5iBETzt3cosOeOBRqLVIsAIwGGq/sRbGosseS25l0Fmzvwx+vIgt1SX
# DATA fXDx8O9bU059Y5fHgZKkIYxqsdeFXqz/EkLQO0b5F9HFFTYdTg0LsF2fo72M0ecwhx4iRH48A7g2rsHTuwiVUeBLpfWRl5iGhsfd
# DATA /kEpvZSWPYoFXR5IWADr26Xc44EjNqMEB6nLS/qNcftwAYXL0yZyKvw3gmP+yaQyB2eIZ+G8vohtmikqRaPVgEGbDOtihKyCoxtq
# DATA kYYR1bfSFCAUvYUD/tUUMx9RxLOXP335E20mjOZ1BxpDokBnaZchexOAA/Lu4sFi6VmYejsHzyLjUxDjsVO4N5puHTaNBv9Z/kzl
# DATA CkqWwlF5SGJ3Cf/SobGcW6OGJ4pjH9RhgSCrRL9x9gzJdHCXgo3DYKgCEBSUK53+OId+iceKk4Fa5SzYUZQJHPwVbM3SJ4Hex3XE
# DATA 9G5O1ztOOc4JKegXd1k9IsOkq7TDhOReWQK7iZQugP3XosXVtQleKKDK6RvdOwkRHVfzPYSHIyA4yqOn2OsfyWsULN+/ZsaqYeLU
# DATA 7vktPAq7KicDo6kwMBURohbVu8UnwxaC30QeV3XehwndCfWq0fxQwkEk3INxr90FXLK5XSNlr16bTfqLoBKhKS2c0X/ypuW5npQv
# DATA CEacxNkXOnHkM8qbIk4pcOFAXwKYUFfO+/IpIgpDNT/GZ3oZBA4fAN9hRc/AKc3mhmUU42cujrnTwTiB6R3KpCT4sNo18FeTSNQr
# DATA R+Lx1Kn6l7kyxjhz8wsDvq4GjWjMkJKd+C8fRpIITUKVfo4CNoFSy9RdcK1EfZyS01Ai6UCeOqGYBlflZNB/DPe+fp5DgBKIVoet
# DATA IZkletljURldEoTTZbI1PugqEQxFnscnfdWCvm5q02Grd5aw7gWiDmpCo0O1dAguUwC4gugLuMhIuFKwQKneChPBuSJcIORnHKUj
# DATA GsS0Og12r8borDpqNvFP9p0H3QVkbchkDnuhdcZ4V9RyqelH3SC0V4Ff95vbt+/fu/Od5CP6pSV38+De/bfv37lz/wOXJEcx5mvU
# DATA prZJLxGhr0QRX5JOS35J+g7U+TbVTV/dnkt86DDAbj24Sf5Z4UFsMB90+2enFBGIdXIo35S77Glr+CFe/NNtXXHyPz/+JQoiOk+t
# DATA 9emHvabFNbXBHvYYXIThP3R8qL3xiSxixU6zJpuYa1I2+TJlsjLdFDnCuKtB8X90axRnpI/TDK+1cxlKQvDAZ1pEraH/HZ3DOLkE
# DATA OluI8pTXWm3CxaANYjeRME1T9ki7botYyAKRl5x3DKYSy+YRthr7ktFDIX8D+lXh4ivK+vKf0fUMVpuQo39ILmhhKCgU/h+KAgA/
# DATA 9cf6diNOF/2dbN9P5oLgA5wMhL3o6urRpb00wa8DhiS7ocEZ9vdjtarjwM02+gISmn+GqLI24HB6Y8TGzISW953sTea5CGfG+bwM
# DATA tpBEhn7BfQYld1JHfY5qKx5w1eyj5zc8bGU8iGC99C0xni+6xlYU0TrMAH6IO5j9EgGgWJxstUQDOuMpqUr9EZNMfUwKH43i9jRs
# DATA F9DenisGnifVbitAE2FX9z+pgr8GKUE1zp/gWCqJ9ZdExHLoHOKWQ3AoQr5xCNEzJKfPKfWvTvr7ohY2mBItWhxi8w2msOdKKcXM
# DATA U0vR5K8Ie0LjapXDsfyfiBL/OQIY/9SLP0AvWFVlWCEBCoW1QSefE1n6sQyKOMN6htmxuu7A/SE+aNqtUAX62h62o5tOPUxIfawj
# DATA zpMBxlihrZF5PWytsVrRqkXtiG/8/Ugsl0XkqkQg7AxyWXXQyvPH/WG7NnqCgGYCY6ei4XAqhGBT4Vms8GUO/gAgGjfuy2Vu5PMT
# DATA XhHN7tBujW6odsAksR4R9EBCF8sbbLQvuxHVwNF1w3R9LVSkeEmVMtDEdXrHDTahlR03VGTMvm6FMgOgnkHdDmRSU9jgb2/e2diB
# DATA GQ6EXTtccbhErCNodEcztTtkMtbybLjHimkU1kmJA+jdU8JJR3/Zh/oi3um1syczzpyXP60A1/lRYl3SDdtC0PQYI0/TfZmPjGkY
# DATA yZMQCzTooGMRUteMtnXHtRsO3KltLZB9wVMmYDQofC2uMNpaaF+Yxfcsh9hMRnE4qLigT7wrE04VMHSnJ7SKtgpHrCuCpVF7Xc3z
# DATA U4TZfOrIbpYoUJgpqLfsLnJhWjY8TvVZjjWTMOYg8ts2RM4ZfZ5TAP6+L4fN7l2xTBROKEzHv7pUBEfa3DPBYHaeGu4YPbu9wUl2
# DATA eLfA6wg5yHE2q8e/ouMZaf4fI4CrdRZkjrO5aGI6XQhkV29iggbmJQ6fQIImIrRCjXkSn93pvIOtuBacnYsBWJI6mmt8qdUpe/fq
# DATA qyvuyTJzD4cxWbT+0e3MC0wUMe5pgIR2OqtSQQDBOC6w3PPQe3xZidJjdc611e2oCze5GKIAOV1E2VXKcH8iDZZ/VnzCSTY+Ru0U
# DATA Di3Bj57r9D5fvghlRt3Kt8Ia31wkoxZje1YvLbIYDXSKAT6ubBlNKfTliwpoo4zujr568eXvSLNPt6bnUa1c2FkQhHg+/n0OeZRw
# DATA aZn69SV+muBJuTMR0cNM+1NqBKby11zyDyYO1clzEYq5vxIXjud8g3mm+vZbzHkCA6e0IXyFwJuInSW+EGobvhL7tXYzqr1TYoIG
# DATA H3j5o5rNsIt8ANSGRk4RabZYhtG8Ii69IGFa6YVUOYiJybsWHbaH6Cx6jH/X1jkZ9Ra+MZogtWMbzaaSwZvNsvgSruhNnb+6lPYH
# DATA 2VCHGR2e9EEv0mAARQBBRlkYlIV9BoUfDVu9HPIzIoYfyDhVFrfxG/k3IfxBGmUIJNC5UltDFKvRZaTKAetVCTFFIMSIoAR/HxMM
# DATA MTG3FNNt5CdV2kqcdLVzdCYeOCwLcPyChwyCHjznzlPXxoNjnawPsD87o6rI9AoJSkCrLh5pEOWqyCgJxirhNYENsurUe6xdsaSP
# DATA xZBdeUxNNN3QUJU7ICer4DV3Pv5Sj4PeOpMxAghBs5YWFMeuu06WSCpG7QwRpbJqVcfr3igqoAMqCwtoF6Spzdg7oyRnTxYvbsMe
# DATA RFNbMThtxZ09RYDEwve08MXvmbAoS87UvgAIfD6lpiE7OEEQ5PA4b4BSferYFKVN6xiFp9rVKCwp9nTVidYuKG/3DVvLGumMniIV
# DATA qs+qiL+iPmyhVa2RIlE3KbHm1CYRJ7b/59cB+JLVU0KVsWRXlH5tXwzRlpmzFc6AYSrATHA3pn7HYJnBp5RFblqzxCndJSlsy68e
# DATA sw1NZwoRVj3n4juf0m6br5euRBt0eXlp5tbHQ82uss4rmOqsuc760tvZa3uhmYaELsVvdRrysvSU57L4D5QWKZThV83IARZukRh8
# DATA gdMDfkRInV4ssUH58JLBis90aDBbpfAhwAZCrBzmeC17KiHxmTFi+aC+2NQmdBngWsMcwRooyQ93jmVsZTwSZkkWsSXaLeHPUfYS
# DATA aWLWTZ1PXQqwdHcppQgoY1KQpwIBUw6HUJPRUK510s/BZ0sD8MYXUQhxdhHBOZqcmfFNyV/M6VXyUV9350EbGf26Kkmw5nP0WIga
# DATA 9ZC0ghp9JPo4yIzfNX+9hSkLEjaDigzwHOZD4kK8Lws6pVjB+p07LkKXY0bUWbzwQkr4G/L1wAKOoRO8k9BbTxxsF5gy6q/Npcn9
# DATA j+bjcGL6nU4YuGc7iig4PmUgawMEF6Ygg9FNG2WbMNQYF2G+2QQHh1hmszm5gbuIztzxnjxTFIGRF1yKdlevn04nTnnvsNNLD5rw
# DATA MqN4iJpFqphan385uBCxM4hGEfwWS2dNJW3Q9/ygzMzW6+KcUyuKaO9P6MD0YcYuPOJMiQRlXJBpTL06ies3F5ORHLqYO+yLLKJ7
# DATA VxTJHXPV2KjJL5p8JOexQzDkmviDP7Gn4+wUNrYmvdyGXfADovVSeZ5Bxe7mgkYLIb2nDtHS4cUOHu8KLvcKvGjyC+dEnrKoRXM8
# DATA vRP+rV/adOi64HTjInwgcj33eYz2/CjawJIlkNiFaB5c3XyUh0+4OePRyuiIpLWueNYiy2fsZzbmxv2USTFMf2Y7grfZcoSB8b2z
# DATA GSMgCSjtsIzAaX3a0CrJrBF4brjkitzpDcYjB70G/X7q1uQJlz9yga073ob4Mi5TUlyaZa5TuC9GYohsUkVkNk1N5KS2xlJzUdBc
# DATA W3Zqc7x75yNX/8oxa5sWKrXCfUsdcPJtYFHRDVyMitiC3K8ZVnVAEJwxUa4GU6wFPm/S8wuxFKOwrU+jHl2qNEtaEBluomxUpxQA
# DATA 4p4x1kBLOr2HXLrJpaf1NOQh+IO/nNEtq9X2pbAK5FlANCRdJEaaF51BTmfm99kc1/hTH9aa8oNMM1N5Q/SWHLm934gngIELkBr4
# DATA jbj7G8j+xoYnmpWI1vvzXZYLj0VjW5hKIrRzVbHStJ1p5F7KYUQ/CNw9nFtQRM2gl1BxVfdvGcaiE+YVijfpdLF8kQ5oe8acfdA5
# DATA YL/qbsxcK6etmUtmmOccOoOZTaPQD00WOzpTFKZJTWLkFZFiaGofOKGVXYNZAlvnFDPf5mcWD0D9XSMfrh7cH0pLIoNDE/lrsyn2
# DATA GEf0loM6TdIjFxN0kfK0TXEwEEE180AjQzD0Z+hIiWl0w1g505Eaux/gj9KgojP9OcRmPrNdpdBUF9nnhnhvQtCuXPHZoSrj+Prh
# DATA jybxxVLIDtzsU4YVx/JHWVW+he2fQSJkAw1PF82W8X1pruPWpK2TR8lU9kY51sR4nIJFLCCStDjyQjbj5q+vECyqabTXl+8ikxtd
# DATA CPnQyfrl63//nBPKrWIDgNa2IASZEsPNqGaOU/jGq52B2l7uCMxBWp9A+JhbLNFKRGP/qmJ+lDRQY3/5K+szjY6SnD0bHCNfTM/D
# DATA EICKG/4w66aS1gOtJ6cMjTGPoKzMMep8EE0uqr8C0qpTlnPL/cNStAVNJscmeO+W5KtyTGNbTzoDNcNgDah1BkaqNRoeILXO4Ugi
# DATA FxRNEqKhLvjBJ4GaW1e9XwB2jB9WMO1LmOulKAzFFy7U/nhE2u5HcMum0JRpSNZUgwhhKb7KodfHBWxQXr5FbQurewqflEyGdcFD
# DATA J+GSse1covNEMwZyufVAghaVzJaGFxZUu00kpWYTh99sApE2mzwBTuwY+QQtCMimEBQIsJsQ06c+TejQe/xfX/5Ebd5fU/xFgYPZ
# DATA zGgEbE7xF0zIDOIMAR4IyCUEMNo5y0fZ6QYlQ5eDKL0PVIG9ryTvZWf8F0CV85/3d/gPRIv56537924jHBQ+Lcu4yE1UzWDqp07v
# DATA sDtuazQ+zOeU15Meoj/g+JNh9j0Cv6F4MAwNHXe7CTRQ+5qnr5Z8+W82avTlpwQdw1AeJnil4qLJ/JSibgVfpjgWN+nZy58C6tmF
# DATA VuO//df//pP+TzGigy4IF4rT1AZnX0sbgG1xdW0N/1X/8/9durq6av7G58vLS8tr/y1Z+ktMwBjCYFTz/0nX//XXXwdeow4QMsDr
# DATA AF0MiNX59Ugv2QHoz2HWzVo5gJVRHPhybaX2xkptYWH3BDztZUFMlZmMTtRRiqCQHMaFUL6dY0grcpJ1BxgtdgIcFuBG1dv++Phk
# DATA AQuZO1eye2urSljIR1kLsMbQ+A2R7LaPoFiGpyetR5nqXQbxH2BrbtdU37IhBsm3ldRxANIG4OX1+saB4FCeowi8/CQ7HBN+B+Df
# DATA gdBNWKQLgIc969QOWGy6O2s8J+rclp1O/0JM2YmiO/xe/h+w/69dvbLs7/+VpdX/2v9/if+l4zzjO0h6Y2FBbYR8lJwnW8NOftq6
# DATA 1e2gToJ+JRMMO8JtXUq/PcCHi4dYJi3f4G+/93gki4HE9jg7ICtM2bSwc+v+FiY4u4/JNBGP+e+y0h4lJ8tx59Q1qr/vtZ3XAbpR
# DATA ye8cOqFzmgWRK/w+r7NHeXEBuA2pavahh0fjHgHsDLNxDqdjadh/XOZUbDr1d/9x8ld/Bf/UOFOdg2ggG8LYlFSVtqou+Cx7MlAT
# DATA tD7CT3sgdn70UeK8eBOz8d6GW025HHyfH6p7U15TfPUYIAJUJTSn+slHHznXlrm+uZws61FxURaicze+rE55cJxOcU0gXp+V8Ouk
# DATA 8Wa0KvxdVjM9WVhoAQZGYmZc3aQfdeC6ViLqqmBCGZ2OVa8BKDZfW/zu3lL1jVb1aP/8+qRq/l6bVNfMj1X14vobrYN954n+e3ll
# DATA 8s3F2ijLRyVoBeYfsq6IiYNsJ/0jnQz2NVIEQvqVFArTYz1330pWV8qAAqwoA9aNIVo3e6jb0OcUHTDqu7baNJ0WZIa7oTExFd1w
# DATA nvGplCTLa/9TuHiCm19C01ZrDTq7sOPyGiDXPeh1vj9WV+PkMZyDdbW9cbyTZMKNLy4m21k+Vm1jssOkhQd2Fa+tGjmvot1poDmk
# DATA 0TOdbQ3yR8Bw+oA4Oswe9Q/5HD1Khp3jk1FeM8tmOqzI7DWzv/TTsl5hnHx/Ktl1L0FekhyetHrHWfuGNuiiNGDyNjmwCORRT0Ol
# DATA REFdtZxQe8POoFrQgilERHSYPuBFddFDok1Ys0qid23dblr4T63Xf1yC2J7lpeRSsnr1ivrv9atreM6BNyxujXqyV6vVaANxWJ2z
# DATA NrsgQvW77eR42FLDoSvsYX+oRj7oQ/4TyEUMWIljJTapdUB0cIOpWFNrCyKFrq1PSZRbQD2tQwOtiPjRziKDDNZBOh3RUuMYWQyK
# DATA Laj+ey7mIeaRVqJg9rVeh2j3HOZ8UsGVOOfZE5M3mTjLzMxaHUk1kDhL57xk6swbwrLVkfECMlEXQgvXtzZFlFmnpRbzLlhmjrr9
# DATA /hAZKJFCex1TNgHONybKXsbFNB+q7hRw+LeSc8ClbIGmvw5A7tkkUQSlCgYt6Y/DhiblZFIRLrDAhCpqT7e6x321YU9O1Uje3QHf
# DATA E6ShKUz27f5wk9hSlN1WbF57yXmDh3pDHXZbndP8hoQoV92ip4D0q1aB/BtsFbapc9N92A48gH01ALUVDgEmTlW1eClZT9qdoyNC
# DATA QEbbAyLdKpbzoaJ4y1YhYVOu2BjsRU3CteTSYjJxrGPcN0W69Bca4eksB1qAF3wE8Hvkmw15DogTEPfXV3kqiUad/WL5/9SdI1m/
# DATA 5vxQV12OxuwYOS+O4FM26baCw1nUY85oW9sk3IkzznekVuoAio81SrOKWdXaY7U0iklryO7W8PgR5ahuAMK/nh+aF6od4BLVvlFi
# DATA yLlLlJGZ7JNkCXj7Y0gRUSKZ960aVfU+aZHfqpG4+1YtH3ThXldLAaU6eestSPr1ZiO5Bns8UJ8rKXYwgjzPQI8lIxsjvlZrMFhE
# DATA 8wQNMV/UgjV/VB0cp+Ua9WbruFw6j/qEqkH0CGBwBwmzbuZJHYS12+u76zfXdzaaD7bvVNQN/0k9WanMqGeXQLvvdrpKNq4r1tNc
# DATA AqjlTrubea9W6VVQ3wS4Un54kp22aOSq9VJRt8q1PAM04K3WsKVIiiAN8Fu1tGp6U4ylPQSe5rYEHBSSgClqV9JABGoEm5b3mRKv
# DATA tSRVzWNc4DZfArnNzklK4OkAm+n8HQk6ICKBKELsLZHjSsMNUS7xs2mMWM6TdVjYeXBz59b25tbu5v17zd37723caz54sHnbLb6+
# DATA tcVODZUgKcKU6rY3HqguY6VWWVwDiaJEEpfaR142B7Jr0FsOXxaf4pTqDYjbTHHXWkZTWQR7/OXv4BFiKIK/gcGh+LFAnkHj42eY
# DATA zdkiOwQoFXEN+y++/CXaL+P4jD6mUA1jrvTcPemMbqFDQLKsjiUxUsbq47EyI/4mOtvhdirRbYd2OBztfUpDdm5JoBKjhoq+J09u
# DATA LPwF9D9Nu/u/UlXwdP3P8pWra77+d3Xl2n/pf/5S+t8tlKPs2muPYMwEA2pWtW/xRhGoT5xbVtZWNzBMF8gWM+CUV9f0L1AE6b/7
# DATA +QJitYPfU7dzoE1s4HGhiwwz/ReYSs3fJmWHfjLKTgdwv6MKx0N1JB1QyKOuFdxb4LBeMFVTBAMDLZD7GXr+onc2aXCP2vMAgGq8
# DATA T/v73s0792+9V7YZEAHns03pD9sQfc9prygHorDREmI6ooICXjq995IpCVRAKFTbaW7ubG+8U5KY2w4It840Cil0YjllrOG1lG7e
# DATA e3/9zuZtPlUAqcJFofLAaAl8TDcEYjGD3p8v4VSpAzxTT0vlSRQVfOnatfKsHtmeNO/CaXVzo7m1vfn++u6GA12PRxNPqE0ZdMVP
# DATA GWScCxccp3daefyvk7EKnzCJRAs7qWCEewW+RbcOXIqu+SBciBmLoHNeELnWAldK7rQmY/JNIpBdffc3/kCF3bUldY8ppJDzMfAI
# DATA 9G8YxMrS2nUM2334ENMfybIQQNkftkuHZdCHrcIj/qmk9OWVaxQ5KL8qzzMdFNmL0hSWZi8amRwLg/u4I3AjwJji0IlETyahJ/kQ
# DATA Tnij9BHYZLYans3S+aVL7MihI04x+iOMKp4EO9dWp3OnXzxdTXy2FOdZv6Pn6t76++ubd9ZvOttYBzdTwKxs9R692clGoMDJZfv3
# DATA vIhovzYD5I/sQQI2muZg6PCMWUQpPennqJA/GHbaGMaf9sC1suyg9GMbpBD1e6ueksMupJeAXQ2Jsv2Z1v2LZblJ99arf9uq/h2g
# DATA zts/m7XqvuJfilAnKSn2LjTpHHVeMPmWPJMUArHri4jMbjAiDSgnkyg6pOkf0vnPTAYvEMj7W/e30YWZABiMY6r0whLtmz8hywn2
# DATA Q+5jCo7FWHHuo36FdanzVFWhT1XLGvQ2VG9qeHOT660qQyAfDE03bAaKAingHKhn8Fvr5vRvjeWpf39/nFHmIvhxNGwdo/BhCqsj
# DATA 17SKGNbUGr6Ew1/xhqVXYTnuwF5r6LGYKGymtml1v7u7u7XDNW9v/O8PNrc3bqfOqWN0tkNL1hVdteL0W9v3b24AG1NiFuktdIpn
# DATA dZlYH49O+kO+k9aT9Ka6UCs2g+Bt/vXvg/X3N5rrW5t00qjrBTqLR0uZmWDA0A8AMNRQMCmmuBd76d9U1e3lcWvYztrwF7rEpWo/
# DATA 1ZbU/1tOb8RLbg37ilvvJ2ZW4bbkaS2B1FFAg/Zo7K0DXFG8oa/D37cIXKwLkeYVk5kxJw0qwBXQBQ2/q+F/odx10KqqG7lWDbFq
# DATA DZXreWb0a0cZMI4Zc8QAz4p98kABbp68uespXn0VUYIuutWtUzfoB2nh0LClG671P9T2JKYfio9pHUIHSK8AalcQ8hpLAE8y7n2Y
# DATA N/b24QWwYep2iYaDb9Eio6s/6LfP1GTC55cb+JpNWTc6RyV4+ubaJcxAA/8pnzuTdiPSL12x6tmE+lIbQMrQm2NQ2NZAPi/hc3UZ
# DATA nphpRte7BnrcUV5qLq7eHio5mCoq10Z90muhNKeEOTtd5Af70UdaU4u/X2s00j5altFSR4VqZkm90uaF+Cw69WKIC2bPulWoFxON
# DATA 3Z+cH3bVHtTEh/QIY58slJC4S+XGm4aYtbG7QcuGnH2xNegskjF80RjDyzfUwEvcf/1Uu7nCCFg1XY4MwODE3NDNsgE8bLXIVC6+
# DATA VdXnjfXhsHVW6+T4L6MR5OW3tGGd/63xv+pb1fnX3I+gnnKsu7JJ9RmU21vaf4s04nP3eDG9jGGa2YPtzVs60EJXxtp1xXDKpbJR
# DATA Wal18fVVQpdE/p4C2sWgiT8F8ECjnYJSn5NbJ8HD/5aeRjVTeDhUElUGAQkhIwrlYSJdmG0AcdMlQiume/J0X2rKfLVVY/kGcBn0
# DATA X8IrgypwkJU4ysPeA/gCw4eO4isUhl3RDlYsEhXfoMJLBrchbxj4aNphubX+zkZz8y78N5Sn8Gqtr/613Qwu9q3h2W0dNlMigBFI
# DATA D6szGSJF4JCrdAU/6ncVg3YyGujwLXpV5rBwrRKDiDPbYRbMSAWKgPNp5DxoSPGJdKSR8xdLOWrUmMhe4pVwEj+9iuAeJCRBW1ik
# DATA 8uK7CF3/fSmb/xSiPxXkum3uzliyIyQum4F0H+G1skNM4AzRflUGfkeX896jsqHMPahyX0P9QXH4L4pKHkZMEJVAsBb9HFUIzkjU
# DATA hUYt7LBkBmJvK+X5Os/o8tUqAWdWqwN1+8CrTsbAmhIAj3pRDPhRNAf4XC0oElhqJ4G3XHQutN+9cauXDvgiK+6O+dN3tC/askD1
# DATA 67dubezsNN9WOxbEW8rKiPd0YjugJ7SoNZgbpYj5cIuKZW3TWau+V/w4a4OO/RHc6PWckPbxRpKftIbk/ZFQghjFgc5E1lvgfsKp
# DATA n1JkwQ1iwebGjMNJcc45Fz6KAweU8B3b/GldjCyN7HtVAAc8WdC5XqAu2ylgOZjnKy/p6DLqhkRPxm953ARhpbEvohX1RycAh19Q
# DATA j5vxiu/ylQQ/skl15MTUoCbIRqAv+a+ZNKp6rhxADuwFg+MRfMl5ikulJuN8MtEnCA2o7qUt3UslNA1cGM4vXdKsWGMSyLsyZ6rU
# DATA qXzMp6BpuHSJlm8SuSyLqbPIdrJigus4T9FhSnVdE3QKY1e/4Z9JJQnIpsI0Y49K/96onsle8/smpYybvQXVean1EHchvPnBvZ0H
# DATA W6AeMHfNUBMEeZIkUJgBwas4CHgYOxhT9lQsELf+VJJFGHxGyZDgaCDpmUYKWh3UFOrtj3C19gAHRFdHywMdknomcyiJFvXLPQiJ
# DATA 0y3bw4qeOx14reHxnzmn+9b9e2/f2by1G5lmObsY9XeuzrYRKDq6ilYoSzY1X9ffiHlvjUYt4F4ASRFSBqKcpzrdoJufWMyDroSn
# DATA wB2Zfhn2czItqE90DBxoS1AzXvTUt3lp75JtEya5XA52sxkChs5xacdhBOFuiD/sO1nOkOGX8E1F+wByFGV9weVehjgpYRVTpuAt
# DATA ai0ggSXaq2oHV9fYcoDf7aUU6QCpzDyLAuH3k/chKs34A+IJ+wWyIvUJ2qzoD3Bv7wfVccbUv5j/P0fIfuVhQNPtvysra9fWPPvv
# DATA ytp/+f//xey/O2e9Q3X37oGxEIJTyNPG9TzuDzvHHUxm25JZZcgFz0Lfo3yFAh/m8nkyEtZdfsJZSbUx9uiwN+rqHwCpqL7QP03k
# DATA 9FdqQ4YL/6tYi9/b+A4oKHce3GxuPbipGH3z9v2765v30oX1nZ3Nd+7d3bi3i5EPKIhAaphh+t3SW3Vy99hLHo72L5ffCj7HF5ca
# DATA tUvfTIGP1e6CRe+w28rz5DZuRzpq7KljkgKoeSGG2OsPT8EZiTlWoa2PD195DSfWyFY++jp5M7myvEJ+leyUBSl6H+YPH/5vb33j
# DATA 4ZOlperDJ8tHD59cO9pPmYUFVjzZ9ZQG2mTVOh+PnhmBebSwR9CT0BghYsgLlfJz2hIYOIXMBXBFqSRra6tR88TFBwhf0ghNJTXS
# DATA Q5XSTrvXSs15Uq51IVUrm6ad27kDHsB/lqA6J4LaEofAogH6CI/teXsPKgGgCWwLrL5X0Jqb1lI9YTg+9Qj+VQNrUyYxcImErICY
# DATA Ddn+hQY/LxMYqKi73ZKXC1rtmKUn2hv28kfwl9o3KcA+DUdlvkoMTQ+EI2ZQO2KRhC3ssd1PtcR/otXv6vJEvym/NVd7r0D1nM9T
# DATA 26r26tXlfU3GlNxNTyRarpD69Tu9Ll3tqgLLsrZEy1JL9eUKftMV0OYJc8a/yANfr/6tGmyt+ffV/cvq0aL/rHyJph1SuF18pCzA
# DATA IZWQUUQ43GiXmgEFjThym0x5io1LbhZJacp3S4vOAowAnszTZ3U7Wn8bruy776aR7fdVuAHxHgWQmnv90duAZuNtVfCu4ZmoxxxY
# DATA jZODGcvX6l9UuriD0dLKWnKJ/hFvewA3BauxHCYxtqUu7ju0shK9mM23vphtsTVq+T5DYgiXk+Wy3GxQvOwO89Voi9cT6lOb4due
# DATA RASbowv6Q/JMcbeD9lWpmYBnYKwfpjO81T7Y1kR5a3tjfXcWxVb0naOIvlqXC+gr4pZWSGyGlP68VQzU2ChLQgzN4YfcZoWfwdia
# DATA G3+jhit+37sZqERvwred3vHmfW+LFvTvwdbt9d2N5s0HO99xNJ36k7NO1m0z3+PVlmurvZIQ1gRckvISEuNUxyRDmoR7Y5OeYQ4c
# DATA AlMnXQnCzNtCBfngiqf93v3d5t31e+vvGNWR0RdOSfgt2bVNKR/wbPvKYdy2BadMHL7uIhQD8hfmC49BX9JqIIaWKOPCiy1I9igV
# DATA TFAx4ylpqWM5+VYDWQe+LMOv5atF4olXFwvocHhHBBc6oNFRabmyvHLdOCq5nlfYbKxB0RiPt6jr/Bo7f/0V6UUnaT+3y6pz/dVJ
# DATA EAhfCLEAof8mCxY8D+ua2Gzv2EXKyoidleIvsk1ZPZXxDwEjjkxhLAadX2xUPBQCk4q0pDzodWIgRdPn8Nb9u1v3dzy1bYSzhLe7
# DATA aL77clTdd8HmrTgEy7kHkwX6OjzG3CmyL+n3gm9KMMQZzVYRtbzgiJDEfZslnjhULmZQ9FJcOlnr0S1IZK7QL8hWurcfa8rxmuV6
# DATA ojhqfkt75odbL0wKoYCg+12Q513WFaHnEn67R+Dj+566F99pdTdeI/BJaOWhNdVN7OsdoR84ghDlp1eS0OrKq/EDLQBZeEvmnjyZ
# DATA TEXaUqj6gLd92mxGrYE7t5N74Gy+sIxcE+cfddNWSYOBkWjcRc8ZT6lbdg4wrqS4FQ3DxwX31H0OvEr4lthQ3Gy5vLe87zifa5y9
# DATA vTpc/sBT8XVV7vX0dUFH3x/3UTSggksyW01bP8aBlLBkRYuspF3vdM2nUF4JtHXTBXaVhmjFJVavpJKtwLtvJXitLGFN+hoJP2TS
# DATA 8PQbaXluxuJeDuXMUTeX66rd/YjCQhcDZRROqjoHUZf2Da18wohGfNdYLuPki7mWTlpMVjoBSWkWGVpPF+yBJUfaM+HRte+ub0ij
# DATA 2hBaYRouNEmIfO/6cqQ9qoIdHPaPLiw6P67TOh9ltr4a2SMDVODpDJvulJB3XTjVxwywU/i58CtxTbNhS0cJaF9RAQ1t1qNuEnoe
# DATA qMye+mLfeirJxEDO+a6/8pWoCxc81pkUdWOkTUS9BkvOxxnqA1nHXeOMEOWFOF1wmmmHPERrVJ0GRzB5J7SCERAnDlLQ1WLOMa9N
# DATA JI8aVUH8QHNUDXlJfOEgPe3kOfr7OJvpPMXBKhGOB60uKhS6qB5xz06yJ7oBnbCUynfaE70Prd2Bw1YI06OBIQCMpAU3Ib5r4MXJ
# DATA 3hbsHTW8NDt3lYLdzWEF5kpmc68QslnjAoxC8k8aRLj3xQRSC4HORQpzWIkwV+fZiB/iNUkvATpJDRDyZFuvwSSmbaFv98LS+1Ad
# DATA dWjPruP+/BLju+v33tmIMXa7o3Tj1GfKDOY9C6nPEXdP+23AlWtb+f+V2ek0VuqlM2RxdqHIMWYKc3xFqVZ0Vn8dJaSZku6FmLQv
# DATA Ck/jxTF+rO+OBSJ1cdeLT8risdQG/UFJNe+HCgVSc9TbL6wPDwothxSWN9nwfAckqiT4jn0K8MLYHp8OcuPylvVycCZq5YedDim+
# DATA K5ibvjdqrOgs4HO4LXIDyMxh/g/SNHBQiB2kuAdec28SJL0YQU+Iymz/g8YKlrGQ+riDsrLxAQblYG3B2tOu94oDmakpaRjDH3+9
# DATA MI2SDB95pQFxv+EfE4YDLrm8NOqfoFOxVQM3LqjCnMiv0Y05bFTzNnN3dr7zb/y69DwHi8kiphWK9CBfZP2gukPG0opUYWBgJkfn
# DATA +LVSGU5zpyNUj6u5o2d/nkqX66UMEKAibiz1rwHsCGW9yEkjVOBYY3N5nbZ6nSOQQjjLl/Uw3HO6F03cpZMy4UPYmE9w6TktGKaR
# DATA lHqQ6Lnl+fHaZGCeJCYqKkuRaa5GJoHAjr2tmGMu641PEey0pInGTt2+l4VshC7QQvERatdtAyV76JbjDUVEVkE+MRMgrizQkRh3
# DATA fINeRBYRjRbMZ0EbccoqxWmCwc+59kCjsDC9djuZs7/kpdKZ51y9pTZitPJsA/+EOMBgDTV1DMENPVdyM9d50aUiVCbBuepFsoI3
# DATA 89MPerTljnuk6l+4+MEem9u5F8caVwVTNdeAS8594f8fqOmO/99p55jx/b5SF8Dp/n+ry6vXrvj4L8srV/7L/+8v8b9vvLY4zoeL
# DATA B53eIgRNDM5GJ/3eKkSJ3R+MqopNcD5bCB1t/b/tvXtzI9d1L5q/+SlaI+s0MAOAj3lIhozIHBIaMZ4hGZIjWQERFAg0SVgggKCB
# DATA maEp3rKk5MYpu+w6qfvHrVOVpHLvqfP3WJaskWTJX4H8Rmevx3727kaTQylODmFrCPRjP9dee+31+K2BhstM4JJa0JGAxel4BbI7
# DATA XXt8gP52c8orcHRM3nigyYCVKz3x5G8K5P05nAZf2g0wAR8DWR0kkgx4+c32CzS9COcunbzLC0XTjWhIxY6mY/yJ0/Xbe4LtJZEQ
# DATA VhgAWavSHuKTVsyXabWlgpTVuEIBS/JUKFPZVMArW0xkS7xKQAsSsAzu5i7GeFWfhWe8KkMl9KsJW7Kpg+b4fqOLNQj6t8BIDttj
# DATA xCNZUngkeMWEJBEXYE/UKdvkkVZ22T7hptsDFHqDmSXIShDE3XFtu7PxKLjuYnrl0uCUc5LpREpWJ4bTYLtFyR56ZRNmA5D4RYMp
# DATA Tdh0PWNUpN2nYyjTaoZajZtUU4nOuLM1/lvyxdwp43yN1XEYTPVYrMwarELzBFOUODkynKbd7wkxKdYLzQ06izmiEgMvLw2WQpdV
# DATA LK0Mp3ip5Sy1sJiECXXV0n+UEjLJaAd91rlZkL1hxBDqvDR2QiyU88Tq+jaArBiPJPFwsrBYSrN79g47xXLmRQ0lewH+QG811elf
# DATA qpYpLR05rVtO0dap5ipckFNBT04c0JPT7xf0JIcjIV0r6KaXbGdlJqqSdpUGk+CdO7edDte03zUO1RsLxXTricrqlMItaP4o599k
# DATA SFmaC/ivQVKgMHsiRgAYtb1aSxzGnY2bU/Lex1qo5RzuULMJyV4ivoBPJErFOmXQRIqlWhuHOOKiFpxY9YnGYXQarWsOdpNhthx8
# DATA IGp8e2tjfadVX1+V19jE+wTbCSnuT90WDbjKRJuUjQxEupYRJYj2h8uzwTkn6DCOeLwvwVEBbV5IZhiUX7DaSdW8Gqwiy5CYaDH7
# DATA frU742EcB5ihQAV7qxC2yRABzzvoW4l5LLmwnwEMP9ySr3CsLWEQiOsUBLMXgeBLvpxdwkdvH+31DqbDacxxuRxFG7MnM7wlNZTm
# DATA YECAPN7A541rNaZHCnj3H44Zkr9gxOIXjHIuPGdpH2wfUlODnBjcjZXjjOWmSjYT3SjPvPmsLCrwWC94SctqdDMW1r4flcB2vVa9
# DATA YB7q9oS5jz8mNKH+1qtMTJdCvlKVAOsC0Kwn6dhdXtatFqbVR/YslXDqcYJTxgarrJFNmvD+W5AGwPK7F6tl2p9oJWAcEbCiaKY2
# DATA Umv0OjKjcS1mskHABc0h2KxhNkZL6vwxgmmrooZPB2jwwyIrY36oSi41C03KiXnYGVd6w/n+cAJ+1PM6XDgBB2M5uRiDQKQMdc2Y
# DATA 2XEkBJAen6PsRs1To8qLyvOnavcFNWnqdSUiJBtphTwnb5/Opj4oPP/+iW5j+oerZ9ZTPJPuJ9EROKj5zrBOBHkhAT4g8QjkuVFd
# DATA UIHzFEgOdSSNw/IOTCTUwMMLBOy6GYLqtNvFTdFZZUD8Uq0KpVkeD+yNQU9hNHOtL/hPt40VV2WPMppfVF7gBBUCwcZC7IacoCiN
# DATA 1AzcDfHTXZPiUqFx03ipSYawGsWOd9ojyCLWGk4no6m8OCHcqdriGwuKaXI/qVugCNUDZKRh5Rh/En+tMwVUbdjagIZlDqYgHOEp
# DATA kjEy4esU5V8GQoknQ/qJcCgSDAUhXk7B7sLQKYa3KSWeQd8vbDVlssR4JwOIJ2rHBNxfsBMehZDfbdo5DIwTAyTPPP/F2aeAkxSc
# DATA fXv+8flHmHETEnR+ev4J5M8Mzj6V2TdDB2oeXOg/GAhWEez329hjRnD6CLMes9TBL0voJwRm+gyr/cPZC4BvolqcpJ3JuiBTCLjf
# DATA DAH2ZNCLulihAQ8VnH0h3v8TpgL9JwAxT5ax0h4wxCiAGEkZhxvabUdHaB4L+QLCWZn4U5/7ymQe0WZXJ0PVg+9/hWmif4FJSj8G
# DATA tCsxMv7cqOKGZ6CLzswqakS7LBAjZSgk+idDBlGAIEu6pY7DvYEkInkJCI3huEzwLTkAL9Ka+pvAJJ2z56GbT1UeKJIZeQv74dn/
# DATA oGzZYjg+O3suayucqCV3WmRy+QIRvqBhv8Ss2s8BGL9ErfosOEks39MqXIT+n1YCM2U3A9oLqv6VKBBeBmQwSA57/rHtjKsXl2AW
# DATA mkuhkwgwnAJh9KCKxXTNSsSCJCFlHGctX1AIGHqTGjwsTz/XHnQO7RMjjzbMbgGG9zlm2IUs5L+fjY6WQuiWCq3h+suMrCbJuGeb
# DATA O5IeDIPWcCzsAJJi0xwF9ajUocnQRrhRKFqmuoR6ze7+/2ulCP5ScaCXGgimDgVpVQpkdxjNitZ9mVU4Xr2nsys6rMQoRBMNKdC1
# DATA HlZsd5DRHIcDgZ7kcBDE5RhdWRtheZ/fhHvFZlNihbD1guKUWmQNZGgsVBbyJTLwtsgLUWUM51ynvv1ZVNaPolGNkLnhq0axMheJ
# DATA Njz4sixAJJ3+NZcKVK1bzwuJZC0OUzILfyQteDpeKRmiBSsssVhReuJn1YzpJ9WlqiXxuTSeGTyFqVNqSeZSnEsLsrGlJSIYhkAL
# DATA bxJJSuGjXB4My6gaGGG6AnUNIMKQD2E+V7q8D66JuGexhwjMMIhdrrHCEePmHN88yzXbCb3Bs07qmv1nsVJ/x4uTNkl7tXoSmuQR
# DATA WOZMTHzkoprMixXKdQC7qY2GPwti3vKKBYtdpSsoHr6wV1vRVZl7ANT4a9N6tBHiaiRPOvhm3UVXv3Bv2uuD8KPd/fTbF4QDszV4
# DATA LiDYbIg2XTFpqWWdTsF9S2kPJfeGFXWskyrsMmQbE+V7ToGnc5b7Fk6kwaOKSc8thLcE3bQ0m2LmQWk5rUwnHZzyfbhSCF97/7Wj
# DATA 17o7r73z2qPXtv+GfNu8Xl+N6husaLqAaxYiPgTSIwwcsigKFdcajSO7VNDokYBhBLF6x6QUWND6VbkIISrZDOasBorUTueSHiHY
# DATA uJJqQXEuy5GM2k2kL53J8r0pzRX2u/SL+Z3U2lgjpa4ao2XXYSTPMxff03bcGhM8pyhQq8AkrqeRK0EdzFsYquAwWTrFlcttOqCV
# DATA y3837WH6XDXeklm6QU1muZrx6QZ4GLuFmKlPjmZJBnM2NSp2fy2E0VTYUg7IYOvE4AmBiGmfciOJhG6/cmPvloyUBwYurBRyE6uU
# DATA zf0mviVrDVpVx3nZbIwJOZvEyjSb46BlpvhFphCM7Uali02znnjwYX0mEMdhVZbqKmK8DLzhLbFpxhJ0xXCP+u2OYGIAmBT+4AeO
# DATA t1+uvqc0zcx/ZYIje8acdKkKG5nn1VDQVNNVPVrQIDsNzXx1plurMVYOX1GFeDBMEktthiSfUGWlyOkeJZ4Ww3WS0OZMuU3yFzk0
# DATA iXGAHvQmLW605ODG1NIQJSX3om9mTfhAZ9zQsCGeeuIVU0u2UI7NKCYOeaqgV4PtyXA0QpS0A4lEG9OlSrAcSOaFibR6sWgzZ5dF
# DATA y5I4iwcIWivdqcQIPkMT8Or9SmJuqdFK44ZybzeSnFz8kDKUB4b4pqCMcpcCiE2minrWBr2OHjdwgEtuAuZyN15P+p22UFcDQT+F
# DATA ewtFf8C2Z1dSXbvkvmRVcaVbkbvl0YidJMOvDqN2H6O3s3epd/Ax8wo8Mo397sz5djwyJHIDQF1LfCukK8euPSGt/DTzDTpsk8kH
# DATA 8OLSt43EhqEFbCwDuepsp14+PP2L0qzCMYh1qwiuD0qOb0C5R9qvb/mM9QWq9nLlk5yhMgn9tso9sXQ/8E2TnPuaWJsDOeoYkJc5
# DATA f3LmScXeFec2UpYLPtRNmzRnkP595nFS5yY4/yXoGgNTM3r21fknwdnv4cyJlzgXgXcEUAFSWMqDtu5RXX2MWuOvz74FbSUojv8I
# DATA KuNvUV3+GXfgtxeamRTNRA727d+DW/32MWTwIOXM1etUmHPcvCnPFnqLfpsDV3xdOrWFmqToYGq98Lvll5MSJyCLYChate3SJpt/
# DATA S9WovHbQjnPc+A/cscjbnxSFcLQsKMitcYyZg6SzcmV5fDAFdraJdwrSyCn6Xmu1xLbRahWNN8HE2GrzK4VQafkJ5h/UITUgk7gz
# DATA 5EQAsRBXpMUM9ZVSjiCtZ9TvkpaTwrZIfGKzLPwiqx/Z2FjzRVg3aI6TdnZksaEKcCrDEQV+ypwwaHlGsQntc5iAZTrumxo/b/fK
# DATA qDjAVmYMQrmMYTMQ/Xc8imoqYRgaFGvyHfwDb8X6VAm/KoZxUnBSNXZpMjO9g8NSMt0jLA6AD5HTl9jNHekObxrWb9tvAilaHqP8
# DATA beQ5NeRwmnqXD+GrNF2WLIXXccxUgCQbCxbA/9a4/SN0zeXiXe+RxMbpGuhoo/wGDVSC7V+Iz3qV1dQhzW3Ug6maapCMqPUN3a1m
# DATA 1tRy8kWTp1m7jVT7mw9T0XSgw+98ksPvlgEAr6izBP5SpgCl5NfU0xKrBMz7YtJaaPdotZACWi1gKq1W6HE9JXaT6iWpMnP8JDqe
# DATA nZcDzAiRg/46Bjej8OzfcCv/nHbvnAYhywoJduU3A4/JlFXOJTKMco4iTKsNO/q357+FSqAwMqjCJv8llA71VwJBic+5NZAYCav+
# DATA FN/9CC15KMMJmQBFulIgXvuIEi2BrvwfjZzh2LIXQLtoy8I6AYEWTps1CM8gpwGDFI8pJVJh8b9GANdVxn/hQfXK4d+z478WF+4u
# DATA 3nXzfy8tLb1+Hf/1Hxv/taVh3jFRRzQmBA7S7ifiv+I3xeYkmOVebwKpuKSTA0t7cb4YsCRqvMye2GL/BD9S/OUjwjD74p99fNiF
# DATA zMjYRn9cp8bi17otlditZDjvmVJTyfKCZ3m5B4AVvckxGXCrFuSzHeNeCHcXwsrPhuBAD9HTcJD5QPq0k0e7qVYMDYciaXctFjWy
# DATA kRUn36gu3WkqXOnOcAwIqhoGCIPQtUcrpXUz4BAUvmrC2hSHUvyklzIBSM2MMIxrsFV/sLa9s/V+aOM7mchOVO5Bf7hXCG9KbFfL
# DATA M1l6hHgqvkjlhseAJajZweOyPkg2iVodzwTnSZv7AOpf2dhaTSZkhpIyoWjVnCUdMcld3jN1BjTunOoHXNKuNNLJXl33DKhXlDUi
# DATA QpKYuybNbJIyTFY0G3Q30VNvRnFyBX7afhKVvfZQguuABwFon5eYt4GPBXuCPEFNtHPD8m8PCK8LjjKnefqoBfaX6mj2UYBzQwx6
# DATA f4cQUgbWK1IwBAJAYYakj4+aeYtswiU7hYViSa/4YSxNmt7Z2AD4yveRqLdttygqQ8bt8nHUxiDDLbTdLaOPuXaxHu4H5ENKev8j
# DATA tA0w95ZhKOLAFz1rdyTFyqR1xIYdQPCshaCIvuU4lyE7Mq/7eBuHGZ4adaevEhss1HjaQx26+pkQ1mnNsQ5Tkjew0h7WklG8taIS
# DATA 1ZouBSVjwYXF0wT/wpe90RmG0r/XjQ3rhWVUSLFgyPiHoh2gMBCUHFPqjXsynNmTx75d3oeg4ZPFpdK9O6eh3zERSsrLwlc21neW
# DATA 19brW4DZWV/f2bA3EkXIFzGi3IQGkAu/GB7S0+kDvhiP4VPCdtMTMJ/C8TAYtDecz3zQpx9XsSIzqrhISMlpMioW5Q1kVhbXMuIt
# DATA Uqwcene8QLCMJywGvPRpQA0ViowjMAhV66OMqcgV4+OFBzKKrEBuO0EMybikhiquacZwOoYDj0JE6kGKOYCezXHnFiX3I3ItUwHj
# DATA oQ9NzttHdmJM8Xie88HZoIcJewHAHxbz41MvsKBetB6Vv9/yY6ZMcWKTPTjWyRwq2Wg8nBpPbDYqC423lxKNtEEGh5tYD3c1JVrR
# DATA 62RNI5XSj0Qq0VQDZmJrU5AOmGcHgEzirK6nitco4zrAZU7dw7gic6GGA1MJnIQgxLwsLHm3J4ViFlZi3pQpBV/OFDPWlEaGfO/h
# DATA cuL5xYWFhWIxGz4xe4A23hNbiD9Xss/7N0du4mJOkHdidg1bDmxaroYcpisEAnQIO3WlDCpibmay5FzqWZ8MMzf3sP5geYVkS0pz
# DATA vv0d7395t0CJocD2DgzURTHVAlLgrqRkl9OZXXPsVsmRkADB09EID8szGpHWUloKqS20AWtntvSi4aZFhUVxEBnKmtY4EmIfnBWk
# DATA a0RVuiNKp4lsD7xiUrrXeAHKP2wGREF64L/jO6ZsvBjtBeZk3DOz6tKuHQYcQkamuhwRzkqB1TKNeYQZLSUKDm/W8DJmGIbhqZOW
# DATA Fi0HAo+LypRTkNZgOjrISaUqtkOdislEOZ4H1JaWRxXlblcve0D5jg8nlzmYXPWhxA2F39f+OpYwbywU8lkzfXrWugaGVRrwk2eI
# DATA RFE5MAZscta/XnFa4Yfn0bJA0kFnVvPUGqCae10Tj0vfLeaLVPfy+Hy+Z5eISDc5qKOYxM3CXp8pMj6MsbMo8zRl1okjcdq4wEkj
# DATA /ynD8vNuJPPRXPD0kTx5wJgaPx1+RnkF6DThB9y+zFHC8A5XWsZxYebhwjl35jhavOSx4lJHirzHiZxHias7RmQeDq7gjHHx80WK
# DATA 358mj7mcJ5H8pxAPSoiJJKGPHJj/wtVNa0cucVOw0jTBHXzfom68osQxVGXOkCtPrxbCoqSGVzZZo1qQfBa5IpmKtU2G1JLgqptv
# DATA SmtaM5VL7nNwRlg+kf5QmH80S7xAanq09mBreWdtY721vfF4a6UeWoG20juJw49GBHGjmbqYW/08XXLny+T2I0izQbBQltESdzco
# DATA XOvR+UnbLMgXE5T+Si0H104ZAFxOKv3bo7XtR8s7K+8kLYigW+f6BV9G4qYNRrpc0ewQImz+2XcvlIyphzpqCUgWqEGeE9HVjq0v
# DATA sm7Ugba0acbCOkpmdKOXzNToKYLQEkpBOEt5hFY61a7a9DRj1kl5GescBm5fqgkZx7FAZZc5czVA4jYyIte36qthOm5pnkOTi4ST
# DATA Z9S261vvrqlV+CoKFHEg9n80e5UJGUpavmg3jyEOTgxBsDcePo1ReT2aTuLKXEKyaXgil276Fk4zkU7Sp2GdnZn6EiZ8VyBI2auk
# DATA FkZckDnzGKC5JWRyIAJaEkmk1TQQD+OgqXuSE9lWZ9xr8HrClrJgJX8TZIu5ADhXwFxSUknDFTEGuebkjHVd6wE0j340ze2B24pp
# DATA nbMocvnR/bUHjzceb9OU7CxvPajvhBfLEWj0XScKXJCB8Ane5eTaQsGBiggxRK/qCdFTngDaisSX8Ox3qnxkpiAIC1GA6xtMj/aU
# DATA OgMt1shHAgZGYww2qP1NBSsiEcFH0RhwFGLEFELEMVyUGMUGGiNltgaPI8y2rURybAHXnVsr8Z9EGWFZAq9CG2Esq4Rd0aiMmXyu
# DATA gDAYIROUrSJkVQmoPemMjKdg1vYgX+bgQMP2borpE+dvXFswudAifggaxV9jhg62DHOispJ+ALy/dKMzwCmhRhMClLOLNCXgZ29/
# DATA P0L1zNqmLv0IAi4BrDNoYzsrwTruEEKcAzpuDwx3RcgRGgFcoZdJODKks7619iWxvGei4hkaiPQKZqkPpEBqnS6Yi/Ae6Qgdxk30
# DATA 8KypJ5Oig37MbKHxaioP4wJOlM8j6wSUw6Oz+HSpiVAnTHqXDDxLO+bPBKRSOoDZWo/TqxGgXw12BJ9UEwILjJx8JF+V0wf71ZMI
# DATA We84PuyNALF2QHBH8qDVZfzJhGXJt1uYo+rdM/QDvp0jJ9ZX0njgyfAOcRRtiOdtTYZILQYp5DQT6EVxCaTRuRQcT2X7YWNPxbX+
# DATA qOTv/pT0aQnta+SnZVwZjh1bpWrLKxe0L7lFOXK2RgRPBxlN8SwsFrN4nVcQZYYpqbsI2YUv4V1HlOeB3J8FjM8XbZidZGYzM6sE
# DATA UTBdNqND6VKB/lB2VGqVmSvZjknK408MkD3IpyFvFHn7mr6JLyHu6V5IMU86whmuu+YeJSWR5Fxmhdm75zgX/YWBJqmWjGWb0wry
# DATA UqY2rvQSUf4EMsMWcDpKmU6drmVIepgnN9fkoSdxSE+kKZXSLFxPLKFkmDn51Rqur8ahK6UN9IqvYi2GSeeIEppkPb68s7Z86SVq
# DATA OJsljBsaisEiVhslhsvxYs8YEm7iJVStGU6e6cgKmFpXP8iXwUNEZj62e897jrdFs3eemf4kubxIdC9LqkHhdNB+0u7123sEshKm
# DATA 6aOv5DiZrqamdmHyRGpgyMHZ4tLecNg3/dPVkSSjPIperlI/G1VxwGs6/utYqm6mvpVVrPb/SSX7Uw9IqjpFt7vHDAmjQJaXJKYJ
# DATA gDVwzl3cIo6Ggt8NB70OZuXm5wmy6xAALRMP/UgV4QPR8i+XCy8V28/fPh06nv1bERp49f3kgilqaWOsnwZCspErEu9nrEwozUEr
# DATA 8ULjp3TJKifZDnvdZzTDRu7IYscaC1RCYWSqV5dX31c+QryrWgpsFU6uddY6wlwLd4hzYMJrR8Ylyc36Q3Gczq+v3tiskzXEVlvn
# DATA 07NrtAerxbK1KS2igOUsyQRQH2zhxJFImnaFGIRP9UlkCKwUCxCbPYo3iwsLCnGiM+wPx55iTTuxQXJZbVWtYLAKhW7haaOcMKnz
# DATA KSZFreRovlLjGTcFLcmVJFWpoAtzlzZUfRNxYiFNH2jw5OwqcFM02k4gFAXQFXsT8RyrAwGKCkyI0Qg0Ppi5VCr7ZskHf7YYsDb0
# DATA q8Yw9aG6mkYVz5FLPjzTzsJmDtAWbK+tP5Dwrai5V/o+kxRZ3bWBcYxgueq2+2AkYvETTIOIKInzxGEtcSWQWt3JYXti6BVg6rlE
# DATA jBkFKiCVxAGowlDPMHk6LEuC0Bkdpa2lLZPhIElUGNey2z1GqOZUXQGclVbkYySqiFa1COKsBiCY4l4o5VWaAatLFMqmDuV2cKEh
# DATA AtB2E6kM9zHy85OEZZtrtF1l0L1JttITTmjd06oAWjaO2GQeqcV6ooVWcw+h4mgYnOwOaDVjdl4ek8R5snp7YXFhd3BqZh0/GopD
# DATA KSVXos42uFtNasoTQf5H1tjhggTFPScoMn1lS5itj115qQBAbuEdEXSsYWoCIn6eQWjwDQIF5AGzS0Vy53Lno0lnHp+b1wRCKjog
# DATA B+pi0UwRo6hGfwfXFeqWPYUa/hiDiQXvqsk0wFC5nBfNblWJcsqvhMg0JfBKl8I5P6CRb8CO0dYp5SRjkPWR3zKRWQQlxC1Kd35a
# DATA dLJk8ZvWYQZzI7WPpDeUybg82btTONg7y9ut1fpmfX21vr4j+ZnU5uSAjE7LUE+56Y2owbIf7difpf4CWMXqrHoBGGIXbripo1Rx
# DATA uvRUVQ3tb523UcgRNm33GR2LtnPAhhTceyjOnOIA9yZ7LMldMhAjZPqrv2pn8AhYggiOIFMZKVdiOAYIRt4eBMYg4j6slcaKT0Cr
# DATA m3gC3FdOUw0jD5E5DzDqUEwztRgp0EAp4WAYXhxhWcP6ZL+W//nZcMypb9qAzDbkGu27qSG5+dSAl4jtJYf/dr9FDXAjco1mFcmC
# DATA o34rD0Unj5IqUQXap4T46vDerOL0efUEqKJqxubyOtNBufDEadG3fk7ZHwxQQ7sWrPV/PMRtKonkhrzV7BhzCTpQJwUDvcgP6uXg
# DATA 4qasjgxSlri5mDQ0VBm8oxY7arnIfWoeVKwGeX5125MoQYTe5vj8yUy+qwEPudSEMS4x6V4tdnL4+Xx8M7EVXrAcSl+FxwcMGU8W
# DATA yDt3Doo30615qL+Yy/C4VX+0Ic7uqFVY2Vh/e23rUd0B37AXd9VxHaf1bu/R9huOEnTfLwf5vMMxW2UCKaNpLWUlv0rbJqe5zISg
# DATA cFukXkbxWxrC5VXOnXkQpbSRjOs5qzIap1lDMR0A1HhespxiZmIVZ/gS/swpS8MbK6uyxlpCC4BGOuepUMjF47a6UEyNq+USPaSU
# DATA bDtkrwVZAgnbpHDjNhiEkkJu0zvqoPfIIubkRq63KvY6TcNKNfbIksGVTOAKAktRCJqo5Zb7gNQXs3rfg6sKQTvEQP3cfBbeqnct
# DATA myzkIkMxY3278sUFarHG0SnHBQhOEU08VRhPTQd00E7EbtBhxkYv4ECihMHLG0mV2UvuKeebQKuDY6NO97nyR2LMVGxdHBo3MyTD
# DATA hM3NhsyFkXRhcs1QAk31yiICusRuTqdTufUbnLKaSPulGGNVvm1DI6WBcWiJOKc0bntNuXK5ItGXRAAzff6TonrRrocVTSaevPR6
# DATA l8UYcQA+hB0FeWU9YyottLxuuoZStigz6jhtLkvMqbVCebMdx+w4KgmCwQLxwNMRv2GkxW/U5yCeYEcaB2IxDTqbtlInZ/gnJ2Jq
# DATA Ex45ufwyihedWNc1W2bbYpurFdyRb1XI+O/AdGUWzYbo79ANBSHHscETTSfWFsN3rHGAaxQRBvFXce/nUfCXwb27d2/fu4g3en39
# DATA XUMW0k6p4MnRA0V0vzAO/9YTBl4rGKEB5eat3Ur27+IPKKNJlr4OYkkqjxKIScphs2Y5bJrT5Dho2psXZUwjupb5wFYeb++0th/f
# DATA 317ZWtvEEKGt+uPtOvcN1CFUtGAcuwNl0Xu5cBiyezohMGY8O8clWTK7/XhRS8XyUjK9839aM00O1SJNoz8XndeukmVjZ4gJDaRp
# DATA HmAyB9panWipMEz0bsB4UcZw0YFEh9qxt6/r80fBry8XRZ3vlJkSIJcyNklEDm5MQzak2eAGNB0ISnslWGFQOZE0ZvREnJHX6yu8
# DATA kP/68dqWe1pOa0PC+QCmppsHrMPW9184ayG95s1ZmCnwacnv5ok4alVVm/Hg5UmkZZ8YU9BDvDlcTk8zcqqlTiokc86xcBLOY3Kw
# DATA hMARjSct5rUtZqxxMjKZ2EXpJZINutac9IFPmAdcZnOafDm5JTSYgJpGLh7lIeA6k8nxeEwD8S6VhkTvwYZPJq32vMeLZXXjvXWx
# DATA 8FfrrfsPN1Z+Ul8VoyV2OhDWsVTwnwfTMf6Yc+ncl9tT30/L7plCMUm60Gn15Obuvud5NDOFH22D+mHeCIrpGeIu5AmI0pi5mmmA
# DATA iiW3K6qZRoo53mAvkzMwrXRf5kg62XKn0H6aL9FUHnven5ENL3t151jE34VV6/JWqgvbw7KsWt9RVsJXYS+mjKdxJGZRfOkfv4mH
# DATA PiOcSEbDxBHEZ9PdYb8P9QXkUFCZ+09v8/FZtK7Olnj11sFLWievxpZobf9XbvtKbr03bxZOQtcUJpGyZ+1OyDKTQo0+coFzxiyL
# DATA Wv5slZe3vV3CrpBpKfvO83h5nSJnJZ40nSIvZr+6uF3sZcw1uY0Wyax6Ger3ZEhF0oBg2cvse1kGOC5cGdawnPyvpxkLLzTgKSZG
# DATA A07+JYxnlzMjyUyBXIuTcTkz795V2Icum5Pv2raUYVv6vhMWpjI6M18h0dV0bGsYHUFfx/6loHjSU6n4PRx+Ib1DXC1lwa2uqOMP
# DATA Dbdzn+0geSJBMAilIyWX2Bo5pQyfHddCCWwSzkYuyQlXwrgUPkyKuas6M+Yaeg6JtAwZNoxMjqhjYMT2OFTag87hcDzbiXN1bau+
# DATA AggW6ENSf7S5876Oo+xJeIAL2DIsq4yS6iSkhNEZIfIjQFzRAGXFel6izWgrAaddFSOjSEf54OYLhdna+KlRKJGkEd4uY5X9gcN2
# DATA W2raq1321C0vraMbj5bXEqpKtFvnR3AlTXqvP6FzUh9ip2uigArjScuDJ88iWjXkjMo4X7SoGVPEwKPJUxj5mWNz+vFVtyJz5iT6
# DATA gpi5vxLU0ar/dG17ZztMLEVS3TCrSVe9EPuz9C69fav7SSo3PX6XdUzNOGKeGLTHncPek4hPtlwWut0Gw0EnelMmoDfUaa8G0wEC
# DATA J0S6xh5kjWkPOA4jAmMKJY7ZG8Oy106+XF+aSkY17IIu1kbRuXQ0CbaQDZLgXAG2Z0JHeIq5LLKWi1SB+4QctHl5hJ9azmD6+eyu
# DATA lwiOqzX8wBgJ/XLnULxYwPeKGRjgVio38QhvHVp/71HU1w4nk1F1XgO9V28vUKib72GYZrkMKmMNE+zTISUt1CWz3RYgzYkdv2tE
# DATA J1bBs0rQfFwGv8xRRMGZQkxF9Uk1aFjuIKqqoqN4D0eICySe3w8Xl16vLIj/LVZP4Oophsi4mnpiOvDGiQMWQeJWeTzsp7mXuCUN
# DATA Dw4osPkk7I57mI6YjJRlqQMajqT+8CQ8aj8rg+kdHlpcOCId5LMy9ze8HZ66FVDMaecw6nyAJUzE2EFXw5VHqyhdCqpDnor/7keA
# DATA pHCD510PBozCPBpbhaw8T2XeKFYE9xkUxrW/lOHmmBJ1XBl+8NZCdbFYrHQQmKFQdJ4Qtxg5QRQoJBpo+l1k8hzYrC8I3gZcSlxY
# DATA XKJg1PGkNYrGvSF40oVLC3F4epq2ucKIN+RkiWPcTGAPONrRV9tCfSKD3BNORDQtyXmm6HjdNN4O3LbxZRkswRAMKnW2pTYh+7P1
# DATA xol6Q7TiVL0FTYLsOTBZ2t+Qu8AF6Ka5skWastZaSDquSorZl4s7KyY6aBjYZeSZxQToYnWpsrhY+aEQUUa9QRTmYArK4Amj82Bj
# DATA tX7/8QN4+EgMXw/ObZPOqLYQ4ihKfhC+sVB9AxnenTu3q+I/4+v8tDtCKpYRcT5+o4cJfcKqvsi06nioZMoyhMFW5+FffY1GpjrP
# DATA emDLe53GTDaBRkqXJMnCLAevnc7iySRMlaUwJQ4Lrnr/u3G/c7iX7V9cRTCVQpJSHBO2GwWQnBdP94oWZAV9OX0JmJ5Uj0BTo5ap
# DATA DE3V++fQoHZnaxTk4czWbXoVUbltYqduZBMhi9qQcoz2jMnLq7zTj2MEFZJJfSvL44MprNZNvFOQ0HegMGi1xOy1WkXjzYqg71ab
# DATA XymEKsIdaJZQl2uNUOnTyxoGmkBa0L0/JCifCR96WJOh7S/TcaT4cnk67vMdPg2UAZgcdzAQq9Terfwp8agi6IXhI/AkWeagVWRe
# DATA 0zgqA9/Rv6gkko1czAO5FfowG5oZI1MuA/mKpyEKt7aJKjDpAGNIl6aTve1AFKJEj8iBqQl3rSGyx0P3WPa1d2SnIaWinmGZbFWh
# DATA zpEBxQR78HcQxFDteizuxGjSx2fxDzwda8Qp+FWxwRS8lOKiTKDXWnd6NIoLXoBxLJc0HPjVwDPH3yafjAaxIK9WO+70egwxzbJ8
# DATA P6uFUWgpftHojg+Tkk3MALqC6evkmIvB01fg5STPpaYRqxY4LSjZ2i7wxUTNldueopoL9apjwdNDL4HiZw0xnxfwu7LQ0UupTpOe
# DATA Ts2YC1zWGdQhAcBUay8z4S7PyKjPBW92R8nQt9F4s3LkEq0y2FZGgwy8YLctcPHyFWsOaQKY+D3Qc44C/zIIM7Mdkru7vZe664vV
# DATA aiwaVMK6TTF8mZUqyxhI0HiEeF710D8L6fBIqCsnnANDLZ7dXbkpGpmTWeGfmFh02uzmXYjZ1eoNuOqIvmC6yK764oxoVlOsHT8B
# DATA oq+coVOaVUxfJ+ReSantIabN8qP0brbF00usHb09J4GTEnaJZC/UcEoTRWOhmV2hIQKknS0Ncpd+81cxW1r8cruqUY3S5kmWbFrK
# DATA JcJWNslpzC0h6oqGtdBs1Gphk1otWIetFrcI5jjuHQymCKxYgK/tfmV77cFOfetRKdC/33m8aSaap+v0p0AFlAJOxXKzJU5ix1rX
# DATA kvR/Idl77tLOnyQubB/HglbrUIt25QQNy/BJNBpH+71nGf6fNlSvlaZXgRrmSozpaZ44CseYEd1Fe06XakSLzv45OPvT+S/OPj/7
# DATA w9k34t8vg/OPzj8WF56Lny/O/++zzwO4fv6xeOzs27PPzr46+/r8N+f/KB6F+78Nzr6CO8/x5a/PXlSCs/9fPPNcFPfi/GN4+/nZ
# DATA Z1D++UfWcwH8Hyp+cfbp2XPx5Dfnv4LK/1488uXZ18Hy5lpZXP1WlAU1PX8T2vXJ+T9BQeL6p+L7b8Sv56IFToOfY4NF+WdfnP0R
# DATA X8YCKu4pm3S4yysr9e3t1tvLaw95QP5NlPWtaNTn4u9XUFqufnOlf8KXvxTPU6WBWdz5r3FE3tnZ2dwu63EpBeLxb7EXn4giv+Hv
# DATA vxbX6bWPRIW/8Y/ecxi9wBwoZzjOfyU78Cfx8yPxFEzRv4iBo8egsV+p5ltjdv6rxJihy3rrbTFWrUcQ23MfDEZr7y7v1HHo/mfK
# DATA 5GEHRbv/AD/ltH8DIyAuAuU9h/6SlQU7B43AS0YnF+4tLIim/3+yWDni+Pu5aLjocaLB0iCpG44NdUj027Pfnf9KzC3R4EXIMsDm
# DATA 4aDhYP6RW/U77O/n4uviveAnvfupDdPxAZ52pS2d34kvX0A7PxHPvSjhXaz+ayDMF/L3cx5GJMBqAPrtuDrPPofRs/bRqI/egInG
# DATA IYVy0yxm8f9QDaJVglR/D8Rjtwwr+1yM5idY8UfiYSxLzBu/+jVP19fnvwZKdwtAGv0T9uTXZ1+IYr7EkWhPJ0OzlafpTFmyQXSh
# DATA 0hxayA9n/ypKhml6LrjEiwTj8KwUnswvkAJhJf4yY1mLr/89OPuDmJNfIG1/jTPxlXjqG0E+L85+j3eo7t8AOxNlfYXTK6lMcLVf
# DATA iSJFE+CuuCeI8uMKbBp/cf358/tM+kIGOv5u61gQn3t37uBf8XH+Li3dWbwnr/H11xeX7v1FsPB9DMAUVG+iyv9D5//GjRsr0XhC
# DATA odhRwE5KIIVzXllt/CbdYvQ02JKWOOnoRWESGLTdO8LzrNQGy99UEOny5DU4P8nvw3gO44jAmtPv7QV8GQ4X8pGxKkyLlOrKsfoq
# DATA WOgIzhdzVCBLx7JAOkuXLMNWiy7GpQBPNKzkFkeBQRz3CzfhYFBCkFMOy91v9/pwbmMmXQuFJPI58EjB636B/FDyws26OAgA5xU8
# DATA 98X53zO3BVbNvJLlMRAWcOP4Fh4UOyOJbJYM9wKZrajiYyhKPPUVbu3PQxeZ3hC4RecLjZB7An6I0BdI5Aip0WrQJXFYa48m0Jvh
# DATA dAIXyeKoUK3vGm4viCNOdoHOsJuVRc4ZIQ+SdoUwrqQzo6bA1qjdGxcOh/GE4Tz0rRIlDzKnLq6Fyh+QvK/km2xvEW+Db1rvCUUI
# DATA 4WHVKLLI6hpRsIGYj+c561U7xh6c2DqIlyh25hFFTeLvcHewO95dCGeqaOnAgoIPEAlv0VK+FCJFgMIcCI8gTrP4KGQPPC+8OP8H
# DATA IAYQMD/FVwSVJPNMjwwkCehVEgJgcWHpTnAT/8xs8L8naY9FA6Zg1XgQQWTjRd/KUuxESe6FKVoKmeOXIFwGj3r3Vaq/rajdRU+o
# DATA IB667AimPvq7KbjHgHM4uNBOY8aslSjGYPsAGqooAmgRoYs5xm/gxSmukmpi7xgU/kU10dZVCmZhPhA+u7vwQzTGDYbg5wDf0Dcj
# DATA GqBJ5Y17d9DBBhmFqlb2akOUsr39UEabxEEXM1YhpmkvRkwC8BWaMG7+m2KZgJpITOTg59F4KLMaUHAJP08rViWs2gu7wygmfANz
# DATA 2YTSEXJmT2DtiF968dl9yRlsbKLyJDill4xAYvwM2CJQkSOb/x7WAtAWneieZ7tuXkX5ig/AOOAq9+wVBYsL6TFDW4h1Twbt2vae
# DATA q5yrl5+nC8yVfQaGcxBI+HTOhKPup7BLGSMquIG48hyPQM8TZ5McnPJ7aQUnlCJZIu4TCYD4AAZBS37g37RF/lwauF4NYJ4kDEMc
# DATA 7A0nh8HW9jIu2PrK6vbym2KD4hQ5R+AiiHePht1pv4eYOQa7Gk33+r0OIBoniEDcEmzMogcfv2Fm5ilpJF8XtyQ9jdqQ6oTMv3Fc
# DATA lWVKfqkdjo3GvVJzKslclf+W0EXofQO2AzEN3wrZ52MUdj6WujFU2PmEnvNPpB8mmGu9A6VXC1rWu+Ql4IxVpRuBIFNIpDISZVXw
# DATA MZjk1mTYisWDg25cwAplcrAaJQdbbELqSUkYlcHwaUHSRmU66RQr8Eu04mhUmMG7UN77KkC925c0CnzE9wl+cFb/Jzitf0Pqzefn
# DATA /4gqiY/Of2tnQfLsgSqIZHQ8W+AyLF9pspfeVi8nxvF0RmDKkhgiTlDHfAhlxAoPyXg4N4LT2f+goUOR6ffYqNiRvZCjKNnLELKU
# DATA qkcM8EeChr9GrciXYaLpHp9gnxew8ULCDxjGDOi6EEKOrM6h2HEqo+iI7Ee9J5CwE36ygNLv6nxUpvsHlmJYTygPpax1Hm5bsCcX
# DATA ylN89r9Q2fU5bq6fW4IeCIC2PGuKhO6Yitf/iIcbNaooJxryrOigREgfWfIZtToZNewxm9j4gCBAigH6uVjzOEjEGZw+tyfDo16H
# DATA 63IHTpVj2ULY/JG/WtE1N+w0a5YMxEIsK06JmhvJQDbOYmWTXnooaaLbI6efbhSa/TD6JMnnZTIkmfiUUAUhKRIf0MU6AX3nCNZ4
# DATA DaPvyHUeYYj3e89qYWXSj8uhZzYRLnkYV/a7wPkLZiXh070QDUuCpUftIzdrFlxjw2WiY8YT+/1pfOiEAUJ98fGgU5DPiD4MhgUj
# DATA mnsYK598mnQMcqd1CZGKfaMLyN1QYkydK+bRCjYvLhxFk8Nht8Q4CA4Cn5minB6wostkJnLjRAhXkofCe7ffuOO5Dfws+G/BwnDh
# DATA 9dezeOzq+rbZ5qrgBWIr/4MydhhHP+Cma+trinEEaCOQthJkC/fEmcrBHDNVSRVCWmFXQw0pJjHUzFeJdcBOPzgohI3uIG7uDsJb
# DATA 2E3DO0POV9THjNSQBEO5rYp3lI9eND7qTSj0vnACd1qd/nDa3e+3waQ/6pHVO0TAAJo38kJQD3HCH3r3oDOk1/gtNXUpr8oUENRO
# DATA SjjhNiI64iRHnsaBGGgkojB7YxSr5CGjJpD81NNGsu0n6I4iRhRYHP8Y8w+Vv4MKqWDCiVn5Jc7+GYhDGW6JisR2cf4PJMB/jYZe
# DATA 3H9+xwaQb/hAJ2iwrNRnz8mSCY+EDjKcCfcn+8rwPLlFin9Bkv787AtRGVisPtIGuE9wwzMWg1U/s7vLhBBZbJdKgxDdys+GvUFh
# DATA Pzz54BTs50/AS59cUUrW8MvsHhWEVcTcu8xrwNnckNqQgkqBZDs5BEGfEs6mYrCC2c6PWIsRAGokBh2HBjRk5dZuuXnrx/pKxQSP
# DATA bJ4slSBxKJY2W3xJU9nSotE8/VBwBvRvDjlAglob3sK/t0KMhUCqlx0x08TibPdjjQ5q77m68MTj8uv8k/Z4vt/b06mA58XleUsu
# DATA THvIkBVlniDFRanqW3KmbmEASHhLvHYrTMaB2GFkRt4hV9th9E2UHJM6Or/2xPERC27VkKXcAi5G1I3FFvM2tzwzcZLhxGSeNcwg
# DATA GekWT2sETnNjmepHLAQsXafo85CwzqPS7hxF5QYRb7OhEE8BKogLnM1rHKIVXAddHv4I58SPkdn90WJ23CYSC6ixyfhyrdHGJzI1
# DATA 2hdYTIoHovX5MzyivgiWVx7Vlbo3RqO32MxGUUccEMUkks7kWdTZxqQ2fzcdgn9jADqTLvo6diakm4kPo35f3if9iRAE2yPaxbAj
# DATA OkZydxdoaFd8QiNy8gZdvGFeew2uvfYat9CgD0pOxQ3mv2FxXtLCrVAGEdoJUsPG40FvImSNVSMSYiuyDWk7D7fNM/LuYHlfyDI1
# DATA jvgqD0FEjNjDLuBwaa5td/BeG3YL77PIm6zGcEiOaM8OBBIIISk+HIrnHj9qxx/UFoR0tztQo1+7IRgdjemt8MYuKIl4o7p3584l
# DATA BggXT67hkQNjDIpYV2LQ2n3oU2MHShJvbQxW2kIO77bHtZtl8b9g4XZp8W51YaEKfMrq+pYgLLFv/jzqrkb99vF21KndvgdPbYJS
# DATA PobDQG0i9lgsf40sm00a3ah7/7iGjY/VwDpj4QmNuVRUTK6AGIklQZEsI1TpmXKGAjrA+AvANyH13uRQxWqOpSRr+Ko2jFAOUyst
# DATA frLe0PJlpV0dA1ko05sVJhIzVKCKGoOv2Gkz18UoGQVyS1njkjelTMvBkzWZWTn5pMX5p2McFPctUFqN/KEljjuqGnDDjdnVdrUr
# DATA 0rrcrlj6rnYFNV5tO5Ib2mT6wCbclUfHltO0VNXNrsZ0Vb9YnQYJGVUbJ9B2RQqDomQ+hbYrpgjtL9gJTyVB0+wJi5pm+ZfuBpF3
# DATA 1UrMC+OmNm3xlXZCn6Mwg0ka0Nbk4lwhWMXkWTGFZHjd2ZLoq8FPomiElkqJXxTIrRhP3JDTe9DpTwHtPADPjL3hJIyDPqAR8IEk
# DATA riSzpDfCSV8GkfKyrBqDaa1mCvbkTpnG8IoWCoq85K1nYV2az9jpMmkj4GGyQCj9yiYSdI0kzJN+7MnnzvIL+CkRYJvRE5RdrLvQ
# DATA Zh/Gk1dmIfPCt+f/QMfH8/9Ojhl4wETjPBwwxc7spAAiN3RRZcNqTLP4pnkLWtLM4UY+w7vb714NW3fC09pSjFzK+xqs7z8jwBJM
# DATA 4MoqMhLJxMtPenBcMfiBTjkoEUiioD88qDgu++HZvxqOLWJEq+IAZfg1IiSfzj0aUdt1z1m3G5ouMeywiC42a+trJe1QIf7P5naI
# DATA 2IWO1IxUaulOl4v/J7ooTveftg6m7XH3O/QCzPb/W1y6e2/J9v9bXLi9uHDt//c9+f/tRGDbbo97fQB8iMHQAnlDGYfo8dvvCSkW
# DATA s+nydlQi/XtvQElnwRIxpgTTx1kugPudwaR/AX+/+HA66akXKF7mYh6A/Buwi6SCCx12KMJrht8cuf35vePE5u84yt25m+11EQ2e
# DATA 1E5u3hzGMkmA2F8frrSWH6LL/Iqh8J3pZ7dFHo3GPgY+Yp+RVfP8Izht6wiIF9LmhuEY4t/fwkXxipjWNwMPP90XQtdTwKk6+xR8
# DATA ZDCe4JPz34QzffjEmLWM7VDmA5EQhIc9NFMag7yJthsLXctG+mXrNbxZedoWDFoO9t07C3kANenNCSirB9CiYnpCAU8liwsJmH2j
# DATA 8Tv0VP3ZyEar04V90Ov3XSBJXUuWOc02pNEpUyuYpB0nVTudpI9s/TSYYtH6+jHq0IEcvlYBQoJMtIX7JSx5YpvxWvLAqEbmb7N8
# DATA 7HE+a99/LWPfONobDictyU4LYthKrCLrTMTxSCwyIdEM+0KSqbHKJaH6LcNYyxJAApoOepNaqoIm8SLiw2pVlqY8qvdKaO8ryw8j
# DATA JwVy/bncK47a4w9Qs04vEeoLgWWErHncQbQ8MdxldPD62XBPLHDRacDmGw2fipf6wziG4ev3PoikolKcxSbj9iDuwbaHB0tX8yhG
# DATA 8eXVjswJYOpKaSoynChchM7uLZohRk3qEKE9SlVoKsQCyFPR7VFW1slhHf0oajK9B41gkdJa7Q5S9YZ2iabmEEDleFREITcCzpkr
# DATA 9sL2Xj8ytIybw3hSm5/G4/m93mB+fBSU94NEM6xq0lR0iAhVnsIByFDTGdpK9Ig3FlRIKdQF2cNRX6rEEk9Rk0NaSxXMc27NE7US
# DATA 0kag0CRrlf48vJVRkG+ViXMGK0ChPOrKDbIUUNCyaBqHIURi+MQ5nH89Pex1DmskM1XwR0lKZWbiMPE6IQti9imShngrxdLETfkN
# DATA QBjtPZ1wgvefioewhkIofthmBnEhsYNzgfZWzw7NNRpr5HMSKaeZ9MfDGxV05YthO6BEJNMY8orTkFsWiox6uZ0ZJXrK8/G2f/eJ
# DATA VOz49C1HI3/GPlKCp70ppWcjHO9PFAt89g2PobSFqOHlC2UxRtYjgijdh8QleyZkYawhUU/N6BZHODpcWzpKf4rdItFSXQTHTTew
# DATA mMZCOX4kO9Ltxe3xUQv4L3hQMKki0dl7YNG3CTJktViMAWraPFufF7uUWf+y4DGyfJlKDmQL0LmBCkMKwZVgOQA5TnAwiZI6BtRV
# DATA 9OMFVUU/6LEDvsEyui7kbWfY7zPAUrmMuzG2jXh7uSzYD9FcDXEhNaMT93CHgbQiI0E9x7XlTmc6bnfQdrEI2jJaODobueRUzaI3
# DATA dYZcacYLMBHGG7PWT0K2MTSa2Fhx7jsS4/X0MBow2DwHj7V7fUNz6W+M3XrTpJrBJXKu4jSS18sW3cLZC/kXYvG+gPDXT23aPvv8
# DATA zYD8k9Cn+UtpgU0VYZAf8A158VsoAsyk4BSNHpAWGK1aGYWiPV7mlsTYYbgGAKFO2XS+c4y2nEhk3neZlkI4Q4gDdk21aKsOMNer
# DATA 9a1c4F9cDHUprvDPxmK1qbCo5LXqYhPUroCyHzZJj2jeN1mmLJVZJgWLcTELTcdsPkv01U5vz89+hw7uQEVJy/hXSstfTLjxhfNi
# DATA 2h0BHXwIKv1h54PEuQwc4RHCZMAnSPFro7WyVV/eCT6kH1ur723J7+sbb288fLjxniWpEHq/EBvH0xFA4Uh8kv0xnF4cx1bEynfA
# DATA T9bWd0zsk2wslCQeikwDoN9orT1Yd5W2P4mO94ZCPFqTLS0UsyFZLtQqP0KLMSps+J59LIVpMsYMFGDitCkuFuCfEl8BYJVW/acZ
# DATA mumELKgByV7ewpAYzAywmFAJMSjgiP8wnPXNdP73LaIhnP8DRtwQr/Rro0Lb7GEuJ8PwcTF7RgbYjd/kYNaqjA6m7QKDef8J1Wq/
# DATA StWheTooJYrwz83GQIlqyu0DcEX8jkwAmfr/xYW79+7cdvX/ry9cx/9/L59XX1EHb8hAPjqeHA4Ht+du3LjxkFO3QyYgohLppFaB
# DATA dcKp3imNO2Y4QDg4yGswHk4PDlEiVFJzbsPAYTsGg4D6edTukKUAgF9QjwFbDt0EvS8gs2xBTHA8eUewxv5VwAsIEVJ9B1erCVWb
# DATA bnwAnmFZG7Cy6bgv6qqMqXWyTm5sCW7DxjGnGkC8x6hFOzwgNrH3DmOez1F2cjSos72+ha7+QpIzciTMrTxcgxMTznkfJphULlLC
# DATA COdWNtZ3hCBW3wKsrZ2tjYf4uC2GgDJ1POyHc9v1rXfXVur2GYxB6pBilBpx7vH62k5ra2NjR8s2Pmexuc3HW5DCAxKRppRZfrIo
# DATA at5ZflDfxhAp1GJwdpfu8OkAFTkYKUVJJhmGlrJehJza85hfAGeO3kBMJYPW9vblnY4g54F4oTj3aPmnrYcbD1r339/BKo2weaW2
# DATA pRRS4+GBGOuYs+OM5UwLggIMRUSzLwXREx0eI1bFJoRPxofBHpjYxDoS4zCiZ+ISZ/eQcqkUo2M8JrefBkyGMhIc1hid34jiaqDU
# DATA bPUg4yNeYGUUHbntBBtWHlX0cIHloxCzecbnWW1ipBNk7Qy7cIj6ZBZz2Qipf9APpSlsjPIOIhkIzRMtSsEx0Ul9OIcWzTrhyMMR
# DATA M+omNTePkW6S2X0ebNW3t22x2+kw5UiR84oqBdkvJ+fmYAhqMYwAhX8KnvO3LMYaYW01YMkHkM/Xh5O3gRycaDKjgJMQRwn9cyiz
# DATA Bv5FdWrUXQaMb9EiOFEjJQGSOoKkM5RLbEDJi3XypDdEXZysoMGlNxV6AbwkmIVYUhGmoQEeJAg1ltoQAA4kryZBsGA+1L5QsPCe
# DATA CvkyVkgFNKcVMCA/K2BNEEFrXZWNKiZ73zB60WzIB8H16aj9rLBQwqkou33RI9MsJoqsEGehttR4RO3XaqJUehGXMc4hOKVBiMLu
# DATA s4WF8u6zxf3dZ6/viy8/3G9yyjR8tijOoEsLzTm7Ezwx0O6C5+qtoHEStvU8YkkAo09MhB4Uv/HvabPYKC/dqbp1cBbCZcoyLwqa
# DATA 82Xuw5yG/I7Pp5VKcbkb+XdVHYaT5AW2Yzw+l9DU+lO9etfL7AXq8DxjodonDHWmMD2spDdVMb2N/pWOZCuuO1TsrCelvRj1I462
# DATA 0gM2OkSYdPb+5EdCHmDY5SlBt2qIzXqTXDVh5YZsA+AbnsnieZMVXRPVxW7mWNQRyOUHmzQXaS1K138PsFqJqQvOrd/G07q8TOPW
# DATA wHGrNr1pGvUQoDtKgZd7PD0qqEIbWGAzs2zBHAozeUQxmWoUnTNUI2rBQtXr8uHOFWcC66NJESwvymeu24tH/fZx0MaIujbkZghu
# DATA LAQMNnCj4vofZJOs4RWYSGUrRFWDlPXmkSBQuZGswVhB3iYk61vBoryxIoYe+E4/GhRoXH0ZPJB0tyeYUcN6lhPXMfnjARurcNM6
# DATA ReMO8bfFhQXPO0QA1Lib+My8WYvbpNjYFo0loy9T+g3JLKt+FuoUGvXboxhSnOBsiZcsqiwY9ewLcogPqSKSh54CEXpbgttXMdED
# DATA iAg/goZsSeoy6pWXzO0+uaWcCnbe6QtSsOQhw8lSKosFsRDjlwgf/eEBM332dOA9F3KmQqoiT0ZOyVUw5UUyJ2Te6Mq1ATreKwQv
# DATA UZwuJUcytoulX2MZ0Ew3o8Lv97t+9ep7WxvrD9+XOlVL2Vr/6crDTGVrAqFAiWLAJ5NZMqsuY1XPQ1AuNB5OCVb0mTtVevIqBFck
# DATA wy7VZSvBKPn96jsUPO4BHJDPWAl001ARxIh0+pDCeL/r+kEZXEqrVve7HNefpMsWUneBDkB8toI4j4kOAuXDEUk7hbABMgLl1ZuM
# DATA 93EHD197v/zaUfm17s5r71Rfe1R9bftvQnLtqxwc0R6PYkQTvRLoHAIps+AXVUVeEqGKqA2nk/3yGxCNCj2PayG7eUgZhNskPY+S
# DATA 3WI0Jqa0yFifNtHkosrlzc36+qpLiqkOVmq4QaNKLa26DvAp4x8yBDXZhiSuuFJOQx4t5dlBN4t5SxYncAiTBMQ9ODJlU5jBxCjv
# DATA nES3SrAyuSxShxgHJ5UTMgP8fkeKFwjcsvgs86vsoTHFWRohqTQxeofubtric0Wc3TqHg0bl8fryu2IYlu8/rIepLFi2JTk1s0xf
# DATA W6vmKpB0r3+vI6Z9PkfDsYQVwaAne5aPBA9gCCT0GwTMDHrO4zfoOKFUtltr21v1BwVZiMTaSI1iyTGK+gQwHXTadNAwy2eoD0ux
# DATA ZRvlqPVxFH0gBZrE+2X7faeLoJ6qyXLgtFGwn/bQaKoBJ7vHFAyMLyoMB9lvsyRoj/gXjMkTdHor7CHPbizRgUU90ajCY2MhtXX5
# DATA ERCA6SFw/eZyGDwsndVntCYadPkkA4MM2WYL47AMH2DUgGgQNG8yKH3wk/r7eCskz3M9znvRQW8wSCnofv3B2nruogC9gNoEWz4C
# DATA eujSQfmGN8nTQsgFP9J35TWHXnmgwsZWfXV5Zae+GhhtaOIeLJ5ocLmA7VRk9YU4/ggeFWtMK2vN810JCJU8x1oGLTq9NiiPiTx+
# DATA X1QBoI5PZu7lWnAia6TMnSXFGTkvq/zpSbXHYg5lITR4qrwkD/2gVYaqMHeivFk56A/3CuFNqdRoVO/dAX0RPqSe8tYcCwkl8fbt
# DATA JQ0dRlWC+MmVZ2gTEMTFViXgOwlWZ5hZ8R068hhiPG7rHn5njDe4kZBZA4toGK83i8UrPyjDWOg9yJDGe1HWkHg3JF/C5EttTy+z
# DATA RaXtOqn7VcY2xPgck95gGs15Al2MFNbp/D8n+zRPR4SWirRZAeYM5yLB7f52N75ZeKsaPQPj2G58q/hWgSFhWk0DPaZ5sygerMHD
# DATA lZvFH9hZq8FYU3lUrPp1PpqzEvf5EOjkqSD1D5GvfMhS3oc6MPJDwFh664Po+EPYMkFJBjHLH8bt/uTDbozQAdCZxmITa15LGWW5
# DATA xOjhpabh8YYpundv7IZh0fuqaDgoRLCEYvCXteBONTVAyeGp9I67phKCZGLBUDGIIjIEbUbhhNqP6E/4DW4xd/fwBWIDuAE5TT9F
# DATA zMiauFqSSC90ojfWIu038Ef51FNdJWMTasoYFN7GpQq/8FbvqFhoTyeHYon/HFWJglAa1VqTiGtPEEA0/lBMZK9TBBrb3QZMmnG4
# DATA u2iUbW6qbg0h1yEKa9wQPOut3T2LOMX17frKVn3nw83l7e33NrZWP8R0Lx/yttl6S+ybH4oHVuvrO2vLDz9c3lyja8uPd97Z2Fr7
# DATA m2VIi1R0C+XKVGeKjb/dHe8OmrfC8GIdmC1UNHbj3e3mzbdErbNEmQ9/UAxLqcJBVjN296LjvzI6aUJApf3eC20ayCq/ALA84vUm
# DATA /xVl3KqUmzer8/MwdPH8j6vNW1X61rz148QY/ji79c8W93YbjYXyW82bjaA8L/79cfn/ktaixHsS0qtz2B63OxBgjcA86pdYT/gk
# DATA KEjNixAfMQlBbhNMSr+Ni+n2UkA+jtaNV2rB4tLrWSKrEuhW+bgYcM7OmKK+2/GEkNwrwc5hpBS2luqONJXgOUJY7ehWUQEYPpYH
# DATA bS21PPmJo7D8Spl7J6QbhjcAckQ2Fi7J76d8uO0DYu+kpRxRWuynUtAW+C0yggdH0wl4HwcP8RXEoC9BOweCHU2wweA9QU4C4md7
# DATA QsDzwaR9YJjeR8O4x0dlHe1JIs9W/dH68gqknNqqb25sr+1sbL1PeYEnk6P2YF6h3pRVc137WSo2mqDzeec30KZqTj6j+Fb9YX15
# DATA u66iPaVZj51WClrxFMpETGKnqxwIqWS6By6181jj/Imu+HReegbN01y8pdw6Wui6UTtxvfRPDSd4wimLayfhcgf2IVCLgAMHBKQA
# DATA PuqTQZerv4USbQkyt4tyyytsIKyCQF7uwLXQE6MbPhZUWF4+4LzYegrMc0R4Sm8ajp/svVNQTh5GygwQwsZRPBoO4ihxAuXrJBMt
# DATA 3b3HniRwxFRzDdufeBys4vqJS00gjryNZgIFm0RlbMMqty6gXl6GYsRSwD5iMYzq0T5ApZam5IJTq3iCt372FXHI/MluV/B0+Q/w
# DATA yfaBE605tuvsjtv7YGvpxVgeptZMPDQSO7pMTW09eZmOc14H6At4oVthX3yNGZJ8ksSbaspMmAKRf1SsQRFbLv4tviWGxyx5Rife
# DATA rW9tC6lBKd/GeO6eTAXrLhy1R4CoyuVJ0HPI5KVRkgbHBXgJ6HTxzut33rh9787rZMmAq2InwiIv0xYeO2rSraCwUCqKdVC4E5Rx
# DATA dVC5OmzWcqepZlps/Mcur083asLHKYDCrPHjAGFczoCde9daxYgrLVF1cw3D9g4kImSqYvnfWL0WIr+faPIvXrMuHnAsg4eVPSku
# DATA RKmglEZ+/vjx2iq/iuIFfs25sv76cX17J71dsbg0Mt1QWjJi/kjsOvIXJ7lVUMDVGd5v7ADhcQKbM3C3xW/bRCb6nKV7yq8Qf7y+
# DATA vfx2vbW5vPNOaLUon11TPpywaia9+vSYKUrSg2VAs9I11B67aFj6+XRALINIVFElVFO5lkyjIvW9sdB0lH4ULIpmOTM9uHqjSHx9
# DATA eXOzRUcpFKt9GF/g6VwLqCcMn2Xqk5SixuqbEUIBeghb5fq3utYaHCH2AeHz5N6dU6lpYA1DsktSEYAwuZQHyACQZTZCT4Pe9fZS
# DATA JhE9WtveXlt/IAeAd2XQUgDm61G7UxlET7k4Bf9bCtjrtiTdryvxYVtIHiiNdXsHIPoVPb5j6XRfEuI7KV2rVP2pg+ItCwKaKpgL
# DATA t5jIY8AzZEh9sYkgyC7GChm8IQEHwT0QQ7X1zIHzCqKOsSO74CSMCVgInwz706MIHIEbloug8o5s4OukisJvkLyJSuzte5UrBWMJ
# DATA 4JPMnCmPE1yQMhKCJqLrV8IBG1hM3tKVAiXpxi0bKzfyalgUUslSs9g0ND1qGYrZOx7BwSvc6w1MiEcChGNmU9SAj9Vklexe3YI4
# DATA AXEfWNXpnM97wfQygK2iIRvS9EVvWvTOVbUebTxe34GK3364trLjSYbGxTuGO5w9qfeStfoo3d5aJCKwUYEcEtS7m17SKj9FWgL1
# DATA lBdhBbFPX5XkUvBpRxdBMSu9LsIRsJNlFc25F837xFPHCcNlIUGImlj+eZoEfAXA3ajb4o0UN4bu9GgUF6Q9upiKasEB24UZmK+g
# DATA JBBHfCBsyFUcFIi/oN5AunVKdAsXC9cBpEgC3sY9UEyYGLcqAIaDX4LyfTS9G12j6Apfv9ARhCJi8SVzdOAW6jgSjQLwDqh6OCiz
# DATA Z8LugK8hLK0Nx5sf68JHujryYj7ggI0SB5+7U5tIHamxBZJQGSXCjzBEkOzXFYZGWC4Phk/FF27NhUsa00illiAPBQiQIiRY0MlP
# DATA jllgNCQXQwMEALiAedYHjnWs8p4KXoib2puS7iCms90NJoAdQ9tq1BZbNg630gGlipgq8UD6xpmRhsASNaVs+lICpsTWpLo8jErH
# DATA ZWjp0QR7zRTM5DUecbEPRKbcmCWuccNuLwU/qtkCUC24s/DDewqz/FDbFFg3SjjGu2OE2EF9ELjnh83in5HcJFM2JGUk5aOJGqmq
# DATA islutXpixbZaogn9fbItmxHL4mIlnezUI/qIo98wzzmqOhS5sK6kI7xxjjDLdPc9o7D2k4jbnVBNWMOSVR6/68Qn6JB10pd2k21G
# DATA g3bNbbVrced88o63e0+GdjH0LAgB4KVNEU5s+A+U3ZyeEqxVtsYPP2ER3vrGTmttXRzEH4I3mK5aqomo5EbIvz0wHYkn9LCAQxcT
# DATA jFRTghuAeR6eHS+mcOfAmd6XcUoeMHFgiXISPgCZMWJX4Okk7QOBnBapv3VDtsSQhBmgxEn9xoiDgVIUcaE67C3dgfQj8Hg+1y2/
# DATA usMd1NTVVgihKuwfTo0b5uIffB6K73oCnIZlzwLTseWGqBap4Yuo6Rp9WZJLXQN5OpGzlT4mjjCKLVp+15AQhxwLoAjHkcl18oAP
# DATA gMXlmxsouiHEdQzp8s8Qz5Io044DwjBHMWbTCA9gMuCRDnhG/FFQ1u+agQQLoHh8fWkhJU4F3uG4N6yxJuMn2RejJih0p7619Xhz
# DATA x+JMqsnYM1EKwY4LCaqq2gFI4WZiAZPwRFfMpAbcXXXuQHvYAahmQgdgfHaApL9pKmDKMi6OODiF5vzU2K6S4dXMRDuH7UGSe6LO
# DATA GAkAkT3IhAAK43aHMHG8HEbeRJ2pwTjTgrmy5LrNVXAQuP94+/2E/+exL5CKvIeT3awA4uWhEN96P4/MFUj9Lvomw1fKKv5Jc+lM
# DATA 74jh6kw+neSjbC76Fjkb0nQQZ1a0pDa5i+5sOlRVBRfL84VEWTKOHEJmPxi3u1GOvT2dwyPD8XIq0TVUQpjjTx0VEsXwaavbixG3
# DATA zIJaSnQEQghlO5FdQIVEWkftgSiuSzYvJNaZ/dhcflBvPVp7sIUuJtidtS2LJ6SuAfiZsgLo1ndK/+xNnnvnnL14DHWgL4Y7JT4n
# DATA uffWMvZe78uaZeLGrX6me3VdWORwGISsf3bHLrFh2QU4u9aPMnatC81//h1DObK58hdtFBBQR2H2eh6qJusxJreqhW2tr9OjYsYi
# DATA GmPi6t3sNemJ2Hbya6RSbIoqhbAYM5EKWadWRpg3AAM0AAxNaI4DS8r2ayHFewrEUKu2qEB1g9GXHrWfgRIMaAAecNVz+NJ9UP6g
# DATA Ui61Pgapg11Fi30llk4hU1Y05vrhQq8bSkYrLoHooPYTS7tkOXr4iK1wSawqi/BmCGbiuLi101IRRCwv1ZKhTnN+d0+1s+QU1T0P
# DATA jsMyn3zKzZPb9053+UFfVNcFSDhliVsddgJNZDAUANTawgJMsiUrXFJAuPIT4YVY86U3MWdTLlZnHDCT21iesyMZ/RMgBqAfYaaX
# DATA JoJal8E90FFLyZi2Qk4qLboFtjrjiKOfUCKZzSwpOg+RUHTAn7FeILcNuyHmWxBJ6rbbBSzFzwIa6hjUZFQn8bvoEUhSIwxx0ci1
# DATA WzOHT+9cCu7bmEJD1Cj6j31XLLqq0dfyqxwD3ZamTw65Eon3pSTfKz9HvJT45ts8lBj2MjyZHKM8Ea4qbTwBtjZWHq7pviXTr9KO
# DATA K1WViGsDPqFhM2M20R+CC6a5TCsX16SpXFDfm/6d0JGNblLSF79McAwOBTBA3d6gZry5Wn93/fHDh3gH5AK5/ijflPrpEyFeX1xY
# DATA 8MvgGct6ZePR5sP6Du789tLORw8aWkbKEzpT+gXjqC4n4fT2TSboJycOkCeYgNlDJMPlxXcpglxKsML1vrFZ5/XuFTiYMxmgHk0P
# DATA HlCONWZZW6YJfWamWt2P/eM5aKWAjKBu8N6Cm7gG8wG0SLvJ/SR1vb1+ksDrCZ07i1N2IfbQtDGpYW2GsbcXMzq6fViBJjT1Srpb
# DATA NDImITiPV+kGNSYJDvB5ukIMCuhUoAF6+lFbtBDgzPbGw6cxJCdmrQVAzwAFTKL+ccXPLdPUIakH/vSbuaws6YKbRR4eS4wYLmPq
# DATA q5luJNYqYth69k7JoUUGbb5cNjWDUIvZdWKX0Ypo707JPE7T8ZgjD+EdbRa8YIhoMa1Yry755k3OeRm2n4jOo5tDVb3EruXsXKOa
# DATA pN1u+MHkQVbhmomHXBA2Q8aiQTk1zX4dee6BZFNuqBwZmB8mqI3szJjIsdUq9AaDyBeUi9cxTpThDshVWjpauzZcxgFFwPJSEoTc
# DATA AsxxQXJgQG955Bav6O4ibOt2OjjborYCYkrB2JBwYdxfv1/M1Ip5BXaZhwwqFqLW2kaKlskev8zdzRpmi+o8jUqebngun6HPAJZV
# DATA Cm62/AGuuqoLt5jrf4jnS2tDU1p66euQPHvTnRa68peMk7iOpUBHk1Lq0fzyWucUtcss9uo3ZM/S5VoaipfSZ17S0p7VwNTGzUIX
# DATA vFQHlGMTzTq488jZdhl2vqrAfWK9/l59y6no1WBjEClMXRQ0fjYUHW33gR/H0/39XqeHjl0Q1ydjFCFEC7QOMCptcYA77MUIapMI
# DATA RTeBukyOx+gKCo9SwixU8/MwJnYLpqsBLlAGymWxWsYrXHozNQT85ZG9shG+cp4ZUsrNULorz1c6MPkU6dL1VWvbXX9WZj3+Pl1K
# DATA EZ8qiXw/6vc0VXdCJe93gCmlquFn6uy/H9W8qZX/c1HB55Jxr1IhP8N5CQLOrYcupIbPJOCrUr4bevfLaNxdvXXajv7Sfme5sMkz
# DATA dNa9wf7Qp5nnsNIsuHAdiUQIQLnLiA8vqOeG+6YJwaddn0FyxStRnGMrWHs+m4SvWHHe8tvoDbUmUdlBNac6DjVNWsXOQxZ1ifmy
# DATA Wh1bY+9K6AYGpF8zRtq/f1OUmps12gAR2NjY4Xgci4vqJ1gQ+6uN+9Y+aeIQYBBza2397Y3W22KBc3lA2cXUeBJPAfX1na33zRKQ
# DATA sB0HLmeaaE+HSdI5HOYudP6316edg8EgPt1zM1fE2b/pxD2U2+fT819hXq6P4KflwZByLpIpAWsZMBO5FM+k3BYCALSvLMPSHV25
# DATA KryJEYU1iCrME/IzU2ONtMzqavzu22t/mKaq1iAD2pSI9JPyNHqmdzVMQIN4gVogfiQk5Q5Nr/sLB/McKVr3b7wrE9PoaTpRX0+r
# DATA nNjmRBZ4qkI8xCt8z7+AT3cHN1QIQHo7fFmljY0p0aHgR/oo5K23eCFXH7kw4YC0VV9efT+8SFMudCy7xPHMcrBnKlCTo1nlKzU9
# DATA e5d0dDJBGjy1I5tKRNmAUKDuzDoZXbr6V4P7pFWG+ijFLuLiH7WP4biFGZfawSAC3PgRZYnReZYqczO1s4qeeUBrfrqSKhr5lCQD
# DATA Jexicels8Dvizv+smbGVYw2yylUhVyfkmfv87OvzXwe0k8pWUzqYfHxXn2D22kKyKhlbl2HFlACPfm5sGge/L7acSs/ucoUl5J/2
# DATA CxE0Y3O0Hq1tP1reWXknfJlZ5sRKMMn/eva7ZLbULzBTKqTT+yWlEAxnTOrM41oek+csUc8xu2YLef6iU3U+VK8n20nS6Sc7FVFx
# DATA ZvFu9hwn/4ORRsd12JydTifbv8BvGbATjUBInJmjyNvq0xRx+RKGnUxt1HdqBH8VUdL46EEYMhBEGKCGvRvsHVOM6WjYG0wqwaYY
# DATA BAgkDjZR0TI/iCZwyPaUysoGiE4dlvB8I+oIOsMR5DVTis5ur30wGMaTXgdUmJMh7S8dmRb9Uib7FHt8y4Swz68GNZbDTNPXpXlR
# DATA gvzJt5lrJhwOvSnlCq9P4WnfpDI2mbRs7irpOUHLqLimScEA/O33t3fqj1qbyys/gYwp0rNJHAQ3H++EWT315k011sAK7jyb9jIY
# DATA dIkAHCP963ezasLxn5Wx1dimZMJWPvV6FVaXUu/xwLkBb04i9Mv5h+SSoOA4JRXvR71YDMKBDf6TUCmlPq1ywAx6z7YRf7Fg5ris
# DATA 7BxSSsSDR71na4OSlQCzgi8hr6JXZXoABAZoTfDV2FTOgDYQrD284lwXF7EbDCgavBS0u11e7/F0JFqFkSDqxaLnHUBv4dNp4W7C
# DATA JukpW8FHibYXMOae20JDwvlDC/60okUz7wCxwyNRpiiGVZ0J86q1CAmRYNQ/lrFkYgmUEEPMeWtv2D22cTXwIXXi9NgjokG3JXEF
# DATA C/BU2kMEplgIVwhCswyAGDIjpgRU9CgpPQVYEIslhFhEtIUwb9UPo8HBRErcYMyCfrv+pvi6fjv29f4pGqZJxMAyrCE/xMlLoz8z
# DATA MD6bqEw4AC2eEW5DHuR5nykaYQVANG2PoxajBWBruLeMj2CCEhNEgvjnPgIS48kHayimW3Zx30PKu7NwGwQsad4K397Yur+2ulpf
# DATA D09zqHjl6UJmIwUfzQf1HfK2xTukZoZ8sSRHhNn2cN2wJcA0o3FjXzh/iGyO+ikdQQyCTyGcByU3hfbPp/rZZrVGabGhaLLCOmU2
# DATA r7alB1FqQyU6Y0p76M2mhHeaz8YFJ/xEOB0ufXcRZOljitUj+jl9W7j8MBLBcTTvxVtDoeQvWbvljkxRsJeifU/kcc6WbW5sv2zT
# DATA +siRFYUZTKgFCRyTnLvRzCQxLo+wpVWYp8XbdsbtQbwfjct12NwoVpDVb/y2oIxKLxbMsTfRqrmF4EdwainoZ1BlaYPkXhkxM86n
# DATA gYBIs4f7DsJ+Om0pZrpjGCIslCwR4XB8JowX+gq4QCDeCcbFMy7ZVvSkh+qF0+97yfoIE1v6ksSJi2++3aF4yv+aVLl0995/IaKE
# DATA GfNgOOjQsO+CNjWn5vh/aFBDtqVJYrQVKyQv6XY185P90qX2hlQiJ7Hwmrz/M5C3rcb9ngjbpOmEbeYq6DhdprYOB3eswwGY7t7e
# DATA eLy+6h4OvlO1qNWgH5IHj1IAwXIyfUtJ33NH7FNZaiTdp0voktx5NMaiO2wJeRDg4awzpnkfeIL/AVKrSMccmqak1zw8pRABjVcU
# DATA VB+SsHHdjwXovOyzdrr38WdhdtgyYwpub6z8pG5SuVme5TGKHjem8mkiFVDkolOSahjCXMeHqt5iJdD1PdMxgRVV+Ke1P8RkQZhg
# DATA tQf+8JxcE+io1QIpptUKZdbjcYyOHGL94ffK8vhgCjCGm3hHZdoCC2lLyECdVqtovAn5yVptfqWgXRzReXMTNeAMNIy/xPlsOJrM
# DATA K5dNabnxFmbutJ3DISAb1wjkGMVD7TTpIBsgTLoMOhVDUZZImPisDC1pZnZDxkFmPkTK8+Kbaff77b2on3EfzWzZVYA3aHoBqDbN
# DATA uM/ovRlPMC4lN4KDWflZ/ANPS/0ThKriZhpNe2xjXXDRJbfRzbf+DM7iW1PKd0NuJbS2FWw15AoBWtFJFURFFTsUVscBzaWZN/At
# DATA Mm/gVzFg/A1nh7/jTPB3HHWJju6vlyjIxJkE4H23Kg5+wu880vyLRzW7kgR1WpBuNoSrW3WuCnhF6GIRW1OXVaygw6octuzCzDWW
# DATA UaLGn8CL+LPX1XPjQ6UnvbRbVHHuL64/15/rz/Xn+nP9uf5cf64/15/rz/Xn+nP9uf5cf64/15/rz/Xn+nP9uf5cf64/15/rz/Xn
# DATA +nP9uf5cf64/15/rz/Xn+nP9uf5cf64/1x/5+d+jyL1fAHgPAA==
# END_REMNACUST_HELPERS_V1
REMNACUST_INSTALLER_PAYLOAD_V1
if [[ $EUID == 0 ]]; then
    bash "$directory/installer.sh" "$@"
else
    sudo bash "$directory/installer.sh" "$@"
fi
