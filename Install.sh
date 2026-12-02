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
HELPER_BUNDLE_SHA256='5a03fd2907cfba6d6eca6320f396b28a6c247105b6db635fd1bc8b65e205e880'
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
# DATA H4sIAAAAAAAC/+y9a3MjyXUgqs/1K2oohQHMgGgAxINkixpz2OwZWmyyTbJnNObQ2EJVgSw1gIKrALKpNiNsa/feG+GN61+w9xH3
# DATA D8he61rrtaS/0P2P9rzyVSiQ7JE1jl2rbQ0BVFbmyZMnzztPHh7s7R+d7n/v9/mvCf96nQ79hX/u31az3Wr31G/ye6/f7XzPb37v
# DATA O/i3yOdBBkN+79/nv8+PXvm7z5/vnxz7n+8f7Z/sHvovX312eLDnHzJleF/GWZ6kU3+j7m/5fxJMF0F267eb7a7n7aWz2yy5vJr7
# DATA 1b0a/eafxJNpcBNcx/4Pr+bzWb795MllMr9aDBthOnmSqac/8vav4+w2ncZ+kvuzOJsk83kc+fPUD6FTP5hGfpTk8ywZLuaxD22H
# DATA wTyZ4MMkzr105M+v4MVxEsbTPPajNFxM4um87kNzP7wKppfJ9NJP5tj7NJ37wXic3sRRw/N8+fcyi4PJcBx73tlV7BMaRqM4S/3P
# DATA 42mcBWP/5WII3fuHMgR0FPijLI7rBOE4Hs318KM08/J0NL8JsphAT+dXcea/TqZR7gOsN2n2Oq/7+SwOk1ESAjC3fhTnyeWUpwyd
# DATA LLLYC9MUMAHzBGzfANJgjjEMNpkspsn81k+m/EMAI0Kn03iO/fp5nAF6fDV+gyckoOUImz9J87lfAuAsC8I5wsMQ+vhUweUBXPPg
# DATA NTS/CW7923SR0eyjdIIQ51eqJ0J2TJBRJw3f/+wWoJ7OsyCf1z18sRylPF4yncfTiPFwCbQVwPe4OJ63NB7gEKkCKZNQHMBk0sss
# DATA mKyvQ0cTBBxxiiQARBck0Aq7M8uEeMFOknnuLwCHOSDuq6sYMB/jQgWvsVd8RSOujo/w1SwGQsmQwGAoAbKOZObNMpgaYOD4gUnb
# DATA i29gnV8Fc5y5d4X7BzFqYdzaDbwJluDzq4Kf7JJJEnqY+MkIuwR6yq9qdT0EzCGMk2t8eZGF2GUERJUBcU39y3hOO4de9G5gQeCr
# DATA 9Sq2sVZdDw+vAyJ9gC1k6LCTKdDpjUdwygLBRkA4dXevp+mN7jdKsc8cewb84po8i6/jMe6LnF/BIe6jKRhlHodzpiBiTrnHm+kG
# DATA yHYeA0vyq62aH+Sw6HPay8zC0qkzHYay2q7BTGC5PYSQeI5iCDdXSXjlXwIScwJ/HF8COMTKcmKYwsvq1tJ50OcT2pBRMrp1xoOp
# DATA 7sJeho0TIYMdwvRGgEBAYwTkNo2Q3JBeiVYrmjISRouXTGDi1zEywRxIKsKNBe3ncTYNmIHqrYKjylrUcZXh+62n6OEmAdqcAW+M
# DATA cCTgpwDRBMj+OkjGAbBL2jfMPSJrZVIvmYZpNkuBfeEGeBFMb+0GS7SK/7uKgww2P2wDQIsXQweLLLiEr0NGTRbni/EcJ25xRuj8
# DATA C2DlMKF6gSOavQ2QR7ieLovM67yA3C0g6dYfwax4nXCOw3Qxb2hxsEIOsKxCHL+mJeG1TGBAwTFNZhzPCXDCNXcQhLAtctwU2Eax
# DATA bSRNGNbHCQFk4zjIWXLlnr0156nVVeMDZJbmNI7wgfVimUPEQ4jMF0DNiElCU2ymZYPB1JAbcvAEMC2lYHkOkOX+xSIBPNMzXjok
# DATA G2TTBbEFkCDhJpFiJhY7GrmAKPxmi+lUcJspzHi0LfgVYBLcOcByhm2AZIGSZRkWLD2X160O6+IF0gxwxOuVIM1zd3XZ7MtrKkhg
# DATA 4L37gMddPvXTcQRTFxEN+gSsCcoCaH//eiJl0cj5Fe8Sbg6CKcgdmQJwpZMZtvPzZAJLlfmXaTDOCSNAFUkOMwXI4G1gGAYSUpU0
# DATA omUOCqaXh6xeyferIPeYYHEDI5tf/aIwS7V34DUaEVdxAcIfRZXR5oS8gQmFCUoCeCln0Q+8MZkTG0MuhMwVerD4q9p9jPWQNalR
# DATA irofdrp/8uLU3z165u8dHz07ODs4Pjr1vGbDfwacdsodQ7O1M4vLr7GwpyVWs9tQ83twA2JvWkdeA3acg7iPA4Bfi531cQLifxzc
# DATA iHgLZjPanwUV0lMqJO5SWOw8niSIjkWIG2sS5K8F9BgUW2LtNuTIjPWIxMVpCwq+I14DYo6egtz39wMYSpqw+htFsKVptXN/DUTe
# DATA GrRakxfifI1Qv4arBioAiKE1YrFDlERRAjt8AfNHJSHNLoNp8rNAIfws9ddYIEIXDBkjSRkDowwEHaprUTAjVR6/zEB2qIXAdzyU
# DATA d8DQ8yviEcSAWHQoAW9Ec12wCxhnCSLMHPnC1IvfgFZM7zEDseQQAQeokB0bCODWBl8TmDyQbeMEGTy+gsDzp7VhwMJpjQa2W5EG
# DATA sBaCFM+gBf6yJoiIEwEXRNtUjygLbXVOfXuiyMhjQTAw2VlwCcJ5GccREQgpXGx2gIhisSDCybMxd5MuxhErraj1RMDmwzmQLECh
# DATA tJcEvo4TpS3AwoxwJUg3EVJDKof9iS3M+sAmqPvxmzCGRY7fxOFiLjYc7moPGRpoUEg+oj6x+AWV+zpgpRjX66XME4kAVJLxAtii
# DATA 5hSewymqNNnUyGCbbYCurCS8Vn1E1DDvZ/0QBSfqDqC6gMFDWjktFdpV18BSUFbmYDeMx7IOgKHruEjouD9xpyPtzKwJEEeIpzi4
# DATA dOwh2WOvynBIM63Ks1mAylcsdhWZd8qYDEh1hD6zdHF5BfxfY1REMq83yAAfTLdpPopFYrMSK4Y0ww94YUmmR7mOuXv6YRSADAdc
# DATA z8bBLbCK3RlOKktwmQ5JSz5KwewElqHUh/jNHImD5ktWgyxcwONNkZ8QvqGjSTKFb0Bi1wlJZ28UB3NtPqFqr0eG3R1YYxtSm9L4
# DATA WsX35rBALNgFR8Fc1AuaNsjXDA3TW5I7iuP4VSFWoQt7EvJCIvaeqDiRssAUW82JRTJOqQ/q17BjJUgY0iswlFAOJSBqeVl85Qgx
# DATA bPtghHaftQ4gR3OyCgIYNieeSZNElS0g6QLrPCNmbORL4MFuXdTZrGaMw8KgOcnMhXqaxPE85/HDDJ5mrOC0Gv4pq3F7oAmJNF+z
# DATA NLs1Nr4dNsQCH+1q4GzweOLwdnJi8Ha0Nyltg2SOYuh4+NOYuDZ2b3bVNJ2ui1qmOg0sZns6D5BhRf6BQpd52UIh70Nmwgk9A5sw
# DATA CZNg7OWqhwiVCNbKAtyS6SXIOFSfpUHuD9MI9lG6bLfogXKlpTMOEPu43cMFKnBisk0QCWOwvhdgKqHOGosBmJPtBvuCrJ9gkkI7
# DATA ywLDSRM/FbaiulDrc3qb4/oeJsMsQEa2xtJQOLFRGmRvapEhstTTspRaIQmB0peOY6H4alBD1MnbkULBFBYF+IGsDXC38HVwyYz9
# DATA RfBTQMEeMKl0ql17rEcKLzIqAAxAzT2rOe3tYY2Vd6DyKetVzE6VGaABFn8bIHJpXNzyQGagT7MIC/xlsqHlYuBAg9BtRQ7lS0JE
# DATA GRAkP4zJg3gAat711gpQrAnR4FZLYdA3AJcQKmwMbIqaGTAcQGaoXvKqr8H8j8fI2KcRMI+c1phRA6ooSDmFA2UdirGGK8CNvWqC
# DATA ZHBbQynME2SG7VIF2GR5nTURHD4ZxxnTIdt3oKcaFyG3gz1ktizvNWAAc/Me9ombW+hzLwXWkM9S9oQwg3EYSeL2SCQlKBqPvaJx
# DATA OY1j5XQk1X0eI4Zhs47HQjojhtLMlJhzjcAis9YajBxaqe3W4YkyuRM2gUPO5uQpId9oOoZmKdp0WlNwPBtzUMtiJnO141S3ldwr
# DATA blZCKU9kvD5bZDPseZ6mrHDLA7RpjRsHnaHKI6coV7lOLCUTsAoUgchkk9sFGfekZ152NyVDC7N6juT5JsBNUffL1tHTAt9SH7RR
# DATA 5o+SMelReRqiHI94s8pq8kNxdwra2b8YF7cWe60jEF6CNg4z3E6DCftFvHEyfY08ezHUqFG6gNb9V3rxxelR95QQHaLPfp5MUPeI
# DATA gnmgvCRimJIJy6QwAgsVLKX5TRxPGcmeDYPlsQfs5g56eXuUYZVo3KEgreYrT2qWe+h1zWK1CfxgMU8BYJkeW17LIzvDeTzcfZC4
# DATA 27TI8bQTMw8melbthv9ZkANHeqmNDzQWd8H6Y6+uf0mxgqhEXSJiVI+VyoZ+BJQxSx7fl8oXimimkATM4Dpl80RpbkxPcyQ/z/JD
# DATA YPNJPFd+FTV+/AbtmwS11AA0BXRgkD96MR0nkwT7cP3EiqcsW3digoJ5Aro6r4fyf6FNZGxFMkvlO/lPLXBI9rGnV3piX9aU/Iwk
# DATA UFDQwYd8nszBJmDN23RenB+I6Wl6AybwJTu/M0/WBP28QcKBAO0oxn1xHYxZKucGpcNb1/qD5f0aTEpUidG2qRNaROtn49UBKjcx
# DATA BDBhMfzCirS2W22HEYi7MWpEgayECt0RhDfoZ5IwEfoRgGQojKOgEQW9MLj4aHJNYXmKBMPcF0OUV8G1+CknbKy5uitYD+NFDssw
# DATA ZrsC4CI+rvyhFH1BTgf8MBkzv8V2xv+JzFgcQxadqjANegBvCReeov+8aDDgdtQmHblWkFtlCetkIhcYw56Yf8Sw9LoRZZC0uVpo
# DATA p7gDZGHRPJmqP1nkKORwZWxMwIagBRrGV8F4VJfdTT+xryFBNy17AxGUOm1jmhtNHRBxlQzJhQFopw2jDHn2gnHozKMe9TTiyEwc
# DATA KCcXf3RCPnler6tkxoIH3mxg7FthTVwa0DuTe5hk4WKCej9q9E54GykENXTxecYOhRJzgXmjt9L3T0lBFCepG8V+ip4WEiGtpoeE
# DATA RVEFQDgG3vIguwXwNhrIQTAShu+/4qARG98nvFWfI2p2QT6t7xHA16g+Qp+HtBGPUmfZUHQCcQxRLoNmG2kxjxrSaBSzBwCGu5qm
# DATA 4/QSxQdYkAGFGAx+LLcPbHd/tBiD9B4TxcBkL2VfSHs0fEDparWU0Pnq4OWxxTDmGdj90GcExiuHe9pN/xmgYDKE11tbWz3cTZ7y
# DATA f5OLVRGHItIY3UGMotBBAgyJUlzNQQeHeWMRN3A5ZJ2jrAGiAacq0UBYLrIegOiHCUiO4iAOxnw1mu+6RTg0Y7+K1h6jndkoKKlZ
# DATA mBCpCCMuEYpEvCibUW0FPbS4NVkAslMvD8dBMqGZUIB+LoKKxJdv0hQAwY6z3TapyAZkDRx+jqfIVclgBFaOqrat0JIuUudtTtw0
# DATA yZjGYLdWBJkyM43NpSXzyrEJa9dp+Ga/fqmSSfbYYWakjqxsIdtETUokciV3FBgWKDp+mnA0DREH2yRZTMpZ8zSfgVmfLvIx5bp4
# DATA lpsKfpEYD9J0jF54SYm515n11HsdxzNcLfRe42bl35mxaKXPVZNQ4ZneeuglUQrJtY64RGKnYzApU0q3MJ6+CVQwGUX3ACD4C4Zg
# DATA oYYcfQP0KJ/aUwLjkjYOGGomfrDCxwWtUuWpdv3cehk5BQIHoYQMpKhpKp9R/Bik2kuCqoOntgD2Q4F/2H2zWYrMLjNuQEky4PAS
# DATA qrajGPXfrk1mL5QmJzqw5FGV0JvtvV9SSkW3KLq9tFWdiFbovCTeFeXysulVMYbY0wqBWtROGa1K0CqWwMtI8jOM4Nr2vKBGSir7
# DATA 81Csh4CoW8t1WEqKhGZBkpeIxwbogN0/GFq8xtyTCDMKPG/4rcagDDATpiwzFXgP2JKYKZ/bCm68vlKBxcojT5BAn0u2gnmARo5C
# DATA Ki7W2oqtsQYTC2usZ+KclFZKzB/YWqYtWsufthytkxgf+gKhjc8xehgNaD7N8zhXQdnARLWsl29ABrO3GwPlvLHr9i4riG7NAzxA
# DATA FKEMmC0RU13xA4LUFgZiXEm+FdmSdViWyyCLxhhBR20ZvdtXuB3QYU6OwDgqGh4cgZ+mBfvJxpuyMo1CdhPcsvfQ8qqAmg8mSYLE
# DATA xfLV6lBSpigLK48BWObKwuIjdkpFNf/AEnZXQX5PMAQwQzyHdV4OT3grwyJPERfiB3JET3EU23NM5M52kBrBXzkCS1qONmgvAZko
# DATA pDWTVk4ecnbmadnu6jxMHYxjhSeJikXxDLP6pnMVuHadRJzgA9r1lEM3pOg4CUqOYkJc2e0BABuSv11FLJXThdWDCUY7UApov3kd
# DATA DTs0STFMfJ2OFxPJA8nnKWYd4TMnPKjEtxXunXprweUlki3GURMFqUERTX6eO5lLSkwL5J5yb7IqRYKRs0gAAEfRSZf6r0iqojeM
# DATA YbMjSsQ3ZSLsYpyyyYHhoCmZVmXLRxFz+H81I+NxDIMFp+CZjYccxpb4Jhpp5LvqCCinZ0vCI1AvRAg+h6UplYCuK6PElavlFrMa
# DATA z8itHHgsIr67UnxZAbYJbEOgm3XMcCNuVuqvKgxWVEGYlqaxEYfAYkQQ7umxCg5uEuVgnIDMIL2KgmtXtznpqizN517VeIytpyV0
# DATA WatLkk8wTXTGnFfufEvesF4R+NEiY6+W6pk780LgS+mEI/dEn+QtVel0xGU445MF8b/ZHAPvJkNLesq6Wd0nHs46GEhPEPK4HzDR
# DATA 8DYOMnacWk1yz/IBKfVuxvKGCBmMd8KEpfaxc4cdCwQ+CH0MqWDkQIw9JXdF2Kq0NwszEjukvFPPKLX3eUtZJtuLwMkHDIVoNytd
# DATA fvXy9fYYsf6j17uu4pCkO4PcnaQcaRcvDWyjPJ1KIgcHl9VYaMfYkYMk94ynSSulRDGYZWtS6UQxX0XNqOwupREGqP+J4s86ldCo
# DATA xRlda85eHsmPsBbGpTOEys5SLANMaVUq55aMwVy5bNgFm4ZhkJO+xGYfhqcxJoDGO/5GWpKnvLVWmnZUDjLLPL0ZtK3mydOhUtV6
# DATA Q9ZYVmzcodg6tCV5HQTNHN8grzdoFID+6iVa/rRVmDIY5zVW8Bhbxt/rJkiWL6jYKuz7D25Vgor5kQemFfZGi4x9bLzS7KLVGoyo
# DATA 4L5lQz5ITwVr0kILJVNwsJYgoNDdrITt5Uv0WF9JJp7kxPH21BmYQsZV9qzwfiYehSg23pDbmsf5rcycchvVkuRkeYstecgmLRog
# DATA ydQLgVFa3lSQ+aB/acFuzSwPqMcblWg7Sjiw5q3YACeOQn9jMnFBoc0pVaT81brQOkKoXIH2yRjblnMz0YGVK5ZuIro5UijHYXPH
# DATA LkPNI165CxbkP5vFcbY+T9fxLydC6dQ3hU06C5BM2brm4FhMKRaMp5LYcFm8zPWVZZhczZxxRAxdlkNitzrhmHaBODjEQrW2eSSn
# DATA CFAXJ74PRGK55SywUCNHt73tGkgkJoFT1D6F8k2DJO8EoYF36W041AHdyI0vLDExnYiDDmq0clC2rREglsSkrLl8MWFlnpoog0Jn
# DATA +nhzPPNFc4alIJMUbZ8Y9oydNILZJrbMU41BzgUTkIZ1L0VihedgwUYqmJMbKaUiqDrwS4JzzL2ZMxDko0UDHDY5Zv9hwhwq4/Ae
# DATA apTJVPYVJwuqaTErKU627kXpYjgfLcacn2988bAw6fiasTwKrjnFnjSCgJjj80IOkdYetFihbCUryQjNi7q/5iDKyST25rcz0tdS
# DATA ziAD4tKpNECc4Tjgza9g910jX0VRF3KGLy4O7vMkaGMEdObNJJ0UmnpgBC8UlLxE8Rt0bpN0ImKesYccAKfDLHLyBQHDLBut0pWi
# DATA vQC5WiyrDzLHcfvNA8q88YwsR2EcLVCjZVShh1UPwOAuptQ1yXD8BcaTVD3yzJMWgDRGbj92NsWSvGed4qG5eN7aAeeusBl6QLyJ
# DATA PqsUGXuDWflxE5hUGuV1pIwwjtBdXsccgKs0kwxt/3V8y8hlVpeYvhVrJQRL8gyZ6pwzs3z6IS/xIah8NAdA5D5eydEaOlSWr9a/
# DATA Ygc89LZ4+QJT9eKiMJHgG9joC2QFiylxUFFNnZMbzLA8xSHxRFvKqXuwXBh8YCbArhieF6enUKhvGJMx7UZJkG6GmOqBB7Vg9Q5G
# DATA TmBpusQkbcelYvZibeFgHOiy81JGchiPTTAbtyY7xtLGw3CB1lLu6bAei75ADWXtQsmdGNm+RezS0KXnrCUmd0g+sSXXtIomGUaz
# DATA eL7AQ65Kr/TYaqWkjWqpo9CFMCeVEL6BFvszSbRdofHxvF1vsEIqOeiGsW13enIabdUOwwOvi7k6WmZ8wNqbQn4TL8ETuyzUcK2n
# DATA KYdELd0O3p7TQVUOlqASd2vvrAJFyiEp1p4djFPqmk64sl2UHlGddMhy4+T4RU1Sd2zoLYtn1cSXM9QCr9CF2mF2d8qwRs2QkrBV
# DATA VIXIeTFDlyxnCUhchPar2TIaC5k1EX1iUKiqLoTkLSFH03LyUKcoIrT5EnhKwxcFPorJKXFzFU+XAjTIpOLxSKcUqCBfhHws5qQg
# DATA klPmeJylpamBAJbrJB0jOnhyizGnrCGznqchZveNRAybrLIgzNI8tzuiZIV79gFzhJWrrLRecnrZscDSjcOncOhl7aNQR+o8dUwf
# DATA 8EZnlSW64BfyZVcny3rF1DGxO2l0Zf0BeyZeiCogaCM3CDCgCeQYUcRiisEFCkSjE1BSAcR6Alz1G/6uiWucxeywXLN+M6ECPPSU
# DATA xXb6CVK35AkvuQ91xGV4q3JS+AQBH2mjXLtpzAdcslgJOxOYanjlQMjJMYndSJRGpRBwFEkFEEh1BC7A2RN8lAtzpdjeBlWZj47Y
# DATA Sdq2U8nJS/CUIOWQDfvZls73YF4XGdJBKewee5VVdradPaqjmex+wyey90h9N5EZTzHyVJ3P5b456FOCBVUR4BIVEU7a95ZSJTCB
# DATA jAWPmnb5DFakhrArqSxJBCcRyAF1PngBbHOSSuJI+SAqxhvM5TgOsjdy0WCQm5HmkcO/uoJGBHXKr2XyVSUSk94IGPAeGm1gOaE1
# DATA zhbHjZpgIcO5UTNJcuQk8VaAjxxCmGFd4qvi4SAbyY32uJlnFIZTpQnI41qaBWFGo+ylOS4hnb1QqV+q5EWK54YUt7WJmw+ZSBIY
# DATA 5nQAnCXg6TWkzHhRlY0IMhBd0TFfSjajhVN91+5lEm66Dj3iwMIzScohy1ElImDMCONIdCgkUUqD9iupFN6ycH/ut7rEPFu94thP
# DATA UZ9ER/+JPkZJpkl2rQWVOahiuYA5fKXTPsBCI/QAtWvXfq4VfpNvlykf4FK80pN4pYpoMpo5xIW6RcCGdDJniMMabnGd4QX0oG0q
# DATA R8LCil0mU220GsqETszJUX5WZsKQzabhH+L50ew18UvPwsYNHUHLLS+fdqowAIEuYcLgRzVYAFlMOYvGTgoSf7iwyh9B9V+CCX/g
# DATA 4HeaWRjXtrYCkgeIa5ggN2akYQADiaiQMZaBSYLT4Qw9MSPIXT8BGsKnPHLdNGXzUPQ5wkXO441sCsKg8GTqpIoZyCk7wAY9mHsG
# DATA wbdudgPy2NyZnl9Vp0ILSwU8scY7iSvSkMcAjxIsJiJ2CQxL2y6okagxUD6faSNSj5NgSvvUh2JBsUkp/9pj4VQ6YclqZ/5USMUq
# DATA ZliQpEVHAmhkyJHWxCHu6VRGUkpwxrKn0NZXERedNWpc20okumlsEeWxiYmiZHLCKeJsowSyzcvSbSyxujJzK2DTTqmIoDMuT8Sw
# DATA WpGPjPqYzkihRrFU/0nD5+kOfatD0gfKihDwUQwnn9dW2Cy5XSYSDBm6M7dC1fapT6talRuvppStEqjRzqLs63wBW+xaElZWwW/8
# DATA CQQsq6ZpidtllS5Ps/VIpSaZrtPJdEqWffSmTikUgADCvzgAlsjWrW3Am0FeJ0NPiAmjdSHRk7cUdHCUW9HKd5cSkKy9kxZ3U10p
# DATA QZJqLSFVczDUSvZRepIujYEcbq5UZqO2P/XYWkfytCMNMlmx+EEUALSbDTInkin7DUwWBJ2b0mccTH2gwprJcWMaH8VaDqqvpqDl
# DATA 1Da0X1GhhHkAY7JOOrAxrkfzZDSulnadJmIRUl6Yex5oLuDHdnklu4SH2ul2jJ9YyNyqM7J8dCdmPwi6nwJ4Nrty2FULHRRfWClR
# DATA pGpjRh+XASMjuVSlm4vemnm6VBvHNS1XclFh88mPQ14ANlRrnlYaOUgrnltyeoFhMS7V+5wzQGCzj5Kpi0L3IIo5r4r0GvAR97rJ
# DATA MZLOPekcCxfRtsaNM5JYIbc16AAmRMUJLJ2EPL9YpowPtfaafkRaymgu60AnCIQ8X4AVmhLOnSMzj0KhZ6HQmtHShNQbNI8kzq2Z
# DATA eA/PRCo6JawNjJIM8z+SSawNByPQhMNA1yvpRZ35ZA2zZmwurwiuSZUPFxLyM71q7G7Y2PUkXwLAmWkTl4FC95vhC/hsaXe5zhbt
# DATA eDP7EfGltxc6Z6VOBGpMZEFpRKg0CD0ATRPnsryPWc7a0FBf5DPTY0eSyjC3F9pa/7p1RMv/C9CVyIJMdd0KrBzklCtUkX+jATq5
# DATA uKi/eN5Wg7xzMzpmg3mNompKYO8LPnvlpPir3EE7bBGEXMKhcCYKBCOnfSgg0TLA02h2koh1Rm93GgK3DDghWdfvWE65I087qcMS
# DATA HwhU6AlgUtnxDwSiPQssgQeLCBFr15ShjPtA48g6XozKBEUxnTI4dpot8mfei26ibZnc4OzpwmHBWM4Js8XHBWCsXS9MXE6VlSyC
# DATA W7sLHWa65gsfkWMkLx2DZGITPULElMHB0o7n8jeU7Ipa8a6SdtJAFOdn6Q3QMhYMBSJTqSXwCpVI0vxmxbkgN9rhyFPFnXJLlV22
# DATA EbXRUJejonWtH7AvWFaEC4/QmPmCQwSkazlIdfcBuoSliAqGDNQRHT47mBDGhrfuaRxLXzRVrnan/hr62NA8MlGZNdbs7TiNjgTx
# DATA KHyYkMsu2WWhWN0ykVXcKGOysWLONwVjULWh/C5WNJb7mMTZJdOMXXOKuNqqjcpZ0ZzBq/Kgpv7y7CSlm0M3hGgQFPZckfVaC2wz
# DATA Ds75wNRU3QCzZXBzGi6ucuk5BsLh79sKHmKLIzrpx44TCjyCtQCsOWJDYDGOPPKUGfUKQ5VJuqDUe9awQFUeLxAuOU1XPCuwMnxm
# DATA T0ET6wqYUIHxis8piX1eqDYqh9O0eI9HI0xwKijJYk8jxykxlHIVDZPjcDoeWTgwjkKeTmWvUpudggVi+nn2+Ga3Yj3gLL0NxhK/
# DATA Sq30ND5rZGDxHjy4bvQKPWOsgYC7G1O6mFrdBFoK96zzcT1efcrepO8UjMGDjwt0g2BQ61KZ6p6llktjw6gjE6GoszQClsJZLHWT
# DATA KUhVj4Mxb0TETKY9V3ZpMhzHpCHR2YlWq+G/pLFzVfRsyh7CNFtTSTAFBRF3k/a2Uh582UEYVzBbpdGc6iXqMYxEh65Y2Hiy0xa5
# DATA qYxnkv9VwoCACfvQhlqXf5NTE047U5rFRrjEjpCvOT97IGziyKoOMbady7rjukkfGmMcCwtWiloD64Kik5V69WtdyQcs30aBOmut
# DATA SbkG1W2Kqq0+ruwtJxWPimRBjj8+wyvBqiJK6h56XUT9U5FinupKkCgcRGWoCqqR2vVlh05Lxua97NluU5qQKS5Sl2VMx2um7JhJ
# DATA c1BOUk+WKFensumAFRXfQaSxSy6nJjqV1HEHUBDAkZn7fAjRwGwpXQF5LvSxeKy6l40jrO+kuc06V3BxDGuL4bskuIICUaHwuNQC
# DATA 5UfhSsoG54xw2t28tU0REq6WcI8awqPLtFeRBbqp1ClFzJFm1kF1opWIIt/SmjtFZg/TW+UC8aBpLL4nDoUnc/atyRkqDNSnYqhw
# DATA gVPKBKISD2TFUiizqgufTVXPS5ov1Uo37/B41/E04MOHVKZ8IR57bmFXPqwhk0n9NVrlNUndLjhGONGANQpdnlHqg3Om94rZLs1L
# DATA EYZ91Jr6Xc42KqirWNgDYKbzbmPWt6dLgPKJrJXpobaKoEoXuGm75M73dIVsqg2NuYvq5G704BEcnSceeKZkrx6kcDxAC2aK+LvF
# DATA fdmR4M11iBMdn1b6qToMtWKuMAf0KKYmMdkki2KQ7pKNjBjrVLI9QqkhgiKrzDed7nDJgY3hJLd9LbqCVnVDj1C3eZH3CF60HNan
# DATA kH4kdEJbYmybSNr+Man1WHXvx0ViUeXztP9FoiO6XIxUFkWRoEz9Amn5UpnDShr2llzXUnCTdS7lWWHA+JBc2TlCz32T5Y42Tu3U
# DATA iwSPLoKA4SRq1lRU4NKTDswZM/GvoO7K5DBO4uvYJEXQnsMC1Fm+CDgxitVkmOQ0dkp0olAdu6ltGIDiZWa+Zp1Wt01hstQwi3Oh
# DATA bCtoITZvfclIpqPWFP0r40GkDtj5uXEupmpZSRetluliNyrfVsOmRIWnAxU4V1VzzraMlmznaQmNUAI+g4/SwHFRMyGLcweLRZmz
# DATA IO4QrO6Ro5viyfr4Pamou0W0wEBrWBcjS0iYpNktnQAtK9TG0TcuOQdzszJ5ODO7ruuQ5EVzhXXp3JSYMhUBWCMwhk0hVUjrLCYd
# DATA yE0JXW11WJWOTInXokEsHhtSWY3RiyLJEKcO7VlJjRLh8ySGNES9URI5zZE/8oepexcYQJMAQgJwFtxOKOcoNeECGcGpmyAlU5QP
# DATA VUrV3XJivLCUQqU4e7xi36yT1VURbc2mjXOVuYjyxy3tDeVcrdNxH5t8isyeKmQu8wT31JrDznQiq6TSVDmPLYnlBgixztNc1Qau
# DATA seDAIAPAQcf/ONFyGpUNrTeo5JnnonSo48i54ocUcy3ZvhIoQdhi8ghEXJVACNQwNU8fsnRxgnXthW7rxq/e3vRfBBmsVrvZ7HO2
# DATA z5UubWo59/Q5CSpsli107E6MZyt5hsxhTENMqD6gGJPmpouRdsk41awlfQT4mlaMh7Gbv6gd63b8Uk2TSi212g3/KPVPF6BdUENY
# DATA 62OqLFbxn/M1H6y1FerOsTMikopZflXZg1RWbUEVSzhUYemMBtCayibDFIYoCXVKvBqiLJh2qyqtARJRyOK42ge0+l0dRkCPj81i
# DATA XMGep3KAXx3gypPJYjwPpjEXyuGMuaVKUY4DQJXzUOey0CdBUzeviVhZ8rzbjh4BELh7QAU7ik4hxQ0RteSoM1FudX6Nouik4YIF
# DATA j2U/lOVGio8+yKj1HGu3wlvAWiaWqPcKCZFyPkSuZmKfn0bbMCWtL3UuT3CwpE1uCiWMMty+nCOpMsbcQ1umxk5ro4F3fKUwvyPR
# DATA sQ9MpfGnmGtttM7V16h82xw9wbtJQ/Q0Uog6lk6McBqDVTWcrVt9k46ny2lY1e8zmuDYnEVdLpZO2X80pIzk6TOZZKtZ5ddrdKKD
# DATA HvJFXlb8ZlUxTS3A1DxYuVOebufakdJjpg8fkzYWFKl7upC1PgQfgIzS5bvkVGmgi1roU9xyfZEUaikFhhmxXcd29bl3ib7aB9v1
# DATA xRuedfHGiitSVEKRdR1R5GjenPGhPA7a1/BtCVIbOsWCNNPXIi2xTMlSjExpSs49HJLHXHrPyKobfviMIZsNnimKYsrg2tUvCjdZ
# DATA yJGp8hx1yv6wz2845T8oJ0yfq1wu2KISr81c9aELKlqgi7eQhk7nfu3cKbWnHoEC5Ekd5EmwQvDyl85FV47DDeeK8hTITQodPAdL
# DATA LpKzYoEpu5ZJX3JZl3WzjfjxHnP3ErNzjA0iyuAv1XQEFNjdeYQA9B9IlUIsHDVLskQfx5b0VXNJEWIWgeWsUnwhwmNDeI2VJze0
# DATA 0BBAs6BpTERnA/mWTXXIUlEYoIfLwJJuinSxgPkjeagW0wVWU9Tpgp4+RyDpv8rY0Pni/IJ7ZK8cYV4BYWuy+/HAi/Gns9Ykqtfc
# DATA 7DeChrPniT1ZPsQVVwaJS0cl4ylAPQ1opirTORD4zoVL8yINeYaGlpMqtWXI6Lq17lbi4ZVB8SA5mQzE8CpVITDVF7k5NZheGZgW
# DATA qbMuaYO5tJhAO29u+T4+eBKpu+5GCyzW5BXvknt4L2BPcmyjroupvLmt5OK6cxMI3XC9QZmdRmRFgpSaxXih3tUbysNk1JdDWlql
# DATA 4OuZIGIvxT9n59xSTSjJ3vbsMx9WqXYQqPYblnpaUNLxlLokxKclOVOkj8rddEr606TURZNE4qAzO+SJ7K/b0IcDmKS+kuMByPS+
# DATA 2D/Z9w9O/aNj/6vdk5Pdo7Ov/efHJz488F+eHH9+svui7p8d0/f9n5ztH535L/dPXhycne0/8z/72tt9+fLwYG/3s8N9/3D3K7wX
# DATA 6id7+y/P/K++2D/yj7H7rw5O9/3Ts1184eDI/+rk4Ozg6HPqcO/45dcnB59/ceZ9cXz4bP+Ert96AqPTi/7L3ZOzg/1ThOPLg2f7
# DATA Nkz+2u4pgL3mf3Vw9sXxqzMNvHf8HDr52v/xwdGzur9/QB3t/+Tlyf7pKQAAfR+8AIj34eHB0d7hq2cAS93/DHo4Oj7zDw9gZtDs
# DATA 7LiOqFFtVe8IDPT/Yv9k7wv4uvvZweEB4AvvDHt+cHYEQxDudhnyvVeHuyfey1cnL49P91GYIgqhE0D4ycHpj32YgSD2T1/t6o4A
# DATA u9DHi92jvX0cy5qzB8uE0/W/Pn6F0gLmffjMQQoiat9/tv98f+/s4Mv9OraEYU5fvdgXfJ+eQafe7uGhf7S/B/Dunnztn+6ffHmw
# DATA R3g42X+5e3CCWNo7PjnBXo6PkIR6DT56oANqhyrfHdnFEVLP/pdIG6+ODhELJ/t/+grmiRTiuxSCfe9+frJPSLbowfvqAIDCldNE
# DATA 4TNR1OkVeGCI4msgr2P/xfGzg+e4JEI0e8dHX+5/ferZGAEcG3Ld/ewYkfIZAHJA8AAEiCFcs2e7L3Y/3z+1qALH9OTS47p/+nJ/
# DATA 7wA/wHOgRVj8Q0bT0SnMFZcVfpBO/F1YX+wBCZPX0HsFmwCJ70gRDYyNv9nAVs3YywTpHx6fIvV5z3bPdn2CGP5+to+tT/aPAFG0
# DATA v3b39l6dwF7DFvgGQHP6CnbfwRGvBs6XtvfByTNPbTCi2ee7B4evTopEhyMfAwqxSyI+ayW4xWmt7uHi+wfPYai9L2TZfGcbf+1/
# DATA AUvx2T4023325QFtRRkHgDwQnMDsqAfBI1Jev8EGJF7+oanvdOmIkpFakcPq9EkobDZ2SNgc2dCFWzhPW5wQw1i0n3GKBS348BJX
# DATA VZbceOG8fECOE8w9VA7jG7aCFmTukXHD2rH0FNyow0NYp3Sc8plfPNz0hm6DyD30mw7zdIxVEqhoNCsfqHIn18nYgr3EL+eYvSoZ
# DATA 2TkTZg6juIgwx9rzQiEynRKBVR1AzLuFbYH8aDlLb1D8gq+l2iUMcObfmTp18DVKsSNQR6X/XIcf5WoiuTlyZt/BwJW06cYpCa8J
# DATA kJd0aDUHUZxK8G6RFw4J1yWsls+5mBRmeF5ROEZnCktINZl77pW0rOTE6l5yvhjDunbZun1aBydzcxbhTFIJ65hxH4gv2eil6lSc
# DATA 1utV6ugBmUR5MMKJIbz67Ym+WHQuR3Ao48w6fcGXzmC8UtVgH996pEyJM9wq/ujWW6aeqIv8ipxBpFSrInpk46yF5urKMRuxeOXh
# DATA LCXfBjupVMGj0UIXtcXZjFDbBJz8EBFJ76pyedbcKzmdJJNuh1kSjzDwFujaURJbafyocNH8D7G43498/4f0eqpOYf4ITbwkV90T
# DATA HPYCb+tbpp1lTea+cyuzl8zLg8+P0XSD/PGKeF2ZJEsGv8m3ybyqe1S4tmyhNJbnbaanb9q6wkCUOqSlzE7YPrBybK4rRQv5v1K2
# DATA ntr3E3M/yklu2M3IK+pLgMtV6pJv1KXTOH6c8SN32NO96WjqqqxAm3J1erubaPlg355T/81gkY05oGjMion9H17N57N8+8mTm5ub
# DATA xuV00UizyycqE+jJj+gIX06GgFOBBmu9MHekIAlfS04F+9ElnKVTLOmFF5wEM0xqgrnp/AyrHmMYmIsWGVK+7fgeN6Wn73S8NYji
# DATA Ut7udfPJXElHliG6dAzf6s3ZmarifbkXPLMpD/qIhyrUwVSOd8yYe53YVa0qFAf+mrrKi1xmfE4uDqJcw8AxRmDi17Gno2CRThDn
# DATA K3i4oPxtbnnDpbynFJijm560KUeSlxQMtROG8XwuWU/mvK66gOkp0YA+frChDEsdYC0Wmfu6gHREI2EqBsSlt5hZIp5sc1OCut8v
# DATA zmqUVYe2H2xNvn6NIpBYDYqroSluaHShNZNOYV3tbt0I8lznNrj0iUTvXC/Jmgz+IBan3kd0AzRgwntwN3zvD//+J/kHNsjB3n5j
# DATA Ev0ex2jCv16nQ3/hX/Fvq7PRUp/l93670/+e3/wuELBA5QqG/He6/t/3d+fO5en6KJbnncSTaYCxIDmhzUeduYgou0PH6XwOvBez
# DATA uafxWM6BRSinKduNfODUyw1pl9NIalwRL1nfaDTXMYz51Jx1UVoyX5pLJSdYhZErO+RmywYFLn6Ssbh6rStnoahazCRV7QUM0W40
# DATA tbdPTqlh//w+jI2qKSiDc7oMyPSR3kzBMt/bP0JF5TNQ2DAHOx2HJ2d7Sv0mlKgy9+GtKcmngOYgGsBsclq+Onv+8vCpBEEoKxIk
# DATA PyDuyVTdgXmZiSv5DJNQ1jkJRY+CZhvdJKGupqK7fBDTatFA9rxS82dAt33FrC9Bc1gMG4DEJ5lakyfDIHwNndfvbwULiQm9DzWb
# DATA UmHRkiY/OTs8fYLLtY7okFgMnu+hWzHJuYsl+Jls5NDNvSPZ767Tu9XNRrPRrClUKwJrgH2VG/qiRd3bt8ovOCTHNBCj6fLvZP/j
# DATA vZSYQNUIf5r/2/D/drPb77v8v9Vst7t/4P/fxb8nH/snCyoJqIqbg1XJKRTEmsDeo1qyx3wBpa7/cRWAiZtj0V/0XYV4vIsOGABr
# DATA /fiJV0G/DJ/LqjylhOS5P8r9HaUnVyvIKrZHeaWmHofZ7Qy0z2IT/tk0e+u/zJJ8EuyNuT4Lf/Pv7BefgKn8BNRY4kcDsOqxcN6T
# DATA P55R0ychvWl6jIbwbrVa83d+5L/1fPiHyb38Cf9xK7khHZoeUeSuygN/2uBeJez8aYN7/7QB5k0yr1Yaldp588L/9FO/WfN/tOP3
# DATA /U+trvFfEAUzsDy2yQ1WfeQc5KX12WWl1mBIXl7Wqm7PAry4Dk/nmLa2TSnCYBM04ul1Az3Mn+2e7g9enRxicYw32367fk8fZ2Bp
# DATA pIv5C7y0L9/2W80BbFcwNEA8Fh5t8COnr7s6rB6YNfEk4NnCqNVV4NQaeYxW38sADbAGGFDVCr9bqSE6K+zuq/h3NTPKnb9N7J9u
# DATA Yn+qfxaH5pTckIZ4qrKmNW55B3b2HJQMg0Q0q2/otf0sS7Nq5ZkwSzmVN1YlcrEaA17LSFvn1rfnUVG9e3e1KtIcFUjeu4rD19Sp
# DATA 5CvnPIT/9s578oSVEyWyOAAe+ad/emgq84FxTwUmAs4lpaMglOPMlXJ0bRPoTIVYWW2Bl9IM9KdjKrhHDkww57GWcYIX4VBpZ97b
# DATA JBBNffmn2Beejonw/lpfrtTyJ4moLJxpxWnQYJfL1Ta6UEpDdpsZ5oV6EzcVI73SbrZ7za1Wq93cAPIZxFkwCMZo1w90TuWASslX
# DATA tq11ElgIqflisu1XWlvNjSgYbraD0cao3eq1N9rNzsZmt9/sb3Sb7c3eqN9vtTbDzV443BxuRJutuBm2t7rBVhTEzf6wYmhKnZxV
# DATA vQNxnztkXemEUb89ikZxP4q7TXg96EZbcS8Mg1Z7sx1utnubozDoDYP+Vr+zGTaHAFF3oxlv9TfCqBv1K+42qYSjoNvth73hcGsU
# DATA d6JRuLXVjoKNqL/ZarVGrX7Q2op6rWi0gZNpjzY3Nrr9Nsxmc9QO2kHQtfq74I93de9Osbucb23fwaMJixiZ3p+cHh81cmIPQL1V
# DATA +r3uVwd1/5qY4vx2FmPZDH9nZ8evDJEs5xXgY9eNecpcBZjnNjRWQyD92AMwD2+E5L3/Ah7CVr4K2t0eMC+u91plqHjsWq0RJZdx
# DATA Djv+Kn6DG0iVZ1b37sXRYQxaYK5gnQVzHPD8oq4C6EBRdzUhkWTkc0P/j/5IT4ZhwwlxNd0KPvxoNwMdtZHk9FegoQfSAZW0mIbY
# DATA A/ACefbZAv1F8BZ/UJNwCBSBOi8gGqGuXQCoV4QSgaNm+BZ6dKqMUixeimnB1KaBJbn1MKU4OYcmgI3zRqOBw9R9/s6AaIYXj/P4
# DATA UcDxWPyacFN+7al3Z63OGFQDhTWDewflHyHKeZiK/5d/6X9EPzcowpF/Bap+tfIGtn1ruwJTk6GoCQ/O2BjeYvmcHV8wj+ZCVfpB
# DATA Q6jaAzOggoy611H4NGjcKdDjJAg1PdYd8bj78uXgdH/vZP9M0ykBtw7d4ATWr1sVTavOOGEyQ8d+YahnMf+eXFcrQZyvw4jrl+Gk
# DATA QqtT51k1wLIJiPpAsLbaNdUtvQgycb4LVstZcFkttG616357s+aukeAH07+CefVcOpGpFDrAl+tqHCpWVK1d1MwWryzmo03E5p0X
# DATA 5LfTUNdM9/NpMMuv0nlVsUq1+IwL2tm4WmC5YURn2PjBXyzi7PYkuHk1xbBXde10/3B/74xbDiio8/zk+IXtqRyw7G9IZ19RVgu3
# DATA 5yc7SiFYcxaCiyTukBA/BR2C329Mgll1TrytYQZVyLO23QzvMgfaPT+vBNEkmcJSEQUM+BvusIo2SgewOphDl+tWJY8uLmzGgNuD
# DATA QGzANqviaKAtElcp/Nq6qNUsfcToD9UKQDoayyXGGMMObwXlRvUw+ECHgZG3+I/c7CDTKkmEcMNCZvPBYsHf8CFCgp/nWfrTYDpQ
# DATA JZXxp2sMPevG8FE/vDAyiFCFA5R1ql4YIJvBH7J0HNtv4+ySywFsSyoXB4rjAs8oL2NWnvCMbRKwJIL9czIdYiQOtpJNH8skcB4G
# DATA U4zT0B0hSTyO8guLE8d4rhmYLuHV4fn8tizIjq97YaHD9ANC1CYnEKL8teJ/Yl54WuhSyW9DIbopaMbWQNtWE4YDnwtEjK6nDiV+
# DATA RF3DJOhbAWKik8oqIqTEOKydyK2e6szhp0J+Bn5zOuYellARlhDiRY3T+3kCtyllCj9oUbaC2eM7P2j7xyeYvfIZhikj5HODWZpT
# DATA +h4RJHOROr9TKyJfjbWj9cJPG4ZCLj7VwIBoY2rBT3rKxHhC0oka1tRqwHDx2jB+9BFsFWLR0SCYI0wsPejbRUMVKaiGtZq7fDJ0
# DATA A9P5pSczMP0Y4I+BPTKtLfT00LpqJUMwgPaFQ6VLmEoiXF93/OWZC20hZ0Di5E+4D+BPscecgqYx9ot6jdqy51ivEL7L9C9qF8UX
# DATA YWL3yp//IMT2g7dqCLNOlbXKJ+En8N9a46cpaDeVeqV2x6S49oO3RCR3a/9hafZiQiHTUWzjs9uDyOJCBTaDyAe2gqDWCh6Cks1Y
# DATA 4IqV4it6R7sKLfTe4Fc/bQj/g9FQCzNP9IMGWH2XoASuoAwZm6r5TFPFTnNbfy2ZpjSTqRaHLJuGnoo0AoF9iSBb/Js4nPX4QWrG
# DATA IO+CI9SxBgleLAOexrfGCqLIGWv5jTtv9TcLFbKRULsok62ONK1ZG5xStNKbGv7nnH9CPZ2Vb+u3AmRMkeeizWG7JLowGv4y5VNX
# DATA F7VCN4aWy7oSqYgK+b6SjEsdn4clPiaXvksUJ1SKGCRqgtILfWno8ilaQAK5M4gzkbuiZWY4OO5Q4SR17eTkSW9bk79zWW+pMKg5
# DATA agSp+GwrlCkQqgfr/QYPXyvjB7KaaNWRScUdl+0fITbKW0P+o9fDFjnl2048n+PoOUsyI/RsKBkpMHMEBhFw8XT1JtadaeMOz+WW
# DATA vyANCogyPbBMqZ6zgUv23wU5LIylaVGrhg7+g29clO3ckt9o4zH2HuaIIiMxqKJRXpSU8LmyzT9JtyJY/Epxs90VKPau3AAv2GMY
# DATA oq3aBriyaYPs8vq8zfsHoI3BbLi8mleWtdaJ7Zp7UEfTrUmigw0pnjLcN1PKhBtgyQ+uZDXAgCN8FxE6YIf2wIy4VlkWpsY1iU6e
# DATA UvmZ4FWEWJ5Kd1S2bbBVwwWkZlRVb5n4WUeh3hvuPJ8udf7Rkz8/D9Z/trv+Z831rcHFJz940sBkVTLwWMpSNxZSVlESHl7EDKu5
# DATA 5V8tyiYz4giGu3jb69ypAWkYtQq11YPwjS3GgxsaBypQJ4FdhhPxtpkQhQQlDOqfqPeR1s3vjfwvxpWyHpU/Z5Q34jew2PkpEDS7
# DATA oIDHw69Ytuc5aBvW70UDxrK5RtAVdfnpkvsCeqKa5tUn32TfTJ9cwqb7Zgm1imWKw1f1BqCc04c6DIH/szqTrjLs7IJFHZfAeqT/
# DATA U1oXPJ84y/OLknXXsBlzoLjoqyQBVuKZGlENguT4Zlotc8vXmQRg2mVPz/HhRekyaDB5LKT8EoDpYaPgu+d9wo+WPO8fMlk3fmPT
# DATA /WLKYNk3RmgSNaTvf1LaJ3non/qIDzSGnB3jQIWk/1SHSdyGVY2O89YFzrhCqrSop0tiYFmNJIVOL0pjtgCaKtmvdyUaD7Nz7bMr
# DATA 2JBWp0rYKemRz6N0MW9gYXzg/V8i76DD1RZ3XmYlOU/Y6tYIO8SQu/nKh9JRNy2y6F6vODIviyt7pbBT03VkXeloEogoYqkA7EPj
# DATA cSCwRLLqOqw7HHaZBVkeV4scroleMuJXFnIKIGln60Poe6nVEnLO1OVCT3I5YZo4BhD5qmiyJSk1RmndOhlgaeq8twqiRF9lx35i
# DATA VkQaFFatxhTfRF2TUJGO4wb9JA+syIoVHP3UN6tPJCWhVqYqerMxwQzXyxidBivaSlhWR1SNX79ukSzT6K06Nqx9quIyxhItVpoD
# DATA VqPBsjQNdHbpoMGbZL6HqVw7fuspaJMNKfov2QWoQ2HGLsfTq7i4//b5PzEmJGPseDAObpFsZrffbf5Pp91tdQv5P+1Wc+MP+T/f
# DATA Sf7nR08WefZkmEyfxNNrf3Y7v0qnG97a2toLvpHO53K0hk74JH5uGTSkEKqDImTU4L55loavsXYS7MkGdOepMqLZJTE99R2T2dXn
# DATA 0XSCvEJ9/WmOt2jz5zTnkiY41jgZqqKkL+GrapLpPvPbXH3EygvqMzoXPQ8eUkwUtAngh3NktsAFq9hTdTBAHjgYoJ5IV2sD+wJo
# DATA UTOr6WHwzo+JVFix8xCNEePruU0mAWZNUuJqHg+QOXmeF8VYR3c2iyMVwQarFnOpbmrbympLcsUSVRuAUh5bViCCju8BO+TAL4jt
# DATA Kv4IPdZq2xfYlQp2++p3ulrUirvi2umXSGcH0UVsnlqtBmkMPHMZpnOZG+pD1tT4inS00xKJ6V6s7hkrUi33/BZk17Z/T/fkZXHG
# DATA aOC3vFpzbGeeFi+EWhukibzKHsmlBdFBJCTXRhTHM/wgrWs6ZqTuQEuUeS6JS/wzBgbfglSg0QEkMz1pcF6BPUgkWEFHlMyz5KE9
# DATA bUCfeUIFRAQIWsDzC8davkbXVmy1YgD5Z4Tv/MICq2R1qKEsD4lK/oW7wUg/UA6niUyjyvaS0sqtzyucjWTPsvjEmqIzA9LNAf6q
# DATA OMEp2prHIJrneaUA+/f9U8EF3WCPVb7kzCEnW+RcEBgzioix5E8lszqKw3GQWWUchvE4vWksuXJVVoiDTfaCLCHyflInXFb0GtKj
# DATA 7VILhLd5pUglzs9F5I2ovHS6mD0Gc87ELDKmDlZR8L/G7L7tzAxR25vO0HQ5xA8RdiWKcUkZYIvII8xRzwbpbC59uxNRdGw3uzhX
# DATA nZUQ/IqGxYk6Xj9hXaB3g2gCpVXNKyEvrYidKnRGMhg7q8xoudfXQR/lD3+xSGIwiCRTtaZYMWXwRfkyU7+wwUDR3BinQYQcs2Q0
# DATA wCseTYCRPobOQHgywHobRlX22ko+MdklnCuIQS3cmztH6TSWaY2kGD61lBPx8pqBcxzAJuXpy0Nerz0idiED+uWQWlZIDL69swnC
# DATA BYGPw1BjfhGm2uBJNkRqNKQpcz339e2iU4m8jMZaQ4aDDs3HjdDAk4KgVw2iJMMFrNSWoyj+x4/sS+KHHDykzlTCcr283/MJFj3m
# DATA fvnAJr8mR3MXVOy8iPkX+LsIlYsLG8/BVLLrlFbCPr1Vagk/Fb3EYU+ExMIOFBI9ywTZ8v05WG1K5qMpPVBSuYpaWV3fasqJzDut
# DATA zab0G4FpTgeFdriO1ySFPYKqbxVhkvbU8uaKzuQXG/1Qd2FxH2enMgSr9ihsIgLO3atEVFQzFPWSD92QxP4AhqKSAD+jBikdE1Xj
# DATA dx6fj82Mx9VQKAErDdg762QxnZIHi63oFa2+iIPx/Mr+BZsscEeieDqiy30qV9TqVlY8JPoSqErXWx4WyexbAEEpCVM1/kPDD7M4
# DATA eG1yxnHx8zEoiNW2MO4Ay8J+iRQr7pK93aPjo4O93cPB4e7Xx6/OBkfHZ4OT/d1nX1cUo5QDz4PFFItmVbM0ndfN8Tebb1oskuww
# DATA VEbA9pCXGpfjdFjVL+IeWv+4UnPFIN8F1cAaDmR/VeFLnIfBLDZvIqlnlfVvoretzh38+aTCabcN9hHL6I0kH+S3EzzKXa3xBZxz
# DATA /QAYF/94jxSoPcA0BS942gNm5z/BNM/w9WKWPwEqwGtO1tmLUYFHGrzi22LSNSavEaRJGsU7zbSPJxn4Qb6DvAMFEpg3g/Q1fa05
# DATA hCUdcbSiqAcZIFU75GQUNaqqX1R0ZB0dWWiYNvA/HbA3r+I359ubVvia5gFwWa8XyUQUOqETKgBiY9WWpWCK7wp87AeXhDBVZ5pu
# DATA XqGbY0yhZKqJAsbetaVIk01P9I0LwethrGZJtFNkt8MwabnEP5P+WTzIV9GaiHmdTxWA4kpHkvA1PBWz4nVLc1naeQdHX+4eHjwb
# DATA 7B2/eHl8tH90JqNZ3o0d8ilUCV7goHSTM2hYlQsNl2lcSu7uYyL6+0B6dXS6+3x/8Gz/5eHx1y9WgGT1WUAx1iqNAg6fUVy7jBPY
# DATA IMHKEkwoAUrsi6rLCCqiOXzTyNRhYOQBm3dn8N/e3Z8hJ/imgcLH4QdlhotiEZL25Vf2gii6RRWkMaRr/tbp/s7169m0UtaBvmRy
# DATA ic9wBQ3+Ffur1i5sbdbgaEmpxX3hWcKCesGlh30IWz9Pfhb7P/I3/Y/9VrPdUX9sDJvO713lw/3Pd/e+Bro7en7w+eDs+BhY/8nn
# DATA +xW1UdROxVizUep5F+hnSU4As8w2v4uSc4l3fmScHkfUe6EFA9Aw3vRsCKKquCe/BuRda2QkKiof82oWRAT34KC9IIRXEfbJ/ucH
# DATA p2cnX1tramBtoCkEqor41EiBqfJYNW4f8PlmzFtRio/tRjJdufYrOi3JUhAvEYXm2BdjcYwXJrjOtkBhUo6qSV1aHCyPn4v6XGrq
# DATA M+CULsa+RXrf5SiwAnxawuxqnuL3/T0ewtxJlUwFFTpQM0/Thr/LjDviWk5YKSafS0mTYCp9Ke9Q3UevDKvrdcms5gu80AfA1U+t
# DATA K57yeYqGqvZteCYf21Jdbdcmc80aqa4CJjLpjymJVZlh8GyarlNBmBlemRvr3wDOdULEQmXjrq9zti9+ZrIkIHS1q6Lia7xxlsNH
# DATA 2kSLySyv6ldBvE+xDM4gyMMk2SHrgF9lD9RA2WdvafXkVAtsBesr7gdVxq0qHlOLbz+x3KdlOZHGe1QQjg5p3S0BpZIGnKGIrboO
# DATA Ms1gSWJeJtM3ZPhVarUSldF072x8l6+uZsJLnqBHsdLlbbPMR06PX53s7a9inYan6PX+ZIdCtaBXieYURIN5/GZehccp6jM7GFxd
# DATA 35QeZnhBekapTufz9HUsZWPpE3EYjOJFaPVklUrl/M+/ydcqb++e1i8+ga91a2B2xX5MDiN+HfqpfFr4fm6+M4Om7Uij32djr3B/
# DATA PNr+Rtis/s/QU1sXN63lsXVAAkSe256vvAiU5e7W++pej7dXtgse4ZL+nbzQF6JPCQLE6ljl8OS5L5EzEv0Kt+WSkWL2K54sX2YI
# DATA tYISZw2jXtvhnZlmutwI+zrEdMlLNk7B67Hk+XiEumg9VjtYQ6qUcJZC9+hn91l3upGzEis6M9qiDG222j3DoxonccSG/A1RNJmj
# DATA orjba2re+EWQS1xgZdJPCalUNYSwJRpPNMfhX7Tjqvbh6iivslhVFrPOxA4So7di+QQsetZvy4cn9KbL1bMy86Uqvyuz1mL3mW3P
# DATA PFb3+2x378evXg5e7p59UakVwCuxvlfY29I+vIK2VWoqqqE2s/U8qxW2ZtdZFSg1rp2Xl6AQ0ZjwkcXztxU6qbZtL6xK3ttWoeAG
# DATA BY35V17yogu1ggOoXoxQxF/9P/Jh4H7/bsVOFLe7jMQ5PWrmoMCDDpZg5VBlg721FMxtokHDf1AxY5fvNs/wribs/prNhgtV/sLl
# DATA jbyNY7r0DmD7WTKrGvjq3NUKBaBIYSsx5n+0wyOcK/RePEY5EK0Aq09+vv9s8OzVycHR54Pdk70vDr4sqgglfhTbS+Q2Jpwo88Rw
# DATA Kfbw+58BR9lXpQ2WkcXMCstzAoujnmqlAoXGLtls9+pWZKWXwa/m5vJUwhkzFcxYqlbe/b/v/+bdL97/1fu/ffdL/90/v/vNu9++
# DATA +9W7X/HHX7//j/Dlv77/+fu/gjb/Gz/47btfwtdfvvs1/P1r/Pv+bzkBC8lLeaScKJWq1ygR9nEcTBezgTHWig5NJ9izlFeBfp3c
# DATA 11keaB0ynya9OTeU66q/rrPI4Y+UwLxkAyMDUX65hmVurCLob28BLynWblc8r1LjmCWKPXvU0t5+/DHbuZZzbbvMO3ZXsJ4Jl7Qa
# DATA Rkm7uNcnwUPH8XTJJue6w8qccc0Iy8JZTEmPwxx8Nrst9zTlHrLnzUwET7iUyrlS5UuzP3/H5PWUePOKJrdy7unXSSGNp49zSD/k
# DATA ga1ZqR7xlLwCeiTlzJ2iqTsGO6m4O0xS0IMu0W/l/VztwRXH0Yq94oQV7A3DlLDjl7l1vGWKMEtdc5baV0RVQjj3zVPPjwIrB0en
# DATA Z7uHh/vPBDgKq8/xBqz7nL11NWUNzcO7AmYFnaPyzt1vf3sq+YD4z3JGGPRqwSMmA2KWpoTesXFU6rr+NkEg7IvEj5nt9/39N3i6
# DATA MplTdaNsGoyfSDVEo4xwXg1djpOM+VIXlrnfHmllCMABZLo6/sSrs4QBbGZ0syi+Vihzf32EM98E+CzVN3HSH4gK7ewHoUGVT3DB
# DATA rFFAdXQEqxd+7GDjfjc0xxufHeDVH8cnX8PmGLw63TcQlo1Hd4trlD0Y0DCTP0M/DW9CPaJyukiGBciu0AqwWr5uPHb3uASO2uOS
# DATA M4oIZjE3vFV5AOjq+92HlM6AQfnWxGTQO5sqFQrwFtJ4WpWvxAHxuwGMxkSzdnmLVs531/8sWP8ZngAzHweN9Yu3zXqr3b+r1CXf
# DATA LdNOG6UgWQM8Rmi8PDn+E1hCoBi8B8asJOXb7/glbmB+TKGd8gQFyXr4vfmKnZwm1FVsnP6Q1ReGr8xp9UDUjrU6vJRFo4bv2VG7
# DATA iYOoO4X8Uh6vbkshbi4lH6y0T2Z0qxqeu67iCw77ZMISUFYzZa4rygRWVxHdrtgFntW+fYn3OlA/K0Y4b2pbFJM8cEDH6VxnWjdI
# DATA Vqm3pLk8lDFyIZoDxxyKfbsd05rajiHuRHY0+UaWMwQq7B+g9AByDLhZEatdBfz+A9kCtRIzXSCx1CaJdCpj3donq95Uq+e+yN/u
# DATA fxOLAxqvAFpV4hDAJG+s55PKdyEuLL4ji7GtMIrODl4RakufxGmgTtNwkQuvPKZRJKFlG0yAtzcJy0b2lHomeizDnSu/Gh4dDNAX
# DATA OZinnO2OtFst+Pxr9fucLira9iweBXTvGtjsY7xGQBczxF8yVRoVjxKaYw/sEKHrUBpLARU1sWm8mGfBeKAmqPrLeZbnpH/OxB25
# DATA Em92gPH3iYlVtEQungINajhqVgA6ux1ojm9RhcLKI+LO278nk1vSDf1la1o3mQKaBqpdyfkMmwsryWJe+WinLEBQQEv5mpH9TYtm
# DATA AobKKWc576UMkFjtxu0hijKss7JqLC4gxwTXjXGz7OQrCGTc6CxRJbkRv2w0MXfQkqA2Ggpqo4sCeeh63hSw1g4H9VvaFB8pXDjB
# DATA DVs0aFrcXvL4+coakxhpqZuyHHDtNFxMmfqMQuDsk3tFbp0VAZvKbgZlSpNI3drSqqgXHlSVJKPb9bsQzy46MZY6Xsy0ZgUmWq6/
# DATA DBfJOOJvswVnpVLFZ92AMnWRMmQkZ3SRIo8dPdJqXBiDcsf0/sFwfSyjuv5ckynr5v4aKEpfWw69cj/LhCKVIqq69bmyIi5KLYjz
# DATA +6yHC285e0oOr+5YehCfwS87ZSJ5PiuB2Z9eMyQYXAXOJe3VKPc2t1FyXjnA+uDsozNvy4/lB1hKvfh0geHJgG5ePDj7Wnn0SzLB
# DATA gE8MJDjsa8Crkt1zhNEakHTy9VmMtxpLio8kq9v8YkWc3IqRcxyZxysBBsnndwXmoaj946Fhh48G6KMdG77HLsaz470fw0p8eXz4
# DATA 6sX+YxZEKePGxsaD36eKlMvHtWwMmT2ZHjZhRRX37JqSmHX7dJIjXZXBUSoFRPVQvXjuMn6Y5Nf+HO7LPq+gVZvlOyryJ5USCfNA
# DATA vCOhE+fz2xLSA5hlbiSlTJKxeqdq5lUrC2qUizPdcd3CS/myaxA+YhjK17qguKi4hn67NF10heSlIBxoRNsPTGI1/G47hqnuL0lf
# DATA p5mcjVcy2pHp94cEKe3muiiBHe2rKBhLtYIPV8s4jk31B7bvq7fm36u+lC27fvkevckZpHwZbSWu7lfRSKljSZa45qh05Zv6AU2M
# DATA +7S6XHrZ1UrRaipJ8Fda6v2J/rrVCvX1d2FeBWp1ediSleykELi7bvv3oPiqzWP5MR6jdy7rnEqL/EBN74N1zu9O3yw7YbbU0MTm
# DATA jXpaDCqVR0E0I1JnkrxHRY3sxhItkZ48D28aHJD8GAxIzRgMUI4PBnKMm6o2ZHSohSs4NHazywWGcl7Sk2oUaxG2MxgALxkMatab
# DATA GPQcBPJKFRCJ4GGhXVBsdl4Su5bbTyLLo7biXfsMSXiVIpJ3zh9zPOTi/m45U2Hd5FcFVFNvp0IFnwZYrFC5dzMqHC0d0R/sSiU5
# DATA OhyeGMpl3lCJENJ9gUaXsyToJV5Ffl8H4rzVslCXKjDx5Ef0YyeI/D/vfvHu79/95v3//u5X7/4b5oX8AjNG3v33d79591858UPK
# DATA Zi4fjxFhWDUKZd0/PpUPP45v6dOSZ/30FiY82X+DB1Df/X/vfgtj/9X7v3v3jwLDP8Dgv4a/v/Tf/0f4+N8Ikn/wMR/Ff/dP8Ms/
# DATA YILK+/+DUlR+0/Df/d/v/wpb0K//GWCHZr+Fn6gn+Prr93+L8/r/Kcvl1zizp/67X73/axz43X9//5/f/dP7n0Nf/0IZMmrI938r
# DATA A2LqzH+ivn4Fn37+/v98/zfv//r93zWALv4nrP9yFY9nJPKnc7xeljTE7/j+x95Gu1eo/9Pqd1p/qP/zXfzDAmVr5MmWdLy1bX8t
# DATA 2NwIwuZosx0NR2En7rd7/c3RcNQLos2NqBc3426rFfbj0dZoFLS3mpu9KAgjaBb0+83WZm9rDfMf18hpvKYu6lmT+xTXzM09a1RN
# DATA EX7Y2Njsb6qcyTUDR6e/1eqPIqCGYBgFzTAa9TaiYdzc6ge9UbsFb22F3e7GVjcaNfud/nAj7jfjVi8eBhu9URB119TtN9Svvuq0
# DATA DIT+1kYJAL04bgUbQRCHw2hz2B9uAgb6cTTstdtbYavXHbaiqBO0Wr1Wq4WlrIKo3dkIOqOwGfY2o83IBcC+a68Mhs1uv1sCRNwf
# DATA 9judoA2jbPaHW/GoG/R64VbQjjc6IUw46rS7G0NYH1iFza3NZhRshZsbW1tBZ7jRaW0NC0CUFPwqA6bVhz1YhpJos9tsxb32cASL
# DATA stHvDHtAEr2NbmejM8JLlqJmMGq2AWcbWy1ARHsEuIqjVmtjAygmDF1omP0MhnTF5ipIWt1S6tjaAMrYam504qjXDrrdYb/ZiTZb
# DATA G4Cmdi9ohe3NjRGQ7uawB4S70Y0BM512rxNt9futrTDacCGhe+4GIoRXQNLZ6pahpNltbcDs2832ZrC1GQYbYSvoxZ1eq9eHJemO
# DATA 4q2tTg/w0x62AVTYUMNmFPbirWYHlgvoqgSQfAUEW71SEonCuBkO21vdUTgKwo3NoBvCrgRa6G8Om81+b9hqxbCVu7121GwGm81N
# DATA INWw2e8Ph/3+VjcsbBRQlQEEOi5aDgXeodUuAQMWpB2M4k14PmzF7S2s4zYMeu0m7JjRRnOrtbmx0eqMIthGsGJhFLRgOwMCwl6z
# DATA F7Wbm0Uwsp8Ng+kqqui0OmUwtKPuaGM4hGG7vbDZ3ALsj9qdfnsUtpqjTme02Q3jftBv9reAe42GW8FWe6u/2dncgBVrtnttFwa6
# DATA fW8EWs4N2NErIGnDKpbRZ3ej3QcC3ez1e+1+s9vtR+1oc6s9ivrD1rC92W61Rp1Rt93aGm1tRcPNsNvsdoawlWFDAw23RiWQ5GB1
# DATA rVqTTmuzjDhjWOLuqLc13Iiifj/sbvWBS446/W43hO3TGvZ7W6NW0AIO0uoia41Hm81muBl3gg1guEFnBRSDEJjZOL1cAQ1Q2lYp
# DATA pbZ6QxAb3W7cDKJ4CHjvb24OgW9GG2Ez6A07W3Gr2wUeMoyaQKpbMWCv0+wF3eGwFQZxq+mCQwr/QJIyk/ntqn3b6ZYtULQVtYAx
# DATA hC34H+zPDmzNTtztAAX3urBgcSuCpRhttbpxPwqjqN3ajLc6IOA2+u1WvBUVYFGm8YqN221vlMEAK7E1DADPoxYMBP82ATkbiPuw
# DATA A7sphr0LLDaKtoDTRtFmHI96o+4WiITR1rC71SzAwNVLByTPV+GiVUYlsBs6XWBjW2EIBBhu9YC1t5rxZqsDO6PZ6YTDbtgfbbV7
# DATA 3VEzhp062tiMga9vhH28ia7IS22za5Ww68DqljL1NgrZGAYOg95GGLQ3wt5WJwpgk/V7UbzVhX3bA/ne6XWCrQ0Qdj3gfHE7QuSE
# DATA re5qQAbmHssVqAGmUEayW81W0IyDzc1WMOx0Wu1N4LatqNuCH7a6w7AFGAESHW4Cf2n1wyAcNXthD1SQNvB3pOJ7QIpSNLFXksxG
# DATA GYNrdbaaXUBHPAyBfnsRiOF2KxhtgLAJ261hD9C2BfwUoANJ3WsB40Oo406r327CPrpnqUwBw1U8d6PZLVOTgHvA5miPWs1OHHQC
# DATA oJo+yrZ+tLkJ/20Cl+1E/VEA6k3cbwVRZ7O7NdyE5QxHgK9hMLwHpNk9whB1jm6pPIb/24hgM/WDDuzszSAGlWm4GcXdXheIeWMU
# DATA tYcAVbvbjDZ60RD2WgR7KgiaW0DfYc8FZz5eKYw7m70yttLa6gNRgLwF2TpstbtANmEYAl8fgVjqN8PRJshDIJBRJ2rHwRC4P7Tc
# DATA AIk87DX7GwV6WYxuBpeLIItWcVoghzI1bbQB0hW2bDeETRS0Rt1NUHmCoNcKgec3R8BGws1oC6Bqd1qg0IVboEqHm90W7Ktus6iT
# DATA sJNoHdbiHp0ANPCyxdiCJYbFgLHCYAQyJ+gCx2iD4NsKgHls9ALASnsYApvfBNYKFByDqtaPWiMgkShWOoEnwKzxzU5IjPT1mi/e
# DATA JSpstBvARNe8O+97f/j3Qfa/UcD/De7/7oF2VrT/Qbf7g/3/b1v/9zOsFRFMfXXoIpOENyn/i6WDkslkQRpH3U9HI6qRxvTkhyne
# DATA I3hf3V++nlN9i7Nsmqovlz9LZuozXnQzTobqa5L+7sWBrxbzZKzrAwcZ+in013gys79zyWDMTzjZ3TvDWy/KHGYV7/nx8dn+CSZn
# DATA VL6Zft8/2X9xtLv36vRs8MX+4cv9k9PBl61voNn+0TNq830fPg1Wtdo92vvi+IRuNCdXLZ4Qy4Zr1U8ntT/nloPPXh09O9wfnH6x
# DATA C2x2p2LfAlL5wVrNe35wuH+K6SiV4gavcJ6nqKr4zXZLFJ3mZb85aoJ9eXHFWGz4jjZk6fbIsfpUkCW6pWV7Kxe+bXk5AxX03CUI
# DATA Z9bIq3XApadaHSO0lDhK8HfHOqYJWRKa77RcMkr0hMSAc75bphT+Ln4y/Kg9VpWa92L3J4OT3a+wtHzPLaJBj3DB4Vm78Khwsiyq
# DATA 4mKruoZYmTuKQ4Cj6lTEkMgQPVdXnAz5cpM6EbguUye3lVidyruybRtyxJcaYEa1uixX3hfpPXgdq9uWt72VRekqVGtK/af66fa6
# DATA dfoBv5831i/sn2of1z6tqBjpvWcc5P4CYV4ClS7OhPn6A7whIVbXeUiiJoZ95nR1ZLWyrg7RUO7FKOEjYvPFDDYv1hjH0ApGeKX0
# DATA ItYjSnJAB9Zz5Mox1RbXKap591UfUGc3DTSqdGejort21pFhwDtpEj46ltmv4K2/iOthmo6rplP41ZqJLpUNpEKbTtDJEmHHJjB+
# DATA rFaRd2iIKU1V5pE1/0d+677FeKZv5pPlGKXpPM7MGSXhtVh0ZOqE2ehrXdr7cp5cpiqDF8secttGPI04ewfY8oM5xgfmdqYyCNVC
# DATA kThMpvLwfHsdT/Vg/xcMEj4vK6GMYFXxoZ1VhCLj2e7Zrl+RCor2xsCHe7t7X+z7thygDaK+b7TvaC9gv7XaY07Wv5rGb2Z8b4gz
# DATA S1+uKjLrgfNikaUr5TARUGbhvWv9Qi5kNDqGjBVMQ1AgXH7Ey5nh5eGzKrMh/xPmR0KfCmKHRuXtAoQWKdfOm7Ik1eFaZa123rrQ
# DATA bJGKQ2l2pxNa7hkABAp0Uy6m1wjeZgW4c6+Dn2G4ur2rTJ3kQFVPmQRvkslisqOYvOGQDxbcLB4tX8b/F4xtOu2AFcMwJ2UxDjKq
# DATA 6WDO+FuHzpEaeYB0ButeAeKr+UGOzeJgYsaiK/B25Gc6hVCVmUCfLYd2SDgAV5Dnj4CXap3N09QfY6aNSyVFWaevW+A6GdUssC5Z
# DATA wOHxBxh9o93vbT4GV9LR0vgyY+ucG/asjzvHIiZxT7ytsBVLd2iLsKljFX8ThqvoWh13dF0pvHqu3rp4cF+9muaL2YyyUdWOUnBX
# DATA av/6EpahUzO5+PaythwqR7tVoznI+qAhWWjRheNutRfumLHulOyxSk/RU1V5SvYbri0p3PpUIZdEUUc75RvS2P1gFuUKW1GVmuem
# DATA yikVgE/lLKWNlSMRV8+cEF2/gDWGn2a3fwkafu0vRen8S9Y4vwGVsyZHRx8hDh3sIlBUM2dJ1lpY5GIVGomIMlJbZHPoHUDOJd4B
# DATA D9MF9mCqx3wo3Cpn1oUbk5Oq3DHDgjnZuZw7nCu4mv4PfacR0oFi2B8IBxbKM7shX0zc4R0dkAlA1e1AChMr4RF8jGlrFRfFrWDJ
# DATA Iq4ULwllwNbqUpZMyiY6cvAtrv42izA6Pa+rM/FpHV3kjM6WywGet+Vmj1w2JmmPy1V67DNADofX2/hOWRpyX11VlESahF25SNi3
# DATA 04uu+MtWC0kKrFPkqhnEn7lFUUGg5mX86n4+4DpcEE8OQ/CjlIuo4T6oOCJGWM1HO1rgaEzcf555Wdvji8VXsB6n52UWpC+/tMUx
# DATA teYjK7WlevNy/yVC7tK7hdylNuWVolaTvLqacYL3lQLurItOVxC/vm5viWyAfZnzHDL1e4jMFI/WL5Uk3y51gJvIegU2gfJF1Vlj
# DATA qdXtDWo1pdFrxeIYUgrRwLCi/pk50i0riXv0449l5gqGbRzjbnn59TlEF3Tn+J2kTHN6PS121aIVtda1YntVBa6HoIrWPxnGUVTQ
# DATA +i2lumA3ypnxgu1YrMB3jxFZB/0VbATbohNjGAeNyMFX4Xsu0dw6729flBiEjhFI22C1yecoR2oYUS7kKzL/3qriqquFjsJdifT5
# DATA WSIn8dlT2xj2OmIVyZB1Ta5Wvi7ZB+jAbXwO/8Hjy7Tv0+FPd5K08Rmu88FxlfuulVoOQFIFw0G5voqGg2juj5B5++408yWxp1RA
# DATA ObNMsxDXMBs6JZPA4fl0wU4l22YzSDKwDSwTxDC5glTFQaBi+bG6xAblAemKGw9xtTOYA4ir2+Ii5gVHBHdKIpK7L3U58DMwG6XS
# DATA r36xIaV7tZfRPFGil7GHNUaeVMw4DV155Jtvij8/zgOB14wvkajgsVI86YLCxRrhwkJ5/IZ89TQzblJjylI3dNwMtFm3I1rVLJ1V
# DATA FZ+rreLu+jWHzaurmpafa5VqGsVZmUwJAxBSdjW8h0RKupjPFnRuwBBm7QEa5ncU6d6soNxSGSAnHB8SBUWv1nSU8kEjAuYsyA7g
# DATA l+qyPocNid7q/BEhVB8xYuHvONpC3QdB0OnAn7JjOZjdT0uO79dtBLnSxeLbmtPxb1ViZGiVZXGeVxlvuIFJ5caKCgTVTlNX1Bah
# DATA wYJCV23DRX3IPnvQdUe9fKhVQy/5BXtMwPyEI1HsOaSCKNi4IVNXri/tYiu+KSLOiCm8kZdReZ4Afb/Zpv8i1242L1Q3bL/QAzwC
# DATA FUwvY/SO25Ksji+49SQtaQ4dKSgwiKb0NK5fzlEusVOovb2XVnmrtaNamXbmlgVdsEJ7KJ/oTw10IHCBDdZfapqdUOxO7B/n7UqJ
# DATA BqfIpGDAaHcK6ru6py/3T04Pjo/UwFzZo8E+0ce4+qRXKSTG0Qz1W4lZoeViwaizrLkPMuFcTPDdQY8x4h7DCm03sf1UkQjerE2V
# DATA NtR5JqcK6IoFdgiHyNCUVXFW/bvGFDmcBDGyfo8lE9ve1a5ITKgx3sht1WnRLbm90tR1ax7rQsOCj7eVpQ40Exdbb9vh7Xf3CiDH
# DATA 9VW7u7M2XtW67QEnWad3MMSo7nVC9jOd77T1pe6K50k55CUXgFr/R7r4LXeB7ll7+y2bhE9tWwaQ9ex+1lFzXiM41Y2Q1FptEfYX
# DATA iOwYMFtkKaZ8NoZXiW9hBX9S5G0Zm6pzjaZHmL90IxuXOcqqBirrjjeKM3/zptnkSJdps6IO0CNFoDmppi5O0v2yCXzP1V+iKYF9
# DATA 3O3K6T5l4JpuAHHWunsPFcZZOgFuGpeFdFbWX3w0Gi7jaawuu/EKt64u+xz0Qep73Q2q/KTraVBnAPW5P/swYMkZQC7B9RJUrDi7
# DATA 5kJbUYAZIZEFdMOXSnE+JY7ksEtv5aobqodZ6E2SlHCHPfUlh4GuYAB4QdeFpRpREc25yWEyJNIoKV9UXOuq7RO8v36c6HurSSHG
# DATA XKOAOAyVA1NJSEiZ+BnD8qPkzU6lIQbeOkZBkmzH2kC11ZT1OzpzdM1xA6fII4cJKb79mPe0E6fTcdvrpqbav9py95ZOSHN99l71
# DATA UF60Q2hTSBPtnhg/lN7UTE8alJmmnEZv6Vtjf/8nB6ewJeQbiPD9Fy/Pvr67p8TK0pPv+7tTumvJCn7j9U2zxXCc5Fe0DXKU9WYP
# DATA qPtFr5K8pLtZloZgpeBhfCofMoctEy+AKfCVfr4KLqnEDiz+IGl6ZbP/XZjR/QwJKEUddy/hTVwPhXBfdkH0vy6rKq2PgZPXdLi6
# DATA QILTrIgm80RurzD3qHxkcxLrd4Vc/SbSs1NZxmz/R+NcfCjKuwekgSxUMu1KKsFwcmQjm8yz2NpMtq/BVT1WejKESGjDO687Hlw7
# DATA TYle0OF6MC1rv5fCA+lM0ZpdOgCtA6qnhjGCSl3rXQ8UDCjWMLi3MWHp0a0l+Pvo5khTHwYPL8hy8wdKG6hqBhqRVC2CEGjIkqwt
# DATA XXdA1Ohx+auMc+tdx5hf6sQueMAlC5TWS00lTcgy0HTVA9ZX+YulETNIrBbXHi6EwbT5v8gZg2Lq7Xef/99qddv9pfz/Vu8P+f/f
# DATA xb+1tbWTGCtU+fliRhfWxJFVGZlzuKWWdYBOAUwIjaBxiMrGaDG276a9J92f0vU/IEl/MRR9Rv9yqz+iz9XzTvZfHp8enB2fHFCm
# DATA Ox9IkhIw6G+4vAqzRpI+GafzOZj0T8wFtrpMzNJPxWubVvexXFnG6a/kcbHvcQoaWBlUxQclt7hwZ1zm5v65qko4y78Uh6Hfoec7
# DATA j29cJKRa+Lyaz2f59pMnl6CLLIboFdfDnRQmcedM1oD5qC4Yjjvv4MXu51h/sHAOQvxI2+fN9a1gfcTJPzXv2f7us8ODI8yBpxiu
# DATA CrTM0jyhakr61gST/Vf544pzrdxSNNhcdi350n9coeCvKoRebJVJs23dTIEBOywYD7Akd5W3FKaTp3PKuFi+6UWX8LHuNaLXEFx+
# DATA 3won6DRtjALhQy4YeRDxTY3FuIPCqxV9MF2QGmr1yHcXMJwP3ITj3LhatQA5gUU4Cy5zU0H0k6Xnz8iaNk285XsUrTceeT1Dml1S
# DATA 4MtcK9HgTuQiS6v28A16T89hClKsbeTeN8jFHm1aohp1Ngs614u4VJAVfe1yeYPThaPc83bkGZg7H2UrWp3XLuwFBcCLxZYvL6no
# DATA m4yUsFO6CLw1SzrIxZvB3LN4V/CnkIxA0wHNUrKacCS6MtialR+M85SpnSzQXFxi8HsS5HHeKPS6e52CPRjkr7HnZ1R8ED033AGe
# DATA PaP3oCP/p5ihzL9H2HE8Hrmdla9g6dw4gd7Fhzwtwd5FSXEtVcHS2jiYWo8nYZJw3kAxh+5mvPK5VrM9Y2Md+1OUtb3iBtDStS+7
# DATA 9XMlPOfmy4UbTeOX1BEeQnv1Y1SC6ySmB6wKF3L7UOvlWx82mginZrjOreT613WS0o1JCtPFOEHVugRHdfXDHb9ZdOSecWlL5TIg
# DATA pifaKWgaQURJNKDcg/YembtkyPGxY2kNjWwxrZ5LQUss0ofTu6hzCpg4dcNgNscLoGW6/CNGStRHBmVnAur+RrNuAK85WShqxHwe
# DATA QWvKw+k8PhFHqB6WBNYYnqGDKo5yPedxMknmbm6mlWFeHBtAslaQl8RtI6s+RL4PthHnjqqb9/i+Lb5k1AnNSjOOzJrp3CbxOOKj
# DATA UHgbAby5ze9zzFfGwlqEA5ZayqRPqHy9kF5F1VkMuLCiLmTupEippWZZtHT53GWWLuj+BDUzGMK+8k+9qO/OlrHBdMS8x+IFMm/f
# DATA Noj27jCx+GPq3AXHWRHdu3vhYdUqvcg1PqWs7us4nglwePkBMFO1b+g3S5cpbiLEbLu5hAsHxYo4rSEt21oSGnP3qAL5na0XnLjh
# DATA fZncuj9mgA/mJ7yU+wisquqqC+QkCfsI7dtiiyvHqZ+q7LidDq1hWX2Jr3uPtJ2GjkK6TDXCg3qsT01Ey6/UrAvUNSdHAHBdtx+E
# DATA PCqArUlRDWBoUvfucmZKtys7blgig5Z6H5fvNlXpdA6cMyzsPZfhWUPSYT602e9jcTpPTYxJnPswXUzJ0nQ8kdLA0XtLNrYZ3tKC
# DATA +bAx3jcHgvAelPJmXolPpWPsSE7RyNGH645OOP1gxV75jYu7+kc7etNvl5XkPNEyU1AEjAc3T7S9WjiyJ3YH7GZk/XGWud7eIbR7
# DATA fW840jUDSrj4g5egf9/X4m0E7yPK1jEiwbZMFI9jtGmfAk/xqQhvXbHDGRAhpQ5K7XpX11ta3WxCdXj10tQKOhsv6Sc7futxQUpL
# DATA jzjVH8vClrI8rKaYNZFZh+lizNfnoRN+fKsU22S+anG4v1FlDxcVQH4rsN/Z3hltKgsxPNXVg+nWdMVgC5RSqX0b1/oHF+G1TaIP
# DATA KejLsgfjmnwV046yXFe0R1ZrledlBdh6XdmQD/iylaR2y+KKS1jd1UZfSGb/r+cc1kUafo9jPFD/pd1vbbj+32a/2/9D/dfvyv/7
# DATA pURVdT6gcA65yIudrmL7o8ICFjozuPv8vYW6Lfe6f+v+S7DDXoLJ/WaFN9jy/Uq9Frv+BB90JrVVznKx12GnWIbCSozme9dI073/
# DATA IDMlJl0tpq/J9zYHnjgOJsMo2HaOKFjWXg1rZBQjtAyRUgSpP/fIET8vqZChQt4cqpoHl8CPcrB9lPIjlzfTfEyUzEpnt7R8avBE
# DATA FWbhy0CWFf0xLG7pe5o/rrOTYnUXVjarXK3JSYZcEYBOEDiPhfL4OczxPnXy3X9590uu7a0Kef8D/Pnt+5+//+t3/yyUuf7uN+/+
# DATA Hq+wf/dPWAhcV/IQ+HProF/hCmq5/NM+U2eeyfnUR5SZv3twBlRrXGZApcexAPlvHpgBJU6Tdvo2OK9QWvfFth8QkQZIoEwaPCf+
# DATA bC4SCmQp6ApOvkloMcMFBuXAXNVnCUHJiZ5aiFtOD5ol6HhDmjlnfLj3lOMo/DM5IwR3jg+TA7YEmz4NThfKJFM7CzrN7JZ4o0My
# DATA txrKDw+eBXz3fym8cj13wvpv3v8NkRRWcodPWP79/d9QTfj3/wke/yOVn/9neOlf+MhgSQF9IRYLRDqGgJYAMDd1pywTUDCJeh0k
# DATA nCCbwIe7B2H+L1h4/jdI5O/+HqgGYfkNl8XHsvRAKVZheqx3/+6fYSo/h+9/uxJeIhmAsG4iCwT7eQHui/KMMLnubGQFlt7qUe7W
# DATA 38ImvlsHe2TxZv0tdnjXAM7duPxZpZCONVMujNE9QSyr5+23DKUu/HehBuNhKktWjAkb0MV5tATqZJL1kI0J53zvY7IsbW4ECwHL
# DATA 8Kt3//L+70p28S8qtbJzVyvuXH8kOv5YomEVvpq9eCLeTE9fuMkOjA+dGjPaX7z7R/jyy/d/7eMf/ABkBrO7l2c9/tiLC7GpAoC3
# DATA pZVXAFCxwJWd0EcVCfvgWcOW+juf9tqvaaJ8OwT/DHP/+bt/gf/7xSPWmlgxXe5C/Jtg45RMJWuMRYmpnrQfSqKlb5mnn/8P9t61
# DATA OY7sOhD0Z/yKJDXhrGQXCgDJZquLLGrQJLob0yTAAUB1t0C4plCVIEosVJUrqwhCFCJky16Pw9qxPbsfZididtax+3UjpLZktSW1
# DATA FLG/gPwL80v2vO77ZlYBZLdmPNJ4mqjMm/dx7rnnnHueV439Ag7AirDPYqU3Oh0iRV+hI7ESHAb6nCFzOBmdwpWorT5pzyYDIac8
# DATA hXf0KbG+YumE2ynoI4EhOJcFZC9GiIkj/lwI8Y9e/RP8/fevvkoAwr+g8iM/pyogiIm/efVl8lF/+vHs0A/gLtdTWmvgGFfKyJXZ
# DATA GRyoyT6/pgwOKpnatWs3LnVeBBlwAT+qQBIRAZVAosJVYE+701Dscwr6IMnLmr7EVyEzLln1rbRTawU/iqzyvxJD/LlsEtdUkRoo
# DATA CWwUnxE4Mwn1CvQw4V7dUAo13X1b9DrwjajMmlolnGkff0sJXDlgWPCtFshD+0oWOqC1K8kJhRNBXGINB85+vLx2jV46UTEyES2V
# DATA UAVWEjz0OyWIePEw9tyhMbPeFA9dU2Fe9EjiEISSTRdBVWILsmhJdaga/yMUUBBjQKZxrq0IL5X4VG1B16GL1jfOCjgLAwPPeXEg
# DATA 9UH1Z6NCyAVJA2klbv1dKMIAfbXPjEMrWDaD5ijFIT5yyZ8fW7nJaFVz3AEcqVPW5MidC/WCeregm1Aqjaz6P9Ks/wwW8rcoPoB8
# DATA F4qe8OgLICs/Jj70pQcSFF/hq9d/ZR1FfOhcjYje6LSL/aOztsTJSqIxG2f6kau1tapFspjsfry+DI1idM8SvL+AnWTSDkQ+LQtc
# DATA 5gmmkybIj285zJ6sF+RzMTupnXCsu67MarX7dhkvKMfiV19EFw/rxr369yRX/CbBSltIMuHBb1/9syU3II0qHDvnggH9Ipo7OpWa
# DATA FRkfskp0NO8X7c5hMRrMpuKMnjYa5B5FbzHRZVESy694aE2nEKCwACtPgEoqsLgABhcaEiIBOwBeIn7+jtD/J0kUsL9Io+tSKygW
# DATA Ghp52xfIxLD+GBylv8YKaHycLjQ4jYg6ay/GHe1z7EQRS02Qap2EV6dVxBn19WgSYnnwsUrbEPVDKIc8EA2noznCrWrrmJNrMtHw
# DATA 3KnWoR6owCSMvrsYNNoXksPXs4ODCxw+IjBaTkFq+HNkDq/+EQ+aRUE1zf0KbzR0LJUIU3qhYQZH1LEsz4S1MFNOO9hTu6Povpb0
# DATA c/ntlfvMX8Cq/5EZ7Ov/Bf7+cs5Om5RO1pTtLBrKqdK6FXjqVxUiZqs5La6i7mrz9/g/4bbinQy29S9YM8OH9hLchtZmy1CW3tOE
# DATA KDNzdNmn2JRr8i/ae20e+q3k3gAktn7XGEFRg12QCx2PJUz2tnGG6DmttEwv6mEWdQeD0SnrAH3A1RUo9W3/QPukiuvq2sG5Y8tX
# DATA czcnUj8ihCNvBbkoyMgLuDNRVcZ/pNP2SzxdZUdPCWroCdFyRl4K9uWlL0KzO8W6I3yClDAq9LvtQiR0OjTqqTpD5/FtLTrP816N
# DATA lfvujl69evUezoj2Bs75rDMgSt+Te4p4yQ+VbWN63EGNhUS3seOioa5oPHF5gk4+JbVeTT6iUBag46+cFMpTvahlSJaiH1bkejFS
# DATA RfD6D1KFdp9CsL/TslMjVUodKksX/SA/DyNwMgH/9hsqGUw9UvvU/RPVQkWNJBy5BRRUZQLLRRJElbKiUv8QNBNZO462AleKCfsx
# DATA p8WIGxVpnvzC8e6IJu93KlJTIrHSjJr7zeukJKilh4PRIRdC4KtPiQcMM8gF0055kLgo42zNY5yurBIkx5JOl+ICJiKtEuM0a5AH
# DATA FxbVfi9imi+w8P3dX4IwA2O31DHy7NZcuYhyOeQiR3GOgHIB4eSbreDNvjdOFK3SPNJJIQUmaxU5Y5vjh5cSn32b4bXTztNqnyFt
# DATA EF2sP6NjT38ftchddVtVS+UHt9iySNW5aGPlG3rZMugq4Je/Z21zBEksjTNvkut/wF2waTvql6zUvNaWcf4/DB3Wz4J67DIrPCp6
# DATA Us14chS/hHqgVI8XY2eHPisjkaj1K7rza7TLbxsdlEOuO55SlvuAU+rJCNxibp8+ZNTpDZmLp0akDxG7NEUKeK/fN9OA0p5FFGcn
# DATA yf6wcTjDrC0l3Rd5aT/qpuZDRl9hFWCCrmP17FUKm7qd0JC9Q0sSigh7pTHpRIUzZUTBrEj0fTbHe5eZ0e5ZATeajRdwv1u7pM+h
# DATA U83o9+H/t7Z688aaX/999ebN1T/4/31D/n97k86w4EMJF1qugQWMDON/ColxQG1CPoEbrAn2BjqFkvNoNuW2lFcEmqDPeGdQLF76
# DATA rTsan715Ubf+U5i8/jXtTBePJFel3iYDFLk584z7DN2Y0TJL85FntKLEtCM1Sx3/mg3pb7eEHB5krssyBEY5xcAqPOx0i26TLg1k
# DATA LZMNRtLGAKlWS+WSbdaqvGpnSHroD722gQAwXrst0eA/ARqgYhWAe+PugCzZReVV8lCTB5Z5DR00OpH1pNfvPB2OQLDuss4DZGdK
# DATA OzMdJcXx6FQjChE5QhSSZmcyEw4gI4wR2zd8zJYnelVPRmPGTicmURI4Egi5xpd9l1FFcFz1A3/TMu6fDa40pF9WZpnzobGIVgG9
# DATA Rf5MvEf+GQ15bqkTtTKuhjC3eE84g/8HLgv/jBq2YCAyAaKbiuvWFi3ro8oJqXRHJmbZnY8GEx4xyijZDvQY199s1pX2MWMfRbcK
# DATA 1md/5btdwHXs1e9c5wqcs04VCzewabtDCSxsr2E5ELoun41kpnhfG5GzZtyH64mJbZA8xxaA2DUDPqaU5p1pY7e9+XD7/kaNMx1P
# DATA 2/jO+Mxiwz9OVkfAFstT06NTm3wNpAVv3iO62+bwaxGM+c90S/0pwBGupHzv/BX52PwWdUi/Q/sybgtcQ38NkA3u5L95/WO2v+Pt
# DATA +5fsh0gG+1+//g+pmwiyLbCWq6pA23GySPFR2jT4iOlAORakmXD655T0qvIz+SGCZ22NCjQ+h7sWqnUFGvCArpicbkI9hd9+EZD4
# DATA vJpGlwoALbpwBPoyKZLrhlOMB/cSZM9Qp2K5yubwhLS9NWkfT4UtVQUQR45GqFZXRKcQEhfIjzSQq0AUfNp9sPWJi09ad6qb7Gx8
# DATA FDbRb+9v7lS83d2+5/VfqnFdnEAi2hFV+iki3a9slGQbuYWUcUfCivkx9bIf8al67z02cJQengss7B8A31m58zNa0i+S13/BRA1d
# DATA cqsXBMeJvL//Sfx3FSDwI6B0ZG9GBdKv0IMXHrHLW80a4NYqCBDeKF8mWL9DO3l0xuPBWduldvwPxmXRRd5hp+qSQk2aJXVDSI4Y
# DATA oQ5pVLClgdvv8zk+qOPz7fbO/e2tB5/DWaVfgF4b9/a2d/SDre0Ptx882P5Ukqnal1A5H9DsiE6HGdOxMtacM28dddJE6kkJiTio
# DATA J+oJU4cDB8NDgqwsXrojIUlWR0yU4mWmLkpzv2QvQXL1+bW4GyBWIAEWXyckvdzckiEct1ra0bj2IqB3MagiyDk3n3lrlqsAwBkc
# DATA aCz26PfhsRTNqwiddwcgXTojSwyPvlKIv6Kl+UCBtt3v2Uncg+iCUK9mYRMbFrkcMKte8p4MI307kDTR3jhGZ0juXN4OSw4NSc+s
# DATA LK0rpO9jK0JdSetsnqhqmnFJJRNN4SYl158EiywwHXRN1oAJaCM+I45EF10FO1Y5sxUm7M0KJhyblrWSpaBreBX0Dc/szp3NVGfO
# DATA U50uINH8R6CQPyMJkFwH1dj4uRIYQyzJbPnO3Dj8NRKczSQNpMUOi9E0CJoAhjqECFswUs2GKtdrL9UUKPcikNiYon8uIs+BUEZU
# DATA 4iu2RiTAmNCG8Gt2oDZmE+Iq5Lr/j+RgSL6EJHpTLEkoMtd5hnV0hpW/UszSzHIXPdlPUV+wKw+1W6rkXG4fw7VQ3eJ0PC2SCpfr
# DATA WJ7a0hhgnwUyML2jh3DPxrwXcu/mj8iK1lzhGjT8hIOOlCc9XnzcmyJ00MApkv0RwM5TrBhXvpkBFJSVGn+P4bJ8Opr09G+4Sczf
# DATA ub8z8RR/ZitPXFMXMY6vcEdBHPhz9oBnBvEj4gi/SWgjQRCRuCUU1V//FZmc/rn8AqqTjBmVRa2Gc6dYPbVNdVke4gL+9aezHDO9
# DATA 4p9Hk87TE1NGxUkuVLYVkq9I5UmDBuKVonLFUIBkOx8+r6FKVop32wlqnuVn8lR3HYtK60xh8hiZNkn/pPadZv4Cd2Q/eTI9eCf7
# DATA DuKBCbWBHiV6Bl9fazWu/avUJqNYLjtHJXdNeuUsQShFNR56dBVfcMI6LBKg23PIaNJu4vSRhrQ0KqrOjgadp0WLuqywJ0j/+I+q
# DATA hKwKIVN1lXfCAeSVk2oXPheAjyejF2es/uZ5OIe0njzrD3uttNvp9c5So3fRsK19584Vq6xoY/kgc4HL3TF8a98J2oqFE3WN6NFE
# DATA 8qjImpqG1PwC7sPRkLKlqQ+X3GxYKEHMhmYbhrF9kOXJFmjgb9pOYWpW6i9ybMee71oFh9ycWoIyCDUOfXzaHzo+7+rQCYYgUE6y
# DATA P6k9Ka5R9vsJmW+fFO9ktf0/uQ24WrudBakjLW8IXo8UM6R/4CzRBjDo+NF1yrnHf984YIyLWZBAFCNuuGo5rA7thCx+bXPCQytT
# DATA DCZJQJ8KzvcQJgxkezxXumMS8C0no6J16mQuMBm6zaUvU45E5U7wkfytenqpegqr4bjBVZjf44iDrOyZ8PcRh5Mh8XcBKHdB5+0l
# DATA 6dGoKzfWm2b+jvawaBDS4ABZsuw/PPcutwRHlc+NqrWHuGNXFywcbaJg6nzO8w/IVPB2iRzi5yRA/AJlBRISvqJr5s/5yRcoTfyO
# DATA fBW+AInib+Hpb4jpTHKMkciZgty2LzF0kcFLDIdqkEJJv3n9N2l5MjpdbhMT6tQTSy0TyGnMkrRi2CjhkAC2jD5JH0l4LBImdq5r
# DATA CwUly4P6PqFylFiZ1sfR9Owu92GsA8qeqjVZQWUxqgWuyszTEDR8UIAK/yo//xJbdMIaL08xq/Ue7733XvkAlIj93N4RmL2qrNnr
# DATA qwgQvR9CPZo2rCO7thSHir4nChNTAw2fU9oxtI+TIFk31ThMIbyZ+EBSC5aa8UMJ66XEoVUyZZiiTPe5z385aV33Da6RttdMCG8E
# DATA 9IHSenhpxYSpcF4xAjJzME676ckuSvJRJhESfvqT0ZBuxAxRuDdMuRp3EZGISsIcBE4o4MHnGvD7SoDHLSFfMEv3ooidXGaUScie
# DATA kQ9+9SK13ApoK0nLGWwrzwXlNZyKqcpz4Ia4LCblWUcbk3Pw9EX3SeNGqjZQI3VCjVzvXZsjX34r2TvOgeMW00RhHZ6mzmx6PJr0
# DATA 4dT1n+cSeDjMT3FSt0Wc5WpCbPcaY0LW6WgU1tw4Uuap/rBsCqRJmfSfUv7Vlnu8aEMsLboO7ON9r1t0zfcCiawfGS9NYn957YAT
# DATA piohuEygZsFTS9EwoppqVFJ2nDeidMa6C5ieXsIwTd63czcxodn+chS1yZ87Hflm32l/QE7p2K06pGgToFkhQZf8gfqhWwfdyj6a
# DATA ykHiJHvAML8PWL9MQahGQyKPSQCUVIHyCA6HF0xqOjEnqC7u7daZwuGO0roU21KzVBQHfb3wOArQeTF0p5eF4BqTlmMYpolllpO6
# DATA 628kxuQaNlVrFX+z9FpqXPFVssE+yEKT8Wgg3mD0DDZgmezgM3EvdBJz2roX5RUfyXq4LwXClVqinlyzdC2oGu93yfgs+VHc9+S4
# DATA u6vIJDU48MYk0hmSX9sBnNdq09sDrTKibHjavb+CiqvUbkqJqVyZMDqZNszSx+CnVjoBNc6+8vg9HI0GNTtXnPzNi96d8i5owiEF
# DATA txS0EVVIqCHi3UzU8PRZk9w4QJ7Jx/hHjdHItuWp0GRtzXM/4Nc+nk9kCk29GLPgQlZcnFuyBk4SiaEI0PjT5OpU1JVxQ9D6Q18M
# DATA 9KQZ4v3ByUIZwMg5C38iJGFZxm6cnQzScH61ig6o7GNj+gIPAxuhad3kKOu3yIKasxUeDpF1BNZaBKfWG+ToohKq7JU2zVXe19Ed
# DATA pX2SA69UD9CaTjKq/RuZivzuDylJqP2IndWAU0zy085gYN8ytRLPSC/syVRTb0xNvrMxhefZXWnOgGcEeUiNK6E6jeTWqVTBV1qL
# DATA a6j/T7hv/Qot5K//Suw8v3DuVfrOpMfCWxnp7aAVqvLc3AponOcbFsbB/43xKTFgdkR9MohGpk61qswnWgWPGlMkt0pyIdo9GM16
# DATA R4MOpWlMn3bxXGcL+sj8nLMXkTITE+TorFe/JVvYz5K9B7sliwL8H016WhMtJp0FrEZGA68wbWGQmC80RDDlfDHNO2SYQEG/1xnA
# DATA l28GgR+xgwWqcP8ML914K/fXr7xH9JRcuwHOeRfePVRu5nqeWdxexovE1S+4wMXWh9f/L0Rd/VXV6r4IVdI/ff2X/qpJZU9n3zrR
# DATA +LOm6YTeWv7hX2wjMHrEBbVu3rwhPO3FpHMWHcQmPixc2r/nDLXJjWW0b5vh5u0FmTMN5OkFBuK8dAHAZpfOuE8joPBioFU3azon
# DATA Q9KN+dv3X9mU8PpvkvVHm3VnszDthOSh+GnyGfQcuC6YzBPiuiAbWBx3Jqw9nWOtFWeNmOWVCLEjz0SMZdgrWwypJ6uVVfOVoqV8
# DATA huq3V+K21dpI4Iaa0MICG7MRyMwCmuQbxvLJaIDAqGmLlWOUMqtnpiX5qoxpagGrt/YgjIJyyfOVN6YzCwB2p48nlCh8P4W1768e
# DATA XGwuwWg2lHGv7vMyw75kJ9luh8dDWmau1yQA02XGFTCpWqBF3HiDXLDsh18cOMConpTmKfPP4H8y+V7iStlKy20jefUPRFX/inxM
# DATA formwV9Qcw6WY7O4sipivsCv6FN+Llzpp/LwVzqBDoPEk6fgIekr8SVvU6qgYISwloaGK5Bozuvw5FigXQii/5di6/7cBg17YFG2
# DATA HOOSyFZQixQddrrPZmPLf4EfsAuFnLhlJ03inIq+/L0Ujla1odEjyy4ibVSgdGsiCZ39HClNq9IKEBVr2uJLCqCDJ/BfdHJk9G8a
# DATA ubqkzPo5FflCUUn/5MtQE66v8GN8jAlWm/AHS+6UE48XItPiH9m5lcG1Qvp12VdUxLJLIXBS8rbh1z5Xr+bWniOFI/RkAd9kxbax
# DATA F8J93hnZEi6U1+2cLvpHsTVcaXl9e8FfdDXDlx8KDFPPLBD2aV2Q3a55W/KjI2BHqGlsieuJQ0GvxKmgFJsI+Sut8qWetMPCFGam
# DATA 0VJ3ttOHSqxgaVtcFQugoNfCyo7maVugrZibSa1edRe+h81Y++/ZZvYly4XoLKKaLg3KTHJGS+cqpCAcU5VdeYFtCAeX2b5bnfKW
# DATA VzNPAOR+RRov1dgbBNNZJepJ2zpMR5O8OK6poFM9+7ovz9QrrAL+XumQbnapajNNarkXawXueJe0OkR+Pe3IayurECUVXnyG5ku0
# DATA qnJ65/6wUeRTqQdQS6WSBGvz3MQXZNPH7BP0cTNe/Z1e8gniZ2nmmX2ohWP24W90UUD0c2HHmFQP57DQoPw24cjK885kZdA/NBlg
# DATA V4Cppou7Kv/f+nKlGSanbv0Je6L+jMNDdJy69jn1NRZwSQdJ47/YtzcWLH5Bse22zPKFckKC//4HO2EUwVjp516mqIxBInPYp/IN
# DATA qZTmY45kziSc9m4+wQKB0Ebg3ywFDbHCTq+Nlc+VEG4lVkNl8qD/g7zX1uiyL0hQvaHVdlhvMcxaCAGsMn8riuoKQjprDvBl9cBe
# DATA bgSdzqunFEHvqjViJhYLNw+sKozoP2wByuk4BKheunteSrAZaJebERzvvDKkST4hD3TmBgK28dTWGCRw1UEQ/neq+CNdLs3Lfe6Q
# DATA 8n3IBqoLFbEDu6V0AfcAJ8BsQV/w/+L7WFAsxF+SKvArdNlUV4BfVTqNy5G+zR4Wv5Xclz9hiZ79Aktg7RTXenFmTsE8+r2vqehB
# DATA tIv965xYxLEEaLhlHjq1lU9HBLJOWvX4Hsk+e05GJeYSMltZqU0Np6GiUhqx99NdmYGL4o6l5CEt1iTWt1D9fo7qUi4vX4nvovTR
# DATA H8qwWeAHxXnzaJZ8Fi4Ue6NdgUmZ/BMHV/D2hyxAfEjj6OXnP3J2TuZle2/BjK3jIrXktHAGIA3fltsjRICmxusUZ0ACtBvTYvfl
# DATA SyK9Xt57hAhK3yEf8Fqw9QoQyxVCsfX+HItgPbGklv7RhQW4kl3bsd2qJDWM54Clki3/r6xK9u7vlLSSYidDrcBXi7DuLyWbrpvW
# DATA hnV9P6c4P8yB/lujX46sPLZg/40SAuhzx5SPLcVSa3bQww3uTRkILQnTe0H9BPcTL8gudLS9iN2VhvbyuJdO782NsCTFC0rTX+Ze
# DATA og6mLTjV2Am1gRbWOTcV60JlmfjRJ0nHvwYKXXODqcW3zbWnWOqBzE0y7QwTWC4XQQl9m5ZrfrVO4RIqBcflzx7R9UzUO+FUxgnc
# DATA jNS3SoJRVzjaLpXwibRAzsKyee6ASbJgT/VE23za0+5YogEvEAP5n2OZRIEybeG4vkfoT71LwW0kMxL1JqTo9d/ruAY0LjjNtfby
# DATA C2JltsJSaTF9N1WpDkSK0y9JuPpzN0DKaH607Yswudrcgl+oFrsbDz7c3dtYf9D+eG/v0W770fbO3iJS4JG2uiQvq/o6N4rfX0qG
# DATA c0vtqy2mvybe/VNFmomkUyfJrloZMAM/TMpNtCaARxuQ5v4NC14qtCGGW8bov6hqzRAAl/bKKFZYwtyDVWdVqZlDurhWRqbg+5/p
# DATA gWxfefZH64USLvm6xPU7bM6weCD3se9YQZCQOwYFxzf1ZfrhzvbWXntj6377/vbD9c0tvGLa1iNr5Y/WtzYemGbqjRF60b7BhdKt
# DATA +Cx46AGRXVUxyArr6lZbiLyS9DiCx6rVokNjilhcfNpIs7zSWtR048IMZPjHH7QfPf7gweY9BQo1EIUHhMFHbqrEKifc/SF7a2m4
# DATA 7LuqTlLwDEkRSwL/aed5vhxJ/ab9eJd0cqwIrkYQx7KJRfFGGqpSczZba3E+BZsXtmzLsWe7bmlL8kJEs5KLB0vQdImJalJNUpfc
# DATA DJ4RqhIdCgj4uBYZrm6RH2dm4S3AuSaU3gUuLLyqAUenw7znDBhzZrRvIu4X9TgSZnVHP32QWWg2J8b50gQidrwPli5BA77JQ/gy
# DATA QiuaFZTi3N1qQbOAQD1UWZZKNz7eGl3iS8427R0b+Ey2XCv+urn05mPM36ivg2+4AoAev2yS4vAops6DfbKo0q+MUIm/j/llSqul
# DATA 4PqviCU7l6sZUIyABCNYgen3tYeGRYq9/J7MoKzYBOnzXFfnBPzrtS2Krz0fyk4oiy36C+6H7eqtxDafsgJcXyC5DU6QfPqqhaLO
# DATA bDpK/cCAN7cw2v2W+ijaxVxkWaahtkl7forUsVrbIv6KpPUtdcKSgVtqxpd2fQtcG79wS+b94nZJHQYdNuddnlLjTqCwlaTUFv3X
# DATA svS1HMMJMAJxuuV/SLZFC2DLtweG+azzCVZ/B5oqSN6qOfTOPgzZHLTV5KFymF0Lr4pWWpcwx1IqawhJZvwVnFNV6hpmd/OICz+K
# DATA IS6cIWDhPdVlKxiEPJtJbdOSiXqeYjR09RrswHWibmVAIWroAyZGqjOvQzVHdkC4dk0+9cgWQcJ2WrMDE2opVl7sHqNhdZyf4Jka
# DATA T/rPgcDRz6zUgz5ixYO/HJfshX3bfOc7drhpl6VNieUn4U/ClB26Iwn41L+r4j51S7bhd4wmr0QckHakUqR0D9MzGbuUX2ccjEU+
# DATA zZ6SksN923pJ7sVUckhWfHJJGWFeR5cTF8qgF7tnlgkC9jYemNB9mWV1sIP50r+OLrDWK60F5h+JSOdRjQ8pP3DVyzKql2clEqj+
# DATA jLQTnreLNYT6kS3FawTEZW7u2JW61ZwuJ3bPVWAqg3pMOJ+/GZWi+7eSB5Q7gpOmzgopbM85g9IiGc8OYUXJ450HCWfm43o9kgKC
# DATA MyEBhCd5UTQW0/lwaA8WkpzkA64DMxQSIMjLHoGl8a3y2ZzEVKVVNspMGdKtl0d72BsDb7Hpo40Rqi+ypCoTxcbDrfVP17+70Wbt
# DATA E4CO/ZdjWh3aFjVI5uTeAcqw4IrKUF1WROmK9N8XdmaTL6v92cJGB54FaKEjFekGL6UxkDbdnEoKhj5F9esJI99gNLtgXrFYUjHN
# DATA 8nSnJfnFogRWfxTSnzgtNx8chPza640YCbr76QQPEgtoJvYtrN5BMbAmZregNCbHeX9iIqtFKOZUHS+mkhIHOPeZ0AETvK37Qcse
# DATA uxmjxU0/Xta5dp3wRKoDzdGJWQzOaqmnE6AJJnTXc9qzi7Nx3K0Xn2wH29txynNDc7nsg8RfOXPRi0zpKiL57vBvJ1Iw1kxnBuMi
# DATA EpKVOy8EPxT4naSUC+yq8E57reSernaTox20Uo4rssKZ25ySEGt/l/nJE+KRvr4hW9kodZg6i/xxayhJskp/Y+noMjfDjliOSfAm
# DATA gEie4bAoV3yOegGikfQt4mwvYFDjLVzeHsSqWRUxsiwIF8SGo9/5WEdtd/NlOKST3A7w7uXjQv84nPUHPYmLh+sFqVXQA6Ii6dG1
# DATA 2n663JNUlAIm9vrlLsndjnSg17jslpux1wNQwG3LoBWV3piJd3pnVQHZqqC3eHMrh/oaqdabYQ5Uk7K+AdOo7WPu+PxF3p1NO4cD
# DATA iqvfTKPp49HFkPMHEGbpkRpjwLyMCkmrfSC9//KYteFEoHAySCWw3BAFMNQpPf5oNm3dWF0VBTKXw7AmuKv/3HDrXlzEKcl2S2Gn
# DATA JDv6NXn1KzZmLqvItNc/jnq9mdjZL1XaIc5NLf50/0RqFvS8+zUcRMqNT5c5oUsg7SHZspNBS/RGeXJHpkkcW3HAt2Q8EoOc4Yx9
# DATA 5r1l7JbvyxJ6kUXz60p/qkq9CRtYR+HD/SyCTZFoA5O3dWEmuaAFw2Z8Vhy6BJSQf/6bs8HLsbbJCaM4sBmbEKWuTcSmCoMelcWi
# DATA dfic4gNeEQfkOSmI5bsVnd6DSisVDQa5KsMbSeVvc1XFDaUL6TRztC9WJhw35UtwYdDe6sZozh1E8mTJMiSRkcnvW0Syo3C/jdmQ
# DATA vPRO+gVem9qjZ153oRuVKzxwN3UrG5YkwPImYRJj1dX8TjhtM9ecimS2tg6O7S6YmVzXZqpzJRA3fMuc75Z7oiPiEfsMsDgkZB+w
# DATA sE1K2sUJSzAqrRjZ0ZwhrZgX56QpD80S9ibjsVdZppVt8+hAVAhw5CmKJKdT6A5hpyiXBVgqT8n28Cw/sxM/X5AWm2zCVrybhuMi
# DATA KRskhlKp5VXoxC/JxQi5zr93VPNf/2k1F/kgnZwcUDttnZtdThpUqzLVAFdaPllY1LM9KEHipDan0NWfzEtu3kjsOuzKu0t8xbD4
# DATA hPZVdcwilz4wjux1EdriJtumKYi1jfSBbEPyCKlfcE0MDA1U2LbHnb5ikYH1hdiceVjnFGnc2En5NM+C4Ol7WKIzdX1KSpiVb7up
# DATA WSYyFVdQ8sNQJFpxmOz7FgmQ073rf4N9Y2pZpKKp2PunomF+qUDe9HagntgwkIAi4vDW46xhRW/AFwBTuyVmBrZbnAc3icUPu6ry
# DATA ynd3ndUuAmUHWa1B9L0/yhTVrEimqmspz9QjcRhCVnLtUdkZr6gLdZwAhGJTVPwTsUgJfzS1SN457ikIp87mgMbIX2zYs+Wuumvg
# DATA v2hXb9aHlkbdfgKtjesr7oibB5LC1BYHy4f2KVqsJXfvyZnBiisWwa9QDub/D3yVUha3J/kgB8LrMavY4pTWRRkhHRneTcjVdBl9
# DATA dLqZn8TrPJpUUbSf+oiGZKZZlgpRdJyxbCKliSzZg9j60Ekr4n6mze/luRG5J3+lWuHlAdZvF+2Wa8CRAt2eZ4nFsgw2uhfynJAf
# DATA lwCV++mbAUv19dbANf+cVYnbZUkUF9RGRuQLHfnRUh7MzehtWRIwYqQZ3YDVndhRv1ERKjIikP6XurP/sAv1YpljpR9eyafdFWq1
# DATA YiJGqE2n1xlPJeWlF0sSvx8uqG0oLc/mKEN1jTapskE/ahZ7soP5tewk0lX2tuDI6gVX2YDNpqmTyjtyAw32O9QEpdm8FBNKVxQE
# DATA vC3ONhbVLQUMzUhFWtrzSW5ULoqJPJZX/YKaq6Cn9qBzNppRzJbDyUNes+CBDPhNKWuPXkhwW5YW2woRyz+A7zfoTyDF1pXVUVW6
# DATA N1ldVUnT8oXKKr1hlj1dzq8sp405es1onlpvQ2IpOr3MNzozTpA8K1vIpejt5KUivaA3M7ibPFSXkkUcM9nXsC7JfB52xvYdZF4a
# DATA 0EwXN+Ra16TYZ3LSXEQfJNdFvW0Hnk9kTF/k6FGbIUp3QNAkamwmY1/4sgrlt2FxVzSLU5H80ak4pUm8PlXdqvgaeUutakJOUI3L
# DATA HeBBLV3pjPsrmO97hbPRpmwLxzEYL1ZU3qwxZjlhv3arfnCDjF1tflvz3hHf+xggPoB3L1Vu617e6UlSdgLtyQgAMRr2uzVUmK9d
# DATA 5wxFp8eYjDxocEd/3iyv+M71LmlKXNCPvLSU5eddKn0J7AogFyuwbkVn+jvjCm/av6FE2LZ2LXA2AADHPzoc9c7cBNRqpqQJq2E9
# DATA WilLi9AqT3nulQvAfq2cGJG3jHtqNDy8Va33TUvB2n7xYATHZx0djNCwU6e44IoU6ax7MWoa0rahkowsWz/VhaTYeViVw/0xltj9
# DATA LSd3wRDu31HM5C9QExcR7L09EB5k18VuoB2uSk3ESfI5IQiIvpM8LLxGrlXAGKFVgmW00iJ5/HjzfsOXC6X6MPlbAR3i8bsS+nNz
# DATA 9WZWRRYWR774omvbu7TMugXyugsKWIZdCNvYhAsTykJHshjk+bh2XRhlXHXKwZoSz/pbLySfI/eVslR280ev/gn+/vtXX4kpFFOt
# DATA cpaeWCXoMGj217oYi6o/wWbLNzB/XrHknPn69f/dZBz4xeu/xtBfv1wMri6N6GhDTlcud2lr7DcmePWLMabFqHUmTwtT5A5/IX2V
# DATA kuctpaNOPdUzfdZgexT96eh86QlqJU1IUKRjNcs0MnHdfXUXGmyOtYcRZMEu0PCzzMzcMlsba5jVDUOOskvqcj+TgjgotKK/G+uT
# DATA pzNEn0f0pmbJt612uzfqttuZ9WUDPQM78kkt1TNL0cFhhH4frX1lGdKGIVWpwbbeK9O9tRqqMX000gnhYgPCTRHzPdYp2XjrEZfZ
# DATA BE4PYlzPNi/GvzWSijNdpyxmPSbUVk8JJLBlLXWafheNnanuHC+Hyyc8M9N3WVLpBfoi35Tsdlkbycgszap6g7u6usimWNCWcCbl
# DATA C/gUtsKz36lQr6f5cp/Ec5OSF7E19QwLYjVwag9Gp4FCpQl6QOwnj1xqS/9g66KWORRjOHLzb9a8g4YkV6Ex8kMmGZUp6mXInMmw
# DATA Ax436TylpooknZfxEgtPEx6kgtipSdo5QfvoDyt1BOgTvmO6a5DfvAnyQ66e8stEickDnW3E/s0hzvTbTuYdFhWgItge7LNyUsdh
# DATA aIp82CTDJiUW+bCrMrBK66g7nA4cFubYhD16W1qJmzRG5ALGRelqKXBsmEomRbnv7Wys76kS3Dv3P93xy3HXuRiYGYbvBkXjqEcD
# DATA 2HWh09OUrgY4gisA0WoaR/iihv+py5MH2/c+aW985oqdLreMhIMylpCE35udjAub8M9FGqWiqCf5sEBP7E7R7fdb4k+J5qjhtHU9
# DATA QwYEG9sm17l2m/C13UZ8a7dT44da9J8OZye04fhnZ9DY3fxob2PnYT0xvz9+/Mj20uLn/E+NO9BVKK+14ZpPrn39aU1dThxBhzmi
# DATA LZfUbHFUy6if5Gcsikakcha/ds+ACp9svOhPLXutlwow5850Hpp74sBOeC4jeWJcpsLmXv2DEVX1ZUTLrYHLRNR9b47LHiWmshOh
# DATA SFoYDKP83asvKcvkH/3hfxf830ln8oNDoBvjs69vjFX4362bN+lf+J/3740bN9+7pZ7J8/feu3Xrj5LVbwIAM3QXhiH/J93/b11Z
# DATA mRWTlcP+cCUfPk/GZ8BHhzeWrl69upN3enDeCT3gjo5pgSjNBzlz0829SKbHk9Hs6XEsgAraN6CXJeFxSo5Xv9GuhFQGKVZvqp7C
# DATA 1Z3uz/ITrnHHcOFWP5ELqL9HxRI5m+BFDJooVoqStmoy0YMBlVV/4pjqb/s67z1z5upq6vTTWb/HcxCCqeZAF0ug8nBbBsbSHcCC
# DATA Em1P5duvvlrq6w4sWu7hugy4GEJAajgZY2Glfg9e2DWP2PWEBAAJMTLO6ku2e2d1PXOKqwU+VEx7/WGjX3Sm07Na6CDnriB9yE6g
# DATA iRXcBN1O+uiizrL0aEjl3Tqcr/xEfd9MXElYpiRb35B/a7xs4lG8cuY0/eF4NlUvNXi3Rjs5q8h9tSoqVtQ70a7K0jgWhd+0pXkN
# DATA 7yt0UwOpZYzmDhQiT4qnAH44DoDydSzuCGPMhQ8OrPuHP9B0nfdu48Gh43LEoUak38LwLrOY9XHfzLDd7g/703ZbZsbK2dEzQITU
# DATA ydpilM18XdaxdjhXx7lb6rsrB8mXrPXWSRTOtVrNBOeh7c0tee8WvOeq8Pynqgof9Rj0YPQYnnUMDEjeHM2m1hkAeOu+Vc9pfD2t
# DATA lkpxQWYLM3u90LXr7zVW4f+t4WKpgji2wR/N5lp6vsiMd/KT0VRoXaFu9BydwFvbSbg0+e7ux8l0NsSV4WHAFqkdXjQ4atBe0l+0
# DATA obyDuqr7Csrt9ML9SvCQXN8+W/5wNDntTHp5b/nRZITehonZTvst/IXvDATOGXamqMsCAJJyAefuhBYydlgHFMVtc/7sY6dTVJC6
# DATA BBXn4gmM5R+V1C7O506UGBWMsuCCDppjCve0wjZXxI/p2jUbjudOpmG9GS4uSNv9dJ2Lvf5AouRRwfhBDtfXCdE087lfU9p3tCXD
# DATA RWktUvmo5h9o8fXFj4kuIlh4T6z7Eb3NGtI2i6/jHhchX96TdMouoF4sn56eUs3NZT0q5zM3I4aQdUz1wENyoNCIVhOMmKzdsLK3
# DATA 4En9aGNPrKlr2QIusoAoIYbtWNiD8EGrHaEOArCF/9Fku6XJt5MOJbSB0JXXwmu+WhNDUDaxm/OMYm61e9ckdeO6MkhZdqkysxTm
# DATA fpaOsuRu4n87z1rkEy8U4dRssAYxXEQnT/MSDy9hy05xV55JzH/4QkYi7UDGEkTUulNlJQzzsLrZgTR+eT0jjbt5/f168u7qdfzP
# DATA DfzPzXNqphD2TnI9PrRtygEaoj7ISnc/iFqftzGEzMlRpz/Ie03iGInynDWLyOzAtchG1KI2qnqyx8gbs1hVAO/3DhX4ZJiTxlYA
# DATA cxvNhugwcQJNu8mj7d09xApyNfQj+nBycLs7GXN8kTHGhLXaaxRJfwSIPnUKOubFbICHuDdtqBsL5eXzuq5jA3z2Axi9MZt2Y6qs
# DATA 0s76xYgLHHNnDYnzr6XfQ9b7zupqc3XVizbgvhrTH6AlIh6zpYeTtqpX/qYVnbCcL/miU6gWNb91w8w5M/OVqcKkv2fZFYfP8wnI
# DATA oQU6Dxd/Ouv0UKYbTTtc/BVThXT6Q7Y7aJ9ivPk5LF5qu2IvbEFX4qiVakLuMhOA6mwwoOT0tUm6v778vc7yD1aX328vH7y8Ub9x
# DATA 6xy+8SJ6S+VTFnl7o5yZ9VF/StJ7z+T5TxgOHmJOcviQIo2sms/tk86YBBS+E6GAsn5vb/O7G2RmgJsX3J3QaSi9v7m7/sGDjfsk
# DATA h/VP4D5Jjx9sPtzc46f5izHakvDpxmePNnf46WjYPubqYaYLXc/LwE7cV3TxDDO7uRAZPhuOTodKL5ConpY4LccJZmeEcXpUOJ03
# DATA XVyzgBu3qQHnYFvN6l4L/Kw9nXSOjvpd1cbe1tXkTouHwD/eX119b+3996+/e/O9m6vvv7+mbi3UimYQaTRvdZtDcnlNZBaAuzO8
# DATA wRZ6E9G5+OkZyWaRlbURe6dt1YwXkQ5H/DzNGrPxGGRhkx9M9advKFvb7Z2NXaC+sJf31z/Hfz7d2PgE/324vbX3Mf7x+cb6jn1Z
# DATA KduoAkYbTdBBm4ZPzLTYZ6gzwUNH2QMOghkhF6CBbNOtXr2Z523dj8rmT58lh3l3hKkJdEP7GEhqdsa4fYTkvkLJgwMbW81jmpDG
# DATA bmOg8Aff3mp/vP3gPvZ/ViTqDNwmq99zPq7I13qi1dY3OEyLnp8aOmIIFFvUNY3imqy423Zeke/lkxEw0M6wSDBGlg6sJBaxSUUj
# DATA 2Xhx3JkV5DXf7XLZlRP4nfAAiRzwhnPBRWS+2/IH1QcOoLnm+84InAmnDIVR5OM8HlVFG6MbVTht87DLfM6c+5NCkSs2jnj+Zv6W
# DATA 7SjYMtCxU4M3t00aneRoNp3RVg3RJlck5HRr9Er29TqGqsaCh9OuwKHHBXopcdEmEGiSH8Dm3gZ5eQrXep7iSecsgVGHzAs6A8oA
# DATA kRRjFPgV7eg8JVfUJYcVvzRsqyme0grFVYl7TdvX8QJr5Aw+D/wq5bozhgbJY2WNuQ7Ebnnt+vKNtb3rN5rvvg//970goUYqM32A
# DATA u/kBxozCeELCnXe7inA0NWDRY4JY2CbSx2FnsIt8nRIjobhKVTPRqatG/D7LgpRfqWXGQ/9rvRIghZKlM41xLtY+99qdaRqIafvq
# DATA 7TonlPZhZ31r1fLrUwIVM4I8S+1qQTOLmLbQPb4mrbJkGfb0+QDDQQlqo++zh0Bx3OmNTjFctLCWYbq5CPkeo2anOxo0rbMgIhdp
# DATA XSU9EWufLWcG9R1IXVRcqK4CjjEIs2ZmzV4O9PMxbBzqnWrWUpSmzyzwkXpCLe2les2LwjR1U0youSnWJ/D0g1m8+4JSeEvrfdUL
# DATA +/zxKjO/ckgkzLJao63nZtSQrsrRqs1noOaOoGbqnga+hmRuNnOc47dJtoHbPrfAXzeuLzLnR2quWh/riKq2mCrRPPAniaqTXEox
# DATA uqRTjhIvEU9RYCoItio+s61REqKwrdm16wdZUr+TBqdcq21kWcsJqg3vFfHIGpS701KnqpyA8Of+8tqBjyeV14a1W/VbN/HeAMNl
# DATA i2yMHXTNalyl7+skxTGaiRAjWGc8yJ92umcRT1kBYLg9KXVBeEeRorPD8PpW15xN+9dRtS65iaFtZtjLe7KabyX39NYkIBQBskxJ
# DATA Ram81pL8Oazh9Djn/k9Ic0McuIMZsdAlCiUYuZDT/ZEpUT8f9EjKdK5s5uCEZMWlHERN1WoNv6zHGFgZ5zrQRFHycfOsHJIkbxRc
# DATA 2Iqg0Ax9LlGqUW8pObh/3ybg06VVZ7qOsu91qiJzxeZQul+7SWC2M30DcPpPh8SOXhYAWcYEV7VROLVIC/Zhofxl+vBEmTilKj23
# DATA EQo5nplh9KMDIlpqWiYISZGfNg5a64z7ztVbkUl4rrS6NdI+YZQhRluQmXnl8GxZ4Q7FZjg0AUUyHTTWOcrRMGbMBHbWF2P6tB3y
# DATA tZXUVshb+TF4KbAtgINt5jG8Dqu47iEeLRVvU5CemeRFtO+QZQdLcLMtA2FpePTo6KjILTX5aj1ZYy8It1OVbWwurL7DPbaU5pB/
# DATA UnalPybhTr/h7l3GRjJuPAMQveIUovsp/XKrNDovCLnpizAgAhsaFQ6l6MGaF4tRVQK/OB+onKxwmSNDNO3QbdYGqoedhFIZJnDv
# DATA 7o96qRdPiC7Gkot1X2ZzEManhiqnjBPI+Wai8nnfn7GxJBdRjIemkMaCkrrhHHTdSC8YMx+iL2ktNo/sNsNC3V3wR+ZXUqUWFE9N
# DATA W+LO+RCE4mc+K3QAgtO0urkb66VMnaJcINWyeY8M57f6vRJML97pBnUhd1BUeudonBKdBrn0O/nGxb9pmUdWuQxeyuKa6rQK4jZ5
# DATA DucOxaAmKkncbOg59lOQHvuEzqbj2bSsnmWZPZm9YfSUSRuAe3CItmTo53CE3jTYW1pSqNwZHOjaaPBcGf50W0muwTmTC0nvRw7f
# DATA KotXPfEzb/SPrO/tRZGj8fCsZr0FXoD9Z4uoVGFdcINP0E5whhcZBwAqgq5odI9hQjWLyFpTE3Rqoa8Er5+ftLW3gy35Ws0cjoT2
# DATA d8vdhrPu3nu8u9def7TZ3tv+ZGMLieuOKtxKPlBsHk50QUalIm45XT1c3/neB+tb7ce7Gztb6w9J/aJ0pp0eCE/Qg3bpsYpRajE+
# DATA 3t2j9d3dT7d37tvdqU9wThZwtFOB/NQsAyU0zTNoLivUVB8LUU+oP+07XVOPdi5WeeKvKBNgHHubO2K+QFf/goKIjQIsyrj6Ikos
# DATA 8yeY18Ow5/2070ka9mUE0dDIP62WcvDmL9rUoRF8uP9svhqYP+f25kZF5wX76dlVfg3Th7W6YoK6d1tITPMj1tsu+j+wsszV2VJZ
# DATA iLCwb0RWxaZojIpIznHnDA21dVu161pfIsCRh0bfqVyn1Z0M7hZ4LfOtvhwq4u4uy3jWg7qakyX7HwTZpHVntvylctCpS4tqpLvM
# DATA Fua9FiUgUHIONLb09/pHRznlPOMbwW0adAQwQ14CEq/HjcnHXhevl6nQsRDYpwr48FD9acfWNKPLtZJ2Kzuuuww3DlH5e9cTdOAo
# DATA df2m7gipzJS9A+4LFBjCkHeonlQyz1HcnaHSPSobipBoBmt6Xsqg7TTShi3ziUh59gg0+gOeEKJSjdamj7nnSqmHdqUjERSayUsj
# DATA ZJyjdNjpncFDuMFSgOls/6rakKtc7WmmUkxgc6Xb5VodXRBP+NM5n6GiDtj2tJDhefrZeWpPkZQ35BUoZINrg0AXTW34N4V8NE/m
# DATA vubRsEeTHGbw9Hiq7eY2R4T7OgvPjWSHLB+J2QY3iqc3OWuD0OMHZKT3YffguY4KZMM8k8Hw6Lhx/jrC5gwIK66ZnTrTe7ZrMRnz
# DATA p8dwSHBq3yFMT+ADZHNkXzhDhbU/rXuIoIPy9WJAmTUZkT5QMS/aYVRhH5BSVDZcPWAw0i9TG4fSZMi+2xc1IgZoA+UiS0ImDm4r
# DATA M3aELJbTdZP2sZrWGpfaSErH6KWu1N3Kk6BKhAc+rIYiB90ILXNxMz7at5J145uE9hWQfwcjYLeiY0p0Yhb2QCdHYkxaMuz2MSc2
# DATA JQ1PDkFA7Q3O+A7YiA7kxGe/OYjjYFbXXsW95HUV8yo/yvdkvazNxtjnPuL3JMfzN9bnfDoy8IgG9yOqayuIKb8eromLbC4+ddW1
# DATA OTOVncdc5uazbnXbBzYEbEUvm8iO4tdOrqkY7pUwSbUAOeMHUXYpsnCEPVrcO8LgRBkqLI6HKuWGux+vX3/31u7jh7vk18J1viQM
# DATA olEcd+BlbeyleT3OX/T6T/F4kponIeYx5iKR8PvJMGVzEEnApI+3bm5PB6PDWnpNSH+WuTyUKXJPuJiA6aqg0NUDZHU2Z7Qb6efc
# DATA TLm1OW34ITYwXMffi7mMrjMhnTWbv24nFrhJr1TQ0DN4jNZ3Eb2ET4Hkx8d01KNDlUZD0S8VhR7GNJM8hA61qR8KfjvS3CI70W9K
# DATA RnGvUguNxJqDRQegq8syXl1UcDt5zgHQOgD21hrc0GODkJQWhofbvl9Kd2g6s16XTQfEk2VOzhaL647N5IzMBKVR4OEH6ia0LDeh
# DATA qq9VVHc0oBsxbY205O4dEB+9u7pqyQ8qONsAu5ms/bcf/W/voh8g3ze1TTFyp9N1WySqdm5067yg0wveRazIVHIf/je721v3KRd1
# DATA 6VWFCc7lbhz6qSYyVMOCpUqSL1Fvw156DcvMZREAGh6kYUxzCl20JBwKhs3KA2nX/iXEm/p1Qr75+M/3Vm++d9ON/1xbW7v57h/i
# DATA P3+/8Z/bp8NkNARhekoZnXp58nTWmfQSslfcTp7l+ZiinPCAAQ+hlArkl3JmfKCew4HE5tFIULrhSY0tK4RTnnBaBh2XCUdxOFI/
# DATA +mOpwPfmkaHHg/yF+TGb9gf617SjYz1NwRsdR5qfjJFULC3toYthomoeop6Yc98RtNKlne3tPaWp58yput0ypdHTuUmypfsbH64/
# DATA frDX3v50a2OnLV+mK6Px1HyULj3e2vR6LIgo9eTfsgEaKg1WtnRve2tvZ/tB+9HONmYSdHubHZ2u2OXuGj2/R9yiyQhnvLu5t3HZ
# DATA XgoW2O892NzY2rv0VAZ9Dgl8uP5ZGztof/D53sYuOkWaQBn9Ep+DCE0gbO9tfEbwTdP9x8P+9GDpviXNGaU/ob5os2hPl9bxStoa
# DATA 5tPT0eQZygcN8QjqYXmAiYLz0gfkmNU6AVmmTwZsabe0L8UGD5aQZ7bgwoh18pY2XuTdXXQ7bOkzKecxqUKcFZoV0G6VVnaJXSpp
# DATA msipWiDzLO1vclLcg6VPO8jrPjiLTAxgobZ048PNzxA6+wYSWwgJinU8eIKVawdYqUM9AmZ6iDv6ZGgLxZwvosdA1C3wBBWtVG39
# DATA +qNHOJI30D3a2SI1CCJTOkr3X5ovz925MD4ke/cexSci8bjSjM0WZkLGyHcNRSe3GhZFlTkpU9k5wq3Wxd+R7CEhaEjNpItuZ4w+
# DATA rG2WuflhRTFUHp3+axfjUrcUwUAnukW7mmoa2eiP205LqvfV705tu5MJKcGbdf/FIKe0PasJ5U+nF/2iTQjT7RRT9/GMCorSDcq/
# DATA rdkJC9cTadaVkN/NR9gPwG+YT21Xo9Qxv6JQyGNluoIgbC0aM6ETHUDPmT7VQvkd6+k6J/0BuQL3x7coijFtpmz2N5k7++PUHvMI
# DATA DgLb5fs4t5dE48+Tly+XEiqALbIl/qZLEEqNqKY6Ho2U3Aki5WiCPlTLa6twD0Er7hnh23h6G77qd0/G/GkO16FlFf31/Rk8HsON
# DATA R5o8v1Xd6PxczQh/84T6/SO6+18djK7KiPD0JcPhPCkQL5KXtPpz8743GY3t/o44drhkjept9SqhN/g/JCpq47iAKYG2NpkNcmWM
# DATA swxKeIjS4dGUY184/Jg+4MRrOT6g/VCn00Vj1VODt5IC/ygjf1m3Rep2ZH3oY/MOJ3pQernOkL1XqZxuAn1zdyqRT2dY8EUR40WO
# DATA 0l5OnhAhWj3hfMOxidMRlML0qNwhkOnbnVrOcpf+e0T/TYVQWeNn4RcVbaU0Uxcui6f9YW90WsMQWPlbewuuEz3q6VXDLNkbuTsY
# DATA oQM/eQvCqu7lExANiWCgHInx5ImQy6Q7get0LmWUGS5vvP3UNLqFXC3yDXDgcnhgURUA29YoGZ2i3x7L0n00SxNbRo0u8Am2OyvO
# DATA XgDx62PmN0wv1jCEGiSMzoS8VP/kSXHNnH/48eQl6mUICHCBBX6Bep3GQ5AqNx9sbm2UFh6MgaYgYHtATwkzJGfgXJiJ2sPCoJjT
# DATA pBVJ83gMl3k6sgmX/BBAkY0FbekqRwTTErKjTgs+GIkqM9Swk32WIX3NzVqG1QcS9sWzKL5eLNBBpoL4ui0S3u3kaNB5WijWfBsI
# DATA 3hMrEJ77hQ3O8c4x87kJ84lpd5z06Erxr81gTEHtvrLwEDNBoWBAPntzNitF1Ei/TfGZ52n8+EQ3yh4UoHS5EQVG+Ofauyc8B0Vs
# DATA 7FSsIqKIMxKmo9OuVuTQXeVdZUsbO/kRF3cnLyrLf+qoV6fb22jSIR8qdZNrnDzD29MYleMtGoq9pSgqFUSiVtogXFyOpaT1MuUd
# DATA 9UyGPOzby5CHo/GaWXTTb7Xbk54gQ8JpoQN5TRuTjpbSygzOnBM4KtgXXoq/6e88Uw40kwKPpoUqYogZFKUaGuUXkdyJUkO6dYl7
# DATA n9lWPFZWr5lyjOhznXkd1Wma4K9b7757490qBFCOCHw7sfwOYYboFkWX/cbpcR8IaQrP3CBieFBao5UXHbjEqeeMNsFriZ3wmpDX
# DATA XORrpGO1DP5pz2ANVyjJE9zQcvg1pz0FLf5xsjpavX69Cj6Ph+gtnTz+8NPE2i/Vrx2dwQOFhd5P8mlHcpWoRjwNn/zj08Zue3N3
# DATA Z+OjmvpKzZVWYz8sWbD/XbjGN1gnH/Gv+75LDrccrWVARsY8vCNyoUYf3OwU4oAXIaANB2vXvVqOZX3UVJyYa6J2w17gmwIuqXmN
# DATA AUIyZ7q/uvz+wcu1+rvnK8CtnqC1hfvKKikwQlxmQvneZ8MTgQ7bcosYIcV0X/qce5GjzCW4R0WVxU/GJh/vJKnMM/Nrw9TgWHO2
# DATA 55TqlKvqRrE9L/8ak/Yv8BWZ0Q3Q47l+TLdWmWLD2RcdS6IZadeFiC+Sz9yZYDi5ytP/NaygdBVxxwEPIQQn39Ke2zndRd+p64Hi
# DATA 1blOLKW4JA/UGlQUz09Gz3Mn2cVlOZRklm0aYlChF6Hpk38wuQRQVCs+ykKDJdrs+R3+uq78v4lxj2P8mr4aazZt/A+4l0XYNlFQ
# DATA ARN/FrKkfzkcWC/U4UqaV+j9hDtRW+1pFcX/741J+++Ifd1F7nUB9h0H0jymahm2gcVRPhwn0POJz/Hv8TBPPMWyPHXY/SPaCjEO
# DATA 1JBPdpaP1pc/bDRXDt7JFOOvGQZa+06zbn5l38l8jurvCs1yLoxC4FRyXB+TFHWgwfbXDrxUQ0ifWIQwH11pCW3BOzdTkJPOmNMo
# DATA cTfXD1TAbR0di+gL7/QvvprDfDBCj/bpCCYymh6TRzwpTmwvfKC5MUOC0FqTdRCu4to3P0J+HcZxrbYfYWwHFmRI/NqnYuea2aEF
# DATA MjWB9+l0RLxweJZqVgT/zaxEiGS5sQ/uXOZLyxBeJKtwS7DO4e4ep5WISRUP9LUxXr1uZx0as+IyIa8vkE7mSVdh9yWgmit9uOHV
# DATA ZGWzb9j6XJA1PDglzaULz8iDMRq9AHLnFyVKoufXdxCUjuviV4gHFoRnkWSyuOS84EYaZFyojo5Cd0/cikBZJLBB3hnOxu0xFfPk
# DATA JI/Kh9E5u/hO16S2SxVxXCMrkExJb8oV0GiIPYh1PtOigmkfKYYkM6Kvmgjm6fG5lXxDl0+mbBvXJuieXORcPkkkhiJjxc1BRUwP
# DATA pXdrmd4aA495C5yxROLWaPohOmFEvKyDTBqSI4j4/YOtT2o4jub1cwh0AAIRsgAKep7ndsYMkrF0zKKBDJ0O1JtNzGbaM9SzEmED
# DATA rZHBiXWmrsUNFT5UC0ejgAN7ShyB4HSiYfPdvc+yLD6s34UjQ93f3HFhGu+EQ6O9jmqBNOb0lFCRd35AVApXtmY/FeHK9YjIsgvv
# DATA K3Fee3NiOyzHFUHrnVXKd8pnlSPPvQk5BzY44BE+EK96QgNITZPtrQef+1VNzO+tD7AGiUOfKs6Nn2u0qhjK5DCm65XDi9/QqSXO
# DATA gv8ZjmpZtfxduuPWUUiimL8odkTSiS2GER6xsxIWa8m7xtHZTmpbifbGptnCw9+zMVFnrPVmIBtFV4seuZnCbXl6tPxtk4NSkKt7
# DATA 3B/0JoI0gn+VnMWwZJuDhOKYTEGCNtUwJrWewp2Cjs+Exyc3WODfTjId5B1UTxr5RvDWzgssg2SYG077N5VFVjhQ3QNAwsXgzNnW
# DATA IrKvejGKo9LMGm7xuwCI9IUNRf5KrtpHI5SR1cW8EOYdGXOS60hL+u1stmrhiwcgyPjJXklLIXmVSiwLnP7jIkYFzf2NWcEpreBO
# DATA i4yStRjCoY9fHOHkTDnElDwCVzgFTq4iStZu3fj2TROxj58F4r5Py3By405/UlB54SKW8dZK8y55c+oqTcqQ4tpCtJQMOtzFApho
# DATA pcVgKy9XDaeQUV/7ynmPMOuOk5MqyHqk00zmbmFYdsUaHWIZhjYtvY2OLC360znidgYdLoZNWXQWwQprFb4PEzwSpCD7P4v+Nfx7
# DATA 0sYKVgZfyV6un1cNy4L+AJYBmCjOU0WyvExfcwFCyaZwyhn6UVPuoB8damsSDSMZB1hpUktkDpA9JF+yxEvH2GBVwqYRd2h+pETC
# DATA nwGypo5HllJRUC+qFuJBphMNTTvd47akhrRWROpZ3PPLwHeHu5PeKyEc4o6MS852WdzYku5zgrGDfZNobLV+6/p56k+7Gu1k2eob
# DATA b9PfwoazcqVLoavc7Qob+lP4Q0ZlnCCRCAOmsDEFv8HUGsVxGkpzWmfnkDjuwaFqIqo9HvZ1CEkQ96u2SiagYnZ6TVsHxvnrS8OS
# DATA y3QlViuspY06c27K+i16VkN3eGBVhR08pSbBOqnFJ6gmVEM+T93TMblBmXjw537zOqVY2k899/3DTnH8ZCi+O8lyPnsypAQ+Di1F
# DATA RORuUEVHaU5RPsEsonk3STWy6ja4Lm6BmoEsUsKR1xIFLMbt4q2mpfvbf7ep0u85CEHJQ8gigU75ojyUz03X8IppGTfC/6pGqMgo
# DATA +i/E13Y8G3anM47k7R53JkUrvf3HP7xzt5alXm9oYpnmxRhdE2lU6B778FrhKDnlgyavceemii5TNWommYxoKWIn8U+9TOPgnVQq
# DATA vEQvhyX/ow+cbfuWpDz8V6TF4LQv+PvfOb8X7R8nPJqgzNXB0k24oDtYeYKUGuqZ7jij55LfUJ4V/k2zFE08VJGDbkjcBTFNXA2Z
# DATA z2k6BdeGQbEiL+mkyN+GdPO06VS14FTJ+7qQLycG1QynXQb2U99dn/zMNlOi/TVFCmdHp23lqU+JNnSNYD1dfoquWf4M/JmSRY5N
# DATA 9EQJ+O+LwQvlH66XQ0GOy/hb4prVnPHfZbzuIgnn2cERm5Y2JedPaqvyB6rczjGw8qKGvRyhaK2Ir0zHfXKYw7d36K0gV9PNWEfw
# DATA oGYHiIG8KFbp4KfvoC3S/pze2Z9hE9p3+nTf6dHPBsftW8n1CuW4XrO6vTg9ZvEO19QGVzBD3GdmPNV+yR6r8dLksTDjJExTw8S5
# DATA ieYkzB7Q4YJIL6mQ9WIzCTV30nQJc94mj9eJOy2eBzynYC1dgfh0glCb0C4pvkgbE1zm6cQoEd2W+DrjPnuCNL8+4XcKdPAZiPGm
# DATA 85hwq0+t0zpqrQhahXKxnwgUNuyjGTvha2FCD44JMInhWHnPdcdhnFk81SjmjOfctE+jA2EOVxH0tXDsR6upZDKyKfpGQMfQh0v0
# DATA 1nrpqXSGmFgHbph9Tt1Gl3U1oVRsJ4/ItUBVwbArDyv/CL5xOM2D5MG24M9uIZTTUuVOFOeJu8Z3wtFYjDP29PfcJNTXlmsG7p7p
# DATA cJ4l1apngXBOnDU4qjl7e5wcXDUeiqsBqUYqabeeJamsIw1RUxnoneegsNopk3eNDffRRZStIVYOh4Zl2VBIEqOSbAVm5gLhxj5C
# DATA OO5tM6ERJ6BJl6J91mKdppXHn7hHiWDmorueo+RGkLNsHSKaJp/4C9Kd3xvcSlHA3mJdJoz4BF+8iy7IJErRshTOMg46lzJRbPNt
# DATA tNUK2UCHieHIQy9PvcjW2EJxHcvrUEXfnYyeY2YBrfnldCbWA/QI9S+9dhRtHZ1i1MV3zOnBWq6C02I2NAOcKzLeLHMUL24uYzNX
# DATA raHpT/NSpNBjI4rxnFuJHRoqhcmkmW07DsQhAomShrzF1uY5CGZZpaxF0NWlO8TXW5xGLIzSy1EyBX63oor09fpWssE0VGGFEJL4
# DATA UW8f3VBmaye1cNeXJFFxdwWH5Ug5CqqmvNcdM0JSbu7AR1MTXjWtVuIGzS5m9I9ldvI2z1+h2T4TkZtlC2V88raOw31je6cIHLWv
# DATA 3DNl6kbPIX9r3Ij3yN7IdxfZHIdWhFvju1f5uks3VRojaNvMv5aWeKaV+ICkc6/4R+kF/ETm9hailDiCCWaVe2K7OKsW3AqAsAhC
# DATA +vtaC5ywxMsm5oNV5ip2SRT2nNYiOMzQXpmPytqowetVicMKnyMNOsNSbqTYVd3iQguwsiUVo+TXBrMU+oGQLgMFQzomL21/xSuH
# DATA mLkmo3GftH6Yk6GBGi1KVFSjnyqHWaNn17VBjwEQP4NepS/b+TXu8jnJB52zZcdfcxn9NRuYtzNlr5yGm7rOdsdMZBLae3iesw16
# DATA JSrfynJfH4nX92P35c9af2wKLaKOKG2kxO/hB5nkxlIgfRw4B8UUamVeQaY3kv7VPNB7CaNmQKC/Sc4EY/yT9D/cwqoC2eAwy2we
# DATA WGgXYLVi1TySbXnZH583MNpwKayl65B0al5Pbq6+f8tespaZjlKdZ+PJUOfWeDQqJL9GgXoOGChZPqrOr+HOyya0YW4BH2BA1W55
# DATA OQaUuxyS+ElFfGjtO00KEf2hBNtnQQy/CdeBXT9PQgYA3Zv40ps3b0hgaSKq7OTqpLvc7UAXsFyvt2VoftWh3GgqBdr8vDPpd2g3
# DATA anODWwFNZKoCl/PEnU8VzzpKu1OhOlR5RSzvXJOxciWwU+H0qXBl2+ASniJ1kxV0Vy/9S7BDPlLYl1Ri8ZE2ZS/X6mSyU/WR/SEN
# DATA wCLIcZN1lWP8u/o4OTNstbztcCrZ2MO6h9AHgmPm6Ed9t+h82dyZJuJ0FIa3Fg0MZgemuM+d0BEKJdeKmUYYLLojnXQmyEfRR5zp
# DATA B3F74gsax5qIWb6CqDgGIHc5VP8w13lU0wtcL45AXMAhmTdWmfB4PoCGKuR02A/IFzI433uD2zEvpPxElmMQQVVmgu8zq6AhfhYV
# DATA XH0RBRMdJb5wUmYiPc4HY8eE7DihGFuGmr20L7tS1vi9a7uKph97Mvwa8o8hMcDGAZZdrc7gBZMhwwIvLtrBBXJ8Ob1lsYMjW1UC
# DATA 5gXvwTzZBfY4OqblX+RIo6VC3tLSv/bSttlC6mDU1cH6kj7tqDucDtikDi/b4gSqxsdnaegspZvqEh+hO6huIz6h93Y21veUC+jO
# DATA /U935rmHogHjljJguGEInjunGf/37cvpOtZe1KkTQYaJeRXkbA9A2qfGEe2g7fHKzxFe7Y3PTPMzdN2K5yHA1AZoHXTAFlevtTkg
# DATA QgU/FK7vjnoaNcpeInKyPKOLxPeog2PFMxdNGqmPIVaayHhXlLqSimIzroyZvYYf2nIXXDV0QAqDDCg+hz/VYpavFpcaM3e61upl
# DATA /J+U922V49OlLWpLFZYHW89m6T21YW8peOVfXy/inHYBZbgYNLdGtqtfqAAPxYzbJljiWR+Ibejf6OTBaderL+946/f3OAuBVnae
# DATA fO+p24locvaDpY1Chb9eAmIqz+0gi3oY0Md1U2VhcdOtj6w937XBzqPu+4FU60aMQ3aMP81DnmoEqsCRKkBW4sIbArEckOXAjMyi
# DATA jPX7WFkCbzegsTABMyGlXjjh1uXIs8yE1EtlcZXDWsqpVLvTAVHmfqEykC2DQEfKxflJVi3hzMp6l6aXOai23gvdkRuo23yWnxU1
# DATA m0PGOEZpWGdkmR0YfrgM9yqsVuIObkKUYAa1ebq6ujehaJERU4RgckJqtKVI7RDJJF5SuMEuidOgFMHqRl+jX42Nre2Nrb16on/t
# DATA bTx8tPe5frDx2ebuXlU1jnJSyQfAs4nyBgK55xhl7dbC+cl0vnFVjcaloJJ5D5O9qbhem4XXdR4K1tEzAzAn385NWpH34feQcQmG
# DATA RNE+SMhAFw4nS02l0YGbB3kZSH72Xtli9JwsNSwM8/b5ZQipVy6daKojeoUTtbPv8/5oVrQjsQfRe5WdooD0uPFWGjikQ5SgDAcP
# DATA KOuBPXiZbcqycsmXyheH+nZeuWtSXk6xcYy7ExYssVzPCScX+yhRzkn8jTMtVIoFcqXnjcWnq+UmhnWW8IaJJZGgkjUkuJXXk2hQ
# DATA DlLEg8BiQd24Ef7lKe0WQFcrC8aIgrRecjQyVz738krZkWsmZVQ4P+W5ycUtjDkyyC3jx+g7COTrJ/ze4il1nC78WPgI7Akx2m2E
# DATA Q7vtHqlAmnsphtemNgga54lmYme1c89O050VvDbY27TQ9twVdNyj07LxmzN6hafCs/V7uKCsx26jg+CEhU1K4OggLJGr3uxkLBbB
# DATA zIc+qyu1YvIyckTYMh+qA3hZcYqTCNvu45F0A4H44eGjJXoEegv3Sq8tBJSetEFxcLGkWHIcKiuvLSypVVuhrWQR9hR9ad4GmkIY
# DATA SRFrI2xp9mFfdQ/L3ycqV77ASkF63oZHqPCiGFfyqZ3RyynwRLWcLlXlid57FYM4j7JT5ohEOl404Z2sHyRFSqihdDmp0JbeMlMq
# DATA 0gmhl/Sy+E7zd8jj0rrlnK9/kIKNon/6U2sQnW3soGLayzJoZROikstj9jcLqz+tVn4M91L/U6zQFG/cH5JCP/igaoBAOVW2UCdO
# DATA TtVs4raxwk1UYkml8m7pLQhVEiR9cPlcEkHKIs2crFkowTbLqwylOyISednxI/OycceuRslXATvulEuGG4HKFUmChDUSTWLEqnBJ
# DATA /lw8xLWTODihmt5MdPVhjn5cYDC867lHSE6WGygS7iE1Yndldw6Oizp/V6kUnKcumq8yeitqo4jSRqF3wxHIS+TwMCgge0P/Nxd2
# DATA kv5rf/XAK+7lOMyTbEQjEeNZ1R0ajXccZdQ48jOmgKrGWI9WmhQylfeyeJJg38iF+fKP+i8wCgZmvMybamV9eT7q9woyxKyQcXYC
# DATA vLpIOt3JqDAZ4idFo/Q2/Q3ccNWwF75/X3puCA/LtOdYBxc17znmPC+FC3ZUlqfbNnxJBq64ySuCSczu496j+5xDASVKnU2hFkNg
# DATA YYBKQXOkmhsrCQb2mtuYPnSkPjJMKDgPOnFpKRMgn4I5xyNOAi+k9PAJpC4LbVGryrwBWjXgr8TSD1C8jUOHREFYScaai1BW5eZ5
# DATA 6eJZdmfVhksLStjQTgldnpjXu2K73sf1eFxTRXq8aHvjIfpmd8woypEU6yGalYi+lM4rf5MFCffbQ+LKetp8MP1dqFzE/ER6ZbAp
# DATA DxFZQNVdcv756vK2D753nWcZ2vOUr8ATEv/KbkLeJts1bQKarbtYoF6qlEj9l1D/kRydEHO+ptqfc+t/rq1ev7X6rlf/c/X6ezf/
# DATA UP/zm/ifX5RT/S6mF6vP2cUbehGt1inly/XP6cnggnU768mj2SR/hMk9Ssp45l1g0EW0dOeZfoxFk+Fw31vfW3+w/VH70frex4p5
# DATA Gx2ysWqm+my0gZl3BqOn7IaH3laqD1Vs8rpUmrQLTj5c39r8cGN3z1SkRF9PeoVWyAfr/PQWP6KwOFWj8tbNsJ4lVnqweifL5ebW
# DATA R/obeO++UB/euhmZnG51f+MRgeHbS7t7MKP21vpD8oVs6FotTMKX/s32452t9QeRBstW/TBpTGJypCv27NvZuLex+WhPNzA9HXa6
# DATA z2Zj6WT7wf327t7jDzDhTnrnSm9ESEYIdPcO/jcZdIZPW1fz4dW7dzC7OCUoKfJp6yrl/4OnFCd1V8IA7qzwzztj9QTFaeMkemdl
# DATA fPfOCnWPTv6b9ze29jY/3NzY4QiS7uhk3EceRXmbVNImytl0873zJ98D1Ph447NI2yNK+H3rJrfZ2/5kY6u01Y3r3Grjs72Nrd3N
# DATA 7a1dMl00cFYU9NEtCvr3+/xP8ZxqpzemL6bymESttPFC2p/mh3BU+0fAvtNzwP7uoAN3yl0ANl/BzG1Mq0MLFWXUDnPE+fnh5uaG
# DATA q84LJ+ouPZv0/uNHDzbvISJi1fD2JxufO6r/eBY4NwOczB0hwekmm1FzlaWB4ORwh2fTwJNCsvBFc0t6EVALJJtrW9nmVG11O61V
# DATA vF56PdnJuzOKGCitnx7AcXPru+sPNu8TFOG2RJSVvlHgIRLnpUr0MhmYaqGZU9gBExBIQkX4tfZtUgCkT55Q5BC9qJjY463d9Q83
# DATA 2uu7uxt7RILTzEncbBN6uzwWCvTx/M14DeSEmldUKkeVdkFndMbcC+/6WZAwD0MsK9v68vdUYjb9Z7tBB/39dyk5W2cyjeZswhcI
# DATA hJcctdFopOccLDaZWlm0Gmn0Y28ate80gdX+cDwZ/rAze/HD4WzwQ6AX+2swrR8OxlP6I4NGTxqNa9l3ZFZU7W8zFPKPZBZunutM
# DATA R7IVs6Oj/gtA39Mcq2HIHdkQoewSOxpJiNnujUh2vjDeOdsquHc3uf7ujQWOwP3th+ubW7FiQ5qYUY+NCdbFHdP+wG7xYe/3hh34
# DATA qc5+p+j2+/BbAFWWn+4iJ1RNzz6jdgI4qX3Ly1XpQyqSCQJK2Kzp1tq5ekNYAqzO1uKXR18hsLGtId2qnkMjzbLsooCP0mhU/gVJ
# DATA dx03preQzV0hOd7kdE8NwLTj0WQBvOZ8BQat/0fP7o7geArC0hTIJr5Ac+GUxV981j8EUBakK0AF7oubq6tzWDYBaPfzhw82tz5x
# DATA nSzjyderE6XPGczelPWteyBeb++4g9ZGBfsi4sWdEgKyLr98yKjjWWVa+ap08YtA69OdTXI1KlmCgVvLgpvlgllQ4N6bQ5Mms7W9
# DATA 14YPN+7BPD6/8ETIyH75vPULzxD6e/xgfYeuO6Wp59tsyWCKQl75NHasQoRNe4yyMzjc+mhLIOM1+4gfZEGlW3OW44rG9knnWW4S
# DATA /pv6BJQ47d13nWmbP8uPFVE0M2pA1mhQWqs1lFlwDIbuDHndOIlSkJJdpc1AMbnN+bfn7jYpdYkhwFqWKHfZoe8LHHOz23TipWos
# DATA TxXetI96LR4x0A2bhUT8ksvKDMggkVoD+viE5qeKeVSqi9FMxbVg7bgrFyiVTkuVgVcGK+wTIAjgF24oPziWhw1XQm550FGMZoR+
# DATA cwYszF6C1x9sbq0DCcKXMXtd2yr4QMNlVukFkN3yzkkkvbCO1+MWCxZgUBl+LeJlHrnBeOb5vNIKPl0j/c6DzYebe2ExBZltWTmF
# DATA ztE0n8xdXazoAjlemzn3h6O6twT79wnGXbSHnIG4RqPqr/Qv/kj/1N9UCFe0/nsfr299tHE/rONQElDqkJimh8S6XLNjslbCwBUt
# DATA DDTdaEXXgmqZ+eIIXX3cl6rpBxNnhbzhfSR2S8PSgiTG7q81vXSkqjSDGQMvgNS5pjuxINVKqhClgjRSTHStDIZVipZLSlJlFQQu
# DATA IkzxFpvJXTg2NaA5kdLkb4X9VRS3scbN5ofVlNDni9kT56JHaDW0j7ALb+tNhJ3yOQv4ZpSLy56glk3p5Gsx9d64c4ZtkFtx9i9L
# DATA 5e8EpQa6/OrqQIvc65mySZ8PN3d3N7c+Cm/3znQlB1dLzdtXNZpkIE8mnN7dTcyii1erYVHrh78DFkcD2RkYVJ1n0bNIAzfjO9d4
# DATA pBeUfUWeIv+bw+WUJsCByX34107BDs0nnQFVosUx9q1M0DpRvKT2wfQeZLFFAxX7atbkezmXaf68M0izivysppvG4ah3Vqeu7o3o
# DATA NWdspfAor1nDrSAD3PYtLB35m6xFVtHG6ftje+U4x5Mafsi5YPmztzCXSQcdULBjrfuyFd1xdfXu2XDaeRHVUgMfBjBeXGEdmWNE
# DATA M0aKsc5pJskPnCO86Nm0BS8RuthogB2XqCZZs08FYehU5FMRrq6glaboHucnHeWAXbDyl7AJG+2r9wd+wJ371jtYC0FKiVCj00LM
# DATA Ffsyh4OSlWBTK0uxo9zHd6Tbd2yVl5xSxGAE/dPdGoZxM8SEc/SADU8E1v0eBXChQY8d5bWPPqX+w6hYgn/AtcIx9rGzA1fhbIx/
# DATA tpJVtaVm+pfRkMbGU+pab0w0YnnFYeRpg9XQOv2zeo7IftJ50T+ZnZTVc7CLN3h1GwTg0pM226kOUY9Z0+BcA9kGUym6UL1xazU7
# DATA yLJLEBs7mFgSCxL0eJuqsmlLtLlGAnx9Q+Epxz4rRDUW9IvMkD5wgp0HPUofh+jmxkCzvGKFAHHynGgQENvX3ByCaoXwsNEF+QuH
# DATA wuC8oRpU1mctXwYziJI+ebG6SgpuNQ/BEvnpE+9sTnqYiwNIJQp8+ZL1++fnznSUYE+rtGxeZMDOFpXpues2EJ57Gx9vP7i/sdPG
# DATA TJ8bn+15M2HIYYhHzYOrqxROqdQCz0KZtxgVEag3V2/GX0Wpx8u0cziaTbVNnn6tWAOcN/pUJyYnlwhB04U0nTsb//YxXC7vg6T6
# DATA 0cauER+dZDCFYKeXIwA944boYYgqMZKXdUynRl/3ibqPDD2zK6GtUnKyNcH0iTfpRrrQalDchn178GATjYihIV9T0AMmCKWGIk/W
# DATA V+UWXwIJa2qqpoga+wRW8Ifs3OZC3m2CBT04zwdGHUY+icyMyH4Z+EIgwJrqCBhp3ToidXJbUQkWuZt68qez0VR8bTNNGoJDY+Kz
# DATA cyvRXwVdkjy8NolVVEoKswiuaGvqfLLhuqyLQVDBivnz7KSqw+rvLyHH7WxsIV2wxbgY7vD2kR+XhjvAArZoqvTX/BjlP7FPyzbb
# DATA MpWHJjqVgvSkCIcr00TMV59sbX+6xZRVSVbu5C18K/ZV9wca9bTp9GzYtRVhlq6rFdF1Laaj+MbU34HmghRJuKSYwiGq365S2tjx
# DATA sCyyB0qbC2izP92xF+uEnGx8du/B167mFtUPhqqUKLtF+cvLpguJ/+poMCuO3RxGVejiWiA83bKvitJ7F+igZTuYFvQctw/B9poV
# DATA FCB+H/mwAG7UJleLltSIQIrWxnw3UtytyAGjOrDlRauW1pHAN9NM1SDKghuszAM+OOl3BbT2ZEqwAE/faNKhsuV0AiznUMv9kcC+
# DATA jDlh0cO0gf+5CYzkOJdSVoKOure6D5GIKrhCi7f4UZ6jcpS9U+zKml9Y4Tceex77WsiERTGKSbft0AE4lMW0XUIaDGVr2K8CGiDE
# DATA l8csMbZKZL1upzFBXkQNCQ7A355pU2fwqzRpWhMT6MVVoHDS8B6pC8dKbCevgsMig+LV+Li8eLW2g0zyLtwhreTv09GU9HMcjImZ
# DATA QqWimwwEt0KrZJu8b7o3qglGiY+J5EqDxng0rmUewqu2bviRw5Ice80CZMzZQe6/9MCU8j/+7mvlgFLsmwdVhcKtyWBxZ+uXX99F
# DATA VhYuPVpEfLFS417JcUEMXXHcc0FHRRZt8d0k9DBvlnqcxYW7vZ2N0DTqnylM8k7LTlZ4JbRB8SWwvYpbkcUqXog8Hh6VgwzWf54r
# DATA NqB+t6ejmiS6xPAtwL1aVgbAavcj2sw38coqswDFM4mYhdGO6moaqQnBretVZ+Xfq6OsvheJi7AAzdXxL8vzmCxgvyoxLlqZcL0A
# DATA iGWmX81Kl8dLIqGhju+0nKmUtu71n+YFUmqJimkUx53r796qlff/dThWRHPIvIGzRex/F3DAKNnbt+iUccXdHvKBUA/6wxEdQccn
# DATA wv4CfmbNuR6zi7g4lJ9DUyfVnXnlZ8xw9cfz53goIfW2c8kJ3Hcxtd+tuukpm+8gLPtDPTYXKi78JgAyR6cxG6MPW40Gnv+Rgewy
# DATA 64wX+I4VXhpAa1/z5i/mylMy0W/ck+dtrj5gP5TQznCecDmCA3C14r9qdqWmqJqgVGy6gNODSMgeydaXOKVuE/Eoy+z5aX0NZYVx
# DATA FTbai91Ogen4tscSfHjiumO6tH33whjEzFU0UbZOmJXMjfUGMt3YOz3v2iWtos/6Q9bKilaLFLOk1jI2O3wNd5vQdnc5O6p5TIPT
# DATA Qz/3GOUZ8IeLLHHfTHwRa6H/SRD0o7WN1FAAcUBQcx9FDEPcQJS7BvbBErStzPkgYjMrHYN2w1vvxxufhQuldgsFhnDEwJ5RfRot
# DATA tshH/WHiTDg0ssUMbBF7PXVXOXlqcSGjpj3zBZwWkeHk6MY7HozOMAdZTANp3sJdRkfPOhIwlb6ZUDBsBIGXn6+pylSuIsnWhXIX
# DATA gY/TBpEfL7IkjFbxXINzrPxH/RHK8t8XtS7iUtMg4OVRPqFsiOJLUpL9Oc52Pni8+3noM+Lc6m3Z1s4cVCVUR3R0MQjZ2ojhNFJS
# DATA U2LRT4rn3ck0eMuPKUwaZBbX9ZtfPQDM+OAB1ilZW0RDF6Sicq4Wi1T3ALhYv7c+CDarOkX3RTbp8iVE2jAXyqldG+RHGAXZf3o8
# DATA dRltcVY0kBIDrTlxahABg529SLN43XFORNU/FC0wpzlo3Lv/4IEUYJgVeZvSHVgpc45mQ8ksolFKuuAEjoAgnel1QCsKdVOT1F9V
# DATA FkJ3Bmh0Jk9pRqiNk7l125STUf9C54/22How5/UM3h+4o2DuF4y8bzmdhPpRhD3dD/GPttL1qre8J/ia/mpHlKhqxJrTAQnGotLH
# DATA F1yase5047aiN6rZda6uXlrWWlJq96z1wa7xphpDHzXA0F6dSn73812dR55omv61/Whre2/38aNH5xV7yAdDDk+tS+6uqPkDPqqf
# DATA GBMK1QVgB0lUsBRTOBwIKUd7rd4bTFTMRbf31MLWm5hmOO6bsYHqlfW9ze0t1rXsWiWTFz5kkTMy93CVnp65Jyi6mvW97Yeb99rK
# DATA mAz8tv14a/2765sP0J3c9gn6Ro7bokcuOHa87ayYoT+Do2cjDDazfrdLDEf6KHpd2sdMnILlnIWduq1tXJNP1vz0pyakteo4hrs6
# DATA 9xjp5FGlDJpsWSRUxo7ZUshiL4dPbN4SyNlGAe80ij3pinKLbvj71Fbmcu8TTTI4lwplxLPES9fwqV1YmFBYSReiKQfZ1GA6U7Nc
# DATA SVIerUjxby2U4nXOoTdqvJbVCflS8nMU+/3OCzEsqNbGe0TeLxjC/cH6vU8eP6LEplUh6VxWJxDW4yqAESZZREsdkDv0PCPnK+vb
# DATA wBIdVQ1MOqfqml1yR3BuByZPj+c2UnXzD0sAWEWMTVEOXRfAOD91c5C0HATqTLrHaBdolukfpAHM1c70U6GReAs6BTNBrUKoSw66
# DATA b1qXIFmMApWCXOrNRKmHEOPK8pRUp8hwr7VyiB2nq337oh6qIxRACGQHQRHcWlQ7IK3nqwekYZYtriHgE5vakozBLHMKnEsyhzH4
# DATA aGg3Ljkc0dZZpGKGRliPFmDUgH26idx1TkPySWKLUfIIYOZJXUK+XKVqOITFHzwVnoltiGkuOLxygm41uXPYLS5ST6ajZzmIkKNB
# DATA r54M81NJIloXFmVn7lD7ECNtS6aEQMnUObDbGtoR8ywWYTIO9/LnCFPrG/flQrdShjHpwz7f3dt4aMmACj2cIQBZalb2MnQBIhBZ
# DATA bg1eNL10Q9H+q6tuZE/ZTlpqnDhK64CVaEuXBmuttSaizWRN0dFmJT2rB8KXTcyaEUqmKHGTUCb8nHG/mbzJUTrPfN8hxZ8UnrGz
# DATA jMND09PTUw5hQyQEshXHVGwALy4WxywM0YMv4QX8LUdI5CWpIoNig43tWAhi0BOwgTyVn8LfeOAcEGKb3bcAQa9XtSlytlM+3PiA
# DATA /ji3Y7A0NhFvVm68XubDa8n1eRDUX9jWduWv5+ycnYaQnTujiZ1YJjrqD/vFcRk9c/SgcoOwPGbzQ0R+X/oizLGLCz0NmjjOgdQi
# DATA Rhms0lSLUJRg6Kj20aWoxLcZ+2U1mVPcgF+piZCaBHqIhBRLVUJuV1eg8fWPi02ghVXpTq03BKGKwbVqT7qoM9SzSOQz34hcRmNH
# DATA L8om1w3+BZUTiyJaMGYeKnE334cTMiRfuVKctVWS0jw0/6kXl7YASgf1kuP45mI3kzOXjgnVEoJVt+iTlsQNOXl7MvkCZjuarCek
# DATA Uh7O0IrFTbO47G4t9kBloLexICa5h5fomDS9oEAfz+znS/i4Cwf1RP/gTYiI/FFo4eYtINBTs9JLBG/ywrcIaa5HjcZdeQnvDJW0
# DATA s6emat2qz4vcOPZ21rd21+/tmWglleA8ZhA3lxqSSktvT+7VQTpi1ecifMNFzKWLCKORTy22Y0REw1nmcr38xRhEWYqQtPAgKKzt
# DATA bLqkc+eLJ54b1ckb7kt7EfXIvItIdzYhHVbrjWQosRM9V9wJx3T4Xl1+m+3PlGESqzphe+1PQsUR4uAMrqFq+vo+ac67KWEzIGQx
# DATA cKc3BJmWmsBctT/D1RV1ueqkRXSWqgSRKl2SjR2OGHABFYH01dOw15KNVrCWEidLDzzpP6VgMPdouZ8uuUbxcF3cS1aN9Be87Zsz
# DATA 9jR35Di1vQh1LlolgIjaQfSNSFZq34bic7zEPI3Y6I5ST/wD4IvS8WOC9w1vlfKBh9XlazdoGble01TNoBEZl+TbiDBqzdTPulcq
# DATA jgameh5f9+ki7gUmaVGgengeKmhRPXpkaM0Edxvd5gDe2qIKDc9FlhJZgE0CaYKLcRWxzdzb/u7GzucYUv7hg817e2lWRbf0cucf
# DATA r3BZ4U6Gm8O2zhKSpU+7nhNVNJKP51LLygV/k7xRGlzRDMetHVzOxRbKPhvhTfPL7qkoMCNLVB5R0UaY1qL+zEqFH9tYR/D1R1Iz
# DATA kOuabSH0t0IufS/lDiJKI8U+Y7hr9DtJ+jQf5hNCSfhQnRNP76M9FZtaYNO+i3OEkXN1S4ZL8rTfGXC0tTqtjhuOPCyPQ9MuGfGo
# DATA r4vEOWudw0VCndUE31Ksl6OmUTEWFw/vYvOHZhCSMgBdrmKBW0f9CQWZDLHgkrTw/SWUnZ+altfw9TbF/9JkV7QTbOC1MRy62vs6
# DATA cJDxQrd4uEVDt2LhI2+YBjtMYHyXbYJOZMkVdrdVtUuyBRcaaPOcDUfpyYJvEBgl+i1NFiu6ioWELTYjx9BcNjFn7aTUU78CZZye
# DATA bT1MtJe96Qpi4cKLxAFU+RhiUrZ88jzmy+um81M6A5+purbFpRJgiJIyCzu0QnSFGeCbGdaoT/XkUMfGMioaECR+3grsY8YRsYa8
# DATA PXbgMxx5pjmXzTKkuqnk57BuUH6ujlY6AaI5OqH4EIo5V8kBrIuabYKszOqB0eOocJSuNG06HI0GEVd4NQmjFtOP2AuAp6Zv3NGA
# DATA AJ11ZGF9FKYD2tjVSerMnjkOO47BzZwNo8qJuJjLZcy0XlR1bcK/A+01QCWmuHZC0BncJs5FesPfvmSgG1VJFTZhip5PamVf5Vvl
# DATA nlGBbYjzLeKMLVHOuYksWfZqf1SWRcrc/1UA1PNc1D+LGKv0pNR3/mXFAnKUei9AMjjDRkAx9N0rGs5lkws9OzdgxqUJViPr+YFN
# DATA Jqwm8uzg3I/1sBHq0gi0GBJdSO0Y4QOxa0ZkFXEVarnYvPjkWVsXwV+WshhE+BaVwy+dAcpC3/YPXJe2+mJf6Ui/CuGh7n+u3zjh
# DATA f6UTqESV2D0fn0kWJwcYlwF1RdIoztw96nfZjbjfgw/7R/18QqYc66dkk1LTr81HEpO7EyVTfGJ112qFfDwziswiHyi9fm1Bfu/R
# DATA G+b/UoqxwUusyUo5vZlmmS2LZdJX6o1zc1cziqbWunB6LTv5pJNjS41j5dgysf3PcpQg/Lw+gf0/wmErvQB8GdZ3ExIlUVgSxP3s
# DATA olkpp50J3HkoABznvZIE+TKElXFDnVK/dAJ2eiP6RM/E93w1Kbhu3nQXICk8TN66l7L6a3YWIElYCISXi3c/zRuTp4PRYS29lmbZ
# DATA eR0z/7UGnZPDXoeaNf0KcHVVy4WXENPV+jlUhrkoxkJ3ngp3KSfCtanR2MS6NpVsGw+MlpjHpkor6JHBskSfjjpuPmKcl40uDlu2
# DATA b4ZDSh23Hw2hEt+fRZR3Ud8fx1Ch9ThXIj4iiwaf29rwizo6th0LpvUoqAJpy1dCF3upJUdGuQ+RwFRuQlFxLOJ5VyaelSGfI31F
# DATA 1mTkLgUpW+xSuRSpCHh4WeOGda1abJvRSu9n0dTs4dflfgiR5gvfrD7a2NrYWbcMyl/r5eqy9w9j57dmxK0yL7JCmlpxI/agKsX0
# DATA gh4UqjMK07lQfEW66NUHfY9Kb5qZc6msahf3kKpK6aM9CdqPNrbuu9l1jb2jREq+iGonNG1EEJbWt6DXhPS00DoNfkdIoRisWRAq
# DATA t8nHXBUZLp7niLNe3ViZDJFvq2foT8sjqoW9kTVc6FGv7e1L1JdfLs48+Hw/HROxZA/hb5L72t4ttWb/+uDN2Blvrrxp4rUWZWGC
# DATA NMYSWffmoL33nUNfzdf4+zdUG7gqAw+MztXDA1qJ4zL16XA5s2RbqUCppwPWRhpCEGGfu/VHQV6ckKvUU/q7sT55OkNgP6I3NSut
# DATA dCvdZAaeHM6GPWDjCZC/ziBBIqvYRUGEcTSbJgQ31HxhBQacc9HQhZCxZ8xo3u7IYLV0ednOzIaay9YjrUgo+4Klzco2ViYWAEIH
# DATA IKPVrJXfMfSWJ+z2udh8RAJC9tJlgLEwMQXEqR4NYXSJzwRtFp6gIs/LFhIpPkwp2OQ7+ge/LAhhsmh5cXzdwIkH558PcKgUIGcL
# DATA +kwmHrjt0Eun+qZxCIA3Mfbit1FiqPotSvJKy5wsm+NpDVxhLX86g8kUiYWdRBSjoKxr3NeogLPw8DSAkyNyugCoO9CqlwJB3kSV
# DATA qaGdfz6cDcwWg5cPHPm+Y0DYS2ZDuJshJBFlsOtZAVS1BCaOzSQKE2U8oR/GeGGjQBVUxpM+HAkrNTMPvUhu5ixgHavzDF2RzCHB
# DATA BF6m1EKYCv2Nl/5wPiAX4z23hZkIiilc5yfBhNaA5OvjqsvboDLOlHSxCgTok3qwFLezOl1g2QC8uFJ+onabVF3tNu5Guy1+Cjg1
# DATA kG+nNeI5ALA/+v39D7kT4ZHSUjbGZ297jFX4362bN+lf+J/z7/W1tRs3b7ynnvHztbX33nv3j5LVbwIAM8xSAcP/0f+c//Mrxr28
# DATA ymquq821+lUSWa42919e7feuNq+SgDgFOgNH7mr9KtXWgMev/u71j17/5asvX//5q1+8+tXrP3/949c/evXT5NWXyavfwV+/ff1n
# DATA 8AyevPoK/3r1xavfwseW4IRd/F/w+pevfgaNf1TyVT2Bf/8SRvjN67+BJq9+ja9gUGgKXf4KR4P/+xU8/fXrn8A0fgz//i18yD1C
# DATA 89++/mt4+fNXXzZgeFKFXW2+vKoqv8Ak7lzpjSjhBJXquPvkyfAO/pEMQFJrPXlyNR/Cf+7eOc47vbt3TvJph+oqFfkUX5IWjt7T
# DATA Gzz8+Ph5Pz/FBEzwp9LE4ePTfm963OqBdNrNl+lHXdkclgsQGvPWmunreDodLyOfeI6f3uNelnex2lp/erb8aDTod8+8AUSYWy4m
# DATA 3eRJWuSDoyfp7YRB7j+cng1y71n/5KnzhJzymreT0eH3Yfvl1RCYHzY+7BT5MszFeoTpX5ZZXDNPQ+hYSODNfz153i9mJD1P88PR
# DATA 6FlCRXZAWn56jHebY2BIx6NBryCWOj0GCbsD7DUpTlAA50sJ1slOUK8Oz4G9nSR5p0BDyHSEzLWR7E5nvTP6djTp9YeY4Ely1oJg
# DATA iKL5CaaepFkTqt99hDpzFJOO0E8l+WHyb2f9fJo8Hw1AhLyzwo3ukGfQJB/gMvpdXhlM9wh/r3QKwJdiBZ83iudP8R3Jptj2BLpf
# DATA gYfvvDgZ0Kh2T7RLxXGeT2P94RY0ukVxwc/Ioqg+463AZP1Bk+9jC7wg5JO7d1a4IfxBJwGPCRYpJBQhZRJ+bpMK6h0OywC6pDk9
# DATA 64/t2XwL2SA22oUXuDuCB3dWOnzacFTr+0O8oDjLMUZE7MbdFehj2HkOsk6/szzoHDJYHqL8BY/7TzuCfDhCSX/bz/MJnmPqy2pV
# DATA AP7080K32x138AAn8txvjiio2+4gPp6OJs9ob6jpCsxHgIoLZhGzh58q+NyRglIGFGO0KuEXTJnW7u4dd2ALxyhb69A5QHH4G2S+
# DATA YQO6X7t7ZwzN8gS/heNxlhx3nsMfo+eoJcZ6hcd0ALAAJb3G3SBxFTF11EjgW7h+k+MdSPRw2qZ4xM5GM9w6/FgpvNTRhVHHd+/0
# DATA +s/NvJk0FD5mHM6mU+/AuFvxAQirapjDHO7PmNlXAO31gobI0bAHp9rpb5FNW4G5Ip4ztCNglwcM9Ot3tyfJuA8Tm40BSEBajmYA
# DATA lNFogOC+juC+1xl0Z2T4PBqM6BaRd9iTPCFqn/QmnVOkOOhBiBCG/dLIkfRGOW9lL59iXkS4iYAMPMOzBRNHCzOlyKGUSd0RiPp9
# DATA VKYz1C+Cf3q9K4hwd+8cwZUAMXHsnijALhsUqD3m2wb2aypeQX/Q8K7ae2cqpnwafrNOlP2POyfj2yj3P+90z3BCyf/3y+RC8+dd
# DATA U7NeQaKE50l4OTB9M+wfuP0fuP08bs9oeQkm/5Z5/OVY/HwO/z8Qg3/L/H0h9n4x7v6NMHfGSHv5mqH/93OCiODP551A6UdFrjjo
# DATA umKbrBaEEYm7K/5pLxnlmo5Z5uhIQi1h7YBWpJ6RLRIQdPsTYr6kCPQAQeAhkUax4ILUcoO8M6GiASfAtAGzBnViwLCI/kneSw5n
# DATA /cEUV4D0seAlw0wfF/gJSVtqfmoFOILh6F0lDxS+QMDiwGg4OGskm1Mlw3WxOjlyfAQcsC3SWBvzuBIFOj3kMKSmpCnipiyTWIBn
# DATA vSgoY1Kym+fPkj8FXEG3MGWkOM4HY9J54SSTztER7hIKJJ2jfHqmV/j5aDYxPFqWBpJOkUxmQy1qHqJbVT5pJBtS0ghBiuuYjVFa
# DATA QTlTYSHieEEyDDTAYg0jFJKAPBTYpjM4m/a7JN3A2vLJFH0FnsISOujHoZzosK/ucd59RqpTMhGR+tSZzH/70f9RyFpRW0z+RUV3
# DATA NIZ+SJ609qyR3MP9T8i+T7k1YGFnuHLpC7/AqT7HIfIT2Kkj1SlpbuGsd/pAiwZ5neRArJeCgjLDdmhmDmdiSpsN30ALDZGEQhAE
# DATA scZ3749OhyzmISDZh60LGIO+cd7UGE+5SYFCOEwVTjlSuG7OiH48Knhr0XtxQiL+szwfm0Pd6XZR9h+M8DB0u/T8KXbUx1yMmOKJ
# DATA gAncA/spGsnWiNrNaNegeT6hLUNY6hOFnY5xwse5IhKAPg+R2vSnvATo2j4uALEZIDeh+f/P3rs2OXKcd75fpRyyzG4RwKAK927O
# DATA cIc3iWuS4nIoMTZEvigAhUZpcGMV0D3QeCIoybZ2Q46jDZ+I4whH7Do24pz3lCzaY0qkItZfoPsr+JOc5/88mVlZhUuje7p7bimR
# DATA bKBQlZX3fPLJzP9PtVbdKqMHZCwiiScUmMmKAU9ecgX5LsXYbIBKISOCfX996WA8HGShEkpifYK1HyKKFe8NdD6yhwFFkmBcjKhv
# DATA UdWV3oOTYvybVCll7V96mrPbYLPTDGdHM/nGjP3L2PpXYOrnjSay97/3sDt9QObLzwDK6XItLdOVR3joIVk809Go3I1oLhxPk4N0
# DATA TEEPHyHch+MwodpwUD3ESslRAtfPwXGY7JXLs3AWJfuHvemIHpFLZJftH6L/OvBbswe3/Eqz4ckvCGv/EPvZqcs/KZ8k4eygSzXw
# DATA fpnS1n8UPpRg4gk1kHh+CIpAeYFNqmTrReXpYEAJOqgEQTR+FB4MEc5DvqcP6gg3kjJV/t79CbXdg2D24JFUklI8mS3mJdkHVsIT
# DATA GGsechTVu/SdFfn7sB+nNAwv6Wd+9WAUPTik0eJoUuatgwe9CHDrw59S64wHy7JqX/oyzU/JaMG4elCvzx4czsQ4OKCcoD7T8ys+
# DATA /h5KCRz4swdeSlOavmfl30pGo/OYzPM5TenVl1VpJmE/XqTqZ/lSohhIeZRPJE7NRvWQplIphTObMqX7sJCNB5jAqDypmCamcye7
# DATA 8tCKJnVTk1R2Xq1UBxXUT9hCxa7xNOrfxuL1Zw9XEsrJtwOQKqaCOKCSwajSfzidhT2aDR5UGg2dGjUHpMoxIAMhLZM9GGMEUo/m
# DATA L3KlKFyTKlK4qCtM8d7FmJrFMn/1ITVt1JiDWqFQ+S6q+/KzrstUNI8kHtRf7/2Ep0g8jFOr/GzfuoiinH62v1KHeSZ94Fer381V
# DATA uiZVug21C6/f370dZ1UXNbfSsiqurmw1nYhC/EvWRYm/im5ATfNQRZU/SyUur3Yi1OzK6TChLwfVR7ngyFb/7KGOXPWRyRArF/x2
# DATA lcKmyhb/LDpgy4mGqUc8PzLt+yiJ+4dH1A1VapyyXDOpVuXuCifJPLOpM+BgWgil2P7tUOsU6gB8Byr/h1vLSKfOrwQNHapkIMUr
# DATA OqJR/KEdcKtaNY9UvUqdHnk09EvDoDSslWaqCy/PpzN6fOhL7yevw/wKZrIEVAIfGuPdeLYXVOp4dalZaRyflBoVfNmnHr1aVzFV
# DATA ebJ/OCJLiKoE3K6IgPxKXQIzPErlSrXWoEcPx+EDlQa/2Rseqkh1p9Q+x5TQGkc62C1yvnSnpRpFLeCMR9T89jlRo7gEDWRn/t38
# DATA 5pq8mV7iqVynEGvFAPNPcst4hAzWSWu2esNH8fiolB4fmVrDzLVDq72qChIu5tNHMicu8X4FGdFVUwGYzg+qVJFLmDDt4Umv7DXR
# DATA p5uIyCBlh3RuXS0OXOwup7F/fhJFE67JfqVRqMp+tWG6FZNt62ruowp7LyQvW5KXdcnLYDUvda4FVaoQa8chmkvkE8T9AlsP+I80
# DATA vEANrfz3EbtDzs2FYjvd9HYvlJFLefVvwwT+rGh6HBhL5bDQLB9V4A16CJkGvnEQP4j6hz8rsw+G0n2IRln2UcqHYHtQTiOjN3TR
# DATA pltAOjlkGYIeIhQ8+ahCJs1Ud45loRM2UXb5Xo/+Y/a+oe9djCfpgT9IPPp3U//GDZTD9ypkOdBrOK3cxWqzJivSeoMagtw9iI8W
# DATA SWQMyexqL2RvqBVOpR0kWftEqiptfq2aSpxfF9qF531poxVl8BeyplHNqjXfvb5Oq4e5Q8pHYefGZGcqdd8r3V/DjiW/yKPOMH8X
# DATA ZR1K7uEOZZlEM5oV7tVKVM+pUPaqJSpZ6jayGD2q9MKk/9AaWaxRp8lDfbEWpotkgMPi59gX281Rea83O8Dsv9wbxqP+ajL5lgrc
# DATA 56XKeEGT0oe2gcBXKCD8bleejuThCbb329ZAZ22bWm8+N6iTrdO/Nfq3CdOqUE5cP3MFwD67fHPZYKibAQaBFHpDSfPBZD6UPNkL
# DATA JvueTsumkghWrbZHFeM3LdZ16gYoWegkzC2esgYkA83Aj6EVoz4+IET4Kq1BrtVG2+arnj34taq4TumJ57vUUcpM1ePo7iXXShif
# DATA 86gC34Kx9oLrrJd4Ey/mrJqIemypiPl2gRYYrG2BHJZsKnyY66zE3LP7eU/VuS11QKWMx4/6uhml1RZq0h2dDPlYJnqrA5qUcS+q
# DATA Y3RASZkvTRp5JKzI9vecjV1paKtZNb9AuhXti1xjadft1FUPcVeZF3DUWzI/5ih+uIO5UZijUM9B86a4Fz20s6Q4H9PNUTcPGXcr
# DATA Uig0vTyyjCgT9eoOw4Q864WYbtB8cIdKkqsbnvkW4BtsutUGYY8p+f7aq+5moOVj6c2sgVn9lNLgPjl6WPAbUAMJj4reETFtt9RN
# DATA U0CBTCKTfJ1pN1cnlRuaZjcs2La6Ja2MrQW7oNiFi0GggvRkUohHDnxrnuXXuaeUppBldNF50w/TYZTP4J8M434/mnyWa0B/JiDC
# DATA cDJ/RM3tofGDPWDT3Z4bYX6Qva9+TtO3s7K9qWEX3G7hZHkCN/QjrI1IKQ/CcTxaHrxJJtaUxuXSp6+8F3f1Hvr3p5Ppp6+UxvSH
# DATA w823ecrLPo3D8Si1sinYvT4qX8rDgleq6LQq2Ov6nV5udstNWE2izmuuh/nRkWMcqIlPFmLNHu7XGZ07GIDFKt/OYmm1PqsONDC+
# DATA qhtybg2eqezmn6QeO/NWF2aiG6pDZRaPRuVkenK+la1s6nk0M6Wuu9F69hM6cdP+66qDnsOFx+EVW8Ej/kkXHHWRo3CWklWiPtgT
# DATA aLsG8sA8H5bmfZmWcV4cIDa5cXSnyjjfZms9qlAMoofck0sHfuDfKvs8Nlo+IstoEJthupjPFnM+2VDMLJlT8W7/MpZt1lizOOYW
# DATA zqfJQz3srrNlpUbrjs5U6Ef/aRz143DPMtGa1K3tP9zodLA9DbUm+l7lVci3FmWTrI5OXFnkNAamu5JNdp3h+enG+WehUdYwc7Wz
# DATA Mj+fNE6XBvfVPDe6kDGmjdXN8bFfvn4KWcNiQ36GuGO2rBgMm6flwUD7GBuWlaIfvGPPpezqGRTMZ23GrtaLeo3rBedhSVu5G+PD
# DATA bhlxvfCo3skKJzehCMRNp6aa+eFh99TvnFzuRNbMf7gjp6pk0j3jJc20nET9RS/ql8dTLhb5Sq1j3ZoYB/690vcOZNMHfQgHaDfh
# DATA JB5nLqNsnD/kRZF4zS86GnLKR7dFaYYlvRhVdHiIfcylqcwPy+UrK3VWr8BWgJobdml+et/MNoo3PXqUWzHUu7awQ5D+eA/Gowmv
# DATA fWJf3sGtWycnJ5WTWmWaHN0KqtXqLbXBCxuI3pg+wI1Vr+o16/QPL/uixnuyAZC+80VPOrLse8LP+QE+D2gI4j1TtWqtX+9g4+Od
# DATA 11j2hHcLve83Pb8zrAXH7R8E9WO/OqT/tn/gN3+We3gQDGqDmjyMKOZXRVMaIaMnT2SbJvI0mecUTEdqfxvfmG3GoorbXeIX3jeX
# DATA 7a5Tm5/MVXvR+SDb0WP2AER9Xgtfmg14VpZ0ql693vBqnboXNKqjWjXw/HatXKu2PL9ey2dMv9nvRtXVXG3VvFq79mO/1RwFgV/u
# DATA NLzAp8er7WP6+x6CblSDfFDRYOBzHvN04T6n/zv1RqPaiLKLZVP0tZWXItS2f1wP/HG1HPh1vLLc6XBkVEQ8X2rFJd8QBFUvqPvH
# DATA flAb+b7vNdo/Djrtn71fr3W8mk/VJ2iP/GqrXG/9OGi288lr9zpRGK4E2WpQrnSGflAdl5tV+ucYH+t0uVZvD32fLjca9M8xfSzE
# DATA vNvsVuuDdTGvb6ypavsiVdQDnFB8qDzBB6qGH/L8/kA1lkM9tT34TrPR7NZwwXif6BH+36ExaFavBAffifyoEbUOlY/t4DuNTrPV
# DATA ahyKhXHwne6g1+7hCXY708/9Zi3oH8ry/sGnr9yLjqaR96N3abrwcTgk27N0l7ePpdQVltMoifGs7tJ2uh3dUwW7Lclkyrr0A7Em
# DATA vSDvdG6LIWBuN6ORmt98P6I2HYclCbqwNHdYdITBOCu1KvXjk1JLHGEcsNopt8v0fqt/i2aq+RCLjnLbzFMFs/qA9qHnx4ncXbOc
# DATA VSkmJ9+A8acXYyfRwwssD2RrAeIBLJhF4rSqXsy48eCiLW7EyHsFqhuN2VxqSytJO8+4U569lTrGZsN1WiqPVtv6T9HUP30Fu/eo
# DATA k4h7c95JPuENkN6fQ7jMu33HbIGsfL6IkuU93hcwTfbSfetec/PdJAmXlUEyHe+tf+7uaESPWs+qvXx/GS0h8qifQQuvYDsgxZbn
# DATA lt6r3qevHNgRHEdjnPIWwNn74WyPAzVUchZOvh8tS94gHI1Qufe9hxAOoP9KACLIz3vK7kkkwL5+l7J6z4rUq9A62z80/GLmuNBL
# DATA F6OR97q3J7GoDMMUL9unS+oKBSVXDqwIHHg4+imaBizrf+g9wpHn3pBipd5wkRDx+CM71Xw4X5KtoLQP9eOpPK5/OFR5kUt/uiH9
# DATA JYk3asnkKB4sNSDLZAu22KxJywCHxFcjGS73MHneN0URQQr3z/c+feU74vn99BUKGqJF0Qgw2AruVqcz6EZ8OywEOZyebAxTjNEL
# DATA hzlZjPfi/n6Wmg8W426U7HGYn0JekH6t6NzMPdpXm0j3RBYOgYsuBr3p01fw9RY153hyqI+5yBmXV7LYLxJE/0cfvVeRHZc/5OMh
# DATA 9B0qcN4b0OL7CcL5rOQ9RMCPUBjyaGg3JHn67VHEuhufvhJyNoQV7P6D9k0ywjcdX7QmijEu9UZx7z61KWw9/TgeR9PFfG9vH20c
# DATA kUqiYzIqskhROCDMk/2qskKigvUNXQqYTeDldj5NJ9jQvDeYIOEoGzzAgnpjCIa8fUyRfk9ptlAY6aI7jqkgS150zMV2hx7jjxWo
# DATA z9Dft2Rj1p4qag6IpuM0FfoxOCHxfLm3T+FPcMMjFdU/R/R+IgcuwuPoM4pkhR58O+wN99TmT37RiIzmNBRRO+5dKEL4ivj85DP1
# DATA xj+THjBO+e8e30Bv1M/95DNdSpT/2B0PBdB9CV+uL1kzk++v0KgyWvSjVEUj6xDpV3qf2SQ3v6tF9FHC1tY3RO0eN9q9JXRBzTP5
# DATA yo93vk4V854khzoY+YzzRo8OdVT3ssfXlA3XF7xPJ+cqskp/3iE7KAFyFxnVNLXdO0YsQCm+7a29/cD7SaXCn/uldXeYgiILOEUy
# DATA OR7cvVqJkUjnsgi9W/aMyVazD30x6+vN5LkN/Crf31Db3tfvcT+UZyQs3tKequ3sOBNKBsVxVOEW/kj+zVdvs+CVr+PTB1kF51tS
# DATA XWz0k8kU8/DmIpSHqQxNKChEBLJiA3z6yrqdfHa0+HeJGH+UCHAxSPBZfZDfdU8s39ZVUT55Y9dRZYJkaryW/bIt2gcqLp9CCnRM
# DATA tofUNhOFTTVnQ37qCKjao7+SfTc5oskgTB+PzXjPvJcuFmqZbi0b6tWhOVCxvmah2mT1RtUdnT8wV80Izd9UTy430KhPcys2xvgW
# DATA /b3Y3UvTfFc0UU32cyazEjKH/LrkovdXf0WxRoWg/mu8R3+m701PouRNyrw9k8XUEFIWcdOvzD1NVhISzvUaJybovuqhZzUIZGq+
# DATA 0tEFu2qweCNEgOi63WnmY5PVRE7LvvcXf+Ht6ajdvq1jgkhxQKYKmHy7fVslBfUXt8iyHr35zzgK0tz4476k5dVXpaCUsYOVQ539
# DATA /CUzd/BtX+7IgpX8QO9YzUYkpXgkZYgbTCDy2766pzB8SFhcSzmGUcoDB5W8LtE1jZHbEdqiVSmQHFOOWxtw7iF6EeKoqillsg5k
# DATA P1/jcKOyOPb2b99hm/HTV94xh8LQTF7dg9n36SvS9Cj935PvPAfk5j6fvoNtdXvB/qtI8P/5XeVT+t/kLT1Lnk7n7Gr1wrnn04zl
# DATA VQmAD5tRAPTQ+veQ8XQrf2v2Lp/f9e//YD2oI7TDc72xNG6ZAWYHMt3BbHcw+7yD2e5A9gt9INvLbTdW56Cf6YPaxnPGP+dOAI6s
# DATA 49v3Zqy6h5Et7gNrok9vZ7fztmI+J/dsned+Xk41nifcYjtKOf7icb7zGvW0xWaoF8kQDbNS0Zb1LmsFTy6EI/6WP6heXLySJt2b
# DATA InPlTctJT0dD+bHv/HBl7YvNVLIHCgf/rWf4C6eDM2B2h4v2gModejBUXrCHkvkSm4rN8zPRDUiHIZ+I1TXKUxsuaFrIx5EXXRrX
# DATA PHh1PcxBKMzPOR68SymeJhXvh7Nowud8B3x2nx5Sh/m5snoU1hC1juqkJ9sQGPiEu+nNYDVQQBOlG7Cj8o5X8HFrHQE+T8zRJmuB
# DATA jOwjnEszMjx/iWPOqHA43c1kCO/DhXH3ehNcZvUjeUdMPy1mMBvSigdbin9M2aSaDuDkoRbTh6Wmmg2Zy1OWABgsErIiFqtqCC/m
# DATA YVsTgrPenPV2nvWWr2FOX8fp61zUbNtoIF6X7s49bGGz5CDwGvg2IZxnFHiensbbtuESu/s8W64uZ8nx+gfbH1gUUVty9DUubHRC
# DATA YseyT0BnsvIC7o33XxOfqG6AE16PQiFJaOY5011lV9grxts/Kg3eRKS1sCn5vCEKF8ch7zdqqM0k0Yx3H1WkZ7/FcSxEVbwQpjrg
# DATA 2w4R1U+ZeJoLJpq1SvMKoymeEfpZe2n4wmviaFWR0veYSJmHXptyh59FLsCb7/gHQfW1W1NlFRbvaah7Glvu8avqJvqQ3XVLopUl
# DATA RdnqOjfVKhg9mDWDuS15RGYDP8GGRDKm9/KeYJVOtRqK0UtXzeyS9DzxMb9oRuP0XHLglgSB+ZPKLVmntUPJLukdaubKHcvgDDEh
# DATA szoAW5qKjUZp9gtKFYRfjEH5Pg2G1D+L0ai91lb7xxgbTbjls6FoBto4ETuy4t3t9z0+E6vMglQPn5kN6b2HNRSl6omJgBlpF5Bf
# DATA F0cvG6ViiFOPgzdiFwa9bbYYjfjHBZZhaVCPE238/yiNRHlHRGxE9yfuxpTFIlWvRaR0nceCbcpRILMEhgWb0uiJMK+JU0wLKUkT
# DATA 6fy0yhXb6yMI6Fu9HMbAbsR6mZxp3MFLkXBpvPhWsz0AOsPZGc7nGc4FA8lZzs5y3m4OPwOKlR/T27hxpKKZF/ZVa8jM5oJmIwYX
# DATA o/PGioj3ozkV6ORIpO3y0ovCFpsOMG5NlQRkppQoeohFI7ngn8V2RSkFtWXxtWGN9ee0kLNu7BTjmrjMjEglLBjsU4LeYijRZTHs
# DATA 6WCA7V+Q6eO+IPWG0xP62aMSkuGS87riKeMCkpYUu2OMu+hnpgPuGDjPLflK8VlxcvKD3jxkb+bdBMPVyIx0JkV20t5jp1zYIxsH
# DATA Qpon1GNlKcPIW+Ypg2yIZmRqOEp5uxgsHSTxiGyxVPdqfSq8IfVmXEqcTDnlQyFMWFQcbkQynY5k7iRGjPaXTcdkNc6VumAIq+C+
# DATA p5VCtqTzrXDJPfH2hKIMxVWJMtZpvKf8j4MoomT14wFL+9HsDoYaBA6xhxH7EKhazWULBnOU6Rc0RfzCJqD3MeN8POYUIkC2rJhN
# DATA C8cgVUWdEGPRdRdLqdTLOeozNoluSeRHUbomgWJW5KrwqqCqqepkpbLf8gSq8KhkIzRBHnWSaJ0RiyItaTsSpLiwH+PsnQx0Yqcq
# DATA MUmqvR9B/6VPmUh2Idt+SD7svAUZE/zEffG4apcyw85Qu8fyTrEn9VRaS50O4mTMiyPr5racqI8pb2Q+DtbvDMdIyUwyauvUgoz1
# DATA nC1+p+K/lvspP7g6kimgpudhKrYw907e+1rck3pXhj2wKa2Q38aHTI3nPpvHmBqQ4UslHS7mMbqNMGGdrrFSnmT1U+lQwJcStzFZ
# DATA CLiuphQbU/uXk+mJ1E+0Emoi6CMh2KoT/NaUw59jXyVyW9oiJWgGVwJ3jTy2iV1i+RXQ+KmUsaUhHhlIV8LThYSKm7KPbCTKMEkh
# DATA FTkOSGNHRriiIJvrhnmKMFkW1WTNfMKWlbXsfLGZX0Br/9GjkmHozI8A+U2WNkHn/zv75envT789/ZfTrxQj56vTb+j/X579xjv9
# DATA ZzBt6Icv6N/frKJz/hf98Jhueoz7GX7zzdmvT7/y6MtvDUTnawpULvNXgHZ+cfbrknf21/QcPYPbQM/5lt70B8b4/C39IEydP5w+
# DATA PvuVjsyf6JbfC6gHsB3H0nkOZjPolHF8iTqcLv2Z50Szj6IphZPEPW2CVby3H8xGMj6PuEeMpG9Ih/GMeouR5Y3QnSNWEWdR5jPI
# DATA 5kLT0UiNT/RSLfO7FaqD5UQVnmopDq2Tn9/oHuSmwTrrSub68DpZ1TG3wqTLLhcfGInetLn7PfnOI/oVE3Z4XFPD+lRtbsVg6gA7
# DATA Oxbb1SN2sPYesfWJwillLkY2fpF7cMikUZQzTIc0nnA+stx+OsdMtbBbWaM5EYQ5lBLPV/g651e/zQ7NNS3raWF2zk+G4+w4S+A6
# DATA LAEN3LmkAfCSODdvbPC/lrF/p6H/oiP/zQz8Uj1X8yFj8Dx7res6YDxWDjCKJ//qNeldBXnQ68YztZKoCo/yLMFLFfgmkqxJVd6U
# DATA PCWB7SXD5Xw45lDkgAln0K4IHlVk2UIkdcQjxssssFILlfQ5cnuu/LNyTG4QHk8xKijWjI4xXiBwEx5O6UFtMahzdYeZvSDEIvh+
# DATA YEachJO57RbrTWeOseMYO46xc52MnV1HlZ2mObtayTds8l/G4r8Kg9/Rdhxtx9F2HG3H0XYcbcfRdhxtx9F2HG3H0XYcbcfRdhxt
# DATA x9F2HG3H0XYcbcfRdhxtx9F2HG3H0XYcbcfRdhxtx9F2HG3nWaLtBI3wsrSd1qAx6D1HtJ3VteedmDucuyr3sCvT43c1mzmFtEa9
# DATA kOv1ZjvPzYmi9kCBjXC4kaLX40BrTZYB6XGogQTDUhl+vZmH+NQow9egkVp1rx5UPdBt/EZn5LerXtAsUHuafqPR7q6Scuo1r+53
# DATA fux36sN6+zgIGmO/5XvVH/vV2rDeOq75+Sj0gn69212TiEa7miXCDzomEbV8AEEn6DdWiT2UsV69FQxVLlr0HPPACj2neQl6DtdY
# DATA i55DlT9Hz2nU2+Fl6DmNfjTwM3pOM2j6rb6h5/Ta3UG/k9Fzms2G375+eo6q42WuxmZcqAlBRw+3uZvWOapqPI6UOscnpTZbUrk1
# DATA pkZveLgzaaf4NuXgtl1bYmKou3C04GpwO3aIq7gdNdFsG2MVZXzIOzmGYX96clD14N2oerokc4Aebterr9Bud2Oat2T9JJfrhZty
# DATA a2UynBdgOIcb9gOsjlaKkrTOUyvrtltCVl2NGtp0Q8lqRt3E73xXquozNlN8cqV9jo2Yyzy7MFVi9OQFVoij7DjKjqPsOMqOo+w4
# DATA yo6j7DjKjqPsOMqOo+w4ys7LRdmJB2K/Yd0DNf6h/U3qzm01YqqBS34rcV3cP3xkYXoeSr4hM25zMDh1ZIJ5lZ4AfufTV15dfYeq
# DATA 1Id6QFEvWb0xu0Ud0KC72M49VJCgD3CMS1o+m/KjJZ/O0W8tRqni/Vd1Bt46lMYHz1DWVKFMFMr6Bvrh9W0j/hVlhbGZTVJ5caoy
# DATA fzDP0ky946evvGedvDPJoO5SpUAmuoVzPu4IujuCvvMR9PyBMHcW3Z1FXz01uFFv81k4o16o47nWYovTsOePBWhRmdNMLUUJ38b9
# DATA KExz6BY+EQ1lS5CLeKRJqTuTc8JaSYW30hVOy+56Bp2TwPqMGMtZnE9JgtKr4EKdiR5fl2UXEb81h0HVLqtV/Xplu6IK8ielBq+E
# DATA w/WPmZ65ucLbbSH/GXE4JnpxamX1ZpV3YxCzNLp8zmu8W3eY7tN+akWhHRYlDneiQ5P7WNx1k6C76lI5rO+rz5vvluP1rHLHnzbf
# DATA yX2ukpntRZvvk36b08+ftojKy0FTLecudqit5o4hZouWe64mwH9uy7pmv8Bbz12dngfIJ53nxTwriG2yW9/0AmJVc81LFpwb//EP
# DATA /8OkoxhxK/9nLFGKPmcUzjL9VbWUyHvSkgUkEmCjTVmKYQIleNaihlppTLWQoUzhbEZ1kvV1qWNG66NJ7GQux/+hxzqH/pHWoWWt
# DATA al780CKzJ1S51WFx5fOyW2Z28lk3jexgtXGc4bJKiskZffSSLrAvmGsK3WuBAIqqrRcqoqyiXrSA/uZ/by4gXemleN5FMVBFTnUB
# DATA fXwypTaaUMfm6VN+qTJBqE9aTOCJpCFpVvHepVEeRs54eiyCFJQGFhyAsMFRxN0qCkj2D6tyirS6hSqtJy8Vk4IbKxfTLVy0WP7u
# DATA f20uFtXFSKmIHGhvmtBkxLSciZoIy2We5nRZ05V1leWTNwvRsPpiOoiC74D68OmJKqK8HcnS7GwW58ZB63I8hxH95KVkp+jGCirr
# DATA ly/cw/1mc0npPl6K6pMwGXu8uyvr4k5wTeA4/WNoYVPJHFHB8PoF+rpIhvtJX6Q0IlaPhc50NAEER0pAzQa6EZM74rlocmB3rP0z
# DATA UyeevHyyZNxY6TzJCPT//PPuI9CbGGSjRIYESwd8zHY1xSu5ryxtblLhiNXLQ2+8oPFnFCbYJzeDfDIy2vuxGI9qgCETCQwDaTYo
# DATA 8ScviVx0n4em8ve7NpV708Hc66LahyidrFvDGN+lLBpDywaaMT0aeTA5YEXosP/TEPtzVI1PUVgJ2+PxOB7hvAFyCioVZKl/vohF
# DATA rQYqiCysIgWoFaGvoKnkknGpAsobgeLRtI1Ac0Wy+84HU+171JpCPPtQPsFpIlRGDNBT7sR1wSrhnydhB70c4i4Ozu1caZdwpTnP
# DATA 2UviObsor/uZUHfM7b/cju2WOTcNpHNs1SSL8oidWhvJ3c+oCuRzJJp2nja0ve/xOijeq63kylnea2VENxG9V1OubjPq2OJ8wSSo
# DATA 4vlGEpudSSXxHYka5MnUOC4yJ5Oi9imH8BhQbiPzlxV0yVukgi+FLCAFg50RkoS0qIW9ptYofW6uk5me5qW0wD+Ap2tyBGigAMZF
# DATA t8dIgVvKghp8ozSzDoycKMzqTFTUVhL12GdCFutcSgvzHljfHjbiQm/zOFcfZDObZBZvV4Um6iRr8KJdqHMLOVx5mYxHOwhnPjrz
# DATA cWfz0a5rbh3WrcM+odW40Ui9nnXY94X7aStFZ8TDp0OquAlKOO/9QfXiY4O5ZU71U4bXVreurBdmC0nZ8timtUV7ecNerdl0f8HR
# DATA XlhK2PRUzv2b82lveqLopiy6WTc9V/SeFb2CG1dOc6XAm6wQU1Snftzn+iALTa+/puUrVbGoe8Evlz2nwhJX50w16by4CI5D5pq/
# DATA Z1tUnubeU6du21TiMtOv3oEizpsKxstcA3p+EeJYaJozCXWGnj5Vlup0ZL8lmunxRGacbIJHeiZlIJLUfsxq1YJNBQqNnsFzb+mO
# DATA BH2LPTx7SiCEJwDGZFdPfQJLXPoeWXfsi2uZ95VTTCDcjQUa9cSt6WrBZfPG9U7jrK5lewvB8dR9FJV0oYTPZ4C/OFayBQdkKaTp
# DATA OMcG/B8K4vft6Tf07x9PHwPD99jDN8byfQvW3zenXwHKt0oH/N+nf2Li3+/U3Y9Pv/YYFPjb0z+c/V+nvz/98uwX9OwfVKBfK4Tg
# DATA 12e/xDX67duzLzz6AiKhgABBJkQc5DkAC5kb+CcHA3werP5c3z2ITsh24En0LIR0rYIAoFcfDyAf0YVkl8aAUMeHVdm7Cqs77TLz
# DATA QHXPXd1p6T57MePXoAlxeGRk9MR/Es0Xs60IwLuQuvD6ixSbXag9OwBgzt7XvcRN8/9Wi+X66H9sYTFhJbs1V9+KPPNb0TKaxRFZ
# DATA G/r+t9UFDypDQGhPkyvGALJ6GCOhF3Me/9UZLWpijgS4axFePQqQ+hosglObn8QDdDoMg2eIM7bLJdMH0NCJ+OyymPIwWFELqXPr
# DATA zbGFYcHS//Jjqjaf6L0nuqKJS5UscWbcYBoXH01WsIC7V8vNts5Kw3tacMDdE+Mggc5CuDoLQaMBL2UYvBxOwBszCq7BJtjJJLiw
# DATA RXCzBoFU0WJ2GDPgmWlV14EEtFKtlr82RFHDxdh9cX/pHSVhfxEq6F+arT5AxjC/xsaowfyixFI2fWJp/phdT1hrY1nEdBb1MPIb
# DATA U2wnOKAZ11mZmxKcyj46ysAB8GVcAcvTQRmVk/tZqkMVDyq2OD4biuUAHx0T8FQcFFsNyZ8ldCnltVRV2sp8k0VCjizfaLKv4n0Q
# DATA ASAnF2TT3r0FzJBkujgaeosJFdNczrDzi1OHEXQYQYcRvEaM4M7D0E6TpIsa1Dc6R7jMFOEqZwiOKuiogo4q6KiCjiroqIKOKuio
# DATA go4q6KiCjiroqIKOKuiogo4q6KiCjiroqIKOKuiogo4q6KiCjiroqIKOKuiogo4q6KiCzwxVMGpF/YF/Saqg3w6ievgcUQWLK9A7
# DATA MQXz8LxO3YLntaoGntfK52u/F9X7gzX0vWZg0/fqGX2v2dmYt1nBjP1q2wv8luf7da/d8jqNst8IPL/uU3nR1aDltdsFLF+r2Wl3
# DATA 2+uwfLko8z7M1fjSCy3kod8y8W3kAZPVqNlrrXk+CILs+Vo1Qya2d3u+Jq9U+dUIsvza7fl6w4p/zcrvHd/faFvIx3qtddH3+027
# DATA vP0s/rUd42/XFylbfry+2+PNlp18G/a4Y/bLIyr5zc5F35/PveoOr78IJFIaiYZESl9mQSJ7rbDf8vOQSPOIgUQG1Vq30clBIoNu
# DATA vdVsZJDIXrVf7Q8MJLLea7bb9QwSOfD7zfbg2iGRE/Tn5fT+MlvnkCOUx9EVrDsElqtD21xsP5jXaoswZ/rIy2g2g2n9mj0sKsPt
# DATA YCrQLsrb91Yo9p3aytmNWJmLqF70UFxEKUF9j8qSh7vmWqVpUQ09O1vUbZ7e1ZLPGz1rxT75nKO1AHTcskNB7UeQdJRT+mEcHUD0
# DATA cjOl0eRDqZDcLaZfsZBLW8uLnSmmyMQeXKkmYj4Fu+QUh+AokI4C6SiQjgLpKJCOAukokI4C6SiQjgLpKJCOAvmSUSBXIY7j8Og2
# DATA TD3q1XHGjJJ8S77qkyzIBIVcfN9WFECrepWeprrwDjZE7vn7r376yr//Q4WJh3fX6gzwM3sSfjiTwwZ4IwWzb8IJEM7/+VLCeRMt
# DATA no8vjcPJYhCyTr+c6pLziNScZ3L0DYeqQkEuRA/oRj78SeZASkNbjpCYO6PjTt+70/fnnL5fc4TLncV3Z/Gf5Cz+Rj3Oaz2jL4qI
# DATA Uz6InB33lmHldaPP+fTlY25Cq1NGO8iomigM+ICssjr3xuN9RUnULXTCDpBM0E8HYbo1c8EoWrYaeSXJcTyRda+qUp3kVSClN4n9
# DATA NvzrZp6iGZTtqnLReFuBmKjb10zsg8a6yAdW1Nu5iFcrjc1RN+O9HXV9UdWjvX50lEQ0VT8nBVZYJgX2NZOC5trsr9m57wdbMn+j
# DATA QqduJajR0kE8r+qc1ojLPES6M5HWrI+458w+zJvm65sMvSrGkfXuMmvk9g0ssi/y+VLcUTqXrkSeFDyjqRJZGHxzdykox1y/pHUH
# DATA WL9Ch0b9CBmBykDEfG8mZkM/xtyPH4OGMEtqnIRLGXikOHnsT7WwxtEipBFnHkUsDa6ELT6nDo7MLxytV6Iga2K0g4Dni3dgvTAq
# DATA OsvaWdbnWNYFo8lZ1c6qzlnVm9lKz5LyVb4VhCa/jPjVj8DfM2pHWMXOtI5YTwYu8ZLRbxJ0cTSO0xlL0HgfG7oKG++smxPBM3cS
# DATA MZm15Ok9GxiVohmW8RN6BPWnaFHnCY4rYlfmPhr634mV9NFwmsQ/mxrJG6XgH3ppOABfJ0rIKGIJJlMq6WyaKaSzRBGLRqlZRBSm
# DATA Sx55h9NxBFEenk2Q3VcSToZI8eBeGq1pYI1hQnBnlVJuYRVBqYFjq8KGKUPOtulHOu7vQZgn3wFi64RS7QEPMusQjU20mIRs2FC9
# DATA qnhvxJMp6hA9ozG72hCYRA/mbEjykgoySPWj0xRuK9XDKhNIqsCYX2aBQtcZE2vT9pc2GGE0PdIp/AgnmqXcpFrl5mwxFmSh/hFn
# DATA YkWGuyASXqOlUsvnHj+9LzUtGzf0pkiRf01Z/3UAqXZOhFYkZegp48I8PgsG3Dayd55uS9SHIuclrSJaKsksjNSzMXdhkkZRBRP5
# DATA 2W5WHuwAzIzTcG4Ew7LxiPKCKiylUSacSk+Jsgy7XEfYX8JVGUdoErtCL1P4xjk2DyiAORmHcR802Ir31pSbJIY/o0wGEThlMA7Q
# DATA +SVWbFYISGxZnav7auLSDVVhLywFfbOeYpik5ooMEku5oEX21eQs/zz/mJ966cWp3LSqylMg1Z9lfRkTC6TmZlB7JbP/RO/zDXli
# DATA FC4VOjxvqqTUE17tOwMeQhnX04/H0v9c7RuwTfHOB3rsQJpm0aQXj672LbyH+23dgvQSmt2DXu37GgKwGERmzxA1PLYlJ9Ta8u+6
# DATA tRhdG4P2xZtfORKtm1rtLhnsJlIv/ETqoujZZ0tC2OzpvQ6GaTGzr5xgukbp+Hx+6ShHUBANYHZD5nWFt+B1ny0d5edRQnRH3IKX
# DATA 21iujfBMblXyxUw2KiuT42zaW/KOoNCczWkwC/NCTICx1crMQ3s0Bbb1Y0W1FZOmdF6YlWbehIInQdvfIqCbq7VkvRxH5wtJo06O
# DATA w5kGOexUBmtK9MMkYo96Tg07jdJUswpfItMtI1x1w/tRksNb/dPpV6BOnX1x+o1iUP2eMVdfnv03xlX9m3f2N8BMnf52FW71j6BV
# DATA MZAKHKsvzv7OO/3d2a9P/3T61dmvKNDHJe/0X+mWP9L3X+C7d/qtCQ3UrM3Aq1+Aa0X/dUyr54FkS3UYz8PZQBWMJbBDxj3LEEHW
# DATA VswjQR+uCciVq84JczJxaUzYacH90kCBefpyaYo+TvbXCiOPeo6UPV1bEVZvYAMt2kmEzsIBrGwDVDqBm6ZXFUvk+thVkITuF967
# DATA FlnFVczc+BZXuOuBVdGoN1ObflFLsUl42g+XvI+Q6sf9yAGrziu3K+dUvYFmwCUwixKcFWXFehzHGzBgW05femS7Q8tErYJYW/D0
# DATA ej/E8o+SqB9H8EaDUUB9apTA25Utp6h+MZ6QObSQHPbGi1T6MzHDlkL17sWzaIVitUtN3WzPFJre06JX7ZIIx61yVsClrQCNqbrE
# DATA 4P9SeJ5uaOC/8nF/p2F/11H/pgZ9qYz51JtB/mk1luugT+WT6A2j0QzWCRkeQDCbyGUJTobL+XCMFVlJ+oEMtRB6xwmXOX8AWhrZ
# DATA Iquj1GGCZvQuGfjhMY2Tqc6ORKTNeOsB1mSTBWspUvzHseECbWdPqd0R8DBFWKKO+EyXDMQc+w2Dubg4LIOA8UQ8FqRiQpTR/vs5
# DATA 84L3AepNFAoFxC9hAQWgpugf7KmAnafXyBfzKeShekzqcoApB5hygKnrA0ydN47sNJfZ3dS9Qav9Mkb71djsjiTlSFKOJOVIUo4k
# DATA 5UhSjiTlSFKOJOVIUo4k5UhSjiTlSFKOJOVIUo4k5UhSjiTlSFKOJOVIUo4k5UhSjiTlSFKOJOVIUs8MSapZqzeD1iVJUoPBoNHv
# DATA PUckqfzK804cKTtTgqZXa7U/L9fLfrvt+Y16OagG9Nf3fPqn3vHoaz6HelG7W2us8qA6LS8A9anm+dX2uOwH9E9dfS2AoCiTq73u
# DATA OhCU35GAKf0xDdwafVSz0Eu1RtMqesVBEihRHlwV1cOoEa1EtN7yvaBNyW54fi0Y19plv95Q31biGXW7g7XxrK3Wr2rDqzcaw2bV
# DATA f9+vB1697Q8bWi/OYmA16kG0LsjVGtusU0xr/o879XHVCxpl+sdvjwN6DRVLG5/LQZu+rP5QeGm73awFvS0vvQjqSFqIRh1JY7NQ
# DATA R91qyw/6edTRgP9no47oazio5lBHA78/6PoZ6qjVpawKDeqoH/YanUaGOmrXG1W/ce2oI95hUmbTw2YJqcjmZ58+RkJP/kvN3J4M
# DATA 2EwjmRlsg/zwyJW9eQf6UM4J1zROOFl6WwUUWWGvOuR5hJVtc/RQdH9XOJG2NIJiAN4Fxustj20fvDdCiKwStH2BnpjQm9NTKNwW
# DATA SrWlijafP5uT40hCjiTkSEKOJORIQo4k5EhCjiTkSEKOJORIQo4k9NKThAaKI8RHryjBpZPbg+/JpeGyL6uHgP2QcVNKzU9pyBYl
# DATA X12aq8uIemR1WdOH3kG4TBAavEo5dMR8oE8ohnLxJA8iUr/fo+D553Ttz+9OIIoEY4Hex/ct19738XQejuR8H9/1fjgfVthvsDd4
# DATA 9eTV9NWlutnmDGUnWdxRaXdUOn9U2jrX5A5MuwPTm6X8noGD1DiTOsiqebj0Qvyekzefs/KJ1GeUgJEIR70p4WfI5o1G05PtZ33H
# DATA 8QM+fjxLptOBPn8MnXHTUGn8xVaURRKlT6BtTiNiskRS5pQlSJ8+bnnXSxczdKpRX7XoODXkI7JsFNgooQEPtRNyeqN4jkWcKU0e
# DATA UlbCFpBJL1mMu4fQhoknfB47NYeqB3D2HvP53U/gws0pmCSs6S4K2mlvOuUneosZZLblXPM2Be03YUMkS9lH5/EQlSVtAJF1qAAi
# DATA SC7VSRT1U92dSXrTeSLmMpXjcDrq81lXxJwSS3NglgNHqQzw2xFFebRkoXCTbabsRFmHZdJxKl2ronMaMJEbTedIOl3qTk9GXjhK
# DATA p3wweKtE+DtUvbnpyLFtemuUWIXHgs1dtjY5u/TNcapP0Z+gLqJ7ZnGfEc73oh+veKyonvXkPWxIiSCPHo/4ZC7OxqcV701Wa+a6
# DATA 62lADaoDRR6hIrVhHxuBOCxzDFGp+ofz80TdOec4zic0kBhdQWxHxfl3D0dp8DJqOuGYX0cDHZeOkoTvLeZSuNhWM1OngUUn3pz3
# DATA xpVRrChcqBY/g0w9w3FSo2h+X8IT/wqHSKbhyM6S2JznDpPx5XTN3xAhamQdNf4LC5ujEV61svlHyHwU3gDOaemdrkHQPGNbiuAR
# DATA ioINUS/TI7gGTXOjzMhGzUS1PXSzGPOuQeL8Lnf7xlZSahI3pwT+4hzkzgJxMwo3o8jPKIpVyk0r3LRi5+nDxunH9U0r7iErMhyO
# DATA REdPKZ55bcCbQJSKI40us+fL2zs6D4upHzAdlrmQ0TmqlwGSVjdjPTPXHt3yA/3F2/vueZG1HzQRzl3MKJ7tdXGuN6wod3YlqLK/
# DATA kQklo/kOsVS3Z4hX9T1nUq1Ezc7MWp6QuiVq4vSkn3NeyR0iqR80sTQXMru20jovosG2iG4Eocr8FaOV1dKeXxqqNLU4zYsdGc3S
# DATA d6hvodbhHZm5eMlrtr/rmXrrjcmkTr1aXd1zAv80zfJpIh0dJego+SmNzML0W7hZfCN3R/xV6bDJzNRATmNWq417pqvDG6MHsmai
# DATA pwxYBsOkHmEVpMxYnsvqy7SAbSqsMnlaViEw6c+mJRI7dfog0ipoO1BOXxzb29F3nO293ZvvDO0X0tC+KGXnKQuh8g7gbIPsqgFq
# DATA Q2hYdDDUHmyjFypJ2Eyhearyqc+FrCD/94qZRgWh16smGq1I5a7lGe0gXmvto84kbPEtgnDlNByUDEGHraxFOlQGVqGeYqe4lKza
# DATA Lf7asHbnnSTGug12KbIXkS6BUR8/gA3D3n85z8W0wzhv7tAEErPAaN2yi1LVFCFT0SdVBxl4C5cyefIGDE1LLY+qsVpMdO1438Oa
# DATA FWJO9l0h5iK7axZVKHa8fmHahGiM6mUZxSDFcTJsz7ZWi1g+lZeecBZxS4TR7HeMLR9rm0yZ/svxvYeVILVAp6fPUV4cNcwv7PGS
# DATA ycis+lEcFXwSKxBYBNscUXrZunx9abQ7LXIQGW49cHgsdtDfn351+ofTb89+fvoY0J/T35/9mqE+oAf9nBk+X9BvoAv9ZhUetPLw
# DATA 6TdnvwZu6Oenfzr74vTL09/Rj79iBtHXJY8+fXX6dZmeeIygPb7nW7qH3iFooY0wIQodb/mS3kA3OqDQs29R/wj6ZbxOzL2JooUt
# DATA S7IgiEvS0ardqUl0BP6ylnOWhX9VX83gnrBoc44yTb3xVobQm8NQVA0syXDHEbKsa9Ul3DRJaF25XB9NiDcEDKczc+Mn6sJ6ptAg
# DATA zrrpd+K58QRfMU1IoMZsL4ivyCL6vOwcoV1K7MppQnc9Aa8DBF6eL7qRKXnx4MfYQzv2ZCd4xXt/SjVgYkCIVIjH0HuHpAfWCFjD
# DATA A2ZZqDa7hPg8kk0fCdyHY+YxirOOjS+BNUIktggP2l4lNxsxa9rZ00IHbU+Cgwa5kf4iI73mBF1ygH85XGc3Nbhfy9i+09B+sZH9
# DATA +gd2qZarOZBtdL251nIdoKAsZRDRogDS1TjP4XHDZk29+U/Hd2HSzoecGCeiCxAEmJh/Z74JlsCYtqK2hPJbxuGEUpeadEtqTfCC
# DATA GRrPqAubzHfCBsG+muMgP/KBQhok1Ntlg34sy/16YQvBsJgcQ4wMASiJJKsMEnkpQOWSNdJPgfmZDgRdjBdRRfTuzZHsmD0e8cCj
# DATA VnVfaCgn1FFgzyDaIG8wSJB32iHq6EGOHuToQddID9ptTNkRan6+zXvDxvtlbPcnNd0dO8ixgxw7yLGDHDvIsYMcO8ixgxw7yLGD
# DATA HDvIsYMcO8ixgxw7yLGDHDvIsYMcO8ixgxw7yLGDHDvIsYMcO8ixgxw7yLGDnhl2UFQdVAfBJdlBfrvWa1SfI3bQ6rrzTvygI5Nk
# DATA 3kWYZ830G1F/UN3EmrnzWi9OYP8L2CeQhCiwT4tFGljewPcVYSh3e7NaP+d2i/NDYXt0j0e/lf0O/a3Sv53GD+j6yO9U6VrTC/w6
# DATA XWuWW51yUA+G9c77AYBFrfawVR/7tUa53hg218WkHmyKuAIY3TrKVaB64CMy9IZx2feqx4Lo2ZKN0aDbaa5HJFVXqifFuRFUh816
# DATA 9X2kut5pHNer43q1Xq5X6VMRQdQJW93muqCDi9OApM5rGpA0H4sGRMnotWp5GpDfqrXrHZsGFFTr7UY/RwMK2o1aM8xoQN1Bv97v
# DATA GxpQo9bqtqOMBjQY9Abt3nXTgJRRst7xodNasLXUSISNa+XtVohHN2PYye4tgn/MRGndpEi70TDXLdUrdeb/BMz/WV2PauYjpY0b
# DATA q5sW24UTQjkeJuUjTI3Bs6j2o6OStfZuf/aCzuxB6Tu1aqPV7LLbb7+0OaTOBYPSUU5nUe+iVCJt88J7uGJSWStymxfH1VK4+ITL
# DATA Kf0wjg76YXJ/M3soy+GSHfXNNkfB7JU6xLaTIwk5kpAjCTmSkCMJOZKQIwk5kpAjCTmSkCMJOZLQS0sSUqSfj61jXdl57vw5riKG
# DATA R7hBcsqb8kjThbAjAM0IdJ7euMIwnzenYxZAXznkzcfbsJQkalUhDqpMJ+r4mhakzR8UkzYqEzl90sKdcXZnnHNHbdxRZ3fU+ZJH
# DATA nTeKD17PEeh3Yta64LO07IIsnp7VR6GfNbmNm9DjVoMLqg7VVyUZjlTu9cbnSTSbZ02HlV0xIs3ttdrcDVuk2fereZnmxhapax78
# DATA IOmiei++8JrYskZFWe7JBK71Q69NuTO1JaSbvNzzEfV9Ci/E9eS1W1MlErjmiSZnF40t3i1vnkT3WSvy3Mca/CLbDBjDoGH55Pyz
# DATA tyQ1OwhVv63rJ6qshyr7/KpUvx+F6QKi0ThY2wuTTKD63lwk+agnmU7ncoMca4asT3gEsWf4o05ozKp4P+LBbRQdU6VBB4hOdazC
# DATA 5mas4DTTxAgPJVMyJyveR7wAIKaRPMB6i0rYj4aTJQqaCiKe5+SrAdPKHduXc6RessAZbxy5DnHAHhqOZjyHfiBZbFRnufBTmp0t
# DATA 0lkk+oesmB1OFgMMxAnmUhIguEj9eDDAlUWX9dRjjNMUGGN31tl6SoSAkjDfWeD6RTnn6+Stnflqma/OXn0p7NWLals/ZckeXtfO
# DATA FmC3a1vfpdGIjUY2INmOTTMpCuYopFs0rm9a7Oe50Lu4Dlnr1Xp95dLWazWdLitvnS36a3NMLApl+0Qgi3Kdy0St2fxZkkkjQE1e
# DATA CqLXVbw3RDeIZkkiVhOFE5gon0BESOReUgxujBkVgiNXN5hRZHXFWviZbLgp2Txk1N2nN2hiyMUqzg+1EItRdTLu8JdL8SSXM84Y
# DATA csZQoU913jznzcv3nRutqKcsaMg8YICLp6OR6OwXgd2qnYRpJuFX8d4RTjdbSevk+XJafrNk2ov6oHGLFN00+XwRiS/nSfjcd2MD
# DATA dTY03jmNoJoJOI7ngpqWkdRjLReOwYIb+VG4OKJR8yMahjUtsMQBiFkiyz0K74AOIxwM4BRjV0nm8jTj9LsTjPdz4dcuFC0iGnej
# DATA PkTQ+lE3oRFZqMg8hLIIIHYobUVZy+ifyTMKDjikqgA/KGsKKtMg1dYFlOPgr0nEWarEp8kG6I+ibphUvPdgPyGaVEkpc0MFAuuH
# DATA 6GCAROiORHhtyMJ464QM+WNqqRaKSzYF9fpzKvh4AJ23cYS1v7i3FUY+ZFVrrjyTOTw47EU2Sf4EUI7pYOAd0ZClkyj7JL3RgjK1
# DATA F0Kxkesx8OrhSbgUx5SOpyrDVLt1OPt4HKBgVMwpX1JR4IZ/iVW4D5WsIaQwEz5ZoCquqc45sMYc9Yd5I16XIhBt9DqrVPNII2ML
# DATA ZMKZD54JVUNwyrQsMmOmlPgYZBKWf4pH9HNJ+6E4ARlspxcmyZKVG+9SnoXst1MBCWFe4HGa43McsiRflkkfRDGnSvzESv0SLrmj
# DATA 6bRvudvlrVNqaDQaDqSt5YvwcrBvtOUlqz5SH/P6hWHfiNtVw77FLo+lgSv9wngCcHzUvwbo9xtg3iu5ULV15BoY358UVEiv5U0M
# DATA 934PTUP6GBrXZFtOKsScq30bnwL6xFASsUI0C+PEuw9vcbiauuskir8YUx0LLjMNk/4RfOs2XuZ/KozMtwx1AR3mK+/08ek/n31x
# DATA 9utVnsw/0X2/P/2tIF/4Lia/gArz7ekf6eOXzJJ5XPIMX+bx6R9OvwSu5jF+KuunHnv09UsdFN1GL/zF2S8VXIbicfY3HjNmfgs2
# DATA DSg0DirzHGAaJ5rZteKLm0VTIKDVyD0Xgek39XxN/B5HvG0bg5yChrF2L8sLZ+QuM/BR9PRQuJj0t1Jm7vIt2ZsdYyY3mzM9w01T
# DATA ZlbL5foYM5xAc9f3ISROeT0aFO/rQ/vZAL2w33eehMurRMtQG0jJxk5EwJxmGrDGeCaGgnBwme1FdeVUGdMJ9WMy4/nEnpg6ZL7i
# DATA KYjcxw88rhfeR7w9QNy2R9gfuW5TubAPodGulb5RZpNozprm2PtBY3i6wpDZVvM22ykrbehp8WO2Rd/RY9yQ/kRDusbJXGokfzl8
# DATA sjc3il/DIL7TGL7jEH7dI7jUxWKys22TT7HFXAdSppjQjCxjNCeymFNuRqFCzMD9xnID8HRNqEhTWa1FMgw/Q4ZVoCeO44RxMSgs
# DATA jZWhlIcpLuLIuCEKYzVUBtYLQGSWsLbYtyshHsk2M0wT6GN3JB63oyTi8wCS7Xqrm/Kt0+gPKQT+fi6P5BDjP2dJYtkMecxIlDhY
# DATA jIPFOFjMNcJizhkzdkPCn2vZ3qh5filO9RMZ544P4/gwjg/j+DCOD+P4MI4P4/gwjg/j+DCOD+P4MI4P4/gwjg/j+DCOD+P4MI4P
# DATA 4/gwjg/j+DCOD+P4MI4P4/gwjg/j+DDPDB+m2ap369VL8mEGg0HQHzxHfJjimvNOdBg7W2pVz2+0hrVW7Tjo1H9A3/M50m21WvX+
# DATA anY2As9vVylDW8dBvfkD+p5/jupmu6u4LFyWUlZScEvhsAQ5XYl6J1/G9XohIt2o0yoGGAS1ywbYr3aCVnMlwHZwtTGs1f2rjWFd
# DATA qs7VxdAuFCrLK8hDq1AuGOCGUrYK5UpiaBfKlcTQLpQriaFdKDUJ/OpaygUDPL+lXEkM7UK5khjahXIlMcwVSqN+tS3lggGe31Ku
# DATA JIa5QrmKGOYK5Spi2AisttzJl7JfK4SoLiQq94uDfzOqFVBczU49rK+Fpa2DjjUaNQs6JuEnBglmGSk61BV+WtB4sgAa7Y4VQKNz
# DATA 8QBySeg0nzAJuwVwEZ6Z2GiaZybmnsUzC+vNei3K88wG/D+bZ0ZfO9EgxzOL2v2w2894Zq1us9loGp5Zv9nzw3bGM2v36mFw7Twz
# DATA 5fVQGxrMTEic8WRLsoPC8l7oRWozP2vzSuWaRf98yEWO2fcjMmLjsCQxKexFWROc7YjkRZ586Grd9/xomOnL+l1y+naaHB9Fuy0V
# DATA NXZZnLZCLa462z4TXUfybudAJvIrq4d+zVokVvf6Qd4Lo6sr77Echv3pCS/EYMWt6uk6Z+Vthx0WPCs2s7kN++n0JFbldnUzA83O
# DATA 03M8GlZuFeokT5YDB0JzIDQHQnMgNAdCcyA0B0JzIDQHQnMgNAdCcyC0lxuE9lDV7pgK7rZCmeEzJbrESVIXcXQPGSG3i+rmberY
# DATA qM7soWrFt6uH8Wv8xGH86qv7D3GRbzuMB3sn8YSsK7LDlrP59HUY8R8BijH+MYez/1C3oNltBq0xCGSvHnTqnWYr6DRvcZT2v8d/
# DATA VBS6t2ED/ohm77VAOl5//7A/fSjvKL5ir7t/+IhlM/e6P6l+duc2vWv/UCTfcOG7HPSr/uGjiIx1pQVnxUX4bxzgnorHPt2t1Edn
# DATA Cxr1VLf3SKKHynFb/fzTaTzZ496KchB8ODSGV9WPskC7txeWulQc4avdElmPmSWvUjuKb2+0ZkcxCmYU2xXytjQPKjd6k6SNZo54
# DATA Ldv4MiPAAXK0+xm2Ekz6e6N4/1DyKP87r0rTxF11xXf86n7+BgzBKj5v4t6KnJ6myvZII+vM0U+nrOKUVVaVVcxhYKeu4tRVLqiu
# DATA slEU+xpUVz6CHJdWABlNWe+DNbuM8MrTFfK6CTodmwJ0VTxB3nTAiTkHS6ceynok9T2nJrtCpPMtIF3TxtH5W2B0bL6g6uMD5h8o
# DATA igKMTt2Twej0QyuMuKYE9UBMpM0sOR6T3oZ3/bw7fVEDJgv0vBtZYffjk2hEneg59wZVde+ETODCvbuj67h6o5VziT631Lq/1IwG
# DATA GY9Ssh6ivpHaM/I6ZGQZWRwx34tSO0yS2022h0VsvHS6SMDyHQhOBfrbYjVCwyHj04nXgozEiZLxoSQuPXXo3ojF0DtX1GKGtTu2
# DATA /g+lqUYFM9KFwhaZnZvWRl1VAqOdaHMvgmJINpY4o9MZnatGZ2ZdOKvTWZ3pufbkU9P6u8eoIY4ku7iBHEX1N0anAZKN414ytSTw
# DATA FmyhKv27kFrXpAe6xar2nRkUsxalBkMNKWEpud50PI6SXqzHQLZckwgrLdi4sLP2H6dsdueeeKu6S/jMIuwywTBqAErC/qXBFHsp
# DATA 1uhvqfNuqyaqcs+iJvInZZwqm0P/mBlA5goffAY6LeJwVPxkuUEEB3Xk19qexucLTpD6nLc8rTtMR2k/tWLYwWmKtgDWlNwXb7MD
# DATA tXH+Fhtwm+7qTUHcoOZyzDe/mX3d/AxXItz9IT5ssS5lYNYWnrhQbZMEg8QW8y5XwtjzIQ1aHe3MkA7UKRl2B3usZXVH5aWdFwUc
# DATA EO+GMe1cnMFcm5IF3x78xxf/d9OkohhtlbPKFFNSlVRBkvlSjDGy73hkApNHW5I8CNG0rwy7q8/zRe9uvw9pPHpaWEA9NDaq/TxR
# DATA ZH4y2Ct4kM0/GR2ZiKKJybBN6S0V741wklEBJ32ZlMpP74AIg5fUqjTIGkqQPnZyqXwt1J5LZG99c/bm6qLkMuxlseEpIfNwpPP5
# DATA LvNkaJCYlSTX9MSacy3EJoB5PI5sKNtstODZM80vF2LRMwFJefS9u/EYeTUgay0dAlbFpjcu+QG+zqYpm+gV723AF/Gafpz2FikK
# DATA iEOSRcmryGXT3i6av5vzVrVcnavo8anrneODztO3sLcn9Gr//g81sJL6lCdYPJiAZ34CfBDVrQXlHZWFTPFTz6cC7cBpIesvvYjm
# DATA IBXvQ+qyaep9Vyq2VF8QoJiTxOcVPbg3Dr037DtwhlDcJTyTVpu8Kt4P6GvEFZnK/8oq8qWzeHsPkcvmT2igpUkGBZHoPDbm7IAa
# DATA fln0nDIWGLQDqX6hMs0kD2XFJ5W+QO5GJYWfJlTocUwI5cEPoF2Kk4Ep65aGJpBwoqFUJXkZ/YYlFIkbZ/pRLJKn4JEdx1NqIerh
# DATA UHqeZ6PzaF6o8/gvi5hXPvXgrQtBMpjqL41xqNhcAdkG0oaRTIeQ7V46imeUn9w4uG8B6IynN13WN9UeQSioYlQXJVbumryjaC5F
# DATA x1mIhcR0Oo5w4WgRcceBp+OJTFSoX5pfSfdx/YPfmzwugYkUm6ptukVxa8xPptIhS9aiN04FoSlCyVGc0Oh2glB0PWYZ29go/NJ0
# DATA HU0/US2fbEFWdcY7qWvCaUXqrY/V5I7CxhPjKRZyee6AnoKxE9K9wGYtZm7eXJFlY9tcMVcks+5QA1MLvFpIWMZvMRUt85Wa25Ab
# DATA nhRK5TzW04vgcslmW87l4lwuawgKzsvy4ntZNjpQnimiQu6owOpIObJZC94onuOIMyuhMBITFEs1mrALJnuQz5Nwxj5tBMOzrFV+
# DATA Hj/JOvghq5J89OXOa9SRFtubPvqeO17XlrN81rl8uRCOpDss4iRWjqRL++1NUTvkbctJT0dFqTxmfjdbzJ7LYw2Yw3qOv3B61ErM
# DATA MLhzj21yU0UAQQ4nS7Nq9YPpCXDIS1V3Xvf4wgLeKbKqXvfepPsj6kxhDMEIySzh1zEJi8dc4Sbpicwe5tho5/HSMevvx4roqtlU
# DATA gNGGZJuBjwvtMjK8utMH0QovKl9b3okZmMkOSMqORW9OiZRifxmWnGzO5ZR53Dbl8h8ZS/kvQE6e/cYDkfL0d6dfn365Srgs3Pmn
# DATA DHiJ+0ve2c/p2mP677enX3tnvzr7xelXeAL3PsbtfxAEJt3+7envzv474JUeffiCbvuj3Oo4ls+Byeal7PdP1AFE09cj0Tw5556g
# DATA 4slueS9dyIRVNuQzt1Ye5AaMMYMHE/YITGQaNcCElRsc/GRYWhjy5vktFMs3RAZMUBkOYZk34aTR3zTAslAk10evhB1wbHX3quIx
# DATA BV1+Kj6hqqB54iNVJVEFJ/CIXSnQkndLDMOU/TVA/yhHubJgHNRy1xK8crzlXdilR2KrGHZ0ibvNPhxsGhBk+iwxtN+KB4O4hw35
# DATA 2LYsO24izQDXt04iCoN+TsTdv0K03KkObjZL8q3raXEtd0qEA1y6sf4JxnqNt7z4EP+SeGhuaHi/6tF9p8H9wmP7jQ3tUi1z2ZBh
# DATA Lp9au7kOyGUujZiSh/mEYVupJADBjmdzGQpnCboecOqGYTfmhb95qkuNnjg6wgLLfaoGqczjqR6rZW5Mt2VkNiPwKKYKieUvIfyl
# DATA UPxLdkVcIhsNExDTBor/iLp6nGHDGohCO+rY87bXFaykqknlnLEgC0IcS5ZIQSjIQ2QAVj7T8ixKymzVUQksxtzLHlpmAm5ElMtk
# DATA sG00GxwD0zEwHQPzWhiYOw8wO81kLmAP35xpfxnL/ooMewfHdHBMB8d0cEwHx3RwTAfHdHBMB8d0cEwHx3RwTAfHdHBMB8d0cEwH
# DATA x3RwTAfHdHBMB8d0cEwHx3RwTAfHdHBMB8d0cMxnBo4ZNGsRM7cuCcfsRJ3nCI6ZW3neiYxpod78RkZZrOWpYq1Chtfkd8nxPLKs
# DATA 3m5WW2syHNjNZjCs18flet3z20NBnVngsSKNLAOP1Vagb1UrrgWk2kpcq81Nce12m+1GuBLXIKC4tptXFdeOFddWe2tcFcxubVzr
# DATA 3Tb/mo9rza96AdXfq4lrrX0ldaDVazdDfyWu9epV1oF660rqQL8V9pur9bXeuco60GheSR1oNdvdVnclro32k9cBKzgKrd5sDZu1
# DATA 6rHf/EG7gMelDrXXuBzEjvpSDbGTbtmC2NWb1G20d4DY9QeNPMSuHtX71Qxi12g1G62Ggdj12r2o28sgdrVOo90Krh1ihz1UZVnd
# DATA 0KNr3eLXWbS6Ntuc2f0X49IVna61bKm1KU5XDpnPqezmS21u86XqOWEW6OqqjPI162kGJgpqytVprNDh4FPDgpP8p8a/Gy5cPKE6
# DATA 5bWFDCeVoZ6n06las46ydzlinKwYqEXctUVgXHtFf8FG2JxVAlts09Ua4/hyji/n+HKOL+f4co4v5/hyji/n+HKOL+f4co4v5/hy
# DATA hi/H6o0KJcc+T0r09+QrH96jr7f0rwKaY2Pz01feVsf/+uYkJA7rMcmMmWy9KB7tcehMVhP9zLTyKf1vcneO2yRY9YMCsKlvDIfR
# DATA 4fZpwu3xCZ41gd8qhsLBWI+mPCIY3JnTQXQH7TcftHcH7F/gA/YXVT98Zg7eZ46t7WqILPLGp1knNEKRZQGB5SF936aF+HTP6T9n
# DATA J1bPU9/JHJXXoY1YUCG4YmHEoo7DOaqIdxWgh8UQKFepDaUcmJEW+nABbwzvYPCOFoCCdSNmg4WW6jd0D2iyjnHae4euTiFyr9UP
# DATA RSaKEQ1KXYHq7VQLOMuJcq7qSrwB2c9nynEOvSsVAk+jzkUPZjKtUCrTRdXDrUpKhSYH77UNv2DV7XtTGumG6rS6bH7V4tsfhJBb
# DATA NDL9SXQSJjhQrwRFT8KRHM0PVQX1RkgIcxLYgR6HiQhTSOTz56HnIYuk/nAxR5LMIeiiRvlqHHUuG2rDREqCKTbcQWAThocv/Sg0
# DATA UuphyioNSlgrZDwNn1aP51ui9y6oNxeIHHoREzFLSENXJAhgplT4YaIABtNRqniMhqbDwST3vRP0QhxfnLbfEskP5TVrMvElOrFu
# DATA h+JsZGcjF23kQq1yslROluoy1vFGa/za5Kq+H3MbYCMhVEJPWsGGcuy+pV11w5qINwEHFucOQ3BgPSYRcg4qldvxwPox0zuZCxnh
# DATA tl49DxFcq4ohuwMlWLxOQPYaBxNfYpcQXn5OhPXzJsLmQhbhxvoISxxVlP1ilKub48yuMbvqomrt8YtviWdq/9xszlOY9fcszsHa
# DATA ODcuG2XtMKMb3l/vczsnxlkAJtLWJSuv10bbirWqPjrSjVycNwKR31jEo741oqG3eH65yO/LMCyjezjjoze8gK3nUgaczL0XnxJR
# DATA 6lCS/CE9FIHHddcbRCfs0mbH8dx4VKGDtUZI/ihhoToz/k+iY828MhJgP1L9uu4KAVwLgUXH/lk2yCvefyVLoc/zHuoZrW6WzP4+
# DATA dgaJ6ppmZIorWzpSbiyUInkzmx6Y0tE0Qzhw8XzTlO0FNsLt0dUZ4c4IX3FUr1hbzg53dvg2s/rZkY1Vg51uBuwDQ1uwVeCB26Gx
# DATA yrTC42yoUxKlpUzFlIcaI3AKvU7srcKog8BnItmJ4VU5EdHmBgJESRexYGbkMMgmzdVL05Ozl3LDhgR+F5VCzyJodO47fvIu/OQJ
# DATA +1DxhHhTN98p7mSZQuDTFnKyditazj9QbJ99gnKWGxfESH68GSGp81Ugkndznnu4tKnKAEqbRCimAjA1iY4ox4x/lv2wgsSi/www
# DATA d1bqs1QjU76RbpvMY5owywoEz5Ur3pthkiwhyjqd5N3jScjMRrZa58lSeYlZlBV7IBOJGHzm04n2k6vJg91Is9Uf3USy1SWzB1JG
# DATA +S3JN/mrVRTpAm/25YYZgnFqZiJPxArNqvIFi/ntzcWsG4UqZuP0z5ZkZK8F9xi6oN9DFwsjJxQma0IWu17lSC1kvWgBiFI0L71I
# DATA 4OloejJaiiR0wsrG6FwxFpmlHipz3sCHDnJoesUnKsLtSbuxQsz1Mhcsx4+2wIyz/kq3WEGPKInkJAKLlYacSV+JgXNJahJY1k77
# DATA cUizwDEbqINovqTxdIE8jpXzKtQtWeHGzGSeF11odM34aKlZwqHB9wFmpOxzYw8YFghjAa49cdvcltAbK9dL98H3du6DqcLO6Rah
# DATA 60behNnb6f3lSv+r2TZSrLBqRGiajYxhNI7TGWtfe+9xjxmyl2AUJkeQlYYy4yTVnPqTaSL9q7QV6VwHIRDJcAtcSbtcn6pnv1v9
# DATA wc7dqhq7yL6CvD6SGqqBqh9qgrVpkrLuje5yqo1FsUPhbeHTcRDHQVEqvnV8NIGrRyai2sKEY4WlwWF0JrOE9eqp15Vi5nhcRdvb
# DATA IWHPRdf61oW6Vi3rDsOkn4QnaCC8O2EUD6yFauVc03co6yEKsS2UMgey92Lv2PYMZjRcWNrk6S3mFY9dfmYtW20P6CXhDHnOR0L1
# DATA fgrtIXuyct2awkuV6M0CvJ/IQ/vi+xQzBGYvotE+7qV5BOZXZ1+cfnn6x9PHZ7+izz8HzxLYyj/Sn5+DY3n2hb64Dov57ekf6P9f
# DATA nX599reMuzz7a4Zi/lGQmBz07+jKr5if+TWTM72zX579DQCaZ79kOiaFffqHs7+jIH5Jf39D76QQcNPP6Yff0890zz/TSx6ffnP2
# DATA a4fJfC4cpdiWhu5KdYuq5nHQ6YH4ongI69L0oMTfj7DZHV7UHpB1CtRyHLLnKjRTBONzDT144XrDivf2g9kI5gt1pigsxFoZNJk6
# DATA 8FZ+5psjGr+kJSJ+jqBp+1B1n3HTBM2VQrk+hiZXSnMXthbymrryAK4QN6lqx1Nz+z3+6kG0azGCSNhVAjTjVKIC76HsbIxw5jcE
# DATA P2gZzR09c5eyuwZyJq+S8mp5PMZUF6GZCqC6p3nER9R6qMd8rN97PwrThVq+pRxbAArFdAWUHPWVxvecMmfIm8ejSLmsE/aXk4HU
# DATA X4xWcZq7VcnNlk6xrT0touZu6XBITWcXXIddoFmblzEHXorl1BszBa7eEtjJELiQHXBzZoDUy0Iu2LjNZ61NXQeHs5B8TjTc1Mwu
# DATA NJEpwje1QnGWOcdwYowUj9M+SMO5xUvPRvkvA/DptyEzxJej8ZXp/Wjeg997VxxnNuJbFgNFLs2G/7HYCX3sy4NqFBRqKL6ehMgn
# DATA a3L2AC98U9ym/bLy46OdpynvI/N4D5fYItqpSKMSkiv+KEXr5I0S7LYKzTKaQ2869KZDb14LenOnsWanKdBFjOabnAJcZgZwVRMA
# DATA h9506E2H3nToTYfedOhNh9506E2H3nToTYfedOhNh9506E2H3nToTYfedOhNh9506E2H3nToTYfedOhNh9506E2H3nTozWcGvVlr
# DATA 1PvN4LLozeagNWg/R+jNwuLzTvBNCj2mYdHricxYh/OytxS6YSfL2KAuOlT8S9DM8ws7/UHUXs1lMAGD2tAPGp+X217D9wLf86sd
# DATA /lNrlNt1j+zjcqdWbpRbnbIfNL2gU24Fnt+iL7V8YTTb7UYnknfk4xzUgyzO9L4szs0gi7KQRa2K0ag1o1WUZavj+Y3WsN0elf0q
# DATA Ra/1eYci26yVA/qh2S77frvcKjcaZb/eKdQWP+pFfoF52G2GgzBYxzysr0tKXWLfUzFuWRDGupWUfB3vt3u97hoio9/2akH783az
# DATA XKeU1DpeldLU9vyg+nmZyqJWpxT6XgGtGEatenNt3BrtVhY3CtjK5o5VM6p5WqRf79WblyA1ctPTpEZpxRapkeLS6+xCasxdAakx
# DATA iNpR3yI1hs1+q5+RGlv9oB9apEa/0WvXrp3UiL3t5W0mDQ24lo9LbGPzkLZkbCghUjnwCzPievu7Hv4lU8NjcyMLQo+31hKj/Mrm
# DATA 5I5e/8CK39q5BIcIQWHb51/F3TwH0abpoWWA51yhqtwvBlYU91cGhSzkSYPyhP6tyb+51ap6w2AjW43vriU8irFIaZY5X7Zcai1g
# DATA rUc4bkQ1nlsZtD25vhZIpgR28e0cTqFoeBZbmAw5DqTjQDoOpONAOg6k40A6DqTjQDoOpONAOg6k40A6DuQgROO+7ZeFpyibjgF/
# DATA JGtGIx/v6fPuJ5HyZzLucU/hInEBT0hQqKrvYKPfns9Ixt5Y2I+5QNRc1QpFrpwfjIjIQjxZHaeXo/beLI56kT6NiDNy8B92UR55
# DATA DmR28sadDnenw3c+HV48ouUOiruD4tt1t5+ZA+T34gfShEo0Pk2WWPKP5ZClDb4xRx4t0VQ0mZEc6sSz91dPPeMoKPe86uz0AKHI
# DATA ycw0HEUXlM82qpbieuQmTjdPx3CN2ue8nXL2LsrZvKOEqyI+bL4P/SVu+zH93aKZTYPiXPCHH8rH50Ev2+TBBUUi39gsEqlyUwQi
# DATA 38ApzgGOdWNQyvQgsVnGI8udqgrOg+N0PrisNOVZQsBzFA/kBPN0zhSIlIcmuKAQjDeIqB6NYBDRhGUqB485JZqI8iTamZfNkjd3
# DATA zJK3tSYojck6Q94IR9AVYK1eji41Jr5gzlzLEg7LinoDeJfpaeQUL5DwvA7MORqa8YeaIFl/sZzMR2CTq8gY3Q4umC8/3pwv0qJU
# DATA TVn02TLJ6sgkTGhO6k1oTuuhn2EwKKRbsSABmYEM/gOLhqtUNBFCGQQJUuaI0OcZ+vvjpTZunmId+c871pEPpwvWsPjp4ijLD602
# DATA PdPq09PxAJtGgGmgTmCG6RUaBNOMFMaoT6YGDWY9yrjRcLrAibeK9zEmBKytwEoJYtcdjcKfGaGOJ1SfzbrCC+bPh1u0Z3WnKjlE
# DATA 82tvpi9JDn2YTI9RByjNNLs5igw6ljfJUaUJFz2ocNydeIsJkqt7GAgEMxAVWKYRlPchFc2Ly0+x3Xy0Y7vhSq2UWyxkLSsyjKcL
# DATA qI8voFQxEuMh4TOy8PeDitXv654FSsuxdKVsltlCvKFUF+qvi/lxs1K2L4tCQ2Zmu0m4m4TvPAl3M+4XfMa9cTL9TEu28T4Ws6NF
# DATA qKy8q+XOa9SgiyWs918iuWZbXVu2UlqbQ+VCOOJvRfmzlX2RUmF6U+wckpctJz0dE3XS+M4PV7ZV6kn+qrqc9Rh/4dTkxvdRjuwF
# DATA +ASzXlhxrE/Vkybw2r+QPcRHp3m4eUZ1654nOacdhW09s6VKqm/OcDAbqLYYav/xD3+vzQh+5TAQKTuxIL15NBrx1EWBJkTR6/uw
# DATA P1PvSKyscM60iD5U2GjGMlyMu7q4Qi8ZLufDsbJm2WDlucFRLD+L5cdiZJg2Q9TM0vzyeM8jRLqUNHKJciuJMsE5owaoV6AFM5Sh
# DATA K07CZEVTN1+gDDUyhiMTq15CWS0rGGe1OattZ6ttpb65tRO3dnIJi22jcXid4rsMaBooHX0Wc0de80J8ToP36QvCbzMEcM7Ps9da
# DATA VpZOxFZk27Kfu5Zb05Clfrr8DvW/fPabr3h7vfF5oHv9qOnOzAWzwiAHRIrIeD8PureR8dWKv3n9RW0osCMrl3aJrXnYRDe7YuLb
# DATA ucroqo0X9Pv7Wv93Pp3nqsTed8+LtgnERDu7ck42V61417ZGW5mvZsFMdqXyKpdU+Yi3eJimkFqIKNSwO6/JmWAVZ7U92XaqZZek
# DATA /4kFVTWjsVsZsbckiCeEP4ltxSitrAuwVal/lJr9JWh8xrh9X5ypRqmZkcMnw3gUZf1EDLXaOfbqJCx5a1Y6qDVHmXgzywOrFU6Y
# DATA uLJxRba+kalbqAJ6p5XXV6g+0xto7WB0qVbfQ6lajOl+bA/OwmE96V44gXbwjBIQ45ximMx4oZc9x0CRw115MozEgM86LqQMQtPc
# DATA r/HCFhkdFU/B7JBCIzSdLmbU9Sj94Ly49C3O95fFerYgXDxH5zmEzeH6B2ZwfXX2C+FdgZz17ek/KzQX4FxgcX25SuD6J7rtMQBd
# DATA gtY6/VcrHPrEgK0/0D0asvXN2a9P/81Quk6/pBsf87t+d/bfmdCFkw7e6W9Pvzr9V6o04cgBt54L+5+Ne2vrBlCByRR41zH6Ca5v
# DATA xo5hUmsKeXLqkli9j3rGiah+n7BuuCxdaNntkuKGHqGxD8Mu+imZrYsaNtcZiJ13I8wQtsG2PqG7TIQcaitn+mc9w03Ttgqlcn2s
# DATA LaF9G/4Tb8m23mrd+dOUilvfmK9gV4nYCgVspeEKaoFQEuPwWucU15WjtT4MyejEzxTrRrVUrVZ51KAMoC6q4n1IA4ixephgwZOu
# DATA YTjDWrDe+T8Pu4eIpOCoUwOhQHFFD2ggwNmCIkPr3Oq22UzJN56nBc86NwGOm+WG96se3jUz6+Kj+svhzLvBEf2qB/SdxvOdh/Mb
# DATA Gc2lNuaSbvvonqU2dB2MrFzCGfGTKma7nUyadIepWjTrY9GsC8s8xE7iEiU0BtKHGk1MSRjFYElN+vq1gzAewV/ZC8EqYrZQPlkY
# DATA bUOT0WMa4PQCczxJZ0gSXKTUQnalZWUhs2ZAKu+j+DOlibeiD6nOwb1CF/lMOZ82Z//GBCt8PIddMCFqFooDdtpnZJaYBak5K04p
# DATA urck4+0BPGVxP1Qn2SMxDKMU+xDjdIh1zBBejZ5wV5CueIANiL1hNA493vnOFK4Zj0UOpeVQWg6ldY0orXPHoJ2mOjuazzc3C7jM
# DATA JOAK5gAOneXQWQ6d5dBZDp3l0FkOneXQWQ6d5dBZDp3l0FkOneXQWQ6d5dBZDp3l0FkOneXQWQ6d5dBZDp3l0FkOneXQWQ6d5dBZ
# DATA zww6K6jXq41Lo7Pqg9ag9Ryhs3KrzjuBszhjOS4dzjhBM1X9nBxF02/nM7zW6WzO8WqtU18FOXUCRlKpoCy4VKva7nS66+BSNQmk
# DATA FycsQaVe1rTYUjWOJx+Ya+dpUv1OrdVc93yjsdPznW6n2V33fLu+y/PtqNsK/WImjIN6zQuCZpkqdqPD1TsY1/xG2Q98j6+V5VrZ
# DATA 92tlv94qt1qe3/btoHnDaAHP1e63+511Oci4sELNb3W8es2nCo9Xe9Vhp1oIzuTdSnCdSyCwuAlpBJa0RguBVWs2u63gMgisatSJ
# DATA QguBFVBArQyBFfSr/XqGwAraTb/ZuX4EFs2EyvT7TpP2IKCxMu+3yo00MuLpED0+IGe4T9qGU8anTrAOINGulXWBeIvRw4LLxBoD
# DATA Vu4OC2a/McXbyhTPHtCjdnEeuG7Op72EbfYSyuog/IRrFtua+UTkFwJkjujZEx9lyGVPmGFwzYpdEcO11uOjK2rew7AJ2mWcxyo6
# DATA 8Btb0y/+fk4+5V/URHLYr5jberL5eTNOn/OaDVO4zVgvU8F3wnFtq7ybp/WFyryuTi5G504uOQqO8+U4X47z5ThfjvPlOF+O8+U4
# DATA X47z5ThfjvPlOF8vGecLdUGdkI/6hzb1a44lU84IpO621PXpIulFqCBcqw7jARuZqmHeaVRh8MyHgBW8nSRTxPEtZXmheZHJQ310
# DATA ciR9snnt7YIxbc0J2IQtYXJREvoXtjVyOewLc8wEQt+pq/j0FbZrxDz33smO/pMdvUzX9AX7h4/YRn+YxQZbLQfxhLJDUc1YRlTp
# DATA Phxbwb+JzoeaK1yqJZxjHIdyhopLHW/tYo8yzS/5RVb8lKAudTU4CfXB1Nin3gnOLCrrk37jCFK15tzHqZ2y/pF+eX2b3cFlSOWT
# DATA pet2lrL9h7nIiBiViYMWaVRvwmlAxEOs/sNHxpj/9BUTeAVxo7eaC69SXwUKG12j1p4dg7wlN+rc4LNHxfSq5JrKtrW9cDrXFd5u
# DATA wdBkDq+ngNheljzbExu6N09GNOX7q7+Sr9gMSF/3/+Iv5Ds9Snn66StvM+Lhlf2HGyxvZXRTV5jO77HFvieF6iTunZrCpdQUnIrC
# DATA i62icFF1+6eqrmAcsJIiEeuzlNznIarbnQ+0DDenlA+yLiBtGW9OyFv67H6mPCCxxEPbHrzH7Za3eWFRaONTuewQY8Fqe9lTtxBT
# DATA rUPIR2M3CtwbEpOSQqBWvV3c/pkTm3gODlfzf6+YnJAXxbhqbkJRa2QtNeGiKlmfJLEy3eIJsxrJdoMxY1SyjA4IK5elsIBPIGQ2
# DATA XoiGw5L91CUjoC+VUVUerigYJVNRtLc0PaBxELJFPx3MGa6UROxGZwKXAm6xoe/xwiDrjU+iB+zjVcoa53KMXoxz8iYEZ9w5424n
# DATA 466glOM0s5xm1gWsuo2m43Vpab0rgk1UsdVcXjkRuJpnZJ+bVmy8CZF75VnQmauT/preiaEVx/VtUE0XTxkus7MsJ7BOGTkasUeb
# DATA AQhYK+bR7S/gYjpEnyafDtQFZVHLt5L8Ybe4uu0nfiko1T6jQVHHaIOkvHKq0bve5U9cZfMIYnOL6Vuzh1YIwAEjG06mHm8l2QIe
# DATA rovhDe5h4c4VUPBGMXnjw8qqzvOrI48pj8hLKRtpncTZwgiczaTVlJSE2X8Oj8N70sUqNTMQVrQbFM1E5QPrvZ1M8lpoopoVAtJi
# DATA u+SUPhYNmBA9E0TSaKkcoaa5Q+FKBLjo6ROc7uKhkzWnLPdfxTPFhRGRbORFb75QFKZRPMZF3mgEwSqIxDHtAtpdqY5KoSJkUxHb
# DATA TM6mFlJaedcp5pZ6hd+4DtWcz9Sc82XnXwwLNRtmnInqTNSdTFTbFnEGqjNQtxqeT1vs9YNcI5lgoJvH4wzKdE+WSVkAtWRRACV1
# DATA 3ttaBhECizi+w9lFv6Op9Kc8VkOXk9VCwyOKF7acTZZGD3JHBVeOromNkKCoFkDQUQwCaqzU7iPWt0TnscZbp04cr7FUZY8CKhh/
# DATA UnQgZcnoHzPjylxh6Qkg5yMOR8VO9tyYbmkzq8hsfGDoj3zO25XWHaZLtJ9aMRmxcwCjIzpGuS/eZmGiRWpf8ua7LB1bwTiar1tC
# DATA jtL4iNP+Fn/aYrvm2eCyk8A2WBTNfJPZmCtj7K6WxnoJALvOjQsC2B8+2kxgl4wVAjsmcZFmpCun/VKT2D/GllFKebJIZbsX18AJ
# DATA a6cqIV3MgUDm1CvQMTZhhNhA4XUXZOgqxdS4V/HeillgdcFCu944Tnn2KHtdsF2JKaK8CUSucWvllWEhMQBBRK9LFJ/tidH2hRp0
# DATA wQz+j7/9w+YcztVGyWiWdE0iEf6FXzXuxXODvOdfMvoSa9+SUS1aqtOZPnU/p9qWsI4vDq/OY7HP7w74UDjNDcbd+GgB7qNy/ZZ0
# DATA dyeoKKE/hmTss4Rv3OffZMJ+FTl6ybo6Tnerqx+EY6kKkLLOsk5qC6Y4ULCVfb6iagud6lE0BxJLdjeZpz3GeKD3YtDHEmhZoXVN
# DATA oAyIBkHWH0WHek8qCrVBwTSQp1/9/suFKp+wzjj2lIrPF9Ei0vn3HmZwmLTRBDpTYj4JY3bm8AV13DwCAPotaZC8JiEVJ80qKgeM
# DATA rB/gaAHnJ2XgBC4kDmguTwHTG4GiSEMlCu1Kqp7p2i+Yke9uqXtqkJA8LK5QevMkPKZx84TSoDPzI3WUYKgEskOplgnZMFE/VUYB
# DATA 9XKTOYPjEBbsEpmfUEOemJ5B9apj6jVSnkvGkHi0llUzuNw8VnLuEc1/tQo3bL+nmq8f75qvHzOBz1quwvnGrHWr5bAkOsJ+cDkg
# DATA QglJ1ZCB0SZTrzeS5yn7KjLLMBoMOIftfiDspixeTTM0du/IPao6ozcVqy9GZ/tT2c1ayNC8kSB7Fm0jwVyR7CG7Vu8u1BM7drao
# DATA XX/UEfWGU+hnhfCXUknqgngpFt5sjB6VRGQT9P7x9Nuzvz796vTfTr85+w24d2c/BxKP/vvt6W/Pfi1ovN+dfnn2xelj/D395vTx
# DATA 2W9WiXp2OMzK+znT+PDst2e/wlOnX9NF5u0Jeo/+/tGjW746+1t67k9nvwBODzHoJtFJ2aD3vj77Jf39DX5m4t4fHVrvefDWSE2z
# DATA efMy5bwfo5VOZFswiA0/Mr4ZUb6HOUYWQx9KP2wpyPoGfr+vt5MkUS+eKZsrXaA/4tY+nrJY/1aS3psSL6sBOZie7aVB7tw0R2+1
# DATA TK4PpSdVJ1tJ/EiqkkieFG9GT2StOUYn10LL5h3VM3XogrJCJox42ziaLBxPb4cyu3Kknpj13Jdz1wMvs/jNumRA6N5N7Hnuxj7O
# DATA uiWqrtMTBfXRhHPWWRP0Lx86QKHF4zHO6AAmRIVtYMQXqn9bMMDFRvW0EHvnJ8Ix9tw4/4TjvEbqXWp4f0kWYG5kaL+GkX2ngf0i
# DATA 4/rNDOtSJYs5YKH1nmbTuQ6SXjGpelFEXKohy00WRsTUHhIR/5UxsSRQLFmclTVWUbI4jubTGT8TpXygfUrm0nw47ae7YPI+Qh7K
# DATA MlYxRpS98BDwxl1K/jjGBpMpWWXYsyUDfVZd6J1hukgABgtZYJQymf35Je22TyK0H07RkktGdHCEBAjHCpPqdGVIw5HgvnpwVmue
# DATA maPhORqeo+FdIw1vl9Fjp7nKrsbujdrtlzHbr8Jqd1Q8R8VzVDxHxXNUPEfFc1Q8R8VzVDxHxXNUPEfFc1Q8R8VzVDxHxXNUPEfF
# DATA c1Q8R8VzVDxHxXNUPEfFc1Q8R8VzVDxHxXtmqHiNZtCttS5LxRsMOlH/OaLiFVeedwLj5ahvtY5FjatVa4b65rdaeW7coNfuqLyh
# DATA CMY0spogalkQ9Xo1K5tAaHtyeCro5MJr1YNerbdSUEHD94IgGAat6rFfr39ebnodv+zXGl4noD/Vchtfyp1gTcmtovkaAYXWqA7r
# DATA zc9bLa/ll+tUD/z6OdQ5E9gKJi5orc2AtkXuo8hblbPWyDKglnvvd+q9oFmrrkS51qx6fsP/vExprVNtKbf8caNOcf+8HHT0lUsn
# DATA wA8uAbrjVqFBd9LALNBdq16r1es7gO76g2YedBf2O716BrprNRudZsOA7vqtXrVrge5afs2vt24AdIcmVd5ub3g8vFi3Fvlw34+o
# DATA F4jDkgRcWMxbQcXVeMEsWy7LB63slhUnlc6hFUdkwd9vh7XOA3+hQdVj31uVDSf1jFoCW5t041ZdjaQxy/MIORW2oOvWbxUoEu1W
# DATA MWtrc8YMfHr1q7qNBrdDLbguU8Sh3RzazaHdHNrNod0c2s2h3RzazaHdHNrNod0c2u0lQ7vZMDdJNh/Yui0gtT5Oub2y/z35xkuO
# DATA jOVSyLPpPBzJ/WhRr74fzocVnknu8cX9VykHcByV3qOcaDNozCxmfPte7h235Bv9mHIvMp++g+14e74dyidymMwKpPjOQjD87MqR
# DATA M00QkymgOdLhDlG7Q9TrDlEXjvm449TuOPVFj1NvEb69rmPW0grYDoZeu6yymmPWT1HI4yaoC311PFvVDHz19o72laStbnYTdmBk
# DATA AvDqqaxvUt8zZkGexTCOWYCuobAN7PuXRSdsseC1qIq/WfhWxlNIMZthDcWAQ9WS/+dEVz9v4msumAj7zXURblsRDnaPLw+qoLRx
# DATA PDiadOWcSKqHMt1e9T3HgViJoW/FsG1HMB+9jbyHN1WLioxo0POLe3iTrTwexhjghcmJPpD87gAqm+hD+Bh+ygMd2l5KZsmsxD5N
# DATA aqUjeP1HSw9KmqhkMXh5YhSJt17oXFLr+Nw4NUMVYp+CoABh5gx1gL0pjB4Vkj4OzvwJrslROse6O0+pWIJpzBaxJQKA0+CswMjL
# DATA qH2cJPNk7ebQFgOAyYbeL52OI90RvUezl2PMkIYMwOD23cPuYJUgRDvra84HNLw4B4sdJNZZststWWe3vuB260WhsE9dHogXzK2F
# DATA 4FWjb5STBGTqT8qi24p/0OVjpDBFtjJUn7qq0HOiwHEd2NQVBaSrJqeuUZNaD0/dTQmxUP+Q1TZNgUWk30iQVjWss2p7piDNe3r0
# DATA RGiRCpxK81PZFoswz+ovc5IuoYeNEouxss9QwehDGilDCYFJTcobKAqd/A7fYIySogQ3x/kjFnuVKEeUxTrG75qJWsxzQIqq6BnN
# DATA 46TEyuwcG63KnrPQtOK9jQ9ggxRBkRWAIxhbov0hFua2x/oeoCsq1rxNKerriL+tJa76NLtFbCgJnHslnvKVvCU2y4qqE3qM+fQo
# DATA gopVxbOM6ikri449BhUo6sum6OoXrsb4JRKwsfskZ2k6S3OdpZkbp5zH1HlMzzNQn74wpcQgVcqKyXQ6ZpU6bhCZPOVoJE1lrUhi
# DATA RdXzkjgrSjIYQXcOzQjr00wFY8+KJ6t3ql3xMuLFKGDvsJWg1B2lTarlRg4TPd+MsZtwAYcjbGAQgWwHBdsFCiYWl21abbrT+LmZ
# DATA 7qK/bL5fq3RyrqrPm+/WMp558+PZx4hl+XdBjot/4Dc3o1x0YQjK5YeTiDqTGbsWyziyqC1DrG/4De/IXskI6lW6oNyIn0SKQEZT
# DATA EGyVGy1LZLdj72+X6sUAX+cYLxEy9pCkWPOQUx0p9xAwtk7CdChaqtpCp0ujUXoVHJwbyb+PT6acf30ap2b53KtV87lXb1u5d48X
# DATA apBs7mtVJkGxFEDnOctRijSm3CV+4VEEfBE263rqEK4IlV5BbuXa4MUzrLE5w6wGLXn2fepTKXbvJDyVnckEJsu3oFDraq2GlW9z
# DATA mFK8TMaGUzxZzDHkQLR0lJ9Y8YjBsB6qeTS7UhQ8Mwk7xo7G0TOQd80L5N2bqAKJyEpk64O57CtUu1pQLWRfiafSbKIeSVGkNE8V
# DATA pVQQ+6Q1Yj96PwlPsJVXLw2w3my2NPAkeWb34RfMsvc351c2GiiE3/R+qK1rnUnvMKdCuBFA9wm98JhsDmOmk4V7nxreSKGd+qw6
# DATA PJ72meTnDbEO7H0kQsHMtMIVs3xiVmVSGugp11mTFy36KrLNHswuXNOCzRmXDYySccYxkDfQdB7ew1XldZl4fptqWF/nVejVmrxn
# DATA iCoqtgWyC4GmS8oRI7YbY+S5rk29o0Ws+F7MjVXeGzYbecv5s4rwelEcEhnGaxDPITFrc7z+39PHZ784/eb0KzC2Hnunvz/93enj
# DATA 0385/YrRW1+tArv+J/3029Nvwdg6+2+4xRMk1+mfTv9AP3199vOzX5cQDoVJYX1Dv/2bd/Yr/FSmOx7T77/gNz0+/Ybe/NXZF4wH
# DATA A7JLEcB+QV//jQKknxyz63lwqWRQP3SZY5sHJH1IGsMHSk1S4wKTRW/O6vfSoVCGRXOBLx5j+hePxQUp7RYu1AFOn4MDAIUSfgoc
# DATA Rt6Iyts9e0ojfxqOtmK83sbKeD9cmpg6jpfta1EdxE2DvNaUyvWRvFQtzJaM7qlqOYopnsmyeL/URn3zu7lKepUwL7gMVUxEC192
# DATA 5kc6Xg7otVvRXTnT616UgQ4yFkTy/7P3rk1uHGe+57zWpyjb4ehuEwBRuINUU4eirjO68JCUtbOSllEACo0SARSEArrZlhUhWTNn
# DATA ZmIcxxu7E7ERE2d3YuO82Df7gmNbx7JsyS/2C6C/wnySff7Pk5mVhVujr2ySKZskUKjKyns++WTm/wdIqu6yDJWDS85L0NtgL5DI
# DATA CDNUwZwihufnEF8L3ltRR8+OqXeT6bU4p1RKF8hex1fG1fbMYit7Wmiv41Ph0F7OHDh/c0DTvk5nBbwQqy2XZQFchAGw0fh/wuH/
# DATA ckZ/qZgLuWBBv65Yo7oIDthC8gE1xdpQwpz39SnLcQ2E6hUnYT6db0/U1gjeAsEiIVEwNm/SQXHKZcEJxalcBxuRwR6wrxf+IGzA
# DATA SeB6C8dBP6csORrQos4UxRd2uBhhrI2phvAacifFPHGEtSlgdozAPKBAxeUB5xS1cbhmomGesphB7B5ZF5NoGGpHFS+fIXQsQ8Ns
# DATA yYnNQi8WO8SAoBwlzFHCHCXs4ihhGw45G82BNjWdL3cacJpZwHlMAhwpzJHCHCnMkcIcKcyRwhwpzJHCHCnMkcIcKcyRwhwpzJHC
# DATA HCnMkcIcKcyRwhwpzJHCHCnMkcIcKcyRwhwpzJHCHCnMkcKuDCms0ip3+OdTkcLq3Wq39QyRwhaWnjdChdn54le9st/oVWvNOdpU
# DATA jXrHRriMNlVuSA5xGUkZVFiRUkhZvp9R6pkvu5JvF14tk//mnZnQq03/AkNv1tLAK81M4JKqNHC/XLMhYJnAm91Gq9WdD7xWbZ57
# DATA 6BnQW0VYbAIp82sp6K3ayAQQVoOgUV5oFvS45/uN/Uq1X2p4fv0YAtnqOlE/BYCMG5sGkEm7zQDIqkGztgGALHMFALJqp90tpgCy
# DATA WrsaNooGQNbutkud0AKQVSvtZvPCAWS6ga6FTxX8qqaQZe43o6NeIKhuQhvLBqF5Y2k/rnNqwZFpPdrCosySZzZdFijUlAVSsh0P
# DATA pcKSNWGfDaLMmzMeBbEM8BzPX4w3ya+SnQCTaolHsmQ8kpIp88ssSxb6qgsvKN3Ucy3qvf3ULpmLfoPtuWVctGazmaWhYZV5NaUs
# DATA U265ubJYY+1kb5zzPRj3ocOQOQyZw5A5DJnDkDkMmcOQOQyZw5A5DJnDkDkM2QuGIUNdoFA6/TAX8jJRZ7eYY6c7fxqR2R0mux99
# DATA koNDdT/cZQs2h472Ln7aRZW8aSo0ny6DdTTe3vk86m7LQzuf66CphcIECYbtsDAkC3Unr1510w7+Jqs664Mb2xK9nZvoCj7eepAe
# DATA Y+sITuwLa46DfYT6/VKKOPax5r1IPz1FSWUlD5oYj7dVbwV9Ykk/JWDYubY7Urv3k5/BsLtJ6UPgL9NvO5/z07ujm3wmg+JEP/6I
# DATA r1E8lqYmk2CT9TdNht+UWocJPTf6tIZRnr+h9J0p7xUSTp/8McrP3gMcksqevxxT9JngQfkRxZJ9Ysvf/GL165j01g6j/vY2JTWP
# DATA NO9cZ9MWkDeVJRQTSrKpF9SQOPUFduPufJ5WGOuyxN2+jzLO5uKlNUjFErkqOaTGgp3P0wxD0aE4I8rG6GVFzmNJN6QzunZN31wY
# DATA Tck0+VzF/IbciVN2dF+OI0IT6w9x6u4/vvwXdaYR2Lzomr9DXQxFYiH4vL+zJmwcj7TDvofjkrz8sRj6F2ld+ELVEZ5M6ja5WJXV
# DATA Azcztf+m1LNdzGB11bNuyJWqxWyLGk+HIiUshD6uDtzK6MIr6wzctM2rp8Y4Q3rcU1y+dndh1fw0B+b6mXVN4h5UVtP2oBKFqOgk
# DATA mTngkmjxGZSoT/Mh06fqGmgek7FiJxNpCvYgGtJ0cVmgWEmjh8K5THLMGKczcUqdCacv8fzrS5yUJHMVdCd4ZSXjr1+Pk3kXh+BB
# DATA 5ID4qj44HezhVZN4EI9pZraWKXMVRSuenSPcF0GaWdTYOG/UzDIRk1OyZrzMEpFUaV5hu+UXtTSwYDaNnBi9TN0CAU+pJ6nIhy30
# DATA /oisspy4nkTLHpE3lres5sUjzCIB1xPWQ286nrDUV6TeO6KRfyj6CbGS+jAi9muEPo5THn2OjuhnGo4zoZwJtaEJNde/OtEuJ9pl
# DATA Db8rja+rIOb16jQCUysrW2WkvN4UXSi7KWHkGYUxGtpBL86MUIIQ0ANYwbsNERsUHWvqBDIXVvCx8BE1x6AfdaF4A9FtOB9EQmoY
# DATA hh2NGTspP8VEVAEflJw2pNVzS5S0HDxlE3jKIJaiY7179XkdEGXMbjSRwJfPq+/Gbh/hZt/hT6vv1OaO4gvx52cBnWLn3glV8hsw
# DATA HFfr5KdlkWFZsFdPi+PzrCgd2TB+jePpXi9tDJ8y7J0lPDQuaTok45G1qNIN02jP+3HE2lZtNg89fYIeVuOUxeZGLN8LY5PisBdO
# DATA zoMycIb8q54s/14Lk0ceO9sttAC0cRXcyaSXJePEFZ4wz9A2HQ6C/iPKKy0fyOHhtmkfmG5GNXrhkMuAxdtwCsLrTMdaXJcGqfNh
# DATA WqTN8KRwhtL6fEtbteTbqzTGy74/ZupMI1P7lG1FdS4MVwoZYvVoCJaF5CVL08liQqLoXWEyKXh/w0CMsN0bRp9NQ6OgSJWUJnRg
# DATA JUx6mHb0Aq6JyNeJqrjnkJtpN3XSvDymDupeT3LyQ6o7rIKopZoNhtRkEqWRqxBbqAo1apDwZOG2H0EKcs6UVbkXsOyiQv71QzXJ
# DATA 5GxXGnJG1LubHYafVguunawFvxr02Y5QU4XQZtHAOOAMSaYjTMAogcG4dajmBm3RWZSdzgWPV2qQuyxHPlZsN8q1bhhCRBFTLbIo
# DATA wmQUtiMmwor65fiQ9QzNJHwYHpxHDtpj30krYHF9FqZDqYKtoHKNzUVNwaVp14C7NnT2itRjpmHtAFQeyqgDMrBhqmMHhdcjixD1
# DATA C1nGKqAsfEiVGjqQ+9gqpvbYXFmoynPk2kiDcH4N59fY0K+RrWnOreHcGqdcE1rpArkwjXJVZTP0V5jiVM2Nd+OpszLWeTeYybiS
# DATA Y88bvXmZA7u/1clFfc1MenlXgz1ymit61su5lJ6PxM4Q+hZ3u2IaBB2xCzIOCd7VQj+zjWR6nW21PWVH+UV0Cx/yhn68QiKlnjY9
# DATA o/5u5vllOb6JYWBMxj0ZL3zmDhcHwWO5oyjn5MIRH81b7TvhTTKcEqtMN46qetpEVX83US0dG1W/sXFUZdsPIsufjoubvj2Nnbli
# DATA 4ldZFj3fil5pTezUqqDxZ8m5AJ7+gbd3nfcpDsjElhvZ/BgPbr0s0gppFuJYiF0H00uZOjeiwX0ix3GvSxBpRTa+Gat9mEsrHDhi
# DATA EtFksGOZ2hmF/78l27StJ6g0Me9ilDQgHZkyHAQ0vAO2M6JHyUDDDExRgdJZrAZSKjqhmmwJJdXs/bWQlhiS436eYZa8Y4ve0gEP
# DATA MxaaKLwoOa8T/eIXEYYUdq8MpwkE+ZNDsn3jQZJ6Ue2Y9cL+6JiF47lSTRePbb9qugws+S97tujxu/iQlvipApOtXNIow4lVfcSG
# DATA 5RJ7Maxyi3U4HZNNTCadTTv8bwwv/Aa0wSyD8OjX+HuRdvivsyfMI/zT7IfZ77yjvzv6evb97Luj/0JP/kCfFLeQGYcgFkrgHLLH
# DATA QMQnwCgefUk3/Pbon+ih73DbD7PfUzj6yd/NfgAu8VvGIFKQjnn4LMwwTPVKJxZc4UE8QY7SMznlr+QORyMxWDjJ0J0lwmQR3aVS
# DATA FBoBDCtD8KCeVBs9oyhs02x8Hdzwnt7GQAMAo9Uc2tCaTOgCu2y44UKpXBzaUNURfRs4G5q4w78s3I/tK1aHez/uqj0t54425Ahk
# DATA wIZRwpXdYQ03K7Zzxxq+/njURy8TaGfIIO5M+wHI6/GENXsK3ofo+7nvSvd58eIXNsbTs2b/E8VhOuCeMpFtUHChxJNAr2UFQ0HH
# DATA LAANj6+Cq62W+Zb1tHCGx6fB4QzdSH+GkV5zC08zwL8YnsJLG9zPf2zfaGg/4ch+OQO7VMu5PLCYhU+r5VwEnHAulVgBAAlIcf6i
# DATA tpVYfc5xPkGBuDQVVA60Nb2JOkHx8OZr2VasJbphJQ3ZKzqfbxsSCY2XNY1dMonbvOLI47FGxTE/jmtJh+baw8REP5yOYy8YMP6N
# DATA h/yQzIaoHWFpPGMTZCyA8DEOFiPwTghvlNpRrdYKyXqg4nw3DBJEiG279gSuGDES2asjlDpZW1dF3ZoeSv1ytEJHK3S0wouiFW44
# DATA 1Gw0tdnUMr5MG/80Jv55WPiOVehYhY5V6FiFjlXoWIWOVehYhY5V6FiFjlXoWIWOVehYhY5V6FiFjlXoWIWOVehYhY5V6FiFjlXo
# DATA WIWOVehYhY5V6FiFV4ZVWPUrlWr7lKzCsNP1w/ozxCqcW3g+Mamw6ntlv7ifbzY/8+v5ct2rV+nvXrla+qzS9EpereSV6/vNZiaX
# DATA 2n6r3O7OY+worNpSjF1lgWwoJ/0E4NfMAvyqZX+O4FdppGUtx9ZSgl/YCIP2IjjR4gM2qpngS+VmNvhmeWXoJpmZ0CvF6prQq6cK
# DATA 3S6Rhu9VKvX9SnNAXWu+0tyvNDfOaX8RRlj3vapf79Wq1blQ2tV2q9VeiqI8OXZQ2o3GDkoTtLCDtU61Ue8cix0Muq1uLYMd7NDf
# DATA nZKFHezUqvWqwQ622u1Kq2JhB0vVSqN84dhBs00Nwv97G83X13D7xL71FuwibY7Pvc0MlGrq9WZI3U0U5CR+SwGGVbUSV1qg9WFh
# DATA ceEFc25322jUBZKdd5O55/mwA7ya/LHDZOt04xyqatMJmSJGbjaoW8G8oWJhA7ORtTcX6BFdLXsVl3l7ZTElm7QSfJ/8l/pjz7jX
# DATA EwfnsjU3nydrzJa1SWZ7wgEHHXDQAQcdcNABBx1w0AEHHXDQAQcdcNABBx1w8AUDDtp8N0m2eDGElMZHxRH9nZ81itdKxRzNLNVP
# DATA B1yEOzJl05iv1+WQDB90QyO7xr+CS9ceIODQ+//+D69ZxLdOGI4KH9N/Q9DWKNxbu8VXPt76kLXU+RwdL9QgEPpRgijwlIciLGGZ
# DATA wzeIi9c6xL1MxwtaCULcMU/hE7/rbfsom6TOC5MJ/MjhDe8/fvX/IjILad8ul4rX5CqLe6JrQJAaZeYQYu5s93Fnu92Z7uf9TPdJ
# DATA SWFX4az3nIttPSbsHTQN80TBexfV3tZ2WQoHe6qnw5+do5EXQQGbP8x+3gywRUmA0xLAsv5afVb/HaZ2SUWQ13RDo2vzGlyPgdeJ
# DATA 6YfkgM9o34UTElWLpYB6QTQuePejCbuftOC7VEARLp+O5HiyKtzM8f0glTIaQbQx7vJZ5FQ0Z07hZqGcH4UwlQMjtwOb6PKVbp7S
# DATA KVirBTljyBlD88bQQo/qRG+c6M1xZtTVEMO5K/WViRad2OAvPo1bRhHnntFuoGYY7Q0V+UtpqCl85JiGhTbELbq4WZQkkgD4VbhH
# DATA NR6HN+SzfIfo0MAN2be1W5ZopmwM/noA1Rn4x1IlG5sHw74LUe1wuK/NcF+UFOiTqKRPuNWshn2x21Fkofnj6nt5ey73LA/407MA
# DATA 77Ly4oTclftr+Ek6V4W4cgetgkpXbCsBrjw4iEWsKZ5CMCaAHItAVgZoKVoiETU8YC+UyDKJeUjj2j68yL+APMt4kFUvEpUisv3i
# DATA dLwLIAhDtSMQjfouG8r6zKk0GjU7WC7svCgAbRbexCZJE2hyTEs5YGzAgjJnDD1gCUKfjX916pK7t3HJ3ZMD5mKl66J7B7YIOsKA
# DATA 2QBUHHtK/Tth0lc4YnUcxRLKosNQfCzpI2rfVAQySb2t+YzwGKp9Udyb9sOJAguMVVySUTw5e5FlUnZ5ZZb2Jicss/fX0cpUvyRl
# DATA 9j4EiJCPrZgiZAOiWJpIr6NoQbM9YWRR7lInjotxl6wRw9PqhgeiOaUHt4lIwuNOWdzhkj5g+hszV0yj49JvTZPDs5dWNk3PQHG9
# DATA t3FxvRcA3M6LGdTXpzyqpCda+qYxUK+3B3/4o/BQrP1WAAUtrxcPpGFhcjDk0FijbuhRQY1BCwMqB7wqdsB3o8eCj2NoQlqY88Jv
# DATA Zy+0bMourdDSUfiEZfZgdZnp8Vz1iqIciGtpeYk/AvvwMQxQE0qEFdgXRwzLI7fVOMHeOO82l2+X8V3UCUGEDOOeWJ44NuWNpnx4
# DATA jsUThkC7nEO/l8b96pdIadMSeS9UynUYPibqJ0W4lPNBoR5gpDmJtSFCfbHHx7vQAg5FkFDAgKrVcP/GM2sEALObh7Io0UYKSlf0
# DATA 786hzSwm5FTFdLmEuTNhTF4EP5sVhHO0OUfbvKPNrlLOx+Z8bKdcbFzpk7sgwWmZkstMDyMgKjdsTONie4pQgwsiz2U8WXrvCex9
# DATA 3mSN5acG75vhmbD6/RjQWRqK6a6sSyk17jjUWW1DDtuB9pYZcBfPC9Suve324FjAnQSQAu7UdwtwtxQb58tlDY4rbgy5k908cBfi
# DATA gzDGhIIMlWLOqzkHonog9R7qEBZ8dvUiY7+wrd07wEIm7y+qF1d7+XyfH3kQPkZP1LGeol/WPFbhx96iuw/tZyrFNW7ClYg6bZpi
# DATA Ny1ZapNnF1Jnu+4OehSK9ylZnsPwsGBLPitdZ+kE4BA6iD2fW1owVrA4vWFtRNMkZbpj1Zk6C4oTplc8cFPQxh0vDg3uW8Rjr9z9
# DATA Wl2bX6y2nXkMuKQCK5eKXO+sFk591FTDL9We3Ha2pkJvWsmwUyhahT1HFv5j6fqGFMe+TBVZNXs0HQP0LgvbccL6qZZA9gYQuefE
# DATA eE4RctSLhO1x0J1YCLl39bX80d/Pfjj66uhXgMjNfreIjvu3pfg3+vINPfX10ZdHX+GyR/98Qxd/y38/ATiOrnw3e3L0DwYJ9+3s
# DATA G6WQDoWvEbRTach2mLgrb+qzZR54ps54fx3sB97rnUjOYonovdpXwrPf7jgKhx3qQPjbQTzud4z1D8/3dCS+U7gSxHXWP2S6bgyX
# DATA tlBE2WmQLlCongdPhY+poXXWIuRehYAGa014/LfwJBxHLp0RmE7hsjlyy4vm4mByPYoOkwtSODXXV339OJjcnUAkwS8CKMebr8h2
# DATA pH9pTBDXFUZzNBgHlNus6M4dKCd5FrCZM0TnJvMqM53Sho2aTA2kgyLLRVcUXuCj4Q39Llvbe9OAGsUkpL7ttSh5lIP1Q0/fufuB
# DATA l4xCRcrA8XdKm1KFmbINBNfiZAPa3PI6utrEWdoGrwp2bnliHHrOWQ8XZD1oLN2pjYYXwoV4eQbDBdkLG5kLJ7QWLs9YkEq6LDOM
# DATA oXA1G9pFUOysbABoDovEnXAEDhWZMmagNjnEs/kV2dKOB4Mpumss4L2NGUSbHRYsKZJQvrRDe8Qfh+ygEO8fMixRm+1ppKci4+vd
# DATA aMynaJNkY8IdQFqJ8s1qmBhlyD5ZhGPxc6hfuzRXjviAA+8Iejf+lEY0j5PXpgyMu5OCd0/HWw4oKFjYvBN4wW6RswIaQWY0LZhk
# DATA hvyALg6kg3uUyVFbvMec9qG4a3gvZzhkjg5OyKN1AUSmqgTlqmPeOeadY95dIPNuw9HrVAe71pnllz7TOA+P6mnnGQ6A5wB4DoDn
# DATA AHgOgOcAeA6A5wB4DoDnAHgOgOcAeA6A5wB4DoDnAHgOgOcAeA6A5wB4DoDnAHgOgOcAeA6A5wB4DoDnAHhXBoBX8sudcun0ALzy
# DATA MwXAW7YCvREFz+LFlVIcnZxGS/O9PqdQWm1ksqtSbdar4RxZrVSiAqisIatZr26e+tWNUqtUK5/+1aXaqV9dbtRblc7pX10un/rV
# DATA tVKzXKmf/tWV4lMr60r9qZV1tfLUyrrmP7WyzrTrZuMyMzzTrk/26rNmeKZdn+zVZ83wTLs+2avP3LiKT62sM+36css6064vt6wz
# DATA 7fpyy9pu16Vq7TIz3G7XJ3z1WTPcbtcnfPVZM9xu1yd89ZkbV/GplbXdri+5rO12fcllbbfrSy5ru12X/cqlmgrNU7/6rBlut+sT
# DATA vvqsGW636xO++syNq/jUytpu15dc1na7vuSyttv1pZS17XooFb1yvdSr1or79epb9DXrdKi3atVKe+ljlUqdHyvXFh+rwNFRP4k5
# DATA piYgFlzer2WC9BvlcmkxJtVi1StVq71ScVCuesVeqTiXG61qWG3VlyLZG6eiqZdTmrr4cyyaeqMYhNValqbuN8t+qZqhqc/x1UFT
# DATA b4XNdjelqVdLtVqlZWjqQbPVDYopTb3iV9ul4oXT1NkZnG/xJn3j6ZTFdo1FT72tDXFY28/MA9HNUtyyZTe9UaPOGzSxPZOZ6Iu7
# DATA HWvws8pr+CDYZtsyata2jJVAdyvU9ax1KS7ltKyaZRddI/hYQi/oxAc3mvQj/hQ9VYpfFOhVA7jAVizBlhaCW5+HaYCe2mqq96/J
# DATA spX5dbRk94Fa69U1zCwDqL2gqac7N3eiILu8XVwNW7dLao07fFldYyc3+9UdVN1B1R1U3UHVHVTdQdUdVN1B1R1U3UHVHVTdQdVf
# DATA MKh6ajEq7YbtHWPfUaq9e6L9kQp/3BRiFXfZbCv3DxlXLqIi+UHcCXcFXUEXZZstGnV6TUQm8rBBdkvVaq3KVzHLE9m0ZFez0Xlq
# DATA rBDn6jc0Sg1IR8TggphAmG23IYFHAwUbSX+pyQviSQchc2HiC6o5t41CQkN1uF3M1So7MI5wUGX7+kcfq/9u7P7kR/h3zMF8cn0v
# DATA R+Vqcdq5bL1FOD1UBXY/3w+GUb8f3CjlRv0pTfuTG+UcJONuVL/4iKPC01gTl080nv7+dG8vTGRcZAEy797td28YbHw7jPrbeMO1
# DATA +ez5WcFvME3+zehVgda/yvI/qQ7vXCgSgAjg0CQfQWh+/CgSqLxfKOkg0TkrlghGBRG8gKaeCB3yC1WdgSbeBPJ8EzKXdQ0SJSFI
# DATA tiggPWdCqiFLV19ZZ05xBkfdFZbs52aiAYm0OXlaejqt5Ds3MbLAcTWnkQOxD5UAKLnYkjccYxkIfpzLCnQ4nTqnU3cSnbo5MRen
# DATA WOcU65Zo/qxmWVwVJTtvNEY7ZQ2tbJyMlN3trKTb3hTSuBBmWqXdpsAWQ/Bmo3akgsb8jtVYtVgV02jnJemyaK0FOTpzX6906y6G
# DATA JupadMTFG67lpn4u47ZSTEvJV7CBYybUAwMI1A2WcfKsoj9hgXoJLoGWrydjvp7q3oRYLLSmlNocEFue9STjPKFsRXEOoY1PSYlg
# DATA XGsOIR/5i7scnfAxIGoi64WeyjxMI9UqpT5O92vKLmK5vVTpVg2NOv33jSHlaUMKinXA+4hSMc2HhXqicihiHYuC93OMnAuPtHtT
# DATA 6BZr/TFlrhQ8njRkBlrBAwsAVTy1uQxVOLUoyLiEQp/03OhjGbMSIcIMKqZXmbMEybocua26eMkR1atzYzG5MYlHim3AdSUes5oc
# DATA 1M+S6QgjNLYcQ8+Z6lo77Fj9/yR4JHAFWIVsz2DyNTpUhaoHl+AgOEwtKhmAJPbwVXsPQnZk6rgx2DWwTDEGEdtDDtetaLIu2fx+
# DATA vO3TmDKthcEw4DpH8wad8HfgQfEs216rAjINKqsXKDRUFu2iKGFha8Qlx1JyQYe68MiQbZSgnE6AyNBp+JOeYKSCcpp1w4DOIG1l
# DATA xlRjqp025VQ2UJ/Tjw/Z6zsPWRNlsOdf4CwddZyB6gzUkxiozhx9cczRlWbmFRdWthf4FxFm/YydKi2G/p70eECCraIs1PQR1utR
# DATA KKyrKr/8bKmJHgd0sLZyCG6Ot8jcepk66PmWqo+jZTZ5NYpzm7zUUbOgz9+WtZfFY2LS+tsx3FLyxsNhW0dHqS/den/hlBl78Mnm
# DATA WSHkbT3LXzhdcxAwvZFGa2W/qmzGnlae5vzRxhgbbMvFm5VVpuWBmdcxHVm2pGFw0mAPe1RPFwzmK2tgZs1Ry8E3h6+YrwuvTiPU
# DATA /EW9bakUC8SuYwkfQ/XiHEVkHJLpErTI6laAj7n2jtOv0hQ0AbhXvnV/IMBvyk1DQ+bmxlq+gSIi72dnLSwDDur7KIxHfWqhH/K6
# DATA B/IinX+wmpkiLopMckYnPGs4TgJUXA16M9biPFKao6xKT0dXTf6MsY/Zgy5PxUyTGQZ2QsiMk7EkmKWorkqV9pqI3R2TEdmerI/Y
# DATA HV5v8BJY/Ic6euqizKTZAvcCVCXOI+TkwZhVs+ODIU3Z6KdoADl0XVmXxuaOTPYWY/MCihQ7brKz4k9rxc9XOedndn7mMxvwK6cL
# DATA F+dnNjzxeR6HwapdSczXZfCX9cov/fD645Hs2+FVcDJlwniaaF/rMTzjNBjT71mXDMC3cRyA2d8YaGyM/g+5G0TEsgBjfUPKWDbT
# DATA hHmusFplx2/Kcb+aQazW4WWaxx9X34tSZ7ON/fZrGMWLKeO1dJM6fGPEhDLMt9+MXj0WMW0Fk80DfdHEs3JcsVRPwJnmVX8F/aOo
# DATA ygXsCaH2SpmwPtLmcQs7ra+kvOnjolveNLa8kSPtwAbUMVDfMRdH7M6xUeOTTpYzLt9N7G57CVlMepnGjuoGTOrXNSqZO4hxyGsW
# DATA 2jP97AKqzVqBdMD9YDqk+RAWBJJJllFt0t8BnIbNLl4jsChD6NnHIDMDIS29TMG7jcv7Edk79iIZW0Lh47ZazfBkPUIddegqaiY2
# DATA eAQCsDlMsGGNZx08YxMjitcqlKE0DiJFbwJLOhhJTz1XnqkDRfWO6SaSTMZa7hGD5FnkIqfFLnk0h2NawmHiFbZ5EBMzrTpxKPgo
# DATA NfPzwIk6QCWjzGBkaHui8D5mFDqek/28zZosYPY0idrw8kSxhcye/bejr2d/OPpnUK1nfzr69ez72ZOj33hgZ9MPv599e/SbRXr2
# DATA v8x+mP2Z7vvH2fdHv6G7Z3+gh/9C93519OucR59+oCd/N/vh6FegaCNoIWl/RX9/O/uWOdpf0iP/TreApP1Hj+4Cr/vXFOy3FOwT
# DATA PD37LUXrj/wkBfFb+vt7YLmPvnR07as/IaROLB6EeZDlBJGluVPcV7WpmQKE1+dlYF4tv6tGiEDbtDlBgrFzisy4UT9UvDBFu6Le
# DATA b6yh9swGS43WtRTte3iI+qDQobMz8720e7hseLZVIhdHzFa1KrFmenyBK2Yyf3crDNLu+lX6wpWxFdJYf56obAqX2dWRHsnU1oqF
# DATA Sd0LysreoNDOnZR9pxdDpz4AxJzG1KG2XymD2e2kiJLcm1C5LewBF58vWSzUSe2H/ZuIa4+3SZF9l9heqiCR3lBvTjlJ/VttwaSt
# DATA 6Wmxr4+NvMNeu2H9jMO6xlufbDR/MTy3lziSn+dAvtE4fqJh/FJGcamJJunpbt+n2lQuAlBt0ijbQ1cljztv5fHhcs7JTkpKwx5L
# DATA ZQSTnqShi42QPVmyldVnmp4HQqYd9w4nvUFaYNZeyEDnhkIWYyjehEj9XuyZ6Ap4VzOXOTbD2JNWsxzOW/Bu848s0J0ImZgVnWUJ
# DATA S/WqCCiZxCOytnqKgjsJWsgwOWAn1kOaKgPIpvxqR4noU+gsbcMZ4fjSji/t+NIXyJfeaEjZaL6yoeF7Obb7aUz3c7DcHUjagaQd
# DATA SNqBpB1I2oGkHUjagaQdSNqBpB1I2oGkHUjagaQdSNqBpB1I2oGkHUjagaQdSNqBpB1I2oGkHUjagaQdSNqBpK8MSLpSKgfV6ilB
# DATA 0t1yt9itPkMgabPivBE92s4PuFir1V6tWNovl4tv0fdfzOdjWG0uwVs1PL9R6VUrtf0G8FaN7GNtv1Pv+POPDfxK1SvRo+Vi3q97
# DATA pTJ98MqNfKXilen/9Fs93/AqZQ/wLD9fbvC1Em6veuWmV/ZxNy4XvaZXaeRLvv1W3gmZZVuVO9WgVlzGtlpSN6qIT33fL80D2lq1
# DATA lt9qLwulsgDjsylp5SwyWMK1AF61tPqWsyTzMKjWWwsxLJVqZ49hyS+nMayWzzmGzeY5xLBRS2NYr51vDMv10tljWOYmcUGlXKFG
# DATA cuYYVsqliyvlqt84ewyrxerFlXK16Z9DDOuNcy7lk4D0ZBDSID0ZzyyQXrNS9cvNLEhvHpvHV4J5kF630wyrKUivFlTDesOA9Nr1
# DATA Vofm6Aak1yTruNy4cJAeb//Mr7PuC+U5Pt0X1kOLLLqMS8hvZGc9OhPYxoLLlvIemx6386VOuLeTCXmO0PdmSON6FOQk7vPO7zK7
# DATA vmXJm+F88+v3KmSerG26plbQ5jv7c8tW0hGMpzceZSx341jAEQPtC8fGsPwJl4AqyxzQ7IezwlNesEU8n6pN2dJAYVheiTqWV5Zv
# DATA h1p4RQGxJpvVmuWTiaobg13CZBVX283V0L20hHN2mayZRSzWNpVcqxopZ/f6wuGpAGr9ymlUWlAnm486CKCDADoIoIMAOgiggwA6
# DATA CKCDADoIoIMAOgiggwC+YBBA1AU1Udxl6zQX4NBnDhK+4xzLsBVvSn7w6bBdqS1R53/ZxY951JabHIiIR+yq4U19pbh9VMyVcpVc
# DATA jfrIqDvfQ6rbdnb04+bum/w6UxG3h7kI/Leh7vZ21RNWr7dzc7g2lwCQ0yNWGj/1HhklH+/eeqzfID0ZXVF27mPVndF/oNfZc4wR
# DATA jo5t73yeycmbfAhY24qcoTtzqRru3qIE8fFLGKM8b0fz43NwSEJBTn4qzB8Fzb2SguDtsDmXnYZ+vKXO+6GjSGvlLo26LCErp4yp
# DATA PgoD754cOkYSRtTBMubOJGzCFi+Qez9Sb98Ry3952RyTkkm8t9fPpCQXUTtHLZIkcaAf4fsnpggUUDHe5Vqpbf+kDZ1HJHcnt5f5
# DATA 6U2aRFDFjmnICiljhu1DKTR+Db2t+IrfKN4ol4s39wp7dC+MxZ/jhtts1G/j1EJOBSjb0HF5R98dPh7FQwi2Bf17wWD0IM4+W/QX
# DATA n71WKNYQIUrIkIpoew+B6S9yN5T0oiGvbOJO9kBty6d4tL0sxDoVkxTgXclMFkwE3HEbH675zGyMu16Di5QTr3/5aeMm18VdayKD
# DATA ks6Vi1iBEwAk3Cgx17Uv1JyElfE1glFXh8/Tun9TVY0vdBvgKfAE2424CG/f2T2IhjSxKvCpcq6Xjye//KW6eBC2HkUT+yfpLe7s
# DATA THo0Tnuvj8dcu+VIujVOI32cRVIPfvlLzAdv36EIBQdBRLM/zj700wOMk0sq8wlbUTyyGpH0j9JQbn7Bs307T6SMJM5Z82Lx+LqI
# DATA HokCD6QP5RR3K/RCmqbptkn9jpnKLunq+Hxc1KdpXabTQ5GZx2TI27FiSYGqUlgSJNb46RETlPUcZ+0r0uolGPGpmUO1TsvGadks
# DATA 07LJHrR2ojZO1GZTUZuVAuQXJXbzOtZdeHSF2sQwtGVbtPDN0xNQuwyVcTEF6PIDfPC2URzJ9UE0nE7C43Ss9bOmczIXjOSyUg2f
# DATA l4SWvSFKE7q0TsJaH/OlaPNxXSjGH6LL4vyOWTiDSocX0Hqy0sTFSQHI/dmMMetJVk6YH9ks5SVryRueAhX5zmxGaA9OmhXm1jTp
# DATA /KA/p269/l3+5u/ys9mMB0sneldp83eVMu/iB8sneld583eVM+/iBysneldl83dVFqTWb1VP9K7q5u+qZt7FD9ZO9K7a5u+qZd7F
# DATA D9ZP9K765u+qL+i/32qYd2l9FdOGV6qr29PX50BMXQ8VgnTRSkTWaEN93yNBK+HoDE3lpAOTERKzB2CTeZI+gNTSONPlSQh+zivn
# DATA vCoPR3VQtMIhC6l62EHAQQtQeGBIYFbEaKBa7j/10L8yzMCS/TLe9lRVioYpzBu0IhgGQYQpVuPJ9cA2kDJ/9sWEHLTVTZ3WT53c
# DATA TOn5nCmdFMT61GVBeXNXus/rIhCelvzmOXM7bfHSpbDOlThZ1hDkk4empQoXBTLja7CyV0Ac9RkRC9xQ3txLdw5q40q8lnq+LCd2
# DATA KHdoMg0VTagkGUPrtlJoDcYscgXHKBlDeJrMKrKvmH/Kay8i1jqSaTxv7YIOI+bpvKsphwdUQaXKjTyhp0KK+vSOfexEFCrQHthk
# DATA LD9JL2dGDnT5tBj6yXMRZh9rRs5px16mZPrTsZQy1dIZS85YWmYsZboq52Z+4d3MK42sp6+prms+VeeAZaUP4QEY0n28GSnVWB+N
# DATA 0TQhAzzXyPamND9mV/M4VBrYC/Le1FyMArilDB6rKT7XoTnHcsZqWBRRN/fRuKqbMY9IVLpGXxnDZtztesF+HHV49XMYRwm7xMda
# DATA U1u6gxQ8niZMK7oVvPs0RHtdCk1E1BNeJ5WjxBh8+xKXhPcvIpBDowVOPcu0lVCjn07EcGMZOTC/O5oIhxgXvHeVzrY3iNrjeNRj
# DATA B4zCx4VBm93yeJ5yALrV6L6We+JTd0/AtsZQqcHrTLkfTsSMSFLp536MjSwT0HxlA94oYKih1e1pgF7Bu43MpKCj0UiBtxEEu+Ru
# DATA eljYxlVGbwdyl13mHs5IoC8eInc0+l3SzanyDuhtvDK+JnnvBbBrhFu8FxvVeVxlc4tKAmaxFLDGzlOpSyWfxIN4PI4PlL63VH9e
# DATA JddFw1Xfk0wcYl9nPG1DA4Yx6OK7Sg/xpmkThruBplNRYeBTlOV16XmD5fnZM4YFngVATp8sOp6ChLAWxQJVivAxBqkJD2E9Mhls
# DATA w5LaJCYNbOolYhrS7V2cUEdTMOOgVAfgEAUTgBc9Chk+j5pH2TiQQmLyNFmWe6jKfZDoKTLTIQZmrCnFo2Q+kWJPHUcKelXqOa9c
# DATA IT6So5IL03mPMKLNg01mI63V6+a14xjD3Eqv8joncnahxJTCmsxL/cr8yjO+1pfX0i/SrEzjO9/X8HKJNJqUhSXMAm5E5/s2XjC5
# DATA xyVrKusEnY7VCaOlnO9beekE+75XN8zsC69P+2f0xT+/s58UcUlv68TxOLH5lv82++Ho7wGkPPpn5k5+xYTLL49+M/sfIErOvp19
# DATA swi4/DcmWAJP+aU3+w7/MMzyu9m3R3/vMfryy6N/pD9fC+FSBUwvYqzl9xT4N7M/a3olgzHptu9Aufzm6J/otz86hOXVn7fdl5nW
# DATA OIaRxKYwFo3i6V5vwowckZlWw2s/mkBdQ04Rm4nYdKhtFzKlMOoFDG+VAZ8tmERmbsCgwCwM+AzqWn7lfd5xQX1h1Pc+JYuRjShH
# DATA skzncLoXuGyM5dKCuTigJdfLxJo/6moqyKPszais5ta7quZieDtPmiUZqyykoNYwZa8JNYmRI1luUFrnDrK8rbZW9al5HOYPgv6j
# DATA lNREZjV4O8D/qGTB1m0HOG5Eo+wY8mwKrxN0MEIYaNQwDMnIxwI81ctDnhsoChLOz48WSJbH1LzVZsmy5vS0iJbHJMLxLN0Yf5Yx
# DATA XsMsTzu0vxCu2Usb1i9mVN9oUD/JmH4JQ7rUyyU5YAb0p9h+LoJwuSSpHs1D6ROz5wK1TCrJRSxzvM4ZINujNsZZpJiTuyzKvPFZ
# DATA PTyOBRQofVML6+Yc34DjNsyg9jaBW2Yc3YiSSobR/mR3N7b6eQc0x8YasCgfJEIF9D5IUhNKRn6y3LDLu0sxi2AICJowGvLakqFd
# DATA wtqJ5AXKM4xC44Ws2xYaUvlWOyGNkYOIzIaDXsixCDw2TXiDXTd0tEtHu3S0ywukXW4yxGw0pdnIJr5s8/401v2ZjXuHvHTIS4e8
# DATA dMhLh7x0yEuHvHTIS4e8dMhLh7x0yEuHvHTIS4e8dMhLh7x0yEuHvHTIS4e8dMhLh7x0yEuHvHTIS4e8dMjLK4O8LFUqQbV2WuRl
# DATA I2y2us8Q8nLJyvNJ4ZeVklep1TzKN88vF/t+ser59eI7lXrDqzf6pUbJKzfmuJZ0b2sRhznwm2WvRBld9fMN+rvpNWv5SjXv+/kS
# DATA hV/9xbsVn8JuVPu1ct4v1r1G3fNL9XyVbqnky/T6Zr5UzZfrc2VSDeutziIfsEzRrn/mV4v5atErNXyvOKmUG15xv954q1LOhlFr
# DATA Nzr10mIYjYpXrRQ/y5eK9XyDIlWq5H3KC4pRFTHNN+rHkDVN5BY4en5DXteOxpgttbn4axwJr81F60vNHQuoMBPfTrVRqVROQcvj
# DATA +qtpedIULFpeq1YNy/4GtLxaJ8zQ8sJ6p9pspbS8arcG29rQ8sqtSqOU0vIa9YrvhxdOy+Nqn19vGLB3f843TUWFs5dfWAFo2yDD
# DATA TpNEL+LcVL4u+v/wh1r4zePWEJYbO6vgb1Ysj6fw2ZA9efBkkL3KImQvDeYEkD3tgFyZR3ZOqwxVGDtV/2yPUYntNDYGzCC2YhuB
# DATA HrvVAldxNfsuzdecnVVrzIljcsIQ7Rx8zsHnHHzOweccfM7B5xx8zsHnHHzOweccfM7B514g+BynDacR8trmoTS+sm5AYwSR5BDL
# DATA DS3tTz1DH0Nv0N+9td1f4DupFO/ojuwVCubxJzKt+cjDh51r/Wwl45q/U/g0joYUwMf0H/hQN415+fGWPnaexqUweYx8/XjrtYUT
# DATA 6SqAa/isSVF3zA4FHaoGP2m2klMIdwer1xysdgeqX5AD1SfVC3+6B63ZL5m60hZxRP2MFuZeHHdwtthjP6E5ZsskCQSyRmf7aZ/P
# DATA fhbOKPLf56zVvuwg+Xmrti8/l79Uv32DY/Kpn9boh4ciUIfS1rKTqnIYjZkHIUUhiQchhGD4aK1UNT4Br9xvTGQR3cDs+fL05HgO
# DATA Mshka6aNneeM0DOFBzjuduGY1geaRfcQgUtV41fMHz4/iYj4QjWRA7lBap08HbGap3Ga1TzvDCpnUC1Ro0srlBOscYI1p7WjVtpr
# DATA FyNkw326bgZkSYl2BWtg9OJJvDcORj1LVPyp6aadA8CSxuXXlAyNNXqdULNYjAEEco6CxWrs14P5IBhx5lhj/jLl23NRLf6Q5b2l
# DATA b6TaCIUU9HwXIFz8Bmx1ftHQCx9TPnrJ8Nzlg1m0+O1hMu0HE1EvP1TJO0BCR9SJdz3q7/r9i5AtnrKm0kRzZ6asAT7XGs73vVVR
# DATA nobEd8cTEXo9ztHwd77vYvrj3XCcsBQTVqqYby+yMMw2ygcRGfDTETXI8JzVqOtpJzpnQVNxBuDBCgNEDO5zloieY02m0zIJMuuY
# DATA pIe0VpA3ODTmh/Q2BkeZAiBtRXWzHJQqymNyYNcf1YQOU/UpGdDkxFGyQlqqDcCi1pWydKmgCsTiUt59CHyHQ4/BK8M2FZSWn+oq
# DATA 6gHlfc4oZMWqd9aSplh4OtRaSTwjGk9bLYjkc7kwkxjVJO4zvljGAdE4Gk8h5OXpTDM6Xsq9GcoLzGJ3oHRTN0M9Pj/TD8ugcBMQ
# DATA NwFZmIBkLUw3BXFTkOwUZOXE4mlraSpeBzMtesGIYcMBZhi2OHYSKt09LQU5JxbJqB2tDqnQR6FMZiydx4ktAImxsn8AftJUcCHz
# DATA Eo/SYqfUlKnvolLYD5coPW6qtsmpHd16g5c203i3DtPZEXOXW9Oo3zFafCoy7GhcdBurw6MWgF6jt2W1n4FV+KQsLGUB6R9TeLa5
# DATA wioCPWbFcM8mi7Oye4WGbispWQi4eq/ZQgCrVH1+WTZGqJdbd5ie1X7q5Zh72NTwwxo8xlhqNuo+ti1j5cidv50mqOoww5v8afWd
# DATA 7X40aHFE8WH1fdQxx9iURXe+Lh/Te69L2m7NYcq1rSmr8bapiRFljaGZKV1sBpZmr85Ip5ZzMO6Y6SlvfpCJqsrHbD7Mgbl4J7Xp
# DATA DmRngUxsp3x7xXs0MMmYj7fJVChHlm/di5jV1AkZJkSttSxegkGcTPqHCn6Jn2AlGil2XqsRXlc0nMgQGIocJnZJJr1Y6YkGAj3X
# DATA 4rEMFB8aqVlquTwt1u5tJYXpwTJT1qE6qHW5GVg7QQZ+SHPiPvvuo3GbpotpFmKOSh0DUFx2R6dmOfCUULfwqdqiQz3ZHV4lYNuY
# DATA 91bCbB/ELTxCvV8odZqK4lEii2aKAsZlcR7ZZbWSE+ZXc21+mSYnGfY+JD+pXeyFJqvgTeB7snlkEFySkQXvQxozcx6r5EVkhB0q
# DATA /5OCiFF3LpQ42a0i7jDNmadhgzFuYec8ssp0PCfMqPrajFK9mGTTW/DjiDkfDa1axa+mCnFAsUzYEROM+2r1VPtm4ETANrgAWrWy
# DATA 0sXTbPwM79/eYeovDLEEiD35Qs4FcIz7PG6HkNRldAXf9FTbZPUEbfIdgOjQp1G7y1Oi8wK5MrXNvkzNTah1KiOtlbcwSA6xuKeJ
# DATA cPQI2fwiPcz5KbZIAoyXNSN/mhXML21ew96JqYhpjOyHh+wmSOtYn35JLRzl3RWHH81uqQmyJy411pAh1MOzw0ovoqpFUbG2oA6M
# DATA EzmxqqNkrYgLCjTCcdRemm/ZgVj21tkDsbki2XDrvVjvgtPK02yCqd1pcIqoklSUaJ3fheMYYs+LAyJliY3CCdC8NkrsvwtIzJv9
# DATA YfbEY6wX6F9/PvovsyezP8++XcSI/T+zb2bf5Wd/AgDs6FcAkP0FuLCjr+j672ff09+/pb9/mP1u9oN39LWEjqC/BXTsyexPR7+e
# DATA fXf0Nf37G7wJLDJ6M4XxhEJ4osFkf549cTSxZ4ACPZSVH+zjaSuV+pQCPQrjEfMbGbDOQzu1PTEQOzGUz9nbiIHGckkrMVy+C310
# DATA KqzOb6AeJBIJeXYer6WKvQlzidntw0OHE7N9KKojuGyaWLZALhYjFg2tNdzXdS3VvyyyxIYTHAI0fSy+ykgXjs+TJxZMBFHQCxIa
# DATA TmHBkqUbd7sOJ7ZpqZ07U+xO0G9j1TGUBbDDFFAdDHinPS+B9HmdxOtiKuExF47l/swqB0i6g0HIk1+MJbyOGP0iZPqG14nCyRKM
# DATA 2LGVbrV1kmlLT48hdmwKHEfMje7nMbprntiJB/UXYlHksgb0cx7PN14MOdFofkmDudRIOw/S7VZPv+lcBErMTqs4htUOjl5Mz2Hx
# DATA IZtQpMDEUhcWFonWJP1tMNj7o0SoSpy0SZA8UntVEIFoiJNjOMansmQzlBgARjJU74PXpWBNnZTsJNVGhvW2tgkAn4qx0Q42Ada2
# DATA IjIQltgFU+guRJNl9oCyBhh8BDsAq1fJIwrMxCOCc5xrE9WvPnZpYw/ZdDKOpMziYTscDxPHEXMcMccRu2CO2EYjzYYnMDY0ji/N
# DATA yD+d7/EcTHxHE3M0MUcTczQxRxNzNDFHE3M0MUcTczQxRxNzNDFHE3M0MUcTczQxRxNzNDFHE3M0MUcTczQxRxNzNDFHE3M0MUcT
# DATA czSxq0MTa1dLi6SrTWli3W4lbDxDNDF72fmkGDG/WvbKzfpn+XIx71P+1Mt5v1rr5yvAavmf+X45X/X8SsnziyWvXsrXPdyFO/wG
# DATA MGDZrOt0m816d4EwBsBXpdj0SvSOSt2rNPNNulDyGjUEWfWqwHh5PsJu4nXlZjbYaq3RaXSXgLnKRQvMVWpWDZjLL2brQ6tSr4RL
# DATA AqhWrADKFtmrsVglKsvIYKX6SZ+38qVcrntlyodS1Wvk6S/fH5QqPuWRh8wtchavTohdinRnpVrtVeuNOdKZeWCBdFY7BaeMW4bh
# DATA lHEjszhlVI/q9WADTlnQLWc4Zd1Sp96uWZyyZq1bTzllnUa70qqknLJSo1au1S+cUzYKJ8dSyjC+6Ps2wHxZjrIyu8kKDV4ew5C2
# DATA s0gCMyFrzFlmplup/tSr0p9SlZ2OGTSX5KiEoCK8mVNNpco41kpmujv39lKFfYHsxpuzbcTztAbhpdOVy8RvzRCeuU27wByyyyG7
# DATA HLLLIbscssshuxyyyyG7HLLLIbscssshu14wZJeyOCwOVyc4THbfDSa9Qrcf08QGZt/HWziMRan/GUya6+oan4/CRflK0ywYqtRq
# DATA 2Pr8eOv2iCZ4j+GiDPuHlBvXEPQ1ypXuVOTC+HhY19K5UmeteBUJpCwgtfRhrkAdzoIGGYKUYzcBH9LGARVzBkv0/hxlyx07Pumx
# DATA Y3fc+Hk9bnwavNYVOIbM7jvt71pP2RIBKxPvpUeVl/C1rsrh5WfqDN9FALeyx63PmbQ1VxlOi9iyHKnpIXKV0ykWBPKMIiCvVFc4
# DATA u3rlW2/wBJ915bQOHVcfCIUOld6cHIQ11ecgoCda8QFOO4d70z7k+7Ts3AByonEXavid6ZgraDAeaOl7dSae360jcJts64iMX942
# DATA q6OgKWGUPV0skrZYi3MCP5HHm1PEMsFSa5/TBj07bgs4UdkK8eIO2WTTccsIT74gRz2tMJxd5eyqNWJtduVyui5O1+WkBtUa3NbF
# DATA 6L38zTA+QPcvigOtYE801iC5oQY2//LlxM6BrsUrEGoHiL6W0YbniT5d/WAIvYVQybAYt5i3/WhvZ44ENOR1oBS0o4Iw3ZT+nsEh
# DATA UaKpS4aezCBiedtiAX029SyyJUeMI+zlTH9cIWcvfggAfWzBlhG2uNJgv31sfPXzab+qL6QQrkZxWZztGGO7jh3lNRFmTwlTmuCu
# DATA TnVskFHHxFU9aqKqv2dwYWvj6a+J5RxBSa0vobUqp4uokXNVtyhJqFS3Xpa9piqeao3R1vJNL0nvEu1LCmj8VczW6xLE2ShQFrPJ
# DATA at+28JHSp1eIlwDN3ugDvg7Xk92AuUGzVkr4OBIVFx7u0ONoF9RnU+qFoFWeTPf2QvZAAxjBKxOqg4jHwFgAqsSq0hiFOdAhABV9
# DATA TeMSBhr7xlW7g4AKmfJT9sdT0UAPBgrBwZ5hxEKBCsZpIiN5J+qydMpE9IdY2dlTW3lDEx+Ro4c0EUdjiTpRKknEssrwNCIyXjCi
# DATA OocBblO203Ni7GZGMGfuOnN3pbm7YNo4i9dZvKtN2CuicHiH1fegWdzFIBMNWcZsOd9J82VTKcBxOIgY0ZFbpbr3hjAFF4YbFjbb
# DATA m0Yd4AzTgZFCo/bamQJAyMPbvAmchSYsCBya+2hcN0xT7Xviof4D5gRgPBvHNHQEEz3msh0+oAY+hQml7IBgbxxqfOXikKn0Dymk
# DATA Dg3VJjlwVS0MnCwNCHEZ9hyFrAnnBRNUaIrwTZvarsmQ4WPeHoV3RIAaUK6vmBGIxFu8z/ubFINT83NHmuGFjZwCCnkcjtsR9jtm
# DATA IKiS4VwwLNpnCRUqL1nBexOcLe5G2ZvG0K4ebC6+iwEmIFbCXfdOOOF+lpMB0yaYzPnbcHDNRNbjww1gn6xL420tR2n6e53IDzFr
# DATA 0+wd1fdDZTInmnsaTIRHsP5IBd1PckzHSAy1UxtdYia9h8DQUx7CBFMbLXlkGfOQ1IKlHXaidiAlqPCZyMqFmm5hzsLHNOb1D9el
# DATA 8j0+UmzML8aX6HTe5p2e6pDIdJyDJ5kVxge6+Hn6qEg5EeAnynwdQolPiX9ajDROUlapsuDdD8NHTAmBW5Z5HshLvlVVC61YmeHL
# DATA sP9UuCFQW4SDWDuKg4QntcHeME6iZIHMwYbYcTrfD2LqmDg/0y6IW82JSdHs09Zj0Llwoi03t2oMcG+zE/sCyNDvovrqfTDUXANU
# DATA XdF/19OUC6BE38k4y9FmqbyFLnsBpOh3ognPysbUbUEIUqCQilnDPacITF4ALPpuX96JDpJTmzYunmZ1LgAUfZs6IN3i0Ut1jL4u
# DATA Fym8RePOObOTn/f5m8XFoacmiY3F+VdAcGbfz54c/Wr2/dE/z77xjr4Eooa+fkOXvz36zSIZ598YdfPvDLXJ3j37I1NyPPrpq9lv
# DATA Z98c/ZMK5b+Ci0PXfjj6ezxBr/oN/fJneuEfvaN/yJB2LJiOQ+M8A2RhBrMZ7VphZMHzC6RHTrahChe4y93WAaDcB8qi2gtZMfgR
# DATA HM6CE55oViJDRnkQBUNwr7+egPNOGHT5LQ5/k5ljcnu/bPqNVRgXh76RpKXdItedLs/D5m/FyGFu5KneuHc46Q3OE3fDm2xp2tND
# DATA je/wjADIPd6Kidsd9ubYEjt33g0muXELc0yuZ9pjjZ0iajrM/Us/GA/U0lQ6+YwScUUv7KEW/XS2bWUuQaVFvRimdWS6wMG9gL9Z
# DATA X/9WGx9pO3pa2Jv1MXfEGzdon2DQ1mCbk43VL4Yv+HLG6fMcpjcapTcfpC9+jJbqZxJtBuTLawsXQaox6RFCcjKfEL3/It3EwPZE
# DATA Lx5oGIxVJjLTpQENg13Q4YQyBd0QKRLFWG7H07GwKdLxVSdcjrLTS5BXHPxm3Bo1xc+MwYFxruvR24zbCd3YmfZDvSWSl7DgVfSS
# DATA UdiOwiRn4p+yi5WjtR+J6zWkzjbohpPDjCtQpYNxuoyJZhRwWxKVTZAD1DhAjQPUnD+g5viBY6M5xyb26+XY36cxv89qfTsYjYPR
# DATA OBiNg9E4GI2D0TgYjYPROBiNg9E4GI2D0TgYjYPROBiNg9E4GI2D0TgYjYPROBiNg9E4GI2D0TgYjYPROBiNg9FcHRhNuRKWO6eF
# DATA 0fjd6jMFozHLzScl0ZRLDa9cKfYYP1OqeH6l/Fa5WspmR7vbKFYX+ScVSkC5Uv+5XyrP808q1XalsYx/wqWUDabcbHqlSuk/+82S
# DATA VyoV6U/da/qf+dWG1/D8esnzqz69q+yVmuXPSn4t75epDEHMqeT9Gt2Sp290U4Vu8umByn8uNenRklemEMqNz3x4kStehe4p1zLp
# DATA qoSNZq24CIiRCOXJhM/7fmPgVyhf8KJaEXieubS2m51m0F6WVoWeoVKMyPxQ7JpKsZqyayrNolWBK/LlcElt7rTDWrt7CnYMV2TD
# DATA juE2YbFjKqV6UC0fy45pdTvdWoYdQ/FptFsWO6Zca3JAwo6hTqIZhBY7plptlSsXzo7pUys4Fh4Dp9EX6a2G8mJxXFTqFh177Nwr
# DATA 0b+Nn9rmdp3NhzTI45E0Nm+GN9vJ3uJlsTCuq8KS9VOysDwsVXo1+ZMJzVMWjQHK8Chqev8MuUaKeC7FFCYsI68qf4xrVJLdgHFl
# DATA +3N8a41HBVGnDPPpj/pXW5hsvfKAuJJWs0FZZrMuO8demhErA3JQGwe1cVAbB7VxUBsHtXFQGwe1cVAbB7VxUBsHtXnBoDbaINTS
# DATA Pls7r6wbzRh+o3t9PnWhHsuhD1zatXoqZVal2r0V6d5rl03inZto5x9v3UnVvHBYxZJzGVIOK00XTF+zzBpz8sGdG3bnhq2TL+70
# DATA sDs9fNzp4ZVakxdyqvhV1FwozaWBm5PFT1V/4hz00qE1hzcfhOEjPuEobfaUWnPp2HJ+anNh2Feq3C1ZJaEM0eqDytF9AbJz+ryx
# DATA AreNqFQ7Y2jPeTRHCvuHF6A59/YQh5on0sMmSikb9nI3Fai+APG5B+z6UmkkE0T15lQnaOzIQ/26cwG6c/fkKDF8gGTKqSQbuMCF
# DATA lCtrz72Hs9aBEaBDy5MRDiYLmZfYCzUdh+esPqc8MEY6PtVkzCgDpIdbdULMqVnKMHQBk0wPYknUp6LwIgEPCdW5w/rcGxVSdc3O
# DATA +FBndIpqCPoH4BYOQpaQxy1YqCJDo98veO9EXdMccsA99BfbolJRHSIqY69HP45DLFj1D+VJ7l4OgkSio4lCSq2W66CovKOxwZsr
# DATA 2tU0qcAS+74KgFoHRVPqSw++wbE6EQ+dTHq0S0PKKskAnSv6uD91k0OcfOdtBjSesBQAjdTzEj9zI9W9EMcB1SlumbTKHTLuHC8b
# DATA /4yfPHbISWe/p/a7s9ifO4v9pEjJp6gDxIv5ZiF6PUfyjYjlzxUcBaLnQ4/38q6BSF6yfNCVl9O4CD5kKnJ03nBIWw7qtGRIa5OC
# DATA njbdw7EqUx1k4sfCKUp4qjRXkNjVIKWodjeC2PjqWB4GDQBb6DS08bbXnw6iYTylKaKxiYZUyWOI2IzCfh/S7hhDe0pxneyvYcF7
# DATA vyVy+2SYYNM1tJR6ZJIqzAHzbPTb7Wi8CQON7+LE6Fi8B7uIgqDYUeWlWmOZXWzy8fmRkLchHCbQUg8SllCXFqI1ngeQsB6vez+7
# DATA ob3Mu9+UFpSQeZnwUnTBezdOJtr+E3EhZv/oWN9EBkn7AnsJyjfUX8M2gLA9dSNU1Vk2ZD4mz7tIjNUzOFvN2Wr2yOCcrS+us3U1
# DATA c/JpSji+y4uVuj4rATY+em1BKSGtx3CEfWi3SftJnTc5diMwYJKdaNpxWPDupmKAOIUjKm0G7cNlyE6DwNIPZJ8m+w66UdtLaLrf
# DATA Np6VFm8lSzUDRXNxQw1ITrE4PtLGL2t9iMkwGI81T4gPl+A98PosMRLVGcdF2qVa50Yl5U/KT6Y8WfrHFIhornCOAzsScjjytHI/
# DATA xf2+lYKlBEizeM7VRD6/LFsC1MutO0xHaT/1cswdZuq+w+ozRsx+Xy+NRvCHxsqam7+d7AZuVfHB6nv22OxhZBZ/Wn1ni+001sge
# DATA i5Wi77wuqUrzQcZj7S2UFWjbz4ehYY2rcK3NaHk+g3HHOOF5wV/c8SoHrRyYA0nxzmDT+mUpnavQeMo5cdskYD7GkpcjNtjuQMQx
# DATA GkPIFPU+NVthr+WVJmdOJEbzmJlpDVIaxgZxJ2Q//gT2LAw/bcEJSsl2JsIBaaQ6QxYa0kb2xPsFDbgF27+6oS/VM9vk2NLIJsVk
# DATA jZYwA+AVy93ciOgZy+k6b8ueqHjSynfCErq/uoR0NZZCuj9iH2y2hKgZc0ciHndgX6CV2SP7R9yggSd1XVn9FjvQrIHgeVkFEanV
# DATA GOqjmHKgdLGDUVkpZy8bOwVXv2Dublowd4Nxn0Vlg/5AF8z9uMsw1iGNaqyZeoBJHo2ge9m5WcG7vR9HmBlT3hu3fs52fXOpjKh/
# DATA weSso2aJmB6euTzsiF9aeaR97wnL469Xl4fuxaU8/poMloWObNpuT/usJotFQHWSUDUOPVlVLD3qpXglAeexacgoeG9R6zrMURGS
# DATA GRJHfVE5HnAvFg8GIv9MxsVAWGL0U4QcNOvFZy+oNEVXv5jubVpM96at1nx/9iqLWKveLBx+Gh+mPZgW4yp4H0Y03e1MqaPfk6Uo
# DATA I5+sV4VSCw9MbcqrdjAVOt6Zy8KO9tXvxN7YtBN7NRp3eMfAEA4gahxDq/H0RPG6Nx1EnTwWClliXJUHjzoJG/aQFprAMv8w0Fzq
# DATA dJ3f5u2hhE1vRyGR8aS2TUALGe6hM5fTYoJOVVpZ+0+2Mdr2n7kieX/rvVhvONQa3GLyi8XNS/8MtQxoxoLs0KWsFk4vhon2THu8
# DATA UhZa0ovDDArt/5r9+9HXs98e/RqsMmDM6PNXs29mv599T3//lvFof/QYdvbt7E9Hv14Eo/0rY9SezP5Ez/7Oo784wNm3OQpx9gf6
# DATA xugz+t8Ps2/MS2ySGt3059k3+KQ4ar8HFQ3vl/f+MPvL0T87KtozAOU22xx4y2s8OdDYVUPmhnixkFdzPDPibVYhTDzNAgA0FO4E
# DATA lpGhDkDgDOhAR6AbKKIr1ePxhPeM4bmuLGEZpwA8HWvJaVCWR1MQO9/h02xfH3cRl01Pmy+Qi0Oo0WgR9OO9FPHFOwz55fMc7uvd
# DATA KO2m34gmFr7j/BhqMKXVuQ3U0FhGcM4Gh087vrTOnZ/2rmDAvRYZF9jRRfP+Ho07ZnqZ00ZWEuMwFDIShiySie5O7WnF/EaRxh9D
# DATA JSVMOyfW+cqRTSXLkeOQPYtMmNXHBAZURILXwGA1WWCrra+Xq42YuVb2tABr66PvAGtu/D/n8V9D2E4x7L8Qy3uXM+Sf+4i/0YB/
# DATA gvH+4od7qYjZpJtR/mo1n4vgtmUTzoMkZ4iBjplUtw4RUk7OMI6n8iqJ60SATskgwMKXWXrzpF9qhQlcWuEYS5OcaBqo02MLKnqd
# DATA qGvYbpTsQ0+RTDZkto2VucbbanBkhQwK9kuE7UcYmxSajOuYcK/41DDvBBLaXJTwHqpkIjQuXpoNk4mYCsiX1HK4qShmoGdNphTC
# DATA IBhOu/g8to0E5XmFn4BtmvFhPh46ZJtDtjlk2wUi2zYYXTaa6GxiEl+iXX8as/6sVr0DtzlwmwO3OXCbA7c5cJsDtzlwmwO3OXCb
# DATA A7c5cJsDtzlwmwO3OXCbA7c5cJsDtzlwmwO3OXCbA7c5cJsDtzlwmwO3OXDblQG3+dVyu1w8Lbit2q2F3WcI3JZdcz4pvY1sVa9c
# DATA aXxWq+bLNa9RzvvlUp/+KZW8RtXzi/RL2fNL9KmWL5X7taZXrXnNoleqf1au0FWvXPUqpbd8v/lZvpEv172Sn6/OZWnY7JY6rTno
# DATA mV+v1MqVZdCz5mLJlYpepVjtVeul/XLtLfqafYEJK0thK1EKSrWqV/fzfmOQr9S9SsOrF/N+nb5UvErNqzXoy8YR88sLMav6gMTV
# DATA P8uXqVDzyIvauxQAYtsv04UMLY53cmZfFnbrtRWYO1WB29GYT9g9lkpfStFvfp1BcqxqUMu2ABMsBQDDxpOni8haTx5uNLLVvtvl
# DATA 77r/ZTlUFn8tN6jeUBgnxMZxM9LYOGmRFjYurDYq1WoWG0c3VUq1DDZuDiQn2Lhmp5li4yrtWrVaT7FxnXa71U2xcc1OuVkMLxwb
# DATA h/Z3PDaurI0CMQn0Myv4cUjmnH+x+lOvQn/K9KdW/akdxBwv7u0BTSUmOWwFRny991ixg77aMbenSdVi8ea8M0/cPbnG/kGOV8lW
# DATA rIipaABeNfp806WCQsXKC688zgbj6f0UGYPEzJewq1q7+LSXM8u0U5lUoj9+VZv87CuKJmRhtTMgO+3Dpn65tICfK67my5ncz9k5
# DATA sMYUOSaBbCU4jpzjyDmOnOPIOY6c48g5jpzjyDmOnOPIOY6c48i9YBw5ZXFkO4BoSOHvwt77eEvaHCX8mnyHIgxnA5uYH289CMZQ
# DATA oeVHPLkZzesaX6Bq8QY20237O9coN9qDwsf03/C2dUr89Q+yx/D44XeDSa/AM/RtDudnfqGKENLjfUsOjafKt5DiMt2+Rs2lx1bc
# DATA IWp3iHqTQ9T20SZ3ltqdpV6jl/x0z1jL0eCcPuu75KT1PXMuUOpILqusZg71yoFVJcjCZ4lhRx8oHWY5yRuyyn56eHIUHGIyLYcn
# DATA obUytE5ObqyB/IaoHreEEdUBgQqvDkyHjo7A6R5vonvcDpJpoGTT8Gn1nehSKWtx64fycfW91MF24pgz+n35+CwoIKd5cUIRxDur
# DATA RRB1rooIIhll48MOdIiC4X6QpAqIODlJzQsK4u2Y3SbT0QjnnrHRAIfRvLHIQibAc8hhdvaCUVMLCx616ghHh+d0dHg87IwPc14Y
# DATA JIfcUM6ueziXhkuTqLTq3/kphpqarHSqYTuMpzAj07JpT5Me1dyQRXJxBl2OUAciV81mTmpEwKqEXSIYBhRUD9w7dBGpMrXSc+Dj
# DATA 4VPUD/hLW5p5ciZ16jQBz0DBfLhxwdyjqp6HW+UQGuCWcigfbM5RiYxCbj3cbHQDYZAMCo76IzQcrRuKc4RQrIJieDhi2xAZbqlp
# DATA iOAA1rZkfIv6vXjK0qNn13fNJOXSSunUnds7m3Zu70bYOQMNj+nYUkamCQrN+bArcBKPdNPpRuMBxEmnI08VTDxmCTb+VdRLDihR
# DATA 47gl3d04xFfWDZsOe2RUQd3AlvE4S5FkYn5pJWINkicskgeri8QMt1ImD8ZB1Be9lIDMGlMo9H0C4wT2Wyw53KFpD4w8VE1DwxwH
# DATA qjkozWrAhLXSTKokkYq9iQhL/1DU3s5cMNnoX/22cn/TtvKhzElpghqNqAqbgkHthuVMU3fZIgTDmodxno5C1WOU8HiPaT54tNiY
# DATA q5BZiWiGK5HwCYtao3ThOT1zUczF+MXVOn4e5ET048675bxbm3i37CrmvFvOu7WxF2ulE+xivFssvGUAeIG3F8ciiqd9W1dWv3ad
# DATA 7wtHGjzbA7bg1BK6KTaMqH3I+lrG26SWZxjNNMT+e56oqoXS7fZgR7m9dMOUSSlKUUI1z5uuLL1iXD8l3l07Rs+NXmwQsYFU4m3V
# DATA g4C3vOqNvOGIt14X/NUOMl5BQi2PVbmOjGpZ1k+mbjQx0w8uuKZ8ReiF3dO54flee7Daj+UXquxAoMCicEx3F6qZ+xd8WcrCMo5C
# DATA 2XRDQbyu5QvnelnLTEL5URT4cJFOley+sk2X9JI08UjMsxGNhxPZkH5dgjijASRGCgYjq73ZapYPxuJ+FWIs+oEFleg+6zUOtZc2
# DATA JzMGtuHYKxLsBZHsusKWeMFI0eyh4BnIXVpPCx4XWo4HPwvIwuKVaZDQq0y0dYzXwZoaRUPBWCFMsoiNBCEWFFlBDYfGIOnYOpTm
# DATA KcJ8ARQo7VXEZLoHfi3vFEjXMNW0daglKFmvMpWdnLKFeuiZ7QJ6T9yIbRiNl0VWP/eGZzrUONPTmZ6bmJ7O1nx+bc2V1uEVVKvm
# DATA Ex3mdMGiGda3zNA3YXZyrEAhH4eyTJhoKzR9iGWXuPO9eurWV1/ylf+Wczq3XqYedL5h6WOBCNcc4WrICT/rzKJcCPr8bV6Ee/64
# DATA njTTdozJgrzrcNgW89voX916f+G0H+/go0JcEDe3nuIvnJYNhMXTYyvaHpuDgx8Ehzx9gZ6zMczu8JKdTI6GZlEQ/sQ9Cml0KMuL
# DATA MncCjXAU7PPcpeDd4+Wsibag1D3KPkOthMtYnHFs8MyvdQVYDycrTdM6NqoE85Xp9cejPkJNosfYui7LkFK9Lx3ucenGU4opowq1
# DATA H/b3ptRd2LCyfzv6+uhXjCUDQexb/vwnoMsYG/Y7EMXwy9HXi5Sy/938+NXsu9m3QJH9hS/87ujr2Z9wKefN/jB7wiiyX+E7buDX
# DATA Hf0j/QGI7Lf0OoDMvqWfnzDK7DsK4Hv8dvQlBfMdYGVHX3oUxhO68I+4CDSaY5c9E9Yh0sZTL/hDWK5c194bIJIG40dY5QuGYQ5u
# DATA D5qVjnnuOApk+oNBhmaoOCrNa0jQy/CmQw6MtcmnUZ/ZqNSiA97NSRPLYCKQ1BBb9akzW0stE5h0KAOlg5bZtqLVYVw2umyuVC6O
# DATA XNaJ5BxmYu58TV3hirpAL8O4Z+6kSic1cXzO8DKe50cJb0BAc+CdYTqqjmC2WamdO8VMdzbdiJ8L+uJUStq9sDOVbSJ9YcdD8oNB
# DATA ztyLeaz26vnV/CAawtYO+lS5sY/kpvb0MjpDrLBxSAELSCEaogsWM1BZRtIm+wbfvGnVXG3iZJva08KXrY28o5c5C+DcLADNLTv5
# DATA wP9COIguc9A/7zF/oyH/hCP+hQ/4Uh8zibfpZVei+VwEtyyTYi+UOXoiHimmcHtxN7tvj7Nh0qNY7vG6CRpdhH2axjJixNEgGHHC
# DATA 5bXoo+TcANVOUJew1KKRSbJfk0dcqfeeEWdLNsSWcc6pSuFRdkzxOhnwAQQRd9mBNgyoCBLE0uvgwA9e/mgYH8jpiI7aXAps1Cjk
# DATA ou7F0zHYX8ygilpRH1kF645BKzQeMW4KxoJoIDCey5whUCCnYbwcPuU4Zo5j5jhmF8gx23Ck2WjKs4F9fHkm/mks/DMa+A5k5kBm
# DATA DmTmQGYOZOZAZg5k5kBmDmTmQGYOZOZAZg5k5kBmDmTmQGYOZOZAZg5k5kBmDmTmQGYOZOZAZg5k5kBmDmTmQGZXBmRWalSq9dJp
# DATA QWbdbtAtPkMgs8yK80k5ZjXKk2KlV6s19svNylu1eQRZKay1u4s5WfQpKyu9aqPOn8uAjKnPFcpY/txoeD7lcLlSHPiNYp7+VZ99
# DATA /XkO6kU53+mWlkG9So2FKJSqFIVi6TO/XvR8Hwg2r+QXJz7cxo3j8GH1alBvL31TtbaAQ/PrVXDJvHIp36x4fq0CCJpfpYzzy0x+
# DATA qzSPeV27XGstp5VZELU8pgMBBPqlRnvNJSAziksKMqNIGZCZ4NjSFlApd+uljfO3tuRVpWI9fVXZ9y/wVWUhssmrSrX6Bb6qWrJT
# DATA 1She4KtqjKLTqSqfcwaeCCrHXZqGyknvaEHlKqVaudHJQuXmEXJLoXKhH9Y71RQqV+3UwkbZQOXatXbYtqByZXpvo3bhUDnZXZiX
# DATA ZQY9zJV5BuHp1SljuzTE/LOfmYfCvRlSZx4FuUX6W2UZ/Q3+z/r+Qa4m/k8V8iDYDPJWqK9za+rpWRro/AKJbd7r8lnwbKqSyYTD
# DATA 4hYrXF8/aTWoA+tknV4ns8M8dtdiqWo1GM7KqjX23EKcs9OiC7QOHWPOMeYcY84x5hxjzjHmHGPOMeYcY84x5hxjzjHmXjDGHOpC
# DATA NKEZ/jiAFjtVsJsGO7d763MzJxklu1xPpJfi88u4+onV8qXh794yzT7qbv+IH1UNd+dzxaXTykUQQ5UzX4w4GnFXLcblzS/k1Z2p
# DATA rD3v2gH9THB3uJQi8JhLJ0s69r15f+dnfvWaX0V0dGi3JIDWlOaLKFQTM5abZQXaYRh2EvDu9DOA5IkMQWK0l7rhgXQgIzmVJ2Jf
# DATA dIlPMGaSg4zGKcZdbdaP8WLJKll82uYJ3U5BFh+2t4Pcfi6iQgiuKUN7f+dn2xE1jeIrteINfydXxKYvbvVYf9od7N7aHtza9SuV
# DATA 4isfb71HVZKPWHKoyCBl+HA+dfsxzVkH12vFnZ+WKjs0A+uwntV2KffxVhF382P6mcFP6cbFm26mNUeyHDVgO+FYq6oD59Eux28b
# DATA qWfU4H98+S/I2OQmrlzbXVaY29HL2UJ8xa/eKOrc5FBvfrFT+DSOhvQsgwsl0urjtSWv7EbDKOkpUVS/qgsTp2XF4SIAxA+GUJkQ
# DATA HACeZ+jh9lyFyetasWNXC2o8XI9MtuxQJG9ygVNJ5PWsgp5/ZZ3JyC0PjScN53OMg2QMqUPHWjlDi1vokDVbUVc6M++iwPV56MLk
# DATA MfoZK44S9n0dpn6IBlyEZTCN+iCaU4pwShHrlSKsY4pOL8LpRZxYL2KlTumF6EjcnU7SBsC7trSmp4zsRlTiKsoYXYaOvRgrIuM+
# DATA FitmTrkel1Lden2/6bzMBSP0XmzeUAvmSrh+hR69GnBZkX6Ck+XMQzLC3ttq5D1OSd8EY6KUXkmV9CvFZVL6ZVtKv14q2lr6fnW1
# DATA lL5l0CD6HHGamNCsiqtVVk4/c7OVb3YQC2r5HLNb5aK2P1br6lc4npXq8XfWOMzakjAXtPf1AUZKNx9EvKWMYmEGoeXQrfKLypmU
# DATA CYVJA6cpW27a8TGfCZlyejcdz3golAnILevyXIGcz2vvYdzkFm+/Nb16MS+Vg48eDbRj6iYyb87+lOI903JZSUeQnkxhAp5dJMI7
# DATA 8O+J1I0yVrQlbytnGI2ZDk3oLLs/08mzGQThj8wtSoCXqjBrz0ByhvU0GG7AYg6aQbBKgyYrOmNTwRb5X8s5YZKBmfkDRkK9QsG+
# DATA LT0E2RCwY/kGz764RdbCcPMSNy85Zl6SsT/d1MRNTY6fcTxViTuM8ajgOhLInH6qcveGmYgI8IA1n0xbo9ILEha5guAUa44ZEaqc
# DATA KKcNAnFcGiE0LdYwP7mYQy9gm42N/RYerW2ACV/zQxGeC4UwC1cp2jclhip0YqY0zOii7Ek+myKae/zbNDmkMXfITC9KoHQWOQUh
# DATA kumRHmgZSM/dRfJIBzrqxZN4bxyMeKgehTCklbxvNGbpMUlidtibBIxVfjcei7KuGuvm4aaCSLYsP0mtmCMWDo07MvRtBwqDjG2C
# DATA qmMT3z1Wpw6AIoc+3G3hpwlWohfYeFF4yEEYYKk1+PbWxT7qsFW3NvLzxqOkwCAFBCKcGIIwVPwnBvTcZkE4hb/QmsSpsp6wbLPa
# DATA e6pYWuiyhU9g9dqB1N81abqNHfbDGOTW+WSJmZDlxi6oKpqKTGbhXbj31ZuRr2S29UDwVcgGyQL+AcBeRB5ryW2WbYNRk0MlGkpS
# DATA wLyD9zaeJio/VMAR5cPt/TjqsCQ1q7QBoCBZSgNUzMTYAaTWRnzSjXenLJ/Sc6z/RmgiygEukzIdZyyoZ4Sr467MwqBDNxjEHWnc
# DATA KDy+bMrK04fn4m4XPnVddlrDWsow542mLbJQrOdYf44bYdCBBeSNuQ5LZaWxi+HF/EoPJHYadMjSTqhNrkvifaDBFdxrgkHESiII
# DATA ZfJC6hkiaHtRd0dpHdHz3Wm/f6h4Kyqm7MZJuKJKugcZUiErC0qfcNCLlToidZDYCUpFPO6hHUqBoY+fR9SKYfr82dOOFuZs6Y3V
# DATA oJ3p/FybzidlhT1ldWh7z/96WNgDjAQadslGldT39bSwq6Mm/UxIqh5HkEj3/WuW13lCxbIK2efNFJtXHF+KFFPuN1bzRqHyLjQy
# DATA gqRGJGLWxH3bHRqOdCd26z3WLhGuGE1VWJ9YJk30Pvod97wRpZYzeg9IZg9hlwuNjOpNeq/MTGDTyu70GBZeBCmyQ3XT9bi/qnmK
# DATA vQw7F9WXpxbBMgfjWkwIXLGG5LygPw4LjGWIR2PU6CQ0zUwUnAMzXZVtNmTYD3AX2bkZbyvZ3BAttrXQ2dLmKaTk1JRFybWBu7DO
# DATA tmDrPW9WXoo1OwhbSvzappr9b7NvZv+eP/r72Q9MGft29v3sd0wXo09Hf3f05eyJTRg7+hpXFgFn/zcuz35LD3/DiLJvPPryhC5+
# DATA S5e/B5ls9luP7/kDM87+Se47+o0CmT0BSY1e8DX9+xsFMuP4PEGcjv4BDDTmnf1u9gP9QPf/0bHNnhVbVho5Gp4WX+clK0PexDoQ
# DATA zeFEXZwnbzEFN0GrRxyplX8AlUVmyIv3KN5nL08wTr1KFgkRzWMtyuyt+Wg4nJlt06YdxWXTzJYUzMURzcSnkiy8XF2fv112EJi7
# DATA 74UJjUBtGbC5kM4ZbSbuJdHzh2tFFv6YWuDAZhsV3rlzzW57lt55OjMwNYAXjSGkM+0zhaN1iL9xmkK550A9kQiKnXPn7gd0v2ia
# DATA 5zSnQu93MRATtn/2AS/26GJ/gWe2Yc1cbeMsNrunRTfbMCmOc+asgdNaAxprdjoj4IVwal2iAXAR4/9Gw//JRv9LHPylfi7khIU6
# DATA eyot6CLIZguJZLoZZVWyGC0wzmRZ2aPqiZp6Q0BPOe+tBw/u3s+pg6VqZZhLhveMjsl+4JUdTgZGaDglUprSWJWl9jzoPNVj7qZ4
# DATA M1MVPMprKINlDQCkLGoDc5YaAVnA2WgcduAbyRoFtjGQ42aKzsKDgTFsK/OArQJwqMQ8FOQUxz+h16R0M3aqJIcJH6VU97Qc38zx
# DATA zRzf7EL5ZpuNNRtNfE5kIF+uxX8ag//c7H2HPXPYM4c9c9gzhz1z2DOHPXPYM4c9c9gzhz1z2DOHPXPYM4c9c9gzhz1z2DOHPXPY
# DATA M4c9c9gzhz1z2DOHPXPYM4c9c9izq4M9a1aatdppsWflbr3beoawZwvrzxuhzzhzVeYxJUxoW5VS5rCYXytlc70sLCfJ9kYm4zqN
# DATA sBp25/BN5Ua1KqiueXxTRbLYioe8W+Ih7Ks0HuX5Q2ulNBqVeWzdMl5YzeKF+c2GYVBlCGk/qXQafr28WHMaFao6jZ7UOSt5Qa3V
# DATA bAdL+WnrklcSUtoFJa9k0bw2Th49dG7JKwvj64KSV1ZPnyh59NCZklcula5EIymXGxfXSMo1/wyNpNwonrmR2Mk790aSSd6JGwmS
# DATA d9ZGYifv3BtJJnknbiRI3lkbSdVvXIlGUi1XLq6RUCzO0Eiq9dqZG4mdvHNvJJnknbiRIHlnbSR28s69kWSSd+JGguSdrpHYwNZi
# DATA w6tUq/uVWq/crOznK7VB3m/WvEptv3wcQHV1IzgNDZMtXUPDZKPZomGWW7VSo3oaGmYxDLq+RcMs18JGxdAwW+12p9O2aJh+VX6+
# DATA WBqm2swrszvL2aOW3QwfkyfsZKLbTrUmr7Ev2TaRCRXz18V75rcqLC6ZNXjJrNDAVhlZNMuEqhbM14Zc49Wz7GN6Frh8s2F6N80m
# DATA 98bBILNGd1xy1TNLlucXb9Ar9Qt5vnh36kVctUNSXuRLEYkrYCEQLDUsoj5VtcsuFzSbTXhgTgbvZI/RklSx23DB97y4XWgl99PR
# DATA Oh2t09E6Ha3T0TodrdPROh2t09E6Ha3T0TodrdPROs+B1rmI5tyLWgqgiNU5mJ4KjqkZVHTlul+sNKr12s3MnEU9xoeH8ZhGHJJh
# DATA Ph3hyjUfT5YqNxUb83V1jB36AcNJr39oOFeMSKSYUL16A/v7t0uMRXwzelWQiu/gnLmcUh71p4kHwWZPvYifVVFa9fxtr1T9qXlb
# DATA KrQj81LKg/2QUZ3bFIefYY1/Z1lINsvQOmfqBGGcIExGEGbx0LFTh3HqMKdXh1mppHyRqjG6s4YchLQXFBcrOWCjDe+8sSRkro6O
# DATA 2WUADWWoZNCHDGSswsFXjwEJ6icz3XySQbbBjbAUJOhbHEG+qajvNDjB1TRBM5yDJag+I2wWLBlhUNRJ8Lb/Jnr1OCCiFZxJin3N
# DATA pKZ6fFpKJ0iGWBvoAeAVFZNg+93j46ufM5E1F6yYbpbpG8ZU20HcTiGUCMmR1G6hrmsUhcdVlzSQFDyZXjJRrx8X89qaWK+E/Jku
# DATA QE+ZeDxUhfzMQ/+Wkf6MhRia3g89E9UxYXlw8+gYeR3YBlykwYDnALw8w4Iwaq7ZpkkVq0Uz1AR7I2l6k/MOelT5yDgc74VWaCp3
# DATA u13qa1vTMXwbeI4mV+MQCk3RRAv8KH+1zDwSluVmJSaqUodiILMOpl3PCt6deMBuMer6ckqsZ9gx+k+p6JKazHXkiWCsdJFSWyaF
# DATA zA4oXtMx+1aV+NAG1MDnTSnGMU/cRGDFRMDZ/C+EzX9S0slVUYq0d0qsR568GfGIKWqJvB4Nkbghq/ZQ2xqEa9knT09e8tlSVztO
# DATA XXpuj8dFgE8WBTTPG36yTId0KQAlU3Z6S4xU5GWAvzdgz2sTYekdrOq59o5XxbQ2hsYJ5b4V+Y9xlRELDgIkIhqfwUTKXJmbm+Aw
# DATA 76fTbo1XfOvBu+/kvDv37+fUOCzthYcFpeUOiKXMi0RocQSV0EArqbJSI5WCkf2MknTeoMF23MCjCYbtNUTF+9IZyIa39bDI21Yk
# DATA VCXWKboNJdChkkfl2HGCKGGdEDS/cNiGIugwpPgpPdYc1V6qrj29zCbyrFlV1rVozmwHckzUteCsWNM62gqmyAa3OmAYij9DYKQw
# DATA +0X7ng3o8aGSxFSxLHh3NacGMefVMd2RBV43iPrT8Tqa5T0JBgtXq3iWL5AFbvfXzgZ3NvhSG1xVEueJd574jHW30ni/OvrtXKcx
# DATA Uqc458ATT6HxwIuvJkqwcS/mQTIrPq5d6PP0s+kIOMGC93PsET80iBa6ozNtQ0RmgLHYSBsbfzsTjdne2VjIPdUtkOaJr7de1obf
# DATA fRzz5oYN/YpEAbBlxqH6gpevGytxIr33ZIyPIsyNV7XFWU/2xjimMZgadm/pDR/ImN4FtXnFLR/CZEMqRYubxaZx63W887p+vwxG
# DATA 89FQhqoy4IzFw2/q3HpNbU7kGpzzMKx0qe+PqcwY+0lVbdLhO9UYkfNkMM5pqW1w7oApTnoSbkdFa0U83g2GVKc6ti1oInM7lcCf
# DATA +12iYJtuxv6iEh2HEO/mxQNteR0fkZ9H48kUiuosJW7FQRUwm3lcW1lSnvuUcdw3kXl/xIoq5gaq5OGEVdJHPHhSBvX7uqonVnyu
# DATA q4K6rirdCi79euz3fW3npXkvJl/QGdCgr2c5KdtHK4krUnvSi6f9DrdLMWeHsPyw8RxTK1FXlwIueGxfkgXcjw8HHATZ5+BZBxCH
# DATA t2TowaL/NG7xwKkk5qdDZiGqkNYBwYfxgdIr16ZzMOnp6H84Zjl7qvcei5uIs5vXW7TfmJ3OZI1TMIH2NqOXos6O78EPzEhNbVwg
# DATA oQBZ1LfzxAik+iEc7DSch0N9b0exHtO1wXWJeVdc0So9gYjnw69u3PvKs46I6fWMlKvQC/sj1Z/JgqfVF7EMPg2UcQaqMAqDRyhh
# DATA 6TFR97Bm2QkHeIE9w1JgBQpF5oOMhUcrsKdmyo6xwedm/RP1MxpsyBB/vmz7L7745IuPh1sv/dXz/h9lfdh/iA4jGk4BVR0dnvs7
# DATA sHZZq1T+Sq0bz/3rF6vV0l8V0//+quj79WLtr7ziZWTAFG2OXv9XL+Z/P/7xj+9NhRDRpg4k6vA4g0qxlfBe5DxjP9IK4t15523q
# DATA NXiZk9p33O/wEj49UKCwXhKpFLJt9/iwjf7+KdmH+nOcvMSjFzr9ftTy1OW79FXfMjYPJtOW8s/oKziSheFAf5+S6fLSSx/eu333
# DATA 7uv3sIF6a2vrJT5j85LaYNmVfdXsbNqmyWQnvNFNtnZ4NyNOhmyBwXedesXroPpeb/cjmsFs3XxJtlp3kwLyAW6++4fD9jYeynlb
# DATA NF9vbFk7ULfYKZRH6Pk0t7Z2drR/qRA+jibb/s7Nl+b3fWajxufIHqqH6A3UOx4M+c1pQGEbuZXzPlKRWf7uT3IveZ73+UROkdzw
# DATA ebtDbhA8fnXaxd5Hv1ZuVHKPyMq8H+0Ng/6Nrftvv/k3b7/zzlYumXSi+MZHW3Sdhoet3NYoGuEf9f2TL3ZU9qiNqeF4TEPPL3+p
# DATA N6omHKB9gRfLZePr6iyRPcS7mdNa+vkOxoJJrI5VqPzX0eAHX+GCOuSX4GAUXv8jOTxUiJL7QTd8m+yiPRxSwO0F5NcdrGTv4M65
# DATA a97LXnHZ5Vt82mZpGvQVFdcDGDLbKr7zb6T701Nb80F5X7yESvzSSzSFhpvyIdONtqNhMqJR+KEUOk/+d26giJEFvIKOS7AB+EOB
# DATA rYkEU6jtrfzWDn7oh8NteZASUvVLuIYnx2EB+wl4G/H2eOuj2/n/Ocj/ophvPixcv/Gf8p9c28q+EP+NA0zlfo6EvY7i3956e7iP
# DATA 0z5WT8LPbO3wM2og3uWWnknMjk6E3MKVZZtq/uQhTupSTCvezzxs6FX/rI8Dh+uFj9tk6yYykVQxgL057qA3QH9U4N0P2+qdqDoP
# DATA sb96e2cnk6cJxXQSDNuoivx4zsPpAZOd6uoOVTvP3yh31FRXYUzDsYqdvr6r4/lR8RP5Qd+IPd9yEx9K3Hq7Q8WypR4Ph/vROB4O
# DATA 1N5w+z6aznWjPbr38y925Mrrw305EmQndb4SBPku1YBPPq9VvqCbTSx2dKWxssZ6+Vz2WL/sqMZzlkzCaWg54MJfMVmXTiMa2jmQ
# DATA vmKxGPn+HI7eciS3yM7D0xIMXxjPX3hcLM5d2t1Se1bkWvq+5cn6YJhMRxiuaHZhRVMlCv/xac+HlDLpKXjH4Da9Juf5O/OJWd5a
# DATA H35iNdtPfkZP4tTqcTHTGW5XH3rOihlneYGGx3DYUQdQTXudDrZRyLilQJMN6t74nB/KHusQlD38NEq+VK1t0Hxft6KxrAn/BGtL
# DATA cGx4A8Xxei1uP8LpGvxDlY8eHB/y9Ckn8+U210ecZEDBoVMWmB6Z/gUVJHZgUd+raHmwZTCnZXqfWiS6KfQzuKT0zB8+aJYMxXQx
# DATA 6QXYfyXN1fR+uxTZYcgXxZGlTJfCgxC2SzA+fI2FBePxIQvbRY93t+jFw6A9xYFyM5Kj86apakffnGYgldpDZcVwr2pu2fGue1t2
# DATA TTOPaJ95jO4kTgoghG3rcHK48v7DD++9/947f+v9Ur7duff67Qf6y+v/0513cl4xBtLDhMmpo5+7HQ4tfQV1TwcSeWpuYTDI1ka5
# DATA pgZKtMPCp1Rw26rKXOOmmb5kYiecM1rx1HYtK7FABbb9UeY2/LfV4VqC7lKewqe8uHfx0eR6Ic31XRz2gnVZwF8VGpB64ePcYtD5
# DATA vKoSHLrur27gafON32bMaXk5TbPznXE82r0Ni2tZuIleoiH7dHcY03sO8pj5RgDJJBIKlVweJbfFPZopyJ2lASKWVEXwpLZ5dSi6
# DATA 1eA7zBQ94ONnfFEGdjbYT3JwFkym4/ChbKHcfTCeqoPX+qNYn7vlYk7WTfn6TrYgrRajClUbUfBTjbazt282XOkw53rAlS10s26S
# DATA LTEvYp/YxO4lxb5QFv18fbSqHxtlkunBZBK0e3ZcP1kstWX/bZrn/tpMVyfzsgb25vn9cedzP1cVy4BtaNidw8m2+qbs5BsnyFtr
# DATA kimRWshelgNIX2J+7WLLR3+ue6Bom4xdjMaaIhoPpHxoGGuH2eLxJJt2radfe/3n733wzjvHlhw9SbOkZU+m5VXVxfUGBBx21AwA
# DATA I9G2qsY8KULPrWfYhdvjPfbq3+VfVNHJbTjL9zBQv9McIK+MbkqT3nthVYxVz7AJv/QJug22mHqQ/8GjiYpEpsPmcxvb6WQG9xVU
# DATA fHKefOMJhrJmHwPD6b3O/0CI1QT0EzXiX3/tVY+nnQmjQVVXazusC977GLQDj9E9HnYvDeGlbHs0PgUjMmrmDJH77Nx/HbOwrfdi
# DATA 7ONOa2Tb+NBbfL0bjQdhZwtlRBXt4UOYAw/Jftv1th4+RIk9fLglkZbiu6KuxDFOsQ/Ci3D7beb/K9VL9Ouc/69Y9H3n/7uM/37y
# DATA o+vTZHy9FQ2vk+ngjQ4nvXhYfunHP/4xC3cIrxaLL7IwhjUGrPhiuSIehRp6qzdw3dNmlMezrX6fuoU1XkEsU9Qq+hv2NOnPvSCB
# DATA b1B/jaAPNracgKf3J8oKovnam06ivvnGcwjzLemv9kJSfhiHZDC2/ZHz/slJbywwPHOB2lvGecmxn477FHnpRHUS6BrPA6mP4XUU
# DATA TybyU8l2GT3TgVSNEJTft+2+DtY1TX+81iEXkSkYNtqxojIOPw3VUiDyRiagCZebfu8Ho71x0Al/DuED/eLFuJghirJJRi5sKNum
# DATA aVKSeo6kp12SEH2bepRlfFCk+jkZ/C3HDU94+A7LecOTUGwQ3eINVVs7OjyZZIzYbao8ANjwsyszGXnHBAdjJnouxUHrma78VIiS
# DATA h8nhAPtlti27kpO5Nfs/Z994sz/Mnsz+Mvv26Kujf579lj5/M/uzd/R39OGPsz95R/8w++boS7r2B+/oq9m3sz/TLT/M/kS344ev
# DATA Zt8dfX30X+knfvpP+HrDwzwClr3EQA2PKjpy7rEwgFG/LV8SZQPyfPZhbFt+vHS6q/0l3VU+kZBMD8nnznQwSvRv4RDrnA+DpB1F
# DATA Yp9gyxnG2t2SnqyJT6aT48kxqzupCe/gEbqPkZnlFtJpLpkWFPvdTIqW2A9zU0y8hKaWiFa2wLE0f4AZ5C7PHldNPRFSu0c1YFtN
# DATA QhHNYby9I9ViZ/U8Fbm49OdufwolmoXXYJvy/FvSu2IsLzCITItWSTnbPh+6hzP0R2Rc0AwtmxIz5X/Y7Vgz+kx+qmn9vdfsaf1r
# DATA b997/c6D9+/9bTbKC9PsTDrst2WfW2qDq2cZE7/k2YVnJLFoeQWuwAlnys5C2U2H3Ab5R9XAZW1ZOaiMWxzeKaXIBhdUeYXDe/uV
# DATA G6nz7JPMt/wnnxdzNf8L6/edVz4u7FxTFz75vJSrlTEPsl9tdQv/ffYdNf//QY38V+ggfk8t/s/UBXzvzf6de4LZX6hL+IF+/IFu
# DATA RG/wJEfX6MqXdO2JN/sWd3xNn781bmzuCsVR2IccyrbOBBqozI7Ihxg+dOuFy8zKSjWlm/NdqoA/2sKO0eTG9evoe1S+mgDQ1K8H
# DATA o+g6vWvrk+X5XKwWF7Lhf539Hl0f9XJP0PlRhyjJo5RSnnCXSen/Fr+hQ/xHzow/I7/o6+z72ffUJX5jfN00TWU/cMZbmtvK+LN9
# DATA 7+Vd5YPm23fw/f9n792b2zqufNHzNz/FtpM7G5AA8KmHocAOJdE2x3rwkpQ9GYpBgcQmiRgEEGxAEofGlBNPJjk3rqQylbp1a6pm
# DATA 5qTu/QCKEk0UJ3a+gvUVzie5vR7dvfqxAVCxM+femZwzFrF3736uXr16PX5rZdb6QG9ewOq8gIah/WfQzafzdt+yeDoLXv785Q+B
# DATA rZvFYx2B0GCj9oU02NhRqd8bIUYP/htcztU46QUTgWPxMWvo7R6nyr3r9X1ZnZ6tM7rAS11tbClfeSF/L672GuvH35J7313cv1wu
# DATA qc24aPderfn3VfX0UnnxrZSVvYF6nCoEN74egDodozJZze55WoOLfa2WTsgD2L7CT/ZW9jUlqVkrzxi6P966s7WJeDDyo2ppJ8Hv
# DATA YDO//MWXf6xYDqB3O+78p6rwU6hIFVOc4ctnwAOYP6jK9Vz/4eWnisK+APIEylW/fy5mlYAMYzuZxrq8DztZj1tOIXzZ6TGhTp+E
# DATA GXsBJ+QPamupJU9wUL9jYUf1+OWnSsqRPWZFFBsaANlQcjt6G2NzNKyLcboLbX2zrNOHy0MBrksqwBmcGEvDL7RnqSKwGZEweQXg
# DATA K8NggZYVWcJzNH+oYvhvoxFy6CP9kgvn4aH0KxrGy08iq/b5y0/UnCAZw7H0W6StT2nfxs8vPJ1uOO8UGasJe04TCVUHJPvy04RK
# DATA wENDCbzc2O3YaqtbamnU/zDruetbbMBW7OJhbfpvxRVklb5ITz3/BDi7Gtn61mbVbsY5CIJHVErXt7aaW/e3dxurS8tLD3vbG3fv
# DATA rX+w/v5Gc2v93sad5oPtOw1OY4PS8ePWo6y+CrgPvdTZhan9UnWmuXv/vY17aKzAQZAovnlvd2P73vqd5l9/sNvc2bi1vbGLRfj+
# DATA W8OizZPsSWkVpHe3/oe93e0HO7vNre37f/OdxvLD3t317b+9uX6veWfjnfVb32ne2bz3XnPj3vrNOxu3G4g1i4YaWi24ufpSWGyF
# DATA UFfPGmS43zC0rRbQ8PAGlSFLFerX1StXVq8ES/RvxDstsyHSfPlTojBFwaoueEnfu4tiG9C9J4dgVOfNMwqWCPcMMYGwuDJFGlQU
# DATA BQei6jIICZ8pwvlc9fs58Jw/vvw5C4P85qnWtUQEP+6vMPGVrIW+7ooa55PQWG4KT3MRwNXY23fkczB9x83eaMI+NPB00wzZtnt7
# DATA 6qt9BLPD7wpZvnZrbbKxrSRsa4MsG+bqjvMoGw476k6fplYXQiiSqPrQlts+eBZ3DimwAPErjM+s5qHJQQYOxKQFQSEF1MENf9bA
# DATA 6TWcuXvUzl2wohmBlCqAE1l9k7o3Hu43atfMj9fCssHJ9TtksupcUpSjeM5zIvlffPlL5KzwCHgtsOLfgipCbQUlgEClVV365c8c
# DATA Vu0cx7gI1Ad8yvOXh/PAI97JRmBCzyOTkRMtMSXyZtIVhudygkLj5yjX/B46B9KDd6h8zgOCf9Rv9gMAMRP2kdrwSr5QBxx8pKqD
# DATA 0wom7Lldkvi8s1tHcd/mmXk+Cj5TffkZnRvciWBYdAL7C8CiuO5EGShnObio9UDj1QHUXVNQ8bHgEm+IumE0iqU439hLb6/vrt9c
# DATA 39mA0yjdL9f0t9IoU3ovO0OdXSUJtI9ee8a6yiuuX0UPWrVWQKZ/wJUD1o3M8DkJICCjwUMrS9OCKslSsc7fJU7HrWzF/dB/muuy
# DATA uXjgLVIwSOAlsP7IU5xtCk+M3xWuiLcL8DFXQU8gECeTu2Gb3ElUuU6OEwLaOc+rgWxO1iitjc1gacuK27qnhie2L4yFFEpKmkbL
# DATA PoyqJMrPv2fLtQ4heQYGVpzewh1TOCQ0HnY7CP+jZh//1EtDAVjwBDuse089W6eP9MFU9tSY+BmpMSexxsC4Caq4kj9t6NOVlmtd
# DATA umLD/U/3xz202A5B/SaHC9E/TBOgqxLDUc9xMOnm1jpVABfRd7r9g1Z3c+vRVf3Q67UanKFh9bmeMZbuzWPdpXDimcIBqpwDelnJ
# DATA CEkJymWcDk1eUrGMFxgoUhv3lNBduqQrItsA+HjBkcb7BxXGWFzyLq4JFQnFyiC7i+OHFTLJH5BiTN0TPkOl+Yvo8YAv6BS4oeWo
# DATA Z8hiP8XrneQQCeknngutmjgQnG2vZyR2SPAMvPoJDR1UU/ELkF+LTocC7ibOAd0tyWm526/MaN3OqnJUwEzbc7gLioOrlnz5Szp5
# DATA n2HXf4Ivfs9j/R2v6u9xJfD+cgtuGGZc9zZ2P7i//Z4nL8WmWKfr6PN4+XeOzpUlLl4G31kSHA9JhG7KE88T7FkozvG4ClqyMkto
# DATA MIGIrHLwBQnohR+hf2x9IfAaOp843NtoBSOidujViqWJ9YV8gNf+nxK8h9P19Lkx5ErXT0dlY25RKEl9jHfeF8l7G99pvL9+58GG
# DATA 1pOoB56nDt4ETP5reSkgfSXE0GN+XbgYRJ2NVA1ThhHt+edoZPstCltfkFbiB3hRF5cr1s2SNgcuXr9P57iUoKurHg2xO8dtzL2v
# DATA 2J5OnWDvmqr+/D/42ofaUppasV741BuA+vpH5uKtPepVz6ThVMdUWIPqwlS/aMd7my/frmu7uMmCkAvT+DtkcT/WOqKAjxE/hjF9
# DATA QUNXg/p55FZrty1Yypr5SWvlylU5mnbnGKIZG9pDoMZFytbLVtiF0RKWDg/idkDYZIcn496HsMlQjO62Tg/arbq26GEuBhF3UK4k
# DATA B6mvT6ce1ShGuYT1OePi9yfZE/rL2GooErUJA1FHqvXc5ct7vz8KvXrZatalZCXE8gYkt6LOFpyaYSRgD8YzegAma/hA/YQTbGAt
# DATA iTvvrquZ23lwd8dyXdAyDhwr9xwRIqRBo5rLtjPYzbkUIEg01kiO1hMk9Ge0R4mg1EYwhzWZYmG4i3IcEA1BPsQO+ZQvp0mSXqYe
# DATA XkaHf6+Xek0eIRpBk5bGznuFTpEeGLtTio6bvUzoIK4FKXO/GPYfoygY9F16MZRJbYKO0FLqLjSVqHVoVY/Q97WcJCVvdcrgvtd/
# DATA XGwo0WYAFOOh21GJpnDlNJP6QsgweFyw2vjlj+AE+URxrT8KdotJGRs4g4sxOwRagWOkqF8wWaunAbMAAtd2juhY/tnvJUto1EtQ
# DATA 9E+jwiL1ihgdTiMK2Hpsmisw6JU67623eI3isGvgdsFewqPMf6hdvXPzhGUbp6CRVgzJotqJqFZKHdQP7GKqFWDo8qGNrF2nEnQ+
# DATA AJWWv6Mf9D7sQbS+gX3lL1IvuIjH/a2GT2KCvFDVrhfDXQF4pFeAznJfaYKTpk862l/hPJbj04Mj4xh9+ATvhmIoxcO/h3An8Io7
# DATA QPOQusutz4dUJ4evQu6IYalDDLOD3BvQGjCeBiva08uLCHPpfrkcr1IM16OQsr2vRb/Eo0ArCqAHezJkhKcN6Oyoo3o2RBdernqf
# DATA oj+hVWT72l3DBs9xl3gM3C1nJcw3RVQ55VvBEnudIxIJxETM86U/G6Dj2OMsIikZ4jAtDV5CqJE9SjpCo6fyOIasne473FV/QHQE
# DATA xIGqoO0+5Q/0ZQh32BjHiyRQHfIHHu3Ot6H+Hz5QmSX/g+Jcv1FCsboqv/xHy8VIVamYOd6VlXSmrqMgmgZ8HHmg4ZAkOrtXrIFz
# DATA CromEOb2eFC6QWSSpbcO8n4X8qmJCeIvTb2L8GBhrkNCSeT97iPMFJQ3h1m3Neo8ypqjvoyTAkHAKYsm1TDUyhHpq0ZamSLP/5QF
# DATA YusASEL8M7Cw4syiIgOs93gZ//I3cO7QreUpzvczYUbUg9WbBplVeBzO7jAeXT9XdavbOt7xfwDstLjDrpjuztUCU0AvG4+GLQCS
# DATA IErQGgkl1xosGUARgvm3thlAEzzuQYgv5VHqts6yYZ5AJtekdTQCHPN+DxPIop/oDQZroSB0QlsxDRlLTczBxvI3fWLq72pnrdOu
# DATA PErtC3pOYSHVwu8K36vX+yERW2SdxcTo1f2NULjEEd/TqH6VW3P3pVgIew0UlIW6RFyhGbUHHoK8+hgKojrqhW8r/nTdjd/Gcdn7
# DATA KGy481SjJ6X15HxiNSHa5nB/Z5rJwe0Feqf6M8uvCyXbpyjRvsDdCVKtcXPXOj+UNmCb/IgdRf4IaoZnxsjDBopnBfyWLG10ff8t
# DATA 6txIbYm8+LmjiHA9YexixeyiDFqkd15wj2SpLH5FEYcnlZt2ci44Nwc+32JHOHYy+UbCqLaEy8RAQ51eFZ1dzfQytpe6zz8iEKV+
# DATA t21Qm5CcFvwzdZYTdvSSAkI9qh3+ARTKL3+oO1AN7pYUfa/lCd0qu1Db/cszioX05EXEzb3UzDnY0yzn5FFRa04pkDVBNrSNuV4R
# DATA FnXAyCPoH7G6Ov9sOMdO8VxoVYPgpVom8npgmzZe9IXshyQneCzFJqskdJRroaRVnyM6UZOxEbfR3wRhLBwxr1hZOsNRo3DKjJey
# DATA RqI2e8tt2R+ELh+VZuTL+LVXl8CbCrVEb/z5usglOBzkHDdfdy1Nz1G7gfmX1NmAON5ZSQdpiEDOrsUaYBOSUR/rtQPVP1yHpLXp
# DATA HE+wIxbmKkkTwBS0emeCkwLFCnRSv1Qj/jWaPsho9FS7qSah+PQs1EbphKAu8ZrNPcclAKM+yUqryQUC+AtvAnJ32G+jpOO+jhOP
# DATA LYMzpbd22OWoMmXLDl9cg3WHKVhSx/rgJxkBbROM9vhU6oTkTCJrFV1zjfG64CzWOX+P2ecHAA5bauZOlKhp65GdHHZOW+hDXSxg
# DATA ie5xce+GqCthS+J0+n2FWQdsw1YvGbNyRh+3yHRdLwHN0GWfKXePv9xufBRtRnomB1ccMQVk50Yu8T/27vWaIyPHdc8PRfSQ2CEG
# DATA AGAV/e/chkg3bdvXWvB7929vNHd213c3TDzM5sYO7lhmoggPBCcsd8aOC5XsRcx1xvJQ3iY3FXBqtcQB59PmUKQHxz5tbFS++VLE
# DATA iXG4zGknB7BqNyqMVH153MDI35sLicc3OFYJJtKzx3CvNCiMicaTdpBw6kitHx18A2fgr5Kl/rVr1+yN2MyyDBDfzghFgpGDs0ed
# DATA /jhPNu+uv7NRScY5JUYAf8DHmUgX3Rux7k9tlgGgYYoaCeku+f64P2ol31MkAQc7LuRjjAsfZmpqxxlGn3cQtQiyd7X5FothGeOB
# DATA DTfnYERiARVv56E74b67R/X9zC0ptYPuZOJNev4boD5I8Su1mNyzogXCcpXgzmZ8aLutXpOAJUGv3GRpvkRDq9AsQ8z/4UkH08AL
# DATA V07GHGGG0G4ASWvFAf8QKsomVYkvpFqBbg8214T2oDIhr2obAhUIVvO4AzhtuKaPW8O21SeA7bdYJUxqdQw24eFMKxcIHv+ELhhS
# DATA 4fMHso5SpNhTbeRNUEp7ri6fn5BnjKclQj8Rqx7/WYFPoWfx5cnWSFgOhFwMKU7xYUr2DEw4/whgsT56+M0INJz0nnecS0i1CP16
# DATA 8eXvyIoNSiglUaMh6ZPIVPCFBS7eGEESG9ojCkzGfO9mqfhh4ej5vTv+mJf65dJb9Yc1+rN8vlyhYD/6ep5Ba/dPckb6AZov4kMl
# DATA M1M4Pk1bTTtQl9yCsQZfsL+he0SEk+J/94qz41dTntegSGYeOVOu029E+mbsEnRaIwM+e8wkiucqabcEHg3qHj8oISiY45ZeU0cS
# DATA xEHtLe0nl5K18l59zRPToOJgVmBP0Jup4/sVe0XANfspkjAvN8cbmZGB3ui3pE3igYPvxzQL5A3S2wOn+HfDMRRJ/Yg2k+OF/FtW
# DATA 7L+ggHTS+GrKsljQubt95BsurI7ApveBS4aRb3SWHb8oP1+XX1SCFqw1yadTUUj4rGDuAdlD5mROnYxNpN65rp29M78VdpacsgNs
# DATA ULBrcwf4PesPYVw1nW547aPhT02NU8jcXP1P/Y3rz5ydlAsMUvY1WAq/Kh8dkxZULMb8bfG3xu0IpkE/MzMgCoVDEn7IAZXGWrqA
# DATA X4rj3UCx2v+IOsQfUGymx58CA85zE0/ocy7KrQD9xQQdzvaDJzskXgFUsbt5nJdk+2ZJjJzWlExEBY2Aht7dVpPa6enZ8neLfGcq
# DATA Vc9NLwtmOZjPf1XzQ1NgvF//gIGFvw4iOb5AlvQJ/veHXz5jGeeiczkYoFfFHiU7Yd/0RsP2HB33Aps3U4QTyQ70RxVa8uPfhrAF
# DATA xRVSG38TzM3/UEP6NQZXPn35s5f/nZm3nh8d0hDVuv2J4lpUBSw1gOv0D5FiP1E1PQ/FqM9MzAsDvDQKosbYxX5riwMGBbgsCwqr
# DATA K1r/TFWh2nlt6Y2relYOT4husB3yryO720NEVnuIXisIp7ofzso/OSMuIIqoNvsFnnzojIgPxBiK9PbsYjFFOW9034WXKPaOdOLq
# DATA oq4b+1FYAlJGouZ+RXI+dkmbobP8FxGl64vYel4+Zzr7ONBjBqxLqzKNbktnBuCx03Nn+NixSnA7yrMNcPLdQjTJctlY/1E+A1EM
# DATA nKZrAHr0YXaWl/YucT3cxL78pJY9GYEqeD77svblk+p3z3phLtJQez1wN5vbuD7HwRGqjuOBdqanWu99TqYRdEMl6x94hJEyvx7x
# DATA dQs6bzyUNcuHVO84EY79Oa0pPpDaudGpmijsxr9kA4XSX+XY2WJcjVz/WrsvqDR9qlFKCYPanVXtr0xyOhYnpeUUD3wasXW7nwv8
# DATA +SKWH1xQA7ZbaONFrJboIk9xgTGdxVWSVl/p4GI9Y2iwzkpabY701IpTvrv7qNHy17sT7A5QMhQEtVgf8KL5cjzOvq59ofgHu2IC
# DATA 9lytnWUD+IMVVcJT0ApUcLKnFc3lOVoctMOvNYKHRa44Bf4BP9dO8p+jWQ0Od0SmSCBWSs3Zb8AZB8NFbYj4y0/00S4xEoQwGHGC
# DATA iUttevM39Kzs2Q2+j2O3oBXxrcXFg6AYNwBFiip/NGaJotPeEbeLaCU7OspQQag6X9Kaw1nsap4RmYqnjalY3wM/fq/Hg3Ke8WEt
# DATA XH17t3haNFwErYa1Nd2jAdJzJ846DEGiQkEMklMvjLUUid53GToX9xABnOmkItS7Tt9abWq8FmDUzCiUNpUEXIVUhGk82LTRwCtK
# DATA IfO+wLUDVSR/pIgUIDYb7cSRahxyEwP1EDDC4b7TDMulr6gv1TBT9N8BARSI11tRzp6hI0p5Mb6Ni7G3tF8bGrQifFJdNvhFdV1G
# DATA LodoC9GQ1K/R8ZCAxPXf32c49HYHH6s1hWQAgAmuZJQn6CjXarfxiRLIsqPOh2nUOvnlvxXuXNjsP1HUD4LpjzFWS63PZxQFqjVU
# DATA Ce2gF7BRcItgABqUQzCtj9GD8mfyzvSJWBhehz2eQIjkwr/8ArVBf1BKD8adLiTSQCOCsPnsnnRyZiGAEwImhD7C1YGLEyYHMC4e
# DATA 8Ho46HfJxA0nppYVRH1DyIea9YA+CJiYbVCQV6CnegQQnF0I3lEV9jDxgYkfA7hidSDWwhFKiH8Y5/mlS7GAR1/6sgko4AwV16U6
# DATA X94MKGEK+v30m9/UscmGROUpE+O68vww2g7olDBLyS6GFeNNfj/WZ04FosoSzJWsh51M6TM3bhYV43RSCHU4iQW6d7HvFtyAeiEn
# DATA h50OQ+U15yo8eqOMoXiipqxleEY4hf8XOyHM2hXOuTE5DpE76pKb93Z21+/d2mjufmdrA5YVuJnaIcjICKe3T2D7hydZe9zNhunE
# DATA 1xrS/0oH/X53BukxFyZJ2JlPzZ8bjaSoCsODygUdEDOv5oN1o9CS+iU2Ie1CaksTftk5bHmeQI/wFR67RsixsbVPyYD3O8Spe67E
# DATA 0hccHux4T00/fAnWFrfF5SS9EdpGQq2rEzxKZjLjTPus2Ixq/NeNNdh10Qr5QV1kvkGZMsJdPBrumiPbIWKrPxPyJXzhaMvgwdyq
# DATA stmC5xcxwfN5HJMGzcyfcYz+DOF6Cuuexf5nMHK6ih12W3QXc1qcyhrUjJrvJEPHPLH8IraHXkMgnLjYMn2Onjk3Fg1mKKIoQtu8
# DATA Ne3+BtYmAlxxQxP4H/lWjMbBz7XUA5Y/Aua7IMV7VH/uTmM9QX4TO/wnbiCFeznGW67EMjXxU8DoGtqBIzTvNUgbXkmkbrSxh5d5
# DATA Uv2V981Lq0JsyAIi81RE7hY+yAhvB+jqgeFRfrkLxR6oUiwbFBbcIkZPSCdW31lQl7/lC77YMtK9d++0vZ9pfseo3+uTqvl7bVJd
# DATA Mz9W1Yvrb7QO9p0n+u9l8pMzjcXZDKF6TIX5DAMjniYXOx+eI/t/So4RPwY8FO0KYPHUPw0iJPYKFgAEYTssGTpxbjwl6skyRO8Y
# DATA 9X/d9xtFWYI8N1njxDToZnoxAZ3gBGX+Vh+TZg0VU1aVRRmiwMGrrvUsOtpXPaFRQbd410Ip/rPintU71vMquhUm2hdrphYfNeEa
# DATA StdAouDPIKij0BIigHjxohnzxZdum4T+eH2yS39cnfwtO+g/1LHN2C245HoA4CYZT6jPjoSz6rAsP2Daj/qKB3sVPIVvKf41aN7G
# DATA tAawyrbjHiSSe6Q7YEdfwIli9BnoCBYz5NTVeaDuzr/G40EfH7ivWP9qMamrVRngE0IJFa6w7T74ysjcSnlEIe1OfBBAmFucj0ec
# DATA ZiTmMAiOhJYk4Zfn7YTAJBjBad7lPuTanJ54hZEyfwLnHbCyFR65cS12aHKETs4KByqJkjSU/aJPAl9p19hgZuQwAKhkJbbXiqvM
# DATA LnwZAWCdZ4K+oAAadOpiYekzqdmeYraWTup7l6hjlusqmeGSHSxzXbQrheGXwm89iD4y2VeLDQk2fiLEAIIdwVXMCMBxsYG0P4Nn
# DATA GSFPB3aRZDM/2f5hUvUZ/BvOG/CMzuEpC8D+Ys+guGUSThAiQtSbgO7TzqhoS7L5o+mCDE3fxa+6JeaJtcA6vCgLbXCOBK4FBFSf
# DATA O242TjpkqQ6iNcMgD+qUsPTjA2vpp5/zs6ZZ5v1nhnsR1FwhdTioOtYtHSfKdUifbUMv9B+XGXhC13FbwhKXx6JMtLmOeSVic+Qf
# DATA FPuYSiWmN7qFU+RpX+teT1s9JYG3E1B7iLxx7LRPjYDrIiQzh3+1G7l0DY9J7nN6DF4ImVxTDf9SAgQkb7+IE5sQtOnRRTDM/4I7
# DATA lzXuGrCMhW7XFmsPKE2dBbZWwUTJ9fwZetkShhp5Gk9hmdNnjXaVuZ9ABaEznhBMYtJ7kINbutz5bmbekew42+47gq+u5QLe6QCU
# DATA jA72jAsBlzhfgzebTmKdiNmYadkcHRF8tv81GTgigPmK7+BemsQ4n3YA0JjwGVSfNSGQq0nsSQdylTjYBZjVhULvXaQx+seBGetZ
# DATA +HBow2wI3Z6Ln8KbwY/aI5mbekMB+FyNjTEtgkgKtzyVmSXB6lJW7t634ElaVp8/aDOIpjMhdDgrkZhNH4DKRwiyQ5+FEiRAB77O
# DATA DgdBpnOwzgCRSN2oXMnE5aPBoCPDnbo99bJK1+P9IuEqJMT5Qkf/s4aNFtMMhY2ycruF9NDNwFLcf9yDlI291iA/6Y9C47fEfE4f
# DATA 9bvjU33cWHeq0dkAVEzpQafXRnMZdbou8w2CoZ/WqZ64Q2Oh7ZVC14nf2k9BInwlXVzietrWXfZjHHCxHNJk3SNRqZGjPyYu24iG
# DATA wXvXRD9InYY3D6OxO7ksuLRBE/1zNeV+R2K4gvSrLI4sjUlKv/Qx2BxTFlAdBKV9KYdZN2vlGeesri/MdLz0wGXfTNaWAk2juVv3
# DATA FOEOO4fGIVTt4f6jjPJIKsImxT13wXcDnZ555o2JjVzDnyZ6jdssF/dKx5tRhJmJLeMPnegyV/cFn11OSkuVcnIpKa0lVb74qefl
# DATA YKLRllKSwZUzYzj9sM1gCCl7ulTsYIxjivaTCTyNFlxXJQfbedQ6RkRSrqM2FODO9dQTbjWGMng0UTIr9Xk9BFLmyoKuWmqYvY4L
# DATA hYipaQmtz1zXZVVXWVVRLT0KHpffwhdv1Vun7atrH7WGp1fX1EM8J449UCY7Oxp51IDkW31RRWCtBi/99R8PCIi4ZCt3s+Ha5zL1
# DATA Xyk9Pjkc1jp9m0dqkby6zK+Q1vjYaDKAuvXmNOKUadoOFFEqGj7BxnwkLCQuLobpdujCtuD5zJxbjzPjg4Z/VAfD/pMz72eVLvVD
# DATA 6aAm3NtCVzfr4UZOb5OAGi2a2NxeNeBggdGo8zlixB1whGe7gymDdUddN9Dw7SK2TvPvCMZHUCFgKbaSEqvLtd5ck5GRouAV/uua
# DATA xWSxSB9iHatEexst6TUF55SSaJxeOn2byE0jr9Q0YsjQAX/QHZQyu/Ak8jZp5eCg55+AuQ9pQJKSjZ3m33w8CaCDvFEqO0mnmwKO
# DATA Njxp3Xplpo6mzedd/J1pXx/VFv3DSNyiA4wkYsVe0UiAMnKRUO7pDvBGiWB6YubZKnJNTyLv5BTGIRv4SBh+yOAY1q//SdXSK8+S
# DATA n7FKbFGqIvAKd1CFYS9SudAOJSnM9wP0x67FdVmXMYCJq1MwMbEPTanUCCaWmw86vR7Yo6MkxazdTqvD2PmAn+PkKhgkx3ntxfAb
# DATA dM/25xmteTNfXKxcYz8WXhUsjIeHzzTYsXxTCK1cKo7tle4h+mlZH4E8DHVdIczwoGKn153ZJ3puQx9o7PKIn4RaPGy5HnFYn4tg
# DATA ClstR6jo4pQ0fctQ//woqzkp54h82YhfOxkThUazDZ7g3UhGPM4K6LvaWg9a+pAK34n75bK0JKUINdYauSPUtB4nd+LA415H2npb
# DATA 9t1DI/XZspGQpkRTho4Q96gjnsDMW1KfMM+ZCururGwSaaiznCWsOnd9Egqlc8RXzEWusQ44E3shuvT6gr3v4jaWa9AfHmOiEktf
# DATA NbqFuaAu00nd1N2JXNT1y3Lo9u5vkQttDwr5rFi0shNFQL0Ku8nrSzkwP2diSuEwKoEUEgpTqYOOQhlxGATlObpUPlVyHykhXAGx
# DATA FA6qEkg2obDmtud6J2DM/mfYIspSRVGvNEMeXRhPg1kaFf43wOnSNfg+r/r5mzyWMEhq2OqoFXlAzb5PrSKWMru+ungy0kdbZ7OH
# DATA rG3/nRyN63FX16f4HU2B+rDCzkloXNJviVI8dwMNYSwNwMbLyLexGAQmM10Va6iJqaSmWmNixpHFr9w0AotlvzW6YGCqskrdRVtS
# DATA CZ0nDt71xeB9CzHlWzpsMq41jaIWsAc8wRZ8DagEqefAcSH0BepcgOUR9bMweEHdbslz7wm8HGbC6oN7ThDD+vJnEMmmk8lbjFl6
# DATA I1CYrMGHia0ITcFzLKlfCJNUmtIxucvX6aeJKIwA00Cg3jpSjpLakblgnKvz6uAsyVrDbgdlLObFOZ3RWastqusj2uNA3eFbI0Zw
# DATA 7KjKO6eZ+uoUpOP8pNXuP3bxZmshzILrN7r4H+k1ujjDZ9T0+X9Jl9E5aM4MgJ1G7SJ4PqOLMY9RF5ZUQpOwC6m7G2o6QNitqx6B
# DATA 3XXhDWJuWvUAusFeK+RGYp/kfk/dwbp+hocYaTjaAv2h2x9bX3GPaPnD+hNiwIjiDQe1B6lETisi14GOSzFMGeJROCD3342foAiq
# DATA /sLJ1fZzenYxqjDje2WkF2boEUO3KzBEEkMJ38UpAA/6QHSdYoOncIaESEKyqHxsC9sKYrX+JYEj+HiHQ1AzwGIAMVczQENx3ZCi
# DATA qE5EOl8ITJxi+JQpQBBuBOBzdwC+7FePwkM44l3UEwI59NQSHp6IuLDbG1zYVCzRm99YtIzXXMnutCKltICtoJpisrLtq5/4OYbR
# DATA ZDyjLuHO0xhNr5Q/ZEruEM+jXDvxTWFpNxD8i/LGqfPvd+rp73X83Bckg3lAmvjIIuU6ST98j+FeO3tSMZJghqbBlkGongmbE8uG
# DATA 82Zy/RLkwMH/THEMt7BR6PL94uVPdA7YX9NY1QM3fS264IDxJoKSo3Nn1N1eVhKdjqKehCkzOEMdTAKUPCWLylL/6tLSpHDgHmqH
# DATA 6pNWiSKKtzclEtS7kpA3RSNwwC9H/IijOTUqOj1VcaoJGfGCS270G6om6TShyXS2a8oRu55whZNprhRSEm3qc8kC0tG5JDKBIn66
# DATA EncbTqqMmTxPO3DFzBroRSksAXXLFISRoh5z5AN7qYmf47+IFJxosQJvSivLbxiWrG5nIM3nCfCaBNJ7nelbKaGRt4agbMScqYTm
# DATA jpWKumD2a8kGJhADYUF9liPoO3qCddsMaT0AwA5shCUK9Oge1eIw66G8Ncu7Xe6FuBzKCNpfyY3Lv235sqpG/C8HJUKo//n9840s
# DATA 9ZX5J8W9/kWIMaf/2sB/FLU5adOdxFdyh8WrdfedYASgFNP38N7IAxESYouEKUCNBsEYuMMilVa7k+PttySw7YVu0zAUxrTX0i4Q
# DATA s0SzN/aCuHlBxHRFbAgsT842IRiVv+cGeiHLg+FJ1CgrV7hMcMT/c5ghHCFOPS90DhXj+UePfAdS2wuDUqfiD21i+yJ5+WdG64Jd
# DATA bcJeKvEPPgH6ww8JtNpVFs5vPqlxFaDhswhOUY0gl3TUgaYD3IN0MS3w5RdZ7xOcOYJVelGY5KtQYqpW7TFXgIAKD/aNmZsfsFw6
# DATA 57zQYdCkM9OHtqr4DcPWKunJWEwGYgr9TOPIfR2VJT0WQNQUuFL2FX3Tk5U7U4zQvA7Y7PNEqABnT3FElUK4GnFI3vlyOfN4C+Ay
# DATA 9FY0ryU6blynpBVB4WBl1ZBywtZ1I5DPJbQxXDo/xv38UxE4wwkgPG0o6iadHlMLzfc2vhPZBv93vOHnpGqG3LbUpLpGynoczcA5
# DATA QgWdthgWQIpBgmsHciBTJvknEw+ta7biwQR4bsqMeeu4AtQT43RnL4Pklkx/76WbbSWEuRU79++62jJUxz5K/aNhSyAF7O1PpmS/
# DATA rrtnPNzsO1v9IYXdDNQfFoAJ3d+37m8jRPSK+l/q+rliBXwSqi70crXPTo2zVPxIZEdWx0Wq4oIbEMJImhpPxChAiRQ3/6zzk0HZ
# DATA L3QKCn8TRkcp9jfxkNjDeKm5IA0LwdOZGaXepYPEYePDGIO6innD8LUYvA/h53npcL6ZLM+euLrL/MpxkC/0x3D9MCbFwGxT4dhK
# DATA MXZK8F4BucHjQFwuTXEALb8q8JbHiyMghmHvYl9MQzUM3JVeFakyioP2NeFU/kf5/74q7KjJ1OIKuGHObdLHfgYeBsZM+Isvf1lJ
# DATA GGMtqvZ04J2+BuhA9l3Gje46bRXh79krV994VhbsrxLWPiden3ABN67rVae8fSy+FHdV9b3hd4V9QghAlz1Ox/pzyy4UkIoW4wmT
# DATA z3al/gqbcSag6QW2f/zwJ5jvqZRu/VamyKqOImLYHylBiPwW1Sar6yr21A8KWFZ/kMlVSGZ4weAX/MGkuO49IYwgj4TLOAgr/Gmx
# DATA wFKO6W9CPOvIZomCY86MXN5D23dNhMc0UmB94CTTAD2CHVNByf1ogxKxKVI7qLPMQuBVjWzwR7ijR8Rk453ev8AAtf0OFk4PiNwy
# DATA eJ0r1kvD9EefznrFWRJSFccUV2i+5S8vOPfnly6pR5Xk0iVTwyRMqV5xtqODoKW+Lqm+Drro53+ijhASOeCvJtCbK6rmVkrVZcE2
# DATA 3IedVdJPtPUzzx9TwnFC38trhF12kj0pra6UF0xSBJS7Ynh93heKxLfu7+y+s72x09xa39n54P72bdT8U0Ne9IQo/GBnYxuDKMRp
# DATA aV7evum+8mvxwAWPxDlbX1zUP+rnuhuTb1vu3T6oX1lbXVksrv3t7fv3dpsb9243b9+/u74J4fvpyWg0yFXdQGp2RdKt9Xsbd2wx
# DATA 88avcufBzebWg5t3Nm/Zwo6ENR5285KzqnblYWvtXa/DLevdDzZvq56t37yzoXq38fb6gzuwNEr8GGfhQO5u7G5v3rJz3WqfdtDJ
# DATA RL+AFYuu7MpaOajtg42b796//x4TRPPdjfXbWG2ULlhTrzYqRC4yMRsR2t2iRHCh9DxojUbZsIcBeN+FiR9mNYSnzmDnlzFqrlG7
# DATA 9M3UFeh03kj+vIK9AGtk7a7HRrl78Mn4wJbnxH7NehIwGF3ZUbd1nDewyimJbbH+yw0EWFU1hOzqMr6SzAE+YWaACBDAC2iCMeLz
# DATA INOeefRD35b5lRsAiYmRNPyrnysJfr+ePhw+7AHu6+sX8vdDwFKj8LgB7j2cJoqVovaE5exSEpIdgNrhD7Ixskjn2HQGrTOwaKvB
# DATA gRmiBn+DVSvPrq7VDq6usZVNT4vGg6JII8eDOpIVjuvGk/bDsgufw+/2PmSBgT20Wrey4WgrO4Wd873Ho63xgeLb7zFUveqJeA0/
# DATA 1Rv45SPpkjvs+7Du5AXrGB1K9kUl2T0b0J/BqsiJ/S2o/NgBEsGLde7Fp5hZgFSCFlnuKUDJAGTsD9DT+IdfvkBlNeltEcLpRTzh
# DATA KVPm0etGsGmcE71NHvZshxrpOSO6Kpp+XdHwzsadt3d2N9bvNN/d3d3awS/Vkr6xtrbKFP641RkR0Amy15KObOucZv3xqLGyZCOR
# DATA RYABhsgrZnEXQUvogqvWtt3qKjlTaJbcHcJ6Jv0xKZuEDnBGA1n3CJwE9dXdK6zfYq34RWzwka7FikXc0QS0SnjEi5HdxicGlUPR
# DATA ZecIRIxsSiYyxAxQJfNFsBYenqgKagNFv0Z7Z2sJkDJg0ywl33LKeD4I32oky6vLS9dWogzm1+gtAe4RT+FS62bwiVLq0wRnqmrx
# DATA gUwkH+Umbzi9sdZtVtJlrSNm+Tq7cBX+d3Pjnc17ya2N7d3Ntzdvre9u4NPapbfwXyULBO9SkTRcVbfjMF9oJhjwr8LhBIPhu7gw
# DATA A2hF9ZOBvt946c/zvFvb2rjbhGE3R30lFmzj3yXohBIdyuWazoJuJwoPPviSspc3Gb6jyS9Lhy00D8INR0xn2amhxrhCeBgmH1F9
# DATA 729sb779nebfXFl6Q4kXasoUbd96V0k8zpdKDumcjk9FjmH4dvfODscJwJ+Plpsr7ALfaiuaAyIG1lA77aspBqe+EsgAzC3IlnYC
# DATA NqKg0LdMFQIkJoCM64xOkhzUhiM9Kaq3PfAdUDecUrq8cq22pP7fcmpOYsuq1HhKKxBv/6RUW66Y5qp+VyADcCtXZ8HjSL5z6ICe
# DATA oMfD1qBJvSmp0qRvzIZNvf0bRjiE+hTjHQ+LLiqKJH2KoeLAwAZZNkRiOej0WkO1lv3hKR+khmrAD0GTX73wWmjR+wk88mNw/HNg
# DATA vMBwCmEuP9Z5VyQip1rwKm14xOX/QVouuHVR1/MMGH63dJS+s7GrWBjso8Xl2jIINO+qqakn53qGJvDsllnKenLYBT8IkHzU/0Fi
# DATA OhQnyuWi2VtZWgI21kGlFjWv2Oej0pXlFa2ALO8t7wOdrS0tFc+Q4OLy5L+/w8e+FAE2wRPKlwH0Fc4SMZBX3s2yQanGtzdaBpet
# DATA yAzNvAYfI3j2HxIB6/k5Zft8+ekNrS2kmKRPdQJpXNNKlC1jRvh/p2w5YARG4bVKOlTtpoC/OMFfyd6h8g44TaiDk90TLgGt83na
# DATA HB0OiBrnu9/COa6ri6dZUBUCnk5KKRcAAClZwm29pG6LKCfo78sT4Ek3HvZE0b16fb+wXBo5uCPNGT5SP4+d/qY2HIycCFKopM51
# DATA 4ShNU+IMyfn5gmhl3Os8qS8+ag0X1b5fNNaBxeG4t4gLUQPmAm0lqMtugq6if9jv3lg4V21NtIZDsRyccLubbpDtKe82pXwRaWrU
# DATA 9USK6JdNuBUVfD0Ydh6p1+63uqN5gmdEbYX/XaUiIEmuJP3ejQUxBLya5kn/6OgGW5YUYSyO8+Gi4ojDjGZk8WR02qX3rfGoj76I
# DATA 9pMM9mIT4TvXltaSRfWfmvig3VY331ZbrcPfVG+RWFAFMb56n27zihTzXudIXUm6j1tnefDVNsDQDLNhdauvLhdncC3pHI7YP7L6
# DATA +CTrVQ+H/TznJ0413T5pkZLv/n2y+AQmAHyQFjVF4Lnb7UAIpDqfmgf99hmJZks3zPvj4eCwSbISnWjJ6tJS7r0HnjvtPbAm/Ku+
# DATA uDiN/rCLSH9UwWTiDkON4uHDWumt1x5n3W4V0TIWy2o06ljtnYH3+I3gExgsHOnk65F8czzs4H8Wk4ZaKCyv/r/aLIoXkc5mc+v9
# DATA q817G7sf3N9+T21RCyHS7AweXW1moBrKU1n41v17b2++A3oxbDttK+pEm3l6MOy0CVQk67UOuhlUsaZeYEig8xSSRwI/q8gqmv0B
# DATA gvefS8tlLxuBRr9GddeO1VZRK45OrLqitNcapROuysQtn7vmQChb5dGoT5bhAxewH8fLbFmbzd3s7tT/dkW7G0ivsTkM4zwUYaeW
# DATA eHH6rZs23M/lzoUCGAw67ja3Hl2tU24I8tLSV+EXlOQNM+8xBjXDpxpnEbKbeRZs1YMImYD9nDsiXP7BGZkcuPTLvfDbfS/evj/Q
# DATA xm79PV0nJUVEcmeVYqWB8JgECXaef6AdzSkvydMEaFtMHvm/Kd9etd8CLUeKPgFFmrosl8N3mL4O38Wa9MY329otyZsGv5zGKub5
# DATA DhwEZm6zCm0zqhv++jNqN1OoGHH+/XEGoRRkPB7rpcM/ozOjnR0x458zSxpinwtcTtImqBhDIiSw/dnFop5avMdeIJYxzXiV988L
# DATA HTURuKIZ87MU9QsCcp6bCIOLZJA12VmK0H1h13wdLhSzgSicVpkUkLJ89wu0qCGLLbL50+TLOhJMc/McslHSZQrEeAp//lT7BQgp
# DATA HgKxC7zm2M3nuc5H+sXLH3H8PEbYz/IAaI1GLTCI+1Blhq+XC5L/6Q+jFk5RK5lzEXhAmHF1AYc9mq8ErJStSVU1KW4l5RMppbYm
# DATA U3L12p4XpuqdfSKhi2MsT5r1QXanLkoi+Vl+OApx4vhxcIRELM9UstDMbBvARIwYZBPmYdSQvFw68AIARbwXj6Do4yGy74fop/uw
# DATA Vrv8sNbu5PaUqSRo5iGF61BDeAKXXEpjl+zQssTd0aal8rTtRTuIV4IB3M3oQ+cYTHPh500zrjQ6oFkCtgdbyfRXCwOCrENrmJhN
# DATA 2ALgrR1w7rjuIdiyoRByPsGIad2PXKC24LLzm5jfRUfdSEbgp+Ucgvq5WsSl8Ct9zBZ9ffy4Ob2CcE/q8hDOP0KyN5V/K1mKJD7z
# DATA +2A/DHqnKojP7AX2+u9tfwpdiPVxGpONaHr27MSCqwHoG5crpuYpn8kZFV/6Qw1r0ARJfjRmnaaQpWWk0TnT54JzCdCf2DtA0H5M
# DATA psYIRD2serKkZCk5UPVksuD4dESEevYD0e3MSpUbGHnNjgVfqIgwtRCh23hjUYoiSQpy1SmyeorRmWjde44KvM+Jhijto05T/Zzt
# DATA fyHLiuWtNuc0TKfu2ELRmRNbvXDQFe82GNyiy8LyNv2iRc5iMGfqCHGmK/5dqUAIYWkPma7w3Q3Fxxq5IzinhRn1tDXmtXU6bjug
# DATA 6YwuxnUvuyA50nkik+MvFF7ZAZe62zk+GemrQYWPqyaotxocywM+jIvq+aKqfBG+W4QegF9Zu5Wd9im/gy6cjQ4X6eqySG85Lpyn
# DATA AjrQH48G41GpNTweg8eTjGMJTCrsP0nexPyjNhz37NeAzzBQo8yaVC8qe8nJQv/JFpblK+VizbmofpfKbzwZQMLDGbKZ3VWg+v7U
# DATA lZhpo8EVyXQXrGkuwgePCVcKzAhfY3sa15vbzEdtNc4aKAoHpfKCWSCigRLes49aEOABUlSQd0qQSrKYmNLqb1Xcl31dyKIpY4wH
# DATA CFBbODTbkLp/1tgrJhyjiawm0607SpYnw4GmjvioRUUOr9ftAo9IW13CzeFjpxzVKEUkQsxe8yMylHz5/IYeGUl9Tvofe5V93Bq2
# DATA ST/EPdat23d6w6sFRc874fbC+20v7Qzgm+r38L+ol8Di6Mp80n8sh6MhE0x9e/gXTgT9BZyPXiLK81h7M7QzQLkHziUeYuoGVf0Y
# DATA cFRydnAwv5wwOKq0UD0nJ6+IWHgQVJVQCHgdF0EWZmkb9G4Ph7HvE3Fxcqxa/dtVgHNfvgKI/Ka+V7/Y/T7Bs/mHaCj7B8qQHR2Y
# DATA 1hTMScpFHSqg1LATatqndEOsubayUMb7UjpsqZl5g0hD0DQp3OiKFo6hdQh8uqm+pQGspMUzur1exTRQH7/8CYKW/dBXcPQy0vbh
# DATA bbEW8hLTWGNFZq++jceZ6PN8mxZxAtWwKgm7KuA0qG1Ix2Mq0AlgP1bBbt4C+TU9P6/toNWpxr4MkwmAGZRWrldAQF0qB56VfsCP
# DATA bIQjK4L21JYfjqjeSrK6ChdxycREKgJN79999FbpYfty+WFN/qNqYw7DAw7hcakuAOh2E1Dg89qxIpoBSEtg/ua5KlrlKqbDI92h
# DATA v7y8ThtgisuSleuXwaSsY+FXaqurteXLVjkvZJfYuUSvXUYqPxFHi5vhnYQe0ggOro5gB+ak7UYteTH5cvfNR8GOvJHcW99lmvsN
# DATA pqt+iptTJKrWIhkKXVPIM9LZIyXsPFbHSlXD0xOP7h3xEOL7tng4+sOE6wu0jb/TQ1APvQTyzw364oU2Hdv1o4HyU5TV5ls458xh
# DATA aTcQy9TwZzeP7NV7YNOeAIQmarXAaycXMfOshcYGojaf2FEdbb3Ty8GFJiXIWnVEy0g0EzvqavYLwJqLjEdsa57DcHSbDEczzEUb
# DATA ePsDinAtPrONReZL384UFt2cahC6CIA0/3iFavQyYTUFNPb/ZYPSFEmm0CTgmHjgrvI5oj8Cr/ojF38BJ7aJJnwFXLgbiVO9l4YY
# DATA FaYatZdwNnUeVphJPyEGTHHUYTielRumGQ0pfDFXYvl41IfZozO2f3SUFhiakRWCxPdH9BRRR2hPz4L6Cj2zkRt+AnIIeGf/UEJm
# DATA /hYCM2OO1l4UdAwbjf13ncR4leTS9NwBkJ7a5k7AMcPhAAOshzev+VwC2LXBhxiMOvNHNBbx716hH6QkiFen1QS3JEhrxNfOqBGM
# DATA 330leS87I+87cK9E3x8nqttOYi+NufmHTZbAhJFRla4FJqMWw08Yhc/erX+iiOzXaGYwM3kjKQZqjO8oAqZy8okrcSgnJ9yvpY+p
# DATA xOvsjUrcHAjtybraP/XpaB5kYPbski9/WlOblHyUz1AZoroYUFHcJ4VYypFibyelGE6SMaUboAjjdZsa599Gurq0tERm9ydnDRM4
# DATA juEM5JyIpf1IvQKYCe8x+kOqFpaxBdwLivU3MYCrwXsPW7JPaSdQ2ljwTUQIPBG4IN9R9Wtrq/ppp3fQH/fa/OI6vJFZ4GSdll/K
# DATA umUIRjyWCAjxGS8xO/pbNuo6wGNYUVpemBVC7PbLCwQximOxIkHHfkm82LedA0ptxDPf4o3/FhMCcGbmr6S7tmsm/nIPHU1j0OMc
# DATA 7+UvaWQxQ5xnwCinJgikfDUKy/Nv7MH902R9a7PirM8LiPcinJ6nyd8MW2c2FOlzhiZHM8WPKRBJgO3MmhxapMLJcmNwZNzb7Igb
# DATA HNaRGVdS4HvL9xoL4SmuZ+bk/gOm5X4aUktiAoFqyZf/5ENeOy4w7E0Ns2tIqCYw190tH0m25uMyaQRcbBXw7pXs2ly/fXfznht9
# DATA N59wYlF0I3KKhSgLEhwEedmLUM+Kwxe7/eNjulqdCxdLuGYRkBWIZgONQHSuRKEnVfBmhUKrSxiEB4+wqHp0JWVXUVBv9HXCOUxg
# DATA CK/HvS4IufmoPxhkmJeWm4cEMPRXEAdb6GmpUS4ZF6QtAZ0mQTXjbue0w36fvT739zzN+0fQs+WltetXrl1VHTpRN2j7YDKZzIfT
# DATA pcQk7bNBQ+fDrMFHWtZ7RAiAiHtml3QxgYiIR2l5P6qmguXKG3tHqXBj52DAOh6I8c84KXBjjzFQqhTaQh7C4BNsoVEIWzGvL6pV
# DATA XlSjWOQHBTW3M8CxyJv9XkNCd7QP2KG210aIAkzux7mATtQGHZ2cpRMH1YMgWWZ/NIl2g15jbl7Vj5GiMMDASm/dvV3deXfjzh3U
# DATA 5Y2H3aR6lO+gk3p9cRHcl7sgW8DULS9SHYh8iqpNNSfosruEegs2hCFR5wRIMhpSluGrdP4OR81BNuz027QXcglPEvKUABsEIl0H
# DATA 6l2bECRSw0CEKr3dGrUgEDdOWiYMv758vXYtfWUiIwP1ySm6qTfSK8srpwdUmwZaUHO8+7cwzAe7t2AdLX3pHlrnc4HBM6W5eRZw
# DATA cNzs5KA7PEuqD5JvfvPcQTOYJNW28/D2zUmwmKuz1nJlaSLFWEWTBXNNO4Y3Tv2N2nJtrdrqDjq97NsU5lW/cvXayhvZ1esH7XZr
# DATA efWNw4P26tFV9Wb1+tXrq+3D1Ssrq6srV44Or1xbXs5ay63Va2+8sXr9aPlg9dr1N1aPQPScd98WTSwrlcX3qBpnHbbadvAX/SJA
# DATA GtAQUyA1PVW8/DQ7VTRTHWBgBL3L1JYcGV04xBpQv+C31zX+B8MN/OJqt+CBce3aNXoF3A3+WiocUDGZWICn6mEX4Yaq+Rz9GcBh
# DATA 8+dRicCBEyxQlVJT6rA4ZIp6g0SZH/7rKA7D24rngCjfkwBXDGRR/CVGbOlQbf9F4EMT+bShRQrw7wheA7DT9aVKoi42k0JcLS0b
# DATA SmGXbHzkw/cZi08m6j4m6uJDI99RYL0jf70gWTGNoi7lexJnKvA53o/zgnCNQuolqaVxfukSfbun5RikvULv52hO3MgROIXTy+81
# DATA 1wfJ8IiQnJ33sX0XEzmCFQbpYzm6beMCwqsd9NN3P6UmVvs+hGJhme8oA1vc63z82/FA3xd1ZATLAa+Xa6MTdV8bNt7ULh/Zk86o
# DATA NKz1P3xrqb5cLtcO0bRXKnsl1Ksi/uVwmSuzuMzySkSwWHEFCz4hdLpQQPD2MhxphiMYpOXWRribeH41T8iXkNQq9YK9Qm8LdgW9
# DATA ra/Ulpdrb/DRGEgR79y/vXHzwTswsNNxd9QB8yAEnS6BVMGUl15fql+H0xA0JnXSmug/F8ftwTSxIi4FB3vkFnSVcHpBL1ZHTyzs
# DATA /6J5VR/imYhPqzCp9UX4r33GrmWL9K9UqorGNZz6uagIcde9anwsdhPndU7xJhZ7NpH47fpPWGtqEND76S/hiwlgsajiMEsYWXVS
# DATA Le7tC6s2gqSKXRwJuXUK4Zac+04k4ysaKZxary7DsizdcORoo02zN3seY2UKcSjhQZNFNKAyrSTBN+rymjsf9Y8X8/EAVgfxDGNd
# DATA Djk3qNUXYR609BXrBrO9gq8P+8PMAGXGPod1dEvtx0UbVODBGsboyPP2iWj88CygoHHxvhzegjTd7muMxGBkCJdSvCSjbg57teiA
# DATA F6HxRZwL39aXayvXLd+KEefCxbgMBX6T/6dlMxT8jF417UX2DsJCyHCmc7ZXnJqL1jp7B1ywwsePH+sKY1Hg0EePfQqWJRfwVfnj
# DATA 5KuABLd6t9mg4AEqeEgekQRyIKp5uOHwy6/axwVHmOcIKDhNIotKDFZUl9vVrxh1FqaggX8o0H5phASajSdnNBdPzsLuEth4PdF6
# DATA 9LT/uJe1RU/R+KoXqzynzo3NkFI4fTDs5iGe8lS0vwvdvmSGlHOn5S1Kc01mIfcNjT2QoadtIqeCXYBTeDDutJkOx+rPGvxnrVQu
# DATA e/Eb0cxtmrNOvezE8jI645U4XQ3XYECWEA301SAls2MrKVORTbKVeKUcC0q54GiZbaeox2YiBAzbnwYE5oGGSrR7Ay8qcZcBT6Nk
# DATA Pb75c9Q4gCCfA8pQifIywD756w92mw70JvzY3ri9SX8h3qREjIS/NRBkWkb3Ag7IPHdROVW525vbG7d29a8AVbMSg8WEhxaeV/1y
# DATA 0HRdMGgNY4D3saY6BuAq0/QAg90sALlO+FOPeVyAaSyeaVC4hXJNLjp8PfTkepUsAMIP7kKZALR57wLOUkFySH1n0/FQ0bjraEyU
# DATA SYNZgASuE4T5IdpTocHnRoAeZt8fQ6iHD1hb8WBiJ8YryEkzFhwf55IAJwvFwaUa9DkaqdmZtT0JolxDT5sZtPtJj4tKUqtq3UxR
# DATA QrB0Qjuiyf2kt+XPOcElO2/+EX2vPo6GijkJ2Sn3FEZqmCzqAyUyOcus8z+2jkZwpLa63f5j32uBO9vvtkGgfeytLtVQdu7oJayu
# DATA LKFjYXZUDV6u3dm8UBRXn1NA42uA2vF45lx++X8ZNxo1T4yoP8csionDu6k6VSjvJUHMHqrzU50AWbu0Vzql7QA+SBCdxT93+uPh
# DATA oXxwOwPfSdyX4un2ByknKUJHdc6XcRebUzsBPcD0zDepF7gATdMj+sMuAf8Wsw97b9iHvMOl9KDTa/OdDy3A/bzG88792bh7b/3W
# DATA g53d5vb9+7gX0ZxnhHbVW2sqxnsDVQ5DSlFbbrPU6VfsdCYz6WJ/mGHZkbG1nN5iKKEep4zo089A89l/lJX4A6r+G8l9cFWHLICj
# DATA k2GW2Xzh1UG31etljAGqV/S0dZYcZADolLVryQamFtTQ/VwhlsR4t9ZBp4sBx4zlTai8KE3QHU/tfdSjg4iGWB2jPu+4Tq7TjNu0
# DATA YbRGf26GlGguMT3VujHEHgk37NTESehmqYYOK4FStZ36cF+akmI1dQUAMI/uykB79unqvnRNjqQSiEW/66b2VvY1/aCgocSL3Y0m
# DATA CS73tzc3duasL8dtqv0hqOpl7wY5zLotTg1Mxe0OqOl3zVGfNpTO9iRzkMH55X/YyZtzfYtHm+P0Z/CyuVewtuAfpB8gvH+OrjUr
# DATA FBHmxk/JRJJ4I8YNUd1rVY8wm+TqCgRTubVBPCPX5TxexmM4vgJ7eqH2w7UIdzH+MnQrqIgYfcAHYuwdE5F9So4x6OBcHEntarrv
# DATA 0fa9y3YAEO5vKmKFnKPw+1ZrsN5u81+3h30M6Nsadh6pGzm4i+w7J5p3ftqkGeh7F9blbSbFZ+RBo+WmenKOmK6tQVldowbZEIkP
# DATA pg7cNTtPVM3r6mbAKZBamK+u5ImygK8ZMBqTuUWdNS7eCCwC9IYOHO4X/GMPG/wljppImhM9YuaTuqKGqT75SIluVtc6mZ8TyCZw
# DATA KovbqF64DVU/J6aeNXeKQgUnLy4Y9dcL5RNbQd3IciC+xXeZhbUr0LDVUQsHNyxWtqURLTAkShDa4mjBUN+L+aDFbwFQp85aAghH
# DATA 5hLL6mZ1YPULOqdxeJt57yTFFNX49dRavcOTCDZ7mCMzCm/tZcp8+Qlj55PLHdqYXZdSNmiULnihLM+fS1VmhqMp9jLJYSMzxwvh
# DATA vU66OJMRkbwKA2ypF/ohzMAX6nYiWauRTL1xS6GWg94Puy26AEZumiLjnFbsy0/FzaHUtqJ1OQiMwMxNsgQyCYhDFw+BWChfO8ZL
# DATA 4l9S7yKK1oYU0w7ZVuGKtYjrNp8dkbpuqxItcOtc4ZHpRbGEI3QbfOVWRf1jkitpJE6mI+cuEmAGmHmlj8sztAharoZz+smoRCe5
# DATA Kz6alXaDE1iyRiwuXBV8wLHr2DaFQ3I/XIwZI7lx+0z5fO1yrpiyAMbEU5AlkRUHQeN39bhsWJJ7yxKj3qpUzt29DO3HrzyDhAGE
# DATA d9NP0SfOM32LnJaspKi+nchUlGJz8Zr3Id1k0R+HZkDAiMdI3akTI3TZGYyufRrCyWlD3XspBiiOWVioAikIOPk9C30RrmS4GZ2m
# DATA TEsLwRVH02i9APUuIFa7TyJkWy6GvxFKsshuxNRqKDjruvbje3zqvIHT08uP1bH1TEO2ixy9CKnqTxQdCSYRLuTJ/inMJ8nS6v9o
# DATA +ryulS0qcyORNqlSGr9lQB3S6lA7yZ6wy7miIlQFTstqO8OUBh3h5/BnGU1yg46T19ay1ooRy+MMNlQQYrZ2urzvRdjclAMPiEnz
# DATA 4obkc+7iRw+fgtLggKlPIMeKrns5g28b9sZQMjAZYqQFB7IE/3LOZW0aOie2Uk+0rknzZFoX5ojgv0Q0VOcRC9YOpLCnV27fVmwq
# DATA 0utn6xBVTxwQJqhLCaVqb+cAjtfOdoAOd1vDzd5RH044cBGp8W8Bl9REQ1KmrqHZqAW+NiUwD1USyD2i7r8SPak/aoFyTXWkNVLd
# DATA 4BKqd02LTa1raR6cjXDGlmDpoMoa+Eq76KP8MHkzWV5aWbt0aQXpAptRj64ml/TzGAuAMbKOi3uS6MYxsDJr56gey1tHWYKhDOKI
# DATA 4C9qhT2HVB7QEQtbBLjuACH+pHCCcEDhfOqCvsCG3i6KM9iKTUmv0ePeuNvvHX89DevKixrPB61hnhW2zWmfsBAnmVenCyX4Uvd3
# DATA VB6jjtMu12nneKhlMrpGodn9cCRuUk1uCXxbstZpxWwFWJ0mLmdjxRDIaoWyN/KL5SX1P+7j66+/fhMmJiEce9K9dvvHnUNFZUgs
# DATA dPtNHg87iJjQ6Y36SDgYfwkRoY+g06obWU1VtuBIm3jxkket3iSHyCsbydKCyZyi92Bf7fIS/NU/+F5DD4+cZoYfpTjSjtqjDX8T
# DATA Y6QvT4unvszQsRh0MP5r4nHQl8uNZNlL1DHE6wtpBLGKGt7BSecV5kmFWt6UEw3bNfxa3VJbB+oeOx5ldFVNa7UUM11CtUUGjAc9
# DATA 3Ki9cFcjHpjJz4ndSKOghdyLTk6XZC2YmMcEwpKYCVOPmLjLU3pliLgXYzhQT9gbrp/ySxG4p3z0pqDipEo0U9QDweYCrmY2UoIB
# DATA Zm43nFufPm2/1+/0YD5Ll0h5GptGeXHztLfRi9JUlkzpEBUHUKTWjt7G3CnjxYuiyoopnIZ2+qBnhHgrqemMfS4n4l5GkD3kJJx+
# DATA CH3CHbrUv7a0BAHPIKPmHNKMcCHN/oeUCGY+rR7xCbUnxaCKlq9Gzf05/YDj9mQ86nQBwPjD5jhvHWd6NWtHYD/6lkOhl5Ora0XH
# DATA rwCbULvj6KhzCKk7EqgYmawSs04JxdLb0JLvR++f+lTm4wD3K/UqHA19w0DAFyBInYVNfXmq9r/FttP/+0ay8eSwO86xMKTZgg00
# DATA GGaPYKaT9pi8DvTezwmtACRRfYCQC1AsdRd0ueKsLJ4F6ZODFJk74fPUpxLj4YkigBKuv9gT6NvzV8lSf3l5mUwpS/2rSxFcYjLc
# DATA kWhfRHo2UZkpHd9vB11I0SOsRS11R+yAhYY/qyRXr1xZvVqcuQr4DdYyK21XZCUfqxkbDcc9WI12QTYumtEaLE1Wwobi5ey0VBto
# DATA ZCooy/UdKfo4KUVe57Wj/Kx3WNLl1CT2+hrDy2A+qBPMuCkMzmJSj9Afa7JxeK/6m1w9BRDbIBV6Z3SKgEsobxS4PtUw9oNdQqPQ
# DATA p1tIj1A5mM4BvrMh325ubeDzbDj0n7P00znFmGkwSbfArIRop8PSMoQ26eIfdrpdUbxmsNAMchM9x5uhTkIKUB6qiDEQOgguAa7r
# DATA FHnSRSetOHoSgcmygf/A1ldUBiQ4HvrqKO4Sv4zhyuJQBZl4yKiY5k28bndax72+2uqHOeGM6cKqKdpcy1dXr6+Va5xfNh2PjqrX
# DATA IQIAupIr8TFTt0BHFeZV4rdofIJ1OUh4WhLpTW3QAvFKiFu41R93SbI6UhdfEpWBWaCMJ8dg9Y3eGydpAE6jSIVm5TZqck70mvRW
# DATA q4eXDnXodM9wY4mz54ZxdhBbRDF1jPZsa8wZ7Et4WzKEDlqnbqa4zRY94J2iXR/Br1eMknVv0GhXEisS9yHo2iRtCLDeQR+oJn62
# DATA FVCWfBWsIbGavNca5Cd9uSlQS6r6P+41XPxjgsemQo0CHiXhV0aeKiOaGPYbyXrCOAaaLE5bH6r7Ih2YAKCAmfVIdMN0j52MqOj7
# DATA YyUuqboOs84A3Ge4vsP+SYbKQj22WrKt5g5CtpIPs2xAonJk5butM/VfxYb7Y0RGp5EQ/h0qmAEDWjJXi42nB6p1d/v7FfLvZCFs
# DATA XrhovblspxyoPtMZZhYGjI/9ioT6bbPN6HJ+zxLpDsq6cphqaZLbHvd6KAMFxrN/MwilBqwUEzAWqp+/cOyEjCki1LGI/s6610+K
# DATA kDpoEDL9r2cUZR2sKIzK0H1jK4SfQR5gfMhitHXrek3qcll7/2pOJFC9Z/uenaVcWlm9OX46TcGf2pmI3AnMLUA4o8kMKEU71ZUz
# DATA 1BTDB3taF6moHKecHrpqcVckn+qtZBW/MPmskC1wq6H69qPeBIWz+ieEa/50jumzepxgEoWTL0xTm5PHCabp7LNARnOV1FBDIQD7
# DATA NxiYNc3tlbnXHqhrOt6o4EIx7uQnyAeT1kEO3K6bHbcwAyN42ruVWXLGA41Eq0WAEYDDVP2JtzQWWfJaci+DzJz5Y/TlQW6pLvvg
# DATA 4uHft6ac+sYujwMlSUMY1WKvC71Y/yWEoHeM8i+iiytsOpwaFmC7Pkd7GaPPYQ49RIj8eAZwbVyDp3cRKqPAl0rrIy8xDQ2Pu/2D
# DATA UnopLXsUC7o8kLAA1rdLuccDR2xGCQ5Sl5f0G+P24QIKl6dN5FT4bwTH/JNJZQ7OEM/CeX0R2zRTVIpGqwGDNhnWxQhZBUc31CIN
# DATA I6pvpSlAKHoLB/yrKWY+oohnL3/68ifaTBjN6w40hkSBztIuQ/YmAAfk3cWDxdKzMPV2Dp5FxqcgxmOncG803TpsGg3+s/yZyhWU
# DATA LIWj8pDE7hL+pUNjObdGDU8Uxz6owwJBVol+4+wZkungLgUbh8FQBSAoKFc6/XEO/RKPFScDtcpZsKMoEzj4K9iapU8CvY/riOnd
# DATA nK53nHKcE1LQL+6yekSGSVdphwnJvbIEdhMpXQD7r0WLq2sTvFBAldM3uncSIjqu5nsID0dAcJRHT7HXP5LXKFi+f82MVcPEqd3z
# DATA W3gUdlVOBkZTYWAqIkQtqneLT4YtBL+JPK7qvA8TuhPqVaP5oYSDSLgH4167C7hkc7tGyl69Npv0F0ElQlNaOKP/5E3Lcz0pXxCM
# DATA OImzL3TiyGeUN0WcUuDCgb4EMKGunPflU0QUhmp+jM/0MggcPgC+w4qegVOazQ3LKMbPXBxzp4NxAtM7lElJ8GG1a+CvJpGoV47E
# DATA 46lT9S9zZYxx5uYXBnxdDRrRmCElO/FfPowkEZqEKv0cBWwCpZapu+Baifo4JaehRNKBPHVCMQ2uysmg/xjuff08hwAlEK0OW0My
# DATA S/Syx6IyuiQIp8tka3zQVSIYijyPT/qqBX3d1KbDVu8sYd0LRB3UhEaHaukQXKYAcAXRF3CRkXClYIFSvRUmgnNFuEDIzzhKRzSI
# DATA aXUa7F6N0Vl11Gzin+w7D7oLyNqQyRz2QuuM8a6o5VLTj7pBaK8Cv+43t2/fv3fnO8lH9EtL7ubBvftv379z5/4HLkmOYszXqE1t
# DATA k14iQl+JIr4knZb8kvQdqPNtqpu+uj2X+NBhgN16cJP8s8KD2GA+6PbPTikiEOvkUL4pd9nT1vBDvPin27ri5H9+/EsURHSeWuvT
# DATA D3tNi2tqgz3sMbgIw3/o+FB74xNZxIqdZk02MdekbPJlymRluilyhHFXg+L/6NYozkgfpxlea+cylITggc+0iFpD/zs6h3FyCXS2
# DATA EOUpr7XahItBG8RuImGapuyRdt0WsZAFIi857xhMJZbNI2w19iWjh0L+BvSrwsVXlPXlP6PrGaw2IUf/kFzQwlBQKPw/FAUAfuqP
# DATA 9e1GnC76O9m+n8wFwQc4GQh70dXVo0t7aYJfBwxJdkODM+zvx2pVx4GbbfQFJDT/DFFlbcDh9MaIjZkJLe872ZvMcxHOjPN5GWwh
# DATA iQz9gvsMSu6kjvoc1VY84KrZR89veNjKeBDBeulbYjxfdI2tKKJ1mAH8EHcw+yUCQLE42WqJBnTGU1KV+iMmmfqYFD4axe1p2C6g
# DATA vT1XDDxPqt1WgCbCru5/UgV/DVKCapw/wbFUEusviYjl0DnELYfgUIR84xCiZ0hOn1PqX53090UtbDAlWrQ4xOYbTGHPlVKKmaeW
# DATA oslfEfaExtUqh2P5PxEl/nMEMP6pF3+AXrCqyrBCAhQKa4NOPiey9GMZFHGG9QyzY3XdgftDfNC0W6EK9LU9bEc3nXqYkPpYR5wn
# DATA A4yxQlsj83rYWmO1olWL2hHf+PuRWC6LyFWJQNgZ5LLqoJXnj/vDdm30BAHNBMZORcPhVAjBpsKzWOHLHPwBQDRu3JfL3MjnJ7wi
# DATA mt2h3RrdUO2ASWI9IuiBhC6WN9hoX3YjqoGj64bp+lqoSPGSKmWgiev0jhtsQis7bqjImH3dCmUGQD2Duh3IpKawwd/evLOxAzMc
# DATA CLt2uOJwiVhH0OiOZmp3yGSs5dlwjxXTKKyTEgfQu6eEk47+sg/1RbzTa2dPZpw5L39aAa7zo8S6pBu2haDpMUaepvsyHxnTMJIn
# DATA IRZo0EHHIqSuGW3rjms3HLhT21og+4KnTMBoUPhaXGG0tdC+MIvvWQ6xmYzicFBxQZ94VyacKmDoTk9oFW0VjlhXBEuj9rqa56cI
# DATA s/nUkd0sUaAwU1Bv2V3kwrRseJzqsxxrJmHMQeS3bYicM/o8pwD8fV8Om927YpkonFCYjn91qQiOtLlngsHsPDXcMXp2e4OT7PBu
# DATA gdcRcpDjbFaPf0XHM9L8P0YAV+ssyBxnc9HEdLoQyK7exAQNzEscPoEETURohRrzJD6703kHW3EtODsXA7AkdTTX+FKrU/bu1VdX
# DATA 3JNl5h4OY7Jo/aPbmReYKGLc0wAJ7XRWpYIAgnFcYLnnoff4shKlx+qca6vbURducjFEAXK6iLKrlOH+RBos/6z4hJNsfIzaKRxa
# DATA gh891+l9vnwRyoy6lW+FNb65SEYtxvasXlpkMRroFAN8XNkymlLoyxcV0EYZ3R199eLL35Fmn25Nz6NaubCzIAjxfPz7HPIo4dIy
# DATA 9etL/DTBk3JnIqKHmfan1AhM5a+55B9MHKqT5yIUc38lLhzP+QbzTPXtt5jzBAZOaUP4CoE3ETtLfCHUNnwl9mvtZlR7p8QEDT7w
# DATA 8kc1m2EX+QCoDY2cItJssQyjeUVcekHCtNILqXIQE5N3LTpsD9FZ9Bj/rq1zMuotfGM0QWrHNppNJYM3m2XxJVzRmzp/dSntD7Kh
# DATA DjM6POmDXqTBAIoAgoyyMCgL+wwKPxq2ejnkZ0QMP5Bxqixu4zfyb0L4gzTKEEigc6W2hihWo8tIlQPWqxJiikCIEUEJ/j4mGGJi
# DATA bimm28hPqrSVOOlq5+hMPHBYFuD4BQ8ZBD14zp2nro0HxzpZH2B/dkZVkekVEpSAVl080iDKVZFREoxVwmsCG2TVqfdYu2JJH4sh
# DATA u/KYmmi6oaEqd0BOVsFr7nz8pR4HvXUmYwQQgmYtLSiOXXedLJFUjNoZIkpl1aqO171RVEAHVBYW0C5IU5uxd0ZJzp4sXtyGPYim
# DATA tmJw2oo7e4oAiYXvaeGL3zNhUZacqX0BEPh8Sk1DdnCCIMjhcd4ApfrUsSlKm9YxCk+1q1FYUuzpqhOtXVDe7hu2ljXSGT1FKlSf
# DATA VRF/RX3YQqtaI0WiblJizalNIk5s/8+vA/Alq6eEKmPJrij92r4Yoi0zZyucAcNUgJngbkz9jsEyg08pi9y0ZolTuktS2JZfPWYb
# DATA ms4UIqx6zsV3PqXdNl8vXYk26PLy0sytj4eaXWWdVzDVWXOd9aW3s9f2QjMNCV2K3+o05GXpKc9l8R8oLVIow6+akQMs3CIx+AKn
# DATA B/yIkDq9WGKD8uElgxWf6dBgtkrhQ4ANhFg5zPFa9lRC4jNjxPJBfbGpTegywLWGOYI1UJIf7hzL2Mp4JMySLGJLtFvCn6PsJdLE
# DATA rJs6n7oUYOnuUkoRUMakIE8FAqYcDqEmo6Fc66Sfg8+WBuCNL6IQ4uwignM0OTPjm5K/mNOr5KO+7s6DNjL6dVWSYM3n6LEQNeoh
# DATA aQU1+kj0cZAZv2v+egtTFiRsBhUZ4DnMh8SFeF8WdEqxgvU7d1yELseMqLN44YWU8Dfk64EFHEMneCeht5442C4wZdRfm0uT+x/N
# DATA x+HE9DudMHDPdhRRcHzKQNYGCC5MQQajmzbKNmGoMS7CfLMJDg6xzGZzcgN3EZ254z15pigCIy+4FO2uXj+dTpzy3mGnlx404WVG
# DATA 8RA1i1QxtT7/cnAhYmcQjSL4LZbOmkraoO/5QZmZrdfFOadWFNHen9CB6cOMXXjEmRIJyrgg05h6dRLXby4mIzl0MXfYF1lE964o
# DATA kjvmqrFRk180+UjOY4dgyDXxB39iT8fZKWxsTXq5DbvgB0TrpfI8g4rdzQWNFkJ6Tx2ipcOLHTzeFVzuFXjR5BfOiTxlUYvmeHon
# DATA /Fu/tOnQdcHpxkX4QOR67vMY7flRtIElSyCxC9E8uLr5KA+fcHPGo5XREUlrXfGsRZbP2M9szI37KZNimP7MdgRvs+UIA+N7ZzNG
# DATA QBJQ2mEZgdP6tKFVklkj8NxwyRW50xuMRw56Dfr91K3JEy5/5AJbd7wN8WVcpqS4NMtcp3BfjMQQ2aSKyGyamshJbY2l5qKgubbs
# DATA 1OZ4985Hrv6VY9Y2LVRqhfuWOuDk28Ciohu4GBWxBblfM6zqgCA4Y6JcDaZYC3zepOcXYilGYVufRj26VGmWtCAy3ETZqE4pAMQ9
# DATA Y6yBlnR6D7l0k0tP62nIQ/AHfzmjW1ar7UthFcizgGhIukiMNC86g5zOzO+zOa7xpz6sNeUHmWam8oboLTlye78RTwADFyA18Btx
# DATA 9zeQ/Y0NTzQrEa3357ssFx6LxrYwlURo56pipWk708i9lMOIfhC4ezi3oIiaQS+h4qru3zKMRSfMKxRv0uli+SId0PaMOfugc8B+
# DATA 1d2YuVZOWzOXzDDPOXQGM5tGoR+aLHZ0pihMk5rEyCsixdDUPnBCK7sGswS2zilmvs3PLB6A+rtGPlw9uD+UlkQGhyby12ZT7DGO
# DATA 6C0HdZqkRy4m6CLlaZviYCCCauaBRoZg6M/QkRLT6IaxcqYjNXY/wB+lQUVn+nOIzXxmu0qhqS6yzw3x3oSgXbnis0NVxvH1wx9N
# DATA 4oulkB242acMK47lj7KqfAvbP4NEyAYani6aLeP70lzHrUlbJ4+SqeyNcqyJ8TgFi1hAJGlx5IVsxs1fXyFYVNNory/fRSY3uhDy
# DATA oZP1y9f//jknlFvFBgCtbUEIMiWGm1HNHKfwjVc7A7W93BGYg7Q+gfAxt1iilYjG/lXF/ChpoMb+8lfWZxodJTl7NjhGvpiehyEA
# DATA FTf8YdZNJa0HWk9OGRpjHkFZmWPU+SCaXFR/BaRVpyznlvuHpWgLmkyOTfDeLclX5ZjGtp50BmqGwRpQ6wyMVGs0PEBqncORRC4o
# DATA miREQ13wg08CNbeuer8A7Bg/rGDalzDXS1EYii9cqP3xiLTdj+CWTaEp05CsqQYRwlJ8lUOvjwvYoLx8i9oWVvcUPimZDOuCh07C
# DATA JWPbuUTniWYM5HLrgQQtKpktDS8sqHabSErNJg6/2QQibTZ5ApzYMfIJWhCQTSEoEGA3IaZPfZrQoff4v778idq8v6b4iwIHs5nR
# DATA CNic4i+YkBnEGQI8EJBLCGC0c5aPstMNSoYuB1F6H6gCe19J3svO+C+AKuc/7+/wH4gW89c79+/dRjgofFqWcZGbqJrB1E+d3mF3
# DATA 3NZofJjPKa8nPUR/wPEnw+x7BH5D8WAYGjrudhNooPY1T18t+fLfbNToy08JOoahPEzwSsVFk/kpRd0KvkxxLG7Ss5c/BdSzC63G
# DATA f/uv//0n/Z9iRAddEC4Up6kNzr6WNgDb4uraGv6r/uf/u3R1ddX8jc+Xl5eW1/5bsvSXmIAxhMGo5v+Trv/rr78OvEYdIGSA1wG6
# DATA GBCr8+uRXrID0J/DrJu1cgArozjw5dpK7Y2V2sLC7gl42suCmCozGZ2ooxRBITmMC6F8O8eQVuQk6w4wWuwEOCzAjaq3/fHxyQIW
# DATA MneuZPfWVpWwkI+yFmCNofEbItltH0GxDE9PWo8y1bsM4j/A1tyuqb5lQwySbyup4wCkDcDL6/WNA8GhPEcRePlJdjgm/A7AvwOh
# DATA m7BIFwAPe9apHbDYdHfWeE7UuS07nf6FmLITRXf4vfw/YP9fu3pl2d//K0ur/7X//xL/S8d5xneQ9MbCgtoI+Sg5T7aGnfy0davb
# DATA QZ0E/UomGHaE27qUfnuADxcPsUxavsHffu/xSBYDie1xdkBWmLJpYefW/S1McHYfk2kiHvPfZaU9Sk6W486pa1R/32s7rwN0o5Lf
# DATA OXRC5zQLIlf4fV5nj/LiAnAbUtXsQw+Pxj0C2Blm4xxOx9Kw/7jMqdh06u/+4+Sv/gr+qXGmOgfRQDaEsSmpKm1VXfBZ9mSgJmh9
# DATA hJ/2QOz86KPEefEmZuO9Dbeacjn4Pj9U96a8pvjqMUAEqEpoTvWTjz5yri1zfXM5Wdaj4qIsROdufFmd8uA4neKaQLw+K+HXSePN
# DATA aFX4u6xmerKw0AIMjMTMuLpJP+rAda1E1FXBhDI6HateA1Bsvrb43b2l6hut6tH++fVJ1fy9NqmumR+r6sX1N1oH+84T/ffyyuSb
# DATA i7VRlo9K0ArMP2RdERMH2U76RzoZ7GukCIT0KykUpsd67r6VrK6UAQVYUQasG0O0bvZQt6HPKTpg1HdttWk6LcgMd0NjYiq64Tzj
# DATA UylJltf+p3DxBDe/hKat1hp0dmHH5TVArnvQ63x/rK7GyWM4B+tqe+N4J8mEG19cTLazfKzaxmSHSQsP7CpeWzVyXkW700BzSKNn
# DATA Otsa5I+A4fQBcXSYPeof8jl6lAw7xyejvGaWzXRYkdlrZn/pp2W9wjj5/lSy616CvCQ5PGn1jrP2DW3QRWnA5G1yYBHIo56GSomC
# DATA umo5ofaGnUG1oAVTiIjoMH3Ai+qih0SbsGaVRO/aut208J9ar/+4BLE9y0vJpWT16hX13+tX1/CcA29Y3Br1ZK9Wq9EG4rA6Z212
# DATA QYTqd9vJ8bClhkNX2MP+UI180If8J5CLGLASx0psUuuA6OAGU7Gm1hZECl1bn5Iot4B6WocGWhHxo51FBhmsg3Q6oqXGMbIYFFtQ
# DATA /fdczEPMI61EwexrvQ7R7jnM+aSCK3HOsycmbzJxlpmZtTqSaiBxls55ydSZN4RlqyPjBWSiLoQWrm9tiiizTkst5l2wzBx1+/0h
# DATA MlAihfY6pmwCnG9MlL2Mi2k+VN0p4PBvJeeAS9kCTX8dgNyzSaIIShUMWtIfhw1NysmkIlxggQlV1J5udY/7asOenKqRvLsDvidI
# DATA Q1OY7Nv94SaxpSi7rdi89pLzBg/1hjrstjqn+Q0JUa66RU8B6VetAvk32CpsU+em+7AdeAD7agBqKxwCTJyqavFSsp60O0dHhICM
# DATA tgdEulUs50NF8ZatQsKmXLEx2IuahGvJpcVk4ljHuG+KdOkvNMLTWQ60AC/4COD3yDcb8hwQJyDur6/yVBKNOvvF8v+pO0eyfs35
# DATA oa66HI3ZMXJeHMGnbNJtBYezqMec0ba2SbgTZ5zvSK3UARQfa5RmFbOqtcdqaRST1pDdreHxI8pR3QCEfz0/NC9UO8Alqn2jxJBz
# DATA lygjM9knyRLw9seQIqJEMu9bNarqfdIiv1UjcfetWj7owr2ulgJKdfLWW5D0681Gcg32eKA+V1LsYAR5noEeS0Y2Rnyt1mCwiOYJ
# DATA GmK+qAVr/qg6OE7LNerN1nG5dB71CVWD6BHA4A4SZt3MkzoIa7fXd9dvru9sNB9s36moG/6TerJSmVHPLoF23+10lWxcV6ynuQRQ
# DATA y512N/NerdKroL4JcKX88CQ7bdHIVeulom6Va3kGaMBbrWFLkRRBGuC3amnV9KYYS3sIPM1tCTgoJAFT1K6kgQjUCDYt7zMlXmtJ
# DATA qprHuMBtvgRym52TlMDTATbT+TsSdEBEAlGE2Fsix5WGG6Jc4mfTGLGcJ+uwsPPg5s6t7c2t3c3795q799/buNd88GDztlt8fWuL
# DATA nRoqQVKEKdVtbzxQXcZKrbK4BhJFiSQutY+8bA5k16C3HL4sPsUp1RsQt5nirrWMprII9vjL38EjxFAEfwODQ/FjgTyDxsfPMJuz
# DATA RXYIUCriGvZffPlLtF/G8Rl9TKEaxlzpuXvSGd1Ch4BkWR1LYqSM1cdjZUb8TXS2w+1UotsO7XA42vuUhuzckkAlRg0VfU+e3Fj4
# DATA C+h/mnb3f6Wq4On6n+UrV9d8/e/qyrX/0v/8pfS/WyhH2bXXHsGYCQbUrGrf4o0iUJ84t6ysrW5gmC6QLWbAKa+u6V+gCNJ/9/MF
# DATA xGoHv6du50Cb2MDjQhcZZvovMJWav03KDv1klJ0O4H5HFY6H6kg6oJBHXSu4t8BhvWCqpggGBlog9zP0/EXvbNLgHrXnAQDVeJ/2
# DATA 972bd+7feq9sMyACzmeb0h+2Ifqe015RDkRhoyXEdEQFBbx0eu8lUxKogFCottPc3NneeKckMbcdEG6daRRS6MRyyljDayndvPf+
# DATA +p3N23yqAFKFi0LlgdES+JhuCMRiBr0/X8KpUgd4pp6WypMoKvjStWvlWT2yPWnehdPq5kZza3vz/fXdDQe6Ho8mnlCbMuiKnzLI
# DATA OBcuOE7vtPL4XydjFT5hEokWdlLBCPcKfItuHbgUXfNBuBAzFkHnvCByrQWulNxpTcbkm0Qgu/rub/yBCrtrS+oeU0gh52PgEejf
# DATA MIiVpbXrGLb78CGmP5JlIYCyP2yXDsugD1uFR/xTSenLK9coclB+VZ5nOiiyF6UpLM1eNDI5Fgb3cUfgRoAxxaETiZ5MQk/yIZzw
# DATA RukjsMlsNTybpfNLl9iRQ0ecYvRHGFU8CXaurU7nTr94upr4bCnOs35Hz9W99ffXN++s33S2sQ5upoBZ2eo9erOTjUCBk8v273kR
# DATA 0X5tBsgf2YMEbDTNwdDhGbOIUnrSz1EhfzDstDGMP+2Ba2XZQenHNkgh6vdWPSWHXUgvAbsaEmX7M637F8tyk+6tV/+2Vf07QJ23
# DATA fzZr1X3FvxShTlJS7F1o0jnqvGDyLXkmKQRi1xcRmd1gRBpQTiZRdEjTP6Tzn5kMXiCQ97fub6MLMwEwGMdU6YUl2jd/QpYT7Ifc
# DATA xxQci7Hi3Ef9CutS56mqQp+qljXobaje1PDmJtdbVYZAPhiabtgMFAVSwDlQz+C31s3p3xrLU//+/jijzEXw42jYOkbhwxRWR65p
# DATA FTGsqTV8CYe/4g1Lr8Jy3IG91tBjMVHYTG3T6n53d3drh2ve3vjfH2xub9xOnVPH6GyHlqwrumrF6be279/cADamxCzSW+gUz+oy
# DATA sT4enfSHfCetJ+lNdaFWbAbB2/zr3wfr728017c26aRR1wt0Fo+WMjPBgKEfAGCooWBSTHEv9tK/qarby+PWsJ214S90iUvVfqot
# DATA qf+3nN6Il9wa9hW33k/MrMJtydNaAqmjgAbt0dhbB7iieENfh79vEbhYFyLNKyYzY04aVIAroAsaflfD/0K566BVVTdyrRpi1Roq
# DATA 1/PM6NeOMmAcM+aIAZ4V++SBAtw8eXPXU7z6KqIEXXSrW6du0A/SwqFhSzdc63+o7UlMPxQf0zqEDpBeAdSuIOQ1lgCeZNz7MG/s
# DATA 7cMLYMPU7RINB9+iRUZXf9Bvn6nJhM8vN/A1m7JudI5K8PTNtUuYgQb+Uz53Ju1GpF+6YtWzCfWlNoCUoTfHoLCtgXxewufqMjwx
# DATA 04yudw30uKO81FxcvT1UcjBVVK6N+qTXQmlOCXN2usgP9qOPtKYWf7/WaKR9tCyjpY4K1cySeqXNC/FZdOrFEBfMnnWrUC8mGrs/
# DATA OT/sqj2oiQ/pEcY+WSghcZfKjTcNMWtjd4OWDTn7YmvQWSRj+KIxhpdvqIGXuP/6qXZzhRGwarocGYDBibmhm2UDeNhqkalcfKuq
# DATA zxvrw2HrrNbJ8V9GI8jLb2nDOv9b43/Vt6rzr7kfQT3lWHdlk+ozKLe3tP8WacTn7vFiehnDNLMH25u3dKCFroy164rhlEtlo7JS
# DATA 6+Lrq4Quifw9BbSLQRN/CuCBRjsFpT4nt06Ch/8tPY1qpvBwqCSqDAISQkYUysNEujDbAOKmS4RWTPfk6b7UlPlqq8byDeAy6L+E
# DATA VwZV4CArcZSHvQfwBYYPHcVXKAy7oh2sWCQqvkGFlwxuQ94w8NG0w3Jr/Z2N5uZd+G8oT+HVWl/9a7sZXOxbw7PbOmymRAAjkB5W
# DATA ZzJEisAhV+kKftTvKgbtZDTQ4Vv0qsxh4VolBhFntsMsmJEKFAHn08h50JDiE+lII+cvlnLUqDGRvcQr4SR+ehXBPUhIgrawSOXF
# DATA dxG6/vtSNv8pRH8qyHXb3J2xZEdIXDYD6T7Ca2WHmMAZov2qDPyOLue9R2VDmXtQ5b6G+oPi8F8UlTyMmCAqgWAt+jmqEJyRqAuN
# DATA WthhyQzE3lbK83We0eWrVQLOrFYH6vaBV52MgTUlAB71ohjwo2gO8LlaUCSw1E4Cb7noXGi/e+NWLx3wRVbcHfOn72hftGWB6tdv
# DATA 3drY2Wm+rXYsiLeUlRHv6cR2QE9oUWswN0oR8+EWFcvaprNWfa/4cdYGHfsjuNHrOSHt440kP2kNyfsjoQQxigOdiay3wP2EUz+l
# DATA yIIbxILNjRmHk+Kccy58FAcOKOE7tvnTuhhZGtn3qgAOeLKgc71AXbZTwHIwz1de0tFl1A2Jnozf8rgJwkpjX0Qr6o9OAA6/oB43
# DATA 4xXf5SsJfmST6siJqUFNkI1AX/JfM2lU9Vw5gBzYCwbHI/iS8xSXSk3G+WSiTxAaUN1LW7qXSmgauDCcX7qkWbHGJJB3Zc5UqVP5
# DATA mE9B03DpEi3fJHJZFlNnke1kxQTXcZ6iw5TquiboFMaufsM/k0oSkE2FacYelf69UT2Tveb3TUoZN3sLqvNS6yHuQnjzg3s7D7ZA
# DATA PWDumqEmCPIkSaAwA4JXcRDwMHYwpuypWCBu/akkizD4jJIhwdFA0jONFLQ6qCnU2x/hau0BDoiujpYHOiT1TOZQEi3ql3sQEqdb
# DATA tocVPXc68FrD4z9zTvet+/fevrN5azcyzXJ2MervXJ1tI1B0dBWtUJZsar6uvxHz3hqNWsC9AJIipAxEOU91ukE3P7GYB10JT4E7
# DATA Mv0y7OdkWlCf6Bg40JagZrzoqW/z0t4l2yZMcrkc7GYzBAyd49KOwwjC3RB/2HeynCHDL+GbivYB5CjK+oLLvQxxUsIqpkzBW9Ra
# DATA QAJLtFfVDq6useUAv9tLKdIBUpl5FgXC7yfvQ1Sa8QfEE/YLZEXqE7RZ0R/g3t4PquOMqX8x/3+OkP3Kw4Cm239XVtaurXn235W1
# DATA //L//4vZf3fOeofq7t0DYyEEp5Cnjet53B92jjuYzLYls8qQC56Fvkf5CgU+zOXzZCSsu/yEs5JqY+zRYW/U1T8AUlF9oX+ayOmv
# DATA 1IYMF/5XsRa/t/EdUFDuPLjZ3HpwUzH65u37d9c376UL6zs7m+/cu7txbxcjH1AQgdQww/S7pbfq5O6xlzwc7V8uvxV8ji8uNWqX
# DATA vpkCH6vdBYveYbeV58lt3I501NhTxyQFUPNCDLHXH56CMxJzrEJbHx++8hpOrJGtfPR18mZyZXmF/CrZKQtS9D7MHz783976xsMn
# DATA S0vVh0+Wjx4+uXa0nzILC6x4suspDbTJqnU+Hj0zAvNoYY+gJ6ExQsSQFyrl57QlMHAKmQvgilJJ1tZWo+aJiw8QvqQRmkpqpIcq
# DATA pZ12r5Wa86Rc60KqVjZNO7dzBzyA/yxBdU4EtSUOgUUD9BEe2/P2HlQCQBPYFlh9r6A1N62lesJwfOoR/KsG1qZMYuASCVkBMRuy
# DATA /QsNfl4mMFBRd7slLxe02jFLT7Q37OWP4C+1b1KAfRqOynyVGJoeCEfMoHbEIglb2GO7n2qJ/0Sr39XliX5Tfmuu9l6B6jmfp7ZV
# DATA 7dWry/uajCm5m55ItFwh9et3el262lUFlmVtiZallurLFfymK6DNE+aMf5EHvl79WzXYWvPvq/uX1aNF/1n5Ek07pHC7+EhZgEMq
# DATA IaOIcLjRLjUDChpx5DaZ8hQbl9wsktKU75YWnQUYATyZp8/qdrT+NlzZd99NI9vvq3AD4j0KIDX3+qO3Ac3G26rgXcMzUY85sBon
# DATA BzOWr9W/qHRxB6OllbXkEv0j3vYAbgpWYzlMYmxLXdx3aGUlejGbb30x22Jr1PJ9hsQQLifLZbnZoHjZHear0RavJ9SnNsO3PYkI
# DATA NkcX9IfkmeJuB+2rUjMBz8BYP0xneKt9sK2J8tb2xvruLIqt6DtHEX21LhfQV8QtrZDYDCn9easYqLFRloQYmsMPuc0KP4OxNTf+
# DATA Rg1X/L53M1CJ3oRvO73jzfveFi3o34Ot2+u7G82bD3a+42g69SdnnazbZr7Hqy3XVnslIawJuCTlJSTGqY5JhjQJ98YmPcMcOASm
# DATA TroShJm3hQrywRVP+737u8276/fW3zGqI6MvnJLwW7Jrm1I+4Nn2lcO4bQtOmTh83UUoBuQvzBceg76k1UAMLVHGhRdbkOxRKpig
# DATA YsZT0lLHcvKtBrIOfFmGX8tXi8QTry4W0OHwjggudECjo9JyZXnlunFUcj2vsNlYg6IxHm9R1/k1dv76K9KLTtJ+bpdV5/qrkyAQ
# DATA vhBiAUL/TRYseB7WNbHZ3rGLlJUROyvFX2Sbsnoq4x8CRhyZwlgMOr/YqHgoBCYVaUl50OvEQIqmz+Gt+3e37u94atsIZwlvd9F8
# DATA 9+Wouu+CzVtxCJZzDyYL9HV4jLlTZF/S7wXflGCIM5qtImp5wREhifs2SzxxqFzMoOiluHSy1qNbkMhcoV+QrXRvP9aU4zXL9URx
# DATA 1PyW9swPt16YFEIBQfe7IM+7rCtCzyX8do/Ax/c9dS++0+puvEbgk9DKQ2uqm9jXO0I/cAQhyk+vJKHVlVfjB1oAsvCWzD15MpmK
# DATA tKVQ9QFv+7TZjFoDd24n98DZfGEZuSbOP+qmrZIGAyPRuIueM55St+wcYFxJcSsaho8L7qn7HHiV8C2xobjZcnlved9xPtc4e3t1
# DATA uPyBp+Lrqtzr6euCjr4/7qNoQAWXZLaatn6MAylhyYoWWUm73umaT6G8EmjrpgvsKg3RikusXkklW4F330rwWlnCmvQ1En7IpOHp
# DATA N9Ly3IzFvRzKmaNuLtdVu/sRhYUuBsoonFR1DqIu7Rta+YQRjfiusVzGyRdzLZ20mKx0ApLSLDK0ni7YA0uOtGfCo2vfXd+QRrUh
# DATA tMI0XGiSEPne9eVIe1QFOzjsH11YdH5cp3U+ymx9NbJHBqjA0xk23Skh77pwqo8ZYKfwc+FX4ppmw5aOEtC+ogIa2qxH3ST0PFCZ
# DATA PfXFvvVUkomBnPNdf+UrURcueKwzKerGSJuIeg2WnI8z1AeyjrvGGSHKC3G64DTTDnmI1qg6DY5g8k5oBSMgThykoKvFnGNem0ge
# DATA NaqC+IHmqBrykvjCQXrayXP093E203mKg1UiHA9aXVQodFE94p6dZE90AzphKZXvtCd6H1q7A4etEKZHA0MAGEkLbkJ818CLk70t
# DATA 2DtqeGl27ioFu5vDCsyVzOZeIWSzxgUYheSfNIhw74sJpBYCnYsU5rASYa7OsxE/xGuSXgJ0khog5Mm2XoNJTNtC3+6FpfehOurQ
# DATA nl3H/fklxnfX772zEWPsdkfpxqnPlBnMexZSnyPunvbbgCvXtvL/K7PTaazUS2fI4uxCkWPMFOb4ilKt6Kz+OkpIMyXdCzFpXxSe
# DATA xotj/FjfHQtE6uKuF5+UxWOpDfqDkmreDxUKpOaot19YHx4UWg4pLG+y4fkOSFRJ8B37FOCFsT0+HeTG5S3r5eBM1MoPOx1SfFcw
# DATA N31v1FjRWcDncFvkBpCZw/wfpGngoBA7SHEPvObeJEh6MYKeEJXZ/geNFSxjIfVxB2Vl4wMMysHagrWnXe8VBzJTU9Iwhj/+emEa
# DATA JRk+8koD4n7DPyYMB1xyeWnUP0GnYqsGblxQhTmRX6Mbc9io5m3m7ux859/4del5DhaTRUwrFOlBvsj6QXWHjKUVqcLAwEyOzvFr
# DATA pTKc5k5HqB5Xc0fP/jyVLtdLGSBARdxY6l8D2BHKepGTRqjAscbm8jpt9TpHIIVwli/rYbjndC+auEsnZcKHsDGf4NJzWjBMIyn1
# DATA INFzy/PjtcnAPElMVFSWItNcjUwCgR17WzHHXNYbnyLYaUkTjZ26fS8L2QhdoIXiI9Su2wZK9tAtxxuKiKyCfGImQFxZoCMx7vgG
# DATA vYgsIhotmM+CNuKUVYrTBIOfc+2BRmFheu12Mmd/yUulM8+5ekttxGjl2Qb+CXGAwRpq6hiCG3qu5Gau86JLRahMgnPVi2QFb+an
# DATA H/Royx33SNW/cPGDPTa3cy+ONa4KpmquAZec+8L/P1DTHf+/084x4/t9pS6A0/3/VpdXr13x8V+WV678l//fX+J/33htcZwPFw86
# DATA vUUImhicjU76vVWIErs/GFUVm+B8thA62upZuMwAl9SBjgQsTs8rkN3pWsPj/7e9d29u5LruRfM3P0VrZJ0GZgDwMQ/JkBGZQ0Ij
# DATA xjMkQ3IkKyCCAoEmCQsEEDQwMzTFW5aU3Dhll10ndf+4daqSVO49df4ey5I1kiz5K5Df6Oz12M/e3WhyKMXJIWwNgX7s59prr70e
# DATA v4X+dnPKK3B0TN54oMmAlSs98eRvCuT9OZwGX9oNMAEfA1kdJJIMePnN9gs0vQjnLp28ywtF041oSMWOpmP8idP123uC7SWREFYY
# DATA AFmr0h7ik1bMl2m1pYKU1bhCAUvyVChT2VTAK1tMZEu8SkALErAM7uYuxnhVn4VnvCpDJfSrCVuyqYPm+H6jizUI+rfASA7bY8Qj
# DATA WVJ4JHjFhCQRF2BP1Cnb5JFWdtk+4abbAxR6g5klyEoQxN1xbbuz8Si47mJ65dLglHOS6URKVieG02C7RckeemUTZgOQ+EWDKU3Y
# DATA dD1jVKTdp2Mo02qGWo2bVFOJzrizNf5b8sXcKeN8jdVxGEz1WKzMGqxC8wRTlDg5Mpym3e8JMSnWC80NOos5ohIDLy8NlkKXVSyt
# DATA DKd4qeUstbCYhAl11dJ/lBIyyWgHfda5WZC9YcQQ6rw0dkIslPPE6vo2gKwYjyTxcLKwWEqze/YOO8Vy5kUNJXsB/kBvNdXpX6qW
# DATA KS0dOa1bTtHWqeYqXJBTQU9OHNCT0+8X9CSHIyFdK+iml2xnZSaqknaVBpPgnTu3nQ7XtN81DtUbC8V064nK6pTCLWj+KOffZEhZ
# DATA mgv4r0FSoDB7IkYAGLW9Wkscxp2Nm1Py3sdaqOUc7lCzCcleIr6ATyRKxTpl0ESKpVobhzjiohacWPWJxmF0Gq1rDnaTYbYcfCBq
# DATA fHtrY32nVV9fldfYxPsE2wkp7k/dFg24ykSblI0MRLqWESWI9ofLs8E5J+gwjni8L8FRAW1eSGYYlF+w2knVvBqsIsuQmGgx+361
# DATA O+NhHAeYoUAFe6sQtskQAc876FuJeSy5sJ8BDD/ckq9wrC1hEIjrFASzF4HgS76cXcJHbx/t9Q6mw2nMcbkcRRuzJzO8JTWU5mBA
# DATA gDzewOeNazWmRwp49x+OGZK/YMTiF4xyLjxnaR9sH1JTg5wY3I2V44zlpko2E90oz7z5rCwq8FgveEnLanQzFta+H5XAdr1WvWAe
# DATA 6vaEuY8/JjSh/tarTEyXQr5SlQDrAtCsJ+nYXV7WrRam1Uf2LJVw6nGCU8YGq6yRTZrw/luQBsDyuxerZdqfaCVgHBGwomimNlJr
# DATA 9Doyo3EtZrJBwAXNIdisYTZGS+r8MYJpq6KGTwdo8MMiK2N+qEouNQtNyol52BlXesP5/nACftTzOlw4AQdjObkYg0CkDHXNmNlx
# DATA JASQHp+j7EbNU6PKi8rzp2r3BTVp6nUlIiQbaYU8J2+fzqY+KDz//oluY/qHq2fWUzyT7ifRETio+c6wTgR5IQE+IPEI5LlRXVCB
# DATA 8xRIDnUkjcPyDkwk1MDDCwTsuhmC6rTbxU3RWWVA/FKtCqVZHg/sjUFPYTRzrS/4T7eNFVdljzKaX1Re4AQVAsHGQuyGnKAojdQM
# DATA 3A3x012T4lKhcdN4qUmGsBrFjnfaI8gi1hpOJ6OpvDgh3Kna4hsLimlyP6lboAjVA2SkYeUYfxJ/rTMFVG3Y2oCGZQ6mIBzhKZIx
# DATA MuHrFOVfBkKJJ0P6iXAoEgwFIV5Owe7C0CmGtyklnkHfL2w1ZbLEeCcDiCdqxwTcX7ATHoWQ323aOQyMEwMkzzz/xdmngJMUnH17
# DATA /vH5R5hxExJ0fnr+CeTPDM4+ldk3QwdqHlzoPxgIVhHs99vYY0Zw+gizHrPUwS9L6CcEZvoMq/3D2QuAb6JanKSdybogUwi43wwB
# DATA 9mTQi7pYoQEPFZx9Id7/E6YC/ScAMU+WsdIeMMQogBhJGYcb2m1HR2geC/kCwlmZ+FOf+8pkHtFmVydD1YPvf4Vpon+BSUo/BrQr
# DATA MTL+3Kjihmegi87MKmpEuywQI2UoJPonQwZRgCBLuqWOw72BJCJ5CQiN4bhM8C05AC/SmvqbwCSds+ehm09VHiiSGXkL++HZ/6Bs
# DATA 2WI4Pjt7LmsrnKgld1pkcvkCEb6gYb/ErNrPARi/RK36LDhJLN/TKlyE/p9WAjNlNwPaC6r+lSgQXgZkMEgOe/6x7YyrF5dgFppL
# DATA oZMIMJwCYfSgisV0zUrEgiQhZRxnLV9QCBh6kxo8LE8/1x50Du0TI482zG4Bhvc5ZtiFLOS/n42OlkLolgqt4frLjKwmybhnmzuS
# DATA HgyD1nAs7ACSYtMcBfWo1KHJ0Ea4UShaprqEes3u/v9rpQj+UnGglxoIpg4FaVUKZHcYzYrWfZlVOF69p7MrOqzEKEQTDSnQtR5W
# DATA bHeQ0RyHA4Ge5HAQxOUYXVkbYXmf34R7xWZTYoWw9YLilFpkDWRoLFQW8iUy8LbIC1FlDOdcp779WVTWj6JRjZC54atGsTIXiTY8
# DATA +LIsQCSd/jWXClStW88LiWQtDlMyC38kLXg6XikZogUrLLFYUXriZ9WM6SfVpaol8bk0nhk8halTaknmUpxLC7KxpSUiGIZAC28S
# DATA SUrho1weDMuoGhhhugJ1DSDCkA9hPle6vA+uibhnsYcIzDCIXa6xwhHj5hzfPMs12wm9wbNO6pr9Z7FSf8eLkzZJe7V6EprkEVjm
# DATA TEx85KKazIsVynUAu6mNhj8LYt7yigWLXaUrKB6+sFdb0VWZewDU+GvTerQR4mokTzr4Zt1FV79wb9rrg/Cj3f302xeEA7M1eC4g
# DATA 2GyINl0xaallnU7BfUtpDyX3hhV1rJMq7DJkGxPle06Bp3OW+xZOpMGjiknPLYS3BN20NJti5kFpOa1MJx2c8n24Ughfe/+1o9e6
# DATA O6+989qj17b/hnzbvF5fjeobrGi6gGsWIj4E0iMMHLIoChXXGo0ju1TQ6JGAYQSxesekFFjQ+lW5CCEq2QzmrAaK1E7nkh4h2LiS
# DATA akFxLsuRjNpNpC+dyfK9Kc0V9rv0i/md1NpYI6WuGqNl12EkzzMX39N23BoTPKcoUKvAJK6nkStBHcxbGKrgMFk6xZXLbTqglct/
# DATA N+1h+lw13pJZukFNZrma8ekGeBi7hZipT45mSQZzNjUqdn8thNFU2FIOyGDrxOAJgYhpn3IjiYRuv3Jj75aMlAcGLqwUchOrlM39
# DATA Jr4law1aVcd52WyMCTmbxMo0m+OgZab4RaYQjO1GpYtNs5548GF9JhDHYVWW6ipivAy84S2xacYSdMVwj/rtjmBiAJgU/uAHjrdf
# DATA rr6nNM3Mf2WCI3vGnHSpChuZ59VQ0FTTVT1a0CA7Dc18daZbqzFWDl9RhXgwTBJLbYYkn1BlpcjpHiWeFsN1ktDmTLlN8hc5NIlx
# DATA gB70Ji1utOTgxtTSECUl96JvZk34QGfc0LAhnnriFVNLtlCOzSgmDnmqoFeD7clwNEKUtAOJRBvTpUqwHEjmhYm0erFoM2eXRcuS
# DATA OIsHCFor3anECD5DE/Dq/UpibqnRSuOGcm83kpxc/JAylAeG+KagjHKXAohNpop61ga9jh43cIBLbgLmcjdeT/qdtlBXA0E/hXsL
# DATA RX/AtmdXUl275L5kVXGlW5G75dGInSTDrw6jdh+jt7N3qXfwMfMKPDKN/e7M+XY8MiRyA0BdS3wrpCvHrj0hrfw08w06bJPJB/Di
# DATA 0reNxIahBWwsA7nqbKdePjz9i9KswjGIdasIrg9Kjm9AuUfar2/5jPUFqvZy5ZOcoTIJ/bbKPbF0P/BNk5z7mlibAznqGJCXOX9y
# DATA 5knF3hXnNlKWCz7UTZs0Z5D+feZxUucmOP8l6BoDUzN69tX5J8HZ7+HMiZc4F4F3BFABUljKg7buUV19jFrjr8++BW0lKI7/CCrj
# DATA b1Fd/hl34LcXmpkUzUQO9u3fg1v99jFk8CDlzNXrVJhz3LwpzxZ6i36bA1d8XTq1hZqk6GBqvfC75ZeTEicgi2AoWrXt0iabf0vV
# DATA qLx20I5z3PgP3LHI258UhXC0LCjIrXGMmYOks3JleXwwBXa2iXcK0sgp+l5rtcS20WoVjTfBxNhq8yuFUGn5CeYf1CE1IJO4M+RE
# DATA ALEQV6TFDPWVUo4grWfU75KWk8K2SHxisyz8Iqsf2dhY80VYN2iOk3Z2ZLGhCnAqwxEFfsqcMGh5RrEJ7XOYgGU67psaP2/3yqg4
# DATA wFZmDEK5jGEzEP13PIpqKmEYGhRr8h38A2/F+lQJvyqGcVJwUjV2aTIzvYPDUjLdIywOgA+R05fYzR3pDm8a1m/bbwIpWh6j/G3k
# DATA OTXkcJp6lw/hqzRdliyF13HMVIAkGwsWwP/WuP0jdM3l4l3vkcTG6RroaKP8Bg1Ugu1fiM96ldXUIc1t1IOpmmqQjKj1Dd2tZtbU
# DATA cvJFk6dZu41U+5sPU9F0oMPvfJLD75YBAK+oswT+UqYApeTX1NMSqwTM+2LSWmj3aLWQAlotYCqtVuhxPSV2k+olqTJz/CQ6np2X
# DATA A8wIkYP+OgY3o/Ds33Ar/5x275wGIcsKCXblNwOPyZRVziUyjHKOIkyrDTv6t+e/hUqgMDKowib/JZQO9VcCQYnPuTWQGAmr/hTf
# DATA /QgteSjDCZkARbpSIF77iBItga78H42c4diyF0C7aMvCOgGBFk6bNQjPIKcBgxSPKSVSYfG/RgDXVcZ/4UH1yuHfs+O/FhfuLt51
# DATA 838vLS29fh3/9R8b/7WlYd4xUUc0JgQO0u4n4r/iN8XmJJjlXm8CqbikkwNLe3G+GLAkarzMnthi/wQ/UvzlI8Iw++KffXzYhczI
# DATA 2EZ/XKfG4te6LZXYrWQ475lSU8nygmd5uQeAFb3JMRlwqxbksx3jXgh3F8LKz4bgQA/R03CQ+UD6tJNHu6lWDA2HIml3LRY1spEV
# DATA J9+oLt1pKlzpznAMCKoaBgiD0LVHK6V1M+AQFL5qwtoUh1L8pJcyAUjNjDCMa7BVf7C2vbP1fmjjO5nITlTuQX+4VwhvSmxXyzNZ
# DATA eoR4Kr5I5YbHgCWo2cHjsj5INolaHc8E50mb+wDqX9nYWk0mZIaSMqFo1ZwlHTHJXd4zdQY07pzqB1zSrjTSyV5d9wyoV5Q1IkKS
# DATA mLsmzWySMkxWNBt0N9FTb0ZxcgV+2n4Slb32UILrgAcBaJ+XmLeBjwV7gjxBTbRzw/JvDwivC44yp3n6qAX2l+po9lGAc0MMen+H
# DATA EFIG1itSMAQCQGGGpI+PmnmLbMIlO4WFYkmv+GEsTZre2dgA+Mr3kai3bbcoKkPG7fJx1MYgwy203S2jj7l2sR7uB+RDSnr/I7QN
# DATA MPeWYSjiwBc9a3ckxcqkdcSGHUDwrIWgiL7lOJchOzKv+3gbhxmeGnWnrxIbLNR42kMduvqZENZpzbEOU5I3sNIe1pJRvLWiEtWa
# DATA LgUlY8GFxdME/8KXvdEZhtK/140N64VlVEixYMj4h6IdoDAQlBxT6o17MpzZk8e+Xd6HoOGTxaXSvTunod8xEUrKy8JXNtZ3ltfW
# DATA 61uA2Vlf39mwNxJFyBcxotyEBpALvxge0tPpA74Yj+FTwnbTEzCfwvEwGLQ3nM980KcfV7EiM6q4SEjJaTIqFuUNZFYW1zLiLVKs
# DATA HHp3vECwjCcsBrz0aUANFYqMIzAIVeujjKnIFePjhQcyiqxAbjtBDMm4pIYqrmnGcDqGA49CROpBijmAns1x5xYl9yNyLVMB46EP
# DATA Tc7bR3ZiTPF4nvPB2aCHCXsBwB8W8+NTL7CgXrQelb/f8mOmTHFikz041skcKtloPJwaT2w2KguNt5cSjbRBBoebWA93NSVa0etk
# DATA TSOV0o9EKtFUA2Zia1OQDphnB4BM4qyup4rXKOM6wGVO3cO4InOhhgNTCZyEIMS8LCx5tyeFYhZWYt6UKQVfzhQz1pRGhnzv4XLi
# DATA +cWFhYViMRs+MXuANt4TW4g/V7LP+zdHbuJiTpB3YnYNWw5sWq6GHKYrBAJ0CDt1pQwqYm5msuRc6lmfDDM397D+YHmFZEtKc779
# DATA He9/ebdAiaHA9g4M1EUx1QJS4K6kZJfTmV1z7FbJkZAAwdPRCA/LMxqR1lJaCqkttAFrZ7b0ouGmRYVFcRAZyprWOBJiH5wVpGtE
# DATA VbojSqeJbA+8YlK613gByj9sBkRBeuC/4zumbLwY7QXmZNwzs+rSrh0GHEJGprocEc5KgdUyjXmEGS0lCg5v1vAyZhiG4amTlhYt
# DATA BwKPi8qUU5DWYDo6yEmlKrZDnYrJRDmeB9SWlkcV5W5XL3tA+Y4PJ5c5mFz1ocQNhd/X/jqWMG8sFPJZM3161roGhlUa8JNniERR
# DATA OTAGbHLWv15xWuGH59GyQNJBZ1bz1BqgmntdE49L3y3mi1T38vh8vmeXiEg3OaijmMTNwl6fKTI+jLGzKPM0ZdaJI3HauMBJI/8p
# DATA w/LzbiTz0Vzw9JE8ecCYGj8dfkZ5Beg04QfcvsxRwvAOV1rGcWHm4cI5d+Y4WrzkseJSR4q8x4mcR4mrO0ZkHg6u4Ixx8fNFit+f
# DATA Jo+5nCeR/KcQD0qIiSShjxyY/8LVTWtHLnFTsNI0wR1836JuvKLEMVRlzpArT68WwqKkhlc2WaNakHwWuSKZirVNhtSS4Kqbb0pr
# DATA WjOVS+5zcEZYPpH+UJh/NEu8QGp6tPZga3lnbWO9tb3xeGulHlqBttI7icOPRgRxo5m6mFv9PF1y58vk9iNIs0GwUJbREnc3KFzr
# DATA 0flJ2yzIFxOU/kotB9dOGQBcTir926O17UfLOyvvJC2IoFvn+gVfRuKmDUa6XNHsECJs/tl3L5SMqYc6aglIFqhBnhPR1Y6tL7Ju
# DATA 1IG2tGnGwjpKZnSjl8zU6CmC0BJKQThLeYRWOtWu2vQ0Y9ZJeRnrHAZuX6oJGcexQGWXOXM1QOI2MiLXt+qrYTpuaZ5Dk4uEk2fU
# DATA tutb766pVfgqChRxIPZ/NHuVCRlKWr5oN48hDk4MQbA3Hj6NUXk9mk7iylxCsml4Ipdu+hZOM5FO0qdhnZ2Z+hImfFcgSNmrpBZG
# DATA XJA58xiguSVkciACWhJJpNU0EA/joKl7khPZVmfca/B6wpayYCV/E2SLuQA4V8BcUlJJwxUxBrnm5Ix1XesBNI9+NM3tgduKaZ2z
# DATA KHL50f21B483Hm/TlOwsbz2o74QXyxFo9F0nClyQgfAJ3uXk2kLBgYoIMUSv6gnRU54A2orEl/Dsd6p8ZKYgCAtRgOsbTI/2lDoD
# DATA LdbIRwIGRmMMNqj9TQUrIhHBR9EYcBRixBRCxDFclBjFBhojZbYGjyPMtq1EcmwB151bK/GfRBlhWQKvQhthLKuEXdGojJl8roAw
# DATA GCETlK0iZFUJqD3pjIynYNb2IF/m4EDD9m6K6RPnb1xbMLnQIn4IGsVfY4YOtgxzorKSfgC8v3SjM8ApoUYTApSzizQl4Gdvfz9C
# DATA 9czapi79CAIuAawzaGM7K8E67hBCnAM6bg8Md0XIERoBXKGXSTgypLO+tfYlsbxnouIZGoj0CmapD6RAap0umIvwHukIHcZN9PCs
# DATA qSeTooN+zGyh8WoqD+MCTpTPI+sElMOjs/h0qYlQJ0x6lww8SzvmzwSkUjqA2VqP06sRoF8NdgSfVBMCC4ycfCRfldMH+9WTCFnv
# DATA OD7sjQCxdkBwR/Kg1WX8yYRlybdbmKPq3TP0A76dIyfWV9J44MnwDnEUbYjnbU2GSC0GKeQ0E+hFcQmk0bkUHE9l+2FjT8W1/qjk
# DATA 7/6U9GkJ7Wvkp2VcGY4dW6VqyysXtC+5RTlytkYETwcZTfEsLBazeJ1XEGWGKam7CNmFL+FdR5TngdyfBYzPF22YnWRmMzOrBFEw
# DATA XTajQ+lSgf5QdlRqlZkr2Y5JyuNPDJA9yKchbxR5+5q+iS8h7uleSDFPOsIZrrvmHiUlkeRcZoXZu+c4F/2FgSaploxlm9MK8lKm
# DATA Nq70ElH+BDLDFnA6SplOna5lSHqYJzfX5KEncUhPpCmV0ixcTyyhZJg5+dUarq/GoSulDfSKr2IthknniBKaZD2+vLO2fOklajib
# DATA JYwbGorBIlYbJYbL8WLPGBJu4iVUrRlOnunICphaVz/Il8FDRGY+tnvPe463RbN3npn+JLm8SHQvS6pB4XTQftLu9dt7BLISpumj
# DATA r+Q4ma6mpnZh8kRqYMjB2eLS3nDYN/3T1ZEkozyKXq5SPxtVccBrOv7rWKpupr6VVaz2/0kl+1MPSKo6Rbe7xwwJo0CWlySmCYA1
# DATA cM5d3CKOhoLfDQe9Dmbl5ucJsusQAC0TD/1IFeED0fIvlwsvFdvP3z4dOp79WxEaePX95IIpamljrJ8GQrKRKxLvZ6xMKM1BK/FC
# DATA 46d0ySon2Q573Wc0w0buyGLHGgtUQmFkqleXV99XPkK8q1oKbBVOrnXWOsJcC3eIc2DCa0fGJcnN+kNxnM6vr97YrJM1xFZb59Oz
# DATA a7QHq8WytSktooDlLMkEUB9s4cSRSJp2hRiET/VJZAisFAsQmz2KN4sLCwpxojPsD8eeYk07sUFyWW1VrWCwCoVu4WmjnDCp8ykm
# DATA Ra3kaL5S4xk3BS3JlSRVqaALc5c2VH0TcWIhTR9o8OTsKnBTNNpOIBQF0BV7E/EcqwMBigpMiNEIND6YuVQq+2bJB3+2GLA29KvG
# DATA MPWhuppGFc+RSz48087CZg7QFmyvrT+Q8K2ouVf6PpMUWd21gXGMYLnqtvtgJGLxE0yDiCiJ88RhLXElkFrdyWF7YugVYOq5RIwZ
# DATA BSoglcQBqMJQzzB5OixLgtAZHaWtpS2T4SBJVBjXsts9RqjmVF0BnJVW5GMkqohWtQjirAYgmOJeKOVVmgGrSxTKpg7ldnChIQLQ
# DATA dhOpDPcx8vOThGWba7RdZdC9SbbSE05o3dOqAFo2jthkHqnFeqKFVnMPoeJoGJzsDmg1Y3ZeHpPEebJ6e2FxYXdwamYdPxqKQykl
# DATA V6LONrhbTWrKE0H+R9bY4YIExT0nKDJ9ZUuYrY9deakAQG7hHRF0rGFqAiJ+nkFo8A0CBeQBs0tFcudy56NJZx6fm9cEQio6IAfq
# DATA YtFMEaOoRn8H1xXqlj2FGv4Yg4kF76rJNMBQuZwXzW5ViXLKr4TINCXwSpfCOT+gkW/AjtHWKeUkY5D1kd8ykVkEJcQtSnd+WnSy
# DATA ZPGb1mEGcyO1j6Q3lMm4PNm7UzjYO8vbrdX6Zn19tb6+I/mZ1ObkgIxOy1BPuemNqMGyH+3Yn6X+AljF6qx6ARhiF264qaNUcbr0
# DATA VFUN7W+dt1HIETZt9xkdi7ZzwIYU3HsozpziAPcmeyzJXTIQI2T6q79qZ/AIWIIIjiBTGSlXYjgGCEbeHgTGIOI+rJXGik9Aq5t4
# DATA AtxXTlMNIw+ROQ8w6lBMM7UYKdBAKeFgGF4cYVnD+mS/lv/52XDMqW/agMw25Brtu6khufnUgJeI7SWH/3a/RQ1wI3KNZhXJgqN+
# DATA Kw9FJ4+SKlEF2qeE+Orw3qzi9Hn1BKiiasbm8jrTQbnwxGnRt35O2R8MUEO7Fqz1fzzEbSqJ5Ia81ewYcwk6UCcFA73ID+rl4OKm
# DATA rI4MUpa4uZg0NFQZvKMWO2q5yH1qHlSsBnl+dduTKEGE3ub4/MlMvqsBD7nUhDEuMeleLXZy+Pl8fDOxFV6wHEpfhccHDBlPFsg7
# DATA dw6KN9Oteai/mMvwuFV/tCHO7qhVWNlYf3tt61HdAd+wF3fVcR2n9W7v0fYbjhJ03y8H+bzDMVtlAimjaS1lJb9K2yanucyEoHBb
# DATA pF5G8VsawuVVzp15EKW0kYzrOasyGqdZQzEdANR4XrKcYmZiFWf4Ev7MKUvDGyurssZaQguARjrnqVDIxeO2ulBMjavlEj2klGw7
# DATA ZK8FWQIJ26Rw4zYYhJJCbtM76qD3yCLm5Eautyr2Ok3DSjX2yJLBlUzgCgJLUQiaqOWW+4DUF7N634OrCkE7xED93HwW3qp3LZss
# DATA 5CJDMWN9u/LFBWqxxtEpxwUIThFNPFUYT00HdNBOxG7QYcZGL+BAooTByxtJldlL7innm0Crg2OjTve58kdizFRsXRwaNzMkw4TN
# DATA zYbMhZF0YXLNUAJN9coiArrEbk6nU7n1G5yymkj7pRhjVb5tQyOlgXFoiTinNG57TblyuSLRl0QAM33+k6J60a6HFU0mnrz0epfF
# DATA GHEAPoQdBXllPWMqLbS8brqGUrYoM+o4bS5LzKm1QnmzHcfsOCoJgsEC8cDTEb9hpMVv1OcgnmBHGgdiMQ06m7ZSJ2f4JydiahMe
# DATA Obn8MooXnVjXNVtm22KbqxXckW9VyPjvwHRlFs2G6O/QDQUhx7HBE00n1hbDd6xxgGsUEQbxV3Hv51Hwl8G9u3dv37uIN3p9/V1D
# DATA FtJOqeDJ0QNFdL8wDv/WEwZeKxihAeXmrd1K9u/iDyijSZa+DmJJKo8SiEnKYbNmOWya0+Q4aNqbF2VMI7qW+cBWHm/vtLYf399e
# DATA 2VrbxBChrfrj7Tr3DdQhVLRgHLsDZdF7uXAYsns6ITBmPDvHJVkyu/14UUvF8lIyvfN/WjNNDtUiTaM/F53XrpJlY2eICQ2kaR5g
# DATA MgfaWp1oqTBM9G7AeFHGcNGBRIfasbev6/NHwa8vF0Wd75SZEiCXMjZJRA5uTEM2pNngBjQdCEp7JVhhUDmRNGb0RJyR1+srvJD/
# DATA +vHalntaTmtDwvkApqabB6zD1vdfOGshvebNWZgp8GnJ7+aJOGpVVZvx4OVJpGWfGFPQQ7w5XE5PM3KqpU4qJHPOsXASzmNysITA
# DATA EY0nLea1LWascTIymdhF6SWSDbrWnPSBT5gHXGZzmnw5uSU0mICaRi4e5SHgOpPJ8XhMA/EulYZE78GGTyat9rzHi2V14711sfBX
# DATA 6637DzdWflJfFaMldjoQ1rFU8J8H0zH+mHPp3JfbU99Py+6ZQjFJutBp9eTm7r7neTQzhR9tg/ph3giK6RniLuQJiNKYuZppgIol
# DATA tyuqmUaKOd5gL5MzMK10X+ZIOtlyp9B+mi/RVB573p+RDS97dedYxN+FVevyVqoL28OyrFrfUVbCV2EvpoyncSRmUXzpH7+Jhz4j
# DATA nEhGw8QRxGfT3WG/D/UF5FBQmftPb/PxWbSuzpZ49dbBS1onr8aWaG3/V277Sm69N28WTkLXFCaRsmftTsgyk0KNPnKBc8Ysi1r+
# DATA bJWXt71dwq6QaSn7zvN4eZ0iZyWeNJ0iL2a/urhd7GXMNbmNFsmsehnq92RIRdKAYNnL7HtZBjguXBnWsJz8r6cZCy804CkmRgNO
# DATA /iWMZ5czI8lMgVyLk3E5M+/eVdiHLpuT79q2lGFb+r4TFqYyOjNfIdHVdGxrGB1BX8f+paB40lOp+D0cfiG9Q1wtZcGtrqjjDw23
# DATA c5/tIHkiQTAIpSMll9gaOaUMnx3XQglsEs5GLskJV8K4FD5MirmrOjPmGnoOibQMGTaMTI6oY2DE9jhU2oPO4XA824lzdW2rvgII
# DATA FuhDUn+0ufO+jqPsSXiAC9gyLKuMkuokpITRGSHyI0Bc0QBlxXpeos1oKwGnXRUjo0hH+eDmC4XZ2vipUSiRpBHeLmOV/YHDdltq
# DATA 2qtd9tQtL62jG4+W1xKqSrRb50dwJU16rz+hc1IfYqdrooAK40nLgyfPIlo15IzKOF+0qBlTxMCjyVMY+Zljc/rxVbcic+Yk+oKY
# DATA ub8S1NGq/3Rte2c7TCxFUt0wq0lXvRD7s/QuvX2r+0kqNz1+l3VMzThinhi0x53D3pOIT7ZcFrrdBsNBJ3pTJqA31GmvBtMBAidE
# DATA usYeZI1pDzgOIwJjCiWO2RvDstdOvlxfmkpGNeyCLtZG0bl0NAm2kA2S4FwBtmdCR3iKuSyylotUgfuEHLR5eYSfWs5g+vnsrpcI
# DATA jqs1/MAYCf1y51C8WMD3ihkY4FYqN/EIbx1af+9R1NcOJ5NRdV4DvVdvL1Com+9hmGa5DCpjDRPs0yElLdQls90WIM2JHb9rRCdW
# DATA wbNK0HxcBr/MUUTBmUJMRfVJNWhY7iCqqqKjeA9HiAsknt8PF5deryyI/y1WT+DqKYbIuJp6YjrwxokDFkHiVnk87Ke5l7glDQ8O
# DATA KLD5JOyOe5iOmIyUZakDGo6k/vAkPGo/K4PpHR5aXDgiHeSzMvc3vB2euhVQzGnnMOp8gCVMxNhBV8OVR6soXQqqQ56K/+5HgKRw
# DATA g+ddDwaMwjwaW4WsPE9l3ihWBPcZFMa1v5Th5pgSdVwZfvDWQnWxWKx0EJihUHSeELcYOUEUKCQaaPpdZPIc2KwvCN4GXEpcWFyi
# DATA YNTxpDWKxr0heNKFSwtxeHqatrnCiDfkZIlj3ExgDzja0VfbQn0ig9wTTkQ0Lcl5puh43TTeDty28WUZLMEQDCp1tqU2Ifuz9caJ
# DATA ekO04lS9BU2C7DkwWdrfkLvABeimubJFmrLWWkg6rkqK2ZeLOysmOmgY2GXkmcUE6GJ1qbK4WPmhEFFGvUEU5mAKyuAJo/NgY7V+
# DATA //EDePhIDF8Pzm2Tzqi2EOIoSn4QvrFQfQMZ3p07t6viP+Pr/LQ7QiqWEXE+fqOHCX3Cqr7ItOp4qGTKMoTBVufhX32NRqY6z3pg
# DATA y3udxkw2gUZKlyTJwiwHr53O4skkTJWlMCUOC656/7txv3O4l+1fXEUwlUKSUhwTthsFkJwXT/eKFmQFfTl9CZieVI9AU6OWqQxN
# DATA 1fvn0KB2Z2sU5OHM1m16FVG5bWKnbmQTIYvakHKM9ozJy6u8049jBBWSSX0ry+ODKazWTbxTkNB3oDBotcTstVpF482KoO9Wm18p
# DATA hCrCHWiWUJdrjVDp08saBppAWtC9PyQonwkfeliToe0v03Gk+HJ5Ou7zHT4NlAGYHHcwEKvU3q38KfGoIuiF4SPwJFnmoFVkXtM4
# DATA KgPf0b+oJJKNXMwDuRX6MBuaGSNTLgP5iqchCre2iSow6QBjSJemk73tQBSiRI/IgakJd60hssdD91j2tXdkpyGlop5hmWxVoc6R
# DATA AcUEe/B3EMRQ7Xos7sRo0sdn8Q88HWvEKfhVscEUvJTiokyg11p3ejSKC16AcSyXNBz41cAzx98mn4wGsSCvVjvu9HoMMc2yfD+r
# DATA hVFoKX7R6I4Pk5JNzAC6gunr5JiLwdNX4OUkz6WmEasWOC0o2dou8MVEzZXbnqKaC/WqY8HTQy+B4mcNMZ8X8Luy0NFLqU6Tnk7N
# DATA mAtc1hnUIQHAVGsvM+Euz8iozwVvdkfJ0LfReLNy5BKtMthWRoMMvGC3LXDx8hVrDmkCmPg90HOOAv8yCDOzHZK7u72XuuuL1Wos
# DATA GlTCuk0xfJmVKssYSNB4hHhe9dA/C+nwSKgrJ5wDQy2e3V25KRqZk1nhn5hYdNrs5l2I2dXqDbjqiL5gusiu+uKMaFZTrB0/AaKv
# DATA nKFTmlVMXyfkXkmp7SGmzfKj9G62xdNLrB29PSeBkxJ2iWQv1HBKE0VjoZldoSECpJ0tDXKXfvNXMVta/HK7qlGN0uZJlmxayiXC
# DATA VjbJacwtIeqKhrXQbNRqYZNaLViHrRa3COY47h0MpgisWICv7X5le+3BTn3rUSnQv995vGkmmqfr9KdABZQCTsVysyVOYsda15L0
# DATA fyHZe+7Szp8kLmwfx4JW61CLduUEDcvwSTQaR/u9Zxn+nzZUr5WmV4Ea5kqM6WmeOArHmBHdRXtOl2pEi87+OTj70/kvzj4/+8PZ
# DATA N+LfL4Pzj84/Fheei58vzv/vs88DuH7+sXjs7Nuzz86+Ovv6/Dfn/ygehfu/Dc6+gjvP8eWvz15UgrP/XzzzXBT34vxjePv52WdQ
# DATA /vlH1nMB/B8qfnH26dlz8eQ357+Cyv9ePPLl2dfB8uZaWVz9VpQFNT1/E9r1yfk/QUHi+qfi+2/Er+eiBU6Dn2ODRflnX5z9EV/G
# DATA AiruKZt0uMsrK/Xt7dbby2sPeUD+TZT1rWjU5+LvV1Barn5zpX/Cl78Uz1OlgVnc+a9xRN7Z2dncLutxKQXi8W+xF5+IIr/h778W
# DATA 1+m1j0SFv/GP3nMYvcAcKGc4zn8lO/An8fMj8RRM0b+IgaPHoLFfqeZbY3b+q8SYoct6620xVq1HENtzHwxGa+8u79Rx6P5nyuRh
# DATA B0W7/wA/5bR/AyMgLgLlPYf+kpUFOweNwEtGJxfuLSyIpv9/slg54vj7uWi46HGiwdIgqRuODXVI9Nuz353/Sswt0eBFyDLA5uGg
# DATA 4WD+kVv1O+zv5+Lr4r3gJ737qQ3T8QGedqUtnd+JL19AOz8Rz70o4V2s/msgzBfy93MeRiTAagD67bg6zz6H0bP20aiP3oCJxiGF
# DATA ctMsZvH/UA2iVYJUfw/EY7cMK/tcjOYnWPFH4mEsS8wbv/o1T9fX578GSncLQBr9E/bk12dfiGK+xJFoTydDs5Wn6UxZskF0odIc
# DATA WsgPZ/8qSoZpei64xIsE4/CsFJ7ML5ACYSX+MmNZi6//PTj7g5iTXyBtf40z8ZV46htBPi/Ofo93qO7fADsTZX2F0yupTHC1X4ki
# DATA RRPgrrgniPLjCmwaf3H9+fP7TPpCBjr+butYEJ97d+7gX/Fx/i4t3Vm8J6/x9dcXl+79RbDwfQzAFFRvosr/Q+f/xo0bK9F4QqHY
# DATA UcBOSiCFc15Zbfwm3WL0NNiSljjp6EVhEhi03TvC86zUBsvfVBDp8uQ1OD/J78N4DuOIwJrT7+0FfBkOF/KRsSpMi5TqyrH6Kljo
# DATA CM4Xc1QgS8eyQDpLlyzDVosuxqUATzSs5BZHgUEc9ws34WBQQpBTDsvdb/f6cG5jJl0LhSTyOfBIwet+gfxQ8sLNujgIAOcVPPfF
# DATA +d8ztwVWzbyS5TEQFnDj+BYeFDsjiWyWDPcCma2o4mMoSjz1FW7tz0MXmd4QuEXnC42QewJ+iNAXSOQIqdFq0CVxWGuPJtCb4XQC
# DATA F8niqFCt7xpuL4gjTnaBzrCblUXOGSEPknaFMK6kM6OmwNao3RsXDofxhOE89K0SJQ8ypy6uhcofkLyv5JtsbxFvg29a7wlFCOFh
# DATA 1SiyyOoaUbCBmI/nOetVO8YenNg6iJcoduYRRU3i73B3sDveXQhnqmjpwIKCDxAJb9FSvhQiRYDCHAiPIE6z+ChkDzwvvDj/ByAG
# DATA EDA/xVcElSTzTI8MJAnoVRICYHFh6U5wE//MbPC/J2mPRQOmYNV4EEFk40XfylLsREnuhSlaCpnjlyBcBo9691Wqv62o3UVPqCAe
# DATA uuwIpj76uym4x4BzOLjQTmPGrJUoxmD7ABqqKAJoEaGLOcZv4MUprpJqYu8YFP5FNdHWVQpmYT4QPru78EM0xg2G4OcA39A3Ixqg
# DATA SeWNe3fQwQYZhapW9mpDlLK9/VBGm8RBFzNWIaZpL0ZMAvAVmjBu/ptimYCaSEzk4OfReCizGlBwCT9PK1YlrNoLu8MoJnwDc9mE
# DATA 0hFyZk9g7YhfevHZfckZbGyi8iQ4pZeMQGL8DNgiUJEjm/8e1gLQFp3onme7bl5F+YoPwDjgKvfsFQWLC+kxQ1uIdU8G7dr2nquc
# DATA q5efpwvMlX0GhnMQSPh0zoSj7qewSxkjKriBuPIcj0DPE2eTHJzye2kFJ5QiWSLuEwmA+AAGQUt+4N+0Rf5cGrheDWCeJAxDHOwN
# DATA J4fB1vYyLtj6yur28ptig+IUOUfgIoh3j4bdab+HmDkGuxpN9/q9DiAaJ4hA3BJszKIHH79hZuYpaSRfF7ckPY3akOqEzL9xXJVl
# DATA Sn6pHY6Nxr1ScyrJXJX/ltBF6H0DtgMxDd8K2edjFHY+lroxVNj5hJ7zT6QfJphrvQOlVwta1rvkJeCMVaUbgSBTSKQyEmVV8DGY
# DATA 5NZk2IrFg4NuXMAKZXKwGiUHW2xC6klJGJXB8GlB0kZlOukUK/BLtOJoVJjBu1De+ypAvduXNAp8xPcJfnBW/yc4rX9D6s3n5/+I
# DATA KomPzn9rZ0Hy7IEqiGR0PFvgMixfabKX3lYvJ8bxdEZgypIYIk5Qx3wIZcQKD8l4ODeC09n/oKFDken32KjYkb2QoyjZyxCylKpH
# DATA DPBHgoa/Rq3Il2Gi6R6fYJ8XsPFCwg8YxgzouhBCjqzOodhxKqPoiOxHvSeQsBN+soDS7+p8VKb7B5ZiWE8oD6WsdR5uW7AnF8pT
# DATA fPa/UNn1OW6un1uCHgiAtjxrioTumIrX/4iHGzWqKCca8qzooERIH1nyGbU6GTXsMZvY+IAgQIoB+rlY8zhIxBmcPrcnw6Neh+ty
# DATA B06VY9lC2PyRv1rRNTfsNGuWDMRCLCtOiZobyUA2zmJlk156KGmi2yOnn24Umv0w+iTJ52UyJJn4lFAFISkSH9DFOgF95wjWeA2j
# DATA 78h1HmGI93vPamFl0o/LoWc2ES55GFf2u8D5C2Yl4dO9EA1LgqVH7SM3axZcY8NlomPGE/v9aXzohAFCffHxoFOQz4g+DIYFI5p7
# DATA GCuffJp0DHKndQmRin2jC8jdUGJMnSvm0Qo2Ly4cRZPDYbfEOAgOAp+ZopwesKLLZCZy40QIV5KHwnu337jjuQ38LPhvwcJw4fXX
# DATA s3js6vq22eaq4AViK/+DMnYYRz/gpmvra4pxBGgjkLYSZAv3xJnKwRwzVUkVQlphV0MNKSYx1MxXiXXATj84KISN7iBu7g7CW9hN
# DATA wztDzlfUx4zUkARDua2Kd5SPXjQ+6k0o9L5wAndanf5w2t3vt8GkP+qR1TtEwACaN/JCUA9xwh9696AzpNf4LTV1Ka/KFBDUTko4
# DATA 4TYiOuIkR57GgRhoJKIwe2MUq+QhoyaQ/NTTRrLtJ+iOIkYUWBz/GPMPlb+DCqlgwolZ+SXO/hmIQxluiYrEdnH+DyTAf42GXtx/
# DATA fscGkG/4QCdosKzUZ8/JkgmPhA4ynAn3J/vK8Dy5RYp/QZL+/OwLURlYrD7SBrhPcMMzFoNVP7O7y4QQWWyXSoMQ3crPhr1BYT88
# DATA +eAU7OdPwEufXFFK1vDL7B4VhFXE3LvMa8DZ3JDakIJKgWQ7OQRBnxLOpmKwgtnOj1iLEQBqJAYdhwY0ZOXWbrl568f6SsUEj2ye
# DATA LJUgcSiWNlt8SVPZ0qLRPP1QcAb0bw45QIJaG97Cv7dCjIVAqpcdMdPE4mz3Y40Oau+5uvDE4/Lr/JP2eL7f29OpgOfF5XlLLkx7
# DATA yJAVZZ4gxUWp6ltypm5hAEh4S7x2K0zGgdhhZEbeIVfbYfRNlByTOjq/9sTxEQtu1ZCl3AIuRtSNxRbzNrc8M3GS4cRknjXMIBnp
# DATA Fk9rBE5zY5nqRywELF2n6POQsM6j0u4cReUGEW+zoRBPASqIC5zNaxyiFVwHXR7+COfEj5HZ/dFidtwmEguoscn4cq3RxicyNdoX
# DATA WEyKB6L1+TM8or4Illce1ZW6N0ajt9jMRlFHHBDFJJLO5FnU2cakNn83HYJ/YwA6ky76OnYmpJuJD6N+X94n/YkQBNsj2sWwIzpG
# DATA cncXaGhXfEIjcvIGXbxhXnsNrr32GrfQoA9KTsUN5r9hcV7Swq1QBhHaCVLDxuNBbyJkjVUjEmIrsg1pOw+3zTPy7mB5X8gyNY74
# DATA Kg9BRIzYwy7gcGmubXfwXht2C++zyJusxnBIjmjPDgQSCCEpPhyK5x4/ascf1BaEdLc7UKNfuyEYHY3prfDGLiiJeKO6d+fOJQYI
# DATA F0+u4ZEDYwyKWFdi0Np96FNjB0oSb20MVtpCDu+2x7WbZfG/YOF2afFudWGhCnzK6vqWICyxb/486q5G/fbxdtSp3b4HT22CUj6G
# DATA w0BtIvZYLH+NLJtNGt2oe/+4ho2P1cA6Y+EJjblUVEyugBiJJUGRLCNU6ZlyhgI6wPgLwDch9d7kUMVqjqUka/iqNoxQDlMrLX6y
# DATA 3tDyZaVdHQNZKNObFSYSM1SgihqDr9hpM9fFKBkFcktZ45I3pUzLwZM1mVk5+aTF+adjHBT3LVBajfyhJY47qhpww43Z1Xa1K9K6
# DATA 3K5Y+q52BTVebTuSG9pk+sAm3JVHx5bTtFTVza7GdFW/WJ0GCRlVGyfQdkUKg6JkPoW2K6YI7S/YCU8lQdPsCYuaZvmX7gaRd9VK
# DATA zAvjpjZt8ZV2Qp+jMINJGtDW5OJcIVjF5FkxhWR43dmS6KvBT6JohJZKiV8UyK0YT9yQ03vQ6U8B7TwAz4y94SSMgz6gEfCBJK4k
# DATA s6Q3wklfBpHysqwag2mtZgr25E6ZxvCKFgqKvOStZ2Fdms/Y6TJpI+BhskAo/comEnSNJMyTfuzJ587yC/gpEWCb0ROUXay70GYf
# DATA xpNXZiHzwrfn/0DHx/P/To4ZeMBE4zwcMMXO7KQAIjd0UWXDakyz+KZ5C1rSzOFGPsO72+9eDVt3wtPaUoxcyvsarO8/I8ASTODK
# DATA KjISycTLT3pwXDH4gU45KBFIoqA/PKg4Lvvh2b8aji1iRKviAGX4NSIkn849GlHbdc9ZtxuaLjHssIguNmvrayXtUCH+z+Z2iNiF
# DATA jtSMVGrpTpeL/ye6KE73n7YOpu1x9zv0Asz2/1tcuntvyfb/W1y4vbhw7f/3Pfn/7URg226Pe30AfIjB0AJ5QxmH6PHb7wkpFrPp
# DATA 8nZUIv17b0BJZ8ESMaYE08dZLoD7ncGkfwF/v/hwOumpFyhe5mIegPwbsIukggsddijCa4bfHLn9+b3jxObvOMrduZvtdRENntRO
# DATA bt4cxjJJgNhfH660lh+iy/yKofCd6We3RR6Nxj4GPmKfkVXz/CM4besIiBfS5obhGOLf38JF8YqY1jcDDz/dF0LXU8CpOvsUfGQw
# DATA nuCT89+EM334xJi1jO1Q5gOREISHPTRTGoO8ibYbC13LRvpl6zW8WXnaFgxaDvbdOwt5ADXpzQkoqwfQomJ6QgFPJYsLCZh9o/E7
# DATA 9FT92chGq9OFfdDr910gSV1LljnNNqTRKVMrmKQdJ1U7naSPbP00mGLR+vox6tCBHL5WAUKCTLSF+yUseWKb8VrywKhG5m+zfOxx
# DATA Pmvffy1j3zjaGw4nLclOC2LYSqwi60zE8UgsMiHRDPtCkqmxyiWh+i3DWMsSQAKaDnqTWqqCJvEi4sNqVZamPKr3SmjvK8sPIycF
# DATA cv253CuO2uMPULNOLxHqC4FlhKx53EG0PDHcZXTw+tlwTyxw0WnA5hsNn4qX+sM4huHr9z6IpKJSnMUm4/Yg7sG2hwdLV/MoRvHl
# DATA 1Y7MCWDqSmkqMpwoXITO7i2aIUZN6hChPUpVaCrEAshT0e1RVtbJYR39KGoyvQeNYJHSWu0OUvWGdomm5hBA5XhURCE3As6ZK/bC
# DATA 9l4/MrSMm8N4UpufxuP5vd5gfnwUlPeDRDOsatJUdIgIVZ7CAchQ0xnaSvSINxZUSCnUBdnDUV+qxBJPUZNDWksVzHNuzRO1EtJG
# DATA oNAka5X+PLyVUZBvlYlzBitAoTzqyg2yFFDQsmgahyFEYvjEOZx/PT3sdQ5rJDNV8EdJSmVm4jDxOiELYvYpkoZ4K8XSxE35DUAY
# DATA 7T2dcIL3n4qHsIZCKH7YZgZxIbGDc4H2Vs8OzTUaa+RzEimnmfTHwxsVdOWLYTugRCTTGPKK05BbFoqMermdGSV6yvPxtn/3iVTs
# DATA +PQtRyN/xj5Sgqe9KaVnIxzvTxQLfPYNj6G0hajh5QtlMUbWI4Io3YfEJXsmZGGsIVFPzegWRzg6XFs6Sn+K3SLRUl0Ex003sJjG
# DATA Qjl+JDvS7cXt8VEL+C94UDCpItHZe2DRtwkyZLVYjAFq2jxbnxe7lFn/suAxsnyZSg5kC9C5gQpDCsGVYDkAOU5wMImSOgbUVfTj
# DATA BVVFP+ixA77BMrou5G1n2O8zwFK5jLsxto14e7ks2A/RXA1xITWjE/dwh4G0IiNBPce15U5nOm530HaxCNoyWjg6G7nkVM2iN3WG
# DATA XGnGCzARxhuz1k9CtjE0mthYce47EuP19DAaMNg8B4+1e31Dc+lvjN1606SawSVyruI0ktfLFt3C2Qv5F2LxvoDw109t2j77/M2A
# DATA /JPQp/lLaYFNFWGQH/ANefFbKALMpOAUjR6QFhitWhmFoj1e5pbE2GG4BgChTtl0vnOMtpxIZN53mZZCOEOIA3ZNtWirDjDXq/Wt
# DATA XOBfXAx1Ka7wz8ZitamwqOS16mIT1K6Ash82SY9o3jdZpiyVWSYFi3ExC03HbD5L9NVOb8/PfocO7kBFScv4V0rLX0y48YXzYtod
# DATA AR18CCr9YeeDxLkMHOERwmTAJ0jxa6O1slVf3gk+pB9bq+9tye/rG29vPHy48Z4lqRB6vxAbx9MRQOFIfJL9MZxeHMdWxMp3wE/W
# DATA 1ndM7JNsLJQkHopMA6DfaK09WHeVtj+JjveGQjxaky0tFLMhWS7UKj9CizEqbPiefSyFaTLGDBRg4rQpLhbgnxJfAWCVVv2nGZrp
# DATA hCyoAcle3sKQGMwMsJhQCTEo4Ij/MJz1zXT+9y2iIZz/A0bcEK/0a6NC2+xhLifD8HExe0YG2I3f5GDWqowOpu0Cg3n/CdVqv0rV
# DATA oXk6KCWK8M/NxkCJasrtA3BF/I5MAJn6/8WFu/fu3Hb1/68vXMf/fy+fV19RB2/IQD46nhwOB7fnbty48ZBTt0MmIKIS6aRWgXXC
# DATA qd4pjTtmOEA4OMhrMB5ODw5RIlRSc27DwGE7BoOA+nnU7pClAIBfUI8BWw7dBL0vILNsQUxwPHlHsMb+VcALCBFSfQdXqwlVm258
# DATA AJ5hWRuwsum4L+qqjKl1sk5ubAluw8YxpxpAvMeoRTs8IDax9w5jns9RdnI0qLO9voWu/kKSM3IkzK08XIMTE855HyaYVC5Swgjn
# DATA VjbWd4QgVt8CrK2drY2H+LgthoAydTzsh3Pb9a1311bq9hmMQeqQYpQace7x+tpOa2tjY0fLNj5nsbnNx1uQwgMSkaaUWX6yKGre
# DATA WX5Q38YQKdRicHaX7vDpABU5GClFSSYZhpayXoSc2vOYXwBnjt5ATCWD1vb25Z2OIOeBeKE492j5p62HGw9a99/fwSqNsHmltqUU
# DATA UuPhgRjrmLPjjOVMC4ICDEVEsy8F0RMdHiNWxSaET8aHwR6Y2MQ6EuMwomfiEmf3kHKpFKNjPCa3nwZMhjISHNYYnd+I4mqg1Gz1
# DATA IOMjXmBlFB257QQbVh5V9HCB5aMQs3nG51ltYqQTZO0Mu3CI+mQWc9kIqX/QD6UpbIzyDiIZCM0TLUrBMdFJfTiHFs064cjDETPq
# DATA JjU3j5Fuktl9HmzVt7dtsdvpMOVIkfOKKgXZLyfn5mAIajGMAIV/Cp7ztyzGGmFtNWDJB5DP14eTt4EcnGgyo4CTEEcJ/XMoswb+
# DATA RXVq1F0GjG/RIjhRIyUBkjqCpDOUS2xAyYt18qQ3RF2crKDBpTcVegG8JJiFWFIRpqEBHiQINZbaEAAOJK8mQbBgPtS+ULDwngr5
# DATA MlZIBTSnFTAgPytgTRBBa12VjSome98wetFsyAfB9emo/aywUMKpKLt90SPTLCaKrBBnobbUeETt12qiVHoRlzHOITilQYjC7rOF
# DATA hfLus8X93Wev74svP9xvcso0fLYozqBLC805uxM8MdDugufqraBxErb1PGJJAKNPTIQeFL/x72mz2Cgv3am6dXAWwmXKMi8KmvNl
# DATA 7sOchvyOz6eVSnG5G/l3VR2Gk+QFtmM8PpfQ1PpTvXrXy+wF6vA8Y6HaJwx1pjA9rKQ3VTG9jf6VjmQrrjtU7Kwnpb0Y9SOOttID
# DATA NjpEmHT2/uRHQh5g2OUpQbdqiM16k1w1YeWGbAPgG57J4nmTFV0T1cVu5ljUEcjlB5s0F2ktStd/D7BaiakLzq3fxtO6vEzj1sBx
# DATA qza9aRr1EKA7SoGXezw9KqhCG1hgM7NswRwKM3lEMZlqFJ0zVCNqwULV6/LhzhVnAuujSREsL8pnrtuLR/32cdDGiLo25GYIbiwE
# DATA DDZwo+L6H2STrOEVmEhlK0RVg5T15pEgULmRrMFYQd4mJOtbwaK8sSKGHvhOPxoUaFx9GTyQdLcnmFHDepYT1zH54wEbq3DTOkXj
# DATA DvG3xYUFzztEANS4m/jMvFmL26TY2BaNJaMvU/oNySyrfhbqFBr126MYUpzgbImXLKosGPXsC3KID6kikoeeAhF6W4LbVzHRA4gI
# DATA P4KGbEnqMuqVl8ztPrmlnAp23ukLUrDkIcPJUiqLBbEQ45cIH/3hATN99nTgPRdypkKqIk9GTslVMOVFMidk3ujKtQE63isEL1Gc
# DATA LiVHMraLpV9jGdBMN6PC7/e7fvXqe1sb6w/flzpVS9la/+nKw0xlawKhQIliwCeTWTKrLmNVz0NQLjQeTglW9Jk7VXryKgRXJMMu
# DATA 1WUrwSj5/eo7FDzuARyQz1gJdNNQEcSIdPqQwni/6/pBGVxKq1b3uxzXn6TLFlJ3gQ5AfLaCOI+JDgLlwxFJO4WwATIC5dWbjPdx
# DATA Bw9fe7/82lH5te7Oa+9UX3tUfW37b0Jy7ascHNEej2JEE70S6BwCKbPgF1VFXhKhiqgNp5P98hsQjQo9j2shu3lIGYTbJD2Pkt1i
# DATA NCamtMhYnzbR5KLK5c3N+vqqS4qpDlZquEGjSi2tug7wKeMfMgQ12YYkrrhSTkMeLeXZQTeLeUsWJ3AIkwTEPTgyZVOYwcQo75xE
# DATA t0qwMrksUocYByeVEzID/H5HihcI3LL4LPOr7KExxVkaIak0MXqH7m7a4nNFnN06h4NG5fH68rtiGJbvP6yHqSxYtiU5NbNMX1ur
# DATA 5iqQdK9/ryOmfT5Hw7GEFcGgJ3uWjwQPYAgk9BsEzAx6zuM36DihVLZba9tb9QcFWYjE2kiNYskxivoEMB102nTQMMtnqA9LsWUb
# DATA 5aj1cRR9IAWaxPtl+32ni6Ceqsly4LRRsJ/20GiqASe7xxQMjC8qDAfZb7MkaI/4F4zJE3R6K+whz24s0YFFPdGowmNjIbV1+REQ
# DATA gOkhcP3mchg8LJ3VZ7QmGnT5JAODDNlmC+OwDB9g1IBoEDRvMih98JP6+3grJM9zPc570UFvMEgp6H79wdp67qIAvYDaBFs+Anro
# DATA 0kH5hjfJ00LIBT/Sd+U1h155oMLGVn11eWWnvhoYbWjiHiyeaHC5gO1UZPWFOP4IHhVrTCtrzfNdCQiVPMdaBi06vTYoj4k8fl9U
# DATA AaCOT2bu5VpwImukzJ0lxRk5L6v86Um1x2IOZSE0eKq8JA/9oFWGqjB3orxZOegP9wrhTanUaFTv3QF9ET6knvLWHAsJJfH27SUN
# DATA HUZVgvjJlWdoExDExVYl4DsJVmeYWfEdOvIYYjxu6x5+Z4w3uJGQWQOLaBivN4vFKz8ow1joPciQxntR1pB4NyRfwuRLbU8vs0Wl
# DATA 7Tqp+1XGNsT4HJPeYBrNeQJdjBTW6fw/J/s0T0eEloq0WQHmDOciwe3+dje+WXirGj0D49hufKv4VoEhYVpNAz2mebMoHqzBw5Wb
# DATA xR/YWavBWFN5VKz6dT6asxL3+RDo5Kkg9Q+Rr3zIUt6HOjDyQ8BYeuuD6PhD2DJBSQYxyx/G7f7kw26M0AHQmcZiE2teSxllucTo
# DATA 4aWm4fGGKbp3b+yGYdH7qmg4KESwhGLwl7XgTjU1QMnhqfSOu6YSgmRiwVAxiCIyBG1G4YTaj+hP+A1uMXf38AViA7gBOU0/RczI
# DATA mrhakkgvdKI31iLtN/BH+dRTXSVjE2rKGBTexqUKv/BW76hYaE8nh2KJ/xxViYJQGtVak4hrTxBANP5QTGSvUwQa290GTJpxuLto
# DATA lG1uqm4NIdchCmvcEDzrrd09izjF9e36ylZ958PN5e3t9za2Vj/EdC8f8rbZekvsmx+KB1br6ztryw8/XN5co2vLj3fe2dha+5tl
# DATA SItUdAvlylRnio2/3R3vDpq3wvBiHZgtVDR2493t5s23RK2zRJkPf1AMS6nCQVYzdvei478yOmlCQKX93gttGsgqvwCwPOL1Jv8V
# DATA ZdyqlJs3q/PzMHTx/I+rzVtV+ta89ePEGP44u/XPFvd2G42F8lvNm42gPC/+/XH5/5LWosR7EtKrc9getzsQYI3APOqXWE/4JChI
# DATA zYsQHzEJQW4TTEq/jYvp9lJAPo7WjVdqweLS61kiqxLoVvm4GHDOzpiivtvxhJDcK8HOYaQUtpbqjjSV4DlCWO3oVlEBGD6WB20t
# DATA tTz5iaOw/EqZeyekG4Y3AHJENhYuye+nfLjtA2LvpKUcUVrsp1LQFvgtMoIHR9MJeB8HD/EVxKAvQTsHgh1NsMHgPUFOAuJne0LA
# DATA 88GkfWCY3kfDuMdHZR3tSSLPVv3R+vIKpJzaqm9ubK/tbGy9T3mBJ5Oj9mBeod6UVXNd+1kqNpqg83nnN9Cmak4+o/hW/WF9ebuu
# DATA oj2lWY+dVgpa8RTKRExip6scCKlkugcutfNY4/yJrvh0XnoGzdNcvKXcOlroulE7cb30Tw0neMIpi2sn4XIH9iFQi4ADBwSkAD7q
# DATA k0GXq7+FEm0JMreLcssrbCCsgkBe7sC10BOjGz4WVFhePuC82HoKzHNEeEpvGo6f7L1TUE4eRsoMEMLGUTwaDuIocQLl6yQTLd29
# DATA x54kcMRUcw3bn3gcrOL6iUtNII68jWYCBZtEZWzDKrcuoF5ehmLEUsA+YjGM6tE+QKWWpuSCU6t4grd+9hVxyPzJblfwdPkP8Mn2
# DATA gROtObbr7I7b+2Br6cVYHqbWTDw0Eju6TE1tPXmZjnNeB+gLeKFbYV98jRmSfJLEm2rKTJgCkX9UrEERWy7+Lb4lhscseUYn3q1v
# DATA bQupQSnfxnjunkwF6y4ctUeAqMrlSdBzyOSlUZIGxwV4Ceh08c7rd964fe/O62TJgKtiJ8IiL9MWHjtq0q2gsFAqinVQuBOUcXVQ
# DATA uTps1nKnqWZabPzHLq9PN2rCxymAwqzx4wBhXM6AnXvXWsWIKy1RdXMNw/YOJCJkqmL531i9FiK/n2jyL16zLh5wLIOHlT0pLkSp
# DATA oJRGfv748doqv4riBX7NubL++nF9eye9XbG4NDLdUFoyYv5I7DryFye5VVDA1Rneb+wA4XECmzNwt8Vv20Qm+pyle8qvEH+8vr38
# DATA dr21ubzzTmi1KJ9dUz6csGomvfr0mClK0oNlQLPSNdQeu2hY+vl0QCyDSFRRJVRTuZZMoyL1vbHQdJR+FCyKZjkzPbh6o0h8fXlz
# DATA s0VHKRSrfRhf4OlcC6gnDJ9l6pOUosbqmxFCAXoIW+X6t7rWGhwh9gHh8+TenVOpaWANQ7JLUhGAMLmUB8gAkGU2Qk+D3vX2UiYR
# DATA PVrb3l5bfyAHgHdl0FIA5utRu1MZRE+5OAX/WwrY67Yk3a8r8WFbSB4ojXV7ByD6FT2+Y+l0XxLiOyldq1T9qYPiLQsCmiqYC7eY
# DATA yGPAM2RIfbGJIMguxgoZvCEBB8E9EEO19cyB8wqijrEju+AkjAlYCJ8M+9OjCByBG5aLoPKObODrpIrCb5C8iUrs7XuVKwVjCeCT
# DATA zJwpjxNckDISgiai61fCARtYTN7SlQIl6cYtGys38mpYFFLJUrPYNDQ9ahmK2TsewcEr3OsNTIhHAoRjZlPUgI/VZJXsXt2COAFx
# DATA H1jV6ZzPe8H0MoCtoiEb0vRFb1r0zlW1Hm08Xt+Bit9+uLay40mGxsU7hjucPan3krX6KN3eWiQisFGBHBLUu5te0io/RVoC9ZQX
# DATA YQWxT1+V5FLwaUcXQTErvS7CEbCTZRXNuRfN+8RTxwnDZSFBiJpY/nmaBHwFwN2o2+KNFDeG7vRoFBekPbqYimrBAduFGZivoCQQ
# DATA R3wgbMhVHBSIv6DeQLp1SnQLFwvXAaRIAt7GPVBMmBi3KgCGg1+C8n00vRtdo+gKX7/QEYQiYvElc3TgFuo4Eo0C8A6oejgos2fC
# DATA 7oCvISytDcebH+vCR7o68mI+4ICNEgefu1ObSB2psQWSUBklwo8wRJDs1xWGRlguD4ZPxRduzYVLGtNIpZYgDwUIkCIkWNDJT45Z
# DATA YDQkF0MDBAC4gHnWB451rPKeCl6Im9qbku4gprPdDSaAHUPbatQWWzYOt9IBpYqYKvFA+saZkYbAEjWlbPpSAqbE1qS6PIxKx2Vo
# DATA 6dEEe80UzOQ1HnGxD0Sm3JglrnHDbi8FP6rZAlAtuLPww3sKs/xQ2xRYN0o4xrtjhNhBfRC454fN4p+R3CRTNiRlJOWjiRqpqorJ
# DATA brV6YsW2WqIJ/X2yLZsRy+JiJZ3s1CP6iKPfMM85qjoUubCupCO8cY4wy3T3PaOw9pOI251QTVjDklUev+vEJ+iQddKXdpNtRoN2
# DATA zW21a3HnfPKOt3tPhnYx9CwIAeClTRFObPgPlN2cnhKsVbbGDz9hEd76xk5rbV0cxB+CN5iuWqqJqORGyL89MB2JJ/SwgEMXE4xU
# DATA U4IbgHkenh0vpnDnwJnel3FKHjBxYIlyEj4AmTFiV+DpJO0DgZwWqb91Q7bEkIQZoMRJ/caIg4FSFHGhOuwt3YH0I/B4Ptctv7rD
# DATA HdTU1VYIoSrsH06NG+biH3weiu96ApyGZc8C07HlhqgWqeGLqOkafVmSS10DeTqRs5U+Jo4wii1afteQEIccC6AIx5HJdfKAD4DF
# DATA 5ZsbKLohxHUM6fLPEM+SKNOOA8IwRzFm0wgPYDLgkQ54RvxRUNbvmoEEC6B4fH1pISVOBd7huDessSbjJ9kXoyYodKe+tfV4c8fi
# DATA TKrJ2DNRCsGOCwmqqtoBSOFmYgGT8ERXzKQG3F117kB72AGoZkIHYHx2gKS/aSpgyjIujjg4heb81NiukuHVzEQ7h+1BknuizhgJ
# DATA AJE9yIQACuN2hzBxvBxG3kSdqcE404K5suS6zVVwELj/ePv9hP/nsS+QiryHk92sAOLloRDfej+PzBVI/S76JsNXyir+SXPpTO+I
# DATA 4epMPp3ko2wu+hY5G9J0EGdWtKQ2uYvubDpUVQUXy/OFRFkyjhxCZj8Yt7tRjr09ncMjw/FyKtE1VEKY408dFRLF8Gmr24sRt8yC
# DATA Wkp0BEIIZTuRXUCFRFpH7YEorks2LyTWmf3YXH5Qbz1ae7CFLibYnbUtiyekrgH4mbIC6NZ3Sv/sTZ5755y9eAx1oC+GOyU+J7n3
# DATA 1jL2Xu/LmmXixq1+pnt1XVjkcBiErH92xy6xYdkFOLvWjzJ2rQvNf/4dQzmyufIXbRQQUEdh9noeqibrMSa3qoVtra/To2LGIhpj
# DATA 4urd7DXpidh28mukUmyKKoWwGDORClmnVkaYNwADNAAMTWiOA0vK9mshxXsKxFCrtqhAdYPRlx61n4ESDGgAHnDVc/jSfVD+oFIu
# DATA tT4GqYNdRYt9JZZOIVNWNOb64UKvG0pGKy6B6KD2E0u7ZDl6+IitcEmsKovwZghm4ri4tdNSEUQsL9WSoU5zfndPtbPkFNU9D47D
# DATA Mp98ys2T2/dOd/lBX1TXBUg4ZYlbHXYCTWQwFADU2sICTLIlK1xSQLjyE+GFWPOlNzFnUy5WZxwwk9tYnrMjGf0TIAagH2GmlyaC
# DATA WpfBPdBRS8mYtkJOKi26BbY644ijn1Aimc0sKToPkVB0wJ+xXiC3Dbsh5lsQSeq22wUsxc8CGuoY1GRUJ/G76BFIUiMMcdHItVsz
# DATA h0/vXAru25hCQ9Qo+o99Vyy6qtHX8qscA92Wpk8OuRKJ96Uk3ys/R7yU+ObbPJQY9jI8mRyjPBGuKm08AbY2Vh6u6b4l06/SjitV
# DATA lYhrAz6hYTNjNtEfggumuUwrF9ekqVxQ35v+ndCRjW5S0he/THAMDgUwQN3eoGa8uVp/d/3xw4d4B+QCuf4o35T66RMhXl9cWPDL
# DATA 4BnLemXj0ebD+g7u/PbSzkcPGlpGyhM6U/oF46guJ+H09k0m6CcnDpAnmIDZQyTD5cV3KYJcSrDC9b6xWef17hU4mDMZoB5NDx5Q
# DATA jjVmWVumCX1mplrdj/3jOWilgIygbvDegpu4BvMBtEi7yf0kdb29fpLA6wmdO4tTdiH20LQxqWFthrG3FzM6un1YgSY09Uq6WzQy
# DATA JiE4j1fpBjUmCQ7webpCDAroVKABevpRW7QQ4Mz2xsOnMSQnZq0FQM8ABUyi/nHFzy3T1CGpB/70m7msLOmCm0UeHkuMGC5j6quZ
# DATA biTWKmLYevZOyaFFBm2+XDY1g1CL2XVil9GKaO9OyTxO0/GYIw/hHW0WvGCIaDGtWK8u+eZNznkZtp+IzqObQ1W9xK7l7FyjmqTd
# DATA bvjB5EFW4ZqJh1wQNkPGokE5Nc1+HXnugWRTbqgcGZgfJqiN7MyYyLHVKvQGg8gXlIvXMU6U4Q7IVVo6Wrs2XMYBRcDyUhKE3ALM
# DATA cUFyYEBveeQWr+juImzrdjo426K2AmJKwdiQcGHcX79fzNSKeQV2mYcMKhai1tpGipbJHr/M3c0aZovqPI1Knm54Lp+hzwCWVQpu
# DATA tvwBrrqqC7eY63+I50trQ1NaeunrkDx7050WuvKXjJO4jqVAR5NS6tH88lrnFLXLLPbqN2TP0uVaGoqX0mde0tKe1cDUxs1CF7xU
# DATA B5RjE806uPPI2XYZdr6qwH1ivf5efcup6NVgYxApTF0UNH42FB1t94Efx9P9/V6nh45dENcnYxQhRAu0DjAqbXGAO+zFCGqTCEU3
# DATA gbpMjsfoCgqPUsIsVPPzMCZ2C6arAS5QBsplsVrGK1x6MzUE/OWRvbIRvnKeGVLKzVC6K89XOjD5FOnS9VVr211/VmY9/j5dShGf
# DATA Kol8P+r3NFV3QiXvd4ApparhZ+rsvx/VvKmV/3NRweeSca9SIT/DeQkCzq2HLqSGzyTgq1K+G3r3y2jcXb112o7+0n5nubDJM3TW
# DATA vcH+0KeZ57DSLLhwHYlECEC5y4gPL6jnhvumCcGnXZ9BcsUrUZxjK1h7PpuEr1hx3vLb6A21JlHZQTWnOg41TVrFzkMWdYn5slod
# DATA W2PvSugGBqRfM0bav39TlJqbNdoAEdjY2OF4HIuL6idYEPurjfvWPmniEGAQc2tt/e2N1ttigXN5QNnF1HgSTwH19Z2t980SkLAd
# DATA By5nmmhPh0nSORzmLnT+t9ennYPBID7dczNXxNm/6cQ9lNvn0/NfYV6uj+Cn5cGQci6SKQFrGTATuRTPpNwWAgC0ryzD0h1duSq8
# DATA iRGFNYgqzBPyM1NjjbTM6mr87ttrf5imqtYgA9qUiPST8jR6pnc1TECDeIFaIH4kJOUOTa/7CwfzHCla92+8KxPT6Gk6UV9Pq5zY
# DATA 5kQWeKpCPMQrfM+/gE93BzdUCEB6O3xZpY2NKdGh4Ef6KOStt3ghVx+5MOGAtFVfXn0/vEhTLnQsu8TxzHKwZypQk6NZ5Ss1PXuX
# DATA dHQyQRo8tSObSkTZgFCg7sw6GV26+leD+6RVhvooxS7i4h+1j+G4hRmX2sEgAtz4EWWJ0XmWKnMztbOKnnlAa366kioa+ZQkAyXs
# DATA YnHpbPA74s7/rJmxlWMNsspVIVcn5Jn7/Ozr818HtJPKVlM6mHx8V59g9tpCsioZW5dhxZQAj35ubBoHvy+2nErP7nKFJeSf9gsR
# DATA NGNztB6tbT9a3ll5J3yZWebESjDJ/3r2u2S21C8wUyqk0/slpRAMZ0zqzONaHpPnLFHPMbtmC3n+olN1PlSvJ9tJ0uknOxVRcWbx
# DATA bvYcJ/+DkUbHddicnU4n27/AbxmwE41ASJyZo8jb6tMUcfkShp1MbdR3agR/FVHS+OhBGDIQRBighr0b7B1TjOlo2BtMKsGmGAQI
# DATA JA42UdEyP4gmcMj2lMrKBohOHZbwfCPqCDrDEeQ1U4rObq99MBjGk14HVJiTIe0vHZkW/VIm+xR7fMuEsM+vBjWWw0zT16V5UYL8
# DATA ybeZayYcDr0p5QqvT+Fp36QyNpm0bO4q6TlBy6i4pknBAPzt97d36o9am8srP4GMKdKzSRwENx/vhFk99eZNNdbACu48m/YyGHSJ
# DATA ABwj/et3s2rC8Z+VsdXYpmTCVj71ehVWl1Lv8cC5AW9OIvTL+YfkkqDgOCUV70e9WAzCgQ3+k1AppT6tcsAMes+2EX+xYOa4rOwc
# DATA UkrEg0e9Z2uDkpUAs4IvIa+iV2V6AAQGaE3w1dhUzoA2EKw9vOJcFxexGwwoGrwUtLtdXu/xdCRahZEg6sWi5x1Ab+HTaeFuwibp
# DATA KVvBR4m2FzDmnttCQ8L5Qwv+tKJFM+8AscMjUaYohlWdCfOqtQgJkWDUP5axZGIJlBBDzHlrb9g9tnE18CF14vTYI6JBtyVxBQvw
# DATA VNpDBKZYCFcIQrMMgBgyI6YEVPQoKT0FWBCLJYRYRLSFMG/VD6PBwURK3GDMgn67/qb4un479vX+KRqmScTAMqwhP8TJS6M/MzA+
# DATA m6hMOAAtnhFuQx7keZ8pGmEFQDRtj6MWowVga7i3jI9gghITRIL45z4CEuPJB2soplt2cd9DyruzcBsELGneCt/e2Lq/trpaXw9P
# DATA c6h45elCZiMFH80H9R3ytsU7pGaGfLEkR4TZ9nDdsCXANKNxY184f4hsjvopHUEMgk8hnAclN4X2z6f62Wa1RmmxoWiywjplNq+2
# DATA pQdRakMlOmNKe+jNpoR3ms/GBSf8RDgdLn13EWTpY4rVI/o5fVu4/DASwXE078VbQ6HkL1m75Y5MUbCXon1P5HHOlm1ubL9s0/rI
# DATA kRWFGUyoBQkck5y70cwkMS6PsKVVmKfF23bG7UG8H43LddjcKFaQ1W/8tqCMSi8WzLE30aq5heBHcGop6GdQZWmD5F4ZMTPOp4GA
# DATA SLOH+w7CfjptKWa6YxgiLJQsEeFwfCaMF/oKuEAg3gnGxTMu2Vb0pIfqhdPve8n6CBNb+pLEiYtvvt2heMr/mlS5dPfefyGihBnz
# DATA YDjo0LDvgjY1p+b4f2hQQ7alSWK0FSskL+l2NfOT/dKl9oZUIiex8Jq8/zOQt63G/Z4I26TphG3mKug4Xaa2Dgd3rMMBmO7e3ni8
# DATA vuoeDr5TtajVoB+SB49SAMFyMn1LSd9zR+xTWWok3adL6JLceTTGojtsCXkQ4OGsM6Z5H3iC/wFSq0jHHJqmpNc8PKUQAY1XFFQf
# DATA krBx3Y8F6Lzss3a69/FnYXbYMmMKbm+s/KRuUrlZnuUxih43pvJpIhVQ5KJTkmoYwlzHh6reYiXQ9T3TMYEVVfintT/EZEGYYLUH
# DATA /vCcXBPoqNUCKabVCmXW43GMjhxi/eH3yvL4YAowhpt4R2XaAgtpS8hAnVaraLwJ+clabX6loF0c0XlzEzXgDDSMv8T5bDiazCuX
# DATA TWm58RZm7rSdwyEgG9cI5BjFQ+006SAbIEy6DDoVQ1GWSJj4rAwtaWZ2Q8ZBZj5EyvPim2n3++29qJ9xH81s2VWAN2h6Aag2zbjP
# DATA 6L0ZTzAuJTeCg1n5WfwDT0v9E4Sq4mYaTXtsY11w0SW30c23/gzO4ltTyndDbiW0thVsNeQKAVrRSRVERRU7FFbHAc2lmTfwLTJv
# DATA 4FcxYPwNZ4e/40zwdxx1iY7ur5coyMSZBOB9tyoOfsLvPNL8i0c1u5IEdVqQbjaEq1t1rgp4RehiEVtTl1WsoMOqHLbswsw1llGi
# DATA xp/Ai/iz19Vz40OlJ720W1Rx7i+uP9ef68/15/pz/bn+XH+uP9ef68/15/pz/bn+XH+uP9ef68/15/pz/bn+XH+uP9ef68/15/pz
# DATA /bn+XH+uP9ef68/15/pz/bn+XH+uP9cf+fnfTbWifAB4DwA=
# END_REMNACUST_HELPERS_V1
REMNACUST_INSTALLER_PAYLOAD_V1
if [[ $EUID == 0 ]]; then
    bash "$directory/installer.sh" "$@"
else
    sudo bash "$directory/installer.sh" "$@"
fi
