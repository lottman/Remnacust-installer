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
HELPER_BUNDLE_SHA256='d1d64b129d574eff79a23f254930ffebbc32157b75b3b7effff7178001a2dff9'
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
# DATA tWat0QeBded97w//Psj+Nwr4v8H9313QzvL2P+h2f7D//23r/36GtSKCqa8OXcwl4U3K/2LpoGQyWZLGUfXT0YhqpDE9+WGK9wje
# DATA V/eXr+dU3+L5fJqqL5c/S2bqM150M06G6muS/u7Fga+Wi2Ss6wMHc/RT6K/xZGZ/55LBmJ9wsrt3hrdeFDnMSt7z4+Oz/RNMzih9
# DATA M/2+f7L/4mh379Xp2eCL/cOX+yengy8b30Cz/aNn1Ob7PnwarGu1e7T3xfEJ3WhOrlo8ITYfbpQ/nVT+nFsOPnt19Oxwf3D6xS6w
# DATA 2Z2SfQtI6QcbFe/5weH+KaajlPIbvMR5nqKq4jfbLZF3mhf95qgJ9uXFJWOx4TvakKXbI8fqU06W6JaW7a1c+Lbl5QyU03NXIJxZ
# DATA I6/XAVeeanWM0FLgKMHfHeuYJmRJaL7TcsUo0RMSA875bplS+Lv4yfCj9liVKt6L3Z8MTna/wtLyXbeIBj3CBYdnzdyj3MmyqIyL
# DATA reoaYmXuKA4BjrJTEUMiQ/RcXXEy5MtNqkTgukyd3FZidSrvyratyRFfaoAZ1eqyXHlfpPfgdaxuW9721halK1GtKfWf8qfbm9bp
# DATA B/x+Xtu8sH+qfFz5tKRipPeecZD7C4R5CVS6OBPm6w/whoRYXechiZoY9lnQ1ZHl0qY6REO5F6OEj4gtljPYvFhjHEMrGOGV0otY
# DATA jyjJAB1Yz5Erx5QbXKeo4t1XfUCd3TTQqNKdtZLu2llHhgHvpEn46NjcfgVv/UVcD9N0XDadwq/WTHSpbCAV2nSCTpYIOzaB8WO1
# DATA irxDQ0xpKjOPrPg/8hv3LcYzfTOfLMcoTRfx3JxREl6LRUemTpiNvlalvS/nyWWqMni+7CG3rcXTiLN3gC0/mGN8YG5nKoJQLRSJ
# DATA w2QqD8+3N/FUD/Z/wSDh86ISyghWGR/aWUUoMp7tnu36JamgaG8MfLi3u/fFvm/LAdog6nureUd7AfutVB5zsv7VNH4z43tDnFn6
# DATA clWRWQ+cF4ssXSmHiYAyC+9d6xdyIaPRMWSsYBqCAuHyI17OOV4ePiszG/I/YX4k9KkgdmhU3s5BaJFy5bwuS1IebpQ2KueNC80W
# DATA qTiUZnc6oeWeAUCgQDfFYnqD4K2XgDt32/gZhqvau8rUSQ5U9ZRJ8CaZLCc7iskbDvlgwc380fJV/H/B2KbTDlgxDHNSluNgTjUd
# DATA zBl/69A5UiMPkM5g3UtAfBU/yLBZHEzMWHQF3o78TKcQyjIT6LPh0A4JB+AK8vwR8FKts0Wa+mPMtHGpJC/r9HULXCejPA+sSxZw
# DATA ePwBRm81e93+Y3AlHa2MLzO2zrlhz/q4cyxiEvfE2xJbsXSHtgibKlbxN2G4kq7VcUfXlcKr5+qtiwf31atptpzNKBtV7SgFd6ny
# DATA ry9hGTo1k4tvL2uLoXK0WzWag6wPGpKFFl047lZ74Y4Z607JHqv0FD1Vladkv+HaksKtTxVySRR1tFO+IY3dD2ZerrAVVap4bqqc
# DATA UgH4VM5K2lgxEnH1zAnRzQtYY/hpdvuXoOFX/lKUzr9kjfMbUDkrcnT0EeLQwS4CRTVzVmSthUUuVqGRiCgjtUU2h94B5FziHfAw
# DATA XWAPpnrMh8KtcmZduDE5qcwdMyyYk53JucOFgqvu/9B3GiEdKIb9gXBgoTyzG7LlxB3e0QGZAFTdDqQwsRIewceYttZxUdwKlizi
# DATA SvGSUAZsrSplyaRsoiMH3+Lqb7MIo9PzujoTn9bRRc7obLkc4HlbbPbIZWOS9rhapcc+A+RweL2N75SlIffVlUVJpEnYlYuEfTu9
# DATA 6Iq/bLWQpMA6Ra6aQfyZW+QVBGpexK/u5wOuwwXx5DAEP0q5iBrug5IjYoTVfLSjBY7GxP3nmVe1Pb5YfA3rcXpeZUH68ktbHFNr
# DATA PrJSWak3L/dfIuQuvVvIXWlTXClqPcmrqxkneF8p4M666HQN8evr9lbIBtiXOc8hU7+HyEzxaP1SQfLtSge4iaxXYBMoX1SVNZZK
# DATA 1d6gVlMavZIvjiGlEA0Ma+qfmSPdspK4Rz/+WGauYNjGMe5Wl1+fQ3RBd47fSco0p9fTYpctWlFrXcm3V1XgugiqaP2TYRxFOa3f
# DATA UqpzdqOcGc/ZjvkKfPcYkVXQX8FGsC06MYZx0IgcfCW+5xLNrfPe9kWBQegYgbQN1pt8jnKkhhHlQr4i8++uK666Xugo3BVIn58l
# DATA chKfPbW1YbctVpEMWdXkauXrkn2ADtza5/AfPL5M+z4d/nQnSWuf4TofHJe570qh5QAklTMclOsrbziI5v4ImbfvTjNbEXtKBZQz
# DATA yzQLcQ2zoVMwCRyeTxfslObbbAZJBraBZYIYJleQqjgIVCw/llfYoDwgXbH1EFc7gzmAuLrNL2KWc0RwpyQiuftClwM/A7NRKv3q
# DATA F2tSuld7Gc0TJXoZe1hj5EnJjFPTlUe++Sb/8+M8EHjN+AqJCh5L+ZMuKFysES4slMdvyFdPM+MmFaYsdUPHzUCbdTuiVc3SWVnx
# DATA uco67q5fc9i8uqpp9blWqaZRPC+SKWEAQsquhveQSEmXi9mSzg0Ywqw8QMP8jiLdmzWUWygD5ITjQ6Ig79WajlI+aETAnAXzA/il
# DATA vKrPYUOityp/RAjVR4xY+DuOtlD1QRC02/Cn6FgOZvfTkuP7VRtBrnSx+LbmdPxbmRgZWmXzOMvKjDfcwKRyY0UFgmqnritqi9Bg
# DATA QaGrtuGiPmSfPei6o14+1Kqhl/ycPSZgfsKRKPYcUkEUbFyTqSvXl3ax5d8UEWfEFN7Iy6g8T4C+32zTf5Fr1+sXqhu2X+gBHoEK
# DATA ppcxesdtSVbFF9x6kpY0h44UFBhEU3oa1y/nKJfYKdTe3kvrvNXaUa1MO3PLgi5YoT2UT/SnGjoQuMAG6y8VzU4odif2j/N2qUCD
# DATA U2SSM2C0OwX1Xd3Tl/snpwfHR2pgruxRY5/oY1x90qsUEuNohvqtwKzQcjFn1FnW3AeZcC4m+O6gxxhxj2GFtpvYfqpIBG/Wpkob
# DATA 6jyTUwV0zQI7hENkaMqqOKv+XWOKHE6CGFm/x5KJbe9qVyQm1Bhv5LbqNO+W3F5r6ro1j3WhYcHH29JKB5qJi6237fD2u3sFkOP6
# DATA qtzdWRuvbN32gJOs0jsYYlT3OiH7mS52mvpSd8XzpBzyigtArf8jXfyWu0D3rL39lk3Cp7YtA8h6dj/rqDivEZzqRkhqrbYI+wtE
# DATA dgyYLbIUUz4bw6vEt7CGPynytoxN1blG0yPMX7qRjcsczcsGKuuON4ozf/OmXudIl2mzpg7QI0WgOammLk7S/bIJfM/VX6IpgX3c
# DATA 6cjpPmXgmm4Acda6ew8Vxlk5AW4aF4V01tZffDQaLuNprC678XK3rq76HPRB6nvdDar8pOtpUGcA9bk/+zBgwRlALsH1ElSseH7N
# DATA hbaiADNCIgvomi+V4nxKHMlgl97KVTdUDzPXmyQp4Q576ksOA13BAPCCrgtLNaIimguTw2RIpFZQvii/1mXbJ3h//TjR99aTQoy5
# DATA RgFxGCoHppKQkDLxM4blR8mbnVJNDLxNjIIk8x1rA1XWU9bv6MzRNccNnCKPHCak+PZj3tNOnHbbba+bmmr/asvdWzohzfTZe9VD
# DATA cdEOoU0hTbR7YvxQeFMzPalRZppyGr2lb7X9/Z8cnMKWkG8gwvdfvDz7+u6eEisrT77v707priUr+I3XN82Ww3GSXdE2yFDWmz2g
# DATA 7he9SrKC7mbzNAQrBQ/jU/mQBWyZeAlMga/081VwSSV2YPEHSdMrmv3vwozuZ0hAKeq4ewFv4noohPuiC6L/dVlVYX0MnLymw/UF
# DATA EpxmeTSZJ3J7hblH5SObk1i/K+TqN5GencoyZvs/GufiQ1HePSANZKGSaVdQCYaTI2vzyWIeW5vJ9jW4qsdaT4YQCW1453XHg2un
# DATA KdELOlwPpmXl91J4IJ0pWrNLB6B1QPXUMEZQqmq964GCAfkaBvc2Jiw9urUEfx/dHGnqw+DhBVlt/kBpA1XNQCOSqkUQAg1ZkrWl
# DATA 6w6IGj0ufpVxbr3rGPMrndgFD7hkgdJ6qamkCVkGmq56wPoqf7E0YgaJ1eLKw4UwmDb/FzljkE+9/e7z/xuNTrO3kv/f6P4h//+7
# DATA +LexsXESY4UqP1vO6MKaOLIqI3MOt9SyDtApgAmhETQOUdkYLcf23bT3pPtTuv4HJOkvh6LP6F9u9Uf0uXreyf7L49ODs+OTA8p0
# DATA 5wNJUgIG/Q2XV+G8lqRPxuliASb9E3OBrS4Ts/JT/tqm9X2sVpZx+it4nO97nIIGVgRV/kHBLS7cGZe5uX+uqhLO6i/5Yeh36PnO
# DATA 4xsXCakWPq8Wi1m2/eTJJegiyyF6xfVwJ7lJ3DmTNWA+qguG4847eLH7OdYfzJ2DED/S9nl9cyvYHHHyT8V7tr/77PDgCHPgKYar
# DATA Ai2zNEuompK+NcFk/5X+uORcK7cSDTaXXUu+9B+XKPirCqHnW82l2bZupsCAHRaMB1iSu8xbCtPJ0wVlXKze9KJL+Fj3GtFrCC6/
# DATA b4UTdJo2RoHwIReMPIj4psZ83EHh1Yo+mC5IDbV65LsLGM4HbsJxblwtW4CcwCKcBZeZqSD6ycrzZ2RNmybe6j2K1huPvJ4hnV9S
# DATA 4MtcK1HjTuQiS6v28A16T89hClKsbeTeN8jFHm1aohp1Ngs614u4UpAVfe1yeYPThaPc83bkGZg7H2UrWp1XLuwFBcDzxZYvL6no
# DATA m4yUsFM6D7w1SzrIxZvB3LN4l/OnkIxA0wHNUrKacCS6MtialR+Ms5SpnSzQTFxi8HsSZHFWy/W6e52CPRhkr7HnZ1R8ED033AGe
# DATA PaP3oCP/p5ihzL9H2HE8HrmdFa9g4dw4gd7FhzwtwN5FQXEtVcHS2jiYWo8nYZJwUUMxh+5mvPK5UrE9Y2Md+1OUtb3mBtDCtS+6
# DATA 9XMtPOfmy4UbTeOX1BEeQnv5Y1SCqySmB6wK53L7UOvlWx9adYRTM1znVnL96yZJ6dokhelinKBsXYKjuvrhjl/PO3LPuLSlchkQ
# DATA 0xPtFDSNIKIkGlDuQXuPzF0y5PjYsbSG2nw5LZ9LQUss0ofTu6hyCpg4dcNgtsALoGW6/CNGStRHBmVnAup+q141gFecLBQ1YraI
# DATA oDXl4bQfn4gjVA9LAmsMz9BBFUeZnvM4mSQLNzfTyjDPjw0gWSvIS+K2kVUfIt8H24hzR9XNe3zfFl8y6oRmpRlHZs10bpN4HPFR
# DATA KLyNAN7c5vc55itjYS3CAUstZdInVL5eSK+k6iwGXFhRFzJ3UqTUUrMsWrl87nKeLun+BDUzGMK+8k+9qO/OlrHBdMS8x/wFMm/f
# DATA 1oj27jCx+GPq3AXHWRHdu3vhYdkqvcg1PqWs7us4nglwePkBMFO1b+g3S5fJbyLEbLO+ggsHxYo4rSEt21oSGjP3qAL5na0XnLjh
# DATA fZncuj9mgA/mJ7yU+wisquqqC+QkCfsI7dti8yvHqZ+q7LidDq1hWX+Jr3uPtJ2GjkK6SDXCg3qsT01Eyy9VrAvUNSdHAHBdtx+E
# DATA PMqBrUlRDWBoUvfucmZKtys6blggg1Z6HxfvNlXpdAGcM8ztPZfhWUPSYT602e9jcTpPTYxJnPswXU7J0nQ8kdLA0XsLNrYZ3tKC
# DATA +bAx3jcHgvAelPJmXotPpWPsSE7RyNGHq45OOP1gxV75jfO7+kc7etNvF5XkPNEyU1AEjAc3T7S9XjiyJ3YH7GZk/fF87np7h9Du
# DATA 9b3hSNcMKODiD16C/n1fi7cRvI8o28SIBNsyUTyO0aZ9CjzFpyK8VcUOZ0CElDootetdXW9ldecTqsOrl6aS09l4ST/Z8RuPC1Ja
# DATA esSp/lgUtpTlYTXFrInMOkyXY74+D53w41ul2CaLdYvD/Y1Ke7ioAPJbgf3O9s5oU1mI4amuHky3pisGm6OUUuXbuNY/uAivbRJ9
# DATA SEFflj0Y1+SrmHaU5bqmPbJaqzwvK8DW68qGfMCXrSS1WxZXXMLqrjb6QjL7fz3nsC7S8Hsc44H6L81eo+X6f+u9Tu8P9V+/K//v
# DATA lxJV1fmAwjnkIi92uortjwoLWOjM4O7z9+bqttzr/q36L8EOewkm95s13mDL9yv1Wuz6E3zQmdRWOcvFXoedfBkKKzGa710jTff+
# DATA g8yUmHS1nL4m39sCeOI4mAyjYNs5omBZexWskZGP0DJEShGk/twjR/y8oEKGCnlzqGoRXAI/ysD2UcqPXN5M8zFRMiud3dLyqcET
# DATA VZiFLwNZVfTHsLiF72n+uMlOivVdWNmscrUmJxlyRQA6QeA8Fsrj5zDH+9TJd//l3S+5trcq5P0P8Oe373/+/q/f/bNQ5ua737z7
# DATA e7zC/t0/YSFwXclD4M+sg365K6jl8k/7TJ15JudTH1Fm/u7BGVCtcZkBlR7HAuS/eWAGlDhN2unb4LxEad0X235ARBoggTJp8Jz4
# DATA s7lIKJCloCs4+Sah5QwXGJQDc1WfJQQlJ3pqIW41PWiWoOMNaeac8eHeU46j8M/kjBDcOT5MDtgSbPo0OF0ok0ztLOh0brfEGx2S
# DATA hdVQfnjwLOC7/0vhleu5E9Z/8/5viKSwkjt8wvLv7/+GasK//0/w+B+p/Pw/w0v/wkcGCwroC7FYINIxBLQEgLmpO2WZgIJJ1G0j
# DATA 4QTzCXy4exDm/4KF53+DRP7u74FqEJbfcFl8LEsPlGIVpsd69+/+Gabyc/j+t2vhJZIBCKsmskCwn+fgvijOCJPrzkZWYOmtHuVu
# DATA 8y1s4rtNsEeWbzbfYod3NeDctcuflXLpWDPlwhjdE8Syet5+y1Dqwn8XajAeprRixZiwAV2cR0ugTiZZD9mYcM73PibL0uZGsBCw
# DATA DL969y/v/65gF/+iVCk6d7XmzvVHouOPJRpW4qvZ8yfizfT0hZvswPjQqTGj/cW7f4Qvv3z/1z7+wQ9AZjC7e3nW44+9uBCbKgB4
# DATA W1pxBQAVC1zbCX1UkbAPnjVsqb/zaa/9mibKt0PwzzD3n7/7F/i/XzxirYkV0+UuxL8Jtv/B3rs3x5Fdd4L6G58iSU04K9mFAsBX
# DATA S0UWNWgS3Q2LBDgAqO4WCNcUqhJAuQtV5coqkhCECNmy1+OwdmzP7h8TEzE769j9dyPkth5tSS1F7Cdgf4X9JHvP49577iOzCiC7
# DATA NTOWxtNEZd6873vOuefxO+SSqXmNvVGCqyeeh4i19Jxo+v51a79QB2CF2Wex0hu9HAJFX8EjsRIcBvycZuZwMnqprkRt/Ul7Nhkw
# DATA OaUuvGNOifiKpBMqp2cfCAzOc1lA9mKEGDniz5gQ/+j1L9Tf//D6i0TN8M8x/cjPMAsI7MTfvP48+aA//XB26Adwl+spxRgoxhUR
# DATA uTKJ4IBF9uk1IjhoMLUbN25d6bzwZoAB/Khik7AIqAUSHa6i1rQ7DcU+J6EPkLys6Ut8FTLjkshvZZxaK/hRZJT/DRniz3iRKKcK
# DATA 50BJ1ELRGVFnJsFaFT1MqFY3lEJ3d1+KXge+EZVYU6uEM+3Db06BywcMEr7VAnloX8tCBzh2LTmBcMIbF1nDgbMe5zdu4EsnKoY7
# DATA YqQSzMCKgod5pwURLx5G9l0VJtabwqFr6p0XPZLQBG7JprtBNbAFWrQ4O1SN/mEKyBtjgKZxyq2oXmrxqdqCbkIXxTfOCAiFgSbP
# DATA eXHA+UHNZ6OCyQVKA2nl3vr7UIRR9FWeGYdWkGymioMUB/uRUv78WGCT4ajmuAM4UiePyZE7F6oF9G5BNaFUGhn1f8Je/7kayN+B
# DATA +KDku1D0VI8+U2Tlx8iHPvemBMRX9dWXfy2OIjx0rkZIbwzsYv/orM1xsgw0JvdMP3K1FqNaBMVk98P1ZVUoRveE4P2ZWkki7YrI
# DATA p2WBy9TBdNJU8uNbDrNH6wX6XMxOa6cU624ys4py3yrjBeW7+PVn0cGrccNa/QeUK36TQKYtIJnqwW9f/4uQG4BGFY6dc8GAfhbN
# DATA HZ1KTUTGh6wSHM37RbtzWIwGsyk7o6eNBrpH4VsAuixKYvk1D60ZCAEMCxA4ARpUYHEBTF1oUIhUu0PNF4ufv8Pt/5MkOrE/T6Pj
# DATA 0iMoFmoaeNtnwMQg/5g6Sn8DGdDoOF2qcWwRdNZejDvY58iJIgZNkBqdhJenlcUZ/fVoEu7y4GMN2xD1QyifeUU0nIrmCLe6rGNO
# DATA rnFHw3OnS4d6oAJAGH13MVVon0kOXc8ODi5x+JDAGDkFqOHPgDm8/mc4aIKCGpr7Bdxo8FhqEab0QkMMDqljGc6EGJhNpx2sqawo
# DATA uq4l9Vx9efk+85dq1P9MDPbL/0X9/fmclbaQTqLLEkVDO1WKW4GnftUhYlLNKbiKvqvNX+P/DMsKdzK1rH9Jmhk6tFfgNjg2KUMJ
# DATA vacNUSbm6LJPtinX+F+w90oe+s3k4UBJbP2uNYKCBrtAFzpqi5nsPesM0XNKGZme1cMk6g4Go5ekA/Qnrq6n0tz2D4xPKruurh1c
# DATA OLZ83Xd7Is0j3HDorcAXBW55AXcmzMr4z3jafgmnq+zoaUENPCFaTstLwbqc+yI0uVOsO8KnkhJGhXm3XbCEjodGP9Vn6CK+rEXn
# DATA Rd6rkXLfXdHr168/hB7h2qhzPusMkNL3+J7CXvJDbduYnnRAY8HRbeS4aKkrGE9cnmDApzjXq8UjCmUBPP7aSaEc6kUPg1GKfliB
# DATA 9WKliuD1H6QK4z4F0/5OS0IjVUodGqULf6CfhxU4iYB/6w2VDDYfqTx1v8BcqKCRVEduAQVVmcByGYCoUlZU6h8CZiKx4mArcKWY
# DATA sB57Wqy4UQHz5CeOd1u0uN8pS00Jx0rT1txv3kQlQS09HIwOKRECXX1KPGCIQS4IO+XNxGUZZ2se43RllQAciytdiguYsGm1GGdY
# DATA Az+4tKj2exHTfIGF7u/+EJgZWLuliZEnt+bKQZTLIZc5inMElEsIJ19vBm/yvXGiaLXmEU8KKjBJq0iIbY4fXop89m2G1047x9U+
# DATA Q8Ygulh9Vsee/j5ykbvqtqqS2g9usWGhqnPRwto39Kpp0HXAL31P2ubIJhEaZ1ok1/+AqiDTdtQvWat5xZIR/h+EDptnQT527hUc
# DATA FdOpZhwcxU+hHijV48nYyaFPIBKxWr+iOj9HO/+W20E75LrtaWW5P3FaPRmZt5jbpz8z+vSGzMVTI+KHsLsMRQp4r1830YDSmlkU
# DATA JyfJ/rBxOAPUlpLqi7y0Hn1T82fGXGH1xARVx/LZawibugQ0JO/QEkARZq/YJp6osKe0UQAVCb/P5njvEjPaPSvUjWbjlbrfrV3R
# DATA 59DJZvT78P9bW719a83P/756+/bqH/z/vib/v71JZ1jQoVQXWsqBpRgZxP8UHOMA2oR8om6wNthb0SmQnEezKZVFXBFVBHzGO4Ni
# DATA 8dRv3dH47M2TuvWPVefNr2lnungkuU71NhmAyE3IM+4zcGMGyyz2h5/hiBJbDtUsdfhrNsS/3RRycJApL8tQMcopBFbBYcdbdBt1
# DATA aUrWsmgwDBujSLUeKqVsE6Pysp0B6cE/zNgGPIHx3G2Jmf5TRQN0rILi3rA6SpbsgvIqeWLIA8m8lg5anch60ut3jocjJVh3Seeh
# DATA ZGeEnZmOkuJk9NJsFCRyuFFQmp1xTyiADHcM277Vx2R5wlf1ZDSm3enEJDKAI04h5fiSdxmdBMdVP9A3Lev+2aBMQ+ZlJcqcPxuL
# DATA aBXAW+TP2XvkX8CQ56Y60SOjbAhzk/eEPfi/1WXhX0DDFjSEJkBwU3Hd2qJpfXQ6IQ13ZGOW3f6YaYIjhoiS7UCPcfPNel1pH7P2
# DATA UXCrIH32F77bhbqOvf6d61wBfTZQseoGNm13EMBCeg3zgTB5+eQms8n72rA5a9Z9uJ7Y2AbGORYTRK4Z6mOENO9MG7vtzSfbjzZq
# DATA hHQ8bcM76zMLBf8oWR0ptlgOTQ9Obfy1Ii1w8x7h3TZXvxbZMf8Fb6k/VfOorqR07/wV+tj8FnRIvwP7MiyLuob+Ws1scCf/zZc/
# DATA Jvs73L5/SX6IaLD/9Zf/MXWBINs813xV5dl2nCxSeJQ27X4EOFCKBWkmBP+col6VfyY/hOlZW8MEjS/UXQvUujwb6gFeMQluQj9V
# DATA v/0kIPF+Na0uVU1o0VVHoM+dQrluOIV4cA8gewY6FeEqm6snqO2tcfk4FDZnFYA9cjQCtbomOgWTuEB+xIZcBSLvp93HW99195PR
# DATA nZoiOxsfhEXM20ebOxVvd7cfevWXalwXJ5Cw7ZAq/RQ23a/kliQbudiUcUfCiv4R9ZKP6FS9+y4ZOEoPzyUG9o9qv5Ny559wSD9P
# DATA vvxLImrgkls9IHWc0Pv7F+y/qycCPlKUDu3NoED6FXjwqkfk8lYTDdxdVQKE18rnCeTvME4enfF4cNZ2qR39A3FZeJF32Km+pGCR
# DATA ZkneEJQjRqBDGhVkaaDy+3SOD+rwfLu982h76/En6qziL7W9Nh7ube+YB1vb728/frz9EYOpyksonw9V7AhPh23TsTLWnDMvjjpq
# DATA Ik2nmEQc1BP9hKjDgbPDQ4KsLV6mIiZJoiIiSvE0U5eluZ+TlyC6+vya3Q1gVwABZl8nIL1UXMgQjlstrmhcexHQu9iswpQTNp99
# DATA a4erJ4AQHLAt8uj352MpiquoKu8OlHTptMwxPOZKwf6KQvMBAm2735Mg7kF0QahXE7uJDIuUDphUL3mPm+G6nZm00d7QRmeI7lze
# DATA CjOGBsMza0vrCur7yIpQ19I6mSeqimaUUslGU7ig5OaTYJAFwEHXeAwAQBvxGXEkuugoyLHK6S0zYa9XqsOxbomRLAVVq1dB3eqZ
# DATA rNxZTH3mPNXpAhLNf1IU8p9QAkTXQd02fK4FxnCXZFK+szcOf4w4z7aTdqbZDgvRNDA1wRyaECIoQZtqNtRYr73UUKDci0AiY4r5
# DATA uYg8p4QypBJfkDUiUYwJbAi/JgdqazZBroKu+/+MDoboS4iiN8aShCJznXpYB2dY/isFlGaSu/DJfgr6gl1+aNxSGXO5faKuhfoW
# DATA Z+JpgVS4XEd4anNhNfdZIAPjO3yo7tmAe8H3bvoIrWjNFcpBQ08o6Eh70sPFx70pqgoa0EW0P6pppy5WtMvfzNQsaCs1/B6ry/LL
# DATA 0aRnfqubxPyV+3sbT/HnUnnimrqQcXwBK6rEgb8gD3hiED9CjvCbBBdSCSIctwSi+pd/jSanfym/gBqQMauyqNWg7xirp5epzsOD
# DATA vQB//dksB6RX+PNo0jk+tWlUHHChsqVgvCKNk6YKsFeKxorBAMl2PnxRA5UsJ++WADWf5mf81FQdi0rrTFXnITJtkv5J7TvN/BWs
# DATA yH7yfHrwTvYd2Ac21EbVyNEz8PpGq3Hj36SSjEK67ByU3DWulVCCQIpqPPHoKrwgwDpIEmDKU8ho0m5C94GGtMxW1JUdDTrHRQur
# DATA rLAncP3wj86ErBMhY3aVd8IG+JUDtas+5wkfT0avzkj9Tf1wDmk9+bQ/7LXSbqfXO0ut3sXMbe0796+JtKKN5YPMnVyqjua39p2g
# DATA LFs4QdcIHk0oj7KsaWhIzU/gPhwNES1Nf7jkomGBBDEb2mUYxtaBh8dLYCZ/UzqF6V7pv9CxHWp+IBIOuZhavGVg1ij08bg/dHze
# DATA 9aHjHQKTcpr9Se15cQPR7ydovn1evJPV9v/kntqrtXtZAB0pvCFoPJzMEP9RZwkXgKaOHt1EzD36+9YB7biYBUmJYsgNV4XD6lAC
# DATA svi5zXEfCqQYAEkAnwrCewgBA8keT5nuiAR800FUFKeO+6I6g7e59DylSFSqBB7x37qmc11TmA3HDa4CfI8jCrKSPaHvIw4nQ+Tv
# DATA PKFUBZ63c9SjYVVurDf2/B3jYdHATQMNZMmy//DCu9ziPGo8N8zWHu4dmV2wcLSJvFPnc55/BKYCt0vgED9DAeLnICugkPAFXjN/
# DATA Rk8+A2nid+ir8JmSKP5OPf0NMp1JDjESOVGQe/ISgxcZuMRQqAYqlMybL/82LQejM+k2AVCnngi1TCCnEUsyimGrhAMC2LL6JHMk
# DATA 1WOWMKFyk1soSFke5PcJlaPIyow+Drsnq9xXbR0geqrRZAWZxTAXuE4zj01g80ECKvir/PxzbNEpabw8xazRe7z77rvlDSAQ+4Vc
# DATA EdV7nVmz19cRIGY9mHo05VxHVm0pPivmnshMTDc0fIGwY2AfR0GybrNx2ER4M/aBxBIkNcOHHNaLwKFVMmUIUWbq3Ke/HFjXfbvX
# DATA UNtrOwQ3AvxAaz08WDFmKoQrhpNMHIxgNz3ZRUs+2iSCwk9/MhrijZhmVN0bppSNu4hIRCVhDjxPIOCpz83E72sBHpYEfcGE7kUT
# DATA O77MaJOQ7JE//fpFKtwKcClRyxksK/UF5DXois3Kc+CGuCwm5YmjDeAc1H3WfWK7kawNWEifUCvXe9fmyJffTPZOcsVxi2midx2c
# DATA ps5sejKa9NWp67/IOfBwmL+ETt1jcZayCZHdawyArNPRKMy5caTNU/1hWRdQkzLpHyP+ass9XrggQotuAvto3euCrvleIJHxA+PF
# DATA Tuwvrx0QYKoWgssEahI8jRStWtRdjUrKjvNGlM6Iu4Ct6Vw106R1u3CBCe3yl29RSf7c7vA3+075A3RKh2r1IQWbAPYKCDrjB5qH
# DATA bh50gT6a8kEikD3FMP9U7fplDEK1GhJ+jAIgQwXyI3U4vGBSW4k9QXV2bxdnCpo7SuucbEv3UlMc8PWC48iTToPBOz0PBMaYtBzD
# DATA MHYsE07qrr8RG5NrUFSPlf3N0hupdcXXYIN9JQtNxqMBe4PhM7UAy2gHn7F7oQPMKXUv2is+gnq4zwnCtVqintwQuhZQjfe7aHxm
# DATA fBT3PTru7moyiQUOvDaRdIbkVzqA01glvT0wKiNEwzPu/RVUXEO7aSWmdmWC6GRcMKGPgU8FnIBuZ197/B6ORoOaxIrjv2nQu1Na
# DATA BUM4OOGWnm3YKijUIPFuJrp5/KyJbhxKnsnH8EeNtpG05enQZGPNcz+g1/4+n3AXmmYwdsAFj7i4ELIGdBKIIQvQ8NNidWrqSnuD
# DATA t/X7vhjoSTPI+4OTBTKAlXMW/oRJwjK33Tg7HaRh/2oVFWDax8b0FRwGMkLjuNFR1i+RBTlnKzwcIuMIrLUwnUZvkIOLSqiy19o0
# DATA V3lfB3eU9mmueKV+ANZ0lFHlb2Aq/Ls/RJBQ+Yic1RSnmOQvO4OBvGUaJZ6VXsiTqabf2Jx8Z2MMz5NVGc4AZwR4SI0yoTqF+Nap
# DATA VcHXWotrqP8Pdd/6FVjIv/xrtvP83LlXmTuTaQtuZai3U6VAlediK4Bxnm5YEAf/t9anxE6zI+qjQTTSdcxVZT8xKnjQmAK51ZIL
# DATA 0u7BaNY7GnQQpjE97sK5zhb0kfkZoRehMhMAcgzq1W/RFvZPyd7j3ZJBqf0/mvSMJppNOgtYjawGXu+0hafEfmFmBCDni2neQcME
# DATA CPq9zkB9+WYz8CNysAAV7p/DpRtu5f74tfeI6ZJrN4A+76p3T7SbuelnFreX0SBh9AsOcLHxwfX/M1ZXf1E1us9ClfRPv/wrf9So
# DATA ssezL040/KwZOmGWln74F9vIHD2lhFq3b99invZq0jmLNiKJDwmX8vecpjapMLf2LdvcvLVAc6adeXwBgTjn7gSQ2aUz7mMLILzY
# DATA 2arbMV2gIenW/OX7b2RK+PJvk/Wnm3VnsQB2gnEofpp8rGoOXBcs8gS7LvACFiedCWlP51hr2VkjZnlFQuzIMxFjGdRKFkOsSZQS
# DATA OV8xWspnqH55LW6L0lYCt9QEBxbYmK1AZgfQRN8wkk9GA5iMmrFYOUYpO3piWoxXZU1TC1i9jQdhdCqXPF95azoTEyArfTZBoPD9
# DATA VI19f/Xgcn0JWpOzDGv1iIYZ1sUrSXY7OB5cMnO9JtVkusy4Yk6qBiiIGy2QOy374RcHzmRUd8rwlPln8D9bvJe4UrbScttIXv8j
# DATA UtW/Rh+Tn4J58OdYnILlyCyurYqAF/gFfkrPmSv9lB/+ygDo0JR48pR6iPpKeEnLlOpZsEJYy8yGK5AYzuvw5FigXThF/w/G1v2F
# DATA nBrywEK0HOuSSFZQQYoOO91PZ2Phv0APyIWCT9yyA5M4J6Mvfc+Jo3VuaPDIkkmkrQoUb00ooZOfI8K0aq0AUrGmFF9SNXXqifov
# DATA ODnS9m9aubokzfoFJvkCUcn8pMtQU11f1Y/xCQCsNtUfJLkjJh4NhLtFP7ILgeBaIf267CsqYslUCARK3rb82ufq1dzac6RwhJ4s
# DATA 4Juk2Lb2QnWfd1oWwoX2up1TRf8oNoZrLa9uL/gLr2bw8n2ew9QzC4R1iguyWzUtS350pNgRaBpb7HriUNBrcSrIySZC/oqjPDed
# DATA dliY3plpNNWddPrQwApC2+KqWNQW9EoIdDRP26LKsrkZ1epVd+GHUIy0/55tZp9RLlhnEdV0manMGDOaK9chBWGbOu3KKyiDe3CZ
# DATA 7LvVkLc0mnkCINXL0nipxt5uMIMqUU/a4jAdTfLipKaDTk3v6748U6+wCvhrZUK6yaWqTTSp5V6s9XTHq8TRweY33Y68FqhCCCq8
# DATA eA/tl2BVJXjn/rBR5FPOB1BLOZMEafNc4Au06QP6BH7cjGd/x5d0guhZmnlmHyzhmH3oG5MUEPxcyDEmNc05LDRIv417ZOVFZ7Iy
# DATA 6B9aBNgVxVTTxV2V/y9zuTIMk6Bbf0KeqP9E4SEmTt34nPoaC3VJV5LGf5W3NxIsfo6x7VJm+Uw7Ian//kcJGIVzrPVz5ykoY4DI
# DATA HPYxfUPKqfmII9kzqU57N59AgkBVhue/WTo1yAo7vTZkPtdCuABWA2XyoP+DvNc222WfN0H1glbbYb3BEGvBDSDS/K1oqssb0hlz
# DATA sF9WD+RwI9vporpLke1dNUZAYhF780BkYQT/YTFRTsXhhJqhu+elZDcr2uUigsOdl5u04BP8wCA34GRbT22zg3heTRCE/51O/oiX
# DATA S/tynypEvA9eQH2hQnYgS3IV6h7gBJgt6Av+X30fC4yF+CtUBX4BLpv6CvCrSqdxPtL3yMPit4x9+ROS6MkvsGSuneRar87sKZhH
# DATA v/cNFT2IVrF/k4BFHEuAmbfM205t7dMRmVkHVj2+RrzOnpNRibkEzVYC2tRyGkwqZTb2frrLPXC3uGMpeYKDtcD6Yqs/ykFdSunl
# DATA K/c7K33Mh9xsFvhBEW4e9pLOwqVib4wrMCqTf+LsFbj9AQtgH9L49vLxj5yV435J7y3VY3FcOJecEc7UlIZvy+0RLEBj4XWMM0AB
# DATA 2o1pkXX5kkivl/eewgbF74APeCXIeqU2liuEQun9ORbBeiKklv7RpQW4klXbkW5VDA3jOWBpsOX/lVTJ3v0dQSsxdjLUCnyxCOv+
# DATA nNF0XVgb0vX9DOP8AAP9t1a/HBl5bMD+Gy0E4OeOKR9KsqXWrqC3N6g2bSAUEqb3AusJ7idekF3oaHsZuys27eG4l3bvzY2wKMXz
# DATA lsa/7L1EH0wpONXICbUBFtY5NxVxoRImfvBJMvGvgULX3mBq8WVz7SlCPZC5INNOM4HlcpEtYW7TfM2v1ilcQaXguPzJFl3PRLMS
# DATA TmacwM1If6slGH2Fw+XSgE+oBXIGls1zB0ySBWuqJ8bm0552xxwNeIkYyP8SQxJVlGkL2vU9Qn/qXQruAZnhqDcmRV/+g4lrAOOC
# DATA U9xoLz9DViYVllqL6bupcnYgVJx+jsLVX7gBUlbzY2xfuJOrzS3whS6xu/H4/d29jfXH7Q/39p7utp9u7+wtIgUeGatLcl5V14VV
# DATA /P6SEc6F2tdYTH+NvPunmjQjScdKkl09MsUM/DApF2iNJx5sQIb7N8R86dCG2N6yRv9FVWuWALi0l1sRYQlzD1adVKW2D+niWhnu
# DATA gu9/ZhqSvvLkj9YLJVz0dYnrd8icIXgg1bHvWEGAkDsGBcc39Tx9f2d7a6+9sfWo/Wj7yfrmFlwxpfVIjPzp+tbGY1tMv7FCL9g3
# DATA KFG6iM9SD71JJFdVCLKCvLrVFiIvJT204LFqPejQmMIWF582Yi+vtRY13bhzpmT4Z++1nz577/HmQz0VuiEMDwiDj1yoxCon3P0h
# DATA eWuZedl3VZ2o4BmiIhYF/pedF/lyBPrN+PEuGXCsyF6NbBxhE4vuGy6oU81JttYiPAXJC1vScuzZrlvGkrwQ0azk4sEQDF0ioppU
# DATA k9QlF8EzQlWiTSkCPq5FmqsL8uP0LLwFONeE0rvApYVX3eDo5TDvOQ3GnBnlTcT9oh7fhFnd0U8fZGKbzYlxvjKBiB3vg6Ur0ICv
# DATA 8xCeR2hFs4JSXLhLzdssIFBPNMpS6cLHS4NLfMnZxrUjA59FyxXx182lN29j/kJ9FXzDFQBM+2WdZIdHNnUe7KNFFX9luJXo+5hf
# DATA JpdaCq7/mliSc7nuAcYIcDCCCEx/ZDw0BCn28D2JQYnYBK7zwmTnVPuv1xYU33g+lJ1QElvMF1QP2dVbiTSfkgLcXCCpDHQQffqq
# DATA haLObDpK/cCAN7cwynpLfRRlMhceli1obNKenyJWrMe2iL8ian1LnbC44Zbu8ZVd3wLXxs/clHk/v1eSh8GEzXmXp9S6E+jdilJq
# DATA C/8rLH0tx3CiGAE73dI/KNuCBbDl2wNDPOt8AtnfFU3lTd6qOfROHoZszrY15KGymV2xr4pWWucwx1IqawlJZv0VnFNV6homq3lK
# DATA iR/ZEBf2UO3Ch7rKVtAIejaj2qbFHfU8xbDp6jHIwHWkbmWTgtTQn5gYqc68CnUfyQHhxg3+1CNbOBPSaU0GJtRSyLzYPQHD6jg/
# DATA hTM1nvRfKAKHP7NSD/qIFU/95bhkL+zb5jvfkcNNuww2JYZPQp+EkB2mIg74NL+r4j5NSbLhd6wmr0Qc4HKoUkS4h+kZt13KrzMK
# DATA xkKfZk9JSeG+bTMk92LKGJIVn1xRRphX0dXEhbLZi90zywQBuYwHNnSfe1kd7GC/9K+jC4z1WmuB/kci0qlV60NKD1z1Mrfq4axE
# DATA AtU/Re2E5+0imtA/sqV4joC4zE0Vu1K37tPVxO65CkxtUI8J5/MXo1J0/2byGLEjCDR1VnBie8IMSotkPDtUI0qe7TxOCJmP8vUw
# DATA BAQhIakZnuRF0VhM50OhPZBIcpIPKA/MkEkAb17yCCyNb+XP5gBTlWbZKDNlcLUejvawN1a8RdJHuSN0XWhJ1SaKjSdb6x+tf2+j
# DATA TdonNXXkvxzT6uCy6EYyB3tHUYYFR1S21XlECFdk/r60Mxt/We3PFhY68CxACx2pSDVwKY1NadPFVNJz6FNUP58w8A3aZpfEFYuB
# DATA ihmWZyotwReLEljzUUh/4rTcfnAQ8muvNmQk4O5nAB44FtB27JuQvQNjYG3MboEwJid5f2Ijq1koJqiOV1OGxFGc+4zpgA3eNvWA
# DATA ZY/cjMHiZh4vG6xdJzwR80BTdGIWm2c91JcTRRNs6K7ntCeTs1HcrRefLIPtZZzy3NBcSvvA8VdOX8wgU7yKMN4d/O1ECsaKGWQw
# DATA SiLBqNx5wftDT78DSrnAqjLvlGNF93S9mhTtYJRylJFVnbnNKQqx8rvMB0+IR/r6hmxtozRh6iTyx62hKMlq/Y3Q0WUuwg5bjlHw
# DATA xglhnOEwKVe8j2YArJH0LeJkL6Cphls4vz2IZbMqYmSZN1wQGw5+52MTtd3Nl9UhneQywLuXjwvz43DWH/Q4Ll5dL1CtAh4QFaBH
# DATA N2r76XKPoSh5msjrl6pEdzvUgd6gtFsuYq83QQG3LZutqPRGTLzTO6sKyNYJvdmbWzvU11C13gwxUC1kfUN1o7YP2PH5q7w7m3YO
# DATA BxhXv5lG4ePBxZDwA3BnmZYaY7XzMkwkrdcB9f7LY9KGI4GCzgCVgHRDGMBQR3j80WzaurW6ygpkSochOrhr/txw815cxilJuqWQ
# DATA U5KMfk1e/4qMmcs6Mu3LH0e93mzs7Ocadoiwqdmf7heoZgHPu1+rg4jY+HiZY7qkpD0gWxIMmqM3ysEdiSZRbMUB3ZLhSAxymmeo
# DATA M+8tQ7V0X+bQiyyKr8v16Sz1NmxgHYQP97PIbopEG1jc1oWZ5IIWDMn4RBw6B5Sgf/6bs8GrsbbJKW1xxWYkIUpdm4ikCoMepsXC
# DATA cfic4j0aEQXkORDE/N2KgffA1EpFg6Zcp+GNQPlLrqq5IVfBlWaO9kUg4biQL8GFwXirW6M5VRDByeJhMJCRxfctIugoVG9jNkQv
# DATA vdN+Adem9uhTr7rQjcoVHqiaukDDYgAsrxMWGKuu+3dKsM2UcyqCbC0OjnQXzCzWte3qXAnEDd+y57vlnuiIeEQ+AyQOMdlXu7CN
# DATA StrFCUvQKo4Y2NGcJkXMi3PStIdmCXvj9sirLDPKtnl0ICoEOPIURpLjKXSbkBDlPACh8mS0h0/zMwn8fElabNGERbybmcdFIBs4
# DATA hlKr5XXoxC/RxQi4zn9wVPNf/Wm1F/kATo4PqIStc9HluEC1KlM3cK3lk4VFPduDFCQOtDmGrv5kHrh5I5F52LV3F/uKQfIJ46vq
# DATA mEWufGAc2esytMUF28YusLUN9YFkQ/IIqZ9wjQ0MDVDYtsedvmaRgfUF2Zx9WCeINCrsQD7NsyB4+h6S6Gxen5IUZuXLbnOWsUxF
# DATA GZT8MBSOVhwm+75FQsnp3vW/Qb4xtSyS0ZTt/VPWMJ/rKW96K1BP5BxwQBFyePE4a4joDfWFmlNZEpCBZYmL4Cax+GHXWV7p7m5Q
# DATA 7SKz7GxW0Yi590eZou4VylR1I+XZfCQOQ8hKrj0anfGavlDHCUAoNkXFPxaLtPCHXYvgzlFNQTh1NmdqrPxFhj0pd9VdA/9lq3qz
# DATA Oow06tYTaG1cX3FH3DxgCFMpDpY37VO0WEmq3pMzgxFXDIJegRxM/1/xVYQsbk/yQa4Ir8esYoPTWhdthHRkeBeQq+ky+mh3Mx/E
# DATA 6yIKqsjaT3NEQzLTLINCZB1nDE2kFMiSPIjFhw6siPuZMb+XYyNSTf5IjcLLm1i/XLRaygGHCnTZzxKLZdncmFrQc4J/XGGq3E/f
# DATA bLJ0XW9tuuafsypxuwxEcUFtZES+MJEfLe3B3IzelhmAESLN8Aas78SO+g2TUKERAfW/WJ38QybqhTTHWj+8kk+7K1hqxUaMYJlO
# DATA rzOeMuSlF0sSvx8uqG0oTc/mKENNjjbOsoE/aoI9yWB+IzuxdJW9rXkk9YKrbIBi09SB8o7cQIP1DjVBaTYPYkLrioKAt8XZxqK6
# DATA pYChWanISHs+yY3KRTGRR3jVL6i5CmpqDzpnoxnGbDmcPOQ1Cx7IgN+UsvbohQSWZWmxpWCx/D31/Qb+qUixuLI6qkr3JmuyKhla
# DATA vlBapTdE2TPp/MowbezRa0Zxar0FiUF0esg3BhknAM/KFnIpeju4VKgX9Hqm7iZP9KVkEcdM8jWsM5jPk85Y3kHmwYBmJrkh5bpG
# DATA xT6Rk+Yi+iC+LpplO/B8ImP6IkeP2gy3dEcJmkiNbWfkhS+rUH5bFnfNsDgdyR/tipOaxKtT562Kj5GWVGQTcoJqXO6gHtTSlc64
# DATA vwJ43yuERpuSLRzaoH2xonGzxoByQn7tIn9wA41dbXpb894h3/tQzfhAvTvX2Na9vNNjUHac2tORmojRsN+tgcJ87SYhFL08ATDy
# DATA oMB983mzPOM75bvELlFCP/TS0pafO5j6UrErNXOxBOsiOtNfGVd4M/4NJcK2WLXA2UBNcPyjw1HvzAWg1j1FTVgN8tFyWlqYrXLI
# DATA cy9dANQrMDEib2nv6dbg8FaV3rcledf2i8cjdXzWwcEIDDt1jAuugEgn3YtV06C2DZRkaNn6qUkkRc7DOh3ujyHF7m8J3AVCuH+H
# DATA MZM/B01cRLD31oB5kMyL3QA7XJWaiEDyCRBEib6TPEy8hq5VijGqUgmk0UqL5NmzzUcNXy7k7MPob6XoELXf5dCf26u3syqysPjm
# DATA iw+6tr2Lw6yLKa+7U6GGIRNhW5twYUNZ8EgWgzwf124yo4yrTilYk+NZf+uF5FPkvlaW8mr+6PUv1N//8PoLNoUC1Cqh9MQyQYdB
# DATA s782yVh0/gkyW76B+fOakHPm69f/d4s48PMv/wZCf/10MTC6NKKjDTldudxlrLFfm+DVL8YAi1HrTI4Lm+QOfgF95ZTnLa2jTj3V
# DATA M37WIHsU/unofPEJaCVtSFCkYt3LNNJxU311FWbaHGsPbZAFqwDDzzIxc2G2ttYwUQ3NHKJLmnQ/kwI5qCqFfzfWJ8cz2D5P8U1N
# DATA yLetdrs36rbbmfiyAZ6BHf6klpqepeDgMAK/j9a+tgwZw5DO1CCt99p0L0aDOaaPRgYQLtaguikC3mMdwcZbTynNpuL0SozrSfNi
# DATA /FsrqTjdddJi1mNCbXWXlAS2bKROW++isTPVlcPlcPmUembrLgOVXqAu9E3J7pWVYURmLlZVm7qr64tsCgltcc+kdAGfqqXw7Hc6
# DATA 1Os4X+6jeG4heWG3pp5hga0GTu7BaDdAqLRBD7D70SMXy+I/ULqoZQ7FGI5c/M2ad9CA5OptDPyQSEYlRD03mRMZdqbHBZ1HaKoI
# DATA 6Dy3l4h9mlAjFcROd1JigvbBH5bzCOAndMd0x8C/aRH4B189+ZeNEuMHBm1E/qYQZ/wtwbzDpAKYBNub+6yc1FEYmiYfkmRIUiLI
# DATA h8zKQCqto+5wOnBYmGMT9uhtaSZu1BihCxglpaulimOrrmSclPvhzsb6nk7BvfPoox0/HXedkoHZZuhuUDSOetiAzAudvkzxagAt
# DATA uAIQjqZxBC9q8J86P3m8/fC77Y2PXbHT5ZaRcFDaJSjh92an40IS/rmbRqso6kk+LMATu1N0+/0W+1OCOWo4bd3MgAGphW2j61y7
# DATA jfu13Yb91m6n1g+16B8PZ6e44PBnZ9DY3fxgb2PnST2xvz989lR6adFz+qdGFZgslDfa6pqPrn39aU1fThxBhziilEtqUhw1Mup3
# DATA 8zMSRSNSOYlfu2eKCp9uvOpPhb3WgwLMqTKDQ/OQHdhxn3NLnhiX6bC51/9oRVVzGTFya+AyEXXfm+Oyh8BUEgiFYWEgjPJ3rz9H
# DATA lMlv/OF/l/zfaWfyg0NFN8ZnX10bq+p/d2/fxn/V/7x/b926/e5d/Yyfv/vu3bvfSFa/jgmYgbuwavJf6fp/89rKrJisHPaHK/nw
# DATA RTI+U3x0eGvp+vXrO3mnp847bg91RwdYIIT5QGduvLkXyfRkMpodn8QCqFT5hqpliXmcluP1b7ArAZUBitWb6qfq6o73Z/6prnEn
# DATA 6sKtfwIX0H+PiiV0NoGLmCqiWSlI2rrIxDSmqKz+E9rUf8vrvPfM6aurqTNPZ/0e9YEJpu4DXiwVlVe3ZcVYugM1oMTYU+n2a66W
# DATA 5rqjBs33cJMGnA0hSmo4HUNipX5PvZA5j8j1BAUADjGyzupL0r2zOp85xtUqPlRMe/1ho190ptOzWugg544gfUJOoIkIblLVTvrg
# DATA ok6y9GiI6d06hFd+qr9vJq4kzF3ipW/wvzUaNvIoGjlxmv5wPJvql2Z6t0Y7OanIfbUqKFb0O9au8tAoFoXetLl4De4reFNTUssY
# DATA zB0gRJ4Wx2r61XFQW74OyR1VG3PnBxo29as/wHSd9+7BwcHjckShRqjfgvAuO5j1cd/2sN3uD/vTdpt7RsrZ0adqI6QOaotVNtN1
# DATA 2cTaQV8d527O764dJM9J621AFC6MWs0G54HtzU157ya8p6zw9KfOCh/1GPTm6Jl61rFzgPLmaDYVZ0DNt6lb15zGx9NqaYgLNFvY
# DATA 3puBrt18t7Gq/t8aDBYziEMZ+NFsrqUXi/R4Jz8dTZnWFfpGT9EJtLSdhFKT7+5+mExnQxgZHAYokcrwosFRA9cS/8IFpRU0Wd1X
# DATA QG7HF+5XvA/R9e3j5fdHk5edSS/vLT+djMDbMLHLKd+qv+CdnYELmjub1GWBCeJ0ARduhxYydogDCuK2PX/y2BmIClSXgOKcPYEh
# DATA /aOW2tn53IkSw4RRYl7AQXOM4Z4ibHOF/Zhu3JDzeOEgDZvFcPcCl91P1ynZ6w84Sh4UjO/l6vo6QZpmP/dzSvuOtmi4KM1Fyh/V
# DATA /APNvr7wMdJFmBZaE3E/wrdZg8tm8XE8pCTky3sMp+xO1Kvlly9fYs7NZdMq4ZnbFsOZdUz1iofkikLDtppAxGTtlkBvgZP6wcYe
# DATA W1PXsgVcZNVGCXfYjtg9MD9gtcOtAxPYgv8Yst0y5NuBQwltIHjlFfuartbIELRN7PY8o5ib7d41Sd26qQ1Swi5VZpYC7GeuKEse
# DATA JP6386xFPvECEU73BnIQq4vo5Dgv8fBituwkd6WexPyHL2UkMg5kJEFErTtVVsIQh9VFBzL7y6sZaNztm9+uJ3dWb8J/bsF/bl9g
# DATA Mb1h7yc3401LU46iIfqDrHT1g6j1eQuDmzk56vQHea+JHCPRnrN2EJkMXIssRC1qo6one7R5Yxarisn7vc+K+mSYo8aWJ+YemA3B
# DATA YeJUFe0mT7d392BXoKuhH9EHnVO3u9MxxRdZY0yYq72GkfRHaqNPnYSOeTEbwCHuTRv6xoK4fF7VdSgAz36gWm/Mpt2YKqu0sn4x
# DATA ogTHVFmD4/xr6feB9b6zutpcXfWiDaiuxvQHYImIx2yZ5risrpW+aUU7zOeLv+gUukTNL92wfc5sf7mrqtPfF3bF4Yt8ouTQApyH
# DATA iz+bdXog042mHUr+ClAhnf6Q7A7Gpxhufg6L59yuUAtZ0LU4KqAm+C4zUbM6GwwQnL42SffXl7/fWf7B6vK328sH57fqt+5eqG+8
# DATA iN5S+ZRE3t4oJ2Z91J+i9N6zOP8JzYO3MSe5+hAjjUTO5/ZpZ4wCCt2JQEBZf7i3+b0NNDOom5e6O4HTUPpoc3f9vccbj1AO65+q
# DATA +yQ+frz5ZHOPnuavxmBLgqcbHz/d3KGno2H7hLKH2SpMPi87d+y+YpJn2N7NnZHhp8PRy6HWCyS6piWC5TgFdEbVTg8Tp9Ois2uW
# DATA 4sZtLEAYbKtZ3SsBn7Wnk87RUb+ry8hlXU3ut6gJ+OPbq6vvrn372zfv3H739uq3v72mby1YCnsQKTRvdJtDdHlNuBdq787gBluY
# DATA RQTn4uMzlM0iI2vD7p22dTEaRDoc0fM0a8zGYyULW3wwXZ+5oWxtt3c2dhX1VWv5aP0T+OejjY3vwr9Ptrf2PoQ/PtlY35GXlbKF
# DATA KlRrowk4aGPzie0W+Qx1JnDoED3gIOgRcAFsSJpuzehtP++ZejSaP36WHObdEUATmILyGDA0O+24fZjJfb0lDw7kbrWPsUNmd1sD
# DATA hd/49lb7w+3Hj6D+syLRZ+AeWv1e0HEFvtZjrba5wQEsev7S0hFLoMiibmgU5WSF1Za4It/PJyPFQDvDIoEYWTywDCwiSUUj2Xh1
# DATA 0pkV6DXf7VLalVP1O6EGEj7gDeeCC5v5Qctv1Bw4NZtrvu8MzzPuKUthNPm4iEdV4cKYQhVO29TsMp0z5/6kt8g1uUc8fzN/yXb0
# DATA 3NKkQ6V239yzMDrJ0Ww6w6Uagk2uSNDp1uqV5PU6tlWtBQ+6XbGHnhXgpURJm5RAk/xALe49JS9P1bWeunjaOUtUq0PiBZ0BIkAk
# DATA xRgEfk07OsfoirrksOJzy7aa7Cmtt7hOcW9o+zpcYK2cQeeBXqWUd8bSIH6srTE3FbFbXru5fGtt7+at5p1vq//7fgCokXJPH8Nq
# DATA vgcxo6o9JuHOu11NOJpmYsFjAlnYJtDHYWewC3wdgZFAXMWsmeDUVUN+n2UB5FcqzHjgf21Gokgho3SmMc5F2udeuzNNAzFtX79d
# DATA J0Bpf+7EtyKXXx8BVGwL/CyV2YJmgpi2wD2+xqWyZFmt6YsBhIPirI3+lDwEipNOb/QSwkULMQxbzWXI9xg0O93RoCnOAotcqHVl
# DATA eCLSPgtnBv2dkrowuVBdBxxDEGbN9pq8HPDnM7VwoHeqiaFoTZ8d4FP9BEvKoXrFi8IWdSEmdN806+P59INZvPuCVnhz6X1dC/n8
# DATA 0SgzP3NIJMyyWqNt+mbVkK7KUeTms7PmtqB76p4GuoZkLpo59PFbKNuo2z6VgF+3bi7S56e6r0Yf64iqUkzlaB71J4qqk5xTMbqk
# DATA k48SDRFOUWAqCJYq3rOtURJuYanZlfmDhNTvwOCUa7WtLCucoNrqvSYeWQOxO4U6VWMCqj/3l9cO/H1SeW1Yu1u/exvuDaq5bJGF
# DATA kUHXpMbV+r5OUpyAmQh2BOmMB/lxp3sW8ZTlCQyXJ8UqcN9hpOjsMLy+1Q1nM/51mK2Lb2Jgmxn28h6P5pvJQ7M0iRKK1GaZoopS
# DATA e60l+Qs1hpcnOdV/ipob5MAdQMQClyiQYPhCjvdHokT9fNBDKdO5stmDE5IVl3IgNdWjtfyyHmNgZZzrwBBFxuOmXjkkid/oeSEr
# DATA gt5m4HMJUo1+i+Dg/n0bJx8vrQbpOsq+1zGLzDXJoUy9skhgtrN1q8npHw+RHZ0XamZpJ7iqjcLJRVqQDwvil5nDE2XiCFV6ITcU
# DATA cDzbw+hHB0i0dLdsEJImP21otNYZ952rtyaT6rnW6tZQ+wRRhhBtgWbmlcOzZb13MDbDoQkgkpmgsc5RDoYxayaQqC/W9Ckd8o2V
# DATA VCrkBT4GDUUti9qDbeIxNA6RXPcQjpaOtylQz4zyIth30LIDKbjJlgFzaXn06OioyIWafLWerJEXhFupRhubO1ffoRpbWnNIPxFd
# DATA 6Y9QuDNvqHqXsaGMG0cAwlcEIbqf4i83S6PzAjc3fhEGREBBq8JBiB7IebEYVcXpZ+cDjcmqLnNoiMYVukfaQP2wkyCUYaLu3f1R
# DATA L/XiCcHFmLFY97k3B2F8aqhyyghAzjcTlff70YyMJTmLYtQ0hjQWCOoGfTB5I71gzHwIvqS1WD+yezQX+u4CPzI/kyqWwHhqXBK3
# DATA z4dKKP7UZ4XOhEA3RTUPYrWUqVO0C6QeNq2R5fyi3mtB9+KVbmAVfAcFpXcOxinWaaBLv4M3zv5Ny9SyxjI458E19WnljdukPlw4
# DATA FAOLaJC42dBz7McgPfIJnU3Hs2lZPssyezJ5w5guozYA1uAQbMmqnsMReNNAbWlJonKncUXXRoMX2vBnyjK4BmEmFwzvhw7fGsWr
# DATA nvjIG/0j8b0cFDoaD89q4q3iBVB/tohKVY1L3eATsBOcwUXGmQAdQVc0uieqQzVBZEXXeDu1wFeCxk9P2sbbQUq+opjDkcD+Ltxt
# DATA CHX34bPdvfb608323vZ3N7aAuO7oxK3oA0Xm4cQkZNQq4pZT1ZP1ne+/t77Vfra7sbO1/gTVL1pn2ukp4UnVYFx6RDJKI8bHq3u6
# DATA vrv70fbOI1md/gT6JCbHOBXwT8MyQEIzPAP7soJFzbFg9YT+U97pmqa1C7bKI38FmQDi2NtUEfEFvPoXGERsFWBRxtVnUWKZPgFc
# DATA D8ue99O+J2nIywhsQyv/tFrawZu+aGOFVvCh+rP5amD6nMrbGxWeF6inJ7P8WqavxuqKCfreLTYx9g9Zb7vo/0CgzNXJUlmwsLBv
# DATA RVbNprCNikjOcecMDLV1qdp1rS+RyeGHVt+pXaf1nUzdLeBa5lt9KVTEXV2S8cSDuu6TkP0PAjRpU5mUvzQGnb606EKmymxh3iso
# DATA AU4lYaCRpb/XPzrKEfOMbgT3sNGRmjPgJUri9bgx+tib5PXcFTwWPPepnnz1UP8pY2ua0eEK0G5tx3WH4cYhan/vegIOHKWu31gd
# DATA birbZe+A+wIFhDDkHcwnlcxzFHd7qHWP2obCJJqmNb0oZdASRtqyZToRKfUeJg3/UE9wo2KO1qa/cy+0Ug/sSkcsKDSTcytkXIB0
# DATA 2OmdqYfqBosBprP963pBrlO2p5mGmIDiWrdLuTq6SjyhT+d8Boo6xbanBTdP3c8uUtlFVN6gVyCTDcoNoqpoGsO/TeRjeDLVNY+G
# DATA PZ3kqgfHJ1NjN5ccUd3XSXhuJDto+UjsMrhRPL3JWVsJPX5ARvpIrZ56bqICyTBPZDA8Om6cv4mwOVOEFcZMTp3pQ+lajMb86Yk6
# DATA JNC17+BOT9QHwObQvnAGCmu/Ww9hgw7KxwsBZaIzLH2AYp61w6DCPkClKC+4fkDTiL9sbhyEyeB1lxc1JAZgA6UkS0wmDu5pM3aE
# DATA LJbTdQv7WE1rrUttBNIxeqkrdbfyJKgS4YEOq6XIQTVMy9y9GW/tm8m69U0C+4qSfwcjxW5Zx5QYYBbyQEdHYgAtGXb7gImNoOHJ
# DATA oRJQe4MzugM2og058dlvPsXxadbXXs29+HUV8yo/yg95vKTNhtjnPuzvSQ7nb2zO+XRk5yMa3A9b3VhBbPr1cEyUZHPxruuq7Zmp
# DATA rDzmMjefdevbvmJDiq2YYSPZ0fzawZqK7b0SJqkHwGf8IMouWRaOsEfBvSMMjpWhzOKoqVJuuPvh+s07d3efPdlFvxbK88VhEI3i
# DATA pKNe1sYezOtJ/qrXP4bjiWqeBJnHmJJEqt/PhymZg1ACRn28uLkdD0aHtfQGk/4sc3koUeQeczGepuu8ha4fAKuTnFEWMs+pmHZr
# DATA c8rQQyhguY6/FnMZXWeCOmsyf91LxHSjXqnApmfqMVjfWfRiPqUkPzqmox4eqjQain6lKPQwphnlIXCoTf1Q8HuR4oLsRL8pacW9
# DATA Si3UEmkOFm0Ary7LcHXRwe3oOacmraOmvbWmbuixRlBKC8PDpe+X1h3aysTrsu4o8WSZwNlicd2xnpyhmaA0Cjz8QN+ElvkmVPW1
# DATA juqOBnTDTltDLbl7B4RHd1ZXhfygg7PtZDeTtf/vR//bHfADpPumsSlG7nQmbwtH1c6Nbp0XdHrJu4iITEX34T/e3d56hFjUpVcV
# DATA IjhXu3GYp4bIYA4LkipRvgS9DXnpNYSZSxAAbF5JwwBzqqpocTiUajYrD6Rd+58h3tTPE/L1x3++e2t19aYb/7m2tnbr1h/iP3+/
# DATA 8Z/bL4fJaKiE6SkiOvXy5HjWmfQStFfcSz7N8zFGOcEBUzwEIRXQL+XM+kC9UAcSikcjQfGGxzm2RAgnPyFYBhOXqY7icKR/9Mec
# DATA ge/NI0NPBvkr+2M27Q/Mr2nHxHrahDcmjjQ/HQOpWFraAxfDROc8BD0xYd/hbKVLO9vbe1pTT8ipptwywugZbJJs6dHG++vPHu+1
# DATA tz/a2thp85fpymg8tR+lS8+2Nr0aCyRKPf63rIGGhsHKlh5ub+3tbD9uP93ZBiRBt7bZ0csVme6u0fNrhCWajKDHu5t7G1etpSCB
# DATA /cn6x234vP3eJ3sbu+DNaCNczEt4rmRfHHt7b+NjnJg03X827E8Plh4JMcxq63HPshoKF2NpHe6SrWE+fTmafAqMvcGuPD3A9Z/o
# DATA CVp6Dz2qWqdKCOmj5ZnLLe1zlsCDJWB2LXXTgwR3Sxuv8u4u+Au2zGHig5RUrfgK9koRXY0Hu0S+kNhNYDEtJaws7W8Smu3B0kcd
# DATA YFLvnUU6puZCr8XG+5sfw+zs25nYgpnAIMWD55BydgApNvQjxQUPYSmeD6U0S0APPZpEUwK2ftFKhTHsBogYbtYojL5yoEXJicDN
# DATA akXfIY/mUC049VxFtzMGX882yab0sCJpKLWO/5VJq7Q0zwvuRIEYl0xDSxr9cdspiXmx+t2ptM/Y0Au4gfZfDXKEt1lNEGccX/SL
# DATA Nq5Pt1NM3cczTLyJNw3/ViOB/dYTLtbl0NjNp1CPmr9hPpUuOaljpgThidrKTKY9taRg9FOVqMEUJ4h4o2b9cNLvqQtjPcFYUXza
# DATA WjWh6ISZqacCf7NsDF+jRQkvkeDJYCrNkh8m5zdvXjimXX7zILl7W9sM4cpQG2da+d2nXKJGNB7Df+7euXPrjr2zUi1VM6Z1zsCO
# DATA sLRrYebhQkfWbn5L96Ta56vRBK+v+todcPo6pDzFh9AbXdki/XmEZIU/0Z6ZndP+AD2T++O7GFSZNlPyQrBAov1x6to5j9Jz+vAi
# DATA KWC/JudY/ALcyCHUlcV4ci1vJbW03z9CBcA5agPgekW6BBkpKkYlllQPkFJyJaYJlMn5pU6WbvycYFXtZootLwZm2CJmnReZR6JT
# DATA wnWACRJOzLQ7TnpY5bmt3vQa8QNsq7LffG6OFO0kH4w+nK9z5OcXyfn5EvjqqHpOCcdWPcFxYrE2s4p7ydGgo+58THTuJRcXSwnm
# DATA SOfrB1RDnylpATSZJ6ORvpqoW8doAm52y2ur6qoKhv4z7vc99ZVewuuD0XV+rJ52pwZcmyanNxmN1fNz2iugmxYzcp6c27U/7Yzh
# DATA ilXnE5VdqN7aiu1X/9aO2bw95ym/kF3I0XmlX5zkvbrObdzVxnwKrwBx0FRymk87yeA2eoMqwvvi7nK/e6rOuPrPi7s0S6rHw97y
# DATA MO8fnxyOJssFTAp4pMuHnR7YNPHZRE16rp/AcNShUlM8JveQm3fuXLZxR+8ynOQdtZiYdHHcgdQ/y9PRaPmwf0xsZln7n2BibbVW
# DATA 0BfVgPrg1JlbWiO7N44oML9kd+i3c/bHAjvhyit1zrTkQnZe/R/IGQbnsgt6V6MmY+YATGCJvbd16GYAUZIqSt1WQujWxsO9ze0t
# DATA iuFj/1yHdNtK0IHpNkHQmIfgx6s4a69/DB8KdQJ0Br2mQK3glo8BbQEdRJhlcMRTwkmKclwBgpzicJSfdA96OO2pDUcdhfLxbN0O
# DATA T8ET9bz3TopZn6NZRJ3OQiE9E/umtwEsbXkKTsdjkG0dmmzbWC/0zMChkuxLiVeR5WPQIac2oG2J4YmTvlrtFvMyePln3oTYletL
# DATA 11ppJ5NIzaVtc35ygGpQFek2vImjFGkF29hoU21ziisZumH93HAGtGafPzeY/w2+AXA3GlS8wd5+Xjor7396GKvIbMjkt4U2PdS1
# DATA 8Ywx6zmcIBAkldrspQf7zbWbepW1JEfMmKi0kdaMUEdJwJFlqVkcGFlEOGXg5A6PphQ/ShAe+AHNbw4PkM9pyd0VcXVNDeoQBs9j
# DATA VpuyaovUrUh86PP3HQJL0ratzpDkBFzyRNVN1ekz2hkWHU1DakdpL0dvwpBdPyfM/ljHUTxnvg8iDU6Z0ZDq4Sx38b9H+N+ULzGi
# DATA /Sz8oqIspzcENvqyP+yNXtYARoL/Nh7368hEembUqpcU0dMdjCAIDj3u1ageKt52OEJJCnQxgMmS8IlPupOOIupFw9xOrrby0QWr
# DATA qm6hFb/aqouToCZpa5SMXoKnO2mf+uDIhfdhsIGqGyN5aukrdaH4XR+wUgGQs3JSCpwKb0pSI/mki80PegvZpY1FBIgw0Wfj40kH
# DATA z1JC+ax4TOhAAI5iGgCJDjk6CU0L2rGJzqHXkEjWZbux5kJyQmqdhBzNhYh7adH2uUB5oXrVWoDgBT106yYJt0KmlHVl4emik46R
# DATA 7nQo5ixWinLutxB84CKNk7XoQslG1SxdrUWeI/hz7c4p9UFTAYkzznoF9rQFrFXjR4zRSlWuw/JitJMfzQg7JeHy+nbZq6NqcjTp
# DATA oIOwVlM2Tj8F1eAYLL8tbIpcgRFy4aj/qpU2cC8ux/DWPRjYo56Ff4W6PfhXaI3GTPoW89b49JoO0kw4JQxKhS1jsdYRM21w5pzA
# DATA UUGBXpzZ1HznywuFzl5sS+gMvQAPzKk+7VURgffQGHQFpaZd1q/7Zqx6CBoa1GQ3Xp70lQyaqmcuQoZ6UJqAnAYd+Hvr57Rtgtcc
# DATA GOgVQZfwyNdAx2og2LVnagzX8HqgJLFc/ZpTHiPy/yhZHa3evFk1P8+GEAqUPHv/o0Ssl65Xhh5SQzovrjCDqusiA3HpQtQNn/zD
# DATA 08Zue3N3Z+ODmv5K9xVHIx+WDNj/LhzjG4yTjvhXrRNGKZtCke2UoacKKHYpC7E/3eTx6EwvzICxiq/d9BIVl9VR00HQrv+VexdT
# DATA 3xTdDugfcUJQGEz3V5e/DZq+Oxcrils9B1cCqiurpMAw49wTTGYyG57y7JCjUhEjpI4uyoNFIC5BNWqqzE6gkny8k6Tcz8xPfFZT
# DATA x5pSGQADmo116r7Ympd/DRlpFvgKfcTspMeB7Gy1ywAn181dzr5oWxyqj6vORHyRZB1OB8POVZ7+r2AEpaOIe8V5G4L35Ftac5mw
# DATA hI15Jtk1WQvYUnAlHmjMg+BTdDp6kTtITlflUAyb3rTE4HKmClZ6Bt44wlChft38WgwVSEF5mnyLxf98HNgM1OFKhleY9VR3orZe
# DATA 0yqK/98bk/bfIft6ANzrEuw7PknzmKrw2lIsDsHeHO3jc5/jP6RmnrtMnxt32f1TXAo2QdWAT3aWj9aX3280Vw7eyTTjr1kGWvtO
# DATA s25/Zd/JfI7qrwr2cu4chZNTyXH9naSpAzYGGlUXRw/oE4kQ9qNrLaYtcOcmCgK2E/R0pGpuHmg0iTp4zeIX3ulffDSH+WAE4VrT
# DATA kerIaHqC4V6o45AhZormgggXX8/UQuqqq7gJPIuQX4dx3KjtRxjbgZgZFL/2IV2uZXbgXpNaVJl0OkJeODxLDStS/80Eyi96N8iD
# DATA O5f54jCYF/Eo3Pzic7i7x2kZDkAHu35ljNeM2xmH2VlxmZDGF0gn86SrsPqSqZorfbjYIeiJIm/Y5lygq1dwSppLl+6RN8dH6f65
# DATA mrmLyxIlNoKbOwhaukuMnVHJecGFtJtxoSRxert74lZkllkCG+Sd4WzcHmOmakIw1g76ztmFd9rLysnDR0H7pEDqHBajwUxNLwHh
# DATA NBrsXUA6n2lRwbSPNEPiHuFXTZjm6cmFQJbqqo2AmcERSurGBGJvipxyA7LEAIYL+HlQEbCK2KUtW1tj4DFvnmfI/7s1mr4PHoaR
# DATA EKIAJooB8JDfP976bg3aMbx+DoEOpoCFLDULpp8XEg4KZSwTkG9nBk8H6M0mdjFlD02vWNhYjVmZnK4bcUPHxtbC1jCaTnaJwuuc
# DATA SszcfG/v4yyLN+tX4chQjzZ33DmNV0K4H15FtUAac2qC6dIPkErByNbkUxauXK/BLLv0uiLnlYsTW2E+rjC13llFMG86qwSr4nXI
# DATA ObDBAY/wgXhKL2yAE3Ztbz3+xE/ZZX9vvQcJthz6VHFufCDtqkxfk8OYrpcPL3yDpxY5C/xnOKpl1fJ36YqLo5BEd/6iuyOClbnY
# DATA jvCInUDjN5J3jXxLHNx29laAotnCzT+UO9HAsXs94IXCq0UPYyjUbXl6tPwtC7DMm6t70h/0JrxpeP9VchbLkiUHCcUx7gJ7Duhm
# DATA rC+B3jsFHp8JtY8xHop/O0hxwDvgIQJtBW+l2wc3kgHwqfEBLgsbdGZ1T02kuhicOctaRNbVDEZzVOxZw83sGkwifiFnkb7iq/bR
# DATA CGRkfTEvmHlH2pzkBkYAfzuLrUv44oESZHwkc9RSMGhgiWWBsK0uY1Qw3N+aFZy8QW630ChZi204cGCPbzg+Uw4xRXf3FcJ3y3W4
# DATA 5NrdW9+6beFo4LNA3PdpGXRu3OlPihp4WRQxOHfhHMKgcHWNATZE34xwWzI8HFWxwE4UmE9k5SVHLMRD8LWvBOoHkHIO4GIA6Wcw
# DATA lHM36zn5T48OIcdQG4feBkeyFv7pHHEJDzfFlMIIEbfIrhCj8B2P1SPeFGiqJ9G/Bn9P2pCe0e5XtJeb51XNkqA/UMNQO5E9notk
# DATA eRm/puy6DBX0ktLPgKbc2X54qEUnGlYyDnalxU3KnEn2NvmSEC8dYwNtWvQmwhZ3sH+oRIKfwWZ1XVC1igJr0Yl+DzKDojftdE/a
# DATA jHssRoTqWVjzq8zvDlXHtVfOcLh3uF30kM/ixpZ0nzypD/YtiuZq/e7Ni9TvdvW242Hrb7xFfwsLTsqVLuIyULUrZOhP1R/cKu0J
# DATA FIkgGhgKY2S36lqjOElDac7o7BwSRzU4VI1FtWfDvomPDEAt9FJxB3RAaq8pdWCUnKUUc6NMVyJKoUOj6jIVlU6OEOulWFUhI4N1
# DATA J0gntXgHdYdqwOexejwmtxJ2wSz2mzcRP3A/9WLTDjvFyfMh++4ky/ns+RDR6RxaChuRqgEVHWJ4g3wCENl5N0nNZjVlYFxUAjQD
# DATA WSQ/MY0lOrEASgG3mpapb/9OU2PLOhsCkbHQIgERZ6w85M9t1eoV0TIqBP/VhUCRUfRfcYDMeDbsTmcEU9E96UyKVnrvj354/0Et
# DATA S73awMQyzYsx+Axiq6p6qMMrBa3kmOwAI6ucmyq4TNWwGMP04VDYTuKfeu7GATi8Ysl57pMuyqT6wFm2bzKe779BLQZhmsHvf+/8
# DATA XrR+6PBoAjJXB/ISwoDuQ1olVGroZ6Ziio9g8F5+Vvg3zdJt4m0VPuiWxF1yp7EPIPE5Q6fUtWFQrPBLPCn8tyXd1G08VS11qvh9
# DATA ncmXA7BgmzMuA/upH9KGfmabKdL+miaFs6OXbR3NhihSy8RA6ra79BRcs/we+D1FixyZ6JES0N+Xmy+QfygZHEbwL8NvBu3QfYZ/
# DATA l+G6CySceqeO2LS0KHplYlkNjqsTF8SmlQY17OUwi2JEdGU66aPDHLy9j295czVdOFacDyx2ADuQBkUqHfj0HbBFys/xnfwMiuC6
# DATA 46f7To0+1CmVbyU3K5TjZsz69uLUmMUrXNMLXMEMYZ2J8VQ7DHusxsOAJWHGQQPVzcS5ieEkxB7A4QJJL6qQzWAzxlFxMCiZOW+j
# DATA c+rE7Rb1Qz3HSGTtnKp6BLM2wVXSfBEXJrjM44nRIrqU+DrjPnmCNL864Xc6gViXXttWHhNuzal1SketFUGpUC72Ua7Vgn0woyAY
# DATA I0yYxgHdGRmOSOphKg6DqOM42pAQhYDXj6MNAUA5C/pGOPZDsTVSGi+KuRHgMfTnJXprvXJXOkNAjcPoKMS3wMu67lDKtpOn6Fqg
# DATA UzzlXoCMXtp9t3iAjC8Ff3ILQcBmDQxsojyN74SjsRhn5ILvuUnor4VrBqyerXCeJVUka4J5TpwxOKo5uTwOwGSNmqJUd7qQzkhh
# DATA eokq60hB0FQGeuc5W1ivlAUVJcN9dBBlY4jlesNmSTZkkkRbiZcCYCeVcCOPELR7z3ZoROhq6VK0zlqs0rTy+CP3KBHM3O1u+sjA
# DATA P3yWxSHCbtKJvyTd+b3NW+kWkEtscmAin6CLd9FVMolWtCyFvYxPnUuZELjjHthqmWyAw8Rw5G0vT71I1thCcx3hdahD5k9HLwA2
# DATA x2h+CatLPOCgXIfPS4iIOjjF6IvvmLAvW66CUzAb7AH0FRhvljmKFxeo3/bVaGj607x0U5i2YYtRn1uJhE/grJtcTNqOA3EIp0RL
# DATA Q95ga/McBLOsUtbiyEDOS8W+3uw0InaUGY6WKeC7FZ2BttcXSLppqMIKZ0j7p3gL6YGGiLXU4h1/V+qx4HAdHXsndiRmnvAwjV0n
# DATA Hl9D5qJN0jS0bf9raYn/U4mnQTr3InmUXsIbYW5tobeCE/uXlfv7ggONYUlmwK1gEmJojd6eDda1Frj6sC9HzNOnzCEpyxbCffT2
# DATA +EPPNUrscs0KaLZX8LvKTW5U5zRejb1Y+HRv0BmW0jxNFOuC1i1AMJd0JIyfXlGojQNRkBsKmnQMK8bKB4ItG1Mmo3EfdUuAjtMA
# DATA vQlivdXwp4aBbPRkajCwSyshJ6iV65IulnHHQggiP1t2vAKXwSuwAdDHKfl+NFz0T+n0l3AnjI/qPJcO8H3THnzlHiUM5eLDuvCf
# DATA tf7Y5qpdRlwEQrVQP9DwMyZu0h8HLigxtU2Z74mtDWVM3Q/wkYHYjGsQxg4m6zH8iVoGKiES6TYomC+bNy24Cmq0bDs74mU5748v
# DATA GhDTthSmI3dIOhavJ7dXv31XDtlw5qPUIB49HxqUo6ejgpGOMEJeNZQsH1UjHbn9koQ2xEPxJ0xRtbseLop2ygISP6mIQqx9p4mB
# DATA iD9kSIUs8WFUbFCIWvWLJGQAE4kwcvv2LQ5fTFhhmlyfdJe7HVWFGq5X27Iqft2h3GCQU7T5RWfS7+Bq1OaGUKptwl3leblI3P5U
# DATA 8ayj1CBAYPIqtu9SWtvKkaiVCruPuX/bdi/BKdL3Jd7u+qV/1XLIR6rWJeVQbKBN2flaHQ1DOsW836SdsMjmIFAIoBDzjpPTw1bL
# DATA Ww4nGZhs1j2E/iQ4yvR+1EMIz5fkztgRp6IwiLJoQHSzYor7VAkeoTB7QkVPIwwWnF5OOxPgo+CJTPQDuT3yBbPHmrCzfDVEcaIm
# DATA uUux24e5gaJOLyHEHilxAZok3lhlKKL+qG2oAxuH/YB8AYPzfQSoHPFCRIoT7ic4q9wTeJ+JnLDwWVRw9UUUgJxLfOGkzBB3kg/G
# DATA jqHScXWwGnPdey5fdnGp0XvXQhJFcHw+/AogHIEYQOFgl12vBkFUnUH1NQ0uWsElYBKd2rLYweGlKpnmBW9b1NkF1jjapvBicaTR
# DATA UiFvaenfesiXUkgdjLomJJwRKI+6w+mADLfqZZtdDXX78CwNXXJMUZMlKXQ6NGXY8/Dhzsb6nnY03Hn00c48J0RQk9/VanLX2d1z
# DATA GrTt/749Bl33zcu6DsKUAba5njnpZ4br1DjCFZR+lfQc5qu98bEtfgYOQvFodwigBxuUM21xJU6b3O61i33heojop1HT3xXi88oh
# DATA PjiKRB8cETVbNLGlPgTyGCLjXVHqWiqK9bgyMvMGfCjlLnXVMGEPNGWK4lOQTS1mX2lRtsYIQOKlvGy0j2eVe82V7TZLFfptoc2R
# DATA 2jVjPloKXvnX18u4QF1C5cpms62RdCgL1ayhmHHPuuR/2lfENvSic9BW2vXqyzvc+v01zsJJKztPvo/OPQ2ytx8MbRSqlc0QYKdS
# DATA 3w6yqB0bP67bRDWLGwj9zdrzDegyFYXvbVCtG7FuvzH+NG/zVG+gij1SNZGVe+ENJ7F8IssnM9KLMtbv78qS+XbD5goblhFS6oUR
# DATA mK5GnrknqF4qi94b1lJCo+5OB0iZ+4VGoVpWAh0qF+fjVAvhTICepelVDqrUe4HTawN0m5/mZ0VNcsgYxygNHowMs6OaHy6rexUk
# DATA fHIbt4Ewqge1ebq6utehaJ4mm8dlcopqtKVI+iXGDCzJfSOzijUQZV3f6Gv4q7Gxtb2xtVdPzK+9jSdP9z4xDzY+3tzdq0poVE4q
# DATA 6QB4ljdaQEXuKRLWOE8QCpZJ2aATerkUlIHXAP1LR49KFl43aAekoycGYE++hK2uQBdQ8wVydhCDj9K/A0xSaQGg4kEoPgqz3isp
# DATA 084BJiHJlObST6uKtVIqWJvt1UsEa/w7X/RHs6IdcTePXnJkVDoqVeOlzOSgQu/cQIXaRcFAd9l4maFImJz4S+1+gXU7r6yzDK5z
# DATA SRvWuwUBSRPtVkLfOLWDoimQ1Tw/GhdtG5KLGczUJa3BRBhOB6e7HKPbXZk3hHkEAofWieCWXE+ioRhAoQ4CCwJW48Z1lwOZLbBj
# DATA BfbBCENzzikGFWv10YRkvJIFCgr7p/31KF+PNQ8GiCJ+ZLazh3x9gV9bHEjFqcKPgI7MPW6qdhvmod12T1XJx84qCXzvczaTNo35
# DATA rihO6Pw09S4TNvZmIsHP3PPWdIehXtuj0hRn5CLoJKnojDLuKrwzLJkP9Sa/qghBuKnSMTcSyB2wXG/NBbsN7uruNdZoxRH4sYER
# DATA RjG4Id5ylQkbF5ZOqi2vIgxfdtGXYOWkacrDiLwkjfKjMsBVX12thr+PlKR8gJXC47wFj1C6RXdcyacSK8nJC4cp4K6UHA7fe4nG
# DATA CDrWyY6GYgwNGvcdj19xEIQq0PqLlI9jb5nOO+pBwP90mb1S6TvgMWlduD2bH6hUwriK/lQ0YnCcDiq6vcyNVhZBwrI8Jk+eMGnc
# DATA auXH6i7mfwqJ3eKF+0NUYgcfVDUQKGTKBupEIOlUb1Q2lu8NM7Np9OKWWYLwGo7cn7JuE6Hev3kTU4BzLm4hAZSF9zhQRSBDNsvz
# DATA lqU7LM14eUQiXZbbSsKKk2Qsg/3wSyELuRJBgBLCLvxWpA6H5PfF29Myct6Jj/N6YvKZU8jZAo3B1cc9XXzoXO/8cHmxEPmIun1w
# DATA /ILpu0od2TztyXwNylvRokR0GHrnNxxZukSEDj2xszd0B3PnjjGX9lcPvHSBjpcyQkxiS8iTVk2FVgEc3zK6nfAULrhjPTJqcTsq
# DATA b0ZxZFbf5gPo4Uf9VxB6oHq8TIsqoDZejADiH9RyK2irnCg2XiSd7mRUWATticUND+6zX8MdUzd76RvwlfsG8yEsXY6xbFFrl2Pd
# DATA 8nAzoKIycGRpB2LYo7gFKLKTSBKIO1PuU+A6CJsmhL0W28DMGzUO8ZEubo0GEE1pL0Pm0KE2RfIn7zyYO2spE0AT+5zjESeBl1I7
# DATA +ATSJJoX1KoyWNvc6v2RiKs9Bjk4dIj1ZZVkrLkIZdVej1dOxycrq7bjiVmCghKHtxwN1bvhus649XgwSQUmWbS8dZi83G0Xn2dz
# DATA thwKuN5GE+jfpXReu18sSLjf3iYu1fzag+mvQuUg5qOXlc1NuV/+AprfkvNPt5q3ffDnqd1KNAIkhgd72gOQxdAALGKUKQdZJtR1
# DATA 5fNUsTdR5Cy7mHkbS2YVCfiEqWKBrM+c6Pkbf/jfv+L/oZcWnPOvKPfz3PzPa6s3767e8fI/r9589/Yf8j9/Hf/zkzLr38X0cvmZ
# DATA u6BqKaLZmk86BSRiNj+np4NL5m2uJ09nk/wp4F+UpHHOu0qcKqKpm8/M45m6Xiiy+HB9b/3x9gftp+t7H2pRyyrcrUk2NWejrUSv
# DATA zmB0TD6E4Cqm69A5i29ywmKZt/jJ+tbm+xu7ezaxMTiq4iswoT5ep6d36RFGjulUx3dvh2mRIRmCqB3NrptbH5hv1Hv3hf7w7u1I
# DATA 50ypRxtPcRq+tbS7p3rU3lp/go6cDZPOhBju0h9vP9vZWn8cKbAscl9xYbzURKoit8SdjYcbm0/3TAFb02Gn++lszJVsP37U3t17
# DATA 9h5g0qT3r/VGuMlwAz24D/9NBp3hcet6Prz+4D6md0QolHzauo4QeeopBnk94BiG+yv08/5YP4HLj/Vwvb8yfnB/BauHCIXNRxtb
# DATA e5vvb27sUPhLd3Q67oOkgNBGGtcIYY1uv3vx/Ptqa3y48XGk7BFiYt+9TWX2tr+7sVVa6tZNKrXx8d7G1u7m9tYuglg0oFcYsdIt
# DATA CsroSf8UL47x3+mrKT9GwThtvOLyL/NDdVT7R0rYSi/U7u8OOkWR7KrJpguzvTsbvXahQ6TaIYyaD6E2Fz6tGjqNlZOmN+mjZ08f
# DATA bz6EjfjHu9tb7e9ufOLYcOJAaS5IGvcdZoIQGZtR257QFxF+2uHZNHADYaC6KPyiF761AB5bWwCy6YyOEvmJLzQw8ke5eLqTd2cY
# DATA 7kDrFPHkCOZxc+t76483H+EsqrstUlb8Rk8PkjgPTdAL9rdZsDMn9wHE6DPmoPq19i1U16TPn2PYE76o6Nizrd319zfa67u7G3tI
# DATA gtPMwTaWhF5mkILrVxziGC7thDl5TaMdamQCA3oM8AR3fKCguVmgD2RCaDzo38Z80FBlFNYIXsAknFPISaORXlCk22QqgKYa8ZSS
# DATA Xjdq32kqVvvD8WT4w87s1Q+Hs8EPFb3YX1Pd+uFgPMU/MlXoeaNxI/sO9wpu243N8Ep2xL1woaAzE4ZXzI6O+q/U9n0J1ySt0bBE
# DATA KLvCikYwI9u9Ed46Lr3vnGXlvfcguXnn1gJH4NH2k/XNrVg+HkPMsMbGBPK9j3F91GrRYe/3hh31U5/9TtHt99VvnqgyCLfLnFDd
# DATA PXlGJUYa53Sn4VYlL+c9q7aEZE131y70G9wlitVJm0t56BhMNpS1pFunPGikWZZdduKjNBpUtQEureOD9RYAz/UmhzuwqamhdtqJ
# DATA kyy3bF9TSL/d1v+jA6DDdBwrYWmqyCa8ALvvlMRfeNY/VFNZoMYC1O2vbq+uzmHZOEG7nzx5vLn1XddDNI5PXo0lPqcxuSjrWw+V
# DATA eL294zZaGxXkSAkqD8TMI8tLeZNRR71K5PUqRPVFZuujnU30yyoZgp23lpg34T9aYNThm88mdmZre6+tPtx4qPrxyaU7gt4SV4d2
# DATA X7iHqr5nj9d38LpTis7eJrsTURQMKcC2Y0kUJO2xqungcJujzVGYN+QRP8iCZLD2LMfVwu3Tzqe5xcS3EP6ILXbnjtNt+2f5sUKK
# DATA ZlsNyBo2imMVTdkBx+bQ7SGNGzpROqVoBWvTpFj4b/rt+QZOSn2bcGKF3dAddujEpI65XW088ZxYlbqq3rSPei1qMdDk24FEnKrL
# DATA kPi5kQgcvzk+obGwoh+Vyn0wKlK6VBk05k5KpfdZZdSY3RXyBPAG8HMblB8c4SpFyYJb3uxoRjMCn0E7LcRegtfvbW6tKxIEL2PW
# DATA 1bbIiYDNZSI7gZLd8s5pBIHXBBtSiQVzFGgQXEG87CM3ktA+n5d9wKdrqN95vPlkcy/MN8C9Lcs40Dma5pO5o4vlJUBHddvn/nBU
# DATA 94Ygf59C0Eh7SCC9NWzVfGV+0Ufmp/mmQrjC8T/8cH3rg41HYaqDkmhYh8Q0vU1sMho7DgZaGLhmhIGmG2rp2ruFUTa+oauP+1I1
# DATA /SDirDdveB+J3dIg+x6KsftrTQ+xU2cvsG3ABRArN3QnFmFbSRWiVBBbiomulZG8WtFyRUmqDGT/MsIULbHt3KUDawOaE8ne/VbY
# DATA X0X+F9FuNj8mqIQ+X876O3d7hDZeeYTd+RZvIuyUzlnAN6NcnNcEtGxaJ1+LqffGnTMoA9yKoMuEyt+JqA10+dUJdBa51xNl4zqf
# DATA bO7ubm59EN7une4ygFhL99tXNVokk+cTQkB3UWVMfmfdLGj94HfA4rAhCR+hUyGznoULuKDolAYRXyB0DD8F/jeHy2lNgDMnj9S/
# DATA EqVcFZ90BpisFdrYF2DJBkudcYkAmwRt3WCgIqfbGn/P5zLNX3QGaVYBYWqraRyOemd1rOrhCF8TqCkmVfGKNdwkK4rbvoWhA3/j
# DATA sfAo2tB9v20vY+V4UoMPCS6VPnsLfZl0wF0IKja6L6nojqurd8+G086rqJZa8WE1jZdXWEf6GNGMoWKs8zJj5AbnCC96NqXgxUIX
# DATA GQ2g4hLVJGn2MWcKnop8ysLVNbDSFN2T/LSjPekLUv7iboJC+/r9gZ+rx33rHayFZkqLUKOXBZsr9rkPByUjgaICyNdR7sM71O07
# DATA tsordiliMFL1491aNePC24R99CZbPeG57vcw2g0MehTxYIItELcQQnpx/gOuFbaxD5UduApna/yTSlZdFouZX1ZDGmtPq2u9NsGI
# DATA 5eVP4acNUkMbhGT9HDb7aedV/3R2WpbyQOY38FIb8IRzTcZspysEPWbNTOeakm0AB9Kd1Vt3V7ODLLsCsZGR0IyKiLNHy1QFOM2h
# DATA 8mYTwOtbep9S4LbeqNaCfpke4gdOpPagh9h3sN3cAG6SV0QsFyH/RKO5yL7mAiDqEaqHja6Sv6ApiGQc6kZ5fGL43JjdKOnzV6ur
# DATA qODW/eBdwj994p3Nwba5/ARplMPzc9LvX1w43dGCPY5S2LzQgJ0tKtNT1W1FeB5ufLj9+NHGThtgSjc+3vN6QjMHsTo1b15dpXCK
# DATA 2QioF9q8RVsRJvX26u34qyj1OE87h6PZ1Njk8deKaOCi0cdUKjm6RPA2XUjTubPx756py+UjJal+sLFrxUcHyabg3ekBHIBP4RD8
# DATA QUElhvKyCYA129d9ou8jQ8/sittWKznJmmDrhJt0I11oNCBuq3V7/HgTjIihId9Q0AMiCKWGIk/W1xkJzxUJaxqqpokaeVNW8Ifs
# DATA QnIh7zZBgp46zwdWHYaeocSM0H4Z+ELAhDX1EbDSujgidXRb0eiQVE09+bPZaMqe0ZkhDcGhsfHsuUAprKBL7LQqSaymUpy7hPeK
# DATA sabOJxtugAEbBPVcEX+enVZVWP39FeS4nY0toAtSjIvtHVo+9OMy867mQi3RVOuv6THIf2yf5mWWMpW3TQwKPdekCYcr00TMV9/d
# DATA 2v5oiyirlqzczov9Vuzr6g/M1jOm07NhVyrChK6rFdF1Laaj+NrU34HmAhVJMKSYwiGq365S2sjAZhLZA6XNJbTZH+3IwToBQhsf
# DATA P3z8lau5WfUDgUUlym5W/tKw8ULivzoazIoTF4Cparu4FghPt+yroszaBTpoXg6iBT3H7YN3e02EcLDfRz4sFDdqo6tFi9MoAEVr
# DATA A1gP5z8rcrWjOmrJi1YtrQOBb6aZTtOTBTdY7of64LTf5amVnSnZBXD6RpMOZvbGEyCcQ4X7I077MgDagodpA/5zWzGSk5yzPfF2
# DATA NLXV/RmJqIIrtHiLH+U5KkdeO82uRP/CJLhxEIHY10wmBMUoJt22QwfUoSym7RLSYClbQ74KaAATX2qzxNjKEAmmnNkJ/CJqSHAm
# DATA /O2ZNg38YKVJU3SMZy+uAlUnDe6RJrcqR+LSKCiINcjvDI/L8zsbO8gk76o7pECun46mqJ+j0FmAOeWkZ9yQuhWKrGb8vuneqCYQ
# DATA 7j9GkssFGuPRuJZ5G16XdYPFHJbk2GsWIGPOClL9pQemlP/Rd18pB+R82NSozqUtOgP5j8UvPwUKjywcejTP9mLZuL2s3LwxTFJu
# DATA zwUdFFm4xA+S0MO8WepxFhfu9nY2QtOof6YAoR6HnazQSHCB4kMgexWVooT10Vzd8WC2XMlg/Re5ZgP6d3s6qjFKJwTbqb1Xy8om
# DATA sNr9CBfzTbyyyixAcUgYOzBcUZMKJLUB03Uz6qz8e32U9fcsceEuAHN1/MtyQJoF7FclxkUB4+sFQCwT/WpWujxecRNa6vhOy+lK
# DATA aele/zgvgFJzVEyjOOncvHO3Vl7/V+FYEQUDegNni9j/LuGAUbK2b9Ep45q7POgDoR/0hyM8go5PhPxC/cyacz1mF3FxKD+HNpWo
# DATA 2/PKz4jhmo/n9/GQARCkc8mpuu/evXPn1t26rSmb7yDM64M1NhfKv/smE2SPTmM2Bh+2GjY8/yM7s8ukM17gO1J4mQla+4oXfzFX
# DATA npKOfu2ePG9z9AH7QfQ/y3nC4fAeUFcr+qsmw6qjaoJSsekSTg8sIXsk21zitLqNxaMsk/0z+hrE8HEVNsaLXUKGOr7tMTgWT1x3
# DATA TJfSdy+MQcxcRRNmg1G94r6R3oC7G3tn+l27olX00/6QtLKs1ULFLKq1rM0OXqu7TWi7u5od1T7GxvGhDyKHqBCxRPLeEPdtxxex
# DATA FvqfBEE/RtuIBXkiDnDW3EcRwxAVYOWunftgCMZW5nwQsZmVtoGr4Y33w42Pw4FiuYUCQyhiYM+qPq0Wm+Wj/jBxOhwa2WIGtoi9
# DATA Hqur7DyWuJRRU/Z8AadFYDg5uPGOB6MzAJOLaSDtW3WXMdGzjgSMeXsmGAwb2cDLL9Z0Wi1XkSR1oVRF4OO0geTHiywJo1U81+Ac
# DATA 0hZifbhl6e/LWhdhqGkQ8PI0nyCsJfuSlEBXx9nOe892Pwl9RpxbvZRtJc5TlVAd0dHFZkhqI4bTNALxSbHop8WL7mQavKXHGCat
# DATA ZBbX9ZtePVY7473HkGRlbRENXQAc5lwtFklNouZF/N56L1isanzxyyzS1fOftFVfEBC8NsiPIAqyf3wydRltcVY0gBIrWnPqJFBS
# DATA DHb2Ks3iqbkJNqx/yFpggjloPHz0+DFnj5gVeRvhDgTA0dFsyJgsZktxFYTEqTZIZ3pTbSsMddOdNF9V5gp3Gmh0JsfYI9DGcd+6
# DATA bQTXNL/A+aM9Fg/mvJ6p9wduK4DUA5H3LaeSUD8Kc4/3Q/ijrXW9+i2tCbzGv9oRJapuseZUgIIxq/ThBeWVrDvVuKXwjS52kxKQ
# DATA l2Z+ZgjynhifWjVaVGvowwIQ2mtw8Hc/2TUg+EjTzK/tp1vbe7vPnj69qFhDOhh8eGpddHcFzZ/io+aJNaFgUgNykAQFSzFVhwNm
# DATA ytFe6/d2J2rmYsp7amHxJqYZjvtmbIB6ZX1vc3uLdC27IqvwwocsckbmHq7S0zP3BEVHs763/WTzYVsbkxW/bT/bWv/e+uZjcCeX
# DATA PkFfy3Fb9MgFx46WnRQz+Gdw9OSGgWLid7vEcGSOolelPGbsFMznLKzULS33Gn+y5oPV2pDWquMYrurcY2Rgt0oZNNqyUKiMHbOl
# DATA kMVebT+ReYtnThoFvNPI9qRr2i264a9TW5vLvU8MySAsFcQvFOKla/g0LixEKAToQhQgkkwNtjLdy5UkpdaKFP42Qilc5xx6o9tr
# DATA iUrQl5Keg9jvV16wYUGXtt4j/H7BEO731h9+99lThKGtCkmnnECBsB5XAYwAEhMsdYrcgecZOl+JbwNLdFQ1MOm81NfskjuCczuw
# DATA OD2e20jVzT/MlyAyMNskJiaJgnV+6uZK0nI2UGfSPQG7QLNM/8AFVF8l0k+FRuIt6BRsB40Koc6IgV+3LoFRjAKVAl/qbUexhnDH
# DATA leGUVENkuNdaPsSO09W+vKiH6gg9IThlB0EG31pUO8Cl56sHuGCWLa4hoBObSknG7ix7CpxLMoUx+NtQFi45HNHSWSS9iNmwHi2A
# DATA qAF5upHcdV6G5BPFFqvk4YmZJ3Ux+XKVqmETgj94Kjwb2xDTXFB45QTcanLnsAsuUk+mo09zJUKOBr16MsxfMtplnVmURO7Q6xAj
# DATA bUs2F0RJ1ymwWzTtiHmCRVh86F7+AuZUfOO+XOhWSnOM+rBPdvc2nggZUG8Ppwm1WWoCvQxcgHCKhFuDF03P1WC0/+qqG9lTtpJC
# DATA jRPf0iZgJVrSpcFGa22IaDNZ03S0WUnP6oHwJYlZM0LJNCVu4pYJP6e930ze5CjJnDMkE2n+pPcZOcs4PDR9+fIlhbDBJlRkK75T
# DATA oYB6cbk4ZmaI3vzivlB/8xFieYkz6IDYIHc7ZPQY9HjalDyVv1R/w4FzphDK7L6FGfRq1YvCZzulww0P8I8LGYNldhPyZu3G6yEf
# DATA 3khuzptB84W0tmt/PWflJAwhOXdGgZ1IJjrqD/vFSRk9c/SgfIMQHrP5IWx+X/rCnSPzXB4HRRznQCwRowwij9ciFCVoOqp9dCkq
# DATA 8m3a/TyazElFQa90R1BNomqIhBRzSkUqV9dT4+sfF+tAC1LqvRRvcIYqGjeqPa6iTrOeRSKf6UbkMhoZvciLXLf7L0j7WBTRzD/z
# DATA thJV86fqhAzRV650z0qVJBcPzX/6xZUtgFxBveQ4vrnYTeTMpWNMtZhg1QV9MpK4JSdvTyZfwGyHnfWEVMThDK1YVDSLy+5isAc6
# DATA X4DcBTHJPbxEx6TpBQX6OLKfL+HDKhzUE/ODFiEi8kdnCxZvAYEei5VeImiRF75FcHHTajTuygO8s1RSoqemety6zsvcOPZ21rd2
# DATA 1x/u2WglDUcfM4jbSw1KpaW3J/fqwBWR6nMRvuFuzKXLCKORTwXbsSKi5SxzuV7+aqxEWYyQFPsgyAruLDoj5tPFE86NruQN16W9
# DATA iHpk3kWkO5ugDqv1RjIU24leaO4EbTp8r86/7fJn2jAJObigvPEnwVQW8ekMrqG6++Y+ac+7TTg0wM1i5x3f4My0dAfmqv1pXl1R
# DATA l1J0CqKzVCWIVOmS5O5wxIBLqAi4rp6ZeyPZGAVrKXESeuBJ/xiDwdyj5X665BrFw3FRLVn1pr/kbd+esePckeP08sKsU4oxnoio
# DATA HcTciHik8jYU7+MV+mnFRreVeuIfAF+Ujh8TuG94o+QPvF1dPna7LSPXa+yqbTQi46J8GxFGRU991L1ScTQw1VP7pk53416ik4IC
# DATA 1cPzUEGL6tEjg2PGeZfbbc7EiyWq0PBcZiiRAUgSiB1cjKuwbebh9vc2dj6BkPL3H28+3EuzKrplhjv/eIXDClcyXByydZaQLHPa
# DATA TZ8w/xR/PJdaVg746+SNXOCaYThuouVyLrYQ+myEN81PkqijwKwsUXlEWRthS7P6MysVfqSxDufXb0n3gK9r0kLoLwVf+s75DsJK
# DATA I80+Y3vX6neS9Dgf5hPckupDfU48vY/xVGwagc34Ls4RRi70LVldkqf9zoCirfVpddxw+GF5HJpxyYhHfV0mztnoHC4T6qw7+JZi
# DATA vRw1jY6xuHx4F5k/DINgyABwuYoFbh31JxhkMoT0WFzC95fQdn4sWp6M2VsU/0uLrigBNuDaGDZd7X0dOMh4oVvU3KKhW7HwkTeE
# DATA wQ4BjB+QTdCJLLlG7rY6d0m24EADbZ6z4CA9ifkNAqNYv2XIYkVVsZCwxXrkGJrLOuaMHZV6+legjDO9rYdAe9mbjiAWLrxIHECV
# DATA jyGAsuWTFzFfXhfOT+sMfKbq2haXSiaDlZRZWKEI0WVmAG9mBdhtTOdAx0YyKhgQOH5eBPYR44hYQ94eO/AZDj8znEuyDM5Fy/gc
# DATA 4gblY3W00okimqNTjA/BmHMNDiAuatIEWYnqAdHjoHDkqgxtOhyNBhFXeN0JqxYzj8gLgLpmbtzRgACDOrKwPgrggDZ2DUidXTPH
# DATA YccxuNmzYVU5ERdzvozZ0ouqrm34d6C9VrMSU1w7Ieg03TbOhWuD375kYApVSRWSMEXPJ5aSV/lWuWdUYBsivEXosRDlnJvIkrBX
# DATA +62SLFLm/q8DoF7krP5ZxFhlOqW/8y8rYpKj1HsBkkEIGwHFMHevaDiXJBemd27AjEsTRCHx/ECSCVGEnx1c+LEeckNdeQMttoku
# DATA pXaM8IHYNSMyirgKtVxsXrzzpK2L7F+SsmiK4C0oh8+dBspC3/YPXJe2+mJfmUi/CuGh7n9u3jjhf6UdqNwqsXs+PGMUJ2cyrjLV
# DATA FaBRhNw96nfJjbjfUx/2j/r5BE054iejSenu1+ZvEovdCZIpPBHVtVohH8+sIrPIB1qvX1uQ33v0hvg/p2Js0BBrPFKCNzMssyVY
# DATA Jn6l3zg3d92jKLTWpeG1JPikg7Gl2xEYWza2/9McJAgf1yew/0c4bKUXgC/D+m5CrCQKU4K4n10WlXLamag7DwaAQ79XkgAvg1kZ
# DATA FTSQ+qUdkPBG+Inpie/5aiG4bt92B8AQHha37pxHf0OiADFgoSK8lGr9OG9Mjgejw1p6I82yizog/7UGndPDXgeLNf0McHWdy4WG
# DATA ENPV+hgqw5wVY6E7T4W7lBPh2jTb2Ma6NrVsGw+M5pjHpoYV9MhgGdCno46bvzEuylpnhy3pm+GQUsftx8xQie/PIsq7qO+PY6gw
# DATA epxrER+RRYPPpTb8so6ObceCKR4FWSClfMV0sZcKOTLKfZAEpnwTiopjEc+7MvGsbPM50ldkTFbu0jMlxS6NpYgp28PLGhWsG9Vi
# DATA 27ZWej+LQrOHX5f7IUSKL3yz+mBja2NnXRiUv9LL1VXvH9bOL3pEpTIvsoKLirgR2aiGmF7Qg0JXhmE6l4qvSBe9+oDvUelNM3Mu
# DATA lVXl4h5SVZA+xpOg/XRj65GLrmvtHSVS8mVUO6FpI7JhcXwLek1wTQuN0+7vCClkgzUJQuU2+ZirIs2L5znijNcU1iZD4Nv6GfjT
# DATA Uot6YG9kDWd61Gt76xL15eeLMzU+30/HRizJJvxFcl/L1dJj9q8PXo+d9ubKmzZea1EWxpvGWiLrXh+M975z6Kv5Gn3/hmoDV2Xg
# DATA TaNz9fAmrcRxGet0uJwdslQqIPR0wNpQQ6hE2Bdu/lElL07QVeoY/26sT45nMNlP8U1NwEq30k1i4MnhbNhTbDxR5K8zSIDIanZR
# DATA IGEczaYJzhtoviADA/S5aJhEyFAzIJq3O9xYLV1elshsoLlsPTWKhLIvSNqsLCOQWNQkdNTMGDVr5Xc0e8sTcvtcrD8sAQF76dKE
# DATA kTAxVRunujWYoyt8xttm4Q5q8rwsNpHmwwjBxt/hP/BlgRsmi6YXh9cN6Hhw/ukAh0oBdLbAz7jjgdsOvnSyb1qHAPUmxl78MloM
# DATA 1b9ZSV5pmeNhUzytnVc1lj+bqc4UididSBSjU1k3e99sBeiFt0+DeXJETncC6s5s1Usngd9ElamhnX/+PNs5W2y+/Mnh7zt2CnvJ
# DATA bKjuZjCTsGWg6lmhqGrJnDg2k+icaOMJ/rDGC7kFqmZlPOmrIyGgmanpRbCZs4B1rM4zdEWQQ4IOnKdYgpkK/g2X/rA/Si6Ge24L
# DATA kAiKqbrOT4IOrSmSb46rSW8Dyjib0kUkCDAn9WApbmd1qoC0AXBxRXyidhtVXe02rEa7zX4K0DUl305ryHPUhH3j9/c/4E64j7SW
# DATA sjE+e9ttrKr/3b19G/9V/3P+vbm2duv2rXf1M3q+tvbuu3e+kax+HRMwA5QK1fw3/nX+z88Yd36d1FzXm2v16yiyXG/un1/v9643
# DATA r6OAOFV0Rh256/XrmFtDPX7991/+6Mu/ev35l3/x+uevf/XlX3z54y9/9PqnyevPk9e/U3/99ss/V8/Uk9dfwF+vP3v9W/WxEJyg
# DATA iv9Tvf7l639ShX9U8lU9Uf/+lWrhN1/+rSry+tfwSjWqiqoqfwWtqf/7lXr66y9/orrxY/Xv36kPqUZV/Ldf/o16+bPXnzdU86gK
# DATA u948v64zv6hO3L/WGyHgBKbqePD8+fA+/JEMlKTWev78ej5U/3lw/yTv9B7cP82nHcyrVORTeIlaOHyPb+Dww+MX/fwlADCpP7Um
# DATA Dh6/7PemJ62ekk67+TL+qGubw3KhhMa8tWbrOplOx8vAJ17Apw+pluVdyLbWn54tPx0N+t0zrwEW5paLSTd5nhb54Oh5ei+hKfcf
# DATA Ts8Gufesf3rsPEGnvOa9ZHT4p2r5+dVQMT8ofNgp8mXVF/EI4F+WSVyzT8PZEZvA6/968qJfzFB6nuaHo9GnCSbZUdLy8QncbU4U
# DATA QzoZDXoFstTpiZKwO4q9JsUpCOB0KYE82Qno1dVzxd5Ok7xTgCFkOgLm2kh2p7PeGX47mvT6QwB4YsxaJRiCaH4K0JPYa9zqD56C
# DATA zhzEpCPwU0l+mPy7WT+fJi9GAyVC3l+hQvfRM2iSD2AY/S6NTHX3CH6vdAq1X4oVeN4oXhzDO5RNoeypqn5FPXzn1ekAW5U14SoV
# DATA J3k+jdUHS9DoFsUlP0OLov6MlgLA+oMifwol4IKQTx7cX6GC6g88CXBMIEkhbhFUJsHnklRg7eqwDFSV2KdP+2PZm28CG4RCu+oF
# DATA rA7vg/srHTpt0Kr4/hAuKM5wrBERqnFXRdUx7LxQsk6/szzoHNK0PAH5Sz3uH3d480ELJfVtv8gncI6xLlGqUPunnxem3O64Awc4
# DATA 4ed+cdiCpuwO7MeXo8mnuDZYdEX1hycVBkwiZg8+1fNznxNK2akYg1UJviDKtPZg76SjlnAMsrUJnVNbXP2tZL5hQ1W/9uD+WBXL
# DATA E/hWHY+z5KTzQv0xegFaYshXeIIHABJQ4mtYDRRXYaeOGon6Vl2/0fFOSfTqtE3hiJ2NZrB08LFWeOmjq1odP7jf67+w/SbSUPg7
# DATA 43A2nXoHxl2K95Swqps5zNX9GZB9eaK9WsAQORr21Kl26ltk0VZUX2Gf02xHpp0f0KTffLA9ScZ91bHZWE2SIi1HMzUpo9EApvsm
# DATA TPfDzqA7Q8Pn0WCEt4i8Q57kCVL7pDfpvASKAx6EMMNqvczmSHqjnJayl08BF1HdRJQMPIOzpToOFmaEyEHIpO5Iifp9UKbTrF9m
# DATA /5nxrsCGe3D/SF0JYCeO3ROldpecCtAe020D6rUZr1R9quADvfZOV2z6NPhmHSn7H3VOx/dA7n/R6Z5Bh5L/95fJpfpPq6Z7vQJE
# DATA Cc4T83LF9G2zf+D2f+D287g9bcsrMPm3zOOvxuLnc/j/gRj8W+bvC7H3y3H3r4W5046UwzcM/b+fE4QEfz7vVJR+VOSag65rtklq
# DATA QdUicnfNP+WQQa7p2GGOjjjUUo1dbStUz/AS8RR0+xNkvqgI9CYCpwdFGs2CC1TLDfLOBJMGnCqmrXbWoI4MWA2if5r3ksNZfzCF
# DATA EQB9LGjIqqfPCvgEpS3dPz0CaMFy9K6WBwpfICBxYPT/s/euS44cV5rgq8SYRs1MEUAhAvdMVmmKN4nTJMVhUaK1ifoRAAKJUAEI
# DATA MALIrFR1mVHSdGvHNLYamzXbtm2znbb5sf8ptTjN0YUym3mBzFfoJ9nznePu4RG4JDIrM+vmEskEAhEefjnu5/Pj7t83m5zWvPcW
# DATA GsMNoE4Oj4+KI7fFEet8eVxDgXAID8NhSs4iGqXKsAB9PcuYMcl7EEUPvc/JVrAtTC9SjKPJnGNeyKQXjkZoJQCScBQtTk0J/yZZ
# DATA prmPVkUjpJN56XJmoGYf26qitOa9oySNUKUox3IOtAKcqa0QNp4xhqEbINaQACTR8JDhnnByuogHjG6obFG6wF6BIypCiH0cehMd
# DATA 0hqMo8FDDp3yEhGHTwuZ+dcv/p9MlRXRYt5flA2SOaXDeNJqs5r3Ftrf4/V95taggp2i5CotPIGsHuMV0ZRaaqQT5cgt9fUwprFo
# DATA ElUYB0IvBUBZ6naW55z6xIIbm56hO0yNeHwEQRnW/N7byclMYB4qUvawDchisDeulDWxU7klAwinrFIvxwg3iMTQx0kmTYvdiylD
# DATA /IdRNM87dTgYAPtPEnSGwYCvHyGhGFyMoHjiyiTvgXSymvdhwvctudXo9ijlJkNdmh6FROfI8DjSgwSZzwcYbeKFFIGStrsL1diS
# DATA jJvNXPVW3SujRwQWUcQTSsxUxYgnL4WGfI9ybDZAZaARwb6/oQwwHg6yUAulsT7BOgyRxZr3JgYf2cOAJknhFyMaW5S50ntwUox/
# DATA E5NSaP/K05zdnM1OM5wdYfKtgf2rYP1rgPpF0ER4/zuP+8kjgi8/g1BOn620Slee4KHHhHiSyaTaj2guHCfpQTalpMdPkO7jaZiS
# DATA NRzUD7FScpQi9HNwHKZ71eo8nEfp/uEgmdAjcolw2f4hxq8DvzN/dMevtVue/IK09g+xn52G/JPqSRrOD/pkgQ+rVLbhk/CxJBPP
# DATA qIPEi0OoCFSX2KRKWC+qJqMRFeigFgTR9El4MEY6j/meIVRHuJNUyfgHD2fUdw+C+aMnYiSVeDZfLiqyD6yCJ+BrHnMW1bv0nTX5
# DATA +3gYZ+SGT+lnfvVoEj06JG9xNKvy1sGDQQRx68OfUu+MR6dV1b/0ZZqfEmiBXz1oNuePDucCDg6oJmjM9Pyaj7+H0gIH/vyRl9GU
# DATA ZuhZ9bdS0Rg8ZotiTVN59WXVmmk4jJeZ+lm+VCgH0h7VE8lTu1U/pKlURunME1bpPixV4wEmMKpOaqaL6drJrzy2sknD1CyTnVcr
# DATA 5qCS+jEjVOwaz6LhXSxe/+TxSkG5+HYCYmIqiQNqGXiV4eNkHg5oNnhQa7V0adQckIxjRAAhqxIejOGB1KPFi2wUpWtiIqWL2mDK
# DATA 9y6n1C1Oi1cfU9eGxRw0So3Kd5Hty8/alqlpnkg+aLze+zFPkdiNU6/8yb51EU2Z/GR/xYZ5Jn3g1+vfLhhdm4xug3Xh9fu79+Pc
# DATA dGG5tY5luNrYGroQpfxXrIuSf5XdgLrmocoqfxYjrq4OItTtqtk4pS8H9SeF5Air/+Sxzlz9iakQqxb8bp3SJmOLfxYdMHIiN/WE
# DATA 50emfx+l8fDwiIahWoNLVugm9brcXeMimWc2DQacTAeplPu/nWqTUh1B34Ha//HWNtKl82tBS6cqFUj5io7Iiz+2E+7U6+aRuldr
# DATA 0iNPxn5lHFTGjcpcDeHVRTKnx8e+jH7yOsyvAJMloQr0oeHvpvO9oNbEqyvtWuv4pNKq4cs+jej1psqpqpP9wwkhITIJhF2RAfmV
# DATA hgTW8KhUa/VGix49nIaPVBn89mB8qDLVT6h/TqmgDc50sFvmfBlOKw3KWsAVj6z53QuyRnkJWqjO4rv5zQ15M73EU7VOKTbKCRaf
# DATA 5J7xBBWsi9buDMZP4ulRJTs+MlbDmmuHVn9VBhIuF8kTmRNXeL+CeHTVVSBM5wd1MuQKJkx7eNKrem2M6SYj4qTslC601bLj4nA5
# DATA +f7FSRTN2JL9Wqtkyn69ZYYVU23rLPdJjaMXUpcdqcum1GWwWpe61oI6GcRaP0RziWKBeFxg9ID/SMcLlGvlv084HHJhLZT76aa3
# DATA e6F4LhXVvwsI/JMy9DgwSOWw1C2f1BANegyaBr5xFD+Khoc/q3IMhsp9iE5Z9dHKh9D2oJpGRW8Yos2wgHJyyuKCHiMVPPmkRpAm
# DATA 0YNjVdQJ22i74qhH/zF73zD2Lqez7MAfpR79u2l84w7K6Xs1Qg70Gi4rD7Ea1uRN2mxRR5C7R/HRMo0MkMyvDkKOhlrp1LpBmvdP
# DATA lKrW5deqqcTFttAtPe9LH60pwF+qmlY9N2u+e71Nq4d5QCpmYefOZFcqDd8rw1/LziW/yKPBsHgXVR1a7vEObZlGc5oV7jUqZOfU
# DATA KHv1CrUsDRt5jp7UBmE6fGx5FsvrtNnVl60wW6YjHBa/AF9sh6PyXm9+gNl/dTCOJ8PVYvItNYTPK7Xpkialj22AwFcoIfxuG09P
# DATA 6vAE2/ttNNBb26fWw+cWDbJN+rdB/7YBrUrtxPZZaACO2RW7ywagbhwMEimNhlLmg9liLHWyF8z2PV2WTS0RrKK2JzUTNy3bOg0D
# DATA VCwMEuYWT6EBqUDj+OFa4fXxASkiVmk5uU4XfZuverbz69RxncoTL3axUapMNeLo4aXQS1g+50kNsQWD9oKbtEu8iRdzViGi9i01
# DATA gW+X6IHB2h7IacmmwseFwUrgnj3Oe8rmttiAKhn7j+a6GaXVFxoyHJ2M+VgmRqsDmpTxKKpzdEBFWZyaMrInrMn29wLGrrU0albd
# DATA L5BhRcci1yDtpl26+iHuqvICjnpLHsecxI93gBulOQqNHDRvigfRY7tKyvMx3R119xC/W5NGoenlkQWiTNbrO7gJedYLMd2g+eAO
# DATA RlKwDc98C/ANmG61Q9g+pThee/XdAFoxl97ccszqp4yc++zocSluQB0kPCpHRwTabrFN00CBTCLTos1026uTyg1dsx+WsK3uSSu+
# DATA tYQLykO4AAKVpCeTQjxy4FvzLL/JI6V0hbyiy8GbYZiNo2IF/3gcD4fR7CeFDvRvRIgwnC2eUHd7bOJgjxi623MjzA/y9zUv6Pp2
# DATA VXY3dexS2C2cnZ4gDP0EayPSyqNwGk9OD94iiJWQX6589tr7cV/vof8gmSWfvVaZ0h9Ot9jnqS6H5IfjSWZVU7C7PapYyuNSVKoc
# DATA tCrhdf1OrzC75S6sJlEXddfDonfkHAdq4pOn2LDd/TrQuQMALJt8N8+l1fssG2jBv6obCmENnqnsFp+kETuPVpdmohvMoTaPJ5Nq
# DATA mpxcjLIVpl5Ec9Pqehht5j9hEDf9v6kG6AVCeJxeuRc84Z90w9EQOQnnGaES9cGeQNsWyI55Ma4shjIt47o4QG4KfnQnY1xsw1pP
# DATA apSD6DGP5DKAH/h3qj77RitGZIEGwQzJcjFfLvhkQ7myZE7Fu/2rWLZZg2ZxzC1cJOlj7XbXYVmxaD3QGYN+8u+m0TAO9yyI1qZh
# DATA bf/xxqCDHWlotDH2qqhCsbcoTLLqndhY5DQGprtSTbbN8Px04/yz1CkbmLnaVVmcT5qgS4vHap4bXQqMabC6OT/2y9dPIRtYbCjO
# DATA EHeslhXAsHlaHox0jLFloRT94D17LmWbZ1CCzxrGrtpFs8F2wXVY0Sh3Y344LCOhF/bqvbxxChOKQMJ0aqpZdA+7l37n4vIgsmb+
# DATA wwM5mZIp95yXNLNqGg2Xg2hYnSbcLPKVese6NTFO/DuV7xzIpg/6EI7Qb8JZPM1DRrmfP+RFkXjNLzobcspH90XphhW9GFUOeAg+
# DATA 5tZU8MMK+cpKnTUqMApQc8M+zU8fmtlG+aYnTworhnrXFnYI0h/v0XQy47VP7Ms7uHPn5OSkdtKoJenRnaBer99RG7ywgejN5BFu
# DATA rHt1r92kf3jZFxbvyQZA+s4XPRnI8u8pP+cH+DwiF8R7phr1xrDZw8bHe28w7QnvFvrAb3t+b9wIjrvfD5rHfn1M/+1+32//rPDw
# DATA KBg1Rg15GFksropm5CGjpy9klybyNJnnEiQTtb+Nb8w3Y5Hh9k/xC++by3fXqc1P5qq96HyQ7+gxewCiIa+Fn5oNeFaV9Opes9ny
# DATA Gr2mF7Tqk0Y98Pxuo9qodzy/2ShWzLA97Ef11VrtNLxGt/Ejv9OeBIFf7bW8wKfH691j+vs+km7Vg2JS0Wjkcx3zdOEhl/9bzVar
# DATA 3oryi1XT9I2VlyLVrn/cDPxpvRr4Tbyy2utxZlRGPF+s4opvCIK6FzT9Yz9oTHzf91rdHwW97s8+aDZ6XsMn8wm6E7/eqTY7Pwra
# DATA 3WLxuoNeFIYrSXZaVCu9sR/Up9V2nf45xscmXW40u2Pfp8utFv1zTB9LOe+3+/XmaF3OmxstVW1fJEM9wAnFxyoSfKAs/JDn9weq
# DATA sxzqqe3Bt9qtdr+BCyb6RI/w/w4NoFm9Ehx8K/KjVtQ5VDG2g2+1eu1Op3UoCOPgW/3RoDvAExx2pp+H7UYwPJTl/YPPXnsQHSWR
# DATA 98P3aLrwSTgm7Fm5z9vHMhoKq1mUxnhWD2k73Y7hqYbdlgSZ8iH9QNCkFxSDzl0BAuZ2443U/OZ7EfXpOKxI0qWlucNyIAzgrNKp
# DATA NY9PKh0JhHHCaqfcLtP7rfEtmqkWUywHym2Ypxpm9QEdQy/6icJd8wKqFMjJN8D/DGLsJHp8ieWBfC1AIoAlWCRBq/rlwI2HEG15
# DATA I0YxKlDfCGYLpa2sFO0icKcieys2xrDhJpHKk9W+/lN09c9ew+49GiTiwYJ3ks94A6T3b0Fc5t29Z7ZA1j5fRunpA94XkKR72b51
# DATA r7n5fpqGp7VRmkz31j93fzKhR61n1V6+v45OQfKon0EPr2E7IOWW55be695nrx3YGZxGU5zyFoGzD8L5HidqVMmZOPlhdFrxRuFk
# DATA AuPe9x6DOID+KwkIIT/vKXsgmYD29XtU1XtWpl4H19n+odEvZh0XeulyMvG+6+1JLmrjMMPL9umSukJJyZUDKwMHHo5+CqcB0/of
# DATA ek9w5HkwplypN1wmRTz+xC41H86XYitR2sf68Uwe1z8cqroolD/bUP6K5BtWMjuKR6daIMtUC7bYrCnLCIfEVzMZnu5h8rxvmiIC
# DATA Fe6/3fvstW9J5Pez1yhpkBZFE4jB1nC3Op1BN+LbYSnJcXKyMU0Bo5dOc7ac7sXD/bw0Hy6n/Sjd4zQ/A70g/VrTtVl4dKg2ke4J
# DATA LRwSF14MetNnr+HrHerO8exQH3ORMy6v5blfpsj+Dz9+vyY7Ln/Ax0PoO1jgvDfBxfdjpPOTivcYCT9BY8ijod2R5Ol3JhHzbnz2
# DATA WsjVENaw+w/cN+kE33R+0Zsox7g0mMSDh9SnsPX0k3gaJcvF3t4++jgylUbHBCryTFE6UJgn/KqqQrKC9Q3dCphN4OV2PSUzbGje
# DATA G81QcLQNHmBCvSkIQ945pky/rzhbKI1s2Z/G1JAVLzrmZrtHj/HHGthn6O/bsjFrTzU1J0TTcZoK/Qg6IfHidG+f0p/hhicqq/8W
# DATA 2fuxHLgIj6OfUCZr9OA74WC8pzZ/8osmBJqzUEjteHShDOEr8vPjn6g3/hsZAeOM/+7xDfRG/dyPf6Jbieofu+PBALov6cv1U+bM
# DATA 5Ptr5FUmy2GUqWzkAyL9Su8zm+QW9zWJPlrY2vqGrD3gTrt3Cl5Q80zR+PHO75JhPpDi0AAjn3He6Mmhzupe/viatmF7wft0ca6j
# DATA qvTnHaqDCiB3Eaimqe3eMXIBleK73trbD7wf12r8eVhZd4dpKELAGYrJ+eDh1SqMZLpQRRjd8mdMtZp96Mv5UG8mL2zgV/X+ptr2
# DATA vn6P+6E8I2nxlvZMbWfHmVACFMdRjXv4E/m3aN5mwato48mj3MD5lkw3G/1kKsU8vLkJ5WFqQ5MKGhGJrGCAz15bt5PPzhb/Lhnj
# DATA j5IBbgZJPrcH+V2PxPJtnYnyyRvbRhUEydl4LfyyLdsHKi+fgQp0SthDrM1kYZPlbKhPnQFlPfor4bvZEU0GAX08hvGeeS9dLFmZ
# DATA 7i0b7OrQHKhYb1kwm9xulO3o+gFcNR6av6mRXG4gr09zKwZjfIv+Xh7upWu+J5yopvq5kpkJmVP+rtSi97d/S7mGQdD4Nd2jP8n7
# DATA yUmUvkWVt2eqmDpCxiRu+pWFpwkloeBs1zgxQffVDz2rQ6BSi0ZHF2zTYPJGkADRdXvQLOYmt0Quy773V3/l7ems3b2rc4JMcULG
# DATA BEy93b2rigL7xS2yrEdv/jecBelu/HFfyvL669JQCuxg5VBXP3/J4Q6+7csdebJSHxgd67lHUoxH0oa4wSQiv+2re0ruQ9JiK+Uc
# DATA Rhk7Dmp53aJrOiP3I/RFyyhQHNOOWztw4SF6EfKozJQqWSeyX7Q43KgQx97+3XuMGT977V1zKAzd5PU9wL7PXpOuR+X/jnznOSB3
# DATA 90XyLrbV7QX7r6PA/+t3tc/of7O39Sw5SRYcavXChefTjOV1SYAPm1EC9ND69xB4ulO8NX+Xz+/63/9gPagztMNzg6l0bpkB5gcy
# DATA 3cFsdzD7ooPZ7kD2S30g2ytsN1bnoJ/rg9omcsY/F04ATqzj2w/mzLoHzxYPIWuiT2/nt/O2Yj4n93yd535RTjVeRNxiB0o5/xJx
# DATA vvcGjbTlbqgXyZANs1LRlfUuawVPLoQT/lY8qF5evJIuPUhQufKm09lAZ0PFse/9YGXti2Eq4YHSwX/rGf7C5eAKmN/jpj2gdgcf
# DATA DLUX8FC6OMWmYvP8XHgDsnHIJ2K1RXlqwwVNC/k48rJPfs1DVNfDHITS/JzzwbuU4iSteT+YRzM+5zvis/v0kDrMz8bqUVpjWB3Z
# DATA pCfbEFjwCXfTm6HVQAnNFG/Ajsw7XinGrXkE+DwxZ5vQAoHsI5xLMzQ8f41jzjA4nO5mZQjvo6UJ93ozXGb2I3lHTD8t54ANWc0D
# DATA luIfM4ZUyQhBHuoxQyA11W0ILidMATBapoQilqtsCC/nYVuTgkNvDr1dhN6KFub4dRy/zmVh20aAeFO8Ow+whc2ig8BrENsEcZ5h
# DATA 4Hl2HG/b3CV293k2XV0ByfH6B+MPLIqoLTn6Gjc2BiHBsRwT0JWsooB70/03JCaqO+CM16PQSJKaec4MV/kVjorx9o9aizcRaS5s
# DATA Kj5viMLFacj7jVpqM0k0591HNRnZ73AeS1mVKIQxB3zbIaP6KZNPc8Fks1FrX2M2JTJCP+soDV94QwKtKlP6HpMp89AbCQ/4eeYC
# DATA vPmefxDU37iTKFRYvqel7mltucevq5voQ37XHclWXhSF1XVtqlUwejDvBgub8ohgAz/BQCKd0nt5T7Aqp1oNhffSpplfkpEnPuYX
# DATA zclPL6QG7kgSmD+p2pJ1WjuV/JLeoWau3LMAZ4gJmTUA2NRUDBql2y+pVCB+MYDyA3KGND4LaNRRa6v/w8dGM+75DBSNo41TwZE1
# DATA 7/5w6PGZWAULMu0+cwzpvY81FMXqiYmA8bRL0K9LoJdBqQBxGnHwRuzCoLfNl5MJ/7jEMiw59TjV4P+HWSTMO0JiI7w/cT+mKhaq
# DATA ek0ipW0eC7YZZ4FgCYAFQ2mMRJjXxBmmhVSkmQx+muWK8foEBPrWKAcf2I+YL5MrjQd4aRJujZcfNdsO0AFnB5wvAs4lgOSQs0PO
# DATA 2+Hwc8BY+Qm9jTtHJpx54VD1hhw2lzgb4VwMzxszIj6MFtSgsyOhtitSL4q2WDKC30oUBWTOlCh8iGWQXIrPYruitILasvjGuMH8
# DATA c5rIWXd2ynFDQmaGpBIIBvuUwLcYSnaZDDsZjbD9CzR9PBZk3jg5oZ89aiFxl1zXNU+BC1BaUu6O4XcxziQjHhi4zi36SolZcXGK
# DATA Tm8RcjTzfgp3NTGezpTILtr7HJQLB4RxQKR5QiNWXjJ43ipPGWRDNEumhpOMt4sB6aCIR4TFMj2qDanxxjSacStxMeWUD6UwY1Jx
# DATA hBEJOh3J3ElAjI6XJVNCjQvFLhgCFTz0NFPIlnK+HZ7ySLy9oGhDCVWijXUZH6j44yiKqFjDeMTUfjS7A1ADwSH2MGIfApnVQrZg
# DATA sI4y/YKuiF8YAnqfsJyPxzqFSJCRFWvTIjBIpqgLYhBdf3kqRn26gD1jk+iWQn4cZWsKKLCiYMKrhKrG1AmlctzyBKzwMLIJuiB7
# DATA nTRaB2LRpBWNI6EUFw5jnL0TRyc4VZFJkvV+DP6XIVUi4ULGfig+cN6SwAQ/8VAirjqkzGJnsO6pvFPwpJ5Ka6rTUZxOeXFk3dyW
# DATA C/UJ1Y3Mx6H1O8cxUoJJhm2depBBz/nidybxa7mf6oPNkaCAmp6HmWBhHp28DzS5J42uLPbAUFpJfpsYMnWehwyPMTUg4EstHS4X
# DATA MYaNMGWerqlinmT2UxlQoC8lYWNCCLiuphQbS/vXs+RE7BO9hLoIxkgQtuoCv51w+gvsq0RtS1+kAs0RSuChkX2b4BIrroDOT62M
# DATA LQ3xxIh0pTxdSKm5qfoII1GFSQmpyXFAGjsywhUG2cIwzFOE2WmZTdbMJ2xaWQvnC2Z+CdH+kycVo6GzOILIb3pqK+j8f+e/PPv9
# DATA 2Tdn/+PsK6WR89XZn+n/X57/xjv7Z2ja0A9f0L+/WZXO+W/0w9d009e4n8Vv/nz+67OvPPryWyOi8wdKVC7zVwjt/OL81xXv/D/S
# DATA c/QMboN6zjf0pj+yjM/f0w+iqfPHs6/Pf6Uz8xe65fci1AOxHael8wLMZjAo4/gSDTh9+rMokGYfRQmlk8YDDcFq3juP5hPxzxMe
# DATA ESMZG7JxPKfRYmJFI/TgiFXEeZTHDPK5UDKZKP9EL9U0v1tFdbCcqNJTPcVJ6xTnN3oEuW1hnXUtc3PyOrnpmFsB6fLL5Qcmwjdt
# DATA 7n5fvrNHv2aFHfZryq0nanMrnKkT2Nmx2a5fYgdr7xGjTzROJQ8xMvhF7SEgk0VRAZiOyZ9wPTLdfrbATLW0W1lLcyIJcyglXqzo
# DATA 61xsfpsDmmt61rOS2bm4GE5nxyGBm0ACWnDnigDgFQlu3przvxHfv5Prv6znvx3HL+a5Wg+5Bs/z17tuQozHqgGW4im+ek15V4U8
# DATA 6HXTuVpJVI1HdZbipUr4JpKqyVTdVDxFge2l49PFeMqpyAETrqBdJXhUk+ULkTQQT1heZomVWrCkL1DbCxWflWNyo/A4gVdQWjM6
# DATA x3iBiJuwO6UHNWJQ5+oOc7wgikWI/QBGnISzhR0WGyRzp7HjNHacxs5Nauzs6lV2mubsipJvGfJfBfFfB+B3ajtObcep7Ti1Hae2
# DATA 49R2nNqOU9txajtObcep7Ti1Hae249R2nNqOU9txajtObcep7Ti1Hae249R2nNqOU9txajtObcep7Ti1nedJbSdohVdV2+mMWqPB
# DATA C6S2s7r2vJPmDteuqj3syvT4Xe12gSGt1SzVerPdLermRFF3pISNcLiRsjfgRBttpgEZcKqBJMNUGX6zXRTxaVCFr5FG6jS9ZlD3
# DATA oG7jt3oTv1v3gnZJtaftt1rd/qpSTrPhNf3ej/xec9zsHgdBa+p3fK/+I7/eGDc7xw2/mIVBMGz2+2sK0erW80L4Qc8UolFMIOgF
# DATA w9aqYg9VrNfsBGNVi5Z6jnlgRT2nfQX1HLZYSz2HjL+gntNqdsOrqOe0htHIz9Vz2kHb7wyNes6g2x8Ne7l6Trvd8rs3r56jbLzK
# DATA Zmz8QkMUdLS7Ldy0LlDVYD9S6R2fVLqMpAprTK3B+HBnpZ3y21SA2w5tCcRQd+FowfXI7dgprsrtqIlm14BVtPEh7+QYh8Pk5KDu
# DATA IbpR93RLFgR6uF+vvkKH3Q0078j6SaHWSzcV1srEnZfEcA437AdY9VZKJWldpFbWbbekrIYa5dp0R8kto2nyd3EoVY0Zm1V8Cq19
# DATA AUYsVJ7dmKowevICFOJUdpzKjlPZcSo7TmXHqew4lR2nsuNUdpzKjlPZcSo7r5bKTjwS/IZ1D1j8Y/ub2M5d5TGV45LfKmyL+4dP
# DATA LJmex1JvqIy7nAxOHZlkXqcnIL/z2Wuvr75DGfWhdijqJas35reoAxp0F+PcQyUS9CGOcUnPZyg/OeXTOfqt5SzVvL9RZ+CtQ2l8
# DATA 8AxtTQZlslDVN9AP393m8a+pKgxmNkXlxana4tEiLzONjp+99r518s4Ug4ZLVQKZ6JbO+bgj6O4I+s5H0IsHwtxZdHcWffXU4Ea+
# DATA zefhjHrJxgu9xSan4cgfE9DCmLOcLUUR38bDKMwK0i18IhrMllAuYk+T0XAm54Q1kwpvpSudlt31DDoXgfkZ4cuZnE9RgtKrEEKd
# DATA Cx9fn2kXkb81h0HVLqtV/nqFXWGC/EmxwSvicP1jzmdurvB2W9B/RpyOyV6cWVW9meXdAGKmRpfPRY536w4zfNpPrTC0A1HicCcG
# DATA NLmPyV03EbqrIZXT+p76vPluOV7PLHf8afOdPOYqmtlBtPk+Gbe5/PxpC6m8HDTVdO6CQ202d7iYLVzuBUtA/Nymdc1/QbSehzo9
# DATA D5BPus7LdVYi2+SwvhkFBFWz5aVLro1//Yf/YspRzrhV/3OmKMWYMwnnOf+qWkrkPWnpEhQJwGgJUzHMwATPXNRgK43JClmUKZzP
# DATA ySaZX5cGZvQ+msTOFnL8H3ysC/AfaR5a5qrmxQ9NMntCxq0Oi6uYl90z85PPumvkB6tN4AyXVVFMzeijl3SBY8FsKXSvJQRQZm29
# DATA VBPlhnrZBvq7/765gbTRS/O8h2YgQ850A31yklAfTWlg8/Qpv0xBEBqTljNEIsklzWvee+TlAXKmybEQUlAZmHAAxAZHEQ+raCDZ
# DATA P6zaKdLsFqq1nr5VTAlurV3MsHDZZvnP/21zs6ghRlpF6EAHSUqTEdNzZmoiLJd5mtNnTlfmVZZP3jxExxoKdBAG3xGN4cmJaqIi
# DATA jmRqdobFBT9oXY4XANFP30p2iW6tofJx+dIj3G82t5Qe46WpPg3Tqce7u/Ih7gTXRBxneAwubGqZI2oYXr/AWBeJu58NhUojYvZY
# DATA 8ExHM4jgSAuo2UA/YuWOeCGcHNgda//MqhNP3z55MW6tdZ7GA/3f/7y7B3oLTjZKxSVYPOBTxtWUr/ShQtrcpcIJs5eH3nRJ/mcS
# DATA ptgnNwd9Mira+5GAR+VgCCJBw0C6DVr86VuikN0Xoav81127yoNktPD6MPsQrZMPa/DxfaqiKbhswBkzIM+DyQEzQofDn4bYn6Ms
# DATA PkNjpYzH42k8wXkD1BRYKgipf76Mha0GLIhMrCINqBmhr6GrFIpxpQYqgkCJaNog0FyR6r73YaJjj5pTiGcfKiaYpKLKCAed8CCu
# DATA G1YR/zyNdtCrQe7ixLldKO0KoTQXOXtFImeX1et+LtgdC/svt8t2y5ybHOkCWzUJUR5xUGujcvdzygL5ApGmXcQNbe97vAkV79Ve
# DATA cu1a3mtpRDcpeq+WXN1m2LEl+IJJUM3zDSU2B5MqEjsSNsiTxAQu8iCTUu1TAeEpRLkNzV/e0BVvmYl8KWgBKRnsjJAiZGUu7DVW
# DATA o/i52SZzPs0rcYF/iEjX7AiigSIwLrw9hgrcYhbUwjeKM+vA0IkCVuekojaTqMcxE0KsC2ktzHuAvj1sxAXf5nHBHmQzm1QWb1cF
# DATA J+os7/DCXahrCzVce5XAo52Eg48OPu4MH21bc+uwbh32KVHjRpB6M+uwH4jup80UnSsePhulittQCee9PzAvPjZYWOZUP+Xy2urW
# DATA lfXCfCEpXx7btLZoL2/YqzWb7i8F2ktLCZueKoR/CzHtTU+Uw5TlMOum58rRs3JUcOPKaaEVeJMVcgpzGsZDtgdZaPruG5q+UjWL
# DATA uhf65bLnVLTE1TlTrXReXgTHIXOtv2cjKk/r3tOgbmMqCZnpV++gIs6bCqanhQ704kqIY6FpwUqoc4z0mUKqycR+SzTX/kRmnAzB
# DATA Iz2TMiKS1H/MatWSoQKlRs/gubf1QIKxxXbPniII4QmAgezqqU+BxGXskXXHoYSWeV855QTE3VigUU/cSVYbLp83rg8a57aW7y2E
# DATA jqceo6ilSy18sQb4y4OSLXFApkJKpgVtwP+iRPy+Ofsz/funs68hw/e1h28sy/cNtP7+fPYVRPlW1QH/+9lfWPHvd+rur8/+4LFQ
# DATA 4G/P/nj+f579/uzL81/Qs39Uif5BSQj+4fyXuEa/fXP+hUdfoEgoQoBQJkQe5DkIFrJu4F+cGOCLgPoLY/coOiHswJPoeQjqWiUC
# DATA gFF9OgJ9RB+UXVoGhAY+rMreV7K6SZ81D9Tw3NeDlh6zl3N+DboQp0cgYyDxk2ixnG+VALwPqgtvuMyw2YX6sxMALOB9PUrctv7f
# DATA arPcnPofIyxWWMlvLdhbWc/8TnQazeOI0Ia+/x11wQPLECS0k/SaZQCZPYwloZcL9v/qjBZ1MacEuGsTXr8UII01WASnPj+LRxh0
# DATA WAyeRZyxXS5NHoFDJ+KzywLlAVhhhTS4DRbYwrBk6n/5MVObT/TeE21oElIlJM4aN5jGxUezFVnA3c1yM9ZZ6XjPShxw98I4kUCH
# DATA EK4PIWhpwCsBg1cjCHhroOAGMMFOkODSiOB2AYGYaLk6DAx4bnrVTUgCWqVWy18bsqjFxTh88fDUO0rD4TJUon9ZvvoAGsPiGhtL
# DATA DRYXJU5l0yeW5o859IS1NqZFzObRAJ7fQLGdxAGNX2dmbipwJvvoqAJHkC9jA6wmoyqMk8dZsqGaBxZbHJ8NBTkgRscKeCoPSlsN
# DATA xZ+ndCnjtVTV2gq+ySIhZ5ZvNNVX8z6MICAnF2TT3oMlYEiaLI/G3nJGzbSQM+z84szJCDoZQScjeIMygju7oZ0mSZcF1Lc6R7jK
# DATA FOE6ZwhOVdCpCjpVQacq6FQFnaqgUxV0qoJOVdCpCjpVQacq6FQFnaqgUxV0qoJOVdCpCjpVQacq6FQFnaqgUxV0qoJOVdCpCjpV
# DATA Qacq+NyoCkadaDjyr6gq6HeDqBm+QKqC5RXonTQFi+J5vaYlntepG/G8TrFeh4OoORytUd9rB7b6XjNX32v3NtZt3jBTv971Ar/j
# DATA +X7T63a8XqvqtwLPb/rUXnQ16HjdbkmWr9PudfvddbJ8hSzzPszV/NILLclDv2Py2yoKTNaj9qCz5vkgCPLnG/VcMrG72/MNeaWq
# DATA r1aQ19duzzdbVv4bVn3v+P5W15J8bDY6l32/37bb28/z39gx/7a9SNvy483dHm937OLbYo87Vr88oorf7l32/cXaq+/w+suIREon
# DATA 0SKRMpZZIpGDTjjs+EWRSPOIEYkM6o1+q1cQiQz6zU67lYtEDurD+nBkRCKbg3a328xFIkf+sN0d3bhI5AzjeTV7eJqvc8gRyuPo
# DATA GtYdAivUoTEX4wfzWo0IC9BHXkazGUzr1+xhURVuJ1MDd1ER31up2HdqlLObYmUho3rRQ+kiSgvqe1SVPN611mptS9XQs6tF3ebp
# DATA XS3FutGzVuyTLwRaS4KOW3YoqP0IUo5qRj9MowOQXm5WaTT1UCkVdwv0KzdyZWt7cTDFNJngwRUzEfgU7FJTnIJTgXQqkE4F0qlA
# DATA OhVIpwLpVCCdCqRTgXQqkE4F0qlAvmIqkKsijtPw6C6gHo3qOGNGRb4jX/VJFlSCklz8wGYUQK96nZ4mW3gXGyL3/P3XP3vtf/9D
# DATA jRUP76/lGeBn9iT9cC6HDfBGSmbfpBMgnf/1paTzFno8H1+ahrPlKGSefjnVJecRqTvP5egbDlWFIrkQPaIb+fAnwYGMXFtBIbFw
# DATA Rsedvnen7y84fb/mCJc7i+/O4j/NWfyNfJw3ekZfGBETPoicH/cWt/Jdw8/57OljboOrU7wdaFRNFkZ8QFahzr3pdF+pJOoeOuMA
# DATA SE7op5Mww5q5YBgtO60ik+Q0nsm6V12xTvIqkOKbxH4b/nWznqJxyrapXDbfViIm6/Y1k/ugtS7zgZX1biHj9Vprc9aNv7ezri8q
# DATA O9obRkdpRFP1C0pgpWVKYF8zJWivrf6GXft+sKXyNzJ06l4Ci5YB4kVl57Q8Lush0p2p9GZ9xL0A+zBvWqzvMvSqGEfW+6d5J7dv
# DATA YJJ9oc+X5o6yhQwl8qTIMxqTyNPgm/unIuVYGJc07wDzV+jUaBwhEKgAIuZ7c4ENwxhzP34MHMJMqXESnorjkeZk359pYo2jZUge
# DATA ZxFFTA2uiC0+pwGO4BeO1itSkDU52oHA8+U7sF7yig5ZO2R9AbIugSaHqh2qLqDqzdpKzxPzVbEXhKa+DPnVD6G/Z9iOsIqdcx0x
# DATA nwxC4hXD3yTSxdE0zuZMQeN9YtRVGLwzb06EyNxJxMqsFU/v2YBXiuZYxk/pEdhPGVEXFRxXyK7MfeT6340V9dE4SeOfJYbyRjH4
# DATA h14WjqCvE6UEipiCybRKNk9yhnSmKGLSKDWLiMLslD3vOJlGIOXh2QThvoroZAgVD+4lb02ONQaE4MEqo9rCKoJiA8dWhQ1ThgK2
# DATA GUY67++DmKc4AGLrhGLtgR5kPiAaTLSchQxsyK5q3pvxLIEN0TNaZlcDgVn0aMFAkpdUUEFqHE0yhK3UCKsgkJjAlF9mCYWuAxNr
# DATA y/bXtjDCJDnSJfwYJ5ql3cSsCnO2GAuyYP+Ic7Iio7sgFF6TU8WWzyN+9lAsLfcbelOk0L9mzP86AlU7F0IzkrLoKcuFeXwWDHLb
# DATA qN5Ftq1QHwmdl/SK6FRRZsFTz6c8hEkZhRVM6Gf7eXtwADAHp+HCEIbl/ojqggyWyigTTsWnRFWGXa4T7C9hU8YRmtQ26NMMsXHO
# DATA zSNKYEHgMB5CDbbmvZ1wl4T7M8xkIIFTgHGEwS+1crOigMTI6kLeV5OXfqgae2kx6Jv1FKNJaq6IkziVC5pkX03Ois/zj8Wpl16c
# DATA Kkyr6jwFUuNZPpaxYoFYbi5qr2j2n+p9vlGemISnSjq8CFUyGgmv950Bu1CW6xnGUxl/rvcN2KZ470PtO1CmeTQbxJPrfQvv4X5H
# DATA 9yC9hGaPoNf7vpYIWIwis2eIOh5jyRn1tuK77iwnN6ZB+/LNr5wSrZta7U4Z7CZSL/1E6rLSs88XhbDZ03sTGqblyr52BdM1TMcX
# DATA 65dOCgoKwgHMYcgir/AWed3ni0f5RaQQ3VFuwStsLNcgPKdblXoxk43ayuQ4n/ZWvCMwNOdzGszCvBATYGy1MvPQAU2Bbf5YYW3F
# DATA pClblGaleTShFEnQ+FsIdAtWS+jlOLqYSBo2OQ3nWshhpzZY06IfpRFH1Ats2FmUZVqr8BWCbrnCVT98GKUFeat/OvsKqlPnX5z9
# DATA WWlQ/Z5lrr48/z9Yrup/eud/B5mps9+uilv9I9SqWJAKOlZfnP9n7+x3578++8vZV+e/okS/rnhn/0K3/Im+/wLfvbNvTGpQzdos
# DATA ePUL6FrRf52m1YugZEs2jOcRbCADYwrskOWexUUQ2orZEwwRmgBduRqcMCeTkMaMgxY8Lo2UMM9QLiUY42R/rWjk0ciRcaRrq4TV
# DATA m9hAi34SYbBwAlY2AJVB4LbVq8otcnPaVaCEHpbeu1ayik3M3Pg2G9zNiFWR15urTb+wUmwSTobhKe8jJPt4GDnBqova7dp1qt5E
# DATA N+AWmEcpzooyYz2O441YYFtOX3qE3cFlolZBrC14er0fZPlHaTSMI0SjoVFAY2qUItqVL6eocTGeERxaSg1702Um45nAsFNR9R7E
# DATA 82hFxWoXS92MZ0pd71mpV+1SCKdb5VDAlVGAlqm6gvN/JSJPt+T4r93v7+T2d/X6t+X0xRiLpTdO/ll1lptQnyoW0RtHkznQCQEP
# DATA SDCbzOUFTseni/EUK7JS9ANxtSB6xwmXBX+AtDSqRVZHacCEmtF7BPDDY/KTma6OVKjNeOsB1mTTJXMpUv6nsdEF2q49pXZHIMIU
# DATA YYk64jNd4og59xucuYQ4LEDA8kTsCzKBEFX0/2EBXvA+QL2JQkkB8UuYQAFSU/QP9lQA5+k18uUiAT3UgJW6nMCUE5hyAlM3JzB1
# DATA kR/ZaS6zO9S9RdR+FdB+PZjdKUk5JSmnJOWUpJySlFOSckpSTknKKUk5JSmnJOWUpJySlFOSckpSTknKKUk5JSmnJOWUpJySlFOS
# DATA ckpSTknKKUk5JSmnJOWUpJ4bJal2o9kOOldUkhqNRq3h4AVSkiquPO+kI2VXStD2Gp3u59Vm1e92Pb/VrAb1gP76nk//NHsefS3W
# DATA 0CDq9hutVT2oXscLoPrU8Px6d1r1A/qnqb6WhKCokuuD/johKL8nCVP5Y3LcWvqoYUkvNVptq+mVDpKIEhWFq6JmGLWilYw2O74X
# DATA dKnYLc9vBNNGt+o3W+rbSj6jfn+0Np+NVfuqt7xmqzVu1/0P/GbgNbv+uKX54iwNrFYziNYluWqx7SbltOH/qNec1r2gVaV//O40
# DATA oNdQs3TxuRp06cvqD6WXdrvtRjDY8tLLSB1JD9FSR9LZLKmjfr3jB8Oi1NGI/2dLHdHXcFQvSB2N/OGo7+dSR50+VVVopI6G4aDV
# DATA a+VSR91mq+63blzqiHeYVBl62FpCKrPF2acPT+jJf6mb25MBW9NIZgbbRH7Yc+Vv3kF9qBCEa5sgnCy9rQoUWWmvBuTZw8q2OXoo
# DATA erirOJFGGkE5Ae8S/nrLY9ud90YRIqsF7VigJxB6c3lKjdtBq3ZU0xbrZ3NxnJKQUxJySkJOScgpCTklIack5JSEnJKQUxJySkJO
# DATA SeiVVxIaKR0hPnpFBa6c3B19Ry6NT4eyegixHwI3lcz8lIWMKPnqqbl6GtGIrC5r9aF3kS4rCI1epxo6Yn2gTymHcvGkKESkfn9A
# DATA yfPP2dqf35uBFAlggd7H952uve+TZBFO5Hwf3/VBuBjXOG6wN3r95PXs9VN1s60zlJ9kcUel3VHp4lFp61yTOzDtDkxvpvJ7Dg5S
# DATA 40zqKDfz8NQL8XuB3nzBzCdiz2gBQxEOu6ngZ9DmTSbJyfazvtP4ER8/nqdJMtLnj8Ezbjoq+V9sRVmmUfYU3ObkEdNTFGVBVYLy
# DATA 6eOW971sOcegGg1Vj44zo3xEyEYJG6Xk8GCdoNObxAss4iQ0eciYCVuETAbpcto/BDdMPOPz2Jk5VD1CsPeYz+9+ihBugcEkZU53
# DATA YdDOBknCTwyWc9Bsy7nmbQzabwFDpKeyj85jF5UXbQSSdbAAIklu1VkUDTM9nEl5s0UqcJnacZxMhnzWFTmnwtIcmOnA0Soj/HZE
# DATA WZ6cMlG4qTbTdsKswzTpOJWuWdG5DJjITZIFik6X+snJxAsnWcIHg7dShL9L5s1dR45t01uj1Go8JmzuM9rk6tI3x5k+RX8CW8Tw
# DATA zOQ+E5zvxThe85hRPR/JB9iQEoEePZ7wyVycjc9q3lvM1sy262mBGpgDZR6porThEBuBOC1zDFGx+oeLi0jdueY4zyfkSAyvILaj
# DATA 4vy7h6M0eBl1nXDKryNHx62jKOEHy4U0LrbVzNVpYOGJN+e9cWUSKxUumMXPQFPP4jiZYTR/KOlJfIVTJGg4saskNue5w3R6NV7z
# DATA N4WIGlVHnf/SxObohNfNbP4xKh+NN0JwWkanGyA0z7UthfAITcFA1Mv5CG6A09wwMzKomam+h2EWPu8GKM7v87BvsJJik7g9JvCX
# DATA 5yB3noibUbgZRXFGUTYpN61w04qdpw8bpx83N614gKrI5XAkO3pK8dxzA96GRKkE0ugyR768vaOLZDH1A2bAMhdydY76VQRJ65tl
# DATA PfPQHt3yff3F2/v2RZm1HzQZLlzMVTy76/LcbFlZ7u2qoMrxRlYomSx2yKW6PZd4Vd8LkGola3ZlNooKqVuyJkFP+rkQldwhk/pB
# DATA k0tzIce1tc5FGQ22ZXSjEKrMX+GtrJ724qqhSleLsyLZkeEsfZfGFuod3pGZi1e8dvfbnrFbb0qQOvMaTXXPCeLTNMuniXR0lGKg
# DATA 5Ke0ZBam36KbxTfycMRfFQ+bzEyNyGnMbLXxwAx1eGP0SNZM9JQBy2CY1COtEpUZ03NZY5kmsM1Eq0yellUITPrzaYnkTp0+iDQL
# DATA 2g4qpy8P9nbqOw57b4/mO6D9UgLty6rsPGMiVN4BnG+QXQWgtggNkw6GOoJt+EKlCJtVaJ4pfeoLQSvI/71mTaMS0et1KxqtUOWu
# DATA 1TPagbzW2kedU9jiWwTiyiQcVYyCDqOsZTZWAKtkp9gpLi2rdou/MW7cezeNsW6DXYocRaRL0KiPHwHDcPRfznOx2mFchDs0gcQs
# DATA MFq37KJYNYXIVPhJ1UEG3sKlIE8RwNC01IqoGtRismvn+wHWrJBzwnelnAvtrllUodzx+oXpE8IxqpdllAYpjpNhe7a1WsT0qbz0
# DATA hLOIWzKMbr9jbvlY2yxh9V/O7wOsBKkFOj19jorkqGFxYY+XTCZm1Y/yqMQnsQKBRbDNGaWXravXV4a701IOIuA2gA6PpR30X8++
# DATA Ovvj2TfnPz/7GqI/Z78//zWL+kA96Oes4fMF/QZ1od+sigetPHz25/NfQ27o52d/Of/i7Muz39GPv2INoj9UPPr01dkfqvTE10ja
# DATA 43u+oXvoHSIttFFMiFLHW76kN9CNTlDo+UfUPwR/Ga8T82ii1MJOK7IgiEsy0KrdqWl0BP1lTecsC//KXo1zT5m0uaAyTaPxVg2h
# DATA t8ahsBpYlOFOR8hC12pIuG0loXXtcnNqQrwhYJzMzY2fqgvrNYVGcT5MvxsvTCT4mtWERNSY8YLEiixFn1ddR2iXFrt2NaH7ngiv
# DATA Qwi8ulj2I9PyEsGPsYd26slO8Jr3QUIWMDNCiNSIx+B7B6UH1giYwwOwLFSbXUJ8nsimjxThwynrMUqwjsGXiDWCJLYsHrTdJDeD
# DATA mDX97FlJB20vghMNcp7+Mp5e6wRd0cG/GqGz23LuN+Lbd3Ltl/PsN+/YxSxXayDf6Hp7veUmhILykoFEixLIVvO8QMQNmzX15j+d
# DATA 36UpOx9yYjkR3YBQgIn5d9Y3wRIYq62oLaH8lmk4o9JlptxSWpO8yAxN5zSEzRY7yQYBXy1wkB/1QCmNUhrtcqcfy3K/XthCMkwm
# DATA xyJGRgEojaSqjCTyqQgqVyxPn0DmJxmJdDFeRIboPVig2DFHPOKRR73qoaihnNBAgT2D6IO8wSBF3emAqFMPcupBTj3oBtWDdvMp
# DATA O4qaX4x5bxm8XwW7Py10d9pBTjvIaQc57SCnHeS0g5x2kNMOctpBTjvIaQc57SCnHeS0g5x2kNMOctpBTjvIaQc57SCnHeS0g5x2
# DATA kNMOctpBTjvIaQc57aDnRjsoqo/qo+CK2kF+tzFo1V8g7aDVdeed9IOOTJF5F2FRa2bYioaj+iatmXtvDOIU+F+EfQIpiBL26TBJ
# DATA A9Mb+L5SGCrc3q43L7jd0vmhtD26x6Pfqn6P/tbp317r+3R94vfqdK3tBX6TrrWrnV41aAbjZu+DAIJFne6405z6jVa12Rq31+Wk
# DATA GWzKuBIwunNUMKBm4CMz9IZp1ffqxyLRs6Uao1G/114vkVRfMU/Kcyuoj9vN+gcodbPXOm7Wp816s9qs06eyBFEv7PTb65IOLq8G
# DATA JDav1YCk+1hqQFSMQadRVAPyO41us2erAQX1Zrc1LKgBBd1Wox3makD90bA5HBo1oFaj0+9GuRrQaDQYdQc3rQakQMn6wIcuawlr
# DATA KU+EjWvV7SjEo5vhdvJ7y8I/ZqK0blKkw2iY61aatSbr/wSs/7O6HtUuZkqDG2uYFuzCBaEaD9PqEabG0LOoD6OjirX2bn/2gt78
# DATA UeVbjXqr0+5z2G+/sjml3iWT0lnO5tHgsqpEGvMiergCqawVuc2L42opXGLC1Yx+mEYHwzB9uFl7KK/hip31zZijBHvFhhg7OSUh
# DATA pyTklISckpBTEnJKQk5JyCkJOSUhpyTklIScktArqySklH4+sY515ee5i+e4yjI8ohskp7ypjrS6EHYEoBtBnWcwrbGYz1vJlAnQ
# DATA Vw558/E2LCUJW1WIgyrJTB1f04S0xYNi0kdlIqdPWrgzzu6Mc+GojTvq7I46X/Go80bywZs5Av1uzFwXfJaWQ5Dl07P6KPTzRrdx
# DATA G3zcyrnAdMheFWU4Srk3mF5E0WyeNQNWfsWQNHfXcnO3bJJm368XaZpbW6iu2fmB0kWNXnzhDcGyhkVZ7skJrvVDbyQ8mNoU0m1e
# DATA 7vmYxj4lL8R28sadRJEErnmizdVFvsW74y3S6CFzRV74WItfZMOAKQAN0ycXn70jpdmBqPodbZ8wWQ8m++KyVH8QhdkSpNE4WDsI
# DATA 05yg+sFCKPloJEmShdwgx5pB6xMegewZ8agT8lk174fs3CbRMRkNBkAMqlOVNndjJU6TpIZ4KE0ITta8j3kBQKCRPMB8i4rYj9zJ
# DATA KRqaGiJeFOirIaZVOLYv50i9dIkz3jhyHeKAPTgcjT8HfyAhNrJZbvyMZmfLbB4J/yEzZoez5QiOOMVcShKELtIwHo1wZdlnPvUY
# DATA fpoSY9mddVhPkRBQERY7E1y/LOd8Hb21g68WfHV49ZXAq5fltn7GlD28rp0vwG7ntr5P3ohBIwNIxrFZTkXBOgrZFo7r2yb7eSH4
# DATA Lm6C1nrVrq+d2notp9NV6a3zRX8NxwRRKOwTQVmUbS4ntWb4c0qQRgQ1eSmIXlfz3hTeIJolCVlNFM4AUT4FiZDQvWRwbiwzKgqO
# DATA bG6AUYS6Yk38TBguIcxDoO4hvUErhlzOcH6giVgMq5MJh79ajCeFmnFgyIGh0pjqonkumlccOzeiqGdMaMh6wBAuTiYT4dkvC3ar
# DATA fhJmOYVfzXtXdLoZJa2j5ytw+c3TZBANocYtVHRJ+vkykljO0+hz34+NqLNR412QB9WagNN4IVLT4kk95nLhHCy5kx+FyyPymh+T
# DATA G9ZqgRVOQGCJLPcoeQcMGOFohKAYh0rykKfx0+/N4O8Xol+7VGoR0bQfDUGCNoz6KXlkUUVmF8okgNihtFXKWrx/Ts8ocsAhmQLi
# DATA oMwpqKBBptEFmOMQr0klWKrIpwkDDCdRP0xr3vvAT8gmGSlVbqiEwIYhBhhIIvQnQrw2ZmK8dUSG/DGzWAslJJtB9fpzavh4BJ63
# DATA aYS1v3iwVYx8zKzWbDyzBSI4HEU2Rf4UohzJaOQdkcvSRZR9kt5kSZU6CMHYyHYMefXwJDyVwJTOp2rDTId1uPrYD1AyKudUL5kw
# DATA cCO+xCzch4rWEFSYKZ8sUIZrzLkgrLGA/bDeiNenDEQbo86q1OxpxLeAJpz1wXOiahBOmZ5FMCahwsdQJmH6p3hCP1d0HIoLkIvt
# DATA DMI0PWXmxvtUZyHH7VRCojAv4nFax+c4ZEq+vJI+jGIulcSJFfslQnJHSTK0wu3y1oQ6GnnDkfS1YhNeTewbffmUWR9pjPnupcW+
# DATA kbfrFvsWXB5LB1f8hfEMwvHR8AZEv9+E5r2iC1VbR25A4/vTEgvpjbyJxb3fR9eQMYb8mmzLyUQx53rfxqeAPjUqiVghmodx6j1E
# DATA tDhcLd1NKoq/HFMdS1wmCdPhEWLrtrzM/6tkZL5hUReow3zlnX199s/nX5z/elVP5p/ovt+f/VYkX/guVn6BKsw3Z3+ij1+ylszX
# DATA Fc/oy3x99sezLyFX8zV+quqnvvbo65c6KbqNXviL818qcRnKx/nfeawx81to00CFxonKvAAyjTOt2bUSi5tHCSSgledeCMH0W3q+
# DATA JnGPI962DSenRMOYu5fphXPlLuP4KHvaFS5nw60qM/f5lvzNTmOmMJszI8Ntq8ystsvNacxwAc1d3wORONX1ZFS+bwjuZyPohf2+
# DATA izQ8vU5pGeoDGWHsVAjMaaYBNMYzMTSEE5fZ3lTXripjBqFhTDCeT+wJ1CH4iqdAch8/8tguvI95e4CEbY+wP3LdpnLRPgRHu2b6
# DATA RpvNogVzmmPvB/nwbEVDZpvlbcYpK33oWenHbMu+U49xLv2pXLqWk7mSJ381YrK358VvwInv5MN3dOE37cHFFsvFzrdNPsMecxOS
# DATA MuWC5soyhnMizznVZhQqiRmE35huAJGuGTVpJqu1KIbRzxC3CumJ4zhluRg0lpaVoZKHGS7iyLhRFMZqqDjWS4jInAJtcWxXUjyS
# DATA bWaYJtDH/kQibkdpxOcBpNr1VjcVWyfvDyoE/n6hHskh/D9XSWphhqLMSJQ6sRgnFuPEYm5QLOYCn7GbJPyFyPZW4fmVdKqfCpw7
# DATA fRinD+P0YZw+jNOHcfowTh/G6cM4fRinD+P0YZw+jNOHcfowTh/G6cM4fRinD+P0YZw+jNOHcfowTh/G6cM4fRinD+P0YZw+zHOj
# DATA D9PuNPvN+hX1YUajUTAcvUD6MOU1553UYexqadQ9v9UZNzqN46DX/D59L9ZIv9PpNIer1dkKPL9bpwrtHAfN9vfpe/E5ss1uX+my
# DATA cFtKW0nDnYoOS1DglWj2im3cbJYy0o96nXKCQdC4aoLDei/otFcS7AbXm8NG07/eHDbFdK4vh3ajUFteQx1ajXLJBDe0stUo15JD
# DATA u1GuJYd2o1xLDu1GaUji19dTLpngxT3lWnJoN8q15NBulGvJYaFRWs3r7SmXTPDinnItOSw0ynXksNAo15HDVmD15V6xlf1GKUV1
# DATA IVW1X3b+7ahRkuJq95phc61Y2jrRsVarYYmOSfqpkQSzQIpOdUU/LWg9XQKtbs9KoNW7fAKFIvTaT1mE3RK4jJ6ZYDStZyZwz9Iz
# DATA C5vtZiMq6pmN+H+2nhl97UWjgp5Z1B2G/WGuZ9bpt9utttEzG7YHftjN9cy6g2YY3LiemYp6qA0NZiYkwXjCkhygsKIXepHazM+6
# DATA vFK5ZtG/mHJZx+x7EYHYOKxITkp7UdYkZwcieZGnmLpa9704G2b6sn6XnL6dJsdH0W5LRa1dFqetVMurznbMRNtIMewcyER+ZfXQ
# DATA b1iLxOpePyhGYbS58h7LcThMTnghBitudU/bnFW3PQ5Y8KzYzOY27KfTk1hV2/XNGmh2nV4Q0bBqq2STPFkOnBCaE0JzQmhOCM0J
# DATA oTkhNCeE5oTQnBCaE0JzQmhOCO3VFkJ7rKw7poa7q6TM8JkKXeEiqYs4uoeKkNuFdfMuDWxkM3swrfhu/TB+g584jF9/ff8xLvJt
# DATA h/Fo7ySeEboiHHY6XyTfBYj/GKIY0x9xOvuPdQ+a32WhNRYC2WsGvWav3Ql67Tucpf3v8B+Vhf5dYMAf0uy9EcjA6+8fDpPH8o7y
# DATA K/b6+4dPmDZzr//j+k/u3aV37R8K5RsufJuTft0/fBIRWFdccFZeRP+NE9xT+dinuxX76HxJXk8Ne08kezCOu+rnnybxbI9HK6pB
# DATA 6MOhM7yufpQF2r29sNKn5ghf71cIPeZIXpV2Et/diGYnMRpmEtsGeVe6B7UbvUnKRjNHvJYxvswIcIAc/X6OrQSz4d4k3j+UOir+
# DATA zqvSNHFXQ/E9v75fvAEuWOXnLdxbk9PTZGxPtGSdOfrpmFUcs8oqs4o5DOzYVRy7yiXZVTaSYt8A68rHoOPSDCCThPk+mLPLEK88
# DATA WyKv21CnYyhAVyUS5CUjLswFsnTqoXxEUt8LbLIrinS+JUjXtuXo/C1idAxfYPr4gPkHmqIkRqfuycXo9EMrGnFtSeqRQKTNWnLs
# DATA k95BdP2iO31hAyYEetGNzLD7yUk0oUH0gnuDurp3RhC4dO/u0nVs3ujl3KIvrGrdX2uNBvFHGaGHaGio9gy9DoEsQ4sj8L1MtcNK
# DATA crvR9jCJjZclyxRaviORUwH/tqBGcDjk+nQStSCQOFM0PlTEU08dujdkMfTOFbaYceOezf9DZWpQw0x0ozAis2vT2qirWmCyk9rc
# DATA y8AYkvsSBzod6FwFnTm6cKjToc7sQjz5zLj+HrDUEGeSQ9yQHIX5G9BpBMmm8SBNLAq8JSNUxX8XUu+aDaBuscp9Z5xi3qOUM9Qi
# DATA JUwlN0im0ygdxNoHMnJNI6y0YOPCztx/XLL5vQcSreqfImYWYZcJ3KgRUBLtX3Km2Euxhn9LnXdbhagqPAtL5E8KnCrMoX/MAZC5
# DATA wgefIZ0WcToqf7LcIISDOvNrsaeJ+UInSH0uIk/rDjNQ2k+tADsETdEXoDUl98XbcKAG528zgNt01yCB4gZ1l2O++a386+Zn2Ihw
# DATA 90f4sAVdimPWCE9CqDYkgZPYAu8KLYw9H9Kh1dHOXNKBBiWj3cERa1ndUXVp10VJDoh3w5h+LsFgtqZ0ybcH//rF/9U2pShnW9Ws
# DATA gmKKqpIMJF2cChgjfMeeCZo8GkmyE6JpXxW4a8jzRe/+cAhqPHpatIAG6Gxk/TxRZP1kaK/gQYZ/4h1ZEUUrJgOb0ltq3pvhLFcF
# DATA nA1lUio/vQtFGLykUScna1SC9LGTK9VryXquUL3NzdVbsEWpZeBlwfBUkEU40fV8n/VkyEnMK1JremLNtRZiE8Ainka2KNt8suTZ
# DATA M80vl4LoWQFJRfS9+/EUdTUitJaNIVbF0BuX/ABf50nGEL3mvQPxRbxmGGeDZYYG4pRkUfI6atn0t8vW7+a6VT1X1ypGfBp6F/ig
# DATA 6/Rt7O0Jvcb//ocGtJKGVCdYPJhBz/wE8kFkW0uqO2oLmeJnnk8N2kPQQtZfBhHNQWreRzRk09T7vhi2mC8UoFgnic8reghvHHpv
# DATA 2nfgDKGES3gmrTZ51bzv09eIDZna/9oM+cpVvH2EKFTzp+RoaZJBSaS6jg2cHVHHrwqfU64FBu5Asi8Y01zqUFZ8MhkL5G4YKeI0
# DATA oZIex4RQHvwQ3KU4GZgxb2loEglnWpSqIi+j37CEInnjSj+KhfIUemTHcUI9RD0cysjzfAwe7UsNHv9hGfPKp3beuhGkgsl+ycfB
# DATA sNkAGQNpYCTTIVS7l03iOdUndw4eWyB0xtObPvOb6oggGFTh1YWJlYcm7yhaSNNxFWIhMUumES4cLSMeOPB0PJOJCo1Li2sZPm7e
# DATA +b3FfgmaSLExbTMsSlhjcZLIgCxVi9E4EwlNIUqO4pS82wlS0XbMNLaxYfil6Tq6fqp6PmFBZnXGO2lowmlFGq2P1eSO0sYT0wQL
# DATA uTx3wEjBshMyvACzliu3CFdk2diGK+aKVNY96mBqgVcTCYv/FqhowVfqbmPueNIotYu0nl6GkEs+23IhFxdyWaOg4KIsL3+UZWMA
# DATA 5blSVCgcFVj1lBNba8GbxAsccWYmFJbEhIql8iYcgskf5PMkXLHPWoLheeYqv0g/yTr4IauSfPTl3hs0kJb7mz76Xjhe15WzfNa5
# DATA fLkQTmQ4LMtJrBxJl/47SGAd8rbT2UBnRbE85nE3m8ye22ONMIf1HH/h8qiVmHFw7wFjcmMiEEEOZ6dm1er7yQnkkE+V7XzX4wtL
# DATA RKcIVX3Xe4vuj2gwBRgCCMmR8HcxCYunbHCz7ERmDwtstPN46Zj592Ol6Kq1qSBGGxI2gz4uuMsIePWTR9GKXlTRWt6NWTCTA5BU
# DATA HcvBggopzf4qLDnZOpcJ63HbKpf/yLKU/wOSk+e/8aBIefa7sz+cfbmqcFm68y+54CXur3jnP6drX9N/vzn7g3f+q/NfnH2FJ3Dv
# DATA 17j9jyKBSbd/c/a78/8E8UqPPnxBt/1JbnU6li8AZPMyjvun6gCiGetRaJ6c80hQ82S3vJctZcIqG/JZt1Ye5A4Mn8HOhCMCM5lG
# DATA jTBh5Q6HOBmWFsa8eX6LiuWbQgMmUhlOwrII4aTT37aAZalJbk69Ejjg2BruleGxCrr8VH5CmaB54mNlkjDBGSJi1ypoybslxmHG
# DATA 8RpI/6hAuUIwTtRy1xa8dnnL+8ClR4JVjHZ0hYfNIQJsWiDIjFkCtN+OR6N4gA352LYsO24irQGub51FlAb9nEq4f0XRcicb3AxL
# DATA ir3rWela7lQIJ3DpfP1T+Hotb3l5F/+KRGhuyb1ft3ffyblf2rffmmsXsyxUQy5z+cz6zU2IXBbKiCl5WCwYtpVKAZDsdL4QVzhP
# DATA MfRAp24c9mNe+FtkutXoiaMjLLA8JDPIZB5PdqyWuTHdFs9sPPAkJoPE8pco/GVg/Et3lbhENRpNQEwbKP8TGupxhg1rIEraUeee
# DATA t72uyEoqS6oWwIIsCHEumSIFqaAOUQFY+cyq8yitMqqjFlhOeZQ9tGACbkSWqwTYNsIGp4HpNDCdBuaNaGDu7GB2mslcAg/fHrS/
# DATA CrK/JmDvxDGdOKYTx3TimE4c04ljOnFMJ47pxDGdOKYTx3TimE4c04ljOnFMJ47pxDGdOKYTx3TimE4c04ljOnFMJ47pxDGdOKYT
# DATA x3TimM+NOGbQbkSsuXVFccxe1HuBxDELK887KWNaUm9+K1dZbBRVxTqlCm/I71LjRcmyZrdd76ypcMhutoNxszmtNpue3x2L1Jkl
# DATA PFZWI8uFxxorom91K68lSbWVvNbbm/La77e7rXAlr0FAee22ryuvPSuvne7WvCoxu7V5bfa7/Gsxrw2/7gVkv9eT10b3WmygM+i2
# DATA Q38lr836ddpAs3MtNjDshMP2qr02e9dpA632tdhAp93td/oreW11n94GrOQotWa7M2436sd++/vdkjwuDaiD1tVE7Ggs1SJ2Mixb
# DATA InbNNg0b3R1E7IajVlHErhk1h/VcxK7Vabc6LSNiN+gOov4gF7Fr9FrdTnDjInbYQ1WV1Q3tXZuWfp2lVtdlzJnffzldunLQtZEv
# DATA tbYl6Mop8zmV3WKp7W2xVD0nzBNdXZVRsWY9zcBEQU25eq0VdTjE1LDgJP9p8O9GFy6ekU15XVGGE2NoFtXplNWsU9m7mmKcrBio
# DATA Rdy1TWBCe+V4wUaxOasFtmDTVYtx+nJOX87pyzl9Oacv5/TlnL6c05dz+nJOX87pyzl9OacvZ/TlmL1RSclxzJMK/R35yof36Osd
# DATA /asIzTHY/Oy1d9Txv6E5CYnDeqxkxppsgyie7HHqrKwm/JlZ7TP63+z+ArdJsuoHJcCmvrE4jE53SBNuj0/wrEn8TjkVTsZ6NGOP
# DATA YOTOHA+iO2i/+aC9O2D/Eh+wvyz74XNz8D4PbG1nQ2SSNz7NOiMPRcgCBMtj+r6NC/HZntN/wU6sXsS+kwcqb4IbscRCcM3EiGUe
# DATA hwtYEe8rgR4mQ6BapT6UcWKGWuijJaIxvIPBO1pCFKwfsTZYaLF+g/eAJuvw0967dDUByb1mPxSaKJZoUOwKZLeJJnCWE+Vs6oq8
# DATA AdXPZ8pxDr0vBoGnYXPRo7lMKxTLdJn1cCuTUqnLIXpti18w6/aDhDzdWJ1Wl82vmnz7wxB0i4amP41OwhQH6hWh6Ek4kaP5oTJQ
# DATA b4KCsE4CB9DjMBViCsl88Tz0ImSS1B8sFyiSOQRd5ihfzaOuZaPaMJOWYBUbHiCwCcPDl2EUGir1MGOWBkWsFbI8DZ9Wjxdbsvce
# DATA VG8ukTmMIiZjFpGGNiQQYGbU+GGqBAySSab0GI2aDieTPvROMApxfnHafksmP5LXrKnEV+jEup2Kw8gOI5cxcsmqHC2Vo6W6Cjre
# DATA iMZvjK7qezH3AQYJoSJ60gw2VGMPLe6qW+ZEvA1xYAnusAgO0GMaoebAUrldHlg/ZkYncyFXuG3WL5IIbtQFyO6gEixRJ0j2mgAT
# DATA X+KQEF5+QYb18ybD5kKe4db6DEseVZb9cpbrm/PMoTHbdGFae/ziOxKZ2r+wmosqzPp7nudgbZ5bV82yDpjRDR+sj7ldkOM8AZNp
# DATA 65JV12uzbeVamY/OdKuQ542CyG8u48nQ8mgYLV5cXeQPxA2Ldw/nfPSGF7D1XMoIJ/PoxadEFDuUFH9MD0XQ47rvjaITDmlz4Hhh
# DATA IqrgwVpDJH+UMlGd8f+z6FhrXhkKsB+qcV0PhRBcCyGLjv2zDMhr3t8QUhjyvIdGRmuYJdg/xM4gYV3TGpkSypaBlDsLlUjezNAD
# DATA UzqaZogOXLzYNGV7iUG47V0dCHcgfCVQvYK2HA53OHwbrH5+aGOVs9PdgGNg6As2CzzkdshXmV54nLs6RVFayVlM2dUYglPwdWJv
# DATA FbwOEp8LZSfcqwoios+NRBAlW8YiMyOHQTZxrl5ZPTl/KXdsUOD3YRR6FkHeeej0k3fRT55xDBVPSDR1850STpYpBD5tUU7WYUUr
# DATA +AcV2+dfQTmvjUvKSH6yWUJS16uISN4vRO4R0iaTgShtGqGZSoKpaXRENWbisxyHFUks+s8Ic2fFPksWmfGNdNtsEdOEWVYgeK5c
# DATA 894K0/QUpKzJrBgeT0PWbGTUukhPVZSYSVmxBzKVjCFmnsx0nFxNHuxOmq/+6C6Sry6ZPZDi5bcU39SvZlGkC7zZlztmCI1TMxN5
# DATA Kq3Q3JQv2czvbG5m3SlUM5ugf74kI3steMTQDf0+hliAnFA0WVNC7HqVI7Mk64ULQJiieelFEs8mycnkVCihU2Y2xuAKX2SWeqjN
# DATA eQMfBsixGRWfqgm3F+3WGrEwylyyHT/eImacj1e6x4r0iKJITiNosZLLmQ0VGTi3pFYCy/vpMA5pFjhlgDqKFqfkT5eo41gFr0Ld
# DATA k5XcmJnM86ILeddcHy0zSzjkfB9hRsoxN46AYYEwFsG1p+6b2wp6a+165TH4wc5jMBnsgm4Rdd3Im7H2dvbwdGX81do20qxANUI0
# DATA zSBjHE3jbM7c1977PGKGHCWYhOkRaKXBzDjLtE79SZLK+Cp9RQbXUQiJZIQFrqVfri/V8z+sfn/nYVX5LsJXoNdHUUPlqIahVrA2
# DATA XVLWvTFcJhosCg5FtIVPx4EcB02p9K3joxlCPTIR1QgTgRWmBgfoTOcp89XTqCvNzPm4jr63Q8FeiKH17UsNrZrWHcBkmIYn6CC8
# DATA O2ESj6yFahVc03co9BCF2BZKlQPae8E7Np7BjIYbS0OewXJR8zjkZ9ay1faAQRrOUed8JFTvp9ARsqdr160lvFKL3q6A91NFaF/+
# DATA mGIugTmIyNvHg6wogfnV+RdnX5796ezr81/R559DzxKylX+iPz+HjuX5F/riOlnMb87+SP//6uwP53/Pcpfn/5FFMf8kkpic9O/o
# DATA yq9YP/MPrJzpnf/y/O8goHn+S1bHpLTP/nj+nymJX9Lf39A7KQXc9HP64ff0M93zz/SSr8/+fP5rJ5P5QgRKsS0Nw5UaFpXlcdLZ
# DATA gcSi2IX1aXpQ4e9H2OyOKOoAknVKqOU45MhVaKYIJuYaeojCDcY1751H8wngCw2maCzkWgGanB14q37mWxPyX9ITkT+noGnHUPWY
# DATA cdsKmiuNcnMammyU5i5sLeQ1dRUBXFHcJNOOE3P7A/7qgbRrOQFJ2HUKaMaZZAXRQ9nZGOHMbwj9oNNo4dQzd2m7G1DO5FVSXi2P
# DATA p5jqIjVjAGp4WkR8RG0AO+Zj/d4HUZgt1fIt1dgSolCsroCWo7HSxJ4z1hnyFvEkUiHrlOPlBJCGy8mqnOZuJrkZ6ZT72rNS1Nyt
# DATA HE5S0+GCm8AFWmvzKnDglVhOvTUocP1IYCcgcCkccHswQOyyVAu23Obz1qduQoezVHwuNMLUrF1oMlMW39QMxXnlHCOIMVF6nPZB
# DATA Gq4tXno2zH+5AJ9+GypDYjlavjJ7GC0GiHvvKseZe3wLMVDmstz9TwUnDLEvD6xRYKih/HqSIp+sKeABXvimvCXDqorjo59nGe8j
# DATA 83gPl2ARHVQkr4TiSjxKqXXyRgkOW4VmGc1JbzrpTSe9eSPSmzv5mp2mQJcBzbc5BbjKDOC6JgBOetNJbzrpTSe96aQ3nfSmk950
# DATA 0ptOetNJbzrpTSe96aQ3nfSmk9500ptOetNJbzrpTSe96aQ3nfSmk9500ptOetNJbzrpTSe9+dxIbzZazWE7uKr0ZnvUGXVfIOnN
# DATA 0uLzTuKblHpMbtEbCM1Yj+tycCrqhr28YoOm8FDxL0G7qF/YG46i7motQxMwaIz9oPV5teu1fC/wPb/e4z+NVrXb9AgfV3uNaqva
# DATA 6VX9oO0FvWon8PwOfWkUG6Pd7bZ6kbyjmOegGeR5pvfleW4HeZZFWdQyjFajHa1KWXZ6nt/qjLvdSdWvU/Y6n/cos+1GNaAf2t2q
# DATA 73ernWqrVfWbvZK1+NEg8kuah/12OAqDdZqHzXVFaUruByrHHUuEsWkVpWjjw+5g0F+jyOh3vUbQ/bzbrjapJI2eV6cydT0/qH9e
# DATA pbZoNKmEvleSVgyjTrO9Nm+tbifPGyVsVXPPsox6US3Sbw6a7SsoNXLX00qN0ostpUbKy6C3i1Jj4QqUGoOoGw0tpcawPewMc6XG
# DATA zjAYhpZSo98adBs3rtSIve3VbZCGHK4V4xJsbB7SSMYWJUQpR35pRtzsftvDvwQ1PIYbeRLa31pLjPIrw8kdo/6Blb+1cwlOEYTC
# DATA dsy/jrt5DqKh6aEFwAuhUNXulxNWlPBXLgpZqpMW1Qn925B/C6tVzZaRjey0vr1W4VHAIpVZ5nz5cqm1gLVewnGjVOOFxqDx5Hor
# DATA kEoJ7ObbOZ1S0/AstjQZcjqQTgfS6UA6HUinA+l0IJ0OpNOBdDqQTgfS6UA6HUinAzkK0bnv+lXRU5RNxxB/JDSjJR8f6PPuJ5GK
# DATA Z7Lc456Si8QFPCFJwVTfxUa/PZ8lGQdT0X4sJKLmqlYqcuXiZIREFuTJ6ji9HLX35nE0iPRpRJyRQ/ywj/Yo6kDmJ2/c6XB3Onzn
# DATA 0+HlI1ruoLg7KL6dd/u5OUD+IH4kXahC/ml2iiX/WA5Z2sI35sijRZqKLjORQ5149uHqqWccBeWRV52dHiEVOZmZhZPokvTZhtVS
# DATA Qo/cxenmZIrQqH3O2zFn78KczTtK2BTxYfN9GC9x24/o7xbObHKKC5E//Eg+vgh82aYOLkkS+eZmkkhVm0IQ+SZOcY5wrBtOKeeD
# DATA xGYZj5A7mQrOg+N0PnRZacpzCgLPSTySE8zJglUgMnZNCEEhGW8UkR1NAIhowpLIwWMuiVZEeRruzKtWyVs7Vsk7mhOUfLKukDfD
# DATA CXgFmKuXs0udiS+YM9eyhMO0ot4I0WV6GjXFCyQ8r4PmHLlm/KEuSOgvlpP5SGx2HRWj+8El6+VHm+tFepSylOWQkUluI7MwpTmp
# DATA N6M5rYdxhoVBQd2KBQnQDOTiP0A0bFLRTBTKQEiQsY4IfZ5jvD8+1eDmGdrIv9/RRj5Klsxh8dPlUV4fmm16rtmnk+kIm0Yg00CD
# DATA wBzTK3QIVjNSMkZDghrkzAZUcZNxssSJt5r3CSYEzK3ATAmC644m4c8MUcdTss/mQ+El6+ejLdyzelCVGqL5tTfXl6SGPkqTY9gA
# DATA lZlmN0eRkY7lTXJkNOFyABaO+zNvOUNx9QgDgmAWRIUs0wTM+6CK5sXlZ9hvPt6x37BRK+YWS7KWGRmmyRLs40swVUwEPKR8Rhbx
# DATA fqhiDYd6ZAHTcixDKcMym4g3FHOh8bpcH7dLZfuqMDTkMNtNwt0kfOdJuJtxv+Qz7o2T6eeaso33sZgdLaLKyrta7r1BHbrcwnr/
# DATA JYprttV1ZSultTlULoQT/lamP1vZFykGM0iwc0hedjob6Jyok8b3frCyrVJP8lfZ5azH+AuXpuDfJwVlL4hPsNYLM44NyTxpAq/j
# DATA C/lDfHSa3c1zylv3ItE57Uhs65ktVWK+BeBgNlBtAWr/+g//VcMIfuU4ECo7QZDeIppMeOqihCaE0et7wJ+ZdyQoK1ywWsQQLGw0
# DATA Yxkvp33dXKGXjk8X46lCswxYeW5wFMvPgvyYjAzTZpCaWZxfHu95BEmXokauUG2lUU44Z9gA9Qq0yAzl0hUnYbrCqVtsUBY1MsCR
# DATA FateQVotKxmH2hxq2xm1rdibWztxaydXQGwbweFNku+yQNNI8egzmTvqmhfiCxy8z54QfhsQwDk/z15rWVk6EazI2HJYuFZY05Cl
# DATA frr8Lo2/fPabr3h7g+lFQvf6UTOcmQtmhUEOiJQl4/2i0L0tGV+v+ZvXX9SGAjuzcmmX3JqHTXbzKya/vevMrtp4Qb9/oPl/F8mi
# DATA YBJ7374o2yYRk+38ygXVXLfy3diabQVfzYKZ7ErlVS4x+Yi3eJiukFkSUbCwe2/ImWCVZ7U92Q6q5Zdk/IlFqmpOvluB2DuSxFOK
# DATA Pwm2YimtfAiwWal/mJn9Jeh8Btx+IMFUw9TMksMn43gS5eNEDLbaBfbqpEx5a1Y6qDdHOXkz0wOrFU5AXNm4IlvfCOqWTEDvtPKG
# DATA SqrPjAaaOxhDqjX2UKmWU7of24PzdJhPehDOwB08pwLEOKcYpnNe6OXIMaTIEa48GUcC4POBCyUD0TSPa7ywRaCj5ikxO5TQEE1n
# DATA yzkNPYo/uEgufYfr/VVBz5YIF8/ReQ5h63D9A2twfXX+C9G7gnLWN2f/rKS5IM4FLa4vVxW4/olu+xoCXSKtdfYvVjr0iQW2/kj3
# DATA aJGtP5//+ux/GpWusy/pxq/5Xb87/0+s0IWTDt7Zb8++OvsXMppw4gS3Xgj8z+De2roBqcA0gbzrFOME25vBMazUmoGenIYkZu+j
# DATA kXEmrN8nzBsuSxeadruidEOP0NnHYR/jlMzWhQ2bbQZk5/0IM4RtYluf0l0mQ05qqwD985HhttW2Sq1yc1pbovZt9J94S7b1VuvO
# DATA n2bU3PrGooFdp8RWKMJWWlxBLRBKYZy81gXNde3SWh+FBDrxM+W6Va/U63X2GlQBNETVvI/IgRjUwwoWPOkah3OsBeud/4uwf4hM
# DATA ihx1ZkQo0FzRI3IEOFtQ1tC60Nw2w5Ri53lW4lkXFsDpZjn3ft3uXWtmXd6rvxrBvFv06Nft0Hfy5zu781vx5mKNhaLbMbrnqQ/d
# DATA hEZWoeAs8ZMpzXa7mDTpDjO1aDbEolkfyDzETuIKFTSGpA91mpiKMImhJTUb6teOwniCeOUghFYRawsViwVvG5qKnpKD0wvM8Syb
# DATA o0gIkVIP2VUtK0+ZOQMyeR/ln1WaeCv6mGwO4RW6yGfK+bQ5xzdmWOHjOeySFaLmoQRgkyFLZgksyMxZcSrRg1MCb48QKYuHoTrJ
# DATA HgkwjDLsQ4yzMdYxQ0Q1BqK7gnLFI2xAHIyjaejxzndW4ZqzL3JSWk5Ky0lp3aCU1oU+aKepzo7w+fZmAVeZBFzDHMBJZznpLCed
# DATA 5aSznHSWk85y0llOOstJZznpLCed5aSznHSWk85y0llOOstJZznpLCed5aSznHSWk85y0llOOstJZznpLCed5aSznhvprKDZrLeu
# DATA LJ3VHHVGnRdIOquw6ryTcBZXLOelxxUn0kx1v0BH0fa7xQpv9Hqba7ze6DVXhZx6AUtSqaQscalOvdvr9deJSzUkkUGcMgWVelnb
# DATA 0pZqcD75wFy3qCY17DU67XXPt1o7Pd/r99r9dc93m7s83436ndAvV8I0aDa8IGhXybBbPTbvYNrwW1U/8D2+VpVrVd9vVP1mp9rp
# DATA eH7Xt5PmDaMlea7usDvsratBlgsrWX6n5zUbPhk8Xu3Vx716KTlTdyvJ9a4ggcVdSEtgSW+0JLAa7Xa/E1xFAqse9aLQksAKKKFO
# DATA LoEVDOvDZi6BFXTbfrt38xJYNBOq0u87TdqDgHxlMW5V8DTi8XSKHh+QM7pPGsMp8KkLrBNIdWhlXSLecvK4FDKxfMDK3WEJ9hso
# DATA 3lVQPH9Ae+3yPHDdnE9HCbscJZTVQcQJ1yy2tYuFKC4EyBzRsyc+CsjlTxg3uGbFrizDtTbiow21GGHYJNplgscqO4gbW9Mv/n5B
# DATA PRVf1EZxOK5Y2Hqy+Xnjpy94zYYp3GZZL2PgO8lxbTPezdP6kjGvs8nl5MLJJWfB6Xw5nS+n8+V0vpzOl9P5cjpfTufL6Xw5nS+n
# DATA 8+V0vl4xnS/YgjohHw0PbdWvBZZMuSJQurti68kyHUQwELaqw3jEIFN1zHutOgDPYgyxgnfSNEEe31bIC92LIA+N0emRjMnmtXdL
# DATA YNqaEzCErWByURH1L2xr5HbYF80xkwh9p6His9cY1wg8997Nj/4Tjj7N1owF+4dPGKM/znODrZajeEbVoVTNmEZU8T4cW8m/hcGH
# DATA uitCqhWcY5yGcoaKWx1v7WOPMs0v+UVW/hShLg01OAn1YWLwqXeCM4sKfdJvnEEya659nNqp6h/pl+9uwx3chtQ+ebnu5iXbf1zI
# DATA jJBRmTxokkb1JpwGRD4E9R8+MWD+s9dM4jXkjd5qLrxOYxVU2Oga9fb8GOQduVHXBp89KpdXFdcY29b+wuVc13i7JUOTObyeEmK8
# DATA LHW2Jxh6sEgnNOX727+Vr9gMSF/3/+qv5Ds9SnX62WvvsMTDa/uPNyBvBbppKMwWDxix70mjOop7x6ZwJTYFx6LwcrMoXJbd/pmy
# DATA K5gArJRIyPosJvdFCHO796Gm4eaS8kHWJagt480FeVuf3c+ZBySXeGjbgw+43/I2LywKbXyqUB0CFqy+lz91BznVPIR8NHYjwb1R
# DATA YlJUCNSrt5PbP3dkEy/A4Wr+7zUrJxRJMa5bN6HMNbJWNeGyLFmfprGCbvGMtRoJuwHMGJYswwPCzGUZEPAJiMymS+FwOOU4dcUQ
# DATA 6IsxKuNhQ4GXzITR3uL0AMdByIg+GS1YXCmNOIzOClxKcIuBvscLg8w3PosecYxXMWtcqGP0cpyTNyk4cOfA3U7grsSU4zizHGfW
# DATA JVDdRuh4U1xa7wlhExm2msurIAKbea7sc9uMjbdBcq8iC7pyddHf0DsxNOO4vg2s6RIpw2UOlhUI1qkiJxOOaLMAAtaK2bv9FUJM
# DATA hxjT5NOBuqAQtXyryB8Oi6vbfuxXgkrjJ+QUdY42UMqroBq96z3+xCZblCA2t5ixNX9oRQE4YMmGk8TjrSRbhIebAryhe1i6c0Uo
# DATA eCOZvIlh5abz4vLIY8oj9FIKI62jOFsagrO59JqKojD79+Fx+ECGWMVmBoUVHQZFN1H1wHxvJ7MiF5qwZoUQabFDcoofixwmSM9E
# DATA ImlyqgKhpruD4UoIuOjpE5zuYtfJnFNW+K/mmeaCRySMvBwslkqFaRJPcZE3GoGwCiRxrHYB7q5MZ6VkCPlUxIbJ+dRCWqsYOsXc
# DATA Uq/wm9ChmvMZy7mYdv7lQKi5m3EQ1UHUnSCqjUUcQHUAdSvwfNZkrx8WOskMjm4RT3NRpgeyTMoEqBVLBVBK572jaRBBsIjjO1xd
# DATA 9Du6yjBhXw1eTmYLDY8oX9hyNjs1fJA7Mrhydk1uRAmKrACEjgIIqLNSv4+Y3xKDx5ponTpxvAapyh4FGBh/UupACsnoH3NwZa4w
# DATA 9QQk5yNOR+VO9tyYYWmzVpHZ+MCiP/K5iCutO8yQaD+1AhmxcwDeEQOj3BdvQ5jokTqWvPkui8dWZBzN1y0pR1l8xGV/mz9twa5F
# DATA bXDZSWADFqVmvgk2FtoYu6uls15BgF3XxiUF2B8/2azALhUrCuyYxEVaI10F7U+1Evsn2DJKJU+XmWz3YgucMXeqItLFHAjKnHoF
# DATA OsYmjBAbKLz+koCuYkyNBzXv7ZgJVpdMtOtN44xnj7LXBduVWEWUN4HINe6tvDIsSgyQIKLXpUqf7aml7UsWdMkK/te//+PmGi5Y
# DATA o1Q0U7qmkRD/Iq4aD+KFkbznX3L1Jea+JVAtXKrJXJ+6X5C1pczji8Ori1jw+f0RHwqnucG0Hx8tofuoQr8VPdyJVJSoP4YE9pnC
# DATA Nx7ybzJhv44avaKtTrPdbPXDcCqmACrrvOrEWjDFAYOt7PMVVlvwVE+iBSSxZHeTedpjGQ+MXiz0cQppWVHrmoEZEB2C0B9lh0ZP
# DATA agq1QcF0kGdvfv/hUsYnWmeceyrF58toGen6ex8zOEzaaAKdMzGfhDEHc/iCOm4eQQD6bemQvCYhhpPlhsoJo+pHOFrA9UkVOEMI
# DATA iRNayFOQ6Y2gokiuEo12LaZnhvZLVuR7W2xPOQmpw/IKpbdIw2PymydUBl2ZH6ujBGNFkB2KWaaEYaJhpkABjXKzBQvHIS3gEpmf
# DATA UEeemZFBjapTGjUynkvGoHi0llVzcblFrOjcI5r/ahZuYL9nWq+f7Fqvn7ACn7VchfONee9Wy2FpdIT94HJAhAqSKZcBb5Oz1xvK
# DATA 84xjFTkyjEYjrmF7HAj7GZNX0wyNwztyjzJnjKaC+mIMtj+V3aylCi2CBNmzaIMEc0Wqh3Ct3l2oJ3YcbFG7/mggGowT8GeFiJdS
# DATA S+qGeCUW3mwZPWqJyFbQ+8ezb87/49lXZ//z7M/nv4Hu3fnPIYlH//3m7LfnvxZpvN+dfXn+xdnX+Hv257Ovz3+zqqhnp8NaeT9n
# DATA NT48+835r/DU2R/oIuvtifQe/f2TR7d8df739Nxfzn8BOT3koJ9GJ1UjvfeH81/S39/gZ1bc+5OT1nsRojViabbevEw5H8bopTPZ
# DATA FgzFhh+a2Iww3wOOEWIYgumHkYKsb+D3h3o7SRoN4rnCXNkS4xH39mnCZP1blfTeknxZHciJ6dlRGtTObevorbbJzUnpienkK4kf
# DATA iykJ5Un5ZoxE1ppjdHIjatm8o3quDl1QVciEEW+bRrOl09Pboc2uXVJPYD2P5Tz0IMoscbM+AQg9ugme52Hsk3xYInNNTpSoj1Y4
# DATA Z541kf7lQwdotHg6xRkdiAlRYxsx4kvZ3xYZ4HKnelYSexcXwmnsOT//lH5eS+pdyb2/Igswt+Lab8Cz7+TYL+PXb8eti0mWa8CS
# DATA 1nuWXecmlPTKRdWLIhJSDZlusuQRM9slIv8rPrEioliyOCtrrMJkcRwtkjk/E2V8oD0huLQYJ8NsF5m8j1GHsoxVzhFVLyIEvHGX
# DATA ij+NscEkIVSGPVvi6HNzoXeG2TKFMFjIBKNUyRzPr+iwfRqh/3CJTrllhAdHlAARWGGlOm0MWTgRua8BgtVaz8yp4Tk1PKeGd4Nq
# DATA eLt4j53mKruC3VvF7VeB7deB2p0qnlPFc6p4ThXPqeI5VTyniudU8ZwqnlPFc6p4ThXPqeI5VTyniudU8ZwqnlPFc6p4ThXPqeI5
# DATA VTyniudU8ZwqnlPFc6p4ThXvuVHFa7WDfqNzVVW80agXDV8gVbzyyvNOwngF1bdGz1KNa9QbRvXN73SKunGjQben6oYyGJNnNUk0
# DATA 8iSazXreNoGo7cnhqaBXSK/TDAaNwUpDBS3fC4JgHHTqx36z+Xm17fX8qt9oeb2A/tSrXXyp9oI1LbcqzdcKKLVWfdxsf97peB2/
# DATA 2iQ78JsXqM6ZxFZk4oLO2groWsp9lHnLOButvAIahfd+qzkI2o36SpYb7brnt/zPq1TWJllLteNPW03K++fVoKevXLkAfnAFoTvu
# DATA FVroTjqYJXTXaTYazeYOQnfDUbsodBcOe4NmLnTXabd67ZYRuht2BvW+JXTX8Rt+s3MLQnfoUtXteMNj92LdWtaH+15Eo0AcViTh
# DATA 0mLeilRcgxfM8uWyYtIKt6wEqXQNrQQiS/F+O611EfhLOVWPY291Bk7qGbUEtrboJqy6mkkDy4sSciptka5bv1WgrGi3KrO2tmaM
# DATA 49OrX/VtanA7WMFNQREn7eak3Zy0m5N2c9JuTtrNSbs5aTcn7eak3Zy0m5N2e8Wk3WwxNyk2H9i6K0JqQ5xye23/O/KNlxxZlktJ
# DATA niWLcCL3o0e9/kG4GNd4JrnHF/dfpxrAcVR6jwqizcExs5zz7XuFd9yRb/RjxqPIInkX2/H2fDuVT+UwmZVI+Z2lZPjZlSNnWkFM
# DATA poDmSIc7RO0OUa87RF065uOOU7vj1Jc9Tr2F+PamjllLL2AcDL52WWU1x6yfIZHHbaguDNXxbGUZ+OrtHe0rSlvd7WYcwMgJ4NVT
# DATA +dikvueaBUUthmnMBHQtJdvAsX9ZdMIWC16LqvmbiW/Fn4KK2bg1NAMOVUv9X5Bd/bzJr7lgMuy312W4a2U42D2/7FSh0sb54GzS
# DATA lQsyqR7KeXvV94IOxEoOfSuHXTuDxext1Ht4S/WoyJAGvbhyD28xymM3xgJemJzoA8nvjcCyiTGEj+Fn7OjQ9zKCJfMKxzSpl04Q
# DATA 9Z+cemDShJHF0MsTUCTRelHnEqvjc+PUDVWKQ0qCEgTMGesEBwlAj0pJHwdn/Qm25ChbYN2dp1RMwTRlRGyRAOA0ODMw8jLqECfJ
# DATA PFm7ObTJAADZMPplyTTSA9H7NHs5xgxpzAIY3L8H2B2sCoRs52PNxQINL8/BYicS65DsdiTrcOtLjlsvKwr7zOmBeMHcWgheBX2T
# DATA AiUgq/5kTLqt9A/6fIwUUGSrhuozZxV6QRg4bkI2dYUB6bqVU9ewSa0XT92NCbFkf6hqW02BSaTfTFFW5daZtT1nkOY9PXoitMxE
# DATA nErrpzIWizDPGp4WKF1CDxslllOFz2Bg9CGLFFBCYmJJRYCipJPf5RsMKClTcHOeP2ayV8lyRFWsc/yemajFPAekrAqf0SJOK8zM
# DATA zrnRrOwFhKYZ7235AAakSIpQAI5gbMn2R1iY257rBxBdUbnmbUrRUGf8HU1xNaTZLXJDReDaq/CUr+KdYrOssDphxFgkRxFYrGqe
# DATA BaoTZhadeixUoFRfNmVXv3A1x68QgY09Jjmk6ZDmOqRZ8FMuYuoiphcB1GdPTCk5yBSzYpokU2ap4w6R01NOJtJV1pIk1pSdVyRY
# DATA URFnBN45dCOsT7MqGEdWPFm9U/2KlxEvpwL2LqMExe4ofVItN3KaGPnmLLuJEHA4wQYGIch2omC7iIIJ4rKh1aY7TZyb1V30l833
# DATA a5ZOrlX1efPdmsazCD+efxmxvP4uqePiH/jtzVIuujFEyuUHs4gGkzmHFqs4sqiRIdY3/JZ3ZK9kBM06XVBhxE8jpUBGUxBslZuc
# DATA Vgi3Y+9vn+xihK8L+EukjD0kGdY85FRHxiMEwNZJmI2FS1UjdLo0mWTXoYNzK/X3yUnC9TckPzUv1l6jXqy9ZteqvQe8UINi81ir
# DATA KgmMpRB0XjAdpVBjyl0SF55EkC/CZl1PHcIVotJrqK1CH7x8hbU2V5jVoaXOvkdjKuXu3ZSnsnOZwOT1FpSsrtFpWfW2AJTiZTIG
# DATA TvFsuYDLAWnppDixYo/BYj1keTS7Uip4ZhJ2jB2Nk+eg7tqXqLu3YAKp0Erk64OF6iuZXSOol6qvwlNphqhH0hQZzVOFKRWKfdIb
# DATA sR99mIYn/z97b9vkxnHle/q1PkXZDkd3mwCIwjNINXUpinqYkWRekrL2rqVVFIBCo0QABaGAbrZlRUjWzJ2ZsOM6YnciNuLGvTux
# DATA sRuxb/aFRh5d05Ilv9gvgP4K80n2/M/JzMrCU6Mf2SRTNkmgUJWVz3nyZOb/h628emmA9WbTpYGz5Jndh58wy95ZnV/paKAQfvGj
# DATA QFvXOpNeZ06FcCOA7hN64T7ZHMZMJwv3ETW8vkI7dVh1eBB3mOTn9bAO7N0XoWBmWuGKWT4xqzIJDfSU66zJixZ9HtlmD2Ynrmml
# DATA 1RmXDoySccYxkDXQdB4+wFXldRl6foNqWEfnVeCVa7xniCoqtgWyC4GmS8oRI7YbY+S5rsXe3jRSfC/mxirvDZuNvOX8qiK8nheH
# DATA RIrx6kYTSMzaHK//e/bk6Lez72ffgLH1xJv92+zr2ZPZ/5h9w+itbxaBXf+dfvrX2Q9gbB39I27xBMk1++vsO/rp26Mvjn6XQzgU
# DATA JoX1Pf32Z+/oH/BTnu54Qr//lt/0ZPY9vfmbo88ZDwZklyKA/Za+/pkCpJ8cs+tZcKmkUD90mQObByR9SBLBB0pNUuMCx9P2hNXv
# DATA pUOhDAsnAl/cx/QvGogLUtotXKhdnD4HBwAKJfwUOIy8EZW3e7aVRn4c9NdivO5iZbwTHJqYOo6X7WtRHcRlg7yWlMrFkbxULUyX
# DATA jB6oatmPKJ7jw/n7pTbqm9/KVNLzhHnBZahiIlr4sjM/1PFyQK/Niu7cmV4PwhR0kLIgxoCk6i7LUDm45LwEvQ32AomMMEMVzCli
# DATA eH4O8bXgvRl19OyYejeZXotzSqV0gex1fGVcbc8strKnhfY6PhUO7eXMgfM3BzTt63RWwAux2nJZFsBFGAAbjf8nHP4vZ/SXirmQ
# DATA Cxb064o1qovggC0kH1BTrA0lzHlfn7Ic10CoXnES5tP51kRtjeAtECwSEgVj8yYdFKdcFpxQnMp1sBEZ7CH7euEPwgacBK63cBz0
# DATA c8qSowEt6kxRfGGHixHG2phqCK8hd1LME0dYmwJmxwjMAwpUXB5wTlEbh2smGuYpixnE7pF1MYmGoXZU8fIZQscyNMyWnNgs9GKx
# DATA QwwIylHCHCXMUcIujhK24ZCz0RxoU9P5cqcBp5kFnMckwJHCHCnMkcIcKcyRwhwpzJHCHCnMkcIcKcyRwhwpzJHCHCnMkcIcKcyR
# DATA whwpzJHCHCnMkcIcKcyRwhwpzJHCHCnMkcIcKezKkMIqrXKHfz4VKazerXZbzxApbGHpeSNUmJ0vftUr+41etdaco03VqHdshMto
# DATA U+WG5BCXkZRBhRUphZTl+xmlnvmyK/l24dUy+W/emQm92vQvMPRmLQ280swELqlKA/fLNRsClgm82W20Wt35wGvV5rmHngG9VYTF
# DATA JpAyv5aC3qqNTABhNQga5YVmQY97vt/Yr1T7pYbn148hkK2uE/VTAMi4sWkAmbTbDICsGjRrGwDIMlcAIKt22t1iCiCrtatho2gA
# DATA ZO1uu9QJLQBZtdJuNi8cQKYb6Fr4VMGvagpZ5n4zOuoFguomtLFsEJo3lvbjOqcWHJnWoy0syix5ZtNlgUJNWSAl2/FQKixZE/bZ
# DATA IMq8OeNREMsAz/H8xXiT/CrZCTCplngkS8YjKZkyv8yyZKGvuvCC0k0916Le20/tkrnoN9ieW8ZFazabWRoaVplXU8oy5ZabK4s1
# DATA 1k72xjnfg3EfOgyZw5A5DJnDkDkMmcOQOQyZw5A5DJnDkDkMmcOQvWAYMtQFCqXTD3MhLxN1dos5drrzpxGZ3WGy+6sPc3Co7oe7
# DATA bMHm0NHew0+7qJI3TYXm02WwjsbbO59G3W15aOdTHTS1UJggwbAdFoZkoe7k1atu2sHfZFVnfXBjW6K3cxNdwQdbD9NjbB3BiX1m
# DATA zXGwj1C/X0oRxz7WvBfpp6coqazkQRPj8bbqraBPLOmnBAw713ZHavd+8nMYdjcpfQj8Zfpt51N+end0k89kUJzoxx/zNYrH0tRk
# DATA Emyy/qbJ8JtS6zCh50af1jDK89eVvjPlvULC6ZM/RvnZe4hDUtnzl2OKPhM8KD+iWLJPbPmbn61+HZPe2mHU396mpOaR5p3rbNoC
# DATA 8qayhGJCSTb1ghoSp77AbtydT9MKY12WuNv3UcbZXLy0BqlYIlclh9RYsPNpmmEoOhRnRNkYvazIeSzphnRG167pmwujKZkmn6qY
# DATA 35A7ccqO7stxRGhi/T5O3f375/+szjQCmxdd83eoi6FILASf93fWhI3jkXbY93Fckpc/FkP/LK0Ln6k6wpNJ3SYXq7J64Gam9t+U
# DATA eraLGayuetYNuVK1mG1R4+lQpISF0MfVgVsZXXhlnYGbtnn11BhnSI97isvX7i6smp/mwFw/s65J3IfKatoeVKIQFZ0kMwdcEi0+
# DATA gxL1aT5k+lRdA81jMlbsZCJNwR5EQ5ouLgsUK2n0UDiXSY4Z43QmTqkz4fQlnn99iZOSZK6C7gSvrGT89etxMu/gEDyIHBBf1Qen
# DATA gz28ahIP4jHNzNYyZa6iaMWzc4T7Ikgzixob542aWSZickrWjJdZIpIqzStst/yilgYWzKaRE6OXqVsg4Cn1JBX5sIXeH5FVlhPX
# DATA k2jZI/LG8pbVvHiEWSTgesJ66E3HE5b6itR7RzTyD0U/IVZSH0bEfo3Qx3HKo8/REf1Mw3EmlDOhNjSh5vpXJ9rlRLus4Xel8XUV
# DATA xLxenUZgamVlq4yU1xuiC2U3JYw8ozBGQzvoxZkRShACegAreLchYoOiY02dQObCCj4WPqLmGPSjLhRvILoN54NISA3DsKMxYyfl
# DATA p5iIKuCDktOGtHpuiZKWg6dsAk8ZxFJ0rHevPq8DoozZjSYS+PJ59d3Y7SPc7Dv8afWd2txRfCH+/CygU+zcO6FKfgOG42qd/LQs
# DATA MiwL9uppcXyeFaUjG8avcTzd66WN4WOGvbOEh8YlTYdkPLIWVbphGu15P45Y26rN5qGnT9DDapyy2NyI5XthbFIc9sLJeVAGzpB/
# DATA 1ZPl32th8shjZ7uFFoA2roI7mfSyZJy4whPmGdqmw0HQf0R5peUDOTzcNu0D082oRi8cchmweBtOQXid6ViL69IgdT5Mi7QZnhTO
# DATA UFqfb2mrlnx7lcZ42ffHTJ1pZGqfsq2ozoXhSiFDrB4NwbKQvGRpOllMSBS9K0wmBe9vGYgRtnvD6JNpaBQUqZLShA6shEkP045e
# DATA wDUR+TpRFfcccjPtpk6al8fUQd3rSU6+T3WHVRC1VLPBkJpMojRyFWILVaFGDRKeLNz2I0hBzpmyKvcCll1UyL9+qCaZnO1KQ86I
# DATA enezw/DTasG1k7XgV4M+2xFqqhDaLBoYB5whyXSECRglMBi3DtXcoC06i7LTueDxSg1yl+XIx4rtRrnWDUOIKGKqRRZFmIzCdsRE
# DATA WFG/HB+ynqGZhA/Dg/PIQXvsO2kFLK7PwnQoVbAVVK6xuagpuDTtGnDXhs5ekXrMNKwdgMpDGXVABjZMdeyg8HpkEaJ+IctYBZSF
# DATA D6lSQwdyH1vF1B6bKwtVeY5cG2kQzq/h/Bob+jWyNc25NZxb45RrQitdIBemUa6qbIb+ClOcqrnxbjx1VsY67wYzGVdy7HmjNy9z
# DATA YPe3Ormor5lJL+9qsEdOc0XPejmX0vOR2BlC3+JuV0yDoCN2QcYhwbta6Ge2kUyvs622p+wov4hu4UPe0I9XSKTU06Zn1N/NPL8s
# DATA xzcxDIzJuCfjhc/c4eIgeCx3FOWcXDjio3mrfSe8SYZTYpXpxlFVT5uo6u8mqqVjo+o3No6qbPtBZPnTcXHTt6exM1dM/CrLoudb
# DATA 0SutiZ1aFTT+LDkXwNM/8Pau8z7FAZnYciObH+PBrZdFWiHNQhwLsetgeilT50Y0uE/kOO51CSKtyMY3Y7UPc2mFA0dMIpoMdixT
# DATA O6Pw/5/INm3rCSpNzLsYJQ1IR6YMBwEN74DtjOhRMtAwA1NUoHQWq4GUik6oJltCSTV7fy2kJYbkuJ9nmCXv2KK3dMDDjIUmCi9K
# DATA zutEv/51hCGF3SvDaQJB/uSQbN94kKReVDtmvbA/OmbheK5U08Vj26+aLgNL/sueLXr8Hj6kJX6qwGQrlzTKcGJVH7FhucReDKvc
# DATA Yh1Ox2QTk0ln0w7/G8MLvwFtMMsgPPo9/l6kHf7X2VfMI/xu9sPsj97R3x19Oft+9u3Rf6Ynf6BPilvIjEMQCyVwDtljIOJXwCge
# DATA fU43fH30T/TQt7jth9m/UTj6yT/OfgAu8QljEClIxzx8FmYYpnqlEwuu8CCeIEfpmZzyV3KHo5EYLJxk6M4SYbKI7lEpCo0AhpUh
# DATA eFBPqo2eURS2aTa+Dm54X29joAGA0WoObWhNJnSBXTbccKFULg5tqOqIvg2cDU3c4V8W7sf2FavDfRB31Z6Wc0cbcgQyYMMo4cru
# DATA sIabFdu5Yw3vPh710csE2hkyiDvTfgDyejxhzZ6C9z76fu670n1evPiFjfH0rNn/RHGYDrinTGQbFFwo8STQa1nBUNAxC0DD46vg
# DATA aqtlvmU9LZzh8WlwOEM30p9hpNfcwtMM8C+Gp/DSBvfzH9s3GtpPOLJfzsAu1XIuDyxm4dNqORcBJ5xLJVYAQAJSnL+obSVWn3Oc
# DATA T1AgLk0FlQNtTW+iTlA8vPlathVriW5YSUP2is7n24ZEQuNlTWOXTOI2rzjyeKxRccyP41rSobn2MDHRD6fj2AsGjH/jIT8ksyFq
# DATA R1gaz9gEGQsgfIyDxQi8E8IbpXZUq7VCsh6oON8JgwQRYtuuPYErRoxE9uoIpU7W1lVRt6aHUr8crdDRCh2t8KJohRsONRtNbTa1
# DATA jC/Txj+NiX8eFr5jFTpWoWMVOlahYxU6VqFjFTpWoWMVOlahYxU6VqFjFTpWoWMVOlahYxU6VqFjFTpWoWMVOlahYxU6VqFjFTpW
# DATA oWMVOlbhlWEVVv1Kpdo+Jasw7HT9sP4MsQrnFp5PTCqs+l7ZL+7nm81P/Hq+XPfqVfq7V66WPqk0vZJXK3nl+n6zmcmltt8qt7vz
# DATA GDsKq7YUY1dZIBvKST8B+DWzAL9q2Z8j+FUaaVnLsbWU4Bc2wqC9CE60+ICNaib4UrmZDb5ZXhm6SWYm9Eqxuib06qlCt0uk4XuV
# DATA Sn2/0hxQ15qvNPcrzY1z2l+EEdZ9r+rXe7VqdS6UdrXdarWXoihPjh2UdqOxg9IELexgrVNt1DvHYgeDbqtby2AHO/R3p2RhBzu1
# DATA ar1qsIOtdrvSqljYwVK10ihfOHbQbFOD8P/eRvP1Ndw+sW+9BbtIm+NzbzMDpZp6vRFSdxMFOYnfUoBhVa3ElRZofVhYXHjBnNvd
# DATA Nhp1gWTn3WTueT7sAK8mf+ww2TrdOIeq2nRCpoiRmw3qVjBvqFjYwGxk7c0FekRXy17FZd5eWUzJJq0E3yf/pf7YM+71xMG5bM3N
# DATA 58kas2VtktmecMBBBxx0wEEHHHTAQQccdMBBBxx0wEEHHHTAQQccfMGAgzbfTZItXgwhpfFRcUR/5+eN4rVSMUczS/XTARfhjkzZ
# DATA NObrrhyS4YNuaGTX+Fdw6doDBBx6/9//7jWL+NYJw1HhA/pvCNoahXtrt/jKB1vvs5Y6n6PjhRoEQj9KEAWe8lCEJSxz+AZx8VqH
# DATA uJfpeEErQYg75il84ne9ZR9lk9R5YTKBHzm84f37b/9fRGYh7dvlUvGaXGVxT3QNCFKjzBxCzJ3tPu5stzvT/byf6T4pKewqnPWe
# DATA c7Gtx4S9jaZhnih476Da29ouS+FgT/V0+LNzNPIiKGDzh9nPmwG2KAlwWgJY1l+rz+q/zdQuqQjymm5odG1eg+sx8Dox/ZAc8Bnt
# DATA e3BComqxFFAviMYF70E0YfeTFnyXCijC5dORHE9WhZs5vh+kUkYjiDbGXT6LnIrmzCncLJTzoxCmcmDkdmATXb7SzVM6BWu1IGcM
# DATA OWNo3hha6FGd6I0TvTnOjLoaYjj3pL4y0aITG/zFx3HLKOLcN9oN1AyjvaEifykNNYWPHNOw0Ia4RRc3i5JEEgC/CveoxuPwhnyW
# DATA 7xAdGrgh+7Z2yxLNlI3BXw+hOgP/WKpkY/Ng2Hchqh0O97UZ7ouSAn0SlfQJt5rVsC92O4osNH9cfS9vz+We5SF/ehbgXVZenJC7
# DATA 8mANP0nnqhBX7qBVUOmKbSXAlYcHsYg1xVMIxgSQYxHIygAtRUskooYH7IUSWSYxD2lc24cX+deQZxkPsupFolJEtl+cjncBBGGo
# DATA dgSiUd9lQ1mfOZVGo2YHy4WdFwWgzcKb2CRpAk2OaSkHjA1YUOaMoQcsQeiz8a9OXXL3Ny65+3LAXKx0XXRvwxZBRxgwG4CKY0+p
# DATA fydM+gpHrI6jWEJZdBiKjyV9RO2bikAmqbc1nxEeQ7UvinvTfjhRYIGxiksyiidnL7JMyi6vzNLe5IRl9ot1tDLVL0mZ/QICRMjH
# DATA VkwRsgFRLE2k11G0oNmeMLIod6kTx8W4S9aI4Wl1wwPRnNKD20Qk4XGnLO5wSR8w/Y2ZK6bRcem3psnh2Usrm6ZnoLje3bi43g0A
# DATA bufFDOrrUx5V0hMtfdMYqNfbgz/8UXgo1n4rgIKW14sH0rAwORhyaKxRN/SooMaghQGVA14VO+C70WPBxzE0IS3MeeG3sxdaNmWX
# DATA VmjpKHzCMnu4usz0eK56RVEOxLW0vMQfgX34GAaoCSXCCuyLI4blkdtqnGBvnHeby7fL+C7qhCBChnFPLE8cm/JGUz48x+IJQ6Bd
# DATA zqHfS+N+9UuktGmJvBsq5ToMHxP1kyJcyvmgUA8w0pzE2hChvtjj411oAYciSChgQNVquH/jmTUCgNnNQ1mUaCMFpSv6d+fQZhYT
# DATA cqpiulzC3JkwJi+Cn80KwjnanKNt3tFmVynnY3M+tlMuNq70yV2Q4LRMyWWmhxEQlRs2pnGxPUWowQWR5zKeLL33BPY+b7LG8lOD
# DATA 983wTFj9fgzoLA3FdFfWpZQadxzqrLYhh+1Ae8sMuIvnBWrX3nZ7cCzgTgJIAXfquwW4W4qN8+WyBscVN4bcyW4euAvxQRhjQkGG
# DATA SjHn1ZwDUT2Qeg91CAs+u3qRsV/Y1u4dYCGT9xfVi6u9fL7PjzwMH6Mn6lhP0S9rHqvwY2/S3Yf2M5XiGjfhSkSdNk2xm5Ystcmz
# DATA C6mzXXcHPQrF+5gsz2F4WLAln5Wus3QCcAgdxJ7PLS0YK1ic3rA2ommSMt2x6kydBcUJ0yseuClo444Xhwb3LeKxV+5+ra7NL1bb
# DATA zjwGXFKBlUtFrndWC6c+aqrhl2pPbjtbU6E3rWTYKRStwp4jC/+xdH1DimNfpoqsmj2ajgF6l4XtOGH9VEsgewOI3HNiPKcIOepF
# DATA wvY46E4shNw7+lr+6O9nPxx9cfRbQORmf1xEx/3LUvwbffmGnvry6POjL3DZo3++oYtf899fARxHV76dfXX0DwYJ92T2jVJIh8LX
# DATA CNqpNGQ7TNyVN/XZMg88U2e8vwn2A+9uJ5KzWCJ6r/aV8Oy3O47CYYc6EP52EI/7HWP9w/M9HYnvFK4EcZ31D5muG8OlLRRRdhqk
# DATA CxSq58FT4WNqaJ21CLlXIaDBWhMe/y08CceRS2cEplO4bI7c8qK5OJhcj6LD5IIUTs31VV8/DiZ3JxBJ8IsAyvHmK7Id6V8aE8R1
# DATA hdEcDcYB5TYrunMHykmeBWzmDNG5ybzKTKe0YaMmUwPpoMhy0RWFF/hoeEO/y9b23jSgRjEJqW97LUoe5WD90NN37r3nJaNQkTJw
# DATA /J3SplRhpmwDwbU42YA2t7yOrjZxlrbBq4KdW54Yh55z1sMFWQ8aS3dqo+GFcCFensFwQfbCRubCCa2FyzMWpJIuywxjKFzNhnYR
# DATA FDsrGwCawyJxJxyBQ0WmjBmoTQ7xbH5FtrTjwWCK7hoLeG9hBtFmhwVLiiSUL+3QHvHHITsoxPuHDEvUZnsa6anI+Ho3GvMp2iTZ
# DATA mHAHkFaifLMaJkYZsk8W4Vj8HOrXLs2VIz7gwDuC3ok/phHN4+S1KQPj7qTg3dfxlgMKChY27wResFvkrIBGkBlNCyaZIT+giwPp
# DATA 4B5lctQW7zGnfSjuGt7LGQ6Zo4MT8mhdAJGpKkG56ph3jnnnmHcXyLzbcPQ61cGudWb5pc80zsOjetp5hgPgOQCeA+A5AJ4D4DkA
# DATA ngPgOQCeA+A5AJ4D4DkAngPgOQCeA+A5AJ4D4DkAngPgOQCeA+A5AJ4D4DkAngPgOQCeA+A5AN6VAeCV/HKnXDo9AK/8TAHwlq1A
# DATA b0TBs3hxpRRHJ6fR0nyvzymUVhuZ7KpUm/VqOEdWK5WoACpryGrWq5unfnWj1CrVyqd/dal26leXG/VWpXP6V5fLp351rdQsV+qn
# DATA f3Wl+NTKulJ/amVdrTy1sq75T62sM+262bjMDM+065O9+qwZnmnXJ3v1WTM8065P9uozN67iUyvrTLu+3LLOtOvLLetMu77csrbb
# DATA dalau8wMt9v1CV991gy32/UJX33WDLfb9QlffebGVXxqZW2360sua7tdX3JZ2+36ksvabtdlv3KppkLz1K8+a4bb7fqErz5rhtvt
# DATA +oSvPnPjKj61srbb9SWXtd2uL7ms7XZ9KWVtux5KRa9cL/WqteJ+vfomfc06HeqtWrXSXvpYpVLnx8q1xccqcHTUT2KOqQmIBZf3
# DATA a5kg/Ua5XFqMSbVY9UrVaq9UHJSrXrFXKs7lRqsaVlv1pUj2xqlo6uWUpi7+HIum3igGYbWWpan7zbJfqmZo6nN8ddDUW2Gz3U1p
# DATA 6tVSrVZpGZp60Gx1g2JKU6/41XapeOE0dXYG51u8Sd94OmWxXWPRU29rQxzW9jPzQHSzFLds2U1v1KjzBk1sz2Qm+uJuxxr8rPIa
# DATA Pgi22baMmrUtYyXQ3Qp1PWtdiks5Latm2UXXCD6W0As68cGNJv2IP0VPleJnBXrVAC6wFUuwpYXg1udhGqCntprq/WuybGV+HS3Z
# DATA faDWenUNM8sAai9o6unOzZ0oyC5vF1fD1u2SWuMOX1bX2MnNfnUHVXdQdQdVd1B1B1V3UHUHVXdQdQdVd1B1B1V3UPUXDKqeWoxK
# DATA u2F7x9h3lGrvvmh/pMIfN4VYxV0228r9Q8aVi6hIfhB3wl1BV9BF2WaLRp1eE5GJPGyQ3VK1WqvyVczyRDYt2dVsdJ4aK8S5+g2N
# DATA UgPSETG4ICYQZtttSODRQMFG0l9q8oJ40kHIXJj4gmrObaOQ0FAdbhdztcoOjCMcVNm+/qsP1H83dn/6Y/w75mA+vL6Xo3K1OO1c
# DATA tt4inB6qAruf7gfDqN8PbpRyo/6Upv3JjXIOknE3qp/9iqPC01gTlw81nv7BdG8vTGRcZAEy7/7td24YbHw7jPrbeMO1+ez5ecFv
# DATA ME3+jehVgda/yvI/qQ7vXCgSgAjg0CQfQWh+/CgSqLxfKOkg0TkrlghGBRG8gKaeCB3yC1WdgSbeBPJ8EzKXdQ0SJSFItiggPWdC
# DATA qiFLV19ZZ05xBkfdFZbsp2aiAYm0OXlaejqt5Ds3MbLAcTWnkQOxD5UAKLnYkjccYxkIfpLLCnQ4nTqnU3cSnbo5MRenWOcU65Zo
# DATA /qxmWVwVJTtvNEY7ZQ2tbJyMlN3trKTb3hTSuBBmWqXdpsAWQ/Bmo3akgsb8jtVYtVgV02jnJemyaK0FOTpzX6906x6GJupadMTF
# DATA G67lpn4p47ZSTEvJV7CBYybUAwMI1A2WcfKsoj9hgXoJLoGWrydjvp7q3oRYLLSmlNocEFue9STjPKFsRXEOoY1PSYlgXGsOIR/5
# DATA i7scnfAxIGoi64WeyjxMI9UqpT5O92vKLmK5vVTpVg2NOv0PjCHlaUMKinXA+4hSMc2HhXqicihiHYuC90uMnAuPtHtT6BZr/TFl
# DATA rhQ8njRkBlrBAwsAVTy1uQxVOLUoyLiEQp/03OhjGbMSIcIMKqZXmbMEybocua26eMkR1atzYzG5MYlHim3AdSUes5oc1M+S6Qgj
# DATA NLYcQ8+Z6lo77Fj9/yR4JHAFWIVsz2DyNTpUhaoHl+AgOEwtKhmAJPbwVXsPQ3Zk6rgx2DWwTDEGEdtDDtetaLIu2fx+vO3jmDKt
# DATA hcEw4DpH8wad8LfhQfEs216rAjINKqsXKDRUFu2iKGFha8Qlx1JyQYe68MiQbZSgnE6AyNBp+JOeYKSCcpp1w4DOIG1lxlRjqp02
# DATA 5VQ2UJ/Tjw/Z6zsPWRNlsOdf4CwddZyB6gzUkxiozhx9cczRlWbmFRdWthf4FxFm/YydKi2G/p70eECCraIs1PQR1utRKKyrKr/8
# DATA bKmJHgd0sLZyCG6Ot8jcepk66PmWqo+jZTZ5NYpzm7zUUbOgz9+WtZfFY2LS+tsx3FLyxsNhW0dHqS/d+sXCKTP24JPNs0LI23qW
# DATA v3C65iBgeiON1sp+VdmMPa08zfmjjTE22JaLNyurTMsDM69jOrJsScPgpMEe9qieLhjMV9bAzJqjloNvDl8xXxdenUao+Yt621Ip
# DATA FohdxxI+hurFOYrIOCTTJWiR1a0AH3PtHadfpSloAnCvfOvBQIDflJuGhszNjbV8A0VE3s/OWlgGHNT3URiP+tRC3+d1D+RFOv9g
# DATA NTNFXBSZ5IxOeNZwnASouBr0ZqzFeaQ0R1mVno6umvwZYx+zB12eipkmMwzshJAZJ2NJMEtRXZUq7TURuzcmI7I9WR+xO7ze4CWw
# DATA +A919NRFmUmzBe4FqEqcR8jJgzGrZscHQ5qy0U/RAHLourIujc0dmewtxuYFFCl23GRnxZ/Wip+vcs7P7PzMZzbgV04XLs7PbHji
# DATA 8zwOg1W7kpivy+Av65Vf+uHu45Hs2+FVcDJlwniaaF/rMTzjNBjT71mXDMC3cRyA2d8YaGyM/ve5G0TEsgBjfUPKWDbThHmusFpl
# DATA x2/Kcb+aQazW4WWaxx9X34tSZ7ON/fZrGMWLKeO1dJM6fGPEhDLMt9+IXj0WMW0Fk80DfdHEs3JcsVRPwJnmVX8F/aOoygXsCaH2
# DATA SpmwPtLmcQs7ra+kvOnjolveNLa8kSPtwAbUMVDfMRdH7M6xUeOTTpYzLt9N7G57CVlMepnGjuoGTOq7GpXMHcQ45DUL7Zl+dgHV
# DATA Zq1AOuB+MB3SfAgLAskky6g26e8ATsNmF68RWJQh9OxjkJmBkJZepuDdxuX9iOwde5GMLaHwcVutZniyHqGOOnQVNRMbPAIB2Bwm
# DATA 2LDGsw6esYkRxWsVylAaB5GiN4ElHYykp54rz9SBonrHdBNJJmMt94hB8ixykdNilzyawzEt4TDxCts8iImZVp04FHyUmvl54EQd
# DATA oJJRZjAytD1ReB8zCh3PyX7eZk0WMHuaRG14eaLYQmbP/tvRl7M/Hf0OVOvZd0e/n30/++roDx7Y2fTDv82eHP1hkZ79z7MfZn+h
# DATA +/5x9v3RH+ju2Z/o4b/SvV8c/T7n0acf6Mk/zn44+i0o2ghaSNpf0N9PZk+Yo/05PfKvdAtI2n/26C7wun9PwT6hYL/C07OvKVp/
# DATA 5icpiK/p7++B5T763NG1r/6EkDqxeBDmQZYTRJbmTnFf1aZmChBen5eBebX8nhohAm3T5gQJxs4pMuNG/VDxwhTtinq/sYbaMxss
# DATA NVrXUrTv4yHqg0KHzs7M99Lu4bLh2VaJXBwxW9WqxJrp8QWumMn83a0wSLvrV+kLV8ZWSGP9eaKyKVxmV0d6JFNbKxYmdS8oK3uD
# DATA Qjt3UvadXgyd+gAQcxpTh9p+pQxmt5MiSnJvQuW2sAdcfL5ksVAntR/2byKuPd4mRfZdYnupgkR6Q7055ST1b7UFk7amp8W+Pjby
# DATA DnvthvUzDusab32y0fzF8Nxe4kh+ngP5RuP4iYbxSxnFpSaapKe7fZ9qU7kIQLVJo2wPXZU87ryVx4fLOSc7KSkNeyyVEUx6koYu
# DATA NkL2ZMlWVp9peh4ImXbcO5z0BmmBWXshA50bClmMoXgTIvW7sWeiK+BdzVzm2AxjT1rNcjhvwbvNP7JAdyJkYlZ0liUs1asioGQS
# DATA j8ja6ikK7iRoIcPkgJ1YD2mqDCCb8qsdJaJPobO0DWeE40s7vrTjS18gX3qjIWWj+cqGhu/l2O6nMd3PwXJ3IGkHknYgaQeSdiBp
# DATA B5J2IGkHknYgaQeSdiBpB5J2IGkHknYgaQeSdiBpB5J2IGkHknYgaQeSdiBpB5J2IGkHknYgaQeSvjIg6UqpHFSrpwRJd8vdYrf6
# DATA DIGkzYrzRvRoOz/gYq1We7Viab9cLr5J3389n49htbkEb9Xw/EalV63U9hvAWzWyj7X9Tr3jzz828CtVr0SPlot5v+6VyvTBKzfy
# DATA lYpXpv/Tb/V8w6uUPcCz/Hy5wddKuL3qlZte2cfduFz0ml6lkS/59lt5J2SWbVXuVINacRnbakndqCI+9X2/NA9oa9Vafqu9LJTK
# DATA AozPpqSVs8hgCdcCeNXS6lvOkszDoFpvLcSwVKqdPYYlv5zGsFo+5xg2m+cQw0YtjWG9dr4xLNdLZ49hmZvEBZVyhRrJmWNYKZcu
# DATA rpSrfuPsMawWqxdXytWmfw4xrDfOuZRPAtKTQUiD9GQ8s0B6zUrVLzezIL15bB5fCeZBet1OM6ymIL1aUA3rDQPSa9dbHZqjG5Be
# DATA k6zjcuPCQXq8/TO/zrovlOf4dJ9ZDy2y6DIuIb+RnfXoTGAbCy5byntsetzOlzrh3k4m5DlC3xshjetRkJO4zzu/y+z6liVvhvPN
# DATA r9+rkHmytumaWkGb7+zPLVtJRzCe3niUsdyNYwFHDLQvHBvD8idcAqosc0CzH84KT3nBFvF8qjZlSwOFYXkl6lheWb4dauEVBcSa
# DATA bFZrlk8mqm4MdgmTVVxtN1dD99ISztllsmYWsVjbVHKtaqSc3esLh6cCqPUrp1FpQZ1sPuoggA4C6CCADgLoIIAOAugggA4C6CCA
# DATA DgLoIIAOAviCQQBRF9REcZet01yAQ585SPiOcyzDVrwp+cGnw3altkSd/2UXP+ZRW25yICIesauGN/WV4varYq6Uq+Rq1EdG3fke
# DATA Ut22s6MfN3ff5NeZirg9zEXgvw11t7ernrB6vZ2bw7W5BICcHrHS+Kn3yCj5ePfWY/0G6cnoirJzH6vujP4Dvc6eY4xwdGx759NM
# DATA Tt7kQ8DaVuQM3ZlL1XD3FiWIj1/CGOV5O5ofn4NDEgpy8lNh/iho7pUUBG+HzbnsNPSDLXXeDx1FWit3adRlCVk5ZUz1URh49+XQ
# DATA MZIwog6WMXcmYRO2eIHc+7F6+45Y/svL5piUTOK9vX4mJbmI2jlqkSSJA/0Vvn9oikABFeNdrpXa9k/a0HlEcndye5mf3qBJBFXs
# DATA mIaskDJm2D6UQuPX0NuKr/iN4o1yuXhzr7BH98JY/CVuuM1G/TZOLeRUgLINHZd39N3h41E8hGBb0L8fDEYP4+yzRX/x2WuFYg0R
# DATA ooQMqYi29xCY/iJ3Q0kvGvLKJu5kD9S2fIpH28tCrFMxSQHek8xkwUTAHbfx4ZrPzMa46zW4SDnx+pefNW5yXdy1JjIo6Vy5iBU4
# DATA AUDCjRJzXftMzUlYGV8jGHV1+DSt+zdV1fhMtwGeAk+w3YiL8Pad3YNoSBOrAp8q53r5ePKb36iLB2HrUTSxf5Le4s7OpEfjtHd3
# DATA PObaLUfSrXEa6eMsknrwm99gPnj7DkUoOAgimv1x9qGfHmCcXFKZT9iK4pHViKR/lIZy8zOe7dt5ImUkcc6aF4vH10X0SBR4IH0o
# DATA p7hboRfSNE23Tep3zFR2SVfH5+OiPk3rMp0eisw8JkPejhVLClSVwpIgscZPj5igrOc4a1+RVi/BiE/NHKp1WjZOy2aZlk32oLUT
# DATA tXGiNpuK2qwUIL8osZu7WHfh0RVqE8PQlm3RwjdPT0DtMlTGxRSgyw/xwdtGcSTXB9FwOgmP07HWz5rOyVwwkstKNXxeElr2hihN
# DATA 6NI6CWt9zJeizcd1oRh/iC6L8ztm4QwqHV5A68lKExcnBSD3ZzPGrCdZOWF+ZLOUl6wlb3gKVOQ7sxmhPThpVphb06Tzg/6cuvX6
# DATA d/mbv8vPZjMeLJ3oXaXN31XKvIsfLJ/oXeXN31XOvIsfrJzoXZXN31VZkFq/VT3Ru6qbv6uaeRc/WDvRu2qbv6uWeRc/WD/Ru+qb
# DATA v6u+oP9+q2HepfVVTBteqa5uT1+fAzF1PVQI0kUrEVmjDfV9jwSthKMzNJWTDkxGSMwegE3mSfoAUkvjTJcnIfg5r5zzqjwc1UHR
# DATA CocspOphBwEHLUDhgSGBWRGjgWq5/9RD/8owA0v2y3jbU1UpGqYwb9CKYBgEEaZYjSfXA9tAyvzZFxNy0FY3dVo/dXIzpedzpnRS
# DATA EOtTlwXlzV3pPq+LQHha8pvnzO20xUuXwjpX4mRZQ5BPHpqWKlwUyIyvwcpeAXHUZ0QscEN5cy/dOaiNK/Fa6vmynNih3KHJNFQ0
# DATA oZJkDK3bSqE1GLPIFRyjZAzhaTKryL5i/imvvYhY60im8by1CzqMmKfzrqYcHlAFlSo38oSeCinq0zv2sRNRqEB7YJOx/CS9nBk5
# DATA 0OXTYugnz0WYfawZOacde5mS6U/HUspUS2csOWNpmbGU6aqcm/mFdzOvNLKevqa6rvlUnQOWlT6EB2BI9/FmpFRjfTRG04QM8Fwj
# DATA 25vS/JhdzeNQaWAvyHtTczEK4JYyeKym+FyH5hzLGathUUTd3Efjqm7GPCJR6Rp9ZQybcbfrBftx1OHVz2EcJewSH2tNbekOUvB4
# DATA mjCt6FbwHtAQ7XUpNBFRT3idVI4SY/DtS1wS3r+IQA6NFjj1LNNWQo1+OhHDjWXkwPzuaCIcYlzw3lE6294gao/jUY8dMAofFwZt
# DATA dsvjecoB6Faj+1ruiU/dPQHbGkOlBq8z5UE4ETMiSaWf+zE2skxA85UNeKOAoYZWt6cBegXvNjKTgo5GIwXeRhDskrvpYWEbVxm9
# DATA Hchddpl7OCOBvniI3NHod0k3p8o7oLfxyvia5L0bwK4RbvFebFTncZXNLSoJmMVSwBo7T6UulXwSD+LxOD5Q+t5S/XmVXBcNV31P
# DATA MnGIfZ3xtA0NGMagi+8qPcSbpk0Y7gaaTkWFgU9Rltel53WW52fPGBZ4FgA5fbLoeAoSwloUC1QpwscYpCY8hPXIZLANS2qTmDSw
# DATA qZeIaUi3d3FCHU3BjINSHYBDFEwAXvQoZPg8ah5l40AKicnTZFnuoSr3QaKnyEyHGJixphSPkvlEij11HCnoVannvHKF+EiOSi5M
# DATA 5z3CiDYPNpmNtFavm9eOYwxzK73K65zI2YUSUwprMi/1K/Mrz/haX15Lv0izMo3vfF/DyyXSaFIWljALuBGd79t4weQ+l6yprBN0
# DATA OlYnjJZyvm/lpRPs+17dMLMvvD7tn9EX//zOflLEJb2tE8fjxOZb/svsh6O/B5Dy6HfMnfyCCZefH/1h9j9AlJw9mX2zCLj8FyZY
# DATA Ak/5uTf7Fv8wzPLb2ZOjv/cYffn50T/Sny+FcKkCphcx1vJ7Cvyb2V80vZLBmHTbt6BcfnP0T/Tbnx3C8urP2x7ITGscw0hiUxiL
# DATA RvF0rzdhRo7ITKvhtR9NoK4hp4jNRGw61LYLmVIY9QKGt8qAzxZMIjM3YFBgFgZ8BnUtv/IB77igvjDqex+TxchGlCNZpnM43Qtc
# DATA NsZyacFcHNCS62VizR91NRXkUfZmVFZz6z1VczG8nSfNkoxVFlJQa5iy14SaxMiRLDcorXMHWd5WW6v61DwO8wdB/1FKaiKzGrwd
# DATA 4H9UsmDrtgMcN6JRdgx5NoXXCToYIQw0ahiGZORjAZ7q5SHPDRQFCefnRwsky2Nq3mqzZFlzelpEy2MS4XiWbow/yxivYZanHdpf
# DATA CNfspQ3rFzOqbzSon2RMv4QhXerlkhwwA/pTbD8XQbhcklSP5qH0idlzgVomleQiljle5wyQ7VEb4yxSzMldFmXe+KweHscCCpS+
# DATA qYV1c45vwHEbZlB7m8AtM45uREklw2h/srsbW/28A5pjYw1YlA8SoQJ67yWpCSUjP1lu2OXdpZhFMAQETRgNeW3J0C5h7UTyAuUZ
# DATA RqHxQtZtCw2pfKudkMbIQURmw0Ev5FgEHpsmvMGuGzrapaNdOtrlBdIuNxliNprSbGQTX7Z5fxrr/szGvUNeOuSlQ1465KVDXjrk
# DATA pUNeOuSlQ1465KVDXjrkpUNeOuSlQ1465KVDXjrkpUNeOuSlQ1465KVDXjrkpUNeOuSlQ1465OWVQV6WKpWgWjst8rIRNlvdZwh5
# DATA uWTl+aTwy0rJq9RqHuWb55eLfb9Y9fx68e1KveHVG/1So+SVG3NcS7q3tYjDHPjNsleijK76+Qb93fSatXylmvf9fInCr/76nYpP
# DATA YTeq/Vo57xfrXqPu+aV6vkq3VPJlen0zX6rmy/W5MqmG9VZnkQ9YpmjXP/GrxXy16JUavlecVMoNr7hfb7xZKWfDqLUbnXppMYxG
# DATA xatWip/kS8V6vkGRKlXyPuUFxaiKmOYb9WPImiZyCxw9vyGva0djzJbaXPw1joTX5qL1peaOBVSYiW+n2qhUKqeg5XH91bQ8aQoW
# DATA La9Vq4ZlfwNaXq0TZmh5Yb1TbbZSWl61W4NtbWh55ValUUppeY16xffDC6flcbXPrzcM2Ls/55umosLZy8+sALRtkGGnSaIXcW4q
# DATA Xxf9f/hDLfzmcWsIy42dVfA3K5bHU/hsyJ48eDLIXmURspcGcwLInnZArswjO6dVhiqMnap/tseoxHYaGwNmEFuxjUCP3WqBq7ia
# DATA fZfma87OqjXmxDE5YYh2Dj7n4HMOPufgcw4+5+BzDj7n4HMOPufgcw4+5+BzLxB8jtOG0wh5bfNQGl9ZN6AxgkhyiOWGlvannqGP
# DATA oTfo797a7i/wnVSKd3RH9goF8/hDmdb8ysOHnWv9bCXjmr9T+DiOhhTAB/Qf+FA3jXn5wZY+dp7GpTB5jHz9YOu1hRPpKoBr+KxJ
# DATA UXfMDgUdqgY/abaSUwh3B6vXHKx2B6pfkAPVJ9ULf7oHrdkvmbrSFnFE/YwW5l4cd3C22GM/oTlmyyQJBLJGZ/tpn89+Fs4o8t/n
# DATA rNW+7CD5eau2Lz+Xv1S/fYNj8qmf1uiHhyJQh9LWspOqchiNmYchRSGJByGEYPhorVQ1PgGv3G9MZBHdwOz58vTkeA4yyGRrpo2d
# DATA 54zQM4UHOO524ZjWB5pF9xCBS1XjV8wfPj+JiPhCNZEDuUFqnTwdsZqncZrVPO8MKmdQLVGjSyuUE6xxgjWntaNW2msXI2TDfbpu
# DATA BmRJiXYFa2D04km8Nw5GPUtU/Knppp0DwJLG5deUDI01ep1Qs1iMAQRyjoLFauzXg/kgGHHmWGP+MuXbc1Etfp/lvaVvpNoIhRT0
# DATA fBcgXPw6bHV+0dALH1M+esnw3OWDWbT4rWEy7QcTUS8/VMk7QEJH1Il3Perv+v2LkC2esqbSRHNnpqwBPtcazve9VVGehsR3xxMR
# DATA ej3O0fB3vu9i+uO9cJywFBNWqphvL7IwzDbKBxEZ8NMRNcjwnNWo62knOmdBU3EG4MEKA0QM7nOWiJ5jTabTMgky65ikh7RWkDc4
# DATA NOaH9DYGR5kCIG1FdbMclCrKY3Jg1x/VhA5T9SkZ0OTEUbJCWqoNwKLWlbJ0qaAKxOJS3gMIfIdDj8ErwzYVlJaf6irqAeV9zihk
# DATA xap31pKmWHg61FpJPCMaT1stiORzuTCTGNUk7jO+WMYB0TgaTyHk5elMMzpeyr0ZygvMYnegdFM3Qz0+P9MPy6BwExA3AVmYgGQt
# DATA TDcFcVOQ7BRk5cTiaWtpKl4HMy16wYhhwwFmGLY4dhIq3T0tBTknFsmoHa0OqdBHoUxmLJ3HiS0AibGyfwB+0lRwIfMSj9Jip9SU
# DATA qe+iUtgPlyg9bqq2yakd3XqdlzbTeLcO09kRc5db06jfMVp8KjLsaFx0G6vDoxaAXqO3ZbWfgVX4pCwsZQHpH1N4trnCKgI9ZsVw
# DATA zyaLs7J7hYZuKylZCLh6r9lCAKtUfX5ZNkaol1t3mJ7VfurlmHvY1PDDGjzGWGo26j62LWPlyJ2/nSao6jDDG/xp9Z3tfjRocUTx
# DATA YfV91DHH2JRFd96Vj+m91yVtt+Yw5drWlNV429TEiLLG0MyULjYDS7NXZ6RTyzkYd8z0lDc/yERV5WM2H+bAXLyT2nQHsrNAJrZT
# DATA vr3iPRqYZMzH22QqlCPLt+5HzGrqhAwTotZaFi/BIE4m/UMFv8RPsBKNFDuv1QivKxpOZAgMRQ4TuySTXqz0RAOBnmvxWAaKD43U
# DATA LLVcnhZr97aSwvRgmSnrUB3UutwMrJ0gA9+nOXGffffRuE3TxTQLMUeljgEoLrujU7MceEqoW/hYbdGhnuwOrxKwbcx7K2G2D+IW
# DATA HqHeL5Q6TUXxKJFFM0UB47I4j+yyWskJ86u5Nr9Mk5MM+wUkP6ld7IUmq+BN4HuyeWQQXJKRBe99GjNzHqvkRWSEHSr/k4KIUXcu
# DATA lDjZrSLuMM2Zp2GDMW5h5zyyynQ8J8yo+tqMUr2YZNOb8OOIOR8NrVrFr6YKcUCxTNgRE4z7avVU+2bgRMA2uABatbLSxdNs/Azv
# DATA 395h6i8MsQSIPflCzgVwjPs8boeQ1GV0Bd/0VNtk9QRt8m2A6NCnUbvLU6LzArkytc2+TM1NqHUqI62VtzBIDrG4p4lw9AjZ/CI9
# DATA zPkptkgCjJc1I3+aFcwvbV7D3o6piGmM7IeH7CZI61iffkktHOXdFYcfzW6pCbInLjXWkCHUw7PDSi+iqkVRsbagDowTObGqo2St
# DATA iAsKNMJx1F6ab9mBWPbW2QOxuSLZcOvdWO+C08rTbIKp3WlwiqiSVJRond+F4xhiz4sDImWJjcIJ0Lw2Suz/EpCYN/vT7CuPsV6g
# DATA f/3l6D/Pvpr9ZfZkESP2/8y+mX2bn30HANjRbwEg+ytwYUdf0PV/m31Pf39Nf/8w++PsB+/oSwkdQT8BdOyr2XdHv599e/Ql/fsH
# DATA vAksMnozhfEVhfCVBpP9ZfaVo4k9AxTooaz8YB9PW6nUpxToURiPmN/IgHUe2qntiYHYiaF8zt5GDDSWS1qJ4fJd6KNTYXV+A/Ug
# DATA kUjIs/N4LVXsDZhLzG4fHjqcmO1DUR3BZdPEsgVysRixaGit4d7VtVT/ssgSG05wCND0sfgqI104Pk+eWDARREEvSGg4hQVLlm7c
# DATA 7Tqc2Kaldu5MsTtBv41Vx1AWwA5TQHUw4J32vATS53USr4uphMdcOJb7M6scIOkOBiFPfjGW8Dpi9OuQ6RteJwonSzBix1a61dZJ
# DATA pi09PYbYsSlwHDE3up/H6K55Yice1F+IRZHLGtDPeTzfeDHkRKP5JQ3mUiPtPEi3Wz39pnMRKDE7reIYVjs4ejE9h8WHbEKRAhNL
# DATA XVhYJFqT9LfAYO+PEqEqcdImQfJI7VVBBKIhTo7hGJ/Kks1QYgAYyVC9D16XgjV1UrKTVBsZ1tvaJgB8KsZGO9gEWNuKyEBYYhdM
# DATA obsQTZbZA8oaYPAR7ACsXiWPKDATjwjOca5NVL/62KWNPWTTyTiSMouH7XA8TBxHzHHEHEfsgjliG400G57A2NA4vjQj/3S+x3Mw
# DATA 8R1NzNHEHE3M0cQcTczRxBxNzNHEHE3M0cQcTczRxBxNzNHEHE3M0cQcTczRxBxNzNHEHE3M0cQcTczRxBxNzNHEHE3M0cSuDk2s
# DATA XS0tkq42pYl1u5Ww8QzRxOxl55NixPxq2Ss365/ky8W8T/lTL+f9aq2frwCr5X/i++V81fMrJc8vlrx6KV/3cBfu8BvAgGWzrtNt
# DATA NuvdBcIYAF+VYtMr0Tsqda/SzDfpQslr1BBk1asC4+X5CLuJ15Wb2WCrtUan0V0C5ioXLTBXqVk1YC6/mK0PrUq9Ei4JoFqxAihb
# DATA ZK/GYpWoLCODleonfd7Kl3K57pUpH0pVr5Gnv3x/UKr4lEceMrfIWbw6IXYp0p2VarVXrTfmSGfmgQXSWe0UnDJuGYZTxo3M4pRR
# DATA ParXgw04ZUG3nOGUdUudertmccqatW495ZR1Gu1Kq5JyykqNWrlWv3BO2SicHEspw/ii79sA82U5ysrsJis0eHkMQ9rOIgnMhKwx
# DATA Z5mZbqX6M69Kf0pVdjpm0FySoxKCivBmTjWVKuNYK5np7tzbSxX2BbIbb862Ec/TGoSXTlcuE781Q3jmNu0Cc8guh+xyyC6H7HLI
# DATA Lofscsguh+xyyC6H7HLILofsesGQXcrisDhcneAw2X0nmPQK3X5MExuYfR9s4TAWpf7nMGmuq2t8PgoX5StNs2CoUqth6/ODrdsj
# DATA muA9hosy7B9SblxD0NcoV7pTkQvj42FdS+dKnbXiVSSQsoDU0oe5AnU4CxpkCFKO3QR8SBsHVMwZLNH7c5Qtd+z4pMeO3XHj5/W4
# DATA 8WnwWlfgGDK777S/az1lSwSsTLyXHlVewte6KoeXn6kzfBcB3Moetz5n0tZcZTgtYstypKaHyFVOp1gQyDOKgLxSXeHs6pVvvc4T
# DATA fNaV0zp0XH0gFDpUenNyENZUn4OAnmjFBzjtHO5N+5Dv07JzA8iJxl2o4XemY66gwXigpe/VmXh+t47AbbKtIzJ+edusjoKmhFH2
# DATA dLFI2mItzgn8RB5vThHLBEutfU4b9Oy4LeBEZSvEiztkk03HLSM8+YIc9bTCcHaVs6vWiLXZlcvpujhdl5MaVGtwWxej9/K3w/gA
# DATA 3b8oDrSCPdFYg+SGGtj8y5cTOwe6Fq9AqB0g+lpGG54n+nT1vSH0FkIlw2LcYt72o72dORLQkNeBUtCOCsJ0U/p7BodEiaYuGXoy
# DATA g4jlbYsF9NnUs8iWHDGOsJcz/XGFnL34IQD0sQVbRtjiSoP99rHx1c+n/aq+kEK4GsVlcbZjjO06dpTXRJg9JUxpgrs61bFBRh0T
# DATA V/Woiar+nsGFrY2nvyaWcwQltb6E1qqcLqJGzlXdoiShUt16WfaaqniqNUZbyze9JL1LtC8poPFXMVuvSxBno0BZzCarfdvCR0qf
# DATA XiFeAjR7ow94F64nuwFzg2atlPBxJCouPNyhx9EuqE+m1AtBqzyZ7u2F7IEGMIJXJlQHEY+BsQBUiVWlMQpzoEMAKvqaxiUMNPaN
# DATA q3YHARUy5afsj6eigR4MFIKDPcOIhQIVjNNERvJO1GXplInoD7Gys6e28oYmPiJHD2kijsYSdaJUkohlleFpRGS8YER1DgPcpmyn
# DATA 58TYzYxgztx15u5Kc3fBtHEWr7N4V5uwV0Th8A6r70GzuItBJhqyjNlyvpPmy6ZSgONwEDGiI7dKde91YQouDDcsbLY3jTrAGaYD
# DATA I4VG7bUzBYCQh7d5EzgLTVgQODT30bhumKba98RD/XvMCcB4No5p6AgmesxlO3xADXwKE0rZAcHeONT4ysUhU+kfUkgdGqpNcuCq
# DATA Whg4WRoQ4jLsOQpZE84LJqjQFOGbNrVdkyHDx7w9Cu+IADWgXF8xIxCJt3if9zcpBqfm5440wwsbOQUU8jgctyPsd8xAUCXDuWBY
# DATA tM8SKlResoL3Bjhb3I2yN42hXT3YXHwXA0xArIS77u1wwv0sJwOmTTCZ87fh4JqJrMeHG8A+WZfG21qO0vT3OpHvY9am2Tuq74fK
# DATA ZE409zSYCI9g/ZEKup/kmI6RGGqnNrrETHoXgaGnPIQJpjZa8sgy5iGpBUs77ETtQEpQ4TORlQs13cKchY9pzOsfrkvlu3yk2Jhf
# DATA jC/R6bzNOz3VIZHpOAdPMiuMD3Tx8/RRkXIiwE+U+TqEEp8S/7QYaZykrFJlwXsQho+YEgK3LPM8kJd8q6oWWrEyw5dh/6lwQ6C2
# DATA CAexdhQHCU9qg71hnETJApmDDbHjdL4fxtQxcX6mXRC3mhOTotmnrcegc+FEW25u1Rjg3mYn9gWQod9B9dX7YKi5Bqi6ov+upykX
# DATA QIm+k3GWo81SeQtd9gJI0W9HE56VjanbghCkQCEVs4Z7ThGYvABY9L2+vBMdJKc2bVw8zepcACj6NnVAusWjl+oYfV0uUniLxp1z
# DATA Zic/7/M3i4tDT00SG4vzXwHBmX0/++rot7Pvj343+8Y7+hyIGvr6DV1+cvSHRTLOvzDq5l8ZapO9e/ZnpuR49NMXs69n3xz9kwrl
# DATA v4CLQ9d+OPp7PEGv+gP98hd64Z+9o3/IkHYsmI5D4zwDZGEGsxntWmFkwfMLpEdOtqEKF7jL3dYBoNwHyqLaC1kx+BEczoITnmhW
# DATA IkNGeRAFQ3Cvv56A83YYdPktDn+TmWNye79s+o1VGBeHvpGkpd0i150uz8Pmb8XIYW7kqd64dzjpDc4Td8ObbGna00ON7/CMAMg9
# DATA 3oqJ2x325tgSO3feDSa5cQtzTK5n2mONnSJqOsz9Sz8YD9TSVDr5jBJxRS/soRb9dLZtZS5BpUW9GKZ1ZLrAwb2Av1lf/1YbH2k7
# DATA elrYm/Uxd8QbN2ifYNDWYJuTjdUvhi/4csbp8xymNxqlNx+kL36MlupnEm0G5MtrCxdBqjHpEUJyMp8Qvf8i3cTA9kQvHmgYjFUm
# DATA MtOlAQ2DXdDhhDIF3RApEsVYbsfTsbAp0vFVJ1yOstNLkFcc/GbcGjXFz4zBgXGu69HbjNsJ3diZ9kO9JZKXsOBV9JJR2I7CJGfi
# DATA n7KLlaO1H4nrNaTONuiGk8OMK1Clg3G6jIlmFHBbEpVNkAPUOECNA9ScP6Dm+IFjoznHJvbr5djfpzG/z2p9OxiNg9E4GI2D0TgY
# DATA jYPROBiNg9E4GI2D0TgYjYPROBiNg9E4GI2D0TgYjYPROBiNg9E4GI2D0TgYjYPROBiNg9E4GI2D0VwdGE25EpY7p4XR+N3qMwWj
# DATA McvNJyXRlEsNr1wp9hg/U6p4fqX8ZrlaymZHu9soVhf5JxVKQLlS/6VfKs/zTyrVdqWxjH/CpZQNptxseqVK6T/6zZJXKhXpT91r
# DATA +p/41YbX8Px6yfOrPr2r7JWa5U9Kfi3vl6kMQcyp5P0a3ZKnb3RThW7y6YHKfyw16dGSV6YQyo1PfHiRK16F7inXMumqhI1mrbgI
# DATA iJEI5cmEz/t+Y+BXKF/woloReJ65tLabnWbQXpZWhZ6hUozI/FDsmkqxmrJrKs2iVYEr8uVwSW3utMNau3sKdgxXZMOO4TZhsWMq
# DATA pXpQLR/Ljml1O91ahh1D8Wm0WxY7plxrckDCjqFOohmEFjumWm2VKxfOjulTKzgWHgOn0WfprYbyYnFcVOoWHXvs3CvRv42f2eZ2
# DATA nc2HNMjjkTQ2b4Y328ne4mWxMK6rwpL1U7KwPCxVejX5kwnNUxaNAcrwKGp6/wy5Rop4LsUUJiwjryp/jGtUkt2AcWX7c3xrjUcF
# DATA UacM8+mP+ldbmGy98oC4klazQVlmsy47x16aESsDclAbB7VxUBsHtXFQGwe1cVAbB7VxUBsHtXFQGwe1ecGgNtog1NI+WzuvrBvN
# DATA GH6je30+daEey6EPXNq1eiplVqXavRXp3muXTeKdm2jnH2zdSdW8cFjFknMZUg4rTRdMX7PMGnPywZ0bdueGrZMv7vSwOz183Onh
# DATA lVqTF3Kq+FXUXCjNpYGbk8VPVX/iHPTSoTWHNx+E4SM+4Sht9pRac+nYcn5qc2HYV6rcLVkloQzR6oPK0X0BsnP6vLECt42oVDtj
# DATA aM95NEcK+4cXoDn31hCHmifSwyZKKRv2cjcVqL4A8bmH7PpSaSQTRPXmVCdo7MhD/bpzAbpz9+UoMXyAZMqpJBu4wIWUK2vPvYuz
# DATA 1oERoEPLkxEOJguZl9gLNR2H56w+pzwwRjo+1WTMKAOkh1t1QsypWcowdAGTTA9iSdSnovAiAQ8J1bnD+twbFVJ1zc74UGd0imoI
# DATA +gfgFg5ClpDHLVioIkOj3y94b0dd0xxywD30F9uiUlEdIipjr0c/jkMsWPUP5UnuXg6CRKKjiUJKrZbroKi8o7HBmyva1TSpwBL7
# DATA vgqAWgdFU+pLD77BsToRD51MerRLQ8oqyQCdK/q4P3WTQ5x8520GNJ6wFACN1PMSP3Mj1f0QxwHVKW6ZtModMu4cLxv/jJ88dshJ
# DATA Z7+n9ruz2J87i/2kSMmnqAPEi/lmIXo9R/L1iOXPFRwFoudDj/fyroFIXrJ80JWX07gIPmQqcnTecEhbDuq0ZEhrk4KeNt3HsSpT
# DATA HWTix8IpSniqNFeQ2NUgpah2N4LY+OpYHgYNAFvoNLTxttefDqJhPKUporGJhlTJY4jYjMJ+H9LuGEN7SnGd7K9hwftFS+T2yTDB
# DATA pmtoKfXIJFWYA+bZ6Lfb0XgDBhrfxYnRsXgXdhEFQbGjyku1xjK72OTj8yMhb0M4TKClHiQsoS4tRGs8DyBhPV73fnZDe5l3vyEt
# DATA KCHzMuGl6IL3TpxMtP0n4kLM/tGxvokMkvYF9hKUb6i/hm0AYXvqRqiqs2zIfEyed5EYq2dwtpqz1eyRwTlbX1xn62rm5NOUcHyH
# DATA Fyt1fVYCbHz02oJSQlqP4Qj70G6T9pM6b3LsRmDAJDvRtOOw4N1LxQBxCkdU2gzah8uQnQaBpR/IPk32HXSjtpfQdL9tPCst3kqW
# DATA agaK5uKGGpCcYnF8pI1f1voQk2EwHmueEB8uwXvg9VliJKozjou0S7XOjUrKn5SfTHmy9I8pENFc4RwHdiTkcORp5X6K+30rBUsJ
# DATA kGbxnKuJfH5ZtgSol1t3mI7SfurlmDvM1H2H1WeMmP2+XhqN4A+NlTU3fzvZDdyq4oPV9+yx2cPILP60+s4W22mskT0WK0XfeV1S
# DATA leaDjMfaWygr0LafD0PDGlfhWpvR8nwG445xwvOCv7jjVQ5aOTAHkuKdwab1y1I6V6HxlHPitknAfIwlL0dssN2BiGM0hpAp6n1q
# DATA tsJeyytNzpxIjOYxM9MapDSMDeJOyH78CexZGH7aghOUku1MhAPSSHWGLDSkjeyJ92sacAu2f3VDX6pntsmxpZFNiskaLWEGwCuW
# DATA u7kR0TOW03Xelj1R8aSV74Ql9GB1CelqLIX0YMQ+2GwJUTPmjkQ87sC+QCuzR/aPuEEDT+q6svotdqBZA8HzsgoiUqsx1Ecx5UDp
# DATA YgejslLOXjZ2Cq5+wdzbtGDuBeM+i8oG/YEumAdxl2GsQxrVWDP1AJM8GkH3snOzgnd7P44wM6a8N279nO365lIZUf+CyVlHzRIx
# DATA PTxzedgRv7TySPveE5bH36wuD92LS3n8DRksCx3ZtN2e9llNFouA6iShahx6sqpYetRL8UoCzmPTkFHw3qTWdZijIiQzJI76onI8
# DATA 4F4sHgxE/pmMi4GwxOinCDlo1ovPXlBpiq5+Md3ftJjuT1ut+f7sVRaxVr1ZOPw4Pkx7MC3GVfDej2i625lSR78nS1FGPlmvCqUW
# DATA HpjalFftYCp0vDOXhR3tq9+Jvb5pJ/ZqNO7wjoEhHEDUOIZW4+mJ4nVvOog6eSwUssS4Kg8edRI27CEtNIFl/n6gudTpOr/N20MJ
# DATA m96OQiLjSW2bgBYy3ENnLqfFBJ2qtLL2n2xjtO0/c0Xy/ta7sd5wqDW4xeQXi5uX/hlqGdCMBdmhS1ktnF4ME+2Z9nilLLSkF4cZ
# DATA FNr/MfvXoy9nXx/9HqwyYMzo8xezb2b/Nvue/v6a8Wh/9hh29mT23dHvF8Fo/5Uxal/NvqNn/+jRXxzg7EmOQpz9ib4x+oz+98Ps
# DATA G/MSm6RGN/1l9g0+KY7av4GKhvfLe3+Y/fXod46K9gxAuc02B97yGk8ONHbVkLkhXizk1RzPjHibVQgTT7MAAA2FO4FlZKgDEDgD
# DATA OtAR6AaK6Er1eDzhPWN4ritLWMYpAE/HWnIalOXRFMTOd/g029fHXcRl09PmC+TiEGo0WgT9eC9FfPEOQ375PIf7ejdKu+nXo4mF
# DATA 7zg/hhpMaXVuAzU0lhGcs8Hh044vrXPnp70jGHCvRcYFdnTRvL9H446ZXua0kZXEOAyFjIQhi2Siu1N7WjG/UaTxx1BJCdPOiXW+
# DATA cmRTyXLkOGTPIhNm9TGBARWR4DUwWE0W2Grr6+VqI2aulT0twNr66DvAmhv/z3n81xC2Uwz7L8Ty3uUM+ec+4m804J9gvL/44V4q
# DATA YjbpZpS/Ws3nIrht2YTzIMkZYqBjJtWtQ4SUkzOM46m8SuI6EaBTMgiw8GWW3jzpl1phApdWOMbSJCeaBur02IKKXifqGrYbJfvQ
# DATA UySTDZltY2Wu8bYaHFkhg4L9EmH7EcYmhSbjOibcKz41zDuBhDYXJbyHKpkIjYuXZsNkIqYC8iW1HG4qihnoWZMphTAIhtMuPo9t
# DATA I0F5XuEnYJtmfJiPhw7Z5pBtDtl2gci2DUaXjSY6m5jEl2jXn8asP6tV78BtDtzmwG0O3ObAbQ7c5sBtDtzmwG0O3ObAbQ7c5sBt
# DATA DtzmwG0O3ObAbQ7c5sBtDtzmwG0O3ObAbQ7c5sBtDtzmwG0O3HZlwG1+tdwuF08Lbqt2a2H3GQK3ZdecT0pvI1vVK1can9Sq+XLN
# DATA a5TzfrnUp39KJa9R9fwi/VL2/BJ9quVL5X6t6VVrXrPoleqflCt01StXvUrpTd9vfpJv5Mt1r+Tnq3NZGja7pU5rDnrm1yu1cmUZ
# DATA 9Ky5WHKlolcpVnvVemm/XHuTvmZfYMLKUthKlIJSrerV/bzfGOQrda/S8OrFvF+nLxWvUvNqDfqyccT88kLMqj4gcfVP8mUq1Dzy
# DATA ovYOBYDY9st0IUOL452c2ZeF3XptBeZOVeB2NOYTdo+l0pdS9JtfZ5AcqxrUsi3ABEsBwLDx5OkistaThxuNbLXvdvm77n9ZDpXF
# DATA X8sNqjcUxgmxcdyMNDZOWqSFjQurjUq1msXG0U2VUi2DjZsDyQk2rtlppti4SrtWrdZTbFyn3W51U2xcs1NuFsMLx8ah/R2PjStr
# DATA o0BMAv3MCn4ckjnnX6z+zKvQnzL9qVV/Zgcxx4t7a0BTiUkOW4ERX+9dVuygr3bM7WlStVi8Oe/ME3dPrrF/kONVshUrYioagFeN
# DATA Pt10qaBQsfLCK4+zwXh6P0XGIDHzJeyq1i4+7eXMMu1UJpXoj1/VJj/7iqIJWVjtDMhO+7CpXy4t4OeKq/lyJvdzdg6sMUWOSSBb
# DATA CY4j5zhyjiPnOHKOI+c4co4j5zhyjiPnOHKOI+c4ci8YR05ZHNkOIBpS+Luw9z7YkjZHCb8m36EIw9nAJuYHWw+DMVRo+RFPbkbz
# DATA usYXqFq8js102/7ONcqN9qDwAf03vG2dEr/7XvYYHj/8TjDpFXiGvs3h/NwvVBFCerxvyaHxVPkWUlym29eoufTYijtE7Q5Rb3KI
# DATA 2j7a5M5Su7PUa/SSn+4ZazkanNNnfZectL5vzgVKHcllldXMoV45sKoEWfgsMezoA6XDLCd5Q1bZTw9PjoJDTKbl8CS0VobWycmN
# DATA NZBfF9XjljCiOiBQ4dWB6dDRETjd4010j9tBMg2UbBo+rb4TXSplLW59Xz6uvpc62E4cc0b/Qj4+CwrIaV6cUATxzmoRRJ2rIoJI
# DATA Rtn4sAMdomC4HySpAiJOTlLzgoJ4O2a3yXQ0wrlnbDTAYTRvLLKQCfAccpidvWDU1MKCR606wtHhOR0dHg8748OcFwbJITeUs+se
# DATA zqXh0iQqrfp3foqhpiYrnWrYDuMpzMi0bNrTpEc1N2SRXJxBlyPUgchVs5mTGhGwKmGXCIYBBdUD9w5dRKpMrfQc+Hj4FPUD/tKW
# DATA Zp6cSZ06TcAzUDDvb1ww96mq5+FWOYQGuKUcygebc1Qio5BbDzcb3UAYJIOCo/4IDUfrhuIcIRSroBgejtg2RIZbahoiOIC1LRnf
# DATA on4vnrL06Nn1XTNJubRSOnXn9vamnds7EXbOQMNjOraUkWmCQnM+7AqcxCPddLrReABx0unIUwUTj1mCjX8V9ZIDStQ4bkl3Nw7x
# DATA lXXDpsMeGVVQN7BlPM5SJJmYX1qJWIPkCYvk4eoiMcOtlMnDcRD1RS8lILPGFAp9n8A4gf0WSw53aNoDIw9V09Awx4FqDkqzGjBh
# DATA rTSTKkmkYm8iwtI/FLW3MxdMNvpXv6082LStvC9zUpqgRiOqwqZgULthOdPUXbYIwbDmYZyno1D1GCU83mOaDx4tNuYqZFYimuFK
# DATA JHzCotYoXXhOz1wUczF+cbWOnwc5Ef24824579Ym3i27ijnvlvNubezFWukEuxjvFgtvGQBe4O3FsYjiad/WldWvXef7wpEGz/aA
# DATA LTi1hG6KDSNqH7K+lvE2qeUZRjMNsf+eJ6pqoXS7PdhRbi/dMGVSilKUUM3zpitLrxjXT4l3147Rc6MXG0RsIJV4W/Ug4C2veiNv
# DATA OOKt1wV/tYOMV5BQy2NVriOjWpb1k6kbTcz0gwuuKV8RemH3dG54vtcerPZj+YUqOxAosCgc092Faub+BV+WsrCMo1A23VAQd7V8
# DATA 4Vwva5lJKD+KAh8u0qmS3Ve26ZJekiYeiXk2ovFwIhvSr0sQZzSAxEjBYGS1N1vN8uFY3K9CjEU/sKAS3We9xqH20uZkxsA2HHtF
# DATA gr0gkl1X2BIvGCmaPRQ8A7lL62nB40LL8eBnAVlYvDINEnqVibaO8TpYU6NoKBgrhEkWsZEgxIIiK6jh0BgkHVuH0jxFmC+AAqW9
# DATA iphM98Cv5Z0C6RqmmrYOtQQl61WmspNTtlAPPbNdQO+JG7ENo/GyyOrn3vBMhxpnejrTcxPT09maz6+tudI6vIJq1Xyiw5wuWDTD
# DATA +pYZ+gbMTo4VKOTjUJYJE22Fpg+x7BJ3vldP3frqS77y33JO59bL1IPONyx9LBDhmiNcDTnhZ51ZlAtBn7/Ni3DPH9eTZtqOMVmQ
# DATA dx0O22J+G/2rW79YOO3HO/ioEBfEza2n+AunZQNh8fTYirbH5uDgB8EhT1+g52wMszu8ZCeTo6FZFIQ/cY9CGh3K8qLMnUAjHAX7
# DATA PHcpePd5OWuiLSh1j7LPUCvhMhZnHBs882tdAdbDyUrTtI6NKsF8Zbr7eNRHqEn0GFvXZRlSqvelwz0u3XhKMWVUofbD/t6Uugsb
# DATA VvYvR18e/ZaxZCCIPeHP3wFdxtiwP4Iohl+OvlyklP1v5scvZt/OngBF9le+8MejL2ff4VLOm/1p9hWjyH6L77iBX3f0j/QHILKv
# DATA 6XUAmT2hn79ilNm3FMD3+O3ocwrmW8DKjj73KIyv6MI/4iLQaI5d9kxYh0gbT73gD2G5cl17b4BIGowfYZUvGIY5uD1oVjrmueMo
# DATA kOkPBhmaoeKoNK8hQS/Dmw45MNYmn0Z9ZqNSiw54NydNLIOJQFJDbNWnzmwttUxg0qEMlA5aZtuKVodx2eiyuVK5OHJZJ5JzmIm5
# DATA 8zV1hSvqAr0M4565kyqd1MTxOcPLeJ4fJbwBAc2Bd4bpqDqC2Waldu4UM93ZdCN+LuiLUylp98LOVLaJ9IUdD8kPBjlzL+ax2qvn
# DATA V/ODaAhbO+hT5cY+kpva08voDLHCxiEFLCCFaIguWMxAZRlJm+wbfPOmVXO1iZNtak8LX7Y28o5e5iyAc7MANLfs5AP/C+EgusxB
# DATA /7zH/I2G/BOO+Bc+4Et9zCTeppddieZzEdyyTIq9UOboiXikmMLtxd3svj3OhkmPYrnH6yZodBH2aRrLiBFHg2DECZfXoo+ScwNU
# DATA O0FdwlKLRibJfk0ecaXee0acLdkQW8Y5pyqFR9kxxetkwAcQRNxlB9owoCJIEEuvgwM/ePmjYXwgpyM6anMpsFGjkIu6F0/HYH8x
# DATA gypqRX1kFaw7Bq3QeMS4KRgLooHAeC5zhkCBnIbxcviU45g5jpnjmF0gx2zDkWajKc8G9vHlmfinsfDPaOA7kJkDmTmQmQOZOZCZ
# DATA A5k5kJkDmTmQmQOZOZCZA5k5kJkDmTmQmQOZOZCZA5k5kJkDmTmQmQOZOZCZA5k5kJkDmTmQmQOZXRmQWalRqdZLpwWZdbtBt/gM
# DATA gcwyK84n5ZjVKE+KlV6t1tgvNytv1uYRZKWw1u4u5mTRp6ys9KqNOn8uAzKmPlcoY/lzo+H5lMPlSnHgN4p5+ld99vXnOagX5Xyn
# DATA W1oG9So1FqJQqlIUiqVP/HrR830g2LySX5z4cBs3jsOH1atBvb30TdXaAg7Nr1fBJfPKpXyz4vm1CiBofpUyzi8z+a3SPOZ17XKt
# DATA tZxWZkHU8pgOBBDolxrtNZeAzCguKciMImVAZoJjS1tApdytlzbO39qSV5WK9fRVZd+/wFeVhcgmryrV6hf4qmrJTlWjeIGvqjGK
# DATA TqeqfM4ZeCKoHHdpGionvaMFlauUauVGJwuVm0fILYXKhX5Y71RTqFy1UwsbZQOVa9faYduCypXpvY3ahUPlZHdhXpYZ9DBX5hmE
# DATA p1enjO3SEPPPfmYeCvdGSJ15FOQW6W+VZfQ3+D/r+we5mvg/VciDYDPIW6G+zq2pp2dpoPMLJLZ5r8tnwbOpSiYTDotbrHB9/bTV
# DATA oA6sk3V6ncwO89hdi6Wq1WA4K6vW2HMLcc5Oiy7QOnSMOceYc4w5x5hzjDnHmHOMOceYc4w5x5hzjDnHmHvBGHOoC9GEZvjjAFrs
# DATA VMFuGuzc7q1PzZxklOxyPZFeis8v4+qHVsuXhr97yzT7qLv9Y35UNdydTxWXTisXQQxVznwx4mjEXbUYlzc/k1d3prL2vGsH9HPB
# DATA 3eFSisBjLp0s6dj35v2dn/vVa34V0dGh3ZIAWlOaL6JQTcxYbpYVaIdh2EnAu9PPAJInMgSJ0V7qhgfSgYzkVJ6IfdElPsGYSQ4y
# DATA GqcYd7VZP8aLJatk8WmbJ3Q7BVl82N4Ocvu5iAohuKYM7f2dn29H1DSKr9SKN/ydXBGbvrjVY/1pd7B7a3twa9evVIqvfLD1LlVJ
# DATA PmLJoSKDlOHD+dTtxzRnHVyvFXd+Vqrs0Aysw3pW26XcB1tF3M2P6WcGP6MbF2+6mdYcyXLUgO2EY62qDpxHuxy/baSeUYP//vk/
# DATA I2OTm7hybXdZYW5HL2cL8RW/eqOoc5NDvfnZTuHjOBrSswwulEirj9eWvLIbDaOkp0RR/aouTJyWFYeLABDfG0JlQnAAeJ6hh9tz
# DATA FSava8WOXS2o8XA9MtmyQ5G8yQVOJZHXswp6/pV1JiO3PDSeNJxPMQ6SMaQOHWvlDC1uoUPWbEVd6cy8iwLX56ELk8foZ6w4StgP
# DATA dJj6IRpwEZbBNOqDaE4pwilFrFeKsI4pOr0IpxdxYr2IlTqlF6IjcW86SRsA79rSmp4yshtRiasoY3QZOvZirIiM+1ismDnlelxK
# DATA dev1/abzMheM0HuxeUMtmCvh+hV69GrAZUX6CU6WMw/JCHtvq5H3OCV9E4yJUnolVdKvFJdJ6ZdtKf16qWhr6fvV1VL6lkGD6HPE
# DATA aWJCsyquVlk5/czNVr7ZQSyo5XPMbpWL2v5Yratf4XhWqsffWeMwa0vCXNDe1wcYKd18EPGWMoqFGYSWQ7fKLypnUiYUJg2cpmy5
# DATA acfHfCZkyumddDzjoVAmILesy3MFcj6vvY9xk1u8/db06sW8VA4+ejTQjqmbyLw5+1OK90zLZSUdQXoyhQl4dpEIb8O/J1I3yljR
# DATA lrytnGE0Zjo0obPs/kwnz2YQhD8ytygBXqrCrD0DyRnW02C4AYs5aAbBKg2arOiMTQVb5H8t54RJBmbmDxgJ9QoF+7b0EGRDwI7l
# DATA Gzz74hZZC8PNS9y85Jh5Scb+dFMTNzU5fsbxVCXuMMajgutIIHP6qcrd62YiIsAD1nwybY1KL0hY5AqCU6w5ZkSocqKcNgjEcWmE
# DATA 0LRYw/zkYg69gG02NvZbeLS2ASZ8zfdFeC4UwixcpWjflBiq0ImZ0jCji7In+WSKaO7xb9PkkMbcITO9KIHSWeQUhEimR3qgZSA9
# DATA dxfJIx3oqBdP4r1xMOKhehTCkFbyvtGYpcckidlhbxIwVvmdeCzKumqsm4ebCiLZsvwktWKOWDg07sjQtx0oDDK2CaqOTXz3WJ06
# DATA AIoc+nC3hZ8mWIleYONF4SEHYYCl1uDbWxf7qMNW3drIzxuPkgKDFBCIcGIIwlDxnxjQc5sF4RT+QmsSp8p6wrLNau+pYmmhyxY+
# DATA gdVrB1J/16TpNnbYD2OQW+eTJWZClhu7oKpoKjKZhffg3ldvRr6S2dYDwVchGyQL+AcAexF5rCW3WbYNRk0OlWgoSQHzDt7beJqo
# DATA /FABR5QPt/fjqMOS1KzSBoCCZCkNUDETYweQWhvxSTfenbJ8Ss+x/luhiSgHuEzKdJyxoJ4Rro67MguDDt1gEHekcaPw+LIpK08f
# DATA nou7XfjUddlpDWspw5w3mrbIQrGeY/05boRBBxaQN+Y6LJWVxi6GF/MrPZDYadAhSzuhNrkuiQ+ABldwrwkGESuJIJTJC6lniKDt
# DATA Rd0dpXVEz3en/f6h4q2omLIbJ+GKKukeZEiFrCwofcJBL1bqiNRBYicoFfG4h3YoBYY+fh5RK4bp82dPO1qYs6U3VoN2pvNzbTqf
# DATA lBX2lNWh7T3/62FhDzESaNglG1VS39fTwq6OmvQzIal6HEEi3fevWV7nCRXLKmSfN1NsXnF8KVJMud9YzRuFyrvQyAiSGpGIWRP3
# DATA bXdoONKd2K13WbtEuGI0VWF9Ypk00fvod9zzepRazug9IJk9hF0uNDKqN+m9MjOBTSu702NYeBGkyA7VTdfj/qrmKfYy7FxUX55a
# DATA BMscjGsxIXDFGpLzgv44LDCWIR6NUaOT0DQzUXAOzHRVttmQYT/AXWTnZrytZHNDtNjWQmdLm6eQklNTFiXXBu7COtuCrfe8WXkp
# DATA 1uwgbCnxa5tq9r/Ovpn9a/7o72c/MGXsyez72R+ZLkafjv7u6PPZVzZh7OhLXFkEnP2fuDz7mh7+hhFl33j05Su6+IQufw8y2exr
# DATA j+/5EzPO/knuO/qDApl9BZIaveBL+vcPCmTG8fkKcTr6BzDQmHf2x9kP9APd/2fHNntWbFlp5Gh4Wnydl6wMeRPrQDSHE3VxnrzF
# DATA FNwErR5xpFb+HlQWmSEv3qN4n708wTj1KlkkRDSPtSizN+ej4XBmtk2bdhSXTTNbUjAXRzQTn0qy8HJ1ff522UFg7r4fJjQCtWXA
# DATA 5kI6Z7SZuJdEzx+uFVn4Y2qBA5ttVHjnzjW77Vl65+nMwNQAXjSGkM60zxSO1iH+xmkK5Z4D9UQiKHbOnXvv0f2iaZ7TnAq938VA
# DATA TNj+2Qe82KOL/QWe2YY1c7WNs9jsnhbdbMOkOM6ZswZOaw1orNnpjIAXwql1iQbARYz/Gw3/Jxv9L3Hwl/q5kBMW6uyptKCLIJst
# DATA JJLpZpRVyWK0wDiTZWWPqidq6g0BPeW8Nx8+vPcgpw6WqpVhLhneMzom+4FXdjgZGKHhlEhpSmNVltrzoPNUj7mb4s1MVfAor6EM
# DATA ljUAkLKoDcxZagRkAWejcdiBbyRrFNjGQI6bKToLDwbGsK3MA7YKwKES81CQUxz/hF6T0s3YqZIcJnyUUt3TcnwzxzdzfLML5Ztt
# DATA NtZsNPE5kYF8uRb/aQz+c7P3HfbMYc8c9sxhzxz2zGHPHPbMYc8c9sxhzxz2zGHPHPbMYc8c9sxhzxz2zGHPHPbMYc8c9sxhzxz2
# DATA zGHPHPbMYc8c9sxhz64O9qxZadZqp8Welbv1busZwp4trD9vhD7jzFWZx5QwoW1VSpnDYn6tlM31srCcJNsbmYzrNMJq2J3DN5Ub
# DATA 1aqguubxTRXJYise8m6Jh7Cv0niU5w+tldJoVOaxdct4YTWLF+Y3G4ZBlSGk/bTSafj18mLNaVSo6jR6Uues5AW1VrMdLOWnrUte
# DATA SUhpF5S8kkXz2jh59NC5Ja8sjK8LSl5ZPX2i5NFDZ0peuVS6Eo2kXG5cXCMp1/wzNJJyo3jmRmIn79wbSSZ5J24kSN5ZG4mdvHNv
# DATA JJnknbiRIHlnbSRVv3ElGkm1XLm4RkKxOEMjqdZrZ24kdvLOvZFkknfiRoLknbWR2Mk790aSSd6JGwmSd7pGYgNbiw2vUq3uV2q9
# DATA crOyn6/UBnm/WfMqtf3ycQDV1Y3gNDRMtnQNDZONZouGWW7VSo3qaWiYxTDo+hYNs1wLGxVDw2y1251O26Jh+lX5+WJpmGozr8zu
# DATA LGePWnYzfEyesJOJbjvVmrzGvmTbRCZUzF8X75nfqrC4ZNbgJbNCA1tlZNEsE6paMF8bco1Xz7KP6Vng8s2G6d00m9wbB4PMGt1x
# DATA yVXPLFmeX7xBr9Qv5Pni3akXcdUOSXmRL0UkroCFQLDUsIj6VNUuu1zQbDbhgTkZvJM9RktSxW7DBd/z4nahldxPR+t0tE5H63S0
# DATA TkfrdLROR+t0tE5H63S0TkfrdLROR+s8B1rnIppzL2opgCJW52B6KjimZlDRlet+sdKo1ms3M3MW9RgfHsZjGnFIhvl0hCvXfDxZ
# DATA qtxUbMy76hg79AOGk17/0HCuGJFIMaF69Tr292+XGIv4RvSqIBXfxjlzOaU86k8TD4LNnnoRP6uitOr5216p+jPztlRoR+allAf7
# DATA IaM6tykOP8ca/86ykGyWoXXO1AnCOEGYjCDM4qFjpw7j1GFOrw6zUkn5IlVjdGcNOQhpLyguVnLARhveeWNJyFwdHbPLABrKUMmg
# DATA DxnIWIWDrx4DEtRPZrr5JINsgxthKUjQtziCfFNR32lwgqtpgmY4B0tQfUbYLFgywqCok+Bt/2306nFARCs4kxT7mklN9fi0lE6Q
# DATA DLE20APAKyomwfY7x8dXP2ciay5YMd0s0zeMqbaDuJ1CKBGSI6ndQl3XKAqPqy5pICl4Mr1kol4/Lua1NbFeCfkzXYCeMvF4qAr5
# DATA mYf+LSP9GQsxNL0feiaqY8Ly4ObRMfI6sA24SIMBzwF4eYYFYdRcs02TKlaLZqgJ9kbS9CbnHfSo8pFxON4LrdBU7na71Ne2pmP4
# DATA NvAcTa7GIRSaookW+FH+apl5JCzLzUpMVKUOxUBmHUy7nhW8O/GA3WLU9eWUWM+wY/SfUtElNZnryBPBWOkipbZMCpkdULymY/at
# DATA KvGhDaiBz5tSjGOeuInAiomAs/lfCJv/pKSTq6IUae+UWI88eSPiEVPUEnk9GiJxQ1btobY1CNeyT56evOSzpa52nLr03B6PiwCf
# DATA LAponjf8ZJkO6VIASqbs9JYYqcjLAH+vw57XJsLSO1jVc+0dr4ppbQyNE8p9K/If4yojFhwESEQ0PoOJlLkyNzfBYT5Ip90ar/jm
# DATA w3feznl3HjzIqXFY2gsPC0rLHRBLmReJ0OIIKqGBVlJlpUYqBSP7GSXpvEGD7biBRxMM22uIig+kM5ANb+thkbetSKhKrFN0G0qg
# DATA QyWPyrHjBFHCOiFofuGwDUXQYUjxU3qsOaq9VF17eplN5Fmzqqxr0ZzZDuSYqGvBWbGmdbQVTJENbnXAMBR/hsBIYfaL9j0b0OND
# DATA JYmpYlnw7mlODWLOq2O6Iwu8bhD1p+N1NMv7EgwWrlbxLF8gC9zur50N7mzwpTa4qiTOE+888RnrbqXxfnX027lOY6ROcc6BJ55C
# DATA 44EXX02UYONezINkVnxcu9Dn6WfTEXCCBe+X2CN+aBAtdEdn2oaIzABjsZE2Nv52JhqzvbOxkHuqWyDNE19vvawNvwc45s0NG/oV
# DATA iQJgy4xD9QUvXzdW4kR678kYH0WYG69qi7Oe7I1xTGMwNeze0hvekzG9C2rzilveh8mGVIoWN4tN49breOd1/X4ZjOajoQxVZcAZ
# DATA i4ff1Ln1mtqcyDU452FY6VLfH1OZMfaTqtqkw3eqMSLnyWCc01Lb4NwBU5z0JNyOitaKeLwTDKlOdWxb0ETmdiqBP/e7RME23Yz9
# DATA RSU6DiHezYsH2vI6PiK/jMaTKRTVWUrcioMqYDbzuLaypDz3KeO4byLzixErqpgbqJKHE1ZJH/HgSRnU7+uqnljxua4K6rqqdCu4
# DATA 9Oux3w+0nZfmvZh8QWdAg76e5aRsH60krkjtSS+e9jvcLsWcHcLyw8ZzTK1EXV0KuOCxfUkWcD8+HHAQZJ+DZx1AHN6SoQeL/uO4
# DATA xQOnkpifDpmFqEJaBwQfxgdKr1ybzsGkp6P//pjl7KneeyxuIs5uXm/RfmN2OpM1TsEE2tuMXoo6O74HPzAjNbVxgYQCZFHfzhMj
# DATA kOqHcLDTcB4O9b0dxXpM1wbXJeYdcUWr9AQing+/unHvK886IqbXM1KuQi/sj1R/JgueVl/EMvg0UMYZqMIoDB6hhKXHRN3DmmUn
# DATA HOAF9gxLgRUoFJkPMhYercCemik7xgafm/VP1M9osCFD/Pmy7T/77MPPPhhuvfSj5/0/yvqw/xE6jGg4BVR1dHju78DaZa1S+ZFa
# DATA N5771y9Wq6UfFdP/flT0/Xqx9iOveBkZMEWbo9f/6MX87yc/+cn9qRAi2tSBRB0eZ1ApthLei5xn7EdaQbw7b79FvQYvc1L7jvsd
# DATA XsKnBwoU1ksilUK27R4fttHfPyb7UH+Ok5d49EKn349anrp8j77qW8bmwWTaUv4ZfQVHsjAc6O9TMl1eeun9+7fv3bt7Hxuot7a2
# DATA XuIzNi+pDZZd2VfNzqZtmkx2whvdZGuHdzPiZMgWGHzXqVe8Dqrv9XY/ohnM1s2XZKt1NykgH+Dme3A4bG/joZy3RfP1xpa1A3WL
# DATA nUJ5hJ5Pc2trZ0f7lwrh42iy7e/cfGl+32c2anyO7CP1EL2BeseDIb85DShsI7dy3q9UZJa/+8PcS57nfTqRUyQ3fN7ukBsEj1+d
# DATA drH30a+VG5XcI7IyH0R7w6B/Y+vBW2/87Vtvv72VSyadKL7xqy26TsPDVm5rFI3wj/r+4Wc7KnvUxtRwPKah5ze/0RtVEw7QvsCL
# DATA 5bLxdXWWyB7i3cxpLf18B2PBJFbHKlT+62jwg69wQR3yS3AwCq//sRweKkTJg6AbvkV20R4OKeD2AvLrDlayd3Dn3DXvZa+47PIt
# DATA Pm2zNA36iorrAQyZbRXf+TfS/emprfmgvM9eQiV+6SWaQsNN+RHTjbajYTKiUfgjKXSe/O/cQBEjC3gFHZdgA/CHAlsTCaZQ21v5
# DATA rR380A+H2/IgJaTql3ANT47DAvYT8Dbi7fHWr27n/+cg/+tivvlR4fqN/5D/8NpW9oX4bxxgKvdLJOwuin97663hPk77WD0JP7O1
# DATA w8+ogXiXW3omMTs6EXILV5ZtqvmTj3BSl2Ja8X7uYUOv+md9HDhcL3zcJls3kYmkigHszXEHvQH6owLvfthW70TV+Qj7q7d3djJ5
# DATA mlBMJ8GwjarIj+c8nB4w2amu7lC18/yNckdNdRXGNByr2Onruzqevyp+KD/oG7HnW27iQ4lbb3WoWLbU4+FwPxrHw4HaG27fR9O5
# DATA brRH93762Y5cuTvclyNBdlLnK0GQ71IN+PDTWuUzutnEYkdXGitrrJfPZY/1y45qPGfJJJyGlgMu/BWTdek0oqGdA+krFouR78/h
# DATA 6C1HcovsPDwtwfCF8fyFx8Xi3KXdLbVnRa6l71uerPeGyXSE4YpmF1Y0VaLwH5/2/IhSJj0F7xjcptfkPH9nPjHLW+tHH1rN9sOf
# DATA 05M4tXpczHSG29WHnrNixlleoOExHHbUAVTTXqeDbRQybinQZIO6Nz7nh7LHOgRlDz+Nki9Vaxs037tWNJY14Z9ibQmODW+gOF6v
# DATA xe1HOF2Df6jy0YPjQ54+5WS+3Ob6iJMMKDh0ygLTI9O/oILEDizqexUtD7YM5rRM71OLRDeFfgaXlJ75wwfNkqGYLia9APuvpLma
# DATA 3m+XIjsM+aI4spTpUngYwnYJxoevsbBgPD5kYbvo8e4WvXgYtKc4UG5GcnTeNFXt6JvTDKRS+0hZMdyrmlt2vOvell3TzCPaZx6j
# DATA O4mTAghh2zqcHK784qP37//i3bf/k/cb+Xbn/t3bD/WXu//TnbdzXjEG0sOEyamjn7sdDi19BXVPBxJ5am5hMMjWRrmmBkq0w8LH
# DATA VHDbqspc46aZvmRiJ5wzWvHUdi0rsUAFtv2rzG34b6vDtQTdpTyFT3lx7+KjyfVCmuu7OOwF67KAvyo0IPXCx7nFoPN5VSU4dN1f
# DATA 3cDT5hu/zZjT8nKaZuc743i0exsW17JwE71EQ/bp7jCm9xzkMfONAJJJJBQquTxKbot7NFOQO0sDRCypiuBJbfPqUHSrwXeYKXrA
# DATA x8/4ogzsbLAf5uAsmEzH4UeyhXL34XiqDl7rj2J97paLOVk35es72YK0WowqVG1EwU812s7evtlwpcOc6wFXttDNukm2xLyIfWIT
# DATA u5cU+0JZ9PP10ap+bJRJpgeTSdDu2XH9cLHUlv23aZ77azNdnczLGtib5/cHnU/9XFUsA7ahYXcOJ9vqm7KTb5wgb61JpkRqIXtZ
# DATA DiB9ifm1iy0f/bnugaJtMnYxGmuKaDyQ8qFhrB1mi8eTbNq1nn7t7i/ffe/tt48tOXqSZknLnkzLq6qL63UIOOyoGQBGom1VjXlS
# DATA hJ5bz7ALt8d77NW/x7+oopPbcJbvo0D9TnOAvDK6KU1674VVMVY9wyb80ifoNthi6kH+B48mKhKZDpvPbWynkxncV1DxyXnyjScY
# DATA ypp9DAynd5f/gRCrCeinasS//tqrHk87E0aDqq7WdlgXvF9g0A48Rvd42L00hJey7dH4FIzIqJkzRB6wc/8uZmFb78bYx53WyLbx
# DATA obf4ejcaD8LOFsqIKtpHH8Ec+Ijst11v66OPUGIffbQlkZbiu6KuxDFOsQ/Ci3D7beb/K9VL9Ouc/69Y9H3n/7uM/3764+vTZHy9
# DATA FQ2vk+ngjQ4nvXhYfuknP/kJC3cIrxaLL7IwhjUGrPhiuSIehRp6qzdw3ddmlMezrX6fuoU1XkEsU9Qq+hv2NOnPvSCBb1B/jaAP
# DATA NracgKf3J8oKovnam06ivvnGcwjzLemv9kJSfhiHZDC2/ZHz/slJbywwPHOB2lvGecmxn477FHnpRHUS6BrPA6mP4XUUTybyU8l2
# DATA GT3TgVSNEJTft+2+DtY1TX+81iEXkSkYNtqxojIOPw7VUiDyRiagCZebfu97o71x0Al/CeED/eLFuJghirJJRi5sKNumaVKSeo6k
# DATA p12SEH2bepRlfFCk+jkZ/C3HDU94+A7LecOTUGwQ3eINVVs7OjyZZIzYbao8ANjwsyszGXnHBAdjJnouxUHrma78VIiSj5LDAfbL
# DATA bFt2JSdza/bfZ994sz/Nvpr9dfbk6Iuj382+ps/fzP7iHf0dffjz7Dvv6B9m3xx9Ttf+5B19MXsy+wvd8sPsO7odP3wx+/boy6P/
# DATA Qj/x09/h6w0P8whY9hIDNTyq6Mi5x8IARv22fEmUDcjz2Y9i2/LjpdNd7S/prvKJhGR6SD53poNRon8Lh1jn/ChI2lEk9gm2nGGs
# DATA 3S3pyZr4ZDo5nhyzutP/z967N7d1XPmi529+im0ndzYgAZsvvQwFdiiJtjmWKF6SspOhGBRIbJKIQAABQEkcGlNOPJnk3LiSm6nU
# DATA rVtTNTMnde4HkBUrURzb+QrSV7if5PZ6dPfqxwZAxc6cWzM5Zyxi7979XL169Xr8Fl94jx8A++ibW25mr7lKtFC9rzsjisgP3hUT
# DATA GlFXS+iWu+Bgmn8EN8g63h6Lrp5Q0/6RooASX0Khm91eqUxkUS6+p8IsRl8fdE4AiSZoBtyU/VZsqR6YFzARmQatonWWOh9VBif0
# DATA NSVcqBuaOxJz5W8ctMSN3plPvtZv3pLX+ltrm6s3t+9uft/tcnDNdsYhW3O/i8rg/C2miY98G3xDg4WdlyEBD3FSysHanXRxD+JL
# DATA 3uBkW2YFlVGLg3aKEdlABbVcoPAuvVWzyrNd51d192yhcmVxLN6X37qflS/yg92zpcqVZbgHyaYFW/ifLz5X2//3apP/BBjEZ2rH
# DATA f6FYwJfJi0+RE7z4s2IJX6mXX6mCwA2eVNQz9eQj9exJ8uI5lPhY/f3cqLGRFZKisANwKCU9CeqgMh6RDTg+9O4FlZmYSr7SebpL
# DATA rngnBY/RYW1+HngPz6upALb6fLPfnldtpbvxeV64vBBMw//54jNgfYrLPQHmpxgiDU+NVM0Jskw1/ufwDhjiz3EyvoD5Uj9ffPni
# DATA S8USnxldt7qmoh7Y0ZZWUkefvZh8p846aCxeht9L09YHevMcVuc5NAztP4VuPpm1+5bF01nw8lcvfwJs3Swe6wiEBhu1L6TBxo5K
# DATA /d4IMXrw3+ByrsZJL5gIHIuPWUNv9zhV7lyr7crq9Gyd0gVe6mpjS/nKC/lHcbXXWD/+ltz5wfzuxXJJbcZ5u/eyxj9U1dML5fm3
# DATA Ulb2BupxqhDc+LoA6nSIymQ1u2dpBhf7LEvH5AFsX+EnO0u7mpLUrJWnDN0fb83Z2kQ8GPlRtbST4HewmV/++sUXFcsB9G7Hnf9E
# DATA FX4CFaliijO8eAo8gPmDqlzP9Z9efqIo7CsgT6Bc9ftXYlYJyDC2k2msi7uwk/W45RTCl+0uE+rkSZiyF3BC/qS2llryBAf1BxZ2
# DATA VI9ffqKkHNljVkSxoQGQDSW3o7cxNkfDOh+nO9fWN8s6ebg8FOC6pAKcwomxNPxCe5YqApsRCZNXAL4yDBZoWZElPEfzhyqG/9br
# DATA IYc+0C+58DA8lH5Lw3j5cWTVvnz5sZoTJGM4lj5D2vqE9m38/MLT6brzTpGxmrBnNJFQdUCyLz9JqAQ8NJTAy43djq22uqWWRr0H
# DATA eddd32IDtmIX97PJvxVXkFX6Ij31/GPg7GpkKxtrVbsZZyAIHlEpXdnYaGzc3dyuLy8sLtzvbq7eWV/5YOX91cbGyvrq7ca9zdt1
# DATA TmOD0vGj5sO8tgy4D93U2YWp/VJ1prF9973VdTRW4CBIFF9b317dXF+53fjbD7YbW6s3N1e3sQjffzMs2jjKH5eWQXp367/f3d68
# DATA t7Xd2Ni8+73v1xfvd++sbP7djZX1xu3Vd1Zufr9xe239vcbq+sqN26u36og1i4YaWi24ufpSWGyFUFfPGmS43zC0rRbQ8PAGlSFL
# DATA FerXlcuXly8HS/TvxDstsyHSfPkLojBFwaoueEnfu4tiG9C9J4dgVOfNMgqWCHcMMYGwuDRBGlQUBQei6jIICZ8rwvlS9fsZ8Jwv
# DATA Xv6KhUF+80TrWiKCH/dXmPhK1kJfc0WNs3FoLDeFJ7kI4Grs7DryOZi+42ZvNGHvG3i6SYZs270d9dUugtnhd4UsX7u1NtjYVhK2
# DATA tX6eD4bqjvMwHwza6k6fplYXQiiSqPrQltseeBa39ymwAPErjM+s5qHJXg4OxKQFQSEF1MF1f9bA6TWcuXVq5w5Y0YxAShXAiay+
# DATA Sd0bD/cbtWvmx2th2eDk+gMyWXUuKcpRPOcZkfyvX/wGOSs8Al4LrPgzUEWoraAEEKi0qku//KXDqp3jGBeB+oBPef6G4TzwiLfy
# DATA EZjQh5HJGBItMSXyZtIVhudygkLjlyjX/BE6B9KDd6h8yQOCf9Rv9gMAMRP2kdrwSr5QBxx8pKqD0wom7Jldkvi8s1tHcd9mmXk+
# DATA Cj5XffklnRvciWBYdAL7C8CiuO5EGShnMbiodUHj1QbUXVNQ8bHgEm+Ium40iqU439hJb61sr9xY2VqF0yjdLWf6W2mUKb2Xn6LO
# DATA rpIE2kevPWNd5RXXr6IHrVorINM/4coB60Zm+IwEEJDR4KGVpWlBlWSpWOcfEqfjVrbifug/zXXZXDzwFikYJPASWH/kKc42hSfG
# DATA 7wpXxNsF+JiroCcQiJPL3bBJ7iSqXHuIEwLaOc+rgWxO1iitjc1gacuL21pXwxPbF8ZCCiUlTaNlH0ZVEuVn37PlrE1InoGBFae3
# DATA cMcUDgmNh502wv+o2cc/9dJQABY8wQ7r3lPPVugjfTCVPTUmfkZqzHGsMTBugiqu5E8b+nSl5axDV2y4/+n+uIcW2yGo3+RwIfqH
# DATA aQJ0VWI46jkOJl3bWKEK4CL6Tqe31+ysbTy8oh96vVaDMzSsPtczxtK9eay7FE48UzhAlXNALysZISlBuYzToclLKpbxAgNFspOu
# DATA ErpLF3RFZBsAHy840nj/oMIYi0vexTWhIqFYGWR3cfywQib5Y1KMqXvC56g0fx49HvAFnQLXtRz1FFnsJ3i9kxwiIf3EM6FVEweC
# DATA s+31jMQOCZ6BVz+hoYNqKn4N8mvR6VDA3cQ5oLslOS13+5UZrdtZVY4KmGl7BndBcXBlyYvf0Mn7FLv+c3zxRx7rH3hV/4grgfeX
# DATA m3DDMONaX93+4O7me568FJtina6jx+Pl30N0rixx8TL4zpLguE8idEOeeJ5gz0LxEI+roCUrs4QGE4jIKgdfkIBe+BH6x9bmAq+h
# DATA s7HDvY1WMCJqh16tWJpYX8gHeO3/OcF7OF1PnxlDrnT9dFQ25haFktRHeOd9nry3+v36+yu3761qPYl64Hnq4E3A5L+WlwLSV0IM
# DATA PebXhYtB1NlI1TBhGNGef4lGts9Q2PqKtBI/xou6uFyxbpa0OXDx+mM6w6UEXV31aIjdOW5j7n3F9nTiBHvXVPXn/8HXPtSW0tSK
# DATA 9cKn3gDU1z81F2/tUa96Jg2nOqbCGlTnJvpFO97bfPl2XdvFTRaEXJjGPyCL+5nWEQV8jPgxjOkrGroa1K8it1q7bcFS1hgeNZcu
# DATA X5GjabUPIZqxrj0EMi5Stl62wi6MlrB0sBe3A8Im2z866T6ATYZidKd5vNdq1rRFD3MxiLiDciXZS319OvUooxjlEtbnjIvfH+WP
# DATA 6S9jq6FI1AYMRB2p1nOXL++93ij06mWrWYeSlRDL65PcijpbcGqGkYA9GM/oPpis4QP1E06wvrUkbr27omZu696dLct1QcvYd6zc
# DATA M0SIkAaNai7bzmA3Z1KAINFYIzlaT5DQn9IeJYJSG8Ec1mSKheHOy3FANAT5EDvkU76YJkl6kXp4ER3+vV7qNXmIaAQNWho77xU6
# DATA Rbpg7E4pOm76MqGDuBakzP1i0HuEomDQd+nFUCa1CTpCS6m70FSi1qFZPUDf13KSlLzVKYP7Xu9RsaFEmwFQjIduRyWawpXTTOor
# DATA IcPgccFq45c/hRPkY8W1vhDsFpMy1nEG52N2CLQCx0hRv2CyVk8DZgEEru0c0bH8i99LltCol6Don0SFReoVMTqcRhSw9dg0V2DQ
# DATA K3XeW2/xjOKwM3C7YC/hUe4/1K7eQ/OEZRunoJFWDMmi2omoVkod1A/sYqoVYOjyoY2sHacSdD4AlZa/o+91H3QhWt/AvvIXqRdc
# DATA xOP+Tt0nMUFeqGrXi+GuADzSK0Bnua80wUnTJx3tr3Aey/HpwZFxjD58gndDMZTi4a8j3Am84g7QPKTucuvzIdXJ4auQO2JQahPD
# DATA bCP3BrQGjKfBinb08iLCXLpbLserFMP1KKRs72vRL/Eo0IoC6MGODBnhaQM6O2irng3QhZer3qXoT2gV2b5217DBc9wlHgN3y1kJ
# DATA 800RVU74VrDEbvuARAIxEbN86c8G6Dh2OItISoY4TEuDlxBqZIeSjtDoqTyOIW+luw531R8QHQFxoCpos0f5A30Zwh02xvEiCVQH
# DATA /IFHu7NtqP+HD1Rmyf+oONfvlFCsrsov/8lyMVJVKmaOd2UlnanrKIimAR9HHmg4JInO7hWr75yCrgmEuT0elG4QmWTpzb1hrwP5
# DATA 1MQE8Zem3nl4MDfTIaEk8l7nIWYKGjYGeac5aj/MG6OejJMCQcApiybVMNTKEemrRlqZIM//ggVi6wBIQvxTsLDizKIiA6z3eBl/
# DATA 8Ts4d+jW8gTn+6kwI+rB6k2DzCo8Dqd3GI+uX6m61W0d7/g/BnZa3GFXTHfnao4poJufjAZNAJIgStAaCSXXGiwZQBGC+be2GUAT
# DATA POxCiC/lUeo0T/PBMIFMrknzYAQ45r0uJpBFP9HrDNZCQeiEtmIaMpaamION5W/6xNTfZafN4448Su0Lek5hIdXC7wrfq9e7IRFb
# DATA ZJ35xOjV/Y1QuMQR39OofpVbc/elWAh7DRSUhbpEXKEptQcegrz6GAqiOuqFbyv+dM2N38Zx2fsobLizVKMnpbXkbGw1IdrmcHdr
# DATA ksnB7QV6p/ozy68LJdsnKNE+x90JUq1xc9c6P5Q2YJv8lB1FvgA1w1Nj5GEDxdMCfkuWNrq+f4Y6N1JbIi9+5igiXE8Yu1gxuyiD
# DATA FumdF9wjWSqLX1HE4UnlJp2cc87Ngc+32BGOnUy+lTCqLeEyMdBQu1tFZ1czvYztpe7zDwlEqddpGdQmJKc5/0yd5oQdvaSAUI9q
# DATA h38EhfLLn+gOVIO7JUXfa3lCt8ou1Hb/8oxiIT15EXFzJzVzDvY0yzl5VNSaUwpkTZANbWOuV4RFHTDyCPpHLC/PPhvOsVM8F1rV
# DATA IHiplom8HtimjRd9IfshyQkeS7HJKgkd5VooadVmiE7UZGzEbfQ3QRgLR8wrVpZOcdQonDLjpayRqM3eclv2B6HLR6UZ+TJ+7dUl
# DATA 8KZCLdEbf77OcwkOBznDzdddS9Nz1G5g/iV1NiCOd17SQRoikLNjsQbYhGTUx3rtQPUP1yFpbTrDE+yAhblK0gAwBa3eGeOkQLEC
# DATA ndRv1Ig/RdMHGY2eaDfVJBSfnobaKJ0Q1CVes7lnuARg1CdZaTW5QAB/4U1A7g77bZR03Ndx4rFlcKb01g67HFWmbNjhi2uw7jAF
# DATA S+pYH/wkJ6BtgtE+OZY6ITmTyFpF11xjvC44jXXO3mP2+QGAw6aauSMlatp6ZCcH7eMm+lAXC1iie1zcuyHqStiSOJl+X2HWAduw
# DATA 2U1OWDmjj1tkuq6XgGboss+Uu8dfbjc+ijYjPZODK46YArJzI5f4H3v3es2RkeO65/siekjsEAMAsIz+d25DpJu27Wst+PrdW6uN
# DATA re2V7VUTD7O2uoU7lpkowgPBCcudseNCJXsRc52yPJS3yU0FnFotccD5tDkU6cGxTxsblW++FHFiHC5z3B4CWLUbFUaqvmHcwMjf
# DATA mwuJxzc4Vgkm0rPHcK80KIyJxpN2kHDqSK0fHXwdZ+BvkoXe1atX7Y3YzLIMEN/MCUWCkYPzh+3eyTBZu7PyzmolORlSYgTwB3yU
# DATA i3TR3RHr/tRm6QMapqiRkO6SH530Rs3kh4ok4GDHhXyEceGDXE3tSY7R521ELYLsXS2+xWJYxknfhptzMCKxgIq389CdcNfdo/p+
# DATA 5paU2kF3MvEmPfsNUB+k+JVaTO5Z0QJhuUpwZzM+tJ1mt0HAkqBXbrA0X6KhVWiWIeZ//6iNaeCFKydjjjBDaNWBpLXigH8IFWWD
# DATA qsQXUq1Atweba0J7UJmQV7UNgQoEq3nUBpw2XNNHzUHL6hPA9lusEia1Ogab8HAmlQsEj39GFwyp8PkTWUcpUuyJNvImKKU9U5fP
# DATA j8kzxtMSoZ+IVY//ssCn0LP48mRrJCwHQi6GFKf4MCV7BiY8/BBgsT68/+0INJz0nnecS0i1CP16/uIPZMUGJZSSqNGQ9HFkKvjC
# DATA AhdvjCCJDe0hBSZjvnezVPywcPT83h1/zEv9Yumt2v2M/iyfLVYo2I++nmXQ2v2TnJF+jOaL+FDJzBSOT9NWww7UJbdgrMEX7G/o
# DATA HhHhpPjfveLs+NWUZzUokplHzpTr9BuRvhm7BJ3WyIDPHjOJ4rlK2i2BR4O6x/dLCArmuKVn6kiCOKidhd3kQnKpvFO75IlpUHEw
# DATA K7An6M3E8f2WvSLgmv0ESZiXm+ONzMhAb/QZaZN44OD7MckCeZ309sApfm84hiKpn9JmcryQP2PF/nMKSCeNr6YsiwU9dLePfMOF
# DATA 1RHY8D5wyTDyjc6y4xfl5yvyi0rQgrUm+XQqCgmfFcw9IHvInMypk7GJ1DvXtbN76rfCzpITdoANCnZt7gC/Z/0hjKum0w2vfTT8
# DATA qalxCpmbq/+pv3H9mbOTco5Byr4GS+FX5aNj0oKKxZi9Lf7WuB3BNOhnZgZEoXBIwg85oNJYS+fwS3G8GyhW+59Qh/hjis30+FNg
# DATA wHlm4gl9zkW5FaC/mKDD2X7wZIvEK4AqdjeP85Js3yyJkdOakomooBHQ0LvbalLbXT1b/m6R70yl6rnpZcEsB/P5b2p+aAqM9+uf
# DATA MLDw0yCS4ytkSR/jf3/y4inLOOedy34fvSp2KNkJ+6bX67bn6LgX2LyZIpxIdqA/qtCSH/82hC0orpDa+Jtgbv6HGtKnGFz55OUv
# DATA X/53Zt56fnRIQ1Tr9meKa1EVsNQArtM/QYr9WNX0LBSjPjcxLwzwUi+IGmMX+40NDhgU4LIsKCwvaf0zVYVq50sLb1zRs7J/RHSD
# DATA 7ZB/Hdnd7iOy2n30WkE41d1wVv7ZGXEBUUS12c/x5ENnRHwgxlCkt2cXiwnKeaP7LrxEsXekE1cXdd3YjcISkDISNfdLkvOxS9oU
# DATA neW/iihdX8TW8/Il09lHgR4zYF1alWl0WzozAI+dnjvDx45VgtvRMF8FJ98NRJMsl431H+UzEMXAaToD0KMH+emwtHOB6+EmduUn
# DATA Wf54BKrg2ezL2pdPqt8964W5SEPttcDdbGbj+gwHR6g6jgfamZ5qvfcZmUbQDZWsf+ARRsr8WsTXLei88VDWLB9SveNEOPbnNFN8
# DATA ILVzo1M1UdiNf8kGCqW/yrGzxbgauf61dl9QafpUo5QSBrU7q9pfmeR0LE5Kywke+DRi63Y/E/jzeSw/uKAGbLfQxotYLdFFnuAC
# DATA YzqLqyStvtLBxXrG0GCdlbTaHOmpFad8d/dRo+VvdifYHaBkKAhqsT7gRfPleJx9U/tC8Q92xQTsuayV5334gxVVwlPQClRwsqcV
# DATA zeU5Why0w6/Vg4dFrjgF/gG/0k7yX6JZDQ53RKZIIFZKzdnvwBkHw0VtiPjLj/XRLjEShDAYcYKJS21689f1rOzYDb6LY7egFfGt
# DATA xcWDoBg3AEWKKl8Ys0TRae+I20W0kh8c5KggVJ0vac3hNHY1y4hMxZPGVKzvgR9/1ONBOc/4sBauvr1bPCkaLoJWw9qa7tEA6bkT
# DATA Zx2GIFGhIAbJqRfGWopE77sMnYt7iADOdFIR6l27Z602Ga8FGDVzCqVNJQFXIRVhGg82rdfxilLIvM9x7UAVyRcUkQLEZqOdOFKN
# DATA Q25ioB4CRjjcd5phufQV9aUa5Ir+2yCAAvF6K8rZM3REKS/Gd3ExdhZ2s4FBK8In1UWDX1TTZeRyiLYQDUn9Gh0OCEhc//0jhkNv
# DATA tfGxWlNIBgCY4EpGeYyOcs1WC58ogSw/aD9Io9bJF/9euHNhs/9cUT8Ipj/DWC21Pp9TFKjWUCW0g57DRsEtggFoUA7BtD5CD8pf
# DATA yjvTx2JheB12eAIhkgv/8gtk/V6/lO6dtDuQSAONCMLms33UHjILAZwQMCH0EK4OXJwwOYBx8YDXg36vQyZuODG1rCDqG0A+1LwL
# DATA 9EHAxGyDgrwCXdUjgODsQPCOqrCLiQ9M/BjAFasDMQtHKCH+YZxnFy7EAh596csmoIAzVFyXanx5M6CEKej3029/W8cmGxKVp0yM
# DATA 68rzw2g7oFPCLCW7GFaMN/ndWJ85FYgqSzBXsh52MqXP3LhZVIzTSSHU4SQW6N7FvptzA+qFnBx2OgyV15yr8OiNMobiiZqwluEZ
# DATA 4RT+X+yEMGtXOOfG5DhA7qhLrq1vba+s31xtbH9/YxWWFbiZ2iHIyAint0dg+/tHeeukkw/Ssa81pP+V9nq9zhTSYy5MkrAzn5o/
# DATA 1+tJURWGB5ULOiBmXs0H60ahJfVLbELahdSWJvyyc9jyPIEe4Ws8do2QY2Nrn5AB7w+IU/dMiaXPOTzY8Z6afPgSrC1ui4tJej20
# DATA jYRaVyd4lMxkxpn2abEZ1fivG2uw66IV8oOayHyDMmWEu3g03DFHtkPEVn8m5Ev4wtGWwYOZVWXTBc+vYoLnszgmDZqZP+cY/SnC
# DATA 9QTWPY39T2HkdBXb7zTpLua0OJE1qBk130mGjnli+UVsD72GQDhxsWXyHD11biwazFBEUYS2eWva/R2sTQS44rom8C/4VozGwS+1
# DATA 1AOWPwLmOyfFe1R/5k5jLUF+Ezv8x24ghXs5xluuxDI18VPA6OragSM079VJG15JpG60voOXeVL9lXfNS6tCrMsCIvNURO4WPsgI
# DATA bwfo6oHhUX65DcXuqVIsGxQW3CBGT0gnVt9ZUJe/5Qu+2DDSvXfvtL2fan7HqN9r46r5+9K4esn8WFYvrr3R3Nt1nui/F8lPzjQW
# DATA ZzOE6jER5jMMjHiSnO98eIbs/wk5RvwM8FC0K4DFU/8kiJDYKVgAEITtsGToxJnxlKglixC9Y9T/Nd9vFGUJ8txkjRPToJvpxQR0
# DATA ghOU+Vt9TJo1VExZVRZliAIHr5rWs+hoX/WERgXd4l0LpfjPintWb1nPq+hWGGtfrKlafNSEayhdA4mCP4OgjkJLiADixYtmzBdf
# DATA um0S+uO18Tb9cWX8d+ygf1/HNmO34JLrAYCbZDyhPjsSzqrDsvyAaT/qKx7sVfAUvqX416B5G9MawCrbjnuQSO6R7oAdfQUnitFn
# DATA oCNYzJBTU+eBujt/iseDPj5wX7H+1WJSV6sywCeEEipcYdt98JWRuZWGEYW0O/FBAOHQ4nw85DQjMYdBcCS0JAm/PG8nBCbBCE7z
# DATA buhDrs3oiVcYKfNncN4BK1vhkRvXYocmR+jktHCgkihJQ9kt+iTwlXaNDWZG9gOASlZie624yuzClxEA1lkm6CsKoEGnLhaWPpea
# DATA 7Qlma+mkvnOBOma5rpIZLtjBMtdFu1IYfin81oPoI5N9tdiQYOMnQgwg2BFcxZQAHBcbSPszeJYR8nRgF0k285PtHyZVn8G/47wB
# DATA T+kcnrAA7C/2FIpbJuEEISJEvQnoPm6PirYkmz8aLsjQ5F38qltillgLrMOLstAG50jgWkBAtZnjZuOkQ5bqIFozDPKgTglLPz6w
# DATA ln76OTtrmmbef2q4F0HNFVKHg6pj3dJxolyH9Ok29EL/cZmBJ3QdtyUscXksykSb65hXIjZH/kGxj6lUYnqjWzhFnva07vW42VUS
# DATA eCsBtYfIG8dO+9QIuC5CMnP4V7uRS9fwmOQ+o8fguZDJNdXwLyVAQPL28zixCUGbHp0Hw/yvuHNZ464By1jodm2x9oDS1FlgaxVM
# DATA lFzPn6KXLWGokafxBJY5edZoV5n7CVQQOuMJwSQmvQc5uKXLne9m5h3JjrPtriP46lrO4Z0OQMnoYM+4EHCJ8zV40+kk1omYjZmW
# DATA zdERwWe735CBIwKYr/gO7qVxjPNpBwCNCZ9D9XkDArkaxJ50IFeJg12AWZ0r9N5FGqN/HJixroUPhzbMhtDtufgpvBn8qD2Suak3
# DATA FIDP1dgY0yKIpHDLU5lpEqwuZeXuXQuepGX12YM2g2g6E0KHsxKJ2fQBqHyEIDv0aShBAnTgm+xwEGQ6A+sMEInUjcqVTFw+Ggw6
# DATA MtyJ21Mvq3Q93i0SrkJCnC109D9r2GgxzVDYKCu3m0gPnRwsxb1HXUjZ2G32h0e9UWj8lpjP6cNe5+RYHzfWnWp02gcVU7rX7rbQ
# DATA XEadrsl8g2Dop3WqJe7QWGh7pdB14rf2U5AIX0kXl7ietjWX/RgHXCyHNFnzSFRq5OiPscs2omHw3jXRD1Kn4c3CaOxOLgsubdBE
# DATA /1JNud+RGK4g/SqLI0tjktIvfQw2TigLqA6C0r6Ug7yTN4c556yuzU11vPTAZd9MLi0EmkZzt+4qwh20941DqNrDvYc55ZFUhE2K
# DATA e+6C7wY6OfPMG2MbuYY/TfQat1ku7pWON6MIMxNbxh860WWu7gs+u5iUFirl5EJSupRU+eKnnpeDiUZbSkkGV06N4fTDNoMhpOzp
# DATA UrGDMY4p2k8m8DSac12VHGznUfMQEUm5jmwgwJ1rqSfcagxl8GiiZFbq81oIpMyVBV211DB9HecKEVPTElqfua6Lqq6yqqJaehg8
# DATA Lr+FL96qNY9bVy592BwcX7mkHuI5ceiBMtnZ0cijBiTf6osqAms1eOmv/0mfgIhLtnI3G659LlP/ldLDo/1B1u7ZPFLz5NVlfoW0
# DATA xsdGgwHUrTenEadM03agiFJR9wk25iNhIXFxMUy3Qxe2Oc9n5sx6nBkfNPyj2h/0Hp96P6t0qR9IBzXh3ha6ulkPN3J6GwfUaNHE
# DATA ZvaqAQcLjEadzREj7oAjPNsdTBmsO+q6gYZvF7F1kn9HMD6CCgFLsZWUWF2u9eaajIwUBa/wX9csJotF+hDrWCXa22hJryk4p5RE
# DATA 4/TS6dtYbhp5paYRQ4YO+IPuoJTZhSeRt0lzCA56/gk49CENSFKysdP8m48nAXQwrJfKTtLphoCjDU9at16ZqaNh83kXf2fa10e1
# DATA Rf8wErfoACOJWLFXNBKgjJwnlHuyA7xRIpiemHm2ilzTk8g7OYVxyAY+EgYPGBzD+vU/rlp65VnyM1aJLUpVBF7hDqow7EUqF9qh
# DATA JIX5foD+2LW4LusyBjBxdQomJvahKZUawcRy83672wV7dJSkmLXbaXUYOx/wM5xcBYPkOK+dGH6D7tnuLKM1b2aLi5Vr7MfCq4KF
# DATA 8fDwmQY7lm8KoZVLxbG90j1EPy3rI5CHoa4rhBkeVOz0uj39RB/a0Acauzzix6EWD1uuRRzWZyKYwlbLESo6PyVN3jLUPz/KakbK
# DATA OSBfNuLXTsZEodFsgSd4J5IRj7MC+q621oOWPqTCt+N+uSwtSSlCjTUjd4RM63GGThx43OtIW2/LvntopD5bNhLSlGjK0BHiHnXE
# DATA E5h5S+oT5hlTQc2dlTUiDXWWs4RV466PQ6F0hviKmcg11gFnYs9Fl15fsPcd3MZyDXqDQ0xUYukro1uYC+oymdRN3e3IRV2/LIdu
# DATA 7/4WOdf2oJDPikUrO1IE1K2wm7y+lAPzcyamFA6jEkghoTCVOugolBGHQVCeoUvlEyX3kRLCFRBL4aAqgWQTCmtue653Asbsf44t
# DATA oixVFPVKM+TRhfE0mKZR4X8DnC5dg+/zqp+/yWMJg6QGzbZakXvU7PvUKmIps+uriycjfbR1NnvI2vbfydG4Fnd1fYLf0RSoDyvs
# DATA nITGJf2WKMVzN9AQxtIAbLyMfBuLQWAy01WxhpqYSmqiNSZmHJn/2k0jsFj2W6MLBqYqq9RdtCWV0Hnk4F2fD963EFO+qcMm41rT
# DATA KGoBe8ATbME3gEqQeg4c50JfoM4FWB5RPwuDF9TplDz3nsDLYSqsPrjnBDGsL38JkWw6mbzFmKU3AoXJGnyY2IrQFDzHktq5MEml
# DATA KR2Tu3yTfpqIwggwDQTqrSPlKKkdmQtOhuq82jtN8uag00YZi3nxkM7ovNkS1fUQ7bGv7vDNESM4tlXl7eNcfXUM0vHwqNnqPXLx
# DATA ZrMQZsH1G53/j/QanZ/iM2r6/L+ky+gMNGcGwE6jdhE8n9H5mMeoC0sqoUnYhdTdDZkOEHbrqkVgd114g5ibVi2AbrDXCrmR2Ce5
# DATA 11V3sI6f4SFGGo62QH/o9sfWV9wjWv6w/oQYMKJ4w0HtQSqR04rIdaDjUgxThngUDsj9vfETFEHVXzm52n5Fz85HFWZ8r4z0wgw9
# DATA Yuh2BYZIYijhuzgB4EEfiK5TbPAUzpAQSUgWlY9tYVtBrNa/JnAEH+9wCGoGWAwg5moGaCiuG1IU1YlI5yuBiVMMnzIBCMKNAHzm
# DATA DsCX/WpReAhHvIt6QiCHnljCwxMRF3Z7gwubiiV68xuLlvGaK9mdVqSUFrAVVFNMVrZ99RM/xzCajGfUBdx5GqPplfKHTMgd4nmU
# DATA aye+CSztOoJ/Ud44df79QT39o46f+4pkMA9IEx9ZpFwn6YfvMdxt5Y8rRhLM0TTYNAjVU2FzYtlw3kyuXYAcOPifCY7hFjYKXb6f
# DATA v/y5zgH7KY1VPXDT16ILDhhvIig5OndGze1lJdHpKGpJmDKDM9TBJEDJY7KoLPSuLCyMCwfuoXaoPmmVKKJ4e1MiQb0rCXlT1AMH
# DATA /HLEjziaU6Oi01MVp5qQES+45Ea/oWqSThOaTKe7phyw6wlXOJ7kSiEl0YY+lywgHZ1LIhMo4qcrcbfupMqYyvO0A1fMrIFelMIS
# DATA ULNMQRgpajFHPrCXmvg5/otIwYkWK/CmtLL8qmHJ6nYG0vwwAV6TQHqvU30rJTTy5gCUjZgzldDcsVJRF8x+lqxiAjEQFtRnQwR9
# DATA R0+wToshrfsA2IGNsESBHt2jLA6zHspb07zb5V6Iy6GMoP213Lj825Yvq2rE/3JQIoT6n90/38hSX5t/UtzrX4QYc/qvVfxHUZuT
# DATA Nt1JfCV3WLxad98JRgBKMX0P7448ECEhtkiYAtRoEIyBOyxSabXaQ7z9lgS2vdBtGobCmPZa2gVilmj2xl4QNy+ImK6IDYHlyekm
# DATA BKPy99xAz2V5MDyJGmXlCpcJjvh/CTOEI8Sp54XOoWI8/+iR70Bqe2FQ6lT8iU1sXyQv/9JoXbCrDdhLJf7BJ0Bv8IBAq11l4ezm
# DATA k4yrAA2fRXCKagS5pKMONB3gHqTzaYEvv8h6n+DMEazS88IkX4USU7Vqj7kCBFR4sGvM3PyA5dIZ54UOgwadmT60VcVvGLZWSU/G
# DATA fNIXU+hnGkfu66gs6bEAoqbAlbKv6JucrNyZYoTmdcBmnyVCBTh9iiOqFMLViEPyzpbLmcdbAJeht6J5LdFx4zolrQgKByurhpQT
# DATA tq7rgXwuoY3h0vkR7udfiMAZTgDhaUNRN+n0mFpovLf6/cg2+J/xhp+Rqhly21KT6hop63E0A2cIFXTcZFgAKQYJrh3IgUyZ5J9M
# DATA PLSm2YoHE+C5KTPmreMKUEuM0529DJJbMv29k661lBDmVuzcv2tqy1Aduyj1jwZNgRSwszuekP265p7xcLNvb/QGFHbTV39YACZ0
# DATA f9+4u4kQ0Uvqf6nr54oV8EmoutAdqn12bJyl4kciO7I6LlIVF9yAEEbS1HgiRgFKpLj5F52fDMp+rlNQ+JswOkqxv4mHxB7GS80E
# DATA aVgIns7MKPUuHSQOGx/GGNRVzBuGr8XgfQg/z0r7s81kefrE1VzmV46DfKE/huuHMS4GZpsIx1aKsVOC9wrIDR4H4nJpggNo+VWB
# DATA tzxeHAExDHsX+2ISqmHgrvSqSJVRHLRvCKfyP8r/91VhR02mFlfADXNukz72c/AwMGbCX7/4TSVhjLWo2tOBd/oGoAPZdxk3uuu0
# DATA VYS/Z69cPeNZWbC/Slj7jHh9wgXcuK5XnfL2sfhS3FXV94bfFfYJIQBd9jgZ688tO1dAKlqMJ0w+25XaK2zGqYCm59j+8cOfYL4n
# DATA Urr1W5kgqzqKiEFvpAQh8ltUm6ymq9hRPyhgWf1BJlchmeEFg1/wB+PiuneEMII8Ei7jIKzwp8UCSzmmvwnxrCObJQqOOTVyeQdt
# DATA 35kIj6mnwPrASaYOegQ7poKSu9EGJWJTpHZQZ5mFwKsa2eAPcEePiMnGO717jgFq+x0snB4QuWXwOlesl4bpjz6d9YqzJKQqjimu
# DATA 0HzLX55z7s8uXFCPKsmFC6aGcZhSveJsRwdBS31dUn3td9DP/0gdISRywF8NoDdXVB1aKVWXBdtwD3ZWST/R1s/h8BElHCf0vWFG
# DATA 2GVH+ePS8lJ5ziRFQLkrhtfnfaFIfOPu1vY7m6tbjY2Vra0P7m7eQs0/NeRFT4jC97ZWNzGIQpyW5uWtG+4rvxYPXPBAnLO1+Xn9
# DATA o3amuzH+ruXerb3a5UvLS/PFtb+9eXd9u7G6fqtx6+6dlTUI30+PRqP+UNUNpGZXJN1YWV+9bYuZN36VW/duNDbu3bi9dtMWdiSs
# DATA k0FnWHJW1a48bK2dazW4Zb37wdot1bOVG7dXVe9W3165dxuWRokfJ3k4kDur25trN+1cN1vHbXQy0S9gxaIru3SpHNT2weqNd+/e
# DATA fY8JovHu6sotrDZKF6ypVxsVIheZmI0I7W5RIrhQeu43R6N80MUAvB/AxA/yDOGpc9j5ZYyaq2cXvp26Ap3OG8mfV7AXYI3M7nhs
# DATA lLsHn5zs2fKc2K9RSwIGoys76DQPh3WsckJiW6z/Yh0BVlUNIbu6iK8kc4BPmBkgAgTwAppgjPjcy7VnHv3Qt2V+5QZAYmIkDf/q
# DATA 50qC36+n9wf3u4D7+vq5/P0QsNQoPK6Dew+niWKlqD1hObuUhGQHoHb4g2yMLNI5Np1+8xQs2mpwYIbI4G+wag3zK5eyvSuX2Mqm
# DATA p0XjQVGkkeNBHckKx3XjSfug7MLn8LudBywwsIdW82Y+GG3kx7BzfvhotHGyp/j2ewxVr3oiXsNP9QZ++Ui65A77Pqw7ecE6RoeS
# DATA fVFJtk/79GewKnJiPwOVHztAInixzr34BDMLkErQIss9ASgZgIz9MXoa/+TFc1RWk94WIZyexxOeMmUevG4Em/oZ0dv4ftd2qJ6e
# DATA MaKrounXFQ1vrd5+e2t7deV2493t7Y0t/FIt6RuXLi0zhT9qtkcEdILstaQj29rHee9kVF9asJHIIsAAQ+QVs7iDoCV0wVVr22p2
# DATA lJwpNEvuDmE9k/6YlE1CBzilgbxzAE6C+uruFdZvsVb8Ijb4SNdixSLuaAJaJTzixchu4RODyqHosn0AIkY+IRMZYgaoksN5sBbu
# DATA H6kKsr6iX6O9s7UESBmwaRaS7zhlPB+E79STxeXFhatLUQbzKXpLgHvEE7jUuhl8opT6JMGZqlp8IBPJR7nJ605vrHWblXR584BZ
# DATA vs4uXIX/3Vh9Z209ubm6ub329trNle1VfJpdeAv/VbJA8C4VScNVdVsO84VmggH/NhxOMBi+iwszgFZUP+7r+42X/nw47GQbq3ca
# DATA MOzGqKfEgk38uwSdUKJDuZzpLOh2ovDggy8pe3mD4Tsa/LK030TzINxwxHSWnRoyxhXCwzD5kOp7f3Vz7e3vN753eeENJV6oKVO0
# DATA ffNdJfE4Xyo5pH18cixyDMO327e3OE4A/ny42FhiF/hmS9EcEDGwhuy4p6YYnPpKIAMwtyBb2hHYiIJC3zFVCJCYADKuPTpKhqA2
# DATA HOlJUb3tgu+AuuGU0sWlq9mC+n+LqTmJLatS4yktQbz941K2WDHNVf2uQAbg5lCdBY8i+c6hA3qCHg2a/Qb1pqRKk74xHzT09q8b
# DATA 4RDqU4z3ZFB0UVEk6VMMFQcG1s/zARLLXrvbHKi17A2O+SA1VAN+CJr8aoXXQoveT+CRH4HjnwPjBYZTCHP5mc67IhE51YJXacMj
# DATA Lv+P03LBrYu6PsyB4XdKB+k7q9uKhcE+ml/MFkGgeVdNTS050zM0hmc3zVLWkv0O+EGA5KP+DxLToThRLhfN3tLCArCxNiq1qHnF
# DATA Ph+WLi8uaQVkeWdxF+js0sJC8QwJLi5P/rtbfOxLEWANPKF8GUBf4SwRA3kNO3neL2V8e6NlcNmKzNDMa/ARgmf/KRGwnl9Sts+X
# DATA n1zX2kKKSfpEJ5DGNa1E2TJmhP89ZcsBIzAKr1XSoWo3BfzFCf5K9g41bIPThDo42T3hAtA6n6eN0X6fqHG2+y2c47q6eJoFVSHg
# DATA 6aSUcgEAkJIF3NYL6raIcoL+vjwGnnT9flcU3anVdgvLpZGDO9Kc4SO1s9jpb2rDwciJIIVK6lwXDtI0Jc6QnJ3NiVZOuu3HtfmH
# DATA zcG82vfzxjowPzjpzuNCZMBcoK0EddkN0FX09nud63Nnqq2x1nAoloMTbnfTdbI9DTsNKV9Emhp1PJEi+mUDbkUFX/cH7Yfqtfut
# DATA 7ugwwTMiW+J/l6kISJJLSa97fU4MAa+mw6R3cHCdLUuKMOZPhoN5xREHOc3I/NHouEPvmyejHvoi2k9y2IsNhO+8tHApmVf/ycQH
# DATA rZa6+TZbah2+V71JYkEVxPjqXbrNK1IcdtsH6krSedQ8HQZfbQIMzSAfVDd66nJxCteS9v6I/SOrj47ybnV/0BsO+YlTTadHWqTk
# DATA B/+QzD+GCQAfpHlNEXjudtoQAqnOp8Zer3VKotnCdfP+cNDfb5CsRCdasrywMPTeA8+d9B5YE/5Vm5+fRH/YRaQ/qmA8doehRnH/
# DATA flZ667VHeadTRbSM+bIajTpWu6fgPX49+AQGC0c6+Xok3z4ZtPE/80ldLRSWV/9fbRbFi0hns7bx/pXG+ur2B3c331Nb1EKINNr9
# DATA h1caOaiGhqksfPPu+ttr74BeDNtOW4o60Wae7g3aLQIVybvNvU4OVVxSLzAk0HkKySOBn1VkFY1eH8H7z6TlspuPQKOfUd3Zodoq
# DATA asXRiVVXlHabo3TMVZm45TPXHAhlqzwa9ckifOAC9uN4mS1rs7mb3Z3636podwPpNTaDYZyHIuzUEi9Ov3XThvu53LlQAINBx93a
# DATA xsMrNcoNQV5a+ir8nJK8YeY9xqBm+FTjLEJ2M8+CrXoQIROwn3NHhMs/OCOTA5d+uRN+u+vF2/f62titv6frpKSISO6sUqw0EB6T
# DATA IMHO8w+0oznlJXmaAG2LySP/N+HbK/ZboOVI0cegSFOX5XL4DtPX4btYk974plu7JXnT4BfTWMU834GDwNRtVqFtRnXDX39B7WYK
# DATA FSMe/ugkh1AKMh6f6KXDP6Mzo50dMeOfM0saYp8LXEzSBqgYQyIksP3pxaKeWrzHniOWMc14lffPcx01EbiiGfOzFPULAnKemQiD
# DATA 82SQNdlZitB9Ydd8Ey4U04EonFaZFJCyfPcLtKghiy2y+dPkyzoSTHPzDLJR0mUKxHgKf/5E+wUIKR4CsQu85tjN55nOR/rVy59y
# DATA /DxG2E/zAGiORk0wiPtQZYavlwuS/+kPoxZOUSuZcxF4QJhxdQGHPZqvBKyUrUlVNS5uJeUTKaW2xhNy9dqeF6bqnX4ioYtjLE+a
# DATA 9UF2py5KIsPT4f4oxInjx8ERErE8U8lCM7NtABMxYpBNmIdRQ/Jy6cALABTxXjyCoo/7yL7vo5/u/Sy7eD9rtYf2lKkkaOYhhetA
# DATA Q3gCl1xIY5fs0LLE3dGmpfKk7UU7iFeCAdzN6EPnGExz4edNM640OqBZArYHW8n0VwsDgqxDa5iYTdgC4K0dcO647iHYsqEQcjbG
# DATA iGndj6FAbcFl5zcxv4u2upGMwE/LOQT1c7WIC+FX+pgt+vrwUWNyBeGe1OUhnH+EZG8q/06yEEl85vfBfhj0TlUQn9lz7PU/2v4U
# DATA uhDr4zQmG9H07NiJBVcD0DcuVkzNEz6TMyq+9Ica1qAJkvxozDpNIEvLSKNzps8F5xKgP7F3gKD9mEyNEYh6WLVkQclScqDqyXjO
# DATA 8emICPXsB6LbmZYqNzDymh0LvlARYWouQrfxxqIURZIU5KpTZPUEozPRuvcMFXhfEg1R2kedpvoZ2/9ClhXLW23OaZhO3bG5ojMn
# DATA tnrhoCvebTC4RZeF5W3yRYucxWDO1BHiTFf8u1KBEMLSHjJd4bsbio8ZuSM4p4UZ9aQ15rV1Om47oOmMLsY1L7sgOdJ5IpPjLxRe
# DATA 2QGXutM+PBrpq0GFj6sGqLfqHMsDPozz6vm8qnwevpuHHoBfWauZH/cov4MunI/25+nqMk9vOS6cpwI60DsZ9U9Gpebg8AQ8nmQc
# DATA S2BSYf9J8ibmH9ngpGu/BnyGvhpl3qB6UdlLThb6T7awLF4uF2vORfXbVH71cR8SHk6RzeyuAtX3J67ETBsNrkimu2BNcxE+eEy4
# DATA UmBG+Abb07je3OZw1FLjzEBR2C+V58wCEQ2U8J590IQAD5CigrxTglSS+cSUVn+r4r7s60IWTRhjPECA2sKh2YbU/TNjr5hwjCay
# DATA mky37ihZngwHmjrioxYVObxetws8Im12CDeHj51yVKMUkQgxe81PyVDy4tl1PTKS+pz0P/Yq+6g5aJF+iHusW7fv9IZXC4qed8Lt
# DATA hffbTtruwzfVH+J/US+BxdGV+aj3SA5HQyaY+nbwL5wI+gs4H71ElOcT7c3QygHlHjiXeIipG1T1J4CjMmQHB/PLCYOjSgvVc3Ly
# DATA ioiFB0FVCYWA13ERZGGWtk7vdnAYuz4RFyfHymrfrQKc++JlQOQ39b36xe6PCZ7NP0FD2T9ShuzowLSmYEZSLupQAaWGnVDTPqEb
# DATA Ys21lYUy3pfSQVPNzBtEGoKmSeFGV7RwDM194NMN9S0NYCktntHNlSqmgfro5c8RtOwnvoKjm5O2D2+LWchLTGP1JZm9+hYeZ6LP
# DATA s21axAlUw6ok7KqA06C2IR2PqUAngP1YBbt5E+TX9Ows20KrU8a+DOMxgBmUlq5VQEBdKAeelX7Aj2yEIyuC9tSWH4yo3kqyvAwX
# DATA ccnERCoCTe8/ePhW6X7rYvl+Jv9RtTGH4QGH8LhUFwB0uwko8Hl2qIimD9ISmL95ropWuYrp8Eh36C8vr9MqmOLyZOnaRTAp61j4
# DATA pWx5OVu8aJXzQnaJnUv02mWk8hNxtLgZ3knoIY1g/8oIduCQtN2oJS8mX+6++SjYkdeT9ZVtprnfYbrqJ7g5RaJqLZKh0DWBPCOd
# DATA PVDCziN1rFQ1PD3x6O4BDyG+b4uHoz9MuL5A2/gHPQT10Esg/8ygL55r07FdPxooP0FZbb6Fc84clnYDsUwNf3aGkb26DjbtMUBo
# DATA olYLvHaGImaetdDYQNTmEzuqo623u0NwoUkJslYd0TISzcSOupr9ArDmIuMR25pnMBzdIsPRFHPRKt7+gCJci890Y5H50rczhUXX
# DATA JhqEzgMgzT9eoRq9TFhNAY39/9mgNEGSKTQJOCYeuKt8ieiPwKu+4OLP4cQ20YSvgAt3PXGq99IQo8JUo/YSzqbOwwoz6SfEgCmO
# DATA OgzHs3LDNKMhhS/mSiw/GfVg9uiM7R0cpAWGZmSFIPF9gZ4i6gjt6llQX6FnNnLDj0EOAe/sn0jIzM8gMDPmaO1FQcew0dh/10mM
# DATA V0kuTM4dAOmpbe4EHDMcDjDAWnjzms0lgF0bfIjBqDN/RGMR/+4V+kFKgnh1Wk1wU4K0RnztjBrB+N1XkvfyU/K+A/dK9P1xorrt
# DATA JHbTmJt/2GQJTBg5VelaYHJqMfyEUfjs3frnisg+RTODmcnrSTFQY3xHETCVk09ciUNDcsL9RvqYSrzO7qjEzYHQnqyo/VObjOZB
# DATA BmbPLvnyF5napOSjfIrKENXFgIriPinEUg4UezsqxXCSjCndAEUYr9vUOP/W0+WFhQUyuz8+rZvAcQxnIOdELO1H6hXATHiP0R9S
# DATA tbCILeBeUKy/gQFcdd572JJ9SjuB0saCbyJC4InABfmOqr90aVk/bXf3eifdFr+4Bm9kFjhZp+WXsm4ZghGPJQJCfMpLzI7+lo26
# DATA DvAYVpSW56aFELv98gJBjOJYrEjQsd8QL/Zt54BSG/HMt3jjn2FCAM7M/LV013bNxF/uoKNpDHqc4738JY0sZojzDBjl1ASBlC9H
# DATA YXn+nT24f5GsbKxVnPV5DvFehNPzJPneoHlqQ5G+ZGhyNFP8jAKRBNjOtMmhRSqcLDcGR8a9TY+4wWEdmHElBb63fK+xEJ7iemZO
# DATA 7j9hWu4nIbUkJhAoS178sw957bjAsDc1zK4hoUxgrrtbPpJszcdl0gi42Crg3SvZtbFy687auht9N5twYlF0I3KKhSgLEhwEedmL
# DATA UM+Kwxc7vcNDulqdCRdLuGYRkBWIZn2NQHSmRKHHVfBmhULLCxiEB4+wqHp0OWVXUVBv9HTCOUxgCK9Puh0QcoejXr+fY15abh4S
# DATA wNBfQRxsoaelRrlkXJCWBHQaB9WcdNrHbfb77Pa4v2fpsHcAPVtcuHTt8tUrqkNH6gZtH4zH49lwupSYpH02aOh8mNX5SMu7DwkB
# DATA EHHP7JLOJxAR8TAt70bVVLBcw/rOQSrc2DkYsIYHYvwzTgpc32EMlCqFtpCHMPgEW2gUwlYc1ubVKs+rUczzg4KaWzngWAwbvW5d
# DATA Qne09tihtttCiAJM7se5gI7UBh0dnaZjB9WDIFmmfzSOdoNeY25e1Y+RojDAwEpv3rlV3Xp39fZt1OWdDDpJ9WC4hU7qtfl5cF/u
# DATA gGwBU7c4T3Ug8imqNtWcoMvuAuot2BCGRD0kQJLRgLIMX6HzdzBq9PNBu9eivTCU8CQhTwmwQSDSta/etQhBIjUMRKjSW81REwJx
# DATA 46RlwvBri9eyq+krExkZqI+O0U29nl5eXDreo9o00IKa4+2/g2He274J62jpS/fQOp8LDJ4Jzc2ygP3DRnsIusPTpHov+fa3zxw0
# DATA g3FSbTkPb90YB4u5PG0tlxbGUoxVNFkw17RjeOPU3sgWs0vVZqff7ubfpTCv2uUrV5feyK9c22u1movLb+zvtZYPrqg3y9euXFtu
# DATA 7S9fXlpeXrp8sH/56uJi3lxsLl99443laweLe8tXr72xfACi56z7tmhiWaksvkfVOOuw1baDv+gXAdKAhpgCqemp4uXH+bGimWof
# DATA AyPoXa625MjowiHWgPoFv72u8T8YbuAXV7sFD4yrV6/SK+Bu8NdC4YCKycQCPFX3Owg3VB3O0J8+HDZ/GZUIHDjBAlUpNaUOi0Om
# DATA qDdIlPnhv47iMLyteA6I8j0JcMVAFsVfYsSWDtX2XwQ+NJFP61qkAP+O4DUAO11bqCTqYjMuxNXSsqEUdsnGRz58n7P4ZKLuY6Iu
# DATA PjTyHQXWO/LXc5IV0yjq0nBH4kwFPse7cV4QrlFIvSS11M8uXKBvd7Qcg7RX6P0czYkbOQIncHr5veb6IBkeEJKz8z6272IiR7DC
# DATA IH0sRrdtXEB4tYN+8u6n1MRq34dQLCzzHeRgi3udj387Huj7vI6MYDng9XI2OlL3tUH9Te3ykT9uj0qDrPfgrYXaYrmc7aNpr1T2
# DATA SqhXRfzL4TKXp3GZxaWIYLHkChZ8Quh0oYDg7WU40gxHMEjLrY1wN/b8ah6TLyGpVWoFe4XeFuwKeltbyhYXszf4aAykiHfu3lq9
# DATA ce8dGNjxSWfUBvMgBJ0ugFTBlJdeW6hdg9MQNCY10proP+dPWv1JYkVcCg72yE3oKuH0gl6shp5Y2P9586o2wDMRn1ZhUmvz8F/7
# DATA jF3L5ulfqVQVjWs49TNREeKue9X4WOwmzuuM4k0s9mwi8dv1n7DW1CCg99NfwhcTwGJRxWGWMLLqpFrc2RVWbQRJFbs4EnLrFMIt
# DATA OfOdSMZX1FM4tV5dhmVZuu7I0UabZm/2PMbKBOJQwoMmi2hAZVpJgm/U5XXofNQ7nB+e9GF1EM8w1uWQc4NafR7mQUtfsW4w2yv4
# DATA er83yA1QZuxzWEe31G5ctEEFHqxhjI48b5+Ixg/PAgoaF+/L4S1I0+2uxkgMRoZwKcVLMuoMYa8WHfAiNL6Ic+Hb2mK2dM3yrRhx
# DATA zp2Py1DgN/l/WjZDwc/oVdOaZ+8gLIQMZzJne8WpOW+t03fAOSt89OiRrjAWBQ599NinYFlyAV+VP46/Dkhwq3ebDgoeoIKH5BFJ
# DATA IAeimocbDr/8qn1ccIR5joCC0ySyqMRgRTW5Xf2KUWdhChr4hwLtl0ZIoNl4fEpz8fg07C6BjdcSrUdPe4+6eUv0FI2verHKM+rc
# DATA 2AwphdN7g84wxFOeiPZ3rtuXzJBy5rS8QWmuySzkvqGxBzL0pE3kVLANcAr3TtotpsMT9WcG/7lUKpe9+I1o5jbNWSdedmJ5GZ3x
# DATA SpyuumswIEuIBvqqk5LZsZWUqcga2Uq8Uo4FpVxwtEy3U9RiMxEChu1OAgLzQEMl2r2BF5W4y4CnUbIe3/w5ahxAkB8CylCJ8jLA
# DATA PvnbD7YbDvQm/NhcvbVGfyHepESMhL81EGRaRvcCDsg8c1E5Vblba5urN7f1rwBVsxKDxYSHFp5X/XLQdF0waA1jgPexhjoG4CrT
# DATA 8ACD3SwAQ53wpxbzuADTWDzToHAL5ZpcdPha6Mn1KlkAhB/cuTIBaPPeOZylguSQ+s6m46GicdfRmCiTBrMACVwnCPNDtCdCg8+M
# DATA AD3If3QCoR4+YG3Fg4kdG68gJ81YcHycSQIczxUHl2rQ52ikZnva9iSIcg09bWbQ7ic9LipJrap1M0UJwdIJ7Ygm95Pelr/iBJfs
# DATA vPkF+l59FA0VcxKyU+4pjNQwWdT7SmRyllnnf2wejOBIbXY6vUe+1wJ3ttdpgUD7yFtdqqHs3NFLWF1ZQsfC7KgavFy703mhKK4+
# DATA p4DG1wC149HUuXzxfxs3GjVPjKg/wyyKicO7qTpVKO8lQczuq/NTnQB5q7RTOqbtAD5IEJ3FP7d6J4N9+eBWDr6TuC/F080PUk5S
# DATA hI7qnC/jDjandgJ6gOmZb1AvcAEapkf0h10C/i1mH/beoAd5h0vpXrvb4jsfWoB7w4znnfuzemd95ea9re3G5t27uBfRnGeEdtVb
# DATA ayrGewNVDkNKUVtus9TpV+x0JjPpYn+YYdmRsbWc3mIooR6njOjTz0Dz2XuYl/gDqv5byV1wVYcsgKOjQZ7bfOHVfqfZ7eaMAapX
# DATA 9Lh5muzlAOiUt7JkFVMLauh+rhBLYrxbc6/dwYBjxvImVF6UJuiOp/Y+6tFBREOsjlGPd1x7qNOM27RhtEZ/aYaUaC4xPdW6McQe
# DATA CTfsxMRJ6Gaphg4rgVK1nfpwX5qSYjV1BQAwj+7KQHv26fKudE2OpBKIRb/rpnaWdjX9oKChxIvt1QYJLnc311a3ZqxviNtU+0NQ
# DATA 1YveDXKQd5qcGpiK2x2Q6XeNUY82lM72JHOQwfnlf9geNmb6Fo82x+nP4GVzr2BtwT9IP0B4/yG61ixRRJgbPyUTSeKNGDdEdadZ
# DATA PcBskstLEEzl1gbxjFyX83gRj+H4CuzohdoN1yLcxfjL0K2gImL0AR+IsXdMRPYJOcagg3NxJLWr6V6n7XuH7QAg3N9QxAo5R+H3
# DATA zWZ/pdXiv24NehjQtzFoP1Q3cnAX2XVONO/8tEkz0PcurMvbTIrPyINGy0215AwxXZv9srpG9fMBEh9MHbhrth+rmlfUzYBTIDUx
# DATA X13JE2UBXzNgNCZzizprXLwRWAToDR043C/4xx42+EscNZE0J3rEzCd1RXVTffKhEt2srnU8OyeQTeBUFrdRPXcbqn5OTD1t7hSF
# DATA Ck5eXDDqrxfKJ7aCmpHlQHyL7zILa1egYauhFg5uWKxsSyNaYEiUILTF0YKhvhfzQYvfAqBOnbUEEI7MJZbVzerAaud0TuPwNvPe
# DATA SYopqvHryZrd/aMINnuYIzMKb+1lynz5MWPnk8sd2phdl1I2aJTOeaEsz55LVWaGoyn2MslhI1PHC+G9Tro4kxGRvAoDbKnn+iHM
# DATA wFfqdiJZq5FMvXFLoZaD3vc7TboARm6aIuOcVuzLT8XNodSyonU5CIzAzE2yBDIJiEMXD4FYKF87xkviX1LvIopmA4pph2yrcMWa
# DATA x3WbzY5IXbdViRa4da7wwPSiWMIRug2+cqui/jHJldQTJ9ORcxcJMAPMvNLH5SlaBC1Xwzn9eFSik9wVH81Ku8EJLFkjFheuCj7g
# DATA 2HVsm8IhuR8uxoyR3Lh9pny+djlXTFkAY+IpyJLIioOg8btaXDYsyb1liVFvVSrn7l6G9uNXnkHCAMK76afoE+eZvkVOSlZSVN9W
# DATA ZCpKsbl4zfuQbrLoj0MzIGDEY6Tu1IkRuuwMRtc+DeHktKHuvRQDFMcsLFSBFASc/JGFvghXMtyMTlOmpbngiqNptFaAehcQq90n
# DATA EbItF8PfCCVZZDdiajUUnHVdu/E9PnHewOnp5Ufq2HqqIdtFjl6EVPUnio4EkwgX8mT/AuaTZGn1fzR9XtfKFpW5nkibVCmN3zKg
# DATA Dml1yI7yx+xyrqgIVYGTstpOMaVBR/g5/FlGk1y/7eS1tay1YsTyOIMNFYSYrZ0u7zsRNjfhwANi0ry4Lvmcu/jRw6egNDhg6hPI
# DATA saLrXk7h24a9MZQMTIYYacGBLMG/nHNZm4bOiK3UEq1r0jyZ1oU5IvgvEQ3VeMSCtQMp7OiV27UVm4r0+tk6RNVjB4QJ6lJCqdrb
# DATA QwDHa+VbQIfbzcFa96AHJxy4iGT8W8AlNdCQlKtraD5qgq9NCcxDlQRyj6j7r0RP6o2aoFxTHWmOVDe4hOpdw2JT61oae6cjnLEF
# DATA WDqoMgNfaRd9lB8mbyaLC0uXLlxYQrrAZtSjK8kF/TzGAmCMrOPiniS6cQyszFtDVI8Nmwd5gqEM4ojgL7LCnkMqD+iIhS0CXHeA
# DATA EH9cOEE4oHA+dUFfYENvF8UZbMWmpNfoYfek0+sefjMN68qLGh/2m4NhXtg2p33CQpxkXp0ulOBL3d9ReYw6Trtcx+3DgZbJ6BqF
# DATA Zvf9kbhJNbgl8G3Jm8cVsxVgdRq4nPUlQyDLFcreyC8WF9T/uI+vv/76DZiYhHDsSffa6R229xWVIbHQ7Td5NGgjYkK7O+oh4WD8
# DATA JUSEPoROq27kmapszpE28eIlj1q9SfaRV9aThTmTOUXvwZ7a5SX4q7f3w7oeHjnNDD5McaRttUfr/ibGSF+eFk99maNjMehg/NfE
# DATA 46AvF+vJopeoY4DXF9IIYhUZ3sFJ5xXmSYVa3pQTDds1/FrdUpt76h57MsrpqppmWYqZLqHaIgPGvS5u1G64qxEPzOTnxG6kUdBC
# DATA 7kV7SJdkLZiYxwTCkpgJU4+YuMsTemWIuBtjOFBP2Buun/JLEbinfPSmoOKkSjRT1APB5gKuZjZSggFmbjecW58+bX/Ya3dhPksX
# DATA SHkam0Z5cfO0t9GL0kSWTOkQFQdQpNaK3sbcKePFi6LKiimchHZ6r2uEeCup6Yx9LifiXkaQPeQkHD+APuEOXehdXViAgGeQUYcc
# DATA 0oxwIY3eA0oEM5tWj/iE2pNiUEXLl1Fzf0k/4Lg9Ohm1OwBg/KBxMmwe5no1swOwH33HodCLyZVLRcevAJtQu+PgoL0PqTsSqBiZ
# DATA rBKzjgnF0tvQku9H75/6VObjAPcr9SocDX3DQMDnIEidhU19eaz2v8W20//7VrL6eL9zMsTCkGYLNlB/kD+EmU5aJ+R1oPf+kNAK
# DATA QBLVBwi5AMVSd0GXK87K4lmQPt5LkbkTPk9tIjHuHykCKOH6iz2Bvj1/kyz0FhcXyZSy0LuyEMElJsMdifZFpGcTlZnS8f2214EU
# DATA PcJa1FR3xDZYaPizSnLl8uXlK8WZq4DfYC3T0nZFVvKRmrHR4KQLq9EqyMZFM5rB0uQlbChezk5LtY5GpoKyXN+Boo+jUuT1MDsY
# DATA nnb3S7qcmsRuT2N4GcwHdYIZN4X+aUzqEfpjTTYO71V/k6unAGLrp0LvjE4RcAnljQLXpwxjP9glNAp9uoH0CJWD6RzgO+vy7drG
# DATA Kj7PBwP/OUs/7WOMmQaTdBPMSoh2OigtQmiTLv6g3emI4pnBQjPITfQcb4Y6CSlAeagixkDoILgEuK4T5EkXnbTi6EkEJssq/gNb
# DATA X1EZkODJwFdHcZf4ZQxXFocqyMRDRsU0b+J1q9087PbUVt8fEs6YLqyaos21eGX52qVyxvll05PRQfUaRABAV4ZKfMzVLdBRhXmV
# DATA +C0an2BdDhKelkR6Uxu0QLwS4hZu9k46JFkdqIsvicrALFDGk2Ow+kbvjZM0AKdRpEKzchs1OSN6TXqz2cVLhzp0Oqe4scTZc904
# DATA O4gtopg6Rnu2NOYM9iW8LRlCB61TJ1fcZoMe8E7Rro/g1ytGybo3aLQjiRWJex90bZI2BFhvvwdUEz/bCihLvgrWkFjNsNvsD496
# DATA clOgllT1/6Rbd/GPCR6bCtULeJSEXxl5qoxoYthvJSsJ4xhosjhuPlD3RTowAUABM+uR6IbpHts5UdGPTpS4pOraz9t9cJ/h+vZ7
# DATA RzkqC/XYsmRTzR2EbCUP8rxPonJk5TvNU/VfxYZ7J4iMTiMh/DtUMAMGtGSuFhtPD1Tr7nZ3K+TfyULYrHDRenPZTjlQfaYzzCwM
# DATA GB/7FQn121qL0eX8niXSHZR15TDV0iS3edLtogwUGM/+3SCUGrBSTMBYqH7+yrETMqaIUMci+jvrXj8uQuqgQcj0v55RlHWwojAq
# DATA Q3eNrRB+BnmA8SGL0dat6zWpy2Xt/as5kUD1nu17epZyaWX15vjJJAV/amcicicwtwDhjCYzoBTtVFfOUFMMH+xoXaSicpxyeuiq
# DATA xV2RfKK3klX8wuSzQrbArYbq2416ExTO6p8RrvmTGabP6nGCSRROvjBNLU4eJ5ims88CGc1VUkMNhQDs32Jg1nRor8zdVl9d0/FG
# DATA BReKk/bwCPlg0twbArfr5IdNzMAInvZuZZac8UAj0WoeYATgMFV/4i2NRZZhlqznkJlz+Ah9eZBbqss+uHj4960Jp76xy+NASdIQ
# DATA RrXY60Iv1n8NIegdo/zz6OIKmw6nhgXYri/RXsboc5hDDxEiP5oCXBvX4OldhMoo8KXS+sgLTEODw05vr5ReSMsexYIuDyQsgPXt
# DATA UO7xwBGbUYKD1OUl/ca4fbiAwuVJEzkR/hvBMf9sUpmDM8TTcF6fxzbNBJWi0WrAoE2GdTFCVsHRDbVIw4jqW2kKEIrewgH/doKZ
# DATA jyji6ctfvPy5NhNG87oDjSFRoLO0y5C9CcABeXfxYLH0LEy8nYNnkfEpiPHYCdwbTbcOm0aD/zR/pnIFJUvhqDwgsbuEf+nQWM6t
# DATA keGJ4tgHdVggyCrRb5w9QzId3KVg4zAYqgAEBeVKu3cyhH6Jx4qTgVrlNNhRlAkc/BVszdIngd7HdcT0bkbXO045zgkp6Bd3WT0i
# DATA w6SrtMOE5F5ZAruJlC6A/deixZVLY7xQQJWTN7p3EiI6ruZ7CA9HQHCUR0+x1y/IaxQs358yY9UwcWr3fAaPwq7KycBoKgxMRYSo
# DATA efVu/vGgieA3kcdVnfdhTHdCvWo0P5RwEAl376Tb6gAu2cyukbJXr00n/XlQidCUFs7oP3vT8kxPylcEI07i7HOdOPIp5U0RpxS4
# DATA cKAvAUyoK+e9eIKIwlDNz/CZXgaBwwfAd1jRU3BKs7lhGcX4qYtj7nQwTmB6hzIpCT6sdg381SAS9cqReDxxqv51powxztz82oCv
# DATA q0EjGjOkZCf+y4eRJEKTUKU3RAGbQKll6i64VqI+TslpKJG0IU+dUEyDq3LS7z2Ce19vOIQAJRCt9psDMkt080eiMrokCKfLZONk
# DATA r6NEMBR5Hh31VAv6uqlNh83uacK6F4g6yIRGh2ppE1ymAHAF0RdwkZFwpWCBUr0VJoJzRbhAyM84Skc0iGl16uxejdFZNdRs4p/s
# DATA Ow+6C8jakMsc9kLrjPGuqOVS04+6QWivAr/uNjZv3V2//f3kQ/qlJXfzYP3u23dv3777gUuSoxjzNWpT26SXiNBXoogvSaclvyR9
# DATA B+p8G+qmr27PJT50GGC3Ftwk/6LwIDaY9zu902OKCMQ6OZRvwl32uDl4gBf/dFNXnPy/H/0GBRGdp9b69MNe0+Ka2mD3uwwuwvAf
# DATA Oj7U3vhEFrFip1mTTcw1KZt8mTJZmW6KHGHc1aD4P7o1ijPSx2mG19q5DCUheOAzLaLW0P+OzmGcXAKdLUR5GmbNFuFi0Aaxm0iY
# DATA pil7pF23eSxkgchLzjsGU4ll8whbjX3J6KGQvwH9qnDxFWW9+Bd0PYPVJuTon5ALWhgKCoX/h6IAwE/9mb7diNNFfyfb95O5IPgA
# DATA JwNhL7qaenRhJ03w64AhyW5ocIbd3Vit6jhws40+h4TmnyOqrA04nNwYsTEzoeVdJ3uTeS7CmXE+L4ItJJGhX3CfQcmd1FFfotqK
# DATA B1w1++jZdQ9bGQ8iWC99S4zni87YiiJahxnAD3EHs18iABSLky1LNKAznpKq1BeYZOojUvhoFLcnYbuA9vZMMfBhUu00AzQRdnX/
# DATA syr4KUgJqnH+BMdSSay/JCKWQ+cQtxyCQxHyjUOIniI5fUmpf3XS3+dZ2GBKtGhxiM03mMKeK6UUM08sRZO/IuwJjatVDsfyfyFK
# DATA /JcIYPwLL/4AvWBVlWGFBCgU1gadfEZk6ccyKOIM6xnkh+q6A/eH+KBpt0IV6Gu734puOvUwIfWxjjhP+hhjhbZG5vWwtU7UilYt
# DATA akd84+9GYrksIlclAmFnkMuq/eZw+Kg3aGWjxwhoJjB2KhoOp0IINhWexQpf5uAPAKJx475c5kY+P+EV0ewO7dbohmoHTBLrEUEP
# DATA JHSxvMFG+7IbUQ0cXTdM19dCRYqXVCkHTVy7e1hnE1rZcUNFxuzrVigzAOoZ1O1AJjWFDf722u3VLZjhQNi1wxWHS8Q6gkZ3NFO7
# DATA QyZjLc+Ge6yYRmGdlDiA3j0lnHT0l72vL+Ltbit/POXMefmLCnCdnybWJd2wLQRNjzHyNN2V+ciYhpE8CbFAgw46FiF1zWhZd1y7
# DATA 4cCd2tYC2Rc8ZQJGg8LX4gqjrYX2hVl8z3KIzeQUh4OKC/rEuzLhVAFDd3pCq2ircMS6IlgatdfVPD9BmM0njuxmiQKFmYJ6y+4i
# DATA F6Zlw+NUn+VYMwljDiK/bUPknNHnOQXg7/py2PTeFctE4YTCdPybS0VwpM08Ewxm56nhDtGz2xucZId3CryOkIMc5tN6/Fs6npHm
# DATA /ykCuFpjQeYwn4kmJtOFQHb1JiZoYFbi8AkkaCJCK9SYJ/HZnc472Iprwdk5H4AlqaM540utTtm7U1teck+WqXs4jMmi9Y9uZ15g
# DATA ooiTrgZIaKXTKhUEEIzjHMs9C73Hl5UoPVbnTFvdjrpwk4shCpDTeZRdpQz3Z9Jg+WfFx5xk4yPUTuHQEvzomU7v8+J5KDPqVr4T
# DATA 1vjmPBm1GNuzemGexWigUwzwcWXLaEqhF88roI0yujv66vmLP5Bmn25Nz6JaubCzIAjxfPx+BnmUcGmZ+vUlfpLgSbkzEdHDTPsT
# DATA agSm8lMu+ScTh+rkuQjF3N+KC8czvsE8VX37DHOewMApbQhfIfAmYmeJL4Tahq/Efq3djGrvlJigwQde/jSzGXaRD4Da0MgpIs0W
# DATA yzCaV8SlFyRMK72QKgcxMXnXosP2AJ1FD/HvbIWTUW/gG6MJUju23mgoGbzRKIsv4Yre0PmrS2mvnw90mNH+UQ/0InUGUAQQZJSF
# DATA QVnYY1D40aDZHUJ+RsTwAxmnyuI2fiP/JoQ/SKMMgQQ6V2pzgGI1uoxUOWC9KiGmCIQYEZTg70OCISbmlmK6jeFRlbYSJ11tH5yK
# DATA Bw7LAhy/4CGDoAfPufPUtZP+oU7WB9if7VFVZHqFBCWgVRePNIhyVWSUBGOV8JrABll16j3WrljSx2LArjymJppuaKjKHZCTVfCa
# DATA Ox9/qcdBb53JGAGEoFlLC4pj110nSyQVo3aGiFJZtarjda8XFdABlYUFtAvSxGbsnVGSsyeLF7dhD6KJrRictuLOHiNAYuF7Wvji
# DATA 90xYlCVnYl8ABH44oaYBOzhBEOTgcFgHpfrEsSlKm9QxCk+1q1FYUuzpqhOtXVDe7hu2ltXTKT1FKlSfVRF/RX3YRKtaPUWiblBi
# DATA zYlNIk5s7y+vA/Alq8eEKmPJrij92q4Yoi0zYyucAcNUgJngrk/8jsEyg08pi9ykZolTuktS2JZfPWYbmswUIqx6xsV3PqXdNlsv
# DATA XYk26PLiwtStj4eaXWWdVzDVWXOd9aW309f2XDMNCV2K3+o05GXpKc9l8R8oLVIow6/MyAEWbpEYfIHTA35ESJ1eLLFB+fCSwYrP
# DATA dGgwW6XwIcAGQqwc5ngteyoh8ZkxYvmgvtjUGnQZ4FrDHMEaKMkPd45lbGU8EmZJFrEl2i3hz1H2Emli1k2dT10KsHR3KaUIKGNS
# DATA kKcCAVMOh1CT0VCuddLPwGdLA/DGF1EIcXYRwTmanJnxTclfzMlV8lFfc+dBGxn9uipJsOYz9FiIGrWQtIIafST6OMiM3zV/vYUp
# DATA CxI2g4oM8BxmQ+JCvC8LOqVYwcrt2y5Cl2NG1Fm88EJK+Bvydd8CjqETvJPQW08cbBeYMuqvzaXJ/Y/m43Bi+p1OGLhnO4ooOD5l
# DATA IGsBBBemIIPRTRplizDUGBdhttkEB4dYZrMZuYG7iM7c8Z48VRSBkRdcinZXt5dOJk5577DTSw8a8DKneIjMIlVMrM+/HJyL2BlE
# DATA owh+i6WzhpI26Ht+UGZm63VxxqkVRbT3J3Rg8jBjFx5xpkSCMs7JNCZencT1m4vJSA5dzB32eRbRvSuK5I5D1diowS8afCQPY4dg
# DATA yDXxB39iT8fpKWxsTXq5DbvgB0TrpfIsg4rdzQWNFkJ6TxyipcPzHTzeFVzuFXjR4BfOiTxhUYvmeHIn/Fu/tOnQdcHpxnn4QOR6
# DATA 7vMY7flRtIElSyCxC9E8uLrZKA+fcHPGo5XREUlrXfGsRZbP2M9szI37KZNimP7MdgRvs+UIA+N7ZyNGQBJQ2mEZgdP6pKFVkmkj
# DATA 8NxwyRW53e2fjBz0GvT7qVmTJ1z+yAW25ngb4su4TElxaZa5TuC+GIkhskkVkdkkNZGT2hpLzURBM23Zic3x7p2NXP0rx7RtWqjU
# DATA CvctdcDJt4FFRTdwMSpiC3K/pljVAUFwykS5GkyxFvi8Qc/PxVKMwrY2iXp0qdI0aUFkuImyUZ1SAIh7ylgDLenkHnLpBpee1NOQ
# DATA h+AP/nJKt6xW25fCKpBnAdGQdJEYaZ53Bjmdmd9nc1zjT31Ya8oPMs1M5A3RW3Lk9n49ngAGLkBq4Nfj7m8g+xsbnmhWIlrvznZZ
# DATA LjwWjW1hIonQzlXFSpN2ppF7KYcR/SBw93BuQRE1hV5CxVXNv2UYi06YVyjepNPF8nk6oO0ZM/ZB54D9ursxda2ctqYumWGeM+gM
# DATA pjaNQj80WezoTFGYJjWJkVdEiqGJfeCEVnYNpgls7WPMfDs8tXgA6u+MfLi6cH8oLYgMDg3kr42G2GMc0VsO6jRJj1xM0HnK0zbB
# DATA wUAE1cwCjQzB0J+jIyWm0Q1j5UxHMnY/wB+lfkVn+nOIzXxmu0qhqS6yz3Xx3oSgXb7ss0NVxvH1wx8N4oulkB242acMK47lj7Kq
# DATA fAvbP4VEyAYani6aLeP70kzHrUlbJ4+SieyNcqyJ8TgFi1hAJGlx5IVsxs1fXyFYVNNotyffRSY3uhDyoZP1y9f//iUnlFvFKgCt
# DATA bUAIMiWGm1LNDKfw9Vc7A7W93BGYg7Q+gfAxs1iilYjG/lXF/ChpoMZ+8VvrM42Okpw9Gxwjn0/OwxCAihv+MO2mktYCrSenDI0x
# DATA j6CszDHqfBBNLqq/AtKqUZZzy/3DUrQFTSbHBnjvluSrckxjW0vafTXDYA3I2n0j1RoND5Bae38kkQuKJgnRUOf84JNAza2r3i0A
# DATA O8YPK5j2Jcz1UhSG4gsXan88JG33Q7hlU2jKJCRrqkGEsBRf5dDr4xw2KC/foraF1TyFT0omw5rgoeNwydh2LtF5ohkDudxKIEGL
# DATA SqZLw3Nzqt0GklKjgcNvNIBIGw2eACd2jHyC5gRkUwgKBNhNiOlTmyR06D3+by9/rjbvpxR/UeBgNjUaAZtT/AUTMoM4Q4AHAnIJ
# DATA AYy2Toej/HiVkqHLQZTeB6rA3leS9/JT/gugyvnPu1v8B6LF/O3W3fVbCAeFT8syLnINVTOY+qnd3e+ctDQaH+ZzGtaSLqI/4PiT
# DATA Qf5DAr+heDAMDT3pdBJoIPuGpy9LXvy7jRp9+QlBxzCUhwleqbhoMr+gqFvBlymOxU169vIXgHp2rtX4b//1v/+k/1OMaK8DwoXi
# DATA NFn/9BtpA7Atrly6hP+q//n/LlxZXjZ/4/PFxYXFS/8tWfhrTMAJhMGo5v+Trv/rr78OvEYdIGSA1wG6GBCr8+uRXrIN0J+DvJM3
# DATA hwBWRnHgi9lS9sZSNje3fQSe9rIgpspMRkfqKEVQSA7jQijf9iGkFTnKO32MFjsCDgtwo+pt7+TwaA4LmTtXsn1zo0pYyAd5E7DG
# DATA 0PgNkey2j6BYhqdHzYe56l0O8R9ga25lqm/5AIPkW0rq2ANpA/Dyuj3jQLAvz1EEXn6c758Qfgfg34HQTVikc4CHPe3UDlhsuj1t
# DATA PEfq3JadTv9KTNmJotv/4fA/YP9fvXJ50d//SwvL/7X//xr/S0+GOd9B0utzc2ojDEfJWbIxaA+Pmzc7bdRJ0K9kjGFHuK1L6Xf7
# DATA +HB+H8uk5ev87Q8fjWQxkNge5XtkhSmbFrZu3t3ABGd3MZkm4jH/fV7aoeRkQ9w5NY3q73ttD2sA3ajkdw6d0DnNgsgVfj+ssUd5
# DATA cQG4DalqdqGHByddAtgZ5CdDOB1Lg96jMqdi06m/e4+Sv/kb+CfjTHUOooFsCGNTUlXaqrrgs/xxX03Qygg/7YLY+eGHifPiTczG
# DATA ewtuNeVy8P1wX92bhpniq4cAEaAqoTnVTz780Lm2zPTNxWRRj4qLshA9dOPLapQHx+kU1wTi9WkJv07qb0arwt9lNdPjubkmYGAk
# DATA ZsbVTfphG65rJaKuCiaU0elY9RqAYvO1+R/sLFTfaFYPds+ujavm70vj6iXzY1m9uPZGc2/XeaL/Xlwaf3s+G+XDUQlagfmHrCti
# DATA 4iDbSe9AJ4N9jRSBkH4lhcL0WM/dd5LlpTKgACvKgHVjiNa1Luo29DlFB4z6rqU2TbsJmeGua0xMRTecZ3wiJcny2v8ULp7g5pfQ
# DATA tGXNfnsbdtwwA+S6e932j07U1Th5BOdgTW1vHO84GXPj8/PJZj48UW1jssOkiQd2Fa+tGjmvot1poDmk0VOdbQ3yR8BweoA4Osgf
# DATA 9vb5HD1IBu3Do9EwM8tmOqzI7DWzv/TTsl5hnHx/Ktl1L0FekuwfNbuHeeu6NuiiNGDyNjmwCORRT0OlREEdtZxQe93OoFrQgilE
# DATA RHSYPuBFNdFDok1Ys0qid23Nblr4T9btPSpBbM/iQnIhWb5yWf332pVLeM6BNyxujVqyk2UZbSAOq3PWZhtEqF6nlRwOmmo4dIXd
# DATA 7w3UyPs9yH8CuYgBK/FEiU1qHRAd3GAqZmptQaTQtfUoiXITqKe5b6AVET/aWWSQwdpIpyNaahwji0GxBdV/z8Q8xDzSShTMvtbr
# DATA EO2ewZyPK7gSZzx7YvLGY2eZmVmrIykDibN0xkumzrwBLFsNGS8gE3UgtHBlY01EmbWbajHvgGXmoNPrDZCBEim0VjBlE+B8Y6Ls
# DATA RVxM86HqTgGHfys5A1zKJmj6awDkno8TRVCqYNCS/jhsaFxOxhXhAgtMqKL2dLNz2FMb9uhYjeTdLfA9QRqawGTf7g3WiC1F2W3F
# DATA 5rWXnDd4qDfUfqfZPh5elxDlqlv0FJB+1SqQf4OtwjZ1ZroP24EHsKsGoLbCPsDEqarmLyQrSat9cEAIyGh7QKRbxXIeKIq3bBUS
# DATA Ng0VG4O9qEk4Sy7MJ2PHOsZ9U6RLf6ERns5yoAV4wUcAv0e+WZfngDgBcX99naeSaNTZL5b/T9w5kvVrzg911eRozI6R8+IIPmWT
# DATA bis4nEU95oy2tY3DnTjlfEdqpQ6g+JhRmlXMqtY6UUujmLSG7G4ODh9Sjuo6IPzr+aF5odoBLlHtGyWGnLlEGZnJHkmWgLd/Aiki
# DATA SiTzvpVRVe+TFvmtjMTdt7JhvwP3uiwFlOrkrbcg6deb9eQq7PFAfa6k2P4I8jwDPZaMbIz4Ws1+fx7NEzTE4bwWrPmjav8wLWfU
# DATA m43Dcuks6hOqBtElgMEtJMyamSd1EGa3VrZXbqxsrTbubd6uqBv+41qyVJlSzzaBdt9pd5RsXFOsp7EAUMvtVif3Xi3Tq6C+MXCl
# DATA 4f5RftykkavWS0XdKmfDHNCAN5qDpiIpgjTAb9XSqulNMZZ2H3ia2xJwUEgCpqhdSQMRqBFsWt5nSrzWklQ1j3GB23wJ5BY7JymB
# DATA pw1spv33JOiAiASiCLG3RI4rDTdEucTPJjFiOU/WYWHr3o2tm5trG9trd9cb23ffW11v3Lu3dsstvrKxwU4NlSApwoTqNlfvqS5j
# DATA pVZZnIFEUSKJS+0jL5sD2TXoLYcvi09xSvUGxG2muGuW01QWwR6/+AM8QgxF8DcwOBQ/E8gzaHz8HLM5W2SHAKUirmH/9YvfoP0y
# DATA js/oYwplGHOl5+5xe3QTHQKSRXUsiZEyVh+PlRnxt9HZDrdTiW47tMPhaO9RGrIzSwKVGDVU9D15fH3ur6D/adjd/7WqgifrfxYv
# DATA X7nk63+Xl67+l/7nr6X/3UA5yq699gjGTDCgZlX7Fm8UgfrEuWXlLXUDw3SBbDEDTnnlkv4FiiD9d284h1jt4PfUae9pExt4XOgi
# DATA g1z/BaZS87dJ2aGfjPLjPtzvqMKTgTqS9ijkUdcK7i1wWM+ZqimCgYEWyP0MPX/RO5s0uAetWQBANd6n/b1+4/bdm++VbQZEwPls
# DATA UfrDFkTfc9oryoEobLSEmI6ooICXTu+9ZEoCFRAKZVuNta3N1XdKEnPbAeHWmUYhhU4sp4w1vJbStfX3V26v3eJTBZAqXBQqD4yW
# DATA wMd0QyAWM+j92QJOlTrAc/W0VB5HUcEXrl4tT+uR7UnjDpxWN1YbG5tr769srzrQ9Xg08YTalEGX/ZRBxrlwznF6p5XH/zoZq/AJ
# DATA k0i0sJMKRrhX4Ft068Cl6JgPwoWYsgg65wWRaxa4UnKnNRmTbxKB7Oq7v/EHKuyuLal7TCGFnI+BR6B/wyCWFi5dw7Dd+/cx/ZEs
# DATA CwGUvUGrtF8GfdgyPOKfSkpfXLpKkYPyq/Is00GRvShNYWn2opHJsTC4jzsCNwKMKQ6dSPRkEnqSD+GEN0ofgU1mq+HZLJ1duMCO
# DATA HDriFKM/wqjicbBzbXU6d/r509XEZ0txnpXbeq7WV95fWbu9csPZxjq4mQJmZavr9GYrH4ECZyjbX/ciov3aDJA/sgcJ2Giag6HD
# DATA M2YRpfSoN0SF/N6g3cIw/rQLrpVlB6Uf2yCFqN9b9ZQcdiG9BOxqSJTtz7TuXyzLTbqzUv27ZvXvAXXe/tnIqruKfylCHaek2DvX
# DATA pHPUecHkW/JMUgjErs0jMrvBiDSgnEyi6JCmf0jnPzMZvEAg72/c3UQXZgJgMI6p0gtLtG/+hCwn2A+5jyk4FmPFuY/6FdalzlNV
# DATA hT5VLWvQ21C9yfDmJtdbVYZAPhiabtgMFAVSwDlQz+C31s3p3xrLU//+0UlOmYvgx8GgeYjChymsjlzTKmJYU2v4Eg5/xRsWXoXl
# DATA uAN7ra7HYqKwmdom1f3u9vbGFte8ufq/31vbXL2VOqeO0dkOLFlXdNWK029s3r2xCmxMiVmkt9ApntVlYuVkdNQb8J20lqQ31IVa
# DATA sRkEb/Ovfx+svL/aWNlYo5NGXS/QWTxayswEA4Z+AIChhoJJMcW92Em/V1W3l0fNQStvwV/oEpeq/ZQtqP+3mF6Pl9wY9BS33k3M
# DATA rMJtydNaAqmjgAbt0dibe7iieENfgb9vErhYByLNKyYz45A0qABXQBc0/C7D/0K5a6BVVTdyrRpi1Roq14e50a8d5MA4pswRAzwr
# DATA 9skDBbh58uaupXj1VUQJuuhmp0bdoB+khUPDlm446z3Q9iSmH4qPae5DB0ivAGpXEPLqCwBPctJ9MKzv7MILYMPU7RINB9+iRUZX
# DATA v9drnarJhM8v1vE1m7Kutw9K8PTNSxcwAw38p3zmTNr1SL90xapnY+pL1oeUoTdOQGGbgXxewufqMjw204yud3X0uKO81Fxcvd1X
# DATA cjBVVM5GPdJroTSnhDk7XeQH++GHWlOLv1+r19MeWpbRUkeFMrOkXmnzQnwWnXoxxDmzZ90q1Iuxxu5PzvY7ag9q4kN6hLGP50pI
# DATA 3KVy/U1DzNrYXadlQ84+3+y358kYPm+M4eXrauAl7r9+qt1cYQSsmi5HBmBwYq7rZtkAHrZaZCoX36rqh/WVwaB5mrWH+C+jEQzL
# DATA b2nDOv+b8b/qW9X519yPoJ5yrLuySfUZlNtZ2H2LNOIz93g+vYhhmvm9zbWbOtBCV8badcVwyqWyUVmpdfH1VUKXRP6eAtrFoIk/
# DATA AfBAo52CUl+SWyfBw39GT6OaKTwcKokqg4CEkBGF8jCRLsw2gLjpEqEV0z15ui81Zb7aqr54HbgM+i/hlUEV2MtLHOVh7wF8geFD
# DATA R/EVCsOuaAcrFomKb1DhJYPbkDcMfDTpsNxYeWe1sXYH/hvKU3i11lf/bDuHi31zcHpLh82UCGAE0sPqTIZIETjkKl3BD3odxaCd
# DATA jAY6fItelTksXKvEIOLMdpgFM1KBIuB8GjkP6lJ8Ih1p5PzFUo4aNSayl3glnMRPryK4BwlJ0BYWqbz4LkLXf1/K5j+F6E8FuW6b
# DATA uzOW7AiJy2Yg3UV4rXwfEzhDtF+Vgd/R5bz7sGwocweq3NVQf1Ac/ouikocRE0QlEKxFb4gqBGck6kKjFnZQMgOxt5XybJ1ndPlq
# DATA lYAzq9W+un3gVSdnYE0JgEe9KAb8KJoDfK4WFAkstZPAWy46F9rv3rjVSwd8kRV3y/zpO9oXbVmg+pWbN1e3thpvqx0L4i1lZcR7
# DATA OrEd0BNa1BrMjVLEfLhFxbI26axV3yt+nLdAx/4QbvR6Tkj7eD0ZHjUH5P2RUIIYxYFORdZb4H7CqZ9SZMENYs7mxozDSXHOORc+
# DATA igMHlPAd2/xpTYwsjex7VQAHPJ7TuV6gLtspYDmY52tY0tFl1A2Jnozf8rgJwkpjX0Qr6o2OAA6/oB434xXf5SsJfmST6siJyaAm
# DATA yEagL/mvmTSqeq4cQA7sBYPjEXzJWYpLpSbjbDzWJwgNqOalLd1JJTQNXBjOLlzQrFhjEsi7Mmeq1Kl8zKegabhwgZZvHLksi6mz
# DATA yHayYoLrOEvRYUp1XRN0CmNXv+GfcSUJyKbCNGOPSv/eqJ7JXvP7BqWMm74F1Xmp9RB3ILz53vrWvQ1QD5i7ZqgJgjxJEijMgOBV
# DATA HAQ8jB2MKXsqFohbfyrJIgw+o2RIcDSQ9EwjBa0Oagr19ke4WnuAA6Kro+WBDkk9kzmURIv65Q6ExOmW7WFFz50OvFb3+M+M033z
# DATA 7vrbt9dubkemWc4uRv2dqbNtBIqOjqIVypJNzdf0N2Lem6NRE7gXQFKElIEo56lON+jmJxbzoCvhKXBHpl+G/RxPCuoTHQMH2hLU
# DATA jBc99e2wtHPBtgmTXC4Hu9kMAUPnuLTjMIJwN8Qfdp0sZ8jwS/imon0AOYqyNudyL0OclLCKKVPwFrUWkMAS7VXZ3pVLbDnA73ZS
# DATA inSAVGaeRYHw+8n7EJVm/AHxhN0CWZH6BG1W9Ae4t3eD6jhj6l/N/58jZL/2MKDJ9t+lpUtXL3n236VL/+X//1ez/26ddvfV3bsL
# DATA xkIITiFPG9fzuDdoH7YxmW1TZpUhFzwLfY/yFQp8mMvn8UhYd/kJZyXVxtiD/e6oo38ApKL6Qv80kdNfqw0ZLvyvYi1+b/X7oKDc
# DATA unejsXHvhmL0jVt376ysradzK1tba++s31ld38bIBxREIDXMIP1B6a0auXvsJPdHuxfLbwWf44sL9ezCt1PgY9kdsOjtd5rDYXIL
# DATA tyMdNfbUMUkB1LwQQ+z2BsfgjMQcq9DWx4evvIYTa2QrH32dvJlcXlwiv0p2yoIUvfeH9+//b2996/7jhYXq/ceLB/cfXz3YTZmF
# DATA BVY82fWUBtpg1Tofj54ZgXm0sEfQk9AYIWLIC5XyM9oSGDiFzAVwRakkly4tR80T5x8gfEkjNJVkpIcqpe1Wt5ma86ScdSBVK5um
# DATA ndu5Ax7Af5agOieC2hKHwKIB+giP7Vl7DyoBoAlsC6y+l9Gam2apnjAcn3oE/6qBtSiTGLhEQlZAzIZs/0KDn5cJDFTUnU7JywWt
# DATA dszCY+0Ne/FD+EvtmxRgnwajMl8lBqYHwhEzqB2xSMIWdtjup1riP9Hqd2VxrN+U35qpvVeges7nqW1VO7Xq4q4mY0rupicSLVdI
# DATA /fqdXpeOdlWBZbm0QMuSpfpyBb/pCmjzhDnjn+eBr1T/Tg02a/xDdfeiejTvPytfoGmHFG7nHykLcEglZBQRDjfapaZPQSOO3CZT
# DATA nmLjkptFUpry3dKiswAjgCez9Fndjlbehiv79rtpZPt9HW5AvEcBpGa9N3ob0Gy8rQreNTwTtZgDq3FyMGP5Rv2LSud3MFpYupRc
# DATA oH/E2y7ATcFqLIZJjG2p8/sOLS1FL2azrS9mW2yOmr7PkBjCxWSxLDcbFC+7w3w12uL1hPrUZviuJxHB5uiA/pA8U9ztoH1VMhPw
# DATA DIz1QTrFW+2DTU2UNzdXV7anUWxF3zmK6Kt5sYC+Im5phcRmSOkvW8VAjY2yJMTQ7D/gNiv8DMbWWP2eGq74vX4jUInegG/b3cO1
# DATA u94WLejfvY1bK9urjRv3tr7vaDr1J6ftvNNivserLddWeyUhrAm4JA1LSIwTHZMMaRLujU16hjlwCEyddCUIM28LFeSDK5729bvb
# DATA jTsr6yvvGNWR0RdOSPgt2bVNKR/wbPvKYdy2BadMHL7uPBQD8hfmC49BX9JqIIaWKOPCi81J9igVTFAx4ylpqWMx+U4dWQe+LMOv
# DATA xStF4olXFwvocHhHBBc6oNFRabGyuHTNOCq5nlfYbKxB0RiPt6jr/Bo7f+0V6UUnaT+zy6pz/dVIEAhfCLEAof/GcxY8D+sa22zv
# DATA 2EXKyoidleIvsk1ZPZXxDwEjjkxgLAadX2xUPBQCk4q0pNzrtmMgRZPn8ObdOxt3tzy1bYSzhLe7aL77clTdd87mrTgEy7kDkwX6
# DATA OjzG3CmyL+n3nG9KMMQZzVYRtbzgiJDEfZslnjhULmZQ9FJcOlnr0S1IZK7QL8hWurMba8rxmuV6ojhqfks75odbL0wKoYCg+12Q
# DATA 513WFaHnEn67Q+Dju566F99pdTdeI/BJaOWhNdVN7OodoR84ghDlp1eS0PLSq/EDLQBZeEvmnjyZTEXaUqj6gLd92mxGrYE7tz30
# DATA wNl8YRm5Js4/6qatkgYDI9G4i54znlK37BxgXElxKxqGjwvuqPsceJXwLbGuuNlieWdx13E+1zh7OzW4/IGn4uuq3Ovp64KOfnTS
# DATA Q9GACi7IbDUt/RgHUsKSFS2ykna93TGfQnkl0NZMF9hVGqIVF1i9kkq2Au++k+C1soQ16Wsk/JBJw9NvpeWZGYt7OZQzR91crKl2
# DATA dyMKC10MlFE4qeocRF3at7TyCSMa8V19sYyTL+ZaOmkxWekEJKVpZGg9XbAHlhxpz4RH1667viGNakNohWm40CQh8r3ry5H2qAp2
# DATA cNg/urDo/LhO63yU2foyskcGqMCTGTbdKSHvunCqjxlgJ/Bz4VfimmbDlg4S0L6iAhrarEXdJPQ8UJkd9cWu9VSSiYGc811/5StR
# DATA 5855rDMp6sZIm4h6DZacD3PUB7KOO+OMEOW5OF1wmmmHPERrVJ0GRzB5J7SCERAn9lLQ1WLOMa9NJI+MqiB+oDmqhrwkvrCXHreH
# DATA Q/T3cTbTWYqDVSIcD1pdVCh0UT3inh3lj3UDOmEplW+3xnofWrsDh60QpkcdQwAYSQtuQnzXwIuTvS3YO2p4aXbuKgW7m8MKzJXM
# DATA 5l4hZLP6ORiF5J80iHDviwmkFgKdixTmsBJhrh7mI36I1yS9BOgk1UfIk029BuOYtoW+3QlL70J11KEdu467s0uM766sv7MaY+x2
# DATA R+nGqc+UGcx7FlKfI+4e91qAK9ey8v8rs9NJrNRLZ8ji7FyRY8wE5viKUq3orP46SkhTJd1zMWlfFJ7Ei2P8WN8dC0Tq4q4Xn5TF
# DATA Y8n6vX5JNe+HCgVSc9TbL6wPDwothxSWN9nwfAckqiT4jn0K8MLYOjnuD43LW94dgjNRc7jfbpPiu/L/tffuzY1c171o/uanaI2s
# DATA 28AMAD7mIRkyInNIaMR4huQhOZIVEEGBQJOEBQIIGpgZesRblnRy45Rddp3U/ePWqUpSOefW/XssS7YsWfJXIL/R3euxn7270eBQ
# DATA iuMQtoZAP/Zz7bXXXo/fwtz0g0ltRWYBz+G2yBUgM4fxPwjDhIOCbyPFNfCKfZIg6UUJeoaozPY/qCxlGlOpjxtoFjY9wKAcLC0x
# DATA 97TqnceBzMSQ1JThj99eyKIkxUcu1SFuN/xRYTjgkstTI/4kGuWbNXDjgiLUjvwKnZiTlUreps7O1nvuiV8+nWdjUVnEpEKRLsSL
# DATA rB8UZ0hfWpEydAzM5Ogcf6dQhN3cagiVY2vu6NrLqXS5XMoAASri2tLwdYAdoawXMWmEUhxrdC6vk/agdwhSCGf50h6GDat53sRd
# DATA MikTXoSF+QynntOCYRpJUw/i3bccP16dDMyRxIyCiqbIlKuSs4TAjq0tqW0uGkxPEOy0IIlGD13TyUI2QRdoQ/GR1K7rCgp60y36
# DATA K/KIrAb5+EyAOLNAR0a//Qt0HlnEqDRlPFPq8FNWwU8TDH7OpSc0CgvZpevBnP0mT5XMPGfrLaURox1HdfwKcYCJOZTUMQY39FjI
# DATA zVzmvFNFqEwG56qmyQrOyGdv9GjLnQ5I1b8w/8buG9vck6ONqwZTVceAm9Z54S8DNd3y/zvpHTG+35W6AGb7/91evv36XRf/ZXnl
# DATA 7rX/33fxefWVxWk8XjzoDRYhaGJ0OjkeDm5DlNjWaFIWbILz2ULoaHug4TITuKQWdCRgcTpegexO1x4fob/dgvIKHJ2SNx5oMmDl
# DATA Sk88+ZsCeX8Kp8GXdgNMwMdAVgeJJANefrP9Ak0vwoVLJ+/yQtF0IxpSsaPpGH/idP32gWB7SSSENQZA1qq0h/ikFfNlWm2pIGU1
# DATA rlDAkjwVylQ2FfDKFhPZEq8S0IIELIO7uYsxXtVn4RmvylAJ/WrClmzqoDm+3+hiDYL+LTCS4/YY8UhWFB4JXjEhScQF2BN1yjZ5
# DATA pJVdtk+46fYAhd5gZgmyEgRxd1zb7mw8Cq67mF65NDjlnGQ6kZLVieE02G5Rsode2YTZACR+0WBKEzZdzxgVaffpGMq0mqFW4ybV
# DATA VKIz7myN/5Z8MXfKOF9jdRwGUz0WK7MGq9A8wRQlTo4Mp2n3e0JMivVCc4POYo6oxMDLS4Ol0GUVSyvDKV5qOUstLCZhQl219B+l
# DATA hEwy2kGfdW4WZG8YMYQ6L42dEAvlPLG+uQsgK8YjSTycLCyW0uyevcNOsZx5UUPJzsEf6K2mOv1L1TKlpSOndcsp2jrVXIULciro
# DATA yXMH9OTsuwU9yeFISNcKuukl21mZiaqkXaXBJHjnzm2nwzXtd41D9cZSMd16orI6pXALmj/K+TcZUpbmAv5rkBQozJ6IEQBGba/W
# DATA EodxZ+PmlLz3sRZqOYc71GxCspeIL+ATiVKxThk0kWKp1sYhjrioBc+t+kTjMDqN1jUHu8kwWw4+EDW+vbO1udeqb67La2zifYLt
# DATA hBT3Z26LBlxlok3KRgYiXcuIEkT7w+XZ4IITdBhHPN6X4KiANi8kMwzKL1jtpGpeDdaRZUhMtJh9v9qd8TCOA8xQoIK9VQjbZIiA
# DATA 5x30rcQ8llzYTwCGH27JVzjWljAIxHUKgjmIQPAlX84u4aO3Tw56R9PhNOa4XI6ijdmTGd6SGkpzMCBAHm/g88a1GtMjBbz7D8cM
# DATA yV8wYvELRjlzz1naB9uH1NQgJwZ3Y+U4Y7mpks1EN8ozbz4riwo81gte0rIa3YyFdehHJbBdr1UvmIe6PWHu448JTai/9SoT06WQ
# DATA r1QlwLoANOtJOnaXl3WrhWn1kT1LJZx6nOCUscEqa2STJrz/FqQBsPzuxWqZ9idaCRhHBKwomqmN1Bq9jsxoXIuZbBBwQXMINhuY
# DATA jdGSOn+IYNqqqOHTARr8sMjKmB+qkkvNUpNyYh53xpXecLE/nIAf9aIOF07AwVhOLsYgEClDXTNmdhwJAaTH5yi7UYvUqPKy8vyp
# DATA 2n1BTZp6XYkIyUZaIc/J22ezqQ8Kz79/otuY/uHqmfUUz6T7SXQCDmq+M6wTQV5IgA9IPAJ5blQXVOA8BZJDHUnjsLwDEwk18PAC
# DATA AbtuhqA67XZxU3RWGRC/VKtCaZbHA3tj0FMYzVzrC/7TbWPFVdmjjOYXlRc4QYVAsLEQuyEnKEojNQN3Q/x016S4VGjcNF5qkiGs
# DATA RrHjnfYIsoi1htPJaCovTgh3qrb8xpJimtxP6hYoQvUAGWlYOcafxF/rTAFVG7Y2oGGZgykIR3iKZIxM+DpF+ZeBUOLJkH4iHIoE
# DATA Q0GIlzOwuzB0iuFtSoln0PcLW02ZLDHeyQDiidoxAfcX7IRHIeR3m3aOA+PEAMkzL352/ingJAXn31x8fPERZtyEBJ2fXnwC+TOD
# DATA 809l9s3QgZoHF/oPBoJVBIf9NvaYEZw+wqzHLHXwyxL6CYGZPsNqf3f+BcA3US1O0s5kXZApBNxvhgB7MuhFXazQgIcKzn8v3v8T
# DATA pgL9JwAxT5ax1h4wxCiAGEkZhxvabUcnaB4L+QLCWZn4U5/7ymQe0WZXJ0PVg+9/iWmif4ZJSj8GtCsxMv7cqOKGZ6CLzswqakS7
# DATA LBAjZSgk+idDBlGAIEu6pY7DvYEkInkJCI3huEzwLTkAX6Q19VeBSTrnL0I3n6o8UCQz8hYOw/P/SdmyxXB8dv5C1lZ4rpbcWZHJ
# DATA 5feI8AUN+zlm1X4BwPglatVnwfPE8j2rwkXo/1klMFN2M6C9oOpfiALhZUAGg+SwFx/bzrh6cQlmobkUOokAwykQRg+qWEzXrEQs
# DATA SBJSxnHW8gWFgKE3qcHD8vRz7UHn2D4x8mjD7BZgeF9ghl3IQv7b2ehoKYRuqdAarr/MyGqSjHu2uSPpwTBoDcfCDiApNs1RUI9K
# DATA HZoMbYQbhaJlqkuo1+zu/z9WiuA/KA70UgPB1KEgrUqB7A6jWdG6L7MKx6v3dHZFh5UYhWiiIQW61sOK7Q4ymuNwINCTHA6CuByj
# DATA K2sjLB/ym3Cv2GxKrBC2XlCcUousgQyNhcpCvkQG3hZ5IaqM4Zzr1Lc/i8r6UTSqETI3fNUoVuYi0YYHX5YFiKTTvxZSgap163kh
# DATA kazFYUpm4Y+kBU/HKyVDtGCFJRYrSk/8rJox/aS6VLUkPpfGM4OnMHVKLclcigtpQTa2tEQEwxBo4U0iSSl8lMuDYRlVAyNMV6Cu
# DATA AUQY8iHM50qXD8E1Efcs9hCBGQaxyzVWOGLcguObZ7lmO6E3eNZJXbP/LFbqb3hx0iZpr1ZPQpM8AsuCiYmPXFSTebFCuQ5gN7XR
# DATA 8GdBzFtesWCxq3QFxcMX9moruipzD4Aaf21ajzZCXI3kSQffrLvo6hceTHt9EH60u59+e044MFuD5wKCzYZo0xWTllrW6RTct5T2
# DATA UHJvWFHHOqnCLkO2MVG+5xR4tmC5b+FEGjyqmPTcQnhL0E1LsylmHpSW08p00sEpP4QrhfC19187ea2799o7rz16bfdvybfN6/XV
# DATA qL7BiqY5XLMQ8SGQHmHgkEVRqLjWaBzZpYJGjwQMI4jVOyalwILWr8pFCFHJZjBnNVCkdraQ9AjBxpVUC4oLWY5k1G4ifelMlu9N
# DATA aa6w36VfzO+k1sYaKXXVGC27DiN5nrn4nrbj1pjgOUWBWgUmcT2NXAnqYN7CUAWHydIprlxu0wGtXP77aQ/T56rxlszSDWoyy9WM
# DATA TzfAw9gtxEx9cjRLMpizqVGx+2shjKbClnJABlsnBk8IREz7lBtJJHT7lRt7t2SkPDBwYaWQm1ilbO438S1Za9CqOs7LZmNMyNkk
# DATA VqbZHActM8UvMoVgbDcqXWya9cSDD+szgTgOq7JUVxHjZeANb4lNM5agK4Z71G93BBMDwKTwe99zvP1y9T2laWb+KxMc2TPmpEtV
# DATA 2Mg8r4aCppqu6tGCBtlpaOarM91ajbFy+IoqxINhklhqMyT5hCorRU73KPG0GK6ThDZnym2Sv8ihSYwD9KA3aXGjJQc3ppaGKCm5
# DATA F30za8IHOuOGhg3x1BOvmFqyhXJsRjFxyFMFvRrsToajEaKkHUkk2pguVYLVQDIvTKTVi0WbObssWpbEWTxA0FrpTiVG8BmagNfv
# DATA VxJzS41WGjeUe7uR5OTih5ShPDDENwVllLsUQGwyVdSzNuh19LiBA1xyEzCXu/F60u+0hboaCPop3Fsq+gO2PbuS6tol9yWriivd
# DATA itwtj0bseTL86jhq9zF6O3uXegcfM6/AI9PY786cb8cjQyI3ANS1xLdCunLq2hPSyk8z36DDNpl8AC8ufdtIbBhawMYykKvOdurl
# DATA w9O/KM0qHINYt4rg+qDk+BqUe6T9+obPWL9H1V6ufJIzVCah31Z5IJbuB75pknNfE2tzIEcdA/Iy50/OPKnYu+LcRspywYe6aZPm
# DATA DNK/zzxO6twEFz8HXWNgakbPv7z4JDj/LZw58RLnIvCOACpACit50NY9qquPUWv81fk3oK0ExfEfQWX8DarLP+MO/HqumUnRTORg
# DATA 3/49uNVvn0IGD1LOXL1OhTnHzZvybKG36Lc5cMXXpTNbqEmKDqbWC79bfjkpcQKyCIaiVdsubbL5t1SNymsH7TjHjf/AHYu8/UlR
# DATA CEfLgoLcGseYOUg6K1dWx0dTYGfbeKcgjZyi77VWS2wbrVbReBNMjK02v1IIlZafYP5BHVIDMok7Q04EEAtxRVrMUF8p5QjSekb9
# DATA Lmk5KWyLxCc2y8IvsvqRjY01X4R1g+Y4aWdHFhuqAKcyHFHgp8wJg5ZnFJvQPocJWKbjvqnx83avjIoDbGXGIJTLGDYD0X+no6im
# DATA EoahQbEm38E/8FasT5Xwq2IYJwUnVWOXJjPTOzgsJdM9wuIA+BA5fYnd3JHu8KZh/bb9JpCi5THK30aeU0MOp6l3+RC+StNlyVJ4
# DATA HcdMBUiysWAJ/G+N2z9A11wu3vUeSWycroGONsqv0UAl2P5cfNarrKYOaW6jHkzVVINkRK1v6G41s6aWky+aPM3abaTa33yYiqYD
# DATA HX7nkxx+twwAeEWdJfCXMgUoJb+mnpZYJWDeF5PWQrtHq4UU0GoBU2m1Qo/rKbGbVC9JlZnjR9Hp7LwcYEaIHPTXMbgZhef/hlv5
# DATA 57R75zQIWVZIsCu/GXhMpqxyLpFhlHMUYVpt2NG/ufg1VAKFkUEVNvk/QOlQfyUQlPiCWwOJkbDqT/Hdj9CShzKckAlQpCsF4rWP
# DATA KNES6Mr/0cgZji37AmgXbVlYJyDQwmmzBuEZ5DRgkOIppUQqLP9lBHBdZfwXHlSvHP49O/5reenu8l03//fKysrr1/Ff/7HxXzsa
# DATA 5h0TdURjQuAg7X4i/it+U2xOglke9CaQiks6ObC0F+eLAUuixsvsiS32T/AjxV8+IgyzL/7Zx4fNZUbGNvrjOjUWv9ZtqcRuJcN5
# DATA z5SaSpYXPMvLPQCs6E1OyYBbtSCf7Rj3Qri/FFZ+MgQHeoiehoPMB9KnnTzaTbViaDgUSbtrsaiRjaw4+UZ15U5T4Up3hmNAUNUw
# DATA QBiErj1aKa2bAYeg8FUT1qY4lOInvZQJQGpmhGFcg536g43dvZ33QxvfyUR2onKP+sODQnhTYrtansnSI8RT8TyVGx4DlqBmB4/L
# DATA +iDZJGp1PBOcJ23uA6h/bWtnPZmQGUrKhKJVc5Z0xCR3ec/UGdC4C6ofcEm70kgne3XdM6BeUdaICEli7po0s03KMFnRbNDdRE+9
# DATA GcXJFfhp+0lU9tpDCa4DHgSgfV5i3gY+FuwJ8gQ10c4Ny789ILwuOMqc5emjFthfqqPZRwHODTHo/T1CSBlYr0jBEAgAhRmSPj5q
# DATA 5i2yCZfsFBaKJb3ih7E0aXpvawvgK99Hot613aKoDBm3y8dRG4MMt9B2t4w+5trFengYkA8p6f1P0DbA3FuGoYgDX/Ss3ZEUK5PW
# DATA ERt2AMGzFoIi+pbjXIbsyLzu420cZnhm1J2+SmywUONpD3Xo6mdCWKc1xzpMSd7ASntYS0bx1opKVGu6FJSMBRcWzxL8C1/2RmcY
# DATA Sv9eNzasF5ZRIcWCIeMfinaAwkBQckypN+7JcGZPHvt2+RCChp8vr5Tu3TkL/Y6JUFJeFr62tbm3urFZ3wHMzvrm3pa9kShCnseI
# DATA chMaQC78YnhIT6cP+GI8hk8J201PwGIKx8Ng0N5wMfNBn35cxYrMqGKekJKzZFQsyhvIrCyuZcRbpFg59O44R7CMJywGvPRpQA0V
# DATA iowjMAhV66OMqcgV4+OFBzKKrEBuO0EMybikhiquacZwOoYDj0JE6kGKOYCezXHnFiX3I3ItUwHjoQ9NzttHdmJM8Xhe8MHZoIcJ
# DATA ewHAHxbz4zMvsKBetB6Vv9/yY6ZMcWKTPTjWyRwq2Wg8nBpPbDYqC423lxKNtEEGh5tYD3c1JVrR62RNI5XSj0Qq0VQDZmJrU5AO
# DATA mGcHgEzirK6nitco4zrAZU7dw7gic6GGA1MJnIQgxLwsLHm3J4ViFlZi3pQpBV/OFDPWlEaGfO/hcuL55aWlpWIxGz4xe4C23hNb
# DATA iD9Xss/7N0du4mJOkHdidg1bDmxaroYcpisEAnQIO3OlDCpiYWay5FzqWZ8Ms7DwsP5gdY1kS0pzvvst7395t0CJocD2DgzURTHV
# DATA AlLgrqRkl9OZXXPsVsmRkADB09EID8szGpHWUloKqS20AWtntnTecNOiwqI4igxlTWscCbEPzgrSNaIq3RGl00S2B14xKd1rvADl
# DATA HzYDoiA98N/xHVM2Xoz2AnMy7plZdWnXDgMOISNTXY4IZ6XAapnGPMKMlhIFhzdreBkzDMPw1ElLi5YDgcdFZcopSGswHR3kpFIV
# DATA 26FOxWSiHM8DakvLo4pyt6uXPaB8y4eTyxxMrvpQ4obCH2p/HUuYNxYK+ayZPj0bXQPDKg34yTNEoqgcGAM2Oetfrzit8MPzaFkg
# DATA 6aAzq3lqDVDNva6Jx6XvFvNFqnt5fD7fs0tEpJsc1FFM4mZhr88UGR/G2FmUeZoy68SROG3McdLIf8qw/LwbyXw0c54+kicPGFPj
# DATA p8PPKK8AnSb8gNuXOUoY3uFKyzguzDxcOOfOHEeLlzxWXOpIkfc4kfMocXXHiMzDwRWcMeY/X6T4/WnyWMh5Esl/CvGghJhIEvrI
# DATA gfkvXN20duQSNwUrTRPcwfct6sZrShxDVeYMufLsaiEsSmp4ZZM1qgXJZ5ErkqlY22RILQmuuvmmtKY1U7nkPgdnhOUT6Q+F+Uez
# DATA xAukpkcbD3ZW9za2Nlu7W4931uqhFWgrvZM4/GhEEDeaqYu51c/TJXe+TG4/gjQbBAtlGS1xd4PCtR6dn7TNgnwxQemv1HJw7ZQB
# DATA wOWk0r892th9tLq39k7Sggi6da5f8GUkbtpgpMsVzQ4hwuafffdCyZh6qKOWgGSBGuQ5EV3t2Poi60YdaEubZiyso2RGN3rJTI2e
# DATA IgitoBSEs5RHaKVT7bpNTzNmnZSXsc5h4PalmpBxHAtUdpkzVwMkbiMjcn2nvh6m45bmOTS5SDh5Rm23vvPuhlqFr6JAEQdi/0ez
# DATA V5mQoaTli3bzGOLgxBAEB+Ph0xiV16PpJK4sJCSbhidy6aZv4TQT6SR9GtbZmakvYcJ3BYKUvUpqYcQFmTOPAZpbQiYHIqAlkURa
# DATA TQPxMA6auic5kW11xr0GrydsKQtW8jdBtpgLgHMFLCQllTRcEWOQa07OWNe1HkDz6EfT3B64rZjWOYsiVx/d33jweOvxLk3J3urO
# DATA g/peOF+OQKPvOlHgkgyET/AuJ9cWCg5URIghelVPiJ7yBNBWJL6EZ78z5SMzBUFYiAJc32B6cqDUGWixRj4SMDAaY7BB7W8qWBGJ
# DATA CD6KxoCjECOmECKO4aLEKDbQGCmzNXgcYbZtJZJjC7ju3FqJ/yTKCMsSeBXaCGNZJeyKRmXM5HMFhMEImaBsFSGrSkDtSWdkPAWz
# DATA dgD5MgdHGrZ3W0yfOH/j2oLJhRbxQ9Ao/hozdLBlmBOVlfQD4P2lG50BTgk1mhCgnF2kKQE/e4eHEapnNrZ16ScQcAlgnUEb21kJ
# DATA NnGHEOIc0HF7YLgrQo7QCOAKvUzCkSGd9a21L4nlPRMVz9BApFcwS30gBVLrdMFchPdIR+gwbqKHZ009mRQd9GNmC41XU3kYF/Bc
# DATA +TyyTkA5PDqLT5eaCHXCpHfJwLO0Y/5MQCqlA5it9Ti7GgH61WBP8Ek1IbDAyMlH8lU5fbBfPYmQ9Y7j494IEGsHBHckD1pdxp9M
# DATA WJZ8u4U5qt49Qz/g2zlyYn0ljQeeDO8QR9GGeN7WZIjUYpBCTjOBXhSXQBpdSMHxVLYfNvZUXOuPSv7uT0mfltC+Rn5axpXh2LFV
# DATA qra8Mqd9yS3KkbM1Ing6yGiKZ2GxmMXrvIIoM0xJ3UXILnwJ7zqiPA/k/ixgfL5ow+wkM5uZWSWIgumyGR1Klwr0h7KjUqvMXMl2
# DATA TFIef2KA7EE+DXmjyNvX9E18CXFP90KKedIRznDdNfcoKYkk5zIrzN49x7noLww0SbVkLNucVpCXMrVxpZeI8ieQGbaA01HKdOp0
# DATA LUPSwzy5uSYPPYlDeiJNqZRm4XpiCSXDzMmv1nB9NQ5dKW2gV3wVazFMOkeU0CTr8eWdteVLL1HD2Sxh3NBQDBax2igxXI4Xe8aQ
# DATA cBMvoWrNcPJMR1bA1Lr6Qb4MHiIy87Hde95zvC2avfPM9CfJ5UWie1lSDQqng/aTdq/fPiCQlTBNH30lx8l0NTW1C5MnUgNDDs4W
# DATA lw6Gw77pn66OJBnlUfRylfrZqIoDXtPxX8dSdTP1raxitf9PKtmfeUBS1Sm63T1lSBgFsrwiMU0ArIFz7uIWcTIU/G446HUwKzc/
# DATA T5BdxwBomXjoB6oIH4iWf7nMvVRsP3/7dOh49u9EaODV95MLpqiljbF+GgjJRq5IvJ+xMqE0B63EC42f0iWrnGQ77HWf0QwbuSOL
# DATA HWssUAmFkaleXV1/X/kI8a5qKbBVOLnWWesIcy3cIc6BCa8dGZckN+sPxXE6v756a7tO1hBbbZ1Pz67RHqwWy9amtIgClrMkE0B9
# DATA sIUTRyJp2hViED7VJ5EhsFIsQGz2KN4sLy0pxInOsD8ce4o17cQGyWW1VbWCwSoUuoWnjXLCpM6nmBS1kqP5So1n3BS0JFeSVKWC
# DATA Lsxd2lD1TcSJhTR9oMGTs6vATdFoO4FQFEBX7E3Ec6wOBCgqMCFGI9D4YOZSqeybJR/82WLA2tCvGsPUh+pqGlU8Ry758Ew7C5s5
# DATA QFuwu7H5QMK3ouZe6ftMUmR11xbGMYLlqtvug5GIxU8wDSKiJM4Th7XElUBqdSfH7YmhV4Cp5xIxZhSogFQSR6AKQz3D5OmwLAlC
# DATA Z3SUtpa2TIaDJFFhXMtu9xShmlN1BXBWWpOPkagiWtUiiLMagGCKe6GUV2kGrC5RKJs6lNvBhYYIQNtNpDLcx8jPnycs21yj7SqD
# DATA 7k2ylZ5wQuueVgXQsnHEJvNILdYTLbSaewgVR8Pg+f6AVjNm5+UxSZwnq7eXlpf2B2dm1vGToTiUUnIl6myDu9WkpjwR5H9ijR0u
# DATA SFDcc4Ii01e2hNn62JWXCgDkFt4RQccapiYg4ucZhAbfIFBAHjC7VCR3LncxmnQW8blFTSCkogNyoC4WzRQximr0d3BdoW7ZU6jh
# DATA jzGYWPCumkwDDJXLedHsVpUop/xKiExTAq90KZzzAxr5BuwYbZ1STjIGWR/5LROZRVBC3KJ052dFJ0sWv2kdZjA3UvtEekOZjMuT
# DATA vTuFg72zuttar2/XN9frm3uSn0ltTg7I6LQM9ZSb3ogaLPvRjv1Z6ufAKlZn1TlgiF244aaOUsXp0lNVNbS/dd5GIUfYtN1ndCza
# DATA zgEbUnDvoThzigPcm+yxJHfJQIyQ6a/+qp3BI2AJIjiBTGWkXInhGCAYeXsQGIOI+7BWGis+Aa1u4gnwUDlNNYw8ROY8wKhDMc3U
# DATA YqRAA6WEg2E4P8KyhvXJfi3/87PhmFPftAGZbcg12ndTQ3LzqQEvEdtLDv/tfosa4EbkGs0qkgVH/VYeik4eJVWiCrRPCfHV4b1Z
# DATA xenz6nOgiqoZm8vrTAflwhNnRd/6OWN/MEAN7Vqw1v/xELepJJIb8lazY8wl6ECdFAz0Ij+ol4OLm7I6MkhZ4uZi0tBQZfCOWuyo
# DATA 5SL3qXlQsRrk+dVtT6IEEXqb4/MnM/muBjzkUhPGuMSke7XYyeHn8/HNxFY4ZzmUvgqPDxgyniyQd+4cFG+mW/NQfzGX4XGn/mhL
# DATA nN1Rq7C2tfn2xs6jugO+YS/uquM6Tuvd3qPtNxwl6KFfDvJ5h2O2ygRSRtNaykp+lbZNTnOZCUHhtki9jOK3NITLq5w78yhKaSMZ
# DATA 13NWZTROs4ZiOgCo8bxkOcXMxCrO8CX8mVOWhjdWVmWNtYQWAI10zlOhkIvHbXWhmBpXyyV6SCnZdsheC7IEErZJ4cZtMAglhdym
# DATA d9RB75FFzMmNXG9V7HWahpVq7JElgyuZwBUElqIQNFHLLfcBqS9m9b4HVxWCdoiB+rn5LLxV71o2Wcg8QzFjfbvyxRy1WOPolOMC
# DATA BKeIJp4qjKemAzpoJ2I36DBjoxdwIFHC4OWNpMrsJfeU802g1cGxUaf7XPkjMWYqtuaHxs0MyTBhc7Mhc2EkXZhcM5RAU72yiIAu
# DATA sZvT6VRu/QanrCbSfinGWJVv29BIaWAcWiLOKY3bXlOuXK5I9CURwEyf/6SoXrTrYUWTiScvvd5lMUYcgA9hR0FeWc+YSgstr5uu
# DATA oZQtyow6TpvLEnNqrVDebscxO45KgmCwQDzwdMRvGGnxG/U5iCfYkcaBWEyDzqat1MkZ/smJmNqER04uv4zivBPrumbLbFtsc7WC
# DATA O/KtChn/HZiuzKLZEP0duqEg5Dg2eKLpxNpi+I41DnCNIsIg/iru/TQK/jq4d/fu7XvzeKPXN981ZCHtlAqeHD1QRPcL4/DvPGHg
# DATA tYIRGlBu3tqvZP8ufo8ymmTp6yCWpPIogZikHDZrlsOmOU2Og6a9eVHGNKJrmQ9s7fHuXmv38f3dtZ2NbQwR2qk/3q1z30AdQkUL
# DATA xrE/UBa9lwuHIbunEwJjxrNzXJIls9uPF7VULC8l0zv/pzXT5FAt0jT6c9F57SpZNnaGmNBAmuYBJnOgrdWJlgrDRO8GjBdlDBcd
# DATA SHSoHXv7uj5/FPz6clHU+U6ZKQFyKWOTROTgxjRkQ5oNbkDTgaC0V4IVBpUTSWNGT8QZebO+xgv5vz3e2HFPy2ltSDgfwNR084B1
# DATA 2Pr+ubMW0mvenIWZAp+W/G4+F0etqmozHrw8ibTsE2MKeog3h8vZWUZOtdRJhWTOORZOwnlMDpYQOKLxpMW8tsWMNU5GJhO7KL1E
# DATA skHXmpM+8AnzgMtszpIvJ7eEBhNQ08jFozwEXGcyOR6PaSDepdKQ6D3Y8Mmk1Z73eLGsb723KRb+er11/+HW2o/q62K0xE4HwjqW
# DATA Cv7zYDrGHwsunftye+r7adk9UygmSRc6rZ7c3N33PI9mpvCjbVA/zBtBMT1D3FyegCiNmauZBqhYcruimmmkmOMN9jI5A9NK92WO
# DATA pJMtdwrtp/kSTeWx5/0Z2fCyV3eORfxtWLUub6Wa2x6WZdX6lrISvgp7MWU8jSMxi+JL//RNPPQZ4UQyGiaOID6b7g77fagvIIeC
# DATA ysJ/epuPz6J1dbbEq7cOXtI6eTW2RGv7v3LbV3LrvXmz8Dx0TWESKXvW7oQsMynU6CMXOGfMsqjlz1Z5edvbJewKmZaybz2Pl9cp
# DATA clbiSdMpcj771fx2sZcx1+Q2WiSz6mWo35MhFUkDgmUvs+9lGeC4cGVYw3Lyv55mLJxrwFNMjAac/EsYzy5nRpKZArkWJ+NyZt69
# DATA q7APXTYn37VtKcO29F0nLExldGa+QqKr6djWMDqCvo79S0HxpKdS8Xs4/EJ6h7hayoJbXVHHHxpu5z7bQfJEgmAQSkdKLrE1ckoZ
# DATA PjuthRLYJJyNXJITroRxKXyYFAtXdWbMNfQcEmkZMmwYmRxRx8CI7XGotAed4+F4thPn+sZOfQ0QLNCHpP5oe+99HUfZk/AAc9gy
# DATA LKuMkuokpITRGSHyI0Bc0QBlxXpeos1oKwGnXRUjo0hH+eDmC4XZ2fqxUSiRpBHeLmOV/YHDdltq2qtd9tQtL62jW49WNxKqSrRb
# DATA 50dwJU16rz+hc1IfYqdrooAK40nLgyfPIlo15IzKOF+0qBlTxMCjyVMY+Zljc/rxVbcic+Yk+oKYub8R1NGq/3hjd283TCxFUt0w
# DATA q0lXvRD7s/QuvUOr+0kqNz1+V3VMzThinhi0x53j3pOIT7ZcFrrdBsNBJ3pTJqA31GmvBtMBAidEusYeZI1pDzgOIwJjCiWOORjD
# DATA stdOvlxfmkpGNWxOF2uj6Fw6mgRbyAZJcK4A2zOhIzzFXBZZy0WqwH1CDtqiPMJPLWcw/Xx210sEx9UafmCMhH65cyxeLOB7xQwM
# DATA cCuVm3iEtw6tv/co6mvHk8mouqiB3qu3lyjUzfcwTLNcBpWxhgn26ZCSFuqS2W4LkOa5Hb9rRCdWwbNK0HxcBr/MUUTBmUJMRfVJ
# DATA NWhY7iCqqqKjeA9HiAsknj8Ml1deryyJ/y1Xn8PVMwyRcTX1xHTgjecOWASJW+XxsJ/mXuKWNDw6osDm52F33MN0xGSkLEsd0HAk
# DATA 9YfPw5P2szKY3uGh5aUT0kE+K3N/w9vhmVsBxZx2jqPOB1jCRIwddDVce7SO0qWgOuSp+O9hBEgKN3je9WDAKCyisVXIyotU5o1i
# DATA RXCfQWFc+2sZbo4pUceV4QdvLVWXi8VKB4EZCkXnCXGLkRNEgUKigabfRSbPgc36guBtwKXEheUVCkYdT1qjaNwbgidduLIUh2dn
# DATA aZsrjHhDTpY4xs0E9oCjHX21LdTPZZB7womIpiU5zxQdr5vG24HbNr4sgyUYgkGlzrbUJmR/tt54rt4QrThTb0GTIHsOTJb2N+Qu
# DATA cAG6aa5skaastRaSjquSYvbl4s6KiQ4aBnYZeWYxAbpYXaksL1e+L0SUUW8QhTmYgjJ4wug82Fqv33/8AB4+EcPXg3PbpDOqLYU4
# DATA ipIfhG8sVd9Ahnfnzu2q+M/4ujjtjpCKZUScj9/oYUKfsKovMq06HiqZsgxhsNVF+Fdfo5GpLrIe2PJepzGTTaCR0iVJsjDLwWtn
# DATA s3gyCVNlKUyJw4Kr3v923O8c7mX7F1cRTKWQpBTHhO1GASTnxdO9ogVZQV/OXgKmJ9Uj0NSoZSpDU/X+OTSo3dkaBXk4s3WbXkVU
# DATA bpvYmRvZRMiiNqQcoz1j8vIq7/TjGEGFZFLfyur4aAqrdRvvFCT0HSgMWi0xe61W0XizIui71eZXCqGKcAeaJdTlWiNU+vSyhoEm
# DATA kBZ07w8JymfChx7WZGj7y3QcKb5cno77fIdPA2UAJscdDMQqtXcrf0o8qgh6YfgIPEmWOWgVmdc0jsrAd/QvKolkIxfzQG6FPsyG
# DATA ZsbIlMtAvuJpiMKtbaMKTDrAGNKl6WRvOxCFKNEjcmBqwl1riOzx0D2Wfe2d2GlIqahnWCZbVahzZEAxwR78HQQxVLseizsxmvTx
# DATA WfwDT8cacQp+VWwwBS+luCgT6LXWnZ6M4oIXYBzLJQ0HfjXwzPG3ySejQSzIq9WOO70eQ0yzLN/PamEUWopfNLrjw6RkEzOArmD6
# DATA OjnmYvD0FXg5yXOpacSqBU4LSra2C3wxUXPltqeo5kK96ljw9NBLoPhZQ8znBfyuLHT0UqrTpKdTM+YCl3UGdUgAMNXay0y4yzMy
# DATA 6nPBm91RMvRtNN6sHLlEqwy2ldEgAy/YbQtcvHzFmkOaACZ+D/Sco8C/DMLMbIfk7m7vpe56vlqNRYNKWLcphi+zUmUZAwkajxDP
# DATA qx76ZyEdHgl15YRzYKjFs7srN0UjczIr/BMTi06b3bwLMbtavQFXHdEXTBfZVc/PiGY1xdrxEyD6yhk6pVnF9HVC7pWU2h5i2iw/
# DATA Su9mWzy7xNrR23MSOClhl0j2Qg2nNFE0lprZFRoiQNrZ0iB36Td/FbOlxS+3qxrVKG2eZMmmpVwibGWTnMbcEqKuaFgLzUatFjap
# DATA 1YJ12Gpxi2CO497RYIrAigX42u5Xdjce7NV3HpUC/fudx9tmonm6Tn8KVEAp4FQsN1viJHaqdS1J/xeSvRcu7fxJ4sLuaSxotQ61
# DATA aFdO0LAMn0SjcXTYe5bh/2lD9VppehWoYa7EmJ7miaNwjBnRXbTndKlGtOj8n4PzP1387Pzz89+dfy3+/UNw8dHFx+LCC/Hzi4v/
# DATA 6/zzAK5ffCweO//m/LPzL8+/uvjVxT+KR+H+r4PzL+HOC3z5q/MvKsH5/xbPvBDFfXHxMbz94vwzKP/iI+u5AP4PFX9x/un5C/Hk
# DATA 1xe/gMr/u3jkD+dfBavbG2Vx9RtRFtT04k1o1ycX/wQFieufiu+/Er9eiBY4DX6BDRbln//+/I/4MhZQcU/ZpMNdXVur7+623l7d
# DATA eMgD8m+irG9Eoz4Xf7+E0nL1myv9E778B/E8VRqYxV38Ekfknb297d2yHpdSIB7/BnvxiSjya/7+S3GdXvtIVPgr/+i9gNELzIFy
# DATA huPiF7IDfxI/PxJPwRT9ixg4egwa+6VqvjVmF79IjBm6rLfeFmPVegSxPffBYLTx7upeHYfu/02ZPOygaPfv4Kec9q9hBMRFoLwX
# DATA 0F+ysmDnoBF4yejk0r2lJdH0/yWLlSOOv1+IhoseJxosDZK64dhQh0S/Of/NxS/E3BINzkOWATYPBw0H84/cqt9gfz8XX5fvBT/q
# DATA 3U9tmI4P8LQrben8Rnz5PbTzE/HcFyW8i9V/BYT5hfz9gocRCbAagH47ri6yz2H0rH0y6qM3YKJxSKHcNItZ/N9Ug2iVINXfAvHY
# DATA LcPKPhej+QlW/JF4GMsS88avfsXT9dXFL4HS3QKQRv+EPfnl+e9FMX/AkWhPJ0OzlWfpTFmyQXSh0hxayA/n/ypKhml6IbjEFwnG
# DATA 4VkpPJm/RwqElfjzjGUtvv6P4Px3Yk5+hrT9Fc7El+KprwX5fHH+W7xDdf8K2Jko60ucXkllgqv9QhQpmgB3xT1BlB9XYNP4q+vP
# DATA n99n0hcy0Om3W8eS+Ny7cwf/io/zd2XlzvI9eY2vv768cu+vgqXvYgCmoHoTVf4Xnf8bN26sReMJhWJHATspgRTOeWW18Zt0i9HT
# DATA YEda4qSjF4VJYNB27wTPs1IbLH9TQaTLk9fg/CS/D+MFjCMCa06/dxDwZThcyEfGqjAtUqorp+qrYKEjOF8sUIEsHcsC6Sxdsgxb
# DATA LboYlwI80bCSWxwFBnHcL9yEg0EJQU45LPew3evDuY2ZdC0UksjnwCMFr/sZ8kPJC7fr4iAAnFfw3C8u/jtzW2DVzCtZHgNhATeO
# DATA b+BBsTOSyGbJcF8gsxVVfAxFiae+xK39Regi0xsCt+h8oRFyT8APEfoCiRwhNVoNuiQOa+3RBHoznE7gIlkcFar1XcPtBXHEyS7Q
# DATA GXazssg5I+RB0q4QxpV0ZtQU2Bq1e+PC8TCeMJyHvlWi5EHm1MW1UPkDkveVfJPtLeJt8E3rPaEIITysGkUWWV0jCjYQ8/E8Z71q
# DATA x9iDE1sH8RLFzjyiqEn8He4P9sf7S+FMFS0dWFDwASLhLVrKl0KkCFCYA+ERxGkWH4XsgeeFLy7+AYgBBMxP8RVBJck80yMDSQJ6
# DATA lYQAWF5auRPcxD8zG/zvSdpj0YApWDUeRBDZeNG3shQ7UZL7whQthczxcxAug0e9+yrV307U7qInVBAPXXYEUx/9/RTcY8A5HFxo
# DATA pzFj1koUY7B9AA1VFAG0iNDFHOM38OIUV0k1cXAKCv+immjrKgWzMB8In91d+j4a4wZD8HOAb+ibEQ3QpPLGvTvoYIOMQlUre7Ul
# DATA StndfSijTeKgixmrENO0FyMmAfgKTRg3/02xTEBNJCZy8NNoPJRZDSi4hJ+nFasSVh2E3WEUE76BuWxC6Qg5syewdsQvvfjsvuQM
# DATA NjZReRKc0ktGIDF+BmwRqMiRzX8LawFoi050L7JdN6+ifMUHYBxwlXv2ioLFhfSYoS3EuieDdm17z1XO1cvP0xxzZZ+B4RwEEj6d
# DATA M+Go+ynsUsaICm4grrzAI9CLxNkkB6f8TlrBCaVIloj7RAIgPoBB0JIf+DdtkT+VBq5XA5gnCcMQBwfDyXGws7uKC7a+tr67+qbY
# DATA oDhFzgm4COLdk2F32u8hZo7BrkbTg36vA4jGCSIQtwQbs+jBx2+YmXlKGsnXxS1JT6M2pDoh828cV2WZkl9qh2Ojca/UnEoyV+W/
# DATA JXQRet+A7UBMwzdC9vkYhZ2PpW4MFXY+oefiE+mHCeZa70Dp1YKW9S55CThjVelGIMgUEqmMRFkVfAwmuTUZtmLx4KAbF7BCmRys
# DATA RsnBlpuQelISRmUwfFqQtFGZTjrFCvwSrTgZFWbwLpT3vgxQ7/YHGgU+4vsEPzir/xOc1r8m9eaLi39ElcRHF7+2syB59kAVRDI6
# DATA nS1wGZavNNlLb6uXE+N4OiMwZUkMESeoYzGEMmKFh2Q8nBvB6fx/0tChyPRbbFTsyF7IUZTsZQhZStUjBvgjQcNfoVbkD2Gi6R6f
# DATA YJ8XsPFCwg8YxgzouhBCjqzOsdhxKqPohOxHvSeQsBN+soDS7+p8VKb7B5ZiWE8oD6WsdRFuW7Anc+UpPv//UNn1OW6un1uCHgiA
# DATA tjxrioTumIrX/4iHGzWqKCca8qzooERIH1nyGbU6GTXsMZvY+IAgQIoB+qlY8zhIxBmcPrcnw5Neh+tyB06VY9lC2PyRv1rRNTfs
# DATA NGuWDMRCLCtOiZobyUA2zmJlk156KGmi2yOnn24Umv0w+iTJ52UyJJn4lFAFISkSH9DFOgF95wjWeA2j78h1HmGID3vPamFl0o/L
# DATA oWc2ES55GFcOu8D5C2Yl4dODEA1LgqVH7RM3axZcY8NlomPGE4f9aXzshAFCffHpoFOQz4g+DIYFI5p7GCuffJp0DHKndQmRin2j
# DATA C8jdUGJMnSvm0Qo2Ly6cRJPjYbfEOAgOAp+ZopwesKLLZCZy40QIV5KHwnu337jjuQ38LPg/gqXh0uuvZ/HY9c1ds81VwQvEVv47
# DATA Zewwjn7ATTc2NxTjCNBGIG0lyBbuiTOVgzlmqpIqhLTCroYaUkxiqJmvEuuAnX5wVAgb3UHc3B+Et7CbhneGnK+ojxmpIQmGclsV
# DATA 7ygfvWh80ptQ6H3hOdxpdfrDafew3waT/qhHVu8QAQNo3sgLQT3ECX/o3aPOkF7jt9TUpbwqU0BQOynhhNuI6ISTHHkaB2KgkYjC
# DATA 7I1RrJKHjJpA8lNPG8m2n6A7ihhRYHH8Y8w/VP4OKqSCCSdm5Zc4/2cgDmW4JSoS28XFP5AA/xUaenH/+Q0bQL7mA52gwbJSn70g
# DATA SyY8EjrIcCbcn+wrw/PkFin+BUn68/Pfi8rAYvWRNsB9ghuesRis+pndXSaEyGK7VBqE6FZ+MuwNCofh8w/OwH7+BLz0yRWlZA2/
# DATA zO5RQVhFzL3LvAaczQ2pDSmoFEi2k0MQ9CnhbCoGK5jt/Ii1GAGgRmLQcWhAQ1Zu7Zebt36or1RM8Mjm85USJA7F0maLL2kqW1o0
# DATA mqcfC86A/s0hB0hQa8Nb+PdWiLEQSPWyI2aaWJztfqzRQe09VxeeeFx+XXzSHi/2ewc6FfCiuLxoyYVpDxmyoswTpLgoVX1LztQt
# DATA DAAJb4nXboXJOBA7jMzIO+RqO4y+iZJjUkfn1544PmLBrRqylFvAxYi6sdhi3uaWZyZOMpyYzLOGGSQj3eJpjcBpbixT/YiFgKXr
# DATA FH0eEtZ5VNqdk6jcIOJtNhTiKUAFcYGzeY1DtILroMvDH+Gc+DEyuz9azI7bRGIBNTYZX6412vhEpkZ7jsWkeCBanz/DI+oXwera
# DATA o7pS98Zo9Bab2SjqiAOimETSmTyLOruY1Obvp0PwbwxAZ9JFX8fOhHQz8XHU78v7pD8RgmB7RLsYdkTHSO7vAw3ti09oRE7eoIs3
# DATA zGuvwbXXXuMWGvRByam4wfw3LC5KWrgVyiBCO0Fq2Hg86E2ErLFuRELsRLYhbe/hrnlG3h+sHgpZpsYRX+UhiIgRe9gFHC7Nte0P
# DATA 3mvDbuF9FnmT1RgOyRHt2YNAAiEkxcdD8dzjR+34g9qSkO72B2r0azcEo6MxvRXe2AclEW9U9+7cucQA4eLJNTxyYIxBEetKDFq7
# DATA D31q7EFJ4q2twVpbyOHd9rh2syz+FyzdLi3frS4tVYFPWV3fEYQl9s2fRt31qN8+3Y06tdv34KltUMrHcBioTcQei+VvkGWzSaMb
# DATA de+f1rDxsRpYZyw8oTGXiorJFRAjsSQokmWEKj1TzlBABxh/AfgmpN6bHKtYzbGUZA1f1YYRymFqpcVP1htavqy0q2MgC2V6s8JE
# DATA YoYKVFFj8BU7bea6GCWjQG4pa1zyppRpOXiyJjMrJ5+0OP90jIPivgVKq5E/tMRxR1UDbrgxu9qudkVal9sVS9/VrqDGq21HckOb
# DATA TB/YhLvy6NRympaqutnVmK7q89VpkJBRtXECbVekMChK5lNou2KK0P6CnfBUEjTNnrCoaZZ/6W4QeVetxLwwbmrTFl9pJ/Q5CjOY
# DATA pAFtTS7OFYJVTJ4VU0iG150tib4a/CiKRmiplPhFgdyK8cQNOb0Hnf4U0M4D8Mw4GE7COOgDGgEfSOJKMkt6I5z0ZRApL8uqMZjW
# DATA aqZgT+6UaQyvaKGgyEveehbWpfmMnS6TNgIeJguE0q9sIkHXSMI86ceefO4sv4CfEgG2GT1B2cW6C232YTx5ZRYyL3xz8Q90fLz4
# DATA H+SYgQdMNM7DAVPszE4KIHJDF1U2rMY0i2+at6AlzRxu5DO8u/3u1bB1JzytLcXIpbyvwfr+EwIswQSurCIjkUy8/KQHxxWDH+iU
# DATA gxKBJAr6w6OK47Ifnv+r4dgiRrQqDlCGXyNC8uncoxG1Xfecdbuh6RLDDovoYrOxuVHSDhXi/2xuh4hd6EjNSKWW7nS5/F/RRXF6
# DATA +LR1NG2Pu9+iF2C2/9/yyt17K7b/3/LS7eWla/+/78j/by8C23Z73OsD4EMMhhbIG8o4RI/ffk9IsZhNl7ejEunfewNKOguWiDEl
# DATA mD7NcgE87Awm/Tn8/eLj6aSnXqB4mfk8APk3YBdJBRc67FCE1wy/OXL783vHic3fcZS7czfb6yIaPKk9v3lzGMskAWJ/fbjWWn2I
# DATA LvNrhsJ3pp/dDnk0GvsY+Ih9RlbNi4/gtK0jIL6QNjcMxxD//houilfEtL4ZePjpoRC6ngJO1fmn4COD8QSfXPwqnOnDJ8asZWyH
# DATA Mh+IhCA87qGZ0hjkbbTdWOhaNtIvW6/hzcrTtmDQcrDv3lnKA6hJb05AWT2AFhXTEwp4KlleSsDsG43fo6fqz0Y2Wp0u7INev+8C
# DATA SepassxptiGNTplawSTtOKna6SR9ZOunwRSL1tePUYcO5PCVChASZKIt3C9hyRPbjNeSB0Y1Mn+b5WOP81n7/rKMfePoYDictCQ7
# DATA LYhhK7GKrDMRxyOxyIREM+wLSabGKpeE6rcMYy1LAAloOuhNaqkKmsSLiA+rVVma8qjeK6G9Ly0/jJwUyPXncq84aY8/QM06vUSo
# DATA LwSWEbLmcQ/R8sRwl9HB6yfDA7HARacBm280fCpe6g/jGIav3/sgkopKcRabjNuDuAfbHh4sXc2jGMWXVzsyJ4CpK6WpyHCicBE6
# DATA u7dohhg1qUOE9ihVoakQCyBPRbdHWVknx3X0o6jJ9B40gkVKa7U/SNUb2iWamkMAleNREYXcCDhnrtgL2wf9yNAybg/jSW1xGo8X
# DATA D3qDxfFJUD4MEs2wqklT0SEiVHkKByBDTWdoK9Ej3lhQIaVQF2QPR32pEks8RU0OaS1VMM+5NU/USkgbgUKTrFX68/BWRkG+VSbO
# DATA GawAhfKoKzfIUkBBy6JpHIYQieET53D+9fS41zmukcxUwR8lKZWZicPE64QsiNmnSBrirRRLEzflNwBhtPd0wgk+fCoewhoKofhh
# DATA mxnEhcQOzgXaWz07NNdorJHPSaScZtIfD29U0JUvhu2AEpFMY8grTkNuWSgy6uV2ZpToKc/H2/7dJ1Kx49M3HI38GftICZ72ppSe
# DATA jXC8P1Es8PnXPIbSFqKGly+UxRhZjwiidB8Sl+yZkIWxhkQ9NaNbHOHocG3pKP0pdotES3URHDfdwGIaC+X4kexItxe3xyct4L/g
# DATA QcGkikRn74FF3ybIkNViMQaoafNsfV7sUmb9q4LHyPJlKjmQLUDnBioMKQRXgtUA5DjBwSRK6hhQV9GPF1QV/aDHDvgGy+i6kLed
# DATA Yb/PAEvlMu7G2Dbi7eWyYD9EczXEhdSMTtzDHQbSiowE9ZzWVjud6bjdQdvFMmjLaOHobOSSUzWL3tQZcqUZL8BEGG/MWj8J2cbQ
# DATA aGJjxbnvRIzX0+NowGDzHDzW7vUNzaW/MXbrTZNqBpfIuYrTSF4vW3QLZy/kn4nF+wWEv35q0/b5528G5J+EPs1/kBbYVBEG+QHf
# DATA kBe/gSLATApO0egBaYHRqpVRKNrjZW5JjB2GawAQ6pRN51vHaMuJROZ9l2kphDOEOGDXVIt26gBzvV7fyQX+xcVQl+IK/2wsV5sK
# DATA i0peqy43Qe0KKPthk/SI5n2TZcpSmWVSsBgXs9R0zOazRF/t9Pbi/Dfo4A5UlLSMf6m0/MWEG1+4KKbdEdDBh6DSH3Y+SJzLwBEe
# DATA IUwGfIIUv7Zaazv11b3gQ/qxs/7ejvy+ufX21sOHW+9Zkgqh9wuxcTwdARSOxCc5HMPpxXFsRax8B/xkY3PPxD7JxkJJ4qHINAD6
# DATA jdbGg01Xafuj6PRgKMSjDdnSQjEbkmWuVvkRWoxRYcP37GMpTJMxZqAAE6dNcbEA/5T4CgCrtOo/ztBMJ2RBDUj28haGxGBmgMWE
# DATA SohBAUf8h+Gsb6bzv28QDeHiHzDihnilXxsV2mYPczkZho/57BkZYDd+k4NZqzI6mLYLDOb9J1Sr/SJVh+bpoJQowj83GwMlqim3
# DATA j8AV8VsyAWTq/5eX7t67c9vV/7++dB3//518Xn1FHbwhA/nodHI8HNxeuHHjxkNO3Q6ZgIhKpJNaBdYJp3qnNO6Y4QDh4CCvwXg4
# DATA PTpGiVBJzbkNA8ftGAwC6udJu0OWAgB+QT0GbDl0E/S+gMyyAzHB8eQdwRr7VwEvIERI9R1crSZUbbrxAXiGZW3AyqbjvqirMqbW
# DATA yTq5sSW4DRvHgmoA8R6jFu3wgNjE3juMeb5A2cnRoM72+ha6+gtJzsiRsLD2cANOTDjnfZhgUrlICSNcWNva3BOCWH0HsLb2drYe
# DATA 4uO2GALK1PGwHy7s1nfe3Vir22cwBqlDilFqxIXHmxt7rZ2trT0t2/icxRa2H+9ACg9IRJpSZvnJsqh5b/VBfRdDpFCLwdldusOn
# DATA A1TkYKQUJZlkGFrKehFyas9TfgGcOXoDMZUMWts7lHc6gpwH4oXiwqPVH7cebj1o3X9/D6s0wuaV2pZSSI2HR2KsY86OM5YzLQgK
# DATA MBQRzb4URE90eIxYFdsQPhkfBwdgYhPrSIzDiJ6JS5zdQ8qlUoyO8ZjcfhowGcpIcFhjdH4jiquBUrPVg4yPeIGVUXTkthNsWHlU
# DATA 0cMFlo9CzOYZX2S1iZFOkLUz7MIh6pNZzGUjpP5BP5SmsDHKO4pkIDRPtCgFx0Qn9eEcWjTrhCMPR8yom9TcPEa6SWb3ebBT3921
# DATA xW6nw5QjRc4rqhRkv5ycm4MhqMUwAhT+KXjO37IYa4S11YAlH0A+3xxO3gZycKLJjAKehzhK6J9DmTXwL6pTo+4qYHyLFsGJGikJ
# DATA kNQRJJ2hXGIDSl6skye9IeriZAUNLr2p0AvgJcEsxJKKMA0N8CBBqLHUhgBwIHk1CYIF86H2hYKF91TIl7FCKqA5rYAB+VkBa4II
# DATA WuuqbFQx2fuG0YtmQz4Irk8n7WeFpRJORdntix6ZZjFRZIU4C7WlxiNqv1YTpdKLuIxxDsEpDUIU9p8tLZX3ny0f7j97/VB8+f5h
# DATA k1Om4bNFcQZdWWou2J3giYF2FzxXbwWN52FbzyOWBDD6xEToQfEb/541i43yyp2qWwdnIVylLPOioAVf5j7Macjv+HxaqRSXu5F/
# DATA V9VhOEleYDvG43MJTa0/1at3vcxeoA7PMxaqfcJQZwrTw0p6UxXT2+hf6Ui24rpDxc56UtqLUT/iaCs9YKNjhEln709+JOQBhl2e
# DATA EnSrhtisN8lVE1ZuyDYAvuGZLJ43WdE1UV3sZo5FHYFcfrBJc5HWonT99wCrlZi64Nz6bTyty8s0bg0ct2rTm6ZRDwG6oxR4ucfT
# DATA k4IqtIEFNjPLFsyhMJNHFJOpRtE5QzWiFixVvS4f7lxxJrA+mhTB8qJ85rq9eNRvnwZtjKhrQ26G4MZSwGADNyqu/0E2yRpegYlU
# DATA tkJUNUhZbx4JApUbyQaMFeRtQrK+FSzLG2ti6IHv9KNBgcbVl8EDSXd3ghk1rGc5cR2TPx6wsQo3rVM07hB/W15a8rxDBECNu4nP
# DATA LJq1uE2KjW3RWDL6MqXfkMyy6mehTqFRvz2KIcUJzpZ4yaLKglHPoSCH+JgqInnoKRChtyW4fRUTPYCI8BNoyI6kLqNeecnc7pNb
# DATA yplg552+IAVLHjKcLKWyWBALMX6J8NEfHjHTZ08H3nMhZyqkKvJk5JRcBVNeJHNC5o2u3Big471C8BLF6VJyJGObL/0ay4BmuhkV
# DATA fn/Y9atX39vZ2nz4vtSpWsrW+o/XHmYqWxMIBUoUAz6ZzJJZdRmreh6CcqHxcEqwos/cqdKTVyG4Ihl2qS5bCUbJ71ffoeBxD+CA
# DATA fMZKoJuGiiBGpNOHFMaHXdcPyuBSWrV62OW4/iRdtpC6C3QA4rMVxHlMdBAoH45I2imEDZARKK/eZHyIO3j42vvl107Kr3X3Xnun
# DATA +tqj6mu7fxuSa1/l6IT2eBQjmuiVQOcQSJkFv6gq8pIIVURtOJ0clt+AaFToeVwL2c1DyiDcJul5lOwWozExpUXG+rSJJhdVrm5v
# DATA 1zfXXVJMdbBSww0aVWpp1XWATxn/kCGoyTYkccWVchryaCnPDrpZzFuyOIFDmCQg7sGRKZvCDCZGeeckulWClcllkTrEODipnJAZ
# DATA 4Hc7UrxA4JbFZ5lfZQ+NKc7SCEmlidE7dHfTFp8r4uzWORw0Ko83V98Vw7B6/2E9TGXBsi3JqZll+tpZN1eBpHv9exMx7fM5Go4l
# DATA rAgGPdmzfCJ4AEMgod8gYGbQcx6/QccJpbLb2tjdqT8oyEIk1kZqFEuOUdQngOmg06aDhlk+Q31Yii3bKEetj6PoAynQJN4v2+87
# DATA XQT1VE2WA6eNgv20h0ZTDTjZPaZgYHxRYTjIfpslQXvEv2BMnqDTW+EAeXZjhQ4s6olGFR4bC6mty4+AAEwPges3l8PgYemsPqM1
# DATA 0aDLJxkYZMg2WxiHZfgAowZEg6B5k0Hpgx/V38dbIXme63E+iI56g0FKQffrDzY2cxcF6AXUJtjyEdBDlw7KN7xJnhZCLviBviuv
# DATA OfTKAxU2durrq2t79fXAaEMT92DxRIPLBWynIqsvxPFH8KhYY1pZa57vSkCo5DnWMmjR6bVBeUzk8XteBYA6Ppm5l2vBc1kjZe4s
# DATA Kc7IeVnlT0+qPRZzKAuhwVPlJXnoB60yVIW5E+XNylF/eFAIb0qlRqN67w7oi/Ah9ZS35lhIKIm3b69o6DCqEsRPrjxDm4AgLrYq
# DATA Ad9JsDrDzIrv0JHHEONxW/fwO2O8wY2EzBpYRMN4vVksXvlBGcZC70GGNN6LsobEuyH5EiZfant6mS0qbddJ3a8ytiHG55j0BtNo
# DATA wRPoYqSwTuf/OdmneToitFSkzQowZzgXCW73d/vxzcJb1egZGMf241vFtwoMCdNqGugxzZtF8WANHq7cLH7PzloNxprKo2LVr/PR
# DATA nJW4z4dAJ08FqX+IfOVDlvI+1IGRHwLG0lsfRKcfwpYJSjKIWf4wbvcnH3ZjhA6AzjSWm1jzRsooyyVGD680DY83TNG9f2M/DIve
# DATA V0XDQSGCJRSDv64Fd6qpAUoOT6V33DWVECQTC4aKQRSRIWgzCs+p/Yj+hN/gFnN3D18gNoAbkNP0M8SMrImrJYn0Qid6Yy3SfgN/
# DATA lE891VUyNqGmjEHhbVyq8Atv9U6KhfZ0ciyW+E9RlSgIpVGtNYm4DgQBROMPxUT2OkWgsf1dwKQZh/vLRtnmpurWEHIdorDGDcGz
# DATA 3to/sIhTXN+tr+3U9z7cXt3dfW9rZ/1DTPfyIW+brbfEvvmheGC9vrm3sfrww9XtDbq2+njvna2djb9dhbRIRbdQrkx1ptj4u/3x
# DATA /qB5Kwzn68BsoaKxH+/vNm++JWqdJcp8+L1iWEoVDrKasX8Qnf6N0UkTAirt90Fo00BW+QWA5RGvN/mvKONWpdy8WV1chKGLF39Y
# DATA bd6q0rfmrR8mxvCH2a1/tnyw32gsld9q3mwE5UXx7w/L/6e0FiXek5BeneP2uN2BAGsE5lG/xHrCJ0FBal6E+IhJCHKbYFL6bVxM
# DATA t1cC8nG0brxSC5ZXXs8SWZVAt87HxYBzdsYU9d2OJ4TkXgn2jiOlsLVUd6SpBM8RwmpHt4oKwPCxPGhrqeXJTxyF5VfK3Dsh3TC8
# DATA AZAjsrFwSX4/48NtHxB7Jy3liNJiP5WCtsDvkBE8OJlOwPs4eIivIAZ9Cdo5EOxogg0G7wlyEhA/2xMCng8m7SPD9D4axj0+Kuto
# DATA TxJ5duqPNlfXIOXUTn17a3djb2vnfcoLPJmctAeLCvWmrJrr2s9SsdEEnS86v4E2VXPyGcV36g/rq7t1Fe0pzXrstFLQiqdQJmIS
# DATA O13lSEgl0wNwqV3EGhef64rPFqVn0CLNxVvKraOFrhu1566X/pnhBE84ZXHtebjagX0I1CLgwAEBKYCP+mTQ5epvoURbgsztotzy
# DATA GhsIqyCQlztwLfTE6IaPBRWWV484L7aeAvMcEZ7Rm4bjJ3vvFJSTh5EyA4SwcRSPhoM4SpxA+TrJRCt377EnCRwx1VzD9iceB6u4
# DATA fuJSE4gjb6OZQMEmURnbsMqtC6iXl6EYsRSwj1gMo3q0j1CppSm54NQqnuCtn31FHDJ/st8VPF3+A3yyfeREa47tOrvj9iHYWnox
# DATA loepNRMPjcSOLlNTW09epuOc1wH6Al7oVtgXX2OGJJ8k8aaaMhOmQOQfFWtQxJaLf4tvieExS57RiXfrO7tCalDKtzGeuydTwboL
# DATA J+0RIKpyeRL0HDJ5aZSkwWkBXgI6Xb7z+p03bt+78zpZMuCq2ImwyMu0hceOmnQrKCyVimIdFO4EZVwdVK4Om7XcaaqZFhv/scvr
# DATA 042a8HEKoDBr/DhAGJczYOfetVYx4kpLVN1cw7C7B4kImapY/jdWr4XI7yea/IvXrIsHHMvgYWVPirkoFZTSyM8fP95Y51dRvMCv
# DATA OVfWf3tc391Lb1csLo1MN5SWjJg/EbuO/MVJbhUUcHWG9xs7QHicwBYM3G3x2zaRiT5n6Z7yK8Qfb+6uvl1vba/uvRNaLcpn15QP
# DATA J6yaSa8+PWaKkvRgGdCsdA21xy4aln4+HRDLIBJVVAnVVK4l06hIfW8sNR2lHwWLolnOTA+u3igSX1/d3m7RUQrFah/GF3g61wLq
# DATA CcNnmfokpaix+maEUIAewla5/p2utQZHiENA+Hx+786Z1DSwhiHZJakIQJhcygNkAMgyG6GnQe96eyWTiB5t7O5ubD6QA8C7Mmgp
# DATA APP1pN2pDKKnXJyC/y0F7HVbku7Xlfi4LSQPlMa6vSMQ/Yoe37F0ui8J8Z2UrlWq/sxB8ZYFAU0VzIVbTOQx4BkypL7YRBBkF2OF
# DATA DN6QgIPgHoih2nrmwHkFUcfYkV1wEsYELIRPhv3pSQSOwA3LRVB5RzbwdVJF4TdI3kQl9g69ypWCsQTwSWbOlMcJLkgZCUET0fUr
# DATA 4YANLCZv6UqBknTjlo2VG3k1LAqpZKVZbBqaHrUMxeydjuDgFR70BibEIwHCMbMpasDHarJKdq9uQZyAuA+s6mzB571gehnAVtGQ
# DATA DWn6ojcteueqWo+2Hm/uQcVvP9xY2/MkQ+PiHcMdzp7Ue8lafZRuby0SEdioQA4J6t1NL2mVnyItgXrKi7CC2KevSnIp+LSji6CY
# DATA lV4X4QjYybKK5tx58z7x1HHCcFlIEKImln+eJQFfAXA36rZ4I8WNoTs9GcUFaY8upqJacMB2YQbmKygJxBEfCBtyFQcF4i+oN5Bu
# DATA nRLdwsXCdQApkoC3cQ8UEybGrQqA4eCXoHwfTe9G1yi6wtcvdAShiFh8yRwduIU6jkSjALwDqh4OyuyZsD/gawhLa8Px5se68JGu
# DATA jrxYDDhgo8TB5+7UJlJHamyBJFRGifAjDBEk+3WFoRGWy4PhU/GFWzN3SWMaqdQS5KEAAVKEBAs6+ckpC4yG5GJogAAAFzDP+sCx
# DATA TlXeU8ELcVN7U9IdxHS2u8EEsGNoW43aYsvG4VY6oFQRUyUeSN84M9IQWKKmlE1fSsCU2JpUl4dR6bgMLT2aYK+Zgpm8xiMu9oHI
# DATA lBuzxDVu2O2V4Ac1WwCqBXeWvn9PYZYfa5sC60YJx3h/jBA7qA8C9/ywWfwzkptkyoakjKR8NFEjVVUx2a1WT6zYVks0oX9ItmUz
# DATA YllcrKSTnXpEH3H0G+Y5R1WHIhfWlXSEN84RZpnuvmcU1n4ScbsTqglrWLLK43ed+AQdsk760m6yzWjQrrmtdi3unE/e8XbvydAu
# DATA hp4FIQC8tCnCiQ3/gbKb01OCtcrW+OEnLMLb3NprbWyKg/hD8AbTVUs1EZXcCPm3B6Yj8YQeFnDoYoKRakpwAzDPw7PjxRTuHDjT
# DATA +zJOyQMmDixRTsIHIDNG7Ao8naR9IJDTIvW3bsiWGJIwA5Q4qd8YcTBQiiIuVIe9lTuQfgQez+e65Vd3uIOautoKIVSF/cOpccNc
# DATA /IPPQ/FtT4DTsOxZYDq23BDVIjV8ETVdoy9LcqlrIE8ncrbSx8QRRrFFy+8aEuKQYwEU4TgyuU4e8AGwuHxzA0U3hLiOIV3+GeJZ
# DATA EmXacUAY5ijGbBrhAUwGPNIBz4g/Csr6XTOQYAkUj6+vLKXEqcA7HPeGNdZk/CT7YtQEhe7Vd3Yeb+9ZnEk1GXsmSiHYcSFBVVU7
# DATA ACncTCxgEp7oipnUgLurzh1oDzsC1UzoAIzPDpD0N00FTFnGxREHp9CcnxnbVTK8mplo57g9SHJP1BkjASCyB5kQQGHc7hAmjpfD
# DATA yJuoMzUYZ1owV5Zct70ODgL3H+++n/D/PPUFUpH3cLKbFUC8PBbiW++nkbkCqd9F32T4SlnHP2kunekdMVydyaeTfJTNRd8iZ0Oa
# DATA DuLMipbUJjfvzqZDVVVwsTxfSJQl48ghZPajcbsb5djb0zk8MhwvpxJdQyWEOf7UUSFRDJ+2ur0YccssqKVERyCEULYT2QVUSKR1
# DATA 0h6I4rpk80JindmP7dUH9dajjQc76GKC3dnYsXhC6hqAnykrgG59q/TP3uS5d87Zi8dQB/piuFPic5J7by1j7/W+rFkmbtzqZ7pX
# DATA 19wih8MgZP2zO3aJDcsuwNm1fpCxa801//l3DOXI5spftFFAQB2F2et5qJqsx5jcqha2tb5Oj4oZi2iMiat3s9ekJ2Lbya+RSrEp
# DATA qhTCYsxEKmSdWhlh3gAM0AAwNKE5jiwp26+FFO8pEEOt2qIC1Q1GX3rUfgZKMKABeMBVz+FL90H5g0q51PoYpA52FS32lVg6hUxZ
# DATA 0Zjrhwu9bigZrbgEooPaTyztkuXo4SO2wiWxqizCmyGYiePizl5LRRCxvFRLhjot+N091c6SU1T3PDgOy3zyKTef3753ts8P+qK6
# DATA 5iDhlCVuddgJNJHBUABQawsLMMmWrHBJAeHKT4RzseZLb2LOplyszjhgJrexPGdHMvonQAxAP8JML00EtS6De6CjlpIxbYWcVFp0
# DATA C2x1xhFHP6FEMptZUnQeIqHogD9jvUBuG3ZDzLcgktRttwtYip8FNNQxqMmoTuJ30SOQpEYY4qKRa7dmDp/euRTctzGFhqhR9B/7
# DATA rlh0VaOv5Vc5BrotTZ8cciUS70tJvld+jngp8c23eSgx7GV4MjlGeSJcVdp4AmxtrD3c0H1Lpl+lHVeqKhHXBnxCw2bGbKI/BBdM
# DATA c5lWLq5JU7mgvjf9O6EjG92kpC9+meAUHApggLq9Qc14c73+7ubjhw/xDsgFcv1Rvin10ydCvL68tOSXwTOW9drWo+2H9T3c+e2l
# DATA nY8eNLSMlCd0pvQ546guJ+H0Dk0m6CcnDpAnmIDZQyTD5cV3KYJcSrDC9b61Xef17hU4mDMZoB5NDx5QjjVmWVumCX1mplrdj/3j
# DATA OWilgIygbvDekpu4BvMBtEi7yf0kdb29fpLA6wmdO4tTdiH20LQxqWFthrG3FzM6un1YgSY09Uq6WzQyJiE4j1fpBjUmCQ7webpC
# DATA DAroVKABevpRW7QQ4MwOxsOnMSQnZq0FQM8ABUyi/mnFzy3T1CGpB/70m7msLOmCm0UeHkuMGC5j6quZbiTWKmLYevZOyaFFBm2+
# DATA XDY1g1CL2XVil9GKaO9OyTxO0/GYIw/hHW0WnDNEtJhWrFeXfPMm57wM209E59HNoapeYtdydq5RTdJuN/xg8iCrcM3EQy4ImyFj
# DATA 0aCcmWa/jjz3QLIpN1SODMwPE9RGdmZM5NhqFXqDQeQLysXrGCfKcAfkKi0drV0bLuOAImB5KQlCbgHmuCA5MKC3PHKLV3R3EbZ1
# DATA Ox2cbVFbATGlYGxIuDDub94vZmrFvAK7zEMGFQtRa2MrRctkj1/m7mYNs0V1nkYlTzc8l8/QZwDLKgU3W/4AV13V3C3m+h/i+dLa
# DATA 0JSWXvo6JM/edKeFrvwl4ySuYynQ0aSUejS/vNY5Re0yi736DdmzdLmWhuKl9JmXtLRnNTC1cbPQBS/VAeXYRLMO7jxytl2Gna8q
# DATA cJ/YrL9X33EqejXYGkQKUxcFjZ8MRUfbfeDH8fTwsNfpoWMXxPXJGEUI0QKtA4xKWxzgjnsxgtokQtFNoC6T4zG6gsKjlDAL1fw8
# DATA jIndgulqgAuUgXJZrJbxCpfeTA0Bf3lkr2yEr5xnhpRyM5TuyvOVDkw+Rbp0fdXadteflVmPv0+XUsSnSiLfjfo9TdWdUMn7HWBK
# DATA qWr4mTr770Y1b2rl/1xU8Llk3KtUyM9wXoKAc+uhudTwmQR8Vcp3Q+9+GY27q7dO29Ff2u8sFzZ5hs66Nzgc+jTzHFaaBReuI5EI
# DATA ASh3GfHxnHpuuG+aEHza9RkkV7wSxTm2grXns0n4ihXnLb+N3lBrEpUdVXOq41DTpFXsPGRRl5gvq9WxNfauhG5gQPo1Y6T9+zdF
# DATA qblZow0Qga2tPY7HsbiofoIFsb/Zum/tkyYOAQYxtzY2395qvS0WOJcHlF1MjSfxFFDf3Nt53ywBCdtx4HKmifZ0mCSdw2FhrvO/
# DATA vT7tHAwG8emem7kizv9NJ+6h3D6fXvwC83J9BD8tD4aUc5FMCVjLgJnIpXgm5bYQAKB9ZRmW7ujKVeFNjCisQVRhnpCfmRprpGVW
# DATA V+N33177/TRVtQYZ0KZEpJ+Up9EzvathAhrEC9QC8SMhKXdoet1fOJjnSNF6eONdmZhGT9Nz9fWsyoltnssCz1SIh3iF7/kX8Nn+
# DATA 4IYKAUhvhy+rtLExJToU/EAfhbz1Fudy9ZELEw5IO/XV9ffDeZoy17HsEsczy8GeqUBNjmaVr9T07F3S0ckEafDUjmwqEWUDQoG6
# DATA M+tkdOnqXw3uk1YZ6qMUu4iLf9I+heMWZlxqB4MIcONHlCVG51mqLMzUzip65gGt+elKqmjkU5IMlLCLxaWzwW+JO/+zZsZWjjXI
# DATA KleFXJ2QZ+7z868ufhnQTipbTelg8vFdfYI5aAvJqmRsXYYVUwI8+rmxaRz8rthyKj27yxWWkH/a5yJoxuZoPdrYfbS6t/ZO+DKz
# DATA zImVYJL/9fw3yWypv8dMqZBO7+eUQjCcMakzj2t5TJ6zRD3H7Jot5PmLTtX5UL2ebCdJp5/sVETFmcW72XOc/A9GGh3XYXN2Op1s
# DATA /wK/ZcBONAIhcWaOIm+rz1LE5UsYdjK1Ud+qEfxVREnjowdhyEAQYYAa9m5wcEoxpqNhbzCpBNtiECCQONhGRcviIJrAIdtTKisb
# DATA IDp1WMLzjagj6AxHkNdMKTq7vfbRYBhPeh1QYU6GtL90ZFr0S5nsU+zxLRPCPr8a1FgOM01fl+ZFCfIn32aumXA49KaUK7w+had9
# DATA ncrYZNKyhauk5wQto+KaJgUD8Hff392rP2ptr679CDKmSM8mcRDcfrwXZvXUmzfVWANruPNs28tg0CUCcIz0r9/NqgnHf1bGVmOb
# DATA kglb+dTrVVhdSr3HA+cGvDmJ0C/nH5JLgoLjlFS8n/RiMQhHNvhPQqWU+rTKATPoPdtF/MWCmeOysndMKRGPHvWebQxKVgLMCr6E
# DATA vIpelekBEBigNcFXY1M5A9pAsPbwinNdXMRuMKBo8FLQ7nZ5vcfTkWgVRoKoF4uedwC9hU+nhbsJm6SnbAUfJdpewJh7bgsNCecP
# DATA LfjTihbNvAPEDk9EmaIYVnUmzKvWIiREglH/VMaSiSVQQgwx562DYffUxtXAh9SJ02OPiAbdlsQVLMBTaQ8RmGIhXCMIzTIAYsiM
# DATA mBJQ0aOk9BRgQSyWEGIR0RbCvFU/jAZHEylxgzEL+u36m+Lr+u3Y1/unaJgmEQPLsIb8GCcvjf7MwPhsojLhALR4RrgNeZDnfaZo
# DATA hBUA0bQ9jlqMFoCt4d4yPoIJSkwQCeKf+whIjCcfrKGYbtnFfQ8p787SbRCwpHkrfHtr5/7G+np9MzzLoeKVpwuZjRR8NB/U98jb
# DATA Fu+QmhnyxZIcEWbbw3XDVgDTjMaNfeH8IbI56qd0BDEIPoVwEZTcFNq/mOpnm9UapcWGoskK65TZvNqWHkWpDZXojCntoTebEt5p
# DATA MRsXnPAT4XS48u1FkKWPKVaP6Of0benyw0gEx9G887eGQslfsnbLHZmiYC9F+57I45wt297afdmm9ZEjKwozmFALEjgmOXejmUli
# DATA XB5hS6swT4u37Y3bg/gwGpfrsLlRrCCr3/htQRmVXiyYY2+iVXNLwQ/g1FLQz6DK0gbJvTJiZpxPAwGRZg/3HYT9dNpSzHTHMERY
# DATA KFkiwuH4TBgv9BVwgUC8E4yLZ1yynehJD9ULZ9/1kvURJrb0JYkTF99iu0PxlH+ZVLly995fEFHCjHkwHHRo2LdBm5pTc/w/NKgh
# DATA 29IkMdqKFZKXdLua+cl+5VJ7QyqRk1h4Td7/GcjbVuN+R4Rt0nTCNnMVdJwuU1uHgzvW4QBMd29vPd5cdw8H36pa1GrQ98mDRymA
# DATA YDmZvqWk77kj9qksNZLu0yV0Se48GmPRHbaEPAjwcNYZ07wPPMH/AKlVpGMOTVPSax6eUoiAxisKqg9J2LjuxwJ0XvZZO937+LMw
# DATA O2yZMQV3t9Z+VDep3CzP8hhFjxtT+TSRCihy0SlJNQxhruNDVW+xEuj6numYwIoq/NM6HGKyIEyw2gN/eE6uCXTUaoEU02qFMuvx
# DATA OEZHDrH+8HtldXw0BRjDbbyjMm2BhbQlZKBOq1U03oT8ZK02v1LQLo7ovLmNGnAGGsZf4nw2HE0WlcumtNx4CzN32s7xEJCNawRy
# DATA jOKhdpp0kA0QJl0GnYqhKEskTHxWhpY0M7sh4yAzHyLlefHNtPv99kHUz7iPZrbsKsAbNL0AVJtm3Gf03ownGJeSG8HBrPws/oGn
# DATA pf4JQlVxM42mPbaxLrnokrvo5lt/BmfxnSnluyG3ElrbCrYacoUAreikCqKiih0Kq+OAFtLMG/gWmTfwqxgw/oazw99xJvg7jrpE
# DATA R/fXSxRk4kwC8L5bFQc/4Xceaf7Fo5pdSYI6LUg3G8LVrTpXBbwidLGIranLKlbQYVUOW3Zh5hrLKFHjT+BF/Nnr6rnxodKTXtot
# DATA qrjwV9ef68/15/pz/bn+XH+uP9ef68/15/pz/bn+XH+uP9ef68/15/pz/bn+XH+uP9ef68/15/pz/bn+XH+uP9ef68/15/rj+/z/
# DATA VOub3wB4DwA=
# END_REMNACUST_HELPERS_V1
REMNACUST_INSTALLER_PAYLOAD_V1
if [[ $EUID == 0 ]]; then
    bash "$directory/installer.sh" "$@"
else
    sudo bash "$directory/installer.sh" "$@"
fi
