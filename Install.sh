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
HELPER_BUNDLE_SHA256='0001c9dc31719c8f028fbdddf21eb3991ce36e6aaade1b35bc92c11d167f1ec4'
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
# DATA L94lKmy0G4D6Ne/O+94f/n2Q/W8U8H+D+797oJ3l7X/Q7f5g///b1v/9DGtFBFNfHbqYS8KblP/F0kHJZLIkjaPup6MR1UhjevLD
# DATA FO8RvK/uL1/Pqb7F8/k0VV8uf5bM1Ge86GacDNXXJP3diwNfLRfJWNcHDubop9Bf48nM/s4lgzE/4Xhn9xRvvShzmFW850dHp3vH
# DATA mJxR+Wb6ff9478Xhzu6rk9OLL/YOXu4dn1x82foGmu0dPqM23/fh08WqVjuHu18cHdON5uSqxRNi8+Fa9dNJ7c+55cVnrw6fHexd
# DATA nHyxA2x2u2LfAlL5wVrNe75/sHeC6SiV/AavcJ6nqKr4zXZL5J3mZb85aoJ9eXHFWGz4jjZk6fbIsfqUkyW6pWV7Kxe+bXk5A+X0
# DATA 3AKEM2vk1Tpg4alWxwgtJY4S/N2xjmlCloTmOy0LRomekBhwznfLlMLfxU+GH7XHqlLzXuz85OJ45yssLd9zi2jQI1xweNbOPcqd
# DATA LIuquNiqriFW5o7iEOCoOhUxJDJEz9UVJ0O+3KROBK7L1MltJVan8q5s24Yc8aUGmFGtLsuV90V6X7yO1W3LW97KonQVqjWl/lP9
# DATA dGvdOv2A388a6+f2T7WPa59WVIz03jMOcn+BMC+BShdnwnz9C7whIVbXeUiiJoZ9FnR1ZLWyrg7RUO7FKOEjYovlDDYv1hjH0ApG
# DATA eKX0ItYjSjJAB9Zz5Mox1RbXKap591UfUGc3DTSqdGejort21pFhwDtpEj46NrdfwVt/EdfDNB1XTafwqzUTXSobSIU2naCTJcK2
# DATA TWD8WK0i79AQU5qqzCNr/o/81n2L8UzfzCfLMUrTRTw3Z5SE12LRkakTZqOvdWnvy3lymaoMni97yG0b8TTi7B1gyw/mGO+b25nK
# DATA IFQLReIwmcrDs611PNWD/Z8zSPi8rIQyglXFh3ZWEYqMZzunO35FKijaGwMf7u7sfrHn23KANoj6vtG+o72A/dZqjzlZ/2oav5nx
# DATA vSHOLH25qsisB86LRZaulMNEQJmF9671C7mQ0egYMlYwDUGBcPkRL+ccLw+fVZkN+Z8wPxL6VBA7NCpv5yC0SLl21pQlqQ7XKmu1
# DATA s9a5ZotUHEqzO53Qcs8AIFCgm3IxvUbwNivAnXsd/AzD1e1dZeokB6p6yiR4k0yWk23F5A2HfLDgZv5oeRH/XzC26bQDVgzDnJTl
# DATA OJhTTQdzxt86dI7UyAOkM1j3ChBfzQ8ybBYHEzMWXYG3LT/TKYSqzAT6bDm0Q8IBuII8fwS8VOtskab+GDNtXCrJyzp93QLXyajO
# DATA A+uSBRwef4DRN9r93uZjcCUdFcaXGVvn3LBnfdw5FjGJe+Jtha1YukNbhE0dq/ibMFxF1+q4o+tK4dUz9db5g/vq1TRbzmaUjap2
# DATA lIK7UvvXl7AMnZrJ+beXteVQOdqtGs1B1gcNyUKLLhx3q71wx4x1p2SPVXqKnqrKU7LfcG1J4danCrkkijraKd+Qxu4HMy9X2Iqq
# DATA 1Dw3VU6pAHwqp5A2Vo5EXD1zQnT9HNYYfprd/iVo+LW/FKXzL1nj/AZUzpocHX2EOHSwi0BRzZyCrLWwyMUqNBIRZaS2yObQO4Cc
# DATA S7wDHqYL7MFUj/lQuFXOrAs3JidVuWOGBXOyMzl3uFBwNf0f+k4jpAPFsD8QDiyUZ3ZDtpy4wzs6IBOAqtuBFCZWwiP4GNPWKi6K
# DATA W8GSRVwpXhLKgK3VpSyZlE105OBbXP0tFmF0el5XZ+LTOrrIGZ0tlwM8b8vNHrlsTNIei1V67DNADofX2/hOWRpyX11VlESahF25
# DATA SNi304uu+MtWC0kKrFPkqhnEn7lFXkGg5mX86n4+4DpcEE8OQ/CjlIuo4T6oOCJGWM1H21rgaEzcf565qO3xxeIrWI/Tc5EF6csv
# DATA bXFMrfnISq1Qb17uv0TIXXq3kFtoU14pajXJq6sZJ3hfKeDOuuh0BfHr6/YKZAPsy5znkKnfQ2SmeLR+qST5ttABbiLrFdgEyhdV
# DATA Z42lVrc3qNWURq/li2NIKUQDw4r6Z+ZIt6wk7tGPP5aZKxi2cIy74vLrc4gu6M7xO0mZ5vR6WuyqRStqrWv59qoKXA9BFa1/Moyj
# DATA KKf1W0p1zm6UM+M52zFfge8eI7IO+ivYCLZFJ8YwDhqRg6/C91yiuXXW3zovMQgdI5C2wWqTz1GO1DCiXMhXZP69VcVVVwsdhbsS
# DATA 6fOzRE7is6e2Mex1xCqSIeuaXK18XbIP0IHb+Bz+g8eXad+nw59uJ2njM1zn/aMq910rtRyApHKGg3J95Q0H0dwfIfP23GlmBbGn
# DATA VEA5s0yzENcwGzolk8Dh+XTBdmW+xWaQZGAbWCaIYXIFqYqDQMXyY7XABuUB6YobD3G1U5gDiKvb/CJmOUcEd0oikrsvdTnwMzAb
# DATA pdKvfrEhpXu1l9E8UaKXsYc1Rp5UzDgNXXnkm2/yPz/OA4HXjBdIVPBYyZ90QeFijXBuoTx+Q756mhk3qTFlqRs6bi60WbctWtUs
# DATA nVUVn6ut4u76NYfNq6uais+1SjWN4nmZTAkDEFJ2NbyHREq6XMyWdG7AEGbtARrmdxTp3qyg3FIZICccHxIFea/WdJTyQSMC5jSY
# DATA 78Mv1aI+hw2J3ur8ESFUHzFi4W872kLdB0HQ6cCfsmM5mN1PS47v120EudLF4tua0/FvVWJkaJXN4yyrMt5wA5PKjRUVCKrtpq6o
# DATA LUKDBYWu2oaL+pB99qDrjnr5UKuGXvJz9piA+QlHothzSAVRsHFDpq5cX9rFln9TRJwRU3gjL6PyLAH6frNF/0Wu3Wyeq27YfqEH
# DATA eAQqmF7G6B23JVkdX3DrSVrSHDpSUGAQTelpXL+co1xip1B7ey+t8lZrR7Uy7cwtC7pghfZQPtGfGuhA4AIbrL/UNDuh2J3YP87b
# DATA lRINTpFJzoDR7hTUd3VPX+4dn+wfHaqBubJHg32ij3H1Sa9SSIyjGeq3ErNCy8WcUWdZcx9kwrmY4LuDHmPEPYYV2m5i+6kiEbxZ
# DATA myptqPNMThXQFQvsEA6RoSmr4qz6d40pcjgJYmT9Hksmtr2rXZGYUGO8kVuq07xbcmulqevWPNaFhgUfbyuFDjQTF1tvy+Htd/cK
# DATA IMf1Vbu7szZe1brtASdZp3cwxKjudUL2M11st/Wl7ornSTnkggtArf8jXfyWu0D3rL39lk3Cp7YtA8h6dj/rqDmvEZzqRkhqrbYI
# DATA +wtEdlwwW2Qppnw2hleJb2EFf1LkbRmbqnONpkeYv3QjG5c5mlcNVNYdbxRn/uZNs8mRLtNmRR2gR4pAc1JNXZyk+2UT+J6rv0RT
# DATA Avu425XTfcrANd0A4qx19x4qjFM4AW4al4V0VtZffDQaLuNprC678XK3rhZ9Dvog9b3uBlV+0vU0qDOA+tyffRiw5Awgl+B6CSpW
# DATA PL/mQltRgBkhkQV0w5dKcT4ljmSwS2/lqhuqh5nrTZKUcIc99SWHga5gAHhB14WlGlERzYXJYTIk0igpX5Rf66rtE7y/fpzoe6tJ
# DATA IcZco4A4DJUDU0lISJn4GcPyo+TNdqUhBt46RkGS+ba1gWqrKet3dObomuMGTpFHDhNSfPsx72knTqfjttdNTbV/teXuLZ2QZvrs
# DATA veqhvGiH0KaQJto9MX4ovamZnjQoM005jd7St8be3k/2T2BLyDcQ4XsvXp5+fXdPiZXCk+/7O1O6a8kKfuP1TbPlcJxkV7QNMpT1
# DATA Zg+o+0Wvkqyku9k8DcFKwcP4VD5kAVsmXgJT4Cv9fBVcUokdWPxB0vTKZv+7MKP7GRJQijruXsKbuB4K4b7sguh/XVZVWh8DJ6/p
# DATA cHWBBKdZHk3midxeYe5R+cjmJNbvCrn6TaRnp7KM2f6Pxrn4UJR3D0gDWahk2pVUguHkyMZ8spjH1mayfQ2u6rHSkyFEQhveed3x
# DATA 4NppSvSCDteDaVn7vRQeSGeK1uzSAWgdUD01jBFU6lrveqBgQL6Gwb2NCUuPbi3B30c3R5r6MHh4QYrNHyhtoKoZaERStQhCoCFL
# DATA srZ03QFRo8flrzLOrXcdY77QiV3wgEsWKK2XmkqakGWg6aoHrK/yF0sjZpBYLa49XAiDafN/kTMG+dTb7z7/v9XqtvuF/P9W7w/5
# DATA /9/Fv7W1teMYK1T52XJGF9bEkVUZmXO4pZZ1gE4BTAiNoHGIysZoObbvpr0n3Z/S9T8gSX85FH1G/3KrP6LP1fOO914eneyfHh3v
# DATA U6Y7H0iSEjDob7i8CueNJH0yThcLMOmfmAtsdZmYwk/5a5tW91GsLOP0V/I43/c4BQ2sDKr8g5JbXLgzLnNz/1xVJZziL/lh6Hfo
# DATA +c7jGxcJqRY+rxaLWbb15Mkl6CLLIXrF9XDHuUncOZM1YD6qC4bjztt/sfM51h/MnYMQP9LWWXN9EKyPOPmn5j3b23l2sH+IOfAU
# DATA w1WBllmaJVRNSd+aYLL/Kn9cca6VK0SDzWXXki/9xxUK/qpC6PlWc2m2pZspMGCHBeMLLMld5S2F6eTpgjIuije96BI+1r1G9BqC
# DATA y+9b4QSdpo1RIHzIBSP3I76pMR93UHi1og+mC1JDrR757gKG84GbcJwbV6sWIMewCKfBZWYqiH5SeP6MrGnTxCveo2i98cjrGdL5
# DATA JQW+zLUSDe5ELrK0ag/foPf0DKYgxdpG7n2DXOzRpiWqUWezoDO9iIWCrOhrl8sbnC4c5Z63I8/A3PkoW9HqvHZuLygAni+2fHlJ
# DATA Rd9kpISd0nngrVnSQS7eDOaexbucP4VkBJoOaJaS1YQj0ZXB1qz8YJylTO1kgWbiEoPfkyCLs0au153rFOzBIHuNPT+j4oPoueEO
# DATA 8OwZvQcd+T/FDGX+PcKO4/HI7ax8BUvnxgn0Lj7kaQn2zkuKa6kKltbGwdR6PAmThIsGijl0N+OVz7Wa7Rkb69ifoqytFTeAlq59
# DATA 2a2fK+E5M1/O3Wgav6SO8BDaqx+jElwnMX3BqnAutw+1Xr71YaOJcGqG69xKrn9dJyndmKQwXYwTVK1LcFRXP9z2m3lH7imXtlQu
# DATA A2J6op2CphFElEQDyj1o75G5S4YcH9uW1tCYL6fVMyloiUX6cHrndU4BE6duGMwWeAG0TJd/xEiJ+sigbE9A3d9o1g3gNScLRY2Y
# DATA LSJoTXk4nccn4gjVw5LAGsMzdFDFUabnPE4mycLNzbQyzPNjA0jWCvKSuG1k1YfI98E24txRdfMe37fFl4w6oVlpxpFZM53bJB5H
# DATA fBQKbyOAN7f4fY75ylhYi/CCpZYy6RMqXy+kV1F1FgMurKgLmTspUmqpWRYVLp+7nKdLuj9BzQyGsK/8Uy/qu7NlbDAdMe8xf4HM
# DATA 27cNor07TCz+mDp3wXFWRPfuXnhYtUovco1PKav7Oo5nAhxefgDMVO0b+s3SZfKbCDHbbhZw4aBYEac1pGVbS0Jj5h5VIL+z9YIT
# DATA N7wvk1v3xwzwwfyEl3IfgVVVXXWBnCRhH6F9W2x+5Tj1U5Udt9OhNSyrL/F175G209BRSJepRnhQj/WpiWj5lZp1gbrm5AgAruvW
# DATA g5BHObA1KaoBDE3q3l3OTOl2ZccNS2RQofdx+W5TlU4XwDnD3N5zGZ41JB3mQ5v9Phan89TEmMS5D9PllCxNxxMpDRy9t2Rjm+Et
# DATA LZgPG+N9cyAI70Epb+aV+FQ6xrbkFI0cfbju6ITTD1bsld84v6t/tK03/VZZSc5jLTMFRcB4cPNEW6uFI3tit8FuRtYfz+eut3cI
# DATA 7V7fG450zYASLv7gJejf97V4G8H7iLJ1jEiwLRPF4xht2qfAU3wqwltX7HAGREipg1K73tX1Cqs7n1AdXr00tZzOxkv6ybbfelyQ
# DATA 0tIjTvTHsrClLA+rKWZNZNZhuhzz9XnohB/fKsU2WaxaHO5vVNnFRQWQ3wrsd7Z3RpvKQgxPdfVgujVdMdgcpVRq38a1/sFFeG2T
# DATA 6EMK+rLswbgmX8W0rSzXFe2R1VrleVkBtl5XNuQDvmwlqd2yuOISVne10ReS2f/rOYd1kYbf4xgP1H9p91sbrv+32e/2/1D/9bvy
# DATA /34pUVWdDyicQy7yYqer2P6osICFzgzuPn9vrm7Lve7fuv8S7LCXYHK/WeENtny/Uq/Frj/BB51JbZWzXOx12M6XobASo/neNdJ0
# DATA 7z/ITIlJV8vpa/K9LYAnjoPJMAq2nCMKlrVXwxoZ+QgtQ6QUQerPPXLEz0sqZKiQN4eqFsEl8KMMbB+l/MjlzTQfEyWz0tktLZ8a
# DATA PFGFWfgykKKiP4bFLX1P88d1dlKs7sLKZpWrNTnJkCsC0AkC57FQHj+HOd6nTr77L+9+ybW9VSHvf4A/v33/8/d//e6fhTLX3/3m
# DATA 3d/jFfbv/gkLgetKHgJ/Zh30y11BLZd/2mfqzDM5n/qIMvN3D86Aao3LDKj0OBYg/80DM6DEadJO3wZnFUrrPt/yAyLSAAmUSYPn
# DATA xJ/NRUKBLAVdwck3CS1nuMCgHJir+iwhKDnRUwtxxfSgWYKON6SZM8aHe085jsI/kzNCcOf4MDlgS7Dp0+B0oUwytbOg07ndEm90
# DATA SBZWQ/nhwbOA7/4vhVeu505Y/837vyGSwkru8AnLv7//G6oJ//4/weN/pPLz/wwv/QsfGSwpoC/EYoFIxxDQEgDmpu6UZQIKJlGv
# DATA g4QTzCfw4e5BmP8LFp7/DRL5u78HqkFYfsNl8bEsPVCKVZge692/+2eYys/h+9+uhJdIBiCsm8gCwX6Wg/u8PCNMrjsbWYGlt3qU
# DATA u/W3sInv1sEeWb5Zf4sd3jWAczcuf1bJpWPNlAtjdE8Qy+p56y1DqQv/navBeJhKwYoxYQO6OI+WQJ1Msh6yMeGc731MlqXNjWAh
# DATA YBl+9e5f3v9dyS7+RaVWdu5qxZ3rj0THH0s0rMJXs+dPxJvp6Qs32YHxoVNjRvuLd/8IX375/q99/IMfgMxgdvfyrMcfe3EhNlUA
# DATA 8La08goAKha4shP6qCJhHzxr2FJ/59Ne+zVNlG+H4J9h7j9/9y/wf794xFoTK6bLXYh//w/23ra5jexKE+zP/BUpeaITqQJBUlKp
# DATA XJAgD0tiVXFKIjUk5aoyxcaAQFKEBQJoJCCKlhnhbndvT0d7p7tn98PsRMzOdux+3Qi72m5X2y47Yn+B9Bfml+x5u+83EyClKs/0
# DATA 2NNTIjJv3vd7zrnn5TnUN3bJVLzG3CjR1ZPOQ8Ra+pJp+v5VY7+AA7Ai7LNY6Y1Oh0jRV+hIrASHgT7nmTmcjE7hStRWn7Rnk4GQ
# DATA U+7CO/qUWF+xdMLl1OwjgaF5LgvIXowQE0f8uRDiH736J/j77199lcAM/4LSj/ycsoDgTvzNqy+Tj/rTj2eHfgB3uZ7SGgPHuBIi
# DATA V2YjOFCRfX5NCA4KTO3atRuXOi+yGXAAP6rYJCICKoFEhavAmnanodjnJPRBkpc1fYmvQmZcsvJbaafWCn4UGeV/JYb4c1kkzqki
# DATA OVASWCg+I3BmEqoV6GHCtbqhFKq7+7bodeAbUZk1tUo40z7+lhS4csAw4VstkIf2lSx0QGNXkhMKJ7JxiTUcOOvx8to1eulExUhH
# DATA tFRCGVhJ8NDvlCDixcPYfYfCzHpTPHRNtfOiRxKboC3ZdDeoArYgi5Zkh6rxP0IBZWMMyDTOuRXhpRKfqi3oOnTR+sYZAaMw8OQ5
# DATA Lw4kP6j+bFQIuSBpIK3cW38XijBAX+0z49AKls2gOEpxuB855c+PLWwyGtUcdwBH6pQxOXLnQrWg3i2oJpRKI6P+j9TrP4OB/C2K
# DATA DyDfhaInPPoCyMqPiQ996U0Jiq/w1eu/so4iPnSuRkRvNOxi/+isLXGyAjRm75l+5GptjWoRFJPdj9eXoVCM7lmC9xewkkzagcin
# DATA ZYHL3MF00gT58S2H2ZP1gnwuZie1E45115lZrXLfLuMF5bv41RfRwcO4ca3+PckVv0kw0xaSTHjw21f/bMkNSKMKx865YEC/iOaO
# DATA TqVmRcaHrBIdzftFu3NYjAazqTijp40GuUfRWwS6LEpi+RUPrWkIAQoLsHACFKjA4gIYXGhIiITdAfMl4ufvaPv/JIlO7C/S6LjU
# DATA CIqFmkbe9gUyMcw/BkfprzEDGh+nCzVOLaLO2otxR/scO1HEoAlSrZPw8rSKOKO+Hk3CXR58rGAbon4I5TMPRMOpaI5wq8o65uSa
# DATA dDQ8d6p0qAcqEITRdxeDQvtCcvh6dnBwgcNHBEbLKUgNf47M4dU/4kGzKKimuV/hjYaOpRJhSi80zOCIOpbhTFgDM+m0gzW1K4qu
# DATA a0k9l19euc/8BYz6H5nBvv5f4O8v56y0gXSyumyjaCinSutW4KlfVYiYrea0uIq6q81f4/+Ey4p3MljWv2DNDB/aS3AbGpstQ1l6
# DATA TxOizMzRZZ9iU67Jv2jvtXnot5J7A5DY+l1jBEUNdkEudNyWMNnbxhmi55TSMr2oh1nUHQxGp6wD9CeurqZS3/YPtE+quK6uHZw7
# DATA tnzVd3Mi9SPacOStIBcFaXkBdybKyviPdNp+iaer7OgpQQ09IVpOy0vBurz0RWh2p1h3hE+QEkaFfrddiIROh0Y9VWfoPL6sRed5
# DATA 3quxct9d0atXr97DHtHawDmfdQZE6XtyTxEv+aGybUyPO6ixkOg2dlw01BWNJy5P0OBTkuvV4BGFsgAdf+WkUA71ooYhKEU/rMB6
# DATA MVJF8PoPUoV2n8Jpf6dlQyNVSh0KpYt+kJ+HETiZgH/7DZUMJh+pfer+iXKhokYSjtwCCqoygeUiAFGlrKjUPwTNRNaKo63AlWLC
# DATA esxpMeJGBcyTnzjebdHgfqciNSUSK81bc795nZQEtfRwMDrkRAh89SnxgGEGuSDslDcTF2WcrXmM05VVAnAsqXQpLmDiplVinGYN
# DATA 8uDCotrvRUzzBRa+v/tDEGZg7JY6Rp7dmisHUS6HXOQozhFQLiCcfLMZvNn3xomiVZpHOimkwGStIiO2OX54KfHZtxleO+08rfYZ
# DATA 0gbRxeozOvb095GL3FW3VZVUfnCLDYtUnYsWVr6hl02DrgJ++XvWNkc2iaVx5kVy/Q+4CjZtR/2SlZrXWjLG/8PQYf0syMcuvcKj
# DATA ojvVjIOj+CnUA6V6PBk7O/RZiESi1q+ozs/RLr/t7aAcct32lLLcnzilnozMW8zt058ZdXpD5uKpEelD3F2aIgW816+baUBpzSKK
# DATA s5Nkf9g4nCFqS0n1RV5aj7qp+TOjr7BqYoKqY/nsFYRN3QY0ZO/QEkARYa/UJp2osKe8URAVib7P5njvMjPaPSvgRrPxAu53a5f0
# DATA OXSyGf0+/P/WVm/eWPPzv6/evLn6B/+/b8j/b2/SGRZ8KOFCyzmwgJFh/E8hMQ6oTcgncIM1wd5Ap1ByHs2mXJZwRaAI+ox3BsXi
# DATA qd+6o/HZmyd16z+Fzutf08508UhyleptMkCRm5Fn3GfoxoyWWeqPPKMRJaYcqVnq+NdsSH+7KeTwIHNeliEwyikGVuFhp1t0m3Rp
# DATA IGsZNBiBjQFSrYbKKdusUXnZzpD00B96bAOZwHjutkRP/wnQABWrANwbVwdkyS4qr5KHmjywzGvooNGJrCe9fufpcASCdZd1HiA7
# DATA E+zMdJQUx6NTvVGIyNFGIWl2Jj3hADLaMWL7ho/Z8kSv6slozLvTiUkUAEeaQs7xZd9lVBIcV/3A37SM+2eDMw3pl5Uoc/5sLKJV
# DATA QG+RPxPvkX9GQ56b6kSNjLMhzE3eE/bg/4HLwj+jhi1oiEyA6KbiurVF0/qodEIK7sjELLv90dOER4wQJduBHuP6m/W60j5m7KPo
# DATA VsH67K98twu4jr36netcgX3WULFwA5u2OwRgYXsNy4HQefnsTWaS97Vxc9aM+3A9MbENgnNsTRC7ZsDHBGnemTZ225sPt+9v1Bjp
# DATA eNrGd8ZnFgv+cbI6ArZYDk2PTm3yNZAWvHmP6G6bw69Fdsx/plvqT2Ee4UrK985fkY/Nb1GH9Du0L+OywDX01zCzwZ38N69/zPZ3
# DATA vH3/kv0QyWD/69f/IXWBINsy13JVldl2nCxSfJQ2zX5EOFCOBWkmDP+ckl5VfiY/xOlZW6MEjc/hroVqXZkNeEBXTIabUE/ht58E
# DATA JN6vptGlwoQWXTgCfekUyXXDKcaDewDZM9SpWK6yOTwhbW9NysehsCWrAO6RoxGq1RXRKYTEBfIjNeQqEGU/7T7Y+sTdT1p3qovs
# DATA bHwUFtFv72/uVLzd3b7n1V+qcV2cQOK2I6r0U9x0v7K3JNvIrU0ZdySs6B9TL/sRn6r33mMDR+nhucDA/gH2Oyt3fkZD+kXy+i+Y
# DATA qKFLbvWA4DiR9/c/if+umgj8CCgd2ZtRgfQr9OCFR+zyVrMauLUKAoTXypcJ5u/QTh6d8Xhw1napHf+DcVl0kXfYqbqkUJFmSd4Q
# DATA kiNGqEMaFWxp4PL7fI4P6vh8u71zf3vrwedwVukXbK+Ne3vbO/rB1vaH2w8ebH8qYKr2JVTOBxQ7otNh2nSsjDXnzFtHnTSRulNC
# DATA Ig7qiXrC1OHA2eEhQVYWL12RkCSrIiZK8TRTF6W5X7KXILn6/FrcDXBXIAEWXyckvVzckiEct1pa0bj2IqB3sVnFKWdsPvPWDFdN
# DATA ACM4UFvs0e/Px1IUVxEq7w5AunRalhgefaUQf0VL84ECbbvfs0Hcg+iCUK9m7SY2LHI6YFa95D1pRup2ZtJEe2MbnSG5c3krLBga
# DATA As+sLK0rpO9jK0JdSetsnqgqmnFKJRNN4YKS60+CQRYIB12TMSAAbcRnxJHooqNgxyqnt8KEvV5Bh2PdskayFFQNr4K64ZldubOY
# DATA 6sx5qtMFJJr/CBTyZyQBkuugahs/VwJjuEsyW74zNw5/jDTPppNmpsUOi9E0ODXBHOoQIizBm2o2VFivvVRToNyLQGJjiv65iDwH
# DATA QhlRia/YGpEAY0Ibwq/ZgdqYTYirkOv+P5KDIfkSkuhNsSShyFznHtbRGVb+ShGlmeUuerKfor5gVx5qt1TBXG4fw7VQ3eJ0PC2S
# DATA CpfrWJ7aUhjmPgtkYHpHD+GejbgXcu/mj8iK1lzhHDT8hIOOlCc9XnzcmyJU0MAukv0Rpp27WNGufDODWVBWavw9hsvy6WjS07/h
# DATA JjF/5f7OxFP8ma08cU1dxDi+whUFceDP2QOeGcSPiCP8JqGFBEFE4pZQVH/9V2Ry+ufyC6gGGTMqi1oN+06xemqZ6jI83Av415/O
# DATA ckR6xT+PJp2nJyaNigMuVLYUglekcNKggHilKKwYCpBs58PnNVTJSvJuG6DmWX4mT3XVsai0zhQ6j5Fpk/RPat9p5i9wRfaTJ9OD
# DATA d7Lv4D4woTZQo0TP4Otrrca1f5XaZBTTZeeo5K5JrYwShFJU46FHV/EFA9ZhkgBdnkNGk3YTu480pKW3oqrsaNB5WrSoygp7gtSP
# DATA /6hMyCoRMmVXeSdsQF45ULvwuUz4eDJ6ccbqb+6Hc0jrybP+sNdKu51e7yw1ehc9t7Xv3LlipRVtLB9k7uRydTy/te8EZcXCibpG
# DATA 9GgieVRkTU1Dan4C9+FoSGhp6sMlFw0LJYjZ0CzDMLYOMjxZAj35m7ZTmOqV+osc27Hmu1bCIRdTS7YMzhqHPj7tDx2fd3XoZIfg
# DATA pJxkf1J7Ulwj9PsJmW+fFO9ktf0/uQ17tXY7C6AjLW8IHo8kM6R/4CzRAvDU8aPrhLnHf9844B0XsyCBKEbccNVyWB3agCx+bnPa
# DATA hxZSDIIkoE8F4z2EgIFsj+dMd0wCvuUgKlqnTvoCnaHbXPoy5UhUrgQfyd+qppeqpjAbjhtchfgeRxxkZfeEv484nAyJv8uEchV0
# DATA 3l6SHo2qcmO9qefvaA+LBm0abCBLlv2H597lluZR4blRtvZw79jZBQtHmyg7dT7n+QdkKni7RA7xcxIgfoGyAgkJX9E18+f85AuU
# DATA Jn5HvgpfgETxt/D0N8R0JjnGSORMQW7blxi6yOAlhkM1SKGk37z+m7QcjE6n20RAnXpiqWUCOY1ZklYMGyUcEsCW0SfpIwmPRcLE
# DATA ynVuoSBleZDfJ1SOEivT+jjqnl3lPrR1QOipWpMVZBajXOAqzTw1Qc0HCajwr/LzL7FFJ6zx8hSzWu/x3nvvlTdAQOzn9opA71Vm
# DATA zV5fRYDo9RDq0bTnOrJqS/FZ0fdEYWKqoeFzgh1D+zgJknWTjcMkwpuJDySVYKkZP5SwXgIOrZIpQ4gyXec+/+XAuu6bvUbaXtMh
# DATA vBHQB0rr4cGKCVNhXDGaZOZgDLvpyS5K8lEmERJ++pPRkG7EPKNwb5hyNu4iIhGVhDnIPKGAB5/rid9XAjwuCfmCWboXRezkMqNM
# DATA QnaP/OlXL1LLrYCWkrScwbJyX1Bew66YrDwHbojLYlKedbQRnIO7L7pPajeStYEKqRNq5Hrv2hz58lvJ3nEOHLeYJmrX4WnqzKbH
# DATA o0kfTl3/eS6Bh8P8FDt1W8RZzibEdq8xArJOR6Mw58aRMk/1h2VdIE3KpP+U8Fdb7vGiBbG06Dqwj9e9btE13wskMn5kvNSJ/eW1
# DATA AwZMVUJwmUDNgqeWoqFF1dWopOw4b0TpjHUXMDW9hGaavG7nLjChWf7yLWqTP7c78s2+U/6AnNKxWnVI0SZAvUKCLviB+qGbB91C
# DATA H03lIDHIHjDM78OuX6YgVKMhkcckAApUoDyCw+EFk5pKzAmqi3u7daawuaO0Lsm2VC8VxUFfLzyOMuk8GLrTy0BwjEnLMQxTxzLL
# DATA Sd31NxJjcg2LqrGKv1l6LTWu+ApssA+y0GQ8Gog3GD2DBVgmO/hM3AsdYE5b96K84iOoh/uSIFypJerJNUvXgqrxfpeMz4KP4r4n
# DATA x91dRSapwIHXJpHOkPzaDuA8VpveHmiVEaHhaff+CiquoN2UElO5MmF0Mi2YpY/BTy04AdXOvvL4PRyNBjUbK07+5kHvTnkVNOGQ
# DATA hFtqtnGrkFBDxLuZqObpsya5cYA8k4/xjxpvI9uWp0KTtTXP/YBf+/t8Il1o6sGYARcy4uLckjWwk0gMRYDGnwarU1FX3huyrT/0
# DATA xUBPmiHeH5wslAGMnLPwJ0ISlqXtxtnJIA37V6uogNI+NqYv8DCwEZrGTY6yfoksyDlb4eEQGUdgrcXp1HqDHF1UQpW90qa5yvs6
# DATA uqO0T3LgleoBWtNJRrV/I1OR3/0hgYTaj9hZDTjFJD/tDAb2LVMr8Yz0wp5MNfXG5OQ7G1N4nl2V5gx4RpCH1DgTqlNIbp1KFXyl
# DATA tbiG+v+E+9av0EL++q/EzvML516l70y6LbyVkd4OSqEqz8VWQOM837AwDv5vjE+JmWZH1CeDaKTrlKvKfKJV8KgxRXKrJBei3YPR
# DATA rHc06BBMY/q0i+c6W9BH5ueMXkTKTATI0ahXvyVb2M+SvQe7JYOC/T+a9LQmWkw6C1iNjAZe7bSFp8R8oWcEIeeLad4hwwQK+r3O
# DATA AL58sxn4ETtYoAr3z/DSjbdyf/zKe0R3ybUbYJ934d1D5Wau+5nF7WU8SBz9ggNcbHx4/f9C1NVfVY3ui1Al/dPXf+mPmlT2dPat
# DATA E40/a5pO6KXlH/7FNjJHjzih1s2bN4SnvZh0zqKN2MSHhUv795ymNrmwtPZt09y8tSBzppl5eoGBOC/dCWCzS2fcpxZQeDGzVTdj
# DATA OidD0o35y/df2ZTw+m+S9UebdWexEHZCcCh+mnwGNQeuCwZ5QlwXZAGL486EtadzrLXirBGzvBIhduSZiLEMa2WLIdVklbJyvlK0
# DATA lM9Q/fJK3LZKGwncUBMaWGBjNgKZGUCTfMNYPhkNcDJq2mLlGKXM6JlpCV6VMU0tYPXWHoTRqVzyfOWN6cyaALvSxxMCCt9PYez7
# DATA qwcX60vQmj3LuFb3eZhhXbKSbLfD4yElM9drEibTZcYVc1I1QIu48QK507IffnHgTEZ1pzRPmX8G/5PBe4krZSstt43k1T8QVf0r
# DATA 8jH5KZoHf0HFOViOzeLKqoh4gV/Rp/xcuNJP5eGvNIAOT4knT8FD0lfiS16mVM2CEcJaejZcgURzXocnxwLtwin6fym27s/tqWEP
# DATA LELLMS6JbAW1SNFhp/tsNrb8F/gBu1DIiVt2YBLnZPTl7yVxtMoNjR5ZdhJpowKlWxNJ6OznSDCtSitAVKxpiy8pTB08gf+ikyNv
# DATA /6aRq0vSrJ9Tki8UlfRPvgw14foKP8bHCLDahD9YcidMPB6IdIt/ZOcWgmuF9Ouyr6iIZadCYFDytuHXPlev5taeI4Uj9GQB32TF
# DATA trEXwn3eadkSLpTX7Zwq+kexMVxpeXV7wV90NcOXH8ocpp5ZIKzTuiC7VfOy5EdHwI5Q09gS1xOHgl6JU0FJNhHyVxrlS91ph4Wp
# DATA nZlGU93ZTh8KWMHStrgqFtiCXgkLHc3TtkBZMTeTWr3qLnwPi7H237PN7AvKhegsopouPZWZYEZL5SqkIGxTpV15gWVoDy6zfbca
# DATA 8pZHM08A5HpFGi/V2JsNplEl6knbOkxHk7w4rqmgU937ui/P1CusAv5a6ZBudqlqM01quRdrNd3xKml0uPl1tyOvLVQhAhVevIfm
# DATA S7SqMrxzf9go8qnkA6ilkkmCtXku8AXZ9BF9gj5uxrO/00s+QfwszTyzD5VwzD78jU4KiH4u7BiT6uYcFhqk36Y9svK8M1kZ9A8N
# DATA AuwKMNV0cVfl/1tfrjTDZOjWn7An6s84PETHqWufU19jAZd0kDT+i317Y8HiFxTbbsssXygnJPjvf7ABo2iOlX7uZYrKGCQyh31K
# DATA 35BKaj7mSOZMwmnv5hNMEAhlZP6bpVNDrLDTa2PmcyWEW8BqqEwe9H+Q99p6u+zLJqhe0Go7rDcYZi20Aaw0fyuK6sqGdMYc7JfV
# DATA A3u4ke10Xt2lyPauGiMisVh788DKwoj+w9ZEORWHE6qH7p6Xkt0MtMtFBMc7rzRpwCfkgUZuoMk2ntp6B8m86iAI/zuV/JEul+bl
# DATA PldIeB+ygOpCRezALilVwD3ACTBb0Bf8v/g+FhQL8ZekCvwKXTbVFeBXlU7jcqRvs4fFbwX78ics0bNfYMlcO8m1XpyZUzCPfu9r
# DATA KnoQrWL/OgOLOJYAPW+Zt53ayqcjMrMOrHp8jWSdPSejEnMJma0saFPDaSiplN7Y++mu9MDd4o6l5CEN1gDrW1v9fo7qUk4vX7nf
# DATA RemjP5Rms8APinHzqJd8Fi4Ue6NdgUmZ/BNnr+DtD1mA+JDGt5ePf+SsnPTL9t6CHlvHRXLJaeEMpjR8W26PEAGaCq9TnAEJ0G5M
# DATA i12XL4n0ennvEW5Q+g75gFeCrVewsVwhFEvvz7EI1hNLaukfXViAK1m1HdutSqBhPAcsBbb8v7Iq2bu/E2glxU6GWoGvFmHdXwqa
# DATA rgtrw7q+n1OcH2Kg/9bolyMjjw3Yf6OEAPrcMeVjSbHUmhX09gbXpgyEloTpvaB6gvuJF2QXOtpexO5KTXs47qXde3MjLEnxsqXp
# DATA L3MvUQfTFpxq7ITaQAvrnJuKdaGyTPzok6TjXwOFrrnB1OLL5tpTLPVA5oJMO80ElstFtoS+Tcs1v1qncAmVguPyZ7foeibqlXAy
# DATA 4wRuRupbJcGoKxwtlwJ8Ii2QM7BsnjtgkixYUz3RNp/2tDuWaMALxED+5xiSKFCmLWzX9wj9qXcpuI1kRqLehBS9/nsd14DGBae4
# DATA 1l5+QazMVlgqLabvpirZgUhx+iUJV3/uBkgZzY+2fdFOrja34BeqxO7Ggw939zbWH7Q/3tt7tNt+tL2zt4gUeKStLsnLqrrOjeL3
# DATA l4Jwbql9tcX018S7f6pIM5F0qiTZVSMDZuCHSblAazLxaAPS3L9hzZcKbYjtLWP0X1S1ZgiAS3ulFSssYe7BqrOq1PQhXVwrI13w
# DATA /c90Q7avPPuj9UIJl3xd4vodNmdYPJDr2HesIEjIHYOC45v6Mv1wZ3trr72xdb99f/vh+uYWXjFt65E18kfrWxsPTDH1xgi9aN/g
# DATA ROlWfBY89CaRXVUxyArz6lZbiLyU9NiCx6rVoENjilhcfNpIvbzSWtR0484ZyPCPP2g/evzBg817aipUQxQeEAYfuVCJVU64+0P2
# DATA 1tLzsu+qOknBMyRFLAn8p53n+XIE+k378S5pcKzIXo1sHMsmFt03UlClmrPZWovxFGxe2LItx57tuqUtyQsRzUouHgxB0yUmqkk1
# DATA SV1yETwjVCXaFBDwcS3SXN0iP07PwluAc00ovQtcWHhVDY5Oh3nPaTDmzGjfRNwv6vFNmNUd/fRBZm2zOTHOlyYQseN9sHQJGvBN
# DATA HsKXEVrRrKAU5+5SyzYLCNRDhbJUuvDx0ugSX3K2ae3YwGfQcq346+bSm7cxf6G+Dr7hCgC6/bJOisOjmDoP9smiSr8y2kr8fcwv
# DATA U0otBdd/RSzZuVz1gGIEJBjBCky/rz00LFLs4Xsyg7JiE6TOc52dE/Zfr21RfO35UHZCWWzRX3A9bFdvJbb5lBXg+gLJZbCD5NNX
# DATA LRR1ZtNR6gcGvLmF0a631EfRTuYiwzIFtU3a81OkitXYFvFXJK1vqROWNNxSPb6061vg2viFmzLvF7dL8jDosDnv8pQadwK1W0lK
# DATA bdF/LUtfyzGcACMQp1v+h2RbtAC2fHtgiGedTzD7O9BU2eStmkPv7MOQzdm2mjxUNrNr7auildYlzLGUyhpCkhl/BedUlbqG2dU8
# DATA 4sSPYogLewi78J6qshU0Qp7NpLZpSUc9TzFqunoMduA6UbeySSFq6E9MjFRnXoWqj+yAcO2afOqRLZoJ22nNDkyopZh5sXuMhtVx
# DATA foJnajzpPwcCRz+zUg/6iBUP/nJcshf2bfOd79jhpl0GmxLDJ+FPQsgOXZEEfOrfVXGfuiTb8DtGk1ciDkg5UikS3MP0TNou5dcZ
# DATA B2ORT7OnpORw37YeknsxFQzJik8uKSPMq+hy4kLZ7MXumWWCgL2MByZ0X3pZHexgvvSvowuM9Uprgf5HItK5VeNDyg9c9bK06uGs
# DATA RALVn5F2wvN2sZpQP7KleI6AuMzNFbtSt+rT5cTuuQpMZVCPCefzF6NSdP9W8oCwIxg0dVZIYnvGDEqLZDw7hBElj3ceJIzMx/l6
# DATA BAKCkZBghid5UTQW0/lwaA8mkpzkA84DMxQSIJuXPQJL41vlsznAVKVZNspMGVKth6M97I2Bt9j00d4Rqi6ypCoTxcbDrfVP17+7
# DATA 0WbtE0wd+y/HtDq0LKqRzMHeAcqw4IjKtrqMiOCK9N8XdmaTL6v92cJCB54FaKEjFakGL6WxKW26mEpqDn2K6ucTRr7B2+yCuGIx
# DATA UDHN8nSlJfhiUQKrPwrpT5yWmw8OQn7t1UaMBN39NMCDxAKajn0Ls3dQDKyJ2S0IxuQ4709MZLUIxQzV8WIqkDjAuc+EDpjgbV0P
# DATA WvbYzRgtbvrxssbadcITKQ80RydmsXlWQz2dAE0wobue056dnI3jbr34ZDvY3o5Tnhuay2kfJP7K6YseZEpXEcG7w7+dSMFYMY0M
# DATA xkkkBJU7L2R/qOl3QCkXWFXhnfZYyT1drSZHO2ilHGdkhTO3OSUh1v4u88ET4pG+viFb2Sh1mDqL/HFrKEmySn9j6egyF2FHLMck
# DATA eNOECM5wmJQr3kc9ANFI+hZxthfwVOMtXN4exLJZFTGyLBsuiA1Hv/Oxjtru5stwSCe5HeDdy8eF/nE46w96EhcP1wtSq6AHRAXo
# DATA 0bXafrrcEyhKmSb2+uUqyd2OdKDXOO2Wi9jrTVDAbctmKyq9MRPv9M6qArJVQm/x5lYO9TVSrTdDDFQDWd+AbtT2ETs+f5F3Z9PO
# DATA 4YDi6jfTKHw8uhgyfgDtLN1SYww7L6NE0modSO+/PGZtOBEo7AxSCUw3RAEMdYLHH82mrRurq6JA5nQYVgd39Z8bbt6Lizgl2W4p
# DATA 7JRkR78mr37FxsxlFZn2+sdRrzcTO/ulgh1ibGrxp/snUrOg592v4SASNj5d5oQugbSHZMsGg5bojXJwR6ZJHFtxwLdkPBKDnOcZ
# DATA 68x7y1gt35cl9CKL4utKfSpLvQkbWEfhw/0sspsi0QYGt3VhJrmgBcNmfFYcugSUkH/+m7PBy7G2yQlvcWAzNiFKXZuITRUGPUqL
# DATA RePwOcUHPCIOyHMgiOW7FQ3vQamVigZPuUrDG4Hyt7mq4oZShVSaOdoXCwnHhXwJLgzaW90YzbmCCE6WDEOAjAy+bxFBR+F6G7Mh
# DATA eemd9Au8NrVHz7zqQjcqV3jgauoWGpYAYHmdMMBYddW/E4Zt5pxTEWRr6+DY7oKZwbo2XZ0rgbjhW+Z8t9wTHRGP2GeAxSEh+7AL
# DATA 26SkXZywBK3SiJEdzWnSinlxTpry0Cxhb9Iee5VlWtk2jw5EhQBHnqJIcjqFbhM2RLkMwFJ5CtrDs/zMBn6+IC02aMJWvJuex0Ug
# DATA GySGUqnlVejEL8nFCLnOv3dU81//aTUX+QBOTg6oDVvnostJgWpVpmrgSssnC4t6tgcpSBxocwpd/ck8cPNGYudhV95d4iuGySe0
# DATA r6pjFrn0gXFkr4vQFhdsm7og1jbSB7INySOkfsI1MTA0UGHbHnf6ikUG1hdic+ZhnSHSuLAD+TTPguDpe1iiM3l9SlKYlS+7yVkm
# DATA MhVnUPLDUCRacZjs+xYJkNO963+DfWNqWSSjqdj7p6JhfqmmvOmtQD2x50ACiojDW4+zhhW9AV/AnNolERnYLnEe3CQWP+wqyyvf
# DATA 3TWqXWSWnc1qNaLv/VGmqHpFMlVdS3kmH4nDELKSa49CZ7yiLtRxAhCKTVHxT8QiJfxR1yK4c1xTEE6dzZkaI3+xYc+Wu+qugf+i
# DATA Vb1ZHVoadesJtDaur7gjbh4IhKktDpY37VO0WEmu3pMzgxFXDIJfoRzM/x/4KkEWtyf5IAfC6zGr2OCU1kUZIR0Z3gXkarqMPtrd
# DATA zAfxOo+CKor2Ux/RkMw0y6AQRccZQxMpBbJkD2LrQwdWxP1Mm9/LsRG5Jn+kWuHlTaxfLlot54AjBbrdzxKLZdnc6FrIc0J+XGKq
# DATA 3E/fbLJUXW9tuuafsypxuwxEcUFtZES+0JEfLeXB3IzelgWAESPN6Aas7sSO+o2SUJERgfS/VJ39h52oF9McK/3wSj7trlCpFRMx
# DATA QmU6vc54KpCXXixJ/H64oLahND2bowzVOdokywb9qFnsyQ7m17KTSFfZ25pHVi+4ygYsNk0dKO/IDTRY71ATlGbzICaUrigIeFuc
# DATA bSyqWwoYmpGKtLTnk9yoXBQTeSyv+gU1V0FN7UHnbDSjmC2Hk4e8ZsEDGfCbUtYevZDgsiwtthQiln8A32/Qn0CKrSuro6p0b7I6
# DATA q5Km5QulVXpDlD2dzq8M08YcvWYUp9ZbkBhEp4d8o5FxAvCsbCGXoreDS0V6Qa9ncDd5qC4lizhmsq9hXcB8HnbG9h1kHgxoppMb
# DATA cq5rUuwzOWkuog+S66JetgPPJzKmL3L0qM1wS3dA0CRqbDpjX/iyCuW3YXFXNItTkfzRrjipSbw6Vd6q+Bh5Sa1sQk5Qjcsd4EEt
# DATA XemM+yuI973CaLQp28KxDd4XKwo3a4woJ+zXbuUPbpCxq81va9474nsfw4wP4N1LhW3dyzs9AWWnqT0ZwUSMhv1uDRXma9cZoej0
# DATA GMHIgwJ39OfN8ozvnO+SusQJ/chLS1l+3qXUl8CuYOZiCdat6Ex/ZVzhTfs3lAjb1qoFzgYwwfGPDke9MxeAWvWUNGE1zEcraWlx
# DATA tsohz710AVivhYkRect7T7WGh7eq9L4pKbu2XzwYwfFZRwcjNOzUKS64AiKddS9GTUPaNlSSkWXrpzqRFDsPq3S4P8YUu79lcBcM
# DATA 4f4dxUz+AjVxEcHeWwPhQXZe7Aba4arURAySz4AgIPpO8jDxGrlWAWOEUgmm0UqL5PHjzfsNXy6U7MPkbwV0iNvvSujPzdWbWRVZ
# DATA WHzzxQdd296lYdatKa+7UwHDsBNhG5twYUJZ6EgWgzwf164Lo4yrTjlYU+JZf+uF5HPkvlKWymr+6NU/wd9//+orMYUi1Cqj9MQy
# DATA QYdBs7/WyVhU/gk2W76B+fOKJefM16//7wZx4Bev/xpDf/10MTi6NKKjDTldudylrbHfmODVL8YIi1HrTJ4WJskd/kL6KinPW0pH
# DATA nXqqZ/qswfYo+tPR+dIT1EqakKBIxaqXaaTjuvrqKvS0OdYe3iALVoGGn2Vm5pbZ2ljDrGp45ghdUqf7mRTEQaEU/d1Ynzyd4fZ5
# DATA RG9qlnzbard7o267nVlfNtAzsCOf1FLdsxQdHEbo99HaV5YhbRhSmRps670y3VujoRzTRyMNCBdrEG6KiPdYJ7Dx1iNOswmcHsS4
# DATA nm1ejH9rJBWnu05azHpMqK3uEkhgy1rqNPUuGjtTXTleDpdPuGem7jJQ6QXqIt+U7HZZGUFklmJVtcFdXV1kU0xoS3sm5Qv4FJbC
# DATA s9+pUK+n+XKfxHMDyYu7NfUMC2I1cHIPRruBQqUJesDdTx65VJb+wdJFLXMoxnDk4m/WvIOGJFdtY+SHTDIqIeqlyZzJsDM9Lug8
# DATA QVNFQOelvcTapwk3UkHsVCdtTNA++sNKHgH6hO+Y7hjkNy+C/JCrp/wyUWLyQKON2L85xJl+22DeYVIBSoLtzX1WTuo4DE2RD5tk
# DATA 2KTEIh92VgZWaR11h9OBw8Icm7BHb0szcZPGiFzAOCldLQWODV3JJCn3vZ2N9T2Vgnvn/qc7fjruOicDM83w3aBoHPWoATsvdHqa
# DATA 0tUAW3AFIBpN4whf1PA/dXnyYPveJ+2Nz1yx0+WWkXBQ3iUk4fdmJ+PCJvxzN41SUdSTfFigJ3an6Pb7LfGnRHPUcNq6niEDgoVt
# DATA k+tcu037td3G/dZup8YPteg/Hc5OaMHxz86gsbv50d7GzsN6Yn5//PiR7aXFz/mfGlegs1Bea8M1n1z7+tOaupw4gg5zRFsuqdni
# DATA qJZRP8nPWBSNSOUsfu2eARU+2XjRn1r2Wg8KMOfKNA7NPXFgp30uLXliXKbC5l79gxFV9WVEy62By0TUfW+Oyx4BU9lAKAILg2GU
# DATA v3v1JaFM/tEf/nfB/510Jj84BLoxPvv62liF/926eZP+hf95/964cfO9W+qZPH/vvVu3/ihZ/SYmYIbuwtDk/6Tr/60rK7NisnLY
# DATA H67kw+fJ+Az46PDG0tWrV3fyTg/OO20PuKMjLBDBfJAzN93ci2R6PBnNnh7HAqigfANqWRIep+R49RvtSkhlkGL1puopXN3p/iw/
# DATA 4Rp3DBdu9RO5gPp7VCyRswlexKCIYqUoaasiE90YUFn1J7ap/rav894zp6+upk4/nfV73AchmKoPdLEEKg+3ZWAs3QEMKNH2VL79
# DATA 6qulvu7AoOUertOAiyEEpIaTMSZW6vfghZ3ziF1PSACQECPjrL5ku3dW5zOnuFrgQ8W01x82+kVnOj2rhQ5y7gjSh+wEmljBTVDt
# DATA pI8u6ixLj4aU3q3DeOUn6vtm4krC0iVZ+ob8W+NhE4/ikTOn6Q/Hs6l6qad3a7STs4rcV6uiYkW9E+2qDI1jUfhNW4rX8L5CNzWQ
# DATA WsZo7kAh8qR4CtMPxwG2fB2TO0Ibc+cHG9b1wx9ous57t/Hg0HE54lAj0m9heJcZzPq4b3rYbveH/Wm7LT1j5ezoGWyE1EFtMcpm
# DATA vi7rWDvsq+PcLfndlYPkS9Z6axCFc61WM8F5aHtzU967Ce85Kzz/qbLCRz0GvTl6DM86Zg5I3hzNptYZgPnWdaua0/h4Wi0FcUFm
# DATA C9N7PdC16+81VuH/reFgKYM4lsEfzeZaer5Ij3fyk9FUaF2hbvQcncBL20k4Nfnu7sfJdDbEkeFhwBKpHV40OGrQWtJftKC8gjqr
# DATA +wrK7fTC/Ur2Ibm+fbb84Why2pn08t7yo8kIvQ0Ts5z2W/gL35kZOOe5M0ldFpggSRdw7nZoIWOHdUBR3Dbnzz52GqKC1CWoOBdP
# DATA YEz/qKR2cT53osQoYZQ1L+igOaZwTytsc0X8mK5ds+fx3EEa1ovh7gUpu5+uc7LXH0iUPCoYP8jh+johmmY+93NK+462ZLgozUUq
# DATA H9X8Ay2+vvgx0UWcFl4T635Eb7OGlM3i47jHSciX9wRO2Z2oF8unp6eUc3NZt8p45qbFcGYdUz3wkBwoNG6rCUZM1m5Y6C14Uj/a
# DATA 2BNr6lq2gIssbJRwh+1YuwfnB612tHVwAlv4H022W5p8O3AooQ2ErrzWvuarNTEEZRO7Oc8o5ma7d01SN64rg5RllyozSyH2s1SU
# DATA JXcT/9t51iKfeKEIp3qDOYjhIjp5mpd4eAlbdpK7ck9i/sMXMhJpBzKWIKLWnSorYYjD6qID6f3l1Yw07ub19+vJu6vX8T838D83
# DATA z6mY2rB3kuvxpm1TDtAQ9UFWuvpB1Pq8haHNnBx1+oO81ySOkSjPWTOIzA5ciyxELWqjqid7vHljFquKyfu9zwp8MsxJYysTcxvN
# DATA hugwcQJFu8mj7d093BXkauhH9GHn4HZ3Mub4ImOMCXO11yiS/gg2+tRJ6JgXswEe4t60oW4shMvnVV3HAvjsB9B6YzbtxlRZpZX1
# DATA ixEnOObKGhLnX0u/h6z3ndXV5uqqF23AdTWmP0BLRDxmSzcnZVWt/E0r2mE5X/JFp1Alan7phulzZvorXYVOf8+yKw6f5xOQQwt0
# DATA Hi7+dNbpoUw3mnY4+StChXT6Q7Y7aJ9ivPk5LF5yu2ItbEFX4qgFNSF3mQnM6mwwIHD62iTdX1/+Xmf5B6vL77eXD17eqN+4dQ7f
# DATA eBG9pfIpi7y9Uc7M+qg/Jem9Z3D+E54Hb2NOcviQIo2snM/tk86YBBS+E6GAsn5vb/O7G2RmgJsX3J3QaSi9v7m7/sGDjfskh/VP
# DATA 4D5Jjx9sPtzc46f5izHakvDpxmePNnf46WjYPubsYaYKnc/LzJ24r+jkGaZ3c2dk+Gw4Oh0qvUCialpiWI4TRGeEdnqUOJ0XXVyz
# DATA gBu3qQBjsK1mda8EftaeTjpHR/2uKmMv62pyp8VN4B/vr66+t/b++9ffvfnezdX3319TtxYqRT2IFJo3us0hubwm0gvYuzO8wRZ6
# DATA EdG5+OkZyWaRkbVx907bqhgPIh2O+HmaNWbjMcjCBh9M1advKFvb7Z2NXaC+sJb31z/Hfz7d2PgE/324vbX3Mf7x+cb6jn1ZKVuo
# DATA AlobTdBBm5pPTLfYZ6gzwUNH6AEHQY+QC1BDtulWj97087auR6H502fJYd4dITSBLmgfA4Fm5x23jzO5r7bkwYG9W81j6pDe3cZA
# DATA 4Te+vdX+ePvBfaz/rEjUGbhNVr/nfFyRr/VEq61vcAiLnp8aOmIIFFvUNY3inKy42jauyPfyyQgYaGdYJBgjSwdWgEVsUtFINl4c
# DATA d2YFec13u5x25QR+J9xAIge84VxwcTPfbfmN6gMHs7nm+87IPNOeMhRGkY/zeFQVLYwuVOG0zc0u8zlz7k9qi1yx94jnb+Yv2Y6a
# DATA W550rNTsm9sGRic5mk1ntFRDtMkVCTndGr2Sfb2ObVVjwcNuV+yhxwV6KXHSJhBokh/A4t4GeXkK13ru4knnLIFWh8wLOgNCgEiK
# DATA MQr8inZ0npIr6pLDil8attUUT2m1xVWKe03b1/ECa+QMPg/8KuW8M4YGyWNljbkOxG557fryjbW96zea774P//e9AFAjlZ4+wNX8
# DATA AGNGoT0h4c67XUU4mnpi0WOCWNgm0sdhZ7CLfJ2AkVBcpayZ6NRVI36fZQHkV2qZ8dD/Wo8ESKGgdKYxzsXa5167M00DMW1fvV1n
# DATA QGl/7qxvrVx+fQJQMS3Is9TOFjSziGkL3eNrUipLlmFNnw8wHJRmbfR99hAojju90SmGixbWMEw1FyHfY9TsdEeDpnUWROQiravA
# DATA E7H22XJmUN+B1EXJheoq4BiDMGum1+zlQD8fw8Kh3qlmDUVp+swAH6knVNIeqle8KExRF2JC9U2xPplPP5jFuy8ohbeU3le1sM8f
# DATA jzLzM4dEwiyrNdq6b0YN6aocrdx8ZtbcFlRP3dPA15DMRTPHPn6bZBu47XMJ/HXj+iJ9fqT6qvWxjqhqi6kSzQN/kqg6ySUVo0s6
# DATA 5SjxEPEUBaaCYKniPdsaJeEWtjW7dv4gS+p3YHDKtdpGlrWcoNrwXhGPrEHYnZY6VWECwp/7y2sH/j6pvDas3arfuon3BmguW2Rh
# DATA 7KBrVuMqfV8nKY7RTIQ7gnXGg/xpp3sW8ZSVCQyXJ6UqaN9RpOjsMLy+1TVn0/51lK1LbmJomxn28p6M5lvJPb00CQhFsFmmpKJU
# DATA XmtJ/hzGcHqcc/0npLkhDtxBRCx0iUIJRi7kdH9kStTPBz2SMp0rmzk4IVlxKQdRUzVawy/rMQZWxrkONFEUPG7ulUOS5I2aF7Yi
# DATA qG2GPpco1ai3BA7u37dp8unSqpGuo+x7nbLIXLE5lK7XLhKY7UzdMDn9p0NiRy8LmFneCa5qo3BykRbsw0L4ZfrwRJk4QZWe2xsK
# DATA OZ7pYfSjAyJaqlsmCEmRnzY2WuuM+87VW5FJeK60ujXSPmGUIUZbkJl55fBsWe0dis1waAKKZDporHOUo2HMmAls1Bdj+rQd8rWV
# DATA 1FbIW/gYPBRYFtiDbeYxPA4rue4hHi0Vb1OQnpnkRbTvkGUHU3CzLQPn0vDo0dFRkVtq8tV6ssZeEG6lCm1s7lx9h2tsKc0h/yR0
# DATA pT8m4U6/4epdxkYybhwBiF4xhOh+Sr/cLI3OC9rc9EUYEIEFjQqHIHow58ViVJWmX5wPFCYrXObIEE0rdJu1gephJyEowwTu3f1R
# DATA L/XiCdHFWLBY96U3B2F8aqhyyhhAzjcTlff7/oyNJbmIYtw0hTQWBOqGfdB5I71gzHyIvqS1WD+y2zwX6u6CPzI/kyqVoHhqWhK3
# DATA z4cgFD/zWaEzIdhNq5q7sVrK1CnKBVINm9fIcH6r3itB9+KVblAVcgdFpXeOxinRaZBLv4M3Lv5Ny9yywjJ4KYNrqtMqG7fJfTh3
# DATA KAYVUSBxs6Hn2E9BeuwTOpuOZ9OyfJZl9mT2htFdJm0ArsEh2pKhnsMRetNgbWlJonKncaBro8FzZfjTZQVcgzGTC4H3I4dvheJV
# DATA T3zkjf6R9b09KHI0Hp7VrLfAC7D+bBGVKowLbvAJ2gnO8CLjTICKoCsa3WPoUM0islbXZDu10FeCx89P2trbwZZ8rWIOR0L7u+Vu
# DATA w6i79x7v7rXXH22297Y/2dhC4rqjEreSDxSbhxOdkFGpiFtOVQ/Xd773wfpW+/Huxs7W+kNSvyidaacHwhPUoF16rGSUWoyPV/do
# DATA fXf30+2d+3Z16hPskzU52qlAfmqWgRKa5hnUlxUqqo+FqCfUn/adrqlbOxerPPFXlAkwjr3NFTFfoKt/QUHERgEWZVx9ESWW+RPE
# DATA 9TDseT/te5KGfRnBbWjkn1ZLOXjzF22q0Ag+XH82Xw3Mn3N5c6Oi84L19Owsv4bpw1hdMUHdu61NTP0j1tsu+j+wUObqbKksRFjY
# DATA NyKrYlPURkUk57hzhobauq3ada0vkcmRh0bfqVyn1Z0M7hZ4LfOtvhwq4q4uy3jWg7rqkyX7HwRo0royW/5SGHTq0qIK6SqzhXmv
# DATA RQloKhkDjS39vf7RUU6YZ3wjuE2NjmDOkJeAxOtxY/Kx18nrpSt0LGTuUzX58FD9acfWNKPDtUC7lR3XHYYbh6j8vesJOnCUun5T
# DATA dbSpTJe9A+4LFBjCkHcon1Qyz1Hc7aHSPSobipBontb0vJRB2zDShi3ziUi59zhp9Ac8oY1KOVqb/s49V0o9tCsdiaDQTF4aIeMc
# DATA pcNO7wwewg2WAkxn+1fVglzlbE8zBTGBxZVul3N1dEE84U/nfIaKOmDb00Ka5+5n56ndRVLekFegkA3ODQJVNLXh3yTy0TyZ65pH
# DATA wx5NcujB0+OptpvbHBHu6yw8N5IdsnwkZhncKJ7e5KwNQo8fkJHeh9WD5zoqkA3zTAbDo+PG+esImzMgrDhmdupM79muxWTMnx7D
# DATA IcGufYd2egIfIJsj+8IZKqz9bt3DDTooHy8GlFmdEekDFfOiHUYV9gEpRWXB1QOeRvplcuMQTIasu31RI2KANlBOsiRk4uC2MmNH
# DATA yGI5XTewj9W01rjURiAdo5e6UncrT4IqER74sBqKHFQjtMzdm/HWvpWsG98ktK+A/DsYAbsVHVOigVnYA50ciRG0ZNjtIyY2gYYn
# DATA hyCg9gZnfAdsRBty4rPffIrj06yuvYp7yesq5lV+lO/JeFmbjbHPfdzfkxzP31if8+nIzEc0uB+3uraCmPTr4Zg4yebiXVdVmzNT
# DATA WXnMZW4+61a3fWBDwFb0sInsKH7tYE3F9l4Jk1QDkDN+EGWXIgtH2KPFvSMMTpShwuK4qVJuuPvx+vV3b+0+frhLfi2c50vCIBrF
# DATA cQde1sYezOtx/qLXf4rHk9Q8CTGPMSeJhN9Phimbg0gCJn28dXN7Ohgd1tJrQvqzzOWhTJF7wsVkmq7KFrp6gKzO5ox2If2ciym3
# DATA NqcMP8QChuv4azGX0XUmpLNm89ftxJpu0isV1PQMHqP1XUQv4VMg+fExHfXoUKXRUPRLRaGHMc0kD6FDbeqHgt+OFLfITvSbklbc
# DATA q9RCLbHmYNEG6OqyjFcXFdxOnnMwaR2Y9tYa3NBjjZCUFoaH275fSndoKrNel3UHxJNlBmeLxXXHenJGZoLSKPDwA3UTWpabUNXX
# DATA Kqo7GtCNO22NtOTuHRAfvbu6askPKjjbTHYzWftvP/rf3kU/QL5vapti5E6n87ZIVO3c6NZ5QacXvItYkankPvxvdre37hMWdelV
# DATA hQnO5W4c+qkmMpTDgqVKki9Rb8Neeg3LzGURAGoepGGEOYUqWhIOBc1m5YG0a/8S4k39PCHffPzne6s337vpxn+ura3dfPcP8Z+/
# DATA 3/jP7dNhMhqCMD0lRKdenjyddSa9hOwVt5NneT6mKCc8YMBDCFKB/FLOjA/UcziQWDwaCUo3PMmxZYVwyhOGZdBxmXAUhyP1oz+W
# DATA DHxvHhl6PMhfmB+zaX+gf007OtbTJLzRcaT5yRhJxdLSHroYJirnIeqJGfuOZitd2tne3lOaekZO1eWWCUZPY5NkS/c3Plx//GCv
# DATA vf3p1sZOW75MV0bjqfkoXXq8tenVWBBR6sm/ZQ00FAxWtnRve2tvZ/tB+9HONiIJurXNjk5X7HR3jZ5fIy7RZIQ93t3c27hsLQUL
# DATA 7PcebG5s7V26K4M+hwQ+XP+sjRW0P/h8b2MXnSJNoIx+ic9BhKYpbO9tfEbzm6b7j4f96cHSfUuaM0p/2vqizaI1XVrHK2lrmE9P
# DATA R5NnKB80xCOoh+kBJmqelz4gx6zWCcgyfTJgS7mlfUk2eLCEPLMFF0bMk7e08SLv7qLbYUufSTmPSdXGWaFeAe1WsLJL7FJJ3URO
# DATA 1QKZZ2l/k0FxD5Y+7SCv++As0jGYC7WkGx9ufoazs29mYgtngmIdD55g5toBZupQj4CZHuKKPhnaQjHjRfR4EnUJPEFFK1VLv/7o
# DATA EbbkNXSPVrZIzQaRLh2l+y/Nl+duX3g/JHv3HsU7IvG4UozNFqZDxsh3DUUnNxsWRZU5kKnsHOFm6+LvSPaQEDSkZlJFtzNGH9Y2
# DATA y9z8sCIZKrdO/7WTcalbiuxAJ7pFu5pqGtnoj9tOScr31e9ObbuTCSnBm3X/xSAn2J7VhPDT6UW/aNOG6XaKqft4RglF6Qbl39Zs
# DATA wML1RIp1JeR38xHWA/M3zKe2q1HqmF9RKOS2Mp1BEJYWjZlQiQ6gZ6RPNVB+x3q6zkl/QK7A/fEtimJMmymb/Q1yZ3+c2m0ewUFg
# DATA u3wf+/aSaPx58vLlUkIJsEW2xN90CUKpEdVUx6ORkjtBpBxN0IdqeW0V7iFoxT2j/Tae3oav+t2TMX+aw3VoWUV/fX8Gj8dw45Ei
# DATA z29VFzo/Vz3C39yhfv+I7v5XB6Or0iI8fcnzcJ4UuC+SlzT6c/O+NxmN7fqOOHa4ZIzqbfUooTb4PyQqauE4gSlNbW0yG+TKGGcZ
# DATA lPAQpcOjKce+cPgxfcDAazk+oPVQp9PdxqqmBi8lBf4RIn9ZtUXqVmR96O/mHQZ6UHq5zpC9VymdbgJ1c3UKyKczLPiiiPEiR2kv
# DATA J0+IcFs9YbzhWMfpCEpielTu0JTp250aznKX/ntE/02FUFntZ+EXFWUlNVMXLoun/WFvdFrDEFj5W3sLrhM96ulRQy/ZG7k7GKED
# DATA P3kLwqju5RMQDYlgoByJ8eSJkMukO4HrdC5plHle3nj5qWh0CTlb5BvsgcvtA4uqwLRtjZLRKfrtsSzdR7M0sWXU6AKfYLuz4uwF
# DATA EL8+Ir8hvFjDEGqQMDoT8lL9kyfFNXP+4ceTl6iXoUmACyzwC9TrNB6CVLn5YHNrozTxYGxqCppsb9JT2hmCGTh3zkTtYe2gmNOk
# DATA FUnzeAyXeTqyCaf8kIkiGwva0hVGBNMSsqNOCz4YiUoz1LDBPss2fc1FLcPsAwn74lkUXw8W6CBTQXzdFgnvdnI06DwtFGu+DQTv
# DATA iRUIz/XCAud455j53IT5xLQ7Tnp0pfjXpjGmoHZdWXiImaBQMCCfvTmLleLWSL9N8Znnafz4RBfKbhRm6XItyhzhn2vvnnAfFLGx
# DATA oVhFRBFnJISj065W5NBd5V1lSxs7+REndycvKst/6qhXp9vbaNIhHyp1k2ucPMPb0xiV4y1qir2lKCoVRKJW2qC9uByDpPWQ8o56
# DATA BiEP6/YQ8rA1HjOLbvqtdnvSHeSZcEroQF5TxsDREqzM4Mw5gaOCfeEl+Zv+zjPlQDFJ8GhKqCSGiKAo2dAIX0SwEyWHdOsS9z6z
# DATA rHisrFoz5RjR5zzzOqrTFMFft95998a7VRtAOSLw7cTyO4QeolsUXfYbp8d9IKQpPHODiOFBaY5WHnTgEqee87YJXkvshFeEvOYi
# DATA XyMdq2XwT3sGY7hCIE9wQ8vh15zyFLT4x8nqaPX69ar5eTxEb+nk8YefJtZ6qXrt6AxuKEz0fpJPO4JVogpxN3zyj08bu+3N3Z2N
# DATA j2rqK9VXGo39sGTA/nfhGN9gnHzEv+77LjnccrSWmTIy5uEdkRM1+tPNTiHO9OIMaMPB2nUvl2NZHTUVJ+aaqN2wF/imgEtqXuMJ
# DATA IZkz3V9dfv/g5Vr93fMV4FZP0NrCdWWVFBhnXHpCeO+z4YnMDttyixghRbgvfc69yFHmElyjosriJ2OTj3eSVPqZ+blhanCsGe05
# DATA pTzlKrtRbM3Lv0bQ/gW+IjO6mfQ41o+p1kpTbDj7om1JNCOtuhDxRfDMnQ6Gnas8/V/DCEpHEXcc8DaE7Mm3tOY2prvoO3U+ULw6
# DATA 14mlFJfkgVqDiuL5yeh57oBdXJZDCbJs0xCDCr0IdZ/8g8klgKJa8VEWGizRZs/v8Nd15f9NjHsc49f01VizaeN/wLUswraJgso0
# DATA 8WchS/qXw4H1QB2upHmFXk+4E7XVmlZR/P/emLT/jtjXXeReF2Df8Umax1QtwzawOMLDcQI9n/gc/x4388RTLMtTh90/oqUQ40AN
# DATA +WRn+Wh9+cNGc+XgnUwx/pphoLXvNOvmV/adzOeo/qpQL+fOUTg5lRzX30mKOlBj+2sHHtQQ0icWIcxHV1pCW/DOzRTkpDNmGCWu
# DATA 5vqBCrito2MRfeGd/sVHc5gPRujRPh1BR0bTY/KIJ8WJ7YUPNDdmSBBaa1AH4SquffMj5NdhHNdq+xHGdmDNDIlf+5TsXDM7tECm
# DATA JvA+nY6IFw7PUs2K4L+ZBYRIlhv74M5lvjQM4UUyCjcF6xzu7nFaiZhU8UBfG+PV43bGoXdWXCbk8QXSyTzpKqy+ZKrmSh9ueDVZ
# DATA 2ewbtj4XZA0PTklz6cI98uYYjV4wc+cXJUqi59d3EJSO6+JXiAcWhGeRZLK45LzgQprNuFAeHbXdPXErMssigQ3yznA2bo8pmSeD
# DATA PCofRufs4judk9pOVcRxjaxAMim9CSug0RB7EOt8pkUF0z5SDEl6RF81cZqnx+cW+IZOn0xoG9cm6J5c5Jw+SSSGImPFzUFFTA/B
# DATA u7VMbY2Bx7xlnjFF4tZo+iE6YUS8rAMkDcEIIn7/YOuTGrajef0cAh1MgQhZMAu6n+c2YgbJWDpm0cwMnQ7Um03MYto91L0SYQOt
# DATA kcGJdbquxQ0VPlQLW6OAA7tLHIHgVKLn5rt7n2VZvFm/CkeGur+5485pvBIOjfYqqgXSmFNTQkne+QFRKRzZmv1UhCvXIyLLLryu
# DATA xHntxYmtsBxXnFrvrBLeKZ9Vjjz3OuQc2OCAR/hAPOsJNSA5Tba3HnzuZzUxv7c+wBwkDn2qODc+1mhVMpTJYUzXK4cXv6FTS5wF
# DATA /zMc1bJq+bt0xa2jkER3/qK7IwInttiO8IidBVisJe8aR2c70LYS7Y1Fs4Wbv2fvRI1Y6/VAFoquFj1yM4Xb8vRo+dsGg1I2V/e4
# DATA P+hNZNPI/qvkLIYl2xwkFMekCxK0qZox0Hpq7xR0fCbcPrnBAv92wHSQd1A+aeQbwVsbF1gayRAbTvs3lUVWOLO6BxMJF4MzZ1mL
# DATA yLrqwSiOSj1ruMnvgkmkL+xZ5K/kqn00QhlZXcwLYd6RNie5jrSk385iqxK+eACCjA/2SloKwVUqsSww/MdFjAqa+xuzgpNawe0W
# DATA GSVrsQ2HPn7xDSdnyiGm5BG4whA4uYooWbt149s3TcQ+fhaI+z4tw86NO/1JQemFixjirQXzLrg5dQWTMqS4tnBbCoIOV7HATrRg
# DATA MdjKy1nDKWTU174y7hGi7jiYVAHqkYaZzN3EsOyKNTrENAxtGnobHVla9KdzxG0EHU6GTSg6i+wKaxS+DxM8kk1B9n8W/Wv496SN
# DATA GazMfiV7uX5e1SwL+gMYBuxEcZ4qkuVl+poTEAqawikj9KOm3Nl+dKitTjSMZBzsSgMtkTmT7G3yJUu8dIwNViZsanGH+kdKJPwZ
# DATA bNbU8chSKgqqReVCPMg00NC00z1uCzSkNSJSz+KaX2Z+d7g6qb1yhsO9I+2Ss10WN7ak+wwwdrBvgMZW67eun6d+t6u3nQxbfeMt
# DATA +ltYcFaudCl0latdYUN/Cn9Iq7wnSCTCgCksTMFv0LVGcZyG0pzW2TkkjmtwqJqIao+HfR1CEsT9qqWSDqiYnV7T1oExfn1pWHKZ
# DATA rsQqhbm0UWfORVm/Rc9q6A4PrKqwg6dUJ1gntXgHVYdqyOepejomNwiJB3/uN68TxNJ+6rnvH3aK4ydD8d1JlvPZkyEB+Di0FDci
# DATA V4MqOoI5RfkEUUTzbpLqzarL4Li4BGoGskgKRx5LdGIxbhdvNS1d3/67TQW/52wIAg8hiwQ65YvyUD43VcMrpmVcCP+rCqEio+i/
# DATA EF/b8WzYnc44krd73JkUrfT2H//wzt1alnq1oYllmhdjdE2kVqF6rMMrha3khAdNXuPOTRVdpmpUTJCMaChiJ/FPvXTj4J1UMrxE
# DATA L4cl/6MPnGX7lkAe/ivSYjDsC/7+d87vRevHDo8mKHN1MHUTDugOZp4gpYZ6pivO6LngG8qzwr9plm4Tb6vIQTck7oI7TVwNmc9p
# DATA OgXXhkGxIi/ppMjfhnRzt+lUteBUyfu6kC8nBtU0p10G9lPfXZ/8zDZTov01RQpnR6dt5alPQBs6R7DuLj9F1yy/B35PySLHJnqi
# DATA BPz3xeYL5R/Ol0NBjsv4W+KaVZ/x32W87iIJ597BEZuWFiXnTyqr8AMVtnNsWnlQw16Os2iNiK9Mx31ymMO3d+itbK6mi1hH80HF
# DATA DnAH8qBYpYOfvoO2SPtzemd/hkVo3enTfadGHw2Oy7eS6xXKcT1mdXtxasziFa6pBa5ghrjOzHiq/ZI9VuPB5LEw4wCmqWbi3ERz
# DATA EmYP6HBBpJdUyHqwmYSaOzBdwpy3yeN14naL+wHPKVhLZyA+neCsTWiVFF+khQku83RilIhuS3ydcZ89QZpfn/A7BTr4DMR4U3lM
# DATA uNWn1ikdtVYEpUK52AcChQX7aMZO+FqY0I0jACYxHAv3XFccxpnFoUYRM56xaZ9GG0IMVxH0tXDsR6spMBlZFH0joGPoz0v01nrp
# DATA rnSGCKwDN8w+Q7fRZV11KBXbySNyLVBZMOzMw8o/gm8cTvEAPNgW/NkthDAtFXaiOE/cNb4TjsZinLGnv+cmob62XDNw9UyF8yyp
# DATA Vj4LnOfEGYOjmrOXx8HgqnFTnA1IFVKg3bqXpLKOFERNZaB3nrOF1UoZ3DU23EcHUTaGWDocapZlQyFJvJVkKRCZC4Qb+whhu7dN
# DATA h0YMQJMuReusxSpNK48/cY8Swczd7rqPgo0gZ9k6RNRNPvEXpDu/t3kr3QL2Eus0YcQn+OJddEEmUYqWpbCX8alzKRPFNt9GW62Q
# DATA DXSYGI687eWpF9kaWyiuY3kdqui7k9FzRBbQml+GM7EeoEeof+m1o2jr6BSjLr5jhgdruQpOi9lQD7CvyHizzFG8uFjGpq9aQ9Of
# DATA 5qWbQreNW4z73Ers0FBJTCbFbNtxIA7RlChpyBtsbZ6DYJZVylo0uzp1h/h6i9OItaP0cJRMgd+tqCR9vb4FNpiGKqxwhiR+1FtH
# DATA N5TZWkkt3PUFJCruruCwHElHQdmU97pj3pCEzR34aGrCq7rVStyg2cWM/jFkJ2/x/BGa5TMRuVm2EOKTt3Qc7htbO0XgqHzlmilT
# DATA N3oO+UvjRrxH1ka+u8jiOLQiXBrfvcrXXbpQabxB26b/tbTEM63EBySde8U/Si/gJzK3tnBLiSOY7KxyT2x3z6oBt4JJWGRD+uta
# DATA C5ywxMsm5oNV5ip2yS3sOa1F9jDP9sr8rayNGjxeBRxW+Bxp0BmWciPFruoWF1qAlS2pGCU/N5il0A+EdGkoaNIxeWn7K145xMw1
# DATA GY37pPVDTIYGarQIqKhGPxWGWaNn57VBjwEQP4NapS7b+TXu8jnJB52zZcdfcxn9NRuI25myV07Dha6z3TET6YT2Hp7nbINeicq3
# DATA stzXR+L1/dh9+bPWH5tEi6gjShsp8Xv4QSa5sSRIHwfOQTGFWplXkKmNpH/VD/RewqgZEOhvkjPBGP8k/Q+XsLJANjjMMps3LbQK
# DATA MFqxah7Jsrzsj88bGG24FObSdUg6Fa8nN1ffv2UPWctMR6nG2Xgy1Ngaj0aF4GsUqOeAhpLlo2p8DbdfNqENsQX8CQOqdsvDGFDu
# DATA ckjiJxXxobXvNClE9IcSbJ8FMfwmXAdW/TwJGQBUb+JLb968IYGliaiyk6uT7nK3A1XAcL3alqH4VYdyo6kUaPPzzqTfodWozQ1u
# DATA hW0iXZV5OU/c/lTxrKO0OxWqQ5lXxPLOORkrRwIrFXafEle2zV7CU6RusrLd1Uv/EuyQjxTWJZVYfKRN2cu1OpnsVH5kv0kzYZHN
# DATA cZN1lWP8u/o4OT1stbzlcDLZ2M26h9CfBMfM0Y/6btH5srkzdcSpKAxvLRoYzA5McZ8roSMUSq4VPY0wWHRHOulMkI+ijzjTD+L2
# DATA xBf0HmvizvIVRMUxTHKXQ/UPc42jml7genEE4gI2ybyxyoTH/YFtqEJOh/2AfCGD8703uBzzQsInshyDaFalJ/g+sxIa4mdRwdUX
# DATA URDoKPGFkzIT6XE+GDsmZMcJxdgyVO+lfNmVssbvXdtVFH7syfBrwB9DYoCFg112tRrBCzpDhgUeXLSCC2B8ObVlsYMjS1UyzQve
# DATA g7mzC6xxtE3Lv8iRRkuFvKWlf+3BttlC6mDU1cH6Ap921B1OB2xSh5dtcQJV7eOzNHSW0kV1io/QHVSXEZ/Qezsb63vKBXTn/qc7
# DATA 89xD0YBxSxkw3DAEz53TtP/79uV0HWsv6tSJU4bAvGrmbA9AWqfGEa2g7fHKz3G+2hufmeJn6LoVxyFAaAO0DjrTFlevtTkgQgU/
# DATA FK7vjnoaNcpeInKyHNFF4nvUwbHimYsmtdTHECtNZLwrSl1JRbEeV8bMXsMPbbkLrho6IIWnDCg+hz/VYpavFqcaM3e61upl/J+U
# DATA 922V49OlLWpLFZYHW89m6T21YW8peOVfXy/inHYBZbgYNLdGtqtfqAAPxYzbJljiWR+Ibejf6ODgtOvVl3e89ftrnIWTVnaefO+p
# DATA 24locvaDoY1Chb8eAu5U7ttBFvUwoI/rJsvC4qZbf7P2fNcGG0fd9wOp1o0Yh+wYf5q3eao3UMUeqZrIyr3whpNYPpHlkxnpRRnr
# DATA 93dlyXy7AY2FCZgJKfXCgFuXI8/SE1IvlcVVDmspQ6l2pwOizP1CIZAtg0BHysX5IKuWcGah3qXpZQ6qrfdCd+QG6jaf5WdFzeaQ
# DATA MY5RGtYZGWYHmh8uw70Ks5W4jZsQJehBbZ6uru51KJpkxCQhmJyQGm0pkjtEkMRLEjfYKXEaBBGsbvQ1+tXY2Nre2NqrJ/rX3sbD
# DATA R3uf6wcbn23u7lVl4ygnlXwAPJsoLyCQe45R1m4tjE+m8cZVNhqXggryHoK9qbhem4XXNQ4F6+iZAZiTb2OTVuA+/B4Ql6BJFO0D
# DATA QAa6cDgoNZVGBy4e4DKQ/Oy9ssXoOSg1LAzz8vlpCKlWTp1osiN6iRO1s+/z/mhWtCOxB9F7lQ1RQHrceCk9OaRDlKAMZx8Q6oHd
# DATA eJltyrJyyZfKF4fqdl65Y1JeTrF2jLsTJiyxXM9pTy72UaKck/gbp1uoFAvkSs8bi09XywWGdYbwhsCSSFDJGhLcyutJNCgHKeJB
# DATA YLGgatwI/3JIuwW2q4WCMaIgrZccjcyZzz1cKTtyzUBGhf1Tnpuc3MKYIwNsGT9G39lAvn7Cry0OqeNU4cfCR+aeNka7jfPQbrtH
# DATA KpDmXorhtakNgsZ5opnYqHbu2Wm6vYLXZvc2rW177go67tFp2fubEb3CU+HZ+r29oKzHbqGD4ISFRUrm0dmwRK56s5OxWAQzf/ZZ
# DATA XakVk5eRI8KS+VAdwMuKUwwibLuPR+AGAvHD24+W6BHoLdwrvbYQEDxpg+LgYqBYchwqM68tLKlVW6EtsAi7i740b0+a2jACEWtv
# DATA 2FL0YV91D8PfJypXPsBKQXregkeo8KI7ruRTG9HLSfBEuZwuleWJ3nsZgxhH2UlzRCIdD5r2nYwfJEUC1FC6nFRoS2+ZKRXphNBL
# DATA ell8p/k75HFp3XLO1z9IwUbRP/2p1YhGGzuo6PayNFpZhKjk8pj9zcLsT6uVH8O91P8UMzTFC/eHpNAPPqhqIFBOlQ3UiZNTOZu4
# DATA bCxxE6VYUlDeLb0EoUqCpA9On0siSFmkmYOahRJsszzLULojIpGHjh/pl7137GyUfBWw4045ZbgRqFyRJACskWgSI1aFQ/L74m1c
# DATA G8TBCdX0eqKzD3P04wKN4V3PPUJystxAkXANqRC7K7t9cFzU+btKpeA8ddF8ldFbURtFlDZqezccgbxEDg+DArI39H9z507gv/ZX
# DATA D7zkXo7DPMlG1BIxnlVdodF4x7eMakd+xhRQ1TvWo5UGQqbyXhYHCfaNXIiXf9R/gVEw0ONlXlQL9eX5qN8ryBCzQsbZCfDqIul0
# DATA J6PCIMRPikbpbfobuOGqZi98/75033A+LNOeYx1c1LznmPM8CBesqAyn2zZ8CQJX3OQV2UnM7uPeo/uMoYASpUZTqMU2sDBApaA5
# DATA UsWNlQQDe81tTB86Uh8ZJhScBw1cWsoEyKdgzvGIk8ALKT18AqnTQlvUqhI3QKsG/JFY+gGKt3HokCgIK8lYcxHKqtw8L508y66s
# DATA 2nBpzRIWtCGhy4F5vSu2631cj8c1VcDjRcsbD9E3u2NGtxxJsd5Gs4DoS+m88jdZkHC/vU1cmU+bD6a/CpWDmA+kVzY35SEiC6i6
# DATA S84/X13e9sH3rvMsQ3ue8hX7hMS/spuQt8h2TpuAZusqFsiXKilS/yXkfyRHJ9w5X1Puz7n5P9dWr99afdfL/7l6/b2bf8j/+U38
# DATA z0/KqX4X04vl5+ziDb2IZuuU9OX65/RkcMG8nfXk0WySP0Jwj5I0nnkXGHQRTd15ph9j0mQ43PfW99YfbH/UfrS+97Fi3kaHbKya
# DATA qT4bbWDmncHoKbvhobeVqkMlm7wumSbthJMP17c2P9zY3TMZKdHXk16hFfLBOj+9xY8oLE7lqLx1M8xniZkerNrJcrm59ZH+Bt67
# DATA L9SHt25GOqdL3d94RNPw7aXdPehRe2v9IflCNnSuFibhS/9m+/HO1vqDSIFlK3+YFCYxOVIVe/btbNzb2Hy0pwuYmg473WezsVSy
# DATA /eB+e3fv8QcIuJPeudIb0SajDXT3Dv43GXSGT1tX8+HVu3cQXZwASop82rpK+H/wlOKk7koYwJ0V/nlnrJ6gOG2cRO+sjO/eWaHq
# DATA 0cl/8/7G1t7mh5sbOxxB0h2djPvIowi3SYE2EWbTzffOn3wPtsbHG59Fyh4R4Petm1xmb/uTja3SUjeuc6mNz/Y2tnY3t7d2yXTR
# DATA wF5R0Ee3KOjf7/M/xXPKnd6YvpjKYxK10sYLKX+aH8JR7R8B+07PYfd3Bx24U+7CZPMVzNzGtDq0UFFG7RAjzseHm4sNV40LJ+ou
# DATA 3Zv0/uNHDzbv4UbErOHtTzY+d1T/cRQ4FwFO+o4zwXCTzai5ytJAMDjc4dk08KQQFL4otqQXAbUA2FzbQptTudVtWKt4vvR6spN3
# DATA ZxQxUJo/PZjHza3vrj/YvE+zCLcloqz0jZoeInEeVKKHZGCyhWZOYgcEIBBARfi19m1SAKRPnlDkEL2o6Njjrd31Dzfa67u7G3tE
# DATA gtPMAW62Cb2dHgsF+jh+M14DGVDzioJyVLALGtEZsRfe9VGQEIchhsq2vvw9Bcym/2w36KC//y6Bs3Um0yhmE77ASXjJURuNRnrO
# DATA wWKTqYWi1UijH3vdqH2nCaz2h+PJ8Ied2YsfDmeDHwK92F+Dbv1wMJ7SHxkUetJoXMu+I72ibH+boZB/JL1wca4zHclWzI6O+i9g
# DATA +57mmA1D7siGCGWXWNEIIGa7NyLZ+cL7zllW2Xt3k+vv3ljgCNzffri+uRVLNqSJGdXYmGBe3DGtD6wWH/Z+b9iBn+rsd4puvw+/
# DATA ZaLK8OkuckJV9+wzagPASe5bHq6CD6kAE4QtYbOmW2vn6g3tEmB1tha/PPoKJxvLGtKt8jk00izLLjrxURqNyr8AdNdxY3oLaO5q
# DATA k+NNTtfUgJ12PJossK8Zr8Bs6//R0d1xOp6CsDQFsokv0Fw4ZfEXn/UPYSoL0hWgAvfFzdXVOSybJmj384cPNrc+cZ0s4+Dr1UDp
# DATA cxqzF2V96x6I19s7bqO1UcG+iHhxJ0BA1uWXNxl1PKuEla+Ci19ktj7d2SRXo5IhmHlrWfNmuWAWFLj35rNJndna3mvDhxv3oB+f
# DATA X7gjZGS/PG79wj2E+h4/WN+h604p9HybLRlMUcgrn9qOZYiwaY9RdgaHWx9tCWS8Zh/xgyzIdGvOclzR2D7pPMsN4L/JT0DAae++
# DATA 63Tb/Fl+rIiimVYDskaN0litpsyAY3Po9pDHjZ0onVKyq7R5Ugy2Of/23N0mpS4xNLGWJcodduj7AsfcrDadeMkay12FN+2jXotb
# DATA DHTDZiARv+SyNAPSSCTXgD4+ofmpoh+V6mI0U3EuWDvuyp2USqelysArsyvsEyAbwE/cUH5wLA8bzoTc8mZHMZoR+s2ZaWH2Erz+
# DATA YHNrHUgQvozZ69pWwgdqLrNSL4DslndOIvDCOl6PSyyYgEEh/FrEyzxyg/HM83mpFXy6RvqdB5sPN/fCZArS27J0Cp2jaT6ZO7pY
# DATA 0gVyvDZ97g9HdW8I9u8TjLtoDxmBuEat6q/0L/5I/9TfVAhXNP57H69vfbRxP8zjUBJQ6pCYpreJdbpmx2SthIErWhhoutGKrgXV
# DATA MvPFN3T1cV+qph9MnNXmDe8jsVsaphYkMXZ/renBkarUDKYNvABS5ZruxIJUK6lClApSSzHRtTIYVilaLilJlWUQuIgwxUtsOnfh
# DATA 2NSA5kRSk78V9leR3MZqN5sfVlNCny9mT5y7PUKroX2E3fm23kTYKZ+zgG9GubisCWrZlE6+FlPvjTtnWAa5FaN/WSp/Jyg10OVX
# DATA Zwda5F7PlE3qfLi5u7u59VF4u3e6KxhcLdVvX9VowECeTBje3QVm0cmrVbOo9cPfAYujhmwEBpXnWfQsUsBFfOccj/SC0FfkKfK/
# DATA OVxOaQKcObkP/9oQ7FB80hlQJlpsY99CgtZA8QLtg/AeZLFFAxX7atbkezmXaf68M0izCnxWU03jcNQ7q1NV90b0mhFbKTzKK9Zw
# DATA M8gAt30LQ0f+JmORUbSx+37bXjrO8aSGHzIWLH/2Fvoy6aADClasdV+2ojuurt49G047L6JaauDDMI0XV1hH+hjRjJFirHOaCfiB
# DATA c4QXPZu24CVCFxsNsOIS1SRr9ikhDJ2KfCrC1RW00hTd4/ykoxywC1b+0m7CQvvq/YEfcOe+9Q7WQjOlRKjRaSHmin3pw0HJSLCo
# DATA hVLsKPfxHen2HVvlJbsUMRhB/XS3hmZchJiwj95kwxOZ636PArjQoMeO8tpHn6D/MCqW5j/gWmEb+1jZgatwNsY/W8mqylIx/cto
# DATA SGPtKXWt1yYasbzkMPK0wWpoDf+snuNmP+m86J/MTsryOdjJG7y8DTLhUpM226kKUY9Z09O5BrINQim6s3rj1mp2kGWXIDZ2MLEA
# DATA C9Ls8TJVoWlLtLneBPj6htqnHPusNqqxoF+kh/SBE+w86BF8HG43Nwaa5RUrBIjBc6JBQGxfczEE1QjhYaML8hc2hcF5Q9WojM8a
# DATA vjRmNkr65MXqKim4VT9kl8hPn3hnc+BhLj5BCijw5UvW75+fO91Rgj2N0rJ5kQE7W1Sm56rbQHjubXy8/eD+xk4bkT43PtvzesIz
# DATA hyEeNW9eXaVwSqkWuBfKvMVbESf15urN+Kso9XiZdg5Hs6m2ydOvFauB80af8sTk5BIh23QhTefOxr99DJfL+yCpfrSxa8RHBwym
# DATA kN3pYQSgZ9wQPQxRJUbyso7p1NvXfaLuI0PP7ErbVik52Zpg6sSbdCNdaDQobsO6PXiwiUbE0JCvKegBE4RSQ5En66t0iy+BhDU1
# DATA VVNEjX0CK/hDdm5zIe82wYIenOcDow4jn0RmRmS/DHwhcMKa6ggYad06InVyW1EAi1xNPfnT2WgqvraZJg3BoTHx2bkF9FdBlwSH
# DATA 1yaxikpJYhbZK9qaOp9suC7rYhBUc8X8eXZSVWH195eQ43Y2tpAu2GJcbO/w8pEfl553mAtYoqnSX/NjlP/EPi3LbMtU3jbRUApS
# DATA kyIcrkwTMV99srX96RZTViVZuZ239luxr6o/0FtPm07Phl1bEWbpuloRXddiOopvTP0daC5IkYRDiikcovrtKqWNHQ/LInugtLmA
# DATA NvvTHXuwTsjJxmf3Hnztam5R/WCoSomyW5S/PGy6kPivjgaz4tjFMKraLq4FwtMt+6oovXaBDlqWg2lBz3H7kN1es4ICxO8jHxbA
# DATA jdrkatGSHBFI0dqIdyPJ3YocdlQHlrxo1dI6EvhmmqkcRFlwg5V+wAcn/a5Mrd2Zkl2Ap2806VDacjoBlnOo5f5I076MmLDoYdrA
# DATA /9wERnKcSyor2Y66tro/IxFVcIUWb/GjPEflKGun2JXVvzDDbzz2PPa1kAmLYhSTbtuhA3Aoi2m7hDQYytawXwU0QIgvt1libJXI
# DATA el1O7wR5ETUkOBP+9kybGsGv0qRpdUxmL64ChZOG90idOFZiO3kUHBYZJK/Gx+XJq7UdZJJ34Q5pgb9PR1PSz3EwJiKFSkY3aQhu
# DATA hVbKNnnfdG9UE4wSHxPJlQKN8Whcy7wNr8q64UcOS3LsNQuQMWcFuf7SA1PK//i7r5UDSrJvblQlCrc6g8mdrV9+fhcZWTj0aBLx
# DATA xVKNeynHZWPojOOeCzoqsmiJ7yahh3mz1OMsLtzt7WyEplH/TCHIOw07WeGR0ALFh8D2Ki5FFqt4IvJ4eFQOMlj/ea7YgPrdno5q
# DATA AnSJ4Vuw92pZ2QRWux/RYr6JV1aZBSiOJGIGRiuqs2mkJgS3rkedlX+vjrL6XiQu2gVoro5/WY5jsoD9qsS4aCHhegEQy0y/mpUu
# DATA j5fchIY6vtNyulJautd/mhdIqSUqplEcd66/e6tWXv/X4VgRxZB5A2eL2P8u4IBRsrZv0Snjirs85AOhHvSHIzqCjk+E/QX8zJpz
# DATA PWYXcXEoP4cmT6rb88rPmOHqj+f38VBC6m3nkhO47yK03626qSmb7yAs60M1NhdKLvwmE2SOTmM2Rh+2GjU8/yMzs8usM17gO1Z4
# DATA 6Qla+5oXfzFXnpKOfuOePG9z9AH7IUA7w3nC4cgegKsV/1WzMzVF1QSlYtMFnB5EQvZItr7EKXWbiEdZZvdP62sIFcZV2GgvdhsC
# DATA 0/FtjwF8eOK6Y7q0fffCGMTMVTQRWif0SvrGegPpbuyd7nftklbRZ/0ha2VFq0WKWVJrGZsdvoa7TWi7u5wd1Tymxumhjz1GOAN+
# DATA c5Eh7puOL2It9D8Jgn60tpEKykQc0Ky5jyKGIS4gyl0z98EQtK3M+SBiMyttg1bDG+/HG5+FA6VyCwWGcMTAnlF9Gi22yEf9YeJ0
# DATA ODSyxQxsEXs9VVfZeSpxIaOm3fMFnBaR4eToxjsejM4QgyymgTRv4S6jo2cdCZhS30woGDaygZefr6nMVK4iydaFchWBj9MGkR8v
# DATA siSMVvFcg3PM/Ef10Zblvy9qXcShpkHAy6N8QmiI4ktSgv4cZzsfPN79PPQZcW71tmxrIwdVCdURHV1shmxtxHAaSakpsegnxfPu
# DATA ZBq85ccUJg0yi+v6za8ewM744AHmKVlbREMXQFE5V4tFsnvAvFi/tz4IFqsaovsii3T5FCJt6AthatcG+RFGQfafHk9dRlucFQ2k
# DATA xEBrTpwcRMBgZy/SLJ53nIGo+oeiBWaYg8a9+w8eSAKGWZG3Ce7Agsw5mg0FWURvKamCARxhg3Sm12FbUaib6qT+qjIRutNAozN5
# DATA Sj1CbZz0rdsmTEb9C50/2mPrwZzXM3h/4LaC2C8Yed9yKgn1ozj3dD/EP9pK16ve8prga/qrHVGiqhZrTgUkGItKH19wasa6U41b
# DATA it6oYtc5u3ppWmuB1O5Z44NV40U1hj4qgKG9Gkp+9/NdjSNPNE3/2n60tb23+/jRo/OKNeSDIYen1iV3V9T8AR/VT4wJhfICsIMk
# DATA KliKKRwOnClHe63em52omIsu76mFrTcxzXDcN2MD1Svre5vbW6xr2bVSJi98yCJnZO7hKj09c09QdDTre9sPN++1lTEZ+G378db6
# DATA d9c3H6A7ue0T9I0ct0WPXHDseNlZMUN/BkfP3jBYzPrdLjEc6aPoVWkfM3EKlnMWVuqWtveafLLmw5+akNaq4xiu6txjpMGjShk0
# DATA 2bJIqIwds6WQxV5uP7F5S2bONgp4p1HsSVeUW3TDX6e2Mpd7n2iSwVgqhIhniZeu4VO7sDChsEAXopCDbGowlaleriQpt1ak+LcW
# DATA SvE659Ab1V7LqoR8Kfk5iv1+5YUYFlRp4z0i7xcM4f5g/d4njx8RsGlVSDqn1QmE9bgKYIQgi2ipA3KHnmfkfGV9G1iio6qBSedU
# DATA XbNL7gjO7cDg9HhuI1U3/zAFgJXE2CTl0HkBjPNTNwdJy9lAnUn3GO0CzTL9gxSAvtpIPxUaibegUzAd1CqEumDQfdO6BEExClQK
# DATA cqk3HaUawh1XhlNSDZHhXmvlEDtOV/v2RT1UR6gJoSk7CJLg1qLaASk9Xz0gBbNscQ0Bn9jUlmTMzjKnwLkkcxiDvw3twiWHI1o6
# DATA i2TM0BvWowUYNWCfbiJ3ndOQfJLYYpQ8MjHzpC4hX65SNWzC4g+eCs/ENsQ0FxxeOUG3mtw57BYXqSfT0bMcRMjRoFdPhvmpgIjW
# DATA hUXZyB1qHWKkbcmkECjpOgd2W007Yp7FIgzicC9/jnNqfeO+XOhWynNM+rDPd/c2HloyoNoeThOwWWoWehm6ANEUWW4NXjS9VEPR
# DATA /qurbmRP2Upaapz4ltYBK9GSLg3WWmtNRJvJmqKjzUp6Vg+EL5uYNSOUTFHiJm2Z8HPe+83kTY7Seeb7Din+pPYZO8s4PDQ9PT3l
# DATA EDbchEC24jsVC8CLi8UxC0P05pf2BfwtR0jkJckig2KDvdsxEcSgJ9MG8lR+Cn/jgXOmEMvsvoUZ9GpViyJnO+XDjQ/oj3M7Bkvv
# DATA JuLNyo3XQz68llyfN4P6C9varvz1nJWzYQjZuTMK7MQy0VF/2C+Oy+iZoweVG4TlMZsf4ub3pS/aOXZyoadBEcc5kErEKIOVmmoR
# DATA ihI0HdU+uhSV+DbvfhlN5iQ34FeqI6QmgRoiIcWSlZDL1dXU+PrHxTrQwqx0p9YbmqGKxrVqT6qo86xnkchnvhG5jMaOXpRFrpv9
# DATA F2ROLIpowph5W4mr+T6ckCH5ypXuWVslKcVD8596cWkLoFRQLzmOby52Mzlz6ZhQLSFYdYs+aUnckJO3J5MvYLajznpCKuFwhlYs
# DATA LprFZXdrsAcKgd7eBTHJPbxEx6TpBQX6OLKfL+HjKhzUE/2DFyEi8kdnCxdvAYGeipVeIniRF75FSHHdajTuygO8M1TSRk9N1bhV
# DATA nRe5ceztrG/trt/bM9FKCuA8ZhA3lxqSSktvT+7VQSpi1ecifMPdmEsXEUYjn1psx4iIhrPM5Xr5izGIshQhae2DILG2s+gC584X
# DATA Tzw3qpI3XJf2IuqReReR7mxCOqzWG8lQYid6rrgTtunwvbr8NsufKcMkZnXC8tqfhJIjxKczuIaq7uv7pDnvJoXNgDaLmXd6QzPT
# DATA Uh2Yq/bneXVFXc46aRGdpSpBpEqXZO8ORwy4gIpA6urpudeSjVawlhInSw886T+lYDD3aLmfLrlG8XBcXEtWvekveNs3Z+xp7shx
# DATA anlx1jlplUxE1A6ib0QyUvs2FO/jJfppxEa3lXriHwBflI4fE7xveKOUD7xdXT52sy0j12vqqmk0IuOSfBsRRq2e+qh7peJoYKrn
# DATA 9nWd7sa9QCctClQPz0MFLapHjwyNmebd3m5zJt5aogoNz0WGEhmATQKpg4txFbHN3Nv+7sbO5xhS/uGDzXt7aVZFt/Rw5x+vcFjh
# DATA SoaLw7bOEpKlT7vuE2U0ko/nUsvKAX+TvFEKXNEMx80dXM7FFkKfjfCm+Wn3VBSYkSUqj6hoI0xpUX9mpcKPbayj+fVbUj2Q65pt
# DATA IfSXQi59L+UOIkojxT5je9fod5L0aT7MJ7Ql4UN1Tjy9j/ZUbGqBTfsuzhFGztUtGS7J035nwNHW6rQ6bjjysDwOTbtkxKO+LhLn
# DATA rHUOFwl1Vh18S7FejppGxVhcPLyLzR+aQQhkALpcxQK3jvoTCjIZYsIlKeH7Syg7PxUtz+HrLYr/pUFXtAE28NoYNl3tfR04yHih
# DATA W9zcoqFbsfCRN4TBDgGM77JN0IksucLutip3SbbgQANtnrPgKD1Z8xsERol+S5PFiqpiIWGL9cgxNJd1zBk7KfXUr0AZp3tbD4H2
# DATA sjcdQSxceJE4gCofQwRlyyfPY768Lpyf0hn4TNW1LS6VTIYoKbOwQitEV5gBvplhjvpUdw51bCyjogFB4uetwD5mHBFryNtjBz7D
# DATA kWeac9ksQ7KbCj6HdYPysTpa6QSI5uiE4kMo5lyBA1gXNdsEWYnqgdHjqHCUqjRtOhyNBhFXeNUJoxbTj9gLgLumb9zRgACNOrKw
# DATA PgrhgDZ2NUidWTPHYccxuJmzYVQ5ERdzuYyZ0ouqrk34d6C9hlmJKa6dEHSebhPnIrXhb18y0IWqpAqbMEXPJ5Wyr/Ktcs+owDbE
# DATA eIvYY0uUc24iS5a92m+VZZEy938VAPU8F/XPIsYq3Sn1nX9ZsSY5Sr0XIBmMsBFQDH33ioZz2eRC984NmHFpglXIen5gkwmriDw7
# DATA OPdjPewNdekNtNgmupDaMcIHYteMyCjiKtRysXnxzrO2LrJ/WcriKcK3qBx+6TRQFvq2f+C6tNUX+0pH+lUID3X/c/3GCf8r7UDl
# DATA Vond8/GZoDg5k3GZqa4AjWLk7lG/y27E/R582D/q5xMy5Vg/BU1Kdb82f5MY7E6UTPGJVV2rFfLxzCgyi3yg9Pq1Bfm9R2+Y/0sq
# DATA xgYPsSYjZXgzzTJbFsukr9Qb5+auehSF1rowvJYNPulgbKl2LIwtE9v/LEcJwsf1Cez/EQ5b6QXgy7C+m5AoicKUIO5nF0WlnHYm
# DATA cOehAHDs90oS4GUIK+OCGlK/tAM2vBF9onvie74aCK6bN90BCISHwa17KaO/ZqMACWAhEF5O3v00b0yeDkaHtfRammXndUT+aw06
# DATA J4e9DhVr+hng6iqXCw8hpqv1MVSGuSjGQneeCncpJ8K1qbexiXVtKtk2HhgtMY9NBSvokcEyoE9HHTd/Y5yXtS4OW7ZvhkNKHbcf
# DATA PUMlvj+LKO+ivj+OoULrca5EfEQWDT63teEXdXRsOxZM61GQBdKWr4Qu9lJLjoxyHyKBqdyEouJYxPOuTDwr23yO9BUZk5G71EzZ
# DATA YpfCUqQk4OFljQvWtWqxbVorvZ9FodnDr8v9ECLFF75ZfbSxtbGzbhmUv9bL1WXvH8bOb/WIS2VeZIUUteJG7EYVxPSCHhSqMgrT
# DATA uVB8Rbro1Qd9j0pvmplzqawqF/eQqoL00Z4E7UcbW/dddF1j7yiRki+i2glNG5ENS+Nb0GtCalponGZ/R0ihGKxZECq3ycdcFXle
# DATA PM8RZ7y6sDIZIt9Wz9CflltUA3sja7jQo17bW5eoL79cnLnx+X46JmLJbsJfJPe1vVpqzP71weux095cedPEay3KwmTTGEtk3euD
# DATA 9t53Dn01X+Pv31Bt4KoMvGl0rh7epJU4LlOdDpczQ7aVCgQ9HbA20hCCCPvczT8K8uKEXKWe0t+N9cnTGU72I3pTs2ClW+kmM/Dk
# DATA cDbsARtPgPx1BgkSWcUuCiKMo9k0oXlDzRdmYMA+Fw2dCBlrRkTzdkcaq6XLyzYyG2ouW4+0IqHsC5Y2K8tYSCwwCR2YGa1mrfyO
# DATA Z295wm6fi/VHJCBkL12eMBYmprBxqlvDObrEZ7JtFu6gIs/L1iZSfJgg2OQ7+ge/LGjDZNH04vi6gR0Pzj8f4FApQM4W9Jl0PHDb
# DATA oZdO9k3jEABvYuzFL6PEUPVblOSVljkZNsfTmnmFsfzpDDpTJNbuJKIYncq63vt6K2AvvH0azJMjcroTUHdmq146CfImqkwN7fzz
# DATA 59nM2WLz5U+OfN8xU9hLZkO4m+FM4pbBqmcFUNWSOXFsJtE5UcYT+mGMF/YWqJqV8aQPR8KCZuamF8FmzgLWsTrP0BVBDgk68DKl
# DATA EsJU6G+89If9AbkY77ktRCIopnCdnwQdWgOSr4+rTm+DyjiT0sVKEKBP6sFS3M7qVIFpA/DiSvhE7TaputptXI12W/wUsGsg305r
# DATA xHNgwv7o9/c/5E60j5SWsjE+e9ttrML/bt28Sf/C/5x/r6+t3bh54z31jJ+vrb333rt/lKx+ExMwQ5QKaP6P/uf8n58x7uVVVnNd
# DATA ba7Vr5LIcrW5//Jqv3e1eZUExCnQGThyV+tXKbcGPH71d69/9PovX335+s9f/eLVr17/+esfv/7Rq58mr75MXv0O/vrt6z+DZ/Dk
# DATA 1Vf416svXv0WPrYEJ6zi/4LXv3z1Myj8o5Kv6gn8+5fQwm9e/w0UefVrfAWNQlGo8lfYGvzfr+Dpr1//BLrxY/j3b+FDrhGK//b1
# DATA X8PLn7/6sgHNkyrsavPlVZX5BTpx50pvRIATlKrj7pMnwzv4RzIASa315MnVfAj/uXvnOO/07t45yacdyqtU5FN8SVo4ek9v8PDj
# DATA 4+f9/BQBmOBPpYnDx6f93vS41QPptJsv04+6sjksFyA05q01U9fxdDpeRj7xHD+9x7Us72K2tf70bPnRaNDvnnkNiDC3XEy6yZO0
# DATA yAdHT9LbCU+5/3B6Nsi9Z/2Tp84Tcspr3k5Gh9+H5ZdXQ2B+WPiwU+TL0BfrEcK/LLO4Zp6Gs2NtAq//68nzfjEj6XmaH45GzxJK
# DATA sgPS8tNjvNscA0M6Hg16BbHU6TFI2B1gr0lxggI4X0owT3aCenV4DuztJMk7BRpCpiNkro1kdzrrndG3o0mvP0SAJ8GsBcEQRfMT
# DATA hJ6kXtNWv/sIdeYoJh2hn0ryw+Tfzvr5NHk+GoAIeWeFC90hz6BJPsBh9Ls8MujuEf5e6RSwX4oVfN4onj/FdySbYtkTqH4FHr7z
# DATA 4mRArdo10SoVx3k+jdWHS9DoFsUFPyOLovqMlwLB+oMi38cSeEHIJ3fvrHBB+INOAh4TTFJIW4SUSfi5TSqodjgsA6iS+vSsP7Z7
# DATA 8y1kg1hoF17g6sg+uLPS4dOGrVrfH+IFxRmOMSJiNe6qQB3DznOQdfqd5UHnkKflIcpf8Lj/tCObD1soqW/7eT7Bc0x1WaUK2D/9
# DATA vNDldscdPMCJPPeL4xbUZXdwP56OJs9obajoCvRHJhUHzCJmDz9V83NHEkqZqRijVQm/YMq0dnfvuANLOEbZWofOwRaHv0HmGzag
# DATA +rW7d8ZQLE/wWzgeZ8lx5zn8MXqOWmLMV3hMBwATUNJrXA0SV3GnjhoJfAvXb3K8A4keTtsUj9jZaIZLhx8rhZc6utDq+O6dXv+5
# DATA 6TeThsLfGYez6dQ7MO5SfADCqmrmMIf7MyL7ykR7taAhcjTswal26ltk0Vagr7jPebYj0y4PeNKv392eJOM+dGw2hkkC0nI0g0kZ
# DATA jQY43ddxuu91Bt0ZGT6PBiO6ReQd9iRPiNonvUnnFCkOehDiDMN66c2R9EY5L2UvnyIuItxEQAae4dmCjqOFmSByCDKpOwJRv4/K
# DATA dJ71i+w/Pd4V3HB37xzBlQB34tg9UbC77KlA7THfNrBek/EK6oOCd9XaO10x6dPwm3Wi7H/cORnfRrn/ead7hh1K/r9fJhfqP6+a
# DATA 6vUKEiU8T8LLgembZv/A7f/A7edxe96Wl2Dyb5nHX47Fz+fw/wMx+LfM3xdi7xfj7t8Ic+cdaQ9fM/T/fk4QEfz5vBMo/ajIFQdd
# DATA V2yT1YLQInF3xT/tIaNc0zHDHB1JqCWMHbYVqWdkiWQKuv0JMV9SBHoTQdNDIo1iwQWp5QZ5Z0JJA06AacPOGtSJAcMg+id5Lzmc
# DATA 9QdTHAHSx4KHDD19XOAnJG2p/qkRYAuGo3eVPFD4AgGLA6Ph4KyRbE6VDNfF7OTI8XHigG2RxtqYx5Uo0OkhhyE1JXURF2WZxAI8
# DATA 60VBiEnJbp4/S/4U9gq6hSkjxXE+GJPOCzuZdI6OcJVQIOkc5dMzPcLPR7OJ4dEyNJB0imQyG2pR8xDdqvJJI9mQlEY4pTiO2Ril
# DATA FZQz1S7EPV6QDAMFMFnDCIUkIA8FlukMzqb9Lkk3MLZ8MkVfgacwhA76cSgnOqyre5x3n5HqlExEpD51OvPffvR/FDJW1BaTf1HR
# DATA HY2hHpInrTVrJPdw/ROy7xO2BgzsDEcudeEX2NXn2ER+Ait1pColzS2c9U4faNEgr5MciPlSUFDmuR2ansOZmNJiwzdQQs9IQiEI
# DATA srHGd++PTocs5uFEsg9bF3YM+sZ5XeN9ykUKFMKhq3DKkcJ1c97ox6OClxa9Fyck4j/L87E51J1uF2X/wQgPQ7dLz59iRX3EYkSI
# DATA J5pM4B5YT9FItkZUbkarBsXzCS0ZzqU+UVjpGDt8nCsiAdvn4f/P3rs2OXKcd75fpRyyzG4RwKAK927OcIc3iWuS4nIoMTZEvigA
# DATA hUZpcGMV0D3QeCIoybZ2Q46jDZ+I4whH7Do24pz3lCzaY0qkItZfoPsr+JOc5/88mVlZhUuje7p7bimRbKBQlZX3fPLJzP8PvU08
# DATA lyRQ0HZzoRxbUOXmaq5aq26V0QMyFpHEEwrMZMWAJy+5gnyXYmw2QKWQEcG+v750MB4OslAJJbE+wdoPEcWK9wY6H9nDgCJJMC5G
# DATA 1Leo6krvwUkx/k2qlLL2Lz3N2W2w2WmGs6OZfGPG/mVs/Ssw9fNGE9n733vYnT4g8+VnAOV0uZaW6cojPPSQLJ7paFTuRjQXjqfJ
# DATA QTqmoIePEO7DcZhQbTioHmKl5CiB6+fgOEz2yuVZOIuS/cPedESPyCWyy/YP0X8d+K3Zg1t+pdnw5BeEtX+I/ezU5Z+UT5JwdtCl
# DATA Gni/TGnrPwofSjDxhBpIPD8ERaC8wCZVsvWi8nQwoAQdVIIgGj8KD4YI5yHf0wd1hBtJmSp/7/6E2u5BMHvwSCpJKZ7MFvOS7AMr
# DATA 4QmMNQ85iupd+s6K/H3Yj1Mahpf0M796MIoeHNJocTQp89bBg14EuPXhT6l1xoNlWbUvfZnmp2S0YFw9qNdnDw5nYhwcUE5Qn+n5
# DATA FR9/D6UEDvzZAy+lKU3fs/JvJaPReUzm+Zym9OrLqjSTsB8vUvWzfClRDKQ8yicSp2ajekhTqZTCmU2Z0n1YyMYDTGBUnlRME9O5
# DATA k115aEWTuqlJKjuvVqqDCuonbKFi13ga9W9j8fqzhysJ5eTbAUgVU0EcUMlgVOk/nM7CHs0GDyqNhk6NmgNS5RiQgZCWyR6MMQKp
# DATA R/MXuVIUrkkVKVzUFaZ472JMzWKZv/qQmjZqzEGtUKh8F9V9+VnXZSqaRxIP6q/3fsJTJB7GqVV+tm9dRFFOP9tfqcM8kz7wq9Xv
# DATA 5ipdkyrdhtqF1+/v3o6zqouaW2lZFVdXtppORCH+JeuixF9FN6Cmeaiiyp+lEpdXOxFqduV0mNCXg+qjXHBkq3/2UEeu+shkiJUL
# DATA frtKYVNli38WHbDlRMPUI54fmfZ9lMT9wyPqhio1TlmumVSrcneFk2Se2dQZcDAthFJs/3aodQp1AL4Dlf/DrWWkU+dXgoYOVTKQ
# DATA 4hUd0Sj+0A64Va2aR6pepU6PPBr6pWFQGtZKM9WFl+fTGT0+9KX3k9dhfgUzWQIqgQ+N8W482wsqdby61Kw0jk9KjQq+7FOPXq2r
# DATA mKo82T8ckSVEVQJuV0RAfqUugRkepXKlWmvQo4fj8IFKg9/sDQ9VpLpTap9jSmiNIx3sFjlfutNSjaIWcMYjan77nKhRXIIGsjP/
# DATA bn5zTd5ML/FUrlOItWKA+Se5ZTxCBuukNVu94aN4fFRKj49MrWHm2qHVXlUFCRfz6SOZE5d4v4KM6KqpAEznB1WqyCVMmPbwpFf2
# DATA mujTTURkkLJDOreuFgcudpfT2D8/iaIJ12S/0ihUZb/aMN2KybZ1NfdRhb0Xkpctycu65GWwmpc614IqVYi14xDNJfIJ4n6BrQf8
# DATA RxpeoIZW/vuI3SHn5kKxnW56uxfKyKW8+rdhAn9WND0OjKVyWGiWjyrwBj2ETAPfOIgfRP3Dn5XZB0PpPkSjLPso5UOwPSinkdEb
# DATA umjTLSCdHLIMQQ8RCp58VCGTZqo7x7LQCZsou3yvR/8xe9/Q9y7Gk/TAHyQe/bupf+MGyuF7FbIc6DWcVu5itVmTFWm9QQ1B7h7E
# DATA R4skMoZkdrUXsjfUCqfSDpKsfSJVlTa/Vk0lzq8L7cLzvrTRijL4C1nTqGbVmu9eX6fVw9wh5aOwc2OyM5W675Xur2HHkl/kUWeY
# DATA v4uyDiX3cIeyTKIZzQr3aiWq51Qoe9USlSx1G1mMHlV6YdJ/aI0s1qjT5KG+WAvTRTLAYfFz7Ivt5qi815sdYPZf7g3jUX81mXxL
# DATA Be7zUmW8oEnpQ9tA4CsUEH63K09H8vAE2/tta6Cztk2tN58b1MnW6d8a/duEaVUoJ66fuQJgn12+uWww1M0Ag0AKvaGk+WAyH0qe
# DATA 7AWTfU+nZVNJBKtW26OK8ZsW6zp1A5QsdBLmFk9ZA5KBZuDH0IpRHx8QInyV1iDXaqNt81XPHvxaVVyn9MTzXeooZabqcXT3kmsl
# DATA jM95VIFvwVh7wXXWS7yJF3NWTUQ9tlTEfLtACwzWtkAOSzYVPsx1VmLu2f28p+rcljqgUsbjR33djNJqCzXpjk6GfCwTvdUBTcq4
# DATA F9UxOqCkzJcmjTwSVmT7e87GrjS01ayaXyDdivZFrrG063bqqoe4q8wLOOotmR9zFD/cwdwozFGo56B5U9yLHtpZUpyP6eaom4eM
# DATA uxUpFJpeHllGlIl6dYdhQp71Qkw3aD64QyXJ1Q3PfAvwDTbdaoOwx5R8f+1VdzPQ8rH0ZtbArH5KaXCfHD0s+A2ogYRHRe+ImLZb
# DATA 6qYpoEAmkUm+zrSbq5PKDU2zGxZsW92SVsbWgl1Q7MLFIFBBejIpxCMHvjXP8uvcU0pTyDK66Lzph+kwymfwT4Zxvx9NPss1oD8T
# DATA EGE4mT+i5vbQ+MEesOluz40wP8jeVz+n6dtZ2d7UsAtut3CyPIEb+hHWRqSUB+E4Hi0P3iQTa0rjcunTV96Lu3oP/fvTyfTTV0pj
# DATA +sPh5ts85WWfxuF4lFrZFOxeH5Uv5WHBK1V0WhXsdf1OLze75SasJlHnNdfD/OjIMQ7UxCcLsWYP9+uMzh0MwGKVb2extFqfVQca
# DATA GF/VDTm3Bs9UdvNPUo+deasLM9EN1aEyi0ejcjI9Od/KVjb1PJqZUtfdaD37CZ24af911UHP4cLj8Iqt4BH/pAuOushROEvJKlEf
# DATA 7Am0XQN5YJ4PS/O+TMs4Lw4Qm9w4ulNlnG+ztR5VKAbRQ+7JpQM/8G+VfR4bLR+RZTSIzTBdzGeLOZ9sKGaWzKl4t38ZyzZrrFkc
# DATA cwvn0+ShHnbX2bJSo3VHZyr0o/80jvpxuGeZaE3q1vYfbnQ62J6GWhN9r/Iq5FuLsklWRyeuLHIaA9NdySa7zvD8dOP8s9Aoa5i5
# DATA 2lmZn08ap0uD+2qeG13IGNPG6ub42C9fP4WsYbEhP0PcMVtWDIbN0/JgoH2MDctK0Q/esedSdvUMCuazNmNX60W9xvWC87CkrdyN
# DATA 8WG3jLheeFTvZIWTm1AE4qZTU8388LB76ndOLncia+Y/3JFTVTLpnvGSZlpOov6iF/XL4ykXi3yl1rFuTYwD/17pewey6YM+hAO0
# DATA m3ASjzOXUTbOH/KiSLzmFx0NOeWj26I0w5JejCo6PMQ+5tJU5ofl8pWVOqtXYCtAzQ27ND+9b2YbxZsePcqtGOpdW9ghSH+8B+PR
# DATA hNc+sS/v4Natk5OTykmtMk2ObgXVavWW2uCFDURvTB/gxqpX9Zp1+oeXfVHjPdkASN/5oicdWfY94ef8AJ8HNATxnqlatdavd7Dx
# DATA 8c5rLHvCu4Xe95ue3xnWguP2D4L6sV8d0n/bP/CbP8s9PAgGtUFNHkYU86uiKY2Q0ZMnsk0TeZrMcwqmI7W/jW/MNmNRxe0u8Qvv
# DATA m8t216nNT+aqveh8kO3oMXsAoj6vhS/NBjwrSzpVr15veLVO3Qsa1VGtGnh+u1auVVueX6/lM6bf7Hej6mqutmperV37sd9qjoLA
# DATA L3caXuDT49X2Mf19D0E3qkE+qGgw8DmPebpwn9P/nXqjUW1E2cWyKfrayksRats/rgf+uFoO/DpeWe50ODIqIp4vteKSbwiCqhfU
# DATA /WM/qI183/ca7R8HnfbP3q/XOl7Np+oTtEd+tVWut34cNNv55LV7nSgMV4JsNShXOkM/qI7LzSr9c4yPdbpcq7eHvk+XGw3655g+
# DATA FmLebXar9cG6mNc31lS1fZEq6gFOKD5UnuADVcMPeX5/oBrLoZ7aHnyn2Wh2a7hgvE/0CP/v0Bg0q1eCg+9EftSIWofKx3bwnUan
# DATA 2Wo1DsXCOPhOd9Br9/AEu53p536zFvQPZXn/4NNX7kVH08j70bs0Xfg4HJLtWbrL28dS6grLaZTEeFZ3aTvdju6pgt2WZDJlXfqB
# DATA WJNekHc6t8UQMLeb0UjNb74fUZuOw5IEXViaOyw6wmCclVqV+vFJqSWOMA5Y7ZTbZXq/1b9FM9V8iEVHuW3mqYJZfUD70PPjRO6u
# DATA Wc6qFJOTb8D404uxk+jhBZYHsrUA8QAWzCJxWlUvZtx4cNEWN2LkvQLVjcZsLrWllaSdZ9wpz95KHWOz4TotlUerbf2naOqfvoLd
# DATA e9RJxL057ySf8AZI788hXObdvmO2QFY+X0TJ8h7vC5gme+m+da+5+W6ShMvKIJmO99Y/d3c0oketZ9Vevr+MlhB51M+ghVewHZBi
# DATA y3NL71Xv01cO7AiOozFOeQvg7P1wtseBGio5Cyffj5YlbxCORqjc+95DCAfQfyUAEeTnPWX3JBJgX79LWb1nRepVaJ3tHxp+MXNc
# DATA 6KWL0ch73duTWFSGYYqX7dMldYWCkisHVgQOPBz9FE0DlvU/9B7hyHNvSLFSb7hIiHj8kZ1qPpwvyVZQ2of68VQe1z8cqrzIpT/d
# DATA kP6SxBu1ZHIUD5YakGWyBVts1qRlgEPiq5EMl3uYPO+boogghfvne5++8h3x/H76CgUN0aJoBBhsBXer0xl0I74dFoIcTk82hinG
# DATA 6IXDnCzGe3F/P0vNB4txN0r2OMxPIS9Iv1Z0buYe7atNpHsiC4fARReD3vTpK/h6i5pzPDnUx1zkjMsrWewXCaL/o4/eq8iOyx/y
# DATA 8RD6DhU47w1o8f0E4XxW8h4i4EcoDHk0tBuSPP32KGLdjU9fCTkbwgp2/0H7Jhnhm44vWhPFGJd6o7h3n9oUtp5+HI+j6WK+t7eP
# DATA No5IJdExGRVZpCgcEObJflVZIVHB+oYuBcwm8HI7n6YTbGjeG0yQcJQNHmBBvTEEQ94+pki/pzRbKIx00R3HVJAlLzrmYrtDj/HH
# DATA CtRn6O9bsjFrTxU1B0TTcZoK/RickHi+3Nun8Ce44ZGK6p8jej+RAxfhcfQZRbJCD74d9oZ7avMnv2hERnMaiqgd9y4UIXxFfH7y
# DATA mXrjn0kPGKf8d49voDfq537ymS4lyn/sjocC6L6EL9eXrJnJ91doVBkt+lGqopF1iPQrvc9skpvf1SL6KGFr6xuido8b7d4SuqDm
# DATA mXzlxztfp4p5T5JDHYx8xnmjR4c6qnvZ42vKhusL3qeTcxVZpT/vkB2UALmLjGqa2u4dIxagFN/21t5+4P2kUuHP/dK6O0xBkQWc
# DATA IpkcD+5ercRIpHNZhN4te8Zkq9mHvpj19Wby3AZ+le9vqG3v6/e4H8ozEhZvaU/VdnacCSWD4jiqcAt/JP/mq7dZ8MrX8emDrILz
# DATA LakuNvrJZIp5eHMRysNUhiYUFCICWbEBPn1l3U4+O1r8u0SMP0oEuBgk+Kw+yO+6J5Zv66oon7yx66gyQTI1Xst+2RbtAxWXTyEF
# DATA OibbQ2qbicKmmrMhP3UEVO3RX8m+mxzRZBCmj8dmvGfeSxcLtUy3lg316tAcqFhfs1Btsnqj6o7OH5irZoTmb6onlxto1Ke5FRtj
# DATA fIv+XuzupWm+K5qoJvs5k1kJmUN+XXLR+6u/olijQlD/Nd6jP9P3pidR8iZl3p7JYmoIKYu46VfmniYrCQnneo0TE3Rf9dCzGgQy
# DATA NV/p6IJdNVi8ESJAdN3uNPOxyWoip2Xf+4u/8PZ01G7f1jFBpDggUwVMvt2+rZKC+otbZFmP3vxnHAVpbvxxX9Ly6qtSUMrYwcqh
# DATA zn7+kpk7+LYvd2TBSn6gd6xmI5JSPJIyxA0mEPltX91TGD4kLK6lHMMo5YGDSl6X6JrGyO0IbdGqFEiOKcetDTj3EL0IcVTVlDJZ
# DATA B7Kfr3G4UVkce/u377DN+Okr75hDYWgmr+7B7Pv0FWl6lP7vyXeeA3Jzn0/fwba6vWD/VST4//yu8in9b/KWniVPp3N2tXrh3PNp
# DATA xvKqBMCHzSgAemj9e8h4upW/NXuXz+/693+wHtQR2uG53lgat8wAswOZ7mC2O5h93sFsdyD7hT6Q7eW2G6tz0M/0QW3jOeOfcycA
# DATA R9bx7XszVt3DyBb3gTXRp7ez23lbMZ+Te7bOcz8vpxrPE26xHaUcf/E433mNetpiM9SLZIiGWaloy3qXtYInF8IRf8sfVC8uXkmT
# DATA 7k2RufKm5aSno6H82Hd+uLL2xWYq2QOFg//WM/yF08EZMLvDRXtA5Q49GCov2EPJfIlNxeb5megGpMOQT8TqGuWpDRc0LeTjyIsu
# DATA jWsevLoe5iAU5uccD96lFE+TivfDWTThc74DPrtPD6nD/FxZPQpriFpHddKTbQgMfMLd9GawGiigidIN2FF5xyv4uLWOAJ8n5miT
# DATA tUBG9hHOpRkZnr/EMWdUOJzuZjKE9+HCuHu9CS6z+pG8I6afFjOYDWnFgy3FP6ZsUk0HcPJQi+nDUlPNhszlKUsADBYJWRGLVTWE
# DATA F/OwrQnBWW/OejvPesvXMKev4/R1Lmq2bTQQr0t35x62sFlyEHgNfJsQzjMKPE9P423bcIndfZ4tV5ez5Hj9g+0PLIqoLTn6Ghc2
# DATA OiGxY9knoDNZeQH3xvuviU9UN8AJr0ehkCQ085zprrIr7BXj7R+VBm8i0lrYlHzeEIWL45D3GzXUZpJoxruPKtKz3+I4FqIqXghT
# DATA HfBth4jqp0w8zQUTzVqleYXRFM8I/ay9NHzhNXG0qkjpe0ykzEOvTbnDzyIX4M13/IOg+tqtqbIKi/c01D2NLff4VXUTfcjuuiXR
# DATA ypKibHWdm2oVjB7MmsHcljwis4GfYEMiGdN7eU+wSqdaDcXopatmdkl6nviYXzSjcXouOXBLgsD8SeWWrNPaoWSX9A41c+WOZXCG
# DATA mJBZHYAtTcVGozT7BaUKwi/GoHyfBkPqn8Vo1F5rq/1jjI0m3PLZUDQDbZyIHVnx7vb7Hp+JVWZBqofPzIb03sMailL1xETAjLQL
# DATA yK+Lo5eNUjHEqcfBG7ELg942W4xG/OMCy7A0qMeJNv5/lEaivCMiNqL7E3djymKRqtciUrrOY8E25SiQWQLDgk1p9ESY18QppoWU
# DATA pIl0flrliu31EQT0rV4OY2A3Yr1MzjTu4KVIuDRefKvZHgCd4ewM5/MM54KB5CxnZzlvN4efAcXKj+lt3DhS0cwL+6o1ZGZzQbMR
# DATA g4vReWNFxPvRnAp0ciTSdnnpRWGLTQcYt6ZKAjJTShQ9xKKRXPDPYruilILasvjasMb6c1rIWTd2inFNXGZGpBIWDPYpQW8xlOiy
# DATA GPZ0MMD2L8j0cV+QesPpCf3sUQnJcMl5XfGUcQFJS4rdMcZd9DPTAXcMnOeWfKX4rDg5+UFvHrI3826C4WpkRjqTIjtp77FTLuyR
# DATA jQMhzRPqsbKUYeQt85RBNkQzMjUcpbxdDJYOknhEtliqe7U+Fd6QejMuJU6mnPKhECYsKg43IplORzJ3EiNG+8umY7Ia50pdMIRV
# DATA cN/TSiFb0vlWuOSeeHtCUYbiqkQZ6zTeU/7HQRRRsvrxgKX9aHYHQw0Ch9jDiH0IVK3msgWDOcr0C5oifmET0PuYcT4ecwoRIFtW
# DATA zKaFY5Cqok6Isei6i6VU6uUc9RmbRLck8qMoXZNAMStyVXhVUNVUdbJS2W95AlV4VLIRmiCPOkm0zohFkZa0HQlSXNiPcfZOBjqx
# DATA U5WYJNXej6D/0qdMJLuQbT8kH3begowJfuK+eFy1S5lhZ6jdY3mn2JN6Kq2lTgdxMubFkXVzW07Ux5Q3Mh8H63eGY6RkJhm1dWpB
# DATA xnrOFr9T8V/L/ZQfXB3JFFDT8zAVW5h7J+99Le5JvSvDHtiUVshv40OmxnOfzWNMDcjwpZIOF/MY3UaYsE7XWClPsvqpdCjgS4nb
# DATA mCwEXFdTio2p/cvJ9ETqJ1oJNRH0kRBs1Ql+a8rhz7GvErktbZESNIMrgbtGHtvELrH8Cmj8VMrY0hCPDKQr4elCQsVN2Uc2EmWY
# DATA pJCKHAeksSMjXFGQzXXDPEWYLItqsmY+YcvKWna+2MwvoLX/6FHJMHTmR4D8JkuboPP/nf3y9Pen357+y+lXipHz1ek39P8vz37j
# DATA nf4zmDb0wxf0729W0Tn/i354TDc9xv0Mv/nm7NenX3n05bcGovM1BSqX+StAO784+3XJO/treo6ewW2g53xLb/oDY3z+ln4Qps4f
# DATA Th+f/UpH5k90y+8F1APYjmPpPAezGXTKOL5EHU6X/sxzotlH0ZTCSeKeNsEq3tsPZiMZn0fcI0bSN6TDeEa9xcjyRujOEauIsyjz
# DATA GWRzoelopMYneqmW+d0K1cFyogpPtRSH1snPb3QPctNgnXUlc314nazqmFth0mWXiw+MRG/a3P2efOcR/YoJOzyuqWF9qja3YjB1
# DATA gJ0di+3qETtYe4/Y+kThlDIXIxu/yD04ZNIoyhmmQxpPOB9Zbj+dY6Za2K2s0ZwIwhxKiecrfJ3zq99mh+aalvW0MDvnJ8Nxdpwl
# DATA cB2WgAbuXNIAeEmcmzc2+F/L2L/T0H/Rkf9mBn6pnqv5kDF4nr3WdR0wHisHGMWTf/Wa9K6CPOh145laSVSFR3mW4KUKfBNJ1qQq
# DATA b0qeksD2kuFyPhxzKHLAhDNoVwSPKrJsIZI64hHjZRZYqYVK+hy5PVf+WTkmNwiPpxgVFGtGxxgvELgJD6f0oLYY1Lm6w8xeEGIR
# DATA fD8wI07Cydx2i/WmM8fYcYwdx9i5TsbOrqPKTtOcXa3kGzb5L2PxX4XB72g7jrbjaDuOtuNoO46242g7jrbjaDuOtuNoO46242g7
# DATA jrbjaDuOtuNoO46242g7jrbjaDuOtuNoO46242g7jrbjaDuOtvMs0XaCRnhZ2k5r0Bj0niPazura807MHc5dlXvYlenxu5rNnEJa
# DATA o17I9XqznefmRFF7oMBGONxI0etxoLUmy4D0ONRAgmGpDL/ezEN8apTha9BIrbpXD6oe6DZ+ozPy21UvaBaoPU2/0Wh3V0k59ZpX
# DATA 9zs/9jv1Yb19HASNsd/yveqP/WptWG8d1/x8FHpBv97trklEo13NEuEHHZOIWj6AoBP0G6vEHspYr94KhioXLXqOeWCFntO8BD2H
# DATA a6xFz6HKn6PnNOrt8DL0nEY/GvgZPacZNP1W39Bzeu3uoN/J6DnNZsNvXz89R9XxMldjMy7UhKCjh9vcTescVTUeR0qd45NSmy2p
# DATA 3BpTozc83Jm0U3ybcnDbri0xMdRdOFpwNbgdO8RV3I6aaLaNsYoyPuSdHMOwPz05qHrwblQ9XZI5QA+369VXaLe7Mc1bsn6Sy/XC
# DATA Tbm1MhnOCzCcww37AVZHK0VJWueplXXbLSGrrkYNbbqhZDWjbuJ3vitV9RmbKT650j7HRsxlnl2YKjF68gIrxFF2HGXHUXYcZcdR
# DATA dhxlx1F2HGXHUXYcZcdRdhxl5+Wi7MQDsd+w7oEa/9D+JnXnthox1cAlv5W4Lu4fPrIwPQ8l35AZtzkYnDoywbxKTwC/8+krr66+
# DATA Q1XqQz2gqJes3pjdog5o0F1s5x4qSNAHOMYlLZ9N+dGST+fotxajVPH+qzoDbx1K44NnKGuqUCYKZX0D/fD6thH/irLC2Mwmqbw4
# DATA VZk/mGdppt7x01fes07emWRQd6lSIBPdwjkfdwTdHUHf+Qh6/kCYO4vuzqKvnhrcqLf5LJxRL9TxXGuxxWnY88cCtKjMaaaWooRv
# DATA 434Upjl0C5+IhrIlyEU80qTUnck5Ya2kwlvpCqdldz2DzklgfUaM5SzOpyRB6VVwoc5Ej6/LsouI35rDoGqX1ap+vbJdUQX5k1KD
# DATA V8Lh+sdMz9xc4e22kP+MOBwTvTi1snqzyrsxiFkaXT7nNd6tO0z3aT+1otAOixKHO9GhyX0s7rpJ0F11qRzW99XnzXfL8XpWueNP
# DATA m+/kPlfJzPaizfdJv83p509bROXloKmWcxc71FZzxxCzRcs9VxPgP7dlXbNf4K3nrk7PA+STzvNinhXENtmtb3oBsaq55iULzo3/
# DATA +If/YdJRjLiV/zOWKEWfMwpnmf6qWkrkPWnJAhIJsNGmLMUwgRI8a1FDrTSmWshQpnA2ozrJ+rrUMaP10SR2Mpfj/9BjnUP/SOvQ
# DATA slY1L35okdkTqtzqsLjyedktMzv5rJtGdrDaOM5wWSXF5Iw+ekkX2BfMNYXutUAARdXWCxVRVlEvWkB/8783F5Cu9FI876IYqCKn
# DATA uoA+PplSG02oY/P0Kb9UmSDUJy0m8ETSkDSreO/SKA8jZzw9FkEKSgMLDkDY4CjibhUFJPuHVTlFWt1CldaTl4pJwY2Vi+kWLlos
# DATA f/e/NheL6mKkVEQOtDdNaDJiWs5ETYTlMk9zuqzpyrrK8smbhWhYfTEdRMF3QH349EQVUd6OZGl2Notz46B1OZ7DiH7yUrJTdGMF
# DATA lfXLF+7hfrO5pHQfL0X1SZiMPd7dlXVxJ7gmcJz+MbSwqWSOqGB4/QJ9XSTD/aQvUhoRq8dCZzqaAIIjJaBmA92IyR3xXDQ5sDvW
# DATA /pmpE09ePlkybqx0nmQE+n/+efcR6E0MslEiQ4KlAz5mu5rildxXljY3qXDE6uWhN17Q+DMKE+yTm0E+GRnt/ViMRzXAkIkEhoE0
# DATA G5T4k5dELrrPQ1P5+12byr3pYO51Ue1DlE7WrWGM71IWjaFlA82YHo08mBywInTY/2mI/TmqxqcorITt8Xgcj3DeADkFlQqy1D9f
# DATA xKJWAxVEFlaRAtSK0FfQVHLJuFQB5Y1A8WjaRqC5Itl954Op9j1qTSGefSif4DQRKiMG6Cl34rpglfDPk7CDXg5xFwfndq60S7jS
# DATA nOfsJfGcXZTX/UyoO+b2X27HdsucmwbSObZqkkV5xE6tjeTuZ1QF8jkSTTtPG9re93gdFO/VVnLlLO+1MqKbiN6rKVe3GXVscb5g
# DATA ElTxfCOJzc6kkviORA3yZGocF5mTSVH7lEN4DCi3kfnLCrrkLVLBl0IWkILBzghJQlrUwl5Ta5Q+N9fJTE/zUlrgH8DTNTkCNFAA
# DATA 46LbY6TALWVBDb5RmlkHRk4UZnUmKmoriXrsMyGLdS6lhXkPrG8PG3Ght3mcqw+ymU0yi7erQhN1kjV40S7UuYUcrrxMxqMdhDMf
# DATA nfm4s/lo1zW3DuvWYZ/QatxopF7POuz7wv20laIz4uHTIVXcBCWc9/6gevGxwdwyp/opw2urW1fWC7OFpGx5bNPaor28Ya/WbLq/
# DATA 4GgvLCVseirn/s35tDc9UXRTFt2sm54res+KXsGNK6e5UuBNVogpqlM/7nN9kIWm11/T8pWqWNS94JfLnlNhiatzppp0XlwExyFz
# DATA zd+zLSpPc++pU7dtKnGZ6VfvQBHnTQXjZa4BPb8IcSw0zZmEOkNPnypLdTqy3xLN9HgiM042wSM9kzIQSWo/ZrVqwaYChUbP4Lm3
# DATA dEeCvsUenj0lEMITAGOyq6c+gSUufY+sO/bFtcz7yikmEO7GAo164tZ0teCyeeN6p3FW17K9heB46j6KSrpQwuczwF8cK9mCA7IU
# DATA 0nScYwP+DwXx+/b0G/r3j6ePgeF77OEbY/m+Bevvm9OvAOVbpQP+79M/MfHvd+rux6dfewwK/O3pH87+r9Pfn3559gt69g8q0K8V
# DATA QvDrs1/iGv327dkXHn0BkVBAgCATIg7yHICFzA38k4MBPg9Wf67vHkQnZDvwJHoWQrpWQQDQq48HkI/oQrJLY0Co48Oq7F2F1Z12
# DATA mXmguueu7rR0n72Y8WvQhDg8MjJ64j+J5ovZVgTgXUhdeP1Fis0u1J4dADBn7+te4qb5f6vFcn30P7awmLCS3Zqrb0We+a1oGc3i
# DATA iKwNff/b6oIHlSEgtKfJFWMAWT2MkdCLOY//6owWNTFHAty1CK8eBUh9DRbBqc1P4gE6HYbBM8QZ2+WS6QNo6ER8dllMeRisqIXU
# DATA ufXm2MKwYOl/+TFVm0/03hNd0cSlSpY4M24wjYuPJitYwN2r5WZbZ6XhPS044O6JcZBAZyFcnYWg0YCXMgxeDifgjRkF12AT7GQS
# DATA XNgiuFmDQKpoMTuMGfDMtKrrQAJaqVbLXxuiqOFi7L64v/SOkrC/CBX0L81WHyBjmF9jY9RgflFiKZs+sTR/zK4nrLWxLGI6i3oY
# DATA +Y0pthMc0IzrrMxNCU5lHx1l4AD4Mq6A5emgjMrJ/SzVoYoHFVscnw3FcoCPjgl4Kg6KrYbkzxK6lPJaqiptZb7JIiFHlm802Vfx
# DATA PogAkJMLsmnv3gJmSDJdHA29xYSKaS5n2PnFqcMIOoygwwheI0Zw52Fop0nSRQ3qG50jXGaKcJUzBEcVdFRBRxV0VEFHFXRUQUcV
# DATA dFRBRxV0VEFHFXRUQUcVdFRBRxV0VEFHFXRUQUcVdFRBRxV0VEFHFXRUQUcVdFRBRxV0VMFnhioYtaL+wL8kVdBvB1E9fI6ogsUV
# DATA 6J2Ygnl4XqduwfNaVQPPa+Xztd+L6v3BGvpeM7Dpe/WMvtfsbMzbrGDGfrXtBX7L8/261255nUbZbwSeX/epvOhq0PLa7QKWr9Xs
# DATA tLvtdVi+XJR5H+ZqfOmFFvLQb5n4NvKAyWrU7LXWPB8EQfZ8rZohE9u7PV+TV6r8agRZfu32fL1hxb9m5feO72+0LeRjvda66Pv9
# DATA pl3efhb/2o7xt+uLlC0/Xt/t8WbLTr4Ne9wx++URlfxm56Lvz+dedYfXXwQSKY1EQyKlL7Mgkb1W2G/5eUikecRAIoNqrdvo5CCR
# DATA QbfeajYySGSv2q/2BwYSWe812+16Bokc+P1me3DtkMgJ+vNyen+ZrXPIEcrj6ArWHQLL1aFtLrYfzGu1RZgzfeRlNJvBtH7NHhaV
# DATA 4XYwFWgX5e17KxT7Tm3l7EaszEVUL3ooLqKUoL5HZcnDXXOt0rSohp6dLeo2T+9qyeeNnrVin3zO0VoAOm7ZoaD2I0g6yin9MI4O
# DATA IHq5mdJo8qFUSO4W069YyKWt5cXOFFNkYg+uVBMxn4JdcopDcBRIR4F0FEhHgXQUSEeBdBRIR4F0FEhHgXQUSEeBfMkokKsQx3F4
# DATA dBumHvXqOGNGSb4lX/VJFmSCQi6+bysKoFW9Sk9TXXgHGyL3/P1XP33l3/+hwsTDu2t1BviZPQk/nMlhA7yRgtk34QQI5/98KeG8
# DATA iRbPx5fG4WQxCFmnX051yXlEas4zOfqGQ1WhIBeiB3QjH/4kcyCloS1HSMyd0XGn793p+3NO3685wuXO4ruz+E9yFn+jHue1ntEX
# DATA RcQpH0TOjnvLsPK60ed8+vIxN6HVKaMdZFRNFAZ8QFZZnXvj8b6iJOoWOmEHSCbop4Mw3Zq5YBQtW428kuQ4nsi6V1WpTvIqkNKb
# DATA xH4b/nUzT9EMynZVuWi8rUBM1O1rJvZBY13kAyvq7VzEq5XG5qib8d6Our6o6tFePzpKIpqqn5MCKyyTAvuaSUFzbfbX7Nz3gy2Z
# DATA v1GhU7cS1GjpIJ5XdU5rxGUeIt2ZSGvWR9xzZh/mTfP1TYZeFePIeneZNXL7BhbZF/l8Ke4onUtXIk8KntFUiSwMvrm7FJRjrl/S
# DATA ugOsX6FDo36EjEBlIGK+NxOzoR9j7sePQUOYJTVOwqUMPFKcPPanWljjaBHSiDOPIpYGV8IWn1MHR+YXjtYrUZA1MdpBwPPFO7Be
# DATA GBWdZe0s63Ms64LR5KxqZ1XnrOrNbKVnSfkq3wpCk19G/OpH4O8ZtSOsYmdaR6wnA5d4yeg3Cbo4GsfpjCVovI8NXYWNd9bNieCZ
# DATA O4mYzFry9J4NjErRDMv4CT2C+lO0qPMExxWxK3MfDf3vxEr6aDhN4p9NjeSNUvAPvTQcgK8TJWQUsQSTKZV0Ns0U0lmiiEWj1Cwi
# DATA CtMlj7zD6TiCKA/PJsjuKwknQ6R4cC+N1jSwxjAhuLNKKbewiqDUwLFVYcOUIWfb9CMd9/cgzJPvALF1Qqn2gAeZdYjGJlpMQjZs
# DATA qF5VvDfiyRR1iJ7RmF1tCEyiB3M2JHlJBRmk+tFpCreV6mGVCSRVYMwvs0Ch64yJtWn7SxuMMJoe6RR+hBPNUm5SrXJzthgLslD/
# DATA iDOxIsNdEAmv0VKp5XOPn96XmpaNG3pTpMi/pqz/OoBUOydCK5Iy9JRxYR6fBQNuG9k7T7cl6kOR85JWES2VZBZG6tmYuzBJo6iC
# DATA ifxsNysPdgBmxmk4N4Jh2XhEeUEVltIoE06lp0RZhl2uI+wv4aqMIzSJXaGXKXzjHJsHFMCcjMO4DxpsxXtryk0Sw59RJoMInDIY
# DATA B+j8Eis2KwQktqzO1X01cemGqrAXloK+WU8xTFJzRQaJpVzQIvtqcpZ/nn/MT7304lRuWlXlKZDqz7K+jIkFUnMzqL2S2X+i9/mG
# DATA PDEKlwodnjdVUuoJr/adAQ+hjOvpx2Ppf672DdimeOcDPXYgTbNo0otHV/sW3sP9tm5BegnN7kGv9n0NAVgMIrNniBoe25ITam35
# DATA d91ajK6NQfviza8cidZNrXaXDHYTqRd+InVR9OyzJSFs9vReB8O0mNlXTjBdo3R8Pr90lCMoiAYwuyHzusJb8LrPlo7y8yghuiNu
# DATA wcttLNdGeCa3KvliJhuVlclxNu0teUdQaM7mNJiFeSEmwNhqZeahPZoC2/qxotqKSVM6L8xKM29CwZOg7W8R0M3VWrJejqPzhaRR
# DATA J8fhTIMcdiqDNSX6YRKxRz2nhp1GaapZhS+R6ZYRrrrh/SjJ4a3+6fQrUKfOvjj9RjGofs+Yqy/P/hvjqv7NO/sbYKZOf7sKt/pH
# DATA 0KoYSAWO1Rdnf+ed/u7s16d/Ov3q7FcU6OOSd/qvdMsf6fsv8N07/daEBmrWZuDVL8C1ov86ptXzQLKlOozn4WygCsYS2CHjnmWI
# DATA IGsr5pGgD9cE5MpV54Q5mbg0Juy04H5poMA8fbk0RR8n+2uFkUc9R8qerq0IqzewgRbtJEJn4QBWtgEqncBN06uKJXJ97CpIQvcL
# DATA 712LrOIqZm58iyvc9cCqaNSbqU2/qKXYJDzth0veR0j1437kgFXnlduVc6reQDPgEphFCc6KsmI9juMNGLAtpy89st2hZaJWQawt
# DATA eHq9H2L5R0nUjyN4o8EooD41SuDtypZTVL8YT8gcWkgOe+NFKv2ZmGFLoXr34lm0QrHapaZutmcKTe9p0at2SYTjVjkr4NJWgMZU
# DATA XWLwfyk8Tzc08F/5uL/TsL/rqH9Tg75UxnzqzSD/tBrLddCn8kn0htFoBuuEDA8gmE3ksgQnw+V8OMaKrCT9QIZaCL3jhMucPwAt
# DATA jWyR1VHqMEEzepcM/PCYxslUZ0ci0ma89QBrssmCtRQp/uPYcIG2s6fU7gh4mCIsUUd8pksGYo79hsFcXByWQcB4Ih4LUjEhymj/
# DATA /Zx5wfsA9SYKhQLil7CAAlBT9A/2VMDO02vki/kU8lA9JnU5wJQDTDnA1PUBps4bR3aay+xu6t6g1X4Zo/1qbHZHknIkKUeSciQp
# DATA R5JyJClHknIkKUeSciQpR5JyJClHknIkKUeSciQpR5JyJClHknIkKUeSciQpR5JyJClHknIkKUeSciSpZ4Yk1azVm0HrkiSpwWDQ
# DATA 6PeeI5JUfuV5J46UnSlB06u12p+X62W/3fb8Rr0cVAP663s+/VPvePQ1n0O9qN2tNVZ5UJ2WF4D6VPP8antc9gP6p66+FkBQlMnV
# DATA XncdCMrvSMCU/pgGbo0+qlnopVqjaRW94iAJlCgProrqYdSIViJab/le0KZkNzy/Foxr7bJfb6hvK/GMut3B2njWVutXteHVG41h
# DATA s+q/79cDr972hw2tF2cxsBr1IFoX5GqNbdYppjX/x536uOoFjTL947fHAb2GiqWNz+WgTV9Wfyi8tN1u1oLelpdeBHUkLUSjjqSx
# DATA WaijbrXlB/086mjA/7NRR/Q1HFRzqKOB3x90/Qx11OpSVoUGddQPe41OI0MdteuNqt+4dtQR7zAps+lhs4RUZPOzTx8joSf/pWZu
# DATA TwZsppHMDLZBfnjkyt68A30o54RrGiecLL2tAoqssFcd8jzCyrY5eii6vyucSFsaQTEA7wLj9ZbHtg/eGyFEVgnavkBPTOjN6SkU
# DATA bgul2lJFm8+fzclxJCFHEnIkIUcSciQhRxJyJCFHEnIkIUcSciQhRxJ66UlCA8UR4qNXlODSye3B9+TScNmX1UPAfsi4KaXmpzRk
# DATA i5KvLs3VZUQ9srqs6UPvIFwmCA1epRw6Yj7QJxRDuXiSBxGp3+9R8PxzuvbndycQRYKxQO/j+5Zr7/t4Og9Hcr6P73o/nA8r7DfY
# DATA G7x68mr66lLdbHOGspMs7qi0OyqdPyptnWtyB6bdgenNUn7PwEFqnEkdZNU8XHohfs/Jm89Z+UTqM0rASISj3pTwM2TzRqPpyfaz
# DATA vuP4AR8/niXT6UCfP4bOuGmoNP5iK8oiidIn0DanETFZIilzyhKkTx+3vOulixk61aivWnScGvIRWTYKbJTQgIfaCTm9UTzHIs6U
# DATA Jg8pK2ELyKSXLMbdQ2jDxBM+j52aQ9UDOHuP+fzuJ3Dh5hRMEtZ0FwXttDed8hO9xQwy23KueZuC9puwIZKl7KPzeIjKkjaAyDpU
# DATA ABEkl+okivqp7s4kvek8EXOZynE4HfX5rCtiTomlOTDLgaNUBvjtiKI8WrJQuMk2U3airMMy6TiVrlXROQ2YyI2mcySdLnWnJyMv
# DATA HKVTPhi8VSL8Hare3HTk2Da9NUqswmPB5i5bm5xd+uY41afoT1AX0T2zuM8I53vRj1c8VlTPevIeNqREkEePR3wyF2fj04r3Jqs1
# DATA c931NKAG1YEij1CR2rCPjUAcljmGqFT9w/l5ou6ccxznExpIjK4gtqPi/LuHozR4GTWdcMyvo4GOS0dJwvcWcylcbKuZqdPAohNv
# DATA znvjyihWFC5Ui59Bpp7hOKlRNL8v4Yl/hUMk03BkZ0lsznOHyfhyuuZviBA1so4a/4WFzdEIr1rZ/CNkPgpvAOe09E7XIGiesS1F
# DATA 8AhFwYaol+kRXIOmuVFmZKNmotoeulmMedcgcX6Xu31jKyk1iZtTAn9xDnJngbgZhZtR5GcUxSrlphVuWrHz9GHj9OP6phX3kBUZ
# DATA Dkeio6cUz7w24E0gSsWRRpfZ8+XtHZ2HxdQPmA7LXMjoHNXLAEmrm7GemWuPbvmB/uLtffe8yNoPmgjnLmYUz/a6ONcbVpQ7uxJU
# DATA 2d/IhJLRfIdYqtszxKv6njOpVqJmZ2YtT0jdEjVxetLPOa/kDpHUD5pYmguZXVtpnRfRYFtEN4JQZf6K0cpqac8vDVWaWpzmxY6M
# DATA Zuk71LdQ6/COzFy85DXb3/VMvfXGZFKnXq2u7jmBf5pm+TSRjo4SdJT8lEZmYfot3Cy+kbsj/qp02GRmaiCnMavVxj3T1eGN0QNZ
# DATA M9FTBiyDYVKPsApSZizPZfVlWsA2FVaZPC2rEJj0Z9MSiZ06fRBpFbQdKKcvju3t6DvO9t7uzXeG9gtpaF+UsvOUhVB5B3C2QXbV
# DATA ALUhNCw6GGoPttELlSRsptA8VfnU50JWkP97xUyjgtDrVRONVqRy1/KMdhCvtfZRZxK2+BZBuHIaDkqGoMNW1iIdKgOrUE+xU1xK
# DATA Vu0Wf21Yu/NOEmPdBrsU2YtIl8Cojx/AhmHvv5znYtphnDd3aAKJWWC0btlFqWqKkKnok6qDDLyFS5k8eQOGpqWWR9VYLSa6drzv
# DATA Yc0KMSf7rhBzkd01iyoUO16/MG1CNEb1soxikOI4GbZnW6tFLJ/KS084i7glwmj2O8aWj7VNpkz/5fjew0qQWqDT0+coL44a5hf2
# DATA eMlkZFb9KI4KPokVCCyCbY4ovWxdvr402p0WOYgMtx44PBY76O9Pvzr9w+m3Zz8/fQzoz+nvz37NUB/Qg37ODJ8v6DfQhX6zCg9a
# DATA efj0m7NfAzf089M/nX1x+uXp7+jHXzGD6OuSR5++Ov26TE88RtAe3/Mt3UPvELTQRpgQhY63fElvoBsdUOjZt6h/BP0yXifm3kTR
# DATA wpYlWRDEJelo1e7UJDoCf1nLOcvCv6qvZnBPWLQ5R5mm3ngrQ+jNYSiqBpZkuOMIWda16hJumiS0rlyujybEGwKG05m58RN1YT1T
# DATA aBBn3fQ78dx4gq+YJiRQY7YXxFdkEX1edo7QLiV25TShu56A1wECL88X3ciUvHjwY+yhHXuyE7zivT+lGjAxIEQqxGPovUPSA2sE
# DATA rOEBsyxUm11CfB7Jpo8E7sMx8xjFWcfGl8AaIRJbhAdtr5KbjZg17expoYO2J8FBg9xIf5GRXnOCLjnAvxyus5sa3K9lbN9paL/Y
# DATA yH79A7tUy9UcyDa63lxruQ5QUJYyiGhRAOlqnOfwuGGzpt78p+O7MGnnQ06ME9EFCAJMzL8z3wRLYExbUVtC+S3jcEKpS026JbUm
# DATA eMEMjWfUhU3mO2GDYF/NcZAf+UAhDRLq7bJBP5blfr2whWBYTI4hRoYAlESSVQaJvBSgcska6afA/EwHgi7Gi6gievfmSHbMHo94
# DATA 4FGrui80lBPqKLBnEG2QNxgkyDvtEHX0IEcPcvSga6QH7Tam7Ag1P9/mvWHj/TK2+5Oa7o4d5NhBjh3k2EGOHeTYQY4d5NhBjh3k
# DATA 2EGOHeTYQY4d5NhBjh3k2EGOHeTYQY4d5NhBjh3k2EGOHeTYQY4d5NhBjh3k2EHPDDsoqg6qg+CS7CC/Xes1qs8RO2h13XknftCR
# DATA STLvIsyzZvqNqD+obmLN3HmtFyew/wXsE0hCFNinxSINLG/g+4owlLu9Wa2fc7vF+aGwPbrHo9/Kfof+VunfTuMHdH3kd6p0rekF
# DATA fp2uNcutTjmoB8N65/0AwKJWe9iqj/1ao1xvDJvrYlIPNkVcAYxuHeUqUD3wERl6w7jse9VjQfRsycZo0O001yOSqivVk+LcCKrD
# DATA Zr36PlJd7zSO69VxvVov16v0qYgg6oStbnNd0MHFaUBS5zUNSJqPRQOiZPRatTwNyG/V2vWOTQMKqvV2o5+jAQXtRq0ZZjSg7qBf
# DATA 7/cNDahRa3XbUUYDGgx6g3bvumlAyihZ7/jQaS3YWmokwsa18nYrxKObMexk9xbBP2aitG5SpN1omOuW6pU6838C5v+srkc185HS
# DATA xo3VTYvtwgmhHA+T8hGmxuBZVPvRUclae7c/e0Fn9qD0nVq10Wp22e23X9ocUueCQekop7Ood1EqkbZ54T1cMamsFbnNi+NqKVx8
# DATA wuWUfhhHB/0wub+ZPZTlcMmO+mabo2D2Sh1i28mRhBxJyJGEHEnIkYQcSciRhBxJyJGEHEnIkYQcSeilJQkp0s/H1rGu7Dx3/hxX
# DATA EcMj3CA55U15pOlC2BGAZgQ6T29cYZjPm9MxC6CvHPLm421YShK1qhAHVaYTdXxNC9LmD4pJG5WJnD5p4c44uzPOuaM27qizO+p8
# DATA yaPOG8UHr+cI9Dsxa13wWVp2QRZPz+qj0M+a3MZN6HGrwQVVh+qrkgxHKvd64/Mkms2zpsPKrhiR5vZabe6GLdLs+9W8THNji9Q1
# DATA D36QdFG9F194TWxZo6Is92QC1/qh16bcmdoS0k1e7vmI+j6FF+J68tqtqRIJXPNEk7OLxhbvljdPovusFXnuYw1+kW0GjGHQsHxy
# DATA /tlbkpodhKrf1vUTVdZDlX1+Varfj8J0AdFoHKzthUkmUH1vLpJ81JNMp3O5QY41Q9YnPILYM/xRJzRmVbwf8eA2io6p0qADRKc6
# DATA VmFzM1ZwmmlihIeSKZmTFe8jXgAQ00geYL1FJexHw8kSBU0FEc9z8tWAaeWO7cs5Ui9Z4Iw3jlyHOGAPDUcznkM/kCw2qrNc+CnN
# DATA zhbpLBL9Q1bMDieLAQbiBHMpCRBcpH48GODKost66jHGaQqMsTvrbD0lQkBJmO8scP2inPN18tbOfLXMV2evvhT26kW1rZ+yZA+v
# DATA a2cLsNu1re/SaMRGIxuQbMemmRQFcxTSLRrXNy3281zoXVyHrPVqvb5yaeu1mk6XlbfOFv21OSYWhbJ9IpBFuc5lotZs/izJpBGg
# DATA Ji8F0esq3huiG0SzJBGricIJTJRPICIkci8pBjfGjArBkasbzCiyumIt/Ew23JRsHjLq7tMbNDHkYhXnh1qIxag6GXf4y6V4kssZ
# DATA Zww5Y6jQpzpvnvPm5fvOjVbUUxY0ZB4wwMXT0Uh09ovAbtVOwjST8Kt47winm62kdfJ8OS2/WTLtRX3QuEWKbpp8vojEl/MkfO67
# DATA sYE6GxrvnEZQzQQcx3NBTctI6rGWC8dgwY38KFwc0aj5EQ3DmhZY4gDELJHlHoV3QIcRDgZwirGrJHN5mnH63QnG+7nwaxeKFhGN
# DATA u1EfImj9qJvQiCxUZB5CWQQQO5S2oqxl9M/kGQUHHFJVgB+UNQWVaZBq6wLKcfDXJOIsVeLTZAP0R1E3TCree7CfEE2qpJS5oQKB
# DATA 9UN0MEAidEcivDZkYbx1Qob8MbVUC8Ulm4J6/TkVfDyAzts4wtpf3NsKIx+yqjVXnskcHhz2IpskfwIox3Qw8I5oyNJJlH2S3mhB
# DATA mdoLodjI9Rh49fAkXIpjSsdTlWGq3TqcfTwOUDAq5pQvqShww7/EKtyHStYQUpgJnyxQFddU5xxYY476w7wRr0sRiDZ6nVWqeaSR
# DATA sQUy4cwHz4SqIThlWhaZMVNKfAwyCcs/xSP6uaT9UJyADLbTC5NkycqNdynPQvbbqYCEMC/wOM3xOQ5Zki/LpA+imFMlfmKlfgmX
# DATA 3NF02rfc7fLWKTU0Gg0H0tbyRXg52Dfa8pJVH6mPef3CsG/E7aph32KXx9LAlX5hPAE4PupfA/T7DTDvlVyo2jpyDYzvTwoqpNfy
# DATA JoZ7v4emIX0MjWuyLScVYs7Vvo1PAX1iKIlYIZqFceLdh7c4XE3ddRLFX4ypjgWXmYZJ/wi+dRsv8z8VRuZbhrqADvOVd/r49J/P
# DATA vjj79SpP5p/ovt+f/laQL3wXk19Ahfn29I/08UtmyTwueYYv8/j0D6dfAlfzGD+V9VOPPfr6pQ6KbqMX/uLslwouQ/E4+xuPGTO/
# DATA BZsGFBoHlXkOMI0Tzexa8cXNoikQ0GrknovA9Jt6viZ+jyPeto1BTkHDWLuX5YUzcpcZ+Ch6eihcTPpbKTN3+ZbszY4xk5vNmZ7h
# DATA pikzq+VyfYwZTqC56/sQEqe8Hg2K9/Wh/WyAXtjvO0/C5VWiZagNpGRjJyJgTjMNWGM8E0NBOLjM9qK6cqqM6YT6MZnxfGJPTB0y
# DATA X/EURO7jBx7XC+8j3h4gbtsj7I9ct6lc2IfQaNdK3yizSTRnTXPs/aAxPF1hyGyreZvtlJU29LT4Mdui7+gxbkh/oiFd42QuNZK/
# DATA HD7ZmxvFr2EQ32kM33EIv+4RXOpiMdnZtsmn2GKuAylTTGhGljGaE1nMKTejUCFm4H5juQF4uiZUpKms1iIZhp8hwyrQE8dxwrgY
# DATA FJbGylDKwxQXcWTcEIWxGioD6wUgMktYW+zblRCPZJsZpgn0sTsSj9tREvF5AMl2vdVN+dZp9IcUAn8/l0dyiPGfsySxbIY8ZiRK
# DATA HCzGwWIcLOYaYTHnjBm7IeHPtWxv1Dy/FKf6iYxzx4dxfBjHh3F8GMeHcXwYx4dxfBjHh3F8GMeHcXwYx4dxfBjHh3F8GMeHcXwY
# DATA x4dxfBjHh3F8GMeHcXwYx4dxfBjHh3F8mGeGD9Ns1bv16iX5MIPBIOgPniM+THHNeSc6jJ0ttarnN1rDWqt2HHTqP6Dv+Rzptlqt
# DATA en81OxuB57erlKGt46De/AF9zz9HdbPdVVwWLkspKym4pXBYgpyuRL2TL+N6vRCRbtRpFQMMgtplA+xXO0GruRJgO7jaGNbq/tXG
# DATA sC5V5+piaBcKleUV5KFVKBcMcEMpW4VyJTG0C+VKYmgXypXE0C6UmgR+dS3lggGe31KuJIZ2oVxJDO1CuZIY5gqlUb/alnLBAM9v
# DATA KVcSw1yhXEUMc4VyFTFsBFZb7uRL2a8VQlQXEpX7xcG/GdUKKK5mpx7W18LS1kHHGo2aBR2T8BODBLOMFB3qCj8taDxZAI12xwqg
# DATA 0bl4ALkkdJpPmITdArgIz0xsNM0zE3PP4pmF9Wa9FuV5ZgP+n80zo6+daJDjmUXtftjtZzyzVrfZbDQNz6zf7PlhO+OZtXv1MLh2
# DATA npnyeqgNDWYmJM54siXZQWF5L/QitZmftXmlcs2ifz7kIsfs+xEZsXFYkpgU9qKsCc52RPIiTz50te57fjTM9GX9Ljl9O02Oj6Ld
# DATA looauyxOW6EWV51tn4muI3m3cyAT+ZXVQ79mLRKre/0g74XR1ZX3WA7D/vSEF2Kw4lb1dJ2z8rbDDgueFZvZ3Ib9dHoSq3K7upmB
# DATA ZufpOR4NK7cKdZIny4EDoTkQmgOhORCaA6E5EJoDoTkQmgOhORCaA6E5ENrLDUJ7qGp3TAV3W6HM8JkSXeIkqYs4uoeMkNtFdfM2
# DATA dWxUZ/ZQteLb1cP4NX7iMH711f2HuMi3HcaDvZN4QtYV2WHL2Xz6Ooz4jwDFGP+Yw9l/qFvQ7DaD1hgEslcPOvVOsxV0mrc4Svvf
# DATA 4z8qCt3bsAF/RLP3WiAdr79/2J8+lHcUX7HX3T98xLKZe92fVD+7c5vetX8okm+48F0O+lX/8FFExrrSgrPiIvw3DnBPxWOf7lbq
# DATA o7MFjXqq23sk0UPluK1+/uk0nuxxb0U5CD4cGsOr6kdZoN3bC0tdKo7w1W6JrMfMklepHcW3N1qzoxgFM4rtCnlbmgeVG71J0kYz
# DATA R7yWbXyZEeAAOdr9DFsJJv29Ubx/KHmU/51XpWnirrriO351P38DhmAVnzdxb0VOT1Nle6SRdebop1NWccoqq8oq5jCwU1dx6ioX
# DATA VFfZKIp9DaorH0GOSyuAjKas98GaXUZ45ekKed0EnY5NAboqniBvOuDEnIOlUw9lPZL6nlOTXSHS+RaQrmnj6PwtMDo2X1D18QHz
# DATA DxRFAUan7slgdPqhFUZcU4J6ICbSZpYcj0lvw7t+3p2+qAGTBXrejayw+/FJNKJO9Jx7g6q6d0ImcOHe3dF1XL3RyrlEn1tq3V9q
# DATA RoOMRylZD1HfSO0ZeR0ysowsjpjvRakdJsntJtvDIjZeOl0kYPkOBKcC/W2xGqHhkPHpxGtBRuJEyfhQEpeeOnRvxGLonStqMcPa
# DATA HVv/h9JUo4IZ6UJhi8zOTWujriqB0U60uRdBMSQbS5zR6YzOVaMzsy6c1emszvRce/Kpaf3dY9QQR5Jd3ECOovobo9MAycZxL5la
# DATA EngLtlCV/l1IrWvSA91iVfvODIpZi1KDoYaUsJRcbzoeR0kv1mMgW65JhJUWbFzYWfuPUza7c0+8Vd0lfGYRdplgGDUAJWH/0mCK
# DATA vRRr9LfUebdVE1W5Z1ET+ZMyTpXNoX/MDCBzhQ8+A50WcTgqfrLcIIKDOvJrbU/j8wUnSH3OW57WHaajtJ9aMezgNEVbAGtK7ou3
# DATA 2YHaOH+LDbhNd/WmIG5Qcznmm9/Mvm5+hisR7v4QH7ZYlzIwawtPXKi2SYJBYot5lyth7PmQBq2OdmZIB+qUDLuDPdayuqPy0s6L
# DATA Ag6Id8OYdi7OYK5NyYJvD/7ji/+7aVJRjLbKWWWKKalKqiDJfCnGGNl3PDKByaMtSR6EaNpXht3V5/mid7ffhzQePS0soB4aG9V+
# DATA nigyPxnsFTzI5p+MjkxE0cRk2Kb0lor3RjjJqICTvkxK5ad3QITBS2pVGmQNJUgfO7lUvhZqzyWyt745e3N1UXIZ9rLY8JSQeTjS
# DATA +XyXeTI0SMxKkmt6Ys25FmITwDweRzaUbTZa8OyZ5pcLseiZgKQ8+t7deIy8GpC1lg4Bq2LTG5f8AF9n05RN9Ir3NuCLeE0/TnuL
# DATA FAXEIcmi5FXksmlvF83fzXmrWq7OVfT41PXO8UHn6VvY2xN6tX//hxpYSX3KEyweTMAzPwE+iOrWgvKOykKm+KnnU4F24LSQ9Zde
# DATA RHOQivchddk09b4rFVuqLwhQzEni84oe3BuH3hv2HThDKO4SnkmrTV4V7wf0NeKKTOV/ZRX50lm8vYfIZfMnNNDSJIOCSHQeG3N2
# DATA QA2/LHpOGQsM2oFUv1CZZpKHsuKTSl8gd6OSwk8TKvQ4JoTy4AfQLsXJwJR1S0MTSDjRUKqSvIx+wxKKxI0z/SgWyVPwyI7jKbUQ
# DATA 9XAoPc+z0Xk0L9R5/JdFzCufevDWhSAZTPWXxjhUbK6AbANpw0imQ8h2Lx3FM8pPbhzctwB0xtObLuubao8gFFQxqosSK3dN3lE0
# DATA l6LjLMRCYjodR7hwtIi448DT8UQmKtQvza+k+7j+we9NHpfARIpN1Tbdorg15idT6ZAla9Ebp4LQFKHkKE5odDtBKLoes4xtbBR+
# DATA abqOpp+olk+2IKs6453UNeG0IvXWx2pyR2HjifEUC7k8d0BPwdgJ6V5gsxYzN2+uyLKxba6YK5JZd6iBqQVeLSQs47eYipb5Ss1t
# DATA yA1PCqVyHuvpRXC5ZLMt53JxLpc1BAXnZXnxvSwbHSjPFFEhd1RgdaQc2awFbxTPccSZlVAYiQmKpRpN2AWTPcjnSThjnzaC4VnW
# DATA Kj+Pn2Qd/JBVST76cuc16kiL7U0ffc8dr2vLWT7rXL5cCEfSHRZxEitH0qX99qaoHfK25aSno6JUHjO/my1mz+WxBsxhPcdfOD1q
# DATA JWYY3LnHNrmpIoAgh5OlWbX6wfQEOOSlqjuve3xhAe8UWVWve2/S/RF1pjCGYIRklvDrmITFY65wk/REZg9zbLTzeOmY9fdjRXTV
# DATA bCrAaEOyzcDHhXYZGV7d6YNohReVry3vxAzMZAckZceiN6dESrG/DEtONudyyjxum3L5j4yl/BcgJ89+44FIefq7069Pv1wlXBbu
# DATA /FMGvMT9Je/s53TtMf3329OvvbNfnf3i9Cs8gXsf4/Y/CAKTbv/29Hdn/x3wSo8+fEG3/VFudRzL58Bk81L2+yfqAKLp65Fonpxz
# DATA T1DxZLe8ly5kwiob8plbKw9yA8aYwYMJewQmMo0aYMLKDQ5+MiwtDHnz/BaK5RsiAyaoDIewzJtw0uhvGmBZKJLro1fCDji2untV
# DATA 8ZiCLj8Vn1BV0DzxkaqSqIITeMSuFGjJuyWGYcr+GqB/lKNcWTAOarlrCV453vIu7NIjsVUMO7rE3WYfDjYNCDJ9lhjab8WDQdzD
# DATA hnxsW5YdN5FmgOtbJxGFQT8n4u5fIVruVAc3myX51vW0uJY7JcIBLt1Y/wRjvcZbXnyIf0k8NDc0vF/16L7T4H7hsf3Ghnaplrls
# DATA yDCXT63dXAfkMpdGTMnDfMKwrVQSgGDHs7kMhbMEXQ84dcOwG/PC3zzVpUZPHB1hgeU+VYNU5vFUj9UyN6bbMjKbEXgUU4XE8pcQ
# DATA /lIo/iW7Ii6RjYYJiGkDxX9EXT3OsGENRKEddex52+sKVlLVpHLOWJAFIY4lS6QgFOQhMgArn2l5FiVltuqoBBZj7mUPLTMBNyLK
# DATA ZTLYNpoNjoHpGJiOgXktDMydB5idZjIXsIdvzrS/jGV/RYa9g2M6OKaDYzo4poNjOjimg2M6OKaDYzo4poNjOjimg2M6OKaDYzo4
# DATA poNjOjimg2M6OKaDYzo4poNjOjimg2M6OKaDYzo45jMDxwyatYiZW5eEY3aiznMEx8ytPO9ExrRQb34joyzW8lSxViHDa/K75Hge
# DATA WVZvN6utNRkO7GYzGNbr43K97vntoaDOLPBYkUaWgcdqK9C3qhXXAlJtJa7V5qa4drvNdiNciWsQUFzbzauKa8eKa6u9Na4KZrc2
# DATA rvVum3/Nx7XmV72A6u/VxLXWvpI60Oq1m6G/Etd69SrrQL11JXWg3wr7zdX6Wu9cZR1oNK+kDrSa7W6ruxLXRvvJ64AVHIVWb7aG
# DATA zVr12G/+oF3A41KH2mtcDmJHfamG2Em3bEHs6k3qNto7QOz6g0YeYleP6v1qBrFrtJqNVsNA7HrtXtTtZRC7WqfRbgXXDrHDHqqy
# DATA rG7o0bVu8essWl2bbc7s/otx6YpO11q21NoUpyuHzOdUdvOlNrf5UvWcMAt0dVVG+Zr1NAMTBTXl6jRW6HDwqWHBSf5T498NFy6e
# DATA UJ3y2kKGk8pQz9PpVK1ZR9m7HDFOVgzUIu7aIjCuvaK/YCNsziqBLbbpao1xfDnHl3N8OceXc3w5x5dzfDnHl3N8OceXc3w5x5dz
# DATA fDnDl2P1RoWSY58nJfp78pUP79HXW/pXAc2xsfnpK2+r4399cxISh/WYZMZMtl4Uj/Y4dCariX5mWvmU/je5O8dtEqz6QQHY1DeG
# DATA w+hw+zTh9vgEz5rAbxVD4WCsR1MeEQzuzOkguoP2mw/auwP2L/AB+4uqHz4zB+8zx9Z2NUQWeePTrBMaociygMDykL5v00J8uuf0
# DATA n7MTq+ep72SOyuvQRiyoEFyxMGJRx+EcVcS7CtDDYgiUq9SGUg7MSAt9uIA3hncweEcLQMG6EbPBQkv1G7oHNFnHOO29Q1enELnX
# DATA 6ociE8WIBqWuQPV2qgWc5UQ5V3Ul3oDs5zPlOIfelQqBp1HnogczmVYolemi6uFWJaVCk4P32oZfsOr2vSmNdEN1Wl02v2rx7Q9C
# DATA yC0amf4kOgkTHKhXgqIn4UiO5oeqgnojJIQ5CexAj8NEhCkk8vnz0POQRVJ/uJgjSeYQdFGjfDWOOpcNtWEiJcEUG+4gsAnDw5d+
# DATA FBop9TBllQYlrBUynoZPq8fzLdF7F9SbC0QOvYiJmCWkoSsSBDBTKvwwUQCD6ShVPEZD0+FgkvveCXohji9O22+J5IfymjWZ+BKd
# DATA WLdDcTays5GLNnKhVjlZKidLdRnreKM1fm1yVd+PuQ2wkRAqoSetYEM5dt/SrrphTcSbgAOLc4chOLAekwg5B5XK7Xhg/ZjpncyF
# DATA jHBbr56HCK5VxZDdgRIsXicge42DiS+xSwgvPyfC+nkTYXMhi3BjfYQljirKfjHK1c1xZteYXXVRtfb4xbfEM7V/bjbnKcz6exbn
# DATA YG2cG5eNsnaY0Q3vr/e5nRPjLAATaeuSlddro23FWlUfHelGLs4bgchvLOJR3xrR0Fs8v1zk92UYltE9nPHRG17A1nMpA07m3otP
# DATA iSh1KEn+kB6KwOO66w2iE3Zps+N4bjyq0MFaIyR/lLBQnRn/J9GxZl4ZCbAfqX5dd4UAroXAomP/LBvkFe+/kqXQ53kP9YxWN0tm
# DATA fx87g0R1TTMyxZUtHSk3FkqRvJlND0zpaJohHLh4vmnK9gIb4fbo6oxwZ4SvOKpXrC1nhzs7fJtZ/ezIxqrBTjcD9oGhLdgq8MDt
# DATA 0FhlWuFxNtQpidJSpmLKQ40ROIVeJ/ZWYdRB4DOR7MTwqpyIaHMDAaKki1gwM3IYZJPm6qXpydlLuWFDAr+LSqFnETQ69x0/eRd+
# DATA 8oR9qHhCvKmb7xR3skwh8GkLOVm7FS3nHyi2zz5BOcuNC2IkP96MkNT5KhDJuznPPVzaVGUApU0iFFMBmJpER5Rjxj/LflhBYtF/
# DATA Bpg7K/VZqpEp30i3TeYxTZhlBYLnyhXvzTBJlhBlnU7y7vEkZGYjW63zZKm8xCzKij2QiUQMPvPpRPvJ1eTBbqTZ6o9uItnqktkD
# DATA KaP8luSb/NUqinSBN/tywwzBODUzkSdihWZV+YLF/PbmYtaNQhWzcfpnSzKy14J7DF3Q76GLhZETCpM1IYtdr3KkFrJetABEKZqX
# DATA XiTwdDQ9GS1FEjphZWN0rhiLzFIPlTlv4EMHOTS94hMV4fak3Vgh5nqZC5bjR1tgxll/pVusoEeURHISgcVKQ86kr8TAuSQ1CSxr
# DATA p/04pFngmA3UQTRf0ni6QB7HynkV6pascGNmMs+LLjS6Zny01Czh0OD7ADNS9rmxBwwLhLEA1564bW5L6I2V66X74Hs798FUYed0
# DATA i9B1I2/C7O30/nKl/9VsGylWWDUiNM1GxjAax+mMta+997jHDNlLMAqTI8hKQ5lxkmpO/ck0kf5V2op0roMQiGS4Ba6kXa5P1bPf
# DATA rf5g525VjV1kX0FeH0kN1UDVDzXB2jRJWfdGdznVxqLYofC28Ok4iOOgKBXfOj6awNUjE1FtYcKxwtLgMDqTWcJ69dTrSjFzPK6i
# DATA 7e2QsOeia33rQl2rlnWHYdJPwhM0EN6dMIoH1kK1cq7pO5T1EIXYFkqZA9l7sXdsewYzGi4sbfL0FvOKxy4/s5attgf0knCGPOcj
# DATA oXo/hfaQPVm5bk3hpUr0ZgHeT+ShffF9ihkCsxfRaB/30jwC86uzL06/PP3j6eOzX9Hnn4NnCWzlH+nPz8GxPPtCX1yHxfz29A/0
# DATA /69Ovz77W8Zdnv01QzH/KEhMDvp3dOVXzM/8msmZ3tkvz/4GAM2zXzIdk8I+/cPZ31EQv6S/v6F3Ugi46ef0w+/pZ7rnn+klj0+/
# DATA Ofu1w2Q+F45SbEtDd6W6RVXzOOj0QHxRPIR1aXpQ4u9H2OwOL2oPyDoFajkO2XMVmimC8bmGHrxwvWHFe/vBbATzhTpTFBZirQya
# DATA TB14Kz/zzRGNX9ISET9H0LR9qLrPuGmC5kqhXB9DkyuluQtbC3lNXXkAV4ibVLXjqbn9Hn/1INq1GEEk7CoBmnEqUYH3UHY2Rjjz
# DATA G4IftIzmjp65S9ldAzmTV0l5tTweY6qL0EwFUN3TPOIjaj3UYz7W770fhelCLd9Sji0AhWK6AkqO+krje06ZM+TN41GkXNYJ+8vJ
# DATA QOovRqs4zd2q5GZLp9jWnhZRc7d0OKSmswuuwy7QrM3LmAMvxXLqjZkCV28J7GQIXMgOuDkzQOplIRds3Oaz1qaug8NZSD4nGm5q
# DATA ZheayBThm1qhOMucYzgxRorHaR+k4dzipWej/JcB+PTbkBniy9H4yvR+NO/B770rjjMb8S2LgSKXZsP/WOyEPvblQTUKCjUUX09C
# DATA 5JM1OXuAF74pbtN+Wfnx0c7TlPeRebyHS2wR7VSkUQnJFX+UonXyRgl2W4VmGc2hNx1606E3rwW9udNYs9MU6CJG801OAS4zA7iq
# DATA CYBDbzr0pkNvOvSmQ2869KZDbzr0pkNvOvSmQ2869KZDbzr0pkNvOvSmQ2869KZDbzr0pkNvOvSmQ2869KZDbzr0pkNvOvTmM4Pe
# DATA rDXq/WZwWfRmc9AatJ8j9GZh8Xkn+CaFHtOw6PVEZqzDedlbCt2wk2VsUBcdKv4laOb5hZ3+IGqv5jKYgEFt6AeNz8ttr+F7ge/5
# DATA 1Q7/qTXK7bpH9nG5Uys3yq1O2Q+aXtAptwLPb9GXWr4wmu12oxPJO/JxDupBFmd6XxbnZpBFWciiVsVo1JrRKsqy1fH8RmvYbo/K
# DATA fpWi1/q8Q5Ft1soB/dBsl32/XW6VG42yX+8Uaosf9SK/wDzsNsNBGKxjHtbXJaUuse+pGLcsCGPdSkq+jvfbvV53DZHRb3u1oP15
# DATA u1muU0pqHa9KaWp7flD9vExlUatTCn2vgFYMo1a9uTZujXYrixsFbGVzx6oZ1Twt0q/36s1LkBq56WlSo7Rii9RIcel1diE15q6A
# DATA 1BhE7ahvkRrDZr/Vz0iNrX7QDy1So9/otWvXTmrE3vbyNpOGBlzLxyW2sXlIWzI2lBCpHPiFGXG9/V0P/5Kp4bG5kQWhx1triVF+
# DATA ZXNyR69/YMVv7VyCQ4SgsO3zr+JunoNo0/TQMsBzrlBV7hcDK4r7K4NCFvKkQXlC/9bk39xqVb1hsJGtxnfXEh7FWKQ0y5wvWy61
# DATA FrDWIxw3ohrPrQzanlxfCyRTArv4dg6nUDQ8iy1MhhwH0nEgHQfScSAdB9JxIB0H0nEgHQfScSAdB9JxIB0HchCicd/2y8JTlE3H
# DATA gD+SNaORj/f0efeTSPkzGfe4p3CRuIAnJChU1Xew0W/PZyRjbyzsx1wgaq5qhSJXzg9GRGQhnqyO08tRe28WR71In0bEGTn4D7so
# DATA jzwHMjt5406Hu9PhO58OLx7RcgfF3UHx7brbz8wB8nvxA2lCJRqfJkss+cdyyNIG35gjj5ZoKprMSA514tn7q6eecRSUe151dnqA
# DATA UORkZhqOogvKZxtVS3E9chOnm6djuEbtc95OOXsX5WzeUcJVER8234f+Erf9mP5u0cymQXEu+MMP5ePzoJdt8uCCIpFvbBaJVLkp
# DATA ApFv4BTnAMe6MShlepDYLOOR5U5VBefBcTofXFaa8iwh4DmKB3KCeTpnCkTKQxNcUAjGG0RUj0YwiGjCMpWDx5wSTUR5Eu3My2bJ
# DATA mztmydtaE5TGZJ0hb4Qj6AqwVi9HlxoTXzBnrmUJh2VFvQG8y/Q0cooXSHheB+YcDc34Q02QrL9YTuYjsMlVZIxuBxfMlx9vzhdp
# DATA UaqmLPpsmWR1ZBImNCf1JjSn9dDPMBgU0q1YkIDMQAb/gUXDVSqaCKEMggQpc0To8wz9/fFSGzdPsY785x3ryIfTBWtY/HRxlOWH
# DATA VpueafXp6XiATSPANFAnMMP0Cg2CaUYKY9QnU4MGsx5l3Gg4XeDEW8X7GBMC1lZgpQSx645G4c+MUMcTqs9mXeEF8+fDLdqzulOV
# DATA HKL5tTfTlySHPkymx6gDlGaa3RxFBh3Lm+So0oSLHlQ47k68xQTJ1T0MBIIZiAos0wjK+5CK5sXlp9huPtqx3XClVsotFrKWFRnG
# DATA 0wXUxxdQqhiJ8ZDwGVn4+0HF6vd1zwKl5Vi6UjbLbCHeUKoL9dfF/LhZKduXRaEhM7PdJNxNwneehLsZ9ws+4944mX6mJdt4H4vZ
# DATA 0SJUVt7Vcuc1atDFEtb7L5Fcs62uLVsprc2hciEc8bei/NnKvkipML0pdg7Jy5aTno6JOml854cr2yr1JH9VXc56jL9wanLj+yhH
# DATA 9gJ8glkvrDjWp+pJE3jtX8ge4qPTPNw8o7p1z5Oc047Ctp7ZUiXVN2c4mA1UWwy1//iHv9dmBL9yGIiUnViQ3jwajXjqokATouj1
# DATA fdifqXckVlY4Z1pEHypsNGMZLsZdXVyhlwyX8+FYWbNssPLc4CiWn8XyYzEyTJshamZpfnm85xEiXUoauUS5lUSZ4JxRA9Qr0IIZ
# DATA ytAVJ2GyoqmbL1CGGhnDkYlVL6GslhWMs9qc1baz1bZS39zaiVs7uYTFttE4vE7xXQY0DZSOPou5I695IT6nwfv0BeG3GQI45+fZ
# DATA ay0rSydiK7Jt2c9dy61pyFI/XX6H+l8++81XvL3e+DzQvX7UdGfmgllhkAMiRWS8nwfd28j4asXfvP6iNhTYkZVLu8TWPGyim10x
# DATA 8e1cZXTVxgv6/X2t/zufznNVYu+750XbBGKinV05J5urVrxrW6OtzFezYCa7UnmVS6p8xFs8TFNILUQUatid1+RMsIqz2p5sO9Wy
# DATA S9L/xIKqmtHYrYzYWxLEE8KfxLZilFbWBdiq1D9Kzf4SND5j3L4vzlSj1MzI4ZNhPIqyfiKGWu0ce3USlrw1Kx3UmqNMvJnlgdUK
# DATA J0xc2bgiW9/I1C1UAb3TyusrVJ/pDbR2MLpUq++hVC3GdD+2B2fhsJ50L5xAO3hGCYhxTjFMZrzQy55joMjhrjwZRmLAZx0XUgah
# DATA ae7XeGGLjI6Kp2B2SKERmk4XM+p6lH5wXlz6Fuf7y2I9WxAunqPzHMLmcP0DM7i+OvuF8K5Azvr29J8VmgtwLrC4vlwlcP0T3fYY
# DATA gC5Ba53+qxUOfWLA1h/oHg3Z+ubs16f/Zihdp1/SjY/5Xb87++9M6MJJB+/0t6dfnf4rVZpw5IBbz4X9z8a9tXUDqMBkCrzrGP0E
# DATA 1zdjxzCpNYU8OXVJrN5HPeNEVL9PWDdcli607HZJcUOP0NiHYRf9lMzWRQ2b6wzEzrsRZgjbYFuf0F0mQg61lTP9s57hpmlbhVK5
# DATA PtaW0L4N/4m3ZFtvte78aUrFrW/MV7CrRGyFArbScAW1QCiJcXitc4rrytFaH4ZkdOJninWjWqpWqzxqUAZQF1XxPqQBxFg9TLDg
# DATA SdcwnGEtWO/8n4fdQ0RScNSpgVCguKIHNBDgbEGRoXVuddtspuQbz9OCZ52bAMfNcsP7VQ/vmpl18VH95XDm3eCIftUD+k7j+c7D
# DATA +Y2M5lIbc0m3fXTPUhu6DkZWLuGM+EkVs91OJk26w1QtmvWxaNaFZR5iJ3GJEhoD6UONJqYkjGKwpCZ9/dpBGI/gr+yFYBUxWyif
# DATA LIy2ocnoMQ1weoE5nqQzJAkuUmohu9KyspBZMyCV91H8mdLEW9GHVOfgXqGLfKacT5uzf2OCFT6ewy6YEDULxQE77TMyS8yC1JwV
# DATA pxTdW5Lx9gCesrgfqpPskRiGUYp9iHE6xDpmCK9GT7grSFc8wAbE3jAahx7vfGcK14zHIofScigth9K6RpTWuWPQTlOdHc3nm5sF
# DATA XGYScAVzAIfOcugsh85y6CyHznLoLIfOcugsh85y6CyHznLoLIfOcugsh85y6CyHznLoLIfOcugsh85y6CyHznLoLIfOcugsh85y
# DATA 6KxnBp0V1OvVxqXRWfVBa9B6jtBZuVXnncBZnLEclw5nnKCZqn5OjqLpt/MZXut0Nud4tdapr4KcOgEjqVRQFlyqVW13Ot11cKma
# DATA BNKLE5agUi9rWmypGseTD8y18zSpfqfWaq57vtHY6flOt9Psrnu+Xd/l+XbUbYV+MRPGQb3mBUGzTBW70eHqHYxrfqPsB77H18py
# DATA rez7tbJfb5VbLc9v+3bQvGG0gOdq99v9zrocZFxYoea3Ol695lOFx6u96rBTLQRn8m4luM4lEFjchDQCS1qjhcCqNZvdVnAZBFY1
# DATA 6kShhcAKKKBWhsAK+tV+PUNgBe2m3+xcPwKLZkJl+n2nSXsQ0FiZ91vlRhoZ8XSIHh+QM9wnbcMp41MnWAeQaNfKukC8xehhwWVi
# DATA jQErd4cFs9+Y4m1limcP6FG7OA9cN+fTXsI2ewlldRB+wjWLbc18IvILATJH9OyJjzLksifMMLhmxa6I4Vrr8dEVNe9h2ATtMs5j
# DATA FR34ja3pF38/J5/yL2oiOexXzG092fy8GafPec2GKdxmrJep4DvhuLZV3s3T+kJlXlcnF6NzJ5ccBcf5cpwvx/lynC/H+XKcL8f5
# DATA cpwvx/lynC/H+XKcr5eM84W6oE7IR/1Dm/o1x5IpZwRSd1vq+nSR9CJUEK5Vh/GAjUzVMO80qjB45kPACt5Okini+JayvNC8yOSh
# DATA Pjo5kj7ZvPZ2wZi25gRswpYwuSgJ/QvbGrkc9oU5ZgKh79RVfPoK2zVinnvvZEf/yY5epmv6gv3DR2yjP8xig62Wg3hC2aGoZiwj
# DATA qnQfjq3g30TnQ80VLtUSzjGOQzlDxaWOt3axR5nml/wiK35KUJe6GpyE+mBq7FPvBGcWlfVJv3EEqVpz7uPUTln/SL+8vs3u4DKk
# DATA 8snSdTtL2f7DXGREjMrEQYs0qjfhNCDiIVb/4SNjzH/6igm8grjRW82FV6mvAoWNrlFrz45B3pIbdW7w2aNielVyTWXb2l44nesK
# DATA b7dgaDKH11NAbC9Lnu2JDd2bJyOa8v3VX8lXbAakr/t/8RfynR6lPP30lbcZ8fDK/sMNlrcyuqkrTOf32GLfk0J1EvdOTeFSagpO
# DATA ReHFVlG4qLr9U1VXMA5YSZGI9VlK7vMQ1e3OB1qGm1PKB1kXkLaMNyfkLX12P1MekFjioW0P3uN2y9u8sCi08alcdoixYLW97Klb
# DATA iKnWIeSjsRsF7g2JSUkhUKveLm7/zIlNPAeHq/m/V0xOyItiXDU3oag1spaacFGVrE+SWJlu8YRZjWS7wZgxKllGB4SVy1JYwCcQ
# DATA MhsvRMNhyX7qkhHQl8qoKg9XFIySqSjaW5oe0DgI2aKfDuYMV0oidqMzgUsBt9jQ93hhkPXGJ9ED9vEqZY1zOUYvxjl5E4Iz7pxx
# DATA t5NxV1DKcZpZTjPrAlbdRtPxurS03hXBJqrYai6vnAhczTOyz00rNt6EyL3yLOjM1Ul/Te/E0Irj+jaopounDJfZWZYTWKeMHI3Y
# DATA o80ABKwV8+j2F3AxHaJPk08H6oKyqOVbSf6wW1zd9hO/FJRqn9GgqGO0QVJeOdXoXe/yJ66yeQSxucX0rdlDKwTggJENJ1OPt5Js
# DATA AQ/XxfAG97Bw5wooeKOYvPFhZVXn+dWRx5RH5KWUjbRO4mxhBM5m0mpKSsLsP4fH4T3pYpWaGQgr2g2KZqLygfXeTiZ5LTRRzQoB
# DATA abFdckofiwZMiJ4JImm0VI5Q09yhcCUCXPT0CU538dDJmlOW+6/imeLCiEg28qI3XygK0yge4yJvNIJgFUTimHYB7a5UR6VQEbKp
# DATA iG0mZ1MLKa286xRzS73Cb1yHas5nas75svMvhoWaDTPORHUm6k4mqm2LOAPVGahbDc+nLfb6Qa6RTDDQzeNxBmW6J8ukLIBasiiA
# DATA kjrvbS2DCIFFHN/h7KLf0VT6Ux6rocvJaqHhEcULW84mS6MHuaOCK0fXxEZIUFQLIOgoBgE1Vmr3EetbovNY461TJ47XWKqyRwEV
# DATA jD8pOpCyZPSPmXFlrrD0BJDzEYejYid7bky3tJlVZDY+MPRHPuftSusO0yXaT62YjNg5gNERHaPcF2+zMNEitS95812Wjq1gHM3X
# DATA LSFHaXzEaX+LP22xXfNscNlJYBssima+yWzMlTF2V0tjvQSAXefGBQHsDx9tJrBLxgqBHZO4SDPSldN+qUnsH2PLKKU8WaSy3Ytr
# DATA 4IS1U5WQLuZAIHPqFegYmzBCbKDwugsydJViatyreG/FLLC6YKFdbxynPHuUvS7YrsQUUd4EIte4tfLKsJAYgCCi1yWKz/bEaPtC
# DATA DbpgBv/H3/5hcw7naqNkNEu6JpEI/8KvGvfiuUHe8y8ZfYm1b8moFi3V6Uyfup9TbUtYxxeHV+ex2Od3B3wonOYG4258tAD3Ubl+
# DATA S7q7E1SU0B9DMvZZwjfu828yYb+KHL1kXR2nu9XVD8KxVAVIWWdZJ7UFUxwo2Mo+X1G1hU71KJoDiSW7m8zTHmM80Hsx6GMJtKzQ
# DATA uiZQBkSDIOuPokO9JxWF2qBgGsjTr37/5UKVT1hnHHtKxeeLaBHp/HsPMzhM2mgCnSkxn4QxO3P4gjpuHgEA/ZY0SF6TkIqTZhWV
# DATA A0bWD3C0gPOTMnACFxIHNJengOmNQFGkoRKFdiVVz3TtF8zId7fUPTVISB4WVyi9eRIe07h5QmnQmfmROkowVALZoVTLhGyYqJ8q
# DATA o4B6ucmcwXEIC3aJzE+oIU9Mz6B61TH1GinPJWNIPFrLqhlcbh4rOfeI5r9ahRu231PN1493zdePmcBnLVfhfGPWutVyWBIdYT+4
# DATA HBChhKRqyMBok6nXG8nzlH0VmWUYDQacw3Y/EHZTFq+mGRq7d+QeVZ3Rm4rVF6Oz/ansZi1kaN5IkD2LtpFgrkj2kF2rdxfqiR07
# DATA W9SuP+qIesMp9LNC+EupJHVBvBQLbzZGj0oisgl6/3j67dlfn351+m+n35z9Bty7s58DiUf//fb0t2e/FjTe706/PPvi9DH+nn5z
# DATA +vjsN6tEPTscZuX9nGl8ePbbs1/hqdOv6SLz9gS9R3//6NEtX539LT33p7NfAKeHGHST6KRs0Htfn/2S/v4GPzNx748Orfc8eGuk
# DATA ptm8eZly3o/RSieyLRjEhh8Z34wo38McI4uhD6UfthRkfQO/39fbSZKoF8+UzZUu0B9xax9PWax/K0nvTYmX1YAcTM/20iB3bpqj
# DATA t1om14fSk6qTrSR+JFVJJE+KN6MnstYco5NroWXzjuqZOnRBWSETRrxtHE0Wjqe3Q5ldOVJPzHruy7nrgZdZ/GZdMiB07yb2PHdj
# DATA H2fdElXX6YmC+mjCOeusCfqXDx2g0OLxGGd0ABOiwjYw4gvVvy0Y4GKjelqIvfMT4Rh7bpx/wnFeI/UuNby/JAswNzK0X8PIvtPA
# DATA fpFx/WaGdamSxRyw0HpPs+lcB0mvmFS9KCIu1ZDlJgsjYmoPiYj/yphYEiiWLM7KGqsoWRxH8+mMn4lSPtA+JXNpPpz2010weR8h
# DATA D2UZqxgjyl54CHjjLiV/HGODyZSsMuzZkoE+qy70zjBdJACDhSwwSpnM/vySdtsnEdoPp2jJJSM6OEIChGOFSXW6MqThSHBfPTir
# DATA Nc/M0fAcDc/R8K6RhrfL6LHTXGVXY/dG7fbLmO1XYbU7Kp6j4jkqnqPiOSqeo+I5Kp6j4jkqnqPiOSqeo+I5Kp6j4jkqnqPiOSqe
# DATA o+I5Kp6j4jkqnqPiOSqeo+I5Kp6j4jkqnqPiPTNUvEYz6NZal6XiDQadqP8cUfGKK887gfFy1Ldax6LG1ao1Q33zW608N27Qa3dU
# DATA 3lAEYxpZTRC1LIh6vZqVTSC0PTk8FXRy4bXqQa/WWymooOF7QRAMg1b12K/XPy83vY5f9msNrxPQn2q5jS/lTrCm5FbRfI2AQmtU
# DATA h/Xm562W1/LLdaoHfv0c6pwJbAUTF7TWZkDbIvdR5K3KWWtkGVDLvfc79V7QrFVXolxrVj2/4X9eprTWqbaUW/64Uae4f14OOvrK
# DATA pRPgB5cA3XGr0KA7aWAW6K5Vr9Xq9R1Ad/1BMw+6C/udXj0D3bWajU6zYUB3/Vav2rVAdy2/5tdbNwC6Q5Mqb7c3PB5erFuLfLjv
# DATA R9QLxGFJAi4s5q2g4mq8YJYtl+WDVnbLipNK59CKI7Lg77fDWueBv9Cg6rHvrcqGk3pGLYGtTbpxq65G0pjleYScClvQdeu3ChSJ
# DATA dquYtbU5YwY+vfpV3UaD26EWXJcp4tBuDu3m0G4O7ebQbg7t5tBuDu3m0G4O7ebQbg7t9pKh3WyYmySbD2zdFpBaH6fcXtn/nnzj
# DATA JUfGcink2XQejuR+tKhX3w/nwwrPJPf44v6rlAM4jkrvUU60GTRmFjO+fS/3jlvyjX5MuReZT9/Bdrw93w7lEzlMZgVSfGchGH52
# DATA 5ciZJojJFNAc6XCHqN0h6nWHqAvHfNxxanec+qLHqbcI317XMWtpBWwHQ69dVlnNMeunKORxE9SFvjqerWoGvnp7R/tK0lY3uwk7
# DATA MDIBePVU1jep7xmzIM9iGMcsQNdQ2Ab2/cuiE7ZY8FpUxd8sfCvjKaSYzbCGYsChasn/c6KrnzfxNRdMhP3mugi3rQgHu8eXB1VQ
# DATA 2jgeHE26ck4k1UOZbq/6nuNArMTQt2LYtiOYj95G3sObqkVFRjTo+cU9vMlWHg9jDPDC5EQfSH53AJVN9CF8DD/lgQ5tLyWzZFZi
# DATA nya10hG8/qOlByVNVLIYvDwxisRbL3QuqXV8bpyaoQqxT0FQgDBzhjrA3hRGjwpJHwdn/gTX5CidY92dp1QswTRmi9gSAcBpcFZg
# DATA 5GXUPk6SebJ2c2iLAcBkQ++XTseR7ojeo9nLMWZIQwZgcPvuYXewShCinfU15wMaXpyDxQ4S6yzZ7Zass1tfcLv1olDYpy4PxAvm
# DATA 1kLwqtE3ykkCMvUnZdFtxT/o8jFSmCJbGapPXVXoOVHguA5s6ooC0lWTU9eoSa2Hp+6mhFiof8hqm6bAItJvJEirGtZZtT1TkOY9
# DATA PXoitEgFTqX5qWyLRZhn9Zc5SZfQw0aJxVjZZ6hg9CGNlKGEwKQm5Q0UhU5+h28wRklRgpvj/BGLvUqUI8piHeN3zUQt5jkgRVX0
# DATA jOZxUmJldo6NVmXPWWha8d7GB7BBiqDICsARjC3R/hALc9tjfQ/QFRVr3qYU9XXE39YSV32a3SI2lATOvRJP+UreEptlRdUJPcZ8
# DATA ehRBxariWUb1lJVFxx6DChT1ZVN09QtXY/wSCdjYfZKzNJ2luc7SzI1TzmPqPKbnGahPX5hSYpAqZcVkOh2zSh03iEyecjSSprJW
# DATA JLGi6nlJnBUlGYygO4dmhPVppoKxZ8WT1TvVrngZ8WIUsHfYSlDqjtIm1XIjh4meb8bYTbiAwxE2MIhAtoOC7QIFE4vLNq023Wn8
# DATA 3Ex30V82369VOjlX1efNd2sZz7z58exjxLL8uyDHxT/wm5tRLrowBOXyw0lEncmMXYtlHFnUliHWN/yGd2SvZAT1Kl1QbsRPIkUg
# DATA oykItsqNliWy27H3t0v1YoCvc4yXCBl7SFKsecipjpR7CBhbJ2E6FC1VbaHTpdEovQoOzo3k38cnU86/Po1Ts3zu1ar53Ku3rdy7
# DATA xws1SDb3tSqToFgKoPOc5ShFGlPuEr/wKAK+CJt1PXUIV4RKryC3cm3w4hnW2JxhVoOWPPs+9akUu3cSnsrOZAKT5VtQqHW1VsPK
# DATA tzlMKV4mY8MpnizmGHIgWjrKT6x4xGBYD9U8ml0pCp6ZhB1jR+PoGci75gXy7k1UgURkJbL1wVz2FapdLagWsq/EU2k2UY+kKFKa
# DATA p4pSKoh90hqxH72fhCfYyquXBlhvNlsaeJI8s/vwC2bZ+5vzKxsNFMJvej/U1rXOpHeYUyHcCKD7hF54TDaHMdPJwr1PDW+k0E59
# DATA Vh0eT/tM8vOGWAf2PhKhYGZa4YpZPjGrMikN9JTrrMmLFn0V2WYPZheuacHmjMsGRsk44xjIG2g6D+/hqvK6TDy/TTWsr/Mq9GpN
# DATA 3jNEFRXbAtmFQNMl5YgR240x8lzXpt7RIlZ8L+bGKu8Nm4285fxZRXi9KA6JDOM1iOeQmLU5Xv/v6eOzX5x+c/oVGFuPvdPfn/7u
# DATA 9PHpv5x+xeitr1aBXf+Tfvrt6bdgbJ39N9ziCZLr9E+nf6Cfvj77+dmvSwiHwqSwvqHf/s07+xV+KtMdj+n3X/CbHp9+Q2/+6uwL
# DATA xoMB2aUIYL+gr/9GAdJPjtn1PLhUMqgfusyxzQOSPiSN4QOlJqlxgcmiN2f1e+lQKMOiucAXjzH9i8figpR2CxfqAKfPwQGAQgk/
# DATA BQ4jb0Tl7Z49pZE/DUdbMV5vY2W8Hy5NTB3Hy/a1qA7ipkFea0rl+kheqhZmS0b3VLUcxRTPZFm8X2qjvvndXCW9SpgXXIYqJqKF
# DATA Lzvz/3/23rXJjePM95zX+hRlOxzdbQIgCneQaupQ1HVGFx6SsnZW0jIKQKFRIoCCUEA327IiJGvmzEyM43hjdyI2YuLsTmycF/tm
# DATA X3Bs61iWLfnFfgH0V5hPss//eTKzsnBr9JVNMmWTBApVWXnPJ5/M/P9CHS8H9Nqs6M6d6XU/TEEHKQtiDEiq7rIMlYNLzkvQ22Av
# DATA kMgIM1TBnCKG5+cQXwveW1FHz46pd5PptTinVEoXyF7HV8bV9sxiK3taaK/jU+HQXs4cOH9zQNO+TmcFvBCrLZdlAVyEAbDR+H/C
# DATA 4f9yRn+pmAu5YEG/rlijuggO2ELyATXF2lDCnPf1KctxDYTqFSdhPp1vT9TWCN4CwSIhUTA2b9JBccplwQnFqVwHG5HBHrCvF/4g
# DATA bMBJ4HoLx0E/pyw5GtCizhTFF3a4GGGsjamG8BpyJ8U8cYS1KWB2jMA8oEDF5QHnFLVxuGaiYZ6ymEHsHlkXk2gYakcVL58hdCxD
# DATA w2zJic1CLxY7xICgHCXMUcIcJeziKGEbDjkbzYE2NZ0vdxpwmlnAeUwCHCnMkcIcKcyRwhwpzJHCHCnMkcIcKcyRwhwpzJHCHCnM
# DATA kcIcKcyRwhwpzJHCHCnMkcIcKcyRwhwpzJHCHCnMkcIcKcyRwq4MKazSKnf451ORwurdarf1DJHCFpaeN0KF2fniV72y3+hVa805
# DATA 2lSNesdGuIw2VW5IDnEZSRlUWJFSSFm+n1HqmS+7km8XXi2T/+admdCrTf8CQ2/W0sArzUzgkqo0cL9csyFgmcCb3Uar1Z0PvFZt
# DATA nnvoGdBbRVhsAinzaynordrIBBBWg6BRXmgW9Ljn+439SrVfanh+/RgC2eo6UT8FgIwbmwaQSbvNAMiqQbO2AYAscwUAsmqn3S2m
# DATA ALJauxo2igZA1u62S53QApBVK+1m88IBZLqBroVPFfyqppBl7jejo14gqG5CG8sGoXljaT+uc2rBkWk92sKizJJnNl0WKNSUBVKy
# DATA HQ+lwpI1YZ8NosybMx4FsQzwHM9fjDfJr5KdAJNqiUeyZDySkinzyyxLFvqqCy8o3dRzLeq9/dQumYt+g+25ZVy0ZrOZpaFhlXk1
# DATA pSxTbrm5slhj7WRvnPM9GPehw5A5DJnDkDkMmcOQOQyZw5A5DJnDkDkMmcOQOQzZC4YhQ12gUDr9MBfyMlFnt5hjpzt/GpHZHSa7
# DATA H32Sg0N1P9xlCzaHjvYuftpFlbxpKjSfLoN1NN7e+TzqbstDO5/roKmFwgQJhu2wMCQLdSevXnXTDv4mqzrrgxvbEr2dm+gKPt56
# DATA kB5j6whO7AtrjoN9hPr9Uoo49rHmvUg/PUVJZSUPmhiPt1VvBX1iST8lYNi5tjtSu/eTn8Gwu0npQ+Av0287n/PTu6ObfCaD4kQ/
# DATA /oivUTyWpiaTYJP1N02G35Rahwk9N/q0hlGev6H0nSnvFRJOn/wxys/eAxySyp6/HFP0meBB+RHFkn1iy9/8YvXrmPTWDqP+9jYl
# DATA NY8071xn0xaQN5UlFBNKsqkX1JA49QV24+58nlYY67LE3b6PMs7m4qU1SMUSuSo5pMaCnc/TDEPRoTgjysboZUXOY0k3pDO6dk3f
# DATA XBhNyTT5XMX8htyJU3Z0X44jQhPrD3Hq7j++/Bd1phHYvOiav0NdDEViIfi8v7MmbByPtMO+h+OSvPyxGPoXaV34QtURnkzqNrlY
# DATA ldUDNzO1/6bUs13MYHXVs27IlarFbIsaT4ciJSyEPq4O3MrowivrDNy0zaunxjhDetxTXL52d2HV/DQH5vqZdU3iHlRW0/agEoWo
# DATA 6CSZOeCSaPEZlKhP8yHTp+oaaB6TsWInE2kK9iAa0nRxWaBYSaOHwrlMcswYpzNxSp0Jpy/x/OtLnJQkcxV0J3hlJeOvX4+TeReH
# DATA 4EHkgPiqPjgd7OFVk3gQj2lmtpYpcxVFK56dI9wXQZpZ1Ng4b9TMMhGTU7JmvMwSkVRpXmG75Re1NLBgNo2cGL1M3QIBT6knqciH
# DATA LfT+iKyynLieRMsekTeWt6zmxSPMIgHXE9ZDbzqesNRXpN47opF/KPoJsZL6MCL2a4Q+jlMefY6O6GcajjOhnAm1oQk117860S4n
# DATA 2mUNvyuNr6sg5vXqNAJTKytbZaS83hRdKLspYeQZhTEa2kEvzoxQghDQA1jBuw0RGxQda+oEMhdW8LHwETXHoB91oXgD0W04H0RC
# DATA ahiGHY0ZOyk/xURUAR+UnDak1XNLlLQcPGUTeMoglqJjvXv1eR0QZcxuNJHAl8+r78ZuH+Fm3+FPq+/U5o7iC/HnZwGdYufeCVXy
# DATA GzAcV+vkp2WRYVmwV0+L4/OsKB3ZMH6N4+leL20MnzLsnSU8NC5pOiTjkbWo0g3TaM/7ccTaVm02Dz19gh5W45TF5kYs3wtjk+Kw
# DATA F07OgzJwhvyrniz/XguTRx472y20ALRxFdzJpJcl48QVnjDP0DYdDoL+I8orLR/I4eG2aR+YbkY1euGQy4DF23AKwutMx1pclwap
# DATA 82FapM3wpHCG0vp8S1u15NurNMbLvj9m6kwjU/uUbUV1LgxXChli9WgIloXkJUvTyWJCouhdYTIpeH/DQIyw3RtGn01Do6BIlZQm
# DATA dGAlTHqYdvQCronI14mquOeQm2k3ddK8PKYO6l5PcvJDqjusgqilmg2G1GQSpZGrEFuoCjVqkPBk4bYfQQpyzpRVuRew7KJC/vVD
# DATA NcnkbFcackbUu5sdhp9WC66drAW/GvTZjlBThdBm0cA44AxJpiNMwCiBwbh1qOYGbdFZlJ3OBY9XapC7LEc+Vmw3yrVuGEJEEVMt
# DATA sijCZBS2IybCivrl+JD1DM0kfBgenEcO2mPfSStgcX0WpkOpgq2gco3NRU3BpWnXgLs2dPaK1GOmYe0AVB7KqAMysGGqYweF1yOL
# DATA EPULWcYqoCx8SJUaOpD72Cqm9thcWajKc+TaSINwfg3n19jQr5Gtac6t4dwap1wTWukCuTCNclVlM/RXmOJUzY1346mzMtZ5N5jJ
# DATA uJJjzxu9eZkDu7/VyUV9zUx6eVeDPXKaK3rWy7mUno/EzhD6Fne7YhoEHbELMg4J3tVCP7ONZHqdbbU9ZUf5RXQLH/KGfrxCIqWe
# DATA Nj2j/m7m+WU5volhYEzGPRkvfOYOFwfBY7mjKOfkwhEfzVvtO+FNMpwSq0w3jqp62kRVfzdRLR0bVb+xcVRl2w8iy5+Oi5u+PY2d
# DATA uWLiV1kWPd+KXmlN7NSqoPFnybkAnv6Bt3ed9ykOyMSWG9n8GA9uvSzSCmkW4liIXQfTS5k6N6LBfSLHca9LEGlFNr4Zq32YSysc
# DATA OGIS0WSwY5naGYX/vyXbtK0nqDQx72KUNCAdmTIcBDS8A7YzokfJQMMMTFGB0lmsBlIqOqGabAkl1ez9tZCWGJLjfp5hlrxji97S
# DATA AQ8zFpoovCg5rxP94hcRhhR2rwynCQT5k0OyfeNBknpR7Zj1wv7omIXjuVJNF49tv2q6DCz5L3u26PG7+JCW+KkCk61c0ijDiVV9
# DATA xIblEnsxrHKLdTgdk01MJp1NO/xvDC/8BrTBLIPw6Nf4e5F2+K+zJ8wj/NPsh9nvvKO/O/p69v3su6P/Qk/+QJ8Ut5AZhyAWSuAc
# DATA ssdAxCfAKB59STf89uif6KHvcNsPs99TOPrJ381+AC7xW8YgUpCOefgszDBM9UonFlzhQTxBjtIzOeWv5A5HIzFYOMnQnSXCZBHd
# DATA pVIUGgEMK0PwoJ5UGz2jKGzTbHwd3PCe3sZAAwCj1Rza0JpM6AK7bLjhQqlcHNpQ1RF9GzgbmrjDvyzcj+0rVod7P+6qPS3njjbk
# DATA CGTAhlHCld1hDTcrtnPHGr7+eNRHLxNoZ8gg7kz7Acjr8YQ1ewreh+j7ue9K93nx4hc2xtOzZv8TxWE64J4ykW1QcKHEk0CvZQVD
# DATA QccsAA2Pr4KrrZb5lvW0cIbHp8HhDN1If4aRXnMLTzPAvxiewksb3M9/bN9oaD/hyH45A7tUy7k8sJiFT6vlXASccC6VWAEACUhx
# DATA /qK2lVh9znE+QYG4NBVUDrQ1vYk6QfHw5mvZVqwlumElDdkrOp9vGxIJjZc1jV0yidu84sjjsUbFMT+Oa0mH5trDxEQ/nI5jLxgw
# DATA /o2H/JDMhqgdYWk8YxNkLIDwMQ4WI/BOCG+U2lGt1grJeqDifDcMEkSIbbv2BK4YMRLZqyOUOllbV0Xdmh5K/XK0QkcrdLTCi6IV
# DATA bjjUbDS12dQyvkwb/zQm/nlY+I5V6FiFjlXoWIWOVehYhY5V6FiFjlXoWIWOVehYhY5V6FiFjlXoWIWOVehYhY5V6FiFjlXoWIWO
# DATA VehYhY5V6FiFjlXoWIVXhlVY9SuVavuUrMKw0/XD+jPEKpxbeD4xqbDqe2W/uJ9vNj/z6/ly3atX6e9euVr6rNL0Sl6t5JXr+81m
# DATA Jpfafqvc7s5j7Cis2lKMXWWBbCgn/QTg18wC/Kplf47gV2mkZS3H1lKCX9gIg/YiONHiAzaqmeBL5WY2+GZ5ZegmmZnQK8XqmtCr
# DATA pwrdLpGG71Uq9f1Kc0Bda77S3K80N85pfxFGWPe9ql/v1arVuVDa1Xar1V6Kojw5dlDajcYOShO0sIO1TrVR7xyLHQy6rW4tgx3s
# DATA 0N+dkoUd7NSq9arBDrba7UqrYmEHS9VKo3zh2EGzTQ3C/3sbzdfXcPvEvvUW7CJtjs+9zQyUaur1ZkjdTRTkJH5LAYZVtRJXWqD1
# DATA YWFx4QVzbnfbaNQFkp13k7nn+bADvJr8scNk63TjHKpq0wmZIkZuNqhbwbyhYmEDs5G1NxfoEV0texWXeXtlMSWbtBJ8n/yX+mPP
# DATA uNcTB+eyNTefJ2vMlrVJZnvCAQcdcNABBx1w0AEHHXDQAQcdcNABBx1w0AEHHXDwBQMO2nw3SbZ4MYSUxkfFEf2dnzWK10rFHM0s
# DATA 1U8HXIQ7MmXTmK/X5ZAMH3RDI7vGv4JL1x4g4ND7//4Pr1nEt04Yjgof039D0NYo3Fu7xVc+3vqQtdT5HB0v1CAQ+lGCKPCUhyIs
# DATA YZnDN4iL1zrEvUzHC1oJQtwxT+ETv+tt+yibpM4Lkwn8yOEN7z9+9f8iMgtp3y6XitfkKot7omtAkBpl5hBi7mz3cWe73Znu5/1M
# DATA 90lJYVfhrPeci209JuwdNA3zRMF7F9Xe1nZZCgd7qqfDn52jkRdBAZs/zH7eDLBFSYDTEsCy/lp9Vv8dpnZJRZDXdEOja/MaXI+B
# DATA 14nph+SAz2jfhRMSVYulgHpBNC5496MJu5+04LtUQBEun47keLIq3Mzx/SCVMhpBtDHu8lnkVDRnTuFmoZwfhTCVAyO3A5vo8pVu
# DATA ntIpWKsFOWPIGUPzxtBCj+pEb5zozXFm1NUQw7kr9ZWJFp3Y4C8+jVtGEeee0W6gZhjtDRX5S2moKXzkmIaFNsQturhZlCSSAPhV
# DATA uEc1Hoc35LN8h+jQwA3Zt7VblmimbAz+egDVGfjHUiUbmwfDvgtR7XC4r81wX5QU6JOopE+41ayGfbHbUWSh+ePqe3l7LvcsD/jT
# DATA swDvsvLihNyV+2v4STpXhbhyB62CSldsKwGuPDiIRawpnkIwJoAci0BWBmgpWiIRNTxgL5TIMol5SOPaPrzIv4A8y3iQVS8SlSKy
# DATA /eJ0vAsgCEO1IxCN+i4byvrMqTQaNTtYLuy8KABtFt7EJkkTaHJMSzlgbMCCMmcMPWAJQp+Nf3Xqkru3ccndkwPmYqXronsHtgg6
# DATA woDZAFQce0r9O2HSVzhidRzFEsqiw1B8LOkjat9UBDJJva35jPAYqn1R3Jv2w4kCC4xVXJJRPDl7kWVSdnlllvYmJyyz99fRylS/
# DATA JGX2PgSIkI+tmCJkA6JYmkivo2hBsz1hZFHuUieOi3GXrBHD0+qGB6I5pQe3iUjC405Z3OGSPmD6GzNXTKPj0m9Nk8Ozl1Y2Tc9A
# DATA cb23cXG9FwDczosZ1NenPKqkJ1r6pjFQr7cHf/ij8FCs/VYABS2vFw+kYWFyMOTQWKNu6FFBjUELAyoHvCp2wHejx4KPY2hCWpjz
# DATA wm9nL7Rsyi6t0NJR+IRl9mB1menxXPWKohyIa2l5iT8C+/AxDFATSoQV2BdHDMsjt9U4wd447zaXb5fxXdQJQYQM455Ynjg25Y2m
# DATA fHiOxROGQLucQ7+Xxv3ql0hp0xJ5L1TKdRg+JuonRbiU80GhHmCkOYm1IUJ9scfHu9ACDkWQUMCAqtVw/8YzawQAs5uHsijRRgpK
# DATA V/TvzqHNLCbkVMV0uYS5M2FMXgQ/mxWEc7Q5R9u8o82uUs7H5nxsp1xsXOmTuyDBaZmSy0wPIyAqN2xM42J7ilCDCyLPZTxZeu8J
# DATA 7H3eZI3lpwbvm+GZsPr9GNBZGorprqxLKTXuONRZbUMO24H2lhlwF88L1K697fbgWMCdBJAC7tR3C3C3FBvny2UNjituDLmT3Txw
# DATA F+KDMMaEggyVYs6rOQeieiD1HuoQFnx29SJjv7Ct3TvAQibvL6oXV3v5fJ8feRA+Rk/UsZ6iX9Y8VuHH3qK7D+1nKsU1bsKViDpt
# DATA mmI3LVlqk2cXUme77g56FIr3KVmew/CwYEs+K11n6QTgEDqIPZ9bWjBWsDi9YW1E0yRlumPVmToLihOmVzxwU9DGHS8ODe5bxGOv
# DATA 3P1aXZtfrLadeQy4pAIrl4pc76wWTn3UVMMv1Z7cdramQm9aybBTKFqFPUcW/mPp+oYUx75MFVk1ezQdA/QuC9txwvqplkD2BhC5
# DATA 58R4ThFy1IuE7XHQnVgIuXf1tfzR389+OPrq6FeAyM1+t4iO+7el+Df68g099fXRl0df4bJH/3xDF3/Lfz8BOI6ufDd7cvQPBgn3
# DATA 7ewbpZAOha8RtFNpyHaYuCtv6rNlHnimznh/HewH3uudSM5iiei92lfCs9/uOAqHHepA+NtBPO53jPUPz/d0JL5TuBLEddY/ZLpu
# DATA DJe2UETZaZAuUKieB0+Fj6mhddYi5F6FgAZrTXj8t/AkHEcunRGYTuGyOXLLi+biYHI9ig6TC1I4NddXff04mNydQCTBLwIox5uv
# DATA yHakf2lMENcVRnM0GAeU26zozh0oJ3kWsJkzROcm8yozndKGjZpMDaSDIstFVxRe4KPhDf0uW9t704AaxSSkvu21KHmUg/VDT9+5
# DATA +4GXjEJFysDxd0qbUoWZsg0E1+JkA9rc8jq62sRZ2gavCnZueWIces5ZDxdkPWgs3amNhhfChXh5BsMF2QsbmQsntBYuz1iQSros
# DATA M4yhcDUb2kVQ7KxsAGgOi8SdcAQOFZkyZqA2OcSz+RXZ0o4Hgym6ayzgvY0ZRJsdFiwpklC+tEN7xB+H7KAQ7x8yLFGb7WmkpyLj
# DATA 691ozKdok2Rjwh1AWonyzWqYGGXIPlmEY/FzqF+7NFeO+IAD7wh6N/6URjSPk9emDIy7k4J3T8dbDigoWNi8E3jBbpGzAhpBZjQt
# DATA mGSG/IAuDqSDe5TJUVu8x5z2obhreC9nOGSODk7Io3UBRKaqBOWqY9455p1j3l0g827D0etUB7vWmeWXPtM4D4/qaecZDoDnAHgO
# DATA gOcAeA6A5wB4DoDnAHgOgOcAeA6A5wB4DoDnAHgOgOcAeA6A5wB4DoDnAHgOgOcAeA6A5wB4DoDnAHgOgOcAeFcGgFfyy51y6fQA
# DATA vPIzBcBbtgK9EQXP4sWVUhydnEZL870+p1BabWSyq1Jt1qvhHFmtVKICqKwhq1mvbp761Y1Sq1Qrn/7VpdqpX11u1FuVzulfXS6f
# DATA +tW1UrNcqZ/+1ZXiUyvrSv2plXW18tTKuuY/tbLOtOtm4zIzPNOuT/bqs2Z4pl2f7NVnzfBMuz7Zq8/cuIpPrawz7fpyyzrTri+3
# DATA rDPt+nLL2m7XpWrtMjPcbtcnfPVZM9xu1yd89Vkz3G7XJ3z1mRtX8amVtd2uL7ms7XZ9yWVtt+tLLmu7XZf9yqWaCs1Tv/qsGW63
# DATA 6xO++qwZbrfrE776zI2r+NTK2m7Xl1zWdru+5LK22/WllLXteigVvXK91KvWivv16lv0Net0qLdq1Up76WOVSp0fK9cWH6vA0VE/
# DATA iTmmJiAWXN6vZYL0G+VyaTEm1WLVK1WrvVJxUK56xV6pOJcbrWpYbdWXItkbp6Kpl1OauvhzLJp6oxiE1VqWpu43y36pmqGpz/HV
# DATA QVNvhc12N6WpV0u1WqVlaOpBs9UNiilNveJX26XihdPU2Rmcb/EmfePplMV2jUVPva0NcVjbz8wD0c1S3LJlN71Ro84bNLE9k5no
# DATA i7sda/Czymv4INhm2zJq1raMlUB3K9T1rHUpLuW0rJplF10j+FhCL+jEBzea9CP+FD1Vil8U6FUDuMBWLMGWFoJbn4dpgJ7aaqr3
# DATA r8mylfl1tGT3gVrr1TXMLAOovaCppzs3d6Igu7xdXA1bt0tqjTt8WV1jJzf71R1U3UHVHVTdQdUdVN1B1R1U3UHVHVTdQdUdVN1B
# DATA 1V8wqHpqMSrthu0dY99Rqr17ov2RCn/cFGIVd9lsK/cPGVcuoiL5QdwJdwVdQRdlmy0adXpNRCbysEF2S9VqrcpXMcsT2bRkV7PR
# DATA eWqsEOfqNzRKDUhHxOCCmECYbbchgUcDBRtJf6nJC+JJByFzYeILqjm3jUJCQ3W4XczVKjswjnBQZfv6Rx+r/27s/uRH+HfMwXxy
# DATA fS9H5Wpx2rlsvUU4PVQFdj/fD4ZRvx/cKOVG/SlN+5Mb5Rwk425Uv/iIo8LTWBOXTzSe/v50by9MZFxkATLv3u13bxhsfDuM+tt4
# DATA w7X57PlZwW8wTf7N6FWB1r/K8j+pDu9cKBKACODQJB9BaH78KBKovF8o6SDROSuWCEYFEbyApp4IHfILVZ2BJt4E8nwTMpd1DRIl
# DATA IUi2KCA9Z0KqIUtXX1lnTnEGR90VluznZqIBibQ5eVp6Oq3kOzcxssBxNaeRA7EPlQAoudiSNxxjGQh+nMsKdDidOqdTdxKdujkx
# DATA F6dY5xTrlmj+rGZZXBUlO280RjtlDa1snIyU3e2spNveFNK4EGZapd2mwBZD8GajdqSCxvyO1Vi1WBXTaOcl6bJorQU5OnNfr3Tr
# DATA LoYm6lp0xMUbruWmfi7jtlJMS8lXsIFjJtQDAwjUDZZx8qyiP2GBegkugZavJ2O+nurehFgstKaU2hwQW571JOM8oWxFcQ6hjU9J
# DATA iWBcaw4hH/mLuxyd8DEgaiLrhZ7KPEwj1SqlPk73a8ouYrm9VOlWDY06/feNIeVpQwqKdcD7iFIxzYeFeqJyKGIdi4L3c4ycC4+0
# DATA e1PoFmv9MWWuFDyeNGQGWsEDCwBVPLW5DFU4tSjIuIRCn/Tc6GMZsxIhwgwqpleZswTJuhy5rbp4yRHVq3NjMbkxiUeKbcB1JR6z
# DATA mhzUz5LpCCM0thxDz5nqWjvsWP3/JHgkcAVYhWzPYPI1OlSFqgeX4CA4TC0qGYAk9vBVew9CdmTquDHYNbBMMQYR20MO161osi7Z
# DATA /H687dOYMq2FwTDgOkfzBp3wd+BB8SzbXqsCMg0qqxcoNFQW7aIoYWFrxCXHUnJBh7rwyJBtlKCcToDI0Gn4k55gpIJymnXDgM4g
# DATA bWXGVGOqnTblVDZQn9OPD9nrOw9ZE2Ww51/gLB11nIHqDNSTGKjOHH1xzNGVZuYVF1a2F/gXEWb9jJ0qLYb+nvR4QIKtoizU9BHW
# DATA 61EorKsqv/xsqYkeB3SwtnIIbo63yNx6mTro+Zaqj6NlNnk1inObvNRRs6DP35a1l8VjYtL62zHcUvLGw2FbR0epL916f+GUGXvw
# DATA yeZZIeRtPctfOF1zEDC9kUZrZb+qbMaeVp7m/NHGGBtsy8WblVWm5YGZ1zEdWbakYXDSYA97VE8XDOYra2BmzVHLwTeHr5ivC69O
# DATA I9T8Rb1tqRQLxK5jCR9D9eIcRWQckukStMjqVoCPufaO06/SFDQBuFe+dX8gwG/KTUND5ubGWr6BIiLvZ2ctLAMO6vsojEd9aqEf
# DATA 8roH8iKdf7CamSIuikxyRic8azhOAlRcDXoz1uI8UpqjrEpPR1dN/oyxj9mDLk/FTJMZBnZCyIyTsSSYpaiuSpX2mojdHZMR2Z6s
# DATA j9gdXm/wElj8hzp66qLMpNkC9wJUJc4j5OTBmFWz44MhTdnop2gAOXRdWZfG5o5M9hZj8wKKFDtusrPiT2vFz1c552d2fuYzG/Ar
# DATA pwsX52c2PPF5HofBql1JzNdl8Jf1yi/98Prjkezb4VVwMmXCeJpoX+sxPOM0GNPvWZcMwLdxHIDZ3xhobIz+D7kbRMSyAGN9Q8pY
# DATA NtOEea6wWmXHb8pxv5pBrNbhZZrHH1ffi1Jns4399msYxYsp47V0kzp8Y8SEMsy334xePRYxbQWTzQN90cSzclyxVE/AmeZVfwX9
# DATA o6jKBewJofZKmbA+0uZxCzutr6S86eOiW940tryRI+3ABtQxUN8xF0fszrFR45NOljMu303sbnsJWUx6mcaO6gZM6tc1Kpk7iHHI
# DATA axbaM/3sAqrNWoF0wP1gOqT5EBYEkkmWUW3S3wGchs0uXiOwKEPo2ccgMwMhLb1MwbuNy/sR2Tv2IhlbQuHjtlrN8GQ9Qh116Cpq
# DATA JjZ4BAKwOUywYY1nHTxjEyOK1yqUoTQOIkVvAks6GElPPVeeqQNF9Y7pJpJMxlruEYPkWeQip8UueTSHY1rCYeIVtnkQEzOtOnEo
# DATA +Cg18/PAiTpAJaPMYGRoe6LwPmYUOp6T/bzNmixg9jSJ2vDyRLGFzJ79t6OvZ384+mdQrWd/Ovr17PvZk6PfeGBn0w+/n3179JtF
# DATA eva/zH6Y/Znu+8fZ90e/obtnf6CH/0L3fnX065xHn36gJ383++HoV6BoI2ghaX9Ff387+5Y52l/SI/9Ot4Ck/UeP7gKv+9cU7LcU
# DATA 7BM8PfstReuP/CQF8Vv6+3tguY++dHTtqz8hpE4sHoR5kOUEkaW5U9xXtamZAoTX52VgXi2/q0aIQNu0OUGCsXOKzLhRP1S8MEW7
# DATA ot5vrKH2zAZLjda1FO17eIj6oNChszPzvbR7uGx4tlUiF0fMVrUqsWZ6fIErZjJ/dysM0u76VfrClbEV0lh/nqhsCpfZ1ZEeydTW
# DATA ioVJ3QvKyt6g0M6dlH2nF0OnPgDEnMbUobZfKYPZ7aSIktybULkt7AEXny9ZLNRJ7Yf9m4hrj7dJkX2X2F6qIJHeUG9OOUn9W23B
# DATA pK3pabGvj428w167Yf2Mw7rGW59sNH8xPLeXOJKf50C+0Th+omH8UkZxqYkm6elu36faVC4CUG3SKNtDVyWPO2/l8eFyzslOSkrD
# DATA HktlBJOepKGLjZA9WbKV1WeangdCph33Die9QVpg1l7IQOeGQhZjKN6ESP1e7JnoCnhXM5c5NsPYk1azHM5b8G7zjyzQnQiZmBWd
# DATA ZQlL9aoIKJnEI7K2eoqCOwlayDA5YCfWQ5oqA8im/GpHiehT6Cxtwxnh+NKOL+340hfIl95oSNlovrKh4Xs5tvtpTPdzsNwdSNqB
# DATA pB1I2oGkHUjagaQdSNqBpB1I2oGkHUjagaQdSNqBpB1I2oGkHUjagaQdSNqBpB1I2oGkHUjagaQdSNqBpB1I2oGkrwxIulIqB9Xq
# DATA KUHS3XK32K0+QyBps+K8ET3azg+4WKvVXq1Y2i+Xi2/R91/M52NYbS7BWzU8v1HpVSu1/QbwVo3sY22/U+/4848N/ErVK9Gj5WLe
# DATA r3ulMn3wyo18peKV6f/0Wz3f8CplD/AsP19u8LUSbq965aZX9nE3Lhe9pldp5Eu+/VbeCZllW5U71aBWXMa2WlI3qohPfd8vzQPa
# DATA WrWW32ovC6WyAOOzKWnlLDJYwrUAXrW0+pazJPMwqNZbCzEslWpnj2HJL6cxrJbPOYbN5jnEsFFLY1ivnW8My/XS2WNY5iZxQaVc
# DATA oUZy5hhWyqWLK+Wq3zh7DKvF6sWVcrXpn0MM641zLuWTgPRkENIgPRnPLJBes1L1y80sSG8em8dXgnmQXrfTDKspSK8WVMN6w4D0
# DATA 2vVWh+boBqTXJOu43LhwkB5v/8yvs+4L5Tk+3RfWQ4ssuoxLyG9kZz06E9jGgsuW8h6bHrfzpU64t5MJeY7Q92ZI43oU5CTu887v
# DATA Mru+Zcmb4Xzz6/cqZJ6sbbqmVtDmO/tzy1bSEYynNx5lLHfjWMARA+0Lx8aw/AmXgCrLHNDsh7PCU16wRTyfqk3Z0kBhWF6JOpZX
# DATA lm+HWnhFAbEmm9Wa5ZOJqhuDXcJkFVfbzdXQvbSEc3aZrJlFLNY2lVyrGiln9/rC4akAav3KaVRaUCebjzoIoIMAOgiggwA6CKCD
# DATA ADoIoIMAOgiggwA6CKCDAL5gEEDUBTVR3GXrNBfg0GcOEr7jHMuwFW9KfvDpsF2pLVHnf9nFj3nUlpsciIhH7KrhTX2luH1UzJVy
# DATA lVyN+sioO99Dqtt2dvTj5u6b/DpTEbeHuQj8t6Hu9nbVE1avt3NzuDaXAJDTI1YaP/UeGSUf7956rN8gPRldUXbuY9Wd0X+g19lz
# DATA jBGOjm3vfJ7JyZt8CFjbipyhO3OpGu7eogTx8UsYozxvR/Pjc3BIQkFOfirMHwXNvZKC4O2wOZedhn68pc77oaNIa+UujbosISun
# DATA jKk+CgPvnhw6RhJG1MEy5s4kbMIWL5B7P1Jv3xHLf3nZHJOSSby318+kJBdRO0ctkiRxoB/h+yemCBRQMd7lWqlt/6QNnUckdye3
# DATA l/npTZpEUMWOacgKKWOG7UMpNH4Nva34it8o3iiXizf3Cnt0L4zFn+OG22zUb+PUQk4FKNvQcXlH3x0+HsVDCLYF/XvBYPQgzj5b
# DATA 9BefvVYo1hAhSsiQimh7D4HpL3I3lPSiIa9s4k72QG3Lp3i0vSzEOhWTFOBdyUwWTATccRsfrvnMbIy7XoOLlBOvf/lp4ybXxV1r
# DATA IoOSzpWLWIETACTcKDHXtS/UnISV8TWCUVeHz9O6f1NVjS90G+Ap8ATbjbgIb9/ZPYiGNLEq8KlyrpePJ7/8pbp4ELYeRRP7J+kt
# DATA 7uxMejROe6+Px1y75Ui6NU4jfZxFUg9++UvMB2/foQgFB0FEsz/OPvTTA4yTSyrzCVtRPLIakfSP0lBufsGzfTtPpIwkzlnzYvH4
# DATA uogeiQIPpA/lFHcr9EKapum2Sf2Omcou6er4fFzUp2ldptNDkZnHZMjbsWJJgapSWBIk1vjpEROU9Rxn7SvS6iUY8amZQ7VOy8Zp
# DATA 2SzTssketHaiNk7UZlNRm5UC5BcldvM61l14dIXaxDC0ZVu08M3TE1C7DJVxMQXo8gN88LZRHMn1QTScTsLjdKz1s6ZzMheM5LJS
# DATA DZ+XhJa9IUoTurROwlof86Vo83FdKMYfosvi/I5ZOINKhxfQerLSxMVJAcj92Ywx60lWTpgf2SzlJWvJG54CFfnObEZoD06aFebW
# DATA NOn8oD+nbr3+Xf7m7/Kz2YwHSyd6V2nzd5Uy7+IHyyd6V3nzd5Uz7+IHKyd6V2Xzd1UWpNZvVU/0rurm76pm3sUP1k70rtrm76pl
# DATA 3sUP1k/0rvrm76ov6L/faph3aX0V04ZXqqvb09fnQExdDxWCdNFKRNZoQ33fI0Er4egMTeWkA5MRErMHYJN5kj6A1NI40+VJCH7O
# DATA K+e8Kg9HdVC0wiELqXrYQcBBC1B4YEhgVsRooFruP/XQvzLMwJL9Mt72VFWKhinMG7QiGAZBhClW48n1wDaQMn/2xYQctNVNndZP
# DATA ndxM6fmcKZ0UxPrUZUF5c1e6z+siEJ6W/OY5cztt8dKlsM6VOFnWEOSTh6alChcFMuNrsLJXQBz1GREL3FDe3Et3DmrjSryWer4s
# DATA J3Yod2gyDRVNqCQZQ+u2UmgNxixyBccoGUN4mswqsq+Yf8prLyLWOpJpPG/tgg4j5um8qymHB1RBpcqNPKGnQor69I597EQUKtAe
# DATA 2GQsP0kvZ0YOdPm0GPrJcxFmH2tGzmnHXqZk+tOxlDLV0hlLzlhaZixluirnZn7h3cwrjaynr6muaz5V54BlpQ/hARjSfbwZKdVY
# DATA H43RNCEDPNfI9qY0P2ZX8zhUGtgL8t7UXIwCuKUMHqspPtehOcdyxmpYFFE399G4qpsxj0hUukZfGcNm3O16wX4cdXj1cxhHCbvE
# DATA x1pTW7qDFDyeJkwruhW8+zREe10KTUTUE14nlaPEGHz7EpeE9y8ikEOjBU49y7SVUKOfTsRwYxk5ML87mgiHGBe8d5XOtjeI2uN4
# DATA 1GMHjMLHhUGb3fJ4nnIAutXovpZ74lN3T8C2xlCpwetMuR9OxIxIUunnfoyNLBPQfGUD3ihgqKHV7WmAXsG7jcykoKPRSIG3EQS7
# DATA 5G56WNjGVUZvB3KXXeYezkigLx4idzT6XdLNqfIO6G28Mr4mee8FsGuEW7wXG9V5XGVzi0oCZrEUsMbOU6lLJZ/Eg3g8jg+UvrdU
# DATA f14l10XDVd+TTBxiX2c8bUMDhjHo4rtKD/GmaROGu4GmU1Fh4FOU5XXpeYPl+dkzhgWeBUBOnyw6noKEsBbFAlWK8DEGqQkPYT0y
# DATA GWzDktokJg1s6iViGtLtXZxQR1Mw46BUB+AQBROAFz0KGT6PmkfZOJBCYvI0WZZ7qMp9kOgpMtMhBmasKcWjZD6RYk8dRwp6Veo5
# DATA r1whPpKjkgvTeY8wos2DTWYjrdXr5rXjGMPcSq/yOidydqHElMKazEv9yvzKM77Wl9fSL9KsTOM739fwcok0mpSFJcwCbkTn+zZe
# DATA MLnHJWsq6wSdjtUJo6Wc71t56QT7vlc3zOwLr0/7Z/TFP7+znxRxSW/rxPE4sfmW/zb74ejvAaQ8+mfmTn7FhMsvj34z+x8gSs6+
# DATA nX2zCLj8NyZYAk/5pTf7Dv8wzPK72bdHf+8x+vLLo3+kP18L4VIFTC9irOX3FPg3sz9reiWDMem270C5/Obon+i3PzqE5dWft92X
# DATA mdY4hpHEpjAWjeLpXm/CjByRmVbDaz+aQF1DThGbidh0qG0XMqUw6gUMb5UBny2YRGZuwKDALAz4DOpafuV93nFBfWHU9z4li5GN
# DATA KEeyTOdwuhe4bIzl0oK5OKAl18vEmj/qairIo+zNqKzm1ruq5mJ4O0+aJRmrLKSg1jBlrwk1iZEjWW5QWucOsryttlb1qXkc5g+C
# DATA /qOU1ERmNXg7wP+oZMHWbQc4bkSj7BjybAqvE3QwQhho1DAMycjHAjzVy0OeGygKEs7PjxZIlsfUvNVmybLm9LSIlsckwvEs3Rh/
# DATA ljFewyxPO7S/EK7ZSxvWL2ZU32hQP8mYfglDutTLJTlgBvSn2H4ugnC5JKkezUPpE7PnArVMKslFLHO8zhkg26M2xlmkmJO7LMq8
# DATA 8Vk9PI4FFCh9Uwvr5hzfgOM2zKD2NoFbZhzdiJJKhtH+ZHc3tvp5BzTHxhqwKB8kQgX0PkhSE0pGfrLcsMu7SzGLYAgImjAa8tqS
# DATA oV3C2onkBcozjELjhazbFhpS+VY7IY2Rg4jMhoNeyLEIPDZNeINdN3S0S0e7dLTLC6RdbjLEbDSl2cgmvmzz/jTW/ZmNe4e8dMhL
# DATA h7x0yEuHvHTIS4e8dMhLh7x0yEuHvHTIS4e8dMhLh7x0yEuHvHTIS4e8dMhLh7x0yEuHvHTIS4e8dMhLh7x0yMsrg7wsVSpBtXZa
# DATA 5GUjbLa6zxDycsnK80nhl5WSV6nVPMo3zy8X+36x6vn14juVesOrN/qlRskrN+a4lnRvaxGHOfCbZa9EGV318w36u+k1a/lKNe/7
# DATA +RKFX/3FuxWfwm5U+7Vy3i/WvUbd80v1fJVuqeTL9PpmvlTNl+tzZVIN663OIh+wTNGuf+ZXi/lq0Ss1fK84qZQbXnG/3nirUs6G
# DATA UWs3OvXSYhiNiletFD/Ll4r1fIMiVarkfcoLilEVMc036seQNU3kFjh6fkNe147GmC21ufhrHAmvzUXrS80dC6gwE99OtVGpVE5B
# DATA y+P6q2l50hQsWl6rVg3L/ga0vFonzNDywnqn2myltLxqtwbb2tDyyq1Ko5TS8hr1iu+HF07L42qfX28YsHd/zjdNRYWzl19YAWjb
# DATA IMNOk0Qv4txUvi76//CHWvjN49YQlhs7q+BvViyPp/DZkD158GSQvcoiZC8N5gSQPe2AXJlHdk6rDFUYO1X/bI9Rie00NgbMILZi
# DATA G4Eeu9UCV3E1+y7N15ydVWvMiWNywhDtHHzOweccfM7B5xx8zsHnHHzOweccfM7B5xx8zsHnXiD4HKcNpxHy2uahNL6ybkBjBJHk
# DATA EMsNLe1PPUMfQ2/Q37213V/gO6kU7+iO7BUK5vEnMq35yMOHnWv9bCXjmr9T+DSOhhTAx/Qf+FA3jXn58ZY+dp7GpTB5jHz9eOu1
# DATA hRPpKoBr+KxJUXfMDgUdqgY/abaSUwh3B6vXHKx2B6pfkAPVJ9ULf7oHrdkvmbrSFnFE/YwW5l4cd3C22GM/oTlmyyQJBLJGZ/tp
# DATA n89+Fs4o8t/nrNW+7CD5eau2Lz+Xv1S/fYNj8qmf1uiHhyJQh9LWspOqchiNmQchRSGJByGEYPhorVQ1PgGv3G9MZBHdwOz58vTk
# DATA eA4yyGRrpo2d54zQM4UHOO524ZjWB5pF9xCBS1XjV8wfPj+JiPhCNZEDuUFqnTwdsZqncZrVPO8MKmdQLVGjSyuUE6xxgjWntaNW
# DATA 2msXI2TDfbpuBmRJiXYFa2D04km8Nw5GPUtU/Knppp0DwJLG5deUDI01ep1Qs1iMAQRyjoLFauzXg/kgGHHmWGP+MuXbc1Et/pDl
# DATA vaVvpNoIhRT0fBcgXPwGbHV+0dALH1M+esnw3OWDWbT47WEy7QcTUS8/VMk7QEJH1Il3Perv+v2LkC2esqbSRHNnpqwBPtcazve9
# DATA VVGehsR3xxMRej3O0fB3vu9i+uPdcJywFBNWqphvL7IwzDbKBxEZ8NMRNcjwnNWo62knOmdBU3EG4MEKA0QM7nOWiJ5jTabTMgky
# DATA 65ikh7RWkDc4NOaH9DYGR5kCIG1FdbMclCrKY3Jg1x/VhA5T9SkZ0OTEUbJCWqoNwKLWlbJ0qaAKxOJS3n0IfIdDj8ErwzYVlJaf
# DATA 6irqAeV9zihkxap31pKmWHg61FpJPCMaT1stiORzuTCTGNUk7jO+WMYB0TgaTyHk5elMMzpeyr0ZygvMYnegdFM3Qz0+P9MPy6Bw
# DATA ExA3AVmYgGQtTDcFcVOQ7BRk5cTiaWtpKl4HMy16wYhhwwFmGLY4dhIq3T0tBTknFsmoHa0OqdBHoUxmLJ3HiS0AibGyfwB+0lRw
# DATA IfMSj9Jip9SUqe+iUtgPlyg9bqq2yakd3XqDlzbTeLcO09kRc5db06jfMVp8KjLsaFx0G6vDoxaAXqO3ZbWfgVX4pCwsZQHpH1N4
# DATA trnCKgI9ZsVwzyaLs7J7hYZuKylZCLh6r9lCAKtUfX5ZNkaol1t3mJ7VfurlmHvY1PDDGjzGWGo26j62LWPlyJ2/nSao6jDDm/xp
# DATA 9Z3tfjRocUTxYfV91DHH2JRFd74uH9N7r0vabs1hyrWtKavxtqmJEWWNoZkpXWwGlmavzkinlnMw7pjpKW9+kImqysdsPsyBuXgn
# DATA tekOZGeBTGynfHvFezQwyZiPt8lUKEeWb92LmNXUCRkmRK21LF6CQZxM+ocKfomfYCUaKXZeqxFeVzScyBAYihwmdkkmvVjpiQYC
# DATA PdfisQwUHxqpWWq5PC3W7m0lhenBMlPWoTqodbkZWDtBBn5Ic+I+++6jcZumi2kWYo5KHQNQXHZHp2Y58JRQt/Cp2qJDPdkdXiVg
# DATA 25j3VsJsH8QtPEK9Xyh1moriUSKLZooCxmVxHtlltZIT5ldzbX6ZJicZ9j4kP6ld7IUmq+BN4HuyeWQQXJKRBe9DGjNzHqvkRWSE
# DATA HSr/k4KIUXculDjZrSLuMM2Zp2GDMW5h5zyyynQ8J8yo+tqMUr2YZNNb8OOIOR8NrVrFr6YKcUCxTNgRE4z7avVU+2bgRMA2uABa
# DATA tbLSxdNs/Azv395h6i8MsQSIPflCzgVwjPs8boeQ1GV0Bd/0VNtk9QRt8h2A6NCnUbvLU6LzArkytc2+TM1NqHUqI62VtzBIDrG4
# DATA p4lw9AjZ/CI9zPkptkgCjJc1I3+aFcwvbV7D3ompiGmM7IeH7CZI61iffkktHOXdFYcfzW6pCbInLjXWkCHUw7PDSi+iqkVRsbag
# DATA DowTObGqo2StiAsKNMJx1F6ab9mBWPbW2QOxuSLZcOu9WO+C08rTbIKp3WlwiqiSVJRond+F4xhiz4sDImWJjcIJ0Lw2Suy/C0jM
# DATA m/1h9sRjrBfoX38++i+zJ7M/z75dxIj9P7NvZt/lZ38CAOzoVwCQ/QW4sKOv6PrvZ9/T37+lv3+Y/W72g3f0tYSOoL8FdOzJ7E9H
# DATA v559d/Q1/fsbvAksMnozhfGEQniiwWR/nj1xNLFngAI9lJUf7ONpK5X6lAI9CuMR8xsZsM5DO7U9MRA7MZTP2duIgcZySSsxXL4L
# DATA fXQqrM5voB4kEgl5dh6vpYq9CXOJ2e3DQ4cTs30oqiO4bJpYtkAuFiMWDa013Nd1LdW/LLLEhhMcAjR9LL7KSBeOz5MnFkwEUdAL
# DATA EhpOYcGSpRt3uw4ntmmpnTtT7E7Qb2PVMZQFsMMUUB0MeKc9L4H0eZ3E62Iq4TEXjuX+zCoHSLqDQciTX4wlvI4Y/SJk+obXicLJ
# DATA EozYsZVutXWSaUtPjyF2bAocR8yN7ucxumue2IkH9RdiUeSyBvRzHs83Xgw50Wh+SYO51Eg7D9LtVk+/6VwESsxOqziG1Q6OXkzP
# DATA YfEhm1CkwMRSFxYWidYk/W0w2PujRKhKnLRJkDxSe1UQgWiIk2M4xqeyZDOUGABGMlTvg9elYE2dlOwk1UaG9ba2CQCfirHRDjYB
# DATA 1rYiMhCW2AVT6C5Ek2X2gLIGGHwEOwCrV8kjCszEI4JznGsT1a8+dmljD9l0Mo6kzOJhOxwPE8cRcxwxxxG7YI7YRiPNhicwNjSO
# DATA L83IP53v8RxMfEcTczQxRxNzNDFHE3M0MUcTczQxRxNzNDFHE3M0MUcTczQxRxNzNDFHE3M0MUcTczQxRxNzNDFHE3M0MUcTczQx
# DATA RxNzNLGrQxNrV0uLpKtNaWLdbiVsPEM0MXvZ+aQYMb9a9srN+mf5cjHvU/7Uy3m/WuvnK8Bq+Z/5fjlf9fxKyfOLJa9eytc93IU7
# DATA /AYwYNms63SbzXp3gTAGwFel2PRK9I5K3as08026UPIaNQRZ9arAeHk+wm7ideVmNthqrdFpdJeAucpFC8xValYNmMsvZutDq1Kv
# DATA hEsCqFasAMoW2auxWCUqy8hgpfpJn7fypVyue2XKh1LVa+TpL98flCo+5ZGHzC1yFq9OiF2KdGelWu1V64050pl5YIF0VjsFp4xb
# DATA huGUcSOzOGVUj+r1YANOWdAtZzhl3VKn3q5ZnLJmrVtPOWWdRrvSqqScslKjVq7VL5xTNgonx1LKML7o+zbAfFmOsjK7yQoNXh7D
# DATA kLazSAIzIWvMWWamW6n+1KvSn1KVnY4ZNJfkqISgIryZU02lyjjWSma6O/f2UoV9gezGm7NtxPO0BuGl05XLxG/NEJ65TbvAHLLL
# DATA IbscssshuxyyyyG7HLLLIbscssshuxyyyyG7XjBkl7I4LA5XJzhMdt8NJr1Ctx/TxAZm38dbOIxFqf8ZTJrr6hqfj8JF+UrTLBiq
# DATA 1GrY+vx46/aIJniP4aIM+4eUG9cQ9DXKle5U5ML4eFjX0rlSZ614FQmkLCC19GGuQB3OggYZgpRjNwEf0sYBFXMGS/T+HGXLHTs+
# DATA 6bFjd9z4eT1ufBq81hU4hszuO+3vWk/ZEgErE++lR5WX8LWuyuHlZ+oM30UAt7LHrc+ZtDVXGU6L2LIcqekhcpXTKRYE8owiIK9U
# DATA Vzi7euVbb/AEn3XltA4dVx8IhQ6V3pwchDXV5yCgJ1rxAU47h3vTPuT7tOzcAHKicRdq+J3pmCtoMB5o6Xt1Jp7frSNwm2zriIxf
# DATA 3jaro6ApYZQ9XSyStliLcwI/kcebU8QywVJrn9MGPTtuCzhR2Qrx4g7ZZNNxywhPviBHPa0wnF3l7Ko1Ym125XK6Lk7X5aQG1Rrc
# DATA 1sXovfzNMD5A9y+KA61gTzTWILmhBjb/8uXEzoGuxSsQageIvpbRhueJPl39YAi9hVDJsBi3mLf9aG9njgQ05HWgFLSjgjDdlP6e
# DATA wSFRoqlLhp7MIGJ522IBfTb1LLIlR4wj7OVMf1whZy9+CAB9bMGWEba40mC/fWx89fNpv6ovpBCuRnFZnO0YY7uOHeU1EWZPCVOa
# DATA 4K5OdWyQUcfEVT1qoqq/Z3Bha+Ppr4nlHEFJrS+htSqni6iRc1W3KEmoVLdelr2mKp5qjdHW8k0vSe8S7UsKaPxVzNbrEsTZKFAW
# DATA s8lq37bwkdKnV4iXAM3e6AO+DteT3YC5QbNWSvg4EhUXHu7Q42gX1GdT6oWgVZ5M9/ZC9kADGMErE6qDiMfAWACqxKrSGIU50CEA
# DATA FX1N4xIGGvvGVbuDgAqZ8lP2x1PRQA8GCsHBnmHEQoEKxmkiI3kn6rJ0ykT0h1jZ2VNbeUMTH5GjhzQRR2OJOlEqScSyyvA0IjJe
# DATA MKI6hwFuU7bTc2LsZkYwZ+46c3elubtg2jiL11m8q03YK6JweIfV96BZ3MUgEw1Zxmw530nzZVMpwHE4iBjRkVuluveGMAUXhhsW
# DATA NtubRh3gDNOBkUKj9tqZAkDIw9u8CZyFJiwIHJr7aFw3TFPte+Kh/gPmBGA8G8c0dAQTPeayHT6gBj6FCaXsgGBvHGp85eKQqfQP
# DATA KaQODdUmOXBVLQycLA0IcRn2HIWsCecFE1RoivBNm9quyZDhY94ehXdEgBpQrq+YEYjEW7zP+5sUg1Pzc0ea4YWNnAIKeRyO2xH2
# DATA O2YgqJLhXDAs2mcJFSovWcF7E5wt7kbZm8bQrh5sLr6LASYgVsJd90444X6WkwHTJpjM+dtwcM1E1uPDDWCfrEvjbS1Hafp7ncgP
# DATA MWvT7B3V90NlMieaexpMhEew/kgF3U9yTMdIDLVTG11iJr2HwNBTHsIEUxsteWQZ85DUgqUddqJ2ICWo8JnIyoWabmHOwsc05vUP
# DATA 16XyPT5SbMwvxpfodN7mnZ7qkMh0nIMnmRXGB7r4efqoSDkR4CfKfB1CiU+Jf1qMNE5SVqmy4N0Pw0dMCYFblnkeyEu+VVULrViZ
# DATA 4cuw/1S4IVBbhINYO4qDhCe1wd4wTqJkgczBhthxOt8PYuqYOD/TLohbzYlJ0ezT1mPQuXCiLTe3agxwb7MT+wLI0O+i+up9MNRc
# DATA A1Rd0X/X05QLoETfyTjL0WapvIUuewGk6HeiCc/KxtRtQQhSoJCKWcM9pwhMXgAs+m5f3okOklObNi6eZnUuABR9mzog3eLRS3WM
# DATA vi4XKbxF4845s5Of9/mbxcWhpyaJjcX5V0BwZt/Pnhz9avb90T/PvvGOvgSihr5+Q5e/PfrNIhnn3xh18+8MtcnePfsjU3I8+umr
# DATA 2W9n3xz9kwrlv4KLQ9d+OPp7PEGv+g398md64R+9o3/IkHYsmI5D4zwDZGEGsxntWmFkwfMLpEdOtqEKF7jL3dYBoNwHyqLaC1kx
# DATA +BEczoITnmhWIkNGeRAFQ3Cvv56A804YdPktDn+TmWNye79s+o1VGBeHvpGkpd0i150uz8Pmb8XIYW7kqd64dzjpDc4Td8ObbGna
# DATA 00ON7/CMAMg93oqJ2x325tgSO3feDSa5cQtzTK5n2mONnSJqOsz9Sz8YD9TSVDr5jBJxRS/soRb9dLZtZS5BpUW9GKZ1ZLrAwb2A
# DATA v1lf/1YbH2k7elrYm/Uxd8QbN2ifYNDWYJuTjdUvhi/4csbp8xymNxqlNx+kL36MlupnEm0G5MtrCxdBqjHpEUJyMp8Qvf8i3cTA
# DATA 9kQvHmgYjFUmMtOlAQ2DXdDhhDIF3RApEsVYbsfTsbAp0vFVJ1yOstNLkFcc/GbcGjXFz4zBgXGu69HbjNsJ3diZ9kO9JZKXsOBV
# DATA 9JJR2I7CJGfin7KLlaO1H4nrNaTONuiGk8OMK1Clg3G6jIlmFHBbEpVNkAPUOECNA9ScP6Dm+IFjoznHJvbr5djfpzG/z2p9OxiN
# DATA g9E4GI2D0TgYjYPROBiNg9E4GI2D0TgYjYPROBiNg9E4GI2D0TgYjYPROBiNg9E4GI2D0TgYjYPROBiNg9E4GI2D0VwdGE25EpY7
# DATA p4XR+N3qMwWjMcvNJyXRlEsNr1wp9hg/U6p4fqX8VrlaymZHu9soVhf5JxVKQLlS/7lfKs/zTyrVdqWxjH/CpZQNptxseqVK6T/7
# DATA zZJXKhXpT91r+p/51YbX8Px6yfOrPr2r7JWa5c9Kfi3vl6kMQcyp5P0a3ZKnb3RThW7y6YHKfy416dGSV6YQyo3PfHiRK16F7inX
# DATA MumqhI1mrbgIiJEI5cmEz/t+Y+BXKF/woloReJ65tLabnWbQXpZWhZ6hUozI/FDsmkqxmrJrKs2iVYEr8uVwSW3utMNau3sKdgxX
# DATA ZMOO4TZhsWMqpXpQLR/Ljml1O91ahh1D8Wm0WxY7plxrckDCjqFOohmEFjumWm2VKxfOjulTKzgWHgOn0RfprYbyYnFcVOoWHXvs
# DATA 3CvRv42f2uZ2nc2HNMjjkTQ2b4Y328ne4mWxMK6rwpL1U7KwPCxVejX5kwnNUxaNAcrwKGp6/wy5Rop4LsUUJiwjryp/jGtUkt2A
# DATA cWX7c3xrjUcFUacM8+mP+ldbmGy98oC4klazQVlmsy47x16aESsDclAbB7VxUBsHtXFQGwe1cVAbB7VxUBsHtXFQGwe1ecGgNtog
# DATA 1NI+WzuvrBvNGH6je30+daEey6EPXNq1eiplVqXavRXp3muXTeKdm2jnH2/dSdW8cFjFknMZUg4rTRdMX7PMGnPywZ0bdueGrZMv
# DATA 7vSwOz183OnhlVqTF3Kq+FXUXCjNpYGbk8VPVX/iHPTSoTWHNx+E4SM+4Sht9pRac+nYcn5qc2HYV6rcLVkloQzR6oPK0X0BsnP6
# DATA vLECt42oVDtjaM95NEcK+4cXoDn39hCHmifSwyZKKRv2cjcVqL4A8bkH7PpSaSQTRPXmVCdo7MhD/bpzAbpz9+QoMXyAZMqpJBu4
# DATA wIWUK2vPvYez1oERoEPLkxEOJguZl9gLNR2H56w+pzwwRjo+1WTMKAOkh1t1QsypWcowdAGTTA9iSdSnovAiAQ8J1bnD+twbFVJ1
# DATA zc74UGd0imoI+gfgFg5ClpDHLVioIkOj3y9470Rd0xxywD30F9uiUlEdIipjr0c/jkMsWPUP5UnuXg6CRKKjiUJKrZbroKi8o7HB
# DATA myva1TSpwBL7vgqAWgdFU+pLD77BsToRD51MerRLQ8oqyQCdK/q4P3WTQ5x8520GNJ6wFACN1PMSP3Mj1b0QxwHVKW6ZtModMu4c
# DATA Lxv/jJ88dshJZ7+n9ruz2J87i/2kSMmnqAPEi/lmIXo9R/KNiOXPFRwFoudDj/fyroFIXrJ80JWX07gIPmQqcnTecEhbDuq0ZEhr
# DATA k4KeNt3DsSpTHWTix8IpSniqNFeQ2NUgpah2N4LY+OpYHgYNAFvoNLTxttefDqJhPKUporGJhlTJY4jYjMJ+H9LuGEN7SnGd7K9h
# DATA wXu/JXL7ZJhg0zW0lHpkkirMAfNs9NvtaLwJA43v4sToWLwHu4iCoNhR5aVaY5ldbPLx+ZGQtyEcJtBSDxKWUJcWojWeB5CwHq97
# DATA P7uhvcy735QWlJB5mfBSdMF7N04m2v4TcSFm/+hY30QGSfsCewnKN9RfwzaAsD11I1TVWTZkPibPu0iM1TM4W83ZavbI4JytL66z
# DATA dTVz8mlKOL7Li5W6PisBNj56bUEpIa3HcIR9aLdJ+0mdNzl2IzBgkp1o2nFY8O6mYoA4hSMqbQbtw2XIToPA0g9knyb7DrpR20to
# DATA ut82npUWbyVLNQNFc3FDDUhOsTg+0sYva32IyTAYjzVPiA+X4D3w+iwxEtUZx0XapVrnRiXlT8pPpjxZ+scUiGiucI4DOxJyOPK0
# DATA cj/F/b6VgqUESLN4ztVEPr8sWwLUy607TEdpP/VyzB1m6r7D6jNGzH5fL41G8IfGypqbv53sBm5V8cHqe/bY7GFkFn9afWeL7TTW
# DATA yB6LlaLvvC6pSvNBxmPtLZQVaNvPh6Fhjatwrc1oeT6Dccc44XnBX9zxKgetHJgDSfHOYNP6ZSmdq9B4yjlx2yRgPsaSlyM22O5A
# DATA xDEaQ8gU9T41W2Gv5ZUmZ04kRvOYmWkNUhrGBnEnZD/+BPYsDD9twQlKyXYmwgFppDpDFhrSRvbE+wUNuAXbv7qhL9Uz2+TY0sgm
# DATA xWSNljAD4BXL3dyI6BnL6Tpvy56oeNLKd8ISur+6hHQ1lkK6P2IfbLaEqBlzRyIed2BfoJXZI/tH3KCBJ3VdWf0WO9CsgeB5WQUR
# DATA qdUY6qOYcqB0sYNRWSlnLxs7BVe/YO5uWjB3g3GfRWWD/kAXzP24yzDWIY1qrJl6gEkejaB72blZwbu9H0eYGVPeG7d+znZ9c6mM
# DATA qH/B5KyjZomYHp65POyIX1p5pH3vCcvjr1eXh+7FpTz+mgyWhY5s2m5P+6wmi0VAdZJQNQ49WVUsPeqleCUB57FpyCh4b1HrOsxR
# DATA EZIZEkd9UTkecC8WDwYi/0zGxUBYYvRThBw068VnL6g0RVe/mO5tWkz3pq3WfH/2KotYq94sHH4aH6Y9mBbjKngfRjTd7Uypo9+T
# DATA pSgjn6xXhVILD0xtyqt2MBU63pnLwo721e/E3ti0E3s1Gnd4x8AQDiBqHEOr8fRE8bo3HUSdPBYKWWJclQePOgkb9pAWmsAy/zDQ
# DATA XOp0nd/m7aGETW9HIZHxpLZNQAsZ7qEzl9Nigk5VWln7T7Yx2vafuSJ5f+u9WG841BrcYvKLxc1L/wy1DGjGguzQpawWTi+GifZM
# DATA e7xSFlrSi8MMCu3/mv370dez3x79GqwyYMzo81ezb2a/n31Pf/+W8Wh/9Bh29u3sT0e/XgSj/Stj1J7M/kTP/s6jvzjA2bc5CnH2
# DATA B/rG6DP63w+zb8xLbJIa3fTn2Tf4pDhqvwcVDe+X9/4w+8vRPzsq2jMA5TbbHHjLazw50NhVQ+aGeLGQV3M8M+JtViFMPM0CADQU
# DATA 7gSWkaEOQOAM6EBHoBsooivV4/GE94zhua4sYRmnADwda8lpUJZHUxA73+HTbF8fdxGXTU+bL5CLQ6jRaBH0470U8cU7DPnl8xzu
# DATA 690o7abfiCYWvuP8GGowpdW5DdTQWEZwzgaHTzu+tM6dn/auYMC9FhkX2NFF8/4ejTtmepnTRlYS4zAUMhKGLJKJ7k7tacX8RpHG
# DATA H0MlJUw7J9b5ypFNJcuR45A9i0yY1ccEBlREgtfAYDVZYKutr5erjZi5Vva0AGvro+8Aa278P+fxX0PYTjHsvxDLe5cz5J/7iL/R
# DATA gH+C8f7ih3upiNmkm1H+ajWfi+C2ZRPOgyRniIGOmVS3DhFSTs4wjqfyKonrRIBOySDAwpdZevOkX2qFCVxa4RhLk5xoGqjTYwsq
# DATA ep2oa9hulOxDT5FMNmS2jZW5xttqcGSFDAr2S4TtRxibFJqM65hwr/jUMO8EEtpclPAeqmQiNC5emg2TiZgKyJfUcripKGagZ02m
# DATA FMIgGE67+Dy2jQTleYWfgG2a8WE+Hjpkm0O2OWTbBSLbNhhdNprobGISX6Jdfxqz/qxWvQO3OXCbA7c5cJsDtzlwmwO3OXCbA7c5
# DATA cJsDtzlwmwO3OXCbA7c5cJsDtzlwmwO3OXCbA7c5cJsDtzlwmwO3OXCbA7c5cNuVAbf51XK7XDwtuK3arYXdZwjcll1zPim9jWxV
# DATA r1xpfFar5ss1r1HO++VSn/4plbxG1fOL9EvZ80v0qZYvlfu1pletec2iV6p/Vq7QVa9c9Sqlt3y/+Vm+kS/XvZKfr85ladjsljqt
# DATA OeiZX6/UypVl0LPmYsmVil6lWO1V66X9cu0t+pp9gQkrS2ErUQpKtapX9/N+Y5Cv1L1Kw6sX836dvlS8Ss2rNejLxhHzywsxq/qA
# DATA xNU/y5epUPPIi9q7FABi2y/ThQwtjndyZl8Wduu1FZg7VYHb0ZhP2D2WSl9K0W9+nUFyrGpQy7YAEywFAMPGk6eLyFpPHm40stW+
# DATA 2+Xvuv9lOVQWfy03qN5QGCfExnEz0tg4aZEWNi6sNirVahYbRzdVSrUMNm4OJCfYuGanmWLjKu1atVpPsXGddrvVTbFxzU65WQwv
# DATA HBuH9nc8Nq6sjQIxCfQzK/hxSOacf7H6U69Cf8r0p1b9qR3EHC/u7QFNJSY5bAVGfL33WLGDvtoxt6dJ1WLx5rwzT9w9ucb+QY5X
# DATA yVasiKloAF41+nzTpYJCxcoLrzzOBuPp/RQZg8TMl7CrWrv4tJczy7RTmVSiP35Vm/zsK4omZGG1MyA77cOmfrm0gJ8rrubLmdzP
# DATA 2TmwxhQ5JoFsJTiOnOPIOY6c48g5jpzjyDmOnOPIOY6c48g5jpzjyL1gHDllcWQ7gGhI4e/C3vt4S9ocJfyafIciDGcDm5gfbz0I
# DATA xlCh5Uc8uRnN6xpfoGrxBjbTbfs71yg32oPCx/Tf8LZ1Svz1D7LH8Pjhd4NJr8Az9G0O52d+oYoQ0uN9Sw6Np8q3kOIy3b5GzaXH
# DATA VtwhaneIepND1PbRJneW2p2lXqOX/HTPWMvR4Jw+67vkpPU9cy5Q6kguq6xmDvXKgVUlyMJniWFHHygdZjnJG7LKfnp4chQcYjIt
# DATA hyehtTK0Tk5urIH8hqget4QR1QGBCq8OTIeOjsDpHm+ie9wOkmmgZNPwafWd6FIpa3Hrh/Jx9b3UwXbimDP6ffn4LCggp3lxQhHE
# DATA O6tFEHWuiggiGWXjww50iILhfpCkCog4OUnNCwri7ZjdJtPRCOeesdEAh9G8schCJsBzyGF29oJRUwsLHrXqCEeH53R0eDzsjA9z
# DATA Xhgkh9xQzq57OJeGS5OotOrf+SmGmpqsdKphO4ynMCPTsmlPkx7V3JBFcnEGXY5QByJXzWZOakTAqoRdIhgGFFQP3Dt0EakytdJz
# DATA 4OPhU9QP+EtbmnlyJnXqNAHPQMF8uHHB3KOqnodb5RAa4JZyKB9szlGJjEJuPdxsdANhkAwKjvojNBytG4pzhFCsgmJ4OGLbEBlu
# DATA qWmI4ADWtmR8i/q9eMrSo2fXd80k5dJK6dSd2zubdm7vRtg5Aw2P6dhSRqYJCs35sCtwEo900+lG4wHESacjTxVMPGYJNv5V1EsO
# DATA KFHjuCXd3TjEV9YNmw57ZFRB3cCW8ThLkWRifmklYg2SJyySB6uLxAy3UiYPxkHUF72UgMwaUyj0fQLjBPZbLDncoWkPjDxUTUPD
# DATA HAeqOSjNasCEtdJMqiSRir2JCEv/UNTezlww2ehf/bZyf9O28qHMSWmCGo2oCpuCQe2G5UxTd9kiBMOah3GejkLVY5TweI9pPni0
# DATA 2JirkFmJaIYrkfAJi1qjdOE5PXNRzMX4xdU6fh7kRPTjzrvlvFubeLfsKua8W867tbEXa6UT7GK8Wyy8ZQB4gbcXxyKKp31bV1a/
# DATA dp3vC0caPNsDtuDUEropNoyofcj6WsbbpJZnGM00xP57nqiqhdLt9mBHub10w5RJKUpRQjXPm64svWJcPyXeXTtGz41ebBCxgVTi
# DATA bdWDgLe86o284Yi3Xhf81Q4yXkFCLY9VuY6MalnWT6ZuNDHTDy64pnxF6IXd07nh+V57sNqP5Req7ECgwKJwTHcXqpn7F3xZysIy
# DATA jkLZdENBvK7lC+d6WctMQvlRFPhwkU6V7L6yTZf0kjTxSMyzEY2HE9mQfl2COKMBJEYKBiOrvdlqlg/G4n4VYiz6gQWV6D7rNQ61
# DATA lzYnMwa24dgrEuwFkey6wpZ4wUjR7KHgGchdWk8LHhdajgc/C8jC4pVpkNCrTLR1jNfBmhpFQ8FYIUyyiI0EIRYUWUENh8Yg6dg6
# DATA lOYpwnwBFCjtVcRkugd+Le8USNcw1bR1qCUoWa8ylZ2csoV66JntAnpP3IhtGI2XRVY/94ZnOtQ409OZnpuYns7WfH5tzZXW4RVU
# DATA q+YTHeZ0waIZ1rfM0DdhdnKsQCEfh7JMmGgrNH2IZZe487166tZXX/KV/5ZzOrdeph50vmHpY4EI1xzhasgJP+vMolwI+vxtXoR7
# DATA /rieNNN2jMmCvOtw2Bbz2+hf3Xp/4bQf7+CjQlwQN7ee4i+clg2ExdNjK9oem4ODHwSHPH2BnrMxzO7wkp1MjoZmURD+xD0KaXQo
# DATA y4sydwKNcBTs89yl4N3j5ayJtqDUPco+Q62Ey1iccWzwzK91BVgPJytN0zo2qgTzlen1x6M+Qk2ix9i6LsuQUr0vHe5x6cZTiimj
# DATA CrUf9vem1F3YsLJ/O/r66FeMJQNB7Fv+/Cegyxgb9jsQxfDL0deLlLL/3fz41ey72bdAkf2FL/zu6OvZn3Ap583+MHvCKLJf4Ttu
# DATA 4Ncd/SP9AYjst/Q6gMy+pZ+fMMrsOwrge/x29CUF8x1gZUdfehTGE7rwj7gINJpjlz0T1iHSxlMv+ENYrlzX3hsgkgbjR1jlC4Zh
# DATA Dm4PmpWOee44CmT6g0GGZqg4Ks1rSNDL8KZDDoy1yadRn9mo1KID3s1JE8tgIpDUEFv1qTNbSy0TmHQoA6WDltm2otVhXDa6bK5U
# DATA Lo5c1onkHGZi7nxNXeGKukAvw7hn7qRKJzVxfM7wMp7nRwlvQEBz4J1hOqqOYLZZqZ07xUx3Nt2Inwv64lRK2r2wM5VtIn1hx0Py
# DATA g0HO3It5rPbq+dX8IBrC1g76VLmxj+Sm9vQyOkOssHFIAQtIIRqiCxYzUFlG0ib7Bt+8adVcbeJkm9rTwpetjbyjlzkL4NwsAM0t
# DATA O/nA/0I4iC5z0D/vMX+jIf+EI/6FD/hSHzOJt+llV6L5XAS3LJNiL5Q5eiIeKaZwe3E3u2+Ps2HSo1ju8boJGl2EfZrGMmLE0SAY
# DATA ccLlteij5NwA1U5Ql7DUopFJsl+TR1yp954RZ0s2xJZxzqlK4VF2TPE6GfABBBF32YE2DKgIEsTS6+DAD17+aBgfyOmIjtpcCmzU
# DATA KOSi7sXTMdhfzKCKWlEfWQXrjkErNB4xbgrGgmggMJ7LnCFQIKdhvBw+5ThmjmPmOGYXyDHbcKTZaMqzgX18eSb+aSz8Mxr4DmTm
# DATA QGYOZOZAZg5k5kBmDmTmQGYOZOZAZg5k5kBmDmTmQGYOZOZAZg5k5kBmDmTmQGYOZOZAZg5k5kBmDmTmQGYOZOZAZlcGZFZqVKr1
# DATA 0mlBZt1u0C0+QyCzzIrzSTlmNcqTYqVXqzX2y83KW7V5BFkprLW7izlZ9CkrK71qo86fy4CMqc8Vylj+3Gh4PuVwuVIc+I1inv5V
# DATA n339eQ7qRTnf6ZaWQb1KjYUolKoUhWLpM79e9HwfCDav5BcnPtzGjePwYfVqUG8vfVO1toBD8+tVcMm8cinfrHh+rQIIml+ljPPL
# DATA TH6rNI95Xbtcay2nlVkQtTymAwEE+qVGe80lIDOKSwoyo0gZkJng2NIWUCl366WN87e25FWlYj19Vdn3L/BVZSGyyatKtfoFvqpa
# DATA slPVKF7gq2qMotOpKp9zBp4IKsddmobKSe9oQeUqpVq50clC5eYRckuhcqEf1jvVFCpX7dTCRtlA5dq1dti2oHJlem+jduFQOdld
# DATA mJdlBj3MlXkG4enVKWO7NMT8s5+Zh8K9GVJnHgW5RfpbZRn9Df7P+v5Brib+TxXyINgM8laor3Nr6ulZGuj8Aolt3uvyWfBsqpLJ
# DATA hMPiFitcXz9pNagD62SdXiezwzx212KpajUYzsqqNfbcQpyz06ILtA4dY84x5hxjzjHmHGPOMeYcY84x5hxjzjHmHGPOMeZeMMYc
# DATA 6kI0oRn+OIAWO1WwmwY7t3vrczMnGSW7XE+kl+Lzy7j6idXypeHv3jLNPupu/4gfVQ1353PFpdPKRRBDlTNfjDgacVctxuXNL+TV
# DATA namsPe/aAf1McHe4lCLwmEsnSzr2vXl/52d+9ZpfRXR0aLckgNaU5osoVBMzlptlBdphGHYS8O70M4DkiQxBYrSXuuGBdCAjOZUn
# DATA Yl90iU8wZpKDjMYpxl1t1o/xYskqWXza5gndTkEWH7a3g9x+LqJCCK4pQ3t/52fbETWN4iu14g1/J1fEpi9u9Vh/2h3s3toe3Nr1
# DATA K5XiKx9vvUdVko9YcqjIIGX4cD51+zHNWQfXa8Wdn5YqOzQD67Ce1XYp9/FWEXfzY/qZwU/pxsWbbqY1R7IcNWA74VirqgPn0S7H
# DATA bxupZ9Tgf3z5L8jY5CauXNtdVpjb0cvZQnzFr94o6tzkUG9+sVP4NI6G9CyDCyXS6uO1Ja/sRsMo6SlRVL+qCxOnZcXhIgDED4ZQ
# DATA mRAcAJ5n6OH2XIXJ61qxY1cLajxcj0y27FAkb3KBU0nk9ayCnn9lncnILQ+NJw3nc4yDZAypQ8daOUOLW+iQNVtRVzoz76LA9Xno
# DATA wuQx+hkrjhL2fR2mfogGXIRlMI36IJpTinBKEeuVIqxjik4vwulFnFgvYqVO6YXoSNydTtIGwLu2tKanjOxGVOIqyhhdho69GCsi
# DATA 4z4WK2ZOuR6XUt16fb/pvMwFI/RebN5QC+ZKuH6FHr0acFmRfoKT5cxDMsLe22rkPU5J3wRjopReSZX0K8VlUvplW0q/XiraWvp+
# DATA dbWUvmXQIPoccZqY0KyKq1VWTj9zs5VvdhALavkcs1vlorY/VuvqVzielerxd9Y4zNqSMBe09/UBRko3H0S8pYxiYQah5dCt8ovK
# DATA mZQJhUkDpylbbtrxMZ8JmXJ6Nx3PeCiUCcgt6/JcgZzPa+9h3OQWb781vXoxL5WDjx4NtGPqJjJvzv6U4j3TcllJR5CeTGECnl0k
# DATA wjvw74nUjTJWtCVvK2cYjZkOTegsuz/TybMZBOGPzC1KgJeqMGvPQHKG9TQYbsBiDppBsEqDJis6Y1PBFvlfyzlhkoGZ+QNGQr1C
# DATA wb4tPQTZELBj+QbPvrhF1sJw8xI3LzlmXpKxP93UxE1Njp9xPFWJO4zxqOA6Esicfqpy94aZiAjwgDWfTFuj0gsSFrmC4BRrjhkR
# DATA qpwopw0CcVwaITQt1jA/uZhDL2CbjY39Fh6tbYAJX/NDEZ4LhTALVynaNyWGKnRipjTM6KLsST6bIpp7/Ns0OaQxd8hML0qgdBY5
# DATA BSGS6ZEeaBlIz91F8kgHOurFk3hvHIx4qB6FMKSVvG80ZukxSWJ22JsEjFV+Nx6Lsq4a6+bhpoJItiw/Sa2YIxYOjTsy9G0HCoOM
# DATA bYKqYxPfPVanDoAihz7cbeGnCVaiF9h4UXjIQRhgqTX49tbFPuqwVbc28vPGo6TAIAUEIpwYgjBU/CcG9NxmQTiFv9CaxKmynrBs
# DATA s9p7qlha6LKFT2D12oHU3zVpuo0d9sMY5Nb5ZImZkOXGLqgqmopMZuFduPfVm5GvZLb1QPBVyAbJAv4BwF5EHmvJbZZtg1GTQyUa
# DATA SlLAvIP3Np4mKj9UwBHlw+39OOqwJDWrtAGgIFlKA1TMxNgBpNZGfNKNd6csn9JzrP9GaCLKAS6TMh1nLKhnhKvjrszCoEM3GMQd
# DATA adwoPL5sysrTh+fibhc+dV12WsNayjDnjaYtslCs51h/jhth0IEF5I25DktlpbGL4cX8Sg8kdhp0yNJOqE2uS+J9oMEV3GuCQcRK
# DATA Ighl8kLqGSJoe1F3R2kd0fPdab9/qHgrKqbsxkm4okq6BxlSISsLSp9w0IuVOiJ1kNgJSkU87qEdSoGhj59H1Iph+vzZ044W5mzp
# DATA jdWgnen8XJvOJ2WFPWV1aHvP/3pY2AOMBBp2yUaV1Pf1tLCroyb9TEiqHkeQSPf9a5bXeULFsgrZ580Um1ccX4oUU+43VvNGofIu
# DATA NDKCpEYkYtbEfdsdGo50J3brPdYuEa4YTVVYn1gmTfQ++h33vBGlljN6D0hmD2GXC42M6k16r8xMYNPK7vQYFl4EKbJDddP1uL+q
# DATA eYq9DDsX1ZenFsEyB+NaTAhcsYbkvKA/DguMZYhHY9ToJDTNTBScAzNdlW02ZNgPcBfZuRlvK9ncEC22tdDZ0uYppOTUlEXJtYG7
# DATA sM62YOs9b1ZeijU7CFtK/Nqmmv1vs29m/54/+vvZD0wZ+3b2/ex3TBejT0d/d/Tl7IlNGDv6GlcWAWf/Ny7PfksPf8OIsm88+vKE
# DATA Ln5Ll78HmWz2W4/v+QMzzv5J7jv6jQKZPQFJjV7wNf37GwUy4/g8QZyO/gEMNOad/W72A/1A9//Rsc2eFVtWGjkanhZf5yUrQ97E
# DATA OhDN4URdnCdvMQU3QatHHKmVfwCVRWbIi/co3mcvTzBOvUoWCRHNYy3K7K35aDicmW3Tph3FZdPMlhTMxRHNxKeSLLxcXZ+/XXYQ
# DATA mLvvhQmNQG0ZsLmQzhltJu4l0fOHa0UW/pha4MBmGxXeuXPNbnuW3nk6MzA1gBeNIaQz7TOFo3WIv3GaQrnnQD2RCIqdc+fuB3S/
# DATA aJrnNKdC73cxEBO2f/YBL/boYn+BZ7ZhzVxt4yw2u6dFN9swKY5z5qyB01oDGmt2OiPghXBqXaIBcBHj/0bD/8lG/0sc/KV+LuSE
# DATA hTp7Ki3oIshmC4lkuhllVbIYLTDOZFnZo+qJmnpDQE85760HD+7ez6mDpWplmEuG94yOyX7glR1OBkZoOCVSmtJYlaX2POg81WPu
# DATA pngzUxU8ymsog2UNAKQsagNzlhoBWcDZaBx24BvJGgW2MZDjZorOwoOBMWwr84CtAnCoxDwU5BTHP6HXpHQzdqokhwkfpVT3tBzf
# DATA zPHNHN/sQvlmm401G018TmQgX67FfxqD/9zsfYc9c9gzhz1z2DOHPXPYM4c9c9gzhz1z2DOHPXPYM4c9c9gzhz1z2DOHPXPYM4c9
# DATA c9gzhz1z2DOHPXPYM4c9c9gzhz1z2LOrgz1rVpq12mmxZ+Vuvdt6hrBnC+vPG6HPOHNV5jElTGhblVLmsJhfK2VzvSwsJ8n2Ribj
# DATA Oo2wGnbn8E3lRrUqqK55fFNFstiKh7xb4iHsqzQe5flDa6U0GpV5bN0yXljN4oX5zYZhUGUIaT+pdBp+vbxYcxoVqjqNntQ5K3lB
# DATA rdVsB0v5aeuSVxJS2gUlr2TRvDZOHj10bskrC+PrgpJXVk+fKHn00JmSVy6VrkQjKZcbF9dIyjX/DI2k3CieuZHYyTv3RpJJ3okb
# DATA CZJ31kZiJ+/cG0kmeSduJEjeWRtJ1W9ciUZSLVcurpFQLM7QSKr12pkbiZ28c28kmeSduJEgeWdtJHbyzr2RZJJ34kaC5J2ukdjA
# DATA 1mLDq1Sr+5Var9ys7OcrtUHeb9a8Sm2/fBxAdXUjOA0Nky1dQ8Nko9miYZZbtVKjehoaZjEMur5FwyzXwkbF0DBb7Xan07ZomH5V
# DATA fr5YGqbazCuzO8vZo5bdDB+TJ+xkottOtSavsS/ZNpEJFfPXxXvmtyosLpk1eMms0MBWGVk0y4SqFszXhlzj1bPsY3oWuHyzYXo3
# DATA zSb3xsEgs0Z3XHLVM0uW5xdv0Cv1C3m+eHfqRVy1Q1Je5EsRiStgIRAsNSyiPlW1yy4XNJtNeGBOBu9kj9GSVLHbcMH3vLhdaCX3
# DATA 09E6Ha3T0TodrdPROh2t09E6Ha3T0TodrdPROh2t09E6z4HWuYjm3ItaCqCI1TmYngqOqRlUdOW6X6w0qvXazcycRT3Gh4fxmEYc
# DATA kmE+HeHKNR9Plio3FRvzdXWMHfoBw0mvf2g4V4xIpJhQvXoD+/u3S4xFfDN6VZCK7+CcuZxSHvWniQfBZk+9iJ9VUVr1/G2vVP2p
# DATA eVsqtCPzUsqD/ZBRndsUh59hjX9nWUg2y9A6Z+oEYZwgTEYQZvHQsVOHceowp1eHWamkfJGqMbqzhhyEtBcUFys5YKMN77yxJGSu
# DATA jo7ZZQANZahk0IcMZKzCwVePAQnqJzPdfJJBtsGNsBQk6FscQb6pqO80OMHVNEEznIMlqD4jbBYsGWFQ1Enwtv8mevU4IKIVnEmK
# DATA fc2kpnp8WkonSIZYG+gB4BUVk2D73ePjq58zkTUXrJhulukbxlTbQdxOIZQIyZHUbqGuaxSFx1WXNJAUPJleMlGvHxfz2ppYr4T8
# DATA mS5AT5l4PFSF/MxD/5aR/oyFGJreDz0T1TFheXDz6Bh5HdgGXKTBgOcAvDzDgjBqrtmmSRWrRTPUBHsjaXqT8w56VPnIOBzvhVZo
# DATA Kne7XeprW9MxfBt4jiZX4xAKTdFEC/wof7XMPBKW5WYlJqpSh2Igsw6mXc8K3p14wG4x6vpySqxn2DH6T6nokprMdeSJYKx0kVJb
# DATA JoXMDihe0zH7VpX40AbUwOdNKcYxT9xEYMVEwNn8L4TNf1LSyVVRirR3SqxHnrwZ8Ygpaom8Hg2RuCGr9lDbGoRr2SdPT17y2VJX
# DATA O05dem6Px0WATxYFNM8bfrJMh3QpACVTdnpLjFTkZYC/N2DPaxNh6R2s6rn2jlfFtDaGxgnlvhX5j3GVEQsOAiQiGp/BRMpcmZub
# DATA 4DDvp9NujVd868G77+S8O/fv59Q4LO2FhwWl5Q6IpcyLRGhxBJXQQCupslIjlYKR/YySdN6gwXbcwKMJhu01RMX70hnIhrf1sMjb
# DATA ViRUJdYpug0l0KGSR+XYcYIoYZ0QNL9w2IYi6DCk+Ck91hzVXqquPb3MJvKsWVXWtWjObAdyTNS14KxY0zraCqbIBrc6YBiKP0Ng
# DATA pDD7RfueDejxoZLEVLEseHc1pwYx59Ux3ZEFXjeI+tPxOprlPQkGC1ereJYvkAVu99fOBnc2+FIbXFUS54l3nviMdbfSeL86+u1c
# DATA pzFSpzjnwBNPofHAi68mSrBxL+ZBMis+rl3o8/Sz6Qg4wYL3c+wRPzSIFrqjM21DRGaAsdhIGxt/OxON2d7ZWMg91S2Q5omvt17W
# DATA ht99HPPmhg39ikQBsGXGofqCl68bK3EivfdkjI8izI1XtcVZT/bGOKYxmBp2b+kNH8iY3gW1ecUtH8JkQypFi5vFpnHrdbzzun6/
# DATA DEbz0VCGqjLgjMXDb+rcek1tTuQanPMwrHSp74+pzBj7SVVt0uE71RiR82QwzmmpbXDugClOehJuR0VrRTzeDYZUpzq2LWgiczuV
# DATA wJ/7XaJgm27G/qISHYcQ7+bFA215HR+Rn0fjyRSK6iwlbsVBFTCbeVxbWVKe+5Rx3DeReX/EiirmBqrk4YRV0kc8eFIG9fu6qidW
# DATA fK6rgrquKt0KLv167Pd9beeleS8mX9AZ0KCvZzkp20criStSe9KLp/0Ot0sxZ4ew/LDxHFMrUVeXAi54bF+SBdyPDwccBNnn4FkH
# DATA EIe3ZOjBov80bvHAqSTmp0NmIaqQ1gHBh/GB0ivXpnMw6enofzhmOXuq9x6Lm4izm9dbtN+Ync5kjVMwgfY2o5eizo7vwQ/MSE1t
# DATA XCChAFnUt/PECKT6IRzsNJyHQ31vR7Ee07XBdYl5V1zRKj2BiOfDr27c+8qzjojp9YyUq9AL+yPVn8mCp9UXsQw+DZRxBqowCoNH
# DATA KGHpMVH3sGbZCQd4gT3DUmAFCkXmg4yFRyuwp2bKjrHB52b9E/UzGmzIEH++bPsvvvjki4+HWy/91fP+H2V92H+IDiMaTgFVHR2e
# DATA +zuwdlmrVP5KrRvP/esXq9XSXxXT//6q6Pv1Yu2vvOJlZMAUbY5e/1cv5n8//vGP702FENGmDiTq8DiDSrGV8F7kPGM/0gri3Xnn
# DATA beo1eJmT2nfc7/ASPj1QoLBeEqkUsm33+LCN/v4p2Yf6c5y8xKMXOv1+1PLU5bv0Vd8yNg8m05byz+grOJKF4UB/n5Lp8tJLH967
# DATA fffu6/ewgXpra+slPmPzktpg2ZV91exs2qbJZCe80U22dng3I06GbIHBd516xeug+l5v9yOawWzdfEm2WneTAvIBbr77h8P2Nh7K
# DATA eVs0X29sWTtQt9gplEfo+TS3tnZ2tH+pED6OJtv+zs2X5vd9ZqPG58geqofoDdQ7Hgz5zWlAYRu5lfM+UpFZ/u5Pci95nvf5RE6R
# DATA 3PB5u0NuEDx+ddrF3ke/Vm5Uco/Iyrwf7Q2D/o2t+2+/+Tdvv/POVi6ZdKL4xkdbdJ2Gh63c1iga4R/1/ZMvdlT2qI2p4XhMQ88v
# DATA f6k3qiYcoH2BF8tl4+vqLJE9xLuZ01r6+Q7GgkmsjlWo/NfR4Adf4YI65JfgYBRe/yM5PFSIkvtBN3yb7KI9HFLA7QXk1x2sZO/g
# DATA zrlr3stecdnlW3zaZmka9BUV1wMYMtsqvvNvpPvTU1vzQXlfvIRK/NJLNIWGm/Ih0422o2EyolH4oRQ6T/53bqCIkQW8go5LsAH4
# DATA Q4GtiQRTqO2t/NYOfuiHw215kBJS9Uu4hifHYQH7CXgb8fZ466Pb+f85yP+imG8+LFy/8Z/yn1zbyr4Q/40DTOV+joS9juLf3np7
# DATA uI/TPlZPws9s7fAzaiDe5ZaeScyOToTcwpVlm2r+5CFO6lJMK97PPGzoVf+sjwOH64WP22TrJjKRVDGAvTnuoDdAf1Tg3Q/b6p2o
# DATA Og+xv3p7ZyeTpwnFdBIM26iK/HjOw+kBk53q6g5VO8/fKHfUVFdhTMOxip2+vqvj+VHxE/lB34g933ITH0rcertDxbKlHg+H+9E4
# DATA Hg7U3nD7PprOdaM9uvfzL3bkyuvDfTkSZCd1vhIE+S7VgE8+r1W+oJtNLHZ0pbGyxnr5XPZYv+yoxnOWTMJpaDngwl8xWZdOIxra
# DATA OZC+YrEY+f4cjt5yJLfIzsPTEgxfGM9feFwszl3a3VJ7VuRa+r7lyfpgmExHGK5odmFFUyUK//Fpz4eUMukpeMfgNr0m5/k784lZ
# DATA 3loffmI1209+Rk/i1OpxMdMZblcfes6KGWd5gYbHcNhRB1BNe50OtlHIuKVAkw3q3vicH8oe6xCUPfw0Sr5UrW3QfF+3orGsCf8E
# DATA a0twbHgDxfF6LW4/wuka/EOVjx4cH/L0KSfz5TbXR5xkQMGhUxaYHpn+BRUkdmBR36toebBlMKdlep9aJLop9DO4pPTMHz5olgzF
# DATA dDHpBdh/Jc3V9H67FNlhyBfFkaVMl8KDELZLMD58jYUF4/EhC9tFj3e36MXDoD3FgXIzkqPzpqlqR9+cZiCV2kNlxXCvam7Z8a57
# DATA W3ZNM49on3mM7iROCiCEbetwcrjy/sMP773/3jt/6/1Svt259/rtB/rL6//TnXdyXjEG0sOEyamjn7sdDi19BXVPBxJ5am5hMMjW
# DATA RrmmBkq0w8KnVHDbqspc46aZvmRiJ5wzWvHUdi0rsUAFtv1R5jb8t9XhWoLuUp7Cp7y4d/HR5HohzfVdHPaCdVnAXxUakHrh49xi
# DATA 0Pm8qhIcuu6vbuBp843fZsxpeTlNs/OdcTzavQ2La1m4iV6iIft0dxjTew7ymPlGAMkkEgqVXB4lt8U9minInaUBIpZURfCktnl1
# DATA KLrV4DvMFD3g42d8UQZ2NthPcnAWTKbj8KFsodx9MJ6qg9f6o1ifu+ViTtZN+fpOtiCtFqMKVRtR8FONtrO3bzZc6TDnesCVLXSz
# DATA bpItMS9in9jE7iXFvlAW/Xx9tKofG2WS6cFkErR7dlw/WSy1Zf9tmuf+2kxXJ/OyBvbm+f1x53M/VxXLgG1o2J3Dybb6puzkGyfI
# DATA W2uSKZFayF6WA0hfYn7tYstHf657oGibjF2MxpoiGg+kfGgYa4fZ4vEkm3atp197/efvffDOO8eWHD1Js6RlT6blVdXF9QYEHHbU
# DATA DAAj0baqxjwpQs+tZ9iF2+M99urf5V9U0cltOMv3MFC/0xwgr4xuSpPee2FVjFXPsAm/9Am6DbaYepD/waOJikSmw+ZzG9vpZAb3
# DATA FVR8cp584wmGsmYfA8Ppvc7/QIjVBPQTNeJff+1Vj6edCaNBVVdrO6wL3vsYtAOP0T0edi8N4aVsezQ+BSMyauYMkfvs3H8ds7Ct
# DATA 92Ls405rZNv40Ft8vRuNB2FnC2VEFe3hQ5gDD8l+2/W2Hj5EiT18uCWRluK7oq7EMU6xD8KLcPtt5v8r1Uv065z/r1j0fef/u4z/
# DATA fvKj69NkfL0VDa+T6eCNDie9eFh+6cc//jELdwivFosvsjCGNQas+GK5Ih6FGnqrN3Dd02aUx7Otfp+6hTVeQSxT1Cr6G/Y06c+9
# DATA IIFvUH+NoA82tpyAp/cnygqi+dqbTqK++cZzCPMt6a/2QlJ+GIdkMLb9kfP+yUlvLDA8c4HaW8Z5ybGfjvsUeelEdRLoGs8DqY/h
# DATA dRRPJvJTyXYZPdOBVI0QlN+37b4O1jVNf7zWIReRKRg22rGiMg4/DdVSIPJGJqAJl5t+7wejvXHQCX8O4QP94sW4mCGKsklGLmwo
# DATA 26ZpUpJ6jqSnXZIQfZt6lGV8UKT6ORn8LccNT3j4Dst5w5NQbBDd4g1VWzs6PJlkjNhtqjwA2PCzKzMZeccEB2Mmei7FQeuZrvxU
# DATA iJKHyeEA+2W2LbuSk7k1+z9n33izP8yezP4y+/boq6N/nv2WPn8z+7N39Hf04Y+zP3lH/zD75uhLuvYH7+ir2bezP9MtP8z+RLfj
# DATA h69m3x19ffRf6Sd++k/4esPDPAKWvcRADY8qOnLusTCAUb8tXxJlA/J89mFsW368dLqr/SXdVT6RkEwPyefOdDBK9G/hEOucD4Ok
# DATA HUVin2DLGcba3ZKerIlPppPjyTGrO6kJ7+ARuo+RmeUW0mkumRYU+91MipbYD3NTTLyEppaIVrbAsTR/gBnkLs8eV009EVK7RzVg
# DATA W01CEc1hvL0j1WJn9TwVubj0525/CiWahddgm/L8W9K7YiwvMIhMi1ZJOds+H7qHM/RHZFzQDC2bEjPlf9jtWDP6TH6qaf291+xp
# DATA /Wtv33v9zoP37/1tNsoL0+xMOuy3ZZ9baoOrZxkTv+TZhWcksWh5Ba7ACWfKzkLZTYfcBvlH1cBlbVk5qIxbHN4ppcgGF1R5hcN7
# DATA +5UbqfPsk8y3/CefF3M1/wvr951XPi7sXFMXPvm8lKuVMQ+yX211C/999h01//9BjfxX6CB+Ty3+z9QFfO/N/p17gtlfqEv4gX78
# DATA gW5Eb/AkR9foypd07Yk3+xZ3fE2fvzVubO4KxVHYhxzKts4EGqjMjsiHGD5064XLzMpKNaWb812qgD/awo7R5Mb16+h7VL6aANDU
# DATA rwej6Dq9a+uT5flcrBYXsuF/nf0eXR/1ck/Q+VGHKMmjlFKecJdJ6f8Wv6FD/EfOjD8jv+jr7PvZ99QlfmN83TRNZT9wxlua+//Z
# DATA e/fmto4rX/T8zU+x7eTOBiQAfOphKLBDSbTNsR68JGVPhmJQILFJIgYBBBuQxKEx5cSTSc6NK6lMpW7dmqqZOal7P4CiRBPFiZ2v
# DATA YH2F80lur0d3r35sAFTszLl3JueMRezdu5+rV69ej99KHX32cvKtBuugsXgZfq/MWh/ozQtYnRfQMLT/DLr5dN7uWxZPZ8HLn7/8
# DATA IbB1s3isIxAabNS+kAYbOyr1eyPE6MF/g8u5Gie9YCJwLD5mDb3d41S5d72+L6vTs3VGF3ipq40t5Ssv5O/F1V5j/fhbcu+7i/uX
# DATA yyW1GRft3qs1/76qnl4qL76VsrI3UI9TheDG1wNQp2NUJqvZPU9rcLGv1dIJeQDbV/jJ3sq+piQ1a+UZQ/fHW3e2NhEPRn5ULe0k
# DATA +B1s5pe/+PKPFcsB9G7Hnf9UFX4KFaliijN8+Qx4APMHVbme6z+8/FRR2BdAnkC56vfPxawSkGFsJ9NYl/dhJ+txyymELzs9JtTp
# DATA kzBjL+CE/EFtLbXkCQ7qdyzsqB6//FRJObLHrIhiQwMgG0puR29jbI6GdTFOd6Gtb5Z1+nB5KMB1SQU4gxNjafiF9ixVBDYjEiav
# DATA AHxlGCzQsiJLeI7mD1UM/200Qg59pF9y4Tw8lH5Fw3j5SWTVPn/5iZoTJGM4ln6LtPUp7dv4+YWn0w3nnSJjNWHPaSKh6oBkX36a
# DATA UAl4aCiBlxu7HVttdUstjfofZj13fYsN2IpdPKxN/624gqzSF+mp558AZ1cjW9/arNrNOAdB8IhK6frWVnPr/vZuY3Vpeelhb3vj
# DATA 7r31D9bf32hurd/buNN8sH2nwWlsUDp+3HqU1VcB96GXOrswtV+qzjR377+3cQ+NFTgIEsU37+1ubN9bv9P86w92mzsbt7Y3drEI
# DATA 339rWLR5kj0prYL07tb/sLe7/WBnt7m1ff9vvtNYfti7u779tzfX7zXvbLyzfus7zTub995rbtxbv3ln43YDsWbRUEOrBTdXXwqL
# DATA rRDq6lmDDPcbhrbVAhoe3qAyZKlC/bp65crqlWCJ/o14p2U2RJovf0oUpihY1QUv6Xt3UWwDuvfkEIzqvHlGwRLhniEmEBZXpkiD
# DATA iqLgQFRdBiHhM0U4n6t+Pwee88eXP2dhkN881bqWiODH/RUmvpK10NddUeN8EhrLTeFpLgK4Gnv7jnwOpu+42RtN2IcGnm6aIdt2
# DATA b099tY9gdvhdIcvXbq1NNraVhG1tkGXDXN1xHmXDYUfd6dPU6kIIRRJVH9py2wfP4s4hBRYgfoXxmdU8NDnIwIGYtCAopIA6uOHP
# DATA Gji9hjN3j9q5C1Y0I5BSBXAiq29S98bD/UbtmvnxWlg2OLl+h0xWnUuKchTPeU4k/4svf4mcFR4BrwVW/FtQRaitoAQQqLSqS7/8
# DATA mcOqneMYF4H6gE95/vJwHnjEO9kITOh5ZDJyoiWmRN5MusLwXE5QaPwc5ZrfQ+dAevAOlc95QPCP+s1+ACBmwj5SG17JF+qAg49U
# DATA dXBawYQ9t0sSn3d26yju2zwzz0fBZ6ovP6NzgzsRDItOYH8BWBTXnSgD5SwHF7UeaLw6gLprCio+FlziDVE3jEaxFOcbe+nt9d31
# DATA m+s7G3Aapfvlmv5WGmVK72VnqLOrJIH20WvPWFd5xfWr6EGr1grI9A+4csC6kRk+JwEEZDR4aGVpWlAlWSrW+bvE6biVrbgf+k9z
# DATA XTYXD7xFCgYJvATWH3mKs03hifG7whXxdgE+5iroCQTiZHI3bJM7iSrXyXFCQDvneTWQzckapbWxGSxtWXFb99TwxPaFsZBCSUnT
# DATA aNmHUZVE+fn3bLnWISTPwMCK01u4YwqHhMbDbgfhf9Ts4596aSgAC55gh3XvqWfr9JE+mMqeGhM/IzXmJNYYGDdBFVfypw19utJy
# DATA rUtXbLj/6f64hxbbIajf5HAh+odpAnRVYjjqOQ4m3dxapwrgIvpOt3/Q6m5uPbqqH3q9VoMzNKw+1zPG0r15rLsUTjxTOECVc0Av
# DATA KxkhKUG5jNOhyUsqlvECA0Vq454SukuXdEVkGwAfLzjSeP+gwhiLS97FNaEioVgZZHdx/LBCJvkDUoype8JnqDR/ET0e8AWdAje0
# DATA HPUMWeyneL2THCIh/cRzoVUTB4Kz7fWMxA4JnoFXP6Ghg2oqfgHya9HpUMDdxDmguyU5LXf7lRmt21lVjgqYaXsOd0FxcNWSL39J
# DATA J+8z7PpP8MXveay/41X9Pa4E3l9uwQ3DjOvexu4H97ff8+Sl2BTrdB19Hi//ztG5ssTFy+A7S4LjIYnQTXnieYI9C8U5HldBS1Zm
# DATA CQ0mEJFVDr4gAb3wI/SPrS8EXkPnE4d7G61gRNQOvVqxNLG+kA/w2v9Tgvdwup4+N4Zc6frpqGzMLQolqY/xzvsieW/jO4331+88
# DATA 2NB6EvXA89TBm4DJfy0vBaSvhBh6zK8LF4Oos5GqYcowoj3/HI1sv0Vh6wvSSvwAL+ricsW6WdLmwMXr9+kclxJ0ddWjIXbnuI25
# DATA 9xXb06kT7F1T1Z//B1/7UFtKUyvWC596A1Bf/8hcvLVHveqZNJzqmAprUF2Y6hfteG/z5dt1bRc3WRByYRp/hyzux1pHFPAx4scw
# DATA pi9o6GpQP4/cau22BUtZMz9prVy5KkfT7hxDNGNDewjUuEjZetkKuzBawtLhQdwOCJvs8GTc+xA2GYrR3dbpQbtV1xY9zMUg4g7K
# DATA leQg9fXp1KMaxSiXsD5nXPz+JHtCfxlbDUWiNmEg6ki1nrt8ee/3R6FXL1vNupSshFjegORW1NmCUzOMBOzBeEYPwGQNH6ifcIIN
# DATA rCVx5911NXM7D+7uWK4LWsaBY+WeI0KENGhUc9l2Brs5lwIEicYaydF6goT+jPYoEZTaCOawJlMsDHdRjgOiIciH2CGf8uU0SdLL
# DATA 1MPL6PDv9VKvySNEI2jS0th5r9Ap0gNjd0rRcbOXCR3EtSBl7hfD/mMUBYO+Sy+GMqlN0BFaSt2FphK1Dq3qEfq+lpOk5K1OGdz3
# DATA +o+LDSXaDIBiPHQ7KtEUrpxmUl8IGQaPC1Ybv/wRnCCfKK71R8FuMSljA2dwMWaHQCtwjBT1CyZr9TRgFkDg2s4RHcs/+71kCY16
# DATA CYr+aVRYpF4Ro8NpRAFbj01zBQa9Uue99RavURx2Ddwu2Et4lPkPtat3bp6wbOMUNNKKIVlUOxHVSqmD+oFdTLUCDF0+tJG161SC
# DATA zgeg0vJ39IPehz2I1jewr/xF6gUX8bi/1fBJTJAXqtr1YrgrAI/0CtBZ7itNcNL0SUf7K5zHcnx6cGQcow+f4N1QDKV4+PcQ7gRe
# DATA cQdoHlJ3ufX5kOrk8FXIHTEsdYhhdpB7A1oDxtNgRXt6eRFhLt0vl+NViuF6FFK297Xol3gUaEUB9GBPhozwtAGdHXVUz4bowstV
# DATA 71P0J7SKbF+7a9jgOe4Sj4G75ayE+aaIKqd8K1hir3NEIoGYiHm+9GcDdBx7nEUkJUMcpqXBSwg1skdJR2j0VB7HkLXTfYe76g+I
# DATA joA4UBW03af8gb4M4Q4b43iRBKpD/sCj3fk21P/DByqz5H9QnOs3SihWV+WX/2i5GKkqFTPHu7KSztR1FETTgI8jDzQckkRn94o1
# DATA cE5B1wTC3B4PSjeITLL01kHe70I+NTFB/KWpdxEeLMx1SCiJvN99hJmC8uYw67ZGnUdZc9SXcVIgCDhl0aQahlo5In3VSCtT5Pmf
# DATA skBsHQBJiH8GFlacWVRkgPUeL+Nf/gbOHbq1PMX5fibMiHqwetMgswqPw9kdxqPr56pudVvHO/4PgJ0Wd9gV0925WmAK6GXj0bAF
# DATA QBJECVojoeRagyUDKEIw/9Y2A2iCxz0I8aU8St3WWTbME8jkmrSORoBj3u9hAln0E73BYC0UhE5oK6YhY6mJOdhY/qZPTP1d7ax1
# DATA 2pVHqX1BzykspFr4XeF79Xo/JGKLrLOYGL26vxEKlzjiexrVr3Jr7r4UC2GvgYKyUJeIKzSj9sBDkFcfQ0FUR73wbcWfrrvx2zgu
# DATA ex+FDXeeavSktJ6cT6wmRNsc7u9MMzm4vUDvVH9m+XWhZPsUJdoXuDtBqjVu7lrnh9IGbJMfsaPIH0HN8MwYedhA8ayA35Klja7v
# DATA v0WdG6ktkRc/dxQRrieMXayYXZRBi/TOC+6RLJXFryji8KRy007OBefmwOdb7AjHTibfSBjVlnCZGGio06uis6uZXsb2Uvf5RwSi
# DATA 1O+2DWoTktOCf6bOcsKOXlJAqEe1wz+AQvnlD3UHqsHdkqLvtTyhW2UXart/eUaxkJ68iLi5l5o5B3ua5Zw8KmrNKQWyJsiGtjHX
# DATA K8KiDhh5BP0jVlfnnw3n2CmeC61qELxUy0ReD2zTxou+kP2Q5ASPpdhklYSOci2UtOpzRCdqMjbiNvqbIIyFI+YVK0tnOGoUTpnx
# DATA UtZI1GZvuS37g9Dlo9KMfBm/9uoSeFOhluiNP18XuQSHg5zj5uuupek5ajcw/5I6GxDHOyvpIA0RyNm1WANsQjLqY712oPqH65C0
# DATA Np3jCXbEwlwlaQKYglbvTHBSoFiBTuqXasS/RtMHGY2eajfVJBSfnoXaKJ0Q1CVes7nnuARg1CdZaTW5QAB/4U1A7g77bZR03Ndx
# DATA 4rFlcKb01g67HFWmbNnhi2uw7jAFS+pYH/wkI6BtgtEen0qdkJxJZK2ia64xXhecxTrn7zH7/ADAYUvN3IkSNW09spPDzmkLfaiL
# DATA BSzRPS7u3RB1JWxJnE6/rzDrgG3Y6iVjVs7o4xaZrusloBm67DPl7vGX242Pos1Iz+TgiiOmgOzcyCX+x969XnNk5Lju+aGIHhI7
# DATA xAAArKL/ndsQ6aZt+1oLfu/+7Y3mzu767oaJh9nc2MEdy0wU4YHghOXO2HGhkr2Iuc5YHsrb5KYCTq2WOOB82hyK9ODYp42Nyjdf
# DATA ijgxDpc57eQAVu1GhZGqL48bGPl7cyHx+AbHKsFEevYY7pUGhTHReNIOEk4dqfWjg2/gDPxVstS/du2avRGbWZYB4tsZoUgwcnD2
# DATA qNMf58nm3fV3NirJOKfECOAP+DgT6aJ7I9b9qc0yADRMUSMh3SXfH/dHreR7iiTgYMeFfIxx4cNMTe04w+jzDqIWQfauNt9iMSxj
# DATA PLDh5hyMSCyg4u08dCfcd/eovp+5JaV20J1MvEnPfwPUByl+pRaTe1a0QFiuEtzZjA9tt9VrErAk6JWbLM2XaGgVmmWI+T886WAa
# DATA eOHKyZgjzBDaDSBprTjgH0JF2aQq8YVUK9Dtweaa0B5UJuRVbUOgAsFqHncApw3X9HFr2Lb6BLD9FquESa2OwSY8nGnlAsHjn9AF
# DATA Qyp8/kDWUYoUe6qNvAlKac/V5fMT8ozxtEToJ2LV4z8r8Cn0LL482RoJy4GQiyHFKT5MyZ6BCecfASzWRw+/GYGGk97zjnMJqRah
# DATA Xy++/B1ZsUEJpSRqNCR9EpkKvrDAxRsjSGJDe0SByZjv3SwVPywcPb93xx/zUr9ceqv+sEZ/ls+XKxTsR1/PM2jt/knOSD9A80V8
# DATA qGRmCsenaatpB+qSWzDW4Av2N3SPiHBS/O9ecXb8asrzGhTJzCNnynX6jUjfjF2CTmtkwGePmUTxXCXtlsCjQd3jByUEBXPc0mvq
# DATA SII4qL2l/eRSslbeq695YhpUHMwK7Al6M3V8v2KvCLhmP0US5uXmeCMzMtAb/Za0STxw8P2YZoG8QXp74BT/bjiGIqkf0WZyvJB/
# DATA y4r9FxSQThpfTVkWCzp3t498w4XVEdj0PnDJMPKNzrLjF+Xn6/KLStCCtSb5dCoKCZ8VzD0ge8iczKmTsYnUO9e1s3fmt8LOklN2
# DATA gA0Kdm3uAL9n/SGMq6bTDa99NPypqXEKmZur/6m/cf2Zs5NygUHKvgZL4Vflo2PSgorFmL8t/ta4HcE06GdmBkShcEjCDzmg0lhL
# DATA F/BLcbwbKFb7H1GH+AOKzfT4U2DAeW7iCX3ORbkVoL+YoMPZfvBkh8QrgCp2N4/zkmzfLImR05qSiaigEdDQu9tqUjs9PVv+bpHv
# DATA TKXquellwSwH8/mvan5oCoz36x8wsPDXQSTHF8iSPsH//vDLZyzjXHQuBwP0qtijZCfsm95o2J6j415g82aKcCLZgf6oQkt+/NsQ
# DATA tqC4Qmrjb4K5+R9qSL/G4MqnL3/28r8z89bzo0Maolq3P1Fci6qApQZwnf4hUuwnqqbnoRj1mYl5YYCXRkHUGLvYb21xwKAAl2VB
# DATA YXVF65+pKlQ7ry29cVXPyuEJ0Q22Q/51ZHd7iMhqD9FrBeFU98NZ+SdnxAVEEdVmv8CTD50R8YEYQ5Henl0spijnje678BLF3pFO
# DATA XF3UdWM/CktAykjU3K9IzscuaTN0lv8ionR9EVvPy+dMZx8HesyAdWlVptFt6cwAPHZ67gwfO1YJbkd5tgFOvluIJlkuG+s/ymcg
# DATA ioHTdA1Ajz7MzvLS3iWuh5vYl5/UsicjUAXPZ1/WvnxS/e5ZL8xFGmqvB+5mcxvX5zg4QtVxPNDO9FTrvc/JNIJuqGT9A48wUubX
# DATA I75uQeeNh7Jm+ZDqHSfCsT+nNcUHUjs3OlUThd34l2ygUPqrHDtbjKuR619r9wWVpk81SilhULuzqv2VSU7H4qS0nOKBTyO2bvdz
# DATA gT9fxPKDC2rAdgttvIjVEl3kKS4wprO4StLqKx1crGcMDdZZSavNkZ5accp3dx81Wv56d4LdAUqGgqAW6wNeNF+Ox9nXtS8U/2BX
# DATA TMCeq7WzbAB/sKJKeApagQpO9rSiuTxHi4N2+LVG8LDIFafAP+Dn2kn+czSrweGOyBQJxEqpOfsNOONguKgNEX/5iT7aJUaCEAYj
# DATA TjBxqU1v/oaelT27wfdx7Ba0Ir61uHgQFOMGoEhR5Y/GLFF02jvidhGtZEdHGSoIVedLWnM4i13NMyJT8bQxFet74Mfv9XhQzjM+
# DATA rIWrb+8WT4uGi6DVsLamezRAeu7EWYchSFQoiEFy6oWxliLR+y5D5+IeIoAznVSEetfpW6tNjdcCjJoZhdKmkoCrkIowjQebNhp4
# DATA RSlk3he4dqCK5I8UkQLEZqOdOFKNQ25ioB4CRjjcd5phufQV9aUaZor+OyCAAvF6K8rZM3REKS/Gt3Ex9pb2a0ODVoRPqssGv6iu
# DATA y8jlEG0hGpL6NToeEpC4/vv7DIfe7uBjtaaQDAAwwZWM8gQd5VrtNj5RAll21PkwjVonv/y3wp0Lm/0nivpBMP0xxmqp9fmMokC1
# DATA hiqhHfQCNgpuEQxAg3IIpvUxelD+TN6ZPhELw+uwxxMIkVz4l1+gNugPSunBuNOFRBpoRBA2n92TTs4sBHBCwITQR7g6cHHC5ADG
# DATA xQNeDwf9Lpm44cTUsoKobwj5ULMe0AcBE7MNCvIK9FSPAIKzC8E7qsIeJj4w8WMAV6wOxFo4QgnxD+M8v3QpFvDoS182AQWcoeK6
# DATA VOfLmwElTEG/n37zmzo22ZCoPGViXFeeH0bbAZ0SZinZxbBivMnvx/rMqUBUWYK5kvWwkyl95sbNomKcTgqhDiexQPcu9t2CG1Av
# DATA 5OSw02GovOZchUdvlDEUT9SUtQzPCKfw/2InhFm7wjk3JschckddcvPezu76vVsbzd3vbG3AsgI3UzsEGRnh9PYJbP/wJGuPu9kw
# DATA nfhaQ/pf6aDf784gPebCJAk786n5c6ORFFVheFC5oANi5tV8sG4UWlK/xCakXUhtacIvO4ctzxPoEb7CY9cIOTa29ikZ8H6HOHXP
# DATA lVj6gsODHe+p6YcvwdritricpDdC20iodXWCR8lMZpxpnxWbUY3/urEGuy5aIT+oi8w3KFNGuItHw11zZDtEbPVnQr6ELxxtGTyY
# DATA W1U2W/D8IiZ4Po9j0qCZ+TOO0Z8hXE9h3bPY/wxGTlexw26L7mJOi1NZg5pR851k6Jgnll/E9tBrCIQTF1umz9Ez58aiwQxFFEVo
# DATA m7em3d/A2kSAK25oAv8j34rROPi5lnrA8kfAfBekeI/qz91prCfIb2KH/8QNpHAvx3jLlVimJn4KGF1DO3CE5r0GacMridSNNvbw
# DATA Mk+qv/K+eWlViA1ZQGSeisjdwgcZ4e0AXT0wPMovd6HYA1WKZYPCglvE6AnpxOo7C+ryt3zBF1tGuvfunbb3M83vGPV7fVI1f69N
# DATA qmvmx6p6cf2N1sG+80T/vUx+cqaxOJshVI+pMJ9hYMTT5GLnw3Nk/0/JMeLHgIeiXQEsnvqnQYTEXsECgCBshyVDJ86Np0Q9WYbo
# DATA HaP+r/t+oyhLkOcma5yYBt1MLyagE5ygzN/qY9KsoWLKqrIoQxQ4eNW1nkVH+6onNCroFu9aKMV/Vtyzesd6XkW3wkT7Ys3U4qMm
# DATA XEPpGkgU/BkEdRRaQgQQL140Y7740m2T0B+vT3bpj6uTv2UH/Yc6thm7BZdcDwDcJOMJ9dmRcFYdluUHTPtRX/Fgr4Kn8C3FvwbN
# DATA 25jWAFbZdtyDRHKPdAfs6As4UYw+Ax3BYoacujoP1N3513g86OMD9xXrXy0mdbUqA3xCKKHCFbbdB18ZmVspjyik3YkPAghzi/Px
# DATA iNOMxBwGwZHQkiT88rydEJgEIzjNu9yHXJvTE68wUuZP4LwDVrbCIzeuxQ5NjtDJWeFAJVGShrJf9EngK+0aG8yMHAYAlazE9lpx
# DATA ldmFLyMArPNM0BcUQINOXSwsfSY121PM1tJJfe8SdcxyXSUzXLKDZa6LdqUw/FL4rQfRRyb7arEhwcZPhBhAsCO4ihkBOC42kPZn
# DATA 8Cwj5OnALpJs5ifbP0yqPoN/w3kDntE5PGUB2F/sGRS3TMIJQkSIehPQfdoZFW1JNn80XZCh6bv4VbfEPLEWWIcXZaENzpHAtYCA
# DATA 6nPHzcZJhyzVQbRmGORBnRKWfnxgLf30c37WNMu8/8xwL4KaK6QOB1XHuqXjRLkO6bNt6IX+4zIDT+g6bktY4vJYlIk21zGvRGyO
# DATA /INiH1OpxPRGt3CKPO1r3etpq6ck8HYCag+RN46d9qkRcF2EZObwr3Yjl67hMcl9To/BCyGTa6rhX0qAgOTtF3FiE4I2PboIhvlf
# DATA cOeyxl0DlrHQ7dpi7QGlqbPA1iqYKLmeP0MvW8JQI0/jKSxz+qzRrjL3E6ggdMYTgklMeg9ycEuXO9/NzDuSHWfbfUfw1bVcwDsd
# DATA gJLRwZ5xIeAS52vwZtNJrBMxGzMtm6Mjgs/2vyYDRwQwX/Ed3EuTGOfTDgAaEz6D6rMmBHI1iT3pQK4SB7sAs7pQ6L2LNEb/ODBj
# DATA PQsfDm2YDaHbc/FTeDP4UXskc1NvKACfq7ExpkUQSeGWpzKzJFhdysrd+xY8Scvq8wdtBtF0JoQOZyUSs+kDUPkIQXbos1CCBOjA
# DATA 19nhIMh0DtYZIBKpG5Urmbh8NBh0ZLhTt6deVul6vF8kXIWEOF/o6H/WsNFimqGwUVZut5AeuhlYivuPe5Cysdca5Cf9UWj8lpjP
# DATA 6aN+d3yqjxvrTjU6G4CKKT3o9NpoLqNO12W+QTD00zrVE3doLLS9Uug68Vv7KUiEr6SLS1xP27rLfowDLpZDmqx7JCo1cvTHxGUb
# DATA 0TB475roB6nT8OZhNHYnlwWXNmiif66m3O9IDFeQfpXFkaUxSemXPgabY8oCqoOgtC/lMOtmrTzjnNX1hZmOlx647JvJ2lKgaTR3
# DATA 654i3GHn0DiEqj3cf5RRHklF2KS45y74bqDTM8+8MbGRa/jTRK9xm+XiXul4M4owM7Fl/KETXebqvuCzy0lpqVJOLiWltaTKFz/1
# DATA vBxMNNpSSjK4cmYMpx+2GQwhZU+Xih2McUzRfjKBp9GC66rkYDuPWseISMp11IYC3LmeesKtxlAGjyZKZqU+r4dAylxZ0FVLDbPX
# DATA caEQMTUtofWZ67qs6iqrKqqlR8Hj8lv44q1667R9de2j1vD06pp6iOfEsQfKZGdHI48akHyrL6oIrNXgpb/+4wEBEZds5W42XPtc
# DATA pv4rpccnh8Nap2/zSC2SV5f5FdIaHxtNBlC33pxGnDJN24EiSkXDJ9iYj4SFxMXFMN0OXdgWPJ+Zc+txZnzQ8I/qYNh/cub9rNKl
# DATA figd1IR7W+jqZj3cyOltElCjRROb26sGHCwwGnU+R4y4A47wbHcwZbDuqOsGGr5dxNZp/h3B+AgqBCzFVlJidbnWm2syMlIUvMJ/
# DATA XbOYLBbpQ6xjlWhvoyW9puCcUhKN00unbxO5aeSVmkYMGTrgD7qDUmYXnkTeJq0cHPT8EzD3IQ1IUrKx0/ybjycBdJA3SmUn6XRT
# DATA wNGGJ61br8zU0bT5vIu/M+3ro9qifxiJW3SAkUSs2CsaCVBGLhLKPd0B3igRTE/MPFtFrulJ5J2cwjhkAx8Jww8ZHMP69T+pWnrl
# DATA WfIzVoktSlUEXuEOqjDsRSoX2qEkhfl+gP7Ytbgu6zIGMHF1CiYm9qEplRrBxHLzQafXA3t0lKSYtdtpdRg7H/BznFwFg+Q4r70Y
# DATA foPu2f48ozVv5ouLlWvsx8KrgoXx8PCZBjuWbwqhlUvFsb3SPUQ/LesjkIehriuEGR5U7PS6M/tEz23oA41dHvGTUIuHLdcjDutz
# DATA EUxhq+UIFV2ckqZvGeqfH2U1J+UckS8b8WsnY6LQaLbBE7wbyYjHWQF9V1vrQUsfUuE7cb9clpakFKHGWiN3hJrW4+ROHHjc60hb
# DATA b8u+e2ikPls2EtKUaMrQEeIedcQTmHlL6hPmOVNB3Z2VTSINdZazhFXnrk9CoXSO+Iq5yDXWAWdiL0SXXl+w913cxnIN+sNjTFRi
# DATA 6atGtzAX1GU6qZu6O5GLun5ZDt3e/S1yoe1BIZ8Vi1Z2ogioV2E3eX0pB+bnTEwpHEYlkEJCYSp10FEoIw6DoDxHl8qnSu4jJYQr
# DATA IJbCQVUCySYU1tz2XO8EjNn/DFtEWaoo6pVmyKML42kwS6PC/wY4XboG3+dVP3+TxxIGSQ1bHbUiD6jZ96lVxFJm11cXT0b6aOts
# DATA 9pC17b+To3E97ur6FL+jKVAfVtg5CY1L+i1RiuduoCGMpQHYeBn5NhaDwGSmq2INNTGV1FRrTMw4sviVm0Zgsey3RhcMTFVWqbto
# DATA Syqh88TBu74YvG8hpnxLh03GtaZR1AL2gCfYgq8BlSD1HDguhL5AnQuwPKJ+FgYvqNstee49gZfDTFh9cM8JYlhf/gwi2XQyeYsx
# DATA S28ECpM1+DCxFaEpeI4l9QthkkpTOiZ3+Tr9NBGFEWAaCNRbR8pRUjsyF4xzdV4dnCVZa9jtoIzFvDinMzprtUV1fUR7HKg7fGvE
# DATA CI4dVXnnNFNfnYJ0nJ+02v3HLt5sLYRZcP1GF/8jvUYXZ/iMmj7/L+kyOgfNmQGw06hdBM9ndDHmMerCkkpoEnYhdXdDTQcIu3XV
# DATA I7C7LrxBzE2rHkA32GuF3Ejsk9zvqTtY18/wECMNR1ugP3T7Y+sr7hEtf1h/QgwYUbzhoPYglchpReQ60HEphilDPAoH5P678RMU
# DATA QdVfOLnafk7PLkYVZnyvjPTCDD1i6HYFhkhiKOG7OAXgQR+IrlNs8BTOkBBJSBaVj21hW0Gs1r8kcAQf73AIagZYDCDmagZoKK4b
# DATA UhTViUjnC4GJUwyfMgUIwo0AfO4OwJf96lF4CEe8i3pCIIeeWsLDExEXdnuDC5uKJXrzG4uW8Zor2Z1WpJQWsBVUU0xWtn31Ez/H
# DATA MJqMZ9Ql3Hkao+mV8odMyR3ieZRrJ74pLO0Ggn9R3jh1/v1OPf29jp/7gmQwD0gTH1mkXCfph+8x3GtnTypGEszQNNgyCNUzYXNi
# DATA 2XDeTK5fghw4+J8pjuEWNgpdvl+8/InOAftrGqt64KavRRccMN5EUHJ07oy628tKotNR1JMwZQZnqINJgJKnZFFZ6l9dWpoUDtxD
# DATA 7VB90ipRRPH2pkSCelcS8qZoBA745YgfcTSnRkWnpypONSEjXnDJjX5D1SSdJjSZznZNOWLXE65wMs2VQkqiTX0uWUA6OpdEJlDE
# DATA T1fibsNJlTGT52kHrphZA70ohSWgbpmCMFLUY458YC818XP8F5GCEy1W4E1pZfkNw5LV7Qyk+TwBXpNAeq8zfSslNPLWEJSNmDOV
# DATA 0NyxUlEXzH4t2cAEYiAsqM9yBH1HT7BumyGtBwDYgY2wRIEe3aNaHGY9lLdmebfLvRCXQxlB+yu5cfm3LV9W1Yj/5aBECPU/v3++
# DATA kaW+Mv+kuNe/CDHm9F8b+I+iNidtupP4Su6weLXuvhOMAJRi+h7eG3kgQkJskTAFqNEgGAN3WKTSandyvP2WBLa90G0ahsKY9lra
# DATA BWKWaPbGXhA3L4iYrogNgeXJ2SYEo/L33EAvZHkwPIkaZeUKlwmO+H8OM4QjxKnnhc6hYjz/6JHvQGp7YVDqVPyhTWxfJC//zGhd
# DATA sKtN2Esl/sEnQH/4IYFWu8rC+c0nNa4CNHwWwSmqEeSSjjrQdIB7kC6mBb78Iut9gjNHsEovCpN8FUpM1ao95goQUOHBvjFz8wOW
# DATA S+ecFzoMmnRm+tBWFb9h2FolPRmLyUBMoZ9pHLmvo7KkxwKImgJXyr6ib3qycmeKEZrXAZt9nggV4OwpjqhSCFcjDsk7Xy5nHm8B
# DATA XIbeiua1RMeN65S0IigcrKwaUk7Yum4E8rmENoZL58e4n38qAmc4AYSnDUXdpNNjaqH53sZ3Itvg/443/JxUzZDblppU10hZj6MZ
# DATA OEeooNMWwwJIMUhw7UAOZMok/2TioXXNVjyYAM9NmTFvHVeAemKc7uxlkNyS6e+9dLOthDC3Yuf+XVdbhurYR6l/NGwJpIC9/cmU
# DATA 7Nd194yHm31nqz+ksJuB+sMCMKH7+9b9bYSIXlH/S10/V6yAT0LVhV6u9tmpcZaKH4nsyOq4SFVccANCGElT44kYBSiR4uafdX4y
# DATA KPuFTkHhb8LoKMX+Jh4SexgvNRekYSF4OjOj1Lt0kDhsfBhjUFcxbxi+FoP3Ifw8Lx3ON5Pl2RNXd5lfOQ7yhf4Yrh/GpBiYbSoc
# DATA WynGTgneKyA3eByIy6UpDqDlVwXe8nhxBMQw7F3si2mohoG70qsiVUZx0L4mnMr/KP/fV4UdNZlaXAE3zLlN+tjPwMPAmAl/8eUv
# DATA KwljrEXVng6809cAHci+y7jRXaetIvw9e+XqG8/Kgv1VwtrnxOsTLuDGdb3qlLePxZfirqq+N/yusE8IAeiyx+lYf27ZhQJS0WI8
# DATA YfLZrtRfYTPOBDS9wPaPH/4E8z2V0q3fyhRZ1VFEDPsjJQiR36LaZHVdxZ76QQHL6g8yuQrJDC8Y/II/mBTXvSeEEeSRcBkHYYU/
# DATA LRZYyjH9TYhnHdksUXDMmZHLe2j7ronwmEYKrA+cZBqgR7BjKii5H21QIjZFagd1llkIvKqRDf4Id/SImGy80/sXGKC238HC6QGR
# DATA Wwavc8V6aZj+6NNZrzhLQqrimOIKzbf85QXn/vzSJfWokly6ZGqYhCnVK852dBC01Ncl1ddBF/38T9QRQiIH/NUEenNF1dxKqbos
# DATA 2Ib7sLNK+om2fub5Y0o4Tuh7eY2wy06yJ6XVlfKCSYqAclcMr8/7QpH41v2d3Xe2N3aaW+s7Ox/c376Nmn9qyIueEIUf7GxsYxCF
# DATA OC3Ny9s33Vd+LR644JE4Z+uLi/pH/Vx3Y/Jty73bB/Ura6sri8W1v719/95uc+Pe7ebt+3fXNyF8Pz0ZjQa5qhtIza5IurV+b+OO
# DATA LWbe+FXuPLjZ3Hpw887mLVvYkbDGw25eclbVrjxsrb3rdbhlvfvB5m3Vs/WbdzZU7zbeXn9wB5ZGiR/jLBzI3Y3d7c1bdq5b7dMO
# DATA OpnoF7Bi0ZVdWSsHtX2wcfPd+/ffY4JovruxfhurjdIFa+rVRoXIRSZmI0K7W5QILpSeB63RKBv2MADvuzDxw6yG8NQZ7PwyRs01
# DATA ape+mboCnc4byZ9XsBdgjazd9dgodw8+GR/Y8pzYr1lPAgajKzvqto7zBlY5JbEt1n+5gQCrqoaQXV3GV5I5wCfMDBABAngBTTBG
# DATA fB5k2jOPfujbMr9yAyAxMZKGf/VzJcHv19OHw4c9wH19/UL+fghYahQeN8C9h9NEsVLUnrCcXUpCsgNQO/xBNkYW6RybzqB1BhZt
# DATA NTgwQ9Tgb7Bq5dnVtdrB1TW2sulp0XhQFGnkeFBHssJx3XjSflh24XP43d6HLDCwh1brVjYcbWWnsHO+93i0NT5QfPs9hqpXPRGv
# DATA 4ad6A798JF1yh30f1p28YB2jQ8m+qCS7ZwP6M1gVObG/BZUfO0AieLHOvfgUMwuQStAiyz0FKBmAjP0Behr/8MsXqKwmvS1COL2I
# DATA Jzxlyjx63Qg2jXOit8nDnu1QIz1nRFdF068rGt7ZuPP2zu7G+p3mu7u7Wzv4pVrSN9bWVpnCH7c6IwI6QfZa0pFtndOsPx41VpZs
# DATA JLIIMMAQecUs7iJoCV1w1dq2W10lZwrNkrtDWM+kPyZlk9ABzmgg6x6Bk6C+unuF9VusFb+IDT7StVixiDuagFYJj3gxstv4xKBy
# DATA KLrsHIGIkU3JRIaYAapkvgjWwsMTVUFtoOjXaO9sLQFSBmyapeRbThnPB+FbjWR5dXnp2kqUwfwavSXAPeIpXGrdDD5RSn2a4ExV
# DATA LT6QieSj3OQNpzfWus1Kuqx1xCxfZxeuwv9ubryzeS+5tbG9u/n25q313Q18Wrv0Fv6rZIHgXSqShqvqdhzmC80EA/5VOJxgMHwX
# DATA F2YArah+MtD3Gy/9eZ53a1sbd5sw7Oaor8SCbfy7BJ1QokO5XNNZ0O1E4cEHX1L28ibDdzT5ZemwheZBuOGI6Sw7NdQYVwgPw+Qj
# DATA qu/9je3Nt7/T/JsrS28o8UJNmaLtW+8qicf5UskhndPxqcgxDN/u3tnhOAH489Fyc4Vd4FttRXNAxMAaaqd9NcXg1FcCGYC5BdnS
# DATA TsBGFBT6lqlCgMQEkHGd0UmSg9pwpCdF9bYHvgPqhlNKl1eu1ZbU/1tOzUlsWZUaT2kF4u2flGrLFdNc1e8KZABu5eoseBzJdw4d
# DATA 0BP0eNgaNKk3JVWa9I3ZsKm3f8MIh1CfYrzjYdFFRZGkTzFUHBjYIMuGSCwHnV5rqNayPzzlg9RQDfghaPKrF14LLXo/gUd+DI5/
# DATA DowXGE4hzOXHOu+KRORUC16lDY+4/D9IywW3Lup6ngHD75aO0nc2dhULg320uFxbBoHmXTU19eRcz9AEnt0yS1lPDrvgBwGSj/o/
# DATA SEyH4kS5XDR7K0tLwMY6qNSi5hX7fFS6sryiFZDlveV9oLO1paXiGRJcXJ7893f42JciwCZ4QvkygL7CWSIG8sq7WTYo1fj2Rsvg
# DATA shWZoZnX4GMEz/5DImA9P6dsny8/vaG1hRST9KlOII1rWomyZcwI/++ULQeMwCi8VkmHqt0U8Bcn+CvZO1TeAacJdXCye8IloHU+
# DATA T5ujwwFR43z3WzjHdXXxNAuqQsDTSSnlAgAgJUu4rZfUbRHlBP19eQI86cbDnii6V6/vF5ZLIwd3pDnDR+rnsdPf1IaDkRNBCpXU
# DATA uS4cpWlKnCE5P18QrYx7nSf1xUet4aLa94vGOrA4HPcWcSFqwFygrQR12U3QVfQP+90bC+eqrYnWcCiWgxNud9MNsj3l3aaULyJN
# DATA jbqeSBH9sgm3ooKvB8POI/Xa/VZ3NE/wjKit8L+rVAQkyZWk37uxIIaAV9M86R8d3WDLkiKMxXE+XFQccZjRjCyejE679L41HvXR
# DATA F9F+ksFebCJ859rSWrKo/lMTH7Tb6ubbaqt1+JvqLRILqiDGV+/TbV6RYt7rHKkrSfdx6ywPvtoGGJphNqxu9dXl4gyuJZ3DEftH
# DATA Vh+fZL3q4bCf5/zEqabbJy1S8t2/TxafwASAD9Kipgg8d7sdCIFU51PzoN8+I9Fs6YZ5fzwcHDZJVqITLVldWsq998Bzp70H1oR/
# DATA 1RcXp9EfdhHpjyqYTNxhqFE8fFgrvfXa46zbrSJaxmJZjUYdq70z8B6/EXwCg4UjnXw9km+Ohx38z2LSUAuF5dX/V5tF8SLS2Wxu
# DATA vX+1eW9j94P72++pLWohRJqdwaOrzQxUQ3kqC9+6f+/tzXdAL4Ztp21FnWgzTw+GnTaBimS91kE3gyrW1AsMCXSeQvJI4GcVWUWz
# DATA P0Dw/nNpuexlI9Do16ju2rHaKmrF0YlVV5T2WqN0wlWZuOVz1xwIZas8GvXJMnzgAvbjeJkta7O5m92d+t+uaHcD6TU2h2GchyLs
# DATA 1BIvTr9104b7udy5UACDQcfd5tajq3XKDUFeWvoq/IKSvGHmPcagZvhU4yxCdjPPgq16ECETsJ9zR4TLPzgjkwOXfrkXfrvvxdv3
# DATA B9rYrb+n66SkiEjurFKsNBAekyDBzvMPtKM55SV5mgBti8kj/zfl26v2W6DlSNEnoEhTl+Vy+A7T1+G7WJPe+GZbuyV50+CX01jF
# DATA PN+Bg8DMbVahbUZ1w19/Ru1mChUjzr8/ziCUgozHY710+Gd0ZrSzI2b8c2ZJQ+xzgctJ2gQVY0iEBLY/u1jUU4v32AvEMqYZr/L+
# DATA eaGjJgJXNGN+lqJ+QUDOcxNhcJEMsiY7SxG6L+yar8OFYjYQhdMqkwJSlu9+gRY1ZLFFNn+afFlHgmlunkM2SrpMgRhP4c+far8A
# DATA IcVDIHaB1xy7+TzX+Ui/ePkjjp/HCPtZHgCt0agFBnEfqszw9XJB8j/9YdTCKWolcy4CDwgzri7gsEfzlYCVsjWpqibFraR8IqXU
# DATA 1mRKrl7b88JUvbNPJHRxjOVJsz7I7tRFSSQ/yw9HIU4cPw6OkIjlmUoWmpltA5iIEYNswjyMGpKXSwdeAKCI9+IRFH08RPb9EP10
# DATA H9Zqlx/W2p3cnjKVBM08pHAdaghP4JJLaeySHVqWuDvatFSetr1oB/FKMIC7GX3oHINpLvy8acaVRgc0S8D2YCuZ/mphQJB1aA0T
# DATA swlbALy1A84d1z0EWzYUQs4nGDGt+5EL1BZcdn4T87voqBvJCPy0nENQP1eLuBR+pY/Zoq+PHzenVxDuSV0ewvlHSPam8m8lS5HE
# DATA Z34f7IdB71QF8Zm9wF7/ve1PoQuxPk5jshFNz56dWHA1AH3jcsXUPOUzOaPiS3+oYQ2aIMmPxqzTFLK0jDQ6Z/pccC4B+hN7Bwja
# DATA j8nUGIGoh1VPlpQsJQeqnkwWHJ+OiFDPfiC6nVmpcgMjr9mx4AsVEaYWInQbbyxKUSRJQa46RVZPMToTrXvPUYH3OdEQpX3Uaaqf
# DATA s/0vZFmxvNXmnIbp1B1bKDpzYqsXDrri3QaDW3RZWN6mX7TIWQzmTB0hznTFvysVCCEs7SHTFb67ofhYI3cE57Qwo562xry2Tsdt
# DATA BzSd0cW47mUXJEc6T2Ry/IXCKzvgUnc7xycjfTWo8HHVBPVWg2N5wIdxUT1fVJUvwneL0APwK2u3stM+5XfQhbPR4SJdXRbpLceF
# DATA 81RAB/rj0WA8KrWGx2PweJJxLIFJhf0nyZuYf9SG4579GvAZBmqUWZPqRWUvOVnoP9nCsnylXKw5F9XvUvmNJwNIeDhDNrO7ClTf
# DATA n7oSM200uCKZ7oI1zUX44DHhSoEZ4WtsT+N6c5v5qK3GWQNF4aBUXjALRDRQwnv2UQsCPECKCvJOCVJJFhNTWv2tivuyrwtZNGWM
# DATA 8QABaguHZhtS988ae8WEYzSR1WS6dUfJ8mQ40NQRH7WoyOH1ul3gEWmrS7g5fOyUoxqliESI2Wt+RIaSL5/f0CMjqc9J/2Ovso9b
# DATA wzbph7jHunX7Tm94taDoeSfcXni/7aWdAXxT/R7+F/USWBxdmU/6j+VwNGSCqW8P/8KJoL+A89FLRHkea2+GdgYo98C5xENM3aCq
# DATA HwOOSs4ODuaXEwZHlRaq5+TkFRELD4KqEgoBr+MiyMIsbYPe7eEw9n0iLk6OVat/uwpw7stXAJHf1PfqF7vfJ3g2/xANZf9AGbKj
# DATA A9OagjlJuahDBZQadkJN+5RuiDXXVhbKeF9Khy01M28QaQiaJoUbXdHCMbQOgU831bc0gJW0eEa316uYBurjlz9B0LIf+gqOXkba
# DATA Prwt1kJeYhprrMjs1bfxOBN9nm/TIk6gGlYlYVcFnAa1Del4TAU6AezHKtjNWyC/pufntR20OtXYl2EyATCD0sr1CgioS+XAs9IP
# DATA +JGNcGRF0J7a8sMR1VtJVlfhIi6ZmEhFoOn9u4/eKj1sXy4/rMl/VG3MYXjAITwu1QUA3W4CCnxeO1ZEMwBpCczfPFdFq1zFdHik
# DATA O/SXl9dpA0xxWbJy/TKYlHUs/EptdbW2fNkq54XsEjuX6LXLSOUn4mhxM7yT0EMawcHVEezAnLTdqCUvJl/uvvko2JE3knvru0xz
# DATA v8F01U9xc4pE1VokQ6FrCnlGOnukhJ3H6lipanh64tG9Ix5CfN8WD0d/mHB9gbbxd3oI6qGXQP65QV+80KZju340UH6Kstp8C+ec
# DATA OSztBmKZGv7s5pG9eg9s2hOA0EStFnjt5CJmnrXQ2EDU5hM7qqOtd3o5uNCkBFmrjmgZiWZiR13NfgFYc5HxiG3NcxiObpPhaIa5
# DATA aANvf0ARrsVntrHIfOnbmcKim1MNQhcBkOYfr1CNXiaspoDG/r9sUJoiyRSaBBwTD9xVPkf0R+BVf+TiL+DENtGEr4ALdyNxqvfS
# DATA EKPCVKP2Es6mzsMKM+knxIApjjoMx7NywzSjIYUv5kosH4/6MHt0xvaPjtICQzOyQpD4/oieIuoI7elZUF+hZzZyw09ADgHv7B9K
# DATA yMzfQmBmzNHai4KOYaOx/66TGK+SXJqeOwDSU9vcCThmOBxggPXw5jWfSwC7NvgQg1Fn/ojGIv7dK/SDlATx6rSa4JYEaY342hk1
# DATA gvG7ryTvZWfkfQfulej740R120nspTE3/7DJEpgwMqrStcBk1GL4CaPw2bv1TxSR/RrNDGYmbyTFQI3xHUXAVE4+cSUO5eSE+7X0
# DATA MZV4nb1RiZsDoT1ZV/unPh3NgwzMnl3y5U9rapOSj/IZKkNUFwMqivukEEs5UuztpBTDSTKmdAMUYbxuU+P820hXl5aWyOz+5Kxh
# DATA AscxnIGcE7G0H6lXADPhPUZ/SNXCMraAe0Gx/iYGcDV472FL9intBEobC76JCIEnAhfkO6p+bW1VP+30DvrjXptfXIc3MgucrNPy
# DATA S1m3DMGIxxIBIT7jJWZHf8tGXQd4DCtKywuzQojdfnmBIEZxLFYk6NgviRf7tnNAqY145lu88d9iQgDOzPyVdNd2zcRf7qGjaQx6
# DATA nOO9/CWNLGaI8wwY5dQEgZSvRmF5/o09uH+arG9tVpz1eQHxXoTT8zT5m2HrzIYifc7Q5Gim+DEFIgmwnVmTQ4tUOFluDI6Me5sd
# DATA cYPDOjLjSgp8b/leYyE8xfXMnNx/wLTcT0NqSUwgUC358p98yGvHBYa9qWF2DQnVBOa6u+UjydZ8XCaNgIutAt69kl2b67fvbt5z
# DATA o+/mE04sim5ETrEQZUGCgyAvexHqWXH4Yrd/fExXq3PhYgnXLAKyAtFsoBGIzpUo9KQK3qxQaHUJg/DgERZVj66k7CoK6o2+TjiH
# DATA CQzh9bjXBSE3H/UHgwzz0nLzkACG/griYAs9LTXKJeOCtCWg0ySoZtztnHbY77PX5/6ep3n/CHq2vLR2/cq1q6pDJ+oGbR9MJpP5
# DATA cLqUmKR9NmjofJg1+EjLeo8IARBxz+ySLiYQEfEoLe9H1VSwXHlj7ygVbuwcDFjHAzH+GScFbuwxBkqVQlvIQxh8gi00CmEr5vVF
# DATA tcqLahSL/KCg5nYGOBZ5s99rSOiO9gE71PbaCFGAyf04F9CJ2qCjk7N04qB6ECTL7I8m0W7Qa8zNq/oxUhQGGFjprbu3qzvvbty5
# DATA g7q88bCbVI/yHXRSry8ugvtyF2QLmLrlRaoDkU9RtanmBF12l1BvwYYwJOqcAElGQ8oyfJXO3+GoOciGnX6b9kIu4UlCnhJgg0Ck
# DATA 60C9axOCRGoYiFClt1ujFgTixknLhOHXl6/XrqWvTGRkoD45RTf1RnpleeX0gGrTQAtqjnf/Fob5YPcWrKOlL91D63wuMHimNDfP
# DATA Ag6Om50cdIdnSfVB8s1vnjtoBpOk2nYe3r45CRZzddZarixNpBiraLJgrmnH8Mapv1Fbrq1VW91Bp5d9m8K86leuXlt5I7t6/aDd
# DATA bi2vvnF40F49uqrerF6/en21fbh6ZWV1deXK0eGVa8vLWWu5tXrtjTdWrx8tH6xeu/7G6hGInvPu26KJZaWy+B5V46zDVtsO/qJf
# DATA BEgDGmIKpKanipefZqeKZqoDDIygd5nakiOjC4dYA+oX/Pa6xv9guIFfXO0WPDCuXbtGr4C7wV9LhQMqJhML8FQ97CLcUDWfoz8D
# DATA OGz+PCoROHCCBapSakodFodMUW+QKPPDfx3FYXhb8RwQ5XsS4IqBLIq/xIgtHartvwh8aCKfNrRIAf4dwWsAdrq+VEnUxWZSiKul
# DATA ZUMp7JKNj3z4PmPxyUTdx0RdfGjkOwqsd+SvFyQrplHUpXxP4kwFPsf7cV4QrlFIvSS1NM4vXaJv97Qcg7RX6P0czYkbOQKncHr5
# DATA veb6IBkeEZKz8z6272IiR7DCIH0sR7dtXEB4tYN++u6n1MRq34dQLCzzHWVgi3udj387Huj7oo6MYDng9XJtdKLua8PGm9rlI3vS
# DATA GZWGtf6Hby3Vl8vl2iGa9kplr4R6VcS/HC5zZRaXWV6JCBYrrmDBJ4ROFwoI3l6GI81wBIO03NoIdxPPr+YJ+RKSWqVesFfobcGu
# DATA oLf1ldrycu0NPhoDKeKd+7c3bj54BwZ2Ou6OOmAehKDTJZAqmPLS60v163AagsakTloT/efiuD2YJlbEpeBgj9yCrhJOL+jF6uiJ
# DATA hf1fNK/qQzwT8WkVJrW+CP+1z9i1bJH+lUpV0biGUz8XFSHuuleNj8Vu4rzOKd7EYs8mEr9d/wlrTQ0Cej/9JXwxASwWVRxmCSOr
# DATA TqrFvX1h1UaQVLGLIyG3TiHcknPfiWR8RSOFU+vVZViWpRuOHG20afZmz2OsTCEOJTxosogGVKaVJPhGXV5z56P+8WI+HsDqIJ5h
# DATA rMsh5wa1+iLMg5a+Yt1gtlfw9WF/mBmgzNjnsI5uqf24aIMKPFjDGB153j4RjR+eBRQ0Lt6Xw1uQptt9jZEYjAzhUoqXZNTNYa8W
# DATA HfAiNL6Ic+Hb+nJt5brlWzHiXLgYl6HAb/L/tGyGgp/Rq6a9yN5BWAgZznTO9opTc9FaZ++AC1b4+PFjXWEsChz66LFPwbLkAr4q
# DATA f5x8FZDgVu82GxQ8QAUPySOSQA5ENQ83HH75Vfu44AjzHAEFp0lkUYnBiupyu/oVo87CFDTwDwXaL42QQLPx5Izm4slZ2F0CG68n
# DATA Wo+e9h/3srboKRpf9WKV59S5sRlSCqcPht08xFOeivZ3oduXzJBy7rS8RWmuySzkvqGxBzL0tE3kVLALcAoPxp020+FY/VmD/6yV
# DATA ymUvfiOauU1z1qmXnVheRme8Eqer4RoMyBKigb4apGR2bCVlKrJJthKvlGNBKRccLbPtFPXYTISAYfvTgMA80FCJdm/gRSXuMuBp
# DATA lKzHN3+OGgcQ5HNAGSpRXgbYJ3/9wW7Tgd6EH9sbtzfpL8SblIiR8LcGgkzL6F7AAZnnLiqnKnd7c3vj1q7+FaBqVmKwmPDQwvOq
# DATA Xw6argsGrWEM8D7WVMcAXGWaHmCwmwUg1wl/6jGPCzCNxTMNCrdQrslFh6+HnlyvkgVA+MFdKBOANu9dwFkqSA6p72w6Hioadx2N
# DATA iTJpMAuQwHWCMD9Eeyo0+NwI0MPs+2MI9fABayseTOzEeAU5acaC4+NcEuBkoTi4VIM+RyM1O7O2J0GUa+hpM4N2P+lxUUlqVa2b
# DATA KUoIlk5oRzS5n/S2/DknuGTnzT+i79XH0VAxJyE75Z7CSA2TRX2gRCZnmXX+x9bRCI7UVrfbf+x7LXBn+902CLSPvdWlGsrOHb2E
# DATA 1ZUldCzMjqrBy7U7mxeK4upzCmh8DVA7Hs+cyy//L+NGo+aJEfXnmEUxcXg3VacK5b0kiNlDdX6qEyBrl/ZKp7QdwAcJorP4505/
# DATA PDyUD25n4DuJ+1I83f4g5SRF6KjO+TLuYnNqJ6AHmJ75JvUCF6BpekR/2CXg32L2Ye8N+5B3uJQedHptvvOhBbif13jeuT8bd++t
# DATA 33qws9vcvn8f9yKa84zQrnprTcV4b6DKYUgpasttljr9ip3OZCZd7A8zLDsytpbTWwwl1OOUEX36GWg++4+yEn9A1X8juQ+u6pAF
# DATA cHQyzDKbL7w66LZ6vYwxQPWKnrbOkoMMAJ2ydi3ZwNSCGrqfK8SSGO/WOuh0MeCYsbwJlRelCbrjqb2PenQQ0RCrY9TnHdfJdZpx
# DATA mzaM1ujPzZASzSWmp1o3htgj4YadmjgJ3SzV0GElUKq2Ux/uS1NSrKauAADm0V0ZaM8+Xd2XrsmRVAKx6Hfd1N7KvqYfFDSUeLG7
# DATA 0STB5f725sbOnPXluE21PwRVvezdIIdZt8Wpgam43QE1/a456tOG0tmeZA4yOL/8Dzt5c65v8WhznP4MXjb3CtYW/IP0A4T3z9G1
# DATA ZoUiwtz4KZlIEm/EuCGqe63qEWaTXF2BYCq3Nohn5Lqcx8t4DMdXYE8v1H64FuEuxl+GbgUVEaMP+ECMvWMisk/JMQYdnIsjqV1N
# DATA 9z3avnfZDgDC/U1FrJBzFH7fag3W223+6/awjwF9W8POI3UjB3eRfedE885PmzQDfe/CurzNpPiMPGi03FRPzhHTtTUoq2vUIBsi
# DATA 8cHUgbtm54mqeV3dDDgFUgvz1ZU8URbwNQNGYzK3qLPGxRuBRYDe0IHD/YJ/7GGDv8RRE0lzokfMfFJX1DDVJx8p0c3qWifzcwLZ
# DATA BE5lcRvVC7eh6ufE1LPmTlGo4OTFBaP+eqF8YiuoG1kOxLf4LrOwdgUatjpq4eCGxcq2NKIFhkQJQlscLRjqezEftPgtAOrUWUsA
# DATA 4chcYlndrA6sfkHnNA5vM++dpJiiGr+eWqt3eBLBZg9zZEbhrb1MmS8/Yex8crlDG7PrUsoGjdIFL5Tl+XOpysxwNMVeJjlsZOZ4
# DATA IbzXSRdnMiKSV2GALfVCP4QZ+ELdTiRrNZKpN24p1HLQ+2G3RRfAyE1TZJzTin35qbg5lNpWtC4HgRGYuUmWQCYBcejiIRAL5WvH
# DATA eEn8S+pdRNHakGLaIdsqXLEWcd3msyNS121VogVunSs8Mr0olnCEboOv3Kqof0xyJY3EyXTk3EUCzAAzr/RxeYYWQcvVcE4/GZXo
# DATA JHfFR7PSbnACS9aIxYWrgg84dh3bpnBI7oeLMWMkN26fKZ+vXc4VUxbAmHgKsiSy4iBo/K4elw1Lcm9ZYtRblcq5u5eh/fiVZ5Aw
# DATA gPBu+in6xHmmb5HTkpUU1bcTmYpSbC5e8z6kmyz649AMCBjxGKk7dWKELjuD0bVPQzg5bah7L8UAxTELC1UgBQEnv2ehL8KVDDej
# DATA 05RpaSG44mgarReg3gXEavdJhGzLxfA3QkkW2Y2YWg0FZ13XfnyPT503cHp6+bE6tp5pyHaRoxchVf2JoiPBJMKFPNk/hfkkWVr9
# DATA H02f17WyRWVuJNImVUrjtwyoQ1odaifZE3Y5V1SEqsBpWW1nmNKgI/wc/iyjSW7QcfLaWtZaMWJ5nMGGCkLM1k6X970Im5ty4AEx
# DATA aV7ckHzOXfzo4VNQGhww9QnkWNF1L2fwbcPeGEoGJkOMtOBAluBfzrmsTUPnxFbqidY1aZ5M68IcEfyXiIbqPGLB2oEU9vTK7duK
# DATA TUV6/WwdouqJA8IEdSmhVO3tHMDx2tkO0OFua7jZO+rDCQcuIjX+LeCSmmhIytQ1NBu1wNemBOahSgK5R9T9V6In9UctUK6pjrRG
# DATA qhtcQvWuabGpdS3Ng7MRztgSLB1UWQNfaRd9lB8mbybLSytrly6tIF1gM+rR1eSSfh5jATBG1nFxTxLdOAZWZu0c1WN56yhLMJRB
# DATA HBH8Ra2w55DKAzpiYYsA1x0gxJ8UThAOKJxPXdAX2NDbRXEGW7Ep6TV63Bt3+73jr6dhXXlR4/mgNcyzwrY57RMW4iTz6nShBF/q
# DATA /o7KY9Rx2uU67RwPtUxG1yg0ux+OxE2qyS2Bb0vWOq2YrQCr08TlbKwYAlmtUPZGfrG8pP7HfXz99ddvwsQkhGNPutdu/7hzqKgM
# DATA iYVuv8njYQcREzq9UR8JB+MvISL0EXRadSOrqcoWHGkTL17yqNWb5BB5ZSNZWjCZU/Qe7KtdXoK/+gffa+jhkdPM8KMUR9pRe7Th
# DATA b2KM9OVp8dSXGToWgw7Gf008DvpyuZEse4k6hnh9IY0gVlHDOzjpvMI8qVDLm3KiYbuGX6tbautA3WPHo4yuqmmtlmKmS6i2yIDx
# DATA oIcbtRfuasQDM/k5sRtpFLSQe9HJ6ZKsBRPzmEBYEjNh6hETd3lKrwwR92IMB+oJe8P1U34pAveUj94UVJxUiWaKeiDYXMDVzEZK
# DATA MMDM7YZz69On7ff6nR7MZ+kSKU9j0ygvbp72NnpRmsqSKR2i4gCK1NrR25g7Zbx4UVRZMYXT0E4f9IwQbyU1nbHP5UTcywiyh5yE
# DATA 0w+hT7hDl/rXlpYg4Blk1JxDmhEupNn/kBLBzKfVIz6h9qQYVNHy1ai5P6cfcNyejEedLgAYf9gc563jTK9m7QjsR99yKPRycnWt
# DATA 6PgVYBNqdxwddQ4hdUcCFSOTVWLWKaFYehta8v3o/VOfynwc4H6lXoWjoW8YCPgCBKmzsKkvT9X+t9h2+n/fSDaeHHbHORaGNFuw
# DATA gQbD7BHMdNIek9eB3vs5oRWAJKoPEHIBiqXugi5XnJXFsyB9cpAicyd8nvpUYjw8UQRQwvUXewJ9e/4qWeovLy+TKWWpf3UpgktM
# DATA hjsS7YtIzyYqM6Xj++2gCyl6hLWope6IHbDQ8GeV5OqVK6tXizNXAb/BWmal7Yqs5GM1Y6PhuAer0S7IxkUzWoOlyUrYULycnZZq
# DATA A41MBWW5viNFHyelyOu8dpSf9Q5LupyaxF5fY3gZzAd1ghk3hcFZTOoR+mNNNg7vVX+Tq6cAYhukQu+MThFwCeWNAtenGsZ+sEto
# DATA FPp0C+kRKgfTOcB3NuTbza0NfJ4Nh/5zln46pxgzDSbpFpiVEO10WFqG0CZd/MNOtyuK1wwWmkFuoud4M9RJSAHKQxUxBkIHwSXA
# DATA dZ0iT7ropBVHTyIwWTbwH9j6isqABMdDXx3FXeKXMVxZHKogEw8ZFdO8idftTuu411db/TAnnDFdWDVFm2v56ur1tXKN88um49FR
# DATA 9TpEAEBXciU+ZuoW6KjCvEr8Fo1PsC4HCU9LIr2pDVogXglxC7f64y5JVkfq4kuiMjALlPHkGKy+0XvjJA3AaRSp0KzcRk3OiV6T
# DATA 3mr18NKhDp3uGW4scfbcMM4OYosopo7Rnm2NOYN9CW9LhtBB69TNFLfZoge8U7TrI/j1ilGy7g0a7UpiReI+BF2bpA0B1jvoA9XE
# DATA z7YCypKvgjUkVpP3WoP8pC83BWpJVf/HvYaLf0zw2FSoUcCjJPzKyFNlRBPDfiNZTxjHQJPFaetDdV+kAxMAFDCzHolumO6xkxEV
# DATA fX+sxCVV12HWGYD7DNd32D/JUFmox1ZLttXcQchW8mGWDUhUjqx8t3Wm/qvYcH+MyOg0EsK/QwUzYEBL5mqx8fRAte5uf79C/p0s
# DATA hM0LF603l+2UA9VnOsPMwoDxsV+RUL9tthldzu9ZIt1BWVcOUy1NctvjXg9loMB49m8GodSAlWICxkL18xeOnZAxRYQ6FtHfWff6
# DATA SRFSBw1Cpv/1jKKsgxWFURm6b2yF8DPIA4wPWYy2bl2vSV0ua+9fzYkEqvds37OzlEsrqzfHT6cp+FM7E5E7gbkFCGc0mQGlaKe6
# DATA coaaYvhgT+siFZXjlNNDVy3uiuRTvZWs4hcmnxWyBW41VN9+1JugcFb/hHDNn84xfVaPE0yicPKFaWpz8jjBNJ19FshorpIaaigE
# DATA YP8GA7Omub0y99oDdU3HGxVcKMad/AT5YNI6yIHbdbPjFmZgBE97tzJLznigkWi1CDACcJiqP/GWxiJLXkvuZZCZM3+MvjzILdVl
# DATA H1w8/PvWlFPf2OVxoCRpCKNa7HWhF+u/hBD0jlH+RXRxhU2HU8MCbNfnaC9j9DnMoYcIkR/PAK6Na/D0LkJlFPhSaX3kJaah4XG3
# DATA f1BKL6Vlj2JBlwcSFsD6din3eOCIzSjBQerykn5j3D5cQOHytImcCv+N4Jh/MqnMwRniWTivL2KbZopK0Wg1YNAmw7oYIavg6IZa
# DATA pGFE9a00BQhFb+GAfzXFzEcU8ezlT1/+RJsJo3ndgcaQKNBZ2mXI3gTggLy7eLBYeham3s7Bs8j4FMR47BTujaZbh02jwX+WP1O5
# DATA gpKlcFQekthdwr90aCzn1qjhieLYB3VYIMgq0W+cPUMyHdylYOMwGKoABAXlSqc/zqFf4rHiZKBWOQt2FGUCB38FW7P0SaD3cR0x
# DATA vZvT9Y5TjnNCCvrFXVaPyDDpKu0wIblXlsBuIqULYP+1aHF1bYIXCqhy+kb3TkJEx9V8D+HhCAiO8ugp9vpH8hoFy/evmbFqmDi1
# DATA e34Lj8KuysnAaCoMTEWEqEX1bvHJsIXgN5HHVZ33YUJ3Qr1qND+UcBAJ92Dca3cBl2xu10jZq9dmk/4iqERoSgtn9J+8aXmuJ+UL
# DATA ghEncfaFThz5jPKmiFMKXDjQlwAm1JXzvnyKiMJQzY/xmV4GgcMHwHdY0TNwSrO5YRnF+JmLY+50ME5geocyKQk+rHYN/NUkEvXK
# DATA kXg8dar+Za6MMc7c/MKAr6tBIxozpGQn/suHkSRCk1Cln6OATaDUMnUXXCtRH6fkNJRIOpCnTiimwVU5GfQfw72vn+cQoASi1WFr
# DATA SGaJXvZYVEaXBOF0mWyND7pKBEOR5/FJX7Wgr5vadNjqnSWse4Gog5rQ6FAtHYLLFACuIPoCLjISrhQsUKq3wkRwrggXCPkZR+mI
# DATA BjGtToPdqzE6q46aTfyTfedBdwFZGzKZw15onTHeFbVcavpRNwjtVeDX/eb27fv37nwn+Yh+acndPLh3/+37d+7c/8AlyVGM+Rq1
# DATA qW3SS0ToK1HEl6TTkl+SvgN1vk1101e35xIfOgywWw9ukn9WeBAbzAfd/tkpRQRinRzKN+Uue9oafogX/3RbV5z8z49/iYKIzlNr
# DATA ffphr2lxTW2whz0GF2H4Dx0fam98IotYsdOsySbmmpRNvkyZrEw3RY4w7mpQ/B/dGsUZ6eM0w2vtXIaSEDzwmRZRa+h/R+cwTi6B
# DATA zhaiPOW1VptwMWiD2E0kTNOUPdKu2yIWskDkJecdg6nEsnmErca+ZPRQyN+AflW4+IqyvvxndD2D1Sbk6B+SC1oYCgqF/4eiAMBP
# DATA /bG+3YjTRX8n2/eTuSD4ACcDYS+6unp0aS9N8OuAIcluaHCG/f1Yreo4cLONvoCE5p8hqqwNOJzeGLExM6HlfSd7k3kuwplxPi+D
# DATA LSSRoV9wn0HJndRRn6PaigdcNfvo+Q0PWxkPIlgvfUuM54uusRVFtA4zgB/iDma/RAAoFidbLdGAznhKqlJ/xCRTH5PCR6O4PQ3b
# DATA BbS354qB50m12wrQRNjV/U+q4K9BSlCN8yc4lkpi/SURsRw6h7jlEByKkG8cQvQMyelzSv2rk/6+qIUNpkSLFofYfIMp7LlSSjHz
# DATA 1FI0+SvCntC4WuVwLP8nosR/jgDGP/XiD9ALVlUZVkiAQmFt0MnnRJZ+LIMizrCeYXasrjtwf4gPmnYrVIG+toft6KZTDxNSH+uI
# DATA 82SAMVZoa2ReD1trrFa0alE74ht/PxLLZRG5KhEIO4NcVh208vxxf9iujZ4goJnA2KloOJwKIdhUeBYrfJmDPwCIxo37cpkb+fyE
# DATA V0SzO7RboxuqHTBJrEcEPZDQxfIGG+3LbkQ1cHTdMF1fCxUpXlKlDDRxnd5xg01oZccNFRmzr1uhzACoZ1C3A5nUFDb425t3NnZg
# DATA hgNh1w5XHC4R6wga3dFM7Q6ZjLU8G+6xYhqFdVLiAHr3lHDS0V/2ob6Id3rt7MmMM+flTyvAdX6UWJd0w7YQND3GyNN0X+YjYxpG
# DATA 8iTEAg066FiE1DWjbd1x7YYDd2pbC2Rf8JQJGA0KX4srjLYW2hdm8T3LITaTURwOKi7oE+/KhFMFDN3pCa2ircIR64pgadReV/P8
# DATA FGE2nzqymyUKFGYK6i27i1yYlg2PU32WY80kjDmI/LYNkXNGn+cUgL/vy2Gze1csE4UTCtPxry4VwZE290wwmJ2nhjtGz25vcJId
# DATA 3i3wOkIOcpzN6vGv6HhGmv/HCOBqnQWZ42wumphOFwLZ1ZuYoIF5icMnkKCJCK1QY57EZ3c672ArrgVn52IAlqSO5hpfanXK3r36
# DATA 6op7sszcw2FMFq1/dDvzAhNFjHsaIKGdzqpUEEAwjgss9zz0Hl9WovRYnXNtdTvqwk0uhihAThdRdpUy3J9Ig+WfFZ9wko2PUTuF
# DATA Q0vwo+c6vc+XL0KZUbfyrbDGNxfJqMXYntVLiyxGA51igI8rW0ZTCn35ogLaKKO7o69efPk70uzTrel5VCsXdhYEIZ6Pf59DHiVc
# DATA WqZ+fYmfJnhS7kxE9DDT/pQagan8NZf8g4lDdfJchGLur8SF4znfYJ6pvv0Wc57AwCltCF8h8CZiZ4kvhNqGr8R+rd2Mau+UmKDB
# DATA B17+qGYz7CIfALWhkVNEmi2WYTSviEsvSJhWeiFVDmJi8q5Fh+0hOose49+1dU5GvYVvjCZI7dhGs6lk8GazLL6EK3pT568upf1B
# DATA NtRhRocnfdCLNBhAEUCQURYGZWGfQeFHw1Yvh/yMiOEHMk6VxW38Rv5NCH+QRhkCCXSu1NYQxWp0GalywHpVQkwRCDEiKMHfxwRD
# DATA TMwtxXQb+UmVthInXe0cnYkHDssCHL/gIYOgB8+589S18eBYJ+sD7M/OqCoyvUKCEtCqi0caRLkqMkqCsUp4TWCDrDr1HmtXLOlj
# DATA MWRXHlMTTTc0VOUOyMkqeM2dj7/U46C3zmSMAELQrKUFxbHrrpMlkopRO0NEqaxa1fG6N4oK6IDKwgLaBWlqM/bOKMnZk8WL27AH
# DATA 0dRWDE5bcWdPESCx8D0tfPF7JizKkjO1LwACn0+pacgOThAEOTzOG6BUnzo2RWnTOkbhqXY1CkuKPV11orULytt9w9ayRjqjp0iF
# DATA 6rMq4q+oD1toVWukSNRNSqw5tUnEie3/+XUAvmT1lFBlLNkVpV/bF0O0ZeZshTNgmAowE9yNqd8xWGbwKWWRm9YscUp3SQrb8qvH
# DATA bEPTmUKEVc+5+M6ntNvm66Ur0QZdXl6aufXxULOrrPMKpjprrrO+9Hb22l5opiGhS/FbnYa8LD3luSz+A6VFCmX4VTNygIVbJAZf
# DATA 4PSAHxFSpxdLbFA+vGSw4jMdGsxWKXwIsIEQK4c5XsueSkh8ZoxYPqgvNrUJXQa41jBHsAZK8sOdYxlbGY+EWZJFbIl2S/hzlL1E
# DATA mph1U+dTlwIs3V1KKQLKmBTkqUDAlMMh1GQ0lGud9HPw2dIAvPFFFEKcXURwjiZnZnxT8hdzepV81NfdedBGRr+uShKs+Rw9FqJG
# DATA PSStoEYfiT4OMuN3zV9vYcqChM2gIgM8h/mQuBDvy4JOKVawfueOi9DlmBF1Fi+8kBL+hnw9sIBj6ATvJPTWEwfbBaaM+mtzaXL/
# DATA o/k4nJh+pxMG7tmOIgqOTxnI2gDBhSnIYHTTRtkmDDXGRZhvNsHBIZbZbE5u4C6iM3e8J88URWDkBZei3dXrp9OJU9477PTSgya8
# DATA zCgeomaRKqbW518OLkTsDKJRBL/F0llTSRv0PT8oM7P1ujjn1Ioi2vsTOjB9mLELjzhTIkEZF2QaU69O4vrNxWQkhy7mDvsii+je
# DATA FUVyx1w1NmryiyYfyXnsEAy5Jv7gT+zpODuFja1JL7dhF/yAaL1UnmdQsbu5oNFCSO+pQ7R0eLGDx7uCy70CL5r8wjmRpyxq0RxP
# DATA 74R/65c2HbouON24CB+IXM99HqM9P4o2sGQJJHYhmgdXNx/l4RNuzni0Mjoiaa0rnrXI8hn7mY25cT9lUgzTn9mO4G22HGFgfO9s
# DATA xghIAko7LCNwWp82tEoyawSeGy65Ind6g/HIQa9Bv5+6NXnC5Y9cYOuOtyG+jMuUFJdmmesU7ouRGCKbVBGZTVMTOamtsdRcFDTX
# DATA lp3aHO/e+cjVv3LM2qaFSq1w31IHnHwbWFR0AxejIrYg92uGVR0QBGdMlKvBFGuBz5v0/EIsxShs69OoR5cqzZIWRIabKBvVKQWA
# DATA uGeMNdCSTu8hl25y6Wk9DXkI/uAvZ3TLarV9KawCeRYQDUkXiZHmRWeQ05n5fTbHNf7Uh7Wm/CDTzFTeEL0lR27vN+IJYOACpAZ+
# DATA I+7+BrK/seGJZiWi9f58l+XCY9HYFqaSCO1cVaw0bWcauZdyGNEPAncP5xYUUTPoJVRc1f1bhrHohHmF4k06XSxfpAPanjFnH3QO
# DATA 2K+6GzPXymlr5pIZ5jmHzmBm0yj0Q5PFjs4UhWlSkxh5RaQYmtoHTmhl12CWwNY5xcy3+ZnFA1B/18iHqwf3h9KSyODQRP7abIo9
# DATA xhG95aBOk/TIxQRdpDxtUxwMRFDNPNDIEAz9GTpSYhrdMFbOdKTG7gf4ozSo6Ex/DrGZz2xXKTTVRfa5Id6bELQrV3x2qMo4vn74
# DATA o0l8sRSyAzf7lGHFsfxRVpVvYftnkAjZQMPTRbNlfF+a67g1aevkUTKVvVGONTEep2ARC4gkLY68kM24+esrBItqGu315bvI5EYX
# DATA Qj50sn75+t8/54Ryq9gAoLUtCEGmxHAzqpnjFL7xamegtpc7AnOQ1icQPuYWS7QS0di/qpgfJQ3U2F/+yvpMo6MkZ88Gx8gX0/Mw
# DATA BKDihj/Muqmk9UDrySlDY8wjKCtzjDofRJOL6q+AtOqU5dxy/7AUbUGTybEJ3rsl+aoc09jWk85AzTBYA2qdgZFqjYYHSK1zOJLI
# DATA BUWThGioC37wSaDm1lXvF4Ad44cVTPsS5nopCkPxhQu1Px6RtvsR3LIpNGUakjXVIEJYiq9y6PVxARuUl29R28LqnsInJZNhXfDQ
# DATA SbhkbDuX6DzRjIFcbj2QoEUls6XhhQXVbhNJqdnE4TebQKTNJk+AEztGPkELArIpBAUC7CbE9KlPEzr0Hv/Xlz9Rm/fXFH9R4GA2
# DATA MxoBm1P8BRMygzhDgAcCcgkBjHbO8lF2ukHJ0OUgSu8DVWDvK8l72Rn/BVDl/Of9Hf4D0WL+euf+vdsIB4VPyzIuchNVM5j6qdM7
# DATA 7I7bGo0P8znl9aSH6A84/mSYfY/AbygeDENDx91uAg3UvubpqyVf/puNGn35KUHHMJSHCV6puGgyP6WoW8GXKY7FTXr28qeAenah
# DATA 1fhv//W//6T/U4zooAvCheI0tcHZ19IGYFtcXVvDf9X//H+Xrq6umr/x+fLy0vLaf0uW/hITMIYwGNX8f9L1f/3114HXqAOEDPA6
# DATA QBcDYnV+PdJLdgD6c5h1s1YOYGUUB75cW6m9sVJbWNg9AU97WRBTZSajE3WUIigkh3EhlG/nGNKKnGTdAUaLnQCHBbhR9bY/Pj5Z
# DATA wELmzpXs3tqqEhbyUdYCrDE0fkMku+0jKJbh6UnrUaZ6l0H8B9ia2zXVt2yIQfJtJXUcgLQBeHm9vnEgOJTnKAIvP8kOx4TfAfh3
# DATA IHQTFukC4GHPOrUDFpvuzhrPiTq3ZafTvxBTdqLoDr+X/wfs/2tXryz7+39lafW/9v9f4n/pOM/4DpLeWFhQGyEfJefJ1rCTn7Zu
# DATA dTuok6BfyQTDjnBbl9JvD/Dh4iGWScs3+NvvPR7JYiCxPc4OyApTNi3s3Lq/hQnO7mMyTcRj/rustEfJyXLcOXWN6u97bed1gG5U
# DATA 8juHTuicZkHkCr/P6+xRXlwAbkOqmn3o4dG4RwA7w2ycw+lYGvYflzkVm0793X+c/NVfwT81zlTnIBrIhjA2JVWlraoLPsueDNQE
# DATA rY/w0x6InR99lDgv3sRsvLfhVlMuB9/nh+relNcUXz0GiABVCc2pfvLRR861Za5vLifLelRclIXo3I0vq1MeHKdTXBOI12cl/Dpp
# DATA vBmtCn+X1UxPFhZagIGRmBlXN+lHHbiulYi6KphQRqdj1WsAis3XFr+7t1R9o1U92j+/Pqmav9cm1TXzY1W9uP5G62DfeaL/Xl6Z
# DATA fHOxNsryUQlagfmHrCti4iDbSf9IJ4N9jRSBkH4lhcL0WM/dt5LVlTKgACvKgHVjiNbNHuo29DlFB4z6rq02TacFmeFuaExMRTec
# DATA Z3wqJcny2v8ULp7g5pfQtNVag84u7Li8Bsh1D3qd74/V1Th5DOdgXW1vHO8kmXDji4vJdpaPVduY7DBp4YFdxWurRs6raHcaaA5p
# DATA 9ExnW4P8ETCcPiCODrNH/UM+R4+SYef4ZJTXzLKZDisye83sL/20rFcYJ9+fSnbdS5CXJIcnrd5x1r6hDbooDZi8TQ4sAnnU01Ap
# DATA UVBXLSfU3rAzqBa0YAoRER2mD3hRXfSQaBPWrJLoXVu3mxb+U+v1H5cgtmd5KbmUrF69ov57/eoannPgDYtbo57s1Wo12kAcVues
# DATA zS6IUP1uOzkettRw6Ap72B+qkQ/6kP8EchEDVuJYiU1qHRAd3GAq1tTagkiha+tTEuUWUE/r0EArIn60s8ggg3WQTke01DhGFoNi
# DATA C6r/not5iHmklSiYfa3XIdo9hzmfVHAlznn2xORNJs4yM7NWR1INJM7SOS+ZOvOGsGx1ZLyATNSF0ML1rU0RZdZpqcW8C5aZo26/
# DATA P0QGSqTQXseUTYDzjYmyl3ExzYeqOwUc/q3kHHApW6DprwOQezZJFEGpgkFL+uOwoUk5mVSECywwoYra063ucV9t2JNTNZJ3d8D3
# DATA BGloCpN9uz/cJLYUZbcVm9dect7god5Qh91W5zS/ISHKVbfoKSD9qlUg/wZbhW3q3HQftgMPYF8NQG2FQ4CJU1UtXkrWk3bn6IgQ
# DATA kNH2gEi3iuV8qCjeslVI2JQrNgZ7UZNwLbm0mEwc6xj3TZEu/YVGeDrLgRbgBR8B/B75ZkOeA+IExP31VZ5KolFnv1j+P3XnSNav
# DATA OT/UVZejMTtGzosj+JRNuq3gcBb1mDPa1jYJd+KM8x2plTqA4mON0qxiVrX2WC2NYtIasrs1PH5EOaobgPCv54fmhWoHuES1b5QY
# DATA cu4SZWQm+yRZAt7+GFJElEjmfatGVb1PWuS3aiTuvlXLB12419VSQKlO3noLkn692UiuwR4P1OdKih2MIM8z0GPJyMaIr9UaDBbR
# DATA PEFDzBe1YM0fVQfHablGvdk6LpfOoz6hahA9AhjcQcKsm3lSB2Ht9vru+s31nY3mg+07FXXDf1JPVioz6tkl0O67na6SjeuK9TSX
# DATA AGq50+5m3qtVehXUNwGulB+eZKctGrlqvVTUrXItzwANeKs1bCmSIkgD/FYtrZreFGNpD4GnuS0BB4UkYIralTQQgRrBpuV9psRr
# DATA LUlV8xgXuM2XQG6zc5ISeDrAZjp/R4IOiEggihB7S+S40nBDlEv8bBojlvNkHRZ2HtzcubW9ubW7ef9ec/f+exv3mg8ebN52i69v
# DATA bbFTQyVIijCluu2NB6rLWKlVFtdAoiiRxKX2kZfNgewa9JbDl8WnOKV6A+I2U9y1ltFUFsEef/k7eIQYiuBvYHAofiyQZ9D4+Blm
# DATA c7bIDgFKRVzD/osvf4n2yzg+o48pVMOYKz13TzqjW+gQkCyrY0mMlLH6eKzMiL+Jzna4nUp026EdDkd7n9KQnVsSqMSooaLvyZMb
# DATA C38B/U/T7v6vVBU8Xf+zfOXqmq//XV259l/6n7+U/ncL5Si79tojGDPBgJpV7Vu8UQTqE+eWlbXVDQzTBbLFDDjl1TX9CxRB+u9+
# DATA voBY7eD31O0caBMbeFzoIsNM/wWmUvO3Sdmhn4yy0wHc76jC8VAdSQcU8qhrBfcWOKwXTNUUwcBAC+R+hp6/6J1NGtyj9jwAoBrv
# DATA 0/6+d/PO/VvvlW0GRMD5bFP6wzZE33PaK8qBKGy0hJiOqKCAl07vvWRKAhUQCtV2mps72xvvlCTmtgPCrTONQgqdWE4Za3gtpZv3
# DATA 3l+/s3mbTxVAqnBRqDwwWgIf0w2BWMyg9+dLOFXqAM/U01J5EkUFX7p2rTyrR7YnzbtwWt3caG5tb76/vrvhQNfj0cQTalMGXfFT
# DATA BhnnwgXH6Z1WHv/rZKzCJ0wi0cJOKhjhXoFv0a0Dl6JrPggXYsYi6JwXRK61wJWSO63JmHyTCGRX3/2NP1Bhd21J3WMKKeR8DDwC
# DATA /RsGsbK0dh3Ddh8+xPRHsiwEUPaH7dJhGfRhq/CIfyopfXnlGkUOyq/K80wHRfaiNIWl2YtGJsfC4D7uCNwIMKY4dCLRk0noST6E
# DATA E94ofQQ2ma2GZ7N0fukSO3LoiFOM/gijiifBzrXV6dzpF09XE58txXnW7+i5urf+/vrmnfWbzjbWwc0UMCtbvUdvdrIRKHBy2f49
# DATA LyLar80A+SN7kICNpjkYOjxjFlFKT/o5KuQPhp02hvGnPXCtLDso/dgGKUT93qqn5LAL6SVgV0OibH+mdf9iWW7SvfXq37aqfweo
# DATA 8/bPZq26r/iXItRJSoq9C006R50XTL4lzySFQOz6IiKzG4xIA8rJJIoOafqHdP4zk8ELBPL+1v1tdGEmAAbjmCq9sET75k/IcoL9
# DATA kPuYgmMxVpz7qF9hXeo8VVXoU9WyBr0N1Zsa3tzkeqvKEMgHQ9MNm4GiQAo4B+oZ/Na6Of1bY3nq398fZ5S5CH4cDVvHKHyYwurI
# DATA Na0ihjW1hi/h8Fe8YelVWI47sNcaeiwmCpupbVrd7+7ubu1wzdsb//uDze2N26lz6hid7dCSdUVXrTj91vb9mxvAxpSYRXoLneJZ
# DATA XSbWx6OT/pDvpPUkvaku1IrNIHibf/37YP39jeb61iadNOp6gc7i0VJmJhgw9AMADDUUTIop7sVe+jdVdXt53Bq2szb8hS5xqdpP
# DATA tSX1/5bTG/GSW8O+4tb7iZlVuC15WksgdRTQoD0ae+sAVxRv6Ovw9y0CF+tCpHnFZGbMSYMKcAV0QcPvavhfKHcdtKrqRq5VQ6xa
# DATA Q+V6nhn92lEGjGPGHDHAs2KfPFCAmydv7nqKV19FlKCLbnXr1A36QVo4NGzphmv9D7U9iemH4mNah9AB0iuA2hWEvMYSwJOMex/m
# DATA jb19eAFsmLpdouHgW7TI6OoP+u0zNZnw+eUGvmZT1o3OUQmevrl2CTPQwH/K586k3Yj0S1esejahvtQGkDL05hgUtjWQz0v4XF2G
# DATA J2aa0fWugR53lJeai6u3h0oOporKtVGf9FoozSlhzk4X+cF+9JHW1OLv1xqNtI+WZbTUUaGaWVKvtHkhPotOvRjigtmzbhXqxURj
# DATA 9yfnh121BzXxIT3C2CcLJSTuUrnxpiFmbexu0LIhZ19sDTqLZAxfNMbw8g018BL3Xz/Vbq4wAlZNlyMDMDgxN3SzbAAPWy0ylYtv
# DATA VfV5Y304bJ3VOjn+y2gEefktbVjnf2v8r/pWdf419yOopxzrrmxSfQbl9pb23yKN+Nw9XkwvY5hm9mB785YOtNCVsXZdMZxyqWxU
# DATA VmpdfH2V0CWRv6eAdjFo4k8BPNBop6DU5+TWSfDwv6WnUc0UHg6VRJVBQELIiEJ5mEgXZhtA3HSJ0Irpnjzdl5oyX23VWL4BXAb9
# DATA l/DKoAocZCWO8rD3AL7A8KGj+AqFYVe0gxWLRMU3qPCSwW3IGwY+mnZYbq2/s9HcvAv/DeUpvFrrq39tN4OLfWt4dluHzZQIYATS
# DATA w+pMhkgROOQqXcGP+l3FoJ2MBjp8i16VOSxcq8Qg4sx2mAUzUoEi4HwaOQ8aUnwiHWnk/MVSjho1JrKXeCWcxE+vIrgHCUnQFhap
# DATA vPguQtd/X8rmP4XoTwW5bpu7M5bsCInLZiDdR3it7BATOEO0X5WB39HlvPeobChzD6rc11B/UBz+i6KShxETRCUQrEU/RxWCMxJ1
# DATA oVELOyyZgdjbSnm+zjO6fLVKwJnV6kDdPvCqkzGwpgTAo14UA34UzQE+VwuKBJbaSeAtF50L7Xdv3OqlA77Iirtj/vQd7Yu2LFD9
# DATA +q1bGzs7zbfVjgXxlrIy4j2d2A7oCS1qDeZGKWI+3KJiWdt01qrvFT/O2qBjfwQ3ej0npH28keQnrSF5fySUIEZxoDOR9Ra4n3Dq
# DATA pxRZcINYsLkx43BSnHPOhY/iwAElfMc2f1oXI0sj+14VwAFPFnSuF6jLdgpYDub5yks6uoy6IdGT8VseN0FYaeyLaEX90QnA4RfU
# DATA 42a84rt8JcGPbFIdOTE1qAmyEehL/msmjaqeKweQA3vB4HgEX3Ke4lKpyTifTPQJQgOqe2lL91IJTQMXhvNLlzQr1pgE8q7MmSp1
# DATA Kh/zKWgaLl2i5ZtELsti6iyynayY4DrOU3SYUl3XBJ3C2NVv+GdSSQKyqTDN2KPSvzeqZ7LX/L5JKeNmb0F1Xmo9xF0Ib35wb+fB
# DATA FqgHzF0z1ARBniQJFGZA8CoOAh7GDsaUPRULxK0/lWQRBp9RMiQ4Gkh6ppGCVgc1hXr7I1ytPcAB0dXR8kCHpJ7JHEqiRf1yD0Li
# DATA dMv2sKLnTgdea3j8Z87pvnX/3tt3Nm/tRqZZzi5G/Z2rs20Eio6uohXKkk3N1/U3Yt5bo1ELuBdAUoSUgSjnqU436OYnFvOgK+Ep
# DATA cEemX4b9nEwL6hMdAwfaEtSMFz31bV7au2TbhEkul4PdbIaAoXNc2nEYQbgb4g/7TpYzZPglfFPRPoAcRVlfcLmXIU5KWMWUKXiL
# DATA WgtIYIn2qtrB1TW2HOB3eylFOkAqM8+iQPj95H2ISjP+gHjCfoGsSH2CNiv6A9zb+0F1nDH1L+b/zxGyX3kY0HT778rK2rU1z/67
# DATA svZf/v9/MfvvzlnvUN29e2AshOAU8rRxPY/7w85xB5PZtmRWGXLBs9D3KF+hwIe5fJ6MhHWXn3BWUm2MPTrsjbr6B0Aqqi/0TxM5
# DATA /ZXakOHC/yrW4vc2vgMKyp0HN5tbD24qRt+8ff/u+ua9dGF9Z2fznXt3N+7tYuQDCiKQGmaYfrf0Vp3cPfaSh6P9y+W3gs/xxaVG
# DATA 7dI3U+Bjtbtg0TvstvI8uY3bkY4ae+qYpABqXogh9vrDU3BGYo5VaOvjw1dew4k1spWPvk7eTK4sr5BfJTtlQYreh/nDh//bW994
# DATA +GRpqfrwyfLRwyfXjvZTZmGBFU92PaWBNlm1zsejZ0ZgHi3sEfQkNEaIGPJCpfyctgQGTiFzAVxRKsna2mrUPHHxAcKXNEJTSY30
# DATA UKW00+61UnOelGtdSNXKpmnndu6AB/CfJajOiaC2xCGwaIA+wmN73t6DSgBoAtsCq+8VtOamtVRPGI5PPYJ/1cDalEkMXCIhKyBm
# DATA Q7Z/ocHPywQGKuput+TlglY7ZumJ9oa9/BH8pfZNCrBPw1GZrxJD0wPhiBnUjlgkYQt7bPdTLfGfaPW7ujzRb8pvzdXeK1A95/PU
# DATA tqq9enV5X5MxJXfTE4mWK6R+/U6vS1e7qsCyrC3RstRSfbmC33QFtHnCnPEv8sDXq3+rBltr/n11/7J6tOg/K1+iaYcUbhcfKQtw
# DATA SCVkFBEON9qlZkBBI47cJlOeYuOSm0VSmvLd0qKzACOAJ/P0Wd2O1t+GK/vuu2lk+30VbkC8RwGk5l5/9Dag2XhbFbxreCbqMQdW
# DATA 4+RgxvK1+heVLu5gtLSyllyif8TbHsBNwWosh0mMbamL+w6trEQvZvOtL2ZbbI1avs+QGMLlZLksNxsUL7vDfDXa4vWE+tRm+LYn
# DATA EcHm6IL+kDxT3O2gfVVqJuAZGOuH6QxvtQ+2NVHe2t5Y351FsRV95yiir9blAvqKuKUVEpshpT9vFQM1NsqSEENz+CG3WeFnMLbm
# DATA xt+o4Yrf924GKtGb8G2nd7x539uiBf17sHV7fXejefPBznccTaf+5KyTddvM93i15dpqrySENQGXpLyExDjVMcmQJuHe2KRnmAOH
# DATA wNRJV4Iw87ZQQT644mm/d3+3eXf93vo7RnVk9IVTEn5Ldm1Tygc8275yGLdtwSkTh6+7CMWA/IX5wmPQl7QaiKElyrjwYguSPUoF
# DATA E1TMeEpa6lhOvtVA1oEvy/Br+WqReOLVxQI6HN4RwYUOaHRUWq4sr1w3jkqu5xU2G2tQNMbjLeo6v8bOX39FetFJ2s/tsupcf3US
# DATA BMIXQixA6L/JggXPw7omNts7dpGyMmJnpfiLbFNWT2X8Q8CII1MYi0HnFxsVD4XApCItKQ96nRhI0fQ5vHX/7tb9HU9tG+Es4e0u
# DATA mu++HFX3XbB5Kw7Bcu7BZIG+Do8xd4rsS/q94JsSDHFGs1VELS84IiRx32aJJw6VixkUvRSXTtZ6dAsSmSv0C7KV7u3HmnK8Zrme
# DATA KI6a39Ke+eHWC5NCKCDofhfkeZd1Rei5hN/uEfj4vqfuxXda3Y3XCHwSWnloTXUT+3pH6AeOIET56ZUktLryavxAC0AW3pK5J08m
# DATA U5G2FKo+4G2fNptRa+DO7eQeOJsvLCPXxPlH3bRV0mBgJBp30XPGU+qWnQOMKyluRcPwccE9dZ8DrxK+JTYUN1su7y3vO87nGmdv
# DATA rw6XP/BUfF2Vez19XdDR98d9FA2o4JLMVtPWj3EgJSxZ0SIradc7XfMplFcCbd10gV2lIVpxidUrqWQr8O5bCV4rS1iTvkbCD5k0
# DATA PP1GWp6bsbiXQzlz1M3lump3P6Kw0MVAGYWTqs5B1KV9QyufMKIR3zWWyzj5Yq6lkxaTlU5AUppFhtbTBXtgyZH2THh07bvrG9Ko
# DATA NoRWmIYLTRIi37u+HGmPqmAHh/2jC4vOj+u0zkeZra9G9sgAFXg6w6Y7JeRdF071MQPsFH4u/Epc02zY0lEC2ldUQEOb9aibhJ4H
# DATA KrOnvti3nkoyMZBzvuuvfCXqwgWPdSZF3RhpE1GvwZLzcYb6QNZx1zgjRHkhThecZtohD9EaVafBEUzeCa1gBMSJgxR0tZhzzGsT
# DATA yaNGVRA/0BxVQ14SXzhITzt5jv4+zmY6T3GwSoTjQauLCoUuqkfcs5PsiW5AJyyl8p32RO9Da3fgsBXC9GhgCAAjacFNiO8aeHGy
# DATA twV7Rw0vzc5dpWB3c1iBuZLZ3CuEbNa4AKOQ/JMGEe59MYHUQqBzkcIcViLM1Xk24od4TdJLgE5SA4Q82dZrMIlpW+jbvbD0PlRH
# DATA Hdqz67g/v8T47vq9dzZijN3uKN049Zkyg3nPQupzxN3Tfhtw5dpW/n9ldjqNlXrpDFmcXShyjJnCHF9RqhWd1V9HCWmmpHshJu2L
# DATA wtN4cYwf67tjgUhd3PXik7J4LLVBf1BSzfuhQoHUHPX2C+vDg0LLIYXlTTY83wGJKgm+Y58CvDC2x6eD3Li8Zb0cnIla+WGnQ4rv
# DATA Cuam740aKzoL+Bxui9wAMnOY/4M0DRwUYgcp7oHX3JsESS9G0BOiMtv/oLGCZSykPu6grGx8gEE5WFuw9rTrveJAZmpKGsbwx18v
# DATA TKMkw0deaUDcb/jHhOGASy4vjfon6FRs1cCNC6owJ/JrdGMOG9W8zdydne/8G78uPc/BYrKIaYUiPcgXWT+o7pCxtCJVGBiYydE5
# DATA fq1UhtPc6QjV42ru6Nmfp9LleikDBKiIG0v9awA7QlkvctIIFTjW2Fxep61e5wikEM7yZT0M95zuRRN36aRM+BA25hNcek4Lhmkk
# DATA pR4kem55frw2GZgniYmKylJkmquRSSCwY28r5pjLeuNTBDstaaKxU7fvZSEboQu0UHyE2nXbQMkeuuV4QxGRVZBPzASIKwt0JMYd
# DATA 36AXkUVEowXzWdBGnLJKcZpg8HOuPdAoLEyv3U7m7C95qXTmOVdvqY0YrTzbwD8hDjBYQ00dQ3BDz5XczHVedKkIlUlwrnqRrODN
# DATA /PSDHm254x6p+hcufrDH5nbuxbHGVcFUzTXgknNf+P8Harrj/3faOWZ8v6/UBXC6/9/q8uq1Kz7+y/LKlf/y//tL/O8bry2O8+Hi
# DATA Qae3CEETg7PRSb+3ClFi9wejqmITnM8WQkdb/297797cyHXdi+ZvforWyDoNzADgYx6SISMyh4RGjGdIhuRIVkAEBQJNEhYIIGhg
# DATA ZmiKtywpuXHKLrtO6v5x61Qlqdx76vw9liVrJFnyVyC/0dnrsZ+9u9HkUIqTQ9gaAv3Yz7XXXns9fmug4TITuKQWdCRgcTpegexO
# DATA 1x4foL/dnPIKHB2TNx5oMmDlSk88+ZsCeX8Op8GXdgNMwMdAVgeJJANefrP9Ak0vwrlLJ+/yQtF0IxpSsaPpGH/idP32nmB7SSSE
# DATA FQZA1qq0h/ikFfNlWm2pIGU1rlDAkjwVylQ2FfDKFhPZEq8S0IIELIO7uYsxXtVn4RmvylAJ/WrClmzqoDm+3+hiDYL+LTCSw/YY
# DATA 8UiWFB4JXjEhScQF2BN1yjZ5pJVdtk+46fYAhd5gZgmyEgRxd1zb7mw8Cq67mF65NDjlnGQ6kZLVieE02G5Rsode2YTZACR+0WBK
# DATA EzZdzxgVaffpGMq0mqFW4ybVVKIz7myN/5Z8MXfKOF9jdRwGUz0WK7MGq9A8wRQlTo4Mp2n3e0JMivVCc4POYo6oxMDLS4Ol0GUV
# DATA SyvDKV5qOUstLCZhQl219B+lhEwy2kGfdW4WZG8YMYQ6L42dEAvlPLG6vg0gK8YjSTycLCyW0uyevcNOsZx5UUPJXoA/0FtNdfqX
# DATA qmVKS0dO65ZTtHWquQoX5FTQkxMH9OT0+wU9yeFISNcKuukl21mZiaqkXaXBJHjnzm2nwzXtd41D9cZCMd16orI6pXALmj/K+TcZ
# DATA UpbmAv5rkBQozJ6IEQBGba/WEodxZ+PmlLz3sRZqOYc71GxCspeIL+ATiVKxThk0kWKp1sYhjrioBSdWfaJxGJ1G65qD3WSYLQcf
# DATA iBrf3tpY32nV11flNTbxPsF2Qor7U7dFA64y0SZlIwORrmVECaL94fJscM4JOowjHu9LcFRAmxeSGQblF6x2UjWvBqvIMiQmWsy+
# DATA X+3OeBjHAWYoUMHeKoRtMkTA8w76VmIeSy7sZwDDD7fkKxxrSxgE4joFwexFIPiSL2eX8NHbR3u9g+lwGnNcLkfRxuzJDG9JDaU5
# DATA GBAgjzfweeNajemRAt79h2OG5C8YsfgFo5wLz1naB9uH1NQgJwZ3Y+U4Y7mpks1EN8ozbz4riwo81gte0rIa3YyFte9HJbBdr1Uv
# DATA mIe6PWHu448JTai/9SoT06WQr1QlwLoANOtJOnaXl3WrhWn1kT1LJZx6nOCUscEqa2STJrz/FqQBsPzuxWqZ9idaCRhHBKwomqmN
# DATA 1Bq9jsxoXIuZbBBwQXMINmuYjdGSOn+MYNqqqOHTARr8sMjKmB+qkkvNQpNyYh52xpXecL4/nIAf9bwOF07AwVhOLsYgEClDXTNm
# DATA dhwJAaTH5yi7UfPUqPKi8vyp2n1BTZp6XYkIyUZaIc/J26ezqQ8Kz79/otuY/uHqmfUUz6T7SXQEDmq+M6wTQV5IgA9IPAJ5blQX
# DATA VOA8BZJDHUnjsLwDEwk18PACAbtuhqA67XZxU3RWGRC/VKtCaZbHA3tj0FMYzVzrC/7TbWPFVdmjjOYXlRc4QYVAsLEQuyEnKEoj
# DATA NQN3Q/x016S4VGjcNF5qkiGsRrHjnfYIsoi1htPJaCovTgh3qrb4xoJimtxP6hYoQvUAGWlYOcafxF/rTAFVG7Y2oGGZgykIR3iK
# DATA ZIxM+DpF+ZeBUOLJkH4iHIoEQ0GIl1OwuzB0iuFtSoln0PcLW02ZLDHeyQDiidoxAfcX7IRHIeR3m3YOA+PEAMkzz39x9ingJAVn
# DATA 355/fP4RZtyEBJ2fnn8C+TODs09l9s3QgZoHF/oPBoJVBPv9NvaYEZw+wqzHLHXwyxL6CYGZPsNq/3D2AuCbqBYnaWeyLsgUAu43
# DATA Q4A9GfSiLlZowEMFZ1+I9/+EqUD/CUDMk2WstAcMMQogRlLG4YZ229ERmsdCvoBwVib+1Oe+MplHtNnVyVD14PtfYZroX2CS0o8B
# DATA 7UqMjD83qrjhGeiiM7OKGtEuC8RIGQqJ/smQQRQgyJJuqeNwbyCJSF4CQmM4LhN8Sw7Ai7Sm/iYwSefseejmU5UHimRG3sJ+ePY/
# DATA KFu2GI7Pzp7L2gonasmdFplcvkCEL2jYLzGr9nMAxi9Rqz4LThLL97QKF6H/p5XATNnNgPaCqn8lCoSXARkMksOef2w74+rFJZiF
# DATA 5lLoJAIMp0AYPahiMV2zErEgSUgZx1nLFxQCht6kBg/L08+1B51D+8TIow2zW4DhfY4ZdiEL+e9no6OlELqlQmu4/jIjq0ky7tnm
# DATA jqQHw6A1HAs7gKTYNEdBPSp1aDK0EW4UipapLqFes7v//1opgr9UHOilBoKpQ0FalQLZHUazonVfZhWOV+/p7IoOKzEK0URDCnSt
# DATA hxXbHWQ0x+FAoCc5HARxOUZX1kZY3uc34V6x2ZRYIWy9oDilFlkDGRoLlYV8iQy8LfJCVBnDOdepb38WlfWjaFQjZG74qlGszEWi
# DATA DQ++LAsQSad/zaUCVevW80IiWYvDlMzCH0kLno5XSoZowQpLLFaUnvhZNWP6SXWpakl8Lo1nBk9h6pRakrkU59KCbGxpiQiGIdDC
# DATA m0SSUvgolwfDMqoGRpiuQF0DiDDkQ5jPlS7vg2si7lnsIQIzDGKXa6xwxLg5xzfPcs12Qm/wrJO6Zv9ZrNTf8eKkTdJerZ6EJnkE
# DATA ljkTEx+5qCbzYoVyHcBuaqPhz4KYt7xiwWJX6QqKhy/s1VZ0VeYeADX+2rQebYS4GsmTDr5Zd9HVL9yb9vog/Gh3P/32BeHAbA2e
# DATA Cwg2G6JNV0xaalmnU3DfUtpDyb1hRR3rpAq7DNnGRPmeU+DpnOW+hRNp8Khi0nML4S1BNy3Npph5UFpOK9NJB6d8H64Uwtfef+3o
# DATA te7Oa++89ui17b8h3zav11ej+gYrmi7gmoWID4H0CAOHLIpCxbVG48guFTR6JGAYQazeMSkFFrR+VS5CiEo2gzmrgSK107mkRwg2
# DATA rqRaUJzLciSjdhPpS2eyfG9Kc4X9Lv1ifie1NtZIqavGaNl1GMnzzMX3tB23xgTPKQrUKjCJ62nkSlAH8xaGKjhMlk5x5XKbDmjl
# DATA 8t9Ne5g+V423ZJZuUJNZrmZ8ugEexm4hZuqTo1mSwZxNjYrdXwthNBW2lAMy2DoxeEIgYtqn3Egioduv3Ni7JSPlgYELK4XcxCpl
# DATA c7+Jb8lag1bVcV42G2NCziaxMs3mOGiZKX6RKQRju1HpYtOsJx58WJ8JxHFYlaW6ihgvA294S2yasQRdMdyjfrsjmBgAJoU/+IHj
# DATA 7Zer7ylNM/NfmeDInjEnXarCRuZ5NRQ01XRVjxY0yE5DM1+d6dZqjJXDV1QhHgyTxFKbIcknVFkpcrpHiafFcJ0ktDlTbpP8RQ5N
# DATA YhygB71JixstObgxtTREScm96JtZEz7QGTc0bIinnnjF1JItlGMziolDniro1WB7MhyNECXtQCLRxnSpEiwHknlhIq1eLNrM2WXR
# DATA siTO4gGC1kp3KjGCz9AEvHq/kphbarTSuKHc240kJxc/pAzlgSG+KSij3KUAYpOpop61Qa+jxw0c4JKbgLncjdeTfqct1NVA0E/h
# DATA 3kLRH7Dt2ZVU1y65L1lVXOlW5G55NGInyfCrw6jdx+jt7F3qHXzMvAKPTGO/O3O+HY8MidwAUNcS3wrpyrFrT0grP818gw7bZPIB
# DATA vLj0bSOxYWgBG8tArjrbqZcPT/+iNKtwDGLdKoLrg5LjG1DukfbrWz5jfYGqvVz5JGeoTEK/rXJPLN0PfNMk574m1uZAjjoG5GXO
# DATA n5x5UrF3xbmNlOWCD3XTJs0ZpH+feZzUuQnOfwm6xsDUjJ59df5JcPZ7OHPiJc5F4B0BVIAUlvKgrXtUVx+j1vjrs29BWwmK4z+C
# DATA yvhbVJd/xh347YVmJkUzkYN9+/fgVr99DBk8SDlz9ToV5hw3b8qzhd6i3+bAFV+XTm2hJik6mFov/G755aTECcgiGIpWbbu0yebf
# DATA UjUqrx204xw3/gN3LPL2J0UhHC0LCnJrHGPmIOmsXFkeH0yBnW3inYI0coq+11otsW20WkXjTTAxttr8SiFUWn6C+Qd1SA3IJO4M
# DATA ORFALMQVaTFDfaWUI0jrGfW7pOWksC0Sn9gsC7/I6kc2NtZ8EdYNmuOknR1ZbKgCnMpwRIGfMicMWp5RbEL7HCZgmY77psbP270y
# DATA Kg6wlRmDUC5j2AxE/x2PoppKGIYGxZp8B//AW7E+VcKvimGcFJxUjV2azEzv4LCUTPcIiwPgQ+T0JXZzR7rDm4b12/abQIqWxyh/
# DATA G3lODTmcpt7lQ/gqTZclS+F1HDMVIMnGggXwvzVu/whdc7l413sksXG6BjraKL9BA5Vg+xfis15lNXVIcxv1YKqmGiQjan1Dd6uZ
# DATA NbWcfNHkadZuI9X+5sNUNB3o8Duf5PC7ZQDAK+osgb+UKUAp+TX1tMQqAfO+mLQW2j1aLaSAVguYSqsVelxPid2kekmqzBw/iY5n
# DATA 5+UAM0LkoL+Owc0oPPs33Mo/p907p0HIskKCXfnNwGMyZZVziQyjnKMI02rDjv7t+W+hEiiMDKqwyX8JpUP9lUBQ4nNuDSRGwqo/
# DATA xXc/QkseynBCJkCRrhSI1z6iREugK/9HI2c4tuwF0C7asrBOQKCF02YNwjPIacAgxWNKiVRY/K8RwHWV8V94UL1y+Pfs+K/FhbuL
# DATA d93830tLS69fx3/9x8Z/bWmYd0zUEY0JgYO0+4n4r/hNsTkJZrnXm0AqLunkwNJenC8GLIkaL7Mnttg/wY8Uf/mIMMy++GcfH3Yh
# DATA MzK20R/XqbH4tW5LJXYrGc57ptRUsrzgWV7uAWBFb3JMBtyqBflsx7gXwt2FsPKzITjQQ/Q0HGQ+kD7t5NFuqhVDw6FI2l2LRY1s
# DATA ZMXJN6pLd5oKV7ozHAOCqoYBwiB07dFKad0MOASFr5qwNsWhFD/ppUwAUjMjDOMabNUfrG3vbL0f2vhOJrITlXvQH+4VwpsS29Xy
# DATA TJYeIZ6KL1K54TFgCWp28LisD5JNolbHM8F50uY+gPpXNrZWkwmZoaRMKFo1Z0lHTHKX90ydAY07p/oBl7QrjXSyV9c9A+oVZY2I
# DATA kCTmrkkzm6QMkxXNBt1N9NSbUZxcgZ+2n0Rlrz2U4DrgQQDa5yXmbeBjwZ4gT1AT7dyw/NsDwuuCo8xpnj5qgf2lOpp9FODcEIPe
# DATA 3yGElIH1ihQMgQBQmCHp46Nm3iKbcMlOYaFY0it+GEuTpnc2NgC+8n0k6m3bLYrKkHG7fBy1MchwC213y+hjrl2sh/sB+ZCS3v8I
# DATA bQPMvWUYijjwRc/aHUmxMmkdsWEHEDxrISiibznOZciOzOs+3sZhhqdG3emrxAYLNZ72UIeufiaEdVpzrMOU5A2stIe1ZBRvrahE
# DATA taZLQclYcGHxNMG/8GVvdIah9O91Y8N6YRkVUiwYMv6haAcoDAQlx5R6454MZ/bksW+X9yFo+GRxqXTvzmnod0yEkvKy8JWN9Z3l
# DATA tfX6FmB21td3NuyNRBHyRYwoN6EB5MIvhof0dPqAL8Zj+JSw3fQEzKdwPAwG7Q3nMx/06cdVrMiMKi4SUnKajIpFeQOZlcW1jHiL
# DATA FCuH3h0vECzjCYsBL30aUEOFIuMIDELV+ihjKnLF+HjhgYwiK5DbThBDMi6poYprmjGcjuHAoxCRepBiDqBnc9y5Rcn9iFzLVMB4
# DATA 6EOT8/aRnRhTPJ7nfHA26GHCXgDwh8X8+NQLLKgXrUfl77f8mClTnNhkD451ModKNhoPp8YTm43KQuPtpUQjbZDB4SbWw11NiVb0
# DATA OlnTSKX0I5FKNNWAmdjaFKQD5tkBIJM4q+up4jXKuA5wmVP3MK7IXKjhwFQCJyEIMS8LS97tSaGYhZWYN2VKwZczxYw1pZEh33u4
# DATA nHh+cWFhoVjMhk/MHqCN98QW4s+V7PP+zZGbuJgT5J2YXcOWA5uWqyGH6QqBAB3CTl0pg4qYm5ksOZd61ifDzM09rD9YXiHZktKc
# DATA b3/H+1/eLVBiKLC9AwN1UUy1gBS4KynZ5XRm1xy7VXIkJEDwdDTCw/KMRqS1lJZCagttwNqZLb1ouGlRYVEcRIaypjWOhNgHZwXp
# DATA GlGV7ojSaSLbA6+YlO41XoDyD5sBUZAe+O/4jikbL0Z7gTkZ98ysurRrhwGHkJGpLkeEs1JgtUxjHmFGS4mCw5s1vIwZhmF46qSl
# DATA RcuBwOOiMuUUpDWYjg5yUqmK7VCnYjJRjucBtaXlUUW529XLHlC+48PJZQ4mV30ocUPh97W/jiXMGwuFfNZMn561roFhlQb85Bki
# DATA UVQOjAGbnPWvV5xW+OF5tCyQdNCZ1Ty1BqjmXtfE49J3i/ki1b08Pp/v2SUi0k0O6igmcbOw12eKjA9j7CzKPE2ZdeJInDYucNLI
# DATA f8qw/LwbyXw0Fzx9JE8eMKbGT4efUV4BOk34Abcvc5QwvMOVlnFcmHm4cM6dOY4WL3msuNSRIu9xIudR4uqOEZmHgys4Y1z8fJHi
# DATA 96fJYy7nSST/KcSDEmIiSegjB+a/cHXT2pFL3BSsNE1wB9+3qBuvKHEMVZkz5MrTq4WwKKnhlU3WqBYkn0WuSKZibZMhtSS46uab
# DATA 0prWTOWS+xycEZZPpD8U5h/NEi+Qmh6tPdha3lnbWG9tbzzeWqmHVqCt9E7i8KMRQdxopi7mVj9Pl9z5Mrn9CNJsECyUZbTE3Q0K
# DATA 13p0ftI2C/LFBKW/UsvBtVMGAJeTSv/2aG370fLOyjtJCyLo1rl+wZeRuGmDkS5XNDuECJt/9t0LJWPqoY5aApIFapDnRHS1Y+uL
# DATA rBt1oC1tmrGwjpIZ3eglMzV6iiC0hFIQzlIeoZVOtas2Pc2YdVJexjqHgduXakLGcSxQ2WXOXA2QuI2MyPWt+mqYjlua59DkIuHk
# DATA GbXt+ta7a2oVvooCRRyI/R/NXmVChpKWL9rNY4iDE0MQ7I2HT2NUXo+mk7gyl5BsGp7IpZu+hdNMpJP0aVhnZ6a+hAnfFQhS9iqp
# DATA hREXZM48BmhuCZkciICWRBJpNQ3Ewzho6p7kRLbVGfcavJ6wpSxYyd8E2WIuAM4VMJeUVNJwRYxBrjk5Y13XegDNox9Nc3vgtmJa
# DATA 5yyKXH50f+3B443H2zQlO8tbD+o74cVyBBp914kCF2QgfIJ3Obm2UHCgIkIM0at6QvSUJ4C2IvElPPudKh+ZKQjCQhTg+gbToz2l
# DATA zkCLNfKRgIHRGIMNan9TwYpIRPBRNAYchRgxhRBxDBclRrGBxkiZrcHjCLNtK5EcW8B159ZK/CdRRliWwKvQRhjLKmFXNCpjJp8r
# DATA IAxGyARlqwhZVQJqTzoj4ymYtT3Ilzk40LC9m2L6xPkb1xZMLrSIH4JG8deYoYMtw5yorKQfAO8v3egMcEqo0YQA5ewiTQn42dvf
# DATA j1A9s7apSz+CgEsA6wza2M5KsI47hBDngI7bA8NdEXKERgBX6GUSjgzprG+tfUks75moeIYGIr2CWeoDKZBapwvmIrxHOkKHcRM9
# DATA PGvqyaTooB8zW2i8msrDuIAT5fPIOgHl8OgsPl1qItQJk94lA8/SjvkzAamUDmC21uP0agToV4MdwSfVhMACIycfyVfl9MF+9SRC
# DATA 1juOD3sjQKwdENyRPGh1GX8yYVny7RbmqHr3DP2Ab+fIifWVNB54MrxDHEUb4nlbkyFSi0EKOc0EelFcAml0LgXHU9l+2NhTca0/
# DATA Kvm7PyV9WkL7GvlpGVeGY8dWqdryygXtS25RjpytEcHTQUZTPAuLxSxe5xVEmWFK6i5CduFLeNcR5Xkg92cB4/NFG2YnmdnMzCpB
# DATA FEyXzehQulSgP5QdlVpl5kq2Y5Ly+BMDZA/yacgbRd6+pm/iS4h7uhdSzJOOcIbrrrlHSUkkOZdZYfbuOc5Ff2GgSaolY9nmtIK8
# DATA lKmNK71ElD+BzLAFnI5SplOnaxmSHubJzTV56Ekc0hNpSqU0C9cTSygZZk5+tYbrq3HoSmkDveKrWIth0jmihCZZjy/vrC1feoka
# DATA zmYJ44aGYrCI1UaJ4XK82DOGhJt4CVVrhpNnOrICptbVD/Jl8BCRmY/t3vOe423R7J1npj9JLi8S3cuSalA4HbSftHv99h6BrIRp
# DATA +ugrOU6mq6mpXZg8kRoYcnC2uLQ3HPZN/3R1JMkoj6KXq9TPRlUc8JqO/zqWqpupb2UVq/1/Usn+1AOSqk7R7e4xQ8IokOUliWkC
# DATA YA2ccxe3iKOh4HfDQa+DWbn5eYLsOgRAy8RDP1JF+EC0/MvlwkvF9vO3T4eOZ/9WhAZefT+5YIpa2hjrp4GQbOSKxPsZKxNKc9BK
# DATA vND4KV2yykm2w173Gc2wkTuy2LHGApVQGJnq1eXV95WPEO+qlgJbhZNrnbWOMNfCHeIcmPDakXFJcrP+UByn8+urNzbrZA2x1db5
# DATA 9Owa7cFqsWxtSosoYDlLMgHUB1s4cSSSpl0hBuFTfRIZAivFAsRmj+LN4sKCQpzoDPvDsadY005skFxWW1UrGKxCoVt42ignTOp8
# DATA iklRKzmar9R4xk1BS3IlSVUq6MLcpQ1V30ScWEjTBxo8ObsK3BSNthMIRQF0xd5EPMfqQICiAhNiNAKND2Yulcq+WfLBny0GrA39
# DATA qjFMfaiuplHFc+SSD8+0s7CZA7QF22vrDyR8K2rulb7PJEVWd21gHCNYrrrtPhiJWPwE0yAiSuI8cVhLXAmkVndy2J4YegWYei4R
# DATA Y0aBCkglcQCqMNQzTJ4Oy5IgdEZHaWtpy2Q4SBIVxrXsdo8RqjlVVwBnpRX5GIkqolUtgjirAQimuBdKeZVmwOoShbKpQ7kdXGiI
# DATA ALTdRCrDfYz8/CRh2eYabVcZdG+SrfSEE1r3tCqAlo0jNplHarGeaKHV3EOoOBoGJ7sDWs2YnZfHJHGerN5eWFzYHZyaWcePhuJQ
# DATA SsmVqLMN7laTmvJEkP+RNXa4IEFxzwmKTF/ZEmbrY1deKgCQW3hHBB1rmJqAiJ9nEBp8g0ABecDsUpHcudz5aNKZx+fmNYGQig7I
# DATA gbpYNFPEKKrR38F1hbplT6GGP8ZgYsG7ajINMFQu50WzW1WinPIrITJNCbzSpXDOD2jkG7BjtHVKOckYZH3kt0xkFkEJcYvSnZ8W
# DATA nSxZ/KZ1mMHcSO0j6Q1lMi5P9u4UDvbO8nZrtb5ZX1+tr+9Ifia1OTkgo9My1FNueiNqsOxHO/Znqb8AVrE6q14AhtiFG27qKFWc
# DATA Lj1VVUP7W+dtFHKETdt9Rsei7RywIQX3HoozpzjAvckeS3KXDMQImf7qr9oZPAKWIIIjyFRGypUYjgGCkbcHgTGIuA9rpbHiE9Dq
# DATA Jp4A95XTVMPIQ2TOA4w6FNNMLUYKNFBKOBiGF0dY1rA+2a/lf342HHPqmzYgsw25RvtuakhuPjXgJWJ7yeG/3W9RA9yIXKNZRbLg
# DATA qN/KQ9HJo6RKVIH2KSG+Orw3qzh9Xj0Bqqiasbm8znRQLjxxWvStn1P2BwPU0K4Fa/0fD3GbSiK5IW81O8Zcgg7UScFAL/KDejm4
# DATA uCmrI4OUJW4uJg0NVQbvqMWOWi5yn5oHFatBnl/d9iRKEKG3OT5/MpPvasBDLjVhjEtMuleLnRx+Ph/fTGyFFyyH0lfh8QFDxpMF
# DATA 8s6dg+LNdGse6i/mMjxu1R9tiLM7ahVWNtbfXtt6VHfAN+zFXXVcx2m923u0/YajBN33y0E+73DMVplAymhaS1nJr9K2yWkuMyEo
# DATA 3Bapl1H8loZweZVzZx5EKW0k43rOqozGadZQTAcANZ6XLKeYmVjFGb6EP3PK0vDGyqqssZbQAqCRznkqFHLxuK0uFFPjarlEDykl
# DATA 2w7Za0GWQMI2Kdy4DQahpJDb9I466D2yiDm5keutir1O07BSjT2yZHAlE7iCwFIUgiZqueU+IPXFrN734KpC0A4xUD83n4W36l3L
# DATA Jgu5yFDMWN+ufHGBWqxxdMpxAYJTRBNPFcZT0wEdtBOxG3SYsdELOJAoYfDyRlJl9pJ7yvkm0Org2KjTfa78kRgzFVsXh8bNDMkw
# DATA YXOzIXNhJF2YXDOUQFO9soiALrGb0+lUbv0Gp6wm0n4pxliVb9vQSGlgHFoizimN215TrlyuSPQlEcBMn/+kqF6062FFk4knL73e
# DATA ZTFGHIAPYUdBXlnPmEoLLa+brqGULcqMOk6byxJzaq1Q3mzHMTuOSoJgsEA88HTEbxhp8Rv1OYgn2JHGgVhMg86mrdTJGf7JiZja
# DATA hEdOLr+M4kUn1nXNltm22OZqBXfkWxUy/jswXZlFsyH6O3RDQchxbPBE04m1xfAdaxzgGkWEQfxV3Pt5FPxlcO/u3dv3LuKNXl9/
# DATA 15CFtFMqeHL0QBHdL4zDv/WEgdcKRmhAuXlrt5L9u/gDymiSpa+DWJLKowRiknLYrFkOm+Y0OQ6a9uZFGdOIrmU+sJXH2zut7cf3
# DATA t1e21jYxRGir/ni7zn0DdQgVLRjH7kBZ9F4uHIbsnk4IjBnPznFJlsxuP17UUrG8lEzv/J/WTJNDtUjT6M9F57WrZNnYGWJCA2ma
# DATA B5jMgbZWJ1oqDBO9GzBelDFcdCDRoXbs7ev6/FHw68tFUec7ZaYEyKWMTRKRgxvTkA1pNrgBTQeC0l4JVhhUTiSNGT0RZ+T1+gov
# DATA 5L9+vLblnpbT2pBwPoCp6eYB67D1/RfOWkiveXMWZgp8WvK7eSKOWlXVZjx4eRJp2SfGFPQQbw6X09OMnGqpkwrJnHMsnITzmBws
# DATA IXBE40mLeW2LGWucjEwmdlF6iWSDrjUnfeAT5gGX2ZwmX05uCQ0moKaRi0d5CLjOZHI8HtNAvEulIdF7sOGTSas97/FiWd14b10s
# DATA /NV66/7DjZWf1FfFaImdDoR1LBX858F0jD/mXDr35fbU99Oye6ZQTJIudFo9ubm773kezUzhR9ugfpg3gmJ6hrgLeQKiNGauZhqg
# DATA YsntimqmkWKON9jL5AxMK92XOZJOttwptJ/mSzSVx573Z2TDy17dORbxd2HVuryV6sL2sCyr1neUlfBV2Isp42kciVkUX/rHb+Kh
# DATA zwgnktEwcQTx2XR32O9DfQE5FFTm/tPbfHwWrauzJV69dfCS1smrsSVa2/+V276SW+/Nm4WT0DWFSaTsWbsTssykUKOPXOCcMcui
# DATA lj9b5eVtb5ewK2Rayr7zPF5ep8hZiSdNp8iL2a8ubhd7GXNNbqNFMqtehvo9GVKRNCBY9jL7XpYBjgtXhjUsJ//racbCCw14ionR
# DATA gJN/CePZ5cxIMlMg1+JkXM7Mu3cV9qHL5uS7ti1l2Ja+74SFqYzOzFdIdDUd2xpGR9DXsX8pKJ70VCp+D4dfSO8QV0tZcKsr6vhD
# DATA w+3cZztInkgQDELpSMkltkZOKcNnx7VQApuEs5FLcsKVMC6FD5Ni7qrOjLmGnkMiLUOGDSOTI+oYGLE9DpX2oHM4HM924lxd26qv
# DATA AIIF+pDUH23uvK/jKHsSHuACtgzLKqOkOgkpYXRGiPwIEFc0QFmxnpdoM9pKwGlXxcgo0lE+uPlCYbY2fmoUSiRphLfLWGV/4LDd
# DATA lpr2apc9dctL6+jGo+W1hKoS7db5EVxJk97rT+ic1IfY6ZoooMJ40vLgybOIVg05ozLOFy1qxhQx8GjyFEZ+5ticfnzVrcicOYm+
# DATA IGburwR1tOo/Xdve2Q4TS5FUN8xq0lUvxP4svUtv3+p+kspNj99lHVMzjpgnBu1x57D3JOKTLZeFbrfBcNCJ3pQJ6A112qvBdIDA
# DATA CZGusQdZY9oDjsOIwJhCiWP2xrDstZMv15emklENu6CLtVF0Lh1Ngi1kgyQ4V4DtmdARnmIui6zlIlXgPiEHbV4e4aeWM5h+Prvr
# DATA JYLjag0/MEZCv9w5FC8W8L1iBga4lcpNPMJbh9bfexT1tcPJZFSd10Dv1dsLFOrmeximWS6DyljDBPt0SEkLdclstwVIc2LH7xrR
# DATA iVXwrBI0H5fBL3MUUXCmEFNRfVINGpY7iKqq6CjewxHiAonn98PFpdcrC+J/i9UTuHqKITKupp6YDrxx4oBFkLhVHg/7ae4lbknD
# DATA gwMKbD4Ju+MepiMmI2VZ6oCGI6k/PAmP2s/KYHqHhxYXjkgH+azM/Q1vh6duBRRz2jmMOh9gCRMxdtDVcOXRKkqXguqQp+K/+xEg
# DATA KdzgedeDAaMwj8ZWISvPU5k3ihXBfQaFce0vZbg5pkQdV4YfvLVQXSwWKx0EZigUnSfELUZOEAUKiQaafheZPAc26wuCtwGXEhcW
# DATA lygYdTxpjaJxbwiedOHSQhyenqZtrjDiDTlZ4hg3E9gDjnb01bZQn8gg94QTEU1Lcp4pOl43jbcDt218WQZLMASDSp1tqU3I/my9
# DATA caLeEK04VW9BkyB7DkyW9jfkLnABummubJGmrLUWko6rkmL25eLOiokOGgZ2GXlmMQG6WF2qLC5WfihElFFvEIU5mIIyeMLoPNhY
# DATA rd9//AAePhLD14Nz26Qzqi2EOIqSH4RvLFTfQIZ3587tqvjP+Do/7Y6QimVEnI/f6GFCn7CqLzKtOh4qmbIMYbDVefhXX6ORqc6z
# DATA HtjyXqcxk02gkdIlSbIwy8Frp7N4MglTZSlMicOCq97/btzvHO5l+xdXEUylkKQUx4TtRgEk58XTvaIFWUFfTl8CpifVI9DUqGUq
# DATA Q1P1/jk0qN3ZGgV5OLN1m15FVG6b2Kkb2UTIojakHKM9Y/LyKu/04xhBhWRS38ry+GAKq3UT7xQk9B0oDFotMXutVtF4syLou9Xm
# DATA VwqhinAHmiXU5VojVPr0soaBJpAWdO8PCcpnwoce1mRo+8t0HCm+XJ6O+3yHTwNlACbHHQzEKrV3K39KPKoIemH4CDxJljloFZnX
# DATA NI7KwHf0LyqJZCMX80BuhT7MhmbGyJTLQL7iaYjCrW2iCkw6wBjSpelkbzsQhSjRI3JgasJda4js8dA9ln3tHdlpSKmoZ1gmW1Wo
# DATA c2RAMcEe/B0EMVS7Hos7MZr08Vn8A0/HGnEKflVsMAUvpbgoE+i11p0ejeKCF2AcyyUNB3418Mzxt8kno0EsyKvVjju9HkNMsyzf
# DATA z2phFFqKXzS648OkZBMzgK5g+jo55mLw9BV4OclzqWnEqgVOC0q2tgt8MVFz5banqOZCvepY8PTQS6D4WUPM5wX8rix09FKq06Sn
# DATA UzPmApd1BnVIADDV2stMuMszMupzwZvdUTL0bTTerBy5RKsMtpXRIAMv2G0LXLx8xZpDmgAmfg/0nKPAvwzCzGyH5O5u76Xu+mK1
# DATA GosGlbBuUwxfZqXKMgYSNB4hnlc99M9COjwS6soJ58BQi2d3V26KRuZkVvgnJhadNrt5F2J2tXoDrjqiL5gusqu+OCOa1RRrx0+A
# DATA 6Ctn6JRmFdPXCblXUmp7iGmz/Ci9m23x9BJrR2/PSeCkhF0i2Qs1nNJE0VhoZldoiABpZ0uD3KXf/FXMlha/3K5qVKO0eZIlm5Zy
# DATA ibCVTXIac0uIuqJhLTQbtVrYpFYL1mGrxS2COY57B4MpAisW4Gu7X9lee7BT33pUCvTvdx5vmonm6Tr9KVABpYBTsdxsiZPYsda1
# DATA JP1fSPaeu7TzJ4kL28exoNU61KJdOUHDMnwSjcbRfu9Zhv+nDdVrpelVoIa5EmN6mieOwjFmRHfRntOlGtGis38Ozv50/ouzz8/+
# DATA cPaN+PfL4Pyj84/Fhefi54vz//vs8wCun38sHjv79uyzs6/Ovj7/zfk/ikfh/m+Ds6/gznN8+euzF5Xg7P8XzzwXxb04/xjefn72
# DATA GZR//pH1XAD/h4pfnH169lw8+c35r6DyvxePfHn2dbC8uVYWV78VZUFNz9+Edn1y/k9QkLj+qfj+G/HruWiB0+Dn2GBR/tkXZ3/E
# DATA l7GAinvKJh3u8spKfXu79fby2kMekH8TZX0rGvW5+PsVlJar31zpn/DlL8XzVGlgFnf+axyRd3Z2NrfLelxKgXj8W+zFJ6LIb/j7
# DATA r8V1eu0jUeFv/KP3HEYvMAfKGY7zX8kO/En8/Eg8BVP0L2Lg6DFo7Feq+daYnf8qMWbost56W4xV6xHE9twHg9Hau8s7dRy6/5ky
# DATA edhB0e4/wE857d/ACIiLQHnPob9kZcHOQSPwktHJhXsLC6Lp/58sVo44/n4uGi56nGiwNEjqhmNDHRL99ux3578Sc0s0eBGyDLB5
# DATA OGg4mH/kVv0O+/u5+Lp4L/hJ735qw3R8gKddaUvnd+LLF9DOT8RzL0p4F6v/Ggjzhfz9nIcRCbAagH47rs6zz2H0rH006qM3YKJx
# DATA SKHcNItZ/D9Ug2iVINXfA/HYLcPKPhej+QlW/JF4GMsS88avfs3T9fX5r4HS3QKQRv+EPfn12ReimC9xJNrTydBs5Wk6U5ZsEF2o
# DATA NIcW8sPZv4qSYZqeCy7xIsE4PCuFJ/MLpEBYib/MWNbi638Pzv4g5uQXSNtf40x8JZ76RpDPi7Pf4x2q+zfAzkRZX+H0SioTXO1X
# DATA okjRBLgr7gmi/LgCm8ZfXH/+/D6TvpCBjr/bOhbE596dO/hXfJy/S0t3Fu/Ja3z99cWle38RLHwfAzAF1Zuo8v/Q+b9x48ZKNJ5Q
# DATA KHYUsJMSSOGcV1Ybv0m3GD0NtqQlTjp6UZgEBm33jvA8K7XB8jcVRLo8eQ3OT/L7MJ7DOCKw5vR7ewFfhsOFfGSsCtMipbpyrL4K
# DATA FjqC88UcFcjSsSyQztIly7DVootxKcATDSu5xVFgEMf9wk04GJQQ5JTDcvfbvT6c25hJ10IhiXwOPFLwul8gP5S8cLMuDgLAeQXP
# DATA fXH+98xtgVUzr2R5DIQF3Di+hQfFzkgimyXDvUBmK6r4GIoST32FW/vz0EWmNwRu0flCI+SegB8i9AUSOUJqtBp0SRzW2qMJ9GY4
# DATA ncBFsjgqVOu7htsL4oiTXaAz7GZlkXNGyIOkXSGMK+nMqCmwNWr3xoXDYTxhOA99q0TJg8ypi2uh8gck7yv5JttbxNvgm9Z7QhFC
# DATA eFg1iiyyukYUbCDm43nOetWOsQcntg7iJYqdeURRk/g73B3sjncXwpkqWjqwoOADRMJbtJQvhUgRoDAHwiOI0yw+CtkDzwsvzv8B
# DATA iAEEzE/xFUElyTzTIwNJAnqVhABYXFi6E9zEPzMb/O9J2mPRgClYNR5EENl40beyFDtRknthipZC5vglCJfBo959lepvK2p30RMq
# DATA iIcuO4Kpj/5uCu4x4BwOLrTTmDFrJYox2D6AhiqKAFpE6GKO8Rt4cYqrpJrYOwaFf1FNtHWVglmYD4TP7i78EI1xgyH4OcA39M2I
# DATA BmhSeePeHXSwQUahqpW92hClbG8/lNEmcdDFjFWIadqLEZMAfIUmjJv/plgmoCYSEzn4eTQeyqwGFFzCz9OKVQmr9sLuMIoJ38Bc
# DATA NqF0hJzZE1g74pdefHZfcgYbm6g8CU7pJSOQGD8DtghU5Mjmv4e1ALRFJ7rn2a6bV1G+4gMwDrjKPXtFweJCeszQFmLdk0G7tr3n
# DATA Kufq5efpAnNln4HhHAQSPp0z4aj7KexSxogKbiCuPMcj0PPE2SQHp/xeWsEJpUiWiPtEAiA+gEHQkh/4N22RP5cGrlcDmCcJwxAH
# DATA e8PJYbC1vYwLtr6yur38ptigOEXOEbgI4t2jYXfa7yFmjsGuRtO9fq8DiMYJIhC3BBuz6MHHb5iZeUoaydfFLUlPozakOiHzbxxX
# DATA ZZmSX2qHY6Nxr9ScSjJX5b8ldBF634DtQEzDt0L2+RiFnY+lbgwVdj6h5/wT6YcJ5lrvQOnVgpb1LnkJOGNV6UYgyBQSqYxEWRV8
# DATA DCa5NRm2YvHgoBsXsEKZHKxGycEWm5B6UhJGZTB8WpC0UZlOOsUK/BKtOBoVZvAulPe+ClDv9iWNAh/xfYIfnNX/CU7r35B68/n5
# DATA P6JK4qPz39pZkDx7oAoiGR3PFrgMy1ea7KW31cuJcTydEZiyJIaIE9QxH0IZscJDMh7OjeB09j9o6FBk+j02KnZkL+QoSvYyhCyl
# DATA 6hED/JGg4a9RK/JlmGi6xyfY5wVsvJDwA4YxA7ouhJAjq3ModpzKKDoi+1HvCSTshJ8soPS7Oh+V6f6BpRjWE8pDKWudh9sW7MmF
# DATA 8hSf/S9Udn2Om+vnlqAHAqAtz5oioTum4vU/4uFGjSrKiYY8KzooEdJHlnxGrU5GDXvMJjY+IAiQYoB+LtY8DhJxBqfP7cnwqNfh
# DATA utyBU+VYthA2f+SvVnTNDTvNmiUDsRDLilOi5kYykI2zWNmklx5Kmuj2yOmnG4VmP4w+SfJ5mQxJJj4lVEFIisQHdLFOQN85gjVe
# DATA w+g7cp1HGOL93rNaWJn043LomU2ESx7Glf0ucP6CWUn4dC9Ew5Jg6VH7yM2aBdfYcJnomPHEfn8aHzphgFBffDzoFOQzog+DYcGI
# DATA 5h7GyiefJh2D3GldQqRi3+gCcjeUGFPninm0gs2LC0fR5HDYLTEOgoPAZ6Yopwes6DKZidw4EcKV5KHw3u037nhuAz8L/luwMFx4
# DATA /fUsHru6vm22uSp4gdjK/6CMHcbRD7jp2vqaYhwB2gikrQTZwj1xpnIwx0xVUoWQVtjVUEOKSQw181ViHbDTDw4KYaM7iJu7g/AW
# DATA dtPwzpDzFfUxIzUkwVBuq+Id5aMXjY96Ewq9L5zAnVanP5x29/ttMOmPemT1DhEwgOaNvBDUQ5zwh9496AzpNX5LTV3KqzIFBLWT
# DATA Ek64jYiOOMmRp3EgBhqJKMzeGMUqecioCSQ/9bSRbPsJuqOIEQUWxz/G/EPl76BCKphwYlZ+ibN/BuJQhluiIrFdnP8DCfBfo6EX
# DATA 95/fsQHkGz7QCRosK/XZc7JkwiOhgwxnwv3JvjI8T26R4l+QpD8/+0JUBharj7QB7hPc8IzFYNXP7O4yIUQW26XSIES38rNhb1DY
# DATA D08+OAX7+RPw0idXlJI1/DK7RwVhFTH3LvMacDY3pDakoFIg2U4OQdCnhLOpGKxgtvMj1mIEgBqJQcehAQ1ZubVbbt76sb5SMcEj
# DATA mydLJUgciqXNFl/SVLa0aDRPPxScAf2bQw6QoNaGt/DvrRBjIZDqZUfMNLE42/1Yo4Pae64uPPG4/Dr/pD2e7/f2dCrgeXF53pIL
# DATA 0x4yZEWZJ0hxUar6lpypWxgAEt4Sr90Kk3EgdhiZkXfI1XYYfRMlx6SOzq89cXzEgls1ZCm3gIsRdWOxxbzNLc9MnGQ4MZlnDTNI
# DATA RrrF0xqB09xYpvoRCwFL1yn6PCSs86i0O0dRuUHE22woxFOACuICZ/Mah2gF10GXhz/COfFjZHZ/tJgdt4nEAmpsMr5ca7TxiUyN
# DATA 9gUWk+KBaH3+DI+oL4LllUd1pe6N0egtNrNR1BEHRDGJpDN5FnW2ManN302H4N8YgM6ki76OnQnpZuLDqN+X90l/IgTB9oh2MeyI
# DATA jpHc3QUa2hWf0IicvEEXb5jXXoNrr73GLTTog5JTcYP5b1icl7RwK5RBhHaC1LDxeNCbCFlj1YiE2IpsQ9rOw23zjLw7WN4XskyN
# DATA I77KQxARI/awCzhcmmvbHbzXht3C+yzyJqsxHJIj2rMDgQRCSIoPh+K5x4/a8Qe1BSHd7Q7U6NduCEZHY3orvLELSiLeqO7duXOJ
# DATA AcLFk2t45MAYgyLWlRi0dh/61NiBksRbG4OVtpDDu+1x7WZZ/C9YuF1avFtdWKgCn7K6viUIS+ybP4+6q1G/fbwddWq378FTm6CU
# DATA j+EwUJuIPRbLXyPLZpNGN+reP65h42M1sM5YeEJjLhUVkysgRmJJUCTLCFV6ppyhgA4w/gLwTUi9NzlUsZpjKckavqoNI5TD1EqL
# DATA n6w3tHxZaVfHQBbK9GaFicQMFaiixuArdtrMdTFKRoHcUta45E0p03LwZE1mVk4+aXH+6RgHxX0LlFYjf2iJ446qBtxwY3a1Xe2K
# DATA tC63K5a+q11BjVfbjuSGNpk+sAl35dGx5TQtVXWzqzFd1S9Wp0FCRtXGCbRdkcKgKJlPoe2KKUL7C3bCU0nQNHvCoqZZ/qW7QeRd
# DATA tRLzwripTVt8pZ3Q5yjMYJIGtDW5OFcIVjF5VkwhGV53tiT6avCTKBqhpVLiFwVyK8YTN+T0HnT6U0A7D8AzY284CeOgD2gEfCCJ
# DATA K8ks6Y1w0pdBpLwsq8ZgWquZgj25U6YxvKKFgiIveetZWJfmM3a6TNoIeJgsEEq/sokEXSMJ86Qfe/K5s/wCfkoE2Gb0BGUX6y60
# DATA 2Yfx5JVZyLzw7fk/0PHx/L+TYwYeMNE4DwdMsTM7KYDIDV1U2bAa0yy+ad6CljRzuJHP8O72u1fD1p3wtLYUI5fyvgbr+88IsAQT
# DATA uLKKjEQy8fKTHhxXDH6gUw5KBJIo6A8PKo7Lfnj2r4ZjixjRqjhAGX6NCMmnc49G1Hbdc9bthqZLDDssoovN2vpaSTtUiP+zuR0i
# DATA dqEjNSOVWrrT5eL/iS6K0/2nrYNpe9z9Dr0As/3/Fpfu3luy/f8WF24vLlz7/31P/n87Edi22+NeHwAfYjC0QN5QxiF6/PZ7QorF
# DATA bLq8HZVI/94bUNJZsESMKcH0cZYL4H5nMOlfwN8vPpxOeuoFipe5mAcg/wbsIqngQocdivCa4TdHbn9+7zix+TuOcnfuZntdRIMn
# DATA tZObN4exTBIg9teHK63lh+gyv2IofGf62W2RR6Oxj4GP2Gdk1Tz/CE7bOgLihbS5YTiG+Pe3cFG8Iqb1zcDDT/eF0PUUcKrOPgUf
# DATA GYwn+OT8N+FMHz4xZi1jO5T5QCQE4WEPzZTGIG+i7cZC17KRftl6DW9WnrYFg5aDfffOQh5ATXpzAsrqAbSomJ5QwFPJ4kICZt9o
# DATA /A49VX82stHqdGEf9Pp9F0hS15JlTrMNaXTK1AomacdJ1U4n6SNbPw2mWLS+fow6dCCHr1WAkCATbeF+CUue2Ga8ljwwqpH52ywf
# DATA e5zP2vdfy9g3jvaGw0lLstOCGLYSq8g6E3E8EotMSDTDvpBkaqxySah+yzDWsgSQgKaD3qSWqqBJvIj4sFqVpSmP6r0S2vvK8sPI
# DATA SYFcfy73iqP2+APUrNNLhPpCYBkhax53EC1PDHcZHbx+NtwTC1x0GrD5RsOn4qX+MI5h+Pq9DyKpqBRnscm4PYh7sO3hwdLVPIpR
# DATA fHm1I3MCmLpSmooMJwoXobN7i2aIUZM6RGiPUhWaCrEA8lR0e5SVdXJYRz+KmkzvQSNYpLRWu4NUvaFdoqk5BFA5HhVRyI2Ac+aK
# DATA vbC9148MLePmMJ7U5qfxeH6vN5gfHwXl/SDRDKuaNBUdIkKVp3AAMtR0hrYSPeKNBRVSCnVB9nDUlyqxxFPU5JDWUgXznFvzRK2E
# DATA tBEoNMlapT8Pb2UU5Ftl4pzBClAoj7pygywFFLQsmsZhCJEYPnEO519PD3udwxrJTBX8UZJSmZk4TLxOyIKYfYqkId5KsTRxU34D
# DATA EEZ7Tyec4P2n4iGsoRCKH7aZQVxI7OBcoL3Vs0NzjcYa+ZxEymkm/fHwRgVd+WLYDigRyTSGvOI05JaFIqNebmdGiZ7yfLzt330i
# DATA FTs+fcvRyJ+xj5TgaW9K6dkIx/sTxQKffcNjKG0hanj5QlmMkfWIIEr3IXHJnglZGGtI1FMzusURjg7Xlo7Sn2K3SLRUF8Fx0w0s
# DATA prFQjh/JjnR7cXt81AL+Cx4UTKpIdPYeWPRtggxZLRZjgJo2z9bnxS5l1r8seIwsX6aSA9kCdG6gwpBCcCVYDkCOExxMoqSOAXUV
# DATA /XhBVdEPeuyAb7CMrgt52xn2+wywVC7jboxtI95eLgv2QzRXQ1xIzejEPdxhIK3ISFDPcW2505mO2x20XSyCtowWjs5GLjlVs+hN
# DATA nSFXmvECTITxxqz1k5BtDI0mNlac+47EeD09jAYMNs/BY+1e39Bc+htjt940qWZwiZyrOI3k9bJFt3D2Qv6FWLwvIPz1U5u2zz5/
# DATA MyD/JPRp/lJaYFNFGOQHfENe/BaKADMpOEWjB6QFRqtWRqFoj5e5JTF2GK4BQKhTNp3vHKMtJxKZ912mpRDOEOKAXVMt2qoDzPVq
# DATA fSsX+BcXQ12KK/yzsVhtKiwqea262AS1K6Dsh03SI5r3TZYpS2WWScFiXMxC0zGbzxJ9tdPb87PfoYM7UFHSMv6V0vIXE2584byY
# DATA dkdABx+CSn/Y+SBxLgNHeIQwGfAJUvzaaK1s1Zd3gg/px9bqe1vy+/rG2xsPH268Z0kqhN4vxMbxdARQOBKfZH8MpxfHsRWx8h3w
# DATA k7X1HRP7JBsLJYmHItMA6Ddaaw/WXaXtT6LjvaEQj9ZkSwvFbEiWC7XKj9BijAobvmcfS2GajDEDBZg4bYqLBfinxFcAWKVV/2mG
# DATA ZjohC2pAspe3MCQGMwMsJlRCDAo44j8MZ30znf99i2gI5/+AETfEK/3aqNA2e5jLyTB8XMyekQF24zc5mLUqo4Npu8Bg3n9Ctdqv
# DATA UnVong5KiSL8c7MxUKKacvsAXBG/IxNApv5/ceHuvTu3Xf3/6wvX8f/fy+fVV9TBGzKQj44nh8PB7bkbN2485NTtkAmIqEQ6qVVg
# DATA nXCqd0rjjhkOEA4O8hqMh9ODQ5QIldSc2zBw2I7BIKB+HrU7ZCkA4BfUY8CWQzdB7wvILFsQExxP3hGssX8V8AJChFTfwdVqQtWm
# DATA Gx+AZ1jWBqxsOu6Luipjap2skxtbgtuwccypBhDvMWrRDg+ITey9w5jnc5SdHA3qbK9voau/kOSMHAlzKw/X4MSEc96HCSaVi5Qw
# DATA wrmVjfUdIYjVtwBra2dr4yE+boshoEwdD/vh3HZ96921lbp9BmOQOqQYpUace7y+ttPa2tjY0bKNz1lsbvPxFqTwgESkKWWWnyyK
# DATA mneWH9S3MUQKtRic3aU7fDpARQ5GSlGSSYahpawXIaf2POYXwJmjNxBTyaC1vX15pyPIeSBeKM49Wv5p6+HGg9b993ewSiNsXqlt
# DATA KYXUeHggxjrm7DhjOdOCoABDEdHsS0H0RIfHiFWxCeGT8WGwByY2sY7EOIzombjE2T2kXCrF6BiPye2nAZOhjASHNUbnN6K4Gig1
# DATA Wz3I+IgXWBlFR247wYaVRxU9XGD5KMRsnvF5VpsY6QRZO8MuHKI+mcVcNkLqH/RDaQobo7yDSAZC80SLUnBMdFIfzqFFs0448nDE
# DATA jLpJzc1jpJtkdp8HW/XtbVvsdjpMOVLkvKJKQfbLybk5GIJaDCNA4Z+C5/wti7FGWFsNWPIB5PP14eRtIAcnmswo4CTEUUL/HMqs
# DATA gX9RnRp1lwHjW7QITtRISYCkjiDpDOUSG1DyYp086Q1RFycraHDpTYVeAC8JZiGWVIRpaIAHCUKNpTYEgAPJq0kQLJgPtS8ULLyn
# DATA Qr6MFVIBzWkFDMjPClgTRNBaV2WjisneN4xeNBvyQXB9Omo/KyyUcCrKbl/0yDSLiSIrxFmoLTUeUfu1miiVXsRljHMITmkQorD7
# DATA bGGhvPtscX/32ev74ssP95ucMg2fLYoz6NJCc87uBE8MtLvguXoraJyEbT2PWBLA6BMToQfFb/x72iw2ykt3qm4dnIVwmbLMi4Lm
# DATA fJn7MKchv+PzaaVSXO5G/l1Vh+EkeYHtGI/PJTS1/lSv3vUye4E6PM9YqPYJQ50pTA8r6U1VTG+jf6Uj2YrrDhU760lpL0b9iKOt
# DATA 9ICNDhEmnb0/+ZGQBxh2eUrQrRpis94kV01YuSHbAPiGZ7J43mRF10R1sZs5FnUEcvnBJs1FWovS9d8DrFZi6oJz67fxtC4v07g1
# DATA cNyqTW+aRj0E6I5S4OUeT48KqtAGFtjMLFswh8JMHlFMphpF5wzViFqwUPW6fLhzxZnA+mhSBMuL8pnr9uJRv30ctDGirg25GYIb
# DATA CwGDDdyouP4H2SRreAUmUtkKUdUgZb15JAhUbiRrMFaQtwnJ+lawKG+siKEHvtOPBgUaV18GDyTd7Qlm1LCe5cR1TP54wMYq3LRO
# DATA 0bhD/G1xYcHzDhEANe4mPjNv1uI2KTa2RWPJ6MuUfkMyy6qfhTqFRv32KIYUJzhb4iWLKgtGPfuCHOJDqojkoadAhN6W4PZVTPQA
# DATA IsKPoCFbkrqMeuUlc7tPbimngp13+oIULHnIcLKUymJBLMT4JcJHf3jATJ89HXjPhZypkKrIk5FTchVMeZHMCZk3unJtgI73CsFL
# DATA FKdLyZGM7WLp11gGNNPNqPD7/a5fvfre1sb6w/elTtVSttZ/uvIwU9maQChQohjwyWSWzKrLWNXzEJQLjYdTghV95k6VnrwKwRXJ
# DATA sEt12UowSn6/+g4Fj3sAB+QzVgLdNFQEMSKdPqQw3u+6flAGl9Kq1f0ux/Un6bKF1F2gAxCfrSDOY6KDQPlwRNJOIWyAjEB59Sbj
# DATA fdzBw9feL792VH6tu/PaO9XXHlVf2/6bkFz7KgdHtMejGNFErwQ6h0DKLPhFVZGXRKgiasPpZL/8BkSjQs/jWshuHlIG4TZJz6Nk
# DATA txiNiSktMtanTTS5qHJ5c7O+vuqSYqqDlRpu0KhSS6uuA3zK+IcMQU22IYkrrpTTkEdLeXbQzWLeksUJHMIkAXEPjkzZFGYwMco7
# DATA J9GtEqxMLovUIcbBSeWEzAC/35HiBQK3LD7L/Cp7aExxlkZIKk2M3qG7m7b4XBFnt87hoFF5vL78rhiG5fsP62EqC5ZtSU7NLNPX
# DATA 1qq5CiTd69/riGmfz9FwLGFFMOjJnuUjwQMYAgn9BgEzg57z+A06TiiV7dba9lb9QUEWIrE2UqNYcoyiPgFMB502HTTM8hnqw1Js
# DATA 2UY5an0cRR9IgSbxftl+3+kiqKdqshw4bRTspz00mmrAye4xBQPjiwrDQfbbLAnaI/4FY/IEnd4Ke8izG0t0YFFPNKrw2FhIbV1+
# DATA BARgeghcv7kcBg9LZ/UZrYkGXT7JwCBDttnCOCzDBxg1IBoEzZsMSh/8pP4+3grJ81yP81500BsMUgq6X3+wtp67KEAvoDbBlo+A
# DATA Hrp0UL7hTfK0EHLBj/Rdec2hVx6osLFVX11e2amvBkYbmrgHiycaXC5gOxVZfSGOP4JHxRrTylrzfFcCQiXPsZZBi06vDcpjIo/f
# DATA F1UAqOOTmXu5FpzIGilzZ0lxRs7LKn96Uu2xmENZCA2eKi/JQz9olaEqzJ0ob1YO+sO9QnhTKjUa1Xt3QF+ED6mnvDXHQkJJvH17
# DATA SUOHUZUgfnLlGdoEBHGxVQn4ToLVGWZWfIeOPIYYj9u6h98Z4w1uJGTWwCIaxuvNYvHKD8owFnoPMqTxXpQ1JN4NyZcw+VLb08ts
# DATA UWm7Tup+lbENMT7HpDeYRnOeQBcjhXU6/8/JPs3TEaGlIm1WgDnDuUhwu7/djW8W3qpGz8A4thvfKr5VYEiYVtNAj2neLIoHa/Bw
# DATA 5WbxB3bWajDWVB4Vq36dj+asxH0+BDp5Kkj9Q+QrH7KU96EOjPwQMJbe+iA6/hC2TFCSQczyh3G7P/mwGyN0AHSmsdjEmtdSRlku
# DATA MXp4qWl4vGGK7t0bu2FY9L4qGg4KESyhGPxlLbhTTQ1QcngqveOuqYQgmVgwVAyiiAxBm1E4ofYj+hN+g1vM3T18gdgAbkBO008R
# DATA M7ImrpYk0gud6I21SPsN/FE+9VRXydiEmjIGhbdxqcIvvNU7Khba08mhWOI/R1WiIJRGtdYk4toTBBCNPxQT2esUgcZ2twGTZhzu
# DATA Lhplm5uqW0PIdYjCGjcEz3prd88iTnF9u76yVd/5cHN5e/u9ja3VDzHdy4e8bbbeEvvmh+KB1fr6ztryww+XN9fo2vLjnXc2ttb+
# DATA ZhnSIhXdQrky1Zli4293x7uD5q0wvFgHZgsVjd14d7t58y1R6yxR5sMfFMNSqnCQ1Yzdvej4r4xOmhBQab/3QpsGssovACyPeL3J
# DATA f0UZtyrl5s3q/DwMXTz/42rzVpW+NW/9ODGGP85u/bPFvd1GY6H8VvNmIyjPi39/XP6/pLUo8Z6E9OoctsftDgRYIzCP+iXWEz4J
# DATA ClLzIsRHTEKQ2wST0m/jYrq9FJCPo3XjlVqwuPR6lsiqBLpVPi4GnLMzpqjvdjwhJPdKsHMYKYWtpbojTSV4jhBWO7pVVACGj+VB
# DATA W0stT37iKCy/UubeCemG4Q2AHJGNhUvy+ykfbvuA2DtpKUeUFvupFLQFfouM4MHRdALex8FDfAUx6EvQzoFgRxNsMHhPkJOA+Nme
# DATA EPB8MGkfGKb30TDu8VFZR3uSyLNVf7S+vAIpp7bqmxvbazsbW+9TXuDJ5Kg9mFeoN2XVXNd+loqNJuh83vkNtKmak88ovlV/WF/e
# DATA rqtoT2nWY6eVglY8hTIRk9jpKgdCKpnugUvtPNY4f6IrPp2XnkHzNBdvKbeOFrpu1E5cL/1TwwmecMri2km43IF9CNQi4MABASmA
# DATA j/pk0OXqb6FEW4LM7aLc8gobCKsgkJc7cC30xOiGjwUVlpcPOC+2ngLzHBGe0puG4yd77xSUk4eRMgOEsHEUj4aDOEqcQPk6yURL
# DATA d++xJwkcMdVcw/YnHgeruH7iUhOII2+jmUDBJlEZ27DKrQuol5ehGLEUsI9YDKN6tA9QqaUpueDUKp7grZ99RRwyf7LbFTxd/gN8
# DATA sn3gRGuO7Tq74/Y+2Fp6MZaHqTUTD43Eji5TU1tPXqbjnNcB+gJe6FbYF19jhiSfJPGmmjITpkDkHxVrUMSWi3+Lb4nhMUue0Yl3
# DATA 61vbQmpQyrcxnrsnU8G6C0ftESCqcnkS9BwyeWmUpMFxAV4COl288/qdN27fu/M6WTLgqtiJsMjLtIXHjpp0KygslIpiHRTuBGVc
# DATA HVSuDpu13GmqmRYb/7HL69ONmvBxCqAwa/w4QBiXM2Dn3rVWMeJKS1TdXMOwvQOJCJmqWP43Vq+FyO8nmvyL16yLBxzL4GFlT4oL
# DATA USoopZGfP368tsqvoniBX3OurL9+XN/eSW9XLC6NTDeUloyYPxK7jvzFSW4VFHB1hvcbO0B4nMDmDNxt8ds2kYk+Z+me8ivEH69v
# DATA L79db20u77wTWi3KZ9eUDyesmkmvPj1mipL0YBnQrHQNtccuGpZ+Ph0QyyASVVQJ1VSuJdOoSH1vLDQdpR8Fi6JZzkwPrt4oEl9f
# DATA 3txs0VEKxWofxhd4OtcC6gnDZ5n6JKWosfpmhFCAHsJWuf6trrUGR4h9QPg8uXfnVGoaWMOQ7JJUBCBMLuUBMgBkmY3Q06B3vb2U
# DATA SUSP1ra319YfyAHgXRm0FID5etTuVAbRUy5Owf+WAva6LUn360p82BaSB0pj3d4BiH5Fj+9YOt2XhPhOStcqVX/qoHjLgoCmCubC
# DATA LSbyGPAMGVJfbCIIsouxQgZvSMBBcA/EUG09c+C8gqhj7MguOAljAhbCJ8P+9CgCR+CG5SKovCMb+DqpovAbJG+iEnv7XuVKwVgC
# DATA +CQzZ8rjBBekjISgiej6lXDABhaTt3SlQEm6ccvGyo28GhaFVLLULDYNTY9ahmL2jkdw8Ar3egMT4pEA4ZjZFDXgYzVZJbtXtyBO
# DATA QNwHVnU65/NeML0MYKtoyIY0fdGbFr1zVa1HG4/Xd6Ditx+urex4kqFx8Y7hDmdP6r1krT5Kt7cWiQhsVCCHBPXuppe0yk+RlkA9
# DATA 5UVYQezTVyW5FHza0UVQzEqvi3AE7GRZRXPuRfM+8dRxwnBZSBCiJpZ/niYBXwFwN+q2eCPFjaE7PRrFBWmPLqaiWnDAdmEG5iso
# DATA CcQRHwgbchUHBeIvqDeQbp0S3cLFwnUAKZKAt3EPFBMmxq0KgOHgl6B8H03vRtcousLXL3QEoYhYfMkcHbiFOo5EowC8A6oeDsrs
# DATA mbA74GsIS2vD8ebHuvCRro68mA84YKPEwefu1CZSR2psgSRURonwIwwRJPt1haERlsuD4VPxhVtz4ZLGNFKpJchDAQKkCAkWdPKT
# DATA YxYYDcnF0AABAC5gnvWBYx2rvKeCF+Km9qakO4jpbHeDCWDH0LYatcWWjcOtdECpIqZKPJC+cWakIbBETSmbvpSAKbE1qS4Po9Jx
# DATA GVp6NMFeMwUzeY1HXOwDkSk3Zolr3LDbS8GParYAVAvuLPzwnsIsP9Q2BdaNEo7x7hghdlAfBO75YbP4ZyQ3yZQNSRlJ+WiiRqqq
# DATA YrJbrZ5Ysa2WaEJ/n2zLZsSyuFhJJzv1iD7i6DfMc46qDkUurCvpCG+cI8wy3X3PKKz9JOJ2J1QT1rBklcfvOvEJOmSd9KXdZJvR
# DATA oF1zW+1a3DmfvOPt3pOhXQw9C0IAeGlThBMb/gNlN6enBGuVrfHDT1iEt76x01pbFwfxh+ANpquWaiIquRHybw9MR+IJPSzg0MUE
# DATA I9WU4AZgnodnx4sp3DlwpvdlnJIHTBxYopyED0BmjNgVeDpJ+0Agp0Xqb92QLTEkYQYocVK/MeJgoBRFXKgOe0t3IP0IPJ7Pdcuv
# DATA 7nAHNXW1FUKoCvuHU+OGufgHn4fiu54Ap2HZs8B0bLkhqkVq+CJqukZfluRS10CeTuRspY+JI4xii5bfNSTEIccCKMJxZHKdPOAD
# DATA YHH55gaKbghxHUO6/DPEsyTKtOOAMMxRjNk0wgOYDHikA54RfxSU9btmIMECKB5fX1pIiVOBdzjuDWusyfhJ9sWoCQrdqW9tPd7c
# DATA sTiTajL2TJRCsONCgqqqdgBSuJlYwCQ80RUzqQF3V5070B52AKqZ0AEYnx0g6W+aCpiyjIsjDk6hOT81tqtkeDUz0c5he5Dknqgz
# DATA RgJAZA8yIYDCuN0hTBwvh5E3UWdqMM60YK4suW5zFRwE7j/efj/h/3nsC6Qi7+FkNyuAeHkoxLfezyNzBVK/i77J8JWyin/SXDrT
# DATA O2K4OpNPJ/kom4u+Rc6GNB3EmRUtqU3uojubDlVVwcXyfCFRlowjh5DZD8btbpRjb0/n8MhwvJxKdA2VEOb4U0eFRDF82ur2YsQt
# DATA s6CWEh2BEELZTmQXUCGR1lF7IIrrks0LiXVmPzaXH9Rbj9YebKGLCXZnbcviCalrAH6mrAC69Z3SP3uT5945Zy8eQx3oi+FOic9J
# DATA 7r21jL3X+7Jmmbhxq5/pXl0XFjkcBiHrn92xS2xYdgHOrvWjjF3rQvOff8dQjmyu/EUbBQTUUZi9noeqyXqMya1qYVvr6/SomLGI
# DATA xpi4ejd7TXoitp38GqkUm6JKISzGTKRC1qmVEeYNwAANAEMTmuPAkrL9WkjxngIx1KotKlDdYPSlR+1noAQDGoAHXPUcvnQflD+o
# DATA lEutj0HqYFfRYl+JpVPIlBWNuX640OuGktGKSyA6qP3E0i5Zjh4+YitcEqvKIrwZgpk4Lm7ttFQEEctLtWSo05zf3VPtLDlFdc+D
# DATA 47DMJ59y8+T2vdNdftAX1XUBEk5Z4laHnUATGQwFALW2sACTbMkKlxQQrvxEeCHWfOlNzNmUi9UZB8zkNpbn7EhG/wSIAehHmOml
# DATA iaDWZXAPdNRSMqatkJNKi26Brc444ugnlEhmM0uKzkMkFB3wZ6wXyG3Dboj5FkSSuu12AUvxs4CGOgY1GdVJ/C56BJLUCENcNHLt
# DATA 1szh0zuXgvs2ptAQNYr+Y98Vi65q9LX8KsdAt6Xpk0OuROJ9Kcn3ys8RLyW++TYPJYa9DE8mxyhPhKtKG0+ArY2Vh2u6b8n0q7Tj
# DATA SlUl4tqAT2jYzJhN9Ifggmku08rFNWkqF9T3pn8ndGSjm5T0xS8THINDAQxQtzeoGW+u1t9df/zwId4BuUCuP8o3pX76RIjXFxcW
# DATA /DJ4xrJe2Xi0+bC+gzu/vbTz0YOGlpHyhM6UfsE4qstJOL19kwn6yYkD5AkmYPYQyXB58V2KIJcSrHC9b2zWeb17BQ7mTAaoR9OD
# DATA B5RjjVnWlmlCn5mpVvdj/3gOWikgI6gbvLfgJq7BfAAt0m5yP0ldb6+fJPB6QufO4pRdiD00bUxqWJth7O3FjI5uH1agCU29ku4W
# DATA jYxJCM7jVbpBjUmCA3yerhCDAjoVaICeftQWLQQ4s73x8GkMyYlZawHQM0ABk6h/XPFzyzR1SOqBP/1mLitLuuBmkYfHEiOGy5j6
# DATA aqYbibWKGLaevVNyaJFBmy+XTc0g1GJ2ndhltCLau1Myj9N0PObIQ3hHmwUvGCJaTCvWq0u+eZNzXobtJ6Lz6OZQVS+xazk716gm
# DATA abcbfjB5kFW4ZuIhF4TNkLFoUE5Ns19Hnnsg2ZQbKkcG5ocJaiM7MyZybLUKvcEg8gXl4nWME2W4A3KVlo7Wrg2XcUARsLyUBCG3
# DATA AHNckBwY0FseucUrursI27qdDs62qK2AmFIwNiRcGPfX7xcztWJegV3mIYOKhai1tpGiZbLHL3N3s4bZojpPo5KnG57LZ+gzgGWV
# DATA gpstf4CrrurCLeb6H+L50trQlJZe+jokz950p4Wu/CXjJK5jKdDRpJR6NL+81jlF7TKLvfoN2bN0uZaG4qX0mZe0tGc1MLVxs9AF
# DATA L9UB5dhEsw7uPHK2XYadrypwn1ivv1ffcip6NdgYRApTFwWNnw1FR9t94MfxdH+/1+mhYxfE9ckYRQjRAq0DjEpbHOAOezGC2iRC
# DATA 0U2gLpPjMbqCwqOUMAvV/DyMid2C6WqAC5SBclmslvEKl95MDQF/eWSvbISvnGeGlHIzlO7K85UOTD5FunR91dp215+VWY+/T5dS
# DATA xKdKIt+P+j1N1Z1QyfsdYEqpaviZOvvvRzVvauX/XFTwuWTcq1TIz3BegoBz66ELqeEzCfiqlO+G3v0yGndXb522o7+031kubPIM
# DATA nXVvsD/0aeY5rDQLLlxHIhECUO4y4sML6rnhvmlC8GnXZ5Bc8UoU59gK1p7PJuErVpy3/DZ6Q61JVHZQzamOQ02TVrHzkEVdYr6s
# DATA VsfW2LsSuoEB6deMkfbv3xSl5maNNkAENjZ2OB7H4qL6CRbE/mrjvrVPmjgEGMTcWlt/e6P1tljgXB5QdjE1nsRTQH19Z+t9swQk
# DATA bMeBy5km2tNhknQOh7kLnf/t9WnnYDCIT/fczBVx9m86cQ/l9vn0/FeYl+sj+Gl5MKSci2RKwFoGzEQuxTMpt4UAAO0ry7B0R1eu
# DATA Cm9iRGENogrzhPzM1FgjLbO6Gr/79tofpqmqNciANiUi/aQ8jZ7pXQ0T0CBeoBaIHwlJuUPT6/7CwTxHitb9G+/KxDR6mk7U19Mq
# DATA J7Y5kQWeqhAP8Qrf8y/g093BDRUCkN4OX1ZpY2NKdCj4kT4KeestXsjVRy5MOCBt1ZdX3w8v0pQLHcsucTyzHOyZCtTkaFb5Sk3P
# DATA 3iUdnUyQBk/tyKYSUTYgFKg7s05Gl67+1eA+aZWhPkqxi7j4R+1jOG5hxqV2MIgAN35EWWJ0nqXK3EztrKJnHtCan66kikY+JclA
# DATA CbtYXDob/I648z9rZmzlWIOsclXI1Ql55j4/+/r81wHtpLLVlA4mH9/VJ5i9tpCsSsbWZVgxJcCjnxubxsHviy2n0rO7XGEJ+af9
# DATA QgTN2BytR2vbj5Z3Vt4JX2aWObESTPK/nv0umS31C8yUCun0fkkpBMMZkzrzuJbH5DlL1HPMrtlCnr/oVJ0P1evJdpJ0+slORVSc
# DATA WbybPcfJ/2Ck0XEdNmen08n2L/BbBuxEIxASZ+Yo8rb6NEVcvoRhJ1Mb9Z0awV9FlDQ+ehCGDAQRBqhh7wZ7xxRjOhr2BpNKsCkG
# DATA AQKJg01UtMwPogkcsj2lsrIBolOHJTzfiDqCznAEec2UorPbax8MhvGk1wEV5mRI+0tHpkW/lMk+xR7fMiHs86tBjeUw0/R1aV6U
# DATA IH/ybeaaCYdDb0q5wutTeNo3qYxNJi2bu0p6TtAyKq5pUjAAf/v97Z36o9bm8spPIGOK9GwSB8HNxzthVk+9eVONNbCCO8+mvQwG
# DATA XSIAx0j/+t2smnD8Z2VsNbYpmbCVT71ehdWl1Hs8cG7Am5MI/XL+IbkkKDhOScX7US8Wg3Bgg/8kVEqpT6scMIPes23EXyyYOS4r
# DATA O4eUEvHgUe/Z2qBkJcCs4EvIq+hVmR4AgQFaE3w1NpUzoA0Eaw+vONfFRewGA4oGLwXtbpfXezwdiVZhJIh6seh5B9Bb+HRauJuw
# DATA SXrKVvBRou0FjLnnttCQcP7Qgj+taNHMO0Ds8EiUKYphVWfCvGotQkIkGPWPZSyZWAIlxBBz3tobdo9tXA18SJ04PfaIaNBtSVzB
# DATA AjyV9hCBKRbCFYLQLAMghsyIKQEVPUpKTwEWxGIJIRYRbSHMW/XDaHAwkRI3GLOg366/Kb6u3459vX+KhmkSMbAMa8gPcfLS6M8M
# DATA jM8mKhMOQItnhNuQB3neZ4pGWAEQTdvjqMVoAdga7i3jI5igxASRIP65j4DEePLBGorpll3c95Dy7izcBgFLmrfCtze27q+trtbX
# DATA w9McKl55upDZSMFH80F9h7xt8Q6pmSFfLMkRYbY9XDdsCTDNaNzYF84fIpujfkpHEIPgUwjnQclNof3zqX62Wa1RWmwomqywTpnN
# DATA q23pQZTaUInOmNIeerMp4Z3ms3HBCT8RTodL310EWfqYYvWIfk7fFi4/jERwHM178dZQKPlL1m65I1MU7KVo3xN5nLNlmxvbL9u0
# DATA PnJkRWEGE2pBAsck5240M0mMyyNsaRXmafG2nXF7EO9H43IdNjeKFWT1G78tKKPSiwVz7E20am4h+BGcWgr6GVRZ2iC5V0bMjPNp
# DATA ICDS7OG+g7CfTluKme4YhggLJUtEOByfCeOFvgIuEIh3gnHxjEu2FT3poXrh9Ptesj7CxJa+JHHi4ptvdyie8r8mVS7dvfdfiChh
# DATA xjwYDjo07LugTc2pOf4fGtSQbWmSGG3FCslLul3N/GS/dKm9IZXISSy8Ju//DORtq3G/J8I2aTphm7kKOk6Xqa3DwR3rcACmu7c3
# DATA Hq+vuoeD71QtajXoh+TBoxRAsJxM31LS99wR+1SWGkn36RK6JHcejbHoDltCHgR4OOuMad4HnuB/gNQq0jGHpinpNQ9PKURA4xUF
# DATA 1YckbFz3YwE6L/usne59/FmYHbbMmILbGys/qZtUbpZneYyix42pfJpIBRS56JSkGoYw1/GhqrdYCXR9z3RMYEUV/mntDzFZECZY
# DATA 7YE/PCfXBDpqtUCKabVCmfV4HKMjh1h/+L2yPD6YAozhJt5RmbbAQtoSMlCn1Soab0J+slabXyloF0d03txEDTgDDeMvcT4bjibz
# DATA ymVTWm68hZk7bedwCMjGNQI5RvFQO006yAYIky6DTsVQlCUSJj4rQ0uamd2QcZCZD5HyvPhm2v1+ey/qZ9xHM1t2FeANml4Aqk0z
# DATA 7jN6b8YTjEvJjeBgVn4W/8DTUv8Eoaq4mUbTHttYF1x0yW10860/g7P41pTy3ZBbCa1tBVsNuUKAVnRSBVFRxQ6F1XFAc2nmDXyL
# DATA zBv4VQwYf8PZ4e84E/wdR12io/vrJQoycSYBeN+tioOf8DuPNP/iUc2uJEGdFqSbDeHqVp2rAl4RuljE1tRlFSvosCqHLbswc41l
# DATA lKjxJ/Ai/ux19dz4UOlJL+0WVZz7i+vP9ef6c/25/lx/rj/Xn+vP9ef6c/25/lx/rj/Xn+vP9ef6c/25/lx/rj/Xn+vP9ef6c/25
# DATA /lx/rj/Xn+vP9ef6c/25/lx/rj/Xn+vP9Ud+/jdjkZP5AHgPAA==
# END_REMNACUST_HELPERS_V1
REMNACUST_INSTALLER_PAYLOAD_V1
if [[ $EUID == 0 ]]; then
    bash "$directory/installer.sh" "$@"
else
    sudo bash "$directory/installer.sh" "$@"
fi
