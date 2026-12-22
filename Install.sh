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
HELPER_BUNDLE_SHA256='8e81e6887518aaadf2ca43a2f41befbd49de6c74f26293ed31d3dab9e61994a6'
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
  --panel-ip IP[/CIDR]      Ограничить служебный TCP-порт и ping адресом панели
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
            [[ -n $PANEL_IP ]] || PANEL_IP=$(ask 'IP/CIDR панели для служебного TCP-порта и ping (Enter — внешний firewall)')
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
    local api_port
    api_port=$(get apiPort) || return $?
    local -a control_options=(--api-port "$api_port")
    if [[ $https_port != 0 || ( -n $NODE_SITE_MODE && ( -f /etc/ufw/applications.d/remnacust-node-site || -f /etc/remnacust-node-firewall/state.json ) ) ]]; then
        python3 -I "$HELPER_ROOT/node_firewall.py" site --https-port "$https_port" "${site_options[@]}" || return $?
    fi
    command -v nft >/dev/null || package_step 'Сетевая защита ноды' install --no-install-recommends nftables || return $?
    python3 -I "$HELPER_ROOT/node_firewall.py" apply --panel "$PANEL_IP" --https-port "$https_port" --owner-root "$ROOT" "${control_options[@]}" "${site_options[@]}" || return $?
    info "Служебный TCP-порт $api_port и ping разрешены с $PANEL_IP."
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
# DATA H4sIAAAAAAAC/+y9e3cb6Xkn6L/rU5RpnwBogxBAgleZ7rAlqpuxJCok1e0emuEUUAUSFggwKEBqWuY5SZydnT3J2ezuX/vP7Oye
# DATA /QIeJ06ci52voP5G83su762qQFLtuH1m4p6JRQBV7+V5n/e5X57uP9p7frT3jd/mf238t97t8r/4L/y3017prKyb7/T79Y217jfi
# DATA 9je+hv/m+SyZYspv/Pv87+PnL+PdJ0/2Dg/ij/ee7x3uPo1fvPzo6f6j+KlgRvRpNs2Hk3G82oy34j9KxvNkeh2vtFfWoujR5Op6
# DATA Ojy/mMX1Rw3+Lj7MLsfJm+R1Fn/3Yja7yrcfPDgfzi7mvVZ/cvlgan79XrT3OpteT8ZZPMzjq2x6OZzNsjSeTeI+Bo2TcRqnw3w2
# DATA HfbmsyzGs71kNrykH4dZHk0G8ewCL46G/WycZ3E66c8vs/GsGePxuH+RjM+H4/N4OKPRx5NZnIxGkzdZ2oqiWP97Mc2Sy94oi6Lj
# DATA iyxmMAwG2XQSf5yNs2kyil/Mexg+fqpTYKAkHkyzrMkrHGWDmZ1+MJlG+WQwe5NMM176ZHaRTeNXw3Gax1jrm8n0Vd6M86usPxwM
# DATA +1jMdZxm+fB8LFvGIPNpFvUnE0AC+wS03wBo2GOGyS4v5+Ph7DoejuWLBDNi0HE2o3HjPJsCPLGZvyUb0qXltLb4cpLP4ooFXk2T
# DATA /ozWIyuM6VezrgjrmiWv8Pib5Dq+nsynvPt0ckkrzi/MSAzsjFfGg7Ti+KNrrHo8myb5rBnRi9UglfmG41k2TgUO58CtBJ+z4nxR
# DATA aT7AkLCCMJNBnGAzk/Npcrm8jIEuaeEEU0IBIF0yxFM0nDsmggsNMpzl8RwwzAG4zy4yQD6jg0pe0aj0igVck36iV6cZEGVKCIap
# DATA dJFNQrPoaoqtAQIHd2zaP3y31tlFMqOdRxd0fwiiHsS92yCXoLS+uK7wmZ4LSmKEy3g4oCGBT/lFo2mnwB762fA1vTyf9mnIFEg1
# DATA BXKN4/NsxjeHX4ze4EDw0XuVnvFO3U6P1wHIGGvry+pokDHw9E3E69QDwkWgddrhXo0nb+y46YTGzGlkwJfO5HH2OhvRvcjlFZri
# DATA NpzCLLOsPxMMYuKUR3KZ3gBtZxlIUlzvNOIkx6HP+C4LCZuMg+3IKusrDewExx3RCpnmGILw5mLYv4jPAcSclz/KzrEcJmU5E0yl
# DATA ZU3v6CKM+YAvZDocXAfzYau7uMu4OCkR2B62NwAAAcYU6DZOCd0IXxlXaxYzhgKWaHiJjb/OiAjmQKmULhaen2XTcSIE1F4VmlXP
# DATA okmnjM/XkcGHN0Pg5hVoY0ozgZ5iRZdA+9fJcJSAXPK9EeqReicziYbj/mR6NQH5ogvwLBlf+w+UcJX+7yJLprj8uAYAS5RhgPk0
# DATA OcfHnoBmmuXz0Yw27lFGDP4JSDk21CxQRHe3sfKUzjMkkXlTDlCGBZCu4wF2JedEe+xN5rOWZQcL+IDwKoLxKz4SOcshJlQY82ZG
# DATA 2YwXzrCWAZI+rkVOl4KeMWSbUBPTxrQhrGyUJblwrjzyr+Zs4g3Veg+eZSlNwHxwXsJzGHkYkPkc2EyQZDBlblv+MgQbcocOkS7M
# DATA cikczz6R3D+dDwFn/k2OjtCGyHSBbWElhLjD1BATjxwNwoUY+E7n47HCdmogE/G1kFdAJGRwrOWYngHKApP1GObCPcvn1sS5RIk+
# DATA BhjJeQ0J52W4pl728pkqEGTx0W2Lp1s+jiejFFtXFg15AmdCvADP336ehFk8c34ht0QeB2NK8oCnYF2Tyyt6Ls6HlziqaXw+SUY5
# DATA QwRYMcyxU6wMb4NguJWwqGQBrXswa3rxVMQr/XyR5JEgLF1gIvOLX1Riae4OXuMZ6RTnYP7Eqpw0p+gNItQfEifAS7mwftDG4YzJ
# DATA GFEhIq4YwaOv5vYJ1PsiSQ0mJPvRoHuHz47i3eeP40cHzx/vH+8fPD+KonYrfgxKO5aB8djSsUfll4TZ8xGb3a2a/d15AWk0KyMv
# DATA gRznYPdZgvVbtrM8GoL9j5I3yt6Sqyu+nwURMjIiJN1SHHaeXQ4JHPM+XazLJH+lS88g2DJp91dOxNjOyFScr6DCO5UzYOIYmZXH
# DATA 8V6CqfQREX/TFFeaTzuPl8DylvDUkr6Q5UsM+iU6NYgAYENLTGJ7xInSIW74HPsnIWEyPU/Gwx8nBuDHk3hJGCKGkJUJkIwyMJiC
# DATA 0ZG4liZXLMrThyvwDnMQ9E5E/A4EPb9gGsEESFiHYfCONTcVuoC4cBAl5kQXxlH2BaRifk8IiMeHeHEAhd7YRBfuXfAlXVME3jYa
# DATA EoGnV2jx8tdSLxHmtMQT+0+xBLDUBxef4gn6ZkkBkQ11uWBtYzujHrQ3OI8dqSCjPyuAQWSvknMw5zKMU0YQFrhE7QCLEragzCny
# DATA IfdmMh+lIrSS1JOCzPdnQFmswkgvQ3wcDY20gIMZ0EmwbKKoRliO+0lPuPPBJWjG2Rf9DIecfZH15zPV4ehWR0TQIEER+qj4JOwX
# DATA IvfrRIRiOq8Xuk9CAogkoznIoqUUUUAp6rzZiePBPtmArGw4vBV9lNUI7Rf5kBgnyQ4QXaDwsFTOR0V61WuQFOKVOfSG0UjPARB6
# DATA nRURne4n3XTCnStvA0wRsjFNrgNHhPY0qlEcJlMryotaQMJXpnoVq3dGmUxYdMSY08n8/AL030JUWbKcN3hADNVtnA8y5dgixKoi
# DATA LesHXIST2VleZzI8fzFIwMMB66tRcg1SsXtFm5oO6ZiespT8fAK1EyTDiA/ZFzNCDt4vaw16cInMNyZ6wvDGQJfDMT4BxV4PmTtH
# DATA gyyZWfWJRHs7M2534s3tUG3M81sRP5rhgISxK4ySmYoXvG3w1ykpptfMdwzFieuKrIoX/ib0haHqeyripEYDM2Q1ZxIpMOUxeFxH
# DATA jg0jkZVeQFEiPjQEq5VjiY0hxJHt/QHpfd45gI/mrBUkmDZnmsmbJJEtYe6Cc75iYuz4SxLhts6bolYLxHEwpE4KceGRLrNslsv8
# DATA /Sl+nYqA02nFRyLGPYIkpNx8yZPslkT5DsiQMHzSq0HZ8PNlQNvZiCHX0b+kfA2GM2JDB70fZUy1aXh3q8aT8bKKZWbQxCO2R7OE
# DATA CFYa7xtwuZc9EMo9FCI85N+gEw77w2QU5WaElIQIkcoSupKTc/A4Ep/1gTzuTVLco0lZb7ET5UZKFxgQ9Om69+ckwKnKdklAGEH7
# DATA nkNVIpk1UwUwZ90N94K1n+Ryguc8DYw2zfRUyYoZwpzP0XVO5/t02JsmRMiWhBsqJXZCg95NyzKUl0aWl/JThEIQ+iajTDG+njQI
# DATA dPp2akAwxqGAHujZgLr1XyXnQtifJT8CCB6BSE3G1rQncqTSIicCYAJ+PPIe57vda4jwDiwfi1wl5NSoAXbBam8DIEvz0pUHmkGe
# DATA FhaWxGW04eOSxUGCsM8qH8pLTMQoEMw/nMpDcAA270ZLhVUsKdLQVYNpDaSmaRAVF4MeJckMBAfA7JuXovorqP/ZiAj7OAXxyPmM
# DATA BTQQRcHlDAyMdqjKGp2APBzVh4QG1w3iwrJBIdghVkAny5siidD0w1E2FTwU/Q5yqjMRynO4Q+7Kyl0DAZi592hMutyKn48mIA35
# DATA 1UQsIUJgAkIyDEdklFIQjUZRUbkcw3yiRkcW3WcZQRiXdTRS1BnIKt1OmTg3eFms1nqTsUFr4pt1ZKOC7gxNUMirGVtK2DY6gd3h
# DATA YkI6nZUUAsvGDGJZJmhubpwZtpZHxcvKIJWNjJav5rDDkOI0mYjArT+QTuvMOGQMNRY5g7nGdOIJmYAqMIKAKSp3uGS6k5F7ObyU
# DATA slrs6gmh5xcJXYpmXHWOkWX4nvhglbJ4MByxHJVP+sTHU7msepryo5o7FexiX8yKV0us1imYl4JN3AzX4+RS7CLRaDh+RTR73rOg
# DATA MbKAlf0XWvHV6NGMDBPtkc0eXguSPdJklhgriSqmrMIKKgygoUJTmr3JsrEAOfLX4FnsAd08AK9cjyqoMo4HGGTFfGNJneYRWV2n
# DATA mbkEcTKfTbBg3Z5oXuWZg+kime62lYTXtEjxrBEzTy7trlZa8UewhfXjF1b5IGVxF9qfWHXjc/YVpBXiEiOj+dmIbGRHIB5Tsvi+
# DATA MLZQAjO7JLCD1xNRT4zkJvg0I/SLPDsEPX6ZzYxdxcyffUH6zZCk1ASSAhkw2B49H49gjqExQjuxoSll7U5VUKgnkNXlPIz9i3Qi
# DATA pyuyWqqf2X7qLYd5n1h6dSSxZY3ZzsgMhRgd/shnwxl0ApG83eDF/YFNw2oPFfhcjN/TSM+E7LzJUBwB1lBM9+J1MhKunDuQ9q5D
# DATA 7Q/H+zlUShKJSbdpMlhU6hflNVhU7nwIUGHJ/SKCtNVbfYMR2N2IJKJET8K47niFb8jOpG4isiMAZdiNY1ajAnphcrXR5BbD8gkh
# DATA jFBfclHCjaN2yktR1kLZFdrDaJ7jGEaiV2BdTMeNPZS9L0TpQA+HI6G39JyzfxIxVsOQh6fGTUMWwGuGRWTwPy8qDHQdrUrHphWi
# DATA VtOhyGTKFwTCkap/TLDsuTFmMLe5mFujeLDIwqFFutX4Ep53OjicjA8JXAg+oF52kYwGTb3d/JXYGoZkphVrIC2lydeY98ZbByAu
# DATA hj02YQDsfGGMIi9WMHGdRTyi3UaWuo0Dc3K1Rw/ZJi/ndTG8EsaDN1vk+zZQU5MGRhd07w+n8EaT3E8SfeDeJgwhCV1tnlmAoUxc
# DATA sG+yVsbxEQuIaiQNvdgPydLCLKTTjgix2KsAgJPjLYf3CMtbbREFIU8Yvf9SnEaifB/KVX1CoNkFf1p+xAt+TeIjxnzKF/H5JDg2
# DATA Yp1Ajh7xZUi2qWXzJCHBBCoWAEx3MZ6MJufEPqBBJuxicPDxzD647vFgPgL3HjHGYLPnei/0eVJ8IHR1OobpfLb/4sAjGDM4qaCR
# DATA JymUV3H3rLRhyu1nlz283tnaWqfbFBn7N5tYDXIYJM3IHCQg6gdAwJTExc0erHNYLhZTg5BCNsXLmhAYaKvqDcRxsfYApO8NwTmK
# DATA kwQQi81scWgWEdeM/yppewJ2IaMQUqcwltM+lBBXMEVGXuLNJLZCDi1eTWGAYtTL+6ME4Ra0E3bQz5RRMfuKXZgCABwY232VinVA
# DATA kcDxdTYmqsoKI0g5idq+QMuySFOuOVPT4VRwDLe1psDUnVlolo4sqoYmzq7bit19/dQEkzwSg5njOnqyhWgTsynlyLU8EGCEoVj/
# DATA 6VC8aQQ4XJPh/LKaNI/zK6j1k3k+4liXyDNT4Rv18RBOZ2SF15CYW41ZD6NXWXZFp0XWa7qs8r0QFiv0hWISCTzj64isJEYgeW09
# DATA Lqnq6eRMmhqhWwnPhnNUCBqltyxA4Zf0oKH2xfsG8Bib2kNexjlfHChqzn+wwMaFpybGUh3aue0xSggETcIBGYRRMOLJ38R+HFD9
# DATA IyHRITJXgMZhxz9u3xXc2jM2FBszoAYZiHuJRNtBRvLvmo9mz4wkpzKwxlFV4JtvvS8JpSpbFM1eVqseqlQYvKTWFWPy8vHVEAa4
# DATA bo1AYA61W4Wr6rTK1PEy0PgMx7i2owi2nWNz65mt9wGoa890WImKDGYFUjRUiw3wQMw/5Fp8TbEnKUUURFHvK83BEWDOTVmlKsgd
# DATA 8DmxYL48q7CJNowIrFoeW4J09blGK7gfSMkxQKXDWlpwNZawsX5D5Ezak5FKmfiDrE2tRuvZ08reOvXxkS0Qz8Tio8dswPkJzEK5
# DATA ccomzqvlvfwGPFis3eQol4vd9G9ZgXVbGhABUAwyEFtGpqahB7xSnxmocqXxVqxLNnEs5zCijciDTtIyWbcv6DqQwZwNgQjYKyge
# DATA 4oEfTwr6kw83o2U6gQwBbGI99KwqEPOhkgwJuYS/egNqyBRHYeUZFitUWUl8KkaptAFTu5sQ3vBbnCGADNMckXnFPREtdIs8JFio
# DATA HShgPcVZfMsxo7voQWaGeOEMwmnF22CtBKyisNTMUjlbyMWYZ3l7KPMIdgiMDZzUK5ZmVxTVBxuk6iehkUgCfCBdj8V1w4JOEKAU
# DATA CCZMlcMRsLAe29uNx9IYXUQ8uCRvB3EBazdvkmJHKim5iV9PRogXlR3l8KAD1ei3wD1o2Lfn7h1HS8n5OaEt+VGHZqUORLz5WR5E
# DATA Lhk2rSuPjHlTRClmjBJFggUEgs6kNH5NQxWjXobLTiBR25TzsKtyKioHuYPGrFpVHR97zPH/zY6cxbGfzCUEz108ojA+x3feSMff
# DATA zUDAnHWfEz6HeKFMEKbAy0oOGJoyKky5lm8JqYkc38pBYwnwawvZl+dgu8Q1BN4sU4QbU7NKe1VhsqIIIrg0zhw7BIlRRvjIzlUw
# DATA cDMrh3ICnsFyFTvXLq5zllWFm8Ni7yzG3q8VeAlPogT5IJTCRsxF1ca34RciVyDkBwF2bNUyI8tgUR90CWY/9twzfrK11ITTMZWR
# DATA iE9hxL+zPSbRmylp0mORzZox03CRwcA9weTpPlCg4TUiK8Rw6j2SR54NyIh3V8JvGJGhvDMkPLFPjDtiWODlg+mTS4U8B6rsGb6r
# DATA zNaEvXmQUd8hx51GTqi9zVoqPNk/BAk+kFWodLPQ5NesPu9IABvf+7ybxg/JsjP47uVEPO1qpcE1yidjDeQQ57KZi/QY33MwzCNn
# DATA abJCKWMMRdm6UDoVzBdhMwm7pTDChOQ/FfxFplIc9ShjqM35x6PxEd7BhHhGq/KjFKsWZqQqE3PLymBuTDZigp304fJleUnUPnJP
# DATA k0+AlHf6jqWkyFhrvTDttHrJwvPsZbC6WqS/9oyott4TiWXBxe2prsNXUs5BwSz+DbZ6Q6IA+OvnpPnzVRHMEJg3RMATaDl7bxgg
# DATA WX2gqquI7T+5NgEq7kuZmE84GsynYmOTkxYTrZVgVASPPR3yTnwqaJMeWDiYQpy1vAJ23V1VkL28hI/NhWgSaUycXE8bgaloXBfL
# DATA itxnplEEYmcNuW5EEt8qxCn3Qa1BTp612OOHotKSAjIcRzCrJZ41FTwf8pdl7N7O8oRHfGMCbQdDcaxFCy7AYSDQv3GRuBBocw4V
# DATA qX61qbhOKzSmQD8zxtflwkh0kHJD0p1HNycMFT9sHuhlJHlkC2/BnO1nV1k2RQrJMv0rgVA29M1Ak3MBhmPRrsU5lnGIhcCpwjdc
# DATA 5S8LbWVTCq4Wyjhggq7Hob5bG3DMt0ANHKqhetc81SwCksWZ7gNJPLOctyySyMls75sGhuqToC1am0L1pSGUD5zQoF32GvasQzcN
# DATA /QslImYDcchATVoO8bYlXojHMTlqLp9fijDPjxiFwkb6RDPK+eI94yhYJSXdByke137QCEWb+DzPPAw+BycwKHA0IWTF79BgU+PM
# DATA yR2XMh5U6/hlxjmS0VwOBNtoSQHHJafoPwqYI2Ec75FEORzrvZJgQbMtISXFzSJscTLvzWAtl/h8Z4vHwUxGrwXKg+S1hNizRJAw
# DATA cXxSiCGy0oNlKxyt5AUZkXrRjJcCQAWRxNHs+orltYlEkAG5bCgNkBNmY7n8Zu1xqOQbL+pcc/iy4uSxbIIvRsI5by7opPBoBCV4
# DATA blYpRwS/K5CLuRMj85VYyLFwTmbRzBdaGEXZWJGuEuyFlZvD8sZgdZyu3yzhyJvI8XJixumcJFoBFVlY7QSyXPiCaWjm4fQN5tNQ
# DATA PbbMsxRAOMZmPzE2ZRq852Xx8F4Q+b0vsSuihu4zbeK/TYiMf8G8+Dj4ri8mKWwxGKqfpWQub1IMwMVkqhHa8avsWoArpG7oxjak
# DATA lQGswTOsqkvMTDn7Ia+wIZh4tGCBRH2iitQaTirLF8tfWbA8srYgjoJC9bIiM1HnG3T0OZGC+ZgpqIqmQeaGEKzIUEjKaJtI6B6O
# DATA i5wPQgTEFCP7kvAUdvUhY4aU6dBLQnjTo1APStTC6e0PAsfSuEQkfcOlIfaqbdFk4ujy41IGmownKpgPWxcd40nj/f6ctKU8sm49
# DATA YX2Jmcq7hRo7MfBtizSkw8soOEsK7tB4Yo+vWRFNI4yustmcklyNXBmJ1spBG/VKQ2G4wpxFQnyCFPtjDbRdIPHJvkNrsAEqG+h6
# DATA ma93RpqNtuiGUcLrfGZSy5wN2FpT2G4SDSljV5ganfV4Ii5RT7bD2zNOVBVnCQlx1/7NKmCkJkmJ9BxAnEPXbMCVb6KMGOt0QOEb
# DATA hwfPGhq646/e03gWbbwcoZZEhSHMDfOHM4o1SYYchG28KozO8ysyyUqUgPpF+L66K2OhMPU2YjMGFauaikhRCTgWl4d3DUoswqov
# DATA SWQkfBXg04yNEm8usnHJQUNEKhsNbEiBcfKlRMcyCQpiPuXS4zwpzUyEtbweTkYEDtncfCQha0SsZ5M+RfcNlA27qLKkP53kuT8Q
# DATA Byvccg+EIiw8ZSP1stHL9wVWXhzJwuGXrY3CpNRFJk0fcONcZfUuxIV42cXBslExdEz1Tp7daH8gz0wLSQSENPKGFgwwgY8xRszH
# DATA 5FxgRzQZATUUQLUnwAqenl3n1zjOxGC55H3nXAWU9DTN/PATwm6NEy6ZD63HpXdtYlIkg0BS2jjWbpxJgss0M8zOOaZaUfUiNHNM
# DATA fTfqpTEhBOJFMg4EFh1BBSR6QlK5KFZK9G2IypI64gdp+0alIC4hMoxUXDZiZyvl91BcFyvSSeXaI7Eqm+hsP3rUejPF/Ea/6N1j
# DATA 8d15ZiJDyCcmP1fGFqdPBRRMRYBzEkQkaD8qhUpQAJkwHrPt6h0sCA0RU1JVkAhtItEEdUm8ANm8nGjgSPUkxsebzDQdh8gbm2jI
# DATA yS1Ai9jgX1+AIwo6Y9dy8arqiZm80WXgPVLaoDmRNi4axxuzwUKEc6vhguTYSBItWD5RCCWGTfWvqoWDdaTQ2xNGnrEbzpQmYItr
# DATA ZRSEm42jl2Z0hJx7YUK/TMmLCeUNGWrrI7ckmWgQGMV0YJ0Vy7NnyJHxKio7FuRWdMFpvhxsxgdnxm7cSiTCcB3+SRwLjzUohzVH
# DATA E4hAPiPyI3FSyNAIDdauZEJ4q9z9edxZY+LZWS/O/ZDkSTL0H9o0SlZNpq8to3KJKp4JWNxXNuwDGhqDB9huTfu5FfhdvN3U2ABL
# DATA /spI/ZXGoylgFhcXyRaJKNLDmawYZt8XXoQX8MHqVAGHxYmdD8dWaXWYiUFc5qj8VqXCsM5m19+j/NHpK6aXkQeNN5yClntWPmtU
# DATA kQUktoSJLB8G2qfmMDUXTYwUzP7oYI09guu/JJfyhzi/J1MP4lbXNouUCWD7QoDcSIBGDgxCokLE2BQqCW1HIvRUjWBz/SVwiH6V
# DATA mZvuUVEPVZ5jWOQy38DHIHIKX46DUDG3co4O8JeOaHAH4OswuoFobB5sD4bTaeVRgSY25CZJRRq2GFAqwfxS2S4vw5O2C2IkSQwc
# DATA z+eeUa4nQTCVY9qkWAg2E46/joQ5VW5Yo9qFPhVCsYoRFsxpyZAAiYwo0pIaxCMbyshCCe1Y7xTp+sbjYqNGnWnbsMQwjC3lODZV
# DATA UQxPHkqIuOgoiV7zqnAbj60ujNxKRLUzIiJkxvJGHKlV/iigzzhHiiSKUv0nu77IDhh7A7I8UFWEQFIxgnheX2Dz+HYVS3BoGO7c
# DATA c1X7WZ9etarQX80hWxWrJj2Lo69hvnjNRXuI/ixav7Mn8GJFNJ1UmF0WyfK824hFaubpNpzMhmT5qTdNDqEAABj+agAooW1Y20Au
# DATA g77Oip4iE3nr+oxPUcnpEAi3KpXvlgKQvLszKd6mphGCNNRaXaouMdQL9jFyki2NQRRuZkRmJ7Y/jERbJ/T0PQ26WdX4wQqw2s0W
# DATA qxPDsdgNXBQE503ZHAdXH6hwZppuzPMTW0PwaGQxqBzaRvorCZTYBwiTl+kgyridLdLZpFra68lQNUKOCwvzgWa6/Mwvr+SX8DA3
# DATA 3ffxMwmZeXVGyqk7mdhByPyU4Leri4BcdchA8YkXEsWiNkX0SRkwVpIrRbqZyq3TyJZqE7+mZ0ouCmwx23HYCiCKaiOyQqM4adVy
# DATA y0YvKBajSrkvyAGCzj4YjkMQhokoLl+V8DWRFPemizHSwSMdnAoX8bWmizNQX6E868ABIsTFCTyZhC2/VKZMklrX2wivJCllMNNz
# DATA 4AwCRc9n0EInDPMgZeZeIIw8EHo7Km3IvMH7GGa5t5Po7p1oRaehSANItKL4j+FlZhUHx9CUwmDohfhicj5Fwmw4nSsqLteFyvfn
# DATA 6vJzo1rorvrQjTReAsu5siquLIrMb44u0G+l2xUaW6zhzd1Hgpe9XmSc1ToRJDGxBmUBYcIg7AS8TdpL+R4Ln/VXw2OxzczOnWoo
# DATA w8w/aO/8m16KVvynkJVYg5zYuhVUOSgoV2g8/04CDGJxSX6Joq0WW+euOM2G4hpV1FTH3ieSexWE+JvYQd9tkfSlhEMhJwqMUcI+
# DATA zCJJM6BsND9IxMvR2x3D6T5KJCDZ1u8oh9yxpZ3FYfUPJMb1hDWZ6Pg7HNGRtyxdDxURYtJuMcMo94mFkZdeTMIEezGDMjh+mC3R
# DATA Z7mLYaBtFd+Q6OlCsmCmecKi8UkBGO/WKxHXrLKKQwhrd5HBzNZ8kRQ5AXIpDVKQTeUIZVMOBqUbL+VvONiVpOJdw+30ARWcH8M4
# DATA kpPF7BJIZkJL8AqXSLL0ZkFeUOjtCPipoU65J8qWdUSrNDQ1VbRp5QOxBeuJSOERnhNOyR9Jlk8RqOE9IJOwFlEhl4FJ0ZHcwSFD
# DATA rHcdZuN48qKrcoVKMEtkYyP1yHlllkSy9/001hMks0gyoZRd8stCibjlPKt0UUasY2USbwpl0DzD8V0iaJTHgLv1XHDGrznFVG3R
# DATA RZWoaIngNXFQ47i8Ow3pFtcNAxqMwt8rkV7vgH3CITEfFJpqH6BoGbqcjoqbWHrxgYj7+7pGSWwIdCE+LYYTdjxCWwBpTkURQIGm
# DATA iC1lTrwiV+UQYQ2xlbAgKiMwmBItJJuumCuw0H3mb8Ei64I1kQATFX/nIPZZodqoJqdZ9o7sNgpwKgjJqk8TxalQlHLjDdN0OOuP
# DATA LCSME5PnrOxFYnNQsEBVv8if391Wqgc8nVwj6u/ac5K7Iqz+WqI7E9edXGF3TDUQ6HZTSJdgaxhAy+6eZUnXk9Pn6E3+zM4YSnyc
# DATA kxmEnFrnRlWPPLFcH3aEOnUeiqZwI5AUiWJpukhBrnqcjOQiEmSm1nLllyajeVwYEudOdFAi6AXPnZuiZ2OxEE6mSyYIpiAg0m2y
# DATA 1laOg69KhAkZs1caLaheYn7GTJx0Jcwm0ps2z11lPBf8bwIGdJm4h/6qbfk3zZoInnOlWXyAq++I6FrwdQRmk6VedYiRb1y2Azdd
# DATA +NCI/FhUsFLFGpwLsU4R6s23TcMfqHwbO+q8s2bhGqLbmERbm64clYOKB0W0YMOf5PCqs6oIkmZEVhcV/4ynWLa6cEnsDuIyVAXR
# DATA yNz6qqTTirnlLke+2ZQ35IqLNPUYJ6MlV3bMhTkYI2mkR5SbrGxOsOLiOwQ0Mcnl/IgNJQ3MAewECHjmniQhujV7QlfClgubFk9V
# DATA 96ajlOo7WWqzLBVcAsXaI/ghCi7AQBIoIim1wPFRdJJ6wSUinG+3XG1XhESqJdwihsjsuu1FaEFmKpOlSDHSQjq4TrRhUWxbWgq3
# DATA KORhfG1MIBEezdT2JK7w4Uxsa5pDRY76iSoqUuCUI4G4xANrsezKrNvCZ2Mzckny5Vrp7h2ZDwFAiSQfcpnyuVrs5Qm/8mGDiAwK
# DATA APIpL2nodsEwIoEGIlHY8oxaH1wivRfstrQvgxh+qjWPW442KoirVNgDa+Z8t5HI2+PSQiUja2F4qC8imNIFYdgum/MjWyGba0NT
# DATA 7KLJ3E3vTMGxceJJ5Er22kkK6QGWMbPHPyzuK4aEaGZdnGT49MJPTTLUgr1iD2RRnLjAZBcsSk66c1EyMqpTKfoIh4YoiLwy35zd
# DATA EaKDKMPD3Le12Apa9VU7Q9OnRdE9aFHZrc8u/VTxhK/EyFeRrP7jQuup6t73i8hiyudZ+4t6R2y5GK0sSizBqPoF1Iq1MocXNByV
# DATA TNdacFNkLmNZkYVJklxVHmEUvil8xyqnfujFkFIXwWAkiFokFeO4jHQAl2Om9hWSXQUdUNL1deaCIvjOUQHqaT5PJDBKxGRscpwF
# DATA JTqJqY7C0DZyQMkxC13zstV9VZg1NYrinBvdCk+oztssKcmcas3evyoaxOKAH5+b5aqqVpV0sWKZLXZj4m3t2gyriKyjgvZqas75
# DATA mlFJdx5X4AgH4MvyiRsEJmpBZDXuULEolwsSTiHiHhu62Z9s0+9ZRN0tggUTLVFdjOmQmclkes0ZoFWF2sT7JiXnsDcvkkcis5u2
# DATA DkleVFdEls5diSlXEUAkAqfYFEKFrMziwoHCkNDFWodX6ciVeC0qxGqxYZHVKb3EkhxyWteeF9SoHr5IfUg9khs1kNOl/LE9zPRd
# DATA kAW6ABBmgFfJ9SXHHE2cu0BnCOomaMkUY0PVUnXXEhivJKVQKc6frzi2yGRNU0TbkmlnXBUqYuxxpbthjKtNTvfx0adI7LlCZpkm
# DATA hFlrATmzgawaSlOXOLZhph0gVDuf5KY2cEMYBzkZsA5O/5NAy3FaNbW9oBpnnqvQYdKRc0MP2edacX3VUUJry9gikEpVAkVQR9Qi
# DATA m2QZwoTq2iveNp1dfWUT1T6RoIiCP+0Nifa5sKVNPeOezZPgwmbTufXdqfLsBc+wOkxhiEOuD6jKpOt0MbAmmaCatYaPgK5ZwbiX
# DATA hfGL1rDu+y/NNrnUUgel7lBu6QiG4YwfxFkfcGWxGoo0cZsPkdoKdefEGJFqxSyUs1Z9kMuqzbliibgqPJnRLbRhoskohAHWUhsS
# DATA b6aocqZdm0prACIxWZrX2oAWv2vdCGTx8UlMyNhhDpMEfpPAhdpNMMLBoyCFciRirlQpKjAAmHIeJi+LbBK8dfeaspWS5d039OgC
# DATA Qd0TLthRNAoZakigZUOd83Kb/DX2orOECw2eyn4YzY0FH5vIaOUc77biLZCWS4/VR4WASM0P0dZMYvOzYOtNWOqbBM0TAihZlZtd
# DATA CYMpXV+JkTQRY2HSlqux00FhMfT4Qvmb+LnK2Puu0vhDirV2UufiNipfNUZP4e7CECMLFMaOUsaIhDF4VcNFu7WddCJbTsOrfj/l
# DATA DY5cLmq5WDpH//GUOlNkczJZV/PKrzc4o4N/lEZenv9mUTFNy8DMPkS4M5buoO1IZZrp3WnSToNicc8WsrZJ8PBmRbZ8l2aVJrao
# DATA hc3i1vZFWqilcjFCiP06tovz3tX76ie228Ybkdd4Y0GLFBNQ5LUjSgPJWyI+jMXB2hq+KkJaRadYkGb8SrkllSkp+ciMpBT04dA4
# DATA 5so+I4s6/EiOoagNkSuK4srg+tUvCp0sNGWqOkadoz/8/I2g/AfHhNm8ynLBFhN47fZqky64aIEt3sISOuf9+rFT5k7dAwREk7pE
# DATA k3BCePnToNFVYHCjvRI/BbppoYMn0ORSzRVLXNm1qY6lzbq8zjZqx7tP7yUh5+QbJJDhX67pCBD4w0UMALIfaJVCKhx1hXhJm46t
# DATA 4auuSRFBlhYrUaX0QkppQ9TGKtIOLTwFcBaSxqXKbOBv07F1WRoMA3ikDCzLpoQXc+yf0MM8MZ5TNUUbLhjZPAIN/zXKho0XlxfC
# DATA lL1qgEUFgC3p7aeEF2dPF6lJRa+Zu2+8GomeZ/Lk2RAXtAxSk44JxjMLjexCp6YyXbCCOGi4NCviUORwqBxUaTVDAde111tJpjcK
# DATA xZ3o5CIQ+xcT4wIzY7GZ0y4zqlqmh+oiS/rLLB0mcOeLa+nHh19S0+tuMKdiTVGxl9zdd4FG0rSNpi2m8gV8mWq6CwMIQ3e9A5kf
# DATA RuR5goyYJXDh0c0bxsLkxJenfLRGwLc7IcCeq33Oj7nlmlAavR35OR9eqXYwVP8NTzwtCOmUpa4B8ZOKmCmWR7U3neH+vCnTaJJR
# DATA HDJzgJ5E/lB20CQHCEp9pukBRPQ+2Tvci/eP4ucH8We7h4e7z48/j58cHMb4IX5xePDx4e6zZnx8wJ/3fnC89/w4foFGWfvHx3uP
# DATA 448+j3ZfvEAn2N2Pnu7FT3c/o75QP3i09+I4/uyTvefxAQ3/2f7RXnx0vEsv7D+PPztEa63nH/OAjw5efH64//Enx9EnB08f7x1y
# DATA +60HmJ1fjF/sHh7v7x3ROj7df7znrwldY46w7CVUfT3+5ODlsV18dPAEg3wef3//+eNmvLfPA+394MXh3tERFoCx959hxXv4cf/5
# DATA o6cvH2MtzfgjjPD84BhNbbEzPHZ80CTQmGfN6LQYjP9s7/DRJ/i4+9H+033Ai3qGPdk/fo4pGHa7svJHL5/uHkYvXh6+ODjaI2ZK
# DATA IMQgAPjh/tH3Y+xAAfvHL3ftQIAuxni2+/zRHs3l7TnCMdF2488PXhK3wL6fPg6AQoDaix/vPdl7dLz/6V6TnsQ0Ry+f7Sm8j44x
# DATA aLT79Gn8fO8R1rt7+Hl8tHf46f4jhsPh3ovd/UOC0qODw0Ma5eA5oRDqdXHqgXWoPTXx7kQunhP27H1KuPHy+VOCwuHeH7/EPglD
# DATA 4hBDaOzdjw/3GMgePkSf7WNRdHIWKWJBiia/gh8cUnwO9DqInx083n9CR6JIg7Ztn+59fhT5EAGMHbrufnRAQPkIC9nn9WAFBCE6
# DATA s8e7z3Y/3jvysILmjLTpcTM+erH3aJ/+wO/ARRz+UwETeiD/8Us6Vnyhg8S7OF8agRBTzjB6iUtAyPfcIA3mpu/8xdbd3GWEjJ8e
# DATA HBH2RY93j3djXjH+/WiPnj7cew5A8f3affTo5SHuGj1Bb2A1Ry9x+/afy2nQfvl67x8+jswFY5x9srv/9OVhEelo5gOAkIZk5PNO
# DATA Qp44ajQjOvx4/wmmevSJHlscXOPP409wFB/t4bHdx5/u81XUebDIfYUJdscjKBwJ85BuuW+af1jsOyqlKDmulQakzmZC0WOjAIVd
# DATA yoYt3CJx2mqE6GUq/YwmVNBCkpekqrLGxivllQQ5CTCPSDjM3ogWNGd1j5UbkY51pOSNSR6iOqWjieT8UnLTF9wNAl7LMZXDRRXC
# DATA WSZFo0X4IJEb9sqRt/YKu1yg9ppg5CAnzCWjhIBwae15oRCZDYmgqg5g82FhW6AfH2dlB8VPpC3VLkNAIv+OTdbB58TFnkMc1fFz
# DATA 637U1kTaOfLK78EglbS545S613SR55y0iqIOFKo0NG18giThprrV8pkUk6IIzwt2x9hIYXWpDmdR2JJWhJzM9CWXxhhe22Wv+7R1
# DATA TuYuF+FYQwmbFHGfqC3ZyaUmK87K9SZ0dJ9VojwZ0MZovfbtS9tYdKYpOBxx5mVfSNMZ8leaGuyw6LIwpcZwr/hjWG+ZR+Ih8gs2
# DATA BrFQbYrosY6z1HetK0eixFLLw6sJ2zbESGUKHqE4zcgmcVAULyAEmHyXAMnvmnJ53t7hqKNMMh22h4YsA3K8JbZ2lPpWWt8rNJr/
# DATA LhX3+14cf5dfn5gszO+RijfMzfC8Dv+At22X6eBYh7M46MocDWfVzuf7SLpJfn9BvGlUkpLC7+JtplE9TBVulDWUVnnfbnu209YF
# DATA OaJMkpZRO3F9cHKirhtBi+i/EbYe+v2JZRxjJHfkZhAV5SXAcpG4FDtx6SjL7qf8aA977ptOqq6JCvQx14a3h4GWd44dBfXfHBRF
# DATA mQNGU1RMFn/3YjZD5/AHD968edM6H89bCCh9YCKBHnyPU/hyVgSCCjRU60WoIztJpC05F+wnk/AUBWf60uAkuaKgJuzNxmd49Rj7
# DATA iWu0KCuVbse3mCkj29Px2gFKSnmH7eaHM8MdhYfY0jHS1VuiM03F+2or+NTHPIyR9YyrQ7Ccesy4vk5iqjYVihHfY1p5sclM8uQQ
# DATA pJHbNYiPEUT8dRZZL1hqA8SlBY8UlL/OPWu4lvfUAnPc6cmqcsx5WcAwNwHNl2Ya9eTydU0DpoeMAzb9YNUoltbBWiwy93kB6ARG
# DATA hhQysUaTa4osUUu265Rg+vtl0wZH1ZHuh6sp7dfYA0nVoKQamqGGThZacuEUXmt3ryPIExvbEOInIX3QXlIkGfpCNU57j7gDNCAR
# DATA 3XkbvvH7//4H+Q86yP6jvdZl+luco43/1rtd/hf/Ff/tdFc75m/9fmOlu/GNuP11AGBOwhWm/Hd6/t+Kd2dB83SbihVF8PONE/IF
# DATA aYa2pDpLEVExh44msxloL0Vzo8+k5oGlxKc52o1t4DzKG5Yux6nWuGJasrzaai+TG/Ohy3UxUrI0zeWSEyLCaMsO7WzZYsfFD6bC
# DATA rl7ZylnEquZXGqoG087ySqttrX2apUbjy/uYm0RTCIMzbgbkxkC8GzTzR3vPSVD5CAIbxWBPRv3D40dG/GaQmDL3/WtXks8sWpxo
# DATA WLOLafns+MmLpw/VCcJRkeD8ANyDsemBeT5VU/IxBaEsSxCKnYXUNu4kYVpTcS8fgrQ5NPCel2b/stDt2BDrc0gO814LQHwwNWfy
# DATA oIdaSBi8eftTOEgK6L3rsTEXFq145AfHT48e0HEtEzjUF0P5PdwVk427VIJf0EaTbm6dyX93md+tb7barXbDgNogGKwLHLei+MWH
# DATA CsObK78QoJzgQEaqy7+T+099KSmAqtX/Uf67of8r7bWNjZD+d9orK2u/p/9fx38PPogP51wS0BQ3h1YpIRRMmqDvcS3ZA2lAaet/
# DATA IInrgqo3jNn51Kf0Lk4wAGn94EFUI7uM5GXVHnJAMsJ983jHyMn1GpGK7UFea5if+9PrK0ifxUfka/fYW1iShvll8mgk9VnkU3zj
# DATA v/gAqvIDiLFMj86g1VPhvAd/eMWPPujzm27EtId36/VGvPO9+G0U4z8K7pW/6D95Sjuk49Hn7Lmry8QftmRUdTt/2JLRP2xBvRnO
# DATA 6rVWrXHSPo0//DBuN+Lv7aBv1ofe0PQf2lCgf910m81g9XvuQV9avjqvNVqykhfnjXo4si5eTYdHMwpb2+YQYegErWz8ukUW5o92
# DATA j/bOXh4+peIYX2zHK81bxjiGpgFjwDNq2pdvIw/7DNcVigbYY+GnVfkpGOumidODWgN3v+wWs9YXLafRyjPS+l4kpIC1oEDVa/Ju
# DATA rUHgrIm5rxbfNNwsN/E2k3/uxP7Qfq0GzTGbIR3y1PVMG/LkDfTsGYQMB0RSq9/wa3vT6WRarz1WYqlZeSNTIpeqMVBbRr4617G/
# DATA j5oZPbpp1AnnuEDyo4us/4oH1XjlXKaI395EDx6IcGJYljjA0Ubsj5+6ynxQ7rnARCKxpJwKwjHOUinH1jbBYMbFKmILXkIcEu4z
# DATA F9xjAybUeaplPKRGOFzaWe42M0RXX/4hjUXZMSn1r421pRZqbKnIIpFWEgYNvVxb29hCKS29bW6aZ+ZNulQC9NpKe2W9vdXprLRX
# DATA gT5nsHicJSPS689sTOUZl5KvbXvnpGthoMLuvR3XOlvtVbR32VxJBquDlc76yupKu7u6ubbR3lhda69srg82Njqdzf7mer+32VtN
# DATA NztZu7+ytZZspUnW3ujVHE6ZzFkzOpD7JEDrWrefbqwM0kG2kWZrbbyerKVb2Tp6PXRWNlf6myvrm4N+st5LNrY2upv9dg8rWltt
# DATA Z1sbq/10Ld2ohdek1h8ka2sb/fVeb2uQddNBf2trJU1W043NTqcz6Gwkna10vZMOVmkzK4PN1dW1jRXsZnOwkqwkyZo33qn8edOM
# DATA bgy5y6Vr+w6lJiCwB0Tvj47gA8yZPAB76/x9M66fobsKE0VU/M6obEa8s7MT13qElrMa6Njr1mwiVAXEcxsPmykIf/wJhIa3+my9
# DATA /wQ/4ipfJCtr6yBeUu+1LquSuRuNVjpEY2Hc+IvsC7pApjyz6buXpU8zSIG5WSvCaWnCk9OmcaADo24aiiKwg8iD8R/8gd2MrI02
# DATA JNV0a/TjN3dh07xuDXP+V1fDP+gAXNICgQlUEwDLlt8+mpO9CG/JH2YTAYLSok4KgKZVN06x1AsGia6j4egWWXTqAlIqXkphwfxM
# DATA i0py22kqYXKCRwCNk1arRdM0Y/ksC7EELxvl2b0WJ3PJa0pN5bWH0Y13OjBFjQ3UHOwDkH+TQC7T1OKf/CT+Jn/dYg9H/hlE/XoN
# DATA OQ5JZ7uGrelU/IhMLtDoXVP5nJ1YIU/qQl3HIUWovg41oEaEer1r4OnAuFPAR3SEsvjYDNgjHNtnR3uPDveOLZ7y4pYxDG1g+XWn
# DATA ZnE1mAcpJ2TYL0z1OJPvh6/rtSTLlzHj8nn/ssan05RdtaDZJIx9YKydlYYZll8ET5yhRMXFcXJeLzzdWWkiLr4RnpHCh8K/kln9
# DATA RAfRrRQGoJebZh4uVlRvnDbcFa/NZ4NNguZNlOTX476tmR7n4+QKxs5Z3ZBKc/gCC77ZdFrQ3Mij02t9GwHX0+vD5M3LMbm96ktH
# DATA e08RiiBPnrFT5wnKUvuWyjPh/S0d7DOOapHn5ZcdIxAsBQchRRJ3mIkfQYaQ91uXyVV9xrSt5SY1wPOu3RX1MgfunpzUkhQhxDgq
# DATA xoAz+UQ3rGaV0jOcDsXQ5fapip9OT33CQNeDl9jCNavTbJAWmaoUvu2cNhqePOLkh3oNKx2MtIkx+bBhi5BdOtHDwYMMBo7f0n9s
# DATA ZgdPqw1TWjcOcjo7m8/lE/1IK6G/4a74UTI+MyWV6avX5Hq2D+NP++Op40EMKpqgalDzwhmRGfoCidiZ/zbtbnh+hmvJ5eIgOM4p
# DATA R7kMWf1FduyjgMcR/K+H4x554nCVfPwoo8AJvC/kp+EeIcNslOanHiXOKK8ZRJfhGtB8eVsPZCe2owjTEfwBE/XRCUxUPtbi77gX
# DATA HhaGNPzbYYh9FJKxN9G294isg37XFQm4HgaY+E0eGpvgT4UVM57UFiEhB8ZR7UR56qGNHH6o6OfW77JjbiEJNSUJfWrUOL6dJsgz
# DATA lUTh2x2OVnB3fOfbK4hboeiVj8hNmRKdO0M0AYfvMUIKFWnKO40i8M1cO1Yu/LDlMOT0Q7sYsDbBFvrLbpkJT59lopa3tQYILrUN
# DATA k5++iavCJDo9S2a0JuEe/Om0ZYoU1PuNRnh8OnWLwvl1JDcxf5nQl4k/M58tRrrrXK2QoRAg/SLA0hKkUAt8Jy7MX9654hZRBkJO
# DATA +YvuAf4pjpiz0zSjcUmuMVf2hOoV4rNu/7RxWnwRG7uV//xHRbZvvzVTuHOqLdW+0/8O/rfR+hECH+q1Zq1xI6i49O23jCQ3S/+x
# DATA tHtVoYjoGLLx0fV+6lGhApkh4IOs0FIbBQtBxWUsUMVa8RV7o0OBFqO35NUPW0r/MBtJYe4X+0MLWt85hMAFmKFzczWf8cSQ09yX
# DATA Xyu2qY/pVotTVm3DbkUfAsM+pyV79JspnPfzndhMTt65eKgzuyS8WLV4nt+bCy7+YK7yGzfR4k8eKPQikXRRxVsDbtrwLjiHaE3e
# DATA NOh/TuQrktNF+Pa+K6xMMPJEpTl6bpieOgm/jPk81GmjMIzD5aqhlCuSQL5nOGNp4JN+hY0pxO8KwYmEIlkSP0Lci2xpZPIpakC6
# DATA 8mCSYCM3Rc3MUXC6oUpJmtbIKZve9jZ/E5LeSmbQCMQIFvFFV6gSIMwI3vstmb5RRQ/0NEmrY5VKBq66P4psHLdG9Meeh89yqq+d
# DATA Wj5H6RPhZI7p+asUoGDntBgCwOnDxZfYDmaVO8rLrX5BHygAyo0gPKV+Igou63+nbLBwmqaHrXZ1+B9647Tq5lZ8xxdPoHc3RVQe
# DATA SU4VC/Iip8TfsF7xVzqsMpa4VrxsNwWMvalWwAv6GLlo674CbnRaZP29PlmR+4PVZlAbEERSK0utl75p7k4ZzT7NHB06pFrK6N6M
# DATA ORLujEp+SCWrM3I44rOy0DMxaJ+5GZdqZWbqTJNk5Knkn0NqRUjlqexAVdeGnmqFC2k4UTUqI7/IKDx6K9znw9Lg33zwJyfJ8o93
# DATA l/9De3nr7PQ7337QomBVVvCEy/IwHlAWYRIlL1KE1cyzrxZ5k5txgOlO3653b8yEPI05hcbiSaRji7Pg9p0BFdjJy66CiVrbnItC
# DATA nRIO9A/M+4Tr7vtW/qejWtWIxp4zgN3lCxx2fgSEFhMUaDy+pbI9TyBteN8XFRhP5xpgKB7yw5L5AiNxTfP6gx9Ofzh+gAJmtR+W
# DATA QGtIphp8zWhYygn/0cQU9H/eYDrUlAY7FVYnJbDuaf/UpwuWT9rlyWnFudu1OXWgeOiLOAFV4hk7Vg1GcvBmXK8yyzcFBbDtql9P
# DATA 6MfTymOwy5S5CPMrFsw/tgq2e7kn8lPJ8v4+mw39Nz7ez8eyLL9jhEVRh/rxdyrHZAs94gEBD1KGghsTrIpQ/6F1k4QP1i04YNih
# DATA HddYlFbxtMQGymIkC3T2UFpXc+BUxX29qZB4hJxbm11Bh/QGNczOcI98hjaksxYVxgft/5RoBydXe9S5TEpy2bA3rGN2BKHw8lVP
# DATA Zb1ulmVxX68sdS+rKXshszPbDXhd5WzqiChCqbDYu+YTR2AFZ7V1WHfE7YIAnzyrFylcm6xkTK884BSWZI2td4HvhRVL2DjT1Iae
# DATA bHKiMHFyIEqraNYlOTTGSN02GKC0dblbBVZiW9mJnVgEkRa7VesZ+zdJ1mRQwMzX4q/0B8+z4jlHYRGwp88opa5WwSp+s3VJEa4I
# DATA ANpe+Ky6Za1H1dn1mx7KCo5em7Rha1NVkzGVaPHCHKgaDZWlaZGxyzoNvhjOHlEo107cgeGr0dKi/xpdQDIUReyKP71Oh/u7j//J
# DATA KCCZfMdniMcmtLm6/nrjf7ora521QvzPSqe9+vv4n68l/vObD+b59AHKMTyAyyu+QnvryXg1WlpaeiYd6WIpR+vwRDLxc0+hYYHQ
# DATA JIqwUkP35vEEkYVT1oVaGC4yZUSn50z0zGcKZjd/D8aXRCvMxx/l1EVb/p7kUtKE5hoNe6YoKaoI28endsz8Ojd/UuUF8zcZF6MI
# DATA P7JPFNIE6OGMiC2oYJ1Gqp+dEQ08OyM5kVtrg3xhtSSZNew01PPjUius+HGITomJ7d4uER2bNiVwNc/OiDhFaPSVUR3dq6ssNR5s
# DATA aLUUS/WmsW20NtQbUZJonsEq9WdPC6Sl03sgh+L4Bduu05cYsdHYPqWhjLM7Nt9za1HP70pnZ19imR2si8k8P7V4SYj1mZXXdKJ7
# DATA I3nI25q0SCc9bag+3dPFI1NFqvLIb8G7tuNbhmcrSzBHiz7l9UagO8u25CDM2RBO5HWxSJYOxDqRCF1bKWJw6Q99umF9RqYH2tCo
# DATA 5xq4JF+TYxBhCS2eHUty29MHTmq4g4yCNTJE6T4rfvS3DfC5X7iAiC6CD/DkNNCWX5NpK/OekgXK17S+k1NvWRWnww/q8TCrlG9k
# DATA GPL0A3MkTGSc1rZLQqs8fVKTaCR/l8VfvC0GO2DZHOuvqxGcva1IzcHJwvgczvgtOAgEFtzBnqp8ac6hBFvkUhCYIoqYsCDRRyKr
# DATA UfZilEy9Mg6o6QlzdcmUa6JCAmiKFaQEyNtRnWFZs2fIP21XaiByzWtFLAm+LgJvwOWlJ/Or+0Au2JiHxjzAIgz+t9jdV92ZQ2r/
# DATA 0jmcrl7xXYhdQ4YyjlQW7CF5SjHq0zMYP3TscCMGj/3HTk/MYBUIv+DB4kYDq5+SLsjdYE0QWs2+hmylVbZTx2DMg2mw2hUf9/Iy
# DATA 5FH5A5F9GRQijVRtGFLMEXwwdpeI+qm/DGLNrdEEeXr1ytkAV0pNwEwfYDAwT1mwvYZpXay2Gk/MeonECpJTi+7mznNkeui2BloM
# DATA n5/UjHh9za0TfkZQPN6+/ijn9YiRXdGAv3nKT9aYDb698REiXIKkw/DD8iK22pJNtpRrtPRRoXrh69tFoxJbGZ22RgSHDJr3m6FF
# DATA mYKQq87QXJIOsNYoe1HiD+45lvoPxXnIg5mA5Wb1uCeXVPRYxpWETXlNU3PnXOy8CPln9L0yldNTH87IaKwHUonY9BaJJfKryiUB
# DATA eWIgFm6goujxVIGtn59AazM8n1TpM8OV6ySVNW1XUwlk3ulstnVcpKSnnCi0I3W8Lie4IyT61mlN+jw/iQoClJNffOi7dgiP+gQ3
# DATA VVaw6I7iEvHiwrvKSMU1Q0kued8LyeQPaygKCfiaJEgdmLGaPsv8kjYzGtX7iglUacC/WUglGLMFS7ToBU99kqEM5oX/DT0ypxtJ
# DATA 7Ok5N/eBBZSeutYT7zN+6aoqz1t/LKLZV1gEhySMzfx3Td+D6eaVixmnw89HEBBRAV7QL6GysJ8Sxqq55NHu84PnqJjz9OzpLsq1
# DATA HJ8hCfPscG/38ec1Qyg14flsPqaiWfBoTmZNl/7m002PRLIeRsIIdA99qXU+mvTq9kW6Q8sfwKwUsEHpBdWiGg6sfyELoZXlfeSk
# DATA uzcJ1ae15R+mbzvdG/zznZqE3bbERqyzI9LgLL++pFTuekMacM7sDyBc8uUtXKBxB9FUuFC2B3YXP6Awz/4rpPwhN4zKl6bLYsWo
# DATA 4Se7vOLbqtK1Ll/RkmAEznbakw3KZJAf8h2iHcSQoN6cTV7xx0aAWDqQeCuKcpBbpHmOKBl7jermG+MdWSZDFimmLfqfLvRNWP5P
# DATA tjc99zXvA+vyXi+iiQp0iidcAMSHqs9LoYrv6vrEDq4BYabONHde4c4xrlAy10SBsvfaE6RZp2f8poOQ83BaswbaGbTbkTVZviRf
# DATA s/xZTOSrWUnEvS5ZBRBcOSWJXqOsmAWve5JL6ebtP/8Uhbgenz06ePbi4DmKOulsnnVjh20KdV4vKCh3coaEVTu163IPV6J7+DMj
# DATA /W1Levn8aPfJ3tnjvRdPDz5/tmBJ3pgFEFOt0jQR9xn7tasogb8knCyviThAhX5RDwlBTSWHH7amJhmYaMDmzTH+d/3mPxAl+GGL
# DATA mE9AD6oUF0MiNOwrrj1CKM01iSCtHrf5W+b+ncuvr8a1qgFsk8kSnZEKGvItjYfAZV+adTAqCbV0LyKPWfAodPS4h7j6OQoMxt+L
# DATA N+MPkOu00jX/+BB2g996yk/3Pt599Dnw7vmT/Y/Pjg8OQPoPP96rmYtibir5mp1QL7fA/oakYVqw8Gz3vQo559TzYyrhcYy9p5Yx
# DATA AIep07NDiLqhnvIa0BsWL2YVtQ/kNAssQkYIwF5gwosQ+3Dv4/2j48PPvTN1a22RKgRRRW1qLMDUZa6GPJ9IfjPFrRjBxzcjuaFC
# DATA /ZWMlqwpqJWIXXNii/EoxjPnXBddoLCpQNTkIT0KlmdPVHyuVPVl4RwuJrZFfj+kKDgByZZwt1q2+C0USJZWc7YnFTwJAgrrqJlN
# DATA JuhYKYQ7lVpOVCkGdVylpAn6IcpYxjqEFAPqpc3ielMjq6WBF9kApPqp1+IJ7hBSVK1tI3Lx2J7o6ps2hWo2WHTVZRKR/oCDWI0a
# DATA ht/Gk2UuCHNFLXMz+x3WucyAmJto3OVlifalvwUteRG22lVR8HXWOM/go8+kqIiW1+2rYO9jKoNzluT94XCHtQN5VSxQZ0Y/e8un
# DATA p1ktuAreR7oPpoxbXS2mHt1+4JlPq2IinfWowBwD1LopLcoEDQRTMVkNDWSWwDLHhFH+C1b8ao1Ghcjohg8ufkhXFxPhkiXoXqS0
# DATA fG3KdOTo4OXho71FpNPRFHve39lhVy3kKpWckvRshjTLOn6ekDyzQ87V5U0d4YoapE851OlkNkExBKmkw38xhSEvXkpaz7RWq538
# DATA yQ8RooQg3ubpd/Cx6U0sptgP2GAkr2Oc2oeFzyfusxBovo48+2069gLzx731b1qbN/4xWWqbaqb1LLbBkgDIE9/ylRcX5Zm77b26
# DATA 1eIdVd2Ce5ikfyMr9KnKUwoA1ToWGTxl7yV0JqRfYLYsKSnuvlJmeZkgNApCnDeNeW1HbuZkasuNiK1DVZe84uIUrB4ly8c9xEXv
# DATA Z3OD7UqNEC5c6Bb57Dbtzj4UnMSCwZy0qFO7q3bL9CTGqR+xpf/2iTW5VFG67Q2zb/qgwGUqsDDopwJV6naFuBKtB5biyDfWcNV4
# DATA f3FUTlm1Ko9YT1UPUqW35tkEPHy2b+sfD/jNkKpPq9SXun5v1FqP3E99fea+st9Hu4++//LF2Yvd409qjcLyKrTvBfq2Pt+/wLN1
# DATA flRFQ6tm233Wa6LNLosoUKlcBy+XVqGscSgpiydva5yptu0frAne2zau4BY7jeVbOfKiCbVGE5hRHFOkb+M/iDHxxsbNgpuoZned
# DATA SWJ6zM4hwEMGG1LlUKODvfUEzG3GQUd/SDATk++27PCmoeT+tagNp6b8RUgb5Rpn3PQOa/vx8Kru1teUoRYIAEUMWwgxhGvLDCcG
# DATA vKf3EQ5UKqDqkx/vPT57/PIQ5ZLPdlGOEuWxCyJChR3FtxKFDzNMjHriqJRY+OOPQFH2TGmDMrCEWFF5TpA4HqlRyVB47orLdqts
# DATA xVp61frN3kKayjATokIRS/Xau//vy79497Mv/+zLv3r3i/jdP7379bt/fffLd7+UP3/15V/iw99++dMv/wzP/Cf54V/f/QIff/Hu
# DATA V/j3z+nfL/9KArAIvYxFKvBSmXqN6mFHDOR4fnXmlLWiQTNw9pTiKsiuk8c2yoO0Q6HTLDfnDnND8Tc0FgX0kQOYSzowERBjl2t5
# DATA 6sYihP7qGnBJsA6Hkn1VKsfCUfzdk5T29oMPRM/1jGvbVdaxm4L2zLDk03BC2umtNgmZOsvGJZ1c6g4bdSZUIzwNBz2QSI6jGHxR
# DATA uz3zNMceiuXNbYQyXCr5XKXwZclfvOPieiqseUWV2xj37OsskGbj+xmk77LANrxQj2zMVgE7kzHmjknVRU2ZrHg7XFDQnSbRr2T9
# DATA XGzBVcPRgrsSuBX8CyOYsBNXmXWiMka4o24ERx0bpKpAnNv2affHjpX956iO//Tp3mNdHLvVZ9QB6zZjb9Ns2a7m7luBXWFwEt5l
# DATA +O2vjiXv4f8pR4RhVG89qjIQZHlLZB0bpZWm66/iBKKxmP243X4r3vuCsisRrkzVjZDsP3qg1RCdMCJxNdwcZziSpi7Cc7860KoA
# DATA QBPodq3/SU6nBAF6zMlmiMMwIAu/vYcx3zn4PNF3GIQ/MBb60Q+Kgyae4FRIoy41kBG8UeTnABq3m6HF3/h4n1p/HBx+jstxhiYV
# DATA boVV83FvcQuyOx0abvPHZKeRS2hnNEYXjbAA7+p7DlbP1k1pd/cL4GjcLzijCGBhc71rEwdApr7ffEodDAQq9jamk974WGlAQF1I
# DATA 4WHXj0wB6bNbGM9Jam35itZOkG2GnDPKAHN/nrWWT9+2m52VjZtaU+PdptZoYwQkb4L7MA00A/kjHCEwhvrAuJPkePuduMIMLD+z
# DATA a6c6QEGjHn5rtuIgpolkFR+m3xXxRdZXZbS6w2snUh01ZbGgkT475jaJE3WnEF8q8zV9LiSPa8kHL+xTCN2iB09CU/GpuH2mShKI
# DATA VwtmLhvMBKmrqWxXHIJyta9fUF8HHmfBDChNY3RRCvKgCQOjc1Nw3QHZhN6y5HJXxMipSg7icyiOHQ7MZ+obhmQQvdFsGylHCNTE
# DATA PsDhAWwYCKMiFpsK5P07ogUaFWq6rsQTm9TTaZR1754setOcXviifLr9TSoO6KwCpFWpQYCCvKmez0Q/K3JR8R09jG0DUTJ2yInw
# DATA s/yXGg1MNo0UuYiqfRpFFCrrYLp4/5IIbxRLaeS8xzrdibGrUepgQrbIs9lEot0Jd+sFm3+jeZvRxXjbHmeDhPuuQWcfURsBW8yQ
# DATA vpma0qiUSujSHsQgwu1QWiWHitnYOJsjxWp0ZjZoxstllycsf16pOXIh3HwH428TEotwiU08BRy062h4Dujp9Zml+B5WGKjcw++8
# DATA /VtSuTXcMC5r0/aRMcB0Zp6ryM/wqbDhLO6Vb+5UOQgKYKk+M9a/+dCcw9AY5TzjvZYBUq3dmT1UUMY5G63GowKaJrjslJuyka/A
# DATA kOmiC0fV4Eb6sNqm2EGPg/pgKIiNIQj0x9DyZhbr3XCI3/pM8ScDi8C54bMGi4vbJYtfbLQx9ZFWmimrF26NhvOxYJ8TCIJ7civL
# DATA bYog4GPZm7MqoUm5bqN0KuaFO0UljegO7S5Ms4tGjNLA8ysrWUFFy+2H3nw4SuXT1VyiUrnis32AI3UJM3SmYHblIvedPbViXD+D
# DATA cCf4/t7r+kBnDe25LlI2jP11q6h8rex6lXHKiKKVIur26ROjRZxWahAnt2kPp1E5ekqTV3c8OUhy8KuyTDTOZ+Fi9savZSXkXAXl
# DATA 0ufNLLc+7oPkpLZP9cHFRufe1i+rE1gqrfjcwPDwjDsvooWUsehXRIKBTpypczi2C69rdM9z8taA0+nHxxl1NdYQHw1W9+nFAj+5
# DATA 5yMXP7LMV7EYQp/fdDF3ee3vvxox+NgFfXPHX999D+PxwaPv4yQ+PXiKrqL3ORAjjDsdmxK/jwwqV8/r6Ri6e1Y9fMRKa2HumuGY
# DATA TT87KeCuRuGo5AIqephRovAY34/zW3uOjOXnK1jRptyjAnVRKjjMHf6OIWecz64rUA9r1r0xl3JBxuaduttXo8qpUc3O7MBNDy7V
# DATA x26X8E1ZQ/VZFwQX49ewb1eGiy7gvOyEg0S0fccmFq8/fE7W1IxL3Dd4THPjDY8OePrtLkEOu3ld5MCB9FVkjJVSwfuLZeLH5voD
# DATA 27fVW4tvFV+qjt2+fIvcFExSfYy+EId646SkNKkkS9YIRLrqS32HJCZjekOWXg6lUtKaKgL8jZR6e6C/fWqB+PqbEK8CtoY0rKQl
# DATA ByEE4a3b/i0IvubyeHaM+8idZZnTSJHvKem9t8z59cmbVRlmpQedb96Jp0WnUrUXxBIik5MU3ctr5D+s3hIdCT5IAO+M+cfZGYsZ
# DATA Z2fEx8/ONI2bqzZMOalFKji0dqfnc3LlvOBfEGhiWdjO2RloCeooeG+S0/Ms0VfqACQtjwrtQrDZecHkWrufpJ5FbcG7fg4JGiUS
# DATA kHdO7pMecnr7sBKpsOziqxKuqbdT44JPZ1Ss0Jh3p1w4Wgfif2goE+QYUHgmKKgdagIhdPgCjpajJPglOUV53zriosW80JYqcP7k
# DATA e4zjB4j8v+9+9u6/vfv1l/8rwj/+keJCfkYRI+/+GfEhfyuBH1o2s5weo8yw7gRKdHc/0j++n13zXyXL+tE1Nny59wUloL77/xFv
# DATA 8muEp/zNu7/TNfwck/8K//4iRnTKz979I6/k5zHFo8Tv/gHf/JwCVL78zxyi8utW/O6/Ilzl1/rtX2PteOxf8RWPhI+IX6F9/T1H
# DATA ufyKdvYwfvdLhLZg4nf//OVfv/uHL3+Ksf6FI2TMlF/+lU5IoTP/C4/1S/z10y//9y//4ss///JvUAjof8SeYRfZ6IpZPoyZwHWW
# DATA EL/m/o/rqyvF/l+dje7K7+v/fB3/UYGyJbZkazje0na81GuvZVl/dXUdjXi22t1sY62/ttJZba/3Vtc6/W6vv76ZrmabaNyZ9XrZ
# DATA 6nraXtlY6WdrW2uryeZG0l+i+MclNhovmUY9S9pPccl17lniaor4YnV1c2PTxEwuuXV0N7Y6G4MU2JD00qTdTwfrq2kva29tJOto
# DATA ooO3tvpra6tba+mgvdHd6K1mG+2ss571ktX1QZKuLZnuNzyubXVatYSNrdWKBaxnWSdZTZKs30s3exu9zSTd3MjS3vrKyla/s77W
# DATA 66RpN+l01tGZh0pZJelKdzXpDvptAtFmGi7A77VXtQb0J1qrWES20dvodhO0MepsbvS2ssFasr7e30pWstVuHxtOUUFrtTfoDdKk
# DATA v7m12U6Trf7m6tZW0u2tdjtbvcIiKgp+VS2ms7HR7VSBJN1ca3ey9ZXeAIeyutHtrafr2frqWne1O6AmS2k7GbTRhyhb3eoAECsD
# DATA wCpLO53V1Y1s0O+HqxHyc9bjFpuLVtJZq8SOrVVgBho9dbN0fQUtk3ob7S46OQFr0XIp6fRXNlcHG2i+1FtfT9LVtQyQ6a6sd9Mt
# DATA 9H7a6qer4Uq4z92ZMuEFK+lurVWBpL3WWcXu0bxqM9na7Cer/U6ynnXXO+sbOJK1Qba11V0HfFZ6K1hqv5v12ml/PcPNwnEBryoW
# DATA ki9YwdZ6JYqkffSv6qGB1QDNo/qrm8lav725DlzY2Oyhm+56r9PJeoP+2vpK2m4nm+1NoGq/vbHR621sbOFyhyuAqIwlcLpo9Spw
# DATA 49a6FctIVtv9jbWk28U60Gart5Gt9NKVzXQD/eoGq0kPv61utbdWOv2NzgYAs7aSpmm23tnINgDajdIypj/uwYe5ACu6ne5KxRpW
# DATA 0rXBaq/XS9bX1vvtNlpobQ3QTXhl0O+0B93uYHOtn20kaAS2tTUYDHpbydbK1sZmd3MVJ4buYyvhGrj7HvJSszfQoxdBo73ersLP
# DATA wUYPbbm2BlvdwUanvZVlmzh83IkE/Y6BCf3V7mYCogViu7W5uZllg9U1dBHb6HUH6eYAd7hiJehTseiW4KpvViFnhiNeG6xvoctZ
# DATA ugGgo+tYtjHobqyt9XF9Or2N9a1BJ0FDsl5njUhrNthst/ubWZcOM026C1ZxhqqOyWhyvmA1wLStSkztrPcGW4O1taydpFkPcN/Y
# DATA 3OyBbqar/TZ6pHW3ss7aGmhIL20DVbeyzfWNbns9Wev1Ov0k67TD5bDAf6ZBmTB4Lbq33bWqA0q30g4IQ7+D/8P97OJqdrO1Lmpb
# DATA r6NT3FrWQae97mCrs4bObv00XelsZlvddmdzFe3Wsq20sBajGi9AVxJq2hWL2AB+9EAj0H9u0EnX1vB/g8FaN1tpt3u4TG1q/dbu
# DATA g3q0N/sr/ZX11X5vtbfV3YDY1MFtLuCrlC89Y4a+CBidKjTBdehi8tWtfn9tNetvrYO2d9rE43E12t1uv7fWx1JX1tcGbaxtc7C6
# DATA mYGwr/Y3qBVdkZj6etcibtfF8VZS9RXishkmRtO81X6ystpf3+qmCWjlxnqaba3h4q6DwXfXu8nWKrjdOkhfRpRkM+t31hYv5Mw1
# DATA slwAGlCFKpzdaneSdpZsbnaSXreLpn4gtzgmdNzrbK31+h1ABDja2wSBAVlL+oP2Orr3JdRzcJPQ+JYlpRPSsRcR+7XVKgrX6W61
# DATA 1wCOrNcHAq+n4MMrHdBXcJv+Sqe3DrBtrbfXsTqwaohwgz6tOut2NlbauEi3HJWrYLgIi1fba1VyEsgHbgcQGMJi0k2ANRvE3DZS
# DATA ELatjTbIbDfdQFvDDVylTpJ2N9e2eps4zv4A8OolvVuWdHULNyShY62SIeP/reIyrW0kXVztzSSDzNTbRH/G9TUg8+ogXelhVStr
# DATA 7RTSa6/dRyPGrSxJ2lvA7/56uJzZaCE37m6uV9GVztYGkAIMF8y111lZA9r0+/3VLB2AL220+4NNiJBAkEE3XcmS3tZWiidXwZJ7
# DATA 6+jpWMCX+eDN2fk8Qfb9AlILdKiS08BwO6u4smt9XKKkM1jbhMyTJOudPoh+ezBYH/Q30y2saqXbgUSHLpP9tf7mWgf3aq1dFErE
# DATA SrSMs1gsFKxBBK86jC0cMQ4Dc/WTAZhOAho3WAHz30pAPFbXE0BlBbSu294EbQUGZ5DVNtLOACiSZptLtvUBL2ZJWjsRMvLH19J5
# DATA l7GwtdJaWcULN9E3fv/f++j/TgD/HfT/Xod0VtT/O7/X/3/X9X8/oloRyTg2SRdTDXjT8r9UOmh4eTlngQNu0sGAa6QJPsHoTH0E
# DATA b6v7K+05zScExY0n5sM5MgzN39ToBvV+zcfh5DcvDnyBkOGRrQ+cTMlOYT9ml1f+ZykZTPEJh7todbJDZcnKBrNa9OTgALHAFJyB
# DATA 0gPfig/3nj3fffTy6Pjsk72nL/YOj84+7aAkQbSHZnT0DDIknj8+W/TU7vNHnxwcckdzNtVShti0t1T/8LLxJ/Lk2Ucvnz9+und2
# DATA 9MkuqOxOze8CUvv2UiN6sv9074jCUWrFC16TOE8VVemTb5YoGs2rvgukBL95cc1pbPSOVWS5e+TI/FVgJfZJT/c2Jnxf8womKoi5
# DATA pRVeeTMvFgFLv1ppjMFSYSih7wPtmDfkMWjpaVlSSuyGVIELPnuqFH2vdjL601qsYFt+tvuDs8Pdz6i0/HpYRIN/ogPHbyuFnwqZ
# DATA Zcg6w1ymriFV5kalW6yjHlTEUM8Q/25anPSkuUmTEdyWqdNuJd6g+q5e25am+PIDFFFtmuXq+8q8z1C2WUuqbEcLi9LVuNaU+Z/6
# DATA h9vLXvYDfT5B3oP/VeODxoc14yO9NcdB+xco8dJV2eJMFK9/Rh0SMtPOQwM1ye0z49aRcB6ZJBqOvUDPBE4Rm6HNHHpUIVicXCvk
# DATA 4dXSi1SPaJgDHFTPUSrH1DtSp6gR3VZ9wORuutWY0p2tmh06OEdZA/WkGUrq2NR/hbr+Eqx7k8mo7gbFt95ObKlsoApfOgWncIQd
# DATA H8HkZ3OKckP7FNJUFxrZQBWYzm2H8dh25tPjGMBxBU+rHVNpLRUdGQduNv7Y1OdjzSfXrerkxbKH8iyai6USvQOyfGeM8b7rzlS1
# DATA QnNQzA6HY/3xZHuZsnpo/FNZEv1eVUKZllWnH/2oImIZj3ePd+OaVlD0Lwb9+Gj30Sd7sc8H+IKYz6srN3wXaNxG4z6Z9S8RO3Ml
# DATA fUOCXcbaqsidB+1LWJatlCNIwJGFt571M23I6GQMnQtlXiBAhPRIjnNKzcOv6kKG4IrkPxQ/zYoDHNW3Cyv0ULmBxBbFkt4S+kej
# DATA J48li1wcypI7G9ByywRgKBimmk0v8XrbNVDn9S79jema/q1ydZITUz3lMvlieDm/3DFE3lHIOwtuFlPLy/D/RKDN2Q5UMYxiUuao
# DATA fM41HVyOv5d0TtgoE6DZC8gekA9Zgjk9liWXbi5ugbejX3MWQl13gjE7Ae4wcwBV0N/vsV6udYbyZyjOPLUVI/UYirzOtluQOhn1
# DATA aeI1WaDp6QvMDifk+uZ9YKUDlebXHXt5bjSyTXfOlE3SnXhbEyWWe2grs2lSFX/nhqvZWh033K4Ur56Yt07vvFfo0De/uuJoVHOj
# DATA zLprjX97DiurMzs5/eq8tnpVgXRrZguA9V5TCtPihuNhtRcZWKAelOzxSk/xr6bylN43OlsWuG1WoZREMamd+olw7PZlFvmKaFG1
# DATA RhSGyhkRQLJySmFj1UCk03MZosunOGN8dXX9E0j4jZ+o0PkTkTh/CJGzoamj92CHAXRpUVwzp8RrPShKsQoLRAIZiy16OewNYNuS
# DATA 3IC78YJGcNVj3nfdJmY2XDcFJ9VlYFkLxWTnmnc4M+tqo8R38BDhgSHY77kOKpTnbgNaqIXTBzKgIICp20EYplrCPeiY4NYiKkpX
# DATA weNFUileA8pA1ppalkzLJgZ88C2d/rawMM6et9WZJFvHFjnj3HJN4HlbrfZoszENeyxX6fFzgAIKb6/xjdE0tF9dXYVE3oRfuUjJ
# DATA dzCKrfgrWgtzCqpTFIoZTJ/liaKAwI9X0avb6UBocCE4BQQhTidSRI3uQS1gMUpqvrljGY6FxO35zGVpTxqLLyA9wchlEmSbX/rs
# DATA mJ+WlJVGqd689r+klYf47gG39Ex1pajFKG9aM15Sv1LAzmt0ugD5bbu9EtqAfLl8Dt36LUjmikfblyqCb0sD0CXyXsElMLaopkgs
# DATA jaZ/Qb1HefZGsTiGlkJ0a1hQ/8yldOtJ0h394APduVnDNs1xUz5+m4cYLj1Iv9OQaQmv58Oue7hizrpRfN5UgVunparUf9nLEEYQ
# DATA Sv2eUF3QGzVnvKA7Fivw3aJENiG/QkfwNTpVhmnSlA18NelzSerWycb2aYVCGCiBfA0Wq3yBcGSmUeFCPxLxX19UXHUx0zGwq+A+
# DATA MMJKJr5Yals9hM5kClaesmnR1YvXZf2ADLitj/E/lL7M9x79lnaGk9ZHdM77B3UZu1GpOQClCoqDMX0VFQeV3O/B8/bCbeYltmdE
# DATA QM1Z5l2oaVgUnYpN0PSSXbBTm26LGqQR2G4tlwRhNgWZioPAYv2yXiKD+gPLiqt3UbVj7AHs6rp4iHnBECGDMouU4StNDvIb1Eat
# DATA 9GtfbGnpXmtldL8Y1ivQoxojD2punpatPPLDHxa/vp8FgtqMl1BU4VgrZroQc/FmOPVAjjQQstXzzuSRhmCW6dDx5syqdTsqVV1N
# DATA ruqGzjUWUXf7WkDmTaum8u9WpBqnCJiv4CmIHrjI/Gp4d7EU2KWv5pw34BCzcQcOyzsGdd8swNxKHqAZjnexgqJVazyYSKIRL+Y4
# DATA me7jm3pZnqMHGd+a8iet0PxJHot4J5AWmqhdAMci/qlKy6Hofj5yer/pAyjkLh7dtpROvqszISOtDAHvqNjAcKMLzCI3VVTgVe20
# DATA bUVtZRrCKGzVNjrUu/SzO013PMr7ajX8UlzQx3SZ3xFPlFgOuSAKPdzSrRvTlzWxFd9UFufYFHXkFVCewMiWfbHN/0tUu90+NcOI
# DATA /sI/UAoUeoVmZB33OVmTXgjrSXrcHAOZVZATzchpUr9cvFyqp/Dz/l1aZK22hmqj2rkuC7ZghbVQPrB/tciAIAU2RH5pWHLCvjvV
# DATA f4K3axUSnEGTggJjzSkk79qRPoWbcP/guZlYKnu0xCZ6H1OfjqqFxMSbYb6rUCssXywodZ42914qXAgJ6R10HyXuPqTQNxP7vxoU
# DATA oc7aXGnD5DMFVUAXHHCAOIyGrqxKcOpfN6TY4KSA0fO7L5r4+q41RVI8jbNGbptBi2bJ7YWqbljz2BYaVni8rZUGsERcdb3tgLbf
# DATA 3MqAAtNX4+bGu3h1r9sDbbLJ75CL0fR1IvKDmrMrtqm7oXlaDrlkAjDnf08Tv2cusCNba7+nk0jWtqcAeb/dTjoawWu8TtMRkp82
# DATA V0TsBco7zoQsChczNhtHq9S2sIA+GfT2lE0zuAXTPdRf7sgmZY6mdbcqr8cb+5l/+EW7LZ4u98yCOkD3ZIEuU800TrLjigp8S+sv
# DATA lZSgH6+taXafUXDdMACcd+7RXYVxShng7uEql87C+ov3BgPCLTLT7CYqdF0t2xxsIvWt5gZTfjK0NJgcQJv35ycDVuQASgmuFxCx
# DATA kC4rhbbShCJCUm/RrVgrxcUcOIIKXcm1trrhepiF0TRIiW7Yw1hjGLgFA9YLWRdHNeAimjMXw+RQpFVRvqh41nXfJnh7/TiV9xaj
# DATA QkaxRglTGC4HZoKQCDPpb3LLD4Zf7NRaquAtkxdkON3xLlBjMWb9hsYcW3PcrVP5UUCEDN2+z3vWiNPths/bR121f3Plbi2dMMlt
# DATA 7r0Zobpoh+KmoibpPRn9UdmpmX9pcWSaMRq95U+tvb0foLxYM9ZPYOF7z14cf35zS4mV0i/finfH3GvJc35T+6areQ9d1S/4GuTE
# DATA 690dMP1FL4Z5xXCoDIUsaLKnSPmQGa5MhjxwbekXG+eSCeyg4g8aple1+9+EGN1OkIApJt29gjZJPRSGfVWD6H9bUlVZH4M2b/Fw
# DATA cYGE4LEimNwv2r3C9VH5pk9JvO8NcO2bhM9BZRl3/e8Nc7WhGOseUINIqEbaVVSCkeDI1vQS5jfvMvm2hlD0WGjJUCThCx+8Hlhw
# DATA /TAlfsG666FaNn4rhQdgClFc80sHkHbA9dTIR1BrWrnrjoIBxRoGtz7MULr30+r8vffjhFPvtx45kPLjd5Q2MNUMLCC5WgQD0KEl
# DATA a1u27oCK0aPqVwXm3ruBMl8axC94ICULjNTLj2qYkKeg2aoHIq/KB08iliWJWNy4uxCG4Ob/JCkGxdDbrz/+H+m95fx/pFT/Pv7/
# DATA 6/gPEfqHGVWoQqjBFTesyVKvMrLEcGst64SMAhQQiiYd8z4JGzBg+r1pbwn353D99wjSn/dUnrHfXNs/yeYaRYd7Lw6O9lGJfJ8j
# DATA 3SUfSUvAkL3h/KIPd8bkwWgym0Glf+Aa2NoyMaWvim2bFo9RriwTjFfxc3Hs0QQSWNWqij9UdHGRwaTMze17NZVwyt8Up+HvMfJN
# DATA JB0XGagePC9mM5SsefAAEcsX8x5Zxe10h4VN3ASbdcu81xCyjpto/9nux1R/sJAHoXak7RMYx2Eil+CfRvQY7dOfooQknmYfrnG0
# DATA oJDZkKsp2a4JLvqv9oe1oK1cyRvsml1rvPQf1tj5awqhF5+a6mPb9jGzDNwwFIGmktx1uVIUTg4rdl+KOBU6vdgSPl5fI36Nlivv
# DATA e+4EG6ZNXiD6UQpG7qfSqbHodzBw9bwPbggWQ70RpXeBrPOOTjhBx9W6t5BDHMJxcp67CqLfKf3+mLVp90hU7qPovXHP9gyT6Tk7
# DATA vlxbiZYMoo0svdrDb8h6eoItaLG2QdhvUIo9+rjENep8EnRiD7FUkJVs7dq8IRgiEO7lOsoOXM9HvYre4I1T/0Cx8GKx5fNzLvqm
# DATA Mw3FKF1cvLdLTuSSy+D6LN4U7CnMI0h1ILWUtSaaiVsGe7uKEQ02EWxnDTRXkxi+H8LRkLcKo+6+nkAfTPJXNPJjLj5IlhsZgHLP
# DATA +D0MFP+IIpTl+5QGzkaDcLDqE6zcmwTQh/DQXyugd1pRXMtUsPQuDoXWUyYMQhpbxObI3Ewtn5Ff4Rfrsr4/g1nbCzqAVp59VdfP
# DATA hes5cR9OQ2+avGRSeBjs9Q9ICG4ymz4TUbgQ20dSr3R9WG3TOi3BDbqS22+XmUvDgYvtkp+g7jXBMUMhSLJdNOQeS2lLYzJgoqfS
# DATA KSSNJOUgGgj3kN5T10uGDR87ntTQQopb/UQLWlKRPtreaVNCwNSoi95GM2oArduVL8lTYv6UpexcQtxfbTfdwhtBFIqZMZ+leJrj
# DATA cLr3D8RRrMeR4IzxGxmoMhR3N3seDS+HszA204swL86NJXknKEcSPqOn3iO6D91IYkdN5z3ptyVNRgPXrD4mnlm3nethhn5X8uMJ
# DATA v7kt74vPV+eiWoRnwrWMSj/k8vWKejVTZzGRwoq2kHkQImWOWnhRqfnc+XQy5/4JZmeYwm/5Z160vbN1bqiOFPdYbCDz9m2Lce+G
# DATA Aos/4MHD5QQnYkcPGx7WvdKLUuNTy+q+yrIrXRw1PwAxNfeGv/NkmeIlIsiutEuwCEBskNOb0tOtNaAxD1MV2O7svRD4DW+L5Lbj
# DATA CQG8Mz7hhfYj8KqqmyGIkgzFRuh3iy2enIR+mrLjfji0XcviJr5hH2k/DJ2YdJVoRIl6Ik9dqpRfa3gN1C0lpwXQuW7fufK0sGyL
# DATA imYCh5N29JAyc7hdVbphBQ8qjT6qvm2m0ilKXMKQU0D2gOB5U3IyH+nst5E4G6emyiTtvYeMQNY0A0ukPhDIvRUX203vScGSbEz9
# DATA 5sAIbwGpXOaF8DQyxo7GFA0CebgZyITj9xbsjd24eKu/t2Mv/XZVSc5DyzMVRCA8dHnS7cXMUSyxO9CbifTDoB5ae3t47tWt7shQ
# DATA Daig4nc2Qf9WbNnbAO8TyJbJIyG6TIrwE9JpH4KmxFyEt2nI4RWQkEMHtXZ9KOuVTnd6yXV47dE0CjKbHCmiljr3c1J6csSR/bPK
# DATA banHI2KKOxPdNdJeR9I+j4zwcMKoYDucLTocGW9Qe0SHiiW/1bXf+NYZqyorMjy01YO5a7ohsAVMqTW+imn9vYvw+irR+xT0Fd5D
# DATA fk1pxbRjNNcFzxOp9crzigDsvW50yDts2YZTh2Vx1SRserXxB+bZ//MZh22Rht/iHHfUf1nZ6KyG9l+U4dro/N7++zXZfz9Vr6qN
# DATA B1TKoY28xOiquj8JLNDQhcDdZu8t1G251fzbjF9AD3sBlfuLBdZgz/ar9Vr8+hOS6Mxiq+ZyidVhp1iGwguMlr5rLOnensjMgUkX
# DATA 8/Ertr3BDF4fJZeoRrsdpCh42l6DamQUPbSyIiMI8nhhypH8XlEhw7i8xVUFAwXoUQ7dxwg/2ryZ9+O8ZF44uyfl8wMPTGEWaQZS
# DATA FvRhiXpV+Z6lj8tipFg8hBfNqq01JchQKgJwBkHws2Ke/I493iZOvvsvqM3Ntb1NIe+f459/RSXuP3/3T4qZyyjk/d+ohT3Kg6MQ
# DATA uK3koevPvUS/Qgtqbf7p59S53zQ/9R5l5m/u3AHXGtcdcOlxKkD+6zt2wIHTLJ2+Rfodh3WfbsMER0iaEIIKasie5G/XSCjRo+AW
# DATA nNJJCKU2cMAQDlyrPo8Jakz02ANcOTzoakiGN8KZE4FH2KecZpGv2RihsAtsmOKw5bXZbHBuKDMc+1HQk6n/JHV0GM68B/WLO3MB
# DATA 3/0/Bq5Sz52h/mtUhSeUokru+IvKv3/5F1wTHqXef41C9FR+HnXw3/2LpAxWFNBXZPGWyGkIpAmAuJmesoJAyWW63iXESaaX+OPm
# DATA zjX/Fyo8/2tCchTm/2dey6+lLD6VpQemeIXpqd79u3/CVlDd/su/WrheRhmssOk8C7z2k8K6T6sjwrTd2cBzLL21s9wsv8UlvlmG
# DATA PjL/YvktDXjTAuVunf+4VgjHujImjMEtTixv5O23skpb9+/UTCbT1EpajHMbcOM8PgKTmeT9KMpEkN97nyhLnxrhIHAMv0TjgL+p
# DATA uMU/qzWq8q4W9Fy/Jzj+UL1hNWnNXsyId9uzDTfFgPG+WxNC+7N3f4cPv/jyz2P6h/4AmmF3t9Ks+6e9hCt2VQCoW1p1BQDjC1w4
# DATA CP9pPGHvvWtcqb+J+a79ijcq3SHka+z9p+/+Bf/vZ/c4aybF3NyF6TevTUIyDa9xGiWFevJ9qPCWvhWafrLk/Be4AA+UfeYPUngc
# DATA iKI/4CvxoHQZ+HWBTG86eQOV6My8cjafjpScyhK+Y2+J95ZIJ/KcgT4RGIbzooTs+xFi5oh/p4T4z979Pf7+P9/9KgaEf8HtR/6O
# DATA u4AQJv7Lu1/GHw9nn8x7xQTuxXZKbw+S48oVuRp+BQd+5ER+5goOppjaBx+sfqX7oshAG/izW5BERUAjkJh0FZxpf1YW+4KGPkTy
# DATA GttFie8WmTHy+lvZoNZb+FHFLv8rM8S/00OSniraAyXGQckdwZ2JeVTQw1hGDVMpzHJPfNHrtOhEFda0s4AzndBnbYGrF4wavtVL
# DATA 8tCJkYVOee9GciLhRBGXWcNpcB6IkOYfg6wYXYiVSrgDKwse9jcjiBTyYfy142FhvTW6dNsG8yqvJE3BKLkdIqgpbMEeLe0OVZd/
# DATA lAIqYozYNS69FfGjEZ9u96Db1EXvnWAHUoVBgBf8cKr9Qe1rk1zJBUsDtVtx6/8oizCgr/6dCWiFyGZ4nKQ4wkdp+fNTrzYZ7+qO
# DATA cIBA6tQ9BXLnvUYhu1tpmLJUWrHr/4tX/efYyN+Q+AD5rix64qufg6z8lPnQLwsgIfEVb6FZkruK9GWgGjG9sWUXh4PrM82T1UJj
# DATA Ps4MK1Rrb1f3qWKChKhlPFRF9zzB++c4SSHtIPK1RYnLskAk2UN+/DdOs2fvBcdcoNLOpeS6286s3nObi3jBYixGi6qqzWPfdFb/
# DATA meWKf4mp0xaRTHzx63f/6MkNRKPywM95z4R+Fc0Dm0rdy4wvs0oKNEcEe9JDLPp8psHotVaLw6P4Vyp0mS/I5Tc8tG5LCHBagFcn
# DATA wBQVuL8ABoWGhUhgB+Cl4ue/Mvr/dVwJ2F/UKvdldpDfa2ribT8nJkb9x3CV/jfqgCbX6b0m5xnJZl3IcSf/nARRVJUmqFmbRKFP
# DATA q4oz5u3JtIzlpZdN2YbKOITFkAfRCAa6Q7g1zwbu5LoutHzvzNNlO1BORRiL4WJ46ERJjqhnp6fvcfmYwFg5hajh3xFzePe3dNE8
# DATA Cmpp7q9Io+FraUSYhQqNMDimjovqTHgbc+20S2fqD1R5rgvG+erHq/rMX2LXfysM9sv/hL9/ecdJu5JO3pL9KhomqNLTCgrmV5Mi
# DATA 5ps5Pa5idLW7z/j/pmMlnQzH+pdimZFL+xW4De/Nl6E8u6dLURbmGLJP9SnX9V/y9/o8FJUVRpDYhn3nBCULds4hdDKXMtmHLhgi
# DATA DZ6yMr2ah0XUHY0mb8QGWARc04DSavunNiZVQ1c7pzeBL9+s3d1I+xUjHEcrqKKgM98jnIm7Mv4t37Z/oNu16OoZQY0iIXaCmaPS
# DATA ubwtitASTrEbCJ+QEia5/e0gVwmdL4351tyhm+pjzRM4XOti3A9PFO6OR7QiPhvc8zk81UTfU9VTNEp+bHwbs4uELBaa3SaBi466
# DATA kvMk5Am2+JT2enX1iMqyAF9/E6SwuNSL2YZWKfrJLbVenFRR+vn3UoUNnyKwI5DAK410q9RhqnTxB47zcAKnEPDN39DI4PqR+rfu
# DATA 77kXKlkkceXuYaBaJLC8T4GohaxoYXwIuYm8EydfQSjFlMdxt8WJG7eUeSo2jg9ndHW/ayo1xZorLah5sr3CRgJYyxCXIo0QRPVZ
# DATA EAEjDPKeZacKkHhfxrlzF+MMZZVScSwdNKoWMAlpjRhnWYN+8d6i2u9ETCsKLKK/F7egzMD5LW2OvIQ137qJxXLI+1zFOwSU9xBO
# DATA vt4O3hJ7E2TRGssj3xQ2YIpV8b+z9+7dbWVXfmD/zU8ByZm+uDIAPvSoMijIYUksF9sSpZCUXWWKjQEJUIKLBNAAKImmuZa7e3rN
# DATA ZMWTZB5/zGNlMlkz/85a1R477dht91rzCaq+Qj7J7Nc5Z5/HvbikVOVOYqdTIu4997zP3vvsx28zYpvnh5cRn32f4bWg5yz3GbIG
# DATA 0Wr1OR179ofIRe6r28pKGj+4asMiVWfVwsY39Lpp0E3AL3/P2ubEJlEaZ14k3/+Aq2DTdtIv2ah51ZIx/h+GDttnUT526RUeFdup
# DATA dhocJUyhHinV08nY2aFPIRKJWr+kujBHu/zW28E45PrtGWV5OHFGPZmYt5TbZzgz5vTGzCVQI9KHuLssRYp4b1g304DCmkUUZydJ
# DATA SMxzeIaoLQXVzwaF9ZibWjgz9gprJiaqOpXP3kDYNDSgIXuHFgCKCHulNulExT3ljYKoSPR9vsB7l5nR7vkMbjSbb+F+t3pNn0Mv
# DATA m9Efwv8Pw79XwvxvkEf6zh/9/74h/789CPWZ8aGECy3nwAJGhvE/M4lxQG0C+Fb3VbA30CmUnMGDnssSrggUQZ9xCByrnvrtaDw5
# DATA f/ekbsOX0Hn7C1ycqkeSm1Rv0xMUuRl5xn+GbsxomaX+yDMaUc2VIzVLA/86G9Hffgo5PMiclwWivKZzDKzCw0636C7p0kDWcmgw
# DATA AhsDpNoMlVO2qVEF2c6Q9NAfdmwnMoHp3G01O/2nQANMrAJwb1wdkCWPUHlVe2LJA8u8jg46ncgGqKd6L0djEKyPWOcBsjPBzoCn
# DATA KMTjvLEbhYgcbRSSZs+kJxxARjtGbN/wMVue6BVg1k14d3oxiQLgSFPIOb70XcYkwfHVD/xNx7l/tjjTkH1ZijIXzkYVrQJ6i/yl
# DATA eI/8BzTk+alOzMg4G8LC5D1xD/5vuCz8B9SwRQ2RCRDdVHy3tmRaH5NOyMAduZhlvz92mvCIEaJkN9JjrL1br0vtY84+im4VrM/+
# DATA Xeh2AdexL//Bd67APluoWLiBzbs9ArDQXsNyIGxePr3JXPK+Lm7OunMfbtRcbIPgHKsJYtcM+JggzXvz1m5368nTR5t1Rjqed/Gd
# DATA 85nFgn8KoMbAFouh6dGpTb4G0oI37zHdbQfwq8qO+d/olvoFzCNcSfne+Rvysfk96pD+Ae3LuCxwDf0tzGx0J//7r/6a7e94+/47
# DATA 9kMkg/1vv/qXmQ8E2ZW5lquqzLbnZJHho6zt9iPCgXIsSLvG8M8Z6VXlZ+2nOD2rq5Sg8TXctVCtK7MBD+iKyXAT5in8DpOApPvV
# DATA drpUmFBwwxsxLiTavlGuA/eOobYjEq7eGepUlKvsAJ6Qtrcu5dNQ2JJVAPfI8RjV6obozITERfIjNeQrEGU/7T7e/r6/n6zu1BbZ
# DATA 2fxeXMS+fbS1U/J29+nDoP5CjWt1AonbjqjSF7jpfqO3JNvI1aZMOxKW9I+pl37Ep+qDD9jAUXh4rjCwfwf7nZU7f0tDAg3Of8NE
# DATA DV1yywcEx4m8v/+9+O+aicCPgNKRvRkVSL9BD154xC5vddUAgKc1wlZ+XcP8HdbJA0KiTs67PrXjfzAuiy7yHjs1lxQq0i7IG0Jy
# DATA xBh1SOMZWxq4/D6fY7C2wPOn3Z1HT7cffwZnlX7B9tp8CCFh9sH204+fPn789IcCpqovoXI+oNgxnQ7XpmdlrHtnXh110kTaTgmJ
# DATA OGjUzBOmDgfeDo8JsrF42YqEJKmKmCil00xdleb+mr0EydXnt+JugLsCCbD4OiHp5eJKhvDcamlF09qLiN6lZhWnnLH53Fs3XDMB
# DATA jOBAbbFHfzgfS0lcRaj86ASkS69lieGxVwrxV1SaDxRou8O+BnGPogtivZraTWxY5HTArHoZ9KUZqdubSRftjW2AKQJtAsEKC4aG
# DATA wDMbS+sy6fvYitAw0jqbJ8qK5pxSyUVT+KDk9pNokDOEg67LGBCANuEz4kl0yVGwY5XXW2HCQa+gw6luqZEsRVXDq6hueKYr9xbT
# DATA nLlAdVpBovkfgUL+LUmA5Dpo2sbPjcAY75Jcy3fuxhGOkebZddLNtNhhMZoGpyaaQxtChCV4U52NDNZrP7MUaBBEILExxf6sIs+B
# DATA UEZU4ndsjagBY0Ibwm/ZgdqZTYirkOv+/0sOhuRLSKI3xZLEInODe9hAZ1j5K0OUZpa76Ml+hvqCXXlo3VIFc7n7Cq6F5hZn42mR
# DATA VPhcR3lqS2GY+zySgekdPYR7NuJeyL2bPyIrGjjMkymZn3DQkfGkx4uPf1OEClrYRbI/wrRzF0valW8gin1qrNT4ewKX5Tfjad/+
# DATA hpvE4pX71y6e4i+18sQ3dRHj+B2uKIgDf8Ue8MwgfkYc4e9rtJAgiEjcEorq4Av6O74wFV1ALciYU1nU69h3itUzy9SQ4eFewL9A
# DATA EYJIr/jn8bT38tSlUfHAhYqWQvCKDE4aFBCvFIMVQwGSkNj9dR1VspK8WwPUAKiFPLVVp6LSenPoPEamTbM/h3QqENIDK7JfezGH
# DATA pKXfxX3gQm2gRomewde3Oq1b/yTTZBTTZQ9QyV2XWhklCKWo1pOAruILBqzDJAG2PIeM1rpt7D7SkI7diqay4xMwpHaoyhJ7gtSP
# DATA /5hMyCYRMmVX+XbcgLzyoHbhc5saHi62qAJHlGgQfjBRN/13ZnI8WiBtswaA3KGdVY5NYB45cNCnHtiFOtoCE0yAK5GGXEXOcYMm
# DATA GhT/ruhQ8PmIccB0GB4auiTc8RDibzK6HKj3BgwOS+AtlH8XJGEPviXbAc5cRmlBnSYgvXp2lCpvPIRu7a8dhE9WDq49domwwAii
# DATA Cx4LBM1xTZft6TgLJUf+bjyVlVUpcKqItsfgNCscBJ3Yf078V0TW36BKAAgRC7a/qple1PjKl/ZC3AZN8lsvWRHvNxqW3sT0QnYx
# DATA aHjfnrMRh0+Tx2oAcAkWvpMdgXXzPHPaQ0sh6t+9f0Mlx4Ukx7lPIrg6phL170ZlxU6PGnPsKt2q5MZkOaGoKN2cQvoUwvwzHy75
# DATA mG4oB5+NHDEZpaiJDE8IiSUhW9q10fTK/EXhGVjzA5U2y0eGk92Bs8YBvLQm7aCHjs7hpJzmf15/MbtFORym5ITwYvbtvL7/5+tA
# DATA cevreQSAqnx6eDySkpP+AY5AC8BTx4/WCDmS/759wHQzZQeFCwXJdCvK7XqkYYUM1TIJGYmaKrwjhPpAzyBGLYlhL9mrhPM1MiP7
# DATA locLqg6Y9AU6Q6Qju8g4nporwUfyt6npwtQU53TyQwQRpeaYQwV1T/j7hNvUiKRUmVCugrjGBWmDqSofsYB6/m3rJ9SiTYMN5ADu
# DATA Fzy8DFQ0NI8GlRB/5PHe0TkyZ55OXHbqYvnp36FohDoSlHN+SWLwr1DiJVH3d6Qs+SU/+QXKxP9AHje/AKr0r+Dp35PoBFE7iKvD
# DATA FGRdX8WJauFVnAOOSC1q33z1L7JiSEWbNBZhoRo1pVyMbhssWFnzhmMgyMY7TitqjyQ8lnsSVm4zZKndz3mdoixVsYqfBDLLxql7
# DATA usp9aOuAMICtPjbKj0cZ7VuSFpSaoOajNGr4V/H5lwi5U9bbBuYFq737ALR3hQ1QOoFLvSLQe5Mftj80cUx2PYR6tPVcJ1ZtKT0r
# DATA VtshophpaPSawPPQy4OuQw2XU8alczwTT14qwWIEfijB6QR/W3YzioH2bJ37/JcHTrzv9hrZLFyH8F5LHxjdXSCsCVNhdDyaZOZg
# DATA DB4bSOBGfjeGPRLhh9PxiPQ6PKNw+51zTvlZQq4vCNaRecJrCnxuJ37fXENxScijUWkQDbGTK7kxbOoehdNvXmTKOYaWkiSPaFm5
# DATA L3jrwK643FIHfqBWtbuKOtoIMcPdFw0+tZvIPUKFzAl1t9NA+ZP48lu1PXBeB9vuvGZ2HZ6m3hlYaCGvBxhkXw8kfHY0eIOdWpdL
# DATA GefEYuvtBGGFIYdunDnm2BhZh6OiLpA+cDp8SSjCHf940YIoW5ANT+V1byi6FvoyJcaPjJc6sd9cPWDYX3OVK7oW8vXJ3gWhRdPV
# DATA 5H3Pc0FK0hl1o3U1XUAzbV63Sx9e0y1/8RYtltHlm32v/AGFVmC15pCiZYt6hQRdUDDtQ4v4y/TDYehmcpAYKhIY5o9h1zcplNrp
# DATA +eQxCYACeCmP4HAEIdGuEneCGhKkoc4UNnecNSRlnOmloTjosYjHUSadB0OaKRkIjrHW8dwbqGO5CrXwvebEJaKORc1YxWsyu5W5
# DATA gBIDmQlODYPpZHwiPo30DBagSd4cZ+Ik68HLag2iie1IYHfuS5p7o1wDkEOlMUQDD2RxwvoF5cd/T+7nu4ZMUoGDoE0inTH51WEM
# DATA PFZNbw+s4pMwHW2QSgkVNwCFRhVvHPIwxp4WTGkV8VMFimHa2Td+64fj8UldIx7K3zzo3TmvgiUckjbOzDZuFRJqiHi3a6Z5+qxN
# DATA zkggzwwm+Eedt5G2SJsAe2uT9j/g1+E+n0oX2nYwbsAzGfHsUska2EkkhiJA40+HOGuoK+8N2dYfh2JgIM0Q749OFsoATs6p/ImQ
# DATA hKa03QLLdRb3r15SASUvbc3f4mFgVwoaN7l7hyXyKHNyiZ9OYhyRzwFOp9UbDNDRKjY8GZ2wb4JqoFNV93QAvNI8QJ8QklH1b2Qq
# DATA 8ns4Iqhb/YhdLoFTTAdvwBYgaOO35NuT8Xhy2AOQclUf6q9BScez6Bltre7aiTvswFc3b1wqStCD1YO2LSvBQ4VMp84JgL1Cck01
# DATA FpAbneqGmf8DLmihFkhfxOwly7aF1zhSV0Mp1GD7kCLok8JXMoR/+BfOlcqti3c3ID+ARNcpRZv7xFqecKKRPhtRh4j9yfisD6oV
# DATA QifNXh4hIcgruob9kkG7SIePuFAW7O33ZAL+29re492CQcFSgz3BGmDEklnBWOoMT2ZrVp4S94WdEcy0AL6fPbLH4c2g3zuBL99t
# DATA Bn7GfkVoufhLvKXjNT4cv3Gasl3yzWXY511498REV9h+2vHXvfNkx+cdprx0PqhdQjpSA1887v+drPtfMFgUjfiTvb1nuwiFg380
# DATA afy/JMsbwZxoG80XAaKO2Rxo/P8lOVn93MYSFU9eAQQfjrXi8lZbXdSW/EJsVL8rW9tfxHaoL776m7DbZKcjUqnoGf6sW7JqNzb/
# DATA CPUAiR3yjLPo3blzW0SAt9PeebIRTatZFte/FzS1xYWltQ9dcwaQ2e3ETuFGZjOFWgdasrC0WTNqiz4xw9jdfPzx7t7mxuMu7bju
# DATA s6c7e0Zakyp1N/iMJVqsx5028+4e6Lwf3qtg3OasGdktGM4nsOg7UsRIad4ZLe1ofKTJRTVsu9qxCFpQ5kQKycc8Ot6mZPt3bzKk
# DATA lUD52+3ghttnlyEOBlVH1q3b1dyH/i0be8Hxa+PZVsM7WQgMJEhBX9Q+hSYj5zKHDSTOZb6XSGpr4IyU7Sm63eMgqpqIuP9u/lKV
# DATA Xjr3hL8TNCflnGAp4W81dRVKyPR1N+ABMkB/d+DQPly50gBc/+HDKn1MUnkbcw1BvVO2yCzwYxI3xpRPEslq3h0p4UaCtbIvTUhG
# DATA VDZ0iiMOhfSwvLnCq9LuVu8EDhpY5H3lLnluAG2ylfLBGJ/gZNStL4fnruFGz3KtIDk6p40K/mDWtz45lUtBFJlzKlEToCt9PqUU
# DATA GvsZjB0MNVfrS9SanmVcq0c8zLguWUn2aEHCJSVzP54AJtOX10vmpGyASgLgBfKnZT/+4sCbjPJOWTFrsZzxvzgktLShp9SnqVUD
# DATA T10UPf5b8r78Am3Tv6LiHEbODmPG3waRdH9Hn/JzEVy/kIe/sdByPCXBlQsekg0EX/IyZWYW3D2tY2fDv7NY4dwT21Mh6PEU/T8U
# DATA df5XemrYN5lw5JyzPvsHKRaAxB5yhzjPPn7AzoVy4poegPCCXPf8PSauB9d5uhaD4QZ9lTmeaaYTQcDtnDQxdOvnCAACMDeaRqJi
# DATA bX3DyWDq4An8F93/efu33V3d17qwRhnSTl5S+ku8TdmfrGBpg0oMfkxeIfQ4hMWINoDQYnkg0i3+kV8qbPOSC7IvWNTT17D0bUQn
# DATA DxIJxgm7oUhcLuoGrocLxEw2ojnfBNAdei0rydzEqSyoYnicGsONTlh3SlrDYt7EBEHVpCzCKj6WFcgCQ2XcslLZ+R24jAwnUW+g
# DATA iyW9KeqRAfvHTz+ijnWiqllg3MCOdfydwH4NEO58RBYZuTL4XOFGmrJLaqlYZqAVurCd99iyOW1ZMrGtdvE0MEpKK+2rouFYBSUU
# DATA FmqglYay4pZD5scyneFDLMZW0sCGvS+YVqLbTVoE7FTmkiFCKjcBhHGbJsnaWyxD56fJfjDlAPc8mkXXDa5XruGFlk230SyGVKPW
# DATA VYTgGEwMr+oGYsL2vhHKaI0S62m4VhbAhR2ou0xnO74+0Ux3ukoaHR5J2+3Ea4UhSCkEqvfQfUnehoQmDOgAAJ4g2X8gkQDnjWKr
# DATA hw9zRb5PCVdFzp6KDmp04TwzFgXrjOibx6mEZx7nb2wKYPRqZTfYzDbniQU6IZi0C3tk+XVvugwBxg7vfRkEhax6YNL/ZbUqVghg
# DATA oPafc9zJ33IwqEWlKXTXA90kSE//RqttWFj6Fd25tBz2C+NyDP/9lxoekubY2DEu2BezLY6YqHFi30vmsu5Mwmk/giDpGYZHmPlv
# DATA F04NsXfjhykXCwWjika3E4hR7XftdtmXTVC+oOX+KsFgmC3SBlBJfZcN1ZUN6Y052i8rB3q4ie10Wd6lxPYuGyPirqm9eaByLmO0
# DATA kJoor+J4Qu3Q/fNSsJuBdvn5P1AjIk06qCl5YHGaxIvXKi7NDpJ5tSGP4XfWuxcvzO7lPld4ELgFYw3EDnRJqQLuNl44ecXIr38T
# DATA +qJR5OPfkKr3dxigYa41vykNEZMjvc6eaL67rUQBFMy1l0rz7bk7BYvo976logfJKvbXGEbMs5jaecuD7dQ1vm+JmfXUUek1knUO
# DATA nDELzMpk3ldA5o7TUApJu7H3s13pgb/FPYvyExqsS6OjtvqjAVqJSOwp3++iYrQfSrN55C/KKLnUSz4LV4q0tYE/ZEP7ubdX8EaL
# DATA LEAiRtLbK0Q79FZO+qW9XKHH6rhI5lgrnMGUxm+L7bYiRFPhDYoqJLHej2DVdYWSSB8yGT3DDUrfIR8ISrCVHzaWL4Ri6f0FnhON
# DATA mpJahsdXFuAKVm1Hu58KEFzgqGpSK/z3bEELdBIEUU1ICbGm43dVWPevBTvfB7GLDE7OsJQYeWrA4RsjBNDnnn4WS4pHi1vBYG9w
# DATA bcaRQkmYwQuqJ7qfBCH1cWDGVfxTqOkga0th997dWYWkeNnS9Je7l5iDqQWnOjvrt9ATZcFNRV2olCsU+m5atItISa30Gull883I
# DATA vsZjgQNw8n/vy76D3Vi00WytovQo17BcQ8HiO1ubRK2eP7hdVy+r3lIiYZa5A9J6G3xIUo1542ikDDydyL7XqLw4vjNKwUoEuhSS
# DATA 2UzfG3YULU5vy9EIdTOg7e9tbX/a3d54stn9ZGP3kzyOwEhsU4/aE9Zcopxf0cngZe/o/EozaQxM3fnRpACoI7acJjVc6qEVarlD
# DATA DenYtSZnUZxwFHEFnIUirsLIhy+CS906sgnBKBBW8tX/YKNQ0dDoFbca9V+QKKKV6EazHoZjSC5HUub/moTjv9LeDCWL6WkkrQ3Q
# DATA M2Km7bWLTOf/OK2bwOjDgHcfMlcWBW3FVrJrKdHOBKmmtr1zfKuq8q0S22HNlBEhSjxrBCQmoRiliz1t28XXGC85gbj2ZubMUSUB
# DATA 0Dk+2rclD/RM4d4z08U+wnmsjGIGvFgbRVJmwL6Zezc5iq7JqNzEytXiIUxVjzSXZcG7VDsILsuD+dEy1bqMFbX6yysrifo9su3a
# DATA KPQ0H2qUNmrLY1ism3axgLMuQlp3D89IeifIsNW1D9dfjK6g2ErEmZJ3GSdSlaxR7HNFFCgZYQovhN7xgSvtY3AdEm0W0+W6nSQF
# DATA Q3tEnphly+ItNpZvvhkcCsyxpfGAR9PdeAgk/tnG3icLfBmozchSGCvfvD2MH0nHXEBQknP7jeFeKO5Ceqf4s4ZlU0GbQpNUIO9C
# DATA oajBhkBHsbLq+nnpQhixYRvS0aVsx+nHug7yDk8LnmysV7chrmPfs/EjafHM5V4010X28c7T7b3u5vaj7qOnTza2tlHZqH0j1Mif
# DATA bWxvPnbFzBun/kDrPV5zPVwOeBhMIgd3IbgGEMcF/g8HuUdbsYXg0mYGHbsKiD9BSFKolzc6VR0T/DkDbc7zj7rPnn/0eOuhmQrT
# DATA EAXUxqATsUxZFLa2P+L4Bjsv+77Ri1T9IyJ7pPp5A9DFzQTkt418W1KCarRXExtHeXwk940UNFZHfR3pMI6evsN0tKNa4L7YsY5r
# DATA xaSnYKEjf76DWDQP796m45PxJOEQ2CCKstBhDbW7RTJgQnbMS/rvu1dq9l/oXelyS5R6ESZH6zcXDtf2LNZYeSqtQr3VlRUtpkEA
# DATA hRj0vQZTAUpaa+Z/0Ugfk7zh2VIPcnUQFqBvXZuEpQjQwdI1qNQ3SSYuEtSsXULLLv2llm0WkdAnBv+3cOHTpTHMtYD60Nqxg43L
# DATA 46KQwdpL797G4oX6OjibT6xs+0WdlCAmcTU62CePJvqV01bi71OxVlJqKVJVG3LOAaOmBxT3KwHGCjLtkfWQVMwiyDzBLFTFG0ud
# DATA sn3Ys6nfVTzJeh4WnVAWrOwXXA/7tXVq2k2JjbVW2cllsIMUdlMutkGA8jgLg33f3RtG11sYRqTTjMqwXEHrExaEElHFZmxVQoqI
# DATA hxW6p0vDHdPja8dnRNFHv/CTuf9qvejmZKAwAkVR5tz5zG4lObpD/1U3no5n5AdGIIF0/A9J3+it0gl9V2L4I/ANGB4jTZVN3ql7
# DATA 9E4fhnzBtrXkobSZXbWvZhAULtAlhVTWEZLc+Qt6p6rQNVtX84xwCo3TSNxD2IUPTZWdqBGKViQTQ0c6GnhqU9PlY9DacaJuRZNC
# DATA 1DCcmBSpzoMKTR/Zhe/WLfk0IFs0E9ppXAcb17Pjs5MTQI0BJ6AJRPWiT+d0+BoIHP3MC6NiEx4n8JcXNVnZtzx0fmeH124RoGcK
# DATA OZM/icEkbUUC4mJ/l2G52JLsb9ZzVqcCcUDKkfmLgAjn59J2Ib/OGWCBwg4DJT1D+HTtkPyrs2Q3KPnkmjLCooquJy4UzV7qJlwk
# DATA COhlPHBwXNLL8gBm92V4Ya4w1hudCv1PuLRyqy6Ggx/4plBpNUAATYBPfU76k8AzUzVhfuRL6ex1aZmbK/albtOn64ndFa1gaeF8
# DATA 8WKUiu7fqj0mPDhO53E2Q6gVzDTKfAKye5wdwohqz3ce1xgznjPJCqwbY/TCDINL6KxVTSvF4fovByiAnnCG0pGQANm87JFfiFkj
# DATA ny2ATC6ELCwyu0u1QYanUX8CvEXTR70jTF3k9WPM6ZtPtjd+uPEDVKSifgymjuOHUnonWhbTSO6hwgJlqDiioq0uIyIgXfv3lR2v
# DATA 5cty3+u40EHgrVDpSCWqwUtpakrbPtqvmcOQoga9IL7B2+yKiNcpuGvL8mylBcjXSQJrP8oLXPtDWu4+OIj5dVAbMRJ0TbegbYLv
# DATA 4Tr2LcwrSbg2DoeHjOZwwodTh5YkQjHD74HCnAMegHOfCx1wgEy2HvRC4TAf9A6xj5s2C4wHOQKukIO3jDiSp+bZDPUNgEUNHBxP
# DATA 4GCu04aznSzAHNIAWhp7aCHcDickFIgEry92kBldRQSJHf/20D9SxSxmNac3lHxRgJrH+8NMv4e8UWFVhXfqsVJ4mFlNjja0Sjmc
# DATA qiFAfPa35iTE6u/yEBAtjd4TOl2ZADwLPcUif9pzhyRZo79ROrrcR80ULycSvGlCJANOnC463Uc7ANFIht5bbNHgqcZbuLw9SOVZ
# DATA nqXIsmy4CO8J474mFonpaAD4TIC5rUGbAF1jZn8cng1P+oJ1BdcLUqugt14JkOmt+n7W7EuSBJkmjlDhKsk1nHSgtzghtJ9LJpig
# DATA iNsWzVZSemMm3uufl4EsCV7lQOKhTEBbne0CxbAzkvVzH7OaDd4Ojs7mvcMTwsraypKJzdAdnjHBaGfZliDpYIZpFyl2iiebLBPN
# DATA CWvDiUChJcI6XhaYITizJJs6pZLm1KIKxHlGXFq4FkwopYNscKpdweNBygI5yzq3IafKkkoFqT7ctX9u+jkfr+Kiq5002UVXQ+CA
# DATA LobdP5om5v+rv076gDsAnV8bsFLOyyTe5f+eFDnoh/5bOOqUF46ui0L5QJ5EwqgTIUl8ZnFiA6Z6HD15wPdwPHQnA15JrHPQb2K1
# DATA fCOX4Mo8mVtG6pM7igqk20Dxxv8ssV8T8Xc6aQscTFzVA9ftIFaPmnWRepmNLMsr8/CKBhbNlxX0lcSbUqjbu3Pp63He6SmfQOCC
# DATA mk5mvslGE62TPuWTpnGEjOwjHhHH63u5e+S7ZYsoSDmJZy1eLxlLKgeeZvqGWUsVUmnuKYcU+KaPMhndZ2zgl/M64AoS0LwyDMFO
# DATA dYlxUj4YXG/rbEQO76fDGd7quuPPO4ug4n3ZhqtpKABewdwNOuGweBumf6ec74jJdiIllDp12vM+d0miXFcXCkh+dLcjDh2fHCSk
# DATA N3a6YGlNuBLswi7pkKtTpahVGjFyywVNqvBR76SZYIcC7ivtsYN2XtnROCmjeOIeoTHRKfSb0Lm9ZABKIyuYcaD41BmTrkjIXRoe
# DATA FQ5v57EK6JtALBirgYlC/Dvy9kSW9d95loOv/7Q6PUOEYC0HVCNl+4DWUqBc02oauNEJyULVILEod6eXE4yQLX6+KCsYOIb+W4oJ
# DATA QTQI4xpq3HYxa6MN+/CsNtc+MJ5AdRXa4nuaURfEGEjqSjZxBYQ0zFQu9o8W6pNB4zY0LDIyDhGbcw8bjMrMhT2U2UUGjkAdxeKg
# DATA S4hbkPu7eNldsm8RyDj1cBjRKYH/AMUbGkxArgm0Ey12LqrnBwmlB7sjzEUBfmGmvB2sQKOm50Bic4nDq8d5SwVCwhcwp7okptTR
# DATA JS6ji071w25cd1m1YIG0E7PsbVbViFVLJJmi6RXJVA0r5blEnh5DyAtuZQYQ/oa576cJQCw2JcU/EYuM8EddS0Bdc00R2kq+YGqc
# DATA /MV2Ry13NXz/g6tW9W51WGnUrydSKvlhV564eSBZE7Q4WNx0SNFSJbn6QM6MRlwyCH6FcjD/f+Cr5HUMt9iTARDegFmlBmeUQsZG
# DATA 6snwPgZw22f0ye7mIW7wZRLHXZSz9ojGZKZdhL4uKtgU2Fghdj4HbKgPPdQx/zPrHVAMx841hSO1+rhgYsNyyWo5eTpHX6l+FhhU
# DATA i+bG1kKOHfLjGlPlf/puk2Xqem/TtficlYnbRbjtFZWlCfnCBlF2jAt4O3lbFsx3DNqmG7C5E3vaQcpFRTYOUk9TdfoPk3eVSzv1
# DATA NcViUKllF3xJZXr93mQuKPtBWGZhKrEq2obCvOaertYmN5f0lPSjrtiTxsWxspNIV7ENJhBTiqA+izm43DzYX1fiI4q6k7+vZWTt
# DATA hq/rwGLzzEtelLgAR9st1mJl+SIIK6Pnijymq3OtqnoxKw1VV4sRRFWkFfMFOiuohtwiKdKlpDUVUVFR6RbV1D3pnYPatm655MzI
# DATA yiGbrEhLIlZZKJUk71K4pEvVllFuFB/B95v0J3ARddv2VLT+JdxmUrZsqFIq5XeEGBeD2kUhWp87pu1kVo9gQVIJDQJMP4v5F8GC
# DATA 5pWctd4P4iapNIOeAbl7Yu5TVVxe2YuzITCFT3oTfX1alDQhN1l2wRw1PD6n+HghRe0qqiy56dplOwi8TVOqLk8F3I63dA9kZKLX
# DATA rjOaCeQlSn/HnW9Y7mzwfJJd8RI5BnWaXNXpMfKSqgzCXkCVz9jgASA4QbTwMmZHWubcHRl7GWAbvC+WDSLoBLHOOGIAAGBAowSp
# DATA cmfzFpkRu/y2Hrwjlv0JzPgJvLswmYD6oIuSFFY0tadjmIjxaHhUR13/6hpjLL55hambogL37edKXRbqTtAaJx1u4T/s/2YsXndz
# DATA VGUAq4OZmyXu2WJTTq2ML3daz5GCe4JatciNAyY4/dHhuH/up+sxPSUlXn11Ze1O7VaN/oHZKk4QFSRXw3oVMlbirUn5yq3h4S0r
# DATA ve9Kyq4dzh6P4fhsoOsWGrQahA5SklCK1UZOw0SKQtTvkUXvC5s8mt2yGeUH9Hxf/pbRW35ByaBBUfgFuWr/1mZ+LlkD4UGyT0kh
# DATA 1UL7Y5mGi1OKMSwYSO3gjxJRXnJaA8YIpWqYOhu82Z4/33rUCkXHOqd3IU82zLRL7R9JUNWdlTt5GVmovvnSg64/3aVhNtSUN/yp
# DATA gGHQ41Cag+zf7rThkZydgKtrfU0YZVrrK0khGBXh9wEwD+P3GD2vrObPQJH+S8QMExMwZlpgrL44y3cKeuG3NnWlydbH5tp3MPve
# DATA UHLOYtPA/+xwh3711T9HAIkwuSaOLmWvjzldsdxlrdDfmOA1nE0QHIvcCFxie/JJAPrKCgEO3kAteRZozemzFpvS6E9PXU1PUKHq
# DATA gq0SFZteZomO2+rLq7DT5hmqeINUrAJtVk1m5spc7wx5qhqeOcLNtslRAQkLOSiUor9bG9OXZ7h9ntGbupJvO13AJT0CzxL1ZQt9
# DATA LnvyCYQjmp5l6NgxRo+azr4xalmblslrp70WjMuCGg38Go6OxxYWNtUg3DI5jh9h6zrPaJMhpwcxrq8to+lvnaTidZfkFbmUhrFc
# DATA 4rRcWi1IYE0rdbp6q0YllVeOt8XmKffM1V2UU6ZCXeT1k68XlZGELFKMajMRwF02/c3Il9h+fHo2P4Ob7HkXjvgJeFSD0vXldHw2
# DATA qac/TnfKlILh9I5o82WsBZjDmiLsLohynczLgJJVrB99wkqbOEanq9I2ZLR49xe8kVk9TiS2eOp9j6nkUEsrgaEYtUPZ137cDm7g
# DATA 5pAuRC69A9KHLLBCiYkp9+JrUt1AMd4F8IifmpSlf7D0rJ57NHo09rHc6wFpQyZnCAdKIEykSzOiSZMDZnze9Pg5zggSNJHjTNqr
# DATA KcpQ40ZK2IvppMY0G6Jvt+S5o0/4Vu+PQX7zIsgPuezLLxfxKA8sypv+zY6D9FtnT4qT3qEQF859mAHPVeuggRL58FwxHymomFVx
# DATA gKYh/5rka1agyL/OQcja1OOj0fzEE0E8d4SAX/K1jgn3GFnceMYXL9IWknMkp2CvZyBx4dluYJGn3Yc7mxt7tZ/yj51HP9wxf28/
# DATA /fjp48dPf9jg1NeuGb7bzVrHfWrAtQojepPR1Q5b8AVYGk3rGF/U8T8NefL46cPvdzc/9a8NvrSTCJTmPUc3tP7ZKchrWjG1aAsa
# DATA FRMgGI1mGKPQmx0Nhx3xNEZLKMQ6ruUoQMDCdsmptNul3d/t4u7tdjPnoT0bvgQ7Li04/gngWbtb39vb3HnSqLnfnzx/pr0L+Tn/
# DATA U+cKIC6id3rY79VudUFNQ06vENphLpeeoMoSjZYr6/o6Ye8Y3x+c81Uicati8Xn3HLjo6ebb4Vy5CgSAzgOuzKL7PJTQDtrn0lIg
# DATA hucmoBTgQu1Vw14m7b0j8tZJup0ucDUleFENeaagmf4BwZiAmv3JH//3B/zfaW/6k0OgQZPzr6+NFfjfvTt36F/4X/Dv7dt3Prhn
# DATA nsnzDz64d+9PaivfxAScoVM+NPlf6Pp/68by2Wy6DBDoyxAMVpucA4cf3V66efPmDmjTgHbQ9gB9DYIJEpoOhUyQFgdSwL8Cafrl
# DATA q1SYIpRvQS1Lwi/Nnc78RvMoUiykfv25eQpqHNKlyE/EYwPli/mJHMX8PZ4tkc8UXsqhiGHLeOsyRaa2MaDY5k9s0/ytVTvBM6+v
# DATA vtbWPoXcR9wHIb6mD6RkAI4BmhNgUkcnMKCadQtgTYhVM9irLwxadDIgv2D0NfAeSUAMTUwwGmMIVt5RR8XasAcVCRMSyOdCQpa0
# DATA l3KoKOenOkMX8rTZvA8B9MNZbw6R37Gfpz+C7An7MtdUCCFUOx1iIAhL+aCRxsToPc5gc2q+h1BHT0aXLsnSt+TfOg+b+B2PnLnW
# DATA cDQ5m5uXdnq3x8asHKrYUclm3ommXYbGEV/8pivF63h3pVs7SEATNH2heHs6g4zfr+A4wJYHtKzBG2hj4fxgw7Z++OPHhHi7jgeH
# DATA jssxB/SRrhODKN1gNiZD18NudwhqzW5XesaK+vHnsBEyDxvJGR5YdWIjWrGvXoxCawZhLqc2B+wFW0AsVMmlVbG6EFi0w7bwxLtf
# DATA uEZv0DuIfsHkAYgC/Xk87b3EzZB0fA3m6Dk867k5INkVLBDqDMB827pNzVl6PJ2OAZIhE5brvR3o6toHrRX4f6s42BOMtcYy+KPd
# DATA Xs0uq/R4B1AM50LrZka7wxE6vLS9GlVc2939pDYH9TSMDA8Dlsh0EN/JcYvWkv6iBeUVbE1B1htOKHWIrLT/lexD8uD8tPnxePqm
# DATA NwXvjybYktBptuaWU7+Fv/Cdm4FLnjuXurDCBEkCqUu/Q5UMX+qAoujuzp8+dhYIhlRnaEQRh3aYwVNzA5AYCi8cjWCp1bygn/GE
# DATA gqpVcPSyuOPduqXn0cvN6hbD3wtSdj/bAEMgBDv8RLAoUNn80QAu1lOiae5zd+nrzRHiNfQXJyNWIWKmfFQPD7S4rOPHRBdxWnhN
# DATA 1F2L3kISBi6bp8fxEOOHR/PmniTY8CfqbfPNmzcY+3PatK1yhhvXYjyzntsG8BCAR6VzN8W45PpthZGEJ/V7m3tiWV/NK3h6w0aJ
# DATA d9iO2j04P2jBpa2DE9jB/1iy3bHk2wMdiu1hdH1W+5qv6cQQjH30ziIDqUEHEDAXzzx5e80YJ5WNsshEidlApKK89qAWfrvIchgS
# DATA LxThTG+AtIzhUjt9OShwVBS2rOyspicpN/grGQytHyRLEElLX5nF2D9OusZgfwU1I427s/adRu3uyhr+5zb+584lY9jKhr1fW0s3
# DATA rc16QEPMB3nh6kfYEIsWhjZz7bgH+qN+mzhGzTiAu0HkOngzsRD1pL0SQrR586aslyWT9wefFfhkNCBdskzMOpqQ0XkGstHALePZ
# DATA 09093BXkMRtGtWLn4HZ3OuEwOWeYUwoUegMKFMKrAAVYb557fiUzUKijU9S8ZW4shH4ZVN3AAvjsJ9B662x+lFKLFVY2nI2RsPbm
# DATA XFlL0DTq2Y+Q9X57ZaW9shIEzXBdrflP0CqVDj20zUlZUyt/00l2WM6XfNGbmRL1sHTL9Tl3/ZWuQqd/pGzMI7Ddghw6Qx/42V+c
# DATA 9foo043nPVIedxCQB1RmbIOyrvF48/NYPAMT0LWTvSmMOKoAXeQuA6EMiAdG6Yrq02x/o/mjXvMnK83vdJsHF7cbt+9dwjdB3Hyh
# DATA fMoib388YGZ9DH5VKL33XeanGs9DsDEhHKx3SgFzSyb4BsC0T3sTElD4ToQCysbDva0fbJIBBG5ecHdCB7Ls0dbuxkePNx+RHDYE
# DATA 50R+/HjrydYeP4UUGmhXxKebnz7b2uGn4xFAsJz4VdistW7uxJXJplNzvVs4I6PPR4DzavQCNVMTm7uwpw1sBz3kUQfsmkRu3KUC
# DATA jHS4kjeCEvgZWIp6oAY/MmX0sq7U7ne4CfzjO6AkWv3Od9bu3vngzsp3vrNqbi1UinqQKLRodFsj8tyuSS9g757hDXZmFxF95F+e
# DATA k2yWGFkXdy+44EoxHgRYhvg5hDSfAT7B1NmebH32hrINSv7NXaC+sJaPNj7Df364ufl9/PcJYIF/gn98trmxoy8rRQs1g9ZAHTHA
# DATA mApovua6xf5jvSkeOoJxOIh6hFyAGtJmfDt61891W48FX8DPAJgG9PpwZmxBfQwktQ7vuH2cyX2zJQ8O9G51j6lDdnc7Y0fY+NPt
# DATA 7idPHz/C+s9nNXMG1ske+ZqPK/K1vmjI7Q0O0e4HbxwdcQSKvSssjaLPabU1es+PBtMxMNAe2J8x1JsOrMD3aFLRqm2+fdUDjSMG
# DATA fxwdccKIU/hd4wZqcsBb3gUXN/ODTtioPXAwm6tRagaeZ9pTjsIY8nGZDg6khbGFSmIPuNkmnzMfmVu2yA29RwLfw3DJdszc8qRj
# DATA pW7frDuwqtoxGPNpqUZoLZzVyAHb6ZX09Tq1VZ01ELtdsoeez9BjjdN4gkBT+wks7jrIyxAZIV087Z3XoNUR84LeCeGs1AC7DJ8I
# DATA 7ei9JLfkJY8VXzi21RavebPF27IGlrZv4AXWyRl8HvhVxpkIHQ2Sx8ayswbErrm61ry9urd2u333O/B/P4pgazLp6WNczY8w9Bna
# DATA ExLuvds1hKNtJxa9Z4iFbSF9BEXWLvJ1gh9DcZVyw6ODX534fZ5HwHqZMgmiL74dCZBCwcLNUpyLtc9g8p9nkZi2b95uMGx7OHfq
# DATA W5XdeUgwRa4FeZbp/JFniph2MMyiLqXyWhPW9PUJRjXTrI1/zL4LgAbaH7/BqOeZGoar5irke4KanaPxSVudBRG5SOsqIGCsfVZu
# DATA FuY7kLoo3WTDxM1jLHHd9Zr9L+jnc1g41DvV1VCMps8N8Jl5QiX1UIPis5kr6iOlmL4Z1ifzGWX68u8LRuEtpfdNLez/yaP0xGSs
# DATA PREtXK7Rtn1zasggPY7L1uxmzW/B9NQ/DXwNyf2cAdjHD0m2gds+l8Bft9eq9PmZ6avVx3qiqhZTJSgN/iRRFYD2ODm3TzrlKPEQ
# DATA 8RRFpoJoqdI92x7X4i2sNbs6o6SS+j2IpmKttpNllUNcF94b4pG3CCFXqVMN8ib8ud9cPQj3Sem1YfVe494dvDdAc3mVhdHYAazG
# DATA Nfq+HkAFo5kIdwTrjCURXew1LRMYL09GVdC+o4Dns8P4+tawnM36WlL+VrmJoW0GnCn6Mppv1R7apamBUASbZU4qSuPBWAPssxFE
# DATA HQy4/lPS3BAH7iHuHDproQQjF3K6PzIlGg5O+iRlelc2d3BisuJTDqKmZrSOXzZSDKyIcx1Yoiio99wrjyTJGzMvbEUw2wz9b1Gq
# DATA MW8Jgj+8b9Pk06XV4skn2fcG5Z67oTmUrVcXicx2rm6YHHBMIXZ0AfrcM94Jvmpj5mWnn7E/DKEE2sOTZOIECHypNxRyPNfD5EcH
# DATA RLRMt1xAmiE/XWy0DsE03tXbkEl4brS6ddI+YbAsRt6QmXn58Lxp9g7F6Xg0AUUyG0AIDlhoGHNmAg1e5EyfOjjDWkm9bKUO5oWH
# DATA AssCe7DLPIbHYeOzEJcJjpaJvZqRnpnkRbTvkGVn/4AzuzRoLh2PHh8fzwZKTb4CkMDsBeFXajD9Fs7Vd7nGjtEc8k8CCftTEu7s
# DATA G67eZ2wk46aBrOgVA/VCXBf+8vN2ey9oc9MXcXAMFnQqHEKawswy1agqTb84HxjkY7jMkSGaVmidtYHmYa9GgKE1uHcPwQU6iC1F
# DATA d3NBPN6X3hzEYdaxyilnmMbQTFTc70dnbCwZiCjGTVN464ygE7EPNpN4ENQ7GKGXaz3Vj3yd58LcXfCHt6IoU1AJggWgJfH7fAhC
# DATA 8echK/QmBLupqnmQqqVInWLcKc2weY0c51f13oi6l650k6qQOygqvQdonBKdBoV3eKj+4t/U5JYNJMeFDK5tTqts3Db34dKjGFTE
# DATA ACUKVqTTJVPAJvuXns3BN6Eow3mRPZm9YWyXSRuAa3CItmSo53CM3jRYmwzSle0kGge6Nj55bQx/tqxgxDAy+UwgLsn534DRNWoh
# DATA gMzwWH2vB0Uu0KPzunoLvADrz6uoVGFccIOvoZ3gHC8y3gSYaEpwDH0FHaorIqu6Jtupg74SPH5+0rXeDlryVcU8joT2d+Vuw9jW
# DATA D5/v7nXB9NDde/r9zW0krjuIGH+E64IWCTYP12yKbqMi7nhVPdnY+dFHG9vd57ubO5islzR4ojPt9UF4ghqsS49KJGzF+HR1zzZ2
# DATA d3/4dOeRrs58gn1Sk2OdCuSnZRkooVmeQX1ZpqL2WIh6wvyp73Rt29qlWOWJv6JMgHgIXa6I+QJd/WcUUO4UYEnGNRRRosmfIDyN
# DATA Y88Q0RdIGvoygtvQyT+djnE95y+6VKETfLj+fLEamD/n8u5GRecF61Ejytw2wLH6YoK5d6tNTP0j1ksZRh0KW4MtlTMRFvadyGrY
# DATA FLVREtU76Z2jobahVbu+9SUxOfLQ6TuNG7a5k8HdAq9lodWXw4b81WUZTz1omD4p2T/GC7GVafnLQCmaS4spZKvMK/NeRQloKhnK
# DATA jy39/eHx8YCg+/hGsE6NQqLSKfISkHgDbkz++sJsLzLpCh0LmfvMTD48NH/qOKt2criXeRSM6g/Dj0k1vuNg1gUHjkI3cqqONpXr
# DATA cnDAQ4ECwyEAk4qUcouczv0eGt2jsaEIieZpzS4LGbQGa3dsmU9Exr3HSaM/4Alt1CeUIzPcuZdGqYd2pWMRFNq1CydkXKJ0CKpa
# DATA eAg3WAo2Ptu/aRbkJudUOzNwI1jc6HY5Iw44RMmnCz5DRR2w7flMmufu55eZ7iIpb8grUMgGZ+CBKtrW8B9m58XjQnUtomHPIG38
# DATA yfDlq7m1m2uOCPd1Fp5btR2yfNTcMvjxRf3peReEnjC4I3sEqwfPbYQoG+aZDMZHx8d8sLE/50BYcczs1Jk91K7FZMyfv4JDgl37
# DATA Lu30GnyAbI7sC+eosA679RA36EnxeDG4UHVGpA9UzIt2GFXYB6QUlQU3D3ga6ZfLQEWQKbLu+qJGxABtoJzKTMjEwboxYyfIYjFd
# DATA d+il5bTWudQmkEmTl7pCd6tAgioQHviwOoocVSO0zN+b6da+VdtwvkloXwH59wScD42OqWZBetgDnRyJEcBmdDRE5HmC5q+B5zm4
# DATA +J7zHbCVbMiL1X/3KU5Ps7n2Gu4lr8uYV/FRfijjZW02xsEPcX+D1+EZKs7NOZ+P3XwkgR5wq1srCGAmCE+Ix8SpbKt33VTtzkxp
# DATA 5SmXucWs29z2gQ0BW7HDJrJj+LUHmZbaewVM0gxAzvhBkl2KLJxgj4p7JxicKEOFxXFThdxw95ONtbv3dp8/2SW/Fs6mJ2EQLbC0
# DATA wMv6JEArfjV42x++xONJap4aMY8Jp2KF3y8A2ojMQSQBkz5e3dxenowP69ktIf157vNQpsh94WIyTTdlC908QFanOaMuZJ9zMePW
# DATA 5pXhh1jAcZ1wLRYyOjDTos6azV/rNTXdpFeaUdNgM5uh9V1EL+FTIPnxMR336VBlSViCayESxEHWJA+hQ20WwgKsJ4orspP8pqAV
# DATA /ypVqSXWHFRtgK4uTby6GKAD8pyT0PMOKC+TjZCUFkMFaN8vozt0lanXRd0B8aTJIH+piPNUT87JTFAc3R59YG5CTbkJlX1t4s2T
# DATA oea401ZJS+7fAfHRXfCcc/KDCRt3k92urf7Hn/1Pd9EPkO+b1qaYuNPZ7EgSobswUnZRAOsV7yIqypXch/9s9+n2I4JUL7yqMMG5
# DATA 3o3DPrVEhvK4sFRJ8iXqbdhLr6XMXIoAUPMgDSNaL1TRkXAoaDYvDspd/c8hdjXMxvPNx39+cPve2oof/7m6unpn9Y/xn3/Y+M+n
# DATA 4OY5HoEwPSd0L/CEe3kGwUQ1slesg7l0MKEoJzxgwEMI7IH8Us6dD9RrOJBYPBkJSjc8yWSnQjjlCQNG2LhMOIqjsfkxnEiey3eP
# DATA DH11MnjrfpzNhyf2F9iZ7d8205ONIwX1NZKKpaU9dDGsmcyiqCdmHESarWxp5+nTPaOpZwBgW65JkIoWNSVferT58cbzx3vdpz/c
# DATA 3tzpypfZMqDHuI+ypefbW0GNMyJKffm3qIGWgUTLlx6CM+nO08fdZztPEVXSr+3s+M2yTirZ6oc14hIBagZUtAu+gtetZcYC+8PH
# DATA W5vbe9fuCiCPUUjgk41Pu1hB96PP9jZ30SnSBcrYl/gcRGiawu7e5qc0v1m2/xxiLA+WHilpzin9aeuLNovWdInAcDujwRwU4Z+j
# DATA fNASj6A+ZrmYmnle4lxSnVOQZYZkwJZyS/uS0vNgCXlmBy6MmI1yaRMyqe2i22HHnkk5j7WyjbNMvQLabeCJl9ilkrqJnKoDMs/S
# DATA /hZjOx8s/bCHvO6j80THYC7Mkm5+vPUpzs6+m4ltnAmKdTx4gfmhTzDhjHkEzPQQV/TFSAvFjD3R50m0JfAEQRp1s/Qbz55hS0FD
# DATA D2llZ5nbINKl42z/wn156feF90Nt7+GzdEckHleKsdnCdcgZ+W7FGeEoqsyDz2XniFQmOZI9JAQNqZlUcQQo34hpwjI3PyxJOcyt
# DATA 0391QjpzS5Ed6EW3WFdTSyNbw0nXK0lZ9YY2o9+SH1KCN+vh25MBAQqt1CgNAL0ACyBtmCMIC/Efn1HaXrpBhbc1DV65UZNiRxLy
# DATA u/UM64H5Gw3m2tUo88yvKBRyW7nN0wlLi8ZMqKSB/hCEMeSlPBIQWDNu+i1eFxCWcUKewcPJPQpqzNoZewE4UNfhJLNaUKk+sk7U
# DATA 8fZTN69z837IOYidsG++h7/v3b17+25eNkdGe07nBcVWZS/HmqZnJ+SvmmVh35zXSt05OYAyYH40qfWp0IUpDrG/w2NSD9w8Gd+k
# DATA QzCZv9ARnEXfXfDsXYKjDWyu2gXN2eVVauhPxxNT0FvmY6A97AoxxO1wQWwVWrxYQtUPOWahOI+/6d6JgjpqBl+Nx0bUBykegnPB
# DATA qNxcXYGrHxrOz6Vv60sXdvouYV2PTidcywAuo00Te/djiKCtTeC+ucRFXt8rL3R5aTqHv7lviamFp6UTB+9xWnR9xxy5XTBc87Z0
# DATA wFgb/B+SdHNsOEkzzXKdpkL2ojLnIQnLRsdzjjzi4G/6gCEQB/iAlsbQRp+ImJpavKoUdklpPYqqnWV+RerD8JzsMMyG0Yr2Rnzc
# DATA KGV4Derm6gwkE8Ri8DUdo3WOwd+c/FDiHfaCkb9THScCyAQhQ9UaTZm9W5vhNI/ov8f030zYhGo/j78oKSv53Y7gqv4GdNnjN3UM
# DATA QJa/ra/mBnGDvh019JJ9wQHDEcMnyFcTRvUQbL+HYyJIKMVjNH9NmBWo0UGZMZBU8Twv77z8VDS5hJwR9x32wPX2gSIwMG3gkwzB
# DATA azBvfJMZolMACUWoTwcuzVZ/I1fNgPUMEREQgeJajk2CfNebko/wn7+Y3XLnH368uECtGE0CqA+AW6NWrfUEZPqtx1vbm4WpT1NT
# DATA M6PJDiY9o50h6J0L50yUTmoHpVxWVRzT8wmoUujI1jhvkEwUWbjQk8EgdDAtISv2fMYHo2ZylbU07G7Rpq/7+HOYwqTGnpCK+NvB
# DATA Ah1kKoivuyJfg1L5pAf6NhGM1oHgaRbE9cICD/DGdxYyFmYZjkf9U9dYzM7y+BAzQaFQTD57CxYrw62RfUjRsZdZ+vgkF0o3CrN0
# DATA vRZljvDP1bun3AdDbDQosgiI4gqGwILW0Y3c6ct827QcszM4PuPg/pqUN4Ep/QbdncfTHnmwmXs0OKjh3XWCpokONcW+ahQTDAJp
# DATA J2vRXmymwKEDzMPjvsM6xLoDrENsjcfMgrN9a53ObAd5JrwSNozalXHA0ATqc3LuncDxjCMRJIOk/S4wpEExyRLrSphMqISsOR1T
# DATA Mm3E96gTxkt3UZZuutXQhenDlcaF++YyixJpm8wYU1W1J57pW+G3pWYwLi3DAcKDojoquR91F6XvnWuoBwCvpWyIyHNQDFe9Tgji
# DATA FBTsilhRvIokzpdbJYZDz9GrjnRFLcjCAJwgg2d+DDo8KExzzZMReVSa57zvo9cSehMUIafLxNdIiCEyH3RRYChAd4kxIWsN4NeC
# DATA 8hTz+qfgbLmytlY2PxChBs72tecf/7Cm1tHUq4N7uCGTQFUZGgbznkDdmELcjZB/4dPWbndrd2fze3XzlekrjUY/LBhw+F08xncY
# DATA p4TguYGQhRYv/pxENpwE9vTxBo39stag1bUgz2xRHXUT/Of7HfixTPDNDDQPg7o6xCTPZvXvtoE05N/dhzAnCHJq3L2UA92QIeWl
# DATA VB4nRbpF2R3ORqeiZmFr/SxFrIX08FEMYoOZE3GNjavQvSDNB/JMOIIM8o7c7mxi8rGl1FlZ4deYq6PCV+Qx4ZYiDevkqlWJ1Z0Y
# DATA UbUtCVylvSAco0oaA6+DcedKT+rXMILCUaR9RIKdIZvzPa25TuUgqm2bwZh1TMTvrsnHrLIc7wKn4KriMbDrchMBJG47ElGi8zKC
# DATA gHh/UAAzPspj2zS6Z/A7/LVmXP2JyU4KlVwTy1KdqwnXUlnZJdPEn8Xs4z8fbmkHmuYgdj3hAtY1a1rGB/6xMdTwHTG1B8jTrsBq
# DATA 05O0iNUqHwZgfAR95MX0vgiNGQ+5mReBDUGeegaEZ7QUYgeqI8PsNY83mh+32ssH386NCaHuOCnw1ob7lX83D1lruCrUy4VzFE9O
# DATA KesNd5KhDtTY/upBgCqF9IkFC/fRjY7QFrzgMwUB3BZGzOJq1g5MbHUDfcjoi+D0Vx/N4QCyheC1HuCUYFpeUfADaWl0wAXQ3JTN
# DATA SGitA5iEe78Nw0iQX49xQDrMBGM7UDNj0l9qZofG5sxhLIAbE/HC0XlmWRH8N1eYl2Sk0wd3IfOlYQgvklH4SaMXcPeA00pwrAn9
# DATA +toYrx23Nw67s9LCIY8vkk4WSVdx9QVTtVD68CPpyaCqr/P2XJDjQ3RK2ktX7lEwx2jfhJm7vCpREqOCtWbi/bwhLqR4YOF2L5JM
# DATA nqu7e750xYV0m7FS+iyz3QNxKzHLIoFBUvTRGWSMony/jOdp3FV99Qa8M+4CXoYyDmFlbVXvEOIhz2B6GRai1RJbHyuY5rMSpn1s
# DATA GJL0iL5q4zTPX10qnBWb8J2AVW5N0RMdEIbqSos1y1lLdFASvkVIfh1XW+skYN4yz5gZdXs8/xj9bRIO9RFoisBBEb9/vP39OrZj
# DATA ef0CAh1NgQhZMAu2n5caHIVkLBue6maGTgcq6aZuMXUPba9E2EDDc3Riva5bccNEitXj1ii2RHeJg028Suzc/GDv0zxPNxtW4clQ
# DATA j7Z2/DlNV8JR8EFF9Uga82rC6TIPiErhyFb1UxGufOeXPL/yuhLn1YuTWmE5rji1wVklaFs+qwwyEHTIO7DRAU/wgXSyHGpAUuE8
# DATA 3X78WZgMx/3e/ghT13j0qeTchLCyZTl0pocpxbIcXvyGTi1xFvzPaFzPy+XvwhVXR6GW3PlVd0cCOa7ajgiIncKmtpJ3nQPxPRRj
# DATA CezHonnl5h/qnWjBiYMeyELR1aJPHsVwW54fNz90cKOyuY4gPS64v4x0astSzuJYsuYgsTgmXZD4XNOMQ1E0e2dGx2fK7ZPHM/Bv
# DATA DzcJeQeloEe+Eb3VENDSSI4wgNaVrSiIxpvVPZhIuBice8s6S6yrHYzhqNSzlp/zMppE+kLPIn8lV+3jMcrI5mI+E+adaHM6sEG1
# DATA 9NtbbFMiFA9AkAlxfUlLIRBaBVYARnq5igHAcn9nAvCyaPjdIgtoPbXh0J0zveHkTHnElJw/lxntaGCCh1bv3f7wjgNnwM8icT+k
# DATA Zdi5SW84nVFW8VkK3Fgh+gtEUsMg4owohDHelgKWxFVU2IkKAYVNyjQujg4Ota8McYUASx78WARwZRFFB34+aPa6Gx9ixo0uDb2L
# DATA XjMd+tM74hosaU7JVgkwqcquUKMI3dXgkWwKcjZg0b+Of0+7mPjM7VcyztvnZc2yoA9p8D6HnSh+cjPIDUhfc95RAc54w8kY0JTn
# DATA bT861KoTLScZR7vSoYjk3iQHm3xJiZeeCYI3LYWWU4s71D9SIuHPaLNmmZ5Bo6KgWkwK1IPcYkrNexA4IyigakSknsU1v8787nB1
# DATA UnvpDMd7R9olv8o8bYLJ9hlL7mDfYcqtNO6tXWZht8u3nQzbfBMs+ntYcFauHFGUMle7zF4FGfwhrfKeIJEIY+OwMMU5QtcgRjGL
# DATA pTmrs/NIHNfgUTUR1cAd20YLRSHeZqmkAyY8C8J+lA6MUxUURqAX6UpUKWBZ5GnJRVm/Rc/qGPkArGqm4+RMJ1gnVb2DpkN15PNU
# DATA PR2T2wS6hD/322uEprWfBZEah+C99WIkjkK15uDsxYiwmjxaihuRq0EVHSHaonyCgLGDo1pmN6stg+PiEqgZyBN5RHksyYnFEG28
# DATA 1XRsfft32wZp0dsQhBNDFgmMvxDloXzuqoZXTMu4EP7XFEJFxgy8QtitegLx/ZDol4K2Qf0J6T6y9T/96f0H9TwLakMTC4TNTtAP
# DATA klqF6rGOoBS2MiDob/K19W6q6J9Vp2ICWkVDETtJeOqlGwffziSZT/JyWPA/+sBbtm8JuuU/IS0GI/zg7//a+121fuwwQPnUccrA
# DATA /xAHdB+TjJBSwzyzFef0XKAs5dksvGkWbpNgq8hBdyTuajvNHCOQXTToc91SLLhAAMIo/EW+uPAAj80Re0MGKHAuG7F5L7mH4c/m
# DATA 3dbqamsleLLWMmGYlxrITGYEhXTWSvCD/ZUDrN50Wb1YPRBwcaAXWZIIvZmiWDwl9MwwJoTc6bYy4jp1Q4RBfdc14SCE5mKTktvp
# DATA 4acORkk608YhSHs5kRzTuOC/meHdr+mScPNbuyKV4Ik0UbQ1c4T2dbXtsA3bXfncAAebacXzd2STNYdTWqVfKCNy+iiK+W3ibwnz
# DATA N7OL/zZRJYBsjucRyNC8sCh541JZA6dpoM5hQe08SG9lhKDffVvrRHPM2+HVkNwYsch9vShtH8WRppOK0dbjkbHuCz/9NhptvTVV
# DATA m9IWoc1Jn+57NYYIiVy+I11MWxHswM01z6sxT1e4ape8WGrA1WYOXe4tHvDkADqSpT4PRNA0k2a7luUyH0WwHuJRpGu3g80FfsGD
# DATA rhMp5in5IU/9bnE/4DkFMNp84eYg4iqZ/U4LE2k96ICbu4wWjW2YSvvruyWAHzuEv/W7rvLULcCSHa900qwTlYovECE4LizY9844
# DATA NMJKXbZxBIUlzqxyAdiK49jLNPwu5lFgvOaXyYYQ11huRPYWEUZwJkKLbFhRNC/J6/21uwKe3QA2BVfx4dzFF5kOZWJkekY+GCYz
# DATA jM7sbRxJ+GrmFY8AtfUNif1nCOfV8BPxMnngnEw81c4k5/iLwJ/EfK18WHD1XIWLTM4qxwvOc80bg6fDLI784qY4Q5YpZIDsbS9J
# DATA t58oiCrdSEG/YAublXJYhOzhkBxE0RhSKaKoWRaihSTxVpKlQLQ6YKv6CGG7665DYwZlypaSddZTlWalx5+4R4EE629320fBC5Gz
# DATA rA4RdZNP/BXpzh9s3gq3gF5imzqP+ARrKGZHIJgYjdRS3Mv01PmUieL919GoLWQDPUsAX8nfXoEels3WM8N1lCe2iUgFkzeibVgV
# DATA OUP8qAfo6BlqB3RkeQO9h4yGYMKQeR1fE6yYDfUA+4qMN889DZWP7+36alVZw3mBj4FNFTwmAzf2vi6LRdwwVoRxMOYh3ETC3plc
# DATA qHDDbngkx46OKAZim9LMdBKusKYo4IaOKG9YLgYF+sHKWb/HEc3hdTEiWTDj9UXunHleKvDREtucOuJFLy4+alvbERvBBr9bNtkz
# DATA +0OFAprFCsd4mSSwO9hMPsaA2k5WwhwKelvaucTje5InhtKc7x1N+FQQaH7kUWupv+lWp+ZHs1dz0UhBrgWLF47QLZ8Llc/zSlBs
# DATA wdJxHH5q7QyVpfKla2YcE9DPK1waH4oisTby3VUWxyNY8dKEznChptnHMOQN2nX9r2cFfoQFHjvZQoXMcXYFr56FtcVbStz2ZGel
# DATA vX/iPWsG3IkmocqGDNe1HrnMiU9UymOuyLHvmls4cDFM7GGe7eXFW9maoHi8BtFvFrJFQAQtZImGZzYUK6zAT5dM+FqYtE9xneim
# DATA IA1FTXoGSmstx3uPGCUhIn1IbA7BUlqofyQEsTr9NOCCrb5OOIX+HcB4olqlLu2qnHbQnQ5OeudNz7u2id61LQTUzdiHquVjSmrn
# DATA 2Zp0wvp6L3KNQh9S4wlb7JklQBohqIb8WR9OXAZUjG/NWhlJA/CDDKgTlgSGk8iVK6X+LPLhcrXRFcT0A33NROt1h1w/JvgnaaK4
# DATA hErP2uII3HzRtNAqwGjFBn0sy3IxnFy2MBB1KU5y7ZF0Kt6ALM7fuaeHbAU3cHA0ADgvRhb05hlo0hj4ZobKFmio1jwuB77x++Xh
# DATA T0QoH+GEAVW7F6B9GOdGJPHTktBh8Oym6OGfCg5DHsE7uJArWPXLWswAoHoXenznzm2JOa6J4aF2c3rUBKCVIwjGbga1NaH4TY9y
# DATA o2EbaPPr3nTYo9WoL4x7hm0iXZV5uaz5/SnjWcfZ0VyoDqVEEj8JTpZaOhJYqbj7lFG26/YSniJznZbtbl6GN3GPfGA0WyYwDUib
# DATA cnC8JwOrSVweNukmLLE57rDCdELSd+lx8nrY6QTL4aWY0s36hzCcBM8oNUx62tH50tyZOuJVFEc+z1qIcwBMcZ8roSMUS64lPU0w
# DATA WHQeg0QryEfRo5/pB3F74gt2j7VxZ4VaqtkrmOQjRnEA0GcDcJxd4XpxDOICNsm8sczgyv2BbWiCeUfDiHwhgwt9bbgc80ICDlNu
# DATA XDSr0hN8n6tMo/hZwXXSF1EQgawWCidFBu1Xg5OJZ/D3XIac/cf0XsoXKTvq/N63NCZxAV+MvgZgQCQGWDjaZTfLofWgM2Td4MEl
# DATA K7gC+J5XW546OLJUBdNc8R7Mna2wxsk2lTeYD55UJOQtLf3TAE9RC6kngFdnhCTBNTw+Gs1P2AECXnbFZde0j8+y2LXNFrW5d2Ln
# DATA XVtGPHgf7mxu7BmH3Z1HP9xZ5MyLVpR7xoriB40Ezreu/T+0563vBn1VF1ycMkTMNjOn/TVpnVrHtILaP5mf43x1Nz91xc/R0S4N
# DATA UYGoF2in9KYtrePrcviKCVWZ+Z5W5mnSkn2NONdisB+JxjIHR4Whg2srtjTEgDhLZIIrSsNIRakel0Y438IPtdwFVw0bPsRTBhSf
# DATA g9XqKfNbh3MAujtdZ+U63mrGV7rMTe3aZr0y4DutZ1PKV2tdXIpehdfXq7gSXkEjL1ZVAHhSjpmxFj4WM9ZdaMvnQyC2sTeqB5HU
# DATA bZRf3vHWH65xHk9a0XkKfd3Wa6LJ2Y+GNo6tDnYIuFO5bwd50teBPm649CfV7cfhZu2HThY6wUHo+VGuG3Hu8yn+tGjzlG+gkj1S
# DATA NpGle+EdJ7F4IosnM9GLItYf7sqC+fbDT2cuvCmm1JWx2K5HnqUnpF4qioIFJCzGOD6anxBlHs4MOF0TBDpSLi5GP1bCmQJEzLLr
# DATA HFSt90Ln8RbqNsF3fVbXHDLFMQqDcBPD7EHzI0CgpDRCfuMuoAx92Bbp6hpBh5LZf1x2kOkpqdGWEkl9BOK/IKOKzlXVIuxuc6Ov
# DATA 06/W5vZTsEo0avbX3uaTZ3uf2Qebn27t7pWlySkmlXwAAsMsLyCQe44ot741DF1nEwGYNFE+BRVQRsQBNFHYmoU3LGoI6+iZAbiT
# DATA Lw8iICt+fEX82j8A4hU0iReACGSDriUeHlGpaYKLR1gbJGUHr7SwvQCCiEVmXuQwiyjVyplPXXLTIO+pdeB+PRyfzbqJeJLk7UvD
# DATA TpC2N13KTg5pGiXQxtsthGShGy+yYClbmHzpGZq9V0sKaMlhvEVc0X8NnnRoq071JjBa+1Nm/L1SHzrHL0xnpKIV6GBU+6hm3LT4
# DATA G2/UqJmLhNvAL81KjunW4DU5C+TFiMrm6ZLREM/IdJFCofbn5h0RVZFdkK0n0jk0askAMaT3B5E9hqrx0SaKsRwrHDOFyDKmgMEL
# DATA joynWkPkMx1F6UDN4v4ZD1nOqeOMrRHOUYgX4W38UPsS1paGd/KqCHEZEnNPO67bJWeMrk8KIln1QszKbWvudP4p7ZoGNPPPfNvv
# DATA Fbx2x6LtiZV2B7ftLrxMo62RdOcden++xA7unfaDhDI6PPodfT4Z2i4+Z4HDRJ5sOih0EJ3ZuEjBcnnngqh5H4C7xayah4vMOl+r
# DATA 3b2OMBaXZF+cd5FJGaRbR0wkEDYiGS7Y9kp+i5Q/vl7EmlkI/rdFoZ8pHDg5daV5JSuLu+WmfIWPorsYXon0pJkNIxDMesMWonuH
# DATA 9g8Y/j4R0+IBlt5GFi14gthX3XEFn2oQOy99HWWqu1YOO3of5EPjIAsviRvJxTxo2ncyfhC3CUPGKMQyIWH9JhNEUqyhv3tTvOD5
# DATA O2SqWUPFWtgfpKWkgLfhXDViAfYOSrrdlEZLixChbE7YczDObbey8OOmIavpHHGuKhL1y2oDQh52BLPZpQsPR2RjiT4oayDSFxZN
# DATA mxdoavLbcdlUkjtKR2ciezp2QWMtEQlPnGqcLjdFoZoe7BxeF9rFGdmyHREQg0wiiX7pnagz9/K9Swdu05dKvPTlqAjxSUKN3IUt
# DATA HlLYl+AYaBQUL9Y56InN1M7hwxUaoyg370DKOfUDiOI1pELslOr3wQtd4O9K9bSLNHiLtXjvRZOX0KOZ7d3yricFt5I4WCR/R5dE
# DATA f+4EP49CB48LAylI0qKWiI2t2AqdESK9ZUw78jOlEyzfsQHldRhMpZfgNCJ2aHfE7BYA+I7RUdDjJi+qgk16PR72Z2QbWyZ7OTjw
# DATA od7yaDqeuXwO01mrUHXxDagTTLNXVnZcu284H8ra6hlsq1pcPQtrgIGEFRWh6mtbpEDYpa2QiZ3EwkPaoXefQUhQPrVwJPXUBhYG
# DATA aLRhx6a4M1xhZLy7QtpDRxo9x4Si82CRf6Nz5Gvy7Gf2kdLreT0OMKMXHKw08bySbiokrTgjIZ0rheywKpaQESo9C0VweRRMtL2l
# DATA BLBdhSYbn91rpyjUlZVbodUsYUGN0V6MiR1oFHxX8kY6Uq4EmTJZ3rn7esVak/HE6a8aNSdVFtwmWegKvN3zBN7nVS/Ryb1MYnqw
# DATA g1WCiOio+UeKdJHxuYo3dFWe8/5OUaHhxNGUcBu8l8EuBtssmuvC6KhkR4oVv3kFe0wBXeOr4fsmaBU2eKOWUvaWbV4Sk4vun8GO
# DATA 0pm6It5mq6iQg1vSbv9B8j/jVvmacj8vzP8M+VnvrdwN8j+vrH1w54/5n7+J/4VJmc3v2fxq+ZmPUOswS2ZrhiBSTMRsf85PT66Y
# DATA txk07pA19Rki/hSkcR4cgegwS6ZuPrePz0AIh4P4cGNv4/HT73Wfbex9YsQKp8x3xvPMno0uiBm9k/FL9vZEpz5Th0k2vCaZhnXC
# DATA 4Scb21sfb+7uuYzE6FJMr9DY/XiDn97jRxR9aXIU37sT5zPGpDCqdjKQb21/z34D7/0X5sN7dxKds6UebT6jafhwaXcPetTd3nhC
# DATA Lrctm4SJifDSnz19vrO98ThRoKkyGEphEv0TVbED6c7mw82tZ3u2gKvpEKKxziZSydPHj7q7e88/Qstkdv8GqCYpBxxuoAf38b9g
# DATA HBq97NwcjG4+uI8pBwi1CJABOjcJFBSeUjjeA4k2ub/MP+9PzBO8Ijhf5PvLkwf3l6l6jCXZegQeClsfb23ucKASRDRMhshlCMzN
# DATA ILkRkNudDy5f/Ai2xiebnybKHlMWgHt3uMze0+9vbheWur3GpcAIsbm9u/V0e5dsSC3sFcUWHc1m9O+P+Z/Z65f07/ztXB6TrJa1
# DATA 3kp5SLoMR3V4DAw4u4Tdf3TSg3vyLkw2XyvdDdMqjGcmmK0bA0eGoJELASPLwSJFhWd7kz16/uzx1kPciH+2+3S7+/3NzzzjSBoa
# DATA 0oeFlL7jTDAGbTtpN1RaFUaMPDyfRw47As2ZBJwNAu0qIFB2FQSlCHJ1jXUnMjaO/NFAPd0ZHJ1RYAqvU8LnJprHre0fbDzeekSz
# DATA CPc4oqz0jZkeInEBfmqA2uGyRedethcE2xCUVfi1+iEpNbIXLyhAjV6UdOz59u7Gx5vdjd3dzT0iwVnuoblrQq8T9KGknwZ1xwsq
# DATA o+zeMPiuBmLEwrwjzsjdEBoNA+xTUI0bzR8ZtEb7Z7dFB/07dwmxsTedJ4Hc8AVOwgUHBwHa/CXHJE7nClqvlSU/DroB0UzAan86
# DATA mY5+2jt7+9PR2clPgV7sr0K3fnoymdMfORR60Wrdyr8rvaJ8o1uxmH4svfDB73MbMDk7g7iMt7B9wRMKZlVu744I5ddY0QRKLpiX
# DATA SM698r7zllX2HiDH3L1d4Qg8evpkY2s7lYrMEjOqsTXFvOgTWh9YLT7sw/6oBz/N2YdAtuEQfstEFYFWXuWEmu7pM6pRISX3OQ/X
# DATA QOWUIIzCltCs6d7qpXlDuwRYnbZMFAf54WRjWUe6TZKXVpbn+VUnPkmjUaEZIXF7fnDvIcWD2eR467I1tWCnvRpPK+xrhsVw2/o/
# DATA 9ZQPOB1wF+7NgWziCzSozln8xWfDQ5jKGSkHUCn99s7KygKWTRO0+9kTyHD8fd+XN52RoTx7woLG9KJsbD8E8frpjt9oHZTW5PKK
# DATA l2xCCWX7RHGTSc/F0lwTZTkkqszWD3e2yOerYAhu3jpq3pSn74xcct59Nqkz4HvbhQ83H0I/PrtyR8gN4frJLCr3EOp7/nhjh647
# DATA hfkoumydYYpCwR/UdiptjKY9Tg0bHW57tCVe9pY+4gd5lGvbneW0BhKUPp8PXBYQl7SEQALv3vW67f4sPlZE0VyrEVmjRmmsqik3
# DATA 4NQc+j3kcWMnCqeUbEVdnhSX8IB/B36H00KnIZpYZV3zhx17B8Exd6tNJ17yVnNX4U33uN/hFiOlsRtIwv29KPeINJJIQGKPT2xS
# DATA K+lHqR4ZTW+cjVqH9/mTUurWVRrf53aFPgGyAcJsLsUHR/kgcS72TjA7htGM0YHRTQuzl+j1R1vbG0CC8GXKBtlVWWCouVzlYwHZ
# DATA bdA7TWCO27BQLlExK4uB/VbEyz3yYz7d80X5VkK6Rvqdx1tPtvbiDCvS26IcK73j+WC6cHSpTCzkue/6PByNG8EQ9O9TDO/pjhiW
# DATA vE6t2q/sL/7I/rTflAhXNP6Hn2xsf2/zUZzcpSBu2SMx7WAT24TxnhneCAM3rDDQ9oNifauwMkCmN3T5cV8qpx9MnM3mje8jqVsa
# DATA 5hslMXZ/tR1A75p8La4NvABS5ZbupGKhS6lCkgpSSynRtTTm2iharilJFaUVuYowxUvsOnflEOiI5giTYU+J98j+SjJeqXbzxdFb
# DATA BfT5agbEhdsjtvvpI+zPt3qTYKd8ziK+meTisiaoZTM6+XpKvTfpnWMZ5FYMMqdU/l7sc6TLL08ZVuVez5RN6nyytbsLWvb4du91
# DATA V6DeOqbfoarRYc68mHLOBx//ZzoA5Q0q0k2zqPXD3xGLo4Y00Ad/a/UsUsBPA8GJX+kFgfzIU+R/C7ic0QR4c/II/tV5GaD4tHdC
# DATA 6amxDcKBl27Z7BGCIIUoMowZDwYq9j+ty/dyLrMB6HKyvASL2FXTQiDNBlUFCHH4mtGJKb4uKNby00oBt30PQ0f+JmORUXSx+2Hb
# DATA QY7eybSOHzLuMX/2Hvoy7aFrDFZsdV9a0Z1WV++ej+a9t0ktNfBhmMarK6wTfUxoxkgx1nuTC8aGd4Srnk0teInQxUYDrLhANcma
# DATA fcoSRacCfApYuLqBVpoZeOaf9oyL+oyVv7SbsNC+eX8QRmz6b4ODVWmmjAg1fjMTc8W+9OGgYCRYVCFye8p9fEe6fc9Wec0uJQxG
# DATA UD/draEZH4go7mMw2fBE5nrYp0g6NOhxKIGNYiCESQy+pvmPuFbcxj5WduArnJ3xTytZTVkqZn85DWmqPaOuDdpEI1aQMUqetlgN
# DATA baHOzXPc7Ke9t8PTs9OiJC86o0uQzEUmXGqyZjtTIeox63Y6V1fQNagezOrteyv5QZ5fg9jomHXBr6TZ42UqQ44XUAO7CfD1bbNP
# DATA OcTebFRnQb9KD+kDL6b+pE8ohbjd4kwxXpAUYzQlw6TYvuZDVZoRwsMWQOINsCmMkhyZRmV8avjSmNso2Yu3Kyuk4Db9kF0iP0Pi
# DATA nS9AIbr6BBk8yosL1u9fXnrdMYI9jVLZvMiAnVeV6bnqLhCeh5ufgB8AeNkjoCwYpIKe8Mxh2Eo9mFdfKZxRWhHuhTFv8VbESb2z
# DATA cif9Kkk9LrIe+BvPrU2efi2rBi7BIxmTRw3IJUK2aSVN587mP3sOl8tHIKl+b3PXiY8e5tBMdmcARYFebAgZTuZQkpdtcK2X6Mg9
# DATA MfeRUWB2pW1rlJxsTXB14k26lVUaDYrbsG6PH2+hETE25FsKesAEodBQFMj6JgfrBZCwtqVqhqix/14JfwBETsWFgtsEC3pwng+c
# DATA Ooy8CpkZkf0y8oXACWubI+CkdXVEGuS2YnA8uZpG7S/OxnPxAs4taYgOjQvwHyg8yRK6JHDPmsQaKpXblFW4V6w1dTHZ8N3wxSBo
# DATA 5or589lpWYXl319DjtvZ3Ea6oMW41N7h5SM/LjvvMBewRHOjv+bHKP+JfVqWWctUwTaxWBxSkyEcvkyTMF99fxuChpiyGsnK77za
# DATA b5B5Sao/sFvPmk7PR0daEaZ0XZ2ErquajuIbU39HmgtSJOGQUgqHpH67TGmjI4ZZZI+UNlfQZv9wRw/WC6PZ/PTh469dzS2qHwy/
# DATA KVB2i/KXh00XkvDV8cnZ7JUPlVW2XXwLRKBbDlVRdu0iHbQsB9OCvuf2Ibu9rqIKxO8DEoMBN+qSq0VHUmwgResirJJkfJwNYEf1
# DATA YMlnnTrA3cPUtLPc5NvKoxus9AM+OB0eydTqzhTsAjx942lvel5j66d2DlXujzTtTYQeRg/TFv7nDjCSV4O3YmjhdbG1NcIZSaiC
# DATA S7R41Y/yApWjrJ1hV6p/cdrvdHR+6mshE4pizKZHXY8OwKEElW8BaXCUraVfRTRAiC+3WWBsFewBW87uBHmRNCR4E/7+TJsWKLLU
# DATA pKk6JrOXVoHCScN7pM0mLfGqPAoOUYsy2uPj4oz21g4Chl+4Q6ocA/PxnPRzHGCKgLSSwlAagluhSk8o79v+jWqKwe8TIrlSgKKX
# DATA 8mDDm7J+YJTHkjx7TQUy5q0g1194YAr5H3/3tXJAeDsdDoTpzMhYP1W8jTK+q19hLiMZWTx0qbed9AnElyQwF5bSCjfeGJThNOGC
# DATA joosWuIHtdjDvF3ocZYW7vZ2NmPTaHimMJcADRsChmgktEDpIbC9ikuRxQq+BC8+ExY8S0Fx6IQI8+HrgWED5nd3Pq4LnirGdcHe
# DATA q+dFE1jufkSL+S5eWUUWoDTWihsYrahN2pK5sOKGHXVe/L05yuZ7kbhoF6C5Ov1lMdJLBftVgXFRAS4HARBNpl/tUpfHa25CRx2/
# DATA 3fG6Uli6P3wJnviwkSQqBrLD9tbu3qsX1/91OFYkUXbewdki9b8rOGAUrO17dMq44S8P+UCYB+DLQEfQ84nQX8DPvL3QY7aKi0Px
# DATA OXSJgf2el37GDNd+vLiPhwIToJ1LTuG+i9iQ9xqupnyxg7CsD9XYrpRx/F0myB2d1tkEfdjq1PDij9zMNllnXOE7VnjZCVr9mhe/
# DATA mitPQUe/cU+e9zn6iP0QsqDjPPFwZA/A1Yr/qutA3qSaoFBsuoLTg0jIAcm2lzijbhPxKM91/6y+hpBufIWN9WLXGKqeb3sKtCQQ
# DATA 1z3Tpfbdi2MQc1/RRHCv0CvpG+sNpLupd7bf9WtaRT8HHTlpZUWrRYpZUms5mx2+hrtNbLu7nh3VPabGDyQ9vIcVQUAFYXOJIe67
# DATA jlexFoafREE/VttIBWUiDmjW/EcJwxAXEOWum/toCNZW5n2QsJkVtkGrEYwX4hzjgVK5SoEhHDGw51SfTost8tFwVPM6HBvZUga2
# DATA hL2eqivtPJW4klFT97yC0yIynAG68U5OxueIq5bSQLq3cJex0bOeBEwZlqYUDJvYwM3XqyYBmq9I0rpQriLycdok8hNElsTRKoFr
# DATA 8AATTFJ9tGX576taF3GoWRTw8mwwJbxI8SUpABlPs52Pnu9+FvuMeLd6LdtqNKQyoTqho0vNkNZGQC6fBHYmx6Kfzl4fTefRW35M
# DATA YdIgs/iu3/zqMeyMjx5jOpzVKhq6CF7Lu1pUSSID86J+b38ULVY5EvxVFun6mWq60BeCbgcL1DFGQQ5fvpr7jBaAAFpIiYHWnHqp
# DATA roDBnr3NYg5LR4/BtYaHogVmmIPWw0ePH0uejzOAQCS4AwXmc3w2EhQQu6WkCoa4hA3Sm695iD3QSftVUSpP1yFTtAW4DdQj1MZJ
# DATA 3466hFppf6HzR3eiHix4fQbvD/xWEL0FI+87XiWxfhTnnu6H+EfX6HrNW14TfE1/dRNKVNNi3auABGNR6eMLzgDa8KrxS9EbU2yN
# DATA kuStFKZwF0z2vhofrBovqjP0UQEM7bUZC3Y/27XpCoim2V9Pn0HE0u7zZ88uS9aQD4YcnvoRubui5g/4qH3iTCiUfoIdJFHBMoOA
# DATA P4K+8rTX5r3biYa52PKBWli9SWmG074Zm6he2dgDkz7rWnZVZu7KhyxxRhYersLTs/AEJUezsff0ydbDrjEmA7/tPt/e+MHG1mN0
# DATA J9c+Qd/Icat65KJjx8vOihn6Mzp6esNgMfW7W2A4skcxqFIfM3EKlnMWV+qX1ntNPlkNIV1dSGvZcYxXdeExskBPhQyabFkkVKaO
# DATA 2VLMYq+3n9i8JTOnjQLBaRR70g3jFt0K16lrzOXBJ5ZkMJYKYfUp8dI3fFoXFiYUCnQhCaPIpgZXmekl4HVxa7MM/7ZCKV7nPHpj
# DATA 2uuoSsiXkp+j2B9WPhPDgintvEfkfcUQ7o82Hn7/+TMCay0LSefsTZGwnlYBjBE4Ei11QO7Q84ycr9S3kSU6qRoAf2NzzS64I3i3
# DATA A4fTE7iNlN3841wMKle2y+piEzQ456ejAUha3gbqTSEe6LV1non1D1IA+qqRfko0Eu9Bp+A6aFUIDUGR+6Z1CYJiFKkU5FLvOko1
# DATA xDuuCKekHCLDv9bKIfacrvb1RT1WR5gJoSk7iHIt15PaASm9WD0gBfO8uoaAT2ymJRm3s9wp8C7JHMYQbkNduOBwJEvnidQldsMG
# DATA tACjBvTpJnLXexOTTxJbnJJHJmaR1CXky1eqxk0o/hCo8FxsQ0pzweGVU3SrGXiHXXER8Jsbfz4AERJsrg3ITfVGoBUbwqI0codZ
# DATA hxRpW3JJFgq6zoHdqmlPzFMswqEo9wevcU7VN/7LSrdSnmPSh322C+55SgY028NrAjZLXaGXoQsQTZFyawii6aUaivZfWfEje4pW
# DATA Uqlx0lvaBqwkS/o02GqtLRFt11YNHW2X0rNGJHxpYtZOUDJDidu0ZeLPee+3a+9ylC7z0HfI8Cezz9hZxuOh2Zs3bziEDTchkK30
# DATA TsUC8OJqcczCEIP5pX0Bf8sREnlJ0vmg2KB3O6bKOOnLtIE8NXgDf+OB86YQy+y+hxkMajWLImc748OND+iPSx2DZXcT8Wbjxhsg
# DATA H96qrS2aQfuFtrYbfz1v5TQMITt3JoGdWCYCFdIQ3B4L6JmnB5UbhPKYHRzi5g+lL9o5OsvTy6iI5xxIJVKUQeUIq0JRoqaT2kef
# DATA ohLf5t0vo8m9hA38ynSE1CRQQyKkWJJfcrmGmZpQ/1itAx1Ma/hGvaEZKmncqvakigbPep6IfOYbkc9odPSiLHLD7b8oQedslkyp
# DATA s2grcTU/hhMyIl+5wj2rVZJSPDb/mRfXtgBKBY2C4/juYjeTM5+OCdUSgtVQ9MlK4o6cvD+ZvILZjjobCKmEwxlbsbhonpbd1WAP
# DATA DDa+3gUpyT2+RKek6YoCfRrZL5TwcRUOGjX7gxchIfInZwsXr4JAT8UKLxG8yJVvEVLctpqMuwoA7xyV1OipmRm3qfMqN469nQ3Q
# DATA GDzcc9FKBqI8ZRB3lxqSSgtvT/7VQSpi1WcVvuFvzKWrCKOJTxXbcSKi4ywLuR7EpoMoSxGSah9E+du9RRdAdr544rkxlbzjunSr
# DATA qEcWXUQgaJ10WJ13kqHETvTacCds0+N7Dfntlj83hknMVIXlrT8JZVdIT2d0DTXdt/dJd95dWp4T2ixu3ukNzUzHdGCh2p/n1Rd1
# DATA Of2nIjpLZYJImS5J7w5PDLiCikDq6tu5t5KNVbAWEielBwbjEQWD+UfL/3TJN4rH4+Ja8vJNf8XbvjtjLweeHGeWF2edE3HJRCTt
# DATA IPZGJCPVt6F0H6/RTyc2+q00auEBCEXp9DHB+0YwSvkg2NXFY3fbMnG9pq66RhMyLsm3CWFU9TRE3SsURyNTPbdv6/Q37hU6qShQ
# DATA Iz4PJbSokTwyNGaad73dFky8WqISDc9VhpIYgCaB1MFqXEVsMw+f/mBz5zMMKf8Y0Mb3sryMbtnhLj5e8bDilYwXh22dBSTLnnbb
# DATA J8q1JB8vpJalA/4meaMUuGEZjp/EuZiLVUKfTfCmxakETRSYkyVKj6hoI1xpUX/mhcKPNtbR/IYtmR7IdU1bCMOlkEvfhdxBRGlk
# DATA 2Gdq7zr9DiSvhhSSU9qS8KE5J4Hex3oqtq3AZn0XFwgjl+aWDJfk+RBgjCja2pxWzw1HHhbHoVmXjHTU11XinK3O4SqhzqaD7ynW
# DATA y1PTmBiLq4d3sfnDMgiBDECXq1TgFuQbpiCTEaZMkhKp/GBo56eixVmOg0UJv3ToihpgA6+NcdPl3teRg0wQusXNVQ3dSoWPvCMM
# DATA dgxg/IBtgl5kyQ12tzW5S/KKA420ed6Co/Sk5jcKjBL9liWLJVWlQsKq9cgzNBd1zBs7KfXMr0gZZ3vbiIH28ncdQSpcuEocQJmP
# DATA IYKyQd6YlC+vD+dndAYhU/Vti0sFkyFKyjyuUIXoCjPAN2cztNvYzqGOjWVUNCBI/LwK7GPGkbCGvD92EDIceWY5l2YZkrFV8DnU
# DATA DSrE6uhkkGUIHlJ8CMWcG3AAdVHTJshSVA+MHkeFo1RlaRMmwEu4wptOOLWYfcReANw1e+NOBgRY1JHK+iiEAwLFrTEsuTXzHHY8
# DATA g5s7G06Vk3Axl8uYK11Vde3CvyPtNcxKSnHthaDzdLs4F6kNf4eSgS1UJlVowpQ8n1RKX+U7xZ5RkW2I8Raxx0qU824iS8peHbbK
# DATA skiR+78JgAJ8eb6iVTFW2U6Z78LLiprkJPWuQDIYYSOiGPbulQzn0uTC9s4PmPFpgiqknh9oMqGKyLODyzDWQ2+oa2+gapvoSmrH
# DATA BB9IXTMSo0irUIvF5uqdZ21dYv+ylMVThG9ROXzhNVAU+gZZfL17YKPaVzbSr0R4aISf2zde+F9hB0q3Suqej88ExcmbjOtMdQlo
# DATA FCN3j4dH7EY87MOHw+MhRPagKUf9FDQp0/364k3isDtRMsUnqrpOJ+bjuVNkzgYnRq9fr8jvA3rD/F9SMbZ4iHUZKcObWZbZUSyT
# DATA vjJvvJu76VESWuvK8FoafNLD2DLtKIwtF9sPlhMoH+L6RPb/BIct9QIIZdjQTUiURHFKEP+zq6JSgkM+3HkoABz7vVyL8DKElXFB
# DATA C6lf2AENb0Sf2J6Enq8OguvOHX8AAuHhcOsuZPS3NAqQABYC4eW04i8hX9fLk/FhPbsFbrWXDUT+65z0Tg/7PSrWDjPANUwuFx5C
# DATA SlcbYqiAaatriHh1dykvwrVtt7GLdW0b2TYdGC0xj20DKxiQwSKgT08dt3hjXBa1Lg5b2jfDI6We24+doQLfnyrKu6Tvj2eosHqc
# DATA GwkfkarB51obflVHx65nwVSPoiyQWr4SutjPlByZ5D5EAjO5CSXFsYTnXZF4VrT5POkrMSYnd5mZ0mKXwVKkNN7xZY0LNqxqseta
# DATA K7yfJaHZ46+L/RASxSvfrL63ub25s6EMyl/r5eq69w9n51c94lJ5EFkhRVXciG7UQExX9KAwlVGYzpXiK7KqVx/0PSq8aebepbKs
# DATA XNpDqgzSx3oSdJ8BgKiPruvsHQVS8lVUO7FpI7FhaXwVvSakpkrjdPs7QQrFYM2CULFNPuWqyPMSeI5447WFjckQ+bZ5hv603KIZ
# DATA 2DtZw4Ue9bvBuiR9+eXizI0v9tNxEUu6iXCR/Nd6tcyYw+tD0GOvvYXypovXqsrCZNM4S2Qj6IP13vcOfTlf4+/fUW3gqwyCafSu
# DATA HsGkFTguU50el3ND1koFgp6OWBtpCEGEfe3nHwV5cUquUi/p79bG9OUZTvYzelNXsNKdbIsZeO0QtNjAxmtA/kChhkTWsIsZEUZA
# DATA C6/RvKHmCzMwYJ9nLZsIGWtGRPNuTxqrZ82mRmZDzWXnmVUkFH3B0mZpGYXEApPQg5mxatbS73j2mlN2+6zWH5GAkL0c8YSxMDGH
# DATA jVPeGs7RNT6TbVO5g4Y8N9UmMnyYINjkO/oHv5zRhsmT6cXxdQs7Hp1/PsCxUoCcLegz6XjktkMvveybziEA3qTYS1jGiKHmtyjJ
# DATA Sy1zMmyOp3XzCmP5izPozKymdicRxeRUNuzet1sBexHs02iePJHTn4CGN1uNwkmQN0llamznXzzPbs6qzVc4OfJ9z01hvwaOAJDx
# DATA p8Z7HauG0Pd+0Zx4NpPknBjjCf1wxgu9BcpmZTIFj2sNzcxNV8FmziPWsbLI0JVADok6cJFRCWEq9Dde+uP+gFyM99wOIhHM5nCd
# DATA n0YdWgWSb4+rTW+DyjiX0kUlCLAn9WApbWf1qsC0AXhxJXyibpdUXd0urka3K34K2DWQb+d14jkwYX/yh/sfcifaR0ZL2Zqcv+82
# DATA VuB/oPWhf+F/3r9rq6u379z+wDzj56urH3xw909qK9/EBJwhSgU0/yf/Zf4vzBh3cZPVXDfbq42bJLLcbO9f3Bz2b7ZvkoA4BzoD
# DATA R+5m4ybl1oDHX/7rr3721d98+euv/urLX335m6/+6qu//upnX35R+/LXtS//Af76/Vd/Cc/gyZe/w7++/MWXv4ePleCEVfyf8Prv
# DATA vvxbKPyzgq8aNfj3b6CFv//qX0CRL3+Lr6BRKApV/gZbg//7DTz97Vc/h278Nfz7r+BDrhGK//6rfw4vf/nlr1vQPKnCbrYvbprM
# DATA L9CJ+zf6YwKcoFQdD168GN3HP2onIKl1Xry4ORjBfx7cfwXuDw/un4LrCOVVgggZfElaOHpPb/Dw4+PXw8EbBGCCP40mDh+/Gfbn
# DATA ryA352vQjTfpR8PYHJrgGwTka9XV9Wo+nzSRT7zGTx9yLc1dzLY2nJ83n41PhkfnQQMizDUBer32IgMt0PGLbL3GUx4+nJ+fDIJn
# DATA w9OX3hNyymuv18aHP4bll1cjYH5Y+BCAD5rQF/UI4V+aLK65p/HsqE0Q9H+j9no4OyPpeT4Am/znNUqyA9IyAPuAPPcKGNIrUKPN
# DATA iKXOX4GE3QP2WpudogDOlxLMk11DvTo8B/YGQFO9GRpC5mNkrq3a7vysf07fAmwjuIsAfxbMWhAMUTQ/RehJ6jVt9QfPUGeOYtIx
# DATA +qmA99c/OxuCNv01ZJM8Hdxf5kL3yTMIECxxGJArj0YG3T3G38sQXgbGkWV83pq9fonvSDbFsqdQ/TI8/Pbb0xNqVddEqzR7NRjM
# DATA U/XhErSOZrMrfkYWRfMZLwWC9UdFfowl8IIwmD64v8wF4Q86CXhMMEkhbRFSJuHnmlRQ7XBYTqBK6tPnw4nuzbeQDWKhXXiBqyP7
# DATA 4P5yj08btqq+P8QLijccZ0TEavxVgTpGvdcg6wx7zZPeIU/LE5S/4PHwZU82H7ZQUN9TsBrgOaa6VKkZ7B9wbrPldsHYAAe4Js/D
# DATA 4rgFbdkd3I9vxtPPaW2o6DL0RyYVB8wiZh8/NfNzXxJKuamYoFUJv2DKtPpg71UPlnCCsrUNnYMtDn+DzDdqQfWrD+5PoBjg9ONu
# DATA PoVT86oHmhJ0XO43KF/hKzoAmICSXuNqkLiKO3XcqsG3cP0mxzuQ6OG0zfGInY/PcOnwY6PwMkcXWp08uN8fvnb9ZtIwC3cG+NzN
# DATA gwPjL8VHIKyaZg4HcH9GZF+Z6KAWNESOR3041V59VRZtGfqK+5xnOzHt8oAnfe3BU1BwDaFjZxOYJCAtoGKFTo5PcLrXcLof9k6O
# DATA zsjwCVh7dIsY9NiTvEbUvtYH12ikOOhBiDMM62U3BxiLBryU/cEccRHhJgIy8BmeLeg4WpgJIocgk47GIOoPUZnOs36V/WfHu4wb
# DATA 7sH9Y7gS4E6c+CcKdpeeCtQe820D63UZr6A+KPjArL3XFZc+Db/ZIMr+p73TyTrK/a97R+fYodr/93e1K/WfV830ehmJEp4n4eXA
# DATA 9F2zf+T2f+T2i7g9b8trMPn3zOOvx+IXc/j/hBj8e+bvldj71bj7N8LceUfq4VuG/o/nBBHBX8w7gdKDl7XhoBuGbbJaEFok7m74
# DATA px4yyjU9N8zxsYRawthhW5F6RpZIpuBoOCXmS4rAYCJoekikMSx4Rmq5k0FvSkkDwFI6gJ0FQArIgGEQgIcPmSLOhqCHgxEgfZzx
# DATA kKGnz2f4CUlbpn9mBNiC4+hHRh6YhQIBiwPj0cl5q7Y1NzLcEWYnR46PEwdsizTWzjxuRIFeHzkMqSmpi7goTRIL8KzPZoSYVNsd
# DATA DD6HxJMQowZuYcZI8WpwMiGdF3YS8P+PcZVQIAGr8/zcjvAzsBQ5Hi1DA0kHIF3PRlbUPES3KlCA1jYlpRFOKY7jbILSCsqZZhfi
# DATA Hp+RDAMFMFnDGIUkIA8zLNM7OZ8Pj0i6gbENpnP0FXgJQ+ihH4dxosO6QGdx9DmpTslEROpTrzP/8Wf/60zGitpi8i+aHUHAT5/l
# DATA SbVmrdpDXP8a2fcJWwMGdo4jl7rwC+zqa2xicAordWwqJc0tnPXeEGjRyaBBciDmS0FBmed25HoOZ2JOiw3fQAk7IzUKQZCNNXnw
# DATA CHCVWMzDiWQfNnCy66FvXNA13qdcZIZCOHQVTjlSuKMBb/RX4xkvLXovTknE/3wwmLhD3Ts6QtkfdIEz/Juev8SKhojFiBBPNJnA
# DATA PbCeWQu04FTujFYNioMxi1KwwFzaE4WVTrDDrwaGSMD2eYLUZjjnIUDV+rjAjIFujjX4clrNqQR3NBBz0ZoGldmpOKbLi7eQW9Bj
# DATA 6wA1QxgR9PvrM4GpYSALrNB0aCJY+z3sYqv2ERIf9mHAJZkiXwSPJ7NdoR2MFKN3vKVE2r/2Nacas6l0w6koJn9jwv51ZP33IOr7
# DATA QhPI+7cuDsdvQXz5CSbKOaRd2oQnl/jRBUg8EFLWPBzAXXgIav3ZKVT96hLrvQBce9gN7ZV1tJS8nKLqp/26N603mxNI5TvN14/G
# DATA J/AJPwK5LF9H+tVe/WDydnm1de9ujd9gXfk6+rMDyX8DOSN7k/Yh7MDPmzC2/mXvgqsZjuCADOfrmEWgeYZOqiDrDZrjY4DRnbdb
# DATA a2uD08te+xXWc0Fl+ph1hA5JEzb/0ecjOLvttcnbS94kjeFocjZvsB9YA79AXnNBXZS2TMkW/3vRH86ADZ/Da2r6+GTwdh24xctR
# DATA k1wH20cDTG69/mM4ncPj86acL/MY7qcgtCBfbd+5M3m7PmHhoA0zATSzttpaxX/XeQXaq5O3YD+CcOmamr9oopF4gN+LN9MwXvNY
# DATA VnPa6w/B3YJf848G9IDXo/mG+3Tv7so6XKXAZtWejClL93owjW28wMictOwRM7PjnlyobgKZGs3Y8yraDlLVPkmo6DUOhr0OGq8P
# DATA LqKB0vB1BbzFpIo2rAxylf7FGDQ8cBtst+7eNaOROyBsjmMQEGZNkAeHyIHkU/8hbYrgGW+R4KHZMGHZs1M4Fuf+0ws42rhj2reD
# DATA RaVSsPf5tdnLsDSX3A+g1/V9uiIRG4dTeZCrh7iU44M82sN0k26vrqz8V96muwebrmB3YfN59XPsti7u3NYHauOazXbbDCLof0M9
# DATA 5P5Ld9fgaK5LV+lv3sTNmIjAsWvOXoEd9PP2yqVXHcjqBxemcyuXdkLULKx+uAJ1w2YDhVKbJCdgU5d0P7Ln++V02F9/CWSodZtG
# DATA 5h2TlRUu3aIh2W+KiAFV8wHWEp5/XSsE0V4eY34HWP+L0jUyo1ttrd01tfIEQr8GYNrvX+iKAUrTfrJSa92BTy5frTZerTVe3W5M
# DATA hIQ35+MJfP5qlakfN4f3KxSTuaIG5odGfnc6qa+17mDTjXutu6/fNO628EcOFH3ljvRU5iRfPwFJCLYEql2xA/wWSALl8Gg0Wyu3
# DATA 78Kn66e9tzKG1XtHr9alU4djOJ+nMNDb1Om1ap1bZXLauA1dW6OJx66tfriga9CXtbs4nX7b1PJtbhkaqcmsQ423wwr9L+lkXOIE
# DATA m6Hd++Do1SUolBqg5LC7hnKuravzKhukdzYfX/Kd+P9n7917JDnOc8+vkoZss0fs7qn7ZZpD7vAm6ZiUeTiUiIWoP7KqsrpLU5dm
# DATA ZVU3W+MBJPmiY8hYHXgXa8DYc4wD7P5PXehDUxIFHH+Bma/gT7LP874RkZFZl67uqe7pmQlBnK7KyoyMe7zxRsTz25X9Cjqim6ZC
# DATA MF25UkJF3uWEaYdPgubYYJ/uIqKDlB/SuXW1OHCJuxxj/+w0ScZSk8v79UJVLpfqrltx2bas5j7aF++F5mVT87KmeVlZzEuba5US
# DATA KsTScQhziXyCpF8Q64H/aMOrmKFV/j4Sd8i5uVBsp6veHsU6chmv/l2awD8smh53nKVyUGiWj/bpDXpImQa5sT/4LOkd/HhPfDBI
# DATA 9wEb5V6ZpXxAtgdymhm9oot23QLTKSHrEPSQofDJR9gtOZ3YznFP6YQNll2+18M/bu8b+975aJzeKfenEf5b1b9JA5Xwo31YDniN
# DATA pFW6WGvWZEVaq6Mh6N39wSG8ZM6QzK52Y/GGeuHstyrTrH0yVfstea2ZSpxfF1qF58vaRveNwV/Imnopq9Zy9/I6bR6WDikfhY0b
# DATA k5+p6L4Xur+6H0t5UYTOMH8Xso4l93CDssQmJ8wKd6q7qOcolJ3SLkoW3UYWo0f73Xjae+iNLN6o05ChvlgLsdeoz8Pi59gX681R
# DATA fW90fIez/z14UYe9xWTKLft0n+/uj6BE0XvoGwhyBQHxd7/ytDUPT7m937cG2kvb1HLzuY5Otob/qvivQdOqUE5SP3MFID67fHNZ
# DATA Yai7AYaBFHpDTfOd8exI82SnAs1bm5ZVJVFZtNoe7Tu/abGuoxtAsthJuFsiYw1oBrqBn0MrR31+YIj0VXqDXLPFti1XI3/wa5Z4
# DATA HekZzDapo8hM0+PY7iXXSgSf82ifvgVn7VWusl7yTbKYs2gi2rFlX823C7TAytIWKGHppsKHuc5KzT2/n49MnVtTB0zKZPyoLZtR
# DATA em2hqt3R6ZEcy2RvdQeTMulFbYzuICmzM5dGGQn3dft7zsber1ur2TS/inYr1he5xNKu+akrHfCuPVnAMW/J/JjDwcMNzI3CHAU9
# DATA B+ZNcPU99LOkOB+zzdE2Dx1397VQML089IwoF/XSBsOEPgt/H6KA+eAGlSRXNyL3rcJvtOkWG4Q/puT766i0mYGWj2V07A3M5ie4
# DATA HSfjw4cFvwEaSHxY9I6oabumbroCqugkcpqvM63G4qRyRdPsxAXb1rakhbG1YBcUu3A1CEyQkU4K+cidsjfPKtekp9SmkGV00XnT
# DATA w+HUJJ/BPzga9HDs/Ie5BvQnCiKMx7NHaG4PnR/sMzHd/bkR5wfZ+2rnNH0/K1urGnbB7QZV5lO6oR9xbURLuR+PBlALwnI7Kkyc
# DATA 7n7yynuDjt1D//5kPPnkld0R/ki4+TaPvMTGDDj8Uy+bKpvXR+NLeVjwShWdVgV73b4zys1upQmbSdR5zfUgPzpKjCtm4pOFWPWH
# DATA +2VG5wYGYLHKt7JYeq3PqwN1jq/mhpxbQ2Yqm/kn0WNn3urCTHRFddg/xpoDzrScnm9lG5t6lhy7UrfdaC37iZ24a/8100HP6MKT
# DATA 8Iqt4JH8ZAsOXeQwPsbpBPvBn0D7NVAGZuwpmfV0WiZ5cYexyY2jG1XG2Tpb69E+YpA8lJ5cO/A75dt7ZRkbPR+RZzSozQDHH7xX
# DATA crKhmFk6p5Ld/ntctllizfKYG6QXpw/tsLvMltUabTs6V6Ef/W9Yrh3EO56J1kC3duvhSqeD72moNtj3Gq9CvrUYm2RxdJLKoqcx
# DATA ON3VbPLrjMxPV84/C42yypmrn5X5+aRzutSlr5a50YWMMWusro6P//LlU8gqFxvyM8QNs2XBYFg9La/0rY+x7lkp9sHX/bmUXz0r
# DATA BfPZmrGL9aJWlXohebhrrdyV8RG3jLpeZFRvZ4WTm1BU1E1nppr54WHz1G+cXOlElsx/pCNHVXLpPpYlzRTnsHpzCBTsYdmdxaJf
# DATA 0TqWrYlJ4N/c/eYd3fSBD3Gf7SYeY1eTcxll4/yBLIoMlvxio6GnfGxb1Ga4axejig4PtY+lNI354bl8daXO6xXECjBzww7mpw/c
# DATA bKN406NHuRVDu2uLOwTxJ8I+rbGsfXJf3p3bt3Hcef+0uj+ZHt6Ga7J022zw4gaiNyef8cZSVIKPEv+XZV/W+Eg3AOK7XIy0I8u+
# DATA T+W5coWfsXQvO5i+US1Ve7U2Nz5iUZayJ7Jb6P1yIyq3j6qVk9a3K7WTcukI/7a+XW78OPdwv9Kv9qv6MKOYXxVNMUImT5/IFiby
# DATA mMxLCiZDs79Nbsw2Y6Hids74i+yby3bXmc1P7qq/6Hwn29Hj9gAkPVkLP3Mb8LwsaZeiWq0eVdu1qFIvDaulSlRuVfeqpWZUrlXz
# DATA GdNr9DpJaTFXm9Wo2qp+v9xsDCuV8l67HlXKeLzUOsHf9xh0vVTJB5X0+2XJY5kuPJD0f6NWr5fqSXZxzxV9deGlDLVVPqlVyqPS
# DATA XqVc4yv32m2JjIlIVNZacck3VCpwtdTKJ+VKdVgul6N66/uVduvH79eq7ahaRvWptIblUnOv1vx+pdHKJ6/VbSdxvBBks45caR/B
# DATA Lz/aa5Tw/xN+rOFytdY6KpdxuV7H/0/wsRDzTqNTqvWXxby2sqaa7YuoqHd4QvGh8QTfMTX8QOb3d0xjObBT2zvfaNQbnSovOO8T
# DATA HpH/HTiDZvFK5c43knJST5oHxsd25xv1dgNn0Q7UwrjzjU6/2+ryCXE74+deo1rpHejy/p1PXrmfHE6S6HvfwXTho/gItufuPdk+
# DATA lqIr3MOOmwGftV3aRreze9rnbkuYTFmXfketyaiSdzq31BBwt7vRyMxvvpWgTQ/iXQ26sDR3UHSE0Tjbbe7X4AhrqiNMAjY75TaZ
# DATA 3q/1b2Gmmg+x6Cj3zTxTMIsPWB96fpzI3XWcsyrV5JQbOP50B9xJ9PACywPZWoB6AAtmkTqtShczbiK6aIsbMfJegdJKYzaX2t2F
# DATA pJ1n3BnP3kIdE7PhKi2VR4tt/Uds6p+8wt176CRAoZKd5GPZABn9KYXLoruvuy2Q+5/Ok+nZfdkXgKPW2GOQ3etuvjedxmf7/elk
# DATA tLP8uXvDIR71njV7+f4iOaPIo32GLXyf2wERW5lbQsztk1fu+BEcYVPg9CxSwNn78fGOBOqo5CKcjIPSOKGMXbes3LeihxQOwL8a
# DATA gAryy56y+xoJsq+/g6ze8SL1KrXObh04frFwXPBSKPtEb0Q7Got9yIbxZbdwyVxBUHrljheBOxGPfqqmgcj6H0SPeOS5e4RYmTdc
# DATA JEQ+/shPtRzO12QbKO1D+3iqj9sfDkxe5NKfrkj/rsabtQRCGv0zC8hy2cItNkvS0uch8cVIxmc7nDzfckWRUAr3T3c+eeUb6vn9
# DATA 5BUETdGiZEgY7D7vNqczcCO/HRSCPJqcrgxTjdELhzmej3YGvVtZar47H8FNtSNhfkJ5Qfy6b3Mz92jPbCLdUVk4Bq66GHjTJ6/w
# DATA 620058H4wB5z0TMur2Sxn08Z/e99+N6+7rj8Szkegu9UgYvepBbfDxgOtMQeMuBHLAx9NPYbkj79zjAR3Y1PXoklG+J97v6j9s10
# DATA yG82vmxNiDEvdXH0BTJPB9x6+hE2YsOvsAOFKLRxRgpaLzAqskghHBLmYb+arNCocH3DlgJnE3y5n0+TMTc07/THTDjLhg+IoN6I
# DATA giHvnCDS7xnNFoSRzjujAQoSUgQnUmyv4zH5uE/1Gfx9Wzdm7ZiiloAwHcdU6PvkhGAbFyQAov6YNzwyUf1TRu8HeuACe51/iEju
# DATA 48F3Ysh2mc2f8iJs74jSWEXtpHdBhPiV8YE0q77xT7QHHKTyd0duwBvtcz/4oS0l5D93x1MB9JaGr9fPRDNT7sfCd3c4x0keE42s
# DATA Q8SveJ/bJDe7Z0X0WcLe1jdG7b402p0z6oK6Z/KVn+98AxXzviYHHYx+5nmjRwc2qjvZ40vKRuoL32eTs42ssp83yA4kQO+CUY2p
# DATA 7c4JY0FK8d1o6e13oh/s78tnbEtecocrKFjAKZMp8ZDu1UuMRjqXRezdsmdctrp96PPjnt1MntvAb/L9TbPtffke9wN9RsOSLe2p
# DATA 2c7OM6EwKCApJS38kf6Xr95uwStfxyefZRVcbkltseEnlynu4dVFqA+jDF0oLEQGsmADfPLKsp18frTkd42YfNQISDFo8Fl90N9t
# DATA T6zfllVROXnj11FjgmRqvJ79si7ad0xcPqEU6Ai2h9Y2F4VVNWdFftoImNpjv8K+Gx9iMkjTJxIzPnLvxcVCLbOtZUW9OnAHKpbX
# DATA LFabrN6YumPzh+aqG6Hlm+nJ9QaM+phbiTEmt9jvxe5em+Z3VBPVZb9ksighS8hvaC5Gf/VXiDUrBPqvEZTZZpP3JjiC8BYyb8dl
# DATA MRpCKiJu9pW5p2ElMeFSr3liAveVDiKvQTBT85UOF/yqIeKNFAHCdb/TzMcmq4mSFkBM/jzasVG7e9fGhJGSgFwVcPl2965JCusv
# DATA b9FlPbz5TyQK2tzk4y1Ny6uvakEZY4crhzb75Utm7vDbLb0jC1bzg71jKRuRjOKRliFvcIHob7fMPYXhQ8OSWioxTFIZOFDytkSX
# DATA NEZpR2yLXqVgclw5rm3AuYfwIsbRVFNksg3kVr7G8UZjcezcuvu62IyfvPKuOxTGZvLqDs2+T17Rpof0f1O/yxxQmvts8i631e1U
# DATA br3KBP+vX+McKwJ+286S4TkRV2sEcYAyZiyvagBy2AwB4KHl74HxdDt/a/ausrzr3//Je9BGaIPnuiNt3DoDzA5khoPZ4WD2eQez
# DATA w4HsF/pAdpTbbmzOQd/og9rOcyY/504ADr3j2/ePRXWPIxuW0bHWZk9vZ7fLtmI5J3ezznM/L6cazxNu8R2lEn/1OL/+GnraYjO0
# DATA i2SMhlupaOl6l7eCpxfioXzLH1QvLl5pk8amo4GOZDGhAzYaxo8NMZni2peYqbAHCgf/vWfki6RDMuD4dSlaCLmLHgzKi/bQdHbG
# DATA TcXu+WPVDQBVQE7E2hoVmQ0XmBbKceR5B+NaRK9uxDkIwvxU4iG7lLAuvB/9Jc7Cyjnfvpzdx0PmML9UVrgncYknc2N6QLkNQYBP
# DATA vBtvJqsBAY2NbsCGyjtRwcdtdQTkPLFEG9YCjOxDnktzMjx/wWPOrHA83S1kiOiDuXP3wmkbG/UjfQfOJafzY5oNOONMW0p+TMWk
# DATA guwAYRLog2mpmWYDc3kiEgB9uOYG7IiLaggv5mFbF0Kw3oL1dp71lq9hQV8n6Otc1GxbaSBele7OfW5h8+Qg+Br6Nimc5xR4np3G
# DATA 27rhkrv7Il+uLmfJyfqH2B9cFDFbcuw1KWx2QmrHik/AZrLxAu6Mbr2mPlHbAMeyHsVC0tDcc667yq6IV0y2f+zXZROR1cJG8mVD
# DATA FC9isZuf62YzSXIsu4/2tWe/LXEsRFW9EK468NsGEbVPuXi6Cy6a1f3GFqOpnhH8bL00cuE1dbSaSNl7XKTcQ69NpMPPIlfhm18v
# DATA 40Tla7cnxios3lM399TX3FMumZvwIbvrtkYrS4qx1W1umlUwPJg1g5kveQSzQZ4QQ2I6wntlT7BJp1kN5ehlq2Z2SXsegCmkbWKc
# DATA nmkO3NYgOH8yuaXrtH4o2SW7Q81ded0zOGNOyLwOwJemEqNRmz0Ws0T4xRmU72MwRP+sRqP1Wnvtn2MsXJts+WIouoF2MFU7cj+6
# DATA 14NwDR1jxixI7fCZ2ZDRe1xDMaqenAi4kXZO+XV19IpRqoY4ehy+kbsw8LZj7AqQH+dchsWgPpha4/97aaLKOypio7o/g84AWaxS
# DATA 9VZEytZ5LtimEgWYJTQsxJRmT8R5DVQgMC1Eksba+VmVK7HXhxTQ93o5joGdRPQyJdOkg9cikdJ48a1mfwAMhnMwnM8znAsGUrCc
# DATA g+W83hy+AYqVH+Ft0jhS1cyLe6Y1ZGZzQbORg4vTeRNFxAcJ1u+4sVH57DnpRWWLTfoctyZGAjJTSlQ9xKKRXPDPcruiloLZsvja
# DATA UVX056yQs23siHFVXWZOpJIWDPcpUW8x1uiKGDYUjrj9izJ90hekEN07xc/Alcx0uJS83o+McUFJS8TuhOMu+xl4l9gxSJ578pXq
# DATA s5Lk5Ac9nEuVkWvK4WroRjqXIj9p74lTLsbhjpRCmqfosbKUceTdkymDbogWZCo2zMl2MVo6TOIhbLHU9mrAj9GPdl9KSZKpp3wQ
# DATA wlhExelGhOl0qHMnNWKsv2wygtU4M+qCMa2CB5FVClmTzrfjM+mJ1yeUZaiuSpaxTeN943/sJyD/IK59kfbD7I6GGgUOuYeR+xBQ
# DATA rWa6BUM4yviFTZG/iAkI3NmZlCg5hQxQLCth09IxiKpoE+Isus78TCv12Yz1mZtE1yTyQ1CNFhOoZkWuCi8KqrqqDitV/JanVIVn
# DATA JRuyCcqoM02WGbEs0l1rR5IUh63HPHunA53aqUZMErX3Q+q/9JCJsAvF9mPyaefNYUzIEw/U42pdygI7Y+0e6TvVnrRTaSt12h9M
# DATA R7I4smxuK4n6CHmj83Gyfo95jBRmklNbRwty1nO2+J2q/1rvR35IdYQpYKbncaq2sPROOPJrxD3RuwrsQUxpg/x2PmQ0ngdiHnNq
# DATA AMMXJY2NzQN2G/FUdLpGRnlS1E+1QyFfSt3GsBB43UwpVqb2L8aTU62fbCVoIuwjKdhqE/z2RMKfcV8lc1vbIhJ0TFeCdI0ytqld
# DATA 4vkV2PhRytzSMBg6SNdUpgvgMqMhR7CRkGGaQhQ5D0hzR0a8oCCb64ZlijA+K6rJuvmELyvr2flqM7+A1v6jR7uOoTM7JOR3euYT
# DATA dP4/4Gp+C5DNvz7+wjByvgDc5g+PP3/yy+jxb8i0wQ8/wX+/XETn/Hf88CVu+pL3C/zmD09+8fiLCF9+5SA6wPKYy/KVoJ2fPfkF
# DATA mDp/g+fwDG8jPedrvOl3gvH5O/ygTJ3fgbLzcxuZP+KW3yqoh7CdwNJ5DmYz7JR5fAkdTgd/ZjnR7MNkgnBw1MKaYJBt/gw6zTI+
# DATA D6VHTLRvSI8Gx+gthp43wnaOXEU8TjKfQTYXwhFSMz7hpVbmdy1Uh8uJJjzTUgJaJz+/sT3IdYN1lpXM1eF1sqrjbqVJl10uPjBU
# DATA vWl393v6XUb0LRN2ZFwzw/rEbG7lYBoAOxsW2/YRO1x7T8T6ZOHsZi5GMX6Ze3TIpEmSM0yPMJ5IPorcPpzDZ2lxt7JFczIIdyhl
# DATA MFvg65xf/VY7NJe0rGeF2Tk/GYGzEyyBq7AELHDnkgbAS+LcvLbB/0rG/o2G/ouO/Ncz8Gv1XMyHjMFz81rXVcB4vBwQFE/+1UvS
# DATA uwjywOtw9MM4e01hQSGHLzXgm0SzJjV5A7eESmBH0yN4z0YSih4wkQzaFMFjiixbiERHPBS8zJwrtVRJnzG3Z8Y/q8fk+vHJhKOC
# DATA Yc3YGPMFCjeR4RQPWovBnKs7yOwFJRbR90Mz4jQez3y3GDg0gbETGDuBsXOVjJ1NR5WNpjmbWsnXbPJfxuLfhsEfaDuBthNoO4G2
# DATA E2g7gbYTaDuBthNoO4G2E2g7gbYTaDuBthNoO4G2E2g7gbYTaDuBthNoO4G2E2g7gbYTaDuBthNoO4G2c5NoO5V6fFnaTrNf73ef
# DATA I9rO4trzRswdyV2Te9yVGcm7Go2cQlq9Vsj1WqOV5+YkSatvwEY83IjodSXQakNkQLoSakWDEamMcq2Rh/hUkeFL0EjNWlQD8YZ0
# DATA m3K9PcSqTFRpFKg9jXK93uosknJq1ahWbn+/3K4d1QD9qdRH5WY5Kn2/XKoe1Zon1XI+Ct1Kr9bpLElEvVXKElGutF0iqvkAKu1K
# DATA r75I7EHGRrVm5cjkokfPcQ8s0HMal6DnSI316Dmo/Dl6Tr3Wii9Dz6ljYbSc0XMalUa52XP0nG6r0++1M3pOo1Evt66enmPq+J5U
# DATA YzcuVJWgY4fb3E3LHFVVGUd223BUtcSSyq0xwf98sDFpp/g24+D2XVtqYpi7eLRgO7gdP8RF3I6ZaLacscoyPpCdHFAJnJxitY/e
# DATA jVJkSzIH6JF2vfgK63Z3pnlT109yuV64KbdWpsN5AYZzsGI/wOJoZShJyzy1um67JmTT1ZihzTaUrGbUXPzOd6WaPmM1xSdX2ufY
# DATA iLnM8wvTJMZOXmiFBMpOoOwEyk6g7ATKTqDsBMpOoOwEyk6g7ATKTqDsvFyUnUFf7Teue7DGP/S/ad25a0ZMM3Dpb7tSF28dPPIw
# DATA PQ8135gZdyUYnjpywYBvI/gdgHEW32Eq9YEdUMxLFm/MbjEHNHCX2LkHBhL0XR7j0pYvpjxOOPF0jn1rMUr70f9uzsB7h9Lk4BnL
# DATA GhXKRWHP3oAf3lg34m8pK5zN7JIqi1P7s89mWZrRO2KV2Dt555KB7tKkQCe6hXM+4Qh6OIK+8RH0/IGwcBY9nEVfPDW4Um/zJpxR
# DATA L9TxXGvxxWnE8ycCtKzMaaaWYoRvsfMA+nE+ukVORFPZkuQiGWlSdGd6TtgqqchWusJp2U3PoEsSRJ+RY7mI8xlJULyKLtRj1ePr
# DATA iOwi47fkMKjZZbWoX29sV1ZB+WTU4I1wuP0x0zN3V2S7LeU/EwnHRW+Qelm9WuXdGcQija6f8xrv3h2u+/SfWlBop0XJw53s0PQ+
# DATA EXddJehuulQJ61vm8+q79Xi9qNzJp9V3Sp9rZGa7yer7tN+W9MunNaLyetDUyrmrHeqruXOIWaPlnqsJ9J/7sq7ZL/TWS1dn5wH6
# DATA yeZ5Mc8KYpvi1ne9gFrVUvPgB+Xt//FP/9WloxhxL/+PRaKUfQ42G2X6q2YpUfakTeeUSKCNNhEphjGV4EWLmmqlA9RCgTLFx9hr
# DATA MhV9XXTMbH2YxI5nevyfeqwz6h9ZHVrRqpbFDysye4rKbQ6LG5+X3zKzk8+2aWQHq53jjJdNUlzO2KOXuCC+YKkpuNcDARRVWy9U
# DATA RFlFvWgB/e3/WF1AttJr8XyHxYCKnNoC+ugUSptQ9kSu2lN+qTFB0CfNx/REYkg6xqF4jPI0ciBgoIIUSIMIDlDYAP78I6POr/uH
# DATA TTklVt3ClNbTl4pLwbWVi+sWLlos//DfVxeL6WK0VFQOFGehMBlxLWdsJsJ6WaY5HdF0FV1l/QRlATasnpoOquDbRx8+OTVFlLcj
# DATA RZpdzOLcOOhdhlYDjOinLyU/RddWUFm/fOEe7perS8r28VpUH8dYBZDdXVkXd8prCsfpnVALGyVziIKR9Qv2dYkO9+OeSmkkoh5L
# DATA nWksYKeqtudmA51EyB2DmWpycHes/7NQJ56+fLJkXFvpPM0I9H//ZvMR6C0OsslUhwRPB3wkdjXiBTUVtbSlScVDUS+Po9Ec488Q
# DATA Gwe4qZjyyczo6PtqPJoBBiYSGQbabFjiT18Sueg+D03lHzdtKvcnfYjbs9rHLJ2sW+MY30EWjahlQ82YLkYeTg5EETru/Sjm/hxT
# DATA 41MW1lTs8QG2ofC8AXOKKhWw1OFpULUaqiCKsIoWoFWE3kJTySXjUgWUNwLVo+kbge6KZvfrEMYxvkerKSSzD+MTnEyVysgBeiKd
# DATA uC1YI/zzNOygl0PcJcC5gyvtEq604Dl7STxnF+V13wh1x9z+y/XYbp1zYyCdcasmLMpDcWqtJHffUBXI50g07TxtaH/f41VQvBdb
# DATA ydZZ3ktlRFcRvRdTbm5z6tjqfOEkaD8qO0lscSbtqu9I1SDhv7COi8zJZKh9xiE8IpTbyfxlBb0LuUfFl1IWEMFwZ4QmIS1qYS+p
# DATA NUafW+pkpqd5KS3w79LTNT4kNFAB46rb46TAPWVBC74xmll3nJwozepMVNRXEo3EZwKLdaalxXkPre+IG3Gpt3mSqw+6mU0zS7ar
# DATA UhN1nDV41S60ucUc3n+ZjEc/iGA+BvNxY/PRr2thHTaswz6l1bjSSL2addj3lfvpK0VnxMNnQ6q4Dkq47P1h9ZJjg7llTvNThtc2
# DATA ty6sF2YLSdny2Kq1RX95w1+tWXV/wdFeWEpY9VTO/Zvzaa96ouimLLpZVz1X9J4VvYIrV05zpSCbrBhTVqceTnGxPuhC0xuvWflK
# DATA UyzmXvLLdc+pssTNOVNLOi8ugvOQueXv+RZVZLn36NR9m0pdZvbVG1DEZVPB6CzXgJ5fhDgXmmZCQj1mT58aS3Uy9N8CAQsznuiM
# DATA U0zwxM6kHEQS7cetVs3FVEBoeIbPvW07EvYt/vAcGYEQmQA4k9089TEtce17dN2xp65l2VeOmFC4mws05onbk8WCy+aNy53GWV3L
# DATA 9haS42n7KJR0oYTPZ4C/OFayBwcUKaTJKMcG/K8G4vc1EHxfP/49YHy/FCwfvgmW72uy/v4AZh+gfIt0wP/x+I9C/Pu1ufvLx19F
# DATA Agr8FbB//wdQfp+DDPgFPmugXxmE4FcAEuIafgPoL8IXEgkVBEgyIeOgzxFYKNzAPwYY4PNg9ef67j5OlHV0Eo0z6KidBgLAXn3U
# DATA p3xEh5JdFgOCjo+rsvcMVnfSEeaB6Z47ttOyfTY2bPE1bEISHoyMrvpPcKjueC0C8B6lLqLePOVmF7TnAADM2fu2l7hu/t9isVwd
# DATA /U8sLCGsZLfm6luRZ347OUuOBwmsDXv/O+ZCRJUhIrQn0y1jAEU9TJDQ85mM/+aMFppYIAFuWoTbRwGir+EiONo8Tn2w0xEYvECc
# DATA uV1uOvmMGjqJnF1WU54GK2shOjcshMP9MRfpf/0xNZtP7N4TW9HUpQpLXBg3nMZBbGEBC7h5tVxt6yw0vGcFB9w8MQESGCyE7VkI
# DATA Fg14KcPg5XACXptRcAU2wUYmwYUtgus1CLSKFrPDmQE3plVdBRLQS7VZ/loRRQsXE/fFgzNs9Ix789hA/9Js9YEyhvk1NkEN5hcl
# DATA znTTJ5fmT8T1xLU2kUVMj5MuR35nim0EB3TjuihzI8Gp7qNDBvaJL5MKCJ7OHiun9LOoQ9h0BuuKx2djtRzooxMCnomDYasx+VhU
# DATA 7GIhkmupprSN+aaLhBJZudFlH7hvCQFyekE37d2f0wzBCsvhERy+KKaZnmGXF6cBIxgwggEjeIUYwY2HoY0mSRc1qK91jnCZKcI2
# DATA ZwiBKhiogoEqGKiCgSoYqIKBKhiogoEqGKiCgSoYqIKBKhiogoEqGKiCgSoYqIKBKhiogoEqGKiCgSoYqIKBKhiogoEqGKiCN4Yq
# DATA mDSTXr98SapguVVJavFzRBUsrkBvxBTMw/PaNQ+e1yw5eF4zn6+9blLr9ZfQ9xoVn75Xy+h7jfbKvM0KZlQutaJKuRmVy7Wo1Yza
# DATA 9b1yvRKVa2WUF65WmlGrVcDyNRvtVqe1DMuXi7Lsw1yML17oIQ/LTRffeh4wWUoa3eaS5yuVSvZ8tZQhE1ubPV/VV5r8qley/Nrs
# DATA +Vrdi3/Vy+8N319vecjHWrV50feXG355l7P4VzeMv19ftGzl8dpmjzeafvJ92OOG2a+PmOQ32hd9fz73Shu8/iKQSG0kFhKpfZkH
# DATA iew2416znIdEukccJLJSqnbq7RwkstKpNRv1DBLZLfVKvb6DRNa6jVarlkEi++Veo9W/ckjkmP35HjYlZusceoTyJNnCukPFc3VY
# DATA m0vsB/daaxHmTB99GWYznNYv2cNiMtwPZp/aRXn73gvFv9NaOZsRK3MRtYsehouoJWjvMVnycNNc2294VMPIzxZzW2R3teTzxs5a
# DATA uU8+52gtAB3X7FAw+xE0Hdj+jy2CyR2KXq6mNLp82C0kd43pVyzk3bXlJc4UV2RqDy5UEzWfKpvklIQQKJCBAhkokIECGSiQgQIZ
# DATA KJCBAhkokIECGSiQgQL5klEgFyGOOAF8l6YeenWeMUOSb+tXe5KFmWCQi+/7igJsVa/iadSFd7khcqd8C7jDf/+nfSEe3luqMyDP
# DATA 7Gj4UCKQwwZ8I4K55cKpMJz/9bmG8xZbvBxfGsXjeT8WnX491aXnEdGcj/XoGw9VxYpcwKmr7kwOf8IcSDG05QiJuTM64fR9OH1/
# DATA zun7JUe4wln8cBb/ac7ir9TjvNIz+qqIOJGDyNlxbx1W3nD6nM9ePuY6tDp1tKOMqotCXw7IGqtzZzS6ZSiJtoWOxQGSCfrZIFy3
# DATA 5i44RctmPa8kia0Luu5VMqqTsgpk9Ca530Z+Xc1TdIOyX1UuGm8vEBd1/5qLfaW+LPIVL+qtXMRL+/XVUXfjvR91e9HUo51ecgid
# DATA yPS8FHhhuRT411wKGkuzv+rnfrmyJvNXKnTaVsIarR3E86rO6Y24wkPEnVNtzfaIe87s47xptrzJ4FUDHlkHojRZVjdFZF/l87W4
# DATA EyxgSFeiTyqe0VWJLAy5uXOmKMdcv2R1B0S/woaGfgRGoDEQOd87VrMBCzLoTuUxagiLpMYpNAVk4NHilLE/tcIah3Ns28KIlIg0
# DATA uBG2+BQdHMwvHq03oiBLYrSBgOeLd2C9MCoGyzpY1udY1gWjKVjVwarOWdWr2Uo3Sfkq3wpil19O/Op75O85tSOuYmdaR6InQ5f4
# DATA rtNvUnRxMsL+AZGggRaOpauI8S66OQk9c6eJkFnBuDF7NjgqJcdcxoffQ+pP0aLOExwXxK7cfRj63x0Y6SNo7w9+PHGSN0bBH2I9
# DATA cZ98nWQKo0gkmFyppMeTTCFdJIpENMrMIsBWP5ORF/tREoryyGwCdt+ucjJUiof3YrTGwDqgCSGdVYrc4iqCUQPnVoUVU4acbdNL
# DATA bNzfozBPvgPk1gmj2kMeZNYhOpsIfmIxbFCvoLgzGE9Yh/CMxexaQ2AMv6AYkrKkwgwy/Sh0jObTxPSwxgTSKjCSl3mg0GXGxNK0
# DATA /YUPRoACkk3hhzzRrOWm1So3ZxtwQZbqH4NMrMhxF1TCa3hm1PKlx08faE3Lxg27KVLlX1PRf+1Tql0SYRVJBXoquLBIzoIRt83s
# DATA naXrEvWBynlpq0jOjGQWR+rjkXRhmkZVBVP52U5WHuIAzIzTeOYEw7LxCHmBCos06oTT6Ckhy7jLdcj9JVKVeYRm6lfos5S+cYnN
# DATA ZwhgBuNw0CMNdj96eyJNksOfUyajCJwxGPvs/KZebBYISGJZnav76uLSiU1hzz0Ffbee4pik7ooOEmd6wYrsm8lZ/nn5MT/1sotT
# DATA uWlVSaZApj/L+jIhFmjNzaD2Rmb/qd5XduQJbKgy6PC8qQLv92y776zIECq4nt5gpP3Pdt/AbYqvf9eOHUwT/CTdwXC7b5E93O/Y
# DATA FmSX0PwedLvvqyvAop+4PUNoeGJLjtHa8u+6PR9eGYP2xZtfBRJtmFptLhkcJlIv/ETqoujZmyUh7Pb0XgXDtJjZWyeYLlE6Pp9f
# DATA OswRFFQDWNyQeV3hNXjdm6Wj/DxKiG6IW4hyG8utEZ7JrWq+uMnG/sLkOJv27kaHVGjO5jSchUUxJ8DcauXmodismvj6sarayklT
# DATA OivMSjNvQsGTYO1vFdDN1VpYLyfJ+ULSrJPY02VBDhuVwZIS/WCaiEc9p4YNpeDUsgpfItMtI1x1oCI8zeGt/gUUKVCnAKn6g2FQ
# DATA /VYwV58/+S+Cq/q36MnfEjP1+FeLcKt/Jq1KgFTkWP3kyT9Ej3/95BdAUX0BTtVXj7/cjR7/T9zye3z/Gb9Hj792oZGatRp49TNy
# DATA rfBvYFo9DyRb1GE+T2cDKphIYMeCe9YhAtbWQEaCHl0TlCs3nRPnZOrSGIvTQvqlvgHz9PTShH2c7q9VRh56jlQ8XWsRVm9yAy3b
# DATA ScLOIgCsfANUO4HrplcVS+Tq2FWUhO4V3rsUWSVVzN34tlS4q4FVYdQ7Npt+WUu5SXjSi89kHyHqB3ycAVh1TrltnVP1JpuBlAD8
# DATA qTwrKor1PI7XF8C2nr6MYLtTy8Ssgnhb8Ox6P8XysWsEkG56o8koQJ+KNQmG6JZTTL84wJbX6VxzOBrNU+3P1Aw7U6p3d3CcLFCs
# DATA Nqmpq+2ZQtN7VvSqTRIRuFXBCri0FWAxVZcY/F8Kz9M1DfxbH/c3GvY3HfWva9DXyphPvRvkn1VjuQr6VD6J8IgNj2mdwPAggtlF
# DATA Lkvw9OhsdjTiiqwm/Y4OtRR65wmXmXwgWprZoquj6DBJM8KuuX58gnEytdkxVWkz2XrANdnpXLQUEX9sX0jSTdhTZncEPUwJl6gT
# DATA OdOlA7HEfsVgri4OzyAQPJGMBamaEHts/72ceSH7AO0mCoMCkpeIgAJRU/g/91TQzrNr5BAQoDxUV0hdATAVAFMBMHV1gKnzxpGN
# DATA 5jKbm7rXaLVfxmjfjs0eSFKBJBVIUoEkFUhSgSQVSFKBJBVIUoEkFUhSgSQVSFKBJBVIUoEkFUhSgSQVSFKBJBVIUoEkFUhSgSQV
# DATA SFKBJBVIUoEkdWNIUo1qrVFpXpIk1e/3673uc0SSyq88b8SR8jOl0oiqzdane7W9cqsVleu1vUoJGKc6ME74f60d4Ws+h7pJq1Ot
# DATA L/KgQH2qkPpUxRbc1mivXMH/a+ZrAQSFTC51O8tAUOW2Boz0DzBwW/RR1UMvVesNr+gNB0mhRHlwFWAvST1ZiGitWY4qLSS7HpWr
# DATA lVG1tVeu1c23hXgmnU5/aTyri/WrVI9q9fpRo1R+v1yrRLVW+ahu9eI8Bla9VkmWBblYYxuAaVWq5e+3ayM4fup7+H+5NargNSiW
# DATA Fj/vVVr4svhD4aWtVqNa6a556UVQR9pCLOpIG5uHOuqUmuVKL4866sv/fNQRvsb9Ug51BHZRv1POUEfNDrIqdqijXtytt+sZ6qhV
# DATA q5fK9StHHckOkz0xPXyWkIlsfvZZ5kgY6b9o5v5kwGca6cxgHeRHRq7szRvQh3JOuIZzwunS2yKgyAt70SEvI6xum8NDyYNN4UTW
# DATA 0qgUA4guMF6veWz94L0SQuSVoO8LjNSEXp2eQuE2WapNU7T5/FmdnEASCiShQBIKJKFAEgokoUASCiShQBIKJKFAEgokoZeeJNQ3
# DATA HCE5eoUE757e7X9TLx2d9XT1kLAfGDe7qfspjcWilKtn7uoZJGLtZUsfepfhCkGoD0BQdCh8oI8RQ714mgcRmd/vI3j5OV3683fG
# DATA FEWisYD3yX1nS+/7aDKD+00OY8hd78Ojsy9+g53+q6evpq+emZt9zlB2kiUclQ5HpfNHpb1zTeHAdDgwvVrK7wYcpOaZ1H5WzXFI
# DATA MubvOXnzmSifaH1mCTiJcNabXf5M2bwhlvfXn/UdDT6T48fYTjjp2/PH1Bl3DRXjL7eiYM03fQptc4yI0zMmBec2JX32uCUUr+fH
# DATA 7FSTnmnRg9SRj2DZGLDRFAMeayfl9LBmzEWcCSYPqShhK8ikO4Wb44DaMIOxnMdO3aHqPp29J3J+92O6cHMKJlPRdFcFbRzLncgT
# DATA XWBJeGJbBtd1Ctpv0YaYnuk+ukiGqCxpfYqsUwWQQUqpjpMEZ2lNd6bphXNKzWWU49EEBBWedWXMkVjMgUUOnKXS5284fALVbBEK
# DATA d9nmyk6VdUQmnafSrSq6pIETuSGOFUYin9OZnA4h3ZhO5GDwWonwd1G9penosW28NZl6hSeCzR2xNiW77M2D1J6iP2VdZPcs4j5D
# DATA nu9lP74fiaJ61pN3uSEloTz6YCgnc3k2Hkd83xK1Zqm7kQXUsDog8gyVqY173AgkYbljiEbVP56dJ+ouOSdxPsVA4nQFuR2V598j
# DATA HqXhy9B04pG8DgOdlI6RhO/OZ1q43FZzbE4Dq068O+/NK8OBoXCxWvyYMvUCx0mdovkDDU/9KxIiTMOhnyUDd54b4tyX0zV/U4Wo
# DATA mXVo/BcWNmcj3Lay+YfMfBZen85p7Z2uQNA8Y1uq4BGLQgzRKNMjuAJNc6fMKEbN2LQ9drMc865A4vyedPvOVjJqEtenBP7iHOTO
# DATA AgkzijCjyM8oilUqTCvCtGLj6cPK6cfVTSvuMysyHI5Gx04pbrw24HUgStWRhsvi+Yp2Ds/DYtoHXIflLmR0jtJlgKSl1VjPzLWH
# DATA W75tv0Q7f3ZeZP0HXYRzFzOKZ2tZnGt1L8rtTQmq4m8UQglctOfH0tyeIV7N95xJtRA1PzOreULqmqip0xM/57ySG0TSPuhi6S5k
# DATA du1+87yIVtZFdCUIVeevHK28lvb80lC1qQ3SvNiR0yx9F30LWkd06Obiu1Gj9WeRq7fYJILdZlG1Zu45pX8as3xMpIG2ZUcpT1lk
# DATA Fqffys2SG6U7kq9Gh01npg5yOhC1Wsi2266Ob0w+0zUTO2XgMhgn9QyrIGUm8lxeX2YFbFNllenTugrBSX82LdHYmdMHiVVB24By
# DATA +uLY3oG+E2zv9d78YGi/kIb2RSk7z1gIVXYAZxtkFw1QH0IjooOx9WA7vVBNwmoKzTOVT30uZAXl3y0zjQpCr9smGi1I5S7lGW0g
# DATA Xuvto84kbPktoXAl3Mi7jqAjVhYkY42BVain3CmuJWt2i792VH39XezMxroNdymKFxGXyKgffEYbRrz/ep5LaIeDvLmDCSRngcmy
# DATA ZRejqqlCpqpPag4yyBYuY/LkDRhMSz2PqrNaXHT9eN/nmhVjDvuuEHOV3XWLKoidrF+4NqEao3ZZxjBIeZyM27O91SKRT5WlJ55F
# DATA XBNhNvsNYyvH2sYTof9KfO9zJcgs0Nnpc5IXR43zC3uyZDJ0q36Io4FPcgWCi2CrI4qXLcvXl0a70yMHwXDrksPjsYP+ESCf3wHY
# DATA 81NwggD9efzbJ78QqA/pQT8Vhs9P8BvpQr9chActPAwA0S+IG/rp4z+CRvT541/jx58Lg+ir3QifwCnawxNfMuhI7vka9+AdihZa
# DATA CRNC6HzL53gDbgxAoZtvUX+P+mWyTiy9iaGF4fDCA7tCqh2t2Z06TQ7JX7Zyzrrwb+qrG9ynItqco0yjN17LEHrrKFZVA08yPHCE
# DATA POvadAnXTRJaVi5XRxOSDQFHk2N348fmwnKmEPjd7s534Ye1nuAt04QUaiz2gvqKPKLPy84R2qTEtk4TuhcpeJ0g8L3ZHJLmtuTV
# DATA gz/gHlpgvMWG2oeKDWrA2IEQUYgn1HunpAfXCETDg2ZZbDa7xPw81E0fU7oPR8JjVGedGF8Ka6RIbBEetL5KrjZilrSzZ4UOWp+E
# DATA AA0KI/1FRnrLCbrkAP9yuM6ua3C/krF9o6H9YiP71Q/sWi0XcyDb6Hp9reUqQEFZyiiihQDSxTjP6HHjZk27+c/Gd+7SLoecBCdi
# DATA C5AEmIH8LnwTLoEJbcVsCZW3jOIxUpe6dGtqXfCKGYImzpjOmE2wQbSvZjzIz3xASP0perts0B/ocr9d2GIwIiYnECNHAILjRrLK
# DATA IZHPFKi86430E2J+Jn1FF/NFqIjYCMtkD8TjAScTWtUDpaFgd2nCPYNsg7LBYMq8sw7RQA8K9KBAD7pCetBmY8qGUPPzbd5rNt4v
# DATA Y7s/reke2EGBHRTYQYEdFNhBgR0U2EGBHRTYQYEdFNhBgR0U2EGBHRTYQYEdFNhBgR0U2EGBHRTYQYEdFNhBgR0U2EGBHRTYQYEd
# DATA dGPYQUmpX+pXLskOKreq3XrpOWIHLa47b8QPOnRJll2EedZMr570+qVVrJnXX+sOprT/FexT0YQYsE9TRBpE3qBcNoSh3O2NUu2c
# DATA 2z3OD8IG2ghYnzLoOG38BZ8Hf7+N68Nyu4RrjahSruFaY68Jhk6tclRrv18hsKjZOmrWRuVqfa8Gns+ymNQqqyJuAEa3D3MVqFYp
# DATA MzJ4A8hIUelEET1rsjHpd9qN5Yik0kL1RJxBGjpq1ErvM9W1dv2kVhrhwMxerYRPRQRROwZbZ1nQlYvTgLTOWxqQNh+PBoRkdJvV
# DATA PA2o3Ky2am2fBlQp1Vr1Xo4GVGnVq404owF1+r1ar+doQCBCdVpJRgPq97v9VveqaUDGKFnu+LBpLdhaZiTixrW99VYIXC51DjvZ
# DATA vUXwj5soLZsUWTca57og/9SE/1MR/s/ielQjHylr3HjdtNoukhDkeDzdO+TUmDyLUi853PXW3v3PUaWNhaNvVEv1ZqMjbr9bu6tD
# DATA al8wKBvl9DjpXpRKZG1eeg8XTCpvRW714rhZClefMLaEYxNacgd7Eh6sZg9lObzrR321zVEwe7UOie0USEKBJBRIQoEkFEhCgSQU
# DATA SEKBJBRIQoEkFEhCgST00pKEDOnnI+9YV3aeO3+Oq4jhUW6QnvJGHlm6EHcEsBmRztMd7QvM5y2cM+NJmoVD3nK8jUtJqlYV86DK
# DATA ZGyOr1lB2vxBMW2jOpGzJy3CGedwxjl31CYcdQ5HnS951Hml+ODVHIF+dyBaF3KWVlyQxdOz9ij0TZPbuA49bjO4sOqgvhrJcKZy
# DATA pzs6T6LZPes6rOyKE2luLdXmrvsizeVyKS/TXF8jdS2DHyVdTO8lF15TW9apKOs9mcC1fei1iXSmvoR0Q5Z7PkTfZ/BCUk8gzWxE
# DATA Apc80ZDswtgS3YZHKnkgWpHnPlaXF/lmwIgGjcgn55+9ranZQKj6HVs/WWUjVtnnV6X6feh7zykazYO1WBHPBKrvz1SSDz0J1nT0
# DATA Bj3WTFmf+JBiz/RHnWLM2o++J4PbEH6aoRwyZqc6MmFLMzZwmsnUCQ9NJzAn96MPZQFATSN9QPQWjbAfhpMzFjQKYjDLyVcTppU7
# DATA tq/nSHHqnWe8eeQ65gF7aji68Zz6gbDYUGel8HE0Op3D5676h6KYDW2BPgfiKedSGiC5SL1Bv88r847oqQ84TiMwwe4ss/WMCAGS
# DATA MNtY4PpFOecb5K2D+eqZr8FefSns1YtqWz9jyR5Z184WYNdrW9/DaCRGoxiQYsemmRSFcBTSNRrX1y3281zoXVyFrPVivd66tPVS
# DATA TafLyltni/7WHFOLwtg+CcmiUucyUWsxf85g0ihQU5aC8Droo6huEGZJKlYD5SSaKB9TREjlXlIOboIZVYKjVDeaUbC6Blb4GTYc
# DATA jlnQqHuAN1hiyMUqzl9aIRan6uTc4S+X4kkuZ4IxFIyhQp8avHnBm5fvO1daUc9Y0FB4wAQXY/u56uwXgd2mncRpJuG3H72rnG6x
# DATA kpbJ8+W0/OCXwL530rhVim4yxYKb+nKehs99b+Cgzo7GO8MIapmAcOooalpH0ki0XCQGc2nkh/Ecm6eiDzEMW1rgrgSgZoku9xi8
# DATA AzuMGJ6CrpFPy1yebpwGke2Yvwu/dm5oEQlcfD2KoPWSzhQjslKRZQgVEUDuUFqLstbRP5NnVBww3CriBxVNQWMapNa6oHIc/TVT
# DATA dZYa8WnYAL1hAq/PfvQe7SdGE5UUmRsbEFgvZgdDJEJnqMJrRyKMt0zIUD6mnmqhumRTUq8/RcEP+tR5GyVc+xt018LIj0TVWioP
# DATA 3HfIQPEiuyR/TCgHVIwi7J50ziPdJxkN58hUeHFmhmtNvHp8Co09cUzZeJoyTK1bR7JPxgEEY2KOfElVgZv+JVHhPjCyhpTCnMrJ
# DATA AlNxXXXOgTVmrD/CG4k6iECy0utsUi0jjY4tlAkXPngmVE3BKdeyYMZgez70GOkTp/zTAM7Es13rh5IEZLAd+PqmZ6LceA95Fovf
# DATA zgSkhHmFx1mOD5zsLKosk76bDCRV6ic26pd0yR1OJj3P3a5vhTbfFKNhX9tavggvB/tmWz4T1Uf0MW9cGPbNuG0b9q12+UAbuNEv
# DATA HIwJjk96VwD9fpPMeyMXaraOXAHj++OCCumVvEng3u+xaWgfg3FNt+WkSszZ7tvkFNDHjpLIFaLjeDCNHtBbHC+m7iqJ4i/GVMeD
# DATA y0xwqu6QvnUfL/PfDEbma4G6kA7zBTAvj38DqswvFnky/4L7fvv4V4p8kbuE/EIqzNcg0vwRABiyZL7cjRxf5kvgZD4nruZL/rRn
# DATA nwJJ5g/43QSF2/DCnwEp87mNx5O/jYQx8yuyaUihCVCZ5wDTOLbMrgVf3HEyIQLajNwzFZh+y87X1O9xKNu2OcgZaJho94q8cEbu
# DATA cgMfomeHQmwOWkuZuSe3ZG8OjJncbM71DNdNmVksl6tjzEgC3V3fopA48nrYL97Xo/azA3pxvy+8jGfbRMugDaSwsacqYI6ZBq0x
# DATA mYmxIAJcZn1RbZ0q4zohHG6L9MSemjowX/kURe5BHpR6gTVxbg9Qt+0h90cu21Su7ENqtFulb5bZGCof1DTn3g+M4ekCQ2ZdzVtt
# DATA pyy0oWfFj1kX/UCPCUP6Uw3pFidzqZH85fDJXt8ofgWD+EZj+IZD+FWP4FoXi8nOtk0+wxZzFUiZYkIzsozTnMhijtzEoqW66Oh+
# DATA E7kBerrGKNJUV2uZDMfP0GGV6ImTwVRwMSwsi5VByrHxLJaonTmiMFdDdWC9AETmjNaW+HY1xEPdZsZpAj52hupxAytYzgNottut
# DATA bsa3jtGfUgjy/VweyQHHf8mSqWcz5DEjyTTAYgIsJsBirhAWc86YsRkS/lzL9lrN80txqp/KOA98mMCHCXyYwIcJfJjAhwl8mMCH
# DATA CXyYwIcJfJjAhwl8mMCHCXyYwIcJfJjAhwl8mMCHCXyYwIcJfJjAhwl8mMCHCXyYwIe5MXyYRrPWqZUuyYfp9/uVXv854sMU15w3
# DATA osP42VKFp7XePKo2qyeVdu3b+J7PkU6z2az1FrOzXomwVoIMbZ5Uao1v43v+OdTNVsdwWaQstay04M6Uw1LJ6UrU2vkyrtUKEekk
# DATA 7WYxwEqletkAe6V2pdlYCLBV2W4Mq7XydmNY06qzvRj6hYKy3EIeeoVywQBXlLJXKFuJoV8oW4mhXyhbiaFfKFUNfHst5YIBnt9S
# DATA thJDv1C2EkO/ULYSw1yh1GvbbSkXDPD8lrKVGOYKZRsxzBXKNmJYr3htuZ0v5XK1EKK5MDW5Xxz8G0m1gOJqtGtxbSksbRl0rF6v
# DATA etAxDX/qkGCekWJDXeCnVepPF0C91fYCqLcvHkAuCe3GUyZhswAuwjNTG83yzNTc83hmca1RqyZ5nllf/ufzzPC1nfRzPLOk1Ys7
# DATA vYxnBgJbo95wPLNeo1uOWxnPrNWtxZUr55kZr4fZ0OBmQuqMhy0pDgrPe2EXqd38rCUrlUsW/fMhFzlm30pgxA7iXY1JYS/KkuB8
# DATA R6Qs8uRDN+u+50fDTV+W75Kzt2NyfJhstlRU32Rx2gu1uOrs+0xsHcm7nSs6kV9YPSxXvUVic2+5kvfC2OoqeyyPYmCCZCGGK26l
# DATA yNY5L2/b4rCQWbGbza3YT2cnsSa3S6sZaH6enuPR8HKrUCdlslwJILQAQgsgtABCCyC0AEILILQAQgsgtABCCyC0AEJ7uUFoD03t
# DATA xi6A9K5BmfEzEr0rSTIXeXSPGaG3q+rmXXRsqDM7rFqDu6WDwWvyxMHg1VdvPeRFue1g0N85xd7wySnssLPj2eQNGvEfEoox+r6E
# DATA c+uhbUHHdwW0JiCQnRpWfdqNZqXduC1RuvVN+WOi0LlLG/B7mL1XK9rxlm8d9CYP9R3FV+x0bh08EtnMnc4PSj98/S7edetAJd94
# DATA 4c8k6FfLB48gh21URf24KP9NAtwx8biFu4366PEco57p9h5p9Fg57pqff4T9PzvSWyEHyYdjY3jV/KgLtDs78W4HxRG/2tmF9ZhZ
# DATA 8ia1w8HdldbscMCCGQ78CnlXmwfKDW/StGHmyNeKja8zAh4gZ7s/5lYCkO2Gg1sHmkf532VVGhN30xW/Xi7dyt/AIdjE5y3eu6+n
# DATA p1HZHllknTv6GZRVgrLKorKKOwwc1FWCusoF1VVWimJfgerKh5TjsgogEHFguxHNLie88myFvK6DTiemAK6qJwiqypKYc7B05qGs
# DATA RzLfc2qyC0S6sgeka/g4uvIaGJ2YL6z6/MD5B4uiAKMz92QwOvvQAiOuoUF9pibSapacjEnv0Lt+3p1lVQOGBXrejaKw+9FpMkQn
# DATA es69lZK5dwwTuHDv5ug6qd5s5VKizy217i8so0HHI6xeoE45qT0nrwMjy8niqPlelNoRktxmsj0iYoPtt/MpWb59xalQf1utRmo4
# DATA ZHw69VrASBwbGR8k8Swyh+6dWAzeuaAWc1R93df/QZqqKJihLRSxyPzc9DbqmhIYbkSbexEUQ7KxJBidwehcNDoz6yJYncHqTM+1
# DATA J5+Z1t99QQ1JJMXFTeQoq78zOh2QbDTAFm9PAm8uFqrRv8PubKhckW6xqH3nBsWsRZnB0EJKREoOsIhRMu0O7BgolivcBxhGuXFh
# DATA Y+0/SRkgsuqtAuqCWvLcZcJh1AGUlP2LwZR7KZbob5nzbosmqnHPsibKJ2OcGpvD/pgZQO6KHHwmOi2RcEz8dLlBBQdt5Jfans7n
# DATA S06Q+Zy3PL07XEfpP7Vg2NFpyrZA1pTeN1hnB1rj/G0x4Fbd1Z2QuIHmciI3v5V9Xf2MVCLe/QE/rLEudWC2Fp66UH2ThIPEGvMu
# DATA V8Lc86EN2hztzJAO6JQcu0M81rq6Y/LSz4sCDkh2w7h2rs5gqU1Yvuftlf/4yf/ZcKkoRtvkrDHFjFQlKsh0dqbGGOw7GZnI5LGW
# DATA pAxCmPbt0e7qyXwxutfrURoPTysLqMvGhtovE0XhJ5O9wgfF/NPRUYgolphM2xRvgZ5dPM6ogOOeTkr1p3dJhOFLsJseXlg7TbTH
# DATA Ti6Vr4Xac4nsra3O3lxd1Fymvaw2PBIyi4c2n+8JTwaDxPGu5pqdWEuuxdwEAEhF4kPZjnHwgJmM+eVcLXohIBmPfnRvMGJe9WGt
# DATA YVU6TtX05qVyhV+heSImOqQvCV/ka7DTC5vuWEASki5KbiOXXXu7aP6uzlvTcm2ussdH1zvjB5unb3NvTxxV//2fqmQlQSzxHhcP
# DATA xuSZnxIfhLo1R96hLHSKn0ZlFGibTgtdf+niiAhEIz9Al42p9z2t2Fp9SYASTpKcV4zo3jiI3vTv4BlCdZfITNps8tqPvo2viVRk
# DATA lP/WKvKls3h9D5HLZpDZYJJiHYeXNI+dOQsyBM/zCzvWscCoHYj6xcp0rHmoKz6p9gV6Nysp/TSxQY9zQqgPfpfapTwZmIpuaewC
# DATA iccWSrWrL8NvXELRuEmmHw5U8pQ8MhwQQwsxD8fa89yMzqNxoc7jP88HsvJpB29bCJrBqL8Y41ixpQKKDWQNI50OMdujdDg4Rn5K
# DATA 45C+haAzmd50RN/UegSpoMpRXZVYpWuCX2+mRSdZyIXEFCxJXjicJ9Jx8OnBWCcq6JdmW+k+rn7we0vGJTKRBq5qu25R3RpwUWqH
# DATA rFnL3jhVhKYKJSfAKuGwNEOx9VhkbAdO4RfTdTb9qWn5sAVF1ZnvRNfE04rorU/M5A5h84nRhAu5MndgTyHYCe1eaLMWMzdvruiy
# DATA sW+uuCuaWa+jgZkFXiskrOO3moqe+YrmdiQNTwtl/zzW04vgcslmW8HlElwuSwgKwcvy4ntZVjpQbhRRIXdUYHGkHPqsBey/mPGI
# DATA syihCBKTFEszmogLJntQzpNIxj5rBMNN1io/j5/kHfzQVUk5+gJ+4+iw2N7s0ffc8bqWnuXzzuXrhXio3WERJ7FwJF3bL+SEBjpY
# DATA xenZuGujYlQeM7+bL2Yv5bEEzOE9J18kPWYlBitT98Umd1WEEGTI2LhVq29jsQo45DNTd96I5MKc3ilYVW9Eb+H+BJ0pjSEaIZkl
# DATA /AYnYYORVLhxeqqzhxk32kWydCz6+wNDdLVsKsJoY9hm5ONSuwyGF/ZtJgu8qHxteXcgwExxQCI75sCcTw0i8mVYcvI5lxPhcfuU
# DATA y38WLOW/Ejn55JcRiZRATn71+PNFwmXhzj9mwEvevxs9+SmufYl/v378VfTk5yBnfsEneO+XvP13isDE7UBWPvl7wiuBt8TXL4DA
# DATA lFsDx/I5MNmiVPz+U3MA0fX1TLRMzqUngPtP9omAVqMTVt2QL9xafVAaMMcMGUzEIzDWaVSfE1ZpcPSTcWnhSDbPr6FYvqkyYIrK
# DATA CAjLvAmnjf66AZaFIrk6eiXtgBOvuzcVTyjo+lPxCVMF3RMfmirJKjimR2yrQEvZLYEzg+KvIfrHOMqNBROglpuW4Nbxlvdolx6q
# DATA reLY0bvSbfboYLOAINdnqaH9NpxCgy435HPbsu64SSwD3N46ThAGfp6qu3+BaLlRHVxtluRb17PiWm6UiAC4DGP9U4z1Fm958SH+
# DATA JfHQXNPwvu3RfaPB/cJj+7UN7Votc9mQYS6fWbu5CshlLo2cksf5hHFbqSaAwWJdQofC4ym7HnLqjuLOQBb+ZqktNTxxeMgFFpBr
# DATA QBiUeTzqsVnm5nRbR2Y3Ag8HqJBc/lLCX0rFv+mmiEtmo2MCctqA+MM7MuYZNq6BGLSjjb1se13ASpqatJczFnRBSGIpEikMhXnI
# DATA DODKZ7oHf8eeWHUogflIetkDz0zgjYzyHgy2lWZDYGAGBmZgYF4JA3PjAWajmcwF7OHrM+0vY9lvybAPcMwAxwxwzADHDHDMAMcM
# DATA cMwAxwxwzADHDHDMAMcMcMwAxwxwzADHDHDMAMcMcMwAxwxwzADHDHDMAMcMcMwAxwxwzADHvDFwzEqjmghz65JwzHbSfo7gmLmV
# DATA 543ImB7qrVzPKIvVPFWsWcjwqv6uOZ5HltVajVJzSYYTu9moHNVqo71aDSTNI0WdeeCxIo0sA49VF6BvJS+uBaTaQlxLjVVx7XQa
# DATA rXq8ENdKBXFtNbYV17YX12ZrbVwNzG5pXGudlvyaj2u1DDcQ6u924lptbaUONLutRlxeiGuttM06UGtupQ70mnGvsVhfa+1t1oF6
# DATA Yyt1oNloATG4ENd66+nrgBccQqs1mkeNaumk3Ph2q4DHRYfarV8OYoe+1ELstFv2IHa1BrqN1gYQu16/nofY1ZJar5RB7OrNRr1Z
# DATA dxC7bqubdLoZxK7arrealSuH2HEP1Z6ubtjRtebx6zxaXUtszuz+i3Hpik7XarbU2lCnq4Qs51Q286U21vlS7ZwwC3RxVcb4mu00
# DATA gxMFM+Vq1xfocPSpccFJ/6nK744LB5ENaKy0lAynlaGWp9OZWrOMsnc5YpyuGJhF3KVF4Fx7RX/BSticVwJrbNPFGhP4coEvF/hy
# DATA gS8X+HKBLxf4coEvF/hygS8X+HKBLxf4co4vJ+qNBiUnPk8k+pv6VQ7v4ett+6uC5sTY/OSVd8zxv547CcnDekIyEyZbNxkMdyR0
# DATA IaupfmaKU82Ixr0Zb9NgzQ8GwGa+CRzGhtvDhDuSEzxLAr9dDEWC8R5NZURwuLOggxgO2q8+aB8O2L/AB+wvqn54Yw7eZ46t9WqI
# DATA IvImp1nHGKFgWVBgGfLH03VaiM/2nP5zdmL1PPWdzFF5FdqIBRWCLQsjFnUczlFFvGcAPSKGgFxFG0olMCct9MGc3hjZwQBFbULB
# DATA OomwwWJP9Zu6B5isc5yO3sXVCUXurfqhykQJosGoK6DeTqyAs54ol6puxBuY/XKmnOfQO1oh+DTrXPLZsU4rjMp0UfVwrZJSocnR
# DATA e+3DL0R1+z7EwykXLqfVdfOrFd/+bky5RSfTP01O4SNPnaDoaTzUo/mxqaBwSyIhwkkQB/oAuyNlc7tGPn8eGntBpRObz5gkdwi6
# DATA qFG+GEeby47aMNaSEIqNdBDchBHxC5A1Tko9TkWlwQhrxYKnkdPqg9ma6H2H1JsLRI69iIuYJ6RhKxIFMHHYnlIJCjCA0oHhMTqa
# DATA jgQD1YNT9kISX562XxPJD/Q1SzLxJTqx7ocSbORgIxdt5EKtCrJUQZbqMtbxSmv8yuSqvjWQNiBGQmyEnqyCDXLsgadddc2aiNcB
# DATA B1bnjkBwaD1iURw5R5XK9Xhg+5jrndyFjHBbK52HCK6W1JDdgBKsXicie52DSS6JS4gvPyfC9nkXYXchi3B9eYQ1jibK5WKUS6vj
# DATA LK4xv+qyau3Ii2+rZ+rWudmcpzDb71mcK0vjXL9slK3DDDe8v9zndk6MswBcpL1LXl4vjbYXa1N9bKTruTivBCK/OceeY29EY2/x
# DATA /HKR39dhWEf3+FiO3sgCtp1LOXCy9F5ySsSoQ2nyj/BQQh7XvaiPFXL6dsVxPHMeVepgLRGSP5yKUJ0b/8fJiWVeOQmw75l+3XaF
# DATA BK7FxKJz/6wY5PsRxNmw7C4TL6wMZN0szP4edwap6pplZKorWztSaSxIkb5ZTA9O6TDNUA7cYLZqyvYCG+H+6BqM8GCELziqF6yt
# DATA YIcHO3ydWX1zZGPNYGebgfjA2BZ8FXjidjBWuVZ4kg11RqJ0N1MxlaHGCZxSr5N7qzjqMPBjlezk8GqciGxzfQWipPOBYmb0MMgq
# DATA zdVL05Ozl0rDpgR+h5XCziIwOvcCP3kTfvJYfKh8Qr2pq+9Ud7JOIfhpDTnZuhU95x8ptjefoJzlxgUxkh+tRkjafFWI5L2c554u
# DATA bVQZQmnh700XgKlTiJZOxs4/K35YRWLhnz7nzkZ9FjUylRtxG3ZuYcKsKxAyV4b4bTzFhpABhWnz7nEsVAhsklYrtu4aL7GIsnIP
# DATA 5FQjRp/5ZGz95Gby4DfSbPXHNpFsdcntgdRRfk3yXf5aFUVckM2+0jBjMk7dTOSpWKFZVb5gMb+zuphtozDF7Jz+2ZKM7rWQHsMW
# DATA 9HvsYmnkxMpkhcfkyK5ypB6yXrUAVClall408BTrOhAaFknoqSgbs3PlWOSWelDmsoGPHeSR6xWfqgjXJ+3aCjHXy1ywHD9cAzPO
# DATA +ivbYhU9YiSSsfEXLFYMOeOeEQOXkrQksKyd4swFZoEjMVD7CTZSdXjKI1bxbLnZtGSDG3OTeVl0weia8dFSt4SDwfczzkjF5yYe
# DATA MC4QDhS49tRtc11Cr61cL90H39+4D0aFneEWpetirVPY2+mDs4X+17JttFhp1ajQtBgZkAnHuSXRvo7ekx4zFi/BEOdvKCtNZcZx
# DATA ajn1cFtp/6ptRTvXfkxEMt0CW2mXy1N187vVb2/crZqxC/YV5fWZ1NgMVHCtmcmqa5K67s3ucmKNRbVD6W2R03EUx2FRGr41zpPR
# DATA 1aMTUWth0rEi0uA0OqfwUFCvHr2uFrPEYxttb4OEPRdd69sX6lqtrDsNkx7OLrGByO6E4aDvLVQb55q9w1gPScxtocgcyt6rvePb
# DATA M5zRSGFZk6cLr1MkLj+3lm22B3Sh1sI8lyOhdj+F9ZA9XbmuTeGlSvR6Ad5P5aF98X2KGQKzCzmpEcgWeQTmF6BQfg4K5ZdPfo7P
# DATA PyXPktjK3+PPT8mxfPITe3EZFvNroC1/B4LlV0/+TnCXT/5GoJi/VySmBP1rXPm58DO/EnJm9OSvn/wtAZpP/lromAj78e+e/AOC
# DATA +Gv8/SXeiRB400/xw2/xM+75DV7y5eM/PPlFwGQ+F45Sbktjd2W6RVPzJGiIa4gvSoawDqYHu/L9kJvd6UXtEllnQC0nsXiuYjdF
# DATA cD5XrDPAC9c9Au7lM/BdYL6gM2VhMdbGoMnUgdfyM9/CwW7TEhm/QND0fai2z7huguZCoVwdQ1MqpbuLWwtlTd14ABeIm6jag4m7
# DATA /b58jSjaNR9SJGybAM1BqlGh91B3NiY88xuTH3SWzAI9c5OyuwJypqySymo5lmkw1WVorgKY7gleLU7FuqzHcqw/eh8esLlZvkWO
# DATA zQmFEroCSw59pfM9p8IZgmd6mBiX9VT85TCQevPhIk5zsyq52tIptrVnRdTcLB0BqRnsgquwCyxr8zLmwEuxnHptpsD2LYGNDIEL
# DATA 2QHXZwZovSzkgo/bvGlt6io4nIXkS6LpphZ2oYtMEb5pFYqzzDmhE2NoeJz+QRrJLVl6dsp/GYDPvo2Zob4ci69MHyTwW3CKviGO
# DATA MxvxPYsBkUuz4X+kdkKP+/KoGkWFGsQ30hDlZE3OHpCFb8Rt0tszfny28zSVfWSR7OFSW8Q6FTEqMbnqjzK0TtkoIW6r2C2jBfRm
# DATA QG8G9OaVoDc3Gms2mgJdxGi+zinAZWYA25oABPRmQG8G9GZAbwb0ZkBvBvRmQG8G9GZAbwb0ZkBvBvRmQG8G9GZAbwb0ZkBvBvRm
# DATA QG8G9GZAbwb0ZkBvBvRmQG8G9GZAb94Y9Ga1Xus1KpdFbzb6zX7rOUJvFhafN4JvIvQBhsWoqzJjbcnL7pnSDdtZxlZqqkMlv1Qa
# DATA eX5hu9dPWou5TCZgpXpUrtQ/3WtF9TIIgWD8tOVPtb7XAiewVtprV/fqe832XrnSiCrtvWYlKjfxpZovjEarVW8n+o58nCu1ShZn
# DATA vC+Lc6OSRVnJol7FqFcbySLKstmOyvXmUas1hDsV0Wt+2kZkG9W9Cn5otPbK5dZec69e3yvX2oXaUk66SbnAPOw04n5cWcY8rC1L
# DATA Sk1j3zUxbnoQxpqXlHwd77W63c4SIiPWMaqV1qetxl4NKam2oxLS1IqwGPDpHsqiWkMKy1EBrRgnzVpjadzALMzihoC9bG57NaOU
# DATA p0WWa91a4xKkRml6ltSordgjNSIu3fYmpMbcFZIaK0kLnvOM1Bg3es1eRmps9iq92CM1luvdVvXKSY3c2763zqTBgOv5uNQ2dg9Z
# DATA S8aHEjKV/XJhRlxrwSmJ/2BqRGJuZEHY8dZbYtRfxZzc0Otf8eK3dC4hIVJQ2Pf5l3i3zEGsaXrgGeA5V6gp94uBFdX9lUEhC3lS
# DATA R57gv6r+l1utqtUdNrJZ/7OlhEc1FpFmnfNly6XeAtZyhONKVOO5lcHak8trgWZKxS++jcMpFI3MYguTocCBDBzIwIEMHMjAgQwc
# DATA yMCBDBzIwIEMHMjAgQwcyMCBhIcBDeJueU95irrpmPBHWDMW+Xjfnnc/TYw/U3CPOwYXyQt8QoNiVX2XG/12yoJk7I6U/ZgLxMxV
# DATA vVD0yvnBqIgsxZPNcXo9ao8z+/Bj2dOIPCNH/2GH5ZHnQGYnb8Lp8HA6fOPT4cUjWuGgeDgovl53+8YcIL8/+Eyb0C7Gp/EZl/wH
# DATA esjSB9+4I4+eaCqbzFAPdfLZB4unnnkUVHpec3a6z1D0ZGYaD5MLymc7VUt1PUoTx82Q/Y5zTTUNytmbKGfLjhKpivyw+j72l7zt
# DATA +/i7RjMbg+JM8Ycf6MfnQS/b5cEFRSLfXC0SaXJTBSLf5CnOPo91c1DK9CC5WSaC5Y6qwvPgPJ1PLiumPGcU8IS0op5gnsyEApHK
# DATA 0EQXFIOBSCvq0ZAGESYsEz14LCmxRJSn0c68bJa8tWGWvGM1QTEm2wx5Mx5SV0C0eiW6aExywZ251iUckRWN+vQu42nmlCyQyLyO
# DATA zDkMzfyDJgjrb6An8xnYeBsZY9vBBfPl+6vzRVuUqSnznlgmWR3B4XvMSeHAh9oU+xkBg1K6lQsSlBnI4D+0aKRKJWMllFGQIBWO
# DATA CD4fs78/ObPGzTOsI/9pwzryAc7/czT50fwwyw+rNn1s1acnoz43jRDTgE7gmNMrNgihGRmMEQRLuQGli4wbglLKE29QPeCEQLQV
# DATA RClB7brDYfxjJ9TxlOqzWVd4wfz5YI32rO1UNYcwv46O7SXNoQ+mkxPWAaQZs5vDxKFjZZMcKk2MDTxQ4YDO8nzM5NoehgLBAkQl
# DATA lmlI5X1KRcvi8jNsNx9u2G6kUhvlFg9ZK4oMI/jlj0T2mvoVYjxM5Yws/f2kYvV6tmeh0vJAu1Ixy3wh3lirC/rrYn5cr5Tty6LQ
# DATA kJnZYRIeJuEbT8LDjPsFn3GvnEzfaMk22cfidrQolVV2tbz+Ghp0sYTt/ksm122ra+lWSm9zqF6Ih/KtKH+2sC9SKwyOtAy0z4zT
# DATA s3HXxsScNIayaXFbpZ3kL6rLeY/JF0lNbnwf5shehE8I60UUx8AqwLrKmfUvZA/J0WkZbm6obt3zJOe0obBt5LZUafXNGQ5uA9Ua
# DATA Q+0//ukfrRkhr4Rkl0jZqQUJ9/twKFMXA5pQRa9v0f5Mo0O1suKZ0CJ6VGHDjOUIW0lscYEhdXQ2OxoZa1YMVpkbHA70Z7X8RIyM
# DATA 02aKmnmaX5HseaRIl5FG3kVuTZNMcM6pAdoVaMUMZeiK03i6oKmbL1CBGjnDUYhVL6GslhdMsNqC1bax1bZQ38LaSVg7uYTFttI4
# DATA vErxXQE09Y2Ovoi5M69lIT6nwfvsBeHXGQI85xf5ay0LSydqK4pt2ctdy61p6FI/LgMmN5Cz33IFuz1G54Hu7aOuO3MX3AqDHhAp
# DATA IuPLedC9j4wv7ZdXr7+YDQV+ZPXSJrF1D7voZldcfNvbjK7ZeIHf37f6v7PJLFcldv7svGi7QFy0syvnZHPJi3d1bbSN+eoWzHRX
# DATA qqxyaZVPZIuHawqph4hiDcPSkpwJNnE225N9p1p2SfufgaKqjjF2GyP2tgbxlPAnta0EpZV1Ab4q9fdSt7+Ejc8Zt++rM9UpNQty
# DATA GCcKh0nWTwyoVjvjXp2pSN66lQ605iQTbxZ5YLPCSRNXN67o1jeYuoUqYHdawQd8ZldjtTew2sHsUr2+B6nCTuhUtgln4YieNLzC
# DATA 1A7GXtnegOcU4+mxLPSK55gocrorcTheDfis42LKKDQt/ZosbMHo2I8MzI4pdELT6fwYXY/RD86LS9+WfH9ZrGcPwiVzdJlD+Byu
# DATA fxIG1xeAXwnviuSsrx//xqC5COcii+vzRQLXv+C2LwnoUrTW4//phYNPAtj6He6xkC0gtB7/m6N0ger1MzzOd/36yd8LoYsnHaLH
# DATA vwLS63+i0sTDANx6Lux/Me69rRtEBU4nxLuO2E9IfXN2jJBaU8qTo0sS9T70jGNV/T4V3XBdurCy27uGG3rIxn4Ud9hP6Wxd1bCl
# DATA zlDsvJNwhrAOtvUx7nIRCqitnOmf9QzXTdsqlMrVsbaU9u34T7Il23urd+ePQAt3N+Yr2DYRW7GCrSxcwSwQamICXuuc4to6WusD
# DATA bKRJ+DNiXS/t4jyVjBrIAHRR+9EHGECc1SMEC5l0wevHtWC78x8bBg4YScVRpw5CweJKPsNAwLMFRYbWudVttZmSbzzPCp51bgIC
# DATA NysM79se3i0z6+Kj+svhzLvGEX3bA/pG4/nGw/m1jOZaG3NJ9310N6kNXQUjK5dwQfykhtnuJxOT7jg1i2Y9Lpp1aJnH3Em8i4QO
# DATA iPRBoxkgCfC2nEkizGv7WNOlv7Ibk1UkbKF8sjjaxi6j4dMY2wXmAeQtmCS6SNFCNqVlZSGLZkCq70P8hdIkW9FxQimlewUX5Uy5
# DATA nDYX/8aYK3wyh50LIeo4VgcsdB9pCqhZkLqz4kjR/TMYb5/RUwZPhTnJnqhhCBcQ9iHCjch1zJheja5yV5iuQZ8bEOHRGcWR7HwX
# DATA CtexjEUBpRVQWgGldYUorXPHoI2mOhuaz9c3C7jMJGALc4CAzgrorIDOCuisgM4K6KyAzgrorIDOCuisgM4K6KyAzgrorIDOCuis
# DATA gM4K6KyAzgrorIDOCuisgM4K6KyAzgrorIDOCuisG4POqtRqpfql0Vk18HuazxE6K7fqvBE4SzJW4tKWjFM0U6mck6NolFv5DK+2
# DATA 26tzvAT81iLIqV0RJJUJyoNLNUutdruzDC5V1UC6g6lIUJmXNTy2VFXiKQfmWnmaVK9dbTaWPV+vb/R8u9NudJY936pt8nwr6TTj
# DATA cjETRpVaFSyxxh4qdr0t1bsyAp0JnLByJNf29BoAXVWwuZp7zWZUbpX9oGXDaAHP1eq1eu1lOSi4sELNBxusVi2jwvPVUemoXSoE
# DATA 5/JuIbj2JRBY0oQsAktbo4fAqjYanWblMgisUtJOYg+BVUFAzQyBVemVerUMgVVpNcqN9tUjsDAT2sPvG03aKxWMlXm/VW6k0RHP
# DATA hhjJATnHfbI2nDE+bYJtAFPrWlkWSDQfPiy4TLwxYOHuuGD2O1O8ZUzx7AE7ahfngcvmfNZL2BIvoa4O0k+4ZLGtkU9EfiFA54iR
# DATA P/Exhlz2hBsGl6zYFTFcSz0+tqLmPQyroF3OeWyiQ7+xN/2S7+fkU/5FDSZH/Iq5rSern3fj9DmvWTGFW431chV8IxzXusq7elpf
# DATA qMzL6uR8eO7kUqIQOF+B8xU4X4HzFThfgfMVOF+B8xU4X4HzFThfgfP1knG+WBfMCXlsG/SpXzMumUpGMHV3ta7jCFE3YQWRWnUw
# DATA 6IuRaRrm6/USDZ7ZEWEF7wBZwDi+bSwvNi+YPOijp4faJ7vX3i0Y096cQEzYXU4udpX+xW2NUg63lDnmAsF3dBWfvCJ2jZrnUBpy
# DATA R/9hR5+lS/oCAL/ERn+YxYZbLSGuhOwwVDORETW6Dyde8G+x80FzpUt1l+cYR7GeoZJS51s73KOM+aW8yIufEdRFV8OTUDjaZe1T
# DATA iCulzlrGbxJBVGvJfZ7a2bM/4pc31tkdUoYonyxdd7OU3XqYi4yKUbk4WJFG8yaeBmQ81Oo/eOSM+U9ecYHvM254q7sAEptQ2HAN
# DATA rT07Bnlbb7S5IWePiuk1yXWVbW17kXQuK7zNgsFkjq9HQGIva57tqA3dnU2HmPL91V/pV24GxNdbf/7n+h2PIk8/eeUdQTy8cuvh
# DATA CsvbGN3oCtPZfbHYd7RQg8R9UFO4lJpCUFF4sVUULqpu/0zVFZwDVlOkYn2ekjv29PGX71oZbkmpHGSdU9pysDohb9uz+5nygMaS
# DATA D6178L60W9nmxUWhlU/lskONBa/tZU/dZkytDqEcjV0pcO9ITEYKAa16vbj9jRObeA4OV8u/WyYn5EUxts1NKGqNLKUmXFQl6+Pp
# DATA wJhug7GwGmG70ZhxKllOB0SUy1JawKcUMhvNVcPhTPzUu05AXyujqTxSUThKpqpo72l6UOMgFot+gh0qY+VsiXxGZ+iAW2LoR7Iw
# DATA KHrj4+Qz8fEaZY1zOUYvxjl5F0Iw7oJxt5FxV1DKCZpZQTPrAlbdStPxqrS0vqOCTajYZi5vnAhSzTOyz3UrNl6HyL3xLNjMtUl/
# DATA ze7EsIrj9jaqpqunjJfFWZYTWEdGDofi0RYAAteKZXT7c7qYDtin6ac75oKxqPXbrv4Rt7i57Qfl3cpu9YcYFG2MVkjKG6ca3vUd
# DATA +SRVNo8gdre4vjV7aIEAXBFkw+kkkq0ka8DDNTW8yT0s3LkACl4pJu98WFnVeX515DnlUXkpYyMtkzibO4GzY201u0bC7D9h9eK+
# DATA drFGzYyEFesGZTMx+SB6b+BF5LTQVDUrJqTFd8kZfSwMmBQ9U0TS8Mw4Ql1zp8KVCnDh6VOe7pKhUzSnPPfffuSKiyMibOQ5eBaG
# DATA wjQcjHhRNhpRsIoicUK7oHZXaqNSqAjZVMQ3k7OphZZW3nXKuaVd4XeuQzPnczXnfNn5F8NCzYaZYKIGE3UjE9W3RYKBGgzUtYbn
# DATA sxZ7/W6ukYw50M2wf8sZpvd1mVQEUHc9CqCmDhAzI4NIgUUe35Hswu9sKr2JjNXU5RS10PgQ8eKWs/GZ04PcUMFVoutioyQo1AIK
# DATA OqpBgMaKdp+IviU7jyXeOnPieImlqnsUWMHkk6EDGUvG/pgZV+6KSE8QOZ9IOCZ2uufGdUurWUVu44NAf/Rz3q707nBdov/UgsnI
# DATA nQMcHdkx6n2DdRYmW6T1Ja++y9OxVYyj+7omZGh/HUra35ZPa2zXPBtcdxL4Bouhma8yG3NlzN3V2lgvAWC3uXFBAPvDR6sJ7Jqx
# DATA SmDnJC6xjHTjtD+zJPaPuGUUKZ/OU93uJTVwLNqpRkiXcyCSOe0K9ICbMGJuoMCONBi6RjF10N2P3h6IwOpchHaha5DK7FH3unC7
# DATA klBEZROIXpPWKivDSmIgggivmxo+21Oj7Qs16IIZ/B9/97vVOZyrjZrRIumK9XgR/qVfdQC1Qoe8l18y+pJo38KoVi1ViKoav/QM
# DATA tW0qOr48vDobqH1+ry+HwjE3GHXglyb30bh+d213p6gopT/GMPZFwnfQk990wr6NHL1kXR2lm9XV78YjrQqUss6yTmsLpzhUsNV9
# DATA vqpqS51q7JYhEkt3N7mnI8F4sPcS0McZ0bJK6xpTGZANAtYfooPeE0VhNii4BvLsq99/vlDlU9aZxB6pwLaGeWLz7z3O4DhpwwQ6
# DATA U2I+jQfizJEL5rh5QgD029ogZU1CK06aVVQJmFnf59ECyU9k4JguJAlopk8R05uQooihkoW2larnuvYLZuR31tQ9M0hoHhZXKLEQ
# DATA g82KUK9GGmxmfmiOEhwZgexYq+UUNkzSS41RgF4O213ZVzIs2iU6P0FDHruewfSqI/QaqcwlB5R49JZVM7jcbGDk3CH+PrAq3LT9
# DATA nmm+frRpvn4kBD5vuYrnG7PWbZbDpskh94PrAREkJDVDBkebTL3eSZ6n4qvILMOk35cc9vuBuJOKeDVmaOLe0XtMdWZvqlbfgJ3t
# DATA j3Q3ayFD80aC7ln0jQR3RbMHdq3dXWgnduJsMbv+0BFhAyX1s2L6S1GStiBeioU3H6OHkkh8gt4/A2n3N8DW/RsYd78k9w5UPCDx
# DATA 8O/Xj3/15BeKxvs1iHc/AecOfx//AeS7Xy4S9fxwhJX3U6Hx8dmvn/ycT4GS9+SnwttT9B7+/j7CLV88+Ts890cg9YDTYwygU326
# DATA 59B7Xz35a/z9JX8W4t7vA1rvefDWaE3zefM65XwwYCsd67ZgEhu+53wzqnxPcwwWQ49KP2Ip6PoGf39gt5PgNP7g2Nhc6Zz9kbR2
# DATA rLyPZX/mGpLeWxovrwEFmJ7vpWHuXDdHb7FMrg6lp1UnW0n8UKuSSp4Ub2ZP5K05wj14FbRs2VF9bA5dICt0wsi3YTFhHnh6G5TZ
# DATA 1pF6atZLXy5dD73M6jfDMewj27upPS/d2EdZt4Tqii3/CvWxhHPRWVP0rxw6YKENRiOe0SFMCIXtYMQXqn9rMMDFRvWsEHvnJyIw
# DATA 9sI4/5TjvEXqXWp4f0kWYK5laL+CkX2jgf0i4/r1DOtaJYs54KH1nmXTuQqSXjGpdlFEXaqxyE0WRsTUHxIZ/4UxcVehWLo4q2us
# DATA qmRxkkD9R55JUjnQDg9AMjua9NJNMHkfMg91GasYI2QvPQSycRfJhzed74RVxj1bOtBn1QXvjKG2RDBYLAKjyGTx5+9atz3cz3RK
# DATA MUVnUjKqg6MkQDpWhFRnK0MaDxX31aWz2vLMAg0v0PACDe8KaXibjB4bzVU2NXav1W6/jNm+Das9UPECFS9Q8QIVL1DxAhUvUPEC
# DATA FS9Q8QIVL1DxAhUvUPECFS9Q8QIVL1DxAhUvUPECFS9Q8QIVL1DxAhUvUPECFS9Q8QIV78ZQ8eqNSqfavCwVr99vJ73niIpXXHne
# DATA CIyXo75V2x41rlqqOupbudnMc+P63Vbb5A0iOMDI6oKoZkEAg5aVTUVpe3p4qtLOhdesVbrV7kJBVeplcOQqR5Vm6aRcq32614ja
# DATA 5b1ytR61K/hT2mvxy167sqTkFtF8ddDnKvXSUa3xKXhzzfJeDfWgXDuHOucCW8DEVZpLM6DlkfsQea9yVutZBlRz7/1GrVtpVEsL
# DATA Ua424Pyulz/dQ1prqC17zfKoXkPcP92rtO2VSyegXLkE6E5ahQXdaQPzQHfNWrVaq20Auuv1G3nQXdxrd2sZ6K7ZqLcbdQe66zW7
# DATA pY4HumuCSVhrXgPojk1qb729Ecnw4t1a5MN9K0EvMIh3NeDCYt4CKq4qC2bZclk+aGO3LDipbA4tOCIL/n4/rGUe+AsNqpH43kpi
# DATA OJlnzBLY0qQ7t+piJJ1ZnkfImbAVXbd8q0CRaLeIWVuaM27gs6tfpXU0uA1qwVWZIgHtFtBuAe0W0G4B7RbQbgHtFtBuAe0W0G4B
# DATA 7RbQbi8Z2s2HuWmy5cDWXQWp9XjK7ZVb39RvsuQoWC6DPJvM4AOT+9miXn0fDpZ9mUnuyMVb4HtFPI6K9xgn2jE1ZubHcvtO7h23
# DATA 9Rt+TKUXmU3e5Xa8nbIfysd6mMwLpPjOQjDy7MKRM0sQ0ymgO9IRDlGHQ9TLDlEXjvmE49ThOPVFj1OvEb69qmPW2grEDqZeu66y
# DATA umPWz1DI4zqoCz1zPNvUDH6Ndg5vGUlb2+zG4sDIBODNU1nfZL5nzII8iwEeVYE0GGyD+P510YlbLGQtar+8WvhWx1NKMbthjcXA
# DATA Q9Wa/+dE1z7v4usuuAiXG8si3PIiXNk8vjKoktIm8ZBo4so5kTQPZbq95nuOA7EQw7IXw5YfwXz0VvIe3jItKnGiQc8v7uEtsfJk
# DATA GBOAFycn9kAyTnjHqokkx/BTGejY9iDmOD3eFZ8mWumQXn8c56aSJivZgLw8NYrUW690Lq11cm4czdCE2EMQCJBmzpENsDuh0WNC
# DATA ssfBhT8hNRn6ilx3lymVSDCNxCL2RAB4GlwUGGUZtceTZJGu3Rz4YgA02dj7pSAH2o7oPcxeTjhDOhIAhrTvLncHmwQx2llfcz6g
# DATA 4cU5WBwgscGSXW/JBrv1BbdbLwqFfebyQLJg7i0ELxp9w5wkoFB/UhHdNvyDjhwjpSmylqH6zFWFnhMFjqvApi4oIG2bnLpETWo5
# DATA PHUzJcRC/WNW+zQFEZF+c8q0mmFdVNszBWnZ02MnQvNU4VSWnyq2WMJ5Fpb0fUkXEAqwUWI+MvYZKxg+pIkxlBiY1qS8gWLQye/K
# DATA Dc4oKUpwS5w/FLFXjTL0mRx14TtuojaQOSCiqnpGEA3fFWV2iY1VZc9ZaFbx3scHiEHKoGAF8AjGmmh/wIW59bG+T+iKibVsU0p6
# DATA NuLvWImrHma3jA2SILm3K1O+3eiMm2VV1Yk9xmyCTQNHbOWeUT0RZdFRJKACQ31ZFV37wsUYv0QCNn6fFCzNYGkuszRz41TwmAaP
# DATA 6XkG6rMXptQYpEZZEdtzR6JSJw0ik6fENrfpSpHEfVPPd9VZsauDEXXn2Iy4Pi1UMPGsRLp6Z9qVLCNejAL2rlgJRt1R26RZbpQw
# DATA 2fMdC3aTLuB4yA0MKpAdoGCbQMHU4vJNq1V3Oj+30F3sl9X3W5VOyVXzefXdVsYzb37cfIxYln8X5LiUoUG0GuViC0NRLn+JQ5aY
# DATA +YlrcY9HFq1lyPWNch1rv95KRgUb+w+tG/HjxBDIMAXhVrkhNnUex9z720G96PPrjOMlQ+YekpRrHnqqI5UegsbWKU4Yq5aqtdBx
# DATA aThMt8HBuZb8A39Z8g8eWJCVcrlXLeVzr9bycu++LNQw2dLXmkyiYimBzjORo1RpTL1L/cLDhPgibtaNzCFcFSrdQm7l2uDFM6y+
# DATA OsO8Bq159i30qYjdu1OZyh7rBCbLt0qh1lWbdS/fZjSlZJlMDKfBGJsU010RLR3mJ1YyYgisBzUPsytDwXOTsBPuaBzegLxrXCDv
# DATA 3mIVmKqsRLY+mMu+QrWrVkqF7NuVqbSYqIdaFHD4q0yyEPu0NXI/eg9byrmV1y4NiN5stjTwNHnm9+EXzLL3V+dXNhoYhN/kQWyt
# DATA a5tJ7wqnQrkRRPcpvfAENocz02HhPkDDGxq0U09Uh0cQFJCKc8R14OhDFQoWphWvuOUTtyqTYqBHrosmL1v0NrLNH8wuXNMqqzMu
# DATA Gxg145xjIG+g2Ty8z6vG6zKOIE13qEvESjauNmTPECoqtwWKCwHTJeOIUdtNMPJS1yYR+JKG7yXcWOO9EbNRtpzfVITXi+KQyDBe
# DATA /cGMErM+x+v/BVTrZ8BsfUHG1pfR498CvPXl438FWYvorS8WgV3/DT/9CjwtMLae/BfeEimSC4Cu3+Gnr5789MkvdhkOwkRYf8Bv
# DATA oHr9nD/t4Q4gvJ78TN70JYhfP8N7fyJ4MCK7DAHsZ/j6bwgQPwVm1/PgUsmgfuwyRz4PSPuQdEAfKJqkxQVO592ZqN9rh4IMS2YK
# DATA Xzzh9A8+RnFBarulC7XP0+fkAFChRJ4ih1E2osp2z67RyJ/Ew7UYr3e4Mt6DdLqNaeB4+b4W00FcN8hrSalcHcnL1MJsyei+qZbD
# DATA AeI5PSver7XR3vydXCXdJsyLLkMTE9XC1535iY1XAHptVnRbZ3rdTzLQQcaCmBKSarssR+WQksN2nPlYCAUqIyxQBXeKmJ6fM37d
# DATA j7496NnZMXo3nV6rc8qkdIHsdX5lXG3PLLayZ4X2Oj8VAe0VzIHtmwOW9nU5K+ClWG25LgvgKgyAjcb/Cw7/1zP6a8VcyAUP+nXD
# DATA GtVVcMAWkk+oKdeGUuG8r0/ZrtRAql5JEorp/M7MbI2QLRAiEjKIp+5NNihJuS44sTiN62AjMthH4uulP4gbcFK63uAfGe4aSw4D
# DATA 2qA3Z/FhDwuLkcbaFDVE1pB7GeZJImxNAbdjhOYBAlWXB51TaON0zUCyBFksIHasWMzhyUmso0qWzxg6l6FptuyqzYIXqx3iQFCB
# DATA EhYoYYESdnWUsA2HnI3mQJuaztc7DbjMLGAbk4BACguksEAKC6SwQAoLpLBACguksEAKC6SwQAoLpLBACguksEAKC6SwQAoLpLBA
# DATA CguksEAKC6SwQAoLpLBACguksEAKC6SwG0MKq3WqPfn5UqSwZr/e7zxHpLCFpeeNUGF+vuDIarXcOqo32gXaVAO9YytZRpuqtjSH
# DATA pIy0DGqiSKmkrHI5p9RTLLtK2S+8Ri7/3Ttzodfb5SsMvd3IAq+1c4FrqrLAy9WGDwHLBd7utzqdfjFwsK+2HnoO9FZTFptCysqN
# DATA DPRWb+UCSOpx3KouNAs8DnJa66RWH1ZaUbl5DoFsdZ1oXgJAJo3NAsi03eYAZPW43dgAQJa7QgBZvdftlzIAWaNbT1olByDr9ruV
# DATA XuIByOq1brt95QAy20DXwqfgDbcUstz9bnS0CwT1TWhj+SAsbyzrx21OLTgyvUc7XJRZ8symywL7DWOBVHzHQ2V/yZpwWQyi3Jtz
# DATA HgW1DPiczF+cN6lch51Ak2qJR7LiPJKaKcVlliULffWFF1QO7FwLvXc5s0sK0W+JPbeMi9Zut/M0NK4yr6aU5cptt1AWa6yd/I0F
# DATA 34NzHwYMWcCQBQxZwJAFDFnAkAUMWcCQBQxZwJAFDFnAkL1kGDLWBYTSw67sRJaJendLu+J0l0/HMLuT9O4PfrhLhypAHGLB7rKj
# DATA /YA/3WWVPHAVWk6X0Tqa7tx6OOjv6EO3Htqg0UJpgsQ4FIOdBqc7t/bMqw784A9E1dke3NjR6AF+hq4A7LPsGFtPcWKPvDkO9xHa
# DATA 92sp8tjHmvcy/XgKSRUlD0yMpzumt6I+saYfCRj3Xr17bHbvp9+kYXeA9DHw1/DbrYfy9N3jAzmTgTjhxz+Ra4jH0tTkEuyy/sBl
# DATA +IHWOk7opdFnNQx5/q7Rd0beGyScPfnjlJ+jj3hIKn/+Eg65iRA8kB+DiWaf2vIHj1a/Tkhv3WQAWB2Susc0Y7cwTVtC3kyWICZI
# DATA sqsXaEiS+n1x4956mFUY77LG3b8PGedz8bIaZGLJXNUcMmPBrYdZhrHoWJwDZOPgNUPOE0k3pnPw6qv25v3jOUyThybmd/ROnrLD
# DATA fbsSEUysP+apu//4yf9lzjQSmzd4tXwLXQwisRD8XvnWmrB5PNIP+0Mel5Tlj8XQH2V14ZGpIzKZtG1ysSqbBw5ytf9A69ldzmBt
# DATA 1fNu2K3US/kWhZOYKiWshD6pDtLKcOGNdQZu1ubNU1OeIT3vKSlfv7vwan6WA4V+Zl2T+JAqq1l7MIliVGyS3BxwSbTkDAqO7s7O
# DATA XJ9qa6B7TMeKW7lII1jwtTBdXBYoV9LwUFLIpMCMCToTl9SZCPoSL76+xEVJMjdBd0JWVnL++vU4mfd5CJ5EDoqv2oPT8SFfhc1F
# DATA kylmZmuZMjdRtOL5OcJ9FaSZRY2NbaNmlomYXJI1E+WWiLRKywrb6+WSlQZWzKaTE8PLzC0U8NR6kol8+ELvD2CV7arrSbXsGXln
# DATA eetq3uSYs0jC9ZT1cDSfzkTqa2DeC2+4vFYkAlSdwYnYrxH6OE959AU6op9rOMGECibUhiZUoX8Nol1BtMsbflcaXzdBzOvN+YBM
# DATA rbxslZPy+pbqQvlNiSPPcTJhQzs9muRGKEUI2AFsP7pHERsWnWjqxDoXNvCx5AGaI5YL+1S8oeg2nQ8qITVOkp7FjF2Un+IiaoAP
# DATA Rk6b0uq7S5S0AjxlE3jKaKJFJ3r35vM6IMpU3Ggqga+fV9/N3T7KzX5LPq2+05o7hi8kn58HdIqfexdUyW/RcFytk5+VRY5lIV49
# DATA K44vs6JsZOP4Bffg4VHWGH4ksHeR8LC4pPkYxqNoUWUbptmeTyYD0bbqinkY2RP0tBrnIjZ3LPK9NDYRB+yl2QZl4Cnyr36x/Hs7
# DATA SR9E4mz30ALUxjVwJ5dekYxTV3gqPEPfdAAzBnJfTj5QwuNt8yEx3YJqxOqAlIGIt/EURNSbT624Lgap7TAtsmZ4UThDZX2+Za1a
# DATA 8+1NjPG670+YOkDJ2fwzthXqHNgEq4QMuXo0JstC81Kk6XQxITX0Lri296O/ECBG0j0aD7AC6BQUUUkxoSMrAdAsdvix1ETm68xU
# DATA 3C3kZtZNXTQvz6mDttfTnPwYdUdUEK1Us8OQukxCGqUKiYVqUKMOCQ8LF0vX0wVT1uReLLKLBvmHZQ2dZEq2Gw05J+rdzw/Dz6oF
# DATA Ny7Wgt+Mh2JHmKlC4rNoaBxIhqTzY07AkMB42jkzc4Ou6izqTmcApVgJmbsiRz41bDfkGiAbFFHkVAsWBQgo4MwJEVbVL6dnomfo
# DATA JuHYSLaNHPTHvotWwNL6LMyGUgNbYeWauouWgotp10i6Nnb2htTjpmHdmFQeZNQpDGya6txBAXXHU6lfzDJRARXhQ1Rq6kCecKuY
# DATA 2WNzY6EqL5BrIwsi+DWCX2NDv0a+pgW3RnBrXHJNaKUL5Mo0yk2VzdFfaYqjmjvvxjNnZazzbgiTcSXHXjZ6yzIHd3+bk4v2mpv0
# DATA yq4Gf+R0V+ysV3IpOx/JnSH4BjlMNQ3intoFOYeE7GrBz2IjuV5nx2xPuWX8IraFj2VDP1+hkTJPu57Rfnfz/Koe3+QwgMO/NF7k
# DATA zB0v4jyP3lHSc3LJsRzNW+07kU0ykhKvTDeOqnnaRdV+d1GtnBtViF5uGlXd9sPIyqfz4mZvz2Lnrrj41ZZFr+xFr7ImdmZV0Pmz
# DATA 9FyATP/I27st+xSxVe223ijmx3QEv41IK2RZyGMhfh3MLuXq3DEG95kex72tQWQV2flmvPbhLq1w4KhJhMlgzzO1cwr/UJC3lqEg
# DATA lvscJR1IR6cMpzGGd8J2jvEoDDTOwAwVKJvFWiCloROayZZSUt3eXw9pySF5MtwTmKXs2MJbeuRhTpQmSi/KbtQb/BjC0JQ/p3tl
# DATA PE8pyJ+ewfadjNLMi+rH7CgZHp+zcFwo1Wzx2PerZsvAmv+6ZwuPf8APWYlfKjDdyqWNMpl51UdtWCmxl8Mq91iH2Ig4oEnn0w7/
# DATA H4EXfkHaYJ5BCPog/l2kHf7z48+FR/g7YAx/Ez35myd/DaLhV0/+Dk9+jU+GWyiMQxILNXAJORIg4ufEKAJx+PXjXz/5ezz0FW/7
# DATA +vFvEY598jePvyYu8UvBICLIwDx8HmYYrnplEwup8CSeMEfxzK7xV0qHY5EYIpzk6M4aYVhEH6AUlUZAw8oRPNCTWqPneJDgGM5a
# DATA uOGHdhsDBgBBqwW0oTeZsAV23XDDhVK5OrShqSP2NnI2LHFHflm4n9tXvA73/qRv9rRsHW0oEciBDQepVPaANdys2LaONXznM/B6
# DATA puLEVWcIANigCpO8PpmJZg98tuz7pe/K9nnJ4hc3xuNZt/8JcZiPpKdMdRsUXSiTWWzXsuKxomMWgIbnV8HVVkuxZT0rnOH5aQg4
# DATA wzDSP8VIb7mFlxngXw5P4bUN7tsf2zca2i84sl/PwK7VspAHHrPwWbWcq4ATFlLJFQCSgAznb9D1EmvPORYTFKtL00DlSFuzm6hT
# DATA Fo9svtZtxVaim1bSWLyixXzbkEjovKxZ7LCruSsrjjIeW1Sc8OOklvQw1x6nLvrJHEcG4pHg32TIT2A2DIAlwvpszibIWQDJZzxY
# DATA zMB7Cb1RZke1WSuE9YDifB9r7oyQ2HZYfIlNXVavjlLqdG3dFHVnfqb1K9AKA60w0Aqvila44VCz0dRmU8v4Om38y5j427DwA6sw
# DATA sAoDqzCwCgOrMLAKA6swsAoDqzCwCgOrMLAKA6swsAoDqzCwCgOrMLAKA6swsAoDqzCwCgOrMLAKA6swsAoDqzCwCm8Mq7BersGF
# DATA dElWYdLrl5Pmc8QqLCw8X5hUWC+DVFg62Wu3Py0396rNqFnHv0fV/5+9d22O87jyPPu1PsXj9noBiABY9yqQhrQQRV3aFMUhKWt6
# DATA KA6iUBegJKAKqkKRQsvasKx2t3vtaG33dsRGdOyMt2M2Yt/MC1q2Wnf5xX4B4CvMJ9n//5zMfPK5VKFwJSmmuyWhqp5L3vPkyZP/
# DATA X7X0fmUlKkW1UlSuP1hZSZRSq7hRbnXTGDs8q5aLsatkyIZ60k8BfitJgF+1XEwR/CqNuK712FpM8Os0Os1WFpzo8QEb1cTjS+WV
# DATA 5ONXyhOf7rKZeHqlUJ3y9OqJnu7XSKMYVSr1B5WVHQytS5WVB5WVmUu6mIUR1otRtVjfqlWrqae0qq2NjVYuivL42EHtNxY7qF3Q
# DATA ww7W2tVGvX0kdrDZ3ejWEtjBNv7dLnnYwXatWq867OBGq1XZqHjYwVK10iifO3bQhalR+H9zpvX6FG6f2rdRxi6y5njqbW6iNEuv
# DATA VzsYbnrNRU1fLsCwanbiShlaHzcWMy9Iud19o9FWSHLdDXMvKtIOiGr6j/9MsU5nLqGqNZ1YKGrkJh/1QjNtqHjYwGRi/eACO6Ob
# DATA ba9CnrdXN1OSWSvR9yn/Mv/4K+7pxMFUsS6my2SK2TI1y2JPBOBgAA4G4GAADgbgYAAOBuBgAA4G4GAADgbgYAAOPmPAQZ/vptlW
# DATA L4aS0uSoOJO/8HyjcKlUWMTK0vz0UKpwQZdsFvN1XQ/JyEE3drJL8iu5dK0dPrgT/X//Z7RS4Kc2zv/g7CuSQNoanvvCauFFcN5E
# DATA S13O0clGDR+CH/URy7LkQYL1We7wDdMSQY8U1wodr7kx4hMX3F38S971un+UTXMHJdI9+pE7V6L/8av/zsRk8j5fLhUu6bci7smh
# DATA gY+0KLOAEAtnu4862x3OdP/Qz3QflxT2JJz1TrnYpmPCbrBruDtwspfN3td2yYWDPdbT4U/P0cjzoIClD7OfNQMsKwlwUgJY0l9r
# DATA z+rfEGqXNgR9TbfjdG1epusR59gH+GH0UM5o36ITkk1LpIC2mj2cB7+Do74iF2gE37UBqnD5eFePJ5vKTRzfb8ZSRrsUbQR9mGeR
# DATA Y9GclMJNpp7f69BUbjq5HdpEF69085hOwXo9KBhDwRhKG0OZETWI3gTRm6PMqCdDDOeWtlchWrQHDn/x7mDDKeLcdtoN6IbYjjbk
# DATA L6OhZvCRQ0wLLYpbdHmxKkmMmsSv0j1q8TgSkC/yHapDQzfktq/dkqOZMjP46y5VZ+gfi5VsfB6M+C5UtSPgvmbDfSEr1CcxWd+T
# DATA XjMZ9iVuR5WFlj8nXyvhuTKy3JW/ngZ4l1cWx+Su3JnCT7KlqsSVa+wVqF21rRS4cvfhQMWaBmMKxjQpx6KQlR32FCuRyBbeFC+U
# DATA yjKpeYh57QG9yH9DeRbslSXUi1SlCLbfIJ7vmhSEQetoqkZ9Vwxle+ZUO41ZHeQLO2cFoN3Gm9okcQZdiVkpB84N3FCWgsENniD0
# DATA 6fhXJ6652zPX3G09YK5Wuq26G7RFOBA2hQ2A6tg06t8jIX1BzWcrZgkl0WGsPpH0UbVvVIEuUtcsn5EeQxMXJaMpvOAGLDA0aRnt
# DATA DvZOX2WJnF1cncWjyTHr7M1ptDIzLmmdvUkBIpbjxgAJ8gFRIk1k91GsoNmmMrJQuhjE+eUAUbt9x9PqYt9eNKfs5LankvC8Ujd3
# DATA pKYfCv1NmCuu00ntb4xH+6evrWSenoLqujlzdd1sEtwumxkY62Me1WhLtfRdZ8Cot0l/OAJb1NrfaFJBC6pdO9qxuDjoy9NEow4Y
# DATA tT5Dw6judU14VeKAxwF7xccJNCGuzLTw2+krLZmzC6u0eBY+Zp3dnVxndj43o6IqB/K7uL7UH8E4fE4D6EIjZQVuqyNG5JFbZp4Q
# DATA b1y0JvXbFXwXBiGKkHHeU8uTx6ai3bEcnhPxhD7RLmcw7sVpf/JrpDRrjdzsGOU6Th975idDuNTzQR07wWh3UmtDhfoGkRzvYg/Y
# DATA V0FCBQOaXiPjm6ys+QCa3TKV9UbWSGHtqv7dGfSZbEZOVE0XS5g7FcbkWfCzeY8IjrbgaEs72vwmFXxswcd2ws3GiT65cxKc1iW5
# DATA rvQ4A7Jx08Z0LrbHCDU4J/JcwpNlY09o70uQNbefGhI3Iyth8/sRoLP4KW648r6KqXFHoc5qM3LYHlpvmQN3ybrARO3Nt3aOBNzp
# DATA A2LAnfnsAe5ysXFF/dqC4wozQ+40mofuQv6hjDGlIFOlWMoq5UA0N8TeQ/uEjM+uXhDsF8Pa4SKCNSXxRfXCZC9fsSi33EUw2Zi5
# DATA i+/CL1Nuq8htr+Hqff+eSmGKm3Aios6apoymhaW29/RC6nzX3UN4lTtw0mOY7+wv+5LPRtdZBwE6hOA+LEpPg/9P52QbsAbvkzXd
# DATA ueuMwQJp4vJKJm482rnj1aEhY4t67I2736pry4tN2FkkgEtUGILMpN15PRxj1NjCL01MbivZUqk3bWTY8RSrwo7DFc0PdOhDSB8u
# DATA lrFMVLN3x0OC3nVjezAS/VRPIHsGiNwPxHiOEXIYRTqtIc6Uewi5N+x3S4e/Pvj+8GPQ4QCRO/hjFh33+1z8Gz58jrs+AXLuY34d
# DATA 4T8gzwH+xn8/IjgO33wN7NzfOyTclwefG4V0KnztUjsVU3bAxD3xpr5Y5s3ItZnorxBGHl1v9/Qslorem7gSWf12sY0E4uiifoIM
# DATA 93bbWf/0fI931XdKV4K6zrb3ha47oEtbKaLiNIg3KMzIw7uAbsDDpiLkXqKAhmhNRPJv5UkEjly8InCDwkVz5PKr5vxgctgIk3d4
# DATA cGppr/b7o2By15oqCX4eQDkJvoLtiP9iTlDXFWdzdpgAlJut6s4cKKdl1hQzp8/BTddVbjllDRuzmNrRAQqWi20ossGH6Y3jrljb
# DATA m2M4UtFpMLa93Bu9t0jrB3dfu/UWfCEdQ8rg8XfkzajCjMUGomtxbwbaXH4bnWzi5PbBJwU7l5+ZgJ4L1sM5WQ8WS3dio+GZcCFe
# DATA nMFwTvbCTObCMa2FizMWtJHmFYYzFJ7MjnYeFDuvGAia4yYx3BfkUMGUcRO1KyFZzU8oFrgydsYcrrmB9zpXEC1xWIikyAjl0ur4
# DATA Mz5knuigUO8fC2xkgu0x06PK5PsufCZ0k45GMxPuCNIaGd+shYmhQB7AIhyqn8P82sVauScHHCQi6I3Bu5jRIskeVOW4f74c3bbp
# DATA 1gMKBhaWdgJn7BY9K2ARZE7TQkhmLA/q4lA6eAuFDOiJlJ7kva/uGonl7PSFo8MT8uxdBJGZJoFSDcy7wLwLzLtzZN7NOHud6GDX
# DATA NLP8wlcaZ+FRPek6IwDwAgAvAPACAC8A8AIALwDwAgAvAPACAC8A8AIALwDwAgAvAPACAC8A8AIALwDwAgAvAPACAC8A8AIALwDw
# DATA AgAvAPACAO+JAeCViuV2uXRyAF75qQLg5e1Az0TB83hxpRhHp6fR4nKvpxRKq41EcVWqK/VqJ0VWK5VQAZUpZDXv1SsnfnWjtFGq
# DATA lU/+6lLtxK8uN+oblfbJX10un/jVtdJKuVI/+asrhcdW15X6Y6vrauWx1XWt+NjqOtGvVxoXWeCJfn28V5+2wBP9+nivPm2BJ/r1
# DATA 8V596s5VeGx1nejXF1vXiX59sXWd6NcXW9d+vy5VaxdZ4H6/PuarT1vgfr8+5qtPW+B+vz7mq0/duQqPra79fn3Bde336wuua79f
# DATA X3Bd+/26XKxcqKmwcuJXn7bA/X59zFeftsD9fn3MV5+6cxUeW137/fqC69rv1xdc136/vpC69l0PkAYp10tb1VrhQb36Gj4mnQ71
# DATA jVq10sq9DSh0ua1cy95WoaOjfhxzzCxAPLh8sZZ4ZLFRLpeyKakWqoBAV7dKhZ1yNYLrpJAqjY1qp7pRz0WyN05EUy/HNHX153g0
# DATA 9Uah2anWkjT14kq5WKomaOopvjpp6hudlVY3pqlXS7VaZcPR1JsrG91mIaapV4rVVqlw7jR1cQYvbUiQvvN06ma7xaLH3taGOqz9
# DATA e9JAdLcVl7ftZgM16hKgyfBMYaJnox1r9LPqa+Qg2GxhGTUvLGMi0N176nTWulaXcVpW3baLbRFyLGGriZNcV1bwI/8pRKYW4fDs
# DATA DHfoApuwBVvKPG56GcYPjEyoqY1f020r9+tuTvSB2eu1LcxtA5hY0NjTvZg6UZDc3i5Mhq37NTXFHZ7X1sTJLX71AFUPUPUAVQ9Q
# DATA 9QBVD1D1AFUPUPUAVQ9Q9QBVD1D1ZwyqHluMRrthfsHZd8g1BEhE+yMW/riqxCoZssVW3t4XXLmKiiBGqN1ZVXQFvtQwW3bq+DsV
# DATA mViiDbIKP0utKt9ylaeyaQgxMWx0WRobxLn5jZ3SAtKZMLog9ijMttrQh/d2DGwk/qWmLxjstflkqUx+YDOXvrE8wlTdQbBbrbJA
# DATA 44gHVeYv33vH/O/K6o9/xP8O5TH3L28i7DfyOO1St1EWTk9VgdUPHyDwCYGZV0qL0MfFsh+HgRcpGXel+tE9SYosY11a7ls8/Z3x
# DATA JnQldF4UAbLo9tobVxw2vtXpbc/zDZfSxfM8zncKTf7V3ksKrX9J5H9iHd7UU/QBKoCDRT4fYfnx0FuXRyIUzT6Sg7NhiXBWUMEL
# DATA auqp0KG80LQZauLtUZ4PijtOTUiVhCjZYoD0Ugixhiy+fXGaOSUF3OtOsGQ/dAsNSqSl5Glxd9zIF65yZqHjKqWRQ7EPkwEqufiS
# DATA N5JinQjgOUgIdASduqBTdxydupSYS1CsC4p1OZo/k1kWT4qSHYJz2U9FQyuZJidlt5aUdNscUxqXwkyTtNsM2KJP3myv1TOP5vpO
# DATA 1FitWJXQaNOSdEm0VkaOzl0HTalbnJowtNiEqzfcyk39XOdto5gWk69oAw+EUE8MIFE33MZZEhX9PRGo18eNqOUb6Zxvl7pXKRZL
# DATA rSmjNkfEVuTdKThPKlshzR1q4yMrPRrXlkMoR/6A19hTGEDLynpxpHI3Y6aapNQn+X7Z2EUitxcr3Zqp0eb/jjOkImtIUbGOeB9V
# DATA KsZ6WKknpoR6omOxHP2cM2fmltbWmLrFVn/MmCvLkSwaEhOt4oEVgKqe2sUEVTi2KGBcUqFPR26OsYJZ6THBAirGq9xZgtG0Elkz
# DATA Q7yWiBnVpbO40sC2gWEbSFsZDEVNjupno/EuZ2iGHFPPGW0NofLe+A+VZoUr0CoUe4aLr919U6l2cmk+hOias6h0AtLU01cd3e2I
# DATA I9OmTcCuTc8UExCxP+VI2+rtTcu2vJ9vexeHyeCVGItgkUKibcZv0IMSeba9VQUUGlRSL1BpqCLahSRxY2tXak6k5JptDOE9R7Yx
# DATA gnI2AypDZ+FPdoERC8pZ1o0AOptxL3OmmlDtrClnigFjzvZgX7y+aciaKoP98AXO4lknGKjBQD2OgRrM0WfHHJ1oZj7hwsr+Bn8W
# DATA YbadsFO1x+Df8B9zQqKtYizU+BbR6zEorCdVfvnpUhM9CujghXIobk5CZF74KQbodE+1x9ESQV6NQirIyxw1a27Lp7z+kj0mpr0f
# DATA x/x7OhE2R/v9lk2OUV8CayJ9ykw8+LB5Jgh5e/fKB8lXCgJmA2msVvZLxmbcssrTUj7WGBODLV+82VhlVh5YeB3jXc+WdAxOTPa0
# DATA R+1ywWG+kgZm0hz1HHwpfEW6Lbw07rHlZ/W2tVFkiF1HEj765sUIF8A7Ybo0N2B1G8BHqr/z9Kt2BUsABv34zo4Cv1GajoYs3U20
# DATA fJuGiPwguWoRGXBS33c7A6gKA9Ao+x4si3j9IWpmhrioMskJnfCk4QhRECbNdG5nLaaR0pJkU3s2uWbx54x9rh5sfRpmmq4wGAmh
# DATA K07BknCVYoYqU9tTEnZrCCOytTc9YddkvyEa0eLft8kzX+pKWizwqMmmJGXEknw4FNVs+FexZMNPOOE7JPVmSmqu6WIvm5pnUKQ4
# DATA cJODFX9SKz7d5IKfOfiZT23AT1wunJ+f2fHE0zwOh1V7IjFfF8Fftju/+AGkaY3bkV1wmDIIUhxZX+sRPOP4MW7c875yAN/GUQDm
# DATA 4sxAY2f0vy3DIBOWBBjbC2LGslsmpLnCZpedvxnH/WQGsdmH12We/Dn5Wta6mG3it5/CKM7mTPbSXe74SRATxjCfx1b6kYhp7zHJ
# DATA MrBfunRWjqqW6jE407Lrb6B/SKp+wZgQ9FcUwvREu9s97LT9JuZNH5Xc8qyplUCOeAADFXmEsSOVRkbn+KjxvXaSM66fXeqAdIfF
# DATA ZLdp/KTOwKS+blHJMkAMO7JnYT3TTy+g2u0V6AC83UTY0BYHRQytSUa1y3+bcBoxu2SPwKMMcWQfksxMhLSOMsvRGr9+gB24xCaZ
# DATA WEJgRpvdjEj3I8xRh66hZjLAo6kAm/0RA9Zk1SErNjWiZK/CGErDZs/Qm8iSbu7qSJ2qz9iBYkbHOIgkUbCee8QhebJc5LjatYxS
# DATA OKYcDpPssKVBTMK0ag86io8yK7+InKiHbGQoDEGGtvYM3sfNQkdzsn9oqyYPmD0eARcFL09v4CGzD/6vw08Ovjj8LanWB98c/g5E
# DATA 60eHn0ZkZ+OHPwGQ/WmWnv0vgGN/i+t+c/Dd4ae4+uAL3PxnXPvx4e8WI/z1Pe78IwjcvyJFm49WkvbH+PeXgGiTow2e9sEfcAlJ
# DATA 2l9FuIq87t/hsV/isY94N7Dcv8VPvBOPAIMbbwOW+/CXga795C8IMYgNdjpLJMspIstyp2SswqE3AeFtyzaw7JbfMjNE09q0i4oE
# DATA E+cUzDg4nwwvzNCuMPoNLdRe2GCx0TqVon2bN2EM6gR0dmK9Fw8PFw3P9mrk/IjZplWNvJWefCENc5S+egNno+IlKT5IY9wA52zr
# DATA LFHZeK6wq3t2JjOhFZlF3TPKyp6h0s6clH1ta0Cd+iYh5phT+9Z+RQGL28kQJWU0Qb1lYsDV5wuLBYPUgw4O0SGtWxImBftu5Hup
# DATA miMdDW1wynHa32QLJu5Nj4t9fWTiA/Y6TOunnNYt3vp4s/mz4bm9wJn8LCfymebxY03jFzKLa0t0WY+jfR9rVzkPQLXLo4aHTsqe
# DATA DN7G4yP1vKiRlMjDpkhl4MCN5qHLQMgt3bLV3Wcsz5tKph1u7e9t7cQV5sVCNm1pGGQxp+JZiNQ3B5FLroJ3LXNZUgPGsvaafDgv
# DATA HDPyowh0j5RMLIrOuoVlRlU+CJtUcGZAI1/NOajUs8D0gJ1aD3GuHCAb5dXqjVSfwhZpi86IwJcOfOnAlz5HvvRMU8pM65UZDd+L
# DATA sd1PYrqfgeUeQNIBJB1A0gEkHUDSASQdQNIBJB1A0gEkHUDSASQdQNIBJB1A0gEkHUDSASQdQNIBJB1A0gEkHUDSASQdQNIBJB1A
# DATA 0gEk/cSApCulcrNaPSFIulvuFrrVpwgk7XacZ6JH++VBFyvgULVC6QGIaq/h89+ky7FTXcnBWzWiYqOyVa3UHjSIt2okb2sV2/V2
# DATA MX3bTrECFhVuLReWivWoVMYfUbmxVKlEZfw/fqsvNaJKOSI8q7hUbsh3JV5ejcorUbnIq/l1IVqJKo2lUtF/q0RCJtlW5Xa1WSvk
# DATA sa1y2kaV6ak/KJbSgLaN2kZxo5X3lEoGxudT0spJZLA+1wN41eLmW06SzDvNan0jk8JSqXb6FIKYFKewWj7jFK6snEEKG7U4hfXa
# DATA 2aYQLLfTp7AsXeKcarmCTnLqFFbKpfOr5WqxcfoUgkt3frVcXSmeQQrrjTOu5eOA9HQSsiA9nc88kN5KpVosryRBemlsnnzTTIP0
# DATA uu2VTjUG6dWa1U694UB6rfpGG2t0B9JbgXVcbpw7SE/CP5emWffL5RSf7iPvpiyLLuESKjaSqx5bCGJj0WWLsmfQ4/xSqd3ZXEg8
# DATA OUXoe7WDeb3XXNS0p53fZXF965a3wPnS+/fmybJYm3VPbdma7+LPLXtZ52MiG3iUsNydY4FHDKwvnIFhS8fcAqrkOaDFD+c9z3jB
# DATA sng+05qStcHK8LwSdW6v5IdDZV6xzFTDZvVW+TBRbWfwaxhWcbW1Mhm6F9fwol8nU1YR2dZmsus1I+Psnl45shRgq5+4jIor6njr
# DATA 0QABDBDAAAEMEMAAAQwQwAABDBDAAAEMEMAAAQwQwGcMAsi2YBaKq2KdLjZ56HOREr7DRZFhwzEWKQ85HbaqraXX/s+r/HGJreWq
# DATA PETFI1bN9GY+Im33EGSzWFmsYYwEvC01QprLFhbs7e7qq/I61xDncb6I/Le+HfZWzR3eqLdwtT+1lAiQszNWnD7zHp0lP1h94QP7
# DATA Bh3J8I2xcz8wwxn+R3qdv8bY5dEx4BMTJXlVDgFbW1EKdCGVq/7qC8iQHL+kMSrrdnY/OQfHLCzryU+D+cOjZVQyELwFMeeSy9B3
# DATA 5sx5Pw4UcasE/lAlZPWUMdqjMvBu66FjZgGHUxVz5zK2JxYvkXs/Mm9fUMs/v26OyMneYHNzO5GTxR76OVuRZkkeeo+f77sqMEDF
# DATA waq0Smv7j1rUeWR2FxY3Ez+9ikUEGvYAUxaEKnCMb18rTV6DtxVexHmVK/BQXt1c3sS1NBZ/zgvWxKif56mFRfNADUPn1wv2asjs
# DATA wmvRpzzGbfiw7g6S9xaK2XsvLRdqTBAyAn3ZvflNPsx+0KuppId9KJY5rxQP1Lz+Ndidz3tiHdWkFXhLC1MEEwl3nOcfl4rCbAQu
# DATA qiFVKpm3v/ykcVXa4qq3kGFNL5YL3IFTACTdKANpax+ZNYko41sEo20OH8Zt/6ppGh/ZPiBL4D2GG0kVrl1bfYhQ/MHDZTlVLu3y
# DATA g71f/MJ8+bCz8V5vz/9JR4trCxB/h7TM9eFQWrceSffmaeZPikjbwS9+wfXg2jUkCEL2OOyrxcdxeofzZE5jPmYvAg4q7kQ6PmpH
# DATA ufqRrPb9MtE60jQnzYvs8XUVPVIFHkof6iluHByG42vP9k2MO24pmzPUyfm4HuIs9hODHqvM3aZT3oKXSjzU1ELOI7nHj1vco7z7
# DATA pGhf1F6vj1GfmjtUG7RsgpZNnpZN8qB1ELUJojazitpMFCA/L7Gb69x3kdmVahP9ji/bYoVvHp+A2kWojKspgK/v8o9ontUxuozd
# DATA FLjXjtKxtve6wcl94SSXjWp4WhJaY0OMJnRpmoS1PeaLZMtxXSrG73PIkvIeiHAGakc20LZ0p0mqEw/Q65MF4/aTvJJwP4pZKlvW
# DATA WjayBCrIlcmCsB6cuCjcpXHW5cZiSt16+ruKs7+rmCxm3lg61rtKs7+rlHiX3Fg+1rvKs7+rnHiX3Fg51rsqs7+rkpFaf6F6rHdV
# DATA Z39XNfEuubF2rHfVZn9XLfEuubF+rHfVZ39XPaP//kLDvcvqq7g+PFFd3V++/gDE1O1UoUgXq0TkzTYY+95TtBKPzmAppwOYzpBc
# DATA PRCbLIv0HUotDRNDnj6huBiVF6OqTEd1UrTg6RIdKUYQyKMVKLzjSGBewjBR5ftPI46vAjPwZL+ctz1WlcI0xXWDVQTjJMhnqtV4
# DATA fD2wGaTMn34xoQBtDUun6UunsFL6Ya6UjgtifeyyoBLcFcd5nQfC05PfPGNupy9emgvrnIiTFQ1BOXnoeqpyUSgzPgUr+wSIoz4l
# DATA YoEzyptHceSgNa7Ua2nXy3piB6WDxTRVNKmS5AytNaPQ2hyKyBUdozCGeDfMKthXwj+VvRcVa93VZbyEdlGHket0iWpa5A2momLl
# DATA RlnQo5Lg6wWBk5GISgXaJJtM5CfxcmHkUJfPiqEfvxRp9olmZEo79iIl0x+PpZRolsFYCsZSnrGUGKqCm/mZdzNPNLIev6a6bflo
# DATA zk2Rld6nB6CP6yQYKdZY3x2ya1IGONXJNsdYH4uredgxGtgZeW90F6cA7imDD8wSX9pQyrGcsBqyIuruOsyrthvLjITadfrKnDah
# DATA xRk1Hwx6bdn97A96I3GJD62mtg4HMXg8zphVdIMSN6boqIunqYj6SPZJ9SgxJ99tTctI4hf5kH2nBY6RZbyBHdW98Z4abiIjR+Z3
# DATA 2xLhmGKwdY3ONvzQOJW8uyUOGIOP6yDYgVfzfpQAdas5fOV74mN3T1Nsjb5Rg7eFcgcxM2JGjGLp5+0BA1n2SPPVALzdpkANvWHP
# DATA AvQgzs7CxKN7u7sGvM1HiEsOUZFj1a4W9HZTr/LrPOIZCY7FfZaORb9rviVXgOg96MjO+JTs3WzSrlFu8ebAqc7zWzG3UBM0i7WC
# DATA LXYeta6NHNoQA+zqPzT63tr8ZZfcVo00/UgLsc+4zsG4RQ0YwaCr7yo+xBvnTRnuDpqOquLEZyjL0/Lzisjzi2eMGzwZQM42LDpZ
# DATA gnRoLaoFahThB5yk9mQK24LJ4BuW6JNcNIipN1LTEJd3eUKdXcHNg9ociENUTABf9F5H4PNseSjGHa0kIU/DstxkU94miR6JGfc5
# DATA MXNPCU65dCbVnjqKFPSStnPZuWJ6tES1FMZpjzCTLZNNIpDWG3WXrOOY09xEr/I0J3Jyo8TVwpTCi/3K8spTvraor8Uv2q1c5zvb
# DATA 18h2iXaamIWlzALpRGf7NtkwuS016xrrHgcdbxBmTznbt8rWCeO+J3fM5Asvj7dP6Yv/4a5+YsQl3tYeDIYjn2/5exAjf00g5eFv
# DATA hTv5sRAuf3n46cG/kygJ+uTnWcDl74VgSTzlLyOwJ/EfgVl+DTjlryNBX/7y8Df45xMlXJoH40WCtQQUE4/+1tIrBYyJy74m5fLz
# DATA w3/Ab18FhOWTv267oystnArd66gpzE2jwRjOOWHkqMy0mV6xc0Z1DT1F7BZi4761XWBKcdZrCrxVJ3yxYEa6ciMGhWZhU86gTuVX
# DATA 3pGIC4yFONXxLixGMaICyTJew9lR4KIxlrkVc35AS2mXI2/9aJupIo+SF7OxuktvmZbL6e0saZYwVkVIwexhaqwJusRuIFnOUFtn
# DATA DrJcM6FV8Mw295ceNrffi0lNMKvJ2yH+x2SLtm6ryeNGmGWHlGczeB3An3iYzEKj+gCQj2QDHu1yX9YGhoLE8/O7GZLlES1vslmS
# DATA 150eF9HyiEwEnmWY408zx1uY5Umn9mfCNXth0/r5zOozTerHmdMvYErXdplTAm5Cf4z95zwIlzlZjbAOxV/CnmuabVLNLlO5KPuc
# DATA TRZ7r8V5ljmW7OYlWQKfzc3DgYICdWza4L65pLcpaesnUHuzwC0Tjm4myWTDaX+Ku5uhfgD3NWUPWJUPRkoFjN4axSaUzvyw3Bjl
# DATA 3UXKejQEFE3Y68vekqNd0trp6QuMZ5iVJhtZax4a0vhWoZ7cGSKoucNAOUlFMxLTRALsup1Auwy0y0C7PEfa5SxTzExLmpls4os2
# DATA 709i3Z/auA/Iy4C8DMjLgLwMyMuAvAzIy4C8DMjLgLwMyMuAvAzIy4C8DMjLgLwMyMuAvAzIy4C8DMjLgLwMyMuAvAzIy4C8DMjL
# DATA gLx8YpCXpUqlWa2dFHnZ6KxsdJ8i5GXOzvNx4ZeVUlSp1SKUW1QsF7bhsY2K9cKNSr0R1RvbpQZAgY0U1xLXbmRxmDvFFTArUdDV
# DATA 4lID/16JVmpLlepSsbgEYmOp+jdvVIp4dqO6XSvDc1mPGvUIZLqlKi6pLAF9WVxZKlWXyvVUnQDMttHO8gHLSHb9/WIVVEw4RhrF
# DATA qLBXARSz8KDeeK1STj6j1mq066XsMxqVqFopvL9UKgC5iUSVKktFlAVSVGVKlxr1I8iaLnEZjl6xoa9r9YZcLbWk+muSiKglVVvU
# DATA ljtUUGEive1qo1KpnICWJ+3X0vK0K3i0vI1atVMuzkDLq7U7CVpep96urmzEtLxqt0bb2tHyyhuVRimm5TXqlWKxc+60PGn2S9MN
# DATA A/Hup3zTqCqevfzIe4C1DRLsNM10FudmyjXr/+M/6OFXj9pDyDd2JsHfvFQeTeHzIXt64/Ege5UsZC9+zDEge9YBObGM/JI2BWow
# DATA dqb9+R6jkthpYgy4SWxCGIGdu80GV2Ey+y4u10W/qKaYE0eUhCPaBfhcgM8F+FyAzwX4XIDPBfhcgM8F+FyAzwX4XIDPPUPwOckb
# DATA TyMsWZsHeXxx2oQmCCItIZEbyh1PI0cf42iwvfrC/HaG72RyvGAHshfxmA/u67LmXsQ/Fi5tJxuZtPyF5Xexh4gHvIP/kQ911ZmX
# DATA 78zZY+dxWpb3PmC5vjP3cuZEunnAJf5tSVHXXISCfaoFP1m2UlAIDwerpxysDgeqn5ED1cfVC3+8B63FLxm70rI4ou2EFubmYNDm
# DATA 2eJI/ITumK2QJPiQKTrbj/t89tNwRlH+fcZa7XkHyc9atT3/XH6ufvsMx+RjP63TD++oQB1r28pOmsbhNGbuYtsNLn64YPpGyVub
# DATA mpyAN+43IbKobmDyfHl8cnyRMsiwNePOLmtG6pnSA4xTXHRM2wPNqnvIh2tTk1ekD58fR0Q800z0QG4ztk4ej1jN4zjN6u4PBlUw
# DATA qHLU6OIGFQRrgmDNSe2oifba+QjZyJhuuwEsKdWuEA2MrQFI3AiQ3PJExR+bbtoZACwxL79sZGi82euYmsVqDPAhZyhYbOZ+O5nD
# DATA GSGF4835ecq3Z6Ja/LbIe+vYiNZIhRSOfOcgXPwKbXV5UR/aISjHaNQ/c/lgES1+vQ93V3NP1cv3TfYeMqM4LEQ57i3YZuchWzwW
# DATA TaU9y50ZiwZ4qjec7XurqjxNie92pCL0dp7D9He27xL64y14r0WKiTtVwrdXWRhhGy01EdAyGu+iQ3bOWI26Hg+iKQsa1dkkD1YZ
# DATA IGpwn7FEdIo1GS/L9JFJxyRuslpB0c6+Mz90tHE4yhgA6Suqu+2gWFGeiwO//ZgutB+rT+mEpieORhOkpVoELFpdKU+XiqpAIi4V
# DATA 3aHAN5zMAl6BzM62k5/qGuoByn7RKWQNzOhsJU258bRvtZJkRTQcb2xQJF/qRZjEbCYIZiW+WOcB1TgajinkFdlCczpexr3Z0Re4
# DATA ze6m0U2dDfX4w1l+eAZFWICEBUhmAZK0MMMSJCxBkkuQiQuLx62laXgdwrTYQuQxlwJNrjB8cexRx+juWSnIlFikoHasOqRBH3V0
# DATA MePpPO75ApCcK7cfkp80VlxIWuJRe+wYXRljF2rhQSdH6XFWtU3J7S7IMdty4M6me2M/Xh0Jd3ljjPMkTovPJEYcjVm3sTk86gHo
# DATA LXpbd/sFWMW/jIVlLCD7YwzPdt+IisCWsGJkZNPNWY1ewdTtZSUJATfvdSEEtErN3z/VwAjzcu8KN7L6d/10ICNsbPhxD55zLLqN
# DATA uU5sy4Fx5KYvxwLVHGZ4Vf6afCV2inc2JKH8Y/J1GJgHDMrCldf1z/jay5q3F1KYcmtr6m68b2pyRpliaCZql8HA2u3NGenYckbo
# DATA slueSvCDLlRNOSbLIQXmkkhqNxxoZIEubMdyeSV6b8dlI51uV6hUjiy/cLsnrKZ2R2BC6K1l9RLsQN0SepoKv+RPtBKdFLvs1Siv
# DATA C7sxOgV2VA6TUZIICjV6ok2FnlvxWAGK953ULHquLIute9tIYUa0zIx1aA5qXWwB1o5RgG9jTbwtvnuc68ByMS5CrlExMBDF5Q90
# DATA ZpVDTwmGhXdNiA5GsmuySyC2scRW0mzfGWzwFox+HW3TqArEd8mmmaGASV2cRXF5veSY5bUytbxcl9MCe5OSn+gXmx1XVPQmyDXJ
# DATA MnIILi3I5ehtzJkIo6ZKXg9G2L7xPxmIGIZzpcRptIq6wyxnHtOGYNw67bMoKjfwHLOg6lMLyoxiWkyv0Y+j5nyv77UqeTUaxEOk
# DATA ciSOmOZw2+yeWt8MnQgMg2tSq1Z3umSZzZ/p/dvcj/2FHW4BMiZfybkEjsmYJ/2QkrqCrpCLHmufrB6jT94giI5jGvrdEjK9pJAr
# DATA 19r8r9HdlFpnCtLbeetgz5Kbe5YIh1tg86v0sJSn2iIjYry8FfnjbGDF0uwt7AakOThHbuOwAd0EcRvbxi+xhWO8u+rww+oWXVA8
# DATA cbGxxgLBCC8OK7uJajZF1dqiOjBP5AxMG4W1oi4o0giHvVZuuSUnYo2t8ydi940WwwuQTzZRcFZ5WkwwE51Gp4ipSUOJtuW9fBRD
# DATA 7IfigIhZYrs47gZb3EeJ/TcFiUUHXxw8igTrRfrXt4d/B+bXtwdfZjFi/y9QX18vHXxDANjhrwgg+zNxYaCBfQ682Hf492f49/cH
# DATA fzz4PgJLTJ7OR39J6Nijg28Of3fw9eEn+O+nfBNZZHgznvEIT3hkwWSgkQWa2FNAge7rzg/jeFpGpT6mQO92BrvCbxTAukzt6Htq
# DATA ILYHVD4XbyMnGs8lbcRw5SqO0bGwurwBI0hPJeTFeTyVKvYqzSVht/f3A07M96GYgeCiaWLJCjlfjBi24+I93Ou2ldpfsiwxRJft
# DATA e2MsP+pM1xmeJU+suaeIAhw3xHRKCxaWLjYEAk5s1lo7c6bYNUjWcNexoxtg+zGgurkjkfayBbIt+yRRl0uJSLhwIvfndjlI0t3B
# DATA oT8ufjmXyD4iNEyEvgFPVmcvByN2ZKObbJ0k+tLjY4gdmYPAEQuz+1nM7pYnduxJ/ZnYFLmoCf2M5/OZN0OONZtf0GSuLdIvgzjc
# DATA 6vF3nfNAifl5VcewieDAlulINh+SGWUOXCptZXGTaErWXyeDfRvaf0JVkqzh8N57JlaFCej1eXKMx/hMkcyGEiPASKfqB+R1GVhT
# DATA OyY7abPRab1lbQLCpwYMtKNNwL0t6K3k2QVj6i709vLsAWMNCPiIdgB3r0ZwkcTp6NE5Lq0J7WubUdqMIRvDRaJ1NkBUx7A/Chyx
# DATA wBELHLFz5ojNNNPMeAJjRuP4woz8k/kez8DEDzSxQBMLNLFAEws0sUATCzSxQBMLNLFAEws0sUATCzSxQBMLNLFAEws0sUATCzSx
# DATA QBMLNLFAEws0sUATCzSxQBMLNLFAE3tyaGKtailLupqVJtbtVjqNp4gm5m87HxcjVqyWo/JK/f2lcgHEr1pUB06rWtteqhCrVXy/
# DATA WCwvAakF2FixUIrqpSWwv4gKwxXwlwMDliy6dndlpd7NEMYI+KoUVqIS3lGpR5WVpRV8UYqAG8Mjq1GVGC/gy/DsFb6uvJJ8bLXW
# DATA aDe6OWCucsEDc5VWqg7MVSwk28NGpV7p5DygWvEeUPbIXo1sk6jkkcFK9ePe75VLuVyPyiiHUjVqgKGG7O+UKkWUUcTCLUgRT86I
# DATA X4u4slKtblXrjRTpzN2QIZ3VTsApk57hOGXSyTxOGdpRvd6cgVPW7JYTnLJuqV1v1TxO2UqtW485Ze1Gq7JRiTllpUatXKufO6cM
# DATA QZpHUso4v9jrZsB8eY6ysrjJlhuyPcYpbSFLAnNPtpizxEq3UgWWC/+UquJ0TKC5tET1CSbBsznVTK6cY63klrupt5cq4gsUN17K
# DATA tlHP0xSEl83XYiJ9U6bwxGXWBRaQXQHZFZBdAdkVkF0B2RWQXQHZFZBdAdkVkF0B2fWMIbuMxeFxuHACYrT6BrwDy9gfwcKGZt87
# DATA czyMhdw/T5PmsvlOzkfxS/2IZRYNVfQasT7fmVvbxQLvA7ooOzhuAzQWH30JpdIdq1yYHA/rejpX5qyV7CKRlEWklj3M1TSHs6hB
# DATA xkfqsZumHNLmARV3Bkv1/gJlKxw7Pu6x43Dc+Id63PgkeK0n4BiyuO+sv2s6ZUsFrFy6c48q5/C1npTDy0/VGb7zAG4lj1ufMWkr
# DATA 1RhOitjyHKnxIXJT0jEWhPKMKiBvVFekuKA794os8EVXzurQSfOhUGjf6M3pQVjXfB4ixgkLpoc87dzZxCFtyPdZ2bkdyokOulTD
# DATA b4+H0kCbcK8Y6XtzJl7ebROwBtsaZ7L1wLtNgqWEoXi63CTdEC3OPfqJIglOUcuEW63bkjfq2Ulf4InKjQ5fDOc4PGIbTnjyGTnq
# DATA 6T0j2FXBrpoi1uY3rqDrEnRdjmtQTcFtnY/ey8/64J883DKKAxvNTdVYo+SGmdiKFy8ndgZ0LdmBMBEg9ruENrws9PHtW33qLXSM
# DATA DItzi0Xz720upEhAfdkHikE75hFumLKfEzgkZBpDMvVkEBcncS3LHLMxsmhIjhpHjOWMf5wgZ69+CAJ9fMGWXYa4YrKfPzK99v54
# DATA XLVfxBCuRiEvzX6KGa7jJ3lKgsVTIpQmuqtjHRsW1BFpNbe6pNrPCVzY1HQWp6QyRVAy+0vsrcbpomrk0tQ9ShIbFRT5JdbUpNPs
# DATA MfpavvFXOrpAlV5ygPnXMFsv6yNOR4HymE1e//aFj4w+vUG8NNntnT7gdbqe/A4sHVq0Ujof9FTFRaY7jjjWBfX+GKMQtcpH402I
# DATA ldBqJzBCdibMADEYEmNBqJKoSnMWlof2CajYtjQuZaCJb9z0OwqowJQfiz8eVUM9GCoENzcdI5YKVDRORzqTt3tdkU7ZU/0hUXaO
# DATA TChvx6VH5egpTSTJyFEniiWJRFaZnkYmJmruos1xgpuV7fQDMXYTM1gwd4O5O9HczZg2weINFu9kE/YJUTi8Jup71CzucpKBh3Aw
# DATA ke9k+bKxFCBC6nqC6FicpLr3ijIFM9ONCJttjntt4gzjiRFPQ39tjwkglOktbQInoQkZgUN3HeZ1xzS1vieZ6t8STgDns+EAU0dz
# DATA z865YofvoIOPaUIZO6C5OexYfGV2yjT6h3gSwvj3XHboqspMnCINSHEZ8Rx1RBMOG2Bs0EjwVZ/absmQQKcwPIrv6BFqgFKfsCJQ
# DATA iTecbmJ8k2FwWn7urmV4MZBTQSEfdIaAp3RSEFQtcKkYEe3zhAqNlwz+ZXK2ZBgVb5pAu7Zoc8lVAjAhsZLuuhudPRlnJRs0bZp7
# DATA KX8bD665xEZyuIHsk2l5XLNylG68t5l8m6s2y94xYz9VJhdVc8+CiXgL9x9R0dujRaFjjBy10xpdaibd5MM4Uu7TBDOBljKzDGVK
# DATA 2qCljV3IVlNr0OAzWZSZlu5hziCp1wKAaVoub8qRYmd+Cb7E5nNNIj3NIZExZAibBkW0Y6tflo+GlNMj/MSYr30q8RnxT4+RJllK
# DATA KlVC97HTeU8oIXTLCs+DZSmXmmZhFSsTfBnxnyo3hGqLdBBbR3FzJIva5ibOdPZGGTKHGGJH6XzfHWBgkvKMhyDpNccmRYtP285B
# DATA Z8KJ9tzcpjPQvS1O7HMgQ7/B5mvjYNBdm2y6qv9ulynnQIm+lnCWs8+ivpUuew6k6Bu9PVmVIRZJhCAVCmmYNTJyqsDkOcCib23r
# DATA OzlASm7jziXLrPY5gKLXMADZHs9Rqu30daVK6S0ats+YnfxDX795XBzctTfysTj/SggOODaPAKn57vC3B59HoNI8IvEGgJvvwL75
# DATA NEvG+b2gbv4gUJvk1QdfCSUnwk8fA4/z+eE/mKf8I7k4+O77w1/zDrzqU/zyLV74VXT49wnSjgfTCWicp4AsLGA2p12rjCx6fon0
# DATA WNQwVOUCd2XYekgo90NjUeEYA22n9+hwVpzwnmUlCmRUJlEyBDe3pxNwsJHZlbcE/E1ijSn9/aLpN15lnB/6RrMWD4vSdrqyDktf
# DATA ypnDXShLveHW/t7WzlnibiTIFsueLbb4tqwIiNyTUExeHrA3R9bYmfNuuMgdbHCNKe3MeqwZKWKWwzK+ILBix2xNxYvP3khd0ZkY
# DATA atVPF9tW1xKoLYxiXNbBdKGDO4O/md7+JhsfcT96XNib6SkPxJswaR9j0rZgm+PN1c+GL/hi5umznKZnmqVnn6TPf47W5ucy7Sbk
# DATA i+sL50GqcflRQvIonREbfxEHMYg9gcP7Fgbj1YmudDGhcbLDCVBmVCjojkgxMoxlHPMYKpsinl9txvUoO17CspLHz8atMUv8xBzc
# DATA dM51O3u7eXuEC9vj7Y4NiZQtLHoVo9EuqNgd+DVt+mN2sXG0bvfU9Qr/Fx21e/sJV6DJh+B0BRMtKOCWZiqZoQCoCYCaAKg5e0DN
# DATA 0RPHTGuOWezXi7G/T2J+n9b6DjCaAKMJMJoAowkwmgCjCTCaAKMJMJoAowkwmgCjCTCaAKMJMJoAowkwmgCjCTCaAKMJMJoAowkw
# DATA mgCjCTCaAKMJMJoAo3lyYDTlSqfcPimMptitPlUwGrfdfFwSTbnUAAylsCX4mRIQKJXya+VqKVkcrW6jUM3yT7AdgXvrPy+Wymn+
# DATA Cbx3lUYe/0RqKfmY8goYNZXSfyiugMlSgnOjVI9WAMGpNiKQWOqA4FSLeFc5Kq2U3y8Va0tFUGtWSMypLBVruGQJn3BRBRcVcUPl
# DATA P5QAummUojKeUG68X6QXuRJVcE25lsgXsCortUIWEKMJAhGGdJ7GTrGCcuGLagXieVJ5ba20V5qtvLwa9AxqsQfzw7BrKoVqzK6p
# DATA rBS8BlzRD/s5rbnd6tRa3ROwY6QhO3aM9AmPHVMp1ZvV8pHsmI1uu1tLsGOQnkZrw2PHlGsr8iBlx2CQWGl2PHZMtbpRrpw7OwYx
# DATA Ld0j4TF0Gn0UX+ooLx7HxeQu69gT514J/238xDe362I+xI88Gknj82Yk2E5ji/NS4VxXyzn7p7CwIm5VRjX9J/G0yFg0Digjs6gb
# DATA /RPkGq3iVI7xTFpGUVX/ca5RzXaDxpXvzyl6ezzmEXUUWBH/mP9aC1OsV5kQJ9JqZqjLZNEl19i5BTHxQQFqE6A2AWoToDYBahOg
# DATA NgFqE6A2AWoToDYBahOgNs8Y1MYahFbaZ27hxWmzmcBv7Kgvpy7MbYscA3OH1sjkzGtUqy/07Oi1KiYxODjo5+/MXYvVvHhYxZNz
# DATA 6aOEjaYLl69JZo07+RDODYdzw97Jl3B6OJwePur08EStyXM5VfwSWy6V5uKHu5PFj1V/4gz00qk1xzcjiuE9OeGoffaEWnPx3HJ2
# DATA anOdzrZR5d7QXRIUiFUfNI7uc5Cds+eNDbhtF7XaHlJ7DoLZSNH+OWjOvd7noeY9HWFHRimb9nI3Fqg+B/G5u+L6MnmECWJGc7QJ
# DATA zB1LVL9un4Pu3G09SkwfIEw5k2UHFziXehXtuZs8a910AnTseTrD0WSBeclYKGwznLH6nPHAOOn4WJMxoQwQH261GXGnZlFgHAL2
# DATA EiOIJ1Efi8KrBDwlVFOH9WU0Wo7VNdvDfVvQMaqhuf2Q3MKdjkjI8xJuVMHQ2N6G0Gmv67rDInEP29m+aFRU+0wKJDTxI7aGMUpv
# DATA 7+udMrwAe6TJsUQho1YrbVBV3tnZ6M1V7WosKrjF/sA8AL0DydT2skXf4NCciKdOJm7tYkqZJBlgS8Ue98cw2efJdwkzwHwiUgCY
# DATA qdMSP6mZ6naHxwHNKW5dtOoVOu8cLRv/lJ88DsjJYL/H9nuw2H9wFvtxkZKPUQdINvPdRvR0juQrPZE/N3AUip5j442xvFMgkhcs
# DATA H/TEy2mcBx8yFjk6azikLwd1UjKkF6Rgl023eazKNQdd+IlwihGeKqUqklENWosmupHExpeGejNpAAyhs9DGtQhBD70+tL/ROK1N
# DATA BLGg7QFFbHYRqkRpd86hW0ZxHfYX1Mzf3FC5fRgmDLqmlhK0wzsGcyA8G/t2Pxmv0kCTqyQzNhU3aRfhEUgdGi9ajWd2ickn50c6
# DATA EoawP6KWenMkEuraQ6zG8w4lrIfT3i9u6Cjx7le1B41gXo5kK3oZ5xNGe9b+U3EhYf/YVF9lAWn/InuJyjcYr2kbUNgewwiausiG
# DATA pFPyQxeJ8UaGYKsFW82fGYKz9dl1tk5mTj5OCcc3ZLPStmcjwCZHrz0oJaX1BI7wgNpt2n9i582iuBEEMClONOs4XI5uxWKAPIWj
# DATA Km0O7SN1KE6DpqcfKD5N8R10ey0cJRoPW86zsiGhZLFmoGouzqgBKTlWx0fc+XWvjymBLN3Q8oTkcAnfQ69PjpFozjhmaZdmn5uN
# DATA VP4yfjLjybI/xkBE942UOLEjHXmO3m3cTzgu4eUglwDpNs+lmejfP9WQAPNy7wo3UPp3/XQgA2bsvuPuM2fM7W27NdqjP3RgrLn0
# DATA 5bAbpFcNHk6+ZlPMHkFmyV+Tr9wQO000sodqpdgrL2uu4nLQ+dh6C3UH2vfzcWqY4iqcajN6nk+ECDsnvGz4qzvelKBXAimQlEQG
# DATA u96vW+nShBD8KOXrMpBOsZblrhhs1yji2BtSyJTtPjZbaa8tGU3ORZUYXeLKzGqQYhrbwWlU8ePv0Z6l4WctOEUp+c5EOiCdVGdH
# DATA hIaskb0X/Q0m3GXfvzqjLzVyYXJiaSSz4orGSpgR8MrtbulEuMdzuqZt2WNVT9z4jllDdybXkG3GWkl3dsUHm6whdGMZSNTjTuwL
# DATA tTLBPOqqG7QZaVs3Vr/HDnR7ILxfd0FUanVA9VEuOVi7jGA0Vsrp68bPwZNfMbdmrZhbwFyJqGxze8dWzJ1BV2Csfcxqopn6kIs8
# DATA zKCbybUZoKYPBj2ujFH2zq2/6Lu+pVag2sHFIsVHZZXI5eGp68NP+IXVRzz2HrM+/mpyfdhRXOvjr2CwZAaycQsgWVGT5SagOUlo
# DATA OoddrBqWHkYp2UngeWxMGcvRa+hdiDd/yGDbAeIaReV4R0YxgLBV/hnGxY6yxPBTjyXo9otPX1Fxjp78aro9azXdHm9spMezl0TE
# DATA 2oxmnf67g/14BLNiXMvR2z0sd9twC2lv2o/lk+2uUGzhkamNsgKEUOl4p64LP9lP/iD2yqyD2Eu9YVsiBvp0AKFz9L3Os6WK11tw
# DATA YrWXuFEoEuOmPmTWGYlhT2mhPVrmbzctlzre5/d5e6xhN9rhSTCeTNgEtZDpHjp1PWUzdKLaStp/Gsbo23/uGy177EjbgEOrwa0m
# DATA v1rcsvUvUMsmViwsDlvLZuP0fJhoT7XHK2ah4URNJ4FC+68Hfzj85OCzw9+RVUaMGf7+GGiyP4Fg9jloZt8prYywsy8Pvjn8XRaM
# DATA 9q+CUXsEktn3B38EBE0fePDlIp548AU+CfoM//c9OGv2JT5JDRd9C2oa/jIctT+Risb363u/P/jz4W8DFe0pgHK7MAcJeR1ACcZg
# DATA Vx2Zm+LFSl5dlJWRhFl1aOJZFgChoXQniIwMBgCFM3AA3SXdwBBd0Y6HexIzxvu6uoXlnAL0dEwlp1FZnl1B7fyAT/N9fTJEXDQ9
# DATA LV0h54dQw2zRBNQgRnxJhKG8PM3hxn5YPEy/0tvz8B1nx1CjKW3ObbCFDnQGl2II+LSja+vM+WlvKAYc55vgQ4WhhnU/4qA6bnm5
# DATA aI2s0YCHoViQNGSZTQ53JqaV6xtDGv+AKimdeHASnS/sjnZ0OxLnGOlZFMKsPSawgypSvAYnq70MW216u5xsxKR62eMCrE1PfgCs
# DATA hfn/jOd/C2E7wbT/TGzvXcyUf+Yz/kwT/jHm+/Of7rUhJrPuZvknq/ucB7ctmXGZJKVAHHTM5Xpjn09a1DOMw7G+StO6p0Cn0U6T
# DATA G19u6y3ScWkDXq9NHvfj1qRkGhN1fGzBJK/d6zq2G7K9HxmSyYzMtqEx1ySshkdWYFCIXwL+M85NBk0mbUy5V3JqWCKBlDbXG0kM
# DATA FfYutTVwaxZOFjUVWC6x5XDVUMxIz9ob4wk7zf64y7+HvpFgPK/0E4hNM9yHNlJAtgVkW0C2nSOybYbZZaaFziwm8QXa9Scx609r
# DATA 1QdwWwC3BXBbALcFcFsAtwVwWwC3BXBbALcFcFsAtwVwWwC3BXBbALcFcFsAtwVwWwC3BXBbALcFcFsAtwVwWwC3BXBbALc9MeC2
# DATA YrXcKhdOCm6rdmud7lMEbkvuOR+X3gZbFQS2xvu16lK5FjXARCuXtvGfUilqVEEcwS+gnoGgVqgtlcrbtZWoWotW4Iaov18G0ww3
# DATA V8Gzeq1YXHl/qbFUrkel4lI1VaSdlW6pvZGCnoGyVitX8qBnK9maA9MN1LOtar30oFx7DR+TL3DPSlLYSshBCbvIdfDdGjtLlXpU
# DATA aYAjtVSs4wNwbrWo1sCHmRNWLGdSVi0SEld/f6mMSl1iWdTewAOY2u0yvkjQ4iSSM/myTrdem4C5Mw241RvKCbsPtNGXYvRbsS4g
# DATA OVE1qCV7gHssHkDDJtK7CyzaSG9uNJLNvtuVz3b8FTlUEX8tN9Bu8IxjYuOkG1lsnPZIDxvXqTYq2IBNYONwUaVUS2DjUiA5xcaB
# DATA lhdj4yqtWrVaj7Fx7VZroxtj41ba5ZVC59yxcex/R2PjytYoUJPA3jOBH8dspvyLVfgX8U8Z/9SqP/EfkeLFvY7QNuz3MhSY6Y1u
# DATA imIHPvop95dJVewCpp156u5ZbMCZJ7tkE3bETDIIr9r9cNatguWKVxZReZh8TGTjKRIGiVsvMarauvislzPJtDOFVMI/xao1+cVX
# DATA 1EOYUK+VANlZHzbG5VIGP1eYzJdzpb/ol8AUU+SIDIqVEDhygSMXOHKBIxc4coEjFzhygSMXOHKBIxc4coEj94xx5IzFkRwAcGwd
# DATA mo+0996Z0z6HjF/Sz1SEkWIQE/OdubvYz+iYWyK9mN3rknyBZvEKg+nmiwuXUBqtHZxRxUvXvFPi199KHsOTm6EAurUsK/R5ec7z
# DATA cO/zCfHxvpxD47HyLaW43LBvUXPxsZVwiDocop7lELV/tCmcpQ5nqafoJT/eM9Z6NHjRnvXNOWl9250L1DaymFRWc4d69cCqEWSR
# DATA s8S0ox8aHWY9ydsRlf348ORuc5+LaT08Sa2VvndycmYN5FdU9XhDGVFtEqj46qYb0DkQBN3jWXSPW9BzaRrZNP41+UoOqShaXvq2
# DATA /jn5Wgyw7cFACvpN/fNpUECOy+KYIojXJosg2lJVEUQYZcP9NnWImv0HzVGsgMiTk+heVBBvDcRtMt7d5blnBhrwMBpOooss5Ih4
# DATA Dj3MLl4wdDUcgEav7vHocEpHR+ZDqI3C5wMIinSU0+sepvJwYRKVXvs7O8VQ15KNTjVtB5z571PJ3tYN9qy20HI7IpLLM+h6hLqp
# DATA ctVi5sRGBK1K2iWKYWBFbZF7xyEiVqY2eg5yPHzM9kF/6YZlnpxKnTrOwFNQMW/PXDG30dSX6FbZpwa4pxwqB5shnQvFVuk90m1s
# DATA BxGQDCsO4xE7jtUN5TlCKlZRMRyBRLQNWeCemoYKDnBvS+e33vbWYCzSo6fXd01k5cJq6cSD241ZB7c3eoycoYbHeOgpI2OBgjUf
# DATA owIRtmO7Trc33KE4KYTGTMVARGJkf1X1kofIFHSPdbgbdvhRdMPG/S0YVVQ38GU8TlMliZRfWI14k+Qxq+Tu5Cpx063WyV0IsG+r
# DATA XgpcNHGl4PMejRPabwMt4TaWPTTy2DQdDXPYNN3BaFYTJmyVZmIliVjsTUVYoPwham+nrphk8p/8vnJn1r7ytq5JsUDt7aIJu4ph
# DATA 66bljKW7hgjRsJZpXJajVPXYHcl8z2U+ebQMzDXIrJFqhhuR8D0RtWbt0nN66qpIpfjZ1Tr+IciJ2NuDdyt4t2bxbvlNLHi3gndr
# DATA Zi/WRCfY+Xi3RHjLAfCa0eZgoKJ41rf1xOrXTvN98UhD5HvAMk4tpZsyYMTEIdvvEt4msz0jaKY+4+9loWo2SudbOwvG7WU7pi5K
# DATA WYv6VHe/G8rib5zrpyTRtUOO3BzFcD5DvpWwaoTr8YMN5O3sSuj1cnGyg0x2kNjKB6Zed51qWdJPZi50KbM3ZlxTRUPopd3TvhIV
# DATA sdE02Y+FrSRxIOBhPQTQIkSymrg+48syFpZzFGrQDR5x3coXpkZZz0xi/SEJcrjI5kqjr3zTJf5Ku3hPzbNdzId7GpB+WR9xSgNI
# DATA jRRORl5/89Us7w7V/arEWI4DGZXobdFr7Fsv7aKuGMSGE69Ic7PZ06grhsQrRgqrh+XIQe7idgpvMyttUSY/D8gi4pXxI6lXObLW
# DATA MV9Ha2oXe8xblgUGi9hJEHJDURTUeGiMko5wKUv3VGG+JhUo/V3E0XiT/FqJFIj3MM2ytW8lKEWvMpadHIuFCgFCGy5gY+J2xYax
# DATA eFkW9Q/e8IynmmB6BtNzFtMz2Jo/XFtzonX4BKpVy4kOd7oga4Zte2boqzQ7JVWkkA87uk04slZofJPILsng++SpWz/5kq/ybz2n
# DATA 88JPMYKmO5Y9FsjnuiNcDT3h551Z1C+a2/IpLcKdPq6n3RRCCz2do7Cv1m+p+e30r4DRSJ/2kwg+VGJG3Ny7Sz5IXmYQFo+PrVh7
# DATA LAUHf4gdOi5fqOfsDLNrsmWni6O+2xSkPxEbp7u7+7q9qGsn0gh34ciTUPjotmxn7VkLylxj7DO2SrqM1RknBk96r6vJ/XBYaZbW
# DATA MVMjSDem6x9AaZstuvcBQ9d1G1Kb94XDPS7ceIoxZWhQDzrbm2MMFz6s7PeHn4AHRiwZCWJfyt/fEF0m2LA/kijGXw4/yVLK/g/3
# DATA 48cHX4MuBhTZn+WLP4JW9g2/Aq/sC8DIiCL7FT/zAnnd4W/wD0Fkn+F1BJl9iZ8fCcrsazzgO/52+Es85mvCygA1wzMe4Yvf8Eui
# DATA 0QK77KmwDpk3WXrRHyJy5bb1XiGRtDl8j7t8zT6O7MDtgVXpUNaOu01d/nCSwQqVR6VlD4l6GdjrkIeJNvkYh//JRkWPbko0JxaW
# DATA zT2FpHYYqo/BbCq1TGHSHZ0oA7TMtxW9AeOi0WWpWjk/chkOuco5zJG78mXzjTTUDL2M8567Eo1OW+LwjOFlss6Hu5ABCOwOEhlm
# DATA kxoIZrPV2plTzOxgA34v72tuq1NpBI9Se6xhItvKjqfkh4CcZRSLRO0Vp5eX4NakrQ1n1eAh40iuWk+voDPUCsNG+rYBKfT6HILV
# DATA DDSWkfbJbYdvnrVpTjZxkl3tceHLpiY+0MuCBXBmFoDllh1/4n8mHEQXOemf9Zw/05R/zBn/3Cd8bY+JzPv0siei+5wHtyyRY0CM
# DATA ZI0+Uo+UULijQTcZtyfFsLeFVG7Kvgk7XY9xms4yEsQRDodKxvW1HKP03ABaJ6lL3GqxyCSN15QZV9t95MTZRjNiy6TkTKOIUBxj
# DATA vk4nfAJB1F320BoGqIIRUwm1gI6yad/rwycnpyPaJriU2ChEl/J6bEMNyf4SBlVvo7fNoqJ1J6AVzEeCm6KxoBoIgudyZwgMyAkn
# DATA KXLhU4FjFjhmgWN2jhyzGWeamZY8M9jHF2fin8TCP6WBH0BmAWQWQGYBZBZAZgFkFkBmAWQWQGYBZBZAZgFkFkBmAWQWQGYBZBZA
# DATA ZgFkFkBmAWQWQGYBZBZAZgFkFkBmAWQWQGYBZPbEgMxKgCTVSycFmXW7zW7hKQKZJXacj8sxq6FMCpWtWq3xoLxSea2WRpCVOrVW
# DATA N1uShSKKsrJVbdTl7zIhY+bvCgpW/m40AECrPChXCjvYUlnCf83fRft3CuqFkm93S3lQr1Ijk4RSFUkolN4v1uEnLhLBBoRaYa9I
# DATA t3HjKHxYvdqst3LfVK1lcGjFepVcsqhcWloBuq1WIQStCJxbsVgW8ltl5YjXtcq1jXxamQdRW+JyoEmBfm3R0UoOyAxpiUFmSJQD
# DATA mSmOLe4BlXK3Xpq5fGs5ryoV6vGrysXiOb6qrEQ2fVWpVj/HV1VLfq4ahXN8VU1QdDZX5TMuwGNB5WRIs1A5HR09qBzoceVGOwmV
# DATA SyPkcqFynWKn3q7GULlqu9ZplB1UrlVrdVoeVK6M9zZq5w6V0+jCJd1msNNcWVYQkd2dcrZLQ80//540FO7VDgbzXnMxS3+r5NHf
# DATA 6P+sw/9ZU/+neTICJWdza9anuTXt8ix+aHqDxDfvbf1kPJumZhLPEXGLCa6vH280MIC1k06v49lhkbhruVU1GQznFdUUey6T5uSy
# DATA 6Bytw8CYC4y5wJgLjLnAmAuMucCYC4y5wJgLjLnAmAuMuWeMMce2ANc0ntekFjsa2FWHnVt94UO3JtkdrUo70VFKzi/z2/tez9eO
# DATA v/qC6/a97vyP5FbTcRc+NFw6q1xEMVQ98yWIo10ZqtW4vPqRvro91r3nVf9Bzyvujl/FCDzh0umWjn/tUnHh+WL1UrHK5NinvaAP
# DATA 2BhjvchKdSkTuVlRoO13OjhhBt6dvYeQPJUhGDntpW7noQ4gu3oqT8W+8JWcYExkhwXNU4yr1qwf8sVaVLr5NC8LuoVl3XyYn28u
# DATA PljsoRKal4yh/WDh+fkeukbhxVrhSnFhscCgL+n13H9a3Vl9YX7nhdVipVJ48Z25m2iScsRSnsoCMoaPlBM2W7Fm3blcKyz8pFRZ
# DATA wAqsLXpW2Bh7Z67Aq+U2e8/OT3Bh9qKrccvRImcLmB9Jqk3TofNoVdI3z9wLavB//PJfWLCjq/zm0mpeZc73fpqsxBeL1SsFW5ry
# DATA 1KsfLSy/ixgB3CvgQk20+fNSzishvdYbbRlR1GLVViZPy6rDRQGIb/WpMqE4AN4v0MP5VINZsq1iwW8W6DzSjlyxLCCRV6XCURNL
# DATA dlWB+1+cZjJKz2PniZ/zIedBGEPm0LFVzrDiFvbJlq1oG51bd+Hh9jz08t4HHGe8NOqz79hn2psw4fJZDtNoD6IFpYigFDFdKcI7
# DATA phj0IoJexLH1IibqlJ6LjsSt8V7cASRqy2p66szuRCWeRBmji9CxV2NFZdyHasWklOv5Vaxbb693g5f7wgm9F1aumA1zI1w/QY/e
# DATA TLiiSL/Hk+XCQ3LC3vNm5j1KSd89xiUp/iZW0q8U8qT0y76Ufr1U8LX0i9XJUvqeQcPkS8KxMMGqSppVUk4/cbFXbv4jMmr5krIX
# DATA ygVrf0zW1a9IOivVo6+syTNrOc/MaO/bA4zItxxEfMEYxcoMYs/BpfqLKZmYCcVFg+QpWW/W8ZEuhEQ9vRHPZzIV6gLkBe/rVIWc
# DATA zWtvc96UHu+/Nf72fF6qBx/hMYcjppXIb+qnGO8Z18tEOoKOZAYT8PQiEW7Qv6dSN8ZYsZa8r5zhNGbaWNB5dn9ikBcziMIfiUuM
# DATA AC+asGjPUHJG9DQEbiBiDpZBMEmDJik641PBsvyvfE6YFmBi/cCZ0O5QiG/LTkE+BOxIvsHTL26RtDDCuiSsS45YlyTsz7A0CUuT
# DATA o1ccj1XijnM8G7hNBAtnO1a5e8UtRBR4IJpPrq+h9pojEbmi4JRojjkRqkVVToO/TmYoJ4RmxRrSi4sUeoFhNj72W3m0vgGmfM23
# DATA VXiuo4RZukrZv5EZNOiRW9IIowvFM3p/zGRuym/jEXTyX+8L0wsZ1MFi0UCIdHlkJ1oB0stwMXrPPnR3a7A32MTZEpmqdzs0pI28
# DATA b28o0mOaxeS0h3NtzBYYEqqsa+a6NNxUEcme5ae5VXPEw6HJQMax7aHBIDNM0Axs6rvn7tRDosipD7em/DTFSiDexcOL0kNOwoBI
# DATA rdG3Ny312NOgVTc18WnjUXPgkAIKER45gjBV/Pcc6LklgnAGf2E1iWNlPWXZJrX3TLVscMhWPoE3aje1/U7J0xoj7PsDklvT2VIz
# DATA IcmNzagquoYMs/AW3fvmzSxXmG1bJPgaZIMWgfxAYC8Tz73klsi20ahZZCPqa1bIvKP3djAemfIwD4b3P1p7MEC8HWtLVNoIUNAi
# DATA xQQ1EGLsDqXWduWkm0Sn5C/pJdU/U5qIcYDrosymmRvqCeFquLRlFUYdup2dQVs7NytPvnZ1FdnDc5Aiok/d1p3VsNY6XIx2xxuw
# DATA ULz7RH9OOiGUCLn1PpQ2rI0Vc5fAi+WVEUnsmHRgacM3PjWLd4gGN3CvPU4iXhZJKNMXYmToUdsLwx3yuov7IZW5vW94Kyal4sYZ
# DATA SUPVfO8kSIWiLKhjAnBqRh0RAyQjQVHFwy32Q60wjvFpRK0apj88ezrQwoItPbMadDCdf9Cm83FZYY9ZHdqP+Z8OC7vLmcDCLsWo
# DATA 0vY+nRb25KhJPxWSqkcRJOK4f8vyOkuoWFIh+6yZYmnF8VykmHG/iZo3K1Wi0GAEaYsYqVkz2PbdofA9mkHshZuiXaJcMSxVRJ9Y
# DATA F014H37nNa/0YsuZowcls/u0y5VGhnYTX6srE9q0Gp0+oIXXoxTZvrno8mB7UvdUe5l2LpuvLC2aeQ7GqZgQumIdyTmjP04LTGSI
# DATA d4ds0aOO62aq4Nx0y1UNs4Fhv8OrYOcmvK2wuSla7Guhi6UtS0gtqbGIklsDN7PPlrH1fmhWXow1e9jZMOLXPtXsn4EV+8PS4a/B
# DATA DiNl7EsQxv4odDH8dfi3gJQ98gljQIrhmyzg7N/4NRBl3wmkTABnnxFDhj8f4Tkgkx18Fsk1Xwjj7B/0usNPDcjsEUlqeAFoaIef
# DATA GpCZpOcR03T492SgCe8MmDX8gOu/Cmyzp8WW1U7OjmfF12XLypE3uQ+ENZyqi8viDfI0jB8eDphG9PK3qLIoDHn1Hg0eiJcHPoFR
# DATA DgmR3WMqyuy1dDICzsy3aeOB4qJpZjkVc35EM/WpjDIvN9+nL9cIAnf17c4IM1BLJ2yppDNGm6l7SfX86VrRjT+hFgSw2UyVd+Zc
# DATA s7XI0zuPVwauBcimMYV0xttC4djY5795msK450g90QSqnXPt1lu4XjXNFy2nwsa7OIiJ2D8PCC+O8OV2hmc2Y8ucbONku93jopvN
# DATA mJXAOQvWwEmtAYs1O5kR8Ew4tS7QADiP+X+m6f94s/8FTv7aPjMl4aHOHksPOg+yWSaTQjdDUY2yySLjTLeVsYG6wZZ6RUFPi9Fr
# DATA d+/eurNoDpaanWGpGYkZhRDVQHZ2JBucoemUiGlKQ1OX1vNgy9TOubPizVxTiFDWVAZLGgDMWa9FzFlsBCQBZziz3KZvJGkU+MbA
# DATA onRTDhYRDYx+y5gHYhWQQ6XmoSKnJP0jvCamm4lTZbQ/kqOU5pqNwDcLfLPANztXvtlsc81MC59jGcgXa/GfxOA/M3s/YM8C9ixg
# DATA zwL2LGDPAvYsYM8C9ixgzwL2LGDPAvYsYM8C9ixgzwL2LGDPAvYsYM8C9ixgzwL2LGDPAvYsYM8C9ixgzwL27MnBnq1UVmq1k2LP
# DATA ACHqbjxF2LPM/vNM6DMpXFN4QglT2lallDgsVqyVkqVeVpaTFnsjUXDtRqfa6abwTeVGtaqorjS+qaJF7KVD363pUPZVnI5y+tBa
# DATA KU5GJY2ty+OF1TxeWHGl4RhUCULajyvtRrFezracBkBnK40tbXNe9pq1jZVWM5efNi17JSWlnVP2Sh7Na+bs4aYzy15ZGV/nlL2y
# DATA uftY2cNNp8peuVR6IjpJudw4v05SrhVP0UkAkTt1J/Gzd+adJJG9Y3cSZu+0ncTP3pl3kkT2jt1JmL3TdpJqsfFEdJJquXJ+nQSp
# DATA OEUnqdZrp+4kfvbOvJMksnfsTsLsnbaT+Nk7806SyN6xOwmzd7JO4gNbC42oUq0+qNS2QJp9sFSp7SwVV2pRpQby7BEA1cmd4CQ0
# DATA TLF0HQ1TjGaPhlneqJUa1ZPQMAudZrfo0TDLoGFWHA1zo9Vqt1seDbNY1Z/Pl4Zpgnl1dec5e8y2m+NjyoIdJrrvVFuRPfacsInE
# DATA U7l+zV6TDlXIbpk1ZMtsucFQGd00SzzVbJhPfXJNds+St9lVYH6wYXw1VpMQe9tJ7NEdlV1zT872fPYCu1OfKfPs1bEXcVKEpL6o
# DATA qFWkroDMQ7jVkEV9mmaX3C5YWVmhB+Z48E7xGOXkStyGGd9zNlxoIvcz0DoDrTPQOgOtM9A6A60z0DoDrTPQOgOtM9A6A60z0DrP
# DATA gNaZRXNu9jYMQJG7czQ9DRzTMqjwzeViodKA2+dqYs1ibpPDw7zNIg5hmI93+c2lIu8sVa4aNuZ1c4yd+gEI08UxZvsOQSQiJWhX
# DATA rzC+f74kWMRXey8pUvEGz5nrKeVd7OVFFGyOzIvkXpOkSfevRaXqT9zbYqEdXZeiDB50BNU5jzQ8zz3+hbwn+SxD75xpEIQJgjAJ
# DATA QZjsoeOgDhPUYU6uDjNRSfk8VWPsYE05CO0vrC5RcmCgjUTeeBIyT46O2UUADXWqFNCHTmSiwiHfHgEStHcmhvlRAtlGN0IuSLDo
# DATA cQTlooK90uEEJ9ME3XROlqD5m88WwZJdToo2C9H8z3ovHQVE9B7nsuJ/53JTPTovpWNkQ60NjgD0iqpJMP/G0em197nEui+8lM5W
# DATA 6DOm1NpB0k8plEjJkdhuwdC1C62bo7iT7iExeDL+yiW9flTKa1NSPRHy54YAu2SS+dBU8lMP/csj/TkLseNGP45MaGPK8pDu0Xby
# DATA OrQNpEqbO7IGkO0ZEYQxa80WFlWiFi1QE8ZGYnkDgDj2KOi+GG52vKeZ0u2CDguPzJC+Dd6HxRWcESPeaQV+jL9aVx4jkeUWJSY0
# DATA qX01kEUH029nECka7IhbDEPfohHr6bed/lMsumQWc229ozk0ukixLRNDZneQLux80bdqxIdmoAb+0JRiAvMkLAQmLASCzf9M2PzH
# DATA JZ08KUqRfqTEdOTJqz2ZMVUtUfajKRLXF9Ue9K2dzlT2yeOTl3y61NWOUpdOxXicB/gkK6B51vCTPB3SXABKou5sSIw25DzA3yu0
# DATA 562JkHuFqHpOveIlNa2doXFMuW9D/hNcZU8EBwkSUY1P6K9LnRtzcxYc5p142W3xiq/dfePGYnTtzp1FMw9rf5FpwWi5E2Kp6yIV
# DATA WtylSmjTKqmKUiNqwcl+9kbxusGC7aSDQ7wR0/YUouIdHQw04G06LHLNS4RpxDZHa1QC7Rt5VEmdZAgZa3dI84OMIhVB+x2kz+ix
# DATA LqL1orlu2W02lWdNqrJORXMmB5Ajkm4FZ9Watsk2MEUxuM0Bw476MxRGSrNfte/FgB7uG0lMk8rl6Jbl1DDlsjtmB7ImwkZ62+Ph
# DATA NJrlbX0MN64m8SyfIQvcH6+DDR5s8Fwb3DSS4IkPnviEdTfReH9y9NulTXOmjnHOzUg9hc4Dr76a3oiBewOZJJPi49aFnqafjXeJ
# DATA E1yOfs4Y8X2HaMEV8FZRRGaHc7GTNnb+diEai70zs5B7rFug3ZMfcTDBGH53eMxbOjb1K0YGgK0rDjMW/PSysxL3dPTeG/JPFebm
# DATA q1rqrIe9MRxgDkbH3sq94C2d07ukNk+45G2abMylanGL2DQvvcx3Xrbv18konQxjqBoDzlk88qY25Lk1OFFaMNDImFa6GPsHqDPB
# DATA fqKp7bXlSjNHQKVdJuNFK7VNzh0xxaMtfW7bJGtCOt6AMvqmgqKtGeYSsxZL4Kd+1yT4ppuzv1CjiAkdqXq8s7yOTsjPe8O9MRXV
# DATA RUrcS4OpYDHzpLWKpLyMKXDzusS8uSuKKu4CNHLIhFAlfVcmTxTQ9rZt6iMvPZdNRV02jW4Cl3469vuOtfPisleTr9mGx71nVzkx
# DATA 28cqiRtSO6Igxttt6ZdqzvZp+THwnEsrVVfXCl6OxL6EBbw92N+RR8A+J8+6SXF4T4aeLPp3BxsycRqJ+XFfWIjmSdOA4P3BQ6NX
# DATA bk1nnM+xyX97KHL2aPeRiJuos1v2W6zfWJzOsMbxmKb1NnOUwmAn1/AHYaTGNi6RUIQs2stlYURSfZ8Odkznnb69tm1Yj/He4LTM
# DATA vKGuaJOfporn06/u3PvGs86E2f2MmKsAOv2uGc90w9Mbi0QGHxPlIAFVgBzGe6xhHTHZ9rhn2e7s8AX+CsuAFfAUXQ8KFp69wF+a
# DATA GTvGB5+7/U+2z97OjAzxH5Zt/9FH9z96pz/33F/80P+Hou9sr3PA6PXHhKru7p/5O7h3WatU/sLsG6f+C4HaaukvCvH//qJQLNYL
# DATA tb+IChdRAGP2Obz+L57N//3lX/7l7bESIrDn1+61ZZ5ho5gbSSzykmA/4gYSXbvxOkYN2eZE/x5st2ULHzcs41nPqVQKbNtNOWxj
# DATA P78L+9D+PRg9J7MXB/3t3kZkvr6Fj/aSobsRm8LGP2O/4ZEsTgf28ximy3PPvX177dat67cZQD03N/ecnLF5zgRYdjWuWpxN81hM
# DATA tjtXuqO5BYlm5MmQOTL4LmNUvEyq72VE1GMFM3f1OQ217o6WWQ50892Bw3GeNy1Gc1ivN+a8CNQ5cQot8elLcWkhttf6l5Y7H/T2
# DATA 5osLV59Lx30mkybnyNbNTXgDRseHfXlz/KBOi6WFgHCTmPx33198LopwTEVPkVwpSrgDlKM+eGncZexjsVZuVBbfg5V5BwfomttX
# DATA 5u68/urPXr9xY25xtAfl9yv35vA9poe5xbnd3i7/Yz7f/2jBFI8JTEVIB6YehICazyN5oP+FbJZr4OvkItEY4tXEaS17f5tzwd7A
# DATA HKsw5W+TITe+KBW1Ly/hwSi+/kd6eAih8nea3c7rsIs2eUiBly+zvK5xJ3uBV6a+i36KI445X78gp21y82C/MWl9SENm3qQ3/UZc
# DATA H5/aSj8q+ug5NuLnnsMSmm7KdaEbIdx+tItZeF0rXRb/C1dYxSwC2UHnV7QB5I9lsSZGXELNzy3hjBN+QGT7vN6IjFSLJX7HO+H0
# DATA YzyBhBHPD+furS39p+bS3xSWVtaXL1/5X5buX5pLvpD/Gza5lPs5M3ad1T8/93r/AU/7eCOJ3DO3IPeYiXhVenoiMws2E3qJNBZE
# DATA d4/21nlSFymtRM9HDOg1/5meBnku0Dst2LojXUiaFNDeHLY5GnA8Wpboh3nzTjaddcZX46BSokzh3qEPqMWmKLcjiAHDhCtO8+0C
# DATA ml1UnKl0zFLXYEw7Q5M6+/2qTee9wn39wV7ImG+9SA4lzr3eRrXMmds7/Qc9iH/umNhw/zos57C5gWs//GhBv7nef6BHgvysphtB
# DATA c6mLFnD/w1rlI1zsUrFgG41XNN7LU8Xj/bJgOs9pComnofWAi3zkYl0HDTg4vFfFr8hWo1y/yKO3ksg52Hm8Wx8jXwzTX3xQKKS+
# DATA Wp0zMSv6Xfy+/Gy91R+NdzldYXXhJdNkiv+T057ryJmOFBIxOI/X4HTfQjoz+b11/b7Xbe8/jzt5avWolNkC95sP7vNSJkW+jOkR
# DATA uyLmAKrrrwi8ZyXzkmUsNjC8yTk/1j33IVA8cjdrvlStzdB9r3vJyOvCP+beEh0b0Y7heMGr8R5P1/A/aHy4cbgvy6dFXS+3pD3y
# DATA JAMrjoOywvRg+i+bRzICC2OvoeXRluGaVuh9ZpPoqtLP6JKyK3/6oEUylMvFERz5iFzS7upGv1Uktt+RL9WRZUyX5bsd2i7Ysn1Z
# DATA hAVxZEKE7XofrM7hxf0mlBn2vJmcgzeWqm17cVyAqLV1Y8XIqOouWYguR3N+S3O3WJ/5gMPJYLRMQti8fc4iv3lz/e3bb9688ddw
# DATA Wcuna7evr921H67/x2vYCSwMiPRwz5Tc4eduW54WvwLD00NNPLpbp7mTbI36nZko2Q+X30XFzZsmc0m6ZvySPT/jUtCGp7bqWYnL
# DATA qLD5e4nL+L+5trQSDpd6F/9aUvcu/3SlvhyX+ioPe9G6XOa/KpiQtjofLGYfvbRkmoQ83Y5XV3i3+yRvc+a0vhzL7KX2cLC7ukaL
# DATA K++5I7tFA/t0tT/Aex4uceXbI0hmpE9BzS2x5uZkRHMVuZD7QKYSTYR3WpvXPsX2Gn6mmWInfP7MD8bATj4Wp6DpGYX/Y11DKFfv
# DATA Dsfm4LX9U63P1XJhUfdN5fuFZEV6PcZUqjWi6KeCxEDi8tmmK/vM1Ag4sYfONkyKJQZXOn1ie/4oqfaFsejT7dFrfmKUaaE396A+
# DATA u+Wn9X621vL+N2uZF6cWujmZlzSwZy/vd9ofFherahmIDU27E2fdzSdjJ185Rtl6i0xNVKZ4RQ4gfon7tcuQj+3U8IBku4LNJmNK
# DATA FQ13tH4wjbU6yeqJtJhWvbtfvv7zm2/duHFkzeFOrJLy7ozrq2qr6xUKOCyYFQBnonnTjGVRxJHbrrCX14ab4tW/Jb+YqtPLeJZv
# DATA vWl+xxpgyRjdyJONvfAaxqR7xITPvQOX0RYzN8p/eOvIJCIxYMu5jfl4McPrlk16FiP9JAsMY81+QAxndF3+QyFW96Afmxn/8ssv
# DATA RbLsHAka1Ay1vsN6OXqTkzbiGnigLmL0Up9eyhb8r+hCMGpShsgdce5f5yps7uaAcdxxi2w5H/qGfN/tDSEkM8c6QkNbX6c5sA77
# DATA De6E9XXW2Pr6nCZaq+8JdSUOeYod+3Dn4Pabzf9XLlQrtbT/D17BSvD/XcT/fvyjy+PR8PJGr38ZpkO0u7+3NeiXn4MrT4Q7lFfL
# DATA zRfdGOMeA3d8uV0x2O1Y6K0N4LptzahIVlsQ0R1O8wpym6JWsZ8Y02T/xs4MfYP2Y4/6YEPPCXhyf6LuILqPW2PssrpPsoZwn0bb
# DATA k72QKA/nkGwOfX9k2j+5tzVUGJ77Av0t4byU1EPJBYnXQdRmAd/JOhBjjOyjRLqQH2ux6+wZT6RmhkB5r/ljHa1rLH9w9E2qyFWM
# DATA GO3cURl23u2YrUCWjS5AR1Jv9r1v7SLus935OYUP7IuzaXFTFIpJZy4GlEGqaTSKPUc60uZkxF5mbhUZH1apvU8nf89xIwseucJz
# DATA 3sgilAGicxJQBQ+heZ4uMnbFbWo8AAz4WdWVjL5jjwdj9uxaSh5tV7r6E9yI66P9HcbLzHt2pWRz7uC/HHweHXxx8OjgzwdfHn58
# DATA +NuDz/D35wffRod/iz++OvgmOvz7g88Pf4nvvogOPz748uBbXPL9wTe4nD98fPD14SeH/4if5O5v+PFKxHUELXtNgZkeTXL03OPy
# DATA Do36ef0wMjagrGfXB77lJ1unq9Zf0p3kE+nA9NBybmP/c2R/Q9Q1bc7mqNXrqX3CkDPOtaslu1hTnwyEXTgbirqTWfDuvMfhY9et
# DATA cpfjZS5MC6R+NZGjHPshtcTkS7C0ZLKSFc6t+YdcQa7K6nHS0pNPam2hBcybRSiT2R/ML2izWJi8TmUp5v7cRcDxVsp05msYppx+
# DATA S3zVgNsLAiKzolVaz77PB9dIgcLDOIcVWjInbsm/3m17K/pEeZpl/e2X/WX9y6/fvn7t7pu3/zqZ5MwyO5EP/23J+3JtcHOvYOJz
# DATA 7s3co5llz1uWBjySQlnI1N24L31QfjQdXPeWjYPKucXpnTKKbHRBlSc4vOdfvBI7z+4nPi3d/7CwWCt+5P2+8OI7ywuXzBf3Pywt
# DATA 1spcB/mv9oaF/3bwNbr/v6OT/4oDxJ/Q47/FEPBddPAHGQkO/owh4Xv8+D0u5GjwaBHf4Ztf4rtH0cGXvOIT/P2lc2PLUKiOwm3K
# DATA oczbQsBE5SIi1zl92N5Ll5lXlGZJl/Jdmgffm2PE6Ahy+hx7TLm6B7Crw3HQu4x3zd3PL+dCtZAphv/94E8c+jDKPeLghwFRs4ec
# DATA okxkyET+v+RvHBB/I4XxLcsLHw++O/gOQ+LnzteNZar4gRPe0sW5hD+7GP101fig5fIFfi4dVT9MzZesnS/5Yr7/Mybz0azJj4d4
# DATA nQsOPz38FYd1V3nGR+B5sMX7oh5sSajv39sTjR75b2ZxjnzqD6YRJHZ8XB2mek/ikfcaV+77j7Olta8LeN9Xm1eVJ67Ir7ylvdX6
# DATA SXfJe//58v1LC/PojJfjvre8/r9iN2rh+YXLL84ZZ2/GPa4PZBhfn6JOm+JMRul+OLfMhf3y8txHGgEc/yS33Cvdty0JpbZwRNbT
# DATA +b2S6NraeOTkx1LcdiK5j5358J8Ovl2MRwDb26XnP8LFj/ggXIaR4eAzjgFmfMDDbVl/c/g7tLDv2TzZcvH5U69UVcgwrydrXov3
# DATA 2ZNtvv0i5J29vmmo0wvhiL4gBfINuhaqPJJMfWGMHaT48HewcvwUG0eU2WigsqE/2umvecOcZut4I92xur6r1unZNVnhqKsuwCNG
# DATA Yrman2Q/C5ewM0rDNDXAu9wAy7aMZsnvZfsDl8l/V1ezI3TX/mguHmUnpX/TbBx+klNr3x1+gjKRZsxp6U/Stn6n/TZ//pLZ6Wri
# DATA NzRjFNjnWpB8dKbJHv4u0iv4pWsJprol2Xm1jVXq/B40MPvJ+p28gY3h4p3l6Z8xKviPTJv0mvJPOLIjZ2u3Xl+KO+MMDcLkaH4O
# DATA DvT1W2/evgtfONT3+7evv3Fz7e21n19fv7V28/qNdeh5rhqMjVjHD6EWcKVM3Yf+XKIXzsV3IjHrd9/82fWbslkhmVBT/PWbd6/f
# DATA vrl2Y/2v3r67fuc6tnDuyiVm/bssl65jQ2O+TOs9+fx3+ndvv3Xn7vqt22/+x7/GSZL+G2u3/9NLazfXb1x/de3aX6/feP3mz9av
# DATA 31x76cb1l1dFa1Y2arS2uHJNW2F5NSS+euNB5vrGSNtaA00mb7oMjVWBT7VqtVzNVNHvdeyMBxttmoe/1RaGFoxn8Ue9P1kp8Qts
# DATA 6jUgWNx5s+TCWIT3XGOisViaYg2iRXFCRJJpJHyNhvMd0v05x5xvDz81xqD55ZH1teQYfia93hbffLxDfyVpanz4UXaz3F08LURA
# DATA auPe/YR9zq3v/G1v2cJuOXm6aRvZcfLu4a77ImYn900c8m1Y67rZbJv39tZ2O3BMYI2DSF7Ib2PlNxf7QlRFUlwfdud2wMjiXksP
# DATA Foh+hYuZtWMonLwMIFYviBgpdAevpkuNQa/Zkrup73mDu2jOINUHcEbGPXPJFY9Jt3jX3IcfZa/NzFxfyCCLeQktB2PO59rk/+ng
# DATA X2Rk5VccazkU/4muCHQFGCB86JK9Gu4Gf6hOTMdSCZoG+daU3yhbDibHdzp73EIf5RTGSNuSaYmmM9kHZuflSIzG78Su+YqJo/WQ
# DATA mlS+Mxnif/DZxAHQzGQ/QoeHfYEJjjfhcZytWGCfx1WSX+4mrGNy2mYpeTMVfI20/KPOGyYRmWzpDJyuAGOK20QssOUUMwu1Pj1e
# DATA ParuugsxjmUW8a5RrzqP4nz+uHFv7uW1u2svrd25ztlo7v7Csr3X35SZhz65+OwWo4z3MfU+t7tqatz+lDvRoq7YTL+RmuPQLYPh
# DATA 52qA0Ebjl7EtrRUKyxJD5xdRIuGxbWXSYf90y2W38JBVpDdAcixh/cuYkuim/MbFXUmNpHqBfG0eod/wIE7H7w23NZwE1yFohAVC
# DATA 71wqqkH3nOJNabvZzJ22zuR33UT2vO7LvKhDCda07OwzV/Pe9bP3WYS5qpJnZoNVindij5mYJdk83O6J/A9KX/60VaMHsPiNJNim
# DATA XlO2pjfZiWkh5caU29SN+VHey7i5SVfcfLrYJKYLwbbbusTm+s+mJzlpmX0ITbcGXHjpE0yAfZSXHXwvmZl7/daaPoAL0VehJt/c
# DATA fv3Wg5r9MpVqZM61YdxuS8xY9+5rm6RswZsWTqlyc6DXOBkJJYCEMovDNi/fsSwLGF4CRxuM7vnn7YN0b4AxXpzSTP8Rh7Fc7o9d
# DATA 5kniSJjsDIp7cf5kJYPkx+oYwzrha3Gaf5k7PcgPOgtctXbUZzLE/k6Wd/4IEal/4nPPq+ZNCIlub0skb5IwJXDyGZoJRFH8E+3X
# DATA SbPDhNHNmwdssvyR1iT7xANtMrG4Ti9wxfY514LexLUcHfyLzryfSdJ/Iz98ZfL6hanVr6QmZP1yjSsMl6+b1+++/ebtn6Xspbwi
# DATA triOgcmv+TyS4Mp5c/kCY2fVcGypCb3uz3gpw94YxSOZrjJvim2W7IYJT2QtZO5QA33iTRIfe+W5TNTQhx8lRm/nFcwxtbNRrXK1
# DATA Dn3ZccDU/T9Hsg7X5ennbiPXD/1MuGzcKkosqV/KmvfL6GfX/3r152s33rpu/ST4IhWpIysBx7/2FwXqr+QZeuHrcmGQG2yEJ0zJ
# DATA Rm7Kv5NNtj+JsfW9eiU+loW6t7gyvln15nDh9dXcDIsSCXW1udHhLhE2llyvxCmdWsCpZSr+/N/Msk+8pVq0Xn3Jt6kM4O5fu4W3
# DATA jahHyvyNU3umIt5QfW5qXHQietssvpOh7d5KlkYui/ELGeL+3vqIMuOYjsfM0/eadWTq05xVbdxtuVO2jrBahA37uWn3NnmacdVG
# DATA CCybSxbiKFtvX1h2wuaGG/n7gOxkra0xtA94Op5mNJBgG+3mFbujJywG79wBNgc35tL+dE3Rsp5RnpfnJfJlfoerRf9yezV6EnWd
# DATA GcGUGkfumsU74pOzUb1m12xbYSU65O2q3So+WwY1MyfcD5Y5epdb1rwBHzmD7cY7iXdeW0PJ3XnrjTvxqEsv425il3uGEyLqQdMn
# DATA L8SJkWTO5ACRRhNvksvuiTT0z7SPaoNCR3CTtW7FMruX/XzwNITGECeaz8KlOXi1LmkKL0nAfyqVtk4eiBrBulZNXO6LOov0udk9
# DATA p6fjjq4mCRC3hpRbX+BEupiCmbT7UQwL6jaRQGjf6p64VYJ6QPirxL4uRNF8qnYWGL43eDh5o8RuA4gZz2TnWjQTa84OUt97NoxM
# DATA F8ZtfPhrziCfYNT61htuBcq4KiV4OW8fQnaB85qi/cE0a3ybGSzYwO0+R25e/jWdSmOhaSrp6J/WCie5V7zcSTGKgW3zZkcFI3qF
# DATA +T6OFl/Wc9jLDLswUcLQUUl9aUO9R+4bY9skLnTWimuy4nbSVutbHZoOSeKcdYBJyIfdZN1OPESCD+jSSvfot/rv9Xla38m+mjvm
# DATA UoeLTL5/uppuYl7zEle7rYxkDfArWwM6l6edJlJodqbT/pUtx4X84pGcmTP6vEXWhl5WJmf/psid8CeTAC2HuWR12/lhzsLhl8iO
# DATA GM73dMDsyehNtQY5TyMPumerVxTm4IxZyH+kl91UC1mI12u5d8pUYB0FTME9/8iIKTa2M8Rp4NikhPCaR9/X0598qwz7NlwjPjxn
# DATA kmTyYJKVqAl3z6RWOeVeb0gEhERNAq8gZrkzXRr0cdwzFJE53YgTLI0sQvQl9xQ6ornX6yUPCAS+nxhd7Q3ajtg4xBV0e6D8wLQN
# DATA kcy2nOOVJgDlQb0h1XZn61D/j5lQzZD8txi5/gijGEvlw7+LRzF1VWIwl7UyrDMsR2maZsZxGQPdCKmmc3KJtZuYBZNbIGa0l4ky
# DATA eYjMH9KbG+CFkqfmFZC50z33Mr94bqZJAhb5YPuBkIJG69C4QLjhg8763sA/J0VDIHGtbKlmj1olTPolZ61Msed/awziOABQjfjP
# DATA uMMqJSuODO7ey2L84I+cd3TV8kjK+zNvG9Fm1nYaGayy0+HRCZap61M8G6t1WeN/zOF0coKTZnqyrJ4zLaDfGUOFhkIS2hKsRwJ2
# DATA rdOSoYoQyz/em6Ga4GafR3yVowSkMJyuEUmuUbO7Rx1zRBcPJA4Zi8WrRqxFD6Gr2op7kdupyQuwicc3O2Pa+5b3mzvb/lQa/6Df
# DATA 67GQpYn3TfwdP9/PNuJYWedy5Pzq6Y4wsYpzYk9z/avmbcl+6VVEvAz0Wpb4EqWGjnh6JkLQ1L4cBUFCU8e3MT41kue3JV/xepQd
# DATA 7sM5q540dwWOkNgTYvcc3rwzbcshmQqJTk2XrPl5omX7SCzaL6V30qp1Ye7W5yfWBrvJr02gyLd0M3zmNnnMBsVnE8Zb3WnT5fuf
# DATA xOembksZiz9POCKSkTBxZeXtixrRItvzMutIY5XlL1G8yVOvmzZzPpdYOZj5LW8Kl0TinI5RtVVdJiM0BBizBLu64jXaXljPP1AR
# DATA JSiKONUmaU7PpefUo4KwcxcpNOrF7fC3dCjD32oHxszaUk/fW3vCvtWEUMf915SoXGQLL8fcxMEyW+bcT4tHTpMrfVviKtqatA3j
# DATA lyWjImLVAWePSHxEuTx7aSSmncllYV0N3lhqbaJUCuJXuyj6icOPWk782jebYidhwrmWtbSuzHA60TZjZ25LvInIWCTMvMnO0iMC
# DATA NSYWmYtStkrUrm8l35zOhL0+15rxf8xf9torZKWib9Jf0uV1nEVwNpMzrHyTdelSLt4N4S9hbhAd7868PaThHeTcjrUGzBaScx/b
# DATA uqPrn8shf7fpQ5nBusaYg5ICxRSse+cjKRReNsEn9S/I8R9k60M3jR7ZMNUoaz59lvVGWSBosvG6zj3DIkBOfeourW0uPMA/cSXg
# DATA 94743tymk/w5v/HE10hJ2a6dTXKuM+VWnH1vGWwTrIcl7VkfuaWjQtsqoz3e8X1CfknK0OolLbkZby88auicPcUm5ocCh02UHMQH
# DATA vfHeTyTAqE2JoZ5sYHnJM5enVoj2IWYncXr7PUGpU9sQ+lxj45yx060MuskoATug+2lWdk+6upPno7Qz6nd+5iafmGKzS55cMv+J
# DATA 114/StjI+b7nd7zTQ14PcQIAZYm/S75IfdPx+60X/OabL19fv3N37e51dx7m9et3pMeaQVTkgTjDmsTE+RIn+6TB9YjqUW5TEgU8
# DATA F3uJMyOf3Q6V9pDYn3Z7VOntS++cmDkuA+1dilUnT4Wpq2+Uv8Fo7ncLktS4Yc4qsSBT+zEmVVYUxp3G8/dBskWnbv3czK9KCfzP
# DATA UB6p1+vxitiVsn9A/HZHVSSMcjBU0gfQHnv9jbVXry9CVl/BCIwHfNjxcNH9PeP7Q2fZpRqm90RVugMyeYAjdO+iSXBil4p8KOfC
# DATA hx0ULbbZePq8J6pFpHe1zSpWjmWMd+Pj5uYwog4Bi6meJ+GE95N91K7Pklf63sFkYcpKevYVoJ1I5S5UpknZpAqS6xYzazYXQwvV
# DATA 6HUVlqRfed1Y8/OatUUtZZ75h9SdYOC9UE6jOWIGhPYqm7R1HJgPnotyXR8pP/huBV09xKwJG0HljryiG7IVeEPNwx512qROHzYh
# DATA vuX8Cdz7newSVre6HDYx2Zl2Xcbw+GcJwfAdPt/o7qieFHtkN3kjsdI+x+LzE42MSXmJJE4kdo//44SYwtSOrylsq4SVkJDLU4rD
# DATA OKywZw7Co19QFusX7/xPOdJwfvR8IrhEXYtMF6JadBebTihY1LKR9ElOUZgFCxfecoIkL2sP9GCy8N5dVZkvJ+be/J7Mf16U+iUc
# DATA QcKRAflzASHrethP754l0zb8U4ORPpbti/ys6jZTNn+2ba3HGU02t0xeM3eYeMPkFJEtlPR9Jyyd9GMWZt1Q1G0ev6SSQb851rfR
# DATA LpGgNd3ANxEzEcZcWLvzjGjAOn53XkTBEmHpy5iSeA4KcQfwTVUW7l2ppMw0PjhTKuwT+svU/P2biYrgMvuRNGFT3ea8kcsZ/UZ/
# DATA Um+SyThjP6btQF5Vvz1Hin93Iwaa1K+1MyWikP9kHPtf6oF09fjalhVrQY+S3cf/xVyMKXA9dUOyGebcYyk76UvN92v+HYuZN8S7
# DATA Sel26l3kxawIe8BPoRnJEs802kT4LRnaidiH1FtMsOSUHhAfCk7uuVN+L46HcKGaiWSk3i8bfyiaxEVu5Zq+Nd1x0yUXF8oxMumn
# DATA NVMV6Uel1TG1Qr3KmP1d5l4XdsRisN+5EvAuymbJi0POtNK8Nx0jLiUR3aBntf9OfIgf69nM1PiU2cD53J0nTI9cylZgegXQkeh+
# DATA /OaOmleUKk52nsSPuvdtLDENWoNNpBc6A02iu2NPaq9vSyvdW/zf3EPxvUvlhFLOlOd/RfloEbjo12/kYOEfMic5vpch6RP5N/Yh
# DATA jY1z3LLc3ZWoinsKOzGx6dhacCmXwL3MnrdpEYmT7Gx/+sC4+ZnPrmF7LW5iazP3ZMrm/0aW/iCHKx9h6+AfzOBty8ceacj1uv1Z
# DATA z7XgAcZqYOj0r6TFfoInfZ41o752Z16MwMvqhFNjJsQepxT1wKAnLmsMhXLJ+p/1UeJ2rhRWarZUWlvabuQ9Gl+n+27viLLaOxK1
# DATA InKq97Ol8s+JHE9oFLne7C9l5pNgRPnCy8Mkv70JsZjinHe+74mLKBMdmThXlxu6cT9XlkCdkeK5L/kjnwlJO8Jn+V+8U7ppE9uW
# DATA y3emnf0y48fMDF3Wlel8W5YMYPKu3yeyLwlbzKyORp3rDPK9JWqSCwtu91/sM5piDJpepugRomxH8/eeN88xr7jv3wLPwx5dwbPt
# DATA L9tYPt/9ntq9cAtpPv1KJtxs5s31GSaOrOs4/6CdS6n1e3+oWyMShqq7f4wIU2f+lZxYt0ziXYSyHfKJepeCSOw/z8E782AuLhuL
# DATA atJjN+lFNluo/rWQN7e4UKNkfG3cL/RqvdWqlKoGdbJUbbyy2ulyuTotp0Tga47jsPuZxJ+Ps/MjFerEdifu8YpWS24lTwmBcYmV
# DATA WvJ3ff0AlzgyRjObqMnYm+NHauW3/GTv05cunG9PiHsAbCgeaoljwCeVVyLi7Lz6BcYPE4pJ7TlsSnV2+YdxVHmRgrFBxZl9btGO
# DATA 8ua0OL3DP1rNfDkpFGdCfMCnNkj+O9lW4+QuyhQRz0qhzP7IYBw5LhofET/8xE7tvkaCZwzmBMHkW22286/aUrkXd/D7kvdYtCK/
# DATA a5nLM4dikgdQfFPlW7ctMWm2T5jbk9pKBzQLcRAi8fPWc3jUcDVLjtyDp+Vpsr+HH76y+RE7z8WwTqz9eG3xaFJ2RbSadeuSpxnU
# DATA 7xPnrLNHkPSizBmkxHOZ1/mc0/vJAd1cnlIESBSnXqKp6w3iXZtlUxfc1Oz8/+y9+3Jj13knmr/5FNDFAdACwEuzWy20IZnqpiSO
# DATA 1d08JNuXUDQKJEA2LZKgAbIvoZGy5ck4U3YlNanUqalUZXJS5wXaijtuO5b8CtYrnCc533Wtb132BthqKZlMPBM1sffa63751nf5
# DATA /TiUtmoncBOpCKv5YNNOh64ohZv3Ja4dpCL5PUek4GTz0U4SqSYhNzlQDwMjnK473bDC+ZX1pQLsNyAQRQEUJ280osKeoRGlMhjf
# DATA osEAjVVr5NCK6Elz0eEXtTWNHQ5TFqEhwa+zgxEDievfPxI4dGDCwT9gTJEMADHBQUZ5TI5y4KNKT0AgAzC/j6tZ6+Qf/7Fw5eJi
# DATA /yuY/SiY/pxitWB8fsdRoKqhqvAKeo4LhZYIBaBhOgLT+gl5UP61vTP9zAyMjMO2dCBGctFfcYLW6RBifXfPgXAHGkRGBGPz2XoA
# DATA OlORfQ7JEgVjjHB16OJE5ADOxQNfj4AKkE3ceGKqrGDyGyEfKtjDBgpMLDYo5BU4gRohBOcRBu9AhidEfODixxCuGA7EVtpCC/GP
# DATA 7by4ciUX8BhLX56AAs9Qc11qy+XNgRJWUb9fff11jU12U9SeMrld154fTtuBlTJmKVvFNGO6ye/k6ixUIJCWYa5sPuJkyp+FcbOk
# DATA GOeTwqjDWSzQ2uW+mwsD6o2cnFY6DZXXnavw6M1uDMUdVTKW6RkRJP53dkK4sSvsc2dyHNHuqCnX7oLF/u6t1e7W99dXcVhxN4MV
# DATA QhsZ4/QOGWwfvEf65wB2C4hvkdaQ/1cDpsKjKVNPdmGWhIP+1P2506kUZeH2oHpBBUzPQ3+IbhRLgl9mEfIq5LJ04teDw1b6CfUI
# DATA L/HYdUKOj619yga83xBO3TMQS59LeHDgPVV++DKsLS0LgKu6mdpGUq1rEDzKZjLnTPtpsRnV+a87a3DoopXuB23DfEMyZWZ3iebw
# DATA kTuyg0ns9WdGvsQvAm0ZPphZVTZd8Pw8J3g+y2PSkJn5dxKjP0W4Ltm6p23/UzZyvooB0jTfxYISS7cG6FH3nd3QiSdWXuTW0CsE
# DATA hJMXW8r76NPgxqJghiaKIrXNe9PuP+PYZIArbuoE/73cisk4+JlKPWj5Y2C+S874aNZfhN3YrtB+kzv8J2EgRXg5pluuxTJ18VO4
# DATA 0XXUgSM173VYG96oWN1oZ5su86z6q++4l16F2LEJDPNURu42PsgEb4fo6onh0X65hcnuQyqRDQoTrvNGz0gnXt9ZkFe85Au+WHfS
# DATA fXTv9LWfan6nqN8bk6b7e3nSXHY/rsKLG2/1dneCJ/r3IvvJucLy2wyjepTCfKaBEU8rlzsfntH2/5QdI36OeCjqCuDx1H+ZREhs
# DATA FwwACsK+WTZ04sJ5SrQrixi949T/7dhvlGQJ9twUjZPMwZDpxQV0ohOU+xs+Zs0aKaa8KosZotDBq616Fo32hSfcKqyWrFpMJX82
# DATA wrN603teZZfCRH2xpmrxSROuULoOEoV+JkEdhZYQA8RLF82cL75122T0xxuTLf7j+uTPxEH/I41tpmrhJTcCAHdkPKk+OxPOqmFZ
# DATA ccB0HPWVD/YqeIrfcvxrUryPaU1glX3FI0ik8EgPwI4+xxPF6TPIESxnyAHo4U/h7vwrOh70+KB1JfpXj0ndbNoAnxRKqHCEffXR
# DATA V8ZyK40zCumw45MAwrHH+XgoNCM5h0F0JPRTEn9F3k4ETEIRnO7dOIZcm9ETrzBS5g/ovINWtsIjN6/FTk2OWMlp4UA1k5KbslP0
# DATA SeIrHRobXI/sJQCVosSOSgmV2YUvMwCss3TQ5xxAQ05dIiz9zmq2S8zW1kl9+wpXzO+6IDNc8Y2VXZfsSmn4pfFbT6KPHPtqsSHB
# DATA x0+kGEC4IiSLKQE4ITaQ+jNElhH2dBAXSTHzs+0fO1XP4H8W3oBP+RwuGQDxF/sUk/tNIghCJIh6F9ANlJtFS1LMH90QZKh8Fb/o
# DATA kpgl1oLyiKIs1OCcCVxLJlB75rjZ/NRhS3USrZkGeXCljKWfHnhLP/+cfWuaZt7/1O1eDDVXODsCVB3vlk4dFTqkT7ehF/qPWwae
# DATA 1HXcp/CTK9qiXLS5xrzyZAvkHxL7ZJZaTG9yC+fI06HqXiG0EyRwwERCl2fPGydO+1wIui4imTn+q27k1jU8J7nP6DF4KWRynTXy
# DATA CwQIJG+/jBObEbT50WUwzL/GlSsadwUsE6E7tMX6A0pnZ4Gt1Wyi7Hr+KXnZMoYaexqXbJnlvcaryt1PMIPUGc8IJjnpPeHgti53
# DATA sZtZdCQHzrY7geCruVzCOx2BksnBXnAh8BIXa/Cmz5NcJXI2Zh62QEeEn+18RQaODGA+7Du0lia5nU8dABQTfoDZA/Q4hCB1eXvS
# DATA QK6aBLvgZnWp0PsQaYz/CWDGTjx8OJbhFoSWF+KnyGKIo/ZY5ubacAC+ZONjTIsgktIlz2mmSbCaysvdOx48SWX12YM2k2g6F0JH
# DATA vZKJ2YwBqGKEIN/0aShBBnTgq6xwEmQ6w9aZIBLBjSqUTMJ9NGl0prmly1OH1boe7xQJV+lEnC109P/UsNHiOcNho6Lc7tF8OBqg
# DATA pRiCepGy8aR3On4wPEuN3xbzufoQXMeO9bjx7lRnT05RxVQF9s8+mcu40m3LN4iGfh6ndiVsmghtLxS6zvut/xQlwhfSxVVCT9t2
# DATA uP04B1xKR3OyHU1Rq5HjPybhtpENg4+uiXGQOjdvlo3Gr+S62aUdmuiX1ZTHFcnhCvKvujmyFJOUf+kx2D1nFlANglJfSsDVGoCC
# DATA Ujir23NTHS8jcNm3wYM80TS6u/UJTNwR0JiqQyisYXD+ZR5JmNisuJcqxG6g5cwzb0185Br9dNFrUma9uFYab8YRZi62TD4MostC
# DATA 3Rd+9kalttCoQ7xZbbnSlIsfPK8nHU22lJoNrpwawxmHbSZNqIqnS8M3xjmmqJ9M4mk0F7oqBdjOZ70DQiSVPFojA+7crkbCrWIo
# DATA o0cTk1nB5+0USFkyS6rqZ8P0cZwrREyt1sj6LHm9AXnVIYtm7WHyuP4OvXin3TvuX1/+cW90fH0ZHtI5cRCBMvneUeRRB5Lv9UUN
# DATA g7WavIzHH8CTCIi45jMP2XD9c0v9V6sePNgbtQ6Hnkdqnr263K90rsmx0RUAde/N6cQpV7RvKKFUdOIJm/OR8JC4NBiu2qkL21zk
# DATA M3PhPc6cDxr90QSd5OMn0c8mX+pH1kHNuLelrm7ew42d3ibJbPRoYjN71aCDBUWjzuaIkXfAMZ7tAaYM5Z113SDDd4jYWubfkbSP
# DATA oULQUuwlJVGXq95cp5GTovAV/RuaxWyyTB1yFWtka5tNGRWF5xRINEEtg7pN7KKxV2puMTJ04B98B2VmF+lEWSZAaQ0OevEJOI4h
# DATA DVhS8rHT8luOJwN0MO7U6gHpdNfA0aYnbZivZeroej7v4u9c+XpUe/QPJ3GbCgiSiBd7TSEJyshlQrnLHeCdEsHVxPWzV+S6mmTe
# DATA 2S7MQzbIkTD6WMAxvF//46afr9JLMWOVWaKcReIVHqAK41rkdKkdys6w2A8wbruK6zYvZwAzV6ekY3IfulRVJ5j43RxcTE/QHp2d
# DATA UrK1+24NNnY54Gc4uQoaKXFe2zn8Bq3ZziytdW9mi4u1YxzHwkPCwnh4/EzBju2bQmjlWnFsr3UP0ad1PQKlGXBdYczwJOOg1ofT
# DATA T/SxD33gttsjfpJq8ajkdsZhfaYJU1hqPTOLLj+TypcM1y+Osppx5uyzLxvv1wFjotFo9tET/CjDiCesgLGrrfeg5Q858Yd5v1yR
# DATA lqwUAW1tsTtCS/U44yAOPO91pNbbeuwemsnPp82ENFV0ZmiEeDQ78gRm0ZDGE/NCZkE77JU1nhpwlouE1ZaqT1KhdIb4ipmma64C
# DATA Qcdeal5GdaHaH9EytmMwHB0QUYmfXy2+hYWgLuVT3eV9mLmo68t66vYeL5FLLQ8O+Wx4tDKgJUPzF7vJ66UcN7+gY2ppMxqJFJIK
# DATA U9UAHYUZcQQE5Rm5VD4FuY+VEKGAWEsb1Ugkm1RYC8sLvRMoZv93VCLJUkVRr9xD0bxwngbTNCryb4LTpTnEPq/6/G1pSxokNeod
# DATA wojc52K/w6USlrK4voZ4MtZHW9nskbXtv7OjcTvv6vqUvuMugA8b4pxExiV9yzMlcjdQCGNrAHZeRrGNxSEwue5qeENNTiVVao3J
# DATA GUfmX7ppBAfLf+t0wbip2iy1ij4lCJ0PArzry8H7FmLK9zRsMq81zaIWiAc8wxZ8BagE1ciB41LoC1y5BMsj62fh8IKOjmqRe0/i
# DATA 5TAVVh/dc5IYVvAh/8STyXuMWX5jUJi8wUcmWxGaQuRY0r4UJqk1pRO5y1fpp0kojAjTwKDeGinHpHZsLjgfw3m1+6QCkHJHhyRj
# DATA yV485jMaAINNdkNCezyFO3zvTBAcDyHzQ7BrnPWOUToGZXwf2JUCvNlWCrMQ+o3O/1t6jc5P8Rl1df536TI6w5xzDRCnUT8Ikc/o
# DATA fM5jNIQltdAk4kIaroaWBgiHebUzsLshvEHOTaudQDf4a4VdSOKTPDyBO9hRzPCQmxqBtkA/DOvj8yuuEQ9/mn+FN2BC8caDOoJU
# DATA YqcVw3WgcSluU8Z4FAnI/RfnJ2iCqj8PuNr+hp9dbla49r0w0ots6BlDdygwZIihjO9iCcCDHoihU2zyFM+QFEnIJrWPfWKfQS7X
# DATA rxM4Qo53PAR1AywGEAs1A9yU0A0pi+rEU+dzg4lTDJ9SAgQRRgA+CxsQy37tLDxEIN5lPSFohy5NEeGJmAu7v8GlReWI3uLCsmmi
# DATA 4mp+pRUppQ1sBeeUk5V9XWPi5xxGk/OMukIrTzGaXog/pIQ7JPIoVye+ki3tJoF/MW8cnH+/gae/1fi5z1kGi4A06ZFHyg1IP2KP
# DATA 4ZP+4HHDSYIDMg32HEL1VNicHBvO25UbV5ADh/5T4hjuYaPI5fs5QCYIB+yvuK3wIKSvJRccNN5kUHKUO6Md1rJRUTqKdiWlzBCG
# DATA OuwETHnMFpWF4fWFhUlhwyPUDqiTqkQJxTvqEgvq3aiwN0UnccCvZ/yIs5waDaWnKqaasBEvNOROvwE5WacJnabTXVP2xfVEMpyU
# DATA uVJYSbSr55IHpONzyTCBEn46iLudgCpj6p6nDlw5swZ5URpLQNtvCsZI0c458qG91MXPyV88FYJosQJvSi/Lr7otGW5nKM0DbCLs
# DATA NRWk93qit1JGIwc/LGgrcaYymjtlavLC3m9VVolADIUF+GxMoO/kCQbY7AxpfYqAHVSISBTk0X3WysOsp/LWNO92uxbycqggaL+U
# DATA G1d824plVUX8rycpUqj/2f3znSz10vyT8l7/JsRY6L9W6R+YbQFtekB8ZVdYPttw3ZmNAJVieg8HX+IQRMiILRamgDQaDGMQNotV
# DATA WuBKQLffmsG2N7pNt6EIpr1KuziZLZq9sxfkzQsmpitjQxB5croJwan8IzfQS1ke3J7EhYpyRdIkR/zfpwzhBHEaeaFLqJj0P3nk
# DATA B5DaURgUnIqfeGL7Inn5r53WharaxbVUkx9yAgxHHzNodagsnN180pIsUMPnEZyyGkFJGagDXQWkBuAfU+DLb1jvK9RzDKv0vJDk
# DATA q1Biajb9MVeAgIoPdpyZWx6IXDpjv/Bh0OUzM4a2asQF49KqaWcAzqHpwphpnHbfQGXJjw0QNQeu1GNFXzlZedDFBM0bgM0+qxgV
# DATA 4PQuzqhSGFcjD8k7G5eztLcALkOXontt0XHzOiVVBKWNtVkj5YTP62Yin1toY7x0/oTW8y9M4IwQQETaUNJNBjXmErrfXv1+Zhn8
# DATA v/mCn7GqGbltuUi4Rtp8As3ABUEFHfcEFsCKQWbXTuRAmZnsn8x7aFu3lQgmIHJTFszbwBWgXXFOd/4yyG7J/Pd2dQ3ADaKMg/t3
# DATA G5YM57FDUj+oUgxSwPbOpIT9uh2e8XizP1wfjjjs5hT+8ABM5P6+fm+DIKKX4H/V0M+VMpCTEKpwMoZ1duycpfJHojiyBi5SjRDc
# DATA gBFGqlXniZgFKLHi5pc6PwWU/VKnoPE3EXSUYn+TCIk9jZeaCdKwEDxdNqNqdOlgcdj5MOagrnLeMHItRu9D/HlR25utJ+vTO64d
# DATA bn71PMgX+WOEfhiTYmC2Uji2Wm47ZXivZLrh40RcrpU4gNZfFHgr2oszIIZp7XJflKEaJu5KL4pUmcVB+4pwKv+t/H9fFHbUMbWE
# DATA Am7Kuc362N+hh4EzEwLMFFjMnyqBS6r2DOCdvgLoQPFdpoUeOm0V4e/5K9fQeVYWrK8a5T4jXp9xAXeu680gvX9svjR3Vfje7XeF
# DATA dSIIwHB7LMf6C9POFUwVFeMZk89Xpf0Ci3EqoOklln/+8GeY79KZ7v1WSmTVQBExGp6BIMR+i7DI2prFNvzggGX4g02uRjKjC4a8
# DATA kA8mxXlvG2GE9ki8jKOwIp8WCyz1nP4mxbPOLJYsOObUyOVtsn23THhMp4pbHzrJdFCP4NtUkHInW6BFbMrkjuosNxB0VWMb/D6t
# DATA 6DPeZPOV3rlEA9V+hwOnDWK3DBnnhvfScPXR01lHXCQhyDinuCLzrXx5yb6HqHF4BOaLKy6HSUqp3giWY4CgBV/XoK4QO4h+/uC9
# DATA dMYiB/7VxfkWiqpjL6VqWrQND3Fl1fSJWj/H40dMOM7oe+MWY5cBU2bt6lJ9zpEikNyVw+uLvoApvn5vc+v9jdXN7vrK5uZ3723c
# DATA Js0/FxRFT5jE9zdXNyiIwpyW7uXtd8NXcS4RuOC+OWfb8/P6o32h1Zh8y+/e/d32teWrS/PFub+3ce/uVnf17u3u7Xt3VtYwfL/6
# DATA 4OzsdAx541TzI1JdX7m7+qFP5t7EWW7ef7e7fv/dD9du+cSBhAX4iOA1bUfVjzwure0bbbxlffDdtdtQs5V3P1yF2q2+t3L/Qxwa
# DATA ED/OB2lD7qxubazd8n3d6x8fkpOJvsARy47s0nI9ye27q+9+cO/et2VCdD9YXblN2WbnhWjqYaFi5KJMZidCh0uUJ1wqPYMmFcBR
# DATA TigA7wfY8aDRJnjqAa78OkXNdVpXXq+GAp3yRsrnDaoFWiNbd6JtVKqHn5zv+vRC7NdtV5INRjPbP+odjDuUZQmxLeX/RocAViGH
# DATA dLt6g17ZzQE/kc2AECBwL+AOpojP3YF65vEPvS3LqzAAkoiRFP415krC368C/utHJ4j7+uql/P0IsNQpPG6ie4/QRIlS1J+wwi5l
# DATA IdkRqB3/YBujiHSBTee09wQt2tA4NEO08G+0ao0H15dbu9eXxcqm3aJ4UBxpFHhQZ1jhJG86aT+uh/A58m77YxEYxEOrdwtM3+uD
# DATA Y1w5P3x0tn6+C/v2twWqHmpiXuNPeIO/YiRddof9Do47e8EGRoeafwFuvhArT38mo2I79teo8hMHSAIvVu7Fp8QswCpBjyz3FKFk
# DATA EDL2p+RpDC45pKxmvS1BOD3PE57KzNx/1Qk2nQueb5OPTnyFOtULQXSFOf0qzOHN1Q/f29xaXfmw+8HW1vomfQlD+tby8tU5ymrl
# DATA 1h3Ib2XrA3hanX/YG80DqfO8u8nO9/aOB81Hg93REEAH5u6+v3b3e927K/DNByub9A0ZJEekUx+T8bO7ew7XfrF+Q0TyTZjdsL7M
# DATA eqLrG9px4O7Wr4URrgiihoPYHOzBP6NqtToHc2i70tysZGoHqLPzlFtrDLqGys5NtBky/Ak+gB2x8/rr4CIEvll4j5g/GZzNn58c
# DATA PnaL9BU2AQFi+TfGuEG8+vrr8uGrlR9X4Gg6rTRXfwQ9Q6Vst3bwLQALm4Ko8seg6p1eQdF1z8H/Hzwe7FXmxZ2LxDLykQQ67Qql
# DATA rzQPEBYUgt/hYrG/f7M6B12xY3sRR6ZLtOK1GIjGaeVGtcj5GX3UgiHFHRxu5fDfaDrg49Gw6iFxECGDEXHk26RYeZ66XCelavfL
# DATA 7wT9o6YvElYi8wUZT/J75q/IAQQ9Pp7iPT3nI43robmw6HZQhUST/I8/xuzJhQGcFa5dA8hTrEpIpX4M0SMIfQct1u/Y1UHbB+sB
# DATA DrRRbYiqX9jtBgw9TDdj/RjdIhC3GAzNQ7qAYyLuBpvEeU4sLC3N2mhRKKB17WnUfngwpQf2HkCRNWq8Gjkf9cBrn6YAiWI1jYIF
# DATA n1xg2e4sLUjF8Di0MZwBozaha4CccYfwjlg3BsdCvwc4OVYpTZk4F0w8YEVNrRmwrtpAREdlDI720af4iNJRQbndsKDAXNLQ7omp
# DATA s8BL6QXAVPw2PXGYPXBqHe7jBWRQwlNIiCKQcjyPvgR7DyCD1imcbk6373NJVhJWdaHyzSBN5KEEjv2LVxcX3lyaeSlZV6X0HOOZ
# DATA tdn06GEuzpdYVVA3Y2rjfV9EhT/o7YtAqNzjTfzfu6tw+FRurW5srb23dguQeOhp68o79C/cFJJ31YYWSZLnZjB+WEzS4H9Km5M0
# DATA RjR1xkioZqzHp6r9wHMQDoKWODWNx0et9dU7XWw2IBbCpWGD/q5hJeBiUQevpcMD8G+omY4isRi/hPMcfRoE3KcrL+FUI+cB3ORN
# DATA d9aDHFqCOkaicuXHnN93VjfW3vt+93vXFt6CrR66DCb5rQ/gPhR8CbeUw+PzY8NAjt9ufbgpUUT458PF7pIEyPT6MOdwEuNm0IJT
# DATA a3iGLr81PF9kf+Dd5QFakHmDwG0wSf5Nl1kYYiWyNmoT8OPtdoSyepZz0EF4DJEEtBuhfSfoiwQak1p1cenN1gL8v8Wqk+z9dgY9
# DATA UFtC/I7HtRYYCbVazbjKyCjeG4Ns+ajAzwYrod36aNQ77XKNavAF2zBAftJNo+MunJgnCHPnoyLlhz9jgrnGn+A+eDoYjGiaAd4T
# DATA +Kp00SgnArqbb3js6MQtLiZkBmFg2p+gU3EAEYhOGRhC93PldLJovzBdmrxdEOfHT6v1wtK0CRAx1kc/5f3q+6tbsAniSpxfbC3i
# DATA hekD6CbwVNLemuCzW25oQfN4hH5WeLOC/0PiS7qu1OtlPbkEHOGwGR6S4pyrAJvwwxoIsWrkqAPKC87R5YWF8t7iw4TBi4Kbobup
# DATA yp3j3qZcOOzlYw19MOPbh7+ZjceBO2Z4EtFiwCk6PgILaa215IOIwoQ8oOH2ZnnkZTR/QhD/wOXowYc/Y05ivOBggN/WrXXyi0K5
# DATA vfVDEGMJIAk2pgYXWa8L6csfhBAAN9lfKu1LuuOiWeRfmPULxRUSd5tsC1JJRK8QaIuseV0QWJEGpJ0TN6sruL5EDOie7Z3S7Cd/
# DATA M5E3ukfD4Sl6knHoIOh7QLDpomUIj98gnnCaXu/sCEg7+33QZo3Zl6WKN4329FsL7KsVsmV1UVc53Bse+Ug816A8YU2ogHCJg/t3
# DATA prEsTcu308QiN1X2KWQUR6tykftkon7biTOMMYBpTNzPSZT4fXy6fh5Yu4IuVYUz1GOBNu2Ftl6BsQth8u1Xt9twLARPA/Ew6Qe8
# DATA agRd7EJrg2ljFmFYJREW9/1B0i7oGqqLmydHBPuH12dZMPtV5h+ixxdSwOQmXknx8JMH5BRrK6DhqSwZXCJn9w0fPzMWxMpvpxHU
# DATA +e8pd1q4BcAtuWrSH5z3SNm9DxdYtce/jm/w6PEbeL1ycaEX1+WlxZuViXOagOS4Kvmbv7hS+cGFrcgEynun1man2fo7r+cyQjUC
# DATA S+m8sKl/3CXNLvnAbyCdGl4QgXVzY6GEQIVuVxIP+9yp7wBT9xP68Su7LHBf5ajZX4qEzctCz1mzJHrnZxAZDKDUpv9JpHW1AtUO
# DATA m332q7533aKomhuL64sRjg3PBOi8OTNhdKXdWIhnjE1Fy64gicg3pJgekyrDqiiWl5dvzsEAzU0pPVdckD/1g29vYdkXfk5OKMsh
# DATA W38qf1H5wfxHrUeAm9AkbCjWfMFlC3zmgc9lPsTpfl1ryhZ02JgvQv2J1CBYnqBRJN3yPKyWwxOT4HDc28UQCL64QU3NyzMU3Mix
# DATA 8fXz0WGls7ywzC9lfbgGzJt5f3XhRkWtJRduykxeHw1+BFp+0DeMDmldYM/7tcGQh5GK7w0/Ud6ohPPkIt14qE9hr3NH2bhC94TW
# DATA kvx7VUYGkowG5I37ALZbkF0/HrhmT5kysKajKXMRV6BgTsSDj7WwV/DMWQ05h7duX3/zZRfNCgVfg4LxIbwOv53SPTh2S1P7A6fd
# DATA /Pl4NA/dNxqwSDH/4Oz4iN/DuA8pmMd/MkCRskv49zCPKvPwn5b5oN8H0xGElo0q32ve4ptzE/XgzXtsDgMJZAxBMqDTP3oEURfJ
# DATA VxuI4zgCheb6ELTzT1ABCWFlEmDUfAQa0+beaDgey5MgGzePf/AXlfnH2AHoxD9v19keRI0DhghcyLq7w/4T1l4s+KVyMDrd67I6
# DATA ga9wsA4WxtF7vFSUvUfpmv6CpVMmwFEVSYDLL0doxUcftWrvvGK2FDqagFTgCYZf3syv4Gi943/medXLgsX1OjfHRs+19e9c795d
# DATA 3QKL77fxTHNV7B6ePrzeHaBtdVy1iW/du/ve2vtoWKayq32YneR0Wt2FGBlG5Ruc0HYEWSzDCxGMzVNkXydB2mbRHZ4S+9WFdf0D
# DATA fTu6xLQ479YBLBUYcdJlakYQgHtWnUhWDvjnIvSnw7RNaQ18sogfhIxX1F65D6jfqTXuI2UV1r/fUH9dG3Yxg2epNMU4elrAZX3L
# DATA fpEF0K2aKMGRY8Fhbf3h9TaTq3GYg9qSnjNLMlFXC4mL8A84b2t2PItcQKEGmWmCDqhSERMzi8ptjoDQl9vptzsRYNXwVL1F9XtW
# DATA v9oZkSGfreVS48STKci8TfKDHNGC9HZ6OoQjD2pp/1fy7XX/Lc7lTNLHKF32jrgF4Tvif6Z3uSKj9k13F7XTmxu/WM1lLP2deNhO
# DATA XWYNXmacN/71JXJ3XQgb8RjECYxFZu/Lcx06+jPbMxotRJTZQS8pR5UkAIVBF3UK6SRktqrpybKhDrLGnhMZCPd4U9bP8+nXV6vP
# DATA Kohof+ZCdIsw+3L0GI7esIgeA1fNV+GDPB3JLShVpgLNrNh/mVzSaIstcprlzrd5RLeh6CbE/WyURohkVBB2In7yz0grhZb4L/5S
# DATA AKgIomqaCy1cJXvoURpj/bp9vV7Anq0fZl0ETa7sD0l3SOMHqQmC7dF9ZS6dPifIalJcSlVOpCqXNYlDhrI1j06jy5xIYmRMSXR9
# DATA EF/YddkpMn4y3jtLgZblcXKEZFw3OWWhn6YvgJjMKUo9JTJXTgtJnbjRoidLFNAL8+Mj2r4/okC3j1otiNvV+5xsveQnRTolMNUI
# DATA iBXukgvVnAY5dc2S6qhvVr1sefEKkpEQBiTX+tS7nHjiYuJh54uuiECW8ShZSq6+KgyYaZ26k5nexCWA4Y7Jzp1XrCdLNhVCLiYE
# DATA OaT1GBvYQxp2eZNzXD5UnUpwCOpzGMSF9Cs9Zou+PnjULc8gXZOaHvGwzmjau8y/CWbclDk4roP/MKkdZJDv2Uus9d/6+hTG4Olx
# DATA mpONuHu2fceiry4a2BYbLueSz2yPmi/jpqY56IRkR3Q3TiXT0m+k2T7TcyG4BOgn/g6QlJ+TqQnCQ5sFeBvoKmIaCk8mc4FTdEao
# DATA F0dqLWfKsZ56SboVi8EEGWFqLjNv84VlZxRLUkj2DNPqKRkAyHpEylGQon7KtiaCDCQEFz3Jc1tWyn2z7c9p7E6t2FzRmZMbvbTR
# DATA jeg2mNyi6yZ8tfyi5dyX8AgJuiv/Xa1ACBFpjzZdE/yWio8t9ucNTgvX6rIxlrENKu4roPOML8btiJ6bI1EikSlwuE+v7EjscnR4
# DATA 8OBMrwYNOa66qN7qSDA8Oe/Bc3Lgw+/msQYYmMEucgT4oIkHZ3viWDfPbwVYSboCKwC6H6CNrQGqzzmGDNhA8MSPQAKQOBxPfrRA
# DATA A+S/RoCzU2glgJdRvmJlRFWv/ikuBYvXjKtybAA22W9x+tXHp8gYPkU286sKrbK/DCVmXmh4RXLVRYeTECJP2kQjhXbyr7A8JcaR
# DATA MsdnfWhnCxWFp+D84gaI50CN7tn7PYyQRikqIW41UwW0Zy41/A3JY9k3xPwsaWM+wpbLoqb5guD+2RK38rSNDpqIvZvCVoo8mTa0
# DATA GoiPKioKPpWWi3tEFZSIBDwpx049q1HKSIRE//iXbMP/47Ob2jKW+gL+TH+VfQQ6c9YPSY21dP9OFzwMKBnAjd+4rDeIZzsl594f
# DATA 0n9JL0HJKRbwwfCRbY569rn8tukv6gj+C3c+fkk0Kefq/dcfPBQnS/OQuM8g+3MEIhyLQ6D7FeBIcKaF6jnbeUWTRRrBWRmFQFRx
# DATA Y210Q9vhd9vUjJ14Ehezy7ba32oiH9LiNaS0cvm9+MXutxU6mz8hD43/irLdFz/NNkw1BTNO5aIKFczUtBLQ7SXVMGPu/CnqvGBG
# DATA PeiZt3hqmDnNCje+oqVt6O3hPt2Fb7kBS9XiHt1YaRKP6k+++CtC/f0kVnCcDFjbR7fFVrqXuMI6S/4C9uvKbTrOTJ1nW7QV8bEH
# DATA Jzb25qNugGXIx2PVwHvhemyig1gP5dfqxUVrk6xOLXH3m0wQDay2dKOBAupCPQlNiiPmbSESmpyUB0t+dMb5NipXr+JF3G5ihstL
# DATA 5/sPHr5T+6j/Rh0sK+YfyE12GGlwyi/BeSHDTcjgRs9bBzBpTlFaQt8u6auiUW4SnzTrDuPhlXFaRVPcoLJ04w30ZVIwqaXW1aut
# DATA xTe8ct7ILrlzSbz/g43UfmKOlqC5IvSwRvD0+hmuwDFru0lLXjx9pfruo2RF3qzcXdmSOffPOM9RJUDeWywBwC8VyUjoKpmemcru
# DATA g7DzCI6VpvI78R59si9NyK/b4ubohxXJL9E2/kabAA+fhYqQZw6+/FKLThzEskhTJcpq9y2ec+6w9AtIZGr882icWat30b49QQx6
# DATA 0mqhm+rYgE6JFpoKyNp8ckd1tnRQPKCvaJU5H+CItlAODnwl1OwXsJ0UGY/E1jyD4eg2G46mmItW6faHMyK0+Ew3FrkvYztTmnSt
# DATA 1CB0GQYW+fEC2egwUTYFc+x/Z4NSiSRTaBIITDzsr/qM4vQ+xaVLyZ/jie3gOF4AWPlmJcjebAzO9qC0FwxUj/iEegGOGeWwiz33
# DATA Z57VjLpEAC0wSggNKXIxB7EcvD6w9/iMBc+PaoGhmbZClPh+T54icISeaC/AVxTaSLvhz1AOwfDGTyzm/K/JyS0TqRjBCOXAhSXE
# DATA JWCWBl/dcvItIDI2sT7UZjwcsIHt9OY1m0uAuDbEGN3ZaNiMxiL/3QvUw3klZ7JTNcEty3KQcRl3agQXuNqoQBQsO5FjLAH5/gTu
# DATA jb4TT6q5ONm0SHTqrg04y9ACM+AS008Extrfrf8KJtmvyMzgevJmpRjpPL+iGNnV0WRyn/fGHKfyldSxagHvIUJAikOhvbIC66dd
# DATA DofHBubILvnFL9BhlsN4npAyBKqYzKK8TwpvKfuwvT2o5YBGnSndIa25EJOqi3bpVMEDaoHN7o+fdBzyEsX4sZc7pY6hLgpw2qLH
# DATA 5IgPJSxSCbQWYOvvEgKC+ttzQLB7yiuBHpLzLQVgVp0zdtW+4+zB3VWfHp7sQjhsX17c4DdX7Cext7+LZcy7/B/uR1Xx26ytko1f
# DATA zIdm4vz9VGaGhND53TcMLbOhmEH5gfN+LWR9ZUgfMg8F1X2lM6Vyf0feRBSjztwPxgeZtO5ICxG5Jc94NMSmfGSdmN7UYDBeZlOz
# DATA /thfVVMKAZfCOkexr85KYJZfZsQKq5SJVPTsTL8m+rRnrFV5KdX1VXNoNdsUh5IjapIYqHj9ZlZuyoqDjE5cBFM6Xc263UtsCoB/
# DATA rqyvNYLxeY7oGIxq+rTyvVHviQdu+EyInCQohWAbDDRp+SrMoisUsMDNGEIjd1LPX2Cu1m4+BgvTDn7FBT1n6p8uLXDZL6utrywk
# DATA nKViBTEPM040nvCFE8+1jKkWDOLK9Bimr7nzW5U//m1MthT4jklcB85Utxxbhu0rPCszNN8xIrByr1CpyLQGl77uyu07EDEd4L7M
# DATA tt95/paMgO/BsROchwjvuhhvuxg452h4cMA6iQvjm4z6CYZQxjvNqWLfXsAd4nET3cAx0dUFgn/BR5QUHl2rio816gWHSnUOe9gI
# DATA PaRA+3+Et0PAlYc4rj5pV7h4pB7lvxIEpkIXZeVXEETKvoUSniTZnB8dAgUi53MylPoCKvFwH2u2uLB849qb16FC4Nnf9w8mk8ls
# DATA CNFwv1BnJ266SIEdkQUB0oix5wlx2w8pIA3AfRzMJztZ/S6Fc3a2g3g3CSxqkySZ/+zh8AhMgfChoG82OQCaXevRmd6DcjKqP8St
# DATA wCjPQyvm5UFBzkDMAYq9cXd40rGgkf1d8UQHbqgzZq9Q4zjGKhydPXgCLuQWT5LBQKd/NMlWg1+DzwGIlhdVMOzgIG5Xb9253dz8
# DATA YPXDD0kJDvBileb+eJOiOyC6AP3+j1Aox65bnOc8iHODbALQJ+TrvkAKP7Eg06QeMxQmWBMJ5fk6S6AALQB8eYfDPq+FsQXGTPeU
# DATA BJUSMZZOMeCPsQurbgMxNijEIkEIqPzUcgBw7cW3Wijyv+AkY8+OB8cU39GpQvT18S7nphB/0Mdbf4bNvL91C8fRzy+toY/aMOiv
# DATA JcXNMoCnB93DMSrdn1Sa9yuvv34R4OhNKs1+8PD2u5NkMK9OG8ulhUk9iNAbF/Q1rxhZOO23WkutpWbvCEhPBt9iIIB2b7Cw3Lu2
# DATA sHR1cKO/19/bv94bDN5cvra8tNe7emOwOLgG+8lbu73+jRs3Bm/uLu3vvvXW3tLVpd3rvetXd5cW0VQ267ot6lixxpjvyaYkxh9Y
# DATA dvgX/+JIWjStMIQXP4W9/BjsA6MnzVOKKOJ3A1iSZ86IhEE6XC/8HVVN/qE4nTg5rBY6MICKiF/h7oZ/LRQ2qHiaeGjhJoQpUX7j
# DATA GepziofNl5slBoHcbIGQCro02OJoU9QFkt386N9A455e8yPPXfueBbhiCMXiLynGVqPY4xeJ81nm046KFOgYlbxGSOEbYLYEjcCk
# DATA ENFZZUN7cWDjODu//k7EJ4f3lrs20EMn3zGkWyB/PWdZsZrF+wUXR4NwnDjr7+T3gnSM0tnLUksHYFH5222VY2juFYYNtHMxA5kj
# DATA sGSnt9/rro+S4T5zCAXvc+suJ3IkI4zSx2J22eYFhBc76MtXP91mCLmumt89qvsDNGK/Kse/bw/WfV5DikQOeLXeQoS52qjztvpK
# DATA gcUJ1I6t4cfvLLTBUN7aI5t4rR6lgFdF+1ewy1ybtsssLmUEi6VQsJATAvceXOLIHRVx6+qGYzZIv1s74W4SOaQ9Zidc1ke2C9YK
# DATA vy1YFfy2vdRaXGy9JUdjIkW8DzHb795/Hxt2DO4kh2hXR5iQBZQqZOZVb2AAOtYWto82KxX1z/nz/mmZWJGXgpM1cgurygwxhLtH
# DATA LoxU/3n3CsH4GtIjTezU9jz+1z8Tn8x5/tdaI0zhSuR1YTIixq8om5gFzAVIXnCglmc9qVjmMP0Tx5oLRN44/ss4MSNNCUOk6BBm
# DATA Rp118ts7xh2E6DnMKs6QBgeJaEnOfCeygUmdKp5aLy7DiizdCeRop4nxN3tpY6NkcoDwoNMiG4lcbVSSb+DyOg4+Gh7Mj89PcXQI
# DATA ST9X5XTnRnvUPPaDSl+5asi2V/A1ECQOHEVD7nMcxzDVTl60IWUojmFuHu0kyq5Ye0pnAcP2mPf19Bak83ZHwV2SlhEUX/GQQKQN
# DATA rtWiA96AGRXtXPS2DWAAgHW16Leu3PycKxO7c2CrZTONMYnYs9rvQwwrQP5q/Xnxu6NEtCOVb30v2HeXzXX6Erlkho8ePdIMc/gK
# DATA WMedTExErGTNBKJl50Fm1hVDvMYwYm4vtTm+6MY9eRksWb6u03myEqKsdFpmONVRhoyotPBXnHVMlUXMRxmeLO5EkeEEobNt95E4
# DATA Y1KmuIQWhyfLOsLWZWE/efyE++Lxk7S6zL/VrqixpAqoEYO+qSm5U+hg1WdUBopjgZWa74+OxinFUCkA/qWuhZY09CIoeZ3CjsXl
# DATA IXzDbU+E+7LFG2SwhQAp9xFil+fhOfzZwv8sg4dkFJGVJTPXxVd6C6tnpI6gvRbgthNaMtjcpeC1HdZ+BwaxOidZY4NYlCowk00x
# DATA 8LRzzcVkH0CqDUlEUyBwhgvPTzbAlltjAlOsmsfqhcWHsLxYfs4Wk+PqsCRzjtXD0h0hCk/Nx4nI56RuwVvMGIE4a0yHiGvxv3x3
# DATA qxswXuCPjdXba/wX0TxYogb8W/kXINii4sO4L0IyDEh3e21j9daW/krILBo5Ngp86Flx4FdAYhNyMCn4CSrR+t2MFoadky7pSUaU
# DATA BT6hoQdNXKyc6w054mQqAMIM6V5QgBbahhN0WT0CpS7C8fb6c6mbFZuLO/4jdLPp18qAkUkK1+jj3lFMQCDVdUWrcRq6hAujvdm1
# DATA pgSVs6APxLUPlQJdEDXwPt2N+JJCEsSx8h23c/5yaOvO7k1CN5jp6M7UWWDiAaQSIa9eO3XhfRH+ROMAfSkORTX1X8JLNvaVc+xh
# DATA GgibBdzIBsPuwR5H3BUFHGpKrR5jc5SSqs3MnYWIbBjjF1P9NCKCnYlbxAFBeyJlXNg9ZDJXjCqgdFnZEP3DaTssHwxK2uV60G+J
# DATA 2i5OyaXCuLmkzP0RxPRZR2+Nwk53SU9c9kqnUnpQF4oNCfGjOezSCmI9Mqnrl4QpYC2zIxb3wQN/w7EIf5BYhN+TK/FPspHPFHxI
# DATA bcerScUFHqp78TFxNNgZtzuAkYf9trd/hvIkGKiHj1InPAWAzm0hFiZreNTHa+ijaFpzIfVAuVajEp1HQ1kJFtqWR3fwSGiAk9EP
# DATA 8KpzmSUuEf/TuY5CZwoK7Qxd3a5kCrfcSTjJoT/aczOvmWSJTZnks/ZZhrkvNwkRGuNIEBBe6bhOzq/BL9t5QUws3WDJGZxJnfZA
# DATA PAfRYNCvbdeOeaTRaRnDueXn5vB8tGcf3B5gsAXt5+bpxnerQgtOkW3CUHuHioMdlFzGdeLyPXpM87frasR/+Bksv83kxb4EWwhy
# DATA oFYBR70vui4SSYCvQwZa6rN65+7KrfubW92Ne/doDyc3BqeLgNp6FxlSh3Dm2KQqWQld0qa+Ei9140LF9ZGDzrdMvIT4LWEPaDst
# DATA BIA+U2hy+YCzf61yD2PbwPAA/zca4DmhTi0AWQrg6n1RDUiJx+BJtztABEhAjqisgmn3iSPLlAwpJQXI93YPjwihRNjzmAeL1zsp
# DATA tuDMIPsh7rYE7nU2lD3tEMOT5pRxlN2DeIy+LCexstRLvsgp492wtDBajOl+V0pVTnEZ0HQcCbq0+65PNwKX0oymZoCUjhTfhHPP
# DATA P726Y2OZZt8C+OulHZ0/dMeAm8XWapfvLPc21lY3Z8xvTMtU/cA468VIMTYaAOsc+HGhmErJ/Qpo6TuANuUFpfzqPg1J6smHEC05
# DATA 07ehcB8w1EmtcGzRx1QfEKHmmA79JQ4hDwOuP/Km0iYp3GhBNLd7zX0EoL64uoTR12FuCIAgeQWPF0l8y4/Atg7UTjoW6SqmX27e
# DATA mlnEG32yD+S2dzRyI3YagbCT8bsQeiW08N3l5XtH7J94r38XJiuMBRkUb/VOV/p9+ev2aEgIAOvg2gcKP3ST2wmO0EhC8dIeed2n
# DATA eUWLCfYZe9CovA3WLOJJ6Z3WQUsDdhCafNh1GN9x+BhyXgGlgJCO906ptOgKhIwTyUbjuJLhrAkBynAQsDZ84Ei98B9/2NAvc9Rk
# DATA iIW1xSoXSUYdlz2wlF0YG9Nk9p3AFkFdWVxG89JlQP7czKl9BzPU7OTFCbP+yal84jNoO2kZBeT8KvM4uAWGgzYZF/BSLzaEasb6
# DATA hdSkxkqWTZjaudp4/JvfBtEWzlqm2aLNJVUhmDAfBbWZ2SlX4uHde8ekhrPYZBPn04IQqgcZNkSMbwnYkCqzsK9BdBSzVbKrMfnW
# DATA hGEJotqoXVIRUZ9R54BHIZYQABoJ7KBe9KmQqe1FPJCfwuzDSItfmWgQ9aZOwCif60Psgc/h/me3VieZRu22Qq2g5Owd9VhxkNFQ
# DATA kKWDv1TTkv3UXFVqfS9apyou4kq3KWiTQOAa8xAnCyhYD5jplP+yKleTtDViEJzqPNvX5mncZvOf4Kr7rEwJUrpkuO9qUSzhGJ2Y
# DATA qGogaXxMSiadSsAtHtxFEpAh16/8cX2K9knlajynAcmBT/JQfHQjHUYzimRN4J00KvRAwG6obMZPkHqEoHROcpPyZebLtSu409oE
# DATA BKLDqAw8rQQ1hb5r52XDml1bfjLqUuV04eoVLGB5Fdk7HclaSPjOnwTP9BZZRg9clN9mpitqub54JfqQb7Lkh8g9YBQWuake5EmQ
# DATA HuIEy9c+VcsHZcC9l4OG8yDHhUqmggjV34rQl9mV3G7Gp6nMpbnkiqNztF0Ak5tMVr9OMtO2XoyXZ5SrmdWIM5MFZ81rJ7/GS/sN
# DATA nT3BffMXjIVEhFTQKxw/9hlhsMcdxUeCbPt0pBG5kcjS8H/cfVHV6p7GoVOxJm8g0sneMjAPa9RsAdG3hNrALCIVsjs2yEYvf29X
# DATA 1/rk6VlqqSdmVn6Of9bJ4n/KvoDb4qHnt9aGE8vzG2yqWN4bIhshXd63M9tcyYGHk0n34o7d58LBzx4+BanR8VxPoMB7SGs5Zd92
# DATA 25tgz2FnmJYWHMgWLTQ4l9XyfMHbSruiuibdk3lcZEdEv02eQ21psdnacSps68jt+IxdRjp+Pg+T9SRAbcS8QCiFtT1GNF2w3uI8
# DATA 3OqN1k72h3jCoWtcS34bfMUu2alBdakMtjU0GIP+Gfg84f5r4RaHoGCCboSKEFOupIDadT2ZhebS3X1yRj22gEOHWbYwRiSEK5eH
# DATA lbchaGpp+cqVJZoXVAw8ul65os9zWwC2UXRcUhNP8ou2wUF/TOqxcW9/UKEQLsvNxF+0CmuO9JhYEY9ziEQwyDnyuLCDqEFpf2rC
# DATA WGAjLz/YGXzGLmVU6MHJOYTxHnw1BWvmRYWPQQMyHhSWLUTrlKjCbChwurB9Gu7vpDwmHacfruPDg5HKZHyNIq+evTNzk+pKSejT
# DATA N+gdN9xSwNHp0nAC7ppOkKto0EA6Fn6xCPFtSnD86quvvosdU2HiG9a9gpMlmByPKMRCbr+VRwDhi1seOF4PaeIQYANCSDzESkM1
# DATA Bi3IbC6QNuniZY9aXSR7tFd2KgtzjldU1+AQVnkN/xru/rCjzWNPwdGPq9TSQ1ijnXgREzSIdEukvhwo4Wrymvc4rMsbwB0coqX2
# DATA mPqZNYKURYvu4KzzipUQnMvbtqNxuaZfwy21twv3WMD246tqtQXwecgG20vYL/0Mun9CC/UkXdUEIIowTlgwV6OaRTmWWhyO+ZKs
# DATA gol7zKhtFddh8Egmd72kVm4Sn+Q2HMwnrY3kz5zNjAZuH71tZjFobGjOFNXAbHPJruYWUoUCa8NqBLc+PW2RZxD7s3aFlae5brQX
# DATA t0h7m70olW7JgzGopXAHgKnWz97Gwi6Twcuamk0XlsGj3z9xQryX1E57TxA0LdqJpJYZKDDbCSHB/MICIqSgjDoWDJQM3fxUrR7v
# DATA E7AmTaOKhq/FxX2ZeuBx++D87PAIGQ8+7p6PQY+lowlwTwOcpnaGvlG5vlx0/Bp0Klgd+0CrhlxfSI33MW2yIGYdM+x1tKDtvp+9
# DATA f+qpLMcBrVeuVdoa/kaYAy4xIZXZHL48hvXvwXD1f69VVh/vHZ2PKTESUeMCAt3zQ+zpSv+cvVV07Y/ZqwolUT1A2C1rLkNujVVu
# DATA BCNLZ0H18W6VNncG9GuXTsa9BzABajT+Zk2Qt9+fVhaGi4uLbEpZGF5fyBAZsOGORfuiqefJv13q/HrbPUJSXGMtAgcwpOJ2nzUq
# DATA 169du3q9gMtZ9hvKpZiiuXAkH0GPAdrcCY5Gv4Cjmnu0hUMzqFFB+XS+W5odMjIVpJX89mF+PKhlXo9b++MnJ3s1TQedeDJU0E8H
# DATA EgUnmHMEOX2Sk3qM/linTbD3wt/sSW6QW9Fa473G0O0EL6GyUPD6RJSvTfE4z2Klr9N8xMzRdI543x37dm19lZ4D9FX8XKQf0L4j
# DATA VgSapHtoViJ49FFtEUM6NfnHh0dHJnnLgac671Z+TjdD6WTCA4MkzkAY+CImQPAl8mQIZ94I9CTGrXCV/sGlD7MMpyBgAUZlSJXk
# DATA ZQ6InppqpkkEpU7E5+Z1/7B3ALSNZ4d7YwYm1cRQFC+uxetXbywDI/yAKNKr52f7zRsY+YRVAbAvIfetZkvETOISXciBpnvUg7BE
# DATA hcBfMvuH7JUYr3VreH7EktU+XHxZVMbNgmQ82wavb4zeBCxD1I2JXxHKbVzkjHB3YBs7oUsHHDpHT2hhmbPnpnN2MEsENnWKcu8r
# DATA SB3VJb0tuYmOWqejAew26/xAVop6PWPYgGml6N6w0CM7WWly76Guzc4Ng+4Pxil4kz/bCmaWfZWMofgfn4B98MHQLgrSkkL9z086
# DATA IWEC82lwok7BHmWB184iVUZsnBAPk5WK4LfotDgGLtmxHJgIHEMc8Cy6gVKlh9GtNB1+dA7iEuS1NwDXKngk+e0NHwxIWahta1U2
# DATA oO8I9OljQOFjUTkz8ke9J/Bf2IaH50Slwi1hwFxSMCNphN1cPZiuNlR1dzugrOM4YxbCZuWX0MXlKxVg+7rKyGbh0HvFr8io39b6
# DATA Akcb16xi3YhFV45dbU1yG+cnJyQDJcazf3SQ5g7d/DNUpRaqnz8P7ISCpWTUsUQXI7rXnxUhFHEjrOd4ZBQVHaxJTMrQHWcrxJ94
# DATA bxGKZr7w0UMRo71b1ytWlyva+xdzIsHsI9u3wRT8HWEMKMhW1soa9fHTMgV/1fdE5k7gbgHGGc1SphWt1FDOgC7GD7ZVFwmznLqc
# DATA H4Zq8VAkL/VW8opf7HxRyBa41XB+O1lvgsJe/QPxO/xyhu7zepykE41zOHZTX9hmzaYZrLNERguV1JhDIWPLa4LkXh37K/NJ/xSu
# DATA 6XSjwgvF+eH4Ae2DFVCr4G4Hzjg9omzGIJswMz+d6UBj0Woe4VPwMIU/6ZYmIsu4Vbk7QF7u8SPy5aHdEi776OIR37dKTn1nl6eG
# DATA sqRhjGq514VerP+QctYERvnn2cE1Np2b7AyFgJ2fkb1M4GqJdJcgpX8yBek+r8HTVUTKKPSlUn3kFZlDo4Oj4W6tegVsFJHTIKju
# DATA UMJCHoAjHLNacplVWoFgy8J+q+kb5/YRMhDUyzqylC+E0LT/UAEYX/SO+Fd0hvg07dfnuUVTolJ0Wg1sNIw1836bFooKjm+oRRpG
# DATA Ut9aU4BR9BY2+J9KzHw8I8DQB2jBYibMOb7QHKNJQc7S4YYcdQA1KLqLJ4OlvVB6O0fPIudTkNtjS3ZvMt0G2zQZ/Kf5M4FVikIF
# DATA vEAxGiiA62jgIAGEjKtFJ0pgH9SoY5RVst8Ea4ZlOrxL4cIR9HQTvIbKlcPh+RjrZR7DToZqlSfJiiLRECWGms/Z+iTw+7yOmN/N
# DATA 6HrHibvCYMW/pMrwiA2TodLu8ABUNVFaBvnKpC7gCVLR4vryhC4UmGX5Qo9OQoLT132PYDEZAJOJd2F7/T17jaLl+1eysTqs3L9B
# DATA +MtkuqOToOkMCqSkeHtCxpuHd/OPAayV/OjTx00liprwnVBHjfuHGYpp4u6CoeYI8Rhndo20tXpl+tSfR5UId2lhj/5t1C3PtFM+
# DATA Z94RFmefK9P0p0y0Zk4pdOEgXwLs0FDO++NToiDAbH5Oz3QYDP4oAn5SRp+iU5onkxfag09D4pOggvkJpitUppLZh2HV4F9dnqJR
# DATA OhaPS7vqH2aimAv65n84thZoNNE3wAvZf+UwspPQMbCBas2Fkp1Yrk+8VpI+DuQ0kkgOkdjWKKbRVRkiGR7hvW8IGi+4eqNotQdw
# DATA nWSWAD9akxlfEozTZWX9fBfCAh6QyPPoAWBtueummg7B9aUiuheMOmgZjQ7ncsiQywbxHUVfJFKgiWsFC5LqvTCRnCvGBcJ+JlE6
# DATA pkDi4euIezVF9bVJs0l/iu886i6Q5mnAJoN2bIGgUCbSckH3k24Qy2vgr3vdjdv37n74ffBqpl8qubsHd++9d+/DD+99N5ySZ7nN
# DATA 16lNfZERc3GsRDFfsk7Lfsn6DtL5duGmD7fnmhw6gsjfTm6SXyo8SAzmp0fDJ8ccSVoUBR19c9wbfUwX/+qGZlz5/37ydySIKLG9
# DATA 9+nHtabiGiywj04EVElgjzQk2d/4DO1osdOsox8NTcqOYNuym2pR7AgTjobGgxNhtz8jY2IHfK3OZSQJ4YN40+LZmvrf8TlMncux
# DATA 4YXoduMWRDoRHhAvEL+IjGma6ab9uM1TIs9cUgveCYhUjv4rLTX3paAmI+ET+VXR4MPM+uPfk+sZjjZTTXzCLmhpCDEm/n9gBiBu
# DATA 9M/1dmNOF/3Olh+zvxG2ibCHiRddG7kXtqsV+jrZkGw1FPtlZyeXKxwHIT05nFafk3/ez0zAYXlhvI25Dq3vBHSP7rkJg6f+fANt
# DATA IRUb+oX3GZLcWR31GamtpMFNt46AUjPE56eDCMdLb4m6DokWmcjI8NhviRXFlI49QB/SCha/RAS5NycboI0LKQCdkpDq98RK+RNW
# DATA +Ch65dO0XES5fAYbOER4HPUSkCRxdQflB8wNkBKgcPmE2tKoeH9JojjByhHRCQaHEtSlhBB9StMJe+FZRdnk/vi8lRZY5bno8dfd
# DATA N3inei6ZMifdUz+j2V8R14TiCdbTtvzfRCvzGQG3/yKKPyAvWMgyzZCB1NLcsJLPeFrGsQwwOdN8RoMDuO7g/SHfaF6tmAX52u71
# DATA s4sOHlZYfaxIBZVTirEiW6Ps9bi0zmFEmx4UKL/wdzKxXB6JsJGB7nSIjRBgPx5D0Fe/dfaYgBwNdFhDUb4aDMzVkF5syGUO/0B8
# DATA rTDuK9zc2OcnvSK61eFgsoJg+GSTpHxM0AMLXSJviNG+HoZw446uBfP1tVCRErEwDlATB6q1jpjQ6oEbKm3MsW6FqYRIzwC3A8uC
# DATA jgv8vbUPwY8WejgRdn1zzeGSsY6Q0Z3M1GGT2VgrvREeK65QHCcQB8i7p0adTv6yH+lFHBR2g8dTzpwvftHAXecvK94l3W1bRLyR
# DATA 28ir1R1LYCpzmKYnI10o2GpgEYJrRt+74/oFh+7UPheka4qUCRQNil+bK4xaC/0LN/iR5ZCKGXAcDiku+JPoykRdhRt6UBMeRZ9F
# DATA INYVoV7BWod+fkrwwk8D2c1PChJmCvKth4NcyONKx6me5ZQzC2MBq4svw0AL6XnOAfg7sRw2vXbFMlHaodgd/yucRXikzdwTAuIZ
# DATA qeEOyLM7apzdDu8UeB3RDnIwmFbjf+Ljmeb8f8sATbdFkDkYzDQnyueFQbSOOiYpYNbJEU+QpIjMXOHCIonPr3RZwV5cS87O+QTi
# DATA BY7mllxqZVXXt9tXl8KTZeoaTmOyePyzy1kGmGcEYMkLQEK/Oi1TMwGSdlxiuGeZ7/lh5Zmey3Ompe5bXbjITRMNuPM8ya5WhvsD
# DATA a7Dis+JnQtT0E9JOUdMq9NEz5QMEDppEfNJSvpnm+PY8G7UE07h5ZV7EaJynFOATypZZDsI/Pm+gNsrp7vgrsPOwZp9vTc+yWrm0
# DATA sigISX/8ywzyKONxy+zXS3yZ4Mlk24To4br9KReCXfkrSfmvLg414PdJxdx/MheOZ3KDASs8Gd6h0j8Xa8Zv5ApBNxHfS3IhVBs+
# DATA iP2q3cxq70BMUPCBL/5S70Jieye1oZNTDC+nyDC6V+SlF5qYXnphVQ7ho8mqJYftETmLHtDfrZXRwTkWtU5vnCYIVmynCxg8e91u
# DATA 3XyJV3RwYeFPasBQNBhpmBEETaNepCP4rIjRSLIwKguHQoYBfmUnYyR0JohQlHGaIm7TN/ZvBhCFXxRIoOTqoF6kP9FlpCkB600L
# DATA Tcbg6wRshX8fMPw6b25VohkaP2jyUhKW9sP9J+ZBsGUhTGjyUMgfkudSea7a+emBsvsiIvHhWdNQwyMxE2rVzSMFj28aCmo0Vhmv
# DATA CSpQVKfRY3XFsj4WI3HlcTlxd2NBTamA7ayC11L5/EttB78NOuMMEUrdWHpQHD/uyq7MKkZ1hsjOMqBQkSDVm0UJNKCyMIG6IJUW
# DATA 4++MdjpHsnhxGQZGsqwUh+9XXNljwl8tfM8DX/xeJhazg5XWBckvxiU5jcTBCYMgwVuvg0r10rbBTCurGIen+tEoTGnWdDOI1i5I
# DATA 79eNWMs61Sk1pVkInzUJfwU+7JFVDUhYcVJ3mYm7tEiCoR5++TwQULZ5zKgyftoVEa/umCaOIxbEqaUI84/LAFkeigeBvhMs3uRT
# DATA op2dsVhFy33RHsLDpKmAvy+QCe/Z4eQobHXcUOJ7K9+eMofGjNMw+JTX/Wy1DGXrpMqLC1M3ITpe/XxTSuQqKYWErsnlyG+nj9Sl
# DATA ehoptYrfomnNXzzFZ1/S0j+YeuzRXvBXy0kkHjCUj5oC9wv6yIDH+qhmhzcS8dibzzRIWexj9BCxDjFqj+jp65FyynzmzGkxejkV
# DATA tYZVRszo9ZW7qx9219a/c70LwETfvbfxbYVsigOvc2Tzgowim6PHjslWy3iW1CMOcCIMrwyQXm4ciNJ8iwLF3qeq7yZ/MIPhapvD
# DATA 8PBkslft+DP0HlOk8fwgGnHSDyK6aXcdGPi4Fg9meZYidLTDflBzZ5xXo5KM+Qw1NkJPO51aSY4xF0ge7iauWjzexqjW2z0iZR0i
# DATA S8yGCUbIYx7+CraCFSAEDLDCAoOm8ijS1ZiRQOzrUw99Ru74Mfy6Wy7YZVxfzwwt9c8yIgXoAkElHK69b0WWnoQ5IPsIBkYkkNi6
# DATA slb2Gc1NEBpm6010tchxS864G4SDGPSdrMknMCMoBkRS8eo6GVbLJ6e9Afnu5QddfDngyIyWx8wozS++plxqsgucRxEQmMiJgBQj
# DATA vSUP6rLZRlWcsWtNEvVDxQqUNzN39TJnSiY85JKbRuklzigCJJmNKdFkYbMvM4jhrdXQ646hsLOuvOjKkTzOHYLprkk/5BN/Ok4n
# DATA EfM56XC77UIe8Fyv1WdpVE5LYOZoIZ59aRP9PLzcwRMpA+xawRddeRGcyCWDWtTH5ZWI9Q/WusQSdVCNy+wDGUVBvMeoD0rRArZb
# DATA AotdhCsi2c028+iJFOd8awWnkfXnjchu5fcZ/5mP/gk/lamYElD6itC9up7ZwOQG3M1NIIulHWwZift8WdMalWktiByC2SkakA3O
# DATA zwIcHfJAanvjK15D2Rm3Hfg90su8TMkRcn5zLdl9KSbE8PkVTbMyhVXAr0GpZppBMy3Z0uJk9c42XeMrx7RlWqheS9ctVyCAUaek
# DATA pho0GA2zBKVeU+z7iGU4paNCXaoZC3re5eeX2lKc6rhdNns0VW2atGCovLLbqJJi4OSe0tZEX1teQ0ndldRlNU33EPohX06pltev
# DATA x1JYA5lCCJdJk+Sm5mV7UAgl4zq745p+6mGtMz+h1CrdG7K35Mzt/Wae6QovQNDwm3lHPJT9nTXRFGuxtXdmuywXHovOylE6RXjl
# DATA QrJa2cp0ci+TtfEPhplP+xYVUVPmS6q4ase3DGdbSgnU8kUGVaxfpgJqWZmxDsrC/bKrMXWsgrKmDpnbPGfQGUwtmoR+LLLY5Zrj
# DATA QR25jpNXDJdaaR2Euc+PwTSBTfivxk88MgH83WJvshO8P9QWDJdEl/ZXMCsamHsOG6gneTq+tRCddJ6JMEtcHUx4zywgzRiW/Tty
# DATA 6SQi8zRqz1WkJY4Q9KMGvPPCPxVMNveZryoHyYYYQzfNexcMd+1aRhGp3Kb4s5buACGzntt9c3R23o7gOQOm3cj8R472rhMVoM+B
# DATA RtFy85lkwfN6ogeaxusH117i/KF0jwa7aAevncYnB3Rn4KBpD4+iSc/25fS81IOG3tdmEiAc46g9HEs3bKbHNF0QJCza1NIjNPfC
# DATA FkOniyMbaDDkrCv0ZGjfZeZOdp7Zh5awsZGhSSyeL+nAT580L+EsD7NYRXC8dQwbZ67QKdnMIK/cfDFpQX0cTHREGTlSJ+T80DwF
# DATA 6QkBzPP3ygxpZZlBhBIh9d6sFHwW14C+K2VxYr7y0nvwdEtHDvIux3IHheUI7Yp5uDrS5jzG1pThoS/tNTEhLktE7pmFcVWdO/tz
# DATA k/iJpnBAl1U4MfuAX5SLdiAX5z9QrOwn6NL8vJxBJaEDcOfptJt9tZ1MaKE8yx22+ZMk90GWDl2/wo2rTYxNNS8tpal4g3cUz130
# DATA u6/ZV/WchaNdOTyFsUHrWevw1N0CnUYUNxyI6bKYI0WdRDjGCY1oYhbSrHcKYMqFqBQJm1KWpqIAslgYh13yIVuHHqJWioPKyjDo
# DATA OQcTfFas+iB/rUvYbCMiZrUdtyMFaZVN7G1zQk/SIROvl+JdS3YgSbeS3DhNJtNvj3NzUG6XplK3S83vdnGSdrvSAUHUJ3vzWQ7X
# DATA FM4LUdcIjatdJqTrGv9fgOvwHMRkipwqcA2dGkdExcHOhLJ9B8V/hioxYGkEPbb5BNxVjlcfA8bWYtCImuefbVS+PXgifyHJgPzp
# DATA mGoJ5+m/bN67e5uA3GLO2tcqa6TKJNK2wxMAo+wrjiYxsY2BdZxwW6j9oDr7IcNWcSQnBXUDnkAFC2h9xd0HbqT/6OO9v/glgz4J
# DATA CI8LO2uEOFC/4Hh5sy9zBFpIV/jFLxCv8FKj8Sf/of4Hiwusol2CPW6dPvlKykCklevLy/Qv/C/+d+H61avub3q+uLiwuPwnlYWv
# DATA owPOMSgLiv+T/zP/B2DjuH5gU2QnDA0Xp/BsZXtk3fQhAtECUPMAVLR9RSVYbC213lpqzc1tPcC4D5uQCH8B0ACOB4IolaBCApY+
# DATA PECSmweDo1OKXXxAzOAAfgtvh+cHD+YokbtPV7ZurTcZmXsfsHLPBUgGcRV8HdG4gE8fgCwJtRtgNBL6GwDw3hYi+OEx1YeTdBdP
# DATA UERvPBk6J5I9ezYQDPjjwd45o8kgGiOKoIyMO4fo7NNOomTbqG5Naw94FASVrn5NG00Q07n3w/G/wfp/8/q1xXj9Ly1c/c/1/3X8
# DATA r3o+HohcXb0JzB4gm51VLirAxzg+7t06OiQtDv+qTCgIjpZ1rfqtU3o4v0dpwD9Rvv3hozObDKUQ0EOxJa7uSti8dW+d6PbuEbUr
# DATA oYP/+aC2zVR5Y1o5beWYiGMIxm0EEgWZVAJ5lGEviaOS9+O2xDcUJ0AJH7LZwRruA9ozLf3RACDM4XSEaJJHdSEGFLxWeFL50z/F
# DATA f1rCmxjga9iCKFKqCqm9uhM/gwsmdNDKGX16gqLUj39cCV68TdTat1FSB7ex+Hsw5p1C3DPsqwcIWAGZcJ/qkx//OBDFZ/rmjcqi
# DATA tkqSimA4DqMd28zKFFRKckKRERzp8OtK5+1sVvS7Dj0N/IY9RGSpuB6H2+HDQ7yC1Hh2NYjeSMmBdQxQuf3K/A+2AcAKYKx2Lm5M
# DATA mu7v5Ulz2f24Ci9uvNXb3Qme6N+LS5PX51tAw3JWw1Kw/5EDyHQccu8M95Wa+BXWDCMZUBUT82Ptu29Wri7VEZMaZgaOmwAGr53Q
# DATA fV3PKT5g4Ls+LJrDHvIU3lSEVpg3PJfKZ5JNrz7IeJlCV88Kdxs4Jxxu4YoDyBuIdbp/cvijc7juAbAQnIPAfUq9Cst5IoXPz1c2
# DATA AF4YyibqTUAywgO7SVcxxXFsqEsVFkdz9Ily/yGbCTZniPi3gPUz3JNzFGK1Dg8eAC2tGzZXYZhmr7j1pU/rOsLU+XFXihKrQnsJ
# DATA eCT1TsBn8qYa9UkacCxiAUgHx3dwU5m2CvCVaQl3fA/CgBZ0IeHzY/fhXtQ2NeS5iWPWqOiqbftFi/8BbcqjGkaaLS4AvODV69fg
# DATA vzeuL9M5hx7RtDSATqvVavECkiDPYGy2UIQC8tUKeJdBc/haBjd/aDno2UGXhczYiNx5DmITjANh1TuET4ArJpFCcxsypXcPZw8E
# DATA CCjQJ6GZB4OMMtghzdOzJ0pAfzgSMSg3oPr3TJuH6UceiYLeV10Fz90L7PNJg0biQnrPdN5kEgyzbNZwJLVQ4qxdyJDBmTfCYWvT
# DATA xos4WUcY6Lqyvma0goc9GMw7aJ3bBzX8iDZQngr9FSIQQ9R5om1fpMF0H0J1Cnb4dyoXiJLaQ9tIG2kFBpMKTChImJSkH6cFTeqV
# DATA ScO4QeMmBCBLwJR8AJBcZw+OoSUfbKL/Ec2hkk32vSFQ/tC2lN1uEWYaaJux++3OmzzUBQWsYIfH45sWMB+qxU8RdxpGgX1cfBa+
# DATA qAtXfVwO0oAdaAAshT0ELYSs5q8AClv/cH+f8bjJWkO4y7DlfAwz3m+rSB8GYLa0FnUKtyoQ7zsJLKRSN5i6/Bc5YvBZjnMBX8gR
# DATA IO9p3+zYc8CcgLS+XuapZAoN1ovf/0tXjt36defHvNq2NW7F2H4JBJ+6I39LDmeTjzujfW6TdCVOOd9ptnIFSHxssXmAOP765zA0
# DATA sEkrgDxoCB8yY3oH+Sa0f7hfOHcE74R1A2LIRTgpMz05ZMkSTUXnSFhSY5n3nRZn9R3WjL7TYnH3ndYYdJlwr2tVETO98s47SEH3
# DATA dqfyJq7x1HLTB7x2ZB3H+VhzsjGhvYGhZZ5U7tzE8bwK1vJR8xRw01tcm/WDeu0ia7aARpww3OUmTcy26yc4CFu3V7ZW3l3ZXO3e
# DATA 3/gQWMB6j9uVpcaUfLYYQv4OUAAcwpJcXOguIPD3IUBnRq+u8qskvwnuSmPwHD7uccuh9FpRtcD/Y4DY1BBf3YMpxQAb9C0MLXRv
# DATA lSK793BPC0vCHRQp6WC2gzSQAb6hou19piZjbaeq7jEhjGAsgdwWBzUQeA5xmzn8cxZ0UERCUYS3t4ptVzVdEPWaPCvbiG0/eacV
# DATA MLxt3tpYW99au3e3u3Xv26t3u/fvr90Ok6+sr4tjSyOh6CjJbmP1PlSZMvUK0BZKFDWWuGAdRdwirKvntxJMbz6lLtUFSMsMdtfW
# DATA gLuyCIQbfFB+jU4nCPIJPicOFeXnBgeJDGq/I25xjzOSYKbktcb/449/Rza5PFpojHDVorg77TvQ5NwiD5HKIhxLpqWCHCltlY34
# DATA dXK4pOVU49sOr3A82odMinfhp0AjNxsaek+e3Jz7GvQ/Xb/6X6oquFz/s3jt+nKs/7269OZ/6n++Lv3vOslRfuzVK5x4iVDNCuuW
# DATA bhSJ+iS4ZYH7Cdz0UD0qViDcKa8v6y9UBOnfw/EcMQeg7xsoZNVshL4kmgS4jtSYBJpX97cjkNEnoCc6xfsdZwjOP5Afh71qrugQ
# DATA hIf1nMuao1gE9oNdEMn7mzz0WYO7358FjlbRZ/3vu+9+eO/Wt+uejxNRZ/tMxtlHLAghYWNGTmN3ZPx+wqhF9H5+H1F7GYxKTNTa
# DATA 7K5tbqy+X7MI8AEkvPLeIqFTjuHIGxNBUXH3Oysfrt2WUwVxU0JMtAgamaHwtCAUi4WC4WKBugoO8AE8rdUnWYz6hTffrE+rka9J
# DATA 9w6eVu+udtc31r4DDB4BkQIdTdKhnsDqWkxg5RxM54LABx55+m/An0ZPZIpkEwfERMZlgN6SqwINxZH7IB2IKYOgDCw8XVuJO61U
# DATA Wqcxe10x5LPe/Z13TGF1fUqtMYeVCjuItEB/YyOWFpZvUOj2Rx8RGZdNi0G04JFQ26ujPuwqPpKfIKUvLr3J0aP2q/os3cHR3SRN
# DATA UWrxDLF+XRTgKRXBGwHFlaeOEdqZjOUVA4rRjTLGA7TcSdKbtYsrV8Q5QR2uKAIo9beaJCvXZyd9/QLkSfnegp1n5UPtq7sr31lZ
# DATA +3Dl3WAZa4A7B03bUu/ym83BGSpwxrb8u1FUfJybo5Wg7cHCh7risOn4TLaIWhVshaSQ3x0d9gnKAXyqwde2HnBGUBmsEI1rC0/Z
# DATA aRvJTnBVI2173NNavxznUnV7pflnveafIweC/7Pbau7A/gUTdVJlxd6lOl2QBwo6309PCC4Gh832PPEEOMRSBxErU5ScrPSHdYVz
# DATA nSEDhPL++r0NcmNnEA7nv249i0z57k/k3KF62HXMAdKEFyB11FeUF5ynkIWeqn5r0GUIb1p0c7PjDZkRrBTBE7htBpPiVKA+gGf4
# DATA W3Vz+luRZfU3qDOYRwt/7I96ByR8uMRw5LpSCVGdS6OXePjD3rDwIltO2LBXOtoWF4kvs60s7w+2ttY3JeeN1f/rPoDZ364Gp47T
# DATA 2Y78tG5o1rDTr2/ce3cVtzEQs1hvoYTjcJlYAfUvqND4TgpKwHfhQg3bDEEJxte/7658Z7ULOi4+aeB6QQED2VSuJwS+9rsIX+tm
# DATA MCumpBbb1e814fbyCEgPBn38i9y8qrCeWgvw/xarN/MpgekQduudiutVvC1FWkuc6iSgYXnc9t4ujSjd0Ffw71sMdXeEaAMNxxM6
# DATA Zg0qQlbwBY2+a9F/Md0N1KrCjVxVQ6JaI+X6eOD0a/sD3Dim9JHAjcP2KQ1F8gNx1K/S1RcmJeqigYubq8E/WAtHhi0tuDX8WO1J
# DATA Mn84Rqq3hxVgvQKqXVHI6ywgRM35yceAULODL3Ab5mrXuDn0liwymv3usP8EOhM/f6NDr8WUdfNwv4ZP316+QnxI+J/6RdBpNzP1
# DATA 0oyhZhOuS+sUCWzfPUeFbQvl8xo9h8vwxHUzuZN1yIuMWdIlObwF/QF/MK63zoas1yJpDoQ5313s2wmKQdHU0m8w1VWHZFkmSx0n
# DATA arkhjVK7F+azbNebJs65NRtmAS8myiRRudgDZ5mRTj6aj9j2yVyNJnet3nnbTWY1dnd42GhnB+Xg4Twbw+edMRw0EjBAUn99qq6b
# DATA 2AJRTdczDXBYQTe1WDGAp6UWmcrNt5D9uLMyAu4dCDGifwWRYlx/Rw3r8m9L/oVvofKvhB9hPvVcdW2R8BmmA23rO6wRn7nG89U3
# DATA KFR3cH9j7ZaGpmhmol2HDQfUck5lBeMS66uMLol9GA28j8O2f4pQlk47hak+Y1dFJiv4NT/NaqbocAAfxl8zPCby8zArGOvCfAGE
# DATA 4m/xgol8LNJ9QZfFaqvO4k3cZch/ia4MkGAXuDI4LsbfA+QCI4cO7Cscit9QBysRiYpvUOklQ8qwNwx6VHZYrq+8v9pdu4P/TeUp
# DATA ulrr1b+1NcCLPTA03dZAoxqDzCBZsfJq0oygJjf5Cr4PFtXBKODX0BA+flUXaABViWHUoa+wCGasAiX6g2rmPOhY8Yl1pJnzl1IF
# DATA atScyF6TkQhoyF5EcE/occgWlsm8+C7C1/9YypY/jejPCSVvzySbo96iyeX5cHcIYm2wR3TiGPHZFBoCcqM+eVh3M3Mbs9xR4ElM
# DATA jv8lUSnCCUo87RnaBBwXT0iMMC2BCw0M7KjmGuJvK/XZKi9cBwAOecz/nsLtg646A4F5tXCMXIvimJSiPqDnMKA0waq+E2TJZftC
# DATA fcmdq7h1KjcczZvuz9h5vGjJ4qxfuXVrdXOz+x6sWBRvmSOU7um87aCe0CMXEVNP0eYjJcKWtcFnLXwP+zGoIhE0C2/02iesfYTw
# DATA 9Qe9EXt/VJiuCHagJ4aDGXc/46jOhG14g5jzTK15SDFhQAwDqcQZHoTv3OIHnYBvWTWz7iEBNXgyp8xDmJevFG45xDo3rmncHFfD
# DATA YnnTt9JuhjFT/JNsRkOw6IwK8wn51+QuDwo9/MhTPNmOaWFOyI2hl/xXHKmv9lUAykK1EIBEhrC5qNJQQWdcTCZ6gnCD2hGJ7nYQ
# DATA joYXBtDE6FacC2MT3tRMJBsQBF3h4ZtkLsum6zy6oc2YIVsuquQwBVXXCV3FtsNv/AcMoMm0acic8UdlfG+EZ7bW8r7LBIbTlyCc
# DATA l6qHuIMh7vfvbt5fR/WAu2ummiBk7bJgcQ4IsRGgIFIkXU7Z0/Cw8PqpnRZpQBVTc+HRwNIztxS1OqQp1OVP4Mn+AEd84UDLgxWy
# DATA eiZ3KJkS9eU2hnlpyf6w4udBBV7pRPvPjN19697d9yAkcivTzbZ3KZLtAs62M1R0HMFcYc52Lr6t35h+B7LkHu5eCEuSzgzC3K8q
# DATA +WXIlm36QTORLghbpi/Tek7KAtVMxdCBtoY500UPvh3Xtq/4MrGT6/VkNbsmUDiYpA4cRgjyiPeHnYBzjzb8Gr1pqA+gRAa258Ld
# DATA y01Opk+TmWn2FhgLpFMle1Vr9/qyWA7ou+0qRzogsV5kUWA2CfY+JKWZfMB7wk6BrMh1wjIb+gGt7Z0kO+Hv/dr8/yXq86WHAZXb
# DATA f5eWlt9cjuy/S8v/6f//tdl/N0EVAXfvEzQWYnAKe9qEnsegVwTACFxDPctxxC54noiB5CsS+IhZ6vGZse7KE+HIVWPs/t7J2ZH+
# DATA QFhN+EJ/umjgl2pDxgv/i1iLv736fVRQprHvcyubm2vv372zeneLIh9IEEGiolH1B7V32uzusV356Gznjfo7yef04kqndeX1Ku5j
# DATA rTto0QPHOkAQvk3LkY8af+o4igroF94QTwCmCp2RZMcqtPXJ4Wuv4bw1ipWPvwYT37XFJfarFKcsJIz+aPzRR99457WPHi8sND96
# DATA vLj/0eM393eqsoUlVjxb9So3tCuqdTkeIzOC7NHGHsFPUmOEiYsuVMrPaEsQ8Bw2FxDESwXQ2rPmics3EL/kFrpMWqyHqlUP+yeg
# DATA yNPzBKxYSBwspungdh4ExMufNcwuiAr2k8PgEeH8SI/tWWuPKgGcE1QWWn2vkTUXHB61w6h98Aj/hYb1mdcOXSKRo5K4uf1fZPCL
# DATA eOlQRQ0ebxEzOayYhcfqDfvGj/EvWDdVhP4CqAG5SoxcDYwjZpI7obekJWyL3Q9Kkj/J6nd9caJv6u/MVN4LzHphl1Vb1Xa7ubij
# DATA 05ipBrUjyXJFs1/f6bgcqasKDsvyAg9Lq6qXK/zNV0DPWhe0f14aDmZPaGyr+xfNnTfg0Xz8rH6Fux0JBS/fUhHgaJawUcQ43KhL
# DATA zSkHjQRymyXgpcLtbpYh2JW7pcedwY0An8xSZ7gdrbyHV/atD6qZ5fcy3IBkjSL8zt3h2XuI/xMtVfSukZ5o5xxYA/AaastX6l9U
# DATA u7yDEViIILCF/jFvTxByDEdjMaXU9qku7zu0tJS9mM02vsT9CRaT2GfINAGidep2sWHyetjMF5tbMp6YHyyGb0USES6OI9QfsmdK
# DATA uBzUV6XlAp5xY/24OsVb7bsbOinBH3hla9qMbeido2h+9d4omF8Zt7TCyeam0pcbxUSNTbIkxtAAxDeX2ZBn2Lbu6vegueb33XcT
# DATA lei7+C0ouNfuRUu0oH7318HXe7X77v3N7weaTv3kyeHgqC/7noy2HVv1SiKoDnRJGtdoMpY6JrmpyVgunoKPGJkYUJ91JUQ14BMV
# DATA sBMWd/vde1vdOyt3Qcehm7rTF5bQz9vt2j1P92z/Kti4fQlBmjyE4WVmDMpfxF6fgz/l0SBEKZMmBE6bs9ujVTBhxoIRpFLHYuWb
# DATA Hdo66GUdfy1eLxJPorxEQMfDOyO48AFNjkqL4Kh0wzkqhZ5XVGyuQFOYtLeo6vKaKn/jBecL6+BBS+uHVZkn2ywIpC+MWEDwj5M5
# DATA DzdIeU2ceoeryByhVFkr/tK2abPnNPEh4MSRko3FAUyahUqHQmJSsZYUiL3KAe+U9+Gte3fW721GatvMzpLe7kSPy5Ezqp6vZ9V9
# DATA lyzei0M4nNvYWaivo2Ms7CL/kn/PxaYENzmzjCVZywu1iKZ4bLOkE4fT5QyKEeGq2Hi7OicD9hJ9wbbS7Z1cUYHXrOSTxQaLS9p2
# DATA P8J8sVMYBYTc7yRNPq/MfK7Rt9sMQL8TqXvpnaq76RpBT1IrD4+pFrGjK0IfBIIQpUVJ6OrSi+0HKgB5QFDZPaUzZRappRDqQLd9
# DATA XmxOrUErF0KiQ8CxWFimXZP6n3TTXklDgZFk3CXPmUipWw8OMMmkuBSFlpOE23CfQ68SuSV2YDdbrEOYYuB8rthx2228/KGn4quQ
# DATA 7tXqq2Ye/eh8SKIBJ1ywjEV9fUwNqVHKhoqsrF0/PHKfYnoQaNuuCuIqjdGKC6JeqdptBd99s0LXyhrlpNdI/GEp7KuvVeszbyzh
# DATA 5dD2HFdzsQ3l7mQUFpoMlVHUqXAOki7tNVU+UUQjvess1qnzTV9bJy2ZVkpCU5s2Db2nC9XAT0deM+nRtROObzpH1RDakDlcaJJw
# DATA 1NLen1U9qpIVnNaPLyzK1hyULkeZz6/F9sgEGbp8w+Y7Jchj1qk+Z4At2c+NX0loms1hlKL2lRTQWGYeY1T7gdNswxc73lPJkkMF
# DATA 57t+FStR5y55rMtU1MJYm0h6DZGcgZ4c9YGi424JK0h9Lj8vhPQ8mB6mNM5OwREc94gqGBFxYreKulrinYvKpOnR4ix4P9AdVWEc
# DATA eV/YrR4fjsfk7xMsposqNRZEOGk0XFQ4dBEeSc0eDB5rAUqfy+kh5FzXobc7SNgKY3p0KARAkLTwJiR3Dbo4+duCv6Oml+bgrlKw
# DATA uiWswF3JPP8OI5t1LrFR2P2TG5GufdOBXEKic7HCHGVizNVgmJWHdE3SISAnKUaq3dAxmOS0Lfztdpp6B7PjCm37cdyZXWL8YOXu
# DATA +6u5jd2vKC2c68zscNGzdPYF4i6oCxBXru/l/xfeTsu20ojSUsTZuSLHmJLN8QWlWosILV9nJ9JUSfdSm3QsCpftxbn9WO+OBSJ1
# DATA cdWLT8ritoDV5rQGxcehQonUnPX2S/Ojg0LlkML0jhExdkDiTJLvxKeALoz982Og3lQPIYDmQGei3njv8JAV3xilhyAlnSXlpJ/B
# DATA bVEKoM0c+3+3Wk0cFHIHKa2BV8KbBEsvTtAzorLY/7CwgmEsnH1SQZvZ+S4F5VBuydjzqo+S4zSDLuk4w598PVc2k9w+8kINknrj
# DATA Py4MB11yZWjgn6RSuVFDNy7Mwp3Ir/CNOS1U9zZ3dw6+i2/8mnqWg8UxyalCkR+M50U/CHfIHLVMExuGZnJyjl8G+ySc5kFFOJ9Q
# DATA c8fPvpxKV/JlFhBUEXeA6gNhR5j5ZMwaoQLHGs/nBhr1w32UQoTpzXsYbgfVy5K3KTEXPcSF+ZiGXqjhiErU6kGy51bkx+sJ4SJJ
# DATA zGRUtyLTTIVMEoGdattwx9zgBCDdEOy0ppPGd91OxER3Ri7QRvGRatd9ATV/6NbzBWVEVjN9ciZAGlmcR6bd+QV6GVnEFFrQnwVl
# DATA 5GdWLT8nBNBbck80CnPlufvOnP6lDJWyD4Z6SzVigB/bKv2JcYDJGOrsGKEbOiD51iTPyw4VozKZnatdJCtEPV9+0JMt9/yEVf1z
# DATA lz/Yc3078+B446rZVN014EpwX/iPgQQe+P8dHx4Ivt9LdQEs9/+7unj1zWsx/svi0rX/9P/7Ov732ivz5+PR/O7hyTwGTZw+gRji
# DATA k6sYJXbv9KwJ24RwGmPoKHjrO7jHBJc0gI5ELM7IK1Dc6cDxl/zt5pxX4OkT9sZDTQauXPXE098cyPvneBv80m6ACXwMMhUokgx6
# DATA +U33C7RehHMvTOCWhaIBqEzqUjjRfIw/73RHvV3Y9lIkhFsCgOxVaR9SyiDmy1ptOSNnNW5xwJLeCpWepYVe2TCQXfiUgRYUsAzf
# DATA zpyN+dTfhad8qqES/tPElmx10BLfb5rYwaD/AIwEQkkIj2TJ4ZHQEwtJAg/wTPS0fXql1SaHN9xie4BDb7DMNwHpjTQntu1Ox6OQ
# DATA suvFhavBacZB5hspW50ETkPsFo2w651NWAxA8Is7U03Y/LykV9Tus2eUaR2jVpMqdRw1nDS2I/82cjF3zjjfEXUcBVPdh5XZwVVo
# DATA bzB1xcnRcBpQTIGYNPYLLQ46G0tEJQVevjBYCj92sbQaTvGllrNqYYlYiHTV6j/KJEMa7eDvOldq2hpBDOHGq7ETY6GiFLfvbiLI
# DATA ikmS4uGUYbE0prfsA3GKFfZNDyV7if2Bv9pxt39VLTORHzutB07Rwa3mZbggF4KeXESgJ5OvF/RkBkdCflbzVW+EzsoyqRreVRpN
# DATA guAgHTW44/2uqatuLNSLrSeOqahgt+DxY5bEsyEzddfov2ZKocIMyEJoow5Xa0PCuMtxcxrZ91QK11zCHTrhRAqXSC7gkyal2zo1
# DATA aKLAUu2NQxJxAbrtoDyoHEWn8bqWYDcNs5XgAyjxvY17d7e6q3dvezI+MuM+pHrCZ/VJXKMTKTKpk7ORoUjXNVGCZH948W1wLgo6
# DATA HA+kv19gR0W0eZDMKCi/FtSTi3kNdAO4ZSgm2lh8v3p7oyFEVRBDgQv2diFsAKGOgOd75FtJzJ+S2Q8Rhh9f6ScSa8sYBPCcg2B2
# DATA Byj4si9nn/HRe8e7EDg6PB9LXK5E0Y7Fkxm/Ug2l7QwMkKcXlN4868h85ID3/OVYIPlrJha/ZvK59JgV/Y/qR7Npm50Y4oNV4oz1
# DATA UGWbia9UZtxyVhYXeOwXvM5l17slC2s/j0oQul67VsgeGrdEdp98TGii/varDIbLIV+5QnDrQtCsh8XYXdmt2y3MoI3iWapw6uNk
# DATA pxybrbLDNmnG++8iDUDgdw+rBcI+vRJwPGBgRaimN1J79Do2o0kplkAPcUFnEGzWiGEwkDq/RWDaLqvhoxMy+FGWoIrnRG12qVnY
# DATA YZ7HB3uj1uFw/mh4hn7U8z5cOIGDCZxcTCfwVMaypowsUCsPgZWX71Fhpea5Us1F5/nTDttCmjT3uRMR0koGIc/p68n02YeZz35+
# DATA ktuY/xHrmf0QT533oPBFB7XcHTaKIK8l4AOKR6D3RvfABc5zIDmWkRqH9Q0OJJYg3YsTOHYzRNVpv0+HYrTKcPKrWhVzCzwexBuD
# DATA U1E0c+cI9p9+jwpua4tKql93XuAMFYLBxiB2I88lSSMdg7sBP+M1CY8gntp8tMOGsA7Hju8BVDwaFQFmCjgd5eEZ4051Fm8suE1T
# DATA 2snNQkWo7yBDLSox/iz+BncKLNrY2nAOKwcTeJ3TLVIwMvHPc5J/BQgFApv5J8GhKBgKQbxM0O4i0CnG25SJZ8j3i2rN7IwU72SA
# DATA eICOjoH7ayHhURX53QD1o2JuDEgICcBJnyJOEuCLA4rST4lFEkknPwXIJeCErACEkzBKViOoeXSh/xgIXcDN4KhHLRYEp58Sk69I
# DATA HfKxQj8RMNOvqdh/ATpLgG/iUiIiyrQsZApB95shwp6cHCJjMRRo4KEqgJX+lFChnn3x3xHEPM3jVu9EIEYRxEhlHKlovwe8MDQ0
# DATA 8oDgrCz+1LNcnrJH9MTVyah66PvfEfXxT4h48xNEu4KeyfN9wotMR9ejkXWzkeyyOBmZoZDnPxsyeAbAtORX7jp8eKKTSB/hRBM4
# DATA Lgu+pR3wvKiqf12xU+ePT6sxR6heKFKW2dp+9Y9/zwzQ0B0Abq+l1S7ckgNOF54uvyGEL6zYXxFT9FMExm9wrX5duUiW76SND7H9
# DATA E0AVMzTUAmgPs/oXkCF+jMhgSHj6xSehM65fXLBZ+F2KnERww6kxRg+pWKxrVhILkkLKRM5auaAQNPSmGjzKz6cDl6gH4Y1RehtH
# DATA t4bd+5RYY5FZ+5+no6MVTPRAhbYd+8ucBlXSuOdwd2Q9GAWtUV+EAST1HdsLLqnq0DS0EV/U6oGpLlGvhc3/nwHt7W/dDvSlOkJm
# DATA h4O0alS0OYJmxeu+KSqcrN4zOhWjrcRk4icNK9C9HhaOO2Tppu4goCftDoa4HJEr63a1uS9f4rv6zo5ihYj1guOUumwNFGgsUhbK
# DATA IzbwdtkL0bFgC9dp7nyGwo4Gg9MOI3Pjnx7Fyi4Sb3jIsSxgJJ3/NVcIVO1rLwuJZS0JU7KZ31ELno9XSkO0cIUli5WkJ0nrRsyn
# DATA dI/agcQXz/HS4CmiTumkm0t9rijIJpSWeMIIBFr1Ck9JFT4ATG3YJNXAKdEVuGcIEUb7EPG58uN9dE2kM0s8RHCEUeyKjRWRGDcX
# DATA +eYFrtlR6A3ddQrX7N/CSv2VLE4+JMPVmiE0mUVgmbOY+LSL+mlebzHXAZ6mIRr+NIj5wCsWLXZgRR+c4h/i1VaPVeYZADX5cydI
# DATA ui1M8zt6pQrekqtfdff88AiFH+/u57++JBxYqMGLAcGmQ7T5gllLrWVGGR8FSnvM+XDYctc6VWE3kW0M8s/cAidzgfsWDaTZo+qp
# DATA 5xbBW6JuWs2mxDyoltPW+dkeDfk+PqlVv/H9bxx/o7/1jQ++cecbm3/Gvm1Zr6/t9g1RNF3CNYsQHyrqEYYOWRyFSmuN+1FcKrj3
# DATA WMAwQazZPmlUAmj9ti5CjEq2wZzg5KVTbTKXeoRQ5RquBvW5MkcyrjdPfXUmm+1LNVeE3/Iv2e9UaxP0lHtqeissw5Dn2cX3qDfu
# DATA jhieEzL0KjDF9TRcCe5i3qVQhWiT5Vtcs9njC1qzCWxlRJ/r+ls3yzioyebrNz5fgczGHiBm+pujzclszlajErY3QBgthC2VgAyx
# DATA ToB/MoGIeZ9yQyLh6+/c2PsNQ3lgcGFVyE1WqZj7Lb6laA267ch52VbGQs6mWJm2OhFaZoFfZMGECd2ofLZF1pMMPmzOBBI5rGqu
# DATA sSImu4FvZ3PcsbEEfehuAIWDEIkqAiZVX3898vabqe0FVbP8VxYcOdPnrEt12MgyrkZB0y5W9XhBg+00PPLtqW6tpq+ifcVlksEw
# DATA SZbaFEk+UWUVyOkZJZ4Xwz1J6M5UuU33F+2apB+wBYdnXam07uBmaLmLUsm9nhtZCx8Y9RsZNiDVw6yY2giFcqpGPbnkuYxeq2yC
# DATA xuuUUNIOFIl2zI9aQGSqmxcRaYFSZTQQdlmyLMFdvEKgtepOBT34mEzAt99tJWPLlXYaN5J7wf9q7H6oDJWBIb4CM6PZ5wBiu6mS
# DATA nnWbPyePG7zApYeAXe7m89TvtEu6Ggz6qV1fqOcDtjOnkmvaC55LQREv9SiKjzzusYs0/AqoII4oerv8lPqAktknmOR8nHdnnu3E
# DATA Y0OiVADVtbxvVfnJk9ieUJR/kfmGHLbZ5IN4ccXHRnJgeAGb8qBddbpTr1ye/sFpVvEaJLpVAtdHJcdnqNxj7dfncsf6Dan2ZuKT
# DATA nKIyqeZtlbuwdD/ODZOOPdiqzk+01ykgr3T8dORZxd6Hexsry2Ef6hcNWtRJ/zT1Oum5CUDb+K+UxJIcfPGzyh//Ge+c9Ei4CLI9
# DATA QAqQ2tIsaOsZ1dUnpDUG3R1qK1Fx/HtUGX9O6vJfSwP+5lIjU6CZmGH7zp/B3aPeE2TwYOXMy9epyM4BpGJyt/BH9HsSuJJr0iQU
# DATA alLRwWq96O/AL6cgTkCzEChad+zyITv7kepRecOgnei68W94YrG3PysK8WpZc5Bb4F6CzEHqrNxaGR2c43a2Tm9qauSEtne6gJq7
# DATA B16+5ks0MXZ78kmt6rT8DPOP6pAOThNghxUigDGIK2oxI32lyhGs9QQMKdZyctgWi09ilsVfbPVjG5tovhjrhsxxamenLbbqApya
# DATA eEXBn8oJQ5ZnEpvIPkcELODlZTV+2eY1SXFAtSzphGaTwmYw+g88wDqOMIwMih39hv7Br8b+Vom/WsY4CTup67simZm/oW5pWPeI
# DATA YAegROz0Bad5JN3RS2P9Dv0maEbrNSpfRxlTI4fz0Mf7EH3KwxXIUvSc+swFSIqxYAH9b83rb5JrrmQfe48kB2dsoOOD8jMyUMG2
# DATA f6l9Nqus5gb53cYlLNRUo2TEtd/2zdopG1ohX7R7WnDaqNrfJuas+UJHf8tNjv4ODAD0xN0l6JczBTglv589XVglaN6HQeuS3aPb
# DATA pRnQ7eKm0u1WM66nvN0Uekk6Zo5vD55M5+VAM8IgQn8doZsRsBbRUf6MT+8ZDUKBFRLtyjcrGZOpqJwbbBgVjiKi1cYT/fMv/gYL
# DATA wczYoIqH/G8xdywfTJX/QKbNT4QYiYr+lL79KVnySIYDmYBEOrB/PoOc/5Xr9xRkN88ZTjV7jnOXbFlUJiLQ4m2zg+EZ7DRgpuIT
# DATA pkSqLf7HCOB6mfFfdFF96fDv5fFfiwvXFq/F/N9LS0tv/mf8179t/NeGh3knoo7BiBE4WLufxH8B+Q443PRGu4dnSMWlTg4i7Y1n
# DATA iwFLUeOVPbEr/gl5pPgXjwgj9sV/9/FhlzIjUx3zcZ0ei9/rthyxW8M471mpqRF4wYu8fIiAFYdnT9iA2w4gn8MYd0BPWKi2fjhE
# DATA B3qMnsaLzMfq084e7VatWDUORWp3BadYh4cQxMlvt5eWdxyu9B5ETIwtDBAFoXuPVqZ1M3AIDl81sTaNqyp+8kelAKSWEUZwDQD/
# DATA dm1za+P71RDfySI7cb4HR0MAxbii2K6BZ7J6hGQKvkzhxmMgENTC4HEtD8kmSauTGeBZaHPfx/Jv3du4nRIyY06lULRuzFJHTHaX
# DATA zwydgcadc+3AR96VRp3s3fNMh2ZFWRMRkmLu2jmzzsowLWg66G7S0iyjOLsCP+o9HDSz9lCG68CECLQvSyxbwfuwPSFP0A7ZuXH5
# DATA A0QG4XXhVWYySxu9wP6lGlp+FRBuiJPDHxGElMF6pRmMgQCYmZH0KanlLQonLtspAhRL/iQPY2nn9Na9ewhf+X2a1JuhWxTnoXG7
# DATA ch0NMcjoCO31m+Rj7l2sIY6afUhZ739MtgHZvTUMBS58g8eg+JYZq6R1vA1HgOBlC8FN+m7kXEbbkX2e29skzHBiyi5eJSFYqEmd
# DATA mR2++KkQ1kXVCS5TujeI0h7Xksk+WFFJsdaloGEWXLU+SfYv+jgbnWGU/of9sbFeBEaFAguGxj/UwwCFE5jJY6beuK7hzBkee6DJ
# DATA wKDhi8WlxvXlSTXvmIg5zbqFA43ZFkSRrW4gZidAJt0LDxI3kS9jRLmCFWAXfuge1tP5Cz70B3jnErabH4D5gh2PgkEh4qM0YU4/
# DATA 7mJFphRxmZCSSRoVS/IGbVbBrmXiLQqsHP50vESwTCYsBr30uUONCkXjCMxE9fooMxQzxfhk4YFMli3ktoPJkMYlbbvsdmwMZ2Q4
# DATA yChEVA9SnwHo2fa71Cg9j9i1zAWMV3Noctk2ihNjgcfzXA7OhjxMxAsA/xExfzzJAgv6RZtR+ectP5YyJYpNzuBYpxwq5Wg8Qo0H
# DATA h41jocm2UtFIt9ngcIXKkaYWRCtmnay5pwrakVCJFhowk6PNQToQzw4CmYzLml4oXpOMGwGXRWUD9YVyoVZPrBI4hSAkXhaRvHtn
# DATA tXoZVuKslCm1HGeKjTXlnmHfe3ycpF8EPUy9Xg6fWN5B974LR0ieKznn/TsDN3F9RpB33uy2QzlwJ3A1lDBdEAjIIWwSSxmcxdxU
# DATA suSZ1LM5GWZu7sPV91dusWzJNOebX/H5N+sRqBgKYu+gQF0SUwMgBWlKAbucZ3ad4bRKe0IBgs9PT+myPKUSRTXlpVBYwxCwdmpN
# DATA LxtuWndYFAcDo6zpjgYg9uFdQV0j2uqOqE4T5R549VS693gBzj9sCkRBceB/5DvmbLwU7YXmZDozy8ryrh0GDqGEqW6GCGenwOpa
# DATA Yx5jRqtEIeHNHl7GhmEYT50iWrQZEHhiVKYZBWkPpuODnBxVcRjqVE+JcjIJ3JE2iyoqPq6+7AXlK76cvMjF5GVfSuJQ+H3vrxMI
# DATA 82ahsM+a9elZ6xsMqyLgp0wXQVYzYAyE09n/eiWqRR6ex8sCqYPOtOq5NcAlQ7yAwePyb+uzRapn9/jZfM9eICLd7qCRYpIOi3B9
# DATA Fsj42MfRopylKtNuHMlt4xI3jdlvGYGf93bKR3PJ20d688A+NT+j/Yx5Bfg2kQfcfpGrhPEOd1rGUW3q5SK6d85wtfiS14oXulLM
# DATA ep2Y8Srx8q4RpZeDl3DHuPz9osDvz0+PuRlvIrPfQjIoIRZJwl85iP8i1k17Ry54CVtpkeCOvm+D/viWE8dIlTlFrpy8XAiLhute
# DATA rbJHtWD5bBCLZC7WNg2pZcHVV99Ka14zNZPcF+GMiHyi/lDEP1omXtBsurP2/sbK1tq9u93Ne/c3bq1Wg0Bb9U6S8KNThrjxmzqM
# DATA rU/Pj+Lxsrv9KdJsMCxUYLSk0w0z93p0SRmaBeVhMtNf6cywaxd0AC0nR/92Z23zzsrWrQ9SCyLq1qV82JdpcvMBoy5XPDqMCDv7
# DATA 6McPGmbosYxOAsmCJeg9kVztxPqiZZMOtOtNMwHWUcroxh9ZavQCQWiJpCAapVmEVr7V3g7n05RRZ+Xl2HMYxG1pJzJOZIEqz3Pq
# DATA akDiNjYir26s3q4W45bOcmmKkXBm6bXN1Y3vrLlV+BoJFADgBvHH2LwmI0Op5YtP8zHGwUEXgCv+8NGYlNfg/TluzSWSzXYmculK
# DATA buHsJHSSOQ3rdGbqFzDhxwJBwVmlWhh4oJx5AtDcBZkcJwEviRRptQjEw1w0fUtmRLb1jHvbsp6opiJY6W+GbLELQLgC5lJJpQhX
# DATA xHRyJ+KMjV3rETSPf+zY40HqSrTOZTNy5c67a+/fv3d/k4dka2Xj/dWt6uU4Ak3bPVHgggbCJ3tXxLVFggNnUaUQvXYmRM95Angr
# DATA kjyiu9/E+cicoyAMooCUB8QNu06dQRZr2kcqAowmGGxY+k0HK6KI4ODujDgKY8IUIsQxWpQUxYYaI2e2Ro8jYtt2IjnVQMqeWSvx
# DATA v4kyIrAEvgxthFlWiV3RFCab/EwBYdhDFpQN9Ix9BdQ+2zs1qXDUdpEv8+TAw/auw/DB/ZvWFg4u1kgSYaXkz7FABweGOSis4ROg
# DATA 95evdAk4JZZoIUCFXWRHAT8P9/cHpJ5ZW/e5H2PAJYJ1AlgV1rNVuUsnBIhzOI97J8ZdETlCBwhXmN0kIhkyWt9e+5Is76moeEYD
# DATA UVzANPWBCqTB7UJ2ETkjI6HDvCQPz45LmYoOPpmtofm0cA+TDC6cz6PoBJzDY7T4fK5JqBOR3qWBZ0XX/KmAVE4HMF3rMXk5AvRr
# DATA la3/v71vfW7juvKcz/wrEDneRksASOrlBA7WoUjaZkKJHD7seEgEBREgiZgkuGhQEiNxK3Ymu0kllamZ2k9bNZOa3a39rDhxItux
# DATA 8y9Q/9Ge13327UYDpLxJhkgsAv24z3PPPfc8fgf4pJ4QXGDs5KP4qpo+3K8gAhlZ7yDZ7x0jYu0Rwx2pg1ZH8CdTlqXQbmGPanDP
# DATA MA+Edo6CWF9p40EgwzvGUbQxnhesCEQtFikUNBOYRTEB0uhUBo6ntv2IsafmW3908vdwSvqshPYN9tOyrvQHnq1St+UbY9qX/KI8
# DATA OdsggmeDjGZ4FsZxHq8LCqLCMBV1x5hdeALvOqa8AOT+KGB8uejC7KQzm9lZJZiC+bIdHcqXyvyHs6Nyq+xcyW5MUhF/YoTsIT6N
# DATA eaPY29f2TbyAuGd6ocQ85Qhnue7ae5SSRNJzmRdm75/jfPQXAZrkWnKWbUEryIVMbVLpBFH+DDIjFnA+StlOnb5lSHmYpzfX9KEn
# DATA dUhPpSlV0ixeTy2hdJg5+9Varq/WoSujDfxKqGIjhinniAqZZAO+vKO2fOUlajmbpYwbBorBIVYXJUbKCWLPWBJu6iVSrVlOntnI
# DATA CpRa1zwol9FDRGU+dnsve06wRaN3npH+JIW8SEwvK7pB4GDbfgQxnu2HDLISZemjL+U4ma2m5nZR8kRuYCTB2XDpYb9/YPun6yNJ
# DATA TnkcvVznfkK0x527Tc9/nUo1zTS38oo1/j+ZZH8WAEnVp+h251QgYTTI8k2FaYJgDZJzl7YIwNjtDyHL9Q5l5ZbnGbJrHwEtUw99
# DATA RxcRAtEKL5exl4rr5++eDj3P/rUuGXjN/fSCiY20MTBPIyG5yBWp93NWJpbmoZUEofEzuuSUk26Hu+5zmuEid+SxY4MFqqAwctWr
# DATA cwsfaB8h2VUdBbYOJzc6axNhboQ7wjmw4bW71iXFzQ76cJwurq9eWV1ka4irti6mZzdoD06LVWszWsQBy3mSCaI+uMKJJ5E03Qop
# DATA CJ/rU8gQVCkVAJs9iTdgg9SIEzv9g/4gUKxtJ7ZILq+tuhUCVqHRLQJtVBOmdD5xWtRKj+Y3GjLjtqCluJKiKh10Ye/SlqpvCCcW
# DATA 1vShBk/NrgY3JaPtEENREF2xN4TnRB2IUFRoQuweo8aHMpcqZd8o+eAvFgPWhX41GKYhVFfbqBI4cqmHR9pZxMyB2oL1pQfvKPhW
# DATA 0txrfZ9NiqLuWqE4RrRcddoHaCQS8RNNg4QoSfMkYS1JraS0usP99tDSK+DUS4kUM4pUwCqJPVSFkZ4BNHJVRRAmo6OytbRVMhwi
# DATA iZrgWnY6pwTVnKkrwLPSvHqMRRVoVYshzhoIggn3IiWv8gw4XeJQNn0od4MLLRGAt5uuznCfED9/mrJsS42uqwy5N6lWBsIJnXtG
# DATA FcDLxhOb7CM1rCdeaA3/EApHw9LT7SNezZSdV8YkdZ6s34LA+e2jMzvr+CGo4IecXIk7uyXdanJTHgH5HzpjRwsSFfeSoMj2la1Q
# DATA tj5x5eUCELlFdkTUsUaZCYjkeQGhoTcYFFAGzC2VyF3Kne4Od6bpuWlDIKyiQ3LgLsZ2ihhNNeY7uq5wt9wpNPDHFEwMvKuh0gBj
# DATA 5WpeDLvVJaopvxQiM5QgK10J5/KAQb5BO0bbpJRTjEHVx37LTGZdLCFpcbrzs9jLkiVvOocZyo3UPlTeUDbjCmTvzuBg786ttxYW
# DATA VyH5GNhAFD9T2pwCkNFZGeo5N70VNVgNox2Hs9SPgVWsz6pjwBD7cMNNE6VK02Wmqm5pfxdlG8UcYSeAoMDoWLydIzYkcG9IT9aD
# DATA A9yb4rGkdkmwuDn+6q+5GTxKIkGUDjFTGStXEjwGACNvH5WsQaR92CiNNZ/AVjfpBLirnaa2rDxE9jzgqGMxzcxilECDpUASlmh8
# DATA hGUD65P/WvHnR8MxZ77pAjK7kGu872aG5BZTA04Q28sO/+2DFjfAj8i1mhWzBUf/1h6KXh4lXaIOtM8I8TXhvXnFmfPqU6SKuh2b
# DATA K+vMBOXiE2dxaP2ciT8YooZ2HFjr//8Qt5kkUhjy1rBjyiXoQZ2ULfSiMKiXh4ubsTpySFnh5lLS0Ehn8O62xFHLR+7T86BjNdjz
# DATA q9MedlNEGGxOyJ/M5rsG8FBKTRnjUpMe1GKnh1/Ox9dTW+GY5XD6Kjo+UMh4ukDZuQtQvJ1uLUD9cSHDIwTerMDZnbQKoAd/e2nt
# DATA /qIHvuEu7rrnOs7r3d2j3Tc8JehuWA4KeYdTtsoUUkbTWcpaflW2TUlzmQtB4bdIv0zitzKEq6uSO3Ovm9FGNq4XrMpqnGENcTYA
# DATA qPW8YjlxbmIVb/hS/swZSyMYK6uzxjpCC4JGeucpUI2BJ4S+EGfG1UqJAVJKtx2z16IsQYRtU7h1Gw1CaSG3GRx11HvkEXN6Izdb
# DATA lXidZmGlWntkxeJKNnAFg6VoBE3Scqt9QOmLRb0fwFXFoB1moGFuPgpvNbiWbRYyzlCMWN++fDFGLc44euX4AMEZokmgCuupkyM+
# DATA aKdiN/gw46IXSCBRyuAVjKTK7aX0VPJNkNXBs1Fn+1yFIzFGKrbGh8bNDcmwYXPzIXNxJH2YXDuUwFC9toigLrFT0OlUbf0Wp6yn
# DATA 0n5pxlhXb7vQSFlgHEYiLiiNu15TvlyuSfSCCGC2z39aVI/dekTRZOPJK693VYwVBxBC2NGQV84zttLCyOu2ayhni7KjjrPmsiKc
# DATA 2iiUVyFpvTiOKoIQsEA68IBfKI00/CZ9DuEJ7ijjQALTYLJpa3Vyjn9yKqY25ZFTyC8jHndifddslW1LbK5OcEexVaHiv0u2KzM0
# DATA G6O/Iz8UhB3HIH+0phNni5E7zjjgNY4Iw/irBAKhwFf27p07t+6O442++OA9SxYyTqnoydFDRTSYGaIfBsLAG2UrNKDavLFdy/8d
# DATA f5MzmuTp6zCWpHY/hZikHTYbjsOmPU2eg6a7eXHGNKZrlQ9sfnMdNFub99bn15ZWKURobXETXPy4b6gO4aKBcWwfaYvexcJh2O7p
# DATA hcDY8ewSl+TI7O7jsZGK1aV0eue/WjNNAdUiT2M4F13QrpJnYxeICQOkaR9gcgfaWZ1kqbBM9H7AeKxiuPhAYkLtxNvX9/nj4NeL
# DATA RVEXO2VmBMhljE0akUMas6UaAnpCbkDTg6B0V4ITBlUQSWNET+CM/GBxXhby328urfmn5aw2pJwPcGo6RcA6XH3/2FkL+bVgzsJc
# DATA gc9IftefwlGrrttMB69AIi33xJiBHhLM4XJ2lpNTLXNSMZlzgYWTch5TgwUCB6DqtoTXtoSxJunIZGYXlQskG/StOdkDnzIP+Mzm
# DATA LP1yekvYEgJqWrl4tIeA70ymxmOTB+I9Lo2IPoANn05aHXhPFssCuLXDwl9YbN1bXpn//uICjBbsdCisU6noP4+mY/ox5dN5KLen
# DATA uZ+V3TODYtJ0YdLqqc3dfy/waG4KP94GzcOyEcTZGeLG8gQkacxezTxAccXvim6mlWJONthJcgZmlR7KHMknW+kU2U+LJZoqYs/7
# DATA C7Lh5a/uAov4VVi1JrdSjW0Py7NqvaKshK/hXswZT5MuzCJ8OTh9kw59VjiRioYBAzeuerrbPzjA+krsUFCb+qu3+YQsWpdnS7x8
# DATA 6+CE1snLsSU62/+l277SWy+kc34a+aYwhZQ9ancilpkWasyRC50zRlnUimernNz2NoFdIddS9srzeAWdIkclnrSdIsezX41vF7uI
# DATA uaaw0SKdVS9H/Z4OqUgbEBx7mXsvzwAnhWvDGpVT/PUsY+FYA55hYrTg5C9gPJvMjKQyBUotXsbl3Lx7l2EfmjQn35VtKce29HUn
# DATA LMxkdHa+Qqark4GrYfQEfRP7l4HiyU9l4vdI+IXyDvG1lGW/utjEH1pu5yHbQfpEQmAQWkfKLrENdkoBD8xGpIBNotHIJQXhSgSX
# DATA IoRJMXVZZ8ZCQy8hkY4hw4WRKRB1jIzYHYcaOPLu9wejnTgXQAc2jwgW5EOyeH914wMTR9lT8ABj2DIcq4yW6hSkhNUZEPkJIC62
# DATA QFmpngu0mWwl6LSrY2Q06Wgf3GKhMGsrP7AKZZK0wttVrHI4cNhtS8N4taue+uVldXTlPkS2+qpKslsXR3BlTXrvYMjnpAOMnQbc
# DATA tMOa4Emrg6fMIlk11IyqOF+yqFlTJMCj6VMY+5lTcw6Sy25F7swp9AWYue8BdbQWfwAm2PUotRRZdSOsJlv1wuzP0bv0dp3up6nc
# DATA 9vidMzE1g67wRIAcgZzuj7pyspWyyO0WbKc74PsrCegtddpr4MNLwAldU2MPs8aAdy/HYXTRmMKJYx4OcNkbJ1+pL0sloxs2pou1
# DATA VXQhHU2KLeSDJHhXkO3Z0BGBYiZF1vKRKmifUIM2rY7wJ44zmHk+v+sVhuNq9T+0RsK8vLMPL5bpvTgHA9xJ5QaPyNZh9PcBRX1j
# DATA fzg8rk8boHcIGOFQt9DDOM1qGQDyuYYJDumQ0hbqit1uB5DmqRu/a0Un1tGzCmg+qaJf5nGXgzNBTCX1CejbHHcQXVXsKd6jY8IF
# DATA gud3I4Cbq83A/2brT/HqGYXI+Jp6Zjr4xlMPLILFLciKfJDlXuKX1N/b48BmcGQZ9CgdMRspq0oH1D9W+sOnoHB8UkXTOz40O3PI
# DATA OsgnVelvdCs68yvgmFMwVu98SCUA9iUOHJjQ7i+QdAlURzyV/t3tIpLCNZl3Mxg4CtNkbAVZeZrLvBbXgPsAXEfjP6twc0qJOqj1
# DATA P3xrpj4L4SM7BMxQjr0n4JYgJ0CBINFg0+8Qk5fAZnMBeBtyKbgAoA4lDlRtQQBjr4+edNHNmSQ6O8vaXHHEt9RkwTFuJLAHHu34
# DATA q2uhfqqC3FNORDwt6Xnm6HjTNNkO/LbJZRUsIRAMOnW2ozZh+7PzxlP9BrTiTL+FTcLsOThZxt9QuiAFmKb5skWWstZZSCauSonZ
# DATA k8WdxakOWgZ2FXnmMAG+WL9Zm52tfRtEFIge7UYFmII2eOLovLOysHhv8x18+BCGr4fnNoAsa8xENIqKH0Tfmql/ixje7du36vCf
# DATA 9XX6pHNMVKwi4kL8xgwT+YTVQ5Fp9UFfy5RVDIOtT+O/5hqPTH1a9MCO9zqPmWoCj5QpSZGFXQ5dOxvFk1mYqiphCg4Lvnr/1bjf
# DATA edzL9S+uE5hKOU0pngnbjwJIz0uge7EDWcFfzi4A05PpEWhr1HKVoZl6/wIa1M5ojYI6nLm6zaAiqrBN7MyPbGJkURdSTtCeKXl5
# DATA XXb6QUKgQiqpb21usHeCq3WV7pQV9B0qDFotmD3IeGu9WQP6brXlFYjyVRHuSLOMutzYirQ+vWpgoBmkhdz7I4byGcqhRzQZxv4C
# DATA WhLNl6uQqFfuyGmgisDktIOhWKX3bu1PSUcVoBeBj6CTZFWCVol5gd9kFfmO+cUlsWzkYx6orTCE2dDMGZlqFckXnsYo3MYqqcCU
# DATA A4wlXdpO9q4DUUQSPSEHZibcdYbIHQ/TY9XX3qGbhpSLekJlilWFO8cGFBvsIdxBFEON6zHcScikT8/SH3w6MYhT+KvmgikEKcVH
# DATA mSCvtc7J4XFSDgKMU7ms4aCvFp45/bb5ZPcIQi2hYclOrycQ0yLLH+S1sBs5il8yutPDrGSDGSBXMHOdHXMpePoSvJzUudQ2YgF4
# DATA jNuCiqvtQl9M0lz57Yn1XOhXPQueGXoFFD9qiOW8QN+1hY5fynSaDHRqxFzQss6hDgUApls7yYT7PCOnPh+82R8lS9/G4y3KkQla
# DATA ZbGtnAZZeMF+W/Di5BUbDmkDmIQ90AuOgvyyCDO3HYq7+71XuuvxarUWDSlh/aZYvsxalWUNJGo8IjqvBuhfhHR8JDKVM86BpRbP
# DATA 767aFK3MyaLwT00sOW12ii7E/GrNBlz3RF80XeRXPT4jGtUUZ8dPgehrZ+iMZsXZ64TdKzm1Pca0OX6Uwc02Pptg7ZjtOQ2clLJL
# DATA pHuhh1OZKMAJPr9CSwTIOlta5K785i9jtoz45XfVoBplzZMq2baUK4StfJIzmFsg6kLDWmQ2arWoSa0WrsNWS1qEc5z09sBiRNOM
# DATA X9sHtfWldyBpwv1Kyfx+d3PVTjTP1/lPmQuolCQVy/UWnMROja4l7f/CsvfUxM6fLC6sn4K31eEi1mJcOVHDAjBB4Pmy23uS4//p
# DATA QvU6aXo1qGGhxJiB5sFROKGM6D7ac7ZUAy06/5fS+Z9f/uT80/M/nH8J/35WevnRy4/hwnP4+eLlfzv/tITXX34Mj51/df7788/P
# DATA v3j565f/HR7F+/9UOv8c7zynl784f1Ernf9veOY5FPfi5cf49vPz32P5Lz9ynivh/7HiF+efnD+HJ798+Uus/B/hkc/OvyiBg3QV
# DATA rn4FZWFNz9/Edv305S+wILj+CXz/Nfx6Di3wGvycGgzln//x/E/0MhVQ80/ZrMOdmwfQlfXW23NLyzIgv4GyvoJGfQp/P8fSCvVb
# DATA Kv0zvfwZPM+VluziXv6KRuTdjY3V9aoZl0oJHv+KevFTKPJL+f4ruM6vfQQV/jo8es9x9Er2QHnD8fKXqgN/hp8fwVM4Rf8KA8eP
# DATA YWM/1813xuzlL1NjRi7rrbdhrFr3MbbnHhqMlt6b21ikofs/GZNHHYR2/wF/qmn/EkcALiLlPcf+spWFOoeNoEtWJ2fuzsxA0/+X
# DATA KlaNOP1+Dg2HHqcarAySpuHUUI9Evzr/7ctfwtwyDY5DliVqHg0aDeafpFW/pf5+Cl9n75a+37uX2TATHxBoV9bS+S18+SO286fw
# DATA 3IsK3aXqv0DCfKF+P5dhJAKsl1C/nYCCmz2MAK3s8PiAvAFTjSMKlaY5zOJ/cA3QKiDV3yHxuC2jyj6F0fwpVfwRPExlwbzJq1/I
# DATA dH3x8ldI6X4BRKN/pp786vyPUMxnNBLtk2HfbuVZNlNWbJBcqAyHBvnh/N+gZJym58AlXqQYR2ClyGT+kSgQV+LPc5Y1fP3n0vkf
# DATA YE5+QrT9Bc3E5/DUl0A+L85/R3e47l8jO4OyPqfpVVQGXO2XUCQ0Ae/CPSDKj2u4afzd1ecv7zM8ABno9NXWAZbHmbu3b9Nf+Hh/
# DATA b968PXtXXZPrb8zevPt3pZmvYwBOUPUGVf4HnX8ItJ6HGCoOxe6WxEkJpXDJK2uM36xb7D4GOEmxxClHLw6ToKDt3iGdZ5U2WP3m
# DATA gliXp67h+Ul97ydTFEeE1pyD3sOSXMbDhXpkoAszIqW+cqq/Ags9xvPFFBco0rEqkM/SFcew1eKL4BxJJxpRcsNR4ChJDsrX8WBQ
# DATA IZBTCcvdBexYPLcJk25EIIl8ijwSeN1PiB8qXri6CAcB5LzAc1+8/EfhtsiqhVeKPIbCAm0cX+GDsDOyyObIcC+I2UIVH2NR8NTn
# DATA tLU/j3xkekvghs6DZ470BP0QsS+YyBFTozWwS3BYax8PsTdgLMCLbHHUqNZ3LLcXwhFnuwBEY+dlkfNGKICkXWOMK+XMaCgQ/DDB
# DATA oWIfkgwJnIe5VeHkQfbUJeAhqPwB2ftKvSn2FngbfdN6jzhCiA6rVpGxqGugYAsxn85zzqtujD06se0QXiLszMccNUm/IQB8e7A9
# DATA E41U0fKBhQQfJBLZopV8CSJFiYQ5FB5RnBbxEWQPOi+8ePkzJAYUMD+hV4BK0nmmjy0kCexVGgJgdubm7dJ1+jOywf+epj0RDYSC
# DATA deNRBFGNh75VldhJktwLW7QEmePnKFyW7vfu6VR/a6AxIE8oiPbx2RFOPZg80D0GncPRhRZUhoxZq1CM0faBNFTTBNBiQoc5pm/o
# DATA xQlXWTXx8BQV/rGeaOcqB7MIH4ie3Jn5Nhnjjvro54DfyDcDHGfwx7fu3iYHG2IUulrVqxUoZX19WUWbJOAFhBmrCNO0lxAmAfoK
# DATA DQU3/01YJqgmgok8+nF30FdZDTi4RJ7nFasTVj0EO0w3YXwDe9lEyhFyZE9w7cAvs/jcvhQMNrZReVKcMkhGKDH+HtkiUpEnm/8O
# DATA 1wLSFp/onue7bl5G+ZoP4DjQKg/sFWWHC5kxI1uIc08F7br2nsucq4vP0xhz5Z6B8RyEEj6fM/Go+wnuUtaIAjeAK8/pCPQ8dTYp
# DATA wCm/llZIQimWJZIDJgEUH9Ag6MgP8pu3yB8rA9drJZwnBcMATph9iJRbW5+jBbs4v7A+9yZsUJIi5xBdBOkuuP+dHPQIM8diV8cn
# DATA DyH0FBGNU0QAt4CNOfQQ4jfCzAIlHavX4Zaip+M2pjph82+S1FWZil8ah2Orcd9oeJXkrsrfpHQRZt/A7QCm4SuQfT4mYedjpRsj
# DATA hV1I6Hn5U+WHieba4ECZ1UKW9Q57CXhjBVFGKMiUU6mMoKwaPYaTDOrrFuAo9wFeuUwVquRgDU4ONtvE1JOKMGpH/cdlRRu1k+EO
# DATA uNrBL2jF4XF5BO8iee/zEundPuNRkCN+SPDDs/ov8LT+Jas3n4PuB1USoK9wsyAF9kAdRHJ8OlrgsixfWbKX2VYnE+NkOrtoylIY
# DATA Il5Qx3SEZSQaD8l6uDCC0/n/5KEjkel31KjEk72Io2jZyxKytKoHBvgjoOEvSCvyWZRqesAnOOQFbL2Q8gPGMUO6LkeYIwuiwnrg
# DATA s949ZPtR7xEm7MSfIqAcdEw+Ktv9g0qxrCech1LVOo23HdiTsfIUn/9fUnZ9Spvrp46ghwKgK8/aIqE/pvD6n+hwo0eV5ERLnoUO
# DATA KoT0Y0c+41ano4YDZhMXHxAFSBigH8Oap0FizuD1uT3sH/Z2pC5/4HQ5ji1EzB/Fq4Wu+WGnebNkIRZSWUlG1NyxCmSTLFYu6WWH
# DATA kqa6fez1049Ccx8mnyT1vEqGpBKfMqogJkWSAzqsE9R3HuMab1D0HbvOEwwxWKAaUQ2UU9UoMJsEl9xParsd5Pxlu5Lo8cOIDEvA
# DATA 0rvtQz9rFl4Tw2WqY9YTuwcnyb4XBoj1JadHO2X1DPThqF+2orn7ifbJ50mnIHdelxipeGB1gbgbSYyZcyU8WsPmgbdSd7jfB1sl
# DATA 4yB4CHx2inJ+wIkuU5nIrRMhXkkfCu/e+tbtwG3kZ6X/VJrpz7zxRh6PXXiwbre5DrwAtvI/aGOHdfRDbrr0YEkzjhLZCJSthNgC
# DATA mEsiD3PMViXVGGlFXA0NpJjCULNfZdaBOz149ERbnaOkCV7MN6iblneGmq/uAWWkxiQY2m0V3tE+et0B4A9w6D3ABcCd1s5B/6Sz
# DATA e9BGk/5xj63eEQEG8LyxF4J+SBL+8Lt7O31+Td7SU5fxqkoBwe3khBN+I7qHkuQo0DgUA61EFHZvrGK1PGTVhJKfftpKtv2I3FFg
# DATA RJHFyY+B/ND5O7iQGiWcGJVfAnQkQBzacMtUBNsFKD/YuEKGXtp/fisGkC/lQAc0WNXqs+dsycRHIg8Zzob7U30VeJ7CIsW/EkmD
# DATA KQsqQ4vVR8YA91Pa8KzF4NQv7G6SECKH7XJpGKJb+xEE8JR3o6cfnqH9/BF66bMrSsUZfpXdo0awipR7V3gNOptbUhtRUKWk2E4B
# DATA QTCkhHOpGK1grvMj1WIFgFqJQQeRBQ1Zu7EN6JDfNVdqNnhk8+nNCiYOpdJGiy9ZKlteNIanQ8BMh/ybIwmQ4NZGN+jvjYhiIYjq
# DATA VUfsNLE02weJQQd191xTeOpx9XX6UXswDRpxkwp4Gi5PO3Jh1kOWrKjyBGkuylXfUDN1gwJAohvw2o0oHQfihpFZeYd8bYfVNyg5
# DATA YXV0ce2J5yNWutEglnIDuRhTNxUbF21udWTiJMuJyT5r2EEyyi2e1wie5gYq1Q8sBCrdpOgLkLDJo9LeOexWt5h4m1sa8RShgqTA
# DATA 0bzGI1rgOuTy8Cc8J35MzO5PDrOTNrFYwI1Nx5cbjTY9kavRHmMxaR5I1uff0xH1RWlu/v6iVvcmZPSGzQwc0uCACJPIOpMn3Z11
# DATA SmrzX0766N9YQp1Jh3wdQS1KuplkvwvxtHKf9ScgCLaPeRejjpgYye1tpKFt+ERW5OQ1vnjNvvY6Xnv9dWmhRR+cnEoaLH+jeFrR
# DATA wo1IBRG6CVKjrc2j3hBkjQUrEmKt6xrSNpbX7TPy9tHcLsgyDYn4qvZRROyKh11JwqWltu2j99u4WwSfJd7kNEZCcqA9GxhIAEJS
# DATA st+H5zbvt5MPG2B6fWP7SI9+4xowOh7TG9G1bVQSyUYF9twJBogWT6HhUQNjDQqsKxi09gH2aWsDS4K3Vo7m2yCHd9qDxvUq/K80
# DATA c6sye6c+M1NHPuV0fQ0IC/bNH3c7CxBKfLre3WncuotPraJSPsHDQGMIeyyVv8SWzSaPbrdz77RBjU/0wHpjEQiNmSgqplBAjMKS
# DATA 4EiWY1Lp2XKGBjqg+AvEN2H13nBfx2oOlCRr+apuWaEctlYafore0PFl5V2dAlk405sTJpIIVKCOGsOv1Gk718VxOgrkhrbGpW8q
# DATA mVaCJxsqs3L6SYfzg9drEngLlVbH4dASzx1VD7jlxuxru9o1ZV1u1xx9V7tGGq+2G8mNbbJ9YFPuysenjtO0UtWNrsZ2VR+vTouE
# DATA rKqtE2i7poRBKFlOoe2aLUKHC/bCU1nQtHsioqZd/sTdYPKuO4l5cdz0pg1feScMOQoLmKQFbc0uzjWGVUyfFTNIRtadK4m+Bp6x
# DATA 3WOyVCr8opLaiunEjTm9j3YOThDtvISeGWBKiBKIngQ0AjmQJLV0lvStaHiggkhlWdatwXRWMwd7SqdsY3jNCAWxLHnnWVyX9jNu
# DATA ukzeCGSYHBDKsLKJBV0rCfPwIAnkcxf5Bf2UGLDN6gnJLs5dbHMI4ykos7B54auXP+Pj48t/ZscMOmCScR4PmLAzeymA2A0dqtxy
# DATA GtOM37RvYUuaBdzIR3h3h92rcetOeVo7ipGJvK/R+v4jBiyhBK6iImORDF5+1MPjisUPTMpBhUDShZQPezXPZR+8Fi3HFhhRcMO8
# DATA Yfk1EiSfyT3a5babnotuN7JdYsRhkVxsQE9QMQ4V8H8xt2PELnakYaVSy3a6nP2P6KJ4svu4tXfShrwjr84LMN//b/bmnbs3Xf+/
# DATA 2ZlbszNX/n9fk//fRhdt2+1B7wABHxI0tGDeUMEh2nz7fZBiKZuubEcV1r9Dzg9KOouWiAEnmD7NcwHc3TkaHozh75fsQxYI/QLH
# DATA y4znASi/EbtIKbjIYYcjvEb4zbHbX9g7DjZ/z1Hu9p18rwuIZ2xAKD5YCCSyEfbX5fnW3DK5zM9bCt+RfnZr7NFo7WPoI/Z7tmqC
# DATA Ee1XdgTEC2Vzo3AM+Pef8CK8AtP6ZinAT3dB6HqMOFWgWAUfGYongCiVaKQPH4xZy9oOVT4QBUG43yMzpTXIq2S7cdC1XKRfsV7j
# DATA m7XHbWDQarDv3J4pAqjJbw5RWX2ELYqzEwoEKpmdScHsW43f4Kcgp6+LVmcK+7AHEWpxVi155jTXkManTKNgUnacTO10mj7y9dNo
# DATA iiXr68ekQ0dy+EIHCAGZGAv3BSx5sM0ELXloVGPzt10+9biYte9vy9g36ELE/7Cl2GkZhq0iKjLwcKzgIgOJBqzGoBsSlUtK9VvF
# DATA sVYloAQEAZPDRqaCJvUi4cMaVZahPK73Umjvc8cPoyAFSv2F3CsO24MPSbPOLzHqC4NlRKJ53CC0PBjuKjl4/aj/EBY4dBqx+Y77
# DATA j+GlA8jHjcN30PuwqxSVcBaDNJmQrgy3PTpY+ppHGMWLqx2FE+DUVbJUZDRRtAi93RuaAaOmdIjYHq0qtBViJcxTAajAlJV1uL9I
# DATA fhQNld6DRzDmtFagEMvSG7ol2ppDBJWTUYFCrpUkZy7shW1Icm5pGVdBp9+YPkkG0w97R9ODw1J1t5RqhlNNloqOEKGqJ3gAstR0
# DATA lraSPOKtBRVxCnUgezzqK5VY6ilucsRrqUZ5zp154lZi2ggSmlStyp9HtjIO8q0LcY5gBSSUdztqg6yUOGgZmiZhCF0YPjiHy6/H
# DATA +72d/QbLTDX6UVFSmZ04DF5nZEHKPsXSkGylVBrcVN8QhNHd0xknePcxPEQ1QNLB3ceumQEupHZwKdDd6sWhucFjTXxOIeU00/54
# DATA dKNGrnwJbgeciOQkwbziPOSOhSKnXmlnTomB8kK87d9DIpU4Pn0l0ci/Fx8p4GlvKunZCsf7M8cCn38pY6hsIXp45UIVxsh5BIjS
# DATA fwguuTOhChMNiX5qRLckwtHj2spR+hPqFouW+iI6bvqBxTwW2vEj3REw5bQHhy3kv+hBIaRKROfugXFoExTIaliMJdK0Bba+IHap
# DATA sP454DGqfJVKDmUL1LmhCkMJwTWAcEU5DjiYQkkdIOoq+fGiqgIw0sUB32IZHR/ydgfylwjAUrVKuzG1jXl7FQw2Vaa5BuFCGkYH
# DATA 92iHwbQioFocnjbmdiAbD2RWQ9vFLGrLeOGYbOSKUzXjYOoMtdKsF3AirDdGrZ+UbGNpNKmxcO47hPF6DPiSAjYvwWOg37U0l+HG
# DATA uK23Tao5XKLgKs4iebNsyS1cvJB/Aov3BYa/fuLS9vmnb5bYP4l8mj9TFthMEYb4gdxQF7/CItBMik7R5AHpgNHqlVGO3fGytyTB
# DATA DqM1gAh12qbzyjHaCiKRBd8VWorwDAEH7IZuEcDSAsz1wuJaIfAvKYa7lNTk59ZsvamxqNS1+mwT1a6Isg/6cdIj2vdtlqlKFZbJ
# DATA wWJSDCCluGbzUaKvcXp7Dv5JH5HT268DlvHPtZY/TrnxRdMw7Z6Ajj4EYJcATFj/XIaO8ARhciQnSPi10ppfW5zbKD3jH2sL76+p
# DATA 7w9W3l5ZXl5535FUGL0fxMbByTFC4Sh8kt0Bnl48x1bCyvfAT5YebNjYJ/lYKGk8FJUGwLzRWnrnga+0BZ33wz6IR0uqpeU4H5Jl
# DATA rFaFEVqsURHD9+hjKU6TNWaoAIPTJlws4z8VuYLAKgBVnqOZTsmCBpDs4haG1GDmgMVEWoghAQf+o3DWN7P531eEhvDyZxRxw7wy
# DATA rI2KXLOHvZwsw8d49owcsJuwycGuVRsdbNsFBfP+gtRqv8zUoQU6qCSK6C/NxsCJaqrgGQWuiK/IBJCr/5+duXP39i1f///GzFX8
# DATA /9fyee0b+uCNGciPT8FgfHRrCvT4y5K6HTMBMZUoJ7UarhNJ9c5p3CnDAcHBYV4DsBbs7ZNEqKXmwoaB/XaCBgH987C9w5YCBH4h
# DATA PQZuOXwT9b6IzLKGMcHJ8F1gjQeXAS8AIqT+jq5WQ6422/iAPMOxNlBl4KUAddUG3DpVpzS2grdx45jSDWDeY9ViHB4Imzh4RzDP
# DATA pzg7ORnUxV7fIld/kOSsHAlT88tLeGKiOT/ACWaVi5IwoilA2NoAQWxxDbG2NtZWlulxVwxBZSrg5EdT64tr7y3NL7pnMAGpI4rR
# DATA asSpzQdLG621lZUNI9uEnMWmVjfXMIUHJiLNKLP6aBZq3gA4sHUKkSIthmR36QDqNClyKFKKk0wKDC1nvYgkteepvIDOHOAtlyQC
# DATA WtvbVXd2gJyP4IV46v7cD1rLK++07n2wQVVaYfNabcsppAb9PRjrRLLjDNRMA0EhhiKh2YPe5pEJj4FVsYrhk8k+aCJPSHMH43DM
# DATA zyQVye6h5FIlRid0TG4/LgkZqkhwXGN8fmOKa6BSE8DtynJBlFF85HYTbDh5VMnDBZePRsyWGZ8WtYmVTlC0M+LCAfWpLOaqEUr/
# DATA YB7KUthY5UH2CAmElomGUmhMTFIfyaHFs8448njEBP1uSjTfJLpJZ/d5Zw1Q01yx2+sw50hR80oqBdUvL+cmhH2iRQQjQPGfcuD8
# DATA rYpxRthYDUTyQeTzB/3h20gOXjSZVcDTiEaJ/HM4swb9JXVqtzOHGN/QIjxREyUhkjqBpAuUS2JBycM6edTrky5OVbAlpTc1egG+
# DATA BMwCllSX0tAgDwJCTZQ2BIED2asJCBbNh8YXChfeY5AvE41UwHNaQwPykzLVhBG0zlXVqDjd+y2rF80t9SC6PkE+jTKYA3Aqqn5f
# DATA zMg041SRNeYs3JaGjKj7WgNK5RdpGdMcolMahihsP5mZqW4/md3dfvLGLnz59m5TUqbRszGcQW/ONKfcTsjEYLvLgas3SltPo7aZ
# DATA RyoJYfSZifCD8Jv+njXjrSqAePh1SBbCOc4yDwVNhTL3UU5DeSfk08ql+NyN/bvqHsNJ8wLXMZ6eS2lqw6leg+tl9AL1eJ61UN0T
# DATA hj5T2B5Wypsqzm5jeKUT2cJ1j4q99aS1FwBaJ9FWZsCO9wkmXbw/5ZFIBhh3eU7QrRvist40V01ZuTHbAPqG57J42WSha1Bd4meO
# DATA JR2BWn64SUuRzqL0/fcQq5WZOnBu8zad1tVlHrctGrd6M5im0QwBuaOUZbknJ4dlXegWFdjMLRuYQ3kkj4jTqUbJOUM3olGaqQdd
# DATA Pvy5kkxgB2RSRMuL9pkDTR8Y/07BDRkj6tqYm6F0baYkYAPXar7/QT7JWl6BqVS2IKpapGw2jxSBqo1kCccK8zYRWd8ozaob8zD0
# DATA yHfAHF7mcQ1l8CDSXR9SRg3nWUlcJ+RPB2yqwk/r1AWFMNUzOzMTeIcJgBt3nZ6Ztmvxm5RY26K1ZMxlTr+hmGU9zEK9QiGG4DjB
# DATA FCc0W/CSQ5Vlqx7QmYOExxWxPPQYiTDYEtq+4lQPMCL8EBuypqjLqlddsrf79JZyBux85wBIwZGHLCdLpSwGYmHGrxA+wKNTmL54
# DATA OsieizlTMVVRICOn4iqU8iKdE7JodOXSETneawQvKM6UUiAZ23jp10QGtNPN6PD73U5Yvfr+2sqD5Q+UTtVRti7+YH45V9maQijQ
# DATA ohjyyXSWzLrPWPXzGJSLjcdTghN95k+VmbwawxWpsEt92Ukwyn6/5g4HjwcAB9QzTgLdLFQEGBEIR4bMN7sd3w/K4lJGtbrbkbj+
# DATA NF22iLrLfACSsxXGeQxNEKgcjljagcBvlBE4r95wsEs7ePT6B9XXD6uvdzZef7f++v366+v/ELFrX23vkPd4EiOa5JXA5xBMmYW/
# DATA uCr2koh0RG10MtytfgujUbHn4FQhbh5KBpE2Kc+jdLcEjUkorWutT5doClHl3Orq4oMFnxQzHaz0cKNGlVta9x3gM8Y/Eghqtg0p
# DATA XHGtnMY8Wtqzg2/GRUuGEziGSSLiHh6Z8inMYmKcd06hW6VYmVoWmUNMg5PJCYUBfr0jJQsEbzl8VvhV/tDY4iyPkFKaWL0jdzdj
# DATA 8bkkzu6cw1Gjsvlg7j0Yhrl7y4tRJgtWbUlPzSjT19qCvQoU3ZvfDwjTvpij4UDBilDQkzvLEGXTFggk8htEzAx+LuA36Dmh1NZb
# DATA S+tri++UVSEKayMziqXAKJoTwMnRTpsPGnb5AvXhKLZcoxy3Pul2P1QCTer9qvu+10VUTzVUOXjaKLtPB2g004CT32MOBqYXNYaD
# DATA 6rddErYH/kVj8pCc3soPiWdv3eQDi35iq46PDUBq68gjKADzQ+j6LeUIeFg2q89pDTjpyUkGBxmzzYIeoYofZNSIaFBqXhdQ+tL3
# DATA Fz+gWxF7nptxfgh57I6OMgq6twhWz8JFIXoBtwm3fAL0MKWj8o1usqcFyAXfMXfVNY9eZaCiLUBdn5vfWFwoWW1o0h4MT2xJuYjt
# DATA FIv6Ao4/wKMSg2nlrHm5qwCh0udYx6DFp9ctzmOijt/jKgD08cnOvQwqOFUjZ+6saM4oeVnVz0CqPRFzOAuhxVPVJXXoR60yVkW5
# DATA E9XN2t5B/2E5uq6UGlv1u7dRX0QP6aeCNQMASfrtWzcNdBhXieKnVJ6jTSAQF1eVQO+kWJ1lZqV3+MhjifG0rQf4nTXe6EbCZg0q
# DATA Yst6vRnHl35QxrEwe5Aljfe6eUMS3JBCCZMn2p4uskVl7TqZ+1XONiT4HIC6cNKdCgS6WCmss/l/QfZpn44YLZVos4bMGc9FwO1+
# DATA uJ1cL79V7z5B49h2ciN+qyyQMK2mhR7TvB7Dgw18uHY9/qabtRqNNbX7cT2s8zGclbnPM6QTwFroPCO+8kykvGcmMPIZYiy9BSGg
# DATA z3DLRCUZxiw/SyD58rNOQtAB2BnAjqSalzJGWS0xfvhm0/J4oxTd29e2oygOvgoNR4UIlQDa9Ubpdj0zQMnjqfyOv6ZSgmRqwXAx
# DATA hCLSR21G+Sm3n9Cf6BveEu4e4AvMBmgD8pp+RpiRDbhaUUgvfKK31iLvN/hH+9RzXRVrE2qqGBTZxpUKv/xW7zAuAzTRPizxH5Mq
# DATA EQhlq95oMnE9BALoDp7BRPZ2YqSx7XXEpBlE27NW2fam6tcQSR1Q2NY14FlvbT90iBOury+C+mDj2erc+vr7K2sLzyjdyzPZNltv
# DATA wb75DB5YWHywsTS3/AySuPC1uc2Nd1fWlv5hDtMixX6hUpnuTLz1QwB0OWreiKLxOjBaqNjaTrbXm9ffglpHiTLPvhlHlUzhIK8Z
# DATA 2w+7p9+zOmlDQGX9fhi5NJBXfhlheeD1pvyFMm4AztR1SDmDQ5dMf7fevFHnbwBGlRrD7+a3/snsw+2trZnqW83rW6XqNPz73ep/
# DATA Vdai1HsK0guQnsDrFwOsCZhH/4L1RE+igtS+iPERwwjlNmBS5m1aTLdultjH0bkBCiRIGZ8nsmqBbkGOiyXJ2Zlw1HcblNqE5F6D
# DATA yJquVtg6qjvWVKLnCGO1k1tFDWH4RB50tdTq5AdHYfWVM/cOWTeMbyDkiGosXlLfz+Rwe4CIvcOWdkRpiZ9K2Vjg19gIDnr5IXof
# DATA l5bpFcKgr2A7IXAD2Bo2GL0n2EkAfraHDDwPcG57lukd8jr35Khsoj1Z5AEf1wdz85hyam0RnByWNlbWPuC8wMMhqP+nNepNVTfX
# DATA t59lYqMBnU97v5E2dXOKGcXXFpcX59YXdbSnMuuJ00rZKJ4ilYgJdrraHkglJw/RpXaaapx+aio+m1aeQdM8F29pt44WuW40nvpe
# DATA +meWEzzjlCWNpxH4vsM+hGoRdODAgBTER3101JHqb5BEW8HM7VBudV4MhHUUyCEbMFyLAjG60SZQYXVuT/JimymwzxGQHJvetBw/
# DATA xXunrJ08rJQZKISB7h2ybSfd1AlUrrNMBKHv4kmCR0w917j9weNoFTdPTDSBNPIumgkWbBOVtQ3r3LqIejkJxcBSoD5SMYLq0d4j
# DATA pZah5LJXKzwhW7/4inhk/mi7Azxd/YN8sr3nRWsO3Do7g/Yu2logwA/Lo9SaqYdAZ61TUztPTtJxyeuAfUEvdCfsS64JQ1JPsnhT
# DATA z5gJWyAKj4ozKLDl0t/4LRgeu+QRnXhvcW0dpAatfBvQuXt4Aqwb9D7HiKgq5SnQc8zkZVCSADYOX0I6nb39xu1v3bp7+w22ZOBV
# DATA 2ImoyEnaImPHTbpRAg1UDOugfBvUTgek5cNyTdis405Tz7XYhI9dQZ9u0oQPMgCFReMnAcK0nBE7946ziglXWqHqFhoGMGFuaKoS
# DATA +d9avQ4if5hoii9euy4ZcCpDhlU8KcaiVFRKEz/f3FxakFdJvKCvBVfW328urm9ktwvgaE+ObTeUloqYBwfJRP2SJLcaCrg+wvtN
# DATA HCACTmBTFu42/HZNZNDnPN1TcYX45oP1ubchFeXcxruR06Jidk31cMqqmfbqM2OmKckMlgXNytdIe+yjYZnnswGxLCLRRVVITeVb
# DATA Mq2K9Petmaan9ONgUTLL2enB9Rsx83WwdrX4KEVidQjjCz2dwe2KMTEZPsvWJ2lFjdM3K4QC9RCuyvWHptYGHiF2EeHz6d3bZ0rT
# DATA IBqGdJeUIoBgcjkPkAUgK2yEn0a9662buUR0f2l9fenBO2oAZFdGLQVivoIzdQ0gFKU4Df8LSbDY67ai3K9ryX4bJA+Sxjq9PRT9
# DATA 4oDvWDbdA46XKF3rXP2Zh+KtCkKaKtsLN07lMZAZsqS+xEYQFBdjjQy+pQAH0T2QQrXNzKHzCqGOiSM7cBLBBCxHjyCwC0D5oelb
# DATA joug9o7cotdZFUXfMHkTl9jbDSpXytYSoCeFOXMeJ7ygZCQCTSTXr5QDNrKYoqVrBUrajVs1Vm3kddCLz9ZvNuOmpenRyxBmD3Sk
# DATA KBGDf7gN8ciAcMJsYgP4WE9XKe7VLYwTgPvIqs6mQt4LtpcBbhVbqiHNUPSmQ+9SVev+yuaDDaz47eWl+Y1AMjQp3jPc0ewpvZeq
# DATA NUTp7taiEIGtCtSQkN7d9pLW+SmyEqhnvIgrSHz66iyXok87uQjCrPQ6BEcgTpZ1MueOm/dJpk4ShqtCwIcIh1Z+nqUBXxFwt9tp
# DATA yUZKG0Pn5PA4KSt7dJyJaiEB2+URmK+oJIAjPhI25ioulZm/kN5AuXUqdAsfC9cDpEgD3iY9VEzYGLc6AEaCX0rVe2R6t7rG0RWh
# DATA fpEjCEfE0kv26OAt0nGkGoXgHVg12GXEM2H7SK4RLK0Lx1sc6yJEuibyYrokARsVCT73pzaVOtJgC6ShMiqMH2GJIPmvawwNUCWC
# DATA jxt8kdaMXdKARyqzBHUoIIAUkGBRJz88FYHRklwsDRAC4CLm2QFyrFOd9xR4IW1qbyq6w5hOUH0NETuGt9UuaBbYV0jrgDJFTJ14
# DATA IHvjzElD4IiaSja9kICpsDW5rgCjMnEZRnq0wV5zBTN1TUYc9oGuLTfmiWvSMNBVfqfhCkBgDZj59l2NWb5vbAqiG2UcY0g9USGX
# DATA LPwX3POjZvwXJDeplA1pGUn7aJJGqq5jslugwewNWy1owsEu25btiGW4WMsmO/2IOeKYN+xzjq6ORC6qK+0Ib50j7DL9fc8qDID4
# DATA pd0p1YQzLHnlybtefIIJWWd9aSfdZjJoN/xW+xZ3ySfvebv3VGiXQM+iEIBe2hzhJIb/krab81PAWlVrwvATDuE9WNloLT2Ag/gy
# DATA eoOZqpWaiEveiuR3AKYj9YQZFnToEoJRakp0A7DPw6PjxTTuHDrThzJOqQMmDSxTTsoHIDdG7BI8nZR9oKSmRelv/ZAtGJIoB5Q4
# DATA rd84lmCgDEVcpA97N29j+hF8vJjrVljd4Q9q5moDBSZURf2jqfHDXMKDL0PxqifAa1j+LAgdO26IepFavoiGrsmXJb3UDZCnFzlb
# DATA O6DEEVaxseN3jQlx2LEAi/AcmXwnD/wgWFyxucGit0Bcp5Cu8AzJLEGZbhwQhTnCmJ106QCmAh75gGfFH4FKVL9rBxLMoOLxjZsz
# DATA GXEq+I7EvVGNDRU/Kb4YDaBQAMpY21zdcDiTbjL1DEph2HGQoOq6HYgUbicWsAkPumInNZDu6nMH2cP2UDUTeQDjowMkw03TAVOO
# DATA cfFYglN4zs+s7SodXi1MFOylR2nuSTpjIgBC9mATAiqM2zuMiRPkMOom6UwtxpkVzJUn160uoIPAvc31D1L+n6ehQCr2Hk53s4aI
# DATA lxC9fwTunfYK5H7HockIlbJAf7JcOrM7Yrk6s08n+yjbi77FzoY8HcyZNS3pTW7cnc2EqurgYnW+UChL1pEDZPa9AdgkC+zt2Rye
# DATA GE6QU0HXSAlhjz93FCSK/uMWxIwRbpkDtZTqCIYQqnYSu8AKmbTA0AzFddjmRcQ6sh+rEFTVur/0zhq5mFB3ltYcnpC5BvBnxgrg
# DATA W6+U/sWbvPDOOXrxWOrAUAx3RnxOeu9t5Oy9wZcNy6SNW//M9uoaW+TwGISqf3THJtiw3AK8Xes7ObvWWPNffMfQjmy+/MUbBQbU
# DATA cZi9mYe6zXqsya0bYdvo68yo2LGI1pj4ejd3TQYitr38GpkUm6FKYSzGXKRC0alVCeYNwQAtAEMbmmPPkbLDWkh4T4MYGtUWF6hv
# DATA CPrS/fYTVIIhDeADvnqOXrqHyh9SymXWJyB1uKsYsa8i0ilmyuoOpH680OtEitHCJRQd9H7iaJccR48QsZUnxKpyCG+EYAbHxbWN
# DATA lo4gEnmpkQ51mgq7e+qdpaCoHngQHALl5FNtPr1192xbHgxFdY1BwhlL3OmwF2iigqEQoNYVFnCSHVlhQgHh0k+EY7HmiTcxb1OO
# DATA 6yMOmOltrMjZkY3+KRAD1I8I08sSQZ3L6B7oqaVUTFu5IJXGfoEt0NZJ9BNJJKOZJUfnERKKCfiz1gvmthE3xGILIk3dbruQpYRZ
# DATA wJY+BjUF1Ql+xwGBJDPCkBaNWrsNe/jMzqXhvq0ptESNOHzsu2TRVY++kV/VGJi2NENyyKVIvBeSfC/9HHEh8S20eWgx7CI8mR2j
# DATA AhGuOm08A7ZugYus6Vs6/SrvuEpVSbg26BMaNXNmk/whpGCey6xyaU3aygX9vRneCT3Z6DonfQnLBKfoUIADBBFrDevNhcX3Hmwu
# DATA L9MdlAvU+uN8U/pnSIR4Y3ZmJiyD5yzr+ZX7q8uLG7Tzu0u7GD0YaBklT5hM6WPGUU0m4fR2bSYYJicJkGeYgNFDpMLl4bsSQSYS
# DATA rGi9r6wuynoPChzCmSxQj2YAD6jAGnOsLScpfWauWj2M/RM4aGWAjJBu8O6Mn7iG8gG0WLsp/WR1vbt+0sDrKZ27iFNuIe7QtCmp
# DATA YWOEsbeXCDq6e1jBJjTNSroTWxmTCJwnqHTDGtMEh/g8HRCDSnwqMAA94B0MLUQ4s4eD/uMEkxOL1gKhZ5ACht2D01qYW2apQzIP
# DATA /Nk3C1lZsgU3hzwClhgYLmvq67luJM4qEth68U4poEVGbb5aNg2LUOP8OqnLZEV0d6d0HqeTwUAiD/EdYxYcM0Q0zio2qEu+fl1y
# DATA XkbtR9B5cnOo65fEtVyca3STjNuNPJg+yGpcM3jIB2GzZCwelDPb7Lejzj2YbMoPlWMD83KK2tjOTIkcwdAM0d3dUFAuXac4UYE7
# DATA YFdp5Wjt23AFB5QAyytpEHIHMMcHycEBvRGQW4Kiu4+wbdrp4WxDbWXClMKxYeHCuv/gXpyrFQsK7CoPGVYMotbSSoaWyR2/3N3N
# DATA GWaH6gKNSp9uZC6fkM8AlVUpXW+FA1xNVWO3WOpfpvOls6FpLb3ydUifvflOi1z5K9ZJ3MRSkKNJJfNoPrnWOUPtMoq9hg3Zo3S5
# DATA jobiQvrMCS3teQ3MbNwodMGJOqAdm3jW0Z1HzbbPsItVhe4TDxbfX1zzKgLMUkDeU5i6JGj8CBxYMd0y8OPkZBcyGvXIsQvj+lSM
# DATA IoZoodYBRwVMWCXw8iJQm1Qoug3UZXM8QVfQeJQKZqFenIcJsTswXVvoAmWhXMb1Kl2R0puZIeAXR/bKR/gqeGbIKDdH6a49X/nA
# DATA FFKkK9dXo233/VmF9YT7NJEiPlMS+XrU71mq7pRKPuwAU8lUw4/U2X89qnlbK/+XooIvJONepkJ+hPMSBpw7D42lhs8l4MtSvlt6
# DATA 90k07r7eOmtHv7DfWSFs8hydde9otx/SzEtYaR5cuIlEYgSgwmUk+2PqufG+bUIIaddHkFx8KYpzaoVoz0eT8CUrzlthG72l1mQq
# DATA 26sXVMeRpsmo2GXIuh1mvqJWp9a4uxK5gSHpN6yRDu/fHKXmZ422QATAp1/icRwuap4QQex7K/ecfdLGIaAgZvBAfXul9TYscCkP
# DATA KTvOjCcJFACgJGsf2CUQYXsOXN408Z6Ok2RyOEyNdf5316ebg8EiPtNzO1fE+W9M4h7O7fMJpObCvFwf4U/HgyHjXKRSAjZyYCYK
# DATA KZ5ZuQ0CALavqsLSPV25LrxJEYUNjCosEvIzUmNNtCzqavoe2mu/naWqNiADxpRI9JPxNHmmdwxMwBbzAr1AwkhI2h2aXw8XjuY5
# DATA VrTuXntPJaYx0/RUfz2rS2Kbp6rAMx3iAa/IvfACPts+uqZDALLbEcoqbW1MqQ6B14s+CgXrjcdy9VELEw9IoGNZ+CAapyljHcsm
# DATA OJ45DvZCBXpyDKv8RsPM3oSOTjZIQ6B2YlOpKBsUCvSdUSejiat/rXSPtcpYH6fYJVz8Q4CEh+MWZVxqQwoYxI0/5iwxJs9SbWqk
# DATA dlbTswxoI0xXSkWjnlJkoIVdKi6bDb4i7vwvhhk7OdYwq1wdc3VinjlIrws5FHknVa3mdDDF+K45wQC0174cSXjrsqyYCuAxzI1t
# DATA 4+DXxZYz6dlfrriEwtM+FkELNgeYwtfvz23MvxtdZJYlsRJO8r9BWr1UttQ/UqZUTKf3c04hGI2Y1JHHtSImz1Ginmd2zRfywkVn
# DATA 6nwys52knX7yUxHFI4v3s+d4+R+sNDq+w+bodDr5/gVhy4CbaARD4uwcRcFWn2WIyxMYdnK1Ua/UCP4aoaTJ0YMxZDCIsEQa9k7p
# DATA 4SnHmB4D/NuwVlqFQcBA4tIqKVqmj7pDPGQHShVlA0an9it0voE6IJ71GPOaaUVnp9feO+pDTMwOqjCHfd5fdlRa9IlM9hn2+JYN
# DATA YV9cDWoth5Gmr4l5UYr82bdZamYcDrMpFQqvz+BpX2YyNpW0bOoy6TlFy6S45kmhAPz1D9Y3Fu9DLPD89zFjivJsgoPg6uZGlNfT
# DATA YN5Uaw3M086z6i4DUDbTk56R/o07eTXR+I/K2GptUyphq5x6gwqridR7MnB+wJuXCH0y/5BCEhQep5Ti/bCXwCDsueA/KZVS5tM6
# DATA B8xR78k64S+W7RyXtY19Tom4d7/3ZAn0Dc5Neol4Fb+q0gMQMEBrSK8mtnIGtYFo7ZEV57u4wG5wxNHg4CPY6ch6T05A58yRIPrF
# DATA OPAOorfI6bR8J2WTDJSt4aOg7WWKuZe28JBI/tByOK1obOcdYHYIaDEJFCOqzpR51VmEjEgAiSdVLBksgQphiHlvPex3Tl1cDXpI
# DATA nzgD9ggAL2kpXMEyPpX1EIMpAmoKQ2hWERBDZcRUgIoBJWWgAAdisUIQi4S2EBWterl7tDdUEjcas7Dfvr8pvW7eTkK9f0yGaRYx
# DATA qAxnyPdp8rLozw6MzycqGw7AiGeM21AEeT5kiiZYARRNAVu4JWgB1BrpreAj2KDEDJEA/9wjQGI6+VANcbZll/Y9orzbM7dQwFLm
# DATA rejtlbV7SwsAKBydFVDxqtOFykaKPprvAFYCexXhHVYzY75YliOifHu4adhNxDTjcRNfuHCIbIH6OR1BgoIPpJhFJTeH9k9n+tnm
# DATA tUZrsbFotsJ6ZTYvt6V73cyGKnTGjPbwm00F7zSdjwvO+Il4Orz56iLIsseUqif0c/42M/kwMsFJNO/4reFQ8gvW7rgjcxTsRLQf
# DATA iDwu2DJAIblo0w6II2sKs5hQCxM4pjn3VjOXxKQ8xpbWYZ4Ob9sYtI+SXcDfXcTNjWMFRf0mbwNlgA4OmGNvaFRzM6Ar7eHBXD9D
# DATA KksXJPfSiFlwPi0ERJ492ncI9tNrS5zrjmGJsFiyQoSj8RkKXug30AWC8E4oLl5wydbAA4PUC2df95INESa19ILESYtvur3D8ZR/
# DATA m1QJcEB/Q0SJMxbAcDChYa+CNg2nlvh/bNCWakuTxWgnVkhdMu1qFif7mxPtDZlEzmLhFXn/NZC3q8b9mgjbpumUbeYy6DhbpnYO
# DATA B7edwwGa7t4GVM0F/3DwStWiToO+zR48WgGEy8n2LWV9z23Yp/LUSKZPE+iS/Hm0xqLTb4E8iPBwzhnTvo88IfwAq1WUYw5PU9pr
# DATA Hp/SiIDWKxqqj0jYuh7GAvReDlk7/fv0szw6bFkwBdfBdX7RpnK7PMdjlDxubOXTUCmg2EWnotQwjLlOD9WDxSqg67u2Y4IoquhP
# DATA Czx1MVkQJVjtoT+8JNdEOmq1UIpptSKV9XiQkCMHrD/6Xpsb7J0gjOEq3dGZttBC2gIZaKfViq03MT9Zqy2vlI2LIzlvrpIGXICG
# DATA 6Recz/rHw2ntsqksN8HC7J12Z7+PyMYNBjkm8dA4TXrIBgSTroJOYSiqCgmTnlWhJc3cbqg4yNyHWHkev5l1HyJiwH6afZ/MbPlV
# DATA oDdodgGkNs25L+i9OU8ILqU0QoJZ5Vn6g08r/ROGqtJm2gWge7axzvjokuvk5rv4BM/i4DzLbubkVsJrW8NWY64QpBWTVAEqqrmh
# DATA sCYOaCrLvEFvsXmDvsKAyTeaHflOMyHfadQVOnq4XqYgG2cSgff9qiT4ib7LSMsvGdX8SlLU6UC6uRCuftWFKpAVYYolbE1TVlwj
# DATA h1U1bPmF2Wssp0SDP0EX6WevY+YmhErPemm/qHjq764+V5+rz9Xn6nP1ufpcfa4+V5+rz9Xn6nP1ufpcfa4+V5+rz9Xn6nP1ufpc
# DATA fa4+V5+rz9Xn6nP1ufpcfa4+V5+rz9Un9Pl/P2rkNACgDwA=
# END_REMNACUST_HELPERS_V1
REMNACUST_INSTALLER_PAYLOAD_V1
if [[ $EUID == 0 ]]; then
    bash "$directory/installer.sh" "$@"
else
    sudo bash "$directory/installer.sh" "$@"
fi
