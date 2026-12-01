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
HELPER_BUNDLE_SHA256='fd536075c36dd931a9afb0c1a50ff51ff68ca093d6b7ed930e30d58ee44ca500'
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
  --panel-ip IP[/CIDR]      Все входящие порты и ping только от панели, кроме SSH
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
    if [[ $https_port != 0 || ( -n $NODE_SITE_MODE && ( -f /etc/ufw/applications.d/remnacust-node-site || -f /etc/remnacust-node-firewall/state.json ) ) ]]; then
        python3 -I "$HELPER_ROOT/node_firewall.py" site --https-port "$https_port" || return $?
    fi
    command -v nft >/dev/null || package_step 'Сетевая защита ноды' install --no-install-recommends nftables || return $?
    local api_port inbound_port
    api_port=$(get apiPort)
    inbound_port=$(python3 -c 'import json,sys;s=json.load(open(sys.argv[1]));print(s.get("nodeInboundPort",8443) if s.get("nodeSiteMode")=="standalone" else "")' "$STATE") || return $?
    local -a control_options=(--api-port "$api_port")
    [[ -z $inbound_port ]] || control_options+=(--inbound-port "$inbound_port")
    python3 -I "$HELPER_ROOT/node_firewall.py" apply --panel "$PANEL_IP" --https-port "$https_port" --owner-root "$ROOT" "${control_options[@]}"
    if [[ $https_port == 0 ]]; then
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
# DATA H4sIAAAAAAAC/+y9a3MjyXUgqs/1K2oohQHMgGi8AbJFjTls9gwtNtkm2TMac2hsoapAlhpAwSiAbKrNCNvavfdGeOP6F+x9xP0D
# DATA ste61not6S90/6M9r3wVCiR7ZI1j12pbQwCVlXny5MnzzpOHB3v7R6f73/t9/qvDv267TX/hn/u3UW82ml31m/ze7XXa3/Pr3/sO
# DATA /i2zRTCHIb/37/Pf50ev/N3nz/dPjv3P94/2T3YP/ZevPjs82PMPmTK8L+N5lqRTv1X1t/w/CabLYH7rN+vNjuftpbPbeXJ5tfDL
# DATA exX6zT+JJ9PgJriO/R9eLRazbPvJk8tkcbUc1sJ08mSunv7I27+O57fpNPaTzJ/F80myWMSRv0j9EDr1g2nkR0m2mCfD5SL2oe0w
# DATA WCQTfJjEmZeO/MUVvDhOwniaxX6UhstJPF1UfWjuh1fB9DKZXvrJAnufpgs/GI/TmziqeZ4v/17O42AyHMeed3YV+4SG0Siep/7n
# DATA 8TSeB2P/5XII3fuHMgR0FPijeRxXCcJxPFro4Ufp3MvS0eImmMcEerq4iuf+62QaZT7AepPOX2dVP5vFYTJKQgDm1o/iLLmc8pSh
# DATA k+U89sI0BUzAPAHbN4A0mGMMg00my2myuPWTKf8QwIjQ6TReYL9+Fs8BPb4av8YTEtAyhM2fpNnCLwBwNg/CBcLDEPr4VMHlAVyL
# DATA 4DU0vwlu/dt0OafZR+kEIc6uVE+E7Jggo05qvv/ZLUA9XcyDbFH18MVilPJ4yXQRTyPGwyXQVgDf4/x43sp4gEOkCqRMQnEAk0kv
# DATA 58FkcxM6miDgiFMkASC6IIFW2J1ZJsQLdpIsMn8JOMwAcV9dxYD5GBcqeI294isacVV8hK/OYyCUORIYDCVAVpHMvNkcpgYYOH5g
# DATA 0vbiG1gXV8ECZ+5d4f5BjFoYt3YDb4IV+Pyy4Gd+ySQJPUz8ZIRdAj1lV5WqHgLmEMbJNb68nIfYZQRENQfimvqX8YJ2Dr3o3cCC
# DATA wFfrVWxjrboeHl4HRPoAW8jQYSdToNMbj+CUBYKNgHDq7l5P0xvdb5Rinxn2DPjFNXkWX8dj3BcZv4JD3EdTMMoiDhdMQcScMo83
# DATA 0w2Q7SIGluSXGxU/yGDRF7SXmYWlU2c6DGW5WYGZwHJ7CCHxHMUQbq6S8Mq/BCRmBP44vgRwiJVlxDCFl1WtpfOgzye0IaNkdOuM
# DATA B1Pdhb0MGydCBjuE6Y0AgYDGCMhtGiG5Ib0SrZY0ZSSMFi+ZwMSvY2SCGZBUhBsL2i/i+TRgBqq3Co4qa1HFVYbvt56ih5sEaHMG
# DATA vDHCkYCfAkQTIPvrIBkHwC5p3zD3iKyVSb1kGqbzWQrsCzfAi2B6azdYoVX831UczGHzwzYAtHgxdLCcB5fwdciomcfZcrzAiVuc
# DATA ETr/Alg5TKia44hmbwPkEa6nyyKzKi8gdwtIuvVHMCteJ5zjMF0ualocrJEDLKsQx69pSXgtExhQcEyTGccLApxwzR0EIWyLDDcF
# DATA tlFsG0kThvVxQgDZOA4yllyZZ2/NRWp1VfsAmaU5jSN8YL1Y5hDxECKzJVAzYpLQFJtp2WAwNWSGHDwBTEspWJ4DZLl/sUwAz/SM
# DATA lw7JBtl0TmwBJEi4SaSYicWORi4gCr/z5XQquJ0rzHi0LfgVYBLcOcByhm2AZIGSZRmWLD1X160K6+IF0gxwxOuVIM1zd1XZ7Ktr
# DATA Kkhg4L37gMddPvXTcQRTFxEN+gSsCcoCaH//eiJl0cjZFe8Sbg6CKcgcmQJwpZMZtvOzZAJLNfcv02CcEUaAKpIMZgqQwdvAMAwk
# DATA pCppRMscFEwvD1m9ku9XQeYxweIGRja//kVhlmrvwGs0Iq7iEoQ/iiqjzQl5AxMKE5QE8FLGoh94Y7IgNoZcCJkr9GDxV7X7GOsh
# DATA a1KjFHU/7HT/5MWpv3v0zN87Pnp2cHZwfHTqefWa/ww47ZQ7hmYbZxaX32BhT0usZtdS83twA2JvWkfeAHacgbiPA4Bfi53NcQLi
# DATA fxzciHgLZjPanzkV0lMqJO5SWOwsniSIjmWIG2sSZK8F9BgUW2LtNuTIjPWIxMVpCwq+I14DYo6egtz39wMYSpqw+htFsKVptTN/
# DATA A0TeBrTakBfibINQv4GrBioAiKENYrFDlERRAjt8CfNHJSGdXwbT5GeBQvhZ6m+wQIQuGDJGkjIGRnMQdKiuRcGMVHn8MgPZoRYC
# DATA 3/FQ3gFDz66IRxADYtGhBLwRzVXBLmCcJYgwc+QLUy9+A1oxvccMxJJDBBygQnZsIIBbG3xDYPJAto0TZPD4CgLPnzaGAQunDRrY
# DATA bkUawEYIUnwOLfCXDUFEnAi4INqmekRZaKtz6tsTRUYeC4KByc6CSxDOqziOiEBI4WKzA0QUiwURTp6NuZt0OY5YaUWtJwI2Hy6A
# DATA ZAEKpb0k8HWcKG0BFmaEK0G6iZAaUjnsT2xh1gc2QdWP34QxLHL8Jg6XC7HhcFd7yNBAg0LyEfWJxS+o3NcBK8W4Xi9lnkgEoJKM
# DATA l8AWNafwHE5RpsmmRgbbbAN0ZSXhteojooZ5P+uHKDhRdwDVBQwe0sppqdCuugaWgrIyA7thPJZ1AAxdx3lCx/2JOx1pZ2ZNgDhC
# DATA PMXBpWMPyR57VYZDOteqPJsFqHzFYleReaeMyYBUR+hzni4vr4D/a4yKSOb1Bhngg+k2zUaxSGxWYsWQZvgBLyzJ9CjXMXdPP4wC
# DATA kOGA69k4uAVWsTvDSc0TXKZD0pKPUjA7gWUo9SF+s0DioPmS1SALF/B4U+QnhG/oaJJM4RuQ2HVC0tkbxcFCm0+o2uuRYXcH1tiG
# DATA 1KY0vlbxvQUsEAt2wVGwEPWCpg3ydY6G6S3JHcVx/LIQq9CFPQl5IRF7T1ScSFlgiq1mxCIZp9QH9WvYsRIkDOkVGEoohxIQtbws
# DATA vnKEGLZ9MEK7z1oHkKMZWQUBDJsRz6RJosoWkHSBdZ4RMzbyJfBgty6rbFYzxmFh0Jxk5kI9TeJ4kfH44RyezlnBadT8U1bj9kAT
# DATA Emm+YWl2G2x8O2yIBT7a1cDZ4PHE4e3kxODtaG9S2gbJAsXQ8fCnMXFt7N7sqmk63RS1THUaWMz2dBEgw4r8A4Uu87KFQt6HzIQT
# DATA egY2YRImwdjLVA8RKhGslQW4JdNLkHGoPkuDzB+mEeyjdNVu0QNlSktnHCD2cbuHS1TgxGSbIBLGYH0vwVRCnTUWAzAj2w32BVk/
# DATA wSSFdpYFhpMmfipsRXWh1uf0NsP1PUyG8wAZ2QZLQ+HERmmQvalFhshST8tSaoUkBEpfOo6F4stBBVEnb0cKBVNYFOAHsjbA3cLX
# DATA wSUz9hfBTwEFe8Ck0ql27bEeKbzIqAAwADX3rOa0t4cVVt6ByqesVzE7VWaABlj8bYDIlXFxywOZgT7NIizwV8mGlouBAw1CtxU5
# DATA lK0IEWVAkPwwJg/iAah519vIQbEhRINbLYVB3wBcQqiwMbApambAcACZoXrJK78G8z8eI2OfRsA8MlpjRg2ooiDlFA6UdSjGGq4A
# DATA N/bKCZLBbQWlME+QGbZLFWCTZVXWRHD4ZBzPmQ7ZvgM91bgIuR3sIbNlea8BA1iY97BP3NxCn3spsIZslrInhBmMw0gSt0ciKUHR
# DATA eOzljctpHCunI6nuixgxDJt1PBbSGTGUZqbEnCsEFpm11mDk0Epttw5PlMmdsAkccrYgTwn5RtMxNEvRptOaguPZWIBaFjOZqx2n
# DATA ui1lXn6zEkp5IuPN2XI+w54XacoKtzxAm9a4cdAZqjxyinKV68RSMgGrQBGITDa5XZBxT3rmZXdTMrQwq+dInm8C3BRVv2gdPS3w
# DATA LfVBG2X+KBmTHpWlIcrxiDerrCY/FHenoJ39i3F+a7HXOgLhJWjjMMPtNJiwX8QbJ9PXyLOXQ40apQto3X+tF1+cHlVPCdEh+uwX
# DATA yQR1jyhYBMpLIoYpmbBMCiOwUMFSWtzE8ZSR7NkwWB57wG7moJe3RxFWicYdCtJqvvKkzjMPva7zWG0CP1guUgBYpseW1+rIznAe
# DATA D3cfJO42zXM87cTMgomeVbPmfxZkwJFeauMDjcVdsP7Yq+tfUqwgKlCXiBjVY6WyoR8BZcyKx/el8oUimikkATO4Ttk8UZob09MC
# DATA yc+z/BDYfBIvlF9FjR+/QfsmQS01AE0BHRjkj15Ox8kkwT5cP7HiKavWnZigYJ6Ars7rofxfaBMZW5HMUvlO/lMLHJJ97OmVntiX
# DATA NSU/IwkUFHTwIVskC7AJWPM2nefnB2J6mt6ACXzJzu+5J2uCft4g4UCAdhTjvrgOxiyVM4PS4a1r/cHyfg0mJarEaNtUCS2i9bPx
# DATA 6gCVmRgCmLAYfmFFWtuttsMIxN0YNaJAVkKF7gjCG/QzSZgI/QhAMhTGUdCIgp4bXHw0maawLEWCYe6LIcqr4Fr8lBM21lzdFayH
# DATA 8TKDZRizXQFwER9X/lCKviCnA36YjJnfYjvj/0RmLI4hi05VmAY9gLeEC0/Rf5Y3GHA7apOOXCvIreYJ62QiFxjDnph/xLD0uhFl
# DATA kLS5WmqnuANkbtE8mao/WWYo5HBlbEzAhqAFGsZXwXhUld1NP7GvIUE3LXsDEZQqbWOaG00dEHGVDMmFAWinDaMMefaCcejMox71
# DATA NOLITBwoJxN/dEI+eV6vq2TGggferGHsW2FNXBrQO5N7mMzD5QT1ftTonfA2Ughq6OLzjB0KJeYC80Zvpe+fkoIoTlI3iv0UPS0k
# DATA Qhp1DwmLogqAcAy8ZcH8FsBr1ZCDYCQM33/FQSM2vk94qz5H1OyCfNrcI4CvUX2EPg9pIx6lzrKh6ATiGKJcBs020mIeNaTRKGYP
# DATA AAx3NU3H6SWKD7AgAwoxGPxYbh/Y7v5oOQbpPSaKgcleyr6Q9mj4gNLVaCih89XBy2OLYSzmYPdDnxEYrxzuadb9Z4CCyRBeb2xt
# DATA dXE3ecr/TS5WRRyKSGN0BzGKQgcJMCRKcTUHHRzmjUXcwOWQVY6yBogGnKpEA2G5yHoAoh8mIDnygzgY89VovusW4dCM/Spae4x2
# DATA ZqOgpM7DhEhFGHGBUCTiRdmMaivoofmtyQKQnXpZOA6SCc2EAvQLEVQkvnyTpgAIdpzttklFNiBr4PBzPEWuSgYjsHJUtW2FlnSR
# DATA Km9z4qbJnGkMdmtJkCkz09hcWTKvGJuwdu2ab/brlyqZZI8dZkbqyMrmsk3UpEQilzJHgWGBouOnCUfTEHGwTZLlpJg1T7MZmPXp
# DATA MhtTrotnuangF4nxIE3H6IWXlJh7nVlPvddxPMPVQu81blb+nRmLVvpcNQkVnumth14SpZBc64hLJHY6BpPmSukWxtMzgQomo+ge
# DATA AAR/wRAs1JCjb4Ae5VN7SmBc0sYBQ83ED9b4uKBVqjzVrp9bLyOnQOAglJCBFDVN5TOKH4NUe0lQdfDUFsB+KPAPu282S5HZzY0b
# DATA UJIMOLyEqu0oRv23Y5PZC6XJiQ4seVQF9GZ771eUUtEt8m4vbVUnohU6L4l3Rbm8bHpVjCH2tEKgFrVdRKsStIol8DKS/AwjuLY9
# DATA L6iQksr+PBTrISDq1nIdFpIioVmQ5CXisQE6YPcPhhavMfckwowCzxt+qzEoA8yEKYtMBd4DtiRmyue2ghuvp1RgsfLIEyTQZ5Kt
# DATA YB6gkaOQiou1sWZrbMDEwgrrmTgnpZUS8we2NtcWreVPW43WSYwPfYHQxucYPYwGNJ9mWZypoGxgolrWyzcgg9nbjYFy3thVe5fl
# DATA RLfmAR4gilAGzJaIqar4AUFqCwMxriTfimzJKizLZTCPxhhBR20ZvdtXuB3QYU6OwDjKGx4cgZ+mOfvJxpuyMo1CdhPcsvfQ8qqA
# DATA mg8mSYLExfLV6lBSpigLK4sBWObKwuIjdkpFFf/AEnZXQXZPMAQwQzyHdV4OT3hrwyJPERfiB3JET34U23NM5M52kBrBXzsCS1qO
# DATA NmgvAZkopDWTVk4ecnbmadnu6jxMHYxjhSeJikXxDLP6pgsVuHadRJzgA9r1lEM3pOg4CUqOYkJc2e0BABuSv11FLJXThdWDCUY7
# DATA UApov3kVDTs0STFMfJ2OlxPJA8kWKWYd4TMnPKjEtxXunXobweUlki3GURMFqUERTX6ROZlLSkwL5J5yb7IqRYKRs0gAAEfRSVf6
# DATA L0mqojeMYbMjSsQ3ZSLsYpyyyYHhoCmZVkXLRxFz+H81I+NxDIMlp+CZjYccxpb4Jhpp5LvqCCina0vCI1AvRAg+h6UplICuK6PA
# DATA lavlFrMaz8itDHgsIr6zVnxZAbYJbEOgm03McCNuVuivyg2WV0GYlqaxEYfAYkQQ7umxcg5uEuVgnIDMIL2KgmtXtxnpqizNF17Z
# DATA eIytpwV0WalKkk8wTXTGnFfsfEvesF4R+NFyzl4t1TN35oXAl9IJR+6JPslbqtLpiMtwxicL4n+zOQbezRwt6SnrZlWfeDjrYCA9
# DATA QcjjfsBEw9s4mLPj1GqSeZYPSKl3M5Y3RMhgvBMmLLWPnTvsWCDwQehjSAUjB2LsKbkrwlalvVmYkdgh5Z16Rqm9z1vKMtleBE4+
# DATA YChEu1nr8qsWr7fHiPUfvd5VFYck3Rnk7iTlSLt4aWAbZelUEjk4uKzGQjvGjhwkmWc8TVopJYrBLFuTSieK+TpqRmV3JY0wQP1P
# DATA FH/WqYRGLc7oWnP28kh+hLUwLp0hVHaWYhFgSqtSObdkDGbKZcMu2DQMg4z0JTb7MDyNMQE03vE30pI85a210rSjYpBZ5unNoG01
# DATA T54OlarWHbLGsmbjDsXWoS3J6yBo5vgGeb1BowD0ly/R8qetwpTBOK+wgsfYMv5eN0GyeEHFVmHff3CrElTMjzwwrbA3Ws7Zx8Yr
# DATA zS5arcGICu5bNuSD9JSzJi20UDIFB2sJAgrdzQrYXrZCj9W1ZOJJThxvT52BKWRcZs8K72fiUYhi4w25rXic38rMKbNRLUlOlrfY
# DATA kods0qIBkky9EBil5U0FmQ/6lxbs1syygHq8UYm2o4QDa96aDXDiKPQ3JhMXFNqMUkWKX60KrSOEyhVon4yxbTk3Ex1YuWLpJqKb
# DATA IYVyHDZz7DLUPOK1u2BJ/rNZHM83F+km/uVEKJ36prBJZwGSKVvXHByLKcWC8VQQGy6Kl7m+sjkmVzNnHBFDl+WQ2K1OOKZdIA4O
# DATA sVCtbR7JKQLUxYnvA5FYbjkLLNTI0W1vuwYSiUngFLVPoXjTIMk7QWjgXXobDnVAN3LjCytMTCfioIMarRyUbRsEiCUxKWsuW05Y
# DATA macmyqDQmT7eAs980ZxhKcgkRdsnhj1jJ41gtokt81RjkHPBBKRh1UuRWOE5WLCRCuZkRkqpCKoO/JLgHHNv5gwE+WjRAIdNjtl/
# DATA mDCHyji8hxplMpV9xcmCalrMSvKTrXpRuhwuRssx5+cbXzwsTDq+ZiyPgmtOsSeNICDm+DyXQ6S1By1WKFvJSjJC86LqbziIcjKJ
# DATA vcXtjPS1lDPIgLh0Kg0QZzgOePMr2H3XyFdR1KWc4Yvzg/s8CdoYAZ15M0knuaYeGMFLBSUvUfwGndsknYiYZ+whB8DpMIucfEHA
# DATA MMtGq3SFaM9BrhbL6oPMcdx+i4Aybzwjy1EYR0vUaBlV6GHVAzC4yyl1TTIcf4HxJFWPPPOkBSCNkduPnU2xJO9Zp3hoLp63ccC5
# DATA K2yGHhBvos8qRcbeYFZ+3AQmlUZZFSkjjCN0l1cxB+AqnUuGtv86vmXkMqtLTN+KtRKCJXmGTHXOmVk9/ZAV+BBUPpoDIHIfr+Bo
# DATA DR0qy9brX7EDHnpbvGyJqXpxXphI8A1s9CWyguWUOKiops7JDWZYnuKQeKIt5dQ9WC4MPjATYFcMz4vTUyjUN4zJmHajJEg3Q0z1
# DATA wINasHoHIyewNF1hkrbjUjF7sbZwMA502XkpIzmMxyaYjVuTHWNp42G4RGsp83RYj0VfoIaydqHkToxs3yJ2aejSc9YSkzskn9iS
# DATA a1pFkwyjWbxY4iFXpVd6bLVS0ka50FHoQpiRSgjfQIv9mSTartH4eN6uN1ghlRx0w9i2Oz05jbZuh+GB1+VCHS0zPmDtTSG/iZfg
# DATA iV0WarjW05RDopZuB28v6KAqB0tQibu1d1aOIuWQFGvPDsYpdU0nXNkuSo+oTjpkuXFy/KIiqTs29JbFs27iqxlqgZfrQu0wuztl
# DATA WKNmSEnYKqpC5LycoUuWswQkLkL71WwZjYW5NRF9YlCoqiqE5K0gR9Ny8lCnKCK0+RJ4SsMXBT6KySlxcxVPVwI0yKTi8UinFKgg
# DATA X4R8LOakIJJT5nicpaWpgQCW6yQdIzp4cssxp6whs16kIWb3jUQMm6yyIJynWWZ3RMkK9+wD5ghrV1lpveT0smOBhRuHT+HQy9pH
# DATA oY7UeeqYPuCNzipLdMHP5cuuT5b18qljYnfS6Mr6A/ZMvBBVQNBGbhBgQBPIMaKI5RSDCxSIRiegpAKI9QS46tX8XRPXOIvZYblh
# DATA /WZCBXjoaR7b6SdI3ZInvOI+1BGX4a3KSeETBHykjXLtpjEfcJnHStiZwFTNKwZCTo5J7EaiNCqFgKNIKoBAqiNwAc6e4KNcmCvF
# DATA 9jaoynx0xE7Stp1KTl6CpwQph2zYz7ZyvgfzusiQDgph99irrLKz7exRHc1k9xs+kb1H6ruJzHiKkafqfC73zUGfAiyoigCXqIhw
# DATA 0r63kiqBCWQseNS0i2ewJjWEXUlFSSI4iUAOqPPBC2Cbk1QSR4oHUTHeYCHHcZC9kYsGg9yMNI8c/uU1NCKoU34tk68qkZj0RsCA
# DATA 99BoA8sJrXG2OG7UBHMZzrWKSZIjJ4m3BnzkEMIMqxJfFQ8H2UhutMfNPKMwnCpNQB7XwiwIMxplLy1wCenshUr9UiUvUjw3pLit
# DATA Tdx8yESSwDCnA+AsAE+vIWXGi6psRJCB6IqO+VKyGS2c6rtyL5Nw03XoEQcWnklSDlmOKhEBY0YYR6JDIYlSGrRfSaXwFoX7M7/R
# DATA IebZ6ObHfor6JDr6T/QxSjJN5tdaUJmDKpYLmMNXOu0DLDRCD1C7du1nWuE3+XZz5QNciVd6Eq9UEU1GM4e4ULcI2JBOFgxxWMEt
# DATA rjO8gB60TeVIWFixy2SqjVZDmdCJOTnKz4pMGLLZNPxDPD86f0380rOwcUNH0DLLy6edKgxAoEuYMPhRBRZAFlPOorGTgsQfLqzy
# DATA R1D9l2DCHzj4nc4tjGtbWwHJA8QVTJAbM9IwgIFElMsYm4NJgtPhDD0xI8hdPwEawqc8ctU0ZfNQ9DnCRcbjjWwKwqDwZOqkihnI
# DATA KTvABj1YeAbBt252A/LYzJmeX1anQnNLBTyxwjuJK9KQxwCPEiwnInYJDEvbzqmRqDFQPp9pI1KPk2AK+9SHYkGxSSn/2mPhVDhh
# DATA yWpn/pRLxcpnWJCkRUcCaGTIkTbEIe7pVEZSSnDGsqfQ1lcRF501alzbSiS6aWwR5bGJiaJkcsIp4myjBLLNi9JtLLG6NnMrYNNO
# DATA qYigM65OxLBakY+M+pjOSKFGsVL/ScPn6Q59q0PSB4qKEPBRDCef11bYLLldJBIMGbozt0LV9qlPq1qVG6+mlK0CqNHOouzrbAlb
# DATA 7FoSVtbBb/wJBCyrpmmB22WdLk+z9UilJpmu08l0SpZ99KZKKRSAAMK/OABWyNatbcCbQV4nQ0+ICaN1IdGTtxJ0cJRb0cp3VxKQ
# DATA rL2T5ndTVSlBkmotIVVzMNRK9lF6ki6NgRxuoVRmo7Y/9dhaR/K0Iw0yWbH4QRQAtP0amRPJlP0GJguCzk3pMw6mPlBuzeS4MY2P
# DATA Yi0D1VdT0GpqG9qvqFDCPIAxWScd2BjXo3kyGldLu04TsQgpL8w9D7QQ8GO7vJJdwkPtdDvGTyxkYdUZWT26E7MfBN1PATybXTns
# DATA qoEOii+slChStTGjj8uAkZFcqNItRG+de7pUG8c1LVdyXmHzyY9DXgA2VCueVho5SCueW3J6gWExLtT7nDNAYLOPkqmLQvcgijmv
# DATA ivQa8BH3qskxks496RwLF9G2xo0zklghtzXoACZExQksnYQ8v1imjA+1dut+RFrKaCHrQCcIhDxfgBWaEs6dIzOPQqFnodCa0cqE
# DATA 1Bs0jyTOrJl4D89EKjolrA2MkjnmfySTWBsORqAJh4Gu19KLOvPJGmbF2FxeHlyTKh8uJeRnetXYbdnY9SRfAsCZaROXgUL3m+EL
# DATA +Gxld7nOFu14M/sR8aW3FzpnpU4EakxkQWlEqDQIPQBNE+eyuo9ZztrQUF/kM9NjR5LKsLAX2lr/qnVEy/8L0JXIgkx13QqsHOSU
# DATA K1SRf6MBOrm4qL943laNvHMzOmaDeY2iakpg7ws+e+Wk+KvcQTtsEYRcwiF3JgoEI6d9KCDRMsDTaHaSiHVGb3caArcMOCFZ1+9Y
# DATA TbkjTzupwxIfCFToCWBS2fEPBKI9CyyBB4sIEWvXlKGM+0DjyDpejMoERTGdMjh2mi3yZ96LbqJtkdzg7OncYcFYzgmzxccFYKxd
# DATA L0xcTpUVLIJbuwsdZrrmCx+RYySvHINkYhM9QsSUwcHKjufyN5TsilrxrpJ20kAU52fpDdAyFgwFIlOpJfAKlUjS/GbNuSA32uHI
# DATA U8WdMkuVXbURtdFQlaOiVa0fsC9YVoQLj9CY2ZJDBKRrOUh19wG6hKWICoYM1BEdPjuYEMaGt+5pHEtfNFWudqf+BvrY0DwyUZkN
# DATA 1uztOI2OBPEofJiQyy7ZZaFY3TKRVdwoY7KxYs43BWNQtaH8LlY0VvuYxPNLphm75hRxtXUblbOiOYNX5UFN/dXZSUo3h24I0SAo
# DATA 7Lki67UW2GYcnPOBqam6AWbL4OY0XFzl0nMMhMPftyU8xBZHdNKPHScUeARrAVhzxIbAchx55Ckz6hWGKpN0San3rGGBqjxeIlxy
# DATA mi5/VmBt+MyegibWNTChAuPln1MS+yJXbVQOp2nxHo9GmOCUU5LFnkaOU2AoZSoaJsfhdDwyd2AchTydyl6nNjsFC8T08+zxzW7F
# DATA esDz9DYYS/wqtdLT+KyRgcV78OC60Sv0jLEGAu5uTOlianUTaCncs8nH9Xj1KXuTvlMwBg8+LtENgkGtS2Wqe5ZaLo0No45MhKLK
# DATA 0ghYCmexVE2mIFU9Dsa8EREzc+25skuT4TgmDYnOTjQaNf8ljZ2pomdT9hCm8w2VBJNTEHE3aW8r5cEXHYRxBbNVGs2pXqIew0h0
# DATA 6IqFjSc7bZmZyngm+V8lDAiYsA9tqHX5Nzk14bQzpVlshEvsCPma87MHwiaOrOoQY9u5rDuumvShMcaxsGClqDWwLig6WalXv1aV
# DATA fMDybRSos9aalGtQ3aao2urjyt5qUvEoTxbk+OMzvBKsyqOk6qHXRdQ/FSnmqa4FicJBVIYqpxqpXV906LRgbN7Lnu02pQmZ4iJV
# DATA WcZ0vGHKjpk0B+Uk9WSJMnUqmw5YUfEdRBq75DJqolNJHXcABQEcmbnPhxANzJbSFZDnQh+Lx6p783GE9Z00t9nkCi6OYW0xfJcE
# DATA 11AgKhQel1qg/ChcSdngnBFOu5u3tilCwtUS7lFDeHSZ9jqyQDeVOqWIOdLMOqhOtBJR5FvacKfI7GF6q1wgHjSNxffEofBkwb41
# DATA OUOFgfpUDBUucEqZQFTigaxYCmWWdeGzqep5RfOlWunmHR7vOp4GfPiQypQvxWPPLezKhxVkMqm/Qau8IanbOccIJxqwRqHLM0p9
# DATA cM70XjPblXkpwrCPWlO/q9lGOXUVC3sAzHTebcz69nQFUD6RtTY91FYRVOkCN22X3PmerpBNtaExd1Gd3I0ePIKj88QDz5Ts1YPk
# DATA jgdowUwRf7e4LzsSvIUOcaLj00o/VYeh1swV5oAexdQkJptkUQzSXbKREWOdSrZHKDVEUGSV+abTHS45sDGcZLavRVfQKrf0CFWb
# DATA F3mP4EWrYX0K6UdCJ7QlxraJpO0fk1qPVfd+nCcWVT5P+18kOqLLxUhlURQJytTPkZYvlTmspGFvxXUtBTdZ51KeFQaMD8kVnSP0
# DATA 3DdZ7mjj1E69SPDoIggYTqJmTUUFLj3pwJwxE/8K6q5MDuMkvo5NUgTtOSxAPc+WASdGsZoMk5zGTolOFKpjN7UNA1C8zMzXrNPq
# DATA tilMlhpmcS6VbQUtxOatrhjJdNSaon9FPIjUATs/N87EVC0q6aLVMl3sRuXbatiUqPB0oALnqmrO2ZbRiu08LaARSsBn8FEaOC5q
# DATA JmRx7mCxKHMWxB2C1T1ydFM8WR+/JxV1N48WGGgD62LMExIm6fyWToAWFWrj6BuXnIO5WZk8nJld1XVIsry5wrp0ZkpMmYoArBEY
# DATA wyaXKqR1FpMO5KaErrc6rEpHpsRr3iAWjw2prMboRZFkiFOH9qykRonweRJDGqLeKImc5sgf+cPUvQsMoEkAIQE4C24nlHOUmnCB
# DATA jODUTZCSKcqHKqXqbjkxXlhKrlKcPV6+b9bJqqqItmbTxrnKXET541b2hnKuVum4j00+eWZPFTJXeYJ7as1hZzqRVVJpypzHlsRy
# DATA A4RY52mmagNXWHBgkAHgoON/nGg5jYqG1htU8swzUTrUceRM8UOKuRZsXwmUIGwxeQQirkogBGqYmqcPWbo4wbr2QrdV41dv9v0X
# DATA wRxWq1mv9zjb50qXNrWce/qcBBU2my917E6MZyt5hsxhTENMqD6gGJPmpouRdsk41awlfQT4mlaMh7Gbv6gd63b8Uk2TSi01mjX/
# DATA KPVPl6BdUENY62OqLFbyn/M1H6y15erOsTMikopZflnZg1RWbUkVSzhUYemMBtCKyibDFIYoCXVKvBqiKJh2qyqtARJRyOK42ge0
# DATA /l0dRkCPj81iXMGepXKAXx3gypLJcrwIpjEXyuGMuZVKUY4DQJXzUOey0CdBUzeviVhZ8bzbjh4BELh7QAU78k4hxQ0RteSoM1Fu
# DATA dX6Nouik4YIFj2U/lOVGio8+yKj1HGu3wlvAWiaWqPdyCZFyPkSuZmKfn0bbMCWtL3UuT3CwpE1uCiWM5rh9OUdSZYy5h7ZMjZ1G
# DATA q4Z3fKUwvyPRsQ9MpfGnmGtttM7116h82xw9wbtJQ/Q0Uog6Vk6McBqDVTWcrVt9k46ny2lY1e/nNMGxOYu6Wiydsv9oSBnJ02cy
# DATA yVazyq9X6EQHPeSLvKz4zbpimlqAqXmwcqc83c61I4XHTB8+Jm0sKFL3dCFrfQg+ABmly3fJqdJAF7XQp7jl+iIp1FIIDDNiu47t
# DATA +nPvEn21D7brizc86+KNNVekqIQi6zqiyNG8OeNDeRy0r+HbEqQ2dPIFaaavRVpimZKVGJnSlJx7OCSPufCekXU3/PAZQzYbPFMU
# DATA xZTBtatf5G6ykCNTxTnqlP1hn99wyn9QTpg+V7lasEUlXpu56kMXVLRAF28hDZ3O/dq5U2pPPQIFyJPayJNgheDlL52LrhyHG84V
# DATA 5SmQmxQ6eA6WXCRnxQJTdm0ufcllXdbNNuLHe8zdS8zOMTaIKIO/VNMRUGB35xEC0H8gVQqxcNQsmSf6OLakr5pLihCzCCxnleIL
# DATA ER4bwmusPLmhhYYAmgVNYyI6G8i3+VSHLBWFAXq4DCzppkgXS5g/kodqMV1iNUWdLujpcwSS/quMDZ0vzi+4R/aKEeblELYhux8P
# DATA vBh/OmtNonotzH4jaDh7ntiT5UNcc2WQuHRUMp4C1NOAzlVlOgcC37lwaZGnIc/Q0GpSpbYMGV231t1KPLwyKB4kJ5OBGF6lKgSm
# DATA +iI3pwbTKwLTInXWJW0wVxYTaOfNLd/HB08iddfdaInFmrz8XXIP7wXsSY5tVHUxlTe3pUxcd24CoRuuNyiz04isSJBSsxgv1Lt6
# DATA Q3mYjPpySEurFHw9E0Tspfjn7Jxbqgkl2duefebDKtUOAtV+w1JPc0o6nlKXhPi0IGeK9FG5m05Jf5qUumiSSBx0Zoc8kf11avpw
# DATA AJPUV3I8AJneF/sn+/7BqX907H+1e3Kye3T2tf/8+MSHB/7Lk+PPT3ZfVP2zY/q+/5Oz/aMz/+X+yYuDs7P9Z/5nX3u7L18eHuzt
# DATA fna47x/ufoX3Qv1kb//lmf/VF/tH/jF2/9XB6b5/eraLLxwc+V+dHJwdHH1OHe4dv/z65ODzL868L44Pn+2f0PVbT2B0etF/uXty
# DATA drB/inB8efBs34bJ39g9BbA3/K8Ozr44fnWmgfeOn0MnX/s/Pjh6VvX3D6ij/Z+8PNk/PQUAoO+DFwDxPjw8ONo7fPUMYKn6n0EP
# DATA R8dn/uEBzAyanR1XETWqreodgYH+X+yf7H0BX3c/Ozg8AHzhnWHPD86OYAjC3S5DvvfqcPfEe/nq5OXx6T4KU0QhdAIIPzk4/bEP
# DATA MxDE/umrXd0RYBf6eLF7tLePY1lz9mCZcLr+18evUFrAvA+fOUhBRO37z/af7++dHXy5X8WWMMzpqxf7gu/TM+jU2z089I/29wDe
# DATA 3ZOv/dP9ky8P9ggPJ/svdw9OEEt7xycn2MvxEZJQt8ZHD3RA7VDluyO7OELq2f8SaePV0SFi4WT/T1/BPJFCfJdCsO/dz0/2CckW
# DATA PXhfHQBQuHKaKHwmiiq9Ag8MUXwN5HXsvzh+dvAcl0SIZu/46Mv9r089GyOAY0Ouu58dI1I+A0AOCB6AADGEa/Zs98Xu5/unFlXg
# DATA mJ5celz1T1/u7x3gB3gOtAiLf8hoOjqFueKywg/Sib8L64s9IGHyGnqvYBMg8R0pooGx8Tcb2LIZe5Ug/cPjU6Q+79nu2a5PEMPf
# DATA z/ax9cn+ESCK9tfu3t6rE9hr2ALfAGhOX8HuOzji1cD50vY+OHnmqQ1GNPt89+Dw1Ume6HDkY0AhdknEZ60EtzitVD1cfP/gOQy1
# DATA 94Usm+9s46/9L2ApPtuHZrvPvjygrSjjAJAHghOYHfUgeETK69XYgMTLPzT1na4cUTJSK3JYnT4Jhc3GDgmbIxu6cAvnaYsTYhiL
# DATA 9jNOsaAFH17iqsqSGy+clw/IcYK5h8phfMNW0JLMPTJuWDuWnoIbdXgI65SOUz7zi4eb3tBtEJmHftNhlo6xSgIVjWblA1Xu5DoZ
# DATA W7AX+OUcs1clIztnwsxhFBcR5lh7litEplMisKoDiHm3sC2QHy1n4Q2KX/C1VLuEAc78O1OnDr5GKXYE6qj0n+nwo1xNJDdHzuw7
# DATA GLiSNt04JeE1AfKSDq1mIIpTCd4ts9wh4aqE1bIFF5PCDM8rCsfoTGEJqSYLz72SlpWcWN1LzhdjWNcuW7dP6+BkZs4inEkqYRUz
# DATA 7gPxJRu9VJ2K03q9Sh09IJMoC0Y4MYRXvz3RF4su5AgOZZxZpy/40hmMV6oa7ONbj5QpcYZbxR/desvUE3WRXZEziJRqVUSPbJyN
# DATA 0FxdOWYjFq88nKXk22AnlSp4NFrqorY4mxFqm4CTHyIi6V1VLs+aeymjk2TS7XCexCMMvAW6dpTEVmo/yl00/0Ms7vcj3/8hvZ6q
# DATA U5g/QhMvyVT3BIe9wNv6lmlnWZOF79zK7CWL4uDzYzTdIHu8Il5VJsmKwW/ybeZe2T0qXFm1UGqr8zbT0zdtXWEgSh3SUmYnbB9Y
# DATA OTbXlaKF/F8pW0/t+4m5H+UkN+xm5OX1JcDlOnXJN+rSaRw/zviRO+zp3nQ0dVVWoE25Or3dTbR8sG/Pqf9msMjGHFA0ZsXE/g+v
# DATA FotZtv3kyc3NTe1yuqyl88snKhPoyY/oCF9GhoBTgQZrvTB3pCAJX0tOBfvRJTxPp1jSCy84CWaY1ARz0/kZVj3GMDAXLTKkfNvx
# DATA PW5KT9/peGsQxaW83evmk4WSjixDdOkYvtWbszNVxftiL/jcpjzoIx6qUAdTOd4xY+51Yle1qlAc+BvqKi9ymfE5uTiIMg0DxxiB
# DATA iV/Hno6CRTpBnK/g4YLyt5nlDZfynlJgjm560qYcSV5SMNROGMaLhWQ9mfO66gKmp0QD+vhBSxmWOsCaLzL3dQ7piEbCVAyIS28x
# DATA s0Q82eamBHW/XzyvUFYd2n6wNfn6NYpAYjUoroamuKHRhTZMOoV1tbt1I8hzndvg0icSvXO9JGsy+INYnHof0Q3QgAnvwd3wvT/8
# DATA +5/kH9ggB3v7tUn0exyjDv+67Tb9hX/5v412q6E+y++9Zrv3Pb/+XSBgicoVDPnvdP2/7+8unMvT9VEszzuJJ9MAY0FyQpuPOnMR
# DATA UXaHjtPFAngvZnNP47GcA4tQTlO2G/nAqZcb0i6nkdS4Il6y2arVNzGM+dScdVFaMl+aSyUnWIWRKzvkZssaBS5+Mmdx9VpXzkJR
# DATA tZxJqtoLGKJZq2tvn5xSw/75fRgbVVNQBhd0GZDpI72ZgmW+t3+EispnoLBhDnY6Dk/O9pT6TShRZe7DW1OSTwHNQTSA2eS0fHX2
# DATA /OXhUwmCUFYkSH5A3JOpugPzci6u5DNMQtnkJBQ9CpptdJOEupqK7vJBTKtFA9nzSs2fAd32FbO+BM1hOawBEp/M1Zo8GQbha+i8
# DATA en8rWEhM6H2o2ZQKixY0+cnZ4ekTXK5NRIfEYvB8D92KSc5dLMHPZCOHbu4dyX53k94t92v1Wr2iUK0IrAb2VWboixZ1b98qv+CQ
# DATA HNNAjKbLv5P9j/dSYgJVLfxp9m/D/5v1Tq/n8v9Gvdns/IH/fxf/nnzsnyypJKAqbg5WJadQEGsCe49qyR7zBZS6/sdVACZuhkV/
# DATA 0XcV4vEuOmAArPXjJ14J/TJ8Lqv0lBKSF/4o83eUnlwuIavYHmWlinoczm9noH3mm/DPptlb/+U8ySbB3pjrs/A3/85+8QmYyk9A
# DATA jSV+NACrHgvnPfnjGTV9EtKbpsdoCO+WyxV/50f+W8+Hf5jcy5/wH7eSG9Kh6RFF7so88Kc17lXCzp/WuPdPa2DeJItyqVaqnNcv
# DATA /E8/9esV/0c7fs//1Ooa/wVRMAPLY5vcYOVHzkFe2pxdlio1huTlZaXs9izAi+vwdIFpa9uUIgw2QS2eXtfQw/zZ7un+4NXJIRbH
# DATA eLPtN6v39HEGlka6XLzAS/uybb9RH8B2BUMDxGPuUYsfOX3dVWH1wKyJJwHPFkYtrwOnUstitPpeBmiA1cCAKpf43VIF0Vlid1/J
# DATA v6uYUe78bWL/dBP7U/2zODSn5IY0xFOWNa1wyzuwsxegZBgkoll9Q6/tz+fpvFx6JsxSTuWNVYlcrMaA1zLS1rn17XmUVO/eXaWM
# DATA NEcFkveu4vA1dSr5yhkP4b+98548YeVEiSwOgEf+6Z8emsp8YNxTgYmAc0npKAjlOHOlHF3bBDpTIVZWW+CldA760zEV3CMHJpjz
# DATA WMs4wYtwqLQz720SiKa+/FPsC0/HRHh/rS9XavmTRFQWzrTiNGiwy+VqG10opSa7zQzzQr2Jm4qRXmrWm936VqPRrLeAfAbxPBgE
# DATA Y7TrBzqnckCl5Evb1joJLITUbDnZ9kuNrXorCob9ZjBqjZqNbrPVrLdb/U6v3mt16s1+d9TrNRr9sN8Nh/1hK+o34nrY3OoEW1EQ
# DATA 13vDkqEpdXJW9Q7Efe6QdakdRr3mKBrFvSju1OH1oBNtxd0wDBrNfjPsN7v9URh0h0Fvq9fuh/UhQNRp1eOtXiuMOlGv5G6TUjgK
# DATA Op1e2B0Ot0ZxOxqFW1vNKGhFvX6j0Rg1ekFjK+o2olELJ9Mc9VutTq8Js+mPmkEzCDpWfxf88a7q3Sl2l/Gt7Tt4NGEZI9P7k9Pj
# DATA o1pG7AGot0y/V/3yoOpfE1Nc3M5iLJvh7+zs+KUhkuWiBHzsurZImasA89yGxmoIpB97AObhtZC891/AQ9jKV0Gz0wXmxfVeywwV
# DATA j12p1KLkMs5gx1/Fb3ADqfLM6t69ODqMQQvMFKyzYIEDnl9UVQAdKOquIiSSjHxu6P/RH+nJMGw4Ia6mW8KHH+3OQUetJRn9FWjo
# DATA gXRAJS2mIfYAvECefbZEfxG8xR/UJBwCRaDOc4hGqCsXAOoVoUTgqBi+hR6dMqMUi5diWjC1qWFJbj1MIU7OoQlg47xWq+EwVZ+/
# DATA MyCa4cXjLH4UcDwWvybclF976t1ZqzMG1UBhzeDeQflHiHIepuT/5V/6H9HPNYpwZF+Bql8uvYFt39guwdRkKGrCgzM2hrdYPmfH
# DATA F8yjuVCWftAQKnfBDCgho+62FT4NGndy9DgJQk2PVUc87r58OTjd3zvZP9N0SsBtQjc4gc3rRknTqjNOmMzQsZ8b6lnMvyfX5VIQ
# DATA Z5sw4uZlOCnR6lR5VjWwbAKiPhCsjWZFdUsvgkxc7ILVchZclnOtG82q3+xX3DUS/GD6V7Aon0snMpVcB/hyVY1DxYrKlYuK2eKl
# DATA 5WLUR2zeeUF2Ow11zXQ/mwaz7CpdlBWrVIvPuKCdjasFlhtGdIa1H/zFMp7fngQ3r6YY9ipvnO4f7u+dccsBBXWenxy/sD2VA5b9
# DATA NensK8pq4fb8ZEcpBBvOQnCRxB0S4qegQ/D7tUkwKy+It9XMoAp51rab4V3mQLvn56UgmiRTWCqigAF/wx1W0kbpAFYHc+gy3arg
# DATA 0cWFzRhwexCINdhmZRwNtEXiKrlfGxeViqWPGP2hXAJIR2O5xBhj2OGtoNyoHgYf6DAw8hb/kZsdZFopiRBuWMj5YrBc8jd8iJDg
# DATA 58U8/WkwHaiSyvjTNYaedWP4qB9eGBlEqMIBijpVLwyQzeAP83Qc22/j7JLLAWxLKhcHiuMSzyivYlae8IxtErAkgv1zMh1iJA62
# DATA kk0fqyRwHgZTjNPQHSFJPI6yC4sTx3iuGZgu4dXh+fy2LMiOr3thocP0A0LUJicQovy15H9iXnia61LJb0MhuiloxtZA21YThgOf
# DATA C0SMrqcOJX5EXcMk6FsOYqKT0joipMQ4rJ3IrZ7qzOGnQn4GfnM65h6WUBKWEOJFjdP7eQK3KWQKP2hQtoLZ4zs/aPrHJ5i98hmG
# DATA KSPkc4NZmlH6HhEkc5Eqv1PJI1+NtaP1wk9rhkIuPtXAgGhjasFPesrEeELSiWrW1CrAcPHaMH70EWwVYtHRIFggTCw96NtFTRUp
# DATA KIeVirt8MnQN0/mlJzMw/Rjgj4E9Mq0t9PTQumolQzCA9oVDpSuYSiJcX3f81ZkLbSFnQOLkT7gP4E++x4yCpjH2i3qN2rLnWK8Q
# DATA vsv0LyoX+RdhYvfKn/8gxPaDt2oIs06ljdIn4Sfw30rtpyloN6VqqXLHpLjxg7dEJHcb/2Fl9mJCIdNRbOOz24PI4kI5NoPIB7aC
# DATA oFZyHoKCzZjjiqX8K3pHuwot9F7jVz+tCf+D0VALM0/0gxpYfZegBK6hDBmbqvlMU8VOM1t/LZimNJOp5ocsmoaeijQCgX2JIFv8
# DATA mzic9fhBasYg75Ij1LEGCV4sAp7Gt8YKosgZa/WNO2/9NwsVspFQuyiSrY40rVgbnFK00psK/uecf0I9nZVv67ccZEyR56LNYbsk
# DATA ujAa/irlU1cXlVw3hpaLuhKpiAr5vpKMKx2fhwU+Jpe+CxQnVIoYJGqC0gt9aejyyVtAArkziDORu7xlZjg47lDhJFXt5ORJb1uT
# DATA v3NZb6EwqDhqBKn4bCsUKRCqB+v9Gg9fKeIHsppo1ZFJxR0X7R8hNspbQ/6j18MWOcXbTjyf4+g5SzIj9GwoGSkwcwQGEXDxdP0m
# DATA 1p1p4w7P5Ra/IA1yiDI9sEwpn7OBS/bfBTksjKVpUauGDv6Db1wU7dyC32jjMfYe5ogiIzGoolGel5TwubTNP0m3Ilj8Un6z3eUo
# DATA 9q7YAM/ZYxiiLdsGuLJpg/nl9XmT9w9AG4PZcHm1KK1qrRPbNfegjqZbk0QHG1I8ZbhvppQJN8CSH1zJaoABR/guInTADu2BGXGj
# DATA tCpMjWsSnTyF8jPBqwixPJXuqGjbYKuaC0jFqKreKvGzjkK919x5Pl3p/KMnf34ebP5sd/PP6ptbg4tPfvCkhsmqZOCxlKVuLKSs
# DATA oyQ8vIgZVgvLv5qXTWbEEQx38bbbvlMD0jBqFSrrB+EbW4wHNzQOVKBOArsIJ+JtMyEKCUoY1D9R7yOtm99r2V+MS0U9Kn/OKKvF
# DATA b2Cxs1MgaHZBAY+HX7Fsz3PQNqzf8waMZXONoCvq8tMV9wX0RDXNy0++mX8zfXIJm+6bFdQqlikOX9UbgHJOH6owBP7P6ky6mmNn
# DATA FyzquATWI/2f0jrn+cRZnl8UrLuGzZgD+UVfJwmwEs/UiGoQJMc303KRW77KJADTLnp6jg8vCpdBg8ljIeUXAEwPaznfPe8TfrTi
# DATA ef+QybrxG5vul1MGy74xQpOoIX3/k8I+yUP/1Ed8oDHk7BgHKiT9pzpM4jYsa3ScNy5wxiVSpUU9XREDq2okKXR6UWqzJdBUwX69
# DATA K9B4mJ1rn13OhrQ6VcJOSY9sEaXLRQ0L4wPv/xJ5Bx2utrjzKivJeMJWt0bYIYbczVc8lI66aZFF93rFkXlZXNlrhZ2ariPrCkeT
# DATA QEQeSzlgHxqPA4EFklXXYd3hsMssmGdxOc/h6uglI35lIScHkna2PoS+l1otIedMVS70JJcTpoljAJGviiZbklJjlNatkwFWps57
# DATA KydK9FV27CdmRaRGYdVyTPFN1DUJFek4rtFP8sCKrFjB0U99s/pEUhJqZaqiN2sTzHC9jNFpsKathGV1RNX49asWyTKN3qpjw9qn
# DATA Ki5jLNFipTlgNRosS1NDZ5cOGrxJFnuYyrXjN56CNlmTov+SXYA6FGbscjy9jIv7b5//E2NCMsaOB+PgFslmdvvd5v+0m51GJ5f/
# DATA 02zUW3/I//lO8j8/erLM5k+GyfRJPL32Z7eLq3Ta8jY2Nl7wjXQ+l6M1dMIn8TPLoCGFUB0UIaMG982zNHyNtZNgT9agO0+VEZ1f
# DATA EtNT3zGZXX0eTSfIK9TXn2Z4izZ/TjMuaYJjjZOhKkr6Er6qJnPdZ3abqY9YeUF9Ruei58FDiomCNgH8cIHMFrhgGXsqDwbIAwcD
# DATA 1BPpam1gXwAtamYVPQze+TGRCit2HqIxYnw9t8kkwKxJSlzN4gEyJ8/zohjr6M5mcaQi2GDVYi7VTWVbWW1JpliiagNQymPLCkTQ
# DATA 8T1ghxz4BbFdxh+hx0pl+wK7UsFuX/1OV4tacVdcO/0S6ewguojNU6v1II2BZ67CdC5zQ33ImhpfkY52WiIx3Yv1PWNFqtWe34Ls
# DATA 2vbv6Z68LM4YNfyWlSuO7czT4oVQa4M0kZXZI7myIDqIhORai+J4hh+kdUXHjNQdaIkyzyVxiX/GwOBbkAo0OoBkpicNzkuwB4kE
# DATA S+iIknkWPLSnDegzT6iAiABBC3h+4VjL1+jaiq1WDCD/jPCdX1hgFawONZTlIVHJv3A3GOkHyuE0kWlU2l5RWrn1eYmzkexZ5p9Y
# DATA U3RmQLo5wF8WJzhFW7MYRPMiK+Vg/75/KrigG+yxypecOeRki4wLAmNGETGW7KlkVkdxOA7mVhmHYTxOb2orrlyVFeJgk70gK4i8
# DATA n9QJlyW9hvRou9AC4W1eylOJ83MeeSMqL50uZ4/BnDMxi4ypg3UU/K8xu287M0PU9qYzNF0M8UOEXYpiXFIG2CLyCHPU54N0tpC+
# DATA 3YkoOrabXZyrzgoIfk3D/EQdr5+wLtC7QTSB0qrmlZCXVsROGTojGYydlWa03JuboI/yh79YJjEYRJKpWlGsmDL4omyVqV/YYKBo
# DATA ro3TIEKOWTAa4BWPJsBIH0NnIDwZYL0NozJ7bSWfmOwSzhXEoBbuzZ2jdBrLtEZSDJ9ayol4ec3AOQ5gk/L05SGv1x4Ru5AB/XJI
# DATA LUskBt/e2QThgsDHYagxvwhTrfEkayI1atKUuZ77+nbeqUReRmOtIcNBh+bjRqjhSUHQqwZRMscFLFVWoyj+x4/sS+KHHDykzlTC
# DATA crW43/MJFj3mfvnAJr8mR3OXVOw8j/kX+LsIlYsLG8/BVLLrlFbCPr11agk/Fb3EYU+ExNwOFBI9mwuy5ftzsNqUzEdTeqCkchm1
# DATA sqq+1ZQTmXca/br0G4FpTgeFdriO1ySFPYKqbxlhkvbU8uaKzuTnG/1Qd2FxH2enMgTr9ihsIgLO3atEVFQzFPWSD92QxP4AhryS
# DATA AD+jBikdE1Xjdx6fj82Mx+VQKAErDdg762Q5nZIHi63oNa2+iIPx4sr+BZsscUeieDqiy31KV9TqVlY8JPoSqArXWx7myexbAEEp
# DATA CVM1/kPDD+dx8NrkjOPiZ2NQEMtNYdwBloX9EilW3CV7u0fHRwd7u4eDw92vj1+dDY6OzwYn+7vPvi4pRikHngfLKRbNKs/TdFE1
# DATA x99svmmxSLLDUBkB20Neql2O02FZv4h7aPPjUsUVg3wXVA1rOJD9VYYvcRYGs9i8iaQ+L21+E71ttO/gzyclTrutsY9YRq8l2SC7
# DATA neBR7nKFL+Bc6AfAuPjHe6RA5QGmKXjB0x4wO/8JpnmGr5ez7AlQAV5zsslejBI80uDl3xaTrjZ5jSBN0ijeqac9PMnAD7Id5B0o
# DATA kMC8GaSv6WvFISzpiKMVeT3IAKnaISejqFFZ/aKiI5voyELDtIb/aYO9eRW/Od/uW+FrmgfAZb2eJxNR6IROqACIjVVbloIpvivw
# DATA sR9cEsJUnWm6eYVujjGFkqkmChh715YiTTY90TcuBK+HsZol0U6R3Q7DpOUS/0z6Z/4gX0lrIuZ1PlUAiisdScLX8FTMmtctzWVl
# DATA 5x0cfbl7ePBssHf84uXx0f7RmYxmeTd2yKdQJniBg9JNzqBhlS40XKZxIbm7j4no7wPp1dHp7vP9wbP9l4fHX79YA5LVZw7FWKs0
# DATA Cjh8RnHtIk5ggwQrSzChBCiwL8ouIyiJ5vBNba4OAyMP6N+dwX+7d3+GnOCbGgofhx8UGS6KRUjal1/aC6LoFlWQ2pCu+duk+zs3
# DATA r2fTUlEH+pLJFT7DFTT4V+yvXLmwtVmDoxWlFveFZwkL6gWXHvYhbP0s+Vns/8jv+x/7jXqzrf7YGDad37vKh/uf7+59DXR39Pzg
# DATA 88HZ8TGw/pPP90tqo6idirFmo9TzLtDPkowAZpltfhcl5xLv/JhzehxR74UWDEDDeNOzIYiy4p78GpB3pTYnUVH6mFczJyK4Bwft
# DATA OSG8jrBP9j8/OD07+dpaUwNrDU0hUFXEp0YKTJnHqnD7gM83Y96KUnxsN5LpyrVf0WlJloJ4iSg0x74Yi2O8MMF1tgVyk3JUTerS
# DATA 4mBZ/FzU50JTnwGndDH2LdL7LkeBFeDTEmZX8xS/7+/xEOZOqmQqqNCBmkWa1vxdZtwR13LCSjHZQkqaBFPpS3mHqj56ZVhdr0pm
# DATA NV/ghT4Arn5qXfGULVI0VLVvwzP52Jbqars2mWtWSHUVMJFJf0xJrMoMg2fTdJMKwszwytxY/wZwbhIiliobd3OTs33xM5MlAaGr
# DATA XeUVX+ONsxw+0iZaTmZZWb8K4n2KZXAGQRYmyQ5ZB/wqe6AGyj57S6snp1pgK1hfcT+oMm5l8ZhafPuJ5T4tyok03qOccHRI624F
# DATA KJU04AxFbNV1kGkGSxLzMpm+IcOvVKkUqIyme2fju3x1PRNe8QQ9ipWubptVPnJ6/Opkb38d6zQ8Ra/3JzsUqgW9SjSnIBos4jeL
# DATA MjxOUZ/ZweDqZl96mOEF6XNKdTpfpK9jKRtLn4jDYBQvQqtnXiqVzv/8m2yj9PbuafXiE/hatQZmV+zH5DDi16Gf0qe57+fmOzNo
# DATA 2o40+n029hr3x6Ptb4TN6v8MPbVVcdNaHlsHJEDkue35yvJAWe5uva/u9Xh7RbvgES7p38kLfSH6lCBArI51Dk+e+wo5I9GvcVuu
# DATA GClmv+LJ8lWGUMkpcdYw6rUd3pnpXJcbYV+HmC5ZwcbJeT1WPB+PUBetx2oHa0iVEs5S6B797D7rTjdyVmJNZ0ZblKHNVrtneFTj
# DATA JI5Yk78hiiZzVBR3e0XNG78IcokLrE36KSCVsoYQtkTtieY4/It2XFU+XB3lVRarymLWc7GDxOgtWT4Bi5712/LhCb3pcvV5kflS
# DATA lt+VWWux+7ltzzxW9/tsd+/Hr14OXu6efVGq5MArsL7X2NvSPryCtmVqKqqhNrP1PMsltmY3WRUoNK6dl1egENGY8JHF87clOqm2
# DATA bS+sSt7bVqHgGgWN+Vde8rwLtYQDqF6MUMRf/T/yYeBe727NThS3u4zEOT1q5qDAgw6WYOVQZYO9tRTMbaJBw39QMWOX7zbP8K4i
# DATA 7P6azYYLVf7C5Y28jWO69A5g+1kyKxv4qtzVGgUgT2FrMeZ/tMMjnCv0XjxGORCtAKtPfr7/bPDs1cnB0eeD3ZO9Lw6+zKsIBX4U
# DATA 20vkNiacKPPEcCn28PufAUfZV6UNVpHFzArLcwKLo54qhQKFxi7YbPfqVmSlF8Gv5ubyVMIZMxXMWCqX3v2/7//m3S/e/9X7v333
# DATA S//dP7/7zbvfvvvVu1/xx1+//4/w5b++//n7v4I2/xs/+O27X8LXX777Nfz9a/z7/m85AQvJS3mknCiVqtcoEfZxHEyXs4Ex1vIO
# DATA TSfYs5JXgX6dzNdZHmgdMp8mvTkzlOuqv66zyOGPlMC8YgMjA1F+uZplbqwj6G9vAa8o1m5XPK9C45glij171NLefvwx27mWc227
# DATA yDt2l7OeCZe0GkZJu7jXJ8FDx/F0xSbnusPKnHHNCMvCWU5Jj8McfDa7Lfc05R6y581MBE+4FMq5QuVLsz9/x+T1FHjz8ia3cu7p
# DATA 10khjaePc0g/5IGtWKke8ZS8Anok5cydoqk7BjspvztMUtCDLtFv5f1c78EVx9GaveKEFewNw5Sw4xe5dbxVijBLXXGW2ldEVUA4
# DATA 981Tz48CKwdHp2e7h4f7zwQ4Cqsv8Aas+5y9VTVlDc3DuwJmBZ2j8s7db397KvmA+M9qRhj0asEjJgNilqaE3rFxVOi6/jZBIOyL
# DATA xI+Z7ff9/Td4ujJZUHWj+TQYP5FqiEYZ4bwauhwnGfOlLixzvz3SihCAA8h0dfyJV2cFA9jM6GZRfK1Q5v76CGe+CfBZqm/ipD8Q
# DATA FdrZD0KDKp/gglmjgOroCFYv/NjBxv1uaI43PjvAqz+OT76GzTF4dbpvICwaj+4W1yh7MKBhJn+GfhrehHpE5XSRDAuQXaEVYLV8
# DATA 3Xjs7nEJHJXHJWfkEcxibnir8gDQ1fe7DymdAYPyrYnJoHc2VSoU4C2k8bQsX4kD4ncDGI2JZu3qFi2d727+WbD5MzwBZj4OapsX
# DATA b+vVRrN3V6pKvttcO22UgmQN8Bih8fLk+E9gCYFi8B4Ys5KUb7/jF7iB+TGFdooTFCTr4ffmK3ZymlBXsXH6Q1ZfGL4ip9UDUTvW
# DATA 6vBSFo0avmdH7SYOou7k8kt5vKothbi5lHyw0j6Z0a1reO66ii847DMXloCymilzU1EmsLqS6Hb5LvCs9u1LvNeB+lkzwnld26KY
# DATA 5IEDOk7nKtO6QbJKvSXN5aGMkQvRHDjmkO/b7ZjW1HYMcSeyo8k3spohUGL/AKUHkGPAzYpY7yrg9x/IFqgUmOkCiaU2SaRTGevW
# DATA Pln3plo990X+dv+bWBzQeAXQqhKHACZ5Yz2fVL4LcWHxHVmMbYVRdHbwilBb+iROA3WahotceMUxjTwJrdpgAry9SVg2sqfUM9Fj
# DATA Ge5c+dXw6GCAvsjBIuVsd6Tdcs7nX6ne53RR0bZn8Sige9fAZh/jNQK6mCH+MlelUfEooTn2wA4Rug6lthJQURObxsvFPBgP1ARV
# DATA fxnP8pz0z5m4I9fizQ4w/j4xsY6WyMWTo0ENR8UKQM9vB5rjW1ShsPKIuPP278nklnRDf9Wa1k2mgKaBaldwPsPmwkqymFc+2ikK
# DATA EOTQUrxmZH/TopmAoXLKWc57KQMkVrtxe4iiDOusrBqLC8gxwU1j3Kw6+XICGTc6S1RJbsQvrTrmDloS1EZDTm10USAPXc+bAtba
# DATA 4aB+S5v8I4ULJ7hhiwZNi9srHj9fWWMSIy10UxYDrp2GyylTn1EInH1yr8itsiJgU9nNoEhpEqlbWVkV9cKDqpJkdLt+F+LZeSfG
# DATA SsfLmdaswETL9JfhMhlH/G225KxUqvisG1CmLlKGjOSMLlLksaNHWo0LY1DumN4/GK6PZVTXn2syZd3cXwNF4WuroVfuZ5VQpFJE
# DATA Wbc+V1bERaEFcX6f9XDhrWZPyeHVHUsP4jP4RadMJM9nLTD702uGBIOrwLmkvRrl3uY2Ss5LB1gfnH105m35sfgAS6EXny4wPBnQ
# DATA zYsHZ18rj35BJhjwiYEEh30NeFmye44wWgOSTr4+i/FWY0nxkWR1m1+siZNbMXKOI/N4BcAg+fyuwDwUtX88NOzw0QB9tGPD99jF
# DATA eHa892NYiS+PD1+92H/Mgihl3NjYePD7VJFy8biWjSGzJ9PDJqyo5J5dUxKzap9OcqSrMjgKpYCoHqoXz13GD5P82p/DfdnnFbRq
# DATA s3pHRfakVCBhHoh3JHTifHFbQHoAs8yNpJRJMlbvlM28KkVBjWJxpjuuWngpXnYNwkcMQ/Fa5xQXFdfQbxemi66RvBSEA41o+4FJ
# DATA rIffbccwVf0V6es0k7PxSkY7Mv3+kCCl3VznJbCjfeUFY6FW8OFqGcexqf7A9n311vx71ZeiZdcv36M3OYMUL6OtxFX9MhopVSzJ
# DATA Elccla54Uz+giXGfVpcrL7taKVpNBQn+Sku9P9Fft1qjvv4uzCtHrS4PW7GSnRQCd9dt/x4UX7V5LD/GY/TOVZ1TaZEfqOl9sM75
# DATA 3embRSfMVhqa2LxRT/NBpeIoiGZE6kyS96iokd1YoiXSk+fhTYMDkh+DAakZgwHK8cFAjnFT1YY5HWrhCg613fnlEkM5L+lJOYq1
# DATA CNsZDICXDAYV600Meg4CeaUMiETwsNAuKDY7L4ldy+0nkeVRW/OufYYkvEoRyTvnjzkecnF/t5ypsGnyqwKqqbdTooJPAyxWqNy7
# DATA cyocLR3RH+xKJTk6HJ4YymVWU4kQ0n2ORlezJOglXkV+XwfivPWyUJcqMPHkR/RjJ4j8P+9+8e7v3/3m/f/+7lfv/hvmhfwCM0be
# DATA /fd3v3n3XznxQ8pmrh6PEWFYNgpl1T8+lQ8/jm/p04pn/fQWJjzZf4MHUN/9f+9+C2P/1fu/e/ePAsM/wOC/hr+/9N//R/j43wiS
# DATA f/AxH8V/90/wyz9ggsr7/4NSVH5T89/93+//ClvQr/8ZYIdmv4WfqCf4+uv3f4vz+v8py+XXOLOn/rtfvf9rHPjdf3//n9/90/uf
# DATA Q1//Qhkyasj3fysDYurMf6K+fgWffv7+/3z/N+//+v3f1YAu/ies/3IVj2ck8qcLvF6WNMTv+P7HbqvZzdX/afTajT/U//ku/mGB
# DATA sg3yZEs63sa2v9HsNeP2sN4btYJ4qzFq9PvNftjuNUajrdYwGra69SjqNVuduNeOh71RtxMGjf6o3270OmF9qx1uYP7jBjmNN9RF
# DATA PRtyn+KGublng6opwg+tVr/XVzmTGwaOdm+r0RtFQA3BMArqYTTqtqJhXN/qBd1RswFvbYWdTmurE43qvXZv2Ip79bjRjYdBqzsK
# DATA os6Guv2G+tVXnRaB0NtqFQDQjeNG0AqCOBxG/WFv2A+ifi+Oht1mcytsdDvDRhS1g0aj22g0sJRVEDXbraA9Cuthtx/1IxcA+669
# DATA Ihj6nV6nAIi4N+y120ETRun3hlvxqBN0u+FW0Ixb7RAmHLWbndZwNBxFQdjf6tejYCvst7a2gvaw1W5sDXNAFBT8KgKm0YM9WISS
# DATA qN+pN+JucziCRWn12sNu1I27rU671R7hJUtRPRjVm4CzFpBOWG+OAFdx1Gi0Wr14FIYuNMx+BkO6YnMdJI1OIXVstYAytuqtdhx1
# DATA m0GnM+zV21G/0QI0NbtBI2z2W6Nes9sfdrtBBMQKmGk3u+1oq9drbIVRy4WE7rkbiBBeA0l7q1OEknqn0YLZN+vNfrDVD4NW2Ai6
# DATA cbvb6PZgSTqjeGur3QX8NIdNADWEPVOPwm68VW/DcgFdFQCSrYFgq1tIIlEY18Nhc6szCkdB2OoHsA/7XaCFXn9Yr/e6w0YjHo7C
# DATA TrcZ1etBv94HUg3rvd5w2OttdcLcRgFVGUCg46LFUOAdWs0CMGBBmsEo7sPzYSNubmEdt2HQbdZhx4xa9a1Gv9VqtEcRbCNYsTAK
# DATA GrCdAQFht96NmvV+Hoz5z4bBdB1VtBvtIhiaUWfUGg5h2E43rNe3APujZrvXHIWN+qjdHvU7YdwLevXe1tZoNBpuBVvNrV6/3W/B
# DATA itWb3aYLA92+NwIt5wbs6HXYqMM0CyAZRo1wC5a51+/EUSfobPW2+t1+a9iHYfsh/AHybYRAI/1g1IMNFMatRr0RRkCuIAE7WwWQ
# DATA ZGB1rYOi3egXEScw6F5n1N0atoBn90KAArjkqN3rdEIcf9jrbo0aQQM4SKODrDUe9ev1sB+3gxYw3KC9BopBCMxsnF6ugQYobauQ
# DATA Uhvd4Whr1OnE9SCKh4D3Xr8/BL4ZtcJ60B22t+JGpwM8ZBjVgVS34n631653g85w2AiDuFF3wSGFfyBJmcnidt2+bXeKGEi0FTWA
# DATA MYQN+B/szzZszXbcaQMFdzu9eiduRMBbR1sNkHNRGEXNRj/eateBiHvNRrwV5WBRpvGajdtptopggJXYGgaA51EDBoJ/fUBOC3Ef
# DATA tmE3xbB3gcVG0RZw2ijqx/GoO+psgUgYbQ07W/UcDFy9dEDyfB0uGkVUAruh3QE2thWGnVYMZAusvVGP+4027Ix6ux0OO2FvtNXs
# DATA dkb1GHbqqNWPga+3wh7eRJfnpbbZtU7YtWF1C5l6E4VsDAOHQbcVBs1W2N1qRwGwyl43irc6sG+7IN/b3Xaw1QJh1wXOFzcjRE7Y
# DATA 6KwHZGDusVyDGmAKRSS7VW8E9Tjo9xvBsN1uNPvAbRtRB7SixlZnGDYAI0Ciwz7wl0YvDMJRvRt2QQVpAn9HKr4HpChFE3stybSK
# DATA GFyjvVXvADriYQj0241ADDcbwagFjCRsNoZdQNsW8FOADiR1twGMD6GOQTlr1mEf3bNUpoDhOp7bqneK1CTgHrA5mqNGvR0H7QCo
# DATA poeyDThbH/5bBy7bjnqjANSbuNcIona/szXsw3KGI8DXMBjeA9LsHmGIOkenUB7D/7Ui2Ey9oA07ux/EoDIN+1Hc6XaAmFujqDkE
# DATA qJqdetTqRkPYaxHsqSCobwF9h10XnMV4rTBu97tFbKWxBapyHeQtyNZho9kBsgnDsBVHIxBLvXo46oM8BAIZtaNmHAy3tiJo2QKJ
# DATA POzWe60cvSxHN4PLZTCP1nFaIIciNQ1090YLtmwnhE0UNEadPqg8QdBthMDz6yNgI2E/2gKomu0GKHThFqjSYb/TgH3Vqed1EnYS
# DATA bcJa3KMTgAZetBhbsMSwGDBWGIxA5gQd4BjNUae5FQDzaHUDwEpzGAKb7wNrBQqOQVXrRQ0QkrBiSifwBJgNvtkJiZG+XvPFu0SF
# DATA tWYNqHDDu/O+94d/H2T/GwX83+D+7y5oZ3n7H3S7P9j//7b1fz/DWhHB1FeHLuaS8Cblf7F0UDKZLEnjqPrpaEQ10pie/DDFewTv
# DATA q/vL13Oqb/F8Pk3Vl8ufJTP1GS+6GSdD9TVJf/fiwFfLRTLW9YGDOfop9Nd4MrO/c8lgzE842d07w1svihxmJe/58fHZ/gkmZ5S+
# DATA mX7fP9l/cbS79+r0bPDF/uHL/ZPTwZeNb6DZ/tEzavN9Hz4N1rXaPdr74viEbjQnVy2eEJsPN8qfTip/zi0Hn706ena4Pzj9YhfY
# DATA 7E7JvgWk9IONivf84HD/FNNRSvkNXuI8T1FV8Zvtlsg7zYt+c9QE+/LikrHY8B1tyNLtkWP1KSdLdEvL9lYufNvycgbK6bkrEM6s
# DATA kdfrgCtPtTpGaClwlODvjnVME7IkNN9puWKU6AmJAed8t0wp/F38ZPhRe6xKFe/F7k8GJ7tfYWn5rltEgx7hgsOzZu5R7mRZVMbF
# DATA VnUNsTJ3FIcAR9mpiCGRIXqurjgZ8uUmVSJwXaZObiuxOpV3ZdvW5IgvNcCManVZrrwv0nvwOla3LW97a4vSlajWlPpP+dPtTev0
# DATA A34/r21e2D9VPq58WlIx0nvPOMj9BcK8BCpdnAnz9Qd4Q0KsrvOQRE0M+yzo6shyaVMdoqHci1HCR8QWyxlsXqwxjqEVjPBK6UWs
# DATA R5RkgA6s58iVY8oNrlNU8e6rPqDObhpoVOnOWkl37awjw4B30iR8dGxuv4K3/iKuh2k6LptO4VdrJrpUNpAKbTpBJ0uEHZvA+LFa
# DATA Rd6hIaY0lZlHVvwf+Y37FuOZvplPlmOUpot4bs4oCa/FoiNTJ8xGX6vS3pfz5DJVGTxf9pDb1uJpxNk7wJYfzDE+MLczFUGoForE
# DATA YTKVh+fbm3iqB/u/YJDweVEJZQSrjA/trCIUGc92z3b9klRQtDcGPtzb3fti37flAG0Q9b3VvKO9gP1WKo85Wf9qGr+Z8b0hzix9
# DATA uarIrAfOi0WWrpTDRECZhfeu9Qu5kNHoGDJWMA1BgXD5ES/nHC8Pn5WZDfmfMD8S+lQQOzQqb+cgtEi5cl6XJSkPN0oblfPGhWaL
# DATA VBxKszud0HLPACBQoJtiMb1B8NZLwJ27bfwMw1XtXWXqJAeqesokeJNMlpMdxeQNh3yw4Gb+aPkq/r9gbNNpB6wYhjkpy3Ewp5oO
# DATA 5oy/degcqZEHSGew7iUgvoofZNgsDiZmLLoCb0d+plMIZZkJ9NlwaIeEA3AFef4IeKnW2SJN/TFm2rhUkpd1+roFrpNRngfWJQs4
# DATA PP4Ao7eavW7/MbiSjlbGlxlb59ywZ33cORYxiXvibYmtWLpDW4RNFav4mzBcSdfquKPrSuHVc/XWxYP76tU0W85mlI2qdpSCu1T5
# DATA 15ewDJ2aycW3l7XFUDnarRrNQdYHDclCiy4cd6u9cMeMdadkj1V6ip6qylOy33BtSeHWpwq5JIo62infkMbuBzMvV9iKKlU8N1VO
# DATA qQB8KmclbawYibh65oTo5gWsMfw0u/1L0PArfylK51+yxvkNqJwVOTr6CHHoYBeBopo5K7LWwiIXq9BIRJSR2iKbQ+8Aci7xDniY
# DATA LrAHUz3mQ+FWObMu3JicVOaOGRbMyc7k3OFCwVX3f+g7jZAOFMP+QDiwUJ7ZDdly4g7v6IBMAKpuB1KYWAmP4GNMW+u4KG4FSxZx
# DATA pXhJKAO2VpWyZFI20ZGDb3H1t1mE0el5XZ2JT+voImd0tlwO8LwtNnvksjFJe1yt0mOfAXI4vN7Gd8rSkPvqyqIk0iTsykXCvp1e
# DATA dMVftlpIUmCdIlfNIP7MLfIKAjUv4lf38wHX4YJ4chiCH6VcRA33QckRMcJqPtrRAkdj4v7zzKvaHl8svob1OD2vsiB9+aUtjqk1
# DATA H1mprNSbl/svEXKX3i3krrQprhS1nuTV1YwTvK8UcGdddLqG+PV1eytkA+zLnOeQqd9DZKZ4tH6pIPl2pQPcRNYrsAmUL6rKGkul
# DATA am9QqymNXskXx5BSiAaGNfXPzJFuWUncox9/LDNXMGzjGHery6/PIbqgO8fvJGWa0+tpscsWrai1ruTbqypwXQRVtP7JMI6inNZv
# DATA KdU5u1HOjOdsx3wFvnuMyCror2Aj2BadGMM4aEQOvhLfc4nm1nlv+6LAIHSMQNoG600+RzlSw4hyIV+R+XfXFVddL3QU7gqkz88S
# DATA OYnPntrasNsWq0iGrGpytfJ1yT5AB27tc/gPHl+mfZ8Of7qTpLXPcJ0Pjsvcd6XQcgCSyhkOyvWVNxxEc3+EzNt3p5mtiD2lAsqZ
# DATA ZZqFuIbZ0CmYBA7Ppwt2SvNtNoMkA9vAMkEMkytIVRwEKpYfyytsUB6Qrth6iKudwRxAXN3mFzHLOSK4UxKR3H2hy4GfgdkolX71
# DATA izUp3au9jOaJEr2MPawx8qRkxqnpyiPffJP/+XEeCLxmfIVEBY+l/EkXFC7WCBcWyuM35KunmXGTClOWuqHjZqDNuh3RqmbprKz4
# DATA XGUdd9evOWxeXdW0+lyrVNMonhfJlDAAIWVXw3tIpKTLxWxJ5wYMYVYeoGF+R5HuzRrKLZQBcsLxIVGQ92pNRykfNCJgzoL5AfxS
# DATA XtXnsCHRW5U/IoTqI0Ys/B1HW6j6IAjabfhTdCwHs/tpyfH9qo0gV7pYfFtzOv6tTIwMrbJ5nGVlxhtuYFK5saICQbVT1xW1RWiw
# DATA oNBV23BRH7LPHnTdUS8fatXQS37OHhMwP+FIFHsOqSAKNq7J1JXrS7vY8m+KiDNiCm/kZVSeJ0Dfb7bpv8i16/UL1Q3bL/QAj0AF
# DATA 08sYveO2JKviC249SUuaQ0cKCgyiKT2N65dzlEvsFGpv76V13mrtqFamnbllQRes0B7KJ/pTDR0IXGCD9ZeKZicUuxP7x3m7VKDB
# DATA KTLJGTDanYL6ru7py/2T04PjIzUwV/aosU/0Ma4+6VUKiXE0Q/1WYFZouZgz6ixr7oNMOBcTfHfQY4y4x7BC201sP1UkgjdrU6UN
# DATA dZ7JqQK6ZoEdwiEyNGVVnFX/rjFFDidBjKzfY8nEtne1KxITaow3clt1mndLbq81dd2ax7rQsODjbWmlA83Exdbbdnj73b0CyHF9
# DATA Ve7urI1Xtm57wElW6R0MMap7nZD9TBc7TX2pu+J5Ug55xQWg1v+RLn7LXaB71t5+yybhU9uWAWQ9u591VJzXCE51IyS1VluE/QUi
# DATA OwbMFlmKKZ+N4VXiW1jDnxR5W8am6lyj6RHmL93IxmWO5mUDlXXHG8WZv3lTr3Oky7RZUwfokSLQnFRTFyfpftkEvufqL9GUwD7u
# DATA dOR0nzJwTTeAOGvdvYcK46ycADeNi0I6a+svPhoNl/E0VpfdeLlbV1d9Dvog9b3uBlV+0vU0qDOA+tyffRiw4Awgl+B6CSpWPL/m
# DATA QltRgBkhkQV0zZdKcT4ljmSwS2/lqhuqh5nrTZKUcIc99SWHga5gAHhB14WlGlERzYXJYTIkUisoX5Rf67LtE7y/fpzoe+tJIcZc
# DATA o4A4DJUDU0lISJn4GcPyo+TNTqkmBt4mRkGS+Y61gSrrKet3dObomuMGTpFHDhNSfPsx72knTrvtttdNTbV/teXuLZ2QZvrsveqh
# DATA uGiH0KaQJto9MX4ovKmZntQoM005jd7St9r+/k8OTmFLyDcQ4fsvXp59fXdPiZWVJ9/3d6d015IV/Mbrm2bL4TjJrmgbZCjrzR5Q
# DATA 94teJVlBd7N5GoKVgofxqXzIArZMvASmwFf6+Sq4pBI7sPiDpOkVzf53YUb3MySgFHXcvYA3cT0Uwn3RBdH/uqyqsD4GTl7T4foC
# DATA CU6zPJrME7m9wtyj8pHNSazfFXL1m0jPTmUZs/0fjXPxoSjvHpAGslDJtCuoBMPJkbX5ZDGPrc1k+xpc1WOtJ0OIhDa887rjwbXT
# DATA lOgFHa4H07Lyeyk8kM4UrdmlA9A6oHpqGCMoVbXe9UDBgHwNg3sbE5Ye3VqCv49ujjT1YfDwgqw2f6C0gapmoBFJ1SIIgYYsydrS
# DATA dQdEjR4Xv8o4t951jPmVTuyCB1yyQGm91FTShCwDTVc9YH2Vv1gaMYPEanHl4UIYTJv/i5wxyKfefvf5/41Gp9lbyf9vdP+Q//9d
# DATA /NvY2DiJsUKVny1ndGFNHFmVkTmHW2pZB+gUwITQCBqHqGyMlmP7btp70v0pXf8DkvSXQ9Fn9C+3+iP6XD3vZP/l8enB2fHJAWW6
# DATA 84EkKQGD/obLq3BeS9In43SxAJP+ibnAVpeJWfkpf23T+j5WK8s4/RU8zvc9TkEDK4Iq/6DgFhfujMvc3D9XVQln9Zf8MPQ79Hzn
# DATA 8Y2LhFQLn1eLxSzbfvLkEnSR5RC94nq4k9wk7pzJGjAf1QXDcecdvNj9HOsP5s5BiB9p+7y+uRVsjjj5p+I92999dnhwhDnwFMNV
# DATA gZZZmiVUTUnfmmCy/0p/XHKulVuJBpvLriVf+o9LFPxVhdDzrebSbFs3U2DADgvGAyzJXeYthenk6YIyLlZvetElfKx7jeg1BJff
# DATA t8IJOk0bo0D4kAtGHkR8U2M+7qDwakUfTBekhlo98t0FDOcDN+E4N66WLUBOYBHOgsvMVBD9ZOX5M7KmTRNv9R5F641HXs+Qzi8p
# DATA 8GWulahxJ3KRpVV7+Aa9p+cwBSnWNnLvG+RijzYtUY06mwWd60VcKciKvna5vMHpwlHueTvyDMydj7IVrc4rF/aCAuD5YsuXl1T0
# DATA TUZK2CmdB96aJR3k4s1g7lm8y/lTSEag6YBmKVlNOBJdGWzNyg/GWcrUThZoJi4x+D0Jsjir5XrdvU7BHgyy19jzMyo+iJ4b7gDP
# DATA ntF70JH/U8xQ5t8j7Dgej9zOilewcG6cQO/iQ54WYO+ioLiWqmBpbRxMrceTMEm4qKGYQ3czXvlcqdiesbGO/SnK2l5zA2jh2hfd
# DATA +rkWnnPz5cKNpvFL6ggPob38MSrBVRLTA1aFc7l9qPXyrQ+tOsKpGa5zK7n+dZOkdG2SwnQxTlC2LsFRXf1wx6/nHblnXNpSuQyI
# DATA 6Yl2CppGEFESDSj3oL1H5i4ZcnzsWFpDbb6cls+loCUW6cPpXVQ5BUycumEwW+AF0DJd/hEjJeojg7IzAXW/Va8awCtOFooaMVtE
# DATA 0JrycNqPT8QRqoclgTWGZ+igiqNMz3mcTJKFm5tpZZjnxwaQrBXkJXHbyKoPke+DbcS5o+rmPb5viy8ZdUKz0owjs2Y6t0k8jvgo
# DATA FN5GAG9u8/sc85WxsBbhgKWWMukTKl8vpFdSdRYDLqyoC5k7KVJqqVkWrVw+dzlPl3R/gpoZDGFf+ade1Hdny9hgOmLeY/4Cmbdv
# DATA a0R7d5hY/DF17oLjrIju3b3wsGyVXuQan1JW93UczwQ4vPwAmKnaN/SbpcvkNxFitllfwYWDYkWc1pCWbS0JjZl7VIH8ztYLTtzw
# DATA vkxu3R8zwAfzE17KfQRWVXXVBXKShH2E9m2x+ZXj1E9VdtxOh9awrL/E171H2k5DRyFdpBrhQT3Wpyai5Zcq1gXqmpMjALiu2w9C
# DATA HuXA1qSoBjA0qXt3OTOl2xUdNyyQQSu9j4t3m6p0ugDOGeb2nsvwrCHpMB/a7PexOJ2nJsYkzn2YLqdkaTqeSGng6L0FG9sMb2nB
# DATA fNgY75sDQXgPSnkzr8Wn0jF2JKdo5OjDVUcnnH6wYq/8xvld/aMdvem3i0pynmiZKSgCxoObJ9peLxzZE7sDdjOy/ng+d729Q2j3
# DATA +t5wpGsGFHDxBy9B/76vxdsI3keUbWJEgm2ZKB7HaNM+BZ7iUxHeqmKHMyBCSh2U2vWurreyuvMJ1eHVS1PJ6Wy8pJ/s+I3HBSkt
# DATA PeJUfywKW8rysJpi1kRmHabLMV+fh0748a1SbJPFusXh/kalPVxUAPmtwH5ne2e0qSzE8FRXD6Zb0xWDzVFKqfJtXOsfXITXNok+
# DATA pKAvyx6Ma/JVTDvKcl3THlmtVZ6XFWDrdWVDPuDLVpLaLYsrLmF1Vxt9IZn9v55zWBdp+D2O8UD9l2av0XL9v/Vep/eH+q/flf/3
# DATA S4mq6nxA4RxykRc7XcX2R4UFLHRmcPf5e3N1W+51/1b9l2CHvQST+80ab7Dl+5V6LXb9CT7oTGqrnOVir8NOvgyFlRjN966Rpnv/
# DATA QWZKTLpaTl+T720BPHEcTIZRsO0cUbCsvQrWyMhHaBkipQhSf+6RI35eUCFDhbw5VLUILoEfZWD7KOVHLm+m+ZgomZXObmn51OCJ
# DATA KszCl4GsKvpjWNzC9zR/3GQnxfourGxWuVqTkwy5IgCdIHAeC+Xxc5jjferku//y7pdc21sV8v4H+PPb9z9//9fv/lkoc/Pdb979
# DATA PV5h/+6fsBC4ruQh8GfWQb/cFdRy+ad9ps48k/Opjygzf/fgDKjWuMyASo9jAfLfPDADSpwm7fRtcF6itO6LbT8gIg2QQJk0eE78
# DATA 2VwkFMhS0BWcfJPQcoYLDMqBuarPEoKSEz21ELeaHjRL0PGGNHPO+HDvKcdR+GdyRgjuHB8mB2wJNn0anC6USaZ2FnQ6t1vijQ7J
# DATA wmooPzx4FvDd/6XwyvXcCeu/ef83RFJYyR0+Yfn3939DNeHf/yd4/I9Ufv6f4aV/4SODBQX0hVgsEOkYAloCwNzUnbJMQMEk6raR
# DATA cIL5BD7cPQjzf8HC879BIn/390A1CMtvuCw+lqUHSrEK02O9+3f/DFP5OXz/27XwEskAhFUTWSDYz3NwXxRnhMl1ZyMrsPRWj3K3
# DATA +RY28d0m2CPLN5tvscO7GnDu2uXPSrl0rJlyYYzuCWJZPW+/ZSh14b8LNRgPU1qxYkzYgC7OoyVQJ5Osh2xMOOd7H5NlaXMjWAhY
# DATA hl+9+5f3f1ewi39RqhSdu1pz5/oj0fHHEg0r8dXs+RPxZnr6wk12YHzo1JjR/uLdP8KXX77/ax//4AcgM5jdvTzr8cdeXIhNFQC8
# DATA La24AoCKBa7thD6qSNgHzxq21N/5tNd+TRPl2yH4Z5j7z9/9C/zfLx6x1sSK6XIX4t8E2/9g792b48iuO0H9jU+RpCaclexCAeCr
# DATA pSKLGjSJ7oZFAhwAVHcLhGsKVQmg3IWqcmUVSQhChGzZ63FYO7Zn94+JiZiddez+uxFyW4+2pJYi9hOwv8J+kr3nce8995FZBZDd
# DATA mhlL42miMm/e9z3n3PP4HXLJ1LzG3ijB1RPPQ8Raek40ff+6tV+oA7DC7LNY6Y1eDoGir+CRWAkOA35OM3M4Gb1UV6K2/qQ9mwyY
# DATA nFIX3jGnRHxF0gmV07MPBAbnuSwgezFCjBzxZ0yIf/T6F+rvf3j9RaJm+OeYfuRnmAUEduJvXn+efNCffjg79AO4y/WUYgwU44qI
# DATA XJlEcMAi+/QaERw0mNqNG7eudF54M8AAflSxSVgE1AKJDldRa9qdhmKfk9AHSF7W9CW+CplxSeS3Mk6tFfwoMsr/hgzxZ7xIlFOF
# DATA c6AkaqHojKgzk2Ctih4mVKsbSqG7uy9FrwPfiEqsqVXCmfbhN6fA5QMGCd9qgTy0r2WhAxy7lpxAOOGNi6zhwFmP8xs38KUTFcMd
# DATA MVIJZmBFwcO804KIFw8j+64KE+tN4dA19c6LHkloArdk092gGtgCLVqcHapG/zAF5I0xQNM45VZUL7X4VG1BN6GL4htnBITCQJPn
# DATA vDjg/KDms1HB5AKlgbRyb/19KMIo+irPjEMrSDZTxUGKg/1IKX9+LLDJcFRz3AEcqZPH5MidC9UCeregmlAqjYz6P2Gv/1wN5O9A
# DATA fFDyXSh6qkefKbLyY+RDn3tTAuKr+urLvxZHER46VyOkNwZ2sX901uY4WQYak3umH7lai1EtgmKy++H6sioUo3tC8P5MrSSRdkXk
# DATA 07LAZepgOmkq+fEth9mj9QJ9LmantVOKdTeZWUW5b5XxgvJd/Pqz6ODVuGGt/gPKFb9JINMWkEz14Lev/0XIDUCjCsfOuWBAP4vm
# DATA jk6lJiLjQ1YJjub9ot05LEaD2ZSd0dNGA92j8C0AXRYlsfyah9YMhACGBQicAA0qsLgApi40KESq3aHmi8XP3+H2/0kSndifp9Fx
# DATA 6REUCzUNvO0zYGKQf0wdpb+BDGh0nC7VOLYIOmsvxh3sc+REEYMmSI1OwsvTyuKM/no0CXd58LGGbYj6IZTPvCIaTkVzhFtd1jEn
# DATA 17ij4bnTpUM9UAEgjL67mCq0zySHrmcHB5c4fEhgjJwC1PBnwBxe/zMcNEFBDc39Am40eCy1CFN6oSEGh9SxDGdCDMym0w7WVFYU
# DATA XdeSeq6+vHyf+Us16n8mBvvl/6L+/nzOSltIJ9FliaKhnSrFrcBTv+oQManmFFxF39Xmr/F/hmWFO5la1r8kzQwd2itwGxyblKGE
# DATA 3tOGKBNzdNkn25Rr/C/YeyUP/WbycKAktn7XGkFBg12gCx21xUz2nnWG6DmljEzP6mESdQeD0UvSAfoTV9dTaW77B8YnlV1X1w4u
# DATA HFu+7rs9keYRbjj0VuCLAre8gDsTZmX8Zzxtv4TTVXb0tKAGnhAtp+WlYF3OfRGa3CnWHeFTSQmjwrzbLlhCx0Ojn+ozdBFf1qLz
# DATA Iu/VSLnvruj169cfQo9wbdQ5n3UGSOl7fE9hL/mhtm1MTzqgseDoNnJctNQVjCcuTzDgU5zr1eIRhbIAHn/tpFAO9aKHwShFP6zA
# DATA erFSRfD6D1KFcZ+CaX+nJaGRKqUOjdKFP9DPwwqcRMC/9YZKBpuPVJ66X2AuVNBIqiO3gIKqTGC5DEBUKSsq9Q8BM5FYcbAVuFJM
# DATA WI89LVbcqIB58hPHuy1a3O+UpaaEY6Vpa+43b6KSoJYeDkaHlAiBrj4lHjDEIBeEnfJm4rKMszWPcbqySgCOxZUuxQVM2LRajDOs
# DATA gR9cWlT7vYhpvsBC93d/CMwMrN3SxMiTW3PlIMrlkMscxTkCyiWEk683gzf53jhRtFrziCcFFZikVSTENscPL0U++zbDa6ed42qf
# DATA IWMQXaw+q2NPfx+5yF11W1VJ7Qe32LBQ1bloYe0betU06Drgl74nbXNkkwiNMy2S639AVZBpO+qXrNW8YskI/w9Ch82zIB879wqO
# DATA iulUMw6O4qdQD5Tq8WTs5NAnEIlYrV9RnZ+jnX/L7aAdct32tLLcnzitnozMW8zt058ZfXpD5uKpEfFD2F2GIgW816+baEBpzSyK
# DATA k5Nkf9g4nAFqS0n1RV5aj76p+TNjrrB6YoKqY/nsNYRNXQIakndoCaAIs1dsE09U2FPaKICKhN9nc7x3iRntnhXqRrPxSt3v1q7o
# DATA c+hkM/p9+P+trd6+tebnf1+9fXv1D/5/X5P/396kMyzoUKoLLeXAUowM4n8KjnEAbUI+UTdYG+yt6BRIzqPZlMoirogqAj7jnUGx
# DATA eOq37mh89uZJ3frHqvPm17QzXTySXKd6mwxA5CbkGfcZuDGDZRb7w89wRIkth2qWOvw1G+Lfbgo5OMiUl2WoGOUUAqvgsOMtuo26
# DATA NCVrWTQYho1RpFoPlVK2iVF52c6A9OAfZmwDnsB47rbETP+pogE6VkFxb1gdJUt2QXmVPDHkgWReSwetTmQ96fU7x8OREqy7pPNQ
# DATA sjPCzkxHSXEyemk2ChI53Cgozc64JxRAhjuGbd/qY7I84at6MhrT7nRiEhnAEaeQcnzJu4xOguOqH+iblnX/bFCmIfOyEmXOn41F
# DATA tArgLfLn7D3yL2DIc1Od6JFRNoS5yXvCHvzf6rLwL6BhCxpCEyC4qbhubdG0PjqdkIY7sjHLbn/MNMERQ0TJdqDHuPlmva60j1n7
# DATA KLhVkD77C9/tQl3HXv/Oda6APhuoWHUDm7Y7CGAhvYb5QJi8fHKT2eR9bdicNes+XE9sbAPjHIsJItcM9TFCmnemjd325pPtRxs1
# DATA QjqetuGd9ZmFgn+UrI4UWyyHpgenNv5akRa4eY/wbpurX4vsmP+Ct9SfqnlUV1K6d/4KfWx+Czqk34F9GZZFXUN/rWY2uJP/5ssf
# DATA k/0dbt+/JD9ENNj/+sv/mLpAkG2ea76q8mw7ThYpPEqbdj8CHCjFgjQTgn9OUa/KP5MfwvSsrWGCxhfqrgVqXZ4N9QCvmAQ3oZ+q
# DATA 334SkHi/mlaXqia06Koj0OdOoVw3nEI8uAeQPQOdinCVzdUT1PbWuHwcCpuzCsAeORqBWl0TnYJJXCA/YkOuApH30+7jre+6+8no
# DATA Tk2RnY0PwiLm7aPNnYq3u9sPvfpLNa6LE0jYdkiVfgqb7ldyS5KNXGzKuCNhRf+IeslHdKrefZcMHKWH5xID+0e130m58084pJ8n
# DATA X/4lETVwya0ekDpO6P39C/bf1RMBHylKh/ZmUCD9Cjx41SNyeauJBu6uKgHCa+XzBPJ3GCePzng8OGu71I7+gbgsvMg77FRfUrBI
# DATA syRvCMoRI9AhjQqyNFD5fTrHB3V4vt3eebS99fgTdVbxl9peGw/3tnfMg63t97cfP97+iMFU5SWUz4cqdoSnw7bpWBlrzpkXRx01
# DATA kaZTTCIO6ol+QtThwNnhIUHWFi9TEZMkURERpXiaqcvS3M/JSxBdfX7N7gawK4AAs68TkF4qLmQIx60WVzSuvQjoXWxWYcoJm8++
# DATA tcPVE0AIDtgWefT787EUxVVUlXcHSrp0WuYYHnOlYH9FofkAgbbd70kQ9yC6INSrid1EhkVKB0yql7zHzXDdzkzaaG9oozNEdy5v
# DATA hRlDg+GZtaV1BfV9ZEWoa2mdzBNVRTNKqWSjKVxQcvNJMMgC4KBrPAYAoI34jDgSXXQU5Fjl9JaZsNcr1eFYt8RIloKq1augbvVM
# DATA Vu4spj5znup0AYnmPykK+U8oAaLroG4bPtcCY7hLMinf2RuHP0acZ9tJO9Nsh4VoGpiaYA5NCBGUoE01G2qs115qKFDuRSCRMcX8
# DATA XESeU0IZUokvyBqRKMYENoRfkwO1NZsgV0HX/X9GB0P0JUTRG2NJQpG5Tj2sgzMs/5UCSjPJXfhkPwV9wS4/NG6pjLncPlHXQn2L
# DATA M/G0QCpcriM8tbmwmvsskIHxHT5U92zAveB7N32EVrTmCuWgoScUdKQ96eHi494UVQUN6CLaH9W0Uxcr2uVvZmoWtJUafo/VZfnl
# DATA aNIzv9VNYv7K/b2Np/hzqTxxTV3IOL6AFVXiwF+QBzwxiB8hR/hNggupBBGOWwJR/cu/RpPTv5RfQA3ImFVZ1GrQd4zV08tU5+HB
# DATA XoC//myWA9Ir/Hk06Ryf2jQqDrhQ2VIwXpHGSVMF2CtFY8VggGQ7H76ogUqWk3dLgJpP8zN+aqqORaV1pqrzEJk2Sf+k9p1m/gpW
# DATA ZD95Pj14J/sO7AMbaqNq5OgZeH2j1bjxb1JJRiFddg5K7hrXSihBIEU1nnh0FV4QYB0kCTDlKWQ0aTeh+0BDWmYr6sqOBp3jooVV
# DATA VtgTuH74R2dC1omQMbvKO2ED/MqB2lWf84SPJ6NXZ6T+pn44h7SefNof9lppt9PrnaVW72Lmtvad+9dEWtHG8kHmTi5VR/Nb+05Q
# DATA li2coGsEjyaUR1nWNDSk5idwH46GiJamP1xy0bBAgpgN7TIMY+vAw+MlMJO/KZ3CdK/0X+jYDjU/EAmHXEwt3jIwaxT6eNwfOj7v
# DATA +tDxDoFJOc3+pPa8uIHo9xM03z4v3slq+39yT+3V2r0sgI4U3hA0Hk5miP+os4QLQFNHj24i5h79feuAdlzMgqREMeSGq8JhdSgB
# DATA Wfzc5rgPBVIMgCSATwXhPYSAgWSPp0x3RAK+6SAqilPHfVGdwdtcep5SJCpVAo/4b13Tua4pzIbjBlcBvscRBVnJntD3EYeTIfJ3
# DATA nlCqAs/bOerRsCo31ht7/o7xsGjgpoEGsmTZf3jhXW5xHjWeG2ZrD/eOzC5YONpE3qnzOc8/AlOB2yVwiJ+hAPFzkBVQSPgCr5k/
# DATA oyefgTTxO/RV+ExJFH+nnv4Gmc4khxiJnCjIPXmJwYsMXGIoVAMVSubNl3+bloPRmXSbAKhTT4RaJpDTiCUZxbBVwgEBbFl9kjmS
# DATA 6jFLmFC5yS0UpCwP8vuEylFkZUYfh92TVe6rtg4QPdVosoLMYpgLXKeZxyaw+SABFfxVfv45tuiUNF6eYtboPd59993yBhCI/UKu
# DATA iOq9zqzZ6+sIELMeTD2acq4jq7YUnxVzT2QmphsavkDYMbCPoyBZt9k4bCK8GftAYgmSmuFDDutF4NAqmTKEKDN17tNfDqzrvt1r
# DATA qO21HYIbAX6gtR4erBgzFcIVw0kmDkawm57soiUfbRJB4ac/GQ3xRkwzqu4NU8rGXUQkopIwB54nEPDU52bi97UAD0uCvmBC96KJ
# DATA HV9mtElI9siffv0iFW4FuJSo5QyWlfoC8hp0xWblOXBDXBaT8sTRBnAO6j7rPrHdSNYGLKRPqJXrvWtz5MtvJnsnueK4xTTRuw5O
# DATA U2c2PRlN+urU9V/kHHg4zF9Cp+6xOEvZhMjuNQZA1uloFObcONLmqf6wrAuoSZn0jxF/teUeL1wQoUU3gX207nVB13wvkMj4gfFi
# DATA J/aX1w4IMFULwWUCNQmeRopWLequRiVlx3kjSmfEXcDWdK6aadK6XbjAhHb5y7eoJH9ud/ibfaf8ATqlQ7X6kIJNAHsFBJ3xA81D
# DATA Nw+6QB9N+SARyJ5imH+qdv0yBqFaDQk/RgGQoQL5kTocXjCprcSeoDq7t4szBc0dpXVOtqV7qSkO+HrBceRJp8HgnZ4HAmNMWo5h
# DATA GDuWCSd119+Ijck1KKrHyv5m6Y3UuuJrsMG+koUm49GAvcHwmVqAZbSDz9i90AHmlLoX7RUfQT3c5wThWi1RT24IXQuoxvtdND4z
# DATA Por7Hh13dzWZxAIHXptIOkPyKx3AaayS3h4YlRGi4Rn3/goqrqHdtBJTuzJBdDIumNDHwKcCTkC3s689fg9Ho0FNYsXx3zTo3Smt
# DATA giEcnHBLzzZsFRRqkHg3E908ftZENw4lz+Rj+KNG20ja8nRosrHmuR/Qa3+fT7gLTTMYO+CCR1xcCFkDOgnEkAVo+GmxOjV1pb3B
# DATA 2/p9Xwz0pBnk/cHJAhnAyjkLf8IkYZnbbpydDtKwf7WKCjDtY2P6Cg4DGaFx3Ogo65fIgpyzFR4OkXEE1lqYTqM3yMFFJVTZa22a
# DATA q7yvgztK+zRXvFI/AGs6yqjyNzAV/t0fIkiofETOaopTTPKXncFA3jKNEs9KL+TJVNNvbE6+szGG58mqDGeAMwI8pEaZUJ1CfOvU
# DATA quBrrcU11P+Hum/9CizkX/4123l+7tyrzJ3JtAW3MtTbqVKgynOxFcA4TzcsiIP/W+tTYqfZEfXRIBrpOuaqsp8YFTxoTIHcaskF
# DATA afdgNOsdDToI05ged+FcZwv6yPyM0ItQmQkAOQb16rdoC/unZO/xbsmg1P4fTXpGE80mnQWsRlYDr3fawlNivzAzApDzxTTvoGEC
# DATA BP1eZ6C+fLMZ+BE5WIAK98/h0g23cn/82nvEdMm1G0Cfd9W7J9rN3PQzi9vLaJAw+gUHuNj44Pr/Gaurv6ga3WehSvqnX/6VP2pU
# DATA 2ePZFycaftYMnTBLSz/8i21kjp5SQq3bt28xT3s16ZxFG5HEh4RL+XtOU5tUmFv7lm1u3lqgOdPOPL6AQJxzdwLI7NIZ97EFEF7s
# DATA bNXtmC7QkHRr/vL9NzIlfPm3yfrTzbqzWAA7wTgUP00+VjUHrgsWeYJdF3gBi5POhLSnc6y17KwRs7wiIXbkmYixDGoliyHWJEqJ
# DATA nK8YLeUzVL+8FrdFaSuBW2qCAwtszFYgswNoom8YySejAUxGzVisHKOUHT0xLcarsqapBazexoMwOpVLnq+8NZ2JCZCVPpsgUPh+
# DATA qsa+v3pwub4ErclZhrV6RMMM6+KVJLsdHA8umblek2oyXWZcMSdVAxTEjRbInZb98IsDZzKqO2V4yvwz+J8t3ktcKVtpuW0kr/8R
# DATA qepfo4/JT8E8+HMsTsFyZBbXVkXAC/wCP6XnzJV+yg9/ZQB0aEo8eUo9RH0lvKRlSvUsWCGsZWbDFUgM53V4cizQLpyi/wdj6/5C
# DATA Tg15YCFajnVJJCuoIEWHne6ns7HwX6AH5ELBJ27ZgUmck9GXvufE0To3NHhkySTSVgWKtyaU0MnPEWFatVYAqVhTii+pmjr1RP0X
# DATA nBxp+zetXF2SZv0Ck3yBqGR+0mWoqa6v6sf4BABWm+oPktwRE48Gwt2iH9mFQHCtkH5d9hUVsWQqBAIlb1t+7XP1am7tOVI4Qk8W
# DATA 8E1SbFt7obrPOy0L4UJ73c6pon8UG8O1lle3F/yFVzN4+T7PYeqZBcI6xQXZrZqWJT86UuwINI0tdj1xKOi1OBXkZBMhf8VRnptO
# DATA OyxM78w0mupOOn1oYAWhbXFVLGoLeiUEOpqnbVFl2dyMavWqu/BDKEbaf882s88oF6yziGq6zFRmjBnNleuQgrBNnXblFZTBPbhM
# DATA 9t1qyFsazTwBkOplabxUY283mEGVqCdtcZiOJnlxUtNBp6b3dV+eqVdYBfy1MiHd5FLVJprUci/WerrjVeLoYPObbkdeC1QhBBVe
# DATA vIf2S7CqErxzf9go8innA6ilnEmCtHku8AXa9AF9Aj9uxrO/40s6QfQszTyzD5ZwzD70jUkKCH4u5BiTmuYcFhqk38Y9svKiM1kZ
# DATA 9A8tAuyKYqrp4q7K/5e5XBmGSdCtPyFP1H+i8BATp258Tn2NhbqkK0njv8rbGwkWP8fYdimzfKadkNR//6MEjMI51vq58xSUMUBk
# DATA DvuYviHl1HzEkeyZVKe9m08gQaAqw/PfLJ0aZIWdXhsyn2shXACrgTJ50P9B3mub7bLPm6B6QavtsN5giLXgBhBp/lY01eUN6Yw5
# DATA 2C+rB3K4ke10Ud2lyPauGiMgsYi9eSCyMIL/sJgop+JwQs3Q3fNSspsV7XIRweHOy01a8Al+YJAbcLKtp7bZQTyvJgjC/04nf8TL
# DATA pX25TxUi3gcvoL5QITuQJbkKdQ9wAswW9AX/r76PBcZC/BWqAr8Al019BfhVpdM4H+l75GHxW8a+/AlJ9OQXWDLXTnKtV2f2FMyj
# DATA 3/uGih5Eq9i/ScAijiXAzFvmbae29umIzKwDqx5fI15nz8moxFyCZisBbWo5DSaVMht7P93lHrhb3LGUPMHBWmB9sdUf5aAupfTy
# DATA lfudlT7mQ242C/ygCDcPe0ln4VKxN8YVGJXJP3H2Ctz+gAWwD2l8e/n4R87Kcb+k95bqsTgunEvOCGdqSsO35fYIFqCx8DrGGaAA
# DATA 7ca0yLp8SaTXy3tPYYPid8AHvBJkvVIbyxVCofT+HItgPRFSS//o0gJcyartSLcqhobxHLA02PL/Sqpk7/6OoJUYOxlqBb5YhHV/
# DATA zmi6LqwN6fp+hnF+gIH+W6tfjow8NmD/jRYC8HPHlA8l2VJrV9DbG1SbNhAKCdN7gfUE9xMvyC50tL2M3RWb9nDcS7v35kZYlOJ5
# DATA S+Nf9l6iD6YUnGrkhNoAC+ucm4q4UAkTP/gkmfjXQKFrbzC1+LK59hShHshckGmnmcByuciWMLdpvuZX6xSuoFJwXP5ki65nolkJ
# DATA JzNO4Gakv9USjL7C4XJpwCfUAjkDy+a5AybJgjXVE2PzaU+7Y44GvEQM5H+JIYkqyrQF7foeoT/1LgX3gMxw1BuToi//wcQ1gHHB
# DATA KW60l58hK5MKS63F9N1UOTsQKk4/R+HqL9wAKav5MbYv3MnV5hb4QpfY3Xj8/u7exvrj9od7e09320+3d/YWkQKPjNUlOa+q68Iq
# DATA fn/JCOdC7Wsspr9G3v1TTZqRpGMlya4emWIGfpiUC7TGEw82IMP9G2K+dGhDbG9Zo/+iqjVLAFzay62IsIS5B6tOqlLbh3RxrQx3
# DATA wfc/Mw1JX3nyR+uFEi76usT1O2TOEDyQ6th3rCBAyB2DguObep6+v7O9tdfe2HrUfrT9ZH1zC66Y0nokRv50fWvjsS2m31ihF+wb
# DATA lChdxGeph94kkqsqBFlBXt1qC5GXkh5a8Fi1HnRoTGGLi08bsZfXWouabtw5UzL8s/faT5+993jzoZ4K3RCGB4TBRy5UYpUT7v6Q
# DATA vLXMvOy7qk5U8AxREYsC/8vOi3w5Av1m/HiXDDhWZK9GNo6wiUX3DRfUqeYkW2sRnoLkhS1pOfZs1y1jSV6IaFZy8WAIhi4RUU2q
# DATA SeqSi+AZoSrRphQBH9cizdUF+XF6Ft4CnGtC6V3g0sKrbnD0cpj3nAZjzozyJuJ+UY9vwqzu6KcPMrHN5sQ4X5lAxI73wdIVaMDX
# DATA eQjPI7SiWUEpLtyl5m0WEKgnGmWpdOHjpcElvuRs49qRgc+i5Yr46+bSm7cxf6G+Cr7hCgCm/bJOssMjmzoP9tGiir8y3Er0fcwv
# DATA k0stBdd/TSzJuVz3AGMEOBhBBKY/Mh4aghR7+J7EoERsAtd5YbJzqv3XawuKbzwfyk4oiS3mC6qH7OqtRJpPSQFuLpBUBjqIPn3V
# DATA QlFnNh2lfmDAm1sYZb2lPooymQsPyxY0NmnPTxEr1mNbxF8Rtb6lTljccEv3+Mqub4Fr42duyryf3yvJw2DC5rzLU2rdCfRuRSm1
# DATA hf8Vlr6WYzhRjICdbukflG3BAtjy7YEhnnU+gezviqbyJm/VHHonD0M2Z9sa8lDZzK7YV0UrrXOYYymVtYQks/4KzqkqdQ2T1Tyl
# DATA xI9siAt7qHbhQ11lK2gEPZtRbdPijnqeYth09Rhk4DpSt7JJQWroT0yMVGdehbqP5IBw4wZ/6pEtnAnptCYDE2opZF7snoBhdZyf
# DATA wpkaT/ovFIHDn1mpB33Eiqf+clyyF/Zt853vyOGmXQabEsMnoU9CyA5TEQd8mt9VcZ+mJNnwO1aTVyIOcDlUKSLcw/SM2y7l1xkF
# DATA Y6FPs6ekpHDfthmSezFlDMmKT64oI8yr6GriQtnsxe6ZZYKAXMYDG7rPvawOdrBf+tfRBcZ6rbVA/yMR6dSq9SGlB656mVv1cFYi
# DATA geqfonbC83YRTegf2VI8R0Bc5qaKXalb9+lqYvdcBaY2qMeE8/mLUSm6fzN5jNgRBJo6KzixPWEGpUUynh2qESXPdh4nhMxH+XoY
# DATA AoKQkNQMT/KiaCym86HQHkgkOckHlAdmyCSANy95BJbGt/Jnc4CpSrNslJkyuFoPR3vYGyveIumj3BG6LrSkahPFxpOt9Y/Wv7fR
# DATA Ju2TmjryX45pdXBZdCOZg72jKMOCIyrb6jwihCsyf1/amY2/rPZnCwsdeBaghY5UpBq4lMamtOliKuk59Cmqn08Y+AZts0viisVA
# DATA xQzLM5WW4ItFCaz5KKQ/cVpuPzgI+bVXGzIScPczAA8cC2g79k3I3oExsDZmt0AYk5O8P7GR1SwUE1THqylD4ijOfcZ0wAZvm3rA
# DATA skduxmBxM4+XDdauE56IeaApOjGLzbMe6suJogk2dNdz2pPJ2Sju1otPlsH2Mk55bmgupX3g+CunL2aQKV5FGO8O/nYiBWPFDDIY
# DATA JZFgVO684P2hp98BpVxgVZl3yrGie7peTYp2MEo5ysiqztzmFIVY+V3mgyfEI319Q7a2UZowdRL549ZQlGS1/kbo6DIXYYctxyh4
# DATA 44QwznCYlCveRzMA1kj6FnGyF9BUwy2c3x7EslkVMbLMGy6IDQe/87GJ2u7my+qQTnIZ4N3Lx4X5cTjrD3ocF6+uF6hWAQ+ICtCj
# DATA G7X9dLnHUJQ8TeT1S1Wiux3qQG9Q2i0XsdeboIDbls1WVHojJt7pnVUFZOuE3uzNrR3qa6hab4YYqBayvqG6UdsH7Pj8Vd6dTTuH
# DATA A4yr30yj8PHgYkj4AbizTEuNsdp5GSaS1uuAev/lMWnDkUBBZ4BKQLohDGCoIzz+aDZt3VpdZQUypcMQHdw1f264eS8u45Qk3VLI
# DATA KUlGvyavf0XGzGUdmfblj6NebzZ29nMNO0TY1OxP9wtUs4Dn3a/VQURsfLzMMV1S0h6QLQkGzdEb5eCORJMotuKAbslwJAY5zTPU
# DATA mfeWoVq6L3PoRRbF1+X6dJZ6GzawDsKH+1lkN0WiDSxu68JMckELhmR8Ig6dA0rQP//N2eDVWNvklLa4YjOSEKWuTURShUEP02Lh
# DATA OHxO8R6NiALyHAhi/m7FwHtgaqWiQVOu0/BGoPwlV9XckKvgSjNH+yKQcFzIl+DCYLzVrdGcKojgZPEwGMjI4vsWEXQUqrcxG6KX
# DATA 3mm/gGtTe/SpV13oRuUKD1RNXaBhMQCW1wkLjFXX/Tsl2GbKORVBthYHR7oLZhbr2nZ1rgTihm/Z891yT3REPCKfARKHmOyrXdhG
# DATA Je3ihCVoFUcM7GhOkyLmxTlp2kOzhL1xe+RVlhll2zw6EBUCHHkKI8nxFLpNSIhyHoBQeTLaw6f5mQR+viQttmjCIt7NzOMikA0c
# DATA Q6nV8jp04pfoYgRc5z84qvmv/rTai3wAJ8cHVMLWuehyXKBalakbuNbyycKinu1BChIH2hxDV38yD9y8kcg87Nq7i33FIPmE8VV1
# DATA zCJXPjCO7HUZ2uKCbWMX2NqG+kCyIXmE1E+4xgaGBihs2+NOX7PIwPqCbM4+rBNEGhV2IJ/mWRA8fQ9JdDavT0kKs/JltznLWKai
# DATA DEp+GApHKw6Tfd8ioeR07/rfIN+YWhbJaMr2/ilrmM/1lDe9Fagncg44oAg5vHicNUT0hvpCzaksCcjAssRFcJNY/LDrLK90dzeo
# DATA dpFZdjaraMTc+6NMUfcKZaq6kfJsPhKHIWQl1x6NznhNX6jjBCAUm6LiH4tFWvjDrkVw56imIJw6mzM1Vv4iw56Uu+qugf+yVb1Z
# DATA HUYadesJtDaur7gjbh4whKkUB8ub9ilarCRV78mZwYgrBkGvQA6m/6/4KkIWtyf5IFeE12NWscFprYs2QjoyvAvI1XQZfbS7mQ/i
# DATA dREFVWTtpzmiIZlplkEhso4zhiZSCmRJHsTiQwdWxP3MmN/LsRGpJn+kRuHlTaxfLlot5YBDBbrsZ4nFsmxuTC3oOcE/rjBV7qdv
# DATA Nlm6rrc2XfPPWZW4XQaiuKA2MiJfmMiPlvZgbkZvywzACJFmeAPWd2JH/YZJqNCIgPpfrE7+IRP1QppjrR9eyafdFSy1YiNGsEyn
# DATA 1xlPGfLSiyWJ3w8X1DaUpmdzlKEmRxtn2cAfNcGeZDC/kZ1Yusre1jySesFVNkCxaepAeUduoMF6h5qgNJsHMaF1RUHA2+JsY1Hd
# DATA UsDQrFRkpD2f5EblopjII7zqF9RcBTW1B52z0QxjthxOHvKaBQ9kwG9KWXv0QgLLsrTYUrBY/p76fgP/VKRYXFkdVaV7kzVZlQwt
# DATA Xyit0hui7Jl0fmWYNvboNaM4td6CxCA6PeQbg4wTgGdlC7kUvR1cKtQLej1Td5Mn+lKyiGMm+RrWGcznSWcs7yDzYEAzk9yQcl2j
# DATA Yp/ISXMRfRBfF82yHXg+kTF9kaNHbYZbuqMETaTGtjPywpdVKL8ti7tmWJyO5I92xUlN4tWp81bFx0hLKrIJOUE1LndQD2rpSmfc
# DATA XwG87xVCo03JFg5t0L5Y0bhZY0A5Ib92kT+4gcauNr2tee+Q732oZnyg3p1rbOte3ukxKDtO7elITcRo2O/WQGG+dpMQil6eABh5
# DATA UOC++bxZnvGd8l1ilyihH3ppacvPHUx9qdiVmrlYgnURnemvjCu8Gf+GEmFbrFrgbKAmOP7R4ah35gJQ656iJqwG+Wg5LS3MVjnk
# DATA uZcuAOoVmBiRt7T3dGtweKtK79uSvGv7xeOROj7r4GAEhp06xgVXQKST7sWqaVDbBkoytGz91CSSIudhnQ73x5Bi97cE7gIh3L/D
# DATA mMmfgyYuIth7a8A8SObFboAdrkpNRCD5BAiiRN9JHiZeQ9cqxRhVqQTSaKVF8uzZ5qOGLxdy9mH0t1J0iNrvcujP7dXbWRVZWHzz
# DATA xQdd297FYdbFlNfdqVDDkImwrU24sKEseCSLQZ6PazeZUcZVpxSsyfGsv/VC8ilyXytLeTV/9PoX6u9/eP0Fm0IBapVQemKZoMOg
# DATA 2V+bZCw6/wSZLd/A/HlNyDnz9ev/u0Uc+PmXfwOhv366GBhdGtHRhpyuXO4y1tivTfDqF2OAxah1JseFTXIHv4C+csrzltZRp57q
# DATA GT9rkD0K/3R0vvgEtJI2JChSse5lGum4qb66CjNtjrWHNsiCVYDhZ5mYuTBbW2uYqIZmDtElTbqfSYEcVJXCvxvrk+MZbJ+n+KYm
# DATA 5NtWu90bddvtTHzZAM/ADn9SS03PUnBwGIHfR2tfW4aMYUhnapDWe226F6PBHNNHIwMIF2tQ3RQB77GOYOOtp5RmU3F6Jcb1pHkx
# DATA /q2VVJzuOmkx6zGhtrpLSgJbNlKnrXfR2JnqyuFyuHxKPbN1l4FKL1AX+qZk98rKMCIzF6uqTd3V9UU2hYS2uGdSuoBP1VJ49jsd
# DATA 6nWcL/dRPLeQvLBbU8+wwFYDJ/dgtBsgVNqgB9j96JGLZfEfKF3UModiDEcu/mbNO2hAcvU2Bn5IJKMSop6bzIkMO9Pjgs4jNFUE
# DATA dJ7bS8Q+TaiRCmKnOykxQfvgD8t5BPATumO6Y+DftAj8g6+e/MtGifEDgzYif1OIM/6WYN5hUgFMgu3NfVZO6igMTZMPSTIkKRHk
# DATA Q2ZlIJXWUXc4HTgszLEJe/S2NBM3aozQBYyS0tVSxbFVVzJOyv1wZ2N9T6fg3nn00Y6fjrtOycBsM3Q3KBpHPWxA5oVOX6Z4NYAW
# DATA XAEIR9M4ghc1+E+dnzzefvjd9sbHrtjpcstIOCjtEpTwe7PTcSEJ/9xNo1UU9SQfFuCJ3Sm6/X6L/SnBHDWctm5mwIDUwrbRda7d
# DATA xv3absN+a7dT64da9I+Hs1NccPizM2jsbn6wt7HzpJ7Y3x8+eyq9tOg5/VOjCkwWyhttdc1H177+tKYvJ46gQxxRyiU1KY4aGfW7
# DATA +RmJohGpnMSv3TNFhU83XvWnwl7rQQHmVJnBoXnIDuy4z7klT4zLdNjc63+0oqq5jBi5NXCZiLrvzXHZQ2AqCYTCsDAQRvm7158j
# DATA yuQ3/vC/S/7vtDP5waGiG+Ozr66NVfW/u7dv47/qf96/t27dfveufsbP33337t1vJKtfxwTMwF1YNfmvdP2/eW1lVkxWDvvDlXz4
# DATA IhmfKT46vLV0/fr1nbzTU+cdt4e6owMsEMJ8oDM33tyLZHoyGc2OT2IBVKp8Q9WyxDxOy/H6N9iVgMoAxepN9VN1dcf7M/9U17gT
# DATA deHWP4EL6L9HxRI6m8BFTBXRrBQkbV1kYhpTVFb/CW3qv+V13nvm9NXV1Jmns36P+sAEU/cBL5aKyqvbsmIs3YEaUGLsqXT7NVdL
# DATA c91Rg+Z7uEkDzoYQJTWcjiGxUr+nXsicR+R6ggIAhxhZZ/Ul6d5Znc8c42oVHyqmvf6w0S860+lZLXSQc0eQPiEn0EQEN6lqJ31w
# DATA USdZejTE9G4dwis/1d83E1cS5i7x0jf43xoNG3kUjZw4TX84nk31SzO9W6OdnFTkvloVFCv6HWtXeWgUi0Jv2ly8BvcVvKkpqWUM
# DATA 5g4QIk+LYzX96jioLV+H5I6qjbnzAw2b+tUfYLrOe/fg4OBxOaJQI9RvQXiXHcz6uG972G73h/1pu809I+Xs6FO1EVIHtcUqm+m6
# DATA bGLtoK+Oczfnd9cOkuek9TYgChdGrWaD88D25qa8dxPeU1Z4+lNnhY96DHpz9Ew969g5QHlzNJuKM6Dm29Sta07j42m1NMQFmi1s
# DATA 781A126+21hV/28NBosZxKEM/Gg219KLRXq8k5+OpkzrCn2jp+gEWtpOQqnJd3c/TKazIYwMDgOUSGV40eCogWuJf+GC0gqarO4r
# DATA ILfjC/cr3ofo+vbx8vujycvOpJf3lp9ORuBtmNjllG/VX/DOzsAFzZ1N6rLABHG6gAu3QwsZO8QBBXHbnj957AxEBapLQHHOnsCQ
# DATA /lFL7ex87kSJYcIoMS/goDnGcE8RtrnCfkw3bsh5vHCQhs1iuHuBy+6n65Ts9QccJQ8KxvdydX2dIE2zn/s5pX1HWzRclOYi5Y9q
# DATA /oFmX1/4GOkiTAutibgf4duswWWz+DgeUhLy5T2GU3Yn6tXyy5cvMefmsmmV8Mxti+HMOqZ6xUNyRaFhW00gYrJ2S6C3wEn9YGOP
# DATA ralr2QIusmqjhDtsR+wemB+w2uHWgQlswX8M2W4Z8u3AoYQ2ELzyin1NV2tkCNomdnueUczNdu+apG7d1AYpYZcqM0sB9jNXlCUP
# DATA Ev/bedYin3iBCKd7AzmI1UV0cpyXeHgxW3aSu1JPYv7DlzISGQcykiCi1p0qK2GIw+qiA5n95dUMNO72zW/XkzurN+E/t+A/ty+w
# DATA mN6w95Ob8aalKUfREP1BVrr6QdT6vIXBzZwcdfqDvNdEjpFoz1k7iEwGrkUWoha1UdWTPdq8MYtVxeT93mdFfTLMUWPLE3MPzIbg
# DATA MHGqinaTp9u7e7Ar0NXQj+iDzqnb3emY4ousMSbM1V7DSPojtdGnTkLHvJgN4BD3pg19Y0FcPq/qOhSAZz9QrTdm025MlVVaWb8Y
# DATA UYJjqqzBcf619PvAet9ZXW2urnrRBlRXY/oDsETEY7ZMc1xW10rftKId5vPFX3QKXaLml27YPme2v9xV1envC7vi8EU+UXJoAc7D
# DATA xZ/NOj2Q6UbTDiV/BaiQTn9IdgfjUww3P4fFc25XqIUs6FocFVATfJeZqFmdDQYITl+bpPvry9/vLP9gdfnb7eWD81v1W3cv1Dde
# DATA RG+pfEoib2+UE7M+6k9Reu9ZnP+E5sHbmJNcfYiRRiLnc/u0M0YBhe5EIKCsP9zb/N4GmhnUzUvdncBpKH20ubv+3uONRyiH9U/V
# DATA fRIfP958srlHT/NXY7AlwdONj59u7tDT0bB9QtnDbBUmn5edO3ZfMckzbO/mzsjw0+Ho5VDrBRJd0xLBcpwCOqNqp4eJ02nR2TVL
# DATA ceM2FiAMttWs7pWAz9rTSefoqN/VZeSyrib3W9QE/PHt1dV317797Zt3br97e/Xb317TtxYshT2IFJo3us0hurwm3Au1d2dwgy3M
# DATA IoJz8fEZymaRkbVh907buhgNIh2O6HmaNWbjsZKFLT6Yrs/cULa22zsbu4r6qrV8tP4J/PPRxsZ34d8n21t7H8Ifn2ys78jLStlC
# DATA Faq10QQctLH5xHaLfIY6Ezh0iB5wEPQIuAA2JE23ZvS2n/dMPRrNHz9LDvPuCKAJTEF5DBianXbcPszkvt6SBwdyt9rH2CGzu62B
# DATA wm98e6v94fbjR1D/WZHoM3APrX4v6LgCX+uxVtvc4AAWPX9p6YglUGRRNzSKcrLCaktcke/nk5FioJ1hkUCMLB5YBhaRpKKRbLw6
# DATA 6cwK9Jrvdintyqn6nVADCR/whnPBhc38oOU3ag6cms0133eG5xn3lKUwmnxcxKOqcGFMoQqnbWp2mc6Zc3/SW+Sa3COev5m/ZDt6
# DATA bmnSoVK7b+5ZGJ3kaDad4VINwSZXJOh0a/VK8nod26rWggfdrthDzwrwUqKkTUqgSX6gFveekpen6lpPXTztnCWq1SHxgs4AESCS
# DATA YgwCv6YdnWN0RV1yWPG5ZVtN9pTWW1ynuDe0fR0usFbOoPNAr1LKO2NpED/W1pibitgtr91cvrW2d/NW88631f99PwDUSLmnj2E1
# DATA 34OYUdUek3Dn3a4mHE0zseAxgSxsE+jjsDPYBb6OwEggrmLWTHDqqiG/z7IA8isVZjzwvzYjUaSQUTrTGOci7XOv3ZmmgZi2r9+u
# DATA E6C0P3fiW5HLr48AKrYFfpbKbEEzQUxb4B5f41JZsqzW9MUAwkFx1kZ/Sh4CxUmnN3oJ4aKFGIat5jLkewyane5o0BRngUUu1Loy
# DATA PBFpn4Uzg/5OSV2YXKiuA44hCLNme01eDvjzmVo40DvVxFC0ps8O8Kl+giXlUL3iRWGLuhATum+a9fF8+sEs3n1BK7y59L6uhXz+
# DATA aJSZnzkkEmZZrdE2fbNqSFflKHLz2VlzW9A9dU8DXUMyF80c+vgtlG3UbZ9KwK9bNxfp81PdV6OPdURVKaZyNI/6E0XVSc6pGF3S
# DATA yUeJhginKDAVBEsV79nWKAm3sNTsyvxBQup3YHDKtdpWlhVOUG31XhOPrIHYnUKdqjEB1Z/7y2sH/j6pvDas3a3fvQ33BtVctsjC
# DATA yKBrUuNqfV8nKU7ATAQ7gnTGg/y40z2LeMryBIbLk2IVuO8wUnR2GF7f6oazGf86zNbFNzGwzQx7eY9H883koVmaRAlFarNMUUWp
# DATA vdaS/IUaw8uTnOo/Rc0NcuAOIGKBSxRIMHwhx/sjUaJ+PuihlOlc2ezBCcmKSzmQmurRWn5ZjzGwMs51YIgi43FTrxySxG/0vJAV
# DATA QW8z8LkEqUa/RXBw/76Nk4+XVoN0HWXf65hF5prkUKZeWSQw29m61eT0j4fIjs4LNbO0E1zVRuHkIi3IhwXxy8zhiTJxhCq9kBsK
# DATA OJ7tYfSjAyRauls2CEmTnzY0WuuM+87VW5NJ9VxrdWuofYIoQ4i2QDPzyuHZst47GJvh0AQQyUzQWOcoB8OYNRNI1Bdr+pQO+cZK
# DATA KhXyAh+DhqKWRe3BNvEYGodIrnsIR0vH2xSoZ0Z5Eew7aNmBFNxky4C5tDx6dHRU5EJNvlpP1sgLwq1Uo43NnavvUI0trTmkn4iu
# DATA 9Eco3Jk3VL3L2FDGjSMA4SuCEN1P8ZebpdF5gZsbvwgDIqCgVeEgRA/kvFiMquL0s/OBxmRVlzk0ROMK3SNtoH7YSRDKMFH37v6o
# DATA l3rxhOBizFis+9ybgzA+NVQ5ZQQg55uJyvv9aEbGkpxFMWoaQxoLBHWDPpi8kV4wZj4EX9JarB/ZPZoLfXeBH5mfSRVLYDw1Lonb
# DATA 50MlFH/qs0JnQqCbopoHsVrK1CnaBVIPm9bIcn5R77Wge/FKN7AKvoOC0jsH4xTrNNCl38EbZ/+mZWpZYxmc8+Ca+rTyxm1SHy4c
# DATA ioFFNEjcbOg59mOQHvmEzqbj2bQsn2WZPZm8YUyXURsAa3AItmRVz+EIvGmgtrQkUbnTuKJro8ELbfgzZRlcgzCTC4b3Q4dvjeJV
# DATA T3zkjf6R+F4OCh2Nh2c18VbxAqg/W0SlqsalbvAJ2AnO4CLjTICOoCsa3RPVoZogsqJrvJ1a4CtB46cnbePtICVfUczhSGB/F+42
# DATA hLr78NnuXnv96WZ7b/u7G1tAXHd04lb0gSLzcGISMmoVccup6sn6zvffW99qP9vd2Nlaf4LqF60z7fSU8KRqMC49IhmlEePj1T1d
# DATA 3939aHvnkaxOfwJ9EpNjnAr4p2EZIKEZnoF9WcGi5liwekL/Ke90TdPaBVvlkb+CTABx7G2qiPgCXv0LDCK2CrAo4+qzKLFMnwCu
# DATA h2XP+2nfkzTkZQS2oZV/Wi3t4E1ftLFCK/hQ/dl8NTB9TuXtjQrPC9TTk1l+LdNXY3XFBH3vFpsY+4est130fyBQ5upkqSxYWNi3
# DATA IqtmU9hGRSTnuHMGhtq6VO261pfI5PBDq+/UrtP6TqbuFnAt862+FCriri7JeOJBXfdJyP4HAZq0qUzKXxqDTl9adCFTZbYw7xWU
# DATA AKeSMNDI0t/rHx3liHlGN4J72OhIzRnwEiXxetwYfexN8nruCh4LnvtUT756qP+UsTXN6HAFaLe247rDcOMQtb93PQEHjlLXb6wO
# DATA N5XtsnfAfYECQhjyDuaTSuY5irs91LpHbUNhEk3Tml6UMmgJI23ZMp2IlHoPk4Z/qCe4UTFHa9PfuRdaqQd2pSMWFJrJuRUyLkA6
# DATA 7PTO1EN1g8UA09n+db0g1ynb00xDTEBxrdulXB1dJZ7Qp3M+A0WdYtvTgpun7mcXqewiKm/QK5DJBuUGUVU0jeHfJvIxPJnqmkfD
# DATA nk5y1YPjk6mxm0uOqO7rJDw3kh20fCR2Gdwont7krK2EHj8gI32kVk89N1GBZJgnMhgeHTfO30TYnCnCCmMmp870oXQtRmP+9EQd
# DATA Eujad3CnJ+oDYHNoXzgDhbXfrYewQQfl44WAMtEZlj5AMc/aYVBhH6BSlBdcP6BpxF82Nw7CZPC6y4saEgOwgVKSJSYTB/e0GTtC
# DATA FsvpuoV9rKa11qU2AukYvdSVult5ElSJ8ECH1VLkoBqmZe7ejLf2zWTd+iaBfUXJv4ORYresY0oMMAt5oKMjMYCWDLt9wMRG0PDk
# DATA UAmovcEZ3QEb0Yac+Ow3n+L4NOtrr+Ze/LqKeZUf5Yc8XtJmQ+xzH/b3JIfzNzbnfDqy8xEN7oetbqwgNv16OCZKsrl413XV9sxU
# DATA Vh5zmZvPuvVtX7EhxVbMsJHsaH7tYE3F9l4Jk9QD4DN+EGWXLAtH2KPg3hEGx8pQZnHUVCk33P1w/eadu7vPnuyiXwvl+eIwiEZx
# DATA 0lEva2MP5vUkf9XrH8PxRDVPgsxjTEki1e/nw5TMQSgBoz5e3NyOB6PDWnqDSX+WuTyUKHKPuRhP03XeQtcPgNVJzigLmedUTLu1
# DATA OWXoIRSwXMdfi7mMrjNBnTWZv+4lYrpRr1Rg0zP1GKzvLHoxn1KSHx3TUQ8PVRoNRb9SFHoY04zyEDjUpn4o+L1IcUF2ot+UtOJe
# DATA pRZqiTQHizaAV5dluLro4Hb0nFOT1lHT3lpTN/RYIyilheHh0vdL6w5tZeJ1WXeUeLJM4GyxuO5YT87QTFAaBR5+oG9Cy3wTqvpa
# DATA R3VHA7php62hlty9A8KjO6urQn7Qwdl2spvJ2v/3o//tDvgB0n3T2BQjdzqTt4WjaudGt84LOr3kXUREpqL78B/vbm89Qizq0qsK
# DATA EZyr3TjMU0NkMIcFSZUoX4Lehrz0GsLMJQgANq+kYYA5VVW0OBxKNZuVB9Ku/c8Qb+rnCfn64z/fvbW6etON/1xbW7t16w/xn7/f
# DATA +M/tl8NkNFTC9BQRnXp5cjzrTHoJ2ivuJZ/m+RijnOCAKR6CkArol3JmfaBeqAMJxaORoHjD4xxbIoSTnxAsg4nLVEdxONI/+mPO
# DATA wPfmkaEng/yV/TGb9gfm17RjYj1twhsTR5qfjoFULC3tgYthonMegp6YsO9wttKlne3tPa2pJ+RUU24ZYfQMNkm29Gjj/fVnj/fa
# DATA 2x9tbey0+ct0ZTSe2o/SpWdbm16NBRKlHv9b1kBDw2BlSw+3t/Z2th+3n+5sA5KgW9vs6OWKTHfX6Pk1whJNRtDj3c29javWUpDA
# DATA /mT94zZ83n7vk72NXfBmtBEu5iU8V7Ivjr29t/ExTkya7j8b9qcHS4+EGGa19bhnWQ2Fi7G0DnfJ1jCfvhxNPgXG3mBXnh7g+k/0
# DATA BC29hx5VrVMlhPTR8szllvY5S+DBEjC7lrrpQYK7pY1XeXcX/AVb5jDxQUqqVnwFe6WIrsaDXSJfSOwmsJiWElaW9jcJzfZg6aMO
# DATA MKn3ziIdU3Oh12Lj/c2PYXb27UxswUxgkOLBc0g5O4AUG/qR4oKHsBTPh1KaJaCHHk2iKQFbv2ilwhh2A0QMN2sURl850KLkROBm
# DATA taLvkEdzqBaceq6i2xmDr2ebZFN6WJE0lFrH/8qkVVqa5wV3okCMS6ahJY3+uO2UxLxY/e5U2mds6AXcQPuvBjnC26wmiDOOL/pF
# DATA G9en2ymm7uMZJt7Em4Z/q5HAfusJF+tyaOzmU6hHzd8wn0qXnNQxU4LwRG1lJtOeWlIw+qlK1GCKE0S8UbN+OOn31IWxnmCsKD5t
# DATA rZpQdMLM1FOBv1k2hq/RooSXSPBkMJVmyQ+T85s3LxzTLr95kNy9rW2GcGWojTOt/O5TLlEjGo/hP3fv3Ll1x95ZqZaqGdM6Z2BH
# DATA WNq1MPNwoSNrN7+le1Lt89VogtdXfe0OOH0dUp7iQ+iNrmyR/jxCssKfaM/Mzml/gJ7J/fFdDKpMmyl5IVgg0f44de2cR+k5fXiR
# DATA FLBfk3MsfgFu5BDqymI8uZa3klra7x+hAuActQFwvSJdgowUFaMSS6oHSCm5EtMEyuT8UidLN35OsKp2M8WWFwMzbBGzzovMI9Ep
# DATA 4TrABAknZtodJz2s8txWb3qN+AG2VdlvPjdHinaSD0Yfztc58vOL5Px8CXx1VD2nhGOrnuA4sVibWcW95GjQUXc+Jjr3kouLpQRz
# DATA pPP1A6qhz5S0AJrMk9FIX03UrWM0ATe75bVVdVUFQ/8Z9/ue+kov4fXB6Do/Vk+7UwOuTZPTm4zG6vk57RXQTYsZOU/O7dqfdsZw
# DATA xarzicouVG9txfarf2vHbN6e85RfyC7k6LzSL07yXl3nNu5qYz6FV4A4aCo5zaedZHAbvUEV4X1xd7nfPVVnXP3nxV2aJdXjYW95
# DATA mPePTw5Hk+UCJgU80uXDTg9smvhsoiY9109gOOpQqSkek3vIzTt3Ltu4o3cZTvKOWkxMujjuQOqf5elotHzYPyY2s6z9TzCxtlor
# DATA 6ItqQH1w6swtrZHdG0cUmF+yO/TbOftjgZ1w5ZU6Z1pyITuv/g/kDINz2QW9q1GTMXMAJrDE3ts6dDOAKEkVpW4rIXRr4+He5vYW
# DATA xfCxf65Dum0l6MB0myBozEPw41Wctdc/hg+FOgE6g15ToFZwy8eAtoAOIswyOOIp4SRFOa4AQU5xOMpPugc9nPbUhqOOQvl4tm6H
# DATA p+CJet57J8Wsz9Esok5noZCeiX3T2wCWtjwFp+MxyLYOTbZtrBd6ZuBQSfalxKvI8jHokFMb0LbE8MRJX612i3kZvPwzb0LsyvWl
# DATA a620k0mk5tK2OT85QDWoinQb3sRRirSCbWy0qbY5xZUM3bB+bjgDWrPPnxvM/wbfALgbDSreYG8/L52V9z89jFVkNmTy20KbHura
# DATA eMaY9RxOEAiSSm320oP95tpNvcpakiNmTFTaSGtGqKMk4Miy1CwOjCwinDJwcodHU4ofJQgP/IDmN4cHyOe05O6KuLqmBnUIg+cx
# DATA q01ZtUXqViQ+9Pn7DoEladtWZ0hyAi55ouqm6vQZ7QyLjqYhtaO0l6M3YciunxNmf6zjKJ4z3weRBqfMaEj1cJa7+N8j/G/KlxjR
# DATA fhZ+UVGW0xsCG33ZH/ZGL2sAI8F/G4/7dWQiPTNq1UuK6OkORhAEhx73alQPFW87HKEkBboYwGRJ+MQn3UlHEfWiYW4nV1v56IJV
# DATA VbfQil9t1cVJUJO0NUpGL8HTnbRPfXDkwvsw2EDVjZE8tfSVulD8rg9YqQDIWTkpBU6FNyWpkXzSxeYHvYXs0sYiAkSY6LPx8aSD
# DATA ZymhfFY8JnQgAEcxDYBEhxydhKYF7dhE59BrSCTrst1YcyE5IbVOQo7mQsS9tGj7XKC8UL1qLUDwgh66dZOEWyFTyrqy8HTRScdI
# DATA dzoUcxYrRTn3Wwg+cJHGyVp0oWSjapau1iLPEfy5dueU+qCpgMQZZ70Ce9oC1qrxI8ZopSrXYXkx2smPZoSdknB5fbvs1VE1OZp0
# DATA 0EFYqykbp5+CanAMlt8WNkWuwAi5cNR/1UobuBeXY3jrHgzsUc/Cv0LdHvwrtEZjJn2LeWt8ek0HaSacEgalwpaxWOuImTY4c07g
# DATA qKBAL85sar7z5YVCZy+2JXSGXoAH5lSf9qqIwHtoDLqCUtMu69d9M1Y9BA0NarIbL0/6SgZN1TMXIUM9KE1AToMO/L31c9o2wWsO
# DATA DPSKoEt45GugYzUQ7NozNYZreD1Qkliufs0pjxH5f5SsjlZv3qyan2dDCAVKnr3/USLWS9crQw+pIZ0XV5hB1XWRgbh0IeqGT/7h
# DATA aWO3vbm7s/FBTX+l+4qjkQ9LBux/F47xDcZJR/yr1gmjlE2hyHbK0FMFFLuUhdifbvJ4dKYXZsBYxddueomKy+qo6SBo1//KvYup
# DATA b4puB/SPOCEoDKb7q8vfBk3fnYsVxa2egysB1ZVVUmCYce4JJjOZDU95dshRqYgRUkcX5cEiEJegGjVVZidQST7eSVLuZ+YnPqup
# DATA Y02pDIABzcY6dV9szcu/how0C3yFPmJ20uNAdrbaZYCT6+YuZ1+0LQ7Vx1VnIr5Isg6ng2HnKk//VzCC0lHEveK8DcF78i2tuUxY
# DATA wsY8k+yarAVsKbgSDzTmQfApOh29yB0kp6tyKIZNb1picDlTBSs9A28cYahQv25+LYYKpKA8Tb7F4n8+DmwG6nAlwyvMeqo7UVuv
# DATA aRXF/++NSfvvkH09AO51CfYdn6R5TFV4bSkWh2Bvjvbxuc/xH1Izz12mz4277P4pLgWboGrAJzvLR+vL7zeaKwfvZJrx1ywDrX2n
# DATA Wbe/su9kPkf1VwV7OXeOwsmp5Lj+TtLUARsDjaqLowf0iUQI+9G1FtMWuHMTBQHbCXo6UjU3DzSaRB28ZvEL7/QvPprDfDCCcK3p
# DATA SHVkND3BcC/UccgQM0VzQYSLr2dqIXXVVdwEnkXIr8M4btT2I4ztQMwMil/7kC7XMjtwr0ktqkw6HSEvHJ6lhhWp/2YC5Re9G+TB
# DATA nct8cRjMi3gUbn7xOdzd47QMB6CDXb8yxmvG7YzD7Ky4TEjjC6STedJVWH3JVM2VPlzsEPREkTdscy7Q1Ss4Jc2lS/fIm+OjdP9c
# DATA zdzFZYkSG8HNHQQt3SXGzqjkvOBC2s24UJI4vd09cSsyyyyBDfLOcDZujzFTNSEYawd95+zCO+1l5eTho6B9UiB1DovRYKaml4Bw
# DATA Gg32LiCdz7SoYNpHmiFxj/CrJkzz9ORCIEt11UbAzOAIJXVjArE3RU65AVliAMMF/DyoCFhF7NKWra0x8Jg3zzPk/90aTd8HD8NI
# DATA CFEAE8UAeMjvH299twbtGF4/h0AHU8BClpoF088LCQeFMpYJyLczg6cD9GYTu5iyh6ZXLGysxqxMTteNuKFjY2thaxhNJ7tE4XVO
# DATA JWZuvrf3cZbFm/WrcGSoR5s77pzGKyHcD6+iWiCNOTXBdOkHSKVgZGvyKQtXrtdgll16XZHzysWJrTAfV5ha76wimDedVYJV8Trk
# DATA HNjggEf4QDylFzbACbu2tx5/4qfssr+33oMEWw59qjg3PpB2VaavyWFM18uHF77BU4ucBf4zHNWyavm7dMXFUUiiO3/R3RHBylxs
# DATA R3jETqDxG8m7Rr4lDm47eytA0Wzh5h/KnWjg2L0e8ELh1aKHMRTqtjw9Wv6WBVjmzdU96Q96E940vP8qOYtlyZKDhOIYd4E9B3Qz
# DATA 1pdA750Cj8+E2scYD8W/HaQ44B3wEIG2grfS7YMbyQD41PgAl4UNOrO6pyZSXQzOnGUtIutqBqM5Kvas4WZ2DSYRv5CzSF/xVfto
# DATA BDKyvpgXzLwjbU5yAyOAv53F1iV88UAJMj6SOWopGDSwxLJA2FaXMSoY7m/NCk7eILdbaJSsxTYcOLDHNxyfKYeYorv7CuG75Tpc
# DATA cu3urW/dtnA08Fkg7vu0DDo37vQnRQ28LIoYnLtwDmFQuLrGABuib0a4LRkejqpYYCcKzCey8pIjFuIh+NpXAvUDSDkHcDGA9DMY
# DATA yrmb9Zz8p0eHkGOojUNvgyNZC/90jriEh5tiSmGEiFtkV4hR+I7H6hFvCjTVk+hfg78nbUjPaPcr2svN86pmSdAfqGGoncgez0Wy
# DATA vIxfU3Zdhgp6SelnQFPubD881KITDSsZB7vS4iZlziR7m3xJiJeOsYE2LXoTYYs72D9UIsHPYLO6LqhaRYG16ES/B5lB0Zt2uidt
# DATA xj0WI0L1LKz5VeZ3h6rj2itnONw73C56yGdxY0u6T57UB/sWRXO1fvfmRep3u3rb8bD1N96iv4UFJ+VKF3EZqNoVMvSn6g9ulfYE
# DATA ikQQDQyFMbJbda1RnKShNGd0dg6Joxocqsai2rNh38RHBqAWeqm4AzogtdeUOjBKzlKKuVGmKxGl0KFRdZmKSidHiPVSrKqQkcG6
# DATA E6STWryDukM14PNYPR6TWwm7YBb7zZuIH7iferFph53i5PmQfXeS5Xz2fIjodA4thY1I1YCKDjG8QT4BiOy8m6Rms5oyMC4qAZqB
# DATA LJKfmMYSnVgApYBbTcvUt3+nqbFlnQ2ByFhokYCIM1Ye8ue2avWKaBkVgv/qQqDIKPqvOEBmPBt2pzOCqeiedCZFK733Rz+8/6CW
# DATA pV5tYGKZ5sUYfAaxVVU91OGVglZyTHaAkVXOTRVcpmpYjGH6cChsJ/FPPXfjABxeseQ890kXZVJ94CzbNxnP99+gFoMwzeD3v3d+
# DATA L1o/dHg0AZmrA3kJYUD3Ia0SKjX0M1MxxUcweC8/K/ybZuk28bYKH3RL4i6509gHkPicoVPq2jAoVvglnhT+25Ju6jaeqpY6Vfy+
# DATA zuTLAViwzRmXgf3UD2lDP7PNFGl/TZPC2dHLto5mQxSpZWIgddtdegquWX4P/J6iRY5M9EgJ6O/LzRfIP5QMDiP4l+E3g3boPsO/
# DATA y3DdBRJOvVNHbFpaFL0ysawGx9WJC2LTSoMa9nKYRTEiujKd9NFhDt7ex7e8uZouHCvOBxY7gB1IgyKVDnz6Dtgi5ef4Tn4GRXDd
# DATA 8dN9p0Yf6pTKt5KbFcpxM2Z9e3FqzOIVrukFrmCGsM7EeKodhj1W42HAkjDjoIHqZuLcxHASYg/gcIGkF1XIZrAZ46g4GJTMnLfR
# DATA OXXidov6oZ5jJLJ2TlU9glmb4CppvogLE1zm8cRoEV1KfJ1xnzxBml+d8DudQKxLr20rjwm35tQ6paPWiqBUKBf7KNdqwT6YURCM
# DATA ESZM44DujAxHJPUwFYdB1HEcbUiIQsDrx9GGAKCcBX0jHPuh2BopjRfF3AjwGPrzEr21XrkrnSGgxmF0FOJb4GVddyhl28lTdC3Q
# DATA KZ5yL0BGL+2+WzxAxpeCP7mFIGCzBgY2UZ7Gd8LRWIwzcsH33CT018I1A1bPVjjPkiqSNcE8J84YHNWcXB4HYLJGTVGqO11IZ6Qw
# DATA vUSVdaQgaCoDvfOcLaxXyoKKkuE+OoiyMcRyvWGzJBsySaKtxEsBsJNKuJFHCNq9Zzs0InS1dClaZy1WaVp5/JF7lAhm7nY3fWTg
# DATA Hz7L4hBhN+nEX5Lu/N7mrXQLyCU2OTCRT9DFu+gqmUQrWpbCXsanzqVMCNxxD2y1TDbAYWI48raXp14ka2yhuY7wOtQh86ejFwCb
# DATA YzS/hNUlHnBQrsPnJUREHZxi9MV3TNiXLVfBKZgN9gD6Cow3yxzFiwvUb/tqNDT9aV66KUzbsMWoz61Ewidw1k0uJm3HgTiEU6Kl
# DATA IW+wtXkOgllWKWtxZCDnpWJfb3YaETvKDEfLFPDdis5A2+sLJN00VGGFM6T9U7yF9EBDxFpq8Y6/K/VYcLiOjr0TOxIzT3iYxq4T
# DATA j68hc9EmaRratv+1tMT/qcTTIJ17kTxKL+GNMLe20FvBif3Lyv19wYHGsCQz4FYwCTG0Rm/PButaC1x92Jcj5ulT5pCUZQvhPnp7
# DATA /KHnGiV2uWYFNNsr+F3lJjeqcxqvxl4sfLo36AxLaZ4minVB6xYgmEs6EsZPryjUxoEoyA0FTTqGFWPlA8GWjSmT0biPuiVAx2mA
# DATA 3gSx3mr4U8NANnoyNRjYpZWQE9TKdUkXy7hjIQSRny07XoHL4BXYAOjjlHw/Gi76p3T6S7gTxkd1nksH+L5pD75yjxKGcvFhXfjP
# DATA Wn9sc9UuIy4CoVqoH2j4GRM36Y8DF5SY2qbM98TWhjKm7gf4yEBsxjUIYweT9Rj+RC0DlRCJdBsUzJfNmxZcBTVatp0d8bKc98cX
# DATA DYhpWwrTkTskHYvXk9ur374rh2w481FqEI+eDw3K0dNRwUhHGCGvGkqWj6qRjtx+SUIb4qH4E6ao2l0PF0U7ZQGJn1REIda+08RA
# DATA xB8ypEKW+DAqNihErfpFEjKAiUQYuX37FocvJqwwTa5PusvdjqpCDderbVkVv+5QbjDIKdr8ojPpd3A1anNDKNU24a7yvFwkbn+q
# DATA eNZRahAgMHkV23cprW3lSNRKhd3H3L9tu5fgFOn7Em93/dK/ajnkI1XrknIoNtCm7HytjoYhnWLeb9JOWGRzECgEUIh5x8npYavl
# DATA LYeTDEw26x5CfxIcZXo/6iGE50tyZ+yIU1EYRFk0ILpZMcV9qgSPUJg9oaKnEQYLTi+nnQnwUfBEJvqB3B75gtljTdhZvhqiOFGT
# DATA 3KXY7cPcQFGnlxBij5S4AE0Sb6wyFFF/1DbUgY3DfkC+gMH5PgJUjnghIsUJ9xOcVe4JvM9ETlj4LCq4+iIKQM4lvnBSZog7yQdj
# DATA x1DpuDpYjbnuPZcvu7jU6L1rIYkiOD4ffgUQjkAMoHCwy65XgyCqzqD6mgYXreASMIlObVns4PBSlUzzgrct6uwCaxxtU3ixONJo
# DATA qZC3tPRvPeRLKaQORl0TEs4IlEfd4XRAhlv1ss2uhrp9eJaGLjmmqMmSFDodmjLsefhwZ2N9Tzsa7jz6aGeeEyKoye9qNbnr7O45
# DATA Ddr2f98eg6775mVdB2HKANtcz5z0M8N1ahzhCkq/SnoO89Xe+NgWPwMHoXi0OwTQgw3Kmba4EqdNbvfaxb5wPUT006jp7wrxeeUQ
# DATA HxxFog+OiJotmthSHwJ5DJHxrih1LRXFelwZmXkDPpRyl7pqmLAHmjJF8SnIphazr7QoW2MEIPFSXjbax7PKvebKdpulCv220OZI
# DATA 7ZoxHy0Fr/zr62VcoC6hcmWz2dZIOpSFatZQzLhnXfI/7StiG3rROWgr7Xr15R1u/f4aZ+GklZ0n30fnngbZ2w+GNgrVymYIsFOp
# DATA bwdZ1I6NH9dtoprFDYT+Zu35BnSZisL3NqjWjVi33xh/mrd5qjdQxR6pmsjKvfCGk1g+keWTGelFGev3d2XJfLthc4UNywgp9cII
# DATA TFcjz9wTVC+VRe8NaymhUXenA6TM/UKjUC0rgQ6Vi/NxqoVwJkDP0vQqB1XqvcDptQG6zU/zs6ImOWSMY5QGD0aG2VHND5fVvQoS
# DATA PrmN20AY1YPaPF1d3etQNE+TzeMyOUU12lIk/RJjBpbkvpFZxRqIsq5v9DX81djY2t7Y2qsn5tfexpOne5+YBxsfb+7uVSU0KieV
# DATA dAA8yxstoCL3FAlrnCcIBcukbNAJvVwKysBrgP6lo0clC68btAPS0RMDsCdfwlZXoAuo+QI5O4jBR+nfASaptABQ8SAUH4VZ75WU
# DATA aecAk5BkSnPpp1XFWikVrM326iWCNf6dL/qjWdGOuJtHLzkyKh2VqvFSZnJQoXduoELtomCgu2y8zFAkTE78pXa/wLqdV9ZZBte5
# DATA pA3r3YKApIl2K6FvnNpB0RTIap4fjYu2DcnFDGbqktZgIgyng9NdjtHtrswbwjwCgUPrRHBLrifRUAygUAeBBQGrceO6y4HMFtix
# DATA AvtghKE55xSDirX6aEIyXskCBYX90/56lK/HmgcDRBE/MtvZQ76+wK8tDqTiVOFHQEfmHjdVuw3z0G67p6rkY2eVBL73OZtJm8Z8
# DATA VxQndH6aepcJG3szkeBn7nlrusNQr+1RaYozchF0klR0Rhl3Fd4ZlsyHepNfVYQg3FTpmBsJ5A5Yrrfmgt0Gd3X3Gmu04gj82MAI
# DATA oxjcEG+5yoSNC0sn1ZZXEYYvu+hLsHLSNOVhRF6SRvlRGeCqr65Ww99HSlI+wErhcd6CRyjdojuu5FOJleTkhcMUcFdKDofvvURj
# DATA BB3rZEdDMYYGjfuOx684CEIVaP1Fysext0znHfUg4H+6zF6p9B3wmLQu3J7ND1QqYVxFfyoaMThOBxXdXuZGK4sgYVkekydPmDRu
# DATA tfJjdRfzP4XEbvHC/SEqsYMPqhoIFDJlA3UikHSqNyoby/eGmdk0enHLLEF4DUfuT1m3iVDv37yJKcA5F7eQAMrCexyoIpAhm+V5
# DATA y9Idlma8PCKRLsttJWHFSTKWwX74pZCFXIkgQAlhF34rUodD8vvi7WkZOe/Ex3k9MfnMKeRsgcbg6uOeLj50rnd+uLxYiHxE3T44
# DATA fsH0XaWObJ72ZL4G5a1oUSI6DL3zG44sXSJCh57Y2Ru6g7lzx5hL+6sHXrpAx0sZISaxJeRJq6ZCqwCObxndTngKF9yxHhm1uB2V
# DATA N6M4Mqtv8wH08KP+Kwg9UD1epkUVUBsvRgDxD2q5FbRVThQbL5JOdzIqLIL2xOKGB/fZr+GOqZu99A34yn2D+RCWLsdYtqi1y7Fu
# DATA ebgZUFEZOLK0AzHsUdwCFNlJJAnEnSn3KXAdhE0Twl6LbWDmjRqH+EgXt0YDiKa0lyFz6FCbIvmTdx7MnbWUCaCJfc7xiJPAS6kd
# DATA fAJpEs0LalUZrG1u9f5IxNUegxwcOsT6skoy1lyEsmqvxyun45OVVdvxxCxBQYnDW46G6t1wXWfcejyYpAKTLFreOkxe7raLz7M5
# DATA Ww4FXG+jCfTvUjqv3S8WJNxvbxOXan7twfRXoXIQ89HLyuam3C9/Ac1vyfmnW83bPvjz1G4lGgESw4M97QHIYmgAFjHKlIMsE+q6
# DATA 8nmq2JsocpZdzLyNJbOKBHzCVLFA1mdO9PyNP/zvX/H/0EsLzvlXlPt5bv7ntdWbd1fvePmfV2++e/sP+Z+/jv/5SZn172J6ufzM
# DATA XVC1FNFszSedAhIxm5/T08El8zbXk6ezSf4U8C9K0jjnXSVOFdHUzWfm8UxdLxRZfLi+t/54+4P20/W9D7WoZRXu1iSbmrPRVqJX
# DATA ZzA6Jh9CcBXTdeicxTc5YbHMW/xkfWvz/Y3dPZvYGBxV8RWYUB+v09O79Agjx3Sq47u3w7TIkAxB1I5m182tD8w36r37Qn9493ak
# DATA c6bUo42nOA3fWtrdUz1qb60/QUfOhklnQgx36Y+3n+1srT+OFFgWua+4MF5qIlWRW+LOxsONzad7poCt6bDT/XQ25kq2Hz9q7+49
# DATA ew8wadL713oj3GS4gR7ch/8mg87wuHU9H15/cB/TOyIUSj5tXUeIPPUUg7wecAzD/RX6eX+sn8Dlx3q43l8ZP7i/gtVDhMLmo42t
# DATA vc33Nzd2KPylOzod90FSQGgjjWuEsEa33714/n21NT7c+DhS9ggxse/epjJ729/d2Cotdesmldr4eG9ja3dze2sXQSwa0CuMWOkW
# DATA BWX0pH+KF8f47/TVlB+jYJw2XnH5l/mhOqr9IyVspRdq93cHnaJIdtVk04XZ3p2NXrvQIVLtEEbNh1CbC59WDZ3GyknTm/TRs6eP
# DATA Nx/CRvzj3e2t9nc3PnFsOHGgNBckjfsOM0GIjM2obU/oiwg/7fBsGriBMFBdFH7RC99aAI+tLQDZdEZHifzEFxoY+aNcPN3JuzMM
# DATA d6B1inhyBPO4ufW99cebj3AW1d0WKSt+o6cHSZyHJugF+9ss2JmT+wBi9BlzUP1a+xaqa9LnzzHsCV9UdOzZ1u76+xvt9d3djT0k
# DATA wWnmYBtLQi8zSMH1Kw5xDJd2wpy8ptEONTKBAT0GeII7PlDQ3CzQBzIhNB70b2M+aKgyCmsEL2ASzinkpNFILyjSbTIVQFONeEpJ
# DATA rxu17zQVq/3heDL8YWf26ofD2eCHil7sr6lu/XAwnuIfmSr0vNG4kX2HewW37cZmeCU74l64UNCZCcMrZkdH/Vdq+76Ea5LWaFgi
# DATA lF1hRSOYke3eCG8dl953zrLy3nuQ3Lxza4Ej8Gj7yfrmViwfjyFmWGNjAvnex7g+arXosPd7w476qc9+p+j2++o3T1QZhNtlTqju
# DATA njyjEiONc7rTcKuSl/OeVVtCsqa7axf6De4SxeqkzaU8dAwmG8pa0q1THjTSLMsuO/FRGg2q2gCX1vHBeguA53qTwx3Y1NRQO+3E
# DATA SZZbtq8ppN9u6//RAdBhOo6VsDRVZBNegN13SuIvPOsfqqksUGMB6vZXt1dX57BsnKDdT5483tz6rushGscnr8YSn9OYXJT1rYdK
# DATA vN7ecRutjQpypASVB2LmkeWlvMmoo14l8noVovois/XRzib6ZZUMwc5bS8yb8B8tMOrwzWcTO7O1vddWH248VP345NIdQW+Jq0O7
# DATA L9xDVd+zx+s7eN0pRWdvk92JKAqGFGDbsSQKkvZY1XRwuM3R5ijMG/KIH2RBMlh7luNq4fZp59PcYuJbCH/EFrtzx+m2/bP8WCFF
# DATA s60GZA0bxbGKpuyAY3Po9pDGDZ0onVK0grVpUiz8N/32fAMnpb5NOLHCbugOO3RiUsfcrjaeeE6sSl1Vb9pHvRa1GGjy7UAiTtVl
# DATA SPzcSASO3xyf0FhY0Y9K5T4YFSldqgwacyel0vusMmrM7gp5AngD+LkNyg+OcJWiZMEtb3Y0oxmBz6CdFmIvwev3NrfWFQmClzHr
# DATA alvkRMDmMpGdQMlueec0gsBrgg2pxII5CjQIriBe9pEbSWifz8s+4NM11O883nyyuRfmG+DelmUc6BxN88nc0cXyEqCjuu1zfziq
# DATA e0OQv08haKQ9JJDeGrZqvjK/6CPz03xTIVzh+B9+uL71wcajMNVBSTSsQ2Ka3iY2GY0dBwMtDFwzwkDTDbV07d3CKBvf0NXHfama
# DATA fhBx1ps3vI/EbmmQfQ/F2P21pofYqbMX2DbgAoiVG7oTi7CtpApRKogtxUTXykherWi5oiRVBrJ/GWGKlth27tKBtQHNiWTvfivs
# DATA ryL/i2g3mx8TVEKfL2f9nbs9QhuvPMLufIs3EXZK5yzgm1EuzmsCWjatk6/F1HvjzhmUAW5F0GVC5e9E1Aa6/OoEOovc64mycZ1P
# DATA Nnd3N7c+CG/3TncZQKyl++2rGi2SyfMJIaC7qDImv7NuFrR+8DtgcdiQhI/QqZBZz8IFXFB0SoOILxA6hp8C/5vD5bQmwJmTR+pf
# DATA iVKuik86A0zWCm3sC7Bkg6XOuESATYK2bjBQkdNtjb/nc5nmLzqDNKuAMLXVNA5HvbM6VvVwhK8J1BSTqnjFGm6SFcVt38LQgb/x
# DATA WHgUbei+37aXsXI8qcGHBJdKn72Fvkw64C4EFRvdl1R0x9XVu2fDaedVVEut+LCaxssrrCN9jGjGUDHWeZkxcoNzhBc9m1LwYqGL
# DATA jAZQcYlqkjT7mDMFT0U+ZeHqGlhpiu5JftrRnvQFKX9xN0Ghff3+wM/V4771DtZCM6VFqNHLgs0V+9yHg5KRQFEB5Oso9+Ed6vYd
# DATA W+UVuxQxGKn68W6tmnHhbcI+epOtnvBc93sY7QYGPYp4MMEWiFsIIb04/wHXCtvYh8oOXIWzNf5JJasui8XML6shjbWn1bVem2DE
# DATA 8vKn8NMGqaENQrJ+Dpv9tPOqfzo7LUt5IPMbeKkNeMK5JmO20xWCHrNmpnNNyTaAA+nO6q27q9lBll2B2MhIaEZFxNmjZaoCnOZQ
# DATA ebMJ4PUtvU8pcFtvVGtBv0wP8QMnUnvQQ+w72G5uADfJKyKWi5B/otFcZF9zARD1CNXDRlfJX9AURDIOdaM8PjF8bsxulPT5q9VV
# DATA VHDrfvAu4Z8+8c7mYNtcfoI0yuH5Oen3Ly6c7mjBHkcpbF5owM4Wlemp6rYiPA83Ptx+/Ghjpw0wpRsf73k9oZmDWJ2aN6+uUjjF
# DATA bATUC23eoq0Ik3p79Xb8VZR6nKedw9Fsamzy+GtFNHDR6GMqlRxdInibLqTp3Nn4d8/U5fKRklQ/2Ni14qODZFPw7vQADsCncAj+
# DATA oKASQ3nZBMCa7es+0feRoWd2xW2rlZxkTbB1wk26kS40GhC31bo9frwJRsTQkG8o6AERhFJDkSfr64yE54qENQ1V00SNvCkr+EN2
# DATA IbmQd5sgQU+d5wOrDkPPUGJGaL8MfCFgwpr6CFhpXRyROrqtaHRIqqae/NlsNGXP6MyQhuDQ2Hj2XKAUVtAldlqVJFZTKc5dwnvF
# DATA WFPnkw03wIANgnquiD/PTqsqrP7+CnLczsYW0AUpxsX2Di0f+nGZeVdzoZZoqvXX9BjkP7ZP8zJLmcrbJgaFnmvShMOVaSLmq+9u
# DATA bX+0RZRVS1Zu58V+K/Z19Qdm6xnT6dmwKxVhQtfViui6FtNRfG3q70BzgYokGFJM4RDVb1cpbWRgM4nsgdLmEtrsj3bkYJ0AoY2P
# DATA Hz7+ytXcrPqBwKISZTcrf2nYeCHxXx0NZsWJC8BUtV1cC4SnW/ZVUWbtAh00LwfRgp7j9sG7vSZCONjvIx8Wihu10dWixWkUgKK1
# DATA AayH858VudpRHbXkRauW1oHAN9NMp+nJghss90N9cNrv8tTKzpTsAjh9o0kHM3vjCRDOocL9Ead9GQBtwcO0Af+5rRjJSc7Znng7
# DATA mtrq/oxEVMEVWrzFj/IclSOvnWZXon9hEtw4iEDsayYTgmIUk27boQPqUBbTdglpsJStIV8FNICJL7VZYmxliARTzuwEfhE1JDgT
# DATA /vZMmwZ+sNKkKTrGsxdXgaqTBvdIk1uVI3FpFBTEGuR3hsfl+Z2NHWSSd9UdUiDXT0dT1M9R6CzAnHLSM25I3QpFVjN+33RvVBMI
# DATA 9x8jyeUCjfFoXMu8Da/LusFiDkty7DULkDFnBan+0gNTyv/ou6+UA3I+bGpU59IWnYH8x+KXnwKFRxYOPZpne7Fs3F5Wbt4YJim3
# DATA 54IOiixc4gdJ6GHeLPU4iwt3ezsboWnUP1OAUI/DTlZoJLhA8SGQvYpKUcL6aK7ueDBbrmSw/otcswH9uz0d1RilE4Lt1N6rZWUT
# DATA WO1+hIv5Jl5ZZRagOCSMHRiuqEkFktqA6boZdVb+vT7K+nuWuHAXgLk6/mU5IM0C9qsS46KA8fUCIJaJfjUrXR6vuAktdXyn5XSl
# DATA tHSvf5wXQKk5KqZRnHRu3rlbK6//q3CsiIIBvYGzRex/l3DAKFnbt+iUcc1dHvSB0A/6wxEeQccnQn6hfmbNuR6zi7g4lJ9Dm0rU
# DATA 7XnlZ8Rwzcfz+3jIAAjSueRU3Xfv3rlz627d1pTNdxDm9cEamwvl332TCbJHpzEbgw9bDRue/5Gd2WXSGS/wHSm8zAStfcWLv5gr
# DATA T0lHv3ZPnrc5+oD9IPqf5TzhcHgPqKsV/VWTYdVRNUGp2HQJpweWkD2SbS5xWt3G4lGWyf4ZfQ1i+LgKG+PFLiFDHd/2GByLJ647
# DATA pkvpuxfGIGauogmzwahecd9Ib8Ddjb0z/a5d0Sr6aX9IWlnWaqFiFtVa1mYHr9XdJrTdXc2Oah9j4/jQB5FDVIhYInlviPu244tY
# DATA C/1PgqAfo23EgjwRBzhr7qOIYYgKsHLXzn0wBGMrcz6I2MxK28DV8Mb74cbH4UCx3EKBIRQxsGdVn1aLzfJRf5g4HQ6NbDEDW8Re
# DATA j9VVdh5LXMqoKXu+gNMiMJwc3HjHg9EZgMnFNJD2rbrLmOhZRwLGvD0TDIaNbODlF2s6rZarSJK6UKoi8HHaQPLjRZaE0Sqea3AO
# DATA aQuxPtyy9PdlrYsw1DQIeHmaTxDWkn1JSqCr42znvWe7n4Q+I86tXsq2EuepSqiO6OhiMyS1EcNpGoH4pFj00+JFdzIN3tJjDJNW
# DATA Movr+k2vHqud8d5jSLKytoiGLgAOc64Wi6QmUfMifm+9FyxWNb74ZRbp6vlP2qovCAheG+RHEAXZPz6Zuoy2OCsaQIkVrTl1Eigp
# DATA Bjt7lWbx1NwEG9Y/ZC0wwRw0Hj56/JizR8yKvI1wBwLg6Gg2ZEwWs6W4CkLiVBukM72pthWGuulOmq8qc4U7DTQ6k2PsEWjjuG/d
# DATA NoJrml/g/NEeiwdzXs/U+wO3FUDqgcj7llNJqB+Fucf7IfzR1rpe/ZbWBF7jX+2IElW3WHMqQMGYVfrwgvJK1p1q3FL4Rhe7SQnI
# DATA SzM/MwR5T4xPrRotqjX0YQEI7TU4+Luf7BoQfKRp5tf2063tvd1nT59eVKwhHQw+PLUuuruC5k/xUfPEmlAwqQE5SIKCpZiqwwEz
# DATA 5Wiv9Xu7EzVzMeU9tbB4E9MMx30zNkC9sr63ub1FupZdkVV44UMWOSNzD1fp6Zl7gqKjWd/bfrL5sK2NyYrftp9trX9vffMxuJNL
# DATA n6Cv5bgteuSCY0fLTooZ/DM4enLDQDHxu11iODJH0atSHjN2CuZzFlbqlpZ7jT9Z88FqbUhr1XEMV3XuMTKwW6UMGm1ZKFTGjtlS
# DATA yGKvtp/IvMUzJ40C3mlke9I17Rbd8Neprc3l3ieGZBCWCuIXCvHSNXwaFxYiFAJ0IQoQSaYGW5nu5UqSUmtFCn8boRSucw690e21
# DATA RCXoS0nPQez3Ky/YsKBLW+8Rfr9gCPd76w+/++wpwtBWhaRTTqBAWI+rAEYAiQmWOkXuwPMMna/Et4ElOqoamHRe6mt2yR3BuR1Y
# DATA nB7PbaTq5h/mSxAZmG0SE5NEwTo/dXMlaTkbqDPpnoBdoFmmf+ACqq8S6adCI/EWdAq2g0aFUGfEwK9bl8AoRoFKgS/1tqNYQ7jj
# DATA ynBKqiEy3GstH2LH6WpfXtRDdYSeEJyygyCDby2qHeDS89UDXDDLFtcQ0IlNpSRjd5Y9Bc4lmcIY/G0oC5ccjmjpLJJexGxYjxZA
# DATA 1IA83UjuOi9D8olii1Xy8MTMk7qYfLlK1bAJwR88FZ6NbYhpLii8cgJuNblz2AUXqSfT0ae5EiFHg149GeYvGe2yzixKInfodYiR
# DATA tiWbC6Kk6xTYLZp2xDzBIiw+dC9/AXMqvnFfLnQrpTlGfdgnu3sbT4QMqLeH04TaLDWBXgYuQDhFwq3Bi6bnajDaf3XVjewpW0mh
# DATA xolvaROwEi3p0mCjtTZEtJmsaTrarKRn9UD4ksSsGaFkmhI3ccuEn9PebyZvcpRkzhmSiTR/0vuMnGUcHpq+fPmSQthgEyqyFd+p
# DATA UEC9uFwcMzNEb35xX6i/+QixvMQZdEBskLsdMnoMejxtSp7KX6q/4cA5Uwhldt/CDHq16kXhs53S4YYH+MeFjMEyuwl5s3bj9ZAP
# DATA byQ3582g+UJa27W/nrNyEoaQnDujwE4kEx31h/3ipIyeOXpQvkEIj9n8EDa/L33hzpF5Lo+DIo5zIJaIUQaRx2sRihI0HdU+uhQV
# DATA +Tbtfh5N5qSioFe6I6gmUTVEQoo5pSKVq+up8fWPi3WgBSn1Xoo3OEMVjRvVHldRp1nPIpHPdCNyGY2MXuRFrtv9F6R9LIpo5p95
# DATA W4mq+VN1QoboK1e6Z6VKkouH5j/94soWQK6gXnIc31zsJnLm0jGmWkyw6oI+GUnckpO3J5MvYLbDznpCKuJwhlYsKprFZXcx2AOd
# DATA L0DugpjkHl6iY9L0ggJ9HNnPl/BhFQ7qiflBixAR+aOzBYu3gECPxUovEbTIC98iuLhpNRp35QHeWSop0VNTPW5d52VuHHs761u7
# DATA 6w/3bLSShqOPGcTtpQal0tLbk3t14IpI9bkI33A35tJlhNHIp4LtWBHRcpa5XC9/NVaiLEZIin0QZAV3Fp0R8+niCedGV/KG69Je
# DATA RD0y7yLSnU1Qh9V6IxmK7UQvNHeCNh2+V+ffdvkzbZiEHFxQ3viTYCqL+HQG11DdfXOftOfdJhwa4Gax845vcGZaugNz1f40r66o
# DATA Syk6BdFZqhJEqnRJcnc4YsAlVARcV8/MvZFsjIK1lDgJPfCkf4zBYO7Rcj9dco3i4biolqx601/ytm/P2HHuyHF6eWHWKcUYT0TU
# DATA DmJuRDxSeRuK9/EK/bRio9tKPfEPgC9Kx48J3De8UfIH3q4uH7vdlpHrNXbVNhqRcVG+jQijoqc+6l6pOBqY6ql9U6e7cS/RSUGB
# DATA 6uF5qKBF9eiRwTHjvMvtNmfixRJVaHguM5TIACQJxA4uxlXYNvNw+3sbO59ASPn7jzcf7qVZFd0yw51/vMJhhSsZLg7ZOktIljnt
# DATA pk+Yf4o/nkstKwf8dfJGLnDNMBw30XI5F1sIfTbCm+YnSdRRYFaWqDyirI2wpVn9mZUKP9JYh/Prt6R7wNc1aSH0l4Ivfed8B2Gl
# DATA kWafsb1r9TtJepwP8wluSfWhPiee3sd4KjaNwGZ8F+cIIxf6lqwuydN+Z0DR1vq0Om44/LA8Ds24ZMSjvi4T52x0DpcJddYdfEux
# DATA Xo6aRsdYXD68i8wfhkEwZAC4XMUCt476EwwyGUJ6LC7h+0toOz8WLU/G7C2K/6VFV5QAG3BtDJuu9r4OHGS80C1qbtHQrVj4yBvC
# DATA YIcAxg/IJuhEllwjd1uduyRbcKCBNs9ZcJCexPwGgVGs3zJksaKqWEjYYj1yDM1lHXPGjko9/StQxpne1kOgvexNRxALF14kDqDK
# DATA xxBA2fLJi5gvrwvnp3UGPlN1bYtLJZPBSsosrFCE6DIzgDezAuw2pnOgYyMZFQwIHD8vAvuIcUSsIW+PHfgMh58ZziVZBueiZXwO
# DATA cYPysTpa6UQRzdEpxodgzLkGBxAXNWmCrET1gOhxUDhyVYY2HY5Gg4grvO6EVYuZR+QFQF0zN+5oQIBBHVlYHwVwQBu7BqTOrpnj
# DATA sOMY3OzZsKqciIs5X8Zs6UVV1zb8O9Beq1mJKa6dEHSabhvnwrXBb18yMIWqpApJmKLnE0vJq3yr3DMqsA0R3iL0WIhyzk1kSdir
# DATA /VZJFilz/9cBUC9yVv8sYqwyndLf+ZcVMclR6r0AySCEjYBimLtXNJxLkgvTOzdgxqUJopB4fiDJhCjCzw4u/FgPuaGuvIEW20SX
# DATA UjtG+EDsmhEZRVyFWi42L9550tZF9i9JWTRF8BaUw+dOA2Whb/sHrktbfbGvTKRfhfBQ9z83b5zwv9IOVG6V2D0fnjGKkzMZV5nq
# DATA CtAoQu4e9bvkRtzvqQ/7R/18gqYc8ZPRpHT3a/M3icXuBMkUnojqWq2Qj2dWkVnkA63Xry3I7z16Q/yfUzE2aIg1HinBmxmW2RIs
# DATA E7/Sb5ybu+5RFFrr0vBaEnzSwdjS7QiMLRvb/2kOEoSP6xPY/yMcttILwJdhfTchVhKFKUHczy6LSjntTNSdBwPAod8rSYCXwayM
# DATA ChpI/dIOSHgj/MT0xPd8tRBct2+7A2AID4tbd86jvyFRgBiwUBFeSrV+nDcmx4PRYS29kWbZRR2Q/1qDzulhr4PFmn4GuLrO5UJD
# DATA iOlqfQyVYc6KsdCdp8JdyolwbZptbGNdm1q2jQdGc8xjU8MKemSwDOjTUcfN3xgXZa2zw5b0zXBIqeP2Y2aoxPdnEeVd1PfHMVQY
# DATA Pc61iI/IosHnUht+WUfHtmPBFI+CLJBSvmK62EuFHBnlPkgCU74JRcWxiOddmXhWtvkc6SsyJit36ZmSYpfGUsSU7eFljQrWjWqx
# DATA bVsrvZ9FodnDr8v9ECLFF75ZfbCxtbGzLgzKX+nl6qr3D2vnFz2iUpkXWcFFRdyIbFRDTC/oQaErwzCdS8VXpItefcD3qPSmmTmX
# DATA yqpycQ+pKkgf40nQfrqx9chF17X2jhIp+TKqndC0EdmwOL4FvSa4poXGafd3hBSywZoEoXKbfMxVkebF8xxxxmsKa5Mh8G39DPxp
# DATA qUU9sDeyhjM96rW9dYn68vPFmRqf76djI5ZkE/4iua/laukx+9cHr8dOe3PlTRuvtSgL401jLZF1rw/Ge9859NV8jb5/Q7WBqzLw
# DATA ptG5eniTVuK4jHU6XM4OWSoVEHo6YG2oIVQi7As3/6iSFyfoKnWMfzfWJ8czmOyn+KYmYKVb6SYx8ORwNuwpNp4o8tcZJEBkNbso
# DATA kDCOZtME5w00X5CBAfpcNEwiZKgZEM3bHW6sli4vS2Q20Fy2nhpFQtkXJG1WlhFILGoSOmpmjJq18juaveUJuX0u1h+WgIC9dGnC
# DATA SJiYqo1T3RrM0RU+422zcAc1eV4Wm0jzYYRg4+/wH/iywA2TRdOLw+sGdDw4/3SAQ6UAOlvgZ9zxwG0HXzrZN61DgHoTYy9+GS2G
# DATA 6t+sJK+0zPGwKZ7Wzqsay5/NVGeKROxOJIrRqaybvW+2AvTC26fBPDkipzsBdWe26qWTwG+iytTQzj9/nu2cLTZf/uTw9x07hb1k
# DATA NlR3M5hJ2DJQ9axQVLVkThybSXROtPEEf1jjhdwCVbMynvTVkRDQzNT0ItjMWcA6VucZuiLIIUEHzlMswUwF/4ZLf9gfJRfDPbcF
# DATA SATFVF3nJ0GH1hTJN8fVpLcBZZxN6SISBJiTerAUt7M6VUDaALi4Ij5Ru42qrnYbVqPdZj8F6JqSb6c15Dlqwr7x+/sfcCfcR1pL
# DATA 2Rifve02VtX/7t6+jf+q/zn/3lxbu3X71rv6GT1fW3v33TvfSFa/jgmYAUqFav4b/zr/52eMO79Oaq7rzbX6dRRZrjf3z6/3e9eb
# DATA 11FAnCo6o47c9fp1zK2hHr/++y9/9OVfvf78y794/fPXv/ryL7788Zc/ev3T5PXnyevfqb9+++Wfq2fqyesv4K/Xn73+rfpYCE5Q
# DATA xf+pXv/y9T+pwj8q+aqeqH//SrXwmy//VhV5/Wt4pRpVRVWVv4LW1P/9Sj399Zc/Ud34sfr379SHVKMq/tsv/0a9/NnrzxuqeVSF
# DATA XW+eX9eZX1Qn7l/rjRBwAlN1PHj+fHgf/kgGSlJrPX9+PR+q/zy4f5J3eg/un+bTDuZVKvIpvEQtHL7HN3D44fGLfv4SAJjUn1oT
# DATA B49f9nvTk1ZPSafdfBl/1LXNYblQQmPeWrN1nUyn42XgEy/g04dUy/IuZFvrT8+Wn44G/e6Z1wALc8vFpJs8T4t8cPQ8vZfQlPsP
# DATA p2eD3HvWPz12nqBTXvNeMjr8U7X8/GqomB8UPuwU+bLqi3gE8C/LJK7Zp+HsiE3g9X89edEvZig9T/PD0ejTBJPsKGn5+ATuNieK
# DATA IZ2MBr0CWer0REnYHcVek+IUBHC6lECe7AT06uq5Ym+nSd4pwBAyHQFzbSS701nvDL8dTXr9IQA8MWatEgxBND8F6EnsNW71B09B
# DATA Zw5i0hH4qSQ/TP7drJ9PkxejgRIh769QofvoGTTJBzCMfpdGprp7BL9XOoXaL8UKPG8UL47hHcqmUPZUVb+iHr7z6nSArcqacJWK
# DATA kzyfxuqDJWh0i+KSn6FFUX9GSwFg/UGRP4UScEHIJw/ur1BB9QeeBDgmkKQQtwgqk+BzSSqwdnVYBqpK7NOn/bHszTeBDUKhXfUC
# DATA Vof3wf2VDp02aFV8fwgXFGc41ogI1birouoYdl4oWaffWR50DmlanoD8pR73jzu8+aCFkvq2X+QTOMdYlyhVqP3TzwtTbnfcgQOc
# DATA 8HO/OGxBU3YH9uPL0eRTXBssuqL6w5MKAyYRswef6vm5zwml7FSMwaoEXxBlWnuwd9JRSzgG2dqEzqktrv5WMt+woapfe3B/rIrl
# DATA CXyrjsdZctJ5of4YvQAtMeQrPMEDAAko8TWsBoqrsFNHjUR9q67f6HinJHp12qZwxM5GM1g6+FgrvPTRVa2OH9zv9V/YfhNpKPyd
# DATA cTibTr0D4y7Fe0pY1c0c5ur+DMi+PNFeLWCIHA176lQ79S2yaCuqr7DPabYj084PaNJvPtieJOO+6thsrCZJkZajmZqU0WgA030T
# DATA pvthZ9CdoeHzaDDCW0TeIU/yBKl90pt0XgLFAQ9CmGG1XmZzJL1RTkvZy6eAi6huIkoGnsHZUh0HCzNC5CBkUnekRP0+KNNp1i+z
# DATA /8x4V2DDPbh/pK4EsBPH7olSu0tOBWiP6bYB9dqMV6o+VfCBXnunKzZ9GnyzjpT9jzqn43sg97/odM+gQ8n/+8vkUv2nVdO9XgGi
# DATA BOeJebli+rbZP3D7P3D7edyetuUVmPxb5vFXY/HzOfz/QAz+LfP3hdj75bj718LcaUfK4RuG/t/PCUKCP593Kko/KnLNQdc12yS1
# DATA oGoRubvmn3LIINd07DBHRxxqqcauthWqZ3iJeAq6/QkyX1QEehOB04MijWbBBarlBnlngkkDThXTVjtrUEcGrAbRP817yeGsP5jC
# DATA CIA+FjRk1dNnBXyC0pbunx4BtGA5elfLA4UvEJA4MPr/2XvXJUeOK03wVWJMo2amCKAQgXsmqzTFm8RpkuKwKNHaRP0IAIFEqAAE
# DATA GAFkVqq6zChpurVjGluNzZpt27bZTtv82P+UWpzm6EKZzbxA5iv0k+z5znH38AhcEpmVmXVziWQCgQgPvxz38/lx9++bTU5r3nsL
# DATA jeEGUCeHx0fFkdviiHW+PK6hQDiEh+EwJWcRjVJlWIC+nmXMmOQ9iKKH3udkK9gWphcpxtFkzjEvZNILRyO0EgBJOIoWp6aEf5Ms
# DATA 09xHq6IR0sm8dDkzULOPbVVRWvPeUZJGqFKUYzkHWgHO1FYIG88Yw9ANEGtIAJJoeMhwTzg5XcQDRjdUtihdYK/AERUhxD4OvYkO
# DATA aQ3G0eAhh055iYjDp4XM/OsX/0+myopoMe8vygbJnNJhPGm1Wc17C+3v8fo+c2tQwU5RcpUWnkBWj/GKaEotNdKJcuSW+noY01g0
# DATA iSqMA6GXAqAsdTvLc059YsGNTc/QHaZGPD6CoAxrfu/t5GQmMA8VKXvYBmQx2BtXyprYqdySAYRTVqmXY4QbRGLo4ySTpsXuxZQh
# DATA /sMomuedOhwMgP0nCTrDYMDXj5BQDC5GUDxxZZL3QDpZzfsw4fuW3Gp0e5Ryk6EuTY9ConNkeBzpQYLM5wOMNvFCikBJ292FamxJ
# DATA xs1mrnqr7pXRIwKLKOIJJWaqYsSTl0JDvkc5NhugMtCIYN/fUAYYDwdZqIXSWJ9gHYbIYs17E4OP7GFAk6TwixGNLcpc6T04Kca/
# DATA iUkptH/lac5uzmanGc6OMPnWwP5VsP41QP0iaCK8/53H/eQRwZefQSinz1ZapStP8NBjQjzJZFLtRzQXjpP0IJtS0uMnSPfxNEzJ
# DATA Gg7qh1gpOUoR+jk4DtO9anUezqN0/3CQTOgRuUS4bP8Q49eB35k/uuPX2i1PfkFa+4fYz05D/kn1JA3nB32ywIdVKtvwSfhYkoln
# DATA 1EHixSFUBKpLbFIlrBdVk9GICnRQC4Jo+iQ8GCOdx3zPEKoj3EmqZPyDhzPquwfB/NETMZJKPJsvFxXZB1bBE/A1jzmL6l36zpr8
# DATA fTyMM3LDp/Qzv3o0iR4dkrc4mlV56+DBIIK49eFPqXfGo9Oq6l/6Ms1PCbTArx40m/NHh3MBBwdUEzRmen7Nx99DaYEDf/7Iy2hK
# DATA M/Ss+lupaAwes0Wxpqm8+rJqzTQcxstM/SxfKpQDaY/qieSp3aof0lQqo3TmCat0H5aq8QATGFUnNdPFdO3kVx5b2aRhapbJzqsV
# DATA c1BJ/ZgRKnaNZ9HwLhavf/J4paBcfDsBMTGVxAG1DLzK8HEyDwc0GzyotVq6NGoOSMYxIoCQVQkPxvBA6tHiRTaK0jUxkdJFbTDl
# DATA e5dT6hanxauPqWvDYg4apUblu8j25Wdty9Q0TyQfNF7v/ZinSOzGqVf+ZN+6iKZMfrK/YsM8kz7w6/VvF4yuTUa3wbrw+v3d+3Fu
# DATA urDcWscyXG1sDV2IUv4r1kXJv8puQF3zUGWVP4sRV1cHEep21Wyc0peD+pNCcoTVf/JYZ67+xFSIVQt+t05pk7HFP4sOGDmRm3rC
# DATA 8yPTv4/SeHh4RMNQrcElK3STel3urnGRzDObBgNOpoNUyv3fTrVJqY6g70Dt/3hrG+nS+bWgpVOVCqR8RUfkxR/bCXfqdfNI3as1
# DATA 6ZEnY78yDirjRmWuhvDqIpnT42NfRj95HeZXgMmSUAX60PB30/leUGvi1ZV2rXV8UmnV8GWfRvR6U+VU1cn+4YSQEJkEwq7IgPxK
# DATA QwJreFSqtXqjRY8eTsNHqgx+ezA+VJnqJ9Q/p1TQBmc62C1zvgynlQZlLeCKR9b87gVZo7wELVRn8d385oa8mV7iqVqnFBvlBItP
# DATA cs94ggrWRWt3BuMn8fSokh0fGathzbVDq78qAwmXi+SJzIkrvF9BPLrqKhCm84M6GXIFE6Y9POlVvTbGdJMRcVJ2Shfaatlxcbic
# DATA fP/iJIpmbMl+rVUyZb/eMsOKqbZ1lvukxtELqcuO1GVT6jJYrUtda0GdDGKtH6K5RLFAPC4wesB/pOMFyrXy3yccDrmwFsr9dNPb
# DATA vVA8l4rq3wUE/kkZehwYpHJY6pZPaogGPQZNA984ih9Fw8OfVTkGQ+U+RKes+mjlQ2h7UE2jojcM0WZYQDk5ZXFBj5EKnnxSI0iT
# DATA 6MGxKuqEbbRdcdSj/5i9bxh7l9NZduCPUo/+3TS+cQfl9L0aIQd6DZeVh1gNa/ImbbaoI8jdo/homUYGSOZXByFHQ610at0gzfsn
# DATA SlXr8mvVVOJiW+iWnvelj9YU4C9VTauemzXfvd6m1cM8IBWzsHNnsiuVhu+V4a9l55Jf5NFgWLyLqg4t93iHtkyjOc0K9xoVsnNq
# DATA lL16hVqWho08R09qgzAdPrY8i+V12uzqy1aYLdMRDotfgC+2w1F5rzc/wOy/OhjHk+FqMfmWGsLnldp0SZPSxzZA4CuUEH63jacn
# DATA dXiC7f02Guit7VPr4XOLBtkm/dugf9uAVqV2YvssNADH7IrdZQNQNw4GiZRGQynzwWwxljrZC2b7ni7LppYIVlHbk5qJm5ZtnYYB
# DATA KhYGCXOLp9CAVKBx/HCt8Pr4gBQRq7ScXKeLvs1XPdv5deq4TuWJF7vYKFWmGnH08FLoJSyf86SG2IJBe8FN2iXexIs5qxBR+5aa
# DATA wLdL9MBgbQ/ktGRT4ePCYCVwzx7nPWVzW2xAlYz9R3PdjNLqCw0Zjk7GfCwTo9UBTcp4FNU5OqCiLE5NGdkT1mT7ewFj11oaNavu
# DATA F8iwomORa5B20y5d/RB3VXkBR70lj2NO4sc7wI3SHIVGDpo3xYPosV0l5fmY7o66e4jfrUmj0PTyyAJRJuv1HdyEPOuFmG7QfHAH
# DATA IynYhme+BfgGTLfaIWyfUhyvvfpuAK2YS29uOWb1U0bOfXb0uBQ3oA4SHpWjIwJtt9imaaBAJpFp0Wa67dVJ5Yau2Q9L2Fb3pBXf
# DATA WsIF5SFcAIFK0pNJIR458K15lt/kkVK6Ql7R5eDNMMzGUbGCfzyOh8No9pNCB/o3IkQYzhZPqLs9NnGwRwzd7bkR5gf5+5oXdH27
# DATA KrubOnYp7BbOTk8Qhn6CtRFp5VE4jSenB28RxErIL1c+e+39uK/30H+QzJLPXqtM6Q+nW+zzVJdD8sPxJLOqKdjdHlUs5XEpKlUO
# DATA WpXwun6nV5jdchdWk6iLuuth0TtyjgM18clTbNjufh3o3AEAlk2+m+fS6n2WDbTgX9UNhbAGz1R2i0/SiJ1Hq0sz0Q3mUJvHk0k1
# DATA TU4uRtkKUy+iuWl1PYw2858wiJv+31QD9AIhPE6v3Aue8E+64WiInITzjFCJ+mBPoG0LZMe8GFcWQ5mWcV0cIDcFP7qTMS62Ya0n
# DATA NcpB9JhHchnAD/w7VZ99oxUjskCDYIZkuZgvF3yyoVxZMqfi3f5VLNusQbM45hYukvSxdrvrsKxYtB7ojEE/+XfTaBiHexZEa9Ow
# DATA tv94Y9DBjjQ02hh7VVSh2FsUJln1TmwschoD012pJttmeH66cf5Z6pQNzFztqizOJ03QpcVjNc+NLgXGNFjdnB/75eunkA0sNhRn
# DATA iDtWywpg2DwtD0Y6xtiyUIp+8J49l7LNMyjBZw1jV+2i2WC74DqsaJS7MT8clpHQC3v1Xt44hQlFIGE6NdUsuofdS79zcXkQWTP/
# DATA 4YGcTMmUe85Lmlk1jYbLQTSsThNuFvlKvWPdmhgn/p3Kdw5k0wd9CEfoN+EsnuYho9zPH/KiSLzmF50NOeWj+6J0w4pejCoHPAQf
# DATA c2sq+GGFfGWlzhoVGAWouWGf5qcPzWyjfNOTJ4UVQ71rCzsE6Y/3aDqZ8don9uUd3LlzcnJSO2nUkvToTlCv1++oDV7YQPRm8gg3
# DATA 1r26127SP7zsC4v3ZAMgfeeLngxk+feUn/MDfB6RC+I9U416Y9jsYePjvTeY9oR3C33gtz2/N24Ex93vB81jvz6m/3a/77d/Vnh4
# DATA FIwao4Y8jCwWV0Uz8pDR0xeySxN5msxzCZKJ2t/GN+abschw+6f4hffN5bvr1OYnc9VedD7Id/SYPQDRkNfCT80GPKtKenWv2Wx5
# DATA jV7TC1r1SaMeeH63UW3UO57fbBQrZtge9qP6aq12Gl6j2/iR32lPgsCv9lpe4NPj9e4x/X0fSbfqQTGpaDTyuY55uvCQy/+tZqtV
# DATA b0X5xapp+sbKS5Fq1z9uBv60Xg38Jl5Z7fU4Myojni9WccU3BEHdC5r+sR80Jr7ve63uj4Je92cfNBs9r+GT+QTdiV/vVJudHwXt
# DATA brF43UEvCsOVJDstqpXe2A/q02q7Tv8c42OTLjea3bHv0+VWi/45po+lnPfb/XpztC7nzY2WqrYvkqEe4ITiYxUJPlAWfsjz+wPV
# DATA WQ711PbgW+1Wu9/ABRN9okf4f4cG0KxeCQ6+FflRK+ocqhjbwbdavXan0zoUhHHwrf5o0B3gCQ4708/DdiMYHsry/sFnrz2IjpLI
# DATA ++F7NF34JBwT9qzc5+1jGQ2F1SxKYzyrh7SdbsfwVMNuS4JM+ZB+IGjSC4pB564AAXO78UZqfvO9iPp0HFYk6dLS3GE5EAZwVunU
# DATA mscnlY4EwjhhtVNul+n91vgWzVSLKZYD5TbMUw2z+oCOoRf9ROGueQFVCuTkG+B/BjF2Ej2+xPJAvhYgEcASLJKgVf1y4MZDiLa8
# DATA EaMYFahvBLOF0lZWinYRuFORvRUbY9hwk0jlyWpf/ym6+mevYfceDRLxYME7yWe8AdL7tyAu8+7eM1sga58vo/T0Ae8LSNK9bN+6
# DATA 19x8P03D09ooTaZ765+7P5nQo9azai/fX0enIHnUz6CH17AdkHLLc0vvde+z1w7sDE6jKU55i8DZB+F8jxM1quRMnPwwOq14o3Ay
# DATA gXHve49BHED/lQSEkJ/3lD2QTED7+j2q6j0rU6+D62z/0OgXs44LvXQ5mXjf9fYkF7VxmOFl+3RJXaGk5MqBlYEDD0c/hdOAaf0P
# DATA vSc48jwYU67UGy6TIh5/YpeaD+dLsZUo7WP9eCaP6x8OVV0Uyp9tKH9F8g0rmR3Fo1MtkGWqBVts1pRlhEPiq5kMT/cwed43TRGB
# DATA Cvff7n322rck8vvZa5Q0SIuiCcRga7hbnc6gG/HtsJTkODnZmKaA0UunOVtO9+Lhfl6aD5fTfpTucZqfgV6Qfq3p2iw8OlSbSPeE
# DATA Fg6JCy8Gvemz1/D1DnXneHaoj7nIGZfX8twvU2T/hx+/X5Mdlz/g4yH0HSxw3pvg4vsx0vlJxXuMhJ+gMeTR0O5I8vQ7k4h5Nz57
# DATA LeRqCGvY/Qfum3SCbzq/6E2UY1waTOLBQ+pT2Hr6STyNkuVib28ffRyZSqNjAhV5pigdKMwTflVVIVnB+oZuBcwm8HK7npIZNjTv
# DATA jWYoONoGDzCh3hSEIe8cU6bfV5wtlEa27E9jasiKFx1zs92jx/hjDewz9Pdt2Zi1p5qaE6LpOE2FfgSdkHhxurdP6c9wwxOV1X+L
# DATA 7P1YDlyEx9FPKJM1evCdcDDeU5s/+UUTAs1ZKKR2PLpQhvAV+fnxT9Qb/42MgHHGf/f4Bnqjfu7HP9GtRPWP3fFgAN2X9OX6KXNm
# DATA 8v018iqT5TDKVDbyAZF+pfeZTXKL+5pEHy1sbX1D1h5wp907BS+oeaZo/Hjnd8kwH0hxaICRzzhv9ORQZ3Uvf3xN27C94H26ONdR
# DATA VfrzDtVBBZC7CFTT1HbvGLmASvFdb+3tB96PazX+PKysu8M0FCHgDMXkfPDwahVGMl2oIoxu+TOmWs0+9OV8qDeTFzbwq3p/U217
# DATA X7/H/VCekbR4S3umtrPjTCgBiuOoxj38ifxbNG+z4FW08eRRbuB8S6abjX4ylWIe3tyE8jC1oUkFjYhEVjDAZ6+t28lnZ4t/l4zx
# DATA R8kAN4Mkn9uD/K5HYvm2zkT55I1towqC5Gy8Fn7Zlu0DlZfPQAU6Jewh1maysMlyNtSnzoCyHv2V8N3siCaDgD4ew3jPvJculqxM
# DATA 95YNdnVoDlSstyyYTW43ynZ0/QCuGg/N39RILjeQ16e5FYMxvkV/Lw/30jXfE05UU/1cycyEzCl/V2rR+9u/pVzDIGj8mu7Rn+T9
# DATA 5CRK36LK2zNVTB0hYxI3/crC04SSUHC2a5yYoPvqh57VIVCpRaOjC7ZpMHkjSIDouj1oFnOTWyKXZd/7q7/y9nTW7t7VOUGmOCFj
# DATA Aqbe7t5VRYH94hZZ1qM3/xvOgnQ3/rgvZXn9dWkoBXawcqirn7/kcAff9uWOPFmpD4yO9dwjKcYjaUPcYBKR3/bVPSX3IWmxlXIO
# DATA o4wdB7W8btE1nZH7EfqiZRQojmnHrR248BC9CHlUZkqVrBPZL1ocblSIY2//7j3GjJ+99q45FIZu8voeYN9nr0nXo/J/R77zHJC7
# DATA +yJ5F9vq9oL911Hg//W72mf0v9nbepacJAsOtXrhwvNpxvK6JMCHzSgBemj9ewg83Snemr/L53f973+wHtQZ2uG5wVQ6t8wA8wOZ
# DATA 7mC2O5h90cFsdyD7pT6Q7RW2G6tz0M/1QW0TOeOfCycAJ9bx7QdzZt2DZ4uHkDXRp7fz23lbMZ+Te77Oc78opxovIm6xA6Wcf4k4
# DATA 33uDRtpyN9SLZMiGWanoynqXtYInF8IJfyseVC8vXkmXHiSoXHnT6Wygs6Hi2Pd+sLL2xTCV8EDp4L/1DH/hcnAFzO9x0x5Qu4MP
# DATA htoLeChdnGJTsXl+LrwB2TjkE7Haojy14YKmhXwcedknv+YhquthDkJpfs754F1KcZLWvB/Moxmf8x3x2X16SB3mZ2P1KK0xrI5s
# DATA 0pNtCCz4hLvpzdBqoIRmijdgR+YdrxTj1jwCfJ6Ys01ogUD2Ec6lGRqev8YxZxgcTnezMoT30dKEe70ZLjP7kbwjpp+Wc8CGrOYB
# DATA S/GPGUOqZIQgD/WYIZCa6jYElxOmABgtU0IRy1U2hJfzsK1JwaE3h94uQm9FC3P8Oo5f57KwbSNAvCnenQfYwmbRQeA1iG2COM8w
# DATA 8Dw7jrdt7hK7+zybrq6A5Hj9g/EHFkXUlhx9jRsbg5DgWI4J6EpWUcC96f4bEhPVHXDG61FoJEnNPGeGq/wKR8V4+0etxZuINBc2
# DATA FZ83ROHiNOT9Ri21mSSa8+6jmozsdziPpaxKFMKYA77tkFH9lMmnuWCy2ai1rzGbEhmhn3WUhi+8IYFWlSl9j8mUeeiNhAf8PHMB
# DATA 3nzPPwjqb9xJFCos39NS97S23OPX1U30Ib/rjmQrL4rC6ro21SoYPZh3g4VNeUSwgZ9gIJFO6b28J1iVU62Gwntp08wvycgTH/OL
# DATA 5uSnF1IDdyQJzJ9Ubck6rZ1KfknvUDNX7lmAM8SEzBoAbGoqBo3S7ZdUKhC/GED5ATlDGp8FNOqotdX/4WOjGfd8BorG0cap4Mia
# DATA d3849PhMrIIFmXafOYb03scaimL1xETAeNol6Ncl0MugVIA4jTh4I3Zh0Nvmy8mEf1xiGZacepxq8P/DLBLmHSGxEd6fuB9TFQtV
# DATA vSaR0jaPBduMs0CwBMCCoTRGIsxr4gzTQirSTAY/zXLFeH0CAn1rlIMP7EfMl8mVxgO8NAm3xsuPmm0H6ICzA84XAecSQHLI2SHn
# DATA 7XD4OWCs/ITexp0jE868cKh6Qw6bS5yNcC6G540ZER9GC2rQ2ZFQ2xWpF0VbLBnBbyWKAjJnShQ+xDJILsVnsV1RWkFtWXxj3GD+
# DATA OU3krDs75bghITNDUgkEg31K4FsMJbtMhp2MRtj+BZo+Hgsyb5yc0M8etZC4S67rmqfABSgtKXfH8LsYZ5IRDwxc5xZ9pcSsuDhF
# DATA p7cIOZp5P4W7mhhPZ0pkF+19DsqFA8I4INI8oRErLxk8b5WnDLIhmiVTw0nG28WAdFDEI8JimR7VhtR4YxrNuJW4mHLKh1KYMak4
# DATA wogEnY5k7iQgRsfLkimhxoViFwyBCh56milkSznfDk95JN5eULShhCrRxrqMD1T8cRRFVKxhPGJqP5rdAaiB4BB7GLEPgcxqIVsw
# DATA WEeZfkFXxC8MAb1PWM7HY51CJMjIirVpERgkU9QFMYiuvzwVoz5dwJ6xSXRLIT+OsjUFFFhRMOFVQlVj6oRSOW55AlZ4GNkEXZC9
# DATA ThqtA7Fo0orGkVCKC4cxzt6JoxOcqsgkyXo/Bv/LkCqRcCFjPxQfOG9JYIKfeCgRVx1SZrEzWPdU3il4Uk+lNdXpKE6nvDiybm7L
# DATA hfqE6kbm49D6neMYKcEkw7ZOPcig53zxO5P4tdxP9cHmSFBATc/DTLAwj07eB5rck0ZXFntgKK0kv00MmTrPQ4bHmBoQ8KWWDpeL
# DATA GMNGmDJP11QxTzL7qQwo0JeSsDEhBFxXU4qNpf3rWXIi9oleQl0EYyQIW3WB3044/QX2VaK2pS9SgeYIJfDQyL5NcIkVV0Dnp1bG
# DATA loZ4YkS6Up4upNTcVH2EkajCpITU5DggjR0Z4QqDbGEY5inC7LTMJmvmEzatrIXzBTO/hGj/yZOK0dBZHEHkNz21FXT+v/Nfnv3+
# DATA 7Juz/3H2ldLI+ersz/T/L89/4539MzRt6Icv6N/frErn/Df64Wu66Wvcz+I3fz7/9dlXHn35rRHR+QMlKpf5K4R2fnH+64p3/h/p
# DATA OXoGt0E95xt60x9Zxufv6QfR1Pnj2dfnv9KZ+Qvd8nsR6oHYjtPSeQFmMxiUcXyJBpw+/VkUSLOPooTSSeOBhmA1751H84n45wmP
# DATA iJGMDdk4ntNoMbGiEXpwxCriPMpjBvlcKJlMlH+il2qa362iOlhOVOmpnuKkdYrzGz2C3LawzrqWuTl5ndx0zK2AdPnl8gMT4Zs2
# DATA d78v39mjX7PCDvs15dYTtbkVztQJ7OzYbNcvsYO194jRJxqnkocYGfyi9hCQyaKoAEzH5E+4HpluP1tgplraraylOZGEOZQSL1b0
# DATA dS42v80BzTU961nJ7FxcDKez45DATSABLbhzRQDwigQ3b83534jv38n1X9bz347jF/NcrYdcg+f56103IcZj1QBL8RRfvaa8q0Ie
# DATA 9LrpXK0kqsajOkvxUiV8E0nVZKpuKp6iwPbS8eliPOVU5IAJV9CuEjyqyfKFSBqIJywvs8RKLVjSF6jthYrPyjG5UXicwCsorRmd
# DATA Y7xAxE3YndKDGjGoc3WHOV4QxSLEfgAjTsLZwg6LDZK509hxGjtOY+cmNXZ29So7TXN2Rcm3DPmvgvivA/A7tR2ntuPUdpzajlPb
# DATA cWo7Tm3Hqe04tR2ntuPUdpzajlPbcWo7Tm3Hqe04tR2ntuPUdpzajlPbcWo7Tm3Hqe04tR2ntuPUdpzazvOkthO0wquq7XRGrdHg
# DATA BVLbWV173klzh2tX1R52ZXr8rna7wJDWapZqvdnuFnVzoqg7UsJGONxI2Rtwoo0204AMONVAkmGqDL/ZLor4NKjC10gjdZpeM6h7
# DATA ULfxW72J3617Qbuk2tP2W61uf1Upp9nwmn7vR36vOW52j4OgNfU7vlf/kV9vjJud44ZfzMIgGDb7/TWFaHXreSH8oGcK0SgmEPSC
# DATA YWtVsYcq1mt2grGqRUs9xzywop7TvoJ6DluspZ5Dxl9Qz2k1u+FV1HNaw2jk5+o57aDtd4ZGPWfQ7Y+GvVw9p91u+d2bV89RNl5l
# DATA MzZ+oSEKOtrdFm5aF6hqsB+p9I5PKl1GUoU1ptZgfLiz0k75bSrAbYe2BGKou3C04HrkduwUV+V21ESza8Aq2viQd3KMw2FyclD3
# DATA EN2oe7olCwI93K9XX6HD7gaad2T9pFDrpZsKa2XizktiOIcb9gOseiulkrQuUivrtltSVkONcm26o+SW0TT5uziUqsaMzSo+hda+
# DATA ACMWKs9uTFUYPXkBCnEqO05lx6nsOJUdp7LjVHacyo5T2XEqO05lx6nsOJWdV0tlJx4JfsO6Byz+sf1NbOeu8pjKcclvFbbF/cMn
# DATA lkzPY6k3VMZdTganjkwyr9MTkN/57LXXV9+hjPpQOxT1ktUb81vUAQ26i3HuoRIJ+hDHuKTnM5SfnPLpHP3WcpZq3t+oM/DWoTQ+
# DATA eIa2JoMyWajqG+iH727z+NdUFQYzm6Ly4lRt8WiRl5lGx89ee986eWeKQcOlKoFMdEvnfNwRdHcEfecj6MUDYe4sujuLvnpqcCPf
# DATA 5vNwRr1k44XeYpPTcOSPCWhhzFnOlqKIb+NhFGYF6RY+EQ1mSygXsafJaDiTc8KaSYW30pVOy+56Bp2LwPyM8OVMzqcoQelVCKHO
# DATA hY+vz7SLyN+aw6Bql9Uqf73CrjBB/qTY4BVxuP4x5zM3V3i7Leg/I07HZC/OrKrezPJuADFTo8vnIse7dYcZPu2nVhjagShxuBMD
# DATA mtzH5K6bCN3VkMppfU993ny3HK9nljv+tPlOHnMVzewg2nyfjNtcfv60hVReDppqOnfBoTabO1zMFi73giUgfm7Tuua/IFrPQ52e
# DATA B8gnXeflOiuRbXJY34wCgqrZ8tIl18a//sN/MeUoZ9yq/zlTlGLMmYTznH9VLSXynrR0CYoEYLSEqRhmYIJnLmqwlcZkhSzKFM7n
# DATA ZJPMr0sDM3ofTWJnCzn+Dz7WBfiPNA8tc1Xz4ocmmT0h41aHxVXMy+6Z+cln3TXyg9UmcIbLqiimZvTRS7rAsWC2FLrXEgIos7Ze
# DATA qolyQ71sA/3df9/cQNropXneQzOQIWe6gT45SaiPpjSwefqUX6YgCI1JyxkikeSS5jXvPfLyADnT5FgIKagMTDgAYoOjiIdVNJDs
# DATA H1btFGl2C9VaT98qpgS31i5mWLhss/zn/7a5WdQQI60idKCDJKXJiOk5MzURlss8zekzpyvzKssnbx6iYw0FOgiD74jG8ORENVER
# DATA RzI1O8Pigh+0LscLgOinbyW7RLfWUPm4fOkR7jebW0qP8dJUn4bp1OPdXfkQd4JrIo4zPAYXNrXMETUMr19grIvE3c+GQqURMXss
# DATA eKajGURwpAXUbKAfsXJHvBBODuyOtX9m1Ymnb5+8GLfWOk/jgf7vf97dA70FJxul4hIsHvAp42rKV/pQIW3uUuGE2ctDb7ok/zMJ
# DATA U+yTm4M+GRXt/UjAo3IwBJGgYSDdBi3+9C1RyO6L0FX+665d5UEyWnh9mH2I1smHNfj4PlXRFFw24IwZkOfB5IAZocPhT0Psz1EW
# DATA n6GxUsbj8TSe4LwBagosFYTUP1/GwlYDFkQmVpEG1IzQ19BVCsW4UgMVQaBENG0QaK5Idd/7MNGxR80pxLMPFRNMUlFlhINOeBDX
# DATA DauIf55GO+jVIHdx4twulHaFUJqLnL0ikbPL6nU/F+yOhf2X22W7Zc5NjnSBrZqEKI84qLVRufs5ZYF8gUjTLuKGtvc93oSK92ov
# DATA uXYt77U0opsUvVdLrm4z7NgSfMEkqOb5hhKbg0kViR0JG+RJYgIXeZBJqfapgPAUotyG5i9v6Iq3zES+FLSAlAx2RkgRsjIX9hqr
# DATA UfzcbJM5n+aVuMA/RKRrdgTRQBEYF94eQwVuMQtq4RvFmXVg6EQBq3NSUZtJ1OOYCSHWhbQW5j1A3x424oJv87hgD7KZTSqLt6uC
# DATA E3WWd3jhLtS1hRquvUrg0U7CwUcHH3eGj7atuXVYtw77lKhxI0i9mXXYD0T302aKzhUPn41SxW2ohPPeH5gXHxssLHOqn3J5bXXr
# DATA ynphvpCUL49tWlu0lzfs1ZpN95cC7aWlhE1PFcK/hZj2pifKYcpymHXTc+XoWTkquHHltNAKvMkKOYU5DeMh24MsNH33DU1fqZpF
# DATA 3Qv9ctlzKlri6pypVjovL4LjkLnW37MRlad172lQtzGVhMz0q3dQEedNBdPTQgd6cSXEsdC0YCXUOUb6TCHVZGK/JZprfyIzTobg
# DATA kZ5JGRFJ6j9mtWrJUIFSo2fw3Nt6IMHYYrtnTxGE8ATAQHb11KdA4jL2yLrjUELLvK+ccgLibizQqCfuJKsNl88b1weNc1vL9xZC
# DATA x1OPUdTSpRa+WAP85UHJljggUyEl04I24H9RIn7fnP2Z/v3T2deQ4fvawzeW5fsGWn9/PvsKonyr6oD//ewvrPj3O3X312d/8Fgo
# DATA 8Ldnfzz/P89+f/bl+S/o2T+qRP+gJAT/cP5LXKPfvjn/wqMvUCQUIUAoEyIP8hwEC1k38C9ODPBFQP2FsXsUnRB24En0PAR1rRIB
# DATA wKg+HYE+og/KLi0DQgMfVmXvK1ndpM+aB2p47utBS4/Zyzm/Bl2I0yOQMZD4SbRYzrdKAN4H1YU3XGbY7EL92QkAFvC+HiVuW/9v
# DATA tVluTv2PERYrrOS3FuytrGd+JzqN5nFEaEPf/4664IFlCBLaSXrNMoDMHsaS0MsF+391Rou6mFMC3LUJr18KkMYaLIJTn5/FIww6
# DATA LAbPIs7YLpcmj8ChE/HZZYHyAKywQhrcBgtsYVgy9b/8mKnNJ3rviTY0CakSEmeNG0zj4qPZiizg7ma5GeusdLxnJQ64e2GcSKBD
# DATA CNeHELQ04JWAwasRBLw1UHADmGAnSHBpRHC7gEBMtFwdBgY8N73qJiQBrVKr5a8NWdTiYhy+eHjqHaXhcBkq0b8sX30AjWFxjY2l
# DATA BouLEqey6RNL88ccesJaG9MiZvNoAM9voNhO4oDGrzMzNxU4k310VIEjyJexAVaTURXGyeMs2VDNA4stjs+GghwQo2MFPJUHpa2G
# DATA 4s9TupTxWqpqbQXfZJGQM8s3muqreR9GEJCTC7Jp78ESMCRNlkdjbzmjZlrIGXZ+ceZkBJ2MoJMRvEEZwZ3d0E6TpMsC6ludI1xl
# DATA inCdMwSnKuhUBZ2qoFMVdKqCTlXQqQo6VUGnKuhUBZ2qoFMVdKqCTlXQqQo6VUGnKuhUBZ2qoFMVdKqCTlXQqQo6VUGnKuhUBZ2q
# DATA oFMVfG5UBaNONBz5V1QV9LtB1AxfIFXB8gr0TpqCRfG8XtMSz+vUjXhep1ivw0HUHI7WqO+1A1t9r5mr77V7G+s2b5ipX+96gd/x
# DATA fL/pdTter1X1W4HnN31qL7oadLxutyTL12n3uv3uOlm+QpZ5H+ZqfumFluSh3zH5bRUFJutRe9BZ83wQBPnzjXoumdjd7fmGvFLV
# DATA VyvI62u355stK/8Nq753fH+ra0k+Nhudy77fb9vt7ef5b+yYf9tepG358eZuj7c7dvFtsccdq18eUcVv9y77/mLt1Xd4/WVEIqWT
# DATA aJFIGcsskchBJxx2/KJIpHnEiEQG9Ua/1SuIRAb9ZqfdykUiB/VhfTgyIpHNQbvbbeYikSN/2O6OblwkcobxvJo9PM3XOeQI5XF0
# DATA DesOgRXq0JiL8YN5rUaEBegjL6PZDKb1a/awqAq3k6mBu6iI761U7Ds1ytlNsbKQUb3ooXQRpQX1PapKHu9aa7W2pWro2dWibvP0
# DATA rpZi3ehZK/bJFwKtJUHHLTsU1H4EKUc1ox+m0QFILzerNJp6qJSKuwX6lRu5srW9OJhimkzw4IqZCHwKdqkpTsGpQDoVSKcC6VQg
# DATA nQqkU4F0KpBOBdKpQDoVSKcC6VQgXzEVyFURx2l4dBdQj0Z1nDGjIt+Rr/okCypBSS5+YDMKoFe9Tk+TLbyLDZF7/v7rn732v/+h
# DATA xoqH99fyDPAze5J+OJfDBngjJbNv0gmQzv/6UtJ5Cz2ejy9Nw9lyFDJPv5zqkvOI1J3ncvQNh6pCkVyIHtGNfPiT4EBGrq2gkFg4
# DATA o+NO37vT9xecvl9zhMudxXdn8Z/mLP5GPs4bPaMvjIgJH0TOj3uLW/mu4ed89vQxt8HVKd4ONKomCyM+IKtQ5950uq9UEnUPnXEA
# DATA JCf000mYYc1cMIyWnVaRSXIaz2Tdq65YJ3kVSPFNYr8N/7pZT9E4ZdtULptvKxGTdfuayX3QWpf5wMp6t5Dxeq21OevG39tZ1xeV
# DATA He0No6M0oqn6BSWw0jIlsK+ZErTXVn/Drn0/2FL5Gxk6dS+BRcsA8aKyc1oel/UQ6c5UerM+4l6AfZg3LdZ3GXpVjCPr/dO8k9s3
# DATA MMm+0OdLc0fZQoYSeVLkGY1J5Gnwzf1TkXIsjEuad4D5K3RqNI4QCFQAEfO9ucCGYYy5Hz8GDmGm1DgJT8XxSHOy7880scbRMiSP
# DATA s4gipgZXxBaf0wBH8AtH6xUpyJoc7UDg+fIdWC95RYesHbK+AFmXQJND1Q5VF1D1Zm2l54n5qtgLQlNfhvzqh9DfM2xHWMXOuY6Y
# DATA TwYh8YrhbxLp4mgaZ3OmoPE+MeoqDN6ZNydCZO4kYmXWiqf3bMArRXMs46f0COynjKiLCo4rZFfmPnL978aK+micpPHPEkN5oxj8
# DATA Qy8LR9DXiVICRUzBZFolmyc5QzpTFDFplJpFRGF2yp53nEwjkPLwbIJwX0V0MoSKB/eStybHGgNC8GCVUW1hFUGxgWOrwoYpQwHb
# DATA DCOd9/dBzFMcALF1QrH2QA8yHxANJlrOQgY2ZFc17814lsCG6Bkts6uBwCx6tGAgyUsqqCA1jiYZwlZqhFUQSExgyi+zhELXgYm1
# DATA ZftrWxhhkhzpEn6ME83SbmJWhTlbjAVZsH/EOVmR0V0QCq/JqWLL5xE/eyiWlvsNvSlS6F8z5n8dgaqdC6EZSVn0lOXCPD4LBrlt
# DATA VO8i21aoj4TOS3pFdKoos+Cp51MewqSMwgom9LP9vD04AJiD03BhCMNyf0R1QQZLZZQJp+JToirDLtcJ9pewKeMITWob9GmG2Djn
# DATA 5hElsCBwGA+hBlvz3k64S8L9GWYykMApwDjC4JdauVlRQGJkdSHvq8lLP1SNvbQY9M16itEkNVfESZzKBU2yryZnxef5x+LUSy9O
# DATA FaZVdZ4CqfEsH8tYsUAsNxe1VzT7T/U+3yhPTMJTJR1ehCoZjYTX+86AXSjL9QzjqYw/1/sGbFO896H2HSjTPJoN4sn1voX3cL+j
# DATA e5BeQrNH0Ot9X0sELEaR2TNEHY+x5Ix6W/Fdd5aTG9OgffnmV06J1k2tdqcMdhOpl34idVnp2eeLQtjs6b0JDdNyZV+7gukapuOL
# DATA 9UsnBQUF4QDmMGSRV3iLvO7zxaP8IlKI7ii34BU2lmsQntOtSr2YyUZtZXKcT3sr3hEYmvM5DWZhXogJMLZamXnogKbANn+ssLZi
# DATA 0pQtSrPSPJpQiiRo/C0EugWrJfRyHF1MJA2bnIZzLeSwUxusadGP0ogj6gU27CzKMq1V+ApBt1zhqh8+jNKCvNU/nX0F1anzL87+
# DATA rDSofs8yV1+e/x8sV/U/vfO/g8zU2W9Xxa3+EWpVLEgFHasvzv+zd/a781+f/eXsq/NfUaJfV7yzf6Fb/kTff4Hv3tk3JjWoZm0W
# DATA vPoFdK3ov07T6kVQsiUbxvMINpCBMQV2yHLP4iIIbcXsCYYITYCuXA1OmJNJSGPGQQsel0ZKmGcolxKMcbK/VjTyaOTIONK1VcLq
# DATA TWygRT+JMFg4ASsbgMogcNvqVeUWuTntKlBCD0vvXStZxSZmbnybDe5mxKrI683Vpl9YKTYJJ8PwlPcRkn08jJxg1UXtdu06VW+i
# DATA G3ALzKMUZ0WZsR7H8UYssC2nLz3C7uAyUasg1hY8vd4PsvyjNBrGEaLR0CigMTVKEe3Kl1PUuBjPCA4tpYa96TKT8Uxg2Kmoeg/i
# DATA ebSiYrWLpW7GM6Wu96zUq3YphNOtcijgyihAy1Rdwfm/EpGnW3L81+73d3L7u3r923L6YozF0hsn/6w6y02oTxWL6I2jyRzohIAH
# DATA JJhN5vICp+PTxXiKFVkp+oG4WhC944TLgj9AWhrVIqujNGBCzeg9AvjhMfnJTFdHKtRmvPUAa7LpkrkUKf/T2OgCbdeeUrsjEGGK
# DATA sEQd8ZkuccSc+w3OXEIcFiBgeSL2BZlAiCr6/7AAL3gfoN5EoaSA+CVMoACpKfoHeyqA8/Qa+XKRgB5qwEpdTmDKCUw5gambE5i6
# DATA yI/sNJfZHereImq/Cmi/HszulKSckpRTknJKUk5JyilJOSUppyTllKSckpRTknJKUk5JyilJOSUppyTllKSckpRTknJKUk5JyilJ
# DATA OSUppyTllKSckpRTknJKUs+NklS70WwHnSsqSY1Go9Zw8AIpSRVXnnfSkbIrJWh7jU7382qz6ne7nt9qVoN6QH99z6d/mj2PvhZr
# DATA aBB1+43Wqh5Ur+MFUH1qeH69O636Af3TVF9LQlBUyfVBf50QlN+ThKn8MTluLX3UsKSXGq221fRKB0lEiYrCVVEzjFrRSkabHd8L
# DATA ulTsluc3gmmjW/WbLfVtJZ9Rvz9am8/Gqn3VW16z1Rq36/4HfjPwml1/3NJ8cZYGVqsZROuSXLXYdpNy2vB/1GtO617QqtI/fnca
# DATA 0GuoWbr4XA269GX1h9JLu912IxhseellpI6kh2ipI+lsltRRv97xg2FR6mjE/7OljuhrOKoXpI5G/nDU93Opo06fqio0UkfDcNDq
# DATA tXKpo26zVfdbNy51xDtMqgw9bC0hldni7NOHJ/Tkv9TN7cmArWkkM4NtIj/sufI376A+VAjCtU0QTpbeVgWKrLRXA/LsYWXbHD0U
# DATA PdxVnEgjjaCcgHcJf73lse3Oe6MIkdWCdizQEwi9uTylxu2gVTuqaYv1s7k4TknIKQk5JSGnJOSUhJySkFMSckpCTknIKQk5JSGn
# DATA JPTKKwmNlI4QH72iAldO7o6+I5fGp0NZPYTYD4GbSmZ+ykJGlHz11Fw9jWhEVpe1+tC7SJcVhEavUw0dsT7Qp5RDuXhSFCJSvz+g
# DATA 5PnnbO3P781AigSwQO/j+07X3vdJsggncr6P7/ogXIxrHDfYG71+8nr2+qm62dYZyk+yuKPS7qh08ai0da7JHZh2B6Y3U/k9Bwep
# DATA cSZ1lJt5eOqF+L1Ab75g5hOxZ7SAoQiH3VTwM2jzJpPkZPtZ32n8iI8fz9MkGenzx+AZNx2V/C+2oizTKHsKbnPyiOkpirKgKkH5
# DATA 9HHL+162nGNQjYaqR8eZUT4iZKOEjVJyeLBO0OlN4gUWcRKaPGTMhC1CJoN0Oe0fghsmnvF57Mwcqh4h2HvM53c/RQi3wGCSMqe7
# DATA MGhngyThJwbLOWi25VzzNgbtt4Ah0lPZR+exi8qLNgLJOlgAkSS36iyKhpkezqS82SIVuEztOE4mQz7ripxTYWkOzHTgaJURfjui
# DATA LE9OmSjcVJtpO2HWYZp0nErXrOhcBkzkJskCRadL/eRk4oWTLOGDwVspwt8l8+auI8e26a1RajUeEzb3GW1ydemb40yfoj+BLWJ4
# DATA ZnKfCc73Yhyvecyono/kA2xIiUCPHk/4ZC7Oxmc17y1ma2bb9bRADcyBMo9UUdpwiI1AnJY5hqhY/cPFRaTuXHOc5xNyJIZXENtR
# DATA cf7dw1EavIy6Tjjl15Gj49ZRlPCD5UIaF9tq5uo0sPDEm/PeuDKJlQoXzOJnoKlncZzMMJo/lPQkvsIpEjSc2FUSm/PcYTq9Gq/5
# DATA m0JEjaqjzn9pYnN0wutmNv8YlY/GGyE4LaPTDRCa59qWQniEpmAg6uV8BDfAaW6YGRnUzFTfwzALn3cDFOf3edg3WEmxSdweE/jL
# DATA c5A7T8TNKNyMojijKJuUm1a4acXO04eN04+bm1Y8QFXkcjiSHT2leO65AW9DolQCaXSZI1/e3tFFspj6ATNgmQu5Okf9KoKk9c2y
# DATA nnloj275vv7i7X37oszaD5oMFy7mKp7ddXlutqws93ZVUOV4IyuUTBY75FLdnku8qu8FSLWSNbsyG0WF1C1Zk6An/VyISu6QSf2g
# DATA yaW5kOPaWueijAbbMrpRCFXmr/BWVk97cdVQpavFWZHsyHCWvktjC/UO78jMxSteu/ttz9itNyVInXmNprrnBPFpmuXTRDo6SjFQ
# DATA 8lNaMgvTb9HN4ht5OOKviodNZqZG5DRmttp4YIY6vDF6JGsmesqAZTBM6pFWicqM6bmssUwT2GaiVSZPyyoEJv35tERyp04fRJoF
# DATA bQeV05cHezv1HYe9t0fzHdB+KYH2ZVV2njERKu8AzjfIrgJQW4SGSQdDHcE2fKFShM0qNM+UPvWFoBXk/16zplGJ6PW6FY1WqHLX
# DATA 6hntQF5r7aPOKWzxLQJxZRKOKkZBh1HWMhsrgFWyU+wUl5ZVu8XfGDfuvZvGWLfBLkWOItIlaNTHj4BhOPov57lY7TAuwh2aQGIW
# DATA GK1bdlGsmkJkKvyk6iADb+FSkKcIYGhaakVUDWox2bXz/QBrVsg54btSzoV21yyqUO54/cL0CeEY1csySoMUx8mwPdtaLWL6VF56
# DATA wlnELRlGt98xt3ysbZaw+i/n9wFWgtQCnZ4+R0Vy1LC4sMdLJhOz6kd5VOKTWIHAItjmjNLL1tXrK8PdaSkHEXAbQIfH0g76r2df
# DATA nf3x7Jvzn599DdGfs9+f/5pFfaAe9HPW8PmCfoO60G9WxYNWHj778/mvITf087O/nH9x9uXZ7+jHX7EG0R8qHn366uwPVXriayTt
# DATA 8T3f0D30DpEW2igmRKnjLV/SG+hGJyj0/CPqH4K/jNeJeTRRamGnFVkQxCUZaNXu1DQ6gv6ypnOWhX9lr8a5p0zaXFCZptF4q4bQ
# DATA W+NQWA0synCnI2ShazUk3LaS0Lp2uTk1Id4QME7m5sZP1YX1mkKjOB+m340XJhJ8zWpCImrMeEFiRZaiz6uuI7RLi127mtB9T4TX
# DATA IQReXSz7kWl5ieDH2EM79WQneM37ICELmBkhRGrEY/C9g9IDawTM4QFYFqrNLiE+T2TTR4rw4ZT1GCVYx+BLxBpBElsWD9pukptB
# DATA zJp+9qykg7YXwYkGOU9/GU+vdYKu6OBfjdDZbTn3G/HtO7n2y3n2m3fsYparNZBvdL293nITQkF5yUCiRQlkq3leIOKGzZp685/O
# DATA 79KUnQ85sZyIbkAowMT8O+ubYAmM1VbUllB+yzScUekyU24prUleZIamcxrCZoudZIOArxY4yI96oJRGKY12udOPZblfL2whGSaT
# DATA YxEjowCURlJVRhL5VASVK5anTyDzk4xEuhgvIkP0HixQ7JgjHvHIo171UNRQTmigwJ5B9EHeYJCi7nRA1KkHOfUgpx50g+pBu/mU
# DATA HUXNL8a8twzer4Ldnxa6O+0gpx3ktIOcdpDTDnLaQU47yGkHOe0gpx3ktIOcdpDTDnLaQU47yGkHOe0gpx3ktIOcdpDTDnLaQU47
# DATA yGkHOe0gpx3ktIOcdtBzox0U1Uf1UXBF7SC/2xi06i+QdtDquvNO+kFHpsi8i7CoNTNsRcNRfZPWzL03BnEK/C/CPoEURAn7dJik
# DATA gekNfF8pDBVub9ebF9xu6fxQ2h7d49FvVb9Hf+v0b6/1fbo+8Xt1utb2Ar9J19rVTq8aNINxs/dBAMGiTnfcaU79RqvabI3b63LS
# DATA DDZlXAkY3TkqGFAz8JEZesO06nv1Y5Ho2VKN0ajfa6+XSKqvmCfluRXUx+1m/QOUutlrHTfr02a9WW3W6VNZgqgXdvrtdUkHl1cD
# DATA EpvXakDSfSw1ICrGoNMoqgH5nUa32bPVgIJ6s9saFtSAgm6r0Q5zNaD+aNgcDo0aUKvR6XejXA1oNBqMuoObVgNSoGR94EOXtYS1
# DATA lCfCxrXqdhTi0c1wO/m9ZeEfM1FaNynSYTTMdSvNWpP1fwLW/1ldj2oXM6XBjTVMC3bhglCNh2n1CFNj6FnUh9FRxVp7tz97QW/+
# DATA qPKtRr3Vafc57Ldf2ZxS75JJ6Sxn82hwWVUijXkRPVyBVNaK3ObFcbUULjHhakY/TKODYZg+3Kw9lNdwxc76ZsxRgr1iQ4ydnJKQ
# DATA UxJySkJOScgpCTklIack5JSEnJKQUxJySkJOSeiVVRJSSj+fWMe68vPcxXNcZRke0Q2SU95UR1pdCDsC0I2gzjOY1ljM561kygTo
# DATA K4e8+XgblpKErSrEQZVkpo6vaULa4kEx6aMykdMnLdwZZ3fGuXDUxh11dkedr3jUeSP54M0cgX43Zq4LPkvLIcjy6Vl9FPp5o9u4
# DATA DT5u5VxgOmSvijIcpdwbTC+iaDbPmgErv2JImrtrublbNkmz79eLNM2tLVTX7PxA6aJGL77whmBZw6Is9+QE1/qhNxIeTG0K6TYv
# DATA 93xMY5+SF2I7eeNOokgC1zzR5uoi3+Ld8RZp9JC5Ii98rMUvsmHAFICG6ZOLz96R0uxAVP2Otk+YrAeTfXFZqj+IwmwJ0mgcrB2E
# DATA aU5Q/WAhlHw0kiTJQm6QY82g9QmPQPaMeNQJ+aya90N2bpPomIwGAyAG1alKm7uxEqdJUkM8lCYEJ2vex7wAINBIHmC+RUXsR+7k
# DATA FA1NDREvCvTVENMqHNuXc6ReusQZbxy5DnHAHhyOxp+DP5AQG9ksN35Gs7NlNo+E/5AZs8PZcgRHnGIuJQlCF2kYj0a4suwzn3oM
# DATA P02JsezOOqynSAioCIudCa5flnO+jt7awVcLvjq8+krg1ctyWz9jyh5e184XYLdzW98nb8SgkQEk49gsp6JgHYVsC8f1bZP9vBB8
# DATA FzdBa71q19dObb2W0+mq9Nb5or+GY4IoFPaJoCzKNpeTWjP8OSVII4KavBREr6t5bwpvEM2ShKwmCmeAKJ+CREjoXjI4N5YZFQVH
# DATA NjfAKEJdsSZ+JgyXEOYhUPeQ3qAVQy5nOD/QRCyG1cmEw18txpNCzTgw5MBQaUx10TwXzSuOnRtR1DMmNGQ9YAgXJ5OJ8OyXBbtV
# DATA PwmznMKv5r0rOt2MktbR8xW4/OZpMoiGUOMWKrok/XwZSSznafS578dG1Nmo8S7Ig2pNwGm8EKlp8aQec7lwDpbcyY/C5RF5zY/J
# DATA DWu1wAonILBElnuUvAMGjHA0QlCMQyV5yNP46fdm8PcL0a9dKrWIaNqPhiBBG0b9lDyyqCKzC2USQOxQ2iplLd4/p2cUOeCQTAFx
# DATA UOYUVNAg0+gCzHGI16QSLFXk04QBhpOoH6Y1733gJ2STjJQqN1RCYMMQAwwkEfoTIV4bMzHeOiJD/phZrIUSks2gev05NXw8As/b
# DATA NMLaXzzYKkY+ZlZrNp7ZAhEcjiKbIn8KUY5kNPKOyGXpIso+SW+ypEodhGBsZDuGvHp4Ep5KYErnU7VhpsM6XH3sBygZlXOql0wY
# DATA uBFfYhbuQ0VrCCrMlE8WKMM15lwQ1ljAflhvxOtTBqKNUWdVavY04ltAE8764DlRNQinTM8iGJNQ4WMokzD9Uzyhnys6DsUFyMV2
# DATA BmGanjJz432qs5DjdiohUZgX8Tit43McMiVfXkkfRjGXSuLEiv0SIbmjJBla4XZ5a0IdjbzhSPpasQmvJvaNvnzKrI80xnz30mLf
# DATA yNt1i30LLo+lgyv+wngG4fhoeAOi329C817RhaqtIzeg8f1piYX0Rt7E4t7vo2vIGEN+TbblZKKYc71v41NAnxqVRKwQzcM49R4i
# DATA Whyulu4mFcVfjqmOJS6ThOnwCLF1W17m/1UyMt+wqAvUYb7yzr4+++fzL85/vaon80903+/PfiuSL3wXK79AFeabsz/Rxy9ZS+br
# DATA imf0Zb4+++PZl5Cr+Ro/VfVTX3v09UudFN1GL/zF+S+VuAzl4/zvPNaY+S20aaBC40RlXgCZxpnW7FqJxc2jBBLQynMvhGD6LT1f
# DATA k7jHEW/bhpNTomHM3cv0wrlyl3F8lD3tCpez4VaVmft8S/5mpzFTmM2ZkeG2VWZW2+XmNGa4gOau74FInOp6MirfNwT3sxH0wn7f
# DATA RRqeXqe0DPWBjDB2KgTmNNMAGuOZGBrCictsb6prV5Uxg9AwJhjPJ/YE6hB8xVMguY8feWwX3se8PUDCtkfYH7luU7loH4KjXTN9
# DATA o81m0YI5zbH3g3x4tqIhs83yNuOUlT70rPRjtmXfqcc4l/5ULl3LyVzJk78aMdnb8+I34MR38uE7uvCb9uBii+Vi59smn2GPuQlJ
# DATA mXJBc2UZwzmR55xqMwqVxAzCb0w3gEjXjJo0k9VaFMPoZ4hbhfTEcZyyXAwaS8vKUMnDDBdxZNwoCmM1VBzrJURkToG2OLYrKR7J
# DATA NjNME+hjfyIRt6M04vMAUu16q5uKrZP3BxUCf79Qj+QQ/p+rJLUwQ1FmJEqdWIwTi3FiMTcoFnOBz9hNEv5CZHur8PxKOtVPBc6d
# DATA PozTh3H6ME4fxunDOH0Ypw/j9GGcPozTh3H6ME4fxunDOH0Ypw/j9GGcPozTh3H6ME4fxunDOH0Ypw/j9GGcPozTh3H6ME4f5rnR
# DATA h2l3mv1m/Yr6MKPRKBiOXiB9mPKa807qMHa1NOqe3+qMG53GcdBrfp++F2uk3+l0msPV6mwFnt+tU4V2joNm+/v0vfgc2Wa3r3RZ
# DATA uC2lraThTkWHJSjwSjR7xTZuNksZ6Ue9TjnBIGhcNcFhvRd02isJdoPrzWGj6V9vDptiOteXQ7tRqC2voQ6tRrlkghta2WqUa8mh
# DATA 3SjXkkO7Ua4lh3ajNCTx6+spl0zw4p5yLTm0G+Vacmg3yrXksNAoreb19pRLJnhxT7mWHBYa5TpyWGiU68hhK7D6cq/Yyn6jlKK6
# DATA kKraLzv/dtQoSXG1e82wuVYsbZ3oWKvVsETHJP3USIJZIEWnuqKfFrSeLoFWt2cl0OpdPoFCEXrtpyzCbglcRs9MMJrWMxO4Z+mZ
# DATA hc12sxEV9cxG/D9bz4y+9qJRQc8s6g7D/jDXM+v02+1W2+iZDdsDP+zmembdQTMMblzPTEU91IYGMxOSYDxhSQ5QWNELvUht5mdd
# DATA Xqlcs+hfTLmsY/a9iEBsHFYkJ6W9KGuSswORvMhTTF2t+16cDTN9Wb9LTt9Ok+OjaLelotYui9NWquVVZztmom2kGHYOZCK/snro
# DATA N6xFYnWvHxSjMNpceY/lOBwmJ7wQgxW3uqdtzqrbHgcseFZsZnMb9tPpSayq7fpmDTS7Ti+IaFi1VbJJniwHTgjNCaE5ITQnhOaE
# DATA 0JwQmhNCc0JoTgjNCaE5ITQnhPZqC6E9VtYdU8PdVVJm+EyFrnCR1EUc3UNFyO3CunmXBjaymT2YVny3fhi/wU8cxq+/vv8YF/m2
# DATA w3i0dxLPCF0RDjudL5LvAsR/DFGM6Y84nf3HugfN77LQGguB7DWDXrPX7gS99h3O0v53+I/KQv8uMOAPafbeCGTg9fcPh8ljeUf5
# DATA FXv9/cMnTJu51/9x/Sf37tK79g+F8g0Xvs1Jv+4fPokIrCsuOCsvov/GCe6pfOzT3Yp9dL4kr6eGvSeSPRjHXfXzT5N4tsejFdUg
# DATA 9OHQGV5XP8oC7d5eWOlTc4Sv9yuEHnMkr0o7ie9uRLOTGA0ziW2DvCvdg9qN3iRlo5kjXssYX2YEOECOfj/HVoLZcG8S7x9KHRV/
# DATA 51VpmrirofieX98v3gAXrPLzFu6tyelpMrYnWrLOHP10zCqOWWWVWcUcBnbsKo5d5ZLsKhtJsW+AdeVj0HFpBpBJwnwfzNlliFee
# DATA LZHXbajTMRSgqxIJ8pIRF+YCWTr1UD4iqe8FNtkVRTrfEqRr23J0/hYxOoYvMH18wPwDTVESo1P35GJ0+qEVjbi2JPVIINJmLTn2
# DATA Se8gun7Rnb6wARMCvehGZtj95CSa0CB6wb1BXd07Iwhcund36To2b/RybtEXVrXur7VGg/ijjNBDNDRUe4Zeh0CWocUR+F6m2mEl
# DATA ud1oe5jExsuSZQot35HIqYB/W1AjOBxyfTqJWhBInCkaHyriqacO3RuyGHrnClvMuHHP5v+hMjWoYSa6URiR2bVpbdRVLTDZSW3u
# DATA ZWAMyX2JA50OdK6CzhxdONTpUGd2IZ58Zlx/D1hqiDPJIW5IjsL8Deg0gmTTeJAmFgXekhGq4r8LqXfNBlC3WOW+M04x71HKGWqR
# DATA EqaSGyTTaZQOYu0DGbmmEVZasHFhZ+4/Ltn83gOJVvVPETOLsMsEbtQIKIn2LzlT7KVYw7+lzrutQlQVnoUl8icFThXm0D/mAMhc
# DATA 4YPPkE6LOB2VP1luEMJBnfm12NPEfKETpD4Xkad1hxko7adWgB2CpugL0JqS++JtOFCD87cZwG26a5BAcYO6yzHf/Fb+dfMzbES4
# DATA +yN82IIuxTFrhCchVBuSwElsgXeFFsaeD+nQ6mhnLulAg5LR7uCItazuqLq066IkB8S7YUw/l2AwW1O65NuDf/3i/2qbUpSzrWpW
# DATA QTFFVUkGki5OBYwRvmPPBE0ejSTZCdG0rwrcNeT5ond/OAQ1Hj0tWkADdDayfp4osn4ytFfwIMM/8Y6siKIVk4FN6S01781wlqsC
# DATA zoYyKZWf3oUiDF7SqJOTNSpB+tjJleq1ZD1XqN7m5uot2KLUMvCyYHgqyCKc6Hq+z3oy5CTmFak1PbHmWguxCWARTyNblG0+WfLs
# DATA meaXS0H0rICkIvre/XiKuhoRWsvGEKti6I1LfoCv8yRjiF7z3oH4Il4zjLPBMkMDcUqyKHkdtWz622Xrd3Pdqp6raxUjPg29C3zQ
# DATA dfo29vaEXuN//0MDWklDqhMsHsygZ34C+SCyrSXVHbWFTPEzz6cG7SFoIesvg4jmIDXvIxqyaep9XwxbzBcKUKyTxOcVPYQ3Dr03
# DATA 7TtwhlDCJTyTVpu8at736WvEhkztf22GfOUq3j5CFKr5U3K0NMmgJFJdxwbOjqjjV4XPKdcCA3cg2ReMaS51KCs+mYwFcjeMFHGa
# DATA UEmPY0IoD34I7lKcDMyYtzQ0iYQzLUpVkZfRb1hCkbxxpR/FQnkKPbLjOKEeoh4OZeR5PgaP9qUGj/+wjHnlUztv3QhSwWS/5ONg
# DATA 2GyAjIE0MJLpEKrdyybxnOqTOwePLRA64+lNn/lNdUQQDKrw6sLEykOTdxQtpOm4CrGQmCXTCBeOlhEPHHg6nslEhcalxbUMHzfv
# DATA /N5ivwRNpNiYthkWJayxOElkQJaqxWiciYSmECVHcUre7QSpaDtmGtvYMPzSdB1dP1U9n7AgszrjnTQ04bQijdbHanJHaeOJaYKF
# DATA XJ47YKRg2QkZXoBZy5VbhCuybGzDFXNFKusedTC1wKuJhMV/C1S04Ct1tzF3PGmU2kVaTy9DyCWfbbmQiwu5rFFQcFGWlz/KsjGA
# DATA 8lwpKhSOCqx6yomtteBN4gWOODMTCktiQsVSeRMOweQP8nkSrthnLcHwPHOVX6SfZB38kFVJPvpy7w0aSMv9TR99Lxyv68pZPutc
# DATA vlwIJzIcluUkVo6kS/8dJLAOedvpbKCzolge87ibTWbP7bFGmMN6jr9wedRKzDi494AxuTERiCCHs1OzavX95ARyyKfKdr7r8YUl
# DATA olOEqr7rvUX3RzSYAgwBhORI+LuYhMVTNrhZdiKzhwU22nm8dMz8+7FSdNXaVBCjDQmbQR8X3GUEvPrJo2hFL6poLe/GLJjJAUiq
# DATA juVgQYWUZn8VlpxsncuE9bhtlct/ZFnK/wHJyfPfeFCkPPvd2R/OvlxVuCzd+Zdc8BL3V7zzn9O1r+m/35z9wTv/1fkvzr7CE7j3
# DATA a9z+R5HApNu/Ofvd+X+CeKVHH76g2/4ktzodyxcAsnkZx/1TdQDRjPUoNE/OeSSoebJb3suWMmGVDfmsWysPcgeGz2BnwhGBmUyj
# DATA RpiwcodDnAxLC2PePL9FxfJNoQETqQwnYVmEcNLpb1vAstQkN6deCRxwbA33yvBYBV1+Kj+hTNA88bEySZjgDBGxaxW05N0S4zDj
# DATA eA2kf1SgXCEYJ2q5awteu7zlfeDSI8EqRju6wsPmEAE2LRBkxiwB2m/Ho1E8wIZ8bFuWHTeR1gDXt84iSoN+TiXcv6JouZMNboYl
# DATA xd71rHQtdyqEE7h0vv4pfL2Wt7y8i39FIjS35N6v27vv5Nwv7dtvzbWLWRaqIZe5fGb95iZELgtlxJQ8LBYM20qlAEh2Ol+IK5yn
# DATA GHqgUzcO+zEv/C0y3Wr0xNERFlgekhlkMo8nO1bL3Jhui2c2HngSk0Fi+UsU/jIw/qW7SlyiGo0mIKYNlP8JDfU4w4Y1ECXtqHPP
# DATA 215XZCWVJVULYEEWhDiXTJGCVFCHqACsfGbVeZRWGdVRCyynPMoeWjABNyLLVQJsG2GD08B0GphOA/NGNDB3djA7zWQugYdvD9pf
# DATA BdlfE7B34phOHNOJYzpxTCeO6cQxnTimE8d04phOHNOJYzpxTCeO6cQxnTimE8d04phOHNOJYzpxTCeO6cQxnTimE8d04phOHNOJ
# DATA YzpxzOdGHDNoNyLW3LqiOGYv6r1A4piFleedlDEtqTe/lassNoqqYp1ShTfkd6nxomRZs9uud9ZUOGQ328G42ZxWm03P745F6swS
# DATA HiurkeXCY40V0be6ldeSpNpKXuvtTXnt99vdVriS1yCgvHbb15XXnpXXTndrXpWY3dq8Nvtd/rWY14Zf9wKy3+vJa6N7LTbQGXTb
# DATA ob+S12b9Om2g2bkWGxh2wmF71V6bveu0gVb7Wmyg0+72O/2VvLa6T28DVnKUWrPdGbcb9WO//f1uSR6XBtRB62oidjSWahE7GZYt
# DATA Ebtmm4aN7g4idsNRqyhi14yaw3ouYtfqtFudlhGxG3QHUX+Qi9g1eq1uJ7hxETvsoarK6ob2rk1Lv85Sq+sy5szvv5wuXTno2siX
# DATA WtsSdOWU+ZzKbrHU9rZYqp4T5omursqoWLOeZmCioKZcvdaKOhxialhwkv80+HejCxfPyKa8rijDiTE0i+p0ymrWqexdTTFOVgzU
# DATA Iu7aJjChvXK8YKPYnNUCW7DpqsU4fTmnL+f05Zy+nNOXc/pyTl/O6cs5fTmnL+f05Zy+nNOXM/pyzN6opOQ45kmF/o585cN79PWO
# DATA /lWE5hhsfvbaO+r439CchMRhPVYyY022QRRP9jh1VlYT/sys9hn9b3Z/gdskWfWDEmBT31gcRqc7pAm3xyd41iR+p5wKJ2M9mrFH
# DATA MHJnjgfRHbTffNDeHbB/iQ/YX5b98Lk5eJ8HtrazITLJG59mnZGHImQBguUxfd/Ghfhsz+m/YCdWL2LfyQOVN8GNWGIhuGZixDKP
# DATA wwWsiPeVQA+TIVCtUh/KODFDLfTREtEY3sHgHS0hCtaPWBsstFi/wXtAk3X4ae9dupqA5F6zHwpNFEs0KHYFsttEEzjLiXI2dUXe
# DATA gOrnM+U4h94Xg8DTsLno0VymFYplusx6uJVJqdTlEL22xS+YdftBQp5urE6ry+ZXTb79YQi6RUPTn0YnYYoD9YpQ9CScyNH8UBmo
# DATA N0FBWCeBA+hxmAoxhWS+eB56ETJJ6g+WCxTJHIIuc5Sv5lHXslFtmElLsIoNDxDYhOHhyzAKDZV6mDFLgyLWClmehk+rx4st2XsP
# DATA qjeXyBxGEZMxi0hDGxIIMDNq/DBVAgbJJFN6jEZNh5NJH3onGIU4vzhtvyWTH8lr1lTiK3Ri3U7FYWSHkcsYuWRVjpbK0VJdBR1v
# DATA ROM3Rlf1vZj7AIOEUBE9aQYbqrGHFnfVLXMi3oY4sAR3WAQH6DGNUHNgqdwuD6wfM6OTuZAr3DbrF0kEN+oCZHdQCZaoEyR7TYCJ
# DATA L3FICC+/IMP6eZNhcyHPcGt9hiWPKst+Ocv1zXnm0JhtujCtPX7xHYlM7V9YzUUVZv09z3OwNs+tq2ZZB8zohg/Wx9wuyHGegMm0
# DATA dcmq67XZtnKtzEdnulXI80ZB5DeX8WRoeTSMFi+uLvIH4obFu4dzPnrDC9h6LmWEk3n04lMiih1Kij+mhyLocd33RtEJh7Q5cLww
# DATA EVXwYK0hkj9KmajO+P9ZdKw1rwwF2A/VuK6HQgiuhZBFx/5ZBuQ1728IKQx53kMjozXMEuwfYmeQsK5pjUwJZctAyp2FSiRvZuiB
# DATA KR1NM0QHLl5smrK9xCDc9q4OhDsQvhKoXkFbDoc7HL4NVj8/tLHK2eluwDEw9AWbBR5yO+SrTC88zl2doiit5Cym7GoMwSn4OrG3
# DATA Cl4Hic+FshPuVQUR0edGIoiSLWORmZHDIJs4V6+snpy/lDs2KPD7MAo9iyDvPHT6ybvoJ884hoonJJq6+U4JJ8sUAp+2KCfrsKIV
# DATA /IOK7fOvoJzXxiVlJD/ZLCGp61VEJO8XIvcIaZPJQJQ2jdBMJcHUNDqiGjPxWY7DiiQW/WeEubNinyWLzPhGum22iGnCLCsQPFeu
# DATA eW+FaXoKUtZkVgyPpyFrNjJqXaSnKkrMpKzYA5lKxhAzT2Y6Tq4mD3YnzVd/dBfJV5fMHkjx8luKb+pXsyjSBd7syx0zhMapmYk8
# DATA lVZobsqXbOZ3Njez7hSqmU3QP1+Skb0WPGLohn4fQyxATiiarCkhdr3KkVmS9cIFIEzRvPQiiWeT5GRyKpTQKTMbY3CFLzJLPdTm
# DATA vIEPA+TYjIpP1YTbi3ZrjVgYZS7Zjh9vETPOxyvdY0V6RFEkpxG0WMnlzIaKDJxbUiuB5f10GIc0C5wyQB1Fi1Pyp0vUcayCV6Hu
# DATA yUpuzEzmedGFvGuuj5aZJRxyvo8wI+WYG0fAsEAYi+DaU/fNbQW9tXa98hj8YOcxmAx2QbeIum7kzVh7O3t4ujL+am0baVagGiGa
# DATA ZpAxjqZxNmfua+99HjFDjhJMwvQItNJgZpxlWqf+JEllfJW+IoPrKIREMsIC19Iv15fq+R9Wv7/zsKp8F+Er0OujqKFyVMNQK1ib
# DATA Linr3hguEw0WBYci2sKn40COg6ZU+tbx0QyhHpmIaoSJwApTgwN0pvOU+epp1JVm5nxcR9/boWAvxND69qWGVk3rDmAyTMMTdBDe
# DATA nTCJR9ZCtQqu6TsUeohCbAulygHtveAdG89gRsONpSHPYLmoeRzyM2vZanvAIA3nqHM+Eqr3U+gI2dO169YSXqlFb1fA+6kitC9/
# DATA TDGXwBxE5O3jQVaUwPzq/IuzL8/+dPb1+a/o88+hZwnZyj/Rn59Dx/L8C31xnSzmN2d/pP9/dfaH879nucvz/8iimH8SSUxO+nd0
# DATA 5Vesn/kHVs70zn95/ncQ0Dz/JatjUtpnfzz/z5TEL+nvb+idlAJu+jn98Hv6me75Z3rJ12d/Pv+1k8l8IQKl2JaG4UoNi8ryOOns
# DATA QGJR7ML6ND2o8PcjbHZHFHUAyTol1HIccuQqNFMEE3MNPUThBuOa986j+QTwhQZTNBZyrQBNzg68VT/zrQn5L+mJyJ9T0LRjqHrM
# DATA uG0FzZVGuTkNTTZKcxe2FvKauooArihukmnHibn9AX/1QNq1nIAk7DoFNONMsoLooexsjHDmN4R+0Gm0cOqZu7TdDShn8iopr5bH
# DATA U0x1kZoxADU8LSI+ojaAHfOxfu+DKMyWavmWamwJUShWV0DL0VhpYs8Z6wx5i3gSqZB1yvFyAkjD5WRVTnM3k9yMdMp97Vkpau5W
# DATA Diep6XDBTeACrbV5FTjwSiyn3hoUuH4ksBMQuBQOuD0YIHZZqgVbbvN561M3ocNZKj4XGmFq1i40mSmLb2qG4rxyjhHEmCg9Tvsg
# DATA DdcWLz0b5r9cgE+/DZUhsRwtX5k9jBYDxL13lePMPb6FGChzWe7+p4IThtiXB9YoMNRQfj1JkU/WFPAAL3xT3pJhVcXx0c+zjPeR
# DATA ebyHS7CIDiqSV0JxJR6l1Dp5owSHrUKzjOakN530ppPevBHpzZ18zU5ToMuA5tucAlxlBnBdEwAnvemkN530ppPedNKbTnrTSW86
# DATA 6U0nvemkN530ppPedNKbTnrTSW866U0nvemkN530ppPedNKbTnrTSW866U0nvemkN530ppPefG6kNxut5rAdXFV6sz3qjLovkPRm
# DATA afF5J/FNSj0mt+gNhGasx3U5OBV1w15esUFTeKj4l6Bd1C/sDUdRd7WWoQkYNMZ+0Pq82vVavhf4nl/v8Z9Gq9pteoSPq71GtVXt
# DATA 9Kp+0PaCXrUTeH6HvjSKjdHudlu9SN5RzHPQDPI80/vyPLeDPMuiLGoZRqvRjlalLDs9z291xt3upOrXKXudz3uU2XajGtAP7W7V
# DATA 97vVTrXVqvrNXsla/GgQ+SXNw347HIXBOs3D5rqiNCX3A5XjjiXC2LSKUrTxYXcw6K9RZPS7XiPoft5tV5tUkkbPq1OZup4f1D+v
# DATA Uls0mlRC3ytJK4ZRp9lem7dWt5PnjRK2qrlnWUa9qBbpNwfN9hWUGrnraaVG6cWWUiPlZdDbRamxcAVKjUHUjYaWUmPYHnaGuVJj
# DATA ZxgMQ0up0W8Nuo0bV2rE3vbqNkhDDteKcQk2Ng9pJGOLEqKUI780I252v+3hX4IaHsONPAntb60lRvmV4eSOUf/Ayt/auQSnCEJh
# DATA O+Zfx908B9HQ9NAC4IVQqGr3ywkrSvgrF4Us1UmL6oT+bci/hdWqZsvIRnZa316r8Chgkcosc758udRawFov4bhRqvFCY9B4cr0V
# DATA SKUEdvPtnE6paXgWW5oMOR1IpwPpdCCdDqTTgXQ6kE4H0ulAOh1IpwPpdCCdDqTTgRyF6Nx3/aroKcqmY4g/EprRko8P9Hn3k0jF
# DATA M1nucU/JReICnpCkYKrvYqPfns+SjIOpaD8WElFzVSsVuXJxMkIiC/JkdZxejtp78zgaRPo0Is7IIX7YR3sUdSDzkzfudLg7Hb7z
# DATA 6fDyES13UNwdFN/Ou/3cHCB/ED+SLlQh/zQ7xZJ/LIcsbeEbc+TRIk1Fl5nIoU48+3D11DOOgvLIq85Oj5CKnMzMwkl0Sfpsw2op
# DATA oUfu4nRzMkVo1D7n7Zizd2HO5h0lbIr4sPk+jJe47Uf0dwtnNjnFhcgffiQfXwS+bFMHlySJfHMzSaSqTSGIfBOnOEc41g2nlPNB
# DATA YrOMR8idTAXnwXE6H7qsNOU5BYHnJB7JCeZkwSoQGbsmhKCQjDeKyI4mAEQ0YUnk4DGXRCuiPA135lWr5K0dq+QdzQlKPllXyJvh
# DATA BLwCzNXL2aXOxBfMmWtZwmFaUW+E6DI9jZriBRKe10Fzjlwz/lAXJPQXy8l8JDa7jorR/eCS9fKjzfUiPUpZynLIyCS3kVmY0pzU
# DATA m9Gc1sM4w8KgoG7FggRoBnLxHyAaNqloJgplICTIWEeEPs8x3h+fanDzDG3k3+9oIx8lS+aw+OnyKK8PzTY91+zTyXSETSOQaaBB
# DATA YI7pFToEqxkpGaMhQQ1yZgOquMk4WeLEW837BBMC5lZgpgTBdUeT8GeGqOMp2WfzofCS9fPRFu5ZPahKDdH82pvrS1JDH6XJMWyA
# DATA ykyzm6PISMfyJjkymnA5AAvH/Zm3nKG4eoQBQTALokKWaQLmfVBF8+LyM+w3H+/Yb9ioFXOLJVnLjAzTZAn28SWYKiYCHlI+I4t4
# DATA P1SxhkM9soBpOZahlGGZTcQbirnQeF2uj9ulsn1VGBpymO0m4W4SvvMk3M24X/IZ98bJ9HNN2cb7WMyOFlFl5V0t996gDl1uYb3/
# DATA EsU12+q6spXS2hwqF8IJfyvTn63sixSDGSTYOSQvO50NdE7USeN7P1jZVqkn+avsctZj/IVLU/Dvk4KyF8QnWOuFGceGZJ40gdfx
# DATA hfwhPjrN7uY55a17keicdiS29cyWKjHfAnAwG6i2ALV//Yf/qmEEv3IcCJWdIEhvEU0mPHVRQhPC6PU94M/MOxKUFS5YLWIIFjaa
# DATA sYyX075urtBLx6eL8VShWQasPDc4iuVnQX5MRoZpM0jNLM4vj/c8gqRLUSNXqLbSKCecM2yAegVaZIZy6YqTMF3h1C02KIsaGeDI
# DATA ilWvIK2WlYxDbQ617YzaVuzNrZ24tZMrILaN4PAmyXdZoGmkePSZzB11zQvxBQ7eZ08Ivw0I4JyfZ6+1rCydCFZkbDksXCusachS
# DATA P11+l8ZfPvvNV7y9wfQioXv9qBnOzAWzwiAHRMqS8X5R6N6WjK/X/M3rL2pDgZ1ZubRLbs3DJrv5FZPf3nVmV228oN8/0Py/i2RR
# DATA MIm9b1+UbZOIyXZ+5YJqrlv5bmzNtoKvZsFMdqXyKpeYfMRbPExXyCyJKFjYvTfkTLDKs9qebAfV8ksy/sQiVTUn361A7B1J4inF
# DATA nwRbsZRWPgTYrNQ/zMz+EnQ+A24/kGCqYWpmyeGTcTyJ8nEiBlvtAnt1Uqa8NSsd1JujnLyZ6YHVCicgrmxcka1vBHVLJqB3WnlD
# DATA JdVnRgPNHYwh1Rp7qFTLKd2P7cF5OswnPQhn4A6eUwFinFMM0zkv9HLkGFLkCFeejCMB8PnAhZKBaJrHNV7YItBR85SYHUpoiKaz
# DATA 5ZyGHsUfXCSXvsP1/qqgZ0uEi+foPIewdbj+gTW4vjr/hehdQTnrm7N/VtJcEOeCFteXqwpc/0S3fQ2BLpHWOvsXKx36xAJbf6R7
# DATA tMjWn89/ffY/jUrX2Zd049f8rt+d/ydW6MJJB+/st2dfnf0LGU04cYJbLwT+Z3Bvbd2AVGCaQN51inGC7c3gGFZqzUBPTkMSs/fR
# DATA yDgT1u8T5g2XpQtNu11RuqFH6OzjsI9xSmbrwobNNgOy836EGcI2sa1P6S6TISe1VYD++chw22pbpVa5Oa0tUfs2+k+8Jdt6q3Xn
# DATA TzNqbn1j0cCuU2IrFGErLa6gFgilME5e64LmunZprY9CAp34mXLdqlfq9Tp7DaoAGqJq3kfkQAzqYQULnnSNwznWgvXO/0XYP0Qm
# DATA RY46MyIUaK7oETkCnC0oa2hdaG6bYUqx8zwr8awLC+B0s5x7v273rjWzLu/VX41g3i169Ot26Dv5853d+a14c7HGQtHtGN3z1Idu
# DATA QiOrUHCW+MmUZrtdTJp0h5laNBti0awPZB5iJ3GFChpD0oc6TUxFmMTQkpoN9WtHYTxBvHIQQquItYWKxYK3DU1FT8nB6QXmeJbN
# DATA USSESKmH7KqWlafMnAGZvI/yzypNvBV9TDaH8Apd5DPlfNqc4xszrPDxHHbJClHzUAKwyZAlswQWZOasOJXowSmBt0eIlMXDUJ1k
# DATA jwQYRhn2IcbZGOuYIaIaA9FdQbniETYgDsbRNPR45zurcM3ZFzkpLSel5aS0blBK60IftNNUZ0f4fHuzgKtMAq5hDuCks5x0lpPO
# DATA ctJZTjrLSWc56SwnneWks5x0lpPOctJZTjrLSWc56SwnneWks5x0lpPOctJZTjrLSWc56SwnneWks5x0lpPOctJZz410VtBs1ltX
# DATA ls5qjjqjzgsknVVYdd5JOIsrlvPS44oTaaa6X6CjaPvdYoU3er3NNV5v9JqrQk69gCWpVFKWuFSn3u31+uvEpRqSyCBOmYJKvaxt
# DATA aUs1OJ98YK5bVJMa9hqd9rrnW62dnu/1e+3+uue7zV2e70b9TuiXK2EaNBteELSrZNitHpt3MG34raof+B5fq8q1qu83qn6zU+10
# DATA PL/r20nzhtGSPFd32B321tUgy4WVLL/T85oNnwwer/bq4169lJypu5XkeleQwOIupCWwpDdaEliNdrvfCa4igVWPelFoSWAFlFAn
# DATA l8AKhvVhM5fACrptv927eQksmglV6fedJu1BQL6yGLcqeBrxeDpFjw/IGd0njeEU+NQF1gmkOrSyLhFvOXlcCplYPmDl7rAE+w0U
# DATA 7yoonj+gvXZ5HrhuzqejhF2OEsrqIOKEaxbb2sVCFBcCZI7o2RMfBeTyJ4wbXLNiV5bhWhvx0YZajDBsEu0ywWOVHcSNrekXf7+g
# DATA noovaqM4HFcsbD3Z/Lzx0xe8ZsMUbrOslzHwneS4thnv5ml9yZjX2eRycuHkkrPgdL6czpfT+XI6X07ny+l8OZ0vp/PldL6czpfT
# DATA +XI6X6+YzhdsQZ2Qj4aHturXAkumXBEo3V2x9WSZDiIYCFvVYTxikKk65r1WHYBnMYZYwTtpmiCPbyvkhe5FkIfG6PRIxmTz2rsl
# DATA MG3NCRjCVjC5qIj6F7Y1cjvsi+aYSYS+01Dx2WuMawSee+/mR/8JR59ma8aC/cMnjNEf57nBVstRPKPqUKpmTCOqeB+OreTfwuBD
# DATA 3RUh1QrOMU5DOUPFrY639rFHmeaX/CIrf4pQl4YanIT6MDH41DvBmUWFPuk3ziCZNdc+Tu1U9Y/0y3e34Q5uQ2qfvFx385LtPy5k
# DATA RsioTB40SaN6E04DIh+C+g+fGDD/2Wsm8RryRm81F16nsQoqbHSNent+DPKO3Khrg88elcurimuMbWt/4XKua7zdkqHJHF5PCTFe
# DATA ljrbEww9WKQTmvL97d/KV2wGpK/7f/VX8p0epTr97LV3WOLhtf3HG5C3At00FGaLB4zY96RRHcW9Y1O4EpuCY1F4uVkULstu/0zZ
# DATA FUwAVkokZH0Wk/sihLnd+1DTcHNJ+SDrEtSW8eaCvK3P7ufMA5JLPLTtwQfcb3mbFxaFNj5VqA4BC1bfy5+6g5xqHkI+GruR4N4o
# DATA MSkqBOrV28ntnzuyiRfgcDX/95qVE4qkGNetm1DmGlmrmnBZlqxP01hBt3jGWo2E3QBmDEuW4QFh5rIMCPgERGbTpXA4nHKcumII
# DATA 9MUYlfGwocBLZsJob3F6gOMgZESfjBYsrpRGHEZnBS4luMVA3+OFQeYbn0WPOMarmDUu1DF6Oc7JmxQcuHPgbidwV2LKcZxZjjPr
# DATA EqhuI3S8KS6t94SwiQxbzeVVEIHNPFf2uW3GxtsguVeRBV25uuhv6J0YmnFc3wbWdImU4TIHywoE61SRkwlHtFkAAWvF7N3+CiGm
# DATA Q4xp8ulAXVCIWr5V5A+HxdVtP/YrQaXxE3KKOkcbKOVVUI3e9R5/YpMtShCbW8zYmj+0ogAcsGTDSeLxVpItwsNNAd7QPSzduSIU
# DATA vJFM3sSwctN5cXnkMeUReimFkdZRnC0Nwdlcek1FUZj9+/A4fCBDrGIzg8KKDoOim6h6YL63k1mRC01Ys0KItNghOcWPRQ4TpGci
# DATA kTQ5VYFQ093BcCUEXPT0CU53setkzikr/FfzTHPBIxJGXg4WS6XCNImnuMgbjUBYBZI4VrsAd1ems1IyhHwqYsPkfGohrVUMnWJu
# DATA qVf4TehQzfmM5VxMO/9yINTczTiI6iDqThDVxiIOoDqAuhV4Pmuy1w8LnWQGR7eIp7ko0wNZJmUC1IqlAiil897RNIggWMTxHa4u
# DATA +h1dZZiwrwYvJ7OFhkeUL2w5m50aPsgdGVw5uyY3ogRFVgBCRwEE1Fmp30fMb4nBY020Tp04XoNUZY8CDIw/KXUghWT0jzm4MleY
# DATA egKS8xGno3Ine27MsLRZq8hsfGDRH/lcxJXWHWZItJ9agYzYOQDviIFR7ou3IUz0SB1L3nyXxWMrMo7m65aUoyw+4rK/zZ+2YNei
# DATA NrjsJLABi1Iz3wQbC22M3dXSWa8gwK5r45IC7I+fbFZgl4oVBXZM4iKtka6C9qdaif0TbBmlkqfLTLZ7sQXOmDtVEeliDgRlTr0C
# DATA HWMTRogNFF5/SUBXMabGg5r3dswEq0sm2vWmccazR9nrgu1KrCLKm0DkGvdWXhkWJQZIENHrUqXP9tTS9iULumQF/+vf/3FzDRes
# DATA USqaKV3TSIh/EVeNB/HCSN7zL7n6EnPfEqgWLtVkrk/dL8jaUubxxeHVRSz4/P6ID4XT3GDaj4+W0H1Uod+KHu5EKkrUH0MC+0zh
# DATA Gw/5N5mwX0eNXtFWp9lutvphOBVTAJV1XnViLZjigMFW9vkKqy14qifRApJYsrvJPO2xjAdGLxb6OIW0rKh1zcAMiA5B6I+yQ6Mn
# DATA NYXaoGA6yLM3v/9wKeMTrTPOPZXi82W0jHT9vY8ZHCZtNIHOmZhPwpiDOXxBHTePIAD9tnRIXpMQw8lyQ+WEUfUjHC3g+qQKnCGE
# DATA xAkt5CnI9EZQUSRXiUa7FtMzQ/slK/K9LbannITUYXmF0luk4TH5zRMqg67Mj9VRgrEiyA7FLFPCMNEwU6CARrnZgoXjkBZwicxP
# DATA qCPPzMigRtUpjRoZzyVjUDxay6q5uNwiVnTuEc1/NQs3sN8zrddPdq3XT1iBz1quwvnGvHer5bA0OsJ+cDkgQgXJlMuAt8nZ6w3l
# DATA ecaxihwZRqMR17A9DoT9jMmraYbG4R25R5kzRlNBfTEG25/KbtZShRZBguxZtEGCuSLVQ7hW7y7UEzsOtqhdfzQQDcYJ+LNCxEup
# DATA JXVDvBILb7aMHrVEZCvo/ePZN+f/8eyrs/959ufz30D37vznkMSj/35z9tvzX4s03u/Ovjz/4uxr/D3789nX579ZVdSz02GtvJ+z
# DATA Gh+e/eb8V3jq7A90kfX2RHqP/v7Jo1u+Ov97eu4v57+AnB5y0E+jk6qR3vvD+S/p72/wMyvu/clJ670I0RqxNFtvXqacD2P00pls
# DATA C4Ziww9NbEaY7wHHCDEMwfTDSEHWN/D7Q72dJI0G8VxhrmyJ8Yh7+zRhsv6tSnpvSb6sDuTE9OwoDWrntnX0Vtvk5qT0xHTylcSP
# DATA xZSE8qR8M0Yia80xOrkRtWzeUT1Xhy6oKmTCiLdNo9nS6ent0GbXLqknsJ7Hch56EGWWuFmfAIQe3QTP8zD2ST4skbkmJ0rURyuc
# DATA M8+aSP/yoQM0Wjyd4owOxISosY0Y8aXsb4sMcLlTPSuJvYsL4TT2nJ9/Sj+vJfWu5N5fkQWYW3HtN+DZd3Lsl/Hrt+PWxSTLNWBJ
# DATA 6z3LrnMTSnrloupFEQmphkw3WfKIme0Skf8Vn1gRUSxZnJU1VmGyOI4WyZyfiTI+0J4QXFqMk2G2i0zex6hDWcYq54iqFxEC3rhL
# DATA xZ/G2GCSECrDni1x9Lm50DvDbJlCGCxkglGqZI7nV3TYPo3Qf7hEp9wywoMjSoAIrLBSnTaGLJyI3NcAwWqtZ+bU8JwanlPDu0E1
# DATA vF28x05zlV3B7q3i9qvA9utA7U4Vz6niOVU8p4rnVPGcKp5TxXOqeE4Vz6niOVU8p4rnVPGcKp5TxXOqeE4Vz6niOVU8p4rnVPGc
# DATA Kp5TxXOqeE4Vz6niOVU8p4r33KjitdpBv9G5qireaNSLhi+QKl555XknYbyC6lujZ6nGNeoNo/rmdzpF3bjRoNtTdUMZjMmzmiQa
# DATA eRLNZj1vm0DU9uTwVNArpNdpBoPGYKWhgpbvBUEwDjr1Y7/Z/Lza9np+1W+0vF5Af+rVLr5Ue8GalluV5msFlFqrPm62P+90vI5f
# DATA bZId+M0LVOdMYisycUFnbQV0LeU+yrxlnI1WXgGNwnu/1RwE7UZ9JcuNdt3zW/7nVSprk6yl2vGnrSbl/fNq0NNXrlwAP7iC0B33
# DATA Ci10Jx3MErrrNBuNZnMHobvhqF0UuguHvUEzF7rrtFu9dssI3Q07g3rfErrr+A2/2bkFoTt0qep2vOGxe7FuLevDfS+iUSAOK5Jw
# DATA aTFvRSquwQtm+XJZMWmFW1aCVLqGVgKRpXi/nda6CPylnKrHsbc6Ayf1jFoCW1t0E1ZdzaSB5UUJOZW2SNet3ypQVrRblVlbWzPG
# DATA 8enVr/o2NbgdrOCmoIiTdnPSbk7azUm7OWk3J+3mpN2ctJuTdnPSbk7azUm7vWLSbraYmxSbD2zdFSG1IU65vbb/HfnGS44sy6Uk
# DATA z5JFOJH70aNe/yBcjGs8k9zji/uvUw3gOCq9RwXR5uCYWc759r3CO+7IN/ox41FkkbyL7Xh7vp3Kp3KYzEqk/M5SMvzsypEzrSAm
# DATA U0BzpMMdonaHqNcdoi4d83HHqd1x6ssep95CfHtTx6ylFzAOBl+7rLKaY9bPkMjjNlQXhup4trIMfPX2jvYVpa3udjMOYOQE8Oqp
# DATA fGxS33PNgqIWwzRmArqWkm3g2L8sOmGLBa9F1fzNxLfiT0HFbNwamgGHqqX+L8iuft7k11wwGfbb6zLctTIc7J5fdqpQaeN8cDbp
# DATA ygWZVA/lvL3qe0EHYiWHvpXDrp3BYvY26j28pXpUZEiDXly5h7cY5bEbYwEvTE70geT3RmDZxBjCx/AzdnToexnBknmFY5rUSyeI
# DATA +k9OPTBpwshi6OUJKJJovahzidXxuXHqhirFISVBCQLmjHWCgwSgR6Wkj4Oz/gRbcpQtsO7OUyqmYJoyIrZIAHAanBkYeRl1iJNk
# DATA nqzdHNpkAIBsGP2yZBrpgeh9mr0cY4Y0ZgEM7t8D7A5WBUK287HmYoGGl+dgsROJdUh2O5J1uPUlx62XFYV95vRAvGBuLQSvgr5J
# DATA gRKQVX8yJt1W+gd9PkYKKLJVQ/WZswq9IAwcNyGbusKAdN3KqWvYpNaLp+7GhFiyP1S1rabAJNJvpiircuvM2p4zSPOeHj0RWmYi
# DATA TqX1UxmLRZhnDU8LlC6hh40Sy6nCZzAw+pBFCighMbGkIkBR0snv8g0GlJQpuDnPHzPZq2Q5oirWOX7PTNRingNSVoXPaBGnFWZm
# DATA 59xoVvYCQtOM97Z8AANSJEUoAEcwtmT7IyzMbc/1A4iuqFzzNqVoqDP+jqa4GtLsFrmhInDtVXjKV/FOsVlWWJ0wYiySowgsVjXP
# DATA AtUJM4tOPRYqUKovm7KrX7ia41eIwMYekxzSdEhzHdIs+CkXMXUR04sA6rMnppQcZIpZMU2SKbPUcYfI6SknE+kqa0kSa8rOKxKs
# DATA qIgzAu8cuhHWp1kVjCMrnqzeqX7Fy4iXUwF7l1GCYneUPqmWGzlNjHxzlt1ECDicYAODEGQ7UbBdRMEEcdnQatOdJs7N6i76y+b7
# DATA NUsn16r6vPluTeNZhB/Pv4xYXn+X1HHxD/z2ZikX3Rgi5fKDWUSDyZxDi1UcWdTIEOsbfss7slcygmadLqgw4qeRUiCjKQi2yk1O
# DATA K4Tbsfe3T3YxwtcF/CVSxh6SDGsecqoj4xECYOskzMbCpaoROl2aTLLr0MG5lfr75CTh+huSn5oXa69RL9Zes2vV3gNeqEGxeaxV
# DATA lQTGUgg6L5iOUqgx5S6JC08iyBdhs66nDuEKUek11FahD16+wlqbK8zq0FJn36MxlXL3bspT2blMYPJ6C0pW1+i0rHpbAErxMhkD
# DATA p3i2XMDlgLR0UpxYscdgsR6yPJpdKRU8Mwk7xo7GyXNQd+1L1N1bMIFUaCXy9cFC9ZXMrhHUS9VX4ak0Q9QjaYqM5qnClArFPumN
# DATA 2I8+TMOT/5+9t21y47jyPf1an6Jsh6O7TQBE4RmkmroURT3MSDIvSVl719IqCkChUSKAglBAN9uyIiRr5s5M2HEdsTsRG3Hj3p3Y
# DATA 2I3YN/tCI4+uacmSX+wXQH+F+SR7/udkZmXhqdGPbJIpmyRQqMrK5zx5MvP/w1ZevTTAerPp0sBZ8szuw0+YZe+szq90NFAIv/hR
# DATA oK1rnUmvM6dCuBFA9wm9cJ9sDmOmk4X7iBpeX6GdOqw6PIg7TPLzelgH9u6LUDAzrXDFLJ+YVZmEBnrKddbkRYs+j2yzB7MT17TS
# DATA 6oxLB0bJOOMYyBpoOg8f4Kryugw9v0E1rKPzKvDKNd4zRBUV2wLZhUDTJeWIEduNMfJc12JvbxopvhdzY5X3hs1G3nJ+VRFez4tD
# DATA IsV4daMJJGZtjtf/PXty9NvZ97NvwNh64s3+bfb17Mnsf8y+YfTWN4vArv9OP/3r7Acwto7+Ebd4guSa/XX2Hf307dEXR7/LIRwK
# DATA k8L6nn77s3f0D/gpT3c8od9/y296Mvue3vzN0eeMBwOySxHAfktf/0wB0k+O2fUsuFRSqB+6zIHNA5I+JIngA6UmqXGB42l7wur3
# DATA 0qFQhoUTgS/uY/oXDcQFKe0WLtQuTp+DAwCFEn4KHEbeiMrbPdtKIz8O+msxXnexMt4JDk1MHcfL9rWoDuKyQV5LSuXiSF6qFqZL
# DATA Rg9UtexHFM/x4fz9Uhv1zW9lKul5wrzgMlQxES182Zkf6ng5oNdmRXfuTK8HYQo6SFkQY0BSdZdlqBxccl6C3gZ7gURGmKEK5hQx
# DATA PD+H+Frw3ow6enZMvZtMr8U5pVK6QPY6vjKutmcWW9nTQnsdnwqH9nLmwPmbA5r2dTor4IVYbbksC+AiDICNxv8TDv+XM/pLxVzI
# DATA BQv6dcUa1UVwwBaSD6gp1oYS5ryvT1mOayBUrzgJ8+l8a6K2RvAWCBYJiYKxeZMOilMuC04oTuU62IgM9pB9vfAHYQNOAtdbOA76
# DATA OWXJ0YAWdaYovrDDxQhjbUw1hNeQOynmiSOsTQGzYwTmAQUqLg84p6iNwzUTDfOUxQxi98i6mETDUDuqePkMoWMZGmZLTmwWerHY
# DATA IQYE5ShhjhLmKGEXRwnbcMjZaA60qel8udOA08wCzmMS4EhhjhTmSGGOFOZIYY4U5khhjhTmSGGOFOZIYY4U5khhjhTmSGGOFOZI
# DATA YY4U5khhjhTmSGGOFOZIYY4U5khhjhTmSGGOFHZlSGGVVrnDP5+KFFbvVrutZ4gUtrD0vBEqzM4Xv+qV/UavWmvO0aZq1Ds2wmW0
# DATA qXJDcojLSMqgwoqUQsry/YxSz3zZlXy78GqZ/DfvzIRebfoXGHqzlgZeaWYCl1Slgfvlmg0BywTe7DZare584LVq89xDz4DeKsJi
# DATA E0iZX0tBb9VGJoCwGgSN8kKzoMc932/sV6r9UsPz68cQyFbXifopAGTc2DSATNptBkBWDZq1DQBkmSsAkFU77W4xBZDV2tWwUTQA
# DATA sna3XeqEFoCsWmk3mxcOINMNdC18quBXNYUsc78ZHfUCQXUT2lg2CM0bS/txnVMLjkzr0RYWZZY8s+myQKGmLJCS7XgoFZasCfts
# DATA EGXenPEoiGWA53j+YrxJfpXsBJhUSzySJeORlEyZX2ZZstBXXXhB6aaea1Hv7ad2yVz0G2zPLeOiNZvNLA0Nq8yrKWWZcsvNlcUa
# DATA ayd745zvwbgPHYbMYcgchsxhyByGzGHIHIbMYcgchsxhyByGzGHIXjAMGeoChdLph7mQl4k6u8UcO93504jM7jDZ/dWHOThU98Nd
# DATA tmBz6Gjv4addVMmbpkLz6TJYR+PtnU+j7rY8tPOpDppaKEyQYNgOC0OyUHfy6lU37eBvsqqzPrixLdHbuYmu4IOth+kxto7gxD6z
# DATA 5jjYR6jfL6WIYx9r3ov001OUVFbyoInxeFv1VtAnlvRTAoada7sjtXs/+TkMu5uUPgT+Mv228yk/vTu6yWcyKE7044/5GsVjaWoy
# DATA CTZZf9Nk+E2pdZjQc6NPaxjl+etK35nyXiHh9Mkfo/zsPcQhqez5yzFFnwkelB9RLNkntvzNz1a/jklv7TDqb29TUvNI8851Nm0B
# DATA eVNZQjGhJJt6QQ2JU19gN+7Op2mFsS5L3O37KONsLl5ag1QskauSQ2os2Pk0zTAUHYozomyMXlbkPJZ0Qzqja9f0zYXRlEyTT1XM
# DATA b8idOGVH9+U4IjSxfh+n7v79839WZxqBzYuu+TvUxVAkFoLP+ztrwsbxSDvs+zguycsfi6F/ltaFz1Qd4cmkbpOLVVk9cDNT+29K
# DATA PdvFDFZXPeuGXKlazLao8XQoUsJC6OPqwK2MLryyzsBN27x6aowzpMc9xeVrdxdWzU9zYK6fWdck7kNlNW0PKlGIik6SmQMuiRaf
# DATA QYn6NB8yfaqugeYxGSt2MpGmYA+iIU0XlwWKlTR6KJzLJMeMcToTp9SZcPoSz7++xElJMldBd4JXVjL++vU4mXdwCB5EDoiv6oPT
# DATA wR5eNYkH8ZhmZmuZMldRtOLZOcJ9EaSZRY2N80bNLBMxOSVrxsssEUmV5hW2W35RSwMLZtPIidHL1C0Q8JR6kop82ELvj8gqy4nr
# DATA SbTsEXljectqXjzCLBJwPWE99KbjCUt9Req9Ixr5h6KfECupDyNiv0bo4zjl0efoiH6m4TgTyplQG5pQc/2rE+1yol3W8LvS+LoK
# DATA Yl6vTiMwtbKyVUbK6w3RhbKbEkaeURijoR304swIJQgBPYAVvNsQsUHRsaZOIHNhBR8LH1FzDPpRF4o3EN2G80EkpIZh2NGYsZPy
# DATA U0xEFfBByWlDWj23REnLwVM2gacMYik61rtXn9cBUcbsRhMJfPm8+m7s9hFu9h3+tPpObe4ovhB/fhbQKXbunVAlvwHDcbVOfloW
# DATA GZYFe/W0OD7PitKRDePXOJ7u9dLG8DHD3lnCQ+OSpkMyHlmLKt0wjfa8H0esbdVm89DTJ+hhNU5ZbG7E8r0wNikOe+HkPCgDZ8i/
# DATA 6sny77UweeSxs91CC0AbV8GdTHpZMk5c4QnzDG3T4SDoP6K80vKBHB5um/aB6WZUoxcOuQxYvA2nILzOdKzFdWmQOh+mRdoMTwpn
# DATA KK3Pt7RVS769SmO87Ptjps40MrVP2VZU58JwpZAhVo+GYFlIXrI0nSwmJIreFSaTgve3DMQI271h9Mk0NAqKVElpQgdWwqSHaUcv
# DATA 4JqIfJ2oinsOuZl2UyfNy2PqoO71JCffp7rDKohaqtlgSE0mURq5CrGFqlCjBglPFm77EaQg50xZlXsByy4q5F8/VJNMznalIWdE
# DATA vbvZYfhpteDayVrwq0Gf7Qg1VQhtFg2MA86QZDrCBIwSGIxbh2pu0BadRdnpXPB4pQa5y3LkY8V2o1zrhiFEFDHVIosiTEZhO2Ii
# DATA rKhfjg9Zz9BMwofhwXnkoD32nbQCFtdnYTqUKtgKKtfYXNQUXJp2DbhrQ2evSD1mGtYOQOWhjDogAxumOnZQeD2yCFG/kGWsAsrC
# DATA h1SpoQO5j61iao/NlYWqPEeujTQI59dwfo0N/RrZmubcGs6tcco1oZUukAvTKFdVNkN/hSlO1dx4N546K2Odd4OZjCs59rzRm5c5
# DATA sPtbnVzU18ykl3c12COnuaJnvZxL6flI7Ayhb3G3K6ZB0BG7IOOQ4F0t9DPbSKbX2VbbU3aUX0S38CFv6McrJFLqadMz6u9mnl+W
# DATA 45sYBsZk3JPxwmfucHEQPJY7inJOLhzx0bzVvhPeJMMpscp046iqp01U9XcT1dKxUfUbG0dVtv0gsvzpuLjp29PYmSsmfpVl0fOt
# DATA 6JXWxE6tChp/lpwL4OkfeHvXeZ/igExsuZHNj/Hg1ssirZBmIY6F2HUwvZSpcyMa3CdyHPe6BJFWZOObsdqHubTCgSMmEU0GO5ap
# DATA nVH4/09km7b1BJUm5l2MkgakI1OGg4CGd8B2RvQoGWiYgSkqUDqL1UBKRSdUky2hpJq9vxbSEkNy3M8zzJJ3bNFbOuBhxkIThRcl
# DATA 53WiX/86wpDC7pXhNIEgf3JItm88SFIvqh2zXtgfHbNwPFeq6eKx7VdNl4El/2XPFj1+Dx/SEj9VYLKVSxplOLGqj9iwXGIvhlVu
# DATA sQ6nY7KJyaSzaYf/jeGF34A2mGUQHv0efy/SDv/r7CvmEX43+2H2R+/o746+nH0/+/boP9OTP9AnxS1kxiGIhRI4h+wxEPErYBSP
# DATA Pqcbvj76J3roW9z2w+zfKBz95B9nPwCX+IQxiBSkYx4+CzMMU73SiQVXeBBPkKP0TE75K7nD0UgMFk4ydGeJMFlE96gUhUYAw8oQ
# DATA PKgn1UbPKArbNBtfBze8r7cx0ADAaDWHNrQmE7rALhtuuFAqF4c2VHVE3wbOhibu8C8L92P7itXhPoi7ak/LuaMNOQIZsGGUcGV3
# DATA WMPNiu3csYZ3H4/66GUC7QwZxJ1pPwB5PZ6wZk/Bex99P/dd6T4vXvzCxnh61ux/ojhMB9xTJrINCi6UeBLotaxgKOiYBaDh8VVw
# DATA tdUy37KeFs7w+DQ4nKEb6c8w0mtu4WkG+BfDU3hpg/v5j+0bDe0nHNkvZ2CXajmXBxaz8Gm1nIuAE86lEisAIAEpzl/UthKrzznO
# DATA JygQl6aCyoG2pjdRJyge3nwt24q1RDespCF7RefzbUMiofGyprFLJnGbVxx5PNaoOObHcS3p0Fx7mJjoh9Nx7AUDxr/xkB+S2RC1
# DATA IyyNZ2yCjAUQPsbBYgTeCeGNUjuq1VohWQ9UnO+EQYIIsW3XnsAVI0Yie3WEUidr66qoW9NDqV+OVuhohY5WeFG0wg2Hmo2mNpta
# DATA xpdp45/GxD8PC9+xCh2r0LEKHavQsQodq9CxCh2r0LEKHavQsQodq9CxCh2r0LEKHavQsQodq9CxCh2r0LEKHavQsQodq9CxCh2r
# DATA 0LEKHavwyrAKq36lUm2fklUYdrp+WH+GWIVzC88nJhVWfa/sF/fzzeYnfj1frnv1Kv3dK1dLn1SaXsmrlbxyfb/ZzORS22+V2915
# DATA jB2FVVuKsasskA3lpJ8A/JpZgF+17M8R/CqNtKzl2FpK8AsbYdBeBCdafMBGNRN8qdzMBt8srwzdJDMTeqVYXRN69VSh2yXS8L1K
# DATA pb5faQ6oa81XmvuV5sY57S/CCOu+V/XrvVq1OhdKu9putdpLUZQnxw5Ku9HYQWmCFnaw1qk26p1jsYNBt9WtZbCDHfq7U7Kwg51a
# DATA tV412MFWu11pVSzsYKlaaZQvHDtotqlB+H9vo/n6Gm6f2Lfegl2kzfG5t5mBUk293gipu4mCnMRvKcCwqlbiSgu0PiwsLrxgzu1u
# DATA G426QLLzbjL3PB92gFeTP3aYbJ1unENVbTohU8TIzQZ1K5g3VCxsYDay9uYCPaKrZa/iMm+vLKZkk1aC75P/Un/sGfd64uBctubm
# DATA 82SN2bI2yWxPOOCgAw464KADDjrgoAMOOuCgAw464KADDjrgoAMOvmDAQZvvJskWL4aQ0vioOKK/8/NG8VqpmKOZpfrpgItwR6Zs
# DATA GvN1Vw7J8EE3NLJr/Cu4dO0BAg69/+9/95pFfOuE4ajwAf03BG2Nwr21W3zlg633WUudz9HxQg0CoR8liAJPeSjCEpY5fIO4eK1D
# DATA 3Mt0vKCVIMQd8xQ+8bveso+ySeq8MJnAjxze8P79t/8vIrOQ9u1yqXhNrrK4J7oGBKlRZg4h5s52H3e2253pft7PdJ+UFHYVznrP
# DATA udjWY8LeRtMwTxS8d1DtbW2XpXCwp3o6/Nk5GnkRFLD5w+znzQBblAQ4LQEs66/VZ/XfZmqXVAR5TTc0ujavwfUYeJ2YfkgO+Iz2
# DATA PTghUbVYCqgXROOC9yCasPtJC75LBRTh8ulIjierws0c3w9SKaMRRBvjLp9FTkVz5hRuFsr5UQhTOTByO7CJLl/p5imdgrVakDOG
# DATA nDE0bwwt9KhO9MaJ3hxnRl0NMZx7Ul+ZaNGJDf7i47hlFHHuG+0GaobR3lCRv5SGmsJHjmlYaEPcooubRUkiCYBfhXtU43F4Qz7L
# DATA d4gODdyQfVu7ZYlmysbgr4dQnYF/LFWysXkw7LsQ1Q6H+9oM90VJgT6JSvqEW81q2Be7HUUWmj+uvpe353LP8pA/PQvwLisvTshd
# DATA ebCGn6RzVYgrd9AqqHTFthLgysODWMSa4ikEYwLIsQhkZYCWoiUSUcMD9kKJLJOYhzSu7cOL/GvIs4wHWfUiUSki2y9Ox7sAgjBU
# DATA OwLRqO+yoazPnEqjUbOD5cLOiwLQZuFNbJI0gSbHtJQDxgYsKHPG0AOWIPTZ+FenLrn7G5fcfTlgLla6Lrq3YYugIwyYDUDFsafU
# DATA vxMmfYUjVsdRLKEsOgzFx5I+ovZNRSCT1NuazwiPodoXxb1pP5wosMBYxSUZxZOzF1kmZZdXZmlvcsIy+8U6Wpnql6TMfgEBIuRj
# DATA K6YI2YAolibS6yha0GxPGFmUu9SJ42LcJWvE8LS64YFoTunBbSKS8LhTFne4pA+Y/sbMFdPouPRb0+Tw7KWVTdMzUFzvblxc7wYA
# DATA t/NiBvX1KY8q6YmWvmkM1OvtwR/+KDwUa78VQEHL68UDaViYHAw5NNaoG3pUUGPQwoDKAa+KHfDd6LHg4xiakBbmvPDb2Qstm7JL
# DATA K7R0FD5hmT1cXWZ6PFe9oigH4lpaXuKPwD58DAPUhBJhBfbFEcPyyG01TrA3zrvN5dtlfBd1QhAhw7gnlieOTXmjKR+eY/GEIdAu
# DATA 59DvpXG/+iVS2rRE3g2Vch2Gj4n6SREu5XxQqAcYaU5ibYhQX+zx8S60gEMRJBQwoGo13L/xzBoBwOzmoSxKtJGC0hX9u3NoM4sJ
# DATA OVUxXS5h7kwYkxfBz2YF4RxtztE272izq5TzsTkf2ykXG1f65C5IcFqm5DLTwwiIyg0b07jYniLU4ILIcxlPlt57AnufN1lj+anB
# DATA +2Z4Jqx+PwZ0loZiuivrUkqNOw51VtuQw3agvWUG3MXzArVrb7s9OBZwJwGkgDv13QLcLcXG+XJZg+OKG0PuZDcP3IX4IIwxoSBD
# DATA pZjzas6BqB5IvYc6hAWfXb3I2C9sa/cOsJDJ+4vqxdVePt/nRx6Gj9ETdayn6Jc1j1X4sTfp7kP7mUpxjZtwJaJOm6bYTUuW2uTZ
# DATA hdTZrruDHoXifUyW5zA8LNiSz0rXWToBOIQOYs/nlhaMFSxOb1gb0TRJme5YdabOguKE6RUP3BS0cceLQ4P7FvHYK3e/VtfmF6tt
# DATA Zx4DLqnAyqUi1zurhVMfNdXwS7Unt52tqdCbVjLsFIpWYc+Rhf9Yur4hxbEvU0VWzR5NxwC9y8J2nLB+qiWQvQFE7jkxnlOEHPUi
# DATA YXscdCcWQu4dfS1/9PezH46+OPotIHKzPy6i4/5lKf6NvnxDT3159PnRF7js0T/f0MWv+e+vAI6jK9/Ovjr6B4OEezL7RimkQ+Fr
# DATA BO1UGrIdJu7Km/psmQeeqTPe3wT7gXe3E8lZLBG9V/tKePbbHUfhsEMdCH87iMf9jrH+4fmejsR3CleCuM76h0zXjeHSFoooOw3S
# DATA BQrV8+Cp8DE1tM5ahNyrENBgrQmP/xaehOPIpTMC0ylcNkduedFcHEyuR9FhckEKp+b6qq8fB5O7E4gk+EUA5XjzFdmO9C+NCeK6
# DATA wmiOBuOAcpsV3bkD5STPAjZzhujcZF5lplPasFGTqYF0UGS56IrCC3w0vKHfZWt7bxpQo5iE1Le9FiWPcrB+6Ok7997zklGoSBk4
# DATA /k5pU6owU7aB4FqcbECbW15HV5s4S9vgVcHOLU+MQ8856+GCrAeNpTu10fBCuBAvz2C4IHthI3PhhNbC5RkLUkmXZYYxFK5mQ7sI
# DATA ip2VDQDNYZG4E47AoSJTxgzUJod4Nr8iW9rxYDBFd40FvLcwg2izw4IlRRLKl3Zoj/jjkB0U4v1DhiVqsz2N9FRkfL0bjfkUbZJs
# DATA TLgDSCtRvlkNE6MM2SeLcCx+DvVrl+bKER9w4B1B78Qf04jmcfLalIFxd1Lw7ut4ywEFBQubdwIv2C1yVkAjyIymBZPMkB/QxYF0
# DATA cI8yOWqL95jTPhR3De/lDIfM0cEJebQugMhUlaBcdcw7x7xzzLsLZN5tOHqd6mDXOrP80mca5+FRPe08wwHwHADPAfAcAM8B8BwA
# DATA zwHwHADPAfAcAM8B8BwAzwHwHADPAfAcAM8B8BwAzwHwHADPAfAcAM8B8BwAzwHwHADPAfAcAO/KAPBKfrlTLp0egFd+pgB4y1ag
# DATA N6LgWby4Uoqjk9Noab7X5xRKq41MdlWqzXo1nCOrlUpUAJU1ZDXr1c1Tv7pRapVq5dO/ulQ79avLjXqr0jn9q8vlU7+6VmqWK/XT
# DATA v7pSfGplXak/tbKuVp5aWdf8p1bWmXbdbFxmhmfa9clefdYMz7Trk736rBmeadcne/WZG1fxqZV1pl1fblln2vXllnWmXV9uWdvt
# DATA ulStXWaG2+36hK8+a4bb7fqErz5rhtvt+oSvPnPjKj61srbb9SWXtd2uL7ms7XZ9yWVtt+uyX7lUU6F56lefNcPtdn3CV581w+12
# DATA fcJXn7lxFZ9aWdvt+pLL2m7Xl1zWdru+lLK2XQ+loleul3rVWnG/Xn2TvmadDvVWrVppL32sUqnzY+Xa4mMVODrqJzHH1ATEgsv7
# DATA tUyQfqNcLi3GpFqseqVqtVcqDspVr9grFedyo1UNq636UiR741Q09XJKUxd/jkVTbxSDsFrL0tT9ZtkvVTM09Tm+OmjqrbDZ7qY0
# DATA 9WqpVqu0DE09aLa6QTGlqVf8artUvHCaOjuD8y3epG88nbLYrrHoqbe1IQ5r+5l5ILpZilu27KY3atR5gya2ZzITfXG3Yw1+VnkN
# DATA HwTbbFtGzdqWsRLoboW6nrUuxaWcllWz7KJrBB9L6AWd+OBGk37En6KnSvGzAr1qABfYiiXY0kJw6/MwDdBTW031/jVZtjK/jpbs
# DATA PlBrvbqGmWUAtRc09XTn5k4UZJe3i6th63ZJrXGHL6tr7ORmv7qDqjuouoOqO6i6g6o7qLqDqjuouoOqO6i6g6o7qPoLBlVPLUal
# DATA 3bC9Y+w7SrV3X7Q/UuGPm0Ks4i6bbeX+IePKRVQkP4g74a6gK+iibLNFo06vichEHjbIbqlarVX5KmZ5IpuW7Go2Ok+NFeJc/YZG
# DATA qQHpiBhcEBMIs+02JPBooGAj6S81eUE86SBkLkx8QTXntlFIaKgOt4u5WmUHxhEOqmxf/9UH6r8buz/9Mf4dczAfXt/LUblanHYu
# DATA W28RTg9Vgd1P94Nh1O8HN0q5UX9K0/7kRjkHybgb1c9+xVHhaayJy4caT/9gurcXJjIusgCZd//2OzcMNr4dRv1tvOHafPb8vOA3
# DATA mCb/RvSqQOtfZfmfVId3LhQJQARwaJKPIDQ/fhQJVN4vlHSQ6JwVSwSjggheQFNPhA75harOQBNvAnm+CZnLugaJkhAkWxSQnjMh
# DATA 1ZClq6+sM6c4g6PuCkv2UzPRgETanDwtPZ1W8p2bGFnguJrTyIHYh0oAlFxsyRuOsQwEP8llBTqcTp3TqTuJTt2cmItTrHOKdUs0
# DATA f1azLK6Kkp03GqOdsoZWNk5Gyu52VtJtbwppXAgzrdJuU2CLIXizUTtSQWN+x2qsWqyKabTzknRZtNaCHJ25r1e6dQ9DE3UtOuLi
# DATA DddyU7+UcVsppqXkK9jAMRPqgQEE6gbLOHlW0Z+wQL0El0DL15MxX091b0IsFlpTSm0OiC3PepJxnlC2ojiH0ManpEQwrjWHkI/8
# DATA xV2OTvgYEDWR9UJPZR6mkWqVUh+n+zVlF7HcXqp0q4ZGnf4HxpDytCEFxTrgfUSpmObDQj1RORSxjkXB+yVGzoVH2r0pdIu1/pgy
# DATA VwoeTxoyA63ggQWAKp7aXIYqnFoUZFxCoU96bvSxjFmJEGEGFdOrzFmCZF2O3FZdvOSI6tW5sZjcmMQjxTbguhKPWU0O6mfJdIQR
# DATA GluOoedMda0ddqz+fxI8ErgCrEK2ZzD5Gh2qQtWDS3AQHKYWlQxAEnv4qr2HITsyddwY7BpYphiDiO0hh+tWNFmXbH4/3vZxTJnW
# DATA wmAYcJ2jeYNO+NvwoHiWba9VAZkGldULFBoqi3ZRlLCwNeKSYym5oENdeGTINkpQTidAZOg0/ElPMFJBOc26YUBnkLYyY6ox1U6b
# DATA ciobqM/px4fs9Z2HrIky2PMvcJaOOs5AdQbqSQxUZ46+OOboSjPzigsr2wv8iwizfsZOlRZDf096PCDBVlEWavoI6/UoFNZVlV9+
# DATA ttREjwM6WFs5BDfHW2RuvUwd9HxL1cfRMpu8GsW5TV7qqFnQ52/L2sviMTFp/e0Ybil54+GwraOj1Jdu/WLhlBl78MnmWSHkbT3L
# DATA XzhdcxAwvZFGa2W/qmzGnlae5vzRxhgbbMvFm5VVpuWBmdcxHVm2pGFw0mAPe1RPFwzmK2tgZs1Ry8E3h6+YrwuvTiPU/EW9bakU
# DATA C8SuYwkfQ/XiHEVkHJLpErTI6laAj7n2jtOv0hQ0AbhXvvVgIMBvyk1DQ+bmxlq+gSIi72dnLSwDDur7KIxHfWqh7/O6B/IinX+w
# DATA mpkiLopMckYnPGs4TgJUXA16M9biPFKao6xKT0dXTf6MsY/Zgy5PxUyTGQZ2QsiMk7EkmKWorkqV9pqI3RuTEdmerI/YHV5v8BJY
# DATA /Ic6euqizKTZAvcCVCXOI+TkwZhVs+ODIU3Z6KdoADl0XVmXxuaOTPYWY/MCihQ7brKz4k9rxc9XOedndn7mMxvwK6cLF+dnNjzx
# DATA eR6HwapdSczXZfCX9cov/XD38Uj27fAqOJkyYTxNtK/1GJ5xGozp96xLBuDbOA7A7G8MNDZG//vcDSJiWYCxviFlLJtpwjxXWK2y
# DATA 4zfluF/NIFbr8DLN44+r70Wps9nGfvs1jOLFlPFaukkdvjFiQhnm229Erx6LmLaCyeaBvmjiWTmuWKon4Ezzqr+C/lFU5QL2hFB7
# DATA pUxYH2nzuIWd1ldS3vRx0S1vGlveyJF2YAPqGKjvmIsjdufYqPFJJ8sZl+8mdre9hCwmvUxjR3UDJvVdjUrmDmIc8pqF9kw/u4Bq
# DATA s1YgHXA/mA5pPoQFgWSSZVSb9HcAp2Gzi9cILMoQevYxyMxASEsvU/Bu4/J+RPaOvUjGllD4uK1WMzxZj1BHHbqKmokNHoEAbA4T
# DATA bFjjWQfP2MSI4rUKZSiNg0jRm8CSDkbSU8+VZ+pAUb1juokkk7GWe8QgeRa5yGmxSx7N4ZiWcJh4hW0exMRMq04cCj5Kzfw8cKIO
# DATA UMkoMxgZ2p4ovI8ZhY7nZD9vsyYLmD1Noja8PFFsIbNn/+3oy9mfjn4HqvXsu6Pfz76ffXX0Bw/sbPrh32ZPjv6wSM/+59kPs7/Q
# DATA ff84+/7oD3T37E/08F/p3i+Ofp/z6NMP9OQfZz8c/RYUbQQtJO0v6O8nsyfM0f6cHvlXugUk7T97dBd43b+nYJ9QsF/h6dnXFK0/
# DATA 85MUxNf09/fAch997ujaV39CSJ1YPAjzIMsJIktzp7ivalMzBQivz8vAvFp+T40QgbZpc4IEY+cUmXGjfqh4YYp2Rb3fWEPtmQ2W
# DATA Gq1rKdr38RD1QaFDZ2fme2n3cNnwbKtELo6YrWpVYs30+AJXzGT+7lYYpN31q/SFK2MrpLH+PFHZFC6zqyM9kqmtFQuTuheUlb1B
# DATA oZ07KftOL4ZOfQCIOY2pQ22/Ugaz20kRJbk3oXJb2AMuPl+yWKiT2g/7NxHXHm+TIvsusb1UQSK9od6ccpL6t9qCSVvT02JfHxt5
# DATA h712w/oZh3WNtz7ZaP5ieG4vcSQ/z4F8o3H8RMP4pYziUhNN0tPdvk+1qVwEoNqkUbaHrkoed97K48PlnJOdlJSGPZbKCCY9SUMX
# DATA GyF7smQrq880PQ+ETDvuHU56g7TArL2Qgc4NhSzGULwJkfrd2DPRFfCuZi5zbIaxJ61mOZy34N3mH1mgOxEyMSs6yxKW6lURUDKJ
# DATA R2Rt9RQFdxK0kGFywE6shzRVBpBN+dWOEtGn0FnahjPC8aUdX9rxpS+QL73RkLLRfGVDw/dybPfTmO7nYLk7kLQDSTuQtANJO5C0
# DATA A0k7kLQDSTuQtANJO5C0A0k7kLQDSTuQtANJO5C0A0k7kLQDSTuQtANJO5C0A0k7kLQDSTuQtANJXxmQdKVUDqrVU4Kku+VusVt9
# DATA hkDSZsV5I3q0nR9wsVarvVqxtF8uF9+k77+ez8ew2lyCt2p4fqPSq1Zq+w3grRrZx9p+p97x5x8b+JWqV6JHy8W8X/dKZfrglRv5
# DATA SsUr0//pt3q+4VXKHuBZfr7c4Gsl3F71yk2v7ONuXC56Ta/SyJd8+628EzLLtip3qkGtuIxttaRuVBGf+r5fmge0tWotv9VeFkpl
# DATA AcZnU9LKWWSwhGsBvGpp9S1nSeZhUK23FmJYKtXOHsOSX05jWC2fcwybzXOIYaOWxrBeO98Yluuls8ewzE3igkq5Qo3kzDGslEsX
# DATA V8pVv3H2GFaL1Ysr5WrTP4cY1hvnXMonAenJIKRBejKeWSC9ZqXql5tZkN48No+vBPMgvW6nGVZTkF4tqIb1hgHpteutDs3RDUiv
# DATA SdZxuXHhID3e/plfZ90XynN8us+shxZZdBmXkN/Iznp0JrCNBZct5T02PW7nS51wbycT8hyh742QxvUoyEnc553fZXZ9y5I3w/nm
# DATA 1+9VyDxZ23RNraDNd/bnlq2kIxhPbzzKWO7GsYAjBtoXjo1h+RMuAVWWOaDZD2eFp7xgi3g+VZuypYHCsLwSdSyvLN8OtfCKAmJN
# DATA Nqs1yycTVTcGu4TJKq62m6uhe2kJ5+wyWTOLWKxtKrlWNVLO7vWFw1MB1PqV06i0oE42H3UQQAcBdBBABwF0EEAHAXQQQAcBdBBA
# DATA BwF0EEAHAXzBIICoC2qiuMvWaS7Aoc8cJHzHOZZhK96U/ODTYbtSW6LO/7KLH/OoLTc5EBGP2FXDm/pKcftVMVfKVXI16iOj7nwP
# DATA qW7b2dGPm7tv8utMRdwe5iLw34a629tVT1i93s7N4dpcAkBOj1hp/NR7ZJR8vHvrsX6D9GR0Rdm5j1V3Rv+BXmfPMUY4Ora982km
# DATA J2/yIWBtK3KG7sylarh7ixLExy9hjPK8Hc2Pz8EhCQU5+akwfxQ090oKgrfD5lx2GvrBljrvh44irZW7NOqyhKycMqb6KAy8+3Lo
# DATA GEkYUQfLmDuTsAlbvEDu/Vi9fUcs/+Vlc0xKJvHeXj+TklxE7Ry1SJLEgf4K3z80RaCAivEu10pt+ydt6DwiuTu5vcxPb9Akgip2
# DATA TENWSBkzbB9KofFr6G3FV/xG8Ua5XLy5V9ije2Es/hI33GajfhunFnIqQNmGjss7+u7w8SgeQrAt6N8PBqOHcfbZor/47LVCsYYI
# DATA UUKGVETbewhMf5G7oaQXDXllE3eyB2pbPsWj7WUh1qmYpADvSWayYCLgjtv4cM1nZmPc9RpcpJx4/cvPGje5Lu5aExmUdK5cxAqc
# DATA ACDhRom5rn2m5iSsjK8RjLo6fJrW/Zuqanym2wBPgSfYbsRFePvO7kE0pIlVgU+Vc718PPnNb9TFg7D1KJrYP0lvcWdn0qNx2rs7
# DATA HnPtliPp1jiN9HEWST34zW8wH7x9hyIUHAQRzf44+9BPDzBOLqnMJ2xF8chqRNI/SkO5+RnP9u08kTKSOGfNi8Xj6yJ6JAo8kD6U
# DATA U9yt0AtpmqbbJvU7Ziq7pKvj83FRn6Z1mU4PRWYekyFvx4olBapKYUmQWOOnR0xQ1nOcta9Iq5dgxKdmDtU6LRunZbNMyyZ70NqJ
# DATA 2jhRm01FbVYKkF+U2M1drLvw6Aq1iWFoy7Zo4ZunJ6B2GSrjYgrQ5Yf44G2jOJLrg2g4nYTH6VjrZ03nZC4YyWWlGj4vCS17Q5Qm
# DATA dGmdhLU+5kvR5uO6UIw/RJfF+R2zcAaVDi+g9WSliYuTApD7sxlj1pOsnDA/slnKS9aSNzwFKvKd2YzQHpw0K8ytadL5QX9O3Xr9
# DATA u/zN3+VnsxkPlk70rtLm7ypl3sUPlk/0rvLm7ypn3sUPVk70rsrm76osSK3fqp7oXdXN31XNvIsfrJ3oXbXN31XLvIsfrJ/oXfXN
# DATA 31Vf0H+/1TDv0voqpg2vVFe3p6/PgZi6HioE6aKViKzRhvq+R4JWwtEZmspJByYjJGYPwCbzJH0AqaVxpsuTEPycV855VR6O6qBo
# DATA hUMWUvWwg4CDFqDwwJDArIjRQLXcf+qhf2WYgSX7ZbztqaoUDVOYN2hFMAyCCFOsxpPrgW0gZf7siwk5aKubOq2fOrmZ0vM5Uzop
# DATA iPWpy4Ly5q50n9dFIDwt+c1z5nba4qVLYZ0rcbKsIcgnD01LFS4KZMbXYGWvgDjqMyIWuKG8uZfuHNTGlXgt9XxZTuxQ7tBkGiqa
# DATA UEkyhtZtpdAajFnkCo5RMobwNJlVZF8x/5TXXkSsdSTTeN7aBR1GzNN5V1MOD6iCSpUbeUJPhRT16R372IkoVKA9sMlYfpJezowc
# DATA 6PJpMfST5yLMPtaMnNOOvUzJ9KdjKWWqpTOWnLG0zFjKdFXOzfzCu5lXGllPX1Nd13yqzgHLSh/CAzCk+3gzUqqxPhqjaUIGeK6R
# DATA 7U1pfsyu5nGoNLAX5L2puRgFcEsZPFZTfK5Dc47ljNWwKKJu7qNxVTdjHpGodI2+MobNuNv1gv046vDq5zCOEnaJj7WmtnQHKXg8
# DATA TZhWdCt4D2iI9roUmoioJ7xOKkeJMfj2JS4J719EIIdGC5x6lmkroUY/nYjhxjJyYH53NBEOMS547yidbW8QtcfxqMcOGIWPC4M2
# DATA u+XxPOUAdKvRfS33xKfunoBtjaFSg9eZ8iCciBmRpNLP/RgbWSag+coGvFHAUEOr29MAvYJ3G5lJQUejkQJvIwh2yd30sLCNq4ze
# DATA DuQuu8w9nJFAXzxE7mj0u6SbU+Ud0Nt4ZXxN8t4NYNcIt3gvNqrzuMrmFpUEzGIpYI2dp1KXSj6JB/F4HB8ofW+p/rxKrouGq74n
# DATA mTjEvs542oYGDGPQxXeVHuJN0yYMdwNNp6LCwKcoy+vS8zrL87NnDAs8C4CcPll0PAUJYS2KBaoU4WMMUhMewnpkMtiGJbVJTBrY
# DATA 1EvENKTbuzihjqZgxkGpDsAhCiYAL3oUMnweNY+ycSCFxORpsiz3UJX7INFTZKZDDMxYU4pHyXwixZ46jhT0qtRzXrlCfCRHJRem
# DATA 8x5hRJsHm8xGWqvXzWvHMYa5lV7ldU7k7EKJKYU1mZf6lfmVZ3ytL6+lX6RZmcZ3vq/h5RJpNCkLS5gF3IjO9228YHKfS9ZU1gk6
# DATA HasTRks537fy0gn2fa9umNkXXp/2z+iLf35nPynikt7WieNxYvMt/2X2w9HfA0h59DvmTn7BhMvPj/4w+x8gSs6ezL5ZBFz+CxMs
# DATA gaf83Jt9i38YZvnt7MnR33uMvvz86B/pz5dCuFQB04sYa/k9Bf7N7C+aXslgTLrtW1Auvzn6J/rtzw5hefXnbQ9kpjWOYSSxKYxF
# DATA o3i615swI0dkptXw2o8mUNeQU8RmIjYdatuFTCmMegHDW2XAZwsmkZkbMCgwCwM+g7qWX/mAd1xQXxj1vY/JYmQjypEs0zmc7gUu
# DATA G2O5tGAuDmjJ9TKx5o+6mgryKHszKqu59Z6quRjezpNmScYqCymoNUzZa0JNYuRIlhuU1rmDLG+rrVV9ah6H+YOg/yglNZFZDd4O
# DATA 8D8qWbB12wGOG9EoO4Y8m8LrBB2MEAYaNQxDMvKxAE/18pDnBoqChPPzowWS5TE1b7VZsqw5PS2i5TGJcDxLN8afZYzXMMvTDu0v
# DATA hGv20ob1ixnVNxrUTzKmX8KQLvVySQ6YAf0ptp+LIFwuSapH81D6xOy5QC2TSnIRyxyvcwbI9qiNcRYp5uQuizJvfFYPj2MBBUrf
# DATA 1MK6Occ34LgNM6i9TeCWGUc3oqSSYbQ/2d2NrX7eAc2xsQYsygeJUAG995LUhJKRnyw37PLuUswiGAKCJoyGvLZkaJewdiJ5gfIM
# DATA o9B4Ieu2hYZUvtVOSGPkICKz4aAXciwCj00T3mDXDR3t0tEuHe3yAmmXmwwxG01pNrKJL9u8P411f2bj3iEvHfLSIS8d8tIhLx3y
# DATA 0iEvHfLSIS8d8tIhLx3y0iEvHfLSIS8d8tIhLx3y0iEvHfLSIS8d8tIhLx3y0iEvHfLSIS8d8vLKIC9LlUpQrZ0WedkIm63uM4S8
# DATA XLLyfFL4ZaXkVWo1j/LN88vFvl+sen69+Hal3vDqjX6pUfLKjTmuJd3bWsRhDvxm2StRRlf9fIP+bnrNWr5Szft+vkThV3/9TsWn
# DATA sBvVfq2c94t1r1H3/FI9X6VbKvkyvb6ZL1Xz5fpcmVTDequzyAcsU7Trn/jVYr5a9EoN3ytOKuWGV9yvN96slLNh1NqNTr20GEaj
# DATA 4lUrxU/ypWI936BIlSp5n/KCYlRFTPON+jFkTRO5BY6e35DXtaMxZkttLv4aR8Jrc9H6UnPHAirMxLdTbVQqlVPQ8rj+alqeNAWL
# DATA lteqVcOyvwEtr9YJM7S8sN6pNlspLa/arcG2NrS8cqvSKKW0vEa94vvhhdPyuNrn1xsG7N2f801TUeHs5WdWANo2yLDTJNGLODeV
# DATA r4v+P/yhFn7zuDWE5cbOKvibFcvjKXw2ZE8ePBlkr7II2UuDOQFkTzsgV+aRndMqQxXGTtU/22NUYjuNjQEziK3YRqDHbrXAVVzN
# DATA vkvzNWdn1Rpz4picMEQ7B59z8DkHn3PwOQefc/A5B59z8DkHn3PwOQefc/C5Fwg+x2nDaYS8tnkoja+sG9AYQSQ5xHJDS/tTz9DH
# DATA 0Bv0d29t9xf4TirFO7oje4WCefyhTGt+5eHDzrV+tpJxzd8pfBxHQwrgA/oPfKibxrz8YEsfO0/jUpg8Rr5+sPXawol0FcA1fNak
# DATA qDtmh4IOVYOfNFvJKYS7g9VrDla7A9UvyIHqk+qFP92D1uyXTF1piziifkYLcy+OOzhb7LGf0ByzZZIEAlmjs/20z2c/C2cU+e9z
# DATA 1mpfdpD8vFXbl5/LX6rfvsEx+dRPa/TDQxGoQ2lr2UlVOYzGzMOQopDEgxBCMHy0Vqoan4BX7jcmsohuYPZ8eXpyPAcZZLI108bO
# DATA c0bomcIDHHe7cEzrA82ie4jAparxK+YPn59ERHyhmsiB3CC1Tp6OWM3TOM1qnncGlTOolqjRpRXKCdY4wZrT2lEr7bWLEbLhPl03
# DATA A7KkRLuCNTB68STeGwejniUq/tR0084BYEnj8mtKhsYavU6oWSzGAAI5R8FiNfbrwXwQjDhzrDF/mfLtuagWv8/y3tI3Um2EQgp6
# DATA vgsQLn4dtjq/aOiFjykfvWR47vLBLFr81jCZ9oOJqJcfquQdIKEj6sS7HvV3/f5FyBZPWVNporkzU9YAn2sN5/veqihPQ+K744kI
# DATA vR7naPg733cx/fFeOE5YigkrVcy3F1kYZhvlg4gM+OmIGmR4zmrU9bQTnbOgqTgD8GCFASIG9zlLRM+xJtNpmQSZdUzSQ1oryBsc
# DATA GvNDehuDo0wBkLaiulkOShXlMTmw649qQoep+pQMaHLiKFkhLdUGYFHrSlm6VFAFYnEp7wEEvsOhx+CVYZsKSstPdRX1gPI+ZxSy
# DATA YtU7a0lTLDwdaq0knhGNp60WRPK5XJhJjGoS9xlfLOOAaByNpxDy8nSmGR0v5d4M5QVmsTtQuqmboR6fn+mHZVC4CYibgCxMQLIW
# DATA ppuCuClIdgqycmLxtLU0Fa+DmRa9YMSw4QAzDFscOwmV7p6WgpwTi2TUjlaHVOijUCYzls7jxBaAxFjZPwA/aSq4kHmJR2mxU2rK
# DATA 1HdRKeyHS5QeN1Xb5NSObr3OS5tpvFuH6eyIucutadTvGC0+FRl2NC66jdXhUQtAr9HbstrPwCp8UhaWsoD0jyk821xhFYEes2K4
# DATA Z5PFWdm9QkO3lZQsBFy912whgFWqPr8sGyPUy607TM9qP/VyzD1savhhDR5jLDUbdR/blrFy5M7fThNUdZjhDf60+s52Pxq0OKL4
# DATA sPo+6phjbMqiO+/Kx/Te65K2W3OYcm1rymq8bWpiRFljaGZKF5uBpdmrM9Kp5RyMO2Z6ypsfZKKq8jGbD3NgLt5JbboD2VkgE9sp
# DATA 317xHg1MMubjbTIVypHlW/cjZjV1QoYJUWsti5dgECeT/qGCX+InWIlGip3XaoTXFQ0nMgSGIoeJXZJJL1Z6ooFAz7V4LAPFh0Zq
# DATA llouT4u1e1tJYXqwzJR1qA5qXW4G1k6Qge/TnLjPvvto3KbpYpqFmKNSxwAUl93RqVkOPCXULXystuhQT3aHVwnYNua9lTDbB3EL
# DATA j1DvF0qdpqJ4lMiimaKAcVmcR3ZZreSE+dVcm1+myUmG/QKSn9Qu9kKTVfAm8D3ZPDIILsnIgvc+jZk5j1XyIjLCDpX/SUHEqDsX
# DATA SpzsVhF3mObM07DBGLewcx5ZZTqeE2ZUfW1GqV5MsulN+HHEnI+GVq3iV1OFOKBYJuyICcZ9tXqqfTNwImAbXACtWlnp4mk2fob3
# DATA b+8w9ReGWALEnnwh5wI4xn0et0NI6jK6gm96qm2yeoI2+TZAdOjTqN3lKdF5gVyZ2mZfpuYm1DqVkdbKWxgkh1jc00Q4eoRsfpEe
# DATA 5vwUWyQBxsuakT/NCuaXNq9hb8dUxDRG9sNDdhOkdaxPv6QWjvLuisOPZrfUBNkTlxpryBDq4dlhpRdR1aKoWFtQB8aJnFjVUbJW
# DATA xAUFGuE4ai/Nt+xALHvr7IHYXJFsuPVurHfBaeVpNsHU7jQ4RVRJKkq0zu/CcQyx58UBkbLERuEEaF4bJfZ/CUjMm/1p9pXHWC/Q
# DATA v/5y9J9nX83+MnuyiBH7f2bfzL7Nz74DAOzotwCQ/RW4sKMv6Pq/zb6nv7+mv3+Y/XH2g3f0pYSOoJ8AOvbV7Luj38++PfqS/v0D
# DATA 3gQWGb2ZwviKQvhKg8n+MvvK0cSeAQr0UFZ+sI+nrVTqUwr0KIxHzG9kwDoP7dT2xEDsxFA+Z28jBhrLJa3EcPku9NGpsDq/gXqQ
# DATA SCTk2Xm8lir2BswlZrcPDx1OzPahqI7gsmli2QK5WIxYNLTWcO/qWqp/WWSJDSc4BGj6WHyVkS4cnydPLJgIoqAXJDScwoIlSzfu
# DATA dh1ObNNSO3em2J2g38aqYygLYIcpoDoY8E57XgLp8zqJ18VUwmMuHMv9mVUOkHQHg5AnvxhLeB0x+nXI9A2vE4WTJRixYyvdausk
# DATA 05aeHkPs2BQ4jpgb3c9jdNc8sRMP6i/EoshlDejnPJ5vvBhyotH8kgZzqZF2HqTbrZ5+07kIlJidVnEMqx0cvZiew+JDNqFIgYml
# DATA LiwsEq1J+ltgsPdHiVCVOGmTIHmk9qogAtEQJ8dwjE9lyWYoMQCMZKjeB69LwZo6KdlJqo0M621tEwA+FWOjHWwCrG1FZCAssQum
# DATA 0F2IJsvsAWUNMPgIdgBWr5JHFJiJRwTnONcmql997NLGHrLpZBxJmcXDdjgeJo4j5jhijiN2wRyxjUaaDU9gbGgcX5qRfzrf4zmY
# DATA +I4m5mhijibmaGKOJuZoYo4m5mhijibmaGKOJuZoYo4m5mhijibmaGKOJuZoYo4m5mhijibmaGKOJuZoYo4m5mhijibmaGJXhybW
# DATA rpYWSVeb0sS63UrYeIZoYvay80kxYn617JWb9U/y5WLep/ypl/N+tdbPV4DV8j/x/XK+6vmVkucXS169lK97uAt3+A1gwLJZ1+k2
# DATA m/XuAmEMgK9KsemV6B2Vuldp5pt0oeQ1agiy6lWB8fJ8hN3E68rNbLDVWqPT6C4Bc5WLFpir1KwaMJdfzNaHVqVeCZcEUK1YAZQt
# DATA sldjsUpUlpHBSvWTPm/lS7lc98qUD6Wq18jTX74/KFV8yiMPmVvkLF6dELsU6c5Ktdqr1htzpDPzwALprHYKThm3DMMp40Zmccqo
# DATA HtXrwQacsqBbznDKuqVOvV2zOGXNWreecso6jXalVUk5ZaVGrVyrXzinbBROjqWUYXzR922A+bIcZWV2kxUavDyGIW1nkQRmQtaY
# DATA s8xMt1L9mVelP6UqOx0zaC7JUQlBRXgzp5pKlXGslcx0d+7tpQr7AtmNN2fbiOdpDcJLpyuXid+aITxzm3aBOWSXQ3Y5ZJdDdjlk
# DATA l0N2OWSXQ3Y5ZJdDdjlkl0N2vWDILmVxWByuTnCY7L4TTHqFbj+miQ3Mvg+2cBiLUv9zmDTX1TU+H4WL8pWmWTBUqdWw9fnB1u0R
# DATA TfAew0UZ9g8pN64h6GuUK92pyIXx8bCupXOlzlrxKhJIWUBq6cNcgTqcBQ0yBCnHbgI+pI0DKuYMluj9OcqWO3Z80mPH7rjx83rc
# DATA +DR4rStwDJndd9rftZ6yJQJWJt5Ljyov4WtdlcPLz9QZvosAbmWPW58zaWuuMpwWsWU5UtND5CqnUywI5BlFQF6prnB29cq3XucJ
# DATA PuvKaR06rj4QCh0qvTk5CGuqz0FAT7TiA5x2Dvemfcj3adm5AeRE4y7U8DvTMVfQYDzQ0vfqTDy/W0fgNtnWERm/vG1WR0FTwih7
# DATA ulgkbbEW5wR+Io83p4hlgqXWPqcNenbcFnCishXixR2yyabjlhGefEGOelphOLvK2VVrxNrsyuV0XZyuy0kNqjW4rYvRe/nbYXyA
# DATA 7l8UB1rBnmisQXJDDWz+5cuJnQNdi1cg1A4QfS2jDc8Tfbr63hB6C6GSYTFuMW/70d7OHAloyOtAKWhHBWG6Kf09g0OiRFOXDD2Z
# DATA QcTytsUC+mzqWWRLjhhH2MuZ/rhCzl78EAD62IItI2xxpcF++9j46ufTflVfSCFcjeKyONsxxnYdO8prIsyeEqY0wV2d6tggo46J
# DATA q3rURFV/z+DC1sbTXxPLOYKSWl9Ca1VOF1Ej56puUZJQqW69LHtNVTzVGqOt5Ztekt4l2pcU0PirmK3XJYizUaAsZpPVvm3hI6VP
# DATA rxAvAZq90Qe8C9eT3YC5QbNWSvg4EhUXHu7Q42gX1CdT6oWgVZ5M9/ZC9kADGMErE6qDiMfAWACqxKrSGIU50CEAFX1N4xIGGvvG
# DATA VbuDgAqZ8lP2x1PRQA8GCsHBnmHEQoEKxmkiI3kn6rJ0ykT0h1jZ2VNbeUMTH5GjhzQRR2OJOlEqScSyyvA0IjJeMKI6hwFuU7bT
# DATA c2LsZkYwZ+46c3elubtg2jiL11m8q03YK6JweIfV96BZ3MUgEw1Zxmw530nzZVMpwHE4iBjRkVuluve6MAUXhhsWNtubRh3gDNOB
# DATA kUKj9tqZAkDIw9u8CZyFJiwIHJr7aFw3TFPte+Kh/j3mBGA8G8c0dAQTPeayHT6gBj6FCaXsgGBvHGp85eKQqfQPKaQODdUmOXBV
# DATA LQycLA0IcRn2HIWsCecFE1RoivBNm9quyZDhY94ehXdEgBpQrq+YEYjEW7zP+5sUg1Pzc0ea4YWNnAIKeRyO2xH2O2YgqJLhXDAs
# DATA 2mcJFSovWcF7A5wt7kbZm8bQrh5sLr6LASYgVsJd93Y44X6WkwHTJpjM+dtwcM1E1uPDDWCfrEvjbS1Hafp7ncj3MWvT7B3V90Nl
# DATA MieaexpMhEew/kgF3U9yTMdIDLVTG11iJr2LwNBTHsIEUxsteWQZ85DUgqUddqJ2ICWo8JnIyoWabmHOwsc05vUP16XyXT5SbMwv
# DATA xpfodN7mnZ7qkMh0nIMnmRXGB7r4efqoSDkR4CfKfB1CiU+Jf1qMNE5SVqmy4D0Iw0dMCYFblnkeyEu+VVULrViZ4cuw/1S4IVBb
# DATA hINYO4qDhCe1wd4wTqJkgczBhthxOt8PY+qYOD/TLohbzYlJ0ezT1mPQuXCiLTe3agxwb7MT+wLI0O+g+up9MNRcA1Rd0X/X05QL
# DATA oETfyTjL0WapvIUuewGk6LejCc/KxtRtQQhSoJCKWcM9pwhMXgAs+l5f3okOklObNi6eZnUuABR9mzog3eLRS3WMvi4XKbxF4845
# DATA s5Of9/mbxcWhpyaJjcX5r4DgzL6ffXX029n3R7+bfeMdfQ5EDX39hi4/OfrDIhnnXxh1868MtcnePfszU3I8+umL2dezb47+SYXy
# DATA X8DFoWs/HP09nqBX/YF++Qu98M/e0T9kSDsWTMehcZ4BsjCD2Yx2rTCy4PkF0iMn21CFC9zlbusAUO4DZVHthawY/AgOZ8EJTzQr
# DATA kSGjPIiCIbjXX0/AeTsMuvwWh7/JzDG5vV82/cYqjItD30jS0m6R606X52Hzt2LkMDfyVG/cO5z0BueJu+FNtjTt6aHGd3hGAOQe
# DATA b8XE7Q57c2yJnTvvBpPcuIU5Jtcz7bHGThE1Heb+pR+MB2ppKp18Rom4ohf2UIt+Otu2Mpeg0qJeDNM6Ml3g4F7A36yvf6uNj7Qd
# DATA PS3szfqYO+KNG7RPMGhrsM3JxuoXwxd8OeP0eQ7TG43Smw/SFz9GS/UziTYD8uW1hYsg1Zj0CCE5mU+I3n+RbmJge6IXDzQMxioT
# DATA menSgIbBLuhwQpmCbogUiWIst+PpWNgU6fiqEy5H2eklyCsOfjNujZriZ8bgwDjX9ehtxu2EbuxM+6HeEslLWPAqeskobEdhkjPx
# DATA T9nFytHaj8T1GlJnG3TDyWHGFajSwThdxkQzCrgticomyAFqHKDGAWrOH1Bz/MCx0ZxjE/v1cuzv05jfZ7W+HYzGwWgcjMbBaByM
# DATA xsFoHIzGwWgcjMbBaByMxsFoHIzGwWgcjMbBaByMxsFoHIzGwWgcjMbBaByMxsFoHIzGwWgcjMbBaK4OjKZcCcud08Jo/G71mYLR
# DATA mOXmk5JoyqWGV64Ue4yfKVU8v1J+s1wtZbOj3W0Uq4v8kwoloFyp/9Ivlef5J5Vqu9JYxj/hUsoGU242vVKl9B/9ZskrlYr0p+41
# DATA /U/8asNreH695PlVn95V9krN8iclv5b3y1SGIOZU8n6NbsnTN7qpQjf59EDlP5aa9GjJK1MI5cYnPrzIFa9C95RrmXRVwkazVlwE
# DATA xEiE8mTC532/MfArlC94Ua0IPM9cWtvNTjNoL0urQs9QKUZkfih2TaVYTdk1lWbRqsAV+XK4pDZ32mGt3T0FO4YrsmHHcJuw2DGV
# DATA Uj2olo9lx7S6nW4tw46h+DTaLYsdU641OSBhx1An0QxCix1TrbbKlQtnx/SpFRwLj4HT6LP0VkN5sTguKnWLjj127pXo38bPbHO7
# DATA zuZDGuTxSBqbN8Ob7WRv8bJYGNdVYcn6KVlYHpYqvZr8yYTmKYvGAGV4FDW9f4ZcI0U8l2IKE5aRV5U/xjUqyW7AuLL9Ob61xqOC
# DATA qFOG+fRH/astTLZeeUBcSavZoCyzWZedYy/NiJUBOaiNg9o4qI2D2jiojYPaOKiNg9o4qI2D2jiojYPavGBQG20QammfrZ1X1o1m
# DATA DL/RvT6fulCP5dAHLu1aPZUyq1Lt3op077XLJvHOTbTzD7bupGpeOKxiybkMKYeVpgumr1lmjTn54M4Nu3PD1skXd3rYnR4+7vTw
# DATA Sq3JCzlV/CpqLpTm0sDNyeKnqj9xDnrp0JrDmw/C8BGfcJQ2e0qtuXRsOT+1uTDsK1XulqySUIZo9UHl6L4A2Tl93liB20ZUqp0x
# DATA tOc8miOF/cML0Jx7a4hDzRPpYROllA17uZsKVF+A+NxDdn2pNJIJonpzqhM0duShft25AN25+3KUGD5AMuVUkg1c4ELKlbXn3sVZ
# DATA 68AI0KHlyQgHk4XMS+yFmo7Dc1afUx4YIx2fajJmlAHSw606IebULGUYuoBJpgexJOpTUXiRgIeE6txhfe6NCqm6Zmd8qDM6RTUE
# DATA /QNwCwchS8jjFixUkaHR7xe8t6OuaQ454B76i21RqagOEZWx16MfxyEWrPqH8iR3LwdBItHRRCGlVst1UFTe0djgzRXtappUYIl9
# DATA XwVArYOiKfWlB9/gWJ2Ih04mPdqlIWWVZIDOFX3cn7rJIU6+8zYDGk9YCoBG6nmJn7mR6n6I44DqFLdMWuUOGXeOl41/xk8eO+Sk
# DATA s99T+91Z7M+dxX5SpORT1AHixXyzEL2eI/l6xPLnCo4C0fOhx3t510AkL1k+6MrLaVwEHzIVOTpvOKQtB3VaMqS1SUFPm+7jWJWp
# DATA DjLxY+EUJTxVmitI7GqQUlS7G0FsfHUsD4MGgC10Gtp42+tPB9EwntIU0dhEQ6rkMURsRmG/D2l3jKE9pbhO9tew4P2iJXL7ZJhg
# DATA 0zW0lHpkkirMAfNs9NvtaLwBA43v4sToWLwLu4iCoNhR5aVaY5ldbPLx+ZGQtyEcJtBSDxKWUJcWojWeB5CwHq97P7uhvcy735AW
# DATA lJB5mfBSdMF7J04m2v4TcSFm/+hY30QGSfsCewnKN9RfwzaAsD11I1TVWTZkPibPu0iM1TM4W83ZavbI4JytL66zdTVz8mlKOL7D
# DATA i5W6PisBNj56bUEpIa3HcIR9aLdJ+0mdNzl2IzBgkp1o2nFY8O6lYoA4hSMqbQbtw2XIToPA0g9knyb7DrpR20tout82npUWbyVL
# DATA NQNFc3FDDUhOsTg+0sYva32IyTAYjzVPiA+X4D3w+iwxEtUZx0XapVrnRiXlT8pPpjxZ+scUiGiucI4DOxJyOPK0cj/F/b6VgqUE
# DATA SLN4ztVEPr8sWwLUy607TEdpP/VyzB1m6r7D6jNGzH5fL41G8IfGypqbv53sBm5V8cHqe/bY7GFkFn9afWeL7TTWyB6LlaLvvC6p
# DATA SvNBxmPtLZQVaNvPh6Fhjatwrc1oeT6Dccc44XnBX9zxKgetHJgDSfHOYNP6ZSmdq9B4yjlx2yRgPsaSlyM22O5AxDEaQ8gU9T41
# DATA W2Gv5ZUmZ04kRvOYmWkNUhrGBnEnZD/+BPYsDD9twQlKyXYmwgFppDpDFhrSRvbE+zUNuAXbv7qhL9Uz2+TY0sgmxWSNljAD4BXL
# DATA 3dyI6BnL6Tpvy56oeNLKd8ISerC6hHQ1lkJ6MGIfbLaEqBlzRyIed2BfoJXZI/tH3KCBJ3VdWf0WO9CsgeB5WQURqdUY6qOYcqB0
# DATA sYNRWSlnLxs7BVe/YO5tWjD3gnGfRWWD/kAXzIO4yzDWIY1qrJl6gEkejaB72blZwbu9H0eYGVPeG7d+znZ9c6mMqH/B5KyjZomY
# DATA Hp65POyIX1p5pH3vCcvjb1aXh+7FpTz+hgyWhY5s2m5P+6wmi0VAdZJQNQ49WVUsPeqleCUB57FpyCh4b1LrOsxREZIZEkd9UTke
# DATA cC8WDwYi/0zGxUBYYvRThBw068VnL6g0RVe/mO5vWkz3p63WfH/2KotYq94sHH4cH6Y9mBbjKnjvRzTd7Uypo9+TpSgjn6xXhVIL
# DATA D0xtyqt2MBU63pnLwo721e/EXt+0E3s1Gnd4x8AQDiBqHEOr8fRE8bo3HUSdPBYKWWJclQePOgkb9pAWmsAyfz/QXOp0nd/m7aGE
# DATA TW9HIZHxpLZNQAsZ7qEzl9Nigk5VWln7T7Yx2vafuSJ5f+vdWG841BrcYvKLxc1L/wy1DGjGguzQpawWTi+GifZMe7xSFlrSi8MM
# DATA Cu3/mP3r0Zezr49+D1YZMGb0+YvZN7N/m31Pf3/NeLQ/eww7ezL77uj3i2C0/8oYta9m39Gzf/ToLw5w9iRHIc7+RN8YfUb/+2H2
# DATA jXmJTVKjm/4y+wafFEft30BFw/vlvT/M/nr0O0dFewag3GabA295jScHGrtqyNwQLxbyao5nRrzNKoSJp1kAgIbCncAyMtQBCJwB
# DATA HegIdANFdKV6PJ7wnjE815UlLOMUgKdjLTkNyvJoCmLnO3ya7evjLuKy6WnzBXJxCDUaLYJ+vJcivniHIb98nsN9vRul3fTr0cTC
# DATA d5wfQw2mtDq3gRoaywjO2eDwaceX1rnz094RDLjXIuMCO7po3t+jccdML3PayEpiHIZCRsKQRTLR3ak9rZjfKNL4Y6ikhGnnxDpf
# DATA ObKpZDlyHLJnkQmz+pjAgIpI8BoYrCYLbLX19XK1ETPXyp4WYG199B1gzY3/5zz+awjbKYb9F2J573KG/HMf8Tca8E8w3l/8cC8V
# DATA MZt0M8pfreZzEdy2bMJ5kOQMMdAxk+rWIULKyRnG8VReJXGdCNApGQRY+DJLb570S60wgUsrHGNpkhNNA3V6bEFFrxN1DduNkn3o
# DATA KZLJhsy2sTLXeFsNjqyQQcF+ibD9CGOTQpNxHRPuFZ8a5p1AQpuLEt5DlUyExsVLs2EyEVMB+ZJaDjcVxQz0rMmUQhgEw2kXn8e2
# DATA kaA8r/ATsE0zPszHQ4dsc8g2h2y7QGTbBqPLRhOdTUziS7TrT2PWn9Wqd+A2B25z4DYHbnPgNgduc+A2B25z4DYHbnPgNgduc+A2
# DATA B25z4DYHbnPgNgduc+A2B25z4DYHbnPgNgduc+A2B25z4DYHbrsy4Da/Wm6Xi6cFt1W7tbD7DIHbsmvOJ6W3ka3qlSuNT2rVfLnm
# DATA Ncp5v1zq0z+lkteoen6Rfil7fok+1fKlcr/W9Ko1r1n0SvVPyhW66pWrXqX0pu83P8k38uW6V/Lz1bksDZvdUqc1Bz3z65VaubIM
# DATA etZcLLlS0asUq71qvbRfrr1JX7MvMGFlKWwlSkGpVvXqft5vDPKVuldpePVi3q/Tl4pXqXm1Bn3ZOGJ+eSFmVR+QuPon+TIVah55
# DATA UXuHAkBs+2W6kKHF8U7O7MvCbr22AnOnKnA7GvMJu8dS6Usp+s2vM0iOVQ1q2RZggqUAYNh48nQRWevJw41Gttp3u/xd978sh8ri
# DATA r+UG1RsK44TYOG5GGhsnLdLCxoXVRqVazWLj6KZKqZbBxs2B5AQb1+w0U2xcpV2rVuspNq7Tbre6KTau2Sk3i+GFY+PQ/o7HxpW1
# DATA USAmgX5mBT8OyZzzL1Z/5lXoT5n+1Ko/s4OY48W9NaCpxCSHrcCIr/cuK3bQVzvm9jSpWizenHfmibsn19g/yPEq2YoVMRUNwKtG
# DATA n266VFCoWHnhlcfZYDy9nyJjkJj5EnZVaxef9nJmmXYqk0r0x69qk599RdGELKx2BmSnfdjUL5cW8HPF1Xw5k/s5OwfWmCLHJJCt
# DATA BMeRcxw5x5FzHDnHkXMcOceRcxw5x5FzHDnHkXMcuReMI6csjmwHEA0p/F3Yex9sSZujhF+T71CE4WxgE/ODrYfBGCq0/IgnN6N5
# DATA XeMLVC1ex2a6bX/nGuVGe1D4gP4b3rZOid99L3sMjx9+J5j0CjxD3+Zwfu4XqgghPd635NB4qnwLKS7T7WvUXHpsxR2idoeoNzlE
# DATA bR9tcmep3VnqNXrJT/eMtRwNzumzvktOWt835wKljuSyymrmUK8cWFWCLHyWGHb0gdJhlpO8Iavsp4cnR8EhJtNyeBJaK0Pr5OTG
# DATA Gsivi+pxSxhRHRCo8OrAdOjoCJzu8Sa6x+0gmQZKNg2fVt+JLpWyFre+Lx9X30sdbCeOOaN/IR+fBQXkNC9OKIJ4Z7UIos5VEUEk
# DATA o2x82IEOUTDcD5JUAREnJ6l5QUG8HbPbZDoa4dwzNhrgMJo3FlnIBHgOOczOXjBqamHBo1Yd4ejwnI4Oj4ed8WHOC4PkkBvK2XUP
# DATA 59JwaRKVVv07P8VQU5OVTjVsh/EUZmRaNu1p0qOaG7JILs6gyxHqQOSq2cxJjQhYlbBLBMOAguqBe4cuIlWmVnoOfDx8ivoBf2lL
# DATA M0/OpE6dJuAZKJj3Ny6Y+1TV83CrHEID3FIO5YPNOSqRUcith5uNbiAMkkHBUX+EhqN1Q3GOEIpVUAwPR2wbIsMtNQ0RHMDaloxv
# DATA Ub8XT1l69Oz6rpmkXFopnbpze3vTzu2dCDtnoOExHVvKyDRBoTkfdgVO4pFuOt1oPIA46XTkqYKJxyzBxr+KeskBJWoct6S7G4f4
# DATA yrph02GPjCqoG9gyHmcpkkzML61ErEHyhEXycHWRmOFWyuThOIj6opcSkFljCoW+T2CcwH6LJYc7NO2BkYeqaWiY40A1B6VZDZiw
# DATA VppJlSRSsTcRYekfitrbmQsmG/2r31YebNpW3pc5KU1QoxFVYVMwqN2wnGnqLluEYFjzMM7TUah6jBIe7zHNB48WG3MVMisRzXAl
# DATA Ej5hUWuULjynZy6KuRi/uFrHz4OciH7cebecd2sT75ZdxZx3y3m3NvZirXSCXYx3i4W3DAAv8PbiWETxtG/ryurXrvN94UiDZ3vA
# DATA FpxaQjfFhhG1D1lfy3ib1PIMo5mG2H/PE1W1ULrdHuwot5dumDIpRSlKqOZ505WlV4zrp8S7a8foudGLDSI2kEq8rXoQ8JZXvZE3
# DATA HPHW64K/2kHGK0io5bEq15FRLcv6ydSNJmb6wQXXlK8IvbB7Ojc832sPVvux/EKVHQgUWBSO6e5CNXP/gi9LWVjGUSibbiiIu1q+
# DATA cK6XtcwklB9FgQ8X6VTJ7ivbdEkvSROPxDwb0Xg4kQ3p1yWIMxpAYqRgMLLam61m+XAs7lchxqIfWFCJ7rNe41B7aXMyY2Abjr0i
# DATA wV4Qya4rbIkXjBTNHgqegdyl9bTgcaHlePCzgCwsXpkGCb3KRFvHeB2sqVE0FIwVwiSL2EgQYkGRFdRwaAySjq1DaZ4izBdAgdJe
# DATA RUyme+DX8k6BdA1TTVuHWoKS9SpT2ckpW6iHntkuoPfEjdiG0XhZZPVzb3imQ40zPZ3puYnp6WzN59fWXGkdXkG1aj7RYU4XLJph
# DATA fcsMfQNmJ8cKFPJxKMuEibZC04dYdok736unbn31JV/5bzmnc+tl6kHnG5Y+FohwzRGuhpzws84syoWgz9/mRbjnj+tJM23HmCzI
# DATA uw6HbTG/jf7VrV8snPbjHXxUiAvi5tZT/IXTsoGweHpsRdtjc3Dwg+CQpy/QczaG2R1espPJ0dAsCsKfuEchjQ5leVHmTqARjoJ9
# DATA nrsUvPu8nDXRFpS6R9lnqJVwGYszjg2e+bWuAOvhZKVpWsdGlWC+Mt19POoj1CR6jK3rsgwp1fvS4R6XbjylmDKqUPthf29K3YUN
# DATA K/uXoy+PfstYMhDEnvDn74AuY2zYH0EUwy9HXy5Syv438+MXs29nT4Ai+ytf+OPRl7PvcCnnzf40+4pRZL/Fd9zArzv6R/oDENnX
# DATA 9DqAzJ7Qz18xyuxbCuB7/Hb0OQXzLWBlR597FMZXdOEfcRFoNMcueyasQ6SNp17wh7Bcua69N0AkDcaPsMoXDMMc3B40Kx3z3HEU
# DATA yPQHgwzNUHFUmteQoJfhTYccGGuTT6M+s1GpRQe8m5MmlsFEIKkhtupTZ7aWWiYw6VAGSgcts21Fq8O4bHTZXKlcHLmsE8k5zMTc
# DATA +Zq6whV1gV6Gcc/cSZVOauL4nOFlPM+PEt6AgObAO8N0VB3BbLNSO3eKme5suhE/F/TFqZS0e2FnKttE+sKOh+QHg5y5F/NY7dXz
# DATA q/lBNIStHfSpcmMfyU3t6WV0hlhh45ACFpBCNEQXLGagsoykTfYNvnnTqrnaxMk2taeFL1sbeUcvcxbAuVkAmlt28oH/hXAQXeag
# DATA f95j/kZD/glH/Asf8KU+ZhJv08uuRPO5CG5ZJsVeKHP0RDxSTOH24m523x5nw6RHsdzjdRM0ugj7NI1lxIijQTDihMtr0UfJuQGq
# DATA naAuYalFI5NkvyaPuFLvPSPOlmyILeOcU5XCo+yY4nUy4AMIIu6yA20YUBEkiKXXwYEfvPzRMD6Q0xEdtbkU2KhRyEXdi6djsL+Y
# DATA QRW1oj6yCtYdg1ZoPGLcFIwF0UBgPJc5Q6BATsN4OXzKccwcx8xxzC6QY7bhSLPRlGcD+/jyTPzTWPhnNPAdyMyBzBzIzIHMHMjM
# DATA gcwcyMyBzBzIzIHMHMjMgcwcyMyBzBzIzIHMHMjMgcwcyMyBzBzIzIHMHMjMgcwcyMyBzBzIzIHMrgzIrNSoVOul04LMut2gW3yG
# DATA QGaZFeeTcsxqlCfFSq9Wa+yXm5U3a/MIslJYa3cXc7LoU1ZWetVGnT+XARlTnyuUsfy50fB8yuFypTjwG8U8/as++/rzHNSLcr7T
# DATA LS2DepUaC1EoVSkKxdInfr3o+T4QbF7JL058uI0bx+HD6tWg3l76pmptAYfm16vgknnlUr5Z8fxaBRA0v0oZ55eZ/FZpHvO6drnW
# DATA Wk4rsyBqeUwHAgj0S432mktAZhSXFGRGkTIgM8GxpS2gUu7WSxvnb23Jq0rFevqqsu9f4KvKQmSTV5Vq9Qt8VbVkp6pRvMBX1RhF
# DATA p1NVPucMPBFUjrs0DZWT3tGCylVKtXKjk4XKzSPklkLlQj+sd6opVK7aqYWNsoHKtWvtsG1B5cr03kbtwqFysrswL8sMepgr8wzC
# DATA 06tTxnZpiPlnPzMPhXsjpM48CnKL9LfKMvob/J/1/YNcTfyfKuRBsBnkrVBf59bU07M00PkFEtu81+Wz4NlUJZMJh8UtVri+ftpq
# DATA UAfWyTq9TmaHeeyuxVLVajCclVVr7LmFOGenRRdoHTrGnGPMOcacY8w5xpxjzDnGnGPMOcacY8w5xpxjzL1gjDnUhWhCM/xxAC12
# DATA qmA3DXZu99anZk4ySna5nkgvxeeXcfVDq+VLw9+9ZZp91N3+MT+qGu7Op4pLp5WLIIYqZ74YcTTirlqMy5ufyas7U1l73rUD+rng
# DATA 7nApReAxl06WdOx78/7Oz/3qNb+K6OjQbkkArSnNF1GoJmYsN8sKtMMw7CTg3elnAMkTGYLEaC91wwPpQEZyKk/EvugSn2DMJAcZ
# DATA jVOMu9qsH+PFklWy+LTNE7qdgiw+bG8Huf1cRIUQXFOG9v7Oz7cjahrFV2rFG/5OrohNX9zqsf60O9i9tT24tetXKsVXPth6l6ok
# DATA H7HkUJFByvDhfOr2Y5qzDq7Xijs/K1V2aAbWYT2r7VLug60i7ubH9DODn9GNizfdTGuOZDlqwHbCsVZVB86jXY7fNlLPqMF///yf
# DATA kbHJTVy5trusMLejl7OF+IpfvVHUucmh3vxsp/BxHA3pWQYXSqTVx2tLXtmNhlHSU6KoflUXJk7LisNFAIjvDaEyITgAPM/Qw+25
# DATA CpPXtWLHrhbUeLgemWzZoUje5AKnksjrWQU9/8o6k5FbHhpPGs6nGAfJGFKHjrVyhha30CFrtqKudGbeRYHr89CFyWP0M1YcJewH
# DATA Okz9EA24CMtgGvVBNKcU4ZQi1itFWMcUnV6E04s4sV7ESp3SC9GRuDedpA2Ad21pTU8Z2Y2oxFWUMboMHXsxVkTGfSxWzJxyPS6l
# DATA uvX6ftN5mQtG6L3YvKEWzJVw/Qo9ejXgsiL9BCfLmYdkhL231ch7nJK+CcZEKb2SKulXisuk9Mu2lH69VLS19P3qail9y6BB9Dni
# DATA NDGhWRVXq6ycfuZmK9/sIBbU8jlmt8pFbX+s1tWvcDwr1ePvrHGYtSVhLmjv6wOMlG4+iHhLGcXCDELLoVvlF5UzKRMKkwZOU7bc
# DATA tONjPhMy5fROOp7xUCgTkFvW5bkCOZ/X3se4yS3efmt69WJeKgcfPRpox9RNZN6c/SnFe6blspKOID2ZwgQ8u0iEt+HfE6kbZaxo
# DATA S95WzjAaMx2a0Fl2f6aTZzMIwh+ZW5QAL1Vh1p6B5AzraTDcgMUcNINglQZNVnTGpoIt8r+Wc8IkAzPzB4yEeoWCfVt6CLIhYMfy
# DATA DZ59cYusheHmJW5ecsy8JGN/uqmJm5ocP+N4qhJ3GONRwXUkkDn9VOXudTMREeABaz6ZtkalFyQscgXBKdYcMyJUOVFOGwTiuDRC
# DATA aFqsYX5yMYdewDYbG/stPFrbABO+5vsiPBcKYRauUrRvSgxV6MRMaZjRRdmTfDJFNPf4t2lySGPukJlelEDpLHIKQiTTIz3QMpCe
# DATA u4vkkQ501Isn8d44GPFQPQphSCt532jM0mOSxOywNwkYq/xOPBZlXTXWzcNNBZFsWX6SWjFHLBwad2To2w4UBhnbBFXHJr57rE4d
# DATA AEUOfbjbwk8TrEQvsPGi8JCDMMBSa/DtrYt91GGrbm3k541HSYFBCghEODEEYaj4Twzouc2CcAp/oTWJU2U9YdlmtfdUsbTQZQuf
# DATA wOq1A6m/a9J0GzvshzHIrfPJEjMhy41dUFU0FZnMwntw76s3I1/JbOuB4KuQDZIF/AOAvYg81pLbLNsGoyaHSjSUpIB5B+9tPE1U
# DATA fqiAI8qH2/tx1GFJalZpA0BBspQGqJiJsQNIrY34pBvvTlk+pedY/63QRJQDXCZlOs5YUM8IV8ddmYVBh24wiDvSuFF4fNmUlacP
# DATA z8XdLnzquuy0hrWUYc4bTVtkoVjPsf4cN8KgAwvIG3MdlspKYxfDi/mVHkjsNOiQpZ1Qm1yXxAdAgyu41wSDiJVEEMrkhdQzRND2
# DATA ou6O0jqi57vTfv9Q8VZUTNmNk3BFlXQPMqRCVhaUPuGgFyt1ROogsROUinjcQzuUAkMfP4+oFcP0+bOnHS3M2dIbq0E70/m5Np1P
# DATA ygp7yurQ9p7/9bCwhxgJNOySjSqp7+tpYVdHTfqZkFQ9jiCR7vvXLK/zhIplFbLPmyk2rzi+FCmm3G+s5o1C5V1oZARJjUjErIn7
# DATA tjs0HOlO7Na7rF0iXDGaqrA+sUya6H30O+55PUotZ/QekMwewi4XGhnVm/RemZnAppXd6TEsvAhSZIfqputxf1XzFHsZdi6qL08t
# DATA gmUOxrWYELhiDcl5QX8cFhjLEI/GqNFJaJqZKDgHZroq22zIsB/gLrJzM95WsrkhWmxrobOlzVNIyakpi5JrA3dhnW3B1nverLwU
# DATA a3YQtpT4tU01+19n38z+NX/097MfmDL2ZPb97I9MF6NPR3939PnsK5swdvQlriwCzv5PXJ59TQ9/w4iybzz68hVdfEKXvweZbPa1
# DATA x/f8iRln/yT3Hf1Bgcy+AkmNXvAl/fsHBTLj+HyFOB39AxhozDv74+wH+oHu/7Njmz0rtqw0cjQ8Lb7OS1aGvIl1IJrDibo4T95i
# DATA Cm6CVo84Uit/DyqLzJAX71G8z16eYJx6lSwSIprHWpTZm/PRcDgz26ZNO4rLppktKZiLI5qJTyVZeLm6Pn+77CAwd98PExqB2jJg
# DATA cyGdM9pM3Eui5w/Xiiz8MbXAgc02Krxz55rd9iy983RmYGoALxpDSGfaZwpH6xB/4zSFcs+BeiIRFDvnzr336H7RNM9pToXe72Ig
# DATA Jmz/7ANe7NHF/gLPbMOaudrGWWx2T4tutmFSHOfMWQOntQY01ux0RsAL4dS6RAPgIsb/jYb/k43+lzj4S/1cyAkLdfZUWtBFkM0W
# DATA Esl0M8qqZDFaYJzJsrJH1RM19YaAnnLemw8f3nuQUwdL1cowlwzvGR2T/cArO5wMjNBwSqQ0pbEqS+150Hmqx9xN8WamKniU11AG
# DATA yxoASFnUBuYsNQKygLPROOzAN5I1CmxjIMfNFJ2FBwNj2FbmAVsF4FCJeSjIKY5/Qq9J6WbsVEkOEz5Kqe5pOb6Z45s5vtmF8s02
# DATA G2s2mvicyEC+XIv/NAb/udn7DnvmsGcOe+awZw575rBnDnvmsGcOe+awZw575rBnDnvmsGcOe+awZw575rBnDnvmsGcOe+awZw57
# DATA 5rBnDnvmsGcOe+awZ1cHe9asNGu102LPyt16t/UMYc8W1p83Qp9x5qrMY0qY0LYqpcxhMb9WyuZ6WVhOku2NTMZ1GmE17M7hm8qN
# DATA alVQXfP4popksRUPebfEQ9hXaTzK84fWSmk0KvPYumW8sJrFC/ObDcOgyhDSflrpNPx6ebHmNCpUdRo9qXNW8oJaq9kOlvLT1iWv
# DATA JKS0C0peyaJ5bZw8eujcklcWxtcFJa+snj5R8uihMyWvXCpdiUZSLjcurpGUa/4ZGkm5UTxzI7GTd+6NJJO8EzcSJO+sjcRO3rk3
# DATA kkzyTtxIkLyzNpKq37gSjaRarlxcI6FYnKGRVOu1MzcSO3nn3kgyyTtxI0HyztpI7OSdeyPJJO/EjQTJO10jsYGtxYZXqVb3K7Ve
# DATA uVnZz1dqg7zfrHmV2n75OIDq6kZwGhomW7qGhslGs0XDLLdqpUb1NDTMYhh0fYuGWa6FjYqhYbba7U6nbdEw/ar8fLE0TLWZV2Z3
# DATA lrNHLbsZPiZP2MlEt51qTV5jX7JtIhMq5q+L98xvVVhcMmvwklmhga0ysmiWCVUtmK8NucarZ9nH9Cxw+WbD9G6aTe6Ng0Fmje64
# DATA 5KpnlizPL96gV+oX8nzx7tSLuGqHpLzIlyISV8BCIFhqWER9qmqXXS5oNpvwwJwM3skeoyWpYrfhgu95cbvQSu6no3U6WqejdTpa
# DATA p6N1Olqno3U6WqejdTpap6N1Olqno3WeA61zEc25F7UUQBGrczA9FRxTM6joynW/WGlU67WbmTmLeowPD+MxjTgkw3w6wpVrPp4s
# DATA VW4qNuZddYwd+gHDSa9/aDhXjEikmFC9eh37+7dLjEV8I3pVkIpv45y5nFIe9aeJB8FmT72In1VRWvX8ba9U/Zl5Wyq0I/NSyoP9
# DATA kFGd2xSHn2ONf2dZSDbL0Dpn6gRhnCBMRhBm8dCxU4dx6jCnV4dZqaR8kaoxurOGHIS0FxQXKzlgow3vvLEkZK6OjtllAA1lqGTQ
# DATA hwxkrMLBV48BCeonM918kkG2wY2wFCToWxxBvqmo7zQ4wdU0QTOcgyWoPiNsFiwZYVDUSfC2/zZ69TggohWcSYp9zaSmenxaSidI
# DATA hlgb6AHgFRWTYPud4+OrnzORNResmG6W6RvGVNtB3E4hlAjJkdRuoa5rFIXHVZc0kBQ8mV4yUa8fF/PamlivhPyZLkBPmXg8VIX8
# DATA zEP/lpH+jIUYmt4PPRPVMWF5cPPoGHkd2AZcpMGA5wC8PMOCMGqu2aZJFatFM9QEeyNpepPzDnpU+cg4HO+FVmgqd7td6mtb0zF8
# DATA G3iOJlfjEApN0UQL/Ch/tcw8EpblZiUmqlKHYiCzDqZdzwrenXjAbjHq+nJKrGfYMfpPqeiSmsx15IlgrHSRUlsmhcwOKF7TMftW
# DATA lfjQBtTA500pxjFP3ERgxUTA2fwvhM1/UtLJVVGKtHdKrEeevBHxiClqibweDZG4Iav2UNsahGvZJ09PXvLZUlc7Tl16bo/HRYBP
# DATA FgU0zxt+skyHdCkAJVN2ekuMVORlgL/XYc9rE2HpHazqufaOV8W0NobGCeW+FfmPcZURCw4CJCIan8FEylyZm5vgMB+k026NV3zz
# DATA 4Ttv57w7Dx7k1Dgs7YWHBaXlDoilzItEaHEEldBAK6myUiOVgpH9jJJ03qDBdtzAowmG7TVExQfSGciGt/WwyNtWJFQl1im6DSXQ
# DATA oZJH5dhxgihhnRA0v3DYhiLoMKT4KT3WHNVeqq49vcwm8qxZVda1aM5sB3JM1LXgrFjTOtoKpsgGtzpgGIo/Q2CkMPtF+54N6PGh
# DATA ksRUsSx49zSnBjHn1THdkQVeN4j60/E6muV9CQYLV6t4li+QBW73184Gdzb4UhtcVRLniXee+Ix1t9J4vzr67VynMVKnOOfAE0+h
# DATA 8cCLryZKsHEv5kEyKz6uXejz9LPpCDjBgvdL7BE/NIgWuqMzbUNEZoCx2EgbG387E43Z3tlYyD3VLZDmia+3XtaG3wMc8+aGDf2K
# DATA RAGwZcah+oKXrxsrcSK992SMjyLMjVe1xVlP9sY4pjGYGnZv6Q3vyZjeBbV5xS3vw2RDKkWLm8Wmcet1vPO6fr8MRvPRUIaqMuCM
# DATA xcNv6tx6TW1O5Bqc8zCsdKnvj6nMGPtJVW3S4TvVGJHzZDDOaaltcO6AKU56Em5HRWtFPN4JhlSnOrYtaCJzO5XAn/tdomCbbsb+
# DATA ohIdhxDv5sUDbXkdH5FfRuPJFIrqLCVuxUEVMJt5XFtZUp77lHHcN5H5xYgVVcwNVMnDCaukj3jwpAzq93VVT6z4XFcFdV1VuhVc
# DATA +vXY7wfazkvzXky+oDOgQV/PclK2j1YSV6T2pBdP+x1ul2LODmH5YeM5plairi4FXPDYviQLuB8fDjgIss/Bsw4gDm/J0INF/3Hc
# DATA 4oFTScxPh8xCVCGtA4IP4wOlV65N52DS09F/f8xy9lTvPRY3EWc3r7dovzE7nckap2AC7W1GL0WdHd+DH5iRmtq4QEIBsqhv54kR
# DATA SPVDONhpOA+H+t6OYj2ma4PrEvOOuKJVegIRz4df3bj3lWcdEdPrGSlXoRf2R6o/kwVPqy9iGXwaKOMMVGEUBo9QwtJjou5hzbIT
# DATA DvACe4alwAoUiswHGQuPVmBPzZQdY4PPzfon6mc02JAh/nzZ9p999uFnHwy3XvrR8/4fZX3Y/wgdRjScAqo6Ojz3d2Dtslap/Eit
# DATA G8/96xer1dKPiul/Pyr6fr1Y+5FXvIwMmKLN0et/9GL+95Of/OT+VAgRbepAog6PM6gUWwnvRc4z9iOtIN6dt9+iXoOXOal9x/0O
# DATA L+HTAwUK6yWRSiHbdo8P2+jvH5N9qD/HyUs8eqHT70ctT12+R1/1LWPzYDJtKf+MvoIjWRgO9PcpmS4vvfT+/dv37t29jw3UW1tb
# DATA L/EZm5fUBsuu7KtmZ9M2TSY74Y1usrXDuxlxMmQLDL7r1CteB9X3ersf0Qxm6+ZLstW6mxSQD3DzPTgctrfxUM7bovl6Y8vagbrF
# DATA TqE8Qs+nubW1s6P9S4XwcTTZ9nduvjS/7zMbNT5H9pF6iN5AvePBkN+cBhS2kVs571cqMsvf/WHuJc/zPp3IKZIbPm93yA2Cx69O
# DATA u9j76NfKjUruEVmZD6K9YdC/sfXgrTf+9q23397KJZNOFN/41RZdp+FhK7c1ikb4R33/8LMdlT1qY2o4HtPQ85vf6I2qCQdoX+DF
# DATA ctn4ujpLZA/xbua0ln6+g7FgEqtjFSr/dTT4wVe4oA75JTgYhdf/WA4PFaLkQdAN3yK7aA+HFHB7Afl1ByvZO7hz7pr3sldcdvkW
# DATA n7ZZmgZ9RcX1AIbMtorv/Bvp/vTU1nxQ3mcvoRK/9BJNoeGm/IjpRtvRMBnRKPyRFDpP/nduoIiRBbyCjkuwAfhDga2JBFOo7a38
# DATA 1g5+6IfDbXmQElL1S7iGJ8dhAfsJeBvx9njrV7fz/3OQ/3Ux3/yocP3Gf8h/eG0r+0L8Nw4wlfslEnYXxb+99dZwH6d9rJ6En9na
# DATA 4WfUQLzLLT2TmB2dCLmFK8s21fzJRzipSzGteD/3sKFX/bM+DhyuFz5uk62byERSxQD25riD3gD9UYF3P2yrd6LqfIT91ds7O5k8
# DATA TSimk2DYRlXkx3MeTg+Y7FRXd6jaef5GuaOmugpjGo5V7PT1XR3PXxU/lB/0jdjzLTfxocSttzpULFvq8XC4H43j4UDtDbfvo+lc
# DATA N9qjez/9bEeu3B3uy5EgO6nzlSDId6kGfPhprfIZ3WxisaMrjZU11svnssf6ZUc1nrNkEk5DywEX/orJunQa0dDOgfQVi8XI9+dw
# DATA 9JYjuUV2Hp6WYPjCeP7C42Jx7tLultqzItfS9y1P1nvDZDrCcEWzCyuaKlH4j097fkQpk56Cdwxu02tynr8zn5jlrfWjD61m++HP
# DATA 6UmcWj0uZjrD7epDz1kx4ywv0PAYDjvqAKppr9PBNgoZtxRoskHdG5/zQ9ljHYKyh59GyZeqtQ2a710rGsua8E+xtgTHhjdQHK/X
# DATA 4vYjnK7BP1T56MHxIU+fcjJfbnN9xEkGFBw6ZYHpkelfUEFiBxb1vYqWB1sGc1qm96lFoptCP4NLSs/84YNmyVBMF5NegP1X0lxN
# DATA 77dLkR2GfFEcWcp0KTwMYbsE48PXWFgwHh+ysF30eHeLXjwM2lMcKDcjOTpvmqp29M1pBlKpfaSsGO5VzS073nVvy65p5hHtM4/R
# DATA ncRJAYSwbR1ODld+8dH793/x7tv/yfuNfLtz/+7th/rL3f/pzts5rxgD6WHC5NTRz90Oh5a+grqnA4k8NbcwGGRro1xTAyXaYeFj
# DATA KrhtVWWucdNMXzKxE84ZrXhqu5aVWKAC2/5V5jb8t9XhWoLuUp7Cp7y4d/HR5HohzfVdHPaCdVnAXxUakHrh49xi0Pm8qhIcuu6v
# DATA buBp843fZsxpeTlNs/OdcTzavQ2La1m4iV6iIft0dxjTew7ymPlGAMkkEgqVXB4lt8U9minInaUBIpZURfCktnl1KLrV4DvMFD3g
# DATA 42d8UQZ2NtgPc3AWTKbj8CPZQrn7cDxVB6/1R7E+d8vFnKyb8vWdbEFaLUYVqjai4KcabWdv32y40mHO9YArW+hm3SRbYl7EPrGJ
# DATA 3UuKfaEs+vn6aFU/Nsok04PJJGj37Lh+uFhqy/7bNM/9tZmuTuZlDezN8/uDzqd+riqWAdvQsDuHk231TdnJN06Qt9YkUyK1kL0s
# DATA B5C+xPzaxZaP/lz3QNE2GbsYjTVFNB5I+dAw1g6zxeNJNu1aT79295fvvvf228eWHD1Js6RlT6blVdXF9ToEHHbUDAAj0baqxjwp
# DATA Qs+tZ9iF2+M99urf419U0cltOMv3UaB+pzlAXhndlCa998KqGKueYRN+6RN0G2wx9SD/g0cTFYlMh83nNrbTyQzuK6j45Dz5xhMM
# DATA Zc0+BobTu8v/QIjVBPRTNeJff+1Vj6edCaNBVVdrO6wL3i8waAceo3s87F4awkvZ9mh8CkZk1MwZIg/YuX8Xs7Ctd2Ps405rZNv4
# DATA 0Ft8vRuNB2FnC2VEFe2jj2AOfET226639dFHKLGPPtqSSEvxXVFX4hin2AfhRbj9NvP/leol+nXO/1cs+r7z/13Gfz/98fVpMr7e
# DATA iobXyXTwRoeTXjwsv/STn/yEhTuEV4vFF1kYwxoDVnyxXBGPQg291Ru47mszyuPZVr9P3cIaryCWKWoV/Q17mvTnXpDAN6i/RtAH
# DATA G1tOwNP7E2UF0XztTSdR33zjOYT5lvRXeyEpP4xDMhjb/sh5/+SkNxYYnrlA7S3jvOTYT8d9irx0ojoJdI3ngdTH8DqKJxP5qWS7
# DATA jJ7pQKpGCMrv23ZfB+uapj9e65CLyBQMG+1YURmHH4dqKRB5IxPQhMtNv/e90d446IS/hPCBfvFiXMwQRdkkIxc2lG3TNClJPUfS
# DATA 0y5JiL5NPcoyPihS/ZwM/pbjhic8fIflvOFJKDaIbvGGqq0dHZ5MMkbsNlUeAGz42ZWZjLxjgoMxEz2X4qD1TFd+KkTJR8nhAPtl
# DATA ti27kpO5Nfvvs2+82Z9mX83+Onty9MXR72Zf0+dvZn/xjv6OPvx59p139A+zb44+p2t/8o6+mD2Z/YVu+WH2Hd2OH76YfXv05dF/
# DATA oZ/46e/w9YaHeQQse4mBGh5VdOTcY2EAo35bviTKBuT57Eexbfnx0umu9pd0V/lEQjI9JJ8708Eo0b+FQ6xzfhQk7SgS+wRbzjDW
# DATA 7pb0ZE18Mp0cT45Z3en/Z+/dm9s6rnzR8zc/xbaTOxuQgM2XXoYCO5RE2xxLFC9J2clQDAokNklEIIAAoCQOjSknnkxyblzJzVTq
# DATA 1q2pmpmTOvcDyIqVKI7tfAXpK9xPcns9unv1YwOgYmfOrZmcMxaxd+9+rl69ej1+iy+8xw+AffTNLTez11wlWqje150RReQH74oJ
# DATA jairJXTLXXAwzT+CG2Qdb49FV0+oaf9IUUCJL6HQzW6vVCayKBffU2EWo68POieARBM0A27Kfiu2VA/MC5iITINW0TpLnY8qgxP6
# DATA mhIu1A3NHYm58jcOWuJG78wnX+s3b8lr/a21zdWb23c3v+92ObhmO+OQrbnfRWVw/hbTxEe+Db6hwcLOy5CAhzgp5WDtTrq4B/El
# DATA b3CyLbOCyqjFQTvFiGygglouUHiX3qpZ5dmu86u6e7ZQubI4Fu/Lb93Pyhf5we7ZUuXKMtyDZNOCLfzPF5+r7f97tcl/AgziM7Xj
# DATA v1As4MvkxafICV78WbGEr9TLr1RB4AZPKuqZevKRevYkefEcSnys/n5u1NjICklR2AE4lJKeBHVQGY/IBhwfeveCykxMJV/pPN0l
# DATA V7yTgsfosDY/D7yH59VUAFt9vtlvz6u20t34PC9cXgim4f988RmwPsXlngDzUwyRhqdGquYEWaYa/3N4Bwzx5zgZX8B8qZ8vvnzx
# DATA pWKJz4yuW11TUQ/saEsrqaPPXky+U2cdNBYvw++laesDvXkOq/McGob2n0I3n8zafcvi6Sx4+auXPwG2bhaPdQRCg43aF9JgY0el
# DATA fm+EGD34b3A5V+OkF0wEjsXHrKG3e5wqd67VdmV1erZO6QIvdbWxpXzlhfyjuNprrB9/S+78YH73YrmkNuO83XtZ4x+q6umF8vxb
# DATA KSt7A/U4VQhufF0AdTpEZbKa3bM0g4t9lqVj8gC2r/CTnaVdTUlq1spThu6Pt+ZsbSIejPyoWtpJ8DvYzC9//eKLiuUAerfjzn+i
# DATA Cj+BilQxxRlePAUewPxBVa7n+k8vP1EU9hWQJ1Cu+v0rMasEZBjbyTTWxV3YyXrccgrhy3aXCXXyJEzZCzghf1JbSy15goP6Aws7
# DATA qscvP1FSjuwxK6LY0ADIhpLb0dsYm6NhnY/TnWvrm2WdPFweCnBdUgFO4cRYGn6hPUsVgc2IhMkrAF8ZBgu0rMgSnqP5QxXDf+v1
# DATA kEMf6JdceBgeSr+lYbz8OLJqX778WM0JkjEcS58hbX1C+zZ+fuHpdN15p8hYTdgzmkioOiDZl58kVAIeGkrg5cZux1Zb3VJLo96D
# DATA vOuub7EBW7GL+9nk34oryCp9kZ56/jFwdjWylY21qt2MMxAEj6iUrmxsNDbubm7XlxcWF+53N1fvrK98sPL+amNjZX31duPe5u06
# DATA p7FB6fhR82FeWwbch27q7MLUfqk609i++97qOhorcBAkiq+tb69urq/cbvztB9uNrdWbm6vbWITvvxkWbRzlj0vLIL279d/vbm/e
# DATA 29pubGze/d7364v3u3dWNv/uxsp64/bqOys3v9+4vbb+XmN1feXG7dVbdcSaRUMNrRbcXH0pLLZCqKtnDTLcbxjaVgtoeHiDypCl
# DATA CvXryuXLy5eDJfp34p2W2RBpvvwFUZiiYFUXvKTv3UWxDejek0MwqvNmGQVLhDuGmEBYXJogDSqKggNRdRmEhM8V4Xyp+v0MeM4X
# DATA L3/FwiC/eaJ1LRHBj/srTHwla6GvuaLG2Tg0lpvCk1wEcDV2dh35HEzfcbM3mrD3DTzdJEO27d6O+moXwezwu0KWr91aG2xsKwnb
# DATA Wj/PB0N1x3mYDwZtdadPU6sLIRRJVH1oy20PPIvb+xRYgPgVxmdW89BkLwcHYtKCoJAC6uC6P2vg9BrO3Dq1cwesaEYgpQrgRFbf
# DATA pO6Nh/uN2jXz47WwbHBy/QGZrDqXFOUonvOMSP7XL36DnBUeAa8FVvwZqCLUVlACCFRa1aVf/tJh1c5xjItAfcCnPH/DcB54xFv5
# DATA CEzow8hkDImWmBJ5M+kKw3M5QaHxS5Rr/gidA+nBO1S+5AHBP+o3+wGAmAn7SG14JV+oAw4+UtXBaQUT9swuSXze2a2juG+zzDwf
# DATA BZ+rvvySzg3uRDAsOoH9BWBRXHeiDJSzGFzUuqDxagPqrimo+FhwiTdEXTcaxVKcb+ykt1a2V26sbK3CaZTuljP9rTTKlN7LT1Fn
# DATA V0kC7aPXnrGu8orrV9GDVq0VkOmfcOWAdSMzfEYCCMho8NDK0rSgSrJUrPMPidNxK1txP/Sf5rpsLh54ixQMEngJrD/yFGebwhPj
# DATA d4Ur4u0CfMxV0BMIxMnlbtgkdxJVrj3ECQHtnOfVQDYna5TWxmawtOXFba2r4YntC2MhhZKSptGyD6MqifKz79ly1iYkz8DAitNb
# DATA uGMKh4TGw04b4X/U7OOfemkoAAueYId176lnK/SRPpjKnhoTPyM15jjWGBg3QRVX8qcNfbrSctahKzbc/3R/3EOL7RDUb3K4EP3D
# DATA NAG6KjEc9RwHk65trFAFcBF9p9Pba3bWNh5e0Q+9XqvBGRpWn+sZY+nePNZdCieeKRygyjmgl5WMkJSgXMbp0OQlFct4gYEi2UlX
# DATA Cd2lC7oisg2Ajxccabx/UGGMxSXv4ppQkVCsDLK7OH5YIZP8MSnG1D3hc1SaP48eD/iCToHrWo56iiz2E7zeSQ6RkH7imdCqiQPB
# DATA 2fZ6RmKHBM/Aq5/Q0EE1Fb8G+bXodCjgbuIc0N2SnJa7/cqM1u2sKkcFzLQ9g7ugOLiy5MVv6OR9il3/Ob74I4/1D7yqf8SVwPvL
# DATA TbhhmHGtr25/cHfzPU9eik2xTtfR4/Hy7yE6V5a4eBl8Z0lw3CcRuiFPPE+wZ6F4iMdV0JKVWUKDCURklYMvSEAv/Aj9Y2tzgdfQ
# DATA 2djh3kYrGBG1Q69WLE2sL+QDvPb/nOA9nK6nz4whV7p+Oiobc4tCSeojvPM+T95b/X79/ZXb91a1nkQ98Dx18CZg8l/LSwHpKyGG
# DATA HvPrwsUg6mykapgwjGjPv0Qj22cobH1FWokf40VdXK5YN0vaHLh4/TGd4VKCrq56NMTuHLcx975iezpxgr1rqvrz/+BrH2pLaWrF
# DATA euFTbwDq65+ai7f2qFc9k4ZTHVNhDapzE/2iHe9tvny7ru3iJgtCLkzjH5DF/UzriAI+RvwYxvQVDV0N6leRW63dtmApawyPmkuX
# DATA r8jRtNqHEM1Y1x4CGRcpWy9bYRdGS1g62IvbAWGT7R+ddB/AJkMxutM83ms1a9qih7kYRNxBuZLspb4+nXqUUYxyCetzxsXvj/LH
# DATA 9Jex1VAkagMGoo5U67nLl/debxR69bLVrEPJSojl9UluRZ0tODXDSMAejGd0H0zW8IH6CSdY31oSt95dUTO3de/OluW6oGXsO1bu
# DATA GSJESINGNZdtZ7CbMylAkGiskRytJ0joT2mPEkGpjWAOazLFwnDn5TggGoJ8iB3yKV9MkyS9SD28iA7/Xi/1mjxENIIGLY2d9wqd
# DATA Il0wdqcUHTd9mdBBXAtS5n4x6D1CUTDou/RiKJPaBB2hpdRdaCpR69CsHqDvazlJSt7qlMF9r/eo2FCizQAoxkO3oxJN4cppJvWV
# DATA kGHwuGC18cufwgnyseJaXwh2i0kZ6ziD8zE7BFqBY6SoXzBZq6cBswAC13aO6Fj+xe8lS2jUS1D0T6LCIvWKGB1OIwrYemyaKzDo
# DATA lTrvrbd4RnHYGbhdsJfwKPcfalfvoXnCso1T0EgrhmRR7URUK6UO6gd2MdUKMHT50EbWjlMJOh+ASsvf0fe6D7oQrW9gX/mL1Asu
# DATA 4nF/p+6TmCAvVLXrxXBXAB7pFaCz3Fea4KTpk472VziP5fj04Mg4Rh8+wbuhGErx8NcR7gRecQdoHlJ3ufX5kOrk8FXIHTEotYlh
# DATA tpF7A1oDxtNgRTt6eRFhLt0tl+NViuF6FFK297Xol3gUaEUB9GBHhozwtAGdHbRVzwbowstV71L0J7SKbF+7a9jgOe4Sj4G75ayE
# DATA +aaIKid8K1hit31AIoGYiFm+9GcDdBw7nEUkJUMcpqXBSwg1skNJR2j0VB7HkLfSXYe76g+IjoA4UBW02aP8gb4M4Q4b43iRBKoD
# DATA /sCj3dk21P/DByqz5H9UnOt3SihWV+WX/2S5GKkqFTPHu7KSztR1FETTgI8jDzQckkRn94rVd05B1wTC3B4PSjeITLL05t6w14F8
# DATA amKC+EtT7zw8mJvpkFASea/zEDMFDRuDvNMctR/mjVFPxkmBIOCURZNqGGrliPRVI61MkOd/wQKxdQAkIf4pWFhxZlGRAdZ7vIy/
# DATA +B2cO3RreYLz/VSYEfVg9aZBZhUeh9M7jEfXr1Td6raOd/wfAzst7rArprtzNccU0M1PRoMmAEkQJWiNhJJrDZYMoAjB/FvbDKAJ
# DATA HnYhxJfyKHWap/lgmEAm16R5MAIc814XE8iin+h1BmuhIHRCWzENGUtNzMHG8jd9YurvstPmcUcepfYFPaewkGrhd4Xv1evdkIgt
# DATA ss58YvTq/kYoXOKI72lUv8qtuftSLIS9BgrKQl0irtCU2gMPQV59DAVRHfXCtxV/uubGb+O47H0UNtxZqtGT0lpyNraaEG1zuLs1
# DATA yeTg9gK9U/2Z5deFku0TlGif4+4Eqda4uWudH0obsE1+yo4iX4Ca4akx8rCB4mkBvyVLG13fP0OdG6ktkRc/cxQRrieMXayYXZRB
# DATA i/TOC+6RLJXFryji8KRyk07OOefmwOdb7AjHTibfShjVlnCZGGio3a2is6uZXsb2Uvf5hwSi1Ou0DGoTktOcf6ZOc8KOXlJAqEe1
# DATA wz+CQvnlT3QHqsHdkqLvtTyhW2UXart/eUaxkJ68iLi5k5o5B3ua5Zw8KmrNKQWyJsiGtjHXK8KiDhh5BP0jlpdnnw3n2CmeC61q
# DATA ELxUy0ReD2zTxou+kP2Q5ASPpdhklYSOci2UtGozRCdqMjbiNvqbIIyFI+YVK0unOGoUTpnxUtZI1GZvuS37g9Dlo9KMfBm/9uoS
# DATA eFOhluiNP1/nuQSHg5zh5uuupek5ajcw/5I6GxDHOy/pIA0RyNmxWANsQjLqY712oPqH65C0Np3hCXbAwlwlaQCYglbvjHFSoFiB
# DATA Tuo3asSfoumDjEZPtJtqEopPT0NtlE4I6hKv2dwzXAIw6pOstJpcIIC/8CYgd4f9Nko67us48dgyOFN6a4ddjipTNuzwxTVYd5iC
# DATA JXWsD36SE9A2wWifHEudkJxJZK2ia64xXhecxjpn7zH7/ADAYVPN3JESNW09spOD9nETfaiLBSzRPS7u3RB1JWxJnEy/rzDrgG3Y
# DATA 7CYnrJzRxy0yXddLQDN02WfK3eMvtxsfRZuRnsnBFUdMAdm5kUv8j717vebIyHHd830RPSR2iAEAWEb/O7ch0k3b9rUWfP3urdXG
# DATA 1vbK9qqJh1lb3cIdy0wU4YHghOXO2HGhkr2IuU5ZHsrb5KYCTq2WOOB82hyK9ODYp42NyjdfijgxDpc5bg8BrNqNCiNV3zBuYOTv
# DATA zYXE4xscqwQT6dljuFcaFMZE40k7SDh1pNaPDr6OM/A3yULv6tWr9kZsZlkGiG/mhCLByMH5w3bvZJis3Vl5Z7WSnAwpMQL4Az7K
# DATA Rbro7oh1f2qz9AENU9RISHfJj056o2byQ0UScLDjQj7CuPBBrqb2JMfo8zaiFkH2rhbfYjEs46Rvw805GJFYQMXbeehOuOvuUX0/
# DATA c0tK7aA7mXiTnv0GqA9S/EotJvesaIGwXCW4sxkf2k6z2yBgSdArN1iaL9HQKjTLEPO/f9TGNPDClZMxR5ghtOpA0lpxwD+EirJB
# DATA VeILqVag24PNNaE9qEzIq9qGQAWC1TxqA04brumj5qBl9Qlg+y1WCZNaHYNNeDiTygWCxz+jC4ZU+PyJrKMUKfZEG3kTlNKeqcvn
# DATA x+QZ42mJ0E/Eqsd/WeBT6Fl8ebI1EpYDIRdDilN8mJI9AxMefgiwWB/e/3YEGk56zzvOJaRahH49f/EHsmKDEkpJ1GhI+jgyFXxh
# DATA gYs3RpDEhvaQApMx37tZKn5YOHp+744/5qV+sfRW7X5Gf5bPFisU7EdfzzJo7f5Jzkg/RvNFfKhkZgrHp2mrYQfqklsw1uAL9jd0
# DATA j4hwUvzvXnF2/GrKsxoUycwjZ8p1+o1I34xdgk5rZMBnj5lE8Vwl7ZbAo0Hd4/slBAVz3NIzdSRBHNTOwm5yIblU3qld8sQ0qDiY
# DATA FdgT9Gbi+H7LXhFwzX6CJMzLzfFGZmSgN/qMtEk8cPD9mGSBvE56e+AUvzccQ5HUT2kzOV7In7Fi/zkFpJPGV1OWxYIeuttHvuHC
# DATA 6ghseB+4ZBj5RmfZ8Yvy8xX5RSVowVqTfDoVhYTPCuYekD1kTubUydhE6p3r2tk99VthZ8kJO8AGBbs2d4Dfs/4QxlXT6YbXPhr+
# DATA 1NQ4hczN1f/U37j+zNlJOccgZV+DpfCr8tExaUHFYszeFn9r3I5gGvQzMwOiUDgk4YccUGmspXP4pTjeDRSr/U+oQ/wxxWZ6/Ckw
# DATA 4Dwz8YQ+56LcCtBfTNDhbD94skXiFUAVu5vHeUm2b5bEyGlNyURU0Aho6N1tNantrp4tf7fId6ZS9dz0smCWg/n8NzU/NAXG+/VP
# DATA GFj4aRDJ8RWypI/xvz958ZRlnPPOZb+PXhU7lOyEfdPrddtzdNwLbN5MEU4kO9AfVWjJj38bwhYUV0ht/E0wN/9DDelTDK588vKX
# DATA L/87M289PzqkIap1+zPFtagKWGoA1+mfIMV+rGp6FopRn5uYFwZ4qRdEjbGL/cYGBwwKcFkWFJaXtP6ZqkK186WFN67oWdk/IrrB
# DATA dsi/juxu9xFZ7T56rSCc6m44K//sjLiAKKLa7Od48qEzIj4QYyjS27OLxQTlvNF9F16i2DvSiauLum7sRmEJSBmJmvslyfnYJW2K
# DATA zvJfRZSuL2LrefmS6eyjQI8ZsC6tyjS6LZ0ZgMdOz53hY8cqwe1omK+Ck+8GokmWy8b6j/IZiGLgNJ0B6NGD/HRY2rnA9XATu/KT
# DATA LH88AlXwbPZl7csn1e+e9cJcpKH2WuBuNrNxfYaDI1QdxwPtTE+13vuMTCPohkrWP/AII2V+LeLrFnTeeChrlg+p3nEiHPtzmik+
# DATA kNq50amaKOzGv2QDhdJf5djZYlyNXP9auy+oNH2qUUoJg9qdVe2vTHI6Fiel5QQPfBqxdbufCfz5PJYfXFADtlto40WslugiT3CB
# DATA MZ3FVZJWX+ngYj1jaLDOSlptjvTUilO+u/uo0fI3uxPsDlAyFAS1WB/wovlyPM6+qX2h+Ae7YgL2XNbK8z78wYoq4SloBSo42dOK
# DATA 5vIcLQ7a4dfqwcMiV5wC/4BfaSf5L9GsBoc7IlMkECul5ux34IyD4aI2RPzlx/polxgJQhiMOMHEpTa9+et6VnbsBt/FsVvQivjW
# DATA 4uJBUIwbgCJFlS+MWaLotHfE7SJayQ8OclQQqs6XtOZwGruaZUSm4kljKtb3wI8/6vGgnGd8WAtX394tnhQNF0GrYW1N92iA9NyJ
# DATA sw5DkKhQEIPk1AtjLUWi912GzsU9RABnOqkI9a7ds1abjNcCjJo5hdKmkoCrkIowjQeb1ut4RSlk3ue4dqCK5AuKSAFis9FOHKnG
# DATA ITcxUA8BIxzuO82wXPqK+lINckX/bRBAgXi9FeXsGTqilBfju7gYOwu72cCgFeGT6qLBL6rpMnI5RFuIhqR+jQ4HBCSu//4Rw6G3
# DATA 2vhYrSkkAwBMcCWjPEZHuWarhU+UQJYftB+kUevki38v3Lmw2X+uqB8E059hrJZan88pClRrqBLaQc9ho+AWwQA0KIdgWh+hB+Uv
# DATA 5Z3pY7EwvA47PIEQyYV/+QWyfq9fSvdO2h1IpIFGBGHz2T5qD5mFAE4ImBB6CFcHLk6YHMC4eMDrQb/XIRM3nJhaVhD1DSAfat4F
# DATA +iBgYrZBQV6BruoRQHB2IHhHVdjFxAcmfgzgitWBmIUjlBD/MM6zCxdiAY++9GUTUMAZKq5LNb68GVDCFPT76be/rWOTDYnKUybG
# DATA deX5YbQd0ClhlpJdDCvGm/xurM+cCkSVJZgrWQ87mdJnbtwsKsbppBDqcBILdO9i3825AfVCTg47HYbKa85VePRGGUPxRE1Yy/CM
# DATA cAr/L3ZCmLUrnHNjchwgd9Ql19a3tlfWb642tr+/sQrLCtxM7RBkZITT2yOw/f2jvHXSyQfp2Nca0v9Ke71eZwrpMRcmSdiZT82f
# DATA 6/WkqArDg8oFHRAzr+aDdaPQkvolNiHtQmpLE37ZOWx5nkCP8DUeu0bIsbG1T8iA9wfEqXumxNLnHB7seE9NPnwJ1ha3xcUkvR7a
# DATA RkKtqxM8SmYy40z7tNiMavzXjTXYddEK+UFNZL5BmTLCXTwa7pgj2yFiqz8T8iV84WjL4MHMqrLpgudXMcHzWRyTBs3Mn3OM/hTh
# DATA egLrnsb+pzByuortd5p0F3NanMga1Iya7yRDxzyx/CK2h15DIJy42DJ5jp46NxYNZiiiKELbvDXt/g7WJgJccV0T+Bd8K0bj4Jda
# DATA 6gHLHwHznZPiPao/c6exliC/iR3+YzeQwr0c4y1XYpma+ClgdHXtwBGa9+qkDa8kUjda38HLPKn+yrvmpVUh1mUBkXkqIncLH2SE
# DATA twN09cDwKL/chmL3VCmWDQoLbhCjJ6QTq+8sqMvf8gVfbBjp3rt32t5PNb9j1O+1cdX8fWlcvWR+LKsX195o7u06T/Tfi+QnZxqL
# DATA sxlC9ZgI8xkGRjxJznc+PEP2/4QcI34GeCjaFcDiqX8SREjsFCwACMJ2WDJ04sx4StSSRYjeMer/mu83irIEeW6yxolp0M30YgI6
# DATA wQnK/K0+Js0aKqasKosyRIGDV03rWXS0r3pCo4Ju8a6FUvxnxT2rt6znVXQrjLUv1lQtPmrCNZSugUTBn0FQR6ElRADx4kUz5osv
# DATA 3TYJ/fHaeJv+uDL+O3bQv69jm7FbcMn1AMBNMp5Qnx0JZ9VhWX7AtB/1FQ/2KngK31L8a9C8jWkNYJVtxz1IJPdId8COvoITxegz
# DATA 0BEsZsipqfNA3Z0/xeNBHx+4r1j/ajGpq1UZ4BNCCRWusO0++MrI3ErDiELanfgggHBocT4ecpqRmMMgOBJakoRfnrcTApNgBKd5
# DATA N/Qh12b0xCuMlPkzOO+Ala3wyI1rsUOTI3RyWjhQSZSkoewWfRL4SrvGBjMj+wFAJSuxvVZcZXbhywgA6ywT9BUF0KBTFwtLn0vN
# DATA 9gSztXRS37lAHbNcV8kMF+xgmeuiXSkMvxR+60H0kcm+WmxIsPETIQYQ7AiuYkoAjosNpP0ZPMsIeTqwiySb+cn2D5Oqz+Dfcd6A
# DATA p3QOT1gA9hd7CsUtk3CCEBGi3gR0H7dHRVuSzR8NF2Ro8i5+1S0xS6wF1uFFWWiDcyRwLSCg2sxxs3HSIUt1EK0ZBnlQp4SlHx9Y
# DATA Sz/9nJ01TTPvPzXci6DmCqnDQdWxbuk4Ua5D+nQbeqH/uMzAE7qO2xKWuDwWZaLNdcwrEZsj/6DYx1QqMb3RLZwiT3ta93rc7CoJ
# DATA vJWA2kPkjWOnfWoEXBchmTn8q93IpWt4THKf0WPwXMjkmmr4lxIgIHn7eZzYhKBNj86DYf5X3LmscdeAZSx0u7ZYe0Bp6iywtQom
# DATA Sq7nT9HLljDUyNN4AsucPGu0q8z9BCoInfGEYBKT3oMc3NLlzncz845kx9l21xF8dS3n8E4HoGR0sGdcCLjE+Rq86XQS60TMxkzL
# DATA 5uiI4LPdb8jAEQHMV3wH99I4xvm0A4DGhM+h+rwBgVwNYk86kKvEwS7ArM4Veu8ijdE/DsxY18KHQxtmQ+j2XPwU3gx+1B7J3NQb
# DATA CsDnamyMaRFEUrjlqcw0CVaXsnL3rgVP0rL67EGbQTSdCaHDWYnEbPoAVD5CkB36NJQgATrwTXY4CDKdgXUGiETqRuVKJi4fDQYd
# DATA Ge7E7amXVboe7xYJVyEhzhY6+p81bLSYZihslJXbTaSHTg6W4t6jLqRs7Db7w6PeKDR+S8zn9GGvc3KsjxvrTjU67YOKKd1rd1to
# DATA LqNO12S+QTD00zrVEndoLLS9Uug68Vv7KUiEr6SLS1xP25rLfowDLpZDmqx5JCo1cvTH2GUb0TB475roB6nT8GZhNHYnlwWXNmii
# DATA f6mm3O9IDFeQfpXFkaUxSemXPgYbJ5QFVAdBaV/KQd7Jm8Occ1bX5qY6Xnrgsm8mlxYCTaO5W3cV4Q7a+8YhVO3h3sOc8kgqwibF
# DATA PXfBdwOdnHnmjbGNXMOfJnqN2ywX90rHm1GEmYkt4w+d6DJX9wWfXUxKC5VyciEpXUqqfPFTz8vBRKMtpSSDK6fGcPphm8EQUvZ0
# DATA qdjBGMcU7ScTeBrNua5KDrbzqHmIiKRcRzYQ4M611BNuNYYyeDRRMiv1eS0EUubKgq5aapi+jnOFiKlpCa3PXNdFVVdZVVEtPQwe
# DATA l9/CF2/VmsetK5c+bA6Or1xSD/GcOPRAmezsaORRA5Jv9UUVgbUavPTX/6RPQMQlW7mbDdc+l6n/Sunh0f4ga/dsHql58uoyv0Ja
# DATA 42OjwQDq1pvTiFOmaTtQRKmo+wQb85GwkLi4GKbboQvbnOczc2Y9zowPGv5R7Q96j0+9n1W61A+kg5pwbwtd3ayHGzm9jQNqtGhi
# DATA M3vVgIMFRqPO5ogRd8ARnu0OpgzWHXXdQMO3i9g6yb8jGB9BhYCl2EpKrC7XenNNRkaKglf4r2sWk8UifYh1rBLtbbSk1xScU0qi
# DATA cXrp9G0sN428UtOIIUMH/EF3UMrswpPI26Q5BAc9/wQc+pAGJCnZ2Gn+zceTADoY1ktlJ+l0Q8DRhietW6/M1NGw+byLvzPt66Pa
# DATA on8YiVt0gJFErNgrGglQRs4Tyj3ZAd4oEUxPzDxbRa7pSeSdnMI4ZAMfCYMHDI5h/fofVy298iz5GavEFqUqAq9wB1UY9iKVC+1Q
# DATA ksJ8P0B/7Fpcl3UZA5i4OgUTE/vQlEqNYGK5eb/d7YI9OkpSzNrttDqMnQ/4GU6ugkFynNdODL9B92x3ltGaN7PFxco19mPhVcHC
# DATA eHj4TIMdyzeF0Mql4the6R6in5b1EcjDUNcVwgwPKnZ63Z5+og9t6AONXR7x41CLhy3XIg7rMxFMYavlCBWdn5Imbxnqnx9lNSPl
# DATA HJAvG/FrJ2Oi0Gi2wBO8E8mIx1kBfVdb60FLH1Lh23G/XJaWpBShxpqRO0Km9ThDJw487nWkrbdl3z00Up8tGwlpSjRl6Ahxjzri
# DATA Ccy8JfUJ84ypoObOyhqRhjrLWcKqcdfHoVA6Q3zFTOQa64AzseeiS68v2PsObmO5Br3BISYqsfSV0S3MBXWZTOqm7nbkoq5flkO3
# DATA d3+LnGt7UMhnxaKVHSkC6lbYTV5fyoH5ORNTCodRCaSQUJhKHXQUyojDICjP0KXyiZL7SAnhCoilcFCVQLIJhTW3Pdc7AWP2P8cW
# DATA UZYqinqlGfLowngaTNOo8L8BTpeuwfd51c/f5LGEQVKDZlutyD1q9n1qFbGU2fXVxZORPto6mz1kbfvv5Ghci7u6PsHvaArUhxV2
# DATA TkLjkn5LlOK5G2gIY2kANl5Gvo3FIDCZ6apYQ01MJTXRGhMzjsx/7aYRWCz7rdEFA1OVVeou2pJK6Dxy8K7PB+9biCnf1GGTca1p
# DATA FLWAPeAJtuAbQCVIPQeOc6EvUOcCLI+on4XBC+p0Sp57T+DlMBVWH9xzghjWl7+ESDadTN5izNIbgcJkDT5MbEVoCp5jSe1cmKTS
# DATA lI7JXb5JP01EYQSYBgL11pFylNSOzAUnQ3Ve7Z0meXPQaaOMxbx4SGd03myJ6nqI9thXd/jmiBEc26ry9nGuvjoG6Xh41Gz1Hrl4
# DATA s1kIs+D6jc7/R3qNzk/xGTV9/l/SZXQGmjMDYKdRuwiez+h8zGPUhSWV0CTsQuruhkwHCLt11SKwuy68QcxNqxZAN9hrhdxI7JPc
# DATA 66o7WMfP8BAjDUdboD90+2PrK+4RLX9Yf0IMGFG84aD2IJXIaUXkOtBxKYYpQzwKB+T+3vgJiqDqr5xcbb+iZ+ejCjO+V0Z6YYYe
# DATA MXS7AkMkMZTwXZwA8KAPRNcpNngKZ0iIJCSLyse2sK0gVutfEziCj3c4BDUDLAYQczUDNBTXDSmK6kSk85XAxCmGT5kABOFGAD5z
# DATA B+DLfrUoPIQj3kU9IZBDTyzh4YmIC7u9wYVNxRK9+Y1Fy3jNlexOK1JKC9gKqikmK9u++omfYxhNxjPqAu48jdH0SvlDJuQO8TzK
# DATA tRPfBJZ2HcG/KG+cOv/+oJ7+UcfPfUUymAekiY8sUq6T9MP3GO628scVIwnmaBpsGoTqqbA5sWw4bybXLkAOHPzPBMdwCxuFLt/P
# DATA X/5c54D9lMaqHrjpa9EFB4w3EZQcnTuj5vaykuh0FLUkTJnBGepgEqDkMVlUFnpXFhbGhQP3UDtUn7RKFFG8vSmRoN6VhLwp6oED
# DATA fjniRxzNqVHR6amKU03IiBdccqPfUDVJpwlNptNdUw7Y9YQrHE9ypZCSaEOfSxaQjs4lkQkU8dOVuFt3UmVM5XnagStm1kAvSmEJ
# DATA qFmmIIwUtZgjH9hLTfwc/0Wk4ESLFXhTWll+1bBkdTsDaX6YAK9JIL3Xqb6VEhp5cwDKRsyZSmjuWKmoC2Y/S1YxgRgIC+qzIYK+
# DATA oydYp8WQ1n0A7MBGWKJAj+5RFodZD+Wtad7tci/E5VBG0P5ablz+bcuXVTXifzkoEUL9z+6fb2Spr80/Ke71L0KMOf3XKv6jqM1J
# DATA m+4kvpI7LF6tu+8EIwClmL6Hd0ceiJAQWyRMAWo0CMbAHRaptFrtId5+SwLbXug2DUNhTHst7QIxSzR7Yy+ImxdETFfEhsDy5HQT
# DATA glH5e26g57I8GJ5EjbJyhcsER/y/hBnCEeLU80LnUDGef/TIdyC1vTAodSr+xCa2L5KXf2m0LtjVBuylEv/gE6A3eECg1a6ycHbz
# DATA ScZVgIbPIjhFNYJc0lEHmg5wD9L5tMCXX2S9T3DmCFbpeWGSr0KJqVq1x1wBAio82DVmbn7AcumM80KHQYPOTB/aquI3DFurpCdj
# DATA PumLKfQzjSP3dVSW9FgAUVPgStlX9E1OVu5MMULzOmCzzxKhApw+xRFVCuFqxCF5Z8vlzOMtgMvQW9G8lui4cZ2SVgSFg5VVQ8oJ
# DATA W9f1QD6X0MZw6fwI9/MvROAMJ4DwtKGom3R6TC003lv9fmQb/M94w89I1Qy5balJdY2U9TiagTOECjpuMiyAFIME1w7kQKZM8k8m
# DATA HlrTbMWDCfDclBnz1nEFqCXG6c5eBsktmf7eSddaSghzK3bu3zW1ZaiOXZT6R4OmQArY2R1PyH5dc894uNm3N3oDCrvpqz8sABO6
# DATA v2/c3USI6CX1v9T1c8UK+CRUXegO1T47Ns5S8SORHVkdF6mKC25ACCNpajwRowAlUtz8i85PBmU/1yko/E0YHaXY38RDYg/jpWaC
# DATA NCwET2dmlHqXDhKHjQ9jDOoq5g3D12LwPoSfZ6X92WayPH3iai7zK8dBvtAfw/XDGBcDs02EYyvF2CnBewXkBo8Dcbk0wQG0/KrA
# DATA Wx4vjoAYhr2LfTEJ1TBwV3pVpMooDto3hFP5H+X/+6qwoyZTiyvghjm3SR/7OXgYGDPhr1/8ppIwxlpU7enAO30D0IHsu4wb3XXa
# DATA KsLfs1eunvGsLNhfJax9Rrw+4QJuXNerTnn7WHwp7qrqe8PvCvuEEIAue5yM9eeWnSsgFS3GEyaf7UrtFTbjVEDTc2z/+OFPMN8T
# DATA Kd36rUyQVR1FxKA3UoIQ+S2qTVbTVeyoHxSwrP4gk6uQzPCCwS/4g3Fx3TtCGEEeCZdxEFb402KBpRzT34R41pHNEgXHnBq5vIO2
# DATA 70yEx9RTYH3gJFMHPYIdU0HJ3WiDErEpUjuos8xC4FWNbPAHuKNHxGTjnd49xwC1/Q4WTg+I3DJ4nSvWS8P0R5/OesVZElIVxxRX
# DATA aL7lL88592cXLqhHleTCBVPDOEypXnG2o4Ogpb4uqb72O+jnf6SOEBI54K8G0Jsrqg6tlKrLgm24BzurpJ9o6+dw+IgSjhP63jAj
# DATA 7LKj/HFpeak8Z5IioNwVw+vzvlAkvnF3a/udzdWtxsbK1tYHdzdvoeafGvKiJ0The1urmxhEIU5L8/LWDfeVX4sHLnggztna/Lz+
# DATA UTvT3Rh/13Lv1l7t8qXlpfni2t/evLu+3Vhdv9W4dffOyhqE76dHo1F/qOoGUrMrkm6srK/etsXMG7/KrXs3Ghv3btxeu2kLOxLW
# DATA yaAzLDmralcettbOtRrcst79YO2W6tnKjdurqnerb6/cuw1Lo8SPkzwcyJ3V7c21m3aum63jNjqZ6BewYtGVXbpUDmr7YPXGu3fv
# DATA vscE0Xh3deUWVhulC9bUq40KkYtMzEaEdrcoEVwoPfebo1E+6GIA3g9g4gd5hvDUOez8MkbN1bML305dgU7njeTPK9gLsEZmdzw2
# DATA yt2DT072bHlO7NeoJQGD0ZUddJqHwzpWOSGxLdZ/sY4Aq6qGkF1dxFeSOcAnzAwQAQJ4AU0wRnzu5dozj37o2zK/cgMgMTGShn/1
# DATA cyXB79fT+4P7XcB9ff1c/n4IWGoUHtfBvYfTRLFS1J6wnF1KQrIDUDv8QTZGFukcm06/eQoWbTU4MENk8DdYtYb5lUvZ3pVLbGXT
# DATA 06LxoCjSyPGgjmSF47rxpH1QduFz+N3OAxYY2EOreTMfjDbyY9g5P3w02jjZU3z7PYaqVz0Rr+GnegO/fCRdcod9H9advGAdo0PJ
# DATA vqgk26d9+jNYFTmxn4HKjx0gEbxY5158gpkFSCVokeWeAJQMQMb+GD2Nf/LiOSqrSW+LEE7P4wlPmTIPXjeCTf2M6G18v2s7VE/P
# DATA GNFV0fTrioa3Vm+/vbW9unK78e729sYWfqmW9I1Ll5aZwh812yMCOkH2WtKRbe3jvHcyqi8t2EhkEWCAIfKKWdxB0BK64Kq1bTU7
# DATA Ss4UmiV3h7CeSX9MyiahA5zSQN45ACdBfXX3Cuu3WCt+ERt8pGuxYhF3NAGtEh7xYmS38IlB5VB02T4AESOfkIkMMQNUyeE8WAv3
# DATA j1QFWV/Rr9He2VoCpAzYNAvJd5wyng/Cd+rJ4vLiwtWlKIP5FL0lwD3iCVxq3Qw+UUp9kuBMVS0+kInko9zkdac31rrNSrq8ecAs
# DATA X2cXrsL/bqy+s7ae3Fzd3F57e+3myvYqPs0uvIX/KlkgeJeKpOGqui2H+UIzwYB/Gw4nGAzfxYUZQCuqH/f1/cZLfz4cdrKN1TsN
# DATA GHZj1FNiwSb+XYJOKNGhXM50FnQ7UXjwwZeUvbzB8B0Nflnab6J5EG44YjrLTg0Z4wrhYZh8SPW9v7q59vb3G9+7vPCGEi/UlCna
# DATA vvmuknicL5Uc0j4+ORY5huHb7dtbHCcAfz5cbCyxC3yzpWgOiBhYQ3bcU1MMTn0lkAGYW5At7QhsREGh75gqBEhMABnXHh0lQ1Ab
# DATA jvSkqN52wXdA3XBK6eLS1WxB/b/F1JzEllWp8ZSWIN7+cSlbrJjmqn5XIANwc6jOgkeRfOfQAT1BjwbNfoN6U1KlSd+YDxp6+9eN
# DATA cAj1KcZ7Mii6qCiS9CmGigMD6+f5AIllr91tDtRa9gbHfJAaqgE/BE1+tcJroUXvJ/DIj8Dxz4HxAsMphLn8TOddkYicasGrtOER
# DATA l//Habng1kVdH+bA8Dulg/Sd1W3FwmAfzS9miyDQvKumppac6Rkaw7ObZilryX4H/CBA8lH/B4npUJwol4tmb2lhAdhYG5Va1Lxi
# DATA nw9LlxeXtAKyvLO4C3R2aWGheIYEF5cn/90tPvalCLAGnlC+DKCvcJaIgbyGnTzvlzK+vdEyuGxFZmjmNfgIwbP/lAhYzy8p2+fL
# DATA T65rbSHFJH2iE0jjmlaibBkzwv+esuWAERiF1yrpULWbAv7iBH8le4catsFpQh2c7J5wAWidz9PGaL9P1Djb/RbOcV1dPM2CqhDw
# DATA dFJKuQAASMkCbusFdVtEOUF/Xx4DT7p+vyuK7tRqu4Xl0sjBHWnO8JHaWez0N7XhYOREkEIlda4LB2maEmdIzs7mRCsn3fbj2vzD
# DATA 5mBe7ft5Yx2YH5x053EhMmAu0FaCuuwG6Cp6+73O9bkz1dZYazgUy8EJt7vpOtmehp2GlC8iTY06nkgR/bIBt6KCr/uD9kP12v1W
# DATA d3SY4BmRLfG/y1QEJMmlpNe9PieGgFfTYdI7OLjOliVFGPMnw8G84oiDnGZk/mh03KH3zZNRD30R7Sc57MUGwndeWriUzKv/ZOKD
# DATA VkvdfJsttQ7fq94ksaAKYnz1Lt3mFSkOu+0DdSXpPGqeDoOvNgGGZpAPqhs9dbk4hWtJe3/E/pHVR0d5t7o/6A2H/MSpptMjLVLy
# DATA g39I5h/DBIAP0rymCDx3O20IgVTnU2Ov1zol0Wzhunl/OOjvN0hWohMtWV5YGHrvgedOeg+sCf+qzc9Poj/sItIfVTAeu8NQo7h/
# DATA Pyu99dqjvNOpIlrGfFmNRh2r3VPwHr8efAKDhSOdfD2Sb58M2vif+aSuFgrLq/+vNoviRaSzWdt4/0pjfXX7g7ub76ktaiFEGu3+
# DATA wyuNHFRDw1QWvnl3/e21d0Avhm2nLUWdaDNP9wbtFoGK5N3mXieHKi6pFxgS6DyF5JHAzyqyikavj+D9Z9Jy2c1HoNHPqO7sUG0V
# DATA teLoxKorSrvNUTrmqkzc8plrDoSyVR6N+mQRPnAB+3G8zJa12dzN7k79b1W0u4H0GpvBMM5DEXZqiRen37ppw/1c7lwogMGg425t
# DATA 4+GVGuWGIC8tfRV+TkneMPMeY1AzfKpxFiG7mWfBVj2IkAnYz7kjwuUfnJHJgUu/3Am/3fXi7Xt9bezW39N1UlJEJHdWKVYaCI9J
# DATA kGDn+Qfa0ZzykjxNgLbF5JH/m/DtFfst0HKk6GNQpKnLcjl8h+nr8F2sSW98063dkrxp8ItprGKe78BBYOo2q9A2o7rhr7+gdjOF
# DATA ihEPf3SSQygFGY9P9NLhn9GZ0c6OmPHPmSUNsc8FLiZpA1SMIRES2P70YlFPLd5jzxHLmGa8yvvnuY6aCFzRjPlZivoFATnPTITB
# DATA eTLImuwsRei+sGu+CReK6UAUTqtMCkhZvvsFWtSQxRbZ/GnyZR0Jprl5Btko6TIFYjyFP3+i/QKEFA+B2AVec+zm80znI/3q5U85
# DATA fh4j7Kd5ADRHoyYYxH2oMsPXywXJ//SHUQunqJXMuQg8IMy4uoDDHs1XAlbK1qSqGhe3kvKJlFJb4wm5em3PC1P1Tj+R0MUxlifN
# DATA +iC7UxclkeHpcH8U4sTx4+AIiVieqWShmdk2gIkYMcgmzMOoIXm5dOAFAIp4Lx5B0cd9ZN/30U/3fpZdvJ+12kN7ylQSNPOQwnWg
# DATA ITyBSy6ksUt2aFni7mjTUnnS9qIdxCvBAO5m9KFzDKa58POmGVcaHdAsAduDrWT6q4UBQdahNUzMJmwB8NYOOHdc9xBs2VAIORtj
# DATA xLTux1CgtuCy85uY30Vb3UhG4KflHIL6uVrEhfArfcwWfX34qDG5gnBP6vIQzj9CsjeVfydZiCQ+8/tgPwx6pyqIz+w59vofbX8K
# DATA XYj1cRqTjWh6duzEgqsB6BsXK6bmCZ/JGRVf+kMNa9AESX40Zp0mkKVlpNE50+eCcwnQn9g7QNB+TKbGCEQ9rFqyoGQpOVD1ZDzn
# DATA +HREhHr2A9HtTEuVGxh5zY4FX6iIMDUXodt4Y1GKIkkKctUpsnqC0Zlo3XuGCrwviYYo7aNOU/2M7X8hy4rlrTbnNEyn7thc0ZkT
# DATA W71w0BXvNhjcosvC8jb5okXOYjBn6ghxpiv+XalACGFpD5mu8N0NxceM3BGc08KMetIa89o6Hbcd0HRGF+Oal12QHOk8kcnxFwqv
# DATA 7IBL3WkfHo301aDCx1UD1Ft1juUBH8Z59XxeVT4P381DD8CvrNXMj3uU30EXzkf783R1mae3HBfOUwEd6J2M+iejUnNweAIeTzKO
# DATA JTCpsP8keRPzj2xw0rVfAz5DX40yb1C9qOwlJwv9J1tYFi+XizXnovptKr/6uA8JD6fIZnZXger7E1dipo0GVyTTXbCmuQgfPCZc
# DATA KTAjfIPtaVxvbnM4aqlxZqAo7JfKc2aBiAZKeM8+aEKAB0hRQd4pQSrJfGJKq79VcV/2dSGLJowxHiBAbeHQbEPq/pmxV0w4RhNZ
# DATA TaZbd5QsT4YDTR3xUYuKHF6v2wUekTY7hJvDx045qlGKSISYveanZCh58ey6HhlJfU76H3uVfdQctEg/xD3Wrdt3esOrBUXPO+H2
# DATA wvttJ2334ZvqD/G/qJfA4ujKfNR7JIejIRNMfTv4F04E/QWcj14iyvOJ9mZo5YByD5xLPMTUDar6E8BRGbKDg/nlhMFRpYXqOTl5
# DATA RcTCg6CqhELA67gIsjBLW6d3OziMXZ+Ii5NjZbXvVgHOffEyIPKb+l79YvfHBM/mn6Ch7B8pQ3Z0YFpTMCMpF3WogFLDTqhpn9AN
# DATA sebaykIZ70vpoKlm5g0iDUHTpHCjK1o4huY+8OmG+pYGsJQWz+jmShXTQH308ucIWvYTX8HRzUnbh7fFLOQlprH6ksxefQuPM9Hn
# DATA 2TYt4gSqYVUSdlXAaVDbkI7HVKATwH6sgt28CfJrenaWbaHVKWNfhvEYwAxKS9cqIKAulAPPSj/gRzbCkRVBe2rLD0ZUbyVZXoaL
# DATA uGRiIhWBpvcfPHyrdL91sXw/k/+o2pjD8IBDeFyqCwC63QQU+Dw7VETTB2kJzN88V0WrXMV0eKQ79JeX12kVTHF5snTtIpiUdSz8
# DATA Ura8nC1etMp5IbvEziV67TJS+Yk4WtwM7yT0kEawf2UEO3BI2m7UkheTL3fffBTsyOvJ+so209zvMF31E9ycIlG1FslQ6JpAnpHO
# DATA Hihh55E6Vqoanp54dPeAhxDft8XD0R8mXF+gbfyDHoJ66CWQf2bQF8+16diuHw2Un6CsNt/COWcOS7uBWKaGPzvDyF5dB5v2GCA0
# DATA UasFXjtDETPPWmhsIGrziR3V0dbb3SG40KQEWauOaBmJZmJHXc1+AVhzkfGIbc0zGI5ukeFoirloFW9/QBGuxWe6sch86duZwqJr
# DATA Ew1C5wGQ5h+vUI1eJqymgMb+/2xQmiDJFJoEHBMP3FW+RPRH4FVfcPHncGKbaMJXwIW7njjVe2mIUWGqUXsJZ1PnYYWZ9BNiwBRH
# DATA HYbjWblhmtGQwhdzJZafjHowe3TG9g4O0gJDM7JCkPi+QE8RdYR29Syor9AzG7nhxyCHgHf2TyRk5mcQmBlztPaioGPYaOy/6yTG
# DATA qyQXJucOgPTUNncCjhkOBxhgLbx5zeYSwK4NPsRg1Jk/orGIf/cK/SAlQbw6rSa4KUFaI752Ro1g/O4ryXv5KXnfgXsl+v44Ud12
# DATA ErtpzM0/bLIEJoycqnQtMDm1GH7CKHz2bv1zRWSfopnBzOT1pBioMb6jCJjKySeuxKEhOeF+I31MJV5nd1Ti5kBoT1bU/qlNRvMg
# DATA A7Nnl3z5i0xtUvJRPkVliOpiQEVxnxRiKQeKvR2VYjhJxpRugCKM121qnH/r6fLCwgKZ3R+f1k3gOIYzkHMilvYj9QpgJrzH6A+p
# DATA WljEFnAvKNbfwACuOu89bMk+pZ1AaWPBNxEh8ETggnxH1V+6tKyftrt7vZNui19cgzcyC5ys0/JLWbcMwYjHEgEhPuUlZkd/y0Zd
# DATA B3gMK0rLc9NCiN1+eYEgRnEsViTo2G+IF/u2c0CpjXjmW7zxzzAhAGdm/lq6a7tm4i930NE0Bj3O8V7+kkYWM8R5BoxyaoJAypej
# DATA sDz/zh7cv0hWNtYqzvo8h3gvwul5knxv0Dy1oUhfMjQ5mil+RoFIAmxn2uTQIhVOlhuDI+Pepkfc4LAOzLiSAt9bvtdYCE9xPTMn
# DATA 958wLfeTkFoSEwiUJS/+2Ye8dlxg2JsaZteQUCYw190tH0m25uMyaQRcbBXw7pXs2li5dWdt3Y2+m004sSi6ETnFQpQFCQ6CvOxF
# DATA qGfF4Yud3uEhXa3OhIslXLMIyApEs75GIDpTotDjKnizQqHlBQzCg0dYVD26nLKrKKg3ejrhHCYwhNcn3Q4IucNRr9/PMS8tNw8J
# DATA YOivIA620NNSo1wyLkhLAjqNg2pOOu3jNvt9dnvc37N02DuAni0uXLp2+eoV1aEjdYO2D8bj8Ww4XUpM0j4bNHQ+zOp8pOXdh4QA
# DATA iLhndknnE4iIeJiWd6NqKliuYX3nIBVu7BwMWMMDMf4ZJwWu7zAGSpVCW8hDGHyCLTQKYSsOa/NqlefVKOb5QUHNrRxwLIaNXrcu
# DATA oTtae+xQ220hRAEm9+NcQEdqg46OTtOxg+pBkCzTPxpHu0GvMTev6sdIURhgYKU379yqbr27evs26vJOBp2kejDcQif12vw8uC93
# DATA QLaAqVucpzoQ+RRVm2pO0GV3AfUWbAhDoh4SIMloQFmGr9D5Oxg1+vmg3WvRXhhKeJKQpwTYIBDp2lfvWoQgkRoGIlTpreaoCYG4
# DATA cdIyYfi1xWvZ1fSViYwM1EfH6KZeTy8vLh3vUW0aaEHN8fbfwTDvbd+EdbT0pXtonc8FBs+E5mZZwP5hoz0E3eFpUr2XfPvbZw6a
# DATA wTiptpyHt26Mg8VcnraWSwtjKcYqmiyYa9oxvHFqb2SL2aVqs9Nvd/PvUphX7fKVq0tv5Feu7bVazcXlN/b3WssHV9Sb5WtXri23
# DATA 9pcvLy0vL10+2L98dXExby42l6++8cbytYPFveWr195YPgDRc9Z9WzSxrFQW36NqnHXYatvBX/SLAGlAQ0yB1PRU8fLj/FjRTLWP
# DATA gRH0LldbcmR04RBrQP2C317X+B8MN/CLq92CB8bVq1fpFXA3+GuhcEDFZGIBnqr7HYQbqg5n6E8fDpu/jEoEDpxggaqUmlKHxSFT
# DATA 1BskyvzwX0dxGN5WPAdE+Z4EuGIgi+IvMWJLh2r7LwIfmsindS1SgH9H8BqAna4tVBJ1sRkX4mpp2VAKu2TjIx++z1l8MlH3MVEX
# DATA Hxr5jgLrHfnrOcmKaRR1abgjcaYCn+PdOC8I1yikXpJa6mcXLtC3O1qOQdor9H6O5sSNHIETOL38XnN9kAwPCMnZeR/bdzGRI1hh
# DATA kD4Wo9s2LiC82kE/efdTamK170MoFpb5DnKwxb3Ox78dD/R9XkdGsBzwejkbHan72qD+pnb5yB+3R6VB1nvw1kJtsVzO9tG0Vyp7
# DATA JdSrIv7lcJnL07jM4lJEsFhyBQs+IXS6UEDw9jIcaYYjGKTl1ka4G3t+NY/Jl5DUKrWCvUJvC3YFva0tZYuL2Rt8NAZSxDt3b63e
# DATA uPcODOz4pDNqg3kQgk4XQKpgykuvLdSuwWkIGpMaaU30n/Mnrf4ksSIuBQd75CZ0lXB6QS9WQ08s7P+8eVUb4JmIT6swqbV5+K99
# DATA xq5l8/SvVKqKxjWc+pmoCHHXvWp8LHYT53VG8SYWezaR+O36T1hrahDQ++kv4YsJYLGo4jBLGFl1Ui3u7AqrNoKkil0cCbl1CuGW
# DATA nPlOJOMr6imcWq8uw7IsXXfkaKNNszd7HmNlAnEo4UGTRTSgMq0kwTfq8jp0Puodzg9P+rA6iGcY63LIuUGtPg/zoKWvWDeY7RV8
# DATA vd8b5AYoM/Y5rKNbajcu2qACD9YwRkeet09E44dnAQWNi/fl8Bak6XZXYyQGI0O4lOIlGXWGsFeLDngRGl/EufBtbTFbumb5Vow4
# DATA 587HZSjwm/w/LZuh4Gf0qmnNs3cQFkKGM5mzveLUnLfW6TvgnBU+evRIVxiLAoc+euxTsCy5gK/KH8dfByS41btNBwUPUMFD8ogk
# DATA kANRzcMNh19+1T4uOMI8R0DBaRJZVGKwoprcrn7FqLMwBQ38Q4H2SyMk0Gw8PqW5eHwadpfAxmuJ1qOnvUfdvCV6isZXvVjlGXVu
# DATA bIaUwum9QWcY4ilPRPs71+1LZkg5c1reoDTXZBZy39DYAxl60iZyKtgGOIV7J+0W0+GJ+jOD/1wqlcte/EY0c5vmrBMvO7G8jM54
# DATA JU5X3TUYkCVEA33VScns2ErKVGSNbCVeKceCUi44WqbbKWqxmQgBw3YnAYF5oKES7d7Ai0rcZcDTKFmPb/4cNQ4gyA8BZahEeRlg
# DATA n/ztB9sNB3oTfmyu3lqjvxBvUiJGwt8aCDIto3sBB2Seuaicqtyttc3Vm9v6V4CqWYnBYsJDC8+rfjloui4YtIYxwPtYQx0DcJVp
# DATA eIDBbhaAoU74U4t5XIBpLJ5pULiFck0uOnwt9OR6lSwAwg/uXJkAtHnvHM5SQXJIfWfT8VDRuOtoTJRJg1mABK4ThPkh2hOhwWdG
# DATA gB7kPzqBUA8fsLbiwcSOjVeQk2YsOD7OJAGO54qDSzXoczRSsz1texJEuYaeNjNo95MeF5WkVtW6maKEYOmEdkST+0lvy19xgkt2
# DATA 3vwCfa8+ioaKOQnZKfcURmqYLOp9JTI5y6zzPzYPRnCkNjud3iPfa4E72+u0QKB95K0u1VB27uglrK4soWNhdlQNXq7d6bxQFFef
# DATA U0Dja4Da8WjqXL74v40bjZonRtSfYRbFxOHdVJ0qlPeSIGb31fmpToC8VdopHdN2AB8kiM7in1u9k8G+fHArB99J3Jfi6eYHKScp
# DATA Qkd1zpdxB5tTOwE9wPTMN6gXuAAN0yP6wy4B/xazD3tv0IO8w6V0r91t8Z0PLcC9Ycbzzv1ZvbO+cvPe1nZj8+5d3ItozjNCu+qt
# DATA NRXjvYEqhyGlqC23Wer0K3Y6k5l0sT/MsOzI2FpObzGUUI9TRvTpZ6D57D3MS/wBVf+t5C64qkMWwNHRIM9tvvBqv9PsdnPGANUr
# DATA etw8TfZyAHTKW1myiqkFNXQ/V4glMd6tudfuYMAxY3kTKi9KE3THU3sf9eggoiFWx6jHO6491GnGbdowWqO/NENKNJeYnmrdGGKP
# DATA hBt2YuIkdLNUQ4eVQKnaTn24L01JsZq6AgCYR3dloD37dHlXuiZHUgnEot91UztLu5p+UNBQ4sX2aoMEl7uba6tbM9Y3xG2q/SGo
# DATA 6kXvBjnIO01ODUzF7Q7I9LvGqEcbSmd7kjnI4PzyP2wPGzN9i0eb4/Rn8LK5V7C24B+kHyC8/xBda5YoIsyNn5KJJPFGjBuiutOs
# DATA HmA2yeUlCKZya4N4Rq7LebyIx3B8BXb0Qu2GaxHuYvxl6FZQETH6gA/E2DsmIvuEHGPQwbk4ktrVdK/T9r3DdgAQ7m8oYoWco/D7
# DATA ZrO/0mrxX7cGPQzo2xi0H6obObiL7Donmnd+2qQZ6HsX1uVtJsVn5EGj5aZacoaYrs1+WV2j+vkAiQ+mDtw1249VzSvqZsApkJqY
# DATA r67kibKArxkwGpO5RZ01Lt4ILAL0hg4c7hf8Yw8b/CWOmkiaEz1i5pO6orqpPvlQiW5W1zqenRPIJnAqi9uonrsNVT8npp42d4pC
# DATA BScvLhj11wvlE1tBzchyIL7Fd5mFtSvQsNVQCwc3LFa2pREtMCRKENriaMFQ34v5oMVvAVCnzloCCEfmEsvqZnVgtXM6p3F4m3nv
# DATA JMUU1fj1ZM3u/lEEmz3MkRmFt/YyZb78mLHzyeUObcyuSykbNErnvFCWZ8+lKjPD0RR7meSwkanjhfBeJ12cyYhIXoUBttRz/RBm
# DATA 4Ct1O5Gs1Uim3rilUMtB7/udJl0AIzdNkXFOK/blp+LmUGpZ0bocBEZg5iZZApkExKGLh0AslK8d4yXxL6l3EUWzAcW0Q7ZVuGLN
# DATA 47rNZkekrtuqRAvcOld4YHpRLOEI3QZfuVVR/5jkSuqJk+nIuYsEmAFmXunj8hQtgpar4Zx+PCrRSe6Kj2al3eAElqwRiwtXBR9w
# DATA 7Dq2TeGQ3A8XY8ZIbtw+Uz5fu5wrpiyAMfEUZElkxUHQ+F0tLhuW5N6yxKi3KpVzdy9D+/ErzyBhAOHd9FP0ifNM3yInJSspqm8r
# DATA MhWl2Fy85n1IN1n0x6EZEDDiMVJ36sQIXXYGo2ufhnBy2lD3XooBimMWFqpACgJO/shCX4QrGW5GpynT0lxwxdE0WitAvQuI1e6T
# DATA CNmWi+FvhJIsshsxtRoKzrqu3fgenzhv4PT08iN1bD3VkO0iRy9CqvoTRUeCSYQLebJ/AfNJsrT6P5o+r2tli8pcT6RNqpTGbxlQ
# DATA h7Q6ZEf5Y3Y5V1SEqsBJWW2nmNKgI/wc/iyjSa7fdvLaWtZaMWJ5nMGGCkLM1k6X950Im5tw4AExaV5cl3zOXfzo4VNQGhww9Qnk
# DATA WNF1L6fwbcPeGEoGJkOMtOBAluBfzrmsTUNnxFZqidY1aZ5M68IcEfyXiIZqPGLB2oEUdvTK7dqKTUV6/WwdouqxA8IEdSmhVO3t
# DATA IYDjtfItoMPt5mCte9CDEw5cRDL+LeCSGmhIytU1NB81wdemBOahSgK5R9T9V6In9UZNUK6pjjRHqhtcQvWuYbGpdS2NvdMRztgC
# DATA LB1UmYGvtIs+yg+TN5PFhaVLFy4sIV1gM+rRleSCfh5jATBG1nFxTxLdOAZW5q0hqseGzYM8wVAGcUTwF1lhzyGVB3TEwhYBrjtA
# DATA iD8unCAcUDifuqAvsKG3i+IMtmJT0mv0sHvS6XUPv5mGdeVFjQ/7zcEwL2yb0z5hIU4yr04XSvCl7u+oPEYdp12u4/bhQMtkdI1C
# DATA s/v+SNykGtwS+LbkzeOK2QqwOg1czvqSIZDlCmVv5BeLC+p/3MfXX3/9BkxMQjj2pHvt9A7b+4rKkFjo9ps8GrQRMaHdHfWQcDD+
# DATA EiJCH0KnVTfyTFU250ibePGSR63eJPvIK+vJwpzJnKL3YE/t8hL81dv7YV0Pj5xmBh+mONK22qN1fxNjpC9Pi6e+zNGxGHQw/mvi
# DATA cdCXi/Vk0UvUMcDrC2kEsYoM7+Ck8wrzpEItb8qJhu0afq1uqc09dY89GeV0VU2zLMVMl1BtkQHjXhc3ajfc1YgHZvJzYjfSKGgh
# DATA 96I9pEuyFkzMYwJhScyEqUdM3OUJvTJE3I0xHKgn7A3XT/mlCNxTPnpTUHFSJZop6oFgcwFXMxspwQAztxvOrU+ftj/stbswn6UL
# DATA pDyNTaO8uHna2+hFaSJLpnSIigMoUmtFb2PulPHiRVFlxRROQju91zVCvJXUdMY+lxNxLyPIHnISjh9An3CHLvSuLixAwDPIqEMO
# DATA aUa4kEbvASWCmU2rR3xC7UkxqKLly6i5v6QfcNwenYzaHQAwftA4GTYPc72a2QHYj77jUOjF5MqlouNXgE2o3XFw0N6H1B0JVIxM
# DATA VolZx4Ri6W1oyfej9099KvNxgPuVehWOhr5hIOBzEKTOwqa+PFb732Lb6f99K1l9vN85GWJhSLMFG6g/yB/CTCetE/I60Ht/SGgF
# DATA IInqA4RcgGKpu6DLFWdl8SxIH++lyNwJn6c2kRj3jxQBlHD9xZ5A356/SRZ6i4uLZEpZ6F1ZiOASk+GORPsi0rOJykzp+H7b60CK
# DATA HmEtaqo7YhssNPxZJbly+fLyleLMVcBvsJZpabsiK/lIzdhocNKF1WgVZOOiGc1gafISNhQvZ6elWkcjU0FZru9A0cdRKfJ6mB0M
# DATA T7v7JV1OTWK3pzG8DOaDOsGMm0L/NCb1CP2xJhuH96q/ydVTALH1U6F3RqcIuITyRoHrU4axH+wSGoU+3UB6hMrBdA7wnXX5dm1j
# DATA FZ/ng4H/nKWf9jHGTINJuglmJUQ7HZQWIbRJF3/Q7nRE8cxgoRnkJnqON0OdhBSgPFQRYyB0EFwCXNcJ8qSLTlpx9CQCk2UV/4Gt
# DATA r6gMSPBk4KujuEv8MoYri0MVZOIho2KaN/G61W4edntqq+8PCWdMF1ZN0eZavLJ87VI54/yy6cnooHoNIgCgK0MlPubqFuiowrxK
# DATA /BaNT7AuBwlPSyK9qQ1aIF4JcQs3eycdkqwO1MWXRGVgFijjyTFYfaP3xkkagNMoUqFZuY2anBG9Jr3Z7OKlQx06nVPcWOLsuW6c
# DATA HcQWUUwdoz1bGnMG+xLelgyhg9apkytus0EPeKdo10fw6xWjZN0bNNqRxIrEvQ+6NkkbAqy33wOqiZ9tBZQlXwVrSKxm2G32h0c9
# DATA uSlQS6r6f9Ktu/jHBI9NheoFPErCr4w8VUY0Mey3kpWEcQw0WRw3H6j7Ih2YAKCAmfVIdMN0j+2cqOhHJ0pcUnXt5+0+uM9wffu9
# DATA oxyVhXpsWbKp5g5CtpIHed4nUTmy8p3mqfqvYsO9E0RGp5EQ/h0qmAEDWjJXi42nB6p1d7u7FfLvZCFsVrhovblspxyoPtMZZhYG
# DATA jI/9ioT6ba3F6HJ+zxLpDsq6cphqaZLbPOl2UQYKjGf/bhBKDVgpJmAsVD9/5dgJGVNEqGMR/Z11rx8XIXXQIGT6X88oyjpYURiV
# DATA obvGVgg/gzzA+JDFaOvW9ZrU5bL2/tWcSKB6z/Y9PUu5tLJ6c/xkkoI/tTMRuROYW4BwRpMZUIp2qitnqCmGD3a0LlJROU45PXTV
# DATA 4q5IPtFbySp+YfJZIVvgVkP17Ua9CQpn9c8I1/zJDNNn9TjBJAonX5imFiePE0zT2WeBjOYqqaGGQgD2bzEwazq0V+Zuq6+u6Xij
# DATA ggvFSXt4hHwwae4Ngdt18sMmZmAET3u3MkvOeKCRaDUPMAJwmKo/8ZbGIsswS9ZzyMw5fIS+PMgt1WUfXDz8+9aEU9/Y5XGgJGkI
# DATA o1rsdaEX67+GEPSOUf55dHGFTYdTwwJs15doL2P0OcyhhwiRH00Bro1r8PQuQmUU+FJpfeQFpqHBYae3V0ovpGWPYkGXBxIWwPp2
# DATA KPd44IjNKMFB6vKSfmPcPlxA4fKkiZwI/43gmH82qczBGeJpOK/PY5tmgkrRaDVg0CbDuhghq+DohlqkYUT1rTQFCEVv4YB/O8HM
# DATA RxTx9OUvXv5cmwmjed2BxpAo0FnaZcjeBOCAvLt4sFh6FibezsGzyPgUxHjsBO6NpluHTaPBf5o/U7mCkqVwVB6Q2F3Cv3RoLOfW
# DATA yPBEceyDOiwQZJXoN86eIZkO7lKwcRgMVQCCgnKl3TsZQr/EY8XJQK1yGuwoygQO/gq2ZumTQO/jOmJ6N6PrHacc54QU9Iu7rB6R
# DATA YdJV2mFCcq8sgd1EShfA/mvR4sqlMV4ooMrJG907CREdV/M9hIcjIDjKo6fY6xfkNQqW70+ZsWqYOLV7PoNHYVflZGA0FQamIkLU
# DATA vHo3/3jQRPCbyOOqzvswpjuhXjWaH0o4iIS7d9JtdQCXbGbXSNmr16aT/jyoRGhKC2f0n71peaYn5SuCESdx9rlOHPmU8qaIUwpc
# DATA ONCXACbUlfNePEFEYajmZ/hML4PA4QPgO6zoKTil2dywjGL81MUxdzoYJzC9Q5mUBB9Wuwb+ahCJeuVIPJ44Vf86U8YYZ25+bcDX
# DATA 1aARjRlSshP/5cNIEqFJqNIbooBNoNQydRdcK1Efp+Q0lEjakKdOKKbBVTnp9x7Bva83HEKAEohW+80BmSW6+SNRGV0ShNNlsnGy
# DATA 11EiGIo8j456qgV93dSmw2b3NGHdC0QdZEKjQ7W0CS5TALiC6Au4yEi4UrBAqd4KE8G5Ilwg5GccpSMaxLQ6dXavxuisGmo28U/2
# DATA nQfdBWRtyGUOe6F1xnhX1HKp6UfdILRXgV93G5u37q7f/n7yIf3Skrt5sH737bu3b9/9wCXJUYz5GrWpbdJLROgrUcSXpNOSX5K+
# DATA A3W+DXXTV7fnEh86DLBbC26Sf1F4EBvM+53e6TFFBGKdHMo34S573Bw8wIt/uqkrTv7fj36DgojOU2t9+mGvaXFNbbD7XQYXYfgP
# DATA HR9qb3wii1ix06zJJuaalE2+TJmsTDdFjjDualD8H90axRnp4zTDa+1chpIQPPCZFlFr6H9H5zBOLoHOFqI8DbNmi3AxaIPYTSRM
# DATA 05Q90q7bPBayQOQl5x2DqcSyeYStxr5k9FDI34B+Vbj4irJe/Au6nsFqE3L0T8gFLQwFhcL/Q1EA4Kf+TN9uxOmiv5Pt+8lcEHyA
# DATA k4GwF11NPbqwkyb4dcCQZDc0OMPubqxWdRy42UafQ0LzzxFV1gYcTm6M2JiZ0PKuk73JPBfhzDifF8EWksjQL7jPoORO6qgvUW3F
# DATA A66affTsuoetjAcRrJe+JcbzRWdsRRGtwwzgh7iD2S8RAIrFyZYlGtAZT0lV6gtMMvURKXw0ituTsF1Ae3umGPgwqXaaAZoIu7r/
# DATA WRX8FKQE1Th/gmOpJNZfEhHLoXOIWw7BoQj5xiFET5GcvqTUvzrp7/MsbDAlWrQ4xOYbTGHPlVKKmSeWoslfEfaExtUqh2P5vxAl
# DATA /ksEMP6FF3+AXrCqyrBCAhQKa4NOPiOy9GMZFHGG9QzyQ3XdgftDfNC0W6EK9LXdb0U3nXqYkPpYR5wnfYyxQlsj83rYWidqRasW
# DATA tSO+8XcjsVwWkasSgbAzyGXVfnM4fNQbtLLRYwQ0Exg7FQ2HUyEEmwrPYoUvc/AHANG4cV8ucyOfn/CKaHaHdmt0Q7UDJon1iKAH
# DATA ErpY3mCjfdmNqAaOrhum62uhIsVLqpSDJq7dPayzCa3suKEiY/Z1K5QZAPUM6nYgk5rCBn977fbqFsxwIOza4YrDJWIdQaM7mqnd
# DATA IZOxlmfDPVZMo7BOShxA754STjr6y97XF/F2t5U/nnLmvPxFBbjOTxPrkm7YFoKmxxh5mu7KfGRMw0iehFigQQcdi5C6ZrSsO67d
# DATA cOBObWuB7AueMgGjQeFrcYXR1kL7wiy+ZznEZnKKw0HFBX3iXZlwqoChOz2hVbRVOGJdESyN2utqnp8gzOYTR3azRIHCTEG9ZXeR
# DATA C9Oy4XGqz3KsmYQxB5HftiFyzujznALwd305bHrvimWicEJhOv7NpSI40maeCQaz89Rwh+jZ7Q1OssM7BV5HyEEO82k9/i0dz0jz
# DATA /xQBXK2xIHOYz0QTk+lCILt6ExM0MCtx+AQSNBGhFWrMk/jsTucdbMW14OycD8CS1NGc8aVWp+zdqS0vuSfL1D0cxmTR+ke3My8w
# DATA UcRJVwMktNJplQoCCMZxjuWehd7jy0qUHqtzpq1uR124ycUQBcjpPMquUob7M2mw/LPiY06y8RFqp3BoCX70TKf3efE8lBl1K98J
# DATA a3xznoxajO1ZvTDPYjTQKQb4uLJlNKXQi+cV0EYZ3R199fzFH0izT7emZ1GtXNhZEIR4Pn4/gzxKuLRM/foSP0nwpNyZiOhhpv0J
# DATA NQJT+SmX/JOJQ3XyXIRi7m/FheMZ32Ceqr59hjlPYOCUNoSvEHgTsbPEF0Jtw1div9ZuRrV3SkzQ4AMvf5rZDLvIB0BtaOQUkWaL
# DATA ZRjNK+LSCxKmlV5IlYOYmLxr0WF7gM6ih/h3tsLJqDfwjdEEqR1bbzSUDN5olMWXcEVv6PzVpbTXzwc6zGj/qAd6kToDKAIIMsrC
# DATA oCzsMSj8aNDsDiE/I2L4gYxTZXEbv5F/E8IfpFGGQAKdK7U5QLEaXUaqHLBelRBTBEKMCErw9yHBEBNzSzHdxvCoSluJk662D07F
# DATA A4dlAY5f8JBB0IPn3Hnq2kn/UCfrA+zP9qgqMr1CghLQqotHGkS5KjJKgrFKeE1gg6w69R5rVyzpYzFgVx5TE003NFTlDsjJKnjN
# DATA nY+/1OOgt85kjABC0KylBcWx666TJZKKUTtDRKmsWtXxuteLCuiAysIC2gVpYjP2zijJ2ZPFi9uwB9HEVgxOW3FnjxEgsfA9LXzx
# DATA eyYsypIzsS8AAj+cUNOAHZwgCHJwOKyDUn3i2BSlTeoYhafa1SgsKfZ01YnWLihv9w1by+rplJ4iFarPqoi/oj5solWtniJRNyix
# DATA 5sQmESe295fXAfiS1WNClbFkV5R+bVcM0ZaZsRXOgGEqwExw1yd+x2CZwaeURW5Ss8Qp3SUpbMuvHrMNTWYKEVY94+I7n9Jum62X
# DATA rkQbdHlxYerWx0PNrrLOK5jqrLnO+tLb6Wt7rpmGhC7Fb3Ua8rL0lOey+A+UFimU4Vdm5AALt0gMvsDpAT8ipE4vltigfHjJYMVn
# DATA OjSYrVL4EGADIVYOc7yWPZWQ+MwYsXxQX2xqDboMcK1hjmANlOSHO8cytjIeCbMki9gS7Zbw5yh7iTQx66bOpy4FWLq7lFIElDEp
# DATA yFOBgCmHQ6jJaCjXOuln4LOlAXjjiyiEOLuI4BxNzsz4puQv5uQq+aivufOgjYx+XZUkWPMZeixEjVpIWkGNPhJ9HGTG75q/3sKU
# DATA BQmbQUUGeA6zIXEh3pcFnVKsYOX2bRehyzEj6ixeeCEl/A35um8Bx9AJ3knorScOtgtMGfXX5tLk/kfzcTgx/U4nDNyzHUUUHJ8y
# DATA kLUAggtTkMHoJo2yRRhqjIsw22yCg0Mss9mM3MBdRGfueE+eKorAyAsuRbur20snE6e8d9jppQcNeJlTPERmkSom1udfDs5F7Ayi
# DATA UQS/xdJZQ0kb9D0/KDOz9bo449SKItr7EzoweZixC484UyJBGedkGhOvTuL6zcVkJIcu5g77PIvo3hVFcsehamzU4BcNPpKHsUMw
# DATA 5Jr4gz+xp+P0FDa2Jr3chl3wA6L1UnmWQcXu5oJGCyG9Jw7R0uH5Dh7vCi73Crxo8AvnRJ6wqEVzPLkT/q1f2nTouuB04zx8IHI9
# DATA 93mM9vwo2sCSJZDYhWgeXN1slIdPuDnj0croiKS1rnjWIstn7Gc25sb9lEkxTH9mO4K32XKEgfG9sxEjIAko7bCMwGl90tAqybQR
# DATA eG645Irc7vZPRg56Dfr91KzJEy5/5AJbc7wN8WVcpqS4NMtcJ3BfjMQQ2aSKyGySmshJbY2lZqKgmbbsxOZ4985Grv6VY9o2LVRq
# DATA hfuWOuDk28Ciohu4GBWxBblfU6zqgCA4ZaJcDaZYC3zeoOfnYilGYVubRD26VGmatCAy3ETZqE4pAMQ9ZayBlnRyD7l0g0tP6mnI
# DATA Q/AHfzmlW1ar7UthFcizgGhIukiMNM87g5zOzO+zOa7xpz6sNeUHmWYm8oboLTlye78eTwADFyA18Otx9zeQ/Y0NTzQrEa13Z7ss
# DATA Fx6LxrYwkURo56pipUk708i9lMOIfhC4ezi3oIiaQi+h4qrm3zKMRSfMKxRv0uli+Twd0PaMGfugc8B+3d2YulZOW1OXzDDPGXQG
# DATA U5tGoR+aLHZ0pihMk5rEyCsixdDEPnBCK7sG0wS29jFmvh2eWjwA9XdGPlxduD+UFkQGhwby10ZD7DGO6C0HdZqkRy4m6DzlaZvg
# DATA YCCCamaBRoZg6M/RkRLT6IaxcqYjGbsf4I9Sv6Iz/TnEZj6zXaXQVBfZ57p4b0LQLl/22aEq4/j64Y8G8cVSyA7c7FOGFcfyR1lV
# DATA voXtn0IiZAMNTxfNlvF9aabj1qStk0fJRPZGOdbEeJyCRSwgkrQ48kI24+avrxAsqmm025PvIpMbXQj50Mn65et//5ITyq1iFYDW
# DATA NiAEmRLDTalmhlP4+qudgdpe7gjMQVqfQPiYWSzRSkRj/6pifpQ0UGO/+K31mUZHSc6eDY6RzyfnYQhAxQ1/mHZTSWuB1pNThsaY
# DATA R1BW5hh1PogmF9VfAWnVKMu55f5hKdqCJpNjA7x3S/JVOaaxrSXtvpphsAZk7b6Rao2GB0itvT+SyAVFk4RoqHN+8Emg5tZV7xaA
# DATA HeOHFUz7EuZ6KQpD8YULtT8ekrb7IdyyKTRlEpI11SBCWIqvcuj1cQ4blJdvUdvCap7CJyWTYU3w0HG4ZGw7l+g80YyBXG4lkKBF
# DATA JdOl4bk51W4DSanRwOE3GkCkjQZPgBM7Rj5BcwKyKQQFAuwmxPSpTRI69B7/t5c/V5v3U4q/KHAwmxqNgM0p/oIJmUGcIcADAbmE
# DATA AEZbp8NRfrxKydDlIErvA1Vg7yvJe/kp/wVQ5fzn3S3+A9Fi/nbr7vothIPCp2UZF7mGqhlM/dTu7ndOWhqND/M5DWtJF9EfcPzJ
# DATA IP8hgd9QPBiGhp50Ogk0kH3D05clL/7dRo2+/ISgYxjKwwSvVFw0mV9Q1K3gyxTH4iY9e/kLQD0712r8t//633/S/ylGtNcB4UJx
# DATA mqx/+o20AdgWVy5dwn/V//x/F64sL5u/8fni4sLipf+WLPw1JuAEwmBU8/9J1//1118HXqMOEDLA6wBdDIjV+fVIL9kG6M9B3smb
# DATA QwArozjwxWwpe2Mpm5vbPgJPe1kQU2UmoyN1lCIoJIdxIZRv+xDSihzlnT5Gix0BhwW4UfW2d3J4NIeFzJ0r2b65USUs5IO8CVhj
# DATA aPyGSHbbR1Asw9Oj5sNc9S6H+A+wNbcy1bd8gEHyLSV17IG0AXh53Z5xINiX5ygCLz/O908IvwPw70DoJizSOcDDnnZqByw23Z42
# DATA niN1bstOp38lpuxE0e3/cPgfsP+vXrm86O//pYXl/9r/f43/pSfDnO8g6fW5ObURhqPkLNkYtIfHzZudNuok6FcyxrAj3Nal9Lt9
# DATA fDi/j2XS8nX+9oePRrIYSGyP8j2ywpRNC1s3725ggrO7mEwT8Zj/Pi/tUHKyIe6cmkb19722hzWAblTyO4dO6JxmQeQKvx/W2KO8
# DATA uADchlQ1u9DDg5MuAewM8pMhnI6lQe9RmVOx6dTfvUfJ3/wN/JNxpjoH0UA2hLEpqSptVV3wWf64ryZoZYSfdkHs/PDDxHnxJmbj
# DATA vQW3mnI5+H64r+5Nw0zx1UOACFCV0JzqJx9+6FxbZvrmYrKoR8VFWYgeuvFlNcqD43SKawLx+rSEXyf1N6NV4e+ymunx3FwTMDAS
# DATA M+PqJv2wDde1ElFXBRPK6HSseg1Asfna/A92FqpvNKsHu2fXxlXz96Vx9ZL5saxeXHujubfrPNF/Ly6Nvz2fjfLhqAStwPxD1hUx
# DATA cZDtpHegk8G+RopASL+SQmF6rOfuO8nyUhlQgBVlwLoxROtaF3Ub+pyiA0Z911Kbpt2EzHDXNSamohvOMz6RkmR57X8KF09w80to
# DATA 2rJmv70NO26YAXLdvW77Ryfqapw8gnOwprY3jnecjLnx+flkMx+eqLYx2WHSxAO7itdWjZxX0e400BzS6KnOtgb5I2A4PUAcHeQP
# DATA e/t8jh4kg/bh0WiYmWUzHVZk9prZX/ppWa8wTr4/ley6lyAvSfaPmt3DvHVdG3RRGjB5mxxYBPKop6FSoqCOWk6ovW5nUC1owRQi
# DATA IjpMH/Cimugh0SasWSXRu7ZmNy38J+v2HpUgtmdxIbmQLF+5rP577colPOfAGxa3Ri3ZybKMNhCH1Tlrsw0iVK/TSg4HTTUcusLu
# DATA 9wZq5P0e5D+BXMSAlXiixCa1DogObjAVM7W2IFLo2nqURLkJ1NPcN9CKiB/tLDLIYG2k0xEtNY6RxaDYguq/Z2IeYh5pJQpmX+t1
# DATA iHbPYM7HFVyJM549MXnjsbPMzKzVkZSBxFk64yVTZ94Alq2GjBeQiToQWriysSaizNpNtZh3wDJz0On1BshAiRRaK5iyCXC+MVH2
# DATA Ii6m+VB1p4DDv5WcAS5lEzT9NQByz8eJIihVMGhJfxw2NC4n44pwgQUmVFF7utk57KkNe3SsRvLuFvieIA1NYLJv9wZrxJai7LZi
# DATA 89pLzhs81Btqv9NsHw+vS4hy1S16Cki/ahXIv8FWYZs6M92H7cAD2FUDUFthH2DiVFXzF5KVpNU+OCAEZLQ9INKtYjkPFMVbtgoJ
# DATA m4aKjcFe1CScJRfmk7FjHeO+KdKlv9AIT2c50AK84COA3yPfrMtzQJyAuL++zlNJNOrsF8v/J+4cyfo154e6anI0ZsfIeXEEn7JJ
# DATA txUczqIec0bb2sbhTpxyviO1UgdQfMwozSpmVWudqKVRTFpDdjcHhw8pR3UdEP71/NC8UO0Al6j2jRJDzlyijMxkjyRLwNs/gRQR
# DATA JZJ538qoqvdJi/xWRuLuW9mw34F7XZYCSnXy1luQ9OvNenIV9nigPldSbH8EeZ6BHktGNkZ8rWa/P4/mCRricF4L1vxRtX+YljPq
# DATA zcZhuXQW9QlVg+gSwOAWEmbNzJM6CLNbK9srN1a2Vhv3Nm9X1A3/cS1ZqkypZ5tAu++0O0o2rinW01gAqOV2q5N7r5bpVVDfGLjS
# DATA cP8oP27SyFXrpaJulbNhDmjAG81BU5EUQRrgt2pp1fSmGEu7DzzNbQk4KCQBU9SupIEI1Ag2Le8zJV5rSaqax7jAbb4Ecoudk5TA
# DATA 0wY20/57EnRARAJRhNhbIseVhhuiXOJnkxixnCfrsLB178bWzc21je21u+uN7bvvra437t1bu+UWX9nYYKeGSpAUYUJ1m6v3VJex
# DATA UqsszkCiKJHEpfaRl82B7Br0lsOXxac4pXoD4jZT3DXLaSqLYI9f/AEeIYYi+BsYHIqfCeQZND5+jtmcLbJDgFIR17D/+sVv0H4Z
# DATA x2f0MYUyjLnSc/e4PbqJDgHJojqWxEgZq4/Hyoz42+hsh9upRLcd2uFwtPcoDdmZJYFKjBoq+p48vj73V9D/NOzu/1pVwZP1P4uX
# DATA r1zy9b/LS1f/S//z19L/bqAcZddeewRjJhhQs6p9izeKQH3i3LLylrqBYbpAtpgBp7xySf8CRZD+uzecQ6x28HvqtPe0iQ08LnSR
# DATA Qa7/AlOp+duk7NBPRvlxH+53VOHJQB1JexTyqGsF9xY4rOdM1RTBwEAL5H6Gnr/onU0a3IPWLACgGu/T/l6/cfvuzffKNgMi4Hy2
# DATA KP1hC6LvOe0V5UAUNlpCTEdUUMBLp/deMiWBCgiFsq3G2tbm6jslibntgHDrTKOQQieWU8YaXkvp2vr7K7fXbvGpAkgVLgqVB0ZL
# DATA 4GO6IRCLGfT+bAGnSh3guXpaKo+jqOALV6+Wp/XI9qRxB06rG6uNjc2191e2Vx3oejyaeEJtyqDLfsog41w45zi908rjf52MVfiE
# DATA SSRa2EkFI9wr8C26deBSdMwH4UJMWQSd84LINQtcKbnTmozJN4lAdvXd3/gDFXbXltQ9ppBCzsfAI9C/YRBLC5euYdju/fuY/kiW
# DATA hQDK3qBV2i+DPmwZHvFPJaUvLl2lyEH5VXmW6aDIXpSmsDR70cjkWBjcxx2BGwHGFIdOJHoyCT3Jh3DCG6WPwCaz1fBsls4uXGBH
# DATA Dh1xitEfYVTxONi5tjqdO/386Wris6U4z8ptPVfrK++vrN1eueFsYx3cTAGzstV1erOVj0CBM5Ttr3sR0X5tBsgf2YMEbDTNwdDh
# DATA GbOIUnrUG6JCfm/QbmEYf9oF18qyg9KPbZBC1O+tekoOu5BeAnY1JMr2Z1r3L5blJt1Zqf5ds/r3gDpv/2xk1V3FvxShjlNS7J1r
# DATA 0jnqvGDyLXkmKQRi1+YRmd1gRBpQTiZRdEjTP6Tzn5kMXiCQ9zfubqILMwEwGMdU6YUl2jd/QpYT7IfcxxQci7Hi3Ef9CutS56mq
# DATA Qp+qljXobajeZHhzk+utKkMgHwxNN2wGigIp4ByoZ/Bb6+b0b43lqX//6CSnzEXw42DQPEThwxRWR65pFTGsqTV8CYe/4g0Lr8Jy
# DATA 3IG9VtdjMVHYTG2T6n53e3tji2veXP3f761trt5KnVPH6GwHlqwrumrF6Tc2795YBTamxCzSW+gUz+oysXIyOuoN+E5aS9Ib6kKt
# DATA 2AyCt/nXvw9W3l9trGys0UmjrhfoLB4tZWaCAUM/AMBQQ8GkmOJe7KTfq6rby6PmoJW34C90iUvVfsoW1P9bTK/HS24Meopb7yZm
# DATA VuG25GktgdRRQIP2aOzNPVxRvKGvwN83CVysA5HmFZOZcUgaVIAroAsafpfhf6HcNdCqqhu5Vg2xag2V68Pc6NcOcmAcU+aIAZ4V
# DATA ++SBAtw8eXPXUrz6KqIEXXSzU6Nu0A/SwqFhSzec9R5oexLTD8XHNPehA6RXALUrCHn1BYAnOek+GNZ3duEFsGHqdomGg2/RIqOr
# DATA 3+u1TtVkwucX6/iaTVnX2wclePrmpQuYgQb+Uz5zJu16pF+6YtWzMfUl60PK0BsnoLDNQD4v4XN1GR6baUbXuzp63FFeai6u3u4r
# DATA OZgqKmejHum1UJpTwpydLvKD/fBDranF36/V62kPLctoqaNCmVlSr7R5IT6LTr0Y4pzZs24V6sVYY/cnZ/sdtQc18SE9wtjHcyUk
# DATA 7lK5/qYhZm3srtOyIWefb/bb82QMnzfG8PJ1NfAS918/1W6uMAJWTZcjAzA4Mdd1s2wAD1stMpWLb1X1w/rKYNA8zdpD/JfRCIbl
# DATA t7Rhnf/N+F/1rer8a+5HUE851l3ZpPoMyu0s7L5FGvGZezyfXsQwzfze5tpNHWihK2PtumI45VLZqKzUuvj6KqFLIn9PAe1i0MSf
# DATA AHig0U5BqS/JrZPg4T+jp1HNFB4OlUSVQUBCyIhCeZhIF2YbQNx0idCK6Z483ZeaMl9tVV+8DlwG/ZfwyqAK7OUljvKw9wC+wPCh
# DATA o/gKhWFXtIMVi0TFN6jwksFtyBsGPpp0WG6svLPaWLsD/w3lKbxa66t/tp3Dxb45OL2lw2ZKBDAC6WF1JkOkCBxyla7gB72OYtBO
# DATA RgMdvkWvyhwWrlViEHFmO8yCGalAEXA+jZwHdSk+kY40cv5iKUeNGhPZS7wSTuKnVxHcg4QkaAuLVF58F6Hrvy9l859C9KeCXLfN
# DATA 3RlLdoTEZTOQ7iK8Vr6PCZwh2q/KwO/oct59WDaUuQNV7mqoPygO/0VRycOICaISCNaiN0QVgjMSdaFRCzsomYHY20p5ts4zuny1
# DATA SsCZ1Wpf3T7wqpMzsKYEwKNeFAN+FM0BPlcLigSW2kngLRedC+13b9zqpQO+yIq7Zf70He2LtixQ/crNm6tbW4231Y4F8ZayMuI9
# DATA ndgO6Aktag3mRiliPtyiYlmbdNaq7xU/zlugY38IN3o9J6R9vJ4Mj5oD8v5IKEGM4kCnIustcD/h1E8psuAGMWdzY8bhpDjnnAsf
# DATA xYEDSviObf60JkaWRva9KoADHs/pXC9Ql+0UsBzM8zUs6egy6oZET8ZvedwEYaWxL6IV9UZHAIdfUI+b8Yrv8pUEP7JJdeTEZFAT
# DATA ZCPQl/zXTBpVPVcOIAf2gsHxCL7kLMWlUpNxNh7rE4QGVPPSlu6kEpoGLgxnFy5oVqwxCeRdmTNV6lQ+5lPQNFy4QMs3jlyWxdRZ
# DATA ZDtZMcF1nKXoMKW6rgk6hbGr3/DPuJIEZFNhmrFHpX9vVM9kr/l9g1LGTd+C6rzUeog7EN58b33r3gaoB8xdM9QEQZ4kCRRmQPAq
# DATA DgIexg7GlD0VC8StP5VkEQafUTIkOBpIeqaRglYHNYV6+yNcrT3AAdHV0fJAh6SeyRxKokX9cgdC4nTL9rCi504HXqt7/GfG6b55
# DATA d/3t22s3tyPTLGcXo/7O1Nk2AkVHR9EKZcmm5mv6GzHvzdGoCdwLIClCykCU81SnG3TzE4t50JXwFLgj0y/Dfo4nBfWJjoEDbQlq
# DATA xoue+nZY2rlg24RJLpeD3WyGgKFzXNpxGEG4G+IPu06WM2T4JXxT0T6AHEVZm3O5lyFOSljFlCl4i1oLSGCJ9qps78olthzgdzsp
# DATA RTpAKjPPokD4/eR9iEoz/oB4wm6BrEh9gjYr+gPc27tBdZwx9a/m/88Rsl97GNBk++/S0qWrlzz779Kl//L//6vZf7dOu/vq7t0F
# DATA YyEEp5Cnjet53Bu0D9uYzLYps8qQC56Fvkf5CgU+zOXzeCSsu/yEs5JqY+zBfnfU0T8AUlF9oX+ayOmv1YYMF/5XsRa/t/p9UFBu
# DATA 3bvR2Lh3QzH6xq27d1bW1tO5la2ttXfW76yub2PkAwoikBpmkP6g9FaN3D12kvuj3Yvlt4LP8cWFenbh2ynwsewOWPT2O83hMLmF
# DATA 25GOGnvqmKQAal6IIXZ7g2NwRmKOVWjr48NXXsOJNbKVj75O3kwuLy6RXyU7ZUGK3vvD+/f/t7e+df/xwkL1/uPFg/uPrx7spszC
# DATA Aiue7HpKA22wap2PR8+MwDxa2CPoSWiMEDHkhUr5GW0JDJxC5gK4olSSS5eWo+aJ8w8QvqQRmkoy0kOV0nar20zNeVLOOpCqlU3T
# DATA zu3cAQ/gP0tQnRNBbYlDYNEAfYTH9qy9B5UA0AS2BVbfy2jNTbNUTxiOTz2Cf9XAWpRJDFwiISsgZkO2f6HBz8sEBirqTqfk5YJW
# DATA O2bhsfaGvfgh/KX2TQqwT4NRma8SA9MD4YgZ1I5YJGELO2z3Uy3xn2j1u7I41m/Kb83U3itQPefz1LaqnVp1cVeTMSV30xOJliuk
# DATA fv1Or0tHu6rAslxaoGXJUn25gt90BbR5wpzxz/PAV6p/pwabNf6huntRPZr3n5Uv0LRDCrfzj5QFOKQSMooIhxvtUtOnoBFHbpMp
# DATA T7Fxyc0iKU35bmnRWYARwJNZ+qxuRytvw5V9+900sv2+Djcg3qMAUrPeG70NaDbeVgXvGp6JWsyB1Tg5mLF8o/5FpfM7GC0sXUou
# DATA 0D/ibRfgpmA1FsMkxrbU+X2HlpaiF7PZ1hezLTZHTd9nSAzhYrJYlpsNipfdYb4abfF6Qn1qM3zXk4hgc3RAf0ieKe520L4qmQl4
# DATA Bsb6IJ3irfbBpibKm5urK9vTKLai7xxF9NW8WEBfEbe0QmIzpPSXrWKgxkZZEmJo9h9wmxV+BmNrrH5PDVf8Xr8RqERvwLft7uHa
# DATA XW+LFvTv3satle3Vxo17W993NJ36k9N23mkx3+PVlmurvZIQ1gRckoYlJMaJjkmGNAn3xiY9wxw4BKZOuhKEmbeFCvLBFU/7+t3t
# DATA xp2V9ZV3jOrI6AsnJPyW7NqmlA94tn3lMG7bglMmDl93HooB+QvzhcegL2k1EENLlHHhxeYke5QKJqiY8ZS01LGYfKeOrANfluHX
# DATA 4pUi8cSriwV0OLwjggsd0OiotFhZXLpmHJVczytsNtagaIzHW9R1fo2dv/aK9KKTtJ/ZZdW5/mokCIQvhFiA0H/jOQueh3WNbbZ3
# DATA 7CJlZcTOSvEX2aasnsr4h4ARRyYwFoPOLzYqHgqBSUVaUu512zGQoslzePPunY27W57aNsJZwttdNN99OaruO2fzVhyC5dyByQJ9
# DATA HR5j7hTZl/R7zjclGOKMZquIWl5wREjivs0STxwqFzMoeikunaz16BYkMlfoF2Qr3dmNNeV4zXI9URw1v6Ud88OtFyaFUEDQ/S7I
# DATA 8y7ritBzCb/dIfDxXU/di++0uhuvEfgktPLQmuomdvWO0A8cQYjy0ytJaHnp1fiBFoAsvCVzT55MpiJtKVR9wNs+bTaj1sCd2x56
# DATA 4Gy+sIxcE+cfddNWSYOBkWjcRc8ZT6lbdg4wrqS4FQ3DxwV31H0OvEr4llhX3GyxvLO46zifa5y9nRpc/sBT8XVV7vX0dUFHPzrp
# DATA oWhABRdktpqWfowDKWHJihZZSbve7phPobwSaGumC+wqDdGKC6xeSSVbgXffSfBaWcKa9DUSfsik4em30vLMjMW9HMqZo24u1lS7
# DATA uxGFhS4GyiicVHUOoi7tW1r5hBGN+K6+WMbJF3MtnbSYrHQCktI0MrSeLtgDS460Z8Kja9dd35BGtSG0wjRcaJIQ+d715Uh7VAU7
# DATA OOwfXVh0flyndT7KbH0Z2SMDVODJDJvulJB3XTjVxwywE/i58CtxTbNhSwcJaF9RAQ1t1qJuEnoeqMyO+mLXeirJxEDO+a6/8pWo
# DATA c+c81pkUdWOkTUS9BkvOhznqA1nHnXFGiPJcnC44zbRDHqI1qk6DI5i8E1rBCIgTeynoajHnmNcmkkdGVRA/0BxVQ14SX9hLj9vD
# DATA Ifr7OJvpLMXBKhGOB60uKhS6qB5xz47yx7oBnbCUyrdbY70Prd2Bw1YI06OOIQCMpAU3Ib5r4MXJ3hbsHTW8NDt3lYLdzWEF5kpm
# DATA c68Qsln9HIxC8k8aRLj3xQRSC4HORQpzWIkwVw/zET/Ea5JeAnSS6iPkyaZeg3FM20Lf7oSld6E66tCOXcfd2SXGd1fW31mNMXa7
# DATA o3Tj1GfKDOY9C6nPEXePey3AlWtZ+f+V2ekkVuqlM2Rxdq7IMWYCc3xFqVZ0Vn8dJaSpku65mLQvCk/ixTF+rO+OBSJ1cdeLT8ri
# DATA sWT9Xr+kmvdDhQKpOertF9aHB4WWQwrLm2x4vgMSVRJ8xz4FeGFsnRz3h8blLe8OwZmoOdxvt0nxXfn/2nv35kau6140f/NTtEbW
# DATA bWAGAB/zkAwZkTkkNGI8Q/KQHMkKiKBAoEnCAgEEDcwMPeItSzq5ccouu07q/nHrVCWpnHPr/j2WJVuWLPkrkN/o7vXYz97daHAo
# DATA xXEIW0OgH/u59tprr8dvYW76waS2IrOA53Bb5AqQmcP4H4RhwkHBt5HiGnjFPkmQ9KIEPUNUZvsfVJYyjanUxw00C5seYFAOlpaY
# DATA e1r1zuNAZmJIasrwx28vZFGS4iOX6hC3G/6oMBxwyeWpEX8SjfLNGrhxQRFqR36FTszJSiVvU2dn6z33xC+fzrOxqCxiUqFIF+JF
# DATA 1g+KM6QvrUgZOgZmcnSOv1Mowm5uNYTKsTV3dO3lVLpcLmWAABVxbWn4OsCOUNaLmDRCKY41OpfXSXvQOwQphLN8aQ/DhtU8b+Iu
# DATA mZQJL8LCfIZTz2nBMI2kqQfx7luOH69OBuZIYkZBRVNkylXJWUJgx9aW1DYXDaYnCHZakESjh67pZCGboAu0ofhIatd1BQW96Rb9
# DATA FXlEVoN8fCZAnFmgI6Pf/gU6jyxiVJoynil1+Cmr4KcJBj/n0hMahYXs0vVgzn6Tp0pmnrP1ltKI0Y6jOn6FOMDEHErqGIMbeizk
# DATA Zi5z3qkiVCaDc1XTZAVn5LM3erTlTgek6l+Yf2P3jW3uydHGVYOpqmPATeu88JeBmm75/530jhjf70pdALP9/24v3379rov/srxy
# DATA 99r/77v4vPrK4jQeLx70BosQNDE6nRwPB7chSmxrNCkLNsH5bCF0tD3QcJkJXFILOhKwOB2vQHana4+P0N9uQXkFjk7JGw80GbBy
# DATA pSee/E2BvD+F0+BLuwEm4GMgq4NEkgEvv9l+gaYX4cKlk3d5oWi6EQ2p2NF0jD9xun77QLC9JBLCGgMga1XaQ3zSivkyrbZUkLIa
# DATA VyhgSZ4KZSqbCnhli4lsiVcJaEEClsHd3MUYr+qz8IxXZaiEfjVhSzZ10Bzfb3SxBkH/FhjJcXuMeCQrCo8Er5iQJOIC7Ik6ZZs8
# DATA 0sou2yfcdHuAQm8wswRZCYK4O65tdzYeBdddTK9cGpxyTjKdSMnqxHAabLco2UOvbMJsABK/aDClCZuuZ4yKtPt0DGVazVCrcZNq
# DATA KtEZd7bGf0u+mDtlnK+xOg6DqR6LlVmDVWieYIoSJ0eG07T7PSEmxXqhuUFnMUdUYuDlpcFS6LKKpZXhFC+1nKUWFpMwoa5a+o9S
# DATA QiYZ7aDPOjcLsjeMGEKdl8ZOiIVynljf3AWQFeORJB5OFhZLaXbP3mGnWM68qKFk5+AP9FZTnf6lapnS0pHTuuUUbZ1qrsIFORX0
# DATA 5LkDenL23YKe5HAkpGsF3fSS7azMRFXSrtJgErxz57bT4Zr2u8ahemOpmG49UVmdUrgFzR/l/JsMKUtzAf81SAoUZk/ECACjtldr
# DATA icO4s3FzSt77WAu1nMMdajYh2UvEF/CJRKlYpwyaSLFUa+MQR1zUgudWfaJxGJ1G65qD3WSYLQcfiBrf3tna3GvVN9flNTbxPsF2
# DATA Qor7M7dFA64y0SZlIwORrmVECaL94fJscMEJOowjHu9LcFRAmxeSGQblF6x2UjWvBuvIMiQmWsy+X+3OeBjHAWYoUMHeKoRtMkTA
# DATA 8w76VmIeSy7sJwDDD7fkKxxrSxgE4joFwRxEIPiSL2eX8NHbJwe9o+lwGnNcLkfRxuzJDG9JDaU5GBAgjzfweeNajemRAt79h2OG
# DATA 5C8YsfgFo5y55yztg+1DamqQE4O7sXKcsdxUyWaiG+WZN5+VRQUe6wUvaVmNbsbCOvSjEtiu16oXzEPdnjD38ceEJtTfepWJ6VLI
# DATA V6oSYF0AmvUkHbvLy7rVwrT6yJ6lEk49TnDK2GCVNbJJE95/C9IAWH73YrVM+xOtBIwjAlYUzdRGao1eR2Y0rsVMNgi4oDkEmw3M
# DATA xmhJnT9EMG1V1PDpAA1+WGRlzA9VyaVmqUk5MY8740pvuNgfTsCPelGHCyfgYCwnF2MQiJShrhkzO46EANLjc5TdqEVqVHlZef5U
# DATA 7b6gJk29rkSEZCOtkOfk7bPZ1AeF598/0W1M/3D1zHqKZ9L9JDoBBzXfGdaJIC8kwAckHoE8N6oLKnCeAsmhjqRxWN6BiYQaeHiB
# DATA gF03Q1Cddru4KTqrDIhfqlWhNMvjgb0x6CmMZq71Bf/ptrHiquxRRvOLygucoEIg2FiI3ZATFKWRmoG7IX66a1JcKjRuGi81yRBW
# DATA o9jxTnsEWcRaw+lkNJUXJ4Q7VVt+Y0kxTe4ndQsUoXqAjDSsHONP4q91poCqDVsb0LDMwRSEIzxFMkYmfJ2i/MtAKPFkSD8RDkWC
# DATA oSDEyxnYXRg6xfA2pcQz6PuFraZMlhjvZADxRO2YgPsLdsKjEPK7TTvHgXFigOSZFz87/xRwkoLzby4+vvgIM25Cgs5PLz6B/JnB
# DATA +acy+2boQM2DC/0HA8EqgsN+G3vMCE4fYdZjljr4ZQn9hMBMn2G1vzv/AuCbqBYnaWeyLsgUAu43Q4A9GfSiLlZowEMF578X7/8J
# DATA U4H+E4CYJ8tYaw8YYhRAjKSMww3ttqMTNI+FfAHhrEz8qc99ZTKPaLOrk6Hqwfe/xDTRP8MkpR8D2pUYGX9uVHHDM9BFZ2YVNaJd
# DATA FoiRMhQS/ZMhgyhAkCXdUsfh3kASkbwEhMZwXCb4lhyAL9Ka+qvAJJ3zF6GbT1UeKJIZeQuH4fn/pGzZYjg+O38hays8V0vurMjk
# DATA 8ntE+IKG/Ryzar8AYPwSteqz4Hli+Z5V4SL0/6wSmCm7GdBeUPUvRIHwMiCDQXLYi49tZ1y9uASz0FwKnUSA4RQIowdVLKZrViIW
# DATA JAkp4zhr+YJCwNCb1OBhefq59qBzbJ8YebRhdgswvC8wwy5kIf/tbHS0FEK3VGgN119mZDVJxj3b3JH0YBi0hmNhB5AUm+YoqEel
# DATA Dk2GNsKNQtEy1SXUa3b3/x8rRfAfFAd6qYFg6lCQVqVAdofRrGjdl1mF49V7Oruiw0qMQjTRkAJd62HFdgcZzXE4EOhJDgdBXI7R
# DATA lbURlg/5TbhXbDYlVghbLyhOqUXWQIbGQmUhXyIDb4u8EFXGcM516tufRWX9KBrVCJkbvmoUK3ORaMODL8sCRNLpXwupQNW69byQ
# DATA SNbiMCWz8EfSgqfjlZIhWrDCEosVpSd+Vs2YflJdqloSn0vjmcFTmDqllmQuxYW0IBtbWiKCYQi08CaRpBQ+yuXBsIyqgRGmK1DX
# DATA ACIM+RDmc6XLh+CaiHsWe4jADIPY5RorHDFuwfHNs1yzndAbPOukrtl/Fiv1N7w4aZO0V6snoUkegWXBxMRHLqrJvFihXAewm9po
# DATA +LMg5i2vWLDYVbqC4uELe7UVXZW5B0CNvzatRxshrkbypINv1l109QsPpr0+CD/a3U+/PSccmK3BcwHBZkO06YpJSy3rdAruW0p7
# DATA KLk3rKhjnVRhlyHbmCjfcwo8W7Dct3AiDR5VTHpuIbwl6Kal2RQzD0rLaWU66eCUH8KVQvja+6+dvNbde+2d1x69tvu35Nvm9fpq
# DATA VN9gRdMcrlmI+BBIjzBwyKIoVFxrNI7sUkGjRwKGEcTqHZNSYEHrV+UihKhkM5izGihSO1tIeoRg40qqBcWFLEcyajeRvnQmy/em
# DATA NFfY79Iv5ndSa2ONlLpqjJZdh5E8z1x8T9txa0zwnKJArQKTuJ5GrgR1MG9hqILDZOkUVy636YBWLv/9tIfpc9V4S2bpBjWZ5WrG
# DATA pxvgYewWYqY+OZolGczZ1KjY/bUQRlNhSzkgg60TgycEIqZ9yo0kErr9yo29WzJSHhi4sFLITaxSNveb+JasNWhVHedlszEm5GwS
# DATA K9NsjoOWmeIXmUIwthuVLjbNeuLBh/WZQByHVVmqq4jxMvCGt8SmGUvQFcM96rc7gokBYFL4ve853n65+p7SNDP/lQmO7Blz0qUq
# DATA bGSeV0NBU01X9WhBg+w0NPPVmW6txlg5fEUV4sEwSSy1GZJ8QpWVIqd7lHhaDNdJQpsz5TbJX+TQJMYBetCbtLjRkoMbU0tDlJTc
# DATA i76ZNeEDnXFDw4Z46olXTC3ZQjk2o5g45KmCXg12J8PRCFHSjiQSbUyXKsFqIJkXJtLqxaLNnF0WLUviLB4gaK10pxIj+AxNwOv3
# DATA K4m5pUYrjRvKvd1IcnLxQ8pQHhjim4Iyyl0KIDaZKupZG/Q6etzAAS65CZjL3Xg96XfaQl0NBP0U7i0V/QHbnl1Jde2S+5JVxZVu
# DATA Re6WRyP2PBl+dRy1+xi9nb1LvYOPmVfgkWnsd2fOt+ORIZEbAOpa4lshXTl17Qlp5aeZb9Bhm0w+gBeXvm0kNgwtYGMZyFVnO/Xy
# DATA 4elflGYVjkGsW0VwfVByfA3KPdJ+fcNnrN+jai9XPskZKpPQb6s8EEv3A980ybmvibU5kKOOAXmZ8ydnnlTsXXFuI2W54EPdtElz
# DATA BunfZx4ndW6Ci5+DrjEwNaPnX158Epz/Fs6ceIlzEXhHABUghZU8aOse1dXHqDX+6vwb0FaC4viPoDL+BtXln3EHfj3XzKRoJnKw
# DATA b/8e3Oq3TyGDBylnrl6nwpzj5k15ttBb9NscuOLr0pkt1CRFB1Prhd8tv5yUOAFZBEPRqm2XNtn8W6pG5bWDdpzjxn/gjkXe/qQo
# DATA hKNlQUFujWPMHCSdlSur46MpsLNtvFOQRk7R91qrJbaNVqtovAkmxlabXymESstPMP+gDqkBmcSdIScCiIW4Ii1mqK+UcgRpPaN+
# DATA l7ScFLZF4hObZeEXWf3IxsaaL8K6QXOctLMjiw1VgFMZjijwU+aEQcszik1on8MELNNx39T4ebtXRsUBtjJjEMplDJuB6L/TUVRT
# DATA CcPQoFiT7+AfeCvWp0r4VTGMk4KTqrFLk5npHRyWkukeYXEAfIicvsRu7kh3eNOwftt+E0jR8hjlbyPPqSGH09S7fAhfpemyZCm8
# DATA jmOmAiTZWLAE/rfG7R+gay4X73qPJDZO10BHG+XXaKASbH8uPutVVlOHNLdRD6ZqqkEyotY3dLeaWVPLyRdNnmbtNlLtbz5MRdOB
# DATA Dr/zSQ6/WwYAvKLOEvhLmQKUkl9TT0usEjDvi0lrod2j1UIKaLWAqbRaocf1lNhNqpekyszxo+h0dl4OMCNEDvrrGNyMwvN/w638
# DATA c9q9cxqELCsk2JXfDDwmU1Y5l8gwyjmKMK027OjfXPwaKoHCyKAKm/wfoHSovxIISnzBrYHESFj1p/juR2jJQxlOyAQo0pUC8dpH
# DATA lGgJdOX/aOQMx5Z9AbSLtiysExBo4bRZg/AMchowSPGUUiIVlv8yAriuMv4LD6pXDv+eHf+1vHR3+a6b/3tlZeX16/iv/9j4rx0N
# DATA 846JOqIxIXCQdj8R/xW/KTYnwSwPehNIxSWdHFjai/PFgCVR42X2xBb7J/iR4i8fEYbZF//s48PmMiNjG/1xnRqLX+u2VGK3kuG8
# DATA Z0pNJcsLnuXlHgBW9CanZMCtWpDPdox7IdxfCis/GYIDPURPw0HmA+nTTh7tploxNByKpN21WNTIRlacfKO6cqepcKU7wzEgqGoY
# DATA IAxC1x6tlNbNgENQ+KoJa1McSvGTXsoEIDUzwjCuwU79wcbu3s77oY3vZCI7UblH/eFBIbwpsV0tz2TpEeKpeJ7KDY8BS1Czg8dl
# DATA fZBsErU6ngnOkzb3AdS/trWznkzIDCVlQtGqOUs6YpK7vGfqDGjcBdUPuKRdaaSTvbruGVCvKGtEhCQxd02a2SZlmKxoNuhuoqfe
# DATA jOLkCvy0/SQqe+2hBNcBDwLQPi8xbwMfC/YEeYKaaOeG5d8eEF4XHGXO8vRRC+wv1dHsowDnhhj0/h4hpAysV6RgCASAwgxJHx81
# DATA 8xbZhEt2CgvFkl7xw1iaNL23tQXwle8jUe/ablFUhozb5eOojUGGW2i7W0Yfc+1iPTwMyIeU9P4naBtg7i3DUMSBL3rW7kiKlUnr
# DATA iA07gOBZC0ERfctxLkN2ZF738TYOMzwz6k5fJTZYqPG0hzp09TMhrNOaYx2mJG9gpT2sJaN4a0UlqjVdCkrGgguLZwn+hS97ozMM
# DATA pX+vGxvWC8uokGLBkPEPRTtAYSAoOabUG/dkOLMnj327fAhBw8+XV0r37pyFfsdEKCkvC1/b2txb3dis7wBmZ31zb8veSBQhz2NE
# DATA uQkNIBd+MTykp9MHfDEew6eE7aYnYDGF42EwaG+4mPmgTz+uYkVmVDFPSMlZMioW5Q1kVhbXMuItUqwcenecI1jGExYDXvo0oIYK
# DATA RcYRGISq9VHGVOSK8fHCAxlFViC3nSCGZFxSQxXXNGM4HcOBRyEi9SDFHEDP5rhzi5L7EbmWqYDx0Icm5+0jOzGmeDwv+OBs0MOE
# DATA vQDgD4v58ZkXWFAvWo/K32/5MVOmOLHJHhzrZA6VbDQeTo0nNhuVhcbbS4lG2iCDw02sh7uaEq3odbKmkUrpRyKVaKoBM7G1KUgH
# DATA zLMDQCZxVtdTxWuUcR3gMqfuYVyRuVDDgakETkIQYl4Wlrzbk0IxCysxb8qUgi9nihlrSiNDvvdwOfH88tLSUrGYDZ+YPUBb74kt
# DATA xJ8r2ef9myM3cTEnyDsxu4YtBzYtV0MO0xUCATqEnblSBhWxMDNZci71rE+GWVh4WH+wukayJaU53/2W97+8W6DEUGB7Bwbqophq
# DATA ASlwV1Kyy+nMrjl2q+RISIDg6WiEh+UZjUhrKS2F1BbagLUzWzpvuGlRYVEcRYaypjWOhNgHZwXpGlGV7ojSaSLbA6+YlO41XoDy
# DATA D5sBUZAe+O/4jikbL0Z7gTkZ98ysurRrhwGHkJGpLkeEs1JgtUxjHmFGS4mCw5s1vIwZhmF46qSlRcuBwOOiMuUUpDWYjg5yUqmK
# DATA 7VCnYjJRjucBtaXlUUW529XLHlC+5cPJZQ4mV30ocUPhD7W/jiXMGwuFfNZMn56NroFhlQb85BkiUVQOjAGbnPWvV5xW+OF5tCyQ
# DATA dNCZ1Ty1BqjmXtfE49J3i/ki1b08Pp/v2SUi0k0O6igmcbOw12eKjA9j7CzKPE2ZdeJInDbmOGnkP2VYft6NZD6aOU8fyZMHjKnx
# DATA 0+FnlFeAThN+wO3LHCUM73ClZRwXZh4unHNnjqPFSx4rLnWkyHucyHmUuLpjRObh4ArOGPOfL1L8/jR5LOQ8ieQ/hXhQQkwkCX3k
# DATA wPwXrm5aO3KJm4KVpgnu4PsWdeM1JY6hKnOGXHl2tRAWJTW8sska1YLks8gVyVSsbTKklgRX3XxTWtOaqVxyn4MzwvKJ9IfC/KNZ
# DATA 4gVS06ONBzurextbm63drcc7a/XQCrSV3kkcfjQiiBvN1MXc6ufpkjtfJrcfQZoNgoWyjJa4u0HhWo/OT9pmQb6YoPRXajm4dsoA
# DATA 4HJS6d8ebew+Wt1beydpQQTdOtcv+DISN20w0uWKZocQYfPPvnuhZEw91FFLQLJADfKciK52bH2RdaMOtKVNMxbWUTKjG71kpkZP
# DATA EYRWUArCWcojtNKpdt2mpxmzTsrLWOcwcPtSTcg4jgUqu8yZqwESt5ERub5TXw/TcUvzHJpcJJw8o7Zb33l3Q63CV1GgiAOx/6PZ
# DATA q0zIUNLyRbt5DHFwYgiCg/HwaYzK69F0ElcWEpJNwxO5dNO3cJqJdJI+DevszNSXMOG7AkHKXiW1MOKCzJnHAM0tIZMDEdCSSCKt
# DATA poF4GAdN3ZOcyLY6416D1xO2lAUr+ZsgW8wFwLkCFpKSShquiDHINSdnrOtaD6B59KNpbg/cVkzrnEWRq4/ubzx4vPV4l6Zkb3Xn
# DATA QX0vnC9HoNF3nShwSQbCJ3iXk2sLBQcqIsQQvaonRE95AmgrEl/Cs9+Z8pGZgiAsRAGubzA9OVDqDLRYIx8JGBiNMdig9jcVrIhE
# DATA BB9FY8BRiBFTCBHHcFFiFBtojJTZGjyOMNu2EsmxBVx3bq3EfxJlhGUJvApthLGsEnZFozJm8rkCwmCETFC2ipBVJaD2pDMynoJZ
# DATA O4B8mYMjDdu7LaZPnL9xbcHkQov4IWgUf40ZOtgyzInKSvoB8P7Sjc4Ap4QaTQhQzi7SlICfvcPDCNUzG9u69BMIuASwzqCN7awE
# DATA m7hDCHEO6Lg9MNwVIUdoBHCFXibhyJDO+tbal8TynomKZ2gg0iuYpT6QAql1umAuwnukI3QYN9HDs6aeTIoO+jGzhcarqTyMC3iu
# DATA fB5ZJ6AcHp3Fp0tNhDph0rtk4FnaMX8mIJXSAczWepxdjQD9arAn+KSaEFhg5OQj+aqcPtivnkTIesfxcW8EiLUDgjuSB60u408m
# DATA LEu+3cIcVe+eoR/w7Rw5sb6SxgNPhneIo2hDPG9rMkRqMUghp5lAL4pLII0upOB4KtsPG3sqrvVHJX/3p6RPS2hfIz8t48pw7Ngq
# DATA VVtemdO+5BblyNkaETwdZDTFs7BYzOJ1XkGUGaak7iJkF76Edx1RngdyfxYwPl+0YXaSmc3MrBJEwXTZjA6lSwX6Q9lRqVVmrmQ7
# DATA JimPPzFA9iCfhrxR5O1r+ia+hLineyHFPOkIZ7jumnuUlESSc5kVZu+e41z0FwaapFoylm1OK8hLmdq40ktE+RPIDFvA6ShlOnW6
# DATA liHpYZ7cXJOHnsQhPZGmVEqzcD2xhJJh5uRXa7i+GoeulDbQK76KtRgmnSNKaJL1+PLO2vKll6jhbJYwbmgoBotYbZQYLseLPWNI
# DATA uImXULVmOHmmIytgal39IF8GDxGZ+djuPe853hbN3nlm+pPk8iLRvSypBoXTQftJu9dvHxDISpimj76S42S6mprahckTqYEhB2eL
# DATA SwfDYd/0T1dHkozyKHq5Sv1sVMUBr+n4r2Opupn6Vlax2v8nlezPPCCp6hTd7p4yJIwCWV6RmCYA1sA5d3GLOBkKfjcc9DqYlZuf
# DATA J8iuYwC0TDz0A1WED0TLv1zmXiq2n799OnQ8+3ciNPDq+8kFU9TSxlg/DYRkI1ck3s9YmVCag1bihcZP6ZJVTrId9rrPaIaN3JHF
# DATA jjUWqITCyFSvrq6/r3yEeFe1FNgqnFzrrHWEuRbuEOfAhNeOjEuSm/WH4jidX1+9tV0na4itts6nZ9doD1aLZWtTWkQBy1mSCaA+
# DATA 2MKJI5E07QoxCJ/qk8gQWCkWIDZ7FG+Wl5YU4kRn2B+OPcWadmKD5LLaqlrBYBUK3cLTRjlhUudTTIpaydF8pcYzbgpakitJqlJB
# DATA F+Yubaj6JuLEQpo+0ODJ2VXgpmi0nUAoCqAr9ibiOVYHAhQVmBCjEWh8MHOpVPbNkg/+bDFgbehXjWHqQ3U1jSqeI5d8eKadhc0c
# DATA oC3Y3dh8IOFbUXOv9H0mKbK6awvjGMFy1W33wUjE4ieYBhFREueJw1riSiC1upPj9sTQK8DUc4kYMwpUQCqJI1CFoZ5h8nRYlgSh
# DATA MzpKW0tbJsNBkqgwrmW3e4pQzam6AjgrrcnHSFQRrWoRxFkNQDDFvVDKqzQDVpcolE0dyu3gQkMEoO0mUhnuY+TnzxOWba7RdpVB
# DATA 9ybZSk84oXVPqwJo2Thik3mkFuuJFlrNPYSKo2HwfH9Aqxmz8/KYJM6T1dtLy0v7gzMz6/jJUBxKKbkSdbbB3WpSU54I8j+xxg4X
# DATA JCjuOUGR6Stbwmx97MpLBQByC++IoGMNUxMQ8fMMQoNvECggD5hdKpI7l7sYTTqL+NyiJhBS0QE5UBeLZooYRTX6O7iuULfsKdTw
# DATA xxhMLHhXTaYBhsrlvGh2q0qUU34lRKYpgVe6FM75AY18A3aMtk4pJxmDrI/8lonMIighblG687OikyWL37QOM5gbqX0ivaFMxuXJ
# DATA 3p3Cwd5Z3W2t17frm+v1zT3Jz6Q2JwdkdFqGespNb0QNlv1ox/4s9XNgFauz6hwwxC7ccFNHqeJ06amqGtrfOm+jkCNs2u4zOhZt
# DATA 54ANKbj3UJw5xQHuTfZYkrtkIEbI9Fd/1c7gEbAEEZxApjJSrsRwDBCMvD0IjEHEfVgrjRWfgFY38QR4qJymGkYeInMeYNShmGZq
# DATA MVKggVLCwTCcH2FZw/pkv5b/+dlwzKlv2oDMNuQa7bupIbn51ICXiO0lh/92v0UNcCNyjWYVyYKjfisPRSePkipRBdqnhPjq8N6s
# DATA 4vR59TlQRdWMzeV1poNy4Ymzom/9nLE/GKCGdi1Y6/94iNtUEskNeavZMeYSdKBOCgZ6kR/Uy8HFTVkdGaQscXMxaWioMnhHLXbU
# DATA cpH71DyoWA3y/Oq2J1GCCL3N8fmTmXxXAx5yqQljXGLSvVrs5PDz+fhmYiucsxxKX4XHBwwZTxbIO3cOijfTrXmov5jL8LhTf7Ql
# DATA zu6oVVjb2nx7Y+dR3QHfsBd31XEdp/Vu79H2G44S9NAvB/m8wzFbZQIpo2ktZSW/Stsmp7nMhKBwW6ReRvFbGsLlVc6deRSltJGM
# DATA 6zmrMhqnWUMxHQDUeF6ynGJmYhVn+BL+zClLwxsrq7LGWkILgEY656lQyMXjtrpQTI2r5RI9pJRsO2SvBVkCCdukcOM2GISSQm7T
# DATA O+qg98gi5uRGrrcq9jpNw0o19siSwZVM4AoCS1EImqjllvuA1Bezet+DqwpBO8RA/dx8Ft6qdy2bLGSeoZixvl35Yo5arHF0ynEB
# DATA glNEE08VxlPTAR20E7EbdJix0Qs4kChh8PJGUmX2knvK+SbQ6uDYqNN9rvyRGDMVW/ND42aGZJiwudmQuTCSLkyuGUqgqV5ZRECX
# DATA 2M3pdCq3foNTVhNpvxRjrMq3bWikNDAOLRHnlMZtrylXLlck+pIIYKbPf1JUL9r1sKLJxJOXXu+yGCMOwIewoyCvrGdMpYWW103X
# DATA UMoWZUYdp81liTm1Vihvt+OYHUclQTBYIB54OuI3jLT4jfocxBPsSONALKZBZ9NW6uQM/+RETG3CIyeXX0Zx3ol1XbNlti22uVrB
# DATA HflWhYz/DkxXZtFsiP4O3VAQchwbPNF0Ym0xfMcaB7hGEWEQfxX3fhoFfx3cu3v39r15vNHrm+8aspB2SgVPjh4oovuFcfh3njDw
# DATA WsEIDSg3b+1Xsn8Xv0cZTbL0dRBLUnmUQExSDps1y2HTnCbHQdPevChjGtG1zAe29nh3r7X7+P7u2s7GNoYI7dQf79a5b6AOoaIF
# DATA 49gfKIvey4XDkN3TCYEx49k5LsmS2e3Hi1oqlpeS6Z3/05ppcqgWaRr9uei8dpUsGztDTGggTfMAkznQ1upES4VhoncDxosyhosO
# DATA JDrUjr19XZ8/Cn59uSjqfKfMlAC5lLFJInJwYxqyIc0GN6DpQFDaK8EKg8qJpDGjJ+KMvFlf44X83x5v7Lin5bQ2JJwPYGq6ecA6
# DATA bH3/3FkL6TVvzsJMgU9Lfjefi6NWVbUZD16eRFr2iTEFPcSbw+XsLCOnWuqkQjLnHAsn4TwmB0sIHNF40mJe22LGGicjk4ldlF4i
# DATA 2aBrzUkf+IR5wGU2Z8mXk1tCgwmoaeTiUR4CrjOZHI/HNBDvUmlI9B5s+GTSas97vFjWt97bFAt/vd66/3Br7Uf1dTFaYqcDYR1L
# DATA Bf95MB3jjwWXzn25PfX9tOyeKRSTpAudVk9u7u57nkczU/jRNqgf5o2gmJ4hbi5PQJTGzNVMA1QsuV1RzTRSzPEGe5mcgWml+zJH
# DATA 0smWO4X203yJpvLY8/6MbHjZqzvHIv42rFqXt1LNbQ/Lsmp9S1kJX4W9mDKexpGYRfGlf/omHvqMcCIZDRNHEJ9Nd4f9PtQXkENB
# DATA ZeE/vc3HZ9G6Olvi1VsHL2mdvBpborX9X7ntK7n13rxZeB66pjCJlD1rd0KWmRRq9JELnDNmWdTyZ6u8vO3tEnaFTEvZt57Hy+sU
# DATA OSvxpOkUOZ/9an672MuYa3IbLZJZ9TLU78mQiqQBwbKX2feyDHBcuDKsYTn5X08zFs414CkmRgNO/iWMZ5czI8lMgVyLk3E5M+/e
# DATA VdiHLpuT79q2lGFb+q4TFqYyOjNfIdHVdGxrGB1BX8f+paB40lOp+D0cfiG9Q1wtZcGtrqjjDw23c5/tIHkiQTAIpSMll9gaOaUM
# DATA n53WQglsEs5GLskJV8K4FD5MioWrOjPmGnoOibQMGTaMTI6oY2DE9jhU2oPO8XA824lzfWOnvgYIFuhDUn+0vfe+jqPsSXiAOWwZ
# DATA llVGSXUSUsLojBD5ESCuaICyYj0v0Wa0lYDTroqRUaSjfHDzhcLsbP3YKJRI0ghvl7HK/sBhuy017dUue+qWl9bRrUerGwlVJdqt
# DATA 8yO4kia915/QOakPsdM1UUCF8aTlwZNnEa0ackZlnC9a1IwpYuDR5CmM/MyxOf34qluROXMSfUHM3N8I6mjVf7yxu7cbJpYiqW6Y
# DATA 1aSrXoj9WXqX3qHV/SSVmx6/qzqmZhwxTwza485x70nEJ1suC91ug+GgE70pE9Ab6rRXg+kAgRMiXWMPssa0BxyHEYExhRLHHIxh
# DATA 2WsnX64vTSWjGjani7VRdC4dTYItZIMkOFeA7ZnQEZ5iLous5SJV4D4hB21RHuGnljOYfj676yWC42oNPzBGQr/cORYvFvC9YgYG
# DATA uJXKTTzCW4fW33sU9bXjyWRUXdRA79XbSxTq5nsYplkug8pYwwT7dEhJC3XJbLcFSPPcjt81ohOr4FklaD4ug1/mKKLgTCGmovqk
# DATA GjQsdxBVVdFRvIcjxAUSzx+GyyuvV5bE/5arz+HqGYbIuJp6YjrwxnMHLILErfJ42E9zL3FLGh4dUWDz87A77mE6YjJSlqUOaDiS
# DATA +sPn4Un7WRlM7/DQ8tIJ6SCflbm/4e3wzK2AYk47x1HnAyxhIsYOuhquPVpH6VJQHfJU/PcwAiSFGzzvejBgFBbR2Cpk5UUq80ax
# DATA IrjPoDCu/bUMN8eUqOPK8IO3lqrLxWKlg8AMhaLzhLjFyAmiQCHRQNPvIpPnwGZ9QfA24FLiwvIKBaOOJ61RNO4NwZMuXFmKw7Oz
# DATA tM0VRrwhJ0sc42YCe8DRjr7aFurnMsg94URE05KcZ4qO103j7cBtG1+WwRIMwaBSZ1tqE7I/W288V2+IVpypt6BJkD0HJkv7G3IX
# DATA uADdNFe2SFPWWgtJx1VJMftycWfFRAcNA7uMPLOYAF2srlSWlyvfFyLKqDeIwhxMQRk8YXQebK3X7z9+AA+fiOHrwblt0hnVlkIc
# DATA RckPwjeWqm8gw7tz53ZV/Gd8XZx2R0jFMiLOx2/0MKFPWNUXmVYdD5VMWYYw2Ooi/Kuv0chUF1kPbHmv05jJJtBI6ZIkWZjl4LWz
# DATA WTyZhKmyFKbEYcFV73877ncO97L9i6sIplJIUopjwnajAJLz4ule0YKsoC9nLwHTk+oRaGrUMpWhqXr/HBrU7myNgjyc2bpNryIq
# DATA t03szI1sImRRG1KO0Z4xeXmVd/pxjKBCMqlvZXV8NIXVuo13ChL6DhQGrZaYvVaraLxZEfTdavMrhVBFuAPNEupyrREqfXpZw0AT
# DATA SAu694cE5TPhQw9rMrT9ZTqOFF8uT8d9vsOngTIAk+MOBmKV2ruVPyUeVQS9MHwEniTLHLSKzGsaR2XgO/oXlUSykYt5ILdCH2ZD
# DATA M2NkymUgX/E0ROHWtlEFJh1gDOnSdLK3HYhClOgROTA14a41RPZ46B7LvvZO7DSkVNQzLJOtKtQ5MqCYYA/+DoIYql2PxZ0YTfr4
# DATA LP6Bp2ONOAW/KjaYgpdSXJQJ9FrrTk9GccELMI7lkoYDvxp45vjb5JPRIBbk1WrHnV6PIaZZlu9ntTAKLcUvGt3xYVKyiRlAVzB9
# DATA nRxzMXj6Cryc5LnUNGLVAqcFJVvbBb6YqLly21NUc6FedSx4euglUPysIebzAn5XFjp6KdVp0tOpGXOByzqDOiQAmGrtZSbc5RkZ
# DATA 9bngze4oGfo2Gm9WjlyiVQbbymiQgRfstgUuXr5izSFNABO/B3rOUeBfBmFmtkNyd7f3Unc9X63GokElrNsUw5dZqbKMgQSNR4jn
# DATA VQ/9s5AOj4S6csI5MNTi2d2Vm6KROZkV/omJRafNbt6FmF2t3oCrjugLpovsqudnRLOaYu34CRB95Qyd0qxi+joh90pKbQ8xbZYf
# DATA pXezLZ5dYu3o7TkJnJSwSyR7oYZTmigaS83sCg0RIO1saZC79Ju/itnS4pfbVY1qlDZPsmTTUi4RtrJJTmNuCVFXNKyFZqNWC5vU
# DATA asE6bLW4RTDHce9oMEVgxQJ8bfcruxsP9uo7j0qB/v3O420z0Txdpz8FKqAUcCqWmy1xEjvVupak/wvJ3guXdv4kcWH3NBa0Woda
# DATA tCsnaFiGT6LRODrsPcvw/7Sheq00vQrUMFdiTE/zxFE4xozoLtpzulQjWnT+z8H5ny5+dv75+e/Ovxb//iG4+OjiY3Hhhfj5xcX/
# DATA df55ANcvPhaPnX9z/tn5l+dfXfzq4h/Fo3D/18H5l3DnBb781fkXleD8f4tnXojivrj4GN5+cf4ZlH/xkfVcAP+Hir84//T8hXjy
# DATA 64tfQOX/XTzyh/OvgtXtjbK4+o0oC2p68Sa065OLf4KCxPVPxfdfiV8vRAucBr/ABovyz39//kd8GQuouKds0uGurq3Vd3dbb69u
# DATA POQB+TdR1jeiUZ+Lv19Cabn6zZX+CV/+g3ieKg3M4i5+iSPyzt7e9m5Zj0spEI9/g734RBT5NX//pbhOr30kKvyVf/RewOgF5kA5
# DATA w3HxC9mBP4mfH4mnYIr+RQwcPQaN/VI13xqzi18kxgxd1ltvi7FqPYLYnvtgMNp4d3WvjkP3/6ZMHnZQtPt38FNO+9cwAuIiUN4L
# DATA 6C9ZWbBz0Ai8ZHRy6d7Skmj6/5LFyhHH3y9Ew0WPEw2WBkndcGyoQ6LfnP/m4hdibokG5yHLAJuHg4aD+Udu1W+wv5+Lr8v3gh/1
# DATA 7qc2TMcHeNqVtnR+I778Htr5iXjuixLexeq/AsL8Qv5+wcOIBFgNQL8dVxfZ5zB61j4Z9dEbMNE4pFBumsUs/m+qQbRKkOpvgXjs
# DATA lmFln4vR/AQr/kg8jGWJeeNXv+Lp+uril0DpbgFIo3/Cnvzy/PeimD/gSLSnk6HZyrN0pizZILpQaQ4t5IfzfxUlwzS9EFziiwTj
# DATA 8KwUnszfIwXCSvx5xrIWX/9HcP47MSc/Q9r+CmfiS/HU14J8vjj/Ld6hun8F7EyU9SVOr6QywdV+IYoUTYC74p4gyo8rsGn81fXn
# DATA z+8z6QsZ6PTbrWNJfO7duYN/xcf5u7JyZ/mevMbXX19eufdXwdJ3MQBTUL2JKv+Lzv+NGzfWovGEQrGjgJ2UQArnvLLa+E26xehp
# DATA sCMtcdLRi8IkMGi7d4LnWakNlr+pINLlyWtwfpLfh/ECxhGBNaffOwj4Mhwu5CNjVZgWKdWVU/VVsNARnC8WqECWjmWBdJYuWYat
# DATA Fl2MSwGeaFjJLY4CgzjuF27CwaCEIKcclnvY7vXh3MZMuhYKSeRz4JGC1/0M+aHkhdt1cRAAzit47hcX/525LbBq5pUsj4GwgBvH
# DATA N/Cg2BlJZLNkuC+Q2YoqPoaixFNf4tb+InSR6Q2BW3S+0Ai5J+CHCH2BRI6QGq0GXRKHtfZoAr0ZTidwkSyOCtX6ruH2gjjiZBfo
# DATA DLtZWeScEfIgaVcI40o6M2oKbI3avXHheBhPGM5D3ypR8iBz6uJaqPwByftKvsn2FvE2+Kb1nlCEEB5WjSKLrK4RBRuI+Xies161
# DATA Y+zBia2DeIliZx5R1CT+DvcH++P9pXCmipYOLCj4AJHwFi3lSyFSBCjMgfAI4jSLj0L2wPPCFxf/AMQAAuan+IqgkmSe6ZGBJAG9
# DATA SkIALC+t3Alu4p+ZDf73JO2xaMAUrBoPIohsvOhbWYqdKMl9YYqWQub4OQiXwaPefZXqbydqd9ETKoiHLjuCqY/+fgruMeAcDi60
# DATA 05gxayWKMdg+gIYqigBaROhijvEbeHGKq6SaODgFhX9RTbR1lYJZmA+Ez+4ufR+NcYMh+DnAN/TNiAZoUnnj3h10sEFGoaqVvdoS
# DATA pezuPpTRJnHQxYxViGnaixGTAHyFJoyb/6ZYJqAmEhM5+Gk0HsqsBhRcws/TilUJqw7C7jCKCd/AXDahdISc2RNYO+KXXnx2X3IG
# DATA G5uoPAlO6SUjkBg/A7YIVOTI5r+FtQC0RSe6F9mum1dRvuIDMA64yj17RcHiQnrM0BZi3ZNBu7a95yrn6uXnaY65ss/AcA4CCZ/O
# DATA mXDU/RR2KWNEBTcQV17gEehF4mySg1N+J63ghFIkS8R9IgEQH8AgaMkP/Ju2yJ9KA9erAcyThGGIg4Ph5DjY2V3FBVtfW99dfVNs
# DATA UJwi5wRcBPHuybA77fcQM8dgV6PpQb/XAUTjBBGIW4KNWfTg4zfMzDwljeTr4pakp1EbUp2Q+TeOq7JMyS+1w7HRuFdqTiWZq/Lf
# DATA EroIvW/AdiCm4Rsh+3yMws7HUjeGCjuf0HPxifTDBHOtd6D0akHLepe8BJyxqnQjEGQKiVRGoqwKPgaT3JoMW7F4cNCNC1ihTA5W
# DATA o+Rgy01IPSkJozIYPi1I2qhMJ51iBX6JVpyMCjN4F8p7Xwaod/sDjQIf8X2CH5zV/wlO61+TevPFxT+iSuKji1/bWZA8e6AKIhmd
# DATA zha4DMtXmuylt9XLiXE8nRGYsiSGiBPUsRhCGbHCQzIezo3gdP4/aehQZPotNip2ZC/kKEr2MoQspeoRA/yRoOGvUCvyhzDRdI9P
# DATA sM8L2Hgh4QcMYwZ0XQghR1bnWOw4lVF0Qvaj3hNI2Ak/WUDpd3U+KtP9A0sxrCeUh1LWugi3LdiTufIUn/9/qOz6HDfXzy1BDwRA
# DATA W541RUJ3TMXrf8TDjRpVlBMNeVZ0UCKkjyz5jFqdjBr2mE1sfEAQIMUA/VSseRwk4gxOn9uT4Umvw3W5A6fKsWwhbP7IX63omht2
# DATA mjVLBmIhlhWnRM2NZCAbZ7GySS89lDTR7ZHTTzcKzX4YfZLk8zIZkkx8SqiCkBSJD+hinYC+cwRrvIbRd+Q6jzDEh71ntbAy6cfl
# DATA 0DObCJc8jCuHXeD8BbOS8OlBiIYlwdKj9ombNQuuseEy0THjicP+ND52wgChvvh00CnIZ0QfBsOCEc09jJVPPk06BrnTuoRIxb7R
# DATA BeRuKDGmzhXzaAWbFxdOosnxsFtiHAQHgc9MUU4PWNFlMhO5cSKEK8lD4b3bb9zx3AZ+FvwfwdJw6fXXs3js+uau2eaq4AViK/+d
# DATA MnYYRz/gphubG4pxBGgjkLYSZAv3xJnKwRwzVUkVQlphV0MNKSYx1MxXiXXATj84KoSN7iBu7g/CW9hNwztDzlfUx4zUkARDua2K
# DATA d5SPXjQ+6U0o9L7wHO60Ov3htHvYb4NJf9Qjq3eIgAE0b+SFoB7ihD/07lFnSK/xW2rqUl6VKSConZRwwm1EdMJJjjyNAzHQSERh
# DATA 9sYoVslDRk0g+amnjWTbT9AdRYwosDj+MeYfKn8HFVLBhBOz8kuc/zMQhzLcEhWJ7eLiH0iA/woNvbj//IYNIF/zgU7QYFmpz16Q
# DATA JRMeCR1kOBPuT/aV4XlyixT/giT9+fnvRWVgsfpIG+A+wQ3PWAxW/czuLhNCZLFdKg1CdCs/GfYGhcPw+QdnYD9/Al765IpSsoZf
# DATA ZveoIKwi5t5lXgPO5obUhhRUCiTbySEI+pRwNhWDFcx2fsRajABQIzHoODSgISu39svNWz/UVyomeGTz+UoJEodiabPFlzSVLS0a
# DATA zdOPBWdA/+aQAySoteEt/HsrxFgIpHrZETNNLM52P9booPaeqwtPPC6/Lj5pjxf7vQOdCnhRXF605MK0hwxZUeYJUlyUqr4lZ+oW
# DATA BoCEt8Rrt8JkHIgdRmbkHXK1HUbfRMkxqaPza08cH7HgVg1Zyi3gYkTdWGwxb3PLMxMnGU5M5lnDDJKRbvG0RuA0N5apfsRCwNJ1
# DATA ij4PCes8Ku3OSVRuEPE2GwrxFKCCuMDZvMYhWsF10OXhj3BO/BiZ3R8tZsdtIrGAGpuML9cabXwiU6M9x2JSPBCtz5/hEfWLYHXt
# DATA UV2pe2M0eovNbBR1xAFRTCLpTJ5FnV1MavP30yH4NwagM+mir2NnQrqZ+Djq9+V90p8IQbA9ol0MO6JjJPf3gYb2xSc0Iidv0MUb
# DATA 5rXX4Nprr3ELDfqg5FTcYP4bFhclLdwKZRChnSA1bDwe9CZC1lg3IiF2ItuQtvdw1zwj7w9WD4UsU+OIr/IQRMSIPewCDpfm2vYH
# DATA 77Vht/A+i7zJagyH5Ij27EEggRCS4uOheO7xo3b8QW1JSHf7AzX6tRuC0dGY3gpv7IOSiDeqe3fuXGKAcPHkGh45MMagiHUlBq3d
# DATA hz419qAk8dbWYK0t5PBue1y7WRb/C5Zul5bvVpeWqsCnrK7vCMIS++ZPo+561G+f7kad2u178NQ2KOVjOAzUJmKPxfI3yLLZpNGN
# DATA uvdPa9j4WA2sMxae0JhLRcXkCoiRWBIUyTJClZ4pZyigA4y/AHwTUu9NjlWs5lhKsoavasMI5TC10uIn6w0tX1ba1TGQhTK9WWEi
# DATA MUMFqqgx+IqdNnNdjJJRILeUNS55U8q0HDxZk5mVk09anH86xkFx3wKl1cgfWuK4o6oBN9yYXW1XuyKty+2Kpe9qV1Dj1bYjuaFN
# DATA pg9swl15dGo5TUtV3exqTFf1+eo0SMio2jiBtitSGBQl8ym0XTFFaH/BTngqCZpmT1jUNMu/dDeIvKtWYl4YN7Vpi6+0E/ochRlM
# DATA 0oC2JhfnCsEqJs+KKSTD686WRF8NfhRFI7RUSvyiQG7FeOKGnN6DTn8KaOcBeGYcDCdhHPQBjYAPJHElmSW9EU76MoiUl2XVGExr
# DATA NVOwJ3fKNIZXtFBQ5CVvPQvr0nzGTpdJGwEPkwVC6Vc2kaBrJGGe9GNPPneWX8BPiQDbjJ6g7GLdhTb7MJ68MguZF765+Ac6Pl78
# DATA D3LMwAMmGufhgCl2ZicFELmhiyobVmOaxTfNW9CSZg438hne3X73ati6E57WlmLkUt7XYH3/CQGWYAJXVpGRSCZeftKD44rBD3TK
# DATA QYlAEgX94VHFcdkPz//VcGwRI1oVByjDrxEh+XTu0YjarnvOut3QdIlhh0V0sdnY3Chphwrxfza3Q8QudKRmpFJLd7pc/q/oojg9
# DATA fNo6mrbH3W/RCzDb/2955e69Fdv/b3np9vLStf/fd+T/txeBbbs97vUB8CEGQwvkDWUcosdvvyekWMymy9tRifTvvQElnQVLxJgS
# DATA TJ9muQAedgaT/hz+fvHxdNJTL1C8zHwegPwbsIukggsddijCa4bfHLn9+b3jxObvOMrduZvtdRENntSe37w5jGWSALG/PlxrrT5E
# DATA l/k1Q+E7089uhzwajX0MfMQ+I6vmxUdw2tYREF9ImxuGY4h/fw0XxStiWt8MPPz0UAhdTwGn6vxT8JHBeIJPLn4VzvThE2PWMrZD
# DATA mQ9EQhAe99BMaQzyNtpuLHQtG+mXrdfwZuVpWzBoOdh37yzlAdSkNyegrB5Ai4rpCQU8lSwvJWD2jcbv0VP1ZyMbrU4X9kGv33eB
# DATA JHUtWeY025BGp0ytYJJ2nFTtdJI+svXTYIpF6+vHqEMHcvhKBQgJMtEW7pew5IltxmvJA6Mamb/N8rHH+ax9f1nGvnF0MBxOWpKd
# DATA FsSwlVhF1pmI45FYZEKiGfaFJFNjlUtC9VuGsZYlgAQ0HfQmtVQFTeJFxIfVqixNeVTvldDel5YfRk4K5PpzuVectMcfoGadXiLU
# DATA FwLLCFnzuIdoeWK4y+jg9ZPhgVjgotOAzTcaPhUv9YdxDMPX730QSUWlOItNxu1B3INtDw+WruZRjOLLqx2ZE8DUldJUZDhRuAid
# DATA 3Vs0Q4ya1CFCe5Sq0FSIBZCnotujrKyT4zr6UdRkeg8awSKltdofpOoN7RJNzSGAyvGoiEJuBJwzV+yF7YN+ZGgZt4fxpLY4jceL
# DATA B73B4vgkKB8GiWZY1aSp6BARqjyFA5ChpjO0legRbyyokFKoC7KHo75UiSWeoiaHtJYqmOfcmidqJaSNQKFJ1ir9eXgroyDfKhPn
# DATA DFaAQnnUlRtkKaCgZdE0DkOIxPCJczj/enrc6xzXSGaq4I+SlMrMxGHidUIWxOxTJA3xVoqliZvyG4Aw2ns64QQfPhUPYQ2FUPyw
# DATA zQziQmIH5wLtrZ4dmms01sjnJFJOM+mPhzcq6MoXw3ZAiUimMeQVpyG3LBQZ9XI7M0r0lOfjbf/uE6nY8ekbjkb+jH2kBE97U0rP
# DATA RjjenygW+PxrHkNpC1HDyxfKYoysRwRRug+JS/ZMyMJYQ6KemtEtjnB0uLZ0lP4Uu0WipboIjptuYDGNhXL8SHak24vb45MW8F/w
# DATA oGBSRaKz98CibxNkyGqxGAPUtHm2Pi92KbP+VcFjZPkylRzIFqBzAxWGFIIrwWoAcpzgYBIldQyoq+jHC6qKftBjB3yDZXRdyNvO
# DATA sN9ngKVyGXdjbBvx9nJZsB+iuRriQmpGJ+7hDgNpRUaCek5rq53OdNzuoO1iGbRltHB0NnLJqZpFb+oMudKMF2AijDdmrZ+EbGNo
# DATA NLGx4tx3Isbr6XE0YLB5Dh5r9/qG5tLfGLv1pkk1g0vkXMVpJK+XLbqFsxfyz8Ti/QLCXz+1afv88zcD8k9Cn+Y/SAtsqgiD/IBv
# DATA yIvfQBFgJgWnaPSAtMBo1cooFO3xMrckxg7DNQAIdcqm861jtOVEIvO+y7QUwhlCHLBrqkU7dYC5Xq/v5AL/4mKoS3GFfzaWq02F
# DATA RSWvVZeboHYFlP2wSXpE877JMmWpzDIpWIyLWWo6ZvNZoq92entx/ht0cAcqSlrGv1Ra/mLCjS9cFNPuCOjgQ1DpDzsfJM5l4AiP
# DATA ECYDPkGKX1uttZ366l7wIf3YWX9vR37f3Hp76+HDrfcsSYXQ+4XYOJ6OAApH4pMcjuH04ji2Ila+A36ysblnYp9kY6Ek8VBkGgD9
# DATA RmvjwaartP1RdHowFOLRhmxpoZgNyTJXq/wILcaosOF79rEUpskYM1CAidOmuFiAf0p8BYBVWvUfZ2imE7KgBiR7eQtDYjAzwGJC
# DATA JcSggCP+w3DWN9P53zeIhnDxDxhxQ7zSr40KbbOHuZwMw8d89owMsBu/ycGsVRkdTNsFBvP+E6rVfpGqQ/N0UEoU4Z+bjYES1ZTb
# DATA R+CK+C2ZADL1/8tLd+/due3q/19fuo7//04+r76iDt6QgXx0OjkeDm4v3Lhx4yGnbodMQEQl0kmtAuuEU71TGnfMcIBwcJDXYDyc
# DATA Hh2jRKik5tyGgeN2DAYB9fOk3SFLAQC/oB4Dthy6CXpfQGbZgZjgePKOYI39q4AXECKk+g6uVhOqNt34ADzDsjZgZdNxX9RVGVPr
# DATA ZJ3c2BLcho1jQTWAeI9Ri3Z4QGxi7x3GPF+g7ORoUGd7fQtd/YUkZ+RIWFh7uAEnJpzzPkwwqVykhBEurG1t7glBrL4DWFt7O1sP
# DATA 8XFbDAFl6njYDxd26zvvbqzV7TMYg9QhxSg14sLjzY291s7W1p6WbXzOYgvbj3cghQckIk0ps/xkWdS8t/qgvoshUqjF4Owu3eHT
# DATA ASpyMFKKkkwyDC1lvQg5tecpvwDOHL2BmEoGre0dyjsdQc4D8UJx4dHqj1sPtx607r+/h1UaYfNKbUsppMbDIzHWMWfHGcuZFgQF
# DATA GIqIZl8Koic6PEasim0In4yPgwMwsYl1JMZhRM/EJc7uIeVSKUbHeExuPw2YDGUkOKwxOr8RxdVAqdnqQcZHvMDKKDpy2wk2rDyq
# DATA 6OECy0chZvOML7LaxEgnyNoZduEQ9cks5rIRUv+gH0pT2BjlHUUyEJonWpSCY6KT+nAOLZp1wpGHI2bUTWpuHiPdJLP7PNip7+7a
# DATA YrfTYcqRIucVVQqyX07OzcEQ1GIYAQr/FDznb1mMNcLaasCSDyCfbw4nbwM5ONFkRgHPQxwl9M+hzBr4F9WpUXcVML5Fi+BEjZQE
# DATA SOoIks5QLrEBJS/WyZPeEHVxsoIGl95U6AXwkmAWYklFmIYGeJAg1FhqQwA4kLyaBMGC+VD7QsHCeyrky1ghFdCcVsCA/KyANUEE
# DATA rXVVNqqY7H3D6EWzIR8E16eT9rPCUgmnouz2RY9Ms5goskKchdpS4xG1X6uJUulFXMY4h+CUBiEK+8+Wlsr7z5YP95+9fii+fP+w
# DATA ySnT8NmiOIOuLDUX7E7wxEC7C56rt4LG87Ct5xFLAhh9YiL0oPiNf8+axUZ55U7VrYOzEK5SlnlR0IIvcx/mNOR3fD6tVIrL3ci/
# DATA q+ownCQvsB3j8bmEptaf6tW7XmYvUIfnGQvVPmGoM4XpYSW9qYrpbfSvdCRbcd2hYmc9Ke3FqB9xtJUesNExwqSz9yc/EvIAwy5P
# DATA CbpVQ2zWm+SqCSs3ZBsA3/BMFs+brOiaqC52M8eijkAuP9ikuUhrUbr+e4DVSkxdcG79Np7W5WUatwaOW7XpTdOohwDdUQq83OPp
# DATA SUEV2sACm5llC+ZQmMkjislUo+icoRpRC5aqXpcPd644E1gfTYpgeVE+c91ePOq3T4M2RtS1ITdDcGMpYLCBGxXX/yCbZA2vwEQq
# DATA WyGqGqSsN48EgcqNZAPGCvI2IVnfCpbljTUx9MB3+tGgQOPqy+CBpLs7wYwa1rOcuI7JHw/YWIWb1ikad4i/LS8ted4hAqDG3cRn
# DATA Fs1a3CbFxrZoLBl9mdJvSGZZ9bNQp9Co3x7FkOIEZ0u8ZFFlwajnUJBDfEwVkTz0FIjQ2xLcvoqJHkBE+Ak0ZEdSl1GvvGRu98kt
# DATA 5Uyw805fkIIlDxlOllJZLIiFGL9E+OgPj5jps6cD77mQMxVSFXkyckqugikvkjkh80ZXbgzQ8V4heInidCk5krHNl36NZUAz3YwK
# DATA vz/s+tWr7+1sbT58X+pULWVr/cdrDzOVrQmEAiWKAZ9MZsmsuoxVPQ9BudB4OCVY0WfuVOnJqxBckQy7VJetBKPk96vvUPC4B3BA
# DATA PmMl0E1DRRAj0ulDCuPDrusHZXAprVo97HJcf5IuW0jdBToA8dkK4jwmOgiUD0ck7RTCBsgIlFdvMj7EHTx87f3yayfl17p7r71T
# DATA fe1R9bXdvw3Jta9ydEJ7PIoRTfRKoHMIpMyCX1QVeUmEKqI2nE4Oy29ANCr0PK6F7OYhZRBuk/Q8SnaL0ZiY0iJjfdpEk4sqV7e3
# DATA 65vrLimmOlip4QaNKrW06jrAp4x/yBDUZBuSuOJKOQ15tJRnB90s5i1ZnMAhTBIQ9+DIlE1hBhOjvHMS3SrByuSySB1iHJxUTsgM
# DATA 8LsdKV4gcMvis8yvsofGFGdphKTSxOgdurtpi88VcXbrHA4alcebq++KYVi9/7AeprJg2Zbk1Mwyfe2sm6tA0r3+vYmY9vkcDccS
# DATA VgSDnuxZPhE8gCGQ0G8QMDPoOY/foOOEUtltbezu1B8UZCESayM1iiXHKOoTwHTQadNBwyyfoT4sxZZtlKPWx1H0gRRoEu+X7fed
# DATA LoJ6qibLgdNGwX7aQ6OpBpzsHlMwML6oMBxkv82SoD3iXzAmT9DprXCAPLuxQgcW9USjCo+NhdTW5UdAAKaHwPWby2HwsHRWn9Ga
# DATA aNDlkwwMMmSbLYzDMnyAUQOiQdC8yaD0wY/q7+OtkDzP9TgfREe9wSCloPv1BxubuYsC9AJqE2z5COihSwflG94kTwshF/xA35XX
# DATA HHrlgQobO/X11bW9+npgtKGJe7B4osHlArZTkdUX4vgjeFSsMa2sNc93JSBU8hxrGbTo9NqgPCby+D2vAkAdn8zcy7XguayRMneW
# DATA FGfkvKzypyfVHos5lIXQ4Knykjz0g1YZqsLcifJm5ag/PCiEN6VSo1G9dwf0RfiQespbcywklMTbt1c0dBhVCeInV56hTUAQF1uV
# DATA gO8kWJ1hZsV36MhjiPG4rXv4nTHe4EZCZg0somG83iwWr/ygDGOh9yBDGu9FWUPi3ZB8CZMvtT29zBaVtuuk7lcZ2xDjc0x6g2m0
# DATA 4Al0MVJYp/P/nOzTPB0RWirSZgWYM5yLBLf7u/34ZuGtavQMjGP78a3iWwWGhGk1DfSY5s2ieLAGD1duFr9nZ60GY03lUbHq1/lo
# DATA zkrc50Ogk6eC1D9EvvIhS3kf6sDIDwFj6a0PotMPYcsEJRnELH8Yt/uTD7sxQgdAZxrLTax5I2WU5RKjh1eahscbpujev7EfhkXv
# DATA q6LhoBDBEorBX9eCO9XUACWHp9I77ppKCJKJBUPFIIrIELQZhefUfkR/wm9wi7m7hy8QG8ANyGn6GWJG1sTVkkR6oRO9sRZpv4E/
# DATA yqee6ioZm1BTxqDwNi5V+IW3eifFQns6ORZL/KeoShSE0qjWmkRcB4IAovGHYiJ7nSLQ2P4uYNKMw/1lo2xzU3VrCLkOUVjjhuBZ
# DATA b+0fWMQpru/W13bqex9ur+7uvre1s/4hpnv5kLfN1lti3/xQPLBe39zbWH344er2Bl1bfbz3ztbOxt+uQlqkolsoV6Y6U2z83f54
# DATA f9C8FYbzdWC2UNHYj/d3mzffErXOEmU+/F4xLKUKB1nN2D+ITv/G6KQJAZX2+yC0aSCr/ALA8ojXm/xXlHGrUm7erC4uwtDFiz+s
# DATA Nm9V6Vvz1g8TY/jD7NY/Wz7YbzSWym81bzaC8qL494fl/1NaixLvSUivznF73O5AgDUC86hfYj3hk6AgNS9CfMQkBLlNMCn9Ni6m
# DATA 2ysB+ThaN16pBcsrr2eJrEqgW+fjYsA5O2OK+m7HE0JyrwR7x5FS2FqqO9JUgucIYbWjW0UFYPhYHrS11PLkJ47C8itl7p2Qbhje
# DATA AMgR2Vi4JL+f8eG2D4i9k5ZyRGmxn0pBW+B3yAgenEwn4H0cPMRXEIO+BO0cCHY0wQaD9wQ5CYif7QkBzweT9pFheh8N4x4flXW0
# DATA J4k8O/VHm6trkHJqp769tbuxt7XzPuUFnkxO2oNFhXpTVs117Wep2GiCzhed30Cbqjn5jOI79Yf11d26ivaUZj12WiloxVMoEzGJ
# DATA na5yJKSS6QG41C5ijYvPdcVni9IzaJHm4i3l1tFC143ac9dL/8xwgiecsrj2PFztwD4EahFw4ICAFMBHfTLocvW3UKItQeZ2UW55
# DATA jQ2EVRDIyx24FnpidMPHggrLq0ecF1tPgXmOCM/oTcPxk713CsrJw0iZAULYOIpHw0EcJU6gfJ1kopW799iTBI6Yaq5h+xOPg1Vc
# DATA P3GpCcSRt9FMoGCTqIxtWOXWBdTLy1CMWArYRyyGUT3aR6jU0pRccGoVT/DWz74iDpk/2e8Kni7/AT7ZPnKiNcd2nd1x+xBsLb0Y
# DATA y8PUmomHRmJHl6mprScv03HO6wB9AS90K+yLrzFDkk+SeFNNmQlTIPKPijUoYsvFv8W3xPCYJc/oxLv1nV0hNSjl2xjP3ZOpYN2F
# DATA k/YIEFW5PAl6Dpm8NErS4LQALwGdLt95/c4bt+/deZ0sGXBV7ERY5GXawmNHTboVFJZKRbEOCneCMq4OKleHzVruNNVMi43/2OX1
# DATA 6UZN+DgFUJg1fhwgjMsZsHPvWqsYcaUlqm6uYdjdg0SETFUs/xur10Lk9xNN/sVr1sUDjmXwsLInxVyUCkpp5OePH2+s86soXuDX
# DATA nCvrvz2u7+6ltysWl0amG0pLRsyfiF1H/uIktwoKuDrD+40dIDxOYAsG7rb4bZvIRJ+zdE/5FeKPN3dX3663tlf33gmtFuWza8qH
# DATA E1bNpFefHjNFSXqwDGhWuobaYxcNSz+fDohlEIkqqoRqKteSaVSkvjeWmo7Sj4JF0SxnpgdXbxSJr69ub7foKIVitQ/jCzydawH1
# DATA hOGzTH2SUtRYfTNCKEAPYatc/07XWoMjxCEgfD6/d+dMahpYw5DsklQEIEwu5QEyAGSZjdDToHe9vZJJRI82dnc3Nh/IAeBdGbQU
# DATA gPl60u5UBtFTLk7B/5YC9rotSffrSnzcFpIHSmPd3hGIfkWP71g63ZeE+E5K1ypVf+ageMuCgKYK5sItJvIY8AwZUl9sIgiyi7FC
# DATA Bm9IwEFwD8RQbT1z4LyCqGPsyC44CWMCFsInw/70JAJH4IblIqi8Ixv4Oqmi8Bskb6ISe4de5UrBWAL4JDNnyuMEF6SMhKCJ6PqV
# DATA cMAGFpO3dKVASbpxy8bKjbwaFoVUstIsNg1Nj1qGYvZOR3DwCg96AxPikQDhmNkUNeBjNVklu1e3IE5A3AdWdbbg814wvQxgq2jI
# DATA hjR90ZsWvXNVrUdbjzf3oOK3H26s7XmSoXHxjuEOZ0/qvWStPkq3txaJCGxUIIcE9e6ml7TKT5GWQD3lRVhB7NNXJbkUfNrRRVDM
# DATA Sq+LcATsZFlFc+68eZ946jhhuCwkCFETyz/PkoCvALgbdVu8keLG0J2ejOKCtEcXU1EtOGC7MAPzFZQE4ogPhA25ioMC8RfUG0i3
# DATA Tolu4WLhOoAUScDbuAeKCRPjVgXAcPBLUL6PpnejaxRd4esXOoJQRCy+ZI4O3EIdR6JRAN4BVQ8HZfZM2B/wNYSlteF482Nd+EhX
# DATA R14sBhywUeLgc3dqE6kjNbZAEiqjRPgRhgiS/brC0AjL5cHwqfjCrZm7pDGNVGoJ8lCAAClCggWd/OSUBUZDcjE0QACAC5hnfeBY
# DATA pyrvqeCFuKm9KekOYjrb3WAC2DG0rUZtsWXjcCsdUKqIqRIPpG+cGWkILFFTyqYvJWBKbE2qy8OodFyGlh5NsNdMwUxe4xEX+0Bk
# DATA yo1Z4ho37PZK8IOaLQDVgjtL37+nMMuPtU2BdaOEY7w/Rogd1AeBe37YLP4ZyU0yZUNSRlI+mqiRqqqY7FarJ1ZsqyWa0D8k27IZ
# DATA sSwuVtLJTj2ijzj6DfOco6pDkQvrSjrCG+cIs0x33zMKaz+JuN0J1YQ1LFnl8btOfIIOWSd9aTfZZjRo19xWuxZ3zifveLv3ZGgX
# DATA Q8+CEABe2hThxIb/QNnN6SnBWmVr/PATFuFtbu21NjbFQfwheIPpqqWaiEpuhPzbA9OReEIPCzh0McFINSW4AZjn4dnxYgp3Dpzp
# DATA fRmn5AETB5YoJ+EDkBkjdgWeTtI+EMhpkfpbN2RLDEmYAUqc1G+MOBgoRREXqsPeyh1IPwKP53Pd8qs73EFNXW2FEKrC/uHUuGEu
# DATA /sHnofi2J8BpWPYsMB1bbohqkRq+iJqu0ZcludQ1kKcTOVvpY+IIo9ii5XcNCXHIsQCKcByZXCcP+ABYXL65gaIbQlzHkC7/DPEs
# DATA iTLtOCAMcxRjNo3wACYDHumAZ8QfBWX9rhlIsASKx9dXllLiVOAdjnvDGmsyfpJ9MWqCQvfqOzuPt/cszqSajD0TpRDsuJCgqqod
# DATA gBRuJhYwCU90xUxqwN1V5w60hx2BaiZ0AMZnB0j6m6YCpizj4oiDU2jOz4ztKhlezUy0c9weJLkn6oyRABDZg0wIoDBudwgTx8th
# DATA 5E3UmRqMMy2YK0uu214HB4H7j3ffT/h/nvoCqch7ONnNCiBeHgvxrffTyFyB1O+ibzJ8pazjnzSXzvSOGK7O5NNJPsrmom+RsyFN
# DATA B3FmRUtqk5t3Z9Ohqiq4WJ4vJMqSceQQMvvRuN2Ncuzt6RweGY6XU4muoRLCHH/qqJAohk9b3V6MuGUW1FKiIxBCKNuJ7AIqJNI6
# DATA aQ9EcV2yeSGxzuzH9uqDeuvRxoMddDHB7mzsWDwhdQ3Az5QVQLe+Vfpnb/LcO+fsxWOoA30x3CnxOcm9t5ax93pf1iwTN271M92r
# DATA a26Rw2EQsv7ZHbvEhmUX4OxaP8jYteaa//w7hnJkc+Uv2iggoI7C7PU8VE3WY0xuVQvbWl+nR8WMRTTGxNW72WvSE7Ht5NdIpdgU
# DATA VQphMWYiFbJOrYwwbwAGaAAYmtAcR5aU7ddCivcUiKFWbVGB6gajLz1qPwMlGNAAPOCq5/Cl+6D8QaVcan0MUge7ihb7SiydQqas
# DATA aMz1w4VeN5SMVlwC0UHtJ5Z2yXL08BFb4ZJYVRbhzRDMxHFxZ6+lIohYXqolQ50W/O6eamfJKap7HhyHZT75lJvPb9872+cHfVFd
# DATA c5BwyhK3OuwEmshgKACotYUFmGRLVrikgHDlJ8K5WPOlNzFnUy5WZxwwk9tYnrMjGf0TIAagH2GmlyaCWpfBPdBRS8mYtkJOKi26
# DATA BbY644ijn1Aimc0sKToPkVB0wJ+xXiC3Dbsh5lsQSeq22wUsxc8CGuoY1GRUJ/G76BFIUiMMcdHItVszh0/vXAru25hCQ9Qo+o99
# DATA Vyy6qtHX8qscA92Wpk8OuRKJ96Uk3ys/R7yU+ObbPJQY9jI8mRyjPBGuKm08AbY21h5u6L4l06/SjitVlYhrAz6hYTNjNtEfggum
# DATA uUwrF9ekqVxQ35v+ndCRjW5S0he/THAKDgUwQN3eoGa8uV5/d/Pxw4d4B+QCuf4o35T66RMhXl9eWvLL4BnLem3r0fbD+h7u/PbS
# DATA zkcPGlpGyhM6U/qccVSXk3B6hyYT9JMTB8gTTMDsIZLh8uK7FEEuJVjhet/arvN69woczJkMUI+mBw8oxxqzrC3ThD4zU63ux/7x
# DATA HLRSQEZQN3hvyU1cg/kAWqTd5H6Sut5eP0ng9YTOncUpuxB7aNqY1LA2w9jbixkd3T6sQBOaeiXdLRoZkxCcx6t0gxqTBAf4PF0h
# DATA BgV0KtAAPf2oLVoIcGYH4+HTGJITs9YCoGeAAiZR/7Ti55Zp6pDUA3/6zVxWlnTBzSIPjyVGDJcx9dVMNxJrFTFsPXun5NAigzZf
# DATA LpuaQajF7Dqxy2hFtHenZB6n6XjMkYfwjjYLzhkiWkwr1qtLvnmTc16G7Sei8+jmUFUvsWs5O9eoJmm3G34weZBVuGbiIReEzZCx
# DATA aFDOTLNfR557INmUGypHBuaHCWojOzMmcmy1Cr3BIPIF5eJ1jBNluANylZaO1q4Nl3FAEbC8lAQhtwBzXJAcGNBbHrnFK7q7CNu6
# DATA nQ7OtqitgJhSMDYkXBj3N+8XM7ViXoFd5iGDioWotbGVomWyxy9zd7OG2aI6T6OSpxuey2foM4BllYKbLX+Aq65q7hZz/Q/xfGlt
# DATA aEpLL30dkmdvutNCV/6ScRLXsRToaFJKPZpfXuuconaZxV79huxZulxLQ/FS+sxLWtqzGpjauFnogpfqgHJsolkHdx452y7DzlcV
# DATA uE9s1t+r7zgVvRpsDSKFqYuCxk+GoqPtPvDjeHp42Ov00LEL4vpkjCKEaIHWAUalLQ5wx70YQW0SoegmUJfJ8RhdQeFRSpiFan4e
# DATA xsRuwXQ1wAXKQLksVst4hUtvpoaAvzyyVzbCV84zQ0q5GUp35flKByafIl26vmptu+vPyqzH36dLKeJTJZHvRv2epupOqOT9DjCl
# DATA VDX8TJ39d6OaN7Xyfy4q+Fwy7lUq5Gc4L0HAufXQXGr4TAK+KuW7oXe/jMbd1Vun7egv7XeWC5s8Q2fdGxwOfZp5DivNggvXkUiE
# DATA AJS7jPh4Tj033DdNCD7t+gySK16J4hxbwdrz2SR8xYrzlt9Gb6g1icqOqjnVcahp0ip2HrKoS8yX1erYGntXQjcwIP2aMdL+/Zui
# DATA 1Nys0QaIwNbWHsfjWFxUP8GC2N9s3bf2SROHAIOYWxubb2+13hYLnMsDyi6mxpN4Cqhv7u28b5aAhO04cDnTRHs6TJLO4bAw1/nf
# DATA Xp92DgaD+HTPzVwR5/+mE/dQbp9PL36Bebk+gp+WB0PKuUimBKxlwEzkUjyTclsIANC+sgxLd3TlqvAmRhTWIKowT8jPTI010jKr
# DATA q/G7b6/9fpqqWoMMaFMi0k/K0+iZ3tUwAQ3iBWqB+JGQlDs0ve4vHMxzpGg9vPGuTEyjp+m5+npW5cQ2z2WBZyrEQ7zC9/wL+Gx/
# DATA cEOFAKS3w5dV2tiYEh0KfqCPQt56i3O5+siFCQeknfrq+vvhPE2Z61h2ieOZ5WDPVKAmR7PKV2p69i7p6GSCNHhqRzaViLIBoUDd
# DATA mXUyunT1rwb3SasM9VGKXcTFP2mfwnELMy61g0EEuPEjyhKj8yxVFmZqZxU984DW/HQlVTTyKUkGStjF4tLZ4LfEnf9ZM2Mrxxpk
# DATA latCrk7IM/f5+VcXvwxoJ5WtpnQw+fiuPsEctIVkVTK2LsOKKQEe/dzYNA5+V2w5lZ7d5QpLyD/tcxE0Y3O0Hm3sPlrdW3snfJlZ
# DATA 5sRKMMn/ev6bZLbU32OmVEin93NKIRjOmNSZx7U8Js9Zop5jds0W8vxFp+p8qF5PtpOk0092KqLizOLd7DlO/gcjjY7rsDk7nU62
# DATA f4HfMmAnGoGQODNHkbfVZyni8iUMO5naqG/VCP4qoqTx0YMwZCCIMEANezc4OKUY09GwN5hUgm0xCBBIHGyjomVxEE3gkO0plZUN
# DATA EJ06LOH5RtQRdIYjyGumFJ3dXvtoMIwnvQ6oMCdD2l86Mi36pUz2Kfb4lglhn18NaiyHmaavS/OiBPmTbzPXTDgcelPKFV6fwtO+
# DATA TmVsMmnZwlXSc4KWUXFNk4IB+Lvv7+7VH7W2V9d+BBlTpGeTOAhuP94Ls3rqzZtqrIE13Hm27WUw6BIBOEb61+9m1YTjPytjq7FN
# DATA yYStfOr1Kqwupd7jgXMD3pxE6JfzD8klQcFxSireT3qxGIQjG/wnoVJKfVrlgBn0nu0i/mLBzHFZ2TumlIhHj3rPNgYlKwFmBV9C
# DATA XkWvyvQACAzQmuCrsamcAW0gWHt4xbkuLmI3GFA0eClod7u83uPpSLQKI0HUi0XPO4DewqfTwt2ETdJTtoKPEm0vYMw9t4WGhPOH
# DATA FvxpRYtm3gFihyeiTFEMqzoT5lVrERIiwah/KmPJxBIoIYaY89bBsHtq42rgQ+rE6bFHRINuS+IKFuCptIcITLEQrhGEZhkAMWRG
# DATA TAmo6FFSegqwIBZLCLGIaAth3qofRoOjiZS4wZgF/Xb9TfF1/Xbs6/1TNEyTiIFlWEN+jJOXRn9mYHw2UZlwAFo8I9yGPMjzPlM0
# DATA wgqAaNoeRy1GC8DWcG8ZH8EEJSaIBPHPfQQkxpMP1lBMt+zivoeUd2fpNghY0rwVvr21c39jfb2+GZ7lUPHK04XMRgo+mg/qe+Rt
# DATA i3dIzQz5YkmOCLPt4bphK4BpRuPGvnD+ENkc9VM6ghgEn0K4CEpuCu1fTPWzzWqN0mJD0WSFdcpsXm1Lj6LUhkp0xpT20JtNCe+0
# DATA mI0LTviJcDpc+fYiyNLHFKtH9HP6tnT5YSSC42je+VtDoeQvWbvljkxRsJeifU/kcc6WbW/tvmzT+siRFYUZTKgFCRyTnLvRzCQx
# DATA Lo+wpVWYp8Xb9sbtQXwYjct12NwoVpDVb/y2oIxKLxbMsTfRqrml4AdwainoZ1BlaYPkXhkxM86ngYBIs4f7DsJ+Om0pZrpjGCIs
# DATA lCwR4XB8JowX+gq4QCDeCcbFMy7ZTvSkh+qFs+96yfoIE1v6ksSJi2+x3aF4yr9Mqly5e+8viChhxjwYDjo07NugTc2pOf4fGtSQ
# DATA bWmSGG3FCslLul3N/GS/cqm9IZXISSy8Ju//DORtq3G/I8I2aTphm7kKOk6Xqa3DwR3rcACmu7e3Hm+uu4eDb1UtajXo++TBoxRA
# DATA sJxM31LS99wR+1SWGkn36RK6JHcejbHoDltCHgR4OOuMad4HnuB/gNQq0jGHpinpNQ9PKURA4xUF1YckbFz3YwE6L/usne59/FmY
# DATA HbbMmIK7W2s/qptUbpZneYyix42pfJpIBRS56JSkGoYw1/GhqrdYCXR9z3RMYEUV/mkdDjFZECZY7YE/PCfXBDpqtUCKabVCmfV4
# DATA HKMjh1h/+L2yOj6aAozhNt5RmbbAQtoSMlCn1Soab0J+slabXyloF0d03txGDTgDDeMvcT4bjiaLymVTWm68hZk7bed4CMjGNQI5
# DATA RvFQO006yAYIky6DTsVQlCUSJj4rQ0uamd2QcZCZD5HyvPhm2v1++yDqZ9xHM1t2FeANml4Aqk0z7jN6b8YTjEvJjeBgVn4W/8DT
# DATA Uv8Eoaq4mUbTHttYl1x0yV10860/g7P4zpTy3ZBbCa1tBVsNuUKAVnRSBVFRxQ6F1XFAC2nmDXyLzBv4VQwYf8PZ4e84E/wdR12i
# DATA o/vrJQoycSYBeN+tioOf8DuPNP/iUc2uJEGdFqSbDeHqVp2rAl4RuljE1tRlFSvosCqHLbswc41llKjxJ/Ai/ux19dz4UOlJL+0W
# DATA VVz4q+vP9ef6c/25/lx/rj/Xn+vP9ef6c/25/lx/rj/Xn+vP9ef6c/25/lx/rj/Xn+vP9ef6c/25/lx/rj/Xn+vP9ef6c/3xff5/
# DATA VQeY7gB4DwA=
# END_REMNACUST_HELPERS_V1
REMNACUST_INSTALLER_PAYLOAD_V1
if [[ $EUID == 0 ]]; then
    bash "$directory/installer.sh" "$@"
else
    sudo bash "$directory/installer.sh" "$@"
fi
