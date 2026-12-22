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
HELPER_BUNDLE_SHA256='0e9b8d05e9208a519a59c6345b8b1ff683c81f7223ffe9a47888ad7124a51436'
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
# DATA H4sIAAAAAAAC/+y9a3MjyXUgqs/1K2oohQHMgGi8QbJFjTls9gytbrJNsmc05tDYQlWBLDWAglEA2VSbEX7s3nsjvHH9C/Y+4v4B
# DATA 22tda722/Be6/9GeV76qCiRnZI1j12pbQwCVlXny5MnzzpMvDvcPjk4PfvDb/NeEf/1ul/7CP/dvq9lutfvqN/m9P+h1f+A3f/A9
# DATA /Ftly2ABQ/7g3+e/z49e+3vPnx+cHPufHxwdnOy98F+9/uzF4b7/ginD+zJeZEk68zt1f9v/g2C2Cha3frvZ7nnefjq/XSSXV0u/
# DATA ul+j3/yTeDoLboLr2P/x1XI5z3aePLlMllerUSNMp08W6ulPvIPreHGbzmI/yfx5vJgmy2Uc+cvUD6FTP5hFfpRky0UyWi1jH9qO
# DATA gmUyxYdJnHnp2F9ewYuTJIxnWexHabiaxrNl3YfmfngVzC6T2aWfLLH3Wbr0g8kkvYmjhuf58u/VIg6mo0nseWdXsU9oGI/jRep/
# DATA Hs/iRTDxX61G0L3/QoaAjgJ/vIjjOkE4icdLPfw4XXhZOl7eBIuYQE+XV/HCf5PMoswHWG/SxZus7mfzOEzGSQjA3PpRnCWXM54y
# DATA dLJaxF6YpoAJmCdg+waQBnOMYbDpdDVLlrd+MuMfAhgROp3FS+zXz+IFoMdX4zd4QgJahrD50zRb+iUAzhdBuER4GEIfnyq4PIBr
# DATA GbyB5jfBrX+brhY0+yidIsTZleqJkB0TZNRJw/c/uwWoZ8tFkC3rHr5YjlIeL5kt41nEeLgE2grge5wfzyuMBzhEqkDKJBQHMJn0
# DATA chFMNzehoykCjjhFEgCiCxJohd2ZZUK8YCfJMvNXgMMMEPfVVQyYj3GhgjfYK76iEVfHR/jqIgZCWSCBwVACZB3JzJsvYGqAgeMH
# DATA Jm0vvoF1eRUscebeFe4fxKiFcWs38CYowOdXBT+LSyZJ6GHqJ2PsEugpu6rV9RAwhzBOrvHl1SLELiMgqgUQ18y/jJe0c+hF7wYW
# DATA BL5ar2Iba9X18PA6INIH2EKGDjuZAZ3eeASnLBBsBIRTd/dmlt7ofqMU+8ywZ8Avrsmz+Dqe4L7I+BUc4j6aglGWcbhkCiLmlHm8
# DATA mW6AbJcxsCS/2qr5QQaLvqS9zCwsnTnTYSir7RrMBJbbQwiJ5yiGcHOVhFf+JSAxI/An8SWAQ6wsI4YpvKxuLZ0HfT6hDRkl41tn
# DATA PJjqHuxl2DgRMtgRTG8MCAQ0RkBuswjJDemVaLWiKSNhtHjJFCZ+HSMTzICkItxY0H4ZL2YBM1C9VXBUWYs6rjJ8v/UUPdwkQJtz
# DATA 4I0RjgT8FCCaAtlfB8kkAHZJ+4a5R2StTOolszBdzFNgX7gBXgazW7tBgVbxf1dxsIDND9sA0OLF0MFqEVzC1xGjZhFnq8kSJ25x
# DATA Ruj8C2DlMKF6jiOavQ2QR7ieLovM6ryA3C0g6dYfw6x4nXCOo3S1bGhxsEYOsKxCHL+hJeG1TGBAwTFNZhIvCXDCNXcQhLAtMtwU
# DATA 2EaxbSRNGNbHCQFkkzjIWHJlnr01l6nVVeNbyCzNaRzhA+vFMoeIhxCZrYCaEZOEpthMywaDqSEz5OAJYFpKwfIcIsv9k1UCeKZn
# DATA vHRINsimc2ILIEHCTSLFTCx2NHYBUfhdrGYzwe1CYcajbcGvAJPgzgGWM2wDJAuULMuwYulZXLc6rIsXSDPAEa9XgjTP3dVlsxfX
# DATA VJDAwHv3AY+7fOankwimLiIa9AlYE5QF0P7+9UTKopGzK94l3BwEU5A5MgXgSqdzbOdnyRSWauFfpsEkI4wAVSQZzBQgg7eBYRhI
# DATA SFXSiJY5KJhevWD1Sr5fBZnHBIsbGNn8+heFWaq9A6/RiLiKKxD+KKqMNifkDUwoTFASwEsZi37gjcmS2BhyIWSu0IPFX9XuY6yH
# DATA rEmNU9T9sNODk5en/t7RM3//+OjZ4dnh8dGp5zUb/jPgtDPuGJptnFlcfoOFPS2xml1Hze/BDYi9aR15A9hxBuI+DgB+LXY2JwmI
# DATA /0lwI+ItmM9pf+ZUSE+pkLhLYbGzeJogOlYhbqxpkL0R0GNQbIm125AjM9YjEhenLSj4jngNiDl6CnLfPwhgKGnC6m8UwZam1c78
# DATA DRB5G9BqQ16Isw1C/QauGqgAIIY2iMWOUBJFCezwFcwflYR0cRnMkl8ECuFnqb/BAhG6YMgYScoYGC9A0KG6FgVzUuXxyxxkh1oI
# DATA fMdDeQcMPbsiHkEMiEWHEvBGNNcFu4BxliDCzJEvzLz4LWjF9B4zEEsOEXCACtmxgQBubfANgckD2TZJkMHjKwg8f9oYBSycNmhg
# DATA uxVpABshSPEFtMBfNgQRcSLggmib6RFloa3OqW9PFBl5LAgGJjsPLkE4F3EcEYGQwsVmB4goFgsinDwbczfpahKx0opaTwRsPlwC
# DATA yQIUSntJ4OskUdoCLMwYV4J0EyE1pHLYn9jCrA9sgrofvw1jWOT4bRyulmLD4a72kKGBBoXkI+oTi19Qua8DVopxvV7JPJEIQCWZ
# DATA rIAtak7hOZyiSpNNjQy22QboykrCa9VHRA3zftYPUXCi7gCqCxg8pJXTUqFddQ0sBWVlBnbDZCLrABi6jvOEjvsTdzrSztyaAHGE
# DATA eIaDS8cekj32qgyHdKFVeTYLUPmKxa4i804ZkwGpjtDnIl1dXgH/1xgVkczrDTLAB9Ntlo1jkdisxIohzfADXliS6VGuY+6efhgH
# DATA IMMB1/NJcAusYm+Ok1okuEwvSEs+SsHsBJah1If47RKJg+ZLVoMsXMDjzZCfEL6ho2kyg29AYtcJSWdvHAdLbT6haq9Hht0dWGMb
# DATA UpvR+FrF95awQCzYBUfBUtQLmjbI1wUaprckdxTH8atCrEIX9iTkhUTsPVFxImWBKbaaEYtknFIf1K9hx0qQMKRXYCihHEpA1PKy
# DATA +MoRYtj24RjtPmsdQI5mZBUEMGxGPJMmiSpbQNIF1nlOzNjIl8CD3bqqs1nNGIeFQXOSmQv1NI3jZcbjhwt4umAFp9XwT1mN2wdN
# DATA SKT5hqXZbbDx7bAhFvhoVwNng8dTh7eTE4O3o71JaRskSxRDx6Ofx8S1sXuzq2bpbFPUMtVpYDHb02WADCvyDxW6zMsWCnkfMhNO
# DATA 6BnYhEmYBBMvUz1EqESwVhbglkwvQcah+iwNMn+URrCP0qLdogfKlJbOOEDs43YPV6jAick2RSRMwPpegamEOmssBmBGthvsC7J+
# DATA gmkK7SwLDCdN/FTYiupCrc/pbYbr+yIZLQJkZBssDYUTG6VB9qYWGSJLPS1LqRWSECh96SQWiq8GNUSdvB0pFMxgUYAfyNoAdwvf
# DATA BJfM2F8GPwcU7AOTSmfatcd6pPAiowLAANTcs5rT3h7VWHkHKp+xXsXsVJkBGmDxtwEiC+PilgcyA32aRVjgF8mGlouBAw1CtxU5
# DATA lBWEiDIgSH4YkwfxANS8523koNgQosGtlsKgbwEuIVTYGNgUNTNgOIDMUL3kVd+A+R9PkLHPImAeGa0xowZUUZByCgfKOhRjDVeA
# DATA G3vVBMngtoZSmCfIDNulCrDJsjprIjh8MokXTIds34GealyE3A72kNmyvNeAASzNe9gnbm6hz/0UWEM2T9kTwgzGYSSJ2yORlKBo
# DATA MvHyxuUsjpXTkVT3ZYwYhs06mQjpjBlKM1NizjUCi8xaazByaKW2W4cnyuRO2AQOOV+Sp4R8o+kEmqVo02lNwfFsLEEti5nM1Y5T
# DATA 3VYyL79ZCaU8kcnmfLWYY8/LNGWFWx6gTWvcOOgMVR45RbnKdWIpmYBVoAhEJpvcLsi4Jz3zsrspGVqY1XMkz7cBboq6X7aOnhb4
# DATA lvqgjTJ/nExIj8rSEOV4xJtVVpMfirtT0M7+xTi/tdhrHYHwErRxmOF2FkzZL+JNktkb5NmrkUaN0gW07r/Wiy9Oj7qnhOgIffbL
# DATA ZIq6RxQsA+UlEcOUTFgmhTFYqGApLW/ieMZI9mwYLI89YDdz0MvbowyrROMOBWk1X3lSF5mHXtdFrDaBH6yWKQAs02PLqziyM5zH
# DATA w90HibtN8xxPOzGzYKpn1W74nwUZcKRX2vhAY3EPrD/26vqXFCuIStQlIkb1WKls6EdAGVPw+L5SvlBEM4UkYAbXKZsnSnNjeloi
# DATA +XmWHwKbT+Ol8quo8eO3aN8kqKUGoCmgA4P80avZJJkm2IfrJ1Y8pWjdiQkK5gno6rweyv+FNpGxFcksle/kP7XAIdnHnl7piX1Z
# DATA M/IzkkBBQQcfsmWyBJuANW/TeX5+IKZn6Q2YwJfs/F54sibo5w0SDgRoRzHui+tgwlI5Mygd3brWHyzv12BSokqMtk2d0CJaPxuv
# DATA DlCZiSGACYvhF1aktd1qO4xA3E1QIwpkJVTojiC8QT+ThInQjwAkQ2EcBY0o6LnBxUeTaQrLUiQY5r4YorwKrsVPOWVjzdVdwXqY
# DATA rDJYhgnbFQAX8XHlD6XoC3I64IfJhPkttjP+T2TG4hiy6FSFadADeEu48BT9Z3mDAbejNunItYLcapGwTiZygTHsiflHDEuvG1EG
# DATA SZurlXaKO0DmFs2TqfrTVYZCDlfGxgRsCFqgUXwVTMZ12d30E/saEnTTsjcQQanTNqa50dQBEVfJiFwYgHbaMMqQZy8Yh8486lFP
# DATA I47MxIFyMvFHJ+ST5/W6SuYseODNBsa+FdbEpQG9M7mHySJcTVHvR43eCW8jhaCGLj7P2KFQYi4wb/RW+v4pKYjiJHWj2E/R00Ii
# DATA pNX0kLAoqgAIx8BbFixuAbxOAzkIRsLw/dccNGLj+4S36nNEzR7Ip819Avga1Ufo8wVtxKPUWTYUnUAcI5TLoNlGWsyjhjQex+wB
# DATA gOGuZukkvUTxARZkQCEGgx/L7QPb3R+vJiC9J0QxMNlL2RfSHg0fULpaLSV0vjp8dWwxjOUC7H7oMwLjlcM97ab/DFAwHcHrre3t
# DATA Pu4mT/m/ycWqiEMRaYzuIEZR6CABhkQpruagg8O8sYgbuByyzlHWANGAU5VoICwXWQ9A9KMEJEd+EAdjvhrNd90iHJqxX0Vrj9HO
# DATA bBSU1EWYEKkIIy4RikS8KJtRbQU9NL81WQCyUy8LJ0EypZlQgH4pgorEl2/SFADBjrPdNqnIBmQNHH6OZ8hVyWAEVo6qtq3Qki5S
# DATA 521O3DRZMI3Bbq0IMmVmGpuFJfPKsQlr1234Zr9+qZJJ9tlhZqSOrGwu20RNSiRyJXMUGBYoOn6acDQNEQfbJFlNy1nzLJuDWZ+u
# DATA sgnluniWmwp+kRgP0nSMXnhJibnXmfXUexPHc1wt9F7jZuXfmbFopc9Vk1Dhmd166CVRCsm1jrhEYqdjMGmhlG5hPAMTqGAyiu4B
# DATA QPAXjMBCDTn6BuhRPrWnBMYlbRww1Ez8YI2PC1qlylPt+rn1MnIKBA5CCRlIUbNUPqP4MUi1lwRVB09tAeyHAv+w++bzFJndwrgB
# DATA JcmAw0uo2o5j1H97Npm9VJqc6MCSR1VCb7b3vqCUim6Rd3tpqzoRrdB5SbwryuVl06tiDLGnFQK1qN0yWpWgVSyBl7HkZxjBteN5
# DATA QY2UVPbnoVgPAVG3luuwlBQJzYIkLxGPDdABu38wtHiNuScRZhR43ug7jUEZYCZMWWYq8B6wJTFTPrcV3HgDpQKLlUeeIIE+k2wF
# DATA 8wCNHIVUXKyNNVtjAyYW1ljPxDkprZSYP7C1hbZoLX9aMVonMT70BUIbn2P0MBrQfJplcaaCsoGJalkv34AMZm83Bsp5Y9ftXZYT
# DATA 3ZoHeIAoQhkwWyKmuuIHBKktDMS4knwrsiXrsCyXwSKaYAQdtWX0bl/hdkCHOTkC4yhveHAEfpbm7Ccbb8rKNArZTXDL3kPLqwJq
# DATA PpgkCRIXy1erQ0mZoiysLAZgmSsLi4/YKRXV/ENL2F0F2T3BEMAM8RzWeTk84a0NizxFXIgfyBE9+VFszzGRO9tBagR/7QgsaTna
# DATA oL0EZKKQ1kxaOXnI2ZmnZbur8zB1MI4VniQqFsVzzOqbLVXg2nUScYIPaNczDt2QouMkKDmKCXFltwcAbET+dhWxVE4XVg+mGO1A
# DATA KaD95nU07NAkxTDxdTpZTSUPJFummHWEz5zwoBLfVrh35m0El5dIthhHTRSkBkU0+WXmZC4pMS2Qe8q9yaoUCUbOIgEAHEUnLfRf
# DATA kVRFbxTDZkeUiG/KRNjFOGWTA8NBMzKtypaPIubw/2pGxuMYBitOwTMbDzmMLfFNNNLId9URUE7floRHoF6IEHwOS1MqAV1XRokr
# DATA V8stZjWekVsZ8FhEfG+t+LICbFPYhkA3m5jhRtys1F+VGyyvgjAtzWIjDoHFiCDc12PlHNwkysE4AZlBehUF165uM9JVWZovvarx
# DATA GFtPS+iyVpckn2CW6Iw5r9z5lrxlvSLwo9WCvVqqZ+7MC4EvpVOO3BN9krdUpdMRl+GMTxbE/2ZzDLybBVrSM9bN6j7xcNbBQHqC
# DATA kMf9gImGt3GwYMep1STzLB+QUu/mLG+IkMF4J0xYah87d9ixQOCD0MeQCkYOxNhTcleErUp7szAjsUPKO/WMUnuft5Rlsr0InHzA
# DATA UIh2s9blVy9fb48R6z96vesqDkm6M8jdacqRdvHSwDbK0pkkcnBwWY2FdowdOUgyz3iatFJKFINZtiaVThTzddSMym4hjTBA/U8U
# DATA f9aphEYtzuhac/bySH6EtTAunSFUdpZiGWBKq1I5t2QMZsplwy7YNAyDjPQlNvswPI0xATTe8TfSkjzlrbXStKNykFnm6c2gbTVP
# DATA no6UqtYfscayZuOOxNahLcnrIGjm+AZ5vUGjAPRXL9Hyp63ClME4r7GCx9gy/l43QbJ8QcVWYd9/cKsSVMyPPDCtsDdeLdjHxivN
# DATA LlqtwYgK7ls25IP0lLMmLbRQMgUHawkCCt3NS9heVqDH+loy8SQnjrenzsAUMq6yZ4X3M/EoRLHxhtzWPM5vZeaU2aiWJCfLW2zJ
# DATA QzZp0QBJZl4IjNLypoLMB/1LC3ZrZllAPd6oRNtxwoE1b80GOHEU+huTiQsKbUapIuWv1oXWEULlCrRPxti2nJuJDqxcsXQT0c2Q
# DATA QjkOmzl2GWoe8dpdsCL/2TyOF5vLdBP/ciKUTn1T2KSzAMmMrWsOjsWUYsF4KokNl8XLXF/ZApOrmTOOiaHLckjsVicc0y4QB4dY
# DATA qNY2j+QUAerixPeBSCy3nAUWauTotrddA4nEJHCK2qdQvmmQ5J0gNPAuvQ1HOqAbufGFAhPTiTjooEYrB2XbBgFiSUzKmstWU1bm
# DATA qYkyKHSmj7fEM180Z1gKMknR9olhz9hJI5htYss81RjkXDAFaVj3UiRWeA4WbKSCOZmRUiqCqgO/JDgn3Js5A0E+WjTAYZNj9h8m
# DATA zKEyDu+hRpnMZF9xsqCaFrOS/GTrXpSuRsvxasL5+cYXDwuTTq4Zy+PgmlPsSSMIiDk+z+UQae1BixXKVrKSjNC8qPsbDqKcTGJv
# DATA eTsnfS3lDDIgLp1KA8QZTgLe/Ap23zXyVRR1JWf44vzgPk+CNkZAZ95M0kmuqQdG8EpByUsUv0XnNkknIuY5e8gBcDrMIidfEDDM
# DATA stEqXSnac5CrxbL6IHMct98yoMwbz8hyFMbRCjVaRhV6WPUADO5qRl2TDMdfYDxJ1SPPPGkBSGPk9mNnUyzJe9YpHpqL520ccu4K
# DATA m6GHxJvos0qRsTeYlR83hUmlUVZHygjjCN3ldcwBuEoXkqHtv4lvGbnM6hLTt2KthGBJniFTnXNmiqcfshIfgspHcwBE7uOVHK2h
# DATA Q2XZev0rdsBDb4uXrTBVL84LEwm+gY2+QlawmhEHFdXUObnBDMtTHBJPtKWcugfLhcEHZgLsiuF5cXoKhfpGMRnTbpQE6WaEqR54
# DATA UAtW73DsBJZmBSZpOy4VsxdrCwfjQJedlzKWw3hsgtm4NdkxljYehiu0ljJPh/VY9AVqKGsXSu7E2PYtYpeGLj1nLTG5Q/KJLbmm
# DATA VTTJMJrHyxUeclV6pcdWKyVtVEsdhS6EGamE8A202F9Iou0ajY/n7XqDFVLJQTeKbbvTk9No63YYHnhdLdXRMuMD1t4U8pt4CZ7Y
# DATA ZaGGaz1LOSRq6Xbw9pIOqnKwBJW4W3tn5ShSDkmx9uxgnFLXdMKV7aL0iOqkQ5YbJ8cva5K6Y0NvWTzrJl7MUAu8XBdqh9ndKcMa
# DATA NUNKwlZRFSLn1RxdspwlIHER2q9my2gsLKyJ6BODQlV1ISSvgBxNy8lDnaKI0OZL4CkNXxT4KCanxM1VPCsEaJBJxZOxTilQQb4I
# DATA +VjMSUEkp8zxOEtLUwMBLNdJOkF08ORWE05ZQ2a9TEPM7huLGDZZZUG4SLPM7oiSFe7ZB8wR1q6y0nrJ6WXHAks3Dp/CoZe1j0Id
# DATA qfPUMX3AG51VluiCn8uXXZ8s6+VTx8TupNGV9QfsmXghqoCgjdwgwIAmkGNEEasZBhcoEI1OQEkFEOsJcDVo+HsmrnEWs8Nyw/rN
# DATA hArw0NMittNPkLolT7jgPtQRl9GtyknhEwR8pI1y7WYxH3BZxErYmcBUwysHQk6OSexGojQqhYCjSCqAQKojcAHOnuCjXJgrxfY2
# DATA qMp8dMRO0radSk5egqcEKYds2M9WON+DeV1kSAelsHvsVVbZ2Xb2qI5msvsNn8jeI/XdRGY8xchTdT6X++agTwkWVEWAS1REOGnf
# DATA K6RKYAIZCx417fIZrEkNYVdSWZIITiKQA+p88ALY5jSVxJHyQVSMN1jKcRxkb+SiwSA3I80jh391DY0I6pRfy+SrSiQmvREw4D00
# DATA 2sByQmucLY4bNcFchnOjZpLkyEnirQEfOYQww7rEV8XDQTaSG+1xM88oDKdKE5DHtTQLwoxG2UtLXEI6e6FSv1TJixTPDSluaxM3
# DATA HzKRJDDM6QA4S8DTa0iZ8aIqGxFkILqiY76UbEYLp/qu3csk3HQdesSBhWeSlEOWo0pEwJgRxpHoUEiilAbtV1IpvGXh/sxv9Yh5
# DATA tvr5sZ+iPomO/hN9jJJMk8W1FlTmoIrlAubwlU77AAuN0APUrl37mVb4Tb7dQvkAC/FKT+KVKqLJaOYQF+oWARvSyZIhDmu4xXWG
# DATA F9CDtqkcCQsrdpnMtNFqKBM6MSdH+VmZCUM2m4Z/hOdHF2+IX3oWNm7oCFpmefm0U4UBCHQJEwY/qsECyGLKWTR2UpD4w4VV/giq
# DATA /xJM+QMHv9OFhXFtaysgeYC4hglyE0YaBjCQiHIZYwswSXA6nKEnZgS566dAQ/iUR66bpmweij5HuMh4vLFNQRgUns6cVDEDOWUH
# DATA 2KAHS88g+NbNbkAemznT86vqVGhuqYAn1ngncUUa8hjgUYLVVMQugWFp2zk1EjUGyuczbUTqcRJMaZ/6UCwoNinlX3ssnEonLFnt
# DATA zJ9yqVj5DAuStOhIAI0MOdKGOMQ9ncpISgnOWPYU2voq4qKzRo1rW4lEN40tojw2MVGUTE44RZxtlEC2eVm6jSVW12ZuBWzaKRUR
# DATA dMbiRAyrFfnIqI/pjBRqFIX6Txo+T3foWx2SPlBWhICPYjj5vLbCZsntMpFgyNCduRWqtk99WtWq3Hg1pWyVQI12FmVfZyvYYteS
# DATA sLIOfuNPIGBZNU1L3C7rdHmarUcqNcl0nU6mU7Lsozd1SqEABBD+xQFQIFu3tgFvBnmdDD0hJozWhURPXiHo4Ci3opXvFRKQrL2T
# DATA 5ndTXSlBkmotIVVzMNRK9lF6ki6NgRxuqVRmo7Y/9dhaR/K0Iw0yWbH4QRQAtFsNMieSGfsNTBYEnZvSZxxMfaDcmslxYxofxVoG
# DATA qq+moGJqG9qvqFDCPIAxWScd2BjXo3kyGldLu04TsQgpL8w9D7QU8GO7vJJdwkPtdDvGTyxkadUZKR7didkPgu6nAJ7Nrxx21UIH
# DATA xRdWShSp2pjRx2XAyEguVemWorcuPF2qjeOalis5r7D55MchLwAbqjVPK40cpBXPLTm9wLCYlOp9zhkgsNnHycxFoXsQxZxXRXoN
# DATA +Ih73eQYSeeedI6Fi2hb48YZS6yQ2xp0ABOi4gSWTkKeXyxTxoda+00/Ii1lvJR1oBMEQp4vwQpNCefOkZlHodCzUGjNqDAh9QbN
# DATA I4kzaybewzORik4JawPjZIH5H8k01oaDEWjCYaDrtfSiznyyhlkzNpeXB9ekyocrCfmZXjV2OzZ2PcmXAHDm2sRloND9ZvgCPivs
# DATA LtfZoh1vZj8ivvT2Ques1IlAjYksKI0IlQahB6Bp4lyK+5jlrA0N9UU+Mz12JKkMS3uhrfWvW0e0/D8BXYksyFTXrcDKQU65QhX5
# DATA Nxqgk4uL+ovnbTfIOzenYzaY1yiqpgT2vuCzV06Kv8odtMMWQcglHHJnokAwctqHAhItAzyNZieJWGf09mYhcMuAE5J1/Y5iyh15
# DATA 2kkdlvhAoEJPAJPKjn8gEO1ZYAk8WESIWLumDGXcBxpH1vFiVCYoiumUwbHTbJE/8150E23L5AZnT+cOC8ZyTpgtPi4AY+16YeJy
# DATA qqxkEdzaXegw0zVf+IgcI7lwDJKJTfQIEVMGB4Udz+VvKNkVteI9Je2kgSjOz9IboGUsGApEplJL4BUqkaT5zZpzQW60w5Gnijtl
# DATA lipbtBG10VCXo6J1rR+wL1hWhAuP0JjZikMEpGs5SHX3AbqEpYgKhgzUER0+O5gQxka37mkcS180Va72Zv4G+tjQPDJRmQ3W7O04
# DATA jY4E8Sh8mJDLLtlloVjdMpFV3CgTsrFizjcFY1C1ofwuVjSKfUzjxSXTjF1zirjauo3KWdGcwavyoGZ+cXaS0s2hG0I0CAp7rsh6
# DATA rQW2GQfnfGBqqm6A2TK4OQ0XV7n0HAPh8PdtBQ+xxRGd9GPHCQUewVoA1hyxIbCaRB55yox6haHKJF1R6j1rWKAqT1YIl5ymy58V
# DATA WBs+s6egiXUNTKjAePnnlMS+zFUblcNpWrzH4zEmOOWUZLGnkeOUGEqZiobJcTgdj8wdGEchT6ey16nNTsECMf08e3yzW7Ee8CK9
# DATA DSYSv0qt9DQ+a2Rg8R48uG70Cj1jrIGAuxtTupha3QRaCvds8nE9Xn3K3qTvFIzBg48rdINgUOtSmeqepZZLY8OoIxOhqLM0ApbC
# DATA WSx1kylIVY+DCW9ExMxCe67s0mQ4jklDorMTrVbDf0VjZ6ro2Yw9hOliQyXB5BRE3E3a20p58GUHYVzBbJVGc6qXqMcwEh26YmHj
# DATA yU5bZaYynkn+VwkDAibsQxtqXf5NTk047UxpFhvhEjtCvub87IGwiSOrOsTEdi7rjusmfWiCcSwsWClqDawLik5W6tWvdSUfsHwb
# DATA BeqstSblGlS3Gaq2+riyV0wqHufJghx/fIZXglV5lNQ99LqI+qcixTzVtSBROIjKUOVUI7Xryw6dlozNe9mz3aY0IVNcpC7LmE42
# DATA TNkxk+agnKSeLFGmTmXTASsqvoNIY5dcRk10KqnjDqAggCMzD/gQooHZUroC8lzoY/FYdW8xibC+k+Y2m1zBxTGsLYbvkuAaCkSF
# DATA wuNSC5QfhSspG5wzwml389Y2RUi4WsI9agiPLtNeRxboplKnFDFHmlkH1YlWIop8SxvuFJk9zG6VC8SDprH4njgUnizZtyZnqDBQ
# DATA n4qhwgVOKROISjyQFUuhzKoufDZTPRc0X6qVbt7h8a7jWcCHD6lM+Uo89tzCrnxYQyaT+hu0yhuSup1zjHCiAWsUujyj1AfnTO81
# DATA sy3MSxGGfdSa+i1mG+XUVSzsATDTebcJ69uzAqB8ImtteqitIqjSBW7aLrnzPV0hm2pDY+6iOrkbPXgER+eJB54p2asHyR0P0IKZ
# DATA Iv5ucV92JHhLHeJEx6eVfqoOQ62ZK8wBPYqpSUw2yaIYpLtkIyPGOpVsj1BqiKDIKvNNpztccmBjOMlsX4uuoFXt6BHqNi/yHsGL
# DATA imF9CulHQie0JSa2iaTtH5Naj1X3fponFlU+T/tfJDqiy8VIZVEUCcrUz5GWL5U5rKRhr+C6loKbrHMpzwoDxofkys4Reu6bLHe0
# DATA cWqnXiR4dBEEDCdRs6aiApeedGDOmIl/BXVXJodJEl/HJimC9hwWoF5kq4ATo1hNhknOYqdEJwrViZvahgEoXmbma9ZpddsUJksN
# DATA szhXyraCFmLz1gtGMh21puhfGQ8idcDOz40zMVXLSrpotUwXu1H5tho2JSo8HajAuaqac7ZlVLCdZyU0Qgn4DD5KA8dFzYQszh0s
# DATA FmXOgrhDsLpHjm6KJ+vj96Si7uXRAgNtYF2MRULCJF3c0gnQskJtHH3jknMwNyuThzOz67oOSZY3V1iXzkyJKVMRgDUCY9jkUoW0
# DATA zmLSgdyU0PVWh1XpyJR4zRvE4rEhldUYvSiSDHHq0J6V1CgRPk9iSCPUGyWR0xz5I3+YuneBATQJICQA58HtlHKOUhMukBGcuglS
# DATA MkX5UKVU3S0nxgtLyVWKs8fL9806WV0V0dZs2jhXmYsof1xhbyjnap2O+9jkk2f2VCGzyBPcU2sOO9OJrJJKU+U8tiSWGyDEOk8z
# DATA VRu4xoIDgwwABx3/40TLWVQ2tN6gkmeeidKhjiNnih9SzLVk+0qgBGGLySMQcVUCIVDD1Dx9yNLFCda1F7qtG796e8t/GSxgtdrN
# DATA 5oCzfa50aVPLuafPSVBhs8VKx+7EeLaSZ8gcxjTEhOoDijFpbroYa5eMU81a0keAr2nFeBS7+YvasW7HL9U0qdRSq93wj1L/dAXa
# DATA BTWEtT6mymIV/zlf88FaW67uHDsjIqmY5VeVPUhl1VZUsYRDFZbOaACtqWwyTGGIklCnxKshyoJpt6rSGiARhSyOq31A69/VYQT0
# DATA +NgsxhXsWSoH+NUBriyZribLYBZzoRzOmCtUinIcAKqchzqXhT4Jmrp5TcRKwfNuO3oEQODuARXsyDuFFDdE1JKjzkS51fk1iqKT
# DATA hgsWPJb9UJYbKT76IKPWc6zdCm8Ba5laot7LJUTK+RC5mol9fhpto5S0vtS5PMHBkja5KZQwXuD25RxJlTHmHtoyNXZanQbe8ZXC
# DATA /I5Exz40lcafYq610TrXX6PyXXP0BO8mDdHTSCHqKJwY4TQGq2o4W7f6Jh1Pl9Owqt8vaIITcxa1WCydsv9oSBnJ02cyyVazyq/X
# DATA 6EQHPeSLvKz4zbpimlqAqXmwcqc83c61I6XHTB8+Jm0sKFL3dCFrfQg+ABmly3fJqdJAF7XQp7jl+iIp1FIKDDNiu47t+nPvEn21
# DATA D7brizc86+KNNVekqIQi6zqiyNG8OeNDeRy0r+G7EqQ2dPIFaWZvRFpimZJCjExpSs49HJLHXHrPyLobfviMIZsNnimKYsrg2tUv
# DATA cjdZyJGp8hx1yv6wz2845T8oJ0yfqywWbFGJ12au+tAFFS3QxVtIQ6dzv3bulNpTj0AB8qQu8iRYIXj5S+eiK8fhhnNFeQrkJoUO
# DATA noMlF8lZscCUXVtIX3JZl3WzjfjxHnP3ErNzjA0iyuAv1XQEFNjdeYQA9B9IlUIsHDVPFok+ji3pq+aSIsQsAstZpfhChMeG8Bor
# DATA T25ooSGAZkHTmIrOBvJtMdMhS0VhgB4uA0u6KdLFCuaP5KFazFZYTVGnC3r6HIGk/ypjQ+eL8wvukb1yhHk5hG3I7scDL8afzlqT
# DATA qF5Ls98IGs6eJ/Zk+RDXXBkkLh2VjKcA9TSgC1WZzoHAdy5cWuZpyDM0VEyq1JYho+vWuluJh1cGxYPkZDIQw6tUhcBUX+Tm1GB6
# DATA ZWBapM66pA1mYTGBdt7e8n188CRSd92NV1isycvfJffwXsCe5NhGXRdTeXtbycR15yYQuuF6gzI7jciKBCk1i/FCvas3lIfJqC8v
# DATA aGmVgq9ngoi9FP+cnXNLNaEke9uzz3xYpdpBoNpvWOppTknHU+qSEJ+W5EyRPip30ynpT5NSF00SiYPO7JAnsr9eQx8OYJL6So4H
# DATA INP74uDkwD889Y+O/a/2Tk72js6+9p8fn/jwwH91cvz5yd7Lun92TN8PfnZ2cHTmvzo4eXl4dnbwzP/sa2/v1asXh/t7n7048F/s
# DATA fYX3Qv1s/+DVmf/VFwdH/jF2/9Xh6YF/eraHLxwe+V+dHJ4dHn1OHe4fv/r65PDzL868L45fPDs4oeu3nsDo9KL/au/k7PDgFOH4
# DATA 8vDZgQ2Tv7F3CmBv+F8dnn1x/PpMA+8dP4dOvvZ/enj0rO4fHFJHBz97dXJwegoAQN+HLwHiA3h4eLT/4vUzgKXufwY9HB2f+S8O
# DATA YWbQ7Oy4jqhRbVXvCAz0//LgZP8L+Lr32eGLQ8AX3hn2/PDsCIYg3O0x5PuvX+ydeK9en7w6Pj1AYYoohE4A4SeHpz/1YQaC2D98
# DATA vac7AuxCHy/3jvYPcCxrzh4sE07X//r4NUoLmPeLZw5SEFEH/rOD5wf7Z4dfHtSxJQxz+vrlgeD79Aw69fZevPCPDvYB3r2Tr/3T
# DATA g5MvD/cJDycHr/YOTxBL+8cnJ9jL8RGSUL/BRw90QO2FyndHdnGE1HPwJdLG66MXiIWTgz98DfNECvFdCsG+9z4/OSAkW/TgfXUI
# DATA QOHKaaLwmSjq9Ao8METxNZDXsf/y+Nnhc1wSIZr946MvD74+9WyMAI4Nue59doxI+QwAOSR4AALEEK7Zs72Xe58fnFpUgWN6culx
# DATA 3T99dbB/iB/gOdAiLP4LRtPRKcwVlxV+kE78PVhf7AEJk9fQew2bAInvSBENjI2/2cBWzdhFgvRfHJ8i9XnP9s72fIIY/n52gK1P
# DATA Do4AUbS/9vb3X5/AXsMW+AZAc/oadt/hEa8Gzpe29+HJM09tMKLZ53uHL16f5IkORz4GFGKXRHzWSnCL01rdw8X3D5/DUPtfyLL5
# DATA zjb+2v8CluKzA2i29+zLQ9qKMg4AeSg4gdlRD4JHpLxBgw1IvPxDU99p4YiSkVqRw+r0SShsNnFI2BzZ0IVbOE9bnBCjWLSfSYoF
# DATA LfjwEldVltx44bx8QI4TzD1UDuMbtoJWZO6RccPasfQU3KjDQ1indJLymV883PSWboPIPPSbjrJ0glUSqGg0Kx+ocifXycSCvcQv
# DATA 55i9KhnZORNmDqO4iDDH2rNcITKdEoFVHUDMu4VtgfxoOUtvUPyCr6XaIwxw5t+ZOnXwNUqxI1BHpf9Mhx/laiK5OXJu38HAlbTp
# DATA xikJrwmQl3RoNQNRnErwbpXlDgnXJayWLbmYFGZ4XlE4RmcKS0g1WXrulbSs5MTqXnK+GMO6dtm6fVoHJzNzFuFMUgnrmHEfiC/Z
# DATA 6KXqVJzW61Xq6CGZRFkwxokhvPrtqb5YdClHcCjjzDp9wZfOYLxS1WCf3HqkTIkz3Cr+6NZbpp6oi+yKnEGkVKsiemTjbITm6soJ
# DATA G7F45eE8Jd8GO6lUwaPxShe1xdmMUdsEnPwYEUnvqnJ51twrGZ0kk25HiyQeY+At0LWjJLbS+EnuovkfY3G/n/j+j+n1VJ3C/Ama
# DATA eEmmuic47AXe0bdMO8uaLH3nVmYvWZYHnx+j6QbZ4xXxujJJCga/ybdZeFX3qHCtaKE0ivM209M3bV1hIEod0lJmJ2wfWDk215Wi
# DATA hfxfKVtP7fuJuR/lJDfsZuzl9SXA5Tp1yTfq0mkcP874kTvs6d50NHVVVqBNuTq93U20fLBvz6n/ZrDIxhxQNGbFxP6Pr5bLebbz
# DATA 5MnNzU3jcrZqpIvLJyoT6MlP6AhfRoaAU4EGa70wd6QgCV9LTgX70SW8SGdY0gsvOAnmmNQEc9P5GVY9xjAwFy0ypHzb8T1uSk/f
# DATA 6XhrEMWlvN3r5pOlko4sQ3TpGL7Vm7MzVcX7ci/4wqY86CMeqVAHUzneMWPudWJXtapQHPgb6iovcpnxObk4iDINA8cYgYlfx56O
# DATA gkU6QZyv4OGC8reZ5Q2X8p5SYI5uetKmHEleUjDUThjFy6VkPZnzuuoCpqdEA/r4QUcZljrAmi8y93UO6YhGwlQMiEtvMbNEPNnm
# DATA pgR1v1+8qFFWHdp+sDX5+jWKQGI1KK6Gprih0YU2TDqFdbW7dSPIc53b4NInEr1zvSRrMviDWJx6H9EN0IAJ78Hd8IPf/fuf5B/Y
# DATA IIf7B41p9Fscown/+t0u/YV/+b+tbqelPsvvg3Z38AO/+X0gYIXKFQz573T9f+jvLZ3L0/VRLM87iaezAGNBckKbjzpzEVF2h07S
# DATA 5RJ4L2Zzz+KJnAOLUE5Tthv5wKmXG9IuZ5HUuCJestlpNDcxjPnUnHVRWjJfmkslJ1iFkSs75GbLBgUufrZgcfVGV85CUbWaS6ra
# DATA Sxii3Whqb5+cUsP++X0YG1VTUAaXdBmQ6SO9mYFlvn9whIrKZ6CwYQ52OglPzvaV+k0oUWXuw1tTkk8BzUE0gNnktHx19vzVi6cS
# DATA BKGsSJD8gLgnM3UH5uVCXMlnmISyyUkoehQ02+gmCXU1Fd3lg5hWiway57WaPwO64ytmfQmaw2rUACQ+Wag1eTIKwjfQef3+VrCQ
# DATA mND7ULMZFRYtafKzsxenT3C5NhEdEovB8z10KyY5d7EEP5ONHLq5dyT73U16t7rVaDaaNYVqRWANsK8yQ1+0qPsHVvkFh+SYBmI0
# DATA Xf6d7H+8lxITqBrhz7N/G/7fbvYGA5f/t5rtdu93/P/7+PfkY/9kRSUBVXFzsCo5hYJYE9h7VEv2mC+g1PU/rgIwcTMs+ou+qxCP
# DATA d9EBA2CtHz/xKuiX4XNZlaeUkLz0x5m/q/TkagVZxc44q9TU43BxOwftM9+EfzbN3vmvFkk2DfYnXJ+Fv/l39otPwFR+Amos8aMh
# DATA WPVYOO/J78+p6ZOQ3jQ9RiN4t1qt+bs/8d95PvzD5F7+hP+4ldyQDk2PKHJX5YE/bXCvEnb+tMG9f9oA8yZZViuNSu28eeF/+qnf
# DATA rPk/2fUH/qdW1/gviII5WB475AarPnIO8tLm/LJSazAkry5rVbdnAV5ch6dLTFvboRRhsAka8ey6gR7mz/ZOD4avT15gcYy3O367
# DATA fk8fZ2BppKvlS7y0L9vxW80hbFcwNEA85h51+JHT110dVg/Mmnga8Gxh1Oo6cGqNLEar71WABlgDDKhqhd+t1BCdFXb3Vfy7mhnl
# DATA zt8h9k83sT/VP4tDc0ZuSEM8VVnTGre8Azt7CUqGQSKa1Tf02sFikS6qlWfCLOVU3kSVyMVqDHgtI22dW9+eR0X17t3VqkhzVCB5
# DATA /yoO31Cnkq+c8RD+uzvvyRNWTpTI4gB45J/+4QtTmQ+MeyowEXAuKR0FoRxnrpSja5tAZyrEymoLvJQuQH86poJ75MAEcx5rGSd4
# DATA EQ6Vdua9TQLR1Jd/in3h6ZgI76/15Uotf5qIysKZVpwGDXa5XG2jC6U0ZLeZYV6qN3FTMdIr7Wa739xutdrNDpDPMF4Ew2CCdv1Q
# DATA 51QOqZR8ZcdaJ4GFkJqtpjt+pbXd7ETBaKsdjDvjdqvf7rSb3c5Wb9AcdHrN9lZ/PBi0WlvhVj8cbY060VYrbobt7V6wHQVxczCq
# DATA GJpSJ2dV70Dc5w5ZV7phNGiPo3E8iOJeE14PetF23A/DoNXeaodb7f7WOAz6o2CwPehuhc0RQNTrNOPtQSeMetGg4m6TSjgOer1B
# DATA 2B+NtsdxNxqH29vtKOhEg61WqzVuDYLWdtRvReMOTqY93up0eoM2zGZr3A7aQdCz+rvgj3d1706xu4xvbd/FowmrGJneH5weHzUy
# DATA Yg9AvVX6ve5Xh3X/mpji8nYeY9kMf3d316+MkCyXFeBj141lylwFmOcONFZDIP3YAzAPb4Tkvf8CHsJWvgravT4wL673WmWoeOxa
# DATA rREll3EGO/4qfosbSJVnVvfuxdGLGLTATME6D5Y44PlFXQXQgaLuakIiydjnhv7v/Z6eDMOGE+JquhV8+NHeAnTURpLRX4GGHkgH
# DATA VNJiFmIPwAvk2Wcr9BfBW/xBTcIhUATqPIdohLp2AaBeEUoEjprhW+jRqTJKsXgppgVTmwaW5NbDlOLkHJoANs4bjQYOU/f5OwOi
# DATA GV48yeJHAcdj8WvCTfm1p96dtToTUA0U1gzuHZR/hCjnYSr+n/6p/xH93KAIR/YVqPrVylvY9q2dCkxNhqImPDhjY3SL5XN2fcE8
# DATA mgtV6QcNoWofzIAKMup+V+HToHE3R4/TINT0WHfE496rV8PTg/2TgzNNpwTcJnSDE9i8blU0rTrjhMkcHfu5oZ7F/HtyXa0EcbYJ
# DATA I25ehtMKrU6dZ9UAyyYg6gPB2mrXVLf0IsjE5R5YLWfBZTXXutWu++2tmrtGgh9M/wqW1XPpRKaS6wBfrqtxqFhRtXZRM1u8slqO
# DATA txCbd16Q3c5CXTPdz2bBPLtKl1XFKtXiMy5oZ+NqgeWGEZ1R40d/sooXtyfBzesZhr2qG6cHLw72z7jlkII6z0+OX9qeyiHL/oZ0
# DATA 9hVltXB7frKrFIINZyG4SOIuCfFT0CH4/cY0mFeXxNsaZlCFPGvbzfEuc6Dd8/NKEE2TGSwVUcCQv+EOq2ijdAirgzl0mW5V8uji
# DATA wmYMuD0IxAZssyqOBtoicZXcr62LWs3SR4z+UK0ApOOJXGKMMezwVlBuVA+DD3QYGHmL/8jNDjKtkkQINyzkYjlcrfgbPkRI8PNy
# DATA kf48mA1VSWX86RpDz7oxfNQPL4wMIlThAGWdqheGyGbwh0U6ie23cXbJ5RC2JZWLA8VxhWeUi5iVJzxjmwQsiWD/nMxGGImDrWTT
# DATA R5EEzsNghnEauiMkiSdRdmFx4hjPNQPTJbw6PJ/flgXZ9XUvLHSYfkCI2uQEQpS/VvxPzAtPc10q+W0oRDcFzdgaaMdqwnDgc4GI
# DATA 0fXUocSPqGuYBH3LQUx0UllHhJQYh7UTudVTnTn8VMjPwG9Ox9zDEirCEkK8qHF2P0/gNqVM4UctylYwe3z3R23/+ASzVz7DMGWE
# DATA fG44TzNK3yOCZC5S53dqeeSrsXa1Xvhpw1DIxacaGBBtTC34SU+ZGE9IOlHDmloNGC5eG8aPPoKtQiw6GgZLhImlB327aKgiBdWw
# DATA VnOXT4ZuYDq/9GQGph8D/DGwR6a1hZ4eWletZAgG0L5wqLSAqSTC9XXHL85caAs5AxInf8J9AH/yPWYUNI2xX9Rr1JY9x3qF8F2m
# DATA f1G7yL8IE7tX/vwHIbYfvVNDmHWqbFQ+CT+B/9YaP09Bu6nUK7U7JsWNH70jIrnb+A+F2YsJhUxHsY3Pbg8jiwvl2AwiH9gKglrL
# DATA eQhKNmOOK1byr+gd7Sq00HuDX/20IfwPRkMtzDzRDxpg9V2CEriGMmRsquYzSxU7zWz9tWSa0kymmh+ybBp6KtIIBPYlgmzxb+Jw
# DATA 1uMHqRmDvCuOUMcaJHixDHga3xoriCJnrOIbd976bxYqZCOhdlEmWx1pWrM2OKVopTc1/M85/4R6Oivf1m85yJgiz0Wbw3ZJdGE0
# DATA /CLlU1cXtVw3hpbLuhKpiAr5gZKMhY7PwxIfk0vfJYoTKkUMEjVB6YW+NHT55C0ggdwZxJnIXd4yMxwcd6hwkrp2cvKkd6zJ37ms
# DATA t1QY1Bw1glR8thXKFAjVg/V+g4evlfEDWU206sik4o7L9o8QG+WtIf/R62GLnPJtJ57PSfScJZkRejaUjBSYOQKDCLh4un4T6860
# DATA cYfncstfkAY5RJkeWKZUz9nAJfvvghwWxtK0qFVDB//BNy7Kdm7Jb7TxGHsPc0SRkRhU0SjPS0r4XNnhn6RbESx+Jb/Z7nIUe1du
# DATA gOfsMQzRVm0DXNm0weLy+rzN+wegjcFsuLxaVopa69R2zT2oo+nWJNHBhhRPGe6bGWXCDbHkB1eyGmLAEb6LCB2yQ3toRtyoFIWp
# DATA cU2ik6dUfiZ4FSGWp9IdlW0bbNVwAakZVdUrEj/rKNR7w53n00LnHz354/Ng8xd7m3/U3NweXnzyoycNTFYlA4+lLHVjIWUdJeHh
# DATA RcywWlr+1bxsMiOOYbiLd/3unRqQhlGrUFs/CN/YYjy4oXGgAnUS2GU4EW+bCVFIUMKg/ol6H2nd/N7I/mRSKetR+XPGWSN+C4ud
# DATA nQJBswsKeDz8imV7noO2Yf2eN2Asm2sMXVGXnxbcF9AT1TSvPvlm8c3sySVsum8KqFUsUxy+qjcA5Zw+1GEI/J/VmXS1wM4uWNRx
# DATA CaxH+j+ldc7zibM8vyhZdw2bMQfyi75OEmAlnpkR1SBIjm9m1TK3fJ1JAKZd9vQcH16ULoMGk8dCyi8BmB42cr573if8qOB5/zaT
# DATA deM3Nt2vZgyWfWOEJlFD+v4npX2Sh/6pj/hAY8jZMQ5USPpPdZjEbVjV6DhvXeCMK6RKi3paEANFNZIUOr0ojfkKaKpkv96VaDzM
# DATA zrXPLmdDWp0qYaekR7aM0tWygYXxgfd/ibyDDldb3LnISjKesNWtEXaIIXfzlQ+lo25aZNG9XnFkXhZX9lphp6bryLrS0SQQkcdS
# DATA DtiHxuNAYIlk1XVYdznsMg8WWVzNc7gmesmIX1nIyYGkna0Poe+VVkvIOVOXCz3J5YRp4hhA5KuiyZak1BildetkgMLUeW/lRIm+
# DATA yo79xKyINCisWo0pvom6JqEincQN+kkeWJEVKzj6qW9Wn0hKQq1MVfRmY4oZrpcxOg3WtJWwrI6oGr9+3SJZptFbdWxY+1TFZYwl
# DATA Wqw0B6xGg2VpGujs0kGDt8lyH1O5dv3WU9AmG1L0X7ILUIfCjF2Op1dxcf/t839iTEjG2PFwEtwi2cxvv9/8n2671+rl8n/arWbn
# DATA d/k/30v+50dPVtniySiZPYln1/78dnmVzjrexsbGS76RzudytIZO+CR+Zhk0pBCqgyJk1OC+eZaGb7B2EuzJBnTnqTKii0tieuo7
# DATA JrOrz+PZFHmF+vrzDG/R5s9pxiVNcKxJMlJFSV/BV9VkofvMbjP1ESsvqM/oXPQ8eEgxUdAmgB8ukdkCF6xiT9XhEHngcIh6Il2t
# DATA DewLoEXNrKaHwTs/plJhxc5DNEaMr+c2nQaYNUmJq1k8RObkeV4UYx3d+TyOVAQbrFrMpbqp7SirLckUS1RtAEp5bFmBCDq+B+yQ
# DATA A78gtqv4I/RYq+1cYFcq2O2r3+lqUSvuimunXyKdHUQXsXlqtR6kCfDMIkznMjfUh6yp8RXpaKclEtO9WN8zVqQq9vwOZNeOf0/3
# DATA 5GVxxmjgt6xac2xnnhYvhFobpImsyh7JwoLoIBKSayOK4zl+kNY1HTNSd6AlyjyXxCX+GQOD70Aq0OgAkpmeNDivwB4kEqygI0rm
# DATA WfLQnjagzzyhAiICBC3g+YVjLV+jayu2WjGA/DPCd35hgVWyOtRQlodEJf/C3WCkHyiH00RmUWWnoLRy6/MKZyPZs8w/sabozIB0
# DATA c4C/Kk5wirZmMYjmZVbJwf5D/1RwQTfYY5UvOXPIyRYZFwTGjCJiLNlTyayO4nASLKwyDqN4kt40Cq5clRXiYJO9IAVE3k/qhMuK
# DATA XkN6tFNqgfA2r+SpxPk5j7wxlZdOV/PHYM6ZmEXG1ME6Cv7XmN13nZkhanvTGZouh/ghwq5EMS4pA2wReYQ56othOl9K3+5EFB3b
# DATA zS7OVWclBL+mYX6ijtdPWBfo3SCaQGlV80rISytipwqdkQzGzipzWu7NTdBH+cOfrJIYDCLJVK0pVkwZfFFWZOoXNhgomhuTNIiQ
# DATA Y5aMBnjFowkw0sfQGQhPBlhvw6jKXlvJJya7hHMFMaiFe3P3KJ3FMq2xFMOnlnIiXl4zcE4C2KQ8fXnI67VPxC5kQL+8oJYVEoPv
# DATA 7myCcEHg4zDUmF+EqTZ4kg2RGg1pylzPfX0n71QiL6Ox1pDhoEPzcSM08KQg6FXDKFngAlZqxSiK//Ej+5L4IQcPqTOVsFwv7/d8
# DATA ikWPuV8+sMmvydHcFRU7z2P+Jf4uQuXiwsZzMJPsOqWVsE9vnVrCT0UvcdgTITG3A4VEzxaCbPn+HKw2JfPRlB4qqVxFrayubzXl
# DATA RObd1lZT+o3ANKeDQrtcx2uawh5B1beKMEl7anlzRWfy841+rLuwuI+zUxmCdXsUNhEB5+5VIiqqGYp6ybfdkMT+AIa8kgA/owYp
# DATA HRNV43cen4/NTCbVUCgBKw3YO+tkNZuRB4ut6DWtvoiDyfLK/gWbrHBHong6ost9KlfU6lZWPCT6EqhK11se5snsOwBBKQkzNf5D
# DATA w48WcfDG5Izj4mcTUBCrbWHcAZaF/RIpVtwl+3tHx0eH+3svhi/2vj5+fTY8Oj4bnhzsPfu6ohilHHgermZYNKu6SNNl3Rx/s/mm
# DATA xSLJDkNlBGwPealxOUlHVf0i7qHNjys1VwzyXVANrOFA9lcVvsRZGMxj8yaS+qKy+U30rtW9gz+fVDjttsE+Yhm9kWTD7HaKR7mr
# DATA Nb6Ac6kfAOPiH++RArUHmKbgBU97wOz8J5jmGb5ZzbMnQAV4zckmezEq8EiDl39bTLrG9A2CNE2jeLeZDvAkAz/IdpF3oEAC82aY
# DATA vqGvNYewpCOOVuT1IAOkaoecjKJGVfWLio5soiMLDdMG/qcL9uZV/PZ8Z8sKX9M8AC7r9TyZiEIndEIFQGys2rIUTPE9gY/94JIQ
# DATA pupM080rdHOMKZRMNVHA2Lu2FGmy6Ym+cSF4PYzVLIl2iux2GSYtl/hn0j/zB/kqWhMxr/OpAlBc6UgSvoanYta8bmkuhZ13ePTl
# DATA 3ovDZ8P945evjo8Ojs5kNMu7sUs+hSrBCxyUbnIGDatyoeEyjUvJ3X1MRH8fSK+PTveeHwyfHbx6cfz1yzUgWX3mUIy1SqOAw2cU
# DATA 1y7jBDZIsLIEE0qAEvui6jKCimgO3zQW6jAw8oCtuzP4b//uj5ATfNNA4ePwgzLDRbEISfvyK/tBFN2iCtIY0TV/m3R/5+b1fFYp
# DATA 60BfMlngM1xBg3/F/qq1C1ubNTgqKLW4LzxLWFAvuPSwD2HrZ8kvYv8n/pb/sd9qtrvqj41h0/m9q/zi4PO9/a+B7o6eH34+PDs+
# DATA BtZ/8vlBRW0UtVMx1myUet4F+lmSEcAss83vouRc4p0fC06PI+q90IIBaBhvejYEUVXck18D8q41FiQqKh/zauZEBPfgoD0nhNcR
# DATA 9snB54enZydfW2tqYG2gKQSqivjUSIGp8lg1bh/w+WbMW1GKj+1GMl259is6LclSEC8RhebYF2NxjJcmuM62QG5SjqpJXVocLIuf
# DATA i/pcauoz4JQuxr5Fet/lKLACfFrC7Gqe4g/9fR7C3EmVzAQVOlCzTNOGv8eMO+JaTlgpJltKSZNgJn0p71DdR68Mq+t1yazmC7zQ
# DATA B8DVT60rnrJlioaq9m14Jh/bUl1t1yZzzRqprgImMumPKYlVmWHwbJZuUkGYOV6ZG+vfAM5NQsRKZeNubnK2L35msiQgdLWrvOJr
# DATA vHGWw0faRKvpPKvqV0G8z7AMzjDIwiTZJeuAX2UP1FDZZ+9o9eRUC2wF6yvuB1XGrSoeU4tvP7Hcp2U5kcZ7lBOODmndFYBSSQPO
# DATA UMRWXQeZZrAkMS+T2Vsy/Cq1WonKaLp3Nr7LV9cz4YIn6FGstLhtinzk9Pj1yf7BOtZpeIpe7092KVQLepVoTkE0XMZvl1V4nKI+
# DATA s4vB1c0t6WGOF6QvKNXpfJm+iaVsLH0iDoNRvAitnkWlUjn/42+yjcq7u6f1i0/ga90amF2xH5PDiF+Hfiqf5r6fm+/MoGk70uj3
# DATA 2dhr3B+Ptr8RNqv/M/TU1sVNa3lsHZAAkee25yvLA2W5u/W+utfj7ZXtgke4pH8jL/SF6FOCALE61jk8ee4FckaiX+O2LBgpZr/i
# DATA yfIiQ6jllDhrGPXaLu/MdKHLjbCvQ0yXrGTj5LweBc/HI9RF67HawRpSpYSzFLpHP7vPutONnJVY05nRFmVos9XuGR7VOIkjNuRv
# DATA iKLJHBXF3V5T88YvglziAmuTfkpIpaohhC3ReKI5Dv+iHVe1b6+O8iqLVWUx64XYQWL0ViyfgEXP+m358ITedLn6osx8qcrvyqy1
# DATA 2P3Ctmceq/t9trf/09evhq/2zr6o1HLglVjfa+xtaR9eQdsqNRXVUJvZep7VCluzm6wKlBrXzssFKEQ0Jnxk8fxdhU6q7dgLq5L3
# DATA dlQouEFBY/6VlzzvQq3gAKoXIxTxV//3fBh4MLhbsxPF7S4jcU6Pmjko8KCDJVg5VNlg7ywFc4do0PAfVMzY5bvDM7yrCbu/ZrPh
# DATA QpW/cHkjb+OYLr0D2H6RzKsGvjp3tUYByFPYWoz5H+3yCOcKvRePUQ5EK8Dqk58fPBs+e31yePT5cO9k/4vDL/MqQokfxfYSuY0J
# DATA J8o8MVyKPfz+Z8BRDlRpgyKymFlheU5gcdRTrVSg0Nglm+1e3Yqs9DL41dxcnko4Y6aCGUvVyvv/98NfvP+bD3/24a/e/9J//4/v
# DATA f/3+X97/6v2v+OM/f/iP8OW/fvjLD38Gbf43fvAv738JX3/5/p/h75/j3w9/xQlYSF7KI+VEqVS9RomwT+JgtpoPjbGWd2g6wZ5C
# DATA XgX6dTJfZ3mgdch8mvTmzFCuq/66ziKHP1ICc8EGRgai/HINy9xYR9Df3QIuKNZuVzyvUuOYJYo9e9TS3n38Mdu5lnNtp8w7dpez
# DATA ngmXtBpGSbu41yfBQ8fxrGCTc91hZc64ZoRl4axmpMdhDj6b3ZZ7mnIP2fNmJoInXErlXKnypdmfv2vyekq8eXmTWzn39OukkMaz
# DATA xzmkH/LA1qxUj3hGXgE9knLmztDUnYCdlN8dJinoQZfod/J+rvfgiuNozV5xwgr2hmFK2PXL3DpekSLMUtecpfYVUZUQzn3z1POj
# DATA wMrh0enZ3osXB88EOAqrL/EGrPucvXU1ZQ3Nw7sCZgWdo/LO3e98dyr5FvGfYkYY9GrBIyYDYpamhN6xSVTquv4uQSDsi8SPme0P
# DATA /YO3eLoyWVJ1o8UsmDyRaohGGeG8GrocJ5nwpS4sc7870soQgAPIdHX8iVengAFsZnSzKL5WKHN/fYQz3wT4LNU3cdIfiArt7Aeh
# DATA QZVPcMGsUUB1dASrF37sYON+NzTHG58d4tUfxydfw+YYvj49MBCWjUd3i2uUPRjQMJM/Qz8Nb0I9onK6SIYFyK7QCrBavm48dve4
# DATA BI7a45Iz8ghmMTe6VXkA6Or7zYeUzoBB+dbEZNA7myoVCvAW0nhWla/EAfG7AYzGRLO2uEUr53ubfxRs/gJPgJmPw8bmxbtmvdUe
# DATA 3FXqku+20E4bpSBZAzxGaLw6Of4DWEKgGLwHxqwk5dvv+iVuYH5MoZ3yBAXJevit+YqdnCbUVWyc/pjVF4avzGn1QNSOtTq8lEWj
# DATA hu/ZUbuJg6i7ufxSHq9uSyFuLiUfrLRPZnTrGp67ruILDvsshCWgrGbK3FSUCayuIrpdvgs8q337Cu91oH7WjHDe1LYoJnnggI7T
# DATA uc60bpCsUm9Jc3koY+RCNAeOOeT7djumNbUdQ9yJ7GjyjRQzBCrsH6D0AHIMuFkR610F/P4D2QK1EjNdILHUJol0KmPd2ifr3lSr
# DATA 577I3+5/E4sDGq8AWlXiEMAkb6znk8p3IS4sviOLsaMwis4OXhFqS5/EaaBO03CRC688ppEnoaINJsDbm4RlI3tKPRM9luHOlV8N
# DATA jw4G6IscLlPOdkfareZ8/rX6fU4XFW17Fo8DuncNbPYJXiOgixniLwtVGhWPEppjD+wQoetQGoWAiprYLF4tF8FkqCao+st4luek
# DATA f87FHbkWb3aA8beJiXW0RC6eHA1qOGpWAHpxO9Qc36IKhZVHxJ13fksmt6Qb+kVrWjeZAZqGql3J+QybCyvJYl75aLcsQJBDS/ma
# DATA kf1Ni2YChsopZznvpQyQWO3G7SGKMqyzsmosLiDHBDeNcVN08uUEMm50lqiS3IhfOk3MHbQkqI2GnNrookAeup43Bay1w0H9ljb5
# DATA RwoXTnDDFg2aFncKHj9fWWMSIy11U5YDrp2GqxlTn1EInH1yr8itsyJgU9nNsExpEqlbK6yKeuFBVUkyul2/C/HsvBOj0PFqrjUr
# DATA MNEy/WW0SiYRf5uvOCuVKj7rBpSpi5QhIzmjixR57OiRVuPCGJQ7pvdvDdfHMqrrzzWZsm7ur4Gi9LVi6JX7KRKKVIqo6tbnyoq4
# DATA KLUgzu+zHi68YvaUHF7dtfQgPoNfdspE8nzWAnMwu2ZIMLgKnEvaq1HubW6j5LxyiPXB2Udn3pYfyw+wlHrx6QLDkyHdvHh49rXy
# DATA 6JdkggGfGEpw2NeAVyW75wijNSDp5OuzGG81lhQfSVa3+cWaOLkVI+c4Mo9XAgySz28KzENR+8dDww4fDdBHuzZ8j12MZ8f7P4WV
# DATA +PL4xeuXB49ZEKWMGxsbD36fKlIuH9eyMWT2ZHrYhBVV3LNrSmLW7dNJjnRVBkepFBDVQ/Xiucv47SS/9udwX/Z5Ba3aFO+oyJ5U
# DATA SiTMA/GOhE6cL29LSA9glrmRlDJJxuqdqplXrSyoUS7OdMd1Cy/ly65B+IhhKF/rnOKi4hr67dJ00TWSl4JwoBHtPDCJ9fC77Rim
# DATA ul+Qvk4zORuvZLQj0+8PCVLazXVeAjvaV14wlmoF314t4zg21R/Yua/emn+v+lK27Prle/QmZ5DyZbSVuLpfRSOljiVZ4pqj0pVv
# DATA 6gc0Me7T6rLwsquVotVUkuCvtNT7E/11qzXq62/CvHLU6vKwgpXspBC4u27nt6D4qs1j+TEeo3cWdU6lRX5LTe9b65zfn75ZdsKs
# DATA 0NDE5o16mg8qlUdBNCNSZ5K8R0WN7MYSLZGePA9vGhyS/BgOSc0YDlGOD4dyjJuqNizoUAtXcGjsLS5XGMp5RU+qUaxF2O5wCLxk
# DATA OKxZb2LQcxjIK1VAJIKHhXZBsdl9Rexabj+JLI/amnftMyThVYpI3j1/zPGQi/u75UyFTZNfFVBNvd0KFXwaYrFC5d5dUOFo6Yj+
# DATA YFcqydHh8MRQLrOGSoSQ7nM0WsySoJd4Ffl9HYjz1stCXarAxJMf0Y+dIPL/vP+b93/7/tcf/vf3v3r/3zAv5G8wY+T9f3//6/f/
# DATA lRM/pGxm8XiMCMOqUSjr/vGpfPhpfEufCp7101uY8PTgLR5Aff//vf8XGPvPPvz1+78XGP4OBv9n+PtL/8N/hI//jSD5Ox/zUfz3
# DATA /wC//B0mqHz4PyhF5dcN//3//eHPsAX9+p8Bdmj2L/AT9QRf//nDX+G8/n/KcvlnnNlT//2vPvw5Dvz+v3/4z+//4cNfQl//RBky
# DATA asgPfyUDYurMf6K+fgWf/vLD//nhLz78+Ye/bgBd/E9Y/+UqnsxJ5M+WeL0saYjf8/2P/U47f/9Xa9Bt/67+z/fxDwuUbZAnW9Lx
# DATA Nnb8jVGzF8dhp9NvtZvbzW486IW9dqvT7I86vVbYHYX9ragTb7W6nXg0ijv9qNketMO4t93rBFuDINzA/McNchpvqIt6NuQ+xQ1z
# DATA c88GVVOEHzqdrcGWypncMHB0B9utwTgCaghGUdAMo3G/E43i5vYg6I8BoK3BdtjrdbZ70bg56A5GnXjQjFv9eBR0+uMg6m2o22+o
# DATA X33VaRkIg+1OCQD9OG4FnSCIw1G0NRqMtoJoaxBHo367vR22+r1RK4q6QavVb7VaWMoqiNrdTtAdh01E0VbkAmDftVcGw1Zv0CsB
# DATA Ih6MBt1u0IZRtgaj7XjcC/r9cDtox51uCBOOuu1eZzQejaMg3NreakbBdrjV2d4OuqNOt7U9ygFRUvCrDJjWYNBtlaEk2uo1W3G/
# DATA PRrDonQG3VE/6sf9Tq/b6Y7xkqWoGYybbcBZZ7sFiGiPAVdx1Gp1OoN4HIYuNMx+hiO6YnMdJK1eKXVsd4Aytpudbhz120GvNxo0
# DATA u9FWC6h2q90PWmF7qzMetPtbo34/iDq9GDDTbfe70fZg0NoOo44LCd1zNxQhvAaS7navDCXNXqsDs28321vB9lYYdMJW0I+7/VZ/
# DATA AEvSG8fb290+4Kc9agOoYTceNaOwH8POguUCuioBJFsDwXa/lESiMG6Go/Z2bxyOg7CzFfTC5lYfaGGwNWo2B/1RqxWPxmGv346a
# DATA zWCruQWkGjYHg9FoMNiGze1CAKoygEDHRcuhgB3X65aAEXSa4aAXdLsAR6/ZHg3i9ihqb0WDIArGnWAEzzrbze12Kxy0BoCYXjuK
# DATA orjfGsQDQO2gAMbiF6Ngto4quq1uuwSGdtQbd0ajUdDv9cNmcxuwP253B+1x2GqOu93xVi+MB8GgOdjeHo/Ho+1gu7092OpudWDF
# DATA mu1+24WBbt8bg5ZzA3b0Omw0+80y+hwPRu1Wa3u83R0PWs3tON6CxYc9EXQ7LaCEsNPdCoBpAbPd3traiuNxpzeO4KXuONoawx4u
# DATA gSQDq2sdFN3WVhlxxrDEvXF/e9SJogEgfXsAXHLcHfR6IWyf1mjQ3x63ghZwkFYPWWs83mo2w624i4sZBd01UAxDYGaT9HINNEBp
# DATA 26WU2uqPxtvjXi9uBlE8ArwPtrZGwDejTtgM+qPudtzq9YCHjKImkOp2vNUfdJv9oDcatcIgbjVdcEjhH0pSZrK8Xbdvu72yBYq2
# DATA oxYwhrAF/4P92YWt2Y173WAc93sDEIGtCHjreLvViwdRGEXt1la83W22tjqDdivejnKwKNN4DbmiUtMsAWIA9DECHtEM2+NW1OvB
# DATA /8bjXjduN5sj2ExNvPqtGQL3aG6F7bDd74Sjzmi7OwC1qQW7OUevXL50SAJ9HTJaZWQC26ELg3e2w7DXicPtPvD2VhNlPGyNZrcb
# DATA jnohgNru98ZNgG1r3NmKgbF3wgFeRZdnprbdtU7adWF5S7l6G6VsDAOHAcw2aHfC/nY3CoBXDvpRvN2DjdsHAd/td4PtDki7PrC+
# DATA GDnJVhy2eusBGZqLLNegBrhCGc1uN1tBMw62tlrBqNttAUMLgTZ6LfhhuzcKW4ARoNHRFjAYYGtBOG72wz7oIG1g8EjG94AUpWhj
# DATA r2P2vU4Zh2t1t5s9QEc8CoGA+xHI4XYL+CtIm7DdGvUBbdv9Zh+gA1ENKtw4RKjjbmvQbsJGumepTAXDdVTcafbK9CRgH7A7gIBB
# DATA WQy6AVDNAIXbIALGtj1oApvtRoNxACw+HrSCqLvV2x5twXKGY8DXKBjdA9L8HmmISkevVCDD/3VgM/UGQRe29lYQg8402oriXr8H
# DATA xNwZR+0RQNXuNSPQXkfNMIx623EQNLeBvsO+C85yslYad7f6ZXyltT0AogCBC8J11Gr3gGzCMOzE0Rjk0qAZjrdAhQQCGXejdhyM
# DATA trcjaNkBkTzqNwedHL2sxjfDy1WwiNaxWiCHMj0NBG6rA1u2F8ImClrj3hboPEHQb4XA9JvjcX8cbkXbAFW72wKNLtwGXTrc6rVg
# DATA X/WaeaWEvUSbsBbrlYIeqOBli7ENSwyLAWOFwRiETgA8btwG4b8dAPPo9APASht4Xbe5BbwVKDgGXW0QtcZAIlG8taGvPiBgNvhq
# DATA JyRG+nrNN+8SFTbaDZjMhnfn/eB3/76N/W8U8H+D+7/7oJ3l7f/W7+z/f+v6v59hrYhg5qtDFwtJeJPyv1g6KJlOV6Rw1P10PKYa
# DATA aUxPfpjiPYL31f3l6znVt3ixmKXqy+Uvkrn6jBfdTJKR+pqkv3lx4KvVMpno+sDBAv0U+ms8ndvfuWQw5iec7O2f4a0XZQ6zivf8
# DATA +Pjs4ASTMyrfzH7onxy8PNrbf316Nvzi4MWrg5PT4Zetb6DZwdEzavNDHz4N17XaO9r/4viEbjQnVy2eEFuMNqqfTmt/zC2Hn70+
# DATA evbiYHj6xR5w2d2KfQtI5UcbNe/54YuDU0xHqeQ3eIXzPEVVxW+2WyLvNC/7zdES7MuLK8Ziw3e0IUu3R07Up5wo0S0t21u58G3L
# DATA yxkop+YWIJxbI69XAQtPtTZGaClxlODvjnVME7IENN9pWTBK9ITEgHO+W6YU/i5+MvyoPVaVmvdy72fDk72vsLR83y2iQY9wweFZ
# DATA O/cod7IsquJiq7qGWJk7ikOAo+pUxJDIED1XV5yM+HKTOhG4LlMnt5VYncq7sm0bcsSXGmBGtbosV94X4T18E6vblne8tUXpKlRr
# DATA Sv2n+unOpnX6Ab+fNzYv7J9qH9c+ragY6b1nHOT+AmFeApUuzoT5+kO8ISFW13lIoiaGfZZ0dWS1sqkO0VDuxTjhI2LL1Rw2L9YY
# DATA x9AKRnil9CLWI0oyQAfWc+TKMdUW1ymqefdVH1BnNw00qnRno6K7dtaRYcA7aRI+OrawX8FbfxHXozSdVE2n8Ks1E10qG0iFNp2g
# DATA kyXCrk1g/FitIu/QEFOaqswja/5P/NZ9i/FM38wnyzFO02W8MGeUhNdi0ZGZE2ajr3Vp78t5cpmqDJ4ve8htG/Es4uwdYMsP5hgf
# DATA mtuZyiBUC0XiMJnJw/OdTTzVg/1fMEj4vKyEMoJVxYd2VhGKjGd7Z3t+RSoo2hsDH+7v7X9x4NtygDaI+t5p39FewH5rtcecrH89
# DATA i9/O+d4QZ5a+XFVk1gPnxSJLV8phIqDMwnvX+qVcyGh0DBkrmIWgQLj8iJdzgZeHz6vMhvxPmB8JfSqIHRqVt3MQWqRcO2/KklRH
# DATA G5WN2nnrQrNFKg6l2Z1OaLlnABAo0E25mN4geJsV4M79Ln6G4er2rjJ1kgNVPWUavE2mq+muYvKGQz5YcDN/tLyI/y8Y23TaASuG
# DATA YU7KahIsqKaDOeNvHTpHauQB0jmsewWIr+YHGTaLg6kZi67A25Wf6RRCVWYCfbYc2iHhAFxBnj8CXqp1tkxTf4KZNi6V5GWdvm6B
# DATA 62RUF4F1yQIOjz/A6J32oL/1GFxJR4XxZcbWOTfsWR93jkVM4p54V2Ejlu7QFmFTxyr+JgxX0bU67ui6Unj1XL118eC+ej3LVvM5
# DATA ZaOqHaXgrtT+9SUsQ6dmcvHdZW05VI52q0ZzkPWthmShRReOu9VeuGPGulOyxyo9RU9V5SnZb7i2pHDrU4VcEkUd7ZRvSGP3g5mX
# DATA K2xFVWqemyqnVAA+lVNIGytHIq6eOSG6eQFrDD/Nb/8UNPzan4rS+aescX4DKmdNjo4+Qhw62EWgqGZOQdZaWORiFRqJiDJSW2Rz
# DATA 6B1AviXeAQ/TBfZgqsd8W7hVzqwLNyYnVbljhgVzsjM5d7hUcDX9H/tOI6QDxbC/JRxYKM/shmw1dYd3dEAmAFW3AylMrIRH8DGm
# DATA rXVcFLeCJYu4UrwklAFbq0tZMimb6MjBd7j6OyzC6PS8rs7Ep3V0kTM6Wy4HeN6Vmz1y2ZikPRar9NhngBwOr7fxnbI05L66qiiJ
# DATA NAm7cpGwb6cXXfGXrRaSFFinyFUziD9zi7yCQM3L+NX9fMB1uCCeHIbgRykXUcN9UHFEjLCaj3a1wNGYuP88c1Hb44vF17Aep+ci
# DATA C9KXX9rimFrzkZVaod683H+JkLv0biG30Ka8UtR6kldXM07xvlLAnXXR6Rri19ftFcgG2Jc5zyFTv4fITPFo/VJJ8m2hA9xE1iuw
# DATA CZQvqs4aS61ub1CrKY1eyxfHkFKIBoY19c/MkW5ZSdyjH38sM1cw7OAYd8Xl1+cQXdCd43eSMs3p9bTYVYtW1FrX8u1VFbg+gipa
# DATA /3QUR1FO67eU6pzdKGfGc7ZjvgLfPUZkHfRXsBFsi06MYRw0Igdfhe+5RHPrfLBzUWIQOkYgbYP1Jp+jHKlhRLmQr8j8++uKq64X
# DATA Ogp3JdLnF4mcxGdPbWPU74pVJEPWNbla+bpkH6ADt/E5/AePL9O+T0c/303Sxme4zofHVe67Vmo5AEnlDAfl+sobDqK5P0LmHbjT
# DATA zApiT6mAcmaZZiGuYTZ0SiaBw/Ppgt3KYofNIMnANrBMEcPkClIVB4GK5cdqgQ3KA9IVOw9xtTOYA4ir2/wiZjlHBHdKIpK7L3U5
# DATA 8DMwG6XSr36xIaV7tZfRPFGil7GHNUaeVMw4DV155Jtv8j8/zgOB14wXSFTwWMmfdEHhYo1wYaE8fku+epoZN6kxZakbOm6G2qzb
# DATA Fa1qns6ris/V1nF3/ZrD5tVVTcXnWqWaRfGiTKaEAQgpuxreQyIlXS3nKzo3YAiz9gAN8zuKdG/WUG6pDJATjg+JgrxXazZO+aAR
# DATA AXMWLA7hl2pRn8OGRG91/ogQqo8YsfB3HW2h7oMg6HbhT9mxHMzupyXH9+s2glzpYvFtzen4tyoxMrTKFnGWVRlvuIFJ5caKCgTV
# DATA blNX1BahwYJCV23DRX3IPnvQdUe9fFurhl7yc/aYgPkJR6LYc0gFUbBxQ6auXF/axZZ/U0ScEVN4Iy+j8jwB+n67Q/9Frt1sXqhu
# DATA 2H6hB3gEKphdxugdtyVZHV9w60la0hw6UlBgEE3paVy/nKNcYqdQe3svrfNWa0e1Mu3MLQu6YIX2UD7RnxroQOACG6y/1DQ7odid
# DATA 2D/O25USDU6RSc6A0e4U1Hd1T18enJweHh+pgbmyR4N9oo9x9UmvUkiMoxnqtxKzQsvFnFFnWXPfyoRzMcF3Bz3GiHsMK7TdxPZT
# DATA RSJ4szZV2lDnmZwqoGsW2CEcIkNTVsVZ9e8bU+RwEsTI+j2WTGx7V7siMZ/GeCN3VKd5t+TOWlPXrXmsCw0LPt5VCh1oJi623o7D
# DATA 2+/uFUCO66t2d2dtvKp12wNOsk7vYIhR3euE7Ge23G3rS90Vz5NyyAUXgFr/R7r4LXeB7ll7+y2bhE9tWwaQ9ex+1lFzXiM41Y2Q
# DATA 1FptEfYXiOwYMltkKaZ8NoZXiW9hDX9S5G0Zm6pzjaZHmL90IxuXOVpUDVTWHW8UZ/7mbbPJkS7TZk0doEeKQHNSTV2cpPtlE/ie
# DATA q79EUwL7uNeT033KwDXdAOKsdfceKoxTOAFuGpeFdNbWX3w0Gi7jWawuu/Fyt64WfQ76IPW97gZVftL1NKgzgPrcn30YsOQMIJfg
# DATA egUqVry45kJbUYAZIZEFdMOXSnE+JY5ksEtv5aobqoeZ602SlHCHPfUlh4GuYAB4QdeFpRpTEc2lyWEyJNIoKV+UX+uq7RO8v36c
# DATA 6HvrSSHGXKOAOAyVA1NJSEiZ+BnD8uPk7W6lIQbeJkZBksWutYFq6ynrN3Tm6JrjBk6RRw4TUnz7Me9pJ06367bXTU21f7Xl7i2d
# DATA kGb67L3qobxoh9CmkCbaPTF+KL2pmZ40KDNNOY3e0bfGwcHPDk9hS8g3EOEHL1+dfX13T4mVwpMf+nszumvJCn7j9U3z1WiSZFe0
# DATA DTKU9WYPqPtFr5KspLv5Ig3BSsHD+FQ+ZAlbJl4BU+Ar/XwVXFKJHVj8QdL0ymb/mzCj+xkSUIo67l7Cm7geCuG+7ILof11WVVof
# DATA Ayev6XB9gQSnWR5N5oncXmHuUfnI5iTW7wq5+k2kZ6eyjNn+j8a5+FCUdw9IA1moZNqVVILh5MjGYrpcxNZmsn0Nruqx1pMhREIb
# DATA 3nnd8eDaaUr0gg7Xg2lZ+60UHkjnitbs0gFoHVA9NYwRVOpa73qgYEC+hsG9jQlLj24twd9HN0ea+nbw8IIUmz9Q2kBVM9CIpGoR
# DATA hEBDlmRt6boDokZPyl9lnFvvOsZ8oRO74AGXLFBaLzWVNCHLQNNVD1hf5S+WRswgsVpce7gQBtPm/yJHDPKpt99//n+r1Sue/2+1
# DATA +r/L//8+/m1sbJzEWKHKz1ZzurAmjqzKyJzDLbWsA3QKYEJoBI1DVDbGq4l9N+096f6Urv8tkvRXI9Fn9C+3+iP6XD3v5ODV8enh
# DATA 2fHJIWW683kkKQGD/obLq3DRSNInk3S5BJP+ibnAVpeJKfyUv7ZpfR/FyjJOfyWP831PUtDAyqDKPyi5xYU74zI3989VVcIp/pIf
# DATA hn6Hnu88vnGRkGrh82q5nGc7T55cgi6yGqFXXA93kpvEnTNZA+ajumA47rzDl3ufY/3B3DkI8SPtnDc3t4PNMSf/1LxnB3vPXhwe
# DATA YQ48xXBVoGWeZglVU9K3Jpjsv8rvV5xr5QrRYHPZteRL/36Fgr+qEHq+1UKa7ehmCgzYYcFkiCW5q7ylMJ08XVLGRfGmF13Cx7rX
# DATA iF5DcPl9K5yg07QxCoQPuWDkYcQ3NebjDgqvVvTBdEFqqNUj313AcD5wE45z42rVAuQEFuEsuMxMBdFPCs+fkTVtmnjFexStNx55
# DATA PUO6uKTAl7lWosGdyEWWVu3hG/SensMUpFjb2L1vkIs92rRENepsFnSuF7FQkBV97XJ5g9OFo9zzduQZmDsfZStandcu7AUFwPPF
# DATA li8vqeibjJSwUzoPvDVLOsjFm8Hcs3iX86eQjEDTAc1SsppwJLoy2JqVH0yylKmdLNBMXGLwexJkcdbI9bp3nYI9GGRvsOdnVHwQ
# DATA PTfcAZ49o/egI//nmKHMv0fYcTwZu52Vr2Dp3DiB3sWHPC3B3kVJcS1VwdLaOJhajydhknDZQDGH7ma88rlWsz1jEx37U5S1s+YG
# DATA 0NK1L7v1cy085+bLhRtN45fUER5Ce/VjVILrJKaHrArncvtQ6+VbHzpNhFMzXOdWcv3rJknpxjSF6WKcoGpdgqO6+vGu38w7cs+4
# DATA tKVyGRDTE+0UNI0goiQaUO5Be4/MXTLk+Ni1tIbGYjWrnktBSyzSh9O7qHMKmDh1w2C+xAugZbr8I0ZK1EcGZXcK6n6nWTeA15ws
# DATA FDVitoygNeXhdB+fiCNUD0sCawzP0EEVR5me8ySZJks3N9PKMM+PDSBZK8hL4raRVR8h3wfbiHNH1c17fN8WXzLqhGalGUdmzXRu
# DATA k3gS8VEovI0A3tzh9znmK2NhLcIhSy1l0idUvl5Ir6LqLAZcWFEXMndSpNRSsywqXD53uUhXdH+CmhkMYV/5p17Ud2fL2GA6Yt5j
# DATA /gKZd+8aRHt3mFj8MXXuguOsiO7dvfCwapVe5BqfUlb3TRzPBTi8/ACYqdo39July+Q3EWK23SzgwkGxIk5rSMu2loTGzD2qQH5n
# DATA 6wUnbnhfJrfujxngg/kJr+Q+AququuoCOUnCPkL7ttj8ynHqpyo7bqdDa1jWX+Lr3iNtp6GjkC5TjfCgHutTU9HyKzXrAnXNyREA
# DATA XNedByGPcmBrUlQDGJrUvbucmdLtyo4blsigQu+T8t2mKp0ugXOGub3nMjxrSDrMhzb7fSxO56mJMYlzH6WrGVmajidSGjh6b8nG
# DATA NsNbWjAfNsb75kAQ3oNS3sxr8al0jF3JKRo7+nDd0Qln31qxV37j/K7+ya7e9DtlJTlPtMwUFAHjwc0T7awXjuyJ3QW7GVl/vFi4
# DATA 3t4RtHtzbzjSNQNKuPiDl6D/0NfibQzvI8o2MSLBtkwUT2K0aZ8CT/GpCG9dscM5ECGlDkrtelfXK6zuYkp1ePXS1HI6Gy/pJ7t+
# DATA 63FBSkuPONUfy8KWsjysppg1kVmH6WrC1+ehE35yqxTbZLlucbi/cWUfFxVAfiew39neGW0qCzE81dWD6dZ0xWBzlFKpfRfX+rcu
# DATA wmubRN+moC/LHoxr8lVMu8pyXdMeWa1VnpcVYOt1ZUM+4MtWktotiysuYXVXG30hmf2/nnNYF2n4LY7xQP2X9qDVcf2/zUFv0Pqd
# DATA //d78v9+KVFVnQ8onEMu8mKnq9j+qLCAhc4M7j5/b65uy73u37r/CuywV2Byv13jDbZ8v1Kvxa4/wQedSW2Vs1zsddjNl6GwEqP5
# DATA 3jXSdO8/yEyJSVer2RvyvS2BJ06C6SgKdpwjCpa1V8MaGfkILUOkFEHqzz1yxM9LKmSokDeHqpbBJfCjDGwfpfzI5c00HxMls9LZ
# DATA LS2fGjxRhVn4MpCioj+BxS19T/PHTXZSrO/CymaVqzU5yZArAtAJAuexUB4/hznep06+/y/vf8m1vVUh77+DP//y4S8//Pn7fxTK
# DATA 3Hz/6/d/i1fYv/8HLASuK3kI/Jl10C93BbVc/mmfqTPP5HzqI8rM3z04A6o1LjOg0uNYgPzXD8yAEqdJO30XnFcorftixw+ISAMk
# DATA UCYNnhN/NhcJBbIUdAUn3yS0muMCg3JgruqzhKDkRM8sxBXTg+YJOt6QZs4ZH+495TgK/0zOCMGd48PkgC3Bpk+D04UyyczOgk4X
# DATA dku80SFZWg3lhwfPAr7/vxReuZ47Yf3XH/6CSAorucMnLP/+4S+oJvyH/wSP/57Kz/8jvPRPfGSwpIC+EIsFIh1DQEsAmJu6U5YJ
# DATA KJhG/S4STrCYwoe7B2H+L1h4/tdI5O//FqgGYfk1l8XHsvRAKVZheqx3//4fYSp/Cd//ai28RDIAYd1EFgj28xzcF+UZYXLd2dgK
# DATA LL3To9xtvoNNfLcJ9sjq7eY77PCuAZy7cfmLSi4da65cGON7glhWzzvvGEpd9+9CDcbDVApWjAkb0MV5tATqZJL1kI0J53zvY7Is
# DATA bW4ECwHL8Kv3//Thr0t28d9UamXnrtbcuf5IdPy+RMMqfDV7/kS8mZ6+cJMdGN92asxo/+b938OXX374cx//4AcgM5jdvTzr8cde
# DATA XIhNFQC8Le1/sPe23W1l15lgPvNXXMm9cnFVIERKKlUZKlQ1S2JVMZZIDUm5qkwhGBAARbhAAMEFRNE013LiZNJZ8XSSnvnQa2b1
# DATA ZLJmvs5alYqdOLbL/gvSX5hfMme/nHP2ebkXl5Sq3NMdd7pE3HvueT9777Nfnh1HANC2wMJK8E9tCbv0qNWR+psEz9rXOFDKDkGP
# DATA 1dh/+vI36v99WWGtkRRjchek39g3csnUvMbeKMHVE89DxFp6TjT94Lq1X6gDcJPZZ36zPzkdA0W/iUfiZnAY8HOamcPZ5FRdiTr6
# DATA k85iNmJySl14y5wS8RVJJ1ROzz4QGJznooDsaoQYOeLPmRD/5OU/q7//7uXXiZrhX2D6kZ9jFhDYib95+cvk4+H8k8WhH8BdrKcU
# DATA Y6AYV0TkyiSCAxY5oNeI4KDB1G7cuH2l88KbAQbwk5JNwiKgFkh0uIpa0948FPuchD5A8rKmL/GVyIwrIr+VcWot4UeRUf49MsSf
# DATA 8yJRThXOgZKohaIzos5MgrUqephQrW4ohe7ugRS92r4RlVhTq4AzHcBvToHLBwwSvtUCeehAy0JtHLuWnEA44Y2LrKHtrMf5jRv4
# DATA 0omK4Y4YqQQzsKLgYd5pQcSLh5F9V4WJ9aZw6Jp650WPJDSBW7LpblANbIEWLc4OVaN/mALyxhihaZxyK6qXWnwqt6Cb0EXxjTMC
# DATA QmGgyXNetDk/qPlskjO5QGkgLd1bfxuKMIq+yjPj0AqSzVRxkOJgP1LKn58KbDIc1RJ3AEfq5DE5cmelWkDvFlQTSqWRUf8n7PWf
# DATA qoH8DYgPSr4LRU/16CtFVn6KfOiX3pSA+Kq+evWX4ijCQ+dqhPTGwC4Oj846HCfLQGNyzwwjV2sxqiooJnufbKyqQjG6JwTvr9RK
# DATA EmlXRD4tClymDqazppIf33CYPVov0OdicVI7oVh3k5lVlHu3iBcU7+KXX0UHr8YNa/UfUK74TQKZtoBkqge/ffmvQm4AGpU7ds6K
# DATA Af0smjs6lZqIjA9ZJTiaD/NO9zCfjBZzdkZPGw10j8K3AHSZF8Tyax5aMxACGBYgcAI0qEB1AUxdaFCIVLtDzReLn7/D7f+zJDqx
# DATA v0ij49IjyCs1DbztK2BikH9MHaW/ggxodJwu1Ti2CDprL8Yd7HPkRBGDJkiNTsLL08rijP56Mgt3efCxhm2I+iEUz7wiGk5FS4Rb
# DATA XdYxJ9e4o+G506VDPVAOIIy+u5gqdMAkh65n7fYlDh8SGCOnADX8OTCHl/8EB01QUENzv4YbDR5LLcIUXmiIwSF1LMKZEAOz6bSD
# DATA NZUVRde1oJ6rLy/fZ/5cjfqfiMG++p/U379cstIW0kl0WaJoaKdKcSvw1K86REyqOQVX0Xe15Wv8n2FZ4U6mlvXPSTNDh/YK3AbH
# DATA JmUoofe0IcrEHF32yTblGv8L9l7JQ7+T3B8piW3Ys0ZQ0GDn6EJHbTGTvWedIfpOKSPTs3qYRN3RaHJKOkB/4up6Ks1tv218Utl1
# DATA db194djydd/tiTSPcMOhtwJfFLjlCu5MmJXxn/C0/QucrqKjpwU18IRoOS2vBOty7ovQ5E6x4QifSkqY5ObdTs4SOh4a/VSfoYv4
# DATA subd54N+jZT77opev379PvQI10ad80V3hJS+z/cU9pIfa9vG/LgLGguObiPHRUtdwXji8gQDPsW5Xi0eUSgL4PHXTgrFUC96GIxS
# DATA 9OMSrBcrVQSv/02qMO5TMO1vtSQ0UqnUoVG68Af6eViBkwj4u6+pZLD5SOWp+2fMhQoaSXXkKiioigSWywBEFbKiQv8QMBOJFQdb
# DATA gSvFhPXY02LFjRKYJz9xvNuixf1OWWpKOFaatuZB8xYqCWrp4WhySIkQ6OpT4AFDDLIi7JQ3E5dlnK1ljNOVVQJwLK50JS5gwqbV
# DATA YpxhDfzg0qLa70VM8wUWur/7Q2BmYO2WJkae3JpLB1Esh1zmKC4RUC4hnHy7GbzJ98aJotWaRzwpqMAkrSIhtjl+eCny2TcZXjvv
# DATA Piv3GTIG0Wr1WR17+vvIRe6q28pKaj+4asNCVWfVwto39Kpp0HXAL31P2ubIJhEaZ1ok1/+AqiDTdtQvWat5xZIR/h+EDptnQT52
# DATA 7hUcFdOpZhwcxU+hHijV48nYyaFPIBKxWr+kOj9HO/+W20E75LrtaWW5P3FaPRmZt5jbpz8z+vSGzMVTI+KHsLsMRQp4r1830YDC
# DATA mlkUJyfJ4bhxuADUloLq80FhPfqm5s+MucLqiQmqjuWz1xA2dQloSN6hBYAizF6xTTxRYU9powAqEn6fLfHeJWa0d5arG83mC3W/
# DATA W7+iz6GTzej34f8H4d9rfv63tTu37/yb/9+35P+3P+uOczqU6kJLObAUI4P4n5xjHECbMJipG6wN9lZ0CiTnyWJOZRFXRBUBn/Hu
# DATA KK+e+q03mZ69flK34TPVefNr3p1XjyTXqd5mIxC5CXnGfQZuzGCZxf7wMxxRYsuhmqUOfy3G+LebQg4OMuVlGStGOYfAKjjseIvu
# DATA oC5NyVoWDYZhYxSp1kOllG1iVF62MyA9+IcZ24gnMJ67LTHTf6JogI5VUNwbVkfJkj1QXiWPDHkgmdfSQasT2Uj6w+6z8UQJ1j3S
# DATA eSjZGWFn5pMkP56cmo2CRA43CkqzC+4JBZDhjmHbt/qYLE/4qp5MprQ7nZhEBnDEKaQcX/Iuo5PguOoH+qZl3T8blGnIvCxFmfNn
# DATA o4pWAbxF/pS9R/4VDHluqhM9MsqGsDR5T9iD/1tdFv4VNGxBQ2gCBDcV160tmtZHpxPScEc2Ztntj5kmOGKIKNkJ9Bi3Xq/XpfYx
# DATA ax8FtwrSZ3/tu12o69jL37nOFdBnAxWrbmDzThcBLKTXMB8Ik5dPbjKbvK8Dm7Nm3YfriY1tYJxjMUHkmqE+Rkjz7ryx19l6tPNg
# DATA s0ZIx/MOvLM+s1DwD5O1iWKLxdD04NTGXyvSAjfvCd5tB+pXlR3zv+Et9Us1j+pKSvfOX6GPzW9Bh/Q7sC/Dsqhr6K/VzAZ38t+8
# DATA +inZ3+H2/S/kh4gG+1+/+o+pCwTZ4bnmqyrPtuNkkcKjtGn3I8CBUixIMyH45xT1qvwz+TFMz/o6Jmh8ru5aoNbl2VAP8IpJcBP6
# DATA qfrtJwGJ96tpdalqQvOeOgJD7hTKdeM5xIN7ANkL0KkIV9mBeoLa3hqXj0Nhc1YB2CNHE1Cra6KTM4kL5EdsyFUg8n7ae7j9PXc/
# DATA Gd2pKbK7+XFYxLx9sLVb8nZv575Xf6HGtTqBhG2HVOlL2HS/kluSbORiU8YdCUv6R9RLPqJT9c47ZOAoPDyXGNg/qP1Oyp1/xCH9
# DATA Inn150TUwCW3fEDqOKH39z+z/66eCPhIUTq0N4MC6VfgwasekctbTTRwd00JEF4rv0wgf4dx8uhOp6Ozjkvt6B+Iy8KLvMNO9SUF
# DATA izQL8oagHDEBHdIkJ0sDlT+gc9yuw/Odzu6Dne2Hn6uzir/U9tq8v7+zax5s73y08/DhzqcMpiovoXw+VLEjPB22TcfKWHPOvDjq
# DATA qIk0nWIS0a4n+glRh7azw0OCrC1epiImSaIiIkrxNFOXpbm/JC9BdPX5NbsbwK4AAsy+TkB6qbiQIRy3WlzRuPYioHexWYUpJ2w+
# DATA +9YOV08AIThgW+TR78/HShRXUVXeGynp0mmZY3jMlYL9FYXmAwTazrAvQdyD6IJQryZ2ExkWKR0wqV4GfW6G63Zm0kZ7QxvdMbpz
# DATA eSvMGBoMz6wtrTdR30dWhLqW1sk8UVY0o5RKNprCBSU3nwSDzAEOusZjAADaiM+II9FFR0GOVU5vmQl7vVIdjnVLjGQlqFq9CupW
# DATA z2TlzmLqM+epTitINP9JUch/RAkQXQd12/C5FhjDXZJJ+c7eOPwx4jzbTtqZZjssRNPA1ARzaEKIoARtqsVYY732U0OBBl4EEhlT
# DATA zM8q8pwSypBKfE3WiEQxJrAh/JocqK3ZBLkKuu7/EzoYoi8hit4YSxKKzHXqYR2cYfmvFFCaSe7CJwcp6Av2+KFxS2XM5c6xuhbq
# DATA W5yJpwVS4XId4anNhdXcZ4EMjO/wobpnA+4F37vpI7SiNW9SDhp6QkFH2pMeLj7uTVFV0IAuov1RTTt1saRd/mahZkFbqeH3VF2W
# DATA TyezvvmtbhLLV+5vbTzFn0rliWvqQsbxNayoEgf+jDzgiUH8BDnCbxJcSCWIcNwSiOqv/hJNTv9afAE1IGNWZVGrQd8xVk8vU52H
# DATA B3sB/vqTxQCQXuHPo1n32YlNo+KACxUtBeMVaZw0VYC9UjRWDAZIdgbj5zVQyXLybglQ88XgjJ+aqmNRad256jxEps3SP6590By8
# DATA gBU5SJ7O229lH8A+sKE2qkaOnoHXN1qNG/8ulWQU0mUPQMld41oJJQikqMYjj67CCwKsgyQBpjyFjCadJnQfaEjLbEVd2dGo+yxv
# DATA YZUl9gSuH/7RmZB1ImTMrvJW2AC/cqB21ecmNby62IIKHFCilfADibrxv7nO8WiAtPUaLMZ96axypAPz0IEDP3XALsTRZphgBFwJ
# DATA NOQico4a1NGg8HdFh4IvxoQDJsPwwNDF4Y6Hw3E/xcuBeK/B4KAE3ELpd0ESdu9btB3AzKWYFtRqAuKrZ0Yp8sY30+zgVtt/sta+
# DATA 8tg5wgIiiM5pLBfNc6rpojmbpL7kSN9NZryyIgVOFdH2KH3598xBwIn9Z8h/WWT9FagEFCEiwfYXie5FQle+uBfi9rPh+IWTrIj2
# DATA Gw5LbmJ8wbt4Opu8OCMjDp0mh9XUky/UwrfSXrffP0ut9tBQiNoH710TyXEbq+3MJRFUHVGJ2gdBWbbTg8Ycuoq3Kr4xGU7IKko7
# DATA p2O1byYIwk4frriYbiAHL8aWmIxj1ISHx4TEkJAt6dqoe6X/wvAMqPl9kTbLRYbj3QGzRgG8uCZNr4eWzsGknGR/XHua38AcDjN0
# DATA Qniav5XVDv74nqK4tXtZAIAqfHpoPJySE/9RHAEXgKaOHt1C5Ej6+3ab6GbMDqouFCjTrQm367GEFdJUSydkRGoq8I4A6gM8gwi1
# DATA JIS9JK8SytdIjOw7Di6oOGDcF9UZJB3peUrx1FQJPOK/dU3nuqYwp5MbIggoNUcUKih7Qt9H3KbGKKXyhFIVyDXOURuMVbmIBdjz
# DATA t4yfUAM3DTSQJav+wwtPRYPzqFEJ4UcW7h2ZIzN3dOK8U5fLT/8AohHoSEDO+TmKwb8AiRdF3a9RWfJzevIVyMS/Q4+brxRV+hv1
# DATA 9DcoOs0GEOkzIApyT17FkWrBVZwCjlAtat68+uu0GFLRJI0FWKh6IpSLwW2DBCtj3rAMBNh4y2pFzZFUj/meBJWbDFli91NepyBL
# DATA VajiR4HMsHHsnqzyQLXVRgxgo48N8uNhRvsGpwXFJrD5II0a/FV8/jlC7oT0tp55wWjv3nnnneIGMJ3AhVwR1XudH7Y/1HFMZj2Y
# DATA ejTlXEdWbSU+K0bbwaKYbmj8HMHzwMsDr0N1m1PGpnNcsCcvliAxAj7k4HSEvy27GYVAe6bOA/rLASc+sHsNbRa2Q3CvxQ+07s4T
# DATA 1pipEDoeTjJxMAKP9SRwLb9rwx6K8MPZZIx6HZpRdfudU075PCLXFwTr8DzBNUV9bib+QF9DYUnQo1FoEDWx4yu5NmzKHvnTr1+k
# DATA wjkGlxIlj2BZqS9w64Cu2NxSbTdQq9pdRRxtgJih7rMGH9uN5B7BQvqE2tupp/yJfPmdZP94oDhuPk/0roPT1F3MjyezoTp1w+cD
# DATA Dp8dD06hU/f4UkY5sch6OwVY4flkEmaOOdJG1uG4qAuoD5wNnyGKcMs9XrggwhZkwlNp3euCrvm+TJHxA+PFThysrrcJ9ldf5Yqu
# DATA hXR9MndB1aLuavS+57ggRemMuNHams5VM01atwsXXtMuf/EWLZbR+ZsDp3wbQyugWn1IwbKFvQKCziiY5qFB/CX6YTF0Uz5IBBWp
# DATA GOYP1a5fxVBqq+fjxygAMuAlP1KHwwuJtpXYE1TnIA1xpqC5o7TOKeN0LzXFAY9FOI486TQY1EzxQGCMSctxb8COZSLUwvWaY5eI
# DATA GhTVY2WvyfRGagNKNGTmUMlCs+lkxD6N+EwtwCp6cyzYSdaBl5UaRB3bEcHuPOA091q5Vk9uCI0hGHiGPXShYJQf9z26n+9pMokF
# DATA 2l6bSDpD8ivDGGiskt62jeITMR1NkEoJFdcAhVoVrx3yIMYeF0xoFeFTAYqh2znQfuuHk8moJhEP+W8a9N6cVsEQDk4bp2cbtgoK
# DATA NUi8m4luHj9rojOSkmcGU/ijRttIWqR1gL2xSbsf0Gt/n8+4C00zGDvgnEecXwhZAzoJxJAFaPhpEWc1daW9wdv6I18M9KQZ5P3B
# DATA yQIZwMo5lT9hkrDKbTfOTkZp2L9aSQWYvLQxfwGHgVwpcNzo7u2XyILMySV+OpFxBD4HMJ1GbzAAR6vQ8KR1wq4Jqg5OVZ2TgeKV
# DATA +gH4hKCMKn8DU+HfwzFC3cpH5HKpOMVscNodjRht/AZ/O5pMpofd3heyPtBfd2YDmkXHaGt011bcIQe+mn5jU1GeTTEqVbZtWAkc
# DATA KmA6NUoA7BTia6q2gFxrVTfM/B/qguZrgeRFzFyyTFtwjUN1tSoFGmwXUgR8UuhKBvAPf21dqey6OHcD9AOIdB1TtNlPjOUJJhro
# DATA sxZ1kNiPJov+0aiL6KTpsx4Qgqyia9jPCbQLdfiAC2XA3n6LJuB/TPYf7hUMSi31ZNY3Bhi2ZFYwllrDk96alafEfmFmBDIt5PNB
# DATA F+1xcDPod0fqy9ebgZ+QXxFYLv4UbulwjffHr52mTJdccxn0eU+9e6SjK0w/zfhrznky43MOU1Y6H9guIh2JgS8f9/+O1v0vCSwK
# DATA R/zJ/v7jPYDCgT9Wcfw/R8sbwpxIG82XHqKO3hxg/P85Oln9zMQSFU9eAQQfjLXi8lZbXdCWfMU2qq/L1var0A715au/8LuNdjok
# DATA lYKewc+aIatmY9MPXw8Q2SGPKYvenTu3WQR4MeueRRuRtJpkcfl7SVNbVJhbe9c2pwGZ7U5sFW5kMlOIdcAl80vrNcO28BM9jL3N
# DATA hx/t7W9uPOzgjus83tnd19IaVym7QWcs0mIt7LSed/tA5v1wXnnj1mdNy27ecD5Ri77LRbSU5pzR0o6GRxpdVP22qx0LrwVhTsSQ
# DATA fMij42xKsn93p0NcCZC/7Q6u23124eNgYHVo3bpdzX3o78nY++qvk43HW3XnZAEwECMFfZl8ppoMnMssNhA7l7leIrGtATNStqfw
# DATA dg+DqGoiov7b+YtVemHdE/6F0ZyEc4KhhL+W1JUpIdHXPY8H8ADd3QFDe3ftUgOw/VcfVuljlMqbmOv8uDsji8wSPyZ2Y4z5JKGs
# DATA 5tyRIm4kUCv50vhkRGRDxzhiX0j3y+srvChtb/VW4MCBBd5X9pJnB9BEWykdjMkIJqNmfDkcdw07epJrGcnROm1U8AczvvXRqVzx
# DATA osisU4mYAFnpkxmm0DhI1dgP1tqX60vQmpxlWKsHNMywLl5J8mgBwsUlMzeeQE2mK6+XzEnZAIUEQAvkTstB+EXbmYzyThkxa7mc
# DATA 8Z8tElrc0FPq09RIXv4Dih5/id6XX4Jt+hdYnMLIyWFM+9sAku7X+Ck9Z8H1S374KwMtR1PiXbnUQ7SBwEtaplTPgr2ntcxsuHcW
# DATA I5w7YnssBD2cov8Ho87/TE4N+SYjjpx11if/IMECgNgvpsKzjx6QcyGfuFUHQHhJrnv6HhLXD2c1vBavTd4BX2WKZ8plIgh1O0dN
# DATA DN76KQIAAcy1phGpWFPecFI1deqJ+i+4/9P2b9q7uqt1IY1yMzm/wPSXcJsyP0nB0kwOQLk4PQbo8ab6g7QBiBZLA+Fu0Y/sQmCb
# DATA l1yQXcGiFr+GxW8jMnkQSzBW2PVF4nJR13M9XCJmkhHN+iYMXsydloVkruNUllQxPIqN4VrLrzsmrUExZ2K8oGpUFkEVH/EKpJ6h
# DATA MmxZqOzcDlwEhpOgN6qLJb0p6pEG+4dPP8SOtYKqSWDcgI613J1Afg1HR+pvsMjwlcHlCtfilJ1TS4UyA67Quem8w5b1aUujiW2l
# DATA i6eGURJaaVcVrY6VV0JgoXpaaVWW3XLQ/FimM7wPxchK6tmwDxjTinW7UYuAmcqMM0Rw5TqAMGxTJ1l7AWXw/KySH0w5wD2NZtl1
# DATA g+rla3ihZdNuNIMhVU86ghAczQb5cU1DTJje130ZrV5iPfXXygC4kAN1h+hsy9Un6umOV4mjgyNpuh15LTAEMYVA9R7aL9HbENGE
# DATA h+NGPphz9p9aynmjyOrhwlyh71PEVZGyp4KDGl44F9qiYJwRXfM4lnDM4/SNSQEMXq3kBpua5hyxQCYE43bVHrn5vDu7ORoeWrz3
# DATA m0pQSKsHJv1fRqtihAACav8ZxZ38IwWDGlSaQne9/Yd7Snr6L1JtQ8LSL/DOJeWwr7TLsfrvf5TwkDjH2o5xTr6YTXbEBI0T+V4S
# DATA l7VnUp323mAG6YBVGZ7/ZuHUIHvXfph8sRAwqmB0Gw1/NOh3zHY54E1QvqDl/ireYIgt4gYQSX1vaqrLG9IZc7Bf1tpyuJHtdFHe
# DATA pcj2Lhsj4K6JvdkWOZchWkhMlFNxOKFm6O55KdjNina5+T9AI8JNWqgpfmBwmtiL1ygu9Q7ieTUhj/53xrsXLsz25QFV2PbcgqEG
# DATA ZAeyJFeh7jZOOHnFyK//4vuiYeTjX6Cq92sI0NDXml+Vhojxkb5Hnmiuuy1HARTMtZNK88WZPQXL6PeBoaLtaBUHtwhGzLGYmnnL
# DATA vO3U0b5vkZl11FHxNeJ19pwxC8zKaN4XQOaW02AKSbOxD9I97oG7xR2L8iMcrE2jI7b6gwFYiVDsKd/vrGI0H3KzWeAvSii52Es6
# DATA C5eKtDWBP2hD+5mzV+BGCyyAI0bi28tHO3RWjvslvVxVj8Vx4cyxRjhTUxq+LbbbshCNhTcwqhDFejeCVdblSyL9/qD/GDYofgd8
# DATA wCtBVn61sVwhFEofLPGcqCdCahkeXVqAK1i1Xel+ykBwnqOqTq3wP5MFzdNJIEQ1IiWEmo6vq7DuXzJ2vgtiFxicrGEpMvLYgP03
# DATA WgjAzx39LJRkjxa7gt7eoNq0I4WQML0XWE9wP/FC6sPAjMv4p2DTXtaWwu69vrMKSvG8pfEvey/RB1MKTjVy1m+AJ8qSm4q4UAlX
# DATA KPDdNGgXgZJa6DXiy+aakV2NxxIH4Oj/3pR9B7qxbKOZWlnpUa5huYKCxXW21olaHX9ws65OVr2VSMIsfQfE9db4kKgac8ZRjxl4
# DATA WoF9r155cVxnlIKV8HQpKLPpvtfNKBqU3paiEWp6QNsfb21/1tneeLTZ+WRj75MsjMCIbFOH2iPWXKScW9Fo8KzbO7vUTGoDU2fe
# DATA mxYAdYSW06iGSzw0Qi11qM4du9LkLIsTDiKuFGfBiCs/8uFL71J3D9gEYxQwK3n1dyYKFQyNTnGjUf8KRRGpRNeadT8cg3M5ojL/
# DATA lygc/5n0ZihZTEcjaWyAjhEzbq9dZjr/r9O6qRi9H/DuQubyooCt2Eh2DSHa6SDV2La3jm9VVb5VYjuMmTIgRJFndY/ERBSjeLHH
# DATA bbv8GuMkJ2DX3lSfOazEAzqHRwemZFvOFOw9PV3kI5yFyihiwMu1UShleuybuPcqRdGtEio3snKxeABT1UXNZVnwLtauBJebg3nv
# DATA JtZ6Eypq9G+urUXqd8i2baPQ03woUdqwLYdhkW7axgLmHYC07hwuUHpHyLD1W+/eezq+hGIrEmeK3mWUSJWzRpHPFVKgaISpesH0
# DATA jg5caR+96xBrs4gu18wkCRjaHnpili2Ls9hQfvV0cMgwx4bG7zzY7GzcVyT+8cb+J0t8GbDNwFIYKt+cPQwfccdsQFCUc7uNwV4o
# DATA 7kJ8p7izBmVjQZtMk0Qg71KhqE6GQEux0ur6ee6CH7FhGpLRpWTH6Ye6DvQOjwueZKwXtyGq48Cx8QNpcczlTjTXefrR7s72fmdz
# DATA +0Hnwc6jja1tUDZK3wgx8scb25sPbTH9xqo/wHoP11wHl0M99CaRgrsAXEMRxyX+D+3Moa3Qgndp04MOXQXYn8AnKdjLa62qjgnu
# DATA nB2ke08+7Dx+8uHDrft6KnRDGFAbgk6EMmVR2NrBmOIbzLwcuEYvVPWPkeyh6ue0+3ywGoH8NpFvK0JQDfZqZOMIj4/ovuGC2uoo
# DATA ryMtwtGTd5iWdFTz3BdbxnGtmPQULHTgz9cORXP/7q07Pp1MIw6BdaQoSx3WQLtbJANGZMespP+ue6Vk/4XelTa3RKkXYXS0bnP+
# DATA cE3PQo2Vo9Iq1FtdWtGiG5ycjgd9p8FYgJLUmrlf1OPHJKs7ttR2Jg7CEvStK5OwGAFqr1yBSn2bZOI8Qs2aJbTswl1q3mYBCX2k
# DATA 8X8LFz5eGsJcC6gPrh052Ng8LgIZrLny+m0sX6hvgrO5xMq0X9RJDmJiV6P2AXo04a8MtxJ9H4u14lIrgapak3MKGNU9wLhfDjAW
# DATA kGkPjIekYBZe5glioSLemOvk7UOeTf2O4EnG87DohJJgZb6gesivrZVINyUy1hplJ5WBDmLYTbnY1l3MJ6kf7Pv63jCy3sIwIplm
# DATA lIdlCxqfMC+UCCvWY6sSUoQ8rNA9nRtu6R5fOT4jiD76yk3m/ot7RTcnDYXhKYpS686ndyvK0S38r7jxtBwjv2IEHEhH/6D0Dd4q
# DATA Ld93JYQ/GszmwyOgqbzJWzWH3snDkC3ZtoY8lDazJ/ZV3krrDF1SSGUtIcmsv6Bzqgpds2U1jxGnUDuNhD1Uu/C+rrIVNILRimhi
# DATA aHFHPU9tbLp8DFI7jtStaFKQGvoTEyPVmVeh7iO58N24wZ96ZAtnQjqNy2DjWnq0GI16x+AENB2cwJmazobPFYHDn1lhVGzE40T9
# DATA 5URNVvYt953fyeG1UwToGUPOpE9CMElTEYO4mN9lWC6mJPmbda3VqUAc4HJo/kIgwvkZt13IrzMCWMCwQ09JTxA+HTMk9+rM2Q1K
# DATA PrmijLCsoquJC0WzF7sJFwkCchnbFo6Le1kewGy/9C/MFcZ6rVWh/xGXVmrVxnDQA9cUyq16CKAR8KkvUH/ieWaKJvSPbCWevS4u
# DATA c1PFrtSt+3Q1sbuiFSwunC9fjFLR/TvJQ8SDo3QeixygViDTKPGJPJkuDtWIkie7DxPCjKdMsgzrRhi9aoZngzxvVNNKUbj+swEI
# DATA oCPKUDpmEsCblzzyCzFr+LMlkMmFkIVFZneu1svwNO5PFW+R9FHuCF0Xev1oc/rmo+2NTze+D4pU0I+pqaP4oZjeCZdFN5I5qLCK
# DATA MlQcUdFW5xEhkK75+9KO1/xlue91WKjteStUOlKRauBSGpvSpov2q+fQp6heL5Bv0Da7JOJ1DO7asDxTaQHydZTAmo+yAtd+n5bb
# DATA D9ohv/ZqQ0YCrukGtI3xPWzHvgN5JRHXxuLwoNFcnfDhzKIlsVBM8Hsv5gxzqTj3GdMBC8hk6gEvFArzAe8Q83jVZIFxIEeG4/7g
# DATA BSGOZLF51kM9nSmaYOF4PAdzmTac7GQe5pAE0JLYQ0vhdighIUMkOH0xg0zxKsJI7PC3g/4RK2Ywqym9IeeLGuS8P/T0O8gbFVaV
# DATA eaccK4aH6dWkaEOjlIOpGs7VmduaoxArv8t8QLQ4eo/vdKUD8Az0FIn8cc8dlGS1/kbo6DIXNZO9nFDwxgnhDDhhuuh4H80AWCPp
# DATA e2+RRYOmGm7h/LYdy7Ocx8gyb7gA7wnivqYGiak3WFWHdDaQoE39wTQ3Pw4Xw1Gfsa7U9QLVKuCtVwJkeqN2kK72OUkCTxNFqFCV
# DATA 6BqOOtAblBDazSXjTVDAbYtmKyq9ERPv9s/KQJYYr3LA8VA6oK1GdoFi2BnO+nkAWc0GLwa9xbx7OEKsrK00mtgM3OEJEwx3lmmp
# DATA MVU7D1YG2qfJRsvE6pS04UigwBJhHC8LzBCUWZJMnVzJ6sygCoR5RmxauIaaUEwHWadUu4zHA5Rlspi3bq+tsYqaUkGKD/fMn5tu
# DATA zsfLuOhKJ01y0ZUQOMnLX5H7x6qO+X/106gPuAXQ+aUGK6W8TOxd/s+oyAE/9F+ro4554fC6yJRPyZNAGGUiJI7PLE5sQFSPoifb
# DATA dA+HQzca0EpCnYP+KlRLN3IOrsyiuWW4Pr6jiEC6DRBv3M8i+zUSfyeTtqiDCavatt32YvWwWRupl5rIsqwyD69oYJF8WUBfcbwp
# DATA hrq9Ppe+GuedndAJVFxQ0snUNdlIojXqYz5pHIfPyD6kEVG8vpO7h7+7aRAFMSdx3qD14rHEcuBJpq+ZNVfBlWaOckiAb7ook8F9
# DATA xgR+Wa8DqiACzcvDYOxUmxgn5oNB9TYWY3R4PxnmcKvrTL5oLYOKd2UbqqYuAHgZc9frhMXirev+nVC+IyLbkZRQ4tRJz/vMJomy
# DATA XV0qILnR3ZY4tFxyEJHeyOmCpDXmSmoXdlCHXJ0qBa3iiIFbLmlShI86J00HOxRwX26PHLSzyo7GURnFEfcQjQlPoduEzO3FAxAa
# DATA WcaM+2JwJjMmXZKQ2zQ8IhzezGMV0DeGWNBWAx2F+C/o7Qks6z84loNv/rRaPUOAYM0HVCJlu4DWXKBc06obuNbyyULVILEgd6eT
# DATA EwyRLX62LCtYIwFX1JdfIRqEdg3VbruQtdGEfThWmysfGEegugxtcT3NsAtsDER1JZm4PELqZypn+0cD9MmdaXeoWWRgHEI2Zx/W
# DATA CZWZCjsos8sMHJ46isRBmxC3IPd38bLbZN8skFHqYT+ikwP/x8mBbzBRco2nnWiQc1Eta0eUHuSOMGcF+Lme8qa3AvVEzgHH5iKH
# DATA F4+zhgiEVF+oOZUlIaWOLHERXHSqH3btukuqBQOkHZllZ7OKRoxaIsoUda9QpqobKc8m8nQYQlZwK9OA8Nf0fT9OAEKxKSr+sVik
# DATA hT/sWgTqmmoK0FayJVNj5S+yO0q5q+76H1y2qterw0ijbj2BUskNu3LEzTZnTZDiYHHTPkWLlaTqPTkzGHHJIOgVyMH0/xVfRa9j
# DATA dYsdDRTh9ZhVbHBaKaRtpI4M72IAN11GH+1u5uMGX0Rx3Fk5a45oSGaaRejrrIKNgY0VYudTwIb40EEdcz8z3gHFcOxUkz9So4/z
# DATA JtYvF62WkqdT9JXoZ4FBtWhuTC3o2ME/rjBV7qevN1m6rjc2XcvPWZm4XYTbXlFZGpEvTBBlS7uAN6O3ZcZ8h6BtvAHrO7GjHcRc
# DATA VGjjQPU0Vif/0HlXqbRVX2MsBpa6aYMvsUy3353OGWXfC8ssTCVWRdtQmNfc0dWa5OacnhJ/1AR7krg4RnZi6Sq0wXhiShHUZzEH
# DATA 55sH+etyfERRd7I3tYyk3XB1HVBsnjrJiyIX4GC7hVqsNFsGYaX1XIHHdHWuVVUvZqSh6moxhKgKtGKuQGcEVZ9bREW6mLQmIioq
# DATA Kt2Cmjqj7tlkgZHbjhASssmKtCRglYVSSfQuBUu6Um0Z+Ubxofp+E/9UXETcth0VrXsJN5mUDRuqlEr5NSHG2aB2XojWZ49pM5rV
# DATA w1uQWEIDD9PPYP4FsKBZJWetN4O4iSpNr2eK3D3S96kqLq/kxVlnmMJH3am8Pi1LmpDpLLvPB7Ph0RnGxzMpalZRZfFN1yxb2/M2
# DATA jam6HBVwM9zSXSUjI722nZFMICtR+lvufM1wZ43nE+2Kk8jRq1Pnqo6PkZZUZBB2AqpcxqYe1NKb3enwJmRHukm5O1LyMoA2aF/c
# DATA 1IigU8A6o4iB0fCwMRv8iRKR5w00I3bobc17hyz7EzXjI/XuXGcC6g+6fU5hhVN7MlETMRkPezXQ9a/fIozF02NI3RQUeM98LtRl
# DATA vu4ErHHc4Qb8Q/5v2uL1dgaqDMXq1MzlkXs225RjK+PKncZzpOCeIFYtcONQExz/6HDSP3PT9eieohKvtr52605yI8F/1GwVJ4jy
# DATA kqtBvQIZK/JWp3yl1uDwlpU+sCV51w7zhxN1fDbAdQsMWnVEBylJKEVqI6thQkUh6PfQovelSR5NbtmE8vP1q5++/DWht3yFyaBf
# DATA /g4j738BSsTIncRbA+ZBvE9RIdUA+2OZhotSihEsmJLaZ4Mw2To6rSnGqEolkDo7zZMnT7YeNHzRsUbpXdCTDTLtYvs9Dqq6s3Yn
# DATA KyML1TdffNC1nT0cZl1Med2dCjUMfOxLc93cBgnhkcxHg8G0dosZZVzry0khCBXhtx4wD+H3aD0vr+ZPXv6z+vvvXn7NJmDItEBY
# DATA fWGW7xj0wq9N6kqdrY/Mta9h9r0m5JzlpoH/1eIO/eLVXwGAhJ9cE0YXs9eHnK5Y7jJW6G9N8BrmUwDHQjcCm9gefRIUfSWFAAVv
# DATA gJY89bTm+FmDTGn4p6OuxiegULXBVpGKdS/TSMdN9eVVmGlzDFW0QSpWATarVWLmwlxvDXmiGpo5xM02yVFnOXJQVQr/bmzMni1g
# DATA +zzGNzUh37Y6nf6k1+lk4ssG+Fx2+ZNaanqWgmPHBDxqWgfaqGVsWjqvnfRa0C4LYjTq13B8NDGwsLEG1S2T4vgBtq71GDcZcHol
# DATA xvWlZTT+rZVUnO6ivMKXUj+Wi52WS6tVEtiqkTptvVWjksorh9vi6gn1zNZdlFOmQl3o9ZPdKyrDCVm4GNamI4A7ZPrL0ZfYfHyy
# DATA mC/UTfaso474aJEPnw86z2aTxbQW/zjeKV1KDafbw82XkhZgrtYUYHeVKNdKnQwoacX6wSestIkjcLoqbYNHC3d/xhvJa2EiseVT
# DATA 73pMRYdaWokailY7lH3txu3ABl4d4oXIpncA+pB6Vig2MWVOfE2sGyDG2wAe9lPjsvgPlM5rmUOjxxMXy73mkTZgcppwgARCRLo0
# DATA Ixo3OSDG50yPm+MMIUEjOc64vURQhoQaKWEvupMS02wIvt2c5w4/oVu9Owb+TYvAP/iyz79sxCM/MChv8jc5DuJvmT0pTHoHQpw/
# DATA 934GPFuthQaK5MOzxVykoGJWRQGamvxLki9ZgSD/MgchaVOPeuP5yBFBHHcEj1/StY4I9wRY3CSnixdqC9E5klKw11IlccHZrkOR
# DATA nc793c2N/eTH9GP3wae7+u/tnY92Hj7c+bROqa9tM3S3yxtHfWzAtqpGdJri1Q5acAVYHE3jCF7U4D91fvJw5/73OpufudcGV9qJ
# DATA BErTnsMbWn9xouQ1qZhatgW1iqmeDMY5xCh0895w2GJPY7CEjuetWxkIEGphO+hU2ung7u90YPd2Oqn10M6Hz8aLE1xw+LM7auxt
# DATA fby/ufuontjfnzx5LL0L6Tn9U6MK6smoe3LY7yY3Os2EnF6H85q+XDqCKkk0Uq6syeuEuWN8b3BGV4nIrYrE570zxUVPNl8M58JV
# DATA wAN0HlBlBt3nPod24D7nljwxPNMBpS//wV41zGXS3DsCb52o2+kSV1OEF5WQZwKa6XcAxqSo2R/82/9+j/876c5+dKho0PTsm2tj
# DATA Tf3v7p07+K/6n/fv7dt33rmrn/Hzd965e/cPkrVvYwIW4JSvmvzvdP2/c+3mIp/dPByObw7Gz5PpmeLw49sr169f3x10+4p24PZI
# DATA cwQTRDQdDJlALU6ezI+VNP3sOBamqMo3VC0rzC/1nU7/BvMoUCygfv25fvpsMEddCv8EPLbR8FD/BI6i/57kK+gzBZdyVUSzZbh1
# DATA 6SIz05ii2PpPaFP/LVU73jOnr67W1jxdDPvUBya+ug+oZFAcY9LtKybVG6kBJcYtgDQhRs1grr5q0KyTUfILRF8r3sMJiFUTU4jG
# DATA GPbVi5aItSEPKhQmOJDPhoSsSC9lX1FOT2WGLuBp+bw/HDeGeXc+P6uFfp7uCNJH5MuciBBCVe1sCIEgJOVPxpgYvUsZbE70983E
# DATA ldG5S7z0Df63RsNGfkcjJ641HE8Xc/3STO/2RJuVfRU7KNn0O9a089Ao4ovedLh4De6ueGtXEtAUTF8g3p7kz9T0q+Ogtnw9GQ9O
# DATA VRtL5wcaNvWrP36IiLf34ODgcTmigD7UdUIQpR3MxnRoe9jpDMfDeafDPSNF/eQLtRFSBxvJGh5IdWIiWqGvToxCI+8dK2lA+/me
# DATA kwXEQJVcGBWrDYEFO2wDTrz9BWt0Ct5B+EtN3uyM/jyadZ/BZog6vnpz9EQ969o5QNl1spiLM6Dm29Sta07j42m1NJAMmrBs781A
# DATA 12+901hT/28dBjuCWGsoAz+azfX0okqPdwcnkznTulxrdyhCh5a2m2DFyd7eJ8l8MYaRwWGAEqkM4hsdNXAt8S9cUFrBxkzJesMp
# DATA pg7hlXa/4n2IHpyfrX40mZ12Z/1Bf/XxbAJOs4ldTvlW/QXv7Axc0NzZ1IUVJogTSF24Hapk+BIHFER3e/7ksTNAMKg6AyMKO7Sr
# DATA GTzRNwCOoXDC0RCWWswL+BlPMahaBEffZHe8GzfkPDq5We1iuHuByx6kGwvVw9nwR4xFAcrmDwfqYj1DmmY/t5e+7hwgXn1/cTRi
# DATA FSJm8kc1/0Czyzp8jHQRpoXWRNy18G3W4LJZfBz3IX54PF/d5wQb7kS9WD09PYXYn5NV0ypluLEthjPruG0oHjJQFBq21Qzikmu3
# DATA BUYSnNSPN/fZsr6eVfD0Vhsl3GG7YvfA/IAFF7cOTGAL/mPIdsuQbwd0KLSH4fVZ7Gu6piND0PbRO8sMpBodgMFcHPPk7VvaOCls
# DATA lEUmSsgGwhVlyfuJ/+0yy6FPvECE071RpGWiLrWzZ4MCR0Vmy8LOqnsSc4O/lMHQ+EGSBBG19JVZjN3jJGv09pdXM9C4O7e+W0/e
# DATA XrsF/7kN/7lzQRi2vGHfS27Fm5ZmPUVD9AdZ4eoH2BDLFgY3c3LUHY4G/SZyjEQ7gNtBZDJ4M7IQtai9sp7s0+aNWS9LJu/3Pivq
# DATA k/EAdck8MffAhAzOMyeqaC95vLO3D7sCPWb9qFbonLrdnUwpTM4a5oQCBd/UkxriVRypjT7PHL+SfDGCQ9yfN/SNBdEvvarrUACe
# DATA /Ui13ljMezG1WGFlw3wChLU7p8oajKZRS38ArPettbXm2poXNEN1NeY/AqtUPPTQNMdlda30TSvaYT5f/EU31yVqfumG7XNm+8td
# DATA VZ3+gbAxj58PZkoOzcEHPv+TRbcPMt1k3kXlcQsAebrDMdmgjGs83PwcFk/ABHjtJG8KLY4KQBe+y8zUrC5GI0xXVJulBxurP+iu
# DATA /mht9bud1fb57frtuxfqGy9uvlA+JZG3PxkQsz4azlF679vMTwnNg7cxZwP1IQbMrejgm0XeOelOUUChOxEIKBv397e+v4kGEHXz
# DATA UncncCBLH2ztbXz4cPMBymHDE3WfxMcPtx5t7dPTwYsp2BXh6eZnj7d26elk3DmmHLm2CpO11s4duzKZdGq2d0tnZPzFeHI61nqB
# DATA RNdE5i7oaR3aAQ950AHbJoEbd7AAIR2uZXWvBHzWmc+6R0fDni4jl3Utea9FTcAf311be2f9u9+99fadd+6sffe76/rWgqWwB5FC
# DATA y0a3NUbP7YR7ofbuAm6wuVlE8JF/doayWWRkHdi9844uRoNIxxN6nmaNxXSqZGGLwqfrMzeU7Z3O7uaeor5qLR9sfA7/fLq5+T34
# DATA 99HO9v4n8Mfnmxu78rJStFC5am0ygzgDbD6x3SL/se4MDh3COLSDHgEXwIakGd+M3vbznqnHgC/AZ8nhoDcBABBTUB4DTq1DO+4A
# DATA ZvJAb8l2W+5W+xg7ZHa3NXb4je9sdz7ZefgA6j/LE30G7qE98jkdV+BrfdaQmxscoN0PTi0dsQSKvCsMjcLPcbUles8PBrOJYqDd
# DATA cZ5AqDceWIbvkaSikWy+OO4ucgz+6PUoYcSJ+p1QAwkf8IZzwYXN/H7Lb9QcODWb60FqBppn3FOWwmjycREPDsSFMYVKYg+o2VU6
# DATA Zy4yN2+Ra3KPeL6H/pLt6rmlSYdK7b65Z8GqkqPFfIFLNQZrYZ6gA7bVK8nrdWyrWmsgdLtkDz3JwWON0ngqgSb5kVrce0penqtr
# DATA PXXxpHuWqFbHxAu6I8RZSfIpCPyadnSfoVvyisOKzy3barLXvN7iTV4DQ9s34AJr5Qw6D/QqpUyElgbxY23ZuaWI3er6rdXb6/u3
# DATA bjff/q76vx8EsDUp9/QhrOaHEPqs2mMS7rzb04SjaSYWvGeQhW0BfRx3R3vA1xF+DMRVzA0PDn415PdZFgDrpcIkCL74ZiSKFDIW
# DATA bhrjXKR97ne68zQQ0w702w2CbffnTnwrsjsPEabItsDPUpk/ciGIaQvCLGpcKktW1Zo+H0FUM87a5Ifku5Afd/uTU4h6zsUwbDWX
# DATA Id9T0Oz0JqOmOAsscqHWlUHASPss3Cz0d0rqwnSTdR03D7HENdtr8r/An0/UwoHeqSaGojV9doCP9RMsKYfqFc9zW9RFStF906yP
# DATA 5zPI9OXeF7TCm0sf6FrI/5NG6YjJUHskWrhco236ZtWQXnocm63Zzprbgu6pexroGpK5OQOgj++ibKNu+1QCft2+VaXPj3VfjT7W
# DATA EVWlmMpBaepPFFVnA07O7ZJOPko0RDhFgakgWKp4z7YnSbiFpWZXZpQUUr8D0VSs1bayrHCI66j3mnhkDUTIFepUjbyp/jxYXW/7
# DATA +6T02rB+t373DtwbVHNZlYWR2AGkxtX6vm6SH4OZCHYE6Yw5EV3oNc0TGC5PilXgvsOA58VheH2rG85mfC0xfyvfxMA2M+4P+jya
# DATA 7yT3zdIkSihSm2WOKkrtwZgMnqsxnB4PqP4T1NwgB+4C7hw4a4EEwxdyvD8SJRoORn2UMp0rmz04IVlxKQdSUz1ayy/rMQZWxLna
# DATA higy6j31yiFJ/EbPC1kR9DYD/1uQavRbhOD379s4+XhpNXjyUfa9gbnnrkkOZeqVRQKzna1bTc7w2RjZ0XmuZpZ2gqvayJ3s9Dn5
# DATA wyBKoDk8USaOgMAXckMBx7M9jH7URqKlu2UD0jT56UCjte506Fy9NZlUz7VWt4baJwiWhcgbNDPfPDxb1XsH43QcmgAimQkg7B4N
# DATA wDBmzQQSvMiaPmVwhrGSOtlKLcwLDUUti9qDHeIxNA4TnwW4TOpo6dirHPXMKC+CfQctOwdtyuxSx7m0PHpydJQPhJp8rZ6skxeE
# DATA W6nG9Fs6Vx9QjS2tOaSfCBL2hyjcmTdUvcvYUMaNA1nhKwLqPUjxl5u323mBmxu/CINjoKBV4SDSFGSWqUZVcfrZ+UAjH6vLHBqi
# DATA cYXukTZQP+wmCBiaqHv3cNJPvdhScDdnxOMD7k07DLMOVU4ZwTT6ZqLifj9YkLFkwKIYNY3hrTlCJ0IfTCZxL6h3MAYv11qsH9k9
# DATA mgt9d4EfzoqCTIElEBYAl8Tt86ESir/wWaEzIdBNUc37sVqK1CnanVIPm9bIcn5R77Wge/FKN7EKvoOC0nsAxinWaWB4h4Pqz/5N
# DATA q9SyhuQ458E19WnljdukPlw4FAOLaKBExoq0umQM2CT/0sV8upgXZTgvsieTN4zpMmoDYA0OwZas6jmcgDcN1MaDtGVbkcYVXZuM
# DATA nmvDnynLGDGETJ4zxCU6/2swunriA8gMj8T3clDoAj0+q4m3ihdA/VkVlaoal7rBJ2AnOIOLjDMBOpoyb/SOVYdqgsiKrvF2aoGv
# DATA BI2fnnSMt4OUfEUxhyOB/V242xC29f0ne/udjcdbnf2d721uA3HdBcT4HqwLWCTIPJyYFN1aRdxyqnq0sfuDDze2O0/2NnchWS9q
# DATA 8Fhn2u0r4UnVYFx6RCJhI8bHq3u8sbf36c7uA1md/gT6JCbHOBXwT8MyQEIzPAP7chOLmmPB6gn9p7zTNU1rF2yVR/4KMgHgIXSo
# DATA IuILePXPMaDcKsCijGvIosQqfQLwNJY9H6RDT9KQlxHYhlb+abW06zl90cEKreBD9WfL1cD0OZW3Nyo8L1CPGFFqtwGM1RUT9L1b
# DATA bGLsH7JezDBqUdjqZKnMWVg4sCKrZlPYRklU77R7BobaulTtutaXyOTwQ6vv1G7Y+k6m7hZwLfOtvhQ25K4uyXjiQV33Scj+IV6I
# DATA qUzKXxpKUV9adCFTZVaZ9wpKgFNJUH5k6e8Pj44GCN1HN4J72OhEzRnwEiXxetwY/fWZ2Z6n3BU8Fjz3qZ589VD/KeOsmtHhXmRB
# DATA MKo7DDcmVfuO1xNw4Ch0I8fqcFPZLnsH3BcoIBxi0MWsbckyp3O3h1r3qG0oTKJpWtOLQgYtwdotW6YTkVLvYdLwD/UEN+ojzJHp
# DATA 79wLrdQDu9IRCwrN5NwKGRcgHXb7Z+qhusFisPHi4LpekOuUU22h4UaguNbtUkacnhJP6NMln4GiTrHtec7NU/ezi1R2EZU36BXI
# DATA ZIMy8Kgqmsbw72fnheOCdS2jYY9nA9WDZ8dzYzeXHFHd10l4biS7aPlI7DK48UX92VlHCT1+cEf6QK2eem4iRMkwT2QwPDou5oOJ
# DATA /TlThBXGTE6d6X3pWozG/PmxOiTQtQ9wpyfqA2BzaF84A4W13637sEFHxeOF4ELRGZY+QDHP2mFQYbdRKcoLrh/QNOIvm4EKIVN4
# DATA 3eVFDYkB2EAplRmTifY9bcaOkMVium7RS8tprXWpjSCTRi91he5WngRVIDzQYbUUOaiGaZm7N+OtfSfZsL5JYF9R8u9ootgt65gS
# DATA A9JDHujoSAwANuPeEJDnEZo/OVQCan90RnfARrQhJ1b/9ac4Ps362qu5F78uY17FR/k+j5e02RAHP4T9PRvA+Zuacz6f2PmIAj3A
# DATA VjdWkLSteUI4JkplW73rump7Zkorj7nMLWfd+rav2JBiK2bYSHY0v3Yg02J7r4BJ6gHwGW9H2SXLwhH2KLh3hMGxMpRZHDVVyA33
# DATA Ptm49fbdvSeP9tCvhbLpcRhEIz/uqpe1qYdWfDx40R8+g+OJap4EmceUUrGq30/HKZmDUAJGfby4uT0bTQ5r6Q0m/Vnm8lCiyH3m
# DATA YjxN13kLXW8Dq5OcURYyz6mYdmtzytBDKGC5jr8WSxldd4Y6azJ/3UvEdKNeKcemF+oxWN9Z9GI+pSQ/OqaTPh6qNApLcCVEgjDI
# DATA GuUhcKhNfViAe5HiguxEvyloxb1KVWqJNAdVG8CryypcXTTQAXrOceh5a13d0GONoJQWQgVI3y+tO7SViddF3VHiySqB/MUizmM9
# DATA OUMzQXF0e/CBvgmt8k2o7Gsdbx4NNYedto5acvcOCI/eXlsT8oMOG7eT3UzW/9+f/C9vgx8g3TeNTTFypzPZkThCd2mk7LIA1kve
# DATA RUSUK7oP/9HezvYDhFQvvKoQwbnajcM8NUQG87iQVInyJehtyEuvIcxcggBg80oaBrReVUWLw6FUs1lxUO76fwuxq342nm8//vOd
# DATA 23dvrbnxn+vr63fW/y3+8/cb/7lzOk4mYyVMzxHdqz9Ini26s36C9op7yReDwRSjnOCAKR6CYA/ol3JmfaCeqwMJxaORoHjD40x2
# DATA IoSTnxBghInLVEdxPNE/hlPOc/n6kaHHo8EL+2MxH47Mr3nXxHrapE8mjnRwMgVSsbKyDy6Gic4sCnpiwkHE2UpXdnd29rWmngCA
# DATA TblVhFQ0qCnZyoPNjzaePNzv7Hy6vbnb4S/Tm5Pp3H6UrjzZ3vJqzJEo9fnfogYaGhItW7m/s72/u/Ow83h3B1Al3doWR6c3ZVLJ
# DATA Rt+vEZZoNoEe723tb161lpwE9vsPtza396/cldGQQgIfbXzWgQo6H36+v7kHTpE2UMa8hOdKhMYp7Oxvfobzm6YHT8bDeXvlgZDm
# DATA rNIftz5rs3BNVxAMtzUezE8nsy9APmiwR1AfslzM9DyvUC6p1omSZYZowOZyKwec0rO9AjyzpS6MkI1yZfPFoLcHboctcyb5PCZl
# DATA G+cm9krRbg1PvEIuldhN4FQtJfOsHGwRtnN75dMu8LoPzyIdU3Ohl3Tzo63PYHYO7Exsw0xgrGP7KeSHHkHCGf1IMdNDWNGnYykU
# DATA E/ZEnybRlIATlLdSvfQbjx9DS15D93Fl89RuEO7SUXpwbr+8cPtC+yHZv/843hGOx+ViZLawHbJGvhthRjiMKnPgc8k5IpZJDmUP
# DATA DkEDasZV9LpT8GHtkMxND0tSDlPr+F+ZkE7fUngHOtEtxtXU0MjGcNpxSmJWvaHJ6LfihpTAzXr4YjRAQKG1BNMA4Ith3sEN0+vm
# DATA c/fxAtP24g3Kv61J8MqNhIv1OOR36zHUo+ZvPJhLV6PUMb+CUEhtZSZPp1paMGaqSurgD4EYQ07KIwaB1ePG3+x10T0ZjtAzeDi9
# DATA i0GNaTMlLwAL6jqcpkYLytUH1oka3H5q+nWm3w8pB7EV9vX36u+7b799++2sbI609hzPC4itwl4ONc0WI/RXTVO/b9ZrpWadHFIl
# DATA 2/emSR8LneviF8lweITqgeujyXU8BNP5UxnBWfTdOc3eRZLD5krOcc4uLlNDfzaZ6oLOMh8p2kOuEEPYDufIVlWL5yug+kHHLBDn
# DATA 4TfeO0FQB83g8WSiRX0lxU9m4La2ur6mrn5gOD/jvt1bOTfTd6HWtXcypVoG6jK6qmPvfrhQj6fqvrlCRZ7fLS90caE7B7+pb5Gp
# DATA VU9LJ069h2mR9R1R5HbBcPXb0gFDber/gKTrY0NJmnGWazgVvBeFOQ9IWDo+mlPkEQV/4wcEgTiAB7g0mja6RETX1KBVxbBLTOtR
# DATA VG2euhWJD/1zskswG1or2h3TccOU4Ymqm6rTkEzdcU7XdIjWOUr7A/RDCXfYU0L+jnUcCSARhBRUazhl5m6th7Paw/8e4X9TZhOi
# DATA /Sz8oqQs53frqav66XDcn5zWIACZ/za+mhvIDfpm1KqX5AveG00gfAJ9NdWo7g9mSjBHggRSPETzJ8yskt6smx8POFU8zctrLz8W
# DATA jS4hZcR9jT1wtX0gCIyatu1JMjkFr0m6yQzBKQCFItCnKy5NVn8tV+WK9QwBERCA4hqWTSr5rjtDH+E/fprfsOdf/Xh6DloxnIR8
# DATA 3lfcGrRqjUdKpt96uLW9WZj6NDY1OU62N+kp7gxG71w6Z6x0Ejso5rIq4pieTJ/NunhkE8obxBOFFi7wZNAIHURL0Io9z+lgJDpX
# DATA WUPC7hZt+pqLPwcpTBLyhBTE3wxW0UGigvC6w/L1veRo1H2Wa8HoniJ4kgVRvWqBB3DjW/iMhViG5VH/3jYWsrMsPMREUDAUk87e
# DATA ksVKYWuk72J07EUaPz7RhZKNqlm6Wos8R/Dn+tsn1AdNbCQoMguI7AoGwILG0Q3d6ct826Qcszs4WlBwf8LldWBKv45358msix5s
# DATA +h7dOPkC7q5TME20sCnyVcOYYCWQttIG7sXVGDi0h3l41LdYh1C3h3UIrdGYSXA2b43TmekgzYRTwoRR2zIWGBpBfUZnzgmc5BSJ
# DATA wBkkzXeeIU0V4yyxtoTOhIrImrMJJtMGfI8aYrx0lmXpxlsNXpjeXauf228u0iCRts6MMRNVO+KZvBW+xTW/laQ31QGCgyI6yrkf
# DATA ZRe5760rqAfqyY2yIQLPATFc9DoiiGNQsC1iRPEqkjhdboUYrnoOXnWoK2qcHg8VJ0jVMzcGXT0oTHNNkxF4VOrntO+D1xx64xVB
# DATA p8vI10CIa5n6p7NQY7iGGGHqgj9Qv5aUx5jXP0zWJmu3bpXNz5MxONsnTz76NBHrqOuVwT3UkE6gKgwNg3mXoW50IeqGz7/gaWOv
# DATA s7W3u/lxTX+l+4qjkQ8LBux/F47xNcbJIXh2IGihhYs/JZH1J4E8fZxBQ7+MNWj9lpdntqiOmg7+c/0O3Fgm9U3e66pTIg4xyrNp
# DATA 7YOmIg3ZBwdrq99tn6/X377gA13nIWWlVB4mhbuF2R0W4xNWs5C1Po8RayY9dBS92GDiRFRj/TJ0z0vzATxTHUECeQdut5jqfGwx
# DATA dVZa+DXk6qjwFXpM2KWIwzrZakVidStGVG2LA1dxLzDHqJLGwOlg2LnSk/oNjKBwFHEfEW9n8OZ8Q2suUzmwattkMCYdE/K7K/Ix
# DATA oyyHu8DJ5PnAYWBX5SYMSNy0JKJE56UFAfb+wABmeJSFtmlwz6B38OuWdvVHJjstVHJNDUu1riZUS2VlF08TfRayj/92uKUZaJyD
# DATA mPVUF7COXtMyPvBfG0P13yFTex942iVYbXySlrFa4cOgGB9CHzkxvU99Y8Z9auapZ0Pgp44B4TEuBduBasAwu6tHG6sfNZo3229l
# DATA 2oRQs5xU8da6/ZV9kPms1V8V7OXSOQonp5T1+jtJUwds7GC97aFKAX0iwcJ+dK3FtAUu+ERBTrpTQsyiam61dWx1HXzI8Avv9Fcf
# DATA zeFgNIHghflEdWQyP8bgB9TSyIALRXNjNiOmtRZgUt37TRhGhPw6jONG7SDC2NpiZnT6S8nswNicWoyFdD5BXjg+Sw0rUv/NBOYl
# DATA GunkwV3KfHEYzIt4FG7S6CXc3eO0HByrQ7++McZrxu2Mw+ysuHBI4wukk2XSVVh9wVQtlT7cSHo0qMrrvDkX6PgQnJLmyqV75M0x
# DATA 2DfVzF1cliixUcFYM+F+XmcXUjiw6nbPkkyWibt7tnLJhbSbsVL6LL3dPXErMsssgY0G3fFi2plivl/C89Tuqq56Q73T7gJOhjIK
# DATA YSVtVfcwn4wWanoJFqLRYFsfKZjmeQnTPtIMiXuEXzVhmufHFwJnxSR8R2CVGzPwRM8HlDWNJYY8Iy1RuyR8C5H8Wra2xshj3jzP
# DATA kBl1ezL/CPxtIg71AWgKw0Ehv3+4/b0atGN4/RICHUwBC1lqFkw/LyQ4CspYJjzVzgyeDlDSzexiyh6aXrGwAYbn4MQ6XTfiho4U
# DATA q4WtYWyJ7BIFmziVmLn5/v5nWRZv1q/CkaEebO26cxqvhKLgvYpqgTTm1ATTpR8glYKRrcunLFy5zi9Zdul1Rc4rFye2wnxcYWq9
# DATA s4rQtnRWCWTA65BzYIMDHuED8WQ52ACnwtnZfvi5nwzH/t7+EFLXOPSp5Nz4sLJlOXRmhzHFMh9e+AZPLXIW+M94UsvK5e/CFRdH
# DATA IYnu/Kq7I4IcV21HeMROYFMbybtGgfgOijEH9kPRrHLz9+VONODEXg94ofBq0UePYnVbnh+tvmvhRnlz9Y6Ho/6MNw3vv1LOYlmy
# DATA 5CChOMZd4Phc3YxFUdR7J8fjM6P20eNZ8W8HNwl4B6agB74RvJUQ0NxIBjCAxpWtKIjGmdV9NZHqYnDmLGseWVczGM1RsWcNN+dl
# DATA MIn4hZxF+oqv2kcTkJH1xTxn5h1pczYwQbX421lsXcIXD5Qg4+P6opaCIbQKrACE9HIZA4Dh/tYE4GTRcLuFFtBabMOBO2d8w/GZ
# DATA cogpOn/eJLSjgQ4eWr97+907FpwBPgvEfZ+WQeem3eEsx6zieQzcWCD6M0RSXSPijDGEMdyWDJZEVVTYiQIBhUzKOC6KDva1rwRx
# DATA BQBLDvxYAHBlEEUHbj5o8rqbHELGjQ4OvQNeMy380zniEixpjslWETCpyq4Qo/Dd1dQj3hTobECifw3+nnUg8Zndr2icN8/LmiVB
# DATA f6SGoXYi+8nlyeoqfk15Rxk445SSMYApz9l+eKhFJxpWMg52pUURyZxJ9jb5ihAvHRMEbVoMLccWd7F/qESCn8FmTVM5g1pFgbXo
# DATA FKjtzGBKzbu94w6jgIoRoXoW1vwq87tL1XHtpTMc7h1uF/0qs7gJJj0gLLn2gcWUW6vfvXWR+t0u33Y8bP2Nt+hvYMFJudLDKGWq
# DATA 9iZ5FaTqD26V9gSKRBAbB4UxzlF1rZEfp6E0Z3R2DomjGhyqxqLak/HQRAsFId56qbgDOjyr35Q6MEpVUBiBXqQrEaUUy0JPSypK
# DATA +i18VoPIB8WqchknpztBOqnqHdQdqgGfx+rxmNxG0CX4edC8hWhaB6kXqXHYzY+fjtlRKFkdLJ6OEavJoaWwEakaUNEhoi3IJwAY
# DATA O+glqdmspgyMi0qAZiCL5BGlsUQnFkK04VbTMvUdvN3USIvOhkCcGLRIQPwFKw/5c1u1ekW0jArBf3UhUGTkwxfsVj1djHvzBQVt
# DATA 9467s7yV3vvDH7/3fi1LvdrAxDIf5FPwg8RWVfVQh1cKWhkg9Df62jo3VfDPqmExBq3CobCdxD/13I32Wykn84leDgv+hx84y/Yd
# DATA Rrf8d6jFIIQf+P0/Or+r1g8dnsxA5upCli4Y0HuQZASVGvqZqTjD5wxlyc9y/6ZZuE28rcIH3ZK4y+00fYyU7CJBn2uGYqkLxCgH
# DATA koW+uOoBHJseeUN6KHA2G7F+z7mH1Z+rbzfW1xtr3pNbDR2GeSGBzHhGQEgnrQQ9OFhrQ/W6y+LFepvBxRW9SKNE6HQGYvEM0TP9
# DATA mBB0p9tKkevUNBFeHJ12dDgIormYpORmeuiphVHizjRhCNxehiRHN874b3p47yWypLr53boklaCJ1FG0iT5CB7Lapt+G6S5/roGD
# DATA 9bTC+euZZM3+lFbpF8iIlD4KY35X4TeH+evZhX9XQSUAbI7mUZGheWFR9MbFshpOU0OdqwU188C95RGO+4MXSSuYY9oOx0N0Y4Qi
# DATA 78lFaboojjidWAy3Ho2MdF/w6VtgtHXWVGxKUwQ3J3564NToIyRS+RZ3MW5FMAPX1zynxixe4bpZ8mKpAVabOHS5t7jHkz3oSJL6
# DATA HBBB3Uyc7RqWS3wUwHqQR6Gu3Qw2Y/gFB7qOpZgd9EOeud2ifqjnGMBo8oXrgwirpPc7Lkyg9cADru8yUjQ2YSrNb+6WMFcM4wt1
# DATA 37GVx24Bhuw4paNmnaBUeIHwwXHVgn28oNAII3WZxgEUFjmzyAVgKg5jL+Pwu5BHgfCan0UbAlxjvhGZW4QfwRkJLTJhRcG8RK/3
# DATA V+5KdwxgU+oqPpzb+CLdoZSNTI/RB0NnhpGZvbUjCV3NnOIBoLa8IZH/DOK8an7CXibvWycTR7UzzSj+wvMn0V8LHxZYPVvhMpOz
# DATA yPEC85w4Y3B0mMWRX9QUZcjShTSQvekl6vYjBUGlGyjol2xhvVIWi5A8HKKDKBpDLEUUNktCNJMk2kq8FIBWp9iqPELQ7j3boQmB
# DATA MqUr0TprsUrT0uOP3KNAgnW3u+kj44XwWRaHCLtJJ/6SdOf3Nm+FW0AusUmdh3yCNBR5TwkmWiO1EvYyPnUuZcJ4/3tg1GayAZ4l
# DATA 44m3vTw9LJmtc811hCe2jkg9mTwHtA2jIieIH/EAHD197YCMLK+D95DWEEwJMq/laoIFs8EeQF+B8WaZo6Fy8b1tX40qazgv8DEw
# DATA qYInaOCG3td4sZAbhoowCsY8VDcRv3c6F6q6YdcdkmNGhxQDsE1xZloRV1hdtJ4Mxpg3LGODAv4g5azb44Dm0Lpokcyb8doyd84s
# DATA KxX4cIlNTh32omcXH7GtzYi1YAPf3dTZM/tDgQKahgrHcJk4sNvbTC7GgNhORsIcMnpb3LnE4XucJwbTnO/3pnQqEDQ/8Kg11F93
# DATA q5W40ezVXDRikGve4vkjtMtnQ+WzrBIUm7d0FIcfWztNZbF86ZppxwTw8/KXxoWiiKwNf3eZxXEIVrg0vjOcr2l2MQxpg3Zs/2tp
# DATA gR9hgcdOulQhc5RewqtnaW3hlmK3Pd5Zce+fcM/qAbeCSaiyIf11rQUuc+wTFfOYK3Lsu+IW9lwMI3uYZvvm8q1sTFA0Xo3ol/ts
# DATA cdQdF7JEzTPrghVW4KcrOnzNT9onuE5wU+CGgiYdA6WxlsO9h42Ss8l0iGwOwFIaoH9EBLEa/tTggo2+TDgF/h2K8QS1cl3SVTnu
# DATA oDsbjLpnq4537Sp41zYAUDclH6qGiykpnWcT7oTx9V7mGgU+pNoTttgzi4E0fFAN/rM2nNoMqBDfmjZSlAbUDzSgTkkSGE4DV66Y
# DATA +rPIh8vWhlcQ3Q/wNWOt1x10/ZjCn6iJohIiPWuDInCzZdOCq6BGyzboI16W8+H0ogGBqCthkmuHpGPxenJn7bt35ZCN4HaUGgCc
# DATA p2MDevN4kjPwTQ7KFtVQsnpUDnzj9svBnwhQPvwJU1Ttrof2oZ0bgcTPSkKHax80MXr4x4zDkAXwDjbkSq36RRIyAFW9DT2+c+c2
# DATA xxwnbHhIrs96q72uqkIN16ttVRW/7lBuMGwr2vy8Oxt2cTVqS+Oe1TbhrvK8XCRuf8p41lHamzPVwZRI7CdByVJLR6JWKuw+ZpTt
# DATA 2L0Ep0hfp3m765f+TdwhHxDNljJMA9Cm7Hy9jgZWnbjcb9JOWGRz3CGF6RSl79Lj5PSw1fKWw0kxJZt1D6E/CY5Rahj1tMPzJbkz
# DATA dsSpKIx8zhuAc6CY4gFVgkcolFxLehphsOA8dtKdAR8Fj36iH8jtkS+YPdaEneVrqfJjNck9QnE4HBiA4/QS14sjJS5Ak8Qbywyu
# DATA 1B+1DXUw73gYkC9gcL6vDZUjXojAYcKNC2eVewLvM5FpFD4ruE66IgogkCW+cFJk0D4ejKaOwd9xGbL2H917Ll+k7KjRe9fSGMUF
# DATA fDr+BoABgRhA4WCXXS+H1lOdQesGDS5awSXA95zastjB4aUqmOaK92DqbIU1jrYpvMFc8KQiIW9l5d97eIpSSB1NegbHgXENj3rj
# DATA +YgcINTLDrvs6vbhWRq6tpmiJvdO6LxryrAH7/3dzY197bC7++DT3WXOvGBFuautKG7QiOd8a9v/fXveum7Ql3XBhSkDxGw9c9Jf
# DATA E9epcYQrKP2T6TnMV2fzM1v8DBzt4hAVgHoBdkpn2uI6vg6Fr+hQldz1tNJPo5bsK8S5FoP9cDSWPjgiDD1vYktDCIgzRMa7otS1
# DATA VBTrcWmE8w34UMpd6qphwodoyhTFp2C1Wsz81qIcgPZO11q7irea9pUuc1O7slmvDPhO6tmE8tVYF1eCV/719TKuhJfQyLNVdXsi
# DATA HTNDLXwoZtyzoS1fDBWxDb1RHYikTr388g63fn+Ns3DSis6T7+t2L2FNzkEwtElodTBDgJ1KfWtnUV8H/Lhu059Utx/7m7XvO1nI
# DATA BAe+50e5bsS6z8f407LNU76BSvZI2USW7oXXnMTiiSyezEgvili/vysL5tsNP81teFNIqStjsV2NPHNPUL1UFAU7rqWEcdybj5Ay
# DATA D3MNTreqBDpULi5HPxbCmQBETNOrHFSp9wLn8QboNr8YnOU1ySFjHKMwCDcyzK5qfryq7lWQRsht3AaUgQ/bMl1d3etQNPuPzQ4y
# DATA O0E12kokqQ9D/BdkVJG5qhqI3a1v9DX81djc3tnc3q8n5tf+5qPH+5+bB5ufbe3tl6XJKSaVdAA8wywtoCL3FFFufGsIus4kAtBp
# DATA olwKyqCMgAOoo7AlC68b1BDS0RMDsCefHwRAVvT4kvi1vwfEK9UkXAACkA28ljh4RKWmCSoeYG2glO29ksL2EggiEplpkf0solgr
# DATA ZT61yU29vKfGgfv5cLLIO5F4kujtS8JOoLY3XspMDmoaOdDG2S2IZCEbL7JgCVsYf+kYmp1XKwJoyWK8BVzRfd1K0FYd641ntHan
# DATA TPt7xT60jl+QzkhEK+DBqPZRot206Btn1KCZC4Rbzy/NSI7x1tRrdBbIihGV9dMVrSHO0XQRQ6F25+Y1EVWBXaCtJ9A51JNogBjQ
# DATA +3Zgj8FqXLSJYizHCsdMILJMMGDwnCLjsVYf+UxGUVpQs7B/2kOWcupYY2uAc+TjRTgb39e++LXF4Z2cKnxchsjc447rdNAZo+OS
# DATA gkBWPWezctOYO61/SjORgGbumW+6vVKv7bFoOmKl2cFNswsv4mhrKN05h96dL7aDO6e9HVFG+0e/Jc8nQduF58xzmMiiTXuF2sGZ
# DATA DYsULJdzLpCa9xcnUzarZv4ik87XaHevIoyFJckX53VkUgLplhETEYSNQIbztr2Q3wLlj6sXMWYWhP9tYOhnDAeOT11pXsnK4m65
# DATA KV/go8gu+lciOWl6wzAEs9ywhejevv1DDf8AiWnxAEtvI8sWPELsq+64gk8liJ2Tvg4z1V0phx2+9/KhUZCFk8QN5WIaNO47Hr8S
# DATA txFDRivEUiZh/VUiiKhYA3/3VfaCp++AqaZ1EWthfqCWEgPehnPRiAHYa5d0e5UbLS2ChHJ1Sp6DYW67taUfr2qyGs8RZ6tCUb+s
# DATA NkXI/Y5ANrt44eEYbSzBB2UNBPrComlzAk11fjsqG0tyh+nodGRPyyxoqCVC4YlSjePlpihU04Gdg+tCszgjW7rLAqKXSSTSL7kT
# DATA ZeZeunfJwG38UoiXrhwVID5xqJG9sIVD8vviHQOJguLEOns9MZnaKXy4QmMY5eYcSD6nbgBRuIZYiJxS3T44oQv0XamedpkGb7kW
# DATA 741o8iJ6NL29G871pOBWEgaLZK/pkujOHePnYejgUWEgBUpa2BKysTVToTVCxLeMbod/xnSC5TvWo7wWg6n0EhxHxPbtjpDd4mj4
# DATA AqKjVI9XaVEFbNLzybCfo23sJtrLZ4rz54rczia5zecwyxuFqotvQZ2gm720suPKfYP5ENZWx2Bb1eLqWFg9DCSoqAhVX9oiGcIu
# DATA boWM7CQSHuIOvQcEQgLyqYEjqcU2MDNArQ070sWt4Qoi4+0V0hw61OhZJhScB4P8G5wjV5NnPjOPhF7P6bGHGb3kYMWJ56V0Uz5p
# DATA hRnx6VwpZIdRsfiMUOhZMILLoWCs7S0lgM0qNFn77F45RaGsrNwKLWYJCkqM9mJMbE+j4LqS1+ORciXIlNHy1t3XKdaYTqZWf1VP
# DATA rFRZcJskocvzds8ieJ+XvURH9zKK6d4OFgkigqPmHinURYbnKtzQVXnOmztFhYYTS1P8bfBGBrscbLNorgujo6IdKVb8ZhXsMQV0
# DATA ja6Gb5qgVdjg9SSm7C3bvCgmF90/vR0lM3UFvM1UUSEHN6fd/r3kf4at8g3lfl6a/3l97dbdtbe9/M9rt96582/5n7+N//lJmfXv
# DATA fH65/Mw90Drk0WzNx90cEjGbn/OT0SXzNteTx4vZ4DEg/hSkcR70lOiQR1M3n5nHCyWEq4N4f2N/4+HOx53HG/ufaLHCKvOt8Tw1
# DATA Z6OjxIzuaPKMvD3BqU/XoZMN3+JMwzLh8KON7a2PNvf2bUZicCnGV2DsfrhBT+/SI4y+1DmK794J8xlDUhhROxrIt7Y/Nt+o9+4L
# DATA /eHdO5HOmVIPNh/jNLy7srevetTZ3niELrcNk4SJiPDKH+082d3eeBgpsCoyGHJhFP0jVZED6e7m/c2tx/umgK3psNv7YjHlSnYe
# DATA Pujs7T/5ECyT6XvX+hPcZLiB3n8P/puMuuNnreuD8fX334OUA4halA/mresICqqeYjje+xxt8t5N+vneVD+BK4L1RX7v5vT9925i
# DATA 9RBLsvVgc3t/66OtzV0KVOpNTqZD4DII5qaR3BDI7c47F09/oLbGJ5ufRcoeYRaAu3eozP7O9za3C0vdvkWlNj/b39ze29rZ3kMb
# DATA UgN6hbFFvTzHf39I/+TPn+G/8xdzfoyyWtp4weVPB4fqqA6PFANOL9Tu74266p68pyabrpX2hmkUxrkOZuuEwJE+aORSwMhysEhW
# DATA 4ZnepA+ePH64dR824h/t7Wx3vrf5uWMciUNDurCQ3HeYCcKgbUbthkKrQoiRh2fzwGGHoTmjgLNeoF0FBMqOgKBkQa4mse5YxoaR
# DATA PxiIp7uD3gIDU2idIj43wTxubX9/4+HWA5xFdY9Dyorf6OlBEufhp3qoHTZbdOZkewGwDUZZVb/W30WlRvr0KQao4YuSjj3Z3tv4
# DATA aLOzsbe3uY8kOM0cNHdJ6GWCPpD046DucEEllN1rGt9VQ4wYmHfAGXnbh0aDAPsYVOPG6g80WqP5s9PAg/7dtxGxsTubR4Hc4AVM
# DATA wjkFBzUa6QXFJM7mAlqvkUY/9rpR+6CpWO2Pp7Pxj7uLFz8eL0Y/VvTiYF1168ej6Rz/yFShp43GjewD7hXmG90KxfQj7oULfp+Z
# DATA gMl8cXQ0fKG27+kAUuTw7d0SoewKKxpBye30JyjnXnrfOcvKe+/95NbbtyscgQc7jza2tmOpyAwxwxobM8iLPsX1UatFh33YH3fV
# DATA T332u3lvOFS/eaKKQCsvc0J19+QZlaiQnPuchquhckoQRtWWkKzp7vqFfoO7RLE6aZkoDvKDyYaylnTrJC+NNMuyy058lEaDQjNA
# DATA 4nb84N5Aige9yeHWZWpqqJ12PJlV2NcEi2G39f/fUz7AdKi7cHeuyCa8AIPqnMRfeDY8VFOZo3IAlNIv7qytLWHZOEF7nz96uLX9
# DATA PdeXN56RoTx7wpLG5KJsbN9X4vXOrttobZKTyytcshEllOwTxU1GPRdLc02U5ZCoMluf7m6hz1fBEOy8tcS8CU/fHF1yXn82sTPb
# DATA O/sd9eHmfdWPzy/dEXRDuHoyi8o9VPU9ebixi9edwnwUHbLOEEXB4A9sO5Y2RtIeq4YNDrc52hwve0Me8XYW5Nq2ZzmugeycdL8Y
# DATA 2CwgNmkJggS+/bbTbftn8bFCimZbDcgaNopjFU3ZAcfm0O0hjRs6UTilaCvq0KTYhAf02/M7nBU6DeHECuuaO+zQO0gdc7vaeOI5
# DATA bzV1Vb3pHPVb1GKgNLYDibi/F+Ue4UYiCUjM8QlNaiX9KNUjg+mNslHL8D53Ukrdukrj++yukCeAN4CfzaX44AgfJMrF3vJmRzOa
# DATA CTgw2mkh9hK8/nBre0ORIHgZs0F2RBYYbC4T+ViU7DbonkQwx01YKJWomJVFw34L4mUfuTGf9vmyfCs+XUP9zsOtR1v7YYYV7m1R
# DATA jpXu0XwwWzq6WCYW9Ny3fR6OJ3VvCPL3CYT3dMYES17DVs1X5hd9ZH6ab0qEKxz//U82tj/efBAmdymIW3ZITNPbxCZhvGOG18LA
# DATA NSMMNN2gWNcqLAyQ8Q1dftxXyukHEWe9ecP7SOyWBvlGUYw9WG960Ls6X4ttAy6AWLmhO7FY6FKqEKWC2FJMdC2NudaKlitKUkVp
# DATA RS4jTNES285dOgQ6oDnMZMhT4g2yv5KMV6LdbHn0VgF9vpwBcen2CO1+8gi78y3eRNgpnbOAb0a5OK8JaNm0Tr4WU+9Nu2dQBrgV
# DATA gcwJlb8T+xzo8stThlW51xNl4zofbe3tbW1/HN7une4y1FtL99tXNVrMmaczyvng4v/MBkdDAA1PdbOg9YPfAYvDhiTQB31r9Cxc
# DATA wE0DQYlf8QWC/PBT4H9LuJzWBDhz8kD9K/MyqOKz7gjTU0MbiAPP3TLZIxhBClBkCDO+m8/J/7TG3/O5TAfPu6M0K8EittU0AEiz
# DATA jlXdn+BrQifG+DqvWMNNK6W47RsYOvA3HguPogPd99v2cvROZzX4kHCP6bM30JdZF1xjoGKj+5KK7ri6eu9sPO++iGqpFR9W03h5
# DATA hXWkjxHNGCrGuqcZY2w4R7jq2ZSCFwtdZDSAigtUk6TZxyxReCoGcxauroGVJu8dD0662kU9J+Uv7iYodKDft/2ITfetd7AqzZQW
# DATA oSanOZsrDrgP7YKRQFGByO0o9+Ed6vYdW+UVuxQxGKn68W6tmnGBiMI+epOtnvBcD/sYSQcGPQolMFEMiDAJwdc4/wHXCts4gMra
# DATA rsLZGv+kklWXxWLml9WQxtrT6lqvTTBieRmj+GmD1NAG6lw/h81+0n0xPFmcFCV5kRldvGQuPOFckzHb6QpBj1kz07m+Bq5BNW9W
# DATA b99dy9pZdgViI2PWGb8SZ4+WqQw5nkENzCaA17f1PqUQe71RrQX9Mj3ED5yY+lEfUQphu4WZYpwgKcJoioZJkX3NharUI1QPGz0l
# DATA f0FTECU51o3y+MTwuTG7UdKnL9bWUMGt+8G7hH/6xDtbgkJ0+QnSeJTn56Tfv7hwuqMFexylsHmhATurKtNT1R1FeO5vfrLz8MHm
# DATA bgcAZTc/2/d6QjMHYSs1b15dpXCKaUWoF9q8RVsRJvXO2p34qyj1OE+7h5PF3Njk8ddN0cBFY4jJowboEsHbtJKmc3fzf3iiLpcP
# DATA lKT68eaeFR8dzKGcd6cHRQFebAAZjuZQlJdNcK2T6Mg+0feRsWd2xW2rlZxkTbB1wk26kVYaDYjbat0ePtwCI2JoyDcUtE0EodBQ
# DATA 5Mn6OgfruSJhTUPVNFEj/70S/pBdSC7k3SZI0FPnuW3VYehVSMwI7ZeBLwRMWFMfASutiyNSR7cVjeNJ1dSTP1lM5uwFnBnSEBwa
# DATA G+A/EHiSJXSJ4Z4lidVUKjMpq2CvGGvqcrLhuuGzQVDPFfHnxUlZheXfX0GO293cBrogxbjY3qHlQz8uM+9qLtQSzbX+mh6D/Mf2
# DATA aV5mKVN528RgcXBNmnC4Mk3EfPW97Z1Pt4myasnK7bzYb/mBrr5ttp4xnZ6Ne1IRJnRdrYiuq5qO4ltTfweaC1QkwZBiCoeofrtM
# DATA aSMjhklkD5Q2l9Bmf7orB+uE0Wx+dv/hN67mZtUPhN8UKLtZ+UvDxguJ/+potMiPXaissu3iWiA83bKvijJrF+igeTmIFvQdtw/e
# DATA 7TURVcB+H4NxrrhRB10tWpxiAyhaB2CVOONjPlA7qquWPG/V0joQ+Gaa6XxbWXCD5X6oD06GPZ5a2ZmCXQCnbzLrzs4Ssn5K51Dh
# DATA /ojTvgrQw+Bh2oD/3FGM5Hjwgg0ttC6mtro/IxFVcIkWr/pRXqJy5LXT7Er0L0z7HY/Oj33NZEJQjHzW6zh0QB3KfN4pIA2WsjXk
# DATA q4AGMPGlNguMrYw9YMqZncAvooYEZ8LfnGnTAEWWmjRFx3j24ipQddLgHmmySXO8Ko2CQtSCjPbwuDijvbGDzAY9dYcUOQbmkznq
# DATA 5yjAFABpOYUhN6RuhSI9Ib9vujeqGQS/T5HkcgGMXsq8Da/LuoFRDkty7DUVyJizglR/4YEp5H/03TfKAdXb2XDATCdHY/1M8DbM
# DATA +C5++bmMeGTh0LneZtQnEF6iwFxYSircaGNghtOICzoosnCJ309CD/NmocdZXLjb390MTaP+mYJcAjjs5CaNBBcoPgSyV1EptFip
# DATA L0eTUx0WnMegOGRChPnw+UCzAf27M5/UGE8V4rrU3qtlRRNY7n6Ei/k6XllFFqA41oodGK6oSdqS2rDiuhl1Vvy9Psr6e5a4cBeA
# DATA uTr+ZTHSSwX7VYFxUQAuewEQq0S/mqUuj1fchJY6vtVyulJYuj98NsiBUnNUTCM/7t56+26tuP5vwrEiirLzGs4Wsf9dwgGjYG3f
# DATA oFPGNXd50AdCPxiOJ3gEHZ8I+YX6mTWXesxWcXEoPoc2MbDb89LPiOGaj5f38ZBhAqRzyYm67wI25N26rSlb7iDM64M1NitlHH+d
# DATA CbJHp7GYgg9bDRte/pGd2VXSGVf4jhReZoLWv+HFr+bKU9DRb92T502OPmA/iCxoOU84HN4D6mpFf9VkIG9UTVAoNl3C6YElZI9k
# DATA m0ucVrexeJRlsn9GX4NIN67CxnixSwxVx7c9BlriieuO6VL67oUxiJmraEK4V9Ur7hvpDbi7sXem37UrWkW/GI5JK8taLVTMolrL
# DATA 2uzgtbrbhLa7q9lR7WNsvM3p4R2sCAQq8JuLDPHAdryKtdD/JAj6MdpGLMgT0cZZcx9FDENUgJW7du6DIRhbmfNBxGZW2Aauhjfe
# DATA TzY/CweK5SoFhlDEwL5VfVotNstHw3HidDg0ssUMbBF7PVZX2nkscSmjpux5BadFYDgDcOOdjiZngKsW00Dat+ouY6JnHQkYMyzN
# DATA MBg2soFXn6/rBGiuIknqQqmKwMdpE8mPF1kSRqt4rsEDSDCJ9eGWpb8va12EoaZBwMvjwQzxItmXpABkPM52Pnyy93noM+Lc6qVs
# DATA K9GQyoTqiI4uNkNSGzGeRzK3ciz6Sf68N5sHb+kxhkkrmcV1/aZXD9XO+PAhpMNZr6KhC+C1nKtFlSQyal7E7+0Pg8UqR4K/zCJd
# DATA PVNNR/UFodtro8ERREEOnx3PXUabn+UNoMSK1pw4qa4Ug128SEMOi0ePwLWGh6wFJpiDxv0HDx9yno9FPugg3IEA8zlajBkFxGwp
# DATA roIgLtUG6c5vOYg9qpPmq6JUnrZDumijO3uGPQJtHPet10HUSvMLnD86U/FgyeuFet92WwH0Foi8bzmVhPpRmHu8H8IfHa3r1W9p
# DATA TeA1/tWJKFF1izWnAhSMWaUPLygDaN2pxi2Fb3SxW5gkb60whTtjsvfF+NSq0aJaQx8WgNBek7Fg7/M9k64AaZr5tfN4e2d/78nj
# DATA xxcla0gHgw9PrYfurqD5U3zUPLEmFEw/QQ6SoGDJ5+pwwEw52mv93u5EzVxMeU8tLN7ENMNx34xNUK9s7G/tbJOuZU9k5q58yCJn
# DATA ZOnhKjw9S09QdDQb+zuPtu53tDFZ8dvOk+2N729sPQR3cukT9K0ct6pHLjh2tOykmME/g6MnNwwUE787BYYjcxS9KuUxY6dgPmdh
# DATA pW5pudf4k3Uf0tWGtJYdx3BVlx4jA/RUyKDRloVCZeyYrYQs9mr7icxbPHPSKOCdRrYnXdNu0Q1/nTraXO59YkgGYakgVp8QL13D
# DATA p3FhIUIhQBeiMIpkarCV6V7eTFJqLU/hbyOUwnXOoTe6vZaoBH0p6TmI/X7lORsWdGnrPcLvK4Zwf7hx/3tPHiNYa1lIOmVvCoT1
# DATA uApgAsCRYKlT5A48z9D5SnwbWKKjqoFZ91RfswvuCM7twOL0eG4jZTf/MBeDyJVts7qYBA3W+ak3UJKWs4G6s94x2AWaRfoHLqD6
# DATA KpF+SjQSb0CnYDtoVAh1RpH7tnUJjGIUqBT4Um87ijWEO64Ip6QcIsO91vIhdpyuDuRFPVRH6AnBKWsHuZZrUe0Al16uHuCCWVZd
# DATA Q0AnNpWSjN1Z9hQ4l2QKY/C3oSxccDiipbNI6hKzYT1aAFED8nQjueuehuQTxRar5OGJWSZ1MflylaphE4I/eCo8G9sQ01xQeOUM
# DATA 3GoGzmEXXKSezCdfDJQIORn168l4cMrQinVmURK5Q69DjLSt2CQLBV2nwG7RtCPmCRZhUZT7g+cwp+Ib92WlWynNMerDPt/b33wk
# DATA ZEC9PZwm1GapCfQycAHCKRJuDV40PVeD0f5ra25kT9FKCjVOfEubgJVoSZcGG621IaLNZF3T0WYpPasHwpckZs0IJdOUuIlbJvyc
# DATA 9n4zeZ2jdJH5vkOaP+l9Rs4yDg9NT09PKYQNNqEiW/GdCgXUi8vFMTND9OYX94X6m48Qy0uczgfEBrnbIVXGqM/TpuSpwan6Gw6c
# DATA M4VQZu8NzKBXq14UPtspHW54gH9cyBgss5uQN2s3Xg/58EZya9kMmi+ktV376zkrJ2EIybkzCuxEMtHRcDzMj4vomaMH5RuE8Jgd
# DATA HMLm96Uv3Dkyy9OzoIjjHIglYpRB5AirQlGCpqPaR5eiIt+m3c+jyZyEDfRKdwTVJKqGSEgxJ7+kcnU9Nb7+sVoHWpDW8FS8wRkq
# DATA adyo9riKOs16Fol8phuRy2hk9CIvct3uvyBBZ55HU+os20pUzQ/VCRmjr1zhnpUqSS4emv/0iytbALmCesFxfH2xm8iZS8eYajHB
# DATA qgv6ZCRxS07enExewWyHnfWEVMThDK1YVDSLy+5isG2NjS93QUxyDy/RMWm6okAfR/bzJXxYhXY9MT9oESIif3S2YPEqCPRYrPAS
# DATA QYtc+RbBxU2r0bgrD/DOUkmJnprqces6L3Pj2N/d2N7buL9vo5U0RHnMIG4vNSiVFt6e3KsDV0Sqzyp8w92YK5cRRiOfCrZjRUTL
# DATA WZZyvcGLqRJlMUJS7IMgf7uz6AzIThdPODe6ktdcl04V9ciyi0hvMUMdVuu1ZCi2Ez3X3AnadPhenX/b5c+0YRIyVUF540+C2RXi
# DATA 0xlcQ3X3zX3SnneblmeEm8XOO77BmWnpDixV+9O8uqIupf8URGelTBAp0yXJ3eGIAZdQEXBdfTP3RrIxCtZC4iT0wLPhMwwGc4+W
# DATA ++mKaxQPx0W1ZOWb/pK3fXvGng0cOU4vL8w6JeLiiYjaQcyNiEcqb0PxPl6hn1ZsdFupJ/4B8EXp+DGB+4Y3Sv7A29XFY7fbMnK9
# DATA xq7aRiMyLsq3EWFU9NRH3SsURwNTPbVv6nQ37iU6KShQPTwPJbSoHj0yOGacd7ndlky8WKISDc9lhhIZgCSB2MFqXIVtM/d3vr+5
# DATA +zmElH/0cOv+fpqV0S0z3OXHKxxWuJLh4pCts4BkmdNu+oS5lvjjpdSydMDfJm/kAtcMw3GTOBdzsUrosxHetDyVoI4Cs7JE6RFl
# DATA bYQtzerPrFD4kcY6nF+/Jd0Dvq5JC6G/FHzpO+c7CCuNNPuM7V2r30nSZ4PxYIZbUn2oz4mn9zGeik0jsBnfxSXCyIW+JatL8nzY
# DATA HVG0tT6tjhsOPyyOQzMuGfGor8vEORudw2VCnXUH31Csl6Om0TEWlw/vIvOHYRAMGQAuV7HAraPhDINMxpAyiUvE8oOBnR+LFmc5
# DATA 9hbF/9KiK0qADbg2hk2Xe18HDjJe6BY1VzV0KxY+8pow2CGA8ftkE3QiS66Ru63OXZJVHGigzXMWHKQnMb9BYBTrtwxZLKkqFhJW
# DATA rUeOobmoY87YUamnfwXKONPbegi0l73uCGLhwlXiAMp8DAGUbTB7HvPldeH8tM7AZ6qubXGlYDJYSZmFFYoQXWYG8GaRg93GdA50
# DATA bCSjggGB4+dFYB8xjog15M2xA5/h8DPDuSTL4IytjM8hblA+VkcrnSmiOTnB+BCMOdfgAOKiJk2QpageED0OCkeuytAmSIAXcYXX
# DATA nbBqMfOIvACoa+bGHQ0IMKgjlfVRAAe0uWdA6uyaOQ47jsHNng2ryom4mPNlzJauqrq24d+B9lrNSkxx7YSg03TbOBeuDX77koEp
# DATA VCZVSMIUPZ9YSl7lW8WeUYFtiPAWocdClHNuIivCXu23SrJIkfu/DoB6PmD1TxVjlemU/s6/rIhJjlLvCiSDEDYCimHuXtFwLkku
# DATA TO/cgBmXJohC4nlbkglRhJ+1L/xYD7mhrryBqm2iS6kdI3wgds2IjCKuQi0Wm6t3nrR1kf1LUhZNEbwF5fC500BR6NtB23Vpq1f7
# DATA ykT6lQgPdf9z88YJ/yvsQOlWid3z4RmjODmTcZWpLgGNIuTuybBHbsTDvvpweDQczNCUI34ympTufm35JrHYnSCZwhNRXasV8vHM
# DATA KjLzwUjr9WsV+b1Hb4j/cyrGBg2xxiMleDPDMluCZeJX+o1zc9c9ikJrXRpeS4JPOhhbuh2BsWVj+78YgATh4/oE9v8Ihy31AvBl
# DATA WN9NiJVEYUoQ97PLolLOuzN158EAcOj3zSTAy2BWRgUNpH5hByS8EX5ieuJ7vloIrjt33AEwhIfFrTvn0d+QKEAMWKgIL6UVfzZo
# DATA zJ6NJoe19EaaZRd1QP5rjbonh/0uFmv6GeDqOpcLDSGmq/UxVMYDVoyF7jwl7lJOhGvTbGMb69rUsm08MJpjHpsaVtAjg0VAn446
# DATA bvnGuChqnR22pG+GQ0odtx8zQwW+P1WUd1HfH8dQYfQ41yI+IlWDz6U2/LKOjh3HgikeBVkgpXzFdLGfCjkyyn2QBKZ8E4qKYxHP
# DATA uyLxrGjzOdJXZExW7tIzJcUujaWIabzDyxoVrBvVYse2Vng/i0Kzh18X+yFEile+WX28ub25uyEMyt/o5eqq9w9r5xc9olKZF1nB
# DATA RUXciGxUQ0xX9KDQlWGYzqXiK9KqVx/wPSq8aWbOpbKsXNxDqgzSx3gSdB5vbj9w0XWtvaNASr6Maic0bUQ2LI6votcE11RpnHZ/
# DATA R0ghG6xJECq2ycdcFWlePM8RZ7ymsDYZAt/Wz8CfllrUA3stazjTo37HW5eoLz9fnKnx5X46NmJJNuEvkvtarpYes3998HrstLdU
# DATA 3rTxWlVZGG8aa4mse30w3vvOoS/na/T9a6oNXJWBN43O1cObtALHZazT4XJ2yFKpgNDTAWtDDaESYZ+7+UeVvDhDV6ln+HdjY/Zs
# DATA AZP9GN/UBKx0K90iBp4cLsZ9xcYTRf66owSIrGYXORLGyWKe4LyB5gsyMECf84ZJhAw1A6J5p8uN1dLVVYnMBprL1mOjSCj6gqTN
# DATA 0jICiUVNQlfNjFGzln5Hs7c6I7fPav1hCQjYS48mjISJudo45a3BHF3hM942lTuoyfOq2ESaDyMEG3+H/8CXOW6YLJpeHF43oOPB
# DATA +acDHCoF0NkCP+OOB247+NLJvmkdAtSbGHvxy2gxVP9mJXmpZY6HTfG0dl7VWP5koTqTJ2J3IlGMTmXd7H2zFaAX3j4N5skROd0J
# DATA qDuzVS+cBH4TVaaGdv7l82znrNp8+ZPD33ftFPaTxVjdzWAmYctA1YtcUdWCOXFsJtE50cYT/GGNF3ILlM3KdDZUR0JAM1PTVbCZ
# DATA s4B1rC0zdEWQQ4IOnKdYgpkK/g2X/rA/Si6Ge24LkAjyubrOz4IOrSuSb46rSW8Dyjib0kUkCDAntb0St7M6VUDaALi4Ij5Rp4Oq
# DATA rk4HVqPTYT8F6JqSb+c15Dlqwv7g9/c/4E64j7SWsjE9e9NtrKn/3b1zB/9V/3P+vbW+fvvO7Xf0M3q+vv7OO2//QbL2bUzAAlAq
# DATA VPN/8N/n//yMcefXSc11vblev44iy/Xmwfn1Yf968zoKiHNFZ9SRu16/jrk11OOXf/vqJ6/+4uUvX/3Zy1+8/NWrP3v101c/efll
# DATA 8vKXycvfqb9+++pP1TP15OXX8NfLr17+Vn0sBCeo4v9Ur//l5T+qwj8p+KqeqH//QrXwm1d/rYq8/DW8Uo2qoqrKX0Fr6v9+pZ7+
# DATA +tXPVDd+qv79G/Uh1aiK//bVX6mXP3/5y4ZqHlVh15vn13XmF9WJ9671Jwg4gak63n/6dPwe/JGMlKTWevr0+mCs/vP+e8eDbv/9
# DATA 904G8y7mVcoHc3iJWjh8j2/g8MPj58PBKQAwqT+1Jg4enw778+NWX0mnvcEq/qhrm8NqroTGQWvd1nU8n09XgU88h0/vUy2re5Bt
# DATA bTg/W308GQ17Z14DLMyt5rNe8jTNB6Ojp+m9hKbcfzg/Gw28Z8OTZ84TdMpr3ksm/x9777rkyHGdi75KOWSJ3SKAAQr37pnhHt4k
# DATA bpMUzaHEcIj8UQAKjdIAKLAK6B5oPBGUZFtnhxxHO3wijuI44mzH/nH+U7K4zU1JVIT9At2v4Cc561srMyurcGl0T3fPLSWSDRSq
# DATA svKyMteXKzO/r/cTan7105ScH27uBWlYprxYl0D/Uha4ll1drR3LCAr5v+cdR+mC0fM87MXxA49FdggtH40wtxmRQxrF40HKLnU+
# DATA IoQdkHv10gkAuExKoJPtIa5O18m9TbwwSLEQMo/hXCve/flisORn42QQTUHwpDhrCRgCmk9APcm5ZlO/+wFi5oBJQ+xT8f7W++tF
# DATA FM6943hMEPL2LbnpNu8MSsIxihH1pWSU3SG+3wpSspf0Fq5X0uMj/MbYFPdOKPlbdPHVh5Mxv9VOiVspHYXhfF16aIJKP00v+Biv
# DATA KOrHpClA1r9yy09wByYIYXL39i25kT5wT0A3gUghmwgHk/C4PVRw6tRZxpQk5+lBNLNz8y24Qdx0n35A6yg7uH0rkN6Gt1rP9zBB
# DATA yRUnW0REMvlWoTSmwTFhnSgoj4OeVMt7wF90OToKlPHhDRvS+8FxmKAfc1rWXSnZTxSm5r77swAd2FPXi7fDBM29H8IeT+LkAbcN
# DATA 33qL8qMqFQUWiDnAo7p+bitBqawqZlhVwhMyMtXufjQKqAlnwNbm6ByZOH0mzDetUPK1u7dndFvo4VnqHktvFBzTh/gYUWLoFY64
# DATA A0CAkn9GazBchaXGFY+epek3b7wjRE+9bY4utowXaDo8rANeuuvSW2d3bw+i4yzfMjSkRcvoLebzQofJN8XrBFb1a3ohzZ/B7Ksq
# DATA upAKFiLj6YB6dS69XRrtFuUVdi61vaba1QWpdP/uDxJvFlHGFjOqJBpahguqlDgeo7p9VPcbwbi/4IXP4TjmWUQYyE5yj0d7b5AE
# DATA JxhxsIMQNUztZYzDG8ShNOUgnIMXkWYihIEX6FuUcawwM0UOUyb1Y4L6EYLpUusXsT9T3lswuLu3hzQlgCXO8j2KrMuuCkSPZbaB
# DATA dDPFK0qPbryr2z6XlUw+Dc/c45H9O8Fkdgjcfxz0l8iQ9+//5l0o/9JqOte3MCihPylfTk4/e63z9s7bn+ftxSwv4eSv2MdfzsWf
# DATA 7+GfIwd/xf59J/d+Me9+I85dLNIuvnHoz04P4gH/fN9JI32chtqD3tNuU8KC9Eb27tp/2kUGrgmyYsZDddSSyk5mxeEZ1USqCvpR
# DATA ws6XA4GFiuDqYUijXXDKYblxGCQsGjAhp02WNS6xA6ZCRJNw4PUW0XiOEmB8TKXIlNMfpniE0ZbOny4B3pB59L7GA2kREAgciKfj
# DATA ZcV7Z64xXB/q5PD4qDhyWxyxzpbHNRQIBvAwHKbkLKJRygwL0NfTlBmTvPth+MD7jGwF28L0IsUoHM845oVMesFwiFYCIAmG4Xxp
# DATA Svg38SLJfLQqGiGd1EsWUwM1e9hWFSYV7y0laYQqRTkWM6AV4ExthbDxlDEM3QCxhhggiYaHFPcE4+U86jO6obKFyRx7BY6oCAH2
# DATA cehNdEirPwr7Dzh0yktEHD7NZeY/P/9/UlVWRIt5f1Haj2eUDuNJq80q3htof4/X95lbgwq2RMlVWngCWT3GK8IJtdRQJ8qRW+rr
# DATA QURj0TgsMQ6EXgqAstTtNMs59Yk5NzY9Q3eYGvH4CIIyrNndN+OTqcA8VKTsYeuTxWBvXCFrYqdySwoQTlmlXo4Rrh+KoY/iVJoW
# DATA uxcThvgPwnCWdeqg3wf2H8foDP0+Xz9CQhG4GEHxxJVJ3gPppBXv/ZjvW3Cr0e1hwk2GujQ9ConOkOFRqAcJMp/3MNpEcykCJW13
# DATA F6qxBRk3m7nqrbpXhg8JLKKIJ5SYqYohT15yDfkO5dhsgEpBI4J9fwMZYDwcZKEWSiJ9gnUQIIsV73UMPrKHAU2SwC+GNLYoc6X3
# DATA 4KQY/yYmpdD+pac5uzmbnWY4O8LkGwP7l8H6VwD186CJ8P53H/XihwRffgqhnB5baZmuPMZDjwjxxONxuRfSXDiKk4N0QkmPHiPd
# DATA R5MgIWs4qB5ipeQoQejn4DhI9srlWTALk/3DfjymR+QS4bL9Q4xfB7X27OGtWqXV9OQXpLV/iP3sNOSflE+SYHbQIwt8UKayDR4H
# DATA jySZaEodJJofQkWgvMAmVcJ6YTkeDqlABxXfDyePg4MR0nnE9wygOsKdpEzG338wpb574M8ePhYjKUXT2WJekn1gJTwBX/OIs6je
# DATA pe+syN9HgyglN7ykn/nVw3H48JC8xdG0zFsHD/ohxK0Pf0K9Mxouy6p/6cs0PyXQAr960GjMHh7OBBwcUE3QmOnVKjX8PZQWOKjN
# DATA HnopTWkGnlV/KxWNwWM6z9c0lVdfVq2ZBINokaqf5UuJciDtUT6RPLWa1UOaSqWUzixmle7DQjUeYAKj6qRiupiunezKIyubNExN
# DATA U9l5tWIOKqkfM0LFrvE0HNzB4vWnj1YKysW3ExATU0kcUMvAqwwexbOgT7PBg0qzqUuj5oBkHEMCCGmZ8GAED6QezV9koyhcExMp
# DATA XNQGU7x3MaFuscxffURdGxZzUC80Kt9Fti8/a1umpnks+aDxeu/HPEViN0698tN96yKaMv50f8WGeSZ9UKtWv50zuhYZ3Qbrwuv3
# DATA d+/HmenCcitty3C1sdV1IQr5L1kXJf8quz51zUOVVf4sRlxeHUSo25XTUUJfDqqPc8kRVv/0kc5c9bGpEKsWap0qpU3GFv00PGDk
# DATA RG7qMc+PTP8+SqLB4RENQ5U6lyzXTapVubvCRTLPbBoMOJk2Uin2fzvVBqU6hL4Dtf+jrW2kS1er+E2dqlQg5Ss8Ii/+yE64Xa2a
# DATA R6pepUGPPB7VSiO/NKqXZmoIL8/jGT0+qsnoJ6/D/AowWRIqQR8a/m4y2/MrDby61Ko0j09KzQq+7NOIXm2onKo62T8cExIik0DY
# DATA FRmQX2lIYA2PUrlSrTfp0cNJ8FCVodbqjw5Vpnox9c8JFbTOmfZ3y1xNhtNSnbLmc8Uja7XOOVmjvPhNVGf+3fzmuryZXuKpWqcU
# DATA 68UE809yz3iMCtZFa7X7o8fR5KiUHh8Zq2HNtUOrvyoDCRbz+LHMiUu8X0E8uuoqEKar+VUy5BImTHt40it7LYzpJiPipOyUzrXV
# DATA ouPicDn5/vlJGE7ZkmuVZsGUa9WmGVZMta2z3McVjl5IXbalLhtSl/5qXepa86tkEGv9EM0l8gXicYHRA/4jHc9XrpX/PuZwyLm1
# DATA UOynm97uBeK5VFT/DiDwp0XocWCQymGhWz6uIBr0CDQNfOMwehgODn9a5hgMlfsQnbJcQysfQtuDahoVvWGINsMCyskpiwt6hFTw
# DATA 5OMKQZpYD45lUSdsoe3yox79x+x9w9i7mEzTg9ow8ejfTeMbd1BO36sQcqDXcFl5iNWwJmvSRpM6gtw9jI4WSWiAZHa1H3A01Eqn
# DATA 0vGTrH+iVJUOv1ZNJc63hU7h+Zr00YoC/IWqaVYzs+a719u0epgHpHwWdu5MdqXS8L0y/DXtXPKLPBoM83dR1aHlHu3Qlkk4o1nh
# DATA Xr1Edk6NslctUcvSsJHl6HGlHySDR5ZnsbxOi1190QrTRTLEYfFz8MV2OCrv9WYHmP2X+6NoPFgtJt9SQfi8VJksaFL6yAYIfIUS
# DATA wu+28XSlDk+wvd9GA921fWo9fG7SINugf+v0bwvQqtBObJ+5BuCYXb67bADqxsEgkcJoKGU+mM5HUid7/nTf02XZ1BL+Kmp7XDFx
# DATA 06Kt0zBAxcIgYW7xFBqQCjSOH64VXh8fkCJilZaTa3fQt/mqZzu/dhXXqTzRfBcbpcpUI44eXnK9hOVzHlcQWzBoz79Ou8SbeDFn
# DATA FSJq31IR+HaBHuiv7YGclmwqfJQbrATu2eO8p2xuiw2okrH/aKybUVp9oS7D0cmIj2VitDqgSRmPojpHB1SU+dKUkT1hRba/5zB2
# DATA palRs+p+vgwrOha5Bmk37NJVD3FXmRdw1FuyOOY4erQD3CjMUWjkoHlT1A8f2VVSnI/p7qi7h/jdijQKTS+PLBBlsl7dwU3Is16A
# DATA 6QbNB3cwkpxteOabj2/AdKsdwvYp+fHaq+4G0PK59GaWY1Y/peTcp0ePCnED6iDBUTE6ItB2i22aBvJlEpnkbabTWp1UbuiavaCA
# DATA bXVPWvGtBVxQHMIFEKgkPZkU4pGDmjXPqjV4pJSukFV0MXgzCNJRmK/gH4+iwSCcfprrQH8hQoTBdP6YutsjEwd7yNDdnhthfpC9
# DATA r3FO17ersrOpYxfCbsF0eYIw9GOsjUgrD4NJNF4evEEQKya/XPrklXejnt5D/148jT95pTShP5xuvs9TXQ7ID0fj1Komf3d7VLGU
# DATA R4WoVDFoVcDr+p1ebnbLXVhNos7rrod578g59tXEJ0uxbrv7daBzBwBYNPlOlkur91k20IR/VTfkwho8U9ktPkkjdhatLsxEN5hD
# DATA ZRaNx+UkPjkfZStMPQ9nptX1MNrIfsIgbvp/Qw3Qc4TwOL1iL3jMP+mGoyFyHMxSQiXqgz2Bti2QHfN8VJoPZFrGdXGA3OT86E7G
# DATA ON+GtR5XKAfhIx7JZQA/qN0q19g3WjEiCzQIZogX89lizicbipUlcyre7V/Gss0aNItjbsE8Th5pt7sOy4pF64HOGPTj/zIJB1Gw
# DATA Z0G0Fg1r+482Bh3sSEO9hbFXRRXyvUVhklXvxMYipzEw3ZVqsm2G56cb55+FTlnHzNWuyvx80gRdmjxW89zoQmBMg9XN+bFfvn4K
# DATA WcdiQ36GuGO1rACGzdNyf6hjjE0LpegH79pzKds8/QJ81jB21S4adbYLrsOSRrkb88NhGQm9sFfvZo2Tm1D4EqZTU828e9i99DsX
# DATA lweRNfMfHsjJlEy5Z7ykmZaTcLDoh4PyJOZmka/UO9atiXHi3y1990A2fdCHYIh+E0yjSRYyyvz8IS+KRGt+0dmQUz66L0o3LOnF
# DATA qGLAQ/Axt6aCH1bIV1bqrFGBUYCaG/ZofvrAzDaKNz1+nFsx1Lu2sEOQ/ngPJ+Mpr31iX97BrVsnJyeVk3olTo5u+dVq9Zba4IUN
# DATA RK/HD3Fj1at6rQb9w8u+sHhPNgDSd77oyUCWfU/4uZqPz0NyQbxnql6tDxpdbHy8e5tpT3i30Hu1llfrjur+cef7fuO4Vh3Rfzvf
# DATA r7V+mnt46A/rw7o8jCzmV0VT8pDhkxeyQxN5msxzCeKx2t/GN2abschwe0v8wvvmst11avOTuWovOh9kO3rMHoBwwGvhS7MBz6qS
# DATA btVrNJpevdvw/GZ1XK/6Xq1TL9erba/WqOcrZtAa9MLqaq226169U/9Rrd0a+36t3G16fo0er3aO6e+7SLpZ9fNJhcNhjeuYpwsP
# DATA uPzfajSb1WaYXSybpq+vvBSpdmrHDb82qZb9WgOvLHe7nBmVEa8mVnHJN/h+1fMbteOaXx/XajWv2fmR3+389L1GvevVa2Q+fmdc
# DATA q7bLjfaP/FYnX7xOvxsGwUqS7SbVSndU86uTcqtK/xzjY4Mu1xudUa1Gl5tN+ueYPhZy3mv1qo3hupw3Nlqq2r5IhnqAE4qPVCT4
# DATA QFn4Ic/vD1RnOdRT24NvtZqtXh0XTPSJHuH/HRpAs3rFP/hWWAubYftQxdgOvtXsttrt5qEgjINv9Yb9Th9PcNiZfh606v7gUJb3
# DATA Dz555X54FIfeD9+h6cJHwYiwZ+kebx9LaSgsp2ES4Vk9pO10O4anCnZbEmTKhvQDQZOenw86dwQImNuNN1Lzm++F1KejoCRJF5bm
# DATA DouBMICzUrvSOD4ptSUQxgmrnXK7TO+3xrdopppPsRgot2GeapjVB3QMPe8ncnfNcqhSICffAP/Tj7CT6NEFlgeytQCJABZgkQSt
# DATA qhcDNx5CtMWNGPmoQHUjmM2VtrRStPPAnYrsrdgYw4brRCqPV/v6T9DVP3kFu/dokIj6c95JPuUNkN5fgrjMu3PXbIGsfLYIk+V9
# DATA 3hcQJ3vpvnWvuflekgTLyjCJJ3vrn7s3HtOj1rNqL99fhUuQPOpn0MMr2A5IueW5pfeq98krB3YGJ+EEp7xF4Oy9YLbHiRpVciZO
# DATA fhAuS94wGI9h3PveIxAH0H8lASHk5z1l9yUT0L5+h6p6z8rUq+A62z80+sWs40IvXYzH3mvenuSiMgpSvGyfLqkrlJRcObAycODh
# DATA 6KdwGjCt/6H3GEee+yPKlXrDRVLE44/tUvPhfCm2EqV9pB9P5XH9w6Gqi1z50w3lL0m+YSXTo2i41AJZplqwxWZNWYY4JL6ayWC5
# DATA h8nzvmmKEFS4f7n3ySvfksjvJ69Q0iAtCscQg63gbnU6g27Et8NCkqP4ZGOaAkYvnOZ0MdmLBvtZad5fTHphssdpfgJ6Qfq1omsz
# DATA 9+hAbSLdE1o4JC68GPSmT17B11vUnaPpoT7mImdcXslyv0iQ/R9++G5Fdlz+gI+H0HewwHmvg4vvx0jn05L3CAk/RmPIo4HdkeTp
# DATA t8Yh82588krA1RBUsPsP3DfJGN90ftGbKMe41B9H/QfUp7D19KNoEsaL+d7ePvo4MpWExwQqskxROlCYJ/yqqkKygvUN3QqYTeDl
# DATA dj3FU2xo3htOUXC0DR5gQr0JCEPeOqZMv6s4WyiNdNGbRNSQJS885ma7S4/xxwrYZ+jvm7Ixa081NSdE03GaCv0IOiHRfLm3T+lP
# DATA ccNjldW/RPZ+LAcuguPwU8pkhR58K+iP9tTmT37RmEBzGgipHY8ulCF8RX5+/Kl641/ICBil/HePb6A36ud+/KluJap/7I4HA+i+
# DATA pC/Xl8yZyfdXyKuMF4MwVdnIBkT6ld5nNsnN72kSfbSwtfUNWbvPnXZvCV5Q80ze+PHO18gw70txaICRzzhv9PhQZ3Uve3xN27C9
# DATA 4H26OFdRVfrzDtVBBZC7CFTT1HbvGLmASvEdb+3tB96PKxX+PCitu8M0FCHgFMXkfPDwahVGMp2rIoxu2TOmWs0+9MVsoDeT5zbw
# DATA q3p/XW17X7/H/VCekbR4S3uqtrPjTCgBiuOwwj38sfybN2+z4JW38fhhZuB8S6qbjX4ylWIe3tyE8jC1oUkFjYhEVjDAJ6+s28ln
# DATA Z4t/l4zxR8kAN4Mkn9mD/K5HYvm2zkT55I1towqCZGy8Fn7Zlu0DlZdPQAU6Iewh1maysMlyNtSnzoCyHv2V8N30iCaDgD4ew3jP
# DATA vJcuFqxM95YNdnVoDlSstyyYTWY3ynZ0/QCuGg/N39RILjeQ16e5FYMxvkV/Lw730jXfEU5UU/1cycyEzCm/JrXo/e3fUq5hEDR+
# DATA TfboT/xufBImb1Dl7Zkqpo6QMombfmXuaUJJKDjbNU5M0H3VQ8/qEKjUvNHRBds0mLwRJEB03R4087nJLJHLsu995zvens7anTs6
# DATA J8gUJ2RMwNTbnTuqKLBf3CLLevTmv+AsSHfjj/tSlldflYZSYAcrh7r6+UsGd/BtX+7IkpX6wOhYzTySYjySNsQNJhH5bV/dU3Af
# DATA khZbKecwTNlxUMvrFl3TGbkfoS9aRoHimHbc2oFzD9GLkEdlplTJOpH9vMXhRoU49vbv3GXM+Mkrb5tDYegmr+4B9n3yinQ9Kv93
# DATA 5TvPAbm7z+O3sa1uz99/FQX+999VPqH/Td/Us+Q4nnOo1QvmXo1mLK9KAnzYjBKgh9a/h8DTrfyt2btq/K7/+I31oM7QDs/1J9K5
# DATA ZQaYHch0B7PdwezzDma7A9kv9IFsL7fdWJ2DfqYPapvIGf+cOwE4to5v358x6x48WzSArIk+vZ3dztuK+Zzcs3We+3k51XgecYsd
# DATA KOX8S8T57m0aaYvdUC+SIRtmpaIj613WCp5cCMb8LX9Qvbh4JV26H6Ny5U3LaV9nQ8Wx7/5gZe2LYSrhgcLBf+sZ/sLl4AqY3eWm
# DATA PaB2Bx8MtRfwUDJfYlOxeX4mvAHpKOATsdqiPLXhgqaFfBx50SO/5iGq62EOQml+xvngXUpRnFS8H8zCKZ/zHfLZfXpIHeZnY/Uo
# DATA rRGsjmzSk20ILPiEu+nN0GqghKaKN2BH5h2vEOPWPAJ8npizTWiBQPYRzqUZGp6/wjFnGBxOd7MyhPfBwoR7vSkuM/uRvCOinxYz
# DATA wIa04gFL8Y8pQ6p4iCAP9ZgBkJrqNgSXY6YAGC4SQhGLVTaEF/OwrUnBoTeH3s5Db3kLc/w6jl/norBtI0C8Lt6d+9jCZtFB4DWI
# DATA bYI4zzDwPD2Ot23uErv7PJuuLofkeP2D8QcWRdSWHH2NGxuDkOBYjgnoSlZRwL3J/m2JieoOOOX1KDSSpGaeM8NVdoWjYrz9o9Lk
# DATA TUSaC5uKzxuicHES8H6jptpMEs5491FFRvZbnMdCViUKYcwB33bIqH7K5NNcMNmsV1pXmE2JjNDPOkrDF25LoFVlSt9jMmUeuh3z
# DATA gJ9lzseb79YO/OrtW7FChcV7muqe5pZ7alV1E33I7rol2cqKorC6rk21CkYPZt1gblMeEWzgJxhIJBN6L+8JVuVUq6HwXto0s0sy
# DATA 8kTH/KIZ+em51MAtSQLzJ1Vbsk5rp5Jd0jvUzJW7FuAMMCGzBgCbmopBo3T7BZUKxC8GUL5HzpDGZwGNOmpt9X/42HDKPZ+BonG0
# DATA USI4suLdGww8PhOrYEGq3WeGIb13sYaiWD0xETCedgH6dQn0MigVIE4jDt6IXRj0ttliPOYfF1iGJaceJRr8/zANhXlHSGyE9yfq
# DATA RVTFQlWvSaS0zWPBNuUsECwBsGAojZEI85ooxbSQijSVwU+zXDFeH4NA3xrl4AN7IfNlcqXxAC9Nwq3x4qNm2wE64OyA83nAuQCQ
# DATA HHJ2yHk7HH4GGCs/ordx50iFMy8YqN6QweYCZyOci+F5Y0bEB+GcGnR6JNR2eepF0RaLh/BbsaKAzJgShQ+xCJIL8VlsV5RWUFsW
# DATA b4/qzD+niZx1Z6cc1yVkZkgqgWCwTwl8i4Fkl8mw4+EQ279A08djQeqN4hP62aMWEnfJdV3xFLgApSXl7hh+F+NMPOSBgevcoq+U
# DATA mBUXJ+/05gFHM+8lcFdj4+lMieyivctBuaBPGAdEmic0YmUlg+ct85RBNkSzZGowTnm7GJAOinhEWCzVo9qAGm9Eoxm3EhdTTvlQ
# DATA ClMmFUcYkaDTkcydBMToeFk8IdQ4V+yCAVDBA08zhWwp55vBkkfi7QVFG0qoEm2sy3hfxR+HYUjFGkRDpvaj2R2AGggOsYcR+xDI
# DATA rOayBYN1lOkXdEX8whDQ+4jlfDzWKUSCjKxYmxaBQTJFXRCD6HqLpRj1cg57xibRLYX8MEzXFFBgRc6EVwlVjakTSuW45QlY4WFk
# DATA Y3RB9jpJuA7EoklLGkdCKS4YRDh7J45OcKoikyTr/RD8LwOqRMKFjP1QfOC8BYEJfuKBRFx1SJnFzmDdE3mn4Ek9ldZUp8MomfDi
# DATA yLq5LRfqI6obmY9D63eGY6QEkwzbOvUgg56zxe9U4tdyP9UHmyNBATU9D1LBwjw6ee9pck8aXVnsgaG0kvw2MWTqPA8YHmNqQMCX
# DATA WjpYzCMMG0HCPF0TxTzJ7KcyoEBfSsLGhBBwXU0pNpb2r6bxidgnegl1EYyRIGzVBX4z5vTn2FeJ2pa+SAWaIZTAQyP7NsElVlwB
# DATA nZ9aGVsaorER6Up4upBQc1P1EUaiCpMSUpPjgDR2ZAQrDLK5YZinCNNlkU3WzCdsWlkL5wtmfgHR/uPHJaOhMz+CyG+ytBV0/r+z
# DATA X5z+/vSb0/91+qXSyPny9E/0/y/Ofu2d/is0beiHz+nfX69K5/wP+uEruukr3M/iN386+9Xplx59+a0R0fmaEpXL/BVCOz8/+1XJ
# DATA O/s7eo6ewW1Qz/mG3vQHlvH5B/pBNHX+cPrV2S91Zv5Mt/xehHogtuO0dJ6D2QwGZRxfogGnR3/mOdLsozCmdJKoryFYxXvr4Wws
# DATA /nnMI2IoY0M6imY0WoytaIQeHLGKOAuzmEE2F4rHY+Wf6KWa5nerqA6WE1V6qqc4aZ38/EaPIDctrLOuZa5PXiczHXMrIF12ufjA
# DATA WPimzd3vynf26FessMN+Tbn1WG1uhTN1Ajs7NtvVS+xg7T1k9InGKWUhRga/qD0EZNIwzAHTEfkTrkem20/nmKkWditraU4kYQ6l
# DATA RPMVfZ3zzW9zQHNNz3paMjvnF8Pp7DgkcB1IQAvuXBIAvCTBzRtz/tfi+3dy/Rf1/Dfj+MU8V+sh0+B59nrXdYjxWDXAUjz5V68p
# DATA 76qQB71uMlMriarxqM4SvFQJ34RSNamqm5KnKLC9ZLScjyacihww4QraVYJHNVm2EEkD8ZjlZRZYqQVL+hy1PVfxWTkmNwyOY3gF
# DATA pTWjc4wXiLgJu1N6UCMGda7uMMMLoliE2A9gxEkwndthsX48cxo7TmPHaexcp8bOrl5lp2nOrij5hiH/ZRD/VQB+p7bj1Hac2o5T
# DATA 23FqO05tx6ntOLUdp7bj1Hac2o5T23FqO05tx6ntOLUdp7bj1Hac2o5T23FqO05tx6ntOLUdp7bj1Hac2o5T23mW1Hb8ZnBZtZ32
# DATA sDnsP0dqO6trzztp7nDtqtrDrkyP39Vq5RjSmo1CrTdanbxuThh2hkrYCIcbKXt9TrTeYhqQPqfqSzJMlVFrtPIiPnWq8DXSSO2G
# DATA 1/CrHtRtas3uuNapen6roNrTqjWbnd6qUk6j7jVq3R/Vuo1Ro3Ps+81JrV3zqj+qVeujRvu4Xstnoe8PGr3emkI0O9WsEDW/awpR
# DATA zyfgd/1Bc1WxhyrWa7T9kapFSz3HPLCintO6hHoOW6ylnkPGn1PPaTY6wWXUc5qDcFjL1HNafqvWHhj1nH6nNxx0M/WcVqtZ61y/
# DATA eo6y8TKbsfELdVHQ0e42d9O6QFWd/Uipe3xS6jCSyq0xNfujw52VdopvUwFuO7QlEEPdhaMFVyO3Y6e4KrejJpodA1bRxoe8k2MU
# DATA DOKTg6qH6EbV0y2ZE+jhfr36Ch12N9C8LesnuVov3JRbKxN3XhDDOdywH2DVWymVpHWRWlm33ZKyGmqUa9MdJbOMhsnf+aFUNWZs
# DATA VvHJtfY5GDFXeXZjqsLoyQtQiFPZcSo7TmXHqew4lR2nsuNUdpzKjlPZcSo7TmXHqey8XCo70VDwG9Y9YPGP7G9iO3eUx1SOS34r
# DATA sS3uHz62ZHoeSb2hMu5wMjh1ZJJ5lZ6A/M4nr7y6+g5l1IfaoaiXrN6Y3aIOaNBdjHMPlUjQ+zjGJT2fofx4yadz9FuLWap4f6PO
# DATA wFuH0vjgGdqaDMpkoaxvoB9e2+bxr6gqDGY2ReXFqcr84TwrM42On7zyrnXyzhSDhktVApnoFs75uCPo7gj6zkfQ8wfC3Fl0dxZ9
# DATA 9dTgRr7NZ+GMesHGc73FJqfhyB8T0MKY04wtRRHfRoMwSHPSLXwiGsyWUC5iT5PScCbnhDWTCm+lK5yW3fUMOheB+Rnhy5mcT1GC
# DATA 0qsQQp0JH1+PaReRvzWHQdUuq1X+eoVdYYL8SbHBK+Jw/WPGZ26u8HZb0H+GnI7JXpRaVb2Z5d0AYqZGl895jnfrDjN82k+tMLQD
# DATA UeJwJwY0uY/JXTcRuqshldP6nvq8+W45Xs8sd/xp85085iqa2X64+T4Zt7n8/GkLqbwcNNV07oJDbTZ3uJgtXO45S0D83KZ1zX5B
# DATA tJ6HOj0PkE+6zot1ViDb5LC+GQUEVbPlJQuujf/8zX835Shm3Kr/GVOUYswZB7OMf1UtJfKetGQBigRgtJipGKZggmcuarCVRmSF
# DATA LMoUzGZkk8yvSwMzeh9NYqdzOf4PPtY5+I80Dy1zVfPihyaZPSHjVofFVczL7pnZyWfdNbKD1SZwhsuqKKZm9NFLusCxYLYUutcS
# DATA Aiiytl6oiTJDvWgD/f3/3NxA2uiled5BM5Ahp7qBPjqJqY8mNLB5+pRfqiAIjUmLKSKR5JJmFe8d8vIAOZP4WAgpqAxMOABig6OQ
# DATA h1U0kOwfVu0UanYL1VpP3iqmBDfWLmZYuGiz/OP/2NwsaoiRVhE60H6c0GTE9JypmgjLZZ7m9JjTlXmV5ZM3C9CxBgIdhMF3SGN4
# DATA fKKaKI8jmZqdYXHOD1qXozlA9JO3kl2iG2uobFy+8Aj3680tpcd4aaqPg2Ti8e6ubIg7wTURxxkcgwubWuaIGobXLzDWheLupwOh
# DATA 0giZPRY80+EUIjjSAmo20AtZuSOaCycHdsfaP7PqxJO3T1aMG2udJ/FA//e/7u6B3oCTDRNxCRYP+IRxNeUreaCQNnepYMzs5YE3
# DATA WZD/GQcJ9snNQJ+MivZ+JOBRORiCSNAwkG6DFn/ylshl93noKv+0a1e5Hw/nXg9mH6B1smENPr5HVTQBlw04Y/rkeTA5YEboYPCT
# DATA APtzlMWnaKyE8Xg0icY4b4CaAksFIfXPFpGw1YAFkYlVpAE1I/QVdJVcMS7VQHkQKBFNGwSaK1Ldd9+PdexRcwrx7EPFBONEVBnh
# DATA oGMexHXDKuKfJ9EOejnIXZw4twulXSKU5iJnL0nk7KJ63c8Eu2Nu/+V22W6Zc5MjnWOrJiHKIw5qbVTufkZZIJ8j0rTzuKHtfY/X
# DATA oeK92kuuXMt7LY3oJkXv1ZKr2ww7tgRfMAmqeDVDic3BpJLEjoQN8iQ2gYssyKRU+1RAeAJRbkPzlzV0yVukIl8KWkBKBjsjpAhp
# DATA kQt7jdUofm62yYxP81Jc4O8j0jU9gmigCIwLb4+hAreYBbXwjeLMOjB0ooDVGamozSTqccyEEOtcWgvzHqBvDxtxwbd5nLMH2cwm
# DATA lcXbVcGJOs06vHAX6tpCDVdeJvBoJ+Hgo4OPO8NH29bcOqxbh31C1LgRpF7POux7ovtpM0VniodPR6niJlTCee8PzIuPDeaWOdVP
# DATA mby2unVlvTBbSMqWxzatLdrLG/Zqzab7C4H2wlLCpqdy4d9cTHvTE8UwZTHMuum5YvSsGBXcuHKaawXeZIWcwpwG0YDtQRaaXrut
# DATA 6StVs6h7oV8ue05FS1ydM9VK58VFcBwy1/p7NqLytO49Deo2ppKQmX71DirivKlgssx1oOdXQhwLTXNWQp1hpE8VUo3H9lvCmfYn
# DATA MuNkCB7qmZQRkaT+Y1arFgwVKDV6Bs+9qQcSjC22e/YUQQhPAAxkV099DCQuY4+sOw4ktMz7yiknIO7GAo164la82nDZvHF90Diz
# DATA tWxvIXQ89RhFLV1o4fM1wF8clGyJAzIVUjzJaQP+dyXi983pn+jfP55+BRm+rzx8Y1m+b6D196fTLyHKt6oO+D9P/8yKf79Td391
# DATA +rXHQoG/Pf3D2f95+vvTL85+Ts/+QSX6tZIQ/PrsF7hGv31z9rlHX6BIKEKAUCZEHuQ5CBaybuCfnRjg84D6c2P3MDwh7MCT6FkA
# DATA 6lolAoBRfTIEfUQPlF1aBoQGPqzK3lOyunGPNQ/U8NzTg5Yesxczfg26EKdHIKMv8ZNwvphtlQC8B6oLb7BIsdmF+rMTAMzhfT1K
# DATA 3LT+32qzXJ/6HyMsVljJbs3ZW1HP/Fa4DGdRSGhD3/+WuuCBZQgS2nFyxTKAzB7GktCLOft/dUaLuphTAty1Ca9eCpDGGiyCU5+f
# DATA RkMMOiwGzyLO2C6XxA/BoRPy2WWB8gCssEIa3PpzbGFYMPW//JiqzSd674k2NAmpEhJnjRtM46Kj6Yos4O5muRnrrHS8pyUOuHth
# DATA nEigQwhXhxC0NOClgMHLEQS8MVBwDZhgJ0hwYURws4BATLRYHQYGPDO96jokAa1Sq+WvDVnU4mIcvniw9I6SYLAIlOhfmq0+gMYw
# DATA v8bGUoP5RYmlbPrE0vwxh56w1sa0iOks7MPzGyi2kzig8evMzE0FTmUfHVXgEPJlbIDleFiGcfI4SzZU8cBii+OzgSAHxOhYAU/l
# DATA QWmrofizhC6lvJaqWlvBN1kk5Mzyjab6Kt77IQTk5IJs2ru/AAxJ4sXRyFtMqZnmcoadX5w6GUEnI+hkBK9RRnBnN7TTJOmigPpG
# DATA 5wiXmSJc5QzBqQo6VUGnKuhUBZ2qoFMVdKqCTlXQqQo6VUGnKuhUBZ2qoFMVdKqCTlXQqQo6VUGnKuhUBZ2qoFMVdKqCTlXQqQo6
# DATA VUGnKuhUBZ8ZVcGwHQ6GtUuqCtY6ftgIniNVweIK9E6agnnxvG7DEs9rV414Xjtfr4N+2BgM16jvtXxbfa+Rqe+1uhvrNmuYSa3a
# DATA 8fxa26vVGl6n7XWb5VrT92qNGrUXXfXbXqdTkOVrt7qdXmedLF8uy7wPczW/9EJL8rDWNvlt5gUmq2Gr317zvO/72fP1aiaZ2Nnt
# DATA +bq8UtVX08/qa7fnG00r/3Wrvnd8f7NjST426u2Lvr/Wstu7luW/vmP+bXuRtuXHG7s93mrbxbfFHnesfnlEFb/Vvej787VX3eH1
# DATA FxGJlE6iRSJlLLNEIvvtYNCu5UUizSNGJNKv1nvNbk4k0u812q1mJhLZrw6qg6ERiWz0W51OIxOJHNYGrc7w2kUipxjPy+mDZbbO
# DATA IUcoj8MrWHfwrVCHxlyMH8xrNSLMQR95Gc1mMK1fs4dFVbidTAXcRXl8b6Vi36lRzm6KlbmM6kUPpYsoLajvUVXyaNdaq7QsVUPP
# DATA rhZ1m6d3teTrRs9asU8+F2gtCDpu2aGg9iNIOcop/TAJD0B6uVml0dRDqVDcLdCv2Milre3FwRTTZIIHV8xE4JO/S01xCk4F0qlA
# DATA OhVIpwLpVCCdCqRTgXQqkE4F0qlAOhVIpwL5kqlAroo4ToKjO4B6NKrjjBkV+ZZ81SdZUAlKcvE9m1EAvepVepps4W1siNyr7b/6
# DATA ySv/8ZsKKx7eW8szwM/sSfrBTA4b4I2UzL5Jx0c6//6FpPMGejwfX5oE08UwYJ5+OdUl5xGpO8/k6BsOVQUiuRA+pBv58CfBgZRc
# DATA W04hMXdGx52+d6fvzzl9v+YIlzuL787iP8lZ/I18nNd6Rl8YEWM+iJwd9xa38prh53z69DE3wdUp3g40qiYLQz4gq1Dn3mSyr1QS
# DATA dQ+dcgAkI/TTSZhhzVwwjJbtZp5JchJNZd2rqlgneRVI8U1ivw3/ullP0Thl21Qumm8rEZN1+5rJvd9cl3nfynonl/Fqpbk568bf
# DATA 21nXF5Ud7Q3CoySkqfo5JbDSMiWwr5kStNZWf92u/Zq/pfI3MnTqXgKLlgHieWXntDwu6yHSnYn0Zn3EPQf7MG+ar+8y9KoIR9Z7
# DATA y6yT2zcwyb7Q50tzh+lchhJ5UuQZjUlkafDNvaVIOebGJc07wPwVOjUaRwgEKoCI+d5MYMMgwtyPHwOHMFNqnARLcTzSnOz7U02s
# DATA cbQIyOPMw5CpwRWxxWc0wBH8wtF6RQqyJkc7EHi+eAfWC17RIWuHrM9B1gXQ5FC1Q9U5VL1ZW+lZYr7K94LA1Jchv/oh9PcM2xFW
# DATA sTOuI+aTQUi8ZPibRLo4nETpjClovI+MugqDd+bNCRGZOwlZmbXk6T0b8ErhDMv4CT0C+yki6ryC4wrZlbmPXP/bkaI+GsVJ9NPY
# DATA UN4oBv/AS4Mh9HXChEARUzCZVklnccaQzhRFTBqlZhFhkC7Z847iSQhSHp5NEO4riU6GUPHgXvLW5FgjQAgerFKqLawiKDZwbFXY
# DATA MGXIYZtBqPP+Loh58gMgtk4o1h7oQWYDosFEi2nAwIbsquK9Hk1j2BA9o2V2NRCYhg/nDCR5SQUVpMbROEXYSo2wCgKJCUz4ZZZQ
# DATA 6DowsbZsf2ULI4zjI13CD3GiWdpNzCo3Z4uwIAv2jygjKzK6C0LhNV4qtnwe8dMHYmmZ39CbIoX+NWX+1yGo2rkQmpGURU9ZLszj
# DATA s2CQ20b1ztNthfpA6LykV4RLRZkFTz2b8BAmZRRWMKGf7WXtwQHADJwGc0MYlvkjqgsyWCqjTDgVnxJVGXa5jrG/hE0ZR2gS26CX
# DATA KWLjnJuHlMCcwGE0gBpsxXsz5i4J92eYyUACpwDjEINfYuVmRQGJkdW5vK8mL71ANfbCYtA36ylGk9RcESexlAuaZF9NzvLP84/5
# DATA qZdenMpNq6o8BVLjWTaWsWKBWG4maq9o9p/ofTWjPDEOlko6PA9VUhoJr/adPrtQlusZRBMZf672DdimePd97TtQplk47Ufjq30L
# DATA 7+F+S/cgvYRmj6BX+76mCFgMQ7NniDoeY8kp9bb8u24txtemQfviza+cEq2bWu1OGewmUi/8ROqi0rPPFoWw2dN7HRqmxcq+cgXT
# DATA NUzH5+uXjnMKCsIBzGHIPK/wFnndZ4tH+XmkEN1RbsHLbSzXIDyjW5V6MZONysrkOJv2lrwjMDRncxrMwrwAE2BstTLz0D5NgW3+
# DATA WGFtxaQpnRdmpVk0oRBJ0PhbCHRzVkvo5Tg8n0gaNjkJZlrIYac2WNOiHyQhR9RzbNhpmKZaq/Algm6ZwlUveBAmOXmrfzn9EqpT
# DATA Z5+f/klpUP2eZa6+OPs/WK7qf3tnfw+ZqdPfropb/TPUqliQCjpWn5/9o3f6u7Nfnf759MuzX1KiX5W803+jW/5I33+O797pNyY1
# DATA qGZtFrz6OXSt6L9O0+p5ULIlG8bzCDaQgTEFdsByz+IiCG1F7AkGCE2ArlwNTpiTSUhjykELHpeGSphnIJdijHGyv1Y08mjkSDnS
# DATA tVXC6nVsoEU/CTFYOAErG4DKIHDT6lXFFrk+7SpQQg8K710rWcUmZm58kw3uesSqyOvN1KZfWCk2CceDYMn7CMk+HoROsOq8drty
# DATA narX0Q24BWZhgrOizFiP43hDFtiW05ceYXdwmahVEGsLnl7vB1n+URIOohDRaGgU0JgaJoh2ZcspalyMpgSHFlLD3mSRyngmMGwp
# DATA qt79aBauqFjtYqmb8Uyh6z0t9apdCuF0qxwKuDQK0DJVl3D+L0Xk6YYc/5X7/Z3c/q5e/6acvhhjvvTGyT+tznId6lP5InqjcDwD
# DATA OiHgAQlmk7mswMloOR9NsCIrRT8QVwuid5xwmfMHSEujWmR1lAZMqBm9QwA/OCY/merqSITajLceYE02WTCXIuV/EhldoO3aU2p3
# DATA BCJMIZaoQz7TJY6Yc7/BmUuIwwIELE/EviAVCFFG/x/k4AXvA9SbKJQUEL+ECRQgNUX/YE8FcJ5eI1/MY9BD9VmpywlMOYEpJzB1
# DATA fQJT5/mRneYyu0PdG0TtlwHtV4PZnZKUU5JySlJOScopSTklKack5ZSknJKUU5JySlJOScopSTklKack5ZSknJKUU5JySlJOScop
# DATA STklKack5ZSknJKUU5JySlJOSeqZUZJq1Rstv31JJanhcNgc9J8jJan8yvNOOlJ2pfgtr97ufFZulGudjldrNsp+1ae/Na9G/zS6
# DATA Hn3N11A/7PTqzVU9qG7b86H6VPdq1c6kXPPpn4b6WhCCokqu9nvrhKBqXUmYyh+R49bSR3VLeqnebFlNr3SQRJQoL1wVNoKwGa5k
# DATA tNGueX6Hit30anV/Uu+Ua42m+raSz7DXG67NZ33VvqpNr9FsjlrV2nu1hu81OrVRU/PFWRpYzYYfrkty1WJbDcppvfajbmNS9fxm
# DATA mf6pdSY+vYaapYPPZb9DX1Z/KLy002nV/f6Wl15E6kh6iJY6ks5mSR31qu2aP8hLHQ35f7bUEX0NhtWc1NGwNhj2apnUUbtHVRUY
# DATA qaNB0G92m5nUUafRrNaa1y51xDtMygw9bC0hldn87LMGT+jJf6mb25MBW9NIZgbbRH7Yc2Vv3kF9KBeEa5kgnCy9rQoUWWmvBuTZ
# DATA w8q2OXoofLCrOJFGGn4xAe8C/nrLY9ud90YRIqsF7VigJxB6c3kKjdtGq7ZV0+brZ3NxnJKQUxJySkJOScgpCTklIack5JSEnJKQ
# DATA UxJySkJOSeilVxIaKh0hPnpFBS6d3Bl+Vy6NlgNZPYTYD4GbUmp+SgNGlHx1aa4uQxqR1WWtPvQ20mUFoeGrVENHrA/0MeVQLp7k
# DATA hYjU7/cpef45XfvzO1OQIgEs0Pv4vuXa+z6K58FYzvfxXe8F81GF4wZ7w1dPXk1fXaqbbZ2h7CSLOyrtjkrnj0pb55rcgWl3YHoz
# DATA ld8zcJAaZ1KHmZkHSy/A7zl68zkzn4g9owUMRTjspoSfQZs3Hscn28/6TqKHfPx4lsTxUJ8/Bs+46ajkf7EVZZGE6RNwm5NHTJYo
# DATA ypyqBOXTxy3veelihkE1HKgeHaVG+YiQjRI2SsjhwTpBpzeO5ljEiWnykDITtgiZ9JPFpHcIbphoyuexU3Ooeohg7zGf3/0YIdwc
# DATA g0nCnO7CoJ3245if6C9moNmWc83bGLTfAIZIlrKPzmMXlRVtCJJ1sAAiSW7VaRgOUj2cSXnTeSJwmdpxFI8HfNYVOafC0hyY6cDR
# DATA KkP8dkRZHi+ZKNxUm2k7YdZhmnScStes6FwGTOTG8RxFp0u9+GTsBeM05oPBWynC3ybz5q4jx7bprWFiNR4TNvcYbXJ16ZujVJ+i
# DATA P4EtYnhmcp8xzvdiHK94zKiejeR9bEgJQY8ejflkLs7GpxXvDWZrZtv1tEANzIEyj1RR2mCAjUCcljmGqFj9g/l5pO5cc5znE3Ik
# DATA hlcQ21Fx/t3DURq8jLpOMOHXkaPj1lGU8P3FXBoX22pm6jSw8MSb8964Mo6UChfM4qegqWdxnNQwmj+Q9CS+wikSNBzbVRKZ89xB
# DATA Mrkcr/nrQkSNqqPOf2Fic3TCq2Y2/xCVj8YbIjgto9M1EJpn2pZCeISmYCDqZXwE18BpbpgZGdRMVd/DMAufdw0U5/d42DdYSbFJ
# DATA 3BwT+ItzkDtLxM0o3IwiP6MompSbVrhpxc7Th43Tj+ubVtxHVWRyOJIdPaV45rkBb0KiVAJpdJkjX97e0XmymPoBM2CZC5k6R/Uy
# DATA gqTVzbKeWWiPbvm+/uLtffu8zNoPmgznLmYqnp11eW40rSx3d1VQ5XgjK5SM5zvkUt2eSbyq7zlItZI1uzLreYXULVmToCf9nItK
# DATA 7pBJ/aDJpbmQ4dpK+7yM+tsyulEIVeav8FZWT3t+1VClq0VpnuzIcJa+TWML9Q7vyMzFS16r823P2K03IUidevWGuucE8Wma5dNE
# DATA OjxKMFDyU1oyC9Nv0c3iG3k44q+Kh01mpkbkNGK22qhvhjq8MXwoayZ6yoBlMEzqkVaByozpuayxTBPYpqJVJk/LKgQm/dm0RHKn
# DATA Th+EmgVtB5XTFwd7O/Udh723R/Md0H4hgfZFVXaeMhEq7wDONsiuAlBbhIZJBwMdwTZ8oVKEzSo0T5U+9bmgFeT/XrGmUYHo9aoV
# DATA jVaoctfqGe1AXmvto84obPEtBHFlHAxLRkGHUdYiHSmAVbBT7BSXllW7xW+P6nffTiKs22CXIkcR6RI06qOHwDAc/ZfzXKx2GOXh
# DATA Dk0gMQsM1y27KFZNITIVflJ1kIG3cCnIkwcwNC21IqoGtZjs2vm+jzUr5JzwXSHnQrtrFlUod7x+YfqEcIzqZRmlQYrjZNieba0W
# DATA MX0qLz3hLOKWDKPb75hbPtY2jVn9l/N7HytBaoFOT5/DPDlqkF/Y4yWTsVn1ozwq8UmsQGARbHNG6WXr6vWl4e60lIMIuPWhw2Np
# DATA B/3T6Zenfzj95uxnp19B9Of092e/YlEfqAf9jDV8PqffoC7061XxoJWHT/909ivIDf3s9M9nn59+cfo7+vGXrEH0dcmjT1+efl2m
# DATA J75C0h7f8w3dQ+8QaaGNYkKUOt7yBb2BbnSCQs8+ov4h+Mt4nZhHE6UWtizJgiAuyUCrdqcm4RH0lzWdsyz8K3s1zj1h0uacyjSN
# DATA xls1hN4YBcJqYFGGOx0hC12rIeGmlYTWtcv1qQnxhoBRPDM3fqwurNcUGkbZMP12NDeR4CtWExJRY8YLEiuyFH1edh2hXVrsytWE
# DATA 7nkivA4h8PJ80QtNy0sEP8Ie2oknO8Er3nsxWcDUCCFSIx6D7x2UHlgjYA4PwLJAbXYJ8Hksmz4ShA8nrMcowToGXyLWCJLYonjQ
# DATA dpPcDGLW9LOnJR20vQhONMh5+ot4eq0TdEkH/3KEzm7KuV+Lb9/JtV/Ms1+/YxezXK2BbKPrzfWW6xAKykoGEi1KIF3N8xwRN2zW
# DATA 1Jv/dH4Xpux8yInlRHQDQgEm4t9Z3wRLYKy2oraE8lsmwZRKl5pyS2lN8iIzNJnREDad7yQbBHw1x0F+1AOlNExotMucfiTL/Xph
# DATA C8kwmRyLGBkFoCSUqjKSyEsRVC5Znj6GzE88FOlivIgM0bs/R7EjjnhEQ4961QNRQzmhgQJ7BtEHeYNBgrrTAVGnHuTUg5x60DWq
# DATA B+3mU3YUNT8f894weL8Mdn9S6O60g5x2kNMOctpBTjvIaQc57SCnHeS0g5x2kNMOctpBTjvIaQc57SCnHeS0g5x2kNMOctpBTjvI
# DATA aQc57SCnHeS0g5x2kNMOctpBz4x2UFgdVof+JbWDap16v1l9jrSDVtedd9IPOjJF5l2Eea2ZQTMcDKubtGbu3u5HCfC/CPv4UhAl
# DATA 7NNmkgamN6jVlMJQ7vZWtXHO7ZbOD6Xt0T0e/Vaudelvlf7tNr9P18e1bpWutTy/1qBrrXK7W/Yb/qjRfc+HYFG7M2o3JrV6s9xo
# DATA jlrrctLwN2VcCRjdOsoZUMOvITP0hkm55lWPRaJnSzWGw163tV4iqbpinpTnpl8dtRrV91DqRrd53KhOGtVGuVGlT0UJom7Q7rXW
# DATA Je1fXA1IbF6rAUn3sdSAqBj9dj2vBlRr1zuNrq0G5FcbneYgpwbkd5r1VpCpAfWGg8ZgYNSAmvV2rxNmakDDYX/Y6V+3GpACJesD
# DATA H7qsBaylPBE2rpW3oxCPbobbye4tCv+YidK6SZEOo2GuW2pUGqz/47P+z+p6VCufKQ1urGFasAsXhGo8SMpHmBpDz6I6CI9K1tq7
# DATA /dnzu7OHpW/Vq812q8dhv/3S5pS6F0xKZzmdhf2LqhJpzIvo4QqkslbkNi+Oq6VwiQmXU/phEh4MguTBZu2hrIZLdtY3Y44C7BUb
# DATA YuzklISckpBTEnJKQk5JyCkJOSUhpyTklISckpBTEnJKQi+tkpBS+vnIOtaVnefOn+MqyvCIbpCc8qY60upC2BGAbgR1nv6kwmI+
# DATA b8QTJkBfOeTNx9uwlCRsVQEOqsRTdXxNE9LmD4pJH5WJnD5p4c44uzPOuaM27qizO+p8yaPOG8kHr+cI9NsRc13wWVoOQRZPz+qj
# DATA 0M8a3cZN8HEr5wLTIXtVlOEo5V5/ch5Fs3nWDFjZFUPS3FnLzd20SZprtWqeprm5heqanR8oXdToxRduC5Y1LMpyT0ZwrR+6HfNg
# DATA alNIt3i550Ma+5S8ENvJ7VuxIglc80SLq4t8i3fLmyfhA+aKPPexJr/IhgETABqmT84/e0tKswNR9VvaPmGyHkz2+WWpfi8M0gVI
# DATA o3Gwth8kGUH1/blQ8tFIEsdzuUGONYPWJzgC2TPiUSfksyreD9m5jcNjMhoMgBhUJypt7sZKnCZODPFQEhOcrHgf8gKAQCN5gPkW
# DATA FbEfuZMlGpoaIprn6KshppU7ti/nSL1kgTPeOHId4IA9OByNPwd/ICE2sllu/JRmZ4t0Fgr/ITNmB9PFEI44wVxKEoQu0iAaDnFl
# DATA 0WM+9Qh+mhJj2Z11WE+REFAR5jsTXL8o53wdvbWDrxZ8dXj1pcCrF+W2fsqUPbyunS3Abue2vkfeiEEjA0jGsWlGRcE6CukWjuub
# DATA Jvt5LvguroPWetWur5zaei2n02XprbNFfw3HBFEo7BNCWZRtLiO1ZvizJEgjgpq8FESvq3ivC28QzZKErCYMpoAoH4NESOheUjg3
# DATA lhkVBUc2N8AoQl2RJn4mDBcT5iFQ94DeoBVDLmY4P9BELIbVyYTDXy7Gk1zNODDkwFBhTHXRPBfNy4+dG1HUUyY0ZD1gCBfH47Hw
# DATA 7BcFu1U/CdKMwq/ivS063YyS1tHz5bj8ZkncDwdQ4xYqujj5bBFKLOdJ9LnvRUbU2ajxzsmDak3ASTQXqWnxpB5zuXAOFtzJj4LF
# DATA EXnND8kNa7XAEicgsESWe5S8AwaMYDhEUIxDJVnI0/jpd6bw93PRr10otYhw0gsHIEEbhL2EPLKoIrMLZRJA7FDaKmUt3j+jZxQ5
# DATA 4IBMAXFQ5hRU0CDV6ALMcYjXJBIsVeTThAEG47AXJBXvXeAnZJOMlCo3UEJggwADDCQRemMhXhsxMd46IkP+mFqshRKSTaF6/Rk1
# DATA fDQEz9skxNpf1N8qRj5iVms2nukcERyOIpsifwxRjng49I7IZekiyj5Jb7ygSu0HYGxkO4a8enASLCUwpfOp2jDVYR2uPvYDlIzK
# DATA OdVLKgzciC8xC/ehojUEFWbCJwuU4RpzzglrzGE/rDfi9SgD4caosyo1exrxLaAJZ33wjKgahFOmZxGMianwEZRJmP4pGtPPJR2H
# DATA 4gJkYjv9IEmWzNx4j+os4LidSkgU5kU8Tuv4HAdMyZdV0vthxKWSOLFiv0RI7iiOB1a4Xd4aU0cjbziUvpZvwsuJfaMvL5n1kcaY
# DATA 1y4s9o28XbXYt+DySDq44i+MphCODwfXIPr9OjTvFV2o2jpyDRrfHxdYSK/lTSzu/S66howx5NdkW04qijlX+zY+BfSxUUnECtEs
# DATA iBLvAaLFwWrprlNR/MWY6ljiMnGQDI4QW7flZf5fJSPzDYu6QB3mS+/0q9N/Pfv87FerejL/Qvf9/vS3IvnCd7HyC1Rhvjn9I338
# DATA grVkvip5Rl/mq9M/nH4BuZqv8FNZP/WVR1+/0EnRbfTCn5/9QonLUD7O/t5jjZnfQpsGKjROVOY5kGmcas2ulVjcLIwhAa0891wI
# DATA pt/Q8zWJexzxtm04OSUaxty9TC+cKXcZx0fZ065wMR1sVZm5x7dkb3YaM7nZnBkZblplZrVdrk9jhgto7voeiMSprsfD4n0DcD8b
# DATA QS/s950nwfIqpWWoD6SEsRMhMKeZBtAYz8TQEE5cZntTXbmqjBmEBhHBeD6xJ1CH4CueAsl99NBju/A+5O0BErY9wv7IdZvKRfsQ
# DATA HO2a6RttNg3nzGmOvR/kw9MVDZltlrcZp6z0oaelH7Mt+049xrn0J3LpWk7mUp785YjJ3pwXvwYnvpMP39GFX7cHF1ssFjvbNvkU
# DATA e8x1SMoUC5opyxjOiSznVJthoCRmEH5jugFEuqbUpKms1qIYRj9D3CqkJ46jhOVi0FhaVoZKHqS4iCPjRlEYq6HiWC8gIrME2uLY
# DATA rqR4JNvMME2gj72xRNyOkpDPA0i1661uKrZO3h9UCPz9XD2SQ/h/rpLEwgx5mZEwcWIxTizGicVco1jMOT5jN0n4c5HtjcLzS+lU
# DATA PxE4d/owTh/G6cM4fRinD+P0YZw+jNOHcfowTh/G6cM4fRinD+P0YZw+jNOHcfowTh/G6cM4fRinD+P0YZw+jNOHcfowTh/G6cM4
# DATA fZhnRh+m1W70GtVL6sMMh0N/MHyO9GGKa847qcPY1VKverVme1Rv14/9buP79D1fI712u90YrFZn0/dqnSpVaPvYb7S+T9/zz5Ft
# DATA dnpKl4XbUtpKGm4pOix+jlei0c23caNRyEgv7LaLCfp+/bIJDqpdv91aSbDjX20O643a1eawIaZzdTm0G4Xa8grq0GqUCya4oZWt
# DATA RrmSHNqNciU5tBvlSnJoN0pdEr+6nnLBBM/vKVeSQ7tRriSHdqNcSQ5zjdJsXG1PuWCC5/eUK8lhrlGuIoe5RrmKHDZ9qy93861c
# DATA qxdSVBcSVftF598K6wUprla3ETTWiqWtEx1rNuuW6JiknxhJMAuk6FRX9NP85pMl0Ox0rQSa3YsnkCtCt/WERdgtgYvomQlG03pm
# DATA AvcsPbOg0WrUw7ye2ZD/Z+uZ0dduOMzpmYWdQdAbZHpm7V6r1WwZPbNBq18LOpmeWaffCPxr1zNTUQ+1ocHMhCQYT1iSAxRW9EIv
# DATA Upv5WYdXKtcs+udTLuqYfS8kEBsFJclJYS/KmuTsQCQv8uRTV+u+52fDTF/W75LTt9Pk+CjcbamoucvitJVqcdXZjploG8mHnX2Z
# DATA yK+sHtbq1iKxurfm56Mw2lx5j+UoGMQnvBCDFbeqp23OqtsuByx4Vmxmcxv20+lJrKrt6mYNNLtOz4loWLVVsEmeLPtOCM0JoTkh
# DATA NCeE5oTQnBCaE0JzQmhOCM0JoTkhNCeE9nILoT1S1h1Rw91RUmb4TIUucZHURRzdQ0XI7cK6eYcGNrKZPZhWdKd6GN3mJw6jV1/d
# DATA f4SLfNthNNw7iaaErgiHLWfz+DWA+A8hijH5Eaez/0j3oNkdFlpjIZC9ht9tdFttv9u6xVna/y7/UVno3QEG/CHN3uu+DLy1/cNB
# DATA /EjeUXzFXm//8DHTZu71flz99O4detf+oVC+4cK3OelXa4ePQwLrigvOyovov3GCeyof+3S3Yh+dLcjrqWHvsWQPxnFH/fyTOJru
# DATA 8WhFNQh9OHSGV9WPskC7txeUetQcwau9EqHHDMmr0o6jOxvR7DhCw4wj2yDvSPegdqM3Sdlo5ojXMsaXGQEOkKPfz7CVYDrYG0f7
# DATA h1JH+d95VZom7moovlur7udvgAtW+XkD91bk9DQZ22MtWWeOfjpmFcesssqsYg4DO3YVx65yQXaVjaTY18C68iHouDQDyDhmvg/m
# DATA 7DLEK0+XyOsm1OkYCtBViQR58ZALc44snXooG5HU9xyb7IoiXc0SpGvZcnS1LWJ0DF9g+viA+QeaoiBGp+7JxOj0QysacS1J6qFA
# DATA pM1acuyT3kJ0/bw7a8IGTAj0vBuZYfejk3BMg+g59/pVde+UIHDh3t2l69i80cu5RZ9b1bq/0hoN4o9SQg/hwFDtGXodAlmGFkfg
# DATA e5Fqh5XkdqPtYRIbL40XCbR8hyKnAv5tQY3gcMj06SRqQSBxqmh8qIhLTx26N2Qx9M4VtphR/a7N/0NlqlPDjHWjMCKza9PaqKta
# DATA YLyT2tyLwBiS+RIHOh3oXAWdGbpwqNOhzvRcPPnUuP7us9QQZ5JD3JAchfkb0GkEySZRP4ktCrwFI1TFfxdQ75r2oW6xyn1nnGLW
# DATA o5Qz1CIlTCXXjyeTMOlH2gcyck1CrLRg48LO3H9cstnd+xKt6i0RMwuxywRu1AgoifYvOVPspVjDv6XOu61CVBWehSXyJwVOFebQ
# DATA P2YAyFzhg8+QTgs5HZU/WW4QwkGd+bXY08R8oROkPueRp3WHGSjtp1aAHYKm6AvQmpL7om04UIPzNxnAbbqrH0Nxg7rLMd/8RvZ1
# DATA 8zNsRLj7A3zYgi7FMWuEJyFUG5LASWyBd7kWxp4P6dDqaGcm6UCDktHu4Ii1rO6ourTroiAHxLthTD+XYDBbU7Lg2/3//Pz/aplS
# DATA FLOtalZBMUVVSQaSzJcCxgjfsWeCJo9GkuyEaNpXBu4a8HzRuzcYgBqPnhYtoD46G1k/TxRZPxnaK3iQ4Z94R1ZE0YrJwKb0lor3
# DATA ejDNVAGnA5mUyk9vQxEGL6lXyckalSB97ORS9VqwnktUb2Nz9eZsUWoZeFkwPBVkHox1Pd9jPRlyErOS1JqeWHOtBdgEMI8moS3K
# DATA NhsvePZM88uFIHpWQFIRfe9eNEFdDQmtpSOIVTH0xqWaj6+zOGWIXvHegvgiXjOI0v4iRQNxSrIoeRW1bPrbRet3c92qnqtrFSM+
# DATA Db1zfNB1+ib29gRe/T9+U4dW0oDqBIsHU+iZn0A+iGxrQXVHbSFT/NSrUYN2EbSQ9Zd+SHOQivcBDdk09b4nhi3mCwUo1kni84oe
# DATA whuH3uv2HThDKOESnkmrTV4V7/v0NWRDpva/MkO+dBVvHyFy1fwxOVqaZFASia5jA2eH1PHLwueUaYGBO5DsC8Y0kzqUFZ9UxgK5
# DATA G0aKOE2gpMcxIZQH3wd3KU4GpsxbGphEgqkWpSrJy+g3LKFI3rjSjyKhPIUe2XEUUw9RDwcy8jwbg0frQoPHXy8iXvnUzls3glQw
# DATA 2S/5OBg2GyBjIA2MZDqEavfScTSj+uTOwWMLhM54etNjflMdEQSDKry6MLHy0OQdhXNpOq5CLCSm8STEhaNFyAMHno6mMlGhcWl+
# DATA JcPH9Tu/N9gvQRMpMqZthkUJa8xPYhmQpWoxGqcioSlEyWGUkHc7QSrajpnGNjIMvzRdR9dPVM8nLMiszngnDU04rUij9bGa3FHa
# DATA eGISYyGX5w4YKVh2QoYXYNZi5ebhiiwb23DFXJHKuksdTC3waiJh8d8CFS34St1txB1PGqVyntbTixByyWZbLuTiQi5rFBRclOXF
# DATA j7JsDKA8U4oKuaMCq55ybGsteONojiPOzITCkphQsVTehEMw2YN8noQr9mlLMDzLXOXn6SdZBz9kVZKPvty9TQNpsb/po++543Ud
# DATA OctnncuXC8FYhsOinMTKkXTpv/0Y1iFvW077OiuK5TGLu9lk9twea4Q5rOf4C5dHrcSM/Lv3GZMbE4EIcjBdmlWr78cnkENeKtt5
# DATA zeMLC0SnCFW95r1B94c0mAIMAYRkSPg1TMKiCRvcND2R2cMcG+08Xjpm/v1IKbpqbSqI0QaEzaCPC+4yAl69+GG4oheVt5a3IxbM
# DATA 5AAkVceiP6dCSrO/DEtOts5lzHrctsrlP7Ms5f+C5OTZrz0oUp7+7vTr0y9WFS4Ld/45E7zE/SXv7Gd07Sv67zenX3tnvzz7+emX
# DATA eAL3foXb/yASmHT7N6e/O/tvEK/06MPndNsf5VanY/kcQDYv5bh/og4gmrEehebJOY8EFU92y3vpQiassiGfdWvlQe7A8BnsTDgi
# DATA MJVp1BATVu5wiJNhaWHEm+e3qFi+LjRgIpXhJCzzEE46/U0LWBaa5PrUK4EDjq3hXhkeq6DLT8UnlAmaJz5UJgkTnCIidqWClrxb
# DATA YhSkHK+B9I8KlCsE40Qtd23BK5e3vAdceiRYxWhHl3jYHCDApgWCzJglQPvNaDiM+tiQj23LsuMm1Brg+tZpSGnQz4mE+1cULXey
# DATA wc2wJN+7npau5U6FcAKXztc/ga/X8pYXd/EvSYTmhtz7VXv3nZz7hX37jbl2MctcNWQyl0+t31yHyGWujJiSB/mCYVupFADJTmZz
# DATA cYWzBEMPdOpGQS/ihb95qluNnjg6wgLLAzKDVObxZMdqmRvTbfHMxgOPIzJILH+Jwl8Kxr9kV4lLVKPRBMS0gfI/pqEeZ9iwBqKk
# DATA HXXuedvriqyksqRyDizIghDnkilSkArqEBWAlc+0PAuTMqM6aoHFhEfZQwsm4EZkuUyAbSNscBqYTgPTaWBeiwbmzg5mp5nMBfDw
# DATA zUH7yyD7KwL2ThzTiWM6cUwnjunEMZ04phPHdOKYThzTiWM6cUwnjunEMZ04phPHdOKYThzTiWM6cUwnjunEMZ04phPHdOKYThzT
# DATA iWM6cUwnjvnMiGP6rXrImluXFMfsht3nSBwzt/K8kzKmJfVWa2Yqi/W8qli7UOF1+V1qPC9Z1ui0qu01FQ7ZzZY/ajQm5UbDq3VG
# DATA InVmCY8V1cgy4bH6iuhb1cprQVJtJa/V1qa89nqtTjNYyavvU147ravKa9fKa7uzNa9KzG5tXhu9Dv+az2u9VvV8st+ryWu9cyU2
# DATA 0O53WkFtJa+N6lXaQKN9JTYwaAeD1qq9NrpXaQPN1pXYQLvV6bV7K3ltdp7cBqzkKLVGqz1q1avHtdb3OwV5XBpQ+83LidjRWKpF
# DATA 7GRYtkTsGi0aNjo7iNgNhs28iF0jbAyqmYhds91qtptGxK7f6Ye9fiZiV+82O23/2kXssIeqLKsb2rs2LP06S62uw5gzu/9iunTF
# DATA oGs9W2ptSdCVU+ZzKrvFUlvbYql6Tpgluroqo2LNepqBiYKacnWbK+pwiKlhwUn+U+ffjS5cNCWb8jqiDCfG0Mir0ymrWaeydznF
# DATA OFkxUIu4a5vAhPaK8YKNYnNWC2zBpqsW4/TlnL6c05dz+nJOX87pyzl9Oacv5/TlnL6c05dz+nJOX87oyzF7o5KS45gnFfq78pUP
# DATA 79HXW/pXEZpjsPnJK2+p438DcxISh/VYyYw12fphNN7j1FlZTfgz08on9L/pvTluk2TVD0qATX1jcRid7oAm3B6f4FmT+K1iKpyM
# DATA 9WjKHsHInTkeRHfQfvNBe3fA/gU+YH9R9sNn5uB9FtjazobIJG98mnVKHoqQBQiWR/R9Gxfi0z2n/5ydWD2PfScLVF4HN2KBheCK
# DATA iRGLPA7nsCLeUwI9TIZAtUp9KOXEDLXQBwtEY3gHg3e0gChYL2RtsMBi/QbvAU3W4ae9t+lqDJJ7zX4oNFEs0aDYFchuY03gLCfK
# DATA 2dQVeQOqn8+U4xx6TwwCT8PmwoczmVYoluki6+FWJqVCl0P02ha/YNbt+zF5upE6rS6bXzX59vsB6BYNTX8SngQJDtQrQtGTYCxH
# DATA 8wNloN4YBWGdBA6gR0EixBSS+fx56HnAJKk/WMxRJHMIushRvppHXctGtWEqLcEqNjxAYBOGhy+DMDBU6kHKLA2KWCtgeRo+rR7N
# DATA t2TvHajeXCBzGEVMxiwiDW1IIMBMqfGDRAkYxONU6TEaNR1OJnngnWAU4vzitP2WTH4gr1lTiS/RiXU7FYeRHUYuYuSCVTlaKkdL
# DATA dRl0vBGNXxtd1fci7gMMEgJF9KQZbKjGHljcVTfMiXgT4sAS3GERHKDHJETNgaVyuzywfsyMTuZCpnDbqJ4nEVyvCpDdQSVYok6Q
# DATA 7DUBJr7EISG8/JwM6+dNhs2FLMPN9RmWPKos14pZrm7OM4fGbNOFae3xi29JZGr/3GrOqzDr71me/bV5bl42yzpgRje8tz7mdk6O
# DATA swRMpq1LVl2vzbaVa2U+OtPNXJ43CiK/vojGA8ujYbR4fnWR3xM3LN49mPHRG17A1nMpI5zMoxefElHsUFL8ET0UQo/rnjcMTzik
# DATA zYHjuYmoggdrDZH8UcJEdcb/T8NjrXllKMB+qMZ1PRRCcC2ALDr2zzIgr3h/Q0hhwPMeGhmtYZZg/wA7g4R1TWtkSihbBlLuLFQi
# DATA eTNDD0zpaJohOnDRfNOU7QUG4bZ3dSDcgfCVQPUK2nI43OHwbbD62aGNVc5OdwOOgaEv2CzwkNshX2V64XHm6hRFaSljMWVXYwhO
# DATA wdeJvVXwOkh8JpSdcK8qiIg+NxRBlHQRicyMHAbZxLl6afXk7KXcsUGB34NR6FkEeeeB00/eRT95yjFUPCHR1M13SjhZphD4tEU5
# DATA WYcVreAfVGyffQXlrDYuKCP50WYJSV2vIiJ5Lxe5R0ibTAaitEmIZioIpibhEdWYic9yHFYkseg/Q8ydFfssWWTKN9Jt03lEE2ZZ
# DATA geC5csV7I0iSJUhZ42k+PJ4ErNnIqHWeLFWUmElZsQcykYwhZh5PdZxcTR7sTpqt/ugukq0umT2Q4uW3FN/Ur2ZRpAu82Zc7ZgCN
# DATA UzMTeSKt0MyUL9jMb21uZt0pVDOboH+2JCN7LXjE0A39LoZYgJxANFkTQux6lSO1JOuFC0CYonnpRRJPx/HJeCmU0AkzG2NwhS8y
# DATA Sz3U5ryBDwPkyIyKT9SE24t2Y42YG2Uu2I4fbhEzzsYr3WNFekRRJCchtFjJ5UwHigycW1IrgWX9dBAFNAucMEAdhvMl+dMF6jhS
# DATA watA92QlN2Ym87zoQt4100dLzRIOOd+HmJFyzI0jYFggjERw7Yn75raC3li7XnoMvr/zGEwGO6dbRF039KasvZ0+WK6Mv1rbRpoV
# DATA qEaIphlkjMJJlM6Y+9p7l0fMgKME4yA5Aq00mBmnqdapP4kTGV+lr8jgOgwgkYywwJX0y/WlevaH1e/vPKwq30X4CvT6KGqgHNUg
# DATA 0ArWpkvKujeGy1iDRcGhiLbw6TiQ46Aplb51dDRFqEcmohphIrDC1OAAncksYb56GnWlmTkfV9H3dijYczG0vnmhoVXTugOYDJLg
# DATA BB2EdyeMo6G1UK2Ca/oOhR7CANtCqXJAey94x8YzmNFwY2nI01/MKx6H/Mxattoe0E+CGeqcj4Tq/RQ6QvZk7bq1hJdq0ZsV8H6i
# DATA CO2LH1PMJDD7IXn7qJ/mJTC/PPv89IvTP55+dfZL+vwz6FlCtvKP9Odn0LE8+1xfXCeL+c3pH+j/X55+ffYPLHd59ncsivlHkcTk
# DATA pH9HV37J+plfs3Kmd/aLs7+HgObZL1gdk9I+/cPZP1ISv6C/v6Z3Ugq46Wf0w+/pZ7rnX+klX53+6exXTibzuQiUYlsahis1LCrL
# DATA 46TTA4lFsQvr0fSgxN+PsNkdUdQ+JOuUUMtxwJGrwEwRTMw18BCF648q3lsPZ2PAFxpM0VjItQI0GTvwVv3MN8bkv6QnIn9OQdOO
# DATA oeox46YVNFca5fo0NNkozV3YWshr6ioCuKK4SaYdxeb2+/zVA2nXYgySsKsU0IxSyQqih7KzMcSZ3wD6Qctw7tQzd2m7a1DO5FVS
# DATA Xi2PJpjqIjVjAGp4mod8RK0PO+Zj/d57YZAu1PIt1dgColCsroCWo7HSxJ5T1hny5tE4VCHrhOPlBJAGi/GqnOZuJrkZ6RT72tNS
# DATA 1NytHE5S0+GC68AFWmvzMnDgpVhOvTEocPVIYCcgcCEccHMwQOyyUAu23Oaz1qeuQ4ezUHwuNMLUrF1oMlMU39QMxVnlHCOIMVZ6
# DATA nPZBGq4tXno2zH+ZAJ9+GypDYjlavjJ9EM77iHvvKseZeXwLMVDm0sz9TwQnDLAvD6xRYKih/HqSIp+syeEBXvimvMWDsorjo5+n
# DATA Ke8j83gPl2ARHVQkr4TiSjxKqXXyRgkOWwVmGc1JbzrpTSe9eS3Smzv5mp2mQBcBzTc5BbjMDOCqJgBOetNJbzrpTSe96aQ3nfSm
# DATA k9500ptOetNJbzrpTSe96aQ3nfSmk9500ptOetNJbzrpTSe96aQ3nfSmk9500ptOetNJbzrpTSe9+cxIb9abjUHLv6z0ZmvYHnae
# DATA I+nNwuLzTuKblHpEbtHrC81Yl+uyvxR1w25WsX5DeKj4F7+V1y/sDoZhZ7WWoQno10c1v/lZueM1a55f82rVLv+pN8udhkf4uNyt
# DATA l5vldrdc81ue3y23fa/Wpi/1fGO0Op1mN5R35PPsN/wsz/S+LM8tP8uyKItahtGst8JVKct216s126NOZ1yuVSl77c+6lNlWvezT
# DATA D61OuVbrlNvlZrNca3QL1lIL+2GtoHnYawXDwF+nedhYV5SG5L6vcty2RBgbVlHyNj7o9Pu9NYqMtY5X9zufdVrlBpWk3vWqVKaO
# DATA V/Orn5WpLeoNKmHNK0grBmG70Vqbt2anneWNEraquWtZRjWvFllr9ButSyg1ctfTSo3Siy2lRspLv7uLUmPuCpQa/bATDiylxqA1
# DATA aA8ypcb2wB8EllJjrdnv1K9dqRF728vbIA05XCvGJdjYPKSRjC1KiFIOa4UZcaPzbQ//EtTwGG5kSWh/ay0xyq8MJ3eM+vtW/tbO
# DATA JThFEArbMf8q7uY5iIamhxYAz4VCVbtfTFhRwl+ZKGShTppUJ/RvXf7NrVY1mkY2st389lqFRwGLVGaZ82XLpdYC1noJx41Sjeca
# DATA g8aT661AKsW3m2/ndApNw7PYwmTI6UA6HUinA+l0IJ0OpNOBdDqQTgfS6UA6HUinA+l0IJ0O5DBA575TK4ueomw6hvgjoRkt+Xhf
# DATA n3c/CVU8k+Ue95RcJC7gCUkKpvo2Nvrt1ViSsT8R7cdcImquaqUiV85PRkhkQZ6sjtPLUXtvFoX9UJ9GxBk5xA97aI+8DmR28sad
# DATA Dnenw3c+HV48ouUOiruD4tt5t5+ZA+T3o4fShUrkn6ZLLPlHcsjSFr4xRx4t0lR0mbEc6sSzD1ZPPeMoKI+86uz0EKnIycw0GIcX
# DATA pM82rJYSeuQuTjfHE4RG7XPejjl7F+Zs3lHCpogPm+/DeInbfkR/t3Bmk1Oci/zhB/LxeeDLNnVwQZLI1zeTRKraFILI13GKc4hj
# DATA 3XBKGR8kNst4hNzJVHAeHKfzoctKU54lCDzH0VBOMMdzVoFI2TUhBIVkvGFIdjQGIKIJSywHj7kkWhHlSbgzL1slb+xYJW9pTlDy
# DATA ybpCXg/G4BVgrl7OLnUmvmDOXMsSDtOKekNEl+lp1BQvkPC8Dppz5Jrxh7ogob9ITuYjselVVIzuBxeslx9trhfpUcpSFgNGJpmN
# DATA TIOE5qTelOa0HsYZFgYFdSsWJEAzkIn/ANGwSYVTUSgDIUHKOiL0eYbx/nipwc1TtJH/uqONfBAvmMPiJ4ujrD402/RMs0/HkyE2
# DATA jUCmgQaBGaZX6BCsZqRkjAYENciZ9anixqN4gRNvFe8jTAiYW4GZEgTXHY2Dnxqijidkn82GwgvWzwdbuGf1oCo1RPNrb6YvSQ19
# DATA kMTHsAEqM81ujkIjHcub5MhogkUfLBz3pt5iiuLqEQYEwSyIClmmMZj3QRXNi8tPsd98uGO/YaNWzC2WZC0zMkziBdjHF2CqGAt4
# DATA SPiMLOL9UMUaDPTIAqblSIZShmU2EW8g5kLjdbE+bpbK9mVhaMhgtpuEu0n4zpNwN+N+wWfcGyfTzzRlG+9jMTtaRJWVd7XcvU0d
# DATA utjCev8limu21XVkK6W1OVQuBGP+VqQ/W9kXKQbTj7FzSF62nPZ1TtRJ47s/WNlWqSf5q+xy1mP8hUuT8+/jnLIXxCdY64UZxwZk
# DATA njSB1/GF7CE+Os3u5hnlrXue6Jx2JLb1zJYqMd8ccDAbqLYAtf/8zT9pGMGvHPlCZScI0puH4zFPXZTQhDB6fQ/4M/WOBGUFc1aL
# DATA GICFjWYso8Wkp5sr8JLRcj6aKDTLgJXnBkeR/CzIj8nIMG0GqZnF+eXxnkeQdClq5BLVVhJmhHOGDVCvQIvMUCZdcRIkK5y6+QZl
# DATA USMDHFmx6iWk1bKScajNobadUduKvbm1E7d2cgnEthEcXif5Lgs0DRWPPpO5o655IT7Hwfv0CeG3AQGc8/PstZaVpRPBiowtB7lr
# DATA uTUNWeqny2/T+Mtnv/mKt9efnCd0rx81w5m5YFYY5IBIUTK+lhe6tyXjq5Xa5vUXtaHAzqxc2iW35mGT3eyKyW/3KrOrNl7Q7+9p
# DATA /t95PM+ZxN63z8u2ScRkO7tyTjVXrXzXt2ZbwVezYCa7UnmVS0w+5C0epiuklkQULOzubTkTrPKstifbQbXskow/kUhVzch3KxB7
# DATA S5J4QvEnwVYspZUNATYr9Q9Ts78Enc+A2/ckmGqYmlly+GQUjcNsnIjAVjvHXp2EKW/NSgf15jAjb2Z6YLXCCYgrG1dk6xtB3YIJ
# DATA 6J1W3kBJ9ZnRQHMHY0i1xh4q1WJC92N7cJYO80n3gym4g2dUgAjnFINkxgu9HDmGFDnClSejUAB8NnChZCCa5nGNF7YIdFQ8JWaH
# DATA Ehqi6XQxo6FH8QfnyaVvcb2/LOjZEuHiOTrPIWwdrt+wBteXZz8XvSsoZ31z+q9KmgviXNDi+mJVgetf6LavINAl0lqn/2alQ59Y
# DATA YOsPdI8W2frT2a9O/7dR6Tr9gm78it/1u7P/xgpdOOngnf729MvTfyOjCcZOcOu5wP8M7q2tG5AKTGLIu04wTrC9GRzDSq0p6Mlp
# DATA SGL2PhoZp8L6fcK84bJ0oWm3S0o39AidfRT0ME7JbF3YsNlmQHbeCzFD2Ca29THdZTLkpLZy0D8bGW5abavQKtentSVq30b/ibdk
# DATA W2+17vxJSs2tb8wb2FVKbAUibKXFFdQCoRTGyWud01xXLq31QUCgEz9TrpvVUrVaZa9BFUBDVMX7gByIQT2sYMGTrlEww1qw3vk/
# DATA D3qHyKTIUadGhALNFT4kR4CzBUUNrXPNbTNMyXeepyWedW4BnG6Wc+9X7d61ZtbFvfrLEcy7QY9+1Q59J3++szu/EW8u1pgruh2j
# DATA e5b60HVoZOUKzhI/qdJst4tJk+4gVYtmAyya9YDMA+wkLlFBI0j6UKeJqAjjCFpS04F+7TCIxohX9gNoFbG2UL5Y8LaBqegJOTi9
# DATA wBxN0xmKhBAp9ZBd1bKylJkzIJX3Uf5ZpYm3oo/I5hBeoYt8ppxPm3N8Y4oVPp7DLlghahZIADYesGSWwILUnBWnEt1fEnh7iEhZ
# DATA NAjUSfZQgGGYYh9ilI6wjhkgqtEX3RWUKxpiA2J/FE4Cj3e+swrXjH2Rk9JyUlpOSusapbTO9UE7TXV2hM83Nwu4zCTgCuYATjrL
# DATA SWc56SwnneWks5x0lpPOctJZTjrLSWc56SwnneWks5x0lpPOctJZTjrLSWc56SwnneWks5x0lpPOctJZTjrLSWc56SwnnfXMSGf5
# DATA jUa1eWnprMawPWw/R9JZuVXnnYSzuGI5L12uOJFmqtZydBStWidf4fVud3ONV+vdxqqQU9dnSSqVlCUu1a52ut3eOnGpuiTSjxKm
# DATA oFIva1naUnXOJx+Y6+TVpAbderu17vlmc6fnu71uq7fu+U5jl+c7Ya8d1IqVMPEbdc/3W2Uy7GaXzduf1GvNcs2veXytLNfKtVq9
# DATA XGu0y+22V+vU7KR5w2hBnqsz6Ay662qQ5cIKlt/ueo16jQwer/aqo261kJypu5XkupeQwOIupCWwpDdaElj1VqvX9i8jgVUNu2Fg
# DATA SWD5lFA7k8DyB9VBI5PA8jutWqt7/RJYNBMq0+87Tdp9n3xlPm6V8zTi8XSKHh+QM7pPGsMp8KkLrBNIdGhlXSLeYvyoEDKxfMDK
# DATA 3UEB9hso3lFQPHtAe+3iPHDdnE9HCTscJZTVQcQJ1yy2tfKFyC8EyBzRsyc+CshlTxg3uGbFrijDtTbiow01H2HYJNplgscqO4gb
# DATA W9Mv/n5OPeVf1EJxOK6Y23qy+Xnjp895zYYp3GZZL2PgO8lxbTPezdP6gjGvs8nF+NzJJWfB6Xw5nS+n8+V0vpzOl9P5cjpfTufL
# DATA 6Xw5nS+n8+V0vl4ynS/YgjohHw4ObdWvOZZMuSJQujti6/Ei6YcwELaqw2jIIFN1zLvNKgDPfASxgreSJEYe31TIC92LIA+N0cmR
# DATA jMnmtXcKYNqaEzCELWFyURL1L2xr5HbYF80xkwh9p6Hik1cY1wg8997Ojv4Tjl6ma8aC/cPHjNEfZbnBVsthNKXqUKpmTCOqeB+O
# DATA reTfwOBD3RUh1RLOMU4COUPFrY639rBHmeaX/CIrf4pQl4YanIR6Pzb41DvBmUWFPuk3ziCZNdc+Tu2U9Y/0y2vbcAe3IbVPVq47
# DATA Wcn2H+UyI2RUJg+apFG9CacBkQ9B/YePDZj/5BWTeAV5o7eaC6/SWAUVNrpGvT07BnlLbtS1wWePiuVVxTXGtrW/cDnXNd5uydBk
# DATA Dq+nhBgvS53tCYbuz5MxTfn+9m/lKzYD0tf973xHvtOjVKefvPIWSzy8sv9oA/JWoJuGwnR+nxH7njSqo7h3bAqXYlNwLAovNovC
# DATA Rdntnyq7ggnASomErM9icp8HMLe772sabi4pH2RdgNoy2lyQN/XZ/Yx5QHKJh7Y9eJ/7LW/zwqLQxqdy1SFgwep72VO3kFPNQ8hH
# DATA YzcS3BslJkWFQL16O7n9M0c28Rwcrub/XrFyQp4U46p1E4pcI2tVEy7KkvVxEinoFk1Zq5GwG8CMYckyPCDMXJYCAZ+AyGyyEA6H
# DATA JcepS4ZAX4xRGQ8bCrxkKoz2FqcHOA4CRvTxcM7iSknIYXRW4FKCWwz0PV4YZL7xafiQY7yKWeNcHaMX45y8ScGBOwfudgJ3BaYc
# DATA x5nlOLMugOo2Qsfr4tJ6RwibyLDVXF4FEdjMM2Wfm2ZsvAmSexVZ0JWri35b78TQjOP6NrCmS6QMlzlYliNYp4ocjzmizQIIWCtm
# DATA 7/YdhJgOMabJpwN1QSFq+VaSPxwWV7f9uFbyS/VPySnqHG2glFdBNXrXO/yJTTYvQWxuMWNr9tCKArDPkg0nscdbSbYIDzcEeEP3
# DATA sHDnilDwRjJ5E8PKTOf55ZHHlEfopRRGWkdxtjAEZzPpNSVFYfZfg+Pgvgyxis0MCis6DIpuouqB+d5OpnkuNGHNCiDSYofkFD8W
# DATA OUyQnolE0nipAqGmu4PhSgi46OkTnO5i18mcU1b4r+KZ5oJHJIy86M8XSoVpHE1wkTcagbAKJHGsdgHurlRnpWAI2VTEhsnZ1EJa
# DATA Kx86xdxSr/Cb0KGa8xnLOZ92/sVAqJmbcRDVQdSdIKqNRRxAdQB1K/B82mSv7+c6yRSObh5NMlGm+7JMygSoJUsFUErnvaVpEEGw
# DATA iOM7XF30O7rKIGZfDV5OZgsNjihf2HI2XRo+yB0ZXDm7JjeiBEVWAEJHAQTUWanfh8xvicFjTbROnTheg1RljwIMjD8pdSCFZPSP
# DATA GbgyV5h6ApLzIaejcid7bsywtFmryGx8YNEf+ZzHldYdZki0n1qBjNg5AO+IgVHui7YhTPRIHUvefJfFYysyjubrlpTDNDrisr/J
# DATA n7Zg17w2uOwksAGLUjPfBBtzbYzd1dJZLyHArmvjggLsjx5vVmCXihUFdkziQq2RroL2S63E/hG2jFLJk0Uq273YAqfMnaqIdDEH
# DATA gjKnXoGOsAkjwAYKr7cgoKsYU6N+xXszYoLVBRPtepMo5dmj7HXBdiVWEeVNIHKNeyuvDIsSAySI6HWJ0md7Ymn7ggVdsIL/8x/+
# DATA sLmGc9YoFc2UrkkoxL+Iq0b9aG4k7/mXTH2JuW8JVAuXajzTp+7nZG0J8/ji8Oo8Enx+b8iHwmluMOlFRwvoPqrQb0kPdyIVJeqP
# DATA AYF9pvCNBvybTNivokYvaauTdDdbfT+YiCmAyjqrOrEWTHHAYCv7fIXVFjzV43AOSSzZ3WSe9ljGA6MXC30sIS0ral1TMAOiQxD6
# DATA o+zQ6ElNoTYomA7y9M3vry9kfKJ1xrmnUny2CBehrr93MYPDpI0m0BkT80kQcTCHL6jj5iEEoN+UDslrEmI4aWaonDCqfoijBVyf
# DATA VIFThJA4obk8BZneECqK5CrRaFdiemZov2BFvrPF9pSTkDosrlB68yQ4Jr95QmXQlfmhOkowUgTZgZhlQhgmHKQKFNAoN52zcBzS
# DATA Ai6R+Ql15KkZGdSoOqFRI+W5ZASKR2tZNROXm0eKzj2k+a9m4Qb2e6r1+tGu9foRK/BZy1U435j1brUcloRH2A8uB0SoIKlyGfA2
# DATA GXu9oTxPOVaRIcNwOOQatseBoJcyeTXN0Di8I/coc8ZoKqgvwmD7E9nNWqjQPEiQPYs2SDBXpHoI1+rdhXpix8EWteuPBqL+KAZ/
# DATA VoB4KbWkboiXYuHNltGjlghtBb1/Pv3m7O9Ovzz936d/Ovs1dO/OfgZJPPrvN6e/PfuVSOP97vSLs89Pv8Lf0z+dfnX261VFPTsd
# DATA 1sr7Gavx4dlvzn6Jp06/poustyfSe/T3jx7d8uXZP9Bzfz77OeT0kINeEp6UjfTe12e/oL+/xs+suPdHJ633PERrxNJsvXmZcj6I
# DATA 0Eunsi0Yig0/NLEZYb4HHCPEMADTDyMFWd/A7w/0dpIk7EczhbnSBcYj7u2TmMn6tyrpvSH5sjqQE9OzozSonZvW0Vttk+uT0hPT
# DATA yVYSPxRTEsqT4s0Yiaw1x/DkWtSyeUf1TB26oKqQCSPeNgmnC6ent0ObXbmknsB6Hst56EGUWeJmPQIQenQTPM/D2EfZsETmGp8o
# DATA UR+tcM48ayL9y4cO0GjRZIIzOhATosY2YsQXsr8tMsDFTvW0JPbOL4TT2HN+/gn9vJbUu5R7f0kWYG7EtV+DZ9/JsV/Er9+MWxeT
# DATA LNaAJa33NLvOdSjpFYuqF0UkpBow3WTBI6a2S0T+V3xiSUSxZHFW1liFyeI4nMczfiZM+UB7THBpPooH6S4yeR+iDmUZq5gjql5E
# DATA CHjjLhV/EmGDSUyoDHu2xNFn5kLvDNJFAmGwgAlGqZI5nl/SYfskRP/hEi25ZYQHR5QAEVhhpTptDGkwFrmvPoLVWs/MqeE5NTyn
# DATA hneNani7eI+d5iq7gt0bxe2Xge1XgdqdKp5TxXOqeE4Vz6niOVU8p4rnVPGcKp5TxXOqeE4Vz6niOVU8p4rnVPGcKp5TxXOqeE4V
# DATA z6niOVU8p4rnVPGcKp5TxXOqeE4V75lRxWu2/F69fVlVvOGwGw6eI1W84srzTsJ4OdW3etdSjatX60b1rdZu53Xjhv1OV9UNZTAi
# DATA z2qSqGdJNBrVrG18UduTw1N+N5deu+H36/2VhvKbNc/3/ZHfrh7XGo3Pyi2vWyvX6k2v69OfarmDL+Wuv6blVqX5mj6l1qyOGq3P
# DATA 2m2vXSs3yA5qjXNU50xiKzJxfnttBXQs5T7KvGWc9WZWAfXce7/V6PutenUly/VW1as1a5+VqawNspZyuzZpNijvn5X9rr5y6QLU
# DATA /EsI3XGv0EJ30sEsobt2o15vNHYQuhsMW3mhu2DQ7Tcyobt2q9ltNY3Q3aDdr/Ysobt2rV5rtG9A6A5dqrwdb3jsXqxbi/pw3wtp
# DATA FIiCkiRcWMxbkYqr84JZtlyWT1rhlpUgla6hlUBkId5vp7UuAn8hp+px7K3KwEk9o5bA1hbdhFVXM2lgeV5CTqUt0nXrtwoUFe1W
# DATA ZdbW1oxxfHr1q7pNDW4HK7guKOKk3Zy0m5N2c9JuTtrNSbs5aTcn7eak3Zy0m5N2c9JuL5m0my3mJsXmA1t3REhtgFNur+x/V77x
# DATA kiPLcinJs3gejOV+9KhX3wvmo8r/z97bNrlxXPmefq1PUTMTDnabAIgCUHgQ1dSlaD3NSDIvSVt719I6CkChUSKAglBAN9uyImT7
# DATA zp2ZGMc6YnciNuLG3Z3Y2I3YN/tCY4+uZdnSvNgv0P0V5pPs+Z+TmZWFpwb6mWTKJgkUqrLyOU+ezPz/eCa5wxd3b1MO4DgqvUc5
# DATA 0cbQmJmN+fad3DvuyDf6MeVeZJq8he14O74dyodymMwKZP6dc8HwswtHzjRBTKaA5kiHO0TtDlEvO0Q9d8zHHad2x6m3PU69Rvj2
# DATA so5ZSytgOxh67bLKao5ZX6OQx1VQF7rqeLaqGfjq7ezvKklb3exG7MDIBODVU1nfpL5nzII8i2EYswBdoLAN7PuXRSdsseC1qJK/
# DATA WvhWxlNIMZthDcWAQ9WS/6dEVz9v4msumAj79WURbloRrmweXx5UQWnjeHA06copkVQPZbq96nuOA7EQQ9+KYdOOYD56K3kPD1SL
# DATA ioxo0POLe3jAVh4PYwzwwuREH0h+tweVTfQhfAw/5YEObS8ls2RcYJ8mtdIBvP6DIw9KmqhkMXh5YhSJt17oXFLr+Nw4NUMVYpeC
# DATA oABh5vR1gJ0ERo8KSR8HZ/4E1+QonWLdnadULME0ZIvYEgHAaXBWYORl1C5OknmydnPXFgOAyYbeL02Gke6I3qPZywFmSH0GYHD7
# DATA 7mB3sEoQop31NacDGl6cg8UOEuss2fWWrLNbX3C7dVso7LXLA/GCubUQvGj0DXKSgEz9SVl0W/EP2nyMFKbIWobqtasKPScKHJeB
# DATA TV1QQLpocuoSNanl8NTNlBDn6h+y2qYpsIj0GxOkVQ3rrNqeKUjznh49EZqlAqfS/FS2xSLMs7pHOUmX0MNGidlQ2WeoYPQhjZSh
# DATA hMCkJuUNFIVOfotvMEbJvAQ3x/kRi71KlCPKYh3jd81ELeY5IEVV9Iym8aTAyuwcG63KnrPQtOK9jQ9ggxRBkRWAIxhrov0QC3Pr
# DATA Y/0Y0BUVa96mFHV1xN/UElddmt0iNpQEzr0CT/kK3hE2y4qqE3qMabIfQcWq5FlGdcLKokOPQQWK+rIquvqFizF+iQRs7D7JWZrO
# DATA 0lxmaebGKecxdR7T0wzU6xemlBikSllxkiRDVqnjBpHJUw4G0lSWiiSWVD0viLOiIIMRdOfQjLA+zVQw9qx4snqn2hUvI25HAXuL
# DATA rQSl7ihtUi03cpjo+caM3YQLOBxgA4MIZDso2CZQMLG4bNNq1Z3Gz810F/1l9f1apZNzVX1efbeW8cybHzcfI5bl35YcF/9Vv74a
# DATA 5aILQ1AuPxpF1JmM2bVYxJFFbRlifcMPvH17JaNSK9MF5Ub8MFIEMpqCYKvc4KhAdjv2/rapXvTwdYrxEiFjD0mKNQ851ZFyDwFj
# DATA 6zBM+6Klqi10ujQYpBfBwbmS/HtymHD+dWmcGudzr1rO516taeXeY16oQbK5r1WZBMVSAJ2nLEcp0phyl/iFBxHwRdis66lDuCJU
# DATA egG5lWuD22dYsDrDrAYtefY29akUu7cmPJUdywQmy7fKXK2rNgIr36YwpXiZjA2neDSbYsiBaOkgP7HiEYNhPVTzaHalKHhmEnaA
# DATA HY2DG5B39S3y7gGqwERkJbL1wVz2zVW7aqU8l30FnkqzibovRZHSPFWUUkHsk9aI/ejdSXiIrbx6aYD1ZrOlgfPkmd2Hb5ll76/O
# DATA r2w0UAi/5GmorWudSW8xp0K4EUD3Cb3wgGwOY6aThfuUGt5AoZ26rDo8TLpM8vP6WAf2HolQMDOtcMUsn5hVmZQGesp11uRFi76I
# DATA bLMHs61rWmV1xmUDo2SccQzkDTSdh49xVXldRp7fpBrW1XkVetU67xmiioptgexCoOmScsSI7cYYea5ribc/ixXfi7mxynvDZiNv
# DATA Ob+pCK8XxSGRYbx68RQSszbH6/8+/vrkV8ffHn8FxtbX3vG/Hv/u+Ovj/378FaO3vloEdv3v9NO/HH8HxtbJ3+MWT5Bcx/92/Cf6
# DATA 6ZuTX578YwHhUJgU1rf02x+9k7/DT0W642v6/Vf8pq+Pv6U3f3XyBePBgOxSBLBf0dc/UoD0k2N2PQ8ulQzqhy5zaPOApA9JY/hA
# DATA qUlqXOBk1pmy+r10KJRh0VTgiweY/sVDcUFKu4ULtYfT5+AAQKGEnwKHkTei8nbPjtLIT8LBWozXm1gZ74ZHJqaO42X7WlQHcdUg
# DATA ryWlcnkkL1ULsyWjx6paDmKK5+Ro/n6pjfrmd3OV9CJhXnAZqpiIFr7szI90vBzQa7Oiu3Cm1+MoAx1kLIgJIKm6yzJUDi45L0Vv
# DATA g71AIiPMUAVzihienyN8LXnvxF09O6beTabX4pxSKV0ge51eGVfbM4ut7LrQXqenwqG9nDlw8eaApn2dzQp4KVZbrsoCuAwDYKPx
# DATA f8vh/2pGf6mYC7lgQb9uWKO6DA7YQvIBNcXaUMqc9/UpK3ANhOoVJ2E+ne9O1dYI3gLBIiFxODFv0kFxymXBCcWpXAcbkcGesK8X
# DATA /iBswEnheosm4aCgLDka0OLuDMUXdbkYYaxNqIbwGnI3wzxxhLUpYHaMwDygQMXlAecUtXG4ZuJRkbKYQeweWRfTeBRpRxUvnyF0
# DATA LEPDbCmIzUIvFjvEgKAcJcxRwhwl7PIoYRsOORvNgTY1na92GnCWWcBFTAIcKcyRwhwpzJHCHCnMkcIcKcyRwhwpzJHCHCnMkcIc
# DATA KcyRwhwpzJHCHCnMkcIcKcyRwhwpzJHCHCnMkcIcKcyRwhwpzJHCbgwprNaudvnnM5HCGr2g136OSGELS88bocLsfPEDr+o3+0G9
# DATA NUebqlPv2IyW0aaqTckhLiMpgxorUgopy/dzSj3zZVfx7cKr5/LfvDMXetDyLzH0Vj0LvNbKBS6pygL3q3UbApYLvNVrttu9+cDr
# DATA QevCQ8+B3mrCYhNImV/PQG9BMxdAFIRhs7rQLOhxz/ebB7VgUGl6fuMUAtnqOtE4A4CMG5sGkEm7zQHIgrBV3wBAlrsCAFnQ7fTK
# DATA GYCs3gmiZtkAyDq9TqUbWQCyoNZptS4dQKYb6Fr4VMkPNIUsd78ZHfUCQbAJbSwfhOaNZf24zqkFR6b1aBuLMkue2XRZoFRXFkjF
# DATA djxUSkvWhH02iHJvznkUxDLAczx/Md4kPyA7ASbVEo9kxXgkJVPml1mWLPQFCy+o3NVzLeq9/cwumYt+k+25ZVy0VquVp6FhlXk1
# DATA pSxXboW5slhj7eRvnPM9GPehw5A5DJnDkDkMmcOQOQyZw5A5DJnDkDkMmcOQOQzZS4YhQ12gULqDqBDxMlF3r1xgpzt/GpPZHaV7
# DATA P/24AIfqQbTHFmwBHe1D/LSHKnnXVGg+XQbraLKz+1nc25GHdj/TQVMLhQkSjjpRaUQW6m5RvequHfxdVnXWBzd2JHq7d9EVfHTr
# DATA SXaMrSs4sc+tOQ72Eer3Syni2Mea9yL99BQllZU8aGI82VG9FfSJJf2UgFH39t5Y7d5PfwDD7i6lD4G/Rr/tfsZP743v8pkMihP9
# DATA +Bd8jeKxNDW5BJusv2sy/K7UOkzoudFnNYzy/C2l70x5r5Bw+uSPUX72nuCQVP785YSizwQPyo84kewTW/7u56tfx6S3ThQPdnYo
# DATA qUWkefcOm7aAvKksoZhQkk29oIbEqS+xG3f3s6zCWJcl7vZ9lHE2Fy+rQSqWyFXJITUW7H6WZRiKDsUZUzbGrylyHku6IZ3x7dv6
# DATA 5tJ4RqbJZyrmr8qdOGVH9xU4IjSx/hCn7v79i39SZxqBzYtv+7vUxVAkFoIv+rtrwsbxSDvsRzguycsfi6F/ntWFz1Ud4cmkbpOL
# DATA VVk9cDdX++9KPdvDDFZXPeuGQiUo51vUZDYSKWEh9HF14FZGF15fZ+BmbV49NcEZ0tOe4vK1uwur5mc5MNfPrGsSj6CymrUHlShE
# DATA RSfJzAGXRIvPoMQDmg+ZPlXXQPOYjBW7uUhTsIfxiKaLywLFSho9FM1lkmPGOJ2JM+pMOH2JF19fYluSzE3QneCVlZy/fj1O5n0c
# DATA ggeRA+Kr+uB0uI9XTZNhMqGZ2VqmzE0UrXh+jnBfBmlmUWPjolEzy0RMzsia8XJLRFKleYXtnl/W0sCC2TRyYvQydQsEPKWeZCIf
# DATA ttD7U7LKCuJ6Ei17RN5Y3rKal4wxiwRcT1gP/dlkylJfsXrvmEb+kegnJErqw4jYrxH6OE159AU6op9rOM6EcibUhibUXP/qRLuc
# DATA aJc1/K40vm6CmNcbsxhMrbxslZHyelt0oeymhJFnHCVoaIf9JDdCCUJAD2Al7z5EbFB0rKkTylxYwceip9Qcw0Hcg+INRLfhfBAJ
# DATA qVEUdTVmbFt+iomoAj4oOW1IqxeWKGk5eMom8JRhIkXHevfq8zogyoTdaCKBL59X343dPsLNfsCfVt+pzR3FF+LPzwM6xc69LVXy
# DATA mzAcV+vkZ2WRY1mwV0+L4/OsKBvZMH5Nktl+P2sMnzDsnSU8NC5pNiLjkbWosg3TaM8HSczaVh02Dz19gh5W44zF5sYs3wtjk+Kw
# DATA H00vgjJwjvwLtsu/H0bpU4+d7RZaANq4Cu5k0suSceIKT5lnaJsOh+HgKeWVlg/k8HDbbABMN6MavWjEZcDibTgF4XVnEy2uS4PU
# DATA xTAtsma4LZyhsj7fslYt+fYGjfGy74+ZOrPY1D5lW1Gdi6KVQoZYPRqBZSF5ydJ0spiQKnpXlE5L3t8wECPq9Efxp7PIKChSJaUJ
# DATA HVgJ0z6mHf2QayLydaoq7gXkZtZNbZuXp9RB3etJTn5IdYdVELVUs8GQmkyiNHIVYgtVoUYNEp4s3M5TSEHOmbIq90KWXVTIv0Gk
# DATA Jpmc7UpDzoh69/LD8HW14Pp2LfiNcMB2hJoqRDaLBsYBZ0g6G2MCRgkMJ+0jNTfoiM6i7HQuebxSg9xlOfKJYrtRrvWiCCKKmGqR
# DATA RRGl46gTMxFW1C8nR6xnaCbho+jwInLQHvu2rYDl9VmYDaUKtoLKNTEXNQWXpl1D7trQ2StSj5mGdUJQeSijDsnAhqmOHRRenyxC
# DATA 1C9kGauAsvAhVWroQB5gq5jaY3NjoSovkGsjC8L5NZxfY0O/Rr6mObeGc2uccU1opQvk0jTKVZXN0V9hilM1N96Na2dlrPNuMJNx
# DATA JceeN3rzMgd2f6uTi/qamfTyrgZ75DRX9KyXcyk7H4mdIfQt6fXENAi7YhfkHBK8q4V+ZhvJ9Do7anvKrvKL6BY+4g39eIVESj1t
# DATA ekb93czzq3J8E8PAhIx7Ml74zB0uDsNnckdZzslFYz6at9p3wptkOCVWmW4cVfW0iar+bqJaOTWqfnPjqMq2H0SWP50WN317Fjtz
# DATA xcSvtix6vhW9yprYqVVB48+ScwE8/QNv7w7vUxySiS03svkxGd57TaQVsizEsRC7DmaXcnVuTIP7VI7j3pEgsopsfDNW+zCXVjhw
# DATA xCSiyWDXMrVzCv//iWzTjp6g0sS8h1HSgHRkynAY0vAO2M6YHiUDDTMwRQXKZrEaSKnohGqyJZRUs/fXQlpiSE4GRYZZ8o4teksX
# DATA PMxEaKLwohS8bvzzn8cYUti9MpqlEORPj8j2TYZp5kW1Y9aPBuNTFo7nSjVbPLb9qtkysOS/7Nmixx/iQ1biZwpMtnJJo4ymVvUR
# DATA G5ZL7OWwyi3W4WxCNjGZdDbt8L8xvPAr0AbzDMKT3+DvRdrhfz3+knmEfzr+7vj33sl/Pvn18bfH35z8F3ryO/qkuIXMOASxUALn
# DATA kD0GIn4JjOLJF3TD707+gR76Brd9d/yvFI5+8vfH3wGX+DVjEClIxzx8HmYYpnplEwuu8CCeIEfpmYLyV3KHo5EYLJxk6M4SYbKI
# DATA HlIpCo0AhpUheFBPqo2ecRx1aDa+Dm74SG9joAGA0WoObWhNJnSBXTXccKFULg9tqOqIvg2cDU3c4V8W7sf2FavDfZz01J6WC0cb
# DATA cgRyYMM45crusIabFduFYw3ffDYeoJcJtTNkmHRngxDk9WTKmj0l70P0/dx3Zfu8ePELG+PpWbP/ieIwG3JPmco2KLhQkmmo17LC
# DATA kaBjFoCGp1fB1VbLfMu6Lpzh6WlwOEM30p9jpNfcwrMM8C+Hp/DKBveLH9s3Gtq3HNmvZmCXajmXBxaz8LpazmXACedSiRUAkIAU
# DATA 5y/uWInV5xznExSKS1NB5UBb05uoUxQPb76WbcVaohtW0oi9ovP5tiGR0HhZs9il06TDK448HmtUHPPjuJZ0aa49Sk30o9kk8cIh
# DATA 4994yI/IbIg7MZbGczZBzgKInuFgMQLvRvBGqR3Vaq2QrAcqzvejMEWE2LbrTOGKESORvTpCqZO1dVXU7dmR1C9HK3S0QkcrvCxa
# DATA 4YZDzUZTm00t46u08c9i4l+Ehe9YhY5V6FiFjlXoWIWOVehYhY5V6FiFjlXoWIWOVehYhY5V6FiFjlXoWIWOVehYhY5V6FiFjlXo
# DATA WIWOVehYhY5V6FiFjlV4Y1iFgV+rBZ0zsgqjbs+PGs8Rq3Bu4XlrUmHge1W/fFBstT71G8Vqw2sE9He/GlQ+rbW8ileveNXGQauV
# DATA y6WO3652evMYOwqrvhRjV1sgG8pJPwH4tfIAv6DqzxH8as2srOXYWkbwi5pR2FkEJ1p8wGaQC75SbeWDb1VXhm6SmQu9Vg7WhB6c
# DATA KXS7RJq+V6s1DmqtIXWtxVrroNbaOKf9RRhhw/cCv9GvB8FcKJ2g0253lqIot8cOSrvR2EFpghZ2sN4Nmo3uqdjBsNfu1XPYwS79
# DATA 3a1Y2MFuPWgEBjvY7nRq7ZqFHawEtWb10rGDZpsahP/3N5qvr+H2iX3rLdhF2hyfe5sZKNXU6+2Iups4LEj8lgIMA7USV1mg9WFh
# DATA ceEFc25322jUBZKfd5O55/mwA7y6/LHDZOt04xwKtOmETBEjNx/UvXDeULGwgfnI2psL9Iiulr3Ky7y9spiST1oFvk/+S/2xZ9zr
# DATA iYNz2VqYz5M1ZsvaJLM94YCDDjjogIMOOOiAgw446ICDDjjogIMOOOiAgw44+JIBB22+myRbvBhCSuOj4oj+7g+a5duVcoFmluqn
# DATA Qy7CXZmyaczXm3JIhg+6oZHd5l/BpesMEXDk/X//m9cq41s3isalj+i/EWhrFO69vfLrH936kLXU+RwdL9QgEPpRgijxlIciLGGZ
# DATA wzeIi9c+wr1MxwvbKULcNU/hE7/rXfsom6TOi9Ip/MjRq96//+r/RWQW0r5TrZRvy1UW90TXgCA1yswhxNzZ7tPOdrsz3S/6me5t
# DATA SWE34az3nIttPSbsPTQN80TJex/V3tZ2WQoHu9bT4c/P0cjLoIDNH2a/aAbYoiTAWQlgeX+tPqv/HlO7pCLIa3qR0bX5IVyPoddN
# DATA 6If0kM9oP4QTElWLpYD6YTwpeY/jKbuftOC7VEARLp+N5XiyKtzc8f0wkzIaQ7Qx6fFZ5Ew0Z07hZqGcn0YwlUMjtwOb6OqVbq7p
# DATA FKzVgpwx5IyheWNooUd1ojdO9OY0M+pmiOE8lPrKRItuYvAXnyRto4jzyGg3UDOM90eK/KU01BQ+ckLDQgfiFj3cLEoSaQj8Ktyj
# DATA Go/DG/JZvkN0aOCGHNjaLUs0UzYGfz2B6gz8Y5mSjc2DYd+FqHY43NdmuC9KCvRJVNKn3GpWw77Y7Siy0Pxx9b28PZd7lif86XmA
# DATA d1l5sSV35fEafpLOVSGuPECroNIV20qAK08OExFrSmYQjAkhxyKQlSFaipZIRA0P2QslskxiHtK4dgAv8s8hzzIZ5tWLRKWIbL8k
# DATA G+9CCMJQ7QhFo77HhrI+cyqNRs0Olgs7LwpAm4U3sUmyBJoc01IOGBuwoMwZQw9YgtDn41+dueQebVxyj+SAuVjpuujegy2CjjBk
# DATA NgAVx75S/06Z9BWNWR1HsYTy6DAUH0v6iNo3FYFMUu9rPiM8hmpfFPemg2iqwAITFZd0nEzPX2S5lF1dmWW9yZZl9qN1tDLVL0mZ
# DATA /QgCRMjHdkIRsgFRLE2k11G0oNm+MLIod6kTx8WkR9aI4Wn1okPRnNKD21Qk4XGnLO5wSR8y/Y2ZK6bRcem3Z+nR+Usrn6bnoLg+
# DATA 2Li4PggBbufFDOrrMx5V2hctfdMYqNfbhz/8aXQk1n47hIKW10+G0rAwORhxaKxRN/KooCaghQGVA14VO+B78TPBxzE0ISvMeeG3
# DATA 8xdaPmVXVmjZKLxlmT1ZXWZ6PFe9oigH4lpWXuKPwD58DAPUhFJhBQ7EEcPyyB01TrA3zrvP5dtjfBd1QhAhw7gnlieOTXnjGR+e
# DATA Y/GEEdAuF9DvZXG/+SVS2bREPoiUch2Gj6n6SREu5XxQpAcYaU5ibYhQX+Lx8S60gCMRJBQwoGo13L/xzBoBwOzmoSxOtZGC0hX9
# DATA uwtoM4sJOVMxXS1h7lwYk5fBz2YF4RxtztE272izq5TzsTkf2xkXG1f65C5JcFqm5DLTwwiIyg0b07jYrhFqcEnkuZwnS+89gb3P
# DATA m6yx/NTkfTM8E1a/nwI6y0Ix3ZV1KaPGnYY6q2/IYTvU3jID7uJ5gdq1t9MZngq4kwAywJ36bgHulmLjfLmswXHljSF3spsH7kJ8
# DATA EMaYUJChUsx5NedAVA9k3kMdwoLPrlFm7Be2tXuHWMjk/UWN8movn+/zI0+iZ+iJutZT9Muax2r82Dt095H9TK28xk24ElGnTVPs
# DATA piVLbfr8Qups191hn0LxPiHLcxQdlWzJZ6XrLJ0AHEKHiedzSwsnChanN6yNaZqkTHesOlNnQXHC9IoHbgrauOPFocF9i3jslbtf
# DATA q2vzi9W2M48Bl1Rg1UqZ653VwqmPmmn4pdqT28nXVOhNKxl2CkWrsBfIwn8mXd+I4jiQqSKrZo9nE4DeZWE7SVk/1RLI3gAi94IY
# DATA zxlCjnqRqDMJe1MLIfe+vlY8+dvj705+efIrQOSOf7+Ijvvnpfg3+vIVPfXrky9OfonLHv3zFV38Hf/9JcBxdOWb4y9P/s4g4b4+
# DATA /koppEPhawztVBqyHSbuxpv6bJmHnqkz3l+HB6H3ZjeWs1gieq/2lfDstzeJo1GXOhD+dphMBl1j/cPzPRuL7xSuBHGdDY6YrpvA
# DATA pS0UUXYaZAsUqufBU9EzamjdtQi5NyCgwVoTHv8tPAnHkctmBKZTuGqO3PKiuTyYXJ+iw+SCDE7N9VVfPw0m9yAUSfDLAMrx5iuy
# DATA HelfGhPEdYXRHA3GAeU2K7oLB8pJnoVs5ozQucm8ykyntGGjJlND6aDIctEVhRf4aHhDv8vW9v4spEYxjahv+2GcPi3A+qGnHzz8
# DATA sZeOI0XKwPF3SptShZmxDQTX4nQD2tzyOrraxFnaBm8Kdm55Yhx6zlkPl2Q9aCzdmY2Gl8KFeHUGwyXZCxuZC1taC1dnLEglXZYZ
# DATA xlC4mQ3tMih2VjYANIdF4m40BoeKTBkzUJsc4tn8imzpJMPhDN01FvDexQyiww4LlhRJKV86kT3iTyJ2UIj3DxmWqs32NNJTkfH1
# DATA XjzhU7RpujHhDiCtVPlmNUyMMuSALMKJ+DnUrz2aK8d8wIF3BL2ffEIjmsfJ61AGJr1pyXuk4y0HFBQsbN4JvGC3yFkBjSAzmhZM
# DATA MkN+QBcH0sF9yuS4I95jTvtI3DW8lzMaMUcHJ+TRugAiU1WCctUx7xzzzjHvLpF5t+HodaaDXevM8iufaVyER/Ws8wwHwHMAPAfA
# DATA cwA8B8BzADwHwHMAPAfAcwA8B8BzADwHwHMAPAfAcwA8B8BzADwHwHMAPAfAcwA8B8BzADwHwHMAPAfAcwC8GwPAq/jVbrVydgBe
# DATA 9bkC4C1bgd6Igmfx4ioZjk5Oo2X53phTKA2aueyqBa1GEM2R1SoVKoDaGrKa9erWmV/drLQr9erZX12pn/nV1WajXeue/dXV6plf
# DATA Xa+0qrXG2V9dK19bWdca11bWQe3ayrruX1tZ59p1q3mVGZ5r19u9+rwZnmvX2736vBmea9fbvfrcjat8bWWda9dXW9a5dn21ZZ1r
# DATA 11db1na7rgT1q8xwu11v+erzZrjdrrd89Xkz3G7XW7763I2rfG1lbbfrKy5ru11fcVnb7fqKy9pu11W/dqWmQuvMrz5vhtvtestX
# DATA nzfD7Xa95avP3bjK11bWdru+4rK22/UVl7Xdrq+krG3XQ6XsVRuVflAvHzSCd+hr3unQaNeDWmfpY7Vagx+r1hcfq8HR0djGHFMT
# DATA EAsu79dzQfrNarWyGJOgHHiVIOhXysNq4JX7lfJcbrSDKGg3liLZm2eiqVczmrr4cyyaerMcRkE9T1P3W1W/EuRo6nN8ddDU21Gr
# DATA 08to6kGlXq+1DU09bLV7YTmjqdf8oFMpXzpNnZ3BxTZv0jeeTlls11j0zNvaFIe1/cw8EN0sxS1bdtMbNRq8QRPbM5mJvrjbsQ4/
# DATA q7yGD4Jtti2jbm3LWAl0t0Jdz1qX4lJOy8Asu+gawccS+mE3OXy1RT/iT9lTpfh5iV41hAtsxRJsZSG49XmYBeipraZ6/5osW5lf
# DATA x0t2H6i1Xl3DzDKA2guaeboLcycK8svb5dWwdbuk1rjDl9U1dnKzX91B1R1U3UHVHVTdQdUdVN1B1R1U3UHVHVTdQdUdVP0lg6pn
# DATA FqPSbtjZNfYdpdp7JNofmfDHXSFWcZfNtvLgiHHlIipSHCbdaE/QFXRRttmiUWfXRGSiCBtkrxIE9YCvYpYnsmnpnmaj89RYIc7V
# DATA b2iUGpCOiMEFMYUw215TAo+HCjaS/VKXFyTTLkLmwsQXVHNuG6WUhupop1yo13ZhHOGgys6dn36k/nt176/+Av9OOJiP7+wXqFwt
# DATA TjuXrbcIp4eqwN5nB+EoHgzCVyuF8WBG0/701WoBknGvBp//lKPC01gTl481nv7xbH8/SmVcZAEy79H991812PhOFA928Ibb89nz
# DATA g5LfZJr82/EbAq1/g+V/Mh3euVAkABHAoUk+gtD8+HEsUHm/VNFBonNWLBGMCiJ4AU09ETrkF6o6A028KeT5pmQu6xokSkKQbFFA
# DATA es6ETEOWrr6+zpziDI57KyzZz8xEAxJpc/K09HRWyXfvYmSB42pOIwdiHyoBUHKxJW84xjIQ/GUhL9DhdOqcTt02OnVzYi5Osc4p
# DATA 1i3R/FnNsrgpSnbeeIJ2yhpa+TgZKbv7eUm3/RmkcSHMtEq7TYEtRuDNxp1YBY35HauxarEqptHOS9Ll0VoLcnTmvn7l3kMMTdS1
# DATA 6IiLN1zLTf1Exm2lmJaRr2ADJ0yoBwYQqBss4xRZRX/KAvUSXAotX0/GfD3VvQuxWGhNKbU5ILY860nGeULZiuIcQRufkhLDuNYc
# DATA Qj7yl/Q4OtEzQNRE1gs9lXmYRqpVSn2c7h8qu4jl9jKlWzU06vQ/NoaUpw0pKNYB7yNKxTQfFuqJyqGYdSxK3k8wci480unPoFus
# DATA 9ceUuVLyeNKQG2gFDywAVPHUFnJU4cyiIOMSCn3Sc6OPZcxKjAgzqJheZc4SpOty5L7q4iVHVK/OjcXkxjQZK7YB15VkwmpyUD9L
# DATA Z2OM0NhyDD1nqmudqGv1/9PwqcAVYBWyPYPJ1/hIFaoeXMLD8CizqGQAktjDV+09idiRqePGYNfQMsUYRGwPOVy34um6ZPP78bZP
# DATA Esq0NgbDkOsczRt0wt+DB8WzbHutCsg0qLxeoNBQWbSLooSFrTGXHEvJhV3qwmNDtlGCcjoBIkOn4U96gpEJymnWDQM6w6yVGVON
# DATA qXbalFPZQH3OIDlir+88ZE2UwV58gbNs1HEGqjNQtzFQnTn68pijK83MGy6sbC/wLyLMBjk7VVoM/T3t84AEW0VZqNkjrNejUFg3
# DATA VX75+VITPQ3oYG3lENwcb5G59xp10PMtVR9Hy23yapbnNnmpo2bhgL8tay+Lx8Sk9XcSuKXkjUejjo6OUl+696OFU2bswSebZ4WQ
# DATA t/Usf+F0zUHA9EYarZX9hrIZ+1p5mvNHG2NssC0Xb1ZWmZYHZl7HbGzZkobBSYM97FE9XTCYr7yBmTdHLQffHL5ivi68MYtR8xf1
# DATA tqVSLBC7TiV8jNSLCxSRSUSmS9gmq1sBPubaO06/SlPQBOB+9d7joQC/KTcNDZmbG2v5hoqIfJCftbAMOKjv4ygZD6iFfsjrHsiL
# DATA bP7BamaKuCgyyTmd8LzhOA1RcTXozViL80hpjrIqPR1dNfkzxj5mD7o8FTNNZhjYCSEzTsaSYJaiuipV2msi9nBCRmRnuj5iD3i9
# DATA wUth8R/p6KmLMpNmC9wLUZU4j5CThxNWzU4ORzRlo5/iIeTQdWVdGpsHMtlbjM1LKFLsuMnOij+rFT9f5Zyf2fmZz23Ar5wuXJ6f
# DATA 2fDE53kcBqt2IzFfV8Ff1iu/9MObz8ayb4dXwcmUiZJZqn2tp/CMs2BMv2ddMgDf5mkAZn9joLEx+j/kbhARywOM9Q0ZY9lME+a5
# DATA wmqVHb8px/1qBrFah5dpHn9cfS9Knc029tuvYRQvpozX0k3q8I0RE8ow33k7fuNUxLQVTD4P9EUTz9ppxRJswZnmVX8F/aOoygXs
# DATA CaH2SpmwPtLmcQs7ra9kvOnTolvdNLa8kSPrwIbUMVDfMRdH7M6xUePTbp4zLt9N7O57KVlMepnGjuoGTOo3NSqZO4hJxGsW2jP9
# DATA /AKqzVqBdMCDcDai+RAWBNJpnlFt0t8FnIbNLl4jsChD6NknIDMDIS29TMm7j8sHMdk79iIZW0LRs45azfBkPUIddegpaiY2eIQC
# DATA sDlKsWGNZx08YxMjitcqlKE0CWNFbwJLOhxLTz1XnpkDRfWO2SaSXMZa7hGD5FnkImfFLnk0h2NawmHiFbZ5EBMzrbpJJPgoNfPz
# DATA wIk6RCWjzGBkaGeq8D5mFDqdk/2izZosYPYsjTvw8sSJhcw+/m8nvz7+w8k/gmp9/KeT3xx/e/zlyW89sLPph389/vrkt4v07H86
# DATA /u74z3Tf3x9/e/Jbuvv4D/Twv9G9vzz5TcGjT9/Rk78//u7kV6BoI2ghaf+S/v76+GvmaH9Bj/wL3QKS9h89ugu87t9QsF9TsF/i
# DATA 6ePfUbT+yE9SEL+jv78FlvvkC0fXvvkTQurEkmFUBFlOEFmaO8V9VYeaKUB4A14G5tXyh2qECLVNWxAkGDunyIwbDyLFC1O0K+r9
# DATA Jhpqz2ywzGhdS9F+hIeoD4ocOjs338u6h6uGZ1slcnnEbFWrUmumxxe4Yqbzd7ejMOuu36AvXBnbEY31F4nKpnCZXR3rkUxtrViY
# DATA 1L2krOwNCu3CSdkP+gl06kNAzGlMHWn7lTKY3U6KKMm9CZXbwh5w8fmSxUKd1EE0uIu49nmbFNl3qe2lClPpDfXmlG3q32oLJmtN
# DATA 18W+PjXyDnvthvVzDusab73daP5yeG6vcCS/yIF8o3F8q2H8SkZxqYkm6dlu32ttKpcBqDZplO2hq5LHnbfy+HA5F2QnJaVhn6Uy
# DATA wmlf0tDDRsi+LNnK6jNNz0Mh0076R9P+MCsway9kqHNDIYsxFG9CpP4g8Ux0Bbyrmcscm1HiSatZDucteff5RxboToVMzIrOsoSl
# DATA elUElE6TMVlbfUXBnYZtZJgcsBPrIUuVAWRTfnXiVPQpdJZ24IxwfGnHl3Z86UvkS280pGw0X9nQ8L0a2/0spvsFWO4OJO1A0g4k
# DATA 7UDSDiTtQNIOJO1A0g4k7UDSDiTtQNIOJO1A0g4k7UDSDiTtQNIOJO1A0g4k7UDSDiTtQNIOJO1A0g4k7UDSNwYkXatUwyA4I0i6
# DATA V+2Ve8FzBJI2K84b0aPt/ICLNQj69XLloFotv0Pffz6fj1HQWoK3anp+s9YPavWDJvBWzfxjHb/b6Przjw39WuBV6NFqueg3vEqV
# DATA PnjVZrFW86r0f/qtUWx6taoHeJZfrDb5WgW3B1615VV93I3LZa/l1ZrFim+/lXdC5tlW1W4Q1svL2FZL6kaA+DQO/Mo8oK1db/vt
# DATA zrJQagswPpuSVs0jgyVcC+BVz6pvNU8yj8Kg0V6IYaVSP38MK341i2FQveAYtloXEMNmPYtho36xMaw2KuePYZWbxCWVco0ayblj
# DATA WKtWLq+UA795/hgG5eDySjlo+RcQw0bzgkt5G5CeDEIapCfjmQXSa9UCv9rKg/TmsXl8JZwH6fW6rSjIQHr1MIgaTQPS6zTaXZqj
# DATA G5Bei6zjavPSQXq8/bO4zrovVef4dJ9bDy2y6HIuIb+Zn/XoTGAbCy5byntsetwpVrrR/m4u5DlC39sRjetxWJC4zzu/q+z6liVv
# DATA hvPNr9+rkHmytumaWkmb7+zPrVpJRzCe3niUs9yNYwFHDLQvHBvDilsuAdWWOaDZD2eFp7xgi3g+VZvypYHCsLwSDSyvLN8OtfCK
# DATA EmJNNqs1yycTVTcGu4TJKg46rdXQvayEC3aZrJlFLNY2lVyrGiln9/rC4akAav3KaVRWUNvNRx0E0EEAHQTQQQAdBNBBAB0E0EEA
# DATA HQTQQQAdBNBBAF8yCCDqgpoo7rF1Wghx6LMACd9JgWXYynclP/h02J7Ulrj7P+3hxyJqy10ORMQj9tTwpr5S3H5aLlQKtUKd+si4
# DATA N99Dqtt2d/Xj5u67/DpTEXdGhRj8t5Hu9vbUE1avt3t3tDaXAJDTI1YWP/UeGSWf7d17pt8gPRldUXbuM9Wd0X+g19lzjDGOju3s
# DATA fpbLybt8CFjbipyhu3OpGu3dowTx8UsYozxvR/Pjc3BIQklOfirMHwXNvZKC4O2yOZefhn50S533Q0eR1co9GnVZQlZOGVN9FAbe
# DATA Izl0jCSMqYNlzJ1J2JQtXiD3/kK9fVcs/+Vlc0pKpsn+/iCXkkJM7Ry1SJLEgf4U3z82RaCAiske10pt+6cd6DwiubuF/dxPb9Mk
# DATA gip2QkNWRBkz6hxJofFr6G3l1/1m+dVqtXx3v7RP98JY/AluuM9G/Q5OLRRUgLINHZd39d3Rs3EygmBbOHgUDsdPkvyzZX/x2dul
# DATA ch0RooSMqIh29hGY/iJ3Q0kvHvHKJu5kD9SOfErGO8tCbFAxSQE+lMxkwUTAHXfw4bbPzMak5zW5SDnx+pfvN+9yXdyzJjIo6UK1
# DATA jBU4AUDCjZJwXftczUlYGV8jGHV1+Cyr+3dV1fhctwGeAk+x3YiL8P6DvcN4RBOrEp8q53r5bPqLX6iLh1H7aTy1f5Le4sHutE/j
# DATA tPfmZMK1W46kW+M00sdZJPXgF7/AfPD+A4pQeBjGNPvj7EM/PcQ4uaQyb9mKkrHViKR/lIZy93Oe7dt5ImUkcc6bF4vH10X0SBR4
# DATA IH0op7jbkRfRNE23Tep3zFR2SVfH5+PiAU3rcp0eisw8JkPerhVLClSVwpIgscZPj5igrOc4a1+XVi/BiE/NHKp1WjZOy2aZlk3+
# DATA oLUTtXGiNpuK2qwUIL8ssZs3se7CoyvUJkaRLduihW+uT0DtKlTGxRSgy0/wwdtBcaR3hvFoNo1O07HWz5rOyVwwkstKNXxeElr2
# DATA hihN6Mo6CWt9zJeizcd1oRh/hC6L8zth4QwqHV5A68tKExcnBSD35zPGrCdZOWF+ZLOUl6wlb3gKVOY78xmhPThZVphbs6Tzg/6c
# DATA uvX6d/mbv8vPZzMerGz1rsrm76rk3sUPVrd6V3Xzd1Vz7+IHa1u9q7b5u2oLUuv3gq3eFWz+riD3Ln6wvtW76pu/q557Fz/Y2Opd
# DATA jc3f1VjQf7/XNO/S+iqmDa9UV7enry+AmLoeKgTpopWIrNGG+r6nglbC0RmaykkHJiMkZg/AJvMkfQippUmuy5MQ/IJXLXgBD0cN
# DATA ULSiEQupethBwEELUHhoSGBWxGigWu4/9dC/MszAkv0y3vZMVYqGKcwbtCIYBkGEKVbj9npgG0iZP/9iQg7a6qZO66dObqb0Ys6U
# DATA tgWxXrssKG/uyvZ5XQbC05LfvGBupy1euhTWuRInyxqCfPLQtFThokBmfA1W9gaIoz4nYoEbypt72c5BbVyJ11LPl+XEDuUOTaah
# DATA ogmVJGNo3VcKreGERa7gGCVjCE+TWUX2FfNPee1FxFrHMo3nrV3QYcQ8nXc1FfCAKqhMuZEn9FRI8YDecYCdiEIF2gebjOUn6eXM
# DATA yIEunxZD3z4XYfaxZuScduxVSqZfj6WUq5bOWHLG0jJjKddVOTfzS+9mXmlkXb+muq75VJ1DlpU+ggdgRPfxZqRMY308QdOEDPBc
# DATA I9uf0fyYXc2TSGlgL8h7U3MxCuCWMniipvhch+YcyzmrYVFE3dxH46puxjwiUekafWUMm0mv54UHSdzl1c9REqfsEp9oTW3pDjLw
# DATA eJYwrehW8h7TEO31KDQRUU95nVSOEmPwHUhcUt6/iECOjBY49SyzdkqNfjYVw41l5MD87moiHGJc8t5XOtveMO5MknGfHTAKHxeF
# DATA HXbL43nKAehWo/ta7onP3D0h2xojpQavM+VxNBUzIs2knwcJNrJMQfOVDXjjkKGGVrenAXol7z4yk4KOx2MF3kYQ7JK762FhG1cZ
# DATA vR3KXXaZezgjgb54hNzR6HdJN6fKO6S38cr4muR9EMKuEW7xfmJU53GVzS0qCZjFUsAaO0+lLpV8mgyTySQ5VPreUv15lVwXDVd9
# DATA TzJxhH2dyawDDRjGoIvvKjvEm6VNGO4Gmk5FhYFPUZbXpectludnzxgWeBYAOQOy6HgKEsFaFAtUKcInGKSmPIT1yWSwDUtqk5g0
# DATA sKmXimlIt/dwQh1NwYyDUh2AQxRMAF70NGL4PGoeZeNQConJ02RZ7qMqD0Cip8jMRhiYsaaUjNP5RIo9dRop6A2p57xyhfhIjkou
# DATA zOY9wog2Dza5jbRWr1vUjmMMcyu9yuucyPmFElMKazIv8yvzK8/5Wl9eS79IszKN72Jfw8sl0mgyFpYwC7gRXezbeMHkEZesqaxT
# DATA dDpWJ4yWcrFv5aUT7Pte3TDzL7wzG5zTF//izn4yxCW9rZskk9TmW/7z8Xcnfwsg5ck/Mnfyl0y4/OLkt8f/HUTJ46+Pv1oEXP4z
# DATA EyyBp/zCO/4G/zDM8pvjr0/+1mP05Rcnf09/fi2ESxUwvYixlt9S4F8d/1nTKxmMSbd9A8rlVyf/QL/90SEsb/687bHMtCYJjCQ2
# DATA hbFolMz2+1Nm5IjMtBpeB/EU6hpyithMxGYjbbuQKYVRL2R4qwz4bMGkMnMDBgVmYchnUNfyKx/zjgvqC+OB9wlZjGxEOZJlNofT
# DATA vcBVYyyXFszlAS25XqbW/FFXU0Ee5W9GZTW3PlQ1F8PbRdIsyVhlIQW1hil7TahJjB3JcoPSunCQ5X21tWpAzeOoeBgOnmakJjKr
# DATA wdsB/kclC7ZuJ8RxIxplJ5BnU3idsIsRwkCjRlFERj4W4KleHvHcQFGQcH5+vECyPKXmrTZLljWn6yJanpIIx7N0Y/x5xngNszzr
# DATA 0P5SuGavbFi/nFF9o0F9mzH9CoZ0qZdLcsAM6NfYfi6DcLkkqR7NQ+kTs+dCtUwqyUUsC7zOGSLb4w7GWaSYk7ssyrzxWT08SQQU
# DATA KH1TG+vmHN+Q4zbKofY2gVvmHN2IkkqG0f5kdze2+nmHNMfGGrAoH6RCBfR+nGYmlIz8ZLlhl3ePYhbDEBA0YTzitSVDu4S1E8sL
# DATA lGcYhcYLWfctNKTyrXYjGiOHMZkNh/2IYxF6bJrwBrte5GiXjnbpaJeXSLvcZIjZaEqzkU181eb9Waz7cxv3DnnpkJcOeemQlw55
# DATA 6ZCXDnnpkJcOeemQlw556ZCXDnnpkJcOeemQlw556ZCXDnnpkJcOeemQlw556ZCXDnnpkJcOeemQlzcGeVmp1cKgflbkZTNqtXvP
# DATA EfJyycrztvDLWsWr1ese5ZvnV8sDvxx4fqP8Xq3R9BrNQaVZ8arNOa4l3dtexGEO/VbVq1BGB36xSX+3vFa9WAuKvl+sUPjBz9+v
# DATA +RR2MxjUq0W/3PCaDc+vNIoB3VIrVun1rWIlKFYbc2USRI12d5EPWKVoNz71g3IxKHuVpu+Vp7Vq0ysfNJrv1Kr5MOqdZrdRWQyj
# DATA WfOCWvnTYqXcKDYpUpVa0ae8oBgFiGmx2TiFrGkit8DR85vyuk48wWypw8Vf50h4HS5aX2ruRECFufh2g2atVjsDLY/rr6blSVOw
# DATA aHntehBV/Q1oefVulKPlRY1u0GpntLygV4dtbWh51XatWcloec1GzfejS6flcbUvrjcM2Ls/55umosLZy8+tALRtkGOnSaIXcW4q
# DATA Xxf9f/hDLfzuaWsIy42dVfA3K5anU/hsyJ48uB1kr7YI2cuC2QKypx2QK/PIzmmVoQpjp+qf7TGqsJ3GxoAZxFZsI9Bjt1rgKq9m
# DATA 32X5WrCzao05cUpOGKKdg885+JyDzzn4nIPPOficg885+JyDzzn4nIPPOfjcSwSf47ThNEJR2zyUxtfXDWiMIJIcYrmhpf2pZ+hj
# DATA 6A0Ge/d2Bgt8J5XiXd2RvU7BPPtYpjU/9fBh9/YgX8m45u+WPkniEQXwEf0HPtRdY15+dEsfO8/iUpo+Q75+dOuHCyfSVQC38VmT
# DATA oh6YHQo6VA1+0mwlpxDuDlavOVjtDlS/JAeqt9ULv96D1uyXzFxpiziiQU4Lcz9Jujhb7LGf0ByzZZIEAlmjs33d57OfhzOK/PcF
# DATA a7UvO0h+0arty8/lL9Vv3+CYfOanNfrhkQjUobS17KSqHEZj5klEUUiTYQQhGD5aK1WNT8Ar9xsTWUQ3MH++PDs5XoAMMtmaWWPn
# DATA OSP0TOEBTno9OKb1gWbRPUTgUtX4FfOHz7cREV+oJnIgN8ysk+sRq7mO06zmeWdQOYNqiRpdVqGcYI0TrDmrHbXSXrscIRvu03Uz
# DATA IEtKtCtYA6OfTJP9STjuW6Li16abdgEASxqXf6hkaKzRa0vNYjEGEMgFCharsV8P5sNwzJljjfnLlG8vRLX4Q5b3lr6RaiMUUtDz
# DATA XYJw8Vuw1flFIy96RvnopaMLlw9m0eJ3R+lsEE5FvfxIJe8QCR1TJ97zqL8bDC5DtnjGmkpTzZ2ZsQb4XGu42PcGojwNie+uJyL0
# DATA epyj4e9i38X0x4fRJGUpJqxUMd9eZGGYbVQMYzLgZ2NqkNEFq1E3sk50zoKm4gzBgxUGiBjcFywRPceazKZlEmTeMUkPaa0gb3hk
# DATA zA/pbQyOMgNA2orqZjkoU5TH5MCuP6oJHWXqUzKgyYmjdIW0VAeARa0rZelSQRWIxaW8xxD4jkYeg1dGHSooLT/VU9QDyvuCUchK
# DATA VO+sJU2x8HSktZJ4RjSZtdsQyedyYSYxqkkyYHyxjAOicTSZQcjL05lmdLyUezOSF5jF7lDppm6Genxxph+WQeEmIG4CsjAByVuY
# DATA bgripiD5KcjKicV1a2kqXgczLfrhmGHDIWYYtjh2GindPS0FOScWyagdrQ6p0EeRTGYsncepLQCJsXJwCH7STHAh8xKP0mJn1JSp
# DATA 76JSOIiWKD1uqrbJqR3fe4uXNrN4t4+y2RFzl9uzeNA1WnwqMuxoXHQbq8OjFoBeo7dltZ+BVfikLCxlAekfM3i2ucIqAn1mxXDP
# DATA JouzsnuFhm4rKXkIuHqv2UIAq1R9fk02RqiXW3eYntV+6rWEe9jM8MMaPMZYajbqPrYtE+XInb+dJqjqMMPb/Gn1nZ1BPGxzRPFh
# DATA 9X3UMSfYlEV3vikfs3vvSNruzWHKta0pq/G2qYkRZY2hmStdbAaWZq/OSGeWczjpmukpb36QiarKx3w+zIG5eCe16Q5kZ4FMbGd8
# DATA e817OjTJmI+3yVQoR1bvPYqZ1dSNGCZErbUqXoJhkk4HRwp+iZ9gJRopdl6rEV5XPJrKEBiJHCZ2Sab9ROmJhgI91+KxDBQfGalZ
# DATA ark8LdbubSWF6cEyU9ahOqh1tRlY3yIDP6Q58YB99/GkQ9PFLAsxR6WOASguu6NTsxx4Sqhb+ERt0aGe7AGvErBtzHsrYbYPkzYe
# DATA od4vkjpNRfE0lUUzRQHjsriI7LJayZb51VqbX6bJSYb9CJKf1C72I5NV8CbwPfk8MgguyciS9yGNmQWPVfJiMsKOlP9JQcSoOxdK
# DATA nOxWEXeY5szTsMEYt6h7EVllOp4tM6qxNqNULybZ9A78OGLOxyOrVvGrqUIcUixTdsSEk4FaPdW+GTgRsA0uhFatrHTxNBs/w/u3
# DATA f5T5CyMsAWJPvpBzARzjPo/bISR1GV3BN11rmwy2aJPvAUSHPo3aXZESXRTIlalt9mVqbkKtUxlprbxFYXqExT1NhKNHyOYX6WHO
# DATA T7FFUmC8rBn5dVYwv7J5DXsvoSKmMXIQHbGbIKtjA/ols3CUd1ccfjS7pSbInrjMWEOGUA/PDiu9iKoWRcXagjowTuQkqo6StSIu
# DATA KNAIJ3Fnab7lB2LZW2cPxOaKZMO9DxK9C04rT7MJpnanwSmiSlJRonV+l05jiL0oDoiMJTaOpkDz2iix/0tAYt7xH46/9BjrBfrX
# DATA n0/+y/GXx38+/noRI/b/HH91/E3x+E8AgJ38CgCyfwMu7OSXdP1fj7+lv39Hf393/Pvj77yTX0voCPprQMe+PP7TyW+Ovzn5Nf37
# DATA W7wJLDJ6M4XxJYXwpQaT/fn4S0cTew4o0CNZ+cE+no5Sqc8o0OMoGTO/kQHrPLRT2xMDsZtA+Zy9jRhoLJe0EsPlu9BHZ8Lq/Abq
# DATA QWKRkGfn8Vqq2Nswl5jdPjpyODHbh6I6gqumieUL5HIxYvHIWsN9U9dS/csiS2w0xSFA08fiq4x00eQieWLhVBAF/TCl4RQWLFm6
# DATA Sa/ncGKbltqFM8UehIMOVh0jWQA7ygDV4ZB32vMSyIDXSbwephIec+FY7s+scoCkOxxGPPnFWMLriPHPI6ZveN04mi7BiJ1a6VZb
# DATA J7m2dH0MsVNT4DhibnS/iNFd88S2HtRfikWRqxrQL3g833gxZKvR/IoGc6mRdh5k262uv+lcBkrMTqs4htUOjn5Cz2HxIZ9QpMDE
# DATA UhcWFonWJP1dMNgH41SoSpy0aZg+VXtVEIF4hJNjOMansmQzlBgARjJUH4DXpWBN3YzsJNVGhvWOtgkAn0qw0Q42Ada2YjIQltgF
# DATA M+guxNNl9oCyBhh8BDsAq1fpUwrMxCOGc5xrE9WvAXZpYw/ZbDqJpcySUSeajFLHEXMcMccRu2SO2EYjzYYnMDY0jq/MyD+b7/EC
# DATA THxHE3M0MUcTczQxRxNzNDFHE3M0MUcTczQxRxNzNDFHE3M0MUcTczQxRxNzNDFHE3M0MUcTczQxRxNzNDFHE3M0MUcTczSxm0MT
# DATA 6wSVRdLVpjSxXq8WNZ8jmpi97LwtRswPql611fi0WC0XfcqfRrXoB/VBsQaslv+p71eLgefXKp5frniNSrHh4S7c4TeBActnXbfX
# DATA ajV6C4QxAL5q5ZZXoXfUGl6tVWzRhYrXrCPIwAuA8fJ8hN3C66qtfLBBvdlt9paAuaplC8xVaQUGzOWX8/WhXWvUoiUBBDUrgKpF
# DATA 9mouVonaMjJYpbHt81a+VKsNr0r5UAm8ZpH+8v1hpeZTHnnI3DJn8eqE2KVId9aCoB80mnOkM/PAAumsfgZOGbcMwynjRmZxyqge
# DATA NRrhBpyysFfNccp6lW6jU7c4Za16r5FxyrrNTq1dyzhllWa9Wm9cOqdsHE1PpZRhfNH3bYD5shxlVXaTlZq8PIYhbXeRBGZC1piz
# DATA 3Ey3FnzfC+hPJWCnYw7NJTkqIagIb+ZUU6kyjrWKme7Ovb1SY18gu/HmbBvxPK1BeOl0FXLxWzOE527TLjCH7HLILofscsguh+xy
# DATA yC6H7HLILofscsguh+xyyK6XDNmlLA6Lw9UNj9K998Npv9QbJDSxgdn30S0cxqLU/wAmzR11jc9H4aJ8pWkWDFVqNWx9fnTr/pgm
# DATA eM/goowGR5QbtxH0bcqV3kzkwvh4WM/SuVJnrXgVCaQsILX0Ya5QHc6CBhmClGM3IR/SxgEVcwZL9P4cZcsdO9722LE7bvyiHjc+
# DATA C17rBhxDZved9netp2yJgJWJ99Kjykv4Wjfl8PJzdYbvMoBb+ePWF0zamqsMZ0VsWY7U7BC5yukMCwJ5RhGQV6ornF396r23eILP
# DATA unJah46rD4RCR0pvTg7CmupzGNIT7eQQp52j/dkA8n1adm4IOdGkBzX87mzCFTScDLX0vToTz+/WEbhPtnVMxi9vm9VR0JQwyp4e
# DATA FknbrMU5hZ/I480pYplgqXXAaYOeHbcFnKhsR3hxl2yy2aRthCdfkqOeVhjOrnJ21RqxNrtyOV0Xp+uyrUG1Brd1OXovfzNKDtH9
# DATA i+JAO9wXjTVIbqiBzb96ObELoGvxCoTaAaKv5bTheaJPV388gt5CpGRYjFvM23m6vztHAhrxOlAG2lFBmG5Kf8/hkCjR1CVDT2YY
# DATA s7xtuYQ+m3oW2ZIjxhH2cmY/rpCzFz8EgD62YMsYW1xpsN85Nb76+axf1RcyCFezvCzOdoyxXceO8poIs6eEKU1wV2c6NsioU+Kq
# DATA HjVR1d9zuLC18fTXxHKOoKTWl9BaldNF1Mi5qluUJFSqe6/JXlMVT7XGaGv5Zpekd4kPJAU0/ipm6x0J4nwUKIvZZLVvW/hI6dMr
# DATA xEuIZm/0Ad+E68luwNygWSslehaLigsPd+hxtAvq0xn1QtAqT2f7+xF7oAGM4JUJ1UEkE2AsAFViVWmMwhzoCICKgaZxCQONfeOq
# DATA 3UFAhUz5GfvjqWigBwOF4HDfMGKhQAXjNJWRvBv3WDplKvpDrOzsqa28kYmPyNFDmoijsUSdKJMkYllleBoRGS8cU53DALcp2+kF
# DATA MXZzI5gzd525u9LcXTBtnMXrLN7VJuwNUTh8wOp70CzuYZCJRyxjtpzvpPmymRTgJBrGjOgorFLde0uYggvDDQub7c/iLnCG2cBI
# DATA oVF77c4AIOThbd4EzkMTFgQOzX00rhumqfY98VD/Y+YEYDybJDR0hFM95rIdPqQGPoMJpeyAcH8SaXzl4pCp9A8ppC4N1SY5cFUt
# DATA DJwsDQhxGfYcRawJ54VTVGiK8F2b2q7JkNEz3h6Fd8SAGlCur5gRiMRbcsD7mxSDU/Nzx5rhhY2cAgp5Fk06MfY75iCokuFcMCza
# DATA ZwkVKi9ZyXsbnC3uRtmbxtCuPmwuvosBJiBWwl33XjTlfpaTAdMmnM7523BwzUTW48MNYJ+sS+N9LUdp+nudyA8xa9PsHdX3Q2Wy
# DATA IJp7GkyER7D+SAU9SAtMx0gNtVMbXWImfYDA0FMewQRTGy15ZJnwkNSGpR11404oJajwmcjKhZpuYc6iZzTmDY7WpfIDPlJszC/G
# DATA l+h03uednuqQyGxSgCeZFcaHuvh5+qhIOTHgJ8p8HUGJT4l/Wow0TlJeqbLkPY6ip0wJgVuWeR7IS75VVQutWJnjy7D/VLghUFuE
# DATA g1g7isOUJ7Xh/ihJ43SBzMGG2Gk6308S6pg4P7MuiFvN1qRo9mnrMehCONGWm1s1Bri32Yl9CWTo91F99T4Yaq4hqq7ov+tpyiVQ
# DATA oh/knOVos1TeQpe9BFL0e/GUZ2UT6rYgBClQSMWs4Z5TBCYvARb9cCDvRAfJqc0aF0+zupcAir5PHZBu8eilukZfl4sU3qJJ94LZ
# DATA yS/6/M3i4tBT09TG4vxXQHCOvz3+8uRXx9+e/OPxV97JF0DU0Nev6PLXJ79dJOP8M6Nu/oWhNvm7j//IlByPfvrl8e+Ovzr5BxXK
# DATA /wwuDl377uRv8QS96rf0y5/phX/0Tv4uR9qxYDoOjfMckIUZzGa0a4WRBc8vkB4F2YYqXOAed1uHgHIfKotqP2LF4KdwOAtOeKpZ
# DATA iQwZ5UEUDMH9wXoCzntR2OO3OPxNbo7J7f2q6TdWYVwe+kaSlnWLXHd6PA+bvxUjh7mRp3qT/tG0P7xI3A1vsqVpTx81vsszAiD3
# DATA eCsmbnfYm1NL7MJ5N5jkJm3MMbmeaY81doqo6TD3L4NwMlRLU9nkM07FFb2wh1r009m2lbkElRb1YpjWkekCB/cC/mZ9/VttfGTt
# DATA 6LqwN+tj7og3btDeYtDWYJvtxuqXwxd8NeP0RQ7TG43Smw/Slz9GS/UziTYD8tW1hcsg1Zj0CCE5nU+I3n+RbWJge6KfDDUMxioT
# DATA menSgIbBLuxyQpmCbogUqWIsd5LZRNgU2fiqEy5H2eklyCsOfjNujZri58bg0DjX9ehtxu2UbuzOBpHeEslLWPAqeuk46sRRWjDx
# DATA z9jFytE6iMX1GlFnG/ai6VHOFajSwThdxkQzCrgjiconyAFqHKDGAWouHlBz+sCx0ZxjE/v1auzvs5jf57W+HYzGwWgcjMbBaByM
# DATA xsFoHIzGwWgcjMbBaByMxsFoHIzGwWgcjMbBaByMxsFoHIzGwWgcjMbBaByMxsFoHIzGwWgcjMbBaG4OjKZai6rds8Jo/F7wXMFo
# DATA zHLztiSaaqXpVWvlPuNnKjXPr1XfqQaVfHZ0es1ysMg/qVECqrXGT/xKdZ5/Ugs6teYy/gmXUj6YaqvlVWqV/+i3Kl6lUqY/Da/l
# DATA f+oHTa/p+Y2K5wc+vavqVVrVTyt+vehXqQxBzKkV/TrdUqRvdFONbvLpgdp/rLTo0YpXpRCqzU99eJFrXo3uqdZz6apFzVa9vAiI
# DATA kQgVyYQv+n5z6NcoX/Ciehl4nrm0dlrdVthZllaFnqFSjMn8UOyaWjnI2DW1VtmqwDX5crSkNnc7Ub3TOwM7hiuyYcdwm7DYMbVK
# DATA Iwyqp7Jj2r1ur55jx1B8mp22xY6p1lsckLBjqJNohZHFjgmCdrV26eyYAbWCU+ExcBp9nt1qKC8Wx0WlbtGxx869Cv3b/L5tbjfY
# DATA fMiCPB1JY/NmeLOd7C1eFgvjuiotWT8lC8vDUqVXlz+50Dxl0RigDI+ipvfPkWukiOdSTGHCMvIC+WNco5LsJowr25/jW2s8KogG
# DATA ZZhPf9S/2sJk65UHxJW0mg3KMp91+Tn20oxYGZCD2jiojYPaOKiNg9o4qI2D2jiojYPaOKiNg9o4qM1LBrXRBqGW9rm1+/q60Yzh
# DATA N7rX51MX6rEC+sClXaunUmZVqr17se699tgk3r2Ldv7RrQeZmhcOq1hyLiPKYaXpgulrnlljTj64c8Pu3LB18sWdHnanh087PbxS
# DATA a/JSThW/gZoLpbkscHOy+Fr1Jy5ALx1ac3jzYRQ95ROO0mbPqDWXjS0XpzYXRQOlyt2WVRLKEK0+qBzdlyA7p88bK3DbmEq1O4H2
# DATA nEdzpGhwdAmac++OcKh5Kj1sqpSyYS/3MoHqSxCfe8KuL5VGMkFUb051gsaOItSvu5egO/dIjhLDB0imnEqygQtcSrmy9twHOGsd
# DATA GgE6tDwZ4WCykHmJvVCzSXTB6nPKA2Ok4zNNxpwyQHa4VSfEnJqlDEMXMM31IJZEfSYKLxLwkFCdO6zPvVEpU9fsTo50RmeohnBw
# DATA CG7hMGIJedyChSoyNAaDkvde3DPNoQDcw2CxLSoV1RGiMvH69OMkwoLV4Eie5O7lMEwlOpoopNRquQ6KyjsaG7y5ol1NkwossR+o
# DATA AKh1UDSlvvThG5yoE/HQyaRHezSkrJIM0Lmij/tTNznCyXfeZkDjCUsB0Eg9L/EzN1I9inAcUJ3ilkmr3CHjzumy8c/5yWOHnHT2
# DATA e2a/O4v9hbPYt0VKXqMOEC/mm4Xo9RzJt2KWP1dwFIiejzzey7sGInnF8kE3Xk7jMviQmcjRRcMhbTmos5IhrU0Ketr0CMeqTHWQ
# DATA iR8LpyjhqcpcQWJXg5Si2t0IYuMbE3kYNABsodPQxvveYDaMR8mMpojGJhpRJU8gYjOOBgNIu2MM7SvFdbK/RiXvR22R2yfDBJuu
# DATA oaXUJ5NUYQ6YZ6PfbkfjbRhofBcnRsfiA9hFFATFjiov1RrL7GKTj8+PRLwN4SiFlnqYsoS6tBCt8TyEhPVk3fvZDe3l3v22tKCU
# DATA zMuUl6JL3vtJOtX2n4gLMftHx/ouMkjaF9hLUL6h/hq2AYTtqRuhqs6yIfMxedFFYqyewdlqzlazRwbnbH15na2rmZPXKeH4Pi9W
# DATA 6vqsBNj46LUFpYS0HsMRDqDdJu0nc94U2I3AgEl2omnHYcl7mIkB4hSOqLQZtA+XITsNQks/kH2a7DvoxR0vpel+x3hW2ryVLNMM
# DATA FM3FDTUgOcXi+Mgav6z1ISajcDLRPCE+XIL3wOuzxEhUZxwXaZdqnRuVlD8pP5nyZOkfMyCiucI5DuxIxOHI08r9lAwGVgqWEiDN
# DATA 4jlXE/n8mmwJUC+37jAdpf3Uawl3mJn7DqvPGDEHA700GsMfmihrbv52shu4VSWHq+/ZZ7OHkVn8afWdbbbTWCN7IlaKvvOOpCrL
# DATA BxmPtbdQVqBtPx+GhjWuwrU2o+X5DCdd44TnBX9xx6sctHJgDiTFO4NN65eldK5CkxnnxH2TgPkYS16O2WB7ABHHeAIhU9T7zGyF
# DATA vVZUmpwFkRgtYmamNUhpGBsm3Yj9+FPYszD8tAUnKCXbmQgHpJHqjFhoSBvZU+/nNOCWbP/qhr5Uz2yTY0sjnxSTNVrCDIBXLHdz
# DATA I6JnLKfrvC27VfFklW/LEnq8uoR0NZZCejxmH2y+hKgZc0ciHndgX6CV2Sf7R9ygoSd1XVn9FjvQrIHgeVkFEanVBOqjmHKgdLGD
# DATA UVkp5y8bOwU3v2AeblowD8PJgEVlw8FQF8zjpMcw1hGNaqyZeohJHo2g+/m5Wcm7f5DEmBlT3hu3fsF2fXOpjKl/weSsq2aJmB6e
# DATA uzzsiF9ZeWR975bl8dery0P34lIef00Gy0JHNut0ZgNWk8UioDpJqBqHnqwqlh71UrySgPPYNGSUvHeodR0VqAjJDEnigagcD7kX
# DATA S4ZDkX8m42IoLDH6KUYOmvXi8xdUlqKbX0yPNi2mR7N2e74/e4NFrFVvFo0+SY6yHkyLcZW8D2Oa7nZn1NHvy1KUkU/Wq0KZhQem
# DATA NuVVJ5wJHe/cZWFH++Z3Ym9t2om9EU+6vGNgBAcQNY6R1Xj6onjdnw3jbhELhSwxrsqDR52UDXtIC01hmX8Yai51ts5v8/ZQwqa3
# DATA o5DIeFLbJqCFDPfQuctpMUFnKq28/SfbGG37z1yRvL/3QaI3HGoNbjH5xeLmpX+GWoY0Y0F26FJWC6eXw0R7rj1eGQst7SdRDoX2
# DATA fxz/y8mvj3938huwyoAxo8+/PP7q+F+Pv6W/f8d4tD96DDv7+vhPJ79ZBKP9V8aofXn8J3r29x79xQEef12gEI//QN8YfUb/++74
# DATA K/MSm6RGN/35+Ct8Uhy1fwUVDe+X9353/G8n/+ioaM8BlNtsc+Atr8n0UGNXDZkb4sVCXi3wzIi3WUUw8TQLANBQuBNYRoY6AIEz
# DATA oAMdg26giK5UjydT3jOG53qyhGWcAvB0rCWnQVkeTUHsfIdPs3193EVcNT1tvkAuD6FGo0U4SPYzxBfvMOSXz3O47/TirJt+K55a
# DATA +I6LY6jBlFbnNlBDExnBORscPu300rpwftr7ggH32mRcYEcXzfv7NO6Y6WVBG1lpgsNQyEgYskgmuju1pxXzG0UafwaVlCjrnFjn
# DATA q0A2lSxHTiL2LDJhVh8TGFIRCV4Dg9V0ga22vl6uNmLmWtl1AdbWR98B1tz4f8Hjv4awnWHYfymW965myL/wEX+jAX+L8f7yh3up
# DATA iPmkm1H+ZjWfy+C25RPOgyRniIGOmVS3jxBSQc4wTmbyKonrVIBO6TDEwpdZevOkX2pHKVxa0QRLk5xoGqizYwsqet24Z9hulOwj
# DATA T5FMNmS2TZS5xttqcGSFDAr2S0SdpxibFJqM65hwr/jUMO8EEtpcnPIeqnQqNC5emo3SqZgKyJfMcrirKGagZ01nFMIwHM16+Dyx
# DATA jQTleYWfgG2ayVExGTlkm0O2OWTbJSLbNhhdNprobGISX6Fdfxaz/rxWvQO3OXCbA7c5cJsDtzlwmwO3OXCbA7c5cJsDtzlwmwO3
# DATA OXCbA7c5cJsDtzlwmwO3OXCbA7c5cJsDtzlwmwO3OXCbA7c5cNuNAbf5QbVTLZ8V3Bb06lHvOQK35dect6W3ka3qVWvNT+tBsVr3
# DATA mtWiX60M6J9KxWsGnl+mX6qeX6FP9WKlOqi3vKDutcpepfFptUZXvWrg1Srv+H7r02KzWG14Fb8YzGVp1OpVuu056JnfqNWrtWXQ
# DATA s9ZiyVXKXq0c9ING5aBaf4e+5l9gwspT2CqUgko98Bp+0W8Oi7WGV2t6jXLRb9CXmlere/Umfdk4Yn51IWaBD0hc49NilQq1iLyo
# DATA v08BILaDKl3I0eJ4J2f+ZVGvUV+BuVMVuBNP+ITdM6n0lQz95jcYJMeqBvV8CzDBUgAwbDx5uoys9eThZjNf7Xs9/q77X5ZDZfHX
# DATA apPqDYWxJTaOm5HGxkmLtLBxUdCsBUEeG0c31Sr1HDZuDiQn2LhWt5Vh42qdehA0Mmxct9Np9zJsXKtbbZWjS8fGof2djo2raqNA
# DATA TAL9zAp+HJI5518Mvu/V6E+V/tSD79tBzPHi3h3SVGJawFZgxNf7gBU76Ksdc3uaFJTLd+edeeLuKTQPDgu8SrZiRUxFA/Cq8Web
# DATA LhWUalZeeNVJPhhP76fIGSRmvoRd1drFp72ceaadyqQK/fEDbfKzryiekoXVyYHstA+b+uXKAn6uvJovZ3K/YOfAGlPklASyleA4
# DATA co4j5zhyjiPnOHKOI+c4co4j5zhyjiPnOHKOI/eSceSUxZHvAOIRhb8He++jW9LmKOG35TsUYTgb2MT86NaTcAIVWn7Ek5vRvG7z
# DATA BaoWb2Ez3Y6/e5tyozMsfUT/je5bp8Tf/HH+GB4//H447Zd4hr7D4fzALwUIITvet+TQeKZ8Cyku0+1r1Fx2bMUdonaHqDc5RG0f
# DATA bXJnqd1Z6jV6ydd7xlqOBhf0Wd8lJ60fmXOBUkcKeWU1c6hXDqwqQRY+Sww7+lDpMMtJ3ohV9rPDk+PwCJNpOTwJrZWRdXJyYw3k
# DATA t0T1uC2MqC4IVHh1aDp0dARO93gT3eNOmM5CJZuGT6vvRJdKWYtbP5SPq++lDrabJJzRP5KPz4MCcpYXW4ogPlgtgqhzVUQQySib
# DATA HHWhQxSODsI0U0DEyUlqXlAQ7yTsNpmNxzj3jI0GOIzmTUQWMgWeQw6zsxeMmlpU8qhVxzg6PKejw+Nhd3JU8KIwPeKGcn7dw7k0
# DATA XJlEpVX/Lk4x1NRkpVMN22EygxmZlU1nlvap5kYskosz6HKEOhS5ajZzMiMCViXsEsEwoKD64N6hi8iUqZWeAx8Pn6F+wF/a1syT
# DATA c6lTZwl4Dgrmw40L5hFV9SLcKkfQALeUQ/lgc4FKZBxx6+FmoxsIg2RQcNQfoeFo3VCcI4RiFRTDozHbhshwS01DBAewtiXjWzzo
# DATA JzOWHj2/vmsuKVdWSmfu3N7btHN7P8bOGWh4zCaWMjJNUGjOh12B02Ssm04vngwhTjobe6pgkglLsPGvol5ySImaJG3p7iYRvrJu
# DATA 2GzUJ6MK6ga2jMd5iiQX8ysrEWuQ3LJInqwuEjPcSpk8mYTxQPRSQjJrTKHQ9ymME9hvieRwl6Y9MPJQNQ0NcxKq5qA0qwET1koz
# DATA mZJEJvYmIiyDI1F7O3fB5KN/89vK403byocyJ6UJajymKmwKBrUbljNN3WWLEAxrHsZ5OgpVj3HK4z2m+eDRYmOuQmalohmuRMKn
# DATA LGqN0oXn9NxFMRfjl1fr+EWQE9GPO++W825t4t2yq5jzbjnv1sZerJVOsMvxbrHwlgHghd5+kogonvZt3Vj92nW+Lxxp8GwP2IJT
# DATA S+im2DCi9iHrazlvk1qeYTTTCPvveaKqFkp3OsNd5fbSDVMmpShFCdU8b7qy7Ipx/VR4d+0EPTd6sWHMBlKFt1UPQ97yqjfyRmPe
# DATA el3yVzvIeAUJtTxR5To2qmV5P5m60cRMP7jgmvIVoRd2T/dVz/c6w9V+LL8UsAOBAoujCd1dCnL3L/iylIVlHIWy6YaCeFPLF871
# DATA spaZhPKjKPDhIp0q2X1lmy7ZJWnisZhnYxoPp7Ih/Y4EcU4DSIwUDEZWe7PVLJ9MxP0qxFj0Awsq0QPWaxxpL21BZgxsw7FXJNwP
# DATA Y9l1hS3xgpGi2UPJM5C7rJ6WPC60Ag9+FpCFxSuzIKFXmWrrGK+DNTWOR4KxQphkERsJQiwosoIaDo1B0rF9JM1ThPlCKFDaq4jp
# DATA bB/8Wt4pkK1hqmnrSEtQsl5lJjs5Ywv1yDPbBfSeuDHbMBovi6x+4Q3PbKhxpqczPTcxPZ2t+eLamiutwxuoVs0nOszpgkUzbGCZ
# DATA oW/D7ORYgUI+iWSZMNVWaPYQyy5x53vz1K1vvuQr/y3ndO69Rj3ofMPSxwIRrjnC1ZQTftaZRbkQDvjbvAj3/HE9aaadBJMFedfR
# DATA qCPmt9G/uvejhdN+vIOPCnFB3Nx6ir9wWjYQFs+OrWh7bA4Ofhge8fQFes7GMHvAS3YyORqZRUH4E/cppPGRLC/K3Ak0wnF4wHOX
# DATA kveIl7Om2oJS9yj7DLUSLmNxxrHBM7/WFWI9nKw0TevYqBLMV6Y3n40HCDWNn2HruixDSvW+crjHlRtPGaaMKtRBNNifUXdhw8r+
# DATA +eTXJ79iLBkIYl/z5z8BXcbYsN+DKIZfTn69SCn7X82Pvzz+5vhroMj+jS/8/uTXx3/CpYJ3/IfjLxlF9it8xw38upO/pz8Akf2O
# DATA XgeQ2df085eMMvuGAvgWv518QcF8A1jZyRcehfElXfh7XAQazbHLngvrEGnjqRf8ISxXrmvvqyCShpOnWOULR1EBbg+alU547jgO
# DATA ZfqDQYZmqDgqzWtI0MvwZiMOjLXJZ/GA2ajUokPezUkTy3AqkNQIW/WpM1tLLROYdCQDpYOW2bai1WFcNbpsrlQuj1zWjeUcZmru
# DATA /KG6whV1gV6Gcc/cSZVOauLkguFlPM+PU96AgObAO8N0VB3BbLNSu3CKme5sejE/Fw7EqZR2+lF3JttEBsKOh+QHg5y5F/NY7dXz
# DATA g+IwHsHWDgdUubGP5K729DI6Q6ywSUQBC0ghHqELFjNQWUbSJgcG37xp1Vxt4uSb2nXhy9ZG3tHLnAVwYRaA5pZtP/C/FA6iqxz0
# DATA L3rM32jI33LEv/QBX+pjLvE2vexGNJ/L4JblUuxFMkdPxSPFFG4v6eX37XE2TPsUy31eN0Gji7FP01hGjDgahmNOuLwWfZScG6Da
# DATA CeoSllo0Mkn2a/KIK/XeM+Js6YbYMs45VSk8yo4ZXicDPoAg4i471IYBFUGKWHpdHPjBy5+OkkM5HdFVm0uBjRpHXNT9ZDYB+4sZ
# DATA VHE7HiCrYN0xaIXGI8ZNwVgQDQTGc5kzBArkNEqWw6ccx8xxzBzH7BI5ZhuONBtNeTawj6/OxD+LhX9OA9+BzBzIzIHMHMjMgcwc
# DATA yMyBzBzIzIHMHMjMgcwcyMyBzBzIzIHMHMjMgcwcyMyBzBzIzIHMHMjMgcwcyMyBzBzIzIHMHMjsxoDMKs1a0KicFWTW64W98nME
# DATA MsutOG/LMatTnpRr/Xq9eVBt1d6pzyPIKlG901vMybJPWVnrB80Gf64CMqY+1yhj+XOz6fmUw9Vaeeg3y0X6V3329ec5qBflfLdX
# DATA WQb1qjQXolAJKArlyqd+o+z5PhBsXsUvT324jZun4cMaQdjoLH1TUF/AofmNAFwyr1optmqeX68BguYHlHF+lclvtdYpr+tU6+3l
# DATA tDILolbEdCCEQL/UaK+1BGRGcclAZhQpAzITHFvWAmrVXqOycf7Wl7yqUm5kr6r6/iW+qipENnlVpd64xFcFFTtVzfIlvqrOKDqd
# DATA quoFZ+BWUDnu0jRUTnpHCypXq9SrzW4eKjePkFsKlYv8qNENMqhc0K1HzaqBynXqnahjQeWq9N5m/dKhcrK7sCjLDHqYq/IMwtOr
# DATA U8Z2aYr5Zz8zD4V7O6LOPA4Li/S32jL6G/yfjYPDQl38nyrkYbgZ5K3UWOfW1NOzLND5BRLbvNfls+DZVCWTC4fFLVa4vv6q3aQO
# DATA rJt3em1nh3nsrsVS1WownJVVa+y5hTjnp0WXaB06xpxjzDnGnGPMOcacY8w5xpxjzDnGnGPMOcacY8y9ZIw51IV4SjP8SQgtdqpg
# DATA dw12bu/eZ2ZOMk73uJ5IL8Xnl3H1Y6vlS8Pfu2eafdzb+Qt+VDXc3c8Ul04rF0EMVc58MeJozF21GJd3P5dXd2ey9rxnB/QDwd3h
# DATA UobAYy6dLOnY9xb93R/4wW0/QHR0aPckgPaM5osoVBMzlptlBdpRFHVT8O70M4DkiQxBarSXetGhdCBjOZUnYl90iU8w5pKDjMYp
# DATA xj1t1k/wYskqWXza4QndbkkWH3Z2wsJBIaZCCG8rQ/tg9wc7MTWN8uv18qv+bqGMTV/c6rH+tDfcu7czvLfn12rl1z+69QFVST5i
# DATA yaEig5Thw/nUGyQ0Zx3eqZd3v1+p7dIMrMt6VjuVwke3yribH9PPDL9PNy7edDerOZLlqAE7KcdaVR04j/Y4fjtIPaMG//2Lf0LG
# DATA pndx5fbessLciV/LF+LrfvBqWecmh3r3893SJ0k8omcZXCiRVh9vL3llLx7FaV+JovqBLkyclhWHiwAQfzyCyoTgAPA8Qw935ipM
# DATA UdeKXbtaUOPhemSyZZcieZcLnEqiqGcV9Pzr60xGbnloPFk4n2EcJGNIHTrWyhla3EKHrNmKutKZeRcFrs9Dl6bP0M9YcZSwH+sw
# DATA 9UM04CIsg2nUB9GcUoRTilivFGEdU3R6EU4vYmu9iJU6pZeiI/FwNs0aAO/a0pqeMrIbUYmbKGN0FTr2YqyIjPtErJg55XpcynTr
# DATA 9f2m8zIXjNB7ufWqWjBXwvUr9OjVgMuK9FOcLGcekhH23lEj72lK+iYYE6XsSqakXysvk9Kv2lL6jUrZ1tL3g9VS+pZBg+hzxGli
# DATA QrMqrlZ5Of3czVa+2UEsqOVzzO5Vy9r+WK2rX+N41oLT76xzmPUlYS5o7+sDjJRuPoh4TxnFwgxCy6Fb5ReVMxkTCpMGTlO+3LTj
# DATA Yz4TcuX0fjae8VAoE5B71uW5ArmY1z7CuMkt3n5rdvVyXioHHz0aaCfUTeTenP8pw3tm5bKSjiA9mcIEPL9IhPfg3xOpG2WsaEve
# DATA Vs4wGjNdmtBZdn+uk2czCMIfuVuUAC9VYdaegeQM62kw3IDFHDSDYJUGTV50xqaCLfK/lnPCJANz8weMhHqFgn1begiyIWCn8g2e
# DATA f3GLvIXh5iVuXnLKvCRnf7qpiZuanD7juFaJO4zxqOA6EsicQaZy95aZiAjwgDWfTFuj0gtTFrmC4BRrjhkRqoIopw1DcVwaITQt
# DATA 1jA/uZhDL2CbjY39Fh6tbYAJX/NDEZ6LhDALVynaNyWGKnRqpjTM6KLsST+dIZr7/NssPaIxd8RML0qgdBYFBSGS6ZEeaBlIz91F
# DATA +lQHOu4n02R/Eo55qB5HMKSVvG88YekxSWJ+2JuGjFV+P5mIsq4a6+bhpoJItiw/Sa2YIxYOjTsy9G2HCoOMbYKqYxPfPVanDoEi
# DATA hz7cfeGnCVaiH9p4UXjIQRhgqTX49tbFPu6yVbc28vPGo6TAIAUEIpwagjBU/KcG9NxhQTiFv9CaxJmynrBs89p7qlja6LKFT2D1
# DATA 2qHU3zVpuo8d9qME5Nb5ZImZkOfGLqgqmopMZuFDuPfVm5GvZLb1QfBVyAbJAv4BwF5EHmvJHZZtg1FTQCUaSVLAvIP3NpmlKj9U
# DATA wDHlw/2DJO6yJDWrtAGgIFlKA1TCxNghpNbGfNKNd6csn9JzrP9GaCLKAS6TMh1nLKjnhKuTnszCoEM3HCZdadwoPL5sysrTh+eS
# DATA Xg8+dV12WsNayrDgjWdtslCs51h/jhth2IUF5E24DktlpbGL4cX8Sg8kdhp0yNJOqU2uS+JjoMEV3GuKQcRKIghl8kLqGWJoe1F3
# DATA R2kd0/O92WBwpHgrKqbsxkm5okq6hzlSISsLSp9w2E+UOiJ1kNgJSkU86aMdSoGhj59H1Iph+uLZ044W5mzpjdWgnen8QpvO27LC
# DATA rlkd2t7zvx4W9gQjgYZdslEl9X09LezmqEk/F5KqpxEksn3/muV1kVCxvEL2RTPF5hXHlyLFlPuN1bxRqLwLjYwgqRGpmDXJwHaH
# DATA RmPdid37gLVLhCtGUxXWJ5ZJE72Pfsc9b8WZ5YzeA5LZI9jlQiOjepPdKzMT2LSyOz2BhRdDiuxI3XQnGaxqnmIvw85F9eWpRbjM
# DATA wbgWEwJXrCE5L+iPwwJjGeLxBDU6jUwzEwXn0ExXZZsNGfZD3EV2bs7bSjY3RIttLXS2tHkKKTk1Y1FybeAurLMt2HovmpWXYc0O
# DATA o7YSv7apZv/L8VfH/1I8+dvj75gy9vXxt8e/Z7oYfTr5zydfHH9pE8ZOfo0ri4Cz/xOXj39HD3/FiLKvPPryJV38mi5/CzLZ8e88
# DATA vucPzDj7B7nv5LcKZPYlSGr0gl/Tv79VIDOOz5eI08nfgYHGvLPfH39HP9D9f3Rss+fFlpVGjoanxdd5ycqQN7EORHM4URfnyVtC
# DATA wU3R6hFHauU/hsoiM+TFe5QcsJcnnGReJYuEiOaxFmX2znw0HM7MtmmzjuKqaWZLCubyiGbiU0kXXq6uz98uOwjM3Y+ilEagjgzY
# DATA XEgXjDYT95Lo+cO1Igt/TC1wYLONCu/CuWb3PUvvPJsZmBrAi8YQ0pkNmMLRPsLfOE2h3HOgnkgExc558PDHdL9omhc0p0LvdzEQ
# DATA E7Z/DgAv9ujiYIFntmHNXG3jLDa766KbbZgUxzlz1sBZrQGNNTubEfBSOLWu0AC4jPF/o+F/u9H/Cgd/qZ8LOWGhzq6lBV0G2Wwh
# DATA kUw3o6xKF6MFxpksK3tUPVFTXxXQU8F758mTh48L6mCpWhnmkuE9oxOyH3hlh5OBERpOiYymNFFlqT0POk/1mLsp3sxUBY/yGspg
# DATA eQMAKYs7wJxlRkAecDaeRF34RvJGgW0MFLiZorPwYGCMOso8YKsAHCoxDwU5xfFP6TUZ3YydKulRykcp1T1txzdzfDPHN7tUvtlm
# DATA Y81GE5+tDOSrtfjPYvBfmL3vsGcOe+awZw575rBnDnvmsGcOe+awZw575rBnDnvmsGcOe+awZw575rBnDnvmsGcOe+awZw575rBn
# DATA DnvmsGcOe+awZw57dnOwZ61aq14/K/as2mv02s8R9mxh/Xkj9Blnrso8poQJbatWyR0W8+uVfK5XheUk2d7MZVy3GQVRbw7fVG0G
# DATA gaC65vFNNcliKx7ybomHsK+yeFTnD61VsmjU5rF1y3hhdYsX5reahkGVI6T9Va3b9BvVxZrTrFHVafalzlnJC+vtVidcyk9bl7yK
# DATA kNIuKXkVi+a1cfLooQtLXlUYX5eUvKp6eqvk0UPnSl61UrkRjaRabV5eI6nW/XM0kmqzfO5GYifvwhtJLnlbNxIk77yNxE7ehTeS
# DATA XPK2biRI3nkbSeA3b0QjCaq1y2skFItzNJKgUT93I7GTd+GNJJe8rRsJknfeRmIn78IbSS55WzcSJO9sjcQGtpabXi0IDmr1frVV
# DATA OyjW6sOi36p7tfpB9TSA6upGcBYaJlu6hobJRrNFw6y265VmcBYaZjkKe75Fw6zWo2bN0DDbnU6327FomH4gP18uDVNt5pXZneXs
# DATA Uctuho/JE3Yy0W2nWovX2Jdsm8iFivnr4j3zWxUWl8yavGRWamKrjCya5UJVC+ZrQ67z6ln+MT0LXL7ZMLubZpP7k3CYW6M7Lbnq
# DATA mSXL84s36JX6hTxfvDvzIq7aISkv8qWIxBWwEAiWGhZRn6ra5ZcLWq0WPDDbwTvZY7QkVew2XPA9L24XWsn9dLROR+t0tE5H63S0
# DATA TkfrdLROR+t0tE5H63S0TkfrdLTOC6B1LqI59+O2AihidQ6mp4JjagYVXbnjl2vNoFG/m5uzqMf48DAe04hDMsxnY1y57ePJSu2u
# DATA YmO+qY6xQz9gNO0PjgznihGJFBOqV29hf/9OhbGIb8dvCFLxPZwzl1PK48Es9SDY7KkX8bMqSquev+9Vgu+bt2VCOzIvpTw4iBjV
# DATA uUNx+AHW+HeXhWSzDK1zpk4QxgnC5ARhFg8dO3UYpw5zdnWYlUrKl6kaoztryEFIe0FxsZIDNtrwzhtLQubm6JhdBdBQhkoGfchA
# DATA xiocfPUUkKB+MtfNpzlkG9wIS0GCvsUR5JvK+k6DE1xNEzTDOViC6jPCZsGSMQZFnQRv52/iN04DIlrBmaTY10xqgtPTUtkiGWJt
# DATA oAeAV1RMgp33T4+vfs5E1lywYrpZpm8YU20HcTuFUCIkRzK7hbqucRydVl2yQDLwZHbJRL1xWszra2K9EvJnugA9ZeLxUBXycw/9
# DATA W0b6MxZiZHo/9ExUx4Tlwc2ja+R1YBtwkYZDngPw8gwLwqi5ZocmVawWzVAT7I2k6U3BO+xT5SPjcLIfWaGp3O31qK9tzybwbeA5
# DATA mlxNIig0xVMt8KP81TLzSFmWm5WYqEodiYHMOph2PSt5D5Ihu8Wo6ysosZ5R1+g/ZaJLajLXlSfCidJFymyZDDI7pHjNJuxbVeJD
# DATA G1ADXzSlGMc8cROBFRMBZ/O/FDb/tqSTm6IUae+UWI88eTvmEVPUEnk9GiJxI1btobY1jNayT65PXvL5Ulc7TV16bo/HZYBPFgU0
# DATA Lxp+skyHdCkAJVd2ekuMVORlgL+3YM9rE2HpHazqufaON8S0NobGlnLfivzHuMqYBQcBEhGNz3AqZa7MzU1wmI+zabfGK77z5P33
# DATA Ct6Dx48LahyW9sLDgtJyB8RS5kUitDiGSmiolVRZqZFKwch+xmk2b9BgO27g8RTD9hqi4mPpDGTD23pY5H0rEqoS6xTdhxLoSMmj
# DATA cuw4QZSwbgSaXzTqQBF0FFH8lB5rgWovVde+XmYTeda8KutaNGe+Azkl6lpwVqxpHW0FU2SDWx0wjMSfITBSmP2ifc8G9ORISWKq
# DATA WJa8h5pTg5jz6pjuyEKvF8aD2WQdzfKRBIOFq1U8y5fIArf7a2eDOxt8qQ2uKonzxDtPfM66W2m83xz9dq7TGKkznHPoiafQeODF
# DATA VxOn2LiX8CCZFx/XLvR5+tlsDJxgyfsJ9ogfGUQL3dGddSAiM8RYbKSNjb+dicZs72ws5J7pFkjzxNd7r2nD7zGOeXPDhn5FqgDY
# DATA MuNQfcFrd4yVOJXeezrBRxHmxqs64qwne2OS0BhMDbu/9IYfy5jeA7V5xS0fwmRDKkWLm8WmcesdvPOOfr8MRvPRUIaqMuCMxcNv
# DATA 6t77odqcyDW44GFY6VHfn1CZMfaTqtq0y3eqMaLgyWBc0FLb4NwBU5z2JdyuitaKeLwfjqhOdW1b0ETmfiaBP/e7RME23Yz9RSU6
# DATA iSDezYsH2vI6PSI/iSfTGRTVWUrcioMqYDbzuLaypDz3KZNkYCLzozErqpgbqJJHU1ZJH/PgSRk0GOiqnlrxuaMK6o6qdCu49Oux
# DATA 34+1nZflvZh8YXdIg76e5WRsH60krkjtaT+ZDbrcLsWcHcHyw8ZzTK1EXV0KuOSxfUkW8CA5GnIQZJ+DZx1CHN6SoQeL/pOkzQOn
# DATA kpifjZiFqEJaBwQfJYdKr1ybzuG0r6P/4YTl7KneeyxuIs5uXm/RfmN2OpM1TsGE2tuMXoo6O74HPzAjNbNxgYQCZFHfzhMjkOpH
# DATA cLDTcB6N9L1dxXrM1gbXJeZ9cUWr9IQing+/unHvK886IqbXMzKuQj8ajFV/JgueVl/EMvg0UCY5qMI4Cp+ihKXHRN3DmmU3GuIF
# DATA 9gxLgRUoFJkPMhYercCemik7xgafm/VP1M94uCFD/MWy7T///OPPPxrdeuV7L/p/lPXR4GfoMOLRDFDV8dGFvwNrl/Va7Xtq3Xju
# DATA X78cBJXvlbP/vlf2/Ua5/j2vfBUZMEObo9d/7+X87y//8i8fzYQQ0aEOJO7yOINKcSvlvchFxn5kFcR78N671GvwMie172TQ5SV8
# DATA eqBEYb0iUilk2+7zYRv9/ROyD/XnJH2FRy90+oO47anLD+mrvmViHkxnbeWf0VdwJAvDgf4+I9PllVc+fHT/4cM3H2ED9a1bt17h
# DATA MzavqA2WPdlXzc6mHZpMdqNXe+mtXd7NiJMht8Dgu0O94h1Qfe90BjHNYG7dfUW2WvfSEvIBbr7HR6PODh4qeLdovt68Ze1AvcVO
# DATA oSJCL2a5dWt3V/uXStGzeLrj7959ZX7fZz5qfI7sZ+ohegP1jocjfnMWUNRBbhW8n6rILH/3x4VXPM/7bCqnSF71ebtDYRg+e2PW
# DATA w95Hv15t1gpPycp8HO+PwsGrtx6/+/bfvPvee7cK6bQbJ6/+9BZdp+HhVuHWOB7jH/X94893VfaojanRZEJDzy9+oTeqphygfYEX
# DATA y2Xj6+oskT3Ee7nTWvr5LsaCaaKOVaj819HgB1/ngjril+BgFF7/F3J4qBSnj8Ne9C7ZRfs4pIDbS8ivB1jJ3sWdc9e817zyssv3
# DATA +LTN0jToKyquhzBkdlR8599I92entuaD8j5/BZX4lVdoCg035c+YbrQTj9IxjcI/k0Lnyf/uqyhiZAGvoOMSbAD+UGJrIsUUaudW
# DATA 8dYufhhEox15kBIS+BVcw5OTqIT9BLyNeGdy66f3i/9jWPx5udj6WenOq/+h+PHtW/kX4r9JiKncT5CwN1H8O7feHR3gtI/Vk/Az
# DATA t3b5GTUQ73FLzyVmVydCbuHKskM1f/oznNSlmNa8H3jY0Kv+WR8HDteLnnXI1k1lIqliAHtz0kVvgP6oxLsfdtQ7UXV+hv3VO7u7
# DATA uTxNKabTcNRBVeTHCx5OD5jsVFd3qdp5/ka5o6a6CmMaTVTs9PU9Hc+flj+WH/SN2PMtN/GhxFvvdqlYbqnHo9FBPElGQ7U33L6P
# DATA pnO9eJ/u/ezzXbny5uhAjgTZSZ2vBGGxRzXg48/qtc/pZhOLXV1prKyxXj6XPdYvu6rxnCeTcBpaDrjwV0zWpdOIR3YOZK9YLEa+
# DATA v4CjtxzJW2Tn4WkJhi9M5i88K5fnLu3dUntW5Fr2vuXJ+vEonY0xXNHswoqmShT+49OeP6OUSU/BOwZ36DUFz9+dT8zy1vqzj61m
# DATA +/EP6EmcWj0tZjrD7epDz1kx4ywv0fAYjbrqAKppr7PhDgoZt5RoskHdG5/zQ9ljHYKyh59GyVeC+gbN900rGsua8F9hbQmODW+o
# DATA OF4/TDpPcboG/1DlowcnRzx9Ksh8ucP1EScZUHDolAWmR6Z/SQWJHVjU9ypaHmwZzGmZ3qcWie4K/QwuKT3zhw+aJUMxXUz7IfZf
# DATA SXM1vd8eRXYU8UVxZCnTpfQkgu0STo5+yMKCyeSIhe3iZ3u36MWjsDPDgXIzkqPzpqlqV9+cZSCV2s+UFcO9qrll17vj3bJrmnlE
# DATA +8wTdCdJWgIhbEeHU8CVH/3sw0c/+uC9/+T9Qr49ePTm/Sf6y5v/w4P3Cl45AdLDhMmpo597XQ4tewV1T4cSeWpuUTjM10a5pgZK
# DATA tMPSJ1RwO6rK3Oammb1kaiecM1rx1PYsK7FEBbbz09xt+O9Wl2sJukt5Cp+K4t7FR5PrpSzX93DYC9ZlCX/VaEDqR88Ki0EXi6pK
# DATA cOi6v3oVT5tv/DZjTsvLaZpd7E6S8d59WFzLwk31Eg3Zp3ujhN5zWMTMNwZIJv3/2Xv35bauM1+w/+ZTbDs+vQEJF94ky1BgNy0x
# DATA MduyxCEpO2mKQYHEJokYBBBsQBKbZpcvnU7OJJVMulJTU13V3Sd15gFkxYoVx3ZeQXqFeZL5buu+NgAqcbpnTuectoi911739a3v
# DATA +vu4Fli5Kq5cShRNL2Q5WiH2ErYIfql4XlWLOjX4G9kUdeHja/whDLZb7V4FlQXjyShrsQtlc2c0kcBr9Sdzn82VxQrbTel52V1I
# DATA 68TIoiomCvVUw5JbfL7rStXpUcDCEzofmSROLOmSTmxsU0nmL4Sj9/ejtf2IKeNJb4/H7YNju6974arF/jfvnC9NnXSJzHMZ7Pnn
# DATA +17nbKlyhTkD4qGR7+yPS/JL+OTGBebWEjK5U8H0EhyAaUS/PUSXj55HHqDbemLDbkxZotEJrw9cYweZuzwJT1PT+vrm+ru37966
# DATA NXPl4EuQkmJfmvW6opbrOwjgUBYJAG+ikmxjEoqQcisJu7Y2OiKt/ia9kaXjYhjL12rLe5ABqsJ0w5iU74W1MYq+IRY++gUUQ15M
# DATA PqR/8NNcOuEQbIrbKBlhBsvVpD+VhH+RgCHc7ENMw5ms0z8IxKor+pbc+PWbbyYkduaUGlRIra2wriV38NJuJ5S6J0HvpT5qKQ8S
# DATA uJ/aQ2BqPEZkm5T76yiFpbcH6MdtduSB1qHv0/PD7ugk66S4RrDRWi1kB1rAvzWTtNXCFWu1Uu40L99/UlXiCKPYT7JvQu03n/5v
# DATA ZfHK6lVf/7e4uLT6X/q/v8T/vvVSfZKP6vvdfh1Yh2R4Oj4e9FcWXn75ZQLu4Hy1aHxhwxjaGNDii+aKwTBTSW+VA9eWYqMSkrZ6
# DATA PSALU7SCaKa4uqp+oU+T+vu4naNuUP3sIj7YyFICvrg+kS2I+ufxZNzt6V8kQ+hfea9YCwnzoRWS7ZGtj/T1k+PjESfD0w/gvDnK
# DATA S+r9ZNSDzjMRVUOAZyQHAo0hO0rCgvyEp51vT3ORyg0B871m0zrkrkH8SfZPaYn0whDTjhaVUfbDTEyBODcsgOa0bqrdu8OjUbuT
# DATA vYvAB6rhsC/6ioJp4psLHcpKICblRnPElDYyEFVMPiUYH1xS9R1f/pbihgQeKmEpb0gIRQfRlByq0rKqj4WMIalNRQOADj9NlmS4
# DATA jTEGxoyVLEVVK0mXX9W6eSs/PUF/mZLFV9Iw02f/+uxJ8uzzZ4+e/fHZ0+cfPf/Zs8fw95NnXybP/xH++P2zPyTPf/LsyfMP4dnn
# DATA yfOPnj199iUU+frZH6A4vvjo2RfPP3n+C3hFX/8BfzYSlCOQs+ceyPUo3eG4x9oJMvUl/pELD0jybGtgc35kOm0qfclhkU4kA9aD
# DATA 57kzORnm6l3WRztnq50fdLvMn6DLGd61zWUlrLFOplMh4ZjQnUTgPXkfycdQS7k1I+YCawG9bzojivAPnoiJjYBoid1yFxxN8w9Q
# DATA gmyS9FgkemJNB8ewA0oihGI3+4NSmbdFuVhOxVmMvj7sTRCJJmgG3ZT9VkypAZoXKBGZAq3idbZ1PlCGJvQlYC5AQnNHokX+1mHH
# DATA kuid+RSxfuumLdbf3Nhav7FzZ+v7bpcDMdsZh92a+12UB5dvKU185NvgGx4snrwabeCcJqUcrN2kT2eQXsoBZ9uyKKi0Why1U4LI
# DATA hiqolQKFd+mNhlGe7Tm/qntni5WrS+fW+/Ib92rly/Jg72y5cnUF5SC7aYss/M9nX8Dx/x0c8o+RQHwGJ/5LIAFfJc8+JUrw7I9A
# DATA Er6Gl19DQaQGjyrwDJ58CM8eJc+eYolP4O+nWo1NpJAVhT2EQympSYCLSntEtvD6UKcXVWbWVIpI5+kupeLdFD1G80a9jrRH5lVX
# DATA gEe93h5269BWuhef58Uri8E0/B/PPkPSB1TuERI/IIg8PBgpzAmRTBj/U3yHBPGnNBlf4nzBz2dfPfsKSOITresGMZX0wI62tJI6
# DATA +uyl5NtN0UFT8TL+Xp61Ptibp7g6T7FhbP8xdvPRvN03JJ7vgue/fP4xknW9eKIjsDTYpH1hDTZ11NbvjQmjh/4NhHMYJ7+QTeBY
# DATA fPQaeqfHqXL3WmPPrk7N1ikL8LauNraUL7yQv7dEe4X14x/J3R/U9y6XS3AY6+bs1Vr/UIWnl8r1N1JR9gbqca4Q3fj6COp0RMpk
# DATA mN2ztIaCfa2WnrMHsHlFn+wu76mdBLNWnjF0f7wN52jz5qHIj6rZOwl9h4f5+a+efVkxFECddjr5j6DwI6wIigFlePYYaYDQB6hc
# DATA zfUfnv8cdtjXuD1x58LvX1qzykCGsZPMY13aw5Osxm1PIX7Z7ctGnT4JM84CTcgf4GjBkic0qM+F2YEeP/85cDl2j0URJYYGRDa0
# DATA qR2/jZE5HtbFKN2Fjr5e1unDlaEg1WUV4AxKTKXxF9mzoAgeRtqYsgL4lSawuJdhW+JzMn9AMfq32Qwp9KF6KYXz8FL6DQ/j+SeR
# DATA Vfvq+ScwJ7SN8Vr6jPbWz/ncxu8vup2uO+9gG8OEPeGJxKqDLfv85wmXwId6J8hyU7djqw1Samk8eD/ru+tbbMAGcnGvNv03UAW7
# DATA Sp+l555/gpQdRra2uVE1h3GODSEjKqVrm5utzTtbO82VxaXFe/2t9Xdur7239u56a3Pt9vqt1t2tW01JY0Pc8YP2/ayxgrgP/dQ5
# DATA han5EjrT2rnz9vptMlbQIJgV37i9s751e+1W62/f22ltr9/YWt+hIiL/1qho6zh7WFpB7t2t/15/Z+vu9k5rc+vO977fXLrXf2dt
# DATA 6+/eXLvdurX+3bUb32/d2rj9dmv99tqbt9ZvNglrlgw1vFooufpcWGyFSFcvGmSUbwTaVjFodHmjylC4Cvh19cqVlSvBEv07005D
# DATA bHhrPv8Z7zDYwVAXvuTv3UUxDajes0MwqfPmGYVwhLt6MyGzuDyFG4QdhRcidBmZhC9g43wF/X6CNOfL578UZlDePFK6lgjjJ/21
# DATA THwlY6FvuKzG2XloLNeFp7kI0Grs7jn8OZq+42ZvMmEfaHi6aYZs071d+GqPwOzou0KSr9xaW2JsK1m2tWGWjXKQce5no1EXZPo0
# DATA NboQRpEk1Yey3A7Qs7h7wIEFhF+hfWYVDU32M3QgZi0IMSmoDm76s4ZOr+HM3eZ23kErmmZIuQK8keGb1JV4pN+kXdM/XgrLBjfX
# DATA 50Rk4V6CnQM05wlv+V89+zVRVnyEtBZJ8WeoioCjAAwIVlpVpZ//wiHVznVMi8B9oKcyf3k4DzLi7WyMJvQ8Mhk57yXZiXKYVIXh
# DATA vZwQ0/gV8TW/x84h9+BdKl/JgPAf+C1+AMhm4jmCAw/8BVxw+BFUh7cVTtgTsyTxeRe3juK+zTPzchV8AX35Bd8b0olgWHwD+wsg
# DATA rLjqRBl3zlIgqPVR49VF1F1dEOhYIMTrTd3UGsVSnG7spjfXdtbeXNtex9so3SvX1Le2Uab0dnZKOrtKEmgfvfa0dVVWXL2KXrSw
# DATA VrhN/0Arh6SbiOETZkCQR8OHhpfmBQXOEkjn54nTccNbST/Un1pc1oIHSZEWgURagutPNMU5pvhE+13RiningB5LFfwEA3Ey+zRs
# DATA sTsJlOvmNCGonfO8GtjmZIzSytiMlrasuK3bMDzr+OJYWKEE3DRZ9nFUJav8/Ge2XOsykmdgYKXpLTwxhUMi42GvS/A/MPv0p1oa
# DATA DsDCJ9Rh1Xvu2Rp/pC6msqfGpM9YjXkeawyNm6iKK/nTRj5dabnWYxEb5T/VH/fSEjsE95sdLqz+UZoAVZU1HHhOg0k3Nte4AhRE
# DATA v9sb7Ld7G5v3r6qHXq9hcHoPw+dqxoS7149Vl8KJlx2OUOUS0CtKRkxKUC7TdKjtZSuWSYDBIrVJH5ju0iVVEdsG0McLrzQ5P6Qw
# DATA puI27ZKaSJFQrAwypzh+WRGR/IgVYyAnfEFK86fR64Fe8C1wXfFRj4nE/pzEO5tCJKyfeGJp1awLwTn2akZil4TMwIvf0NhBmIpf
# DATA If9adDsUUDfrHlDdsimtdPuFCa3bWSjHBfS0PUFZ0Lq4asmzX/PN+5i6/lN68XsZ6+eyqr+nlSD55QZKGHpct9d33ruz9bbHL8Wm
# DATA WKXrGMh45XdOzpUlKV5G31lmHA+YhW7ZN57H2AtTnNN1FbRkeJbQYIIRWeXgC2bQCz8i/9jGQuA1dHbuUG+tFYyw2qFXK5Vm0hfS
# DATA AVn7f05IDmfx9Ik25Nqun47KRktRxEl9SDLv0+Tt9e833127dXdd6UnggeepQ5KAzn9tCwWsr8QYesqvi4JB1NkIapgyjGjPvyIj
# DATA 22fEbH3NWomPSFC3hCvRzbI2BwWv36dzCCXk6qpGw+TOcRtz5RXT06kT7Imp8Of/LmIfaUt5aq31oqfeAODrH2vBW3nUQ89sw6mK
# DATA qTAG1YWpftGO97YI365ruyXJIpOL0/g5kbifKB1RQMeYHuOYvuahw6B+GZFqzbFFS1krP24vX7lqj6bTPcJoxqbyEKhJkbLxsrXs
# DATA wmQJS0f7cTsgHrKD40n/fTxkxEb32if7nXZDWfQoF4MVd1CuJPupr0/nHtU4RrlE9TnjkvfH2UP+S9tqOBK1hQOBK9V47orwPhiM
# DATA Q69esZr1OFkJk7wh862ks0WnZhwJ2oPpjh6iyRo/gJ94gw2NJXH7rTWYue2772wbqotaxqFj5Z4jQoQ1aFxz2XSGujmXAoQ2jTGS
# DATA k/WENvpjPqO8oeAg6MuaTbE43Lo9DoyGYB9iZ/uUL6dJkl7mHl4mh3+vl2pN7hMaQYuXxsx7hW+RPhq7U46Om71M5CCuGCktX4wG
# DATA D4gVDPpuezGUWW1CjtA2111oKoF1aFcPyfe1nCQlb3XK6L43eFBsKFFmAGLjsdtRjqZw5RSR+triYei6ELXx8x/jDfIJUK0vLXJL
# DATA SRmbNIP1mB2CrMCxraheyLaGpwGxwA2u7BzRsfyL30vh0LiXqOiftguL1CvW6GgaicFWY1NUQUCv4L433uI1jsOuoduFeAmPM/+h
# DATA cvXO9RPhbZyCmlvRW5bUTrxrba6D+0FdTJUCjFw+lJG151RCzgeo0vJP9N3++32M1tewr/JF6gUXybi/3fS3mLW9SNWuFsNdAXyk
# DATA VoDvcl9pQpOmbjo+X+E8luPTQyOTGH38hGRDayjFw79NcCf4SjrA85C6y63uh1Qlh69i7ohRqcsEs0vUG9EaKJ6GKtpVy0sIc+le
# DATA uRyv0hqut0PKRl6LfklXgVIUYA927ZARmTbcZ4dd6NmIXHil6j2O/sRWiewrdw0TPCddkjFIt5yV0N8U7cop31oksd89ZJbAmoh5
# DATA vvRnA3Ucu5JFJGVDHKWlISGEG9nlpCM8ei5PY8g66Z5DXdUHvI9wc5AqaGvA+QN9HsIdNsXx0haojuQDb+/Od6D+b7lQhST/I1Cu
# DATA 3wJTDKLy838yVIxVlUDMSVYG7gzEUWRNAzpONFBTSGadXRFr6NyCrglEqD1dlG4QmU3S2/v5oIf51KwJki91vXV8sDDXJQEc+aB3
# DATA nzIF5a1R1muPu/ez1nhgx0khI+CUJZNqGGrlsPRVza1M4ed/JgyxcQBkJv4xWlhpZkmRgdZ7Esaf/RbvHZZaHtF8P7bMiGqw6tAQ
# DATA sQqvw9kdpqvrl1A3SOsk43+E5LS4wy6b7s7VguyAfjYZj9oIJME7QWkkgK/VWDKIIoTzb2wziCZ41McQX86j1GufZqM8wUyuSftw
# DATA jDjmgz4lkCU/0esC1sJB6Iy2ohvSlpqYg42hb+rGVN/VTtsnPfsqNS/4OYeFVAu/K3wPr/fCTWyQdeqJ1qv7B6FwiSO+p1H9qrTm
# DATA nktrIYwYaO0s0iXSCs2oPfAQlNWnUBDoqBe+DfTpmhu/TeMy8igeuLNUoSeljeTs3GhClM3hzvY0k4PbC/JO9WdWXhdyto+Io31K
# DATA pxO5Wu3mrnR+xG3gMfmxOIp8iWqGx9rIIwaKxwX0li1tLL5/Rjo3VlsSLX7iKCJcTxizWDG7qIAWqZMXyJHClcVFFOvy5HLTbs4F
# DATA R3KQ+y12hVMnk28lgmrLuEwCNNTtV8nZVU+vYHuBPH+fQZQGvY5GbaLttODfqbOcsKNCCjL1pHb4R1QoP/9YdaAayJYcfa/4CdWq
# DATA uFCb8yszSoXU5EXYzd1Uzzna0wzllFFxa04p5DWRNzSNuV4RBnVA8yPkH7GyMv9sONdO8VwoVYNFSxVP5PXANK296AvJD3NO+Nhm
# DATA m4yS0FGuhZxWY47oRLWNNbtN/iYEY+GwecXK0hmOGoVTpr2UFRK1Pltuy/4gVPkoN2O/jIu9qgRJKtwSv/Hn6yJCcDjIOSRfdy11
# DATA z0m7QfmX4G4gHO+spII0rEDOnsEaEBOSVh+rtUPVP4pDtrXpjG6wQ2HmKkkLwRSUeuecJgWLFeikfg0j/pRMH2w0eqTcVJOQfXoc
# DATA aqNUQlB38+rDPYcQQFGfbKVV2wUD+AslAft0mG+jW8d9Hd88pgzNlDraYZejypRNM3xLDFYd5mBJFetDn2QMtM0w2pMTWydkzySR
# DATA VqtrrjFeFZxFOufvsfj8IMBhG2buGFhNU4/dyVH3pE0+1MUMltU9Ke5JiKoSsSRO378vMOuIbdjuJxNRzqjrloiu6yWgCLrdZ87d
# DATA 4y+3Gx/Fh5Gf2YMrjpjCbedGLsk/RvZ6yeGR47rne1b0kHVCNADACvnfuQ2xbtq0r7Tgt+/cXG9t76ztrOt4mI31bTqxQkQJHghv
# DATA WOmMGRcp2YuI64zl4bxNbirg1GiJA8qnzKG0Hxz7tLZR+eZLK05MwmVOujmCVbtRYazqy+MGRvleCyQe3ZBYJZxIzx4jvVKgMDoa
# DATA z7aDhFPHav3o4Js0A3+dLA5effVVIxHrWbYDxLcyRpEQ5ODsfncwyZONd9a+u15JJjknRkB/wAeZlS66PxbdHxyWIaJhWjUy0l3y
# DATA o8lg3E5+CFsCL3ZayAcUFz7KYGonGUWfdwm1CLN3dUSKpbCMydCEm0swIpOAinfyyJ1wzz2jSj5zS9raQXcySZKeXwJUFyl9BYsp
# DATA PStaICpXCWQ27UPba/dbDCyJeuWWcPMlHlqFZxlj/g+Ou5QG3nLlFMwRIQidJm5ppTiQH5aKssVV0gtbrcDSg8k1oTyodMgrHEPc
# DATA BRapedBFnDZa0wftUcfoE9D2W6wSZrU6BZvIcKaVCxiPfyYXDFvh8we2jnKk2CNl5E2IS3sCwucn7BnjaYnIT8Sox39R4FPoWXxl
# DATA shUSlgMhF0OKAzrMyZ6RCOcfICzWB/deiUDD2d7zjnMJqxaxX0+ffc5WbFRCAUdNhqRPIlMhAgsK3hRBEhvafQ5MpnzveqnkYeHo
# DATA 5b07/piX+uXSG417Nf6zfLZU4WA//nqeQSv3T3ZG+ojMF/GhspkpHJ/aWy0zUHe7BWMNvhB/Q/eKCCfF/+4FZ8evpjyvQZHNPPZM
# DATA uU6/Ee5bsEvIaY0N+OIxkwDNBW63hB4NIMcPSwQK5ril1+BKwjio3cW95FKyWt5trHpsGlYczAqeCX4zdXy/Ea8IFLMf0RaW5ZZ4
# DATA Iz0y1Bt9xtokGTj6fkyzQF5nvT1Sit9pigFb6sd8mBwv5M9Esf+UA9JZ46t2lsGCzt3jY7+RwnAFtrwP3G0Y+UZl2fGLyvM1+4tK
# DATA 0IKxJvn71Cpk+axQ7gG7h0LJnDoFmwjeua6d/VO/FXGWnHICTFCwa3NH+D3jD6FdNZ1ueO2T4Q+mximkJVf/U//g+jNnJuUCg7T7
# DATA GiyFX5WPjskLai3G/G3Jt9rtCKdBPdMzYBUKh2T5IQe7NNbSBfxSHO8GjtX+J9IhfsSxmR59Cgw4T3Q8oU+5OLcC9pcSdDjHD59s
# DATA M3uFUMXu4XFesu1bODF2WgOeiAtqBo28u40mtdtXs+WfFvudrhSe614WzHIwn/8G88NToL1f/0CBhZ8GkRxfE0n6hP778bPHwuNc
# DATA dC6HQ/Kq2OVkJ+Kb3myanpPjXmDzlh3hRLLj/uMKzfaT33pjWzuucLfJN8Hc/A8Y0qcUXPno+S+e/3ch3mp+VEhDVOv2R45rgQqE
# DATA a0DX6Y9px34CNT0J2agvdMyLALw0C6LGxMV+c1MCBi1wWWEUVpaV/pmrIrXz6uJrV9WsHBzzvqF22L+O7W73CFntHnmtEJzqXjgr
# DATA /+yMuGBTRLXZT+nmI2dEemCNoUhvLy4WU5TzWvddKESJd6QTVxd13diLwhKwMpI098s25ROXtBk6y3+1onR9FlvNy1eyzz4M9JgB
# DATA 6VKqTK3bUpkBZOz83Bk+dawSSEd5to5OvpuEJlkua+s/8WfIiqHTdA1Bj97PTvPS7iWpR5rYsz+pZQ/HqAqez76sfPls9btnvdCC
# DATA NNbeCNzN5jauz3FxhKrjeKCd7qnSe5+xaYTcUNn6hx5hrMxvRHzdgs5rD2VF8jHVO02EY39Oa0AHUjM3KlUTh934QjbuUP6rHLtb
# DATA tKuR619rzgWX5k8VSiljULuzqvyVmU+n4qy0nOKBzyM2bvdzgT9fxPJDC6rBdgttvITVEl3kKS4wurO0SrbV13ZwMZ4xPFhnJY02
# DATA x/bUiu989/Rxo+Vv9iSYEwA8FAa1GB/wovlyPM6+qXMB9ENcMRF7rtbJsiH+IYoqy1PQMFR4s6cVReUlWhy1wy81g4dFrjgF/gG/
# DATA VE7yX5FZDS93QqZIMFYK5uy36IxD4aImRPz5J+pqtzESLGYw4gQT59rU4W+qWdk1B3yPxm5AK+JHS4oHQTFuAIrNqnypzRJFt73D
# DATA bhftlezwMCMFIXS+pDSHs8jVPCPSFU8bU7G+B3/8Xo2H+Dztw1q4+ka2eFQ0XAKtxrXV3eMB8nMnzjoMQeJCQQySUy+OtRSJ3ncJ
# DATA uhT3EAGc6eQi3LvuwFhtarIWaNTMOJQ2tTdwFVMRpvFg02aTRJRC4n0BsYNUJF9yRApuNhPtJJFqEnITA/WwYITDc6cIlru/or5U
# DATA owz2fxcZUNy83opK9gwVUSqL8Te0GLuLe7WRRiuiJ9UljV/UUGXs5bDaIjQk+DU+GjGQuPr7RwKH3unSY1hTTAaAmODAozwkR7l2
# DATA p0NPgCHLDrvvp1Hr5LN/Lzy5eNh/CrsfGdOfUKwWrM8XHAWqNFQJn6CneFDoiFAAGpYjMK0PyYPyF7bM9Im1MLIOuzKBGMlFf/kF
# DATA asPBsJTuT7o9TKRBRgTL5rNz3M2FhCBOCJoQBgRXhy5OlBxAu3jg69Fw0GMTN96Yilew6hthPtSsj/uDgYnFBoV5BfrQI4Tg7GHw
# DATA DlTYp8QHOn4M4YrhQqyFI7Qh/nGcZ5cuxQIefe7LJKDAO9QSlxoivGlQwhT1++krr6jYZL1F7VsmRnXt+0NrO7BTllnK7mJYMUny
# DATA e7E+SyoQKMswV3Y94mTKn7lxs6QY55vCUoczW6B6F/tuwQ2ot/jksNNhqLyiXIVXb5QwFE/UlLUM7win8H+yG0KvXeGca5PjiKij
# DATA Krlxe3tn7faN9dbO9zfXcVmRmsEJIULGOL0DBts/OM46k142Ss99rSH/r7Q/GPRmbD2hwswJO/Op6HOzmRRVoWlQuaAD1szDfIhu
# DATA FFuCX9Yh5FPIbamNX3YuW5kn1CP8Ga9dzeSY2NpHbMD7nHDqngBb+lTCgx3vqemXL8Pa0rG4nKTXQ9tIqHV1gkfZTKadaR8Xm1G1
# DATA /7q2BrsuWiE9aFiZb4injFAXbw/39JXtbGKjP7P4S/zC0Zbhg7lVZbMZz69jjOeTOCYNmZm/kBj9Gcz1FNI9i/zPIOQsih302iyL
# DATA OS1OJQ0wo/o7m6BTnlh5ETtDLxEQTpxtmT5Hjx2JRYEZWlEUoW3emHZ/i2sTAa64rjb4lyIVk3HwK8X1oOWPgfkuuOO9XX/mTmMj
# DATA IXoTu/zP3UAKVzgmKdfGMtXxU0jomsqBIzTvNVkbXkls3Whzl4R5Vv2V9/RLo0Js2gWszFMRvtvyQSZ4O0RXDwyP9pc7WOwulBLe
# DATA oLDgJhN6Rjox+s6CuvwjX/DFpubuPbnT9H6m+Z2ifq+dV/Xfq+fVVf1jBV5ce629v+c8UX8vsZ+cbixOZhjVYyrMZxgY8Si52P3w
# DATA hMj/I3aM+AnioShXAIOn/vMgQmK3YAGQETbDskMnzrSnRCNZwugdrf5v+H6jxEuw56ZonGQPupledEAnOkHpv+Fj1qyRYsqosjhD
# DATA FDp4NZSeRUX7whMeFXZLTi2Wkj8r7l29bTyvokfhXPlizdTikyZcQelqSBT6GQR1FFpCLCBeEjRjvvi22yajP1473+E/rp7/nTjo
# DATA 31OxzdQtFHI9AHCdjCfUZ0fCWVVYlh8w7Ud9xYO9Cp7itxz/GjRvYloDWGXTcQ8Syb3SHbCjr/FG0foMcgSLGXIacB+A7PwpXQ/q
# DATA +qBzJfpXg0ldrdoBPiGUUOEKm+6jr4ydWymPKKTdiQ8CCHOD83Ff0ozEHAbRkdBsSfzleTsRMAlFcOp3uQ+5NqcnXmGkzB/ReQet
# DATA bIVXblyLHZocsZOzwoFKVkkeyl7RJ4GvtGts0DNyEABUihLba8VVZhe+jACwzjNBX3MADTl1CbP0ha3ZnmK2tp3Udy9xxwzVBZ7h
# DATA khmsUF2yK4Xhl5bfehB9pLOvFhsSTPxEiAGEJ0KqmBGA42IDKX8GzzLCng7iIilmfrb946SqO/i3kjfgMd/DUxZA/MUeY3FDJJwg
# DATA RIKo1wHdJ91x0ZEU80fLBRmafopf9EjME2tBdXhRFsrgHAlcCzZQY+642fjWYUt1EK0ZBnlwpyxLPz0wln7+OT9pmmXef6ypF0PN
# DATA Fe4OB1XHuKXTRLkO6bNt6IX+43YGntB13JQwm8sjUTraXMW88mZz+B9i+2SX2pje5BbOkacDpXs9afeBA+8kqPaw8saJ0z43gq6L
# DATA mMwc/1Vu5LZreIxzn9Nj8ELI5GrXyC9gIDB5+0Wc2CxGmx9dBMP8L3hyReOuAMuE6XZtseaCUruzwNZqEVF2PX9MXraMocaexlNI
# DATA 5vRZ41Ol5ROsIHTGsxiTGPce5OC2Xe58NzPvSnacbfccxlfVcgHvdARKJgd7wYVAIc7X4M3eJ7FOxGzMvGyOjgg/2/uGDBwRwHyg
# DATA O3SWzmOUTzkAKEz4DKvPWhjI1WLypAK5ShLsgsTqQqH3LtIY/+PAjPUNfDi2oQ+Eas/FT5HD4EftMc/NveEAfKnGxJgWQSSFR57L
# DATA zOJgVSnDd+8Z8CTFq88ftBlE0+kQOpqVSMymD0DlIwSZoc9CCbJAB77JDgdBpnOQzgCRCCQqlzNx6Wgw6Mhwpx5Ptay26/FeEXMV
# DATA bsT5Qkf/Vw0bLd4zHDYqyu027YdehpbiwYM+pmzst4f58WAcGr9tzOf0/qA3OVHXjXGnGp8OUcWU7nf7HTKXcacbdr5BNPTzOjUS
# DATA d2jCtL1Q6DrTW/MpcoQvpItLXE/bhkt+tAMulaM92fC2qK2R4z/OXbIRDYP3xEQ/SJ2HNw+hMSe5bFFpjSb6p2rK/Y7EcAX5V9m6
# DATA shQmKf9S12BrwllAVRCU8qUcZb2snWeSs7qxMNPx0gOXfT1ZXQw0jVq27sPGHXUPtEMonOHB/YzzSMLGZsW9dMF3A52eeea1cxO5
# DATA Rj919Jq0WS7ulYo34wgzHVsmHzrRZa7uCz+7nJQWK+XkUlJaTaoi+MHzcjDRZEsp2cGVM2M4/bDNYAipeLpUzGC0Y4rykwk8jRZc
# DATA VyUH23ncPiJEUqmjNrLAnRupx9wqDGX0aOJkVvB5IwRSlsqCrprdMHsdFwoRU9MSWZ+lrstQVxmqqJbuB4/Lb9CLNxrtk87V1Q/a
# DATA o5Orq/CQ7okjD5TJzI5CHtUg+UZfVLGwVoOX/vpPhgxEXDKVu9lwzXM79V8pPTo+GNW6A5NHqs5eXfpXuNfk2mgJgLrx5tTslG7a
# DATA DJRQKpr+ho35SBhIXFoM3e3QhW3B85k5Mx5n2geN/qgOR4OHp97PKgv1I9tBzXJvC13djIcbO72dB7vRoInN7VWDDhYUjTqfI0bc
# DATA AcfybHcwZajuqOsGGb5dxNZp/h3B+BgqBC3FhlMSdbnSm6ttpLkofEX/umYxu1ikD7GOVaK9jZb0msJ7Cjgap5dO387tQ2OL1Dxi
# DATA zNCBf7AMypldZBLlmLRzdNDzb8DchzRgTsnETstvuZ4soIO8WSo7SadbFhxteNO69dqZOlomn3fxd7p9dVUb9A/NcVsdECQRw/Za
# DATA jQQoIxcJ5Z7uAK+VCLonep6NIlf3JPLOnsI4ZINcCaP3BRzD+PU/rJr9KrPkZ6yyjihXEXiFO6jCeBa5XGiHsneY7wfoj12x63Zd
# DATA 2gBmiU7BxMQ+1KVSzZgYaj7s9vtoj45uKSHtZlodwi4X/Bw3V8EgJc5rN4bfoHq2N89o9Zv54mLtNfZj4aFgYTw8fqbAju03hdDK
# DATA peLYXts9RD0tqytQhgHiCmOGBxU7ve7OvtFzE/rAY7ev+PNQi0ctNyIO63NtmMJWy5FddPGdNP3IcP/8KKs5d84h+7IxvXYyJloa
# DATA zQ56gvciGfEkK6Dvams8aPlDLnwr7pcr3JLNRcBYa+yOUFN6nNyJA497HSnrbdl3D43UZ8pGQpoStTNUhLi3O+IJzLwl9TfmmeyC
# DATA hjsrG7w14C4XDqshXT8PmdI54ivm2q6xDjgTe6F96fWFet+jY2yvwWB0RIlKzP6qsRTmgrpM3+q67m5EUFcvy6Hbu39ELnQ8OOSz
# DATA YtDKjmED9SviJq+EciR+zsSUwmFUAi4kZKZSBx2FM+IICMoTcql8BHwfKyFcBrEUDqoScDYhs+a253onUMz+F9Qi8VJFUa88Q96+
# DATA 0J4GszQq8m+A06Vq8H1e1fPXZSxhkNSo3YUVucvNvsutEpayuL66eDK2j7bKZo9Z2/47Oxo34q6uj+g7ngL4sCLOSWRcUm95p3ju
# DATA BgrC2DYAay8j38aiEZj0dFWMoSamkppqjYkZR+p/dtMILpb5VuuCkajaVaoumpLAdB47eNcXg/ctxJRvq7DJuNY0ilogHvAMW/AN
# DATA oBKkngPHhdAXuHMBlkfUz0LjBfV6Jc+9J/BymAmrj+45QQzr819gJJtKJm8wZvmNhcJkDD6y2YrQFDzHksaFMEltUzold/km/TQJ
# DATA hRFhGhjUW0XKcVI7NhdMcriv9k+TrD3qdYnHElqc8x2dtTtWdQNCexyCDN8eC4JjFyrvnmTw1Qlyx/lxuzN44OLN1kKYBddvtP4f
# DATA 6TVan+Ezqvv8n9JldI49pwcgTqNmETyf0XrMY9SFJbWhScSF1D0NNRUg7NbViMDuuvAGMTetRgDdYMQK+yCJT/KgDzJYz8/wENsa
# DATA jrZAfej2x9RX3CNe/rD+hAkwoXjjRe1BKrHTipXrQMWlaKKM8SgSkPs77SdoBVV/7eRq+yU/u9iu0ON7YaQXIegRQ7fLMEQSQ1m+
# DATA i1MAHtSF6DrFBk/xDgmRhOyi9mNT2FQQq/UvCRwh1ztegooAFgOIuZoBHorrhhRFdeKt87WFiVMMnzIFCMKNAHziDsDn/RpReAiH
# DATA vYt6QhCFnlrCwxOxBHYjwYVNxRK9+Y1Fy3jNlcxJK1JKW7AVXFOMVzZ99RM/xzCatGfUJTp5CqPphfKHTMkd4nmUKye+KSTtOoF/
# DATA cd44uP8+h6e/V/FzXzMP5gFp0iODlOsk/fA9hvud7GFFc4IZmQbbGqF6JmxOLBvO68m1S5gDh/4zxTHcwEaRy/fT5z9VOWA/5bHC
# DATA Azd9LbngoPEmgpKjcmc03F5WEpWOopGEKTMkQx1OApY8YYvK4uDq4uJ54cA91A7ok1KJEoq3NyU2qHclYW+KZuCAX474EUdzalRU
# DATA eqriVBN2xAstudZvQE2204TaprNdUw7F9UQqPJ/mSmFzoi11LxlAOr6XrEyghJ8O7G7TSZUxk+YpB66YWYO8KC1LQMMQBctI0Yg5
# DATA 8qG9VMfPyV+8FZxosQJvSsPLr2uSDNIZcvN5grQmwfRep0oqZTTy9giVjZQzldHcqVKrLpz9WrJOCcSQWYDPcgJ9J0+wXkcgrYcI
# DATA 2EGNCEdBHt3jWhxmPeS3Znm322chzocKgvafReLypS2fV1WI/+WgRAj1P79/vual/mz+SXGvfyvEWNJ/rdM/sNuctOlO4iv7hMWr
# DATA dc+dRQhQKabk8P7YAxGy2BYbpoA0Ggxj4A6LVVqdbk7Sb8nCtrd0m5qgCKa94nZxM9to9tpeEDcvWDFdERuC8JOzTQha5e+5gV7I
# DATA 8qBpEjcqyhUpE1zx/xJmCCeIU88LXULFZP7JI9+B1PbCoOBW/Ngkti/il3+htS7U1RaepZL8kBtgMHqfQatdZeH85pOaVIEaPoPg
# DATA FNUISklHHag7ID1I62mBL7+V9T6hmWNYpaeFSb4KOaZq1VxzBQio+GBPm7nlgfClc84LXwYtvjN9aKuK3zAerZKajHoytKbQzzRO
# DATA 1NdRWfJjC4iaA1fKvqJverJyZ4oJmtcBm32SWCrA2VMcUaUwrkYckne+XM4y3gK4DHUU9WsbHTeuU1KKoHCwdtWYcsLUdT3gz21o
# DATA YxQ6P6Tz/DMrcEYSQHjaUNJNOj3mFlpvr38/cgz+Z7zhJ6xqxty23CSIkXY9jmbgjKCCTtoCC2CzQRbVDvhA2Znsn8w0tKHIigcT
# DATA 4LkpC+at4wrQSLTTnREG2S2Z/95NNzrAhLkVO/J3A44M17FHXP941LaQAnb3zqdkv264dzxK9t3NwYjDbobwhwFgIvf3zTtbBBG9
# DATA DP9LXT9XqkBuQuhCP4dzdqKdpeJXojiyOi5SFRfcgBFG0lR7IkYBSmx280+6PwWU/UK3oOVvIugoxf4mHhJ7GC81F6RhIXi6EKPU
# DATA EzqYHdY+jDGoq5g3jIjF6H2IP89KB/PNZHn2xDVc4leOg3yRP4brh3FeDMw2FY6tFCOnDO8VbDd8HLDLpSkOoOUXBd7yaHEExDDs
# DATA XeyLaaiGgbvSiyJVRnHQviGcyv8o/98XhR3VmVpcBjfMuc362C/Qw0CbCX/17NeVRDDWompPB97pG4AOFN9lOuiu01YR/p4RuQba
# DATA s7LgfJWo9jnx+iwXcO26XnXKm8fWl5asCt9relfYJ4IAdMnjdKw/t+xCwVZRbDxj8pmuNF7gMM4ENL3A8Y9f/gzzPXWnG7+VKbyq
# DATA o4gYDcbACLHfIhyyhqpiF35wwDL8wSZXizMjAUNeyAfnxXXvWswI0UgUxpFZkU+LGZZyTH8T4llHDksUHHNm5PIu2b5rVnhMM0XS
# DATA h04yTdQjmDEVlNyLNmgjNkVqR3WWXggS1dgGf0gnesxENt7pvQsMUNnvcOHUgNgtQ9a5Yrw0dH/U7axWXDghqDimuCLzrXx5wbk/
# DATA u3QJHlWSS5d0DedhSvWKcxwdBC34ugR9HfbIz/8YrhBmOfCvFu43l1XNDZeqyqJteIAnq6SeKOtnnj/ghOOMvpfXGLvsOHtYWlku
# DATA L+ikCMR3xfD6vC9gi2/e2d757tb6dmtzbXv7vTtbN0nzzw150RNW4bvb61sURGHdlvrlzTfdV34tHrjgoXXPNup19aNxprpx/jeG
# DATA enf2G1dWV5brxbV/Z+vO7Z3W+u2brZt33lnbwPD99Hg8HuZQN241syLp5trt9VummH7jV7l9983W5t03b23cMIUdDmsy6uUlZ1XN
# DATA yuPR2r3WQCnrrfc2bkLP1t68tQ69W//O2t1buDTAfkyycCDvrO9sbdwwc93unHTJyUS9wBWLruzyajmo7b31N9+6c+dt2RCtt9bX
# DATA blK10X0hmno4qBi5KJtZs9DuEeUNF3LPw/Z4nI36FID3A5z4UVYjeOoMT36ZouaatUuvpC5Dp/JGyucV6gVaI2vveGRUuoefTPZN
# DATA eUns12okAYFRlR322kd5k6qcktiW6r/cJIBVqCEkV5fplU0c8BMhBoQAgbSAJ5giPvcz5ZnHP5S0LK/cAEhKjKTgX/1cSfj75fTe
# DATA 6F4fcV9fvpC/HwGWaoXHdXTvkTRRohQ1N6xkl7Ih2RGoHf9gG6OwdI5NZ9g+RYs2DA7NEDX8G61aeXZ1tbZ/dVWsbGpaFB4URxo5
# DATA HtSRrHBSN92075dd+Bx5t/u+MAziodW+kY3Gm9kJnpwfPhhvTvaBbr8tUPXQE+s1/oQ3+MtH0mV32Hdx3dkL1jE6lMyLSrJzOuQ/
# DATA g1WxJ/YzVPmJAySBF6vci48oswCrBA2y3COEkkHI2I/I0/jjZ09JWc16W4JwehpPeCo78/Blzdg0z3i/nd/rmw410zNBdIU9/TLs
# DATA 4e31W9/Z3llfu9V6a2dnc5u+hCV9bXV1ZYGqWrvxDtS3tvMWPE3r99ujeq+7X9eSbL19cJJVH2T7o8FgnC7c/u7G7e+1bq/BN2+t
# DATA bdM3ZJAckU49J+Nna38CYr9Yv68sLV+H3Q3nyzpPJL6hHQdkt07JjXBFEDVcxGp2AP+M0jRdgD20m1S3k0jvRpN+nWqr5YOD95O9
# DATA 62gzZPgTfAAUsfnKKyW435M6yhH1fjauT/rdh/qQvsQmoMMk/W85EoiXX3lFPnw5+SCBq2mYVNd/BDNDrezW9vDtK6+kVkPU+ZOk
# DATA Wp3dQdF1L8D/zx5mB0ld3LmILSMfyVp+nFD5pHqEsKDZyQAEi8PD6+kCTMWePYu4Mi1KK17ygWi0Vm5U8pyf0UfNWVKk4CCVw3+9
# DATA 7YCPR4PUQOIgQgYj4si3QbPyPHS5DlpV0y+/A/SPknoRZCWyviDjSZxmfkoOIOjx8Qjl9JiPNJ6H6uKSpqAKEk3qP3kfqycXhsXB
# DATA q1euVBLqiptK/SQbtxH6DkasvmNXBzU+OA9woY1KA1T9ArXLGHqYJGP1MbpFIG7xSyBokgCOhXga7CLac2JxeXneQYtCAa1rj7zx
# DATA w4MZM3BwDE2WaPDKyPmg3R3zFiBWrKSiYLsn2WAybi4vSsfwOrRjOJ2M2oSuAXzGO4R3xLoxuBY67R6IqJZSmirRLph4wYqaWlXA
# DATA umoLItprI+sdok9xj8pRQzFqWNBgrKhr98TSUeClUACwOn6TnmjMHri1uocogGRT8hQSogiUzOvoS3BwDBXUhnC7ad2+qSU4SdjV
# DATA xeTbThnPQ+nbzWRpZWnx1eW5j5LtqhTeY7yztqsGPUzH+VJWFdTNWL0xvi+iws/ah8IQqtzjVfzfm+tw+SQ31rd2Nr6zcWNtZ52e
# DATA 1i69Qf+CpBC8SyuqSeI8t531w2aCAf8mHE4wGNHUWUZCZcZ6OFTaD7wH4SKoiVNTnvdqm+vvtHDYrfEAhIYt+ruEnQDBolyudbpH
# DATA Wa6mgHpNbDF+Cfc5+jQIuE9LXsKtRs4DSOSt6Sw7NdQEdYxY5eQDru/d9a2N73y/9b0ri68BqYcpg01+4y2Qh5wvQUrpnkxOrAzk
# DATA +O3OrW2JIsI/7y+1liVApt2BPYebGIlBDW6twRhdfkt4vwh9YOpyjBZkJhBIBoPi39aVuSFWwmujNgE/3m14KKvjmIMOwmMIJ6Cm
# DATA EcbXR1+kQb9USpeWX60twv9bSjVnb8gZzEBpGfE7HpZqSxXdrarfZcwo3s6Bt3xQ4GeDnVDT+mDUHra4RyX4gm0YwD8potHUAifW
# DATA CczcZFSk/DB3jLPX+BOkg8MsG9E22+/22yPYBYPRiTDoer/htaM2bnEzbmYQBqb9EJ2KHYhAdMrAELqfqJxONtovbJcqkwvK+fFR
# DATA Wi5sTQ0hz/BW6JUO0++u7wARxJNYX6otocD0FkxTIzlTs3WOz27opW0kBz30s0LJCv4PE1+SuFIuT5vJ5cVFJIZdUpxzF4AI3y8B
# DATA E6uMHOXdpT3co6uLi9Nniy8TBi9yJEMtqYrMcWdbBA5b+NhAH0xf+jCSWZ477pjuTUSHAbdo3suyYam2bIKI3IK8oC55s/PIy2p+
# DATA SBD/f0gs8OGvOCcxCjgY4LdzY5P8opBvr/0Q2FgCSALCVOEmy2VJ+vJHSQiARPbnKu1LSHHRLPI7zvqF7Aqxu1W2BSlORIkQaIss
# DATA GV1Q3kXnL2hT3Kwu4fkSNqA1PhjS7id/M+E3Wr3BYIieZBw6WEmQsWmhZQivXyeecJZeb9zLW+1OZ5TlOfuypChpNGZLLUBXE7Jl
# DATA tVBXOTgY9Ewknh5QPGGNq4DQhR35OzJY5qbl21lskd4qhxQyiquVnMU+OVd+24EzjGUAUzFxPyFW4kv/dv3asXY5U6oUztCPRSLa
# DATA iw0lAuMUwuY7THcbcC04Tx32MJgHFDWcKdahtc62sQ6h2yVhFg/NRdIomBrqi94nPYL9Q/FZDsxhyvmH6PGZNHB+HUVSvPzkATnF
# DATA 2h1Q4anMGVygZv0NXz9zNsTKb60RVPvfpNypIQkAKTm1yh9N2qTsPgQBVtnjX8E3ePUYAl5Ozs6U4Lq6vHQ9OddOE1AcTyV/8w+X
# DATA kh+c2R05h/beKDXYabb8xiuxilCNwFw6H2yaHy2k2Ufe8RsIt4ZhRODcXFuckkCFpCuJh32q1XePEsqM8gQTGDpZhCRq9ufCYfOx
# DATA UPesdSTak/HxYNQdn1rzTyyt7tXq6gqbfQ5TM7v6UKSWxKLnYoRrwzsBJm/B2jDqpF1b9HeMXYqOXUER4W9IMZ2TKsNWUayurl5f
# DATA gAVamNF6rDmnfpoHM97Cts/MnjynKgds/Un+IflB/V7tQdbrVQkbijVfIGz1eln/KKu7ON2vqJ6yBR0I85mrP5EeOMfzdJiRbrkO
# DATA p6Xbtwp08/Y+hkCw4AY9tV6OkXEjx8ZXJqNu0lxdXOWXcj70AOrWvl9ZvJYoa8mZ3jLnr4yyH00y1DeMunQucObN2WDIQ0/Fd9ls
# DATA lMuJu0/OQsJDcwq0Tl9leUJyQm1Z/l2RlYEio4y8cY+B3ALv+n6mhz1jy8CZ9rbMmd+Bgj3hLz72whbBI3c11OxK3ab/1pctNCsU
# DATA fD0cde/Da/fbGdODa7c8cz5w29Un+agO0zfKmKWoH49Pevwe1n1AwTzmkwxZyhbh38M+Surwn5r1QafTOgYpByb1e9UbLDlXUQ9e
# DATA vcPmMOBA8n738DBp9x60T/Pgqy3EcRxlo+rmoNc9OEUFZPdgLAFG1QfHWb96MBrkuTxxqtH7+Af/kNQf4gSgE3/dPmcHvS5iiIBA
# DATA 1tofdE5Ze7FojsrRaHjQYnUCi3BwDhZz7z0KFdPeI3dNf8HRmcbAUReJgYsfRxjFvXu10hsvWSSFrqZO1j/F8Mvr8RPsnXf8T51P
# DATA vRxYPK8LC2z03Nh892rr9vrOe3e23sY7TXex1R3ev9rK0Laap3bhG3duf2fju2hYprbTDuxOcjpN90fdDqPyZX0iR1DFKrwQxth6
# DATA itnXiZG2q2gNhpT96sx2/etnY3SJqXHdtSM4KrDipMtUFaX99jg9l6o08M+Z60+HZasyGvhkCT9wM17ReEUeUH6ntnEfU1Zh/zsV
# DATA 5a9rh13M4VkqQ7EcPW3AZfWW/SILoFtVoQBHjhmHjc37VxucXI3DHJQt6SlnSabU1ZLERfIPaG9rdjzzXEChB5Ftgg6o0hErZhaV
# DATA 2xwBoV7uht/ueYBVg6HyFlXfs/rV3hGR5LOlWGnceLIFOW+T/CBHNKe8vT01wpEBtbT/N+Xbq+Zb3MuRog+Ru2z3eATuO8r/TO9i
# DATA TXrjm+0uam9vHvxSGqtY5jvwsJ15zCp8zLhu/OtPqF1PIRDiHNgJjEVm78uJWjr6MzozKlqIUmY7s6RyVEmBy0naQp1CuAk5W9Xs
# DATA YtFQBzljTykZCM94Vc7P09niq63PKohof6JDdIsw+2LpMXR6w6L0GHhqvgkf5NlIbk6rshVoZ/n+y+SSRiS2yGmWJ9+uw5OGPEmI
# DATA 59lSGiGSUUHYifjJPyGtFFrin/9YAKgIomqWCy2Ikm30KPWxfjVdLxdkz1YfRl0ErVrZH5JkSMsPUhVwyKP+yhI6TU1Q1XlxK6nc
# DATA SCm3de6HDEV77t1GF7mRxMgYJtE1QXzu1EW3SH6aH4xDoGV5HFwhEddNLlnop2kaoEzmFKUeJjJXOS2kdOBGi54sXkAv7I97RL7v
# DATA UaDbvVrt8r2akueE9JKfFOmUxiOFgY9UcjGNaZBD1yzpjvLNKk87XnyCZCUkA5IefehdTnni/MTD2hddIQLZGY+Co6T7q5gBa1uH
# DATA 7mTWbOIRwHDHgHLHFevBkQ2ZkLNzghxS/cgt2ENadnkTc1zuKp2Kcwmq57CIi+FX6pot+vroQWt6BeGZVOURD2tM215X/u1kMZI5
# DATA 2O+D+TDoHVQQn9kLnPXfm/4UxuCp6zTGG/H07JqJRV9dNLAtVXTNUz6zZ9T60h9qWIPakOyIrtdpyrY0hDQ6Z+pecIQA9YmRAYL2
# DATA Yzw1QXioYTWSRXQVsQYKT84XHKfoCFMvjtSqnRnXeuglqU8sBhNEmKmFyL6NNxbdUcxJYbJn2FaPyABA1iNSjgIX9RHbmggykBBc
# DATA 1E0eI1lh7ptdc0/jdKqOLRTdObHVCwdd8aTBQIouW+Gr0wUt7b6EV4gzXfHvSgVMiHB7RHSt4LeQfayxP69zW+hRT1tjWVun46YD
# DATA ap+xYNzw0nNzJIrHMjkO96HIjoldet2j47ESDSpyXbVQvdWUYHhy3oPn5MCH39WxBxiYwS5yBPigCmfjA3Gsq/NbAVaSqcAODCbj
# DATA 4WRcao+OJhgyYAeCB34EEoDE4Xjyozaa9M3XCHA2hFFmLa5XrIyo6lV/ikvB0hXLVdk3AFvV73D59YdDzBg+gzczpwqtsj93OWY+
# DATA aCgi6e6iw4kLkSdjopVCO/k32J5KjCNt5uMOjLOGisJhqbygF4j3QInk7MM2RkgjFxUkbrW2SlJPdGn4G4r7vK+L+TlljPEIW26L
# DATA hmYaAvmzJm7l4Rg1NBF7N7mjFH4yHGjqsI+KVRR8KtUu0oi03WPgSbl2ylGNUoQjpPSPP2Yb/rMn19XImOtz8mcaUfZBe9Rh/ZD0
# DATA WLVu3qkDDwtKBnDLb1zO227aHZJz7w/pv6SXoOIUC3g8eGAPR3n26fp26S+aCP4LKR+/pDQpE+X918nui5Ol9ZByn0H1EwQizMUh
# DATA UP9ycCS40kL1nD15RZtFBsFVWQoBr+OWtVEvbZPf7dIw9vxNXJxdttb4myrmQ1q6gimtdH0vLtj9PqG7+WPy0PhH5O2efxQdmNIU
# DATA zLmVizpUsFPDTsC0T+mGteban6LMB2bUhpl5jbeGtadZ4cYiWjiG9gHS6RZ8ywNYTotndGutSnlUP3z+U0L9/dhXcPQz1vaRtFgL
# DATA aYlurLlsBLDPkpt0nVl9nu/QJuJjX0nEm4+mAY4hX4+pBe+F57GKDmJt5F/Ts7PaNlmdauLud36OaGCl5WsVZFAXy0Fokh8xbzci
# DATA oclBe3DkR2Out5KsrKAgbhMxK5eX2u8/uP9G6V7ncvlezf4HahMKIwMO80twXZjhxs3gRs9rR7BphsgtoW+XzFXRKlcpnzTrDv3l
# DATA lXVaR1Nclixfu4y+TApMarm2slJbumyU8xbvEruXxPvfIaT2J9bV4gxXmB7WCA6vjvEE5qztJi158faV7uuPghN5Pbm9tiN77re4
# DATA z1ElQN5bzAHAL8WSEdM1ZXtGOnsIzM4DuFaqKr8T0+j+oQwhfm6Lh6M+TKS+QNv4uRoCPHziKkKeaPjyCx06cRCLIk1NUVbrb/Ge
# DATA 05elOUDCU+OfvTxyVm+jffscMehJq4VuqrkFOiVaaGogavOJXdXR1rv9HH1FU875AFe0DeWgwVdczX5BtpMi45HYmucwHN1kw9EM
# DATA c9E6SX+4I1yLz2xjkf7StzOFRTemGoQukoFFfrxANWqZqJqCPfb/ZYPSFE6m0CTgmHjYX/UJxek9xqNLxZ/ija3hOF4AWPl64lRv
# DATA EQZte1BpLxioHvEJlQDsZ5TDKTa5P+NZzWhKBNACo4TQkCKCObDlk/EAZ4/v2MHhYVpgaCZSiBzfl+QpAldoX80CfEWhjUQNP0E+
# DATA BMMbP7Yx5z8jJ7dIpKIHIxQDF5YQFyezdCW5ND351u5e2Yr1oTHj5YADbISS13wuAeLa4GN0R6NhIxqL+Hcv0A/tlRypTqkJbthZ
# DATA DiIu41qNoANXK8nb2Sk7kWMsAfn+OO6NZhL7aSxONmwSnbpLGVfpWmAybjH8RGCsjWz9U9hkn5KZQc/k9aQY6Tx+ohjZVafJ5Dlv
# DATA 5xyn8o30MbUB7/vjkjSHTHuyBuenMR0Ojw3Mnl3y+c/QYZbDeE5JGQJdDHZR3CeFScohkLfjUgxoVJvSNdKaDjFJdbRLM11ZXFxk
# DATA s/vD06ZGXqIYP/Zyp9I+1EUBTpv3mBzxoYUlaoHOApD+FiEgKH97DgjWT/kk0ENyvqUAzFQ7Y6f2O65+dXVFPe329weTfkdeXOM3
# DATA l+xPfG9/HcsYd/nvHnpdMWTW7pIdvxgPzcT9+1h2hoTQGerrhpbZoZhO+47zfsnN+sqQPmQecrr7UnNG535N3kQUo865HywfZNK6
# DATA Y1oIzy15zqvBN+Vj1onZQ3UW48851Kg/9jc1lELAJbfPXuyrthJYxy+yYoVdikQqmuxMn1H6tCesVfmzdNd0TaPV7FIcSixRk8RA
# DATA +ec3cnLDrDiY0Ymb4JROK1G3e4lNef6zZG1zo+Ksz1NEx2BU00fJ90btUwPc8JUkcpKgFIJtsKBJp5/CKLpCQRa4OUNoRCY1+Qss
# DATA 0VrvR+dg2ouf6KDnSP/Do3VtcWpvTWeh4DwdK4h5mHOj8YYv3Hh6ZJxqwUJcmR3D9Bee/Fry7J/9ZEuO75jEdeBO1cexZmX7cu/K
# DATA SJpvHxFY5V6hVjHTGgh9rbWb72zcdnFf5qN3Jn9LhME34NgBzoOHd12Mt10MnNMbHB2xTuLM8k1G/QRDKKNMM1TYt2cgQzysohs4
# DATA FlpZJPgXfERF4dGVVHysUS84UKnOgYaN0EMqnfR7KB3m48FwmHVIu8LNY+pR/itAYCp0UVb5FQSRsmNDCZ8H1Ux63ZOuOEz3B9Lf
# DATA szQfHGLPlhZXr1159Sp06Lg96pgH5+fn8yFEg3yhnJ146MIFNoUXzPr3GXueELfNktYTjJW9n5b3ovpdCuds7jrxbhJY1CBOMv7Z
# DATA /UFvcoIZAwR9s8oB0Oxaj870BpSTUf3zRh1WuQ6jqMuDgpo7GQbg5a1Bv2mDRnb2xRO93yFwPEorL1loj+GAjo9P03MHT5LBQGd/
# DATA dB7tBr8+OM6AtTxLx7DDEH05vfHOzer2W+u3bpESfDLqJdXDfJuiOxr1Ovr995Apx6lbqnMdlHODbAIwJ+TrvkgKP7Eg06bOGQpz
# DATA POoSyvNV5kBH49YwG3UHHT4LuQ2MGdKUAJUSMZaGGPDH2IWpJiCWDQqxSBACKr61NABcY+m1GrL8L7jJ2LPj+ITiO5rplaXlk32u
# DATA TUH8wRzv/B0O8+7ODVxHs79UD03UhoX+OqW5eRZweNTq5qh0P02qd5NXXjlzcPTOk2rHeXjzzfNgMVdmreXy4nnZidDLC+aaT4wc
# DATA nMZrteXacrXdG3b72d8wEECjnS2utq8sLq9k1zoHnYPDq+0se3X1yuryQXvlWraUXQF68tp+u3Pt2rXs1f3lw/3XXjtYXlnev9q+
# DATA urK/vISmsnnPbdHEijXG+p5sSmL8gWOHf/EvjqRF0wpDePFToOUn2QnsmeqQIor4XQZHcqyNSBikw/3C317X5B+K0/GLw2mhC+PV
# DATA V1/lV0jd8K/FwgEVbxMDLVw96BHQbTWfoz9DvGz+tF1iIZBbJBBKwZQ6JI6IojogUeJH/zoa91DM9zx37ffMwBVDKBZ/STG2Kord
# DATA fxE4n0U+bSqWAh2jgtcIKXxtsYKhseeFiM6KN7QFBzaOs/PrF8I+aby3mNhADzV/x5BuDv/1lHnFNIr3m+/aCMeBs/5enBaEaxTu
# DATA XuZammeXLvG3u4qPob1XGDbQiMUMRK7AKZTe/l5RfeQMDzmHkPM+du5iLEewwsh9LEWPbZxBeLGLfvrpJ2mGkOvSOPVIDzM0Yr8s
# DATA 178ZD/a9rkKKhA94uVxDhLnSqPm68pXKHnbHpVFt8P4bi42lcrl2QDbxUtkrAa+K6JdDZa7MojJLyxHGYtllLOSGQNqDRxxzR3m5
# DATA dRXBsQikodaauTv3HNIeshMu6yMbBWeF3xacCn7bWK4tLdVek6sx4CK+e+fm+pt3v4sDO5n0xl20qyNMyCJyFbLz0msYgI69BfLR
# DATA YKWi+rM+6QynsRVxLjg4Izewq5whhnD3yIWR+l/XrxCMryIzUsVJbdTxv+aZ+GTW+V/bGmE1rhJ5nVkVUcYvrxo/C5gOkDzjQC2T
# DATA 9SSxM4epP3GtuUHMG8d/WU7MmKaEIVLUEkZWnXXyu3uWOwil57BOcSRpsFOIjuTcMpEdmNRM8dZ6cR5WeOmmw0drTYyR7GWMlSmb
# DATA A5gHtS2ikchpJQm+AeE1dz4aHNXzyRBXh5D0Y10OKTfao+o4D4r7inVDyF7B1weDUaZTNMQ+x3V0S+3FWRtShuIaxvbRXqDs8rWn
# DATA dBcwbI/1vhxKQWrf7ilwl2BkBMVXvCTjXo5nteiCt8CMiigXvW0s1VaWgHgZ0hXbnwvT2O4Y2Oq0ncaYROxZbegQwwqQv1qnLn53
# DATA VIgo0nTS94Jzd9FaZx+RC1b44MEDVWEMXwH7uBeJifCVrJFAtOg+iOy6YohXH0ZM01K7xhcl3Od/jixZpq+z82QFibLCbRnJqY48
# DATA pJdKC3/5VfupsijzUSRPFk+i8HCC0Nmw6YhfMSlTdEEbhyeadYSty5L95OEpz8XD07C7nH+rkShjSTp40M86Vk/JnUItVnlOZaA4
# DATA Fthc891RLw9TDE0FwL+QWGgnDT1zWt6ksGNxeXDf8NgD5n7a4XUq2EGAlLsIscv7cAJ/1vA/q6Vy2YvIiiYzV4dvqhRWjnAdznht
# DATA gNuma8lgc5cCr22y9tsxiJW5yAYbxLxSjplshoGnERsuFnsLSm1JIdoCjjOce3+yAXa6NcYxxSrzWLmweReWF9uP2WJiuTrsJHM6
# DATA q4ed7ghReEomTkQ+J3ULSjE5AnGWOB0insW/fW+n5WS8wB9b6zc3+C9K82AnasC/Vf6FtExOSRLGfeYmw4ByNze21m/sqF9BMotK
# DATA LBsFPjRZceCXk8TGzcGkwE9QidZpRbQw7Jx0QU8ySllgClrpQQMXK+16Q444kQ4AM0O6F2SgJW1DH11We92/zxCOt91ZCN2s2Fzc
# DATA NB+hm02nNA0YmbhwFX3c7vkJCKS7umllnIYp4caINuvRTEHlLJgDce1DpUALWA2Up1teviQ3CWKu8h03Yv5yaOuO0iZJNxiZ6ObM
# DATA XWDFA0gn3Lx6jdCF90XyJ1oO0BfKoahM/RfwkvV95XT2MBUIGwXciAbDHgCNo9wVBTnUVGp1H5tjalK1uXNnISIbxvj5qX4qXoKd
# DATA c32InQTtAZdxZtOQ84ViVAGVLisaot+dRWH5YlBJu/QMGpKoxsUluVVYN12Uc384MX22o7eKwg6ppElc9lIzmXpRF7INQeJH67IL
# DATA O4j9iJQuXxCmgLXMOrG4CR74Jcci/FFiEb4kV+IPo5HPFHxIY0fRJNGBh8q9+IRyNNg7bj+DlQd62z4cIz/Z7vUGD0InPAUAHSMh
# DATA NkzWoNdBMfSBt625kbKjXCtRi9qjYVoLNrQtr272QNIAB6vv4FXHKgtcIv4v7ToKkykotHNMdSOJNG7nTsJNDvPRWJj7zARHbMYm
# DATA n3fOIpn7YpsQoTF6goDwUlNPcvwM/qmT58TEkgRLzuCc1OkA2HNgDbJOabd0wiuNTssYzi0/tweT0YH94GaGwRZEz62nW++lkhac
# DATA ItskQ+071BxQUHIZVxuX5eic9m9L94j/MDtYflubF+dyNOhhDtR0v9vviK6LWJJBXpOFlv6sv3N77cbd7Z3W1p07RMPJjUHrIqC3
# DATA xkWG1CFcOQ4pJSuhLlpVr8RL3XKh4v7IRWdGJl5C/JawB9Q4bQgA9UxBk8sHXP23kjsY2zY+zuD/RhneE8qpZdhr90EUFdWAtHjS
# DATA Pk32M0SAzDq1ZP1+BgK7SpYpFVJJCpBv73d7hFAi2fM4Dxafd1JswZ1B9kOktgTuNR4ITetieNKCyjjK7kG8Rn9qTmKVpV7qxZwy
# DATA xg1LNUaHMaR3U1OVU1wGDB1XgoR2M/UhIdAlrdVUFWBKR4pvwr1nnq7s2bFM85MA/np5T+0fkjFAsthZb7HMcmdrY317zvpyOqbK
# DATA D4yrXvIUY6OsB8f2PmWgpuLmBNTUu9Z4wAdK5Vc3ZYhTDz7s5q25vnWZeydDnfQK1xZ9TNUDSqiZ06W/zCHkbsD1PWMqrZLCjQ5E
# DATA dbddPUQA6rOVZYy+dmtDAASpy3m8ROxbfAV21ULthWsRnmL6pfettYuY0Ad0IEbe0ciN2GkEwk7G70LoFdfCd5uP7zti/0S5/k3Y
# DATA rLAWZFC80R6udTry183RgBAANkfd+91ehm5ye84V6nEohtsjr/uwLu8wAZ2xLxrFbzeSM8qT0h6Wa5PhMBvR5sOpw/iO7kOoeW2z
# DATA pZKOt4fUmicCYcaJgNDoXMlw17gAZbgI2Bu+cKRf+I+5bOiXddVEEgurESu+SCpq6uqTD4DlNzam8/kpgd0ETWVxG9ULtwH18zBn
# DATA zh3sUIuSFxeM+ieH/ImpoKG5ZWSQ46fM4OAWGA4aZFxAoV5sCGnE+oWpSS0rWbRgaOdq4PVv/bYQbeGu5TRbRFxCFYIV5qNAbeZ2
# DATA ypV4eP1eZ1LDXWxV49dTa/cPjiPZEDG+xcmGlMyTfe35J5Ktkl2NybfGDUsQ1UbpgoqI8pw6B7wKsQUH0EhgB5WgT43MHC/igXwE
# DATA uw8jLT61okGUN3UARvlUPcQZ+BrkP5u0as7UG7fN1ApKzkGvzYqDiIaCLB38pTIt2Z9aokqpY1jrUMVFudLtEkQkELjGeoibZdwe
# DATA HXGmU/7LVrlaRWsjBsFJ62xfq9O6zec/wV03VVktSOtS4aHuRTGHY+nERFUDRf1rUippJk5ucUcWCUCG9Lzyx+UZ2ifFV+M9/XBc
# DATA 4pvcZR/1SrvRjMJZE3gnrQo9ELAbapvxE6QfLiid5tykfdn5InY5Mq1dgEB0GJWBt5WgptB3jThvWLLPltmM6qhyOff0ChawvPLs
# DATA nTrJmpvwnT9xnikpclp64KL6tiNTUYrNxUvehyzJkh8iz4ClsIhtdadOgvQQJ1gW+5Ra3mkD5F4OGo6DHBcqmQoiVH8vTF+EKmlq
# DATA xrep7KWFQMRRe7RRAJMbbFZzTiLbtlyMl2cpVyOnEXcmM86qrr34GZ86b+js+fxDuLYeq0RmyBpz/NhXhMHuTxRfCUL26Uqj5EbC
# DATA S8P/8fR5XSubNA7NxDZ5l9K4lIF12EbN2nEmqWxxF5EKWV8bZKOXv3fTjQ55ek611FNmVn6Of5bJ4j9kX8Bd8dAzpLWi2fI4gQ0V
# DATA ywcDzEZIwvtuhMxNufBwMyla3LTpnLv40cunoDQ6nqsbyPEeUr2cQbc1eRPsOZwMa6QFF7KNFurcy8ryfMZkpZEoXZOiybwuQhHR
# DATA b5P3UENGbJF23Aq7auX2TMW6IrV+pg6r6nMHtRHrAqYUznaOaLqdbBv34U57tNE/HOANh65xNflt4Su2yE6dgRgqGWxLaDCuJJjP
# DATA E+RfG25xMG6jcg06QplypQT0rmWSWahaWvunY5qxRVw6rLKGMSIuXLk8TF5PlhaXVy9dWqZ9Qc3Ao6vJJfU8RgJwjKLjkp6YJL9o
# DATA G8w6OanH8vZhllAIl52bib+oFfYc02NiRwzOISaCwZwjDwsniAYUzqcq6DNs5OUHlMFUrEt6jR71J71B/+ibaVhVXtR4PmyP8qyw
# DATA bUm0ToUSzoYCtwvbp0F+J+Ux6TjNcp10j0aKJ2Mxirx6DsaWJNWSltCnL2ufVPRRwNVp0XI2l/UGWUGDBqZj4RdLi/A/6ePLL7/8
# DATA Jk5MwolvWPfaGxx1D2CX0WZh6Td5MOoSxFK3Px7QxiHABoSQuI+dhm5kNahsweE2SfCyr1p1SA6IVjaTxQWdV1SdwQGc8hL+Ndj/
# DATA YVMNjz0FRx+kNNIunNGmf4gJGkSmxVNfZirhavCaaRz25XIzWXLRUtuc+pk1glRFjWRw1nn5Sgiu5XV7ovG4hl+DlNreBzl2Ms5Y
# DATA VE1rtZSywbaD7JdmB93t00Hth6eaAEQRxgkb5m6kUZRj6UU3ZyFZMSb6MaO2JXrC4JFs7vKUXulN3I8RHKwn7I3UzzmbGQ3cfvS6
# DATA tYuTKu+Zoh5YZC6gavogJRRY63bDkfrUbYt5BnE+S5dYeRqbRltw87S3UUFpKknO8oP2ECkAbLVOVBpzp0wWL2pqtqZwGjz63b5m
# DATA 4g2nNmyfImiaR4mklxEoMHsS3ATzi4uIkII8ai4YKJF08zO1ekwn4Exagypavho396f0A6/b48m428OMB++3Jnn7KFOrWTtE+9G3
# DATA nR16Obm6WnT9WuhUcDoOD7sHmOsLU+O9T0QW2KwThr32DrRN96Pyp7qV5Tqg88q9CkfD30jmgAtsSJXZHL48gfNvwHDV/76VrD88
# DATA 6E1yKoyJqPEADUfZfZzppDNhbxV19nP2qkJOVF0g7Ja1EElujV2uOCtLd0H6cD8l4s6Afo2pm/HgGDZAidbfOhPk7ffXyeJgaWmJ
# DATA TSmLg6uLkUQGbLhj1r5o65nk37p0/Lzt9zAprmUtaoOM2EULjXxWSa5eubJytSCXs9AbqqU4RXPhSj6AGRuPJn1cjU5Bjmqe0Rou
# DATA TVaihuLlzLRUm2RkKigr9R3C/jguRV7ntcP8tH9QUuVgEvsDBfqpQaLgBtOOIMPTGNdj6Y/VtnFoL/zNnuQWcitaa4zXGLqdoBAq
# DATA BwXFJ0r5WhWP8yhW+ibtR6wcTeeI9920325srtPzbDTynwv30z0hrAg0SbfRrETw6KPSEoZ0quLvd3s9q3hNg6dq71Z+TpKhTDLh
# DATA gUERbSB0fBEDIPgp/KQLZ15x9CSWW+E6/YNHH3YZbsHJyFdHSZfkZQyInoZqbRMPSp0Sn1uvO932UX8AR/0gZ2BSVRia4sO1dHXl
# DATA 2mq51skoRXo6GR9Wr2HkE3YlB/aRk/um0RaxEr9FHXKgyj1od8clBYG/bNEPoZUYr3VjMOkxZ3UIgi+zykgsiMezx2D0jd4bJ8sQ
# DATA TWPgV4R8Gzc5J9xdeqPdJ6EDLp3eKR0s6+65rp0drCMCRJ2i3DsKpI76EkpLeqOj1qmXAbXZ5AdyUpTXM4YNWKMU3Rs22rM3K23u
# DATA A9S12XvDQvcfDnDXxO+2gp1lvwrWUPyP++1hfjywDwVpSaH/k37TTZjA+TS4ULOARtnAa2NPleEbJ8TDZC0R/Ba1LU7a74O8yBcm
# DATA AsdQDnhm3fZh3jC6lbbDjybALkFdB1l3iO4zUt/B4DgjZaEaWy3Zgrkj0Kf3s2zIrHJk5XvtU/gvkOHBhFKp8EgYMJcUzJg0wiau
# DATA BkxXDVTp7vb2KuxSLEzYvPkl1OEynXKwfXVnhFho9F7xK7LUbxsdgaP1e5bYbsSiK8eptk1yW5N+n3igwHj27xrSXKObf4Wq1EL1
# DATA 89eOnVCwlCx1LKWLEd3rJ0UIRTwI23PcM4qKDtYqTMrQPW0rxJ8ot0iKZhb46KGw0cat6yVblyva+xdzIsHqPdu3hSn4BWEMKJCt
# DATA qJXVm+NH0xT8qZmJiEygpQDLGc1OmVZ0Ul0+A6YYP9hVukjY5TTl/NBVi7ss+VRvJaP4xckXhWyBWw3Xtxf1Jiic1T9SfoefzzF9
# DATA Ro8TTKLlHI7T1JFssxbRdM5ZwKO5SmqsoTBjy7cEyT3Njcjc7wxBTCeJCgWKSTc/JjqYtPdzpHa97KhNKZsxyMatzGxnutCYtaoj
# DATA fApepvAnSWnCsuS15HaGebnzB+TLQ9QShH108fDlrSm3vrbL00CZ07CMarHXhV6s/xrmrHGM8k+ji2vZdK6zMxQCdn5F9jKBq6Wk
# DATA uwQp/eEMpPu4Bk+dIlJGoS+V0kdekj00OuoN9kvppbTs7VjU5SGHhXkAerhmpUCYVWkFHJKF81ZSb7Tbh5uBoDxtIqfmCyE07T8m
# DATA z/+RvCP+gM4Qj8N5fRo7NFNUilqrgYOGtea839YIRQXHEmqRhpHUt7YpwFL0Fg74N1PMfLwjHj//2fOfKjNhzPGF9hhtCnKWdgmy
# DATA NwE0IE8WDxZLzcJU6Rw9i7RPQYzGTqHeZLp1yDQZ/Gf5M5UrxFlajsqjTAG4jjINCSDJuGp0ozj2QRV1jLxK9BvnzDBPh7IUHhxB
# DATA T7eC11C50h1McuyX9RgoGapVToMTRawhcgwlU7Ptk8Dv4zpifjen6x0XbkkGK/4lXYZHbJh0lXbdoywfe2UZ5CtSuiBPkGItrq6e
# DATA k0CBVU4/6N5NSHD6iu4RLCYDYHLiXSCvX7LXKFq+PxXCqrFyf4nwl8F2RydBazIokJLi7QkZrw7v6g9HbQL9ijyuqkRR5ywTqlXj
# DATA +eEMxbRx9yf9Tg/xGOd2jbR79dLsrV9HlQhPaeGM/rM3LU/UpHzNeUeYnX2qMk0/5kRr1i2FLhzkS4AT6vJ5zx5RCgKs5if0TC2D
# DATA hT+KgJ9U0WN0SjPJ5CXtwWM38YnTwfgGUydUtpJFh+HU4F8t3qJeOWaPp07Vv86VYs6Zm1/pbC0waErfAC+E/splZG9CnYFtkNd0
# DATA KFnfzvWJYiXp44BPI46ki4ltLcU0uionw8EDlPsGeY5xY8haHbRHbJboZw+sylhIsJwuk83Jfg9YMGJ5HhwPoAUlbirTYbt/moju
# DATA BaMOapZGh2vpMuSyhfiOrC8mUqCNazMWxNUbZiK4VywXCPszidKxGqQ8fE1xr6aovgZpNulP8Z1H3QWmecrYZNDwLRAUykRaLph+
# DATA 0g1iexX8dae1dfPO7VvfTz7gX4pz1w9u3/nOnVu37rznbslxjPhqtalp0stc7CtRrC9Zp2V/yfoO0vm2QNIH6bkkl44g8jcCSfJP
# DATA Cg8Sg/mwNzg94UjSoiho75uT9uh9EvzTLVVx8v98+GtiRFRie+PTj2dNsWtwwO71BVRJYI9USLKR+Ky0o8VOszr9qGtS1gm27eym
# DATA qil2hHFXQ8WDU8Juc0f6iR3wtXIuI04IH/hEi3dr6H/H9zBNLseGF6Lb5bV2h/GA+ICYQ2SZpjndtFm3OhUymUtKzjsBkYql/wpb
# DATA jX0pqMmY8In8qmjxYWc9+xdyPcPV5lQTH7MLWhhCjIX/B+wAxI3+iZJurNtFfWe372d/I2wTyR4mXnQNzL2wmyb0dUCQ7G4o7Je9
# DATA vVitcB246cnhtvqa/PM+sQIOpzfGZExPaHnPSfeon1th8DSfl9EWktihXyjPEOfO6qivSG0lA67qc/TkuofPTxcRrpeSEtU5pLTI
# DATA lIwMr/2aWFGs1nEG6EM6weKXiCD31s1WS1RSALolodSXlJXyQ1b4KPTKR2G7iHL5BAh4nlR77QAkSVzd/wgFP0UuARqXT2gslcT4
# DATA S1KKE+wcJTrB4FCCupQQose0nXAWniQqm9yzp7WwwZT3osFf19+gTPVUKuWcdI/MjmZ/RTwTCk+wHI7l/6S0Ml8RcPvPvPgD8oKF
# DATA KsMKGUgtrA07+YS3pR/LAJszrGeUHYG4g/JDfNB8WrEK8rU96EQPHTxMWH2skAqSIcVYka1RaD0erQmsaNWAAsUP/l4klssgEVYi
# DATA 0J0asbE6bOf5g8GoUxs/JCBHCzqsolC+KgzMVZFZrIgwh38gvpYb9+USN/b5CUVEfTo0TJYTDB8QSarHCnpgpkv4DTHal90QbqTo
# DATA qmEWXwsVKV4Wxgw1cd3+UVNMaGXHDZUIs69b4VRCpGcA6cDOgo4H/Dsbt9a3cYYDZtcM17pcItYRMrqTmdodMhtrZTbca0U3iusE
# DATA 7AB595Ro0slf9p4SxLv9TvZwxp3z/GcVpDo/ToxLuiZblHgjRsjTdM9OYCp7mLYnI10osFXHIgRiRse445oDh+7UphZM1+QpEyga
# DATA FL+2RBhlLTQv9OJ7lkNqJuM4HFJc8CeeyERThQTd6QmvoqnCYeuKUK/grMM8PyJ44UcO72Y2BTEzBfWW3UUuzONK16m6y6lmZsac
# DATA rC6mDQtaSN3nHIC/5/Nhs3tXzBOFE4rT8W/uLsIrbe6ZEBBPTw13RJ7d3uBscvhOgdcRUZCjbFaPf8PXM+35f4oATTeEkTnK5toT
# DATA 0/eFhWjtTUzQwLybw98gQRORvcKNeRyfOelygg27Ftyd9QDiBa7mmgi1cqrLu42VZfdmmXmGw5gsXv/ocZYF5h0x6SuAhE46q1Jr
# DATA AwTjuMByz7Pf48vKOz1W51xH3Yy68JBbQ7TAnevEu9o83B9Zg+XfFZ9IoqYPSTtFQ0vooycqH+CzpyHPqFr5dljj63U2agmmcfVS
# DATA Xdho3KcU4OPyltEchM+eVlAbpXV3/NXTZ5+zZp+lpidRrVzYWWSEZD5+Nwc/ynjcsvuVED+N8eRk24Tooaf9ETeCU/mplPyDjkN1
# DATA 8vuEbO5vLIHjiUgwj6Fvn1HeLBw4p0sSEYIkETNLIhAqGz6w/Uq7GdXeAZugwAee/1jJQmJ7J7Wh5lOsvJzCwyhaEedeaGMa7oVV
# DATA OYSPJqeWHLZH5Cx6RH/X1kZHE2xqk95oTRCc2GarBTx4q1W2vkQRvdWWT0rpYJiNVJjRwfEA9SJNwWdFjEbihVFZOJBkGONRu59j
# DATA QmeCCEUepyrsNn1j/80AovCLAglUcvX2iNhqchmpSsB61YYmY/B1ArbCv48Yfp2JW0pphvLjKh8lydLePTy1HjgkC2FCg4eS/CF4
# DATA Lp3nrk2GRyq7LyISd8dVKzU8JmZCrbr1SIHHV60U1GissrwmqEFRnXqPlSuW7WMxElceXRNPNzZUlQ7Yk1XwWjoff6nGwW+dyRgj
# DATA QqleSwOKY9ZdZVdmFaNyhojusmpVxeteLyqgAioLCygXpKnNGJnR3s4eL17chgUjOa0Vje9X3NkTwl8tfM8LX/xeNhZnB5vaF0x+
# DATA kU+paSQOThgEOTrKm6hUnzo22GnTOsbhqWY1CktaZ7rqRGsXlDfnRqxlzXRGT2kXwmdVwl+BD9tkVWumtKlbnIl7apMEQz340+tA
# DATA QNnqCaPKmG1XlHh1zxpi7mVBnNmKZP7RFWCWh+JFoO8Eizf4lNLOztmsQst90RnCy6SqAH9foBKm2e7mKBy1P1DK9zadPEUujTm3
# DATA ofMpn/v5euny1kGXlxZnEiG6Xs1+UymRU1IKSbomXSO/nb1SF5ppTKlV/BZNa0bwFJ99KUv/YOncoL3gr5rmSAxgKF81Be4X9JEF
# DATA HmuimjXeiJfH3vpMBSmLfYweItYhRu1Revqyp5yyPtPmNB+9nJrawC4jZvTm2u31W62NzXevtm6v77x3Z+ttBdnkB17Hks0LMooQ
# DATA R4MdE+2W5VlS9nKAU8LwJMP0crnDSrMUVUoJ2ob03eQPZmG42sNheHgy2Svt+BP0HlNI4/FFtNhJs4jopt3SYOB5yV/M6VUK09Fw
# DATA 50GZO/26Kkmw5nP02GJ6GuHWCmr0c4HE4W78rvnrbRnV2vs9UtYhssR8mGCEPGbgr4AUrN265WKFOQZNlUeRRGNGArFfDw30Gbnj
# DATA +/Dr+rjglHF/TWZo6X80I5KDLuB0QuPam1FE05NwDsgOgoFREkgc3bRRdhjNTRAa5ptNdLWI5Zackxq4i+jMnZzJU9gRFAMipfh0
# DATA 9Qfp9M1pS0BmevlBC19mHJlRM5gZU+vzxZQLbXaB8ygCAhM+sQV8D38vD8pCbL0uzjm1VhHlh4odmD7MmOhl3SmR8JALEo2pQpyl
# DATA CJBidkyJKuYO+yKL6EqtVnrdHBobt+RFS67kPHYJhlSTfsgn5nacnUTM1KSWW5MLecB7vVSeZ1AxLYG1Rwvx7KcO0ezDi108njLA
# DATA Piv4oiUvnBt5yqIWzfH0Tvj6B9u6xBy1042L0IGIosCnMcoHpegA2ySB2S7CFZHq5tt59ESa0761gtPI+vOKZ7cydMZ8ZqJ/3E9l
# DATA K4YJKE1HSK4uRwiYSMCt2AaysbQdkhG4z08bWiWZNQLPIZidorv94WTs4OiQB1LDGF9RDGVn3Ibj90gv4zwlR8gZ4jqF+lJMiJXP
# DATA r2ibTVNYOfk1qNRcO2iuIzu1OTm9821XX+SYdUwL1WvhueUOODDqVNTqBi1GxTqC0q8Z9n3EMpwxUa4u1VoLet7i5xciKVp13Ji2
# DATA e1Sp0ixuwUrlFSWjKikGbu4ZYw30tdN7KKVbUnpaT0MaQj/kyxndMvp1nwurYKYQwmVSRWJb86IzKAkl/T7r65p+qsta7fwgpdZU
# DATA 2hCVkiPS+/V4pisUgGDg1+OOeMj7a2ui1ayNrb03n7BceC1qK8fULcInF4qVpp1Mzfdysjb+wTDz4dyiImrGfgkVVw1fytC2pTCB
# DATA WrxJp4vli3RAWVbm7IPKwv3n7sbMtXLamrlkmnjOoTOY2TQx/dhkscs1x4Pq5DqaX7FyqU3tg2TuM2swi2GT/Ff5qUEmgL9r7E3W
# DATA R/mhtGjlkmgRfW21rDMmscXloE6db81FJ61zIswprg5WeM88IM0Ylv0FuXRSIvMwak93pCaOEPSjNKyoXKvOZtOfma5ykKyLMXTd
# DATA eq+D4a5ciSgiVW5T/FkKKYCbWU9T31g6O2NHMDkDZklk5iOd9q7pNaCeVxInN59VzHleDvRAs/L6gdhLOX+o3INsH+3gpaF/c8B0
# DATA Og6a9uVRtOnZvhzel+qiofeluRgInXHUvhynEmxOj2lNgVOwiKiFV2jshd0M3S462UCFIWd1o/2B/S6yd6L7zH5oJ2ysRNIkFu+X
# DATA cOFnb5o/w13uVrGO4HibGDbOuUJnVDMHv3L9xbgF5eNgRUdMS47UdHN+qDoF6QkBzONyZSRp5TSDCBXC1HvzpuCzcQ3ou6lZnDhf
# DATA +VQ5eLalIwZ5F8tyB43FEtoV5+FqypjjGFszloe+tMXEIHFZwHLPzYwr1bm2P1cpP9GMHNDTOhyYfZ79xkQ7kIvzHylW9mN0aX46
# DATA PYNKkA5A36ezJPu0EWxoSXkWu2zjN0nsg2g6dPUVEq4GZWwqGW4pLMUEXqd4bqHffcl+VY5ZOBpJdwhrg9azWneopUCtEUWC0wXC
# DATA Z2GOFE0S4RgHaUQDs5Cqeq8AplwSlWLCpjBLU1EAmc+MA5W8z9ah+6iV4qCyaRj0XIMVfFas+iB/rQvYbL1EzMp23PAUpCmb2BvW
# DATA DX0eLpl4vRRTLaFAUm4tkDitSmZLjwsL0G6LtlKrRcNvtXCTtloyAU7UJ3vz2TlcQzgvRF0jNK7GNCZdnfF/e/5TOLyfcuRUgWvo
# DATA zDgiag4oE/L2TWT/GarEAksj6LHt03ycnaw/7I5LS84gSib/bCV5OzuVvzDJgPypM9USztPfbt+5fZOA3Pyctd9KNkiVSUnbuv2D
# DATA 3qSjcDQpE1veSPqE20LjT0bZDxm2iiM5Kah70usl2EDtG56+WvLs30289/OfM+iTgPDosLOKiwP1M46Xt+gyR6C56Qqf/wzxCi+0
# DATA Gn/1/6v/weHa7+FVC6enNjz9RtpApJWrq6v0L/zP/3fx6sqK/pueLy0tLq3+VbL4l5iACQZlQfN/9b/m/15++WU8P0AU2QlDhYtT
# DATA eLbK9si66S4C0Y6yXtbOETqPUQmWasu115ZrCws7xxj3YRekhL/J+BiuB4IolaBCApbuHmGSm+OsN6TYxWPKDH4/w7eDydHxAhXS
# DATA 8nSyc2Ozysjch1kbke+Ia0dcBdNHNC7g02PgJaF3GUYjob9BpwZ9y0YE2dCBm3Qfb1BEb+wPtBPJgX03EAz4w+xgwmgyiMaILCgj
# DATA 4y4gOvusmyggG+nOrPEcw11kdzr9CxEaJ6bz4If5f8D5f/XqlSX//C8vrvzX+f9L/C+d5Jnw1en1hQU4CPk4OUs2R938pH2j1yUt
# DATA Dv9KzikIjo51Kf2bIT2sH1CZtHxdvv3hg7FdDLmQB9k+W+LKuoXtG3c2Kd3eHUrtSujgf5+VdjlVXk4np6FyTPgxBHkDgUSBJ5VA
# DATA HpVhL4ijkvd5Q+Ibigsghw/V7GEPDyd9hnsaZZMcb8fSaPCgLIkBBa8VniR//df4T03yJjr4GnZDFCmVQmmj7sTPQMCECVob06d9
# DATA ZKU++CBxXrxOqbVvIqdeLgff5wcgC+Q1oKtHCFgBlfCcqicffOCw4nN9czlZUqOSosIY5m60Y4OzMjmdkpqQZTwt0ddJ8/VoVfS7
# DATA DDN9vrDQRkSWRM84SIf3uyiClHh3VSi9kUoOrNYAldsv1X+wu1h9rV093Du7dl7Vf6+eV1f1jxV4ce219v6e80T9vbR8/kq9Ns7y
# DATA cQlbwfnHHEDWxGHuncGhSk38EmuGMRlQioX5sZq7bycry2XEpIadgesmgMEbfZLX1T3FFwx814FD021jnsLrCqEV9g3vpek7yS6v
# DATA fJBRmEJXz4SnrdYednfwxOU1xFG82+/+aALiXvIA78EGHG8a73lyLo3X68lWlk+gbUq9mbTpwq6SKKZwHCvKpQqboz16qnL/YTYT
# DATA HM4A8W9H2f3Bgdyjh8moe3Q8zmt62XSHYZu9pM+XelpWK0yT70+lKLESoiXJwXG7f5R1riujPnEDOouYA9LB8R08VE5b1YPlxNqb
# DATA ZgZhQQumkPD5cfqQFjWsHvLexDWrJOrUNsyhxf/U+oMHJYw0W1pMLiUrV6/Af69dXaV7Dj2i6Wg0kt1arcYHSII8nbXZQRZq0Osk
# DATA R6M2DIfFMpD8YeTDAWbjwczYiNw5AbYJ1oGw6jXCZw3WFlkKVduAU3q3cfe0DzTQJ6GZO4uMPFiX9un4VCWg746EDYotqPp7LuJh
# DATA zSOvRMHsK10F790znPPzCq3EmcyeNXnn584yC7GGK6mGHGfpTJYM7rwRLluDCC/iZPUw0HVtc8PSCnbbsJjvoHXusDcYjIiA8lbo
# DATA rFECMUSdp7TtS7SY+kPoTgGFfyM5Q5TUNtpGGphWIDtPYENBwaAl9XHY0Hk5Oa9YbtBIhCpwptu9owEc2OMTGMlb2+h/RHtoCpH9
# DATA zmC0wWQpSm4RZrrfIV2jTXmDh+pAHfTa3ZP8ug2YD93ip4g7DavAPi6mCtPUme4+HgcZwB4MAI7CAYIWQlX1S8la0ukeHjIeN1lr
# DATA CHcZSM77sOMNWcX0YTmQMTyLagvXkkv15NyxkErfYOvyX+SIwXc57gV8IVeAvCe62bTvAesGpPP157yVrEad82Lo/9STY5N+Rfmx
# DATA roY9Gn1i7HlxGJ+yTv4WXM5WPfqONrWdhydxxv1Ou5U7QOxjjc0DlOOvM4GlASKtAOTbo6P7nDG9ifkm1PzwvHDtCN4J5wbYkDN3
# DATA U0ZmcsCcJZqKJpiwpMQ87xs1rupd1oy+UWN2941aPuyhXFdLETM9eeMNTEH3ejN5Fc94aLnptIdjzDqO+7GkeWNCe2sPh3VSufMQ
# DATA 87pirOWj6vAoLde4N5tH5dJZ1GwBg+gz3OU2bcyGnie4CGs313bW3lzbXm/d3bpVAQn/YSNZrsyoZ4ch5N/p9oA3bgDpaS0i8He3
# DATA 08u8Vyv8KqjvHKlSfnCcnbR55NB6qahb5VqeITb1ZnvUhi3FABv0LSwtTG9Kkd0HSNPclpCCYko62O3ADUSAb6hpW54pyVrbW1XR
# DATA GBdG0OdAboqDGjA8XSQz3b9nRgdZJGRFmLwl9rjS8ECUS/JsGiG258k4rWzffXP7xtbG5s7GndutnTtvr99u3b27cdMtvra5KY4t
# DATA lSBFx5TqttbvQpepUqMArSFHUWKOC86Rl1uEdfX8VoLprU9pStUBpGMG1LWW8VQWgXA/+xwfEaIn+pxoVJSfWDhIZFD7gnKLG5yR
# DATA ADMlrjX+1bNfk00ujhbqI1zVKO5Ozd3D7vgGeYgkS3AtWSMV5EgZqxDiV8jhko5TiaUdPuF4tQ84Kd6Z2QKV2G6oKDn5/PrCX0D/
# DATA 0zKn/8+qCp6u/1m6cnXV1/+uLL/6X/qfv5T+d5P4KLP2yiuc8hKhmhXOLUkUgfrEkbKyDkhglLxSrEBIKa+uql+oCFJ/D/IFyhyA
# DATA vm+97r4yG6EviSoyytRfaP7Tf+sEMurJODsZonzHFU5GcCXtc9irqhUdgvCyXtBVcxSLwH6wCyJ5f5OHPmtwDzvzwNEq9Fnz+/ab
# DATA t+7ceLts8nEi6myHk3F2EAtCkrBxRk7L7sj4/YRRi+j9/N5L7WVhVGKh2nZrY3tr/bslGwHegYRXeW8xoVMsw5ExJpbSjdvvrt3a
# DATA uCm3CuKmuJhoHjQyQ+GphpAtlhQMZ4s0VXCBZ/C0VD6PYtQvvvpqeVaPTE9a7+Bt9eZ6a3Nr4921nXUnkQJdTTKhJoHVFT+BlXYw
# DATA XXACH3jl6b9O/jR6IlskWthJTGS5DNBbclWgpejpD8KFmLEIKgMLb9da4E4rnVbbmL2uGPJZyf7aO6awu6ak6jGHlUp2EBmB+o2D
# DATA WF5cvUah2/fuUTIuuywG0Q5GndJBGfVhK/hIfgKXvrT8KkeP2l+V55kOju4mbopKi2eI7ddFAZ7SEZQIKK48dIxQk8lYXj6gGEmU
# DATA Ph6gnTtJZrN0dumSOCcohyuKAAr9rc6Dk2uqk7l+geRJ8dkCyrN2S83V7bV31zZurb3pHGMV4M5B03art/nNdjZGBU5ut3/bi4r3
# DATA a9NpJYg82PChujkcOj4TElFKjwc5KeT3R90OQTmkffS1LTs5I6gNVoj6vYWn7LSNyU7wVGPadn+mVf9iOZfS3bXq37Wrf485EMyf
# DATA rVp1D+gXbNTzlBV7F5p0QR4omHyzPZMUHTYbdcoToBFLNUSsbFFyslI/bFc4PRmyQMjvb97ZIjd2BuHQ/uu2Z5HVvv4Tc+5QP+xz
# DATA zAHShBcgfVSvqC64T6EKdasa0qCOIbypkeRmrzdURrBSBE+gyQwWxa1AcwDP8LfSzanfCllW/f7RJOM8WvjjcNQ+IuZDF4YrV7dK
# DATA iOrcGr3Eyx9ow+KLkBx3YC811Vh0JL7stml1v7Wzs7ktNW+t/293N7bWb6bOraN1tiOzrSuqaqD0m1t33lxHMgZsFustVMJxECbW
# DATA JuPjwUhk0kaSvgkCNZAZghL0xb/31t5db61tbvBNA+IFBQxES+mZEPja9xC+Vu9gVkxJL3bT71VBennQHnWyDv5Fbl4pnKfaIvy/
# DATA pfR6vOTmaADUei/Rs4rSkqe1xK1ODBq2x2Nv79OKkoS+hn/fYKi7HqINVHSe0Jw1qAhZwQIafVej/2K5a6hVBYlcqYZEtUbK9TzT
# DATA +rXDDAnHjDkSuHEgnzJQTH4gjvopib6wKVEX3e41uBv8g7VwZNhSDdcG7yt7kuwfjpFqH2AHWK+Aaldk8pqLCFEz6b+fN3f38AWS
# DATA Ye52iYdDb8kio6rfH3ROYTLx88tNei2mrOvdwxI+fX31EuVDwv+Uz5xJux7pl6oYenbOfakNMYHtmxNU2NaQPy/RcxCGz/U0kztZ
# DATA k7zIOEu6FIe3B8AHc0Xl2njAei3i5oCZM9PFvp0ffKA0tfT7pWYzHZBlmSx1XKiml9QrrV9Yn0Wn3hrigj6zbhXw4lxlkkjODnpw
# DATA BtXmo/2IYz9fKNHmLpWbr+vNrIzdTV42ouz19rBbZ2N4XRvDy9dh4CXpv3qqXDdxBKKaLkcGoLGCrqtmxQAetlpkKre+herz5tpo
# DATA 1D6tdXP6VxAp8vIbyrAu/9bkX/gWOv+S+xHWU451124SPsNyu4t7b7BGfO4e19PLFKqb3d3auKFCU1Rlol0HglMulbXKCtbF11dZ
# DATA uiT2YbTgfTS2/SOEstTaKSz1FbsqcrKCz/hpVDNFl0MlgTIEj4n5eTgrGOvCTAOE4m/jBVPyMU/3BVPmq62aS9eRypD/EokMUGA/
# DATA K0lcjJEDRICRSwfoCofiV5SDlbBExRJUKGRIG7aEQY+mXZaba99db228g/8N+SkSrZXoX9vJULBvj05vqkCjEoPMYLJilVeTdgQN
# DATA ucoi+OGgBwTaya+hQvj4VVmgAZRKDKMOTYeFMWMVKKU/SCP3QdNmn1hHGrl/qZSjRo2x7CVZCScN2Ysw7kF6HLKFRSovlkVY/Pe5
# DATA bPnTYv3/3/bevbmt68oT7b/5KY7leA5AAeBDDztw0A5FwTI7EskhqThuEEGBBEgiBgEEB5TE0JyKnenpdCWV1HTdP25NVXdX33vr
# DATA /q04duzYsfMVqG80ez32e5+DA4p2pzNEYhE4j/1ce+211+O36EEuW2eSDaXeQuLS+XCbCLHW3cd04hDxWeY0BOhGPXhSVJTZgCKb
# DATA EngSHod/UVRycII8T3uCNhkmqEKweiIONGJixwXVEX1aKeZrPOc6KJcJxrVcHonTBx51ugzzasIxUivSY1LSxgCviwlFAov1IPCS
# DATA C46F9CVXruKmU7mRo3lbfXWdx9OWLFD9yupqfXu79bZYsSDeUo5QPKcT2wE9oUYuwkw9acyHaxQsa4v2WvG+4MfdDujYn8CJXo4J
# DATA aR/fjJKj9pi8PyJKVyQ40KmRgxm4n+GoTgnb4AQxpzO1hiHFOAOiHUjFzvBC+A4t/rhq9CwOrHvxAHb4fE5mHoKydKOA5WDWuaQg
# DATA 4+aoGSaWN77L/SYYM4l/EixoODmC5Awp5dj51/gsX4rwJZ3iyRyYCpQEuTHkIf8VldRXjpUFyoKtYIBEgrA5i3GqxGCcnZ/LHYQ6
# DATA VHWS6DascDQ4MJzNz0tWHApj47ypgUi2UjQ/T9N3HjgsG0On0Q3Nggmy5SxGhynRdEnQMfRd/IY/56XII5sS04zeKt1zo7hmtprv
# DATA tyiB4fQlKPZLqYd4BCHuj9e3H2+CekCdNX1NEGTtMsHiFBBiyUJBxEi6kLKnpGHh5asmWfgBVZSaC7YGkp6pp6DVQU2hXP4Inqw3
# DATA cMAXtrQ80CBTz6Q2JaNGebMBYV6yZr1Z0XWrAa/UHP6Tc7hXN9bffri2uhMYZnN0MZLtTOxtE1B09AWtUM52qr4q3zHGvT2ZtIF7
# DATA ASyJTxmIuR/L5Jd2tmxjHGQhPAR2z+RNv53nWYFqRsPAgbYAJeNBT7ybFBrzuk4Y5GLRW82qCxgOxk9bDiMIeUT8oWnl3EOGX8A7
# DATA JekDyJGB1TmbeynipPRpTJkGbxFzAelU0V5V2bt7my0H+F4jpkgHSKznWBQomwR5H6LSjF8gntBMkRWpTVBnSb6Aa7vpFcf5e781
# DATA /3+O+rzyMKBs++/y8u3Xbzv23+Xb1/7/35r9d/t0sC/O3gMwFkJwCnna2J7Hw3HvsIepldtmjiNywdOJGFC+QoEPM0s9mxjWXb7C
# DATA OXKlMfZgfzDpyx8AqynekD9VNPCV2pDhwH8Za/EP6u+BgtKPfZ9b2d5ee7D+qL6+g5EPKIhAoqJx/OPCW1Vy92hEu5PmzeJb3ut4
# DATA Y75Wmf9ODHys8ggsevv9dpJE93E50lajdx2VokKMCzHEwXB8DM5IzLFSbX28+ZrHcGKNbOWjt6O/je4sLZNfJTtlQcLo3WR397W3
# DATA Xt19trhY3n22dLD77PWDZswszLPimU2PqaMtVq3z9uiYEZhHG/YIuuIbI4y46FSlfE5bAoPnkLkAIV6i27dvBc0Ts3cQ3qQeqkIq
# DATA pIcqxL3OoB2r/aRY6UPiYDZNW6dzKyCevxagOCsqWBOHgUcE9OFv23lbDyoBoAmsC6y+d9CaG1diOWDYP3EJ/oqOdSivHbhEQo5K
# DATA zM2tv6HBz8lLByrqfr/gZCYXK2bxmfSGvfkBfBPrJgbor/GkyEeJsWqB4YjplY7oLX4NDbb7iZr4K1r97i6dyzvFt3LVdwmq5+yy
# DATA 0lbVqJaXmpKMKdWgHEi0XCH1y3tyXvrSVQWm5fYiTUsllocr+E1HQJ21zur/And8pfz3orOV1n8rN2+KSwvuteI8DTskFJy9pyzA
# DATA IZWQUcRwuJEuNSMKGrHkNjMBL1ZucrNAgl0+W2rcGWAEcCVPm8XpaOVtOLLvvBMHlt9VuAHxGgX4nfXh5G3A/3GWKnjX8EhUQw6s
# DATA FngN9uUb9S8qzO5gtLh8O5qnP8bdAUCOwWws+Sm19VOz+w4tLwcPZvnmF3N/tidt12fI6MLNaKloLjZ4vGh383K0xfMJ5YnF8H1H
# DATA IoLF0Qf9IXmm2MtB+qpUVMAzMNb34yneau9uSaJc3aqv7Eyj2JI8c6TRV/tmCn0F3NJSiU2R0svNoqfGRlkSYmj23+c6S3wN+taq
# DATA /0h01/i9fs9Tid6Dd3uDw7UNZ4mmtO/x5v2VnXrr3uPt9yxNp3zltNftd5jv8Wybcyu9khCqA1ySkgISY6ZjkiJNwnLRKfgwIxMB
# DATA 6pOuBFMN6IdSshOmD/v6xk7r0cr6ygOlOlL6woz08ya7Vtd9nq1vWYxb12A9E4YwnIViQP7C7PUh+FOaDUSUMp6xgdPmTPZoKpig
# DATA YMYIklLHUvS9GrIOvFmEX0t308QTpywW0GHzDggutEGjo9JSaWn5DeWoZHteYbWhCo3KuL9pTefb2Pg3LkkvpIOvRWd6WmXmySoJ
# DATA Av4NQyxA+MfzOQ03iGWdK/UONZFyhGJjTfEX2aZZPD3jbgJKHMlgLApg0liouCl4JhXTkvJ40AsB72SP4erGo82NbUdtG+As/umO
# DATA 9bgUOSPV88Wgum/G6rU4BNPZgMECfR1uY/YQ6Zv0e841JSjiDGYsCVpesEdI4q7NEnccei5kUHQSrrKNtyVp0speIm+QrbTRDFVl
# DATA ec1yOUFsMLemhvphlwuDQigg6H7Hz4TLCtBzAd9tEAB901H34j2p7sZjBF7xrTw0p7KKplwR8oIlCOGzIAndWr4cP5ACkAYEZe7J
# DATA g8lUJC2Fog142qfFptQauHJ7iQM45grLyDVx/FE3rZU0GBiJxl30nHGUukVrA+NC0muR0HL8YEOc58CrhE+JNcHNloqNpablfC6x
# DATA 4xpVOPyBp+IN8dyN+IZBRz89GaJoQA8umhmLOvIydqSAT5akyEra9V5fvQrPC4G2qprArtIQrbjI6pXYZCtw73sRHisLWJI8RsIP
# DATA M4V9/GpczM1Y7MOhOXLUzKWqqLcZUFjIx0AZhYMq9kHUpb0qlU8Y0Yj3aktFHHxjrE0nLSYrmYSmMI0MtacLtkCTI60Zf+tq2vPr
# DATA 06g0hJaYhlNNEiq1tPZnlR5V3gr220cHFpmt2aqdtzJdXoXskR4ydDbDpjOlkMdMp/qQATaDnxt+JbZpNoRRCtpXVEBDnWGMUTkO
# DATA 9ExDvNHUnkpmcihrf5dvuUrUuRm3dSZFWRlpE1GvwZLzYRf1gazjrnBWkOJcmC446blFHkZtVJwER1C5R6SCERAn9mLQ1WLeOadO
# DATA JI8KFUH8QHJUCeNIfGEvPu4lCfr7WIvpLMbOChGOOy0OKhS6KC5xy466z2QFMn0uPd/rnMt1qO0OHLZCmB41DAFgJC04CfFZAw9O
# DATA +rSgz6j+odk6q6Ssbg4rUEcynX+HkM1qMzAKk39SJ/y1bwwg1eDpXExhDgsxzNVJd8IX8ZgkpwCdpAipdkvOwXlI20LvNvynm1Ac
# DATA Naih57GZX2J8Z2X9QT3E2PWKkpVTmyk7nHPNpz5L3D0edgBXrqPl/0uz0yxW6qS0ZHF2Ls0xJoM5XlKqNRGh+e0gIU2VdGdi0q4o
# DATA nMWLQ/xYnh1TROr0pqfvlOl9qYyGo4Ko3g0V8qTmoLefXx5uFFIOSX1eZUR0HZCoEO899inAA2Pn5HiUKJe37iABZ6J2st/rkeIb
# DATA ovQApKS2LHPS53Bb5AqQmcP478Wx56AQ2khxDbxinyRIelGCniEqs/0PKkuZxlTq4waahZ3sYVAOlubNPa1653EgMzEkNWX447fn
# DATA sihJ8ZFLdYjbDX9UGA645PLUiD9eo0KzBm5cUITakV+hE7NfqeRt6uxsveee+OXTeTYWlUlOKhTpQrLA+kFxhgyllilDx8BMjs7x
# DATA twtF2M2thlA5tuaOrr2cSpfLpSwgoCKuLQ5fB9gRynySkEYoxbFG53M7bg96ByCFcKY37WHYsJoXTN4mE3PhRViYz3DqOTUcphI1
# DATA 9SDBfcvx49UJ4RxJzCioaIpMuSo59wR2bG1JbXPdwckxgp0WJNHooWs6megm6AJtKD587bquoKA33WK4ooDIapBPyASIMwt0ZPQ7
# DATA vEBnkUWMSlPGM6WOMGUVwjTBgN5cuqdRmMsuXQ/m9Dd5qmT2QVtvKY0Y7aRbx68QB+jNoaSOMbihJ0Ju5jJnnSpCZTI4VzVNVnBG
# DATA PnujR1vuyYBU/XOzb+yhsc09Odq4ajBVdQyYt84Lfx1I4Jb/33HvkPH9rtQFMNv/79bSrdfvuPgvS8t3rv3/vo3Pq68snCTjhb3e
# DATA YAGCJkank6Ph4BZEiW2MJmXBJjinMYSOtgcaLtPDJbWgIwGL0/EKZHe69vgQ/e3mlFfg6JS88UCTAStXeuLJ3xTI+zM4Db60G6AH
# DATA HwOZCiSSDHj5TfcLNL0I5y6dwC0IRdPp0pCKHU3H+BOn67f3BNvzkRBWGQBZq9Ie4pNWzJdptaWClNW4QgFL8lQo07NUwCtbTGRL
# DATA vEpACxKwDO7mLsZ4VZ+Fp7wqQyX0q54t2dRBc3y/0cUaBP1bYCRH7THikSwrPBK8YkKSiAuwJ+q0ffJIK7tsn3DT7QEKvcHMfGMl
# DATA veHuuLbd6XgUXHcxvXJpcMo5yXQiJasTw2mw3aJkD72yCbMBSPyiwZQmbLqeMSrS7rNvKNNqhlqNm1RTqeG4szX+WwrF3CnjfI3V
# DATA cRhM9ViszBqsQvMEU5Q4OTKcpt3vCTEp0QvNDTpLOKISAy8vDZZCl1UsrQyneKnlLLWwmFgIddXSf5SSDMloB33WmS/I3jBiCHVe
# DATA GjshFsp54v76NoCsGI/4eDhZWCyl6T17h51iOfumhpKdgT/QW011+peqZUrkR07rllO0daq5ChfkVNCTMwf05PzbBT3J4UhI1wq6
# DATA 6SXbWZmJqqRdpcEkePv2LafDNe13jUP1xmIx3XqiMhWlcAuaP8qSOBlSpu4C/muQFCjMnogRAEZtr9YSh3Fn4+aUgvexFmo5hzvU
# DATA bEKyl0go4BOJUrFOGTSRYqnWxiGOuKhFZ1Z9onEYnUbrmoPdZJgtBx+IGt/e2ljfadXX7+tkfGjGfYLtFK8Vz90WDbhKr03KRgYi
# DATA XcuIEkT7w+XZ4JwTdJh0ebwvwVEBbV5IZhiUX7DaSdW8Gt1HliEx0RL2/Wrvj4dJEmGGAhXsrULYJkMEPN9H30rM/MmF/QRg+OGW
# DATA fIVjbQmDQFynIJi9Lgi+5MvZIXz09vFe7/BkeJJwXC5H0SbsyQxvSQ2lORgQII838HnjWo3pkQLew4djhuQvGLH4BaOcmecs7YPt
# DATA Q2pqkBODu7FynLHcVMlmohsVmLeQlUUFHusFL2lZjW7GwjoIoxLYrteqF8xD3Z4w9wnHhHrqb73KxHQp5CtVCbAuAM16ko7dFWTd
# DATA amFafWTPUgmnnnicMjFYZY1s0oT334I0AJbfvVgtJ/2JVgImXQJWFM3URmqNXkdmNK7FTKAHuKA5BJs1zDBoSZ3fRzBtVdTw6QAN
# DATA flhkZcwPVcmlZrFJeR6P9seV3nChP5yAH/WCDhf24GAsJxdjEIiUoa4pMzvuCgGkx+cou1EL1KjykvL8qdp9QU2ael2JCH4jrZBn
# DATA //b5dOqDwvPvn+g2pn+4emY9xVPpftI9Bge10BnWiSAveOADEo9AnhvVBRU4T4HkUIdvHJZ3YCKhBh5eIGDXzRBUp50OborOKgPi
# DATA l2pVKM3yeGBvDHoKo5lrfcF/Om2suCp7lNH8ovICJ6gQCDYWYjfkuURppGbgboif7poUlwqNeeOlJhnCahQ7vt8eQRax1vBkMjqR
# DATA FyeEO1VbemNRMU3uJ3ULFKF6gIzUohzjT+KvdaaAqg1bG9CwzMEUxSM8RTJGJnw9QfmXgVCSyZB+IhyKBENBiJdzsLswdIrhbUqJ
# DATA Z9D3C1tN2Rkx3skA4um2EwLuL9gJj2LI73ayfxQZJwZICPni5xcfA05SdPH1i49efIhZJCHp5McvfgE5IaOLj2VGydiBmgcX+vcH
# DATA glVEB/029pgRnD7ETL4sdfDLEvoJgZk+wWr/cPE5wDdRLU4iSr8uyBQC7jdDgD0Z9CBjsajQgIeKLj4T7/8Z01v+E4CY+2WstgcM
# DATA MQogRlLG4YZ22t1jNI/FfAHhrEz8qU9DZTKPaLOrk6Hqwfe/wNTHP8fEmx8B2pUYmXC+T3EjMNBFZ2YVNaJdFoiRMhQS/ZMhgyhA
# DATA kCXdUsfh3kASkbwEhMZwXCb4lhyAz9Oa+pvIJJ2L57GbI1QeKPwss4WD+OJ/UQZoMRyfXDyXtRXO1JI7LzK5fIYIX9CwX2Km6OcA
# DATA jF+iVn0SnXnL97wKF6H/55XITEPNgPaCqn8lCoSXARkMEp6++Mh2xtWLSzALzaXQSQQYToEwelDFYrpmebEgPqSM46wVCgoBQ6+v
# DATA wcPy9HPtwf6RfWLk0YbZLcDwPsessZBZ+/fT0dFSCN1SoTVcf5mR1SQZ92xzR9KDYdAajoUdQFJsmqOgHpU6NBnaCDcKRctU56nX
# DATA 7O7/31ba2z8qDvRSA8HUoSCtSpHsDqNZ0bovswonqPd0dkWHlRiFaKIhBbrWw4rtDrJ043Ag0JMcDoK4HKMrayMuH/CbcK/YbEqs
# DATA ELZeUJxSi6yBDI2FykK+RAbeFnkhqizYnOs0tD+Lyvrd7qhGyNzwVaNYmYtEGx5CWRYgkk7/mksFqtat54VEshaHKZmFP5IWPB2v
# DATA 5IdowQrzFitKT/ysmjH9pLpUtSQ+l8Yzg6cwdUrNZy7FubQgG1taIoJhCLR4nkhSCh/l8mBYRtXACNMVqGsAEYZ8CPO50uUDcE3E
# DATA PYs9RGCGQexyjRWOGDfn+OZZrtlO6A2edVLX7D+Llfo7Xpy0SdqrNZDQJI/AMmdi4iMX1WRerFCuA9hNbTT8aRDzllcsWOwqHUHx
# DATA 8IW92oquyjwAoMZfm9ajDc4035RHKusuuvrFeye9Pgg/2t1Pvz0jHJitwXMBwaZDtOmKSUst63QK7ltKeyi5N6yoY51UYZch25go
# DATA P3AKPJ+z3LdwIg0eVfQ9txDeEnTT0myKmQel5bRyMtnHKT+AK4X4tfdeO36ts/PaO689em3778m3Lej11ai+wYqmGVyzEPEhkh5h
# DATA 4JBFUai41mgc2aWCRo8EDCOINTgmpciC1q/KRQhRyWYwZzVSpHY+53uEYONKqgXFuSxHMmo3kb50Jsv3pjRX2O/SL+Z3UmtjjZS6
# DATA aoyWXYeRPM9cfE/bSWtM8JyiQK0Ck7ieRq4EdTBvYaiCw2TpFFcut+mAVi7/9KSH6XPVeEtm6QY1meVqxqcbEGDsFmKmPjmaJRnM
# DATA 2dSo2P21EEZTYUs5IIOtE4MnBCKmfcqNJBK6/cqNvVMyUh4YuLBSyPVWKZv7TXxL1hq0qo7zstkYE3LWx8o0m+OgZab4RaYQjO1G
# DATA pYtNs54E8GFDJhDHYVWW6ipiggy8ESyxacYSdMRwj/rtfcHEADAp/s53HG+/XH1PaZqZ/8oERw6MOelSFTYyz6uhoKmmq3q0oEF2
# DATA Gpr56lS3VmOsHL6iCglgmHhLbYok76myUuT0gBJPi+E6SWhzqtwm+YscGm8coAe9SYsbLTm4MbU0RL7kXgzNrAkf6IwbGjbEU0+C
# DATA YmrJFsqxGUXvkKcKejXangxHI0RJO5RItAldqkQrkWRemEirl4g2c3ZZtCyJs3iEoLXSnUqM4DM0Ad+/V/HmlhqtNG4o93a6kpOL
# DATA H1KGCsAQzwvKKHcogNhkqqhnbdDr6HEDBzh/EzCXu/G673faQl0NBP0U7i4WwwHbgV1Jde2S+5JVxZVuRe6WRyN25odfHXXbfYze
# DATA zt6l3sHHzCvwyEkSdmfOt+ORIZEbAOpa4lsxXTl17Qlp5aeZb9Bhm0w+gBeXvm14G4YWsLEM5KrTnXr58PQvSrMKxyDWrSK4Pig5
# DATA vgLlHmm/vuYz1meo2suVT3KKyiQO2yr3xNJ9PzRNcu5rYm0O5KhjQF7m/MmZJxV7R5zbSFku+FAnbdKcQfr3qcdJnZvgxS9B1xiZ
# DATA mtGLL178Irr4PZw58RLnIgiOACpACst50NYDqquPUGv85cXXoK0ExfGfQGX8NarLP+EO/HammUnRTORg3+E9uNVvn0IGD1LOXL1O
# DATA hTnH/Lw8W+gt+m0OXAl16dwWanzRwdR64XfLLyclTkAWwVC0atulTTb/lqpRee2gHee48R+4Y5G3PykK4WhZUJBb4wQzB0ln5crK
# DATA +PAE2Nkm3ilII6foe63VEttGq1U03gQTY6vNrxRipeUnmH9Qh9SATJL9IScCSIS4Ii1mqK+UcgRpPbv9Dmk5KWyLxCc2y8IvsvqR
# DATA jY01X4R1g+Y4aWdHFhurAKcyHFHgp8wJg5ZnFJvQPocJWE7GfVPjF+xeGRUH2MqMQSiXMWwGov9OR92aShiGBsWafAf/wFuJPlXC
# DATA r4phnBScVI1dmsxM7+CwlEz3CIsD4EPk9CV2c0e6w5uG9dv2m0CKlseocBt5Tg05nKbe5UP4Kk2XJUvhdRwzFSDJxoJF8L81bn8P
# DATA XXO5eNd7xNs4XQMdbZRfoYFKsP2Z+GxQWU0d0txGPZiqqQbJiFrf0N1qZk0tJ180eZq120i1v/kwFU0HOvzOJzn8bhkA8Io6S+Av
# DATA ZQpQSn5NPS2xSsC8LyathXaPVgspoNUCptJqxQHXU2I3qV6SKjPHD7qn0/NygBmh66C/jsHNKL74N9zKP6XdO6dByLJCgl35zShg
# DATA MmWVc4kMo5yjCNNqw47+9YvfQiVQGBlUYZP/I5QO9VciQYnPuTWQGAmr/hjf/RAteSjDCZkARbpSJF77kBItga78H42c4diyz4F2
# DATA 0ZaFdQICLZw2axCeQU4DBimeUkqkwtJfRwDXVcZ/4UH1yuHfs+O/lhbvLN1x838vLy+/fh3/9R8b/7WlYd4xUUd3TAgcpN334r+S
# DATA N8XmJJjlXm8CqbikkwNLe0m+GDAfNV5mT2yxf0IYKf7yEWGYffEvPj5sJjMytjEc16mx+LVuSyV2KxnOe6bUVLK84Fle7gFgRW9y
# DATA SgbcqgX5bMe4F+LdxbjykyE40EP0NBxk3pc+7eTRbqoVY8OhSNpdi0WNbGTFyTeqy7ebCld6fzgGBFUNA4RB6NqjldK6GXAICl/V
# DATA szYlsRQ/6aVMAFIzIwzjGmzVH6xt72y9F9v4TiayE5V72B/uFeJ5ie1qeSZLj5BAxbNUbngMWIKaHTwu64Nkk6jVCUxwnrS5D6D+
# DATA 1Y2t+35CZigpE4pWzZnviEnu8oGpM6Bx51Q/4JJ2pZFO9up6YECDoqwREeJj7po0s0nKMFnRdNBdr6fBjOLkCvy0/aRbDtpDCa4D
# DATA HgSgfV5iwQY+FuwJ8gQ10c4Ny789ILwuOMqc5+mjFthfqqPZRwHODTHo/RQhpAysV6RgCASAwgxJHx818xbZhEt2CgvFkl4Jw1ia
# DATA NL2zsQHwle8hUW/bblFUhozb5eOojUGGW2i7U0Yfc+1iPTyIyIeU9P7HaBtg7i3DUMSBr/usvS8pViatIzbsAIJnLQRF9C3HuQzZ
# DATA kXk9xNs4zPDcqDt9ldhgocbTAerQ1U+FsE5rjnWYkryBlfawlozirRXlVWu6FJSMBRcXzz3+hS8HozMMpX+vkxjWC8uokGLBkPEP
# DATA RTtAYSAoOaHUG3dlOHMgj327fABBw2dLy6W7t8/jsGMilJSXha9urO+srK3XtwCzs76+s2FvJIqQZzGizEMDyIVfDA/p6fQBX4zH
# DATA 8Clhu+kJWEjheBgM2hsuZD4Y0o+rWJEpVcwSUnLuR8WivIHMyuJaRrxFipVD744zBMsEwmLAS58G1FChyDgCg1C1PsqYilwxPkF4
# DATA IKPICuS2E8TgxyU1VHFNM4bTMRwEFCJSD1LMAfRsjju3yN+PyLVMBYzHITS5YB/ZiTHF43kuBGeDHibsBQB/WMxPzoPAgnrRBlT+
# DATA YcuPmTLFiU0O4Fj7OVSy0Xg4NZ7YbFQWmmAvJRppgwwO81gPdzUlWjHoZE0jldIPL5VoqgHT29oUpAPm2QEgkySr66niNcq4DnCZ
# DATA U/cwqchcqPHAVAL7EISYl4Ul7/akUMzCSsybMqUQyplixprSyJDvPVz2nl9aXFwsFrPhE7MHaONdsYWEcyWHvH9z5CYu5gR5J2bX
# DATA sOXApuVqyGG6QiBAh7BzV8qgIuamJkvOpZ4NyTBzcw/rD1ZWSbakNOfb3/D+l3cLlBgKbO/AQF0UUy0gBe5KSnY5ndk1x27lj4QE
# DATA CD4ZjfCwPKURaS2lpZDaQhuwdmpLZw03LSosisOuoaxpjbtC7IOzgnSNqEp3ROk0ke2BV/Sle40XoPzDpkAUpAf+O75jysaL0V5g
# DATA TsY9M6su7dphwCFkZKrLEeGsFFgt05hHmNFSouDwZg0vY4ZhGJ46aWnRciDwuKhMOQVpDaajg5xUqmI71KnoJ8oJPKC2tDyqKHe7
# DATA etkDyjd8OLnMweSqDyVuKPyB9texhHljoZDPmunTs9YxMKzSgJ8CQySKyoExYJOz/vWK04owPI+WBXwHnWnNU2uAau51TDwufbeY
# DATA L1I9yOPz+Z5dIiLd5KCOYhI3C3t9psj4MMbOoszTlGknDu+0McNJI/8pw/Lzbvj5aGY8ffgnDxhT46fDzyivAJ0mwoDblzlKGN7h
# DATA Sss4Lkw9XDjnzhxHi5c8VlzqSJH3OJHzKHF1x4jMw8EVnDFmP1+k+P1p8pjLeRLJfwoJoISYSBL6yIH5L1zdtHbkEjcFK00T3MH3
# DATA rdtJVpU4hqrMKXLl+dVCWJTU8Moma1QLks+6rkimYm39kFoSXHXzTWlNa6ZyyX0OzgjLJ9IfCvOPZokXSE2P1h5sreysbay3tjce
# DATA b63WYyvQVnoncfjRiCBuNFMXc6ufp0vufJncfgRpNggWyjJa4u4GhWs9Oj9pmwX5okfpr9RycO2UAcDlpNK/PVrbfrSys/qOb0EE
# DATA 3TrXL/gyEjdtMNLlimaHEGHzz757oWRMPdRR8yBZoAZ5TkRXO7a+yLpRB9rSphkL68jP6EYvmanRUwShZZSCcJbyCK10qr1v09OU
# DATA WSflZaJzGLh9qXoyjmOByi5z6mqAxG1kRK5v1e/H6bileQ5NLhJOnlHbrm/9cE2twldRoEgisf+j2atMyFDS8kW7eQJxcGIIor3x
# DATA 8GmCyuvRySSpzHmSTSMQuTQfWjhNL51kSMM6PTP1JUz4rkCQsldJLYy4IHPmMUBzS8jkQAS0JHyk1TQQD+OgqXuSE9lWZ9xr8HrC
# DATA lrJgJX8TZIu5ADhXwJwvqaThihiDXHNyxrqu9QCaRz+a5vbAbcW0zlkUufLo3tqDxxuPt2lKdla2HtR34tlyBBp914kCF2UgvMe7
# DATA nFxbKDhQETGG6FUDIXrKE0BbkfgSnv3OlY/MCQjCQhTg+gYnx3tKnYEWa+QjEQOjMQYb1P6mghWRiOCj7hhwFBLEFELEMVyUGMUG
# DATA GiNltgaPI8y2rURybAHXnVsr8Z9EGWFZAq9CG2EsK8+uaFTGTD5XQBiMkAnKVhGyqgTUnuyPjKdg1vYgX+bgUMP2borpE+dvXFsw
# DATA udAifggaxV8Thg62DHOispJ+ALy/dKMzwCmhRhMClLOLNCXgZ+/goIvqmbVNXfoxBFwCWGfUxnZWonXcIYQ4B3TcHhjuipAjtAtw
# DATA hUEm4ciQzvrW2hdveU9FxTM0EOkVTFMfSIHUOl0wF+E90hE6jJvo4VlTT/qig37MbKHxaioP4wLOlM8j6wSUw6Oz+HSpXqgTJr3z
# DATA A8/SjvlTAamUDmC61uP8agToV6MdwSfVhMACIycfyVfl9MF+9aSLrHecHPVGgFg7ILgjedDqMP6kZ1kK7RbmqAb3DP1AaOfIifXl
# DATA Gw8CGd4hjqIN8bytyRCpxSCFnGYCvSgugTQ6l4LjqWw/bOypuNYflfw9nJI+LaF9jfy0jCvDsWOrVG15ZUb7kluUI2drRPB0kNEU
# DATA z8JiMYvXBQVRZpiSuouQXfgS3nVEeQHI/WnA+HzRhtnxM5uZWSWIgumyGR1Klwr0h7KjUqvMXMl2TFIef2KA7EE+DXmjyNvX9E18
# DATA CXFP90KKedIRznDdNfcoKYn4c5kVZu+e41z0FwaapFoylm1OK8hLmdq40ktE+RPIDFvA6ShlOnW6liHpYe5vrv6hxzuke2lKpTQL
# DATA 170l5IeZk1+t4fpqHLpS2kCvhCrWYph0jiihSTbgyztty5deooazmWfc0FAMFrHaKDFcThB7xpBwvZdQtWY4eaYjK2BqXf0gXwYP
# DATA EZn52O497znBFk3feab6k+TyItG9LKkGxSeD9pN2r9/eI5CVOE0ffSXHyXQ1NbULkydSA2MOzhaX9obDvumfro4kGeVR9HKV+tmo
# DATA igNe0/Ffx1J1M/WtrGK1/08q2Z8HQFLVKbrdOWVIGAWyvCwxTQCsgXPu4hZxPBT8bjjo7WNWbn6eILuOANDSe+h7qogQiFZ4ucy8
# DATA VGw/f/t06Hj2b3XRwKvv+wumqKWNsX4aCMlGrvDez1iZUJqDVhKExk/pklWO3w573Wc0w0buyGLHGgtUQmFkqldX7r+nfIR4V7UU
# DATA 2CqcXOusdYS5Fu4Q58CE1+4alyQ36w/FcTq/vnpjs07WEFttnU/PrtEerBbL1qa0iAKWsyQTQH2whRNHImnaFWIQPtUnkSGwUixA
# DATA bPYo3iwtLirEif1hfzgOFGvaiQ2Sy2qragWDVSh0i0Ab5YRJnU/RF7X80XylxjNuClqSK0mqUkEX5i5tqPom4sRCmj7Q4MnZVeCm
# DATA aLSdQCgKoCv2JuI5VgcCFBWYELsj0Phg5lKp7JsmH/zFYsDa0K8awzSE6moaVQJHLvnwVDsLmzlAW7C9tv5Awrei5l7p+0xSZHXX
# DATA BsYxguWq0+6DkYjFTzANIqIkzhOHtSSVSGp1J0ftiaFXgKnnEjFmFKiAVBKHoApDPcPk6bAsCUJndJS2lrZMhoMkUWFcy07nFKGa
# DATA U3UFcFZalY+RqCJa1SKIsxqAYIp7sZRXaQasLlEomzqU28GFhghA201XZbhPkJ+feZZtrtF2lUH3JtnKQDihdU+rAmjZOGKTeaQW
# DATA 64kWWs09hIqjYXS2O6DVjNl5eUy882T11uLS4u7g3Mw6fjwUh1JKrkSdbXC3mtSUJ4L8j62xwwUJintOUGT6ypYwWx+78lIBgNzC
# DATA OyLoWOPUBET8PIPQ4BsECsgDZpeK5M7lLnQn+wv43IImEFLRATlQF4tmihhFNfo7uK5Qt+wp1PDHGEwseFdNpgGGyuW8aHarSpRT
# DATA fiVEpimBV7oUzvkBjXwDdoy2TiknGYOsj/yWicy6UELSonTn50UnSxa/aR1mMDdS+1h6Q5mMK5C9O4WDvbOy3bpf36yv36+v70h+
# DATA JrU5OSCj0zLUU256I2qwHEY7DmepnwGrWJ1VZ4AhduGGmzpKFadLT1XV0P7WeRuFHGEn7T6jY9F2DtiQgnsPxZlTHODeZI8luUtG
# DATA YoRMf/VX7QweEUsQ0TFkKiPlSgLHAMHI24PIGETch7XSWPEJaHUTT4AHymmqYeQhMucBRh2KaaYWIwUaKCUeDOPZEZY1rE/2a/mf
# DATA nw7HnPqmDchsQ67RvpsakptPDXiJ2F5y+G/3W9QANyLXaFaRLDjqt/JQdPIoqRJVoH1KiK8O780qTp9Xz4AqqmZsLq8zHZQLT5wX
# DATA Q+vnnP3BADW0Y8Fa/8dD3KaSSG7IW82OMZegA3VSMNCLwqBeDi5uyurIIGWJm4tJQ2OVwbvbYkctF7lPzYOK1SDPr0570vWIMNic
# DATA kD+ZyXc14CGX6hnjvEkParH94efz8by3Fc5YDqWvwuMDhoz7BfLOnYPizXRrAeov5jI8btUfbYizO2oVVjfW317belR3wDfsxV11
# DATA XMdpvdt7tP2GowQ9CMtBIe9wzFbpIWU0raWs5Fdp2+Q0l5kQFG6L1MsofktDuLzKuTMPuyltJON6zqqMxmnWUEwHADWelyynmJlY
# DATA xRk+z585ZWkEY2VV1lhLaAHQSOc8FQu5eNxWF4qpcbVcYoCU/LZD9lqQJZCwTQo3boNByBdym8FRB71HFjH7G7neqtjrNA0r1dgj
# DATA SwZXMoErCCxFIWiillvuA1JfzOr9AK4qBO0QAw1z82l4q8G1bLKQWYZiyvp25YsZarHG0SnHBQhOEU0CVRhPnQzooO3FbtBhxkYv
# DATA 4EAiz+AVjKTK7CX3lPNNoNXBsVGn+1yFIzGmKrZmh8bNDMkwYXOzIXNhJF2YXDOUQFO9soiALrGT0+lUbv0Gp6x6ab8UY6zKt21o
# DATA pDQwDi0R55TGba8pVy5XJPqSCGCmz78vqhfteljRZOLJS693WYwRBxBC2FGQV9YzptJCy+umayhlizKjjtPmssScWiuUN9tJwo6j
# DATA kiAYLBAPPPviN4y0+I36HMQT3JfGgURMg86mrdTJGf7JXkyt55GTyy+jOOvEuq7ZMtsW21yt4I58q0LGf0emK7NoNkR/x24oCDmO
# DATA DZ5oOrG2GL5jjQNco4gwiL9Kej/rRn8b3b1z59bdWbzR6+s/NGQh7ZQKnhw9UET3C+P4x4Ew8FrBCA0oN2/uVrJ/F79DGU2y9HUQ
# DATA S1J55CEmKYfNmuWwaU6T46Bpb16UMY3oWuYDW328vdPafnxve3VrbRNDhLbqj7fr3DdQh1DRgnHsDpRF7+XCYcju6YTAmPHsHJdk
# DATA yez240UtFctLfnrn/7RmmhyqRZrGcC66oF0ly8bOEBMaSNM8wGQOtLU60VJhmOjdgPGijOGiA4kOtWNvX9fnj4JfXy6KOt8pMyVA
# DATA LmVsfEQObkxDNqTZ4AY0HQhKeyVYYVA5kTSm9ESckdfrq7yQ/+vjtS33tJzWBs/5AKamkwesw9b3z5y1kF4L5izMFPi05Dd/Jo5a
# DATA VdVmPHgFEmnZJ8YU9JBgDpfz84ycaqmTCsmccywcz3lMDpYQOLrjSYt5bYsZa+JHJhO7KL1EskHXmpM+8J55wGU25/7L/pbQYAJq
# DATA Grl4lIeA60wmx+MxDcQPqTQk+gA2vJ+0OvAeL5b7G++ui4V/v96693Bj9Qf1+2K0xE4HwjqWCv7zYDrGH3MunYdye+r7adk9UyjG
# DATA pwudVk9u7u57gUczU/jRNqgf5o2gmJ4hbiZPQJTGzNVMA1QsuV1RzTRSzPEGe5mcgWmlhzJH0smWO4X203yJpvLY8/6CbHjZqzvH
# DATA Iv4mrFqXt1LNbA/Lsmp9Q1kJX4W9mDKeJl0xi+JL//RNPPQZ4UQyGibpQnw23R32+1BfRA4Flbn/9DafkEXr6myJV28dvKR18mps
# DATA idb2f+W2L3/rnZ8vnMWuKUwiZU/bnZBl+kKNPnKBc8Y0i1r+bJWXt71dwq6QaSn7xvN4BZ0ipyWeNJ0iZ7NfzW4XexlzTW6jhZ9V
# DATA L0P97odU+AYEy15m38sywHHhyrCG5eR/Pc1YONOAp5gYDTj5lzCeXc6MJDMFci1OxuXMvHtXYR+6bE6+a9tShm3p205YmMrozHyF
# DATA RFcnY1vD6Aj6OvYvBcWTnkrF7+HwC+kd4mopC251RR1/aLidh2wH/okEwSCUjpRcYmvklDJ8dlqLJbBJPB25JCdcCeNShDAp5q7q
# DATA zJhr6Dkk0jJk2DAyOaKOgRHb41BpD/aPhuPpTpz317bqq4BggT4k9UebO+/pOMqehAeYwZZhWWWUVCchJYzOCJEfAeKKBigr1vMS
# DATA bUZbCTjtqhgZRTrKBzdfKMzWxo+MQokkjfB2GascDhy221LTXu2yp255aR3deLSy5qkq0W6dH8GVNOm9/oTOSX2Ina6JAiqMJy0P
# DATA njyLaNWQMyrjfNGiZkwRA4/6pzDyM8fm9JOrbkXmzEn0BTFzfyeoo1X/0dr2znbsLUVS3TCrSVe9EPuz9C69A6v7PpWbHr8rOqZm
# DATA 3GWeGLXH+0e9J10+2XJZ6HYbDQf73TdlAnpDnfZqdDJA4ISurrEHWWPaA47D6IIxhRLH7I1h2WsnX64vTSWjGjaji7VRdC4djccW
# DATA skESnCvA9kzoiEAxl0XWcpEqcJ+Qg7Ygj/AnljOYfj676yWC42oN3zdGQr+8fyReLOB7xQwMcCuVm3iEtw6tvw8o6mtHk8mouqCB
# DATA 3qu3FinULfQwTLNcBpWxhgkO6ZB8C3XJbLcFSHNmx+8a0YlV8KwSNJ+UwS9z1KXgTCGmovqkGjUsdxBVVdFRvMcjxAUSzx/ES8uv
# DATA VxbF/5aqZ3D1HENkXE09MR1448wBiyBxqzwe9tPcS9yShoeHFNh8FnfGPUxHTEbKstQBDUdSf3gWH7eflcH0Dg8tLR6TDvJZmfsb
# DATA 34rP3Qoo5nT/qLv/PpYwEWMHXY1XH91H6VJQHfJU/PegC0gKN3je9WDAKCygsVXIygtU5o1iRXCfQWFc+1sZbo4pUceV4ftvLVaX
# DATA isXKPgIzFIrOE+IWIyeIAoVEA02/g0yeA5v1BcHbgEuJC0vLFIw6nrRG3XFvCJ508fJiEp+fp22uMOINOVniGDcV2AOOdvTVtlCf
# DATA ySB3z4mIpsWfZ4qO103j7cBtG1+WwRIMwaBSZ1tqE7I/W2+cqTdEK87VW9AkyJ4Dk6X9DbkLXIBumitbpClrrYWk46qkmH25uLOi
# DATA 10HDwC4jzywmQBery5Wlpcp3hYgy6g26cQ6moAyeMDoPNu7X7z1+AA8fi+Hrwbltsj+qLcY4ipIfxG8sVt9Ahnf79q2q+M/4unDS
# DATA GSEVy4i4EL/Rw4Q+YdVQZFp1PFQyZRnCYKsL8K++RiNTXWA9sOW9TmMmm0AjpUuSZGGWg9fOp/FkEqbKUpgShwVXvf/NuN853Mv2
# DATA L64imErBpxTHhO1GAfjzEuhe0YKsoC/nLwHTk+oRaGrUMpWhqXr/HBrUznSNgjyc2brNoCIqt03s3I1sImRRG1KO0Z4xeXmVd/px
# DATA gqBCMqlvZWV8eAKrdRPvFCT0HSgMWi0xe61W0XizIui71eZXCrGKcAeaJdTlWiNW+vSyhoEmkBZ0748JymfChx7WZGj7y8m4q/hy
# DATA +WTc5zt8GigDMDnuYCBWqb1b+VPiUUXQC8NH4EmyzEGryLxOkm4Z+I7+RSWRbORiHsitMITZ0MwYmXIZyFc8DVG4tU1UgUkHGEO6
# DATA NJ3sbQeiGCV6RA5MTbhrDZE9HrrHsq+9YzsNKRX1DMtkqwp1jgwoJthDuIMghmrXY3EnQZM+Pot/4OlEI07Br4oNphCkFBdlAr3W
# DATA OifHo6QQBBjHcknDgV8NPHP8bfLJ7iAR5NVqJ/u9HkNMsyzfz2phN7YUv2h0x4dJySZmAF3B9HVyzMXg6SvwcpLnUtOIVYucFpRs
# DATA bRf4YqLmym1PUc2FetWx4Omhl0Dx04aYzwv4XVno6KVUp8lAp6bMBS7rDOqQAGCqtZeZcJdnZNTngje7o2To22i8WTlyiVYZbCuj
# DATA QQZesNsWuHj5ijWHNAFMwh7oOUeBfxmEmdkOyd3d3kvd9Wy1GosGlbBuUwxfZqXKMgYSNB4xnlcD9M9COjwS68oJ58BQi2d3V26K
# DATA RuZkVvh7E4tOm528CzG7Wr0BVx3RF0wX2VXPzoimNcXa8T0QfeUMndKsYvo6IfdKSm0PMW2WH2Vwsy2eX2Lt6O3ZB07y7BJ+L9Rw
# DATA ShNFY7GZXaEhAqSdLQ1yl37zVzFbWvxyu6pRjdLmSZZsWsolwlY2yWnMLSHqioa10GzUamGTWi1Yh60WtwjmOOkdDk4QWLEAX9v9
# DATA yvbag5361qNSpH+/83jTTDRP1+lPgQooRZyKZb4lTmKnWtfi+7+Q7D13aedPEhe2TxNBq3WoRbtygoZl+KQ7GncPes8y/D9tqF4r
# DATA Ta8CNcyVGDPQPHEUTjAjuov2nC7ViBZd/HN08ecXP7/49OIPF1+Jf/8YvfjwxUfiwnPx8/MX/+Pi0wiuv/hIPHbx9cUnF19cfPni
# DATA Ny/+UTwK938bXXwBd57jy19efF6JLv5f8cxzUdznLz6Ct59ffALlv/jQei6C/0PFn198fPFcPPnVi19B5f9dPPLHiy+jlc21srj6
# DATA tSgLanr+JrTrFy/+CQoS1z8W338jfj0XLXAa/BwbLMq/+OziT/gyFlBxT9mkw11ZXa1vb7feXll7yAPyb6Ksr0WjPhV/v4DScvWb
# DATA K/0zvvxH8TxVGpnFvfg1jsg7Ozub22U9LqVIPP419uIXosiv+PuvxXV67UNR4W/Co/ccRi8yB8oZjhe/kh34s/j5oXgKpuhfxMDR
# DATA Y9DYL1TzrTF78StvzNBlvfW2GKvWI4jtuQcGo7UfruzUcej+v5TJww6Kdv8Bfspp/wpGQFwEynsO/SUrC3YOGoGXjE4u3l1cFE3/
# DATA f2SxcsTx93PRcNFjr8HSIKkbjg11SPTri9+9+JWYW6LBWcgywubhoOFg/olb9Tvs76fi69Ld6Ae9e6kN0/EBgXalLZ3fiS+fQTt/
# DATA IZ77vIR3sfovgTA/l7+f8zAiAVYj0G8n1QX2Oew+ax+P+ugN6DUOKZSbZjGL/4tqEK0SpPp7IB67ZVjZp2I0f4EVfygexrLEvPGr
# DATA X/J0ffni10DpbgFIo3/Gnvz64jNRzB9xJNonk6HZyvN0pizZILpQaQ4t5IeLfxUlwzQ9F1zic49xBFYKT+ZnSIGwEn+ZsazF1/8Z
# DATA XfxBzMnPkba/xJn4Qjz1lSCfzy9+j3eo7t8AOxNlfYHTK6lMcLVfiSJFE+CuuCeI8qMKbBp/c/35y/tM+kIGOv1m61gUn7u3b+Nf
# DATA 8XH+Li/fXrorr/H115eW7/5NtPhtDMAJqN5Elf+Hzv+NGzdWu+MJhWJ3I3ZSAimc88pq4zfpFrtPoy1piZOOXhQmgUHbvWM8z0pt
# DATA sPxNBZEuT16D85P8PkzmMI4IrDn93l7El+FwIR8Zq8K0SKmunKqvgoWO4HwxRwWydCwLpLN0yTJstehiUorwRMNKbnEUGCRJvzAP
# DATA B4MSgpxyWO5Bu9eHcxsz6VosJJFPgUcKXvdz5IeSF27WxUEAOK/guZ+/+O/MbYFVM69keQyEBdw4voYHxc5IIpslw32OzFZU8REU
# DATA JZ76Arf257GLTG8I3KLzhUbMPQE/ROgLJHKE1Gg16JI4rLVHE+jN8GQCF8niqFCt7xhuL4gjTnaB/WEnK4ucM0IBJO0KYVxJZ0ZN
# DATA ga1RuzcuHA2TCcN56FslSh5kTl1Si5U/IHlfyTfZ3iLeBt+03hOKEMLDqlFkkdU1omADMR/Pc9ardow9OLHtI16i2JlHFDWJv+Pd
# DATA we54dzGeqqKlAwsKPkAkvEVL+VKIFBEKcyA8gjjN4qOQPfC88PmLfwBiAAHzY3xFUImfZ3pkIElAr3wIgKXF5dvRPP6Z2uB/92mP
# DATA RQOmYNV4EEFk40XfylLsREnuc1O0FDLHL0G4jB717qlUf1vddgc9oaJk6LIjmPruT0/APQacw8GF9iRhzFqJYgy2D6ChiiKAFhG6
# DATA mGP8Bl6c4iqpJvZOQeFfVBNtXaVgFuYD8bM7i99FY9xgCH4O8A19M7oDNKm8cfc2Otggo1DVyl5tiFK2tx/KaJMk6mDGKsQ07SWI
# DATA SQC+QhPGzX9TLBNQE4mJHPysOx7KrAYUXMLP04pVCav24s6wmxC+gblsYukIObUnsHbEL7347L7kDDY2UXk8ThkkI5AYPwG2CFTk
# DATA yOa/h7UAtEUnuufZrptXUb7iAzAOuMoDe0XB4kJ6zNAWYt2TQbu2vecq5+rl52mGubLPwHAOAgmfzplw1P0YdiljRAU3EFee4xHo
# DATA uXc2ycEpv5VWcEIpkiWSPpEAiA9gELTkB/5NW+TPpIHr1QjmScIwJNHecHIUbW2v4IKtr97fXnlTbFCcIucYXATx7vGwc9LvIWaO
# DATA wa5GJ3v93j4gGntEIG4JNmbRQ4jfMDMLlDSSr4tbkp5GbUh1QubfJKnKMiW/1A7HRuNeqTmVZK7Kf/N0EXrfgO1ATMPXQvb5CIWd
# DATA j6RuDBV2IaHnxS+kHyaYa4MDpVcLWtY75CXgjFWl0wVBpuClMhJlVfAxmOTWZNhKxIODTlLACmVysBolB1tqQupJSRiVwfBpQdJG
# DATA 5WSyX6zAL9GK41FhCu9Cee+LCPVuf6RR4CN+SPCDs/o/wWn9K1JvPn/xj6iS+PDFb+0sSIE9UAWRjE6nC1yG5StN9tLb6uXEOJ7O
# DATA LpiyJIaIE9SxEEMZicJDMh7OjeB08b9o6FBk+j02KnFkL+QoSvYyhCyl6hED/KGg4S9RK/LH2Gt6wCc45AVsvOD5AcOYAV0XYsiR
# DATA tX8kdpzKqHtM9qPeE0jYCT9ZQOl3dD4q0/0DSzGsJ5SHUta6ALct2JOZ8hRf/P+o7PoUN9dPLUEPBEBbnjVFQndMxet/wsONGlWU
# DATA Ew15VnRQIqSPLPmMWu1HDQfMJjY+IAiQYoB+JtY8DhJxBqfP7cnwuLfPdbkDp8qxbCFs/shfreiaG3aaNUsGYiGWlaREzY1kIBtn
# DATA sbJJLz2U1Ov2yOmnG4VmP4w+SfJ5mQxJJj4lVEFIisQHdLFOQN85gjVew+g7cp1HGOKD3rNaXJn0k3IcmE2ESx4mlYMOcP6CWUn8
# DATA dC9Gw5Jg6d32sZs1C66x4dLrmPHEQf8kOXLCAKG+5HSwX5DPiD4MhgUjmnuYKJ98mnQMcqd1CZGKfaMLyN1QYkydK+bRCjYvKRx3
# DATA J0fDTolxEBwEPjNFOT1gRZfJTOTGiRCu+IfCu7feuB24Dfws+i/R4nDx9dezeOz99W2zzVXBC8RW/gdl7DCOfsBN19bXFOOI0EYg
# DATA bSXIFu6KM5WDOWaqkiqEtMKuhhpSTGKoma8S64CdfnBYiBudQdLcHcQ3sZuGd4acr24fM1JDEgzltireUT563fFxb0Kh94UzuNPa
# DATA 7w9POgf9Npj0Rz2yescIGEDzRl4I6iFO+EPvHu4P6TV+S01dyqsyBQS1kxJOuI3oHnOSo0DjQAw0ElGYvTGKVfKQURNIfuppI9n2
# DATA E3RHESMKLI5/jPmHyt9BhVQw4cS0/BIX/wzEoQy3REViu3jxDyTAf4mGXtx/fscGkK/4QCdosKzUZ8/JkgmPxA4ynAn3J/vK8Dy5
# DATA RYp/QZL+9OIzURlYrD7UBrhf4IZnLAarfmZ3lwkhstgulQYhupWfDHuDwkF89v452M+fgJc+uaKUrOGX2T0qCKuIuXeZ14CzuSG1
# DATA IQWVIsl2cgiCISWcTcVgBbOdH7EWIwDUSAw6jg1oyMrN3XLz5vf1lYoJHtk8Wy5B4lAsbbr4kqaypUWjefqR4Azo3xxzgAS1Nr6J
# DATA f2/GGAuBVC87YqaJxdnuJxod1N5zdeHe4/LrwpP2eKHf29OpgBfE5QVLLkx7yJAVZZ4gxUWp6ptypm5iAEh8U7x2M/bjQOwwMiPv
# DATA kKvtMPomSk5IHZ1fe+L4iEU3a8hSbgIXI+rGYot5m1uemjjJcGIyzxpmkIx0i6c1Aqe5sUz1IxYClq5T9AVIWOdRae8fd8sNIt5m
# DATA QyGeAlQQFzid1zhEK7gOujz8Cc6JHyGz+5PF7LhNJBZQY/34cq3RxicyNdozLCbFA9H6/AkeUT+PVlYf1ZW6N0Gjt9jMRt19cUAU
# DATA k0g6k2fd/W1MavPTkyH4N0agM+mgr+P+hHQzyVG335f3SX8iBMH2iHYx7IiOkdzdBRraFZ/YiJy8QRdvmNdeg2uvvcYtNOiDklNx
# DATA g/lvXFyQtHAzlkGEdoLUuPF40JsIWeO+EQmx1bUNaTsPt80z8u5g5UDIMjWO+CoPQUTssoddxOHSXNvu4N027BbBZ5E3WY3hkBzR
# DATA nh0IJBBCUnI0FM89ftRO3q8tCulud6BGv3ZDMDoa05vxjV1QEvFGdff27UsMEC6eXMMjB8YYFLGuxKC1+9Cnxg6UJN7aGKy2hRze
# DATA aY9r82Xxv2jxVmnpTnVxsQp8yur6liAssW/+rNu53+23T7e7+7Vbd+GpTVDKJ3AYqE3EHovlr5Fls0mj2+3cO61h4xM1sM5YBEJj
# DATA LhUVkysgRmJJUCTLCFV6ppyhgA4w/gLwTUi9NzlSsZpjKckavqoNI5TD1EqLn6w3tHxZaVfHQBbK9GaFiSQMFaiixuArdtrMdTHy
# DATA o0BuKmucf1PKtBw8WZOZlf0nLc5/MsZBcd8CpdUoHFriuKOqATfcmF1tV7sircvtiqXvaldQ49W2I7mhTaYPrOeuPDq1nKalqm56
# DATA Naar+mx1GiRkVG2cQNsVKQyKkvkU2q6YInS4YCc8lQRNsycsaprlX7obRN5VKzEvjJvatMVX2glDjsIMJmlAW5OLc4VgFf2zYgrJ
# DATA 8LqzJdFXox90uyO0VEr8okhuxXjihpzeg/3+CaCdR+CZsTecxEnUBzQCPpAkFT9LeiOe9GUQKS/LqjGY1mqmYE/ulGkMr2ihoMhL
# DATA 3noW1qX5jJ0ukzYCHiYLhDKsbCJB10jCPOkngXzuLL+AnxIBthk9QdnFugttDmE8BWUWMi98/eIf6Pj44n+SYwYeMNE4DwdMsTM7
# DATA KYDIDV1U2bAa0yy+ad6CljRzuJFP8e4Ou1fD1u15WluKkUt5X4P1/ScEWIIJXFlFRiKZePlJD44rBj/QKQclAkk36g8PK47Lfnzx
# DATA r4ZjixjRqjhAGX6NCMmnc492qe2656zbjU2XGHZYRBebtfW1knaoEP9ncztE7EJHakYqtXSny6X/E10UTw6etg5P2uPON+gFmO3/
# DATA t7R85+6y7f+3tHhrafHa/+9b8v/b6YJtuz3u9QHwIQFDC+QNZRyix2+/K6RYzKbL21GJ9O+9ASWdBUvEmBJMn2a5AB7sDyb9Gfz9
# DATA kqOTSU+9QPEys3kA8m/ALpIKLnTYoQivKX5z5PYX9o4Tm7/jKHf7TrbXRXfwpHY2Pz9MZJIAsb8+XG2tPESX+VVD4TvVz26LPBqN
# DATA fQx8xD4hq+aLD+G0rSMgPpc2NwzHEP/+Fi6KV8S0vhkF+OmBELqeAk7VxcfgI4PxBL948Zt4qg+fGLOWsR3KfCASgvCoh2ZKY5A3
# DATA 0XZjoWvZSL9svYY3K0/bgkHLwb5zezEPoCa9OQFl9QBaVExPKBCoZGnRg9k3Gr9DT9WfjWy0Ol3Y+71+3wWS1LVkmdNsQxqdMrWC
# DATA SdpxUrXTPn1k66fBFIvW149Qhw7k8KUKEBJkoi3cL2HJE9tM0JIHRjUyf5vlY4/zWfv+uox94+7ecDhpSXZaEMNWYhXZ/kQcj8Qi
# DATA ExLNsC8kmRqrXDzVbxnGWpYAEtDJoDeppSpovBcRH1arsjTlUb1XQntfWH4YOSmQ68/lXnHcHr+PmnV6iVBfCCwjZs3jDqLlieEu
# DATA o4PXT4Z7YoGLTgM232j4VLzUHyYJDF+/935XKirFWWwybg+SHmx7eLB0NY9iFF9e7cicAKaulKYiw4nCRejs3qIZYtSkDhHao1SF
# DATA pkIsgjwVnR5lZZ0c1dGPoibTe9AIFimt1e4gVW9ol2hqDgFUjkdFFHIj4py5Yi9s7/W7hpZxc5hMagsnyXhhrzdYGB9H5YPIa4ZV
# DATA TZqKDhGhyidwADLUdIa2Ej3ijQUVUwp1QfZw1JcqMe8panJMa6mCec6teaJWQtoIFJpkrdKfh7cyCvKtMnFOYQUolHc7coMsRRS0
# DATA LJrGYQhdMXziHM6/nh719o9qJDNV8EdJSmVm4jDxOiELYvYpkoZ4K8XSxE35DUAY7T2dcIIPnoqHsIZCLH7YZgZxwdvBuUB7q2eH
# DATA 5hqNNfI5iZTT9P3x8EYFXfkS2A4oEclJAnnFacgtC0VGvdzOjBID5YV427+HRCp2fPqao5E/YR8pwdPelNKzEY73Z4oFvviKx1Da
# DATA QtTw8oWyGCPrEUGU7kPikj0TsjDWkKinpnSLIxwdri0dpT/GbpFoqS6C46YbWExjoRw//I50ekl7fNwC/gseFEyqSHT2HlgMbYIM
# DATA WS0WY4SatsDWF8QuZda/IniMLF+mkgPZAnRuoMKQQnAlWolAjhMcTKKkjgF1Ff14QVXRj3rsgG+wjI4Lebs/7PcZYKlcxt0Y20a8
# DATA vVwW7Idoroa4kJrRiXu4w0BakZGgntPayv7+ybi9j7aLJdCW0cLR2cglp2oWg6kz5EozXoCJMN6Ytn482cbQaGJjxbnvWIzX06Pu
# DATA gMHmOXis3esbmstwY+zWmybVDC6RcxWnkbxetugWzl7IPxeL93MIf/3Ypu2LT9+MyD8JfZr/KC2wqSIM8gO+IS9+DUWAmRScotED
# DATA 0gKjVSujULTHy9ySGDsM1wAg1CmbzjeO0ZYTiSz4LtNSDGcIccCuqRZt1QHm+n59Kxf4FxdDXUoq/LOxVG0qLCp5rbrUBLUroOzH
# DATA TdIjmvdNlilLZZZJwWJczGLTMZtPE32109vzi9+hgztQkW8Z/0Jp+YueG1+8IKbdEdDBh6DSH+6/753LwBEeIUwGfIIUvzZaq1v1
# DATA lZ3oA/qxdf/dLfl9fePtjYcPN961JBVC7xdi4/hkBFA4Ep/kYAynF8exFbHyHfCTtfUdE/skGwvFx0ORaQD0G621B+uu0vYH3dO9
# DATA oRCP1mRLC8VsSJaZWhVGaDFGhQ3f04+lME3GmIECTJw2xcUC/FPiKwCs0qr/KEMz7cmCGpDs5S0M3mBmgMXESohBAUf8h+Gsb6bz
# DATA v68RDeHFP2DEDfHKsDYqts0e5nIyDB+z2TMywG7CJgezVmV0MG0XGMz7T6hW+1WqDi3QQSlRxH9pNgZKVFNuH4Ir4jdkAsjU/y8t
# DATA 3rl7+5ar/3998Tr+/1v5vPqKOnhDBvLR6eRoOLg1d+PGjYecuh0yARGVSCe1CqwTTvVOadwxwwHCwUFeg/Hw5PAIJUIlNec2DBy1
# DATA EzAIqJ/H7X2yFADwC+oxYMuhm6D3BWSWLYgJTibvCNbYvwp4ASFCqu/gajWhatOND8AzLGsDVnYy7ou6KmNqnayTG1uC27BxzKkG
# DATA EO8xatEOD4hNHLzDmOdzlJ0cDepsr2+hq7+Q5IwcCXOrD9fgxIRz3ocJJpWLlDDiudWN9R0hiNW3AGtrZ2vjIT5uiyGgTB0P+/Hc
# DATA dn3rh2urdfsMxiB1SDFKjTj3eH1tp7W1sbGjZZuQs9jc5uMtSOEBiUhTyiw/WRI176w8qG9jiBRqMTi7S2f4dICKHIyUoiSTDENL
# DATA WS9iTu15yi+AM0dvIKaSQWt7B/LOviDngXihOPdo5UethxsPWvfe28EqjbB5pbalFFLj4aEY64Sz44zlTAuCAgxFRLMvRd0nOjxG
# DATA rIpNCJ9MjqI9MLGJdSTGYUTPJCXO7iHlUilGJ3hMbj+NmAxlJDisMTq/EcXVQKnZ6kHGR7zAyig6ctsJNqw8qujhAstHIWbzjC+w
# DATA 2sRIJ8jaGXbhEPXJLOayEVL/oB9KU9gY5R12ZSA0T7QoBcdEJ/XhHFo064QjD0fMbsfX3DxGuvGz+zzYqm9v22K302HKkSLnFVUK
# DATA sl9Ozs3BENRiGAEK/xQC529ZjDXC2mrAkg8gn68PJ28DOTjRZEYBZzGOEvrnUGYN/Ivq1G5nBTC+RYvgRI2UBEjqCJLOUC6JASUv
# DATA 1smT3hB1cbKCBpfeVOgF8JJgFmJJdTENDfAgQaiJ1IYAcCB5NQmCBfOh9oWChfdUyJeJQiqgOa2AAflZAWuCCFrrqmxU0e99w+hF
# DATA syEfBNen4/azwmIJp6Ls9kWPTLPoFVkhzkJtqfGI2q/VRKn0Ii5jnENwSoMQhd1ni4vl3WdLB7vPXj8QX7570OSUafhsUZxBlxeb
# DATA c3YneGKg3YXA1ZtR4yxu63nEkgBGn5gIPSh+49/zZrFRXr5ddevgLIQrlGVeFDQXytyHOQ35nZBPK5Xicjfy76o6DMfnBbZjPD7n
# DATA aWrDqV6D62X6AnV4nrFQ7ROGOlOYHlbSm6qY3sbwSkeyFdcdKnbWk9JejPpdjrbSAzY6Qph09v7kR2IeYNjlKUG3aojNen2u6lm5
# DATA IdsA+IZnsnjeZEXXRHWJmzkWdQRy+cEmzUVai9L13wOsVmLqgnPrt/G0Li/TuDVw3KrNYJpGPQTojlLg5Z6cHBdUoQ0ssJlZtmAO
# DATA hak8ouinGkXnDNWIWrRYDbp8uHPFmcD6aFIEy4vymev0klG/fRq1MaKuDbkZohuLEYMN3Ki4/gfZJGt4BXqpbIWoapCy3jw8ApUb
# DATA yRqMFeRtQrK+GS3JG6ti6IHv9LuDAo1rKIMHku72BDNqWM9y4jomfzxgYxVuWqfueJ/429LiYuAdIgBq3Dw+s2DW4jYpMbZFY8no
# DATA y5R+QzLLapiFOoV2++1RAilOcLbESxZVFox6DgQ5JEdUEclDT4EIgy3B7avo9QAiwo+hIVuSuox65SVzu/e3lHPBzvf7ghQsechw
# DATA spTKYkEsxPglwkd/eMhMnz0deM+FnKmQqiiQkVNyFUx54eeEzBtduTZAx3uF4CWK06XkSMY2W/o1lgHNdDMq/P6gE1avvru1sf7w
# DATA PalTtZSt9R+tPsxUtnoIBUoUAz7pZ8msuoxVPQ9BudB4OCVY0WfuVOnJqxBckQy7VJetBKPk96vvUPB4AHBAPmMl0E1DRRAjst+H
# DATA FMYHHdcPyuBSWrV60OG4fp8uW0jdBToA8dkK4jwmOgiUD0ck7RTiBsgIlFdvMj7AHTx+7b3ya8fl1zo7r71Tfe1R9bXtv4/Jta9y
# DATA eEx7PIoRTfRKoHMIpMyCX1QVeUnEKqI2PpkclN+AaFToeVKL2c1DyiDcJul55HeL0ZiY0rrG+rSJJhdVrmxu1tfvu6SY6mClhhs0
# DATA qtTSqusAnzL+MUNQk21I4oor5TTk0VKeHXSzmLdkcQKHMElA3IMjUzaFGUyM8s5JdCuPlcllkTrEODipnJAZ4Lc7UrxA4JbFZ5lf
# DATA ZQ+NKc7SCEmlidE7dHfTFp8r4uzWORw0Ko/XV34ohmHl3sN6nMqCZVv8qZlm+tq6b64CSff69zpi2udzNBxLWBEMerJn+VjwAIZA
# DATA Qr9BwMyg5wJ+g44TSmW7tba9VX9QkIVIrI3UKJYco6hPACeD/TYdNMzyGerDUmzZRjlqfdLtvi8FGu/9sv2+00VQT9VkOXDaKNhP
# DATA B2g01YCT3WMKBsYXFYaD7LdZErRH/AvG5Ak6vRX2kGc3lunAop5oVOGxsZDaOvwICMD0ELh+czkMHpbO6jNa0x10+CQDgwzZZgvj
# DATA uAwfYNSAaBA15xmUPvpB/T28FZPnuR7nve5hbzBIKehe/cHaeu6iAL2A2gRbPgJ66NJB+YY3ydNCyAXf03flNYdeeaDixlb9/srq
# DATA Tv1+ZLShiXuweKLB5QK2U5HVF+L4I3hUojGtrDXPdyUglH+OtQxadHptUB4TefyeVQGgjk9m7uVadCZrpMydJcUZOS+r/BlItcdi
# DATA DmUhNHiqvCQP/aBVhqowd6K8WTnsD/cK8bxUajSqd2+DvggfUk8Fa06EhOK9fWtZQ4dRlSB+cuUZ2gQEcbFVCfiOx+oMMyu+Q0ce
# DATA Q4zHbT3A74zxBjcSMmtgEQ3j9WaxeOUHZRgLvQcZ0nivmzUkwQ0plDD5UtvTy2xRabtO6n6VsQ0xPsekNzjpzgUCXYwU1un8Pyf7
# DATA NE9HhJaKtFkB5gznIsHtfrybzBfeqnafgXFsN7lZfKvAkDCtpoEe05wvigdr8HBlvvgdO2s1GGsqj4rVsM5Hc1biPh8AnTwVpP4B
# DATA 8pUPWMr7QAdGfgAYS2+93z39ALZMUJJBzPIHSbs/+aCTIHQAdKax1MSa11JGWS4xeni5aXi8YYru3Ru7cVwMvioaDgoRLKEY/W0t
# DATA ul1NDVByeCq9464pT5D0FgwVgygiQ9BmFM6o/Yj+hN/gFnP3AF8gNoAbkNP0c8SMrImrJYn0Qid6Yy3SfgN/lE891VUyNqGmjEHh
# DATA bVyq8Atv9Y6LhfbJ5Egs8Z+hKlEQSqNaaxJx7QkC6I4/EBPZ2y8Cje1uAybNON5dMso2N1W3hpjrEIU1bgie9dbunkWc4vp2fXWr
# DATA vvPB5sr29rsbW/c/wHQvH/C22XpL7JsfiAfu19d31lYefrCyuUbXVh7vvLOxtfb3K5AWqegWypWpzhQbP94d7w6aN+N4tg5MFyoa
# DATA u8nudnP+LVHrNFHmg+8U41KqcJDVjN297unfGZ00IaDSfu/FNg1klV8AWB7xepP/ijJuVsrN+erCAgxdsvD9avNmlb41b37fG8Pv
# DATA Z7f+2dLebqOxWH6rOd+Iygvi3++X/5u0FnnvSUiv/aP2uL0PAdYIzKN+ifWET4KC1LwI8RGTGOQ2waT027iYbi1H5ONo3XilFi0t
# DATA v54lsiqB7j4fFyPO2ZlQ1Hc7mRCSeyXaOeoqha2luiNNJXiOEFY7ulVUAIaP5UFbSy1PfuIoLL9S5t4J6YbhDYAckY2FS/L7OR9u
# DATA +4DYO2kpR5QW+6kUtAV+i4zg0fHJBLyPo4f4CmLQl6CdA8GOJthg8J4gJwHxsz0h4Plo0j40TO+jYdLjo7KO9iSRZ6v+aH1lFVJO
# DATA bdU3N7bXdja23qO8wJPJcXuwoFBvyqq5rv0sFRtN0PmC8xtoUzUnn1F8q/6wvrJdV9Ge0qzHTisFrXiKZSImsdNVDoVUcrIHLrUL
# DATA WOPCma74fEF6Bi3QXLyl3Dpa6LpRO3O99M8NJ3jCKUtqZ/HKPuxDoBYBBw4ISAF81CeDDld/EyXaEmRuF+WWV9lAWAWBvLwP1+JA
# DATA jG78WFBheeWQ82LrKTDPEfE5vWk4frL3TkE5eRgpM0AIG3eT0XCQdL0TKF8nmWj5zl32JIEjpppr2P7E42AV109cagJx5G00EyjY
# DATA JCpjG1a5dQH18jIUI5YC9hGLYVSP9iEqtTQlF5xaxRO89bOviEPmT3Y7gqfLf4BPtg+daM2xXWdn3D4AW0svwfIwtab30Ejs6DI1
# DATA tfXkZTrOeR2gL+CFboV98TVmSPJJEm+qKTNhCkThUbEGRWy5+Lf4lhges+QpnfhhfWtbSA1K+TbGc/fkRLDuwnF7BIiqXJ4EPYdM
# DATA XholaXBagJeATpduv377jVt3b79Olgy4KnYiLPIybeGxoybdjAqLpaJYB4XbURlXB5Wrw2Ytd5pqpsUmfOwK+nSjJnycAijMGj8O
# DATA EMblDNi5d6xVjLjSElU31zBs70AiQqYqlv+N1Wsh8oeJJv/iNeviAccyeFjZk2ImSgWlNPLzx4/X7vOrKF7g15wr678+rm/vpLcr
# DATA EZdGphtKS0bMH4tdR/7iJLcKCrg6xfuNHSACTmBzBu62+G2byESfs3RP+RXij9e3V96utzZXdt6JrRbls2vKhz2rpu/Vp8dMUZIe
# DATA LAOala6h9thFw9LPpwNiGUSiiiqhmsq1ZBoVqe+Nxaaj9KNgUTTLmenB1RtF4usrm5stOkqhWB3C+AJP51pEPWH4LFOfpBQ1Vt+M
# DATA EArQQ9gq1x/rWmtwhDgAhM+zu7fPpaaBNQx+l6QiAGFyKQ+QASDLbISeBr3rreVMInq0tr29tv5ADgDvyqClAMzX4/Z+ZdB9ysUp
# DATA +N9SxF63Jel+XUmO2kLyQGms0zsE0a8Y8B1Lp/uSEN9J6Vql6s8dFG9ZENBUwVy4RS+PAc+QIfUlJoIguxgrZPCGBBwE90AM1dYz
# DATA B84riDrGjuyCkzAmYCF+MuyfHHfBEbhhuQgq78gGvk6qKPwGyZuoxN5BULlSMJYAPsnMmfI4wQUpIyFoIrp+eQ7YwGLylq4UKL4b
# DATA t2ys3MircVFIJcvNYtPQ9KhlKGbvdAQHr3ivNzAhHgkQjplNUQM+Vv0q2b26BXEC4j6wqvO5kPeC6WUAW0VDNqQZit606J2raj3a
# DATA eLy+AxW//XBtdSeQDI2Ldwx3OHtS7yVrDVG6vbVIRGCjAjkkqHc3vaRVfoq0BOopL8IKYp++Ksml4NOOLoJiVnodhCNgJ8sqmnNn
# DATA zfvEU8cJw2UhUYyaWP557gO+AuBut9PijRQ3hs7J8SgpSHt0MRXVggO2C1MwX0FJII74QNiQqzgqEH9BvYF065ToFi4WrgNI4QPe
# DATA Jj1QTJgYtyoAhoNfovI9NL0bXaPoilC/0BGEImLxJXN04BbqOLxGAXgHVD0clNkzYXfA1xCW1objzY91ESJdHXmxEHHARomDz92p
# DATA 9VJHamwBHyqjRPgRhgiS/brC0IjL5cHwqfjCrZm5pDGNVGoJ8lCAAClCggWd/OSUBUZDcjE0QACAC5hnfeBYpyrvqeCFuKm9KekO
# DATA YjrbnWgC2DG0rXbbYsvG4VY6oFQRUyUeSN84M9IQWKKmlE1fSsCU2JpUV4BR6bgMLT2aYK+Zgpm8xiMu9oGuKTdmiWvcsFvL0fdq
# DATA tgBUi24vfveuwiw/0jYF1o0SjvHuGCF2UB8E7vlxs/gXJDfJlA2+jKR8NFEjVVUx2a1WT6zYVks0oX9AtmUzYllcrKSTnXpEH3H0
# DATA G+Y5R1WHIhfW5TvCG+cIs0x33zMKaz/pcrs91YQ1LFnl8btOfIIOWSd9acdvMxq0a26rXYs755N3vN17MrSLoWdBCAAvbYpwYsN/
# DATA pOzm9JRgrbI1YfgJi/DWN3Zaa+viIP4QvMF01VJNRCU3Yv4dgOnwntDDAg5dTDBSTQluAOZ5eHq8mMKdA2f6UMYpecDEgSXK8XwA
# DATA MmPErsDTSdoHIjktUn/rhmyJIYkzQIl9/caIg4FSFHGxOuwt34b0I/B4PtetsLrDHdTU1VaIoSrsH06NG+YSHnweim96ApyGZc8C
# DATA 07HlhqgWqeGLqOkafVn8pa6BPJ3I2UofE0cYxRYtv2tIiEOOBVCE48jkOnnAB8Di8s0NFN0Q4jqGdIVniGdJlGnHAWGYoxizky4e
# DATA wGTAIx3wjPijqKzfNQMJFkHx+PryYkqcCrzDcW9YY03GT7IvRk1Q6E59a+vx5o7FmVSTsWeiFIIdFxJUVbUDkMLNxAIm4YmumEkN
# DATA uLvq3IH2sENQzcQOwPj0AMlw01TAlGVcHHFwCs35ubFd+eHVzET3j9oDn3uizhgJAJE9yIQACuP2PmHiBDmMvIk6U4NxpgVzZcl1
# DATA m/fBQeDe4+33PP/P01AgFXkP+92sAOLlkRDfej/rmiuQ+l0MTUaolPv4J82lM70jhqsz+XSSj7K56FvkbEjTQZxZ0ZLa5Gbd2XSo
# DATA qgoulucLibJkHDmEzH44bne6Ofb2dA6PDCfIqUTXUAlhjj91VEgUw6etTi9B3DILasnrCIQQynYiu4AKibSO2wNRXIdsXkisU/ux
# DATA ufKg3nq09mALXUywO2tbFk9IXQPwM2UF0K1vlP7Zmzz3zjl98RjqwFAMd0p8jr/31jL23uDLmmXixq1+pnt1zSxyOAxC1j+9Y5fY
# DATA sOwCnF3rexm71kzzn3/HUI5srvxFGwUE1FGYvZ6Hqsl6jMmtamFb6+v0qJixiMaYuHo3e00GIrad/BqpFJuiSiEsxkykQtaplRHm
# DATA DcAADQBDE5rj0JKyw1pI8Z4CMdSqLSpQ3WD0pUftZ6AEAxqAB1z1HL50D5Q/qJRLrY9B6mBX0WJfiaVTyJTVHXP9cKHXiSWjFZdA
# DATA dFD7iaVdshw9QsRWuCRWlUV4UwQzcVzc2mmpCCKWl2p+qNNc2N1T7Sw5RfXAg+O4zCefcvPs1t3zXX4wFNU1AwmnLHGrw06giQyG
# DATA AoBaW1iASbZkhUsKCFd+IpyJNV96E3M25WJ1ygHT38bynB3J6O+BGIB+hJlemghqXQb3QEctJWPaCjmptOgW2Nofdzn6CSWS6cyS
# DATA ovMQCUUH/BnrBXLbsBtivgXhU7fdLmApYRbQUMegJqM6id/FgECSGmGIi0au3Zo5fHrnUnDfxhQaokYxfOy7YtFVjb6WX+UY6LY0
# DATA Q3LIlUi8LyX5Xvk54qXEt9DmocSwl+HJ5BgViHBVaeMJsLWx+nBN981Pv0o7rlRVIq4N+ITGzYzZRH8ILpjmMq1cXJOmckF9b4Z3
# DATA Qkc2mqekL2GZ4BQcCmCAOr1BzXjzfv2H648fPsQ7IBfI9Uf5ptTPkAjx+tLiYlgGz1jWqxuPNh/Wd3Dnt5d2PnrQ0DJSntCZ0meM
# DATA o7qchNM7MJlgmJw4QJ5gAqYPkQyXF9+lCHIpwQrX+8Zmndd7UOBgzmSAejQDeEA51phlbTnx9JmZavUw9k/goJUCMoK6wbuLbuIa
# DATA zAfQIu0m95PU9fb68YHXPZ07i1N2IfbQtDGpYW2KsbeXMDq6fViBJjT1SrpTNDImIThPUOkGNfoEB/g8HSEGRXQq0AA9/W5btBDg
# DATA zPbGw6cJJCdmrQVAzwAFTLr900qYW6apQ1IP/Ok3c1lZ0gU3izwClhgxXMbUVzPdSKxVxLD17J2SQ4sM2ny5bGoGoRaz68QuoxXR
# DATA 3p38PE4n4zFHHsI72iw4Y4hoMa3YoC55fp5zXsbtJ6Lz6OZQVS+xazk716gmabcbftA/yCpcM/GQC8JmyFg0KOem2W9fnnsg2ZQb
# DATA KkcG5ocetZGdGRM5tlqF3mDQDQXl4nWME2W4A3KVlo7Wrg2XcUARsLzkg5BbgDkuSA4M6M2A3BIU3V2Ebd1OB2db1FZATCkYGxIu
# DATA jPvr94qZWrGgwC7zkEHFQtRa20jRMtnjl7m7WcNsUV2gUf7phufyGfoMYFmlaL4VDnDVVc3cYq7/IZ4vrQ1Naemlr4N/9qY7LXTl
# DATA LxkncR1LgY4mpdSj+eW1zilql2nsNWzInqbLtTQUL6XPvKSlPauBqY2bhi54qQ4oxyaadXDnkbPtMux8VYH7xHr93fqWU9Gr0cag
# DATA qzB1UdD4yVB0tN0HfpycHBz09nvo2AVxfTJGEUK0QOsAo9IWB7ijXoKgNl4ougnUZXI8RldQeJQSZqGan4cxsVswXQ1wgTJQLovV
# DATA Ml7h0pupIeAvj+yVjfCV88yQUm6G0l15vtKBKaRIl66vWtvu+rMy6wn36VKK+FRJ5NtRv6epuj2VfNgBppSqhp+qs/92VPOmVv4v
# DATA RQWfS8a9SoX8FOclCDi3HppJDZ9JwFelfDf07pfRuLt667Qd/aX9znJhk2forHuDg2FIM89hpVlw4ToSiRCAcpeRHM2o54b7pgkh
# DATA pF2fQnLFK1GcYytYez6dhK9Ycd4K2+gNtSZR2WE1pzoONU1axc5D1u0Q82W1OrbG3pXQDQxIv2aMdHj/pig1N2u0ASKwsbHD8TgW
# DATA F9VPsCD2dxv3rH3SxCHAIObW2vrbG623xQLn8oCyi6nxJIEC6us7W++ZJSBhOw5czjTRng6TpHM4zM10/rfXp52DwSA+3XMzV8TF
# DATA v+nEPZTb5+MXv8K8XB/CT8uDIeVcJFMC1jJgJnIpnkm5LQQAaF9ZhqU7unJVeBMjCmsQVZgn5GeqxhppmdXV+D201343TVWtQQa0
# DATA KRHpJ+Vp9EzvaJiABvECtUDCSEjKHZpeDxcO5jlStB7c+KFMTKOn6Ux9Pa9yYpszWeC5CvEQr/C98AI+3x3cUCEA6e0IZZU2Niav
# DATA Q9H39FEoWG9xJlcfuTDhgLRVX7n/XjxLU2Y6ll3ieGY52DMVqMnRrPKVmp69Szo6mSANgdqRTXlRNiAUqDvTTkaXrv7V6B5plaE+
# DATA SrGLuPjH7VM4bmHGpXY06AJu/IiyxOg8S5W5qdpZRc88oLUwXUkVjXxKkoESdrG4dDb4DXHnf9bM2MqxBlnlqpCrE/LMfXrx5Ytf
# DATA R7STylZTOph8fFefYPbaQrIqGVuXYcWUAI9hbmwaB78ttpxKz+5yhSUUnvaZCJqxOVqP1rYfreysvhO/zCxzYiWY5H+9+J2fLfUz
# DATA zJQK6fR+SSkE4ymTOvW4lsfkOU3Uc8yu2UJeuOhUnQ/VG8h24jv9ZKciKk4t3s2e4+R/MNLouA6b09PpZPsXhC0DdqIRCIkzcxQF
# DATA W32eIi5fwrCTqY36Ro3gryJKGh89CEMGgggj1LB3or1TijEdDXuDSSXaFIMAgcTRJipaFgbdCRyyA6WysgGiU4clPN+IOqL94Qjy
# DATA milFZ6fXPhwMk0lvH1SYkyHtL/syLfqlTPYp9viWCWGfXw1qLIeppq9L8yKP/Mm3mWsmHA69KeUKr0/haV+lMjaZtGzuKunZo2VU
# DATA XNOkYAD+9nvbO/VHrc2V1R9AxhTp2SQOgpuPd+KsngbzphprYBV3nk17GQw6RACOkf71O1k14fhPy9hqbFMyYSufeoMKq0up93jg
# DATA 3IA3JxH65fxDcklQcJySivfjXiIG4dAG//FUSqlPqxwwg96zbcRfLJg5Lis7R5QS8fBR79naoGQlwKzgS8ir6FWZHgCBAVoTfDUx
# DATA lTOgDQRrD68418VF7AYDigYvRe1Oh9d7cjISrcJIEPViMfAOoLfw6bRwx7NJBspW8FGi7QWMuee20JBw/tBCOK1o0cw7QOzwWJQp
# DATA imFVp2detRYhIRKM+qcylkwsgRJiiDlv7Q07pzauBj6kTpwBe0R30GlJXMECPJX2EIEpFuJVgtAsAyCGzIgpARUDSspAARbEYgkh
# DATA FhFtIc5b9cPu4HAiJW4wZkG/XX9TfF2/nYR6/xQN0yRiYBnWkB/h5KXRnxkYn01UJhyAFs8ItyEP8nzIFI2wAiCatsfdFqMFYGu4
# DATA t4yPYIISE0SC+OceAhLjyQdrKKZbdnHfQ8q7vXgLBCxp3orf3ti6t3b/fn09Ps+h4pWnC5mNFHw0H9R3yNsW75CaGfLFkhwRZ9vD
# DATA dcOWAdOMxo194cIhsjnqp3QECQg+hXgBlNwU2r+Q6meb1RqlxYaiyQrrlNm82pYedlMbKtEZU9pDbzYlvNNCNi444SfC6XD5m4sg
# DATA Sx9TrB7Rz+nb4uWHkQiOo3lnbw2Fkr9k7ZY7MkXBXor2A5HHOVu2ubH9sk3rI0dWFGYwoRYkcPQ5d6OZSWJcHmFLqzBPi7ftjNuD
# DATA 5KA7Ltdhc6NYQVa/8duCMiq9RDDH3kSr5haj78GppaCfQZWlDZJ7ZcTMOJ8GAiLNHu47CPvptKWY6Y5hiLBQskSEw/GZMF7oK+AC
# DATA gXgnGBfPuGRb3Sc9VC+cf9tLNkSY2NKXJE5cfAvtfYqn/OukyuU7d/+KiBJmLIDhoEPDvgna1Jya4/+hQQ3ZliaJ0VaskLyk29XM
# DATA T/bLl9obUomcxMJr8v7PQN62GvdbImyTpj3bzFXQcbpMbR0ObluHAzDdvb3xeP2+ezj4RtWiVoO+Sx48SgEEy8n0LSV9z22xT2Wp
# DATA kXSfLqFLcufRGIvOsCXkQYCHs86Y5n3gCeEHSK0iHXNomnyveXhKIQIaryioPiRh43oYC9B5OWTtdO/jz8L0sGXGFNzeWP1B3aRy
# DATA szzLYxQ9bkzl00QqoMhFpyTVMIS5jg9Vg8VKoOu7pmMCK6rwT+tgiMmCMMFqD/zhObkm0FGrBVJMqxXLrMfjBB05xPrD75WV8eEJ
# DATA wBhu4h2VaQsspC0hA+23WkXjTchP1mrzKwXt4ojOm5uoAWegYfwlzmfD0WRBuWxKy02wMHOn3T8aArJxjUCOUTzUTpMOsgHCpMug
# DATA UzEUZYmEic/K0JJmZjdkHGTmQ6Q8L76Zdr/f3uv2M+6jmS27CvAGTS8A1aYZ9xm9N+MJxqXkRnAwKz+Lf+BpqX+CUFXcTLsnPbax
# DATA Lrroktvo5lt/BmfxrRPKd0NuJbS2FWw15AoBWtFJFURFFTsUVscBzaWZN/AtMm/gVzFg/A1nh7/jTPB3HHWJjh6ulyjIxJkE4H23
# DATA Kg5+wu880vyLRzW7Eo86LUg3G8LVrTpXBbwidLGIranLKlbQYVUOW3Zh5hrLKFHjT+BF/Nnr6LkJodKTXtotqjj3N9ef68/15/pz
# DATA /bn+XH+uP9ef68/15/pz/bn+XH+uP9ef68/15/pz/bn+XH+uP9ef68/15/pz/bn+XH+uP9ef68/15/oT+vxvH7uVzwCgDwA=
# END_REMNACUST_HELPERS_V1
REMNACUST_INSTALLER_PAYLOAD_V1
if [[ $EUID == 0 ]]; then
    bash "$directory/installer.sh" "$@"
else
    sudo bash "$directory/installer.sh" "$@"
fi
