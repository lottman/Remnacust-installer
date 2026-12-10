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
HELPER_BUNDLE_SHA256='33f930ada244f258b1af85f2c3ca0168af60d72b808f6fb817d37312fb6eb578'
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
# DATA L94lKmy0G63BYM278773h38fZP8bBfzf4P7vHmhnefsfdLs/2P//tvV/P8NaEcHUV4cu5pLwJuV/sXRQMpksSeOo++loRDXSmJ78
# DATA MMV7BO+r+8vXc6pv8Xw+TdWXy58lM/UZL7oZJ0P1NUl/9+LAV8tFMtb1gYM5+in013gys79zyWDMTzje2T3FWy/KHGYV7/nR0ene
# DATA MSZnVL6Zft8/3ntxuLP76uT04ou9g5d7xycXX7a+gWZ7h8+ozfd9+HSxqtXO4e4XR8d0ozm5avGE2Hy4Vv10Uvtzbnnx2avDZwd7
# DATA Fydf7ACb3a7Yt4BUfrBW857vH+ydYDpKJb/BK5znKaoqfrPdEnmnedlvjppgX15cMRYbvqMNWbo9cqw+5WSJbmnZ3sqFb1tezkA5
# DATA PbcA4cwaebUOWHiq1TFCS4mjBH93rGOakCWh+U7LglGiJyQGnPPdMqXwd/GT4UftsarUvBc7P7k43vkKS8v33CIa9AgXHJ61c49y
# DATA J8uiKi62qmuIlbmjOAQ4qk5FDIkM0XN1xcmQLzepE4HrMnVyW4nVqbwr27YhR3ypAWZUq8ty5X2R3hevY3Xb8pa3sihdhWpNqf9U
# DATA P91at04/4Pezxvq5/VPt49qnFRUjvfeMg9xfIMxLoNLFmTBf/wJvSIjVdR6SqIlhnwVdHVmtrKtDNJR7MUr4iNhiOYPNizXGMbSC
# DATA EV4pvYj1iJIM0IH1HLlyTLXFdYpq3n3VB9TZTQONKt3ZqOiunXVkGPBOmoSPjs3tV/DWX8T1ME3HVdMp/GrNRJfKBlKhTSfoZImw
# DATA bRMYP1aryDs0xJSmKvPImv8jv3XfYjzTN/PJcozSdBHPzRkl4bVYdGTqhNnoa13a+3KeXKYqg+fLHnLbRjyNOHsH2PKDOcb75nam
# DATA MgjVQpE4TKby8GxrHU/1YP/nDBI+LyuhjGBV8aGdVYQi49nO6Y5fkQqK9sbAh7s7u1/s+bYcoA2ivm+072gvYL+12mNO1r+axm9m
# DATA fG+IM0tfrioy64HzYpGlK+UwEVBm4b1r/UIuZDQ6howVTENQIFx+xMs5x8vDZ1VmQ/4nzI+EPhXEDo3K2zkILVKunTVlSarDtcpa
# DATA 7ax1rtkiFYfS7E4ntNwzAAgU6KZcTK8RvM0KcOdeBz/DcHV7V5k6yYGqnjIJ3iST5WRbMXnDIR8suJk/Wl7E/xeMbTrtgBXDMCdl
# DATA OQ7mVNPBnPG3Dp0jNfIA6QzWvQLEV/ODDJvFwcSMRVfgbcvPdAqhKjOBPlsO7ZBwAK4gzx8BL9U6W6SpP8ZMG5dK8rJOX7fAdTKq
# DATA 88C6ZAGHxx9g9I12v7f5GFxJR4XxZcbWOTfsWR93jkVM4p54W2Erlu7QFmFTxyr+JgxX0bU67ui6Unj1TL11/uC+ejXNlrMZZaOq
# DATA HaXgrtT+9SUsQ6dmcv7tZW05VI52q0ZzkPVBQ7LQogvH3Wov3DFj3SnZY5Weoqeq8pTsN1xbUrj1qUIuiaKOdso3pLH7wczLFbai
# DATA KjXPTZVTKgCfyimkjZUjEVfPnBBdP4c1hp9mt38JGn7tL0Xp/EvWOL8BlbMmR0cfIQ4d7CJQVDOnIGstLHKxCo1ERBmpLbI59A4g
# DATA 5xLvgIfpAnsw1WM+FG6VM+vCjclJVe6YYcGc7EzOHS4UXE3/h77TCOlAMewPhAML5ZndkC0n7vCODsgEoOp2IIWJlfAIPsa0tYqL
# DATA 4lawZBFXipeEMmBrdSlLJmUTHTn4Fld/i0UYnZ7X1Zn4tI4uckZny+UAz9tys0cuG5O0x2KVHvsMkMPh9Ta+U5aG3FdXFSWRJmFX
# DATA LhL27fSiK/6y1UKSAusUuWoG8WdukVcQqHkZv7qfD7gOF8STwxD8KOUiargPKo6IEVbz0bYWOBoT959nLmp7fLH4Ctbj9FxkQfry
# DATA S1scU2s+slIr1JuX+y8RcpfeLeQW2pRXilpN8upqxgneVwq4sy46XUH8+rq9AtkA+zLnOWTq9xCZKR6tXypJvi10gJvIegU2gfJF
# DATA 1VljqdXtDWo1pdFr+eIYUgrRwLCi/pk50i0riXv0449l5gqGLRzjrrj8+hyiC7pz/E5Spjm9nha7atGKWutavr2qAtdDUEXrnwzj
# DATA KMpp/ZZSnbMb5cx4znbMV+C7x4isg/4KNoJt0YkxjING5OCr8D2XaG6d9bfOSwxCxwikbbDa5HOUIzWMKBfyFZl/b1Vx1dVCR+Gu
# DATA RPr8LJGT+OypbQx7HbGKZMi6JlcrX5fsA3TgNj6H/+DxZdr36fCn20na+AzXef+oyn3XSi0HIKmc4aBcX3nDQTT3R8i8PXeaWUHs
# DATA KRVQzizTLMQ1zIZOySRweD5dsF2Zb7EZJBnYBpYJYphcQariIFCx/FgtsEF5QLrixkNc7RTmAOLqNr+IWc4RwZ2SiOTuS10O/AzM
# DATA Rqn0q19sSOle7WU0T5ToZexhjZEnFTNOQ1ce+eab/M+P80DgNeMFEhU8VvInXVC4WCOcWyiP35CvnmbGTWpMWeqGjpsLbdZti1Y1
# DATA S2dVxedqq7i7fs1h8+qqpuJzrVJNo3heJlPCAISUXQ3vIZGSLhezJZ0bMIRZe4CG+R1FujcrKLdUBsgJx4dEQd6rNR2lfNCIgDkN
# DATA 5vvwS7Woz2FDorc6f0QI1UeMWPjbjrZQ90EQdDrwp+xYDmb305Lj+3UbQa50sfi25nT8W5UYGVpl8zjLqow33MCkcmNFBYJqu6kr
# DATA aovQYEGhq7bhoj5knz3ouqNePtSqoZf8nD0mYH7CkSj2HFJBFGzckKkr15d2seXfFBFnxBTeyMuoPEuAvt9s0X+Razeb56obtl/o
# DATA AR6BCqaXMXrHbUlWxxfcepKWNIeOFBQYRFN6Gtcv5yiX2CnU3t5Lq7zV2lGtTDtzy4IuWKE9lE/0pwY6ELjABusvNc1OKHYn9o/z
# DATA dqVEg1NkkjNgtDsF9V3d05d7xyf7R4dqYK7s0WCf6GNcfdKrFBLjaIb6rcSs0HIxZ9RZ1twHmXAuJvjuoMcYcY9hhbab2H6qSARv
# DATA 1qZKG+o8k1MFdMUCO4RDZGjKqjir/l1jihxOghhZv8eSiW3valckJtQYb+SW6jTvltxaaeq6NY91oWHBx9tKoQPNxMXW23J4+929
# DATA AshxfdXu7qyNV7Vue8BJ1ukdDDGqe52Q/UwX2219qbvieVIOueACUOv/SBe/5S7QPWtvv2WT8KltywCynt3POmrOawSnuhGSWqst
# DATA wv4CkR0XzBZZiimfjeFV4ltYwZ8UeVvGpupco+kR5i/dyMZljuZVA5V1xxvFmb9502xypMu0WVEH6JEi0JxUUxcn6X7ZBL7n6i/R
# DATA lMA+7nbldJ8ycE03gDhr3b2HCuMUToCbxmUhnZX1Fx+Nhst4GqvLbrzcratFn4M+SH2vu0GVn3Q9DeoMoD73Zx8GLDkDyCW4XoKK
# DATA Fc+vudBWFGBGSGQB3fClUpxPiSMZ7NJbueqG6mHmepMkJdxhT33JYaArGABe0HVhqUZURHNhcpgMiTRKyhfl17pq+wTvrx8n+t5q
# DATA Uogx1yggDkPlwFQSElImfsaw/Ch5s11piIG3jlGQZL5tbaDaasr6HZ05uua4gVPkkcOEFN9+zHvaidPpuO11U1PtX225e0snpJk+
# DATA e696KC/aIbQppIl2T4wfSm9qpicNykxTTqO39K2xt/eT/RPYEvINRPjei5enX9/dU2Kl8OT7/s6U7lqygt94fdNsORwn2RVtgwxl
# DATA vdkD6n7RqyQr6W42T0OwUvAwPpUPWcCWiZfAFPhKP18Fl1RiBxZ/kDS9stn/LszofoYElKKOu5fwJq6HQrgvuyD6X5dVldbHwMlr
# DATA OlxdIMFplkeTeSK3V5h7VD6yOYn1u0KufhPp2aksY7b/o3EuPhTl3QPSQBYqmXYllWA4ObIxnyzmsbWZbF+Dq3qs9GQIkdCGd153
# DATA PLh2mhK9oMP1YFrWfi+FB9KZojW7dABaB1RPDWMElbrWux4oGJCvYXBvY8LSo1tL8PfRzZGmPgweXpBi8wdKG6hqBhqRVC2CEGjI
# DATA kqwtXXdA1Ohx+auMc+tdx5gvdGIXPOCSBUrrpaaSJmQZaLrqAeur/MXSiBkkVotrDxfCYNr8X+SMQT719rvP/2+1uu1+If+/1ftD
# DATA /v938W9tbe04xgpVfrac0YU1cWRVRuYcbqllHaBTABNCI2gcorIxWo7tu2nvSfendP0PSNJfDkWf0b/c6o/oc/W8472XRyf7p0fH
# DATA +5TpzgeSpAQM+hsur8J5I0mfjNPFAkz6J+YCW10mpvBT/tqm1X0UK8s4/ZU8zvc9TkEDK4Mq/6DkFhfujMvc3D9XVQmn+Et+GPod
# DATA er7z+MZFQqqFz6vFYpZtPXlyCbrIcohecT3ccW4Sd85kDZiP6oLhuPP2X+x8jvUHc+cgxI+0ddZcHwTrI07+qXnP9naeHewfYg48
# DATA xXBVoGWWZglVU9K3Jpjsv8ofV5xr5QrRYHPZteRL/3GFgr+qEHq+1VyabelmCgzYYcH4AktyV3lLYTp5uqCMi+JNL7qEj3WvEb2G
# DATA 4PL7VjhBp2ljFAgfcsHI/YhvaszHHRRereiD6YLUUKtHvruA4XzgJhznxtWqBcgxLMJpcJmZCqKfFJ4/I2vaNPGK9yhabzzyeoZ0
# DATA fkmBL3OtRIM7kYssrdrDN+g9PYMpSLG2kXvfIBd7tGmJatTZLOhML2KhICv62uXyBqcLR7nn7cgzMHc+yla0Oq+d2wsKgOeLLV9e
# DATA UtE3GSlhp3QeeGuWdJCLN4O5Z/Eu508hGYGmA5qlZDXhSHRlsDUrPxhnKVM7WaCZuMTg9yTI4qyR63XnOgV7MMheY8/PqPggem64
# DATA Azx7Ru9BR/5PMUOZf4+w43g8cjsrX8HSuXECvYsPeVqCvfOS4lqqgqW1cTC1Hk/CJOGigWIO3c145XOtZnvGxjr2pyhra8UNoKVr
# DATA X3br50p4zsyXczeaxi+pIzyE9urHqATXSUxfsCqcy+1DrZdvfdhoIpya4Tq3kutf10lKNyYpTBfjBFXrEhzV1Q+3/WbekXvKpS2V
# DATA y4CYnminoGkEESXRgHIP2ntk7pIhx8e2pTU05stp9UwKWmKRPpzeeZ1TwMSpGwazBV4ALdPlHzFSoj4yKNsTUPc3mnUDeM3JQlEj
# DATA ZosIWlMeTufxiThC9bAksMbwDB1UcZTpOY+TSbJwczOtDPP82ACStYK8JG4bWfUh8n2wjTh3VN28x/dt8SWjTmhWmnFk1kznNonH
# DATA ER+FwtsI4M0tfp9jvjIW1iK8YKmlTPqEytcL6VVUncWACyvqQuZOipRaapZFhcvnLufpku5PUDODIewr/9SL+u5sGRtMR8x7zF8g
# DATA 8/Ztg2jvDhOLP6bOXXCcFdG9uxceVq3Si1zjU8rqvo7jmQCHlx8AM1X7hn6zdJn8JkLMtpsFXDgoVsRpDWnZ1pLQmLlHFcjvbL3g
# DATA xA3vy+TW/TEDfDA/4aXcR2BVVVddICdJ2Edo3xabXzlO/VRlx+10aA3L6kt83Xuk7TR0FNJlqhEe1GN9aiJafqVmXaCuOTkCgOu6
# DATA 9SDkUQ5sTYpqAEOTuneXM1O6XdlxwxIZVOh9XL7bVKXTBXDOMLf3XIZnDUmH+dBmv4/F6Tw1MSZx7sN0OSVL0/FESgNH7y3Z2GZ4
# DATA Swvmw8Z43xwIwntQypt5JT6VjrEtOUUjRx+uOzrh9IMVe+U3zu/qH23rTb9VVpLzWMtMQREwHtw80dZq4cie2G2wm5H1x/O56+0d
# DATA QrvX94YjXTOghIs/eAn6930t3kbwPqJsHSMSbMtE8ThGm/Yp8BSfivDWFTucARFS6qDUrnd1vcLqzidUh1cvTS2ns/GSfrLttx4X
# DATA pLT0iBP9sSxsKcvDaopZE5l1mC7HfH0eOuHHt0qxTRarFof7G1V2cVEB5LcC+53tndGmshDDU109mG5NVww2RymV2rdxrX9wEV7b
# DATA JPqQgr4sezCuyVcxbSvLdUV7ZLVWeV5WgK3XlQ35gC9bSWq3LK64hNVdbfSFZPb/es5hXaTh9zjGA/Vf2v3Whuv/bfa7/T/Uf/2u
# DATA /L9fSlRV5wMK55CLvNjpKrY/KixgoTODu8/fm6vbcq/7t+6/BDvsJZjcb1Z4gy3fr9RrsetP8EFnUlvlLBd7HbbzZSisxGi+d400
# DATA 3fsPMlNi0tVy+pp8bwvgieNgMoyCLeeIgmXt1bBGRj5CyxApRZD6c48c8fOSChkq5M2hqkVwCfwoA9tHKT9yeTPNx0TJrHR2S8un
# DATA Bk9UYRa+DKSo6I9hcUvf0/xxnZ0Uq7uwslnlak1OMuSKAHSCwHkslMfPYY73qZPv/su7X3Jtb1XI+x/gz2/f//z9X7/7Z6HM9Xe/
# DATA eff3eIX9u3/CQuC6kofAn1kH/XJXUMvln/aZOvNMzqc+osz83YMzoFrjMgMqPY4FyH/zwAwocZq007fBWYXSus+3/ICINEACZdLg
# DATA OfFnc5FQIEtBV3DyTULLGS4wKAfmqj5LCEpO9NRCXDE9aJag4w1p5ozx4d5TjqPwz+SMENw5PkwO2BJs+jQ4XSiTTO0s6HRut8Qb
# DATA HZKF1VB+ePAs4Lv/S+GV67kT1n/z/m+IpLCSO3zC8u/v/4Zqwr//T/D4H6n8/D/DS//CRwZLCugLsVgg0jEEtASAuak7ZZmAgknU
# DATA 6yDhBPMJfLh7EOb/goXnf4NE/u7vgWoQlt9wWXwsSw+UYhWmx3r37/4ZpvJz+P63K+ElkgEI6yayQLCf5eA+L88Ik+vORlZg6a0e
# DATA 5W79LWziu3WwR5Zv1t9ih3cN4NyNy59VculYM+XCGN0TxLJ63nrLUOrCf+dqMB6mUrBiTNiALs6jJVAnk6yHbEw453sfk2VpcyNY
# DATA CFiGX737l/d/V7KLf1GplZ27WnHn+iPR8ccSDavw1ez5E/FmevrCTXZgfOjUmNH+4t0/wpdfvv9rH//gByAzmN29POvxx15ciE0V
# DATA ALwtrbwCgIoFruyEPqpI2AfPGrbU3/m0135NE+XbIfhnmPvP3/0L/N8vHrHWxIr/B3tv29xGdqUJ9mf+ipQ80YlUgSApqVQuSJCH
# DATA JbGqOCWRGpJyVZliY0AgKcICATQSEEXLjHC3u7eno73T3bP7YXYiZmc7dr9uhF1tt6ttlx2xv0D6C/NL9rzd95sJkFKVZ3rs6SkR
# DATA mTfv+z3n3PPyHEruQvSb+sYumYrXmBslunrSeYhYS18yTd+/auwXcABWhH0WK73R6RAp+godiZXgMNDnPDOHk9EpXIna6pP2bDIQ
# DATA cspdeEefEusrlk64nJp9JDA0z2UB2YsRYuKIPxdC/KNX/wR///2rrxKY4V9Q+pGfUxYQ3Im/efVl8lF/+vHs0A/gLtdTWmPgGFdC
# DATA 5MpsBAcqss+vCcFBgaldu3bjUudFNgMO4EcVm0REQCWQqHAVWNPuNBT7nIQ+SPKypi/xVciMS1Z+K+3UWsGPIqP8r8QQfy6LxDlV
# DATA JAdKAgvFZwTOTEK1Aj1MuFY3lEJ1d98WvQ58IyqzplYJZ9rH35ICVw4YJnyrBfLQvpKFDmjsSnJC4UQ2LrGGA2c9Xl67Ri+dqBjp
# DATA iJZKKAMrCR76nRJEvHgYu+9QmFlvioeuqXZe9EhiE7Qlm+4GVcAWZNGS7FA1/kcooGyMAZnGObcivFTiU7UFXYcuWt84I2AUBp48
# DATA 58WB5AfVn40KIRckDaSVe+vvQhEG6Kt9ZhxawbIZFEcpDvcjp/z5sYVNRqOa4w7gSJ0yJkfuXKgW1LsF1YRSaWTU/5F6/WcwkL9F
# DATA 8QHku1D0hEdfAFn5MfGhL70pQfEVvnr9V9ZRxIfO1YjojYZd7B+dtSVOVoDG7D3Tj1ytrVEtgmKy+/H6MhSK0T1L8P4CVpJJOxD5
# DATA tCxwmTuYTpogP77lMHuyXpDPxeykdsKx7jozq1Xu22W8oHwXv/oiOngYN67Vvye54jcJZtpCkgkPfvvqny25AWlU4dg5FwzoF9Hc
# DATA 0anUrMj4kFWio3m/aHcOi9FgNhVn9LTRIPcoeotAl0VJLL/ioTUNIUBhARZOgAIVWFwAgwsNCZGwO2C+RPz8HW3/nyTRif1FGh2X
# DATA GkGxUNPI275AJob5x+Ao/TVmQOPjdKHGqUXUWXsx7mifYyeKGDRBqnUSXp5WEWfU16NJuMuDjxVsQ9QPoXzmgWg4Fc0RblVZx5xc
# DATA k46G506VDvVABYIw+u5iUGhfSA5fzw4OLnD4iMBoOQWp4c+RObz6RzxoFgXVNPcrvNHQsVQiTOmFhhkcUccynAlrYCaddrCmdkXR
# DATA dS2p5/LLK/eZv4BR/yMz2Nf/C/z95ZyVNpBOVpdtFA3lVGndCjz1qwoRs9WcFldRd7X5a/yfcFnxTgbL+hesmeFDewluQ2OzZShL
# DATA 72lClJk5uuxTbMo1+RftvTYP/VZybwASW79rjKCowS7IhY7bEiZ72zhD9JxSWqYX9TCLuoPB6JR1gP7E1dVU6tv+gfZJFdfVtYNz
# DATA x5av+m5OpH5EG468FeSiIC0v4M5EWRn/kU7bL/F0lR09JaihJ0TLaXkpWJeXvgjN7hTrjvAJUsKo0O+2C5HQ6dCop+oMnceXteg8
# DATA z3s1Vu67K3r16tV72CNaGzjns86AKH1P7iniJT9Uto3pcQc1FhLdxo6Lhrqi8cTlCRp8SnK9GjyiUBag46+cFMqhXtQwBKXohxVY
# DATA L0aqCF7/QarQ7lM47e+0bGikSqlDoXTRD/LzMAInE/Bvv6GSweQjtU/dP1EuVNRIwpFbQEFVJrBcBCCqlBWV+oegmchacbQVuFJM
# DATA WI85LUbcqIB58hPHuy0a3O9UpKZEYqV5a+43r5OSoJYeDkaHnAiBrz4lHjDMIBeEnfJm4qKMszWPcbqySgCOJZUuxQVM3LRKjNOs
# DATA QR5cWFT7vYhpvsDC93d/CMIMjN1Sx8izW3PlIMrlkIscxTkCygWEk282gzf73jhRtErzSCeFFJisVWTENscPLyU++zbDa6edp9U+
# DATA Q9ogulh9Rsee/j5ykbvqtqqSyg9usWGRqnPRwso39LJp0FXAL3/P2ubIJrE0zrxIrv8BV8Gm7ahfslLzWkvG+H8YOqyfBfnYpVd4
# DATA VHSnmnFwFD+FeqBUjydjZ4c+C5FI1PoV1fk52uW3vR2UQ67bnlKW+xOn1JOReYu5ffozo05vyFw8NSJ9iLtLU6SA9/p1Mw0orVlE
# DATA cXaS7A8bhzNEbSmpvshL61E3NX9m9BVWTUxQdSyfvYKwqduAhuwdWgIoIuyV2qQTFfaUNwqiItH32RzvXWZGu2cF3Gg2XsD9bu2S
# DATA PodONqPfh//f2urNG2t+/vfVmzdX/+D/9w35/+1NOsOCDyVcaDkHFjAyjP8pJMYBtQn5BG6wJtgb6BRKzqPZlMsSrggUQZ/xzqBY
# DATA PPVbdzQ+e/Okbv2n0Hn9a9qZLh5JrlK9TQYocjPyjPsM3ZjRMkv9kWc0osSUIzVLHf+aDelvN4UcHmTOyzIERjnFwCo87HSLbpMu
# DATA DWQtgwYjsDFAqtVQOWWbNSov2xmSHvpDj20gExjP3Zbo6T8BGqBiFYB74+qALNlF5VXyUJMHlnkNHTQ6kfWk1+88HY5AsO6yzgNk
# DATA Z4KdmY6S4nh0qjcKETnaKCTNzqQnHEBGO0Zs3/AxW57oVT0ZjXl3OjGJAuBIU8g5vuy7jEqC46of+JuWcf9scKYh/bISZc6fjUW0
# DATA Cugt8mfiPfLPaMhzU52okXE2hLnJe8Ie/D9wWfhn1LAFDZEJEN1UXLe2aFoflU5IwR2ZmGW3P3qa8IgRomQ70GNcf7NeV9rHjH0U
# DATA 3SpYn/2V73YB17FXv3OdK7DPGioWbmDTdocALGyvYTkQOi+fvclM8r42bs6acR+uJya2QXCOrQli1wz4mCDNO9PGbnvz4fb9jRoj
# DATA HU/b+M74zGLBP05WR8AWy6Hp0alNvgbSgjfvEd1tc/i1yI75z3RL/SnMI1xJ+d75K/Kx+S3qkH6H9mVcFriG/hpmNriT/+b1j9n+
# DATA jrfvX7IfIhnsf/36P6QuEGRb5lquqjLbjpNFio/SptmPCAfKsSDNhOGfU9Krys/khzg9a2uUoPE53LVQrSuzAQ/oislwE+op/PaT
# DATA gMT71TS6VJjQogtHoC+dIrluOMV4cA8ge4Y6FctVNocnpO2tSfk4FLZkFcA9cjRCtboiOoWQuEB+pIZcBaLsp90HW5+4+0nrTnWR
# DATA nY2PwiL67f3NnYq3u9v3vPpLNa6LE0jcdkSVfoqb7lf2lmQbubUp446EFf1j6mU/4lP13nts4Cg9PBcY2D/Afmflzs9oSL9IXv8F
# DATA EzV0ya0eEBwn8v7+J/HfVROBHwGlI3szKpB+hR688Ihd3mpWA7dWQYDwWvkywfwd2smjMx4PztouteN/MC6LLvIOO1WXFCrSLMkb
# DATA QnLECHVIo4ItDVx+n8/xQR2fb7d37m9vPfgczir9gu21cW9ve0c/2Nr+cPvBg+1PBUzVvoTK+YBiR3Q6TJuOlbHmnHnrqJMmUndK
# DATA SMRBPVFPmDocODs8JMjK4qUrEpJkVcREKZ5m6qI090v2EiRXn1+LuwHuCiTA4uuEpJeLWzKE41ZLKxrXXgT0LjarOOWMzWfemuGq
# DATA CWAEB2qLPfr9+ViK4ipC5d0BSJdOyxLDo68U4q9oaT5QoG33ezaIexBdEOrVrN3EhkVOB8yql7wnzUjdzkyaaG9sozMkdy5vhQVD
# DATA Q+CZlaV1hfR9bEWoK2mdzRNVRTNOqWSiKVxQcv1JMMgC4aBrMgYEoI34jDgSXXQU7Fjl9FaYsNcr6HCsW9ZIloKq4VVQNzyzK3cW
# DATA U505T3W6gETzH4FC/owkQHIdVG3j50pgDHdJZst35sbhj5Hm2XTSzLTYYTGaBqcmmEMdQoQleFPNhgrrtZdqCpR7EUhsTNE/F5Hn
# DATA QCgjKvEVWyMSYExoQ/g1O1AbswlxFXLd/0dyMCRfQhK9KZYkFJnr3MM6OsPKXymiNLPcRU/2U9QX7MpD7ZYqmMvtY7gWqlucjqdF
# DATA UuFyHctTWwrD3GeBDEzv6CHcsxH3Qu7d/BFZ0ZornIOGn3DQkfKkx4uPe1OEChrYRbI/wrRzFyvalW9mMAvKSo2/x3BZPh1Nevo3
# DATA 3CTmr9zfmXiKP7OVJ66pixjHV7iiIA78OXvAM4P4EXGE3yS0kCCISNwSiuqv/4pMTv9cfgHVIGNGZVGrYd8pVk8tU12Gh3sB//rT
# DATA WY5Ir/jn0aTz9MSkUXHAhcqWQvCKFE4aFBCvFIUVQwGS7Xz4vIYqWUnebQPUPMvP5KmuOhaV1plC5zEybZL+Se07zfwFrsh+8mR6
# DATA 8E72HdwHJtQGapToGXx9rdW49q9Sm4xiuuwcldw1qZVRglCKajz06Cq+YMA6TBKgy3PIaNJuYveRhrT0VlSVHQ06T4sWVVlhT5D6
# DATA 8R+VCVklQqbsKu+EDcgrB2oXPpcJH09GL85Y/c39cA5pPXnWH/ZaabfT652lRu+i57b2nTtXrLSijeWDzJ1cro7nt/adoKxYOFHX
# DATA iB5NJI+KrKlpSM1P4D4cDQktTX245KJhoQQxG5plGMbWQYYnS6Anf9N2ClO9Un+RYzvWfNdKOORiasmWwVnj0Men/aHj864OnewQ
# DATA nJST7E9qT4prhH4/IfPtk+KdrLb/J7dhr9ZuZwF0pOUNweORZIb0D5wlWgCeOn50nTD3+O8bB7zjYhYkEMWIG65aDqtDG5DFz21O
# DATA +9BCikGQBPSpYLyHEDCQ7fGc6Y5JwLccREXr1ElfoDN0m0tfphyJypXgI/lb1fRS1RRmw3GDqxDf44iDrOye8PcRh5Mh8XeZUK6C
# DATA zttL0qNRVW6sN/X8He1h0aBNgw1kybL/8Ny73NI8Kjw3ytYe7h07u2DhaBNlp87nPP+ATAVvl8ghfk4CxC9QViAh4Su6Zv6cn3yB
# DATA 0sTvyFfhC5Ao/hae/oaYziTHGImcKcht+xJDFxm8xHCoBimU9JvXf5OWg9HpdJsIqFNPLLVMIKcxS9KKYaOEQwLYMvokfSThsUiY
# DATA WLnOLRSkLA/y+4TKUWJlWh9H3bOr3Ie2Dgg9VWuygsxilAtcpZmnJqj5IAEV/lV+/iW26IQ1Xp5iVus93nvvvfIGCIj93F4R6L3K
# DATA rNnrqwgQvR5CPZr2XEdWbSk+K/qeKExMNTR8TrBjaB8nQbJusnGYRHgz8YGkEiw144cS1kvAoVUyZQhRpuvc578cWNd9s9dI22s6
# DATA hDcC+kBpPTxYMWEqjCtGk8wcjGE3PdlFST7KJELCT38yGtKNmGcU7g1TzsZdRCSikjAHmScU8OBzPfH7SoDHJSFfMEv3ooidXGaU
# DATA ScjukT/96kVquRXQUpKWM1hW7gvKa9gVk5XnwA1xWUzKs442gnNw90X3Se1GsjZQIXVCjVzvXZsjX34r2TvOgeMW00TtOjxNndn0
# DATA eDTpw6nrP88l8HCYn2Knbos4y9mE2O41RkDW6WgU5tw4Uuap/rCsC6RJmfSfEv5qyz1etCCWFl0H9vG61y265nuBRMaPjJc6sb+8
# DATA dsCAqUoILhOoWfDUUjS0qLoalZQd540onbHuAqaml9BMk9ft3AUmNMtfvkVt8ud2R77Zd8ofkFM6VqsOKdoEqFdI0AU/UD9086Bb
# DATA 6KOpHCQG2QOG+X3Y9csUhGo0JPKYBECBCpRHcDi8YFJTiTlBdXFvt84UNneU1iXZluqlojjo64XHUSadB0N3ehkIjjFpOYZh6lhm
# DATA Oam7/kZiTK5hUTVW8TdLr6XGFV+BDfZBFpqMRwPxBqNnsADLZAefiXuhA8xp616UV3wE9XBfEoQrtUQ9uWbpWlA13u+S8VnwUdz3
# DATA 5Li7q8gkFTjw2iTSGZJf2wGcx2rT2wOtMiI0PO3eX0HFFbSbUmIqVyaMTqYFs/Qx+KkFJ6Da2Vcev4ej0aBmY8XJ3zzo3SmvgiYc
# DATA knBLzTZuFRJqiHg3E9U8fdYkNw6QZ/Ix/lHjbWTb8lRosrbmuR/wa3+fT6QLTT0YM+BCRlycW7IGdhKJoQjQ+NNgdSrqyntDtvWH
# DATA vhjoSTPE+4OThTKAkXMW/kRIwrK03Tg7GaRh/2oVFVDax8b0BR4GNkLTuMlR1i+RBTlnKzwcIuMIrLU4nVpvkKOLSqiyV9o0V3lf
# DATA R3eU9kkOvFI9QGs6yaj2b2Qq8rs/JJBQ+xE7qwGnmOSnncHAvmVqJZ6RXtiTqabemJx8Z2MKz7Or0pwBzwjykBpnQnUKya1TqYKv
# DATA tBbXUP+fcN/6FVrIX/+V2Hl+4dyr9J1Jt4W3MtLbQSlU5bnYCmic5xsWxsH/jfEpMdPsiPpkEI10nXJVmU+0Ch41pkhuleRCtHsw
# DATA mvWOBh2CaUyfdvFcZwv6yPyc0YtImYkAORr16rdkC/tZsvdgt2RQsP9Hk57WRItJZwGrkdHAq5228JSYL/SMIOR8Mc07ZJhAQb/X
# DATA GcCXbzYDP2IHC1Th/hleuvFW7o9feY/oLrl2A+zzLrx7qNzMdT+zuL2MB4mjX3CAi40Pr/9fiLr6q6rRfRGqpH/6+i/9UZPKns6+
# DATA daLxZ03TCb20/MO/2Ebm6BEn1Lp584bwtBeTzlm0EZv4sHBp/57T1CYXlta+bZqbtxZkzjQzTy8wEOelOwFsdumM+9QCCi9mtupm
# DATA TOdkSLoxf/n+K5sSXv9Nsv5os+4sFsJOCA7FT5PPoObAdcEgT4jrgixgcdyZsPZ0jrVWnDVillcixI48EzGWYa1sMaSarFJWzleK
# DATA lvIZql9eidtWaSOBG2pCAwtszEYgMwNokm8YyyejAU5GTVusHKOUGT0zLcGrMqapBaze2oMwOpVLnq+8MZ1ZE2BX+nhCQOH7KYx9
# DATA f/XgYn0JWrNnGdfqPg8zrEtWku12eDykZOZ6TcJkusy4Yk6qBmgRN14gd1r2wy8OnMmo7pTmKfPP4H8yeC9xpWyl5baRvPoHoqp/
# DATA RT4mP0Xz4C+oOAfLsVlcWRURL/Ar+pSfC1f6qTz8lQbQ4Snx5Cl4SPpKfMnLlKpZMEJYS8+GK5Bozuvw5FigXThF/y/F1v25PTXs
# DATA gUVoOcYlka2gFik67HSfzcaW/wI/YBcKOXHLDkzinIy+/L0kjla5odEjy04ibVSgdGsiCZ39HAmmVWkFiIo1bfElhamDJ/BfdHLk
# DATA 7d80cnVJmvVzSvKFopL+yZehJlxf4cf4GAFWm/AHS+6EiccDkW7xj+zcQnCtkH5d9hUVsexUCAxK3jb82ufq1dzac6RwhJ4s4Jus
# DATA 2Db2QrjPOy1bwoXyup1TRf8oNoYrLa9uL/iLrmb48kOZw9QzC4R1Whdkt2pelvzoCNgRahpb4nriUNArcSooySZC/kqjfKk77bAw
# DATA tTPTaKo72+lDAStY2hZXxQJb0CthoaN52hYoK+ZmUqtX3YXvYTHW/nu2mX1BuRCdRVTTpacyE8xoqVyFFIRtqrQrL7AM7cFltu9W
# DATA Q97yaOYJgFyvSOOlGnuzwTSqRD1pW4fpaJIXxzUVdKp7X/flmXqFVcBfKx3SzS5VbaZJLfdiraY7XiWNDje/7nbktYUqRKDCi/fQ
# DATA fIlWVYZ37g8bRT6VfAC1VDJJsDbPBb4gmz6iT9DHzXj2d3rJJ4ifpZln9qESjtmHv9FJAdHPhR1jUt2cw0KD9Nu0R1aedyYrg/6h
# DATA QYBdAaaaLu6q/H/ry5VmmAzd+hP2RP0Zh4foOHXtc+prLOCSDpLGf7FvbyxY/IJi222Z5QvlhAT//Q82YBTNsdLPvUxRGYNE5rBP
# DATA 6RtSSc3HHMmcSTjt3XyCCQKhjMx/s3RqiBV2em3MfK6EcAtYDZXJg/4P8l5bb5d92QTVC1pth/UGw6yFNoCV5m9FUV3ZkM6Yg/2y
# DATA emAPN7Kdzqu7FNneVWNEJBZrbx5YWRjRf9iaKKficEL10N3zUrKbgXa5iOB455UmDfiEPNDIDTTZxlNb7yCZVx0E4X+nkj/S5dK8
# DATA 3OcKCe9DFlBdqIgd2CWlCrgHOAFmC/qC/xffx4JiIf6SVIFfocumugL8qtJpXI70bfaw+K1gX/6EJXr2CyyZaye51oszcwrm0e99
# DATA TUUPolXsX2dgEccSoOct87ZTW/l0RGbWgVWPr5Gss+dkVGIuIbOVBW1qOA0lldIbez/dlR64W9yxlDykwRpgfWur389RXcrp5Sv3
# DATA uyh99IfSbBb4QTFuHvWSz8KFYm+0KzApk3/i7BW8/SELEB/S+Pby8Y+clZN+2d5b0GPruEguOS2cwZSGb8vtESJAU+F1ijMgAdqN
# DATA abHr8iWRXi/vPcINSt8hH/BKsPUKNpYrhGLp/TkWwXpiSS39owsLcCWrtmO7VQk0jOeApcCW/1dWJXv3dwKtpNjJUCvw1SKs+0tB
# DATA 03VhbVjX93OK80MM9N8a/XJk5LEB+2+UEECfO6Z8LCmWWrOC3t7g2pSB0JIwvRdUT3A/8YLsQkfbi9hdqWkPx720e29uhCUpXrY0
# DATA /WXuJepg2oJTjZ1QG2hhnXNTsS5UlokffZJ0/Gug0DU3mFp82Vx7iqUeyFyQaaeZwHK5yJbQt2m55lfrFC6hUnBc/uwWXc9EvRJO
# DATA ZpzAzUh9qyQYdYWj5VKAT6QFcgaWzXMHTJIFa6on2ubTnnbHEg14gRjI/xxDEgXKtIXt+h6hP/UuBbeRzEjUm5Ci13+v4xrQuOAU
# DATA 19rLL4iV2QpLpcX03VQlOxApTr8k4erP3QApo/nRti/aydXmFvxCldjdePDh7t7G+oP2x3t7j3bbj7Z39haRAo+01SV5WVXXuVH8
# DATA /lIQzi21r7aY/pp4908VaSaSTpUku2pkwAz8MCkXaE0mHm1Amvs3rPlSoQ2xvWWM/ouq1gwBcGmvtGKFJcw9WHVWlZo+pItrZaQL
# DATA vv+Zbsj2lWd/tF4o4ZKvS1y/w+YMiwdyHfuOFQQJuWNQcHxTX6Yf7mxv7bU3tu63728/XN/cwiumbT2yRv5ofWvjgSmm3hihF+0b
# DATA nCjdis+Ch94ksqsqBllhXt1qC5GXkh5b8Fi1GnRoTBGLi08bqZdXWouabtw5Axn+8QftR48/eLB5T02FaojCA8LgIxcqscoJd3/I
# DATA 3lp6XvZdVScpeIakiCWB/7TzPF+OQL9pP94lDY4V2auRjWPZxKL7RgqqVHM2W2sxnoLNC1u25dizXbe0JXkholnJxYMhaLrERDWp
# DATA JqlLLoJnhKpEmwICPq5Fmqtb5MfpWXgLcK4JpXeBCwuvqsHR6TDvOQ3GnBntm4j7RT2+CbO6o58+yKxtNifG+dIEIna8D5YuQQO+
# DATA yUP4MkIrmhWU4txdatlmAYF6qFCWShc+Xhpd4kvONq0dG/gMWq4Vf91cevM25i/U18E3XAFAt1/WSXF4FFPnwT5ZVOlXRluJv4/5
# DATA ZUqppeD6r4glO5erHlCMgAQjWIHp97WHhkWKPXxPZlBWbILUea6zc8L+67Utiq89H8pOKIst+guuh+3qrcQ2n7ICXF8guQx2kHz6
# DATA qoWizmw6Sv3AgDe3MNr1lvoo2slcZFimoLZJe36KVLEa2yL+iqT1LXXCkoZbqseXdn0LXBu/cFPm/eJ2SR4GHTbnXZ5S406gditJ
# DATA qS36r2XpazmGE2AE4nTL/5BsixbAlm8PDPGs8wlmfweaKpu8VXPonX0YsjnbVpOHymZ2rX1VtNK6hDmWUllDSDLjr+CcqlLXMLua
# DATA R5z4UQxxYQ9hF95TVbaCRsizmdQ2Lemo5ylGTVePwQ5cJ+pWNilEDf2JiZHqzKtQ9ZEdEK5dk089skUzYTut2YEJtRQzL3aP0bA6
# DATA zk/wTI0n/edA4OhnVupBH7HiwV+OS/bCvm2+8x073LTLYFNi+CT8SQjZoSuSgE/9uyruU5dkG37HaPJKxAEpRypFgnuYnknbpfw6
# DATA 42As8mn2lJQc7tvWQ3IvpoIhWfHJJWWEeRVdTlwom73YPbNMELCX8cCE7ksvq4MdzJf+dXSBsV5pLdD/SEQ6t2p8SPmBq16WVj2c
# DATA lUig+jPSTnjeLlYT6ke2FM8REJe5uWJX6lZ9upzYPVeBqQzqMeF8/mJUiu7fSh4QdgSDps4KSWzPmEFpkYxnhzCi5PHOg4SR+Thf
# DATA j0BAMBISzPAkL4rGYjofDu3BRJKTfMB5YIZCAmTzskdgaXyrfDYHmKo0y0aZKUOq9XC0h70x8BabPto7QtVFllRloth4uLX+6fp3
# DATA N9qsfYKpY//lmFaHlkU1kjnYO0AZFhxR2VaXERFckf77ws5s8mW1P1tY6MCzAC10pCLV4KU0NqVNF1NJzaFPUf18wsg3eJtdEFcs
# DATA BiqmWZ6utARfLEpg9Uch/YnTcvPBQcivvdqIkaC7nwZ4kFhA07FvYfYOioE1MbsFwZgc5/2JiawWoZihOl5MBRIHOPeZ0AETvK3r
# DATA QcseuxmjxU0/XtZYu054IuWB5ujELDbPaqinE6AJJnTXc9qzk7Nx3K0Xn2wH29txynNDczntg8RfOX3Rg0zpKiJ4d/i3EykYK6aR
# DATA wTiJhKBy54XsDzX9DijlAqsqvNMeK7mnq9XkaAetlOOMrHDmNqckxNrfZT54QjzS1zdkKxulDlNnkT9uDSVJVulvLB1d5iLsiOWY
# DATA BG+aEMEZDpNyxfuoByAaSd8izvYCnmq8hcvbg1g2qyJGlmXDBbHh6Hc+1lHb3XwZDukktwO8e/m40D8OZ/1BT+Li4XpBahX0gKgA
# DATA PbpW20+XewJFKdPEXr9cJbnbkQ70GqfdchF7vQkKuG3ZbEWlN2bind5ZVUC2Sugt3tzKob5GqvVmiIFqIOsb0I3aPmLH5y/y7mza
# DATA ORxQXP1mGoWPRxdDxg+gnaVbaoxh52WUSFqtA+n9l8esDScChZ1BKoHphiiAoU7w+KPZtHVjdVUUyJwOw+rgrv5zw817cRGnJNst
# DATA hZ2S7OjX5NWv2Ji5rCLTXv846vVmYme/VLBDjE0t/nT/RGoW9Lz7NRxEwsany5zQJZD2kGzZYNASvVEO7sg0iWMrDviWjEdikPM8
# DATA Y515bxmr5fuyhF5kUXxdqU9lqTdhA+sofLifRXZTJNrA4LYuzCQXtGDYjM+KQ5eAEvLPf3M2eDnWNjnhLQ5sxiZEqWsTsanCoEdp
# DATA sWgcPqf4gEfEAXkOBLF8t6LhPSi1UtHgKVdpeCNQ/jZXVdxQqpBKM0f7YiHhuJAvwYVBe6sbozlXEMHJkmEIkJHB9y0i6Chcb2M2
# DATA JC+9k36B16b26JlXXehG5QoPXE3dQsMSACyvEwYYq676d8KwzZxzKoJsbR0c210wM1jXpqtzJRA3fMuc75Z7oiPiEfsMsDgkZB92
# DATA YZuUtIsTlqBVGjGyozlNWjEvzklTHpol7E3aY6+yTCvb5tGBqBDgyFMUSU6n0G3ChiiXAVgqT0F7eJaf2cDPF6TFBk3YinfT87gI
# DATA ZIPEUCq1vAqd+CW5GCHX+feOav7rP63mIh/AyckBtWHrXHQ5KVCtylQNXGn5ZGFRz/YgBYkDbU6hqz+ZB27eSOw87Mq7S3zFMPmE
# DATA 9lV1zCKXPjCO7HUR2uKCbVMXxNpG+kC2IXmE1E+4JgaGBips2+NOX7HIwPpCbM48rDNEGhd2IJ/mWRA8fQ9LdCavT0kKs/JlNznL
# DATA RKbiDEp+GIpEKw6Tfd8iAXK6d/1vsG9MLYtkNBV7/1Q0zC/VlDe9Fagn9hxIQBFxeOtx1rCiN+ALmFO7JCID2yXOg5vE4oddZXnl
# DATA u7tGtYvMsrNZrUb0vT/KFFWvSKaqaynP5CNxGEJWcu1R6IxX1IU6TgBCsSkq/olYpIQ/6loEd45rCsKpszlTY+QvNuzZclfdNfBf
# DATA tKo3q0NLo249gdbG9RV3xM0DgTC1xcHypn2KFivJ1XtyZjDiikHwK5SD+f8DXyXI4vYkH+RAeD1mFRuc0rooI6Qjw7uAXE2X0Ue7
# DATA m/kgXudRUEXRfuojGpKZZhkUoug4Y2gipUCW7EFsfejAirifafN7OTYi1+SPVCu8vIn1y0Wr5RxwpEC3+1lisSybG10LeU7Ij0tM
# DATA lfvpm02WquutTdf8c1YlbpeBKC6ojYzIFzryo6U8mJvR27IAMGKkGd2A1Z3YUb9REioyIpD+l6qz/7AT9WKaY6UfXsmn3RUqtWIi
# DATA RqhMp9cZTwXy0oslid8PF9Q2lKZnc5ShOkebZNmgHzWLPdnB/Fp2Eukqe1vzyOoFV9mAxaapA+UduYEG6x1qgtJsHsSE0hUFAW+L
# DATA s41FdUsBQzNSkZb2fJIblYtiIo/lVb+g5iqoqT3onI1mFLPlcPKQ1yx4IAN+U8raoxcSXJalxZZCxPIP4PsN+hNIsXVldVSV7k1W
# DATA Z1XStHyhtEpviLKn0/mVYdqYo9eM4tR6CxKD6PSQbzQyTgCelS3kUvR2cKlIL+j1DO4mD9WlZBHHTPY1rAuYz8PO2L6DzIMBzXRy
# DATA Q851TYp9JifNRfRBcl3Uy3bg+UTG9EWOHrUZbukOCJpEjU1n7AtfVqH8NizuimZxKpI/2hUnNYlXp8pbFR8jL6mVTcgJqnG5Azyo
# DATA pSudcX8F8b5XGI02ZVs4tsH7YkXhZo0R5YT92q38wQ0ydrX5bc17R3zvY5jxAbx7qbCte3mnJ6DsNLUnI5iI0bDfraHCfO06IxSd
# DATA HiMYeVDgjv68WZ7xnfNdUpc4oR95aSnLz7uU+hLYFcxcLMG6FZ3pr4wrvGn/hhJh21q1wNkAJjj+0eGod+YCUKuekiashvloJS0t
# DATA zlY55LmXLgDrtTAxIm9576nW8PBWld43JWXX9osHIzg+6+hghIadOsUFV0Cks+7FqGlI24ZKMrJs/VQnkmLnYZUO98eYYve3DO6C
# DATA Idy/o5jJX6AmLiLYe2sgPMjOi91AO1yVmohB8hkQBETfSR4mXiPXKmCMUCrBNFppkTx+vHm/4cuFkn2Y/K2ADnH7XQn9ubl6M6si
# DATA C4tvvviga9u7NMy6NeV1dypgGHYibGMTLkwoCx3JYpDn49p1YZRx1SkHa0o862+9kHyO3FfKUlnNH736J/j77199JaZQhFpllJ5Y
# DATA JugwaPbXOhmLyj/BZss3MH9eseSc+fr1/90gDvzi9V9j6K+fLgZHl0Z0tCGnK5e7tDX2GxO8+sUYYTFqncnTwiS5w19IXyXleUvp
# DATA qFNP9UyfNdgeRX86Ol96glpJExIUqVj1Mo10XFdfXYWeNsfawxtkwSrQ8LPMzNwyWxtrmFUNzxyhS+p0P5OCOCiUor8b65OnM9w+
# DATA j+hNzZJvW+12b9RttzPrywZ6Bnbkk1qqe5aig8MI/T5a+8oypA1DKlODbb1XpntrNJRj+mikAeFiDcJNEfEe6wQ23nrEaTaB04MY
# DATA 17PNi/FvjaTidNdJi1mPCbXVXQIJbFlLnabeRWNnqivHy+HyCffM1F0GKr1AXeSbkt0uKyOIzFKsqja4q6uLbIoJbWnPpHwBn8JS
# DATA ePY7Fer1NF/uk3huIHlxt6aeYUGsBk7uwWg3UKg0QQ+4+8kjl8rSP1i6qGUOxRiOXPzNmnfQkOSqbYz8kElGJUS9NJkzGXamxwWd
# DATA J2iqCOi8tJdY+zThRiqIneqkjQnaR39YySNAn/Ad0x2D/OZFkB9y9ZRfJkpMHmi0Efs3hzjTbxvMO0wqQEmwvbnPykkdh6Ep8mGT
# DATA DJuUWOTDzsrAKq2j7nA6cFiYYxP26G1pJm7SGJELGCelq6XAsaErmSTlvrezsb6nUnDv3P90x0/HXedkYKYZvhsUjaMeNWDnhU5P
# DATA U7oaYAuuAESjaRzhixr+py5PHmzf+6S98ZkrdrrcMhIOyruEJPze7GRc2IR/7qZRKop6kg8L9MTuFN1+vyX+lGiOGk5b1zNkQLCw
# DATA bXKda7dpv7bbuN/a7dT4oRb9p8PZCS04/tkZNHY3P9rb2HlYT8zvjx8/sr20+Dn/U+MKdBbKa2245pNrX39aU5cTR9BhjmjLJTVb
# DATA HNUy6if5GYuiEamcxa/dM6DCJxsv+lPLXutBAeZcmcahuScO7LTPpSVPjMtU2NyrfzCiqr6MaLk1cJmIuu/NcdkjYCobCEVgYTCM
# DATA 8nevviSUyT/6w/8u+L+TzuQHh0A3xmdfXxur8L9bN2/Sv/A/798bN26+d0s9k+fvvXfr1h8lq9/EBMzQXRia/J90/b91ZWVWTFYO
# DATA +8OVfPg8GZ8BHx3eWLp69epO3unBeaftAXd0hAUimA9y5qabe5FMjyej2dPjWAAVlG9ALUvC45Qcr36jXQmpDFKs3lQ9has73Z/l
# DATA J1zjjuHCrX4iF1B/j4olcjbBixgUUawUJW1VZKIbAyqr/sQ21d/2dd575vTV1dTpp7N+j/sgBFP1gS6WQOXhtgyMpTuAASXansq3
# DATA X3211NcdGLTcw3UacDGEgNRwMsbESv0evLBzHrHrCQkAEmJknNWXbPfO6nzmFFcLfKiY9vrDRr/oTKdntdBBzh1B+pCdQBMruAmq
# DATA nfTRRZ1l6dGQ0rt1GK/8RH3fTFxJWLokS9+Qf2s8bOJRPHLmNP3heDZVL/X0bo12claR+2pVVKyod6JdlaFxLAq/aUvxGt5X6KYG
# DATA UssYzR0oRJ4UT2H64TjAlq9jckdoY+78YMO6fvgDTdd57zYeHDouRxxqRPotDO8yg1kf900P2+3+sD9tt6VnrJwdPYONkDqoLUbZ
# DATA zNdlHWuHfXWcuyW/u3KQfMlabw2icK7VaiY4D21vbsp7N+E9Z4XnP1VW+KjHoDdHj+FZx8wByZuj2dQ6AzDfum5VcxofT6ulIC7I
# DATA bGF6rwe6dv29xir8vzUcLGUQxzL4o9lcS88X6fFOfjKaCq0r1I2eoxN4aTsJpybf3f04mc6GODI8DFgitcOLBkcNWkv6ixaUV1Bn
# DATA dV9BuZ1euF/JPiTXt8+WPxxNTjuTXt5bfjQZobdhYpbTfgt/4TszA+c8dyapywITJOkCzt0OLWTssA4oitvm/NnHTkNUkLoEFefi
# DATA CYzpH5XULs7nTpQYJYyy5gUdNMcU7mmFba6IH9O1a/Y8njtIw3ox3L0gZffTdU72+gOJkkcF4wc5XF8nRNPM535Oad/RlgwXpblI
# DATA 5aOaf6DF1xc/JrqI08JrYt2P6G3WkLJZfBz3OAn58p7AKbsT9WL59PSUcm4u61YZz9y0GM6sY6oHHpIDhcZtNcGIydoNC70FT+pH
# DATA G3tiTV3LFnCRhY0S7rAda/fg/KDVjrYOTmAL/6PJdkuTbwcOJbSB0JXX2td8tSaGoGxiN+cZxdxs965J6sZ1ZZCy7FJlZinEfpaK
# DATA suRu4n87z1rkEy8U4VRvMAcxXEQnT/MSDy9hy05yV+5JzH/4QkYi7UDGEkTUulNlJQxxWF10IL2/vJqRxt28/n49eXf1Ov7nBv7n
# DATA 5jkVUxv2TnI93rRtygEaoj7ISlc/iFqftzC0mZOjTn+Q95rEMRLlOWsGkdmBa5GFqEVtVPVkjzdvzGJVMXm/91mBT4Y5aWxlYm6j
# DATA 2RAdJk6gaDd5tL27h7uCXA39iD7sHNzuTsYcX2SMMWGu9hpF0h/BRp86CR3zYjbAQ9ybNtSNhXD5vKrrWACf/QBab8ym3Zgqq7Sy
# DATA fjHiBMdcWUPi/Gvp95D1vrO62lxd9aINuK7G9AdoiYjHbOnmpKyqlb9pRTss50u+6BSqRM0v3TB9zkx/pavQ6e9ZdsXh83wCcmiB
# DATA zsPFn846PZTpRtMOJ39FqJBOf8h2B+1TjDc/h8VLbleshS3oShy1oCbkLjOBWZ0NBgROX5uk++vL3+ss/2B1+f328sHLG/Ubt87h
# DATA Gy+it1Q+ZZG3N8qZWR/1pyS99wzOf8Lz4G3MSQ4fUqSRlfO5fdIZk4DCdyIUUNbv7W1+d4PMDHDzgrsTOg2l9zd31z94sHGf5LD+
# DATA Cdwn6fGDzYebe/w0fzFGWxI+3fjs0eYOPx0N28ecPcxUofN5mbkT9xWdPMP0bu6MDJ8NR6dDpRdIVE1LDMtxguiM0E6PEqfzootr
# DATA FnDjNhVgDLbVrO6VwM/a00nn6KjfVWXsZV1N7rS4Cfzj/dXV99bef//6uzffu7n6/vtr6tZCpagHkULzRrc5JJfXRHoBe3eGN9hC
# DATA LyI6Fz89I9ksMrI27t5pWxXjQaTDET9Ps8ZsPAZZ2OCDqfr0DWVru72zsQvUF9by/vrn+M+nGxuf4L8Pt7f2PsY/Pt9Y37EvK2UL
# DATA VUBrowk6aFPziekW+wx1JnjoCD3gIOgRcgFqyDbd6tGbft7W9Sg0f/osOcy7I4Qm0AXtYyDQ7Lzj9nEm99WWPDiwd6t5TB3Su9sY
# DATA KPzGt7faH28/uI/1nxWJOgO3yer3nI8r8rWeaLX1DQ5h0fNTQ0cMgWKLuqZRnJMVV9vGFflePhkBA+0MiwRjZOnACrCITSoaycaL
# DATA 486sIK/5bpfTrpzA74QbSOSAN5wLLm7muy2/UX3gYDbXfN8ZmWfaU4bCKPJxHo+qooXRhSqctrnZZT5nzv1JbZEr9h7x/M38JdtR
# DATA c8uTjpWafXPbwOgkR7PpjJZqiDa5IiGnW6NXsq/Xsa1qLHjY7Yo99LhALyVO2gQCTfIDWNzbIC9P4VrPXTzpnCXQ6pB5QWdACBBJ
# DATA MUaBX9GOzlNyRV1yWPFLw7aa4imttrhKca9p+zpeYI2cweeBX6Wcd8bQIHmsrDHXgdgtr11fvrG2d/1G89334f++FwBqpNLTB7ia
# DATA H2DMKLQnJNx5t6sIR1NPLHpMEAvbRPo47Ax2ka8TMBKKq5Q1E526asTvsyyA/EotMx76X+uRACkUlM40xrlY+9xrd6ZpIKbtq7fr
# DATA DCjtz531rZXLr08AKqYFeZba2YJmFjFtoXt8TUplyTKs6fMBhoPSrI2+zx4CxXGnNzrFcNHCGoap5iLke4yane5o0LTOgohcpHUV
# DATA eCLWPlvODOo7kLoouVBdBRxjEGbN9Jq9HOjnY1g41DvVrKEoTZ8Z4CP1hEraQ/WKF4Up6kJMqL4p1ifz6QezePcFpfCW0vuqFvb5
# DATA 41FmfuaQSJhltUZb982oIV2Vo5Wbz8ya24LqqXsa+BqSuWjm2Mdvk2wDt30ugb9uXF+kz49UX7U+1hFVbTFVonngTxJVJ7mkYnRJ
# DATA pxwlHiKeosBUECxVvGdboyTcwrZm184fZEn9DgxOuVbbyLKWE1Qb3ivikTUIu9NSpypMQPhzf3ntwN8nldeGtVv1Wzfx3gDNZYss
# DATA jB10zWpcpe/rJMUxmolwR7DOeJA/7XTPIp6yMoHh8qRUBe07ihSdHYbXt7rmbNq/jrJ1yU0MbTPDXt6T0XwruaeXJgGhCDbLlFSU
# DATA ymstyZ/DGE6Pc67/hDQ3xIE7iIiFLlEowciFnO6PTIn6+aBHUqZzZTMHJyQrLuUgaqpGa/hlPcbAyjjXgSaKgsfNvXJIkrxR88JW
# DATA BLXN0OcSpRr1lsDB/fs2TT5dWjXSdZR9r1MWmSs2h9L12kUCs52pGyan/3RI7OhlATPLO8FVbRROLtKCfVgIv0wfnigTJ6jSc3tD
# DATA IcczPYx+dEBES3XLBCEp8tPGRmudcd+5eisyCc+VVrdG2ieMMsRoCzIzrxyeLau9Q7EZDk1AkUwHjXWOcjSMGTOBjfpiTJ+2Q762
# DATA ktoKeQsfg4cCywJ7sM08hsdhJdc9xKOl4m0K0jOTvIj2HbLsYAputmXgXBoePTo6KnJLTb5aT9bYC8KtVKGNzZ2r73CNLaU55J+E
# DATA rvTHJNzpN1y9y9hIxo0jANErhhDdT+mXm6XReUGbm74IAyKwoFHhEEQP5rxYjKrS9IvzgcJkhcscGaJphW6zNlA97CQEZZjAvbs/
# DATA 6qVePCG6GAsW67705iCMTw1VThkDyPlmovJ+35+xsSQXUYybppDGgkDdsA86b6QXjJkP0Ze0FutHdpvnQt1d8EfmZ1KlEhRPTUvi
# DATA 9vkQhOJnPit0JgS7aVVzN1ZLmTpFuUCqYfMaGc5v1Xsl6F680g2qQu6gqPTO0TglOg1y6XfwxsW/aZlbVlgGL2VwTXVaZeM2uQ/n
# DATA DsWgIgokbjb0HPspSI99QmfT8Wxals+yzJ7M3jC6y6QNwDU4RFsy1HM4Qm8arC0tSVTuNA50bTR4rgx/uqyAazBmciHwfuTwrVC8
# DATA 6omPvNE/sr63B0WOxsOzmvUWeAHWny2iUoVxwQ0+QTvBGV5knAlQEXRFo3sMHapZRNbqmmynFvpK8Pj5SVt7O9iSr1XM4Uhof7fc
# DATA bRh1997j3b32+qPN9t72JxtbSFx3VOJW8oFi83CiEzIqFXHLqerh+s73Pljfaj/e3djZWn9I6helM+30QHiCGrRLj5WMUovx8eoe
# DATA re/ufrq9c9+uTn2CfbImRzsVyE/NMlBC0zyD+rJCRfWxEPWE+tO+0zV1a+dilSf+ijIBxrG3uSLmC3T1LyiI2CjAooyrL6LEMn+C
# DATA uB6GPe+nfU/SsC8juA2N/NNqKQdv/qJNFRrBh+vP5quB+XMub25UdF6wnp6d5dcwfRirKyaoe7e1ial/xHrbRf8HFspcnS2VhQgL
# DATA +0ZkVWyK2qiI5Bx3ztBQW7dVu671JTI58tDoO5XrtLqTwd0Cr2W+1ZdDRdzVZRnPelBXfbJk/4MATVpXZstfCoNOXVpUIV1ltjDv
# DATA tSgBTSVjoLGlv9c/OsoJ84xvBLep0RHMGfISkHg9bkw+9jp5vXSFjoXMfaomHx6qP+3YmmZ0uBZot7LjusNw4xCVv3c9QQeOUtdv
# DATA qo42lemyd8B9gQJDGPIO5ZNK5jmKuz1UukdlQxESzdOanpcyaBtG2rBlPhEp9x4njf6AJ7RRKUdr09+550qph3alIxEUmslLI2Sc
# DATA o3TY6Z3BQ7jBUoDpbP+qWpCrnO1ppiAmsLjS7XKuji6IJ/zpnM9QUQdse1pI89z97Dy1u0jKG/IKFLLBuUGgiqY2/JtEPponc13z
# DATA aNijSQ49eHo81XZzmyPCfZ2F50ayQ5aPxCyDG8XTm5y1QejxAzLS+7B68FxHBbJhnslgeHTcOH8dYXMGhBXHzE6d6T3btZiM+dNj
# DATA OCTYte/QTk/gA2RzZF84Q4W13617uEEH5ePFgDKrMyJ9oGJetMOowj4gpagsuHrA00i/TG4cgsmQdbcvakQM0AbKSZaETBzcVmbs
# DATA CFksp+sG9rGa1hqX2gikY/RSV+pu5UlQJcIDH1ZDkYNqhJa5ezPe2reSdeObhPYVkH8HI2C3omNKNDALe6CTIzGClgy7fcTEJtDw
# DATA 5BAE1N7gjO+AjWhDTnz2m09xfJrVtVdxL3ldxbzKj/I9GS9rszH2uY/7e5Lj+Rvrcz4dmfmIBvfjVtdWEJN+PRwTJ9lcvOuqanNm
# DATA KiuPuczNZ93qtg9sCNiKHjaRHcWvHayp2N4rYZJqAHLGD6LsUmThCHu0uHeEwYkyVFgcN1XKDXc/Xr/+7q3dxw93ya+F83xJGESj
# DATA OO7Ay9rYg3k9zl/0+k/xeJKaJyHmMeYkkfD7yTBlcxBJwKSPt25uTwejw1p6TUh/lrk8lClyT7iYTNNV2UJXD5DV2ZzRLqSfczHl
# DATA 1uaU4YdYwHAdfy3mMrrOhHTWbP66nVjTTXqlgpqewWO0vovoJXwKJD8+pqMeHao0Gop+qSj0MKaZ5CF0qE39UPDbkeIW2Yl+U9KK
# DATA e5VaqCXWHCzaAF1dlvHqooLbyXMOJq0D095agxt6rBGS0sLwcNv3S+kOTWXW67LugHiyzOBssbjuWE/OyExQGgUefqBuQstyE6r6
# DATA WkV1RwO6caetkZbcvQPio3dXVy35QQVnm8luJmv/7Uf/27voB8j3TW1TjNzpdN4WiaqdG906L+j0gncRKzKV3If/ze721n3Coi69
# DATA qjDBudyNQz/VRIZyWLBUSfIl6m3YS69hmbksAkDNgzSMMKdQRUvCoaDZrDyQdu1fQrypnyfkm4//fG/15ns33fjPtbW1m+/+If7z
# DATA 9xv/uX06TEZDEKanhOjUy5Ons86kl5C94nbyLM/HFOWEBwx4CEEqkF/KmfGBeg4HEotHI0Hphic5tqwQTnnCsAw6LhOO4nCkfvTH
# DATA koHvzSNDjwf5C/NjNu0P9K9pR8d6moQ3Oo40PxkjqVha2kMXw0TlPEQ9MWPf0WylSzvb23tKU8/IqbrcMsHoaWySbOn+xofrjx/s
# DATA tbc/3drYacuX6cpoPDUfpUuPtza9GgsiSj35t6yBhoLBypbubW/t7Ww/aD/a2UYkQbe22dHpip3urtHza8Qlmoywx7ubexuXraVg
# DATA gf3eg82Nrb1Ld2XQ55DAh+uftbGC9gef723solOkCZTRL/E5iNA0he29jc9oftN0//GwPz1Yum9Jc0bpT1tftFm0pkvreCVtDfPp
# DATA 6WjyDOWDhngE9TA9wETN89IH5JjVOgFZpk8GbCm3tC/JBg+WkGe24MKIefKWNl7k3V10O2zpMynnManaOCvUK6DdClZ2iV0qqZvI
# DATA qVog8yztbzIo7sHSpx3kdR+cRToGc6GWdOPDzc9wdvbNTGzhTFCs48ETzFw7wEwd6hEw00Nc0SdDWyhmvIgeT6IugSeoaKVq6dcf
# DATA PcKWvIbu0coWqdkg0qWjdP+l+fLc7Qvvh2Tv3qN4RyQeV4qx2cJ0yBj5rqHo5GbDoqgyBzKVnSPcbF38HckeEoKG1Eyq6HbG6MPa
# DATA ZpmbH1YkQ+XW6b92Mi51S5Ed6ES3aFdTTSMb/XHbKUn5vvrdqW13MiEleLPuvxjkBNuzmhB+Or3oF23aMN1OMXUfzyihKN2g/Nua
# DATA DVi4nkixroT8bj7CemD+hvnUdjVKHfMrCoXcVqYzCMLSojETKtEB9Iz0qQbK71hP1znpD8gVuD++RVGMaTNls79B7uyPU7vNIzgI
# DATA bJfvY99eEo0/T16+XEooAbbIlvibLkEoNaKa6ng0UnIniJSjCfpQLa+twj0ErbhntN/G09vwVb97MuZPc7gOLavor+/P4PEYbjxS
# DATA 5Pmt6kLn56pH+Js71O8f0d3/6mB0VVqEpy95Hs6TAvdF8pJGf27e9yajsV3fEccOl4xRva0eJdQG/4dERS0cJzClqa1NZoNcGeMs
# DATA gxIeonR4NOXYFw4/pg8YeC3HB7Qe6nS621jV1OClpMA/QuQvq7ZI3YqsD/3dvMNAD0ov1xmy9yql002gbq5OAfl0hgVfFDFe5Cjt
# DATA 5eQJEW6rJ4w3HOs4HUFJTI/KHZoyfbtTw1nu0n+P6L+pECqr/Sz8oqKspGbqwmXxtD/sjU5rGAIrf2tvwXWiRz09augleyN3ByN0
# DATA 4CdvQRjVvXwCoiERDJQjMZ48EXKZdCdwnc4ljTLPyxsvPxWNLiFni3yDPXC5fWBRFZi2rVEyOkW/PZal+2iWJraMGl3gE2x3Vpy9
# DATA AOLXR+Q3hBdrGEINEkZnQl6qf/KkuGbOP/x48hL1MjQJcIEFfoF6ncZDkCo3H2xubZQmHoxNTUGT7U16SjtDMAPnzpmoPawdFHOa
# DATA tCJpHo/hMk9HNuGUHzJRZGNBW7rCiGBaQnbUacEHI1Fphho22GfZpq+5qGWYfSBhXzyL4uvBAh1kKoiv2yLh3U6OBp2nhWLNt4Hg
# DATA PbEC4bleWOAc7xwzn5swn5h2x0mPrhT/2jTGFNSuKwsPMRMUCgbkszdnsVLcGum3KT7zPI0fn+hC2Y3CLF2uRZkj/HPt3RPugyI2
# DATA NhSriCjijIRwdNrVihy6q7yrbGljJz/i5O7kRWX5Tx316nR7G0065EOlbnKNk2d4exqjcrxFTbG3FEWlgkjUShu0F5djkLQeUt5R
# DATA zyDkYd0eQh62xmNm0U2/1W5PuoM8E04JHchryhg4WoKVGZw5J3BUsC+8JH/T33mmHCgmCR5NCZXEEBEUJRsa4YsIdqLkkG5d4t5n
# DATA lhWPlVVrphwj+pxnXkd1miL469a77954t2oDKEcEvp1YfofQQ3SLost+4/S4D4Q0hWduEDE8KM3RyoMOXOLUc942wWuJnfCKkNdc
# DATA 5GukY7UM/mnPYAxXCOQJbmg5/JpTnoIW/zhZHa1ev141P4+H6C2dPP7w08RaL1WvHZ3BDYWJ3k/yaUewSlQh7oZP/vFpY7e9ubuz
# DATA 8VFNfaX6SqOxH5YM2P8uHOMbjJOP+Nd93yWHW47WMlNGxjy8I3KiRn+62SnEmV6cAW04WLvu5XIsq6Om4sRcE7Ub9gLfFHBJzWs8
# DATA ISRzpvury+8fvFyrv3u+AtzqCVpbuK6skgLjjEtPCO99NjyR2WFbbhEjpAj3pc+5FznKXIJrVFRZ/GRs8vFOkko/Mz83TA2ONaM9
# DATA p5SnXGU3iq15+dcI2r/AV2RGN5Mex/ox1Vppig1nX7QtiWakVRcivgieudPBsHOVp/9rGEHpKOKOA96GkD35ltbcxnQXfafOB4pX
# DATA 5zqxlOKSPFBrUFE8Pxk9zx2wi8tyKEGWbRpiUKEXoe6TfzC5BFBUKz7KQoMl2uz5Hf66rvy/iXGPY/yavhprNm38D7iWRdg2UVCZ
# DATA Jv4sZEn/cjiwHqjDlTSv0OsJd6K2WtMqiv/fG5P23xH7uovc6wLsOz5J85iqZdgGFkd4OE6g5xOf49/jZp54imV56rD7R7QUYhyo
# DATA IZ/sLB+tL3/YaK4cvJMpxl8zDLT2nWbd/Mq+k/kc1V8V6uXcOQonp5Lj+jtJUQdqbH/twIMaQvrEIoT56EpLaAveuZmCnHTGDKPE
# DATA 1Vw/UAG3dXQsoi+807/4aA7zwQg92qcj6Mhoekwe8aQ4sb3wgebGDAlCaw3qIFzFtW9+hPw6jONabT/C2A6smSHxa5+SnWtmhxbI
# DATA 1ATep9MR8cLhWapZEfw3s4AQyXJjH9y5zJeGIbxIRuGmYJ3D3T1OKxGTKh7oa2O8etzOOPTOisuEPL5AOpknXYXVl0zVXOnDDa8m
# DATA K5t9w9bngqzhwSlpLl24R94co9ELZu78okRJ9Pz6DoLScV38CvHAgvAskkwWl5wXXEizGRfKo6O2uyduRWZZJLBB3hnOxu0xJfNk
# DATA kEflw+icXXync1LbqYo4rpEVSCalN2EFNBpiD2Kdz7SoYNpHiiFJj+irJk7z9PjcAt/Q6ZMJbePaBN2Ti5zTJ4nEUGSsuDmoiOkh
# DATA eLeWqa0x8Ji3zDOmSNwaTT9EJ4yIl3WApCEYQcTvH2x9UsN2NK+fQ6CDKRAhC2ZB9/PcRswgGUvHLJqZodOBerOJWUy7h7pXImyg
# DATA NTI4sU7XtbihwodqYWsUcGB3iSMQnEr03Hx377MsizfrV+HIUPc3d9w5jVfCodFeRbVAGnNqSijJOz8gKoUjW7OfinDlekRk2YXX
# DATA lTivvTixFZbjilPrnVXCO+WzypHnXoecAxsc8AgfiGc9oQYkp8n21oPP/awm5vfWB5iDxKFPFefGxxqtSoYyOYzpeuXw4jd0aomz
# DATA 4H+Go1pWLX+Xrrh1FJLozl90d0TgxBbbER6xswCLteRd4+hsB9pWor2xaLZw8/fsnagRa70eyELR1aJHbqZwW54eLX/bYFDK5uoe
# DATA 9we9iWwa2X+VnMWwZJuDhOKYdEGCNlUzBlpP7Z2Cjs+E2yc3WODfDpgO8g7KJ418I3hr4wJLIxliw2n/prLICmdW92Ai4WJw5ixr
# DATA EVlXPRjFUalnDTf5XTCJ9IU9i/yVXLWPRigjq4t5Icw70uYk15GW9NtZbFXCFw9AkPHBXklLIbhKJZYFhv+4iFFBc39jVnBSK7jd
# DATA IqNkLbbh0McvvuHkTDnElDwCVxgCJ1cRJWu3bnz7ponYx88Ccd+nZdi5cac/KSi9cBFDvLVg3gU3p65gUoYU1xZuS0HQ4SoW2IkW
# DATA LAZbeTlrOIWM+tpXxj1C1B0HkypAPdIwk7mbGJZdsUaHmIahTUNvoyNLi/50jriNoMPJsAlFZ5FdYY3C92GCR7IpyP7Pon8N/560
# DATA MYOV2a9kL9fPq5plQX8Aw4CdKM5TRbK8TF9zAkJBUzhlhH7UlDvbjw611YmGkYyDXWmgJTJnkr1NvmSJl46xwcqETS3uUP9IiYQ/
# DATA g82aOh5ZSkVBtahciAeZBhqadrrHbYGGtEZE6llc88vM7w5XJ7VXznC4d6RdcrbL4saWdJ8Bxg72DdDYav3W9fPU73b1tpNhq2+8
# DATA RX8LC87KlS6FrnK1K2zoT+EPaZX3BIlEGDCFhSn4DbrWKI7TUJrTOjuHxHENDlUTUe3xsK9DSIK4X7VU0gEVs9Nr2jowxq8vDUsu
# DATA 05VYpTCXNurMuSjrt+hZDd3hgVUVdvCU6gTrpBbvoOpQDfk8VU/H5AYh8eDP/eZ1gljaTz33/cNOcfxkKL47yXI+ezIkAB+HluJG
# DATA 5GpQRUcwpyifIIpo3k1SvVl1GRwXl0DNQBZJ4chjiU4sxu3iraal69t/t6ng95wNQeAhZJFAp3xRHsrnpmp4xbSMC+F/VSFUZBT9
# DATA F+JrO54Nu9MZR/J2jzuTopXe/uMf3rlby1KvNjSxTPNijK6J1CpUj3V4pbCVnPCgyWvcuamiy1SNigmSEQ1F7CT+qZduHLyTSoaX
# DATA 6OWw5H/0gbNs3xLIw39FWgyGfcHf/875vWj92OHRBGWuDqZuwgHdwcwTpNRQz3TFGT0XfEN5Vvg3zdJt4m0VOeiGxF1wp4mrIfM5
# DATA Tafg2jAoVuQlnRT525Bu7jadqhacKnlfF/LlxKCa5rTLwH7qu+uTn9lmSrS/pkjh7Oi0rTz1CWhD5wjW3eWn6Jrl98DvKVnk2ERP
# DATA lID/vth8ofzD+XIoyHEZf0tcs+oz/ruM110k4dw7OGLT0qLk/EllFX6gwnaOTSsPatjLcRatEfGV6bhPDnP49g69lc3VdBHraD6o
# DATA 2AHuQB4Uq3Tw03fQFml/Tu/sz7AIrTt9uu/U6KPBcflWcr1COa7HrG4vTo1ZvMI1tcAVzBDXmRlPtV+yx2o8mDwWZhzANNVMnJto
# DATA TsLsAR0uiPSSClkPNpNQcwemS5jzNnm8TtxucT/gOQVr6QzEpxOctQmtkuKLtDDBZZ5OjBLRbYmvM+6zJ0jz6xN+p0AHn4EYbyqP
# DATA Cbf61Dqlo9aKoFQoF/tAoLBgH83YCV8LE7pxBMAkhmPhnuuKwzizONQoYsYzNu3TaEOI4SqCvhaO/Wg1BSYji6JvBHQM/XmJ3lov
# DATA 3ZXOEIF14IbZZ+g2uqyrDqViO3lErgUqC4adeVj5R/CNwykegAfbgj+7hRCmpcJOFOeJu8Z3wtFYjDP29PfcJNTXlmsGrp6pcJ4l
# DATA 1cpngfOcOGNwVHP28jgYXDVuirMBqUIKtFv3klTWkYKoqQz0znO2sFopg7vGhvvoIMrGEEuHQ82ybCgkibeSLAUic4FwYx8hbPe2
# DATA 6dCIAWjSpWidtVilaeXxJ+5RIpi52133UbAR5Cxbh4i6ySf+gnTn9zZvpVvAXmKdJoz4BF+8iy7IJErRshT2Mj51LmWi2ObbaKsV
# DATA soEOE8ORt7089SJbYwvFdSyvQxV9dzJ6jsgCWvPLcCbWA/QI9S+9dhRtHZ1i1MV3zPBgLVfBaTEb6gH2FRlvljmKFxfL2PRVa2j6
# DATA 07x0U+i2cYtxn1uJHRoqicmkmG07DsQhmhIlDXmDrc1zEMyySlmLZlen7hBfb3EasXaUHo6SKfC7FZWkr9e3wAbTUIUVzpDEj3rr
# DATA 6IYyWyuphbu+gETF3RUcliPpKCib8l53zBuSsLkDH01NeFW3WokbNLuY0T+G7OQtnj9Cs3wmIjfLFkJ88paOw31ja6cIHJWvXDNl
# DATA 6kbPIX9p3Ij3yNrIdxdZHIdWhEvju1f5uksXKo03aNv0v5aWeKaV+ICkc6/4R+kF/ETm1hZuKXEEk51V7ont7lk14FYwCYtsSH9d
# DATA a4ETlnjZxHywylzFLrmFPae1yB7m2V6Zv5W1UYPHq4DDCp8jDTrDUm6k2FXd4kILsLIlFaPk5wazFPqBkC4NBU06Ji9tf8Urh5i5
# DATA JqNxn7R+iMnQQI0WARXV6KfCMGv07Lw26DEA4mdQq9RlO7/GXT4n+aBztuz4ay6jv2YDcTtT9sppuNB1tjtmIp3Q3sPznG3QK1H5
# DATA Vpb7+ki8vh+7L3/W+mOTaBF1RGkjJX4PP8gkN5YE6ePAOSimUCvzCjK1kfSv+oHeSxg1AwL9TXImGOOfpP/hElYWyAaHWWbzpoVW
# DATA AUYrVs0jWZaX/fF5A6MNl8Jcug5Jp+L15Obq+7fsIWuZ6SjVOBtPhhpb49GoEHyNAvUc0FCyfFSNr+H2yya0IbaAP2FA1W55GAPK
# DATA XQ5J/KQiPrT2nSaFiP5Qgu2zIIbfhOvAqp8nIQOA6k186c2bNySwNBFVdnJ10l3udqAKGK5X2zIUv+pQbjSVAm1+3pn0O7QatbnB
# DATA rbBNpKsyL+eJ258qnnWUdqdCdSjziljeOSdj5UhgpcLuU+LKttlLeIrUTVa2u3rpX4Id8pHCuqQSi4+0KXu5VieTncqP7DdpJiyy
# DATA OW6yrnKMf1cfJ6eHrZa3HE4mG7tZ9xD6k+CYOfpR3y06XzZ3po44FYXhrUUDg9mBKe5zJXSEQsm1oqcRBovuSCedCfJR9BFn+kHc
# DATA nviC3mNN3Fm+gqg4hknucqj+Ya5xVNMLXC+OQFzAJpk3VpnwuD+wDVXI6bAfkC9kcL73BpdjXkj4RJZjEM2q9ATfZ1ZCQ/wsKrj6
# DATA IgoCHSW+cFJmIj3OB2PHhOw4oRhbhuq9lC+7Utb4vWu7isKPPRl+DfhjSAywcLDLrlYjeEFnyLDAg4tWcAGML6e2LHZwZKlKpnnB
# DATA ezB3doE1jrZp+Rc50mipkLe09K892DZbSB2MujpYX+DTjrrD6YBN6vCyLU6gqn18lobOUrqoTvERuoPqMuITem9nY31PuYDu3P90
# DATA Z557KBowbikDhhuG4LlzmvZ/376crmPtRZ06ccoQmFfNnO0BSOvUOKIVtD1e+TnOV3vjM1P8DF234jgECG2A1kFn2uLqtTYHRKjg
# DATA h8L13VFPo0bZS0ROliO6SHyPOjhWPHPRpJb6GGKliYx3RakrqSjW48qY2Wv4oS13wVVDB6TwlAHF5/CnWszy1eJUY+ZO11q9jP+T
# DATA 8r6tcny6tEVtqcLyYOvZLL2nNuwtBa/86+tFnNMuoAwXg+bWyHb1CxXgoZhx2wRLPOsDsQ39Gx0cnHa9+vKOt35/jbNw0srOk+89
# DATA dTsRTc5+MLRRqPDXQ8Cdyn07yKIeBvRx3WRZWNx062/Wnu/aYOOo+34g1boR45Ad40/zNk/1BqrYI1UTWbkX3nASyyeyfDIjvShj
# DATA /f6uLJlvN6CxMAEzIaVeGHDrcuRZekLqpbK4ymEtZSjV7nRAlLlfKASyZRDoSLk4H2TVEs4s1Ls0vcxBtfVe6I7cQN3ms/ysqNkc
# DATA MsYxSsM6I8PsQPPDZbhXYbYSt3ETogQ9qM3T1dW9DkWTjJgkBJMTUqMtRXKHCJJ4SeIGOyVOgyCC1Y2+Rr8aG1vbG1t79UT/2tt4
# DATA +Gjvc/1g47PN3b2qbBzlpJIPgGcT5QUEcs8xytqthfHJNN64ykbjUlBB3kOwNxXXa7PwusahYB09MwBz8m1s0grch98D4hI0iaJ9
# DATA AMhAFw4HpabS6MDFA1wGkp+9V7YYPQelhoVhXj4/DSHVyqkTTXZEL3GidvZ93h/NinYk9iB6r7IhCkiPGy+lJ4d0iBKU4ewDQj2w
# DATA Gy+zTVlWLvlS+eJQ3c4rd0zKyynWjnF3woQllus57cnFPkqUcxJ/43QLlWKBXOl5Y/HparnAsM4Q3hBYEgkqWUOCW3k9iQblIEU8
# DATA CCwWVI0b4V8OabfAdrVQMEYUpPWSo5E587mHK2VHrhnIqLB/ynOTk1sYc2SALePH6DsbyNdP+LXFIXWcKvxY+Mjc08Zot3Ee2m33
# DATA SAXS3EsxvDa1QdA4TzQTG9XOPTtNt1fw2uzeprVtz11Bxz06LXt/M6JXeCo8W7+3F5T12C10EJywsEjJPDoblshVb3YyFotg5s8+
# DATA qyu1YvIyckRYMh+qA3hZcYpBhG338QjcQCB+ePvREj0CvYV7pdcWAoInbVAcXAwUS45DZea1hSW1aiu0BRZhd9GX5u1JUxtGIGLt
# DATA DVuKPuyr7mH4+0TlygdYKUjPW/AIFV50x5V8aiN6OQmeKJfTpbI80XsvYxDjKDtpjkik40HTvpPxg6RIgBpKl5MKbektM6UinRB6
# DATA SS+L7zR/hzwurVvO+foHKdgo+qc/tRrRaGMHFd1elkYrixCVXB6zv1mY/Wm18mO4l/qfYoameOH+kBT6wQdVDQTKqbKBOnFyKmcT
# DATA l40lbqIUSwrKu6WXIFRJkPTB6XNJBCmLNHNQs1CCbZZnGUp3RCTy0PEj/bL3jp2Nkq8Cdtwppww3ApUrkgSANRJNYsSqcEh+X7yN
# DATA a4M4OKGaXk909mGOflygMbzruUdITpYbKBKuIRVid2W3D46LOn9XqRScpy6arzJ6K2qjiNJGbe+GI5CXyOFhUED2hv5v7twJ/Nf+
# DATA 6oGX3MtxmCfZiFoixrOqKzQa7/iWUe3Iz5gCqnrHerTSQMhU3sviIMG+kQvx8o/6LzAKBnq8zItqob48H/V7BRliVsg4OwFeXSSd
# DATA 7mRUGIT4SdEovU1/Azdc1eyF79+X7hvOh2Xac6yDi5r3HHOeB+GCFZXhdNuGL0Hgipu8IjuJ2X3ce3SfMRRQotRoCrXYBhYGqBQ0
# DATA R6q4sZJgYK+5jelDR+ojw4SC86CBS0uZAPkUzDkecRJ4IaWHTyB1WmiLWlXiBmjVgD8SSz9A8TYOHRIFYSUZay5CWZWb56WTZ9mV
# DATA VRsurVnCgjYkdDkwr3fFdr2P6/G4pgp4vGh54yH6ZnfM6JYjKdbbaBYQfSmdV/4mCxLut7eJK/Np88H0V6FyEPOB9MrmpjxEZAFV
# DATA d8n556vL2z743nWeZWjPU75in5D4V3YT8hbZzmkT0GxdxQL5UiVF6r+E/I/k6IQ752vK/Tk3/+fa6vVbq+96+T9Xr7938w/5P7+J
# DATA //lJOdXvYnqx/JxdvKEX0Wydkr5c/5yeDC6Yt7OePJpN8kcI7lGSxjPvAoMuoqk7z/RjTJoMh/ve+t76g+2P2o/W9z5WzNvokI1V
# DATA M9Vnow3MvDMYPWU3PPS2UnWoZJPXJdOknXDy4frW5ocbu3smIyX6etIrtEI+WOent/gRhcWpHJW3bob5LDHTg1U7WS43tz7S38B7
# DATA 94X68NbNSOd0qfsbj2gavr20uwc9am+tPyRfyIbO1cIkfOnfbD/e2Vp/ECmwbOUPk8IkJkeqYs++nY17G5uP9nQBU9Nhp/tsNpZK
# DATA th/cb+/uPf4AAXfSO1d6I9pktIHu3sH/JoPO8Gnraj68evcOoosTQEmRT1tXCf8PnlKc1F0JA7izwj/vjNUTFKeNk+idlfHdOytU
# DATA PTr5b97f2Nrb/HBzY4cjSLqjk3EfeRThNinQJsJsuvne+ZPvwdb4eOOzSNkjAvy+dZPL7G1/srFVWurGdS618dnextbu5vbWLpku
# DATA GtgrCvroFgX9+33+p3hOudMb0xdTeUyiVtp4IeVP80M4qv0jYN/pOez+7qADd8pdmGy+gpnbmFaHFirKqB1ixPn4cHOx4apx4UTd
# DATA pXuT3n/86MHmPdyImDW8/cnG547qP44C5yLASd9xJhhushk1V1kaCAaHOzybBp4UgsIXxZb0IqAWAJtrW2hzKre6DWsVz5deT3by
# DATA 7owiBkrzpwfzuLn13fUHm/dpFuG2RJSVvlHTQyTOg0r0kAxMttDMSeyAAAQCqAi/1r5NCoD0yROKHKIXFR17vLW7/uFGe313d2OP
# DATA SHCaOcDNNqG302OhQB/Hb8ZrIANqXlFQjgp2QSM6I/bCuz4KEuIwxFDZ1pe/p4DZ9J/tBh30998lcLbOZBrFbMIXOAkvOWqj0UjP
# DATA OVhsMrVQtBpp9GOvG7XvNIHV/nA8Gf6wM3vxw+Fs8EOgF/tr0K0fDsZT+iODQk8ajWvZd6RXlO1vMxTyj6QXLs51piPZitnRUf8F
# DATA bN/THLNhyB3ZEKHsEisaAcRs90YkO1943znLKnvvbnL93RsLHIH72w/XN7diyYY0MaMaGxPMizum9YHV4sPe7w078FOd/U7R7ffh
# DATA t0xUGT7dRU6o6p59Rm0AOMl9y8NV8CEVYIKwJWzWdGvtXL2hXQKsztbil0df4WRjWUO6VT6HRppl2UUnPkqjUfkXgO46bkxvAc1d
# DATA bXK8yemaGrDTjkeTBfY14xWYbf0/Oro7TsdTEJamQDbxBZoLpyz+4rP+IUxlQboCVOC+uLm6Oodl0wTtfv7wwebWJ66TZRx8vRoo
# DATA fU5j9qKsb90D8Xp7x220NirYFxEv7gQIyLr88iajjmeVsPJVcPGLzNanO5vkalQyBDNvLWveLBfMggL33nw2qTNb23tt+HDjHvTj
# DATA 8wt3hIzsl8etX7iHUN/jB+s7dN0phZ5vsyWDKQp55VPbsQwRNu0xys7gcOujLYGM1+wjfpAFmW7NWY4rGtsnnWe5Afw3+QkIOO3d
# DATA d51umz/LjxVRNNNqQNaoURqr1ZQZcGwO3R7yuLETpVNKdpU2T4rBNuffnrvbpNQlhibWskS5ww59X+CYm9WmEy9ZY7mr8KZ91Gtx
# DATA i4Fu2Awk4pdclmZAGonkGtDHJzQ/VfSjUl2MZirOBWvHXbmTUum0VBl4ZXaFfQJkA/iJG8oPjuVhw5mQW97sKEYzQr85My3MXoLX
# DATA H2xurQMJwpcxe13bSvhAzWVW6gWQ3fLOSQReWMfrcYkFEzAohF+LeJlHbjCeeT4vtYJP10i/82Dz4eZemExBeluWTqFzNM0nc0cX
# DATA S7pAjtemz/3hqO4Nwf59gnEX7SEjENeoVf2V/sUf6Z/6mwrhisZ/7+P1rY827od5HEoCSh0S0/Q2sU7X7JislTBwRQsDTTda0bWg
# DATA Wma++IauPu5L1fSDibPavOF9JHZLw9SCJMburzU9OFKVmsG0gRdAqlzTnViQaiVViFJBaikmulYGwypFyyUlqbIMAhcRpniJTecu
# DATA HJsa0JxIavK3wv4qkttY7Wbzw2pK6PPF7Ilzt0doNbSPsDvf1psIO+VzFvDNKBeXNUEtm9LJ12LqvXHnDMsgt2L0L0vl7wSlBrr8
# DATA 6uxAi9zrmbJJnQ83d3c3tz4Kb/dOdwWDq6X67asaDRjIkwnDu7vALDp5tWoWtX74O2Bx1JCNwKDyPIueRQq4iO+c45FeEPqKPEX+
# DATA N4fLKU2AMyf34V8bgh2KTzoDykSLbexbSNAaKF6gfRDegyy2aKBiX82afC/nMs2fdwZpVoHPaqppHI56Z3Wq6t6IXjNiK4VHecUa
# DATA bgYZ4LZvYejI32QsMoo2dt9v20vHOZ7U8EPGguXP3kJfJh10QMGKte7LVnTH1dW7Z8Np50VUSw18GKbx4grrSB8jmjFSjHVOMwE/
# DATA cI7womfTFrxE6GKjAVZcoppkzT4lhKFTkU9FuLqCVpqie5yfdJQDdsHKX9pNWGhfvT/wA+7ct97BWmimlAg1Oi3EXLEvfTgoGQkW
# DATA tVCKHeU+viPdvmOrvGSXIgYjqJ/u1tCMixAT9tGbbHgic93vUQAXGvTYUV776BP0H0bF0vwHXCtsYx8rO3AVzsb4ZytZVVkqpn8Z
# DATA DWmsPaWu9dpEI5aXHEaeNlgNreGf1XPc7CedF/2T2UlZPgc7eYOXt0EmXGrSZjtVIeoxa3o610C2QShFd1Zv3FrNDrLsEsTGDiYW
# DATA YEGaPV6mKjRtiTbXmwBf31D7lGOf1UY1FvSL9JA+cIKdBz2Cj8Pt5sZAs7xihQAxeE40CIjtay6GoBohPGx0Qf7CpjA4b6galfFZ
# DATA w5fGzEZJn7xYXSUFt+qH7BL56RPvbA48zMUnSAEFvnzJ+v3zc6c7SrCnUVo2LzJgZ4vK9Fx1GwjPvY2Ptx/c39hpI9Lnxmd7Xk94
# DATA 5jDEo+bNq6sUTinVAvdCmbd4K+Kk3ly9GX8VpR4v087haDbVNnn6tWI1cN7oU56YnFwiZJsupOnc2fi3j+FyeR8k1Y82do346IDB
# DATA FLI7PYwA9IwboochqsRIXtYxnXr7uk/UfWTomV1p2yolJ1sTTJ14k26kC40GxW1YtwcPNtGIGBryNQU9YIJQaijyZH2VbvElkLCm
# DATA pmqKqLFPYAV/yM5tLuTdJljQg/N8YNRh5JPIzIjsl4EvBE5YUx0BI61bR6RObisKYJGrqSd/OhtNxdc206QhODQmPju3gP4q6JLg
# DATA 8NokVlEpScwie0VbU+eTDddlXQyCaq6YP89Oqiqs/v4SctzOxhbSBVuMi+0dXj7y49LzDnMBSzRV+mt+jPKf2KdlmW2ZytsmGkpB
# DATA alKEw5VpIuarT7a2P91iyqokK7fz1n4r9lX1B3rradPp2bBrK8IsXVcroutaTEfxjam/A80FKZJwSDGFQ1S/XaW0seNhWWQPlDYX
# DATA 0GZ/umMP1gk52fjs3oOvXc0tqh8MVSlRdovyl4dNFxL/1dFgVhy7GEZV28W1QHi6ZV8Vpdcu0EHLcjAt6DluH7Lba1ZQgPh95MMC
# DATA uFGbXC1akiMCKVob8W4kuVuRw47qwJIXrVpaRwLfTDOVgygLbrDSD/jgpN+VqbU7U7IL8PSNJh1KW04nwHIOtdwfadqXERMWPUwb
# DATA +J+bwEiOc0llJdtR11b3ZySiCq7Q4i1+lOeoHGXtFLuy+hdm+I3Hnse+FjJhUYxi0m07dAAOZTFtl5AGQ9ka9quABgjx5TZLjK0S
# DATA Wa/L6Z0gL6KGBGfC355pUyP4VZo0rY7J7MVVoHDS8B6pE8dKbCePgsMig+TV+Lg8ebW2g0zyLtwhLfD36WhK+jkOxkSkUMnoJg3B
# DATA rdBK2Sbvm+6NaoJR4mMiuVKgMR6Na5m34VVZN/zIYUmOvWYBMuasINdfemBK+R9/97VyQEn2zY2qROFWZzC5s/XLz+8iIwuHHk0i
# DATA vliqcS/luGwMnXHcc0FHRRYt8d0k9DBvlnqcxYW7vZ2N0DTqnykEeadhJys8Elqg+BDYXsWlyGIVT0QeD4/KQQbrP88VG1C/29NR
# DATA TYAuMXwL9l4tK5vAavcjWsw38coqswDFkUTMwGhFdTaN1ITg1vWos/Lv1VFW34vERbsAzdXxL8txTBawX5UYFy0kXC8AYpnpV7PS
# DATA 5fGSm9BQx3daTldKS/f6T/MCKbVExTSK4871d2/Vyuv/Ohwrohgyb+BsEfvfBRwwStb2LTplXHGXh3wg1IP+cERH0PGJsL+An1lz
# DATA rsfsIi4O5efQ5El1e175GTNc/fH8Ph5KSL3tXHIC912E9rtVNzVl8x2EZX2oxuZCyYXfZILM0WnMxujDVqOG539kZnaZdcYLfMcK
# DATA Lz1Ba1/z4i/mylPS0W/ck+dtjj5gPwRoZzhPOBzZA3C14r9qdqamqJqgVGy6gNODSMgeydaXOKVuE/Eoy+z+aX0NocK4ChvtxW5D
# DATA YDq+7TGAD09cd0yXtu9eGIOYuYomQuuEXknfWG8g3Y290/2uXdIq+qw/ZK2saLVIMUtqLWOzw9dwtwltd5ezo5rH1Dg99LHHCGfA
# DATA by4yxH3T8UWshf4nQdCP1jZSQZmIA5o191HEMMQFRLlr5j4YgraVOR9EbGalbdBqeOP9eOOzcKBUbqHAEI4Y2DOqT6PFFvmoP0yc
# DATA DodGtpiBLWKvp+oqO08lLmTUtHu+gNMiMpwc3XjHg9EZYpDFNJDmLdxldPSsIwFT6psJBcNGNvDy8zWVmcpVJNm6UK4i8HHaIPLj
# DATA RZaE0Sqea3COmf+oPtqy/PdFrYs41DQIeHmUTwgNUXxJStCf42zng8e7n4c+I86t3pZtbeSgKqE6oqOLzZCtjRhOIyk1JRb9pHje
# DATA nUyDt/yYwqRBZnFdv/nVA9gZHzzAPCVri2joAigq52qxSHYPmBfr99YHwWJVQ3RfZJEun0KkDX0hTO3aID/CKMj+0+Opy2iLs6KB
# DATA lBhozYmTgwgY7OxFmsXzjjMQVf9QtMAMc9C4d//BA0nAMCvyNsEdWJA5R7OhIIvoLSVVMIAjbJDO9DpsKwp1U53UX1UmQncaaHQm
# DATA T6lHqI2TvnXbhMmof6HzR3tsPZjzegbvD9xWEPsFI+9bTiWhfhTnnu6H+Edb6XrVW14TfE1/tSNKVNVizamABGNR6eMLTs1Yd6px
# DATA S9EbVew6Z1cvTWstkNo9a3ywaryoxtBHBTC0V0PJ736+q3HkiabpX9uPtrb3dh8/enResYZ8MOTw1Lrk7oqaP+Cj+okxoVBeAHaQ
# DATA RAVLMYXDgTPlaK/Ve7MTFXPR5T21sPUmphmO+2ZsoHplfW9ze4t1LbtWyuSFD1nkjMw9XKWnZ+4Jio5mfW/74ea9tjImA79tP95a
# DATA /+765gN0J7d9gr6R47bokQuOHS87K2boz+Do2RsGi1m/2yWGI30UvSrtYyZOwXLOwkrd0vZek0/WfPhTE9JadRzDVZ17jDR4VCmD
# DATA JlsWCZWxY7YUstjL7Sc2b8nM2UYB7zSKPemKcotu+OvUVuZy7xNNMhhLhRDxLPHSNXxqFxYmFBboQhRykE0NpjLVy5Uk5daKFP/W
# DATA Qile5xx6o9prWZWQLyU/R7Hfr7wQw4IqbbxH5P2CIdwfrN/75PEjAjatCknntDqBsB5XAYwQZBEtdUDu0POMnK+sbwNLdFQ1MOmc
# DATA qmt2yR3BuR0YnB7PbaTq5h+mALCSGJukHDovgHF+6uYgaTkbqDPpHqNdoFmmf5AC0Fcb6adCI/EWdAqmg1qFUBcMum9alyAoRoFK
# DATA QS71pqNUQ7jjynBKqiEy3GutHGLH6WrfvqiH6gg1ITRlB0ES3FpUOyCl56sHpGCWLa4h4BOb2pKM2VnmFDiXZA5j8LehXbjkcERL
# DATA Z5GMGXrDerQAowbs003krnMakk8SW4ySRyZmntQl5MtVqoZNWPzBU+GZ2IaY5oLDKyfoVpM7h93iIvVkOnqWgwg5GvTqyTA/FRDR
# DATA urAoG7lDrUOMtC2ZFAIlXefAbqtpR8yzWIRBHO7lz3FOrW/clwvdSnmOSR/2+e7exkNLBlTbw2kCNkvNQi9DFyCaIsutwYuml2oo
# DATA 2n911Y3sKVtJS40T39I6YCVa0qXBWmutiWgzWVN0tFlJz+qB8GUTs2aEkilK3KQtE37Oe7+ZvMlROs983yHFn9Q+Y2cZh4emp6en
# DATA HMKGmxDIVnynYgF4cbE4ZmGI3vzSvoC/5QiJvCRZZFBssHc7JoIY9GTaQJ7KT+FvPHDOFGKZ3bcwg16talHkbKd8uPEB/XFux2Dp
# DATA 3US8WbnxesiH15Lr82ZQf2Fb25W/nrNyNgwhO3dGgZ1YJjrqD/vFcRk9c/SgcoOwPGbzQ9z8vvRFO8dOLvQ0KOI4B1KJGGWwUlMt
# DATA QlGCpqPaR5eiEt/m3S+jyZzkBvxKdYTUJFBDJKRYshJyubqaGl//uFgHWpiV7tR6QzNU0bhW7UkVdZ71LBL5zDcil9HY0YuyyHWz
# DATA /4LMiUURTRgzbytxNd+HEzIkX7nSPWurJKV4aP5TLy5tAZQK6iXH8c3FbiZnLh0TqiUEq27RJy2JG3Ly9mTyBcx21FlPSCUcztCK
# DATA xUWzuOxuDfZAIdDbuyAmuYeX6Jg0vaBAH0f28yV8XIWDeqJ/8CJERP7obOHiLSDQU7HSSwQv8sK3CCmuW43GXXmAd4ZK2uipqRq3
# DATA qvMiN469nfWt3fV7eyZaSQGcxwzi5lJDUmnp7cm9OkhFrPpchG+4G3PpIsJo5FOL7RgR0XCWuVwvfzEGUZYiJK19ECTWdhZd4Nz5
# DATA 4onnRlXyhuvSXkQ9Mu8i0p1NSIfVeiMZSuxEzxV3wjYdvleX32b5M2WYxKxOWF77k1ByhPh0BtdQ1X19nzTn3aSwGdBmMfNOb2hm
# DATA WqoDc9X+PK+uqMtZJy2is1QliFTpkuzd4YgBF1ARSF09PfdastEK1lLiZOmBJ/2nFAzmHi330yXXKB6Oi2vJqjf9BW/75ow9zR05
# DATA Ti0vzjonrZKJiNpB9I1IRmrfhuJ9vEQ/jdjotlJP/APgi9LxY4L3DW+U8oG3q8vHbrZl5HpNXTWNRmRckm8jwqjVUx91r1QcDUz1
# DATA 3L6u0924F+ikRYHq4XmooEX16JGhMdO829ttzsRbS1Sh4bnIUCIDsEkgdXAxriK2mXvb393Y+RxDyj98sHlvL82q6JYe7vzjFQ4r
# DATA XMlwcdjWWUKy9GnXfaKMRvLxXGpZOeBvkjdKgSua4bi5g8u52ELosxHeND/tnooCM7JE5REVbYQpLerPrFT4sY11NL9+S6oHcl2z
# DATA LYT+Usil76XcQURppNhnbO8a/U6SPs2H+YS2JHyozomn99Geik0tsGnfxTnCyLm6JcMledrvDDjaWp1Wxw1HHpbHoWmXjHjU10Xi
# DATA nLXO4SKhzqqDbynWy1HTqBiLi4d3sflDMwiBDECXq1jg1lF/QkEmQ0y4JCV8fwll56ei5Tl8vUXxvzToijbABl4bw6arva8DBxkv
# DATA dIubWzR0KxY+8oYw2CGA8V22CTqRJVfY3VblLskWHGigzXMWHKUna36DwCjRb2myWFFVLCRssR45huayjjljJ6We+hUo43Rv6yHQ
# DATA XvamI4iFCy8SB1DlY4igbPnkecyX14XzUzoDn6m6tsWlkskQJWUWVmiF6AozwDczzFGf6s6hjo1lVDQgSPy8FdjHjCNiDXl77MBn
# DATA OPJMcy6bZUh2U8HnsG5QPlZHK50A0RydUHwIxZwrcADromabICtRPTB6HBWOUpWmTYej0SDiCq86YdRi+hF7AXDX9I07GhCgUUcW
# DATA 1kchHNDGrgapM2vmOOw4BjdzNowqJ+JiLpcxU3pR1bUJ/w601zArMcW1E4LO023iXKQ2/O1LBrpQlVRhE6bo+aRS9lW+Ve4ZFdiG
# DATA GG8Re2yJcs5NZMmyV/utsixS5v6vAqCe56L+WcRYpTulvvMvK9YkR6n3AiSDETYCiqHvXtFwLptc6N65ATMuTbAKWc8PbDJhFZFn
# DATA B+d+rIe9oS69gRbbRBdSO0b4QOyaERlFXIVaLjYv3nnW1kX2L0tZPEX4FpXDL50GykLf9g9cl7b6Yl/pSL8K4aHuf67fOOF/pR2o
# DATA 3Cqxez4+ExQnZzIuM9UVoFGM3D3qd9mNuN+DD/tH/XxCphzrp6BJqe7X5m8Sg92Jkik+saprtUI+nhlFZpEPlF6/tiC/9+gN839J
# DATA xdjgIdZkpAxvpllmy2KZ9JV649zcVY+i0FoXhteywScdjC3VjoWxZWL7n+UoQfi4PoH9P8JhK70AfBnWdxMSJVGYEsT97KKolNPO
# DATA BO48FACO/V5JArwMYWVcUEPql3bAhjeiT3RPfM9XA8F186Y7AIHwMLh1L2X012wUIAEsBMLLybuf5o3J08HosJZeS7PsvI7If61B
# DATA 5+Sw16FiTT8DXF3lcuEhxHS1PobKMBfFWOjOU+Eu5US4NvU2NrGuTSXbxgOjJeaxqWAFPTJYBvTpqOPmb4zzstbFYcv2zXBIqeP2
# DATA o2eoxPdnEeVd1PfHMVRoPc6ViI/IosHntjb8oo6ObceCaT0KskDa8pXQxV5qyZFR7kMkMJWbUFQci3jelYlnZZvPkb4iYzJyl5op
# DATA W+xSWIqUBDy8rHHBulYttk1rpfezKDR7+HW5H0Kk+MI3q482tjZ21i2D8td6ubrs/cPY+a0ecanMi6yQolbciN2ogphe0INCVUZh
# DATA OheKr0gXvfqg71HpTTNzLpVV5eIeUlWQPtqToP1oY+u+i65r7B0lUvJFVDuhaSOyYWl8C3pNSE0LjdPs7wgpFIM1C0LlNvmYqyLP
# DATA i+c54oxXF1YmQ+Tb6hn603KLamBvZA0XetRre+sS9eWXizM3Pt9Px0Qs2U34i+S+tldLjdm/Png9dtqbK2+aeK1FWZhsGmOJrHt9
# DATA 0N77zqGv5mv8/RuqDVyVgTeNztXDm7QSx2Wq0+FyZsi2UoGgpwPWRhpCEGGfu/lHQV6ckKvUU/q7sT55OsPJfkRvahasdCvdZAae
# DATA HM6GPWDjCZC/ziBBIqvYRUGEcTSbJjRvqPnCDAzY56KhEyFjzYho3u5IY7V0edlGZkPNZeuRViSUfcHSZmUZC4kFJqEDM6PVrJXf
# DATA 8ewtT9jtc7H+iASE7KXLE8bCxBQ2TnVrOEeX+Ey2zcIdVOR52dpEig8TBJt8R//glwVtmCyaXhxfN7DjwfnnAxwqBcjZgj6Tjgdu
# DATA O/TSyb5pHALgTYy9+GWUGKp+i5K80jInw+Z4WjOvMJY/nUFnisTanUQUo1NZ13tfbwXshbdPg3lyRE53AurObNVLJ0HeRJWpoZ1/
# DATA /jybOVtsvvzJke87Zgp7yWwIdzOcSdwyWPWsAKpaMieOzSQ6J8p4Qj+M8cLeAlWzMp704UhY0Mzc9CLYzFnAOlbnGboiyCFBB16m
# DATA VEKYCv2Nl/6wPyAX4z23hUgExRSu85OgQ2tA8vVx1eltUBlnUrpYCQL0ST1YittZnSowbQBeXAmfqN0mVVe7javRboufAnYN5Ntp
# DATA jXgOTNgf/f7+h9yJ9pHSUjbGZ2+7jVX4362bN+lf+J/z7/W1tRs3b7ynnvHztbX33nv3j5LVb2ICZohSAc3/0f+c//Mzxr28ymqu
# DATA q821+lUSWa42919e7feuNq+SgDgFOgNH7mr9KuXWgMev/u71j17/5asvX//5q1+8+tXrP3/949c/evXT5NWXyavfwV+/ff1n8Aye
# DATA vPoK/3r1xavfwseW4IRV/F/w+pevfgaFf1TyVT2Bf/8SWvjN67+BIq9+ja+gUSgKVf4KW4P/+xU8/fXrn0A3fgz//i18yDVC8d++
# DATA /mt4+fNXXzageVKFXW2+vKoyv0An7lzpjQhwglJ13H3yZHgH/0gGIKm1njy5mg/hP3fvHOed3t07J/m0Q3mVinyKL0kLR+/pDR5+
# DATA fPy8n58iABP8qTRx+Pi035set3ognXbzZfpRVzaH5QKExry1Zuo6nk7Hy8gnnuOn97iW5V3Mttafni0/Gg363TOvARHmlotJN3mS
# DATA Fvng6El6O+Ep9x9Ozwa596x/8tR5Qk55zdvJ6PD7sPzyagjMDwsfdop8GfpiPUL4l2UW18zTcHasTeD1fz153i9mJD1P88PR6FlC
# DATA SXZAWn56jHebY2BIx6NBryCWOj0GCbsD7DUpTlAA50sJ5slOUK8Oz4G9nSR5p0BDyHSEzLWR7E5nvTP6djTp9YcI8CSYtSAYomh+
# DATA gtCT1Gva6ncfoc4cxaQj9FNJfpj821k/nybPRwMQIe+scKE75Bk0yQc4jH6XRwbdPcLfK50C9kuxgs8bxfOn+I5kUyx7AtWvwMN3
# DATA XpwMqFW7Jlql4jjPp7H6cAka3aK44GdkUVSf8VIgWH9Q5PtYAi8I+eTunRUuCH/QScBjgkkKaYuQMgk/t0kF1Q6HZQBVUp+e9cd2
# DATA b76FbBAL7cILXB3ZB3dWOnzasFXr+0O8oDjDMUZErMZdFahj2HkOsk6/szzoHPK0PET5Cx73n3Zk82ELJfVtP88neI6pLqtUAfun
# DATA nxe63O64gwc4ked+cdyCuuwO7sfT0eQZrQ0VXYH+yKTigFnE7OGnan7uSEIpMxVjtCrhF0yZ1u7uHXdgCccoW+vQOdji8DfIfMMG
# DATA VL92984YiuUJfgvH4yw57jyHP0bPUUuM+QqP6QBgAkp6jatB4iru1FEjgW/h+k2OdyDRw2mb4hE7G81w6fBjpfBSRxdaHd+90+s/
# DATA N/1m0lD4O+NwNp16B8Zdig9AWFXNHOZwf0ZkX5lorxY0RI6GPTjVTn2LLNoK9BX3Oc92ZNrlAU/69bvbk2Tch47NxjBJQFqOZjAp
# DATA o9EAp/s6Tve9zqA7I8Pn0WBEt4i8w57kCVH7pDfpnCLFQQ9CnGFYL705kt4o56Xs5VPERYSbCMjAMzxb0HG0MBNEDkEmdUcg6vdR
# DATA mc6zfpH9p8e7ghvu7p0juBLgThy7Jwp2lz0VqD3m2wbWazJeQX1Q8K5ae6crJn0afrNOlP2POyfj2yj3P+90z7BDyf/3y+RC/edV
# DATA U71eQaKE50l4OTB90+wfuP0fuP08bs/b8hJM/i3z+Mux+Pkc/n8gBv+W+ftC7P1i3P0bYe68I+3ha4b+388JIoI/n3cCpR8VueKg
# DATA 64ptsloQWiTurvinPWSUazpmmKMjCbWEscO2IvWMLJFMQbc/IeZLikBvImh6SKRRLLggtdwg70woacAJMG3YWYM6MWAYRP8k7yWH
# DATA s/5giiNA+ljwkKGnjwv8hKQt1T81AmzBcPSukgcKXyBgcWA0HJw1ks2pkuG6mJ0cOT5OHLAt0lgb87gSBTo95DCkpqQu4qIsk1iA
# DATA Z70oCDEp2c3zZ8mfwl5BtzBlpDjOB2PSeWEnk87REa4SCiSdo3x6pkf4+Wg2MTxahgaSTpFMZkMtah6iW1U+aSQbktIIpxTHMRuj
# DATA tIJyptqFuMcLkmGgACZrGKGQBOShwDKdwdm03yXpBsaWT6boK/AUhtBBPw7lRId1dY/z7jNSnZKJiNSnTmf+24/+j0LGitpi8i8q
# DATA uqMx1EPypLVmjeQern9C9n3C1oCBneHIpS78Arv6HJvIT2CljlSlpLmFs97pAy0a5HWSAzFfCgrKPLdD03M4E1NabPgGSugZSSgE
# DATA QTbW+O790emQxTycSPZh68KOQd84r2u8T7lIgUI4dBVOOVK4bs4b/XhU8NKi9+KERPxneT42h7rT7aLsPxjhYeh26flTrKiPWIwI
# DATA 8USTCdwD6ykaydaIys1o1aB4PqElw7nUJworHWOHj3NFJP5/9t61yZHjvPP9KuWQZXaLAAZVuHdzhju8SVyTFJdDibEh8kUBKDRK
# DATA gxurgO6BxhNBSba1G3IcbfhEHEc4YtexEee8p2TRHlMiFbH+At1fwZ/kPP/nyczKKlwa3dPdc0uJZAOFqqy855NPZv5/VH3eR28T
# DATA zyUJFLTdXCjHFlS5uZqr1qpbZfSAjEUk8YQCM1kx4MlLriDfpRibDVApZESw768vHYyHgyxUQkmsT7D2Q0Sx4r2Bzkf2MKBIEoyL
# DATA EfUtqrrSe3BSjH+TKqWs/UtPc3YbbHaa4exoJt+YsX8ZW/8KTP280UT2/vcedqcPyHz5GUA5Xa6lZbryCA89JItnOhqVuxHNheNp
# DATA cpCOKejhI4T7cBwmVBsOqodYKTlK4Po5OA6TvXJ5Fs6iZP+wNx3RI3KJ7LL9Q/RfB35r9uCWX2k2PPkFYe0fYj87dfkn5ZMknB10
# DATA qQbeL1Pa+o/ChxJMPKEGEs8PQREoL7BJlWy9qDwdDChBB5UgiMaPwoMhwnnI9/RBHeFGUqbK37s/obZ7EMwePJJKUoons8W8JPvA
# DATA SngCY81DjqJ6l76zIn8f9uOUhuEl/cyvHoyiB4c0WhxNyrx18KAXAW59+FNqnfFgWVbtS1+m+SkZLRhXD+r12YPDmRgHB5QT1Gd6
# DATA fsXH30MpgQN/9sBLaUrT96z8W8lodB6TeT6nKb36sirNJOzHi1T9LF9KFAMpj/KJxKnZqB7SVCqlcGZTpnQfFrLxABMYlScV08R0
# DATA 7mRXHlrRpG5qksrOq5XqoIL6CVuo2DWeRv3bWLz+7OFKQjn5dgBSxVQQB1QyGFX6D6ezsEezwYNKo6FTo+aAVDkGZCCkZbIHY4xA
# DATA 6tH8Ra4UhWtSRQoXdYUp3rsYU7NY5q8+pKaNGnNQKxQq30V1X37WdZmK5pHEg/rrvZ/wFImHcWqVn+1bF1GU08/2V+owz6QP/Gr1
# DATA u7lK16RKt6F24fX7u7fjrOqi5lZaVsXVla2mE1GIf8m6KPFX0Q2oaR6qqPJnqcTl1U6Eml05HSb05aD6KBcc2eqfPdSRqz4yGWLl
# DATA gt+uUthU2eKfRQdsOdEw9YjnR6Z9HyVx//CIuqFKjVOWaybVqtxd4SSZZzZ1BhxMC6EU278dap1CHYDvQOX/cGsZ6dT5laChQ5UM
# DATA pHhFRzSKP7QDblWr5pGqV6nTI4+GfmkYlIa10kx14eX5dEaPD33p/eR1mF/BTJaASuBDY7wbz/aCSh2vLjUrjeOTUqOCL/vUo1fr
# DATA KqYqT/YPR2QJUZWA2xURkF+pS2CGR6lcqdYa9OjhOHyg0uA3e8NDFanulNrnmBJa40gHu0XOl+60VKOoBZzxiJrfPidqFJeggezM
# DATA v5vfXJM300s8lesUYq0YYP5JbhmPkME6ac1Wb/goHh+V0uMjU2uYuXZotVdVQcLFfPpI5sQl3q8gI7pqKgDT+UGVKnIJE6Y9POmV
# DATA vSb6dBMRGaTskM6tq8WBi93lNPbPT6JowjXZrzQKVdmvNky3YrJtXc19VGHvheRlS/KyLnkZrOalzrWgShVi7ThEc4l8grhfYOsB
# DATA /5GGF6ihlf8+YnfIublQbKeb3u6FMnIpr/5tmMCfFU2PA2OpHBaa5aMKvEEPIdPANw7iB1H/8Gdl9sFQug/RKMs+SvkQbA/KaWT0
# DATA hi7adAtIJ4csQ9BDhIInH1XIpJnqzrEsdMImyi7f69F/zN439L2L8SQ98AeJR/9u6t+4gXL4XoUsB3oNp5W7WG3WZEVab1BDkLsH
# DATA 8dEiiYwhmV3thewNtcKptIMka59IVaXNr1VTifPrQrvwvC9ttKIM/kLWNKpZtea719dp9TB3SPko7NyY7Eyl7nul+2vYseQXedQZ
# DATA 5u+irEPJPdyhLJNoRrPCvVqJ6jkVyl61RCVL3UYWo0eVXpj0H1ojizXqNHmoL9bCdJEMcFj8HPtiuzkq7/VmB5j9l3vDeNRfTSbf
# DATA UoH7vFQZL2hS+tA2EPgKBYTf7crTkTw8wfZ+2xrorG1T683nBnWydfq3Rv82YVoVyonrZ64A2GeXby4bDHUzwCCQQm8oaT6YzIeS
# DATA J3vBZN/TadlUEsGq1faoYvymxbpO3QAlC52EucVT1oBkoBn4MbRi1McHhAhfpTXItdpo23zVswe/VhXXKT3xfJc6SpmpehzdveRa
# DATA CeNzHlXgWzDWXnCd9RJv4sWcVRNRjy0VMd8u0AKDtS2Qw5JNhQ9znZWYe3Y/76k6t6UOqJTx+FFfN6O02kJNuqOTIR/LRG91QJMy
# DATA 7kV1jA4oKfOlSSOPhBXZ/p6zsSsNbTWr5hdIt6J9kWss7bqduuoh7irzAo56S+bHHMUPdzA3CnMU6jlo3hT3ood2lhTnY7o56uYh
# DATA 425FCoWml0eWEWWiXt1hmJBnvRDTDZoP7lBJcnXDM98CfINNt9og7DEl31971d0MtHwsvZk1MKufUhrcJ0cPC34DaiDhUdE7Iqbt
# DATA lrppCiiQSWSSrzPt5uqkckPT7IYF21a3pJWxtWAXFLtwMQhUkJ5MCvHIgW/Ns/w695TSFLKMLjpv+mE6jPIZ/JNh3O9Hk89yDejP
# DATA BEQYTuaPqLk9NH6wB2y623MjzA+y99XPafp2VrY3NeyC2y2cLE/ghn6EtREp5UE4jkfLgzfJxJrSuFz69JX34q7eQ//+dDL99JXS
# DATA mP5wuPk2T3nZp3E4HqVWNgW710flS3lY8EoVnVYFe12/08vNbrkJq0nUec31MD86cowDNfHJQqzZw/06o3MHA7BY5dtZLK3WZ9WB
# DATA BsZXdUPOrcEzld38k9RjZ97qwkx0Q3WozOLRqJxMT863spVNPY9mptR1N1rPfkInbtp/XXXQc7jwOLxiK3jEP+mCoy5yFM5SskrU
# DATA B3sCbddAHpjnw9K8L9MyzosDxCY3ju5UGefbbK1HFYpB9JB7cunAD/xbZZ/HRstHZBkNYjNMF/PZYs4nG4qZJXMq3u1fxrLNGmsW
# DATA x9zC+TR5qIfddbas1Gjd0ZkK/eg/jaN+HO5ZJlqTurX9hxudDranodZE36u8CvnWomyS1dGJK4ucxsB0V7LJrjM8P904/yw0yhpm
# DATA rnZW5ueTxunS4L6a50YXMsa0sbo5PvbL108ha1hsyM8Qd8yWFYNh87Q8GGgfY8OyUvSDd+y5lF09g4L5rM3Y1XpRr3G94DwsaSt3
# DATA Y3zYLSOuFx7VO1nh5CYUgbjp1FQzPzzsnvqdk8udyJr5D3fkVJVMume8pJmWk6i/6EX98njKxSJfqXWsWxPjwL9X+t6BbPqgD+EA
# DATA 7SacxOPMZZSN84e8KBKv+UVHQ0756LYozbCkF6OKDg+xj7k0lflhuXxlpc7qFdgKUHPDLs1P75vZRvGmR49yK4Z61xZ2CNIf78F4
# DATA NOG1T+zLO7h16+TkpHJSq0yTo1tBtVq9pTZ4YQPRG9MHuLHqVb1mnf7hZV/UeE82ANJ3vuhJR5Z9T/g5P8DnAQ1BvGeqVq316x1s
# DATA fLzzGsue8G6h9/2m53eGteC4/YOgfuxXh/Tf9g/85s9yDw+CQW1Qk4cRxfyqaEojZPTkiWzTRJ4m85yC6Ujtb+Mbs81YVHG7S/zC
# DATA ++ay3XVq85O5ai86H2Q7eswegKjPa+FLswHPypJO1avXG16tU/eCRnVUqwae366Va9WW59dr+YzpN/vdqLqaq62aV2vXfuy3mqMg
# DATA 8Mudhhf49Hi1fUx/30PQjWqQDyoaDHzOY54u3Of0f6feaFQbUXaxbIq+tvJShNr2j+uBP66WA7+OV5Y7HY6MiojnS6245BuCoOoF
# DATA df/YD2oj3/e9RvvHQaf9s/frtY5X86n6BO2RX22V660fB812PnntXicKw5UgWw3Klc7QD6rjcrNK/xzjY50u1+rtoe/T5UaD/jmm
# DATA j4WYd5vdan2wLub1jTVVbV+kinqAE4oPlSf4QNXwQ57fH6jGcqintgffaTaa3RouGO8TPcL/OzQGzeqV4OA7kR81otah8rEdfKfR
# DATA abZajUOxMA6+0x302j08wW5n+rnfrAX9Q1neP/j0lXvR0TTyfvQuTRc+Dodke5bu8vaxlLrCcholMZ7VXdpOt6N7qmC3JZlMWZd+
# DATA INakF+Sdzm0xBMztZjRS85vvR9Sm47AkQReW5g6LjjAYZ6VWpX58UmqJI4wDVjvldpneb/Vv0Uw1H2LRUW6beapgVh/QPvT8OJG7
# DATA a5azKsXk5Bsw/vRi7CR6eIHlgWwtQDyABbNInFbVixk3Hly0xY0Yea9AdaMxm0ttaSVp5xl3yrO3UsfYbLhOS+XRalv/KZr6p69g
# DATA 9x51EnFvzjvJJ7wB0vtzCJd5t++YLZCVzxdRsrzH+wKmyV66b91rbr6bJOGyMkim4731z90djehR61m1l+8voyVEHvUzaOEVbAek
# DATA 2PLc0nvV+/SVAzuC42iMU94COHs/nO1xoIZKzsLJ96NlyRuEoxEq9773EMIB9F8JQAT5eU/ZPYkE2NfvUlbvWZF6FVpn+4eGX8wc
# DATA F3rpYjTyXvf2JBaVYZjiZft0SV2hoOTKgRWBAw9HP0XTgGX9D71HOPLcG1Ks1BsuEiIef2Snmg/nS7IVlPahfjyVx/UPhyovculP
# DATA N6S/JPFGLZkcxYOlBmSZbMEWmzVpGeCQ+Gokw+UeJs/7pigiSOH++d6nr3xHPL+fvkJBQ7QoGgEGW8Hd6nQG3Yhvh4Ugh9OTjWGK
# DATA MXrhMCeL8V7c389S88Fi3I2SPQ7zU8gL0q8VnZu5R/tqE+meyMIhcNHFoDd9+gq+3qLmHE8O9TEXOePyShb7RYLo/+ij9yqy4/KH
# DATA fDyEvkMFznsDWnw/QTiflbyHCPgRCkMeDe2GJE+/PYpYd+PTV0LOhrCC3X/QvklG+Kbji9ZEMcal3iju3ac2ha2nH8fjaLqY7+3t
# DATA o40jUkl0TEZFFikKB4R5sl9VVkhUsL6hSwGzCbzczqfpBBua9wYTJBxlgwdYUG8MwZC3jynS7ynNFgojXXTHMRVkyYuOudju0GP8
# DATA sQL1Gfr7lmzM2lNFzQHRdJymQj8GJySeL/f2KfwJbnikovrniN5P5MBFeBx9RpGs0INvh73hntr8yS8akdGchiJqx70LRQhfEZ+f
# DATA fKbe+GfSA8Yp/93jG+iN+rmffKZLifIfu+OhALov4cv1JWtm8v0VGlVGi36UqmhkHSL9Su8zm+Tmd7WIPkrY2vqGqN3jRru3hC6o
# DATA eSZf+fHO16li3pPkUAcjn3He6NGhjupe9viasuH6gvfp5FxFVunPO2QHJUDuIqOaprZ7x4gFKMW3vbW3H3g/qVT4c7+07g5TUGQB
# DATA p0gmx4O7VysxEulcFqF3y54x2Wr2oS9mfb2ZPLeBX+X7G2rb+/o97ofyjITFW9pTtZ0dZ0LJoDiOKtzCH8m/+eptFrzydXz6IKvg
# DATA fEuqi41+MpliHt5chPIwlaEJBYWIQFZsgE9fWbeTz44W/y4R448SAS4GCT6rD/K77onl27oqyidv7DqqTJBMjdeyX7ZF+0DF5VNI
# DATA gY7J9pDaZqKwqeZsyE8dAVV79Fey7yZHNBmE6eOxGe+Z99LFQi3TrWVDvTo0ByrW1yxUm6zeqLqj8wfmqhmh+ZvqyeUGGvVpbsXG
# DATA GN+ivxe7e2ma74omqsl+zmRWQuaQX5dc9P7qryjWqBDUf4336M/0velJlLxJmbdnspgaQsoibvqVuafJSkLCuV7jxATdVz30rAaB
# DATA TM1XOrpgVw0Wb4QIEF23O818bLKayGnZ9/7iL7w9HbXbt3VMECkOyFQBk2+3b6ukoP7iFlnWozf/GUdBmht/3Je0vPqqFJQydrBy
# DATA qLOfv2TmDr7tyx1ZsJIf6B2r2YikFI+kDHGDCUR+21f3FIYPCYtrKccwSnngoJLXJbqmMXI7Qlu0KgWSY8pxawPOPUQvQhxVNaVM
# DATA 1oHs52scblQWx97+7TtsM376yjvmUBiayat7MPs+fUWaHqX/e/Kd54Dc3OfTd7Ctbi/YfxUJ/j+/q3xK/5u8pWfJ0+mcXa1eOPd8
# DATA mrG8KgHwYTMKgB5a/x4ynm7lb83e5fO7/v0frAd1hHZ4rjeWxi0zwOxApjuY7Q5mn3cw2x3IfqEPZHu57cbqHPQzfVDbeM7459wJ
# DATA wJF1fPvejFX3MLLFfWBN9Ont7HbeVszn5J6t89zPy6nG84RbbEcpx188zndeo5622Az1IhmiYVYq2rLeZa3gyYVwxN/yB9WLi1fS
# DATA pHtTZK68aTnp6WgoP/adH66sfbGZSvZA4eC/9Qx/4XRwBszucNEeULlDD4bKC/ZQMl9iU7F5fia6Aekw5BOxukZ5asMFTQv5OPKi
# DATA S+OaB6+uhzkIhfk5x4N3KcXTpOL9cBZN+JzvgM/u00PqMD9XVo/CGqLWUZ30ZBsCA59wN70ZrAYKaKJ0A3ZU3vEKPm6tI8DniTna
# DATA ZC2QkX2Ec2lGhucvccwZFQ6nu5kM4X24MO5eb4LLrH4k74jpp8UMZkNa8WBL8Y8pm1TTAZw81GL6sNRUsyFzecoSAINFQlbEYlUN
# DATA 4cU8bGtCcNabs97Os97yNczp6zh9nYuabRsNxOvS3bmHLWyWHAReA98mhPOMAs/T03jbNlxid59ny9XlLDle/2D7A4siakuOvsaF
# DATA jU5I7Fj2CehMVl7AvfH+a+IT1Q1wwutRKCQJzTxnuqvsCnvFePtHpcGbiLQWNiWfN0Th4jjk/UYNtZkkmvHuo4r07Lc4joWoihfC
# DATA VAd82yGi+ikTT3PBRLNWaV5hNMUzQj9rLw1feE0crSpS+h4TKfPQa1Pu8LPIBXjzHf8gqL52a6qswuI9DXVPY8s9flXdRB+yu25J
# DATA tLKkKFtd56ZaBaMHs2YwtyWPyGzgJ9iQSMb0Xt4TrNKpVkMxeumqmV2Snic+5hfNaJyeSw7ckiAwf1K5Jeu0dijZJb1DzVy5Yxmc
# DATA ISZkVgdgS1Ox0SjNfkGpgvCLMSjfp8GQ+mcxGrXX2mr/GGOjCbd8NhTNQBsnYkdWvLv9vsdnYpVZkOrhM7MhvfewhqJUPTERMCPt
# DATA AvLr4uhlo1QMcepx8EbswqC3zRajEf+4wDIsDepxoo3/H6WRKO+IiI3o/sTdmLJYpOq1iJSu81iwTTkKZJbAsGBTGj0R5jVximkh
# DATA JWkinZ9WuWJ7fQQBfauXwxjYjVgvkzONO3gpEi6NF99qtgdAZzg7w/k8w7lgIDnL2VnO283hZ0Cx8mN6GzeOVDTzwr5qDZnZXNBs
# DATA xOBidN5YEfF+NKcCnRyJtF1eelHYYtMBxq2pkoDMlBJFD7FoJBf8s9iuKKWgtiy+Nqyx/pwWctaNnWJcE5eZEamEBYN9StBbDCW6
# DATA LIY9HQyw/QsyfdwXpN5wekI/e1RCMlxyXlc8ZVxA0pJid4xxF/3MdMAdA+e5JV8pPitOTn7Qm4fszbybYLgamZHOpMhO2nvslAt7
# DATA ZONASPOEeqwsZRh5yzxlkA3RjEwNRylvF4OlgyQekS2W6l6tT4U3pN6MS4mTKad8KIQJi4rDjUim05HMncSI0f6y6ZisxrlSFwxh
# DATA Fdz3tFLIlnS+FS65J96eUJShuCpRxjqN95T/cRBFlKx+PGBpP5rdwVCDwCH2MGIfAlWruWzBYI4y/YKmiF/YBPQ+ZpyPx5xCBMiW
# DATA FbNp4RikqqgTYiy67mIplXo5R33GJtEtifwoStckUMyKXBVeFVQ1VZ2sVPZbnkAVHpVshCbIo04SrTNiUaQlbUeCFBf2Y5y9k4FO
# DATA 7FQlJkm19yPov/QpE8kuZNsPyYedtyBjgp+4Lx5X7VJm2Blq91jeKfaknkprqdNBnIx5cWTd3JYT9THljczHwfqd4RgpmUlGbZ1a
# DATA kLGes8XvVPzXcj/lB1dHMgXU9DxMxRbm3sl7X4t7Uu/KsAc2pRXy2/iQqfHcZ/MYUwMyfKmkw8U8RrcRJqzTNVbKk6x+Kh0K+FLi
# DATA NiYLAdfVlGJjav9yMj2R+olWQk0EfSQEW3WC35py+HPsq0RuS1ukBM3gSuCukcc2sUssvwIaP5UytjTEIwPpSni6kFBxU/aRjUQZ
# DATA JimkIscBaezICFcUZHPdME8RJsuimqyZT9iyspadLzbzC2jtP3pUMgyd+REgv8nSJuj8f2e/PP396ben/3L6lWLkfHX6Df3/y7Pf
# DATA eKf/DKYN/fAF/fubVXTO/6IfHtNNj3E/w2++Ofv16Vceffmtgeh8TYHKZf4K0M4vzn5d8s7+mp6jZ3Ab6Dnf0pv+wBifv6UfhKnz
# DATA h9PHZ7/SkfkT3fJ7AfUAtuNYOs/BbAadMo4vUYfTpT/znGj2UTSlcJK4p02wivf2g9lIxucR94iR9A3pMJ5RbzGyvBG6c8Qq4izK
# DATA fAbZXGg6GqnxiV6qZX63QnWwnKjCUy3FoXXy8xvdg9w0WGddyVwfXierOuZWmHTZ5eIDI9GbNne/J995RL9iwg6Pa2pYn6rNrRhM
# DATA HWBnx2K7esQO1t4jtj5ROKXMxcjGL3IPDpk0inKG6ZDGE85HlttP55ipFnYrazQngjCHUuL5Cl/n/Oq32aG5pmU9LczO+clwnB1n
# DATA CVyHJaCBO5c0AF4S5+aNDf7XMvbvNPRfdOS/mYFfqudqPmQMnmevdV0HjMfKAUbx5F+9Jr2rIA963XimVhJV4VGeJXipAt9EkjWp
# DATA ypuSpySwvWS4nA/HHIocMOEM2hXBo4osW4ikjnjEeJkFVmqhkj5Hbs+Vf1aOyQ3C4ylGBcWa0THGCwRuwsMpPagtBnWu7jCzF4RY
# DATA BN8PzIiTcDK33WK96cwxdhxjxzF2rpOxs+uostM0Z1cr+YZN/stY/Fdh8DvajqPtONqOo+042o6j7TjajqPtONqOo+042o6j7Tja
# DATA jqPtONqOo+042o6j7TjajqPtONqOo+042o6j7TjajqPtONqOo+08S7SdoBFelrbTGjQGveeItrO69rwTc4dzV+UedmV6/K5mM6eQ
# DATA 1qgXcr3ebOe5OVHUHiiwEQ43UvR6HGityTIgPQ41kGBYKsOvN/MQnxpl+Bo0Uqvu1YOqB7qN3+iM/HbVC5oFak/TbzTa3VVSTr3m
# DATA 1f3Oj/1OfVhvHwdBY+y3fK/6Y79aG9ZbxzU/H4Ve0K93u2sS0WhXs0T4QcckopYPIOgE/cYqsYcy1qu3gqHKRYueYx5Yoec0L0HP
# DATA 4Rpr0XOo8ufoOY16O7wMPafRjwZ+Rs9pBk2/1Tf0nF67O+h3MnpOs9nw29dPz1F1vMzV2IwLNSHo6OE2d9M6R1WNx5FS5/ik1GZL
# DATA KrfG1OgND3cm7RTfphzctmtLTAx1F44WXA1uxw5xFbejJpptY6yijA95J8cw7E9PDqoevBtVT5dkDtDD7Xr1Fdrtbkzzlqyf5HK9
# DATA cFNurUyG8wIM53DDfoDV0UpRktZ5amXddkvIqqtRQ5tuKFnNqJv4ne9KVX3GZopPrrTPsRFzmWcXpkqMnrzACnGUHUfZcZQdR9lx
# DATA lB1H2XGUHUfZcZQdR9lxlB1H2Xm5KDvxQOw3rHugxj+0v0ndua1GTDVwyW8lrov7h48sTM9DyTdkxm0OBqeOTDCv0hPA73z6yqur
# DATA 71CV+lAPKOolqzdmt6gDGnQX27mHChL0AY5xSctnU3605NM5+q3FKFW8/6rOwFuH0vjgGcqaKpSJQlnfQD+8vm3Ev6KsMDazSSov
# DATA TlXmD+ZZmql3/PSV96yTdyYZ1F2qFMhEt3DOxx1Bd0fQdz6Cnj8Q5s6iu7Poq6cGN+ptPgtn1At1PNdabHEa9vyxAC0qc5qppSjh
# DATA 27gfhWkO3cInoqFsCXIRjzQpdWdyTlgrqfBWusJp2V3PoHMSWJ8RYzmL8ylJUHoVXKgz0ePrsuwi4rfmMKjaZbWqX69sV1RB/qTU
# DATA 4JVwuP4x0zM3V3i7LeQ/Iw7HRC9OrazerPJuDGKWRpfPeY136w7TfdpPrSi0w6LE4U50aHIfi7tuEnRXXSqH9X31efPdcryeVe74
# DATA 0+Y7uc9VMrO9aPN90m9z+vnTFlF5OWiq5dzFDrXV3DHEbNFyz9UE+M9tWdfsF3jruavT8wD5pPO8mGcFsU1265teQKxqrnnJgnPj
# DATA P/7hf5h0FCNu5f+MJUrR54zCWaa/qpYSeU9asoBEAmy0KUsxTKAEz1rUUCuNqRYylCmczahOsr4udcxofTSJnczl+D/0WOfQP9I6
# DATA tKxVzYsfWmT2hCq3OiyufF52y8xOPuumkR2sNo4zXFZJMTmjj17SBfYFc02hey0QQFG19UJFlFXUixbQ3/zvzQWkK70Uz7soBqrI
# DATA qS6gj0+m1EYT6tg8fcovVSYI9UmLCTyRNCTNKt67NMrDyBlPj0WQgtLAggMQNjiKuFtFAcn+YVVOkVa3UKX15KViUnBj5WK6hYsW
# DATA y9/9r83ForoYKRWRA+1NE5qMmJYzURNhuczTnC5rurKusnzyZiEaVl9MB1HwHVAfPj1RRZS3I1manc3i3DhoXY7nMKKfvJTsFN1Y
# DATA QWX98oV7uN9sLindx0tRfRImY493d2Vd3AmuCRynfwwtbCqZIyoYXr9AXxfJcD/pi5RGxOqx0JmOJoDgSAmo2UA3YnJHPBdNDuyO
# DATA tX9m6sSTl0+WjBsrnScZgf6ff959BHoTg2yUyJBg6YCP2a6meCX3laXNTSocsXp56I0XNP6MwgT75GaQT0ZGez8W41ENMGQigWEg
# DATA zQYl/uQlkYvu89BU/n7XpnJvOph7XVT7EKWTdWsY47uURWNo2UAzpkcjDyYHrAgd9n8aYn+OqvEpCithezwexyOcN0BOQaWCLPXP
# DATA F7Go1UAFkYVVpAC1IvQVNJVcMi5VQHkjUDyathForkh23/lgqn2PWlOIZx/KJzhNhMqIAXrKnbguWCX88yTsoJdD3MXBuZ0r7RKu
# DATA NOc5e0k8ZxfldT8T6o65/Zfbsd0y56aBdI6tmmRRHrFTayO5+xlVgXyORNPO04a29z1eB8V7tZVcOct7rYzoJqL3asrVbUYdW5wv
# DATA mARVPN9IYrMzqSS+I1GDPJkax0XmZFLUPuUQHgPKbWT+soIueYtU8KWQBaRgsDNCkpAWtbDX1Bqlz811MtPTvJQW+AfwdE2OAA0U
# DATA wLjo9hgpcEtZUINvlGbWgZEThVmdiYraSqIe+0zIYp1LaWHeA+vbw0Zc6G0e5+qDbGaTzOLtqtBEnWQNXrQLdW4hhysvk/FoB+HM
# DATA R2c+7mw+2nXNrcO6ddgntBo3GqnXsw77vnA/baXojHj4dEgVN0EJ570/qF58bDC3zKl+yvDa6taV9cJsISlbHtu0tmgvb9irNZvu
# DATA LzjaC0sJm57KuX9zPu1NTxTdlEU366bnit6zoldw48pprhR4kxViiurUj/tcH2Sh6fXXtHylKhZ1L/jlsudUWOLqnKkmnRcXwXHI
# DATA XPP3bIvK09x76tRtm0pcZvrVO1DEeVPBeJlrQM8vQhwLTXMmoc7Q06fKUp2O7LdEMz2eyIyTTfBIz6QMRJLaj1mtWrCpQKHRM3ju
# DATA Ld2RoG+xh2dPCYTwBMCY7OqpT2CJS98j6459cS3zvnKKCYS7sUCjnrg1XS24bN643mmc1bVsbyE4nrqPopIulPD5DPAXx0q24IAs
# DATA hTQd59iA/0NB/L49/Yb+/ePpY2D4Hnv4xli+b8H6++b0K0D5VumA//v0T0z8+526+/Hp1x6DAn97+oez/+v096dfnv2Cnv2DCvRr
# DATA hRD8+uyXuEa/fXv2hUdfQCQUECDIhIiDPAdgIXMD/+RggM+D1Z/ruwfRCdkOPImehZCuVRAA9OrjAeQjupDs0hgQ6viwKntXYXWn
# DATA XWYeqO65qzst3WcvZvwaNCEOj4yMnvhPovlithUBeBdSF15/kWKzC7VnBwDM2fu6l7hp/t9qsVwf/Y8tLCasZLfm6luRZ34rWkaz
# DATA OCJrQ9//trrgQWUICO1pcsUYQFYPYyT0Ys7jvzqjRU3MkQB3LcKrRwFSX4NFcGrzk3iATodh8Axxxna5ZPoAGjoRn10WUx4GK2oh
# DATA dW69ObYwLFj6X35M1eYTvfdEVzRxqZIlzowbTOPio8kKFnD3arnZ1llpeE8LDrh7Yhwk0FkIV2chaDTgpQyDl8MJeGNGwTXYBDuZ
# DATA BBe2CG7WIJAqWswOYwY8M63qOpCAVqrV8teGKGq4GLsv7i+9oyTsL0IF/Uuz1QfIGObX2Bg1mF+UWMqmTyzNH7PrCWttLIuYzqIe
# DATA Rn5jiu0EBzTjOitzU4JT2UdHGTgAvowrYHk6KKNycj9LdajiQcUWx2dDsRzgo2MCnoqDYqsh+bOELqW8lqpKW5lvskjIkeUbTfZV
# DATA vA8iAOTkgmzau7eAGZJMF0dDbzGhYprLGXZ+ceowgg4j6DCC14gR3HkY2mmSdFGD+kbnCJeZIlzlDMFRBR1V0FEFHVXQUQUdVdBR
# DATA BR1V0FEFHVXQUQUdVdBRBR1V0FEFHVXQUQUdVdBRBR1V0FEFHVXQUQUdVdBRBR1V0FEFHVXwmaEKRq2oP/AvSRX020FUD58jqmBx
# DATA BXonpmAentepW/C8VtXA81r5fO33onp/sIa+1wxs+l49o+81OxvzNiuYsV9te4Hf8ny/7rVbXqdR9huB59d9Ki+6GrS8druA5Ws1
# DATA O+1uex2WLxdl3oe5Gl96oYU89Fsmvo08YLIaNXutNc8HQZA9X6tmyMT2bs/X5JUqvxpBll+7PV9vWPGvWfm94/sbbQv5WK+1Lvp+
# DATA v2mXt5/Fv7Zj/O36ImXLj9d3e7zZspNvwx53zH55RCW/2bno+/O5V93h9ReBREoj0ZBI6cssSGSvFfZbfh4SaR4xkMigWus2OjlI
# DATA ZNCtt5qNDBLZq/ar/YGBRNZ7zXa7nkEiB36/2R5cOyRygv68nN5fZusccoTyOLqCdYfAcnVom4vtB/NabRHmTB95Gc1mMK1fs4dF
# DATA ZbgdTAXaRXn73grFvlNbObsRK3MR1YseiosoJajvUVnycNdcqzQtqqFnZ4u6zdO7WvJ5o2et2Cefc7QWgI5bdiio/QiSjnJKP4yj
# DATA A4hebqY0mnwoFZK7xfQrFnJpa3mxM8UUmdiDK9VEzKdgl5ziEBwF0lEgHQXSUSAdBdJRIB0F0lEgHQXSUSAdBdJRIF8yCuQqxHEc
# DATA Ht2GqUe9Os6YUZJvyVd9kgWZoJCL79uKAmhVr9LTVBfewYbIPX//1U9f+fd/qDDx8O5anQF+Zk/CD2dy2ABvpGD2TTgBwvk/X0o4
# DATA b6LF8/GlcThZDELW6ZdTXXIekZrzTI6+4VBVKMiF6AHdyIc/yRxIaWjLERJzZ3Tc6Xt3+v6c0/drjnC5s/juLP6TnMXfqMd5rWf0
# DATA RRFxygeRs+PeMqy8bvQ5n758zE1odcpoBxlVE4UBH5BVVufeeLyvKIm6hU7YAZIJ+ukgTLdmLhhFy1YjryQ5jiey7lVVqpO8CqT0
# DATA JrHfhn/dzFM0g7JdVS4abysQE3X7mol90FgX+cCKejsX8WqlsTnqZry3o64vqnq014+Okoim6uekwArLpMC+ZlLQXJv9NTv3/WBL
# DATA 5m9U6NStBDVaOojnVZ3TGnGZh0h3JtKa9RH3nNmHedN8fZOhV8U4st5dZo3cvoFF9kU+X4o7SufSlciTgmc0VSILg2/uLgXlmOuX
# DATA tO4A61fo0KgfISNQGYiY783EbOjHmPvxY9AQZkmNk3ApA48UJ4/9qRbWOFqENOLMo4ilwZWwxefUwZH5haP1ShRkTYx2EPB88Q6s
# DATA F0ZFZ1k7y/ocy7pgNDmr2lnVOat6M1vpWVK+yreC0OSXEb/6Efh7Ru0Iq9iZ1hHrycAlXjL6TYIujsZxOmMJGu9jQ1dh4511cyJ4
# DATA 5k4iJrOWPL1nA6NSNMMyfkKPoP4ULeo8wXFF7MrcR0P/O7GSPhpOk/hnUyN5oxT8Qy8NB+DrRAkZRSzBZEolnU0zhXSWKGLRKDWL
# DATA iMJ0ySPvcDqOIMrDswmy+0rCyRApHtxLozUNrDFMCO6sUsotrCIoNXBsVdgwZcjZNv1Ix/09CPPkO0BsnVCqPeBBZh2isYkWk5AN
# DATA G6pXFe+NeDJFHaJnNGZXGwKT6MGcDUleUkEGqX50msJtpXpYZQJJFRjzyyxQ6DpjYm3a/tIGI4ymRzqFH+FEs5SbVKvcnC3GgizU
# DATA P+JMrMhwF0TCa7RUavnc46f3paZl44beFCnyrynrvw4g1c6J0IqkDD1lXJjHZ8GA20b2ztNtifpQ5LykVURLJZmFkXo25i5M0iiq
# DATA YCI/283Kgx2AmXEazo1gWDYeUV5QhaU0yoRT6SlRlmGX6wj7S7gq4whNYlfoZQrfOMfmAQUwJ+Mw7oMGW/HemnKTxPBnlMkgAqcM
# DATA xgE6v8SKzQoBiS2rc3VfTVy6oSrshaWgb9ZTDJPUXJFBYikXtMi+mpzln+cf81MvvTiVm1ZVeQqk+rOsL2NigdTcDGqvZPaf6H2+
# DATA IU+MwqVCh+dNlZR6wqt9Z8BDKON6+vFY+p+rfQO2Kd75QI8dSNMsmvTi0dW+hfdwv61bkF5Cs3vQq31fQwAWg8jsGaKGx7bkhFpb
# DATA /l23FqNrY9C+ePMrR6J1U6vdJYPdROqFn0hdFD37bEkImz2918EwLWb2lRNM1ygdn88vHeUICqIBzG7IvK7wFrzus6Wj/DxKiO6I
# DATA W/ByG8u1EZ7JrUq+mMlGZWVynE17S94RFJqzOQ1mYV6ICTC2Wpl5aI+mwLZ+rKi2YtKUzguz0sybUPAkaPtbBHRztZasl+PofCFp
# DATA 1MlxONMgh53KYE2JfphE7FHPqWGnUZpqVuFLZLplhKtueD9Kcnirfzr9CtSpsy9Ov1EMqt8z5urLs//GuKp/887+Bpip09+uwq3+
# DATA EbQqBlKBY/XF2d95p787+/Xpn06/OvsVBfq45J3+K93yR/r+C3z3Tr81oYGatRl49Qtwrei/jmn1PJBsqQ7jeTgbqIKxBHbIuGcZ
# DATA Isjainkk6MM1Ably1TlhTiYujQk7LbhfGigwT18uTdHHyf5aYeRRz5Gyp2srwuoNbKBFO4nQWTiAlW2ASidw0/SqYolcH7sKktD9
# DATA wnvXIqu4ipkb3+IKdz2wKhr1ZmrTL2opNglP++GS9xFS/bgfOWDVeeV25ZyqN9AMuARmUYKzoqxYj+N4AwZsy+lLj2x3aJmoVRBr
# DATA C55e74dY/lES9eMI3mgwCqhPjRJ4u7LlFNUvxhMyhxaSw954kUp/JmbYUqjevXgWrVCsdqmpm+2ZQtN7WvSqXRLhuFXOCri0FaAx
# DATA VZcY/F8Kz9MNDfxXPu7vNOzvOurf1KAvlTGfejPIP63Gch30qXwSvWE0msE6IcMDCGYTuSzByXA5H46xIitJP5ChFkLvOOEy5w9A
# DATA SyNbZHWUOkzQjN4lAz88pnEy1dmRiLQZbz3AmmyyYC1Fiv84Nlyg7ewptTsCHqYIS9QRn+mSgZhjv2EwFxeHZRAwnojHglRMiDLa
# DATA fz9nXvA+QL2JQqGA+CUsoADUFP2DPRWw8/Qa+WI+hTxUj0ldDjDlAFMOMHV9gKnzxpGd5jK7m7o3aLVfxmi/GpvdkaQcScqRpBxJ
# DATA ypGkHEnKkaQcScqRpBxJypGkHEnKkaQcScqRpBxJypGkHEnKkaQcScqRpBxJypGkHEnKkaQcScqRpBxJ6pkhSTVr9WbQuiRJajAY
# DATA NPq954gklV953okjZWdK0PRqrfbn5XrZb7c9v1EvB9WA/vqeT//UOx59zedQL2p3a41VHlSn5QWgPtU8v9oel/2A/qmrrwUQFGVy
# DATA tdddB4LyOxIwpT+mgVujj2oWeqnWaFpFrzhIAiXKg6uiehg1opWI1lu+F7Qp2Q3PrwXjWrvs1xvq20o8o253sDaetdX6VW149UZj
# DATA 2Kz67/v1wKu3/WFD68VZDKxGPYjWBblaY5t1imnN/3GnPq56QaNM//jtcUCvoWJp43M5aNOX1R8KL223m7Wgt+WlF0EdSQvRqCNp
# DATA bBbqqFtt+UE/jzoa8P9s1BF9DQfVHOpo4PcHXT9DHbW6lFWhQR31w16j08hQR+16o+o3rh11xDtMymx62CwhFdn87NPHSOjJf6mZ
# DATA 25MBm2kkM4NtkB8eubI370AfyjnhmsYJJ0tvq4AiK+xVhzyPsLJtjh6K7u8KJ9KWRlAMwLvAeL3lse2D90YIkVWCti/QExN6c3oK
# DATA hdtCqbZU0ebzZ3NyHEnIkYQcSciRhBxJyJGEHEnIkYQcSciRhBxJyJGEXnqS0EBxhPjoFSW4dHJ78D25NFz2ZfUQsB8ybkqp+SkN
# DATA 2aLkq0tzdRlRj6wua/rQOwiXCUKDVymHjpgP9AnFUC6e5EFE6vd7FDz/nK79+d0JRJFgLND7+L7l2vs+ns7DkZzv47veD+fDCvsN
# DATA 9gavnryavrpUN9ucoewkizsq7Y5K549KW+ea3IFpd2B6s5TfM3CQGmdSB1k1D5deiN9z8uZzVj6R+owSMBLhqDcl/AzZvNFoerL9
# DATA rO84fsDHj2fJdDrQ54+hM24aKo2/2IqySKL0CbTNaURMlkjKnLIE6dPHLe966WKGTjXqqxYdp4Z8RJaNAhslNOChdkJObxTPsYgz
# DATA pclDykrYAjLpJYtx9xDaMPGEz2On5lD1AM7eYz6/+wlcuDkFk4Q13UVBO+1Np/xEbzGDzLaca96moP0mbIhkKfvoPB6isqQNILIO
# DATA FUAEyaU6iaJ+qrszSW86T8RcpnIcTkd9PuuKmFNiaQ7McuAolQF+O6Ioj5YsFG6yzZSdKOuwTDpOpWtVdE4DJnKj6RxJp0vd6cnI
# DATA C0fplA8Gb5UIf4eqNzcdObZNb40Sq/BYsLnL1iZnl745TvUp+hPURXTPLO4zwvle9OMVjxXVs568hw0pEeTR4xGfzMXZ+LTivclq
# DATA zVx3PQ2oQXWgyCNUpDbsYyMQh2WOISpV/3B+nqg75xzH+YQGEqMriO2oOP/u4SgNXkZNJxzz62ig49JRkvC9xVwKF9tqZuo0sOjE
# DATA m/PeuDKKFYUL1eJnkKlnOE5qFM3vS3jiX+EQyTQc2VkSm/PcYTK+nK75GyJEjayjxn9hYXM0wqtWNv8ImY/CG8A5Lb3TNQiaZ2xL
# DATA ETxCUbAh6mV6BNegaW6UGdmomai2h24WY941SJzf5W7f2EpKTeLmlMBfnIPcWSBuRuFmFPkZRbFKuWmFm1bsPH3YOP24vmnFPWRF
# DATA hsOR6OgpxTOvDXgTiFJxpNFl9nx5e0fnYTH1A6bDMhcyOkf1MkDS6masZ+bao1t+oL94e989L7L2gybCuYsZxbO9Ls71hhXlzq4E
# DATA VfY3MqFkNN8hlur2DPGqvudMqpWo2ZlZyxNSt0RNnJ70c84ruUMk9YMmluZCZtdWWudFNNgW0Y0gVJm/YrSyWtrzS0OVphanebEj
# DATA o1n6DvUt1Dq8IzMXL3nN9nc9U2+9MZnUqVerq3tO4J+mWT5NpKOjBB0lP6WRWZh+CzeLb+TuiL8qHTaZmRrIacxqtXHPdHV4Y/RA
# DATA 1kz0lAHLYJjUI6yClBnLc1l9mRawTYVVJk/LKgQm/dm0RGKnTh9EWgVtB8rpi2N7O/qOs723e/Odof1CGtoXpew8ZSFU3gGcbZBd
# DATA NUBtCA2LDobag230QiUJmyk0T1U+9bmQFeT/XjHTqCD0etVEoxWp3LU8ox3Ea6191JmELb5FEK6choOSIeiwlbVIh8rAKtRT7BSX
# DATA klW7xV8b1u68k8RYt8EuRfYi0iUw6uMHsGHY+y/nuZh2GOfNHZpAYhYYrVt2UaqaImQq+qTqIANv4VImT96AoWmp5VE1VouJrh3v
# DATA e1izQszJvivEXGR3zaIKxY7XL0ybEI1RvSyjGKQ4Tobt2dZqEcun8tITziJuiTCa/Y6x5WNtkynTfzm+97ASpBbo9PQ5youjhvmF
# DATA PV4yGZlVP4qjgk9iBQKLYJsjSi9bl68vjXanRQ4iw60HDo/FDvr7069O/3D67dnPTx8D+nP6+7NfM9QH9KCfM8PnC/oNdKHfrMKD
# DATA Vh4+/ebs18AN/fz0T2dfnH55+jv68VfMIPq65NGnr06/LtMTjxG0x/d8S/fQOwQttBEmRKHjLV/SG+hGBxR69i3qH0G/jNeJuTdR
# DATA tLBlSRYEcUk6WrU7NYmOwF/Wcs6y8K/qqxncExZtzlGmqTfeyhB6cxiKqoElGe44QpZ1rbqEmyYJrSuX66MJ8YaA4XRmbvxEXVjP
# DATA FBrEWTf9Tjw3nuArpgkJ1JjtBfEVWUSfl50jtEuJXTlN6K4n4HWAwMvzRTcyJS8e/Bh7aMee7ASveO9PqQZMDAiRCvEYeu+Q9MAa
# DATA AWt4wCwL1WaXEJ9HsukjgftwzDxGcdax8SWwRojEFuFB26vkZiNmTTt7Wuig7Ulw0CA30l9kpNecoEsO8C+H6+ymBvdrGdt3Gtov
# DATA NrJf/8Au1XI1B7KNrjfXWq4DFJSlDCJaFEC6Guc5PG7YrKk3/+n4Lkza+ZAT40R0AYIAE/PvzDfBEhjTVtSWUH7LOJxQ6lKTbkmt
# DATA CV4wQ+MZdWGT+U7YINhXcxzkRz5QSIOEerts0I9luV8vbCEYFpNjiJEhACWRZJVBIi8FqFyyRvopMD/TgaCL8SKqiN69OZIds8cj
# DATA HnjUqu4LDeWEOgrsGUQb5A0GCfJOO0QdPcjRgxw96BrpQbuNKTtCzc+3eW/YeL+M7f6kprtjBzl2kGMHOXaQYwc5dpBjBzl2kGMH
# DATA OXaQYwc5dpBjBzl2kGMHOXaQYwc5dpBjBzl2kGMHOXaQYwc5dpBjBzl2kGMHOXbQM8MOiqqD6iC4JDvIb9d6jepzxA5aXXfeiR90
# DATA ZJLMuwjzrJl+I+oPqptYM3de68UJ7H8B+wSSEAX2abFIA8sb+L4iDOVub1br59xucX4obI/u8ei3st+hv1X6t9P4AV0f+Z0qXWt6
# DATA gV+na81yq1MO6sGw3nk/ALCo1R626mO/1ijXG8PmupjUg00RVwCjW0e5ClQPfESG3jAu+171WBA9W7IxGnQ7zfWIpOpK9aQ4N4Lq
# DATA sFmvvo9U1zuN43p1XK/Wy/UqfSoiiDphq9tcF3RwcRqQ1HlNA5LmY9GAKBm9Vi1PA/JbtXa9Y9OAgmq93ejnaEBBu1FrhhkNqDvo
# DATA 1/t9QwNq1FrddpTRgAaD3qDdu24akDJK1js+dFoLtpYaibBxrbzdCvHoZgw72b1F8I+ZKK2bFGk3Gua6pXqlzvyfgPk/q+tRzXyk
# DATA tHFjddNiu3BCKMfDpHyEqTF4FtV+dFSy1t7tz17QmT0ofadWbbSaXXb77Zc2h9S5YFA6yuks6l2USqRtXngPV0wqa0Vu8+K4WgoX
# DATA n3A5pR/G0UE/TO5vZg9lOVyyo77Z5iiYvVKH2HZyJCFHEnIkIUcSciQhRxJyJCFHEnIkIUcSciQhRxJ6aUlCivTzsXWsKzvPnT/H
# DATA VcTwCDdITnlTHmm6EHYEoBmBztMbVxjm8+Z0zALoK4e8+XgblpJErSrEQZXpRB1f04K0+YNi0kZlIqdPWrgzzu6Mc+6ojTvq7I46
# DATA X/Ko80bxwes5Av1OzFoXfJaWXZDF07P6KPSzJrdxE3rcanBB1aH6qiTDkcq93vg8iWbzrOmwsitGpLm9Vpu7YYs0+341L9Pc2CJ1
# DATA zYMfJF1U78UXXhNb1qgoyz2ZwLV+6LUpd6a2hHSTl3s+or5P4YW4nrx2a6pEAtc80eTsorHFu+XNk+g+a0We+1iDX2SbAWMYNCyf
# DATA nH/2lqRmB6Hqt3X9RJX1UGWfX5Xq96MwXUA0Ggdre2GSCVTfm4skH/Uk0+lcbpBjzZD1CY8g9gx/1AmNWRXvRzy4jaJjqjToANGp
# DATA jlXY3IwVnGaaGOGhZErmZMX7iBcAxDSSB1hvUQn70XCyREFTQcTznHw1YFq5Y/tyjtRLFjjjjSPXIQ7YQ8PRjOfQDySLjeosF35K
# DATA s7NFOotE/5AVs8PJYoCBOMFcSgIEF6kfDwa4suiynnqMcZoCY+zOOltPiRBQEuY7C1y/KOd8nby1M18t89XZqy+FvXpRbeunLNnD
# DATA 69rZAux2beu7NBqx0cgGJNuxaSZFwRyFdIvG9U2L/TwXehfXIWu9Wq+vXNp6rabTZeWts0V/bY6JRaFsnwhkUa5zmag1mz9LMmkE
# DATA qMlLQfS6iveG6AbRLEnEaqJwAhPlE4gIidxLisGNMaNCcOTqBjOKrK5YCz+TDTclm4eMuvv0Bk0MuVjF+aEWYjGqTsYd/nIpnuRy
# DATA xhlDzhgq9KnOm+e8efm+c6MV9ZQFDZkHDHDxdDQSnf0isFu1kzDNJPwq3jvC6WYraZ08X07Lb5ZMe1EfNG6Ropsmny8i8eU8CZ/7
# DATA bmygzobGO6cRVDMBx/FcUNMyknqs5cIxWHAjPwoXRzRqfkTDsKYFljgAMUtkuUfhHdBhhIMBnGLsKslcnmacfneC8X4u/NqFokVE
# DATA 427UhwhaP+omNCILFZmHUBYBxA6lrShrGf0zeUbBAYdUFeAHZU1BZRqk2rqAchz8NYk4S5X4NNkA/VHUDZOK9x7sJ0STKillbqhA
# DATA YP0QHQyQCN2RCK8NWRhvnZAhf0wt1UJxyaagXn9OBR8PoPM2jrD2F/e2wsiHrGrNlWcyhweHvcgmyZ8AyjEdDLwjGrJ0EmWfpDda
# DATA UKb2Qig2cj0GXj08CZfimNLxVGWYarcOZx+PAxSMijnlSyoK3PAvsQr3oZI1hBRmwicLVMU11TkH1pij/jBvxOtSBKKNXmeVah5p
# DATA ZGyBTDjzwTOhaghOmZZFZsyUEh+DTMLyT/GIfi5pPxQnIIPt9MIkWbJy413Ks5D9diogIcwLPE5zfI5DluTLMumDKOZUiZ9YqV/C
# DATA JXc0nfYtd7u8dUoNjUbDgbS1fBFeDvaNtrxk1UfqY16/MOwbcbtq2LfY5bE0cKVfGE8Ajo/61wD9fgPMeyUXqraOXAPj+5OCCum1
# DATA vInh3u+haUgfQ+OabMtJhZhztW/jU0CfGEoiVohmYZx49+EtDldTd51E8RdjqmPBZaZh0j+Cb93Gy/xPhZH5lqEuoMN85Z0+Pv3n
# DATA sy/Ofr3Kk/knuu/3p78V5AvfxeQXUGG+Pf0jffySWTKPS57hyzw+/cPpl8DVPMZPZf3UY4++fqmDotvohb84+6WCy1A8zv7GY8bM
# DATA b8GmAYXGQWWeA0zjRDO7Vnxxs2gKBLQaueciMP2mnq+J3+OIt21jkFPQMNbuZXnhjNxlBj6Knh4KF5P+VsrMXb4le7NjzORmc6Zn
# DATA uGnKzGq5XB9jhhNo7vo+hMQpr0eD4n19aD8boBf2+86TcHmVaBlqAynZ2IkImNNMA9YYz8RQEA4us72orpwqYzqhfkxmPJ/YE1OH
# DATA zFc8BZH7+IHH9cL7iLcHiNv2CPsj120qF/YhNNq10jfKbBLNWdMcez9oDE9XGDLbat5mO2WlDT0tfsy26Dt6jBvSn2hI1ziZS43k
# DATA L4dP9uZG8WsYxHcaw3ccwq97BJe6WEx2tm3yKbaY60DKFBOakWWM5kQWc8rNKFSIGbjfWG4Anq4JFWkqq7VIhuFnyLAK9MRxnDAu
# DATA BoWlsTKU8jDFRRwZN0RhrIbKwHoBiMwS1hb7diXEI9lmhmkCfeyOxON2lER8HkCyXW91U751Gv0hhcDfz+WRHGL85yxJLJshjxmJ
# DATA EgeLcbAYB4u5RljMOWPGbkj4cy3bGzXPL8WpfiLj3PFhHB/G8WEcH8bxYRwfxvFhHB/G8WEcH8bxYRwfxvFhHB/G8WEcH8bxYRwf
# DATA xvFhHB/G8WEcH8bxYRwfxvFhHB/G8WEcH+aZ4cM0W/VuvXpJPsxgMAj6g+eID1Ncc96JDmNnS63q+Y3WsNaqHQed+g/oez5Huq1W
# DATA q95fzc5G4PntKmVo6zioN39A3/PPUd1sdxWXhctSykoKbikcliCnK1Hv5Mu4Xi9EpBt1WsUAg6B22QD71U7Qaq4E2A6uNoa1un+1
# DATA MaxL1bm6GNqFQmV5BXloFcoFA9xQylahXEkM7UK5khjahXIlMbQLpSaBX11LuWCA57eUK4mhXShXEkO7UK4khrlCadSvtqVcMMDz
# DATA W8qVxDBXKFcRw1yhXEUMG4HVljv5UvZrhRDVhUTlfnHwb0a1Aoqr2amH9bWwtHXQsUajZkHHJPzEIMEsI0WHusJPCxpPFkCj3bEC
# DATA aHQuHkAuCZ3mEyZhtwAuwjMTG03zzMTcs3hmYb1Zr0V5ntmA/2fzzOhrJxrkeGZRux92+xnPrNVtNhtNwzPrN3t+2M54Zu1ePQyu
# DATA nWemvB5qQ4OZCYkznmxJdlBY3gu9SG3mZ21eqVyz6J8Pucgx+35ERmwcliQmhb0oa4KzHZG8yJMPXa37nh8NM31Zv0tO306T46No
# DATA t6Wixi6L01aoxVVn22ei60je7RzIRH5l9dCvWYvE6l4/yHthdHXlPZbDsD894YUYrLhVPV3nrLztsMOCZ8VmNrdhP52exKrcrm5m
# DATA oNl5eo5Hw8qtQp3kyXLgQGgOhOZAaA6E5kBoDoTmQGgOhOZAaA6E5kBoDoT2coPQHqraHVPB3VYoM3ymRJc4Seoiju4hI+R2Ud28
# DATA TR0b1Zk9VK34dvUwfo2fOIxffXX/IS7ybYfxYO8knpB1RXbYcjafvg4j/iNAMcY/5nD2H+oWNLvNoDUGgezVg06902wFneYtjtL+
# DATA 9/iPikL3NmzAH9HsvRZIx+vvH/anD+UdxVfsdfcPH7Fs5l73J9XP7tymd+0fiuQbLnyXg37VP3wUkbGutOCsuAj/jQPcU/HYp7uV
# DATA +uhsQaOe6vYeSfRQOW6rn386jSd73FtRDoIPh8bwqvpRFmj39sJSl4ojfLVbIusxs+RVakfx7Y3W7ChGwYxiu0LeluZB5UZvkrTR
# DATA zBGvZRtfZgQ4QI52P8NWgkl/bxTvH0oe5X/nVWmauKuu+I5f3c/fgCFYxedN3FuR09NU2R5pZJ05+umUVZyyyqqyijkM7NRVnLrK
# DATA BdVVNopiX4PqykeQ49IKIKMp632wZpcRXnm6Ql43QadjU4CuiifImw44Medg6dRDWY+kvufUZFeIdL4FpGvaODp/C4yOzRdUfXzA
# DATA /ANFUYDRqXsyGJ1+aIUR15SgHoiJtJklx2PS2/Cun3enL2rAZIGedyMr7H58Eo2oEz3n3qCq7p2QCVy4d3d0HVdvtHIu0eeWWveX
# DATA mtEg41FK1kPUN1J7Rl6HjCwjiyPme1Fqh0lyu8n2sIiNl04XCVi+A8GpQH9brEZoOGR8OvFakJE4UTI+lMSlpw7dG7EYeueKWsyw
# DATA dsfW/6E01ahgRrpQ2CKzc9PaqKtKYLQTbe5FUAzJxhJndDqjc9XozKwLZ3U6qzM91558alp/9xg1xJFkFzeQo6j+xug0QLJx3Eum
# DATA lgTegi1UpX8XUuua9EC3WNW+M4Ni1qLUYKghJSwl15uOx1HSi/UYyJZrEmGlBRsXdtb+45TN7twTb1V3CZ9ZhF0mGEYNQEnYvzSY
# DATA Yi/FGv0tdd5t1URV7lnURP6kjFNlc+gfMwPIXOGDz0CnRRyOip8sN4jgoI78WtvT+HzBCVKf85andYfpKO2nVgw7OE3RFsCakvvi
# DATA bXagNs7fYgNu0129KYgb1FyO+eY3s6+bn+FKhLs/xIct1qUMzNrCExeqbZJgkNhi3uVKGHs+pEGro50Z0oE6JcPuYI+1rO6ovLTz
# DATA ooAD4t0wpp2LM5hrU7Lg24P/+OL/bppUFKOtclaZYkqqkipIMl+KMUb2HY9MYPJoS5IHIZr2lWF39Xm+6N3t9yGNR08LC6iHxka1
# DATA nyeKzE8GewUPsvknoyMTUTQxGbYpvaXivRFOMirgpC+TUvnpHRBh8JJalQZZQwnSx04ula+F2nOJ7K1vzt5cXZRchr0sNjwlZB6O
# DATA dD7fZZ4MDRKzkuSanlhzroXYBDCPx5ENZZuNFjx7pvnlQix6JiApj753Nx4jrwZkraVDwKrY9MYlP8DX2TRlE73ivQ34Il7Tj9Pe
# DATA IkUBcUiyKHkVuWza20Xzd3PeqparcxU9PnW9c3zQefoW9vaEXu3f/6EGVlKf8gSLBxPwzE+AD6K6taC8o7KQKX7q+VSgHTgtZP2l
# DATA F9EcpOJ9SF02Tb3vSsWW6gsCFHOS+LyiB/fGofeGfQfOEIq7hGfSapNXxfsBfY24IlP5X1lFvnQWb+8hctn8CQ20NMmgIBKdx8ac
# DATA HVDDL4ueU8YCg3Yg1S9Uppnkoaz4pNIXyN2opPDThAo9jgmhPPgBtEtxMjBl3dLQBBJONJSqJC+j37CEInHjTD+KRfIUPLLjeEot
# DATA RD0cSs/zbHQezQt1Hv9lEfPKpx68dSFIBlP9pTEOFZsrINtA2jCS6RCy3UtH8YzykxsH9y0AnfH0psv6ptojCAVVjOqixMpdk3cU
# DATA zaXoOAuxkJhOxxEuHC0i7jjwdDyRiQr1S/Mr6T6uf/B7k8clMJFiU7VNtyhujfnJVDpkyVr0xqkgNEUoOYoTGt1OEIquxyxjGxuF
# DATA X5quo+knquWTLciqzngndU04rUi99bGa3FHYeGI8xUIuzx3QUzB2QroX2KzFzM2bK7JsbJsr5opk1h1qYGqBVwsJy/gtpqJlvlJz
# DATA G3LDk0KpnMd6ehFcLtlsy7lcnMtlDUHBeVlefC/LRgfKM0VUyB0VWB0pRzZrwRvFcxxxZiUURmKCYqlGE3bBZA/yeRLO2KeNYHiW
# DATA tcrP4ydZBz9kVZKPvtx5jTrSYnvTR99zx+vacpbPOpcvF8KRdIdFnMTKkXRpv70paoe8bTnp6agolcfM72aL2XN5rAFzWM/xF06P
# DATA WokZBnfusU1uqgggyOFkaVatfjA9AQ55qerO6x5fWMA7RVbV696bdH9EnSmMIRghmSX8OiZh8Zgr3CQ9kdnDHBvtPF46Zv39WBFd
# DATA NZsKMNqQbDPwcaFdRoZXd/ogWuFF5WvLOzEDM9kBSdmx6M0pkVLsL8OSk825nDKP26Zc/iNjKf8FyMmz33ggUp7+7vTr0y9XCZeF
# DATA O/+UAS9xf8k7+zlde0z//fb0a+/sV2e/OP0KT+Dex7j9D4LApNu/Pf3d2X8HvNKjD1/QbX+UWx3H8jkw2byU/f6JOoBo+nokmifn
# DATA 3BNUPNkt76ULmbDKhnzm1sqD3IAxZvBgwh6BiUyjBpiwcoODnwxLC0PePL+FYvmGyIAJKsMhLPMmnDT6mwZYFork+uiVsAOOre5e
# DATA VTymoMtPxSdUFTRPfKSqJKrgBB6xKwVa8m6JYZiyvwboH+UoVxaMg1ruWoJXjre8C7v0SGwVw44ucbfZh4NNA4JMnyWG9lvxYBD3
# DATA sCEf25Zlx02kGeD61klEYdDPibj7V4iWO9XBzWZJvnU9La7lTolwgEs31j/BWK/xlhcf4l8SD80NDe9XPbrvNLhfeGy/saFdqmUu
# DATA GzLM5VNrN9cBucylEVPyMJ8wbCuVBCDY8WwuQ+EsQdcDTt0w7Ma88DdPdanRE0dHWGC5T9UglXk81WO1zI3ptozMZgQexVQhsfwl
# DATA hL8Uin/JrohLZKNhAmLaQPEfUVePM2xYA1FoRx173va6gpVUNamcMxZkQYhjyRIpCAV5iAzAymdankVJma06KoHFmHvZQ8tMwI2I
# DATA cpkMto1mg2NgOgamY2BeCwNz5wFmp5nMBezhmzPtL2PZX5Fh7+CYDo7p4JgOjungmA6O6eCYDo7p4JgOjungmA6O6eCYDo7p4JgO
# DATA jungmA6O6eCYDo7p4JgOjungmA6O6eCYDo7p4JgOjvnMwDGDZi1i5tYl4ZidqPMcwTFzK887kTEt1JvfyCiLtTxVrFXI8Jr8Ljme
# DATA R5bV281qa02GA7vZDIb1+rhcr3t+eyioMws8VqSRZeCx2gr0rWrFtYBUW4lrtbkprt1us90IV+IaBBTXdvOq4tqx4tpqb42rgtmt
# DATA jWu92+Zf83Gt+VUvoPp7NXGtta+kDrR67Wbor8S1Xr3KOlBvXUkd6LfCfnO1vtY7V1kHGs0rqQOtZrvb6q7EtdF+8jpgBUeh1Zut
# DATA YbNWPfabP2gX8LjUofYal4PYUV+qIXbSLVsQu3qTuo32DhC7/qCRh9jVo3q/mkHsGq1mo9UwELteuxd1exnErtZptFvBtUPssIeq
# DATA LKsbenStW/w6i1bXZpszu/9iXLqi07WWLbU2xenKIfM5ld18qc1tvlQ9J8wCXV2VUb5mPc3AREFNuTqNFTocfGpYcJL/1Ph3w4WL
# DATA J1SnvLaQ4aQy1PN0OlVr1lH2LkeMkxUDtYi7tgiMa6/oL9gIm7NKYIttulpjHF/O8eUcX87x5RxfzvHlHF/O8eUcX87x5RxfzvHl
# DATA HF/O8OVYvVGh5NjnSYn+nnzlw3v09Zb+VUBzbGx++srb6vhf35yExGE9Jpkxk60XxaM9Dp3JaqKfmVY+pf9N7s5xmwSrflAANvWN
# DATA 4TA63D5NuD0+wbMm8FvFUDgY69GURwSDO3M6iO6g/eaD9u6A/Qt8wP6i6ofPzMH7zLG1XQ2RRd74NOuERiiyLCCwPKTv27QQn+45
# DATA /efsxOp56juZo/I6tBELKgRXLIxY1HE4RxXxrgL0sBgC5Sq1oZQDM9JCHy7gjeEdDN7RAlCwbsRssNBS/YbuAU3WMU5779DVKUTu
# DATA tfqhyEQxokGpK1C9nWoBZzlRzlVdiTcg+/lMOc6hd6VC4GnUuejBTKYVSmW6qHq4VUmp0OTgvbbhF6y6fW9KI91QnVaXza9afPuD
# DATA EHKLRqY/iU7CBAfqlaDoSTiSo/mhqqDeCAlhTgI70OMwEWEKiXz+PPQ8ZJHUHy7mSJI5BF3UKF+No85lQ22YSEkwxYY7CGzC8PCl
# DATA H4VGSj1MWaVBCWuFjKfh0+rxfEv03gX15gKRQy9iImYJaeiKBAHMlAo/TBTAYDpKFY/R0HQ4mOS+d4JeiOOL0/ZbIvmhvGZNJr5E
# DATA J9btUJyN7Gzkoo1cqFVOlsrJUl3GOt5ojV+bXNX3Y24DbCSESuhJK9hQjt23tKtuWBPxJuDA4txhCA6sxyRCzkGlcjseWD9meidz
# DATA ISPc1qvnIYJrVTFkd6AEi9cJyF7jYOJL7BLCy8+JsH7eRNhcyCLcWB9hiaOKsl+McnVznNk1ZlddVK09fvEt8Uztn5vNeQqz/p7F
# DATA OVgb58Zlo6wdZnTD++t9bufEOAvARNq6ZOX12mhbsVbVR0e6kYvzRiDyG4t41LdGNPQWzy8X+X0ZhmV0D2d89IYXsPVcyoCTuffi
# DATA UyJKHUqSP6SHIvC47nqD6IRd2uw4nhuPKnSw1gjJHyUsVGfG/0l0rJlXRgLsR6pf110hgGshsOjYP8sGecX7r2Qp9HneQz2j1c2S
# DATA 2d/HziBRXdOMTHFlS0fKjYVSJG9m0wNTOppmCAcunm+asr3ARrg9ujoj3BnhK47qFWvL2eHODt9mVj87srFqsNPNgH1gaAu2Cjxw
# DATA OzRWmVZ4nA11SqK0lKmY8lBjBE6h14m9VRh1EPhMJDsxvConItrcQIAo6SIWzIwcBtmkuXppenL2Um7YkMDvolLoWQSNzn3HT96F
# DATA nzxhHyqeEG/q5jvFnSxTCHzaQk7WbkXL+QeK7bNPUM5y44IYyY83IyR1vgpE8m7Ocw+XNlUZQGmTCMVUAKYm0RHlmPHPsh9WkFj0
# DATA nwHmzkp9lmpkyjfSbZN5TBNmWYHguXLFezNMkiVEWaeTvHs8CZnZyFbrPFkqLzGLsmIPZCIRg898OtF+cjV5sBtptvqjm0i2umT2
# DATA QMoovyX5Jn+1iiJd4M2+3DBDME7NTOSJWKFZVb5gMb+9uZh1o1DFbJz+2ZKM7LXgHkMX9HvoYmHkhMJkTchi16scqYWsFy0AUYrm
# DATA pRcJPB1NT0ZLkYROWNkYnSvGIrPUQ2XOG/jQQQ5Nr/hERbg9aTdWiLle5oLl+NEWmHHWX+kWK+gRJZGcRGCx0pAz6SsxcC5JTQLL
# DATA 2mk/DmkWOGYDdRDNlzSeLpDHsXJehbolK9yYmczzoguNrhkfLTVLODT4PsCMlH1u7AHDAmEswLUnbpvbEnpj5XrpPvjezn0wVdg5
# DATA 3SJ03cibMHs7vb9c6X8120aKFVaNCE2zkTGMxnE6Y+1r7z3uMUP2EozC5Aiy0lBmnKSaU38yTaR/lbYinesgBCIZboEraZfrU/Xs
# DATA d6s/2LlbVWMX2VeQ10dSQzVQ9UNNsDZNUta90V1OtbEodii8LXw6DuI4KErFt46PJnD1yERUW5hwrLA0OIzOZJawXj31ulLMHI+r
# DATA aHs7JOy56FrfulDXqmXdYZj0k/AEDYR3J4zigbVQrZxr+g5lPUQhtoVS5kD2Xuwd257BjIYLS5s8vcW84rHLz6xlq+0BvSScIc/5
# DATA SKjeT6E9ZE9WrltTeKkSvVmA9xN5aF98n2KGwOxFNNrHvTSPwPzq7IvTL0//ePr47Ff0+efgWQJb+Uf683NwLM++0BfXYTG/Pf0D
# DATA /f+r06/P/pZxl2d/zVDMPwoSk4P+HV35FfMzv2Zypnf2y7O/AUDz7JdMx6SwT/9w9ncUxC/p72/onRQCbvo5/fB7+pnu+Wd6yePT
# DATA b85+7TCZz4WjFNvS0F2pblHVPA46PRBfFA9hXZoelPj7ETa7w4vaA7JOgVqOQ/ZchWaKYHyuoQcvXG9Y8d5+MBvBfKHOFIWFWCuD
# DATA JlMH3srPfHNE45e0RMTPETRtH6ruM26aoLlSKNfH0ORKae7C1kJeU1cewBXiJlXteGpuv8dfPYh2LUYQCbtKgGacSlTgPZSdjRHO
# DATA /IbgBy2juaNn7lJ210DO5FVSXi2Px5jqIjRTAVT3NI/4iFoP9ZiP9XvvR2G6UMu3lGMLQKGYroCSo77S+J5T5gx583gUKZd1wv5y
# DATA MpD6i9EqTnO3KrnZ0im2tadF1NwtHQ6p6eyC67ALNGvzMubAS7GcemOmwNVbAjsZAheyA27ODJB6WcgFG7f5rLWp6+BwFpLPiYab
# DATA mtmFJjJF+KZWKM4y5xhOjJHicdoHaTi3eOnZKP9lAD79NmSG+HI0vjK9H8178HvviuPMRnzLYqDIpdnwPxY7oY99eVCNgkINxdeT
# DATA EPlkTc4e4IVvitu0X1Z+fLTzNOV9ZB7v4RJbRDsVaVRCcsUfpWidvFGC3VahWUZz6E2H3nTozWtBb+401uw0BbqI0XyTU4DLzACu
# DATA agLg0JsOvenQmw696dCbDr3p0JsOvenQmw696dCbDr3p0JsOvenQmw696dCbDr3p0JsOvenQmw696dCbDr3p0JsOvenQmw69+cyg
# DATA N2uNer8ZXBa92Ry0Bu3nCL1ZWHzeCb5Jocc0LHo9kRnrcF72lkI37GQZG9RFh4p/CZp5fmGnP4jaq7kMJmBQG/pB4/Ny22v4XuB7
# DATA frXDf2qNcrvukX1c7tTKjXKrU/aDphd0yq3A81v0pZYvjGa73ehE8o58nIN6kMWZ3pfFuRlkURayqFUxGrVmtIqybHU8v9Eattuj
# DATA sl+l6LU+71Bkm7VyQD8022Xfb5db5Uaj7Nc7hdriR73ILzAPu81wEAbrmIf1dUmpS+x7KsYtC8JYt5KSr+P9dq/XXUNk9NteLWh/
# DATA 3m6W65SSWserUpranh9UPy9TWdTqlELfK6AVw6hVb66NW6PdyuJGAVvZ3LFqRjVPi/TrvXrzEqRGbnqa1Cit2CI1Ulx6nV1Ijbkr
# DATA IDUGUTvqW6TGsNlv9TNSY6sf9EOL1Og3eu3atZMasbe9vM2koQHX8nGJbWwe0paMDSVEKgd+YUZcb3/Xw79kanhsbmRB6PHWWmKU
# DATA X9mc3NHrH1jxWzuX4BAhKGz7/Ku4m+cg2jQ9tAzwnCtUlfvFwIri/sqgkIU8aVCe0L81+Te3WlVvGGxkq/HdtYRHMRYpzTLny5ZL
# DATA rQWs9QjHjajGcyuDtifX1wLJlMAuvp3DKRQNz2ILkyHHgXQcSMeBdBxIx4F0HEjHgXQcSMeBdBxIx4F0HEjHgRyEaNy3/bLwFGXT
# DATA MeCPZM1o5OM9fd79JFL+TMY97ilcJC7gCQkKVfUdbPTb8xnJ2BsL+zEXiJqrWqHIlfODERFZiCer4/Ry1N6bxVEv0qcRcUYO/sMu
# DATA yiPPgcxO3rjT4e50+M6nw4tHtNxBcXdQfLvu9jNzgPxe/ECaUInGp8kSS/6xHLK0wTfmyKMlmoomM5JDnXj2/uqpZxwF5Z5XnZ0e
# DATA IBQ5mZmGo+iC8tlG1VJcj9zE6ebpGK5R+5y3U87eRTmbd5RwVcSHzfehv8RtP6a/WzSzaVCcC/7wQ/n4POhlmzy4oEjkG5tFIlVu
# DATA ikDkGzjFOcCxbgxKmR4kNst4ZLlTVcF5cJzOB5eVpjxLCHiO4oGcYJ7OmQKR8tAEFxSC8QYR1aMRDCKasEzl4DGnRBNRnkQ787JZ
# DATA 8uaOWfK21gSlMVlnyBvhCLoCrNXL0aXGxBfMmWtZwmFZUW8A7zI9jZziBRKe14E5R0Mz/lATJOsvlpP5CGxyFRmj28EF8+XHm/NF
# DATA WpSqKYs+WyZZHZmECc1JvQnNaT30MwwGhXQrFiQgM5DBf2DRcJWKJkIogyBByhwR+jxDf3+81MbNU6wj/3nHOvLhdMEaFj9dHGX5
# DATA odWmZ1p9ejoeYNMIMA3UCcwwvUKDYJqRwhj1ydSgwaxHGTcaThc48VbxPsaEgLUVWClB7LqjUfgzI9TxhOqzWVd4wfz5cIv2rO5U
# DATA JYdofu3N9CXJoQ+T6THqAKWZZjdHkUHH8iY5qjThogcVjrsTbzFBcnUPA4FgBqICyzSC8j6konlx+Sm2m492bDdcqZVyi4WsZUWG
# DATA 8XQB9fEFlCpGYjwkfEYW/n5Qsfp93bNAaTmWrpTNMluIN5TqQv11MT9uVsr2ZVFoyMxsNwl3k/CdJ+Fuxv2Cz7g3Tqafack23sdi
# DATA drQIlZV3tdx5jRp0sYT1/ksk12yra8tWSmtzqFwIR/ytKH+2si9SKkxvip1D8rLlpKdjok4a3/nhyrZKPclfVZezHuMvnJrc+D7K
# DATA kb0An2DWCyuO9al60gRe+xeyh/joNA83z6hu3fMk57SjsK1ntlRJ9c0ZDmYD1RZD7T/+4e+1GcGvHAYiZScWpDePRiOeuijQhCh6
# DATA fR/2Z+odiZUVzpkW0YcKG81YhotxVxdX6CXD5Xw4VtYsG6w8NziK5Wex/FiMDNNmiJpZml8e73mESJeSRi5RbiVRJjhn1AD1CrRg
# DATA hjJ0xUmYrGjq5guUoUbGcGRi1Usoq2UF46w2Z7XtbLWt1De3duLWTi5hsW00Dq9TfJcBTQOlo89i7shrXojPafA+fUH4bYYAzvl5
# DATA 9lrLytKJ2IpsW/Zz13JrGrLUT5ffof6Xz37zFW+vNz4PdK8fNd2ZuWBWGOSASBEZ7+dB9zYyvlrxN6+/qA0FdmTl0i6xNQ+b6GZX
# DATA THw7VxldtfGCfn9f6//Op/Ncldj77nnRNoGYaGdXzsnmqhXv2tZoK/PVLJjJrlRe5ZIqH/EWD9MUUgsRhRp25zU5E6zirLYn2061
# DATA 7JL0P7GgqmY0disj9pYE8YTwJ7GtGKWVdQG2KvWPUrO/BI3PGLfvizPVKDUzcvhkGI+irJ+IoVY7x16dhCVvzUoHteYoE29meWC1
# DATA wgkTVzauyNY3MnULVUDvtPL6CtVnegOtHYwu1ep7KFWLMd2P7cFZOKwn3Qsn0A6eUQJinFMMkxkv9LLnGChyuCtPhpEY8FnHhZRB
# DATA aJr7NV7YIqOj4imYHVJohKbTxYy6HqUfnBeXvsX5/rJYzxaEi+foPIewOVz/wAyur85+IbwrkLO+Pf1nheYCnAssri9XCVz/RLc9
# DATA BqBL0Fqn/2qFQ58YsPUHukdDtr45+/XpvxlK1+mXdONjftfvzv47E7pw0sE7/e3pV6f/SpUmHDng1nNh/7Nxb23dACowmQLvOkY/
# DATA wfXN2DFMak0hT05dEqv3Uc84EdXvE9YNl6ULLbtdUtzQIzT2YdhFPyWzdVHD5joDsfNuhBnCNtjWJ3SXiZBDbeVM/6xnuGnaVqFU
# DATA ro+1JbRvw3/iLdnWW607f5pScesb8xXsKhFboYCtNFxBLRBKYhxe65ziunK01ochGZ34mWLdqJaq1SqPGpQB1EVVvA9pADFWDxMs
# DATA eNI1DGdYC9Y7/+dh9xCRFBx1aiAUKK7oAQ0EOFtQZGidW902myn5xvO04FnnJsBxs9zwftXDu2ZmXXxUfzmceTc4ol/1gL7TeL7z
# DATA cH4jo7nUxlzSbR/ds9SGroORlUs4I35SxWy3k0mT7jBVi2Z9LJp1YZmH2ElcooTGQPpQo4kpCaMYLKlJX792EMYj+Ct7IVhFzBbK
# DATA JwujbWgyekwDnF5gjifpDEmCi5RayK60rCxk1gxI5X0Uf6Y08Vb0IdU5uFfoIp8p59Pm7N+YYIWP57ALJkTNQnHATvuMzBKzIDVn
# DATA xSlF95ZkvD2Apyzuh+okeySGYZRiH2KcDrGOGcKr0RPuCtIVD7ABsTeMxqHHO9+ZwjXjscihtBxKy6G0rhGlde4YtNNUZ0fz+eZm
# DATA AZeZBFzBHMChsxw6y6GzHDrLobMcOsuhsxw6y6GzHDrLobMcOsuhsxw6y6GzHDrLobMcOsuhsxw6y6GzHDrLobMcOsuhsxw6y6Gz
# DATA HDrrmUFnBfV6tXFpdFZ90Bq0niN0Vm7VeSdwFmcsx6XDGSdopqqfk6No+u18htc6nc05Xq116qsgp07ASCoVlAWXalXbnU53HVyq
# DATA JoH04oQlqNTLmhZbqsbx5ANz7TxNqt+ptZrrnm80dnq+0+00u+ueb9d3eb4ddVuhX8yEcVCveUHQLFPFbnS4egfjmt8o+4Hv8bWy
# DATA XCv7fq3s11vlVsvz274dNG8YLeC52v12v7MuBxkXVqj5rY5Xr/lU4fFqrzrsVAvBmbxbCa5zCQQWNyGNwJLWaCGwas1mtxVcBoFV
# DATA jTpRaCGwAgqolSGwgn61X88QWEG76Tc714/AoplQmX7fadIeBDRW5v1WuZFGRjwdoscH5Az3SdtwyvjUCdYBJNq1si4QbzF6WHCZ
# DATA WGPAyt1hwew3pnhbmeLZA3rULs4D1835tJewzV5CWR2En3DNYlszn4j8QoDMET174qMMuewJMwyuWbErYrjWenx0Rc17GDZBu4zz
# DATA WEUHfmNr+sXfz8mn/IuaSA77FXNbTzY/b8bpc16zYQq3GetlKvhOOK5tlXfztL5QmdfVycXo3MklR8Fxvhzny3G+HOfLcb4c58tx
# DATA vhzny3G+HOfLcb4c5+sl43yhLqgT8lH/0KZ+zbFkyhmB1N2Wuj5dJL0IFYRr1WE8YCNTNcw7jSoMnvkQsIK3k2SKOL6lLC80LzJ5
# DATA qI9OjqRPNq+9XTCmrTkBm7AlTC5KQv/CtkYuh31hjplA6Dt1FZ++wnaNmOfeO9nRf7Kjl+mavmD/8BHb6A+z2GCr5SCeUHYoqhnL
# DATA iCrdh2Mr+DfR+VBzhUu1hHOM41DOUHGp461d7FGm+SW/yIqfEtSlrgYnoT6YGvvUO8GZRWV90m8cQarWnPs4tVPWP9Ivr2+zO7gM
# DATA qXyydN3OUrb/MBcZEaMycdAijepNOA2IeIjVf/jIGPOfvmICryBu9FZz4VXqq0Bho2vU2rNjkLfkRp0bfPaomF6VXFPZtrYXTue6
# DATA wtstGJrM4fUUENvLkmd7YkP35smIpnx/9VfyFZsB6ev+X/yFfKdHKU8/feVtRjy8sv9wg+WtjG7qCtP5PbbY96RQncS9U1O4lJqC
# DATA U1F4sVUULqpu/1TVFYwDVlIkYn2Wkvs8RHW784GW4eaU8kHWBaQt480JeUuf3c+UBySWeGjbg/e43fI2LywKbXwqlx1iLFhtL3vq
# DATA FmKqdQj5aOxGgXtDYlJSCNSqt4vbP3NiE8/B4Wr+7xWTE/KiGFfNTShqjaylJlxUJeuTJFamWzxhViPZbjBmjEqW0QFh5bIUFvAJ
# DATA hMzGC9FwWLKfumQE9KUyqsrDFQWjZCqK9pamBzQOQrbop4M5w5WSiN3oTOBSwC029D1eGGS98Un0gH28SlnjXI7Ri3FO3oTgjDtn
# DATA 3O1k3BWUcpxmltPMuoBVt9F0vC4trXdFsIkqtprLKycCV/OM7HPTio03IXKvPAs6c3XSX9M7MbTiuL4NquniKcNldpblBNYpI0cj
# DATA 9mgzAAFrxTy6/QVcTIfo0+TTgbqgLGr5VpI/7BZXt/3ELwWl2mc0KOoYbZCUV041ete7/ImrbB5BbG4xfWv20AoBOGBkw8nU460k
# DATA W8DDdTG8wT0s3LkCCt4oJm98WFnVeX515DHlEXkpZSOtkzhbGIGzmbSakpIw+8/hcXhPulilZgbCinaDopmofGC9t5NJXgtNVLNC
# DATA QFpsl5zSx6IBE6JngkgaLZUj1DR3KFyJABc9fYLTXTx0suaU5f6reKa4MCKSjbzozReKwjSKx7jIG40gWAWROKZdQLsr1VEpVIRs
# DATA KmKbydnUQkor7zrF3FKv8BvXoZrzmZpzvuz8i2GhZsOMM1GdibqTiWrbIs5AdQbqVsPzaYu9fpBrJBMMdPN4nEGZ7skyKQugliwK
# DATA oKTOe1vLIEJgEcd3OLvodzSV/pTHauhyslpoeETxwpazydLoQe6o4MrRNbEREhTVAgg6ikFAjZXafcT6lug81njr1InjNZaq7FFA
# DATA BeNPig6kLBn9Y2ZcmSssPQHkfMThqNjJnhvTLW1mFZmNDwz9kc95u9K6w3SJ9lMrJiN2DmB0RMco98XbLEy0SO1L3nyXpWMrGEfz
# DATA dUvIURofcdrf4k9bbNc8G1x2EtgGi6KZbzIbc2WM3dXSWC8BYNe5cUEA+8NHmwnskrFCYMckLtKMdOW0X2oS+8fYMkopTxapbPfi
# DATA Gjhh7VQlpIs5EMicegU6xiaMEBsovO6CDF2lmBr3Kt5bMQusLlho1xvHKc8eZa8LtisxRZQ3gcg1bq28MiwkBiCI6HWJ4rM9Mdq+
# DATA UIMumMH/8bd/2JzDudooGc2Srkkkwr/wq8a9eG6Q9/xLRl9i7VsyqkVLdTrTp+7nVNsS1vHF4dV5LPb53QEfCqe5wbgbHy3AfVSu
# DATA 35Lu7gQVJfTHkIx9lvCN+/ybTNivIkcvWVfH6W519YNwLFUBUtZZ1kltwRQHCrayz1dUbaFTPYrmQGLJ7ibztMcYD/ReDPpYAi0r
# DATA tK4JlAHRIMj6o+hQ70lFoTYomAby9Kvff7lQ5RPWGceeUvH5IlpEOv/ewwwOkzaaQGdKzCdhzM4cvqCOm0cAQL8lDZLXJKTipFlF
# DATA 5YCR9QMcLeD8pAycwIXEAc3lKWB6I1AUaahEoV1J1TNd+wUz8t0tdU8NEpKHxRVKb56ExzRunlAadGZ+pI4SDJVAdijVMiEbJuqn
# DATA yiigXm4yZ3AcwoJdIvMTasgT0zOoXnVMvUbKc8kYEo/WsmoGl5vHSs49ovmvVuGG7fdU8/XjXfP1YybwWctVON+YtW61HJZER9gP
# DATA LgdEKCGpGjIw2mTq9UbyPGVfRWYZRoMB57DdD4TdlMWraYbG7h25R1Vn9KZi9cXobH8qu1kLGZo3EmTPom0kmCuSPWTX6t2FemLH
# DATA zha16486ot5wCv2sEP5SKkldEC/FwpuN0aOSiGyC3j+efnv216dfnf7b6TdnvwH37uznQOLRf789/e3ZrwWN97vTL8++OH2Mv6ff
# DATA nD4++80qUc8Oh1l5P2caH5799uxXeOr0a7rIvD1B79HfP3p0y1dnf0vP/ensF8DpIQbdJDopG/Te12e/pL+/wc9M3PujQ+s9D94a
# DATA qWk2b16mnPdjtNKJbAsGseFHxjcjyvcwx8hi6EPphy0FWd/A7/f1dpIk6sUzZXOlC/RH3NrHUxbr30rSe1PiZTUgB9OzvTTInZvm
# DATA 6K2WyfWh9KTqZCuJH0lVEsmT4s3oiaw1x+jkWmjZvKN6pg5dUFbIhBFvG0eThePp7VBmV47UE7Oe+3LueuBlFr9ZlwwI3buJPc/d
# DATA 2MdZt0TVdXqioD6acM46a4L+5UMHKLR4PMYZHcCEqLANjPhC9W8LBrjYqJ4WYu/8RDjGnhvnn3Cc10i9Sw3vL8kCzI0M7dcwsu80
# DATA sF9kXL+ZYV2qZDEHLLTe02w610HSKyZVL4qISzVkucnCiJjaQyLivzImlgSKJYuzssYqShbH0Xw642eilA+0T8lcmg+n/XQXTN5H
# DATA yENZxirGiLIXHgLeuEvJH8fYYDIlqwx7tmSgz6oLvTNMFwnAYCELjFImsz+/pN32SYT2wylacsmIDo6QAOFYYVKdrgxpOBLcVw/O
# DATA as0zczQ8R8NzNLxrpOHtMnrsNFfZ1di9Ubv9Mmb7VVjtjornqHiOiueoeI6K56h4jornqHiOiueoeI6K56h4jornqHiOiueoeI6K
# DATA 56h4jornqHiOiueoeI6K56h4jornqHiOiueoeM8MFa/RDLq11mWpeINBJ+o/R1S84srzTmC8HPWt1rGocbVqzVDf/FYrz40b9Nod
# DATA lTcUwZhGVhNELQuiXq9mZRMIbU8OTwWdXHitetCr9VYKKmj4XhAEw6BVPfbr9c/LTa/jl/1aw+sE9KdabuNLuROsKblVNF8joNAa
# DATA 1WG9+Xmr5bX8cp3qgV8/hzpnAlvBxAWttRnQtsh9FHmrctYaWQbUcu/9Tr0XNGvVlSjXmlXPb/iflymtdaot5ZY/btQp7p+Xg46+
# DATA cukE+MElQHfcKjToThqYBbpr1Wu1en0H0F1/0MyD7sJ+p1fPQHetZqPTbBjQXb/Vq3Yt0F3Lr/n11g2A7tCkytvtDY+HF+vWIh/u
# DATA +xH1AnFYkoALi3krqLgaL5hly2X5oJXdsuKk0jm04ogs+PvtsNZ54C80qHrse6uy4aSeUUtga5Nu3KqrkTRmeR4hp8IWdN36rQJF
# DATA ot0qZm1tzpiBT69+VbfR4HaoBddliji0m0O7ObSbQ7s5tJtDuzm0m0O7ObSbQ7s5tJtDu71kaDcb5ibJ5gNbtwWk1scpt1f2vyff
# DATA eMmRsVwKeTadhyO5Hy3q1ffD+bDCM8k9vrj/KuUAjqPSe5QTbQaNmcWMb9/LveOWfKMfU+5F5tN3sB1vz7dD+UQOk1mBFN9ZCIaf
# DATA XTlypgliMgU0RzrcIWp3iHrdIerCMR93nNodp77oceotwrfXdcxaWgHbwdBrl1VWc8z6KQp53AR1oa+OZ6uaga/e3tG+krTVzW7C
# DATA DoxMAF49lfVN6nvGLMizGMYxC9A1FLaBff+y6IQtFrwWVfE3C9/KeAopZjOsoRhwqFry/5zo6udNfM0FE2G/uS7CbSvCwe7x5UEV
# DATA lDaOB0eTrpwTSfVQpturvuc4ECsx9K0Ytu0I5qO3kffwpmpRkRENen5xD2+ylcfDGAO8MDnRB5LfHUBlE30IH8NPeaBD20vJLJmV
# DATA 2KdJrXQEr/9o6UFJE5UsBi9PjCLx1gudS2odnxunZqhC7FMQFCDMnKEOsDeF0aNC0sfBmT/BNTlK51h35ykVSzCN2SK2RABwGpwV
# DATA GHkZtY+TZJ6s3RzaYgAw2dD7pdNxpDui92j2cowZ0pABGNy+e9gdrBKEaGd9zfmAhhfnYLGDxDpLdrsl6+zWF9xuvSgU9qnLA/GC
# DATA ubUQvGr0jXKSgEz9SVl0W/EPunyMFKbIVobqU1cVek4UOK4Dm7qigHTV5NQ1alLr4am7KSEW6h+y2qYpsIj0GwnSqoZ1Vm3PFKR5
# DATA T4+eCC1SgVNpfirbYhHmWf1lTtIl9LBRYjFW9hkqGH1II2UoITCpSXkDRaGT3+EbjFFSlODmOH/EYq8S5YiyWMf4XTNRi3kOSFEV
# DATA PaN5nJRYmZ1jo1XZcxaaVry38QFskCIosgJwBGNLtD/Ewtz2WN8DdEXFmrcpRX0d8be1xFWfZreIDSWBc6/EU76St8RmWVF1Qo8x
# DATA nx5FULGqeJZRPWVl0bHHoAJFfdkUXf3C1Ri/RAI2dp/kLE1naa6zNHPjlPOYOo/peQbq0xemlBikSlkxmU7HrFLHDSKTpxyNpKms
# DATA FUmsqHpeEmdFSQYj6M6hGWF9mqlg7FnxZPVOtSteRrwYBewdthKUuqO0SbXcyGGi55sxdhMu4HCEDQwikO2gYLtAwcTisk2rTXca
# DATA PzfTXfSXzfdrlU7OVfV5891axjNvfjz7GLEs/y7IcfEP/OZmlIsuDEG5/HASUWcyY9diGUcWtWWI9Q2/4R3ZKxlBvUoXlBvxk0gR
# DATA yGgKgq1yo2WJ7Hbs/e1SvRjg6xzjJULGHpIUax5yqiPlHgLG1kmYDkVLVVvodGk0Sq+Cg3Mj+ffxyZTzr0/j1Cyfe7VqPvfqbSv3
# DATA 7vFCDZLNfa3KJCiWAug8ZzlKkcaUu8QvPIqAL8JmXU8dwhWh0ivIrVwbvHiGNTZnmNWgJc++T30qxe6dhKeyM5nAZPkWFGpdrdWw
# DATA 8m0OU4qXydhwiieLOYYciJaO8hMrHjEY1kM1j2ZXioJnJmHH2NE4egbyrnmBvHsTVSARWYlsfTCXfYVqVwuqhewr8VSaTdQjKYqU
# DATA 5qmilApin7RG7EfvJ+EJtvLqpQHWm82WBp4kz+w+/IJZ9v7m/MpGA4Xwm94PtXWtM+kd5lQINwLoPqEXHpPNYcx0snDvU8MbKbRT
# DATA n1WHx9M+k/y8IdaBvY9EKJiZVrhilk/MqkxKAz3lOmvyokVfRbbZg9mFa1qwOeOygVEyzjgG8gaazsN7uKq8LhPPb1MN6+u8Cr1a
# DATA k/cMUUXFtkB2IdB0STlixHZjjDzXtal3tIgV34u5scp7w2Yjbzl/VhFeL4pDIsN4DeI5JGZtjtf/e/r47Ben35x+BcbWY+/096e/
# DATA O318+i+nXzF666tVYNf/pJ9+e/otGFtn/w23eILkOv3T6R/op6/Pfn726xLCoTAprG/ot3/zzn6Fn8p0x2P6/Rf8psen39Cbvzr7
# DATA gvFgQHYpAtgv6Ou/UYD0k2N2PQ8ulQzqhy5zbPOApA9JY/hAqUlqXGCy6M1Z/V46FMqwaC7wxWNM/+KxuCCl3cKFOsDpc3AAoFDC
# DATA T4HDyBtRebtnT2nkT8PRVozX21gZ74dLE1PH8bJ9LaqDuGmQ15pSuT6Sl6qF2ZLRPVUtRzHFM1kW75faqG9+N1dJrxLmBZehisn/
# DATA z967NrlxnPme81qfomyHo7tNAEThDlJNHYq6zujCQ1LWzkpaRgEoNEoEUBAK6GZbVoRkzZyZiXEcb+xOxEZMnN2JjfNi3+wLjm0d
# DATA y7Ilv9gvgP4K80n2+T9PZlYWbo2+skmmbJJAoSor7/nkk5n/n2jhy878UMfLAb02K7pzZ3rdD1PQQcqCGAOSqrssQ+XgkvMS9DbY
# DATA CyQywgxVMKeI4fk5xNeC91bU0bNj6t1kei3OKZXSBbLX8ZVxtT2z2MqeFtrr+FQ4tJczB87fHNC0r9NZAS/EastlWQAXYQBsNP6f
# DATA cPi/nNFfKuZCLljQryvWqC6CA7aQfEBNsTaUMOd9fcpyXAOhesVJmE/n2xO1NYK3QLBISBSMzZt0UJxyWXBCcSrXwUZksAfs64U/
# DATA CBtwErjewnHQzylLjga0qDNF8YUdLkYYa2OqIbyG3EkxTxxhbQqYHSMwDyhQcXnAOUVtHK6ZaJinLGYQu0fWxSQahtpRxctnCB3L
# DATA 0DBbcmKz0IvFDjEgKEcJc5QwRwm7OErYhkPORnOgTU3ny50GnGYWcB6TAEcKc6QwRwpzpDBHCnOkMEcKc6QwRwpzpDBHCnOkMEcK
# DATA c6QwRwpzpDBHCnOkMEcKc6QwRwpzpDBHCnOkMEcKc6QwRwpzpLArQwqrtMod/vlUpLB6t9ptPUOksIWl541QYXa++FWv7Dd61Vpz
# DATA jjZVo96xES6jTZUbkkNcRlIGFVakFFKW72eUeubLruTbhVfL5L95Zyb0atO/wNCbtTTwSjMTuKQqDdwv12wIWCbwZrfRanXnA69V
# DATA m+ceegb0VhEWm0DK/FoKeqs2MgGE1SBolBeaBT3u+X5jv1LtlxqeXz+GQLa6TtRPASDjxqYBZNJuMwCyatCsbQAgy1wBgKzaaXeL
# DATA KYCs1q6GjaIBkLW77VIntABk1Uq72bxwAJluoGvhUwW/qilkmfvN6KgXCKqb0MayQWjeWNqP65xacGRaj7awKLPkmU2XBQo1ZYGU
# DATA bMdDqbBkTdhngyjz5oxHQSwDPMfzF+NN8qtkJ8CkWuKRLBmPpGTK/DLLkoW+6sILSjf1XIt6bz+1S+ai32B7bhkXrdlsZmloWGVe
# DATA TSnLlFturizWWDvZG+d8D8Z96DBkDkPmMGQOQ+YwZA5D5jBkDkPmMGQOQ+YwZA5D9oJhyFAXKJROP8yFvEzU2S3m2OnOn0ZkdofJ
# DATA 7kef5OBQ3Q932YLNoaO9i592USVvmgrNp8tgHY23dz6Putvy0M7nOmhqoTBBgmE7LAzJQt3Jq1fdtIO/yarO+uDGtkRv5ya6go+3
# DATA HqTH2DqCE/vCmuNgH6F+v5Qijn2seS/ST09RUlnJgybG423VW0GfWNJPCRh2ru2O1O795Gcw7G5S+hD4y/Tbzuf89O7oJp/JoDjR
# DATA jz/iaxSPpanJJNhk/U2T4Tel1mFCz40+rWGU528ofWfKe4WE0yd/jPKz9wCHpLLnL8cUfSZ4UH5EsWSf2PI3v1j9Oia9tcOov71N
# DATA Sc0jzTvX2bQF5E1lCcWEkmzqBTUkTn2B3bg7n6cVxroscbfvo4yzuXhpDVKxRK5KDqmxYOfzNMNQdCjOiLIxelmR81jSDemMrl3T
# DATA NxdGUzJNPlcxvyF34pQd3ZfjiNDE+kOcuvuPL/9FnWkENi+65u9QF0ORWAg+7++sCRvHI+2w7+G4JC9/LIb+RVoXvlB1hCeTuk0u
# DATA VmX1wM1M7b8p9WwXM1hd9awbcqVqMduixtOhSAkLoY+rA7cyuvDKOgM3bfPqqTHOkB73FJev3V1YNT/Ngbl+Zl2TuAeV1bQ9qEQh
# DATA KjpJZg64JFp8BiXq03zI9Km6BprHZKzYyUSagj2IhjRdXBYoVtLooXAukxwzxulMnFJnwulLPP/6EiclyVwF3QleWcn469fjZN7F
# DATA IXgQOSC+qg9OB3t41SQexGOama1lylxF0Ypn5wj3RZBmFjU2zhs1s0zE5JSsGS+zRCRVmlfYbvlFLQ0smE0jJ0YvU7dAwFPqSSry
# DATA YQu9PyKrLCeuJ9GyR+SN5S2refEIs0jA9YT10JuOJyz1Fan3jmjkH4p+QqykPoyI/Rqhj+OUR5+jI/qZhuNMKGdCbWhCzfWvTrTL
# DATA iXZZw+9K4+sqiHm9Oo3A1MrKVhkprzdFF8puShh5RmGMhnbQizMjlCAE9ABW8G5DxAZFx5o6gcyFFXwsfETNMehHXSjeQHQbzgeR
# DATA kBqGYUdjxk7KTzERVcAHJacNafXcEiUtB0/ZBJ4yiKXoWO9efV4HRBmzG00k8OXz6rux20e42Xf40+o7tbmj+EL8+VlAp9i5d0KV
# DATA /AYMx9U6+WlZZFgW7NXT4vg8K0pHNoxf43i610sbw6cMe2cJD41Lmg7JeGQtqnTDNNrzfhyxtlWbzUNPn6CH1ThlsbkRy/fC2KQ4
# DATA 7IWT86AMnCH/qifLv9fC5JHHznYLLQBtXAV3MullyThxhSfMM7RNh4Og/4jySssHcni4bdoHpptRjV445DJg8TacgvA607EW16VB
# DATA 6nyYFmkzPCmcobQ+39JWLfn2Ko3xsu+PmTrTyNQ+ZVtRnQvDlUKGWD0agmUhecnSdLKYkCh6V5hMCt7fMBAjbPeG0WfT0CgoUiWl
# DATA CR1YCZMeph29gGsi8nWiKu455GbaTZ00L4+pg7rXk5z8kOoOqyBqqWaDITWZRGnkKsQWqkKNGiQ8WbjtR5CCnDNlVe4FLLuokH/9
# DATA UE0yOduVhpwR9e5mh+Gn1YJrJ2vBrwZ9tiPUVCG0WTQwDjhDkukIEzBKYDBuHaq5QVt0FmWnc8HjlRrkLsuRjxXbjXKtG4YQUcRU
# DATA iyyKMBmF7YiJsKJ+OT5kPUMzCR+GB+eRg/bYd9IKWFyfhelQqmArqFxjc1FTcGnaNeCuDZ29IvWYaVg7AJWHMuqADGyY6thB4fXI
# DATA IkT9QpaxCigLH1Klhg7kPraKqT02Vxaq8hy5NtIgnF/D+TU29Gtka5pzazi3xinXhFa6QC5Mo1xV2Qz9FaY4VXPj3XjqrIx13g1m
# DATA Mq7k2PNGb17mwO5vdXJRXzOTXt7VYI+c5oqe9XIupecjsTOEvsXdrpgGQUfsgoxDgne10M9sI5leZ1ttT9lRfhHdwoe8oR+vkEip
# DATA p03PqL+beX5Zjm9iGBiTcU/GC5+5w8VB8FjuKMo5uXDER/NW+054kwynxCrTjaOqnjZR1d9NVEvHRtVvbBxV2faDyPKn4+Kmb09j
# DATA Z66Y+FWWRc+3oldaEzu1Kmj8WXIugKd/4O1d532KAzKx5UY2P8aDWy+LtEKahTgWYtfB9FKmzo1ocJ/IcdzrEkRakY1vxmof5tIK
# DATA B46YRDQZ7Fimdkbh/2/JNm3rCSpNzLsYJQ1IR6YMBwEN74DtjOhRMtAwA1NUoHQWq4GUik6oJltCSTV7fy2kJYbkuJ9nmCXv2KK3
# DATA dMDDjIUmCi9KzutEv/hFhCGF3SvDaQJB/uSQbN94kKReVDtmvbA/OmbheK5U08Vj26+aLgNL/sueLXr8Lj6kJX6qwGQrlzTKcGJV
# DATA H7FhucReDKvcYh1Ox2QTk0ln0w7/G8MLvwFtMMsgPPo1/l6kHf7r7AnzCP80+2H2O+/o746+nn0/++7ov9CTP9AnxS1kxiGIhRI4
# DATA h+wxEPEJMIpHX9INvz36J3roO9z2w+z3FI5+8nezH4BL/JYxiBSkYx4+CzMMU73SiQVXeBBPkKP0TE75K7nD0UgMFk4ydGeJMFlE
# DATA d6kUhUYAw8oQPKgn1UbPKArbNBtfBze8p7cx0ADAaDWHNrQmE7rALhtuuFAqF4c2VHVE3wbOhibu8C8L92P7itXh3o+7ak/LuaMN
# DATA OQIZsGGUcGV3WMPNiu3csYavPx710csE2hkyiDvTfgDyejxhzZ6C9yH6fu670n1evPiFjfH0rNn/RHGYDrinTGQbFFwo8STQa1nB
# DATA UNAxC0DD46vgaqtlvmU9LZzh8WlwOEM30p9hpNfcwtMM8C+Gp/DSBvfzH9s3GtpPOLJfzsAu1XIuDyxm4dNqORcBJ5xLJVYAQAJS
# DATA nL+obSVWn3OcT1AgLk0FlQNtTW+iTlA8vPlathVriW5YSUP2is7n24ZEQuNlTWOXTOI2rzjyeKxRccyP41rSobn2MDHRD6fj2AsG
# DATA jH/jIT8ksyFqR1gaz9gEGQsgfIyDxQi8E8IbpXZUq7VCsh6oON8NgwQRYtuuPYErRoxE9uoIpU7W1lVRt6aHUr8crdDRCh2t8KJo
# DATA hRsONRtNbTa1jC/Txj+NiX8eFr5jFTpWoWMVOlahYxU6VqFjFTpWoWMVOlahYxU6VqFjFTpWoWMVOlahYxU6VqFjFTpWoWMVOlah
# DATA YxU6VqFjFTpWoWMVOlbhlWEVVv1Kpdo+Jasw7HT9sP4MsQrnFp5PTCqs+l7ZL+7nm83P/Hq+XPfqVfq7V66WPqs0vZJXK3nl+n6z
# DATA mcmltt8qt7vzGDsKq7YUY1dZIBvKST8B+DWzAL9q2Z8j+FUaaVnLsbWU4Bc2wqC9CE60+ICNaib4UrmZDb5ZXhm6SWYm9Eqxuib0
# DATA 6qlCt0uk4XuVSn2/0hxQ15qvNPcrzY1z2l+EEdZ9r+rXe7VqdS6UdrXdarWXoihPjh2UdqOxg9IELexgrVNt1DvHYgeDbqtby2AH
# DATA O/R3p2RhBzu1ar1qsIOtdrvSqljYwVK10ihfOHbQbFOD8P/eRvP1Ndw+sW+9BbtIm+NzbzMDpZp6vRlSdxMFOYnfUoBhVa3ElRZo
# DATA fVhYXHjBnNvdNhp1gWTn3WTueT7sAK8mf+ww2TrdOIeq2nRCpoiRmw3qVjBvqFjYwGxk7c0FekRXy17FZd5eWUzJJq0E3yf/pf7Y
# DATA M+71xMG5bM3N58kas2VtktmecMBBBxx0wEEHHHTAQQccdMBBBxx0wEEHHHTAQQccfMGAgzbfTZItXgwhpfFRcUR/52eN4rVSMUcz
# DATA S/XTARfhjkzZNObrdTkkwwfd0Miu8a/g0rUHCDj0/r//w2sW8a0ThqPCx/TfELQ1CvfWbvGVj7c+ZC11PkfHCzUIhH6UIAo85aEI
# DATA S1jm8A3i4rUOcS/T8YJWghB3zFP4xO962z7KJqnzwmQCP3J4w/uPX/2/iMxC2rfLpeI1ucrinugaEKRGmTmEmDvbfdzZbnem+3k/
# DATA 031SUthVOOs952Jbjwl7B03DPFHw3kW1t7VdlsLBnurp8GfnaORFUMDmD7OfNwNsURLgtASwrL9Wn9V/h6ldUhHkNd3Q6Nq8Btdj
# DATA 4HVi+iE54DPad+GERNViKaBeEI0L3v1owu4nLfguFVCEy6cjOZ6sCjdzfD9IpYxGEG2Mu3wWORXNmVO4WSjnRyFM5cDI7cAmunyl
# DATA m6d0CtZqQc4YcsbQvDG00KM60RsnenOcGXU1xHDuSn1lokUnNviLT+OWUcS5Z7QbqBlGe0NF/lIaagofOaZhoQ1xiy5uFiWJJAB+
# DATA Fe5RjcfhDfks3yE6NHBD9m3tliWaKRuDvx5AdQb+sVTJxubBsO9CVDsc7msz3BclBfokKukTbjWrYV/sdhRZaP64+l7enss9ywP+
# DATA 9CzAu6y8OCF35f4afpLOVSGu3EGroNIV20qAKw8OYhFriqcQjAkgxyKQlQFaipZIRA0P2AslskxiHtK4tg8v8i8gzzIeZNWLRKWI
# DATA bL84He8CCMJQ7QhEo77LhrI+cyqNRs0Olgs7LwpAm4U3sUnSBJoc01IOGBuwoMwZQw9YgtBn41+duuTubVxy9+SAuVjpuujegS2C
# DATA jjBgNgAVx55S/06Y9BWOWB1HsYSy6DAUH0v6iNo3FYFMUm9rPiM8hmpfFPem/XCiwAJjFZdkFE/OXmSZlF1emaW9yQnL7P11tDLV
# DATA L0mZvQ8BIuRjK6YI2YAolibS6yha0GxPGFmUu9SJ42LcJWvE8LS64YFoTunBbSKS8LhTFne4pA+Y/sbMFdPouPRb0+Tw7KWVTdMz
# DATA UFzvbVxc7wUAt/NiBvX1KY8q6YmWvmkM1OvtwR/+KDwUa78VQEHL68UDaViYHAw5NNaoG3pUUGPQwoDKAa+KHfDd6LHg4xiakBbm
# DATA vPDb2Qstm7JLK7R0FD5hmT1YXWZ6PFe9oigH4lpaXuKPwD58DAPUhBJhBfbFEcPyyG01TrA3zrvN5dtlfBd1QhAhw7gnlieOTXmj
# DATA KR+eY/GEIdAu59DvpXG/+iVS2rRE3guVch2Gj4n6SREu5XxQqAcYaU5ibYhQX+zx8S60gEMRJBQwoGo13L/xzBoBwOzmoSxKtJGC
# DATA 0hX9u3NoM4sJOVUxXS5h7kwYkxfBz2YF4RxtztE272izq5TzsTkf2ykXG1f65C5IcFqm5DLTwwiIyg0b07jYniLU4ILIcxlPlt57
# DATA AnufN1lj+anB+2Z4Jqx+PwZ0loZiuivrUkqNOw51VtuQw3agvWUG3MXzArVrb7s9OBZwJwGkgDv13QLcLcXG+XJZg+OKG0PuZDcP
# DATA 3IX4IIwxoSBDpZjzas6BqB5IvYc6hAWfXb3I2C9sa/cOsJDJ+4vqxdVePt/nRx6Ej9ETdayn6Jc1j1X4sbfo7kP7mUpxjZtwJaJO
# DATA m6bYTUuW2uTZhdTZrruDHoXifUqW5zA8LNiSz0rXWToBOIQOYs/nlhaMFSxOb1gb0TRJme5YdabOguKE6RUP3BS0cceLQ4P7FvHY
# DATA K3e/VtfmF6ttZx4DLqnAyqUi1zurhVMfNdXwS7Unt52tqdCbVjLsFIpWYc+Rhf9Yur4hxbEvU0VWzR5NxwC9y8J2nLB+qiWQvQFE
# DATA 7jkxnlOEHPUiYXscdCcWQu5dfS1/9PezH46+OvoVIHKz3y2i4/5tKf6NvnxDT3199OXRV7js0T/f0MXf8t9PAI6jK9/Nnhz9g0HC
# DATA fTv7RimkQ+FrBO1UGrIdJu7Km/psmQeeqTPeXwf7gfd6J5KzWCJ6r/aV8Oy3O47CYYc6EP52EI/7HWP9w/M9HYnvFK4EcZ31D5mu
# DATA G8OlLRRRdhqkCxSq58FT4WNqaJ21CLlXIaDBWhMe/y08CceRS2cEplO4bI7c8qK5OJhcj6LD5IIUTs31VV8/DiZ3JxBJ8IsAyvHm
# DATA K7Id6V8aE8R1hdEcDcYB5TYrunMHykmeBWzmDNG5ybzKTKe0YaMmUwPpoMhy0RWFF/hoeEO/y9b23jSgRjEJqW97LUoe5WD90NN3
# DATA 7n7gJaNQkTJw/J3SplRhpmwDwbU42YA2t7yOrjZxlrbBq4KdW54Yh55z1sMFWQ8aS3dqo+GFcCFensFwQfbCRubCCa2FyzMWpJIu
# DATA ywxjKFzNhnYRFDsrGwCawyJxJxyBQ0WmjBmoTQ7xbH5FtrTjwWCK7hoLeG9jBtFmhwVLiiSUL+3QHvHHITsoxPuHDEvUZnsa6anI
# DATA +Ho3GvMp2iTZmHAHkFaifLMaJkYZsk8W4Vj8HOrXLs2VIz7gwDuC3o0/pRHN4+S1KQPj7qTg3dPxlgMKChY27wResFvkrIBGkBlN
# DATA CyaZIT+giwPp4B5lctQW7zGnfSjuGt7LGQ6Zo4MT8mhdAJGpKkG56ph3jnnnmHcXyLzbcPQ61cGudWb5pc80zsOjetp5hgPgOQCe
# DATA A+A5AJ4D4DkAngPgOQCeA+A5AJ4D4DkAngPgOQCeA+A5AJ4D4DkAngPgOQCeA+A5AJ4D4DkAngPgOQCeA+A5AN6VAeCV/HKnXDo9
# DATA AK/8TAHwlq1Ab0TBs3hxpRRHJ6fR0nyvzymUVhuZ7KpUm/VqOEdWK5WoACpryGrWq5unfnWj1CrVyqd/dal26leXG/VWpXP6V5fL
# DATA p351rdQsV+qnf3Wl+NTKulJ/amVdrTy1sq75T62sM+262bjMDM+065O9+qwZnmnXJ3v1WTM8065P9uozN67iUyvrTLu+3LLOtOvL
# DATA LetMu77csrbbdalau8wMt9v1CV991gy32/UJX33WDLfb9QlffebGVXxqZW2360sua7tdX3JZ2+36ksvabtdlv3KppkLz1K8+a4bb
# DATA 7fqErz5rhtvt+oSvPnPjKj61srbb9SWXtd2uL7ms7XZ9KWVtux5KRa9cL/WqteJ+vfoWfc06HeqtWrXSXvpYpVLnx8q1xccqcHTU
# DATA T2KOqQmIBZf3a5kg/Ua5XFqMSbVY9UrVaq9UHJSrXrFXKs7lRqsaVlv1pUj2xqlo6uWUpi7+HIum3igGYbWWpan7zbJfqmZo6nN8
# DATA ddDUW2Gz3U1p6tVSrVZpGZp60Gx1g2JKU6/41XapeOE0dXYG51u8Sd94OmWxXWPRU29rQxzW9jPzQHSzFLds2U1v1KjzBk1sz2Qm
# DATA +uJuxxr8rPIaPgi22baMmrUtYyXQ3Qp1PWtdiks5Latm2UXXCD6W0As68cGNJv2IP0VPleIXBXrVAC6wFUuwpYXg1udhGqCntprq
# DATA /WuybGV+HS3ZfaDWenUNM8sAai9o6unOzZ0oyC5vF1fD1u2SWuMOX1bX2MnNfnUHVXdQdQdVd1B1B1V3UHUHVXdQdQdVd1B1B1V3
# DATA UPUXDKqeWoxKu2F7x9h3lGrvnmh/pMIfN4VYxV0228r9Q8aVi6hIfhB3wl1BV9BF2WaLRp1eE5GJPGyQ3VK1WqvyVczyRDYt2dVs
# DATA dJ4aK8S5+g2NUgPSETG4ICYQZtttSODRQMFG0l9q8oJ40kHIXJj4gmrObaOQ0FAdbhdztcoOjCMcVNm+/tHH6r8buz/5Ef4dczCf
# DATA XN/LUblanHYuW28RTg9Vgd3P94Nh1O8HN0q5UX9K0/7kRjkHybgb1S8+4qjwNNbE5RONp78/3dsLExkXWYDMu3f73RsGG98Oo/42
# DATA 3nBtPnt+VvAbTJN/M3pVoPWvsvxPqsM7F4oEIAI4NMlHEJofP4oEKu8XSjpIdM6KJYJRQQQvoKknQof8QlVnoIk3gTzfhMxlXYNE
# DATA SQiSLQpIz5mQasjS1VfWmVOcwVF3hSX7uZloQCJtTp6Wnk4r+c5NjCxwXM1p5EDsQyUASi625A3HWAaCH+eyAh1Op87p1J1Ep25O
# DATA zMUp1jnFuiWaP6tZFldFyc4bjdFOWUMrGycjZXc7K+m2N4U0LoSZVmm3KbDFELzZqB2poDG/YzVWLVbFNNp5SbosWmtBjs7c1yvd
# DATA uouhiboWHXHxhmu5qZ/LuK0U01LyFWzgmAn1wAACdYNlnDyr6E9YoF6CS6Dl68mYr6e6NyEWC60ppTYHxJZnPck4TyhbUZxDaONT
# DATA UiIY15pDyEf+4i5HJ3wMiJrIeqGnMg/TSLVKqY/T/Zqyi1huL1W6VUOjTv99Y0h52pCCYh3wPqJUTPNhoZ6oHIpYx6Lg/Rwj58Ij
# DATA 7d4UusVaf0yZKwWPJw2ZgVbwwAJAFU9tLkMVTi0KMi6h0Cc9N/pYxqxEiDCDiulV5ixBsi5HbqsuXnJE9ercWExuTOKRYhtwXYnH
# DATA rCYH9bNkOsIIjS3H0HOmutYOO1b/PwkeCVwBViHbM5h8jQ5VoerBJTgIDlOLSgYgiT181d6DkB2ZOm4Mdg0sU4xBxPaQw3UrmqxL
# DATA Nr8fb/s0pkxrYTAMuM7RvEEn/B14UDzLtteqgEyDyuoFCg2VRbsoSljYGnHJsZRc0KEuPDJkGyUopxMgMnQa/qQnGKmgnGbdMKAz
# DATA SFuZMdWYaqdNOZUN1Of040P2+s5D1kQZ7PkXOEtHHWegOgP1JAaqM0dfHHN0pZl5xYWV7QX+RYRZP2OnSouhvyc9HpBgqygLNX2E
# DATA 9XoUCuuqyi8/W2qixwEdrK0cgpvjLTK3XqYOer6l6uNomU1ejeLcJi911Czo87dl7WXxmJi0/nYMt5S88XDY1tFR6ku33l84ZcYe
# DATA fLJ5Vgh5W8/yF07XHARMb6TRWtmvKpuxp5WnOX+0McYG23LxZmWVaXlg5nVMR5YtaRicNNjDHtXTBYP5yhqYWXPUcvDN4Svm68Kr
# DATA 0wg1f1FvWyrFArHrWMLHUL04RxEZh2S6BC2yuhXgY6694/SrNAVNAO6Vb90fCPCbctPQkLm5sZZvoIjI+9lZC8uAg/o+CuNRn1ro
# DATA h7zugbxI5x+sZqaIiyKTnNEJzxqOkwAVV4PejLU4j5TmKKvS09FVkz9j7GP2oMtTMdNkhoGdEDLjZCwJZimqq1KlvSZid8dkRLYn
# DATA 6yN2h9cbvAQW/6GOnrooM2m2wL0AVYnzCDl5MGbV7PhgSFM2+ikaQA5dV9alsbkjk73F2LyAIsWOm+ys+NNa8fNVzvmZnZ/5zAb8
# DATA yunCxfmZDU98nsdhsGpXEvN1GfxlvfJLP7z+eCT7dngVnEyZMJ4m2td6DM84Dcb0e9YlA/BtHAdg9jcGGhuj/0PuBhGxLMBY35Ay
# DATA ls00YZ4rrFbZ8Zty3K9mEKt1eJnm8cfV96LU2Wxjv/0aRvFiyngt3aQO3xgxoQzz7TejV49FTFvBZPNAXzTxrBxXLNUTcKZ51V9B
# DATA /yiqcgF7Qqi9Uiasj7R53MJO6yspb/q46JY3jS1v5Eg7sAF1DNR3zMURu3Ns1Pikk+WMy3cTu9teQhaTXqaxo7oBk/p1jUrmDmIc
# DATA 8pqF9kw/u4Bqs1YgHXA/mA5pPoQFgWSSZVSb9HcAp2Gzi9cILMoQevYxyMxASEsvU/Bu4/J+RPaOvUjGllD4uK1WMzxZj1BHHbqK
# DATA mokNHoEAbA4TbFjjWQfP2MSI4rUKZSiNg0jRm8CSDkbSU8+VZ+pAUb1juokkk7GWe8QgeRa5yGmxSx7N4ZiWcJh4hW0exMRMq04c
# DATA Cj5Kzfw8cKIOUMkoMxgZ2p4ovI8ZhY7nZD9vsyYLmD1Noja8PFFsIbNn/+3o69kfjv4ZVOvZn45+Pft+9uToNx7Y2fTD72ffHv1m
# DATA kZ79L7MfZn+m+/5x9v3Rb+ju2R/o4b/QvV8d/Trn0acf6MnfzX44+hUo2ghaSNpf0d/fzr5ljvaX9Mi/0y0gaf/Ro7vA6/41Bfst
# DATA BfsET89+S9H6Iz9JQfyW/v4eWO6jLx1d++pPCKkTiwdhHmQ5QWRp7hT3VW1qpgDh9XkZmFfL76oRItA2bU6QYOycIjNu1A8VL0zR
# DATA rqj3G2uoPbPBUqN1LUX7Hh6iPih06OzMfC/tHi4bnm2VyMURs1WtSqyZHl/gipnM390Kg7S7fpW+cGVshTTWnycqm8JldnWkRzK1
# DATA tWJhUveCsrI3KLRzJ2Xf6cXQqQ8AMacxdajtV8pgdjspoiT3JlRuC3vAxedLFgt1Uvth/ybi2uNtUmTfJbaXKkikN9SbU05S/1Zb
# DATA MGlrelrs62Mj77DXblg/47Cu8dYnG81fDM/tJY7k5zmQbzSOn2gYv5RRXGqiSXq62/epNpWLAFSbNMr20FXJ485beXy4nHOyk5LS
# DATA sMdSGcGkJ2noYiNkT5ZsZfWZpueBkGnHvcNJb5AWmLUXMtC5oZDFGIo3IVK/F3smugLe1cxljs0w9qTVLIfzFrzb/CMLdCdCJmZF
# DATA Z1nCUr0qAkom8YisrZ6i4E6CFjJMDtiJ9ZCmygCyKb/aUSL6FDpL23BGOL6040s7vvQF8qU3GlI2mq9saPheju1+GtP9HCx3B5J2
# DATA IGkHknYgaQeSdiBpB5J2IGkHknYgaQeSdiBpB5J2IGkHknYgaQeSdiBpB5J2IGkHknYgaQeSdiBpB5J2IGkHknYg6SsDkq6UykG1
# DATA ekqQdLfcLXarzxBI2qw4b0SPtvMDLtZqtVcrlvbL5eJb9P0X8/kYVptL8FYNz29UetVKbb8BvFUj+1jb79Q7/vxjA79S9Ur0aLmY
# DATA 9+teqUwfvHIjX6l4Zfo//VbPN7xK2QM8y8+XG3ythNurXrnplX3cjctFr+lVGvmSb7+Vd0Jm2VblTjWoFZexrZbUjSriU9/3S/OA
# DATA tlat5bfay0KpLMD4bEpaOYsMlnAtgFctrb7lLMk8DKr11kIMS6Xa2WNY8stpDKvlc45hs3kOMWzU0hjWa+cbw3K9dPYYlrlJXFAp
# DATA V6iRnDmGlXLp4kq56jfOHsNqsXpxpVxt+ucQw3rjnEv5JCA9GYQ0SE/GMwuk16xU/XIzC9Kbx+bxlWAepNftNMNqCtKrBdWw3jAg
# DATA vXa91aE5ugHpNck6LjcuHKTH2z/z66z7QnmOT/eF9dAiiy7jEvIb2VmPzgS2seCypbzHpsftfKkT7u1kQp4j9L0Z0rgeBTmJ+7zz
# DATA u8yub1nyZjjf/Pq9Cpkna5uuqRW0+c7+3LKVdATj6Y1HGcvdOBZwxED7wrExLH/CJaDKMgc0++Gs8JQXbBHPp2pTtjRQGJZXoo7l
# DATA leXboRZeUUCsyWa1ZvlkourGYJcwWcXVdnM1dC8t4ZxdJmtmEYu1TSXXqkbK2b2+cHgqgFq/chqVFtTJ5qMOAugggA4C6CCADgLo
# DATA IIAOAugggA4C6CCADgLoIIAvGAQQdUFNFHfZOs0FOPSZg4TvOMcybMWbkh98OmxXakvU+V928WMeteUmByLiEbtqeFNfKW4fFXOl
# DATA XCVXoz4y6s73kOq2nR39uLn7Jr/OVMTtYS4C/22ou71d9YTV6+3cHK7NJQDk9IiVxk+9R0bJx7u3Hus3SE9GV5Sd+1h1Z/Qf6HX2
# DATA HGOEo2PbO59ncvImHwLWtiJn6M5cqoa7tyhBfPwSxijP29H8+BwcklCQk58K80dBc6+kIHg7bM5lp6Efb6nzfugo0lq5S6MuS8jK
# DATA KWOqj8LAuyeHjpGEEXWwjLkzCZuwxQvk3o/U23fE8l9eNsekZBLv7fUzKclF1M5RiyRJHOhH+P6JKQIFVIx3uVZq2z9pQ+cRyd3J
# DATA 7WV+epMmEVSxYxqyQsqYYftQCo1fQ28rvuI3ijfK5eLNvcIe3Qtj8ee44TYb9ds4tZBTAco2dFze0XeHj0fxEIJtQf9eMBg9iLPP
# DATA Fv3FZ68VijVEiBIypCLa3kNg+ovcDSW9aMgrm7iTPVDb8ikebS8LsU7FJAV4VzKTBRMBd9zGh2s+MxvjrtfgIuXE619+2rjJdXHX
# DATA msigpHPlIlbgBAAJN0rMde0LNSdhZXyNYNTV4fO07t9UVeML3QZ4CjzBdiMuwtt3dg+iIU2sCnyqnOvl48kvf6kuHoStR9HE/kl6
# DATA izs7kx6N097r4zHXbjmSbo3TSB9nkdSDX/4S88HbdyhCwUEQ0eyPsw/99ADj5JLKfMJWFI+sRiT9ozSUm1/wbN/OEykjiXPWvFg8
# DATA vi6iR6LAA+lDOcXdCr2Qpmm6bVK/Y6ayS7o6Ph8X9Wlal+n0UGTmMRnydqxYUqCqFJYEiTV+esQEZT3HWfuKtHoJRnxq5lCt07Jx
# DATA WjbLtGyyB62dqI0TtdlU1GalAPlFid28jnUXHl2hNjEMbdkWLXzz9ATULkNlXEwBuvwAH7xtFEdyfRANp5PwOB1r/azpnMwFI7ms
# DATA VMPnJaFlb4jShC6tk7DWx3wp2nxcF4rxh+iyOL9jFs6g0uEFtJ6sNHFxUgByfzZjzHqSlRPmRzZLecla8oanQEW+M5sR2oOTZoW5
# DATA NU06P+jPqVuvf5e/+bv8bDbjwdKJ3lXa/F2lzLv4wfKJ3lXe/F3lzLv4wcqJ3lXZ/F2VBan1W9UTvau6+buqmXfxg7UTvau2+btq
# DATA mXfxg/UTvau++bvqC/rvtxrmXVpfxbThlerq9vT1ORBT10OFIF20EpE12lDf90jQSjg6Q1M56cBkhMTsAdhknqQPILU0znR5EoKf
# DATA 88o5r8rDUR0UrXDIQqoedhBw0AIUHhgSmBUxGqiW+0899K8MM7Bkv4y3PVWVomEK8watCIZBEGGK1XhyPbANpMyffTEhB211U6f1
# DATA Uyc3U3o+Z0onBbE+dVlQ3tyV7vO6CISnJb95ztxOW7x0KaxzJU6WNQT55KFpqcJFgcz4GqzsFRBHfUbEAjeUN/fSnYPauBKvpZ4v
# DATA y4kdyh2aTENFEypJxtC6rRRagzGLXMExSsYQniaziuwr5p/y2ouItY5kGs9bu6DDiHk672rK4QFVUKlyI0/oqZCiPr1jHzsRhQq0
# DATA BzYZy0/Sy5mRA10+LYZ+8lyE2ceakXPasZcpmf50LKVMtXTGkjOWlhlLma7KuZlfeDfzSiPr6Wuq65pP1TlgWelDeACGdB9vRko1
# DATA 1kdjNE3IAM81sr0pzY/Z1TwOlQb2grw3NRejAG4pg8dqis91aM6xnLEaFkXUzX00rupmzCMSla7RV8awGXe7XrAfRx1e/RzGUcIu
# DATA 8bHW1JbuIAWPpwnTim4F7z4N0V6XQhMR9YTXSeUoMQbfvsQl4f2LCOTQaIFTzzJtJdTopxMx3FhGDszvjibCIcYF712ls+0NovY4
# DATA HvXYAaPwcWHQZrc8nqccgG41uq/lnvjU3ROwrTFUavA6U+6HEzEjklT6uR9jI8sENF/ZgDcKGGpodXsaoFfwbiMzKehoNFLgbQTB
# DATA LrmbHha2cZXR24HcZZe5hzMS6IuHyB2Nfpd0c6q8A3obr4yvSd57Aewa4RbvxUZ1HlfZ3KKSgFksBayx81TqUskn8SAej+MDpe8t
# DATA 1Z9XyXXRcNX3JBOH2NcZT9vQgGEMuviu0kO8adqE4W6g6VRUGPgUZXldet5geX72jGGBZwGQ0yeLjqcgIaxFsUCVInyMQWrCQ1iP
# DATA TAbbsKQ2iUkDm3qJmIZ0excn1NEUzDgo1QE4RMEE4EWPQobPo+ZRNg6kkJg8TZblHqpyHyR6isx0iIEZa0rxKJlPpNhTx5GCXpV6
# DATA zitXiI/kqOTCdN4jjGjzYJPZSGv1unntOMYwt9KrvM6JnF0oMaWwJvNSvzK/8oyv9eW19Is0K9P4zvc1vFwijSZlYQmzgBvR+b6N
# DATA F0zuccmayjpBp2N1wmgp5/tWXjrBvu/VDTP7wuvT/hl98c/v7CdFXNLbOnE8Tmy+5b/Nfjj6ewApj/6ZuZNfMeHyy6PfzP4HiJKz
# DATA b2ffLAIu/40JlsBTfunNvsM/DLP8bvbt0d97jL788ugf6c/XQrhUAdOLGGv5PQX+zezPml7JYEy67TtQLr85+if67Y8OYXn15233
# DATA ZaY1jmEksSmMRaN4utebMCNHZKbV8NqPJlDXkFPEZiI2HWrbhUwpjHoBw1tlwGcLJpGZGzAoMAsDPoO6ll95n3dcUF8Y9b1PyWJk
# DATA I8qRLNM5nO4FLhtjubRgLg5oyfUyseaPupoK8ih7MyqrufWuqrkY3s6TZknGKgspqDVM2WtCTWLkSJYblNa5gyxvq61VfWoeh/mD
# DATA oP8oJTWRWQ3eDvA/KlmwddsBjhvRKDuGPJvC6wQdjBAGGjUMQzLysQBP9fKQ5waKgoTz86MFkuUxNW+1WbKsOT0touUxiXA8SzfG
# DATA n2WM1zDL0w7tL4Rr9tKG9YsZ1Tca1E8ypl/CkC71ckkOmAH9KbafiyBcLkmqR/NQ+sTsuUAtk0pyEcscr3MGyPaojXEWKebkLosy
# DATA b3xWD49jAQVK39TCujnHN+C4DTOovU3glhlHN6KkkmG0P9ndja1+3gHNsbEGLMoHiVABvQ+S1ISSkZ8sN+zy7lLMIhgCgiaMhry2
# DATA ZGiXsHYieYHyDKPQeCHrtoWGVL7VTkhj5CAis+GgF3IsAo9NE95g1w0d7dLRLh3t8gJpl5sMMRtNaTayiS/bvD+NdX9m494hLx3y
# DATA 0iEvHfLSIS8d8tIhLx3y0iEvHfLSIS8d8tIhLx3y0iEvHfLSIS8d8tIhLx3y0iEvHfLSIS8d8tIhLx3y0iEvHfLyyiAvS5VKUK2d
# DATA FnnZCJut7jOEvFyy8nxS+GWl5FVqNY/yzfPLxb5frHp+vfhOpd7w6o1+qVHyyo05riXd21rEYQ78ZtkrUUZX/XyD/m56zVq+Us37
# DATA fr5E4Vd/8W7Fp7Ab1X6tnPeLda9R9/xSPV+lWyr5Mr2+mS9V8+X6XJlUw3qrs8gHLFO065/51WK+WvRKDd8rTirlhlfcrzfeqpSz
# DATA YdTajU69tBhGo+JVK8XP8qViPd+gSJUqeZ/ygmJURUzzjfoxZE0TuQWOnt+Q17WjMWZLbS7+GkfCa3PR+lJzxwIqzMS3U21UKpVT
# DATA 0PK4/mpanjQFi5bXqlXDsr8BLa/WCTO0vLDeqTZbKS2v2q3Btja0vHKr0iiltLxGveL74YXT8rja59cbBuzdn/NNU1Hh7OUXVgDa
# DATA Nsiw0yTRizg3la+L/j/8oRZ+87g1hOXGzir4mxXL4yl8NmRPHjwZZK+yCNlLgzkBZE87IFfmkZ3TKkMVxk7VP9tjVGI7jY0BM4it
# DATA 2Eagx261wFVczb5L8zVnZ9Uac+KYnDBEOwefc/A5B59z8DkHn3PwOQefc/A5B59z8DkHn3PwuRcIPsdpw2mEvLZ5KI2vrBvQGEEk
# DATA OcRyQ0v7U8/Qx9Ab9HdvbfcX+E4qxTu6I3uFgnn8iUxrPvLwYedaP1vJuObvFD6NoyEF8DH9Bz7UTWNefrylj52ncSlMHiNfP956
# DATA beFEugrgGj5rUtQds0NBh6rBT5qt5BTC3cHqNQer3YHqF+RA9Un1wp/uQWv2S6autEUcUT+jhbkXxx2cLfbYT2iO2TJJAoGs0dl+
# DATA 2uezn4Uzivz3OWu1LztIft6q7cvP5S/Vb9/gmHzqpzX64aEI1KG0teykqhxGY+ZBSFFI4kEIIRg+WitVjU/AK/cbE1lENzB7vjw9
# DATA OZ6DDDLZmmlj5zkj9EzhAY67XTim9YFm0T1E4FLV+BXzh89PIiK+UE3kQG6QWidPR6zmaZxmNc87g8oZVEvU6NIK5QRrnGDNae2o
# DATA lfbaxQjZcJ+umwFZUqJdwRoYvXgS742DUc8SFX9qumnnALCkcfk1JUNjjV4n1CwWYwCBnKNgsRr79WA+CEacOdaYv0z59lxUiz9k
# DATA eW/pG6k2QiEFPd8FCBe/AVudXzT0wseUj14yPHf5YBYtfnuYTPvBRNTLD1XyDpDQEXXiXY/6u37/ImSLp6ypNNHcmSlrgM+1hvN9
# DATA b1WUpyHx3fFEhF6PczT8ne+7mP54NxwnLMWElSrm24ssDLON8kFEBvx0RA0yPGc16nraic5Z0FScAXiwwgARg/ucJaLnWJPptEyC
# DATA zDom6SGtFeQNDo35Ib2NwVGmAEhbUd0sB6WK8pgc2PVHNaHDVH1KBjQ5cZSskJZqA7CodaUsXSqoArG4lHcfAt/h0GPwyrBNBaXl
# DATA p7qKekB5nzMKWbHqnbWkKRaeDrVWEs+IxtNWCyL5XC7MJEY1ifuML5ZxQDSOxlMIeXk604yOl3JvhvICs9gdKN3UzVCPz8/0wzIo
# DATA 3ATETUAWJiBZC9NNQdwUJDsFWTmxeNpamorXwUyLXjBi2HCAGYYtjp2ESndPS0HOiUUyakerQyr0USiTGUvncWILQGKs7B+AnzQV
# DATA XMi8xKO02Ck1Zeq7qBT2wyVKj5uqbXJqR7fe4KXNNN6tw3R2xNzl1jTqd4wWn4oMOxoX3cbq8KgFoNfobVntZ2AVPikLS1lA+scU
# DATA nm2usIpAj1kx3LPJ4qzsXqGh20pKFgKu3mu2EMAqVZ9flo0R6uXWHaZntZ96OeYeNjX8sAaPMZaajbqPbctYOXLnb6cJqjrM8CZ/
# DATA Wn1nux8NWhxRfFh9H3XMMTZl0Z2vy8f03uuStltzmHJta8pqvG1qYkRZY2hmShebgaXZqzPSqeUcjDtmesqbH2SiqvIxmw9zYC7e
# DATA SW26A9lZIBPbKd9e8R4NTDLm420yFcqR5Vv3ImY1dUKGCVFrLYuXYBAnk/6hgl/iJ1iJRoqd12qE1xUNJzIEhiKHiV2SSS9WeqKB
# DATA QM+1eCwDxYdGapZaLk+LtXtbSWF6sMyUdagOal1uBtZOkIEf0py4z777aNym6WKahZijUscAFJfd0alZDjwl1C18qrboUE92h1cJ
# DATA 2DbmvZUw2wdxC49Q7xdKnaaieJTIopmigHFZnEd2Wa3khPnVXJtfpslJhr0PyU9qF3uhySp4E/iebB4ZBJdkZMH7kMbMnMcqeREZ
# DATA YYfK/6QgYtSdCyVOdquIO0xz5mnYYIxb2DmPrDIdzwkzqr42o1QvJtn0Fvw4Ys5HQ6tW8aupQhxQLBN2xATjvlo91b4ZOBGwDS6A
# DATA Vq2sdPE0Gz/D+7d3mPoLQywBYk++kHMBHOM+j9shJHUZXcE3PdU2WT1Bm3wHIDr0adTu8pTovECuTG2zL1NzE2qdykhr5S0MkkMs
# DATA 7mkiHD1CNr9ID3N+ii2SAONlzcifZgXzS5vXsHdiKmIaI/vhIbsJ0jrWp19SC0d5d8XhR7NbaoLsiUuNNWQI9fDssNKLqGpRVKwt
# DATA qAPjRE6s6ihZK+KCAo1wHLWX5lt2IJa9dfZAbK5INtx6L9a74LTyNJtgancanCKqJBUlWud34TiG2PPigEhZYqNwAjSvjRL77wIS
# DATA 82Z/mD3xGOsF+tefj/7L7Mnsz7NvFzFi/8/sm9l3+dmfAAA7+hUAZH8BLuzoK7r++9n39Pdv6e8fZr+b/eAdfS2hI+hvAR17MvvT
# DATA 0a9n3x19Tf/+Bm8Ci4zeTGE8oRCeaDDZn2dPHE3sGaBAD2XlB/t42kqlPqVAj8J4xPxGBqzz0E5tTwzETgzlc/Y2YqCxXNJKDJfv
# DATA Qh+dCqvzG6gHiURCnp3Ha6lib8JcYnb78NDhxGwfiuoILpsmli2Qi8WIRUNrDfd1XUv1L4ssseEEhwBNH4uvMtKF4/PkiQUTQRT0
# DATA goSGU1iwZOnG3a7DiW1aaufOFLsT9NtYdQxlAewwBVQHA95pz0sgfV4n8bqYSnjMhWO5P7PKAZLuYBDy5BdjCa8jRr8Imb7hdaJw
# DATA sgQjdmylW22dZNrS02OIHZsCxxFzo/t5jO6aJ3biQf2FWBS5rAH9nMfzjRdDTjSaX9JgLjXSzoN0u9XTbzoXgRKz0yqOYbWDoxfT
# DATA c1h8yCYUKTCx1IWFRaI1SX8bDPb+KBGqEidtEiSP1F4VRCAa4uQYjvGpLNkMJQaAkQzV++B1KVhTJyU7SbWRYb2tbQLAp2JstINN
# DATA gLWtiAyEJXbBFLoL0WSZPaCsAQYfwQ7A6lXyiAIz8YjgHOfaRPWrj13a2EM2nYwjKbN42A7Hw8RxxBxHzHHELpgjttFIs+EJjA2N
# DATA 40sz8k/nezwHE9/RxBxNzNHEHE3M0cQcTczRxBxNzNHEHE3M0cQcTczRxBxNzNHEHE3M0cQcTczRxBxNzNHEHE3M0cQcTczRxBxN
# DATA zNHEHE3s6tDE2tXSIulqU5pYt1sJG88QTcxedj4pRsyvlr1ys/5ZvlzM+5Q/9XLer9b6+QqwWv5nvl/OVz2/UvL8Ysmrl/J1D3fh
# DATA Dr8BDFg26zrdZrPeXSCMAfBVKTa9Er2jUvcqzXyTLpS8Rg1BVr0qMF6ej7CbeF25mQ22Wmt0Gt0lYK5y0QJzlZpVA+byi9n60KrU
# DATA K+GSAKoVK4CyRfZqLFaJyjIyWKl+0uetfCmX616Z8qFU9Rp5+sv3B6WKT3nkIXOLnMWrE2KXIt1ZqVZ71XpjjnRmHlggndVOwSnj
# DATA lmE4ZdzILE4Z1aN6PdiAUxZ0yxlOWbfUqbdrFqesWevWU05Zp9GutCopp6zUqJVr9QvnlI3CybGUMowv+r4NMF+Wo6zMbrJCg5fH
# DATA MKTtLJLATMgac5aZ6VaqP/Wq9KdUZadjBs0lOSohqAhv5lRTqTKOtZKZ7s69vVRhXyC78eZsG/E8rUF46XTlMvFbM4RnbtMuMIfs
# DATA csguh+xyyC6H7HLILofscsguh+xyyC6H7HLIrhcM2aUsDovD1QkOk913g0mv0O3HNLGB2ffxFg5jUep/BpPmurrG56NwUb7SNAuG
# DATA KrUatj4/3ro9ogneY7gow/4h5cY1BH2NcqU7FbkwPh7WtXSu1FkrXkUCKQtILX2YK1CHs6BBhiDl2E3Ah7RxQMWcwRK9P0fZcseO
# DATA T3rs2B03fl6PG58Gr3UFjiGz+077u9ZTtkTAysR76VHlJXytq3J4+Zk6w3cRwK3scetzJm3NVYbTIrYsR2p6iFzldIoFgTyjCMgr
# DATA 1RXOrl751hs8wWddOa1Dx9UHQqFDpTcnB2FN9TkI6IlWfIDTzuHetA/5Pi07N4CcaNyFGn5nOuYKGowHWvpenYnnd+sI3CbbOiLj
# DATA l7fN6ihoShhlTxeLpC3W4pzAT+Tx5hSxTLDU2ue0Qc+O2wJOVLZCvLhDNtl03DLCky/IUU8rDGdXObtqjVibXbmcrovTdTmpQbUG
# DATA t3Uxei9/M4wP0P2L4kAr2BONNUhuqIHNv3w5sXOga/EKhNoBoq9ltOF5ok9XPxhCbyFUMizGLeZtP9rbmSMBDXkdKAXtqCBMN6W/
# DATA Z3BIlGjqkqEnM4hY3rZYQJ9NPYtsyRHjCHs50x9XyNmLHwJAH1uwZYQtrjTYbx8bX/182q/qCymEq1FcFmc7xtiuY0d5TYTZU8KU
# DATA JrirUx0bZNQxcVWPmqjq7xlc2Np4+mtiOUdQUutLaK3K6SJq5FzVLUoSKtWtl2WvqYqnWmO0tXzTS9K7RPuSAhp/FbP1ugRxNgqU
# DATA xWyy2rctfKT06RXiJUCzN/qAr8P1ZDdgbtCslRI+jkTFhYc79DjaBfXZlHohaJUn0729kD3QAEbwyoTqIOIxMBaAKrGqNEZhDnQI
# DATA QEVf07iEgca+cdXuIKBCpvyU/fFUNNCDgUJwsGcYsVCggnGayEjeibosnTIR/SFWdvbUVt7QxEfk6CFNxNFYok6UShKxrDI8jYiM
# DATA F4yozmGA25Tt9JwYu5kRzJm7ztxdae4umDbO4nUW72oT9oooHN5h9T1oFncxyERDljFbznfSfNlUCnAcDiJGdORWqe69IUzBheGG
# DATA hc32plEHOMN0YKTQqL12pgAQ8vA2bwJnoQkLAofmPhrXDdNU+554qP+AOQEYz8YxDR3BRI+5bIcPqIFPYUIpOyDYG4caX7k4ZCr9
# DATA QwqpQ0O1SQ5cVQsDJ0sDQlyGPUcha8J5wQQVmiJ806a2azJk+Ji3R+EdEaAGlOsrZgQi8Rbv8/4mxeDU/NyRZnhhI6eAQh6H43aE
# DATA /Y4ZCKpkOBcMi/ZZQoXKS1bw3gRni7tR9qYxtKsHm4vvYoAJiJVw170TTrif5WTAtAkmc/42HFwzkfX4cAPYJ+vSeFvLUZr+Xify
# DATA Q8zaNHtH9f1QmcyJ5p4GE+ERrD9SQfeTHNMxEkPt1EaXmEnvITD0lIcwwdRGSx5ZxjwktWBph52oHUgJKnwmsnKhpluYs/AxjXn9
# DATA w3WpfI+PFBvzi/ElOp23eaenOiQyHefgSWaF8YEufp4+KlJOBPiJMl+HUOJT4p8WI42TlFWqLHj3w/ARU0LglmWeB/KSb1XVQitW
# DATA Zvgy7D8VbgjUFuEg1o7iIOFJbbA3jJMoWSBzsCF2nM73g5g6Js7PtAviVnNiUjT7tPUYdC6caMvNrRoD3NvsxL4AMvS7qL56Hww1
# DATA 1wBVV/Tf9TTlAijRdzLOcrRZKm+hy14AKfqdaMKzsjF1WxCCFCikYtZwzykCkxcAi77bl3eig+TUpo2Lp1mdCwBF36YOSLd49FId
# DATA o6/LRQpv0bhzzuzk533+ZnFx6KlJYmNx/hUQnNn3sydHv5p9f/TPs2+8oy+BqKGv39Dlb49+s0jG+TdG3fw7Q22yd8/+yJQcj376
# DATA avbb2TdH/6RC+a/g4tC1H47+Hk/Qq35Dv/yZXvhH7+gfMqQdC6bj0DjPAFmYwWxGu1YYWfD8AumRk22owgXucrd1ACj3gbKo9kJW
# DATA DH4Eh7PghCealciQUR5EwRDc668n4LwTBl1+i8PfZOaY3N4vm35jFcbFoW8kaWm3yHWny/Ow+Vsxcpgbeao37h1OeoPzxN3wJlua
# DATA 9vRQ4zs8IwByj7di4naHvTm2xM6dd4NJbtzCHJPrmfZYY6eImg5z/9IPxgO1NJVOPqNEXNELe6hFP51tW5lLUGlRL4ZpHZkucHAv
# DATA 4G/W17/Vxkfajp4W9mZ9zB3xxg3aJxi0NdjmZGP1i+ELvpxx+jyH6Y1G6c0H6Ysfo6X6mUSbAfny2sJFkGpMeoSQnMwnRO+/SDcx
# DATA sD3RiwcaBmOVicx0aUDDYBd0OKFMQTdEikQxltvxdCxsinR81QmXo+z0EuQVB78Zt0ZN8TNjcGCc63r0NuN2Qjd2pv1Qb4nkJSx4
# DATA Fb1kFLajMMmZ+KfsYuVo7Ufieg2psw264eQw4wpU6WCcLmOiGQXclkRlE+QANQ5Q4wA15w+oOX7g2GjOsYn9ejn292nM77Na3w5G
# DATA 42A0DkbjYDQORuNgNA5G42A0DkbjYDQORuNgNA5G42A0DkbjYDQORuNgNA5G42A0DkbjYDQORuNgNA5G42A0DkbjYDRXB0ZTroTl
# DATA zmlhNH63+kzBaMxy80lJNOVSwytXij3Gz5Qqnl8pv1WulrLZ0e42itVF/kmFElCu1H/ul8rz/JNKtV1pLOOfcCllgyk3m16pUvrP
# DATA frPklUpF+lP3mv5nfrXhNTy/XvL8qk/vKnulZvmzkl/L+2UqQxBzKnm/Rrfk6RvdVKGbfHqg8p9LTXq05JUphHLjMx9e5IpXoXvK
# DATA tUy6KmGjWSsuAmIkQnky4fO+3xj4FcoXvKhWBJ5nLq3tZqcZtJelVaFnqBQjMj8Uu6ZSrKbsmkqzaFXginw5XFKbO+2w1u6egh3D
# DATA FdmwY7hNWOyYSqkeVMvHsmNa3U63lmHHUHwa7ZbFjinXmhyQsGOok2gGocWOqVZb5cqFs2P61AqOhcfAafRFequhvFgcF5W6Rcce
# DATA O/dK9G/jp7a5XWfzIQ3yeCSNzZvhzXayt3hZLIzrqrBk/ZQsLA9LlV5N/mRC85RFY4AyPIqa3j9DrpEinksxhQnLyKvKH+MalWQ3
# DATA YFzZ/hzfWuNRQdQpw3z6o/7VFiZbrzwgrqTVbFCW2azLzrGXZsTKgBzUxkFtHNTGQW0c1MZBbRzUxkFtHNTGQW0c1MZBbV4wqI02
# DATA CLW0z9bOK+tGM4bf6F6fT12ox3LoA5d2rZ5KmVWpdm9FuvfaZZN45yba+cdbd1I1LxxWseRchpTDStMF09css8acfHDnht25Yevk
# DATA izs97E4PH3d6eKXW5IWcKn4VNRdKc2ng5mTxU9WfOAe9dGjN4c0HYfiITzhKmz2l1lw6tpyf2lwY9pUqd0tWSShDtPqgcnRfgOyc
# DATA Pm+swG0jKtXOGNpzHs2Rwv7hBWjOvT3EoeaJ9LCJUsqGvdxNBaovQHzuAbu+VBrJBFG9OdUJGjvyUL/uXIDu3D05SgwfIJlyKskG
# DATA LnAh5crac+/hrHVgBOjQ8mSEg8lC5iX2Qk3H4TmrzykPjJGOTzUZM8oA6eFWnRBzapYyDF3AJNODWBL1qSi8SMBDQnXusD73RoVU
# DATA XbMzPtQZnaIagv4BuIWDkCXkcQsWqsjQ6PcL3jtR1zSHHHAP/cW2qFRUh4jK2OvRj+MQC1b9Q3mSu5eDIJHoaKKQUqvlOigq72hs
# DATA 8OaKdjVNKrDEvq8CoNZB0ZT60oNvcKxOxEMnkx7t0pCySjJA54o+7k/d5BAn33mbAY0nLAVAI/W8xM/cSHUvxHFAdYpbJq1yh4w7
# DATA x8vGP+Mnjx1y0tnvqf3uLPbnzmI/KVLyKeoA8WK+WYhez5F8I2L5cwVHgej50OO9vGsgkpcsH3Tl5TQugg+ZihydNxzSloM6LRnS
# DATA 2qSgp033cKzKVAeZ+LFwihKeKs0VJHY1SCmq3Y0gNr46lodBA8AWOg1tvO31p4NoGE9pimhsoiFV8hgiNqOw34e0O8bQnlJcJ/tr
# DATA WPDeb4ncPhkm2HQNLaUemaQKc8A8G/12OxpvwkDjuzgxOhbvwS6iICh2VHmp1lhmF5t8fH4k5G0Ihwm01IOEJdSlhWiN5wEkrMfr
# DATA 3s9uaC/z7jelBSVkXia8FF3w3o2Tibb/RFyI2T861jeRQdK+wF6C8g3117ANIGxP3QhVdZYNmY/J8y4SY/UMzlZztpo9Mjhn64vr
# DATA bF3NnHyaEo7v8mKlrs9KgI2PXltQSkjrMRxhH9pt0n5S502O3QgMmGQnmnYcFry7qRggTuGISptB+3AZstMgsPQD2afJvoNu1PYS
# DATA mu63jWelxVvJUs1A0VzcUAOSUyyOj7Txy1ofYjIMxmPNE+LDJXgPvD5LjER1xnGRdqnWuVFJ+ZPykylPlv4xBSKaK5zjwI6EHI48
# DATA rdxPcb9vpWApAdIsnnM1kc8vy5YA9XLrDtNR2k+9HHOHmbrvsPqMEbPf10ujEfyhsbLm5m8nu4FbVXyw+p49NnsYmcWfVt/ZYjuN
# DATA NbLHYqXoO69LqtJ8kPFYewtlBdr282FoWOMqXGszWp7PYNwxTnhe8Bd3vMpBKwfmQFK8M9i0fllK5yo0nnJO3DYJmI+x5OWIDbY7
# DATA EHGMxhAyRb1PzVbYa3mlyZkTidE8ZmZag5SGsUHcCdmPP4E9C8NPW3CCUrKdiXBAGqnOkIWGtJE98X5BA27B9q9u6Ev1zDY5tjSy
# DATA STFZoyXMAHjFcjc3InrGcrrO27InKp608p2whO6vLiFdjaWQ7o/YB5stIWrG3JGIxx3YF2hl9sj+ETdo4EldV1a/xQ40ayB4XlZB
# DATA RGo1hvoophwoXexgVFbK2cvGTsHVL5i7mxbM3WDcZ1HZoD/QBXM/7jKMdUijGmumHmCSRyPoXnZuVvBu78cRZsaU98atn7Nd31wq
# DATA I+pfMDnrqFkipodnLg874pdWHmnfe8Ly+OvV5aF7cSmPvyaDZaEjm7bb0z6ryWIRUJ0kVI1DT1YVS496KV5JwHlsGjIK3lvUug5z
# DATA VIRkhsRRX1SOB9yLxYOByD+TcTEQlhj9FCEHzXrx2QsqTdHVL6Z7mxbTvWmrNd+fvcoi1qo3C4efxodpD6bFuArehxFNdztT6uj3
# DATA ZCnKyCfrVaHUwgNTm/KqHUyFjnfmsrCjffU7sTc27cRejcYd3jEwhAOIGsfQajw9UbzuTQdRJ4+FQpYYV+XBo07Chj2khSawzD8M
# DATA NJc6Xee3eXsoYdPbUUhkPKltE9BChnvozOW0mKBTlVbW/pNtjLb9Z65I3t96L9YbDrUGt5j8YnHz0j9DLQOasSA7dCmrhdOLYaI9
# DATA 0x6vlIWW9OIwg0L7v2b/fvT17LdHvwarDBgz+vzV7JvZ72ff09+/ZTzaHz2GnX07+9PRrxfBaP/KGLUnsz/Rs7/z6C8OcPZtjkKc
# DATA /YG+MfqM/vfD7BvzEpukRjf9efYNPimO2u9BRcP75b0/zP5y9M+OivYMQLnNNgfe8hpPDjR21ZC5IV4s5NUcz4x4m1UIE0+zAAAN
# DATA hTuBZWSoAxA4AzrQEegGiuhK9Xg84T1jeK4rS1jGKQBPx1pyGpTl0RTEznf4NNvXx13EZdPT5gvk4hBqNFoE/XgvRXzxDkN++TyH
# DATA +3o3SrvpN6KJhe84P4YaTGl1bgM1NJYRnLPB4dOOL61z56e9Kxhwr0XGBXZ00by/R+OOmV7mtJGVxDgMhYyEIYtkortTe1oxv1Gk
# DATA 8cdQSQnTzol1vnJkU8ly5DhkzyITZvUxgQEVkeA1MFhNFthq6+vlaiNmrpU9LcDa+ug7wJob/895/NcQtlMM+y/E8t7lDPnnPuJv
# DATA NOCfYLy/+OFeKmI26WaUv1rN5yK4bdmE8yDJGWKgYybVrUOElJMzjOOpvEriOhGgUzIIsPBllt486ZdaYQKXVjjG0iQnmgbq9NiC
# DATA il4n6hq2GyX70FMkkw2ZbWNlrvG2GhxZIYOC/RJh+xHGJoUm4zom3Cs+Ncw7gYQ2FyW8hyqZCI2Ll2bDZCKmAvIltRxuKooZ6FmT
# DATA KYUwCIbTLj6PbSNBeV7hJ2CbZnyYj4cO2eaQbQ7ZdoHItg1Gl40mOpuYxJdo15/GrD+rVe/AbQ7c5sBtDtzmwG0O3ObAbQ7c5sBt
# DATA DtzmwG0O3ObAbQ7c5sBtDtzmwG0O3ObAbQ7c5sBtDtzmwG0O3ObAbQ7c5sBtDtx2ZcBtfrXcLhdPC26rdmth9xkCt2XXnE9KbyNb
# DATA 1StXGp/VqvlyzWuU83651Kd/SiWvUfX8Iv1S9vwSfarlS+V+relVa16z6JXqn5UrdNUrV71K6S3fb36Wb+TLda/k56tzWRo2u6VO
# DATA aw565tcrtXJlGfSsuVhypaJXKVZ71Xppv1x7i75mX2DCylLYSpSCUq3q1f283xjkK3Wv0vDqxbxfpy8Vr1Lzag36snHE/PJCzKo+
# DATA IHH1z/JlKtQ88qL2LgWA2PbLdCFDi+OdnNmXhd16bQXmTlXgdjTmE3aPpdKXUvSbX2eQHKsa1LItwARLAcCw8eTpIrLWk4cbjWy1
# DATA 73b5u+5/WQ6VxV/LDao3FMYJsXHcjDQ2TlqkhY0Lq41KtZrFxtFNlVItg42bA8kJNq7ZaabYuEq7Vq3WU2xcp91udVNsXLNTbhbD
# DATA C8fGof0dj40ra6NATAL9zAp+HJI551+s/tSr0J8y/alVf2oHMceLe3tAU4lJDluBEV/vPVbsoK92zO1pUrVYvDnvzBN3T66xf5Dj
# DATA VbIVK2IqGoBXjT7fdKmgULHywiuPs8F4ej9FxiAx8yXsqtYuPu3lzDLtVCaV6I9f1SY/+4qiCVlY7QzITvuwqV8uLeDniqv5cib3
# DATA c3YOrDFFjkkgWwmOI+c4co4j5zhyjiPnOHKOI+c4co4j5zhyjiPnOHIvGEdOWRzZDiAaUvi7sPc+3pI2Rwm/Jt+hCMPZwCbmx1sP
# DATA gjFUaPkRT25G87rGF6havIHNdNv+zjXKjfag8DH9N7xtnRJ//YPsMTx++N1g0ivwDH2bw/mZX6gihPR435JD46nyLaS4TLevUXPp
# DATA sRV3iNodot7kELV9tMmdpXZnqdfoJT/dM9ZyNDinz/ouOWl9z5wLlDqSyyqrmUO9cmBVCbLwWWLY0QdKh1lO8oassp8enhwFh5hM
# DATA y+FJaK0MrZOTG2sgvyGqxy1hRHVAoMKrA9OhoyNwuseb6B63g2QaKNk0fFp9J7pUylrc+qF8XH0vdbCdOOaMfl8+PgsKyGlenFAE
# DATA 8c5qEUSdqyKCSEbZ+LADHaJguB8kqQIiTk5S84KCeDtmt8l0NMK5Z2w0wGE0byyykAnwHHKYnb1g1NTCgketOsLR4TkdHR4PO+PD
# DATA nBcGySE3lLPrHs6l4dIkKq36d36KoaYmK51q2A7jKczItGza06RHNTdkkVycQZcj1IHIVbOZkxoRsCphlwiGAQXVA/cOXUSqTK30
# DATA HPh4+BT1A/7SlmaenEmdOk3AM1AwH25cMPeoqufhVjmEBrilHMoHm3NUIqOQWw83G91AGCSDgqP+CA1H64biHCEUq6AYHo7YNkSG
# DATA W2oaIjiAtS0Z36J+L56y9OjZ9V0zSbm0Ujp15/bOpp3buxF2zkDDYzq2lJFpgkJzPuwKnMQj3XS60XgAcdLpyFMFE49Zgo1/FfWS
# DATA A0rUOG5JdzcO8ZV1w6bDHhlVUDewZTzOUiSZmF9aiViD5AmL5MHqIjHDrZTJg3EQ9UUvJSCzxhQKfZ/AOIH9FksOd2jaAyMPVdPQ
# DATA MMeBag5KsxowYa00kypJpGJvIsLSPxS1tzMXTDb6V7+t3N+0rXwoc1KaoEYjqsKmYFC7YTnT1F22CMGw5mGcp6NQ9RglPN5jmg8e
# DATA LTbmKmRWIprhSiR8wqLWKF14Ts9cFHMxfnG1jp8HORH9uPNuOe/WJt4tu4o575bzbm3sxVrpBLsY7xYLbxkAXuDtxbGI4mnf1pXV
# DATA r13n+8KRBs/2gC04tYRuig0jah+yvpbxNqnlGUYzDbH/nieqaqF0uz3YUW4v3TBlUopSlFDN86YrS68Y10+Jd9eO0XOjFxtEbCCV
# DATA eFv1IOAtr3ojbzjirdcFf7WDjFeQUMtjVa4jo1qW9ZOpG03M9IMLrilfEXph93RueL7XHqz2Y/mFKjsQKLAoHNPdhWrm/gVflrKw
# DATA jKNQNt1QEK9r+cK5XtYyk1B+FAU+XKRTJbuvbNMlvSRNPBLzbETj4UQ2pF+XIM5oAImRgsHIam+2muWDsbhfhRiLfmBBJbrPeo1D
# DATA 7aXNyYyBbTj2igR7QSS7rrAlXjBSNHsoeAZyl9bTgseFluPBzwKysHhlGiT0KhNtHeN1sKZG0VAwVgiTLGIjQYgFRVZQw6ExSDq2
# DATA DqV5ijBfAAVKexUxme6BX8s7BdI1TDVtHWoJStarTGUnp2yhHnpmu4DeEzdiG0bjZZHVz73hmQ41zvR0pucmpqezNZ9fW3OldXgF
# DATA 1ar5RIc5XbBohvUtM/RNmJ0cK1DIx6EsEybaCk0fYtkl7nyvnrr11Zd85b/lnM6tl6kHnW9Y+lggwjVHuBpyws86sygXgj5/mxfh
# DATA nj+uJ820HWOyIO86HLbF/Db6V7feXzjtxzv4qBAXxM2tp/gLp2UDYfH02Iq2x+bg4AfBIU9foOdsDLM7vGQnk6OhWRSEP3GPQhod
# DATA yvKizJ1AIxwF+zx3KXj3eDlroi0odY+yz1Ar4TIWZxwbPPNrXQHWw8lK07SOjSrBfGV6/fGoj1CT6DG2rssypFTvS4d7XLrxlGLK
# DATA qELth/29KXUXNqzs346+PvoVY8lAEPuWP/8J6DLGhv0ORDH8cvT1IqXsfzc/fjX7bvYtUGR/4Qu/O/p69idcynmzP8yeMIrsV/iO
# DATA G/h1R/9IfwAi+y29DiCzb+nnJ4wy+44C+B6/HX1JwXwHWNnRlx6F8YQu/CMuAo3m2GXPhHWItPHUC/4QlivXtfcGiKTB+BFW+YJh
# DATA mIPbg2alY547jgKZ/mCQoRkqjkrzGhL0MrzpkANjbfJp1Gc2KrXogHdz0sQymAgkNcRWferM1lLLBCYdykDpoGW2rWh1GJeNLpsr
# DATA lYsjl3UiOYeZmDtfU1e4oi7QyzDumTup0klNHJ8zvIzn+VHCGxDQHHhnmI6qI5htVmrnTjHTnU034ueCvjiVknYv7Exlm0hf2PGQ
# DATA /GCQM/diHqu9en41P4iGsLWDPlVu7CO5qT29jM4QK2wcUsACUoiG6ILFDFSWkbTJvsE3b1o1V5s42ab2tPBlayPv6GXOAjg3C0Bz
# DATA y04+8L8QDqLLHPTPe8zfaMg/4Yh/4QO+1MdM4m162ZVoPhfBLcuk2Atljp6IR4op3F7cze7b42yY9CiWe7xugkYXYZ+msYwYcTQI
# DATA RpxweS36KDk3QLUT1CUstWhkkuzX5BFX6r1nxNmSDbFlnHOqUniUHVO8TgZ8AEHEXXagDQMqggSx9Do48IOXPxrGB3I6oqM2lwIb
# DATA NQq5qHvxdAz2FzOoolbUR1bBumPQCo1HjJuCsSAaCIznMmcIFMhpGC+HTzmOmeOYOY7ZBXLMNhxpNprybGAfX56JfxoL/4wGvgOZ
# DATA OZCZA5k5kJkDmTmQmQOZOZCZA5k5kJkDmTmQmQOZOZCZA5k5kJkDmTmQmQOZOZCZA5k5kJkDmTmQmQOZOZCZA5k5kNmVAZmVGpVq
# DATA vXRakFm3G3SLzxDILLPifFKOWY3ypFjp1WqN/XKz8lZtHkFWCmvt7mJOFn3Kykqv2qjz5zIgY+pzhTKWPzcank85XK4UB36jmKd/
# DATA 1Wdff56DelHOd7qlZVCvUmMhCqUqRaFY+syvFz3fB4LNK/nFiQ+3ceM4fFi9GtTbS99UrS3g0Px6FVwyr1zKNyueX6sAguZXKeP8
# DATA MpPfKs1jXtcu11rLaWUWRC2P6UAAgX6p0V5zCciM4pKCzChSBmQmOLa0BVTK3Xpp4/ytLXlVqVhPX1X2/Qt8VVmIbPKqUq1+ga+q
# DATA luxUNYoX+Koao+h0qsrnnIEngspxl6ahctI7WlC5SqlWbnSyULl5hNxSqFzoh/VONYXKVTu1sFE2ULl2rR22Lahcmd7bqF04VE52
# DATA F+ZlmUEPc2WeQXh6dcrYLg0x/+xn5qFwb4bUmUdBbpH+VllGf4P/s75/kKuJ/1OFPAg2g7wV6uvcmnp6lgY6v0Bim/e6fBY8m6pk
# DATA MuGwuMUK19dPWg3qwDpZp9fJ7DCP3bVYqloNhrOyao09txDn7LToAq1Dx5hzjDnHmHOMOceYc4w5x5hzjDnHmHOMOceYc4y5F4wx
# DATA h7oQTWiGPw6gxU4V7KbBzu3e+tzMSUbJLtcT6aX4/DKufmK1fGn4u7dMs4+62z/iR1XD3flccem0chHEUOXMFyOORtxVi3F58wt5
# DATA dWcqa8+7dkA/E9wdLqUIPObSyZKOfW/e3/mZX73mVxEdHdotCaA1pfkiCtXEjOVmWYF2GIadBLw7/QwgeSJDkBjtpW54IB3ISE7l
# DATA idgXXeITjJnkIKNxinFXm/VjvFiyShaftnlCt1OQxYft7SC3n4uoEIJrytDe3/nZdkRNo/hKrXjD38kVsemLWz3Wn3YHu7e2B7d2
# DATA /Uql+MrHW+9RleQjlhwqMkgZPpxP3X5Mc9bB9Vpx56elyg7NwDqsZ7Vdyn28VcTd/Jh+ZvBTunHxpptpzZEsRw3YTjjWqurAebTL
# DATA 8dtG6hk1+B9f/gsyNrmJK9d2lxXmdvRythBf8as3ijo3OdSbX+wUPo2jIT3L4EKJtPp4bckru9EwSnpKFNWv6sLEaVlxuAgA8YMh
# DATA VCYEB4DnGXq4PVdh8rpW7NjVghoP1yOTLTsUyZtc4FQSeT2roOdfWWcycstD40nD+RzjIBlD6tCxVs7Q4hY6ZM1W1JXOzLsocH0e
# DATA ujB5jH7GiqOEfV+HqR+iARdhGUyjPojmlCKcUsR6pQjrmKLTi3B6ESfWi1ipU3ohOhJ3p5O0AfCuLa3pKSO7EZW4ijJGl6FjL8aK
# DATA yLiPxYqZU67HpVS3Xt9vOi9zwQi9F5s31IK5Eq5foUevBlxWpJ/gZDnzkIyw97YaeY9T0jfBmCilV1Il/UpxmZR+2ZbSr5eKtpa+
# DATA X10tpW8ZNIg+R5wmJjSr4mqVldPP3Gzlmx3Eglo+x+xWuajtj9W6+hWOZ6V6/J01DrO2JMwF7X19gJHSzQcRbymjWJhBaDl0q/yi
# DATA ciZlQmHSwGnKlpt2fMxnQqac3k3HMx4KZQJyy7o8VyDn89p7GDe5xdtvTa9ezEvl4KNHA+2YuonMm7M/pXjPtFxW0hGkJ1OYgGcX
# DATA ifAO/HsidaOMFW3J28oZRmOmQxM6y+7PdPJsBkH4I3OLEuClKszaM5CcYT0NhhuwmINmEKzSoMmKzthUsEX+13JOmGRgZv6AkVCv
# DATA ULBvSw9BNgTsWL7Bsy9ukbUw3LzEzUuOmZdk7E83NXFTk+NnHE9V4g5jPCq4jgQyp5+q3L1hJiICPGDNJ9PWqPSChEWuIDjFmmNG
# DATA hConymmDQByXRghNizXMTy7m0AvYZmNjv4VHaxtgwtf8UITnQiHMwlWK9k2JoQqdmCkNM7ooe5LPpojmHv82TQ5pzB0y04sSKJ1F
# DATA TkGIZHqkB1oG0nN3kTzSgY568STeGwcjHqpHIQxpJe8bjVl6TJKYHfYmAWOV343Hoqyrxrp5uKkgki3LT1Ir5oiFQ+OODH3bgcIg
# DATA Y5ug6tjEd4/VqQOgyKEPd1v4aYKV6AU2XhQechAGWGoNvr11sY86bNWtjfy88SgpMEgBgQgnhiAMFf+JAT23WRBO4S+0JnGqrCcs
# DATA 26z2niqWFrps4RNYvXYg9XdNmm5jh/0wBrl1PlliJmS5sQuqiqYik1l4F+599WbkK5ltPRB8FbJBsoB/ALAXkcdacptl22DU5FCJ
# DATA hpIUMO/gvY2nicoPFXBE+XB7P446LEnNKm0AKEiW0gAVMzF2AKm1EZ90490py6f0HOu/EZqIcoDLpEzHGQvqGeHquCuzMOjQDQZx
# DATA Rxo3Co8vm7Ly9OG5uNuFT12XndawljLMeaNpiywU6znWn+NGGHRgAXljrsNSWWnsYngxv9IDiZ0GHbK0E2qT65J4H2hwBfeaYBCx
# DATA kghCmbyQeoYI2l7U3VFaR/R8d9rvHyreioopu3ESrqiS7kGGVMjKgtInHPRipY5IHSR2glIRj3toh1Jg6OPnEbVimD5/9rSjhTlb
# DATA emM1aGc6P9em80lZYU9ZHdre878eFvYAI4GGXbJRJfV9PS3s6qhJPxOSqscRJNJ9/5rldZ5QsaxC9nkzxeYVx5cixZT7jdW8Uai8
# DATA C42MIKkRiZg1cd92h4Yj3Yndeo+1S4QrRlMV1ieWSRO9j37HPW9EqeWM3gOS2UPY5UIjo3qT3iszE9i0sjs9hoUXQYrsUN10Pe6v
# DATA ap5iL8PORfXlqUWwzMG4FhMCV6whOS/oj8MCYxni0Rg1OglNMxMF58BMV2WbDRn2A9xFdm7G20o2N0SLbS10trR5Cik5NWVRcm3g
# DATA LqyzLdh6z5uVl2LNDsKWEr+2qWb/2+yb2b/nj/5+9gNTxr6dfT/7HdPF6NPR3x19OXtiE8aOvsaVRcDZ/43Ls9/Sw98wouwbj748
# DATA oYvf0uXvQSab/dbje/7AjLN/kvuOfqNAZk9AUqMXfE3//kaBzDg+TxCno38AA415Z7+b/UA/0P1/dGyzZ8WWlUaOhqfF13nJypA3
# DATA sQ5EczhRF+fJW0zBTdDqEUdq5R9AZZEZ8uI9ivfZyxOMU6+SRUJE81iLMntrPhoOZ2bbtGlHcdk0syUFc3FEM/GpJAsvV9fnb5cd
# DATA BObue2FCI1BbBmwupHNGm4l7SfT84VqRhT+mFjiw2UaFd+5cs9uepXeezgxMDeBFYwjpTPtM4Wgd4m+cplDuOVBPJIJi59y5+wHd
# DATA L5rmOc2p0PtdDMSE7Z99wIs9uthf4JltWDNX2ziLze5p0c02TIrjnDlr4LTWgMaanc4IeCGcWpdoAFzE+L/R8H+y0f8SB3+pnws5
# DATA YaHOnkoLugiy2UIimW5GWZUsRguMM1lW9qh6oqbeENBTznvrwYO793PqYKlaGeaS4T2jY7IfeGWHk4ERGk6JlKY0VmWpPQ86T/WY
# DATA uynezFQFj/IaymBZAwApi9rAnKVGQBZwNhqHHfhGskaBbQzkuJmis/BgYAzbyjxgqwAcKjEPBTnF8U/oNSndjJ0qyWHCRynVPS3H
# DATA N3N8M8c3u1C+2WZjzUYTnxMZyJdr8Z/G4D83e99hzxz2zGHPHPbMYc8c9sxhzxz2zGHPHPbMYc8c9sxhzxz2zGHPHPbMYc8c9sxh
# DATA zxz2zGHPHPbMYc8c9sxhzxz2zGHPHPbs6mDPmpVmrXZa7Fm5W++2niHs2cL680boM85clXlMCRPaVqWUOSzm10rZXC8Ly0myvZHJ
# DATA uE4jrIbdOXxTuVGtCqprHt9UkSy24iHvlngI+yqNR3n+0FopjUZlHlu3jBdWs3hhfrNhGFQZQtpPKp2GXy8v1pxGhapOoyd1zkpe
# DATA UGs128FSftq65JWElHZByStZNK+Nk0cPnVvyysL4uqDkldXTJ0oePXSm5JVLpSvRSMrlxsU1knLNP0MjKTeKZ24kdvLOvZFkknfi
# DATA RoLknbWR2Mk790aSSd6JGwmSd9ZGUvUbV6KRVMuVi2skFIszNJJqvXbmRmIn79wbSSZ5J24kSN5ZG4mdvHNvJJnknbiRIHmnayQ2
# DATA sLXY8CrV6n6l1is3K/v5Sm2Q95s1r1LbLx8HUF3dCE5Dw2RL19Aw2Wi2aJjlVq3UqJ6GhlkMg65v0TDLtbBRMTTMVrvd6bQtGqZf
# DATA lZ8vloapNvPK7M5y9qhlN8PH5Ak7mei2U63Ja+xLtk1kQsX8dfGe+a0Ki0tmDV4yKzSwVUYWzTKhqgXztSHXePUs+5ieBS7fbJje
# DATA TbPJvXEwyKzRHZdc9cyS5fnFG/RK/UKeL96dehFX7ZCUF/lSROIKWAgESw2LqE9V7bLLBc1mEx6Yk8E72WO0JFXsNlzwPS9uF1rJ
# DATA /XS0TkfrdLROR+t0tE5H63S0TkfrdLROR+t0tE5H63S0znOgdS6iOfeilgIoYnUOpqeCY2oGFV257hcrjWq9djMzZ1GP8eFhPKYR
# DATA h2SYT0e4cs3Hk6XKTcXGfF0dY4d+wHDS6x8azhUjEikmVK/ewP7+7RJjEd+MXhWk4js4Zy6nlEf9aeJBsNlTL+JnVZRWPX/bK1V/
# DATA at6WCu3IvJTyYD9kVOc2xeFnWOPfWRaSzTK0zpk6QRgnCJMRhFk8dOzUYZw6zOnVYVYqKV+kaozurCEHIe0FxcVKDthowztvLAmZ
# DATA q6NjdhlAQxkqGfQhAxmrcPDVY0CC+slMN59kkG1wIywFCfoWR5BvKuo7DU5wNU3QDOdgCarPCJsFS0YYFHUSvO2/iV49DohoBWeS
# DATA Yl8zqaken5bSCZIh1gZ6AHhFxSTYfvf4+OrnTGTNBSumm2X6hjHVdhC3UwglQnIktVuo6xpF4XHVJQ0kBU+ml0zU68fFvLYm1ish
# DATA f6YL0FMmHg9VIT/z0L9lpD9jIYam90PPRHVMWB7cPDpGXge2ARdpMOA5AC/PsCCMmmu2aVLFatEMNcHeSJre5LyDHlU+Mg7He6EV
# DATA msrdbpf62tZ0DN8GnqPJ1TiEQlM00QI/yl8tM4+EZblZiYmq1KEYyKyDadezgncnHrBbjLq+nBLrGXaM/lMquqQmcx15IhgrXaTU
# DATA lkkhswOK13TMvlUlPrQBNfB5U4pxzBM3EVgxEXA2/wth85+UdHJVlCLtnRLrkSdvRjxiiloir0dDJG7Iqj3UtgbhWvbJ05OXfLbU
# DATA 1Y5Tl57b43ER4JNFAc3zhp8s0yFdCkDJlJ3eEiMVeRng7w3Y89pEWHoHq3quveNVMa2NoXFCuW9F/mNcZcSCgwCJiMZnMJEyV+bm
# DATA JjjM++m0W+MV33rw7js57879+zk1Dkt74WFBabkDYinzIhFaHEElNNBKqqzUSKVgZD+jJJ03aLAdN/BogmF7DVHxvnQGsuFtPSzy
# DATA thUJVYl1im5DCXSo5FE5dpwgSlgnBM0vHLahCDoMKX5KjzVHtZeqa08vs4k8a1aVdS2aM9uBHBN1LTgr1rSOtoIpssGtDhiG4s8Q
# DATA GCnMftG+ZwN6fKgkMVUsC95dzalBzHl1THdkgdcNov50vI5meU+CwcLVKp7lC2SB2/21s8GdDb7UBleVxHninSc+Y92tNN6vjn47
# DATA 12mM1CnOOfDEU2g88OKriRJs3It5kMyKj2sX+jz9bDoCTrDg/Rx7xA8NooXu6EzbEJEZYCw20sbG385EY7Z3NhZyT3ULpHni662X
# DATA teF3H8e8uWFDvyJRAGyZcai+4OXrxkqcSO89GeOjCHPjVW1x1pO9MY5pDKaG3Vt6wwcypndBbV5xy4cw2ZBK0eJmsWnceh3vvK7f
# DATA L4PRfDSUoaoMOGPx8Js6t15TmxO5Buc8DCtd6vtjKjPGflJVm3T4TjVG5DwZjHNaahucO2CKk56E21HRWhGPd4Mh1amObQuayNxO
# DATA JfDnfpco2Kabsb+oRMchxLt58UBbXsdH5OfReDKFojpLiVtxUAXMZh7XVpaU5z5lHPdNZN4fsaKKuYEqeThhlfQRD56UQf2+ruqJ
# DATA FZ/rqqCuq0q3gku/Hvt9X9t5ad6LyRd0BjTo61lOyvbRSuKK1J704mm/w+1SzNkhLD9sPMfUStTVpYALHtuXZAH348MBB0H2OXjW
# DATA AcThLRl6sOg/jVs8cCqJ+emQWYgqpHVA8GF8oPTKtekcTHo6+h+OWc6e6r3H4ibi7Ob1Fu03ZqczWeMUTKC9zeilqLPje/ADM1JT
# DATA GxdIKEAW9e08MQKpfggHOw3n4VDf21Gsx3RtcF1i3hVXtEpPIOL58Ksb977yrCNiej0j5Sr0wv5I9Wey4Gn1RSyDTwNlnIEqjMLg
# DATA EUpYekzUPaxZdsIBXmDPsBRYgUKR+SBj4dEK7KmZsmNs8LlZ/0T9jAYbMsSfL9v+iy8++eLj4dZLf/W8/0dZH/YfosOIhlNAVUeH
# DATA 5/4OrF3WKpW/UuvGc//6xWq19FfF9L+/Kvp+vVj7K694GRkwRZuj1//Vi/nfj3/843tTIUS0qQOJOjzOoFJsJbwXOc/Yj7SCeHfe
# DATA eZt6DV7mpPYd9zu8hE8PFCisl0QqhWzbPT5so79/Svah/hwnL/HohU6/H7U8dfkufdW3jM2DybSl/DP6Co5kYTjQ36dkurz00of3
# DATA bt+9+/o9bKDe2tp6ic/YvKQ2WHZlXzU7m7ZpMtkJb3STrR3ezYiTIVtg8F2nXvE6qL7X2/2IZjBbN1+SrdbdpIB8gJvv/uGwvY2H
# DATA ct4WzdcbW9YO1C12CuURej7Nra2dHe1fKoSPo8m2v3Pzpfl9n9mo8Tmyh+ohegP1jgdDfnMaUNhGbuW8j1Rklr/7k9xLnud9PpFT
# DATA JDd83u6QGwSPX512sffRr5UbldwjsjLvR3vDoH9j6/7bb/7N2++8s5VLJp0ovvHRFl2n4WErtzWKRvhHff/kix2VPWpjajge09Dz
# DATA y1/qjaoJB2hf4MVy2fi6OktkD/Fu5rSWfr6DsWASq2MVKv91NPjBV7igDvklOBiF1/9IDg8VouR+0A3fJrtoD4cUcHsB+XUHK9k7
# DATA uHPumveyV1x2+RaftlmaBn1FxfUAhsy2iu/8G+n+9NTWfFDeFy+hEr/0Ek2h4aZ8yHSj7WiYjGgUfiiFzpP/nRsoYmQBr6DjEmwA
# DATA /lBgayLBFGp7K7+1gx/64XBbHqSEVP0SruHJcVjAfgLeRrw93vrodv5/DvK/KOabDwvXb/yn/CfXtrIvxH/jAFO5nyNhr6P4t7fe
# DATA Hu7jtI/Vk/AzWzv8jBqId7mlZxKzoxMht3Bl2aaaP3mIk7oU04r3Mw8betU/6+PA4Xrh4zbZuolMJFUMYG+OO+gN0B8VePfDtnon
# DATA qs5D7K/e3tnJ5GlCMZ0EwzaqIj+e83B6wGSnurpD1c7zN8odNdVVGNNwrGKnr+/qeH5U/ER+0Ddiz7fcxIcSt97uULFsqcfD4X40
# DATA jocDtTfcvo+mc91oj+79/IsdufL6cF+OBNlJna8EQb5LNeCTz2uVL+hmE4sdXWmsrLFePpc91i87qvGcJZNwGloOuPBXTNal04iG
# DATA dg6kr1gsRr4/h6O3HMktsvPwtATDF8bzFx4Xi3OXdrfUnhW5lr5vebI+GCbTEYYrml1Y0VSJwn982vMhpUx6Ct4xuE2vyXn+znxi
# DATA lrfWh59YzfaTn9GTOLV6XMx0htvVh56zYsZZXqDhMRx21AFU016ng20UMm4p0GSDujc+54eyxzoEZQ8/jZIvVWsbNN/XrWgsa8I/
# DATA wdoSHBveQHG8Xovbj3C6Bv9Q5aMHx4c8fcrJfLnN9REnGVBw6JQFpkemf0EFiR1Y1PcqWh5sGcxpmd6nFoluCv0MLik984cPmiVD
# DATA MV1MegH2X0lzNb3fLkV2GPJFcWQp06XwIITtEowPX2NhwXh8yMJ20ePdLXrxMGhPcaDcjOTovGmq2tE3pxlIpfZQWTHcq5pbdrzr
# DATA 3pZd08wj2mceozuJkwIIYds6nByuvP/ww3vvv/fO33q/lG937r1++4H+8vr/dOednFeMgfQwYXLq6Oduh0NLX0Hd04FEnppbGAyy
# DATA tVGuqYES7bDwKRXctqoy17hppi+Z2AnnjFY8tV3LSixQgW1/lLkN/211uJagu5Sn8Ckv7l18NLleSHN9F4e9YF0W8FeFBqRe+Di3
# DATA GHQ+r6oEh677qxt42nzjtxlzWl5O0+x8ZxyPdm/D4loWbqKXaMg+3R3G9J6DPGa+EUAyiYRCJZdHyW1xj2YKcmdpgIglVRE8qW1e
# DATA HYpuNfgOM0UP+PgZX5SBnQ32kxycBZPpOHwoWyh3H4yn6uC1/ijW5265mJN1U76+ky1Iq8WoQtVGFPxUo+3s7ZsNVzrMuR5wZQvd
# DATA rJtkS8yL2Cc2sXtJsS+URT9fH63qx0aZZHowmQTtnh3XTxZLbdl/m+a5vzbT1cm8rIG9eX5/3Pncz1XFMmAbGnbncLKtvik7+cYJ
# DATA 8taaZEqkFrKX5QDSl5hfu9jy0Z/rHijaJmMXo7GmiMYDKR8axtphtng8yaZd6+nXXv/5ex+8886xJUdP0ixp2ZNpeVV1cb0BAYcd
# DATA NQPASLStqjFPitBz6xl24fZ4j736d/kXVXRyG87yPQzU7zQHyCujm9Kk915YFWPVM2zCL32CboMtph7kf/BooiKR6bD53MZ2OpnB
# DATA fQUVn5wn33iCoazZx8Bweq/zPxBiNQH9RI3411971eNpZ8JoUNXV2g7rgvc+Bu3AY3SPh91LQ3gp2x6NT8GIjJo5Q+Q+O/dfxyxs
# DATA 670Y+7jTGtk2PvQWX+9G40HY2UIZUUV7+BDmwEOy33a9rYcPUWIPH25JpKX4rqgrcYxT7IPwItx+m/n/SvUS/Trn/ysWfd/5/y7j
# DATA v5/86Po0GV9vRcPrZDp4o8NJLx6WX/rxj3/Mwh3Cq8XiiyyMYY0BK75YrohHoYbe6g1c97QZ5fFsq9+nbmGNVxDLFLWK/oY9Tfpz
# DATA L0jgG9RfI+iDjS0n4On9ibKCaL72ppOob77xHMJ8S/qrvZCUH8YhGYxtf+S8f3LSGwsMz1yg9pZxXnLsp+M+RV46UZ0EusbzQOpj
# DATA eB3Fk4n8VLJdRs90IFUjBOX3bbuvg3VN0x+vdchFZAqGjXasqIzDT0O1FIi8kQlowuWm3/vBaG8cdMKfQ/hAv3gxLmaIomySkQsb
# DATA yrZpmpSkniPpaZckRN+mHmUZHxSpfk4Gf8txwxMevsNy3vAkFBtEt3hD1daODk8mGSN2myoPADb87MpMRt4xwcGYiZ5LcdB6pis/
# DATA FaLkYXI4wH6Zbcuu5GRuzf7P2Tfe7A+zJ7O/zL49+uron2e/pc/fzP7sHf0dffjj7E/e0T/Mvjn6kq79wTv6avbt7M90yw+zP9Ht
# DATA +OGr2XdHXx/9V/qJn/4Tvt7wMI+AZS8xUMOjio6ceywMYNRvy5dE2YA8n30Y25YfL53uan9Jd5VPJCTTQ/K5Mx2MEv1bOMQ658Mg
# DATA aUeR2CfYcoaxdrekJ2vik+nkeHLM6k5qwjt4hO5jZGa5hXSaS6YFxX43k6Il9sPcFBMvoaklopUtcCzNH2AGucuzx1VTT4TU7lEN
# DATA 2FaTUERzGG/vSLXYWT1PRS4u/bnbn0KJZuE12KY8/5b0rhjLCwwi06JVUs62z4fu4Qz9ERkXNEPLpsRM+R92O9aMPpOfalp/7zV7
# DATA Wv/a2/dev/Pg/Xt/m43ywjQ7kw77bdnnltrg6lnGxC95duEZSSxaXoErcMKZsrNQdtMht0H+UTVwWVtWDirjFod3SimywQVVXuHw
# DATA 3n7lRuo8+yTzLf/J58Vczf/C+n3nlY8LO9fUhU8+L+VqZcyD7Fdb3cJ/n31Hzf9/UCP/FTqI31OL/zN1Ad97s3/nnmD2F+oSfqAf
# DATA f6Ab0Rs8ydE1uvIlXXvizb7FHV/T52+NG5u7QnEU9iGHsq0zgQYqsyPyIYYP3XrhMrOyUk3p5nyXKuCPtrBjNLlx/Tr6HpWvJgA0
# DATA 9evBKLpO79r6ZHk+F6vFhWz4X2e/R9dHvdwTdH7UIUryKKWUJ9xlUvq/xW/oEP+RM+PPyC/6Ovt+9j11id8YXzdNU9kP/P+z9+7N
# DATA bR1Xvuj5m59i28mdDUgA+NTDUGCHkmibYz14ScqeDMWgQGKTRAwCCDYgiUNjyoknk5wbV1KZSt26NVUzc1L3fgBFiSaKEztfwfoK
# DATA 55PcXo/uXv3YAKjYmXPvTM4Zi9i7dz9Xr169Hr/laEsrqaPPXk6+1WAdNBYvw++VWesDvXkBq/MCGob2n0E3n87bfcvi6Sx4+fOX
# DATA PwS2bhaPdQRCg43aF9JgY0elfm+EGD34b3A5V+OkF0wEjsXHrKG3e5wq967X92V1erbO6AIvdbWxpXzlhfy9uNprrB9/S+59d3H/
# DATA crmkNuOi3Xu15t9X1dNL5cW3Ulb2BupxqhDc+HoA6nSMymQ1u+dpDS72tVo6IQ9g+wo/2VvZ15SkZq08Y+j+eOvO1ibiwciPqqWd
# DATA BL+DzfzyF1/+sWI5gN7tuPOfqsJPoSJVTHGGL58BD2D+oCrXc/2Hl58qCvsCyBMoV/3+uZhVAjKM7WQa6/I+7GQ9bjmF8GWnx4Q6
# DATA fRJm7AWckD+oraWWPMFB/Y6FHdXjl58qKUf2mBVRbGgAZEPJ7ehtjM3RsC7G6S609c2yTh8uDwW4LqkAZ3BiLA2/0J6lisBmRMLk
# DATA FYCvDIMFWlZkCc/R/KGK4b+NRsihj/RLLpyHh9KvaBgvP4ms2ucvP1FzgmQMx9JvkbY+pX0bP7/wdLrhvFNkrCbsOU0kVB2Q7MtP
# DATA EyoBDw0l8HJjt2OrrW6ppVH/w6znrm+xAVuxi4e16b8VV5BV+iI99fwT4OxqZOtbm1W7GecgCB5RKV3f2mpu3d/ebawuLS897G1v
# DATA 3L23/sH6+xvNrfV7G3eaD7bvNDiNDUrHj1uPsvoq4D70UmcXpvZL1Znm7v33Nu6hsQIHQaL45r3dje1763eaf/3BbnNn49b2xi4W
# DATA 4ftvDYs2T7InpVWQ3t36H/Z2tx/s7Da3tu//zXcayw97d9e3//bm+r3mnY131m99p3ln8957zY176zfvbNxuINYsGmpoteDm6kth
# DATA sRVCXT1rkOF+w9C2WkDDwxtUhixVqF9Xr1xZvRIs0b8R77TMhkjz5U+JwhQFq7rgJX3vLoptQPeeHIJRnTfPKFgi3DPEBMLiyhRp
# DATA UFEUHIiqyyAkfKYI53PV7+fAc/748ucsDPKbp1rXEhH8uL/CxFeyFvq6K2qcT0JjuSk8zUUAV2Nv35HPwfQdN3ujCfvQwNNNM2Tb
# DATA 7u2pr/YRzA6/K2T52q21yca2krCtDbJsmKs7zqNsOOyoO32aWl0IoUii6kNbbvvgWdw5pMACxK8wPrOahyYHGTgQkxYEhRRQBzf8
# DATA WQOn13Dm7lE7d8GKZgRSqgBOZPVN6t54uN+oXTM/XgvLBifX75DJqnNJUY7iOc+J5H/x5S+Rs8Ij4LXAin8Lqgi1FZQAApVWdemX
# DATA P3NYtXMc4yJQH/Apz18ezgOPeCcbgQk9j0xGTrTElMibSVcYnssJCo2fo1zze+gcSA/eofI5Dwj+Ub/ZDwDETNhHasMr+UIdcPCR
# DATA qg5OK5iw53ZJ4vPObh3FfZtn5vko+Ez15Wd0bnAngmHRCewvAIviuhNloJzl4KLWA41XB1B3TUHFx4JLvCHqhtEoluJ8Yy+9vb67
# DATA fnN9ZwNOo3S/XNPfSqNM6b3sDHV2lSTQPnrtGesqr7h+FT1o1VoBmf4BVw5YNzLD5ySAgIwGD60sTQuqJEvFOn+XOB23shX3Q/9p
# DATA rsvm4oG3SMEggZfA+iNPcbYpPDF+V7gi3i7Ax1wFPYFAnEzuhm1yJ1HlOjlOCGjnPK8GsjlZo7Q2NoOlLStu654anti+MBZSKClp
# DATA Gi37MKqSKD//ni3XOoTkGRhYcXoLd0zhkNB42O0g/I+affxTLw0FYMET7LDuPfVsnT7SB1PZU2PiZ6TGnMQaA+MmqOJK/rShT1da
# DATA rnXpig33P90f99BiOwT1mxwuRP8wTYCuSgxHPcfBpJtb61QBXETf6fYPWt3NrUdX9UOv12pwhobV53rGWLo3j3WXwolnCgeocg7o
# DATA ZSUjJCUol3E6NHlJxTJeYKBIbdxTQnfpkq6IbAPg4wVHGu8fVBhjccm7uCZUJBQrg+wujh9WyCR/QIoxdU/4DJXmL6LHA76gU+CG
# DATA lqOeIYv9FK93kkMkpJ94LrRq4kBwtr2ekdghwTPw6ic0dFBNxS9Afi06HQq4mzgHdLckp+VuvzKjdTurylEBM23P4S4oDq5a8uUv
# DATA 6eR9hl3/Cb74PY/1d7yqv8eVwPvLLbhhmHHd29j94P72e568FJtina6jz+Pl3zk6V5a4eBl8Z0lwPCQRuilPPE+wZ6E4x+MqaMnK
# DATA LKHBBCKyysEXJKAXfoT+sfWFwGvofOJwb6MVjIjaoVcrlibWF/IBXvt/SvAeTtfT58aQK10/HZWNuUWhJPUx3nlfJO9tfKfx/vqd
# DATA BxtaT6IeeJ46eBMw+a/lpYD0lRBDj/l14WIQdTZSNUwZRrTnn6OR7bcobH1BWokf4EVdXK5YN0vaHLh4/T6d41KCrq56NMTuHLcx
# DATA 975iezp1gr1rqvrz/+BrH2pLaWrFeuFTbwDq6x+Zi7f2qFc9k4ZTHVNhDaoLU/2iHe9tvny7ru3iJgtCLkzj75DF/VjriAI+RvwY
# DATA xvQFDV0N6ueRW63dtmApa+YnrZUrV+Vo2p1jiGZsaA+BGhcpWy9bYRdGS1g6PIjbAWGTHZ6Mex/CJkMxuts6PWi36tqih7kYRNxB
# DATA uZIcpL4+nXpUoxjlEtbnjIvfn2RP6C9jq6FI1CYMRB2p1nOXL+/9/ij06mWrWZeSlRDLG5DcijpbcGqGkYA9GM/oAZis4QP1E06w
# DATA gbUk7ry7rmZu58HdHct1Qcs4cKzcc0SIkAaNai7bzmA351KAINFYIzlaT5DQn9EeJYJSG8Ec1mSKheEuynFANAT5EDvkU76cJkl6
# DATA mXp4GR3+vV7qNXmEaARNWho77xU6RXpg7E4pOm72MqGDuBakzP1i2H+MomDQd+nFUCa1CTpCS6m70FSi1qFVPULf13KSlLzVKYP7
# DATA Xv9xsaFEmwFQjIduRyWawpXTTOoLIcPgccFq45c/ghPkE8W1/ijYLSZlbOAMLsbsEGgFjpGifsFkrZ4GzAIIXNs5omP5Z7+XLKFR
# DATA L0HRP40Ki9QrYnQ4jShg67FprsCgV+q8t97iNYrDroHbBXsJjzL/oXb1zs0Tlm2cgkZaMSSLaieiWil1UD+wi6lWgKHLhzaydp1K
# DATA 0PkAVFr+jn7Q+7AH0foG9pW/SL3gIh73txo+iQnyQlW7Xgx3BeCRXgE6y32lCU6aPulof4XzWI5PD46MY/ThE7wbiqEUD/8ewp3A
# DATA K+4AzUPqLrc+H1KdHL4KuSOGpQ4xzA5yb0BrwHgarGhPLy8izKX75XK8SjFcj0LK9r4W/RKPAq0ogB7syZARnjags6OO6tkQXXi5
# DATA 6n2K/oRWke1rdw0bPMdd4jFwt5yVMN8UUeWUbwVL7HWOSCQQEzHPl/5sgI5jj7OIpGSIw7Q0eAmhRvYo6QiNnsrjGLJ2uu9wV/0B
# DATA 0REQB6qCtvuUP9CXIdxhYxwvkkB1yB94tDvfhvp/+EBllvwPinP9RgnF6qr88h8tFyNVpWLmeFdW0pm6joJoGvBx5IGGQ5Lo7F6x
# DATA Bs4p6JpAmNvjQekGkUmW3jrI+13IpyYmiL809S7Cg4W5Dgklkfe7jzBTUN4cZt3WqPMoa476Mk4KBAGnLJpUw1ArR6SvGmllijz/
# DATA UxaIrQMgCfHPwMKKM4uKDLDe42X8y9/AuUO3lqc438+EGVEPVm8aZFbhcTi7w3h0/VzVrW7reMf/AbDT4g67Yro7VwtMAb1sPBq2
# DATA AEiCKEFrJJRca7BkAEUI5t/aZgBN8LgHIb6UR6nbOsuGeQKZXJPW0QhwzPs9TCCLfqI3GKyFgtAJbcU0ZCw1MQcby9/0iam/q521
# DATA TrvyKLUv6DmFhVQLvyt8r17vh0RskXUWE6NX9zdC4RJHfE+j+lVuzd2XYiHsNVBQFuoScYVm1B54CPLqYyiI6qgXvq3403U3fhvH
# DATA Ze+jsOHOU42elNaT84nVhGibw/2daSYHtxfonerPLL8ulGyfokT7AncnSLXGzV3r/FDagG3yI3YU+SOoGZ4ZIw8bKJ4V8FuytNH1
# DATA /beocyO1JfLi544iwvWEsYsVs4syaJHeecE9kqWy+BVFHJ5UbtrJueDcHPh8ix3h2MnkGwmj2hIuEwMNdXpVdHY108vYXuo+/4hA
# DATA lPrdtkFtQnJa8M/UWU7Y0UsKCPWodvgHUCi//KHuQDW4W1L0vZYndKvsQm33L88oFtKTFxE391Iz52BPs5yTR0WtOaVA1gTZ0Dbm
# DATA ekVY1AEjj6B/xOrq/LPhHDvFc6FVDYKXapnI64Ft2njRF7IfkpzgsRSbrJLQUa6FklZ9juhETcZG3EZ/E4SxcMS8YmXpDEeNwikz
# DATA XsoaidrsLbdlfxC6fFSakS/j115dAm8q1BK98efrIpfgcJBz3HzdtTQ9R+0G5l9SZwPieGclHaQhAjm7FmuATUhGfazXDlT/cB2S
# DATA 1qZzPMGOWJirJE0AU9DqnQlOChQr0En9Uo3412j6IKPRU+2mmoTi07NQG6UTgrrEazb3HJcAjPokK60mFwjgL7wJyN1hv42Sjvs6
# DATA Tjy2DM6U3tphl6PKlC07fHEN1h2mYEkd64OfZAS0TTDa41OpE5IziaxVdM01xuuCs1jn/D1mnx8AOGypmTtRoqatR3Zy2DltoQ91
# DATA sYAlusfFvRuiroQtidPp9xVmHbANW71kzMoZfdwi03W9BDRDl32m3D3+crvxUbQZ6ZkcXHHEFJCdG7nE/9i712uOjBzXPT8U0UNi
# DATA hxgAgFX0v3MbIt20bV9rwe/dv73R3Nld390w8TCbGzu4Y5mJIjwQnLDcGTsuVLIXMdcZy0N5m9xUwKnVEgecT5tDkR4c+7SxUfnm
# DATA SxEnxuEyp50cwKrdqDBS9eVxAyN/by4kHt/gWCWYSM8ew73SoDAmGk/aQcKpI7V+dPANnIG/Spb6165dszdiM8syQHw7IxQJRg7O
# DATA HnX64zzZvLv+zkYlGeeUGAH8AR9nIl10b8S6P7VZBoCGKWokpLvk++P+qJV8T5EEHOy4kI8xLnyYqakdZxh93kHUIsje1eZbLIZl
# DATA jAc23JyDEYkFVLydh+6E++4e1fczt6TUDrqTiTfp+W+A+iDFr9Rics+KFgjLVYI7m/Gh7bZ6TQKWBL1yk6X5Eg2tQrMMMf+HJx1M
# DATA Ay9cORlzhBlCuwEkrRUH/EOoKJtUJb6QagW6PdhcE9qDyoS8qm0IVCBYzeMO4LThmj5uDdtWnwC232KVMKnVMdiEhzOtXCB4/BO6
# DATA YEiFzx/IOkqRYk+1kTdBKe25unx+Qp4xnpYI/USsevxnBT6FnsWXJ1sjYTkQcjGkOMWHKdkzMOH8I4DF+ujhNyPQcNJ73nEuIdUi
# DATA 9OvFl78jKzYooZREjYakTyJTwRcWuHhjBElsaI8oMBnzvZul4oeFo+f37vhjXuqXS2/VH9boz/L5coWC/ejreQat3T/JGekHaL6I
# DATA D5XMTOH4NG017UBdcgvGGnzB/obuERFOiv/dK86OX015XoMimXnkTLlOvxHpm7FL0GmNDPjsMZMonquk3RJ4NKh7/KCEoGCOW3pN
# DATA HUkQB7W3tJ9cStbKe/U1T0yDioNZgT1Bb6aO71fsFQHX7KdIwrzcHG9kRgZ6o9+SNokHDr4f0yyQN0hvD5zi3w3HUCT1I9pMjhfy
# DATA b1mx/4IC0knjqynLYkHn7vaRb7iwOgKb3gcuGUa+0Vl2/KL8fF1+UQlasNYkn05FIeGzgrkHZA+Zkzl1MjaReue6dvbO/FbYWXLK
# DATA DrBBwa7NHeD3rD+EcdV0uuG1j4Y/NTVOIXNz9T/1N64/c3ZSLjBI2ddgKfyqfHRMWlCxGPO3xd8atyOYBv3MzIAoFA5J+CEHVBpr
# DATA 6QJ+KY53A8Vq/yPqEH9AsZkefwoMOM9NPKHPuSi3AvQXE3Q42w+e7JB4BVDF7uZxXpLtmyUxclpTMhEVNAIaendbTWqnp2fL3y3y
# DATA nalUPTe9LJjlYD7/Vc0PTYHxfv0DBhb+Oojk+AJZ0if43x9++YxlnIvO5WCAXhV7lOyEfdMbDdtzdNwLbN5MEU4kO9AfVWjJj38b
# DATA whYUV0ht/E0wN/9DDenXGFz59OXPXv53Zt56fnRIQ1Tr9ieKa1EVsNQArtM/RIr9RNX0PBSjPjMxLwzw0iiIGmMX+60tDhgU4LIs
# DATA KKyuaP0zVYVq57WlN67qWTk8IbrBdsi/juxuDxFZ7SF6rSCc6n44K//kjLiAKKLa7Bd48qEzIj4QYyjS27OLxRTlvNF9F16i2DvS
# DATA iauLum7sR2EJSBmJmvsVyfnYJW2GzvJfRJSuL2Lrefmc6ezjQI8ZsC6tyjS6LZ0ZgMdOz53hY8cqwe0ozzbAyXcL0STLZWP9R/kM
# DATA RDFwmq4B6NGH2Vle2rvE9XAT+/KTWvZkBKrg+ezL2pdPqt8964W5SEPt9cDdbG7j+hwHR6g6jgfamZ5qvfc5mUbQDZWsf+ARRsr8
# DATA esTXLei88VDWLB9SveNEOPbntKb4QGrnRqdqorAb/5INFEp/lWNni3E1cv1r7b6g0vSpRiklDGp3VrW/MsnpWJyUllM88GnE1u1+
# DATA LvDni1h+cEEN2G6hjRexWqKLPMUFxnQWV0lafaWDi/WMocE6K2m1OdJTK0757u6jRstf706wO0DJUBDUYn3Ai+bL8Tj7uvaF4h/s
# DATA ignYc7V2lg3gD1ZUCU9BK1DByZ5WNJfnaHHQDr/WCB4WueIU+Af8XDvJf45mNTjcEZkigVgpNWe/AWccDBe1IeIvP9FHu8RIEMJg
# DATA xAkmLrXpzd/Qs7JnN/g+jt2CVsS3FhcPgmLcABQpqvzRmCWKTntH3C6ilezoKEMFoep8SWsOZ7GreUZkKp42pmJ9D/z4vR4PynnG
# DATA h7Vw9e3d4mnRcBG0GtbWdI8GSM+dOOswBIkKBTFITr0w1lIket9l6FzcQwRwppOKUO86fWu1qfFagFEzo1DaVBJwFVIRpvFg00YD
# DATA ryiFzPsC1w5UkfyRIlKA2Gy0E0eqcchNDNRDwAiH+04zLJe+or5Uw0zRfwcEUCBeb0U5e4aOKOXF+DYuxt7Sfm1o0IrwSXXZ4BfV
# DATA dRm5HKItRENSv0bHQwIS139/n+HQ2x18rNYUkgEAJriSUZ6go1yr3cYnSiDLjjofplHr5Jf/VrhzYbP/RFE/CKY/xlgttT6fURSo
# DATA 1lAltINewEbBLYIBaFAOwbQ+Rg/Kn8k70ydiYXgd9ngCIZIL//IL1Ab9QSk9GHe6kEgDjQjC5rN70smZhQBOCJgQ+ghXBy5OmBzA
# DATA uHjA6+Gg3yUTN5yYWlYQ9Q0hH2rWA/ogYGK2QUFegZ7qEUBwdiF4R1XYw8QHJn4M4IrVgVgLRygh/mGc55cuxQIefenLJqCAM1Rc
# DATA l+p8eTOghCno99NvflPHJhsSladMjOvK88NoO6BTwiwluxhWjDf5/VifORWIKkswV7IedjKlz9y4WVSM00kh1OEkFujexb5bcAPq
# DATA hZwcdjoMldecq/DojTKG4omaspbhGeEU/l/shDBrVzjnxuQ4RO6oS27e29ldv3dro7n7na0NWFbgZmqHICMjnN4+ge0fnmTtcTcb
# DATA phNfa0j/Kx30+90ZpMdcmCRhZz41f240kqIqDA8qF3RAzLyaD9aNQkvql9iEtAupLU34Zeew5XkCPcJXeOwaIcfG1j4lA97vEKfu
# DATA uRJLX3B4sOM9Nf3wJVhb3BaXk/RGaBsJta5O8CiZyYwz7bNiM6rxXzfWYNdFK+QHdZH5BmXKCHfxaLhrjmyHiK3+TMiX8IWjLYMH
# DATA c6vKZgueX8QEz+dxTBo0M3/GMfozhOsprHsW+5/ByOkqdtht0V3MaXEqa1Azar6TDB3zxPKL2B56DYFw4mLL9Dl65txYNJihiKII
# DATA bfPWtPsbWJsIcMUNTeB/5FsxGgc/11IPWP4ImO+CFO9R/bk7jfUE+U3s8J+4gRTu5RhvuRLL1MRPAaNraAeO0LzXIG14JZG60cYe
# DATA XuZJ9VfeNy+tCrEhC4jMUxG5W/ggI7wdoKsHhkf55S4Ue6BKsWxQWHCLGD0hnVh9Z0Fd/pYv+GLLSPfevdP2fqb5HaN+r0+q5u+1
# DATA SXXN/FhVL66/0TrYd57ov5fJT840FmczhOoxFeYzDIx4mlzsfHiO7P8pOUb8GPBQtCuAxVP/NIiQ2CtYABCE7bBk6MS58ZSoJ8sQ
# DATA vWPU/3XfbxRlCfLcZI0T06Cb6cUEdIITlPlbfUyaNVRMWVUWZYgCB6+61rPoaF/1hEYF3eJdC6X4z4p7Vu9Yz6voVphoX6yZWnzU
# DATA hGsoXQOJgj+DoI5CS4gA4sWLZswXX7ptEvrj9cku/XF18rfsoP9QxzZjt+CS6wGAm2Q8oT47Es6qw7L8gGk/6ise7FXwFL6l+Neg
# DATA eRvTGsAq2457kEjuke6AHX0BJ4rRZ6AjWMyQU1fngbo7/xqPB3184L5i/avFpK5WZYBPCCVUuMK2++ArI3Mr5RGFtDvxQQBhbnE+
# DATA HnGakZjDIDgSWpKEX563EwKTYASneZf7kGtzeuIVRsr8CZx3wMpWeOTGtdihyRE6OSscqCRK0lD2iz4JfKVdY4OZkcMAoJKV2F4r
# DATA rjK78GUEgHWeCfqCAmjQqYuFpc+kZnuK2Vo6qe9doo5Zrqtkhkt2sMx10a4Uhl8Kv/Ug+shkXy02JNj4iRADCHYEVzEjAMfFBtL+
# DATA DJ5lhDwd2EWSzfxk+4dJ1WfwbzhvwDM6h6csAPuLPYPilkk4QYgIUW8Cuk87o6ItyeaPpgsyNH0Xv+qWmCfWAuvwoiy0wTkSuBYQ
# DATA UH3uuNk46ZClOojWDIM8qFPC0o8PrKWffs7PmmaZ958Z7kVQc4XU4aDqWLd0nCjXIX22Db3Qf1xm4Aldx20JS1weizLR5jrmlYjN
# DATA kX9Q7GMqlZje6BZOkad9rXs9bfWUBN5OQO0h8sax0z41Aq6LkMwc/tVu5NI1PCa5z+kxeCFkck01/EsJEJC8/SJObELQpkcXwTD/
# DATA C+5c1rhrwDIWul1brD2gNHUW2FoFEyXX82foZUsYauRpPIVlTp812lXmfgIVhM54QjCJSe9BDm7pcue7mXlHsuNsu+8IvrqWC3in
# DATA A1AyOtgzLgRc4nwN3mw6iXUiZmOmZXN0RPDZ/tdk4IgA5iu+g3tpEuN82gFAY8JnUH3WhECuJrEnHchV4mAXYFYXCr13kcboHwdm
# DATA rGfhw6ENsyF0ey5+Cm8GP2qPZG7qDQXgczU2xrQIIinc8lRmlgSrS1m5e9+CJ2lZff6gzSCazoTQ4axEYjZ9ACofIcgOfRZKkAAd
# DATA +Do7HASZzsE6A0QidaNyJROXjwaDjgx36vbUyypdj/eLhKuQEOcLHf3PGjZaTDMUNsrK7RbSQzcDS3H/cQ9SNvZag/ykPwqN3xLz
# DATA OX3U745P9XFj3alGZwNQMaUHnV4bzWXU6brMNwiGflqneuIOjYW2VwpdJ35rPwWJ8JV0cYnraVt32Y9xwMVySJN1j0SlRo7+mLhs
# DATA IxoG710T/SB1Gt48jMbu5LLg0gZN9M/VlPsdieEK0q+yOLI0Jin90sdgc0xZQHUQlPalHGbdrJVnnLO6vjDT8dIDl30zWVsKNI3m
# DATA bt1ThDvsHBqHULWH+48yyiOpCJsU99wF3w10euaZNyY2cg1/mug1brNc3Csdb0YRZia2jD90ostc3Rd8djkpLVXKyaWktJZU+eKn
# DATA npeDiUZbSkkGV86M4fTDNoMhpOzpUrGDMY4p2k8m8DRacF2VHGznUesYEUm5jtpQgDvXU0+41RjK4NFEyazU5/UQSJkrC7pqqWH2
# DATA Oi4UIqamJbQ+c12XVV1lVUW19Ch4XH4LX7xVb522r6591BqeXl1TD/GcOPZAmezsaORRA5Jv9UUVgbUavPTXfzwgIOKSrdzNhmuf
# DATA y9R/pfT45HBY6/RtHqlF8uoyv0Ja42OjyQDq1pvTiFOmaTtQRKlo+AQb85GwkLi4GKbboQvbguczc249zowPGv5RHQz7T868n1W6
# DATA 1A+lg5pwbwtd3ayHGzm9TQJqtGhic3vVgIMFRqPO54gRd8ARnu0OpgzWHXXdQMO3i9g6zb8jGB9BhYCl2EpKrC7XenNNRkaKglf4
# DATA r2sWk8UifYh1rBLtbbSk1xScU0qicXrp9G0iN428UtOIIUMH/EF3UMrswpPI26SVg4OefwLmPqQBSUo2dpp/8/EkgA7yRqnsJJ1u
# DATA Cjja8KR165WZOpo2n3fxd6Z9fVRb9A8jcYsOMJKIFXtFIwHKyEVCuac7wBslgumJmWeryDU9ibyTUxiHbOAjYfghg2NYv/4nVUuv
# DATA PEt+xiqxRamKwCvcQRWGvUjlQjuUpDDfD9AfuxbXZV3GACauTsHExD40pVIjmFhuPuj0emCPjpIUs3Y7rQ5j5wN+jpOrYJAc57UX
# DATA w2/QPdufZ7TmzXxxsXKN/Vh4VbAwHh4+02DH8k0htHKpOLZXuofop2V9BPIw1HWFMMODip1ed2af6LkNfaCxyyN+EmrxsOV6xGF9
# DATA LoIpbLUcoaKLU9L0LUP986Os5qScI/JlI37tZEwUGs02eIJ3IxnxOCug72prPWjpQyp8J+6Xy9KSlCLUWGvkjlDTepzciQOPex1p
# DATA 623Zdw+N1GfLRkKaEk0ZOkLco454AjNvSX3CPGcqqLuzskmkoc5ylrDq3PVJKJTOEV8xF7nGOuBM7IXo0usL9r6L21iuQX94jIlK
# DATA LH3V6BbmgrpMJ3VTdydyUdcvy6Hbu79FLrQ9KOSzYtHKThQB9SrsJq8v5cD8nIkphcOoBFJIKEylDjoKZcRhEJTn6FL5VMl9pIRw
# DATA BcRSOKhKINmEwprbnuudgDH7n2GLKEsVRb3SDHl0YTwNZmlU+N8Ap0vX4Pu86udv8ljCIKlhq6NW5AE1+z61iljK7Prq4slIH22d
# DATA zR6ytv13cjSux11dn+J3NAXqwwo7J6FxSb8lSvHcDTSEsTQAGy8j38ZiEJjMdFWsoSamkppqjYkZRxa/ctMILJb91uiCganKKnUX
# DATA bUkldJ44eNcXg/ctxJRv6bDJuNY0ilrAHvAEW/A1oBKkngPHhdAXqHMBlkfUz8LgBXW7Jc+9J/BymAmrD+45QQzry59BJJtOJm8x
# DATA ZumNQGGyBh8mtiI0Bc+xpH4hTFJpSsfkLl+nnyaiMAJMA4F660g5SmpH5oJxrs6rg7Mkaw27HZSxmBfndEZnrbaoro9ojwN1h2+N
# DATA GMGxoyrvnGbqq1OQjvOTVrv/2MWbrYUwC67f6OJ/pNfo4gyfUdPn/yVdRuegOTMAdhq1i+D5jC7GPEZdWFIJTcIupO5uqOkAYbeu
# DATA egR214U3iLlp1QPoBnutkBuJfZL7PXUH6/oZHmKk4WgL9Iduf2x9xT2i5Q/rT4gBI4o3HNQepBI5rYhcBzouxTBliEfhgNx/N36C
# DATA Iqj6CydX28/p2cWowozvlZFemKFHDN2uwBBJDCV8F6cAPOgD0XWKDZ7CGRIiCcmi8rEtbCuI1fqXBI7g4x0OQc0AiwHEXM0ADcV1
# DATA Q4qiOhHpfCEwcYrhU6YAQbgRgM/dAfiyXz0KD+GId1FPCOTQU0t4eCLiwm5vcGFTsURvfmPRMl5zJbvTipTSAraCaorJyravfuLn
# DATA GEaT8Yy6hDtPYzS9Uv6QKblDPI9y7cQ3haXdQPAvyhunzr/fqae/1/FzX5AM5gFp4iOLlOsk/fA9hnvt7EnFSIIZmgZbBqF6JmxO
# DATA LBvOm8n1S5ADB/8zxTHcwkahy/eLlz/ROWB/TWNVD9z0teiCA8abCEqOzp1Rd3tZSXQ6inoSpszgDHUwCVDylCwqS/2rS0uTwoF7
# DATA qB2qT1oliije3pRIUO9KQt4UjcABvxzxI47m1Kjo9FTFqSZkxAsuudFvqJqk04Qm09muKUfsesIVTqa5UkhJtKnPJQtIR+eSyASK
# DATA +OlK3G04qTJm8jztwBUza6AXpbAE1C1TEEaKesyRD+ylJn6O/yJScKLFCrwprSy/YViyup2BNJ8nwGsSSO91pm+lhEbeGoKyEXOm
# DATA Epo7VirqgtmvJRuYQAyEBfVZjqDv6AnWbTOk9QAAO7ARlijQo3tUi8Osh/LWLO92uRficigjaH8lNy7/tuXLqhrxvxyUCKH+5/fP
# DATA N7LUV+afFPf6FyHGnP5rA/9R1OakTXcSX8kdFq/W3XeCEYBSTN/DeyMPREiILRKmADUaBGPgDotUWu1OjrffksC2F7pNw1AY015L
# DATA u0DMEs3e2Avi5gUR0xWxIbA8OduEYFT+nhvohSwPhidRo6xc4TLBEf/PYYZwhDj1vNA5VIznHz3yHUhtLwxKnYo/tInti+Tlnxmt
# DATA C3a1CXupxD/4BOgPPyTQaldZOL/5pMZVgIbPIjhFNYJc0lEHmg5wD9LFtMCXX2S9T3DmCFbpRWGSr0KJqVq1x1wBAio82Ddmbn7A
# DATA cumc80KHQZPOTB/aquI3DFurpCdjMRmIKfQzjSP3dVSW9FgAUVPgStlX9E1PVu5MMULzOmCzzxOhApw9xRFVCuFqxCF558vlzOMt
# DATA gMvQW9G8lui4cZ2SVgSFg5VVQ8oJW9eNQD6X0MZw6fwY9/NPReAMJ4DwtKGom3R6TC0039v4TmQb/N/xhp+Tqhly21KT6hop63E0
# DATA A+cIFXTaYlgAKQYJrh3IgUyZ5J9MPLSu2YoHE+C5KTPmreMKUE+M0529DJJbMv29l262lRDmVuzcv+tqy1Ad+yj1j4YtgRSwtz+Z
# DATA kv267p7xcLPvbPWHFHYzUH9YACZ0f9+6v40Q0Svqf6nr54oV8EmoutDL1T47Nc5S8SORHVkdF6mKC25ACCNpajwRowAlUtz8s85P
# DATA BmW/0Cko/E0YHaXY38RDYg/jpeaCNCwET2dmlHqXDhKHjQ9jDOoq5g3D12LwPoSf56XD+WayPHvi6i7zK8dBvtAfw/XDmBQDs02F
# DATA YyvF2CnBewXkBo8Dcbk0xQG0/KrAWx4vjoAYhr2LfTEN1TBwV3pVpMooDtrXhFP5H+X/+6qwoyZTiyvghjm3SR/7GXgYGDPhL778
# DATA ZSVhjLWo2tOBd/oaoAPZdxk3uuu0VYS/Z69cfeNZWbC/Slj7nHh9wgXcuK5XnfL2sfhS3FXV94bfFfYJIQBd9jgd688tu1BAKlqM
# DATA J0w+25X6K2zGmYCmF9j+8cOfYL6nUrr1W5kiqzqKiGF/pAQh8ltUm6yuq9hTPyhgWf1BJlchmeEFg1/wB5PiuveEMII8Ei7jIKzw
# DATA p8UCSzmmvwnxrCObJQqOOTNyeQ9t3zURHtNIgfWBk0wD9Ah2TAUl96MNSsSmSO2gzjILgVc1ssEf4Y4eEZONd3r/AgPU9jtYOD0g
# DATA csvgda5YLw3TH3066xVnSUhVHFNcofmWv7zg3J9fuqQeVZJLl0wNkzClesXZjg6Clvq6pPo66KKf/4k6QkjkgL+aQG+uqJpbKVWX
# DATA BdtwH3ZWST/R1s88f0wJxwl9L68RdtlJ9qS0ulJeMEkRUO6K4fV5XygS37q/s/vO9sZOc2t9Z+eD+9u3UfNPDXnRE6Lwg52NbQyi
# DATA EKeleXn7pvvKr8UDFzwS52x9cVH/qJ/rbky+bbl3+6B+ZW11ZbG49re379/bbW7cu928ff/u+iaE76cno9EgV3UDqdkVSbfW723c
# DATA scXMG7/KnQc3m1sPbt7ZvGULOxLWeNjNS86q2pWHrbV3vQ63rHc/2LyterZ+886G6t3G2+sP7sDSKPFjnIUDubuxu715y851q33a
# DATA QScT/QJWLLqyK2vloLYPNm6+e//+e0wQzXc31m9jtVG6YE292qgQucjEbERod4sSwYXS86A1GmXDHgbgfRcmfpjVEJ46g51fxqi5
# DATA Ru3SN1NXoNN5I/nzCvYCrJG1ux4b5e7BJ+MDW54T+zXrScBgdGVH3dZx3sAqpyS2xfovNxBgVdUQsqvL+EoyB/iEmQEiQAAvoAnG
# DATA iM+DTHvm0Q99W+ZXbgAkJkbS8K9+riT4/Xr6cPiwB7ivr1/I3w8BS43C4wa493CaKFaK2hOWs0tJSHYAaoc/yMbIIp1j0xm0zsCi
# DATA rQYHZoga/A1WrTy7ulY7uLrGVjY9LRoPiiKNHA/qSFY4rhtP2g/LLnwOv9v7kAUG9tBq3cqGo63sFHbO9x6PtsYHim+/x1D1qifi
# DATA NfxUb+CXj6RL7rDvw7qTF6xjdCjZF5Vk92xAfwarIif2t6DyYwdIBC/WuRefYmYBUglaZLmnACUDkLE/QE/jH375ApXVpLdFCKcX
# DATA 8YSnTJlHrxvBpnFO9DZ52LMdaqTnjOiqaPp1RcM7G3fe3tndWL/TfHd3d2sHv1RL+sba2ipT+ONWZ0RAJ8heSzqyrXOa9cejxsqS
# DATA jUQWAQYYIq+YxV0ELaELrlrbdqur5EyhWXJ3COuZ9MekbBI6wBkNZN0jcBLUV3evsH6LteIXscFHuhYrFnFHE9Aq4REvRnYbnxhU
# DATA DkWXnSMQMbIpmcgQM0CVzBfBWnh4oiqoDRT9Gu2drSVAyoBNs5R8yynj+SB8q5Esry4vXVuJMphfo7cEuEc8hUutm8EnSqlPE5yp
# DATA qsUHMpF8lJu84fTGWrdZSZe1jpjl6+zCVfjfzY13Nu8ltza2dzff3ry1vruBT2uX3sJ/lSwQvEtF0nBV3Y7DfKGZYMC/CocTDIbv
# DATA 4sIMoBXVTwb6fuOlP8/zbm1r424Tht0c9ZVYsI1/l6ATSnQol2s6C7qdKDz44EvKXt5k+I4mvywdttA8CDccMZ1lp4Ya4wrhYZh8
# DATA RPW9v7G9+fZ3mn9zZekNJV6oKVO0fetdJfE4Xyo5pHM6PhU5huHb3Ts7HCcAfz5abq6wC3yrrWgOiBhYQ+20r6YYnPpKIAMwtyBb
# DATA 2gnYiIJC3zJVCJCYADKuMzpJclAbjvSkqN72wHdA3XBK6fLKtdqS+n/LqTmJLatS4ymtQLz9k1JtuWKaq/pdgQzArVydBY8j+c6h
# DATA A3qCHg9bgyb1pqRKk74xGzb19m8Y4RDqU4x3PCy6qCiS9CmGigMDG2TZEInloNNrDdVa9oenfJAaqgE/BE1+9cJroUXvJ/DIj8Hx
# DATA z4HxAsMphLn8WOddkYicasGrtOERl/8Habng1kVdzzNg+N3SUfrOxq5iYbCPFpdryyDQvKumpp6c6xmawLNbZinryWEX/CBA8lH/
# DATA B4npUJwol4tmb2VpCdhYB5Va1Lxin49KV5ZXtAKyvLe8D3S2trRUPEOCi8uT//4OH/tSBNgETyhfBtBXOEvEQF55N8sGpRrf3mgZ
# DATA XLYiMzTzGnyM4Nl/SASs5+eU7fPlpze0tpBikj7VCaRxTStRtowZ4f+dsuWAERiF1yrpULWbAv7iBH8le4fKO+A0oQ5Odk+4BLTO
# DATA 52lzdDggapzvfgvnuK4unmZBVQh4OimlXAAApGQJt/WSui2inKC/L0+AJ9142BNF9+r1/cJyaeTgjjRn+Ej9PHb6m9pwMHIiSKGS
# DATA OteFozRNiTMk5+cLopVxr/OkvvioNVxU+37RWAcWh+PeIi5EDZgLtJWgLrsJuor+Yb97Y+FctTXRGg7FcnDC7W66QbanvNuU8kWk
# DATA qVHXEymiXzbhVlTw9WDYeaReu9/qjuYJnhG1Ff53lYqAJLmS9Hs3FsQQ8GqaJ/2joxtsWVKEsTjOh4uKIw4zmpHFk9Fpl963xqM+
# DATA +iLaTzLYi02E71xbWksW1X9q4oN2W918W221Dn9TvUViQRXE+Op9us0rUsx7nSN1Jek+bp3lwVfbAEMzzIbVrb66XJzBtaRzOGL/
# DATA yOrjk6xXPRz285yfONV0+6RFSr7798niE5gA8EFa1BSB5263AyGQ6nxqHvTbZySaLd0w74+Hg8MmyUp0oiWrS0u59x547rT3wJrw
# DATA r/ri4jT6wy4i/VEFk4k7DDWKhw9rpbdee5x1u1VEy1gsq9GoY7V3Bt7jN4JPYLBwpJOvR/LN8bCD/1lMGmqhsLz6/2qzKF5EOpvN
# DATA rfevNu9t7H5wf/s9tUUthEizM3h0tZmBaihPZeFb9++9vfkO6MWw7bStqBNt5unBsNMmUJGs1zroZlDFmnqBIYHOU0geCfysIqto
# DATA 9gcI3n8uLZe9bAQa/RrVXTtWW0WtODqx6orSXmuUTrgqE7d87poDoWyVR6M+WYYPXMB+HC+zZW02d7O7U//bFe1uIL3G5jCM81CE
# DATA nVrixem3btpwP5c7FwpgMOi429x6dLVOuSHIS0tfhV9QkjfMvMcY1AyfapxFyG7mWbBVDyJkAvZz7ohw+QdnZHLg0i/3wm/3vXj7
# DATA /kAbu/X3dJ2UFBHJnVWKlQbCYxIk2Hn+gXY0p7wkTxOgbTF55P+mfHvVfgu0HCn6BBRp6rJcDt9h+jp8F2vSG99sa7ckbxr8chqr
# DATA mOc7cBCYuc0qtM2obvjrz6jdTKFixPn3xxmEUpDxeKyXDv+Mzox2dsSMf84saYh9LnA5SZugYgyJkMD2ZxeLemrxHnuBWMY041Xe
# DATA Py901ETgimbMz1LULwjIeW4iDC6SQdZkZylC94Vd83W4UMwGonBaZVJAyvLdL9Cihiy2yOZPky/rSDDNzXPIRkmXKRDjKfz5U+0X
# DATA IKR4CMQu8JpjN5/nOh/pFy9/xPHzGGE/ywOgNRq1wCDuQ5UZvl4uSP6nP4xaOEWtZM5F4AFhxtUFHPZovhKwUrYmVdWkuJWUT6SU
# DATA 2ppMydVre16Yqnf2iYQujrE8adYH2Z26KInkZ/nhKMSJ48fBERKxPFPJQjOzbQATMWKQTZiHUUPycunACwAU8V48gqKPh8i+H6Kf
# DATA 7sNa7fLDWruT21OmkqCZhxSuQw3hCVxyKY1dskPLEndHm5bK07YX7SBeCQZwN6MPnWMwzYWfN8240uiAZgnYHmwl018tDAiyDq1h
# DATA YjZhC4C3dsC547qHYMuGQsj5BCOmdT9ygdqCy85vYn4XHXUjGYGflnMI6udqEZfCr/QxW/T18ePm9ArCPanLQzj/CMneVP6tZCmS
# DATA +Mzvg/0w6J2qID6zF9jrv7f9KXQh1sdpTDai6dmzEwuuBqBvXK6Ymqd8JmdUfOkPNaxBEyT50Zh1mkKWlpFG50yfC84lQH9i7wBB
# DATA +zGZGiMQ9bDqyZKSpeRA1ZPJguPTERHq2Q9EtzMrVW5g5DU7FnyhIsLUQoRu441FKYokKchVp8jqKUZnonXvOSrwPicaorSPOk31
# DATA c7b/hSwrlrfanNMwnbpjC0VnTmz1wkFXvNtgcIsuC8vb9IsWOYvBnKkjxJmu+HelAiGEpT1kusJ3NxQfa+SO4JwWZtTT1pjX1um4
# DATA 7YCmM7oY173sguRI54lMjr9QeGUHXOpu5/hkpK8GFT6umqDeanAsD/gwLqrni6ryRfhuEXoAfmXtVnbap/wOunA2Olykq8siveW4
# DATA cJ4K6EB/PBqMR6XW8HgMHk8yjiUwqbD/JHkT84/acNyzXwM+w0CNMmtSvajsJScL/SdbWJavlIs156L6XSq/8WQACQ9nyGZ2V4Hq
# DATA +1NXYqaNBlck012wprkIHzwmXCkwI3yN7Wlcb24zH7XVOGugKByUygtmgYgGSnjPPmpBgAdIUUHeKUEqyWJiSqu/VXFf9nUhi6aM
# DATA MR4gQG3h0GxD6v5ZY6+YcIwmsppMt+4oWZ4MB5o64qMWFTm8XrcLPCJtdQk3h4+dclSjFJEIMXvNj8hQ8uXzG3pkJPU56X/sVfZx
# DATA a9gm/RD3WLdu3+kNrxYUPe+E2wvvt720M4Bvqt/D/6JeAoujK/NJ/7EcjoZMMPXt4V84EfQXcD56iSjPY+3N0M4A5R44l3iIqRtU
# DATA 9WPAUcnZwcH8csLgqNJC9ZycvCJi4UFQVUIh4HVcBFmYpW3Quz0cxr5PxMXJsWr1b1cBzn35CiDym/pe/WL3+wTP5h+ioewfKEN2
# DATA dGBaUzAnKRd1qIBSw06oaZ/SDbHm2spCGe9L6bClZuYNIg1B06RwoytaOIbWIfDppvqWBrCSFs/o9noV00B9/PInCFr2Q1/B0ctI
# DATA 24e3xVrIS0xjjRWZvfo2Hmeiz/NtWsQJVMOqJOyqgNOgtiEdj6lAJ4D9WAW7eQvk1/T8vLaDVqca+zJMJgBmUFq5XgEBdakceFb6
# DATA AT+yEY6sCNpTW344onoryeoqXMQlExOpCDS9f/fRW6WH7cvlhzX5j6qNOQwPOITHpboAoNtNQIHPa8eKaAYgLYH5m+eqaJWrmA6P
# DATA dIf+8vI6bYApLktWrl8Gk7KOhV+pra7Wli9b5byQXWLnEr12Gan8RBwtboZ3EnpIIzi4OoIdmJO2G7XkxeTL3TcfBTvyRnJvfZdp
# DATA 7jeYrvopbk6RqFqLZCh0TSHPSGePlLDzWB0rVQ1PTzy6d8RDiO/b4uHoDxOuL9A2/k4PQT30Esg/N+iLF9p0bNePBspPUVabb+Gc
# DATA M4el3UAsU8Of3TyyV++BTXsCEJqo1QKvnVzEzLMWGhuI2nxiR3W09U4vBxealCBr1REtI9FM7Kir2S8Aay4yHrGteQ7D0W0yHM0w
# DATA F23g7Q8owrX4zDYWmS99O1NYdHOqQegiANL84xWq0cuE1RTQ2P+XDUpTJJlCk4Bj4oG7yueI/gi86o9c/AWc2Caa8BVw4W4kTvVe
# DATA GmJUmGrUXsLZ1HlYYSb9hBgwxVGH4XhWbphmNKTwxVyJ5eNRH2aPztj+0VFaYGhGVggS3x/RU0QdoT09C+or9MxGbvgJyCHgnf1D
# DATA CZn5WwjMjDlae1HQMWw09t91EuNVkkvTcwdAemqbOwHHDIcDDLAe3rzmcwlg1wYfYjDqzB/RWMS/e4V+kJIgXp1WE9ySIK0RXzuj
# DATA RjB+95XkveyMvO/AvRJ9f5yobjuJvTTm5h82WQITRkZVuhaYjFoMP2EUPnu3/okisl+jmcHM5I2kGKgxvqMImMrJJ67EoZyccL+W
# DATA PqYSr7M3KnFzILQn62r/1KejeZCB2bNLvvxpTW1S8lE+Q2WI6mJARXGfFGIpR4q9nZRiOEnGlG6AIozXbWqcfxvp6tLSEpndn5w1
# DATA TOA4hjOQcyKW9iP1CmAmvMfoD6laWMYWcC8o1t/EAK4G7z1syT6lnUBpY8E3ESHwROCCfEfVr62t6qed3kF/3Gvzi+vwRmaBk3Va
# DATA finrliEY8VgiIMRnvMTs6G/ZqOsAj2FFaXlhVgix2y8vEMQojsWKBB37JfFi33YOKLURz3yLN/5bTAjAmZm/ku7arpn4yz10NI1B
# DATA j3O8l7+kkcUMcZ4Bo5yaIJDy1Sgsz7+xB/dPk/WtzYqzPi8g3otwep4mfzNsndlQpM8ZmhzNFD+mQCQBtjNrcmiRCifLjcGRcW+z
# DATA I25wWEdmXEmB7y3fayyEp7iemZP7D5iW+2lILYkJBKolX/6TD3ntuMCwNzXMriGhmsBcd7d8JNmaj8ukEXCxVcC7V7Jrc/323c17
# DATA bvTdfMKJRdGNyCkWoixIcBDkZS9CPSsOX+z2j4/panUuXCzhmkVAViCaDTQC0bkShZ5UwZsVCq0uYRAePMKi6tGVlF1FQb3R1wnn
# DATA MIEhvB73uiDk5qP+YJBhXlpuHhLA0F9BHGyhp6VGuWRckLYEdJoE1Yy7ndMO+332+tzf8zTvH0HPlpfWrl+5dlV16ETdoO2DyWQy
# DATA H06XEpO0zwYNnQ+zBh9pWe8RIQAi7pld0sUEIiIepeX9qJoKlitv7B2lwo2dgwHreCDGP+OkwI09xkCpUmgLeQiDT7CFRiFsxby+
# DATA qFZ5UY1ikR8U1NzOAMcib/Z7DQnd0T5gh9peGyEKMLkf5wI6URt0dHKWThxUD4Jkmf3RJNoNeo25eVU/RorCAAMrvXX3dnXn3Y07
# DATA d1CXNx52k+pRvoNO6vXFRXBf7oJsAVO3vEh1IPIpqjbVnKDL7hLqLdgQhkSdEyDJaEhZhq/S+TscNQfZsNNv017IJTxJyFMCbBCI
# DATA dB2od21CkEgNAxGq9HZr1IJA3DhpmTD8+vL12rX0lYmMDNQnp+im3kivLK+cHlBtGmhBzfHu38IwH+zegnW09KV7aJ3PBQbPlObm
# DATA WcDBcbOTg+7wLKk+SL75zXMHzWCSVNvOw9s3J8Firs5ay5WliRRjFU0WzDXtGN449Tdqy7W1aqs76PSyb1OYV/3K1Wsrb2RXrx+0
# DATA 263l1TcOD9qrR1fVm9XrV6+vtg9Xr6ysrq5cOTq8cm15OWstt1avvfHG6vWj5YPVa9ffWD0C0XPefVs0saxUFt+japx12GrbwV/0
# DATA iwBpQENMgdT0VPHy0+xU0Ux1gIER9C5TW3JkdOEQa0D9gt9e1/gfDDfwi6vdggfGtWvX6BVwN/hrqXBAxWRiAZ6qh12EG6rmc/Rn
# DATA AIfNn0clAgdOsEBVSk2pw+KQKeoNEmV++K+jOAxvK54DonxPAlwxkEXxlxixpUO1/ReBD03k04YWKcC/I3gNwE7XlyqJuthMCnG1
# DATA tGwohV2y8ZEP32csPpmo+5ioiw+NfEeB9Y789YJkxTSKupTvSZypwOd4P84LwjUKqZeklsb5pUv07Z6WY5D2Cr2fozlxI0fgFE4v
# DATA v9dcHyTDI0Jydt7H9l1M5AhWGKSP5ei2jQsIr3bQT9/9lJpY7fsQioVlvqMMbHGv8/FvxwN9X9SRESwHvF6ujU7UfW3YeFO7fGRP
# DATA OqPSsNb/8K2l+nK5XDtE016p7JVQr4r4l8NlrsziMssrEcFixRUs+ITQ6UIBwdvLcKQZjmCQllsb4W7i+dU8IV9CUqvUC/YKvS3Y
# DATA FfS2vlJbXq69wUdjIEW8c//2xs0H78DATsfdUQfMgxB0ugRSBVNeen2pfh1OQ9CY1Elrov9cHLcH08SKuBQc7JFb0FXC6QW9WB09
# DATA sbD/i+ZVfYhnIj6twqTWF+G/9hm7li3Sv1KpKhrXcOrnoiLEXfeq8bHYTZzXOcWbWOzZROK36z9hralBQO+nv4QvJoDFoorDLGFk
# DATA 1Um1uLcvrNoIkip2cSTk1imEW3LuO5GMr2ikcGq9ugzLsnTDkaONNs3e7HmMlSnEoYQHTRbRgMq0kgTfqMtr7nzUP17MxwNYHcQz
# DATA jHU55NygVl+EedDSV6wbzPYKvj7sDzMDlBn7HNbRLbUfF21QgQdrGKMjz9snovHDs4CCxsX7cngL0nS7rzESg5EhXErxkoy6OezV
# DATA ogNehMYXcS58W1+urVy3fCtGnAsX4zIU+E3+n5bNUPAzetW0F9k7CAshw5nO2V5xai5a6+wdcMEKHz9+rCuMRYFDHz32KViWXMBX
# DATA 5Y+TrwIS3OrdZoOCB6jgIXlEEsiBqObhhsMvv2ofFxxhniOg4DSJLCoxWFFdble/YtRZmIIG/qFA+6UREmg2npzRXDw5C7tLYOP1
# DATA ROvR0/7jXtYWPUXjq16s8pw6NzZDSuH0wbCbh3jKU9H+LnT7khlSzp2WtyjNNZmF3Dc09kCGnraJnAp2AU7hwbjTZjocqz9r8J+1
# DATA UrnsxW9EM7dpzjr1shPLy+iMV+J0NVyDAVlCNNBXg5TMjq2kTEU2yVbilXIsKOWCo2W2naIem4kQMGx/GhCYBxoq0e4NvKjEXQY8
# DATA jZL1+ObPUeMAgnwOKEMlyssA++SvP9htOtCb8GN74/Ym/YV4kxIxEv7WQJBpGd0LOCDz3EXlVOVub25v3NrVvwJUzUoMFhMeWnhe
# DATA 9ctB03XBoDWMAd7HmuoYgKtM0wMMdrMA5DrhTz3mcQGmsXimQeEWyjW56PD10JPrVbIACD+4C2UC0Oa9CzhLBckh9Z1Nx0NF466j
# DATA MVEmDWYBErhOEOaHaE+FBp8bAXqYfX8MoR4+YG3Fg4mdGK8gJ81YcHycSwKcLBQHl2rQ52ikZmfW9iSIcg09bWbQ7ic9LipJrap1
# DATA M0UJwdIJ7Ygm95Pelj/nBJfsvPlH9L36OBoq5iRkp9xTGKlhsqgPlMjkLLPO/9g6GsGR2up2+499rwXubL/bBoH2sbe6VEPZuaOX
# DATA sLqyhI6F2VE1eLl2Z/NCUVx9TgGNrwFqx+OZc/nl/2XcaNQ8MaL+HLMoJg7vpupUobyXBDF7qM5PdQJk7dJe6ZS2A/ggQXQW/9zp
# DATA j4eH8sHtDHwncV+Kp9sfpJykCB3VOV/GXWxO7QT0ANMz36Re4AI0TY/oD7sE/FvMPuy9YR/yDpfSg06vzXc+tAD38xrPO/dn4+69
# DATA 9VsPdnab2/fv415Ec54R2lVvrakY7w1UOQwpRW25zVKnX7HTmcyki/1hhmVHxtZyeouhhHqcMqJPPwPNZ/9RVuIPqPpvJPfBVR2y
# DATA AI5Ohllm84VXB91Wr5cxBqhe0dPWWXKQAaBT1q4lG5haUEP3c4VYEuPdWgedLgYcM5Y3ofKiNEF3PLX3UY8OIhpidYz6vOM6uU4z
# DATA btOG0Rr9uRlSornE9FTrxhB7JNywUxMnoZulGjqsBErVdurDfWlKitXUFQDAPLorA+3Zp6v70jU5kkogFv2um9pb2df0g4KGEi92
# DATA N5okuNzf3tzYmbO+HLep9oegqpe9G+Qw67Y4NTAVtzugpt81R33aUDrbk8xBBueX/2Enb871LR5tjtOfwcvmXsHagn+QfoDw/jm6
# DATA 1qxQRJgbPyUTSeKNGDdEda9VPcJskqsrEEzl1gbxjFyX83gZj+H4CuzphdoP1yLcxfjL0K2gImL0AR+IsXdMRPYpOcagg3NxJLWr
# DATA 6b5H2/cu2wFAuL+piBVyjsLvW63BervNf90e9jGgb2vYeaRu5OAusu+caN75aZNmoO9dWJe3mRSfkQeNlpvqyTliurYGZXWNGmRD
# DATA JD6YOnDX7DxRNa+rmwGnQGphvrqSJ8oCvmbAaEzmFnXWuHgjsAjQGzpwuF/wjz1s8Jc4aiJpTvSImU/qihqm+uQjJbpZXetkfk4g
# DATA m8CpLG6jeuE2VP2cmHrW3CkKFZy8uGDUXy+UT2wFdSPLgfgW32UW1q5Aw1ZHLRzcsFjZlka0wJAoQWiLowVDfS/mgxa/BUCdOmsJ
# DATA IByZSyyrm9WB1S/onMbhbea9kxRTVOPXU2v1Dk8i2OxhjswovLWXKfPlJ4ydTy53aGN2XUrZoFG64IWyPH8uVZkZjqbYyySHjcwc
# DATA L4T3OuniTEZE8ioMsKVe6IcwA1+o24lkrUYy9cYthVoOej/stugCGLlpioxzWrEvPxU3h1LbitblIDACMzfJEsgkIA5dPARioXzt
# DATA GC+Jf0m9iyhaG1JMO2RbhSvWIq7bfHZE6rqtSrTArXOFR6YXxRKO0G3wlVsV9Y9JrqSROJmOnLtIgBlg5pU+Ls/QImi5Gs7pJ6MS
# DATA neSu+GhW2g1OYMkasbhwVfABx65j2xQOyf1wMWaM5MbtM+Xztcu5YsoCGBNPQZZEVhwEjd/V47JhSe4tS4x6q1I5d/cytB+/8gwS
# DATA BhDeTT9FnzjP9C1yWrKSovp2IlNRis3Fa96HdJNFfxyaAQEjHiN1p06M0GVnMLr2aQgnpw1176UYoDhmYaEKpCDg5Pcs9EW4kuFm
# DATA dJoyLS0EVxxNo/UC1LuAWO0+iZBtuRj+RijJIrsRU6uh4Kzr2o/v8anzBk5PLz9Wx9YzDdkucvQipKo/UXQkmES4kCf7pzCfJEur
# DATA /6Pp87pWtqjMjUTapEpp/JYBdUirQ+0ke8Iu54qKUBU4LavtDFMadISfw59lNMkNOk5eW8taK0YsjzPYUEGI2drp8r4XYXNTDjwg
# DATA Js2LG5LPuYsfPXwKSoMDpj6BHCu67uUMvm3YG0PJwGSIkRYcyBL8yzmXtWnonNhKPdG6Js2TaV2YI4L/EtFQnUcsWDuQwp5euX1b
# DATA salIr5+tQ1Q9cUCYoC4llKq9nQM4XjvbATrcbQ03e0d9OOHARaTGvwVcUhMNSZm6hmajFvjalMA8VEkg94i6/0r0pP6oBco11ZHW
# DATA SHWDS6jeNS02ta6leXA2whlbgqWDKmvgK+2ij/LD5M1keWll7dKlFaQLbEY9uppc0s9jLADGyDou7kmiG8fAyqydo3osbx1lCYYy
# DATA iCOCv6gV9hxSeUBHLGwR4LoDhPiTwgnCAYXzqQv6Aht6uyjOYCs2Jb1Gj3vjbr93/PU0rCsvajwftIZ5Vtg2p33CQpxkXp0ulOBL
# DATA 3d9ReYw6Trtcp53joZbJ6BqFZvfDkbhJNbkl8G3JWqcVsxVgdZq4nI0VQyCrFcreyC+Wl9T/uI+vv/76TZiYhHDsSffa7R93DhWV
# DATA IbHQ7Td5POwgYkKnN+oj4WD8JUSEPoJOq25kNVXZgiNt4sVLHrV6kxwir2wkSwsmc4reg321y0vwV//gew09PHKaGX6U4kg7ao82
# DATA /E2Mkb48LZ76MkPHYtDB+K+Jx0FfLjeSZS9RxxCvL6QRxCpqeAcnnVeYJxVqeVNONGzX8Gt1S20dqHvseJTRVTWt1VLMdAnVFhkw
# DATA HvRwo/bCXY14YCY/J3YjjYIWci86OV2StWBiHhMIS2ImTD1i4i5P6ZUh4l6M4UA9YW+4fsovReCe8tGbgoqTKtFMUQ8Emwu4mtlI
# DATA CQaYud1wbn36tP1ev9OD+SxdIuVpbBrlxc3T3kYvSlNZMqVDVBxAkVo7ehtzp4wXL4oqK6ZwGtrpg54R4q2kpjP2uZyIexlB9pCT
# DATA cPoh9Al36FL/2tISBDyDjJpzSDPChTT7H1IimPm0esQn1J4Ugypavho19+f0A47bk/Go0wUA4w+b47x1nOnVrB2B/ehbDoVeTq6u
# DATA FR2/AmxC7Y6jo84hpO5IoGJkskrMOiUUS29DS74fvX/qU5mPA9yv1KtwNPQNAwFfgCB1Fjb15ana/xbbTv/vG8nGk8PuOMfCkGYL
# DATA NtBgmD2CmU7aY/I60Hs/J7QCkET1AUIuQLHUXdDlirOyeBakTw5SZO6Ez1OfSoyHJ4oASrj+Yk+gb89fJUv95eVlMqUs9a8uRXCJ
# DATA yXBHon0R6dlEZaZ0fL8ddCFFj7AWtdQdsQMWGv6skly9cmX1anHmKuA3WMustF2RlXysZmw0HPdgNdoF2bhoRmuwNFkJG4qXs9NS
# DATA baCRqaAs13ek6OOkFHmd147ys95hSZdTk9jrawwvg/mgTjDjpjA4i0k9Qn+sycbhvepvcvUUQGyDVOid0SkCLqG8UeD6VMPYD3YJ
# DATA jUKfbiE9QuVgOgf4zoZ8u7m1gc+z4dB/ztJP5xRjpsEk3QKzEqKdDkvLENqki3/Y6XZF8ZrBQjPITfQcb4Y6CSlAeagixkDoILgE
# DATA uK5T5EkXnbTi6EkEJssG/gNbX1EZkOB46KujuEv8MoYri0MVZOIho2KaN/G63Wkd9/pqqx/mhDOmC6umaHMtX129vlaucX7ZdDw6
# DATA ql6HCADoSq7Ex0zdAh1VmFeJ36LxCdblIOFpSaQ3tUELxCshbuFWf9wlyepIXXxJVAZmgTKeHIPVN3pvnKQBOI0iFZqV26jJOdFr
# DATA 0lutHl461KHTPcONJc6eG8bZQWwRxdQx2rOtMWewL+FtyRA6aJ26meI2W/SAd4p2fQS/XjFK1r1Bo11JrEjch6Brk7QhwHoHfaCa
# DATA +NlWQFnyVbCGxGryXmuQn/TlpkAtqer/uNdw8Y8JHpsKNQp4lIRfGXmqjGhi2G8k6wnjGGiyOG19qO6LdGACgAJm1iPRDdM9djKi
# DATA ou+Plbik6jrMOgNwn+H6DvsnGSoL9dhqybaaOwjZSj7MsgGJypGV77bO1H8VG+6PERmdRkL4d6hgBgxoyVwtNp4eqNbd7e9XyL+T
# DATA hbB54aL15rKdcqD6TGeYWRgwPvYrEuq3zTajy/k9S6Q7KOvKYaqlSW573OuhDBQYz/7NIJQasFJMwFiofv7CsRMypohQxyL6O+te
# DATA PylC6qBByPS/nlGUdbCiMCpD942tEH4GeYDxIYvR1q3rNanLZe39qzmRQPWe7Xt2lnJpZfXm+Ok0BX9qZyJyJzC3AOGMJjOgFO1U
# DATA V85QUwwf7GldpKJynHJ66KrFXZF8qreSVfzC5LNCtsCthurbj3oTFM7qnxCu+dM5ps/qcYJJFE6+ME1tTh4nmKazzwIZzVVSQw2F
# DATA AOzfYGDWNLdX5l57oK7peKOCC8W4k58gH0xaBzlwu2523MIMjOBp71ZmyRkPNBKtFgFGAA5T9Sfe0lhkyWvJvQwyc+aP0ZcHuaW6
# DATA 7IOLh3/fmnLqG7s8DpQkDWFUi70u9GL9lxCC3jHKv4gurrDpcGpYgO36HO1ljD6HOfQQIfLjGcC1cQ2e3kWojAJfKq2PvMQ0NDzu
# DATA 9g9K6aW07FEs6PJAwgJY3y7lHg8csRklOEhdXtJvjNuHCyhcnjaRU+G/ERzzTyaVOThDPAvn9UVs00xRKRqtBgzaZFgXI2QVHN1Q
# DATA izSMqL6VpgCh6C0c8K+mmPmIIp69/OnLn2gzYTSvO9AYEgU6S7sM2ZsAHJB3Fw8WS8/C1Ns5eBYZn4IYj53CvdF067BpNPjP8mcq
# DATA V1CyFI7KQxK7S/iXDo3l3Bo1PFEc+6AOCwRZJfqNs2dIpoO7FGwcBkMVgKCgXOn0xzn0SzxWnAzUKmfBjqJM4OCvYGuWPgn0Pq4j
# DATA pndzut5xynFOSEG/uMvqERkmXaUdJiT3yhLYTaR0Aey/Fi2urk3wQgFVTt/o3kmI6Lia7yE8HAHBUR49xV7/SF6jYPn+NTNWDROn
# DATA ds9v4VHYVTkZGE2FgamIELWo3i0+GbYQ/CbyuKrzPkzoTqhXjeaHEg4i4R6Me+0u4JLN7Rope/XabNJfBJUITWnhjP6TNy3P9aR8
# DATA QTDiJM6+0Ikjn1HeFHFKgQsH+hLAhLpy3pdPEVEYqvkxPtPLIHD4APgOK3oGTmk2NyyjGD9zccydDsYJTO9QJiXBh9Wugb+aRKJe
# DATA ORKPp07Vv8yVMcaZm18Y8HU1aERjhpTsxH/5MJJEaBKq9HMUsAmUWqbugmsl6uOUnIYSSQfy1AnFNLgqJ4P+Y7j39fMcApRAtDps
# DATA Dcks0csei8rokiCcLpOt8UFXiWAo8jw+6asW9HVTmw5bvbOEdS8QdVATGh2qpUNwmQLAFURfwEVGwpWCBUr1VpgIzhXhAiE/4ygd
# DATA 0SCm1WmwezVGZ9VRs4l/su886C4ga0Mmc9gLrTPGu6KWS00/6gahvQr8ut/cvn3/3p3vJB/RLy25mwf37r99/86d+x+4JDmKMV+j
# DATA NrVNeokIfSWK+JJ0WvJL0negzrepbvrq9lziQ4cBduvBTfLPCg9ig/mg2z87pYhArJND+abcZU9bww/x4p9u64qT//nxL1EQ0Xlq
# DATA rU8/7DUtrqkN9rDH4CIM/6HjQ+2NT2QRK3aaNdnEXJOyyZcpk5XppsgRxl0Niv+jW6M4I32cZnitnctQEoIHPtMiag397+gcxskl
# DATA 0NlClKe81moTLgZtELuJhGmaskfadVvEQhaIvOS8YzCVWDaPsNXYl4weCvkb0K8KF19R1pf/jK5nsNqEHP1DckELQ0Gh8P9QFAD4
# DATA qT/WtxtxuujvZPt+MhcEH+BkIOxFV1ePLu2lCX4dMCTZDQ3OsL8fq1UdB2620ReQ0PwzRJW1AYfTGyM2Zia0vO9kbzLPRTgzzudl
# DATA sIUkMvQL7jMouZM66nNUW/GAq2YfPb/hYSvjQQTrpW+J8XzRNbaiiNZhBvBD3MHslwgAxeJkqyUa0BlPSVXqj5hk6mNS+GgUt6dh
# DATA u4D29lwx8DypdlsBmgi7uv9JFfw1SAmqcf4Ex1JJrL8kIpZD5xC3HIJDEfKNQ4ieITl9Tql/ddLfF7WwwZRo0eIQm28whT1XSilm
# DATA nlqKJn9F2BMaV6scjuX/RJT4zxHA+Kde/AF6waoqwwoJUCisDTr5nMjSj2VQxBnWM8yO1XUH7g/xQdNuhSrQ1/awHd106mFC6mMd
# DATA cZ4MMMYKbY3M62FrjdWKVi1qR3zj70diuSwiVyUCYWeQy6qDVp4/7g/btdETBDQTGDsVDYdTIQSbCs9ihS9z8AcA0bhxXy5zI5+f
# DATA 8Ipodod2a3RDtQMmifWIoAcSuljeYKN92Y2oBo6uG6bra6EixUuqlIEmrtM7brAJrey4oSJj9nUrlBkA9QzqdiCTmsIGf3vzzsYO
# DATA zHAg7NrhisMlYh1Bozuaqd0hk7GWZ8M9VkyjsE5KHEDvnhJOOvrLPtQX8U6vnT2Zcea8/GkFuM6PEuuSbtgWgqbHGHma7st8ZEzD
# DATA SJ6EWKBBBx2LkLpmtK07rt1w4E5ta4HsC54yAaNB4WtxhdHWQvvCLL5nOcRmMorDQcUFfeJdmXCqgKE7PaFVtFU4Yl0RLI3a62qe
# DATA nyLM5lNHdrNEgcJMQb1ld5EL07LhcarPcqyZhDEHkd+2IXLO6POcAvD3fTlsdu+KZaJwQmE6/tWlIjjS5p4JBrPz1HDH6NntDU6y
# DATA w7sFXkfIQY6zWT3+FR3PSPP/GAFcrbMgc5zNRRPT6UIgu3oTEzQwL3H4BBI0EaEVasyT+OxO5x1sxbXg7FwMwJLU0VzjS61O2btX
# DATA X11xT5aZeziMyaL1j25nXmCiiHFPAyS001mVCgIIxnGB5Z6H3uPLSpQeq3OurW5HXbjJxRAFyOkiyq5ShvsTabD8s+ITTrLxMWqn
# DATA cGgJfvRcp/f58kUoM+pWvhXW+OYiGbUY27N6aZHFaKBTDPBxZctoSqEvX1RAG2V0d/TViy9/R5p9ujU9j2rlws6CIMTz8e9zyKOE
# DATA S8vUry/x0wRPyp2JiB5m2p9SIzCVv+aSfzBxqE6ei1DM/ZW4cDznG8wz1bffYs4TGDilDeErBN5E7CzxhVDb8JXYr7WbUe2dEhM0
# DATA +MDLH9Vshl3kA6A2NHKKSLPFMozmFXHpBQnTSi+kykFMTN616LA9RGfRY/y7ts7JqLfwjdEEqR3baDaVDN5slsWXcEVv6vzVpbQ/
# DATA yIY6zOjwpA96kQYDKAIIMsrCoCzsMyj8aNjq5ZCfETH8QMapsriN38i/CeEP0ihDIIHOldoaoliNLiNVDlivSogpAiFGBCX4+5hg
# DATA iIm5pZhuIz+p0lbipKudozPxwGFZgOMXPGQQ9OA5d566Nh4c62R9gP3ZGVVFpldIUAJadfFIgyhXRUZJMFYJrwlskFWn3mPtiiV9
# DATA LIbsymNqoumGhqrcATlZBa+58/GXehz01pmMEUAImrW0oDh23XWyRFIxameIKJVVqzpe90ZRAR1QWVhAuyBNbcbeGSU5e7J4cRv2
# DATA IJraisFpK+7sKQIkFr6nhS9+z4RFWXKm9gVA4PMpNQ3ZwQmCIIfHeQOU6lPHpihtWscoPNWuRmFJsaerTrR2QXm7b9ha1khn9BSp
# DATA UH1WRfwV9WELrWqNFIm6SYk1pzaJOLH9P78OwJesnhKqjCW7ovRr+2KItsycrXAGDFMBZoK7MfU7BssMPqUsctOaJU7pLklhW371
# DATA mG1oOlOIsOo5F9/5lHbbfL10Jdqgy8tLM7c+Hmp2lXVewVRnzXXWl97OXtsLzTQkdCl+q9OQl6WnPJfFf6C0SKEMv2pGDrBwi8Tg
# DATA C5we8CNC6vRiiQ3Kh5cMVnymQ4PZKoUPATYQYuUwx2vZUwmJz4wRywf1xaY2ocsA1xrmCNZASX64cyxjK+ORMEuyiC3Rbgl/jrKX
# DATA SBOzbup86lKApbtLKUVAGZOCPBUImHI4hJqMhnKtk34OPlsagDe+iEKIs4sIztHkzIxvSv5iTq+Sj/q6Ow/ayOjXVUmCNZ+jx0LU
# DATA qIekFdToI9HHQWb8rvnrLUxZkLAZVGSA5zAfEhfifVnQKcUK1u/ccRG6HDOizuKFF1LC35CvBxZwDJ3gnYTeeuJgu8CUUX9tLk3u
# DATA fzQfhxPT73TCwD3bUUTB8SkDWRsguDAFGYxu2ijbhKHGuAjzzSY4OMQym83JDdxFdOaO9+SZogiMvOBStLt6/XQ6ccp7h51eetCE
# DATA lxnFQ9QsUsXU+vzLwYWInUE0iuC3WDprKmmDvucHZWa2XhfnnFpRRHt/QgemDzN24RFnSiQo44JMY+rVSVy/uZiM5NDF3GFfZBHd
# DATA u6JI7pirxkZNftHkIzmPHYIh18Qf/Ik9HWensLE16eU27IIfEK2XyvMMKnY3FzRaCOk9dYiWDi928HhXcLlX4EWTXzgn8pRFLZrj
# DATA 6Z3wb/3SpkPXBacbF+EDkeu5z2O050fRBpYsgcQuRPPg6uajPHzCzRmPVkZHJK11xbMWWT5jP7MxN+6nTIph+jPbEbzNliMMjO+d
# DATA zRgBSUBph2UETuvThlZJZo3Ac8MlV+RObzAeOeg16PdTtyZPuPyRC2zd8TbEl3GZkuLSLHOdwn0xEkNkkyois2lqIie1NZaai4Lm
# DATA 2rJTm+PdOx+5+leOWdu0UKkV7lvqgJNvA4uKbuBiVMQW5H7NsKoDguCMiXI1mGIt8HmTnl+IpRiFbX0a9ehSpVnSgshwE2WjOqUA
# DATA EPeMsQZa0uk95NJNLj2tpyEPwR/85YxuWa22L4VVIM8CoiHpIjHSvOgMcjozv8/muMaf+rDWlB9kmpnKG6K35Mjt/UY8AQxcgNTA
# DATA b8Td30D2NzY80axEtN6f77JceCwa28JUEqGdq4qVpu1MI/dSDiP6QeDu4dyCImoGvYSKq7p/yzAWnTCvULxJp4vli3RA2zPm7IPO
# DATA AftVd2PmWjltzVwywzzn0BnMbBqFfmiy2NGZojBNahIjr4gUQ1P7wAmt7BrMEtg6p5j5Nj+zeADq7xr5cPXg/lBaEhkcmshfm02x
# DATA xziitxzUaZIeuZigi5SnbYqDgQiqmQcaGYKhP0NHSkyjG8bKmY7U2P0Af5QGFZ3pzyE285ntKoWmusg+N8R7E4J25YrPDlUZx9cP
# DATA fzSJL5ZCduBmnzKsOJY/yqryLWz/DBIhG2h4umi2jO9Lcx23Jm2dPEqmsjfKsSbG4xQsYgGRpMWRF7IZN399hWBRTaO9vnwXmdzo
# DATA QsiHTtYvX//755xQbhUbALS2BSHIlBhuRjVznMI3Xu0M1PZyR2AO0voEwsfcYolWIhr7VxXzo6SBGvvLX1mfaXSU5OzZ4Bj5Ynoe
# DATA hgBU3PCHWTeVtB5oPTllaIx5BGVljlHng2hyUf0VkFadspxb7h+Woi1oMjk2wXu3JF+VYxrbetIZqBkGa0CtMzBSrdHwAKl1DkcS
# DATA uaBokhANdcEPPgnU3Lrq/QKwY/ywgmlfwlwvRWEovnCh9scj0nY/gls2haZMQ7KmGkQIS/FVDr0+LmCD8vItaltY3VP4pGQyrAse
# DATA OgmXjG3nEp0nmjGQy60HErSoZLY0vLCg2m0iKTWbOPxmE4i02eQJcGLHyCdoQUA2haBAgN2EmD71aUKH3uP/+vInavP+muIvChzM
# DATA ZkYjYHOKv2BCZhBnCPBAQC4hgNHOWT7KTjcoGbocROl9oArsfSV5LzvjvwCqnP+8v8N/IFrMX+/cv3cb4aDwaVnGRW6iagZTP3V6
# DATA h91xW6PxYT6nvJ70EP0Bx58Ms+8R+A3Fg2Fo6LjbTaCB2tc8fbXky3+zUaMvPyXoGIbyMMErFRdN5qcUdSv4MsWxuEnPXv4UUM8u
# DATA tBr/7b/+95/0f4oRHXRBuFCcpjY4+1raAGyLq2tr+K/6n//v0tXVVfM3Pl9eXlpe+2/J0l9iAsYQBqOa/0+6/q+//jrwGnWAkAFe
# DATA B+hiQKzOr0d6yQ5Afw6zbtbKAayM4sCXayu1N1ZqCwu7J+BpLwtiqsxkdKKOUgSF5DAuhPLtHENakZOsO8BosRPgsAA3qt72x8cn
# DATA C1jI3LmS3VtbVcJCPspagDWGxm+IZLd9BMUyPD1pPcpU7zKI/wBbc7um+pYNMUi+raSOA5A2AC+v1zcOBIfyHEXg5SfZ4ZjwOwD/
# DATA DoRuwiJdADzsWad2wGLT3VnjOVHntux0+hdiyk4U3eH38v+A/X/t6pVlf/+vLK3+1/7/S/wvHecZ30HSGwsLaiPko+Q82Rp28tPW
# DATA rW4HdRL0K5lg2BFu61L67QE+XDzEMmn5Bn/7vccjWQwktsfZAVlhyqaFnVv3tzDB2X1Mpol4zH+XlfYoOVmOO6euUf19r+28DtCN
# DATA Sn7n0Amd0yyIXOH3eZ09yosLwG1IVbMPPTwa9whgZ5iNczgdS8P+4zKnYtOpv/uPk7/6K/inxpnqHEQD2RDGpqSqtFV1wWfZk4Ga
# DATA oPURftoDsfOjjxLnxZuYjfc23GrK5eD7/FDdm/Ka4qvHABGgKqE51U8++si5tsz1zeVkWY+Ki7IQnbvxZXXKg+N0imsC8fqshF8n
# DATA jTejVeHvsprpycJCCzAwEjPj6ib9qAPXtRJRVwUTyuh0rHoNQLH52uJ395aqb7SqR/vn1ydV8/fapLpmfqyqF9ffaB3sO0/038sr
# DATA k28u1kZZPipBKzD/kHVFTBxkO+kf6WSwr5EiENKvpFCYHuu5+1ayulIGFGBFGbBuDNG62UPdhj6n6IBR37XVpum0IDPcDY2JqeiG
# DATA 84xPpSRZXvufwsUT3PwSmrZaa9DZhR2X1wC57kGv8/2xuhonj+EcrKvtjeOdJBNufHEx2c7ysWobkx0mLTywq3ht1ch5Fe1OA80h
# DATA jZ7pbGuQPwKG0wfE0WH2qH/I5+hRMuwcn4zymlk202FFZq+Z/aWflvUK4+T7U8muewnykuTwpNU7zto3tEEXpQGTt8mBRSCPehoq
# DATA JQrqquWE2ht2BtWCFkwhIqLD9AEvqoseEm3CmlUSvWvrdtPCf2q9/uMSxPYsLyWXktWrV9R/r19dw3MOvGFxa9STvVqtRhuIw+qc
# DATA tdkFEarfbSfHw5YaDl1hD/tDNfJBH/KfQC5iwEocK7FJrQOigxtMxZpaWxApdG19SqLcAuppHRpoRcSPdhYZZLAO0umIlhrHyGJQ
# DATA bEH133MxDzGPtBIFs6/1OkS75zDnkwquxDnPnpi8ycRZZmbW6kiqgcRZOuclU2feEJatjowXkIm6EFq4vrUposw6LbWYd8Eyc9Tt
# DATA 94fIQIkU2uuYsglwvjFR9jIupvlQdaeAw7+VnAMuZQs0/XUAcs8miSIoVTBoSX8cNjQpJ5OKcIEFJlRRe7rVPe6rDXtyqkby7g74
# DATA niANTWGyb/eHm8SWouy2YvPaS84bPNQb6rDb6pzmNyREueoWPQWkX7UK5N9gq7BNnZvuw3bgAeyrAaitcAgwcaqqxUvJetLuHB0R
# DATA AjLaHhDpVrGcDxXFW7YKCZtyxcZgL2oSriWXFpOJYx3jvinSpb/QCE9nOdACvOAjgN8j32zIc0CcgLi/vspTSTTq7BfL/6fuHMn6
# DATA NeeHuupyNGbHyHlxBJ+ySbcVHM6iHnNG29om4U6ccb4jtVIHUHysUZpVzKrWHqulUUxaQ3a3hsePKEd1AxD+9fzQvFDtAJeo9o0S
# DATA Q85doozMZJ8kS8DbH0OKiBLJvG/VqKr3SYv8Vo3E3bdq+aAL97paCijVyVtvQdKvNxvJNdjjgfpcSbGDEeR5BnosGdkY8bVag8Ei
# DATA midoiPmiFqz5o+rgOC3XqDdbx+XSedQnVA2iRwCDO0iYdTNP6iCs3V7fXb+5vrPRfLB9p6Ju+E/qyUplRj27BNp9t9NVsnFdsZ7m
# DATA EkAtd9rdzHu1Sq+C+ibAlfLDk+y0RSNXrZeKulWu5RmgAW+1hi1FUgRpgN+qpVXTm2Is7SHwNLcl4KCQBExRu5IGIlAj2LS8z5R4
# DATA rSWpah7jArf5Eshtdk5SAk8H2Ezn70jQAREJRBFib4kcVxpuiHKJn01jxHKerMPCzoObO7e2N7d2N+/fa+7ef2/jXvPBg83bbvH1
# DATA rS12aqgESRGmVLe98UB1GSu1yuIaSBQlkrjUPvKyOZBdg95y+LL4FKdUb0DcZoq71jKayiLY4y9/B48QQxH8DQwOxY8F8gwaHz/D
# DATA bM4W2SFAqYhr2H/x5S/RfhnHZ/QxhWoYc6Xn7klndAsdApJldSyJkTJWH4+VGfE30dkOt1OJbju0w+Fo71MasnNLApUYNVT0PXly
# DATA Y+EvoP9p2t3/laqCp+t/lq9cXfP1v6sr1/5L//OX0v9uoRxl1157BGMmGFCzqn2LN4pAfeLcsrK2uoFhukC2mAGnvLqmf4EiSP/d
# DATA zxcQqx38nrqdA21iA48LXWSY6b/AVGr+Nik79JNRdjqA+x1VOB6qI+mAQh51reDeAof1gqmaIhgYaIHcz9DzF72zSYN71J4HAFTj
# DATA fdrf927euX/rvbLNgAg4n21Kf9iG6HtOe0U5EIWNlhDTERUU8NLpvZdMSaACQqHaTnNzZ3vjnZLE3HZAuHWmUUihE8spYw2vpXTz
# DATA 3vvrdzZv86kCSBUuCpUHRkvgY7ohEIsZ9P58CadKHeCZeloqT6Ko4EvXrpVn9cj2pHkXTqubG82t7c3313c3HOh6PJp4Qm3KoCt+
# DATA yiDjXLjgOL3TyuN/nYxV+IRJJFrYSQUj3CvwLbp14FJ0zQfhQsxYBJ3zgsi1FrhScqc1GZNvEoHs6ru/8Qcq7K4tqXtMIYWcj4FH
# DATA oH/DIFaW1q5j2O7Dh5j+SJaFAMr+sF06LIM+bBUe8U8lpS+vXKPIQflVeZ7poMhelKawNHvRyORYGNzHHYEbAcYUh04kejIJPcmH
# DATA cMIbpY/AJrPV8GyWzi9dYkcOHXGK0R9hVPEk2Lm2Op07/eLpauKzpTjP+h09V/fW31/fvLN+09nGOriZAmZlq/fozU42AgVOLtu/
# DATA 50VE+7UZIH9kDxKw0TQHQ4dnzCJK6Uk/R4X8wbDTxjD+tAeulWUHpR/bIIWo31v1lBx2Ib0E7GpIlO3PtO5fLMtNurde/dtW9e8A
# DATA dd7+2axV9xX/UoQ6SUmxd6FJ56jzgsm35JmkEIhdX0RkdoMRaUA5mUTRIU3/kM5/ZjJ4gUDe37q/jS7MBMBgHFOlF5Zo3/wJWU6w
# DATA H3IfU3AsxopzH/UrrEudp6oKfapa1qC3oXpTw5ubXG9VGQL5YGi6YTNQFEgB50A9g99aN6d/ayxP/fv744wyF8GPo2HrGIUPU1gd
# DATA uaZVxLCm1vAlHP6KNyy9CstxB/ZaQ4/FRGEztU2r+93d3a0drnl7439/sLm9cTt1Th2jsx1asq7oqhWn39q+f3MD2JgSs0hvoVM8
# DATA q8vE+nh00h/ynbSepDfVhVqxGQRv869/H6y/v9Fc39qkk0ZdL9BZPFrKzAQDhn4AgKGGgkkxxb3YS/+mqm4vj1vDdtaGv9AlLlX7
# DATA qbak/t9yeiNecmvYV9x6PzGzCrclT2sJpI4CGrRHY28d4IriDX0d/r5F4GJdiDSvmMyMOWlQAa6ALmj4XQ3/C+Wug1ZV3ci1aohV
# DATA a6hczzOjXzvKgHHMmCMGeFbskwcKcPPkzV1P8eqriBJ00a1unbpBP0gLh4Yt3XCt/6G2JzH9UHxM6xA6QHoFULuCkNdYAniSce/D
# DATA vLG3Dy+ADVO3SzQcfIsWGV39Qb99piYTPr/cwNdsyrrROSrB0zfXLmEGGvhP+dyZtBuRfumKVc8m1JfaAFKG3hyDwrYG8nkJn6vL
# DATA 8MRMM7reNdDjjvJSc3H19lDJwVRRuTbqk14LpTklzNnpIj/Yjz7Smlr8/VqjkfbRsoyWOipUM0vqlTYvxGfRqRdDXDB71q1CvZho
# DATA 7P7k/LCr9qAmPqRHGPtkoYTEXSo33jTErI3dDVo25OyLrUFnkYzhi8YYXr6hBl7i/uun2s0VRsCq6XJkAAYn5oZulg3gYatFpnLx
# DATA rao+b6wPh62zWifHfxmNIC+/pQ3r/G+N/1Xfqs6/5n4E9ZRj3ZVNqs+g3N7S/lukEZ+7x4vpZQzTzB5sb97SgRa6MtauK4ZTLpWN
# DATA ykqti6+vErok8vcU0C4GTfwpgAca7RSU+pzcOgke/rf0NKqZwsOhkqgyCEgIGVEoDxPpwmwDiJsuEVox3ZOn+1JT5qutGss3gMug
# DATA /xJeGVSBg6zEUR72HsAXGD50FF+hMOyKdrBikaj4BhVeMrgNecPAR9MOy631dzaam3fhv6E8hVdrffWv7WZwsW8Nz27rsJkSAYxA
# DATA elidyRApAodcpSv4Ub+rGLST0UCHb9GrMoeFa5UYRJzZDrNgRipQBJxPI+dBQ4pPpCONnL9YylGjxkT2Eq+Ek/jpVQT3ICEJ2sIi
# DATA lRffRej670vZ/KcQ/akg121zd8aSHSFx2Qyk+wivlR1iAmeI9qsy8Du6nPcelQ1l7kGV+xrqD4rDf1FU8jBigqgEgrXo56hCcEai
# DATA LjRqYYclMxB7WynP13lGl69WCTizWh2o2wdedTIG1pQAeNSLYsCPojnA52pBkcBSOwm85aJzof3ujVu9dMAXWXF3zJ++o33RlgWq
# DATA X791a2Nnp/m22rEg3lJWRrynE9sBPaFFrcHcKEXMh1tULGubzlr1veLHWRt07I/gRq/nhLSPN5L8pDUk74+EEsQoDnQmst4C9xNO
# DATA /ZQiC24QCzY3ZhxOinPOufBRHDighO/Y5k/rYmRpZN+rAjjgyYLO9QJ12U4By8E8X3lJR5dRNyR6Mn7L4yYIK419Ea2oPzoBOPyC
# DATA etyMV3yXryT4kU2qIyemBjVBNgJ9yX/NpFHVc+UAcmAvGByP4EvOU1wqNRnnk4k+QWhAdS9t6V4qoWngwnB+6ZJmxRqTQN6VOVOl
# DATA TuVjPgVNw6VLtHyTyGVZTJ1FtpMVE1zHeYoOU6rrmqBTGLv6Df9MKklANhWmGXtU+vdG9Uz2mt83KWXc7C2ozkuth7gL4c0P7u08
# DATA 2AL1gLlrhpogyJMkgcIMCF7FQcDD2MGYsqdigbj1p5IswuAzSoYERwNJzzRS0OqgplBvf4SrtQc4ILo6Wh7okNQzmUNJtKhf7kFI
# DATA nG7ZHlb03OnAaw2P/8w53bfu33v7zuat3cg0y9nFqL9zdbaNQNHRVbRCWbKp+br+Rsx7azRqAfcCSIqQMhDlPNXpBt38xGIedCU8
# DATA Be7I9Muwn5NpQX2iY+BAW4Ka8aKnvs1Le5dsmzDJ5XKwm80QMHSOSzsOIwh3Q/xh38lyhgy/hG8q2geQoyjrCy73MsRJCauYMgVv
# DATA UWsBCSzRXlU7uLrGlgP8bi+lSAdIZeZZFAi/n7wPUWnGHxBP2C+QFalP0GZFf4B7ez+ojjOm/sX8/zlC9isPA5pu/11ZWbu25tl/
# DATA V9b+y///L2b/3TnrHaq7dw+MhRCcQp42rudxf9g57mAy25bMKkMueBb6HuUrFPgwl8+TkbDu8hPOSqqNsUeHvVFX/wBIRfWF/mki
# DATA p79SGzJc+F/FWvzexndAQbnz4GZz68FNxeibt+/fXd+8ly6s7+xsvnPv7sa9XYx8QEEEUsMM0++W3qqTu8de8nC0f7n8VvA5vrjU
# DATA qF36Zgp8rHYXLHqH3VaeJ7dxO9JRY08dkxRAzQsxxF5/eArOSMyxCm19fPjKazixRrby0dfJm8mV5RXyq2SnLEjR+zB/+PB/e+sb
# DATA D58sLVUfPlk+evjk2tF+yiwssOLJrqc00Car1vl49MwIzKOFPYKehMYIEUNeqJSf05bAwClkLoArSiVZW1uNmicuPkD4kkZoKqmR
# DATA HqqUdtq9VmrOk3KtC6la2TTt3M4d8AD+swTVORHUljgEFg3QR3hsz9t7UAkATWBbYPW9gtbctJbqCcPxqUfwrxpYmzKJgUskZAXE
# DATA bMj2LzT4eZnAQEXd7Za8XNBqxyw90d6wlz+Cv9S+SQH2aTgq81ViaHogHDGD2hGLJGxhj+1+qiX+E61+V5cn+k35rbnaewWq53ye
# DATA 2la1V68u72sypuRueiLRcoXUr9/pdelqVxVYlrUlWpZaqi9X8JuugDZPmDP+RR74evVv1WBrzb+v7l9Wjxb9Z+VLNO2Qwu3iI2UB
# DATA DqmEjCLC4Ua71AwoaMSR22TKU2xccrNISlO+W1p0FmAE8GSePqvb0frbcGXffTeNbL+vwg2I9yiA1Nzrj94GNBtvq4J3Dc9EPebA
# DATA apwczFi+Vv+i0sUdjJZW1pJL9I942wO4KViN5TCJsS11cd+hlZXoxWy+9cVsi61Ry/cZEkO4nCyX5WaD4mV3mK9GW7yeUJ/aDN/2
# DATA JCLYHF3QH5JnirsdtK9KzQQ8A2P9MJ3hrfbBtibKW9sb67uzKLai7xxF9NW6XEBfEbe0QmIzpPTnrWKgxkZZEmJoDj/kNiv8DMbW
# DATA 3PgbNVzx+97NQCV6E77t9I4373tbtKB/D7Zur+9uNG8+2PmOo+nUn5x1sm6b+R6vtlxb7ZWEsCbgkpSXkBinOiYZ0iTcG5v0DHPg
# DATA EJg66UoQZt4WKsgHVzzt9+7vNu+u31t/x6iOjL5wSsJvya5tSvmAZ9tXDuO2LThl4vB1F6EYkL8wX3gM+pJWAzG0RBkXXmxBskep
# DATA YIKKGU9JSx3LybcayDrwZRl+LV8tEk+8ulhAh8M7IrjQAY2OSsuV5ZXrxlHJ9bzCZmMNisZ4vEVd59fY+euvSC86Sfu5XVad669O
# DATA gkD4QogFCP03WbDgeVjXxGZ7xy5SVkbsrBR/kW3K6qmMfwgYcWQKYzHo/GKj4qEQmFSkJeVBrxMDKZo+h7fu3926v+OpbSOcJbzd
# DATA RfPdl6Pqvgs2b8UhWM49mCzQ1+Ex5k6RfUm/F3xTgiHOaLaKqOUFR4Qk7tss8cShcjGDopfi0slaj25BInOFfkG20r39WFOO1yzX
# DATA E8VR81vaMz/cemFSCAUE3e+CPO+yrgg9l/DbPQIf3/fUvfhOq7vxGoFPQisPraluYl/vCP3AEYQoP72ShFZXXo0faAHIwlsy9+TJ
# DATA ZCrSlkLVB7zt02Yzag3cuZ3cA2fzhWXkmjj/qJu2ShoMjETjLnrOeErdsnOAcSXFrWgYPi64p+5z4FXCt8SG4mbL5b3lfcf5XOPs
# DATA 7dXh8geeiq+rcq+nrws6+v64j6IBFVyS2Wra+jEOpIQlK1pkJe16p2s+hfJKoK2bLrCrNEQrLrF6JZVsBd59K8FrZQlr0tdI+CGT
# DATA hqffSMtzMxb3cihnjrq5XFft7kcUFroYKKNwUtU5iLq0b2jlE0Y04rvGchknX8y1dNJistIJSEqzyNB6umAPLDnSngmPrn13fUMa
# DATA 1YbQCtNwoUlC5HvXlyPtURXs4LB/dGHR+XGd1vkos/XVyB4ZoAJPZ9h0p4S868KpPmaAncLPhV+Ja5oNWzpKQPuKCmhosx51k9Dz
# DATA QGX21Bf71lNJJgZyznf9la9EXbjgsc6kqBsjbSLqNVhyPs5QH8g67hpnhCgvxOmC00w75CFao+o0OILJO6EVjIA4cZCCrhZzjnlt
# DATA InnUqAriB5qjashL4gsH6Wknz9Hfx9lM5ykOVolwPGh1UaHQRfWIe3aSPdEN6ISlVL7Tnuh9aO0OHLZCmB4NDAFgJC24CfFdAy9O
# DATA 9rZg76jhpdm5qxTsbg4rMFcym3uFkM0aF2AUkn/SIMK9LyaQWgh0LlKYw0qEuTrPRvwQr0l6CdBJaoCQJ9t6DSYxbQt9uxeW3ofq
# DATA qEN7dh3355cY312/985GjLHbHaUbpz5TZjDvWUh9jrh72m8Drlzbyv+vzE6nsVIvnSGLswtFjjFTmOMrSrWis/rrKCHNlHQvxKR9
# DATA UXgaL47xY313LBCpi7tefFIWj6U26A9Kqnk/VCiQmqPefmF9eFBoOaSwvMmG5zsgUSXBd+xTgBfG9vh0kBuXt6yXgzNRKz/sdEjx
# DATA XcHc9L1RY0VnAZ/DbZEbQGYO83+QpoGDQuwgxT3wmnuTIOnFCHpCVGb7HzRWsIyF1McdlJWNDzAoB2sL1p52vVccyExNScMY/vjr
# DATA hWmUZPjIKw2I+w3/mDAccMnlpVH/BJ2KrRq4cUEV5kR+jW7MYaOat5m7s/Odf+PXpec5WEwWMa1QpAf5IusH1R0yllakCgMDMzk6
# DATA x6+VynCaOx2helzNHT3781S6XC9lgAAVcWOpfw1gRyjrRU4aoQLHGpvL67TV6xyBFMJZvqyH4Z7TvWjiLp2UCR/CxnyCS89pwTCN
# DATA pNSDRM8tz4/XJgPzJDFRUVmKTHM1MgkEduxtxRxzWW98imCnJU00dur2vSxkI3SBFoqPULtuGyjZQ7ccbygisgryiZkAcWWBjsS4
# DATA 4xv0IrKIaLRgPgvaiFNWKU4TDH7OtQcahYXptdvJnP0lL5XOPOfqLbURo5VnG/gnxAEGa6ipYwhu6LmSm7nOiy4VoTIJzlUvkhW8
# DATA mZ9+0KMtd9wjVf/CxQ/22NzOvTjWuCqYqrkGXHLuC///QE13/P9OO8eM7/eVugBO9/9bXV69dsXHf1leufJf/n9/if9947XFcT5c
# DATA POj0FiFoYnA2Oun3ViFK7P5gVFVsgvPZ/r/tvXtzI9d1L5q/+SlaI+s0MAOAj3lIhozIHBIaMZ4hGZIjWQERFAg0SVgggKCBmaEp
# DATA 3rKk5MYpu+w6qfvHrVOVpHLvqfP3WJaskWTJX4H8Rmevx3727kaTQylODmFrCPRjP9dee+31+C0IHW0PNFxmApfUgo4ELE7HK5Dd
# DATA 6drjA/S3m1NegaNj8sYDTQasXOmJJ39TIO/P4TT40m6ACfgYyOogkWTAy2+2X6DpRTh36eRdXiiabkRDKnY0HeNPnK7f3hNsL4mE
# DATA sMIAyFqV9hCftGK+TKstFaSsxhUKWJKnQpnKpgJe2WIiW+JVAlqQgGVwN3cxxqv6LDzjVRkqoV9N2JJNHTTH9xtdrEHQvwVGctge
# DATA Ix7JksIjwSsmJIm4AHuiTtkmj7Syy/YJN90eoNAbzCxBVoIg7o5r252NR8F1F9MrlwannJNMJ1KyOjGcBtstSvbQK5swG4DELxpM
# DATA acKm6xmjIu0+HUOZVjPUatykmkp0xp2t8d+SL+ZOGedrrI7DYKrHYmXWYBWaJ5iixMmR4TTtfk+ISbFeaG7QWcwRlRh4eWmwFLqs
# DATA YmllOMVLLWephcUkTKirlv6jlJBJRjvos87NguwNI4ZQ56WxE2KhnCdW17cBZMV4JImHk4XFUprds3fYKZYzL2oo2QvwB3qrqU7/
# DATA UrVMaenIad1yirZONVfhgpwKenLigJ6cfr+gJzkcCelaQTe9ZDsrM1GVtKs0mATv3LntdLim/a5xqN5YKKZbT1RWpxRuQfNHOf8m
# DATA Q8rSXMB/DZIChdkTMQLAqO3VWuIw7mzcnJL3PtZCLedwh5pNSPYS8QV8IlEq1imDJlIs1do4xBEXteDEqk80DqPTaF1zsJsMs+Xg
# DATA A1Hj21sb6zut+vqqvMYm3ifYTkhxf+q2aMBVJtqkbGQg0rWMKEG0P1yeDc45QYdxxON9CY4KaPNCMsOg/ILVTqrm1WAVWYbERIvZ
# DATA 96vdGQ/jOMAMBSrYW4WwTYYIeN5B30rMY8mF/Qxg+OGWfIVjbQmDQFynIJi9CARf8uXsEj56+2ivdzAdTmOOy+Uo2pg9meEtqaE0
# DATA BwMC5PEGPm9cqzE9UsC7/3DMkPwFIxa/YJRz4TlL+2D7kJoa5MTgbqwcZyw3VbKZ6EZ55s1nZVGBx3rBS1pWo5uxsPb9qAS267Xq
# DATA BfNQtyfMffwxoQn1t15lYroU8pWqBFgXgGY9Scfu8rJutTCtPrJnqYRTjxOcMjZYZY1s0oT334I0AJbfvVgt0/5EKwHjiIAVRTO1
# DATA kVqj15EZjWsxkw0CLmgOwWYNszFaUuePEUxbFTV8OkCDHxZZGfNDVXKpWWhSTszDzrjSG873hxPwo57X4cIJOBjLycUYBCJlqGvG
# DATA zI4jIYD0+BxlN2qeGlVeVJ4/VbsvqElTrysRIdlIK+Q5eft0NvVB4fn3T3Qb0z9cPbOe4pl0P4mOwEHNd4Z1IsgLCfABiUcgz43q
# DATA ggqcp0ByqCNpHJZ3YCKhBh5eIGDXzRBUp90uborOKgPil2pVKM3yeGBvDHoKo5lrfcF/um2suCp7lNH8ovICJ6gQCDYWYjfkBEVp
# DATA pGbgboif7poUlwqNm8ZLTTKE1Sh2vNMeQRax1nA6GU3lxQnhTtUW31hQTJP7Sd0CRageICMNK8f4k/hrnSmgasPWBjQsczAF4QhP
# DATA kYyRCV+nKP8yEEo8GdJPhEORYCgI8XIKdheGTjG8TSnxDPp+YaspkyXGOxlAPFE7JuD+gp3wKIT8btPOYWCcGCB55vkvzj4FnKTg
# DATA 7Nvzj88/woybkKDz0/NPIH9mcPapzL4ZOlDz4EL/wUCwimC/38YeM4LTR5j1mKUOfllCPyEw02dY7R/OXgB8E9XiJO1M1gWZQsD9
# DATA ZgiwJ4Ne1MUKDXio4OwL8f6fMBXoPwGIebKMlfaAIUYBxEjKONzQbjs6QvNYyBcQzsrEn/rcVybziDa7OhmqHnz/K0wT/QtMUvox
# DATA oF2JkfHnRhU3PANddGZWUSPaZYEYKUMh0T8ZMogCBFnSLXUc7g0kEclLQGgMx2WCb8kBeJHW1N8EJumcPQ/dfKryQJHMyFvYD8/+
# DATA B2XLFsPx2dlzWVvhRC250yKTyxeI8AUN+yVm1X4OwPglatVnwUli+Z5W4SL0/7QSmCm7GdBeUPWvRIHwMiCDQXLY849tZ1y9uASz
# DATA 0FwKnUSA4RQIowdVLKZrViIWJAkp4zhr+YJCwNCb1OBhefq59qBzaJ8YebRhdgswvM8xwy5kIf/9bHS0FEK3VGgN119mZDVJxj3b
# DATA 3JH0YBi0hmNhB5AUm+YoqEelDk2GNsKNQtEy1SXUa3b3/18rRfCXigO91EAwdShIq1Igu8NoVrTuy6zC8eo9nV3RYSVGIZpoSIGu
# DATA 9bBiu4OM5jgcCPQkh4MgLsfoytoIy/v8JtwrNpsSK4StFxSn1CJrIENjobKQL5GBt0VeiCpjOOc69e3PorJ+FI1qhMwNXzWKlblI
# DATA tOHBl2UBIun0r7lUoGrdel5IJGtxmJJZ+CNpwdPxSskQLVhhicWK0hM/q2ZMP6kuVS2Jz6XxzOApTJ1SSzKX4lxakI0tLRHBMARa
# DATA eJNIUgof5fJgWEbVwAjTFahrABGGfAjzudLlfXBNxD2LPURghkHsco0Vjhg35/jmWa7ZTugNnnVS1+w/i5X6O16ctEnaq9WT0CSP
# DATA wDJnYuIjF9VkXqxQrgPYTW00/FkQ85ZXLFjsKl1B8fCFvdqKrsrcA6DGX5vWo40QVyN50sE36y66+oV7014fhB/t7qffviAcmK3B
# DATA cwHBZkO06YpJSy3rdAruW0p7KLk3rKhjnVRhlyHbmCjfcwo8nbPct3AiDR5VTHpuIbwl6Kal2RQzD0rLaWU66eCU78OVQvja+68d
# DATA vdbdee2d1x69tv035Nvm9fpqVN9gRdMFXLMQ8SGQHmHgkEVRqLjWaBzZpYJGjwQMI4jVOyalwILWr8pFCFHJZjBnNVCkdjqX9AjB
# DATA xpVUC4pzWY5k1G4ifelMlu9Naa6w36VfzO+k1sYaKXXVGC27DiN5nrn4nrbj1pjgOUWBWgUmcT2NXAnqYN7CUAWHydIprlxu0wGt
# DATA XP67aQ/T56rxlszSDWoyy9WMTzfAw9gtxEx9cjRLMpizqVGx+2shjKbClnJABlsnBk8IREz7lBtJJHT7lRt7t2SkPDBwYaWQm1il
# DATA bO438S1Za9CqOs7LZmNMyNkkVqbZHActM8UvMoVgbDcqXWya9cSDD+szgTgOq7JUVxHjZeANb4lNM5agK4Z71G93BBMDwKTwBz9w
# DATA vP1y9T2laWb+KxMc2TPmpEtV2Mg8r4aCppqu6tGCBtlpaOarM91ajbFy+IoqxINhklhqMyT5hCorRU73KPG0GK6ThDZnym2Sv8ih
# DATA SYwD9KA3aXGjJQc3ppaGKCm5F30za8IHOuOGhg3x1BOvmFqyhXJsRjFxyFMFvRpsT4ajEaKkHUgk2pguVYLlQDIvTKTVi0WbObss
# DATA WpbEWTxA0FrpTiVG8BmagFfvVxJzS41WGjeUe7uR5OTih5ShPDDENwVllLsUQGwyVdSzNuh19LiBA1xyEzCXu/F60u+0hboaCPop
# DATA 3Fso+gO2PbuS6tol9yWriivditwtj0bsJBl+dRi1+xi9nb1LvYOPmVfgkWnsd2fOt+ORIZEbAOpa4lshXTl27Qlp5aeZb9Bhm0w+
# DATA gBeXvm0kNgwtYGMZyFVnO/Xy4elflGYVjkGsW0VwfVByfAPKPdJ+fctnrC9QtZcrn+QMlUnot1XuiaX7gW+a5NzXxNocyFHHgLzM
# DATA +ZMzTyr2rji3kbJc8KFu2qQ5g/TvM4+TOjfB+S9B1xiYmtGzr84/Cc5+D2dOvMS5CLwjgAqQwlIetHWP6upj1Bp/ffYtaCtBcfxH
# DATA UBl/i+ryz7gDv73QzKRoJnKwb/8e3Oq3jyGDBylnrl6nwpzj5k15ttBb9NscuOLr0qkt1CRFB1Prhd8tv5yUOAFZBEPRqm2XNtn8
# DATA W6pG5bWDdpzjxn/gjkXe/qQohKNlQUFujWPMHCSdlSvL44MpsLNNvFOQRk7R91qrJbaNVqtovAkmxlabXymESstPMP+gDqkBmcSd
# DATA IScCiIW4Ii1mqK+UcgRpPaN+l7ScFLZF4hObZeEXWf3IxsaaL8K6QXOctLMjiw1VgFMZjijwU+aEQcszik1on8MELNNx39T4ebtX
# DATA RsUBtjJjEMplDJuB6L/jUVRTCcPQoFiT7+AfeCvWp0r4VTGMk4KTqrFLk5npHRyWkukeYXEAfIicvsRu7kh3eNOwftt+E0jR8hjl
# DATA byPPqSGH09S7fAhfpemyZCm8jmOmAiTZWLAA/rfG7R+hay4X73qPJDZO10BHG+U3aKASbP9CfNarrKYOaW6jHkzVVINkRK1v6G41
# DATA s6aWky+aPM3abaTa33yYiqYDHX7nkxx+twwAeEWdJfCXMgUoJb+mnpZYJWDeF5PWQrtHq4UU0GoBU2m1Qo/rKbGbVC9JlZnjJ9Hx
# DATA 7LwcYEaIHPTXMbgZhWf/hlv557R75zQIWVZIsCu/GXhMpqxyLpFhlHMUYVpt2NG/Pf8tVAKFkUEVNvkvoXSovxIISnzOrYHESFj1
# DATA p/juR2jJQxlOyAQo0pUC8dpHlGgJdOX/aOQMx5a9ANpFWxbWCQi0cNqsQXgGOQ0YpHhMKZEKi/81AriuMv4LD6pXDv+eHf+1uHB3
# DATA 8a6b/3tpaen16/iv/9j4ry0N846JOqIxIXCQdj8R/xW/KTYnwSz3ehNIxSWdHFjai/PFgCVR42X2xBb7J/iR4i8fEYbZF//s48Mu
# DATA ZEbGNvrjOjUWv9ZtqcRuJcN5z5SaSpYXPMvLPQCs6E2OyYBbtSCf7Rj3Qri7EFZ+NgQHeoiehoPMB9KnnTzaTbViaDgUSbtrsaiR
# DATA jaw4+UZ16U5T4Up3hmNAUNUwQBiErj1aKa2bAYeg8FUT1qY4lOInvZQJQGpmhGFcg636g7Xtna33QxvfyUR2onIP+sO9QnhTYrta
# DATA nsnSI8RT8UUqNzwGLEHNDh6X9UGySdTqeCY4T9rcB1D/ysbWajIhM5SUCUWr5izpiEnu8p6pM6Bx51Q/4JJ2pZFO9uq6Z0C9oqwR
# DATA EZLE3DVpZpOUYbKi2aC7iZ56M4qTK/DT9pOo7LWHElwHPAhA+7zEvA18LNgT5Alqop0bln97QHhdcJQ5zdNHLbC/VEezjwKcG2LQ
# DATA +zuEkDKwXpGCIRAACjMkfXzUzFtkEy7ZKSwUS3rFD2Np0vTOxgbAV76PRL1tu0VRGTJul4+jNgYZbqHtbhl9zLWL9XA/IB9S0vsf
# DATA oW2AubcMQxEHvuhZuyMpViatIzbsAIJnLQRF9C3HuQzZkXndx9s4zPDUqDt9ldhgocbTHurQ1c+EsE5rjnWYkryBlfawlozirRWV
# DATA qNZ0KSgZCy4snib4F77sjc4wlP69bmxYLyyjQooFQ8Y/FO0AhYGg5JhSb9yT4cyePPbt8j4EDZ8sLpXu3TkN/Y6JUFJeFr6ysb6z
# DATA vLZe3wLMzvr6zoa9kShCvogR5SY0gFz4xfCQnk4f8MV4DJ8StpuegPkUjofBoL3hfOaDPv24ihWZUcVFQkpOk1GxKG8gs7K4lhFv
# DATA kWLl0LvjBYJlPGEx4KVPA2qoUGQcgUGoWh9lTEWuGB8vPJBRZAVy2wliSMYlNVRxTTOG0zEceBQiUg9SzAH0bI47tyi5H5FrmQoY
# DATA D31oct4+shNjisfznA/OBj1M2AsA/rCYH596gQX1ovWo/P2WHzNlihOb7MGxTuZQyUbj4dR4YrNRWWi8vZRopA0yONzEerirKdGK
# DATA XidrGqmUfiRSiaYaMBNbm4J0wDw7AGQSZ3U9VbxGGdcBLnPqHsYVmQs1HJhK4CQEIeZlYcm7PSkUs7AS86ZMKfhyppixpjQy5HsP
# DATA lxPPLy4sLBSL2fCJ2QO08Z7YQvy5kn3evzlyExdzgrwTs2vYcmDTcjXkMF0hEKBD2KkrZVARczOTJedSz/pkmLm5h/UHyyskW1Ka
# DATA 8+3veP/LuwVKDAW2d2CgLoqpFpACdyUlu5zO7Jpjt0qOhAQIno5GeFie0Yi0ltJSSG2hDVg7s6UXDTctKiyKg8hQ1rTGkRD74Kwg
# DATA XSOq0h1ROk1ke+AVk9K9xgtQ/mEzIArSA/8d3zFl48VoLzAn456ZVZd27TDgEDIy1eWIcFYKrJZpzCPMaClRcHizhpcxwzAMT520
# DATA tGg5EHhcVKacgrQG09FBTipVsR3qVEwmyvE8oLa0PKood7t62QPKd3w4uczB5KoPJW4o/L7217GEeWOhkM+a6dOz1jUwrNKAnzxD
# DATA JIrKgTFgk7P+9YrTCj88j5YFkg46s5qn1gDV3OuaeFz6bjFfpLqXx+fzPbtERLrJQR3FJG4W9vpMkfFhjJ1Fmacps04cidPGBU4a
# DATA +U8Zlp93I5mP5oKnj+TJA8bU+OnwM8orQKcJP+D2ZY4Shne40jKOCzMPF865M8fR4iWPFZc6UuQ9TuQ8SlzdMSLzcHAFZ4yLny9S
# DATA /P40eczlPInkP4V4UEJMJAl95MD8F65uWjtyiZuClaYJ7uD7FnXjFSWOoSpzhlx5erUQFiU1vLLJGtWC5LPIFclUrG0ypJYEV918
# DATA U1rTmqlccp+DM8LyifSHwvyjWeIFUtOjtQdbyztrG+ut7Y3HWyv10Aq0ld5JHH40IogbzdTF3Orn6ZI7Xya3H0GaDYKFsoyWuLtB
# DATA 4VqPzk/aZkG+mKD0V2o5uHbKAOByUunfHq1tP1reWXknaUEE3TrXL/gyEjdtMNLlimaHEGHzz757oWRMPdRRS0CyQA3ynIiudmx9
# DATA kXWjDrSlTTMW1lEyoxu9ZKZGTxGEllAKwlnKI7TSqXbVpqcZs07Ky1jnMHD7Uk3IOI4FKrvMmasBEreREbm+VV8N03FL8xyaXCSc
# DATA PKO2Xd96d02twldRoIgDsf+j2atMyFDS8kW7eQxxcGIIgr3x8GmMyuvRdBJX5hKSTcMTuXTTt3CaiXSSPg3r7MzUlzDhuwJByl4l
# DATA tTDigsyZxwDNLSGTAxHQkkgiraaBeBgHTd2TnMi2OuNeg9cTtpQFK/mbIFvMBcC5AuaSkkoarogxyDUnZ6zrWg+gefSjaW4P3FZM
# DATA 65xFkcuP7q89eLzxeJumZGd560F9J7xYjkCj7zpR4IIMhE/wLifXFgoOVESIIXpVT4ie8gTQViS+hGe/U+UjMwVBWIgCXN9gerSn
# DATA 1BlosUY+EjAwGmOwQe1vKlgRiQg+isaAoxAjphAijuGixCg20BgpszV4HGG2bSWSYwu47txaif8kygjLEngV2ghjWSXsikZlzORz
# DATA BYTBCJmgbBUhq0pA7UlnZDwFs7YH+TIHBxq2d1NMnzh/49qCyYUW8UPQKP4aM3SwZZgTlZX0A+D9pRudAU4JNZoQoJxdpCkBP3v7
# DATA +xGqZ9Y2delHEHAJYJ1BG9tZCdZxhxDiHNBxe2C4K0KO0AjgCr1MwpEhnfWttS+J5T0TFc/QQKRXMEt9IAVS63TBXIT3SEfoMG6i
# DATA h2dNPZkUHfRjZguNV1N5GBdwonweWSegHB6dxadLTYQ6YdK7ZOBZ2jF/JiCV0gHM1nqcXo0A/WqwI/ikmhBYYOTkI/mqnD7Yr55E
# DATA yHrH8WFvBIi1A4I7kgetLuNPJixLvt3CHFXvnqEf8O0cObG+ksYDT4Z3iKNoQzxvazJEajFIIaeZQC+KSyCNzqXgeCrbDxt7Kq71
# DATA RyV/96ekT0toXyM/LePKcOzYKlVbXrmgfcktypGzNSJ4OshoimdhsZjF67yCKDNMSd1FyC58Ce86ojwP5P4sYHy+aMPsJDObmVkl
# DATA iILpshkdSpcK9Ieyo1KrzFzJdkxSHn9igOxBPg15o8jb1/RNfAlxT/dCinnSEc5w3TX3KCmJJOcyK8zePce56C8MNEm1ZCzbnFaQ
# DATA lzK1caWXiPInkBm2gNNRynTqdC1D0sM8ubkmDz2JQ3oiTamUZuF6Ygklw8zJr9ZwfTUOXSltoFd8FWsxTDpHlNAk6/HlnbXlSy9R
# DATA w9ksYdzQUAwWsdooMVyOF3vGkHATL6FqzXDyTEdWwNS6+kG+DB4iMvOx3Xvec7wtmr3zzPQnyeVFontZUg0Kp4P2k3av394jkJUw
# DATA TR99JcfJdDU1tQuTJ1IDQw7OFpf2hsO+6Z+ujiQZ5VH0cpX62aiKA17T8V/HUnUz9a2sYrX/TyrZn3pAUtUput09ZkgYBbK8JDFN
# DATA AKyBc+7iFnE0FPxuOOh1MCs3P0+QXYcAaJl46EeqCB+Iln+5XHip2H7+9unQ8ezfitDAq+8nF0xRSxtj/TQQko1ckXg/Y2VCaQ5a
# DATA iRcaP6VLVjnJdtjrPqMZNnJHFjvWWKASCiNTvbq8+r7yEeJd1VJgq3ByrbPWEeZauEOcAxNeOzIuSW7WH4rjdH599cZmnawhtto6
# DATA n55doz1YLZatTWkRBSxnSSaA+mALJ45E0rQrxCB8qk8iQ2ClWIDY7FG8WVxYUIgTnWF/OPYUa9qJDZLLaqtqBYNVKHQLTxvlhEmd
# DATA TzEpaiVH85Uaz7gpaEmuJKlKBV2Yu7Sh6puIEwtp+kCDJ2dXgZui0XYCoSiArtibiOdYHQhQVGBCjEag8cHMpVLZN0s++LPFgLWh
# DATA XzWGqQ/V1TSqeI5c8uGZdhY2c4C2YHtt/YGEb0XNvdL3maTI6q4NjGMEy1W33QcjEYufYBpEREmcJw5riSuB1OpODtsTQ68AU88l
# DATA YswoUAGpJA5AFYZ6hsnTYVkShM7oKG0tbZkMB0miwriW3e4xQjWn6grgrLQiHyNRRbSqRRBnNQDBFPdCKa/SDFhdolA2dSi3gwsN
# DATA EYC2m0hluI+Rn58kLNtco+0qg+5NspWecELrnlYF0LJxxCbzSC3WEy20mnsIFUfD4GR3QKsZs/PymCTOk9XbC4sLu4NTM+v40VAc
# DATA Sim5EnW2wd1qUlOeCPI/ssYOFyQo7jlBkekrW8JsfezKSwUAcgvviKBjDVMTEPHzDEKDbxAoIA+YXSqSO5c7H0068/jcvCYQUtEB
# DATA OVAXi2aKGEU1+ju4rlC37CnU8McYTCx4V02mAYbK5bxodqtKlFN+JUSmKYFXuhTO+QGNfAN2jLZOKScZg6yP/JaJzCIoIW5RuvPT
# DATA opMli9+0DjOYG6l9JL2hTMblyd6dwsHeWd5urdY36+ur9fUdyc+kNicHZHRahnrKTW9EDZb9aMf+LPUXwCpWZ9ULwBC7cMNNHaWK
# DATA 06Wnqmpof+u8jUKOsGm7z+hYtJ0DNqTg3kNx5hQHuDfZY0nukoEYIdNf/VU7g0fAEkRwBJnKSLkSwzFAMPL2IDAGEfdhrTRWfAJa
# DATA 3cQT4L5ymmoYeYjMeYBRh2KaqcVIgQZKCQfD8OIIyxrWJ/u1/M/PhmNOfdMGZLYh12jfTQ3JzacGvERsLzn8t/staoAbkWs0q0gW
# DATA HPVbeSg6eZRUiSrQPiXEV4f3ZhWnz6snQBVVMzaX15kOyoUnTou+9XPK/mCAGtq1YK3/4yFuU0kkN+StZseYS9CBOikY6EV+UC8H
# DATA FzdldWSQssTNxaShocrgHbXYUctF7lPzoGI1yPOr255ECSL0NsfnT2byXQ14yKUmjHGJSfdqsZPDz+fjm4mt8ILlUPoqPD5gyHiy
# DATA QN65c1C8mW7NQ/3FXIbHrfqjDXF2R63Cysb622tbj+oO+Ia9uKuO6zitd3uPtt9wlKD7fjnI5x2O2SoTSBlNaykr+VXaNjnNZSYE
# DATA hdsi9TKK39IQLq9y7syDKKWNZFzPWZXROM0aiukAoMbzkuUUMxOrOMOX8GdOWRreWFmVNdYSWgA00jlPhUIuHrfVhWJqXC2X6CGl
# DATA ZNshey3IEkjYJoUbt8EglBRym95RB71HFjEnN3K9VbHXaRpWqrFHlgyuZAJXEFiKQtBELbfcB6S+mNX7HlxVCNohBurn5rPwVr1r
# DATA 2WQhFxmKGevblS8uUIs1jk45LkBwimjiqcJ4ajqgg3YidoMOMzZ6AQcSJQxe3kiqzF5yTznfBFodHBt1us+VPxJjpmLr4tC4mSEZ
# DATA JmxuNmQujKQLk2uGEmiqVxYR0CV2czqdyq3f4JTVRNovxRir8m0bGikNjENLxDmlcdtrypXLFYm+JAKY6fOfFNWLdj2saDLx5KXX
# DATA uyzGiAPwIewoyCvrGVNpoeV10zWUskWZUcdpc1liTq0VypvtOGbHUUkQDBaIB56O+A0jLX6jPgfxBDvSOBCLadDZtJU6OcM/ORFT
# DATA m/DIyeWXUbzoxLqu2TLbFttcreCOfKtCxn8HpiuzaDZEf4duKAg5jg2eaDqxthi+Y40DXKOIMIi/ins/j4K/DO7dvXv73kW80evr
# DATA 7xqykHZKBU+OHiii+4Vx+LeeMPBawQgNKDdv7Vayfxd/QBlNsvR1EEtSeZRATFIOmzXLYdOcJsdB0968KGMa0bXMB7byeHuntf34
# DATA /vbK1tomhght1R9v17lvoA6hogXj2B0oi97LhcOQ3dMJgTHj2TkuyZLZ7ceLWiqWl5Lpnf/TmmlyqBZpGv256Lx2lSwbO0NMaCBN
# DATA 8wCTOdDW6kRLhWGidwPGizKGiw4kOtSOvX1dnz8Kfn25KOp8p8yUALmUsUkicnBjGrIhzQY3oOlAUNorwQqDyomkMaMn4oy8Xl/h
# DATA hfzXj9e23NNyWhsSzgcwNd08YB22vv/CWQvpNW/OwkyBT0t+N0/EUauq2owHL08iLfvEmIIe4s3hcnqakVMtdVIhmXOOhZNwHpOD
# DATA JQSOaDxpMa9tMWONk5HJxC5KL5Fs0LXmpA98wjzgMpvT5MvJLaHBBNQ0cvEoDwHXmUyOx2MaiHepNCR6DzZ8Mmm15z1eLKsb762L
# DATA hb9ab91/uLHyk/qqGC2x04GwjqWC/zyYjvHHnEvnvtye+n5ads8UiknShU6rJzd39z3Po5kp/Ggb1A/zRlBMzxB3IU9AlMbM1UwD
# DATA VCy5XVHNNFLM8QZ7mZyBaaX7MkfSyZY7hfbTfImm8tjz/oxseNmrO8ci/i6sWpe3Ul3YHpZl1fqOshK+CnsxZTyNIzGL4kv/+E08
# DATA 9BnhRDIaJo4gPpvuDvt9qC8gh4LK3H96m4/PonV1tsSrtw5e0jp5NbZEa/u/cttXcuu9ebNwErqmMImUPWt3QpaZFGr0kQucM2ZZ
# DATA 1PJnq7y87e0SdoVMS9l3nsfL6xQ5K/Gk6RR5MfvVxe1iL2OuyW20SGbVy1C/J0MqkgYEy15m38sywHHhyrCG5eR/Pc1YeKEBTzEx
# DATA GnDyL2E8u5wZSWYK5FqcjMuZefeuwj502Zx817alDNvS952wMJXRmfkKia6mY1vD6Aj6OvYvBcWTnkrF7+HwC+kd4mopC251RR1/
# DATA aLid+2wHyRMJgkEoHSm5xNbIKWX47LgWSmCTcDZySU64Esal8GFSzF3VmTHX0HNIpGXIsGFkckQdAyO2x6HSHnQOh+PZTpyra1v1
# DATA FUCwQB+S+qPNnfd1HGVPwgNcwJZhWWWUVCchJYzOCJEfAeKKBigr1vMSbUZbCTjtqhgZRTrKBzdfKMzWxk+NQokkjfB2GavsDxy2
# DATA 21LTXu2yp255aR3deLS8llBVot06P4IradJ7/Qmdk/oQO10TBVQYT1oePHkW0aohZ1TG+aJFzZgiBh5NnsLIzxyb04+vuhWZMyfR
# DATA F8TM/ZWgjlb9p2vbO9thYimS6oZZTbrqhdifpXfp7VvdT1K56fG7rGNqxhHzxKA97hz2nkR8suWy0O02GA460ZsyAb2hTns1mA4Q
# DATA OCHSNfYga0x7wHEYERhTKHHM3hiWvXby5frSVDKqYRd0sTaKzqWjSbCFbJAE5wqwPRM6wlPMZZG1XKQK3CfkoM3LI/zUcgbTz2d3
# DATA vURwXK3hB8ZI6Jc7h+LFAr5XzMAAt1K5iUd469D6e4+ivnY4mYyq8xrovXp7gULdfA/DNMtlUBlrmGCfDilpoS6Z7bYAaU7s+F0j
# DATA OrEKnlWC5uMy+GWOIgrOFGIqqk+qQcNyB1FVFR3FezhCXCDx/H64uPR6ZUH8b7F6AldPMUTG1dQT04E3ThywCBK3yuNhP829xC1p
# DATA eHBAgc0nYXfcw3TEZKQsSx3QcCT1hyfhUftZGUzv8NDiwhHpIJ+Vub/h7fDUrYBiTjuHUecDLGEixg66Gq48WkXpUlAd8lT8dz8C
# DATA JIUbPO96MGAU5tHYKmTleSrzRrEiuM+gMK79pQw3x5So48rwg7cWqovFYqWDwAyFovOEuMXICaJAIdFA0+8ik+fAZn1B8DbgUuLC
# DATA 4hIFo44nrVE07g3Bky5cWojD09O0zRVGvCEnSxzjZgJ7wNGOvtoW6hMZ5J5wIqJpSc4zRcfrpvF24LaNL8tgCYZgUKmzLbUJ2Z+t
# DATA N07UG6IVp+otaBJkz4HJ0v6G3AUuQDfNlS3SlLXWQtJxVVLMvlzcWTHRQcPALiPPLCZAF6tLlcXFyg+FiDLqDaIwB1NQBk8YnQcb
# DATA q/X7jx/Aw0di+Hpwbpt0RrWFEEdR8oPwjYXqG8jw7ty5XRX/GV/np90RUrGMiPPxGz1M6BNW9UWmVcdDJVOWIQy2Og//6ms0MtV5
# DATA 1gNb3us0ZrIJNFK6JEkWZjl47XQWTyZhqiyFKXFYcNX73437ncO9bP/iKoKpFJKU4piw3SiA5Lx4ule0ICvoy+lLwPSkegSaGrVM
# DATA ZWiq3j+HBrU7W6MgD2e2btOriMptEzt1I5sIWdSGlGO0Z0xeXuWdfhwjqJBM6ltZHh9MYbVu4p2ChL4DhUGrJWav1Soab1YEfbfa
# DATA /EohVBHuQLOEulxrhEqfXtYw0ATSgu79IUH5TPjQw5oMbX+ZjiPFl8vTcZ/v8GmgDMDkuIOBWKX2buVPiUcVQS8MH4EnyTIHrSLz
# DATA msZRGfiO/kUlkWzkYh7IrdCH2dDMGJlyGchXPA1RuLVNVIFJBxhDujSd7G0HohAlekQOTE24aw2RPR66x7KvvSM7DSkV9QzLZKsK
# DATA dY4MKCbYg7+DIIZq12NxJ0aTPj6Lf+DpWCNOwa+KDabgpRQXZQK91rrTo1Fc8AKMY7mk4cCvBp45/jb5ZDSIBXm12nGn12OIaZbl
# DATA +1ktjEJL8YtGd3yYlGxiBtAVTF8nx1wMnr4CLyd5LjWNWLXAaUHJ1naBLyZqrtz2FNVcqFcdC54eegkUP2uI+byA35WFjl5KdZr0
# DATA dGrGXOCyzqAOCQCmWnuZCXd5RkZ9LnizO0qGvo3Gm5Ujl2iVwbYyGmTgBbttgYuXr1hzSBPAxO+BnnMU+JdBmJntkNzd7b3UXV+s
# DATA VmPRoBLWbYrhy6xUWcZAgsYjxPOqh/5ZSIdHQl054RwYavHs7spN0ciczAr/xMSi02Y370LMrlZvwFVH9AXTRXbVF2dEs5pi7fgJ
# DATA EH3lDJ3SrGL6OiH3SkptDzFtlh+ld7Mtnl5i7ejtOQmclLBLJHuhhlOaKBoLzewKDREg7WxpkLv0m7+K2dLil9tVjWqUNk+yZNNS
# DATA LhG2sklOY24JUVc0rIVmo1YLm9RqwTpstbhFMMdx72AwRWDFAnxt9yvbaw926luPSoH+/c7jTTPRPF2nPwUqoBRwKpabLXESO9a6
# DATA lqT/C8nec5d2/iRxYfs4FrRah1q0KydoWIZPotE42u89y/D/tKF6rTS9CtQwV2JMT/PEUTjGjOgu2nO6VCNadPbPwdmfzn9x9vnZ
# DATA H86+Ef9+GZx/dP6xuPBc/Hxx/n+ffR7A9fOPxWNn3559dvbV2dfnvzn/R/Eo3P9tcPYV3HmOL3999qISnP3/4pnnorgX5x/D28/P
# DATA PoPyzz+yngvg/1Dxi7NPz56LJ785/xVU/vfikS/Pvg6WN9fK4uq3oiyo6fmb0K5Pzv8JChLXPxXffyN+PRctcBr8HBssyj/74uyP
# DATA +DIWUHFP2aTDXV5ZqW9vt95eXnvIA/JvoqxvRaM+F3+/gtJy9Zsr/RO+/KV4nioNzOLOf40j8s7OzuZ2WY9LKRCPf4u9+EQU+Q1/
# DATA /7W4Tq99JCr8jX/0nsPoBeZAOcNx/ivZgT+Jnx+Jp2CK/kUMHD0Gjf1KNd8as/NfJcYMXdZbb4uxaj2C2J77YDBae3d5p45D9z9T
# DATA Jg87KNr9B/gpp/0bGAFxESjvOfSXrCzYOWgEXjI6uXBvYUE0/f+TxcoRx9/PRcNFjxMNlgZJ3XBsqEOi35797vxXYm6JBi9ClgE2
# DATA DwcNB/OP3KrfYX8/F18X7wU/6d1PbZiOD/C0K23p/E58+QLa+Yl47kUJ72L1XwNhvpC/n/MwIgFWA9Bvx9V59jmMnrWPRn30Bkw0
# DATA DimUm2Yxi/+HahCtEqT6eyAeu2VY2ediND/Bij8SD2NZYt741a95ur4+/zVQulsA0uifsCe/PvtCFPMljkR7OhmarTxNZ8qSDaIL
# DATA lebQQn44+1dRMkzTc8ElXiQYh2el8GR+gRQIK/GXGctafP3vwdkfxJz8Amn7a5yJr8RT3wjyeXH2e7xDdf8G2Jko6yucXkllgqv9
# DATA ShQpmgB3xT1BlB9XYNP4i+vPn99n0hcy0PF3W8eC+Ny7cwf/io/zd2npzuI9eY2vv764dO8vgoXvYwCmoHoTVf4fOv83btxYicYT
# DATA CsWOAnZSAimc88pq4zfpFqOnwZa0xElHLwqTwKDt3hGeZ6U2WP6mgkiXJ6/B+Ul+H8ZzGEcE1px+by/gy3C4kI+MVWFapFRXjtVX
# DATA wUJHcL6YowJZOpYF0lm6ZBm2WnQxLgV4omEltzgKDOK4X7gJB4MSgpxyWO5+u9eHcxsz6VooJJHPgUcKXvcL5IeSF27WxUEAOK/g
# DATA uS/O/565LbBq5pUsj4GwgBvHt/Cg2BlJZLNkuBfIbEUVH0NR4qmvcGt/HrrI9IbALTpfaITcE/BDhL5AIkdIjVaDLonDWns0gd4M
# DATA pxO4SBZHhWp913B7QRxxsgt0ht2sLHLOCHmQtCuEcSWdGTUFtkbt3rhwOIwnDOehb5UoeZA5dXEtVP6A5H0l32R7i3gbfNN6TyhC
# DATA CA+rRpFFVteIgg3EfDzPWa/aMfbgxNZBvESxM48oahJ/h7uD3fHuQjhTRUsHFhR8gEh4i5bypRApAhTmQHgEcZrFRyF74Hnhxfk/
# DATA ADGAgPkpviKoJJlnemQgSUCvkhAAiwtLd4Kb+Gdmg/89SXssGjAFq8aDCCIbL/pWlmInSnIvTNFSyBy/BOEyeNS7r1L9bUXtLnpC
# DATA BfHQZUcw9dHfTcE9BpzDwYV2GjNmrUQxBtsH0FBFEUCLCF3MMX4DL05xlVQTe8eg8C+qibauUjAL84Hw2d2FH6IxbjAEPwf4hr4Z
# DATA 0QBNKm/cu4MONsgoVLWyVxuilO3thzLaJA66mLEKMU17MWISgK/QhHHz3xTLBNREYiIHP4/GQ5nVgIJL+HlasSph1V7YHUYx4RuY
# DATA yyaUjpAzewJrR/zSi8/uS85gYxOVJ8EpvWQEEuNnwBaBihzZ/PewFoC26ET3PNt18yrKV3wAxgFXuWevKFhcSI8Z2kKsezJo17b3
# DATA XOVcvfw8XWCu7DMwnINAwqdzJhx1P4VdyhhRwQ3Eled4BHqeOJvk4JTfSys4oRTJEnGfSADEBzAIWvID/6Yt8ufSwPVqAPMkYRji
# DATA YG84OQy2tpdxwdZXVreX3xQbFKfIOQIXQbx7NOxO+z3EzDHY1Wi61+91ANE4QQTilmBjFj34+A0zM09JI/m6uCXpadSGVCdk/o3j
# DATA qixT8kvtcGw07pWaU0nmqvy3hC5C7xuwHYhp+FbIPh+jsPOx1I2hws4n9Jx/Iv0wwVzrHSi9WtCy3iUvAWesKt0IBJlCIpWRKKuC
# DATA j8EktybDViweHHTjAlYok4PVKDnYYhNST0rCqAyGTwuSNirTSadYgV+iFUejwgzehfLeVwHq3b6kUeAjvk/wg7P6P8Fp/RtSbz4/
# DATA /0dUSXx0/ls7C5JnD1RBJKPj2QKXYflKk730tno5MY6nMwJTlsQQcYI65kMoI1Z4SMbDuRGczv4HDR2KTL/HRsWO7IUcRclehpCl
# DATA VD1igD8SNPw1akW+DBNN9/gE+7yAjRcSfsAwZkDXhRByZHUOxY5TGUVHZD/qPYGEnfCTBZR+V+ejMt0/sBTDekJ5KGWt83Dbgj25
# DATA UJ7is/+Fyq7PcXP93BL0QAC05VlTJHTHVLz+RzzcqFFFOdGQZ0UHJUL6yJLPqNXJqGGP2cTGBwQBUgzQz8Wax0EizuD0uT0ZHvU6
# DATA XJc7cKocyxbC5o/81YquuWGnWbNkIBZiWXFK1NxIBrJxFiub9NJDSRPdHjn9dKPQ7IfRJ0k+L5MhycSnhCoISZH4gC7WCeg7R7DG
# DATA axh9R67zCEO833tWCyuTflwOPbOJcMnDuLLfBc5fMCsJn+6FaFgSLD1qH7lZs+AaGy4THTOe2O9P40MnDBDqi48HnYJ8RvRhMCwY
# DATA 0dzDWPnk06RjkDutS4hU7BtdQO6GEmPqXDGPVrB5ceEomhwOuyXGQXAQ+MwU5fSAFV0mM5EbJ0K4kjwU3rv9xh3PbeBnwX8LFoYL
# DATA r7+exWNX17fNNlcFLxBb+R+UscM4+gE3XVtfU4wjQBuBtJUgW7gnzlQO5pipSqoQ0gq7GmpIMYmhZr5KrAN2+sFBIWx0B3FzdxDe
# DATA wm4a3hlyvqI+ZqSGJBjKbVW8o3z0ovFRb0Kh94UTuNPq9IfT7n6/DSb9UY+s3iECBtC8kReCeogT/tC7B50hvcZvqalLeVWmgKB2
# DATA UsIJtxHRESc58jQOxEAjEYXZG6NYJQ8ZNYHkp542km0/QXcUMaLA4vjHmH+o/B1USAUTTszKL3H2z0AcynBLVCS2i/N/IAH+azT0
# DATA 4v7zOzaAfMMHOkGDZaU+e06WTHgkdJDhTLg/2VeG58ktUvwLkvTnZ1+IysBi9ZE2wH2CG56xGKz6md1dJoTIYrtUGoToVn427A0K
# DATA ++HJB6dgP38CXvrkilKyhl9m96ggrCLm3mVeA87mhtSGFFQKJNvJIQj6lHA2FYMVzHZ+xFqMAFAjMeg4NKAhK7d2y81bP9ZXKiZ4
# DATA ZPNkqQSJQ7G02eJLmsqWFo3m6YeCM6B/c8gBEtTa8Bb+vRViLARSveyImSYWZ7sfa3RQe8/VhScel1/nn7TH8/3enk4FPC8uz1ty
# DATA YdpDhqwo8wQpLkpV35IzdQsDQMJb4rVbYTIOxA4jM/IOudoOo2+i5JjU0fm1J46PWHCrhizlFnAxom4stpi3ueWZiZMMJybzrGEG
# DATA yUi3eFojcJoby1Q/YiFg6TpFn4eEdR6VducoKjeIeJsNhXgKUEFc4Gxe4xCt4Dro8vBHOCd+jMzujxaz4zaRWECNTcaXa402PpGp
# DATA 0b7AYlI8EK3Pn+ER9UWwvPKortS9MRq9xWY2ijrigCgmkXQmz6LONia1+bvpEPwbA9CZdNHXsTMh3Ux8GPX78j7pT4Qg2B7RLoYd
# DATA 0TGSu7tAQ7viExqRkzfo4g3z2mtw7bXXuIUGfVByKm4w/w2L85IWboUyiNBOkBo2Hg96EyFrrBqREFuRbUjbebhtnpF3B8v7Qpap
# DATA ccRXeQgiYsQedgGHS3Ntu4P32rBbeJ9F3mQ1hkNyRHt2IJBACEnx4VA89/hRO/6gtiCku92BGv3aDcHoaExvhTd2QUnEG9W9O3cu
# DATA MUC4eHINjxwYY1DEuhKD1u5Dnxo7UJJ4a2Ow0hZyeLc9rt0si/8FC7dLi3erCwtV4FNW17cEYYl98+dRdzXqt4+3o07t9j14ahOU
# DATA 8jEcBmoTscdi+Wtk2WzS6Ebd+8c1bHysBtYZC09ozKWiYnIFxEgsCYpkGaFKz5QzFNABxl8Avgmp9yaHKlZzLCVZw1e1YYRymFpp
# DATA 8ZP1hpYvK+3qGMhCmd6sMJGYoQJV1Bh8xU6buS5GySiQW8oal7wpZVoOnqzJzMrJJy3OPx3joLhvgdJq5A8tcdxR1YAbbsyutqtd
# DATA kdbldsXSd7UrqPFq25Hc0CbTBzbhrjw6tpympapudjWmq/rF6jRIyKjaOIG2K1IYFCXzKbRdMUVof8FOeCoJmmZPWNQ0y790N4i8
# DATA q1ZiXhg3tWmLr7QT+hyFGUzSgLYmF+cKwSomz4opJMPrzpZEXw1+EkUjtFRK/KJAbsV44oac3oNOfwpo5wF4ZuwNJ2Ec9AGNgA8k
# DATA cSWZJb0RTvoyiJSXZdUYTGs1U7And8o0hle0UFDkJW89C+vSfMZOl0kbAQ+TBULpVzaRoGskYZ70Y08+d5ZfwE+JANuMnqDsYt2F
# DATA NvswnrwyC5kXvj3/Bzo+nv93cszAAyYa5+GAKXZmJwUQuaGLKhtWY5rFN81b0JJmDjfyGd7dfvdq2LoTntaWYuRS3tdgff8ZAZZg
# DATA AldWkZFIJl5+0oPjisEPdMpBiUASBf3hQcVx2Q/P/tVwbBEjWhUHKMOvESH5dO7RiNque8663dB0iWGHRXSxWVtfK2mHCvF/NrdD
# DATA xC50pGakUkt3ulz8P9FFcbr/tHUwbY+736EXYLb/3+LS3XtLtv/f4sLtxYVr/7/vyf9vJwLbdnvc6wPgQwyGFsgbyjhEj99+T0ix
# DATA mE2Xt6MS6d97A0o6C5aIMSWYPs5yAdzvDCb9C/j7xYfTSU+9QPEyF/MA5N+AXSQVXOiwQxFeM/zmyO3P7x0nNn/HUe7O3Wyvi2jw
# DATA pHZy8+YwlkkCxP76cKW1/BBd5lcMhe9MP7st8mg09jHwEfuMrJrnH8FpW0dAvJA2NwzHEP/+Fi6KV8S0vhl4+Om+ELqeAk7V2afg
# DATA I4PxBJ+c/yac6cMnxqxlbIcyH4iEIDzsoZnSGORNtN1Y6Fo20i9br+HNytO2YNBysO/eWcgDqElvTkBZPYAWFdMTCngqWVxIwOwb
# DATA jd+hp+rPRjZanS7sg16/7wJJ6lqyzGm2IY1OmVrBJO04qdrpJH1k66fBFIvW149Rhw7k8LUKEBJkoi3cL2HJE9uM15IHRjUyf5vl
# DATA Y4/zWfv+axn7xtHecDhpSXZaEMNWYhVZZyKOR2KRCYlm2BeSTI1VLgnVbxnGWpYAEtB00JvUUhU0iRcRH1arsjTlUb1XQntfWX4Y
# DATA OSmQ68/lXnHUHn+AmnV6iVBfCCwjZM3jDqLlieEuo4PXz4Z7YoGLTgM232j4VLzUH8YxDF+/90EkFZXiLDYZtwdxD7Y9PFi6mkcx
# DATA ii+vdmROAFNXSlOR4UThInR2b9EMMWpShwjtUapCUyEWQJ6Kbo+ysk4O6+hHUZPpPWgEi5TWaneQqje0SzQ1hwAqx6MiCrkRcM5c
# DATA sRe29/qRoWXcHMaT2vw0Hs/v9Qbz46OgvB8kmmFVk6aiQ0So8hQOQIaaztBWoke8saBCSqEuyB6O+lIllniKmhzSWqpgnnNrnqiV
# DATA kDYChSZZq/Tn4a2MgnyrTJwzWAEK5VFXbpClgIKWRdM4DCESwyfO4fzr6WGvc1gjmamCP0pSKjMTh4nXCVkQs0+RNMRbKZYmbspv
# DATA AMJo7+mEE7z/VDyENRRC8cM2M4gLiR2cC7S3enZortFYI5+TSDnNpD8e3qigK18M2wElIpnGkFechtyyUGTUy+3MKNFTno+3/btP
# DATA pGLHp285Gvkz9pESPO1NKT0b4Xh/oljgs294DKUtRA0vXyiLMbIeEUTpPiQu2TMhC2MNiXpqRrc4wtHh2tJR+lPsFomW6iI4brqB
# DATA xTQWyvEj2ZFuL26Pj1rAf8GDgkkVic7eA4u+TZAhq8ViDFDT5tn6vNilzPqXBY+R5ctUciBbgM4NVBhSCK4EywHIcYKDSZTUMaCu
# DATA oh8vqCr6QY8d8A2W0XUhbzvDfp8Blspl3I2xbcTby2XBfojmaogLqRmduIc7DKQVGQnqOa4tdzrTcbuDtotF0JbRwtHZyCWnaha9
# DATA qTPkSjNegIkw3pi1fhKyjaHRxMaKc9+RGK+nh9GAweY5eKzd6xuaS39j7NabJtUMLpFzFaeRvF626BbOXsi/EIv3BYS/fmrT9tnn
# DATA bwbkn4Q+zV9KC2yqCIP8gG/Ii99CEWAmBado9IC0wGjVyigU7fEytyTGDsM1AAh1yqbznWO05UQi877LtBTCGUIcsGuqRVt1gLle
# DATA rW/lAv/iYqhLcYV/NharTYVFJa9VF5ugdgWU/bBJekTzvskyZanMMilYjItZaDpm81mir3Z6e372O3RwBypKWsa/Ulr+YsKNL5wX
# DATA 0+4I6OBDUOkPOx8kzmXgCI8QJgM+QYpfG62VrfryTvAh/dhafW9Lfl/feHvj4cON9yxJhdD7hdg4no4ACkfik+yP4fTiOLYiVr4D
# DATA frK2vmNin2RjoSTxUGQaAP1Ga+3Buqu0/Ul0vDcU4tGabGmhmA3JcqFW+RFajFFhw/fsYylMkzFmoAATp01xsQD/lPgKAKu06j/N
# DATA 0EwnZEENSPbyFobEYGaAxYRKiEEBR/yH4axvpvO/bxEN4fwfMOKGeKVfGxXaZg9zORmGj4vZMzLAbvwmB7NWZXQwbRcYzPtPqFb7
# DATA VaoOzdNBKVGEf242BkpUU24fgCvid2QCyNT/Ly7cvXfntqv/f33hOv7/e/m8+oo6eEMG8tHx5HA4uD1348aNh5y6HTIBEZVIJ7UK
# DATA rBNO9U5p3DHDAcLBQV6D8XB6cIgSoZKacxsGDtsxGATUz6N2hywFAPyCegzYcugm6H0BmWULYoLjyTuCNfavAl5AiJDqO7haTaja
# DATA dOMD8AzL2oCVTcd9UVdlTK2TdXJjS3AbNo451QDiPUYt2uEBsYm9dxjzfI6yk6NBne31LXT1F5KckSNhbuXhGpyYcM77MMGkcpES
# DATA Rji3srG+IwSx+hZgbe1sbTzEx20xBJSp42E/nNuub727tlK3z2AMUocUo9SIc4/X13ZaWxsbO1q28TmLzW0+3oIUHpCINKXM8pNF
# DATA UfPO8oP6NoZIoRaDs7t0h08HqMjBSClKMskwtJT1IuTUnsf8Ajhz9AZiKhm0trcv73QEOQ/EC8W5R8s/bT3ceNC6//4OVmmEzSu1
# DATA LaWQGg8PxFjHnB1nLGdaEBRgKCKafSmInujwGLEqNiF8Mj4M9sDEJtaRGIcRPROXOLuHlEulGB3jMbn9NGAylJHgsMbo/EYUVwOl
# DATA ZqsHGR/xAiuj6MhtJ9iw8qiihwssH4WYzTM+z2oTI50ga2fYhUPUJ7OYy0ZI/YN+KE1hY5R3EMlAaJ5oUQqOiU7qwzm0aNYJRx6O
# DATA mFE3qbl5jHSTzO7zYKu+vW2L3U6HKUeKnFdUKch+OTk3B0NQi2EEKPxT8Jy/ZTHWCGurAUs+gHy+Ppy8DeTgRJMZBZyEOEron0OZ
# DATA NfAvqlOj7jJgfIsWwYkaKQmQ1BEknaFcYgNKXqyTJ70h6uJkBQ0uvanQC+AlwSzEkoowDQ3wIEGosdSGAHAgeTUJggXzofaFgoX3
# DATA VMiXsUIqoDmtgAH5WQFrggha66psVDHZ+4bRi2ZDPgiuT0ftZ4WFEk5F2e2LHplmMVFkhTgLtaXGI2q/VhOl0ou4jHEOwSkNQhR2
# DATA ny0slHefLe7vPnt9X3z54X6TU6bhs0VxBl1aaM7ZneCJgXYXPFdvBY2TsK3nEUsCGH1iIvSg+I1/T5vFRnnpTtWtg7MQLlOWeVHQ
# DATA nC9zH+Y05Hd8Pq1UisvdyL+r6jCcJC+wHePxuYSm1p/q1bteZi9Qh+cZC9U+YagzhelhJb2piult9K90JFtx3aFiZz0p7cWoH3G0
# DATA lR6w0SHCpLP3Jz8S8gDDLk8JulVDbNab5KoJKzdkGwDf8EwWz5us6JqoLnYzx6KOQC4/2KS5SGtRuv57gNVKTF1wbv02ntblZRq3
# DATA Bo5btelN06iHAN1RCrzc4+lRQRXawAKbmWUL5lCYySOKyVSj6JyhGlELFqpelw93rjgTWB9NimB5UT5z3V486rePgzZG1LUhN0Nw
# DATA YyFgsIEbFdf/IJtkDa/ARCpbIaoapKw3jwSByo1kDcYK8jYhWd8KFuWNFTH0wHf60aBA4+rL4IGkuz3BjBrWs5y4jskfD9hYhZvW
# DATA KRp3iL8tLix43iECoMbdxGfmzVrcJsXGtmgsGX2Z0m9IZln1s1Cn0KjfHsWQ4gRnS7xkUWXBqGdfkEN8SBWRPPQUiNDbEty+ioke
# DATA QET4ETRkS1KXUa+8ZG73yS3lVLDzTl+QgiUPGU6WUlksiIUYv0T46A8PmOmzpwPvuZAzFVIVeTJySq6CKS+SOSHzRleuDdDxXiF4
# DATA ieJ0KTmSsV0s/RrLgGa6GRV+v9/1q1ff29pYf/i+1Klaytb6T1ceZipbEwgFShQDPpnMkll1Gat6HoJyofFwSrCiz9yp0pNXIbgi
# DATA GXapLlsJRsnvV9+h4HEP4IB8xkqgm4aKIEak04cUxvtd1w/K4FJatbrf5bj+JF22kLoLdADisxXEeUx0ECgfjkjaKYQNkBEor95k
# DATA vI87ePja++XXjsqvdXdee6f62qPqa9t/E5JrX+XgiPZ4FCOa6JVA5xBImQW/qCrykghVRG04neyX34BoVOh5XAvZzUPKINwm6XmU
# DATA 7BajMTGlRcb6tIkmF1Uub27W11ddUkx1sFLDDRpVamnVdYBPGf+QIajJNiRxxZVyGvJoKc8OulnMW7I4gUOYJCDuwZEpm8IMJkZ5
# DATA 5yS6VYKVyWWROsQ4OKmckBng9ztSvEDglsVnmV9lD40pztIISaWJ0Tt0d9MWnyvi7NY5HDQqj9eX3xXDsHz/YT1MZcGyLcmpmWX6
# DATA 2lo1V4Gke/17HTHt8zkajiWsCAY92bN8JHgAQyCh3yBgZtBzHr9Bxwmlst1a296qPyjIQiTWRmoUS45R1CeA6aDTpoOGWT5DfViK
# DATA LdsoR62Po+gDKdAk3i/b7ztdBPVUTZYDp42C/bSHRlMNONk9pmBgfFFhOMh+myVBe8S/YEyeoNNbYQ95dmOJDizqiUYVHhsLqa3L
# DATA j4AATA+B6zeXw+Bh6aw+ozXRoMsnGRhkyDZbGIdl+ACjBkSDoHmTQemDn9Tfx1sheZ7rcd6LDnqDQUpB9+sP1tZzFwXoBdQm2PIR
# DATA 0EOXDso3vEmeFkIu+JG+K6859MoDFTa26qvLKzv11cBoQxP3YPFEg8sFbKciqy/E8UfwqFhjWllrnu9KQKjkOdYyaNHptUF5TOTx
# DATA +6IKAHV8MnMv14ITWSNl7iwpzsh5WeVPT6o9FnMoC6HBU+UleegHrTJUhbkT5c3KQX+4VwhvSqVGo3rvDuiL8CH1lLfmWEgoibdv
# DATA L2noMKoSxE+uPEObgCAutioB30mwOsPMiu/QkccQ43Fb9/A7Y7zBjYTMGlhEw3i9WSxe+UEZxkLvQYY03ouyhsS7IfkSJl9qe3qZ
# DATA LSpt10ndrzK2IcbnmPQG02jOE+hipLBO5/852ad5OiK0VKTNCjBnOBcJbve3u/HNwlvV6BkYx3bjW8W3CgwJ02oa6DHNm0XxYA0e
# DATA rtws/sDOWg3GmsqjYtWv89GclbjPh0AnTwWpf4h85UOW8j7UgZEfAsbSWx9Exx/ClglKMohZ/jBu9ycfdmOEDoDONBabWPNayijL
# DATA JUYPLzUNjzdM0b17YzcMi95XRcNBIYIlFIO/rAV3qqkBSg5PpXfcNZUQJBMLhopBFJEhaDMKJ9R+RH/Cb3CLubuHLxAbwA3Iafop
# DATA YkbWxNWSRHqhE72xFmm/gT/Kp57qKhmbUFPGoPA2LlX4hbd6R8VCezo5FEv856hKFITSqNaaRFx7ggCi8YdiInudItDY7jZg0ozD
# DATA 3UWjbHNTdWsIuQ5RWOOG4Flv7e5ZxCmub9dXtuo7H24ub2+/t7G1+iGme/mQt83WW2Lf/FA8sFpf31lbfvjh8uYaXVt+vPPOxtba
# DATA 3yxDWqSiWyhXpjpTbPzt7nh30LwVhhfrwGyhorEb7243b74lap0lynz4g2JYShUOspqxuxcd/5XRSRMCKu33XmjTQFb5BYDlEa83
# DATA +a8o41al3LxZnZ+HoYvnf1xt3qrSt+atHyfG8MfZrX+2uLfbaCyU32rebATlefHvj8v/l7QWJd6TkF6dw/a43YEAawTmUb/EesIn
# DATA QUFqXoT4iEkIcptgUvptXEy3lwLycbRuvFILFpdezxJZlUC3ysfFgHN2xhT13Y4nhOReCXYOI6WwtVR3pKkEzxHCake3igrA8LE8
# DATA aGup5clPHIXlV8rcOyHdMLwBkCOysXBJfj/lw20fEHsnLeWI0mI/lYK2wG+RETw4mk7A+zh4iK8gBn0J2jkQ7GiCDQbvCXISED/b
# DATA EwKeDybtA8P0PhrGPT4q62hPEnm26o/Wl1cg5dRWfXNje21nY+t9ygs8mRy1B/MK9aasmuvaz1Kx0QSdzzu/gTZVc/IZxbfqD+vL
# DATA 23UV7SnNeuy0UtCKp1AmYhI7XeVASCXTPXCpncca5090xafz0jNonubiLeXW0ULXjdqJ66V/ajjBE05ZXDsJlzuwD4FaBBw4ICAF
# DATA 8FGfDLpc/S2UaEuQuV2UW15hA2EVBPJyB66Fnhjd8LGgwvLyAefF1lNgniPCU3rTcPxk752CcvIwUmaAEDaO4tFwEEeJEyhfJ5lo
# DATA 6e499iSBI6aaa9j+xONgFddPXGoCceRtNBMo2CQqYxtWuXUB9fIyFCOWAvYRi2FUj/YBKrU0JRecWsUTvPWzr4hD5k92u4Kny3+A
# DATA T7YPnGjNsV1nd9zeB1tLL8byMLVm4qGR2NFlamrryct0nPM6QF/AC90K++JrzJDkkyTeVFNmwhSI/KNiDYrYcvFv8S0xPGbJMzrx
# DATA bn1rW0gNSvk2xnP3ZCpYd+GoPQJEVS5Pgp5DJi+NkjQ4LsBLQKeLd16/88bte3deJ0sGXBU7ERZ5mbbw2FGTbgWFhVJRrIPCnaCM
# DATA q4PK1WGzljtNNdNi4z92eX26URM+TgEUZo0fBwjjcgbs3LvWKkZcaYmqm2sYtncgESFTFcv/xuq1EPn9RJN/8Zp18YBjGTys7Elx
# DATA IUoFpTTy88eP11b5VRQv8GvOlfXXj+vbO+ntisWlkemG0pIR80di15G/OMmtggKuzvB+YwcIjxPYnIG7LX7bJjLR5yzdU36F+OP1
# DATA 7eW3663N5Z13QqtF+eya8uGEVTPp1afHTFGSHiwDmpWuofbYRcPSz6cDYhlEoooqoZrKtWQaFanvjYWmo/SjYFE0y5npwdUbReLr
# DATA y5ubLTpKoVjtw/gCT+daQD1h+CxTn6QUNVbfjBAK0EPYKte/1bXW4AixDwifJ/funEpNA2sYkl2SigCEyaU8QAaALLMRehr0rreX
# DATA Mono0dr29tr6AzkAvCuDlgIwX4/ancogesrFKfjfUsBetyXpfl2JD9tC8kBprNs7ANGv6PEdS6f7khDfSelapepPHRRvWRDQVMFc
# DATA uMVEHgOeIUPqi00EQXYxVsjgDQk4CO6BGKqtZw6cVxB1jB3ZBSdhTMBC+GTYnx5F4AjcsFwElXdkA18nVRR+g+RNVGJv36tcKRhL
# DATA AJ9k5kx5nOCClJEQNBFdvxIO2MBi8pauFChJN27ZWLmRV8OikEqWmsWmoelRy1DM3vEIDl7hXm9gQjwSIBwzm6IGfKwmq2T36hbE
# DATA CYj7wKpO53zeC6aXAWwVDdmQpi9606J3rqr1aOPx+g5U/PbDtZUdTzI0Lt4x3OHsSb2XrNVH6fbWIhGBjQrkkKDe3fSSVvkp0hKo
# DATA p7wIK4h9+qokl4JPO7oIilnpdRGOgJ0sq2jOvWjeJ546ThguCwlC1MTyz9Mk4CsA7kbdFm+kuDF0p0ejuCDt0cVUVAsO2C7MwHwF
# DATA JYE44gNhQ67ioED8BfUG0q1Tolu4WLgOIEUS8DbugWLCxLhVATAc/BKU76Pp3egaRVf4+oWOIBQRiy+ZowO3UMeRaBSAd0DVw0GZ
# DATA PRN2B3wNYWltON78WBc+0tWRF/MBB2yUOPjcndpE6kiNLZCEyigRfoQhgmS/rjA0wnJ5MHwqvnBrLlzSmEYqtQR5KECAFCHBgk5+
# DATA cswCoyG5GBogAMAFzLM+cKxjlfdU8ELc1N6UdAcxne1uMAHsGNpWo7bYsnG4lQ4oVcRUiQfSN86MNASWqCll05cSMCW2JtXlYVQ6
# DATA LkNLjybYa6ZgJq/xiIt9IDLlxixxjRt2eyn4Uc0WgGrBnYUf3lOY5YfapsC6UcIx3h0jxA7qg8A9P2wW/4zkJpmyISkjKR9N1EhV
# DATA VUx2q9UTK7bVEk3o75Nt2YxYFhcr6WSnHtFHHP2Gec5R1aHIhXUlHeGNc4RZprvvGYW1n0Tc7oRqwhqWrPL4XSc+QYesk760m2wz
# DATA GrRrbqtdizvnk3e83XsytIuhZ0EIAC9tinBiw3+g7Ob0lGCtsjV++AmL8NY3dlpr6+Ig/hC8wXTVUk1EJTdC/u2B6Ug8oYcFHLqY
# DATA YKSaEtwAzPPw7HgxhTsHzvS+jFPygIkDS5ST8AHIjBG7Ak8naR8I5LRI/a0bsiWGJMwAJU7qN0YcDJSiiAvVYW/pDqQfgcfzuW75
# DATA 1R3uoKautkIIVWH/cGrcMBf/4PNQfNcT4DQsexaYji03RLVIDV9ETdfoy5Jc6hrI04mcrfQxcYRRbNHyu4aEOORYAEU4jkyukwd8
# DATA ACwu39xA0Q0hrmNIl3+GeJZEmXYcEIY5ijGbRngAkwGPdMAz4o+Csn7XDCRYAMXj60sLKXEq8A7HvWGNNRk/yb4YNUGhO/Wtrceb
# DATA OxZnUk3GnolSCHZcSFBV1Q5ACjcTC5iEJ7piJjXg7qpzB9rDDkA1EzoA47MDJP1NUwFTlnFxxMEpNOenxnaVDK9mJto5bA+S3BN1
# DATA xkgAiOxBJgRQGLc7hInj5TDyJupMDcaZFsyVJddtroKDwP3H2+8n/D+PfYFU5D2c7GYFEC8PhfjW+3lkrkDqd9E3Gb5SVvFPmktn
# DATA ekcMV2fy6SQfZXPRt8jZkKaDOLOiJbXJXXRn06GqKrhYni8kypJx5BAy+8G43Y1y7O3pHB4ZjpdTia6hEsIcf+qokCiGT1vdXoy4
# DATA ZRbUUqIjEEIo24nsAiok0jpqD0RxXbJ5IbHO7Mfm8oN669Hagy10McHurG1ZPCF1DcDPlBVAt75T+mdv8tw75+zFY6gDfTHcKfE5
# DATA yb23lrH3el/WLBM3bvUz3avrwiKHwyBk/bM7dokNyy7A2bV+lLFrXWj+8+8YypHNlb9oo4CAOgqz1/NQNVmPMblVLWxrfZ0eFTMW
# DATA 0RgTV+9mr0lPxLaTXyOVYlNUKYTFmIlUyDq1MsK8ARigAWBoQnMcWFK2Xwsp3lMghlq1RQWqG4y+9Kj9DJRgQAPwgKuew5fug/IH
# DATA lXKp9TFIHewqWuwrsXQKmbKiMdcPF3rdUDJacQlEB7WfWNoly9HDR2yFS2JVWYQ3QzATx8WtnZaKIGJ5qZYMdZrzu3uqnSWnqO55
# DATA cByW+eRTbp7cvne6yw/6orouQMIpS9zqsBNoIoOhAKDWFhZgki1Z4ZICwpWfCC/Emi+9iTmbcrE644CZ3MbynB3J6J8AMQD9CDO9
# DATA NBHUugzugY5aSsa0FXJSadEtsNUZRxz9hBLJbGZJ0XmIhKID/oz1Arlt2A0x34JIUrfdLmApfhbQUMegJqM6id9Fj0CSGmGIi0au
# DATA 3Zo5fHrnUnDfxhQaokbRf+y7YtFVjb6WX+UY6LY0fXLIlUi8LyX5Xvk54qXEN9/mocSwl+HJ5BjliXBVaeMJsLWx8nBN9y2ZfpV2
# DATA XKmqRFwb8AkNmxmzif4QXDDNZVq5uCZN5YL63vTvhI5sdJOSvvhlgmNwKIAB6vYGNePN1fq7648fPsQ7IBfI9Uf5ptRPnwjx+uLC
# DATA gl8Gz1jWKxuPNh/Wd3Dnt5d2PnrQ0DJSntCZ0i8YR3U5Cae3bzJBPzlxgDzBBMweIhkuL75LEeRSghWu943NOq93r8DBnMkA9Wh6
# DATA 8IByrDHL2jJN6DMz1ep+7B/PQSsFZAR1g/cW3MQ1mA+gRdpN7iep6+31kwReT+jcWZyyC7GHpo1JDWszjL29mNHR7cMKNKGpV9Ld
# DATA opExCcF5vEo3qDFJcIDP0xViUECnAg3Q04/aooUAZ7Y3Hj6NITkxay0AegYoYBL1jyt+bpmmDkk98KffzGVlSRfcLPLwWGLEcBlT
# DATA X810I7FWEcPWs3dKDi0yaPPlsqkZhFrMrhO7jFZEe3dK5nGajscceQjvaLPgBUNEi2nFenXJN29yzsuw/UR0Ht0cquoldi1n5xrV
# DATA JO12ww8mD7IK10w85IKwGTIWDcqpafbryHMPJJtyQ+XIwPwwQW1kZ8ZEjq1WoTcYRL6gXLyOcaIMd0Cu0tLR2rXhMg4oApaXkiDk
# DATA FmCOC5IDA3rLI7d4RXcXYVu308HZFrUVEFMKxoaEC+P++v1iplbMK7DLPGRQsRC11jZStEz2+GXubtYwW1TnaVTydMNz+Qx9BrCs
# DATA UnCz5Q9w1VVduMVc/0M8X1obmtLSS1+H5Nmb7rTQlb9knMR1LAU6mpRSj+aX1zqnqF1msVe/IXuWLtfSULyUPvOSlvasBqY2bha6
# DATA 4KU6oBybaNbBnUfOtsuw81UF7hPr9ffqW05FrwYbg0hh6qKg8bOh6Gi7D/w4nu7v9zo9dOyCuD4ZowghWqB1gFFpiwPcYS9GUJtE
# DATA KLoJ1GVyPEZXUHiUEmahmp+HMbFbMF0NcIEyUC6L1TJe4dKbqSHgL4/slY3wlfPMkFJuhtJdeb7SgcmnSJeur1rb7vqzMuvx9+lS
# DATA ivhUSeT7Ub+nqboTKnm/A0wpVQ0/U2f//ajmTa38n4sKPpeMe5UK+RnOSxBwbj10ITV8JgFflfLd0LtfRuPu6q3TdvSX9jvLhU2e
# DATA obPuDfaHPs08h5VmwYXrSCRCAMpdRnx4QT033DdNCD7t+gySK16J4hxbwdrz2SR8xYrzlt9Gb6g1icoOqjnVcahp0ip2HrKoS8yX
# DATA 1erYGntXQjcwIP2aMdL+/Zui1Nys0QaIwMbGDsfjWFxUP8GC2F9t3Lf2SROHAIOYW2vrb2+03hYLnMsDyi6mxpN4Cqiv72y9b5aA
# DATA hO04cDnTRHs6TJLO4TB3ofO/vT7tHAwG8emem7kizv5NJ+6h3D6fnv8K83J9BD8tD4aUc5FMCVjLgJnIpXgm5bYQAKB9ZRmW7ujK
# DATA VeFNjCisQVRhnpCfmRprpGVWV+N33177wzRVtQYZ0KZEpJ+Up9EzvathAhrEC9QC8SMhKXdoet1fOJjnSNG6f+NdmZhGT9OJ+npa
# DATA 5cQ2J7LAUxXiIV7he/4FfLo7uKFCANLb4csqbWxMiQ4FP9JHIW+9xQu5+siFCQekrfry6vvhRZpyoWPZJY5nloM9U4GaHM0qX6np
# DATA 2buko5MJ0uCpHdlUIsoGhAJ1Z9bJ6NLVvxrcJ60y1EcpdhEX/6h9DMctzLjUDgYR4MaPKEuMzrNUmZupnVX0zANa89OVVNHIpyQZ
# DATA KGEXi0tng98Rd/5nzYytHGuQVa4KuTohz9znZ1+f/zqgnVS2mtLB5OO7+gSz1xaSVcnYugwrpgR49HNj0zj4fbHlVHp2lyssIf+0
# DATA X4igGZuj9Wht+9Hyzso74cvMMidWgkn+17PfJbOlfoGZUiGd3i8phWA4Y1JnHtfymDxniXqO2TVbyPMXnarzoXo92U6STj/ZqYiK
# DATA M4t3s+c4+R+MNDquw+bsdDrZ/gV+y4CdaARC4swcRd5Wn6aIy5cw7GRqo75TI/iriJLGRw/CkIEgwgA17N1g75hiTEfD3mBSCTbF
# DATA IEAgcbCJipb5QTSBQ7anVFY2QHTqsITnG1FH0BmOIK+ZUnR2e+2DwTCe9DqgwpwMaX/pyLTolzLZp9jjWyaEfX41qLEcZpq+Ls2L
# DATA EuRPvs1cM+Fw6E0pV3h9Ck/7JpWxyaRlc1dJzwlaRsU1TQoG4G+/v71Tf9TaXF75CWRMkZ5N4iC4+XgnzOqpN2+qsQZWcOfZtJfB
# DATA oEsE4BjpX7+bVROO/6yMrcY2JRO28qnXq7C6lHqPB84NeHMSoV/OPySXBAXHKal4P+rFYhAObPCfhEop9WmVA2bQe7aN+IsFM8dl
# DATA ZeeQUiIePOo9WxuUrASYFXwJeRW9KtMDIDBAa4KvxqZyBrSBYO3hFee6uIjdYEDR4KWg3e3yeo+nI9EqjARRLxY97wB6C59OC3cT
# DATA NklP2Qo+SrS9gDH33BYaEs4fWvCnFS2aeQeIHR6JMkUxrOpMmFetRUiIBKP+sYwlE0ughBhizlt7w+6xjauBD6kTp8ceEQ26LYkr
# DATA WICn0h4iMMVCuEIQmmUAxJAZMSWgokdJ6SnAglgsIcQioi2Eeat+GA0OJlLiBmMW9Nv1N8XX9duxr/dP0TBNIgaWYQ35IU5eGv2Z
# DATA gfHZRGXCAWjxjHAb8iDP+0zRCCsAoml7HLUYLQBbw71lfAQTlJggEsQ/9xGQGE8+WEMx3bKL+x5S3p2F2yBgSfNW+PbG1v211dX6
# DATA eniaQ8UrTxcyGyn4aD6o75C3Ld4hNTPkiyU5Isy2h+uGLQGmGY0b+8L5Q2Rz1E/pCGIQfArhPCi5KbR/PtXPNqs1SosNRZMV1imz
# DATA ebUtPYhSGyrRGVPaQ282JbzTfDYuOOEnwulw6buLIEsfU6we0c/p28Llh5EIjqN5L94aCiV/ydotd2SKgr0U7Xsij3O2bHNj+2Wb
# DATA 1keOrCjMYEItSOCY5NyNZiaJcXmELa3CPC3etjNuD+L9aFyuw+ZGsYKsfuO3BWVUerFgjr2JVs0tBD+CU0tBP4MqSxsk98qImXE+
# DATA DQREmj3cdxD202lLMdMdwxBhoWSJCIfjM2G80FfABQLxTjAunnHJtqInPVQvnH7fS9ZHmNjSlyROXHzz7Q7FU/7XpMqlu/f+CxEl
# DATA zJgHw0GHhn0XtKk5Ncf/Q4Masi1NEqOtWCF5SbermZ/sly61N6QSOYmF1+T9n4G8bTXu90TYJk0nbDNXQcfpMrV1OLhjHQ7AdPf2
# DATA xuP1Vfdw8J2qRa0G/ZA8eJQCCJaT6VtK+p47Yp/KUiPpPl1Cl+TOozEW3WFLyIMAD2edMc37wBP8D5BaRTrm0DQlvebhKYUIaLyi
# DATA oPqQhI3rfixA52WftdO9jz8Ls8OWGVNwe2PlJ3WTys3yLI9R9LgxlU8TqYAiF52SVMMQ5jo+VPUWK4Gu75mOCayowj+t/SEmC8IE
# DATA qz3wh+fkmkBHrRZIMa1WKLMej2N05BDrD79XlscHU4Ax3MQ7KtMWWEhbQgbqtFpF403IT9Zq8ysF7eKIzpubqAFnoGH8Jc5nw9Fk
# DATA XrlsSsuNtzBzp+0cDgHZuEYgxygeaqdJB9kAYdJl0KkYirJEwsRnZWhJM7MbMg4y8yFSnhffTLvfb+9F/Yz7aGbLrgK8QdMLQLVp
# DATA xn1G7814gnEpuREczMrP4h94WuqfIFQVN9No2mMb64KLLrmNbr71Z3AW35pSvhtyK6G1rWCrIVcI0IpOqiAqqtihsDoOaC7NvIFv
# DATA kXkDv4oB4284O/wdZ4K/46hLdHR/vURBJs4kAO+7VXHwE37nkeZfPKrZlSSo04J0syFc3apzVcArQheL2Jq6rGIFHVblsGUXZq6x
# DATA jBI1/gRexJ+9rp4bHyo96aXdoopzf3H9uf5cf64/15/rz/Xn+nP9uf5cf64/15/rz/Xn+nP9uf5cf64/15/rz/Xn+nP9uf5cf64/
# DATA 15/rz/Xn+nP9uf5cf64/15/rz/Xn+nP9uf7Iz/8GoRC6PQB4DwA=
# END_REMNACUST_HELPERS_V1
REMNACUST_INSTALLER_PAYLOAD_V1
if [[ $EUID == 0 ]]; then
    bash "$directory/installer.sh" "$@"
else
    sudo bash "$directory/installer.sh" "$@"
fi
