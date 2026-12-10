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
HELPER_BUNDLE_SHA256='e4416e568e2f9338b811f68f21dfda125b378e3b090624d0e54378af5fed41b8'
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
# DATA L94lKmy0G60BrN6d970//Psg+98o4P8G93/3QDvL2/+g2/3B/v+3rf/7GdaKCKa+OnQxl4Q3Kf+LpYOSyWRJGkfdT0cjqpHG9OSH
# DATA Kd4jeF/dX76eU32L5/Npqr5c/iyZqc940c04GaqvSfq7Fwe+Wi6Ssa4PHMzRT6G/xpOZ/Z1LBmN+wvHO7ineelHmMKt4z4+OTveO
# DATA MTmj8s30+/7x3ovDnd1XJ6cXX+wdvNw7Prn4svUNNNs7fEZtvu/Dp4tVrXYOd784OqYbzclViyfE5sO16qeT2p9zy4vPXh0+O9i7
# DATA OPliB9jsdsW+BaTyg7Wa93z/YO8E01Eq+Q1e4TxPUVXxm+2WyDvNy35z1AT78uKKsdjwHW3I0u2RY/UpJ0t0S8v2Vi582/JyBsrp
# DATA uQUIZ9bIq3XAwlOtjhFaShwl+LtjHdOELAnNd1oWjBI9ITHgnO+WKYW/i58MP2qPVaXmvdj5ycXxzldYWr7nFtGgR7jg8Kyde5Q7
# DATA WRZVcbFVXUOszB3FIcBRdSpiSGSInqsrToZ8uUmdCFyXqZPbSqxO5V3Ztg054ksNMKNaXZYr74v0vngdq9uWt7yVRekqVGtK/af6
# DATA 6da6dfoBv5811s/tn2of1z6tqBjpvWcc5P4CYV4ClS7OhPn6F3hDQqyu85BETQz7LOjqyGplXR2iodyLUcJHxBbLGWxerDGOoRWM
# DATA 8ErpRaxHlGSADqznyJVjqi2uU1Tz7qs+oM5uGmhU6c5GRXftrCPDgHfSJHx0bG6/grf+Iq6HaTqumk7hV2smulQ2kAptOkEnS4Rt
# DATA m8D4sVpF3qEhpjRVmUfW/B/5rfsW45m+mU+WY5Smi3huzigJr8WiI1MnzEZf69Lel/PkMlUZPF/2kNs24mnE2TvAlh/MMd43tzOV
# DATA QagWisRhMpWHZ1vreKoH+z9nkPB5WQllBKuKD+2sIhQZz3ZOd/yKVFC0NwY+3N3Z/WLPt+UAbRD1faN9R3sB+63VHnOy/tU0fjPj
# DATA e0OcWfpyVZFZD5wXiyxdKYeJgDIL713rF3Iho9ExZKxgGoIC4fIjXs45Xh4+qzIb8j9hfiT0qSB2aFTezkFokXLtrClLUh2uVdZq
# DATA Z61zzRapOJRmdzqh5Z4BQKBAN+Vieo3gbVaAO/c6+BmGq9u7ytRJDlT1lEnwJpksJ9uKyRsO+WDBzfzR8iL+v2Bs02kHrBiGOSnL
# DATA cTCnmg7mjL916BypkQdIZ7DuFSC+mh9k2CwOJmYsugJvW36mUwhVmQn02XJoh4QDcAV5/gh4qdbZIk39MWbauFSSl3X6ugWuk1Gd
# DATA B9YlCzg8/gCjb7T7vc3H4Eo6KowvM7bOuWHP+rhzLGIS98TbCluxdIe2CJs6VvE3YbiKrtVxR9eVwqtn6q3zB/fVq2m2nM0oG1Xt
# DATA KAV3pfavL2EZOjWT828va8uhcrRbNZqDrA8akoUWXTjuVnvhjhnrTskeq/QUPVWVp2S/4dqSwq1PFXJJFHW0U74hjd0PZl6usBVV
# DATA qXluqpxSAfhUTiFtrByJuHrmhOj6Oawx/DS7/UvQ8Gt/KUrnX7LG+Q2onDU5OvoIcehgF4GimjkFWWthkYtVaCQiykhtkc2hdwA5
# DATA l3gHPEwX2IOpHvOhcKucWRduTE6qcscMC+ZkZ3LucKHgavo/9J1GSAeKYX8gHFgoz+yGbDlxh3d0QCYAVbcDKUyshEfwMaatVVwU
# DATA t4Ili7hSvCSUAVurS1kyKZvoyMG3uPpbLMLo9LyuzsSndXSRMzpbLgd43pabPXLZmKQ9Fqv02GeAHA6vt/GdsjTkvrqqKIk0Cbty
# DATA kbBvpxdd8ZetFpIUWKfIVTOIP3OLvIJAzcv41f18wHW4IJ4chuBHKRdRw31QcUSMsJqPtrXA0Zi4/zxzUdvji8VXsB6n5yIL0pdf
# DATA 2uKYWvORlVqh3rzcf4mQu/RuIbfQprxS1GqSV1czTvC+UsCdddHpCuLX1+0VyAbYlznPIVO/h8hM8Wj9UknybaED3ETWK7AJlC+q
# DATA zhpLrW5vUKspjV7LF8eQUogGhhX1z8yRbllJ3KMffywzVzBs4Rh3xeXX5xBd0J3jd5Iyzen1tNhVi1bUWtfy7VUVuB6CKlr/ZBhH
# DATA UU7rt5TqnN0oZ8ZztmO+At89RmQd9FewEWyLToxhHDQiB1+F77lEc+usv3VeYhA6RiBtg9Umn6McqWFEuZCvyPx7q4qrrhY6Cncl
# DATA 0udniZzEZ09tY9jriFUkQ9Y1uVr5umQfoAO38Tn8B48v075Phz/dTtLGZ7jO+0dV7rtWajkASeUMB+X6yhsOork/QubtudPMCmJP
# DATA qYByZplmIa5hNnRKJoHD8+mC7cp8i80gycA2sEwQw+QKUhUHgYrlx2qBDcoD0hU3HuJqpzAHEFe3+UXMco4I7pREJHdf6nLgZ2A2
# DATA SqVf/WJDSvdqL6N5okQvYw9rjDypmHEauvLIN9/kf36cBwKvGS+QqOCxkj/pgsLFGuHcQnn8hnz1NDNuUmPKUjd03Fxos25btKpZ
# DATA OqsqPldbxd31aw6bV1c1FZ9rlWoaxfMymRIGIKTsangPiZR0uZgt6dyAIczaAzTM7yjSvVlBuaUyQE44PiQK8l6t6Sjlg0YEzGkw
# DATA 34dfqkV9DhsSvdX5I0KoPmLEwt92tIW6D4Kg04E/ZcdyMLuflhzfr9sIcqWLxbc1p+PfqsTI0Cqbx1lWZbzhBiaVGysqEFTbTV1R
# DATA W4QGCwpdtQ0X9SH77EHXHfXyoVYNveTn7DEB8xOORLHnkAqiYOOGTF25vrSLLf+miDgjpvBGXkblWQL0/WaL/otcu9k8V92w/UIP
# DATA 8AhUML2M0TtuS7I6vuDWk7SkOXSkoMAgmtLTuH45R7nETqH29l5a5a3Wjmpl2plbFnTBCu2hfKI/NdCBwAU2WH+paXZCsTuxf5y3
# DATA KyUanCKTnAGj3Smo7+qevtw7Ptk/OlQDc2WPBvtEH+Pqk16lkBhHM9RvJWaFlos5o86y5j7IhHMxwXcHPcaIewwrtN3E9lNFIniz
# DATA NlXaUOeZnCqgKxbYIRwiQ1NWxVn17xpT5HASxMj6PZZMbHtXuyIxocZ4I7dUp3m35NZKU9eteawLDQs+3lYKHWgmLrbelsPb7+4V
# DATA QI7rq3Z3Z228qnXbA06yTu9giFHd64TsZ7rYbutL3RXPk3LIBReAWv9Huvgtd4HuWXv7LZuET21bBpD17H7WUXNeIzjVjZDUWm0R
# DATA 9heI7LhgtshSTPlsDK8S38IK/qTI2zI2VecaTY8wf+lGNi5zNK8aqKw73ijO/M2bZpMjXabNijpAjxSB5qSaujhJ98sm8D1Xf4mm
# DATA BPZxtyun+5SBa7oBxFnr7j1UGKdwAtw0LgvprKy/+Gg0XMbTWF124+VuXS36HPRB6nvdDar8pOtpUGcA9bk/+zBgyRlALsH1ElSs
# DATA eH7NhbaiADNCIgvohi+V4nxKHMlgl97KVTdUDzPXmyQp4Q576ksOA13BAPCCrgtLNaIimguTw2RIpFFSvii/1lXbJ3h//TjR91aT
# DATA Qoy5RgFxGCoHppKQkDLxM4blR8mb7UpDDLx1jIIk821rA9VWU9bv6MzRNccNnCKPHCak+PZj3tNOnE7Hba+bmmr/asvdWzohzfTZ
# DATA e9VDedEOoU0hTbR7YvxQelMzPWlQZppyGr2lb429vZ/sn8CWkG8gwvdevDz9+u6eEiuFJ9/3d6Z015IV/Mbrm2bL4TjJrmgbZCjr
# DATA zR5Q94teJVlJd7N5GoKVgofxqXzIArZMvASmwFf6+Sq4pBI7sPiDpOmVzf53YUb3MySgFHXcvYQ3cT0Uwn3ZBdH/uqyqtD4GTl7T
# DATA 4eoCCU6zPJrME7m9wtyj8pHNSazfFXL1m0jPTmUZs/0fjXPxoSjvHpAGslDJtCupBMPJkY35ZDGPrc1k+xpc1WOlJ0OIhDa887rj
# DATA wbXTlOgFHa4H07L2eyk8kM4UrdmlA9A6oHpqGCOo1LXe9UDBgHwNg3sbE5Ye3VqCv49ujjT1YfDwghSbP1DaQFUz0IikahGEQEOW
# DATA ZG3pugOiRo/LX2WcW+86xnyhE7vgAZcsUFovNZU0IctA01UPWF/lL5ZGzCCxWlx7uBAG0+b/ImcM8qm3333+f6vVbfcL+f+t3h/y
# DATA /7+Lf2tra8cxVqjys+WMLqyJI6syMudwSy3rAJ0CmBAaQeMQlY3RcmzfTXtPuj+l639Akv5yKPqM/uVWf0Sfq+cd7708Otk/PTre
# DATA p0x3PpAkJWDQ33B5Fc4bSfpknC4WYNI/MRfY6jIxhZ/y1zat7qNYWcbpr+Rxvu9xChpYGVT5ByW3uHBnXObm/rmqSjjFX/LD0O/Q
# DATA 853HNy4SUi18Xi0Ws2zryZNL0EWWQ/SK6+GOc5O4cyZrwHxUFwzHnbf/YudzrD+YOwchfqSts+b6IFgfcfJPzXu2t/PsYP8Qc+Ap
# DATA hqsCLbM0S6iakr41wWT/Vf644lwrV4gGm8uuJV/6jysU/FWF0POt5tJsSzdTYMAOC8YXWJK7ylsK08nTBWVcFG960SV8rHuN6DUE
# DATA l9+3wgk6TRujQPiQC0buR3xTYz7uoPBqRR9MF6SGWj3y3QUM5wM34Tg3rlYtQI5hEU6Dy8xUEP2k8PwZWdOmiVe8R9F645HXM6Tz
# DATA Swp8mWslGtyJXGRp1R6+Qe/pGUxBirWN3PsGudijTUtUo85mQWd6EQsFWdHXLpc3OF04yj1vR56BufNRtqLVee3cXlAAPF9s+fKS
# DATA ir7JSAk7pfPAW7Okg1y8Gcw9i3c5fwrJCDQd0CwlqwlHoiuDrVn5wThLmdrJAs3EJQa/J0EWZ41crzvXKdiDQfYae35GxQfRc8Md
# DATA 4Nkzeg868n+KGcr8e4Qdx+OR21n5CpbOjRPoXXzI0xLsnZcU11IVLK2Ng6n1eBImCRcNFHPobsYrn2s12zM21rE/RVlbK24ALV37
# DATA sls/V8JzZr6cu9E0fkkd4SG0Vz9GJbhOYvqCVeFcbh9qvXzrw0YT4dQM17mVXP+6TlK6MUlhuhgnqFqX4KiufrjtN/OO3FMubalc
# DATA BsT0RDsFTSOIKIkGlHvQ3iNzlww5PrYtraExX06rZ1LQEov04fTO65wCJk7dMJgt8AJomS7/iJES9ZFB2Z6Aur/RrBvAa04Wihox
# DATA W0TQmvJwOo9PxBGqhyWBNYZn6KCKo0zPeZxMkoWbm2llmOfHBpCsFeQlcdvIqg+R74NtxLmj6uY9vm+LLxl1QrPSjCOzZjq3STyO
# DATA +CgU3kYAb27x+xzzlbGwFuEFSy1l0idUvl5Ir6LqLAZcWFEXMndSpNRSsywqXD53OU+XdH+CmhkMYV/5p17Ud2fL2GA6Yt5j/gKZ
# DATA t28bRHt3mFj8MXXuguOsiO7dvfCwapVe5BqfUlb3dRzPBDi8/ACYqdo39July+Q3EWK23SzgwkGxIk5rSMu2loTGzD2qQH5n6wUn
# DATA bnhfJrfujxngg/kJL+U+AququuoCOUnCPkL7ttj8ynHqpyo7bqdDa1hWX+Lr3iNtp6GjkC5TjfCgHutTE9HyKzXrAnXNyREAXNet
# DATA ByGPcmBrUlQDGJrUvbucmdLtyo4blsigQu/j8t2mKp0ugHOGub3nMjxrSDrMhzb7fSxO56mJMYlzH6bLKVmajidSGjh6b8nGNsNb
# DATA WjAfNsb75kAQ3oNS3swr8al0jG3JKRo5+nDd0QmnH6zYK79xflf/aFtv+q2ykpzHWmYKioDx4OaJtlYLR/bEboPdjKw/ns9db+8Q
# DATA 2r2+NxzpmgElXPzBS9C/72vxNoL3EWXrGJFgWyaKxzHatE+Bp/hUhLeu2OEMiJBSB6V2vavrFVZ3PqE6vHppajmdjZf0k22/9bgg
# DATA paVHnOiPZWFLWR5WU8yayKzDdDnm6/PQCT++VYptsli1ONzfqLKLiwogvxXY72zvjDaVhRie6urBdGu6YrA5SqnUvo1r/YOL8Nom
# DATA 0YcU9GXZg3FNvoppW1muK9ojq7XK87ICbL2ubMgHfNlKUrtlccUlrO5qoy8ks//Xcw7rIg2/xzEeqP/S7rc2XP9vs9/t/6H+63fl
# DATA //1Soqo6H1A4h1zkxU5Xsf1RYQELnRncff7eXN2We92/df8l2GEvweR+s8IbbPl+pV6LXX+CDzqT2ipnudjrsJ0vQ2ElRvO9a6Tp
# DATA 3n+QmRKTrpbT1+R7WwBPHAeTYRRsOUcULGuvhjUy8hFahkgpgtSfe+SIn5dUyFAhbw5VLYJL4EcZ2D5K+ZHLm2k+JkpmpbNbWj41
# DATA eKIKs/BlIEVFfwyLW/qe5o/r7KRY3YWVzSpXa3KSIVcEoBMEzmOhPH4Oc7xPnXz3X979kmt7q0Le/wB/fvv+5+//+t0/C2Wuv/vN
# DATA u7/HK+zf/RMWAteVPAT+zDrol7uCWi7/tM/UmWdyPvURZebvHpwB1RqXGVDpcSxA/psHZkCJ06Sdvg3OKpTWfb7lB0SkARIokwbP
# DATA iT+bi4QCWQq6gpNvElrOcIFBOTBX9VlCUHKipxbiiulBswQdb0gzZ4wP955yHIV/JmeE4M7xYXLAlmDTp8HpQplkamdBp3O7Jd7o
# DATA kCyshvLDg2cB3/1fCq9cz52w/pv3f0MkhZXc4ROWf3//N1QT/v1/gsf/SOXn/xle+hc+MlhSQF+IxQKRjiGgJQDMTd0pywQUTKJe
# DATA BwknmE/gw92DMP8XLDz/GyTyd38PVIOw/IbL4mNZeqAUqzA91rt/988wlZ/D979dCS+RDEBYN5EFgv0sB/d5eUaYXHc2sgJLb/Uo
# DATA d+tvYRPfrYM9snyz/hY7vGsA525c/qySS8eaKRfG6J4gltXz1luGUhf+O1eD8TCVghVjwgZ0cR4tgTqZZD1kY8I53/uYLEubG8FC
# DATA wDL86t2/vP+7kl38i0qt7NzVijvXH4mOP5ZoWIWvZs+fiDfT0xdusgPjQ6fGjPYX7/4Rvvzy/V/7+Ac/AJnB7O7lWY8/9uJCbKoA
# DATA 4G1p5RUAVCxwZSf0UUXCPnjWsKX+zqe99muaKN8OwT/D3H/+7l/g/37xiLUmVkyXuxD//h/svW1zG9mVJtif+StS8kQnUgWCpKRS
# DATA uSBBHpbEquKURGpIylVlio0BgaQICwTQSEAULTPC3e7eno72TnfP7ofZiZid7dj9uhF2td2utl12xP4C6S/ML9nzdt9vJkBKVZ7p
# DATA saenRGTevO/3nHPPy3Oob+ySqXiNuVGiqyedh4i19CXT9P2rxn4BB2BF2Gex0hudDpGir9CRWAkOA33OM3M4GZ3ClaitPmnPJgMh
# DATA p9yFd/Qpsb5i6YTLqdlHAkPzXBaQvRghJo74cyHEP3r1T/D337/6KoEZ/gWlH/k5ZQHBnfibV18mH/WnH88O/QDucj2lNQaOcSVE
# DATA rsxGcKAi+/yaEBwUmNq1azcudV5kM+AAflSxSUQEVAKJCleBNe1OQ7HPSeiDJC9r+hJfhcy4ZOW30k6tFfwoMsr/Sgzx57JInFNF
# DATA cqAksFB8RuDMJFQr0MOEa3VDKVR3923R68A3ojJrapVwpn38LSlw5YBhwrdaIA/tK1nogMauJCcUTmTjEms4cNbj5bVr9NKJipGO
# DATA aKmEMrCS4KHfKUHEi4ex+w6FmfWmeOiaaudFjyQ2QVuy6W5QBWxBFi3JDlXjf4QCysYYkGmccyvCSyU+VVvQdeii9Y0zAkZh4Mlz
# DATA XhxIflD92agQckHSQFq5t/4uFGGAvtpnxqEVLJtBcZTicD9yyp8fW9hkNKo57gCO1CljcuTOhWpBvVtQTSiVRkb9H6nXfwYD+VsU
# DATA H0C+C0VPePQFkJUfEx/60psSFF/hq9d/ZR1FfOhcjYjeaNjF/tFZW+JkBWjM3jP9yNXaGtUiKCa7H68vQ6EY3bME7y9gJZm0A5FP
# DATA ywKXuYPppAny41sOsyfrBflczE5qJxzrrjOzWuW+XcYLynfxqy+ig4dx41r9e5IrfpNgpi0kmfDgt6/+2ZIbkEYVjp1zwYB+Ec0d
# DATA nUrNiowPWSU6mveLduewGA1mU3FGTxsNco+itwh0WZTE8iseWtMQAhQWYOEEKFCBxQUwuNCQEAm7A+ZLxM/f0fb/SRKd2F+k0XGp
# DATA ERQLNY287QtkYph/DI7SX2MGND5OF2qcWkSdtRfjjvY5dqKIQROkWifh5WkVcUZ9PZqEuzz4WME2RP0QymceiIZT0RzhVpV1zMk1
# DATA 6Wh47lTpUA9UIAij7y4GhfaF5PD17ODgAoePCIyWU5Aa/hyZw6t/xINmUVBNc7/CGw0dSyXClF5omMERdSzDmbAGZtJpB2tqVxRd
# DATA 15J6Lr+8cp/5Cxj1PzKDff2/wN9fzllpA+lkddlG0VBOldatwFO/qhAxW81pcRV1V5u/xv8JlxXvZLCsf8GaGT60l+A2NDZbhrL0
# DATA niZEmZmjyz7FplyTf9Hea/PQbyX3BiCx9bvGCIoa7IJc6LgtYbK3jTNEzymlZXpRD7OoOxiMTlkH6E9cXU2lvu0faJ9UcV1dOzh3
# DATA bPmq7+ZE6ke04chbQS4K0vIC7kyUlfEf6bT9Ek9X2dFTghp6QrSclpeCdXnpi9DsTrHuCJ8gJYwK/W67EAmdDo16qs7QeXxZi87z
# DATA vFdj5b67olevXr2HPaK1gXM+6wyI0vfkniJe8kNl25ged1BjIdFt7LhoqCsaT1yeoMGnJNerwSMKZQE6/spJoRzqRQ1DUIp+WIH1
# DATA YqSK4PUfpArtPoXT/k7LhkaqlDoUShf9ID8PI3AyAf/2GyoZTD5S+9T9E+VCRY0kHLkFFFRlAstFAKJKWVGpfwiaiawVR1uBK8WE
# DATA 9ZjTYsSNCpgnP3G826LB/U5FakokVpq35n7zOikJaunhYHTIiRD46lPiAcMMckHYKW8mLso4W/MYpyurBOBYUulSXMDETavEOM0a
# DATA 5MGFRbXfi5jmCyx8f/eHIMzA2C11jDy7NVcOolwOuchRnCOgXEA4+WYzeLPvjRNFqzSPdFJIgclaRUZsc/zwUuKzbzO8dtp5Wu0z
# DATA pA2ii9VndOzp7yMXuatuqyqp/OAWGxapOhctrHxDL5sGXQX88vesbY5sEkvjzIvk+h9wFWzajvolKzWvtWSM/4ehw/pZkI9deoVH
# DATA RXeqGQdH8VOoB0r1eDJ2duizEIlErV9RnZ+jXX7b20E55LrtKWW5P3FKPRmZt5jbpz8z6vSGzMVTI9KHuLs0RQp4r18304DSmkUU
# DATA ZyfJ/rBxOEPUlpLqi7y0HnVT82dGX2HVxARVx/LZKwibug1oyN6hJYAiwl6pTTpRYU95oyAqEn2fzfHeZWa0e1bAjWbjBdzv1i7p
# DATA c+hkM/p9+P+trd68sebnf1+9eXP1D/5/35D/396kMyz4UMKFlnNgASPD+J9CYhxQm5BP4AZrgr2BTqHkPJpNuSzhikAR9BnvDIrF
# DATA U791R+OzN0/q1n8Knde/pp3p4pHkKtXbZIAiNyPPuM/QjRkts9QfeUYjSkw5UrPU8a/ZkP52U8jhQea8LENglFMMrMLDTrfoNunS
# DATA QNYyaDACGwOkWg2VU7ZZo/KynSHpoT/02AYygfHcbYme/hOgASpWAbg3rg7Ikl1UXiUPNXlgmdfQQaMTWU96/c7T4QgE6y7rPEB2
# DATA JtiZ6SgpjkeneqMQkaONQtLsTHrCAWS0Y8T2DR+z5Yle1ZPRmHenE5MoAI40hZzjy77LqCQ4rvqBv2kZ988GZxrSLytR5vzZWESr
# DATA gN4ifybeI/+Mhjw31YkaGWdDmJu8J+zB/wOXhX9GDVvQEJkA0U3FdWuLpvVR6YQU3JGJWXb7o6cJjxghSrYDPcb1N+t1pX3M2EfR
# DATA rYL12V/5bhdwHXv1O9e5AvusoWLhBjZtdwjAwvYalgOh8/LZm8wk72vj5qwZ9+F6YmIbBOfYmiB2zYCPCdK8M23stjcfbt/fqDHS
# DATA 8bSN74zPLBb842R1BGyxHJoendrkayAtePMe0d02h1+L7Jj/TLfUn8I8wpWU752/Ih+b36IO6XdoX8ZlgWvor2Fmgzv5b17/mO3v
# DATA ePv+JfshksH+16//Q+oCQbZlruWqKrPtOFmk+Chtmv2IcKAcC9JMGP45Jb2q/Ex+iNOztkYJGp/DXQvVujIb8ICumAw3oZ7Cbz8J
# DATA SLxfTaNLhQktunAE+tIpkuuGU4wH9wCyZ6hTsVxlc3hC2t6alI9DYUtWAdwjRyNUqyuiUwiJC+RHashVIMp+2n2w9Ym7n7TuVBfZ
# DATA 2fgoLKLf3t/cqXi7u33Pq79U47o4gcRtR1Tpp7jpfmVvSbaRW5sy7khY0T+mXvYjPlXvvccGjtLDc4GB/QPsd1bu/IyG9Ivk9V8w
# DATA UUOX3OoBwXEi7+9/Ev9dNRH4EVA6sjejAulX6MELj9jlrWY1cGsVBAivlS8TzN+hnTw64/HgrO1SO/4H47LoIu+wU3VJoSLNkrwh
# DATA JEeMUIc0KtjSwOX3+Rwf1PH5dnvn/vbWg8/hrNIv2F4b9/a2d/SDre0Ptx882P5UwFTtS6icDyh2RKfDtOlYGWvOmbeOOmkidaeE
# DATA RBzUE/WEqcOBs8NDgqwsXroiIUlWRUyU4mmmLkpzv2QvQXL1+bW4G+CuQAIsvk5Ierm4JUM4brW0onHtRUDvYrOKU87YfOatGa6a
# DATA AEZwoLbYo9+fj6UoriJU3h2AdOm0LDE8+koh/oqW5gMF2na/Z4O4B9EFoV7N2k1sWOR0wKx6yXvSjNTtzKSJ9sY2OkNy5/JWWDA0
# DATA BJ5ZWVpXSN/HVoS6ktbZPFFVNOOUSiaawgUl158EgywQDromY0AA2ojPiCPRRUfBjlVOb4UJe72CDse6ZY1kKagaXgV1wzO7cmcx
# DATA 1ZnzVKcLSDT/ESjkz0gCJNdB1TZ+rgTGcJdktnxnbhz+GGmeTSfNTIsdFqNpcGqCOdQhRFiCN9VsqLBee6mmQLkXgcTGFP1zEXkO
# DATA hDKiEl+xNSIBxoQ2hF+zA7UxmxBXIdf9fyQHQ/IlJNGbYklCkbnOPayjM6z8lSJKM8td9GQ/RX3BrjzUbqmCudw+hmuhusXpeFok
# DATA FS7XsTy1pTDMfRbIwPSOHsI9G3Ev5N7NH5EVrbnCOWj4CQcdKU96vPi4N0WooIFdJPsjTDt3saJd+WYGs6Cs1Ph7DJfl09Gkp3/D
# DATA TWL+yv2diaf4M1t54pq6iHF8hSsK4sCfswc8M4gfEUf4TUILCYKIxC2hqP76r8jk9M/lF1ANMmZUFrUa9p1i9dQy1WV4uBfwrz+d
# DATA 5Yj0in8eTTpPT0waFQdcqGwpBK9I4aRBAfFKUVgxFCDZzofPa6iSleTdNkDNs/xMnuqqY1FpnSl0HiPTJumf1L7TzF/giuwnT6YH
# DATA 72TfwX1gQm2gRomewdfXWo1r/yq1ySimy85RyV2TWhklCKWoxkOPruILBqzDJAG6PIeMJu0mdh9pSEtvRVXZ0aDztGhRlRX2BKkf
# DATA /1GZkFUiZMqu8k7YgLxyoHbhc5nw8WT04ozV39wP55DWk2f9Ya+Vdju93llq9C56bmvfuXPFSivaWD7I3Mnl6nh+a98JyoqFE3WN
# DATA 6NFE8qjImpqG1PwE7sPRkNDS1IdLLhoWShCzoVmGYWwdZHiyBHryN22nMNUr9Rc5tmPNd62EQy6mlmwZnDUOfXzaHzo+7+rQyQ7B
# DATA STnJ/qT2pLhG6PcTMt8+Kd7Javt/chv2au12FkBHWt4QPB5JZkj/wFmiBeCp40fXCXOP/75xwDsuZkECUYy44arlsDq0AVn83Oa0
# DATA Dy2kGARJQJ8KxnsIAQPZHs+Z7pgEfMtBVLROnfQFOkO3ufRlypGoXAk+kr9VTS9VTWE2HDe4CvE9jjjIyu4Jfx9xOBkSf5cJ5Sro
# DATA vL0kPRpV5cZ6U8/f0R4WDdo02ECWLPsPz73LLc2jwnOjbO3h3rGzCxaONlF26nzO8w/IVPB2iRzi5yRA/AJlBRISvqJr5s/5yRco
# DATA TfyOfBW+AInib+Hpb4jpTHKMkciZgty2LzF0kcFLDIdqkEJJv3n9N2k5GJ1Ot4mAOvXEUssEchqzJK0YNko4JIAto0/SRxIei4SJ
# DATA levcQkHK8iC/T6gcJVam9XHUPbvKfWjrgNBTtSYryCxGucBVmnlqgpoPElDhX+XnX2KLTljj5Slmtd7jvffeK2+AgNjP7RWB3qvM
# DATA mr2+igDR6yHUo2nPdWTVluKzou+JwsRUQ8PnBDuG9nESJOsmG4dJhDcTH0gqwVIzfihhvQQcWiVThhBlus59/suBdd03e420vaZD
# DATA eCOgD5TWw4MVE6bCuGI0yczBGHbTk12U5KNMIiT89CejId2IeUbh3jDlbNxFRCIqCXOQeUIBDz7XE7+vBHhcEvIFs3QvitjJZUaZ
# DATA hOwe+dOvXqSWWwEtJWk5g2XlvqC8hl0xWXkO3BCXxaQ862gjOAd3X3Sf1G4kawMVUifUyPXetTny5beSveMcOG4xTdSuw9PUmU2P
# DATA R5M+nLr+81wCD4f5KXbqtoiznE2I7V5jBGSdjkZhzo0jZZ7qD8u6QJqUSf8p4a+23ONFC2Jp0XVgH6973aJrvhdIZPzIeKkT+8tr
# DATA BwyYqoTgMoGaBU8tRUOLqqtRSdlx3ojSGesuYGp6Cc00ed3OXWBCs/zlW9Qmf2535Jt9p/wBOaVjteqQok2AeoUEXfAD9UM3D7qF
# DATA PprKQWKQPWCY34ddv0xBqEZDIo9JABSoQHkEh8MLJjWVmBNUF/d260xhc0dpXZJtqV4qioO+XngcZdJ5MHSnl4HgGJOWYximjmWW
# DATA k7rrbyTG5BoWVWMVf7P0Wmpc8RXYYB9kocl4NBBvMHoGC7BMdvCZuBc6wJy27kV5xUdQD/clQbhSS9STa5auBVXj/S4ZnwUfxX1P
# DATA jru7ikxSgQOvTSKdIfm1HcB5rDa9PdAqI0LD0+79FVRcQbspJaZyZcLoZFowSx+Dn1pwAqqdfeXxezgaDWo2Vpz8zYPenfIqaMIh
# DATA CbfUbONWIaGGiHczUc3TZ01y4wB5Jh/jHzXeRrYtT4Uma2ue+wG/9vf5RLrQ1IMxAy5kxMW5JWtgJ5EYigCNPw1Wp6KuvDdkW3/o
# DATA i4GeNEO8PzhZKAMYOWfhT4QkLEvbjbOTQRr2r1ZRAaV9bExf4GFgIzSNmxxl/RJZkHO2wsMhMo7AWovTqfUGObqohCp7pU1zlfd1
# DATA dEdpn+TAK9UDtKaTjGr/RqYiv/tDAgm1H7GzGnCKSX7aGQzsW6ZW4hnphT2ZauqNycl3NqbwPLsqzRnwjCAPqXEmVKeQ3DqVKvhK
# DATA a3EN9f8J961foYX89V+JnecXzr1K35l0W3grI70dlEJVnoutgMZ5vmFhHPzfGJ8SM82OqE8G0UjXKVeV+USr4FFjiuRWSS5Euwej
# DATA We9o0CGYxvRpF891tqCPzM8ZvYiUmQiQo1Gvfku2sJ8lew92SwYF+3806WlNtJh0FrAaGQ282mkLT4n5Qs8IQs4X07xDhgkU9Hud
# DATA AXz5ZjPwI3awQBXun+GlG2/l/viV94jukms3wD7vwruHys1c9zOL28t4kDj6BQe42Pjw+v+FqKu/qhrdF6FK+qev/9IfNans6exb
# DATA Jxp/1jSd0EvLP/yLbWSOHnFCrZs3bwhPezHpnEUbsYkPC5f27zlNbXJhae3bprl5a0HmTDPz9AIDcV66E8Bml864Ty2g8GJmq27G
# DATA dE6GpBvzl++/sinh9d8k6482685iIeyE4FD8NPkMag5cFwzyhLguyAIWx50Ja0/nWGvFWSNmeSVC7MgzEWMZ1soWQ6rJKmXlfKVo
# DATA KZ+h+uWVuG2VNhK4oSY0sMDGbAQyM4Am+YaxfDIa4GTUtMXKMUqZ0TPTErwqY5pawOqtPQijU7nk+cob05k1AXaljycEFL6fwtj3
# DATA Vw8u1pegNXuWca3u8zDDumQl2W6Hx0NKZq7XJEymy4wr5qRqgBZx4wVyp2U//OLAmYzqTmmeMv8M/ieD9xJXylZabhvJq38gqvpX
# DATA 5GPyUzQP/oKKc7Acm8WVVRHxAr+iT/m5cKWfysNfaQAdnhJPnoKHpK/El7xMqZoFI4S19Gy4AonmvA5PjgXahVP0/1Js3Z/bU8Me
# DATA WISWY1wS2QpqkaLDTvfZbGz5L/ADdqGQE7fswCTOyejL30viaJUbGj2y7CTSRgVKtyaS0NnPkWBalVaAqFjTFl9SmDp4Av9FJ0fe
# DATA /k0jV5ekWT+nJF8oKumffBlqwvUVfoyPEWC1CX+w5E6YeDwQ6Rb/yM4tBNcK6ddlX1ERy06FwKDkbcOvfa5eza09RwpH6MkCvsmK
# DATA bWMvhPu807IlXCiv2zlV9I9iY7jS8ur2gr/oaoYvP5Q5TD2zQFindUF2q+ZlyY+OgB2hprElricOBb0Sp4KSbCLkrzTKl7rTDgtT
# DATA OzONprqznT4UsIKlbXFVLLAFvRIWOpqnbYGyYm4mtXrVXfgeFmPtv2eb2ReUC9FZRDVdeiozwYyWylVIQdimSrvyAsvQHlxm+241
# DATA 5C2PZp4AyPWKNF6qsTcbTKNK1JO2dZiOJnlxXFNBp7r3dV+eqVdYBfy10iHd7FLVZprUci/WarrjVdLocPPrbkdeW6hCBCq8eA/N
# DATA l2hVZXjn/rBR5FPJB1BLJZMEa/Nc4Auy6SP6BH3cjGd/p5d8gvhZmnlmHyrhmH34G50UEP1c2DEm1c05LDRIv017ZOV5Z7Iy6B8a
# DATA BNgVYKrp4q7K/7e+XGmGydCtP2FP1J9xeIiOU9c+p77GAi7pIGn8F/v2xoLFLyi23ZZZvlBOSPDf/2ADRtEcK/3cyxSVMUhkDvuU
# DATA viGV1HzMkcyZhNPezSeYIBDKyPw3S6eGWGGn18bM50oIt4DVUJk86P8g77X1dtmXTVC9oNV2WG8wzFpoA1hp/lYU1ZUN6Yw52C+r
# DATA B/ZwI9vpvLpLke1dNUZEYrH25oGVhRH9h62JcioOJ1QP3T0vJbsZaJeLCI53XmnSgE/IA43cQJNtPLX1DpJ51UEQ/ncq+SNdLs3L
# DATA fa6Q8D5kAdWFitiBXVKqgHuAE2C2oC/4f/F9LCgW4i9JFfgVumyqK8CvKp3G5UjfZg+L3wr25U9Yome/wJK5dpJrvTgzp2Ae/d7X
# DATA VPQgWsX+dQYWcSwBet4ybzu1lU9HZGYdWPX4Gsk6e05GJeYSMltZ0KaG01BSKb2x99Nd6YG7xR1LyUMarAHWt7b6/RzVpZxevnK/
# DATA i9JHfyjNZoEfFOPmUS/5LFwo9ka7ApMy+SfOXsHbH7IA8SGNby8f/8hZOemX7b0FPbaOi+SS08IZTGn4ttweIQI0FV6nOAMSoN2Y
# DATA FrsuXxLp9fLeI9yg9B3yAa8EW69gY7lCKJben2MRrCeW1NI/urAAV7JqO7ZblUDDeA5YCmz5f2VVsnd/J9BKip0MtQJfLcK6vxQ0
# DATA XRfWhnV9P6c4P8RA/63RL0dGHhuw/0YJAfS5Y8rHkmKpNSvo7Q2uTRkILQnTe0H1BPcTL8gudLS9iN2VmvZw3Eu79+ZGWJLiZUvT
# DATA X+Zeog6mLTjV2Am1gRbWOTcV60JlmfjRJ0nHvwYKXXODqcWXzbWnWOqBzAWZdpoJLJeLbAl9m5ZrfrVO4RIqBcflz27R9UzUK+Fk
# DATA xgncjNS3SoJRVzhaLgX4RFogZ2DZPHfAJFmwpnqibT7taXcs0YAXiIH8zzEkUaBMW9iu7xH6U+9ScBvJjES9CSl6/fc6rgGNC05x
# DATA rb38gliZrbBUWkzfTVWyA5Hi9EsSrv7cDZAymh9t+6KdXG1uwS9Uid2NBx/u7m2sP2h/vLf3aLf9aHtnbxEp8EhbXZKXVXWdG8Xv
# DATA LwXh3FL7aovpr4l3/1SRZiLpVEmyq0YGzMAPk3KB1mTi0QakuX/Dmi8V2hDbW8bov6hqzRAAl/ZKK1ZYwtyDVWdVqelDurhWRrrg
# DATA +5/phmxfefZH64USLvm6xPU7bM6weCDXse9YQZCQOwYFxzf1ZfrhzvbWXntj6377/vbD9c0tvGLa1iNr5I/WtzYemGLqjRF60b7B
# DATA idKt+Cx46E0iu6pikBXm1a22EHkp6bEFj1WrQYfGFLG4+LSRenmltajpxp0zkOEff9B+9PiDB5v31FSohig8IAw+cqESq5xw94fs
# DATA raXnZd9VdZKCZ0iKWBL4TzvP8+UI9Jv2413S4FiRvRrZOJZNLLpvpKBKNWeztRbjKdi8sGVbjj3bdUtbkhcimpVcPBiCpktMVJNq
# DATA krrkInhGqEq0KSDg41qkubpFfpyehbcA55pQehe4sPCqGhydDvOe02DMmdG+ibhf1OObMKs7+umDzNpmc2KcL00gYsf7YOkSNOCb
# DATA PIQvI7SiWUEpzt2llm0WEKiHCmWpdOHjpdElvuRs09qxgc+g5Vrx182lN29j/kJ9HXzDFQB0+2WdFIdHMXUe7JNFlX5ltJX4+5hf
# DATA ppRaCq7/iliyc7nqAcUISDCCFZh+X3toWKTYw/dkBmXFJkid5zo7J+y/Xtui+NrzoeyEstiiv+B62K7eSmzzKSvA9QWSy2AHyaev
# DATA WijqzKaj1A8MeHMLo11vqY+incxFhmUKapu056dIFauxLeKvSFrfUicsabilenxp17fAtfELN2XeL26X5GHQYXPe5Sk17gRqt5KU
# DATA 2qL/Wpa+lmM4AUYgTrf8D8m2aAFs+fbAEM86n2D2d6CpsslbNYfe2Ychm7NtNXmobGbX2ldFK61LmGMplTWEJDP+Cs6pKnUNs6t5
# DATA xIkfxRAX9hB24T1VZStohDybSW3Tko56nmLUdPUY7MB1om5lk0LU0J+YGKnOvApVH9kB4do1+dQjWzQTttOaHZhQSzHzYvcYDavj
# DATA /ATP1HjSfw4Ejn5mpR70ESse/OW4ZC/s2+Y737HDTbsMNiWGT8KfhJAduiIJ+NS/q+I+dUm24XeMJq9EHJBypFIkuIfpmbRdyq8z
# DATA DsYin2ZPScnhvm09JPdiKhiSFZ9cUkaYV9HlxIWy2YvdM8sEAXsZD0zovvSyOtjBfOlfRxcY65XWAv2PRKRzq8aHlB+46mVp1cNZ
# DATA iQSqPyPthOftYjWhfmRL8RwBcZmbK3albtWny4ndcxWYyqAeE87nL0al6P6t5AFhRzBo6qyQxPaMGZQWyXh2CCNKHu88SBiZj/P1
# DATA CAQEIyHBDE/yomgspvPh0B5MJDnJB5wHZigkQDYvewSWxrfKZ3OAqUqzbJSZMqRaD0d72BsDb7Hpo70jVF1kSVUmio2HW+ufrn93
# DATA o83aJ5g69l+OaXVoWVQjmYO9A5RhwRGVbXUZEcEV6b8v7MwmX1b7s4WFDjwL0EJHKlINXkpjU9p0MZXUHPoU1c8njHyDt9kFccVi
# DATA oGKa5elKS/DFogRWfxTSnzgtNx8chPzaq40YCbr7aYAHiQU0HfsWZu+gGFgTs1sQjMlx3p+YyGoRihmq48VUIHGAc58JHTDB27oe
# DATA tOyxmzFa3PTjZY2164QnUh5ojk7MYvOshno6AZpgQnc9pz07ORvH3XrxyXawvR2nPDc0l9M+SPyV0xc9yJSuIoJ3h387kYKxYhoZ
# DATA jJNICCp3Xsj+UNPvgFIusKrCO+2xknu6Wk2OdtBKOc7ICmduc0pCrP1d5oMnxCN9fUO2slHqMHUW+ePWUJJklf7G0tFlLsKOWI5J
# DATA 8KYJEZzhMClXvI96AKKR9C3ibC/gqcZbuLw9iGWzKmJkWTZcEBuOfudjHbXdzZfhkE5yO8C7l48L/eNw1h/0JC4erhekVkEPiArQ
# DATA o2u1/XS5J1CUMk3s9ctVkrsd6UCvcdotF7HXm6CA25bNVlR6Yybe6Z1VBWSrhN7iza0c6mukWm+GGKgGsr4B3ajtI3Z8/iLvzqad
# DATA wwHF1W+mUfh4dDFk/ADaWbqlxhh2XkaJpNU6kN5/eczacCJQ2BmkEphuiAIY6gSPP5pNWzdWV0WBzOkwrA7u6j833LwXF3FKst1S
# DATA 2CnJjn5NXv2KjZnLKjLt9Y+jXm8mdvZLBTvE2NTiT/dPpGZBz7tfw0EkbHy6zAldAmkPyZYNBi3RG+XgjkyTOLbigG/JeCQGOc8z
# DATA 1pn3lrFavi9L6EUWxdeV+lSWehM2sI7Ch/tZZDdFog0MbuvCTHJBC4bN+Kw4dAkoIf/8N2eDl2NtkxPe4sBmbEKUujYRmyoMepQW
# DATA i8bhc4oPeEQckOdAEMt3Kxreg1IrFQ2ecpWGNwLlb3NVxQ2lCqk0c7QvFhKOC/kSXBi0t7oxmnMFEZwsGYYAGRl83yKCjsL1NmZD
# DATA 8tI76Rd4bWqPnnnVhW5UrvDA1dQtNCwBwPI6YYCx6qp/JwzbzDmnIsjW1sGx3QUzg3VtujpXAnHDt8z5brknOiIesc8Ai0NC9mEX
# DATA tklJuzhhCVqlESM7mtOkFfPinDTloVnC3qQ99irLtLJtHh2ICgGOPEWR5HQK3SZsiHIZgKXyFLSHZ/mZDfx8QVps0ISteDc9j4tA
# DATA NkgMpVLLq9CJX5KLEXKdf++o5r/+02ou8gGcnBxQG7bORZeTAtWqTNXAlZZPFhb1bA9SkDjQ5hS6+pN54OaNxM7Drry7xFcMk09o
# DATA X1XHLHLpA+PIXhehLS7YNnVBrG2kD2QbkkdI/YRrYmBooMK2Pe70FYsMrC/E5szDOkOkcWEH8mmeBcHT97BEZ/L6lKQwK192k7NM
# DATA ZCrOoOSHoUi04jDZ9y0SIKd71/8G+8bUskhGU7H3T0XD/FJNedNbgXpiz4EEFBGHtx5nDSt6A76AObVLIjKwXeI8uEksfthVlle+
# DATA u2tUu8gsO5vVakTf+6NMUfWKZKq6lvJMPhKHIWQl1x6FznhFXajjBCAUm6Lin4hFSvijrkVw57imIJw6mzM1Rv5iw54td9VdA/9F
# DATA q3qzOrQ06tYTaG1cX3FH3DwQCFNbHCxv2qdosZJcvSdnBiOuGAS/QjmY/z/wVYIsbk/yQQ6E12NWscEprYsyQjoyvAvI1XQZfbS7
# DATA mQ/idR4FVRTtpz6iIZlplkEhio4zhiZSCmTJHsTWhw6siPuZNr+XYyNyTf5ItcLLm1i/XLRazgFHCnS7nyUWy7K50bWQ54T8uMRU
# DATA uZ++2WSput7adM0/Z1XidhmI4oLayIh8oSM/WsqDuRm9LQsAI0aa0Q1Y3Ykd9RsloSIjAul/qTr7DztRL6Y5VvrhlXzaXaFSKyZi
# DATA hMp0ep3xVCAvvViS+P1wQW1DaXo2Rxmqc7RJlg36UbPYkx3Mr2Unka6ytzWPrF5wlQ1YbJo6UN6RG2iw3qEmKM3mQUwoXVEQ8LY4
# DATA 21hUtxQwNCMVaWnPJ7lRuSgm8lhe9QtqroKa2oPO2WhGMVsOJw95zYIHMuA3paw9eiHBZVlabClELP8Avt+gP4EUW1dWR1Xp3mR1
# DATA ViVNyxdKq/SGKHs6nV8Zpo05es0oTq23IDGITg/5RiPjBOBZ2UIuRW8Hl4r0gl7P4G7yUF1KFnHMZF/DuoD5POyM7TvIPBjQTCc3
# DATA 5FzXpNhnctJcRB8k10W9bAeeT2RMX+ToUZvhlu6AoEnU2HTGvvBlFcpvw+KuaBanIvmjXXFSk3h1qrxV8THyklrZhJygGpc7wINa
# DATA utIZ91cQ73uF0WhTtoVjG7wvVhRu1hhRTtiv3cof3CBjV5vf1rx3xPc+hhkfwLuXCtu6l3d6AspOU3sygokYDfvdGirM164zQtHp
# DATA MYKRBwXu6M+b5RnfOd8ldYkT+pGXlrL8vEupL4FdwczFEqxb0Zn+yrjCm/ZvKBG2rVULnA1gguMfHY56Zy4AteopacJqmI9W0tLi
# DATA bJVDnnvpArBeCxMj8pb3nmoND29V6X1TUnZtv3gwguOzjg5GaNipU1xwBUQ6616Mmoa0bagkI8vWT3UiKXYeVulwf4wpdn/L4C4Y
# DATA wv07ipn8BWriIoK9twbCg+y82A20w1WpiRgknwFBQPSd5GHiNXKtAsYIpRJMo5UWyePHm/cbvlwo2YfJ3wroELffldCfm6s3syqy
# DATA sPjmiw+6tr1Lw6xbU153pwKGYSfCNjbhwoSy0JEsBnk+rl0XRhlXnXKwpsSz/tYLyefIfaUsldX80at/gr///tVXYgpFqFVG6Yll
# DATA gg6DZn+tk7Go/BNstnwD8+cVS86Zr1//3w3iwC9e/zWG/vrpYnB0aURHG3K6crlLW2O/McGrX4wRFqPWmTwtTJI7/IX0VVKet5SO
# DATA OvVUz/RZg+1R9Kej86UnqJU0IUGRilUv00jHdfXVVehpc6w9vEEWrAINP8vMzC2ztbGGWdXwzBG6pE73MymIg0Ip+ruxPnk6w+3z
# DATA iN7ULPm21W73Rt12O7O+bKBnYEc+qaW6Zyk6OIzQ76O1ryxD2jCkMjXY1ntlurdGQzmmj0YaEC7WINwUEe+xTmDjrUecZhM4PYhx
# DATA Pdu8GP/WSCpOd520mPWYUFvdJZDAlrXUaepdNHamunK8HC6fcM9M3WWg0gvURb4p2e2yMoLILMWqaoO7urrIppjQlvZMyhfwKSyF
# DATA Z79ToV5P8+U+iecGkhd3a+oZFsRq4OQejHYDhUoT9IC7nzxyqSz9g6WLWuZQjOHIxd+seQcNSa7axsgPmWRUQtRLkzmTYWd6XNB5
# DATA gqaKgM5Le4m1TxNupILYqU7amKB99IeVPAL0Cd8x3THIb14E+SFXT/llosTkgUYbsX9ziDP9tsG8w6QClATbm/usnNRxGJoiHzbJ
# DATA sEmJRT7srAys0jrqDqcDh4U5NmGP3pZm4iaNEbmAcVK6WgocG7qSSVLuezsb63sqBffO/U93/HTcdU4GZprhu0HROOpRA3Ze6PQ0
# DATA pasBtuAKQDSaxhG+qOF/6vLkwfa9T9obn7lip8stI+GgvEtIwu/NTsaFTfjnbhqloqgn+bBAT+xO0e33W+JPieao4bR1PUMGBAvb
# DATA Jte5dpv2a7uN+63dTo0fatF/Opyd0ILjn51BY3fzo72NnYf1xPz++PEj20uLn/M/Na5AZ6G81oZrPrn29ac1dTlxBB3miLZcUrPF
# DATA US2jfpKfsSgakcpZ/No9Ayp8svGiP7XstR4UYM6VaRyae+LATvtcWvLEuEyFzb36ByOq6suIllsDl4mo+94clz0CprKBUAQWBsMo
# DATA f/fqS0KZ/KM//O+C/zvpTH5wCHRjfPb1tbEK/7t18yb9C//z/r1x4+Z7t9Qzef7ee7du/VGy+k1MwAzdhaHJ/0nX/1tXVmbFZOWw
# DATA P1zJh8+T8Rnw0eGNpatXr+7knR6cd9oecEdHWCCC+SBnbrq5F8n0eDKaPT2OBVBB+QbUsiQ8Tsnx6jfalZDKIMXqTdVTuLrT/Vl+
# DATA wjXuGC7c6idyAfX3qFgiZxO8iEERxUpR0lZFJroxoLLqT2xT/W1f571nTl9dTZ1+Ouv3uA9CMFUf6GIJVB5uy8BYugMYUKLtqXz7
# DATA 1VdLfd2BQcs9XKcBF0MISA0nY0ys1O/BCzvnEbuekAAgIUbGWX3Jdu+szmdOcbXAh4pprz9s9IvOdHpWCx3k3BGkD9kJNLGCm6Da
# DATA SR9d1FmWHg0pvVuH8cpP1PfNxJWEpUuy9A35t8bDJh7FI2dO0x+OZ1P1Uk/v1mgnZxW5r1ZFxYp6J9pVGRrHovCbthSv4X2Fbmog
# DATA tYzR3IFC5EnxFKYfjgNs+Tomd4Q25s4PNqzrhz/QdJ33buPBoeNyxKFGpN/C8C4zmPVx3/Sw3e4P+9N2W3rGytnRM9gIqYPaYpTN
# DATA fF3WsXbYV8e5W/K7KwfJl6z11iAK51qtZoLz0Pbmprx3E95zVnj+U2WFj3oMenP0GJ51zByQvDmaTa0zAPOt61Y1p/HxtFoK4oLM
# DATA Fqb3eqBr199rrML/W8PBUgZxLIM/ms219HyRHu/kJ6Op0LpC3eg5OoGXtpNwavLd3Y+T6WyII8PDgCVSO7xocNSgtaS/aEF5BXVW
# DATA 9xWU2+mF+5XsQ3J9+2z5w9HktDPp5b3lR5MRehsmZjntt/AXvjMzcM5zZ5K6LDBBki7g3O3QQsYO64CiuG3On33sNEQFqUtQcS6e
# DATA wJj+UUnt4nzuRIlRwihrXtBBc0zhnlbY5or4MV27Zs/juYM0rBfD3QtSdj9d52SvP5AoeVQwfpDD9XVCNM187ueU9h1tyXBRmotU
# DATA Pqr5B1p8ffFjoos4Lbwm1v2I3mYNKZvFx3GPk5Av7wmcsjtRL5ZPT08p5+aybpXxzE2L4cw6pnrgITlQaNxWE4yYrN2w0FvwpH60
# DATA sSfW1LVsARdZ2CjhDtuxdg/OD1rtaOvgBLbwP5pstzT5duBQQhsIXXmtfc1Xa2IIyiZ2c55RzM1275qkblxXBinLLlVmlkLsZ6ko
# DATA S+4m/rfzrEU+8UIRTvUGcxDDRXTyNC/x8BK27CR35Z7E/IcvZCTSDmQsQUStO1VWwhCH1UUH0vvLqxlp3M3r79eTd1ev439u4H9u
# DATA nlMxtWHvJNfjTdumHKAh6oOsdPWDqPV5C0ObOTnq9Ad5r0kcI1Ges2YQmR24FlmIWtRGVU/2ePPGLFYVk/d7nxX4ZJiTxlYm5jaa
# DATA DdFh4gSKdpNH27t7uCvI1dCP6MPOwe3uZMzxRcYYE+Zqr1Ek/RFs9KmT0DEvZgM8xL1pQ91YCJfPq7qOBfDZD6D1xmzajamySivr
# DATA FyNOcMyVNSTOv5Z+D1nvO6urzdVVL9qA62pMf4CWiHjMlm5Oyqpa+ZtWtMNyvuSLTqFK1PzSDdPnzPRXugqd/p5lVxw+zycghxbo
# DATA PFz86azTQ5luNO1w8leECun0h2x30D7FePNzWLzkdsVa2IKuxFELakLuMhOY1dlgQOD0tUm6v778vc7yD1aX328vH7y8Ub9x6xy+
# DATA 8SJ6S+VTFnl7o5yZ9VF/StJ7z+D8JzwP3sac5PAhRRpZOZ/bJ50xCSh8J0IBZf3e3uZ3N8jMADcvuDuh01B6f3N3/YMHG/dJDuuf
# DATA wH2SHj/YfLi5x0/zF2O0JeHTjc8ebe7w09GwfczZw0wVOp+XmTtxX9HJM0zv5s7I8NlwdDpUeoFE1bTEsBwniM4I7fQocTovurhm
# DATA ATduUwHGYFvN6l4J/Kw9nXSOjvpdVcZe1tXkToubwD/eX119b+3996+/e/O9m6vvv7+mbi1UinoQKTRvdJtDcnlNpBewd2d4gy30
# DATA IqJz8dMzks0iI2vj7p22VTEeRDoc8fM0a8zGY5CFDT6Yqk/fULa22zsbu0B9YS3vr3+O/3y6sfEJ/vtwe2vvY/zj8431HfuyUrZQ
# DATA BbQ2mqCDNjWfmG6xz1BngoeO0AMOgh4hF6CGbNOtHr3p521dj0Lzp8+Sw7w7QmgCXdA+BgLNzjtuH2dyX23JgwN7t5rH1CG9u42B
# DATA wm98e6v98faD+1j/WZGoM3CbrH7P+bgiX+uJVlvf4BAWPT81dMQQKLaoaxrFOVlxtW1cke/lkxEw0M6wSDBGlg6sAIvYpKKRbLw4
# DATA 7swK8prvdjntygn8TriBRA54w7ng4ma+2/Ib1QcOZnPN952ReaY9ZSiMIh/n8agqWhhdqMJpm5td5nPm3J/UFrli7xHP38xfsh01
# DATA tzzpWKnZN7cNjE5yNJvOaKmGaJMrEnK6NXol+3od26rGgofdrthDjwv0UuKkTSDQJD+Axb0N8vIUrvXcxZPOWQKtDpkXdAaEAJEU
# DATA YxT4Fe3oPCVX1CWHFb80bKspntJqi6sU95q2r+MF1sgZfB74Vcp5ZwwNksfKGnMdiN3y2vXlG2t71280330f/u97AaBGKj19gKv5
# DATA AcaMQntCwp13u4pwNPXEoscEsbBNpI/DzmAX+ToBI6G4Slkz0amrRvw+ywLIr9Qy46H/tR4JkEJB6UxjnIu1z712Z5oGYtq+ervO
# DATA gNL+3FnfWrn8+gSgYlqQZ6mdLWhmEdMWusfXpFSWLMOaPh9gOCjN2uj77CFQHHd6o1MMFy2sYZhqLkK+x6jZ6Y4GTessiMhFWleB
# DATA J2Lts+XMoL4DqYuSC9VVwDEGYdZMr9nLgX4+hoVDvVPNGorS9JkBPlJPqKQ9VK94UZiiLsSE6ptifTKffjCLd19QCm8pva9qYZ8/
# DATA HmXmZw6JhFlWa7R134wa0lU5Wrn5zKy5LaieuqeBryGZi2aOffw2yTZw2+cS+OvG9UX6/Ej1VetjHVHVFlMlmgf+JFF1kksqRpd0
# DATA ylHiIeIpCkwFwVLFe7Y1SsItbGt27fxBltTvwOCUa7WNLGs5QbXhvSIeWYOwOy11qsIEhD/3l9cO/H1SeW1Yu1W/dRPvDdBctsjC
# DATA 2EHXrMZV+r5OUhyjmQh3BOuMB/nTTvcs4ikrExguT0pV0L6jSNHZYXh9q2vOpv3rKFuX3MTQNjPs5T0ZzbeSe3ppEhCKYLNMSUWp
# DATA vNaS/DmM4fQ45/pPSHNDHLiDiFjoEoUSjFzI6f7IlKifD3okZTpXNnNwQrLiUg6ipmq0hl/WYwysjHMdaKIoeNzcK4ckyRs1L2xF
# DATA UNsMfS5RqlFvCRzcv2/T5NOlVSNdR9n3OmWRuWJzKF2vXSQw25m6YXL6T4fEjl4WMLO8E1zVRuHkIi3Yh4Xwy/ThiTJxgio9tzcU
# DATA cjzTw+hHB0S0VLdMEJIiP21stNYZ952rtyKT8FxpdWukfcIoQ4y2IDPzyuHZsto7FJvh0AQUyXTQWOcoR8OYMRPYqC/G9Gk75Gsr
# DATA qa2Qt/AxeCiwLLAH28xjeBxWct1DPFoq3qYgPTPJi2jfIcsOpuBmWwbOpeHRo6OjIrfU5Kv1ZI29INxKFdrY3Ln6DtfYUppD/kno
# DATA Sn9Mwp1+w9W7jI1k3DgCEL1iCNH9lH65WRqdF7S56YswIAILGhUOQfRgzovFqCpNvzgfKExWuMyRIZpW6DZrA9XDTkJQhgncu/uj
# DATA XurFE6KLsWCx7ktvDsL41FDllDGAnG8mKu/3/RkbS3IRxbhpCmksCNQN+6DzRnrBmPkQfUlrsX5kt3ku1N0Ff2R+JlUqQfHUtCRu
# DATA nw9BKH7ms0JnQrCbVjV3Y7WUqVOUC6QaNq+R4fxWvVeC7sUr3aAq5A6KSu8cjVOi0yCXfgdvXPyblrllhWXwUgbXVKdVNm6T+3Du
# DATA UAwqokDiZkPPsZ+C9NgndDYdz6Zl+SzL7MnsDaO7TNoAXINDtCVDPYcj9KbB2tKSROVO40DXRoPnyvCnywq4BmMmFwLvRw7fCsWr
# DATA nvjIG/0j63t7UORoPDyrWW+BF2D92SIqVRgX3OATtBOc4UXGmQAVQVc0usfQoZpFZK2uyXZqoa8Ej5+ftLW3gy35WsUcjoT2d8vd
# DATA hlF37z3e3WuvP9ps721/srGFxHVHJW4lHyg2Dyc6IaNSEbecqh6u73zvg/Wt9uPdjZ2t9YekflE6004PhCeoQbv0WMkotRgfr+7R
# DATA +u7up9s79+3q1CfYJ2tytFOB/NQsAyU0zTOoLytUVB8LUU+oP+07XVO3di5WeeKvKBNgHHubK2K+QFf/goKIjQIsyrj6Ikos8yeI
# DATA 62HY837a9yQN+zKC29DIP62WcvDmL9pUoRF8uP5svhqYP+fy5kZF5wXr6dlZfg3Th7G6YoK6d1ubmPpHrLdd9H9goczV2VJZiLCw
# DATA b0RWxaaojYpIznHnDA21dVu161pfIpMjD42+U7lOqzsZ3C3wWuZbfTlUxF1dlvGsB3XVJ0v2PwjQpHVltvylMOjUpUUV0lVmC/Ne
# DATA ixLQVDIGGlv6e/2jo5wwz/hGcJsaHcGcIS8BidfjxuRjr5PXS1foWMjcp2ry4aH6046taUaHa4F2KzuuOww3DlH5e9cTdOAodf2m
# DATA 6mhTmS57B9wXKDCEIe9QPqlknqO420Ole1Q2FCHRPK3peSmDtmGkDVvmE5Fy73HS6A94QhuVcrQ2/Z17rpR6aFc6EkGhmbw0QsY5
# DATA Soed3hk8hBssBZjO9q+qBbnK2Z5mCmICiyvdLufq6IJ4wp/O+QwVdcC2p4U0z93PzlO7i6S8Ia9AIRucGwSqaGrDv0nko3ky1zWP
# DATA hj2a5NCDp8dTbTe3OSLc11l4biQ7ZPlIzDK4UTy9yVkbhB4/ICO9D6sHz3VUIBvmmQyGR8eN89cRNmdAWHHM7NSZ3rNdi8mYPz2G
# DATA Q4Jd+w7t9AQ+QDZH9oUzVFj73bqHG3RQPl4MKLM6I9IHKuZFO4wq7ANSisqCqwc8jfTL5MYhmAxZd/uiRsQAbaCcZEnIxMFtZcaO
# DATA kMVyum5gH6tprXGpjUA6Ri91pe5WngRVIjzwYTUUOahGaJm7N+OtfStZN75JaF8B+XcwAnYrOqZEA7OwBzo5EiNoybDbR0xsAg1P
# DATA DkFA7Q3O+A7YiDbkxGe/+RTHp1ldexX3ktdVzKv8KN+T8bI2G2Of+7i/Jzmev7E+59ORmY9ocD9udW0FMenXwzFxks3Fu66qNmem
# DATA svKYy9x81q1u+8CGgK3oYRPZUfzawZqK7b0SJqkGIGf8IMouRRaOsEeLe0cYnChDhcVxU6XccPfj9evv3tp9/HCX/Fo4z5eEQTSK
# DATA 4w68rI09mNfj/EWv/xSPJ6l5EmIeY04SCb+fDFM2B5EETPp46+b2dDA6rKXXhPRnmctDmSL3hIvJNF2VLXT1AFmdzRntQvo5F1Nu
# DATA bU4ZfogFDNfx12Iuo+tMSGfN5q/biTXdpFcqqOkZPEbru4hewqdA8uNjOurRoUqjoeiXikIPY5pJHkKH2tQPBb8dKW6Rneg3Ja24
# DATA V6mFWmLNwaIN0NVlGa8uKridPOdg0jow7a01uKHHGiEpLQwPt32/lO7QVGa9LusOiCfLDM4Wi+uO9eSMzASlUeDhB+omtCw3oaqv
# DATA VVR3NKAbd9oaacndOyA+end11ZIfVHC2mexmsvbffvS/vYt+gHzf1DbFyJ1O522RqNq50a3zgk4veBexIlPJffjf7G5v3Scs6tKr
# DATA ChOcy9049FNNZCiHBUuVJF+i3oa99BqWmcsiANQ8SMMIcwpVtCQcCprNygNp1/4lxJv6eUK++fjP91ZvvnfTjf9cW1u7+e4f4j9/
# DATA v/Gf26fDZDQEYXpKiE69PHk660x6CdkrbifP8nxMUU54wICHEKQC+aWcGR+o53AgsXg0EpRueJJjywrhlCcMy6DjMuEoDkfqR38s
# DATA GfjePDL0eJC/MD9m0/5A/5p2dKynSXij40jzkzGSiqWlPXQxTFTOQ9QTM/YdzVa6tLO9vac09YycqsstE4yexibJlu5vfLj++MFe
# DATA e/vTrY2dtnyZrozGU/NRuvR4a9OrsSCi1JN/yxpoKBisbOne9tbezvaD9qOdbUQSdGubHZ2u2OnuGj2/RlyiyQh7vLu5t3HZWgoW
# DATA 2O892NzY2rt0VwZ9Dgl8uP5ZGytof/D53sYuOkWaQBn9Ep+DCE1T2N7b+IzmN033Hw/704Ol+5Y0Z5T+tPVFm0VrurSOV9LWMJ+e
# DATA jibPUD5oiEdQD9MDTNQ8L31AjlmtE5Bl+mTAlnJL+5Js8GAJeWYLLoyYJ29p40Xe3UW3w5Y+k3Iek6qNs0K9AtqtYGWX2KWSuomc
# DATA qgUyz9L+JoPiHix92kFe98FZpGMwF2pJNz7c/AxnZ9/MxBbOBMU6HjzBzLUDzNShHgEzPcQVfTK0hWLGi+jxJOoSeIKKVqqWfv3R
# DATA I2zJa+gerWyRmg0iXTpK91+aL8/dvvB+SPbuPYp3ROJxpRibLUyHjJHvGopObjYsiipzIFPZOcLN1sXfkewhIWhIzaSKbmeMPqxt
# DATA lrn5YUUyVG6d/msn41K3FNmBTnSLdjXVNLLRH7edkpTvq9+d2nYnE1KCN+v+i0FOsD2rCeGn04t+0aYN0+0UU/fxjBKK0g3Kv63Z
# DATA gIXriRTrSsjv5iOsB+ZvmE9tV6PUMb+iUMhtZTqDICwtGjOhEh1Az0ifaqD8jvV0nZP+gFyB++NbFMWYNlM2+xvkzv44tds8goPA
# DATA dvk+9u0l0fjz5OXLpYQSYItsib/pEoRSI6qpjkcjJXeCSDmaoA/V8toq3EPQintG+208vQ1f9bsnY/40h+vQsor++v4MHo/hxiNF
# DATA nt+qLnR+rnqEv7lD/f4R3f2vDkZXpUV4+pLn4TwpcF8kL2n05+Z9bzIa2/UdcexwyRjV2+pRQm3wf0hU1MJxAlOa2tpkNsiVMc4y
# DATA KOEhSodHU4594fBj+oCB13J8QOuhTqe7jVVNDV5KCvwjRP6yaovUrcj60N/NOwz0oPRynSF7r1I63QTq5uoUkE9nWPBFEeNFjtJe
# DATA Tp4Q4bZ6wnjDsY7TEZTE9KjcoSnTtzs1nOUu/feI/psKobLaz8IvKspKaqYuXBZP+8Pe6LSGIbDyt/YWXCd61NOjhl6yN3J3MEIH
# DATA fvIWhFHdyycgGhLBQDkS48kTIZdJdwLX6VzSKPO8vPHyU9HoEnK2yDfYA5fbBxZVgWnbGiWjU/TbY1m6j2ZpYsuo0QU+wXZnxdkL
# DATA IH59RH5DeLGGIdQgYXQm5KX6J0+Ka+b8w48nL1EvQ5MAF1jgF6jXaTwEqXLzwebWRmniwdjUFDTZ3qSntDMEM3DunInaw9pBMadJ
# DATA K5Lm8Rgu83RkE075IRNFNha0pSuMCKYlZEedFnwwEpVmqGGDfZZt+pqLWobZBxL2xbMovh4s0EGmgvi6LRLe7eRo0HlaKNZ8Gwje
# DATA EysQnuuFBc7xzjHzuQnziWl3nPToSvGvTWNMQe26svAQM0GhYEA+e3MWK8WtkX6b4jPP0/jxiS6U3SjM0uValDnCP9fePeE+KGJj
# DATA Q7GKiCLOSAhHp12tyKG7yrvKljZ28iNO7k5eVJb/1FGvTre30aRDPlTqJtc4eYa3pzEqx1vUFHtLUVQqiESttEF7cTkGSesh5R31
# DATA DEIe1u0h5GFrPGYW3fRb7fakO8gz4ZTQgbymjIGjJViZwZlzAkcF+8JL8jf9nWfKgWKS4NGUUEkMEUFRsqERvohgJ0oO6dYl7n1m
# DATA WfFYWbVmyjGiz3nmdVSnKYK/br377o13qzaAckTg24nldwg9RLcouuw3To/7QEhTeOYGEcOD0hytPOjAJU49520TvJbYCa8Iec1F
# DATA vkY6Vsvgn/YMxnCFQJ7ghpbDrznlKWjxj5PV0er161Xz83iI3tLJ4w8/Taz1UvXa0RncUJjo/SSfdgSrRBXibvjkH582dtubuzsb
# DATA H9XUV6qvNBr7YcmA/e/CMb7BOPmIf933XXK45WgtM2VkzMM7Iidq9KebnUKc6cUZ0IaDteteLseyOmoqTsw1UbthL/BNAZfUvMYT
# DATA QjJnur+6/P7By7X6u+crwK2eoLWF68oqKTDOuPSE8N5nwxOZHbblFjFCinBf+px7kaPMJbhGRZXFT8YmH+8kqfQz83PD1OBYM9pz
# DATA SnnKVXaj2JqXf42g/Qt8RWZ0M+lxrB9TrZWm2HD2RduSaEZadSHii+CZOx0MO1d5+r+GEZSOIu444G0I2ZNvac1tTHfRd+p8oHh1
# DATA rhNLKS7JA7UGFcXzk9Hz3AG7uCyHEmTZpiEGFXoR6j75B5NLAEW14qMsNFiizZ7f4a/ryv+bGPc4xq/pq7Fm08b/gGtZhG0TBZVp
# DATA 4s9ClvQvhwPrgTpcSfMKvZ5wJ2qrNa2i+P+9MWn/HbGvu8i9LsC+45M0j6lahm1gcYSH4wR6PvE5/j1u5omnWJanDrt/REshxoEa
# DATA 8snO8tH68oeN5srBO5li/DXDQGvfadbNr+w7mc9R/VWhXs6do3ByKjmuv5MUdaDG9tcOPKghpE8sQpiPrrSEtuCdmynISWfMMEpc
# DATA zfUDFXBbR8ci+sI7/YuP5jAfjNCjfTqCjoymx+QRT4oT2wsfaG7MkCC01qAOwlVc++ZHyK/DOK7V9iOM7cCaGRK/9inZuWZ2aIFM
# DATA TeB9Oh0RLxyepZoVwX8zCwiRLDf2wZ3LfGkYwotkFG4K1jnc3eO0EjGp4oG+Nsarx+2MQ++suEzI4wukk3nSVVh9yVTNlT7c8Gqy
# DATA stk3bH0uyBoenJLm0oV75M0xGr1g5s4vSpREz6/vICgd18WvEA8sCM8iyWRxyXnBhTSbcaE8Omq7e+JWZJZFAhvkneFs3B5TMk8G
# DATA eVQ+jM7ZxXc6J7WdqojjGlmBZFJ6E1ZAoyH2INb5TIsKpn2kGJL0iL5q4jRPj88t8A2dPpnQNq5N0D25yDl9kkgMRcaKm4OKmB6C
# DATA d2uZ2hoDj3nLPGOKxK3R9EN0woh4WQdIGoIRRPz+wdYnNWxH8/o5BDqYAhGyYBZ0P89txAySsXTMopkZOh2oN5uYxbR7qHslwgZa
# DATA I4MT63RdixsqfKgWtkYBB3aXOALBqUTPzXf3PsuyeLN+FY4MdX9zx53TeCUcGu1VVAukMaemhJK88wOiUjiyNfupCFeuR0SWXXhd
# DATA ifPaixNbYTmuOLXeWSW8Uz6rHHnudcg5sMEBj/CBeNYTakBymmxvPfjcz2pifm99gDlIHPpUcW58rNGqZCiTw5iuVw4vfkOnljgL
# DATA /mc4qmXV8nfpiltHIYnu/EV3RwRObLEd4RE7C7BYS941js52oG0l2huLZgs3f8/eiRqx1uuBLBRdLXrkZgq35enR8rcNBqVsru5x
# DATA f9CbyKaR/VfJWQxLtjlIKI5JFyRoUzVjoPXU3ino+Ey4fXKDBf7tgOkg76B80sg3grc2LrA0kiE2nPZvKouscGZ1DyYSLgZnzrIW
# DATA kXXVg1EclXrWcJPfBZNIX9izyF/JVftohDKyupgXwrwjbU5yHWlJv53FViV88QAEGR/slbQUgqtUYllg+I+LGBU09zdmBSe1gtst
# DATA MkrWYhsOffziG07OlENMySNwhSFwchVRsnbrxrdvmoh9/CwQ931ahp0bd/qTgtILFzHEWwvmXXBz6gomZUhxbeG2FAQdrmKBnWjB
# DATA YrCVl7OGU8ior31l3CNE3XEwqQLUIw0zmbuJYdkVa3SIaRjaNPQ2OrK06E/niNsIOpwMm1B0FtkV1ih8HyZ4JJuC7P8s+tfw70kb
# DATA M1iZ/Ur2cv28qlkW9AcwDNiJ4jxVJMvL9DUnIBQ0hVNG6EdNubP96FBbnWgYyTjYlQZaInMm2dvkS5Z46RgbrEzY1OIO9Y+USPgz
# DATA 2Kyp45GlVBRUi8qFeJBpoKFpp3vcFmhIa0SknsU1v8z87nB1UnvlDId7R9olZ7ssbmxJ9xlg7GDfAI2t1m9dP0/9bldvOxm2+sZb
# DATA 9Lew4Kxc6VLoKle7wob+FP6QVnlPkEiEAVNYmILfoGuN4jgNpTmts3NIHNfgUDUR1R4P+zqEJIj7VUslHVAxO72mrQNj/PrSsOQy
# DATA XYlVCnNpo86ci7J+i57V0B0eWFVhB0+pTrBOavEOqg7VkM9T9XRMbhASD/7cb14niKX91HPfP+wUx0+G4ruTLOezJ0MC8HFoKW5E
# DATA rgZVdARzivIJoojm3STVm1WXwXFxCdQMZJEUjjyW6MRi3C7ealq6vv13mwp+z9kQBB5CFgl0yhfloXxuqoZXTMu4EP5XFUJFRtF/
# DATA Ib6249mwO51xJG/3uDMpWuntP/7hnbu1LPVqQxPLNC/G6JpIrUL1WIdXClvJCQ+avMadmyq6TNWomCAZ0VDETuKfeunGwTupZHiJ
# DATA Xg5L/kcfOMv2LYE8/FekxWDYF/z975zfi9aPHR5NUObqYOomHNAdzDxBSg31TFec0XPBN5RnhX/TLN0m3laRg25I3AV3mrgaMp/T
# DATA dAquDYNiRV7SSZG/DenmbtOpasGpkvd1IV9ODKppTrsM7Ke+uz75mW2mRPtrihTOjk7bylOfgDZ0jmDdXX6Krll+D/yekkWOTfRE
# DATA Cfjvi80Xyj+cL4eCHJfxt8Q1qz7jv8t43UUSzr2DIzYtLUrOn1RW4QcqbOfYtPKghr0cZ9EaEV+ZjvvkMIdv79Bb2VxNF7GO5oOK
# DATA HeAO5EGxSgc/fQdtkfbn9M7+DIvQutOn+06NPhocl28l1yuU43rM6vbi1JjFK1xTC1zBDHGdmfFU+yV7rMaDyWNhxgFMU83EuYnm
# DATA JMwe0OGCSC+pkPVgMwk1d2C6hDlvk8frxO0W9wOeU7CWzkB8OsFZm9AqKb5ICxNc5unEKBHdlvg64z57gjS/PuF3CnTwGYjxpvKY
# DATA cKtPrVM6aq0ISoVysQ8ECgv20Yyd8LUwoRtHAExiOBbuua44jDOLQ40iZjxj0z6NNoQYriLoa+HYj1ZTYDKyKPpGQMfQn5forfXS
# DATA XekMEVgHbph9hm6jy7rqUCq2k0fkWqCyYNiZh5V/BN84nOIBeLAt+LNbCGFaKuxEcZ64a3wnHI3FOGNPf89NQn1tuWbg6pkK51lS
# DATA rXwWOM+JMwZHNWcvj4PBVeOmOBuQKqRAu3UvSWUdKYiaykDvPGcLq5UyuGtsuI8OomwMsXQ41CzLhkKSeCvJUiAyFwg39hHCdm+b
# DATA Do0YgCZditZZi1WaVh5/4h4lgpm73XUfBRtBzrJ1iKibfOIvSHd+b/NWugXsJdZpwohP8MW76IJMohQtS2Ev41PnUiaKbb6Ntloh
# DATA G+gwMRx528tTL7I1tlBcx/I6VNF3J6PniCygNb8MZ2I9QI9Q/9JrR9HW0SlGXXzHDA/WchWcFrOhHmBfkfFmmaN4cbGMTV+1hqY/
# DATA zUs3hW4btxj3uZXYoaGSmEyK2bbjQByiKVHSkDfY2jwHwSyrlLVodnXqDvH1FqcRa0fp4SiZAr9bUUn6en0LbDANVVjhDEn8qLeO
# DATA biiztZJauOsLSFTcXcFhOZKOgrIp73XHvCEJmzvw0dSEV3WrlbhBs4sZ/WPITt7i+SM0y2cicrNsIcQnb+k43De2dorAUfnKNVOm
# DATA bvQc8pfGjXiPrI18d5HFcWhFuDS+e5Wvu3Sh0niDtk3/a2mJZ1qJD0g694p/lF7AT2RubeGWEkcw2VnlntjunlUDbgWTsMiG9Ne1
# DATA FjhhiZdNzAerzFXsklvYc1qL7GGe7ZX5W1kbNXi8Cjis8DnSoDMs5UaKXdUtLrQAK1tSMUp+bjBLoR8I6dJQ0KRj8tL2V7xyiJlr
# DATA Mhr3SeuHmAwN1GgRUFGNfioMs0bPzmuDHgMgfga1Sl2282vc5XOSDzpny46/5jL6azYQtzNlr5yGC11nu2Mm0gntPTzP2Qa9EpVv
# DATA Zbmvj8Tr+7H78metPzaJFlFHlDZS4vfwg0xyY0mQPg6cg2IKtTKvIFMbSf+qH+i9hFEzINDfJGeCMf5J+h8uYWWBbHCYZTZvWmgV
# DATA YLRi1TySZXnZH583MNpwKcyl65B0Kl5Pbq6+f8sespaZjlKNs/FkqLE1Ho0KwdcoUM8BDSXLR9X4Gm6/bEIbYgv4EwZU7ZaHMaDc
# DATA 5ZDETyriQ2vfaVKI6A8l2D4LYvhNuA6s+nkSMgCo3sSX3rx5QwJLE1FlJ1cn3eVuB6qA4Xq1LUPxqw7lRlMp0ObnnUm/Q6tRmxvc
# DATA CttEuirzcp64/aniWUdpdypUhzKviOWdczJWjgRWKuw+Ja5sm72Ep0jdZGW7q5f+JdghHymsSyqx+EibspdrdTLZqfzIfpNmwiKb
# DATA 4ybrKsf4d/VxcnrYannL4WSysZt1D6E/CY6Zox/13aLzZXNn6ohTURjeWjQwmB2Y4j5XQkcolFwrehphsOiOdNKZIB9FH3GmH8Tt
# DATA iS/oPdbEneUriIpjmOQuh+of5hpHNb3A9eIIxAVsknljlQmP+wPbUIWcDvsB+UIG53tvcDnmhYRPZDkG0axKT/B9ZiU0xM+igqsv
# DATA oiDQUeILJ2Um0uN8MHZMyI4TirFlqN5L+bIrZY3fu7arKPzYk+HXgD+GxAALB7vsajWCF3SGDAs8uGgFF8D4cmrLYgdHlqpkmhe8
# DATA B3NnF1jjaJuWf5EjjZYKeUtL/9qDbbOF1MGoq4P1BT7tqDucDtikDi/b4gSq2sdnaegspYvqFB+hO6guIz6h93Y21veUC+jO/U93
# DATA 5rmHogHjljJguGEInjunaf/37cvpOtZe1KkTpwyBedXM2R6AtE6NI1pB2+OVn+N8tTc+M8XP0HUrjkOA0AZoHXSmLa5ea3NAhAp+
# DATA KFzfHfU0apS9RORkOaKLxPeog2PFMxdNaqmPIVaayHhXlLqSimI9royZvYYf2nIXXDV0QApPGVB8Dn+qxSxfLU41Zu50rdXL+D8p
# DATA 79sqx6dLW9SWKiwPtp7N0ntqw95S8Mq/vl7EOe0CynAxaG6NbFe/UAEeihm3TbDEsz4Q29C/0cHBaderL+946/fXOAsnrew8+d5T
# DATA txPR5OwHQxuFCn89BNyp3LeDLOphQB/XTZaFxU23/mbt+a4NNo667wdSrRsxDtkx/jRv81RvoIo9UjWRlXvhDSexfCLLJzPSizLW
# DATA 7+/Kkvl2AxoLEzATUuqFAbcuR56lJ6ReKourHNZShlLtTgdEmfuFQiBbBoGOlIvzQVYt4cxCvUvTyxxUW++F7sgN1G0+y8+Kms0h
# DATA YxyjNKwzMswOND9chnsVZitxGzchStCD2jxdXd3rUDTJiElCMDkhNdpSJHeIIImXJG6wU+I0CCJY3ehr9KuxsbW9sbVXT/SvvY2H
# DATA j/Y+1w82Ptvc3avKxlFOKvkAeDZRXkAg9xyjrN1aGJ9M442rbDQuBRXkPQR7U3G9NguvaxwK1tEzAzAn38YmrcB9+D0gLkGTKNoH
# DATA gAx04XBQaiqNDlw8wGUg+dl7ZYvRc1BqWBjm5fPTEFKtnDrRZEf0EidqZ9/n/dGsaEdiD6L3KhuigPS48VJ6ckiHKEEZzj4g1AO7
# DATA 8TLblGXlki+VLw7V7bxyx6S8nGLtGHcnTFhiuZ7Tnlzso0Q5J/E3TrdQKRbIlZ43Fp+ulgsM6wzhDYElkaCSNSS4ldeTaFAOUsSD
# DATA wGJB1bgR/uWQdgtsVwsFY0RBWi85Gpkzn3u4UnbkmoGMCvunPDc5uYUxRwbYMn6MvrOBfP2EX1scUsepwo+Fj8w9bYx2G+eh3XaP
# DATA VCDNvRTDa1MbBI3zRDOxUe3cs9N0ewWvze5tWtv23BV03KPTsvc3I3qFp8Kz9Xt7QVmP3UIHwQkLi5TMo7NhiVz1ZidjsQhm/uyz
# DATA ulIrJi8jR4Ql86E6gJcVpxhE2HYfj8ANBOKHtx8t0SPQW7hXem0hIHjSBsXBxUCx5DhUZl5bWFKrtkJbYBF2F31p3p40tWEEItbe
# DATA sKXow77qHoa/T1SufICVgvS8BY9Q4UV3XMmnNqKXk+CJcjldKssTvfcyBjGOspPmiEQ6HjTtOxk/SIoEqKF0OanQlt4yUyrSCaGX
# DATA 9LL4TvN3yOPSuuWcr3+Qgo2if/pTqxGNNnZQ0e1labSyCFHJ5TH7m4XZn1YrP4Z7qf8pZmiKF+4PSaEffFDVQKCcKhuoEyencjZx
# DATA 2VjiJkqxpKC8W3oJQpUESR+cPpdEkLJIMwc1CyXYZnmWoXRHRCIPHT/SL3vv2Nko+Spgx51yynAjULkiSQBYI9EkRqwKh+T3xdu4
# DATA NoiDE6rp9URnH+boxwUaw7uee4TkZLmBIuEaUiF2V3b74Lio83eVSsF56qL5KqO3ojaKKG3U9m44AnmJHB4GBWRv6P/mzp3Af+2v
# DATA HnjJvRyHeZKNqCViPKu6QqPxjm8Z1Y78jCmgqnesRysNhEzlvSwOEuwbuRAv/6j/AqNgoMfLvKgW6svzUb9XkCFmhYyzE+DVRdLp
# DATA TkaFQYifFI3S2/Q3cMNVzV74/n3pvuF8WKY9xzq4qHnPMed5EC5YURlOt234EgSuuMkrspOY3ce9R/cZQwElSo2mUIttYGGASkFz
# DATA pIobKwkG9prbmD50pD4yTCg4Dxq4tJQJkE/BnOMRJ4EXUnr4BFKnhbaoVSVugFYN+COx9AMUb+PQIVEQVpKx5iKUVbl5Xjp5ll1Z
# DATA teHSmiUsaENClwPzelds1/u4Ho9rqoDHi5Y3HqJvdseMbjmSYr2NZgHRl9J55W+yIOF+e5u4Mp82H0x/FSoHMR9Ir2xuykNEFlB1
# DATA l5x/vrq87YPvXedZhvY85Sv2CYl/ZTchb5HtnDYBzdZVLJAvVVKk/kvI/0iOTrhzvqbcn3Pzf66tXr+1+q6X/3P1+ns3/5D/85v4
# DATA n5+UU/0uphfLz9nFG3oRzdYp6cv1z+nJ4IJ5O+vJo9kkf4TgHiVpPPMuMOgimrrzTD/GpMlwuO+t760/2P6o/Wh972PFvI0O2Vg1
# DATA U3022sDMO4PRU3bDQ28rVYdKNnldMk3aCScfrm9tfrixu2cyUqKvJ71CK+SDdX56ix9RWJzKUXnrZpjPEjM9WLWT5XJz6yP9Dbx3
# DATA X6gPb92MdE6Xur/xiKbh20u7e9Cj9tb6Q/KFbOhcLUzCl/7N9uOdrfUHkQLLVv4wKUxicqQq9uzb2bi3sfloTxcwNR12us9mY6lk
# DATA +8H99u7e4w8QcCe9c6U3ok1GG+juHfxvMugMn7au5sOrd+8gujgBlBT5tHWV8P/gKcVJ3ZUwgDsr/PPOWD1Bcdo4id5ZGd+9s0LV
# DATA o5P/5v2Nrb3NDzc3djiCpDs6GfeRRxFukwJtIsymm++dP/kebI2PNz6LlD0iwO9bN7nM3vYnG1ulpW5c51Ibn+1tbO1ubm/tkumi
# DATA gb2ioI9uUdC/3+d/iueUO70xfTGVxyRqpY0XUv40P4Sj2j8C9p2ew+7vDjpwp9yFyeYrmLmNaXVooaKM2iFGnI8PNxcbrhoXTtRd
# DATA ujfp/cePHmzew42IWcPbn2x87qj+4yhwLgKc9B1nguEmm1FzlaWBYHC4w7Np4EkhKHxRbEkvAmoBsLm2hTancqvbsFbxfOn1ZCfv
# DATA zihioDR/ejCPm1vfXX+weZ9mEW5LRFnpGzU9ROI8qEQPycBkC82cxA4IQCCAivBr7dukAEifPKHIIXpR0bHHW7vrH26013d3N/aI
# DATA BKeZA9xsE3o7PRYK9HH8ZrwGMqDmFQXlqGAXNKIzYi+866MgIQ5DDJVtffl7CphN/9lu0EF//10CZ+tMplHMJnyBk/CSozYajfSc
# DATA g8UmUwtFq5FGP/a6UftOE1jtD8eT4Q87sxc/HM4GPwR6sb8G3frhYDylPzIo9KTRuJZ9R3pF2f42QyH/SHrh4lxnOpKtmB0d9V/A
# DATA 9j3NMRuG3JENEcousaIRQMx2b0Sy84X3nbOssvfuJtffvbHAEbi//XB9cyuWbEgTM6qxMcG8uGNaH1gtPuz93rADP9XZ7xTdfh9+
# DATA y0SV4dNd5ISq7tln1AaAk9y3PFwFH1IBJghbwmZNt9bO1RvaJcDqbC1+efQVTjaWNaRb5XNopFmWXXTiozQalX8B6K7jxvQW0NzV
# DATA JsebnK6pATvteDRZYF8zXoHZ1v+jo7vjdDwFYWkKZBNfoLlwyuIvPusfwlQWpCtABe6Lm6urc1g2TdDu5w8fbG594jpZxsHXq4HS
# DATA 5zRmL8r61j0Qr7d33EZro4J9EfHiToCArMsvbzLqeFYJK18FF7/IbH26s0muRiVDMPPWsubNcsEsKHDvzWeTOrO1vdeGDzfuQT8+
# DATA v3BHyMh+edz6hXsI9T1+sL5D151S6Pk2WzKYopBXPrUdyxBh0x6j7AwOtz7aEsh4zT7iB1mQ6dac5biisX3SeZYbwH+Tn4CA0959
# DATA 1+m2+bP8WBFFM60GZI0apbFaTZkBx+bQ7SGPGztROqVkV2nzpBhsc/7tubtNSl1iaGItS5Q77ND3BY65WW068ZI1lrsKb9pHvRa3
# DATA GOiGzUAifsllaQakkUiuAX18QvNTRT8q1cVopuJcsHbclTsplU5LlYFXZlfYJ0A2gJ+4ofzgWB42nAm55c2OYjQj9Jsz08LsJXj9
# DATA webWOpAgfBmz17WthA/UXGalXgDZLe+cROCFdbwel1gwAYNC+LWIl3nkBuOZ5/NSK/h0jfQ7DzYfbu6FyRSkt2XpFDpH03wyd3Sx
# DATA pAvkeG363B+O6t4Q7N8nGHfRHjICcY1a1V/pX/yR/qm/qRCuaPz3Pl7f+mjjfpjHoSSg1CExTW8T63TNjslaCQNXtDDQdKMVXQuq
# DATA ZeaLb+jq475UTT+YOKvNG95HYrc0TC1IYuz+WtODI1WpGUwbeAGkyjXdiQWpVlKFKBWklmKia2UwrFK0XFKSKssgcBFhipfYdO7C
# DATA sakBzYmkJn8r7K8iuY3VbjY/rKaEPl/Mnjh3e4RWQ/sIu/NtvYmwUz5nAd+McnFZE9SyKZ18LabeG3fOsAxyK0b/slT+TlBqoMuv
# DATA zg60yL2eKZvU+XBzd3dz66Pwdu90VzC4WqrfvqrRgIE8mTC8uwvMopNXq2ZR64e/AxZHDdkIDCrPs+hZpICL+M45HukFoa/IU+R/
# DATA c7ic0gQ4c3If/rUh2KH4pDOgTLTYxr6FBK2B4gXaB+E9yGKLBir21azJ93Iu0/x5Z5BmFfispprG4ah3Vqeq7o3oNSO2UniUV6zh
# DATA ZpABbvsWho78TcYio2hj9/22vXSc40kNP2QsWP7sLfRl0kEHFKxY675sRXdcXb17Npx2XkS11MCHYRovrrCO9DGiGSPFWOc0E/AD
# DATA 5wgvejZtwUuELjYaYMUlqknW7FNCGDoV+VSEqytopSm6x/lJRzlgF6z8pd2EhfbV+wM/4M596x2shWZKiVCj00LMFfvSh4OSkWBR
# DATA C6XYUe7jO9LtO7bKS3YpYjCC+uluDc24CDFhH73Jhicy1/0eBXChQY8d5bWPPkH/YVQszX/AtcI29rGyA1fhbIx/tpJVlaVi+pfR
# DATA kMbaU+par000YnnJYeRpg9XQGv5ZPcfNftJ50T+ZnZTlc7CTN3h5G2TCpSZttlMVoh6zpqdzDWQbhFJ0Z/XGrdXsIMsuQWzsYGIB
# DATA FqTZ42WqQtOWaHO9CfD1DbVPOfZZbVRjQb9ID+kDJ9h50CP4ONxubgw0yytWCBCD50SDgNi+5mIIqhHCw0YX5C9sCoPzhqpRGZ81
# DATA fGnMbJT0yYvVVVJwq37ILpGfPvHO5sDDXHyCFFDgy5es3z8/d7qjBHsapWXzIgN2tqhMz1W3gfDc2/h4+8H9jZ02In1ufLbn9YRn
# DATA DkM8at68ukrhlFItcC+UeYu3Ik7qzdWb8VdR6vEy7RyOZlNtk6dfK1YD540+5YnJySVCtulCms6djX/7GC6X90FS/Whj14iPDhhM
# DATA IbvTwwhAz7ghehiiSozkZR3Tqbev+0TdR4ae2ZW2rVJysjXB1Ik36Ua60GhQ3IZ1e/BgE42IoSFfU9ADJgilhiJP1lfpFl8CCWtq
# DATA qqaIGvsEVvCH7NzmQt5tggU9OM8HRh1GPonMjMh+GfhC4IQ11REw0rp1ROrktqIAFrmaevKns9FUfG0zTRqCQ2Pis3ML6K+CLgkO
# DATA r01iFZWSxCyyV7Q1dT7ZcF3WxSCo5or58+ykqsLq7y8hx+1sbCFdsMW42N7h5SM/Lj3vMBewRFOlv+bHKP+JfVqW2ZapvG2ioRSk
# DATA JkU4XJkmYr76ZGv70y2mrEqycjtv7bdiX1V/oLeeNp2eDbu2IszSdbUiuq7FdBTfmPo70FyQIgmHFFM4RPXbVUobOx6WRfZAaXMB
# DATA bfanO/ZgnZCTjc/uPfja1dyi+sFQlRJltyh/edh0IfFfHQ1mxbGLYVS1XVwLhKdb9lVReu0CHbQsB9OCnuP2Ibu9ZgUFiN9HPiyA
# DATA G7XJ1aIlOSKQorUR70aSuxU57KgOLHnRqqV1JPDNNFM5iLLgBiv9gA9O+l2ZWrszJbsAT99o0qG05XQCLOdQy/2Rpn0ZMWHRw7SB
# DATA /7kJjOQ4l1RWsh11bXV/RiKq4Aot3uJHeY7KUdZOsSurf2GG33jseexrIRMWxSgm3bZDB+BQFtN2CWkwlK1hvwpogBBfbrPE2CqR
# DATA 9bqc3gnyImpIcCb87Zk2NYJfpUnT6pjMXlwFCicN75E6cazEdvIoOCwySF6Nj8uTV2s7yCTvwh3SAn+fjqakn+NgTEQKlYxu0hDc
# DATA Cq2UbfK+6d6oJhglPiaSKwUa49G4lnkbXpV1w48cluTYaxYgY84Kcv2lB6aU//F3XysHlGTf3KhKFG51BpM7W7/8/C4ysnDo0STi
# DATA i6Ua91KOy8bQGcc9F3RUZNES301CD/NmqcdZXLjb29kITaP+mUKQdxp2ssIjoQWKD4HtVVyKLFbxROTx8KgcZLD+81yxAfW7PR3V
# DATA BOgSw7dg79Wysgmsdj+ixXwTr6wyC1AcScQMjFZUZ9NITQhuXY86K/9eHWX1vUhctAvQXB3/shzHZAH7VYlx0ULC9QIglpl+NStd
# DATA Hi+5CQ11fKfldKW0dK//NC+QUktUTKM47lx/91atvP6vw7EiiiHzBs4Wsf9dwAGjZG3folPGFXd5yAdCPegPR3QEHZ8I+wv4mTXn
# DATA eswu4uJQfg5NnlS355WfMcPVH8/v46GE1NvOJSdw30Vov1t1U1M230FY1odqbC6UXPhNJsgcncZsjD5sNWp4/kdmZpdZZ7zAd6zw
# DATA 0hO09jUv/mKuPCUd/cY9ed7m6AP2Q4B2hvOEw5E9AFcr/qtmZ2qKqglKxaYLOD2IhOyRbH2JU+o2EY+yzO6f1tcQKoyrsNFe7DYE
# DATA puPbHgP48MR1x3Rp++6FMYiZq2gitE7olfSN9QbS3dg73e/aJa2iz/pD1sqKVosUs6TWMjY7fA13m9B2dzk7qnlMjdNDH3uMcAb8
# DATA 5iJD3DcdX8Ra6H8SBP1obSMVlIk4oFlzH0UMQ1xAlLtm7oMhaFuZ80HEZlbaBq2GN96PNz4LB0rlFgoM4YiBPaP6NFpskY/6w8Tp
# DATA cGhkixnYIvZ6qq6y81TiQkZNu+cLOC0iw8nRjXc8GJ0hBllMA2newl1GR886EjClvplQMGxkAy8/X1OZqVxFkq0L5SoCH6cNIj9e
# DATA ZEkYreK5BueY+Y/qoy3Lf1/UuohDTYOAl0f5hNAQxZekBP05znY+eLz7eegz4tzqbdnWRg6qEqojOrrYDNnaiOE0klJTYtFPiufd
# DATA yTR4y48pTBpkFtf1m189gJ3xwQPMU7K2iIYugKJyrhaLZPeAebF+b30QLFY1RPdFFunyKUTa0BfC1K4N8iOMguw/PZ66jLY4KxpI
# DATA iYHWnDg5iIDBzl6kWTzvOANR9Q9FC8wwB4179x88kAQMsyJvE9yBBZlzNBsKsojeUlIFAzjCBulMr8O2olA31Un9VWUidKeBRmfy
# DATA lHqE2jjpW7dNmIz6Fzp/tMfWgzmvZ/D+wG0FsV8w8r7lVBLqR3Hu6X6If7SVrle95TXB1/RXO6JEVS3WnApIMBaVPr7g1Ix1pxq3
# DATA FL1Rxa5zdvXStNYCqd2zxgerxotqDH1UAEN7NZT87ue7GkeeaJr+tf1oa3tv9/GjR+cVa8gHQw5PrUvurqj5Az6qnxgTCuUFYAdJ
# DATA VLAUUzgcOFOO9lq9NztRMRdd3lMLW29imuG4b8YGqlfW9za3t1jXsmulTF74kEXOyNzDVXp65p6g6GjW97Yfbt5rK2My8Nv24631
# DATA 765vPkB3ctsn6Bs5boseueDY8bKzYob+DI6evWGwmPW7XWI40kfRq9I+ZuIULOcsrNQtbe81+WTNhz81Ia1VxzFc1bnHSINHlTJo
# DATA smWRUBk7Zkshi73cfmLzlsycbRTwTqPYk64ot+iGv05tZS73PtEkg7FUCBHPEi9dw6d2YWFCYYEuRCEH2dRgKlO9XElSbq1I8W8t
# DATA lOJ1zqE3qr2WVQn5UvJzFPv9ygsxLKjSxntE3i8Ywv3B+r1PHj8iYNOqkHROqxMI63EVwAhBFtFSB+QOPc/I+cr6NrBER1UDk86p
# DATA umaX3BGc24HB6fHcRqpu/mEKACuJsUnKofMCGOenbg6SlrOBOpPuMdoFmmX6BykAfbWRfio0Em9Bp2A6qFUIdcGg+6Z1CYJiFKgU
# DATA 5FJvOko1hDuuDKekGiLDvdbKIXacrvbti3qojlATQlN2ECTBrUW1A1J6vnpACmbZ4hoCPrGpLcmYnWVOgXNJ5jAGfxvahUsOR7R0
# DATA FsmYoTesRwswasA+3UTuOqch+SSxxSh5ZGLmSV1CvlylatiExR88FZ6JbYhpLji8coJuNblz2C0uUk+mo2c5iJCjQa+eDPNTARGt
# DATA C4uykTvUOsRI25JJIVDSdQ7stpp2xDyLRRjE4V7+HOfU+sZ9udCtlOeY9GGf7+5tPLRkQLU9nCZgs9Qs9DJ0AaIpstwavGh6qYai
# DATA /VdX3ciespW01DjxLa0DVqIlXRqstdaaiDaTNUVHm5X0rB4IXzYxa0YomaLETdoy4ee895vJmxyl88z3HVL8Se0zdpZxeGh6enrK
# DATA IWy4CYFsxXcqFoAXF4tjFobozS/tC/hbjpDIS5JFBsUGe7djIohBT6YN5Kn8FP7GA+dMIZbZfQsz6NWqFkXOdsqHGx/QH+d2DJbe
# DATA TcSblRuvh3x4Lbk+bwb1F7a1XfnrOStnwxCyc2cU2IlloqP+sF8cl9EzRw8qNwjLYzY/xM3vS1+0c+zkQk+DIo5zIJWIUQYrNdUi
# DATA FCVoOqp9dCkq8W3e/TKazEluwK9UR0hNAjVEQoolKyGXq6up8fWPi3WghVnpTq03NEMVjWvVnlRR51nPIpHPfCNyGY0dvSiLXDf7
# DATA L8icWBTRhDHzthJX8304IUPylSvds7ZKUoqH5j/14tIWQKmgXnIc31zsZnLm0jGhWkKw6hZ90pK4ISdvTyZfwGxHnfWEVMLhDK1Y
# DATA XDSLy+7WYA8UAr29C2KSe3iJjknTCwr0cWQ/X8LHVTioJ/oHL0JE5I/OFi7eAgI9FSu9RPAiL3yLkOK61WjclQd4Z6ikjZ6aqnGr
# DATA Oi9y49jbWd/aXb+3Z6KVFMB5zCBuLjUklZbentyrg1TEqs9F+Ia7MZcuIoxGPrXYjhERDWeZy/XyF2MQZSlC0toHQWJtZ9EFzp0v
# DATA nnhuVCVvuC7tRdQj8y4i3dmEdFitN5KhxE70XHEnbNPhe3X5bZY/U4ZJzOqE5bU/CSVHiE9ncA1V3df3SXPeTQqbAW0WM+/0hmam
# DATA pTowV+3P8+qKupx10iI6S1WCSJUuyd4djhhwARWB1NXTc68lG61gLSVOlh540n9KwWDu0XI/XXKN4uG4uJasetNf8LZvztjT3JHj
# DATA 1PLirHPSKpmIqB1E34hkpPZtKN7HS/TTiI1uK/XEPwC+KB0/Jnjf8EYpH3i7unzsZltGrtfUVdNoRMYl+TYijFo99VH3SsXRwFTP
# DATA 7es63Y17gU5aFKgenocKWlSPHhkaM827vd3mTLy1RBUanosMJTIAmwRSBxfjKmKbubf93Y2dzzGk/MMHm/f20qyKbunhzj9e4bDC
# DATA lQwXh22dJSRLn3bdJ8poJB/PpZaVA/4meaMUuKIZjps7uJyLLYQ+G+FN89PuqSgwI0tUHlHRRpjSov7MSoUf21hH8+u3pHog1zXb
# DATA QugvhVz6XsodRJRGin3G9q7R7yTp03yYT2hLwofqnHh6H+2p2NQCm/ZdnCOMnKtbMlySp/3OgKOt1Wl13HDkYXkcmnbJiEd9XSTO
# DATA WescLhLqrDr4lmK9HDWNirG4eHgXmz80gxDIAHS5igVuHfUnFGQyxIRLUsL3l1B2fipansPXWxT/S4OuaANs4LUxbLra+zpwkPFC
# DATA t7i5RUO3YuEjbwiDHQIY32WboBNZcoXdbVXukmzBgQbaPGfBUXqy5jcIjBL9liaLFVXFQsIW65FjaC7rmDN2UuqpX4EyTve2HgLt
# DATA ZW86gli48CJxAFU+hgjKlk+ex3x5XTg/pTPwmaprW1wqmQxRUmZhhVaIrjADfDPDHPWp7hzq2FhGRQOCxM9bgX3MOCLWkLfHDnyG
# DATA I88057JZhmQ3FXwO6wblY3W00gkQzdEJxYdQzLkCB7AuarYJshLVA6PHUeEoVWnadDgaDSKu8KoTRi2mH7EXAHdN37ijAQEadWRh
# DATA fRTCAW3sapA6s2aOw45jcDNnw6hyIi7mchkzpRdVXZvw70B7DbMSU1w7Ieg83SbORWrD375koAtVSRU2YYqeTyplX+Vb5Z5RgW2I
# DATA 8Raxx5Yo59xElix7td8qyyJl7v8qAOp5LuqfRYxVulPqO/+yYk1ylHovQDIYYSOgGPruFQ3nssmF7p0bMOPSBKuQ9fzAJhNWEXl2
# DATA cO7Hetgb6tIbaLFNdCG1Y4QPxK4ZkVHEVajlYvPinWdtXWT/spTFU4RvUTn80mmgLPRt/8B1aasv9pWO9KsQHur+5/qNE/5X2oHK
# DATA rRK75+MzQXFyJuMyU10BGsXI3aN+l92I+z34sH/UzydkyrF+CpqU6n5t/iYx2J0omeITq7pWK+TjmVFkFvlA6fVrC/J7j94w/5dU
# DATA jA0eYk1GyvBmmmW2LJZJX6k3zs1d9SgKrXVheC0bfNLB2FLtWBhbJrb/WY4ShI/rE9j/Ixy20gvAl2F9NyFREoUpQdzPLopKOe1M
# DATA 4M5DAeDY75UkwMsQVsYFNaR+aQdseCP6RPfE93w1EFw3b7oDEAgPg1v3UkZ/zUYBEsBCILycvPtp3pg8HYwOa+m1NMvO64j81xp0
# DATA Tg57HSrW9DPA1VUuFx5CTFfrY6gMc1GMhe48Fe5SToRrU29jE+vaVLJtPDBaYh6bClbQI4NlQJ+OOm7+xjgva10ctmzfDIeUOm4/
# DATA eoZKfH8WUd5FfX8cQ4XW41yJ+IgsGnxua8Mv6ujYdiyY1qMgC6QtXwld7KWWHBnlPkQCU7kJRcWxiOddmXhWtvkc6SsyJiN3qZmy
# DATA xS6FpUhJwMPLGhesa9Vi27RWej+LQrOHX5f7IUSKL3yz+mhja2Nn3TIof62Xq8veP4yd3+oRl8q8yAopasWN2I0qiOkFPShUZRSm
# DATA c6H4inTRqw/6HpXeNDPnUllVLu4hVQXpoz0J2o82tu676LrG3lEiJV9EtROaNiIblsa3oNeE1LTQOM3+jpBCMVizIFRuk4+5KvK8
# DATA eJ4jznh1YWUyRL6tnqE/LbeoBvZG1nChR722ty5RX365OHPj8/10TMSS3YS/SO5re7XUmP3rg9djp7258qaJ11qUhcmmMZbIutcH
# DATA 7b3vHPpqvsbfv6HawFUZeNPoXD28SStxXKY6HS5nhmwrFQh6OmBtpCEEEfa5m38U5MUJuUo9pb8b65OnM5zsR/SmZsFKt9JNZuDJ
# DATA 4WzYAzaeAPnrDBIksopdFEQYR7NpQvOGmi/MwIB9Lho6ETLWjIjm7Y40VkuXl21kNtRcth5pRULZFyxtVpaxkFhgEjowM1rNWvkd
# DATA z97yhN0+F+uPSEDIXro8YSxMTGHjVLeGc3SJz2TbLNxBRZ6XrU2k+DBBsMl39A9+WdCGyaLpxfF1AzsenH8+wKFSgJwt6DPpeOC2
# DATA Qy+d7JvGIQDexNiLX0aJoeq3KMkrLXMybI6nNfMKY/nTGXSmSKzdSUQxOpV1vff1VsBeePs0mCdH5HQnoO7MVr10EuRNVJka2vnn
# DATA z7OZs8Xmy58c+b5jprCXzIZwN8OZxC2DVc8KoKolc+LYTKJzoown9MMYL+wtUDUr40kfjoQFzcxNL4LNnAWsY3WeoSuCHBJ04GVK
# DATA JYSp0N946Q/7A3Ix3nNbiERQTOE6Pwk6tAYkXx9Xnd4GlXEmpYuVIECf1IOluJ3VqQLTBuDFlfCJ2m1SdbXbuBrttvgpYNdAvp3W
# DATA iOfAhP3R7+9/yJ1oHyktZWN89rbbWIX/3bp5k/6F/zn/Xl9bu3HzxnvqGT9fW3vvvXf/KFn9JiZghigV0Pwf/c/5Pz9j3MurrOa6
# DATA 2lyrXyWR5Wpz/+XVfu9q8yoJiFOgM3DkrtavUm4NePzq717/6PVfvvry9Z+/+sWrX73+89c/fv2jVz9NXn2ZvPod/PXb138Gz+DJ
# DATA q6/wr1dfvPotfGwJTljF/wWvf/nqZ1D4RyVf1RP49y+hhd+8/hso8urX+AoahaJQ5a+wNfi/X8HTX7/+CXTjx/Dv38KHXCMU/+3r
# DATA v4aXP3/1ZQOaJ1XY1ebLqyrzC3TizpXeiAAnKFXH3SdPhnfwj2QAklrryZOr+RD+c/fOcd7p3b1zkk87lFepyKf4krRw9J7e4OHH
# DATA x8/7+SkCMMGfShOHj0/7velxqwfSaTdfph91ZXNYLkBozFtrpq7j6XS8jHziOX56j2tZ3sVsa/3p2fKj0aDfPfMaEGFuuZh0kydp
# DATA kQ+OnqS3E55y/+H0bJB7z/onT50n5JTXvJ2MDr8Pyy+vhsD8sPBhp8iXoS/WI4R/WWZxzTwNZ8faBF7/15Pn/WJG0vM0PxyNniWU
# DATA ZAek5afHeLc5BoZ0PBr0CmKp02OQsDvAXpPiBAVwvpRgnuwE9erwHNjbSZJ3CjSETEfIXBvJ7nTWO6NvR5Nef4gAT4JZC4IhiuYn
# DATA CD1JvaatfvcR6sxRTDpCP5Xkh8m/nfXzafJ8NAAR8s4KF7pDnkGTfIDD6Hd5ZNDdI/y90ilgvxQr+LxRPH+K70g2xbInUP0KPHzn
# DATA xcmAWrVrolUqjvN8GqsPl6DRLYoLfkYWRfUZLwWC9QdFvo8l8IKQT+7eWeGC8AedBDwmmKSQtggpk/Bzm1RQ7XBYBlAl9elZf2z3
# DATA 5lvIBrHQLrzA1ZF9cGelw6cNW7W+P8QLijMcY0TEatxVgTqGnecg6/Q7y4POIU/LQ5S/4HH/aUc2H7ZQUt/283yC55jqskoVsH/6
# DATA eaHL7Y47eIATee4Xxy2oy+7gfjwdTZ7R2lDRFeiPTCoOmEXMHn6q5ueOJJQyUzFGqxJ+wZRp7e7ecQeWcIyytQ6dgy0Of4PMN2xA
# DATA 9Wt374yhWJ7gt3A8zpLjznP4Y/QctcSYr/CYDgAmoKTXuBokruJOHTUS+Bau3+R4BxI9nLYpHrGz0QyXDj9WCi91dKHV8d07vf5z
# DATA 028mDYW/Mw5n06l3YNyl+ACEVdXMYQ73Z0T2lYn2akFD5GjYg1Pt1LfIoq1AX3Gf82xHpl0e8KRfv7s9ScZ96NhsDJMEpOVoBpMy
# DATA Gg1wuq/jdN/rDLozMnweDUZ0i8g77EmeELVPepPOKVIc9CDEGYb10psj6Y1yXspePkVcRLiJgAw8w7MFHUcLM0HkEGRSdwSifh+V
# DATA 6TzrF9l/erwruOHu3jmCKwHuxLF7omB32VOB2mO+bWC9JuMV1AcF76q1d7pi0qfhN+tE2f+4czK+jXL/8073DDuU/H+/TC7Uf141
# DATA 1esVJEp4noSXA9M3zf6B2/+B28/j9rwtL8Hk3zKPvxyLn8/h/wdi8G+Zvy/E3i/G3b8R5s470h6+Zuj//ZwgIvjzeSdQ+lGRKw66
# DATA rtgmqwWhReLuin/aQ0a5pmOGOTqSUEsYO2wrUs/IEskUdPsTYr6kCPQmgqaHRBrFggtSyw3yzoSSBpwA04adNagTA4ZB9E/yXnI4
# DATA 6w+mOAKkjwUPGXr6uMBPSNpS/VMjwBYMR+8qeaDwBQIWB0bDwVkj2ZwqGa6L2cmR4+PEAdsijbUxjytRoNNDDkNqSuoiLsoyiQV4
# DATA 1ouCEJOS3Tx/lvwp7BV0C1NGiuN8MCadF3Yy6Rwd4SqhQNI5yqdneoSfj2YTw6NlaCDpFMlkNtSi5iG6VeWTRrIhKY1wSnEcszFK
# DATA Kyhnql2Ie7wgGQYKYLKGEQpJQB4KLNMZnE37XZJuYGz5ZIq+Ak9hCB3041BOdFhX9zjvPiPVKZmISH3qdOa//ej/KGSsqC0m/6Ki
# DATA OxpDPSRPWmvWSO7h+idk3ydsDRjYGY5c6sIvsKvPsYn8BFbqSFVKmls4650+0KJBXic5EPOloKDMczs0PYczMaXFhm+ghJ6RhEIQ
# DATA ZGON794fnQ5ZzMOJZB+2LuwY9I3zusb7lIsUKIRDV+GUI4Xr5rzRj0cFLy16L05IxH+W52NzqDvdLsr+gxEehm6Xnj/FivqIxYgQ
# DATA TzSZwD2wnqKRbI2o3IxWDYrnE1oynEt9orDSMXb4OFdEArbPw/+fvXdtcuQ473y/Sjlkmd0igEEV7t2c4Q5vEtckxeVQYmyIfFEA
# DATA Co3S4MYqoHug8URQkm3thhxHGz4RxxGO2HVsxDnvKVm0x5RIRay/QPdX8Cc5z/95MrOyCpdG93T33FIi2UChKivv+eSTmf8fept4
# DATA LkmgoO3mQjm2oMrN1Vy1Vt0qowdkLCKJJxSYyYoBT15yBfkuxdhsgEohI4J9f33pYDwcZKESSmJ9grUfIooV7w10PrKHAUWSYFyM
# DATA qG9R1ZXeg5Ni/JtUKWXtX3qas9tgs9MMZ0cz+caM/cvY+ldg6ueNJrL3v/ewO31A5svPAMrpci0t05VHeOghWTzT0ajcjWguHE+T
# DATA g3RMQQ8fIdyH4zCh2nBQPcRKyVEC18/BcZjslcuzcBYl+4e96YgekUtkl+0fov868FuzB7f8SrPhyS8Ia/8Q+9mpyz8pnyTh7KBL
# DATA NfB+mdLWfxQ+lGDiCTWQeH4IikB5gU2qZOtF5elgQAk6qARBNH4UHgwRzkO+pw/qCDeSMlX+3v0Jtd2DYPbgkVSSUjyZLeYl2QdW
# DATA whMYax5yFNW79J0V+fuwH6c0DC/pZ371YBQ9OKTR4mhS5q2DB70IcOvDn1LrjAfLsmpf+jLNT8lowbh6UK/PHhzOxDg4oJygPtPz
# DATA Kz7+HkoJHPizB15KU5q+Z+XfSkaj85jM8zlN6dWXVWkmYT9epOpn+VKiGEh5lE8kTs1G9ZCmUimFM5sypfuwkI0HmMCoPKmYJqZz
# DATA J7vy0IomdVOTVHZerVQHFdRP2ELFrvE06t/G4vVnD1cSysm3A5AqpoI4oJLBqNJ/OJ2FPZoNHlQaDZ0aNQekyjEgAyEtkz0YYwRS
# DATA j+YvcqUoXJMqUrioK0zx3sWYmsUyf/UhNW3UmINaoVD5Lqr78rOuy1Q0jyQe1F/v/YSnSDyMU6v8bN+6iKKcfra/Uod5Jn3gV6vf
# DATA zVW6JlW6DbULr9/fvR1nVRc1t9KyKq6ubDWdiEL8S9ZFib+KbkBN81BFlT9LJS6vdiLU7MrpMKEvB9VHueDIVv/soY5c9ZHJECsX
# DATA /HaVwqbKFv8sOmDLiYapRzw/Mu37KIn7h0fUDVVqnLJcM6lW5e4KJ8k8s6kz4GBaCKXY/u1Q6xTqAHwHKv+HW8tIp86vBA0dqmQg
# DATA xSs6olH8oR1wq1o1j1S9Sp0eeTT0S8OgNKyVZqoLL8+nM3p86EvvJ6/D/ApmsgRUAh8a4914thdU6nh1qVlpHJ+UGhV82acevVpX
# DATA MVV5sn84IkuIqgTcroiA/EpdAjM8SuVKtdagRw/H4QOVBr/ZGx6qSHWn1D7HlNAaRzrYLXK+dKelGkUt4IxH1Pz2OVGjuAQNZGf+
# DATA 3fzmmryZXuKpXKcQa8UA809yy3iEDNZJa7Z6w0fx+KiUHh+ZWsPMtUOrvaoKEi7m00cyJy7xfgUZ0VVTAZjOD6pUkUuYMO3hSa/s
# DATA NdGnm4jIIGWHdG5dLQ5c7C6nsX9+EkUTrsl+pVGoyn61YboVk23rau6jCnsvJC9bkpd1yctgNS91rgVVqhBrxyGaS+QTxP0CWw/4
# DATA jzS8QA2t/PcRu0POzYViO930di+UkUt59W/DBP6saHocGEvlsNAsH1XgDXoImQa+cRA/iPqHPyuzD4bSfYhGWfZRyodge1BOI6M3
# DATA dNGmW0A6OWQZgh4iFDz5qEImzVR3jmWhEzZRdvlej/5j9r6h712MJ+mBP0g8+ndT/8YNlMP3KmQ50Gs4rdzFarMmK9J6gxqC3D2I
# DATA jxZJZAzJ7GovZG+oFU6lHSRZ+0SqKm1+rZpKnF8X2oXnfWmjFWXwF7KmUc2qNd+9vk6rh7lDykdh58ZkZyp13yvdX8OOJb/Io84w
# DATA fxdlHUru4Q5lmUQzmhXu1UpUz6lQ9qolKlnqNrIYPar0wqT/0BpZrFGnyUN9sRami2SAw+Ln2BfbzVF5rzc7wOy/3BvGo/5qMvmW
# DATA Ctznpcp4QZPSh7aBwFcoIPxuV56O5OEJtvfb1kBnbZtabz43qJOt0781+rcJ06pQTlw/cwXAPrt8c9lgqJsBBoEUekNJ88FkPpQ8
# DATA 2Qsm+55Oy6aSCFattkcV4zct1nXqBihZ6CTMLZ6yBiQDzcCPoRWjPj4gRPgqrUGu1Ubb5quePfi1qrhO6Ynnu9RRykzV4+juJddK
# DATA GJ/zqALfgrH2guusl3gTL+asmoh6bKmI+XaBFhisbYEclmwqfJjrrMTcs/t5T9W5LXVApYzHj/q6GaXVFmrSHZ0M+VgmeqsDmpRx
# DATA L6pjdEBJmS9NGnkkrMj295yNXWloq1k1v0C6Fe2LXGNp1+3UVQ9xV5kXcNRbMj/mKH64g7lRmKNQz0HzprgXPbSzpDgf081RNw8Z
# DATA dytSKDS9PLKMKBP16g7DhDzrhZhu0Hxwh0qSqxue+RbgG2y61QZhjyn5/tqr7mag5WPpzayBWf2U0uA+OXpY8BtQAwmPit4RMW23
# DATA 1E1TQIFMIpN8nWk3VyeVG5pmNyzYtrolrYytBbug2IWLQaCC9GRSiEcOfGue5de5p5SmkGV00XnTD9NhlM/gnwzjfj+afJZrQH8m
# DATA IMJwMn9Eze2h8YM9YNPdnhthfpC9r35O07ezsr2pYRfcbuFkeQI39COsjUgpD8JxPFoevEkm1pTG5dKnr7wXd/Ue+venk+mnr5TG
# DATA 9IfDzbd5yss+jcPxKLWyKdi9PipfysOCV6rotCrY6/qdXm52y01YTaLOa66H+dGRYxyoiU8WYs0e7tcZnTsYgMUq385iabU+qw40
# DATA ML6qG3JuDZ6p7OafpB4781YXZqIbqkNlFo9G5WR6cr6VrWzqeTQzpa670Xr2Ezpx0/7rqoOew4XH4RVbwSP+SRccdZGjcJaSVaI+
# DATA 2BNouwbywDwfluZ9mZZxXhwgNrlxdKfKON9maz2qUAyih9yTSwd+4N8q+zw2Wj4iy2gQm2G6mM8Wcz7ZUMwsmVPxbv8ylm3WWLM4
# DATA 5hbOp8lDPeyus2WlRuuOzlToR/9pHPXjcM8y0ZrUre0/3Oh0sD0NtSb6XuVVyLcWZZOsjk5cWeQ0Bqa7kk12neH56cb5Z6FR1jBz
# DATA tbMyP580TpcG99U8N7qQMaaN1c3xsV++fgpZw2JDfoa4Y7asGAybp+XBQPsYG5aVoh+8Y8+l7OoZFMxnbcau1ot6jesF52FJW7kb
# DATA 48NuGXG98KjeyQonN6EIxE2nppr54WH31O+cXO5E1sx/uCOnqmTSPeMlzbScRP1FL+qXx1MuFvlKrWPdmhgH/r3S9w5k0wd9CAdo
# DATA N+EkHmcuo2ycP+RFkXjNLzoacspHt0VphiW9GFV0eIh9zKWpzA/L5SsrdVavwFaAmht2aX5638w2ijc9epRbMdS7trBDkP54D8aj
# DATA Ca99Yl/ewa1bJycnlZNaZZoc3Qqq1eottcELG4jemD7AjVWv6jXr9A8v+6LGe7IBkL7zRU86sux7ws/5AT4PaAjiPVO1aq1f72Dj
# DATA 453XWPaEdwu97zc9vzOsBcftHwT1Y786pP+2f+A3f5Z7eBAMaoOaPIwo5ldFUxohoydPZJsm8jSZ5xRMR2p/G9+Ybcaiittd4hfe
# DATA N5ftrlObn8xVe9H5INvRY/YARH1eC1+aDXhWlnSqXr3e8Gqduhc0qqNaNfD8dq1cq7Y8v17LZ0y/2e9G1dVcbdW8Wrv2Y7/VHAWB
# DATA X+40vMCnx6vtY/r7HoJuVIN8UNFg4HMe83ThPqf/O/VGo9qIsotlU/S1lZci1LZ/XA/8cbUc+HW8stzpcGRURDxfasUl3xAEVS+o
# DATA +8d+UBv5vu812j8OOu2fvV+vdbyaT9UnaI/8aqtcb/04aLbzyWv3OlEYrgTZalCudIZ+UB2Xm1X65xgf63S5Vm8PfZ8uNxr0zzF9
# DATA LMS82+xW64N1Ma9vrKlq+yJV1AOcUHyoPMEHqoYf8vz+QDWWQz21PfhOs9Hs1nDBeJ/oEf7foTFoVq8EB9+J/KgRtQ6Vj+3gO41O
# DATA s9VqHIqFcfCd7qDX7uEJdjvTz/1mLegfyvL+waev3IuOppH3o3dpuvBxOCTbs3SXt4+l1BWW0yiJ8azu0na6Hd1TBbstyWTKuvQD
# DATA sSa9IO90boshYG43o5Ga33w/ojYdhyUJurA0d1h0hME4K7Uq9eOTUkscYRyw2im3y/R+q3+LZqr5EIuOctvMUwWz+oD2oefHidxd
# DATA s5xVKSYn34DxpxdjJ9HDCywPZGsB4gEsmEXitKpezLjx4KItbsTIewWqG43ZXGpLK0k7z7hTnr2VOsZmw3VaKo9W2/pP0dQ/fQW7
# DATA 96iTiHtz3kk+4Q2Q3p9DuMy7fcdsgax8voiS5T3eFzBN9tJ9615z890kCZeVQTId761/7u5oRI9az6q9fH8ZLSHyqJ9BC69gOyDF
# DATA lueW3qvep68c2BEcR2Oc8hbA2fvhbI8DNVRyFk6+Hy1L3iAcjVC5972HEA6g/0oAIsjPe8ruSSTAvn6XsnrPitSr0DrbPzT8Yua4
# DATA 0EsXo5H3urcnsagMwxQv26dL6goFJVcOrAgceDj6KZoGLOt/6D3CkefekGKl3nCREPH4IzvVfDhfkq2gtA/146k8rn84VHmRS3+6
# DATA If0liTdqyeQoHiw1IMtkC7bYrEnLAIfEVyMZLvcwed43RRFBCvfP9z595Tvi+f30FQoaokXRCDDYCu5WpzPoRnw7LAQ5nJ5sDFOM
# DATA 0QuHOVmM9+L+fpaaDxbjbpTscZifQl6Qfq3o3Mw92lebSPdEFg6Biy4GvenTV/D1FjXneHKoj7nIGZdXstgvEkT/Rx+9V5Edlz/k
# DATA 4yH0HSpw3hvQ4vsJwvms5D1EwI9QGPJoaDckefrtUcS6G5++EnI2hBXs/oP2TTLCNx1ftCaKMS71RnHvPrUpbD39OB5H08V8b28f
# DATA bRyRSqJjMiqySFE4IMyT/aqyQqKC9Q1dCphN4OV2Pk0n2NC8N5gg4SgbPMCCemMIhrx9TJF+T2m2UBjpojuOqSBLXnTMxXaHHuOP
# DATA FajP0N+3ZGPWnipqDoim4zQV+jE4IfF8ubdP4U9wwyMV1T9H9H4iBy7C4+gzimSFHnw77A331OZPftGIjOY0FFE77l0oQviK+Pzk
# DATA M/XGP5MeME757x7fQG/Uz/3kM11KlP/YHQ8F0H0JX64vWTOT76/QqDJa9KNURSPrEOlXep/ZJDe/q0X0UcLW1jdE7R432r0ldEHN
# DATA M/nKj3e+ThXzniSHOhj5jPNGjw51VPeyx9eUDdcXvE8n5yqySn/eITsoAXIXGdU0td07RixAKb7trb39wPtJpcKf+6V1d5iCIgs4
# DATA RTI5Hty9WomRSOeyCL1b9ozJVrMPfTHr683kuQ38Kt/fUNve1+9xP5RnJCze0p6q7ew4E0oGxXFU4Rb+SP7NV2+z4JWv49MHWQXn
# DATA W1JdbPSTyRTz8OYilIepDE0oKEQEsmIDfPrKup18drT4d4kYf5QIcDFI8Fl9kN91Tyzf1lVRPnlj11FlgmRqvJb9si3aByoun0IK
# DATA dEy2h9Q2E4VNNWdDfuoIqNqjv5J9NzmiySBMH4/NeM+8ly4WapluLRvq1aE5ULG+ZqHaZPVG1R2dPzBXzQjN31RPLjfQqE9zKzbG
# DATA +Bb9vdjdS9N8VzRRTfZzJrMSMof8uuSi91d/RbFGhaD+a7xHf6bvTU+i5E3KvD2TxdQQUhZx06/MPU1WEhLO9RonJui+6qFnNQhk
# DATA ar7S0QW7arB4I0SA6LrdaeZjk9VETsu+9xd/4e3pqN2+rWOCSHFApgqYfLt9WyUF9Re3yLIevfnPOArS3PjjvqTl1VeloJSxg5VD
# DATA nf38JTN38G1f7siClfxA71jNRiSleCRliBtMIPLbvrqnMHxIWFxLOYZRygMHlbwu0TWNkdsR2qJVKZAcU45bG3DuIXoR4qiqKWWy
# DATA DmQ/X+Nwo7I49vZv32Gb8dNX3jGHwtBMXt2D2ffpK9L0KP3fk+88B+TmPp++g211e8H+q0jw//ld5VP63+QtPUueTufsavXCuefT
# DATA jOVVCYAPm1EA9ND695DxdCt/a/Yun9/17/9gPagjtMNzvbE0bpkBZgcy3cFsdzD7vIPZ7kD2C30g28ttN1bnoJ/pg9rGc8Y/504A
# DATA jqzj2/dmrLqHkS3uA2uiT29nt/O2Yj4n92yd535eTjWeJ9xiO0o5/uJxvvMa9bTFZqgXyRANs1LRlvUuawVPLoQj/pY/qF5cvJIm
# DATA 3Zsic+VNy0lPR0P5se/8cGXti81UsgcKB/+tZ/gLp4MzYHaHi/aAyh16MFResIeS+RKbis3zM9ENSIchn4jVNcpTGy5oWsjHkRdd
# DATA Gtc8eHU9zEEozM85HrxLKZ4mFe+Hs2jC53wHfHafHlKH+bmyehTWELWO6qQn2xAY+IS76c1gNVBAE6UbsKPyjlfwcWsdAT5PzNEm
# DATA a4GM7COcSzMyPH+JY86ocDjdzWQI78OFcfd6E1xm9SN5R0w/LWYwG9KKB1uKf0zZpJoO4OShFtOHpaaaDZnLU5YAGCwSsiIWq2oI
# DATA L+ZhWxOCs96c9Xae9ZavYU5fx+nrXNRs22ggXpfuzj1sYbPkIPAa+DYhnGcUeJ6extu24RK7+zxbri5nyfH6B9sfWBRRW3L0NS5s
# DATA dEJix7JPQGey8gLujfdfE5+oboATXo9CIUlo5jnTXWVX2CvG2z8qDd5EpLWwKfm8IQoXxyHvN2qozSTRjHcfVaRnv8VxLERVvBCm
# DATA OuDbDhHVT5l4mgsmmrVK8wqjKZ4R+ll7afjCa+JoVZHS95hImYdem3KHn0UuwJvv+AdB9bVbU2UVFu9pqHsaW+7xq+om+pDddUui
# DATA lSVF2eo6N9UqGD2YNYO5LXlEZgM/wYZEMqb38p5glU61GorRS1fN7JL0PPExv2hG4/RccuCWBIH5k8otWae1Q8ku6R1q5sody+AM
# DATA MSGzOgBbmoqNRmn2C0oVhF+MQfk+DYbUP4vRqL3WVvvHGBtNuOWzoWgG2jgRO7Li3e33PT4Tq8yCVA+fmQ3pvYc1FKXqiYmAGWkX
# DATA kF8XRy8bpWKIU4+DN2IXBr1tthiN+McFlmFpUI8Tbfz/KI1EeUdEbET3J+7GlMUiVa9FpHSdx4JtylEgswSGBZvS6Ikwr4lTTAsp
# DATA SRPp/LTKFdvrIwjoW70cxsBuxHqZnGncwUuRcGm8+FazPQA6w9kZzucZzgUDyVnOznLebg4/A4qVH9PbuHGkopkX9lVryMzmgmYj
# DATA Bhej88aKiPejORXo5Eik7fLSi8IWmw4wbk2VBGSmlCh6iEUjueCfxXZFKQW1ZfG1YY3157SQs27sFOOauMyMSCUsGOxTgt5iKNFl
# DATA MezpYIDtX5Dp474g9YbTE/rZoxKS4ZLzuuIp4wKSlhS7Y4y76GemA+4YOM8t+UrxWXFy8oPePGRv5t0Ew9XIjHQmRXbS3mOnXNgj
# DATA GwdCmifUY2Upw8hb5imDbIhmZGo4Snm7GCwdJPGIbLFU92p9Krwh9WZcSpxMOeVDIUxYVBxuRDKdjmTuJEaM9pdNx2Q1zpW6YAir
# DATA 4L6nlUK2pPOtcMk98faEogzFVYky1mm8p/yPgyiiZPXjAUv70ewOhhoEDrGHEfsQqFrNZQsGc5TpFzRF/MImoPcx43w85hQiQLas
# DATA mE0LxyBVRZ0QY9F1F0up1Ms56jM2iW5J5EdRuiaBYlbkqvCqoKqp6mSlst/yBKrwqGQjNEEedZJonRGLIi1pOxKkuLAf4+ydDHRi
# DATA pyoxSaq9H0H/pU+ZSHYh235IPuy8BRkT/MR98bhqlzLDzlC7x/JOsSf1VFpLnQ7iZMyLI+vmtpyojylvZD4O1u8Mx0jJTDJq69SC
# DATA jPWcLX6n4r+W+yk/uDqSKaCm52EqtjD3Tt77WtyTeleGPbAprZDfxodMjec+m8eYGpDhSyUdLuYxuo0wYZ2usVKeZPVT6VDAlxK3
# DATA MVkIuK6mFBtT+5eT6YnUT7QSaiLoIyHYqhP81pTDn2NfJXJb2iIlaAZXAneNPLaJXWL5FdD4qZSxpSEeGUhXwtOFhIqbso9sJMow
# DATA SSEVOQ5IY0dGuKIgm+uGeYowWRbVZM18wpaVtex8sZlfQGv/0aOSYejMjwD5TZY2Qef/O/vl6e9Pvz39l9OvFCPnq9Nv6P9fnv3G
# DATA O/1nMG3ohy/o39+sonP+F/3wmG56jPsZfvPN2a9Pv/Loy28NROdrClQu81eAdn5x9uuSd/bX9Bw9g9tAz/mW3vQHxvj8Lf0gTJ0/
# DATA nD4++5WOzJ/olt8LqAewHcfSeQ5mM+iUcXyJOpwu/ZnnRLOPoimFk8Q9bYJVvLcfzEYyPo+4R4ykb0iH8Yx6i5HljdCdI1YRZ1Hm
# DATA M8jmQtPRSI1P9FIt87sVqoPlRBWeaikOrZOf3+ge5KbBOutK5vrwOlnVMbfCpMsuFx8Yid60ufs9+c4j+hUTdnhcU8P6VG1uxWDq
# DATA ADs7FtvVI3aw9h6x9YnCKWUuRjZ+kXtwyKRRlDNMhzSecD6y3H46x0y1sFtZozkRhDmUEs9X+DrnV7/NDs01LetpYXbOT4bj7DhL
# DATA 4DosAQ3cuaQB8JI4N29s8L+WsX+nof+iI//NDPxSPVfzIWPwPHut6zpgPFYOMIon/+o16V0FedDrxjO1kqgKj/IswUsV+CaSrElV
# DATA 3pQ8JYHtJcPlfDjmUOSACWfQrggeVWTZQiR1xCPGyyywUguV9Dlye678s3JMbhAeTzEqKNaMjjFeIHATHk7pQW0xqHN1h5m9IMQi
# DATA +H5gRpyEk7ntFutNZ46x4xg7jrFznYydXUeVnaY5u1rJN2zyX8bivwqD39F2HG3H0XYcbcfRdhxtx9F2HG3H0XYcbcfRdhxtx9F2
# DATA HG3H0XYcbcfRdhxtx9F2HG3H0XYcbcfRdhxtx9F2HG3H0XYcbedZou0EjfCytJ3WoDHoPUe0ndW1552YO5y7KvewK9PjdzWbOYW0
# DATA Rr2Q6/VmO8/NiaL2QIGNcLiRotfjQGtNlgHpcaiBBMNSGX69mYf41CjD16CRWnWvHlQ90G38Rmfkt6te0CxQe5p+o9HurpJy6jWv
# DATA 7nd+7Hfqw3r7OAgaY7/le9Uf+9XasN46rvn5KPSCfr3bXZOIRruaJcIPOiYRtXwAQSfoN1aJPZSxXr0VDFUuWvQc88AKPad5CXoO
# DATA 11iLnkOVP0fPadTb4WXoOY1+NPAzek4zaPqtvqHn9NrdQb+T0XOazYbfvn56jqrjZa7GZlyoCUFHD7e5m9Y5qmo8jpQ6xyelNltS
# DATA uTWmRm94uDNpp/g25eC2XVtiYqi7cLTganA7doiruB010WwbYxVlfMg7OYZhf3pyUPXg3ah6uiRzgB5u16uv0G53Y5q3ZP0kl+uF
# DATA m3JrZTKcF2A4hxv2A6yOVoqStM5TK+u2W0JWXY0a2nRDyWpG3cTvfFeq6jM2U3xypX2OjZjLPLswVWL05AVWiKPsOMqOo+w4yo6j
# DATA 7DjKjqPsOMqOo+w4yo6j7DjKzstF2YkHYr9h3QM1/qH9TerObTViqoFLfitxXdw/fGRheh5KviEzbnMwOHVkgnmVngB+59NXXl19
# DATA h6rUh3pAUS9ZvTG7RR3QoLvYzj1UkKAPcIxLWj6b8qMln87Rby1GqeL9V3UG3jqUxgfPUNZUoUwUyvoG+uH1bSP+FWWFsZlNUnlx
# DATA qjJ/MM/STL3jp6+8Z528M8mg7lKlQCa6hXM+7gi6O4K+8xH0/IEwdxbdnUVfPTW4UW/zWTijXqjjudZii9Ow548FaFGZ00wtRQnf
# DATA xv0oTHPoFj4RDWVLkIt4pEmpO5NzwlpJhbfSFU7L7noGnZPA+owYy1mcT0mC0qvgQp2JHl+XZRcRvzWHQdUuq1X9emW7ogryJ6UG
# DATA r4TD9Y+Znrm5wtttIf8ZcTgmenFqZfVmlXdjELM0unzOa7xbd5ju035qRaEdFiUOd6JDk/tY3HWToLvqUjms76vPm++W4/Wscsef
# DATA Nt/Jfa6Sme1Fm++TfpvTz5+2iMrLQVMt5y52qK3mjiFmi5Z7ribAf27Luma/wFvPXZ2eB8gnnefFPCuIbbJb3/QCYlVzzUsWnBv/
# DATA 8Q//w6SjGHEr/2csUYo+ZxTOMv1VtZTIe9KSBSQSYKNNWYphAiV41qKGWmlMtZChTOFsRnWS9XWpY0bro0nsZC7H/6HHOof+kdah
# DATA Za1qXvzQIrMnVLnVYXHl87JbZnbyWTeN7GC1cZzhskqKyRl99JIusC+Yawrda4EAiqqtFyqirKJetID+5n9vLiBd6aV43kUxUEVO
# DATA dQF9fDKlNppQx+bpU36pMkGoT1pM4ImkIWlW8d6lUR5Gznh6LIIUlAYWHICwwVHE3SoKSPYPq3KKtLqFKq0nLxWTghsrF9MtXLRY
# DATA /u5/bS4W1cVIqYgcaG+a0GTEtJyJmgjLZZ7mdFnTlXWV5ZM3C9Gw+mI6iILvgPrw6YkqorwdydLsbBbnxkHrcjyHEf3kpWSn6MYK
# DATA KuuXL9zD/WZzSek+XorqkzAZe7y7K+viTnBN4Dj9Y2hhU8kcUcHw+gX6ukiG+0lfpDQiVo+FznQ0AQRHSkDNBroRkzviuWhyYHes
# DATA /TNTJ568fLJk3FjpPMkI9P/88+4j0JsYZKNEhgRLB3zMdjXFK7mvLG1uUuGI1ctDb7yg8WcUJtgnN4N8MjLa+7EYj2qAIRMJDANp
# DATA NijxJy+JXHSfh6by97s2lXvTwdzrotqHKJ2sW8MY36UsGkPLBpoxPRp5MDlgReiw/9MQ+3NUjU9RWAnb4/E4HuG8AXIKKhVkqX++
# DATA iEWtBiqILKwiBagVoa+gqeSScakCyhuB4tG0jUBzRbL7zgdT7XvUmkI8+1A+wWkiVEYM0FPuxHXBKuGfJ2EHvRziLg7O7Vxpl3Cl
# DATA Oc/ZS+I5uyiv+5lQd8ztv9yO7ZY5Nw2kc2zVJIvyiJ1aG8ndz6gK5HMkmnaeNrS97/E6KN6rreTKWd5rZUQ3Eb1XU65uM+rY4nzB
# DATA JKji+UYSm51JJfEdiRrkydQ4LjInk6L2KYfwGFBuI/OXFXTJW6SCL4UsIAWDnRGShLSohb2m1ih9bq6TmZ7mpbTAP4Cna3IEaKAA
# DATA xkW3x0iBW8qCGnyjNLMOjJwozOpMVNRWEvXYZ0IW61xKC/MeWN8eNuJCb/M4Vx9kM5tkFm9XhSbqJGvwol2ocws5XHmZjEc7CGc+
# DATA OvNxZ/PRrmtuHdatwz6h1bjRSL2eddj3hftpK0VnxMOnQ6q4CUo47/1B9eJjg7llTvVThtdWt66sF2YLSdny2Ka1RXt5w16t2XR/
# DATA wdFeWErY9FTO/ZvzaW96ouimLLpZNz1X9J4VvYIbV05zpcCbrBBTVKd+3Of6IAtNr7+m5StVsah7wS+XPafCElfnTDXpvLgIjkPm
# DATA mr9nW1Se5t5Tp27bVOIy06/egSLOmwrGy1wDen4R4lhomjMJdYaePlWW6nRkvyWa6fFEZpxsgkd6JmUgktR+zGrVgk0FCo2ewXNv
# DATA 6Y4EfYs9PHtKIIQnAMZkV099Aktc+h5Zd+yLa5n3lVNMINyNBRr1xK3pasFl88b1TuOsrmV7C8Hx1H0UlXShhM9ngL84VrIFB2Qp
# DATA pOk4xwb8Hwri9+3pN/TvH08fA8P32MM3xvJ9C9bfN6dfAcq3Sgf836d/YuLf79Tdj0+/9hgU+NvTP5z9X6e/P/3y7Bf07B9UoF8r
# DATA hODXZ7/ENfrt27MvPPoCIqGAAEEmRBzkOQALmRv4JwcDfB6s/lzfPYhOyHbgSfQshHStggCgVx8PIB/RhWSXxoBQx4dV2bsKqzvt
# DATA MvNAdc9d3WnpPnsx49egCXF4ZGT0xH8SzRezrQjAu5C68PqLFJtdqD07AGDO3te9xE3z/1aL5frof2xhMWEluzVX34o881vRMprF
# DATA EVkb+v631QUPKkNAaE+TK8YAsnoYI6EXcx7/1RktamKOBLhrEV49CpD6GiyCU5ufxAN0OgyDZ4gztssl0wfQ0In47LKY8jBYUQup
# DATA c+vNsYVhwdL/8mOqNp/ovSe6oolLlSxxZtxgGhcfTVawgLtXy822zkrDe1pwwN0T4yCBzkK4OgtBowEvZRi8HE7AGzMKrsEm2Mkk
# DATA uLBFcLMGgVTRYnYYM+CZaVXXgQS0Uq2WvzZEUcPF2H1xf+kdJWF/ESroX5qtPkDGML/GxqjB/KLEUjZ9Ymn+mF1PWGtjWcR0FvUw
# DATA 8htTbCc4oBnXWZmbEpzKPjrKwAHwZVwBy9NBGZWT+1mqQxUPKrY4PhuK5QAfHRPwVBwUWw3JnyV0KeW1VFXaynyTRUKOLN9osq/i
# DATA fRABICcXZNPevQXMkGS6OBp6iwkV01zOsPOLU4cRdBhBhxG8RozgzsPQTpOkixrUNzpHuMwU4SpnCI4q6KiCjiroqIKOKuiogo4q
# DATA 6KiCjiroqIKOKuiogo4q6KiCjiroqIKOKuiogo4q6KiCjiroqIKOKuiogo4q6KiCjiroqILPDFUwakX9gX9JqqDfDqJ6+BxRBYsr
# DATA 0DsxBfPwvE7dgue1qgae18rna78X1fuDNfS9ZmDT9+oZfa/Z2Zi3WcGM/WrbC/yW5/t1r93yOo2y3wg8v+5TedHVoOW12wUsX6vZ
# DATA aXfb67B8uSjzPszV+NILLeSh3zLxbeQBk9Wo2WuteT4Iguz5WjVDJrZ3e74mr1T51Qiy/Nrt+XrDin/Nyu8d399oW8jHeq110ff7
# DATA Tbu8/Sz+tR3jb9cXKVt+vL7b482WnXwb9rhj9ssjKvnNzkXfn8+96g6vvwgkUhqJhkRKX2ZBInutsN/y85BI84iBRAbVWrfRyUEi
# DATA g2691WxkkMhetV/tDwwkst5rttv1DBI58PvN9uDaIZET9Ofl9P4yW+eQI5TH0RWsOwSWq0PbXGw/mNdqizBn+sjLaDaDaf2aPSwq
# DATA w+1gKtAuytv3Vij2ndrK2Y1YmYuoXvRQXEQpQX2PypKHu+ZapWlRDT07W9Rtnt7Vks8bPWvFPvmco7UAdNyyQ0HtR5B0lFP6YRwd
# DATA QPRyM6XR5EOpkNwtpl+xkEtby4udKabIxB5cqSZiPgW75BSH4CiQjgLpKJCOAukokI4C6SiQjgLpKJCOAukokI4C+ZJRIFchjuPw
# DATA 6DZMPerVccaMknxLvuqTLMgEhVx831YUQKt6lZ6muvAONkTu+fuvfvrKv/9DhYmHd9fqDPAzexJ+OJPDBngjBbNvwgkQzv/5UsJ5
# DATA Ey2ejy+Nw8liELJOv5zqkvOI1JxncvQNh6pCQS5ED+hGPvxJ5kBKQ1uOkJg7o+NO37vT9+ecvl9zhMudxXdn8Z/kLP5GPc5rPaMv
# DATA iohTPoicHfeWYeV1o8/59OVjbkKrU0Y7yKiaKAz4gKyyOvfG431FSdQtdMIOkEzQTwdhujVzwShathp5JclxPJF1r6pSneRVIKU3
# DATA if02/OtmnqIZlO2qctF4W4GYqNvXTOyDxrrIB1bU27mIVyuNzVE3470ddX1R1aO9fnSURDRVPycFVlgmBfY1k4Lm2uyv2bnvB1sy
# DATA f6NCp24lqNHSQTyv6pzWiMs8RLozkdasj7jnzD7Mm+brmwy9KsaR9e4ya+T2DSyyL/L5UtxROpeuRJ4UPKOpElkYfHN3KSjHXL+k
# DATA dQdYv0KHRv0IGYHKQMR8byZmQz/G3I8fg4YwS2qchEsZeKQ4eexPtbDG0SKkEWceRSwNroQtPqcOjswvHK1XoiBrYrSDgOeLd2C9
# DATA MCo6y9pZ1udY1gWjyVnVzqrOWdWb2UrPkvJVvhWEJr+M+NWPwN8zakdYxc60jlhPBi7xktFvEnRxNI7TGUvQeB8bugob76ybE8Ez
# DATA dxIxmbXk6T0bGJWiGZbxE3oE9adoUecJjitiV+Y+GvrfiZX00XCaxD+bGskbpeAfemk4AF8nSsgoYgkmUyrpbJoppLNEEYtGqVlE
# DATA FKZLHnmH03EEUR6eTZDdVxJOhkjx4F4arWlgjWFCcGeVUm5hFUGpgWOrwoYpQ8626Uc67u9BmCffAWLrhFLtAQ8y6xCNTbSYhGzY
# DATA UL2qeG/EkynqED2jMbvaEJhED+ZsSPKSCjJI9aPTFG4r1cMqE0iqwJhfZoFC1xkTa9P2lzYYYTQ90in8CCeapdykWuXmbDEWZKH+
# DATA EWdiRYa7IBJeo6VSy+ceP70vNS0bN/SmSJF/TVn/dQCpdk6EViRl6Cnjwjw+CwbcNrJ3nm5L1Ici5yWtIloqySyM1LMxd2GSRlEF
# DATA E/nZblYe7ADMjNNwbgTDsvGI8oIqLKVRJpxKT4myDLtcR9hfwlUZR2gSu0IvU/jGOTYPKIA5GYdxHzTYivfWlJskhj+jTAYROGUw
# DATA DtD5JVZsVghIbFmdq/tq4tINVWEvLAV9s55imKTmigwSS7mgRfbV5Cz/PP+Yn3rpxanctKrKUyDVn2V9GRMLpOZmUHsls/9E7/MN
# DATA eWIULhU6PG+qpNQTXu07Ax5CGdfTj8fS/1ztG7BN8c4HeuxAmmbRpBePrvYtvIf7bd2C9BKa3YNe7fsaArAYRGbPEDU8tiUn1Nry
# DATA 77q1GF0bg/bFm185Eq2bWu0uGewmUi/8ROqi6NlnS0LY7Om9DoZpMbOvnGC6Run4fH7pKEdQEA1gdkPmdYW34HWfLR3l51FCdEfc
# DATA gpfbWK6N8ExuVfLFTDYqK5PjbNpb8o6g0JzNaTAL80JMgLHVysxDezQFtvVjRbUVk6Z0XpiVZt6EgidB298ioJurtWS9HEfnC0mj
# DATA To7DmQY57FQGa0r0wyRij3pODTuN0lSzCl8i0y0jXHXD+1GSw1v90+lXoE6dfXH6jWJQ/Z4xV1+e/TfGVf2bd/Y3wEyd/nYVbvWP
# DATA oFUxkAocqy/O/s47/d3Zr0//dPrV2a8o0Mcl7/Rf6ZY/0vdf4Lt3+q0JDdSszcCrX4BrRf91TKvngWRLdRjPw9lAFYwlsEPGPcsQ
# DATA QdZWzCNBH64JyJWrzglzMnFpTNhpwf3SQIF5+nJpij5O9tcKI496jpQ9XVsRVm9gAy3aSYTOwgGsbANUOoGbplcVS+T62FWQhO4X
# DATA 3rsWWcVVzNz4Fle464FV0ag3U5t+UUuxSXjaD5e8j5Dqx/3IAavOK7cr51S9gWbAJTCLEpwVZcV6HMcbMGBbTl96ZLtDy0Stglhb
# DATA 8PR6P8Tyj5KoH0fwRoNRQH1qlMDblS2nqH4xnpA5tJAc9saLVPozMcOWQvXuxbNohWK1S03dbM8Umt7TolftkgjHrXJWwKWtAI2p
# DATA usTg/1J4nm5o4L/ycX+nYX/XUf+mBn2pjPnUm0H+aTWW66BP5ZPoDaPRDNYJGR5AMJvIZQlOhsv5cIwVWUn6gQy1EHrHCZc5fwBa
# DATA Gtkiq6PUYYJm9C4Z+OExjZOpzo5EpM146wHWZJMFaylS/Mex4QJtZ0+p3RHwMEVYoo74TJcMxBz7DYO5uDgsg4DxRDwWpGJClNH+
# DATA +znzgvcB6k0UCgXEL2EBBaCm6B/sqYCdp9fIF/Mp5KF6TOpygCkHmHKAqesDTJ03juw0l9nd1L1Bq/0yRvvV2OyOJOVIUo4k5UhS
# DATA jiTlSFKOJOVIUo4k5UhSjiTlSFKOJOVIUo4k5UhSjiTlSFKOJOVIUo4k5UhSjiTlSFKOJOVIUo4k5UhSzwxJqlmrN4PWJUlSg8Gg
# DATA 0e89RySp/MrzThwpO1OCpldrtT8v18t+u+35jXo5qAb01/d8+qfe8ehrPod6Ubtba6zyoDotLwD1qeb51fa47Af0T119LYCgKJOr
# DATA ve46EJTfkYAp/TEN3Bp9VLPQS7VG0yp6xUESKFEeXBXVw6gRrUS03vK9oE3Jbnh+LRjX2mW/3lDfVuIZdbuDtfGsrdavasOrNxrD
# DATA ZtV/368HXr3tDxtaL85iYDXqQbQuyNUa26xTTGv+jzv1cdULGmX6x2+PA3oNFUsbn8tBm76s/lB4abvdrAW9LS+9COpIWohGHUlj
# DATA s1BH3WrLD/p51NGA/2ejjuhrOKjmUEcDvz/o+hnqqNWlrAoN6qgf9hqdRoY6atcbVb9x7agj3mFSZtPDZgmpyOZnnz5GQk/+S83c
# DATA ngzYTCOZGWyD/PDIlb15B/pQzgnXNE44WXpbBRRZYa865HmElW1z9FB0f1c4kbY0gmIA3gXG6y2PbR+8N0KIrBK0fYGemNCb01Mo
# DATA 3BZKtaWKNp8/m5PjSEKOJORIQo4k5EhCjiTkSEKOJORIQo4k5EhCjiT00pOEBoojxEevKMGlk9uD78ml4bIvq4eA/ZBxU0rNT2nI
# DATA FiVfXZqry4h6ZHVZ04feQbhMEBq8Sjl0xHygTyiGcvEkDyJSv9+j4PnndO3P704gigRjgd7H9y3X3vfxdB6O5Hwf3/V+OB9W2G+w
# DATA N3j15NX01aW62eYMZSdZ3FFpd1Q6f1TaOtfkDky7A9ObpfyegYPUOJM6yKp5uPRC/J6TN5+z8onUZ5SAkQhHvSnhZ8jmjUbTk+1n
# DATA fcfxAz5+PEum04E+fwydcdNQafzFVpRFEqVPoG1OI2KyRFLmlCVInz5ueddLFzN0qlFfteg4NeQjsmwU2CihAQ+1E3J6o3iORZwp
# DATA TR5SVsIWkEkvWYy7h9CGiSd8Hjs1h6oHcPYe8/ndT+DCzSmYJKzpLgraaW865Sd6ixlktuVc8zYF7TdhQyRL2Ufn8RCVJW0AkXWo
# DATA ACJILtVJFPVT3Z1JetN5IuYyleNwOurzWVfEnBJLc2CWA0epDPDbEUV5tGShcJNtpuxEWYdl0nEqXauicxowkRtN50g6XepOT0Ze
# DATA OEqnfDB4q0T4O1S9uenIsW16a5RYhceCzV22Njm79M1xqk/Rn6AuontmcZ8RzveiH694rKie9eQ9bEiJII8ej/hkLs7GpxXvTVZr
# DATA 5rrraUANqgNFHqEitWEfG4E4LHMMUan6h/PzRN055zjOJzSQGF1BbEfF+XcPR2nwMmo64ZhfRwMdl46ShO8t5lK42FYzU6eBRSfe
# DATA nPfGlVGsKFyoFj+DTD3DcVKjaH5fwhP/CodIpuHIzpLYnOcOk/HldM3fECFqZB01/gsLm6MRXrWy+UfIfBTeAM5p6Z2uQdA8Y1uK
# DATA 4BGKgg1RL9MjuAZNc6PMyEbNRLU9dLMY865B4vwud/vGVlJqEjenBP7iHOTOAnEzCjejyM8oilXKTSvctGLn6cPG6cf1TSvuISsy
# DATA HI5ER08pnnltwJtAlIojjS6z58vbOzoPi6kfMB2WuZDROaqXAZJWN2M9M9ce3fID/cXb++55kbUfNBHOXcwonu11ca43rCh3diWo
# DATA sr+RCSWj+Q6xVLdniFf1PWdSrUTNzsxanpC6JWri9KSfc17JHSKpHzSxNBcyu7bSOi+iwbaIbgShyvwVo5XV0p5fGqo0tTjNix0Z
# DATA zdJ3qG+h1uEdmbl4yWu2v+uZeuuNyaROvVpd3XMC/zTN8mkiHR0l6Cj5KY3MwvRbuFl8I3dH/FXpsMnM1EBOY1arjXumq8Mbowey
# DATA ZqKnDFgGw6QeYRWkzFiey+rLtIBtKqwyeVpWITDpz6YlEjt1+iDSKmg7UE5fHNvb0Xec7b3dm+8M7RfS0L4oZecpC6HyDuBsg+yq
# DATA AWpDaFh0MNQebKMXKknYTKF5qvKpz4WsIP/3iplGBaHXqyYarUjlruUZ7SBea+2jziRs8S2CcOU0HJQMQYetrEU6VAZWoZ5ip7iU
# DATA rNot/tqwduedJMa6DXYpsheRLoFRHz+ADcPefznPxbTDOG/u0AQSs8Bo3bKLUtUUIVPRJ1UHGXgLlzJ58gYMTUstj6qxWkx07Xjf
# DATA w5oVYk72XSHmIrtrFlUodrx+YdqEaIzqZRnFIMVxMmzPtlaLWD6Vl55wFnFLhNHsd4wtH2ubTJn+y/G9h5UgtUCnp89RXhw1zC/s
# DATA 8ZLJyKz6URwVfBIrEFgE2xxRetm6fH1ptDstchAZbj1weCx20N+ffnX6h9Nvz35++hjQn9Pfn/2aoT6gB/2cGT5f0G+gC/1mFR60
# DATA 8vDpN2e/Bm7o56d/Ovvi9MvT39GPv2IG0dcljz59dfp1mZ54jKA9vudbuofeIWihjTAhCh1v+ZLeQDc6oNCzb1H/CPplvE7MvYmi
# DATA hS1LsiCIS9LRqt2pSXQE/rKWc5aFf1VfzeCesGhzjjJNvfFWhtCbw1BUDSzJcMcRsqxr1SXcNEloXblcH02INwQMpzNz4yfqwnqm
# DATA 0CDOuul34rnxBF8xTUigxmwviK/IIvq87ByhXUrsymlCdz0BrwMEXp4vupEpefHgx9hDO/ZkJ3jFe39KNWBiQIhUiMfQe4ekB9YI
# DATA WMMDZlmoNruE+DySTR8J3Idj5jGKs46NL4E1QiS2CA/aXiU3GzFr2tnTQgdtT4KDBrmR/iIjveYEXXKAfzlcZzc1uF/L2L7T0H6x
# DATA kf36B3aplqs5kG10vbnWch2goCxlENGiANLVOM/hccNmTb35T8d3YdLOh5wYJ6ILEASYmH9nvgmWwJi2oraE8lvG4YRSl5p0S2pN
# DATA 8IIZGs+oC5vMd8IGwb6a4yA/8oFCGiTU22WDfizL/XphC8GwmBxDjAwBKIkkqwwSeSlA5ZI10k+B+ZkOBF2MF1FF9O7NkeyYPR7x
# DATA wKNWdV9oKCfUUWDPINogbzBIkHfaIeroQY4e5OhB10gP2m1M2RFqfr7Ne8PG+2Vs9yc13R07yLGDHDvIsYMcO8ixgxw7yLGDHDvI
# DATA sYMcO8ixgxw7yLGDHDvIsYMcO8ixgxw7yLGDHDvIsYMcO8ixgxw7yLGDHDvIsYOeGXZQVB1UB8El2UF+u9ZrVJ8jdtDquvNO/KAj
# DATA k2TeRZhnzfQbUX9Q3cSaufNaL05g/wvYJ5CEKLBPi0UaWN7A9xVhKHd7s1o/53aL80Nhe3SPR7+V/Q79rdK/ncYP6PrI71TpWtML
# DATA /Dpda5ZbnXJQD4b1zvsBgEWt9rBVH/u1RrneGDbXxaQebIq4AhjdOspVoHrgIzL0hnHZ96rHgujZko3RoNtprkckVVeqJ8W5EVSH
# DATA zXr1faS63mkc16vjerVerlfpUxFB1Alb3ea6oIOL04CkzmsakDQfiwZEyei1ankakN+qtesdmwYUVOvtRj9HAwrajVozzGhA3UG/
# DATA 3u8bGlCj1uq2o4wGNBj0Bu3eddOAlFGy3vGh01qwtdRIhI1r5e1WiEc3Y9jJ7i2Cf8xEad2kSLvRMNct1St15v8EzP9ZXY9q5iOl
# DATA jRurmxbbhRNCOR4m5SNMjcGzqPajo5K19m5/9oLO7EHpO7Vqo9Xssttvv7Q5pM4Fg9JRTmdR76JUIm3zwnu4YlJZK3KbF8fVUrj4
# DATA hMsp/TCODvphcn8zeyjL4ZId9c02R8HslTrEtpMjCTmSkCMJOZKQIwk5kpAjCTmSkCMJOZKQIwk5ktBLSxJSpJ+PrWNd2Xnu/Dmu
# DATA IoZHuEFyypvySNOFsCMAzQh0nt64wjCfN6djFkBfOeTNx9uwlCRqVSEOqkwn6viaFqTNHxSTNioTOX3Swp1xdmecc0dt3FFnd9T5
# DATA kkedN4oPXs8R6Hdi1rrgs7TsgiyentVHoZ81uY2b0ONWgwuqDtVXJRmOVO71xudJNJtnTYeVXTEize212twNW6TZ96t5mebGFqlr
# DATA Hvwg6aJ6L77wmtiyRkVZ7skErvVDr025M7UlpJu83PMR9X0KL8T15LVbUyUSuOaJJmcXjS3eLW+eRPdZK/Lcxxr8ItsMGMOgYfnk
# DATA /LO3JDU7CFW/resnqqyHKvv8qlS/H4XpAqLROFjbC5NMoPreXCT5qCeZTudygxxrhqxPeASxZ/ijTmjMqng/4sFtFB1TpUEHiE51
# DATA rMLmZqzgNNPECA8lUzInK95HvAAgppE8wHqLStiPhpMlCpoKIp7n5KsB08od25dzpF6ywBlvHLkOccAeGo5mPId+IFlsVGe58FOa
# DATA nS3SWST6h6yYHU4WAwzECeZSEiC4SP14MMCVRZf11GOM0xQYY3fW2XpKhICSMN9Z4PpFOefr5K2d+WqZr85efSns1YtqWz9lyR5e
# DATA 184WYLdrW9+l0YiNRjYg2Y5NMykK5iikWzSub1rs57nQu7gOWevVen3l0tZrNZ0uK2+dLfprc0wsCmX7RCCLcp3LRK3Z/FmSSSNA
# DATA TV4KotdVvDdEN4hmSSJWE4UTmCifQERI5F5SDG6MGRWCI1c3mFFkdcVa+JlsuCnZPGTU3ac3aGLIxSrOD7UQi1F1Mu7wl0vxJJcz
# DATA zhhyxlChT3XePOfNy/edG62opyxoyDxggIuno5Ho7BeB3aqdhGkm4Vfx3hFON1tJ6+T5clp+s2Tai/qgcYsU3TT5fBGJL+dJ+Nx3
# DATA YwN1NjTeOY2gmgk4jueCmpaR1GMtF47Bghv5Ubg4olHzIxqGNS2wxAGIWSLLPQrvgA4jHAzgFGNXSebyNOP0uxOM93Ph1y4ULSIa
# DATA d6M+RND6UTehEVmoyDyEsgggdihtRVnL6J/JMwoOOKSqAD8oawoq0yDV1gWU4+CvScRZqsSnyQboj6JumFS892A/IZpUSSlzQwUC
# DATA 64foYIBE6I5EeG3IwnjrhAz5Y2qpFopLNgX1+nMq+HgAnbdxhLW/uLcVRj5kVWuuPJM5PDjsRTZJ/gRQjulg4B3RkKWTKPskvdGC
# DATA MrUXQrGR6zHw6uFJuBTHlI6nKsNUu3U4+3gcoGBUzClfUlHghn+JVbgPlawhpDATPlmgKq6pzjmwxhz1h3kjXpciEG30OqtU80gj
# DATA YwtkwpkPnglVQ3DKtCwyY6aU+BhkEpZ/ikf0c0n7oTgBGWynFybJkpUb71Kehey3UwEJYV7gcZrjcxyyJF+WSR9EMadK/MRK/RIu
# DATA uaPptG+52+WtU2poNBoOpK3li/BysG+05SWrPlIf8/qFYd+I21XDvsUuj6WBK/3CeAJwfNS/Buj3G2DeK7lQtXXkGhjfnxRUSK/l
# DATA TQz3fg9NQ/oYGtdkW04qxJyrfRufAvrEUBKxQjQL48S7D29xuJq66ySKvxhTHQsuMw2T/hF86zZe5n8qjMy3DHUBHeYr7/Tx6T+f
# DATA fXH261WezD/Rfb8//a0gX/guJr+ACvPt6R/p45fMknlc8gxf5vHpH06/BK7mMX4q66cee/T1Sx0U3UYv/MXZLxVchuJx9jceM2Z+
# DATA CzYNKDQOKvMcYBonmtm14oubRVMgoNXIPReB6Tf1fE38Hke8bRuDnIKGsXYvywtn5C4z8FH09FC4mPS3Umbu8i3Zmx1jJjebMz3D
# DATA TVNmVsvl+hgznEBz1/chJE55PRoU7+tD+9kAvbDfd56Ey6tEy1AbSMnGTkTAnGYasMZ4JoaCcHCZ7UV15VQZ0wn1YzLj+cSemDpk
# DATA vuIpiNzHDzyuF95HvD1A3LZH2B+5blO5sA+h0a6VvlFmk2jOmubY+0FjeLrCkNlW8zbbKStt6GnxY7ZF39Fj3JD+REO6xslcaiR/
# DATA OXyyNzeKX8MgvtMYvuMQft0juNTFYrKzbZNPscVcB1KmmNCMLGM0J7KYU25GoULMwP3GcgPwdE2oSFNZrUUyDD9DhlWgJ47jhHEx
# DATA KCyNlaGUhyku4si4IQpjNVQG1gtAZJawtti3KyEeyTYzTBPoY3ckHrejJOLzAJLtequb8q3T6A8pBP5+Lo/kEOM/Z0li2Qx5zEiU
# DATA OFiMg8U4WMw1wmLOGTN2Q8Kfa9neqHl+KU71Exnnjg/j+DCOD+P4MI4P4/gwjg/j+DCOD+P4MI4P4/gwjg/j+DCOD+P4MI4P4/gw
# DATA jg/j+DCOD+P4MI4P4/gwjg/j+DCOD+P4MM8MH6bZqnfr1UvyYQaDQdAfPEd8mOKa8050GDtbalXPb7SGtVbtOOjUf0Df8znSbbVa
# DATA 9f5qdjYCz29XKUNbx0G9+QP6nn+O6ma7q7gsXJZSVlJwS+GwBDldiXonX8b1eiEi3ajTKgYYBLXLBtivdoJWcyXAdnC1MazV/auN
# DATA YV2qztXF0C4UKssryEOrUC4Y4IZStgrlSmJoF8qVxNAulCuJoV0oNQn86lrKBQM8v6VcSQztQrmSGNqFciUxzBVKo361LeWCAZ7f
# DATA Uq4khrlCuYoY5grlKmLYCKy23MmXsl8rhKguJCr3i4N/M6oVUFzNTj2sr4WlrYOONRo1Czom4ScGCWYZKTrUFX5a0HiyABrtjhVA
# DATA o3PxAHJJ6DSfMAm7BXARnpnYaJpnJuaexTML6816LcrzzAb8P5tnRl870SDHM4va/bDbz3hmrW6z2Wganlm/2fPDdsYza/fqYXDt
# DATA PDPl9VAbGsxMSJzxZEuyg8LyXuhFajM/a/NK5ZpF/3zIRY7Z9yMyYuOwJDEp7EVZE5ztiORFnnzoat33/GiY6cv6XXL6dpocH0W7
# DATA LRU1dlmctkItrjrbPhNdR/Ju50Am8iurh37NWiRW9/pB3gujqyvvsRyG/ekJL8Rgxa3q6Tpn5W2HHRY8KzazuQ376fQkVuV2dTMD
# DATA zc7TczwaVm4V6iRPlgMHQnMgNAdCcyA0B0JzIDQHQnMgNAdCcyA0B0JzILSXG4T2UNXumArutkKZ4TMlusRJUhdxdA8ZIbeL6uZt
# DATA 6tiozuyhasW3q4fxa/zEYfzqq/sPcZFvO4wHeyfxhKwrssOWs/n0dRjxHwGKMf4xh7P/ULeg2W0GrTEIZK8edOqdZivoNG9xlPa/
# DATA x39UFLq3YQP+iGbvtUA6Xn//sD99KO8ovmKvu3/4iGUz97o/qX525za9a/9QJN9w4bsc9Kv+4aOIjHWlBWfFRfhvHOCeisc+3a3U
# DATA R2cLGvVUt/dIoofKcVv9/NNpPNnj3opyEHw4NIZX1Y+yQLu3F5a6VBzhq90SWY+ZJa9SO4pvb7RmRzEKZhTbFfK2NA8qN3qTpI1m
# DATA jngt2/gyI8ABcrT7GbYSTPp7o3j/UPIo/zuvStPEXXXFd/zqfv4GDMEqPm/i3oqcnqbK9kgj68zRT6es4pRVVpVVzGFgp67i1FUu
# DATA qK6yURT7GlRXPoIcl1YAGU1Z74M1u4zwytMV8roJOh2bAnRVPEHedMCJOQdLpx7KeiT1Pacmu0Kk8y0gXdPG0flbYHRsvqDq4wPm
# DATA HyiKAoxO3ZPB6PRDK4y4pgT1QEykzSw5HpPehnf9vDt9UQMmC/S8G1lh9+OTaESd6Dn3BlV174RM4MK9u6PruHqjlXOJPrfUur/U
# DATA jAYZj1KyHqK+kdoz8jpkZBlZHDHfi1I7TJLbTbaHRWy8dLpIwPIdCE4F+ttiNULDIePTideCjMSJkvGhJC49dejeiMXQO1fUYoa1
# DATA O7b+D6WpRgUz0oXCFpmdm9ZGXVUCo51ocy+CYkg2ljij0xmdq0ZnZl04q9NZnem59uRT0/q7x6ghjiS7uIEcRfU3RqcBko3jXjK1
# DATA JPAWbKEq/buQWtekB7rFqvadGRSzFqUGQw0pYSm53nQ8jpJerMdAtlyTCCst2Liws/Yfp2x25554q7pL+Mwi7DLBMGoASsL+pcEU
# DATA eynW6G+p826rJqpyz6Im8idlnCqbQ/+YGUDmCh98Bjot4nBU/GS5QQQHdeTX2p7G5wtOkPqctzytO0xHaT+1YtjBaYq2ANaU3Bdv
# DATA swO1cf4WG3Cb7upNQdyg5nLMN7+Zfd38DFci3P0hPmyxLmVg1haeuFBtkwSDxBbzLlfC2PMhDVod7cyQDtQpGXYHe6xldUflpZ0X
# DATA BRwQ74Yx7VycwVybkgXfHvzHF/9306SiGG2Vs8oUU1KVVEGS+VKMMbLveGQCk0dbkjwI0bSvDLurz/NF726/D2k8elpYQD00Nqr9
# DATA PFFkfjLYK3iQzT8ZHZmIoonJsE3pLRXvjXCSUQEnfZmUyk/vgAiDl9SqNMgaSpA+dnKpfC3Unktkb31z9ubqouQy7GWx4Skh83Ck
# DATA 8/ku82RokJiVJNf0xJpzLcQmgHk8jmwo22y04NkzzS8XYtEzAUl59L278Rh5NSBrLR0CVsWmNy75Ab7Opimb6BXvbcAX8Zp+nPYW
# DATA KQqIQ5JFyavIZdPeLpq/m/NWtVydq+jxqeud44PO07ewtyf0av/+DzWwkvqUJ1g8mIBnfgJ8ENWtBeUdlYVM8VPPpwLtwGkh6y+9
# DATA iOYgFe9D6rJp6n1XKrZUXxCgmJPE5xU9uDcOvTfsO3CGUNwlPJNWm7wq3g/oa8QVmcr/yirypbN4ew+Ry+ZPaKClSQYFkeg8Nubs
# DATA gBp+WfScMhYYtAOpfqEyzSQPZcUnlb5A7kYlhZ8mVOhxTAjlwQ+gXYqTgSnrloYmkHCioVQleRn9hiUUiRtn+lEskqfgkR3HU2oh
# DATA 6uFQep5no/NoXqjz+C+LmFc+9eCtC0EymOovjXGo2FwB2QbShpFMh5DtXjqKZ5Sf3Di4bwHojKc3XdY31R5BKKhiVBclVu6avKNo
# DATA LkXHWYiFxHQ6jnDhaBFxx4Gn44lMVKhfml9J93H9g9+bPC6BiRSbqm26RXFrzE+m0iFL1qI3TgWhKULJUZzQ6HaCUHQ9Zhnb2Cj8
# DATA 0nQdTT9RLZ9sQVZ1xjupa8JpReqtj9XkjsLGE+MpFnJ57oCegrET0r3AZi1mbt5ckWVj21wxVySz7lADUwu8WkhYxm8xFS3zlZrb
# DATA kBueFErlPNbTi+ByyWZbzuXiXC5rCArOy/Lie1k2OlCeKaJC7qjA6kg5slkL3iie44gzK6EwEhMUSzWasAsme5DPk3DGPm0Ew7Os
# DATA VX4eP8k6+CGrknz05c5r1JEW25s++p47XteWs3zWuXy5EI6kOyziJFaOpEv77U1RO+Rty0lPR0WpPGZ+N1vMnstjDZjDeo6/cHrU
# DATA SswwuHOPbXJTRQBBDidLs2r1g+kJcMhLVXde9/jCAt4psqpe996k+yPqTGEMwQjJLOHXMQmLx1zhJumJzB7m2Gjn8dIx6+/Hiuiq
# DATA 2VSA0YZkm4GPC+0yMry60wfRCi8qX1veiRmYyQ5Iyo5Fb06JlGJ/GZacbM7llHncNuXyHxlL+S9ATp79xgOR8vR3p1+ffrlKuCzc
# DATA +acMeIn7S97Zz+naY/rvt6dfe2e/OvvF6Vd4Avc+xu1/EAQm3f7t6e/O/jvglR59+IJu+6Pc6jiWz4HJ5qXs90/UAUTT1yPRPDnn
# DATA nqDiyW55L13IhFU25DO3Vh7kBowxgwcT9ghMZBo1wISVGxz8ZFhaGPLm+S0UyzdEBkxQGQ5hmTfhpNHfNMCyUCTXR6+EHXBsdfeq
# DATA 4jEFXX4qPqGqoHniI1UlUQUn8IhdKdCSd0sMw5T9NUD/KEe5smAc1HLXErxyvOVd2KVHYqsYdnSJu80+HGwaEGT6LDG034oHg7iH
# DATA DfnYtiw7biLNANe3TiIKg35OxN2/QrTcqQ5uNkvyretpcS13SoQDXLqx/gnGeo23vPgQ/5J4aG5oeL/q0X2nwf3CY/uNDe1SLXPZ
# DATA kGEun1q7uQ7IZS6NmJKH+YRhW6kkAMGOZ3MZCmcJuh5w6oZhN+aFv3mqS42eODrCAst9qgapzOOpHqtlbky3ZWQ2I/AopgqJ5S8h
# DATA /KVQ/Et2RVwiGw0TENMGiv+IunqcYcMaiEI76tjzttcVrKSqSeWcsSALQhxLlkhBKMhDZABWPtPyLErKbNVRCSzG3MseWmYCbkSU
# DATA y2SwbTQbHAPTMTAdA/NaGJg7DzA7zWQuYA/fnGl/Gcv+igx7B8d0cEwHx3RwTAfHdHBMB8d0cEwHx3RwTAfHdHBMB8d0cEwHx3Rw
# DATA TAfHdHBMB8d0cEwHx3RwTAfHdHBMB8d0cEwHx3RwzGcGjhk0axEzty4Jx+xEnecIjplbed6JjGmh3vxGRlms5alirUKG1+R3yfE8
# DATA sqzeblZbazIc2M1mMKzXx+V63fPbQ0GdWeCxIo0sA4/VVqBvVSuuBaTaSlyrzU1x7Xab7Ua4EtcgoLi2m1cV144V11Z7a1wVzG5t
# DATA XOvdNv+aj2vNr3oB1d+riWutfSV1oNVrN0N/Ja716lXWgXrrSupAvxX2m6v1td65yjrQaF5JHWg1291WdyWujfaT1wErOAqt3mwN
# DATA m7Xqsd/8QbuAx6UOtde4HMSO+lINsZNu2YLY1ZvUbbR3gNj1B408xK4e1fvVDGLXaDUbrYaB2PXavajbyyB2tU6j3QquHWKHPVRl
# DATA Wd3Qo2vd4tdZtLo225zZ/Rfj0hWdrrVsqbUpTlcOmc+p7OZLbW7zpeo5YRbo6qqM8jXraQYmCmrK1Wms0OHgU8OCk/ynxr8bLlw8
# DATA oTrltYUMJ5WhnqfTqVqzjrJ3OWKcrBioRdy1RWBce0V/wUbYnFUCW2zT1Rrj+HKOL+f4co4v5/hyji/n+HKOL+f4co4v5/hyji/n
# DATA +HKGL8fqjQolxz5PSvT35Csf3qOvt/SvAppjY/PTV95Wx//65iQkDusxyYyZbL0oHu1x6ExWE/3MtPIp/W9yd47bJFj1gwKwqW8M
# DATA h9Hh9mnC7fEJnjWB3yqGwsFYj6Y8IhjcmdNBdAftNx+0dwfsX+AD9hdVP3xmDt5njq3taogs8sanWSc0QpFlAYHlIX3fpoX4dM/p
# DATA P2cnVs9T38kcldehjVhQIbhiYcSijsM5qoh3FaCHxRAoV6kNpRyYkRb6cAFvDO9g8I4WgIJ1I2aDhZbqN3QPaLKOcdp7h65OIXKv
# DATA 1Q9FJooRDUpdgertVAs4y4lyrupKvAHZz2fKcQ69KxUCT6PORQ9mMq1QKtNF1cOtSkqFJgfvtQ2/YNXte1Ma6YbqtLpsftXi2x+E
# DATA kFs0Mv1JdBImOFCvBEVPwpEczQ9VBfVGSAhzEtiBHoeJCFNI5PPnoechi6T+cDFHkswh6KJG+WocdS4basNESoIpNtxBYBOGhy/9
# DATA KDRS6mHKKg1KWCtkPA2fVo/nW6L3Lqg3F4gcehETMUtIQ1ckCGCmVPhhogAG01GqeIyGpsPBJPe9E/RCHF+ctt8SyQ/lNWsy8SU6
# DATA sW6H4mxkZyMXbeRCrXKyVE6W6jLW8UZr/Nrkqr4fcxtgIyFUQk9awYZy7L6lXXXDmog3AQcW5w5DcGA9JhFyDiqV2/HA+jHTO5kL
# DATA GeG2Xj0PEVyriiG7AyVYvE5A9hoHE19ilxBefk6E9fMmwuZCFuHG+ghLHFWU/WKUq5vjzK4xu+qiau3xi2+JZ2r/3GzOU5j19yzO
# DATA wdo4Ny4bZe0woxveX+9zOyfGWQAm0tYlK6/XRtuKtao+OtKNXJw3ApHfWMSjvjWiobd4frnI78swLKN7OOOjN7yAredSBpzMvRef
# DATA ElHqUJL8IT0Ugcd11xtEJ+zSZsfx3HhUoYO1Rkj+KGGhOjP+T6JjzbwyEmA/Uv267goBXAuBRcf+WTbIK95/JUuhz/Me6hmtbpbM
# DATA /j52BonqmmZkiitbOlJuLJQieTObHpjS0TRDOHDxfNOU7QU2wu3R1RnhzghfcVSvWFvODnd2+Daz+tmRjVWDnW4G7ANDW7BV4IHb
# DATA obHKtMLjbKhTEqWlTMWUhxojcAq9TuytwqiDwGci2YnhVTkR0eYGAkRJF7FgZuQwyCbN1UvTk7OXcsOGBH4XlULPImh07jt+8i78
# DATA 5An7UPGEeFM33ynuZJlC4NMWcrJ2K1rOP1Bsn32CcpYbF8RIfrwZIanzVSCSd3Oee7i0qcoASptEKKYCMDWJjijHjH+W/bCCxKL/
# DATA DDB3VuqzVCNTvpFum8xjmjDLCgTPlSvem2GSLCHKOp3k3eNJyMxGtlrnyVJ5iVmUFXsgE4kYfObTifaTq8mD3Uiz1R/dRLLVJbMH
# DATA Ukb5Lck3+atVFOkCb/blhhmCcWpmIk/ECs2q8gWL+e3NxawbhSpm4/TPlmRkrwX3GLqg30MXCyMnFCZrQha7XuVILWS9aAGIUjQv
# DATA vUjg6Wh6MlqKJHTCysboXDEWmaUeKnPewIcOcmh6xScqwu1Ju7FCzPUyFyzHj7bAjLP+SrdYQY8oieQkAouVhpxJX4mBc0lqEljW
# DATA TvtxSLPAMRuog2i+pPF0gTyOlfMq1C1Z4cbMZJ4XXWh0zfhoqVnCocH3AWak7HNjDxgWCGMBrj1x29yW0Bsr10v3wfd27oOpws7p
# DATA FqHrRt6E2dvp/eVK/6vZNlKssGpEaJqNjGE0jtMZa19773GPGbKXYBQmR5CVhjLjJNWc+pNpIv2rtBXpXAchEMlwC1xJu1yfqme/
# DATA W/3Bzt2qGrvIvoK8PpIaqoGqH2qCtWmSsu6N7nKqjUWxQ+Ft4dNxEMdBUSq+dXw0gatHJqLawoRjhaXBYXQms4T16qnXlWLmeFxF
# DATA 29shYc9F1/rWhbpWLesOw6SfhCdoILw7YRQPrIVq5VzTdyjrIQqxLZQyB7L3Yu/Y9gxmNFxY2uTpLeYVj11+Zi1bbQ/oJeEMec5H
# DATA QvV+Cu0he7Jy3ZrCS5XozQK8n8hD++L7FDMEZi+i0T7upXkE5ldnX5x+efrH08dnv6LPPwfPEtjKP9Kfn4NjefaFvrgOi/nt6R/o
# DATA /1+dfn32t4y7PPtrhmL+UZCYHPTv6MqvmJ/5NZMzvbNfnv0NAJpnv2Q6JoV9+oezv6Mgfkl/f0PvpBBw08/ph9/Tz3TPP9NLHp9+
# DATA c/Zrh8l8Lhyl2JaG7kp1i6rmcdDpgfiieAjr0vSgxN+PsNkdXtQekHUK1HIcsucqNFME43MNPXjhesOK9/aD2QjmC3WmKCzEWhk0
# DATA mTrwVn7mmyMav6QlIn6OoGn7UHWfcdMEzZVCuT6GJldKcxe2FvKauvIArhA3qWrHU3P7Pf7qQbRrMYJI2FUCNONUogLvoexsjHDm
# DATA NwQ/aBnNHT1zl7K7BnImr5Lyank8xlQXoZkKoLqnecRH1Hqox3ys33s/CtOFWr6lHFsACsV0BZQc9ZXG95wyZ8ibx6NIuawT9peT
# DATA gdRfjFZxmrtVyc2WTrGtPS2i5m7pcEhNZxdch12gWZuXMQdeiuXUGzMFrt4S2MkQuJAdcHNmgNTLQi7YuM1nrU1dB4ezkHxONNzU
# DATA zC40kSnCN7VCcZY5x3BijBSP0z5Iw7nFS89G+S8D8Om3ITPEl6Pxlen9aN6D33tXHGc24lsWA0UuzYb/sdgJfezLg2oUFGoovp6E
# DATA yCdrcvYAL3xT3Kb9svLjo52nKe8j83gPl9gi2qlIoxKSK/4oRevkjRLstgrNMppDbzr0pkNvXgt6c6exZqcp0EWM5pucAlxmBnBV
# DATA EwCH3nToTYfedOhNh9506E2H3nToTYfedOhNh9506E2H3nToTYfedOhNh9506E2H3nToTYfedOhNh9506E2H3nToTYfedOjNZwa9
# DATA WWvU+83gsujN5qA1aD9H6M3C4vNO8E0KPaZh0euJzFiH87K3FLphJ8vYoC46VPxL0MzzCzv9QdRezWUwAYPa0A8an5fbXsP3At/z
# DATA qx3+U2uU23WP7ONyp1ZulFudsh80vaBTbgWe36IvtXxhNNvtRieSd+TjHNSDLM70vizOzSCLspBFrYrRqDWjVZRlq+P5jdaw3R6V
# DATA /SpFr/V5hyLbrJUD+qHZLvt+u9wqNxplv94p1BY/6kV+gXnYbYaDMFjHPKyvS0pdYt9TMW5ZEMa6lZR8He+3e73uGiKj3/ZqQfvz
# DATA drNcp5TUOl6V0tT2/KD6eZnKolanFPpeAa0YRq16c23cGu1WFjcK2MrmjlUzqnlapF/v1ZuXIDVy09OkRmnFFqmR4tLr7EJqzF0B
# DATA qTGI2lHfIjWGzX6rn5EaW/2gH1qkRr/Ra9eundSIve3lbSYNDbiWj0tsY/OQtmRsKCFSOfALM+J6+7se/iVTw2NzIwtCj7fWEqP8
# DATA yubkjl7/wIrf2rkEhwhBYdvnX8XdPAfRpumhZYDnXKGq3C8GVhT3VwaFLORJg/KE/q3Jv7nVqnrDYCNbje+uJTyKsUhpljlftlxq
# DATA LWCtRzhuRDWeWxm0Pbm+FkimBHbx7RxOoWh4FluYDDkOpONAOg6k40A6DqTjQDoOpONAOg6k40A6DqTjQDoO5CBE477tl4WnKJuO
# DATA AX8ka0YjH+/p8+4nkfJnMu5xT+EicQFPSFCoqu9go9+ez0jG3ljYj7lA1FzVCkWunB+MiMhCPFkdp5ej9t4sjnqRPo2IM3LwH3ZR
# DATA HnkOZHbyxp0Od6fDdz4dXjyi5Q6Ku4Pi23W3n5kD5PfiB9KESjQ+TZZY8o/lkKUNvjFHHi3RVDSZkRzqxLP3V0894ygo97zq7PQA
# DATA ocjJzDQcRReUzzaqluJ65CZON0/HcI3a57ydcvYuytm8o4SrIj5svg/9JW77Mf3doplNg+Jc8IcfysfnQS/b5MEFRSLf2CwSqXJT
# DATA BCLfwCnOAY51Y1DK9CCxWcYjy52qCs6D43Q+uKw05VlCwHMUD+QE83TOFIiUhya4oBCMN4ioHo1gENGEZSoHjzklmojyJNqZl82S
# DATA N3fMkre1JiiNyTpD3ghH0BVgrV6OLjUmvmDOXMsSDsuKegN4l+lp5BQvkPC8Dsw5Gprxh5ogWX+xnMxHYJOryBjdDi6YLz/enC/S
# DATA olRNWfTZMsnqyCRMaE7qTWhO66GfYTAopFuxIAGZgQz+A4uGq1Q0EUIZBAlS5ojQ5xn6++OlNm6eYh35zzvWkQ+nC9aw+OniKMsP
# DATA rTY90+rT0/EAm0aAaaBOYIbpFRoE04wUxqhPpgYNZj3KuNFwusCJt4r3MSYErK3ASgli1x2Nwp8ZoY4nVJ/NusIL5s+HW7Rndacq
# DATA OUTza2+mL0kOfZhMj1EHKM00uzmKDDqWN8lRpQkXPahw3J14iwmSq3sYCAQzEBVYphGU9yEVzYvLT7HdfLRju+FKrZRbLGQtKzKM
# DATA pwuojy+gVDES4yHhM7Lw94OK1e/rngVKy7F0pWyW2UK8oVQX6q+L+XGzUrYvi0JDZma7SbibhO88CXcz7hd8xr1xMv1MS7bxPhaz
# DATA o0WorLyr5c5r1KCLJaz3XyK5ZltdW7ZSWptD5UI44m9F+bOVfZFSYXpT7BySly0nPR0TddL4zg9XtlXqSf6qupz1GH/h1OTG91GO
# DATA 7AX4BLNeWHGsT9WTJvDav5A9xEenebh5RnXrnic5px2FbT2zpUqqb85wMBuothhq//EPf6/NCH7lMBApO7EgvXk0GvHURYEmRNHr
# DATA +7A/U+9IrKxwzrSIPlTYaMYyXIy7urhCLxku58OxsmbZYOW5wVEsP4vlx2JkmDZD1MzS/PJ4zyNEupQ0colyK4kywTmjBqhXoAUz
# DATA lKErTsJkRVM3X6AMNTKGIxOrXkJZLSsYZ7U5q21nq22lvrm1E7d2cgmLbaNxeJ3iuwxoGigdfRZzR17zQnxOg/fpC8JvMwRwzs+z
# DATA 11pWlk7EVmTbsp+7llvTkKV+uvwO9b989puveHu98Xmge/2o6c7MBbPCIAdEish4Pw+6t5Hx1Yq/ef1FbSiwIyuXdomtedhEN7ti
# DATA 4tu5yuiqjRf0+/ta/3c+neeqxN53z4u2CcREO7tyTjZXrXjXtkZbma9mwUx2pfIql1T5iLd4mKaQWogo1LA7r8mZYBVntT3Zdqpl
# DATA l6T/iQVVNaOxWxmxtySIJ4Q/iW3FKK2sC7BVqX+Umv0laHzGuH1fnKlGqZmRwyfDeBRl/UQMtdo59uokLHlrVjqoNUeZeDPLA6sV
# DATA Tpi4snFFtr6RqVuoAnqnlddXqD7TG2jtYHSpVt9DqVqM6X5sD87CYT3pXjiBdvCMEhDjnGKYzHihlz3HQJHDXXkyjMSAzzoupAxC
# DATA 09yv8cIWGR0VT8HskEIjNJ0uZtT1KP3gvLj0Lc73l8V6tiBcPEfnOYTN4foHZnB9dfYL4V2BnPXt6T8rNBfgXGBxfblK4Ponuu0x
# DATA AF2C1jr9Vysc+sSArT/QPRqy9c3Zr0//zVC6Tr+kGx/zu3539t+Z0IWTDt7pb0+/Ov1XqjThyAG3ngv7n417a+sGUIHJFHjXMfoJ
# DATA rm/GjmFSawp5cuqSWL2PesaJqH6fsG64LF1o2e2S4oYeobEPwy76KZmtixo21xmInXcjzBC2wbY+obtMhBxqK2f6Zz3DTdO2CqVy
# DATA fawtoX0b/hNvybbeat3505SKW9+Yr2BXidgKBWyl4QpqgVAS4/Ba5xTXlaO1PgzJ6MTPFOtGtVStVnnUoAygLqrifUgDiLF6mGDB
# DATA k65hOMNasN75Pw+7h4ik4KhTA6FAcUUPaCDA2YIiQ+vc6rbZTMk3nqcFzzo3AY6b5Yb3qx7eNTPr4qP6y+HMu8ER/aoH9J3G852H
# DATA 8xsZzaU25pJu++iepTZ0HYysXMIZ8ZMqZrudTJp0h6laNOtj0awLyzzETuISJTQG0ocaTUxJGMVgSU36+rWDMB7BX9kLwSpitlA+
# DATA WRhtQ5PRYxrg9AJzPElnSBJcpNRCdqVlZSGzZkAq76P4M6WJt6IPqc7BvUIX+Uw5nzZn/8YEK3w8h10wIWoWigN22mdklpgFqTkr
# DATA Tim6tyTj7QE8ZXE/VCfZIzEMoxT7EON0iHXMEF6NnnBXkK54gA2IvWE0Dj3e+c4UrhmPRQ6l5VBaDqV1jSitc8egnaY6O5rPNzcL
# DATA uMwk4ArmAA6d5dBZDp3l0FkOneXQWQ6d5dBZDp3l0FkOneXQWQ6d5dBZDp3l0FkOneXQWQ6d5dBZDp3l0FkOneXQWQ6d5dBZDp3l
# DATA 0FnPDDorqNerjUujs+qD1qD1HKGzcqvOO4GzOGM5Lh3OOEEzVf2cHEXTb+czvNbpbM7xaq1TXwU5dQJGUqmgLLhUq9rudLrr4FI1
# DATA CaQXJyxBpV7WtNhSNY4nH5hr52lS/U6t1Vz3fKOx0/OdbqfZXfd8u77L8+2o2wr9YiaMg3rNC4JmmSp2o8PVOxjX/EbZD3yPr5Xl
# DATA Wtn3a2W/3iq3Wp7f9u2gecNoAc/V7rf7nXU5yLiwQs1vdbx6zacKj1d71WGnWgjO5N1KcJ1LILC4CWkElrRGC4FVaza7reAyCKxq
# DATA 1IlCC4EVUECtDIEV9Kv9eobACtpNv9m5fgQWzYTK9PtOk/YgoLEy77fKjTQy4ukQPT4gZ7hP2oZTxqdOsA4g0a6VdYF4i9HDgsvE
# DATA GgNW7g4LZr8xxdvKFM8e0KN2cR64bs6nvYRt9hLK6iD8hGsW25r5ROQXAmSO6NkTH2XIZU+YYXDNil0Rw7XW46Mrat7DsAnaZZzH
# DATA KjrwG1vTL/5+Tj7lX9REctivmNt6svl5M06f85oNU7jNWC9TwXfCcW2rvJun9YXKvK5OLkbnTi45Co7z5ThfjvPlOF+O8+U4X47z
# DATA 5ThfjvPlOF+O8+U4Xy8Z5wt1QZ2Qj/qHNvVrjiVTzgik7rbU9eki6UWoIFyrDuMBG5mqYd5pVGHwzIeAFbydJFPE8S1leaF5kclD
# DATA fXRyJH2yee3tgjFtzQnYhC1hclES+he2NXI57AtzzARC36mr+PQVtmvEPPfeyY7+kx29TNf0BfuHj9hGf5jFBlstB/GEskNRzVhG
# DATA VOk+HFvBv4nOh5orXKolnGMch3KGiksdb+1ijzLNL/lFVvyUoC51NTgJ9cHU2KfeCc4sKuuTfuMIUrXm3MepnbL+kX55fZvdwWVI
# DATA 5ZOl63aWsv2HuciIGJWJgxZpVG/CaUDEQ6z+w0fGmP/0FRN4BXGjt5oLr1JfBQobXaPWnh2DvCU36tzgs0fF9Krkmsq2tb1wOtcV
# DATA 3m7B0GQOr6eA2F6WPNsTG7o3T0Y05furv5Kv2AxIX/f/4i/kOz1KefrpK28z4uGV/YcbLG9ldFNXmM7vscW+J4XqJO6dmsKl1BSc
# DATA isKLraJwUXX7p6quYBywkiIR67OU3OchqtudD7QMN6eUD7IuIG0Zb07IW/rsfqY8ILHEQ9sevMftlrd5YVFo41O57BBjwWp72VO3
# DATA EFOtQ8hHYzcK3BsSk5JCoFa9Xdz+mRObeA4OV/N/r5ickBfFuGpuQlFrZC014aIqWZ8ksTLd4gmzGsl2gzFjVLKMDggrl6WwgE8g
# DATA ZDZeiIbDkv3UJSOgL5VRVR6uKBglU1G0tzQ9oHEQskU/HcwZrpRE7EZnApcCbrGh7/HCIOuNT6IH7ONVyhrncoxejHPyJgRn3Dnj
# DATA bifjrqCU4zSznGbWBay6jabjdWlpvSuCTVSx1VxeORG4mmdkn5tWbLwJkXvlWdCZq5P+mt6JoRXH9W1QTRdPGS6zsywnsE4ZORqx
# DATA R5sBCFgr5tHtL+BiOkSfJp8O1AVlUcu3kvxht7i67Sd+KSjVPqNBUcdog6S8cqrRu97lT1xl8whic4vpW7OHVgjAASMbTqYebyXZ
# DATA Ah6ui+EN7mHhzhVQ8EYxeePDyqrO86sjjymPyEspG2mdxNnCCJzNpNWUlITZfw6Pw3vSxSo1MxBWtBsUzUTlA+u9nUzyWmiimhUC
# DATA 0mK75JQ+Fg2YED0TRNJoqRyhprlD4UoEuOjpE5zu4qGTNacs91/FM8WFEZFs5EVvvlAUplE8xkXeaATBKojEMe0C2l2pjkqhImRT
# DATA EdtMzqYWUlp51ynmlnqF37gO1ZzP1JzzZedfDAs1G2aciepM1J1MVNsWcQaqM1C3Gp5PW+z1g1wjmWCgm8fjDMp0T5ZJWQC1ZFEA
# DATA JXXe21oGEQKLOL7D2UW/o6n0pzxWQ5eT1ULDI4oXtpxNlkYPckcFV46uiY2QoKgWQNBRDAJqrNTuI9a3ROexxlunThyvsVRljwIq
# DATA GH9SdCBlyegfM+PKXGHpCSDnIw5HxU723JhuaTOryGx8YOiPfM7bldYdpku0n1oxGbFzAKMjOka5L95mYaJFal/y5rssHVvBOJqv
# DATA W0KO0viI0/4Wf9piu+bZ4LKTwDZYFM18k9mYK2PsrpbGegkAu86NCwLYHz7aTGCXjBUCOyZxkWakK6f9UpPYP8aWUUp5skhluxfX
# DATA wAlrpyohXcyBQObUK9AxNmGE2EDhdRdk6CrF1LhX8d6KWWB1wUK73jhOefYoe12wXYkporwJRK5xa+WVYSExAEFEr0sUn+2J0faF
# DATA GnTBDP6Pv/3D5hzO1UbJaJZ0TSIR/oVfNe7Fc4O8518y+hJr35JRLVqq05k+dT+n2pawji8Or85jsc/vDvhQOM0Nxt34aAHuo3L9
# DATA lnR3J6gooT+GZOyzhG/c599kwn4VOXrJujpOd6urH4RjqQqQss6yTmoLpjhQsJV9vqJqC53qUTQHEkt2N5mnPcZ4oPdi0McSaFmh
# DATA dU2gDIgGQdYfRYd6TyoKtUHBNJCnX/3+y4Uqn7DOOPaUis8X0SLS+fceZnCYtNEEOlNiPgljdubwBXXcPAIA+i1pkLwmIRUnzSoq
# DATA B4ysH+BoAecnZeAELiQOaC5PAdMbgaJIQyUK7UqqnunaL5iR726pe2qQkDwsrlB68yQ8pnHzhNKgM/MjdZRgqASyQ6mWCdkwUT9V
# DATA RgH1cpM5g+MQFuwSmZ9QQ56YnkH1qmPqNVKeS8aQeLSWVTO43DxWcu4RzX+1Cjdsv6earx/vmq8fM4HPWq7C+casdavlsCQ6wn5w
# DATA OSBCCUnVkIHRJlOvN5LnKfsqMsswGgw4h+1+IOymLF5NMzR278g9qjqjNxWrL0Zn+1PZzVrI0LyRIHsWbSPBXJHsIbtW7y7UEzt2
# DATA tqhdf9QR9YZT6GeF8JdSSeqCeCkW3myMHpVEZBP0/vH027O/Pv3q9N9Ovzn7Dbh3Zz8HEo/+++3pb89+LWi8351+efbF6WP8Pf3m
# DATA 9PHZb1aJenY4zMr7OdP48Oy3Z7/CU6df00Xm7Ql6j/7+0aNbvjr7W3ruT2e/AE4PMegm0UnZoPe+Pvsl/f0Nfmbi3h8dWu958NZI
# DATA TbN58zLlvB+jlU5kWzCIDT8yvhlRvoc5RhZDH0o/bCnI+gZ+v6+3kyRRL54pmytdoD/i1j6eslj/VpLemxIvqwE5mJ7tpUHu3DRH
# DATA b7VMrg+lJ1UnW0n8SKqSSJ4Ub0ZPZK05RifXQsvmHdUzdeiCskImjHjbOJosHE9vhzK7cqSemPXcl3PXAy+z+M26ZEDo3k3see7G
# DATA Ps66Jaqu0xMF9dGEc9ZZE/QvHzpAocXjMc7oACZEhW1gxBeqf1swwMVG9bQQe+cnwjH23Dj/hOO8Rupdanh/SRZgbmRov4aRfaeB
# DATA /SLj+s0M61IlizlgofWeZtO5DpJeMal6UURcqiHLTRZGxNQeEhH/lTGxJFAsWZyVNVZRsjiO5tMZPxOlfKB9SubSfDjtp7tg8j5C
# DATA HsoyVjFGlL3wEPDGXUr+OMYGkylZZdizJQN9Vl3onWG6SAAGC1lglDKZ/fkl7bZPIrQfTtGSS0Z0cIQECMcKk+p0ZUjDkeC+enBW
# DATA a56Zo+E5Gp6j4V0jDW+X0WOnucquxu6N2u2XMduvwmp3VDxHxXNUPEfFc1Q8R8VzVDxHxXNUPEfFc1Q8R8VzVDxHxXNUPEfFc1Q8
# DATA R8VzVDxHxXNUPEfFc1Q8R8VzVDxHxXNUPEfFe2aoeI1m0K21LkvFGww6Uf85ouIVV553AuPlqG+1jkWNq1Vrhvrmt1p5btyg1+6o
# DATA vKEIxjSymiBqWRD1ejUrm0Boe3J4KujkwmvVg16tt1JQQcP3giAYBq3qsV+vf15ueh2/7NcaXiegP9VyG1/KnWBNya2i+RoBhdao
# DATA DuvNz1str+WX61QP/Po51DkT2AomLmitzYC2Re6jyFuVs9bIMqCWe+936r2gWauuRLnWrHp+w/+8TGmtU20pt/xxo05x/7wcdPSV
# DATA SyfADy4BuuNWoUF30sAs0F2rXqvV6zuA7vqDZh50F/Y7vXoGums1G51mw4Du+q1etWuB7lp+za+3bgB0hyZV3m5veDy8WLcW+XDf
# DATA j6gXiMOSBFxYzFtBxdV4wSxbLssHreyWFSeVzqEVR2TB32+Htc4Df6FB1WPfW5UNJ/WMWgJbm3TjVl2NpDHL8wg5Fbag69ZvFSgS
# DATA 7VYxa2tzxgx8evWruo0Gt0MtuC5TxKHdHNrNod0c2s2h3RzazaHdHNrNod0c2s2h3Rza7SVDu9kwN0k2H9i6LSC1Pk65vbL/PfnG
# DATA S46M5VLIs+k8HMn9aFGvvh/OhxWeSe7xxf1XKQdwHJXeo5xoM2jMLGZ8+17uHbfkG/2Yci8yn76D7Xh7vh3KJ3KYzAqk+M5CMPzs
# DATA ypEzTRCTKaA50uEOUbtD1OsOUReO+bjj1O449UWPU28Rvr2uY9bSCtgOhl67rLKaY9ZPUcjjJqgLfXU8W9UMfPX2jvaVpK1udhN2
# DATA YGQC8OqprG9S3zNmQZ7FMI5ZgK6hsA3s+5dFJ2yx4LWoir9Z+FbGU0gxm2ENxYBD1ZL/50RXP2/iay6YCPvNdRFuWxEOdo8vD6qg
# DATA tHE8OJp05ZxIqocy3V71PceBWImhb8WwbUcwH72NvIc3VYuKjGjQ84t7eJOtPB7GGOCFyYk+kPzuACqb6EP4GH7KAx3aXkpmyazE
# DATA Pk1qpSN4/UdLD0qaqGQxeHliFIm3XuhcUuv43Dg1QxVin4KgAGHmDHWAvSmMHhWSPg7O/AmuyVE6x7o7T6lYgmnMFrElAoDT4KzA
# DATA yMuofZwk82Tt5tAWA4DJht4vnY4j3RG9R7OXY8yQhgzA4Pbdw+5glSBEO+trzgc0vDgHix0k1lmy2y1ZZ7e+4HbrRaGwT10eiBfM
# DATA rYXgVaNvlJMEZOpPyqLbin/Q5WOkMEW2MlSfuqrQc6LAcR3Y1BUFpKsmp65Rk1oPT91NCbFQ/5DVNk2BRaTfSJBWNayzanumIM17
# DATA evREaJEKnErzU9kWizDP6i9zki6hh40Si7Gyz1DB6EMaKUMJgUlNyhsoCp38Dt9gjJKiBDfH+SMWe5UoR5TFOsbvmolazHNAiqro
# DATA Gc3jpMTK7Bwbrcqes9C04r2ND2CDFEGRFYAjGFui/SEW5rbH+h6gKyrWvE0p6uuIv60lrvo0u0VsKAmceyWe8pW8JTbLiqoTeoz5
# DATA 9CiCilXFs4zqKSuLjj0GFSjqy6bo6heuxvglErCx+yRnaTpLc52lmRunnMfUeUzPM1CfvjClxCBVyorJdDpmlTpuEJk85WgkTWWt
# DATA SGJF1fOSOCtKMhhBdw7NCOvTTAVjz4onq3eqXfEy4sUoYO+wlaDUHaVNquVGDhM934yxm3ABhyNsYBCBbAcF2wUKJhaXbVptutP4
# DATA uZnuor9svl+rdHKuqs+b79Yynnnz49nHiGX5d0GOi3/gNzejXHRhCMrlh5OIOpMZuxbLOLKoLUOsb/gN78heyQjqVbqg3IifRIpA
# DATA RlMQbJUbLUtkt2Pvb5fqxQBf5xgvETL2kKRY85BTHSn3EDC2TsJ0KFqq2kKnS6NRehUcnBvJv49Pppx/fRqnZvncq1XzuVdvW7l3
# DATA jxdqkGzua1UmQbEUQOc5y1GKNKbcJX7hUQR8ETbreuoQrgiVXkFu5drgxTOssTnDrAYtefZ96lMpdu8kPJWdyQQmy7egUOtqrYaV
# DATA b3OYUrxMxoZTPFnMMeRAtHSUn1jxiMGwHqp5NLtSFDwzCTvGjsbRM5B3zQvk3ZuoAonISmTrg7nsK1S7WlAtZF+Jp9Jsoh5JUaQ0
# DATA TxWlVBD7pDViP3o/CU+wlVcvDbDebLY08CR5ZvfhF8yy9zfnVzYaKITf9H6orWudSe8wp0K4EUD3Cb3wmGwOY6aThXufGt5IoZ36
# DATA rDo8nvaZ5OcNsQ7sfSRCwcy0whWzfGJWZVIa6CnXWZMXLfoqss0ezC5c04LNGZcNjJJxxjGQN9B0Ht7DVeV1mXh+m2pYX+dV6NWa
# DATA vGeIKiq2BbILgaZLyhEjthtj5LmuTb2jRaz4XsyNVd4bNht5y/mzivB6URwSGcZrEM8hMWtzvP7f08dnvzj95vQrMLYee6e/P/3d
# DATA 6ePTfzn9itFbX60Cu/4n/fTb02/B2Dr7b7jFEyTX6Z9O/0A/fX3287NflxAOhUlhfUO//Zt39iv8VKY7HtPvv+A3PT79ht781dkX
# DATA jAcDsksRwH5BX/+NAqSfHLPreXCpZFA/dJljmwckfUgawwdKTVLjApNFb87q99KhUIZFc4EvHmP6F4/FBSntFi7UAU6fgwMAhRJ+
# DATA ChxG3ojK2z17SiN/Go62Yrzexsp4P1yamDqOl+1rUR3ETYO81pTK9ZG8VC3MlozuqWo5iimeybJ4v9RGffO7uUp6lTAvuAxVTEQL
# DATA X3bm///svWuTG8eZ7zmv9SnKdji62wRAFO4g1dShqOuMLjwkZe2spGUUgEKjRAAFoYButmVFSNbMmZkYx/HG7kRsxMTZndg4L/bN
# DATA vuDY1rEsW/KL/QLorzCfZJ//82RmZeHW6CubZMomCRSqsvKeTz6Z+f+FOl4O6LVZ0Z070+t+mIIOUhbEGJBU3WUZKgeXnJegt8Fe
# DATA IJERZqiCOUUMz88hvha8t6KOnh1T7ybTa3FOqZQukL2Or4yr7ZnFVva00F7Hp8KhvZw5cP7mgKZ9nc4KeCFWWy7LArgIA2Cj8f+E
# DATA w//ljP5SMRdywYJ+XbFGdREcsIXkA2qKtaGEOe/rU5bjGgjVK07CfDrfnqitEbwFgkVComBs3qSD4pTLghOKU7kONiKDPWBfL/xB
# DATA 2ICTwPUWjoN+TllyNKBFnSmKL+xwMcJYG1MN4TXkTop54ghrU8DsGIF5QIGKywPOKWrjcM1EwzxlMYPYPbIuJtEw1I4qXj5D6FiG
# DATA htmSE5uFXix2iAFBOUqYo4Q5StjFUcI2HHI2mgNtajpf7jTgNLOA85gEOFKYI4U5UpgjhTlSmCOFOVKYI4U5UpgjhTlSmCOFOVKY
# DATA I4U5UpgjhTlSmCOFOVKYI4U5UpgjhTlSmCOFOVKYI4U5UpgjhV0ZUlilVe7wz6cihdW71W7rGSKFLSw9b4QKs/PFr3plv9Gr1ppz
# DATA tKka9Y6NcBltqtyQHOIykjKosCKlkLJ8P6PUM192Jd8uvFom/807M6FXm/4Fht6spYFXmpnAJVVp4H65ZkPAMoE3u41WqzsfeK3a
# DATA PPfQM6C3irDYBFLm11LQW7WRCSCsBkGjvNAs6HHP9xv7lWq/1PD8+jEEstV1on4KABk3Ng0gk3abAZBVg2ZtAwBZ5goAZNVOu1tM
# DATA AWS1djVsFA2ArN1tlzqhBSCrVtrN5oUDyHQDXQufKvhVTSHL3G9GR71AUN2ENpYNQvPG0n5c59SCI9N6tIVFmSXPbLosUKgpC6Rk
# DATA Ox5KhSVrwj4bRJk3ZzwKYhngOZ6/GG+SXyU7ASbVEo9kyXgkJVPml1mWLPRVF15QuqnnWtR7+6ldMhf9Bttzy7hozWYzS0PDKvNq
# DATA Slmm3HJzZbHG2sneOOd7MO5DhyFzGDKHIXMYMochcxgyhyFzGDKHIXMYMochcxiyFwxDhrpAoXT6YS7kZaLObjHHTnf+NCKzO0x2
# DATA P/okB4fqfrjLFmwOHe1d/LSLKnnTVGg+XQbraLy983nU3ZaHdj7XQVMLhQkSDNthYUgW6k5eveqmHfxNVnXWBze2JXo7N9EVfLz1
# DATA ID3G1hGc2BfWHAf7CPX7pRRx7GPNe5F+eoqSykoeNDEeb6veCvrEkn5KwLBzbXekdu8nP4Nhd5PSh8Bfpt92Puend0c3+UwGxYl+
# DATA /BFfo3gsTU0mwSbrb5oMvym1DhN6bvRpDaM8f0PpO1PeKyScPvljlJ+9BzgklT1/OaboM8GD8iOKJfvElr/5xerXMemtHUb97W1K
# DATA ah5p3rnOpi0gbypLKCaUZFMvqCFx6gvsxt35PK0w1mWJu30fZZzNxUtrkIolclVySI0FO5+nGYaiQ3FGlI3Ry4qcx5JuSGd07Zq+
# DATA uTCakmnyuYr5DbkTp+zovhxHhCbWH+LU3X98+S/qTCOwedE1f4e6GIrEQvB5f2dN2DgeaYd9D8clefljMfQv0rrwhaojPJnUbXKx
# DATA KqsHbmZq/02pZ7uYweqqZ92QK1WL2RY1ng5FSlgIfVwduJXRhVfWGbhpm1dPjXGG9LinuHzt7sKq+WkOzPUz65rEPaispu1BJQpR
# DATA 0Ukyc8Al0eIzKFGf5kOmT9U10DwmY8VOJtIU7EE0pOniskCxkkYPhXOZ5JgxTmfilDoTTl/i+deXOClJ5iroTvDKSsZfvx4n8y4O
# DATA wYPIAfFVfXA62MOrJvEgHtPMbC1T5iqKVjw7R7gvgjSzqLFx3qiZZSImp2TNeJklIqnSvMJ2yy9qaWDBbBo5MXqZugUCnlJPUpEP
# DATA W+j9EVllOXE9iZY9Im8sb1nNi0eYRQKuJ6yH3nQ8YamvSL13RCP/UPQTYiX1YUTs1wh9HKc8+hwd0c80HGdCORNqQxNqrn91ol1O
# DATA tMsaflcaX1dBzOvVaQSmVla2ykh5vSm6UHZTwsgzCmM0tINenBmhBCGgB7CCdxsiNig61tQJZC6s4GPhI2qOQT/qQvEGottwPoiE
# DATA 1DAMOxozdlJ+iomoAj4oOW1Iq+eWKGk5eMom8JRBLEXHevfq8zogypjdaCKBL59X343dPsLNvsOfVt+pzR3FF+LPzwI6xc69E6rk
# DATA N2A4rtbJT8siw7Jgr54Wx+dZUTqyYfwax9O9XtoYPmXYO0t4aFzSdEjGI2tRpRum0Z7344i1rdpsHnr6BD2sximLzY1YvhfGJsVh
# DATA L5ycB2XgDPlXPVn+vRYmjzx2tltoAWjjKriTSS9LxokrPGGeoW06HAT9R5RXWj6Qw8Nt0z4w3Yxq9MIhlwGLt+EUhNeZjrW4Lg1S
# DATA 58O0SJvhSeEMpfX5lrZqybdXaYyXfX/M1JlGpvYp24rqXBiuFDLE6tEQLAvJS5amk8WERNG7wmRS8P6GgRhhuzeMPpuGRkGRKilN
# DATA 6MBKmPQw7egFXBORrxNVcc8hN9Nu6qR5eUwd1L2e5OSHVHdYBVFLNRsMqckkSiNXIbZQFWrUIOHJwm0/ghTknCmrci9g2UWF/OuH
# DATA apLJ2a405Iyodzc7DD+tFlw7WQt+NeizHaGmCqHNooFxwBmSTEeYgFECg3HrUM0N2qKzKDudCx6v1CB3WY58rNhulGvdMISIIqZa
# DATA ZFGEyShsR0yEFfXL8SHrGZpJ+DA8OI8ctMe+k1bA4vosTIdSBVtB5Rqbi5qCS9OuAXdt6OwVqcdMw9oBqDyUUQdkYMNUxw4Kr0cW
# DATA IeoXsoxVQFn4kCo1dCD3sVVM7bG5slCV58i1kQbh/BrOr7GhXyNb05xbw7k1TrkmtNIFcmEa5arKZuivMMWpmhvvxlNnZazzbjCT
# DATA cSXHnjd68zIHdn+rk4v6mpn08q4Ge+Q0V/Ssl3MpPR+JnSH0Le52xTQIOmIXZBwSvKuFfmYbyfQ622p7yo7yi+gWPuQN/XiFREo9
# DATA bXpG/d3M88tyfBPDwJiMezJe+MwdLg6Cx3JHUc7JhSM+mrfad8KbZDglVpluHFX1tImq/m6iWjo2qn5j46jKth9Elj8dFzd9exo7
# DATA c8XEr7Iser4VvdKa2KlVQePPknMBPP0Db+8671MckIktN7L5MR7celmkFdIsxLEQuw6mlzJ1bkSD+0SO416XINKKbHwzVvswl1Y4
# DATA cMQkoslgxzK1Mwr/f0u2aVtPUGli3sUoaUA6MmU4CGh4B2xnRI+SgYYZmKICpbNYDaRUdEI12RJKqtn7ayEtMSTH/TzDLHnHFr2l
# DATA Ax5mLDRReFFyXif6xS8iDCnsXhlOEwjyJ4dk+8aDJPWi2jHrhf3RMQvHc6WaLh7bftV0GVjyX/Zs0eN38SEt8VMFJlu5pFGGE6v6
# DATA iA3LJfZiWOUW63A6JpuYTDqbdvjfGF74DWiDWQbh0a/x9yLt8F9nT5hH+KfZD7PfeUd/d/T17PvZd0f/hZ78gT4pbiEzDkEslMA5
# DATA ZI+BiE+AUTz6km747dE/0UPf4bYfZr+ncPSTv5v9AFzit4xBpCAd8/BZmGGY6pVOLLjCg3iCHKVncspfyR2ORmKwcJKhO0uEySK6
# DATA S6UoNAIYVobgQT2pNnpGUdim2fg6uOE9vY2BBgBGqzm0oTWZ0AV22XDDhVK5OLShqiP6NnA2NHGHf1m4H9tXrA73ftxVe1rOHW3I
# DATA EciADaOEK7vDGm5WbOeONXz98aiPXibQzpBB3Jn2A5DX4wlr9hS8D9H3c9+V7vPixS9sjKdnzf4nisN0wD1lItug4EKJJ4FeywqG
# DATA go5ZABoeXwVXWy3zLetp4QyPT4PDGbqR/gwjveYWnmaAfzE8hZc2uJ//2L7R0H7Ckf1yBnaplnN5YDELn1bLuQg44VwqsQIAEpDi
# DATA /EVtK7H6nON8ggJxaSqoHGhrehN1guLhzdeyrVhLdMNKGrJXdD7fNiQSGi9rGrtkErd5xZHHY42KY34c15IOzbWHiYl+OB3HXjBg
# DATA /BsP+SGZDVE7wtJ4xibIWADhYxwsRuCdEN4otaNarRWS9UDF+W4YJIgQ23btCVwxYiSyV0codbK2roq6NT2U+uVohY5W6GiFF0Ur
# DATA 3HCo2Whqs6llfJk2/mlM/POw8B2r0LEKHavQsQodq9CxCh2r0LEKHavQsQodq9CxCh2r0LEKHavQsQodq9CxCh2r0LEKHavQsQod
# DATA q9CxCh2r0LEKHavQsQqvDKuw6lcq1fYpWYVhp+uH9WeIVTi38HxiUmHV98p+cT/fbH7m1/Plulev0t+9crX0WaXplbxaySvX95vN
# DATA TC61/Va53Z3H2FFYtaUYu8oC2VBO+gnAr5kF+FXL/hzBr9JIy1qOraUEv7ARBu1FcKLFB2xUM8GXys1s8M3yytBNMjOhV4rVNaFX
# DATA TxW6XSIN36tU6vuV5oC61nyluV9pbpzT/iKMsO57Vb/eq1Wrc6G0q+1Wq70URXly7KC0G40dlCZoYQdrnWqj3jkWOxh0W91aBjvY
# DATA ob87JQs72KlV61WDHWy125VWxcIOlqqVRvnCsYNmmxqE//c2mq+v4faJfest2EXaHJ97mxko1dTrzZC6myjISfyWAgyraiWutEDr
# DATA w8Liwgvm3O620agLJDvvJnPP82EHeDX5Y4fJ1unGOVTVphMyRYzcbFC3gnlDxcIGZiNrby7QI7pa9iou8/bKYko2aSX4Pvkv9cee
# DATA ca8nDs5la24+T9aYLWuTzPaEAw464KADDjrgoAMOOuCgAw464KADDjrgoAMOOuDgCwYctPlukmzxYggpjY+KI/o7P2sUr5WKOZpZ
# DATA qp8OuAh3ZMqmMV+vyyEZPuiGRnaNfwWXrj1AwKH3//0fXrOIb50wHBU+pv+GoK1RuLd2i698vPUha6nzOTpeqEEg9KMEUeApD0VY
# DATA wjKHbxAXr3WIe5mOF7QShLhjnsInftfb9lE2SZ0XJhP4kcMb3n/86v9FZBbSvl0uFa/JVRb3RNeAIDXKzCHE3Nnu4852uzPdz/uZ
# DATA 7pOSwq7CWe85F9t6TNg7aBrmiYL3Lqq9re2yFA72VE+HPztHIy+CAjZ/mP28GWCLkgCnJYBl/bX6rP47TO2SiiCv6YZG1+Y1uB4D
# DATA rxPTD8kBn9G+CyckqhZLAfWCaFzw7kcTdj9pwXepgCJcPh3J8WRVuJnj+0EqZTSCaGPc5bPIqWjOnMLNQjk/CmEqB0ZuBzbR5Svd
# DATA PKVTsFYLcsaQM4bmjaGFHtWJ3jjRm+PMqKshhnNX6isTLTqxwV98GreMIs49o91AzTDaGyryl9JQU/jIMQ0LbYhbdHGzKEkkAfCr
# DATA cI9qPA5vyGf5DtGhgRuyb2u3LNFM2Rj89QCqM/CPpUo2Ng+GfRei2uFwX5vhvigp0CdRSZ9wq1kN+2K3o8hC88fV9/L2XO5ZHvCn
# DATA ZwHeZeXFCbkr99fwk3SuCnHlDloFla7YVgJceXAQi1hTPIVgTAA5FoGsDNBStEQianjAXiiRZRLzkMa1fXiRfwF5lvEgq14kKkVk
# DATA +8XpeBdAEIZqRyAa9V02lPWZU2k0anawXNh5UQDaLLyJTZIm0OSYlnLA2IAFZc4YesAShD4b/+rUJXdv45K7JwfMxUrXRfcObBF0
# DATA hAGzAag49pT6d8Kkr3DE6jiKJZRFh6H4WNJH1L6pCGSSelvzGeExVPuiuDfthxMFFhiruCSjeHL2Isuk7PLKLO1NTlhm76+jlal+
# DATA ScrsfQgQIR9bMUXIBkSxNJFeR9GCZnvCyKLcpU4cF+MuWSOGp9UND0RzSg9uE5GEx52yuMMlfcD0N2aumEbHpd+aJodnL61smp6B
# DATA 4npv4+J6LwC4nRczqK9PeVRJT7T0TWOgXm8P/vBH4aFY+60AClpeLx5Iw8LkYMihsUbd0KOCGoMWBlQOeFXsgO9GjwUfx9CEtDDn
# DATA hd/OXmjZlF1aoaWj8AnL7MHqMtPjueoVRTkQ19LyEn8E9uFjGKAmlAgrsC+OGJZHbqtxgr1x3m0u3y7ju6gTgggZxj2xPHFsyhtN
# DATA +fAciycMgXY5h34vjfvVL5HSpiXyXqiU6zB8TNRPinAp54NCPcBIcxJrQ4T6Yo+Pd6EFHIogoYABVavh/o1n1ggAZjcPZVGijRSU
# DATA rujfnUObWUzIqYrpcglzZ8KYvAh+NisI52hzjrZ5R5tdpZyPzfnYTrnYuNInd0GC0zIll5keRkBUbtiYxsX2FKEGF0Sey3iy9N4T
# DATA 2Pu8yRrLTw3eN8MzYfX7MaCzNBTTXVmXUmrccaiz2oYctgPtLTPgLp4XqF172+3BsYA7CSAF3KnvFuBuKTbOl8saHFfcGHInu3ng
# DATA LsQHYYwJBRkqxZxXcw5E9UDqPdQhLPjs6kXGfmFbu3eAhUzeX1Qvrvby+T4/8iB8jJ6oYz1Fv6x5rMKPvUV3H9rPVIpr3IQrEXXa
# DATA NMVuWrLUJs8upM523R30KBTvU7I8h+FhwZZ8VrrO0gnAIXQQez63tGCsYHF6w9qIpknKdMeqM3UWFCdMr3jgpqCNO14cGty3iMde
# DATA ufu1uja/WG078xhwSQVWLhW53lktnPqoqYZfqj257WxNhd60kmGnULQKe44s/MfS9Q0pjn2ZKrJq9mg6BuhdFrbjhPVTLYHsDSBy
# DATA z4nxnCLkqBcJ2+OgO7EQcu/qa/mjv5/9cPTV0a8AkZv9bhEd929L8W/05Rt66uujL4++wmWP/vmGLv6W/34CcBxd+W725OgfDBLu
# DATA 29k3SiEdCl8jaKfSkO0wcVfe1GfLPPBMnfH+OtgPvNc7kZzFEtF7ta+EZ7/dcRQOO9SB8LeDeNzvGOsfnu/pSHyncCWI66x/yHTd
# DATA GC5toYiy0yBdoFA9D54KH1ND66xFyL0KAQ3WmvD4b+FJOI5cOiMwncJlc+SWF83FweR6FB0mF6Rwaq6v+vpxMLk7gUiCXwRQjjdf
# DATA ke1I/9KYIK4rjOZoMA4ot1nRnTtQTvIsYDNniM5N5lVmOqUNGzWZGkgHRZaLrii8wEfDG/pdtrb3pgE1iklIfdtrUfIoB+uHnr5z
# DATA 9wMvGYWKlIHj75Q2pQozZRsIrsXJBrS55XV0tYmztA1eFezc8sQ49JyzHi7IetBYulMbDS+EC/HyDIYLshc2MhdOaC1cnrEglXRZ
# DATA ZhhD4Wo2tIug2FnZANAcFok74QgcKjJlzEBtcohn8yuypR0PBlN011jAexsziDY7LFhSJKF8aYf2iD8O2UEh3j9kWKI229NIT0XG
# DATA 17vRmE/RJsnGhDuAtBLlm9UwMcqQfbIIx+LnUL92aa4c8QEH3hH0bvwpjWgeJ69NGRh3JwXvno63HFBQsLB5J/CC3SJnBTSCzGha
# DATA MMkM+QFdHEgH9yiTo7Z4jzntQ3HX8F7OcMgcHZyQR+sCiExVCcpVx7xzzDvHvLtA5t2Go9epDnatM8svfaZxHh7V084zHADPAfAc
# DATA AM8B8BwAzwHwHADPAfAcAM8B8BwAzwHwHADPAfAcAM8B8BwAzwHwHADPAfAcAM8B8BwAzwHwHADPAfAcAM8B8K4MAK/klzvl0ukB
# DATA eOVnCoC3bAV6IwqexYsrpTg6OY2W5nt9TqG02shkV6XarFfDObJaqUQFUFlDVrNe3Tz1qxulVqlWPv2rS7VTv7rcqLcqndO/ulw+
# DATA 9atrpWa5Uj/9qyvFp1bWlfpTK+tq5amVdc1/amWdadfNxmVmeKZdn+zVZ83wTLs+2avPmuGZdn2yV5+5cRWfWlln2vXllnWmXV9u
# DATA WWfa9eWWtd2uS9XaZWa43a5P+OqzZrjdrk/46rNmuN2uT/jqMzeu4lMra7tdX3JZ2+36ksvabteXXNZ2uy77lUs1FZqnfvVZM9xu
# DATA 1yd89Vkz3G7XJ3z1mRtX8amVtd2uL7ms7XZ9yWVtt+tLKWvb9VAqeuV6qVetFffr1bfoa9bpUG/VqpX20scqlTo/Vq4tPlaBo6N+
# DATA EnNMTUAsuLxfywTpN8rl0mJMqsWqV6pWe6XioFz1ir1ScS43WtWw2qovRbI3TkVTL6c0dfHnWDT1RjEIq7UsTd1vlv1SNUNTn+Or
# DATA g6beCpvtbkpTr5ZqtUrL0NSDZqsbFFOaesWvtkvFC6epszM43+JN+sbTKYvtGoueelsb4rC2n5kHopuluGXLbnqjRp03aGJ7JjPR
# DATA F3c71uBnldfwQbDNtmXUrG0ZK4HuVqjrWetSXMppWTXLLrpG8LGEXtCJD2406Uf8KXqqFL8o0KsGcIGtWIItLQS3Pg/TAD211VTv
# DATA X5NlK/PraMnuA7XWq2uYWQZQe0FTT3du7kRBdnm7uBq2bpfUGnf4srrGTm72qzuouoOqO6i6g6o7qLqDqjuouoOqO6i6g6o7qLqD
# DATA qr9gUPXUYlTaDds7xr6jVHv3RPsjFf64KcQq7rLZVu4fMq5cREXyg7gT7gq6gi7KNls06vSaiEzkYYPslqrVWpWvYpYnsmnJrmaj
# DATA 89RYIc7Vb2iUGpCOiMEFMYEw225DAo8GCjaS/lKTF8STDkLmwsQXVHNuG4WEhupwu5irVXZgHOGgyvb1jz5W/93Y/cmP8O+Yg/nk
# DATA +l6OytXitHPZeotweqgK7H6+Hwyjfj+4UcqN+lOa9ic3yjlIxt2ofvERR4WnsSYun2g8/f3p3l6YyLjIAmTevdvv3jDY+HYY9bfx
# DATA hmvz2fOzgt9gmvyb0asCrX+V5X9SHd65UCQAEcChST6C0Pz4USRQeb9Q0kGic1YsEYwKIngBTT0ROuQXqjoDTbwJ5PkmZC7rGiRK
# DATA QpBsUUB6zoRUQ5auvrLOnOIMjrorLNnPzUQDEmlz8rT0dFrJd25iZIHjak4jB2IfKgFQcrElbzjGMhD8OJcV6HA6dU6n7iQ6dXNi
# DATA Lk6xzinWLdH8Wc2yuCpKdt5ojHbKGlrZOBkpu9tZSbe9KaRxIcy0SrtNgS2G4M1G7UgFjfkdq7FqsSqm0c5L0mXRWgtydOa+XunW
# DATA XQxN1LXoiIs3XMtN/VzGbaWYlpKvYAPHTKgHBhCoGyzj5FlFf8IC9RJcAi1fT8Z8PdW9CbFYaE0ptTkgtjzrScZ5QtmK4hxCG5+S
# DATA EsG41hxCPvIXdzk64WNA1ETWCz2VeZhGqlVKfZzu15RdxHJ7qdKtGhp1+u8bQ8rThhQU64D3EaVimg8L9UTlUMQ6FgXv5xg5Fx5p
# DATA 96bQLdb6Y8pcKXg8acgMtIIHFgCqeGpzGapwalGQcQmFPum50ccyZiVChBlUTK8yZwmSdTlyW3XxkiOqV+fGYnJjEo8U24DrSjxm
# DATA NTmonyXTEUZobDmGnjPVtXbYsfr/SfBI4AqwCtmeweRrdKgKVQ8uwUFwmFpUMgBJ7OGr9h6E7MjUcWOwa2CZYgwitoccrlvRZF2y
# DATA +f1426cxZVoLg2HAdY7mDTrh78CD4lm2vVYFZBpUVi9QaKgs2kVRwsLWiEuOpeSCDnXhkSHbKEE5nQCRodPwJz3BSAXlNOuGAZ1B
# DATA 2sqMqcZUO23KqWygPqcfH7LXdx6yJspgz7/AWTrqOAPVGagnMVCdOfrimKMrzcwrLqxsL/AvIsz6GTtVWgz9PenxgARbRVmo6SOs
# DATA 16NQWFdVfvnZUhM9DuhgbeUQ3Bxvkbn1MnXQ8y1VH0fLbPJqFOc2eamjZkGfvy1rL4vHxKT1t2O4peSNh8O2jo5SX7r1/sIpM/bg
# DATA k82zQsjbepa/cLrmIGB6I43Wyn5V2Yw9rTzN+aONMTbYlos3K6tMywMzr2M6smxJw+CkwR72qJ4uGMxX1sDMmqOWg28OXzFfF16d
# DATA Rqj5i3rbUikWiF3HEj6G6sU5isg4JNMlaJHVrQAfc+0dp1+lKWgCcK986/5AgN+Um4aGzM2NtXwDRUTez85aWAYc1PdRGI/61EI/
# DATA 5HUP5EU6/2A1M0VcFJnkjE541nCcBKi4GvRmrMV5pDRHWZWejq6a/BljH7MHXZ6KmSYzDOyEkBknY0kwS1FdlSrtNRG7OyYjsj1Z
# DATA H7E7vN7gJbD4D3X01EWZSbMF7gWoSpxHyMmDMatmxwdDmrLRT9EAcui6si6NzR2Z7C3G5gUUKXbcZGfFn9aKn69yzs/s/MxnNuBX
# DATA Thcuzs9seOLzPA6DVbuSmK/L4C/rlV/64fXHI9m3w6vgZMqE8TTRvtZjeMZpMKbfsy4ZgG/jOACzvzHQ2Bj9H3I3iIhlAcb6hpSx
# DATA bKYJ81xhtcqO35TjfjWDWK3DyzSPP66+F6XOZhv77dcwihdTxmvpJnX4xogJZZhvvxm9eixi2gommwf6ooln5bhiqZ6AM82r/gr6
# DATA R1GVC9gTQu2VMmF9pM3jFnZaX0l508dFt7xpbHkjR9qBDahjoL5jLo7YnWOjxiedLGdcvpvY3fYSspj0Mo0d1Q2Y1K9rVDJ3EOOQ
# DATA 1yy0Z/rZBVSbtQLpgPvBdEjzISwIJJMso9qkvwM4DZtdvEZgUYbQs49BZgZCWnqZgncbl/cjsnfsRTK2hMLHbbWa4cl6hDrq0FXU
# DATA TGzwCARgc5hgwxrPOnjGJkYUr1UoQ2kcRIreBJZ0MJKeeq48UweK6h3TTSSZjLXcIwbJs8hFTotd8mgOx7SEw8QrbPMgJmZadeJQ
# DATA 8FFq5ueBE3WASkaZwcjQ9kThfcwodDwn+3mbNVnA7GkSteHliWILmT37b0dfz/5w9M+gWs/+dPTr2fezJ0e/8cDOph9+P/v26DeL
# DATA 9Ox/mf0w+zPd94+z749+Q3fP/kAP/4Xu/ero1zmPPv1AT/5u9sPRr0DRRtBC0v6K/v529i1ztL+kR/6dbgFJ+48e3QVe968p2G8p
# DATA 2Cd4evZbitYf+UkK4rf09/fAch996ejaV39CSJ1YPAjzIMsJIktzp7ivalMzBQivz8vAvFp+V40QgbZpc4IEY+cUmXGjfqh4YYp2
# DATA Rb3fWEPtmQ2WGq1rKdr38BD1QaFDZ2fme2n3cNnwbKtELo6YrWpVYs30+AJXzGT+7lYYpN31q/SFK2MrpLH+PFHZFC6zqyM9kqmt
# DATA FQuTuheUlb1BoZ07KftOL4ZOfQCIOY2pQ22/Ugaz20kRJbk3oXJb2AMuPl+yWKiT2g/7NxHXHm+TIvsusb1UQSK9od6ccpL6t9qC
# DATA SVvT02JfHxt5h712w/oZh3WNtz7ZaP5ieG4vcSQ/z4F8o3H8RMP4pYziUhNN0tPdvk+1qVwEoNqkUbaHrkoed97K48PlnJOdlJSG
# DATA PZbKCCY9SUMXGyF7smQrq880PQ+ETDvuHU56g7TArL2Qgc4NhSzGULwJkfq92DPRFfCuZi5zbIaxJ61mOZy34N3mH1mgOxEyMSs6
# DATA yxKW6lURUDKJR2Rt9RQFdxK0kGFywE6shzRVBpBN+dWOEtGn0FnahjPC8aUdX9rxpS+QL73RkLLRfGVDw/dybPfTmO7nYLk7kLQD
# DATA STuQtANJO5C0A0k7kLQDSTuQtANJO5C0A0k7kLQDSTuQtANJO5C0A0k7kLQDSTuQtANJO5C0A0k7kLQDSTuQtANJXxmQdKVUDqrV
# DATA U4Kku+VusVt9hkDSZsV5I3q0nR9wsVarvVqxtF8uF9+i77+Yz8ew2lyCt2p4fqPSq1Zq+w3grRrZx9p+p97x5x8b+JWqV6JHy8W8
# DATA X/dKZfrglRv5SsUr0//pt3q+4VXKHuBZfr7c4Gsl3F71yk2v7ONuXC56Ta/SyJd8+628EzLLtip3qkGtuIxttaRuVBGf+r5fmge0
# DATA tWotv9VeFkplAcZnU9LKWWSwhGsBvGpp9S1nSeZhUK23FmJYKtXOHsOSX05jWC2fcwybzXOIYaOWxrBeO98Yluuls8ewzE3igkq5
# DATA Qo3kzDGslEsXV8pVv3H2GFaL1Ysr5WrTP4cY1hvnXMonAenJIKRBejKeWSC9ZqXql5tZkN48No+vBPMgvW6nGVZTkF4tqIb1hgHp
# DATA teutDs3RDUivSdZxuXHhID3e/plfZ90XynN8ui+shxZZdBmXkN/Iznp0JrCNBZct5T02PW7nS51wbycT8hyh782QxvUoyEnc553f
# DATA ZXZ9y5I3w/nm1+9VyDxZ23RNraDNd/bnlq2kIxhPbzzKWO7GsYAjBtoXjo1h+RMuAVWWOaDZD2eFp7xgi3g+VZuypYHCsLwSdSyv
# DATA LN8OtfCKAmJNNqs1yycTVTcGu4TJKq62m6uhe2kJ5+wyWTOLWKxtKrlWNVLO7vWFw1MB1PqV06i0oE42H3UQQAcBdBBABwF0EEAH
# DATA AXQQQAcBdBBABwF0EEAHAXzBIICoC2qiuMvWaS7Aoc8cJHzHOZZhK96U/ODTYbtSW6LO/7KLH/OoLTc5EBGP2FXDm/pKcfuomCvl
# DATA Krka9ZFRd76HVLft7OjHzd03+XWmIm4PcxH4b0Pd7e2qJ6xeb+fmcG0uASCnR6w0fuo9Mko+3r31WL9BejK6ouzcx6o7o/9Ar7Pn
# DATA GCMcHdve+TyTkzf5ELC2FTlDd+ZSNdy9RQni45cwRnnejubH5+CQhIKc/FSYPwqaeyUFwdthcy47Df14S533Q0eR1spdGnVZQlZO
# DATA GVN9FAbePTl0jCSMqINlzJ1J2IQtXiD3fqTeviOW//KyOSYlk3hvr59JSS6ido5aJEniQD/C909MESigYrzLtVLb/kkbOo9I7k5u
# DATA L/PTmzSJoIod05AVUsYM24dSaPwaelvxFb9RvFEuF2/uFfboXhiLP8cNt9mo38aphZwKULah4/KOvjt8PIqHEGwL+veCwehBnH22
# DATA 6C8+e61QrCFClJAhFdH2HgLTX+RuKOlFQ17ZxJ3sgdqWT/Foe1mIdSomKcC7kpksmAi44zY+XPOZ2Rh3vQYXKSde//LTxk2ui7vW
# DATA RAYlnSsXsQInAEi4UWKua1+oOQkr42sEo64On6d1/6aqGl/oNsBT4Am2G3ER3r6zexANaWJV4FPlXC8fT375S3XxIGw9iib2T9Jb
# DATA 3NmZ9Gic9l4fj7l2y5F0a5xG+jiLpB788peYD96+QxEKDoKIZn+cfeinBxgnl1TmE7aieGQ1IukfpaHc/IJn+3aeSBlJnLPmxeLx
# DATA dRE9EgUeSB/KKe5W6IU0TdNtk/odM5Vd0tXx+bioT9O6TKeHIjOPyZC3Y8WSAlWlsCRIrPHTIyYo6znO2lek1Usw4lMzh2qdlo3T
# DATA slmmZZM9aO1EbZyozaaiNisFyC9K7OZ1rLvw6Aq1iWFoy7Zo4ZunJ6B2GSrjYgrQ5Qf44G2jOJLrg2g4nYTH6VjrZ03nZC4YyWWl
# DATA Gj4vCS17Q5QmdGmdhLU+5kvR5uO6UIw/RJfF+R2zcAaVDi+g9WSliYuTApD7sxlj1pOsnDA/slnKS9aSNzwFKvKd2YzQHpw0K8yt
# DATA adL5QX9O3Xr9u/zN3+VnsxkPlk70rtLm7ypl3sUPlk/0rvLm7ypn3sUPVk70rsrm76osSK3fqp7oXdXN31XNvIsfrJ3oXbXN31XL
# DATA vIsfrJ/oXfXN31Vf0H+/1TDv0voqpg2vVFe3p6/PgZi6HioE6aKViKzRhvq+R4JWwtEZmspJByYjJGYPwCbzJH0AqaVxpsuTEPyc
# DATA V855VR6O6qBohUMWUvWwg4CDFqDwwJDArIjRQLXcf+qhf2WYgSX7ZbztqaoUDVOYN2hFMAyCCFOsxpPrgW0gZf7siwk5aKubOq2f
# DATA OrmZ0vM5UzopiPWpy4Ly5q50n9dFIDwt+c1z5nba4qVLYZ0rcbKsIcgnD01LFS4KZMbXYGWvgDjqMyIWuKG8uZfuHNTGlXgt9XxZ
# DATA TuxQ7tBkGiqaUEkyhtZtpdAajFnkCo5RMobwNJlVZF8x/5TXXkSsdSTTeN7aBR1GzNN5V1MOD6iCSpUbeUJPhRT16R372IkoVKA9
# DATA sMlYfpJezowc6PJpMfST5yLMPtaMnNOOvUzJ9KdjKWWqpTOWnLG0zFjKdFXOzfzCu5lXGllPX1Nd13yqzgHLSh/CAzCk+3gzUqqx
# DATA PhqjaUIGeK6R7U1pfsyu5nGoNLAX5L2puRgFcEsZPFZTfK5Dc47ljNWwKKJu7qNxVTdjHpGodI2+MobNuNv1gv046vDq5zCOEnaJ
# DATA j7WmtnQHKXg8TZhWdCt492mI9roUmoioJ7xOKkeJMfj2JS4J719EIIdGC5x6lmkroUY/nYjhxjJyYH53NBEOMS547yqdbW8Qtcfx
# DATA qMcOGIWPC4M2u+XxPOUAdKvRfS33xKfunoBtjaFSg9eZcj+ciBmRpNLP/RgbWSag+coGvFHAUEOr29MAvYJ3G5lJQUejkQJvIwh2
# DATA yd30sLCNq4zeDuQuu8w9nJFAXzxE7mj0u6SbU+Ud0Nt4ZXxN8t4LYNcIt3gvNqrzuMrmFpUEzGIpYI2dp1KXSj6JB/F4HB8ofW+p
# DATA /rxKrouGq74nmTjEvs542oYGDGPQxXeVHuJN0yYMdwNNp6LCwKcoy+vS8wbL87NnDAs8C4CcPll0PAUJYS2KBaoU4WMMUhMewnpk
# DATA MtiGJbVJTBrY1EvENKTbuzihjqZgxkGpDsAhCiYAL3oUMnweNY+ycSCFxORpsiz3UJX7INFTZKZDDMxYU4pHyXwixZ46jhT0qtRz
# DATA XrlCfCRHJRem8x5hRJsHm8xGWqvXzWvHMYa5lV7ldU7k7EKJKYU1mZf6lfmVZ3ytL6+lX6RZmcZ3vq/h5RJpNCkLS5gF3IjO9228
# DATA YHKPS9ZU1gk6HasTRks537fy0gn2fa9umNkXXp/2z+iLf35nPynikt7WieNxYvMt/232w9HfA0h59M/MnfyKCZdfHv1m9j9AlJx9
# DATA O/tmEXD5b0ywBJ7yS2/2Hf5hmOV3s2+P/t5j9OWXR/9If74WwqUKmF7EWMvvKfBvZn/W9EoGY9Jt34Fy+c3RP9Fvf3QIy6s/b7sv
# DATA M61xDCOJTWEsGsXTvd6EGTkiM62G1340gbqGnCI2E7HpUNsuZEph1AsY3ioDPlswiczcgEGBWRjwGdS1/Mr7vOOC+sKo731KFiMb
# DATA UY5kmc7hdC9w2RjLpQVzcUBLrpeJNX/U1VSQR9mbUVnNrXdVzcXwdp40SzJWWUhBrWHKXhNqEiNHstygtM4dZHlbba3qU/M4zB8E
# DATA /UcpqYnMavB2gP9RyYKt2w5w3IhG2THk2RReJ+hghDDQqGEYkpGPBXiql4c8N1AUJJyfHy2QLI+peavNkmXN6WkRLY9JhONZujH+
# DATA LGO8hlmedmh/IVyzlzasX8yovtGgfpIx/RKGdKmXS3LADOhPsf1cBOFySVI9mofSJ2bPBWqZVJKLWOZ4nTNAtkdtjLNIMSd3WZR5
# DATA 47N6eBwLKFD6phbWzTm+AcdtmEHtbQK3zDi6ESWVDKP9ye5ubPXzDmiOjTVgUT5IhArofZCkJpSM/GS5YZd3l2IWwRAQNGE05LUl
# DATA Q7uEtRPJC5RnGIXGC1m3LTSk8q12QhojBxGZDQe9kGMReGya8Aa7buhol4526WiXF0i73GSI2WhKs5FNfNnm/Wms+zMb9w556ZCX
# DATA DnnpkJcOeemQlw556ZCXDnnpkJcOeemQlw556ZCXDnnpkJcOeemQlw556ZCXDnnpkJcOeemQlw556ZCXDnnpkJdXBnlZqlSCau20
# DATA yMtG2Gx1nyHk5ZKV55PCLyslr1KreZRvnl8u9v1i1fPrxXcq9YZXb/RLjZJXbsxxLene1iIOc+A3y16JMrrq5xv0d9Nr1vKVat73
# DATA 8yUKv/qLdys+hd2o9mvlvF+se42655fq+SrdUsmX6fXNfKmaL9fnyqQa1ludRT5gmaJd/8yvFvPVoldq+F5xUik3vOJ+vfFWpZwN
# DATA o9ZudOqlxTAaFa9aKX6WLxXr+QZFqlTJ+5QXFKMqYppv1I8ha5rILXD0/Ia8rh2NMVtqc/HXOBJem4vWl5o7FlBhJr6daqNSqZyC
# DATA lsf1V9PypClYtLxWrRqW/Q1oebVOmKHlhfVOtdlKaXnVbg22taHllVuVRiml5TXqFd8PL5yWx9U+v94wYO/+nG+aigpnL7+wAtC2
# DATA QYadJolexLmpfF30/+EPtfCbx60hLDd2VsHfrFgeT+GzIXvy4Mkge5VFyF4azAkge9oBuTKP7JxWGaowdqr+2R6jEttpbAyYQWzF
# DATA NgI9dqsFruJq9l2arzk7q9aYE8fkhCHaOficg885+JyDzzn4nIPPOficg885+JyDzzn4nIPPvUDwOU4bTiPktc1DaXxl3YDGCCLJ
# DATA IZYbWtqfeoY+ht6gv3tru7/Ad1Ip3tEd2SsUzONPZFrzkYcPO9f62UrGNX+n8GkcDSmAj+k/8KFuGvPy4y197DyNS2HyGPn68dZr
# DATA CyfSVQDX8FmTou6YHQo6VA1+0mwlpxDuDlavOVjtDlS/IAeqT6oX/nQPWrNfMnWlLeKI+hktzL047uBsscd+QnPMlkkSCGSNzvbT
# DATA Pp/9LJxR5L/PWat92UHy81ZtX34uf6l++wbH5FM/rdEPD0WgDqWtZSdV5TAaMw9CikISD0IIwfDRWqlqfAJeud+YyCK6gdnz5enJ
# DATA 8RxkkMnWTBs7zxmhZwoPcNztwjGtDzSL7iECl6rGr5g/fH4SEfGFaiIHcoPUOnk6YjVP4zSred4ZVM6gWqJGl1YoJ1jjBGtOa0et
# DATA tNcuRsiG+3TdDMiSEu0K1sDoxZN4bxyMepao+FPTTTsHgCWNy68pGRpr9DqhZrEYAwjkHAWL1divB/NBMOLMscb8Zcq356Ja/CHL
# DATA e0vfSLURCino+S5AuPgN2Or8oqEXPqZ89JLhucsHs2jx28Nk2g8mol5+qJJ3gISOqBPvetTf9fsXIVs8ZU2liebOTFkDfK41nO97
# DATA q6I8DYnvjici9Hqco+HvfN/F9Me74ThhKSasVDHfXmRhmG2UDyIy4KcjapDhOatR19NOdM6CpuIMwIMVBogY3OcsET3HmkynZRJk
# DATA 1jFJD2mtIG9waMwP6W0MjjIFQNqK6mY5KFWUx+TArj+qCR2m6lMyoMmJo2SFtFQbgEWtK2XpUkEViMWlvPsQ+A6HHoNXhm0qKC0/
# DATA 1VXUA8r7nFHIilXvrCVNsfB0qLWSeEY0nrZaEMnncmEmMapJ3Gd8sYwDonE0nkLIy9OZZnS8lHszlBeYxe5A6aZuhnp8fqYflkHh
# DATA JiBuArIwAclamG4K4qYg2SnIyonF09bSVLwOZlr0ghHDhgPMMGxx7CRUuntaCnJOLJJRO1odUqGPQpnMWDqPE1sAEmNl/wD8pKng
# DATA QuYlHqXFTqkpU99FpbAfLlF63FRtk1M7uvUGL22m8W4dprMj5i63plG/Y7T4VGTY0bjoNlaHRy0AvUZvy2o/A6vwSVlYygLSP6bw
# DATA bHOFVQR6zIrhnk0WZ2X3Cg3dVlKyEHD1XrOFAFap+vyybIxQL7fuMD2r/dTLMfewqeGHNXiMsdRs1H1sW8bKkTt/O01Q1WGGN/nT
# DATA 6jvb/WjQ4ojiw+r7qGOOsSmL7nxdPqb3Xpe03ZrDlGtbU1bjbVMTI8oaQzNTutgMLM1enZFOLedg3DHTU978IBNVlY/ZfJgDc/FO
# DATA atMdyM4CmdhO+faK92hgkjEfb5OpUI4s37oXMaupEzJMiFprWbwEgziZ9A8V/BI/wUo0Uuy8ViO8rmg4kSEwFDlM7JJMerHSEw0E
# DATA eq7FYxkoPjRSs9RyeVqs3dtKCtODZaasQ3VQ63IzsHaCDPyQ5sR99t1H4zZNF9MsxByVOgaguOyOTs1y4CmhbuFTtUWHerI7vErA
# DATA tjHvrYTZPohbeIR6v1DqNBXFo0QWzRQFjMviPLLLaiUnzK/m2vwyTU4y7H1IflK72AtNVsGbwPdk88gguCQjC96HNGbmPFbJi8gI
# DATA O1T+JwURo+5cKHGyW0XcYZozT8MGY9zCznlklel4TphR9bUZpXoxyaa34McRcz4aWrWKX00V4oBimbAjJhj31eqp9s3AiYBtcAG0
# DATA amWli6fZ+Bnev73D1F8YYgkQe/KFnAvgGPd53A4hqcvoCr7pqbbJ6gna5DsA0aFPo3aXp0TnBXJlapt9mZqbUOtURlorb2GQHGJx
# DATA TxPh6BGy+UV6mPNTbJEEGC9rRv40K5hf2ryGvRNTEdMY2Q8P2U2Q1rE+/ZJaOMq7Kw4/mt1SE2RPXGqsIUOoh2eHlV5EVYuiYm1B
# DATA HRgncmJVR8laERcUaITjqL0037IDseytswdic0Wy4dZ7sd4Fp5Wn2QRTu9PgFFElqSjROr8LxzHEnhcHRMoSG4UToHltlNh/F5CY
# DATA N/vD7InHWC/Qv/589F9mT2Z/nn27iBH7f2bfzL7Lz/4EANjRrwAg+wtwYUdf0fXfz76nv39Lf/8w+93sB+/oawkdQX8L6NiT2Z+O
# DATA fj377uhr+vc3eBNYZPRmCuMJhfBEg8n+PHviaGLPAAV6KCs/2MfTVir1KQV6FMYj5jcyYJ2Hdmp7YiB2Yiifs7cRA43lklZiuHwX
# DATA +uhUWJ3fQD1IJBLy7DxeSxV7E+YSs9uHhw4nZvtQVEdw2TSxbIFcLEYsGlpruK/rWqp/WWSJDSc4BGj6WHyVkS4cnydPLJgIoqAX
# DATA JDScwoIlSzfudh1ObNNSO3em2J2g38aqYygLYIcpoDoY8E57XgLp8zqJ18VUwmMuHMv9mVUOkHQHg5AnvxhLeB0x+kXI9A2vE4WT
# DATA JRixYyvdausk05aeHkPs2BQ4jpgb3c9jdNc8sRMP6i/EoshlDejnPJ5vvBhyotH8kgZzqZF2HqTbrZ5+07kIlJidVnEMqx0cvZie
# DATA w+JDNqFIgYmlLiwsEq1J+ttgsPdHiVCVOGmTIHmk9qogAtEQJ8dwjE9lyWYoMQCMZKjeB69LwZo6KdlJqo0M621tEwA+FWOjHWwC
# DATA rG1FZCAssQum0F2IJsvsAWUNMPgIdgBWr5JHFJiJRwTnONcmql997NLGHrLpZBxJmcXDdjgeJo4j5jhijiN2wRyxjUaaDU9gbGgc
# DATA X5qRfzrf4zmY+I4m5mhijibmaGKOJuZoYo4m5mhijibmaGKOJuZoYo4m5mhijibmaGKOJuZoYo4m5mhijibmaGKOJuZoYo4m5mhi
# DATA jibmaGJXhybWrpYWSVeb0sS63UrYeIZoYvay80kxYn617JWb9c/y5WLep/ypl/N+tdbPV4DV8j/z/XK+6vmVkucXS169lK97uAt3
# DATA +A1gwLJZ1+k2m/XuAmEMgK9KsemV6B2Vuldp5pt0oeQ1agiy6lWB8fJ8hN3E68rNbLDVWqPT6C4Bc5WLFpir1KwaMJdfzNaHVqVe
# DATA CZcEUK1YAZQtsldjsUpUlpHBSvWTPm/lS7lc98qUD6Wq18jTX74/KFV8yiMPmVvkLF6dELsU6c5Ktdqr1htzpDPzwALprHYKThm3
# DATA DMMp40ZmccqoHtXrwQacsqBbznDKuqVOvV2zOGXNWreecso6jXalVUk5ZaVGrVyrXzinbBROjqWUYXzR922A+bIcZWV2kxUavDyG
# DATA IW1nkQRmQtaYs8xMt1L9qVelP6UqOx0zaC7JUQlBRXgzp5pKlXGslcx0d+7tpQr7AtmNN2fbiOdpDcJLpyuXid+aITxzm3aBOWSX
# DATA Q3Y5ZJdDdjlkl0N2OWSXQ3Y5ZJdDdjlkl0N2vWDILmVxWByuTnCY7L4bTHqFbj+miQ3Mvo+3cBiLUv8zmDTX1TU+H4WL8pWmWTBU
# DATA qdWw9fnx1u0RTfAew0UZ9g8pN64h6GuUK92pyIXx8bCupXOlzlrxKhJIWUBq6cNcgTqcBQ0yBCnHbgI+pI0DKuYMluj9OcqWO3Z8
# DATA 0mPH7rjx83rc+DR4rStwDJndd9rftZ6yJQJWJt5Ljyov4WtdlcPLz9QZvosAbmWPW58zaWuuMpwWsWU5UtND5CqnUywI5BlFQF6p
# DATA rnB29cq33uAJPuvKaR06rj4QCh0qvTk5CGuqz0FAT7TiA5x2Dvemfcj3adm5AeRE4y7U8DvTMVfQYDzQ0vfqTDy/W0fgNtnWERm/
# DATA vG1WR0FTwih7ulgkbbEW5wR+Io83p4hlgqXWPqcNenbcFnCishXixR2yyabjlhGefEGOelphOLvK2VVrxNrsyuV0XZyuy0kNqjW4
# DATA rYvRe/mbYXyA7l8UB1rBnmisQXJDDWz+5cuJnQNdi1cg1A4QfS2jDc8Tfbr6wRB6C6GSYTFuMW/70d7OHAloyOtAKWhHBWG6Kf09
# DATA g0OiRFOXDD2ZQcTytsUC+mzqWWRLjhhH2MuZ/rhCzl78EAD62IItI2xxpcF++9j46ufTflVfSCFcjeKyONsxxnYdO8prIsyeEqY0
# DATA wV2d6tggo46Jq3rURFV/z+DC1sbTXxPLOYKSWl9Ca1VOF1Ej56puUZJQqW69LHtNVTzVGqOt5Ztekt4l2pcU0PirmK3XJYizUaAs
# DATA ZpPVvm3hI6VPrxAvAZq90Qd8Ha4nuwFzg2atlPBxJCouPNyhx9EuqM+m1AtBqzyZ7u2F7IEGMIJXJlQHEY+BsQBUiVWlMQpzoEMA
# DATA KvqaxiUMNPaNq3YHARUy5afsj6eigR4MFIKDPcOIhQIVjNNERvJO1GXplInoD7Gys6e28oYmPiJHD2kijsYSdaJUkohlleFpRGS8
# DATA YER1DgPcpmyn58TYzYxgztx15u5Kc3fBtHEWr7N4V5uwV0Th8A6r70GzuItBJhqyjNlyvpPmy6ZSgONwEDGiI7dKde8NYQouDDcs
# DATA bLY3jTrAGaYDI4VG7bUzBYCQh7d5EzgLTVgQODT30bhumKba98RD/QfMCcB4No5p6AgmesxlO3xADXwKE0rZAcHeONT4ysUhU+kf
# DATA UkgdGqpNcuCqWhg4WRoQ4jLsOQpZE84LJqjQFOGbNrVdkyHDx7w9Cu+IADWgXF8xIxCJt3if9zcpBqfm5440wwsbOQUU8jgctyPs
# DATA d8xAUCXDuWBYtM8SKlResoL3Jjhb3I2yN42hXT3YXHwXA0xArIS77p1wwv0sJwOmTTCZ87fh4JqJrMeHG8A+WZfG21qO0vT3OpEf
# DATA Ytam2Tuq74fKZE409zSYCI9g/ZEKup/kmI6RGGqnNrrETHoPgaGnPIQJpjZa8sgy5iGpBUs77ETtQEpQ4TORlQs13cKchY9pzOsf
# DATA rkvle3yk2JhfjC/R6bzNOz3VIZHpOAdPMiuMD3Tx8/RRkXIiwE+U+TqEEp8S/7QYaZykrFJlwbsfho+YEgK3LPM8kJd8q6oWWrEy
# DATA w5dh/6lwQ6C2CAexdhQHCU9qg71hnETJApmDDbHjdL4fxNQxcX6mXRC3mhOTotmnrcegc+FEW25u1Rjg3mYn9gWQod9F9dX7YKi5
# DATA Bqi6ov+upykXQIm+k3GWo81SeQtd9gJI0e9EE56VjanbghCkQCEVs4Z7ThGYvABY9N2+vBMdJKc2bVw8zepcACj6NnVAusWjl+oY
# DATA fV0uUniLxp1zZic/7/M3i4tDT00SG4vzr4DgzL6fPTn61ez7o3+efeMdfQlEDX39hi5/e/SbRTLOvzHq5t8ZapO9e/ZHpuR49NNX
# DATA s9/Ovjn6JxXKfwUXh679cPT3eIJe9Rv65c/0wj96R/+QIe1YMB2HxnkGyMIMZjPatcLIgucXSI+cbEMVLnCXu60DQLkPlEW1F7Ji
# DATA 8CM4nAUnPNGsRIaM8iAKhuBefz0B550w6PJbHP4mM8fk9n7Z9BurMC4OfSNJS7tFrjtdnofN34qRw9zIU71x73DSG5wn7oY32dK0
# DATA p4ca3+EZAZB7vBUTtzvszbEldu68G0xy4xbmmFzPtMcaO0XUdJj7l34wHqilqXTyGSXiil7YQy366WzbylyCSot6MUzryHSBg3sB
# DATA f7O+/q02PtJ29LSwN+tj7og3btA+waCtwTYnG6tfDF/w5YzT5zlMbzRKbz5IX/wYLdXPJNoMyJfXFi6CVGPSI4TkZD4hev9FuomB
# DATA 7YlePNAwGKtMZKZLAxoGu6DDCWUKuiFSJIqx3I6nY2FTpOOrTrgcZaeXIK84+M24NWqKnxmDA+Nc16O3GbcTurEz7Yd6SyQvYcGr
# DATA 6CWjsB2FSc7EP2UXK0drPxLXa0idbdANJ4cZV6BKB+N0GRPNKOC2JCqbIAeocYAaB6g5f0DN8QPHRnOOTezXy7G/T2N+n9X6djAa
# DATA B6NxMBoHo3EwGgejcTAaB6NxMBoHo3EwGgejcTAaB6NxMBoHo3EwGgejcTAaB6NxMBoHo3EwGgejcTAaB6NxMBoHo7k6MJpyJSx3
# DATA Tguj8bvVZwpGY5abT0qiKZcaXrlS7DF+plTx/Er5rXK1lM2OdrdRrC7yTyqUgHKl/nO/VJ7nn1Sq7UpjGf+ESykbTLnZ9EqV0n/2
# DATA myWvVCrSn7rX9D/zqw2v4fn1kudXfXpX2Ss1y5+V/FreL1MZgphTyfs1uiVP3+imCt3k0wOV/1xq0qMlr0whlBuf+fAiV7wK3VOu
# DATA ZdJVCRvNWnERECMRypMJn/f9xsCvUL7gRbUi8DxzaW03O82gvSytCj1DpRiR+aHYNZViNWXXVJpFqwJX5MvhktrcaYe1dvcU7Biu
# DATA yIYdw23CYsdUSvWgWj6WHdPqdrq1DDuG4tNotyx2TLnW5ICEHUOdRDMILXZMtdoqVy6cHdOnVnAsPAZOoy/SWw3lxeK4qNQtOvbY
# DATA uVeifxs/tc3tOpsPaZDHI2ls3gxvtpO9xctiYVxXhSXrp2RheViq9GryJxOapywaA5ThUdT0/hlyjRTxXIopTFhGXlX+GNeoJLsB
# DATA 48r25/jWGo8Kok4Z5tMf9a+2MNl65QFxJa1mg7LMZl12jr00I1YG5KA2DmrjoDYOauOgNg5q46A2DmrjoDYOauOgNg5q84JBbbRB
# DATA qKV9tnZeWTeaMfxG9/p86kI9lkMfuLRr9VTKrEq1eyvSvdcum8Q7N9HOP966k6p54bCKJecypBxWmi6YvmaZNebkgzs37M4NWydf
# DATA 3Olhd3r4uNPDK7UmL+RU8auouVCaSwM3J4ufqv7EOeilQ2sObz4Iw0d8wlHa7Cm15tKx5fzU5sKwr1S5W7JKQhmi1QeVo/sCZOf0
# DATA eWMFbhtRqXbG0J7zaI4U9g8vQHPu7SEONU+kh02UUjbs5W4qUH0B4nMP2PWl0kgmiOrNqU7Q2JGH+nXnAnTn7slRYvgAyZRTSTZw
# DATA gQspV9aeew9nrQMjQIeWJyMcTBYyL7EXajoOz1l9TnlgjHR8qsmYUQZID7fqhJhTs5Rh6AImmR7EkqhPReFFAh4SqnOH9bk3KqTq
# DATA mp3xoc7oFNUQ9A/ALRyELCGPW7BQRYZGv1/w3om6pjnkgHvoL7ZFpaI6RFTGXo9+HIdYsOofypPcvRwEiURHE4WUWi3XQVF5R2OD
# DATA N1e0q2lSgSX2fRUAtQ6KptSXHnyDY3UiHjqZ9GiXhpRVkgE6V/Rxf+omhzj5ztsMaDxhKQAaqeclfuZGqnshjgOqU9wyaZU7ZNw5
# DATA Xjb+GT957JCTzn5P7XdnsT93FvtJkZJPUQeIF/PNQvR6juQbEcufKzgKRM+HHu/lXQORvGT5oCsvp3ERfMhU5Oi84ZC2HNRpyZDW
# DATA JgU9bbqHY1WmOsjEj4VTlPBUaa4gsatBSlHtbgSx8dWxPAwaALbQaWjjba8/HUTDeEpTRGMTDamSxxCxGYX9PqTdMYb2lOI62V/D
# DATA gvd+S+T2yTDBpmtoKfXIJFWYA+bZ6Lfb0XgTBhrfxYnRsXgPdhEFQbGjyku1xjK72OTj8yMhb0M4TKClHiQsoS4tRGs8DyBhPV73
# DATA fnZDe5l3vyktKCHzMuGl6IL3bpxMtP0n4kLM/tGxvokMkvYF9hKUb6i/hm0AYXvqRqiqs2zIfEyed5EYq2dwtpqz1eyRwTlbX1xn
# DATA 62rm5NOUcHyXFyt1fVYCbHz02oJSQlqP4Qj70G6T9pM6b3LsRmDAJDvRtOOw4N1NxQBxCkdU2gzah8uQnQaBpR/IPk32HXSjtpfQ
# DATA dL9tPCst3kqWagaK5uKGGpCcYnF8pI1f1voQk2EwHmueEB8uwXvg9VliJKozjou0S7XOjUrKn5SfTHmy9I8pENFc4RwHdiTkcORp
# DATA 5X6K+30rBUsJkGbxnKuJfH5ZtgSol1t3mI7SfurlmDvM1H2H1WeMmP2+XhqN4A+NlTU3fzvZDdyq4oPV9+yx2cPILP60+s4W22ms
# DATA kT0WK0XfeV1SleaDjMfaWygr0LafD0PDGlfhWpvR8nwG445xwvOCv7jjVQ5aOTAHkuKdwab1y1I6V6HxlHPitknAfIwlL0dssN2B
# DATA iGM0hpAp6n1qtsJeyytNzpxIjOYxM9MapDSMDeJOyH78CexZGH7aghOUku1MhAPSSHWGLDSkjeyJ9wsacAu2f3VDX6pntsmxpZFN
# DATA iskaLWEGwCuWu7kR0TOW03Xelj1R8aSV74QldH91CelqLIV0f8Q+2GwJUTPmjkQ87sC+QCuzR/aPuEEDT+q6svotdqBZA8Hzsgoi
# DATA Uqsx1Ecx5UDpYgejslLOXjZ2Cq5+wdzdtGDuBuM+i8oG/YEumPtxl2GsQxrVWDP1AJM8GkH3snOzgnd7P44wM6a8N279nO365lIZ
# DATA Uf+CyVlHzRIxPTxzedgRv7TySPveE5bHX68uD92LS3n8NRksCx3ZtN2e9llNFouA6iShahx6sqpYetRL8UoCzmPTkFHw3qLWdZij
# DATA IiQzJI76onI84F4sHgxE/pmMi4GwxOinCDlo1ovPXlBpiq5+Md3btJjuTVut+f7sVRaxVr1ZOPw0Pkx7MC3GVfA+jGi625lSR78n
# DATA S1FGPlmvCqUWHpjalFftYCp0vDOXhR3tq9+JvbFpJ/ZqNO7wjoEhHEDUOIZW4+mJ4nVvOog6eSwUssS4Kg8edRI27CEtNIFl/mGg
# DATA udTpOr/N20MJm96OQiLjSW2bgBYy3ENnLqfFBJ2qtLL2n2xjtO0/c0Xy/tZ7sd5wqDW4xeQXi5uX/hlqGdCMBdmhS1ktnF4ME+2Z
# DATA 9nilLLSkF4cZFNr/Nfv3o69nvz36NVhlwJjR569m38x+P/ue/v4t49H+6DHs7NvZn45+vQhG+1fGqD2Z/Yme/Z1Hf3GAs29zFOLs
# DATA D/SN0Wf0vx9m35iX2CQ1uunPs2/wSXHUfg8qGt4v7/1h9pejf3ZUtGcAym22OfCW13hyoLGrhswN8WIhr+Z4ZsTbrEKYeJoFAGgo
# DATA 3AksI0MdgMAZ0IGOQDdQRFeqx+MJ7xnDc11ZwjJOAXg61pLToCyPpiB2vsOn2b4+7iIum542XyAXh1Cj0SLox3sp4ot3GPLL5znc
# DATA 17tR2k2/EU0sfMf5MdRgSqtzG6ihsYzgnA0On3Z8aZ07P+1dwYB7LTIusKOL5v09GnfM9DKnjawkxmEoZCQMWSQT3Z3a04r5jSKN
# DATA P4ZKSph2TqzzlSObSpYjxyF7Fpkwq48JDKiIBK+BwWqywFZbXy9XGzFzrexpAdbWR98B1tz4f87jv4awnWLYfyGW9y5nyD/3EX+j
# DATA Af8E4/3FD/dSEbNJN6P81Wo+F8FtyyacB0nOEAMdM6luHSKknJxhHE/lVRLXiQCdkkGAhS+z9OZJv9QKE7i0wjGWJjnRNFCnxxZU
# DATA 9DpR17DdKNmHniKZbMhsGytzjbfV4MgKGRTslwjbjzA2KTQZ1zHhXvGpYd4JJLS5KOE9VMlEaFy8NBsmEzEVkC+p5XBTUcxAz5pM
# DATA KYRBMJx28XlsGwnK8wo/Ads048N8PHTINodsc8i2C0S2bTC6bDTR2cQkvkS7/jRm/Vmtegduc+A2B25z4DYHbnPgNgduc+A2B25z
# DATA 4DYHbnPgNgduc+A2B25z4DYHbnPgNgduc+A2B25z4DYHbnPgNgduc+A2B25z4LYrA27zq+V2uXhacFu1Wwu7zxC4LbvmfFJ6G9mq
# DATA XrnS+KxWzZdrXqOc98ulPv1TKnmNqucX6Zey55foUy1fKvdrTa9a85pFr1T/rFyhq1656lVKb/l+87N8I1+ueyU/X53L0rDZLXVa
# DATA c9Azv16plSvLoGfNxZIrFb1Ksdqr1kv75dpb9DX7AhNWlsJWohSUalWv7uf9xiBfqXuVhlcv5v06fal4lZpXa9CXjSPmlxdiVvUB
# DATA iat/li9ToeaRF7V3KQDEtl+mCxlaHO/kzL4s7NZrKzB3qgK3ozGfsHsslb6Uot/8OoPkWNWglm0BJlgKAIaNJ08XkbWePNxoZKt9
# DATA t8vfdf/Lcqgs/lpuUL2hME6IjeNmpLFx0iItbFxYbVSq1Sw2jm6qlGoZbNwcSE6wcc1OM8XGVdq1arWeYuM67Xarm2Ljmp1ysxhe
# DATA ODYO7e94bFxZGwViEuhnVvDjkMw5/2L1p16F/pTpT636UzuIOV7c2wOaSkxy2AqM+HrvsWIHfbVjbk+TqsXizXlnnrh7co39gxyv
# DATA kq1YEVPRALxq9PmmSwWFipUXXnmcDcbT+ykyBomZL2FXtXbxaS9nlmmnMqlEf/yqNvnZVxRNyMJqZ0B22odN/XJpAT9XXM2XM7mf
# DATA s3NgjSlyTALZSnAcOceRcxw5x5FzHDnHkXMcOceRcxw5x5FzHDnHkXvBOHLK4sh2ANGQwt+FvffxlrQ5Svg1+Q5FGM4GNjE/3noQ
# DATA jKFCy494cjOa1zW+QNXiDWym2/Z3rlFutAeFj+m/4W3rlPjrH2SP4fHD7waTXoFn6Nsczs/8QhUhpMf7lhwaT5VvIcVlun2NmkuP
# DATA rbhD1O4Q9SaHqO2jTe4stTtLvUYv+emesZajwTl91nfJSet75lyg1JFcVlnNHOqVA6tKkIXPEsOOPlA6zHKSN2SV/fTw5Cg4xGRa
# DATA Dk9Ca2VonZzcWAP5DVE9bgkjqgMCFV4dmA4dHYHTPd5E97gdJNNAyabh0+o70aVS1uLWD+Xj6nupg+3EMWf0+/LxWVBATvPihCKI
# DATA d1aLIOpcFRFEMsrGhx3oEAXD/SBJFRBxcpKaFxTE2zG7TaajEc49Y6MBDqN5Y5GFTIDnkMPs7AWjphYWPGrVEY4Oz+no8HjYGR/m
# DATA vDBIDrmhnF33cC4NlyZRadW/81MMNTVZ6VTDdhhPYUamZdOeJj2quSGL5OIMuhyhDkSums2c1IiAVQm7RDAMKKgeuHfoIlJlaqXn
# DATA wMfDp6gf8Je2NPPkTOrUaQKegYL5cOOCuUdVPQ+3yiE0wC3lUD7YnKMSGYXcerjZ6AbCIBkUHPVHaDhaNxTnCKFYBcXwcMS2ITLc
# DATA UtMQwQGsbcn4FvV78ZSlR8+u75pJyqWV0qk7t3c27dzejbBzBhoe07GljEwTFJrzYVfgJB7pptONxgOIk05HniqYeMwSbPyrqJcc
# DATA UKLGcUu6u3GIr6wbNh32yKiCuoEt43GWIsnE/NJKxBokT1gkD1YXiRlupUwejIOoL3opAZk1plDo+wTGCey3WHK4Q9MeGHmomoaG
# DATA OQ5Uc1Ca1YAJa6WZVEkiFXsTEZb+oai9nblgstG/+m3l/qZt5UOZk9IENRpRFTYFg9oNy5mm7rJFCIY1D+M8HYWqxyjh8R7TfPBo
# DATA sTFXIbMS0QxXIuETFrVG6cJzeuaimIvxi6t1/DzIiejHnXfLebc28W7ZVcx5t5x3a2Mv1kon2MV4t1h4ywDwAm8vjkUUT/u2rqx+
# DATA 7TrfF440eLYHbMGpJXRTbBhR+5D1tYy3SS3PMJppiP33PFFVC6Xb7cGOcnvphimTUpSihGqeN11ZesW4fkq8u3aMnhu92CBiA6nE
# DATA 26oHAW951Rt5wxFvvS74qx1kvIKEWh6rch0Z1bKsn0zdaGKmH1xwTfmK0Au7p3PD8732YLUfyy9U2YFAgUXhmO4uVDP3L/iylIVl
# DATA HIWy6YaCeF3LF871spaZhPKjKPDhIp0q2X1lmy7pJWnikZhnIxoPJ7Ih/boEcUYDSIwUDEZWe7PVLB+Mxf0qxFj0Awsq0X3Waxxq
# DATA L21OZgxsw7FXJNgLItl1hS3xgpGi2UPBM5C7tJ4WPC60HA9+FpCFxSvTIKFXmWjrGK+DNTWKhoKxQphkERsJQiwosoIaDo1B0rF1
# DATA KM1ThPkCKFDaq4jJdA/8Wt4pkK5hqmnrUEtQsl5lKjs5ZQv10DPbBfSeuBHbMBovi6x+7g3PdKhxpqczPTcxPZ2t+fzamiutwyuo
# DATA Vs0nOszpgkUzrG+ZoW/C7ORYgUI+DmWZMNFWaPoQyy5x53v11K2vvuQr/y3ndG69TD3ofMPSxwIRrjnC1ZATftaZRbkQ9PnbvAj3
# DATA /HE9aabtGJMFedfhsC3mt9G/uvX+wmk/3sFHhbggbm49xV84LRsIi6fHVrQ9NgcHPwgOefoCPWdjmN3hJTuZHA3NoiD8iXsU0uhQ
# DATA lhdl7gQa4SjY57lLwbvHy1kTbUGpe5R9hloJl7E449jgmV/rCrAeTlaapnVsVAnmK9Prj0d9hJpEj7F1XZYhpXpfOtzj0o2nFFNG
# DATA FWo/7O9NqbuwYWX/dvT10a8YSwaC2Lf8+U9AlzE27HcgiuGXo68XKWX/u/nxq9l3s2+BIvsLX/jd0dezP+FSzpv9YfaEUWS/wnfc
# DATA wK87+kf6AxDZb+l1AJl9Sz8/YZTZdxTA9/jt6EsK5jvAyo6+9CiMJ3ThH3ERaDTHLnsmrEOkjade8IewXLmuvTdAJA3Gj7DKFwzD
# DATA HNweNCsd89xxFMj0B4MMzVBxVJrXkKCX4U2HHBhrk0+jPrNRqUUHvJuTJpbBRCCpIbbqU2e2llomMOlQBkoHLbNtRavDuGx02Vyp
# DATA XBy5rBPJOczE3PmausIVdYFehnHP3EmVTmri+JzhZTzPjxLegIDmwDvDdFQdwWyzUjt3ipnubLoRPxf0xamUtHthZyrbRPrCjofk
# DATA B4OcuRfzWO3V86v5QTSErR30qXJjH8lN7elldIZYYeOQAhaQQjREFyxmoLKMpE32Db5506q52sTJNrWnhS9bG3lHL3MWwLlZAJpb
# DATA dvKB/4VwEF3moH/eY/5GQ/4JR/wLH/ClPmYSb9PLrkTzuQhuWSbFXihz9EQ8Ukzh9uJudt8eZ8OkR7Hc43UTNLoI+zSNZcSIo0Ew
# DATA 4oTLa9FHybkBqp2gLmGpRSOTZL8mj7hS7z0jzpZsiC3jnFOVwqPsmOJ1MuADCCLusgNtGFARJIil18GBH7z80TA+kNMRHbW5FNio
# DATA UchF3YunY7C/mEEVtaI+sgrWHYNWaDxi3BSMBdFAYDyXOUOgQE7DeDl8ynHMHMfMccwukGO24Uiz0ZRnA/v48kz801j4ZzTwHcjM
# DATA gcwcyMyBzBzIzIHMHMjMgcwcyMyBzBzIzIHMHMjMgcwcyMyBzBzIzIHMHMjMgcwcyMyBzBzIzIHMHMjMgcwcyMyBzK4MyKzUqFTr
# DATA pdOCzLrdoFt8hkBmmRXnk3LMapQnxUqvVmvsl5uVt2rzCLJSWGt3F3Oy6FNWVnrVRp0/lwEZU58rlLH8udHwfMrhcqU48BvFPP2r
# DATA Pvv68xzUi3K+0y0tg3qVGgtRKFUpCsXSZ3696Pk+EGxeyS9OfLiNG8fhw+rVoN5e+qZqbQGH5ter4JJ55VK+WfH8WgUQNL9KGeeX
# DATA mfxWaR7zuna51lpOK7MganlMBwII9EuN9ppLQGYUlxRkRpEyIDPBsaUtoFLu1ksb529tyatKxXr6qrLvX+CrykJkk1eVavULfFW1
# DATA ZKeqUbzAV9UYRadTVT7nDDwRVI67NA2Vk97RgspVSrVyo5OFys0j5JZC5UI/rHeqKVSu2qmFjbKByrVr7bBtQeXK9N5G7cKhcrK7
# DATA MC/LDHqYK/MMwtOrU8Z2aYj5Zz8zD4V7M6TOPApyi/S3yjL6G/yf9f2DXE38nyrkQbAZ5K1QX+fW1NOzNND5BRLbvNfls+DZVCWT
# DATA CYfFLVa4vn7SalAH1sk6vU5mh3nsrsVS1WownJVVa+y5hThnp0UXaB06xpxjzDnGnGPMOcacY8w5xpxjzDnGnGPMOcacY8y9YIw5
# DATA 1IVoQjP8cQAtdqpgNw12bvfW52ZOMkp2uZ5IL8Xnl3H1E6vlS8PfvWWafdTd/hE/qhruzueKS6eViyCGKme+GHE04q5ajMubX8ir
# DATA O1NZe961A/qZ4O5wKUXgMZdOlnTse/P+zs/86jW/iujo0G5JAK0pzRdRqCZmLDfLCrTDMOwk4N3pZwDJExmCxGgvdcMD6UBGcipP
# DATA xL7oEp9gzCQHGY1TjLvarB/jxZJVsvi0zRO6nYIsPmxvB7n9XESFEFxThvb+zs+2I2oaxVdqxRv+Tq6ITV/c6rH+tDvYvbU9uLXr
# DATA VyrFVz7eeo+qJB+x5FCRQcrw4Xzq9mOasw6u14o7Py1VdmgG1mE9q+1S7uOtIu7mx/Qzg5/SjYs33UxrjmQ5asB2wrFWVQfOo12O
# DATA 3zZSz6jB//jyX5CxyU1cuba7rDC3o5ezhfiKX71R1LnJod78YqfwaRwN6VkGF0qk1cdrS17ZjYZR0lOiqH5VFyZOy4rDRQCIHwyh
# DATA MiE4ADzP0MPtuQqT17Vix64W1Hi4Hpls2aFI3uQCp5LI61kFPf/KOpORWx4aTxrO5xgHyRhSh461coYWt9Aha7airnRm3kWB6/PQ
# DATA hclj9DNWHCXs+zpM/RANuAjLYBr1QTSnFOGUItYrRVjHFJ1ehNOLOLFexEqd0gvRkbg7naQNgHdtaU1PGdmNqMRVlDG6DB17MVZE
# DATA xn0sVsyccj0upbr1+n7TeZkLRui92LyhFsyVcP0KPXo14LIi/QQny5mHZIS9t9XIe5ySvgnGRCm9kirpV4rLpPTLtpR+vVS0tfT9
# DATA 6mopfcugQfQ54jQxoVkVV6usnH7mZivf7CAW1PI5ZrfKRW1/rNbVr3A8K9Xj76xxmLUlYS5o7+sDjJRuPoh4SxnFwgxCy6Fb5ReV
# DATA MykTCpMGTlO23LTjYz4TMuX0bjqe8VAoE5Bb1uW5Ajmf197DuMkt3n5revViXioHHz0aaMfUTWTenP0pxXum5bKSjiA9mcIEPLtI
# DATA hHfg3xOpG2WsaEveVs4wGjMdmtBZdn+mk2czCMIfmVuUAC9VYdaegeQM62kw3IDFHDSDYJUGTVZ0xqaCLfK/lnPCJAMz8weMhHqF
# DATA gn1begiyIWDH8g2efXGLrIXh5iVuXnLMvCRjf7qpiZuaHD/jeKoSdxjjUcF1JJA5/VTl7g0zERHgAWs+mbZGpRckLHIFwSnWHDMi
# DATA VDlRThsE4rg0QmharGF+cjGHXsA2Gxv7LTxa2wATvuaHIjwXCmEWrlK0b0oMVejETGmY0UXZk3w2RTT3+Ldpckhj7pCZXpRA6Sxy
# DATA CkIk0yM90DKQnruL5JEOdNSLJ/HeOBjxUD0KYUgred9ozNJjksTssDcJGKv8bjwWZV011s3DTQWRbFl+kloxRywcGndk6NsOFAYZ
# DATA 2wRVxya+e6xOHQBFDn2428JPE6xEL7DxovCQgzDAUmvw7a2LfdRhq25t5OeNR0mBQQoIRDgxBGGo+E8M6LnNgnAKf6E1iVNlPWHZ
# DATA ZrX3VLG00GULn8DqtQOpv2vSdBs77IcxyK3zyRIzIcuNXVBVNBWZzMK7cO+rNyNfyWzrgeCrkA2SBfwDgL2IPNaS2yzbBqMmh0o0
# DATA lKSAeQfvbTxNVH6ogCPKh9v7cdRhSWpWaQNAQbKUBqiYibEDSK2N+KQb705ZPqXnWP+N0ESUA1wmZTrOWFDPCFfHXZmFQYduMIg7
# DATA 0rhReHzZlJWnD8/F3S586rrstIa1lGHOG01bZKFYz7H+HDfCoAMLyBtzHZbKSmMXw4v5lR5I7DTokKWdUJtcl8T7QIMruNcEg4iV
# DATA RBDK5IXUM0TQ9qLujtI6oue7037/UPFWVEzZjZNwRZV0DzKkQlYWlD7hoBcrdUTqILETlIp43EM7lAJDHz+PqBXD9Pmzpx0tzNnS
# DATA G6tBO9P5uTadT8oKe8rq0Pae//WwsAcYCTTsko0qqe/raWFXR036mZBUPY4gke771yyv84SKZRWyz5spNq84vhQpptxvrOaNQuVd
# DATA aGQESY1IxKyJ+7Y7NBzpTuzWe6xdIlwxmqqwPrFMmuh99DvueSNKLWf0HpDMHsIuFxoZ1Zv0XpmZwKaV3ekxLLwIUmSH6qbrcX9V
# DATA 8xR7GXYuqi9PLYJlDsa1mBC4Yg3JeUF/HBYYyxCPxqjRSWiamSg4B2a6KttsyLAf4C6yczPeVrK5IVpsa6Gzpc1TSMmpKYuSawN3
# DATA YZ1twdZ73qy8FGt2ELaU+LVNNfvfZt/M/j1/9PezH5gy9u3s+9nvmC5Gn47+7ujL2RObMHb0Na4sAs7+b1ye/ZYe/oYRZd949OUJ
# DATA XfyWLn8PMtnstx7f8wdmnP2T3Hf0GwUyewKSGr3ga/r3NwpkxvF5gjgd/QMYaMw7+93sB/qB7v+jY5s9K7asNHI0PC2+zktWhryJ
# DATA dSCaw4m6OE/eYgpuglaPOFIr/wAqi8yQF+9RvM9enmCcepUsEiKax1qU2Vvz0XA4M9umTTuKy6aZLSmYiyOaiU8lWXi5uj5/u+wg
# DATA MHffCxMagdoyYHMhnTPaTNxLoucP14os/DG1wIHNNiq8c+ea3fYsvfN0ZmBqAC8aQ0hn2mcKR+sQf+M0hXLPgXoiERQ7587dD+h+
# DATA 0TTPaU6F3u9iICZs/+wDXuzRxf4Cz2zDmrnaxllsdk+LbrZhUhznzFkDp7UGNNbsdEbAC+HUukQD4CLG/42G/5ON/pc4+Ev9XMgJ
# DATA C3X2VFrQRZDNFhLJdDPKqmQxWmCcybKyR9UTNfWGgJ5y3lsPHty9n1MHS9XKMJcM7xkdk/3AKzucDIzQcEqkNKWxKkvtedB5qsfc
# DATA TfFmpip4lNdQBssaAEhZ1AbmLDUCsoCz0TjswDeSNQpsYyDHzRSdhQcDY9hW5gFbBeBQiXkoyCmOf0KvSelm7FRJDhM+SqnuaTm+
# DATA meObOb7ZhfLNNhtrNpr4nMhAvlyL/zQG/7nZ+w575rBnDnvmsGcOe+awZw575rBnDnvmsGcOe+awZw575rBnDnvmsGcOe+awZw57
# DATA 5rBnDnvmsGcOe+awZw575rBnDnvmsGdXB3vWrDRrtdNiz8rderf1DGHPFtafN0KfceaqzGNKmNC2KqXMYTG/VsrmellYTpLtjUzG
# DATA dRphNezO4ZvKjWpVUF3z+KaKZLEVD3m3xEPYV2k8yvOH1kppNCrz2LplvLCaxQvzmw3DoMoQ0n5S6TT8enmx5jQqVHUaPalzVvKC
# DATA WqvZDpby09YlrySktAtKXsmieW2cPHro3JJXFsbXBSWvrJ4+UfLooTMlr1wqXYlGUi43Lq6RlGv+GRpJuVE8cyOxk3fujSSTvBM3
# DATA EiTvrI3ETt65N5JM8k7cSJC8szaSqt+4Eo2kWq5cXCOhWJyhkVTrtTM3Ejt5595IMsk7cSNB8s7aSOzknXsjySTvxI0EyTtdI7GB
# DATA rcWGV6lW9yu1XrlZ2c9XaoO836x5ldp++TiA6upGcBoaJlu6hobJRrNFwyy3aqVG9TQ0zGIYdH2LhlmuhY2KoWG22u1Op23RMP2q
# DATA /HyxNEy1mVdmd5azRy27GT4mT9jJRLedak1eY1+ybSITKuavi/fMb1VYXDJr8JJZoYGtMrJolglVLZivDbnGq2fZx/QscPlmw/Ru
# DATA mk3ujYNBZo3uuOSqZ5Yszy/eoFfqF/J88e7Ui7hqh6S8yJciElfAQiBYalhEfapql10uaDab8MCcDN7JHqMlqWK34YLveXG70Eru
# DATA p6N1Olqno3U6WqejdTpap6N1Olqno3U6WqejdTpap6N1ngOtcxHNuRe1FEARq3MwPRUcUzOo6Mp1v1hpVOu1m5k5i3qMDw/jMY04
# DATA JMN8OsKVaz6eLFVuKjbm6+oYO/QDhpNe/9BwrhiRSDGhevUG9vdvlxiL+Gb0qiAV38E5czmlPOpPEw+CzZ56ET+rorTq+dteqfpT
# DATA 87ZUaEfmpZQH+yGjOrcpDj/DGv/OspBslqF1ztQJwjhBmIwgzOKhY6cO49RhTq8Os1JJ+SJVY3RnDTkIaS8oLlZywEYb3nljSchc
# DATA HR2zywAaylDJoA8ZyFiFg68eAxLUT2a6+SSDbIMbYSlI0Lc4gnxTUd9pcIKraYJmOAdLUH1G2CxYMsKgqJPgbf9N9OpxQEQrOJMU
# DATA +5pJTfX4tJROkAyxNtADwCsqJsH2u8fHVz9nImsuWDHdLNM3jKm2g7idQigRkiOp3UJd1ygKj6suaSApeDK9ZKJePy7mtTWxXgn5
# DATA M12AnjLxeKgK+ZmH/i0j/RkLMTS9H3omqmPC8uDm0THyOrANuEiDAc8BeHmGBWHUXLNNkypWi2aoCfZG0vQm5x30qPKRcTjeC63Q
# DATA VO52u9TXtqZj+DbwHE2uxiEUmqKJFvhR/mqZeSQsy81KTFSlDsVAZh1Mu54VvDvxgN1i1PXllFjPsGP0n1LRJTWZ68gTwVjpIqW2
# DATA TAqZHVC8pmP2rSrxoQ2ogc+bUoxjnriJwIqJgLP5Xwib/6Skk6uiFGnvlFiPPHkz4hFT1BJ5PRoicUNW7aG2NQjXsk+enrzks6Wu
# DATA dpy69Nwej4sAnywKaJ43/GSZDulSAEqm7PSWGKnIywB/b8Ce1ybC0jtY1XPtHa+KaW0MjRPKfSvyH+MqIxYcBEhEND6DiZS5Mjc3
# DATA wWHeT6fdGq/41oN338l5d+7fz6lxWNoLDwtKyx0QS5kXidDiCCqhgVZSZaVGKgUj+xkl6bxBg+24gUcTDNtriIr3pTOQDW/rYZG3
# DATA rUioSqxTdBtKoEMlj8qx4wRRwjohaH7hsA1F0GFI8VN6rDmqvVRde3qZTeRZs6qsa9Gc2Q7kmKhrwVmxpnW0FUyRDW51wDAUf4bA
# DATA SGH2i/Y9G9DjQyWJqWJZ8O5qTg1izqtjuiMLvG4Q9afjdTTLexIMFq5W8SxfIAvc7q+dDe5s8KU2uKokzhPvPPEZ626l8X519Nu5
# DATA TmOkTnHOgSeeQuOBF19NlGDjXsyDZFZ8XLvQ5+ln0xFwggXv59gjfmgQLXRHZ9qGiMwAY7GRNjb+diYas72zsZB7qlsgzRNfb72s
# DATA Db/7OObNDRv6FYkCYMuMQ/UFL183VuJEeu/JGB9FmBuvaouznuyNcUxjMDXs3tIbPpAxvQtq84pbPoTJhlSKFjeLTePW63jndf1+
# DATA GYzmo6EMVWXAGYuH39S59ZranMg1OOdhWOlS3x9TmTH2k6rapMN3qjEi58lgnNNS2+DcAVOc9CTcjorWini8GwypTnVsW9BE5nYq
# DATA gT/3u0TBNt2M/UUlOg4h3s2LB9ryOj4iP4/GkykU1VlK3IqDKmA287i2sqQ89ynjuG8i8/6IFVXMDVTJwwmrpI948KQM6vd1VU+s
# DATA +FxXBXVdVboVXPr12O/72s5L815MvqAzoEFfz3JSto9WElek9qQXT/sdbpdizg5h+WHjOaZWoq4uBVzw2L4kC7gfHw44CLLPwbMO
# DATA IA5vydCDRf9p3OKBU0nMT4fMQlQhrQOCD+MDpVeuTedg0tPR/3DMcvZU7z0WNxFnN6+3aL8xO53JGqdgAu1tRi9FnR3fgx+YkZra
# DATA uEBCAbKob+eJEUj1QzjYaTgPh/rejmI9pmuD6xLzrriiVXoCEc+HX92495VnHRHT6xkpV6EX9keqP5MFT6svYhl8GijjDFRhFAaP
# DATA UMLSY6LuYc2yEw7wAnuGpcAKFIrMBxkLj1ZgT82UHWODz836J+pnNNiQIf582fZffPHJFx8Pt176q+f9P8r6sP8QHUY0nAKqOjo8
# DATA 93dg7bJWqfyVWjee+9cvVqulvyqm//1V0ffrxdpfecXLyIAp2hy9/q9ezP9+/OMf35sKIaJNHUjU4XEGlWIr4b3IecZ+pBXEu/PO
# DATA 29Rr8DInte+43+ElfHqgQGG9JFIpZNvu8WEb/f1Tsg/15zh5iUcvdPr9qOWpy3fpq75lbB5Mpi3ln9FXcCQLw4H+PiXT5aWXPrx3
# DATA ++7d1+9hA/XW1tZLfMbmJbXBsiv7qtnZtE2TyU54o5ts7fBuRpwM2QKD7zr1itdB9b3e7kc0g9m6+ZJste4mBeQD3Hz3D4ftbTyU
# DATA 87Zovt7YsnagbrFTKI/Q82lube3saP9SIXwcTbb9nZsvze/7zEaNz5E9VA/RG6h3PBjym9OAwjZyK+d9pCKz/N2f5F7yPO/ziZwi
# DATA ueHzdofcIHj86rSLvY9+rdyo5B6RlXk/2hsG/Rtb999+82/efuedrVwy6UTxjY+26DoND1u5rVE0wj/q+ydf7KjsURtTw/GYhp5f
# DATA /lJvVE04QPsCL5bLxtfVWSJ7iHczp7X08x2MBZNYHatQ+a+jwQ++wgV1yC/BwSi8/kdyeKgQJfeDbvg22UV7OKSA2wvIrztYyd7B
# DATA nXPXvJe94rLLt/i0zdI06CsqrgcwZLZVfOffSPenp7bmg/K+eAmV+KWXaAoNN+VDphttR8NkRKPwQyl0nvzv3EARIwt4BR2XYAPw
# DATA hwJbEwmmUNtb+a0d/NAPh9vyICWk6pdwDU+OwwL2E/A24u3x1ke38/9zkP9FMd98WLh+4z/lP7m2lX0h/hsHmMr9HAl7HcW/vfX2
# DATA cB+nfayehJ/Z2uFn1EC8yy09k5gdnQi5hSvLNtX8yUOc1KWYVryfedjQq/5ZHwcO1wsft8nWTWQiqWIAe3PcQW+A/qjAux+21TtR
# DATA dR5if/X2zk4mTxOK6SQYtlEV+fGch9MDJjvV1R2qdp6/Ue6oqa7CmIZjFTt9fVfH86PiJ/KDvhF7vuUmPpS49XaHimVLPR4O96Nx
# DATA PByoveH2fTSd60Z7dO/nX+zIldeH+3IkyE7qfCUI8l2qAZ98Xqt8QTebWOzoSmNljfXyueyxftlRjecsmYTT0HLAhb9isi6dRjS0
# DATA cyB9xWIx8v05HL3lSG6RnYenJRi+MJ6/8LhYnLu0u6X2rMi19H3Lk/XBMJmOMFzR7MKKpkoU/uPTng8pZdJT8I7BbXpNzvN35hOz
# DATA vLU+/MRqtp/8jJ7EqdXjYqYz3K4+9JwVM87yAg2P4bCjDqCa9jodbKOQcUuBJhvUvfE5P5Q91iEoe/hplHypWtug+b5uRWNZE/4J
# DATA 1pbg2PAGiuP1Wtx+hNM1+IcqHz04PuTpU07my22ujzjJgIJDpywwPTL9CypI7MCivlfR8mDLYE7L9D61SHRT6GdwSemZP3zQLBmK
# DATA 6WLSC7D/Spqr6f12KbLDkC+KI0uZLoUHIWyXYHz4GgsLxuNDFraLHu9u0YuHQXuKA+VmJEfnTVPVjr45zUAqtYfKiuFe1dyy4133
# DATA tuyaZh7RPvMY3UmcFEAI29bh5HDl/Ycf3nv/vXf+1vulfLtz7/XbD/SX1/+nO+/kvGIMpIcJk1NHP3c7HFr6CuqeDiTy1NzCYJCt
# DATA jXJNDZRoh4VPqeC2VZW5xk0zfcnETjhntOKp7VpWYoEKbPujzG34b6vDtQTdpTyFT3lx7+KjyfVCmuu7OOwF67KAvyo0IPXCx7nF
# DATA oPN5VSU4dN1f3cDT5hu/zZjT8nKaZuc743i0exsW17JwE71EQ/bp7jCm9xzkMfONAJJJJBQquTxKbot7NFOQO0sDRCypiuBJbfPq
# DATA UHSrwXeYKXrAx8/4ogzsbLCf5OAsmEzH4UPZQrn7YDxVB6/1R7E+d8vFnKyb8vWdbEFaLUYVqjai4KcabWdv32y40mHO9YArW+hm
# DATA 3SRbYl7EPrGJ3UuKfaEs+vn6aFU/Nsok04PJJGj37Lh+slhqy/7bNM/9tZmuTuZlDezN8/vjzud+riqWAdvQsDuHk231TdnJN06Q
# DATA t9YkUyK1kL0sB5C+xPzaxZaP/lz3QNE2GbsYjTVFNB5I+dAw1g6zxeNJNu1aT7/2+s/f++Cdd44tOXqSZknLnkzLq6qL6w0IOOyo
# DATA GQBGom1VjXlShJ5bz7ALt8d77NW/y7+oopPbcJbvYaB+pzlAXhndlCa998KqGKueYRN+6RN0G2wx9SD/g0cTFYlMh83nNrbTyQzu
# DATA K6j45Dz5xhMMZc0+BobTe53/gRCrCegnasS//tqrHk87E0aDqq7WdlgXvPcxaAceo3s87F4awkvZ9mh8CkZk1MwZIvfZuf86ZmFb
# DATA 78XYx53WyLbxobf4ejcaD8LOFsqIKtrDhzAHHpL9tuttPXyIEnv4cEsiLcV3RV2JY5xiH4QX4fbbzP9Xqpfo1zn/X7Ho+87/dxn/
# DATA /eRH16fJ+HorGl4n08EbHU568bD80o9//GMW7hBeLRZfZGEMawxY8cVyRTwKNfRWb+C6p80oj2db/T51C2u8glimqFX0N+xp0p97
# DATA QQLfoP4aQR9sbDkBT+9PlBVE87U3nUR9843nEOZb0l/thaT8MA7JYGz7I+f9k5PeWGB45gK1t4zzkmM/Hfcp8tKJ6iTQNZ4HUh/D
# DATA 6yieTOSnku0yeqYDqRohKL9v230drGua/nitQy4iUzBstGNFZRx+GqqlQOSNTEATLjf93g9Ge+OgE/4cwgf6xYtxMUMUZZOMXNhQ
# DATA tk3TpCT1HElPuyQh+jb1KMv4oEj1czL4W44bnvDwHZbzhieh2CC6xRuqtnZ0eDLJGLHbVHkAsOFnV2Yy8o4JDsZM9FyKg9YzXfmp
# DATA ECUPk8MB9stsW3YlJ3Nr9n/OvvFmf5g9mf1l9u3RV0f/PPstff5m9mfv6O/owx9nf/KO/mH2zdGXdO0P3tFXs29nf6Zbfpj9iW7H
# DATA D1/Nvjv6+ui/0k/89J/w9YaHeQQse4mBGh5VdOTcY2EAo35bviTKBuT57MPYtvx46XRX+0u6q3wiIZkeks+d6WCU6N/CIdY5HwZJ
# DATA O4rEPsGWM4y1uyU9WROfTCfHk2NWd1IT3sEjdB8jM8stpNNcMi0o9ruZFC2xH+ammHgJTS0RrWyBY2n+ADPIXZ49rpp6IqR2j2rA
# DATA tpqEIprDeHtHqsXO6nkqcnHpz93+FEo0C6/BNuX5t6R3xVheYBCZFq2ScrZ9PnQPZ+iPyLigGVo2JWbK/7DbsWb0mfxU0/p7r9nT
# DATA +tfevvf6nQfv3/vbbJQXptmZdNhvyz631AZXzzImfsmzC89IYtHyClyBE86UnYWymw65DfKPqoHL2rJyUBm3OLxTSpENLqjyCof3
# DATA 9is3UufZJ5lv+U8+L+Zq/hfW7zuvfFzYuaYufPJ5KVcrYx5kv9rqFv777Dtq/v+DGvmv0EH8nlr8n6kL+N6b/Tv3BLO/UJfwA/34
# DATA A92I3uBJjq7RlS/p2hNv9i3u+Jo+f2vc2NwViqOwDzmUbZ0JNFCZHZEPMXzo1guXmZWVako357tUAX+0hR2jyY3r19H3qHw1AaCp
# DATA Xw9G0XV619Yny/O5WC0uZMP/Ovs9uj7q5Z6g86MOUZJHKaU84S6T0v8tfkOH+I+cGX9GftHX2fez76lL/Mb4ummayn7gjLc09/+z
# DATA 9+7NbR1Xvuj5m59i28mdDUgA+NTDUGCHkmibYz14ScqeDMWgQGKTRAwCCDYgiUNjyoknk5wbV1KZSt26NVUzc1L3fgBFiSaKEztf
# DATA wfoK55PcXo/uXv3YAKjYmXPvTM4Zi9i7dz9Xr169Hr+VOvrs5eRbDdZBY/Ey/F6ZtT7QmxewOi+gYWj/GXTz6bzdtyyezoKXP3/5
# DATA Q2DrZvFYRyA02Kh9IQ02dlTq90aI0YP/BpdzNU56wUTgWHzMGnq7x6ly73p9X1anZ+uMLvBSVxtbyldeyN+Lq73G+vG35N53F/cv
# DATA l0tqMy7avVdr/n1VPb1UXnwrZWVvoB6nCsGNrwegTseoTFaze57W4GJfq6UT8gC2r/CTvZV9TUlq1sozhu6Pt+5sbSIejPyoWtpJ
# DATA 8DvYzC9/8eUfK5YD6N2OO/+pKvwUKlLFFGf48hnwAOYPqnI91394+amisC+APIFy1e+fi1klIMPYTqaxLu/DTtbjllMIX3Z6TKjT
# DATA J2HGXsAJ+YPaWmrJExzU71jYUT1++amScmSPWRHFhgZANpTcjt7G2BwN62Kc7kJb3yzr9OHyUIDrkgpwBifG0vAL7VmqCGxGJExe
# DATA AfjKMFigZUWW8BzNH6oY/ttohBz6SL/kwnl4KP2KhvHyk8iqff7yEzUnSMZwLP0WaetT2rfx8wtPpxvOO0XGasKe00RC1QHJvvw0
# DATA oRLw0FACLzd2O7ba6pZaGvU/zHru+hYbsBW7eFib/ltxBVmlL9JTzz8Bzq5Gtr61WbWbcQ6C4BGV0vWtrebW/e3dxurS8tLD3vbG
# DATA 3XvrH6y/v9HcWr+3caf5YPtOg9PYoHT8uPUoq68C7kMvdXZhar9UnWnu3n9v4x4aK3AQJIpv3tvd2L63fqf51x/sNnc2bm1v7GIR
# DATA vv/WsGjzJHtSWgXp3a3/YW93+8HObnNr+/7ffKex/LB3d337b2+u32ve2Xhn/dZ3mnc2773X3Li3fvPOxu0GYs2ioYZWC26uvhQW
# DATA WyHU1bMGGe43DG2rBTQ8vEFlyFKF+nX1ypXVK8ES/RvxTstsiDRf/pQoTFGwqgte0vfuotgGdO/JIRjVefOMgiXCPUNMICyuTJEG
# DATA FUXBgai6DELCZ4pwPlf9fg48548vf87CIL95qnUtEcGP+ytMfCVroa+7osb5JDSWm8LTXARwNfb2HfkcTN9xszeasA8NPN00Q7bt
# DATA 3p76ah/B7PC7Qpav3VqbbGwrCdvaIMuGubrjPMqGw46606ep1YUQiiSqPrTltg+exZ1DCixA/ArjM6t5aHKQgQMxaUFQSAF1cMOf
# DATA NXB6DWfuHrVzF6xoRiClCuBEVt+k7o2H+43aNfPjtbBscHL9DpmsOpcU5Sie85xI/hdf/hI5KzwCXgus+LegilBbQQkgUGlVl375
# DATA M4dVO8cxLgL1AZ/y/OXhPPCId7IRmNDzyGTkREtMibyZdIXhuZyg0Pg5yjW/h86B9OAdKp/zgOAf9Zv9AEDMhH2kNrySL9QBBx+p
# DATA 6uC0ggl7bpckPu/s1lHct3lmno+Cz1RffkbnBnciGBadwP4CsCiuO1EGylkOLmo90Hh1AHXXFFR8LLjEG6JuGI1iKc439tLb67vr
# DATA N9d3NuA0SvfLNf2tNMqU3svOUGdXSQLto9eesa7yiutX0YNWrRWQ6R9w5YB1IzN8TgIIyGjw0MrStKBKslSs83eJ03ErW3E/9J/m
# DATA umwuHniLFAwSeAmsP/IUZ5vCE+N3hSvi7QJ8zFXQEwjEyeRu2CZ3ElWuk+OEgHbO82ogm5M1SmtjM1jasuK27qnhie0LYyGFkpKm
# DATA 0bIPoyqJ8vPv2XKtQ0iegYEVp7dwxxQOCY2H3Q7C/6jZxz/10lAAFjzBDuveU8/W6SN9MJU9NSZ+RmrMSawxMG6CKq7kTxv6dKXl
# DATA Wpeu2HD/0/1xDy22Q1C/yeFC9A/TBOiqxHDUcxxMurm1ThXARfSdbv+g1d3cenRVP/R6rQZnaFh9rmeMpXvzWHcpnHimcIAq54Be
# DATA VjJCUoJyGadDk5dULOMFBorUxj0ldJcu6YrINgA+XnCk8f5BhTEWl7yLa0JFQrEyyO7i+GGFTPIHpBhT94TPUGn+Ino84As6BW5o
# DATA OeoZsthP8XonOURC+onnQqsmDgRn2+sZiR0SPAOvfkJDB9VU/ALk16LToYC7iXNAd0tyWu72KzNat7OqHBUw0/Yc7oLi4KolX/6S
# DATA Tt5n2PWf4Ivf81h/x6v6e1wJvL/cghuGGde9jd0P7m+/58lLsSnW6Tr6PF7+naNzZYmLl8F3lgTHQxKhm/LE8wR7FopzPK6ClqzM
# DATA EhpMICKrHHxBAnrhR+gfW18IvIbOJw73NlrBiKgderViaWJ9IR/gtf+nBO/hdD19bgy50vXTUdmYWxRKUh/jnfdF8t7Gdxrvr995
# DATA sKH1JOqB56mDNwGT/1peCkhfCTH0mF8XLgZRZyNVw5RhRHv+ORrZfovC1heklfgBXtTF5Yp1s6TNgYvX79M5LiXo6qpHQ+zOcRtz
# DATA 7yu2p1Mn2Lumqj//D772obaUplasFz71BqC+/pG5eGuPetUzaTjVMRXWoLow1S/a8d7my7fr2i5usiDkwjT+Dlncj7WOKOBjxI9h
# DATA TF/Q0NWgfh651dptC5ayZn7SWrlyVY6m3TmGaMaG9hCocZGy9bIVdmG0hKXDg7gdEDbZ4cm49yFsMhSju63Tg3arri16mItBxB2U
# DATA K8lB6uvTqUc1ilEuYX3OuPj9SfaE/jK2GopEbcJA1JFqPXf58t7vj0KvXraadSlZCbG8AcmtqLMFp2YYCdiD8YwegMkaPlA/4QQb
# DATA WEvizrvrauZ2HtzdsVwXtIwDx8o9R4QIadCo5rLtDHZzLgUIEo01kqP1BAn9Ge1RIii1EcxhTaZYGO6iHAdEQ5APsUM+5ctpkqSX
# DATA qYeX0eHf66Vek0eIRtCkpbHzXqFTpAfG7pSi42YvEzqIa0HK3C+G/ccoCgZ9l14MZVKboCO0lLoLTSVqHVrVI/R9LSdJyVudMrjv
# DATA 9R8XG0q0GQDFeOh2VKIpXDnNpL4QMgweF6w2fvkjOEE+UVzrj4LdYlLGBs7gYswOgVbgGCnqF0zW6mnALIDAtZ0jOpZ/9nvJEhr1
# DATA EhT906iwSL0iRofTiAK2HpvmCgx6pc576y1eozjsGrhdsJfwKPMfalfv3Dxh2cYpaKQVQ7KodiKqlVIH9QO7mGoFGLp8aCNr16kE
# DATA nQ9ApeXv6Ae9D3sQrW9gX/mL1Asu4nF/q+GTmCAvVLXrxXBXAB7pFaCz3Fea4KTpk472VziP5fj04Mg4Rh8+wbuhGErx8O8h3Am8
# DATA 4g7QPKTucuvzIdXJ4auQO2JY6hDD7CD3BrQGjKfBivb08iLCXLpfLserFMP1KKRs72vRL/Eo0IoC6MGeDBnhaQM6O+qong3RhZer
# DATA 3qfoT2gV2b5217DBc9wlHgN3y1kJ800RVU75VrDEXueIRAIxEfN86c8G6Dj2OItISoY4TEuDlxBqZI+SjtDoqTyOIWun+w531R8Q
# DATA HQFxoCpou0/5A30Zwh02xvEiCVSH/IFHu/NtqP+HD1Rmyf+gONdvlFCsrsov/9FyMVJVKmaOd2UlnanrKIimAR9HHmg4JInO7hVr
# DATA 4JyCrgmEuT0elG4QmWTprYO834V8amKC+EtT7yI8WJjrkFASeb/7CDMF5c1h1m2NOo+y5qgv46RAEHDKokk1DLVyRPqqkVamyPM/
# DATA ZYHYOgCSEP8MLKw4s6jIAOs9Xsa//A2cO3RreYrz/UyYEfVg9aZBZhUeh7M7jEfXz1Xd6raOd/wfADst7rArprtztcAU0MvGo2EL
# DATA gCSIErRGQsm1BksGUIRg/q1tBtAEj3sQ4kt5lLqts2yYJ5DJNWkdjQDHvN/DBLLoJ3qDwVooCJ3QVkxDxlITc7Cx/E2fmPq72lnr
# DATA tCuPUvuCnlNYSLXwu8L36vV+SMQWWWcxMXp1fyMULnHE9zSqX+XW3H0pFsJeAwVloS4RV2hG7YGHIK8+hoKojnrh24o/XXfjt3Fc
# DATA 9j4KG+481ehJaT05n1hNiLY53N+ZZnJwe4Heqf7M8utCyfYpSrQvcHeCVGvc3LXOD6UN2CY/YkeRP4Ka4Zkx8rCB4lkBvyVLG13f
# DATA f4s6N1JbIi9+7igiXE8Yu1gxuyiDFumdF9wjWSqLX1HE4Unlpp2cC87Ngc+32BGOnUy+kTCqLeEyMdBQp1dFZ1czvYztpe7zjwhE
# DATA qd9tG9QmJKcF/0yd5YQdvaSAUI9qh38AhfLLH+oOVIO7JUXfa3lCt8ou1Hb/8oxiIT15EXFzLzVzDvY0yzl5VNSaUwpkTZANbWOu
# DATA V4RFHTDyCPpHrK7OPxvOsVM8F1rVIHiplom8HtimjRd9IfshyQkeS7HJKgkd5VooadXniE7UZGzEbfQ3QRgLR8wrVpbOcNQonDLj
# DATA payRqM3eclv2B6HLR6UZ+TJ+7dUl8KZCLdEbf74ucgkOBznHzdddS9Nz1G5g/iV1NiCOd1bSQRoikLNrsQbYhGTUx3rtQPUP1yFp
# DATA bTrHE+yIhblK0gQwBa3emeCkQLECndQv1Yh/jaYPMho91W6qSSg+PQu1UTohqEu8ZnPPcQnAqE+y0mpygQD+wpuA3B322yjpuK/j
# DATA xGPL4EzprR12OapM2bLDF9dg3WEKltSxPvhJRkDbBKM9PpU6ITmTyFpF11xjvC44i3XO32P2+QGAw5aauRMlatp6ZCeHndMW+lAX
# DATA C1iie1zcuyHqStiSOJ1+X2HWAduw1UvGrJzRxy0yXddLQDN02WfK3eMvtxsfRZuRnsnBFUdMAdm5kUv8j717vebIyHHd80MRPSR2
# DATA iAEAWEX/O7ch0k3b9rUW/N792xvNnd313Q0TD7O5sYM7lpkowgPBCcudseNCJXsRc52xPJS3yU0FnFotccD5tDkU6cGxTxsblW++
# DATA FHFiHC5z2skBrNqNCiNVXx43MPL35kLi8Q2OVYKJ9Owx3CsNCmOi8aQdJJw6UutHB9/AGfirZKl/7do1eyM2sywDxLczQpFg5ODs
# DATA Uac/zpPNu+vvbFSScU6JEcAf8HEm0kX3Rqz7U5tlAGiYokZCuku+P+6PWsn3FEnAwY4L+RjjwoeZmtpxhtHnHUQtguxdbb7FYljG
# DATA eGDDzTkYkVhAxdt56E647+5RfT9zS0rtoDuZeJOe/waoD1L8Si0m96xogbBcJbizGR/abqvXJGBJ0Cs3WZov0dAqNMsQ83940sE0
# DATA 8MKVkzFHmCG0G0DSWnHAP4SKsklV4gupVqDbg801oT2oTMir2oZABYLVPO4AThuu6ePWsG31CWD7LVYJk1odg014ONPKBYLHP6EL
# DATA hlT4/IGsoxQp9lQbeROU0p6ry+cn5BnjaYnQT8Sqx39W4FPoWXx5sjUSlgMhF0OKU3yYkj0DE84/Alisjx5+MwINJ73nHecSUi1C
# DATA v158+TuyYoMSSknUaEj6JDIVfGGBizdGkMSG9ogCkzHfu1kqflg4en7vjj/mpX659Fb9YY3+LJ8vVyjYj76eZ9Da/ZOckX6A5ov4
# DATA UMnMFI5P01bTDtQlt2CswRfsb+geEeGk+N+94uz41ZTnNSiSmUfOlOv0G5G+GbsEndbIgM8eM4niuUraLYFHg7rHD0oICua4pdfU
# DATA kQRxUHtL+8mlZK28V1/zxDSoOJgV2BP0Zur4fsVeEXDNfookzMvN8UZmZKA3+i1pk3jg4PsxzQJ5g/T2wCn+3XAMRVI/os3keCH/
# DATA lhX7LyggnTS+mrIsFnTubh/5hgurI7DpfeCSYeQbnWXHL8rP1+UXlaAFa03y6VQUEj4rmHtA9pA5mVMnYxOpd65rZ+/Mb4WdJafs
# DATA ABsU7NrcAX7P+kMYV02nG177aPhTU+MUMjdX/1N/4/ozZyflAoOUfQ2Wwq/KR8ekBRWLMX9b/K1xO4Jp0M/MDIhC4ZCEH3JApbGW
# DATA LuCX4ng3UKz2P6IO8QcUm+nxp8CA89zEE/qci3IrQH8xQYez/eDJDolXAFXsbh7nJdm+WRIjpzUlE1FBI6Chd7fVpHZ6erb83SLf
# DATA mUrVc9PLglkO5vNf1fzQFBjv1z9gYOGvg0iOL5AlfYL//eGXz1jGuehcDgboVbFHyU7YN73RsD1Hx73A5s0U4USyA/1RhZb8+Lch
# DATA bEFxhdTG3wRz8z/UkH6NwZVPX/7s5X9n5q3nR4c0RLVuf6K4FlUBSw3gOv1DpNhPVE3PQzHqMxPzwgAvjYKoMXax39rigEEBLsuC
# DATA wuqK1j9TVah2Xlt646qelcMTohtsh/zryO72EJHVHqLXCsKp7oez8k/OiAuIIqrNfoEnHzoj4gMxhiK9PbtYTFHOG9134SWKvSOd
# DATA uLqo68Z+FJaAlJGouV+RnI9d0mboLP9FROn6Irael8+Zzj4O9JgB69KqTKPb0pkBeOz03Bk+dqwS3I7ybAOcfLcQTbJcNtZ/lM9A
# DATA FAOn6RqAHn2YneWlvUtcDzexLz+pZU9GoAqez76sffmk+t2zXpiLNNReD9zN5jauz3FwhKrjeKCd6anWe5+TaQTdUMn6Bx5hpMyv
# DATA R3zdgs4bD2XN8iHVO06EY39Oa4oPpHZudKomCrvxL9lAofRXOXa2GFcj17/W7gsqTZ9qlFLCoHZnVfsrk5yOxUlpOcUDn0Zs3e7n
# DATA An++iOUHF9SA7RbaeBGrJbrIU1xgTGdxlaTVVzq4WM8YGqyzklabIz214pTv7j5qtPz17gS7A5QMBUEt1ge8aL4cj7Ova18o/sGu
# DATA mIA9V2tn2QD+YEWV8BS0AhWc7GlFc3mOFgft8GuN4GGRK06Bf8DPtZP852hWg8MdkSkSiJVSc/YbcMbBcFEbIv7yE320S4wEIQxG
# DATA nGDiUpve/A09K3t2g+/j2C1oRXxrcfEgKMYNQJGiyh+NWaLotHfE7SJayY6OMlQQqs6XtOZwFruaZ0Sm4mljKtb3wI/f6/GgnGd8
# DATA WAtX394tnhYNF0GrYW1N92iA9NyJsw5DkKhQEIPk1AtjLUWi912GzsU9RABnOqkI9a7Tt1abGq8FGDUzCqVNJQFXIRVhGg82bTTw
# DATA ilLIvC9w7UAVyR8pIgWIzUY7caQah9zEQD0EjHC47zTDcukr6ks1zBT9d0AABeL1VpSzZ+iIUl6Mb+Ni7C3t14YGrQifVJcNflFd
# DATA l5HLIdpCNCT1a3Q8JCBx/ff3GQ693cHHak0hGQBggisZ5Qk6yrXabXyiBLLsqPNhGrVOfvlvhTsXNvtPFPWDYPpjjNVS6/MZRYFq
# DATA DVVCO+gFbBTcIhiABuUQTOtj9KD8mbwzfSIWhtdhjycQIrnwL79AbdAflNKDcacLiTTQiCBsPrsnnZxZCOCEgAmhj3B14OKEyQGM
# DATA iwe8Hg76XTJxw4mpZQVR3xDyoWY9oA8CJmYbFOQV6KkeAQRnF4J3VIU9THxg4scArlgdiLVwhBLiH8Z5fulSLODRl75sAgo4Q8V1
# DATA qc6XNwNKmIJ+P/3mN3VssiFRecrEuK48P4y2AzolzFKyi2HFeJPfj/WZU4GosgRzJethJ1P6zI2bRcU4nRRCHU5ige5d7LsFN6Be
# DATA yMlhp8NQec25Co/eKGMonqgpaxmeEU7h/8VOCLN2hXNuTI5D5I665Oa9nd31e7c2mrvf2dqAZQVupnYIMjLC6e0T2P7hSdYed7Nh
# DATA OvG1hvS/0kG/351BesyFSRJ25lPz50YjKarC8KByQQfEzKv5YN0otKR+iU1Iu5Da0oRfdg5bnifQI3yFx64Rcmxs7VMy4P0Oceqe
# DATA K7H0BYcHO95T0w9fgrXFbXE5SW+EtpFQ6+oEj5KZzDjTPis2oxr/dWMNdl20Qn5QF5lvUKaMcBePhrvmyHaI2OrPhHwJXzjaMngw
# DATA t6pstuD5RUzwfB7HpEEz82ccoz9DuJ7Cumex/xmMnK5ih90W3cWcFqeyBjWj5jvJ0DFPLL+I7aHXEAgnLrZMn6Nnzo1FgxmKKIrQ
# DATA Nm9Nu7+BtYkAV9zQBP5HvhWjcfBzLfWA5Y+A+S5I8R7Vn7vTWE+Q38QO/4kbSOFejvGWK7FMTfwUMLqGduAIzXsN0oZXEqkbbezh
# DATA ZZ5Uf+V989KqEBuygMg8FZG7hQ8ywtsBunpgeJRf7kKxB6oUywaFBbeI0RPSidV3FtTlb/mCL7aMdO/dO23vZ5rfMer3+qRq/l6b
# DATA VNfMj1X14vobrYN954n+e5n85ExjcTZDqB5TYT7DwIinycXOh+fI/p+SY8SPAQ9FuwJYPPVPgwiJvYIFAEHYDkuGTpwbT4l6sgzR
# DATA O0b9X/f9RlGWIM9N1jgxDbqZXkxAJzhBmb/Vx6RZQ8WUVWVRhihw8KprPYuO9lVPaFTQLd61UIr/rLhn9Y71vIpuhYn2xZqpxUdN
# DATA uIbSNZAo+DMI6ii0hAggXrxoxnzxpdsmoT9en+zSH1cnf8sO+g91bDN2Cy65HgC4ScYT6rMj4aw6LMsPmPajvuLBXgVP4VuKfw2a
# DATA tzGtAayy7bgHieQe6Q7Y0Rdwohh9BjqCxQw5dXUeqLvzr/F40McH7ivWv1pM6mpVBviEUEKFK2y7D74yMrdSHlFIuxMfBBDmFufj
# DATA EacZiTkMgiOhJUn45Xk7ITAJRnCad7kPuTanJ15hpMyfwHkHrGyFR25cix2aHKGTs8KBSqIkDWW/6JPAV9o1NpgZOQwAKlmJ7bXi
# DATA KrMLX0YAWOeZoC8ogAadulhY+kxqtqeYraWT+t4l6pjlukpmuGQHy1wX7Uph+KXwWw+ij0z21WJDgo2fCDGAYEdwFTMCcFxsIO3P
# DATA 4FlGyNOBXSTZzE+2f5hUfQb/hvMGPKNzeMoCsL/YMyhumYQThIgQ9Sag+7QzKtqSbP5ouiBD03fxq26JeWItsA4vykIbnCOBawEB
# DATA 1eeOm42TDlmqg2jNMMiDOiUs/fjAWvrp5/ysaZZ5/5nhXgQ1V0gdDqqOdUvHiXId0mfb0Av9x2UGntB13JawxOWxKBNtrmNeidgc
# DATA +QfFPqZSiemNbuEUedrXutfTVk9J4O0E1B4ibxw77VMj4LoIyczhX+1GLl3DY5L7nB6DF0Im11TDv5QAAcnbL+LEJgRtenQRDPO/
# DATA 4M5ljbsGLGOh27XF2gNKU2eBrVUwUXI9f4ZetoShRp7GU1jm9FmjXWXuJ1BB6IwnBJOY9B7k4JYud76bmXckO862+47gq2u5gHc6
# DATA ACWjgz3jQsAlztfgzaaTWCdiNmZaNkdHBJ/tf00GjghgvuI7uJcmMc6nHQA0JnwG1WdNCORqEnvSgVwlDnYBZnWh0HsXaYz+cWDG
# DATA ehY+HNowG0K35+Kn8Gbwo/ZI5qbeUAA+V2NjTIsgksItT2VmSbC6lJW79y14kpbV5w/aDKLpTAgdzkokZtMHoPIRguzQZ6EECdCB
# DATA r7PDQZDpHKwzQCRSNypXMnH5aDDoyHCnbk+9rNL1eL9IuAoJcb7Q0f+sYaPFNENho6zcbiE9dDOwFPcf9yBlY681yE/6o9D4LTGf
# DATA 00f97vhUHzfWnWp0NgAVU3rQ6bXRXEadrst8g2Dop3WqJ+7QWGh7pdB14rf2U5AIX0kXl7ietnWX/RgHXCyHNFn3SFRq5OiPics2
# DATA omHw3jXRD1Kn4c3DaOxOLgsubdBE/1xNud+RGK4g/SqLI0tjktIvfQw2x5QFVAdBaV/KYdbNWnnGOavrCzMdLz1w2TeTtaVA02ju
# DATA 1j1FuMPOoXEIVXu4/yijPJKKsElxz13w3UCnZ555Y2Ij1/CniV7jNsvFvdLxZhRhZmLL+EMnuszVfcFnl5PSUqWcXEpKa0mVL37q
# DATA eTmYaLSllGRw5cwYTj9sMxhCyp4uFTsY45ii/WQCT6MF11XJwXYetY4RkZTrqA0FuHM99YRbjaEMHk2UzEp9Xg+BlLmyoKuWGmav
# DATA 40IhYmpaQusz13VZ1VVWVVRLj4LH5bfwxVv11mn76tpHreHp1TX1EM+JYw+Uyc6ORh41IPlWX1QRWKvBS3/9xwMCIi7Zyt1suPa5
# DATA TP1XSo9PDoe1Tt/mkVokry7zK6Q1PjaaDKBuvTmNOGWatgNFlIqGT7AxHwkLiYuLYbodurAteD4z59bjzPig4R/VwbD/5Mz7WaVL
# DATA /VA6qAn3ttDVzXq4kdPbJKBGiyY2t1cNOFhgNOp8jhhxBxzh2e5gymDdUdcNNHy7iK3T/DuC8RFUCFiKraTE6nKtN9dkZKQoeIX/
# DATA umYxWSzSh1jHKtHeRkt6TcE5pSQap5dO3yZy08grNY0YMnTAH3QHpcwuPIm8TVo5OOj5J2DuQxqQpGRjp/k3H08C6CBvlMpO0umm
# DATA gKMNT1q3Xpmpo2nzeRd/Z9rXR7VF/zASt+gAI4lYsVc0EqCMXCSUe7oDvFEimJ6YebaKXNOTyDs5hXHIBj4Shh8yOIb1639StfTK
# DATA s+RnrBJblKoIvMIdVGHYi1QutENJCvP9AP2xa3Fd1mUMYOLqFExM7ENTKjWCieXmg06vB/boKEkxa7fT6jB2PuDnOLkKBslxXnsx
# DATA /Abds/15RmvezBcXK9fYj4VXBQvj4eEzDXYs3xRCK5eKY3ule4h+WtZHIA9DXVcIMzyo2Ol1Z/aJntvQBxq7POInoRYPW65HHNbn
# DATA IpjCVssRKro4JU3fMtQ/P8pqTso5Il824tdOxkSh0WyDJ3g3khGPswL6rrbWg5Y+pMJ34n65LC1JKUKNtUbuCDWtx8mdOPC415G2
# DATA 3pZ999BIfbZsJKQp0ZShI8Q96ognMPOW1CfMc6aCujsrm0Qa6ixnCavOXZ+EQukc8RVzkWusA87EXoguvb5g77u4jeUa9IfHmKjE
# DATA 0leNbmEuqMt0Ujd1dyIXdf2yHLq9+1vkQtuDQj4rFq3sRBFQr8Ju8vpSDszPmZhSOIxKIIWEwlTqoKNQRhwGQXmOLpVPldxHSghX
# DATA QCyFg6oEkk0orLntud4JGLP/GbaIslRR1CvNkEcXxtNglkaF/w1wunQNvs+rfv4mjyUMkhq2OmpFHlCz71OriKXMrq8unoz00dbZ
# DATA 7CFr238nR+N63NX1KX5HU6A+rLBzEhqX9FuiFM/dQEMYSwOw8TLybSwGgclMV8UaamIqqanWmJhxZPErN43AYtlvjS4YmKqsUnfR
# DATA llRC54mDd30xeN9CTPmWDpuMa02jqAXsAU+wBV8DKkHqOXBcCH2BOhdgeUT9LAxeULdb8tx7Ai+HmbD64J4TxLC+/BlEsulk8hZj
# DATA lt4IFCZr8GFiK0JT8BxL6hfCJJWmdEzu8nX6aSIKI8A0EKi3jpSjpHZkLhjn6rw6OEuy1rDbQRmLeXFOZ3TWaovq+oj2OFB3+NaI
# DATA ERw7qvLOaaa+OgXpOD9ptfuPXbzZWgiz4PqNLv5Heo0uzvAZNX3+X9JldA6aMwNgp1G7CJ7P6GLMY9SFJZXQJOxC6u6Gmg4Qduuq
# DATA R2B3XXiDmJtWPYBusNcKuZHYJ7nfU3ewrp/hIUYajrZAf+j2x9ZX3CNa/rD+hBgwonjDQe1BKpHTish1oONSDFOGeBQOyP134yco
# DATA gqq/cHK1/ZyeXYwqzPheGemFGXrE0O0KDJHEUMJ3cQrAgz4QXafY4CmcISGSkCwqH9vCtoJYrX9J4Ag+3uEQ1AywGEDM1QzQUFw3
# DATA pCiqE5HOFwITpxg+ZQoQhBsB+NwdgC/71aPwEI54F/WEQA49tYSHJyIu7PYGFzYVS/TmNxYt4zVXsjutSCktYCuoppisbPvqJ36O
# DATA YTQZz6hLuPM0RtMr5Q+ZkjvE8yjXTnxTWNoNBP+ivHHq/Pudevp7HT/3BclgHpAmPrJIuU7SD99juNfOnlSMJJihabBlEKpnwubE
# DATA suG8mVy/BDlw8D9THMMtbBS6fL94+ROdA/bXNFb1wE1fiy44YLyJoOTo3Bl1t5eVRKejqCdhygzOUAeTACVPyaKy1L+6tDQpHLiH
# DATA 2qH6pFWiiOLtTYkE9a4k5E3RCBzwyxE/4mhOjYpOT1WcakJGvOCSG/2Gqkk6TWgyne2acsSuJ1zhZJorhZREm/pcsoB0dC6JTKCI
# DATA n67E3YaTKmMmz9MOXDGzBnpRCktA3TIFYaSoxxz5wF5q4uf4LyIFJ1qswJvSyvIbhiWr2xlI83kCvCaB9F5n+lZKaOStISgbMWcq
# DATA obljpaIumP1asoEJxEBYUJ/lCPqOnmDdNkNaDwCwAxthiQI9uke1OMx6KG/N8m6XeyEuhzKC9ldy4/JvW76sqhH/y0GJEOp/fv98
# DATA I0t9Zf5Jca9/EWLM6b828B9FbU7adCfxldxh8WrdfScYASjF9D28N/JAhITYImEKUKNBMAbusEil1e7kePstCWx7ods0DIUx7bW0
# DATA C8Qs0eyNvSBuXhAxXREbAsuTs00IRuXvuYFeyPJgeBI1ysoVLhMc8f8cZghHiFPPC51DxXj+0SPfgdT2wqDUqfhDm9i+SF7+mdG6
# DATA YFebsJdK/INPgP7wQwKtdpWF85tPalwFaPgsglNUI8glHXWg6QD3IF1MC3z5Rdb7BGeOYJVeFCb5KpSYqlV7zBUgoMKDfWPm5gcs
# DATA l845L3QYNOnM9KGtKn7DsLVKejIWk4GYQj/TOHJfR2VJjwUQNQWulH1F3/Rk5c4UIzSvAzb7PBEqwNlTHFGlEK5GHJJ3vlzOPN4C
# DATA uAy9Fc1riY4b1ylpRVA4WFk1pJywdd0I5HMJbQyXzo9xP/9UBM5wAghPG4q6SafH1ELzvY3vRLbB/x1v+DmpmiG3LTWprpGyHkcz
# DATA cI5QQacthgWQYpDg2oEcyJRJ/snEQ+uarXgwAZ6bMmPeOq4A9cQ43dnLILkl09976WZbCWFuxc79u662DNWxj1L/aNgSSAF7+5Mp
# DATA 2a/r7hkPN/vOVn9IYTcD9YcFYEL396372wgRvaL+l7p+rlgBn4SqC71c7bNT4ywVPxLZkdVxkaq44AaEMJKmxhMxClAixc0/6/xk
# DATA UPYLnYLC34TRUYr9TTwk9jBeai5Iw0LwdGZGqXfpIHHY+DDGoK5i3jB8LQbvQ/h5XjqcbybLsyeu7jK/chzkC/0xXD+MSTEw21Q4
# DATA tlKMnRK8V0Bu8DgQl0tTHEDLrwq85fHiCIhh2LvYF9NQDQN3pVdFqozioH1NOJX/Uf6/rwo7ajK1uAJumHOb9LGfgYeBMRP+4stf
# DATA VhLGWIuqPR14p68BOpB9l3Gju05bRfh79srVN56VBfurhLXPidcnXMCN63rVKW8fiy/FXVV9b/hdYZ8QAtBlj9Ox/tyyCwWkosV4
# DATA wuSzXam/wmacCWh6ge0fP/wJ5nsqpVu/lSmyqqOIGPZHShAiv0W1yeq6ij31gwKW1R9kchWSGV4w+AV/MCmue08II8gj4TIOwgp/
# DATA WiywlGP6mxDPOrJZouCYMyOX99D2XRPhMY0UWB84yTRAj2DHVFByP9qgRGyK1A7qLLMQeFUjG/wR7ugRMdl4p/cvMEBtv4OF0wMi
# DATA twxe54r10jD90aezXnGWhFTFMcUVmm/5ywvO/fmlS+pRJbl0ydQwCVOqV5zt6CBoqa9Lqq+DLvr5n6gjhEQO+KsJ9OaKqrmVUnVZ
# DATA sA33YWeV9BNt/czzx5RwnND38hphl51kT0qrK+UFkxQB5a4YXp/3hSLxrfs7u+9sb+w0t9Z3dj64v30bNf/UkBc9IQo/2NnYxiAK
# DATA cVqal7dvuq/8WjxwwSNxztYXF/WP+rnuxuTblnu3D+pX1lZXFotrf3v7/r3d5sa9283b9++ub0L4fnoyGg1yVTeQml2RdGv93sYd
# DATA W8y88avceXCzufXg5p3NW7awI2GNh9285KyqXXnYWnvX63DLeveDzduqZ+s372yo3m28vf7gDiyNEj/GWTiQuxu725u37Fy32qcd
# DATA dDLRL2DFoiu7slYOavtg4+a79++/xwTRfHdj/TZWG6UL1tSrjQqRi0zMRoR2tygRXCg9D1qjUTbsYQDed2Hih1kN4akz2PlljJpr
# DATA 1C59M3UFOp03kj+vYC/AGlm767FR7h58Mj6w5TmxX7OeBAxGV3bUbR3nDaxySmJbrP9yAwFWVQ0hu7qMryRzgE+YGSACBPACmmCM
# DATA +DzItGce/dC3ZX7lBkBiYiQN/+rnSoLfr6cPhw97gPv6+oX8/RCw1Cg8boB7D6eJYqWoPWE5u5SEZAegdviDbIws0jk2nUHrDCza
# DATA anBghqjB32DVyrOra7WDq2tsZdPTovGgKNLI8aCOZIXjuvGk/bDswufwu70PWWBgD63WrWw42spOYed87/Foa3yg+PZ7DFWveiJe
# DATA w0/1Bn75SLrkDvs+rDt5wTpGh5J9UUl2zwb0Z7AqcmJ/Cyo/doBE8GKde/EpZhYglaBFlnsKUDIAGfsD9DT+4ZcvUFlNeluEcHoR
# DATA T3jKlHn0uhFsGudEb5OHPduhRnrOiK6Kpl9XNLyzceftnd2N9TvNd3d3t3bwS7Wkb6ytrTKFP251RgR0guy1pCPbOqdZfzxqrCzZ
# DATA SGQRYIAh8opZ3EXQErrgqrVtt7pKzhSaJXeHsJ5Jf0zKJqEDnNFA1j0CJ0F9dfcK67dYK34RG3yka7FiEXc0Aa0SHvFiZLfxiUHl
# DATA UHTZOQIRI5uSiQwxA1TJfBGshYcnqoLaQNGv0d7ZWgKkDNg0S8m3nDKeD8K3Gsny6vLStZUog/k1ekuAe8RTuNS6GXyilPo0wZmq
# DATA WnwgE8lHuckbTm+sdZuVdFnriFm+zi5chf/d3Hhn815ya2N7d/PtzVvruxv4tHbpLfxXyQLBu1QkDVfV7TjMF5oJBvyrcDjBYPgu
# DATA LswAWlH9ZKDvN1768zzv1rY27jZh2M1RX4kF2/h3CTqhRIdyuaazoNuJwoMPvqTs5U2G72jyy9JhC82DcMMR01l2aqgxrhAehslH
# DATA VN/7G9ubb3+n+TdXlt5Q4oWaMkXbt95VEo/zpZJDOqfjU5FjGL7dvbPDcQLw56Pl5gq7wLfaiuaAiIE11E77aorBqa8EMgBzC7Kl
# DATA nYCNKCj0LVOFAIkJIOM6o5MkB7XhSE+K6m0PfAfUDaeULq9cqy2p/7ecmpPYsio1ntIKxNs/KdWWK6a5qt8VyADcytVZ8DiS7xw6
# DATA oCfo8bA1aFJvSqo06RuzYVNv/4YRDqE+xXjHw6KLiiJJn2KoODCwQZYNkVgOOr3WUK1lf3jKB6mhGvBD0ORXL7wWWvR+Ao/8GBz/
# DATA HBgvMJxCmMuPdd4VicipFrxKGx5x+X+QlgtuXdT1PAOG3y0dpe9s7CoWBvtocbm2DALNu2pq6sm5nqEJPLtllrKeHHbBDwIkH/V/
# DATA kJgOxYlyuWj2VpaWgI11UKlFzSv2+ah0ZXlFKyDLe8v7QGdrS0vFMyS4uDz57+/wsS9FgE3whPJlAH2Fs0QM5JV3s2xQqvHtjZbB
# DATA ZSsyQzOvwccInv2HRMB6fk7ZPl9+ekNrCykm6VOdQBrXtBJly5gR/t8pWw4YgVF4rZIOVbsp4C9O8Feyd6i8A04T6uBk94RLQOt8
# DATA njZHhwOixvnut3CO6+riaRZUhYCnk1LKBQBASpZwWy+p2yLKCfr78gR40o2HPVF0r17fLyyXRg7uSHOGj9TPY6e/qQ0HIyeCFCqp
# DATA c104StOUOENyfr4gWhn3Ok/qi49aw0W17xeNdWBxOO4t4kLUgLlAWwnqspugq+gf9rs3Fs5VWxOt4VAsByfc7qYbZHvKu00pX0Sa
# DATA GnU9kSL6ZRNuRQVfD4adR+q1+63uaJ7gGVFb4X9XqQhIkitJv3djQQwBr6Z50j86usGWJUUYi+N8uKg44jCjGVk8GZ126X1rPOqj
# DATA L6L9JIO92ET4zrWltWRR/acmPmi31c231Vbr8DfVWyQWVEGMr96n27wixbzXOVJXku7j1lkefLUNMDTDbFjd6qvLxRlcSzqHI/aP
# DATA rD4+yXrVw2E/z/mJU023T1qk5Lt/nyw+gQkAH6RFTRF47nY7EAKpzqfmQb99RqLZ0g3z/ng4OGySrEQnWrK6tJR774HnTnsPrAn/
# DATA qi8uTqM/7CLSH1UwmbjDUKN4+LBWeuu1x1m3W0W0jMWyGo06Vntn4D1+I/gEBgtHOvl6JN8cDzv4n8WkoRYKy6v/rzaL4kWks9nc
# DATA ev9q897G7gf3t99TW9RCiDQ7g0dXmxmohvJUFr51/97bm++AXgzbTtuKOtFmnh4MO20CFcl6rYNuBlWsqRcYEug8heSRwM8qsopm
# DATA f4Dg/efSctnLRqDRr1HdtWO1VdSKoxOrrijttUbphKsyccvnrjkQylZ5NOqTZfjABezH8TJb1mZzN7s79b9d0e4G0mtsDsM4D0XY
# DATA qSVenH7rpg33c7lzoQAGg467za1HV+uUG4K8tPRV+AUlecPMe4xBzfCpxlmE7GaeBVv1IEImYD/njgiXf3BGJgcu/XIv/Hbfi7fv
# DATA D7SxW39P10lJEZHcWaVYaSA8JkGCnecfaEdzykvyNAHaFpNH/m/Kt1ftt0DLkaJPQJGmLsvl8B2mr8N3sSa98c22dkvypsEvp7GK
# DATA eb4DB4GZ26xC24zqhr/+jNrNFCpGnH9/nEEoBRmPx3rp8M/ozGhnR8z458yShtjnApeTtAkqxpAICWx/drGopxbvsReIZUwzXuX9
# DATA 80JHTQSuaMb8LEX9goCc5ybC4CIZZE12liJ0X9g1X4cLxWwgCqdVJgWkLN/9Ai1qyGKLbP40+bKOBNPcPIdslHSZAjGewp8/1X4B
# DATA QoqHQOwCrzl283mu85F+8fJHHD+PEfazPABao1ELDOI+VJnh6+WC5H/6w6iFU9RK5lwEHhBmXF3AYY/mKwErZWtSVU2KW0n5REqp
# DATA rcmUXL2254WpemefSOjiGMuTZn2Q3amLkkh+lh+OQpw4fhwcIRHLM5UsNDPbBjARIwbZhHkYNSQvlw68AEAR78UjKPp4iOz7Ifrp
# DATA PqzVLj+stTu5PWUqCZp5SOE61BCewCWX0tglO7QscXe0aak8bXvRDuKVYAB3M/rQOQbTXPh504wrjQ5oloDtwVYy/dXCgCDr0Bom
# DATA ZhO2AHhrB5w7rnsItmwohJxPMGJa9yMXqC247Pwm5nfRUTeSEfhpOYegfq4WcSn8Sh+zRV8fP25OryDck7o8hPOPkOxN5d9KliKJ
# DATA z/w+2A+D3qkK4jN7gb3+e9ufQhdifZzGZCOanj07seBqAPrG5YqpecpnckbFl/5Qwxo0QZIfjVmnKWRpGWl0zvS54FwC9Cf2DhC0
# DATA H5OpMQJRD6ueLClZSg5UPZksOD4dEaGe/UB0O7NS5QZGXrNjwRcqIkwtROg23liUokiSglx1iqyeYnQmWveeowLvc6IhSvuo01Q/
# DATA Z/tfyLJieavNOQ3TqTu2UHTmxFYvHHTFuw0Gt+iysLxNv2iRsxjMmTpCnOmKf1cqEEJY2kOmK3x3Q/GxRu4IzmlhRj1tjXltnY7b
# DATA Dmg6o4tx3csuSI50nsjk+AuFV3bApe52jk9G+mpQ4eOqCeqtBsfygA/jonq+qCpfhO8WoQfgV9ZuZad9yu+gC2ejw0W6uizSW44L
# DATA 56mADvTHo8F4VGoNj8fg8STjWAKTCvtPkjcx/6gNxz37NeAzDNQosybVi8pecrLQf7KFZflKuVhzLqrfpfIbTwaQ8HCGbGZ3Fai+
# DATA P3UlZtpocEUy3QVrmovwwWPClQIzwtfYnsb15jbzUVuNswaKwkGpvGAWiGighPfsoxYEeIAUFeSdEqSSLCamtPpbFfdlXxeyaMoY
# DATA 4wEC1BYOzTak7p819ooJx2giq8l0646S5clwoKkjPmpRkcPrdbvAI9JWl3Bz+NgpRzVKEYkQs9f8iAwlXz6/oUdGUp+T/sdeZR+3
# DATA hm3SD3GPdev2nd7wakHR8064vfB+20s7A/im+j38L+olsDi6Mp/0H8vhaMgEU98e/oUTQX8B56OXiPI81t4M7QxQ7oFziYeYukFV
# DATA PwYclZwdHMwvJwyOKi1Uz8nJKyIWHgRVJRQCXsdFkIVZ2ga928Nh7PtEXJwcq1b/dhXg3JevACK/qe/VL3a/T/Bs/iEayv6BMmRH
# DATA B6Y1BXOSclGHCig17ISa9indEGuurSyU8b6UDltqZt4g0hA0TQo3uqKFY2gdAp9uqm9pACtp8Yxur1cxDdTHL3+CoGU/9BUcvYy0
# DATA fXhbrIW8xDTWWJHZq2/jcSb6PN+mRZxANaxKwq4KOA1qG9LxmAp0AtiPVbCbt0B+Tc/PaztodaqxL8NkAmAGpZXrFRBQl8qBZ6Uf
# DATA 8CMb4ciKoD215YcjqreSrK7CRVwyMZGKQNP7dx+9VXrYvlx+WJP/qNqYw/CAQ3hcqgsAut0EFPi8dqyIZgDSEpi/ea6KVrmK6fBI
# DATA d+gvL6/TBpjismTl+mUwKetY+JXa6mpt+bJVzgvZJXYu0WuXkcpPxNHiZngnoYc0goOrI9iBOWm7UUteTL7cffNRsCNvJPfWd5nm
# DATA foPpqp/i5hSJqrVIhkLXFPKMdPZICTuP1bFS1fD0xKN7RzyE+L4tHo7+MOH6Am3j7/QQ1EMvgfxzg754oU3Hdv1ooPwUZbX5Fs45
# DATA c1jaDcQyNfzZzSN79R7YtCcAoYlaLfDayUXMPGuhsYGozSd2VEdb7/RycKFJCbJWHdEyEs3Ejrqa/QKw5iLjEdua5zAc3SbD0Qxz
# DATA 0Qbe/oAiXIvPbGOR+dK3M4VFN6cahC4CIM0/XqEavUxYTQGN/X/ZoDRFkik0CTgmHrirfI7oj8Cr/sjFX8CJbaIJXwEX7kbiVO+l
# DATA IUaFqUbtJZxNnYcVZtJPiAFTHHUYjmflhmlGQwpfzJVYPh71YfbojO0fHaUFhmZkhSDx/RE9RdQR2tOzoL5Cz2zkhp+AHALe2T+U
# DATA kJm/hcDMmKO1FwUdw0Zj/10nMV4luTQ9dwCkp7a5E3DMcDjAAOvhzWs+lwB2bfAhBqPO/BGNRfy7V+gHKQni1Wk1wS0J0hrxtTNq
# DATA BON3X0ney87I+w7cK9H3x4nqtpPYS2Nu/mGTJTBhZFSla4HJqMXwE0bhs3frnygi+zWaGcxM3kiKgRrjO4qAqZx84kocyskJ92vp
# DATA YyrxOnujEjcHQnuyrvZPfTqaBxmYPbvky5/W1CYlH+UzVIaoLgZUFPdJIZZypNjbSSmGk2RM6QYownjdpsb5t5GuLi0tkdn9yVnD
# DATA BI5jOAM5J2JpP1KvAGbCe4z+kKqFZWwB94Ji/U0M4Grw3sOW7FPaCZQ2FnwTEQJPBC7Id1T92tqqftrpHfTHvTa/uA5vZBY4Wafl
# DATA l7JuGYIRjyUCQnzGS8yO/paNug7wGFaUlhdmhRC7/fICQYziWKxI0LFfEi/2beeAUhvxzLd447/FhACcmfkr6a7tmom/3ENH0xj0
# DATA OMd7+UsaWcwQ5xkwyqkJAilfjcLy/Bt7cP80Wd/arDjr8wLivQin52nyN8PWmQ1F+pyhydFM8WMKRBJgO7MmhxapcLLcGBwZ9zY7
# DATA 4gaHdWTGlRT43vK9xkJ4iuuZObn/gGm5n4bUkphAoFry5T/5kNeOCwx7U8PsGhKqCcx1d8tHkq35uEwaARdbBbx7Jbs212/f3bzn
# DATA Rt/NJ5xYFN2InGIhyoIEB0Fe9iLUs+LwxW7/+JiuVufCxRKuWQRkBaLZQCMQnStR6EkVvFmh0OoSBuHBIyyqHl1J2VUU1Bt9nXAO
# DATA ExjC63GvC0JuPuoPBhnmpeXmIQEM/RXEwRZ6WmqUS8YFaUtAp0lQzbjbOe2w32evz/09T/P+EfRseWnt+pVrV1WHTtQN2j6YTCbz
# DATA 4XQpMUn7bNDQ+TBr8JGW9R4RAiDintklXUwgIuJRWt6PqqlgufLG3lEq3Ng5GLCOB2L8M04K3NhjDJQqhbaQhzD4BFtoFMJWzOuL
# DATA apUX1SgW+UFBze0McCzyZr/XkNAd7QN2qO21EaIAk/txLqATtUFHJ2fpxEH1IEiW2R9Not2g15ibV/VjpCgMMLDSW3dvV3fe3bhz
# DATA B3V542E3qR7lO+ikXl9cBPflLsgWMHXLi1QHIp+ialPNCbrsLqHegg1hSNQ5AZKMhpRl+Cqdv8NRc5ANO/027YVcwpOEPCXABoFI
# DATA 14F61yYEidQwEKFKb7dGLQjEjZOWCcOvL1+vXUtfmcjIQH1yim7qjfTK8srpAdWmgRbUHO/+LQzzwe4tWEdLX7qH1vlcYPBMaW6e
# DATA BRwcNzs56A7PkuqD5JvfPHfQDCZJte08vH1zEizm6qy1XFmaSDFW0WTBXNOO4Y1Tf6O2XFurtrqDTi/7NoV51a9cvbbyRnb1+kG7
# DATA 3VpefePwoL16dFW9Wb1+9fpq+3D1ysrq6sqVo8Mr15aXs9Zya/XaG2+sXj9aPli9dv2N1SMQPefdt0UTy0pl8T2qxlmHrbYd/EW/
# DATA CJAGNMQUSE1PFS8/zU4VzVQHGBhB7zK1JUdGFw6xBtQv+O11jf/BcAO/uNoteGBcu3aNXgF3g7+WCgdUTCYW4Kl62EW4oWo+R38G
# DATA cNj8eVQicOAEC1Sl1JQ6LA6Zot4gUeaH/zqKw/C24jkgyvckwBUDWRR/iRFbOlTbfxH40EQ+bWiRAvw7gtcA7HR9qZKoi82kEFdL
# DATA y4ZS2CUbH/nwfcbik4m6j4m6+NDIdxRY78hfL0hWTKOoS/mexJkKfI7347wgXKOQeklqaZxfukTf7mk5Bmmv0Ps5mhM3cgRO4fTy
# DATA e831QTI8IiRn531s38VEjmCFQfpYjm7buIDwagf99N1PqYnVvg+hWFjmO8rAFvc6H/92PND3RR0ZwXLA6+Xa6ETd14aNN7XLR/ak
# DATA MyoNa/0P31qqL5fLtUM07ZXKXgn1qoh/OVzmyiwus7wSESxWXMGCTwidLhQQvL0MR5rhCAZpubUR7iaeX80T8iUktUq9YK/Q24Jd
# DATA QW/rK7Xl5dobfDQGUsQ7929v3HzwDgzsdNwddcA8CEGnSyBVMOWl15fq1+E0BI1JnbQm+s/FcXswTayIS8HBHrkFXSWcXtCL1dET
# DATA C/u/aF7Vh3gm4tMqTGp9Ef5rn7Fr2SL9K5WqonENp34uKkLcda8aH4vdxHmdU7yJxZ5NJH67/hPWmhoE9H76S/hiAlgsqjjMEkZW
# DATA nVSLe/vCqo0gqWIXR0JunUK4Jee+E8n4ikYKp9ary7AsSzccOdpo0+zNnsdYmUIcSnjQZBENqEwrSfCNurzmzkf948V8PIDVQTzD
# DATA WJdDzg1q9UWYBy19xbrBbK/g68P+MDNAmbHPYR3dUvtx0QYVeLCGMTryvH0iGj88CyhoXLwvh7cgTbf7GiMxGBnCpRQvyaibw14t
# DATA OuBFaHwR58K39eXaynXLt2LEuXAxLkOB3+T/adkMBT+jV017kb2DsBAynOmc7RWn5qK1zt4BF6zw8ePHusJYFDj00WOfgmXJBXxV
# DATA /jj5KiDBrd5tNih4gAoekkckgRyIah5uOPzyq/ZxwRHmOQIKTpPIohKDFdXldvUrRp2FKWjgHwq0XxohgWbjyRnNxZOzsLsENl5P
# DATA tB497T/uZW3RUzS+6sUqz6lzYzOkFE4fDLt5iKc8Fe3vQrcvmSHl3Gl5i9Jck1nIfUNjD2ToaZvIqWAX4BQejDttpsOx+rMG/1kr
# DATA lcte/EY0c5vmrFMvO7G8jM54JU5XwzUYkCVEA301SMns2ErKVGSTbCVeKceCUi44WmbbKeqxmQgBw/anAYF5oKES7d7Ai0rcZcDT
# DATA KFmPb/4cNQ4gyOeAMlSivAywT/76g92mA70JP7Y3bm/SX4g3KREj4W8NBJmW0b2AAzLPXVROVe725vbGrV39K0DVrMRgMeGhhedV
# DATA vxw0XRcMWsMY4H2sqY4BuMo0PcBgNwtArhP+1GMeF2Aai2caFG6hXJOLDl8PPbleJQuA8IO7UCYAbd67gLNUkBxS39l0PFQ07joa
# DATA E2XSYBYggesEYX6I9lRo8LkRoIfZ98cQ6uED1lY8mNiJ8Qpy0owFx8e5JMDJQnFwqQZ9jkZqdmZtT4Io19DTZgbtftLjopLUqlo3
# DATA U5QQLJ3QjmhyP+lt+XNOcMnOm39E36uPo6FiTkJ2yj2FkRomi/pAiUzOMuv8j62jERyprW63/9j3WuDO9rttEGgfe6tLNZSdO3oJ
# DATA qytL6FiYHVWDl2t3Ni8UxdXnFND4GqB2PJ45l1/+X8aNRs0TI+rPMYti4vBuqk4VyntJELOH6vxUJ0DWLu2VTmk7gA8SRGfxz53+
# DATA eHgoH9zOwHcS96V4uv1BykmK0FGd82XcxebUTkAPMD3zTeoFLkDT9Ij+sEvAv8Xsw94b9iHvcCk96PTafOdDC3A/r/G8c3827t5b
# DATA v/VgZ7e5ff8+7kU05xmhXfXWmorx3kCVw5BS1JbbLHX6FTudyUy62B9mWHZkbC2ntxhKqMcpI/r0M9B89h9lJf6Aqv9Gch9c1SEL
# DATA 4OhkmGU2X3h10G31ehljgOoVPW2dJQcZADpl7VqygakFNXQ/V4glMd6tddDpYsAxY3kTKi9KE3THU3sf9eggoiFWx6jPO66T6zTj
# DATA Nm0YrdGfmyElmktMT7VuDLFHwg07NXESulmqocNKoFRtpz7cl6akWE1dAQDMo7sy0J59urovXZMjqQRi0e+6qb2VfU0/KGgo8WJ3
# DATA o0mCy/3tzY2dOevLcZtqfwiqetm7QQ6zbotTA1NxuwNq+l1z1KcNpbM9yRxkcH75H3by5lzf4tHmOP0ZvGzuFawt+AfpBwjvn6Nr
# DATA zQpFhLnxUzKRJN6IcUNU91rVI8wmuboCwVRubRDPyHU5j5fxGI6vwJ5eqP1wLcJdjL8M3QoqIkYf8IEYe8dEZJ+SYww6OBdHUrua
# DATA 7nu0fe+yHQCE+5uKWCHnKPy+1Rqst9v81+1hHwP6toadR+pGDu4i+86J5p2fNmkG+t6FdXmbSfEZedBouamenCOma2tQVteoQTZE
# DATA 4oOpA3fNzhNV87q6GXAKpBbmqyt5oizgawaMxmRuUWeNizcCiwC9oQOH+wX/2MMGf4mjJpLmRI+Y+aSuqGGqTz5SopvVtU7m5wSy
# DATA CZzK4jaqF25D1c+JqWfNnaJQwcmLC0b99UL5xFZQN7IciG/xXWZh7Qo0bHXUwsENi5VtaUQLDIkShLY4WjDU92I+aPFbANSps5YA
# DATA wpG5xLK6WR1Y/YLOaRzeZt47STFFNX49tVbv8CSCzR7myIzCW3uZMl9+wtj55HKHNmbXpZQNGqULXijL8+dSlZnhaIq9THLYyMzx
# DATA Qnivky7OZEQkr8IAW+qFfggz8IW6nUjWaiRTb9xSqOWg98Nuiy6AkZumyDinFfvyU3FzKLWtaF0OAiMwc5MsgUwC4tDFQyAWyteO
# DATA 8ZL4l9S7iKK1IcW0Q7ZVuGIt4rrNZ0ekrtuqRAvcOld4ZHpRLOEI3QZfuVVR/5jkShqJk+nIuYsEmAFmXunj8gwtgpar4Zx+MirR
# DATA Se6Kj2al3eAElqwRiwtXBR9w7Dq2TeGQ3A8XY8ZIbtw+Uz5fu5wrpiyAMfEUZElkxUHQ+F09LhuW5N6yxKi3KpVzdy9D+/ErzyBh
# DATA AOHd9FP0ifNM3yKnJSspqm8nMhWl2Fy85n1IN1n0x6EZEDDiMVJ36sQIXXYGo2ufhnBy2lD3XooBimMWFqpACgJOfs9CX4QrGW5G
# DATA pynT0kJwxdE0Wi9AvQuI1e6TCNmWi+FvhJIsshsxtRoKzrqu/fgenzpv4PT08mN1bD3TkO0iRy9CqvoTRUeCSYQLebJ/CvNJsrT6
# DATA P5o+r2tli8rcSKRNqpTGbxlQh7Q61E6yJ+xyrqgIVYHTstrOMKVBR/g5/FlGk9yg4+S1tay1YsTyOIMNFYSYrZ0u73sRNjflwANi
# DATA 0ry4Ifmcu/jRw6egNDhg6hPIsaLrXs7g24a9MZQMTIYYacGBLMG/nHNZm4bOia3UE61r0jyZ1oU5IvgvEQ3VecSCtQMp7OmV27cV
# DATA m4r0+tk6RNUTB4QJ6lJCqdrbOYDjtbMdoMPd1nCzd9SHEw5cRGr8W8AlNdGQlKlraDZqga9NCcxDlQRyj6j7r0RP6o9aoFxTHWmN
# DATA VDe4hOpd02JT61qaB2cjnLElWDqosga+0i76KD9M3kyWl1bWLl1aQbrAZtSjq8kl/TzGAmCMrOPiniS6cQyszNo5qsfy1lGWYCiD
# DATA OCL4i1phzyGVB3TEwhYBrjtAiD8pnCAcUDifuqAvsKG3i+IMtmJT0mv0uDfu9nvHX0/DuvKixvNBa5hnhW1z2icsxEnm1elCCb7U
# DATA /R2Vx6jjtMt12jkeapmMrlFodj8ciZtUk1sC35asdVoxWwFWp4nL2VgxBLJaoeyN/GJ5Sf2P+/j666/fhIlJCMeedK/d/nHnUFEZ
# DATA EgvdfpPHww4iJnR6oz4SDsZfQkToI+i06kZWU5UtONImXrzkUas3ySHyykaytGAyp+g92Fe7vAR/9Q++19DDI6eZ4UcpjrSj9mjD
# DATA 38QY6cvT4qkvM3QsBh2M/5p4HPTlciNZ9hJ1DPH6QhpBrKKGd3DSeYV5UqGWN+VEw3YNv1a31NaBuseORxldVdNaLcVMl1BtkQHj
# DATA QQ83ai/c1YgHZvJzYjfSKGgh96KT0yVZCybmMYGwJGbC1CMm7vKUXhki7sUYDtQT9obrp/xSBO4pH70pqDipEs0U9UCwuYCrmY2U
# DATA YICZ2w3n1qdP2+/1Oz2Yz9IlUp7GplFe3DztbfSiNJUlUzpExQEUqbWjtzF3ynjxoqiyYgqnoZ0+6Bkh3kpqOmOfy4m4lxFkDzkJ
# DATA px9Cn3CHLvWvLS1BwDPIqDmHNCNcSLP/ISWCmU+rR3xC7UkxqKLlq1Fzf04/4Lg9GY86XQAw/rA5zlvHmV7N2hHYj77lUOjl5Opa
# DATA 0fErwCbU7jg66hxC6o4EKkYmq8SsU0Kx9Da05PvR+6c+lfk4wP1KvQpHQ98wEPAFCFJnYVNfnqr9b7Ht9P++kWw8OeyOcywMabZg
# DATA Aw2G2SOY6aQ9Jq8DvfdzQisASVQfIOQCFEvdBV2uOCuLZ0H65CBF5k74PPWpxHh4ogighOsv9gT69vxVstRfXl4mU8pS/+pSBJeY
# DATA DHck2heRnk1UZkrH99tBF1L0CGtRS90RO2Ch4c8qydUrV1avFmeuAn6DtcxK2xVZycdqxkbDcQ9Wo12QjYtmtAZLk5WwoXg5Oy3V
# DATA BhqZCspyfUeKPk5Kkdd57Sg/6x2WdDk1ib2+xvAymA/qBDNuCoOzmNQj9MeabBzeq/4mV08BxDZIhd4ZnSLgEsobBa5PNYz9YJfQ
# DATA KPTpFtIjVA6mc4DvbMi3m1sb+DwbDv3nLP10TjFmGkzSLTArIdrpsLQMoU26+IedblcUrxksNIPcRM/xZqiTkAKUhypiDIQOgkuA
# DATA 6zpFnnTRSSuOnkRgsmzgP7D1FZUBCY6HvjqKu8QvY7iyOFRBJh4yKqZ5E6/bndZxr6+2+mFOOGO6sGqKNtfy1dXra+Ua55dNx6Oj
# DATA 6nWIAICu5Ep8zNQt0FGFeZX4LRqfYF0OEp6WRHpTG7RAvBLiFm71x12SrI7UxZdEZWAWKOPJMVh9o/fGSRqA0yhSoVm5jZqcE70m
# DATA vdXq4aVDHTrdM9xY4uy5YZwdxBZRTB2jPdsacwb7Et6WDKGD1qmbKW6zRQ94p2jXR/DrFaNk3Rs02pXEisR9CLo2SRsCrHfQB6qJ
# DATA n20FlCVfBWtIrCbvtQb5SV9uCtSSqv6Pew0X/5jgsalQo4BHSfiVkafKiCaG/UaynjCOgSaL09aH6r5IByYAKGBmPRLdMN1jJyMq
# DATA +v5YiUuqrsOsMwD3Ga7vsH+SobJQj62WbKu5g5Ct5MMsG5CoHFn5butM/Vex4f4YkdFpJIR/hwpmwICWzNVi4+mBat3d/n6F/DtZ
# DATA CJsXLlpvLtspB6rPdIaZhQHjY78ioX7bbDO6nN+zRLqDsq4cplqa5LbHvR7KQIHx7N8MQqkBK8UEjIXq5y8cOyFjigh1LKK/s+71
# DATA kyKkDhqETP/rGUVZBysKozJ039gK4WeQBxgfshht3bpek7pc1t6/mhMJVO/ZvmdnKZdWVm+On05T8Kd2JiJ3AnMLEM5oMgNK0U51
# DATA 5Qw1xfDBntZFKirHKaeHrlrcFcmneitZxS9MPitkC9xqqL79qDdB4az+CeGaP51j+qweJ5hE4eQL09Tm5HGCaTr7LJDRXCU11FAI
# DATA wP4NBmZNc3tl7rUH6pqONyq4UIw7+QnywaR1kAO362bHLczACJ72bmWWnPFAI9FqEWAE4DBVf+ItjUWWvJbcyyAzZ/4YfXmQW6rL
# DATA Prh4+PetKae+scvjQEnSEEa12OtCL9Z/CSHoHaP8i+jiCpsOp4YF2K7P0V7G6HOYQw8RIj+eAVwb1+DpXYTKKPCl0vrIS0xDw+Nu
# DATA /6CUXkrLHsWCLg8kLID17VLu8cARm1GCg9TlJf3GuH24gMLlaRM5Ff4bwTH/ZFKZgzPEs3BeX8Q2zRSVotFqwKBNhnUxQlbB0Q21
# DATA SMOI6ltpChCK3sIB/2qKmY8o4tnLn778iTYTRvO6A40hUaCztMuQvQnAAXl38WCx9CxMvZ2DZ5HxKYjx2CncG023DptGg/8sf6Zy
# DATA BSVL4ag8JLG7hH/p0FjOrVHDE8WxD+qwQJBVot84e4ZkOrhLwcZhMFQBCArKlU5/nEO/xGPFyUCtchbsKMoEDv4Ktmbpk0Dv4zpi
# DATA ejen6x2nHOeEFPSLu6wekWHSVdphQnKvLIHdREoXwP5r0eLq2gQvFFDl9I3unYSIjqv5HsLDERAc5dFT7PWP5DUKlu9fM2PVMHFq
# DATA 9/wWHoVdlZOB0VQYmIoIUYvq3eKTYQvBbyKPqzrvw4TuhHrVaH4o4SAS7sG41+4CLtncrpGyV6/NJv1FUInQlBbO6D950/JcT8oX
# DATA BCNO4uwLnTjyGeVNEacUuHCgLwFMqCvnffkUEYWhmh/jM70MAocPgO+womfglGZzwzKK8TMXx9zpYJzA9A5lUhJ8WO0a+KtJJOqV
# DATA I/F46lT9y1wZY5y5+YUBX1eDRjRmSMlO/JcPI0mEJqFKP0cBm0CpZeouuFaiPk7JaSiRdCBPnVBMg6tyMug/hntfP88hQAlEq8PW
# DATA kMwSveyxqIwuCcLpMtkaH3SVCIYiz+OTvmpBXze16bDVO0tY9wJRBzWh0aFaOgSXKQBcQfQFXGQkXClYoFRvhYngXBEuEPIzjtIR
# DATA DWJanQa7V2N0Vh01m/gn+86D7gKyNmQyh73QOmO8K2q51PSjbhDaq8Cv+83t2/fv3flO8hH90pK7eXDv/tv379y5/4FLkqMY8zVq
# DATA U9ukl4jQV6KIL0mnJb8kfQfqfJvqpq9uzyU+dBhgtx7cJP+s8CA2mA+6/bNTigjEOjmUb8pd9rQ1/BAv/um2rjj5nx//EgURnafW
# DATA +vTDXtPimtpgD3sMLsLwHzo+1N74RBaxYqdZk03MNSmbfJkyWZluihxh3NWg+D+6NYoz0sdphtfauQwlIXjgMy2i1tD/js5hnFwC
# DATA nS1EecprrTbhYtAGsZtImKYpe6Rdt0UsZIHIS847BlOJZfMIW419yeihkL8B/apw8RVlffnP6HoGq03I0T8kF7QwFBQK/w9FAYCf
# DATA +mN9uxGni/5Otu8nc0HwAU4Gwl50dfXo0l6a4NcBQ5Ld0OAM+/uxWtVx4GYbfQEJzT9DVFkbcDi9MWJjZkLL+072JvNchDPjfF4G
# DATA W0giQ7/gPoOSO6mjPke1FQ+4avbR8xsetjIeRLBe+pYYzxddYyuKaB1mAD/EHcx+iQBQLE62WqIBnfGUVKX+iEmmPiaFj0Zxexq2
# DATA C2hvzxUDz5NqtxWgibCr+59UwV+DlKAa509wLJXE+ksiYjl0DnHLITgUId84hOgZktPnlPpXJ/19UQsbTIkWLQ6x+QZT2HOllGLm
# DATA qaVo8leEPaFxtcrhWP5PRIn/HAGMf+rFH6AXrKoyrJAAhcLaoJPPiSz9WAZFnGE9w+xYXXfg/hAfNO1WqAJ9bQ/b0U2nHiakPtYR
# DATA 58kAY6zQ1si8HrbWWK1o1aJ2xDf+fiSWyyJyVSIQdga5rDpo5fnj/rBdGz1BQDOBsVPRcDgVQrCp8CxW+DIHfwAQjRv35TI38vkJ
# DATA r4hmd2i3RjdUO2CSWI8IeiChi+UNNtqX3Yhq4Oi6Ybq+FipSvKRKGWjiOr3jBpvQyo4bKjJmX7dCmQFQz6BuBzKpKWzwtzfvbOzA
# DATA DAfCrh2uOFwi1hE0uqOZ2h0yGWt5NtxjxTQK66TEAfTuKeGko7/sQ30R7/Ta2ZMZZ87Ln1aA6/wosS7phm0haHqMkafpvsxHxjSM
# DATA 5EmIBRp00LEIqWtG27rj2g0H7tS2Fsi+4CkTMBoUvhZXGG0ttC/M4nuWQ2wmozgcVFzQJ96VCacKGLrTE1pFW4Uj1hXB0qi9rub5
# DATA KcJsPnVkN0sUKMwU1Ft2F7kwLRsep/osx5pJGHMQ+W0bIueMPs8pAH/fl8Nm965YJgonFKbjX10qgiNt7plgMDtPDXeMnt3e4CQ7
# DATA vFvgdYQc5Dib1eNf0fGMNP+PEcDVOgsyx9lcNDGdLgSyqzcxQQPzEodPIEETEVqhxjyJz+503sFWXAvOzsUALEkdzTW+1OqUvXv1
# DATA 1RX3ZJm5h8OYLFr/6HbmBSaKGPc0QEI7nVWpIIBgHBdY7nnoPb6sROmxOufa6nbUhZtcDFGAnC6i7CpluD+RBss/Kz7hJBsfo3YK
# DATA h5bgR891ep8vX4Qyo27lW2GNby6SUYuxPauXFlmMBjrFAB9XtoymFPryRQW0UUZ3R1+9+PJ3pNmnW9PzqFYu7CwIQjwf/z6HPEq4
# DATA tEz9+hI/TfCk3JmI6GGm/Sk1AlP5ay75BxOH6uS5CMXcX4kLx3O+wTxTffst5jyBgVPaEL5C4E3EzhJfCLUNX4n9WrsZ1d4pMUGD
# DATA D7z8Uc1m2EU+AGpDI6eINFssw2heEZdekDCt9EKqHMTE5F2LDttDdBY9xr9r65yMegvfGE2Q2rGNZlPJ4M1mWXwJV/Smzl9dSvuD
# DATA bKjDjA5P+qAXaTCAIoAgoywMysI+g8KPhq1eDvkZEcMPZJwqi9v4jfybEP4gjTIEEuhcqa0hitXoMlLlgPWqhJgiEGJEUIK/jwmG
# DATA mJhbiuk28pMqbSVOuto5OhMPHJYFOH7BQwZBD55z56lr48GxTtYH2J+dUVVkeoUEJaBVF480iHJVZJQEY5XwmsAGWXXqPdauWNLH
# DATA YsiuPKYmmm5oqModkJNV8Jo7H3+px0FvnckYAYSgWUsLimPXXSdLJBWjdoaIUlm1quN1bxQV0AGVhQW0C9LUZuydUZKzJ4sXt2EP
# DATA oqmtGJy24s6eIkBi4Xta+OL3TFiUJWdqXwAEPp9S05AdnCAIcnicN0CpPnVsitKmdYzCU+1qFJYUe7rqRGsXlLf7hq1ljXRGT5EK
# DATA 1WdVxF9RH7bQqtZIkaiblFhzapOIE9v/8+sAfMnqKaHKWLIrSr+2L4Zoy8zZCmfAMBVgJrgbU79jsMzgU8oiN61Z4pTukhS25VeP
# DATA 2YamM4UIq55z8Z1PabfN10tXog26vLw0c+vjoWZXWecVTHXWXGd96e3stb3QTENCl+K3Og15WXrKc1n8B0qLFMrwq2bkAAu3SAy+
# DATA wOkBPyKkTi+W2KB8eMlgxWc6NJitUvgQYAMhVg5zvJY9lZD4zBixfFBfbGoTugxwrWGOYA2U5Ic7xzK2Mh4JsySL2BLtlvDnKHuJ
# DATA NDHrps6nLgVYuruUUgSUMSnIU4GAKYdDqMloKNc66efgs6UBeOOLKIQ4u4jgHE3OzPim5C/m9Cr5qK+786CNjH5dlSRY8zl6LESN
# DATA ekhaQY0+En0cZMbvmr/ewpQFCZtBRQZ4DvMhcSHelwWdUqxg/c4dF6HLMSPqLF54ISX8Dfl6YAHH0AneSeitJw62C0wZ9dfm0uT+
# DATA R/NxODH9TicM3LMdRRQcnzKQtQGCC1OQweimjbJNGGqMizDfbIKDQyyz2ZzcwF1EZ+54T54pisDICy5Fu6vXT6cTp7x32OmlB014
# DATA mVE8RM0iVUytz78cXIjYGUSjCH6LpbOmkjboe35QZmbrdXHOqRVFtPcndGD6MGMXHnGmRIIyLsg0pl6dxPWbi8lIDl3MHfZFFtG9
# DATA K4rkjrlqbNTkF00+kvPYIRhyTfzBn9jTcXYKG1uTXm7DLvgB0XqpPM+gYndzQaOFkN5Th2jp8GIHj3cFl3sFXjT5hXMiT1nUojme
# DATA 3gn/1i9tOnRdcLpxET4QuZ77PEZ7fhRtYMkSSOxCNA+ubj7KwyfcnPFoZXRE0lpXPGuR5TP2Mxtz437KpBimP7MdwdtsOcLA+N7Z
# DATA jBGQBJR2WEbgtD5taJVk1gg8N1xyRe70BuORg16Dfj91a/KEyx+5wNYdb0N8GZcpKS7NMtcp3BcjMUQ2qSIym6YmclJbY6m5KGiu
# DATA LTu1Od6985Grf+WYtU0LlVrhvqUOOPk2sKjoBi5GRWxB7tcMqzogCM6YKFeDKdYCnzfp+YVYilHY1qdRjy5VmiUtiAw3UTaqUwoA
# DATA cc8Ya6Alnd5DLt3k0tN6GvIQ/MFfzuiW1Wr7UlgF8iwgGpIuEiPNi84gpzPz+2yOa/ypD2tN+UGmmam8IXpLjtzeb8QTwMAFSA38
# DATA Rtz9DWR/Y8MTzUpE6/35LsuFx6KxLUwlEdq5qlhp2s40ci/lMKIfBO4ezi0oombQS6i4qvu3DGPRCfMKxZt0uli+SAe0PWPOPugc
# DATA sF91N2auldPWzCUzzHMOncHMplHohyaLHZ0pCtOkJjHyikgxNLUPnNDKrsEsga1ziplv8zOLB6D+rpEPVw/uD6UlkcGhify12RR7
# DATA jCN6y0GdJumRiwm6SHnapjgYiKCaeaCRIRj6M3SkxDS6Yayc6UiN3Q/wR2lQ0Zn+HGIzn9muUmiqi+xzQ7w3IWhXrvjsUJVxfP3w
# DATA R5P4YilkB272KcOKY/mjrCrfwvbPIBGygYani2bL+L4013Fr0tbJo2Qqe6Mca2I8TsEiFhBJWhx5IZtx89dXCBbVNNrry3eRyY0u
# DATA hHzoZP3y9b9/zgnlVrEBQGtbEIJMieFmVDPHKXzj1c5AbS93BOYgrU8gfMwtlmglorF/VTE/Shqosb/8lfWZRkdJzp4NjpEvpudh
# DATA CEDFDX+YdVNJ64HWk1OGxphHUFbmGHU+iCYX1V8BadUpy7nl/mEp2oImk2MTvHdL8lU5prGtJ52BmmGwBtQ6AyPVGg0PkFrncCSR
# DATA C4omCdFQF/zgk0DNraveLwA7xg8rmPYlzPVSFIbiCxdqfzwibfcjuGVTaMo0JGuqQYSwFF/l0OvjAjYoL9+itoXVPYVPSibDuuCh
# DATA k3DJ2HYu0XmiGQO53HogQYtKZkvDCwuq3SaSUrOJw282gUibTZ4AJ3aMfIIWBGRTCAoE2E2I6VOfJnToPf6vL3+iNu+vKf6iwMFs
# DATA ZjQCNqf4CyZkBnGGAA8E5BICGO2c5aPsdIOSoctBlN4HqsDeV5L3sjP+C6DK+c/7O/wHosX89c79e7cRDgqflmVc5CaqZjD1U6d3
# DATA 2B23NRof5nPK60kP0R9w/Mkw+x6B31A8GIaGjrvdBBqofc3TV0u+/DcbNfryU4KOYSgPE7xScdFkfkpRt4IvUxyLm/Ts5U8B9exC
# DATA q/Hf/ut//0n/pxjRQReEC8VpaoOzr6UNwLa4uraG/6r/+f8uXV1dNX/j8+XlpeW1/5Ys/SUmYAxhMKr5/6Tr//rrrwOvUQcIGeB1
# DATA gC4GxOr8eqSX7AD05zDrZq0cwMooDny5tlJ7Y6W2sLB7Ap72siCmykxGJ+ooRVBIDuNCKN/OMaQVOcm6A4wWOwEOC3Cj6m1/fHyy
# DATA gIXMnSvZvbVVJSzko6wFWGNo/IZIdttHUCzD05PWo0z1LoP4D7A1t2uqb9kQg+TbSuo4AGkD8PJ6feNAcCjPUQRefpIdjgm/A/Dv
# DATA QOgmLNIFwMOedWoHLDbdnTWeE3Vuy06nfyGm7ETRHX4v/w/Y/9euXln29//K0up/7f+/xP/ScZ7xHSS9sbCgNkI+Ss6TrWEnP23d
# DATA 6nZQJ0G/kgmGHeG2LqXfHuDDxUMsk5Zv8LffezySxUBie5wdkBWmbFrYuXV/CxOc3cdkmojH/HdZaY+Sk+W4c+oa1d/32s7rAN2o
# DATA 5HcOndA5zYLIFX6f19mjvLgA3IZUNfvQw6NxjwB2htk4h9OxNOw/LnMqNp36u/84+au/gn9qnKnOQTSQDWFsSqpKW1UXfJY9GagJ
# DATA Wh/hpz0QOz/6KHFevInZeG/DraZcDr7PD9W9Ka8pvnoMEAGqEppT/eSjj5xry1zfXE6W9ai4KAvRuRtfVqc8OE6nuCYQr89K+HXS
# DATA eDNaFf4uq5meLCy0AAMjMTOubtKPOnBdKxF1VTChjE7HqtcAFJuvLX53b6n6Rqt6tH9+fVI1f69Nqmvmx6p6cf2N1sG+80T/vbwy
# DATA +eZibZTloxK0AvMPWVfExEG2k/6RTgb7GikCIf1KCoXpsZ67byWrK2VAAVaUAevGEK2bPdRt6HOKDhj1XVttmk4LMsPd0JiYim44
# DATA z/hUSpLltf8pXDzBzS+haau1Bp1d2HF5DZDrHvQ63x+rq3HyGM7ButreON5JMuHGFxeT7Swfq7Yx2WHSwgO7itdWjZxX0e400BzS
# DATA 6JnOtgb5I2A4fUAcHWaP+od8jh4lw87xySivmWUzHVZk9prZX/ppWa8wTr4/ley6lyAvSQ5PWr3jrH1DG3RRGjB5mxxYBPKop6FS
# DATA oqCuWk6ovWFnUC1owRQiIjpMH/Ciuugh0SasWSXRu7ZuNy38p9brPy5BbM/yUnIpWb16Rf33+tU1POfAGxa3Rj3Zq9VqtIE4rM5Z
# DATA m10QofrddnI8bKnh0BX2sD9UIx/0If8J5CIGrMSxEpvUOiA6uMFUrKm1BZFC19anJMotoJ7WoYFWRPxoZ5FBBusgnY5oqXGMLAbF
# DATA FlT/PRfzEPNIK1Ew+1qvQ7R7DnM+qeBKnPPsicmbTJxlZmatjqQaSJylc14ydeYNYdnqyHgBmagLoYXrW5siyqzTUot5FywzR91+
# DATA f4gMlEihvY4pmwDnGxNlL+Nimg9Vdwo4/FvJOeBStkDTXwcg92ySKIJSBYOW9MdhQ5NyMqkIF1hgQhW1p1vd477asCenaiTv7oDv
# DATA CdLQFCb7dn+4SWwpym4rNq+95LzBQ72hDrutzml+Q0KUq27RU0D6VatA/g22CtvUuek+bAcewL4agNoKhwATp6pavJSsJ+3O0REh
# DATA IKPtAZFuFcv5UFG8ZauQsClXbAz2oibhWnJpMZk41jHumyJd+guN8HSWAy3ACz4C+D3yzYY8B8QJiPvrqzyVRKPOfrH8f+rOkaxf
# DATA c36oqy5HY3aMnBdH8CmbdFvB4SzqMWe0rW0S7sQZ5ztSK3UAxccapVnFrGrtsVoaxaQ1ZHdrePyIclQ3AOFfzw/NC9UOcIlq3ygx
# DATA 5NwlyshM9kmyBLz9MaSIKJHM+1aNqnqftMhv1UjcfauWD7pwr6ulgFKdvPUWJP16s5Fcgz0eqM+VFDsYQZ5noMeSkY0RX6s1GCyi
# DATA eYKGmC9qwZo/qg6O03KNerN1XC6dR31C1SB6BDC4g4RZN/OkDsLa7fXd9ZvrOxvNB9t3KuqG/6SerFRm1LNLoN13O10lG9cV62ku
# DATA AdRyp93NvFer9CqobwJcKT88yU5bNHLVeqmoW+VangEa8FZr2FIkRZAG+K1aWjW9KcbSHgJPc1sCDgpJwBS1K2kgAjWCTcv7TInX
# DATA WpKq5jEucJsvgdxm5yQl8HSAzXT+jgQdEJFAFCH2lshxpeGGKJf42TRGLOfJOizsPLi5c2t7c2t38/695u799zbuNR882LztFl/f
# DATA 2mKnhkqQFGFKddsbD1SXsVKrLK6BRFEiiUvtIy+bA9k16C2HL4tPcUr1BsRtprhrLaOpLII9/vJ38AgxFMHfwOBQ/Fggz6Dx8TPM
# DATA 5myRHQKUiriG/Rdf/hLtl3F8Rh9TqIYxV3runnRGt9AhIFlWx5IYKWP18ViZEX8Tne1wO5XotkM7HI72PqUhO7ckUIlRQ0Xfkyc3
# DATA Fv4C+p+m3f1fqSp4uv5n+crVNV//u7py7b/0P38p/e8WylF27bVHMGaCATWr2rd4owjUJ84tK2urGximC2SLGXDKq2v6FyiC9N/9
# DATA fAGx2sHvqds50CY28LjQRYaZ/gtMpeZvk7JDPxllpwO431GF46E6kg4o5FHXCu4tcFgvmKopgoGBFsj9DD1/0TubNLhH7XkAQDXe
# DATA p/197+ad+7feK9sMiIDz2ab0h22Ivue0V5QDUdhoCTEdUUEBL53ee8mUBCogFKrtNDd3tjfeKUnMbQeEW2cahRQ6sZwy1vBaSjfv
# DATA vb9+Z/M2nyqAVOGiUHlgtAQ+phsCsZhB78+XcKrUAZ6pp6XyJIoKvnTtWnlWj2xPmnfhtLq50dza3nx/fXfDga7Ho4kn1KYMuuKn
# DATA DDLOhQuO0zutPP7XyViFT5hEooWdVDDCvQLfolsHLkXXfBAuxIxF0DkviFxrgSsld1qTMfkmEciuvvsbf6DC7tqSuscUUsj5GHgE
# DATA +jcMYmVp7TqG7T58iOmPZFkIoOwP26XDMujDVuER/1RS+vLKNYoclF+V55kOiuxFaQpLsxeNTI6FwX3cEbgRYExx6ESiJ5PQk3wI
# DATA J7xR+ghsMlsNz2bp/NIlduTQEacY/RFGFU+CnWur07nTL56uJj5bivOs39FzdW/9/fXNO+s3nW2sg5spYFa2eo/e7GQjUODksv17
# DATA XkS0X5sB8kf2IAEbTXMwdHjGLKKUnvRzVMgfDDttDONPe+BaWXZQ+rENUoj6vVVPyWEX0kvAroZE2f5M6/7Fstyke+vVv21V/w5Q
# DATA 5+2fzVp1X/EvRaiTlBR7F5p0jjovmHxLnkkKgdj1RURmNxiRBpSTSRQd0vQP6fxnJoMXCOT9rfvb6MJMAAzGMVV6YYn2zZ+Q5QT7
# DATA IfcxBcdirDj3Ub/CutR5qqrQp6plDXobqjc1vLnJ9VaVIZAPhqYbNgNFgRRwDtQz+K11c/q3xvLUv78/zihzEfw4GraOUfgwhdWR
# DATA a1pFDGtqDV/C4a94w9KrsBx3YK819FhMFDZT27S6393d3drhmrc3/vcHm9sbt1Pn1DE626El64quWnH6re37NzeAjSkxi/QWOsWz
# DATA ukysj0cn/SHfSetJelNdqBWbQfA2//r3wfr7G831rU06adT1Ap3Fo6XMTDBg6AcAGGoomBRT3Iu99G+q6vbyuDVsZ234C13iUrWf
# DATA akvq/y2nN+Ilt4Z9xa33EzOrcFvytJZA6iigQXs09tYBrije0Nfh71sELtaFSPOKycyYkwYV4Arogobf1fC/UO46aFXVjVyrhli1
# DATA hsr1PDP6taMMGMeMOWKAZ8U+eaAAN0/e3PUUr76KKEEX3erWqRv0g7RwaNjSDdf6H2p7EtMPxce0DqEDpFcAtSsIeY0lgCcZ9z7M
# DATA G3v78ALYMHW7RMPBt2iR0dUf9NtnajLh88sNfM2mrBudoxI8fXPtEmaggf+Uz51JuxHpl65Y9WxCfakNIGXozTEobGsgn5fwuboM
# DATA T8w0o+tdAz3uKC81F1dvD5UcTBWVa6M+6bVQmlPCnJ0u8oP96COtqcXfrzUaaR8ty2ipo0I1s6ReafNCfBadejHEBbNn3SrUi4nG
# DATA 7k/OD7tqD2riQ3qEsU8WSkjcpXLjTUPM2tjdoGVDzr7YGnQWyRi+aIzh5Rtq4CXuv36q3VxhBKyaLkcGYHBibuhm2QAetlpkKhff
# DATA qurzxvpw2DqrdXL8l9EI8vJb2rDO/9b4X/Wt6vxr7kdQTznWXdmk+gzK7S3tv0Ua8bl7vJhexjDN7MH25i0daKErY+26YjjlUtmo
# DATA rNS6+PoqoUsif08B7WLQxJ8CeKDRTkGpz8mtk+Dhf0tPo5opPBwqiSqDgISQEYXyMJEuzDaAuOkSoRXTPXm6LzVlvtqqsXwDuAz6
# DATA L+GVQRU4yEoc5WHvAXyB4UNH8RUKw65oBysWiYpvUOElg9uQNwx8NO2w3Fp/Z6O5eRf+G8pTeLXWV//abgYX+9bw7LYOmykRwAik
# DATA h9WZDJEicMhVuoIf9buKQTsZDXT4Fr0qc1i4VolBxJntMAtmpAJFwPk0ch40pPhEOtLI+YulHDVqTGQv8Uo4iZ9eRXAPEpKgLSxS
# DATA efFdhK7/vpTNfwrRnwpy3TZ3ZyzZERKXzUC6j/Ba2SEmcIZovyoDv6PLee9R2VDmHlS5r6H+oDj8F0UlDyMmiEogWIt+jioEZyTq
# DATA QqMWdlgyA7G3lfJ8nWd0+WqVgDOr1YG6feBVJ2NgTQmAR70oBvwomgN8rhYUCSy1k8BbLjoX2u/euNVLB3yRFXfH/Ok72hdtWaD6
# DATA 9Vu3NnZ2mm+rHQviLWVlxHs6sR3QE1rUGsyNUsR8uEXFsrbprFXfK36ctUHH/ghu9HpOSPt4I8lPWkPy/kgoQYziQGci6y1wP+HU
# DATA Tymy4AaxYHNjxuGkOOecCx/FgQNK+I5t/rQuRpZG9r0qgAOeLOhcL1CX7RSwHMzzlZd0dBl1Q6In47c8boKw0tgX0Yr6oxOAwy+o
# DATA x814xXf5SoIf2aQ6cmJqUBNkI9CX/NdMGlU9Vw4gB/aCwfEIvuQ8xaVSk3E+megThAZU99KW7qUSmgYuDOeXLmlWrDEJ5F2ZM1Xq
# DATA VD7mU9A0XLpEyzeJXJbF1FlkO1kxwXWcp+gwpbquCTqFsavf8M+kkgRkU2GasUelf29Uz2Sv+X2TUsbN3oLqvNR6iLsQ3vzg3s6D
# DATA LVAPmLtmqAmCPEkSKMyA4FUcBDyMHYwpeyoWiFt/KskiDD6jZEhwNJD0TCMFrQ5qCvX2R7hae4ADoquj5YEOST2TOZREi/rlHoTE
# DATA 6ZbtYUXPnQ681vD4z5zTfev+vbfvbN7ajUyznF2M+jtXZ9sIFB1dRSuUJZuar+tvxLy3RqMWcC+ApAgpA1HOU51u0M1PLOZBV8JT
# DATA 4I5Mvwz7OZkW1Cc6Bg60JagZL3rq27y0d8m2CZNcLge72QwBQ+e4tOMwgnA3xB/2nSxnyPBL+KaifQA5irK+4HIvQ5yUsIopU/AW
# DATA tRaQwBLtVbWDq2tsOcDv9lKKdIBUZp5FgfD7yfsQlWb8AfGE/QJZkfoEbVb0B7i394PqOGPqX8z/nyNkv/IwoOn235WVtWtrnv13
# DATA Ze2//P//YvbfnbPeobp798BYCMEp5Gnjeh73h53jDiazbcmsMuSCZ6HvUb5CgQ9z+TwZCesuP+GspNoYe3TYG3X1D4BUVF/onyZy
# DATA +iu1IcOF/1Wsxe9tfAcUlDsPbja3HtxUjL55+/7d9c176cL6zs7mO/fubtzbxcgHFEQgNcww/W7prTq5e+wlD0f7l8tvBZ/ji0uN
# DATA 2qVvpsDHanfBonfYbeV5chu3Ix019tQxSQHUvBBD7PWHp+CMxByr0NbHh6+8hhNrZCsffZ28mVxZXiG/SnbKghS9D/OHD/+3t77x
# DATA 8MnSUvXhk+Wjh0+uHe2nzMICK57sekoDbbJqnY9Hz4zAPFrYI+hJaIwQMeSFSvk5bQkMnELmAriiVJK1tdWoeeLiA4QvaYSmkhrp
# DATA oUppp91rpeY8Kde6kKqVTdPO7dwBD+A/S1CdE0FtiUNg0QB9hMf2vL0HlQDQBLYFVt8raM1Na6meMByfegT/qoG1KZMYuERCVkDM
# DATA hmz/QoOflwkMVNTdbsnLBa12zNIT7Q17+SP4S+2bFGCfhqMyXyWGpgfCETOoHbFIwhb22O6nWuI/0ep3dXmi35Tfmqu9V6B6zuep
# DATA bVV79eryviZjSu6mJxItV0j9+p1el652VYFlWVuiZaml+nIFv+kKaPOEOeNf5IGvV/9WDbbW/Pvq/mX1aNF/Vr5E0w4p3C4+Uhbg
# DATA kErIKCIcbrRLzYCCRhy5TaY8xcYlN4ukNOW7pUVnAUYAT+bps7odrb8NV/bdd9PI9vsq3IB4jwJIzb3+6G1As/G2KnjX8EzUYw6s
# DATA xsnBjOVr9S8qXdzBaGllLblE/4i3PYCbgtVYDpMY21IX9x1aWYlezOZbX8y22Bq1fJ8hMYTLyXJZbjYoXnaH+Wq0xesJ9anN8G1P
# DATA IoLN0QX9IXmmuNtB+6rUTMAzMNYP0xneah9sa6K8tb2xvjuLYiv6zlFEX63LBfQVcUsrJDZDSn/eKgZqbJQlIYbm8ENus8LPYGzN
# DATA jb9RwxW/790MVKI34dtO73jzvrdFC/r3YOv2+u5G8+aDne84mk79yVkn67aZ7/Fqy7XVXkkIawIuSXkJiXGqY5IhTcK9sUnPMAcO
# DATA gamTrgRh5m2hgnxwxdN+7/5u8+76vfV3jOrI6AunJPyW7NqmlA94tn3lMG7bglMmDl93EYoB+QvzhcegL2k1EENLlHHhxRYke5QK
# DATA JqiY8ZS01LGcfKuBrANfluHX8tUi8cSriwV0OLwjggsd0OiotFxZXrluHJVczytsNtagaIzHW9R1fo2dv/6K9KKTtJ/bZdW5/uok
# DATA CIQvhFiA0H+TBQueh3VNbLZ37CJlZcTOSvEX2aasnsr4h4ARR6YwFoPOLzYqHgqBSUVaUh70OjGQoulzeOv+3a37O57aNsJZwttd
# DATA NN99Oaruu2DzVhyC5dyDyQJ9HR5j7hTZl/R7wTclGOKMZquIWl5wREjivs0STxwqFzMoeikunaz16BYkMlfoF2Qr3duPNeV4zXI9
# DATA URw1v6U988OtFyaFUEDQ/S7I8y7ritBzCb/dI/DxfU/di++0uhuvEfgktPLQmuom9vWO0A8cQYjy0ytJaHXl1fiBFoAsvCVzT55M
# DATA piJtKVR9wNs+bTaj1sCd28k9cDZfWEauifOPummrpMHASDTuoueMp9QtOwcYV1Lciobh44J76j4HXiV8S2wobrZc3lved5zPNc7e
# DATA Xh0uf+Cp+Loq93r6uqCj74/7KBpQwSWZraatH+NASliyokVW0q53uuZTKK8E2rrpArtKQ7TiEqtXUslW4N23ErxWlrAmfY2EHzJp
# DATA ePqNtDw3Y3Evh3LmqJvLddXufkRhoYuBMgonVZ2DqEv7hlY+YUQjvmssl3HyxVxLJy0mK52ApDSLDK2nC/bAkiPtmfDo2nfXN6RR
# DATA bQitMA0XmiREvnd9OdIeVcEODvtHFxadH9dpnY8yW1+N7JEBKvB0hk13Ssi7LpzqYwbYKfxc+JW4ptmwpaMEtK+ogIY261E3CT0P
# DATA VGZPfbFvPZVkYiDnfNdf+UrUhQse60yKujHSJqJegyXn4wz1gazjrnFGiPJCnC44zbRDHqI1qk6DI5i8E1rBCIgTBynoajHnmNcm
# DATA kkeNqiB+oDmqhrwkvnCQnnbyHP19nM10nuJglQjHg1YXFQpdVI+4ZyfZE92ATlhK5Tvtid6H1u7AYSuE6dHAEABG0oKbEN818OJk
# DATA bwv2jhpemp27SsHu5rACcyWzuVcI2axxAUYh+ScNItz7YgKphUDnIoU5rESYq/NsxA/xmqSXAJ2kBgh5sq3XYBLTttC3e2HpfaiO
# DATA OrRn13F/fonx3fV772zEGLvdUbpx6jNlBvOehdTniLun/TbgyrWt/P/K7HQaK/XSGbI4u1DkGDOFOb6iVCs6q7+OEtJMSfdCTNoX
# DATA hafx4hg/1nfHApG6uOvFJ2XxWGqD/qCkmvdDhQKpOertF9aHB4WWQwrLm2x4vgMSVRJ8xz4FeGFsj08HuXF5y3o5OBO18sNOhxTf
# DATA FcxN3xs1VnQW8DncFrkBZOYw/wdpGjgoxA5S3AOvuTcJkl6MoCdEZbb/QWMFy1hIfdxBWdn4AINysLZg7WnXe8WBzNSUNIzhj79e
# DATA mEZJho+80oC43/CPCcMBl1xeGvVP0KnYqoEbF1RhTuTX6MYcNqp5m7k7O9/5N35dep6DxWQR0wpFepAvsn5Q3SFjaUWqMDAwk6Nz
# DATA /FqpDKe50xGqx9Xc0bM/T6XL9VIGCFARN5b61wB2hLJe5KQRKnCssbm8Tlu9zhFIIZzly3oY7jndiybu0kmZ8CFszCe49JwWDNNI
# DATA Sj1I9Nzy/HhtMjBPEhMVlaXINFcjk0Bgx95WzDGX9canCHZa0kRjp27fy0I2QhdoofgIteu2gZI9dMvxhiIiqyCfmAkQVxboSIw7
# DATA vkEvIouIRgvms6CNOGWV4jTB4Odce6BRWJheu53M2V/yUunMc67eUhsxWnm2gX9CHGCwhpo6huCGniu5meu86FIRKpPgXPUiWcGb
# DATA +ekHPdpyxz1S9S9c/GCPze3ci2ONq4KpmmvAJee+8P8P1HTH/++0c8z4fl+pC+B0/7/V5dVrV3z8l+WVK//l//eX+N83Xlsc58PF
# DATA g05vEYImBmejk35vFaLE7g9GVcUmOJ8thI62/t/23r25keu6F83f/BStkXUamAHAxzwkQ0ZkDgmNGM+QDMmRrIAICgSaJCwQQNDA
# DATA zNAUb1lScuOUXXad1P3j1qlKUrn31Pl7LEvWSLLkr0B+o7PXYz97d6PJoRQnh7A1BPqxn2uvvfZ6/NZAw2UmcEkt6EjA4nS8Atmd
# DATA rj0+QH+7OeUVODombzzQZMDKlZ548jcF8v4cToMv7QaYgI+BrA4SSQa8/Gb7BZpehHOXTt7lhaLpRjSkYkfTMf7E6frtPcH2kkgI
# DATA KwyArFVpD/FJK+bLtNpSQcpqXKGAJXkqlKlsKuCVLSayJV4loAUJWAZ3cxdjvKrPwjNelaES+tWELdnUQXN8v9HFGgT9W2Akh+0x
# DATA 4pEsKTwSvGJCkogLsCfqlG3ySCu7bJ9w0+0BCr3BzBJkJQji7ri23dl4FFx3Mb1yaXDKOcl0IiWrE8NpsN2iZA+9sgmzAUj8osGU
# DATA Jmy6njEq0u7TMZRpNUOtxk2qqURn3Nka/y35Yu6Ucb7G6jgMpnosVmYNVqF5gilKnBwZTtPu94SYFOuF5gadxRxRiYGXlwZLocsq
# DATA llaGU7zUcpZaWEzChLpq6T9KCZlktIM+69wsyN4wYgh1Xho7IRbKeWJ1fRtAVoxHkng4WVgspdk9e4edYjnzooaSvQB/oLea6vQv
# DATA VcuUlo6c1i2naOtUcxUuyKmgJycO6Mnp9wt6ksORkK4VdNNLtrMyE1VJu0qDSfDOndtOh2va7xqH6o2FYrr1RGV1SuEWNH+U828y
# DATA pCzNBfzXIClQmD0RIwCM2l6tJQ7jzsbNKXnvYy3Ucg53qNmEZC8RX8AnEqVinTJoIsVSrY1DHHFRC06s+kTjMDqN1jUHu8kwWw4+
# DATA EDW+vbWxvtOqr6/Ka2zifYLthBT3p26LBlxlok3KRgYiXcuIEkT7w+XZ4JwTdBhHPN6X4KiANi8kMwzKL1jtpGpeDVaRZUhMtJh9
# DATA v9qd8TCOA8xQoIK9VQjbZIiA5x30rcQ8llzYzwCGH27JVzjWljAIxHUKgtmLQPAlX84u4aO3j/Z6B9PhNOa4XI6ijdmTGd6SGkpz
# DATA MCBAHm/g88a1GtMjBbz7D8cMyV8wYvELRjkXnrO0D7YPqalBTgzuxspxxnJTJZuJbpRn3nxWFhV4rBe8pGU1uhkLa9+PSmC7Xqte
# DATA MA91e8Lcxx8TmlB/61UmpkshX6lKgHUBaNaTdOwuL+tWC9PqI3uWSjj1OMEpY4NV1sgmTXj/LUgDYPndi9Uy7U+0EjCOCFhRNFMb
# DATA qTV6HZnRuBYz2SDgguYQbNYwG6Mldf4YwbRVUcOnAzT4YZGVMT9UJZeahSblxDzsjCu94Xx/OAE/6nkdLpyAg7GcXIxBIFKGumbM
# DATA 7DgSAkiPz1F2o+apUeVF5flTtfuCmjT1uhIRko20Qp6Tt09nUx8Unn//RLcx/cPVM+spnkn3k+gIHNR8Z1gngryQAB+QeATy3Kgu
# DATA qMB5CiSHOpLGYXkHJhJq4OEFAnbdDEF12u3ipuisMiB+qVaF0iyPB/bGoKcwmrnWF/yn28aKq7JHGc0vKi9wggqBYGMhdkNOUJRG
# DATA agbuhvjprklxqdC4abzUJENYjWLHO+0RZBFrDaeT0VRenBDuVG3xjQXFNLmf1C1QhOoBMtKwcow/ib/WmQKqNmxtQMMyB1MQjvAU
# DATA yRiZ8HWK8i8DocSTIf1EOBQJhoIQL6dgd2HoFMPblBLPoO8XtpoyWWK8kwHEE7VjAu4v2AmPQsjvNu0cBsaJAZJnnv/i7FPASQrO
# DATA vj3/+PwjzLgJCTo/Pf8E8mcGZ5/K7JuhAzUPLvQfDASrCPb7bewxIzh9hFmPWerglyX0EwIzfYbV/uHsBcA3US1O0s5kXZApBNxv
# DATA hgB7MuhFXazQgIcKzr4Q7/8JU4H+E4CYJ8tYaQ8YYhRAjKSMww3ttqMjNI+FfAHhrEz8qc99ZTKPaLOrk6Hqwfe/wjTRv8AkpR8D
# DATA 2pUYGX9uVHHDM9BFZ2YVNaJdFoiRMhQS/ZMhgyhAkCXdUsfh3kASkbwEhMZwXCb4lhyAF2lN/U1gks7Z89DNpyoPFMmMvIX98Ox/
# DATA ULZsMRyfnT2XtRVO1JI7LTK5fIEIX9CwX2JW7ecAjF+iVn0WnCSW72kVLkL/TyuBmbKbAe0FVf9KFAgvAzIYJIc9/9h2xtWLSzAL
# DATA zaXQSQQYToEwelDFYrpmJWJBkpAyjrOWLygEDL1JDR6Wp59rDzqH9omRRxtmtwDD+xwz7EIW8t/PRkdLIXRLhdZw/WVGVpNk3LPN
# DATA HUkPhkFrOBZ2AEmxaY6CelTq0GRoI9woFC1TXUK9Znf//7VSBH+pONBLDQRTh4K0KgWyO4xmReu+zCocr97T2RUdVmIUoomGFOha
# DATA Dyu2O8hojsOBQE9yOAjicoyurI2wvM9vwr1isymxQth6QXFKLbIGMjQWKgv5Ehl4W+SFqDKGc65T3/4sKutH0ahGyNzwVaNYmYtE
# DATA Gx58WRYgkk7/mksFqtat54VEshaHKZmFP5IWPB2vlAzRghWWWKwoPfGzasb0k+pS1ZL4XBrPDJ7C1Cm1JHMpzqUF2djSEhEMQ6CF
# DATA N4kkpfBRLg+GZVQNjDBdgboGEGHIhzCfK13eB9dE3LPYQwRmGMQu11jhiHFzjm+e5ZrthN7gWSd1zf6zWKm/48VJm6S9Wj0JTfII
# DATA LHMmJj5yUU3mxQrlOoDd1EbDnwUxb3nFgsWu0hUUD1/Yq63oqsw9AGr8tWk92ghxNZInHXyz7qKrX7g37fVB+NHufvrtC8KB2Ro8
# DATA FxBsNkSbrpi01LJOp+C+pbSHknvDijrWSRV2GbKNifI9p8DTOct9CyfS4FHFpOcWwluCblqaTTHzoLScVqaTDk75PlwphK+9/9rR
# DATA a92d19557dFr239Dvm1er69G9Q1WNF3ANQsRHwLpEQYOWRSFimuNxpFdKmj0SMAwgli9Y1IKLGj9qlyEEJVsBnNWA0Vqp3NJjxBs
# DATA XEm1oDiX5UhG7SbSl85k+d6U5gr7XfrF/E5qbayRUleN0bLrMJLnmYvvaTtujQmeUxSoVWAS19PIlaAO5i0MVXCYLJ3iyuU2HdDK
# DATA 5b+b9jB9rhpvySzdoCazXM34dAM8jN1CzNQnR7MkgzmbGhW7vxbCaCpsKQdksHVi8IRAxLRPuZFEQrdfubF3S0bKAwMXVgq5iVXK
# DATA 5n4T35K1Bq2q47xsNsaEnE1iZZrNcdAyU/wiUwjGdqPSxaZZTzz4sD4TiOOwKkt1FTFeBt7wltg0Ywm6YrhH/XZHMDEATAp/8APH
# DATA 2y9X31OaZua/MsGRPWNOulSFjczzaihoqumqHi1okJ2GZr46063VGCuHr6hCPBgmiaU2Q5JPqLJS5HSPEk+L4TpJaHOm3Cb5ixya
# DATA xDhAD3qTFjdacnBjammIkpJ70TezJnygM25o2BBPPfGKqSVbKMdmFBOHPFXQq8H2ZDgaIUragUSijelSJVgOJPPCRFq9WLSZs8ui
# DATA ZUmcxQMErZXuVGIEn6EJePV+JTG31GilcUO5txtJTi5+SBnKA0N8U1BGuUsBxCZTRT1rg15Hjxs4wCU3AXO5G68n/U5bqKuBoJ/C
# DATA vYWiP2Dbsyuprl1yX7KquNKtyN3yaMROkuFXh1G7j9Hb2bvUO/iYeQUemcZ+d+Z8Ox4ZErkBoK4lvhXSlWPXnpBWfpr5Bh22yeQD
# DATA eHHp20Ziw9ACNpaBXHW2Uy8fnv5FaVbhGMS6VQTXByXHN6DcI+3Xt3zG+gJVe7nySc5QmYR+W+WeWLof+KZJzn1NrM2BHHUMyMuc
# DATA PznzpGLvinMbKcsFH+qmTZozSP8+8zipcxOc/xJ0jYGpGT376vyT4Oz3cObES5yLwDsCqAApLOVBW/eorj5GrfHXZ9+CthIUx38E
# DATA lfG3qC7/jDvw2wvNTIpmIgf79u/BrX77GDJ4kHLm6nUqzDlu3pRnC71Fv82BK74undpCTVJ0MLVe+N3yy0mJE5BFMBSt2nZpk82/
# DATA pWpUXjtoxzlu/AfuWOTtT4pCOFoWFOTWOMbMQdJZubI8PpgCO9vEOwVp5BR9r7VaYttotYrGm2BibLX5lUKotPwE8w/qkBqQSdwZ
# DATA ciKAWIgr0mKG+kopR5DWM+p3SctJYVskPrFZFn6R1Y9sbKz5IqwbNMdJOzuy2FAFOJXhiAI/ZU4YtDyj2IT2OUzAMh33TY2ft3tl
# DATA VBxgKzMGoVzGsBmI/jseRTWVMAwNijX5Dv6Bt2J9qoRfFcM4KTipGrs0mZnewWEpme4RFgfAh8jpS+zmjnSHNw3rt+03gRQtj1H+
# DATA NvKcGnI4Tb3Lh/BVmi5LlsLrOGYqQJKNBQvgf2vc/hG65nLxrvdIYuN0DXS0UX6DBirB9i/EZ73KauqQ5jbqwVRNNUhG1PqG7lYz
# DATA a2o5+aLJ06zdRqr9zYepaDrQ4Xc+yeF3ywCAV9RZAn8pU4BS8mvqaYlVAuZ9MWkttHu0WkgBrRYwlVYr9LieErtJ9ZJUmTl+Eh3P
# DATA zssBZoTIQX8dg5tRePZvuJV/Trt3ToOQZYUEu/KbgcdkyirnEhlGOUcRptWGHf3b899CJVAYGVRhk/8SSof6K4GgxOfcGkiMhFV/
# DATA iu9+hJY8lOGETIAiXSkQr31EiZZAV/6PRs5wbNkLoF20ZWGdgEALp80ahGeQ04BBiseUEqmw+F8jgOsq47/woHrl8O/Z8V+LC3cX
# DATA 77r5v5eWll6/jv/6j43/2tIw75ioIxoTAgdp9xPxX/GbYnMSzHKvN4FUXNLJgaW9OF8MWBI1XmZPbLF/gh8p/vIRYZh98c8+PuxC
# DATA ZmRsoz+uU2Pxa92WSuxWMpz3TKmpZHnBs7zcA8CK3uSYDLhVC/LZjnEvhLsLYeVnQ3Cgh+hpOMh8IH3ayaPdVCuGhkORtLsWixrZ
# DATA yIqTb1SX7jQVrnRnOAYEVQ0DhEHo2qOV0roZcAgKXzVhbYpDKX7SS5kApGZGGMY12Ko/WNve2Xo/tPGdTGQnKvegP9wrhDcltqvl
# DATA mSw9QjwVX6Ryw2PAEtTs4HFZHySbRK2OZ4LzpM19APWvbGytJhMyQ0mZULRqzpKOmOQu75k6Axp3TvUDLmlXGulkr657BtQryhoR
# DATA IUnMXZNmNkkZJiuaDbqb6Kk3ozi5Aj9tP4nKXnsowXXAgwC0z0vM28DHgj1BnqAm2rlh+bcHhNcFR5nTPH3UAvtLdTT7KMC5IQa9
# DATA v0MIKQPrFSkYAgGgMEPSx0fNvEU24ZKdwkKxpFf8MJYmTe9sbAB85ftI1Nu2WxSVIeN2+ThqY5DhFtrultHHXLtYD/cD8iElvf8R
# DATA 2gaYe8swFHHgi561O5JiZdI6YsMOIHjWQlBE33Kcy5Admdd9vI3DDE+NutNXiQ0WajztoQ5d/UwI67TmWIcpyRtYaQ9rySjeWlGJ
# DATA ak2XgpKx4MLiaYJ/4cve6AxD6d/rxob1wjIqpFgwZPxD0Q5QGAhKjin1xj0ZzuzJY98u70PQ8MniUunendPQ75gIJeVl4Ssb6zvL
# DATA a+v1LcDsrK/vbNgbiSLkixhRbkIDyIVfDA/p6fQBX4zH8Clhu+kJmE/heBgM2hvOZz7o04+rWJEZVVwkpOQ0GRWL8gYyK4trGfEW
# DATA KVYOvTteIFjGExYDXvo0oIYKRcYRGISq9VHGVOSK8fHCAxlFViC3nSCGZFxSQxXXNGM4HcOBRyEi9SDFHEDP5rhzi5L7EbmWqYDx
# DATA 0Icm5+0jOzGmeDzP+eBs0MOEvQDgD4v58akXWFAvWo/K32/5MVOmOLHJHhzrZA6VbDQeTo0nNhuVhcbbS4lG2iCDw02sh7uaEq3o
# DATA dbKmkUrpRyKVaKoBM7G1KUgHzLMDQCZxVtdTxWuUcR3gMqfuYVyRuVDDgakETkIQYl4Wlrzbk0IxCysxb8qUgi9nihlrSiNDvvdw
# DATA OfH84sLCQrGYDZ+YPUAb74ktxJ8r2ef9myM3cTEnyDsxu4YtBzYtV0MO0xUCATqEnbpSBhUxNzNZci71rE+GmZt7WH+wvEKyJaU5
# DATA 3/6O97+8W6DEUGB7BwbqophqASlwV1Kyy+nMrjl2q+RISIDg6WiEh+UZjUhrKS2F1BbagLUzW3rRcNOiwqI4iAxlTWscCbEPzgrS
# DATA NaIq3RGl00S2B14xKd1rvADlHzYDoiA98N/xHVM2Xoz2AnMy7plZdWnXDgMOISNTXY4IZ6XAapnGPMKMlhIFhzdreBkzDMPw1ElL
# DATA i5YDgcdFZcopSGswHR3kpFIV26FOxWSiHM8DakvLo4pyt6uXPaB8x4eTyxxMrvpQ4obC72t/HUuYNxYK+ayZPj1rXQPDKg34yTNE
# DATA oqgcGAM2Oetfrzit8MPzaFkg6aAzq3lqDVDNva6Jx6XvFvNFqnt5fD7fs0tEpJsc1FFM4mZhr88UGR/G2FmUeZoy68SROG1c4KSR
# DATA /5Rh+Xk3kvloLnj6SJ48YEyNnw4/o7wCdJrwA25f5ihheIcrLeO4MPNw4Zw7cxwtXvJYcakjRd7jRM6jxNUdIzIPB1dwxrj4+SLF
# DATA 70+Tx1zOk0j+U4gHJcREktBHDsx/4eqmtSOXuClYaZrgDr5vUTdeUeIYqjJnyJWnVwthUVLDK5usUS1IPotckUzF2iZDaklw1c03
# DATA pTWtmcol9zk4IyyfSH8ozD+aJV4gNT1ae7C1vLO2sd7a3ni8tVIPrUBb6Z3E4UcjgrjRTF3MrX6eLrnzZXL7EaTZIFgoy2iJuxsU
# DATA rvXo/KRtFuSLCUp/pZaDa6cMAC4nlf7t0dr2o+WdlXeSFkTQrXP9gi8jcdMGI12uaHYIETb/7LsXSsbUQx21BCQL1CDPiehqx9YX
# DATA WTfqQFvaNGNhHSUzutFLZmr0FEFoCaUgnKU8Qiudaldtepox66S8jHUOA7cv1YSM41igssucuRogcRsZketb9dUwHbc0z6HJRcLJ
# DATA M2rb9a1319QqfBUFijgQ+z+avcqEDCUtX7SbxxAHJ4Yg2BsPn8aovB5NJ3FlLiHZNDyRSzd9C6eZSCfp07DOzkx9CRO+KxCk7FVS
# DATA CyMuyJx5DNDcEjI5EAEtiSTSahqIh3HQ1D3JiWyrM+41eD1hS1mwkr8JssVcAJwrYC4pqaThihiDXHNyxrqu9QCaRz+a5vbAbcW0
# DATA zlkUufzo/tqDxxuPt2lKdpa3HtR3wovlCDT6rhMFLshA+ATvcnJtoeBARYQYolf1hOgpTwBtReJLePY7VT4yUxCEhSjA9Q2mR3tK
# DATA nYEWa+QjAQOjMQYb1P6mghWRiOCjaAw4CjFiCiHiGC5KjGIDjZEyW4PHEWbbViI5toDrzq2V+E+ijLAsgVehjTCWVcKuaFTGTD5X
# DATA QBiMkAnKVhGyqgTUnnRGxlMwa3uQL3NwoGF7N8X0ifM3ri2YXGgRPwSN4q8xQwdbhjlRWUk/AN5futEZ4JRQowkBytlFmhLws7e/
# DATA H6F6Zm1Tl34EAZcA1hm0sZ2VYB13CCHOAR23B4a7IuQIjQCu0MskHBnSWd9a+5JY3jNR8QwNRHoFs9QHUiC1ThfMRXiPdIQO4yZ6
# DATA eNbUk0nRQT9mttB4NZWHcQEnyueRdQLK4dFZfLrURKgTJr1LBp6lHfNnAlIpHcBsrcfp1QjQrwY7gk+qCYEFRk4+kq/K6YP96kmE
# DATA rHccH/ZGgFg7ILgjedDqMv5kwrLk2y3MUfXuGfoB386RE+sraTzwZHiHOIo2xPO2JkOkFoMUcpoJ9KK4BNLoXAqOp7L9sLGn4lp/
# DATA VPJ3f0r6tIT2NfLTMq4Mx46tUrXllQval9yiHDlbI4Kng4ymeBYWi1m8ziuIMsOU1F2E7MKX8K4jyvNA7s8CxueLNsxOMrOZmVWC
# DATA KJgum9GhdKlAfyg7KrXKzJVsxyTl8ScGyB7k05A3irx9Td/ElxD3dC+kmCcd4QzXXXOPkpJIci6zwuzdc5yL/sJAk1RLxrLNaQV5
# DATA KVMbV3qJKH8CmWELOB2lTKdO1zIkPcyTm2vy0JM4pCfSlEppFq4nllAyzJz8ag3XV+PQldIGesVXsRbDpHNECU2yHl/eWVu+9BI1
# DATA nM0Sxg0NxWARq40Sw+V4sWcMCTfxEqrWDCfPdGQFTK2rH+TL4CEiMx/bvec9x9ui2TvPTH+SXF4kupcl1aBwOmg/aff67T0CWQnT
# DATA 9NFXcpxMV1NTuzB5IjUw5OBscWlvOOyb/unqSJJRHkUvV6mfjao44DUd/3UsVTdT38oqVvv/pJL9qQckVZ2i291jhoRRIMtLEtME
# DATA wBo45y5uEUdDwe+Gg14Hs3Lz8wTZdQiAlomHfqSK8IFo+ZfLhZeK7edvnw4dz/6tCA28+n5ywRS1tDHWTwMh2cgVifczViaU5qCV
# DATA eKHxU7pklZNsh73uM5phI3dksWONBSqhMDLVq8ur7ysfId5VLQW2CifXOmsdYa6FO8Q5MOG1I+OS5Gb9oThO59dXb2zWyRpiq63z
# DATA 6dk12oPVYtnalBZRwHKWZAKoD7Zw4kgkTbtCDMKn+iQyBFaKBYjNHsWbxYUFhTjRGfaHY0+xpp3YILmstqpWMFiFQrfwtFFOmNT5
# DATA FJOiVnI0X6nxjJuCluRKkqpU0IW5Sxuqvok4sZCmDzR4cnYVuCkabScQigLoir2JeI7VgQBFBSbEaAQaH8xcKpV9s+SDP1sMWBv6
# DATA VWOY+lBdTaOK58glH55pZ2EzB2gLttfWH0j4VtTcK32fSYqs7trAOEawXHXbfTASsfgJpkFElMR54rCWuBJIre7ksD0x9Aow9Vwi
# DATA xowCFZBK4gBUYahnmDwdliVB6IyO0tbSlslwkCQqjGvZ7R4jVHOqrgDOSivyMRJVRKtaBHFWAxBMcS+U8irNgNUlCmVTh3I7uNAQ
# DATA AWi7iVSG+xj5+UnCss012q4y6N4kW+kJJ7TuaVUALRtHbDKP1GI90UKruYdQcTQMTnYHtJoxOy+PSeI8Wb29sLiwOzg1s44fDcWh
# DATA lJIrUWcb3K0mNeWJIP8ja+xwQYLinhMUmb6yJczWx668VAAgt/COCDrWMDUBET/PIDT4BoEC8oDZpSK5c7nz0aQzj8/NawIhFR2Q
# DATA A3WxaKaIUVSjv4PrCnXLnkINf4zBxIJ31WQaYKhczotmt6pEOeVXQmSaEnilS+GcH9DIN2DHaOuUcpIxyPrIb5nILIIS4halOz8t
# DATA Olmy+E3rMIO5kdpH0hvKZFye7N0pHOyd5e3Wan2zvr5aX9+R/Exqc3JARqdlqKfc9EbUYNmPduzPUn8BrGJ1Vr0ADLELN9zUUao4
# DATA XXqqqob2t87bKOQIm7b7jI5F2zlgQwruPRRnTnGAe5M9luQuGYgRMv3VX7UzeAQsQQRHkKmMlCsxHAMEI28PAmMQcR/WSmPFJ6DV
# DATA TTwB7iunqYaRh8icBxh1KKaZWowUaKCUcDAML46wrGF9sl/L//xsOObUN21AZhtyjfbd1JDcfGrAS8T2ksN/u9+iBrgRuUazimTB
# DATA Ub+Vh6KTR0mVqALtU0J8dXhvVnH6vHoCVFE1Y3N5nemgXHjitOhbP6fsDwaooV0L1vo/HuI2lURyQ95qdoy5BB2ok4KBXuQH9XJw
# DATA cVNWRwYpS9xcTBoaqgzeUYsdtVzkPjUPKlaDPL+67UmUIEJvc3z+ZCbf1YCHXGrCGJeYdK8WOzn8fD6+mdgKL1gOpa/C4wOGjCcL
# DATA 5J07B8Wb6dY81F/MZXjcqj/aEGd31CqsbKy/vbb1qO6Ab9iLu+q4jtN6t/do+w1HCbrvl4N83uGYrTKBlNG0lrKSX6Vtk9NcZkJQ
# DATA uC1SL6P4LQ3h8irnzjyIUtpIxvWcVRmN06yhmA4AajwvWU4xM7GKM3wJf+aUpeGNlVVZYy2hBUAjnfNUKOTicVtdKKbG1XKJHlJK
# DATA th2y14IsgYRtUrhxGwxCSSG36R110HtkEXNyI9dbFXudpmGlGntkyeBKJnAFgaUoBE3Ucst9QOqLWb3vwVWFoB1ioH5uPgtv1buW
# DATA TRZykaGYsb5d+eICtVjj6JTjAgSniCaeKoynpgM6aCdiN+gwY6MXcCBRwuDljaTK7CX3lPNNoNXBsVGn+1z5IzFmKrYuDo2bGZJh
# DATA wuZmQ+bCSLowuWYogaZ6ZREBXWI3p9Op3PoNTllNpP1SjLEq37ahkdLAOLREnFMat72mXLlckehLIoCZPv9JUb1o18OKJhNPXnq9
# DATA y2KMOAAfwo6CvLKeMZUWWl43XUMpW5QZdZw2lyXm1FqhvNmOY3YclQTBYIF44OmI3zDS4jfqcxBPsCONA7GYBp1NW6mTM/yTEzG1
# DATA CY+cXH4ZxYtOrOuaLbNtsc3VCu7Itypk/HdgujKLZkP0d+iGgpDj2OCJphNri+E71jjANYoIg/iruPfzKPjL4N7du7fvXcQbvb7+
# DATA riELaadU8OTogSK6XxiHf+sJA68VjNCAcvPWbiX7d/EHlNEkS18HsSSVRwnEJOWwWbMcNs1pchw07c2LMqYRXct8YCuPt3da24/v
# DATA b69srW1iiNBW/fF2nfsG6hAqWjCO3YGy6L1cOAzZPZ0QGDOeneOSLJndfryopWJ5KZne+T+tmSaHapGm0Z+LzmtXybKxM8SEBtI0
# DATA DzCZA22tTrRUGCZ6N2C8KGO46ECiQ+3Y29f1+aPg15eLos53ykwJkEsZmyQiBzemIRvSbHADmg4Epb0SrDConEgaM3oizsjr9RVe
# DATA yH/9eG3LPS2ntSHhfABT080D1mHr+y+ctZBe8+YszBT4tOR380QctaqqzXjw8iTSsk+MKegh3hwup6cZOdVSJxWSOedYOAnnMTlY
# DATA QuCIxpMW89oWM9Y4GZlM7KL0EskGXWtO+sAnzAMuszlNvpzcEhpMQE0jF4/yEHCdyeR4PKaBeJdKQ6L3YMMnk1Z73uPFsrrx3rpY
# DATA +Kv11v2HGys/qa+K0RI7HQjrWCr4z4PpGH/MuXTuy+2p76dl90yhmCRd6LR6cnN33/M8mpnCj7ZB/TBvBMX0DHEX8gREacxczTRA
# DATA xZLbFdVMI8Ucb7CXyRmYVrovcySdbLlTaD/Nl2gqjz3vz8iGl726cyzi78KqdXkr1YXtYVlWre8oK+GrsBdTxtM4ErMovvSP38RD
# DATA nxFOJKNh4gjis+nusN+H+gJyKKjM/ae3+fgsWldnS7x66+AlrZNXY0u0tv8rt30lt96bNwsnoWsKk0jZs3YnZJlJoUYfucA5Y5ZF
# DATA LX+2ysvb3i5hV8i0lH3neby8TpGzEk+aTpEXs19d3C72Muaa3EaLZFa9DPV7MqQiaUCw7GX2vSwDHBeuDGtYTv7X04yFFxrwFBOj
# DATA ASf/Esazy5mRZKZArsXJuJyZd+8q7EOXzcl3bVvKsC193wkLUxmdma+Q6Go6tjWMjqCvY/9SUDzpqVT8Hg6/kN4hrpay4FZX1PGH
# DATA htu5z3aQPJEgGITSkZJLbI2cUobPjmuhBDYJZyOX5IQrYVwKHybF3FWdGXMNPYdEWoYMG0YmR9QxMGJ7HCrtQedwOJ7txLm6tlVf
# DATA AQQL9CGpP9rceV/HUfYkPMAFbBmWVUZJdRJSwuiMEPkRIK5ogLJiPS/RZrSVgNOuipFRpKN8cPOFwmxt/NQolEjSCG+Xscr+wGG7
# DATA LTXt1S576paX1tGNR8trCVUl2q3zI7iSJr3Xn9A5qQ+x0zVRQIXxpOXBk2cRrRpyRmWcL1rUjCli4NHkKYz8zLE5/fiqW5E5cxJ9
# DATA QczcXwnqaNV/ura9sx0mliKpbpjVpKteiP1ZepfevtX9JJWbHr/LOqZmHDFPDNrjzmHvScQnWy4L3W6D4aATvSkT0BvqtFeD6QCB
# DATA EyJdYw+yxrQHHIcRgTGFEsfsjWHZaydfri9NJaMadkEXa6PoXDqaBFvIBklwrgDbM6EjPMVcFlnLRarAfUIO2rw8wk8tZzD9fHbX
# DATA SwTH1Rp+YIyEfrlzKF4s4HvFDAxwK5WbeIS3Dq2/9yjqa4eTyag6r4Heq7cXKNTN9zBMs1wGlbGGCfbpkJIW6pLZbguQ5sSO3zWi
# DATA E6vgWSVoPi6DX+YoouBMIaai+qQaNCx3EFVV0VG8hyPEBRLP74eLS69XFsT/FqsncPUUQ2RcTT0xHXjjxAGLIHGrPB7209xL3JKG
# DATA BwcU2HwSdsc9TEdMRsqy1AENR1J/eBIetZ+VwfQODy0uHJEO8lmZ+xveDk/dCijmtHMYdT7AEiZi7KCr4cqjVZQuBdUhT8V/9yNA
# DATA UrjB864HA0ZhHo2tQlaepzJvFCuC+wwK49pfynBzTIk6rgw/eGuhulgsVjoIzFAoOk+IW4ycIAoUEg00/S4yeQ5s1hcEbwMuJS4s
# DATA LlEw6njSGkXj3hA86cKlhTg8PU3bXGHEG3KyxDFuJrAHHO3oq22hPpFB7gknIpqW5DxTdLxuGm8Hbtv4sgyWYAgGlTrbUpuQ/dl6
# DATA 40S9IVpxqt6CJkH2HJgs7W/IXeACdNNc2SJNWWstJB1XJcXsy8WdFRMdNAzsMvLMYgJ0sbpUWVys/FCIKKPeIApzMAVl8ITRebCx
# DATA Wr//+AE8fCSGrwfntklnVFsIcRQlPwjfWKi+gQzvzp3bVfGf8XV+2h0hFcuIOB+/0cOEPmFVX2RadTxUMmUZwmCr8/CvvkYjU51n
# DATA PbDlvU5jJptAI6VLkmRhloPXTmfxZBKmylKYEocFV73/3bjfOdzL9i+uIphKIUkpjgnbjQJIzoune0ULsoK+nL4ETE+qR6CpUctU
# DATA hqbq/XNoULuzNQrycGbrNr2KqNw2sVM3somQRW1IOUZ7xuTlVd7pxzGCCsmkvpXl8cEUVusm3ilI6DtQGLRaYvZaraLxZkXQd6vN
# DATA rxRCFeEONEuoy7VGqPTpZQ0DTSAt6N4fEpTPhA89rMnQ9pfpOFJ8uTwd9/kOnwbKAEyOOxiIVWrvVv6UeFQR9MLwEXiSLHPQKjKv
# DATA aRyVge/oX1QSyUYu5oHcCn2YDc2MkSmXgXzF0xCFW9tEFZh0gDGkS9PJ3nYgClGiR+TA1IS71hDZ46F7LPvaO7LTkFJRz7BMtqpQ
# DATA 58iAYoI9+DsIYqh2PRZ3YjTp47P4B56ONeIU/KrYYApeSnFRJtBrrTs9GsUFL8A4lksaDvxq4Jnjb5NPRoNYkFerHXd6PYaYZlm+
# DATA n9XCKLQUv2h0x4dJySZmAF3B9HVyzMXg6SvwcpLnUtOIVQucFpRsbRf4YqLmym1PUc2FetWx4Omhl0Dxs4aYzwv4XVno6KVUp0lP
# DATA p2bMBS7rDOqQAGCqtZeZcJdnZNTngje7o2To22i8WTlyiVYZbCujQQZesNsWuHj5ijWHNAFM/B7oOUeBfxmEmdkOyd3d3kvd9cVq
# DATA NRYNKmHdphi+zEqVZQwkaDxCPK966J+FdHgk1JUTzoGhFs/urtwUjczJrPBPTCw6bXbzLsTsavUGXHVEXzBdZFd9cUY0qynWjp8A
# DATA 0VfO0CnNKqavE3KvpNT2ENNm+VF6N9vi6SXWjt6ek8BJCbtEshdqOKWJorHQzK7QEAHSzpYGuUu/+auYLS1+uV3VqEZp8yRLNi3l
# DATA EmErm+Q05pYQdUXDWmg2arWwSa0WrMNWi1sEcxz3DgZTBFYswNd2v7K99mCnvvWoFOjf7zzeNBPN03X6U6ACSgGnYrnZEiexY61r
# DATA Sfq/kOw9d2nnTxIXto9jQat1qEW7coKGZfgkGo2j/d6zDP9PG6rXStOrQA1zJcb0NE8chWPMiO6iPadLNaJFZ/8cnP3p/Bdnn5/9
# DATA 4ewb8e+XwflH5x+LC8/Fzxfn//fZ5wFcP/9YPHb27dlnZ1+dfX3+m/N/FI/C/d8GZ1/Bnef48tdnLyrB2f8vnnkuintx/jG8/fzs
# DATA Myj//CPruQD+DxW/OPv07Ll48pvzX0Hlfy8e+fLs62B5c60srn4ryoKanr8J7frk/J+gIHH9U/H9N+LXc9ECp8HPscGi/LMvzv6I
# DATA L2MBFfeUTTrc5ZWV+vZ26+3ltYc8IP8myvpWNOpz8fcrKC1Xv7nSP+HLX4rnqdLALO781zgi7+zsbG6X9biUAvH4t9iLT0SR3/D3
# DATA X4vr9NpHosLf+EfvOYxeYA6UMxznv5Id+JP4+ZF4CqboX8TA0WPQ2K9U860xO/9VYszQZb31thir1iOI7bkPBqO1d5d36jh0/zNl
# DATA 8rCDot1/gJ9y2r+BERAXgfKeQ3/JyoKdg0bgJaOTC/cWFkTT/z9ZrBxx/P1cNFz0ONFgaZDUDceGOiT67dnvzn8l5pZo8CJkGWDz
# DATA cNBwMP/Irfod9vdz8XXxXvCT3v3Uhun4AE+70pbO78SXL6Cdn4jnXpTwLlb/NRDmC/n7OQ8jEmA1AP12XJ1nn8PoWfto1EdvwETj
# DATA kEK5aRaz+H+oBtEqQaq/B+KxW4aVfS5G8xOs+CPxMJYl5o1f/Zqn6+vzXwOluwUgjf4Je/Lrsy9EMV/iSLSnk6HZytN0pizZILpQ
# DATA aQ4t5IezfxUlwzQ9F1ziRYJxeFYKT+YXSIGwEn+ZsazF1/8enP1BzMkvkLa/xpn4Sjz1jSCfF2e/xztU92+AnYmyvsLplVQmuNqv
# DATA RJGiCXBX3BNE+XEFNo2/uP78+X0mfSEDHX+3dSyIz707d/Cv+Dh/l5buLN6T1/j664tL9/4iWPg+BmAKqjdR5f+h83/jxo2VaDyh
# DATA UOwoYCclkMI5r6w2fpNuMXoabElLnHT0ojAJDNruHeF5VmqD5W8qiHR58hqcn+T3YTyHcURgzen39gK+DIcL+chYFaZFSnXlWH0V
# DATA LHQE54s5KpClY1kgnaVLlmGrRRfjUoAnGlZyi6PAII77hZtwMCghyCmH5e63e304tzGTroVCEvkceKTgdb9Afih54WZdHASA8wqe
# DATA ++L875nbAqtmXsnyGAgLuHF8Cw+KnZFENkuGe4HMVlTxMRQlnvoKt/bnoYtMbwjcovOFRsg9AT9E6AskcoTUaDXokjistUcT6M1w
# DATA OoGLZHFUqNZ3DbcXxBEnu0Bn2M3KIueMkAdJu0IYV9KZUVNga9TujQuHw3jCcB76VomSB5lTF9dC5Q9I3lfyTba3iLfBN633hCKE
# DATA 8LBqFFlkdY0o2EDMx/Oc9aodYw9ObB3ESxQ784iiJvF3uDvYHe8uhDNVtHRgQcEHiIS3aClfCpEiQGEOhEcQp1l8FLIHnhdenP8D
# DATA EAMImJ/iK4JKknmmRwaSBPQqCQGwuLB0J7iJf2Y2+N+TtMeiAVOwajyIILLxom9lKXaiJPfCFC2FzPFLEC6DR737KtXfVtTuoidU
# DATA EA9ddgRTH/3dFNxjwDkcXGinMWPWShRjsH0ADVUUAbSI0MUc4zfw4hRXSTWxdwwK/6KaaOsqBbMwHwif3V34IRrjBkPwc4Bv6JsR
# DATA DdCk8sa9O+hgg4xCVSt7tSFK2d5+KKNN4qCLGasQ07QXIyYB+ApNGDf/TbFMQE0kJnLw82g8lFkNKLiEn6cVqxJW7YXdYRQTvoG5
# DATA bELpCDmzJ7B2xC+9+Oy+5Aw2NlF5EpzSS0YgMX4GbBGoyJHNfw9rAWiLTnTPs103r6J8xQdgHHCVe/aKgsWF9JihLcS6J4N2bXvP
# DATA Vc7Vy8/TBebKPgPDOQgkfDpnwlH3U9iljBEV3EBceY5HoOeJs0kOTvm9tIITSpEsEfeJBEB8AIOgJT/wb9oify4NXK8GME8ShiEO
# DATA 9oaTw2BrexkXbH1ldXv5TbFBcYqcI3ARxLtHw+6030PMHINdjaZ7/V4HEI0TRCBuCTZm0YOP3zAz85Q0kq+LW5KeRm1IdULm3ziu
# DATA yjIlv9QOx0bjXqk5lWSuyn9L6CL0vgHbgZiGb4Xs8zEKOx9L3Rgq7HxCz/kn0g8TzLXegdKrBS3rXfIScMaq0o1AkCkkUhmJsir4
# DATA GExyazJsxeLBQTcuYIUyOViNkoMtNiH1pCSMymD4tCBpozKddIoV+CVacTQqzOBdKO99FaDe7UsaBT7i+wQ/OKv/E5zWvyH15vPz
# DATA f0SVxEfnv7WzIHn2QBVEMjqeLXAZlq802Utvq5cT43g6IzBlSQwRJ6hjPoQyYoWHZDycG8Hp7H/Q0KHI9HtsVOzIXshRlOxlCFlK
# DATA 1SMG+CNBw1+jVuTLMNF0j0+wzwvYeCHhBwxjBnRdCCFHVudQ7DiVUXRE9qPeE0jYCT9ZQOl3dT4q0/0DSzGsJ5SHUtY6D7ct2JML
# DATA 5Sk++1+o7PocN9fPLUEPBEBbnjVFQndMxet/xMONGlWUEw15VnRQIqSPLPmMWp2MGvaYTWx8QBAgxQD9XKx5HCTiDE6f25PhUa/D
# DATA dbkDp8qxbCFs/shfreiaG3aaNUsGYiGWFadEzY1kIBtnsbJJLz2UNNHtkdNPNwrNfhh9kuTzMhmSTHxKqIKQFIkP6GKdgL5zBGu8
# DATA htF35DqPMMT7vWe1sDLpx+XQM5sIlzyMK/td4PwFs5Lw6V6IhiXB0qP2kZs1C66x4TLRMeOJ/f40PnTCAKG++HjQKchnRB8Gw4IR
# DATA zT2MlU8+TToGudO6hEjFvtEF5G4oMabOFfNoBZsXF46iyeGwW2IcBAeBz0xRTg9Y0WUyE7lxIoQryUPhvdtv3PHcBn4W/LdgYbjw
# DATA +utZPHZ1fdtsc1XwArGV/0EZO4yjH3DTtfU1xTgCtBFIWwmyhXviTOVgjpmqpAohrbCroYYUkxhq5qvEOmCnHxwUwkZ3EDd3B+Et
# DATA 7KbhnSHnK+pjRmpIgqHcVsU7ykcvGh/1JhR6XziBO61Ofzjt7vfbYNIf9cjqHSJgAM0beSGohzjhD7170BnSa/yWmrqUV2UKCGon
# DATA JZxwGxEdcZIjT+NADDQSUZi9MYpV8pBRE0h+6mkj2fYTdEcRIwosjn+M+YfK30GFVDDhxKz8Emf/DMShDLdERWK7OP8HEuC/RkMv
# DATA 7j+/YwPIN3ygEzRYVuqz52TJhEdCBxnOhPuTfWV4ntwixb8gSX9+9oWoDCxWH2kD3Ce44RmLwaqf2d1lQogstkulQYhu5WfD3qCw
# DATA H558cAr28yfgpU+uKCVr+GV2jwrCKmLuXeY14GxuSG1IQaVAsp0cgqBPCWdTMVjBbOdHrMUIADUSg45DAxqycmu33Lz1Y32lYoJH
# DATA Nk+WSpA4FEubLb6kqWxp0Wiefig4A/o3hxwgQa0Nb+HfWyHGQiDVy46YaWJxtvuxRge191xdeOJx+XX+SXs83+/t6VTA8+LyvCUX
# DATA pj1kyIoyT5DiolT1LTlTtzAAJLwlXrsVJuNA7DAyI++Qq+0w+iZKjkkdnV974viIBbdqyFJuARcj6sZii3mbW56ZOMlwYjLPGmaQ
# DATA jHSLpzUCp7mxTPUjFgKWrlP0eUhY51Fpd46icoOIt9lQiKcAFcQFzuY1DtEKroMuD3+Ec+LHyOz+aDE7bhOJBdTYZHy51mjjE5ka
# DATA 7QssJsUD0fr8GR5RXwTLK4/qSt0bo9FbbGajqCMOiGISSWfyLOpsY1Kbv5sOwb8xAJ1JF30dOxPSzcSHUb8v75P+RAiC7RHtYtgR
# DATA HSO5uws0tCs+oRE5eYMu3jCvvQbXXnuNW2jQByWn4gbz37A4L2nhViiDCO0EqWHj8aA3EbLGqhEJsRXZhrSdh9vmGXl3sLwvZJka
# DATA R3yVhyAiRuxhF3C4NNe2O3ivDbuF91nkTVZjOCRHtGcHAgmEkBQfDsVzjx+14w9qC0K62x2o0a/dEIyOxvRWeGMXlES8Ud27c+cS
# DATA A4SLJ9fwyIExBkWsKzFo7T70qbEDJYm3NgYrbSGHd9vj2s2y+F+wcLu0eLe6sFAFPmV1fUsQltg3fx51V6N++3g76tRu34OnNkEp
# DATA H8NhoDYReyyWv0aWzSaNbtS9f1zDxsdqYJ2x8ITGXCoqJldAjMSSoEiWEar0TDlDAR1g/AXgm5B6b3KoYjXHUpI1fFUbRiiHqZUW
# DATA P1lvaPmy0q6OgSyU6c0KE4kZKlBFjcFX7LSZ62KUjAK5paxxyZtSpuXgyZrMrJx80uL80zEOivsWKK1G/tASxx1VDbjhxuxqu9oV
# DATA aV1uVyx9V7uCGq+2HckNbTJ9YBPuyqNjy2laqupmV2O6ql+sToOEjKqNE2i7IoVBUTKfQtsVU4T2F+yEp5KgafaERU2z/Et3g8i7
# DATA aiXmhXFTm7b4Sjuhz1GYwSQNaGtyca4QrGLyrJhCMrzubEn01eAnUTRCS6XELwrkVownbsjpPej0p4B2HoBnxt5wEsZBH9AI+EAS
# DATA V5JZ0hvhpC+DSHlZVo3BtFYzBXtyp0xjeEULBUVe8tazsC7NZ+x0mbQR8DBZIJR+ZRMJukYS5kk/9uRzZ/kF/JQIsM3oCcou1l1o
# DATA sw/jySuzkHnh2/N/oOPj+X8nxww8YKJxHg6YYmd2UgCRG7qosmE1pll807wFLWnmcCOf4d3td6+GrTvhaW0pRi7lfQ3W958RYAkm
# DATA cGUVGYlk4uUnPTiuGPxApxyUCCRR0B8eVByX/fDsXw3HFjGiVXGAMvwaEZJP5x6NqO2656zbDU2XGHZYRBebtfW1knaoEP9ncztE
# DATA 7EJHakYqtXSny8X/E10Up/tPWwfT9rj7HXoBZvv/LS7dvbdk+/8tLtxeXLj2//ue/P92IrBtt8e9PgA+xGBogbyhjEP0+O33hBSL
# DATA 2XR5OyqR/r03oKSzYIkYU4Lp4ywXwP3OYNK/gL9ffDid9NQLFC9zMQ9A/g3YRVLBhQ47FOE1w2+O3P783nFi83cc5e7czfa6iAZP
# DATA aic3bw5jmSRA7K8PV1rLD9FlfsVQ+M70s9sij0ZjHwMfsc/Iqnn+EZy2dQTEC2lzw3AM8e9v4aJ4RUzrm4GHn+4Loesp4FSdfQo+
# DATA MhhP8Mn5b8KZPnxizFrGdijzgUgIwsMemimNQd5E242FrmUj/bL1Gt6sPG0LBi0H++6dhTyAmvTmBJTVA2hRMT2hgKeSxYUEzL7R
# DATA +B16qv5sZKPV6cI+6PX7LpCkriXLnGYb0uiUqRVM0o6Tqp1O0ke2fhpMsWh9/Rh16EAOX6sAIUEm2sL9EpY8sc14LXlgVCPzt1k+
# DATA 9jifte+/lrFvHO0Nh5OWZKcFMWwlVpF1JuJ4JBaZkGiGfSHJ1FjlklD9lmGsZQkgAU0HvUktVUGTeBHxYbUqS1Me1XsltPeV5YeR
# DATA kwK5/lzuFUft8QeoWaeXCPWFwDJC1jzuIFqeGO4yOnj9bLgnFrjoNGDzjYZPxUv9YRzD8PV7H0RSUSnOYpNxexD3YNvDg6WreRSj
# DATA +PJqR+YEMHWlNBUZThQuQmf3Fs0QoyZ1iNAepSo0FWIB5Kno9igr6+Swjn4UNZneg0awSGmtdgepekO7RFNzCKByPCqikBsB58wV
# DATA e2F7rx8ZWsbNYTypzU/j8fxebzA/PgrK+0GiGVY1aSo6RIQqT+EAZKjpDG0lesQbCyqkFOqC7OGoL1ViiaeoySGtpQrmObfmiVoJ
# DATA aSNQaJK1Sn8e3sooyLfKxDmDFaBQHnXlBlkKKGhZNI3DECIxfOIczr+eHvY6hzWSmSr4oySlMjNxmHidkAUx+xRJQ7yVYmnipvwG
# DATA IIz2nk44wftPxUNYQyEUP2wzg7iQ2MG5QHurZ4fmGo018jmJlNNM+uPhjQq68sWwHVAikmkMecVpyC0LRUa93M6MEj3l+Xjbv/tE
# DATA KnZ8+pajkT9jHynB096U0rMRjvcnigU++4bHUNpC1PDyhbIYI+sRQZTuQ+KSPROyMNaQqKdmdIsjHB2uLR2lP8VukWipLoLjphtY
# DATA TGOhHD+SHen24vb4qAX8FzwomFSR6Ow9sOjbBBmyWizGADVtnq3Pi13KrH9Z8BhZvkwlB7IF6NxAhSGF4EqwHIAcJziYREkdA+oq
# DATA +vGCqqIf9NgB32AZXRfytjPs9xlgqVzG3RjbRry9XBbsh2iuhriQmtGJe7jDQFqRkaCe49pypzMdtztou1gEbRktHJ2NXHKqZtGb
# DATA OkOuNOMFmAjjjVnrJyHbGBpNbKw49x2J8Xp6GA0YbJ6Dx9q9vqG59DfGbr1pUs3gEjlXcRrJ62WLbuHshfwLsXhfQPjrpzZtn33+
# DATA ZkD+SejT/KW0wKaKMMgP+Ia8+C0UAWZScIpGD0gLjFatjELRHi9zS2LsMFwDgFCnbDrfOUZbTiQy77tMSyGcIcQBu6ZatFUHmOvV
# DATA +lYu8C8uhroUV/hnY7HaVFhU8lp1sQlqV0DZD5ukRzTvmyxTlsosk4LFuJiFpmM2nyX6aqe352e/Qwd3oKKkZfwrpeUvJtz4wnkx
# DATA 7Y6ADj4Elf6w80HiXAaO8AhhMuATpPi10VrZqi/vBB/Sj63V97bk9/WNtzcePtx4z5JUCL1fiI3j6QigcCQ+yf4YTi+OYyti5Tvg
# DATA J2vrOyb2STYWShIPRaYB0G+01h6su0rbn0THe0MhHq3JlhaK2ZAsF2qVH6HFGBU2fM8+lsI0GWMGCjBx2hQXC/BPia8AsEqr/tMM
# DATA zXRCFtSAZC9vYUgMZgZYTKiEGBRwxH8YzvpmOv/7FtEQzv8BI26IV/q1UaFt9jCXk2H4uJg9IwPsxm9yMGtVRgfTdoHBvP+EarVf
# DATA perQPB2UEkX452ZjoEQ15fYBuCJ+RyaATP3/4sLde3duu/r/1xeu4/+/l8+rr6iDN2QgHx1PDoeD23M3btx4yKnbIRMQUYl0UqvA
# DATA OuFU75TGHTMcIBwc5DUYD6cHhygRKqk5t2HgsB2DQUD9PGp3yFIAwC+ox4Ath26C3heQWbYgJjievCNYY/8q4AWECKm+g6vVhKpN
# DATA Nz4Az7CsDVjZdNwXdVXG1DpZJze2BLdh45hTDSDeY9SiHR4Qm9h7hzHP5yg7ORrU2V7fQld/IckZORLmVh6uwYkJ57wPE0wqFylh
# DATA hHMrG+s7QhCrbwHW1s7WxkN83BZDQJk6HvbDue361rtrK3X7DMYgdUgxSo0493h9bae1tbGxo2Ubn7PY3ObjLUjhAYlIU8osP1kU
# DATA Ne8sP6hvY4gUajE4u0t3+HSAihyMlKIkkwxDS1kvQk7tecwvgDNHbyCmkkFre/vyTkeQ80C8UJx7tPzT1sONB6377+9glUbYvFLb
# DATA Ugqp8fBAjHXM2XHGcqYFQQGGIqLZl4LoiQ6PEatiE8In48NgD0xsYh2JcRjRM3GJs3tIuVSK0TEek9tPAyZDGQkOa4zOb0RxNVBq
# DATA tnqQ8REvsDKKjtx2gg0rjyp6uMDyUYjZPOPzrDYx0gmydoZdOER9Mou5bITUP+iH0hQ2RnkHkQyE5okWpeCY6KQ+nEOLZp1w5OGI
# DATA GXWTmpvHSDfJ7D4Pturb27bY7XSYcqTIeUWVguyXk3NzMAS1GEaAwj8Fz/lbFmONsLYasOQDyOfrw8nbQA5ONJlRwEmIo4T+OZRZ
# DATA A/+iOjXqLgPGt2gRnKiRkgBJHUHSGcolNqDkxTp50huiLk5W0ODSmwq9AF4SzEIsqQjT0AAPEoQaS20IAAeSV5MgWDAfal8oWHhP
# DATA hXwZK6QCmtMKGJCfFbAmiKC1rspGFZO9bxi9aDbkg+D6dNR+Vlgo4VSU3b7okWkWE0VWiLNQW2o8ovZrNVEqvYjLGOcQnNIgRGH3
# DATA 2cJCeffZ4v7us9f3xZcf7jc5ZRo+WxRn0KWF5pzdCZ4YaHfBc/VW0DgJ23oesSSA0ScmQg+K3/j3tFlslJfuVN06OAvhMmWZFwXN
# DATA +TL3YU5Dfsfn00qluNyN/LuqDsNJ8gLbMR6fS2hq/alevetl9gJ1eJ6xUO0ThjpTmB5W0puqmN5G/0pHshXXHSp21pPSXoz6EUdb
# DATA 6QEbHSJMOnt/8iMhDzDs8pSgWzXEZr1JrpqwckO2AfANz2TxvMmKronqYjdzLOoI5PKDTZqLtBal678HWK3E1AXn1m/jaV1epnFr
# DATA 4LhVm940jXoI0B2lwMs9nh4VVKENLLCZWbZgDoWZPKKYTDWKzhmqEbVgoep1+XDnijOB9dGkCJYX5TPX7cWjfvs4aGNEXRtyMwQ3
# DATA FgIGG7hRcf0PsknW8ApMpLIVoqpBynrzSBCo3EjWYKwgbxOS9a1gUd5YEUMPfKcfDQo0rr4MHki62xPMqGE9y4nrmPzxgI1VuGmd
# DATA onGH+NviwoLnHSIAatxNfGberMVtUmxsi8aS0Zcp/YZkllU/C3UKjfrtUQwpTnC2xEsWVRaMevYFOcSHVBHJQ0+BCL0twe2rmOgB
# DATA RIQfQUO2JHUZ9cpL5naf3FJOBTvv9AUpWPKQ4WQplcWCWIjxS4SP/vCAmT57OvCeCzlTIVWRJyOn5CqY8iKZEzJvdOXaAB3vFYKX
# DATA KE6XkiMZ28XSr7EMaKabUeH3+12/evW9rY31h+9LnaqlbK3/dOVhprI1gVCgRDHgk8ksmVWXsarnISgXGg+nBCv6zJ0qPXkVgiuS
# DATA YZfqspVglPx+9R0KHvcADshnrAS6aagIYkQ6fUhhvN91/aAMLqVVq/tdjutP0mULqbtAByA+W0Gcx0QHgfLhiKSdQtgAGYHy6k3G
# DATA +7iDh6+9X37tqPxad+e1d6qvPaq+tv03Ibn2VQ6OaI9HMaKJXgl0DoGUWfCLqiIviVBF1IbTyX75DYhGhZ7HtZDdPKQMwm2SnkfJ
# DATA bjEaE1NaZKxPm2hyUeXy5mZ9fdUlxVQHKzXcoFGlllZdB/iU8Q8ZgppsQxJXXCmnIY+W8uygm8W8JYsTOIRJAuIeHJmyKcxgYpR3
# DATA TqJbJViZXBapQ4yDk8oJmQF+vyPFCwRuWXyW+VX20JjiLI2QVJoYvUN3N23xuSLObp3DQaPyeH35XTEMy/cf1sNUFizbkpyaWaav
# DATA rVVzFUi617/XEdM+n6PhWMKKYNCTPctHggcwBBL6DQJmBj3n8Rt0nFAq26217a36g4IsRGJtpEax5BhFfQKYDjptOmiY5TPUh6XY
# DATA so1y1Po4ij6QAk3i/bL9vtNFUE/VZDlw2ijYT3toNNWAk91jCgbGFxWGg+y3WRK0R/wLxuQJOr0V9pBnN5bowKKeaFThsbGQ2rr8
# DATA CAjA9BC4fnM5DB6WzuozWhMNunySgUGGbLOFcViGDzBqQDQImjcZlD74Sf19vBWS57ke573ooDcYpBR0v/5gbT13UYBeQG2CLR8B
# DATA PXTpoHzDm+RpIeSCH+m78ppDrzxQYWOrvrq8slNfDYw2NHEPFk80uFzAdiqy+kIcfwSPijWmlbXm+a4EhEqeYy2DFp1eG5THRB6/
# DATA L6oAUMcnM/dyLTiRNVLmzpLijJyXVf70pNpjMYeyEBo8VV6Sh37QKkNVmDtR3qwc9Id7hfCmVGo0qvfugL4IH1JPeWuOhYSSePv2
# DATA koYOoypB/OTKM7QJCOJiqxLwnQSrM8ys+A4deQwxHrd1D78zxhvcSMisgUU0jNebxeKVH5RhLPQeZEjjvShrSLwbki9h8qW2p5fZ
# DATA otJ2ndT9KmMbYnyOSW8wjeY8gS5GCut0/p+TfZqnI0JLRdqsAHOGc5Hgdn+7G98svFWNnoFxbDe+VXyrwJAwraaBHtO8WRQP1uDh
# DATA ys3iD+ys1WCsqTwqVv06H81Zift8CHTyVJD6h8hXPmQp70MdGPkhYCy99UF0/CFsmaAkg5jlD+N2f/JhN0boAOhMY7GJNa+ljLJc
# DATA YvTwUtPweMMU3bs3dsOw6H1VNBwUIlhCMfjLWnCnmhqg5PBUesddUwlBMrFgqBhEERmCNqNwQu1H9Cf8BreYu3v4ArEB3ICcpp8i
# DATA ZmRNXC1JpBc60RtrkfYb+KN86qmukrEJNWUMCm/jUoVfeKt3VCy0p5NDscR/jqpEQSiNaq1JxLUnCCAafygmstcpAo3tbgMmzTjc
# DATA XTTKNjdVt4aQ6xCFNW4InvXW7p5FnOL6dn1lq77z4eby9vZ7G1urH2K6lw9522y9JfbND8UDq/X1nbXlhx8ub67RteXHO+9sbK39
# DATA zTKkRSq6hXJlqjPFxt/ujncHzVtheLEOzBYqGrvx7nbz5lui1lmizIc/KIalVOEgqxm7e9HxXxmdNCGg0n7vhTYNZJVfAFge8XqT
# DATA /4oyblXKzZvV+XkYunj+x9XmrSp9a976cWIMf5zd+meLe7uNxkL5rebNRlCeF//+uPx/SWtR4j0J6dU5bI/bHQiwRmAe9UusJ3wS
# DATA FKTmRYiPmIQgtwkmpd/GxXR7KSAfR+vGK7Vgcen1LJFVCXSrfFwMOGdnTFHf7XhCSO6VYOcwUgpbS3VHmkrwHCGsdnSrqAAMH8uD
# DATA tpZanvzEUVh+pcy9E9INwxsAOSIbC5fk91M+3PYBsXfSUo4oLfZTKWgL/BYZwYOj6QS8j4OH+Api0JegnQPBjibYYPCeICcB8bM9
# DATA IeD5YNI+MEzvo2Hc46OyjvYkkWer/mh9eQVSTm3VNze213Y2tt6nvMCTyVF7MK9Qb8qqua79LBUbTdD5vPMbaFM1J59RfKv+sL68
# DATA XVfRntKsx04rBa14CmUiJrHTVQ6EVDLdA5faeaxx/kRXfDovPYPmaS7eUm4dLXTdqJ24XvqnhhM84ZTFtZNwuQP7EKhFwIEDAlIA
# DATA H/XJoMvV30KJtgSZ20W55RU2EFZBIC934FroidENHwsqLC8fcF5sPQXmOSI8pTcNx0/23ikoJw8jZQYIYeMoHg0HcZQ4gfJ1komW
# DATA 7t5jTxI4Yqq5hu1PPA5Wcf3EpSYQR95GM4GCTaIytmGVWxdQLy9DMWIpYB+xGEb1aB+gUktTcsGpVTzBWz/7ijhk/mS3K3i6/Af4
# DATA ZPvAidYc23V2x+19sLX0YiwPU2smHhqJHV2mpraevEzHOa8D9AW80K2wL77GDEk+SeJNNWUmTIHIPyrWoIgtF/8W3xLDY5Y8oxPv
# DATA 1re2hdSglG9jPHdPpoJ1F47aI0BU5fIk6Dlk8tIoSYPjArwEdLp45/U7b9y+d+d1smTAVbETYZGXaQuPHTXpVlBYKBXFOijcCcq4
# DATA OqhcHTZrudNUMy02/mOX16cbNeHjFEBh1vhxgDAuZ8DOvWutYsSVlqi6uYZhewcSETJVsfxvrF4Lkd9PNPkXr1kXDziWwcPKnhQX
# DATA olRQSiM/f/x4bZVfRfECv+ZcWX/9uL69k96uWFwamW4oLRkxfyR2HfmLk9wqKODqDO83doDwOIHNGbjb4rdtIhN9ztI95VeIP17f
# DATA Xn673tpc3nkntFqUz64pH05YNZNefXrMFCXpwTKgWekaao9dNCz9fDoglkEkqqgSqqlcS6ZRkfreWGg6Sj8KFkWznJkeXL1RJL6+
# DATA vLnZoqMUitU+jC/wdK4F1BOGzzL1SUpRY/XNCKEAPYStcv1bXWsNjhD7gPB5cu/OqdQ0sIYh2SWpCECYXMoDZADIMhuhp0Hvensp
# DATA k4gerW1vr60/kAPAuzJoKQDz9ajdqQyip1ycgv8tBex1W5Lu15X4sC0kD5TGur0DEP2KHt+xdLovCfGdlK5Vqv7UQfGWBQFNFcyF
# DATA W0zkMeAZMqS+2EQQZBdjhQzekICD4B6Iodp65sB5BVHH2JFdcBLGBCyET4b96VEEjsANy0VQeUc28HVSReE3SN5EJfb2vcqVgrEE
# DATA 8ElmzpTHCS5IGQlBE9H1K+GADSwmb+lKgZJ045aNlRt5NSwKqWSpWWwamh61DMXsHY/g4BXu9QYmxCMBwjGzKWrAx2qySnavbkGc
# DATA gLgPrOp0zue9YHoZwFbRkA1p+qI3LXrnqlqPNh6v70DFbz9cW9nxJEPj4h3DHc6e1HvJWn2Ubm8tEhHYqEAOCerdTS9plZ8iLYF6
# DATA youwgtinr0pyKfi0o4ugmJVeF+EI2Mmyiubci+Z94qnjhOGykCBETSz/PE0CvgLgbtRt8UaKG0N3ejSKC9IeXUxFteCA7cIMzFdQ
# DATA EogjPhA25CoOCsRfUG8g3ToluoWLhesAUiQBb+MeKCZMjFsVAMPBL0H5Ppreja5RdIWvX+gIQhGx+JI5OnALdRyJRgF4B1Q9HJTZ
# DATA M2F3wNcQltaG482PdeEjXR15MR9wwEaJg8/dqU2kjtTYAkmojBLhRxgiSPbrCkMjLJcHw6fiC7fmwiWNaaRSS5CHAgRIERIs6OQn
# DATA xywwGpKLoQECAFzAPOsDxzpWeU8FL8RN7U1JdxDT2e4GE8COoW01aostG4db6YBSRUyVeCB948xIQ2CJmlI2fSkBU2JrUl0eRqXj
# DATA MrT0aIK9Zgpm8hqPuNgHIlNuzBLXuGG3l4If1WwBqBbcWfjhPYVZfqhtCqwbJRzj3TFC7KA+CNzzw2bxz0hukikbkjKS8tFEjVRV
# DATA xWS3Wj2xYlst0YT+PtmWzYhlcbGSTnbqEX3E0W+Y5xxVHYpcWFfSEd44R5hluvueUVj7ScTtTqgmrGHJKo/fdeITdMg66Uu7yTaj
# DATA Qbvmttq1uHM+ecfbvSdDuxh6FoQA8NKmCCc2/AfKbk5PCdYqW+OHn7AIb31jp7W2Lg7iD8EbTFct1URUciPk3x6YjsQTeljAoYsJ
# DATA RqopwQ3APA/PjhdTuHPgTO/LOCUPmDiwRDkJH4DMGLEr8HSS9oFATovU37ohW2JIwgxQ4qR+Y8TBQCmKuFAd9pbuQPoReDyf65Zf
# DATA 3eEOaupqK4RQFfYPp8YNc/EPPg/Fdz0BTsOyZ4Hp2HJDVIvU8EXUdI2+LMmlroE8ncjZSh8TRxjFFi2/a0iIQ44FUITjyOQ6ecAH
# DATA wOLyzQ0U3RDiOoZ0+WeIZ0mUaccBYZijGLNphAcwGfBIBzwj/igo63fNQIIFUDy+vrSQEqcC73DcG9ZYk/GT7ItRExS6U9/aery5
# DATA Y3Em1WTsmSiFYMeFBFVV7QCkcDOxgEl4oitmUgPurjp3oD3sAFQzoQMwPjtA0t80FTBlGRdHHJxCc35qbFfJ8Gpmop3D9iDJPVFn
# DATA jASAyB5kQgCFcbtDmDheDiNvos7UYJxpwVxZct3mKjgI3H+8/X7C//PYF0hF3sPJblYA8fJQiG+9n0fmCqR+F32T4StlFf+kuXSm
# DATA d8RwdSafTvJRNhd9i5wNaTqIMytaUpvcRXc2Haqqgovl+UKiLBlHDiGzH4zb3SjH3p7O4ZHheDmV6BoqIczxp44KiWL4tNXtxYhb
# DATA ZkEtJToCIYSyncguoEIiraP2QBTXJZsXEuvMfmwuP6i3Hq092EIXE+zO2pbFE1LXAPxMWQF06zulf/Ymz71zzl48hjrQF8OdEp+T
# DATA 3HtrGXuv92XNMnHjVj/TvbouLHI4DELWP7tjl9iw7AKcXetHGbvWheY//46hHNlc+Ys2CgioozB7PQ9Vk/UYk1vVwrbW1+lRMWMR
# DATA jTFx9W72mvREbDv5NVIpNkWVQliMmUiFrFMrI8wbgAEaAIYmNMeBJWX7tZDiPQViqFVbVKC6wehLj9rPQAkGNAAPuOo5fOk+KH9Q
# DATA KZdaH4PUwa6ixb4SS6eQKSsac/1wodcNJaMVl0B0UPuJpV2yHD18xFa4JFaVRXgzBDNxXNzaaakIIpaXaslQpzm/u6faWXKK6p4H
# DATA x2GZTz7l5snte6e7/KAvqusCJJyyxK0OO4EmMhgKAGptYQEm2ZIVLikgXPmJ8EKs+dKbmLMpF6szDpjJbSzP2ZGM/gkQA9CPMNNL
# DATA E0Gty+Ae6KilZExbISeVFt0CW51xxNFPKJHMZpYUnYdIKDrgz1gvkNuG3RDzLYgkddvtApbiZwENdQxqMqqT+F30CCSpEYa4aOTa
# DATA rZnDp3cuBfdtTKEhahT9x74rFl3V6Gv5VY6BbkvTJ4dcicT7UpLvlZ8jXkp8820eSgx7GZ5MjlGeCFeVNp4AWxsrD9d035LpV2nH
# DATA lapKxLUBn9CwmTGb6A/BBdNcppWLa9JULqjvTf9O6MhGNynpi18mOAaHAhigbm9QM95crb+7/vjhQ7wDcoFcf5RvSv30iRCvLy4s
# DATA +GXwjGW9svFo82F9B3d+e2nnowcNLSPlCZ0p/YJxVJeTcHr7JhP0kxMHyBNMwOwhkuHy4rsUQS4lWOF639is83r3ChzMmQxQj6YH
# DATA DyjHGrOsLdOEPjNTre7H/vEctFJARlA3eG/BTVyD+QBapN3kfpK63l4/SeD1hM6dxSm7EHto2pjUsDbD2NuLGR3dPqxAE5p6Jd0t
# DATA GhmTEJzHq3SDGpMEB/g8XSEGBXQq0AA9/agtWghwZnvj4dMYkhOz1gKgZ4ACJlH/uOLnlmnqkNQDf/rNXFaWdMHNIg+PJUYMlzH1
# DATA 1Uw3EmsVMWw9e6fk0CKDNl8um5pBqMXsOrHLaEW0d6dkHqfpeMyRh/CONgteMES0mFasV5d88ybnvAzbT0Tn0c2hql5i13J2rlFN
# DATA 0m43/GDyIKtwzcRDLgibIWPRoJyaZr+OPPdAsik3VI4MzA8T1EZ2Zkzk2GoVeoNB5AvKxesYJ8pwB+QqLR2tXRsu44AiYHkpCUJu
# DATA Aea4IDkwoLc8cotXdHcRtnU7HZxtUVsBMaVgbEi4MO6v3y9masW8ArvMQwYVC1FrbSNFy2SPX+buZg2zRXWeRiVPNzyXz9BnAMsq
# DATA BTdb/gBXXdWFW8z1P8TzpbWhKS299HVInr3pTgtd+UvGSVzHUqCjSSn1aH55rXOK2mUWe/Ubsmfpci0NxUvpMy9pac9qYGrjZqEL
# DATA XqoDyrGJZh3ceeRsuww7X1XgPrFef6++5VT0arAxiBSmLgoaPxuKjrb7wI/j6f5+r9NDxy6I65MxihCiBVoHGJW2OMAd9mIEtUmE
# DATA optAXSbHY3QFhUcpYRaq+XkYE7sF09UAFygD5bJYLeMVLr2ZGgL+8she2QhfOc8MKeVmKN2V5ysdmHyKdOn6qrXtrj8rsx5/ny6l
# DATA iE+VRL4f9Xuaqjuhkvc7wJRS1fAzdfbfj2re1Mr/uajgc8m4V6mQn+G8BAHn1kMXUsNnEvBVKd8NvftlNO6u3jptR39pv7Nc2OQZ
# DATA OuveYH/o08xzWGkWXLiORCIEoNxlxIcX1HPDfdOE4NOuzyC54pUozrEVrD2fTcJXrDhv+W30hlqTqOygmlMdh5omrWLnIYu6xHxZ
# DATA rY6tsXcldAMD0q8ZI+3fvylKzc0abYAIbGzscDyOxUX1EyyI/dXGfWufNHEIMIi5tbb+9kbrbbHAuTyg7GJqPImngPr6ztb7ZglI
# DATA 2I4DlzNNtKfDJOkcDnMXOv/b69POwWAQn+65mSvi7N904h7K7fPp+a8wL9dH8NPyYEg5F8mUgLUMmIlcimdSbgsBANpXlmHpjq5c
# DATA Fd7EiMIaRBXmCfmZqbFGWmZ1NX737bU/TFNVa5ABbUpE+kl5Gj3TuxomoEG8QC0QPxKScoem1/2Fg3mOFK37N96ViWn0NJ2or6dV
# DATA TmxzIgs8VSEe4hW+51/Ap7uDGyoEIL0dvqzSxsaU6FDwI30U8tZbvJCrj1yYcEDaqi+vvh9epCkXOpZd4nhmOdgzFajJ0azylZqe
# DATA vUs6OpkgDZ7akU0lomxAKFB3Zp2MLl39q8F90ipDfZRiF3Hxj9rHcNzCjEvtYBABbvyIssToPEuVuZnaWUXPPKA1P11JFY18SpKB
# DATA EnaxuHQ2+B1x53/WzNjKsQZZ5aqQqxPyzH1+9vX5rwPaSWWrKR1MPr6rTzB7bSFZlYyty7BiSoBHPzc2jYPfF1tOpWd3ucIS8k/7
# DATA hQiasTlaj9a2Hy3vrLwTvswsc2IlmOR/PftdMlvqF5gpFdLp/ZJSCIYzJnXmcS2PyXOWqOeYXbOFPH/RqTofqteT7STp9JOdiqg4
# DATA s3g3e46T/8FIo+M6bM5Op5PtX+C3DNiJRiAkzsxR5G31aYq4fAnDTqY26js1gr+KKGl89CAMGQgiDFDD3g32jinGdDTsDSaVYFMM
# DATA AgQSB5uoaJkfRBM4ZHtKZWUDRKcOS3i+EXUEneEI8popRWe31z4YDONJrwMqzMmQ9peOTIt+KZN9ij2+ZULY51eDGsthpunr0rwo
# DATA Qf7k28w1Ew6H3pRyhden8LRvUhmbTFo2d5X0nKBlVFzTpGAA/vb72zv1R63N5ZWfQMYU6dkkDoKbj3fCrJ5686Yaa2AFd55NexkM
# DATA ukQAjpH+9btZNeH4z8rYamxTMmErn3q9CqtLqfd44NyANycR+uX8Q3JJUHCckor3o14sBuHABv9JqJRSn1Y5YAa9Z9uIv1gwc1xW
# DATA dg4pJeLBo96ztUHJSoBZwZeQV9GrMj0AAgO0JvhqbCpnQBsI1h5eca6Li9gNBhQNXgra3S6v93g6Eq3CSBD1YtHzDqC38Om0cDdh
# DATA k/SUreCjRNsLGHPPbaEh4fyhBX9a0aKZd4DY4ZEoUxTDqs6EedVahIRIMOofy1gysQRKiCHmvLU37B7buBr4kDpxeuwR0aDbkriC
# DATA BXgq7SECUyyEKwShWQZADJkRUwIqepSUngIsiMUSQiwi2kKYt+qH0eBgIiVuMGZBv11/U3xdvx37ev8UDdMkYmAZ1pAf4uSl0Z8Z
# DATA GJ9NVCYcgBbPCLchD/K8zxSNsAIgmrbHUYvRArA13FvGRzBBiQkiQfxzHwGJ8eSDNRTTLbu47yHl3Vm4DQKWNG+Fb29s3V9bXa2v
# DATA h6c5VLzydCGzkYKP5oP6Dnnb4h1SM0O+WJIjwmx7uG7YEmCa0bixL5w/RDZH/ZSOIAbBpxDOg5KbQvvnU/1ss1qjtNhQNFlhnTKb
# DATA V9vSgyi1oRKdMaU99GZTwjvNZ+OCE34inA6XvrsIsvQxxeoR/Zy+LVx+GIngOJr34q2hUPKXrN1yR6Yo2EvRvifyOGfLNje2X7Zp
# DATA feTIisIMJtSCBI5Jzt1oZpIYl0fY0irM0+JtO+P2IN6PxuU6bG4UK8jqN35bUEalFwvm2Jto1dxC8CM4tRT0M6iytEFyr4yYGefT
# DATA QECk2cN9B2E/nbYUM90xDBEWSpaIcDg+E8YLfQVcIBDvBOPiGZdsK3rSQ/XC6fe9ZH2EiS19SeLExTff7lA85X9Nqly6e++/EFHC
# DATA jHkwHHRo2HdBm5pTc/w/NKgh29IkMdqKFZKXdLua+cl+6VJ7QyqRk1h4Td7/GcjbVuN+T4Rt0nTCNnMVdJwuU1uHgzvW4QBMd29v
# DATA PF5fdQ8H36la1GrQD8mDRymAYDmZvqWk77kj9qksNZLu0yV0Se48GmPRHbaEPAjwcNYZ07wPPMH/AKlVpGMOTVPSax6eUoiAxisK
# DATA qg9J2LjuxwJ0XvZZO937+LMwO2yZMQW3N1Z+Ujep3CzP8hhFjxtT+TSRCihy0SlJNQxhruNDVW+xEuj6numYwIoq/NPaH2KyIEyw
# DATA 2gN/eE6uCXTUaoEU02qFMuvxOEZHDrH+8HtleXwwBRjDTbyjMm2BhbQlZKBOq1U03oT8ZK02v1LQLo7ovLmJGnAGGsZf4nw2HE3m
# DATA lcumtNx4CzN32s7hEJCNawRyjOKhdpp0kA0QJl0GnYqhKEskTHxWhpY0M7sh4yAzHyLlefHNtPv99l7Uz7iPZrbsKsAbNL0AVJtm
# DATA 3Gf03ownGJeSG8HBrPws/oGnpf4JQlVxM42mPbaxLrjoktvo5lt/BmfxrSnluyG3ElrbCrYacoUAreikCqKiih0Kq+OA5tLMG/gW
# DATA mTfwqxgw/oazw99xJvg7jrpER/fXSxRk4kwC8L5bFQc/4Xceaf7Fo5pdSYI6LUg3G8LVrTpXBbwidLGIranLKlbQYVUOW3Zh5hrL
# DATA KFHjT+BF/Nnr6rnxodKTXtotqjj3F9ef68/15/pz/bn+XH+uP9ef68/15/pz/bn+XH+uP9ef68/15/pz/bn+XH+uP9ef68/15/pz
# DATA /bn+XH+uP9ef68/15/pz/bn+XH+uP9ef64/8/G+DvYSqAHgPAA==
# END_REMNACUST_HELPERS_V1
REMNACUST_INSTALLER_PAYLOAD_V1
if [[ $EUID == 0 ]]; then
    bash "$directory/installer.sh" "$@"
else
    sudo bash "$directory/installer.sh" "$@"
fi
