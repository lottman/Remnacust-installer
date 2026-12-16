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
HELPER_BUNDLE_SHA256='f8f84f228608846860306555e3b44e4b96494fc8efb84f7c30eeeb631801bca5'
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
    CERTBOT=${CERTBOT:-$ROOT/tools/certbot/bin/certbot}
    install -d -m 0700 "$ACME_ROOT"
    if [[ $TLS_METHOD != existing ]]; then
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
# DATA H4sIAAAAAAAC/+y9a3MjyXUgqs/1K2oohQHMgGgAxINkixqz2ewZWmyyTbJnNObQ2EJVgSw1gIJRANlUmxF+7N57I7xx/Qv2PuL+
# DATA AdtrXWu9tvwXuv/Rnle+qgoke2SNY9dqW0MAlZV58uTJ886Thwd7+0en+z/4bf5rwr9ep0N/4Z/7t9Vst9o99Zv83ut3Oz/wmz/4
# DATA Hv4ts0UwhyF/8O/z3xdHr/3dFy/2T479L/aP9k92D/1Xr58dHuz5h0wZ3lfxPEvSqb9R97f8Pwimy2B+67eb7a7n7aWz23lyebXw
# DATA q3s1+s0/iSfT4Ca4jv0fXy0Ws2z7yZPLZHG1HDbCdPJkrp7+xNu/jue36TT2k8yfxfNJsljEkb9I/RA69YNp5EdJtpgnw+Ui9qHt
# DATA MFgkE3yYxJmXjvzFFbw4TsJ4msV+lIbLSTxd1H1o7odXwfQymV76yQJ7n6YLPxiP05s4anieL/9ezeNgMhzHnnd2FfuEhtEonqf+
# DATA F/E0ngdj/9VyCN37hzIEdBT4o3kc1wnCcTxa6OFH6dzL0tHiJpjHBHq6uIrn/ptkGmU+wHqTzt9kdT+bxWEySkIA5taP4iy5nPKU
# DATA oZPlPPbCNAVMwDwB2zeANJhjDINNJstpsrj1kyn/EMCI0Ok0XmC/fhbPAT2+Gr/BExLQMoTNn6TZwi8BcDYPwgXCwxD6+FTB5QFc
# DATA i+ANNL8Jbv3bdDmn2UfpBCHOrlRPhOyYIKNOGr7/7Bagni7mQbaoe/hiOUp5vGS6iKcR4+ESaCuA73F+PK8wHuAQqQIpk1AcwGTS
# DATA y3kwWV+HjiYIOOIUSQCILkigFXZnlgnxgp0ki8xfAg4zQNzXVzFgPsaFCt5gr/iKRlwdH+Gr8xgIZY4EBkMJkHUkM282h6kBBo4f
# DATA mLS9+AbWxVWwwJl7V7h/EKMWxq3dwJugAJ9fFfzML5kkoYeJn4ywS6Cn7KpW10PAHMI4ucaXl/MQu4yAqOZAXFP/Ml7QzqEXvRtY
# DATA EPhqvYptrFXXw8PrgEgfYAsZOuxkCnR64xGcskCwERBO3d2baXqj+41S7DPDngG/uCbP4+t4jPsi41dwiPtoCkZZxOGCKYiYU+bx
# DATA ZroBsl3EwJL8aqvmBxks+oL2MrOwdOpMh6GstmswE1huDyEknqMYws1VEl75l4DEjMAfx5cADrGyjBim8LK6tXQe9PmENmSUjG6d
# DATA 8WCqu7CXYeNEyGCHML0RIBDQGAG5TSMkN6RXotWKpoyE0eIlE5j4dYxMMAOSinBjQftFPJ8GzED1VsFRZS3quMrw/dZT9HCTAG3O
# DATA gDdGOBLwU4BoAmR/HSTjANgl7RvmHpG1MqmXTMN0PkuBfeEGeBlMb+0GBVrF/13FwRw2P2wDQIsXQwfLeXAJX4eMmnmcLccLnLjF
# DATA GaHzL4GVw4TqOY5o9jZAHuF6uiwyq/MCcreApFt/BLPidcI5DtPloqHFwQo5wLIKcfyGloTXMoEBBcc0mXG8IMAJ19xBEMK2yHBT
# DATA YBvFtpE0YVgfJwSQjeMgY8mVefbWXKRWV42PkFma0zjCB9aLZQ4RDyEyWwI1IyYJTbGZlg0GU0NmyMETwLSUguU5QJb7J8sE8EzP
# DATA eOmQbJBN58QWQIKEm0SKmVjsaOQCovA7X06ngtu5woxH24JfASbBnQMsZ9gGSBYoWZZhydKzuG51WBcvkGaAI16vBGmeu6vLZi+u
# DATA qSCBgffuAx53+dRPxxFMXUQ06BOwJigLoP3964mURSNnV7xLuDkIpiBzZArAlU5m2M7Pkgks1dy/TINxRhgBqkgymClABm8DwzCQ
# DATA kKqkES1zUDC9OmT1Sr5fBZnHBIsbGNn86heFWaq9A6/RiLiKSxD+KKqMNifkDUwoTFASwEsZi37gjcmC2BhyIWSu0IPFX9XuY6yH
# DATA rEmNUtT9sNP9k5en/u7Rc3/v+Oj5wdnB8dGp5zUb/nPgtFPuGJqtnVlcfo2FPS2xmt2Gmt+DGxB70zryGrDjDMR9HAD8WuysjxMQ
# DATA /+PgRsRbMJvR/sypkJ5SIXGXwmJn8SRBdCxD3FiTIHsjoMeg2BJrtyFHZqxHJC5OW1DwHfEaEHP0FOS+vx/AUNKE1d8ogi1Nq535
# DATA ayDy1qDVmrwQZ2uE+jVcNVABQAytEYsdoiSKEtjhS5g/Kgnp/DKYJr8IFMLPUn+NBSJ0wZAxkpQxMJqDoEN1LQpmpMrjlxnIDrUQ
# DATA +I6H8g4YenZFPIIYEIsOJeCNaK4LdgHjLEGEmSNfmHrxW9CK6T1mIJYcIuAAFbJjAwHc2uBrApMHsm2cIIPHVxB4/rQ2DFg4rdHA
# DATA divSANZCkOJzaIG/rAki4kTABdE21SPKQludU9+eKDLyWBAMTHYWXIJwLuI4IgIhhYvNDhBRLBZEOHk25m7S5ThipRW1ngjYfLgA
# DATA kgUolPaSwNdxorQFWJgRrgTpJkJqSOWwP7GFWR/YBHU/fhvGsMjx2zhcLsSGw13tIUMDDQrJR9QnFr+gcl8HrBTjer2SeSIRgEoy
# DATA XgJb1JzCczhFlSabGhlssw3QlZWE16qPiBrm/awfouBE3QFUFzB4SCunpUK76hpYCsrKDOyG8VjWATB0HecJHfcn7nSknZk1AeII
# DATA 8RQHl449JHvsVRkO6Vyr8mwWoPIVi11F5p0yJgNSHaHPebq8vAL+rzEqIpnXG2SAD6bbNBvFIrFZiRVDmuEHvLAk06Ncx9w9/TAK
# DATA QIYDrmfj4BZYxe4MJzVPcJkOSUs+SsHsBJah1If47QKJg+ZLVoMsXMDjTZGfEL6ho0kyhW9AYtcJSWdvFAcLbT6haq9Hht0dWGMb
# DATA UpvS+FrF9xawQCzYBUfBQtQLmjbI1zkaprckdxTH8atCrEIX9iTkhUTsPVFxImWBKbaaEYtknFIf1K9hx0qQMKRXYCihHEpA1PKy
# DATA +MoRYtj2wQjtPmsdQI5mZBUEMGxGPJMmiSpbQNIF1nlGzNjIl8CD3bqss1nNGIeFQXOSmQv1NInjRcbjh3N4OmcFp9XwT1mN2wNN
# DATA SKT5mqXZrbHx7bAhFvhoVwNng8cTh7eTE4O3o71JaRskCxRDx8Ofx8S1sXuzq6bpdF3UMtVpYDHb00WADCvyDxS6zMsWCnkfMhNO
# DATA 6BnYhEmYBGMvUz1EqESwVhbglkwvQcah+iwNMn+YRrCP0qLdogfKlJbOOEDs43YPl6jAick2QSSMwfpegqmEOmssBmBGthvsC7J+
# DATA gkkK7SwLDCdN/FTYiupCrc/pbYbre5gM5wEysjWWhsKJjdIge1OLDJGlnpal1ApJCJS+dBwLxVeDGqJO3o4UCqawKMAPZG2Au4Vv
# DATA gktm7C+DnwMK9oBJpVPt2mM9UniRUQFgAGruWc1pbw9rrLwDlU9Zr2J2qswADbD42wCRhXFxywOZgT7NIizwi2RDy8XAgQah24oc
# DATA ygpCRBkQJD+MyYN4AGre9dZyUKwJ0eBWS2HQtwCXECpsDGyKmhkwHEBmqF7yqm/A/I/HyNinETCPjNaYUQOqKEg5hQNlHYqxhivA
# DATA jb1qgmRwW0MpzBNkhu1SBdhkWZ01ERw+GcdzpkO270BPNS5Cbgd7yGxZ3mvAABbmPewTN7fQ514KrCGbpewJYQbjMJLE7ZFISlA0
# DATA Hnt543Iax8rpSKr7IkYMw2Ydj4V0RgylmSkx5xqBRWatNRg5tFLbrcMTZXInbAKHnC3IU0K+0XQMzVK06bSm4Hg2FqCWxUzmasep
# DATA biuZl9+shFKeyHh9tpzPsOdFmrLCLQ/QpjVuHHSGKo+colzlOrGUTMAqUAQik01uF2Tck5552d2UDC3M6gWS59sAN0XdL1tHTwt8
# DATA S33QRpk/SsakR2VpiHI84s0qq8kPxd0paGf/YpzfWuy1jkB4Cdo4zHA7DSbsF/HGyfQN8uzlUKNG6QJa91/pxRenR91TQnSIPvtF
# DATA MkHdIwoWgfKSiGFKJiyTwggsVLCUFjdxPGUkezYMlscesJs56OXtUYZVonGHgrSarzyp88xDr+s8VpvAD5aLFACW6bHlVRzZGc7j
# DATA 4e6DxN2meY6nnZhZMNGzajf8Z0EGHOmVNj7QWNwF64+9uv4lxQqiEnWJiFE9Viob+hFQxhQ8vq+ULxTRTCEJmMF1yuaJ0tyYnhZI
# DATA fp7lh8Dmk3ih/Cpq/Pgt2jcJaqkBaArowCB/9HI6TiYJ9uH6iRVPKVp3YoKCeQK6Oq+H8n+hTWRsRTJL5Tv5Ty1wSPaxp1d6Yl/W
# DATA lPyMJFBQ0MGHbJEswCZgzdt0np8fiOlpegMm8CU7v+eerAn6eYOEAwHaUYz74joYs1TODEqHt671B8v7DZiUqBKjbVMntIjWz8ar
# DATA A1RmYghgwmL4hRVpbbfaDiMQd2PUiAJZCRW6Iwhv0M8kYSL0IwDJUBhHQSMKem5w8dFkmsKyFAmGuS+GKK+Ca/FTTthYc3VXsB7G
# DATA ywyWYcx2BcBFfFz5Qyn6gpwO+GEyZn6L7Yz/E5mxOIYsOlVhGvQA3hIuPEX/Wd5gwO2oTTpyrSC3miesk4lcYAx7Yv4Rw9LrRpRB
# DATA 0uZqqZ3iDpC5RfNkqv5kmaGQw5WxMQEbghZoGF8F41Fddjf9xL6GBN207A1EUOq0jWluNHVAxFUyJBcGoJ02jDLk2QvGoTOPetTT
# DATA iCMzcaCcTPzRCfnkeb2ukhkLHnizgbFvhTVxaUDvTO5hMg+XE9T7UaN3wttIIaihi88zdiiUmAvMG72Vvn9KCqI4Sd0o9lP0tJAI
# DATA aTU9JCyKKgDCMfCWBfNbAG+jgRwEI2H4/msOGrHxfcJb9QWiZhfk0/oeAXyN6iP0eUgb8Sh1lg1FJxDHEOUyaLaRFvOoIY1GMXsA
# DATA YLiraTpOL1F8gAUZUIjB4Mdy+8B290fLMUjvMVEMTPZS9oW0R8MHlK5WSwmdrw9eHVsMYzEHux/6jMB45XBPu+k/BxRMhvB6a2ur
# DATA h7vJU/5vcrEq4lBEGqM7iFEUOkiAIVGKqzno4DBvLOIGLoesc5Q1QDTgVCUaCMtF1gMQ/TAByZEfxMGYr0bzXbcIh2bsV9HaY7Qz
# DATA GwUldR4mRCrCiEuEIhEvymZUW0EPzW9NFoDs1MvCcZBMaCYUoF+IoCLx5Zs0BUCw42y3TSqyAVkDh5/jKXJVMhiBlaOqbSu0pIvU
# DATA eZsTN03mTGOwWyuCTJmZxmZhybxybMLadRq+2a9fqWSSPXaYGakjK5vLNlGTEolcyRwFhgWKjp8mHE1DxME2SZaTctY8zWZg1qfL
# DATA bEy5Lp7lpoJfJMaDNB2jF15SYu51Zj313sTxDFcLvde4Wfl3Zixa6XPVJFR4prceekmUQnKtIy6R2OkYTJorpVsYT98EKpiMonsA
# DATA EPwFQ7BQQ46+AXqUT+0pgXFJGwcMNRM/WOHjglap8lS7fm69jJwCgYNQQgZS1DSVzyh+DFLtJUHVwVNbAPuhwD/svtksRWY3N25A
# DATA STLg8BKqtqMY9d+uTWYvlSYnOrDkUZXQm+29Lyilolvk3V7aqk5EK3ReEu+KcnnZ9KoYQ+xphUAtaqeMViVoFUvgZST5GUZwbXte
# DATA UCMllf15KNZDQNSt5TosJUVCsyDJS8RjA3TA7h8MLV5j7kmEGQWeN/xOY1AGmAlTlpkKvAdsScyUz20FN15fqcBi5ZEnSKDPJFvB
# DATA PEAjRyEVF2ttxdZYg4mFNdYzcU5KKyXmD2xtri1ay59WjNZJjA99gdDG5xg9jAY0n2ZZnKmgbGCiWtbLNyCD2duNgXLe2HV7l+VE
# DATA t+YBHiCKUAbMloiprvgBQWoLAzGuJN+KbMk6LMtlMI/GGEFHbRm921e4HdBhTo7AOMobHhyBn6Y5+8nGm7IyjUJ2E9yy99DyqoCa
# DATA DyZJgsTF8tXqUFKmKAsriwFY5srC4iN2SkU1/8ASdldBdk8wBDBDPId1Xg5PeCvDIk8RF+IHckRPfhTbc0zkznaQGsFfOQJLWo42
# DATA aC8BmSikNZNWTh5yduZp2e7qPEwdjGOFJ4mKRfEMs/qmCxW4dp1EnOAD2vWUQzek6DgJSo5iQlzZ7QEAG5K/XUUsldOF1YMJRjtQ
# DATA Cmi/eR0NOzRJMUx8nY6XE8kDyRYpZh3hMyc8qMS3Fe6demvB5SWSLcZREwWpQRFNfpE5mUtKTAvknnJvsipFgpGzSAAAR9FJC/1X
# DATA JFXRG8aw2REl4psyEXYxTtnkwHDQlEyrsuWjiDn8v5qR8TiGwZJT8MzGQw5jS3wTjTTyXXUElNOzJeERqBciBF/A0pRKQNeVUeLK
# DATA 1XKLWY1n5FYGPBYR310pvqwA2wS2IdDNOma4ETcr9VflBsurIExL09iIQ2AxIgj39Fg5BzeJcjBOQGaQXkXBtavbjHRVluYLr2o8
# DATA xtbTErqs1SXJJ5gmOmPOK3e+JW9Zrwj8aDlnr5bqmTvzQuBL6YQj90Sf5C1V6XTEZTjjkwXxv9kcA+9mjpb0lHWzuk88nHUwkJ4g
# DATA 5HE/YKLhbRzM2XFqNck8ywek1LsZyxsiZDDeCROW2sfOHXYsEPgg9DGkgpEDMfaU3BVhq9LeLMxI7JDyTj2j1N7nLWWZbC8CJx8w
# DATA FKLdrHT51cvX22PE+o9e77qKQ5LuDHJ3knKkXbw0sI2ydCqJHBxcVmOhHWNHDpLMM54mrZQSxWCWrUmlE8V8FTWjsltIIwxQ/xPF
# DATA n3UqoVGLM7rWnL08kh9hLYxLZwiVnaVYBpjSqlTOLRmDmXLZsAs2DcMgI32JzT4MT2NMAI13/I20JE95a6007agcZJZ5ejNoW82T
# DATA p0OlqvWGrLGs2LhDsXVoS/I6CJo5vkFeb9AoAP3VS7T8aaswZTDOa6zgMbaMv9dNkCxfULFV2Pcf3KoEFfMjD0wr7I2Wc/ax8Uqz
# DATA i1ZrMKKC+5YN+SA95axJCy2UTMHBWoKAQnezEraXFeixvpJMPMmJ4+2pMzCFjKvsWeH9TDwKUWy8Ibc1j/NbmTllNqolycnyFlvy
# DATA kE1aNECSqRcCo7S8qSDzQf/Sgt2aWRZQjzcq0XaUcGDNW7EBThyF/sZk4oJCm1GqSPmrdaF1hFC5Au2TMbYt52aiAytXLN1EdDOk
# DATA UI7DZo5dhppHvHIXLMl/Novj+foiXce/nAilU98UNuksQDJl65qDYzGlWDCeSmLDZfEy11c2x+Rq5owjYuiyHBK71QnHtAvEwSEW
# DATA qrXNIzlFgLo48X0gEsstZ4GFGjm67W3XQCIxCZyi9imUbxokeScIDbxLb8OhDuhGbnyhwMR0Ig46qNHKQdm2RoBYEpOy5rLlhJV5
# DATA aqIMCp3p4y3wzBfNGZaCTFK0fWLYM3bSCGab2DJPNQY5F0xAGta9FIkVnoMFG6lgTmaklIqg6sAvCc4x92bOQJCPFg1w2OSY/YcJ
# DATA c6iMw3uoUSZT2VecLKimxawkP9m6F6XL4WK0HHN+vvHFw8Kk42vG8ii45hR70ggCYo4vcjlEWnvQYoWylawkIzQv6v6agygnk9hb
# DATA 3M5IX0s5gwyIS6fSAHGG44A3v4Ldd418FUVdyhm+OD+4z5OgjRHQmTeTdJJr6oERvFRQ8hLFb9G5TdKJiHnGHnIAnA6zyMkXBAyz
# DATA bLRKV4r2HORqsaw+yBzH7bcIKPPGM7IchXG0RI2WUYUeVj0Ag7ucUtckw/EXGE9S9cgzT1oA0hi5/djZFEvynnWKh+bieWsHnLvC
# DATA ZugB8Sb6rFJk7A1m5cdNYFJplNWRMsI4Qnd5HXMArtK5ZGj7b+JbRi6zusT0rVgrIViSZ8hU55yZ4umHrMSHoPLRHACR+3glR2vo
# DATA UFm2Wv+KHfDQ2+JlS0zVi/PCRIJvYKMvkRUsp8RBRTV1Tm4ww/IUh8QTbSmn7sFyYfCBmQC7YnhenJ5Cob5hTMa0GyVBuhliqgce
# DATA 1ILVOxg5gaVpgUnajkvF7MXawsE40GXnpYzkMB6bYDZuTXaMpY2H4RKtpczTYT0WfYEaytqFkjsxsn2L2KWhS89ZS0zukHxiS65p
# DATA FU0yjGbxYomHXJVe6bHVSkkb1VJHoQthRiohfAMt9heSaLtC4+N5u95ghVRy0A1j2+705DTaqh2GB16XC3W0zPiAtTeF/CZegid2
# DATA WajhWk9TDolauh28vaCDqhwsQSXu1t5ZOYqUQ1KsPTsYp9Q1nXBluyg9ojrpkOXGyfHLmqTu2NBbFs+qiRcz1AIv14XaYXZ3yrBG
# DATA zZCSsFVUhch5OUOXLGcJSFyE9qvZMhoLc2si+sSgUFVdCMkrIEfTcvJQpygitPkSeErDFwU+iskpcXMVTwsBGmRS8XikUwpUkC9C
# DATA PhZzUhDJKXM8ztLS1EAAy3WSjhEdPLnlmFPWkFkv0hCz+0Yihk1WWRDO0yyzO6JkhXv2AXOElaustF5yetmxwNKNw6dw6GXto1BH
# DATA 6jx1TB/wRmeVJbrg5/JlVyfLevnUMbE7aXRl/QF7Jl6IKiBoIzcIMKAJ5BhRxHKKwQUKRKMTUFIBxHoCXPUb/q6Ja5zF7LBcs34z
# DATA oQI89DSP7fQTpG7JEy64D3XEZXirclL4BAEfaaNcu2nMB1zmsRJ2JjDV8MqBkJNjEruRKI1KIeAokgogkOoIXICzJ/goF+ZKsb0N
# DATA qjIfHbGTtG2nkpOX4ClByiEb9rMVzvdgXhcZ0kEp7B57lVV2tp09qqOZ7H7DJ7L3SH03kRlPMfJUnc/lvjnoU4IFVRHgEhURTtr3
# DATA CqkSmEDGgkdNu3wGK1JD2JVUliSCkwjkgDofvAC2OUklcaR8EBXjDRZyHAfZG7loMMjNSPPI4V9dQSOCOuXXMvmqEolJbwQMeA+N
# DATA NrCc0Bpni+NGTTCX4dyomSQ5cpJ4K8BHDiHMsC7xVfFwkI3kRnvczDMKw6nSBORxLc2CMKNR9tICl5DOXqjUL1XyIsVzQ4rb2sTN
# DATA h0wkCQxzOgDOEvD0GlJmvKjKRgQZiK7omC8lm9HCqb5r9zIJN12HHnFg4bkk5ZDlqBIRMGaEcSQ6FJIopUH7lVQKb1m4P/NbXWKe
# DATA rV5+7KeoT6Kj/0QfoyTTZH6tBZU5qGK5gDl8pdM+wEIj9AC1a9d+phV+k283Vz7AQrzSk3ilimgymjnEhbpFwIZ0smCIwxpucZ3h
# DATA BfSgbSpHwsKKXSZTbbQayoROzMlRflZmwpDNpuEf4vnR+Rvil56FjRs6gpZZXj7tVGEAAl3ChMGParAAsphyFo2dFCT+cGGVP4Lq
# DATA vwQT/sDB73RuYVzb2gpIHiCuYYLcmJGGAQwkolzG2BxMEpwOZ+iJGUHu+gnQED7lkeumKZuHos8RLjIeb2RTEAaFJ1MnVcxATtkB
# DATA NujBwjMIvnWzG5DHZs70/Ko6FZpbKuCJNd5JXJGGPAZ4lGA5EbFLYFjadk6NRI2B8vlMG5F6nART2qc+FAuKTUr51x4Lp9IJS1Y7
# DATA 86dcKlY+w4IkLToSQCNDjrQmDnFPpzKSUoIzlj2Ftr6KuOisUePaViLRTWOLKI9NTBQlkxNOEWcbJZBtXpZuY4nVlZlbAZt2SkUE
# DATA nbE4EcNqRT4y6mM6I4UaRaH+k4bP0x36VoekD5QVIeCjGE4+r62wWXK7TCQYMnRnboWq7VOfVrUqN15NKVslUKOdRdnX2RK22LUk
# DATA rKyC3/gTCFhWTdMSt8sqXZ5m65FKTTJdp5PplCz76E2dUigAAYR/cQAUyNatbcCbQV4nQ0+ICaN1IdGTVwg6OMqtaOW7hQQka++k
# DATA +d1UV0qQpFpLSNUcDLWSfZSepEtjIIdbKJXZqO1PPbbWkTztSINMVix+EAUA7WaDzIlkyn4DkwVB56b0GQdTHyi3ZnLcmMZHsZaB
# DATA 6qspqJjahvYrKpQwD2BM1kkHNsb1aJ6MxtXSrtNELELKC3PPAy0E/Ngur2SX8FA73Y7xEwtZWHVGikd3YvaDoPspgGezK4ddtdBB
# DATA 8aWVEkWqNmb0cRkwMpJLVbqF6K1zT5dq47im5UrOK2w++XHIC8CGas3TSiMHacVzS04vMCzGpXqfcwYIbPZRMnVR6B5EMedVkV4D
# DATA PuJeNzlG0rknnWPhItrWuHFGEivktgYdwISoOIGlk5DnF8uU8aHWXtOPSEsZLWQd6ASBkOdLsEJTwrlzZOZRKPQsFFozKkxIvUHz
# DATA SOLMmon38EykolPC2sAomWP+RzKJteFgBJpwGOh6Jb2oM5+sYdaMzeXlwTWp8uFSQn6mV43dDRu7nuRLADgzbeIyUOh+M3wBnxV2
# DATA l+ts0Y43sx8RX3p7oXNW6kSgxkQWlEaESoPQA9A0cS7Ffcxy1oaG+iKfmR47klSGhb3Q1vrXrSNa/p+ArkQWZKrrVmDlIKdcoYr8
# DATA Gw3QycVF/cXzthrknZvRMRvMaxRVUwJ7X/LZKyfFX+UO2mGLIOQSDrkzUSAYOe1DAYmWAZ5Gs5NErDN6u9MQuGXACcm6fkcx5Y48
# DATA 7aQOS3wgUKEngEllxz8QiPYssAQeLCJErF1ThjLuA40j63gxKhMUxXTK4NhptsifeS+6ibZlcoOzp3OHBWM5J8wWHxeAsXa9MHE5
# DATA VVayCG7tLnSY6ZovfESOkVw4BsnEJnqEiCmDg8KO5/I3lOyKWvGuknbSQBTn5+kN0DIWDAUiU6kl8AqVSNL8ZsW5IDfa4chTxZ0y
# DATA S5Ut2ojaaKjLUdG61g/YFywrwoVHaMxsySEC0rUcpLr7AF3CUkQFQwbqiA6fHUwIY8Nb9zSOpS+aKle7U38NfWxoHpmozBpr9nac
# DATA RkeCeBQ+TMhll+yyUKxumcgqbpQx2Vgx55uCMajaUH4XKxrFPibx/JJpxq45RVxt1UblrGjO4FV5UFO/ODtJ6ebQDSEaBIU9V2S9
# DATA 1gLbjINzPjA1VTfAbBncnIaLq1x6joFw+Pu2gofY4ohO+rHjhAKPYC0Aa47YEFiOI488ZUa9wlBlki4p9Z41LFCVx0uES07T5c8K
# DATA rAyf2VPQxLoCJlRgvPxzSmJf5KqNyuE0Ld7j0QgTnHJKstjTyHFKDKVMRcPkOJyOR+YOjKOQp1PZq9Rmp2CBmH6ePb7ZrVgPeJ7e
# DATA BmOJX6VWehqfNTKweA8eXDd6hZ4x1kDA3Y0pXUytbgIthXvW+bgerz5lb9J3CsbgwcclukEwqHWpTHXPUsulsWHUkYlQ1FkaAUvh
# DATA LJa6yRSkqsfBmDciYmauPVd2aTIcx6Qh0dmJVqvhv6KxM1X0bMoewnS+ppJgcgoi7ibtbaU8+LKDMK5gtkqjOdVL1GMYiQ5dsbDx
# DATA ZKctM1MZzyT/q4QBARP2oQ21Lv8mpyacdqY0i41wiR0hX3N+9kDYxJFVHWJsO5d1x3WTPjTGOBYWrBS1BtYFRScr9erXupIPWL6N
# DATA AnXWWpNyDarbFFVbfVzZKyYVj/JkQY4/PsMrwao8Suoeel1E/VORYp7qSpAoHERlqHKqkdr1ZYdOS8bmvezZblOakCkuUpdlTMdr
# DATA puyYSXNQTlJPlihTp7LpgBUV30GksUsuoyY6ldRxB1AQwJGZ+3wI0cBsKV0BeS70sXisujcfR1jfSXObda7g4hjWFsN3SXAFBaJC
# DATA 4XGpBcqPwpWUDc4Z4bS7eWubIiRcLeEeNYRHl2mvIgt0U6lTipgjzayD6kQrEUW+pTV3isweprfKBeJB01h8TxwKTxbsW5MzVBio
# DATA T8VQ4QKnlAlEJR7IiqVQZlUXPpuqnguaL9VKN+/weNfxNODDh1SmfCkee25hVz6sIZNJ/TVa5TVJ3c45RjjRgDUKXZ5R6oNzpveK
# DATA 2RbmpQjDPmpN/RazjXLqKhb2AJjpvNuY9e1pAVA+kbUyPdRWEVTpAjdtl9z5nq6QTbWhMXdRndyNHjyCo/PEA8+U7NWD5I4HaMFM
# DATA EX+3uC87EryFDnGi49NKP1WHoVbMFeaAHsXUJCabZFEM0l2ykRFjnUq2Ryg1RFBklfmm0x0uObAxnGS2r0VX0Kpu6BHqNi/yHsGL
# DATA imF9CulHQie0Jca2iaTtH5Naj1X3fponFlU+T/tfJDqiy8VIZVEUCcrUz5GWL5U5rKRhr+C6loKbrHMpzwoDxofkys4Reu6bLHe0
# DATA cWqnXiR4dBEEDCdRs6aiApeedGDOmIl/BXVXJodxEl/HJimC9hwWoJ5ny4ATo1hNhklOY6dEJwrVsZvahgEoXmbma9ZpddsUJksN
# DATA sziXyraCFmLz1gtGMh21puhfGQ8idcDOz40zMVXLSrpotUwXu1H5tho2JSo8HajAuaqac7ZlVLCdpyU0Qgn4DD5KA8dFzYQszh0s
# DATA FmXOgrhDsLpHjm6KJ+vj96Si7ubRAgOtYV2MeULCJJ3f0gnQskJtHH3jknMwNyuThzOz67oOSZY3V1iXzkyJKVMRgDUCY9jkUoW0
# DATA zmLSgdyU0NVWh1XpyJR4zRvE4rEhldUYvSiSDHHq0J6V1CgRPk9iSEPUGyWR0xz5I3+YuneBATQJICQAZ8HthHKOUhMukBGcuglS
# DATA MkX5UKVU3S0nxgtLyVWKs8fL9806WV0V0dZs2jhXmYsof1xhbyjnap2O+9jkk2f2VCGzyBPcU2sOO9OJrJJKU+U8tiSWGyDEOk8z
# DATA VRu4xoIDgwwABx3/40TLaVQ2tN6gkmeeidKhjiNnih9SzLVk+0qgBGGLySMQcVUCIVDD1Dx9yNLFCda1F7qtG796e9N/GcxhtdrN
# DATA Zp+zfa50aVPLuafPSVBhs/lSx+7EeLaSZ8gcxjTEhOoDijFpbroYaZeMU81a0keAr2nFeBi7+YvasW7HL9U0qdRSq93wj1L/dAna
# DATA BTWEtT6mymIV/wVf88FaW67uHDsjIqmY5VeVPUhl1ZZUsYRDFZbOaACtqWwyTGGIklCnxKshyoJpt6rSGiARhSyOq31Aq9/VYQT0
# DATA +NgsxhXsWSoH+NUBriyZLMeLYBpzoRzOmCtUinIcAKqchzqXhT4Jmrp5TcRKwfNuO3oEQODuARXsyDuFFDdE1JKjzkS51fk1iqKT
# DATA hgsWPJb9UJYbKT76IKPWc6zdCm8Ba5lYot7LJUTK+RC5mol9fhptw5S0vtS5PMHBkja5KZQwmuP25RxJlTHmHtoyNXZaGw284yuF
# DATA +R2Jjn1gKo0/xVxro3Wuvkblu+boCd5NGqKnkULUUTgxwmkMVtVwtm71TTqeLqdhVb+f0wTH5ixqsVg6Zf/RkDKSp89kkq1mlV+v
# DATA 0YkOesgXeVnxm1XFNLUAU/Ng5U55up1rR0qPmT58TNpYUKTu6ULW+hB8ADJKl++SU6WBLmqhT3HL9UVSqKUUGGbEdh3b1efeJfpq
# DATA H2zXF2941sUbK65IUQlF1nVEkaN5c8aH8jhoX8N3JUht6OQL0kzfiLTEMiWFGJnSlJx7OCSPufSekVU3/PAZQzYbPFMUxZTBtatf
# DATA 5G6ykCNT5TnqlP1hn99wyn9QTpg+V1ks2KISr81c9aELKlqgi7eQhk7nfu3cKbWnHoEC5Ekd5EmwQvDyV85FV47DDeeK8hTITQod
# DATA vABLLpKzYoEpuzaXvuSyLutmG/HjPebuJWbnGBtElMFfqukIKLC78wgB6D+QKoVYOGqWzBN9HFvSV80lRYhZBJazSvGFCI8N4TVW
# DATA ntzQQkMAzYKmMRGdDeTbfKpDlorCAD1cBpZ0U6SLJcwfyUO1mC6xmqJOF/T0OQJJ/1XGhs4X5xfcI3vlCPNyCFuT3Y8HXow/nbUm
# DATA Ub0WZr8RNJw9T+zJ8iGuuDJIXDoqGU8B6mlA56oynQOB71y4tMjTkGdoqJhUqS1DRtetdbcSD68MigfJyWQghlepCoGpvsjNqcH0
# DATA ysC0SJ11SRvMwmIC7by95fv44Emk7robLbFYk5e/S+7hvYA9ybGNui6m8va2konrzk0gdMP1BmV2GpEVCVJqFuOFeldvKA+TUV8O
# DATA aWmVgq9ngoi9FP+cnXNLNaEke9uzz3xYpdpBoNpvWOppTknHU+qSEJ+W5EyRPip30ynpT5NSF00SiYPO7JAnsr9uQx8OYJL6Wo4H
# DATA INP7cv9k3z849Y+O/a93T052j86+8V8cn/jwwH91cvzFye7Lun92TN/3f3a2f3Tmv9o/eXlwdrb/3H/2jbf76tXhwd7us8N9/3D3
# DATA a7wX6md7+6/O/K+/3D/yj7H7rw9O9/3Ts1184eDI//rk4Ozg6AvqcO/41TcnB198eeZ9eXz4fP+Ert96AqPTi/6r3ZOzg/1ThOOr
# DATA g+f7Nkz+2u4pgL3mf31w9uXx6zMNvHf8Ajr5xv/pwdHzur9/QB3t/+zVyf7pKQAAfR+8BIj34eHB0d7h6+cAS91/Bj0cHZ/5hwcw
# DATA M2h2dlxH1Ki2qncEBvp/uX+y9yV83X12cHgA+MI7w14cnB3BEIS7XYZ87/Xh7on36vXJq+PTfRSmiELoBBB+cnD6Ux9mIIj9w9e7
# DATA uiPALvTxcvdobx/HsubswTLhdP1vjl+jtIB5Hz53kIKI2vef77/Y3zs7+Gq/ji1hmNPXL/cF36dn0Km3e3joH+3vAby7J9/4p/sn
# DATA Xx3sER5O9l/tHpwglvaOT06wl+MjJKFeg48e6IDaocp3R3ZxhNSz/xXSxuujQ8TCyf4fvoZ5IoX4LoVg37tfnOwTki168L4+AKBw
# DATA 5TRR+EwUdXoFHhii+AbI69h/efz84AUuiRDN3vHRV/vfnHo2RgDHhlx3nx0jUp4BIAcED0CAGMI1e777cveL/VOLKnBMTy49rvun
# DATA r/b3DvADPAdahMU/ZDQdncJccVnhB+nE34X1xR6QMHkNvdewCZD4jhTRwNj4mw1s1YxdJEj/8PgUqc97vnu26xPE8PfZPrY+2T8C
# DATA RNH+2t3be30Cew1b4BsAzelr2H0HR7waOF/a3gcnzz21wYhmX+weHL4+yRMdjnwMKMQuifisleAWp7W6h4vvH7yAofa+lGXznW38
# DATA jf8lLMWzfWi2+/yrA9qKMg4AeSA4gdlRD4JHpLx+gw1IvPxDU99p4YiSkVqRw+r0SShsNnZI2BzZ0IVbOE9bnBDDWLSfcYoFLfjw
# DATA EldVltx44bx8QI4TzD1UDuMbtoKWZO6RccPasfQU3KjDQ1indJzymV883PSWboPIPPSbDrN0jFUSqGg0Kx+ocifXydiCvcQv55i9
# DATA KhnZORNmDqO4iDDH2rNcITKdEoFVHUDMu4VtgfxoOUtvUPySr6XaJQxw5t+ZOnXwDUqxI1BHpf9Mhx/laiK5OXJm38HAlbTpxikJ
# DATA rwmQl3RoNQNRnErwbpnlDgnXJayWLbiYFGZ4XlE4RmcKS0g1WXjulbSs5MTqXnK+GMO6dtm6fVoHJzNzFuFMUgnrmHEfiC/Z6KXq
# DATA VJzW61Xq6AGZRFkwwokhvPrtib5YdCFHcCjjzDp9wZfOYLxS1WAf33qkTIkz3Cr+6NZbpp6oi+yKnEGkVKsiemTjrIXm6soxG7F4
# DATA 5eEsJd8GO6lUwaPRUhe1xdmMUNsEnPwYEUnvqnJ51twrGZ0kk26H8yQeYeAt0LWjJLbS+EnuovkfY3G/n/j+j+n1VJ3C/AmaeEmm
# DATA uic47AXe1rdMO8uaLHznVmYvWZQHnx+j6QbZ4xXxujJJCga/ybeZe1X3qHCtaKE0ivM209M3bV1hIEod0lJmJ2wfWDk215Wihfxf
# DATA KVtP7fuJuR/lJDfsZuTl9SXA5Sp1yTfq0mkcP874kTvs6d50NHVVVqBNuTq93U20fLBvz6n/ZrDIxhxQNGbFxP6PrxaLWbb95MnN
# DATA zU3jcrpspPPLJyoT6MlP6AhfRoaAU4EGa70wd6QgCV9LTgX70SU8T6dY0gsvOAlmmNQEc9P5GVY9xjAwFy0ypHzb8T1uSk/f6Xhr
# DATA EMWlvN3r5pOFko4sQ3TpGL7Vm7MzVcX7ci/43KY86CMeqlAHUzneMWPudWJXtapQHPhr6iovcpnxObk4iDINA8cYgYlfx56OgkU6
# DATA QZyv4OGC8reZ5Q2X8p5SYI5uetKmHEleUjDUThjGi4VkPZnzuuoCpqdEA/r4wYYyLHWANV9k7psc0hGNhKkYEJfeYmaJeLLNTQnq
# DATA fr94XqOsOrT9YGvy9WsUgcRqUFwNTXFDowutmXQK62p360aQFzq3waVPJHrneknWZPAHsTj1PqIboAET3oO74Qe/+/c/yT+wQQ72
# DATA 9huT6Lc4RhP+9Tod+gv/8n9bnY2W+iy/99ud/g/85veBgCUqVzDkv9P1/6G/u3AuT9dHsTzvJJ5MA4wFyQltPurMRUTZHTpOFwvg
# DATA vZjNPY3Hcg4sQjlN2W7kA6debki7nEZS44p4yfpGo7mOYcyn5qyL0pL50lwqOcEqjFzZITdbNihw8bM5i6s3unIWiqrlTFLVXsIQ
# DATA 7UZTe/vklBr2z+/D2KiagjK4oMuATB/pzRQs8739I1RUnoHChjnY6Tg8OdtT6jehRJW5D29NST4FNAfRAGaT0/L12YtXh08lCEJZ
# DATA kSD5AXFPpuoOzMu5uJLPMAllnZNQ9ChottFNEupqKrrLBzGtFg1kz2s1fwZ021fM+hI0h+WwAUh8Mldr8mQYhG+g8/r9rWAhMaH3
# DATA oWZTKixa0uRnZ4enT3C51hEdEovB8z10KyY5d7EEP5ONHLq5dyT73XV6t7rZaDaaNYVqRWANsK8yQ1+0qHv7VvkFh+SYBmI0Xf6d
# DATA 7H+8lxITqBrhz7N/G/7fbnb7fZf/t5rtdvd3/P/7+PfkU/9kSSUBVXFzsCo5hYJYE9h7VEv2mC+g1PU/rgIwcTMs+ou+qxCPd9EB
# DATA A2Ctnz7xKuiX4XNZlaeUkLzwR5m/o/TkagVZxfYoq9TU43B+OwPtM9+EfzbN3vmv5kk2CfbGXJ+Fv/l39otPwFR+Amos8aMBWPVY
# DATA OO/J78+o6ZOQ3jQ9RkN4t1qt+Ts/8d95PvzD5F7+hP+4ldyQDk2PKHJX5YE/b3CvEnb+vMG9f94A8yZZVCuNSu28eeF//rnfrPk/
# DATA 2fH7/udW1/gviIIZWB7b5AarPnIO8tL67LJSazAkry5rVbdnAV5ch6cLTFvbphRhsAka8fS6gR7mZ7un+4PXJ4dYHOPttt+u39PH
# DATA GVga6XLxEi/ty7b9VnMA2xUMDRCPuUcb/Mjp664OqwdmTTwJeLYwanUVOLVGFqPV9ypAA6wBBlS1wu9WaojOCrv7Kv5dzYxy528T
# DATA +6eb2J/qn8WhOSU3pCGeqqxpjVvegZ29ACXDIBHN6ht6bX8+T+fVynNhlnIqb6xK5GI1BryWkbbOrW/Po6J69+5qVaQ5KpC8dxWH
# DATA b6hTyVfOeAj/3Z335AkrJ0pkcQA88k//8NBU5gPjngpMBJxLSkdBKMeZK+Xo2ibQmQqxstoCL6Vz0J+OqeAeOTDBnMdaxglehEOl
# DATA nXlvk0A09eWfYl94OibC+2t9uVLLnySisnCmFadBg10uV9voQikN2W1mmJfqTdxUjPRKu9nuNbdarXZzA8hnEM+DQTBGu36gcyoH
# DATA VEq+sm2tk8BCSM2Wk22/0tpqbkTBcLMdjDZG7VavvdFudjY2u/1mf6PbbG/2Rv1+q7UZbvbC4eZwI9psxc2wvdUNtqIgbvaHFUNT
# DATA 6uSs6h2I+9wh60onjPrtUTSK+1HcbcLrQTfainthGLTam+1ws93bHIVBbxj0t/qdzbA5BIi6G814q78RRt2oX3G3SSUcBd1uP+wN
# DATA h1ujuBONwq2tdhRsRP3NVqs1avWD1lbUa0WjDZxMe7S5sdHtt2E2m6N20A6CrtXfBX+8q3t3it1lfGv7Dh5NWMbI9P7g9PiokRF7
# DATA AOqt0u91vzqo+9fEFBe3sxjLZvg7Ozt+ZYhkuagAH7tuLFLmKsA8t6GxGgLpxx6AeXgjJO/9l/AQtvJV0O72gHlxvdcqQ8Vj12qN
# DATA KLmMM9jxV/Fb3ECqPLO6dy+ODmPQAjMF6yxY4IDnF3UVQAeKuqsJiSQjnxv6v/d7ejIMG06Iq+lW8OEnu3PQURtJRn8FGnogHVBJ
# DATA i2mIPQAvkGfPlugvgrf4g5qEQ6AI1HkO0Qh17QJAvSKUCBw1w7fQo1NllGLxUkwLpjYNLMmthynFyTk0AWycNxoNHKbu83cGRDO8
# DATA eJzFjwKOx+LXhJvya0+9O2t1xqAaKKwZ3Dso/wRRzsNU/D/9U/8T+rlBEY7sa1D1q5W3sO1b2xWYmgxFTXhwxsbwFsvn7PiCeTQX
# DATA qtIPGkLVHpgBFWTUvY7Cp0HjTo4eJ0Go6bHuiMfdV68Gp/t7J/tnmk4JuHXoBiewft2qaFp1xgmTGTr2c0M9j/n35LpaCeJsHUZc
# DATA vwwnFVqdOs+qAZZNQNQHgrXVrqlu6UWQiYtdsFrOgstqrnWrXffbmzV3jQQ/mP4VLKrn0olMJdcBvlxX41Cxomrtoma2eGW5GG0i
# DATA Nu+8ILudhrpmup9Ng1l2lS6qilWqxWdc0M7G1QLLDSM6w8aP/mQZz29PgpvXUwx7VddO9w/398645YCCOi9Ojl/ansoBy/6GdPY1
# DATA ZbVwe36yoxSCNWchuEjiDgnxU9Ah+P3GJJhVF8TbGmZQhTxr283wLnOg3fPzShBNkiksFVHAgL/hDqtoo3QAq4M5dJluVfLo4sJm
# DATA DLg9CMQGbLMqjgbaInGV3K+ti1rN0keM/lCtAKSjsVxijDHs8FZQblQPgw90GBh5i//IzQ4yrZJECDcs5HwxWC75Gz5ESPDzYp7+
# DATA PJgOVEll/OkaQ8+6MXzUDy+MDCJU4QBlnaoXBshm8Id5Oo7tt3F2yeUAtiWViwPFcYlnlIuYlSc8Y5sELIlg/5xMhxiJg61k00eR
# DATA BM7DYIpxGrojJInHUXZhceIYzzUD0yW8Ojyf35YF2fF1Lyx0mH5AiNrkBEKUv1b8z8wLT3NdKvltKEQ3Bc3YGmjbasJw4HOBiNH1
# DATA 1KHET6hrmAR9y0FMdFJZRYSUGIe1E7nVU505/FTIz8BvTsfcwxIqwhJCvKhxej9P4DalTOFHLcpWMHt850dt//gEs1eeYZgyQj43
# DATA mKUZpe8RQTIXqfM7tTzy1Vg7Wi/8vGEo5OJzDQyINqYW/KSnTIwnJJ2oYU2tBgwXrw3jR5/AViEWHQ2CBcLE0oO+XTRUkYJqWKu5
# DATA yydDNzCdX3oyA9OPAf4Y2CPT2kJPD62rVjIEA2hfOFRawFQS4fq64xdnLrSFnAGJkz/hPoA/+R4zCprG2C/qNWrLnmO9Qvgu07+o
# DATA XeRfhIndK3/+gxDbj96pIcw6VdYqn4WfwX9rjZ+noN1U6pXaHZPi2o/eEZHcrf2HwuzFhEKmo9jGs9uDyOJCOTaDyAe2gqDWch6C
# DATA ks2Y44qV/Ct6R7sKLfTe4Fc/bwj/g9FQCzNP9IMGWH2XoASuoAwZm6r5TFPFTjNbfy2ZpjSTqeaHLJuGnoo0AoF9iSBb/Js4nPX4
# DATA QWrGIO+SI9SxBgleLAOexrfGCqLIGav4xp23+puFCtlIqF2UyVZHmtasDU4pWulNDf9zzj+hns7Kt/VbDjKmyHPR5rBdEl0YDb9I
# DATA +dTVRS3XjaHlsq5EKqJCvq8kY6Hj87DEx+TSd4nihEoRg0RNUHqhLw1dPnkLSCB3BnEmcpe3zAwHxx0qnKSunZw86W1r8ncu6y0V
# DATA BjVHjSAVn22FMgVC9WC93+Dha2X8QFYTrToyqbjjsv0jxEZ5a8h/9HrYIqd824nncxy9YElmhJ4NJSMFZo7AIAIunq7exLozbdzh
# DATA udzyF6RBDlGmB5Yp1XM2cMn+uyCHhbE0LWrV0MF/8I2Lsp1b8httPMbewxxRZCQGVTTK85ISPle2+SfpVgSLX8lvtrscxd6VG+A5
# DATA ewxDtFXbAFc2bTC/vD5v8/4BaGMwGy6vFpWi1jqxXXMP6mi6NUl0sCHFU4b7ZkqZcAMs+cGVrAYYcITvIkIH7NAemBHXKkVhalyT
# DATA 6OQplZ8JXkWI5al0R2XbBls1XEBqRlX1isTPOgr13nDn+bTQ+SdP/vg8WP/F7vofNde3Bhef/ehJA5NVycBjKUvdWEhZRUl4eBEz
# DATA rBaWfzUvm8yIIxju4l2vc6cGpGHUKtRWD8I3thgPbmgcqECdBHYZTsTbZkIUEpQwqH+i3kdaN783sj8ZV8p6VP6cUdaI38JiZ6dA
# DATA 0OyCAh4Pv2LZnhegbVi/5w0Yy+YaQVfU5ecF9wX0RDXNq0++nX87fXIJm+7bAmoVyxSHr+oNQDmnD3UYAv9ndSZdzbGzCxZ1XALr
# DATA kf5PaZ3zfOIszy9K1l3DZsyB/KKvkgRYiWdqRDUIkuObabXMLV9nEoBplz09x4cXpcugweSxkPJLAKaHjZzvnvcJPyp43j9msm78
# DATA xqb75ZTBsm+M0CRqSN//rLRP8tA/9REfaAw5O8aBCkn/qQ6TuA2rGh3nrQuccYVUaVFPC2KgqEaSQqcXpTFbAk2V7Ne7Eo2H2bn2
# DATA 2eVsSKtTJeyU9MgWUbpcNLAwPvD+r5B30OFqizsXWUnGE7a6NcIOMeRuvvKhdNRNiyy61yuOzMviyl4p7NR0HVlXOpoEIvJYygH7
# DATA 0HgcCCyRrLoO6w6HXWbBPIureQ7XRC8Z8SsLOTmQtLP1IfS90moJOWfqcqEnuZwwTRwDiHxVNNmSlBqjtG6dDFCYOu+tnCjRV9mx
# DATA n5gVkQaFVasxxTdR1yRUpOO4QT/JAyuyYgVHP/fN6hNJSaiVqYrebEwww/UyRqfBirYSltURVePXr1skyzR6q44Na5+quIyxRIuV
# DATA 5oDVaLAsTQOdXTpo8DZZ7GEq147fegraZEOK/kt2AepQmLHL8fQqLu6/ff5PjAnJGDsejINbJJvZ7feb/9Npd1vdXP5Pu9Xc+F3+
# DATA z/eS//nJk2U2fzJMpk/i6bU/u11cpdMNb21t7SXfSOdzOVpDJ3wSP7MMGlII1UERMmpw3zxPwzdYOwn2ZAO681QZ0fklMT31HZPZ
# DATA 1efRdIK8Qn39eYa3aPPnNOOSJjjWOBmqoqSv4KtqMtd9ZreZ+oiVF9RndC56HjykmChoE8APF8hsgQtWsafqYIA8cDBAPZGu1gb2
# DATA BdCiZlbTw+CdHxOpsGLnIRojxtdzm0wCzJqkxNUsHiBz8jwvirGO7mwWRyqCDVYt5lLd1LaV1ZZkiiWqNgClPLasQAQd3wN2yIFf
# DATA ENtV/BF6rNW2L7ArFez21e90tagVd8W10y+Rzg6ii9g8tVoN0hh4ZhGmc5kb6kPW1PiKdLTTEonpXqzuGStSFXt+B7Jr27+ne/Ky
# DATA OGM08FtWrTm2M0+LF0KtDdJEVmWPZGFBdBAJybURxfEMP0jrmo4ZqTvQEmWeS+IS/4yBwXcgFWh0AMlMTxqcV2APEglW0BEl8yx5
# DATA aE8b0GeeUAERAYIW8PzCsZav0bUVW60YQP4Z4Tu/sMAqWR1qKMtDopJ/4W4w0g+Uw2ki06iyXVBaufV5hbOR7Fnmn1hTdGZAujnA
# DATA XxUnOEVbsxhE8yKr5GD/oX8quKAb7LHKl5w55GSLjAsCY0YRMZbsqWRWR3E4DuZWGYdhPE5vGgVXrsoKcbDJXpACIu8ndcJlRa8h
# DATA PdoutUB4m1fyVOL8nEfeiMpLp8vZYzDnTMwiY+pgFQX/a8zuu87MELW96QxNl0P8EGFXohiXlAG2iDzCHPX5IJ0tpG93IoqO7WYX
# DATA 56qzEoJf0TA/UcfrJ6wL9G4QTaC0qnkl5KUVsVOFzkgGY2eVGS33+jroo/zhT5ZJDAaRZKrWFCumDL4oKzL1CxsMFM2NcRpEyDFL
# DATA RgO84tEEGOlT6AyEJwOst2FUZa+t5BOTXcK5ghjUwr25c5ROY5nWSIrhU0s5ES+vGTjHAWxSnr485PXaI2IXMqBfDqllhcTguzub
# DATA IFwQ+DgMNeYXYaoNnmRDpEZDmjLXc1/fzjuVyMtorDVkOOjQfNwIDTwpCHrVIErmuICVWjGK4n/6yL4kfsjBQ+pMJSzXy/s9n2DR
# DATA Y+6XD2zya3I0d0nFzvOYf4m/i1C5uLDxHEwlu05pJezTW6WW8FPRSxz2REjM7UAh0bO5IFu+vwCrTcl8NKUHSipXUSur61tNOZF5
# DATA p7XZlH4jMM3poNAO1/GapLBHUPWtIkzSnlreXNGZ/HyjH+suLO7j7FSGYNUehU1EwLl7lYiKaoaiXvKxG5LYH8CQVxLgZ9QgpWOi
# DATA avzO4/OxmfG4GgolYKUBe2edLKdT8mCxFb2i1ZdxMF5c2b9gkyXuSBRPR3S5T+WKWt3KiodEXwJV6XrLwzyZfQcgKCVhqsZ/aPjh
# DATA PA7emJxxXPxsDApitS2MO8CysF8hxYq7ZG/36PjoYG/3cHC4+83x67PB0fHZ4GR/9/k3FcUo5cDzYDnFolnVeZou6ub4m803LRZJ
# DATA dhgqI2B7yEuNy3E6rOoXcQ+tf1qpuWKQ74JqYA0Hsr+q8CXOwmAWmzeR1OeV9W+jd63OHfz5rMJptw32EcvojSQbZLcTPMpdrfEF
# DATA nAv9ABgX/3iPFKg9wDQFL3jaA2bnP8E0z/DNcpY9ASrAa07W2YtRgUcavPzbYtI1Jm8QpEkaxTvNtI8nGfhBtoO8AwUSmDeD9A19
# DATA rTmEJR1xtCKvBxkgVTvkZBQ1qqpfVHRkHR1ZaJg28D8dsDev4rfn25tW+JrmAXBZr+fJRBQ6oRMqAGJj1ZalYIrvCnzsB5eEMFVn
# DATA mm5eoZtjTKFkqokCxt61pUiTTU/0jQvB62GsZkm0U2S3wzBpucQ/k/6ZP8hX0ZqIeZ1PFYDiSkeS8DU8FbPidUtzKey8g6Ovdg8P
# DATA ng/2jl++Oj7aPzqT0Szvxg75FKoEL3BQuskZNKzKhYbLNC4ld/cxEf19IL0+Ot19sT94vv/q8PiblytAsvrMoRhrlUYBh88orl3G
# DATA CWyQYGUJJpQAJfZF1WUEFdEcvm3M1WFg5AGbd2fw397dHyEn+LaBwsfhB2WGi2IRkvblV/aCKLpFFaQxpGv+1un+zvXr2bRS1oG+
# DATA ZLLAZ7iCBv+K/VVrF7Y2a3BUUGpxX3iWsKBecOlhH8LWz5JfxP5P/E3/U7/VbHfUHxvDpvN7V/lw/4vdvW+A7o5eHHwxODs+BtZ/
# DATA 8sV+RW0UtVMx1myUet4F+lmSEcAss83vouRc4p0fc06PI+q90IIBaBhvejYEUVXck18D8q415iQqKp/yauZEBPfgoD0nhFcR9sn+
# DATA FwenZyffWGtqYG2gKQSqivjUSIGp8lg1bh/w+WbMW1GKj+1GMl259is6LclSEC8RhebYF2NxjJcmuM62QG5SjqpJXVocLItfiPpc
# DATA auoz4JQuxr5Fet/lKLACfFrC7Gqe4g/9PR7C3EmVTAUVOlCzSNOGv8uMO+JaTlgpJltISZNgKn0p71DdR68Mq+t1yazmC7zQB8DV
# DATA T60rnrJFioaq9m14Jh/bUl1t1yZzzRqprgImMulPKYlVmWHwbJquU0GYGV6ZG+vfAM51QsRSZeOur3O2L35msiQgdLWrvOJrvHGW
# DATA w0faRMvJLKvqV0G8T7EMziDIwiTZIeuAX2UP1EDZZ+9o9eRUC2wF6yvuB1XGrSoeU4tvP7Hcp2U5kcZ7lBOODmndFYBSSQPOUMRW
# DATA XQeZZrAkMS+T6Vsy/Cq1WonKaLp3Nr7LV1cz4YIn6FGstLhtinzk9Pj1yd7+KtZpeIpe7892KFQLepVoTkE0WMRvF1V4nKI+s4PB
# DATA 1fVN6WGGF6TPKdXpfJG+iaVsLH0iDoNRvAitnnmlUjn/42+ztcq7u6f1i8/ga90amF2xn5LDiF+Hfiqf576fm+/MoGk70uj32dgr
# DATA 3B+Ptr8RNqv/M/TU1sVNa3lsHZAAkee25yvLA2W5u/W+utfj7ZXtgke4pH8jL/SF6FOCALE6Vjk8ee4FckaiX+G2LBgpZr/iyfIi
# DATA Q6jllDhrGPXaDu/MdK7LjbCvQ0yXrGTj5LweBc/HI9RF67HawRpSpYSzFLpHP7vPutONnJVY0ZnRFmVos9XuGR7VOIkjNuRviKLJ
# DATA HBXF3V5T88YvglziAiuTfkpIpaohhC3ReKI5Dv+iHVe1j1dHeZXFqrKY9VzsIDF6K5ZPwKJn/bZ8eEJvulx9Xma+VOV3ZdZa7H5u
# DATA 2zOP1f2e7e799PWrwavdsy8rtRx4Jdb3Cntb2odX0LZKTUU11Ga2nme1wtbsOqsCpca183IBChGNCR9ZPH9XoZNq2/bCquS9bRUK
# DATA blDQmH/lJc+7UCs4gOrFCEX81f89Hwbu9+9W7ERxu8tInNOjZg4KPOhgCVYOVTbYO0vB3CYaNPwHFTN2+W7zDO9qwu6v2Wy4UOUv
# DATA XN7I2zimS+8Atl8ks6qBr85drVAA8hS2EmP+Jzs8wrlC78VjlAPRCrD65Bf7zwfPX58cHH0x2D3Z+/Lgq7yKUOJHsb1EbmPCiTJP
# DATA DJdiD7//DDjKviptUEQWMysszwksjnqqlQoUGrtks92rW5GVXga/mpvLUwlnzFQwY6laef//fviL93/z4c8+/NX7X/rv//H9r9//
# DATA y/tfvf8Vf/znD/8RvvzXD3/54c+gzf/GD/7l/S/h6y/f/zP8/XP8++GvOAELyUt5pJwolarXKBH2cRxMl7OBMdbyDk0n2FPIq0C/
# DATA TubrLA+0DplPk96cGcp11V/XWeTwR0pgLtjAyECUX65hmRurCPq7W8AFxdrtiudVahyzRLFnj1rau08/ZTvXcq5tl3nH7nLWM+GS
# DATA VsMoaRf3+iR46DieFmxyrjuszBnXjLAsnOWU9DjMwWez23JPU+4he97MRPCES6mcK1W+NPvzd0xeT4k3L29yK+eefp0U0nj6OIf0
# DATA Qx7YmpXqEU/JK6BHUs7cKZq6Y7CT8rvDJAU96BL9Tt7P1R5ccRyt2CtOWMHeMEwJO36ZW8crUoRZ6pqz1L4iqhLCuW+een4UWDk4
# DATA Oj3bPTzcfy7AUVh9gTdg3efsraspa2ge3hUwK+gclXfufvu7U8lHxH+KGWHQqwWPmAyIWZoSesfGUanr+rsEgbAvEj9mtj/099/i
# DATA 6cpkQdWN5tNg/ESqIRplhPNq6HKcZMyXurDM/e5IK0MADiDT1fEnXp0CBrCZ0c2i+FqhzP31Ec58E+CzVN/ESX8gKrSzH4QGVT7B
# DATA BbNGAdXREaxe+LGDjfvd0BxvfH6AV38cn3wDm2Pw+nTfQFg2Ht0trlH2YEDDTP4M/TS8CfWIyukiGRYgu0IrwGr5uvHY3eMSOGqP
# DATA S87II5jF3PBW5QGgq+83H1I6AwblWxOTQe9sqlQowFtI42lVvhIHxO8GMBoTzdriFq2c767/UbD+CzwBZj4OGusX75r1Vrt/V6lL
# DATA vttcO22UgmQN8Bih8erk+A9gCYFi8B4Ys5KUb7/jl7iB+TGFdsoTFCTr4bfmK3ZymlBXsXH6Y1ZfGL4yp9UDUTvW6vBSFo0avmdH
# DATA 7SYOou7k8kt5vLothbi5lHyw0j6Z0a1qeO66ii847DMXloCymilzXVEmsLqK6Hb5LvCs9u0rvNeB+lkxwnlT26KY5IEDOk7nOtO6
# DATA QbJKvSXN5aGMkQvRHDjmkO/b7ZjW1HYMcSeyo8k3UswQqLB/gNIDyDHgZkWsdhXw+w9kC9RKzHSBxFKbJNKpjHVrn6x6U62e+yJ/
# DATA u/9NLA5ovAJoVYlDAJO8sZ5PKt+FuLD4jizGtsIoOjt4RagtfRKngTpNw0UuvPKYRp6EijaYAG9vEpaN7Cn1TPRYhjtXfjU8Ohig
# DATA L3KwSDnbHWm3mvP51+r3OV1UtO15PAro3jWw2cd4jYAuZoi/zFVpVDxKaI49sEOErkNpFAIqamLTeLmYB+OBmqDqL+NZnpP+ORN3
# DATA 5Eq82QHG3yYmVtESuXhyNKjhqFkB6PntQHN8iyoUVh4Rd97+LZnckm7oF61p3WQKaBqodiXnM2wurCSLeeWTnbIAQQ4t5WtG9jct
# DATA mgkYKqec5byXMkBitRu3hyjKsM7KqrG4gBwTXDfGTdHJlxPIuNFZokpyI37ZaGLuoCVBbTTk1EYXBfLQ9bwpYK0dDuq3tMk/Urhw
# DATA ghu2aNC0uF3w+PnKGpMYaambshxw7TRcTpn6jELg7JN7RW6dFQGbym4GZUqTSN1aYVXUCw+qSpLR7fpdiGfnnRiFjpczrVmBiZbp
# DATA L8NlMo7422zJWalU8Vk3oExdpAwZyRldpMhjR4+0GhfGoNwxvX80XJ/KqK4/12TKurm/BorS14qhV+6nSChSKaKqW58rK+Ki1II4
# DATA v896uPCK2VNyeHXH0oP4DH7ZKRPJ81kJzP70miHB4CpwLmmvRrm3uY2S88oB1gdnH515W34sP8BS6sWnCwxPBnTz4sHZN8qjX5IJ
# DATA BnxiIMFhXwNeleyeI4zWgKSTr89jvNVYUnwkWd3mFyvi5FaMnOPIPF4JMEg+vykwD0XtHw8NO3w0QJ/s2PA9djGeH+/9FFbiq+PD
# DATA 1y/3H7MgShk3NjYe/D5VpFw+rmVjyOzJ9LAJK6q4Z9eUxKzbp5Mc6aoMjlIpIKqH6sVzl/HjJL/253Bf9nkFrdoU76jInlRKJMwD
# DATA 8Y6ETpwvbktID2CWuZGUMknG6p2qmVetLKhRLs50x3ULL+XLrkH4hGEoX+uc4qLiGvrt0nTRFZKXgnCgEW0/MInV8LvtGKa6X5C+
# DATA TjM5G69ktCPT7w8JUtrNdV4CO9pXXjCWagUfr5ZxHJvqD2zfV2/Nv1d9KVt2/fI9epMzSPky2kpc3a+ikVLHkixxzVHpyjf1A5oY
# DATA 92l1WXjZ1UrRaipJ8Fda6v2J/rrVCvX1N2FeOWp1eVjBSnZSCNxdt/1bUHzV5rH8GI/RO4s6p9IiP1LT+2id8/vTN8tOmBUamti8
# DATA UU/zQaXyKIhmROpMkveoqJHdWKIl0pPn4U2DA5IfgwGpGYMByvHBQI5xU9WGOR1q4QoOjd355RJDOa/oSTWKtQjbGQyAlwwGNetN
# DATA DHoOAnmlCohE8LDQLig2O6+IXcvtJ5HlUVvxrn2GJLxKEck75485HnJxf7ecqbBu8qsCqqm3U6GCTwMsVqjcu3MqHC0d0R/sSiU5
# DATA OhyeGMpl1lCJENJ9jkaLWRL0Eq8iv68Dcd5qWahLFZh48iP6sRNE/p/3f/P+b9//+sP//v5X7/8b5oX8DWaMvP/v73/9/r9y4oeU
# DATA zSwejxFhWDUKZd0/PpUPP41v6VPBs356CxOe7L/FA6jv/7/3/wJj/9mHv37/9wLD38Hg/wx/f+l/+I/w8b8RJH/nYz6K//4f4Je/
# DATA wwSVD/8Hpaj8uuG//78//Bm2oF//M8AOzf4FfqKe4Os/f/grnNf/T1ku/4wze+q//9WHP8eB3//3D//5/T98+Evo658oQ0YN+eGv
# DATA ZEBMnflP1Nev4NNffvg/P/zFhz//8NcNoIv/Ceu/XMXjGYn86QKvlyUN8Xu+/7G30e7l6v+0+p3W7+r/fB//sEDZGnmyJR1vbdtf
# DATA GzU70WY76Pc7G/3NXjzC221G4WZ72O5s9cPWZqfT7rSao2HYbG72+v1hO9roBcNhs98Pmu04itcw/3GNnMZr6qKeNblPcc3c3LNG
# DATA 1RThh42Nzf6myplcM3B0+lut/igCagiGUdAMo1FvIxrGza1+0Bu1W/DWVtjtbmx1o1Gz3+kPN+J+M2714mGw0RsFUXdN3X5D/eqr
# DATA TstA6G9tlADQi+NWsBEEcTiMNof94WYQbfbjaNhrt7fCVq87bEVRJ2i1eq1WC0tZBVG7sxF0RmEz7G1Gm5ELgH3XXhkMm91+twSI
# DATA uD/sdzpBG0bZ7A+34lE36PXCraAdb3RCmHDUaXc3hqPhKArCza3NZhRshZsbW1tBZ7jRaW0Nc0CUFPwqA6YFq98qQ0m02W224l57
# DATA OIJF2eh3hr2oF/c2up2NzggvWYqawajZBpxtbLUAEe0R4CqOWq2NjX48CkMXGmY/gyFdsbkKkla3lDq2NoAytpobnTjqtYNud9hH
# DATA sm1tAJravaAVtjc3Rv12b3PY6wXRRjcGzHTavU601e+3tsJow4WE7rkbiBBeAUlnq1uGkma3tQGzbzfbm8HWZhhshK2gF3d6rV4f
# DATA lqQ7ire2Oj3AD+wfADXsxMNmFPbirWYHlgvoqgSQbAUEW71SEonCuBkO21vdUTgKwo3NoBvCzgRa6G8Om81+b9hqxcNR2O21o2Yz
# DATA 2GxuAqmGsF2Hw35/qxvmNgqoygACHRcthwJ2XLdTAkaw0Qz73aDTATi6zfawH7eHUXsz6gdRMNoIhvBsY6u51W6F/VYfENNtR1EU
# DATA 91r9uA+o7RfAmP9iGExXUUWn1WmXwNCOuqON4XAY9Lo94E9bgP1Ru9Nvj0LgWJ3OaLMbxv2g3+xvbY1Go+FWsNXe6m92NjdgxZrt
# DATA XtuFgW7fG4GWcwN29ApI2lu93lYJJENganFzY9QchcOwB3xkBMwCdkU/aPWj1mYXwOo1N/th2Oo3u91RZ6O31ekH8Qgot9XthEEJ
# DATA JBlYXavWpNPaLCPOGJa4O+ptDTeiqA9I3+oDlxx1+t1uCNunNez3tkatoAUcpNVF1hqPNpvNcDPu4GJGQWcFFIMQmNk4vVwBDVDa
# DATA VimltnrD0dao242bQRQPAe/9zc0h8M1oI2wGvWFnK251u8BDhlETSHUrBvnSafaC7nDYCoO41XTBIYV/IEmZyeJ21b7tdMsYSLQV
# DATA tYAxhC34H+zPDmzNTtztBKO414UliVsR8NbRVqsb96MwitqtzXir02xtbvTbrXgrysGiTOMVG3ert1EmYYAAgC+2t1rDYATrEHaD
# DATA UYTsBAh0swe00hy2Nje7w85mD2io195sjYKN/kavO4qa7XarnSMSrl46IHm+ChetMiqB3dDpwrhbYdjdiMOtHrD2VjPebHVgZzQ7
# DATA nXDYDfujrTYM3Izbzc3RxmYMfH0j7ONNdHleaptdq4RdB1a3lKm3UcjGMHAY9DbCoL0Rwr6IAmCV/V4Ub3Vh3/ZAvnd6nWBrA4Rd
# DATA DzhfjIxkMw5b3dWADMw9litQAzgvI9mtZitoxsHmZisYdjot4GchkEYX1qW11R2GLcAIkOhwE/gLcLUgHDV7YQ9UkDbwd6Tie0CK
# DATA UjSxV5FMd6OMwbU6W80uoCMehkC/vQjEcLsF7BWEDTCOYQ/QttVr9gA6kNS9FjA+hDrutPrtJuyje5bKFDBcxXM3mt0yIgbuAZuj
# DATA PWo1O3HQCYBq+ijb+tHmJvwXFEVYwP4oAA4f91tB1Nnsbg03YTnDEeBrGAzvAWl2jzBEnaNbKo/h/zaibrfbDzqwszeDGFSm4WYU
# DATA d3tdIGZgxO0hQNXuNkFxjYbNMIy6W3EQNLeAvsOeC85ivFIYw64sYyutrT4QBchbkK3DVrsLZBOG4UYcjUAs9ZvhaBM0SCCQUSdq
# DATA x8FwayuClhsgkYe9Zn8jRy/L0c3gchnMo1WcFsihTE0DedvagC3bDWETBa1RdxNUniDotULg+c3RqAcKfbQFUIEqDwpduAWqdLjZ
# DATA bcG+6jbzOgk7idZhLVbrBF3QwMsWYwuWGBYDxgqDEcicoAscow2yfysA5gGGA2ClPQyBzW8CawUKjkFVAwE5AhKJ4s01ffMBAbPG
# DATA NzshMdLXa754l6iw0W60m/017877we/+fZT9bxTwf4P7v3ugneXtf9Dtfmf//9vW/32GtSKCqa8OXcwl4U3K/2LpoGQyWZLGUffT
# DATA 0YhqpDE9+WGK9wjeV/eXr+dU3+L5fJqqL5e/SGbqM150M06G6muS/ubFga+Wi2Ss6wMHc/RT6K/xZGZ/55LBmJ9wsrt3hrdelDnM
# DATA Kt6L4+Oz/RNMzqh8O/2hf7L/8mh37/Xp2eDL/cNX+yeng69a30Kz/aPn1OaHPnwarGq1e7T35fEJ3WhOrlo8ITYfrlU/n9T+mFsO
# DATA nr0+en64Pzj9chfY7E7FvgWk8qO1mvfi4HD/FNNRKvkNXuE8T1FV8Zvtlsg7zct+c9QE+/LiirHY8B1tyNLtkWP1KSdLdEvL9lYu
# DATA fNvycgbK6bkFCGfWyKt1wMJTrY4RWkocJfi7Yx3ThCwJzXdaFowSPSEx4JzvlimFv4ufDD9qj1Wl5r3c/dngZPdrLC3fc4to0CNc
# DATA cHjWzj3KnSyLqrjYqq4hVuaO4hDgqDoVMSQyRM/VFSdDvtykTgSuy9TJbSVWp/KubNuGHPGlBphRrS7LlfdFeg/exOq25W1vZVG6
# DATA CtWaUv+pfr69bp1+wO/njfUL+6fap7XPKypGeu8ZB7m/QJiXQKWLM2G+/gBvSIjVdR6SqIlhnwVdHVmtrKtDNJR7MUr4iNhiOYPN
# DATA izXGMbSCEV4pvYj1iJIM0IH1HLlyTLXFdYpq3n3VB9TZTQONKt3ZqOiunXVkGPBOmoSPjs3tV/DWX8T1ME3HVdMp/GrNRJfKBlKh
# DATA TSfoZImwYxMYP1aryDs0xJSmKvPImv8Tv3XfYjzXN/PJcozSdBHPzRkl4bVYdGTqhNnoa13a+3KeXKYqg+fLHnLbRjyNOHsH2PKD
# DATA OcYH5namMgjVQpE4TKby8Hx7HU/1YP8XDBI+LyuhjGBV8aGdVYQi4/nu2a5fkQqK9sbAh3u7e1/u+7YcoA2ivm+072gvYL+12mNO
# DATA 1r+exm9nfG+IM0tfrioy64HzYpGlK+UwEVBm4b1r/VIuZDQ6howVTENQIFx+xMs5x8vDZ1VmQ/5nzI+EPhXEDo3K2zkILVKunTdl
# DATA SarDtcpa7bx1odkiFYfS7E4ntNwzAAgU6KZcTK8RvM0KcOdeBz/DcHV7V5k6yYGqnjIJ3iaT5WRHMXnDIR8suJk/Wl7E/5eMbTrt
# DATA gBXDMCdlOQ7mVNPBnPG3Dp0jNfIA6QzWvQLEV/ODDJvFwcSMRVfg7cjPdAqhKjOBPlsO7ZBwAK4gzx8BL9U6W6SpP8ZMG5dK8rJO
# DATA X7fAdTKq88C6ZAGHxx9g9I12v7f5GFxJR4XxZcbWOTfsWR93jkVM4p54V2Erlu7QFmFTxyr+JgxX0bU67ui6Unj1XL118eC+ej3N
# DATA lrMZZaOqHaXgrtT+9SUsQ6dmcvHdZW05VI52q0ZzkPVRQ7LQogvH3Wov3DFj3SnZY5Weoqeq8pTsN1xbUrj1qUIuiaKOdso3pLH7
# DATA wczLFbaiKjXPTZVTKgCfyimkjZUjEVfPnBBdv4A1hp9mt38KGn7tT0Xp/FPWOL8FlbMmR0cfIQ4d7CJQVDOnIGstLHKxCo1ERBmp
# DATA LbI59A4g5xLvgIfpAnsw1WM+Fm6VM+vCjclJVe6YYcGc7EzOHS4UXE3/x77TCOlAMeyPhAML5ZndkC0n7vCODsgEoOp2IIWJlfAI
# DATA Psa0tYqL4lawZBFXipeEMmBrdSlLJmUTHTn4Dld/m0UYnZ7X1Zn4tI4uckZny+UAz7tys0cuG5O0x2KVHvsMkMPh9Ta+U5aG3FdX
# DATA FSWRJmFXLhL27fSiK/6y1UKSAusUuWoG8WdukVcQqHkZv7qfD7gOF8STwxD8KOUiargPKo6IEVbzyY4WOBoT959nLmp7fLH4Ctbj
# DATA 9FxkQfryS1scU2s+slIr1JuX+y8RcpfeLeQW2pRXilpN8upqxgneVwq4sy46XUH8+rq9AtkA+zLnOWTq9xCZKR6tXypJvi10gJvI
# DATA egU2gfJF1VljqdXtDWo1pdFr+eIYUgrRwLCi/pk50i0riXv0009l5gqGbRzjrrj8+hyiC7pz/E5Spjm9nha7atGKWutavr2qAtdD
# DATA UEXrnwzjKMpp/ZZSnbMb5cx4znbMV+C7x4isg/4KNoJt0YkxjING5OCr8D2XaG6d97cvSgxCxwikbbDa5HOUIzWMKBfyFZl/b1Vx
# DATA 1dVCR+GuRPr8IpGT+OypbQx7HbGKZMi6JlcrX5fsA3TgNr6A/+DxZdr36fDnO0naeIbrfHBc5b5rpZYDkFTOcFCur7zhIJr7I2Te
# DATA vjvNrCD2lAooZ5ZpFuIaZkOnZBI4PJ8u2KnMt9kMkgxsA8sEMUyuIFVxEKhYfqwW2KA8IF1x4yGudgZzAHF1m1/ELOeI4E5JRHL3
# DATA pS4HfgZmo1T61S82pHSv9jKaJ0r0MvawxsiTihmnoSuPfPtt/ufHeSDwmvECiQoeK/mTLihcrBEuLJTHb8lXTzPjJjWmLHVDx81A
# DATA m3U7olXN0llV8bnaKu6uX3PYvLqqqfhcq1TTKJ6XyZQwACFlV8N7SKSky8VsSecGDGHWHqBhfkeR7s0Kyi2VAXLC8SFRkPdqTUcp
# DATA HzQiYM6C+QH8Ui3qc9iQ6K3OHxFC9REjFv6Ooy3UfRAEnQ78KTuWg9n9tOT4ft1GkCtdLL6tOR3/ViVGhlbZPM6yKuMNNzCp3FhR
# DATA gaDaaeqK2iI0WFDoqm24qA/ZZw+67qiXj7Vq6CU/Z48JmJ9xJIo9h1QQBRs3ZOrK9aVdbPk3RcQZMYU38jIqzxOg77fb9F/k2s3m
# DATA heqG7Rd6gEeggulljN5xW5LV8QW3nqQlzaEjBQUG0ZSexvXLOcoldgq1t/fSKm+1dlQr087csqALVmgP5RP9qYEOBC6wwfpLTbMT
# DATA it2J/eO8XSnR4BSZ5AwY7U5BfVf39NX+yenB8ZEamCt7NNgn+hhXn/QqhcQ4mqF+KzErtFzMGXWWNfdRJpyLCb476DFG3GNYoe0m
# DATA tp8qEsGbtanShjrP5FQBXbHADuEQGZqyKs6qf9+YIoeTIEbW77FkYtu72hWJCTXGG7mtOs27JbdXmrpuzWNdaFjw8a5S6EAzcbH1
# DATA th3efnevAHJcX7W7O2vjVa3bHnCSdXoHQ4zqXidkP9PFTltf6q54npRDLrgA1Po/0sVvuQt0z9rbb9kkfGrbMoCsZ/ezjprzGsGp
# DATA boSk1mqLsL9AZMeA2SJLMeWzMbxKfAsr+JMib8vYVJ1rND3C/KUb2bjM0bxqoLLueKM487dvm02OdJk2K+oAPVIEmpNq6uIk3S+b
# DATA wPdc/SWaEtjH3a6c7lMGrukGEGetu/dQYZzCCXDTuCyks7L+4qPRcBlPY3XZjZe7dbXoc9AHqe91N6jyk66nQZ0B1Of+7MOAJWcA
# DATA uQTXK1Cx4vk1F9qKAswIiSygG75UivMpcSSDXXorV91QPcxcb5KkhDvsqS85DHQFA8ALui4s1YiKaC5MDpMhkUZJ+aL8Wldtn+D9
# DATA 9eNE31tNCjHmGgXEYagcmEpCQsrEzxiWHyVvdyoNMfDWMQqSzHesDVRbTVm/oTNH1xw3cIo8cpiQ4tuPeU87cTodt71uaqr9qy13
# DATA b+mENNNn71UP5UU7hDaFNNHuifFD6U3N9KRBmWnKafSOvjX29392cApbQr6BCN9/+ersm7t7SqwUnvzQ353SXUtW8Buvb5oth+Mk
# DATA u6JtkKGsN3tA3S96lWQl3c3maQhWCh7Gp/IhC9gy8RKYAl/p56vgkkrswOIPkqZXNvvfhBndz5CAUtRx9xLexPVQCPdlF0T/67Kq
# DATA 0voYOHlNh6sLJDjN8mgyT+T2CnOPyic2J7F+V8jVbyI9O5VlzPZ/NM7Fh6K8e0AayEIl066kEgwnRzbmk8U8tjaT7WtwVY+Vngwh
# DATA EtrwzuuOB9dOU6IXdLgeTMvab6XwQDpTtGaXDkDrgOqpYYygUtd61wMFA/I1DO5tTFh6dGsJ/j66OdLUx8HDC1Js/kBpA1XNQCOS
# DATA qkUQAg1ZkrWl6w6IGj0uf5Vxbr3rGPOFTuyCB1yyQGm91FTShCwDTVc9YH2Vv1gaMYPEanHt4UIYTJv/i5wxyKfefv/5/61Wt90v
# DATA 5P+3er/L//8+/q2trZ3EWKHKz5YzurAmjqzKyJzDLbWsA3QKYEJoBI1DVDZGy7F9N+096f6Urv8RSfrLoegz+pdb/RF9rp53sv/q
# DATA +PTg7PjkgDLd+UCSlIBBf8PlVThvJOmTcbpYgEn/xFxgq8vEFH7KX9u0uo9iZRmnv5LH+b7HKWhgZVDlH5Tc4sKdcZmb++eqKuEU
# DATA f8kPQ79Dz3ce37hISLXwebVYzLLtJ08uQRdZDtErroc7yU3izpmsAfNRXTAcd97By90vsP5g7hyE+JG2z5vrW8H6iJN/at7z/d3n
# DATA hwdHmANPMVwVaJmlWULVlPStCSb7r/L7FedauUI02Fx2LfnSv1+h4K8qhJ5vNZdm27qZAgN2WDAeYEnuKm8pTCdPF5RxUbzpRZfw
# DATA se41otcQXH7fCifoNG2MAuFDLhh5EPFNjfm4g8KrFX0wXZAaavXIdxcwnA/chOPcuFq1ADmBRTgLLjNTQfSzwvPnZE2bJl7xHkXr
# DATA jUdez5DOLynwZa6VaHAncpGlVXv4Br2n5zAFKdY2cu8b5GKPNi1RjTqbBZ3rRSwUZEVfu1ze4HThKPe8HXkG5s5H2YpW57ULe0EB
# DATA 8Hyx5ctLKvomIyXslM4Db82SDnLxZjD3LN7l/CkkI9B0QLOUrCYcia4MtmblB+MsZWonCzQTlxj8ngRZnDVyve5ep2APBtkb7Pk5
# DATA FR9Ezw13gGfP6D3oyP85Zijz7xF2HI9HbmflK1g6N06gd/EhT0uwd1FSXEtVsLQ2DqbW40mYJFw0UMyhuxmvfK7VbM/YWMf+FGVt
# DATA r7gBtHTty279XAnPufly4UbT+CV1hIfQXv0UleA6iekBq8K53D7UevnWh40mwqkZrnMruf51naR0Y5LCdDFOULUuwVFd/XjHb+Yd
# DATA uWdc2lK5DIjpiXYKmkYQURINKPegvUfmLhlyfOxYWkNjvpxWz6WgJRbpw+ld1DkFTJy6YTBb4AXQMl3+ESMl6iODsjMBdX+jWTeA
# DATA 15wsFDVitoigNeXhdB6fiCNUD0sCawzP0EEVR5me8ziZJAs3N9PKMM+PDSBZK8hL4raRVR8i3wfbiHNH1c17fN8WXzLqhGalGUdm
# DATA zXRuk3gc8VEovI0A3tzm9znmK2NhLcIBSy1l0idUvl5Ir6LqLAZcWFEXMndSpNRSsywqXD53OU+XdH+CmhkMYV/5p17Ud2fL2GA6
# DATA Yt5j/gKZd+8aRHt3mFj8KXXuguOsiO7dvfCwapVe5BqfUlb3TRzPBDi8/ACYqdo39July+Q3EWK23SzgwkGxIk5rSMu2loTGzD2q
# DATA QH5n6wUnbnhfJrfujxngg/kJr+Q+AququuoCOUnCPkL7ttj8ynHqpyo7bqdDa1hWX+Lr3iNtp6GjkC5TjfCgHutTE9HyKzXrAnXN
# DATA yREAXNftByGPcmBrUlQDGJrUvbucmdLtyo4blsigQu/j8t2mKp0ugHOGub3nMjxrSDrMhzb7fSxO56mJMYlzH6bLKVmajidSGjh6
# DATA b8nGNsNbWjAfNsb75kAQ3oNS3swr8al0jB3JKRo5+nDd0QmnH63YK79xflf/ZEdv+u2ykpwnWmYKioDx4OaJtlcLR/bE7oDdjKw/
# DATA ns9db+8Q2r25NxzpmgElXPzBS9B/6GvxNoL3EWXrGJFgWyaKxzHatE+Bp/hUhLeu2OEMiJBSB6V2vavrFVZ3PqE6vHppajmdjZf0
# DATA sx2/9bggpaVHnOqPZWFLWR5WU8yayKzDdDnm6/PQCT++VYptsli1ONzfqLKHiwogvxPY72zvjDaVhRie6urBdGu6YrA5SqnUvotr
# DATA /aOL8Nom0ccU9GXZg3FNvoppR1muK9ojq7XK87ICbL2ubMgHfNlKUrtlccUlrO5qoy8ks//Xcw7rIg2/xTEeqP/S7rc2XP9vs9/t
# DATA /67+6/fl//1Koqo6H1A4h1zkxU5Xsf1RYQELnRncff7eXN2We92/df8V2GGvwOR+u8IbbPl+pV6LXX+CDzqT2ipnudjrsJMvQ2El
# DATA RvO9a6Tp3n+QmRKTrpbTN+R7WwBPHAeTYRRsO0cULGuvhjUy8hFahkgpgtSfe+SIn5dUyFAhbw5VLYJL4EcZ2D5K+ZHLm2k+Jkpm
# DATA pbNbWj41eKIKs/BlIEVFfwyLW/qe5o/r7KRY3YWVzSpXa3KSIVcEoBMEzmOhPH4Oc7xPnXz/X97/kmt7q0Lefwd//uXDX3748/f/
# DATA KJS5/v7X7/8Wr7B//w9YCFxX8hD4M+ugX+4Karn80z5TZ57J+dRHlJm/e3AGVGtcZkClx7EA+a8fmAElTpN2+i44r1Ba98W2HxCR
# DATA BkigTBo8J/5sLhIKZCnoCk6+SWg5wwUG5cBc1WcJQcmJnlqIK6YHzRJ0vCHNnDM+3HvKcRT+mZwRgjvHh8kBW4JNnwanC2WSqZ0F
# DATA nc7tlnijQ7KwGsoPD54FfP9/KbxyPXfC+q8//AWRFFZyh09Y/v3DX1BN+A//CR7/PZWf/0d46Z/4yGBJAX0hFgtEOoaAlgAwN3Wn
# DATA LBNQMIl6HSScYD6BD3cPwvxfsPD8r5HI3/8tUA3C8msui49l6YFSrML0WO/+/T/CVP4Svv/VSniJZADCuoksEOznObgvyjPC5Lqz
# DATA kRVYeqdHuVt/B5v4bh3skeXb9XfY4V0DOHfj8heVXDrWTLkwRvcEsayet98xlLrw34UajIepFKwYEzagi/NoCdTJJOshGxPO+d7H
# DATA ZFna3AgWApbhV+//6cNfl+ziv6nUys5drbhz/ZHo+H2JhlX4avb8iXgzPX3hJjswPnZqzGj/5v3fw5dffvhzH//gByAzmN29POvx
# DATA x15ciE0VALwtrbwCgIoFruyEPqpI2EfPGrbUX/v/g7237Y7rus4E8xm/4pLulVuXKhQAkqLkokpqiIQktEGADYCWZLBSXUBdEGUV
# DATA qip1qwjCMNZy4mTSWfF0kp750Gtm9WSyZr7OWopiJ45t2X+B/AvzS+bsl3POPi/3VgGk5J7uuNMi6t5zz/vZe5/98mw8a1/jQCk7
# DATA BD1WY//py9+o//flAmuNpBiTuyD9xr6RS6bmNfZGCa6eeB4i1tILoukHN639Qh2AFWafxUpvdDYEir6CR2IlOAz4Oc3M4WR0pq5E
# DATA Hf1JZzYZMDmlLrxlTon4iqQTKqdnHwgMznNZQPZihBg54s+ZEP/k5T+pv//25deJmuFfYPqRn2MWENiJv3n5y+Tj/vST2aEfwF2u
# DATA pxRjoBhXROTKJIIDFjmg14jgoMHUbt26c63zwpsBBvCTik3CIqAWSHS4ilrTo2ko9jkJfYDkZU1f4quQGZdEfivj1FrBjyKj/Dtk
# DATA iD/nRaKcKpwDJVELRWdEnZkEa1X0MKFa3VAK3d0DKXq1fSMqsaZWCWc6gN+cApcPGCR8qwXy0IGWhdo4di05gXDCGxdZQ9tZj4tb
# DATA t/ClExXDHTFSCWZgRcHDvNOCiBcPI/uuChPrTeHQNfXOix5JaAK3ZNPdoBrYAi1anB2qRv8wBeSNMUDTOOVWVC+1+FRtQTehi+Ib
# DATA ZwSEwkCT57xoc35Q89moYHKB0kBaubf+JhRhFH2VZ8ahFSSbqeIgxcF+pJQ/PxXYZDiqOe4AjtTJY3LkzoVqAb1bUE0olUZG/Z+x
# DATA 13+iBvLXID4o+S4UPdWjrxRZ+SnyoV96UwLiq/rq1V+IowgPnasR0hsDu9g/Pu9wnCwDjck9049crcWoFkEx2ftkfVkVitE9IXh/
# DATA pVaSSLsi8mlZ4DJ1MJ00lfz4hsPs0XqBPhez09opxbqbzKyi3LtlvKB8F7/8Kjp4NW5Yq/+IcsVvEsi0BSRTPfjty38RcgPQqMKx
# DATA cy4Y0M+iuaNTqYnI+JBVgqN5v+h0D4vRYDZlZ/S00UD3KHwLQJdFSSy/5qE1AyGAYQECJ0CDCiwugKkLDQqRaneo+WLx83e4/X+W
# DATA RCf2F2l0XHoExUJNA2/7CpgY5B9TR+kvIQMaHacrNY4tgs7ai3EH+xw5UcSgCVKjk/DytLI4o78eTcJdHnysYRuifgjlM6+IhlPR
# DATA HOFWl3XMyTXuaHjudOlQD1QACKPvLqYKHTDJoetZu32Fw4cExsgpQA1/Dszh5T/CQRMU1NDcr+FGg8dSizClFxpicEgdy3AmxMBs
# DATA Ou1gTWVF0XUtqef6y8v3mT9To/5HYrCv/if19y/nrLSFdBJdliga2qlS3Ao89asOEZNqTsFV9F1t/hr/F1hWuJOpZf0z0szQob0G
# DATA t8GxSRlK6D1tiDIxR5d9sk25xv+CvVfy0O8kDwZKYusfWSMoaLALdKGjtpjJ3rfOED2nlJHpWT1Mou5gMDojHaA/cXU9lea23zY+
# DATA qey6uta+dGz5uu/2RJpHuOHQW4EvCtzyAu5MmJXxH/G0/TOcrrKjpwU18IRoOS0vBety4YvQ5E6x7gifSkoYFebdTsESOh4a/VSf
# DATA ocv4shbd53mvRsp9d0Vv3rz5AHqEa6PO+aw7QErf43sKe8kPtW1jetIFjQVHt5HjoqWuYDxxeYIBn+JcrxaPKJQF8PhrJ4VyqBc9
# DATA DEYp+nEF1ouVKoLX/ypVGPcpmPa3WhIaqVLq0Chd+AP9PKzASQT83ddUMth8pPLU/RPmQgWNpDpyCyioygSWqwBElbKiUv8QMBOJ
# DATA FQdbgSvFhPXY02LFjQqYJz9xvNuixf1OWWpKOFaatuZB8zYqCWrp4WB0SIkQ6OpT4gFDDHJB2ClvJq7KOFvzGKcrqwTgWFzpUlzA
# DATA hE2rxTjDGvjBlUW134uY5gssdH/3h8DMwNotTYw8uTVXDqJcDrnKUZwjoFxBOPl2M3iT740TRas1j3hSUIFJWkVCbHP88FLks28y
# DATA vHbafVbtM2QMoovVZ3Xs6e8jF7mrbqsqqf3gFhsWqjoXLax9Q6+bBl0H/NL3pG2ObBKhcaZFcv0PqAoybUf9krWaVywZ4f9B6LB5
# DATA FuRj517BUTGdasbBUfwU6oFSPZ6MnRz6BCIRq/UrqvNztPNvuR20Q67bnlaW+xOn1ZOReYu5ffozo09vyFw8NSJ+CLvLUKSA9/p1
# DATA Ew0orZlFcXKS7A8bhzNAbSmpvshL69E3NX9mzBVWT0xQdSyfvYawqUtAQ/IOLQEUYfaKbeKJCntKGwVQkfD7bI73LjGjvfNC3Wg2
# DATA Xqj73do1fQ6dbEa/D/8/CP9e9fO/rd69c/df/f++Jf+//Ul3WNChVBdayoGlGBnE/xQc4wDahHyibrA22FvRKZCcR7MplUVcEVUE
# DATA fMa7g2Lx1G9Ho/H56yd16z9TnTe/pt3p4pHkOtXbZAAiNyHPuM/AjRkss9gffoYjSmw5VLPU4a/ZEP92U8jBQaa8LEPFKKcQWAWH
# DATA HW/RHdSlKVnLosEwbIwi1XqolLJNjMrLdgakB/8wYxvwBMZztyVm+k8VDdCxCop7w+ooWfIIlFfJI0MeSOa1dNDqRNaTXr/7bDhS
# DATA gvUR6TyU7IywM9NRUpyMzsxGQSKHGwWl2Rn3hALIcMew7Vt9TJYnfFVPRmPanU5MIgM44hRSji95l9FJcFz1A33Tsu6fDco0ZF5W
# DATA osz5s7GIVgG8Rf6EvUf+BQx5bqoTPTLKhjA3eU/Yg/9bXRb+BTRsQUNoAgQ3FdetLZrWR6cT0nBHNmbZ7Y+ZJjhiiCjZCfQYt1+v
# DATA 15X2MWsfBbcK0md/7btdqOvYy9+5zhXQZwMVq25g004XASyk1zAfCJOXT24ym7yvA5uzZt2H64mNbWCcYzFB5JqhPkZI8+60sdfZ
# DATA fLTzcKNGSMfTDryzPrNQ8A+T1ZFii+XQ9ODUxl8r0gI37xHebXP1a5Ed87/hLfVLNY/qSkr3zl+hj81vQYf0O7Avw7Koa+iv1cwG
# DATA d/LfvPop2d/h9v3P5IeIBvtfv/pPqQsE2eG55qsqz7bjZJHCo7Rp9yPAgVIsSDMh+OcU9ar8M/kxTM/aGiZofK7uWqDW5dlQD/CK
# DATA SXAT+qn67ScBiferaXWpakKLI3UE+twplOuGU4gH9wCyZ6BTEa6yuXqC2t4al49DYXNWAdgjxyNQq2uiUzCJC+RHbMhVIPJ+2tva
# DATA /p67n4zu1BTZ3fg4LGLePtzcrXi7t/PAq79U47o4gYRth1TpS9h0v5JbkmzkYlPGHQkr+kfUSz6iU/XOO2TgKD08VxjY36v9Tsqd
# DATA f8Ah/SJ59WdE1MAlt3pA6jih9/c/sf+ungj4SFE6tDeDAulX4MGrHpHLW000cG9VCRBeK79MIH+HcfLojseD845L7egfiMvCi7zD
# DATA TvUlBYs0S/KGoBwxAh3SqCBLA5U/oHPcrsPznc7uw53trc/VWcVfanttPNjf2TUPtnc+2tna2vmUwVTlJZTPhyp2jKfDtulYGWvO
# DATA mRdHHTWRplNMItr1RD8h6tB2dnhIkLXFy1TEJElUREQpnmbqqjT3l+QliK4+v2Z3A9gVQIDZ1wlILxUXMoTjVosrGtdeBPQuNqsw
# DATA 5YTNZ9/a4eoJIAQHbIs8+v35WIriKqrKjwZKunRa5hgec6Vgf0Wh+QCBttPvSRD3ILog1KuJ3USGRUoHTKqXvMfNcN3OTNpob2ij
# DATA O0R3Lm+FGUOD4Zm1pXUF9X1kRahraZ3ME1VFM0qpZKMpXFBy80kwyALgoGs8BgCgjfiMOBJddBTkWOX0lpmw1yvV4Vi3xEiWgqrV
# DATA q6Bu9UxW7iymPnOe6nQBieY/Kwr5DygBouugbhs+1wJjuEsyKd/ZG4c/Rpxn20k702yHhWgamJpgDk0IEZSgTTUbaqzXXmooUO5F
# DATA IJExxfxcRJ5TQhlSia/JGpEoxgQ2hF+TA7U1myBXQdf9f0QHQ/QlRNEbY0lCkblOPayDMyz/lQJKM8ld+OQgBX3BHj80bqmMudw5
# DATA UddCfYsz8bRAKlyuIzy1ubCa+yyQgfEdPlT3bMC94Hs3fYRWtOYK5aChJxR0pD3p4eLj3hRVBQ3oItof1bRTFyva5W9maha0lRp+
# DATA j9Vl+Ww06Znf6iYxf+X+xsZT/IlUnrimLmQcX8OKKnHgT8kDnhjET5Aj/CbBhVSCCMctgaj+6i/Q5PQv5RdQAzJmVRa1GvQdY/X0
# DATA MtV5eLAX4K8/nuWA9Ap/Hk+6z05tGhUHXKhsKRivSOOkqQLslaKxYjBAspMPn9dAJcvJuyVAzRf5OT81Vcei0rpT1XmITJukf1T7
# DATA oJm/gBU5SJ5O229lH8A+sKE2qkaOnoHXt1qNW/8mlWQU0mXnoOSuca2EEgRSVOORR1fhBQHWQZIAU55CRpNOE7oPNKRltqKu7HjQ
# DATA fVa0sMoKewLXD//oTMg6ETJmV3krbIBfOVC76nOTGl5dbEEFDijRSviBRN3430LneDRA2noNZsOedFY51oF56MCBnzpgF+JoM0ww
# DATA Aq4EGnIROUcN6mhQ+HtBh4IvhoQDJsPwwNDF4Y6H/WEvxcuBeK/B4KAE3ELpd0kSdu9btB3AzKWYFtRqAuKrZ0Yp8sY30+zgdtt/
# DATA stq+9tg5wgIiiC5oLJfNC6rpsjkZpb7kSN+NJryyIgXOIqLtcfry75iDgBP7z5D/ssj6K1AJKEJEgu0vEt2LhK58cS/E7Wf94Qsn
# DATA WRHtNxyW3MT4gnfxeDJ6cU5GHDpNDqupJ1+ohW+lR91e7zy12kNDIWofvHdDJMdtLLczl0RQdUQlah8EZdlODxpz6CreqvjGZDgh
# DATA qyjtnA7VvhkhCDt9uORiuoEcPBtaYjKMURMeHhMSQ0I2pWuj7pX+C8MzoOb3RdosFxmOdwfMGgXw4po0vR5aOgeTcpr9Ue1pcQtz
# DATA OEzQCeFp8VZWO/ij+4ri1u5nAQCq8Omh8XBKTvxHcQRcAJo6enQbkSPp7zttopsxO6i6UKBMtyrcrocSVkhTLZ2QEampwDsCqA/w
# DATA DCLUkhD2krxKKF8jMbLvOLig4oBxX1RnkHSkFynFU1Ml8Ij/1jVd6JrCnE5uiCCg1BxTqKDsCX0fcZsaopTKE0pVINe4QG0wVuUi
# DATA FmDP3zJ+Qg3cNNBAliz7Dy89FQ3Oo0YlhB9ZuHdkjszC0YnzTp0vP/09iEagIwE55+coBv8CJF4Udb9GZcnP6clXIBP/Dj1uvlJU
# DATA 6a/V09+g6DTJIdInJwpyX17FkWrBVZwCjlAtat68+qu0HFLRJI0FWKh6IpSLwW2DBCtj3rAMBNh4y2pFzZFUj/meBJWbDFli91Ne
# DATA pyBLVajiR4HMsHHsnqzyQLXVRgxgo48N8uNhRvsGpwXFJrD5II0a/FV+/jlC7pT0tp55wWjv3nnnnfIGMJ3ApVwR1XudH7bX13FM
# DATA Zj2YejTlXEdWbSk+K0bbwaKYbmj4HMHzwMsDr0N1m1PGpnOcsScvliAxAj7k4HSEv626GYVAe6bOA/rLASc+sHsNbRa2Q3CvxQ+0
# DATA 7s4T1pipEDoeTjJxMAKP9SRwLb9rwx6K8P3JaIh6HZpRdfudUk75IiLXlwTr8DzBNUV9bib+QF9DYUnQo1FoEDWx4yu5NmzKHvnT
# DATA r1+kwjkGlxIlj2BZqS9w64Cu2NxSbTdQa7G7ijjaADFD3WcNPrYbyT2ChfQJtbdTT/kT+fI7yf5JrjhuMU30roPT1J1NT0aTvjp1
# DATA /ec5h88O8zPo1H2+lFFOLLLejgFWeDoahZljjrWRtT8s6wLqAyf9Z4gi3HKPFy6IsAWZ8FRa97qga74vU2T8wHixEwfLa22C/dVX
# DATA ubJrIV2fzF1Qtai7Gr3vOS5IUTojbrS2pgvVTJPW7dKF17TLX75Fy2V0/ubAKd/G0AqoVh9SsGxhr4CgMwqmeWgQf4l+WAzdlA8S
# DATA QUUqhvlDteuXMZTa6vn4MQqADHjJj9Th8EKibSX2BNU5SEOcKWjuOK1zyjjdS01xwGMRjiNPOg0GNVM8EBhj0nLcG7BjmQi1cL3m
# DATA 2CWiBkX1WNlrMr2V2oASDZnZV7LQZDwasE8jPlMLsIzeHDN2knXgZaUGUcd2RLA7DzjNvVau1ZNbQmMIBp7+EbpQMMqP+x7dz/c0
# DATA mcQCba9NJJ0h+ZVhDDRWSW/bRvGJmI4mSKWCimuAQq2K1w55EGOPCya0ivCpAMXQ7Rxov/XD0WhQk4iH/DcNem9Kq2AIB6eN07MN
# DATA WwWFGiTezUQ3j5810RlJyTP5GP6o0TaSFmkdYG9s0u4H9Nrf5xPuQtMMxg644BEXl0LWgE4CMWQBGn5axFlNXWlv8Lb+yBcDPWkG
# DATA eX9wskAGsHLOwp8wSVjmthvnp4M07F+togJMXtqYvoDDQK4UOG509/ZLZEHm5Ao/ncg4Ap8DmE6jN8jB0So0PGmdsGuCqoNTVec0
# DATA V7xSPwCfEJRR5W9gKvy7P0SoW/mIXC4Vp5jkZ93BgNHGb/G3g9FofNg9+kLWB/rrziSnWXSMtkZ3bcUdcuCr6Tc2FeX5GKNSZduG
# DATA lcChAqZTowTATiG+pmoLyI3W4oaZ/0Nd0HwtkLyImUuWaQuucaiuVqVAg+1CioBPCl3JAP7hr6wrlV0X526AfgCRrmOKNvuJsTzB
# DATA RAN91qIOEvvBaNY7HnQRnTR9dgSEIFvQNeznBNqFOnzAhTJgb79FE/A/JPtbeyWDUks9mvSMAYYtmQsYS63hSW/NhafEfmFmBDIt
# DATA FNO8i/Y4uBn0ugP15evNwE/IrwgsF38Ct3S4xvvj105TpkuuuQz6vKfePdLRFaafZvw15zyZ8TmHKaucD2wXkY7EwOeP+39H6/6X
# DATA BBaFI/5kf//xHkDhwB/LOP6fo+UNYU6kjeZLD1FHbw4w/v8cnax+ZmKJyievBIIPxrrg8i62uqAt+YptVF9Xre1XoR3qy1d/7ncb
# DATA 7XRIKgU9g581Q1bNxqYfvh4gskMeUxa9u3fvsAjwYtI9jzYiaTXJ4vL3nKY2qTC39q5tTgMy253YKt3IZKYQ64BL5pfWa4Zt4Sd6
# DATA GHsbWx/t7W+sb3Vwx3Ue7+zua2mNq5TdoDMWabEWdlrPu30g8344r7xx67OmZTdvOJ+oRd/lIlpKc85oZUfDI40uqn7bix0LrwVh
# DATA TsSQfMij42xKsn93x31cCZC/7Q6u23126eNgYHVo3bqzmPvQ35Gx99VfJeuPN+vOyQJgIEYK+jL5TDUZOJdZbCB2LnO9RGJbA2ak
# DATA ak/h7R4GsaiJiPpv5y9W6aV1T/hnRnMSzgmGEv5aUlemhERf9zwewAN0dwcM7d3VKw3A9l99uEgfo1TexFwXJ90JWWTm+DGxG2PM
# DATA JwllNeeOFHEjgVrJl8YnIyIbOsYR+0K6X15f4UVpe6u3AgcOLPC+spc8O4Am2krpYIwGMBk148vhuGvY0ZNcy0iO1mljAX8w41sf
# DATA ncolL4rMOpWICZCVPplgCo2DVI39YLV9tb4ErclZhrV6SMMM6+KVJI8WIFxcMnPjCdRkuvJ6xZxUDVBIALRA7rQchF+0ncmo7pQR
# DATA s+bLGf/FIqHFDT2VPk2N5OXfo+jxF+h9+SXYpn+BxSmMnBzGtL8NIOl+jZ/ScxZcv+SHvzLQcjQl3pVLPUQbCLykZUr1LNh7WsvM
# DATA hntnMcK5I7bHQtDDKfp/MOr8T+XUkG8y4shZZ33yDxIsAIj9bCw8++gBORfyiVt2AITn5Lqn7yFxfX9Sw2vx6ugd8FWmeKZCJoJQ
# DATA t3PUxOCtnyIAEMBcaxqRijXlDSdVU6eeqP+C+z9t/6a9q7taF9IoN5OLS0x/Cbcp85MULM3kAJSL4xOAHm+qP0gbgGixNBDuFv3I
# DATA LgW2ecUF2RUsavFrWPw2IpMHsQRjhV1fJK4WdT3XwzliJhnRrG9C/mLqtCwkcx2nMqeK/nFsDDdaft0xaQ2KORPjBVWjsgiq+IhX
# DATA IPUMlWHLQmXnduAyMJwEvVFdrOhNWY802D98+iF2rBVUTQLjOnSs5e4E8ms4PlZ/g0WGrwwuV7gRp+ycWiqUGXCFLkznHbasT1sa
# DATA TWwrXTw1jJLQSruqaHWsvBICC9XTSquy7JaD5scqneEDKEZWUs+GfcCYVqzbjVoEzFRmnCGCK9cBhGGbOsnaCyiD52eZ/GCqAe5p
# DATA NPOuG1QvX8NLLZt2oxkMqXrSEYTgeJIXJzUNMWF6X/dltHqF9dRfKwPgQg7UHaKzLVefqKc7XiWODo6k6XbktcAQxBQCi/fQfone
# DATA hogm3B82inzK2X9qKeeNIquHC3OFvk8RV0XKngoOanjhnGmLgnFGdM3jWMIxj9M3JgUweLWSG2xqmnPEApkQjNtVe2TleXeyMugf
# DATA Wrz3FSUopIsHJv1fRqtihAACav8ZxZ38AwWDGlSaUne9/a09JT39V6m2IWHpF3jnknLYV9rlWP33P0l4SJxjbce4IF/MJjtigsaJ
# DATA fC+Jy9ozqU77UT6BdMCqDM9/s3RqkL1rP0y+WAgYVTC6Dfo/ynsds10OeBNUL2i1v4o3GGKLuAFEUt8VTXV5QzpjDvbLalsON7Kd
# DATA Lqu7FNneVWME3DWxN9si5zJEC4mJcioOJ9QM3T0vJbtZ0S43/wdoRLhJCzXFDwxOE3vxGsWl3kE8rybk0f/OePfChdm+PKAK255b
# DATA MNSA7ECW5CrU3cYJJ18w8uu/+r5oGPn456jq/RoCNPS15leVIWJ8pO+TJ5rrbstRACVz7aTSfHFuT8E8+n1gqGg7WsXBbYIRcyym
# DATA Zt4ybzt1tO9bZGYddVR8jXidPWfMErMymvcFkLnlNJhC0mzsg3SPe+Buccei/AgHa9PoiK3+MAcrEYo91fudVYzmQ242C/xFCSUX
# DATA e0ln4UqRtibwB21oP3P2CtxogQVwxEh8e/loh87Kcb+kl6vqsTgunDnWCGdqSsO35XZbFqKx8DpGFaJY70awyrp8SaTXy3uPYYPi
# DATA d8AHvBJk5VcbyxVCofTBHM+JeiKklv7xlQW4klXble6nDATnOarq1Ar/M1nQPJ0EQlQjUkKo6fh6Edb9S8bOd0HsAoOTNSxFRh4b
# DATA sP9GCwH4uaOfhZLs0WJX0NsbVJt2pBASpvcC6wnuJ15IfRiYcRX/FGzay9pS2r3Xd1ZBKZ63NP5l7yX6YErBqUbO+g3wRJlzUxEX
# DATA KuEKBb6bBu0iUFILvUZ82VwzsqvxmOMAHP3fm7LvQDfmbTRTKys9qjUs11CwuM7WOlGr4w9u1tXJqrcUSZil74C43hofElVjzjjq
# DATA MQNPK7Dv1RdeHNcZpWQlPF0Kymy673Uzigalt6VohJoe0PbHm9ufdbbXH210Plnf+yQLIzAi29Sh9og1FynnVjTIn3WPzq80k9rA
# DATA 1JkejUuAOkLLaVTDJR4aoZY6VOeOXWty5sUJBxFXirNgxJUf+fCld6m7D2yCMQqYlbz6WxOFCoZGp7jRqH+FoohUomvNuh+Owbkc
# DATA UZn/SxSO/1R6M1QspqORNDZAx4gZt9fOM53/t2ndVIzeD3h3IXN5UcBWbCS7hhDtdJBqbNtbx7dFVb6LxHYYM2VAiCLP6h6JiShG
# DATA 8WKP23b+NcZJTsCuvak+c1iJB3QOjw5MybacKdh7errIRzgLlVHEgOdro1DK9Ng3ce9liqJbJlRuZOVi8QCmqouay6rgXaxdCS4r
# DATA +fRoBWtdgYoavZXV1Uj9Dtm2bZR6mvclShu25TAs0k3bWMCiA5DWncMZSu8IGbZ2+937T4dXUGxF4kzRu4wSqXLWKPK5QgoUjTBV
# DATA L5je0YGr7KN3HWJtFtHlmpkkAUN7hJ6YVcviLDaUXz7LDxnm2ND4nYcbnfUHisQ/Xt//ZI4vA7YZWApD5Zuzh+Ej7pgNCIpybrcx
# DATA 2AvlXYjvFHfWoGwsaJNpkgjknSsU1ckQaClWurh+nrvgR2yYhmR0KdlxeqGuA73D44InGevFbYjqOHBs/EBaHHO5E811kX60u7O9
# DATA 39nYfth5uPNofXMblI3SN0KM/PH69saWLabfWPUHWO/hmuvgcqiH3iRScBeAayjiOMf/oZ05tBVa8C5tetChqwD7E/gkBXt5o7Wo
# DATA Y4I7Zwfp3pMPO4+ffLi1+UBPhW4IA2pD0IlQpiwLWzsYUnyDmZcD1+iFqv4hkj1U/Zx1n+fLEchvE/m2JATVYK9GNo7w+IjuGy6o
# DATA rY7yOtIiHD15h2lJRzXPfbFlHNfKSU/JQgf+fO1QNPfv3rrj49E44hBYR4oy12ENtLtlMmBEdswq+u+6V0r2X+pdaXNLVHoRRkfr
# DATA NucP1/Qs1Fg5Kq1SvdWVFS26wdHZMO85DcYClKTWzP2iHj8mWd2xpbYzcRDmoG9dm4TFCFB76RpU6tskExcRatasoGWX7lLzNgtI
# DATA 6CON/1u68PHSEOZaQn1w7cjBxuZxEchgzaXXb2P+Qn0TnM0lVqb9sk5yEBO7GrUP0KMJf2W4lej7WKwVl1oKVNWanFPAqO4Bxv1y
# DATA gLGATHtoPCQFs/AyTxALFfHGXCdvH/Js6nUETzKeh2UnlAQr8wXVQ35trUS6KZGx1ig7qQx0EMNuqsW27mw6Sv1g39f3hpH1loYR
# DATA yTSjPCxb0PiEeaFEWLEe2yIhRcjDSt3TueGW7vG14zOC6KOv3GTuv7hfdnPSUBieoii17nx6t6Ic3cL/ihtPyzHyK0bAgXT0D0rf
# DATA 4K3S8n1XQvijfDLtHwNN5U3eqjn0Th6GbM62NeShspk9sa+KVlpn6JJSKmsJSWb9BZ1TVeqaLat5jDiF2mkk7KHahQ90la2gEYxW
# DATA RBNDizvqeWpj09VjkNpxpG5lk4LU0J+YGKnOvAp1H8mF79Yt/tQjWzgT0mlcBhvX0uPZYHB0Ak5A4/wUztR40n+uCBz+zEqjYiMe
# DATA J+ovJ2pyYd9y3/mdHF47ZYCeMeRM+iQEkzQVMYiL+V2F5WJKkr9Z11qdSsQBLofmLwQinJ5z26X8OiOABQw79JT0BOHTMUNyr86c
# DATA 3aDik2vKCPMqup64UDZ7sZtwmSAgl7Ft4bi4l9UBzPZL/8K8wFhvtBbof8SllVq1MRz0wDWFcqseAmgEfOoL1J94npmiCf0jW4pn
# DATA r4vL3FSxK3XrPl1P7F7QChYXzucvRqXo/p1kC/HgKJ3HrACoFcg0SnyiSMazQzWi5MnuVkKY8ZRJlmHdCKNXzfAkL4rGYlopCtd/
# DATA loMAOqAMpUMmAbx5ySO/FLOGP5sDmVwKWVhmdudqvQxPw95Y8RZJH+WO0HWh1482p2882l7/dP37oEgF/ZiaOoofiumdcFl0I5mD
# DATA Cqsow4IjKtvqPCIE0jV/X9nxmr+s9r0OC7U9b4WFjlSkGriUxqa06aL96jn0KarXC+QbtM2uiHgdg7s2LM9UWoJ8HSWw5qOsxLXf
# DATA p+X2g3bIr73akJGAa7oBbWN8D9ux70BeScS1sTg8aDRXJ7w/sWhJLBQT/N6LKcNcKs59znTAAjKZesALhcJ8wDvEPF42WWAcyJH+
# DATA sJe/IMSRLDbPeqhnE0UTLByP52Au04aTnczDHJIAWhJ7aC7cDiUkZIgEpy9mkCleRRiJHf520D9ixQxmNaU35HxRecH7Q0+/g7yx
# DATA wKoy75RjxfAwvZoUbWiUcjBV/ak6c5tTFGLld5kPiBZH7/GdrnQAnoGeIpE/7rmDkqzW3wgdXeaiZrKXEwreOCGcASdMFx3voxkA
# DATA ayR97y2yaNBUwy2c37ZjeZaLGFnmDRfgPUHc19ggMR3ly+qQTnIJ2tTLx4X5cTjrD3qMdaWuF6hWAW+9CiDTW7WDdLnHSRJ4mihC
# DATA hapE13DUgd6ihNBuLhlvggJuWzZbUemNmHi3d14FssR4lTnHQ+mAthrZBcphZzjr5wFkNctf5EezafdwgFhZm2k0sRm4wxMmGO4s
# DATA 01JjrHYerAy0T5ONlonlMWnDkUCBJcI4XpaYISizJJk6uZLliUEVCPOM2LRwDTWhmA6yTql2GY8HKMtoNm3dWV1lFTWlghQf7pk/
# DATA N9ycj1dx0ZVOmuSiKyFwkpe/IvePZR3z/+qnUR9wC6DzSw1WSnmZ2Lv8n1CRA37ov1ZHHfPC4XWRKZ+SJ4EwykRIHJ9ZntiAqB5F
# DATA T7bpHg6HbpDTSkKdeW8ZqqUbOQdXZtHcMlwf31FEIN06iDfuZ5H9Gom/k0lb1MGEVW3bbnuxetisjdRLTWRZtjAPX9DAIvmygL7i
# DATA eFMMdXt9Ln09zjs5pROouKCkk6lrspFEa9DDfNI4Dp+RfUgjonh9J3cPf7diEAUxJ3HRoPXiscRy4Emmr5k1V8GVZo5ySIBvuiiT
# DATA wX3GBH5ZrwOqIALNy8Ng7FSbGCfmg0H1NmZDdHg/7Rdwq+uMvmjNg4p3ZRuqpi4AeBlz1+uExeKt6/6dUr4jItuRlFDi1EnP+8wm
# DATA ibJdnSsgudHdlji0XHIQkd7I6YKkNeZKahd2UIe8OFUKWsURA7ec06QIH3VOmg52KOG+3B45aGcLOxpHZRRH3EM0JjyFbhMytxcP
# DATA QGhkGTPui/xcZky6IiG3aXhEOLyZx0VA3xhiQVsNdBTiP6O3J7Cs/+hYDr7502r1DAGCNR9QiZTtAlpzgWpNq27gRssnC4sGiQW5
# DATA O52cYIhs8bN5WcEaCbiivvwK0SC0a6h224WsjSbsw7HaXPvAOALVVWiL62mGXWBjIKorycTlEVI/UznbPxqgT+6Mu33NIgPjELI5
# DATA +7BOqMxU2EGZnWfg8NRRJA7ahLglub/Ll90m+2aBjFIP+xGdHPg/TA58g4mSazztRIOci2pZO6L0IHeEKSvAL/SUN70VqCdyDjg2
# DATA Fzm8eJw1RCCk+kLNqSwJKXVkicvgorP4Ydeuu6RaMEDakVl2NqtoxKglokxR9wplqrqR8mwiT4chZCW3Mg0If0Pf9+MEIBSbouIf
# DATA i0Va+MOuRaCuqaYAbSWbMzVW/iK7o5S76q7/wVWrer06jDTq1hMoldywK0fcbHPWBCkOljftU7RYSarekzODEVcMgl6BHEz/X/FV
# DATA 9DpWt9hBrgivx6xig9NKIW0jdWR4FwO46TL6aHczHzf4MorjzspZc0RDMtMsQ19nFWwMbKwUO58CNsSHDuqY+5nxDiiHY6ea/JEa
# DATA fZw3sX65aLWUPJ2ir0Q/SwyqZXNjakHHDv5xjalyP329ydJ1vbHpmn/OqsTtMtz2BZWlEfnCBFG2tAt4M3pbZsx3CNrGG7C+Ezva
# DATA QcxFhTYOVE9jdfIPnXeVSlv1NcZiYKkVG3yJZbq97njKKPteWGZpKrFFtA2lec0dXa1Jbs7pKfFHTbAniYtjZCeWrkIbjCemlEF9
# DATA lnNwvnmQvy7HR5R1J3tTy0jaDVfXAcWmqZO8KHIBDrZbqMVKs3kQVlrPFXhML861FtWLGWlocbUYQlQFWjFXoDOCqs8toiJdTFoT
# DATA ERULKt2CmjqD7vlohpHbjhASsskFaUnAKkulkuhdCpZ0abFl5BvFh+r7DfxTcRFx23ZUtO4l3GRSNmxooVTKrwkxzga1i1K0PntM
# DATA m9GsHt6CxBIaeJh+BvMvgAXNFnLWejOIm6jS9HqmyN0jfZ9axOWVvDjrDFP4qDuW16d5SRMynWX3eT7pH59jfDyTouYiqiy+6Zpl
# DATA a3vepjFVl6MCboZbuqtkZKTXtjOSCWQVSn/LnW8Y7qzxfKJdcRI5enXqXNXxMdKSigzCTkCVy9jUg1q60h33VyA70grl7kjJywDa
# DATA oH2xohFBx4B1RhEDg/5hY5L/sRKRpw00I3bobc17hyz7EzXjA/XuQmcC6uXdHqewwqk9HamJGA37RzXQ9a/dJozFsxNI3RQUeM98
# DATA LtRlvu4ErHHc4Qb8Q/5v2uL1dgaqDMXq1MwVkXs225RjK+PKncZzpOSeIFYtcONQExz/6HDUO3fT9eieohKvtrZ6+25yK8F/1GyV
# DATA J4jykqtBvQIZK/JWp3yl1uDwVpU+sCV51/aLrZE6PuvgugUGrTqig1QklCK1kdUwoaIQ9Hto0fvSJI8mt2xC+fn61U9f/prQW77C
# DATA ZNAvf4eR978AJWLkTuKtAfMg3qeokGqA/bFKw0UpxQgWTEntkzxMto5Oa4oxqlIJpM5Oi+TJk82HDV90rFF6F/Rkg0y72P4RB1Xd
# DATA Xb2bVZGFxTdffNC1nT0cZl1Med2dCjUMfOxLc93CBgnhkSwGeT6u3WZGGdf6clIIQkX4rQfMQ/g9Ws/Lq/mTl/+k/v7bl1+zCRgy
# DATA LRBWX5jlOwa98GuTulJn6yNz7WuYfW8IOWe+aeB/tbhDv3j1lwAg4SfXhNHF7PUhpyuXu4wV+lsTvPrFGMCx0I3AJrZHnwRFX0kh
# DATA QMEboCVPPa05ftYgUxr+6air8QkoVG2wVaRi3cs00nFTfXUVZtocQxVtkAWrAJvVMjFzYa63hjxRDc0c4mab5KiTAjmoKoV/N9Yn
# DATA z2awfR7jm5qQb1udTm901Olk4ssG+Fx2+ZNaanqWgmPHCDxqWgfaqGVsWjqvnfRa0C4LYjTqV394PDKwsLEG1S2T4vgBtq71GDcZ
# DATA cHolxvWkZTT+rZVUnO6ivMKXUj+Wi52WK6tVEtiykTptvYtGJVVXDrfF5VPqma27LKfMAnWh1092v6wMJ2ThYlibjgDukOmvQF9i
# DATA 8/HpbDpTN9nzjjrig1nRf553nk1Gs3Et/nG8U7qUGk73CDdfSlqAqVpTgN1VolwrdTKgpAvWDz5hlU0cg9NVZRs8Wrj7M95IUQsT
# DATA ic2fetdjKjrUykrUULTaoeprN24HNvByHy9ENr0D0IfUs0KxiSlz4mti3QAx3gbwsJ8al8V/oHRRyxwaPRy5WO41j7QBk9OEAyQQ
# DATA ItKVGdG4yZwYnzM9bo4zhASN5Djj9hJBGRJqpIK96E5KTLM++HZznjv8hG717hj4Ny0C/+DLPv+yEY/8wKC8yd/kOIi/ZfakMOkd
# DATA CHH+3PsZ8Gy1Fhookg/PFnORgspZFQVoavIvSb5kBYL8yxyEpE09PhpOB44I4rgjePySrnVEuEfA4kYFXbxQW4jOkZSCvZYqiQvO
# DATA dh2K7HQe7G6s7yc/ph+7Dz/d1X9v73y0s7W182mdUl/bZuhuVzSOe9iAbVWN6CzFqx204AqwOJrGMbyowX/q/GRr58H3OhufudcG
# DATA V9qJBErTnsMbWm92quQ1qZiatwW1iqme5MMCYhS6xVG/32JPY7CEDqet2xkIEGphO+hU2ung7u90YPd2Oqn10C76z4azU1xw+LM7
# DATA aOxtfry/sfuontjfnzx5LL0L6Tn9U6MK6smge3rY6ya3Os2EnF7705q+XDqCKkk0Uq6syeuEuWN8Lz+nq0TkVkXi89654qKnGy/6
# DATA U+Eq4AE651SZQfd5wKEduM+5JU8Mz3RA6cu/t1cNc5k0947AWyfqdjrH1RThRSXkmYBm+h2AMSlq9gf/+r/f4/9Ou5MfHSoaND7/
# DATA 5tpYVf+7d/cu/qv+5/17587dd+7pZ/z8nXfu3fuDZPXbmIAZOOWrJv8HXf/v3FiZFZOVw/5wJR8+T8bnisMP7yzdvHlzN+/2FO3A
# DATA 7ZEWCCaIaDoYMoFanCKZnihp+tlJLExRlW+oWpaYX+o7nf4N5lGgWED9elP99Fk+RV0K/wQ8tkH/UP8EjqL/HhVL6DMFl3JVRLNl
# DATA uHXpIhPTmKLY+k9oU/8tVTveM6evrtbWPJ31e9QHJr66D6hkUBxj1O0pJnU0UANKjFsAaUKMmsFcfdWgWSej5BeIvla8hxMQqybG
# DATA EI3R76kXLRFrQx5UKExwIJ8NCVmSXsq+opyeygxdwNOKaa8/bPSL7nR6Xgv9PN0RpI/IlzkRIYSq2kkfAkFIyh8NMTF6lzLYnOrv
# DATA m4kro3OXeOkb/G+Nho38jkZOXKs/HM+m+qWZ3u2RNiv7KnZQsul3rGnnoVHEF73pcPEa3F3x1q4koDGYvkC8PS2eqelXx0Ft+Xoy
# DATA zM9UG3PnBxo29as/foiIt/fh4OBxOaaAPtR1QhClHcz6uG972On0h/1pp8M9I0X96Au1EVIHG8kaHkh1YiJaoa9OjEKjODpR0oD2
# DATA 870gC4iBKrk0KlYbAgt22AacePsL1ugMvIPwl5q8yTn9eTzpPoPNEHV89eboiXrWtXOAsutoNhVnQM23qVvXnMbH02ppIBk0Ydne
# DATA m4Gu3X6nsar+3xoMdgCx1lAGfjSba+nlIj3ezU9HU6Z1hdbuUIQOLW03wYqTvb1PkulsCCODwwAlUhnENzhu4FriX7igtIKNiZL1
# DATA +mNMHcIr7X7F+xA9OD9b/mg0OetOenlv+fFkBE6ziV1O+Vb9Be/sDFzS3NnUhQtMECeQunQ7tJDhSxxQEN3t+ZPHzgDBoOoMjCjs
# DATA 0K5m8FTfADiGwglHQ1hqMS/gZzzGoGoRHL3C7ni3bsl5dHKz2sVw9wKXPUjXZ6qHk/6PGIsClM0f5upiPUGaZj+3l77uFCBefX9x
# DATA NGKVImbyRzX/QLPLOnyMdBGmhdZE3LXwbdbgsll8HA8gfng4Xd7nBBvuRL1YPjs7g9if02XTKmW4sS2GM+u4bSgekisKDdtqAnHJ
# DATA tTsCIwlO6scb+2xZX8sW8PRWGyXcYbti98D8gAUXtw5MYAv+Y8h2y5BvB3QotIfh9Vnsa7qmI0PQ9tG78wykGh2AwVwc8+Sd29o4
# DATA KWyUZSZKyAbCFWXJ+4n/7TzLoU+8QITTvVGkZaQutZNneYmjIrNlYWfVPYm5wV/JYGj8IEmCiFr6qizG7nGSNXr7y6sZaNzd29+t
# DATA J2+v3ob/3IH/3L0kDFvesO8lt+NNS7OeoiH6g6x09QNsiHkLg5s5Oe72B3mviRwj0Q7gdhCZDN6MLEQtaq+sJ/u0eWPWy4rJ+73P
# DATA ivpkmKMumSfmPpiQwXnmVBU9Sh7v7O3DrkCPWT+qFTqnbnenYwqTs4Y5oUDBN/WkhngVx2qjTzPHr6SYDeAQ96YNfWNB9Euv6joU
# DATA gGc/Uq03ZtOjmFqstLJ+MQLC2p1SZQ1G06ilPwDW+9bqanN11Quaoboa0x+BVSoeemia47K6VvqmFe0wny/+olvoEjW/dMP2ObP9
# DATA 5a6qTv9A2JiHz/OJkkML8IEv/njW7YFMN5p2UXncAkCebn9INijjGg83P4fFEzABXjvJm0KLowLQhe8yEzWrs8EA0xXVJunB+vIP
# DATA uss/Wl3+bme5fXGnfufepfrGi5svlU9J5O2NcmLWx/0pSu89m/kpoXnwNuYkVx9iwNySDr6ZFZ3T7hgFFLoTgYCy/mB/8/sbaABR
# DATA Ny91dwIHsvTh5t76h1sbD1EO65+q+yQ+3tp8tLlPT/MXY7ArwtONzx5v7tLT0bBzQjlybRUma62dO3ZlMunUbO/mzsjwi+HobKj1
# DATA Aomuicxd0NM6tAMe8qADtk0CN+5gAUI6XM3qXgn4rDOddI+P+0e6jFzW1eS9FjUBf3x3dfWdte9+9/bbd9+5u/rd767pWwuWwh5E
# DATA Cs0b3eYQPbcT7oXauzO4wRZmEcFH/tk5ymaRkXVg9047uhgNIh2O6HmaNWbjsZKFLQqfrs/cULZ3Orsbe4r6qrV8uP45/PPpxsb3
# DATA 4N9HO9v7n8Afn2+s78rLStlCFaq10QTiDLD5xHaL/Me6Ezh0COPQDnoEXAAbkmZ8M3rbz/umHgO+AJ8lh/nRCABATEF5DDi1Du24
# DATA A5jJA70l2225W+1j7JDZ3dbY4Te+s935ZGfrIdR/XiT6DNxHe+RzOq7A13qsITc3OEC7z88sHbEEirwrDI3Cz3G1JXrPD/LJSDHQ
# DATA 7rBIINQbDyzD90hS0Ug2Xpx0ZwUGfxwdUcKIU/U7oQYSPuAN54ILm/n9lt+oOXBqNteC1Aw0z7inLIXR5OMyHhyIC2MKVcQeULPL
# DATA dM5cZG7eIjfkHvF8D/0l29VzS5MOldp9c9+CVSXHs+kMl2oI1sIiQQdsq1eS1+vYVrXWQOh2xR56UoDHGqXxVAJN8iO1uPeVvDxV
# DATA 13rq4mn3PFGtDokXdAeIs5IUYxD4Ne3oPkO35CWHFV9YttVkr3m9xZu8Boa2r8MF1soZdB7oVUqZCC0N4sfasnNbEbvltdvLd9b2
# DATA b99pvv1d9X8/CGBrUu7pFqzmhxD6rNpjEu6829OEo2kmFrxnkIVtAn0cdgd7wNcRfgzEVcwNDw5+NeT3WRYA66XCJAi++GYkihQy
# DATA Fm4a41ykfe51utM0ENMO9Nt1gm335058K7I79xGmyLbAz1KZP3ImiGkLwixqXCpLltWaPh9AVDPO2uiH5LtQnHR7ozOIei7EMGw1
# DATA VyHfY9DsHI0GTXEWWORCrSuDgJH2WbhZ6O+U1IXpJus6bh5iiWu21+R/gT+fqIUDvVNNDEVr+uwAH+snWFIO1SteFLaoi5Si+6ZZ
# DATA H89nkOnLvS9ohTeXPtC1kP8njdIRk6H2SLRwtUbb9M2qIb30ODZbs501twXdU/c00DUkc3MGQB/fRdlG3fapBPy6c3uRPj/WfTX6
# DATA WEdUlWIqB6WpP1FUneScnNslnXyUaIhwigJTQbBU8Z5tj5JwC0vNrswoKaR+B6KpXKttZVnhENdR7zXxyBqIkCvUqRp5U/15sLzW
# DATA 9vdJ5bVh7V793l24N6jmskUWRmIHkBpX6/u6SXECZiLYEaQz5kR0odc0T2C4PClWgfsOA55nh+H1rW44m/G1xPytfBMD28ywl/d4
# DATA NN9JHpilSZRQpDbLFFWU2oMxyZ+rMZyd5FT/KWpukAN3AXcOnLVAguELOd4fiRL180EPpUznymYPTkhWXMqB1FSP1vLLeoyBlXGu
# DATA tiGKjHpPvXJIEr/R80JWBL3NwP8WpBr9FiH4/fs2Tj5eWg2efJR9r2PuuRuSQ5l6ZZHAbGfrVpPTfzZEdnRRqJmlneCqNgonO31B
# DATA /jCIEmgOT5SJIyDwpdxQwPFsD6MftZFo6W7ZgDRNfjrQaK077jtXb00m1XOt1a2h9gmCZSHyBs3MK4fny3rvYJyOQxNAJDMBhN3j
# DATA HAxj1kwgwYus6VMGZxgrqZOt1MK80FDUsqg92CEeQ+Mw8VmAy6SOlo69KlDPjPIi2HfQsnPQpswudZxLy6NHx8dFLtTkq/Vkjbwg
# DATA 3Eo1pt/cufqAamxpzSH9RJCwP0Thzryh6l3GhjJuHMgKXxFQ70GKv9y83c4L3Nz4RRgcAwWtCgeRpiCzzGJUFaefnQ808rG6zKEh
# DATA GlfoPmkD9cNugoChibp390e91IstBXdzRjw+4N60wzDrUOWUEUyjbyYq7/fDGRlLchbFqGkMby0QOhH6YDKJe0G9+RC8XGuxfmT3
# DATA aS703QV+OCsKMgWWQFgAXBK3z4dKKP7CZ4XOhEA3RTXvx2opU6dod0o9bFojy/lFvTeC7sUr3cAq+A4KSu8cjFOs08DwDgfVn/2b
# DATA lqllDclxwYNr6tPKG7dJfbh0KAYW0UCJjBVpdckYsEn+pbPpeDYty3BeZk8mbxjTZdQGwBocgi1Z1XM4Am8aqI0Hacu2Io0rujYa
# DATA PNeGP1OWMWIImbxgiEt0/tdgdPXEB5DpH4vv5aDQBXp4XhNvFS+A+rNFVKpqXOoGn4Cd4BwuMs4E6GjKonF0ojpUE0RWdI23Uwt8
# DATA JWj89KRjvB2k5CuKORwJ7O/C3YawrR882dvvrD/e7OzvfG9jG4jrLiDGH8G6gEWCzMOJSdGtVcQtp6pH67s/+HB9u/Nkb2MXkvWi
# DATA Bo91pt2eEp5UDcalRyQSNmJ8vLrH63t7n+7sPpTV6U+gT2JyjFMB/zQsAyQ0wzOwLytY1BwLVk/oP+Wdrmlau2SrPPJXkAkAD6FD
# DATA FRFfwKt/gQHlVgEWZVx9FiWW6ROAp7Hs+SDte5KGvIzANrTyT6ulXc/piw5WaAUfqj+brwamz6m8vVHheYF6xIhSuw1grK6YoO/d
# DATA YhNj/5D1YoZRi8JWJ0tlwcLCgRVZNZvCNiqiesfdczDU1qVq17W+RCaHH1p9p3bD1ncydbeAa5lv9aWwIXd1ScYTD+q6T0L2D/FC
# DATA TGVS/tJQivrSoguZKrOFea+gBDiVBOVHlv5e//g4R+g+uhHcx0ZHas6AlyiJ1+PG6K/PzPYi5a7gseC5T/Xkq4f6Txln1YwO9zIL
# DATA glHdYbgxqdp3vJ6AA0epGzlWh5vKdtk74L5AAeEQeReztiXznM7dHmrdo7ahMImmaU0vSxm0BGu3bJlOREq9h0nDP9QT3KiPMEem
# DATA v3MvtVIP7ErHLCg0kwsrZFyCdNjtnauH6gaLwcazg5t6QW5STrWZhhuB4lq3SxlxjpR4Qp/O+QwUdYptTwtunrqfXaayi6i8Qa9A
# DATA JhuUgUdV0TSGfz87LxwXrGseDXs8yVUPnp1Mjd1cckR1XyfhuZHsouUjscvgxhf1JucdJfT4wR3pQ7V66rmJECXDPJHB8Oi4mA8m
# DATA 9udcEVYYMzl1pg+kazEa86cn6pBA1z7AnZ6oD4DNoX3hHBTWfrcewAYdlI8XggtFZ1j6AMU8a4dBhd1GpSgvuH5A04i/bAYqhEzh
# DATA dZcXNSQGYAOlVGZMJtr3tRk7QhbL6bpFL62mtdalNoJMGr3UlbpbeRJUifBAh9VS5KAapmXu3oy39p1k3fomgX1Fyb+DkWK3rGNK
# DATA DEgPeaCjIzEA2AyP+oA8j9D8yaESUHuDc7oDNqINObH6rz/F8WnW117Nvfh1FfMqP8oPeLykzYY4+D7s70kO529szvl0ZOcjCvQA
# DATA W91YQdK25gnhmCiV7eJd11XbM1NZecxlbj7r1rd9xYYUWzHDRrKj+bUDmRbbeyVMUg+Az3g7yi5ZFo6wR8G9IwyOlaHM4qipUm64
# DATA 98n67bfv7T15tId+LZRNj8MgGsVJV72sjT204pP8Ra//DI4nqnkSZB5jSsWqfj8dpmQOQgkY9fHi5vZsMDqspbeY9GeZy0OJIveY
# DATA i/E03eQtdLMNrE5yRlnIPKdi2q3NKUMPoYDlOv5azGV03QnqrMn8dT8R0416pQKbnqnHYH1n0Yv5lJL86JiOenio0igswbUQCcIg
# DATA a5SHwKE29WEB7keKC7IT/aakFfcqtVBLpDlYtAG8uizD1UUDHaDnHIeet9bUDT3WCEppIVSA9P3SukNbmXhd1h0lniwTyF8s4jzW
# DATA k3M0E5RHtwcf6JvQMt+Eqr7W8ebRUHPYaWuoJXfvgPDo7dVVIT/osHE72c1k7f/9yf/yNvgB0n3T2BQjdzqTHYkjdOdGys4LYL3i
# DATA XUREuaL78L/b29l+iJDqpVcVIjjXu3GYp4bIYB4XkipRvgS9DXnpNYSZSxAAbF5Jw4DWq6pocTiUajYrD8pd++8hdtXPxvPtx3++
# DATA s/bO3bfd+M+1tbW77/xr/OfvN/5z52yYjIZKmJ4iulcvT57NupNegvaK+8kXeT7GKCc4YIqHINgD+qWcWx+o5+pAQvFoJCje8DiT
# DATA nQjh5CcEGGHiMtVRHI70j/6Y81y+fmToySB/YX/Mpv2B+TXtmlhPm/TJxJHmp2MgFUtL++BimOjMoqAnJhxEnK10aXdnZ19r6gkA
# DATA 2JRbRkhFg5qSLT3c+Gj9ydZ+Z+fT7Y3dDn+ZrozGU/tRuvRke9OrsUCi1ON/yxpoaEi0bOnBzvb+7s5W5/HuDqBKurXNjs9WZFLJ
# DATA Rs+vEZZoMoIe723ub1y3loIE9gdbmxvb+9fuyqBPIYGP1j/rQAWdDz/f39gDp0gbKGNewnMlQuMUdvY3PsP5TdODJ8P+tL30UEhz
# DATA VumPW5+1WbimSwiG2xrm07PR5AuQDxrsEdSDLBcTPc9LlEuqdapkmT4asLnc0gGn9GwvAc9sqQsjZKNc2niRH+2B22HLnEk+j0nV
# DATA xlnBXinareGJl8ilErsJnKqlZJ6lg03Cdm4vfdoFXvfheaRjai70km58tPkZzM6BnYltmAmMdWw/hfzQA0g4ox8pZnoIK/p0KIVi
# DATA wp7o0SSaEnCCilaql3798WNoyWvoAa5skdoNwl06Tg8u7JeXbl9oPyT7Dx7HO8LxuFyMzBa2Q9bIdyvMCIdRZQ58LjlHxDLJoezB
# DATA IWhAzbiKo+4YfFg7JHPTw4qUw9Q6/lcmpNO3FN6BTnSLcTU1NLLRH3eckphVr28y+i25ISVws+6/GOQIKLSaYBoAfNEvOrhhjrrF
# DATA 1H08w7S9eIPyb2sSvHI94WJHHPK7+RjqUfM3zKfS1Sh1zK8gFFJbmcnTqZYWjJmqEhNAT6iveqD0jvR03dP+AF2B++N7GMWYNlMy
# DATA +1sU1/44lW0eq4NAdvk+9O0CafxlcnGxlGCaeZYt4TdegkBqBDXVyWik5U4lUo4m4EO1vLaq7iFgxT3H/Tae3ldf9Y9Ox/Rprq5D
# DATA yzr664cz9Xisbjxc5Pm96kKXl7pH8Js61O8f493/5mB0k1tUTy9oHi6TAvZFcoGjv7Tve5PRWNZ3TLHDJWPUb6tHqWpT/wdERS8c
# DATA pQnGqa1NZoNcG+OEQQkOUTo8nlLsC4Uf4wcEwpfDA1wPfTrdbaxratBSYuAfJpYoq7ZI3YrEh/5u3iWgB62X6w7JexWTVieqbqpO
# DATA gwJ1hwVdFCFe5Djt5egJEW6rp4Q9Hes4HkHaoSkod3DKzO1OD2f5CP97jP9NmVCJ9rPwi4qynGHsSF0Wz/rD3uisBiGw/LfxFlxH
# DATA etQzo1a9JG/ko8EIHPjRW1CN6kE+UaIhEgyQIyGePGFymRxN1HU652TlNC+vvfxYNLqElJP1NfbA9faBoCpq2rZHyegM/PZIlu6D
# DATA WRrZMmh0FZ8gu7Pm7IUifn3ApAOosoYl1ErC6E7QS/WPnha37PlXP55egF4GJ0FdYBW/AL1O45GSKje3Nrc3SpNvxqamwMn2Jj3F
# DATA ncH4kXPnjNUeYgfFnCZFJM2TsbrM45FNKHMNTxTaWMCWrjEiiJagHXVa0MFIdLashgR+Ldv0NRcBDZJoJOSLJyi+Gayig0QF4XWH
# DATA Jbz7yfGg+6zQrPm+InhPRSA81asWOIc7x8znJsQnpkfjpIdXin9rGyMKKuvKwkNMBAWDAenszVmsFLZG+i7GZ16m8eMTXSjZqJql
# DATA 67XIcwR/rr19Sn3QxEbC8rKIws5IAG1nXK3QobvKu0pKG7v58YzCyxMur0MjenW8vY0mXfSh0je5xukXcHsag3K8hU2RtxRGpSqR
# DATA qJU2cC8ux+CJPdS9455F24O6PbQ9aI3GTKKbeWvcnkwHaSacEiaQ15ax0MQIKzM4d07gqCBfeM5haL7zTDmqGOcptSV0Lk7EdqS0
# DATA 7B1AmKghykhnXp5olKtRZH93tX5hv7lMg1TOOjfDRFTtyIHyXvIW1/yWuh2rA/TUpHDHjnL2QdlF7nvrGhfUenKraojAcxRdkL3W
# DATA nh394dQJS7VF4Ne9t9++83bVDtaeFHS9Eo6Tqufg14XaisbZSV9xglQ9c6Og1YPSRMs0GYFPn35O+z54zcEfXhF0+4t8DYS4lql/
# DATA OjM1hhuIUqWumLn6Nac8Rl3+YbI6Wr19u2p+ngzB3Tt58tGniVhHXa8ML6GGdApPoerOp10GW9GFqBs+/4Knjb3O5t7uxsc1/ZXu
# DATA K45GPiwZsP9dOMbXGCcHgdmBoI0Qrp6UxtSfBPI1cQYN/TL2iLXbXqbTsjpqOvzMtXy70TTqm0LdffOaOMQoz6a1D5qKNGQfHKwu
# DATA f7d9sVZ/+5IPdJ2HlFVSeZgU7hbmF5gNT/miT/biIkasmfTQUfSiU4kTUY31q9A9L9EE8Ex1BAlmHLjdbKwzgsUUKmnp15AtYoGv
# DATA 0GZvlyIOLGSrFam9rRixaFscOol7gTnGIkD6TgfDzlWe1G9gBKWjiHspeDuDN+cbWnOZTICVqyaHLtzT68TvrsnHjLoW7gKno+e5
# DATA w8Cuy00YErdpSUSFEkYLAux/gCG08CgLraPgIEDv4Ndt7WyOTHYc46341diwVOvsQLUswmJRPcnTRJ+F7OO/H25pBhrnIGY91QWs
# DATA o9e0ig/8t8ZQ/XfI1N4HnnYFVhufpHmsVljRFeND8B0nqvSpr05/QM089bTY/NRRYT/GpWBLRA0YZnf5eH35o0Zzpf1WppXYNctJ
# DATA FW+t21/ZB5nPWv1VwV7OnaNwcipZr7+TNHXAxg7W2h6uEdAnEizsRzdaTFvggk8U5LQ7JswmquZ2W0f31sGLCb/wTv/ioznMByNw
# DATA n5+OVEdG0xN0v0ctjXT5VzQ3ZrVgWmshDtW93wQCRMivwzhu1Q4ijK0tZkYnYJTMDsydqY3yT6cj5IXD89SwIvXfTKAuoplIHty5
# DATA zBeHwbyIR+GmLZ7D3T1Oy+GZOvjoG2O8ZtzOOMzOiguHNL5AOpknXYXVl0zVXOnDjeVGk568zptzgab34JQ0l67cI2+OwcKmZu7y
# DATA qkSJjQrGngb38zo7McKBVbd7lmSyTNzds6UrLqTdjAslcNLb3RO3IrPMEtgg7w5n484YM84SoqR2mHTVG+qdyeMuc2RRECVpq7qH
# DATA xWgwU9NLwASNBhufSME0LSqY9rFmSNwj/KoJ0zw9uRRIHyblOEJ73JqAL3SRU94ulhiKjLRE7YoAIsSSa9naGgOPefM8Q27O7dH0
# DATA I/D4iLh0B7AdDEiE/H5r+3s1aMfw+jkEOpgCFrLULJh+Xkp4DpSxTICknRk8HaCkm9jFlD00vWJhA0yfwYl1um7EDR2rVAtbw+gG
# DATA 2SUKd3AqMXPz/f3PsizerF+FI0M93Nx15zReCcVhexXVAmnMqQmmSz9AKgUjW5NPWbhy3S+y7MrripxXLk5shfm4wtR6ZxXBVems
# DATA Upi71yHnwAYHPMIH4ulasAFOxrKzvfW5n47F/t7+EJKnOPSp4tz4wKZVWVwmhzHFMh9e+AZPLXIW+M9wVMuq5e/SFRdHIYnu/EV3
# DATA RwS7bLEd4RE7gY5sJO8ahYI7OLocWg5Fs4WbfyB3ooHH9XrAC4VXix76tKrb8vR4+V0LeMmb6+ikP+hNeNPw/qvkLJYlSw4SimPc
# DATA BY4Q1c1YHD+9dwo8PhNqH31uFf92kHuAd2ASdOAbwVsJQsyNZABEZ5ypysI4nFndVxOpLgbnzrIWkXU1g9EcFXvWcLMuBpOIX8hZ
# DATA pK/4qn08AhlZX8wLZt6RNie5CevE385i6xK+eKAEGR9ZFrUUDOJUYgUgrJGrGAAM97cmACePg9sttIDWYhsOHArjG47PlENM0f1w
# DATA hfB2ch2+snbvzrt3LTwAfBaI+z4tg86Nu/1JgXmtixi8rsCUZ5CeusZkGWIQXbgtGa6HqlhgJwoMDjIpU7p6jE/1ta8EsgQQPw4A
# DATA VgCxZDAtczcjMfl9jQ4h50MHh94Br5kW/ukccQnXQ1nYEbJnkV0hRuE7TKlHvCnQ2YBE/xr8PelA6i27X9E4b55XNUuC/kANQ+1E
# DATA 9tQqkuVl/JoyXzJ0wxmlAwBTnrP98FCLTjSsZBzsSotjkTmT7G3yJSFeOiYIkYIdW9zF/qESCX4GmzV13L+0igJr0Uk425lBNZp2
# DATA j046jEMpRoTqWVjz68zvLlXHtVfOcLh3uF307MviJpj0gNDM2gcW1Wy1fu/2Zep3u3rb8bD1N96iv4EFJ+XKEcbJUrUr5FWQqj+4
# DATA VdoTKBJBdBYUxkg71bVGcZKG0pzR2TkkjmpwqBqLak+GfROvEgQZ66XiDugAoV5T6sAILL80BrpMVyJKQRJ30JlTUdJv4bMa+N4r
# DATA VlXISC3dCdJJLd5B3aEa8HmsHo/JHYT9gZ8HzduI53SQerECh93i5OmQHYWS5Xz2dIhoQQ4thY1I1YCKDjFVQT4ByNL8KEnNZjVl
# DATA YFxUAjQDWSSTJY0lOrEQJAy3mpap7+Dtpsb6czYEIpWgRQIiAFh5yJ/bqtUromVUCP6rC4Eio+i/YMfe8Wx4NJ1R2PDRSXdStNL7
# DATA f/jj996vZalXG5hYpnkxBj9IbFVVD3V4paCVHMGn0UXduamCf1YNizFsEg6F7ST+qedutN9KOZ1M9HJY8j/8wFm27zC+4r9BLQZh
# DATA zMDv/+D8XrR+6PBoAjJXF/JEwYDegzQXqNTQz0zFGT5nMEV+Vvg3zdJt4m0VPuiWxF1xp7FfI/E5Q6fUtWFQrPBLPCn8tyXd1G08
# DATA VS11qvh9ncmXE/BqmyMXJERR9GMD0KltM0XaX9OkcHZ81tFhAYjqYZJTm+7SU/AD83vg9xQtctiBDCkB/X21+QL5h5LzYETlMvzm
# DATA IGrdZ/h3Ga67QMKpd+qITUuLoqcpltVghRpIOjatNKhhL4dZFCOiK9NJH73z4O17+JY3V9OFx8P5wGJt2IE0KFLpwKdvgS1Sfo7v
# DATA 5GdQBNcdPz1wavSh56h8K7ldoRw3Y9a3F6fGLF7hml7gCmYI60yMp9oJ2mM1HiYfCTMOOptuJs5NDCch9gAoKEh6UYVsBptxXLuD
# DATA CcbMeQfdaydut6gf6jlGhplEzGcTmLUJrpLmi7gwwWUeT4wW0aXE1x33yemr+c0Jv1NFB79QYrytPCbcmlPrlI5aK4JSoVzso46q
# DATA Bft4Rh7/RpgwjQPaJjIcAbJuKg6D2uK4pgBQT0C4z6INAWAsC/pGOPZD4zRyDS+KuRHgMfTnJXprvXZXukNA8VE3zD7hxOFlXXco
# DATA ZdvJY3Qt0Ck3ZMpk7R9BNw6neIBULAV/cgtBAE0N1MjOE+9b3wlHYzHOKKzAc5PQXwvXDFg9W+E8S6pIngHznDhjcFRzcnkcwK8a
# DATA NUWph3QhjRBueokq60hB0FQGeuc5W1ivlAV5I8N9dBBlY4jl3sFmSTZkkkRbiZcCYMCUcCOPELR733ZoRGg36VK0zlqs0rTy+CP3
# DATA KBHM3O1u+shADHyWxSHCbtKJvyLd+b3NW+kWkEtscpIhn6CLd3GkZBKtaFkKexmfOpcyYSD1fbDVMtkAh4nhyNtennqRrLGF5jrC
# DATA wViH+p2OngOMgdH8EnaKeAD+i/6lV4bs1sEpRl98x4RF1nIVnILZYA+gr8B4s8xRvLjAybavRkPTn5aYzk0O1hHabaH3NV4s5Iah
# DATA fgebqB0qUdvvnU4yqS6OdYfkmNEhxQDQSJyZVsTDUxeFBPSYkCljPTn+IJ2j2+OA5tC6aJHMm/HaPC/FLKsU+HCJTbISdg5nzxWx
# DATA rc2ItWAD363otIS9voBXTEM9WrhMHDHrbSY3eFtsJyNh9hkWK+4z4fA9TsCB+aP3j8Z0KhCNPHAUNdRfd6uVuGHCi3kexLCsvMXz
# DATA R2iXz8YgZ9lCGFfe0lGAc2ztNJXF8pVrpu3t4L7kL40b4x9ZG/7uKovjEKxwaXwfL1+B6oLD0Qbt2P7X0hL3uBJHlHSunuE4vYKz
# DATA ytzawi3F3mi8s+JOLeGe1QNuBZOwyIb017UWeIKxq0/MEazMX+2aW9jznIvsYZrtlflb2VhWaLwaKq3w2eKgOyxliZpn1gUrXICf
# DATA LumoLD8bmuA6wU2BGwqadOxuxggM9x62tU1G4z6yOUChaIBaDaGZavhTo7Y1ejKTD7gtKMYT1Mp1SQ/cuN/pJB90z5cdp9FlcBpt
# DATA AFJpSq5BDResT/qEJtwJ48I8z+MHXCO1g2e5wxEjFPhoBfxnrT+2qSVBUZU2UpQG1A+0C445Jfw48FCKafXKXJNsbXgF0f0AFyoI
# DATA s1G3irvo0TCGP1EJRSVE3ssGBZZm86YFV0GNlk2rx7wsF/3xZQPiK5fC7MEOScfi9eTu6nfvySEbwe04NcgiT4cGTeTxqGBEkQKU
# DATA LaqhZPm4GlHE7ZcktCGagj9hiqrd81AVtM8ekPhJRURs7YMmBsX+mOEFsgC1wEYSqVW/TEIGoKq3EbV3797hUNqE9enJzcnR8lFX
# DATA VaGG69W2rIrfdCg32GsVbX7enfS7uBq1ueG8aptwV3leLhO3P1U86zg9mjLVwVwzbP6nLJSVI1ErFXYfU3V27F6CU6Sv07zd9Uv/
# DATA Ju6QDwjSShl9AGhTdrFWR7uhzgjtN2knLLI57pLCdIzSd+VxcnrYannL4eTukc26h9CfBMfW0o86kOH5ktwZO+JUFAb0Fg0I31dM
# DATA 8YAqwSMUSq4VPY0wWPCJOu1OgI+CozrRD+T2yBfMHmvCzvK1VMWJmuQjAic4zA1ybHqF68WxEhegSeKNVXZE6o/ahjpGddgPyBcw
# DATA ON+FhMoRL0REJuGdhLPKPYH3mUjhCJ+VXCddEQWgnRJfOCmz057kg7Fjx3Y8YaxBRfeey5cpO2r03jWgRQHXng6/AcQ1IAZQONhl
# DATA N6sxy1Rn0LpBg4tWcAVUM6e2LHZweKlKpnnBezB1doE1jrYpnJwcabRUyFta+rceUJ0UUgejIwNPwIBxx0fD6YDs+uplhz1Rdfvw
# DATA LA09tkxRk9Qk9Ek1Zdgx9cHuxvq+9kPdffjp7jwfVbCi3NNWFDcWwvMpte3/vh1KXe/eq3qWwpQBFLGeOemGiOvUOMYVlG639Bzm
# DATA q7PxmS1+Dv5jceQFAHMAE6UzbXEdX4eiMnQERuE6EOmnUcvwNcI3yzFsOMhIHxwRXV00saU+xHkZIuNdUepaKor1uDJw9xZ8KOUu
# DATA ddUwUTE0ZYriUwxWLWZ+a1FyNXuna61exwlLuwBXeV9d26y3VGH+kHo2oXw11sWl4JV/fb2Kh9wVNPJsVd0eSX/DUAsfihn3bcTG
# DATA F31FbEMnSwf5p1OvvrzDrd9f4yyctLLz5Ltw3U9Yk3MQDG0UWh3MEGCnUt/aWdTNAT+u27wSi9uP/c3a8/0rJHK874xSrRuxXuEx
# DATA /jRv81RvoIo9UjWRlXvhNSexfCLLJzPSizLW7+/Kkvl2oyoLG7UTUuqFIcauR565J6heKgvuHNZSAo89mg6QMvcLjbm2rAQ6VC7O
# DATA h5UVwpnA+UvT6xxUqfcCn+gG6Da/yM+LmuSQMY5RGlsaGWZXNT9cVvcqyM/iNm7jpFQPavN0dXWvQ9G0KjbtwuQU1WhLkWwpjJ1e
# DATA kqpCJgFqICiyvtHX8FdjY3tnY3u/nphf+xuPHu9/bh5sfLa5t1+Vf6ScVNIB8AyztICK3FOgtPGtIUQ2g7Cu8++4FJSxBgHeTgcX
# DATA SxZeN2AYpKMnBmBPPj8I8JkESGsFJsXvAblJNQkSfwAWgfcQB1en0hZBxQPMCBSrvVdSup4DpUMyMq2qn48Ra6UckjZNpJdB0jgi
# DATA P++PZkUnEhcRvW5J+ARU78ZLmclB1SIHjDjbAxEZZONlJith/OIvHcuy82pJAAZZrLKADbqvWwkap2O98azU7pRpB6/Yh9bTCxLD
# DATA CK97PAmLfZRovyz6xhk1qOICadZzRKMz3XIBeJ0hvCaAJ5BxtMEEuoB6Eo1HAjrcDuwkWI0LblAOHbjAaRAAICOMT7ugQGzKMO8B
# DATA bcmgPYuhFfZPO61SEhFrBA1gdXx4Amd/+loRv7Y4mpBThQ8DEJl73BidDjpJdNwTG8iQF2zubRozpPUbaSYSP8s9mk23V+q13b1N
# DATA sW0v4zheKGA5x9CdGjZFO+evHdEH+4exJU8MgaaF58zzWciiTXuF2sGZDYuUrIxzBJC+9manY7ZsZv56ktrVKFivIw+FJckd5nXE
# DATA QoJ/lr74EeyGQIzydrgQoQL9i6uaMJYOBJZtYFBhDGGMD1hlzryFJc5qa7pA3pBd9G8lctL0hmFwX7lhS3GjfROEGv4B0s3yAVZe
# DATA COYteISuL7rjSj6V8GhOai7MwnWt/Fz43sv1RAjYToIqFE1p0LjvePxK4kV0Eq2TSpla9ZaJ9qFuC1zOl9kRnb4DrpnWRaSD+YGK
# DATA Qgyl6k9FIwa6rV3R7WVutLIIEsrlMTnvhXm7Vud+vKzJajz/la0Khe+q2tRt3e8IZOqKF+4P0cwRfFDVQKCyK5s2J4RR5+6isrEE
# DATA XphqS0O6t8yChooalI4ojTKKSGVBgA6gGQjwzfJsU+kui2xeloRIv+ROlFlJ6SYkQ4IpdbwV+FyRKcAS4kAfK/aFQ/L74h0Dia/h
# DATA RNF6PTFZqCkwdYHG4AbsHkg+p24MT7iGWIj8Qt0+ONED9F2lqnSeEm2+Iu2NKNMiqiy9vRvOhaHknhDGa2Sv6RXozh0jsx2str0k
# DATA b04sA0pa2BKysVVTobUDxLeMbod/xtRy1TvWo7wW3afyWhrHWvZNf5A34bj/AgKUVI+XaVEFIM/zUb9XoHlqBU3WE8X5C0VuJ6PC
# DATA ZgqYFI1SZcK3cMHXzV5Z/XDtvsF8CIOnYzNd1OjpGDk9dB2oqAyvXZoDGRwtbgiM7CQSHuI+tQcEbwHyqQG6qMU2MDNArZ861sWt
# DATA 7Qhiru1t0Rw6VKpZJhScB4MpG5wjV5lmPrNQxy7q8JwDFCeSV9IK+STUJBAX9KwS9MEoN3yGJzQcGCzlUCpWrFYSuuYitFe7x147
# DATA zZqsrNrgK2YJCkqU73JUZU9J4Hpt1+NBaRXYhtHy1rP29e600S2HUrO30UQmgGDnuzsclXWRbR7M6KIs4M1t9soM7XTE/dV6I4Od
# DATA j6pYNtel8ULRjpRrRrMFLBQl5Iduam+a7njaCxLyvQCHim2K8mnZxc/bOzL5UsBUTBULJPblXL7z8r/C+n1DuV/n5n9dW719b9XP
# DATA /7p6+527/5r/9dv4n5+UVf8uplfLz3oEN/Mimq2V09ebn9PTwRXzttaTx7NJ/hjwVkrSuOZHiu0W0dSt5+YxJM1WZ+bB+v761s7H
# DATA ncfr+59olmx129bGm5qz0VEsujsYPSOnRPA903XoZKO3OdOoTDj6aH1786ONvX2bkRQ8X/EV2GS31unpPXqEQYI6R+m9u2E+U0jJ
# DATA IWpHO+7m9sfmG/XefaE/vHc30jlT6uHGY5yGd5f29lWPOtvrj9AztGFS4BBlXPp3O092t9e3IgWWRf44LozicaQq8nPc3Xiwsfl4
# DATA 3xSwNR12j76YjbmSna2Hnb39Jx+CPS1970ZvhJsMN9D778F/k0F3+Kx1Mx/efP89AHxHzJgin7ZuIiSjeopRY+9zUMR7K/TzvbF+
# DATA AmK0dZl9b2X8/nsrWD2EPGw+3Nje3/xoc2OX4mmORqfjPpB+hNLSOFoIo3X3ncunP1Bb45ONzyJljxGD/d5dKrO/872N7dJSd25T
# DATA qY3P9je29zZ3tvfQpNKAXmEIzFFR4L8/pH+K58/w3+mLKT9GASptvODyZ/mhOqr9Y8UV00u1+48GXXWX3FOTTVcvewszStVCx1x1
# DATA Qtg+H7JvLlxfNVQfq7lMb9KHTx5vbT6AjQhZ4zvf2/jcMSDEgflcUD7uO8wEIYA2o2Y0oXkgvL7D82ngV8LAiFG4Ty8ebAH8v44A
# DATA AGTpqiaRxljwhZE/zMXT3fxohvETnPc+dA0J5nFz+/vrW5sPcRbVHQgpK36jpwdJnIde6YFL2GyxmZNrAzAhGONS/Vp7Fy/+6dOn
# DATA GEeFLyo69mR7b/2jjc763t7GPpLgNHOwtCWhl+nRQPyOQ2rD5Y4wTm9odE2NhGFAtgEO420fmAriwGNAeevLP9BYeebPTgMP+nff
# DATA Rry87mQahdGCFzAJFxTD0miklxQ6N5kKYLNGGv3Y60btg6ZitT8eT4Y/7s5e/Hg4G/xY0YuDNdWtHw/GU/wjU4WeNhq3sg+4V5jt
# DATA cTOUnY+5Fy70eGbi+orZ8XH/hdq+ZzkkKOGbryVC2TVWNIJR2umNUCS98r5zlpX33vvJ7bfvLHAEHu48Wt/cjiWCMsQMa2xMIC/y
# DATA GNdHrRYd9n5v2FU/9dnvFkf9vvrNE1UGGXiVE6q7J8+oxOTj3Mc0XI3oUoHvqLaEZE331i71G9wlitVJ7X15LBpMNpS1pFun2Gik
# DATA WZZddeKjNBqUfgEOsuO99QYA9vUmhwuSqamhdtrJaLLAvib0Brut//8OuA/ToS7c3akim/ACjI5TEn/hWf9QTWWBN3ZQ3L64u7o6
# DATA h2XjBO19/mhrc/t7rstpHA+/Grt+TmNyUda3HyjxemfXbbQ2KsgzE+7DiNFIOvzyJqP+dpVI/1UI/ovM1qe7m+gCVTIEO28tMW/C
# DATA IbVAt5XXn03szPbOfkd9uPFA9ePzK3cETfXXTyWwcA9VfU+21nfxulOaDaBDFgyiKBijgG3HknZI2mNVmMHhNkebwzpvySPezoJM
# DATA x/Ysx9WCndPuF7nNwWBTRiCW3dtvO922f5YfK6RottWArGGjOFbRlB1wbA7dHtK4oROlU4r2lA5NioWbp9+eG96k1LEGJ1ZYoNxh
# DATA hx406pjb1cYTz1mDqavqTee416IWA02uHUjES7ss8wM3Ekn/YI5PaHaq6EelchfMU5QLWEahuZNS6fpUGYZmd4U8AbwB/Fwa5QdH
# DATA +OlQJuyWNzua0YzAn89OC7GX4PWHm9vrigTBy5idriNycGBzmciGoWS3vHsaQXw20YtUYsGcGBp0WRAv+8gNTbTP52W78Oka6ne2
# DATA Nh9t7of5Lbi3ZRkuusfTfDJ3dLE8GOhvbvvcH47q3hDk71OIQukMCRS6hq2ar8wv+sj8NN9UCFc4/gefrG9/vPEwTK1REl7rkJim
# DATA t4lNum7HVK2FgRtGGGi6sZuu5VQY7+Ibuvq4L1XTDyLOevOG95HYLQ2yPaIYe7DW9BBidbYM2wZcALFyQ3diIbuVVCFKBbGlmOha
# DATA GRqsFS3XlKTKkjpcRZiiJbadu3KkbkBzIqnp3wj7q8g3JNrN5gcZldDnq1n15m6P0Bgnj7A73+JNhJ3SOQv4ZpSL85qAlk3r5Gsx
# DATA 9d64ew5lgFsRFppQ+TshuoEuvzph0yL3eqJsXOejzb29ze2Pw9u9011GJGvpfvuqRguN8nRCiPsuTI0GB091s6D1g98Bi8OGJB4F
# DATA o2BrPQsXcEH4Ke0mvkAsGn4K/G8Ol9OaAGdOHqp/JSq+Kj7pDjA5MLRxIMC5DXY/Ax0B2AkaQsFART6aNf6ez2WaP+8O0qwCMtdW
# DATA 0wC8xzpW9WCErwlEF6PCvGINN6mP4rZvYOjA33gsPIoOdN9v28uQOp7U4EOC56XP3kBfJl1wK4GKje5LKrrj6uq98+G0+yKqpVZ8
# DATA WE3j1RXWkT5GNGOoGOueZQwF4RzhRc+mFLxY6CKjAVRcopokzT7m6MFTkU9ZuLoBVpri6CQ/7Wo37oKUv7iboNCBft/24wzdt97B
# DATA WmimtAg1OivYXHHAfWiXjASKCuBoR7kP71C379gqr9mliMFI1Y93a9WMi5cT9tGbbPWE57rfw8AyMOiRu73x9EcgRIgRxvkPuFbY
# DATA xgFU1nYVztb4J5WsuiwWM7+shjTWnlbXem2CEcvL18NPG6SGNojc+jls9tPui/7p7LQsxYbMp+Gl0uAJ55qM2U5XCHrMmpnOtVXw
# DATA 16l5s3rn3mrWzrJrEBsZWs0wizh7tExVAOcce282Aby+o/cpRYLrjWot6FfpIX7ghH4PegimB9vNjQgneUUEEhGUUDSUiOxrLqKi
# DATA HqF62DhS8hc0BUGDQ90oj08MnxuzGyV9+mJ1FRXcuh+8S/inT7yzOWA5V58gDZt4cUH6/ctLpztasMdRCpsXGrCzRWV6qrqjCM+D
# DATA jU92th5u7HYA93Tjs32vJzRzENpR8+bVVQqnmP2CeqHNW7QVYVLvrt6Nv4pSj4u0eziaTY1NHn+tiAYuG31M3ZOjSwRv04U0nbsb
# DATA //6Julw+VJLqxxt7Vnx0oHEK3p0eYgI4nAGyNZpDUV42saZm+7pP9H1k6JldcdtqJSdZE2ydcJNupAuNBsRttW5bW5tgRAwN+YaC
# DATA tokglBqKPFlfZ8C8UCSsaaiaJmrkalfBH7JLyYW82wQJeuo8t606DF39iBmh/TLwhYAJa+ojYKV1cUTq6Lai4Sapmnryx7PRlD1o
# DATA M0MagkNjw9JzAXtYQZcYlViSWE2lOFcO7xVjTZ1PNlxXdTYI6rki/jw7raqw+vtryHG7G9tAF6QYF9s7tHzox2XmXc2FWqKp1l/T
# DATA Y5D/2D7NyyxlKm+bGAQJrkkTDlemiZivvre98+k2UVYtWbmdF/utONDVt83WM6bT8+GRVIQJXVcroutaTEfxram/A80FKpJgSDGF
# DATA Q1S/XaW0kVG1JLIHSpsraLM/3ZWDdUJNNj57sPWNq7lZ9QMhKiXKblb+0rDxQuK/Oh7MihMX0alqu7gWCE+37KuizNoFOmheDqIF
# DATA Pcftg3d7Tbj6s99HPiwUN+qgq0WLM0EAResA+g/n2ytytaO6asmLVi2tA4FvpplOC5UFN1juh/rgtH/EUys7U7IL4PSNJl3MJI8n
# DATA QDiHCvdHnPZlQMgFD9MG/OeuYiQnOWcX4+1oaqv7MxJRBVdo8RY/ynNUjrx2ml2J/oVJl+MR7LGvmUwIilFMjjoOHVCHsph2SkiD
# DATA pWwN+SqgAUx8qc0SYyvH55tyZifwi6ghwZnwN2faNHiGlSZN0TGevbgKVJ00uEeaXL4c00mjoDCuIJ84PC7PJ27sIJP8SN0hBRT+
# DATA dDRF/RwFYQJuKifZ44bUrVBk0eP3TfdGNYEA8TGSXC7QGI/Gtczb8LqsG1TksCTHXrMAGXNWkOovPTCl/I+++0Y5IOdfp0Z17nbR
# DATA Gci3LX75KXd4ZOHQo3ndF8v+7mWB541hksB7LuigyMIlfj8JPcybpR5nceFuf3cjNI36Zwog73HYyQqNBBcoPgSyV1EptFjFc8PH
# DATA o45yJYP1n+eaDejfnemoxrCfEGyl9l4tK5vAavcjXMzX8coqswDF8UjswHBFTW6R1Ibe1s2os/Lv9VHW37PEhbsAzNXxL8vRUBaw
# DATA X5UYFwUusBcAsUz0q1np8njNTWip41stpyulpXv9Z3kBlJqjYhrFSff22/dq5fV/E44VUSSa13C2iP3vCg4YJWv7Bp0ybrjLgz4Q
# DATA +kF/OMIj6PhEyC/Uz6w512N2EReH8nNoU9e6Pa/8jBiu+Xh+Hw85lF46l5yq+y4gGt6r25qy+Q7CvD5YY3OhfM+vM0H26DRmY/Bh
# DATA q2HD8z+yM7tMOuMFviOFl5mgtW948Rdz5Snp6LfuyfMmRx+wHwTas5wnHA7vAXW1or9qMlA4qiYoFZuu4PTAErJHss0lTqvbWDzK
# DATA Mtk/o69BNBhXYWO82CXyp+PbHgP28MR1x3QpfffCGMTMVTQhSKnqFfeN9Abc3dg70+/aNa2iX/SHpJVlrRYqZlGtZW128FrdbULb
# DATA 3fXsqPYxNo4PfQQzRA/wm4sM8cB2fBFrof9JEPRjtI1YkCeijbPmPooYhqgAK3ft3AdDMLYy54OIzay0DVwNb7yfbHwWDhTLLRQY
# DATA QhED+1b1abXYLB/1h4nT4dDIFjOwRez1WF1l57HElYyasucLOC0Cw8nBjXc8GJ0D9lhMA2nfqruMiZ51JGBMBDTBYNjIBl5+vqbz
# DATA dLmKJKkLpSoCH6cNJD9eZEkYreK5BueQBxHrwy1Lf1/VughDTYOAl8f5BDEV2ZekBAs7znY+fLL3eegz4tzqpWwrEYOqhOqIji42
# DATA Q1IbMZxGEoxyLPpp8fxoMg3e0mMMk1Yyi+v6Ta+21M74cAuytqwtoqELIKicq8UiuU7UvIjf2x8Gi1UNWH6VRbp+QpWO6gsijNcG
# DATA +TFEQfafnUxdRlucFw2gxIrWnDoZmRSDnb1Is3gqeAKg6h+yFphgDhoPHm5tcTqKWZF3EO5AAOEcz4YM2GG2FFdBMJBqg3Snt9W2
# DATA sliJqpPmq8rc9E4Dje7kGfYItHHct6MOIjuaX+D80RmLB3Nez9T7ttsKQKpA5H3LqSTUj8Lc4/0Q/uhoXa9+S2sCr/GvTkSJqlus
# DATA ORWgYMwqfXhBiSrrTjVuKXyji92mhPelmcYZSbwnxqdWjRbVGvqwAIT2GmD9vc/3DKo+0jTza+fx9s7+3pPHjy8r1pAOBh+e2hG6
# DATA u4LmT/FR88SaUDBLAjlIgoKlmKrDATPlaK/1e7sTNXMx5T21sHgT0wzHfTM2QL2yvr+5s026lj2RQHrhQxY5I3MPV+npmXuCoqNZ
# DATA 3995tPmgo43Jit92nmyvf399cwvcyaVP0Ldy3BY9csGxo2UnxQz+GRw9uWGgmPjdKTEcmaPoVSmPGTsF8zkLK3VLy73Gn6z5sKc2
# DATA pLXqOIarOvcYGUymUgaNtiwUKmPHbClksdfbT2Te4pmTRgHvNLI96YZ2i27469TR5nLvE0MyCEsFce6EeOkaPo0LCxEKAboQhRok
# DATA U4OtTPdyJUmptSKFv41QCtc5h97o9lqiEvSlpOcg9vuVF2xY0KWt9wi/XzCE+8P1B9978hgBTatC0inJUCCsx1UAIwBXBEudInfg
# DATA eYbOV+LbwBIdVQ1Mumf6ml1yR3BuBxanx3Mbqbr5h6kJREpnm4vE5Cuwzk9HuZK0nA3UnRydgF2gWaZ/4AKqrxLpp0Ij8QZ0CraD
# DATA RoVQZ2i3b1uXwChGgUqBL/W2o1hDuOPKcEqqITLcay0fYsfp6kBe1EN1hJ4QnLJ2kBK4FtUOcOn56gEumGWLawjoxKZSkrE7y54C
# DATA 55JMYQz+NpSFSw5HtHQWyeRhNqxHCyBqQJ5uJHfds5B8othilTw8MfOkLiZfrlI1bELwB0+FZ2MbYpoLCq+cgFtN7hx2wUXqyXT0
# DATA Ra5EyNGgV0+G+RlDg9aZRUnkDr0OMdK2ZBMRlHSdArtF046YJ1iERRru5c9hTsU37suFbqU0x6gP+3xvf+ORkAH19nCaUJulJtDL
# DATA wAUIp0i4NXjR9FwNRvuvrrqRPWUrKdQ48S1tAlaiJV0abLTWhog2kzVNR5uV9KweCF+SmDUjlExT4iZumfBz2vvN5HWO0mXm+w5p
# DATA /qT3GTnLODw0PTs7oxA22ISKbMV3KhRQL64Wx8wM0Ztf3Bfqbz5CLC9xdhsQG+Ruh3QSgx5Pm5Kn8jP1Nxw4ZwqhzN4bmEGvVr0o
# DATA fLZTOtzwAP+4lDFYZjchb9ZuvB7y4a3k9rwZNF9Ia7v213NWTsIQknNnFNiJZKLj/rBfnJTRM0cPyjcI4TGbH8Lm96Uv3Dky6dGz
# DATA oIjjHIglYpRBpMxahKIETUe1jy5FRb5Nu59HkzlJDeiV7giqSVQNkZBiztFI5ep6anz942IdaEEyvjPxBmeoonGj2uMq6jTrWSTy
# DATA mW5ELqOR0Yu8yHW7/4I8kkURTTszbytRNT9UJ2SIvnKle1aqJLl4aP7TL65tAeQK6iXH8fXFbiJnLh1jqsUEqy7ok5HELTl5czL5
# DATA AmY77KwnpCIOZ2jFoqJZXHYXg21rXHm5C2KSe3iJjknTCwr0cWQ/X8KHVWjXE/ODFiEi8kdnCxZvAYEei5VeImiRF75FcHHTajTu
# DATA ygO8s1RSoqemety6zqvcOPZ317f31h/s22gljRseM4jbSw1KpaW3J/fqwBWR6nMRvuFuzKWrCKORTwXbsSKi5SxzuV7+YqxEWYyQ
# DATA FPsgSDPuLDqjpNPFE86NruQ116WziHpk3kXkaDZBHVbrtWQothM919wJ2nT4Xp1/2+XPtGESsjlBeeNPgikP4tMZXEN198190p53
# DATA m7pmgJvFzju+wZlp6Q7MVfvTvLqiLmXDFERnqUoQqdIlyd3hiAFXUBFwXT0z90ayMQrWUuIk9MCT/jMMBnOPlvvpkmsUD8dFtWTV
# DATA m/6Kt317xp7ljhynlxdmnZJV8URE7SDmRsQjlbeheB+v0U8rNrqt1BP/APiidPyYwH3DGyV/4O3q8rHbbRm5XmNXbaMRGRfl24gw
# DATA Knrqo+6ViqOBqZ7aN3W6G/cKnRQUqB6ehwpaVI8eGRwzzrvcbnMmXixRhYbnKkOJDECSQOzgYlyFbTMPdr6/sfs5hJR/tLX5YD/N
# DATA quiWGe784xUOK1zJcHHI1llCssxpN33CPEX88VxqWTngb5M3coEbhuG4OY3LudhC6LMR3jQ/3Z6OArOyROURZW2ELc3qz6xU+JHG
# DATA OpxfvyXdA76uSQuhvxR86bvgOwgrjTT7jO1dq99J0mf5MJ/gllQf6nPi6X2Mp2LTCGzGd3GOMHKpb8nqkjztdwcUba1Pq+OGww/L
# DATA 49CMS0Y86usqcc5G53CVUGfdwTcU6+WoaXSMxdXDu8j8YRgEQwaAy1UscOu4P8EgkyHkMeISvr+EtvNj0fJMwN6i+F9adEUJsAHX
# DATA xrDpau/rwEHGC92i5hYN3YqFj7wmDHYIYPw+2QSdyJIb5G6rc5dkCw400OY5Cw7Sk5jfIDCK9VuGLFZUFQsJW6xHjqG5rGPO2FGp
# DATA p38FyjjT23oItJe97ghi4cKLxAFU+RgCKFs+eR7z5XXh/LTOwGeqrm1xqWQyWEmZhRWKEF1mBvBmVoDdxnQOdGwko4IBgePnRWAf
# DATA MY6INeTNsQOf4fAzw7kky+CspozPIW5QPlZHK50oojk6xfgQjDnX4ADioiZNkJWoHhA9DgpHrsrQJshKF3GF152wajHziLwAqGvm
# DATA xh0NCDCoIwvrowAOaGPPgNTZNXMcdhyDmz0bVpUTcTHny5gtvajq2oZ/B9prNSsxxbUTgk7TbeNcuDb47UsGplCVVCEJU/R8Yil5
# DATA lW+Ve0YFtiHCW4QeC1HOuYksCXu13yrJImXu/zoA6nnO6p9FjFWmU/o7/7IiJjlKvRcgGYSwEVAMc/eKhnNJcmF65wbMuDRBFBLP
# DATA 25JMiCL8rH3px3rIDXXtDbTYJrqS2jHCB2LXjMgo4irUcrF58c6Tti6yf0nKoimCt6AcvnAaKAt9O2i7Lm31xb4ykX4VwkPd/9y8
# DATA ccL/SjtQuVVi93x4xihOzmRcZ6orQKMIuXvUPyI34n5Pfdg/7ucTNOWIn4wmpbtfm79JLHYnSKbwRFTXaoV8PLOKzCIfaL1+bUF+
# DATA 79Eb4v+cirFBQ6zxSAnezLDMlmCZ+JV+49zcdY+i0FpXhteS4JMOxpZuR2Bs2dj+L3KQIHxcn8D+H+GwlV4AvgzruwmxkihMCeJ+
# DATA dlVUyml3ou48GAAO/V5JArwMZmVU0EDql3ZAwhvhJ6YnvuerheC6e9cdAEN4WNy6Cx79LYkCxICFivBSSu5neWPybDA6rKW30iy7
# DATA rAPyX2vQPT3sdbFY088AV9e5XGgIMV2tj6EyzFkxFrrzVLhLORGuTbONbaxrU8u28cBojnlsalhBjwyWAX066rj5G+OyrHV22JK+
# DATA GQ4pddx+zAyV+P4soryL+v44hgqjx7kR8RFZNPhcasOv6ujYcSyY4lGQBVLKV0wXe6mQI6PcB0lgyjehqDgW8bwrE8/KNp8jfUXG
# DATA ZOUuPVNS7NJYiphbO7ysUcG6US12bGul97MoNHv4dbkfQqT4wjerjze2N3bXhUH5G71cXff+Ye38okdUKvMiK7ioiBuRjWqI6QU9
# DATA KHRlGKZzpfiKdNGrD/geld40M+dSWVUu7iFVBeljPAk6jze2H7routbeUSIlX0W1E5o2IhsWx7eg1wTXtNA47f6OkEI2WJMgVG6T
# DATA j7kq0rx4niPOeE1hbTIEvq2fgT8ttagH9lrWcKZHvY63LlFffr44U+Pz/XRsxJJswl8k97VcLT1m//rg9dhpb668aeO1FmVhvGms
# DATA JbLu9cF47zuHvpqv0fevqTZwVQbeNDpXD2/SShyXsU6Hy9khS6UCQk8HrA01hEqEfe7mH1Xy4gRdpZ7h3431ybMZTPZjfFMTsNKt
# DATA dJMYeHI4G/YUG08U+esOEiCyml0USBhHs2mC8waaL8jAAH0uGiYRMtQMiOadLjdWS5eXJTIbaC5bj40ioewLkjYrywgkFjUJXTUz
# DATA Rs1a+R3N3vKE3D4X6w9LQMBejmjCSJiYqo1T3RrM0TU+422zcAc1eV4Wm0jzYYRg4+/wH/iywA2TRdOLw+sGdDw4/3SAQ6UAOlvg
# DATA Z9zxwG0HXzrZN61DgHoTYy9+GS2G6t+sJK+0zPGwKZ7Wzqsayx/PVGeKROxOJIrRqaybvW+2AvTC26fBPDkipzsBdWe26qWTwG+i
# DATA ytTQzj9/nu2cLTZf/uTw9107hb1kNlR3M5hJ2DJQ9axQVLVkThybSXROtPEEf1jjhdwCVbMynvTVkRDQzNT0ItjMWcA6VucZuiLI
# DATA IUEHLlIswUwF/4ZLf9gfJRfDPbcFSATFVF3nJ0GH1hTJN8fVpLcBZZxN6SISBJiT2l6K21mdKiBtAFxcEZ+o00FVV6cDq9HpsJ8C
# DATA dE3Jt9Ma8hw1YX/w+/sfcCfcR1pL2Rifv+k2VtX/7t29i/+q/zn/3l5bu3P3zjv6GT1fW3vnnbf/IFn9NiZgBigVqvk/+B/zf37G
# DATA uIubpOa62Vyr30SR5Wbz4OJmv3ezeRMFxKmiM+rI3azfxNwa6vHLv3n1k1d//vKXr/705S9e/urVn7766aufvPwyefnL5OXv1F+/
# DATA ffUn6pl68vJr+OvlVy9/qz4WghNU8X+q1//88h9U4Z+UfFVP1L9/rlr4zau/UkVe/hpeqUZVUVXlr6A19X+/Uk9//epnqhs/Vf/+
# DATA tfqQalTFf/vqL9XLn7/8ZUM1j6qwm82Lmzrzi+rEezd6IwScwFQd7z99OnwP/kgGSlJrPX16Mx+q/7z/3kne7b3/3mk+7WJepSKf
# DATA wkvUwuF7fAOHHx4/7+dnAMCk/tSaOHh81u9NT1o9JZ0e5cv4o65tDsuFEhrz1pqt62Q6HS8Dn3gOnz6gWpb3INtaf3q+/Hg06B+d
# DATA ew2wMLdcTI6Sp2mRD46fpvcTmnL/4fR8kHvP+qfPnCfolNe8n4wOf6iWn18NFfODwofdIl9WfRGPAP5lmcQ1+zScHbEJvP6vJ8/7
# DATA xQyl52l+OBp9kWCSHSUtPzuBu82JYkgno0GvQJY6PVESdlex16Q4BQGcLiWQJzsBvbp6rtjbaZJ3CzCETEfAXBvJ3nTWO8dvR5Ne
# DATA fwgAT4xZqwRDEM1PAXoSe41b/f3HoDMHMekY/FSSHyf/ftbPp8nz0UCJkO+tUKH30DNokg9gGP0jGpnq7jH8XukWar8UK/C8UTx/
# DATA Bu9QNoWyp6r6FfXwrRenA2xV1oSrVJzk+TRWHyxB4/9j712XHDmuc9FXKYcss1sEMKjCvZsz2sObxG2S4uZQYjhE/SgAhUZpABRY
# DATA BXRPazwRlGRbZ4ccRzt8Io7jOOJsx/5x/lOyuE3rQkXYL9D9Cn6Ss761MrOyCpdG93T3zHBSItlAoSorLytzfbky8/sGWXbJx3hF
# DATA UT8mTQGy/pVbfow7MEGI0nuv3ZEb6QP3BHQTiBSyiXAwCY/bQwWnTp1lQklynh7Gczs334AbxE0P6Ae0jrKD1+6E0tvwVuv5PiYo
# DATA heLki4hIptgqlMYsPCasE4fVSdiXankP+Isux0ehMj68YUN63zuOUvRjTsu6KyP7iaPM3PdgHqIDe+p6+XaYoLn3Q9jjSZI+5Lbh
# DATA W+9QflSlosACMYd4VNfPa0pQKq+KOVaV8ISMTP69j8YhNeEc2NocnSMTp8+E+WY1St6/99qcbos8PEvd49Qbh8f0ITlGlBh6hWPu
# DATA ABCg5J/RGgxXYalJzaNnafrNG+8I0VNvW6CLnSZLNB0e1gEv3XXprfN7rw3j4zzfMjRkZcvoLxeLUocpNsXrBFb1a/oRzZ/B7Ksq
# DATA upQKFiKT2ZB6dSG9XRrtDuUVdi61vaba1QWp9ODe91JvHlPGlnOqJBpaRkuqlCSZoLoDVPcb4WSw5IXP0SThWUQUyk5yj0d7b5iG
# DATA JxhxsIMQNUztZYzDGyaRNOUwWoAXkWYihIGX6FuUcawwM0UOUyYNEoL6MYLpUuuXsT9T3jswuHuvjWhKAEucF3sUWZddFYgey2wD
# DATA 6eaKV5Qe3XhPt30hK7l8Gp65zyP7X4TT+SFw/3E4OEWGvH//V+9S+ZdW07m+g0EJ/Un5cnL6+Wudt3fe/iJvL2Z5BSd/zT7+ai7+
# DATA Yg//Ajn4a/bvO7n3y3n3W3HuYpF28Y1Df356EA/4F/tOGumTLNIe9L52mxIWpDeyd9f+0y4ycE2YFzMZqaOWVHYyKw7PqCZSVTCI
# DATA U3a+HAgsVQRXD0Ma7YIzDstNojBl0YApOW2yrEmFHTAVIp5GQ6+/jCcLlADjYyZFppx+P8MjjLZ0/nQJ8Ibcow80HsjKgEDgQDKb
# DATA nNa8dxYaww2gTg6Pj4ojt8UR63x5XEOBcAgPw2FKziIapcqwAH09y5gxyXsQRQ+9T8lWsC1ML1KMo8mcY17IpBeORmglAJJwFC1O
# DATA TQn/KlmmuY9WRSOkk3npcmagZh/bqqK05r2lJI1QpSjHcg60ApyprRA2njGGoRsg1pAAJNHwkOGecHK6iAeMbqhsUbrAXoEjKkKI
# DATA fRx6Ex3SGoyjwUMOnfISEYdPC5n5z8/+n0yVFdFi3l+UDZI5pcN40mqzmvcG2t/j9X3m1qCCnaLkKi08gawe4xXRlFpqpBPlyC31
# DATA 9TCmsWgSVRgHQi8FQFnqdpbnnPrEghubnqE7TI14fARBGdb83pvJyUxgHipS9rANyGKwN66UNbFTuSUDCKesUi/HCDeIxNDHSSZN
# DATA i92LKUP8h1E0zzt1OBgA+08SdIbBgK8fIaEYXIygeOLKJO+BdLKa937C9y251ej2KOUmQ12aHoVE58jwONKDBJnPexht4oUUgZK2
# DATA uwvV2JKMm81c9VbdK6NHBBZRxBNKzFTFiCcvhYZ8h3JsNkBloBHBvr+hDDAeDrJQC6WxPsE6DJHFmvc6Bh/Zw4AmSeEXIxpblLnS
# DATA e3BSjH8Tk1Jo/8rTnN2czU4znB1h8q2B/atg/WuA+kXQRHj/W4/7ySOCLz+BUE6frbRKV57goceEeJLJpNqPaC4cJ+lBNqWkx0+Q
# DATA 7uNpmJI1HNQPsVJylCL0c3AcpnvV6jycR+n+4SCZ0CNyiXDZ/iHGrwO/M390x6+1W578grT2D7GfnYb8k+pJGs4P+mSBD6tUtuGT
# DATA 8LEkE8+og8SLQ6gIVJfYpEpYL6omoxEV6KAWBNH0SXgwRjqP+Z4hVEe4k1TJ+AcPZ9R3D4L5oydiJJV4Nl8uKrIPrIIn4GsecxbV
# DATA u/SdNfn7eBhn5IZP6Wd+9WgSPTokb3E0q/LWwYNBBHHrwx9T74xHp1XVv/Rlmp8SaIFfPWg2548O5wIODqgmaMz0/JqPv4fSAgf+
# DATA /JGX0ZRm6Fn1t1LRGDxmi2JNU3n1ZdWaaTiMl5n6Wb5UKAfSHtUTyVO7VT+kqVRG6cwTVuk+LFXjASYwqk5qpovp2smvPLayScPU
# DATA LJOdVyvmoJL6ISNU7BrPouFdLF7/6PFKQbn4dgJiYiqJA2oZeJXh42QeDmg2eFBrtXRp1ByQjGNEACGrEh6M4YHUo8WLbBSla2Ii
# DATA pYvaYMr3LqfULU6LVx9T14bFHDRKjcp3ke3Lz9qWqWmeSD5ovN77IU+R2I1Tr/zRvnURTZn8aH/FhnkmfeDX698sGF2bjG6DdeH1
# DATA +7v349x0Ybm1jmW42tgauhCl/Fesi5J/ld2Auuahyip/FiOurg4i1O2q2TilLwf1J4XkCKv/6LHOXP2JqRCrFvxundImY4t/Eh0w
# DATA ciI39YTnR6Z/H6Xx8PCIhqFag0tW6Cb1utxd4yKZZzYNBpxMB6mU+7+dapNSHUHfgdr/8dY20qXza0FLpyoVSPmKjsiLP7YT7tTr
# DATA 5pG6V2vSI0/GfmUcVMaNylwN4dVFMqfHx76MfvI6zK8AkyWhCvSh4e+m872g1sSrK+1a6/ik0qrhyz6N6PWmyqmqk/3DCSEhMgmE
# DATA XZEB+ZWGBNbwqFRr9UaLHj2cho9UGfz2YHyoMtVPqH9OqaANznSwW+Z8GU4rDcpawBWPrPndC7JGeQlaqM7iu/nNDXkzvcRTtU4p
# DATA NsoJFp/knvEEFayL1u4Mxk/i6VElOz4yVsOaa4dWf1UGEi4XyROZE1d4v4J4dNVVIEznB3Uy5AomTHt40qt6bYzpJiPipOyULrTV
# DATA suPicDn5/sVJFM3Ykv1aq2TKfr1lhhVTbess90mNoxdSlx2py6bUZbBal7rWgjoZxFo/RHOJYoF4XGD0gP9IxwuUa+W/TzgccmEt
# DATA lPvpprd7oXguFdW/Cwj8ozL0ODBI5bDULZ/UEA16DJoGvnEUP4qGhz+pcgyGyn2ITln10cqH0PagmkZFbxiizbCAcnLK4oIeIxU8
# DATA +aRGkCbRg2NV1AnbaLviqEf/MXvfMPYup7PswB+lHv27aXzjDsrpezVCDvQaLisPsRrW5E3abFFHkLtH8dEyjQyQzK8OQo6GWunU
# DATA ukGa90+Uqtbl16qpxMW20C0970sfrSnAX6qaVj03a757vU2rh3lAKmZh585kVyoN3yvDX8vOJb/Io8GweBdVHVru8Q5tmUZzmhXu
# DATA NSpk59Qoe/UKtSwNG3mOntQGYTp8bHkWy+u02dWXrTBbpiMcFr8AX2yHo/Jeb36A2X91MI4nw9Vi8i01hM8rtemSJqWPbYDAVygh
# DATA /G4bT0/q8ATb+2000Fvbp9bD5xYNsk36t0H/tgGtSu3E9lloAI7ZFbvLBqBuHAwSKY2GUuaD2WIsdbIXzPY9XZZNLRGsorYnNRM3
# DATA Lds6DQNULAwS5hZPoQGpQOP44Vrh9fEBKSJWaTm5Thd9m696tvPr1HGdyhMvdrFRqkw14ujhpdBLWD7nSQ2xBYP2gpu0S7yJF3NW
# DATA IaL2LTWBb5fogcHaHshpyabCx4XBSuCePc57yua22IAqGfuP5roZpdUXGjIcnYz5WCZGqwOalPEoqnN0QEVZnJoysiesyfb3Asau
# DATA tTRqVt0vkGFFxyLXIO2mXbr6Ie6q8gKOeksex5zEj3eAG6U5Co0cNG+KB9Fju0rK8zHdHXX3EL9bk0ah6eWRBaJM1us7uAl51gsx
# DATA 3aD54A5GUrANz3wL8A2YbrVD2D6lOF579d0AWjGX3txyzOqnjJz77OhxKW5AHSQ8KkdHBNpusU3TQIFMItOizXTbq5PKDV2zH5aw
# DATA re5JK761hAvKQ7gAApWkJ5NCPHLgW/Msv8kjpXSFvKLLwZthmI2jYgX/cBwPh9HsR4UO9GciRBjOFk+ouz02cbBHDN3tuRHmB/n7
# DATA mhd0fbsqu5s6dinsFs5OTxCGfoK1EWnlUTiNJ6cHbxDESsgvVz555d24r/fQv5fMkk9eqUzpD6db7PNUl0Pyw/Eks6op2N0eVSzl
# DATA cSkqVQ5alfC6fqdXmN1yF1aTqIu662HRO3KOAzXxyVNs2O5+HejcAQCWTb6b59LqfZYNtOBf1Q2FsAbPVHaLT9KInUerSzPRDeZQ
# DATA m8eTSTVNTi5G2QpTL6K5aXU9jDbznzCIm/7fVAP0AiE8Tq/cC57wT7rhaIichPOMUIn6YE+gbQtkx7wYVxZDmZZxXRwgNwU/upMx
# DATA LrZhrSc1ykH0mEdyGcAP/DtVn32jFSOyQINghmS5mC8XfLKhXFkyp+Ld/lUs26xBszjmFi6S9LF2u+uwrFi0HuiMQT/5L9NoGId7
# DATA FkRr07C2/3hj0MGONDTaGHtVVKHYWxQmWfVObCxyGgPTXakm22Z4frpx/lnqlA3MXO2qLM4nTdClxWM1z40uBcY0WN2cH/vl66eQ
# DATA DSw2FGeIO1bLCmDYPC0PRjrG2LJQin7wnj2Xss0zKMFnDWNX7aLZYLvgOqxolLsxPxyWkdALe/Ve3jiFCUUgYTo11Sy6h91Lv3Nx
# DATA eRBZM//hgZxMyZR7zkuaWTWNhstBNKxOE24W+Uq9Y92aGCf+rcq3DmTTB30IR+g34Sye5iGj3M8f8qJIvOYXnQ055aP7onTDil6M
# DATA Kgc8BB9zayr4YYV8ZaXOGhUYBai5YZ/mpw/NbKN805MnhRVDvWsLOwTpj/doOpnx2if25R3cuXNyclI7adSS9OhOUK/X76gNXthA
# DATA 9HryCDfWvbrXbtI/vOwLi/dkAyB954ueDGT595Sf8wN8HpEL4j1TjXpj2Oxh4+O915j2hHcLvee3Pb83bgTH3e8GzWO/Pqb/dr/r
# DATA t39SeHgUjBqjhjyMLBZXRTPykNHTF7JLE3mazHMJkona38Y35puxyHD7p/iF983lu+vU5idz1V50Psh39Jg9ANGQ18JPzQY8q0p6
# DATA da/ZbHmNXtMLWvVJox54frdRbdQ7nt9sFCtm2B72o/pqrXYaXqPb+IHfaU+CwK/2Wl7g0+P17jH9fRdJt+pBMaloNPK5jnm68JDL
# DATA /41mq1VvRfnFqmn6xspLkWrXP24G/rReDfwmXlnt9TgzKiOeL1ZxxTcEQd0Lmv6xHzQmvu97re4Pgl73J+81Gz2v4ZP5BN2JX+9U
# DATA m50fBO1usXjdQS8Kw5UkOy2qld7YD+rTartO/xzjY5MuN5rdse/T5VaL/jmmj6Wc99v9enO0LufNjZaqti+SoR7ghOJjFQk+UBZ+
# DATA yPP7A9VZDvXU9uAb7Va738AFE32iR/h/hwbQrF4JDr4R+VEr6hyqGNvBN1q9dqfTOhSEcfCN/mjQHeAJDjvTz8N2IxgeyvL+wSev
# DATA PIiOksj7/js0XfgoHBP2rNzn7WMZDYXVLEpjPKuHtJ1ux/BUw25Lgkz5kH4gaNILikHnrgABc7vxRmp+852I+nQcViTp0tLcYTkQ
# DATA BnBW6dSaxyeVjgTCOGG1U26X6f3W+BbNVIsplgPlNsxTDbP6gI6hF/1E4a55AVUK5OQb4H8GMXYSPb7E8kC+FiARwBIskqBV/XLg
# DATA xkOItrwRoxgVqG8Es4XSVlaKdhG4U5G9FRtj2HCTSOXJal//Mbr6J69g9x4NEvFgwTvJZ7wB0vtzEJd5d++ZLZC1T5dRevqA9wUk
# DATA 6V62b91rbr6fpuFpbZQm0731z92fTOhR61m1l+8vo1OQPOpn0MNr2A5IueW5pfeq98krB3YGp9EUp7xF4Oy9cL7HiRpVciZOfhid
# DATA VrxROJnAuPe9xyAOoP9KAkLIz3vKHkgmoH39DlX1npWpV8F1tn9o9ItZx4VeupxMvG97e5KL2jjM8LJ9uqSuUFJy5cDKwIGHo5/C
# DATA acC0/ofeExx5HowpV+oNl0kRjz+xS82H86XYSpT2sX48k8f1D4eqLgrlzzaUvyL5hpXMjuLRqRbIMtWCLTZryjLCIfHVTIane5g8
# DATA 75umiECF++d7n7zyDYn8fvIKJQ3SomgCMdga7lanM+hGfDssJTlOTjamKWD00mnOltO9eLifl+b95bQfpXuc5iegF6Rfa7o2C48O
# DATA 1SbSPaGFQ+LCi0Fv+uQVfL1D3TmeHepjLnLG5ZU898sU2f/+h+/WZMfl9/h4CH0HC5z3Orj4foh0flTxHiPhJ2gMeTS0O5I8/dYk
# DATA Yt6NT14JuRrCGnb/gfsmneCbzi96E+UYlwaTePCQ+hS2nn4UT6Nkudjb20cfR6bS6JhARZ4pSgcK84RfVVVIVrC+oVsBswm83K6n
# DATA ZIYNzXujGQqOtsEDTKg3BWHIW8eU6XcVZwulkS3705gasuJFx9xs9+gx/lgD+wz9fVM2Zu2ppuaEaDpOU6EfQCckXpzu7VP6M9zw
# DATA RGX1z5G9H8qBi/A4+hFlskYPvhUOxntq8ye/aEKgOQuF1I5HF8oQviI/P/yReuOfyQgYZ/x3j2+gN+rnfvgj3UpU/9gdDwbQfUlf
# DATA rp8yZybfXyOvMlkOo0xlIx8Q6Vd6n9kkt7ivSfTRwtbWN2TtAXfavVPwgppnisaPd36bDPOBFIcGGPmM80ZPDnVW9/LH17QN2wve
# DATA p4tzHVWlP+9QHVQAuYtANU1t946RC6gU3/XW3n7g/bBW48/Dyro7TEMRAs5QTM4HD69WYSTThSrC6JY/Y6rV7ENfzod6M3lhA7+q
# DATA 99fVtvf1e9wP5RlJi7e0Z2o7O86EEqA4jmrcw5/Iv0XzNgteRRtPHuUGzrdkutnoJ1Mp5uHNTSgPUxuaVNCISGQFA3zyyrqdfHa2
# DATA +HfJGH+UDHAzSPK5PcjveiSWb+tMlE/e2DaqIEjOxmvhl23ZPlB5+QRUoFPCHmJtJgubLGdDfeoMKOvRXwnfzY5oMgjo4zGM98x7
# DATA 6WLJynRv2WBXh+ZAxXrLgtnkdqNsR9cP4Krx0PxNjeRyA3l9mlsxGONb9PfycC9d8x3hRDXVz5XMTMic8relFr2//mvKNQyCxq/p
# DATA Hv1J3k1OovQNqrw9U8XUETImcdOvLDxNKAkFZ7vGiQm6r37oWR0ClVo0OrpgmwaTN4IEiK7bg2YxN7klcln2vb/4C29PZ+3uXZ0T
# DATA ZIoTMiZg6u3uXVUU2C9ukWU9evOfcRaku/HHfSnLq69KQymwg5VDXf38JYc7+LYvd+TJSn1gdKznHkkxHkkb4gaTiPy2r+4puQ9J
# DATA i62Ucxhl7Dio5XWLrumM3I/QFy2jQHFMO27twIWH6EXIozJTqmSdyH7R4nCjQhx7+3fvMWb85JW3zaEwdJNX9wD7PnlFuh6V/1vy
# DATA neeA3N0XydvYVrcX7L+KAv/7b2qf0P9mb+pZcpIsONTqhQvPpxnLq5IAHzajBOih9e8h8HSneGv+Lp/f9R//aD2oM7TDc4OpdG6Z
# DATA AeYHMt3BbHcw+6KD2e5A9tf6QLZX2G6szkE/1we1TeSMfy6cAJxYx7cfzJl1D54tHkLWRJ/ezm/nbcV8Tu75Os/9opxqvIi4xQ6U
# DATA cv4l4nzvNRppy91QL5IhG2aloivrXdYKnlwIJ/yteFC9vHglXXqQoHLlTaezgc6GimPf+97K2hfDVMIDpYP/1jP8hcvBFTC/x017
# DATA QO0OPhhqL+ChdHGKTcXm+bnwBmTjkE/Eaovy1IYLmhbyceRln/yah6iuhzkIpfkp54N3KcVJWvO+N49mfM53xGf36SF1mJ+N1aO0
# DATA xrA6sklPtiGw4BPupjdDq4ESminegB2Zd7xSjFvzCPB5Ys42oQUC2Uc4l2ZoeP4Sx5xhcDjdzcoQ3gdLE+71ZrjM7Efyjph+Ws4B
# DATA G7KaByzFP2YMqZIRgjzUY4ZAaqrbEFxOmAJgtEwJRSxX2RC+nodtTQoOvTn0dhF6K1qY49dx/DqXhW0bAeJN8e48wBY2iw4Cr0Fs
# DATA E8R5hoHn2XG8bXOX2N3n2XR1BSTH6x+MP7Aoorbk6Gvc2BiEBMdyTEBXsooC7k33X5OYqO6AM16PQiNJauY5M1zlVzgqxts/ai3e
# DATA RKS5sKn4vCEKF6ch7zdqqc0k0Zx3H9VkZL/DeSxlVaIQxhzwbYeM6qdMPs0Fk81GrX2N2ZTICP2sozR84TUJtKpM6XtMpsxDryU8
# DATA 4OeZC/Dme/5BUH/tTqJQYfmelrqnteUev65uog/5XXckW3lRFFbXtalWwejBvBssbMojgg38BAOJdErv5T3BqpxqNRTeS5tmfklG
# DATA nviYXzQnP72QGrgjSWD+pGpL1mntVPJLeoeauXLPApwhJmTWAGBTUzFolG6/pFKB+MUAyvfIGdL4LKBRR62t/g8fG8245zNQNI42
# DATA TgVH1rz7w6HHZ2IVLMi0+8wxpPcu1lAUqycmAsbTLkG/LoFeBqUCxGnEwRuxC4PeNl9OJvzjEsuw5NTjVIP/72eRMO8IiY3w/sT9
# DATA mKpYqOo1iZS2eSzYZpwFgiUAFgylMRJhXhNnmBZSkWYy+GmWK8brExDoW6McfGA/Yr5MrjQe4KVJuDW+/qjZdoAOODvgfBFwLgEk
# DATA h5wdct4Oh58DxsqP6G3cOTLhzAuHqjfksLnE2QjnYnjemBHxYbSgBp0dCbVdkXpRtMWSEfxWoiggc6ZE4UMsg+RSfBbbFaUV1JbF
# DATA 18YN5p/TRM66s1OOGxIyMySVQDDYpwS+xVCyy2TYyWiE7V+g6eOxIPPGyQn97FELibvkuq55ClyA0pJydwy/i3EmGfHAwHVu0VdK
# DATA zIqLU3R6i5CjmfdTuKuJ8XSmRHbR3uWgXDggjAMizRMasfKSwfNWecogG6JZMjWcZLxdDEgHRTwiLJbpUW1IjTem0YxbiYspp3wo
# DATA hRmTiiOMSNDpSOZOAmJ0vCyZEmpcKHbBEKjgoaeZQraU883wlEfi7QVFG0qoEm2sy/hAxR9HUUTFGsYjpvaj2R2AGggOsYcR+xDI
# DATA rBayBYN1lOkXdEX8whDQ+4jlfDzWKUSCjKxYmxaBQTJFXRCD6PrLUzHq0wXsGZtEtxTywyhbU0CBFQUTXiVUNaZOKJXjlidghYeR
# DATA TdAF2euk0ToQiyataBwJpbhwGOPsnTg6wamKTJKs90PwvwypEgkXMvZD8YHzlgQm+ImHEnHVIWUWO4N1T+Wdgif1VFpTnY7idMqL
# DATA I+vmtlyoj6huZD4Ord85jpESTDJs69SDDHrOF78ziV/L/VQfbI4EBdT0PMwEC/Po5L2nyT1pdGWxB4bSSvLbxJCp8zxkeIypAQFf
# DATA aulwuYgxbIQp83RNFfMks5/KgAJ9KQkbE0LAdTWl2Fjav5wlJ2Kf6CXURTBGgrBVF/jNhNNfYF8lalv6IhVojlACD43s2wSXWHEF
# DATA dH5qZWxpiCdGpCvl6UJKzU3VRxiJKkxKSE2OA9LYkRGuMMgWhmGeIsxOy2yyZj5h08paOF8w89cQ7T95UjEaOosjiPymp7aCzv93
# DATA /vOz3559dfa/z75QGjlfnP2R/v/5+a+8s3+Bpg398Bn9+6tV6Zz/ST98STd9iftZ/OaP5788+8KjL782Ijq/o0TlMn+F0M7Pzn9Z
# DATA 8c7/hp6jZ3Ab1HO+ojf9nmV8/o5+EE2d3599ef4LnZk/0S2/FaEeiO04LZ0XYDaDQRnHl2jA6dOfRYE0+yhKKJ00HmgIVvPeejSf
# DATA iH+e8IgYydiQjeM5jRYTKxqhB0esIs6jPGaQz4WSyUT5J3qppvndKqqD5USVnuopTlqnOL/RI8htC+usa5mbk9fJTcfcCkiXXy4/
# DATA MBG+aXP3u/KdPfo1K+ywX1NuPVGbW+FMncDOjs12/RI7WHuPGH2icSp5iJHBL2oPAZksigrAdEz+hOuR6fazBWaqpd3KWpoTSZhD
# DATA KfFiRV/nYvPbHNBc07OelczOxcVwOjsOCdwEEtCCO1cEAC9JcPPWnP+N+P6dXP9lPf/tOH4xz9V6yDV4nr/edRNiPFYNsBRP8dVr
# DATA yrsq5EGvm87VSqJqPKqzFC9VwjeRVE2m6qbiKQpsLx2fLsZTTkUOmHAF7SrBo5osX4ikgXjC8jJLrNSCJX2B2l6o+KwckxuFxwm8
# DATA gtKa0TnGC0TchN0pPagRgzpXd5jjBVEsQuwHMOIknC3ssNggmTuNHaex4zR2blJjZ1evstM0Z1eUfMuQ/yqI/zoAv1PbcWo7Tm3H
# DATA qe04tR2ntuPUdpzajlPbcWo7Tm3Hqe04tR2ntuPUdpzajlPbcWo7Tm3Hqe04tR2ntuPUdpzajlPbcWo7Tm3Hqe08T2o7QSu8qtpO
# DATA Z9QaDV4gtZ3VteedNHe4dlXtYVemx+9qtwsMaa1mqdab7W5RNyeKuiMlbITDjZS9ASfaaDMNyIBTDSQZpsrwm+2iiE+DKnyNNFKn
# DATA 6TWDugd1G7/Vm/jduhe0S6o9bb/V6vZXlXKaDa/p937g95rjZvc4CFpTv+N79R/49ca42Tlu+MUsDIJhs99fU4hWt54Xwg96phCN
# DATA YgJBLxi2VhV7qGK9ZicYq1q01HPMAyvqOe0rqOewxVrqOWT8BfWcVrMbXkU9pzWMRn6untMO2n5naNRzBt3+aNjL1XPa7ZbfvXn1
# DATA HGXjVTZj4xcaoqCj3W3hpnWBqgb7kUrv+KTSZSRVWGNqDcaHOyvtlN+mAtx2aEsghroLRwuuR27HTnFVbkdNNLsGrKKND3knxzgc
# DATA JicHdQ/RjbqnW7Ig0MP9evUVOuxuoHlH1k8KtV66qbBWJu68JIZzuGE/wKq3UipJ6yK1sm67JWU11CjXpjtKbhlNk7+LQ6lqzNis
# DATA 4lNo7QswYqHy7MZUhdGTF6AQp7LjVHacyo5T2XEqO05lx6nsOJUdp7LjVHacyo5T2Xm5VHbikeA3rHvA4h/b38R27iqPqRyX/FZh
# DATA W9w/fGLJ9DyWekNl3OVkcOrIJPMqPQH5nU9eeXX1HcqoD7VDUS9ZvTG/RR3QoLsY5x4qkaD3cYxLej5D+ckpn87Rby1nqeb9lToD
# DATA bx1K44NnaGsyKJOFqr6Bfvj2No9/TVVhMLMpKi9O1RaPFnmZaXT85JV3rZN3phg0XKoSyES3dM7HHUF3R9B3PoJePBDmzqK7s+ir
# DATA pwY38m0+D2fUSzZe6C02OQ1H/piAFsac5Wwpivg2HkZhVpBu4RPRYLaEchF7moyGMzknrJlUeCtd6bTsrmfQuQjMzwhfzuR8ihKU
# DATA XoUQ6lz4+PpMu4j8rTkMqnZZrfLXK+wKE+RPig1eEYfrH3M+c3OFt9uC/jPidEz24syq6s0s7wYQMzW6fC5yvFt3mOHTfmqFoR2I
# DATA Eoc7MaDJfUzuuonQXQ2pnNZ31OfNd8vxema540+b7+QxV9HMDqLN98m4zeXnT1tI5eWgqaZzFxxqs7nDxWzhci9YAuLnNq1r/gui
# DATA 9TzU6XmAfNJ1Xq6zEtkmh/XNKCComi0vXXJt/Oc//g9TjnLGrfqfM0UpxpxJOM/5V9VSIu9JS5egSABGS5iKYQYmeOaiBltpTFbI
# DATA okzhfE42yfy6NDCj99EkdraQ4//gY12A/0jz0DJXNS9+aJLZEzJudVhcxbzsnpmffNZdIz9YbQJnuKyKYmpGH72kCxwLZkuhey0h
# DATA gDJr66WaKDfUyzbQ3/6vzQ2kjV6a5x00Axlyphvoo5OE+mhKA5unT/llCoLQmLScIRJJLmle894hLw+QM02OhZCCysCEAyA2OIp4
# DATA WEUDyf5h1U6RZrdQrfX0rWJKcGvtYoaFyzbL3//Pzc2ihhhpFaEDHSQpTUZMz5mpibBc5mlOnzldmVdZPnnzEB1rKNBBGHxHNIYn
# DATA J6qJijiSqdkZFhf8oHU5XgBEP30r2SW6tYbKx+VLj3C/2txSeoyXpvo4TKce7+7Kh7gTXBNxnOExuLCpZY6oYXj9AmNdJO5+NhQq
# DATA jYjZY8EzHc0ggiMtoGYD/YiVO+KFcHJgd6z9M6tOPH375MW4tdZ5Gg/0f//L7h7oDTjZKBWXYPGATxlXU77Shwppc5cKJ8xeHnrT
# DATA JfmfSZhin9wc9MmoaO8HAh6VgyGIBA0D6TZo8adviUJ2X4Su8g+7dpUHyWjh9WH2IVonH9bg4/tURVNw2YAzZkCeB5MDZoQOhz8O
# DATA sT9HWXyGxkoZj8fTeILzBqgpsFQQUv90GQtbDVgQmVhFGlAzQl9DVykU40oNVASBEtG0QaC5ItV97/1Exx41pxDPPlRMMElFlREO
# DATA OuFBXDesIv55Gu2gl4PcxYlzu1DaFUJpLnL2kkTOLqvX/VywOxb2X26X7ZY5NznSBbZqEqI84qDWRuXu55QF8gUiTbuIG9re93gT
# DATA Kt6rveTatbzX0ohuUvReLbm6zbBjS/AFk6Ca5xtKbA4mVSR2JGyQJ4kJXORBJqXapwLCU4hyG5q/vKEr3jIT+VLQAlIy2BkhRcjK
# DATA XNhrrEbxc7NN5nyaV+ICfx+RrtkRRANFYFx4ewwVuMUsqIVvFGfWgaETBazOSUVtJlGPYyaEWBfSWpj3AH172IgLvs3jgj3IZjap
# DATA LN6uCk7UWd7hhbtQ1xZquPYygUc7CQcfHXzcGT7atubWYd067FOixo0g9WbWYd8T3U+bKTpXPHw2ShW3oRLOe39gXnxssLDMqX7K
# DATA 5bXVrSvrhflCUr48tmlt0V7esFdrNt1fCrSXlhI2PVUI/xZi2pueKIcpy2HWTc+Vo2flqODGldNCK/AmK+QU5jSMh2wPstD07dc0
# DATA faVqFnUv9Mtlz6loiatzplrpvLwIjkPmWn/PRlSe1r2nQd3GVBIy06/eQUWcNxVMTwsd6MWVEMdC04KVUOcY6TOFVJOJ/ZZorv2J
# DATA zDgZgkd6JmVEJKn/mNWqJUMFSo2ewXNv6oEEY4vtnj1FEMITAAPZ1VMfA4nL2CPrjkMJLfO+csoJiLuxQKOeuJOsNlw+b1wfNM5t
# DATA Ld9bCB1PPUZRS5da+GIN8K8PSrbEAZkKKZkWtAH/hxLx++rsj/TvH86+hAzflx6+sSzfV9D6++PZFxDlW1UH/F9nf2LFv9+ou788
# DATA +53HQoG/Pvv9+f959tuzz89/Rs/+XiX6OyUh+Lvzn+Ma/fbV+WcefYEioQgBQpkQeZDnIFjIuoF/cmKALwLqL4zdo+iEsANPouch
# DATA qGuVCABG9ekI9BF9UHZpGRAa+LAqe1/J6iZ91jxQw3NfD1p6zF7O+TXoQpwegYyBxE+ixXK+VQLwPqguvOEyw2YX6s9OALCA9/Uo
# DATA cdv6f6vNcnPqf4ywWGElv7Vgb2U98zvRaTSPI0Ib+v631AUPLEOQ0E7Sa5YBZPYwloReLtj/qzNa1MWcEuCuTXj9UoA01mARnPr8
# DATA LB5h0GExeBZxxna5NHkEDp2Izy4LlAdghRXS4DZYYAvDkqn/5cdMbT7Re0+0oUlIlZA4a9xgGhcfzVZkAXc3y81YZ6XjPStxwN0L
# DATA 40QCHUK4PoSgpQGvBAxejiDgrYGCG8AEO0GCSyOC2wUEYqLl6jAw4LnpVTchCWiVWi1/bciiFhfj8MXDU+8oDYfLUIn+ZfnqA2gM
# DATA i2tsLDVYXJQ4lU2fWJo/5tAT1tqYFjGbRwN4fgPFdhIHNH6dmbmpwJnso6MKHEG+jA2wmoyqME4eZ8mGah5YbHF8NhTkgBgdK+Cp
# DATA PChtNRR/ntKljNdSVWsr+CaLhJxZvtFUX817P4KAnFyQTXsPloAhabI8GnvLGTXTQs6w84szJyPoZASdjOANygju7IZ2miRdFlDf
# DATA 6hzhKlOE65whOFVBpyroVAWdqqBTFXSqgk5V0KkKOlVBpyroVAWdqqBTFXSqgk5V0KkKOlVBpyroVAWdqqBTFXSqgk5V0KkKOlVB
# DATA pyroVAWdquBzoyoYdaLhyL+iqqDfDaJm+AKpCpZXoHfSFCyK5/Walnhep27E8zrFeh0OouZwtEZ9rx3Y6nvNXH2v3dtYt3nDTP16
# DATA 1wv8juf7Ta/b8Xqtqt8KPL/pU3vR1aDjdbslWb5Ou9ftd9fJ8hWyzPswV/NLL7QkD/2OyW+rKDBZj9qDzprngyDIn2/Uc8nE7m7P
# DATA N+SVqr5aQV5fuz3fbFn5b1j1veP7W11L8rHZ6Fz2/X7bbm8/z39jx/zb9iJty483d3u83bGLb4s97lj98ogqfrt32fcXa6++w+sv
# DATA IxIpnUSLRMpYZolEDjrhsOMXRSLNI0YkMqg3+q1eQSQy6Dc77VYuEjmoD+vDkRGJbA7a3W4zF4kc+cN2d3TjIpEzjOfV7OFpvs4h
# DATA RyiPo2tYdwisUIfGXIwfzGs1IixAH3kZzWYwrV+zh0VVuJ1MDdxFRXxvpWLfqVHOboqVhYzqRQ+liygtqO9RVfJ411qrtS1VQ8+u
# DATA FnWbp3e1FOtGz1qxT74QaC0JOm7ZoaD2I0g5qhn9MI0OQHq5WaXR1EOlVNwt0K/cyJWt7cXBFNNkggdXzETgU7BLTXEKTgXSqUA6
# DATA FUinAulUIJ0KpFOBdCqQTgXSqUA6FUinAvmSqUCuijhOw6O7gHo0quOMGRX5jnzVJ1lQCUpy8T2bUQC96lV6mmzhbWyI3PP3X/3k
# DATA lf/4xxorHt5fyzPAz+xJ+uFcDhvgjZTMvkknQDr//rmk8wZ6PB9fmoaz5Shknn451SXnEak7z+XoGw5VhSK5ED2iG/nwJ8GBjFxb
# DATA QSGxcEbHnb53p+8vOH2/5giXO4vvzuI/zVn8jXycN3pGXxgREz6InB/3FrfybcPP+ezpY26Dq1O8HWhUTRZGfEBWoc696XRfqSTq
# DATA HjrjAEhO6KeTMMOauWAYLTutIpPkNJ7JulddsU7yKpDim8R+G/51s56iccq2qVw231YiJuv2NZP7oLUu84GV9W4h4/Vaa3PWjb+3
# DATA s64vKjvaG0ZHaURT9QtKYKVlSmBfMyVor63+hl37frCl8jcydOpeAouWAeJFZee0PC7rIdKdqfRmfcS9APswb1qs7zL0qhhH1vun
# DATA eSe3b2CSfaHPl+aOsoUMJfKkyDMak8jT4Jv7pyLlWBiXNO8A81fo1GgcIRCoACLme3OBDcMYcz9+DBzCTKlxEp6K45HmZN+faWKN
# DATA o2VIHmcRRUwNrogtPqUBjuAXjtYrUpA1OdqBwPPrd2C95BUdsnbI+gJkXQJNDlU7VF1A1Zu1lZ4n5qtiLwhNfRnyq+9Df8+wHWEV
# DATA O+c6Yj4ZhMQrhr9JpIujaZzNmYLG+8ioqzB4Z96cCJG5k4iVWSue3rMBrxTNsYyf0iOwnzKiLio4rpBdmfvI9b8dK+qjcZLGP0kM
# DATA 5Y1i8A+9LBxBXydKCRQxBZNplWye5AzpTFHEpFFqFhGF2Sl73nEyjUDKw7MJwn0V0ckQKh7cS96aHGsMCMGDVUa1hVUExQaOrQob
# DATA pgwFbDOMdN7fBTFPcQDE1gnF2gM9yHxANJhoOQsZ2JBd1bzX41kCG6JntMyuBgKz6NGCgSQvqaCC1DiaZAhbqRFWQSAxgSm/zBIK
# DATA XQcm1pbtL21hhElypEv4IU40S7uJWRXmbDEWZMH+EedkRUZ3QSi8JqeKLZ9H/OyhWFruN/SmSKF/zZj/dQSqdi6EZiRl0VOWC/P4
# DATA LBjktlG9i2xboT4QOi/pFdGposyCp55PeQiTMgormNDP9vP24ABgDk7DhSEMy/0R1QUZLJVRJpyKT4mqDLtcJ9hfwqaMIzSpbdCn
# DATA GWLjnJtHlMCCwGE8hBpszXsz4S4J92eYyUACpwDjCINfauVmRQGJkdWFvK8mL/1QNfbSYtA36ylGk9RcESdxKhc0yb6anBWf5x+L
# DATA Uy+9OFWYVtV5CqTGs3wsY8UCsdxc1F7R7D/V+3yjPDEJT5V0eBGqZDQSXu87A3ahLNczjKcy/lzvG7BN8d772negTPNoNogn1/sW
# DATA 3sP9lu5BegnNHkGv930tEbAYRWbPEHU8xpIz6m3Fd91ZTm5Mg/brN79ySrRuarU7ZbCbSH3tJ1KXlZ59viiEzZ7em9AwLVf2tSuY
# DATA rmE6vli/dFJQUBAOYA5DFnmFt8jrPl88yi8iheiOcgteYWO5BuE53arUi5ls1FYmx/m0t+IdgaE5n9NgFuaFmABjq5WZhw5oCmzz
# DATA xwprKyZN2aI0K82jCaVIgsbfQqBbsFpCL8fRxUTSsMlpONdCDju1wZoW/SCNOKJeYMPOoizTWoUvEXTLFa764cMoLchb/fPZF1Cd
# DATA Ov/s7I9Kg+q3LHP1+fn/wXJV/+ad/y1kps5+vSpu9U9Qq2JBKuhYfXb+997Zb85/efansy/Of0GJflnxzv6VbvkDff8ZvntnX5nU
# DATA oJq1WfDqZ9C1ov86TasXQcmWbBjPI9hABsYU2CHLPYuLILQVsycYIjQBunI1OGFOJiGNGQcteFwaKWGeoVxKMMbJ/lrRyKORI+NI
# DATA 11YJq9exgRb9JMJg4QSsbAAqg8Btq1eVW+TmtKtACT0svXetZBWbmLnxTTa4mxGrIq83V5t+YaXYJJwMw1PeR0j28TByglUXtdu1
# DATA 61S9jm7ALTCPUpwVZcZ6HMcbscC2nL70CLuDy0Stglhb8PR6P8jyj9JoGEeIRkOjgMbUKEW0K19OUeNiPCM4tJQa9qbLTMYzgWGn
# DATA ouo9iOfRiorVLpa6Gc+Uut6zUq/apRBOt8qhgCujAC1TdQXn/1JEnm7J8V+739/J7e/q9W/L6YsxFktvnPyz6iw3oT5VLKI3jiZz
# DATA oBMCHpBgNpnLC5yOTxfjKVZkpegH4mpB9I4TLgv+AGlpVIusjtKACTWjdwjgh8fkJzNdHalQm/HWA6zJpkvmUqT8T2OjC7Rde0rt
# DATA jkCEKcISdcRnusQRc+43OHMJcViAgOWJ2BdkAiGq6P/DArzgfYB6E4WSAuKXMIECpKboH+ypAM7Ta+TLRQJ6qAErdTmBKScw5QSm
# DATA bk5g6iI/stNcZneoe4uo/Sqg/Xowu1OSckpSTknKKUk5JSmnJOWUpJySlFOSckpSTknKKUk5JSmnJOWUpJySlFOSckpSTknKKUk5
# DATA JSmnJOWUpJySlFOSckpSTknKKUk9N0pS7UazHXSuqCQ1Go1aw8ELpCRVXHneSUfKrpSg7TU63U+rzarf7Xp+q1kN6gH99T2f/mn2
# DATA PPparKFB1O03Wqt6UL2OF0D1qeH59e606gf0T1N9LQlBUSXXB/11QlB+TxKm8sfkuLX0UcOSXmq02lbTKx0kESUqCldFzTBqRSsZ
# DATA bXZ8L+hSsVue3wimjW7Vb7bUt5V8Rv3+aG0+G6v2VW95zVZr3K777/nNwGt2/XFL88VZGlitZhCtS3LVYttNymnD/0GvOa17QatK
# DATA //jdaUCvoWbp4nM16NKX1R9KL+12241gsOWll5E6kh6ipY6ks1lSR/16xw+GRamjEf/Pljqir+GoXpA6GvnDUd/PpY46faqq0Egd
# DATA DcNBq9fKpY66zVbdb9241BHvMKky9LC1hFRmi7NPH57Qk/9SN7cnA7amkcwMton8sOfK37yD+lAhCNc2QThZelsVKLLSXg3Is4eV
# DATA bXP0UPRwV3EijTSCcgLeJfz1lse2O++NIkRWC9qxQE8g9ObylBq3g1btqKYt1s/m4jglIack5JSEnJKQUxJySkJOScgpCTklIack
# DATA 5JSEnJLQS68kNFI6Qnz0igpcObk7+pZcGp8OZfUQYj8EbiqZ+SkLGVHy1VNz9TSiEVld1upDbyNdVhAavUo1dMT6QB9TDuXiSVGI
# DATA SP3+gJLnn7O1P78zAykSwAK9j+87XXvfR8kinMj5Pr7rvXAxrnHcYG/06smr2aun6mZbZyg/yeKOSruj0sWj0ta5Jndg2h2Y3kzl
# DATA 9xwcpMaZ1FFu5uGpF+L3Ar35gplPxJ7RAoYiHHZTwc+gzZtMkpPtZ32n8SM+fjxPk2Skzx+DZ9x0VPK/2IqyTKPsKbjNySOmpyjK
# DATA gqoE5dPHLe972XKOQTUaqh4dZ0b5iJCNEjZKyeHBOkGnN4kXWMRJaPKQMRO2CJkM0uW0fwhumHjG57Ezc6h6hGDvMZ/f/Rgh3AKD
# DATA Scqc7sKgnQ2ShJ8YLOeg2ZZzzdsYtN8AhkhPZR+dxy4qL9oIJOtgAUSS3KqzKBpmejiT8maLVOAyteM4mQz5rCtyToWlOTDTgaNV
# DATA RvjtiLI8OWWicFNtpu2EWYdp0nEqXbOicxkwkZskCxSdLvWTk4kXTrKEDwZvpQh/m8ybu44c26a3RqnVeEzY3Ge0ydWlb44zfYr+
# DATA BLaI4ZnJfSY434txvOYxo3o+kg+wISUCPXo84ZO5OBuf1bw3mK2ZbdfTAjUwB8o8UkVpwyE2AnFa5hiiYvUPFxeRunPNcZ5PyJEY
# DATA XkFsR8X5dw9HafAy6jrhlF9Hjo5bR1HCD5YLaVxsq5mr08DCE2/Oe+PKJFYqXDCLn4CmnsVxMsNo/lDSk/gKp0jQcGJXSWzOc4fp
# DATA 9Gq85q8LETWqjjr/pYnN0Qmvm9n8Q1Q+Gm+E4LSMTjdAaJ5rWwrhEZqCgaiX8xHcAKe5YWZkUDNTfQ/DLHzeDVCc3+dh32AlxSZx
# DATA e0zgX5+D3HkibkbhZhTFGUXZpNy0wk0rdp4+bJx+3Ny04gGqIpfDkezoKcVzzw14GxKlEkijyxz58vaOLpLF1A+YActcyNU56lcR
# DATA JK1vlvXMQ3t0y3f1F2/vmxdl1n7QZLhwMVfx7K7Lc7NlZbm3q4IqxxtZoWSy2CGX6vZc4lV9L0CqlazZldkoKqRuyZoEPennQlRy
# DATA h0zqB00uzYUc19Y6F2U02JbRjUKoMn+Ft7J62ourhipdLc6KZEeGs/RtGluod3hHZi5e8drdb3rGbr0pQerMazTVPSeIT9MsnybS
# DATA 0VGKgZKf0pJZmH6LbhbfyMMRf1U8bDIzNSKnMbPVxgMz1OGN0SNZM9FTBiyDYVKPtEpUZkzPZY1lmsA2E60yeVpWITDpz6clkjt1
# DATA +iDSLGg7qJx+fbC3U99x2Ht7NN8B7a8l0L6sys4zJkLlHcD5BtlVAGqL0DDpYKgj2IYvVIqwWYXmmdKnvhC0gvzfa9Y0KhG9Xrei
# DATA 0QpV7lo9ox3Ia6191DmFLb5FIK5MwlHFKOgwylpmYwWwSnaKneLSsmq3+Gvjxr230xjrNtilyFFEugSN+vgRMAxH/+U8F6sdxkW4
# DATA QxNIzAKjdcsuilVTiEyFn1QdZOAtXAryFAEMTUutiKpBLSa7dr4fYM0KOSd8V8q50O6aRRXKHa9fmD4hHKN6WUZpkOI4GbZnW6tF
# DATA TJ/KS084i7glw+j2O+aWj7XNElb/5fw+wEqQWqDT0+eoSI4aFhf2eMlkYlb9KI9KfBIrEFgE25xRetm6en1puDst5SACbgPo8Fja
# DATA Qf9w9sXZ78++Ov/p2ZcQ/Tn77fkvWdQH6kE/ZQ2fz+g3qAv9alU8aOXhsz+e/xJyQz89+9P5Z2efn/2GfvwFaxD9ruLRpy/Oflel
# DATA J75E0h7f8xXdQ+8QaaGNYkKUOt7yOb2BbnSCQs8/ov4++Mt4nZhHE6UWdlqRBUFckoFW7U5NoyPoL2s6Z1n4V/ZqnHvKpM0FlWka
# DATA jbdqCL0xDoXVwKIMdzpCFrpWQ8JtKwmta5ebUxPiDQHjZG5u/FhdWK8pNIrzYfrteGEiwdesJiSixowXJFZkKfq87DpCu7TYtasJ
# DATA 3fdEeB1C4NXFsh+ZlpcIfow9tFNPdoLXvPcSsoCZEUKkRjwG3zsoPbBGwBwegGWh2uwS4vNENn2kCB9OWY9RgnUMvkSsESSxZfGg
# DATA 7Sa5GcSs6WfPSjpoexGcaJDz9Jfx9Fon6IoO/uUInd2Wc78R376Ta7+cZ795xy5muVoD+UbX2+stNyEUlJcMJFqUQLaa5wUibtis
# DATA qTf/6fwuTdn5kBPLiegGhAJMzL+zvgmWwFhtRW0J5bdMwxmVLjPlltKa5EVmaDqnIWy22Ek2CPhqgYP8qAdKaZTSaJc7/ViW+/XC
# DATA FpJhMjkWMTIKQGkkVWUkkU9FULliefoEMj/JSKSL8SIyRO/BAsWOOeIRjzzqVQ9FDeWEBgrsGUQf5A0GKepOB0SdepBTD3LqQTeo
# DATA HrSbT9lR1PxizHvL4P0q2P1pobvTDnLaQU47yGkHOe0gpx3ktIOcdpDTDnLaQU47yGkHOe0gpx3ktIOcdpDTDnLaQU47yGkHOe0g
# DATA px3ktIOcdpDTDnLaQU47yGkHPTfaQVF9VB8FV9QO8ruNQav+AmkHra4776QfdGSKzLsIi1ozw1Y0HNU3ac3ce20Qp8D/IuwTSEGU
# DATA sE+HSRqY3sD3lcJQ4fZ2vXnB7ZbOD6Xt0T0e/Vb1e/S3Tv/2Wt+l6xO/V6drbS/wm3StXe30qkEzGDd77wUQLOp0x53m1G+0qs3W
# DATA uL0uJ81gU8aVgNGdo4IBNQMfmaE3TKu+Vz8WiZ4t1RiN+r32eomk+op5Up5bQX3cbtbfQ6mbvdZxsz5t1pvVZp0+lSWIemGn316X
# DATA dHB5NSCxea0GJN3HUgOiYgw6jaIakN9pdJs9Ww0oqDe7rWFBDSjothrtMFcD6o+GzeHQqAG1Gp1+N8rVgEajwag7uGk1IAVK1gc+
# DATA dFlLWEt5Imxcq25HIR7dDLeT31sW/jETpXWTIh1Gw1y30qw1Wf8nYP2f1fWodjFTGtxYw7RgFy4I1XiYVo8wNYaeRX0YHVWstXf7
# DATA sxf05o8q32jUW512n8N++5XNKfUumZTOcjaPBpdVJdKYF9HDFUhlrchtXhxXS+ESE65m9MM0OhiG6cPN2kN5DVfsrG/GHCXYKzbE
# DATA 2MkpCTklIack5JSEnJKQUxJySkJOScgpCTklIack5JSEXlolIaX085F1rCs/z108x1WW4RHdIDnlTXWk1YWwIwDdCOo8g2mNxXze
# DATA SKZMgL5yyJuPt2EpSdiqQhxUSWbq+JompC0eFJM+KhM5fdLCnXF2Z5wLR23cUWd31PmKR503kg/ezBHot2PmuuCztByCLJ+e1Ueh
# DATA nze6jdvg41bOBaZD9qoow1HKvcH0Iopm86wZsPIrhqS5u5abu2WTNPt+vUjT3NpCdc3OD5QuavTiC68JljUsynJPTnCtH3ot4cHU
# DATA ppBu83LPhzT2KXkhtpPX7iSKJHDNE22uLvIt3h1vkUYPmSvywsda/CIbBkwBaJg+ufjsHSnNDkTVb2n7hMl6MNkXl6X6vSjMliCN
# DATA xsHaQZjmBNUPFkLJRyNJkizkBjnWDFqf8Ahkz4hHnZDPqnnfZ+c2iY7JaDAAYlCdqrS5GytxmiQ1xENpQnCy5n3ICwACjeQB5ltU
# DATA xH7kTk7R0NQQ8aJAXw0xrcKxfTlH6qVLnPHGkesQB+zB4Wj8OfgDCbGRzXLjZzQ7W2bzSPgPmTE7nC1HcMQp5lKSIHSRhvFohCvL
# DATA PvOpx/DTlBjL7qzDeoqEgIqw2Jng+utyztfRWzv4asFXh1dfCrx6WW7rZ0zZw+va+QLsdm7r++SNGDQygGQcm+VUFKyjkG3huL5t
# DATA sp8Xgu/iJmitV+362qmt13I6XZXeOl/013BMEIXCPhGURdnmclJrhj+nBGlEUJOXguh1Ne914Q2iWZKQ1UThDBDlY5AICd1LBufG
# DATA MqOi4MjmBhhFqCvWxM+E4RLCPATqHtIbtGLI5Qzne5qIxbA6mXD4y8V4UqgZB4YcGCqNqS6a56J5xbFzI4p6xoSGrAcM4eJkMhGe
# DATA /bJgt+onYZZT+NW8t0Wnm1HSOnq+ApffPE0G0RBq3EJFl6SfLiOJ5TyNPvf92Ig6GzXeBXlQrQk4jRciNS2e1GMuF87Bkjv5Ubg8
# DATA Iq/5IblhrRZY4QQElshyj5J3wIARjkYIinGoJA95Gj/9zgz+fiH6tUulFhFN+9EQJGjDqJ+SRxZVZHahTAKIHUpbpazF++f0jCIH
# DATA HJIpIA7KnIIKGmQaXYA5DvGaVIKlinyaMMBwEvXDtOa9C/yEbJKRUuWGSghsGGKAgSRCfyLEa2MmxltHZMgfM4u1UEKyGVSvP6WG
# DATA j0fgeZtGWPuLB1vFyMfMas3GM1sggsNRZFPkjyHKkYxG3hG5LF1E2SfpTZZUqYMQjI1sx5BXD0/CUwlM6XyqNsx0WIerj/0AJaNy
# DATA TvWSCQM34kvMwn2oaA1BhZnyyQJluMacC8IaC9gP6414fcpAtDHqrErNnkZ8C2jCWR88J6oG4ZTpWQRjEip8DGUSpn+KJ/RzRceh
# DATA uAC52M4gTNNTZm68T3UWctxOJSQK8yIep3V8jkOm5Msr6f0o5lJJnFixXyIkd5QkQyvcLm9NqKORNxxJXys24dXEvtGXT5n1kcaY
# DATA b19a7Bt5u26xb8HlsXRwxV8YzyAcHw1vQPT7dWjeK7pQtXXkBjS+Py6xkN7Im1jc+110DRljyK/JtpxMFHOu9218Cuhjo5KIFaJ5
# DATA GKfeQ0SLw9XS3aSi+NdjqmOJyyRhOjxCbN2Wl/l/lYzMVyzqAnWYL7yzL8/+5fyz81+u6sn8M93327Nfi+QL38XKL1CF+ersD/Tx
# DATA c9aS+bLiGX2ZL89+f/Y55Gq+xE9V/dSXHn39XCdFt9ELf3b+cyUuQ/k4/1uPNWZ+DW0aqNA4UZkXQKZxpjW7VmJx8yiBBLTy3Ash
# DATA mH5Dz9ck7nHE27bh5JRoGHP3Mr1wrtxlHB9lT7vC5Wy4VWXmPt+Sv9lpzBRmc2ZkuG2VmdV2uTmNGS6gues7IBKnup6MyvcNwf1s
# DATA BL2w33eRhqfXKS1DfSAjjJ0KgTnNNIDGeCaGhnDiMtub6tpVZcwgNIwJxvOJPYE6BF/xFEju40ce24X3IW8PkLDtEfZHrttULtqH
# DATA 4GjXTN9os1m0YE5z7P0gH56taMhss7zNOGWlDz0r/Zht2XfqMc6lP5VL13IyV/LkL0dM9va8+A048Z18+I4u/KY9uNhiudj5tsln
# DATA 2GNuQlKmXNBcWcZwTuQ5p9qMQiUxg/Ab0w0g0jWjJs1ktRbFMPoZ4lYhPXEcpywXg8bSsjJU8jDDRRwZN4rCWA0Vx3oJEZlToC2O
# DATA 7UqKR7LNDNME+tifSMTtKI34PIBUu97qpmLr5P1BhcDfL9QjOYT/5ypJLcxQlBmJUicW48RinFjMDYrFXOAzdpOEvxDZ3io8v5JO
# DATA 9VOBc6cP4/RhnD6M04dx+jBOH8bpwzh9GKcP4/RhnD6M04dx+jBOH8bpwzh9GKcP4/RhnD6M04dx+jBOH8bpwzh9GKcP4/RhnD6M
# DATA 04d5bvRh2p1mv1m/oj7MaDQKhqMXSB+mvOa8kzqMXS2Nuue3OuNGp3Ec9Jrfpe/FGul3Op3mcLU6W4Hnd+tUoZ3joNn+Ln0vPke2
# DATA 2e0rXRZuS2krabhT0WEJCrwSzV6xjZvNUkb6Ua9TTjAIGldNcFjvBZ32SoLd4Hpz2Gj615vDppjO9eXQbhRqy2uoQ6tRLpnghla2
# DATA GuVacmg3yrXk0G6Ua8mh3SgNSfz6esolE7y4p1xLDu1GuZYc2o1yLTksNEqreb095ZIJXtxTriWHhUa5jhwWGuU6ctgKrL7cK7ay
# DATA 3yilqC6kqvbLzr8dNUpSXO1eM2yuFUtbJzrWajUs0TFJPzWSYBZI0amu6KcFradLoNXtWQm0epdPoFCEXvspi7BbApfRMxOMpvXM
# DATA BO5ZemZhs91sREU9sxH/z9Yzo6+9aFTQM4u6w7A/zPXMOv12u9U2embD9sAPu7meWXfQDIMb1zNTUQ+1ocHMhCQYT1iSAxRW9EIv
# DATA Upv5WZdXKtcs+hdTLuuYfSciEBuHFclJaS/KmuTsQCQv8hRTV+u+F2fDTF/W75LTt9Pk+CjabamotcvitJVqedXZjploGymGnQOZ
# DATA yK+sHvoNa5FY3esHxSiMNlfeYzkOh8kJL8Rgxa3uaZuz6rbHAQueFZvZ3Ib9dHoSq2q7vlkDza7TCyIaVm2VbJIny4ETQnNCaE4I
# DATA zQmhOSE0J4TmhNCcEJoTQnNCaE4IzQmhvdxCaI+VdcfUcHeVlBk+U6ErXCR1EUf3UBFyu7Bu3qWBjWxmD6YV360fxq/xE4fxq6/u
# DATA P8ZFvu0wHu2dxDNCV4TDTueL5NsA8R9CFGP6A05n/7HuQfO7LLTGQiB7zaDX7LU7Qa99h7O0/y3+o7LQvwsM+H2avTcCGXj9/cNh
# DATA 8ljeUX7FXn//8AnTZu71f1j/0b279K79Q6F8w4VvctKv+odPIgLrigvOyovov3GCeyof+3S3Yh+dL8nrqWHviWQPxnFX/fzjJJ7t
# DATA 8WhFNQh9OHSGV9WPskC7txdW+tQc4av9CqHHHMmr0k7iuxvR7CRGw0xi2yDvSvegdqM3Sdlo5ojXMsaXGQEOkKPfz7GVYDbcm8T7
# DATA h1JHxd95VZom7moovufX94s3wAWr/LyBe2tyepqM7YmWrDNHPx2zimNWWWVWMYeBHbuKY1e5JLvKRlLsG2Bd+RB0XJoBZJIw3wdz
# DATA dhnilWdL5HUb6nQMBeiqRIK8ZMSFuUCWTj2Uj0jqe4FNdkWRzrcE6dq2HJ2/RYyO4QtMHx8w/0BTlMTo1D25GJ1+aEUjri1JPRKI
# DATA tFlLjn3SW4iuX3SnL2zAhEAvupEZdj86iSY0iF5wb1BX984IApfu3V26js0bvZxb9IVVrftLrdEg/igj9BANDdWeodchkGVocQS+
# DATA l6l2WEluN9oeJrHxsmSZQst3JHIq4N8W1AgOh1yfTqIWBBJnisaHinjqqUP3hiyG3rnCFjNu3LP5f6hMDWqYiW4URmR2bVobdVUL
# DATA THZSm/s6MIbkvsSBTgc6V0Fnji4c6nSoM7sQTz4zrr8HLDXEmeQQNyRHYf4GdBpBsmk8SBOLAm/JCFXx34XUu2YDqFusct8Zp5j3
# DATA KOUMtUgJU8kNkuk0Sgex9oGMXNMIKy3YuLAz9x+XbH7vgUSr+qeImUXYZQI3agSURPuXnCn2Uqzh31Ln3VYhqgrPwhL5kwKnCnPo
# DATA H3MAZK7wwWdIp0WcjsqfLDcI4aDO/FrsaWK+0AlSn4vI07rDDJT2UyvADkFT9AVoTcl98TYcqMH5mwzgNt01SKC4Qd3lmG9+I/+6
# DATA +Rk2Itz9AT5sQZfimDXCkxCqDUngJLbAu0ILY8+HdGh1tDOXdKBByWh3cMRaVndUXdp1UZID4t0wpp9LMJitKV3y7cF/fvZ/tU0p
# DATA ytlWNaugmKKqJANJF6cCxgjfsWeCJo9GkuyEaNpXBe4a8nzRuz8cghqPnhYtoAE6G1k/TxRZPxnaK3iQ4Z94R1ZE0YrJwKb0lpr3
# DATA ejjLVQFnQ5mUyk9vQxEGL2nUyckalSB97ORK9VqynitUb3Nz9RZsUWoZeFkwPBVkEU50Pd9nPRlyEvOK1JqeWHOthdgEsIinkS3K
# DATA Np8sefZM88ulIHpWQFIRfe9+PEVdjQitZWOIVTH0xiU/wNd5kjFEr3lvQXwRrxnG2WCZoYE4JVmUvI5aNv3tsvW7uW5Vz9W1ihGf
# DATA ht4FPug6fRN7e0Kv8R//2IBW0pDqBIsHM+iZn0A+iGxrSXVHbSFT/MzzqUF7CFrI+ssgojlIzfuAhmyaet8XwxbzhQIU6yTxeUUP
# DATA 4Y1D73X7DpwhlHAJz6TVJq+a9136GrEhU/tfmyFfuYq3jxCFav6YHC1NMiiJVNexgbMj6vhV4XPKtcDAHUj2BWOaSx3Kik8mY4Hc
# DATA DSNFnCZU0uOYEMqD74O7FCcDM+YtDU0i4UyLUlXkZfQbllAkb1zpR7FQnkKP7DhOqIeoh0MZeZ6PwaN9qcHjvy1jXvnUzls3glQw
# DATA 2S/5OBg2GyBjIA2MZDqEaveySTyn+uTOwWMLhM54etNnflMdEQSDKry6MLHy0OQdRQtpOq5CLCRmyTTChaNlxAMHno5nMlGhcWlx
# DATA LcPHzTu/N9gvQRMpNqZthkUJayxOEhmQpWoxGmcioSlEyVGcknc7QSrajpnGNjYMvzRdR9dPVc8nLMiszngnDU04rUij9bGa3FHa
# DATA eGKaYCGX5w4YKVh2QoYXYNZy5Rbhiiwb23DFXJHKukcdTC3waiJh8d8CFS34St1tzB1PGqV2kdbT1yHkks+2XMjFhVzWKCi4KMvX
# DATA P8qyMYDyXCkqFI4KrHrKia214E3iBY44MxMKS2JCxVJ5Ew7B5A/yeRKu2GctwfA8c5VfpJ9kHfyQVUk++nLvNRpIy/1NH30vHK/r
# DATA ylk+61y+XAgnMhyW5SRWjqRL/x0ksA552+lsoLOiWB7zuJtNZs/tsUaYw3qOv3B51ErMOLj3gDG5MRGIIIezU7Nq9d3kBHLIp8p2
# DATA vu3xhSWiU4Sqvu29QfdHNJgCDAGE5Ej425iExVM2uFl2IrOHBTbaebx0zPz7sVJ01dpUEKMNCZtBHxfcZQS8+smjaEUvqmgtb8cs
# DATA mMkBSKqO5WBBhZRmfxmWnGydy4T1uG2Vy39iWcr/DcnJ8195UKQ8+83Z784+X1W4LN35p1zwEvdXvPOf0rUv6b9fnf3OO//F+c/O
# DATA vsATuPdL3P57kcCk2786+835f4d4pUcfPqPb/iC3Oh3LFwCyeRnH/VN1ANGM9Sg0T855JKh5slvey5YyYZUN+axbKw9yB4bPYGfC
# DATA EYGZTKNGmLByh0OcDEsLY948v0XF8nWhAROpDCdhWYRw0ulvW8Cy1CQ3p14JHHBsDffK8FgFXX4qP6FM0DzxoTJJmOAMEbFrFbTk
# DATA 3RLjMON4DaR/VKBcIRgnarlrC167vOV94NIjwSpGO7rCw+YQATYtEGTGLAHab8ajUTzAhnxsW5YdN5HWANe3ziJKg35OJdy/omi5
# DATA kw1uhiXF3vWsdC13KoQTuHS+/il8vZa3vLyLf0kiNLfk3q/bu+/k3C/t22/NtYtZFqohl7l8Zv3mJkQuC2XElDwsFgzbSqUASHY6
# DATA X4grnKcYeqBTNw77MS/8LTLdavTE0REWWB6SGWQyjyc7VsvcmG6LZzYeeBKTQWL5SxT+MjD+pbtKXKIajSYgpg2U/wkN9TjDhjUQ
# DATA Je2oc8/bXldkJZUlVQtgQRaEOJdMkYJUUIeoAKx8ZtV5lFYZ1VELLKc8yh5aMAE3IstVAmwbYYPTwHQamE4D80Y0MHd2MDvNZC6B
# DATA h28P2l8F2V8TsHfimE4c04ljOnFMJ47pxDGdOKYTx3TimE4c04ljOnFMJ47pxDGdOKYTx3TimE4c04ljOnFMJ47pxDGdOKYTx3Ti
# DATA mE4c04ljOnHM50YcM2g3ItbcuqI4Zi/qvUDimIWV552UMS2pN7+Vqyw2iqpinVKFN+R3qfGiZFmz26531lQ4ZDfbwbjZnFabTc/v
# DATA jkXqzBIeK6uR5cJjjRXRt7qV15Kk2kpe6+1Nee33291WuJLXIKC8dtvXldeelddOd2telZjd2rw2+13+tZjXhl/3ArLf68lro3st
# DATA NtAZdNuhv5LXZv06baDZuRYbGHbCYXvVXpu967SBVvtabKDT7vY7/ZW8trpPbwNWcpRas90Ztxv1Y7/93W5JHpcG1EHraiJ2NJZq
# DATA ETsZli0Ru2abho3uDiJ2w1GrKGLXjJrDei5i1+q0W52WEbEbdAdRf5CL2DV6rW4nuHERO+yhqsrqhvauTUu/zlKr6zLmzO+/nC5d
# DATA OejayJda2xJ05ZT5nMpusdT2tliqnhPmia6uyqhYs55mYKKgply91oo6HGJqWHCS/zT4d6MLF8/IpryuKMOJMTSL6nTKatap7F1N
# DATA MU5WDNQi7tomMKG9crxgo9ic1QJbsOmqxTh9Oacv5/TlnL6c05dz+nJOX87pyzl9Oacv5/TlnL6c05cz+nLM3qik5DjmSYX+lnzl
# DATA w3v09Y7+VYTmGGx+8spb6vjf0JyExGE9VjJjTbZBFE/2OHVWVhP+zKz2Cf1vdn+B2yRZ9YMSYFPfWBxGpzukCbfHJ3jWJH6nnAon
# DATA Yz2asUcwcmeOB9EdtN980N4dsP8aH7C/LPvhc3PwPg9sbWdDZJI3Ps06Iw9FyAIEy2P6vo0L8dme03/BTqxexL6TBypvghuxxEJw
# DATA zcSIZR6HC1gR7yuBHiZDoFqlPpRxYoZa6IMlojG8g8E7WkIUrB+xNlhosX6D94Am6/DT3tt0NQHJvWY/FJoolmhQ7Apkt4kmcJYT
# DATA 5WzqirwB1c9nynEOvS8Ggadhc9GjuUwrFMt0mfVwK5NSqcshem2LXzDr9oOEPN1YnVaXza+afPv9EHSLhqY/jU7CFAfqFaHoSTiR
# DATA o/mhMlBvgoKwTgIH0OMwFWIKyXzxPPQiZJLU7y0XKJI5BF3mKF/No65lo9owk5ZgFRseILAJw8OXYRQaKvUwY5YGRawVsjwNn1aP
# DATA F1uy9w5Uby6ROYwiJmMWkYY2JBBgZtT4YaoEDJJJpvQYjZoOJ5M+9E4wCnF+cdp+SyY/kNesqcSX6MS6nYrDyA4jlzFyyaocLZWj
# DATA pboKOt6Ixm+Mruo7MfcBBgmhInrSDDZUYw8t7qpb5kS8DXFgCe6wCA7QYxqh5sBSuV0eWD9mRidzIVe4bdYvkghu1AXI7qASLFEn
# DATA SPaaABNf4pAQXn5BhvXzJsPmQp7h1voMSx5Vlv1yluub88yhMdt0YVp7/OI7Epnav7CaiyrM+nue52BtnltXzbIOmNEN762PuV2Q
# DATA 4zwBk2nrklXXa7Nt5VqZj850q5DnjYLIry/jydDyaBgtXlxd5PfEDYt3D+d89IYXsPVcyggn8+jFp0QUO5QUf0wPRdDjuu+NohMO
# DATA aXPgeGEiquDBWkMkf5QyUZ3x/7PoWGteGQqw76txXQ+FEFwLIYuO/bMMyGveXxFSGPK8h0ZGa5gl2D/EziBhXdMamRLKloGUOwuV
# DATA SN7M0ANTOppmiA5cvNg0Zfsag3DbuzoQ7kD4SqB6BW05HO5w+DZY/fzQxipnp7sBx8DQF2wWeMjtkK8yvfA4d3WKorSSs5iyqzEE
# DATA p+DrxN4qeB0kPhfKTrhXFUREnxuJIEq2jEVmRg6DbOJcvbJ6cv5S7tigwO/DKPQsgrzz0Okn76KfPOMYKp6QaOrmOyWcLFMIfNqi
# DATA nKzDilbwDyq2z7+Ccl4bl5SR/GizhKSuVxGRvF+I3COkTSYDUdo0QjOVBFPT6IhqzMRnOQ4rklj0nxHmzop9liwy4xvpttkipgmz
# DATA rEDwXLnmvRGm6SlIWZNZMTyehqzZyKh1kZ6qKDGTsmIPZCoZQ8w8mek4uZo82J00X/3RXSRfXTJ7IMXLbym+qV/NokgXeLMvd8wQ
# DATA GqdmJvJUWqG5KV+ymd/a3My6U6hmNkH/fElG9lrwiKEb+l0MsQA5oWiypoTY9SpHZknWCxeAMEXz0osknk2Sk8mpUEKnzGyMwRW+
# DATA yCz1UJvzBj4MkGMzKj5VE24v2q01YmGUuWQ7frhFzDgfr3SPFekRRZGcRtBiJZczGyoycG5JrQSW99NhHNIscMoAdRQtTsmfLlHH
# DATA sQpehbonK7kxM5nnRRfyrrk+WmaWcMj5PsKMlGNuHAHDAmEsgmtP3Te3FfTW2vXKY/CDncdgMtgF3SLqupE3Y+3t7OHpyvirtW2k
# DATA WYFqhGiaQcY4msbZnLmvvXd5xAw5SjAJ0yPQSoOZcZZpnfqTJJXxVfqKDK6jEBLJCAtcS79cX6rnf1j97s7DqvJdhK9Ar4+ihspR
# DATA DUOtYG26pKx7Y7hMNFgUHIpoC5+OAzkOmlLpW8dHM4R6ZCKqESYCK0wNDtCZzlPmq6dRV5qZ83EdfW+Hgr0QQ+ublxpaNa07gMkw
# DATA DU/QQXh3wiQeWQvVKrim71DoIQqxLZQqB7T3gndsPIMZDTeWhjyD5aLmccjPrGWr7QGDNJyjzvlIqN5PoSNkT9euW0t4pRa9XQHv
# DATA p4rQfv1jirkE5iAibx8PsqIE5hfnn519fvaHsy/Pf0Gffwo9S8hW/oH+/BQ6luef6YvrZDG/Ovs9/f+Ls9+d/x3LXZ7/DYti/kEk
# DATA MTnp39CVX7B+5u9YOdM7//n530JA8/znrI5JaZ/9/vzvKYmf099f0TspBdz0U/rht/Qz3fMv9JIvz/54/ksnk/lCBEqxLQ3DlRoW
# DATA leVx0tmBxKLYhfVpelDh70fY7I4o6gCSdUqo5TjkyFVopggm5hp6iMINxjXvrUfzCeALDaZoLORaAZqcHXirfuYbE/Jf0hORP6eg
# DATA acdQ9Zhx2wqaK41ycxqabJTmLmwt5DV1FQFcUdwk044Tc/sD/uqBtGs5AUnYdQpoxplkBdFD2dkY4cxvCP2g02jh1DN3absbUM7k
# DATA VVJeLY+nmOoiNWMAanhaRHxEbQA75mP93ntRmC3V8i3V2BKiUKyugJajsdLEnjPWGfIW8SRSIeuU4+UEkIbLyaqc5m4muRnplPva
# DATA s1LU3K0cTlLT4YKbwAVaa/MqcOClWE69NShw/UhgJyBwKRxwezBA7LJUC7bc5vPWp25Ch7NUfC40wtSsXWgyUxbf1AzFeeUcI4gx
# DATA UXqc9kEari1eejbMf7kAn34bKkNiOVq+MnsYLQaIe+8qx5l7fAsxUOay3P1PBScMsS8PrFFgqKH8epIin6wp4AFe+Ka8JcOqiuOj
# DATA n2cZ7yPzeA+XYBEdVCSvhOJKPEqpdfJGCQ5bhWYZzUlvOulNJ715I9KbO/manaZAlwHNtzkFuMoM4LomAE5600lvOulNJ73ppDed
# DATA 9KaT3nTSm05600lvOulNJ73ppDed9KaT3nTSm05600lvOulNJ73ppDed9KaT3nTSm05600lvOulNJ7353EhvNlrNYTu4qvRme9QZ
# DATA dV8g6c3S4vNO4puUekxu0RsIzViP63JwKuqGvbxig6bwUPEvQbuoX9gbjqLuai1DEzBojP2g9Wm167V8L/A9v97jP41Wtdv0CB9X
# DATA e41qq9rpVf2g7QW9aifw/A59aRQbo93ttnqRvKOY56AZ5Hmm9+V5bgd5lkVZ1DKMVqMdrUpZdnqe3+qMu91J1a9T9jqf9iiz7UY1
# DATA oB/a3arvd6udaqtV9Zu9krX40SDyS5qH/XY4CoN1mofNdUVpSu4HKscdS4SxaRWlaOPD7mDQX6PI6He9RtD9tNuuNqkkjZ5XpzJ1
# DATA PT+of1qltmg0qYS+V5JWDKNOs702b61uJ88bJWxVc8+yjHpRLdJvDprtKyg1ctfTSo3Siy2lRsrLoLeLUmPhCpQag6gbDS2lxrA9
# DATA 7AxzpcbOMBiGllKj3xp0Gzeu1Ii97dVtkIYcrhXjEmxsHtJIxhYlRClHfmlG3Ox+08O/BDU8hht5EtrfWkuM8ivDyR2j/oGVv7Vz
# DATA CU4RhMJ2zL+Ou3kOoqHpoQXAC6FQ1e6XE1aU8FcuClmqkxbVCf3bkH8Lq1XNlpGN7LS+uVbhUcAilVnmfPlyqbWAtV7CcaNU44XG
# DATA oPHkeiuQSgns5ts5nVLT8Cy2NBlyOpBOB9LpQDodSKcD6XQgnQ6k04F0OpBOB9LpQDodSKcDOQrRue/6VdFTlE3HEH8kNKMlHx/o
# DATA 8+4nkYpnstzjnpKLxAU8IUnBVN/GRr89nyUZB1PRfiwkouaqVipy5eJkhEQW5MnqOL0ctffmcTSI9GlEnJFD/LCP9ijqQOYnb9zp
# DATA cHc6fOfT4eUjWu6guDsovp13+7k5QP4gfiRdqEL+aXaKJf9YDlnawjfmyKNFmoouM5FDnXj24eqpZxwF5ZFXnZ0eIRU5mZmFk+iS
# DATA 9NmG1VJCj9zF6eZkitCofc7bMWfvwpzNO0rYFPFh830YL3HbD+jvFs5scooLkT/8QD6+CHzZpg4uSRL5+maSSFWbQhD5Ok5xjnCs
# DATA G04p54PEZhmPkDuZCs6D43Q+dFlpynMKAs9JPJITzMmCVSAydk0IQSEZbxSRHU0AiGjCksjBYy6JVkR5Gu7Mq1bJGztWyVuaE5R8
# DATA sq6Q18MJeAWYq5ezS52JL5gz17KEw7Si3gjRZXoaNcULJDyvg+YcuWb8oS5I6C+Wk/lIbHYdFaP7wSXr5Qeb60V6lLKU5ZCRSW4j
# DATA szClOak3ozmth3GGhUFB3YoFCdAM5OI/QDRsUtFMFMpASJCxjgh9nmO8Pz7V4OYZ2sh/3dFGPkiWzGHx4+VRXh+abXqu2aeT6Qib
# DATA RiDTQIPAHNMrdAhWM1IyRkOCGuTMBlRxk3GyxIm3mvcRJgTMrcBMCYLrjibhTwxRx1Oyz+ZD4SXr54Mt3LN6UJUaovm1N9eXpIY+
# DATA SJNj2ACVmWY3R5GRjuVNcmQ04XIAFo77M285Q3H1CAOCYBZEhSzTBMz7oIrmxeVn2G8+3LHfsFEr5hZLspYZGabJEuzjSzBVTAQ8
# DATA pHxGFvF+qGINh3pkAdNyLEMpwzKbiDcUc6Hxulwft0tl+7IwNOQw203C3SR850m4m3F/zWfcGyfTzzVlG+9jMTtaRJWVd7Xce406
# DATA dLmF9f5LFNdsq+vKVkprc6hcCCf8rUx/trIvUgxmkGDnkLzsdDbQOVEnje99b2VbpZ7kr7LLWY/xFy5Nwb9PCspeEJ9grRdmHBuS
# DATA edIEXscX8of46DS7m+eUt+5FonPakdjWM1uqxHwLwMFsoNoC1P7zH/9Bwwh+5TgQKjtBkN4imkx46qKEJoTR6zvAn5l3JCgrXLBa
# DATA xBAsbDRjGS+nfd1coZeOTxfjqUKzDFh5bnAUy8+C/JiMDNNmkJpZnF8e73kESZeiRq5QbaVRTjhn2AD1CrTIDOXSFSdhusKpW2xQ
# DATA FjUywJEVq15CWi0rGYfaHGrbGbWt2JtbO3FrJ1dAbBvB4U2S77JA00jx6DOZO+qaF+ILHLzPnhB+GxDAOT/PXmtZWToRrMjYcli4
# DATA VljTkKV+uvw2jb989puveHuD6UVC9/pRM5yZC2aFQQ6IlCXj/aLQvS0ZX6/5m9df1IYCO7NyaZfcmodNdvMrJr+968yu2nhBv7+n
# DATA +X8XyaJgEnvfvCjbJhGT7fzKBdVct/Ld2JptBV/NgpnsSuVVLjH5iLd4mK6QWRJRsLB7r8mZYJVntT3ZDqrll2T8iUWqak6+W4HY
# DATA O5LEU4o/CbZiKa18CLBZqb+fmf0l6HwG3L4nwVTD1MySwyfjeBLl40QMttoF9uqkTHlrVjqoN0c5eTPTA6sVTkBc2bgiW98I6pZM
# DATA QO+08oZKqs+MBpo7GEOqNfZQqZZTuh/bg/N0mE96EM7AHTynAsQ4pximc17o5cgxpMgRrjwZRwLg84ELJQPRNI9rvLBFoKPmKTE7
# DATA lNAQTWfLOQ09ij+4SC59h+v9ZUHPlggXz9F5DmHrcP0ja3B9cf4z0buCctZXZ/+ipLkgzgUtrs9XFbj+mW77EgJdIq119q9WOvSJ
# DATA BbZ+T/doka0/nv/y7N+MStfZ53Tjl/yu35z/d1bowkkH7+zXZ1+c/SsZTThxglsvBP5ncG9t3YBUYJpA3nWKcYLtzeAYVmrNQE9O
# DATA QxKz99HIOBPW7xPmDZelC027XVG6oUfo7OOwj3FKZuvChs02A7LzfoQZwjaxrY/pLpMhJ7VVgP75yHDbalulVrk5rS1R+zb6T7wl
# DATA 23qrdeePM2pufWPRwK5TYisUYSstrqAWCKUwTl7rgua6dmmtD0ICnfiZct2qV+r1OnsNqgAaomreB+RADOphBQuedI3DOdaC9c7/
# DATA Rdg/RCZFjjozIhRorugROQKcLShraF1obpthSrHzPCvxrAsL4HSznHu/bveuNbMu79VfjmDeLXr063boO/nznd35rXhzscZC0e0Y
# DATA 3fPUh25CI6tQcJb4yZRmu11MmnSHmVo0G2LRrA9kHmIncYUKGkPShzpNTEWYxNCSmg31a0dhPEG8chBCq4i1hYrFgrcNTUVPycHp
# DATA BeZ4ls1RJIRIqYfsqpaVp8ycAZm8j/LPKk28FX1MNofwCl3kM+V82pzjGzOs8PEcdskKUfNQArDJkCWzBBZk5qw4lejBKYG3R4iU
# DATA xcNQnWSPBBhGGfYhxtkY65ghohoD0V1BueIRNiAOxtE09HjnO6twzdkXOSktJ6XlpLRuUErrQh+001RnR/h8e7OAq0wCrmEO4KSz
# DATA nHSWk85y0llOOstJZznpLCed5aSznHSWk85y0llOOstJZznpLCed5aSznHSWk85y0llOOstJZznpLCed5aSznHSWk85y0lnPjXRW
# DATA 0GzWW1eWzmqOOqPOCySdVVh13kk4iyuW89LjihNpprpfoKNo+91ihTd6vc01Xm/0mqtCTr2AJalUUpa4VKfe7fX668SlGpLIIE6Z
# DATA gkq9rG1pSzU4n3xgrltUkxr2Gp32uudbrZ2e7/V77f6657vNXZ7vRv1O6JcrYRo0G14QtKtk2K0em3cwbfitqh/4Hl+ryrWq7zeq
# DATA frNT7XQ8v+vbSfOG0ZI8V3fYHfbW1SDLhZUsv9Pzmg2fDB6v9urjXr2UnKm7leR6V5DA4i6kJbCkN1oSWI12u98JriKBVY96UWhJ
# DATA YAWUUCeXwAqG9WEzl8AKum2/3bt5CSyaCVXp950m7UFAvrIYtyp4GvF4OkWPD8gZ3SeN4RT41AXWCaQ6tLIuEW85eVwKmVg+YOXu
# DATA sAT7DRTvKiieP6C9dnkeuG7Op6OEXY4Syuog4oRrFtvaxUIUFwJkjujZEx8F5PInjBtcs2JXluFaG/HRhlqMMGwS7TLBY5UdxI2t
# DATA 6Rd/v6Ceii9qozgcVyxsPdn8vPHTF7xmwxRus6yXMfCd5Li2Ge/maX3JmNfZ5HJy4eSSs+B0vpzOl9P5cjpfTufL6Xw5nS+n8+V0
# DATA vpzOl9P5cjpfL5nOF2xBnZCPhoe26tcCS6ZcESjdXbH1ZJkOIhgIW9VhPGKQqTrmvVYdgGcxhljBW2maII9vKuSF7kWQh8bo9EjG
# DATA ZPPauyUwbc0JGMJWMLmoiPoXtjVyO+yL5phJhL7TUPHJK4xrBJ57b+dH/wlHn2ZrxoL9wyeM0R/nucFWy1E8o+pQqmZMI6p4H46t
# DATA 5N/A4EPdFSHVCs4xTkM5Q8Wtjrf2sUeZ5pf8Iit/ilCXhhqchHo/MfjUO8GZRYU+6TfOIJk11z5O7VT1j/TLt7fhDm5Dap+8XHfz
# DATA ku0/LmRGyKhMHjRJo3oTTgMiH4L6D58YMP/JKybxGvJGbzUXXqWxCipsdI16e34M8o7cqGuDzx6Vy6uKa4xta3/hcq5rvN2Sockc
# DATA Xk8JMV6WOtsTDD1YpBOa8v31X8tXbAakr/t/8RfynR6lOv3klbdY4uGV/ccbkLcC3TQUZosHjNj3pFEdxb1jU7gSm4JjUfh6syhc
# DATA lt3+mbIrmACslEjI+iwm90UIc7v3vqbh5pLyQdYlqC3jzQV5U5/dz5kHJJd4aNuDD7jf8jYvLAptfKpQHQIWrL6XP3UHOdU8hHw0
# DATA diPBvVFiUlQI1Ku3k9s/d2QTL8Dhav7vNSsnFEkxrls3ocw1slY14bIsWR+nsYJu8Yy1Ggm7AcwYlizDA8LMZRkQ8AmIzKZL4XA4
# DATA 5Th1xRDoizEq42FDgZfMhNHe4vQAx0HIiD4ZLVhcKY04jM4KXEpwi4G+xwuDzDc+ix5xjFcxa1yoY/T1OCdvUnDgzoG7ncBdiSnH
# DATA cWY5zqxLoLqN0PGmuLTeEcImMmw1l1dBBDbzXNnnthkbb4PkXkUWdOXqor+md2JoxnF9G1jTJVKGyxwsKxCsU0VOJhzRZgEErBWz
# DATA d/sLhJgOMabJpwN1QSFq+VaRPxwWV7f90K8ElcaPyCnqHG2glFdBNXrXO/yJTbYoQWxuMWNr/tCKAnDAkg0nicdbSbYIDzcFeEP3
# DATA sHTnilDwRjJ5E8PKTefF5ZHHlEfopRRGWkdxtjQEZ3PpNRVFYfZfw+PwgQyxis0MCis6DIpuouqB+d5OZkUuNGHNCiHSYofkFD8W
# DATA OUyQnolE0uRUBUJNdwfDlRBw0dMnON3FrpM5p6zwX80zzQWPSBh5OVgslQrTJJ7iIm80AmEVSOJY7QLcXZnOSskQ8qmIDZPzqYW0
# DATA VjF0irmlXuE3oUM15zOWczHt/NcDoeZuxkFUB1F3gqg2FnEA1QHUrcDzWZO9vl/oJDM4ukU8zUWZHsgyKROgViwVQCmd95amQQTB
# DATA Io7vcHXR7+gqw4R9NXg5mS00PKJ8YcvZ7NTwQe7I4MrZNbkRJSiyAhA6CiCgzkr9PmJ+Swwea6J16sTxGqQqexRgYPxJqQMpJKN/
# DATA zMGVucLUE5CcjzgdlTvZc2OGpc1aRWbjA4v+yOcirrTuMEOi/dQKZMTOAXhHDIxyX7wNYaJH6ljy5rssHluRcTRft6QcZfERl/1N
# DATA /rQFuxa1wWUngQ1YlJr5JthYaGPsrpbOegUBdl0blxRgf/xkswK7VKwosGMSF2mNdBW0P9VK7B9hyyiVPF1mst2LLXDG3KmKSBdz
# DATA IChz6hXoGJswQmyg8PpLArqKMTUe1Lw3YyZYXTLRrjeNM549yl4XbFdiFVHeBCLXuLfyyrAoMUCCiF6XKn22p5a2L1nQJSv4P//u
# DATA 95truGCNUtFM6ZpGQvyLuGo8iBdG8p5/ydWXmPuWQLVwqSZzfep+QdaWMo8vDq8uYsHn90d8KJzmBtN+fLSE7qMK/Vb0cCdSUaL+
# DATA GBLYZwrfeMi/yYT9Omr0irY6zXaz1ffDqZgCqKzzqhNrwRQHDLayz1dYbcFTPYkWkMSS3U3maY9lPDB6sdDHKaRlRa1rBmZAdAhC
# DATA f5QdGj2pKdQGBdNBnr35/bdLGZ9onXHuqRSfLqNlpOvvXczgMGmjCXTOxHwSxhzM4QvquHkEAeg3pUPymoQYTpYbKieMqh/haAHX
# DATA J1XgDCEkTmghT0GmN4KKIrlKNNq1mJ4Z2i9Zke9ssT3lJKQOyyuU3iINj8lvnlAZdGV+qI4SjBVBdihmmRKGiYaZAgU0ys0WLByH
# DATA tIBLZH5CHXlmRgY1qk5p1Mh4LhmD4tFaVs3F5RaxonOPaP6rWbiB/Z5pvX60a71+xAp81nIVzjfmvVsth6XREfaDywERKkimXAa8
# DATA Tc5ebyjPM45V5MgwGo24hu1xIOxnTF5NMzQO78g9ypwxmgrqizHY/lh2s5YqtAgSZM+iDRLMFakewrV6d6Ge2HGwRe36o4FoME7A
# DATA nxUiXkotqRvipVh4s2X0qCUiW0Hvn86+Ov+bsy/O/u3sj+e/gu7d+U8hiUf//ers1+e/FGm835x9fv7Z2Zf4e/bHsy/Pf7WqqGen
# DATA w1p5P2U1Pjz71fkv8NTZ7+gi6+2J9B79/YNHt3xx/nf03J/OfwY5PeSgn0YnVSO997vzn9PfX+FnVtz7g5PWexGiNWJptt68TDkf
# DATA xuilM9kWDMWG75vYjDDfA44RYhiC6YeRgqxv4PeHejtJGg3iucJc2RLjEff2acJk/VuV9N6QfFkdyInp2VEa1M5t6+ittsnNSemJ
# DATA 6eQriR+KKQnlSflmjETWmmN0ciNq2byjeq4OXVBVyIQRb5tGs6XT09uhza5dUk9gPY/lPPQgyixxsz4BCD26CZ7nYeyjfFgic01O
# DATA lKiPVjhnnjWR/uVDB2i0eDrFGR2ICVFjGzHiS9nfFhngcqd6VhJ7FxfCaew5P/+Ufl5L6l3Jvb8kCzC34tpvwLPv5Ngv49dvx62L
# DATA SZZrwJLWe5Zd5yaU9MpF1YsiElINmW6y5BEz2yUi/ys+sSKiWLI4K2uswmRxHC2SOT8TZXygPSG4tBgnw2wXmbwPUYeyjFXOEVUv
# DATA IgS8cZeKP42xwSQhVIY9W+Loc3Ohd4bZMoUwWMgEo1TJHM+v6LB9GqH/cIlOuWWEB0eUABFYYaU6bQxZOBG5rwGC1VrPzKnhOTU8
# DATA p4Z3g2p4u3iPneYqu4LdW8XtV4Ht14HanSqeU8VzqnhOFc+p4jlVPKeK51TxnCqeU8VzqnhOFc+p4jlVPKeK51TxnCqeU8VzqnhO
# DATA Fc+p4jlVPKeK51TxnCqeU8VzqnhOFe+5UcVrtYN+o3NVVbzRqBcNXyBVvPLK807CeAXVt0bPUo1r1BtG9c3vdIq6caNBt6fqhjIY
# DATA k2c1STTyJJrNet42gajtyeGpoFdIr9MMBo3BSkMFLd8LgmAcdOrHfrP5abXt9fyq32h5vYD+1KtdfKn2gjUttyrN1wootVZ93Gx/
# DATA 2ul4Hb/aJDvwmxeozpnEVmTigs7aCuhayn2Uecs4G628AhqF936jOQjajfpKlhvtuue3/E+rVNYmWUu1409bTcr7p9Wgp69cuQB+
# DATA cAWhO+4VWuhOOpgldNdpNhrN5g5Cd8NRuyh0Fw57g2YudNdpt3rtlhG6G3YG9b4ldNfxG36zcwtCd+hS1e14w2P3Yt1a1of7TkSj
# DATA QBxWJOHSYt6KVFyDF8zy5bJi0gq3rASpdA2tBCJL8X47rXUR+Es5VY9jb3UGTuoZtQS2tugmrLqaSQPLixJyKm2Rrlu/VaCsaLcq
# DATA s7a2Zozj06tf9W1qcDtYwU1BESft5qTdnLSbk3Zz0m5O2s1JuzlpNyft5qTdnLSbk3Z7yaTdbDE3KTYf2LorQmpDnHJ7Zf9b8o2X
# DATA HFmWS0meJYtwIvejR736XrgY13gmuccX91+lGsBxVHqPCqLNwTGznPPte4V33JFv9GPGo8gieRvb8fZ8O5WP5TCZlUj5naVk+NmV
# DATA I2daQUymgOZIhztE7Q5RrztEXTrm445Tu+PUlz1OvYX49qaOWUsvYBwMvnZZZTXHrJ8hkcdtqC4M1fFsZRn46u0d7StKW93tZhzA
# DATA yAng1VP52KS+55oFRS2GacwEdC0l28Cxf1l0whYLXouq+ZuJb8WfgorZuDU0Aw5VS/1fkF39vMmvuWAy7LfXZbhrZTjYPb/sVKHS
# DATA xvngbNKVCzKpHsp5e9X3gg7ESg59K4ddO4PF7G3Ue3hD9ajIkAa9uHIPbzDKYzfGAl6YnOgDye+MwLKJMYSP4Wfs6ND3MoIl8wrH
# DATA NKmXThD1n5x6YNKEkcXQyxNQJNF6UecSq+Nz49QNVYr/P3tv2+TGceV7+rU+Rc1MONhtAiAKQOGBVFOXovU0I8m8JG3tXUurKACF
# DATA RokACkIB3WzLipCtO3dmYhzriN2J2Igbd3diYzdi3+wLjT26lmVL82K/QPdXmE+y539OZlYWnhroJzbJlE0SKFRl5XOePJn5/3Up
# DATA CAoQZk5fB9hJYPSokPRxcOZPcE2O0inW3XlKxRJMQ7aILREAnAZnBUZeRu3iJJknazd3bDEAmGzo/dJkGOmO6F2avRxghtRnAAa3
# DATA 7w52B6sEIdpZX3M6oOHFOVjsILHOkl1vyTq79QW3W7eFwj5zeSBeMLcWgheNvkFOEpCpPymLbiv+QZuPkcIUWctQfeaqQs+JAsdl
# DATA YFMXFJAumpy6RE1qOTx1MyXEufqHrLZpCiwi/foEaVXDOqu2ZwrSvKdHT4RmqcCpND+VbbEI86zuUU7SJfSwUWI2VPYZKhh9SCNl
# DATA KCEwqUl5A0Whk9/kG4xRMi/BzXF+yGKvEuWIsljH+B0zUYt5DkhRFT2jaTwpsDI7x0arsucsNK14b+MD2CBFUGQF4AjGmmg/wMLc
# DATA +lg/AnRFxZq3KUVdHfE3tMRVl2a3iA0lgXOvwFO+gneEzbKi6oQeY5rsR1CxKnmWUZ2wsujQY1CBor6siq5+4WKMXyIBG7tPcpam
# DATA szSXWZq5ccp5TJ3H9DQD9dkLU0oMUqWsOEmSIavUcYPI5CkHA2kqS0USS6qeF8RZUZDBCLpzaEZYn2YqGHtWPFm9U+2KlxG3o4C9
# DATA yVaCUneUNqmWGzlM9Hxjxm7CBRwOsIFBBLIdFGwTKJhYXLZptepO4+dmuov+svp+rdLJuao+r75by3jmzY/rjxHL8m9Ljot/26+v
# DATA RrnowhCUy09GEXUmY3YtFnFkUVuGWN/wA2/fXsmo1Mp0QbkRP4gUgYymINgqNzgqkN2Ovb9tqhc9fJ1ivETI2EOSYs1DTnWk3EPA
# DATA 2DoM075oqWoLnS4NBulFcHCuJP8eHyacf10ap8b53KuW87lXa1q594gXapBs7mtVJkGxFEDnKctRijSm3CV+4UEEfBE263rqEK4I
# DATA lV5AbuXa4PYZFqzOMKtBS569RX0qxe7NCU9lxzKByfKtMlfrqo3AyrcpTCleJmPDKR7NphhyIFo6yE+seMRgWA/VPJpdKQqemYQd
# DATA YEfj4BrkXX2LvLuPKjARWYlsfTCXfXPVrlopz2VfgafSbKLuS1GkNE8VpVQQ+6Q1Yj96dxIeYiuvXhpgvdlsaeA8eWb34Vtm2Xur
# DATA 8ysbDRTCL3kSautaZ9KbzKkQbgTQfUIvPCCbw5jpZOE+oYY3UGinLqsOD5Muk/y8PtaBvYciFMxMK1wxyydmVSalgZ5ynTV50aIv
# DATA ItvswWzrmlZZnXHZwCgZZxwDeQNN5+EjXFVel5HnN6mGdXVehV61znuGqKJiWyC7EGi6pBwxYrsxRp7rWuLtz2LF92JurPLesNnI
# DATA W86vK8LrRXFIZBivXjyFxKzN8fq/j785+fXxd8dfg7H1jXf8r8e/O/7m+L8ff83ora8XgV3/O/30L8ffg7F18ve4xRMk1/G/Hf+J
# DATA fvr25Fcn/1hAOBQmhfUd/fZH7+Tv8FOR7viGfv81v+mb4+/ozV+ffMF4MCC7FAHs1/T1jxQg/eSYXc+DSyWD+qHLHNo8IOlD0hg+
# DATA UGqSGhc4mXWmrH4vHQplWDQV+OIBpn/xUFyQ0m7hQu3h9Dk4AFAo4afAYeSNqLzds6M08pNwsBbj9QZWxrvhkYmp43jZvhbVQVw1
# DATA yGtJqVweyUvVwmzJ6JGqloOY4jk5mr9faqO++Z1cJb1ImBdchiomooUvO/MjHS8H9Nqs6C6c6fUoykAHGQtiAkiq7rIMlYNLzkvR
# DATA 22AvkMgIM1TBnCKG5+cIX0ve23FXz46pd5PptTinVEoXyF6nV8bV9sxiK3tWaK/TU+HQXs4cuHhzQNO+zmYFvBSrLVdlAVyGAbDR
# DATA +L/l8H81o79UzIVcsKBf16xRXQYHbCH5gJpibShlzvv6lBW4BkL1ipMwn853pmprBG+BYJGQOJyYN+mgOOWy4ITiVK6Djchgj9nX
# DATA C38QNuCkcL1Fk3BQUJYcDWhxd4bii7pcjDDWJlRDeA25m2GeOMLaFDA7RmAeUKDi8oBzito4XDPxqEhZzCB2j6yLaTyKtKOKl88Q
# DATA OpahYbYUxGahF4sdYkBQjhLmKGGOEnZ5lLANh5yN5kCbms5XOw04yyzgIiYBjhTmSGGOFOZIYY4U5khhjhTmSGGOFOZIYY4U5khh
# DATA jhTmSGGOFOZIYY4U5khhjhTmSGGOFOZIYY4U5khhjhTmSGGOFOZIYdeGFFZrV7v885lIYY1e0Gs/R6SwhaXnjVBhdr74gVf1m/2g
# DATA 3pqjTdWpd2xGy2hT1abkEJeRlEGNFSmFlOX7OaWe+bKr+Hbh1XP5b96ZCz1o+ZcYequeBV5r5QKXVGWB+9W6DQHLBd7qNdvt3nzg
# DATA 9aB14aHnQG81YbEJpMyvZ6C3oJkLIArCsFldaBb0uOf7zYNaMKg0Pb9xCoFsdZ1onAFAxo1NA8ik3eYAZEHYqm8AIMtdAYAs6HZ6
# DATA 5QxAVu8EUbNsAGSdXqfSjSwAWVDrtFqXDiDTDXQtfKrkB5pClrvfjI56gSDYhDaWD0LzxrJ+XOfUgiPTerSNRZklz2y6LFCqKwuk
# DATA YjseKqUla8I+G0S5N+c8CmIZ4Dmevxhvkh+QnQCTaolHsmI8kpIp88ssSxb6goUXVO7ouRb13n5ml8xFv8n23DIuWqvVytPQsMq8
# DATA mlKWK7fCXFmssXbyN875Hoz70GHIHIbMYcgchsxhyByGzGHIHIbMYcgchsxhyByG7CXDkKEuUCjdQVSIeJmou1cusNOdP43J7I7S
# DATA vZ9/VIBD9SDaYwu2gI72AX7aQ5W8Yyo0ny6DdTTZ2f0s7u3IQ7uf6aCphcIECUedqDQiC3W3qF51xw7+Dqs664MbOxK93TvoCj68
# DATA 8Tg7xtYVnNjn1hwH+wj1+6UUcexjzXuRfnqKkspKHjQxnuyo3gr6xJJ+SsCoe3NvrHbvpz+CYXeH0ofAX6Xfdj/jp/fGd/hMBsWJ
# DATA fvwLvkbxWJqaXIJN1t8xGX5Hah0m9NzosxpGef6m0nemvFdIOH3yxyg/e49xSCp//nJC0WeCB+VHnEj2iS1/5/PVr2PSWyeKBzs7
# DATA lNQi0rx7i01bQN5UllBMKMmmXlBD4tSX2I27+1lWYazLEnf7Pso4m4uX1SAVS+Sq5JAaC3Y/yzIMRYfijCkb41cVOY8l3ZDO+OZN
# DATA fXNpPCPT5DMV89tyJ07Z0X0FjghNrD/Aqbt//+Kf1JlGYPPim/4udTEUiYXgi/7umrBxPNIO+yGOS/Lyx2Lon2d14XNVR3gyqdvk
# DATA YlVWD9zJ1f47Us/2MIPVVc+6oVAJyvkWNZmNREpYCH1cHbiV0YXX1hm4WZtXT01whvS0p7h87e7CqvlZDsz1M+uaxEOorGbtQSUK
# DATA UdFJMnPAJdHiMyjxgOZDpk/VNdA8JmPFbi7SFOxhPKLp4rJAsZJGD0VzmeSYMU5n4ow6E05f4sXXl9iWJHMddCd4ZSXnr1+Pk3kP
# DATA h+BB5ID4qj44He7jVdNkmExoZraWKXMdRSuenyPcl0GaWdTYuGjUzDIRkzOyZrzcEpFUaV5hu+uXtTSwYDaNnBi9TN0CAU+pJ5nI
# DATA hy30/oSssoK4nkTLHpE3lres5iVjzCIB1xPWQ382mbLUV6zeO6aRfyT6CYmS+jAi9muEPk5THn2BjujnGo4zoZwJtaEJNde/OtEu
# DATA J9plDb8rja/rIOb1+iwGUysvW2WkvN4SXSi7KWHkGUcJGtphP8mNUIIQ0ANYybsHERsUHWvqhDIXVvCx6Ak1x3AQ96B4A9FtOB9E
# DATA QmoURV2NGduWn2IiqoAPSk4b0uqFJUpaDp6yCTxlmEjRsd69+rwOiDJhN5pI4Mvn1Xdjt49ws+/zp9V3anNH8YX48/OATrFzb0uV
# DATA /CYMx9U6+VlZ5FgW7NXT4vg8K8pGNoxfk2S2388awycMe2cJD41Lmo3IeGQtqmzDNNrzQRKztlWHzUNPn6CH1Thjsbkxy/fC2KQ4
# DATA 7EfTi6AMnCP/gu3y78dR+sRjZ7uFFoA2roI7mfSyZJy4wlPmGdqmw2E4eEJ5peUDOTzcNhsA082oRi8acRmweBtOQXjd2USL69Ig
# DATA dTFMi6wZbgtnqKzPt6xVS769TmO87Ptjps4sNrVP2VZU56JopZAhVo9GYFlIXrI0nSwmpIreFaXTkvc3DMSIOv1R/OksMgqKVElp
# DATA QgdWwrSPaUc/5JqIfJ2qinsBuZl1U9vm5Sl1UPd6kpMfUN1hFUQt1WwwpCaTKI1chdhCVahRg4QnC7fzBFKQc6asyr2QZRcV8m8Q
# DATA qUkmZ7vSkDOi3r38MPysWnB9uxb8ejhgO0JNFSKbRQPjgDMknY0xAaMEhpP2kZobdERnUXY6lzxeqUHushz5RLHdKNd6UQQRRUy1
# DATA yKKI0nHUiZkIK+qXkyPWMzST8FF0eBE5aI9921bA8voszIZSBVtB5ZqYi5qCS9OuIXdt6OwVqcdMwzohqDyUUYdkYMNUxw4Kr08W
# DATA IeoXsoxVQFn4kCo1dCAPsFVM7bG5tlCVF8i1kQXh/BrOr7GhXyNf05xbw7k1zrgmtNIFcmka5arK5uivMMWpmhvvxjNnZazzbjCT
# DATA cSXHnjd68zIHdn+rk4v6mpn08q4Ge+Q0V/Ssl3MpOx+JnSH0Len1xDQIu2IX5BwSvKuFfmYbyfQ6O2p7yq7yi+gWPuIN/XiFREo9
# DATA bXpG/d3M86tyfBPDwISMezJe+MwdLg7Dp3JHWc7JRWM+mrfad8KbZDglVpluHFX1tImq/m6iWjk1qn5z46jKth9Elj+dFjd9exY7
# DATA c8XEr7Yser4Vvcqa2KlVQePPknMBPP0Db+8W71MckoktN7L5MRnefVWkFbIsxLEQuw5ml3J1bkyD+1SO496SILKKbHwzVvswl1Y4
# DATA cMQkoslg1zK1cwr//4ls046eoNLEvIdR0oB0ZMpwGNLwDtjOmB4lAw0zMEUFymaxGkip6IRqsiWUVLP310JaYkhOBkWGWfKOLXpL
# DATA FzzMRGii8KIUvG78i1/EGFLYvTKapRDkT4/I9k2GaeZFtWPWjwbjUxaO50o1Wzy2/arZMrDkv+zZoscf4ENW4mcKTLZySaOMplb1
# DATA ERuWS+zlsMot1uFsQjYxmXQ27fC/Mbzwa9AG8wzCk9/g70Xa4X89/op5hH86/v74997Jfz758vi7429P/gs9+T19UtxCZhyCWCiB
# DATA c8geAxG/Akbx5Au64Xcn/0APfYvbvj/+VwpHP/n74++BS/yGMYgUpGMePg8zDFO9sokFV3gQT5Cj9ExB+Su5w9FIDBZOMnRniTBZ
# DATA RA+oFIVGAMPKEDyoJ9VGzziOOjQbXwc3fKi3MdAAwGg1hza0JhO6wK4abrhQKpeHNlR1RN8GzoYm7vAvC/dj+4rV4T5KempPy4Wj
# DATA DTkCObBhnHJld1jDzYrtwrGGbzwdD9DLhNoZMky6s0EI8noyZc2ekvcB+n7uu7J9Xrz4hY3x9KzZ/0RxmA25p0xlGxRcKMk01GtZ
# DATA 4UjQMQtAw9Or4GqrZb5lPSuc4elpcDhDN9KfY6TX3MKzDPAvh6fwygb3ix/bNxratxzZr2Zgl2o5lwcWs/BZtZzLgBPOpRIrACAB
# DATA Kc5f3LESq885zicoFJemgsqBtqY3UacoHt58LduKtUQ3rKQRe0Xn821DIqHxsmaxS6dJh1cceTzWqDjmx3Et6dJce5Sa6EezSeKF
# DATA Q8a/8ZAfkdkQd2IsjedsgpwFED3FwWIE3o3gjVI7qtVaIVkPVJzvRWGKCLFt15nCFSNGInt1hFIna+uqqNuzI6lfjlboaIWOVnhZ
# DATA tMINh5qNpjabWsZXaeOfxcS/CAvfsQodq9CxCh2r0LEKHavQsQodq9CxCh2r0LEKHavQsQodq9CxCh2r0LEKHavQsQodq9CxCh2r
# DATA 0LEKHavQsQodq9CxCh2r8NqwCgO/Vgs6Z2QVRt2eHzWeI1bh3MLz1qTCwPeqfvmg2Gp96jeK1YbXCOjvfjWofFpreRWvXvGqjYNW
# DATA K5dLHb9d7fTmMXYUVn0pxq62QDaUk34C8GvlAX5B1Z8j+NWaWVnLsbWM4Bc1o7CzCE60+IDNIBd8pdrKB9+qrgzdJDMXeq0crAk9
# DATA OFPodok0fa9WaxzUWkPqWou11kGttXFO+4swwobvBX6jXw+CuVA6Qafd7ixFUW6PHZR2o7GD0gQt7GC9GzQb3VOxg2Gv3avnsINd
# DATA +rtbsbCD3XrQCAx2sN3p1No1CztYCWrN6qVjB802NQj/7280X1/D7RP71luwi7Q5Pvc2M1CqqddbEXU3cViQ+C0FGAZqJa6yQOvD
# DATA wuLCC+bc7rbRqAskP+8mc8/zYQd4dfljh8nW6cY5FGjTCZkiRm4+qLvhvKFiYQPzkbU3F+gRXS17lZd5e2UxJZ+0Cnyf/Jf6Y8+4
# DATA 1xMH57K1MJ8na8yWtUlme8IBBx1w0AEHHXDQAQcdcNABBx1w0AEHHXDQAQcdcPAlAw7afDdJtngxhJTGR8UR/d0fNcs3K+UCzSzV
# DATA T4dchLsyZdOYrzfkkAwfdEMju8m/gkvXGSLgyPv//jevVca3bhSNSx/SfyPQ1ijcu3vl1z688QFrqfM5Ol6oQSD0owRR4ikPRVjC
# DATA ModvEBevfYR7mY4XtlOEuGuewid+1zv2UTZJnRelU/iRo9vev//6/0VkFtK+U62Ub8pVFvdE14AgNcrMIcTc2e7Tzna7M90v+pnu
# DATA bUlh1+Gs95yLbT0m7F00DfNEyXsP1d7WdlkKB3ump8Ofn6ORl0EBmz/MftEMsEVJgLMSwPL+Wn1W/12mdklFkNf0IqNr82O4HkOv
# DATA m9AP6SGf0X4AJySqFksB9cN4UvIexVN2P2nBd6mAIlw+G8vxZFW4ueP7YSZlNIZoY9Ljs8iZaM6cws1COT+JYCqHRm4HNtHVK908
# DATA o1OwVgtyxpAzhuaNoYUe1YneONGb08yo6yGG80DqKxMtuonBX3yStI0izkOj3UDNMN4fKfKX0lBT+MgJDQsdiFv0cLMoSaQh8Ktw
# DATA j2o8Dm/IZ/kO0aGBG3Jga7cs0UzZGPz1GKoz8I9lSjY2D4Z9F6La4XBfm+G+KCnQJ1FJn3KrWQ37YrejyELzx9X38vZc7lke86fn
# DATA Ad5l5cWW3JVHa/hJOleFuHIfrYJKV2wrAa48PkxErCmZQTAmhByLQFaGaClaIhE1PGQvlMgyiXlI49oBvMi/gDzLZJhXLxKVIrL9
# DATA kmy8CyEIQ7UjFI36HhvK+sypNBo1O1gu7LwoAG0W3sQmyRJockxLOWBswIIyZww9YAlCn49/deaSe7hxyT2UA+Zipeuiexe2CDrC
# DATA kNkAVBz7Sv07ZdJXNGZ1HMUSyqPDUHws6SNq31QEMkm9p/mM8BiqfVHcmw6iqQILTFRc0nEyPX+R5VJ2dWWW9SZbltlP1tHKVL8k
# DATA ZfYTCBAhH9sJRcgGRLE0kV5H0YJm+8LIotylThwXkx5ZI4an1YsORXNKD25TkYTHnbK4wyV9yPQ3Zq6YRsel356lR+cvrXyanoPi
# DATA en/j4no/BLidFzOor894VGlftPRNY6Bebx/+8CfRkVj77RAKWl4/GUrDwuRgxKGxRt3Io4KagBYGVA54VeyA78VPBR/H0ISsMOeF
# DATA 385faPmUXVmhZaPwlmX2eHWZ6fFc9YqiHIhrWXmJPwL78DEMUBNKhRU4EEcMyyN31DjB3jjvHpdvj/Fd1AlBhAzjnlieODbljWd8
# DATA eI7FE0ZAu1xAv5fF/fqXSGXTEnk/Usp1GD6m6idFuJTzQZEeYKQ5ibUhQn2Jx8e70AKORJBQwICq1XD/xjNrBACzm4eyONVGCkpX
# DATA 9O8uoM0sJuRMxXS1hLlzYUxeBj+bFYRztDlH27yjza5SzsfmfGxnXGxc6ZO7JMFpmZLLTA8jICo3bEzjYnuGUINLIs/lPFl67wns
# DATA fd5kjeWnJu+b4Zmw+v0U0FkWiumurEsZNe401Fl9Qw7bofaWGXAXzwvUrr2dzvBUwJ0EkAHu1HcLcLcUG+fLZQ2OK28MuZPdPHAX
# DATA 4oMwxoSCDJVizqs5B6J6IPMe6hAWfHaNMmO/sK3dO8RCJu8vapRXe/l8nx95HD1FT9S1nqJf1jxW48fepruP7Gdq5TVuwpWIOm2a
# DATA YjctWWrT5xdSZ7vuDvsUivcJWZ6j6KhkSz4rXWfpBOAQOkw8n1taOFGwOL1hbUzTJGW6Y9WZOguKE6ZXPHBT0MYdLw4N7lvEY6/c
# DATA /Vpdm1+stp15DLikAqtWylzvrBZOfdRMwy/VntxOvqZCb1rJsFMoWoW9QBb+U+n6RhTHgUwVWTV7PJsA9C4L20nK+qmWQPYGELkX
# DATA xHjOEHLUi0SdSdibWgi59/S14snfHn9/8quTXwMid/z7RXTcPy/Fv9GXr+mpL0++OPkVLnv0z9d08Xf891cAx9GVb4+/Ovk7g4T7
# DATA 5vhrpZAOha8xtFNpyHaYuGtv6rNlHnqmznh/HR6E3hvdWM5iiei92lfCs9/eJI5GXepA+NthMhl0jfUPz/dsLL5TuBLEdTY4Yrpu
# DATA Ape2UETZaZAtUKieB09FT6mhddci5F6HgAZrTXj8t/AkHEcumxGYTuGqOXLLi+byYHJ9ig6TCzI4NddXff00mNz9UCTBLwMox5uv
# DATA yHakf2lMENcVRnM0GAeU26zoLhwoJ3kWspkzQucm8yozndKGjZpMDaWDIstFVxRe4KPhDf0uW9v7s5AaxTSivu3HcfqkAOuHnr7/
# DATA 4KdeOo4UKQPH3yltShVmxjYQXIvTDWhzy+voahNnaRu8Lti55Ylx6DlnPVyS9aCxdGc2Gl4KF+LVGQyXZC9sZC5saS1cnbEglXRZ
# DATA ZhhD4Xo2tMug2FnZANAcFom70RgcKjJlzEBtcohn8yuypZMMhzN011jAewcziA47LFhSJKV86UT2iD+J2EEh3j9kWKo229NIT0XG
# DATA 13vxhE/RpunGhDuAtFLlm9UwMcqQA7IIJ+LnUL/2aK4c8wEH3hH0XvIJjWgeJ69DGZj0piXvoY63HFBQsLB5J/CC3SJnBTSCzGha
# DATA MMkM+QFdHEgH9ymT4454jzntI3HX8F7OaMQcHZyQR+sCiExVCcpVx7xzzDvHvLtE5t2Go9eZDnatM8uvfKZxER7Vs84zHADPAfAc
# DATA AM8B8BwAzwHwHADPAfAcAM8B8BwAzwHwHADPAfAcAM8B8BwAzwHwHADPAfAcAM8B8BwAzwHwHADPAfAcAM8B8K4NAK/iV7vVytkB
# DATA eNXnCoC3bAV6IwqexYurZDg6OY2W5XtjTqE0aOayqxa0GkE0R1arVKgAamvIatarW2d+dbPSrtSrZ391pX7mV1ebjXate/ZXV6tn
# DATA fnW90qrWGmd/da38zMq61nhmZR3UnllZ1/1nVta5dt1qXmWG59r1dq8+b4bn2vV2rz5vhufa9XavPnfjKj+zss6166st61y7vtqy
# DATA zrXrqy1ru11XgvpVZrjdrrd89Xkz3G7XW776vBlut+stX33uxlV+ZmVtt+srLmu7XV9xWdvt+orL2m7XVb92paZC68yvPm+G2+16
# DATA y1efN8Ptdr3lq8/duMrPrKztdn3FZW236ysua7tdX0lZ266HStmrNir9oF4+aARv09e806HRrge1ztLHarUGP1atLz5Wg6OjsY05
# DATA piYgFlzer+eC9JvVamUxJkE58CpB0K+Uh9XAK/cr5bncaAdR0G4sRbI3z0RTr2Y0dfHnWDT1ZjmMgnqepu63qn4lyNHU5/jqoKm3
# DATA o1anl9HUg0q9XmsbmnrYavfCckZTr/lBp1K+dJo6O4OLbd6kbzydstiuseiZt7UpDmv7mXkgulmKW7bspjdqNHiDJrZnMhN9cbdj
# DATA HX5WeQ0fBNtsW0bd2paxEuhuhbqetS7FpZyWgVl20TWCjyX0w25yeLtFP+JP2VOl+HmJXjWEC2zFEmxlIbj1eZgF6Kmtpnr/mixb
# DATA mV/HS3YfqLVeXcPMMoDaC5p5ugtzJwryy9vl1bB1u6TWuMOX1TV2crNf3UHVHVTdQdUdVN1B1R1U3UHVHVTdQdUdVN1B1R1U/SWD
# DATA qmcWo9Ju2Nk19h2l2nso2h+Z8McdIVZxl8228uCIceUiKlIcJt1oT9AVdFG22aJRZ9dEZKIIG2SvEgT1gK9ilieyaemeZqPz1Fgh
# DATA ztVvaJQakI6IwQUxhTDbXlMCj4cKNpL9UpcXJNMuQubCxBdUc24bpZSG6minXKjXdmEc4aDKzq2ff6j+u733V3+BfycczEe39gtU
# DATA rhanncvWW4TTQ1Vg77ODcBQPBuHtSmE8mNG0P71dLUAy7nbw+c85KjyNNXH5SOPpH83296NUxkUWIPMe3nvvtsHGd6J4sIM33JzP
# DATA nh+V/CbT5N+KXxdo/ess/5Pp8M6FIgGIAA5N8hGE5sePY4HK+6WKDhKds2KJYFQQwQto6onQIb9Q1Rlo4k0hzzclc1nXIFESgmSL
# DATA AtJzJmQasnT1tXXmFGdw3FthyX5mJhqQSJuTp6Wns0q+ewcjCxxXcxo5EPtQCYCSiy15wzGWgeAvC3mBDqdT53TqttGpmxNzcYp1
# DATA TrFuiebPapbFdVGy88YTtFPW0MrHyUjZ3ctLuu3PII0LYaZV2m0KbDECbzbuxCpozO9YjVWLVTGNdl6SLo/WWpCjM/f1K3cfYGii
# DATA rkVHXLzhWm7qZzJuK8W0jHwFGzhhQj0wgEDdYBmnyCr6Uxaol+BSaPl6Mubrqe4diMVCa0qpzQGx5VlPMs4TylYU5wja+JSUGMa1
# DATA 5hDykb+kx9GJngKiJrJe6KnMwzRSrVLq43T/WNlFLLeXKd2qoVGn/5ExpDxtSEGxDngfUSqm+bBQT1QOxaxjUfJ+hpFz4ZFOfwbd
# DATA Yq0/psyVkseThtxAK3hgAaCKp7aQowpnFgUZl1Dok54bfSxjVmJEmEHF9CpzliBdlyP3VBcvOaJ6dW4sJjemyVixDbiuJBNWk4P6
# DATA WTobY4TGlmPoOVNd60Rdq/+fhk8ErgCrkO0ZTL7GR6pQ9eASHoZHmUUlA5DEHr5q73HEjkwdNwa7hpYpxiBie8jhuhVP1yWb34+3
# DATA fZJQprUxGIZc52jeoBP+LjwonmXba1VApkHl9QKFhsqiXRQlLGyNueRYSi7sUhceG7KNEpTTCRAZOg1/0hOMTFBOs24Y0BlmrcyY
# DATA aky106acygbqcwbJEXt95yFrogz24gucZaOOM1CdgbqNgerM0ZfHHF1pZl5zYWV7gX8RYTbI2anSYujvaZ8HJNgqykLNHmG9HoXC
# DATA uq7yy8+XmuhpQAdrK4fg5niLzN1XqYOeb6n6OFpuk1ezPLfJSx01Cwf8bVl7WTwmJq2/k8AtJW88GnV0dJT60t2fLJwyYw8+2Twr
# DATA hLytZ/kLp2sOAqY30mit7NeVzdjXytOcP9oYY4NtuXizssq0PDDzOmZjy5Y0DE4a7GGP6umCwXzlDcy8OWo5+ObwFfN14fVZjJq/
# DATA qLctlWKB2HUq4WOkXlygiEwiMl3CNlndCvAx195x+lWagiYA96t3Hw0F+E25aWjI3NxYyzdUROSD/KyFZcBBfR9HyXhALfQDXvdA
# DATA XmTzD1YzU8RFkUnO6YTnDcdpiIqrQW/GWpxHSnOUVenp6KrJnzH2MXvQ5amYaTLDwE4ImXEylgSzFNVVqdJeE7EHEzIiO9P1EbvP
# DATA 6w1eCov/SEdPXZSZNFvgXoiqxHmEnDycsGp2cjiiKRv9FA8hh64r69LY3JfJ3mJsXkKRYsdNdlb8Wa34+Srn/MzOz3xuA37ldOHy
# DATA /MyGJz7P4zBYtWuJ+boK/rJe+aUf3ng6ln07vApOpkyUzFLtaz2FZ5wFY/o965IB+DZPAzD7GwONjdH/AXeDiFgeYKxvyBjLZpow
# DATA zxVWq+z4TTnuVzOI1Tq8TPP44+p7UepstrHffg2jeDFlvJZuUodvjJhQhvnOW/HrpyKmrWDyeaAvmnjWTiuWYAvONK/6K+gfRVUu
# DATA YE8ItVfKhPWRNo9b2Gl9JeNNnxbd6qax5Y0cWQc2pI6B+o65OGJ3jo0an3bznHH5bmJ3z0vJYtLLNHZUN2BSv6FRydxBTCJes9Ce
# DATA 6ecXUG3WCqQDHoSzEc2HsCCQTvOMapP+LuA0bHbxGoFFGULPPgGZGQhp6WVK3j1cPojJ3rEXydgSip521GqGJ+sR6qhDT1EzscEj
# DATA FIDNUYoNazzr4BmbGFG8VqEMpUkYK3oTWNLhWHrqufLMHCiqd8w2keQy1nKPGCTPIhc5K3bJozkc0xIOE6+wzYOYmGnVTSLBR6mZ
# DATA nwdO1CEqGWUGI0M7U4X3MaPQ6ZzsF23WZAGzZ2ncgZcnTixk9vF/O/ny+A8n/wiq9fGfTn5z/N3xVye/9cDOph/+9fibk98u0rP/
# DATA 6fj74z/TfX9//N3Jb+nu4z/Qw/9G9/7q5DcFjz59T0/+/vj7k1+Doo2ghaT9K/r7m+NvmKP9BT3yL3QLSNp/9Ogu8Lp/Q8F+Q8F+
# DATA haePf0fR+iM/SUH8jv7+Dljuky8cXfv6TwipE0uGURFkOUFkae4U91UdaqYA4Q14GZhXyx+oESLUNm1BkGDsnCIzbjyIFC9M0a6o
# DATA 95toqD2zwTKjdS1F+yEeoj4ocujs3Hwv6x6uGp5tlcjlEbNVrUqtmR5f4IqZzt/djsKsu36dvnBlbEc01l8kKpvCZXZ1rEcytbVi
# DATA YVL3krKyNyi0Cydl3+8n0KkPATGnMXWk7VfKYHY7KaIk9yZUbgt7wMXnSxYLdVIH0eAO4trnbVJk36W2lypMpTfUm1O2qX+rLZis
# DATA NT0r9vWpkXfYazesn3NY13jr7Ubzl8Nze4Uj+UUO5BuN41sN41cyiktNNEnPdvs+06ZyGYBqk0bZHroqedx5K48Pl3NBdlJSGvZZ
# DATA KiOc9iUNPWyE7MuSraw+0/Q8FDLtpH807Q+zArP2QoY6NxSyGEPxJkTq9xPPRFfAu5q5zLEZJZ60muVw3pJ3j39kge5UyMSs6CxL
# DATA WKpXRUDpNBmTtdVXFNxp2EaGyQE7sR6yVBlANuVXJ05Fn0JnaQfOCMeXdnxpx5e+RL70RkPKRvOVDQ3fq7Hdz2K6X4Dl7kDSDiTt
# DATA QNIOJO1A0g4k7UDSDiTtQNIOJO1A0g4k7UDSDiTtQNIOJO1A0g4k7UDSDiTtQNIOJO1A0g4k7UDSDiTtQNIOJH1tQNK1SjUMgjOC
# DATA pHvVXrkXPEcgabPivBE92s4PuFiDoF8vVw6q1fLb9P0X8/kYBa0leKum5zdr/aBWP2gCb9XMP9bxu42uP//Y0K8FXoUerZaLfsOr
# DATA VOmDV20WazWvSv+n3xrFplereoBn+cVqk69VcHvgVVte1cfduFz2Wl6tWaz49lt5J2SebVXtBmG9vIxttaRuBIhP48CvzAPa2vW2
# DATA 3+4sC6W2AOOzKWnVPDJYwrUAXvWs+lbzJPMoDBrthRhWKvXzx7DiV7MYBtULjmGrdQExbNazGDbqFxvDaqNy/hhWuUlcUinXqJGc
# DATA O4a1auXySjnwm+ePYVAOLq+Ug5Z/ATFsNC+4lLcB6ckgpEF6Mp5ZIL1WLfCrrTxIbx6bx1fCeZBer9uKggykVw+DqNE0IL1Oo92l
# DATA OboB6bXIOq42Lx2kx9s/i+us+1J1jk/3ufXQIosu5xLym/lZj84EtrHgsqW8x6bHnWKlG+3v5kKeI/S9FdG4HocFifu887vKrm9Z
# DATA 8mY43/z6vQqZJ2ubrqmVtPnO/tyqlXQE4+mNRznL3TgWcMRA+8KxMay45RJQbZkDmv1wVnjKC7aI51O1KV8aKAzLK9HA8sry7VAL
# DATA rygh1mSzWrN8MlF1Y7BLmKzioNNaDd3LSrhgl8maWcRibVPJtaqRcnavLxyeCqDWr5xGZQW13XzUQQAdBNBBAB0E0EEAHQTQQQAd
# DATA BNBBAB0E0EEAHQTwJYMAoi6oieIeW6eFEIc+C5DwnRRYhq18R/KDT4ftSW2Ju//THn4sorbc4UBEPGJPDW/qK8Xt5+VCpVAr1KmP
# DATA jHvzPaS6bXdXP27uvsOvMxVxZ1SIwX8b6W5vTz1h9Xq7d0ZrcwkAOT1iZfFT75FR8une3af6DdKT0RVl5z5V3Rn9B3qdPccY4+jY
# DATA zu5nuZy8w4eAta3IGbo7l6rR3l1KEB+/hDHK83Y0Pz4HhySU5OSnwvxR0NwrKQjeLptz+WnohzfUeT90FFmt3KNRlyVk5ZQx1Udh
# DATA 4D2UQ8dIwpg6WMbcmYRN2eIFcu8v1Nt3xfJfXjanpGSa7O8PcikpxNTOUYskSRzoz/H9I1MECqiY7HGt1LZ/2oHOI5K7W9jP/fQW
# DATA TSKoYic0ZEWUMaPOkRQav4beVn7Nb5ZvV6vlO/ulfboXxuLPcMM9Nup3cGqhoAKUbei4vKvvjp6OkxEE28LBw3A4fpzkny37i8/e
# DATA LJXriBAlZERFtLOPwPQXuRtKevGIVzZxJ3ugduRTMt5ZFmKDikkK8IFkJgsmAu64gw83fWY2Jj2vyUXKide//LB5h+vinjWRQUkX
# DATA qmWswAkAEm6UhOva52pOwsr4GsGoq8NnWd2/o6rG57oN8BR4iu1GXIT37u8dxiOaWJX4VDnXy6fTX/5SXTyM2k/iqf2T9Bb3d6d9
# DATA Gqe9NyYTrt1yJN0ap5E+ziKpB7/8JeaD9+5ThMLDMKbZH2cf+ukhxskllXnLVpSMrUYk/aM0lDuf82zfzhMpI4lz3rxYPL4uokei
# DATA wAPpQznF3Y68iKZpum1Sv2Omsku6Oj4fFw9oWpfr9FBk5jEZ8natWFKgqhSWBIk1fnrEBGU9x1n7mrR6CUZ8auZQrdOycVo2y7Rs
# DATA 8getnaiNE7XZVNRmpQD5ZYndvIF1Fx5doTYximzZFi188+wE1K5CZVxMAbr8GB+8HRRHemsYj2bT6DQda/2s6ZzMBSO5rFTD5yWh
# DATA ZW+I0oSurJOw1sd8Kdp8XBeK8Ufosji/ExbOoNLhBbS+rDRxcVIAcn8+Y8x6kpUT5kc2S3nJWvKGp0BlvjOfEdqDk2WFuTVLOj/o
# DATA z6lbr3+Xv/m7/Hw248HKVu+qbP6uSu5d/GB1q3dVN39XNfcufrC21btqm7+rtiC1fjfY6l3B5u8Kcu/iB+tbvau++bvquXfxg42t
# DATA 3tXY/F2NBf33u03zLq2vYtrwSnV1e/r6Aoip66FCkC5aicgabajveyJoJRydoamcdGAyQmL2AGwyT9KHkFqa5Lo8CcEveNWCF/Bw
# DATA 1ABFKxqxkKqHHQQctACFh4YEZkWMBqrl/lMP/SvDDCzZL+Ntz1SlaJjCvEErgmEQRJhiNW6vB7aBlPnzLybkoK1u6rR+6uRmSi/m
# DATA TGlbEOszlwXlzV3ZPq/LQHha8psXzO20xUuXwjpX4mRZQ5BPHpqWKlwUyIyvwcpeA3HU50QscEN5cy/bOaiNK/Fa6vmynNih3KHJ
# DATA NFQ0oZJkDK17SqE1nLDIFRyjZAzhaTKryL5i/imvvYhY61im8by1CzqMmKfzrqYCHlAFlSk38oSeCike0DsOsBNRqED7YJOx/CS9
# DATA nBk50OXTYujb5yLMPtaMnNOOvUrJ9GdjKeWqpTOWnLG0zFjKdVXOzfzSu5lXGlnPXlNd13yqziHLSh/BAzCi+3gzUqaxPp6gaUIG
# DATA eK6R7c9ofsyu5kmkNLAX5L2puRgFcEsZPFFTfK5Dc47lnNWwKKJu7qNxVTdjHpGodI2+MobNpNfzwoMk7vLq5yiJU3aJT7SmtnQH
# DATA GXg8S5hWdCt5j2iI9noUmoiop7xOKkeJMfgOJC4p719EIEdGC5x6llk7pUY/m4rhxjJyYH53NREOMS557ymdbW8YdybJuM8OGIWP
# DATA i8IOu+XxPOUAdKvRfS33xGfunpBtjZFSg9eZ8iiaihmRZtLPgwQbWaag+coGvHHIUEOr29MAvZJ3D5lJQcfjsQJvIwh2yd3xsLCN
# DATA q4zeDuUuu8w9nJFAXzxC7mj0u6SbU+Ud0tt4ZXxN8t4PYdcIt3g/MarzuMrmFpUEzGIpYI2dp1KXSj5NhslkkhwqfW+p/rxKrouG
# DATA q74nmTjCvs5k1oEGDGPQxXeVHeLN0iYMdwNNp6LCwKcoy+vS8ybL87NnDAs8C4CcAVl0PAWJYC2KBaoU4RMMUlMewvpkMtiGJbVJ
# DATA TBrY1EvFNKTbezihjqZgxkGpDsAhCiYAL3oSMXweNY+ycSiFxORpsiz3UZUHINFTZGYjDMxYU0rG6XwixZ46jRT0utRzXrlCfCRH
# DATA JRdm8x5hRJsHm9xGWqvXLWrHMYa5lV7ldU7k/EKJKYU1mZf5lfmV53ytL6+lX6RZmcZ3sa/h5RJpNBkLS5gF3Igu9m28YPKQS9ZU
# DATA 1ik6HasTRku52Lfy0gn2fa9umPkX3poNzumLf3FnPxnikt7WTZJJavMt//n4+5O/BZDy5B+ZO/krJlx+cfLb4/8OouTxN8dfLwIu
# DATA /5kJlsBTfuEdf4t/GGb57fE3J3/rMfryi5O/pz9fCuFSBUwvYqzldxT418d/1vRKBmPSbd+Ccvn1yT/Qb390CMvrP297JDOtSQIj
# DATA iU1hLBols/3+lBk5IjOthtdBPIW6hpwiNhOx2UjbLmRKYdQLGd4qAz5bMKnM3IBBgVkY8hnUtfzKR7zjgvrCeOB9QhYjG1GOZJnN
# DATA 4XQvcNUYy6UFc3lAS66XqTV/1NVUkEf5m1FZza0PVM3F8HaRNEsyVllIQa1hyl4TahJjR7LcoLQuHGR5T22tGlDzOCoehoMnGamJ
# DATA zGrwdoD/UcmCrdsJcdyIRtkJ5NkUXifsYoQw0KhRFJGRjwV4qpdHPDdQFCScnx8vkCxPqXmrzZJlzelZES1PSYTjWbox/jxjvIZZ
# DATA nnVofylcs1c2rF/OqL7RoL7NmH4FQ7rUyyU5YAb0Z9h+LoNwuSSpHs1D6ROz50K1TCrJRSwLvM4ZItvjDsZZpJiTuyzKvPFZPTxJ
# DATA BBQofVMb6+Yc35DjNsqh9jaBW+Yc3YiSSobR/mR3N7b6eYc0x8YasCgfpEIF9H6aZiaUjPxkuWGXd49iFsMQEDRhPOK1JUO7hLUT
# DATA ywuUZxiFxgtZ9yw0pPKtdiMaI4cxmQ2H/YhjEXpsmvAGu17kaJeOdulol5dIu9xkiNloSrORTXzV5v1ZrPtzG/cOeemQlw556ZCX
# DATA DnnpkJcOeemQlw556ZCXDnnpkJcOeemQlw556ZCXDnnpkJcOeemQlw556ZCXDnnpkJcOeemQlw556ZCX1wZ5WanVwqB+VuRlM2q1
# DATA e88R8nLJyvO28MtaxavV6x7lm+dXywO/HHh+o/xurdH0Gs1BpVnxqs05riXd217EYQ79VtWrUEYHfrFJf7e8Vr1YC4q+X6xQ+MEv
# DATA 3qv5FHYzGNSrRb/c8JoNz680igHdUitW6fWtYiUoVhtzZRJEjXZ3kQ9YpWg3PvWDcjEoe5Wm75WntWrTKx80mm/Xqvkw6p1mt1FZ
# DATA DKNZ84Ja+dNipdwoNilSlVrRp7ygGAWIabHZOIWsaSK3wNHzm/K6TjzBbKnDxV/nSHgdLlpfau5EQIW5+HaDZq1WOwMtj+uvpuVJ
# DATA U7Boee16EFX9DWh59W6Uo+VFjW7Qame0vKBXh21taHnVdq1ZyWh5zUbN96NLp+VxtS+uNwzYuz/nm6aiwtnLz60AtG2QY6dJohdx
# DATA bipfF/1/+EMt/M5pawjLjZ1V8DcrlqdT+GzInjy4HWSvtgjZy4LZArKnHZAr88jOaZWhCmOn6p/tMaqwncbGgBnEVmwj0GO3WuAq
# DATA r2bfZflasLNqjTlxSk4Yop2Dzzn4nIPPOficg885+JyDzzn4nIPPOficg885+NxLBJ/jtOE0QlHbPJTG19YNaIwgkhxiuaGl/aln
# DATA 6GPoDQZ7d3cGC3wnleJd3ZG9RsE8/UimNT/38GH35iBfybjm75Y+SeIRBfAh/Qc+1B1jXn54Qx87z+JSmj5Fvn5448cLJ9JVADfx
# DATA WZOi7psdCjpUDX7SbCWnEO4OVq85WO0OVL8kB6q31Qt/tget2S+ZudIWcUSDnBbmfpJ0cbbYYz+hOWbLJAkEskZn+1mfz34ezijy
# DATA 3xes1b7sIPlFq7YvP5e/VL99g2PymZ/W6IdHIlCH0tayk6pyGI2ZxxFFIU2GEYRg+GitVDU+Aa/cb0xkEd3A/Pny7OR4ATLIZGtm
# DATA jZ3njNAzhQc46fXgmNYHmkX3EIFLVeNXzB8+30ZEfKGayIHcMLNOno1YzbM4zWqedwaVM6iWqNFlFcoJ1jjBmrPaUSvttcsRsuE+
# DATA XTcDsqREu4I1MPrJNNmfhOO+JSr+zHTTLgBgSePyj5UMjTV6balZLMYAArlAwWI19uvBfBiOOXOsMX+Z8u2FqBZ/wPLe0jdSbYRC
# DATA Cnq+SxAufhO2Or9o5EVPKR+9dHTh8sEsWvzOKJ0Nwqmolx+p5B0ioWPqxHse9XeDwWXIFs9YU2mquTMz1gCfaw0X+95AlKch8d31
# DATA RIRej3M0/F3su5j++CCapCzFhJUq5tuLLAyzjYphTAb8bEwNMrpgNepG1onOWdBUnCF4sMIAEYP7giWi51iT2bRMgsw7JukhrRXk
# DATA DY+M+SG9jcFRZgBIW1HdLAdlivKYHNj1RzWho0x9SgY0OXGUrpCW6gCwqHWlLF0qqAKxuJT3CALf0chj8MqoQwWl5ad6inpAeV8w
# DATA ClmJ6p21pCkWno60VhLPiCazdhsi+VwuzCRGNUkGjC+WcUA0jiYzCHl5OtOMjpdyb0byArPYHSrd1M1Qjy/O9MMyKNwExE1AFiYg
# DATA eQvTTUHcFCQ/BVk5sXjWWpqK18FMi344ZthwiBmGLY6dRkp3T0tBzolFMmpHq0Mq9FEkkxlL53FqC0BirBwcgp80E1zIvMSjtNgZ
# DATA NWXqu6gUDqIlSo+bqm1yasd33+SlzSze7aNsdsTc5fYsHnSNFp+KDDsaF93G6vCoBaDX6G1Z7WdgFT4pC0tZQPrHDJ5trrCKQJ9Z
# DATA MdyzyeKs7F6hodtKSh4Crt5rthDAKlWfX5WNEerl1h2mZ7WfejXhHjYz/LAGjzGWmo26j23LRDly52+nCao6zPAWf1p9Z2cQD9sc
# DATA UXxYfR91zAk2ZdGdb8jH7N5bkra7c5hybWvKarxtamJEWWNo5koXm4Gl2asz0pnlHE66ZnrKmx9koqryMZ8Pc2Au3kltugPZWSAT
# DATA 2xnfXvOeDE0y5uNtMhXKkdW7D2NmNXUjhglRa62Kl2CYpNPBkYJf4idYiUaKnddqhNcVj6YyBEYih4ldkmk/UXqioUDPtXgsA8VH
# DATA RmqWWi5Pi7V7W0lherDMlHWoDmpdbQbWt8jAD2hOPGDffTzp0HQxy0LMUaljAIrL7ujULAeeEuoWPlFbdKgnu8+rBGwb895KmO3D
# DATA pI1HqPeLpE5TUTxJZdFMUcC4LC4iu6xWsmV+tdbml2lykmE/geQntYv9yGQVvAl8Tz6PDIJLMrLkfUBjZsFjlbyYjLAj5X9SEDHq
# DATA zoUSJ7tVxB2mOfM0bDDGLepeRFaZjmfLjGqszSjVi0k2vQ0/jpjz8ciqVfxqqhCHFMuUHTHhZKBWT7VvBk4EbIMLoVUrK108zcbP
# DATA 8P7tH2X+wghLgNiTL+RcAMe4z+N2CEldRlfwTc+0TQZbtMl3AaJDn0btrkiJLgrkytQ2+zI1N6HWqYy0Vt6iMD3C4p4mwtEjZPOL
# DATA 9DDnp9giKTBe1oz8WVYwv7J5DXs3oSKmMXIQHbGbIKtjA/ols3CUd1ccfjS7pSbInrjMWEOGUA/PDiu9iKoWRcXagjowTuQkqo6S
# DATA tSIuKNAIJ3Fnab7lB2LZW2cPxOaKZMPd9xO9C04rT7MJpnanwSmiSlJRonV+l05jiL0oDoiMJTaOpkDz2iix/0tAYt7xH46/8hjr
# DATA BfrXn0/+y/FXx38+/mYRI/b/HH99/G3x+E8AgJ38GgCyfwMu7ORXdP1fj7+jv39Hf39//Pvj772TLyV0BP0NoGNfHf/p5DfH3558
# DATA Sf/+Fm8Ci4zeTGF8RSF8pcFkfz7+ytHEngMK9EhWfrCPp6NU6jMK9DhKxsxvZMA6D+3U9sRA7CZQPmdvIwYayyWtxHD5LvTRmbA6
# DATA v4F6kFgk5Nl5vJYq9hbMJWa3j44cTsz2oaiO4KppYvkCuVyMWDyy1nDf0LVU/7LIEhtNcQjQ9LH4KiNdNLlInlg4FURBP0xpOIUF
# DATA S5Zu0us5nNimpXbhTLH74aCDVcdIFsCOMkB1OOSd9rwEMuB1Eq+HqYTHXDiW+zOrHCDpDocRT34xlvA6YvyLiOkbXjeOpkswYqdW
# DATA utXWSa4tPTuG2KkpcBwxN7pfxOiueWJbD+ovxaLIVQ3oFzyeb7wYstVofkWDudRIOw+y7VbPvulcBkrMTqs4htUOjn5Cz2HxIZ9Q
# DATA pMDEUhcWFonWJP0dMNgH41SoSpy0aZg+UXtVEIF4hJNjOMansmQzlBgARjJUH4DXpWBN3YzsJNVGhvWOtgkAn0qw0Q42Ada2YjIQ
# DATA ltgFM+guxNNl9oCyBhh8BDsAq1fpEwrMxCOGc5xrE9WvAXZpYw/ZbDqJpcySUSeajFLHEXMcMccRu2SO2EYjzYYnMDY0jq/MyD+b
# DATA 7/ECTHxHE3M0MUcTczQxRxNzNDFHE3M0MUcTczQxRxNzNDFHE3M0MUcTczQxRxNzNDFHE3M0MUcTczQxRxNzNDFHE3M0MUcTczSx
# DATA 60MT6wSVRdLVpjSxXq8WNZ8jmpi97LwtRswPql611fi0WC0XfcqfRrXoB/VBsQaslv+p71eLgefXKp5frniNSrHh4S7c4TeBActn
# DATA XbfXajV6C4QxAL5q5ZZXoXfUGl6tVWzRhYrXrCPIwAuA8fJ8hN3C66qtfLBBvdlt9paAuaplC8xVaQUGzOWX8/WhXWvUoiUBBDUr
# DATA gKpF9mouVonaMjJYpbHt81a+VKsNr0r5UAm8ZpH+8v1hpeZTHnnI3DJn8eqE2KVId9aCoB80mnOkM/PAAumsfgZOGbcMwynjRmZx
# DATA yqgeNRrhBpyysFfNccp6lW6jU7c4Za16r5FxyrrNTq1dyzhllWa9Wm9cOqdsHE1PpZRhfNH3bYD5shxlVXaTlZq8PIYhbXeRBGZC
# DATA 1piz3Ey3FvzQC+hPJWCnYw7NJTkqIagIb+ZUU6kyjrWKme7Ovb1SY18gu/HmbBvxPK1BeOl0FXLxWzOE527TLjCH7HLILofscsgu
# DATA h+xyyC6H7HLILofscsguh+xyyK6XDNmlLA6Lw9UNj9K998Jpv9QbJDSxgdn34Q0cxqLU/wgmzS11jc9H4aJ8pWkWDFVqNWx9fnjj
# DATA 3pgmeE/hoowGR5QbNxH0TcqV3kzkwvh4WM/SuVJnrXgVCaQsILX0Ya5QHc6CBhmClGM3IR/SxgEVcwZL9P4cZcsdO9722LE7bvyi
# DATA Hjc+C17rGhxDZved9netp2yJgJWJ99Kjykv4Wtfl8PJzdYbvMoBb+ePWF0zamqsMZ0VsWY7U7BC5yukMCwJ5RhGQV6ornF396t03
# DATA eYLPunJah46rD4RCR0pvTg7CmupzGNIT7eQQp52j/dkA8n1adm4IOdGkBzX87mzCFTScDLX0vToTz+/WEbhHtnVMxi9vm9VR0JQw
# DATA yp4eFknbrMU5hZ/I480pYplgqXXAaYOeHbcFnKhsR3hxl2yy2aRthCdfkqOeVhjOrnJ21RqxNrtyOV0Xp+uyrUG1Brd1OXovfzNK
# DATA DtH9i+JAO9wXjTVIbqiBzb96ObELoGvxCoTaAaKv5bTheaJPV386gt5CpGRYjFvM23myvztHAhrxOlAG2lFBmG5Kf8/hkCjR1CVD
# DATA T2YYs7xtuYQ+m3oW2ZIjxhH2cmY/rpCzFz8EgD62YMsYW1xpsN85Nb76+axf1RcyCFezvCzOdoyxXceO8poIs6eEKU1wV2c6Nsio
# DATA U+KqHjVR1d9zuLC18fTXxHKOoKTWl9BaldNF1Mi5qluUJFSqu6/KXlMVT7XGaGv5Zpekd4kPJAU0/ipm6y0J4nwUKIvZZLVvW/hI
# DATA 6dMrxEuIZm/0Ad+A68luwNygWSslehqLigsPd+hxtAvq0xn1QtAqT2f7+xF7oAGM4JUJ1UEkE2AsAFViVWmMwhzoCICKgaZxCQON
# DATA feOq3UFAhUz5GfvjqWigBwOF4HDfMGKhQAXjNJWRvBv3WDplKvpDrOzsqa28kYmPyNFDmoijsUSdKJMkYllleBoRGS8cU53DALcp
# DATA 2+kFMXZzI5gzd525u9LcXTBtnMXrLN7VJuw1UTi8z+p70CzuYZCJRyxjtpzvpPmymRTgJBrGjOgorFLde1OYggvDDQub7c/iLnCG
# DATA 2cBIoVF77c4AIOThbd4EzkMTFgQOzX00rhumqfY98VD/U+YEYDybJDR0hFM95rIdPqQGPoMJpeyAcH8SaXzl4pCp9A8ppC4N1SY5
# DATA cFUtDJwsDQhxGfYcRawJ54VTVGiK8B2b2q7JkNFT3h6Fd8SAGlCur5gRiMRbcsD7mxSDU/Nzx5rhhY2cAgp5Gk06MfY75iCokuFc
# DATA MCzaZwkVKi9ZyXsLnC3uRtmbxtCuPmwuvosBJiBWwl33bjTlfpaTAdMmnM7523BwzUTW48MNYJ+sS+M9LUdp+nudyA8wa9PsHdX3
# DATA Q2WyIJp7GkyER7D+SAU9SAtMx0gNtVMbXWImvY/A0FMewQRTGy15ZJnwkNSGpR11404oJajwmcjKhZpuYc6ipzTmDY7WpfJ9PlJs
# DATA zC/Gl+h03uOdnuqQyGxSgCeZFcaHuvh5+qhIOTHgJ8p8HUGJT4l/Wow0TlJeqbLkPYqiJ0wJgVuWeR7IS75VVQutWJnjy7D/VLgh
# DATA UFuEg1g7isOUJ7Xh/ihJ43SBzMGG2Gk6348T6pg4P7MuiFvN1qRo9mnrMehCONGWm1s1Bri32Yl9CWTo91B99T4Yaq4hqq7ov+tp
# DATA yiVQou/nnOVos1TeQpe9BFL0u/GUZ2UT6rYgBClQSMWs4Z5TBCYvARb9YCDvRAfJqc0aF0+zupcAir5HHZBu8eilukZfl4sU3qJJ
# DATA 94LZyS/6/M3i4tBT09TG4vxXQHCOvzv+6uTXx9+d/OPx197JF0DU0Nev6fI3J79dJOP8M6Nu/oWhNvm7j//IlByPfvrV8e+Ovz75
# DATA BxXK/wwuDl37/uRv8QS96rf0y5/phX/0Tv4uR9qxYDoOjfMckIUZzGa0a4WRBc8vkB4F2YYqXOAed1uHgHIfKotqP2LF4CdwOAtO
# DATA eKpZiQwZ5UEUDMH9wXoCzrtR2OO3OPxNbo7J7f2q6TdWYVwe+kaSlnWLXHd6PA+bvxUjh7mRp3qT/tG0P7xI3A1vsqVpTx81vssz
# DATA AiD3eCsmbnfYm1NL7MJ5N5jkJm3MMbmeaY81doqo6TD3L4NwMlRLU9nkM07FFb2wh1r009m2lbkElRb1YpjWkekCB/cC/mZ9/Vtt
# DATA fGTt6Flhb9bH3BFv3KC9xaCtwTbbjdUvhy/4asbpixymNxqlNx+kL3+MlupnEm0G5KtrC5dBqjHpEUJyOp8Qvf8i28TA9kQ/GWoY
# DATA jFUmMtOlAQ2DXdjlhDIF3RApUsVY7iSzibApsvFVJ1yOstNLkFcc/GbcGjXFz43BoXGu69HbjNsp3didDSK9JZKXsOBV9NJx1Imj
# DATA tGDin7GLlaN1EIvrNaLONuxF06OcK1Clg3G6jIlmFHBHEpVPkAPUOECNA9RcPKDm9IFjoznHJvbr1djfZzG/z2t9OxiNg9E4GI2D
# DATA 0TgYjYPROBiNg9E4GI2D0TgYjYPROBiNg9E4GI2D0TgYjYPROBiNg9E4GI2D0TgYjYPROBiNg9E4GI2D0VwfGE21FlW7Z4XR+L3g
# DATA uYLRmOXmbUk01UrTq9bKfcbPVGqeX6u+XQ0q+ezo9JrlYJF/UqMEVGuNn/mV6jz/pBZ0as1l/BMupXww1VbLq9Qq/9FvVbxKpUx/
# DATA Gl7L/9QPml7T8xsVzw98elfVq7Sqn1b8etGvUhmCmFMr+nW6pUjf6KYa3eTTA7X/WGnRoxWvSiFUm5/68CLXvBrdU63n0lWLmq16
# DATA eREQIxEqkglf9P3m0K9RvuBF9TLwPHNp7bS6rbCzLK0KPUOlGJP5odg1tXKQsWtqrbJVgWvy5WhJbe52onqndwZ2DFdkw47hNmGx
# DATA Y2qVRhhUT2XHtHvdXj3HjqH4NDttix1Trbc4IGHHUCfRCiOLHRME7Wrt0tkxA2oFp8Jj4DT6PLvVUF4sjotK3aJjj517Ffq3+UPb
# DATA 3G6w+ZAFeTqSxubN8GY72Vu8LBbGdVVasn5KFpaHpUqvLn9yoXnKojFAGR5FTe+fI9dIEc+lmMKEZeQF8se4RiXZTRhXtj/Ht9Z4
# DATA VBANyjCf/qh/tYXJ1isPiCtpNRuUZT7r8nPspRmxMiAHtXFQGwe1cVAbB7VxUBsHtXFQGwe1cVAbB7VxUJuXDGqjDUIt7XNj97V1
# DATA oxnDb3Svz6cu1GMF9IFLu1ZPpcyqVHt3Y9177bFJvHsH7fzDG/czNS8cVrHkXEaUw0rTBdPXPLPGnHxw54bduWHr5Is7PexOD592
# DATA enil1uSlnCp+HTUXSnNZ4OZk8TPVn7gAvXRozeHNh1H0hE84Sps9o9ZcNrZcnNpcFA2UKndbVkkoQ7T6oHJ0X4LsnD5vrMBtYyrV
# DATA 7gTacx7NkaLB0SVozr0zwqHmqfSwqVLKhr3cywSqL0F87jG7vlQayQRRvTnVCRo7ilC/7l6C7txDOUoMHyCZcirJBi5wKeXK2nPv
# DATA 46x1aATo0PJkhIPJQuYl9kLNJtEFq88pD4yRjs80GXPKANnhVp0Qc2qWMgxdwDTXg1gS9ZkovEjAQ0J17rA+90alTF2zOznSGZ2h
# DATA GsLBIbiFw4gl5HELFqrI0BgMSt67cc80hwJwD4PFtqhUVEeIysTr04+TCAtWgyN5kruXwzCV6GiikFKr5TooKu9obPDminY1TSqw
# DATA xH6gAqDWQdGU+tKHb3CiTsRDJ5Me7dGQskoyQOeKPu5P3eQIJ995mwGNJywFQCP1vMTP3Ej1MMJxQHWKWyatcoeMO6fLxj/nJ48d
# DATA ctLZ75n97iz2F85i3xYp+Qx1gHgx3yxEr+dIvhmz/LmCo0D0fOTxXt41EMkrlg+69nIal8GHzESOLhoOactBnZUMaW1S0NOmhzhW
# DATA ZaqDTPxYOEUJT1XmChK7GqQU1e5GEBtfn8jDoAFgC52GNt7zBrNhPEpmNEU0NtGIKnkCEZtxNBhA2h1jaF8prpP9NSp5P2mL3D4Z
# DATA Jth0DS2lPpmkCnPAPBv9djsab8FA47s4MToW78MuoiAodlR5qdZYZhebfHx+JOJtCEcptNTDlCXUpYVojechJKwn697Pbmgv9+63
# DATA pAWlZF6mvBRd8t5L0qm2/0RciNk/OtZ3kEHSvsBegvIN9dewDSBsT90IVXWWDZmPyYsuEmP1DM5Wc7aaPTI4Z+vL62xdzZx8lhKO
# DATA 7/Fipa7PSoCNj15bUEpI6zEc4QDabdJ+MudNgd0IDJhkJ5p2HJa8B5kYIE7hiEqbQftwGbLTILT0A9mnyb6DXtzxUprud4xnpc1b
# DATA yTLNQNFc3FADklMsjo+s8ctaH2IyCicTzRPiwyV4D7w+S4xEdcZxkXap1rlRSfmT8pMpT5b+MQMimiuc48CORByOPK3cT8lgYKVg
# DATA KQHSLJ5zNZHPr8qWAPVy6w7TUdpPvZpwh5m577D6jBFzMNBLozH8oYmy5uZvJ7uBW1VyuPqefTZ7GJnFn1bf2WY7jTWyJ2Kl6Dtv
# DATA SaqyfJDxWHsLZQXa9vNhaFjjKlxrM1qez3DSNU54XvAXd7zKQSsH5kBSvDPYtH5ZSucqNJlxTtwzCZiPseTlmA22+xBxjCcQMkW9
# DATA z8xW2GtFpclZEInRImZmWoOUhrFh0o3Yjz+FPQvDT1twglKynYlwQBqpzoiFhrSRPfV+QQNuyfavbuhL9cw2ObY08kkxWaMlzAB4
# DATA xXI3NyJ6xnK6ztuyWxVPVvm2LKFHq0tIV2MppEdj9sHmS4iaMXck4nEH9gVamX2yf8QNGnpS15XVb7EDzRoInpdVEJFaTaA+iikH
# DATA Shc7GJWVcv6ysVNw/QvmwaYF8yCcDFhUNhwMdcE8SnoMYx3RqMaaqYeY5NEIup+fm5W8ewdJjJkx5b1x6xds1zeXypj6F0zOumqW
# DATA iOnhucvDjviVlUfW925ZHn+9ujx0Ly7l8ddksCx0ZLNOZzZgNVksAqqThKpx6MmqYulRL8UrCTiPTUNGyXubWtdRgYqQzJAkHojK
# DATA 8ZB7sWQ4FPlnMi6GwhKjn2LkoFkvPn9BZSm6/sX0cNNiejhrt+f7s9dZxFr1ZtHok+Qo68G0GFfJ+yCm6W53Rh39vixFGflkvSqU
# DATA WXhgalNedcKZ0PHOXRZ2tK9/J/bmpp3Y6/GkyzsGRnAAUeMYWY2nL4rX/dkw7haxUMgS46o8eNRJ2bCHtNAUlvkHoeZSZ+v8Nm8P
# DATA JWx6OwqJjCe1bQJayHAPnbucFhN0ptLK23+yjdG2/8wVyfu77yd6w6HW4BaTXyxuXvpnqGVIMxZkhy5ltXB6OUy059rjlbHQ0n4S
# DATA 5VBo/8fxv5x8efy7k9+AVQaMGX3+1fHXx/96/B39/TvGo/3RY9jZN8d/OvnNIhjtvzJG7avjP9Gzv/foLw7w+JsChXj8B/rG6DP6
# DATA 3/fHX5uX2CQ1uunPx1/jk+Ko/SuoaHi/vPf74387+UdHRXsOoNxmmwNveU2mhxq7asjcEC8W8mqBZ0a8zSqCiadZAICGwp3AMjLU
# DATA AQicAR3oGHQDRXSlejyZ8p4xPNeTJSzjFICnYy05DcryaApi5zt8mu3r4y7iqulp8wVyeQg1Gi3CQbKfIb54hyG/fJ7DfasXZ930
# DATA m/HUwndcHEMNprQ6t4EamsgIztng8Gmnl9aF89PeEwy41ybjAju6aN7fp3HHTC8L2shKExyGQkbCkEUy0d2pPa2Y3yjS+FOopERZ
# DATA 58Q6XwWyqWQ5chKxZ5EJs/qYwJCKSPAaGKymC2y19fVytREz18qeFWBtffQdYM2N/xc8/msI2xmG/Zdiee9qhvwLH/E3GvC3GO8v
# DATA f7iXiphPuhnlr1fzuQxuWz7hPEhyhhjomEl1+wghFeQM42Qmr5K4TgXolA5DLHyZpTdP+qV2lMKlFU2wNMmJpoE6O7agoteNe4bt
# DATA Rsk+8hTJZENm20SZa7ytBkdWyKBgv0TUeYKxSaHJuI4J94pPDfNOIKHNxSnvoUqnQuPipdkonYqpgHzJLIc7imIGetZ0RiEMw9Gs
# DATA h88T20hQnlf4CdimmRwVk5FDtjlkm0O2XSKybYPRZaOJziYm8RXa9Wcx689r1TtwmwO3OXCbA7c5cJsDtzlwmwO3OXCbA7c5cJsD
# DATA tzlwmwO3OXCbA7c5cJsDtzlwmwO3OXCbA7c5cJsDtzlwmwO3OXCbA7ddG3CbH1Q71fJZwW1Brx71niNwW37NeVt6G9mqXrXW/LQe
# DATA FKt1r1kt+tXKgP6pVLxm4Pll+qXq+RX6VC9WqoN6ywvqXqvsVRqfVmt01asGXq3ytu+3Pi02i9WGV/GLwVyWRq1epdueg575jVq9
# DATA WlsGPWstllyl7NXKQT9oVA6q9bfpa/4FJqw8ha1CKajUA6/hF/3msFhreLWm1ygX/QZ9qXm1uldv0peNI+ZXF2IW+IDENT4tVqlQ
# DATA i8iL+nsUAGI7qNKFHC2Od3LmXxb1GvUVmDtVgTvxhE/YPZVKX8nQb36DQXKsalDPtwATLAUAw8aTp8vIWk8ebjbz1b7X4++6/2U5
# DATA VBZ/rTap3lAYW2LjuBlpbJy0SAsbFwXNWhDksXF0U61Sz2Hj5kBygo1rdVsZNq7WqQdBI8PGdTuddi/DxrW61VY5unRsHNrf6di4
# DATA qjYKxCTQz6zgxyGZc/7F4Idejf5U6U89+KEdxBwv7p0hTSWmBWwFRny991mxg77aMbenSUG5fGfemSfunkLz4LDAq2QrVsRUNACv
# DATA Gn+26VJBqWblhVed5IPx9H6KnEFi5kvYVa1dfNrLmWfaqUyq0B8/0CY/+4riKVlYnRzITvuwqV+uLODnyqv5cib3C3YOrDFFTkkg
# DATA WwmOI+c4co4j5zhyjiPnOHKOI+c4co4j5zhyjiPnOHIvGUdOWRz5DiAeUfh7sPc+vCFtjhJ+U75DEYazgU3MD288DidQoeVHPLkZ
# DATA zesmX6Bq8SY20+34uzcpNzrD0of03+iedUr8jZ/mj+Hxw++F036JZ+g7HM6P/FKAELLjfUsOjWfKt5DiMt2+Rs1lx1bcIWp3iHqT
# DATA Q9T20SZ3ltqdpV6jl/xsz1jL0eCCPuu75KT1Q3MuUOpIIa+sZg71yoFVJcjCZ4lhRx8qHWY5yRuxyn52eHIcHmEyLYcnobUysk5O
# DATA bqyB/KaoHreFEdUFgQqvDk2Hjo7A6R5vonvcCdNZqGTT8Gn1nehSKWtx6wfycfW91MF2k4Qz+ify8XlQQM7yYksRxPurRRB1rooI
# DATA Ihllk6MudIjC0UGYZgqIODlJzQsK4p2E3Saz8RjnnrHRAIfRvInIQqbAc8hhdvaCUVOLSh616hhHh+d0dHg87E6OCl4UpkfcUM6v
# DATA eziXhiuTqLTq38UphpqarHSqYTtMZjAjs7LpzNI+1dyIRXJxBl2OUIciV81mTmZEwKqEXSIYBhRUH9w7dBGZMrXSc+Dj4TPUD/hL
# DATA 25p5ci516iwBz0HBfLBxwTykql6EW+UIGuCWcigfbC5QiYwjbj3cbHQDYZAMCo76IzQcrRuKc4RQrIJieDRm2xAZbqlpiOAA1rZk
# DATA fIsH/WTG0qPn13fNJeXKSunMndu7m3Zu78XYOQMNj9nEUkamCQrN+bArcJqMddPpxZMhxElnY08VTDJhCTb+VdRLDilRk6Qt3d0k
# DATA wlfWDZuN+mRUQd3AlvE4T5HkYn5lJWINklsWyePVRWKGWymTx5MwHoheSkhmjSkU+j6FcQL7LZEc7tK0B0YeqqahYU5C1RyUZjVg
# DATA wlppJlOSyMTeRIRlcCRqb+cumHz0r39bebRpW/lA5qQ0QY3HVIVNwaB2w3KmqbtsEYJhzcM4T0eh6jFOebzHNB88WmzMVcisVDTD
# DATA lUj4lEWtUbrwnJ67KOZi/PJqHb8IciL6cefdct6tTbxbdhVz3i3n3drYi7XSCXY53i0W3jIAvNDbTxIRxdO+rWurX7vO94UjDZ7t
# DATA AVtwagndFBtG1D5kfS3nbVLLM4xmGmH/PU9U1ULpTme4q9xeumHKpBSlKKGa501Xll0xrp8K766doOdGLzaM2UCq8LbqYchbXvVG
# DATA 3mjMW69L/moHGa8goZYnqlzHRrUs7ydTN5qY6QcXXFO+IvTC7une9nyvM1ztx/JLATsQKLA4mtDdpSB3/4IvS1lYxlEom24oiDe0
# DATA fOFcL2uZSSg/igIfLtKpkt1XtumSXZImHot5NqbxcCob0m9JEOc0gMRIwWBktTdbzfLxRNyvQoxFP7CgEj1gvcaR9tIWZMbANhx7
# DATA RcL9MJZdV9gSLxgpmj2UPAO5y+ppyeNCK/DgZwFZWLwyCxJ6lam2jvE6WFPjeCQYK4RJFrGRIMSCIiuo4dAYJB3bR9I8RZgvhAKl
# DATA vYqYzvbBr+WdAtkappq2jrQEJetVZrKTM7ZQjzyzXUDviRuzDaPxssjqF97wzIYaZ3o603MT09PZmi+urbnSOryGatV8osOcLlg0
# DATA wwaWGfoWzE6OFSjkk0iWCVNthWYPsewSd77XT936+ku+8t9yTufuq9SDzjcsfSwQ4ZojXE054WedWZQL4YC/zYtwzx/Xk2baSTBZ
# DATA kHcdjTpifhv9q7s/WTjtxzv4qBAXxM2tp/gLp2UDYfHs2Iq2x+bg4IfhEU9foOdsDLP7vGQnk6ORWRSEP3GfQhofyfKizJ1AIxyH
# DATA Bzx3KXkPeTlrqi0odY+yz1Ar4TIWZxwbPPNrXSHWw8lK07SOjSrBfGV64+l4gFDT+Cm2rssypFTvK4d7XLnxlGHKqEIdRIP9GXUX
# DATA Nqzsn0++PPk1Y8lAEPuGP/8J6DLGhv0eRDH8cvLlIqXsfzU//ur42+NvgCL7N77w+5Mvj/+ESwXv+A/HXzGK7Nf4jhv4dSd/T38A
# DATA IvsdvQ4gs2/o568YZfYtBfAdfjv5goL5FrCyky88CuMruvD3uAg0mmOXPRfWIdLGUy/4Q1iuXNfe2yCShpMnWOULR1EBbg+alU54
# DATA 7jgOZfqDQYZmqDgqzWtI0MvwZiMOjLXJZ/GA2ajUokPezUkTy3AqkNQIW/WpM1tLLROYdCQDpYOW2bai1WFcNbpsrlQuj1zWjeUc
# DATA Zmru/LG6whV1gV6Gcc/cSZVOauLkguFlPM+PU96AgObAO8N0VB3BbLNSu3CKme5sejE/Fw7EqZR2+lF3JttEBsKOh+QHg5y5F/NY
# DATA 7dXzg+IwHsHWDgdUubGP5I729DI6Q6ywSUQBC0ghHqELFjNQWUbSJgcG37xp1Vxt4uSb2rPCl62NvKOXOQvgwiwAzS3bfuB/KRxE
# DATA VznoX/SYv9GQv+WIf+kDvtTHXOJtetm1aD6XwS3LpdiLZI6eikeKKdxe0svv2+NsmPYplvu8boJGF2OfprGMGHE0DMeccHkt+ig5
# DATA N0C1E9QlLLVoZJLs1+QRV+q9Z8TZ0g2xZZxzqlJ4lB0zvE4GfABBxF12qA0DKoIUsfS6OPCDlz8ZJYdyOqKrNpcCGzWOuKj7yWwC
# DATA 9hczqOJ2PEBWwbpj0AqNR4ybgrEgGgiM5zJnCBTIaZQsh085jpnjmDmO2SVyzDYcaTaa8mxgH1+diX8WC/+cBr4DmTmQmQOZOZCZ
# DATA A5k5kJkDmTmQmQOZOZCZA5k5kJkDmTmQmQOZOZCZA5k5kJkDmTmQmQOZOZCZA5k5kJkDmTmQmQOZOZDZtQGZVZq1oFE5K8is1wt7
# DATA 5ecIZJZbcd6WY1anPCnX+vV686Daqr1dn0eQVaJ6p7eYk2WfsrLWD5oN/lwFZEx9rlHG8udm0/Mph6u18tBvlov0r/rs689zUC/K
# DATA +W6vsgzqVWkuRKESUBTKlU/9RtnzfSDYvIpfnvpwGzdPw4c1grDRWfqmoL6AQ/MbAbhkXrVSbNU8v14DBM0PKOP8KpPfaq1TXtep
# DATA 1tvLaWUWRK2I6UAIgX6p0V5rCciM4pKBzChSBmQmOLasBdSqvUZl4/ytL3lVpdzIXlX1/Ut8VVWIbPKqSr1xia8KKnaqmuVLfFWd
# DATA UXQ6VdULzsCtoHLcpWmonPSOFlSuVqlXm908VG4eIbcUKhf5UaMbZFC5oFuPmlUDlevUO1HHgspV6b3N+qVD5WR3YVGWGfQwV+UZ
# DATA hKdXp4zt0hTzz35mHgr3VkSdeRwWFulvtWX0N/g/GweHhbr4P1XIw3AzyFupsc6tqadnWaDzCyS2ea/LZ8GzqUomFw6LW6xwff1V
# DATA u0kdWDfv9NrODvPYXYulqtVgOCur1thzC3HOT4su0Tp0jDnHmHOMOceYc4w5x5hzjDnHmHOMOceYc4w5x5h7yRhzqAvxlGb4kxBa
# DATA 7FTB7hjs3N7dz8ycZJzucT2RXorPL+PqR1bLl4a/d9c0+7i38xf8qGq4u58pLp1WLoIYqpz5YsTRmLtqMS7vfC6v7s5k7XnPDuhH
# DATA grvDpQyBx1w6WdKx7y36uz/yg5t+gOjo0O5KAO0ZzRdRqCZmLDfLCrSjKOqm4N3pZwDJExmC1Ggv9aJD6UDGcipPxL7oEp9gzCUH
# DATA GY1TjHvarJ/gxZJVsvi0wxO63ZIsPuzshIWDQkyFEN5UhvbB7o92Ymoa5dfq5dv+bqGMTV/c6rH+tDfcu7szvLvn12rl1z688T5V
# DATA ST5iyaEig5Thw/nUGyQ0Zx3eqpd3f1ip7dIMrMt6VjuVwoc3yribH9PPDH9INy7edCerOZLlqAE7KcdaVR04j/Y4fjtIPaMG//2L
# DATA f0LGpndw5ebessLciV/NF+JrfnC7rHOTQ73z+W7pkyQe0bMMLpRIq483l7yyF4/itK9EUf1AFyZOy4rDRQCIPx1BZUJwAHieoYc7
# DATA cxWmqGvFrl0tqPFwPTLZskuRvMMFTiVR1LMKev61dSYjtzw0niyczzAOkjGkDh1r5QwtbqFD1mxFXenMvIsC1+ehS9On6GesOErY
# DATA j3SY+iEacBGWwTTqg2hOKcIpRaxXirCOKTq9CKcXsbVexEqd0kvRkXgwm2YNgHdtaU1PGdmNqMR1lDG6Ch17MVZExn0iVsyccj0u
# DATA Zbr1+n7TeZkLRui93LqtFsyVcP0KPXo14LIi/RQny5mHZIS9d9TIe5qSvgnGRCm7kinp18rLpPSrtpR+o1K2tfT9YLWUvmXQIPoc
# DATA cZqY0KyKq1VeTj93s5VvdhALavkcs7vVsrY/Vuvq1zieteD0O+scZn1JmAva+/oAI6WbDyLeVUaxMIPQcuhW+UXlTMaEwqSB05Qv
# DATA N+34mM+EXDm9l41nPBTKBOSudXmuQC7mtQ8xbnKLt9+aXb2cl8rBR48G2gl1E7k353/K8J5ZuaykI0hPpjABzy8S4V3490TqRhkr
# DATA 2pK3lTOMxkyXJnSW3Z/r5NkMgvBH7hYlwEtVmLVnIDnDehoMN2AxB80gWKVBkxedsalgi/yv5ZwwycDc/AEjoV6hYN+WHoJsCNip
# DATA fIPnX9wib2G4eYmbl5wyL8nZn25q4qYmp884nqnEHcZ4VHAdCWTOIFO5e9NMRAR4wJpPpq1R6YUpi1xBcIo1x4wIVUGU04ahOC6N
# DATA EJoWa5ifXMyhF7DNxsZ+C4/WNsCEr/mBCM9FQpiFqxTtmxJDFTo1UxpmdFH2pJ/OEM19/m2WHtGYO2KmFyVQOouCghDJ9EgPtAyk
# DATA 5+4ifaIDHfeTabI/Ccc8VI8jGNJK3jeesPSYJDE/7E1Dxiq/l0xEWVeNdfNwU0EkW5afpFbMEQuHxh0Z+rZDhUHGNkHVsYnvHqtT
# DATA h0CRQx/unvDTBCvRD228KDzkIAyw1Bp8e+tiH3fZqlsb+XnjUVJgkAICEU4NQRgq/lMDeu6wIJzCX2hN4kxZT1i2ee09VSxtdNnC
# DATA J7B67VDq75o03cMO+1ECcut8ssRMyHNjF1QVTUUms/AB3PvqzchXMtv6IPgqZINkAf8AYC8ij7XkDsu2wagpoBKNJClg3sF7m8xS
# DATA lR8q4Jjy4d5BEndZkppV2gBQkCylASphYuwQUmtjPunGu1OWT+k51n8jNBHlAJdJmY4zFtRzwtVJT2Zh0KEbDpOuNG4UHl82ZeXp
# DATA w3NJrwefui47rWEtZVjwxrM2WSjWc6w/x40w7MIC8iZch6Wy0tjF8GJ+pQcSOw06ZGmn1CbXJfER0OAK7jXFIGIlEYQyeSH1DDG0
# DATA vai7o7SO6fnebDA4UrwVFVN246RcUSXdwxypkJUFpU847CdKHZE6SOwEpSKe9NEOpcDQx88jasUwffHsaUcLc7b0xmrQznR+oU3n
# DATA bVlhz1gd2t7zvx4W9hgjgYZdslEl9X09Lez6qEk/F5KqpxEksn3/muV1kVCxvEL2RTPF5hXHlyLFlPuN1bxRqLwLjYwgqRGpmDXJ
# DATA wHaHRmPdid19n7VLhCtGUxXWJ5ZJE72Pfsc9b8aZ5YzeA5LZI9jlQiOjepPdKzMT2LSyOz2BhRdDiuxI3XQrGaxqnmIvw85F9eWp
# DATA RbjMwbgWEwJXrCE5L+iPwwJjGeLxBDU6jUwzEwXn0ExXZZsNGfZD3EV2bs7bSjY3RIttLXS2tHkKKTk1Y1FybeAurLMt2HovmpWX
# DATA Yc0Oo7YSv7apZv/L8dfH/1I8+dvj75ky9s3xd8e/Z7oYfTr5zydfHH9lE8ZOvsSVRcDZ/4nLx7+jh79mRNnXHn35ii5+Q5e/A5ns
# DATA +Hce3/MHZpz9g9x38lsFMvsKJDV6wZf0728VyIzj8xXidPJ3YKAx7+z3x9/TD3T/Hx3b7HmxZaWRo+Fp8XVesjLkTawD0RxO1MV5
# DATA 8pZQcFO0esSRWvlPobLIDHnxHiUH7OUJJ5lXySIhonmsRZm9PR8NhzOzbdqso7hqmtmSgrk8opn4VNKFl6vr87fLDgJz98MopRGo
# DATA IwM2F9IFo83EvSR6/nCtyMIfUwsc2Gyjwrtwrtk9z9I7z2YGpgbwojGEdGYDpnC0j/A3TlMo9xyoJxJBsXPuP/gp3S+a5gXNqdD7
# DATA XQzEhO2fA8CLPbo4WOCZbVgzV9s4i83uWdHNNkyK45w5a+Cs1oDGmp3NCHgpnFpXaABcxvi/0fC/3eh/hYO/1M+FnLBQZ8+kBV0G
# DATA 2WwhkUw3o6xKF6MFxpksK3tUPVFTbwvoqeC9/fjxg0cFdbBUrQxzyfCe0QnZD7yyw8nACA2nREZTmqiy1J4Hnad6zN0Ub2aqgkd5
# DATA DWWwvAGAlMUdYM4yIyAPOBtPoi58I3mjwDYGCtxM0Vl4MDBGHWUesFUADpWYh4Kc4vin9JqMbsZOlfQo5aOU6p6245s5vpnjm10q
# DATA 32yzsWajic9WBvLVWvxnMfgvzN532DOHPXPYM4c9c9gzhz1z2DOHPXPYM4c9c9gzhz1z2DOHPXPYM4c9c9gzhz1z2DOHPXPYM4c9
# DATA c9gzhz1z2DOHPXPYM4c9uz7Ys1atVa+fFXtW7TV67ecIe7aw/rwR+owzV2UeU8KEtlWr5A6L+fVKPterwnKSbG/mMq7bjIKoN4dv
# DATA qjaDQFBd8/immmSxFQ95t8RD2FdZPKrzh9YqWTRq89i6ZbywusUL81tNw6DKEdL+qtZt+o3qYs1p1qjqNPtS56zkhfV2qxMu5aet
# DATA S15FSGmXlLyKRfPaOHn00IUlryqMr0tKXlU9vVXy6KFzJa9aqVyLRlKtNi+vkVTr/jkaSbVZPncjsZN34Y0kl7ytGwmSd95GYifv
# DATA whtJLnlbNxIk77yNJPCb16KRBNXa5TUSisU5GknQqJ+7kdjJu/BGkkve1o0EyTtvI7GTd+GNJJe8rRsJkne2RmIDW8tNrxYEB7V6
# DATA v9qqHRRr9WHRb9W9Wv2gehpAdXUjOAsNky1dQ8Nko9miYVbb9UozOAsNsxyFPd+iYVbrUbNmaJjtTqfb7Vg0TD+Qny+Xhqk288rs
# DATA znL2qGU3w8fkCTuZ6LZTrcVr7Eu2TeRCxfx18Z75rQqLS2ZNXjIrNbFVRhbNcqGqBfO1Idd59Sz/mJ4FLt9smN1Ns8n9STjMrdGd
# DATA llz1zJLl+cUb9Er9Qp4v3p15EVftkJQX+VJE4gpYCARLDYuoT1Xt8ssFrVYLHpjt4J3sMVqSKnYbLvieF7cLreR+Olqno3U6Wqej
# DATA dTpap6N1Olqno3U6WqejdTpap6N1OlrnBdA6F9Gc+3FbARSxOgfTU8ExNYOKrtzyy7Vm0Kjfyc1Z1GN8eBiPacQhGeazMa7c9PFk
# DATA pXZHsTHfUMfYoR8wmvYHR4ZzxYhEignVqzexv3+nwljEt+LXBan4Ls6Zyynl8WCWehBs9tSL+FkVpVXP3/MqwQ/N2zKhHZmXUh4c
# DATA RIzq3KE4/Ahr/LvLQrJZhtY5UycI4wRhcoIwi4eOnTqMU4c5uzrMSiXly1SN0Z015CCkvaC4WMkBG214540lIXN9dMyuAmgoQyWD
# DATA PmQgYxUOvnoKSFA/mevm0xyyDW6EpSBB3+II8k1lfafBCa6mCZrhHCxB9Rlhs2DJGIOiToK38zfx66cBEa3gTFLsayY1welpqWyR
# DATA DLE20APAKyomwc57p8dXP2ciay5YMd0s0zeMqbaDuJ1CKBGSI5ndQl3XOI5Oqy5ZIBl4Mrtkot44Leb1NbFeCfkzXYCeMvF4qAr5
# DATA uYf+LSP9GQsxMr0feiaqY8Ly4ObRNfI6sA24SMMhzwF4eYYFYdRcs0OTKlaLZqgJ9kbS9KbgHfap8pFxONmPrNBU7vZ61Ne2ZxP4
# DATA NvAcTa4mERSa4qkW+FH+apl5pCzLzUpMVKWOxEBmHUy7npW8+8mQ3WLU9RWUWM+oa/SfMtElNZnryhPhROkiZbZMBpkdUrxmE/at
# DATA KvGhDaiBL5pSjGOeuInAiomAs/lfCpt/W9LJdVGKtHdKrEeevBXziClqibweDZG4Eav2UNsaRmvZJ89OXvL5Ulc7TV16bo/HZYBP
# DATA FgU0Lxp+skyHdCkAJVd2ekuMVORlgL83Yc9rE2HpHazqufaO18W0NobGlnLfivzHuMqYBQcBEhGNz3AqZa7MzU1wmI+yabfGK779
# DATA +L13C979R48KahyW9sLDgtJyB8RS5kUitDiGSmiolVRZqZFKwch+xmk2b9BgO27g8RTD9hqi4iPpDGTD23pY5D0rEqoS6xTdgxLo
# DATA SMmjcuw4QZSwbgSaXzTqQBF0FFH8lB5rgWovVde+XmYTeda8KutaNGe+Azkl6lpwVqxpHW0FU2SDWx0wjMSfITBSmP2ifc8G9ORI
# DATA SWKqWJa8B5pTg5jz6pjuyEKvF8aD2WQdzfKhBIOFq1U8y5fIArf7a2eDOxt8qQ2uKonzxDtPfM66W2m8Xx/9dq7TGKkznHPoiafQ
# DATA eODFVxOn2LiX8CCZFx/XLvR5+tlsDJxgyfsZ9ogfGUQL3dGddSAiM8RYbKSNjb+dicZs72ws5J7pFkjzxNe7r2rD7xGOeXPDhn5F
# DATA qgDYMuNQfcGrt4yVOJXeezrBRxHmxqs64qwne2OS0BhMDbu/9IafypjeA7V5xS0fwGRDKkWLm8WmcestvPOWfr8MRvPRUIaqMuCM
# DATA xcNv6t79sdqcyDW44GFY6VHfn1CZMfaTqtq0y3eqMaLgyWBc0FLb4NwBU5z2JdyuitaKeLwXjqhOdW1b0ETmXiaBP/e7RME23Yz9
# DATA RSU6iSDezYsH2vI6PSI/iyfTGRTVWUrcioMqYDbzuLaypDz3KZNkYCLzkzErqpgbqJJHU1ZJH/PgSRk0GOiqnlrxuaUK6paqdCu4
# DATA 9Oux34+0nZflvZh8YXdIg76e5WRsH60krkjtaT+ZDbrcLsWcHcHyw8ZzTK1EXV0KuOSxfUkW8CA5GnIQZJ+DZx1CHN6SoQeL/pOk
# DATA zQOnkpifjZiFqEJaBwQfJYdKr1ybzuG0r6P/wYTl7KneeyxuIs5uXm/RfmN2OpM1TsGE2tuMXoo6O74HPzAjNbNxgYQCZFHfzhMj
# DATA kOpHcLDTcB6N9L1dxXrM1gbXJeY9cUWr9IQing+/unHvK886IqbXMzKuQj8ajFV/JgueVl/EMvg0UCY5qMI4Cp+ghKXHRN3DmmU3
# DATA GuIF9gxLgRUoFJkPMhYercCemik7xgafm/VP1M94uCFD/MWy7T///KPPPxzdeOUHL/p/lPXR4GN0GPFoBqjq+OjC34G1y3qt9gO1
# DATA bjz3r18OgsoPytl/Pyj7fqNc/4FXvooMmKHN0et/8HL+95d/+ZcPZ0KI6FAHEnd5nEGluJHyXuQiYz+yCuLdf/cd6jV4mZPadzLo
# DATA 8hI+PVCisF4RqRSybff5sI3+/gnZh/pzkr7Coxc6/UHc9tTlB/RV3zIxD6aztvLP6Cs4koXhQH+fkenyyisfPLz34MEbD7GB+saN
# DATA G6/wGZtX1AbLnuyrZmfTDk0mu9HtXnpjl3cz4mTIDTD4blGveAtU31udQUwzmBt3XpGt1r20hHyAm+/R0aizg4cK3g2arzdvWDtQ
# DATA b7BTqIjQi1lu3djd1f6lUvQ0nu74u3demd/3mY8anyP7WD1Eb6De8XDEb84CijrIrYL3cxWZ5e/+qPCK53mfTeUUyW2ftzsUhuHT
# DATA 12c97H3069VmrfCErMxH8f4oHNy+8eidt/7mnXffvVFIp904uf3zG3SdhocbhRvjeIx/1PePPt9V2aM2pkaTCQ09v/yl3qiacoD2
# DATA BV4sl42vq7NE9hDv5U5r6ee7GAumiTpWofJfR4MffI0L6ohfgoNReP1fyOGhUpw+CnvRO2QX7eOQAm4vIb/uYyV7F3fOXfNe9crL
# DATA Lt/l0zZL06CvqLgewpDZUfGdfyPdn53amg/K+/wVVOJXXqEpNNyUHzPdaCcepWMahT+WQufJ/+5tFDGygFfQcQk2AH8osTWRYgq1
# DATA c6N4Yxc/DKLRjjxICQn8Cq7hyUlUwn4C3ka8M7nx83vF/zEs/qJcbH1cunX7PxQ/unkj/0L8NwkxlfsZEvYGin/nxjujA5z2sXoS
# DATA fubGLj+jBuI9bum5xOzqRMgtXFl2qOZPP8ZJXYppzfuRhw296p/1ceBwvehph2zdVCaSKgawNydd9Aboj0q8+2FHvRNV52Psr97Z
# DATA 3c3laUoxnYajDqoiP17wcHrAZKe6ukvVzvM3yh011VUY02iiYqev7+l4/rz8kfygb8Seb7mJDyXeeKdLxXJDPR6NDuJJMhqqveH2
# DATA fTSd68X7dO9nn+/KlTdGB3IkyE7qfCUIiz2qAR99Vq99TjebWOzqSmNljfXyueyxftlVjec8mYTT0HLAhb9isi6dRjyycyB7xWIx
# DATA 8v0FHL3lSN4gOw9PSzB8YTJ/4Wm5PHdp74basyLXsvctT9ZPR+lsjOGKZhdWNFWi8B+f9vyYUiY9Be8Y3KHXFDx/dz4xy1vrxx9Z
# DATA zfajH9GTOLV6Wsx0htvVh56zYsZZXqLhMRp11QFU015nwx0UMm4p0WSDujc+54eyxzoEZQ8/jZKvBPUNmu8bVjSWNeG/wtoSHBve
# DATA UHG8fpx0nuB0Df6hykcPTo54+lSQ+XKH6yNOMqDg0CkLTI9M/5IKEjuwqO9VtDzYMpjTMr1PLRLdEfoZXFJ65g8fNEuGYrqY9kPs
# DATA v5Lmanq/PYrsKOKL4shSpkvpcQTbJZwc/ZiFBZPJEQvbxU/3btCLR2FnhgPlZiRH501T1a6+OctAKrWPlRXDvaq5Zde75d2wa5p5
# DATA RPvME3QnSVoCIWxHh1PAlZ98/MHDn7z/7n/yfinf7j98495j/eWN/+H+uwWvnADpYcLk1NHPvS6Hlr2CuqdDiTw1tygc5mujXFMD
# DATA Jdph6RMquB1VZW5y08xeMrUTzhmteGp7lpVYogLb+XnuNvx3o8u1BN2lPIVPRXHv4qPJ9VKW63s47AXrsoS/ajQg9aOnhcWgi0VV
# DATA JTh03V/dxtPmG7/NmNPycppmF7uTZLx3DxbXsnBTvURD9uneKKH3HBYx840BkkklFCq5IkruBvdopiB3lwaIWFIVwZPa5tWh6FaD
# DATA 7zBT9ICPn/FFGdj5YD8qwFkwnU2ij2UL5d7jyUwdvNYfxfrcq5YLsm7K13fzBWm1GFWo2oiCn2q8k799s+FKhznXA65soZt1k2yJ
# DATA eTH7xKZ2Lyn2hbLo5+ujVf3YKJNMD6fTsNO34/rRYqkt+2/TPPfXZro6mZc3sDfP7w+7n/mFQCwDtqFhd46mO+qbspNvb5G31iRT
# DATA IrWQvSwHkL3E/NrDlo/BXPdA0TYZuxiNNUU0GUr50DDWifLF40k27VlP//iNn73/03ffPbXk6EmaJS17MiuvQBfXmxBw2FUzAIxE
# DATA O6oa86QIPbeeYZfuTfbZq/+Af1FFJ7f9/+y9/XJb15Uv2H/zKY4d3z6ABICfkmUosJuWmJhtWeKQlJ00xaBA4pBEDAIIDiCJTaPL
# DATA jjud3IkrmXSlpqa6qrtv6s4DyIoVK47tvIL0CvMks7729z4AqMTpnrmde9siztl7n/2x9tprrb3Wb2EsX7Ml70EHqIrQDWNSvhcW
# DATA YRTVIRE+WgOKoSwmFekfrJpLJxyGTXEbJaPMYLma9KeS8C9SMESafYhpOJMN+geBWHVD35ITf/HmmwmpnTmlBhVWaxusa8kdPLRb
# DATA CaXuSdB7qYdWysMEzqfWAIQaTxDZIeP+Bmph6e0++nEbijzUNvQDen7UGZ5m7RTXCAit2URxoAnyWyNJm01csWYz5U7z8v0nNSUO
# DATA MYr9NPsmzH7z2f9WQSC8uuzZ/9Aq+F/2v7/E/7710uI4Hy4edHqLIDokg7PRSb+3uvDyyy8TcAfnq8XLF74YwzsGvPHF64r+IFNJ
# DATA b5UD17YSoxLStrpdYAtTrIJ4TXF1Tf1Cnyb190krR9ug+tlBfLChZQR8cXsi3yDqnyfjUaerf5EOoX/l3WIrJMyHNki2hrY90rdP
# DATA jk6GnAxPP4D95hgvqffjYRc6z0xUDQGekR4IPIbuURJW5Mc87Xx6moNUTgiY73Wb16F0DepPcnBGS6QXhoR2vFEZZj/M5CoQ54YV
# DATA 0JzWTX337uB42Gpn7yLwgfpw2Bd9RME08cmFDmUlUJNyYzliThsZiComVQnGB5dU1ePD3zLckMJDJSzjDSmh6CCakkNVWlbtsZIx
# DATA ILOpWADQ4afBmgx/Y4SBMSOlS1HTStPlV7VO3szPTtFfpmTJlTTM9Nm/PnuSPPv82aNnf3z29PlHz3/+7DH8/eTZl8nzf4Q/fv/s
# DATA D8nznz578vxDePZ58vyjZ0+ffQlFvn72ByiOLz569sXzj5//Al5R7T/gz3qCegRK9twDOR6lOxz3WDtFob7EP3KRAUmfbfZtyY+u
# DATA ThvKXnJUZBPJQPTgeW6PTwe5epf18J6z2coPOx2WT9DlDM/axopS1tgm066QckzoTqLwnr6P7GOgtdyaUXNBtIDeN5wRReQHT8XE
# DATA j4Bqid1yFxyv5h+gBtkg7bFI9cSWDk+AAkqihGI3e/1SmcmiXKyn4ixGXx91x4hEE3wG3ZT9r5hSfbxeoERkCrSK19m2+UAZmtCX
# DATA QLgADc0diVb5m0dtS6N35lPU+u2btlp/c3N748bune3vu10O1GxnHPbX3HpRGVzqUpr4SN2gDg8Wd16NCDinSSkHazfu0R6kl7LB
# DATA +W5ZDFTaLI7WKUFkQxPUaoHBu/RG3RjP9p1f1f3zpcrV5Yn1vvzGvVr5sjzYP1+pXF1FPcj+tMUW/uezL2D7/w42+Y+RQXwGO/5L
# DATA YAFfJc8+JU7w7I/AEr6Gl19DQeQGjyrwDJ58CM8eJc+eYomP4e+n2oxNrJANhV2EQympSYCDSntENvH4ULsXTWbWVIpK59kupeG9
# DATA FD1G8/riIvIemVfdAG71xdagswjfSvfj87x0ZSmYhv/j2WfI+oDLPULmBwyRhwcjhTkhlgnjf4rvkCH+jCbjS5wv+Pnsq2dfAUt8
# DATA om3doKaSHdixllZSx569nHy7ITZoKl7G3yuz1gd78xRX5yl+GL//GLv5aN7uGxbPZ8HzXz7/MbJ1vXhiI7As2GR9YQs2ddS2740I
# DATA o4f+DZRzGCe/ECJwbnz0Gnq7x2ly71p9325OzdYZK/C2rTa2lC+8kL+3VHuF9eNvyb0fLO5fLpdgMy6avVdr/kMVnl4qL76RirE3
# DATA MI9zg+jG10NQp2MyJsPsnqc1VOxrtXTCHsDmFVXZW9lXlASzVp4xdH+8dWdrM/FQ5EfV0E5C9XAzP//Vsy8rhgOo3U47/xEUfoQN
# DATA QTHgDM8eIw8Q/gCNq7n+w/NPgMK+RvJEyoXfv7RmlYEMYzuZx7q8jztZjdueQqzZ6QmhTp+EGXuBJuQPsLVgyRMa1Oci7ECPn38C
# DATA Uo7dYzFEyUUDIhva3I7fxtgcD+tinO5CW18v6/ThylCQ67IJcAYnptL4i+6zoAhuRiJMWQGspRks0jKQJT6n6w8oRv82GiGHPlIv
# DATA pXAeHkq/4WE8/ziyal89/xjmhMgYj6XPiLY+4X0bP7/odLruvAMyhgl7whOJTQck+/yThEvgQ00JstzU7dhqg5ZaGvXfz3ru+hZf
# DATA YAO7uFeb/hu4gt2kL9Jzzz9Gzg4jW9/arJrNOAdByIhK6frWVnPrzvZuY3Vpeeleb3vjndvr762/u9HcWr+9cat5d/tWQ9LYkHT8
# DATA oHU/q68i7kMvdXZhampCZ5q7d97euE2XFTQIFsU3b+9ubN9ev9X82/d2mzsbN7Y3dqmI6L81Kto8yR6WVlF6d9u/19vdvruz29za
# DATA vvO97zeW7/XeWd/+uzfXbzdvbXx3/cb3m7c2b7/d3Li9/uatjZsNwpqlixpeLdRcfSkstkJkqxcLMuo3Am2rBDQ6vNFkKFIF/Lp6
# DATA 5crqlWCJ/p15p2E2TJrPf84UBhQMbeFLru8uivmA6j07BJM5b55RiES4p4kJhcWVKdIgUBQeiNBlFBK+AML5Cvr9BHnOl89/KcKg
# DATA vHmkbC0RwU/6a13xlcwNfd0VNc4n4WW5LjzNRYBWY2/fkc/x6jt+7U1X2Icanm7aRbbp3h7U2icwO6pXyPKVW2tTLttK1t3aIMuG
# DATA Oeg497PhsAM6fZoaWwijSJLpQ93c9tGzuHPIgQWEX6F9ZhUPTQ4ydCBmKwgJKWgObvizhk6v4czd5u+8g7doWiDlBvBEhjqpq/FI
# DATA v8m6pn+8FJYNTq7PicnCuQSUAzznCZP8r579mjgrPkJei6z4MzRFwFYAAQQbrarSz3/hsGrnOKZF4D7QU5m/PJwHGfFONsIr9Dwy
# DATA GTnTklCibCbVYHguJyQ0fkVyze+xcyg9eIfKVzIg/Ad+ix8Aipm4j2DDg3wBBxxWgubwtMIJe2KWJD7v4tZR3Ld5Zl6Ogi+gL7/g
# DATA c0M6EQyLT2B/AUQUV50oI+UsB4paDy1eHUTd1QWBjwVKvCbqhrYoluJ8Yy+9ub67/ub6zgaeRul+uabq2pcypbezM7LZVZLA+uh9
# DATA T9+uyoqrV9GDFtYKyfQPtHLIuokZPmEBBGU0fGhkaV5QkCyBdX6eOB03spX0Q/2p1WWteJAWaTFI5CW4/sRTnG2KT7TfFa2Itwvo
# DATA sTTBTzAQJ7N3wza7k0C5Tk4TgtY5z6uB75zMpbS6bMabtqz4W7dheNb2xbGwQQmkabrZx1GVrPLz79lyrcNInsEFK01v4Y4pHBJd
# DATA HnY7BP8Ds09/qqXhACx8Qh1WveeerXMldTCVPTMmVWMz5iT2MbzcRFNcyZ828ulKy7Uuq9io/6n+uIeW3ENwv9nhwuofpQlQTVnD
# DATA gec0mHRza50bQEX0u93+Qau7uXX/qnro9RoGp2kYqqsZE+leP1ZdCideKByhyiWgV4yMmJSgXKbpUORlG5ZJgcEitXEPhO7SJdUQ
# DATA 3w2gjxceabJ/yGBMxW3eJS2RIaHYGGR2cfywIib5ERvGQE/4gozmT6PHA73gU+C6kqMeE4v9hNQ7m0MkbJ94YlnVrAPB2fZqRmKH
# DATA hMzAi5/Q2EGYil+h/Fp0OhRwN+scUN2yOa10+4UZrdtZKMcF9LQ9QV3QOrhqybNf88n7mLr+M3rxexnr57Kqv6eVIP3lBmoYely3
# DATA N3bfu7P9ticvxaZYpevoy3jld07OlSUpXkbfWRYcD1mEbtonnifYi1Cc03EVfMnILOGFCUZklYMaLKAXViL/2PpC4DV0PnG4t7YK
# DATA RkTt0KuVSjPrC/mArP0/J6SHs3r6RF/k2q6fjslGa1EkSX1IOu/T5O2N7zfeXb91d0PZSeCB56lDmoDOf20rBWyvxBh6yq+LikHU
# DATA 2QhamDKMaM+/oku2z0jY+pqtEh+Rom4pV2KbZWsOKl6/T+dQSsjVVY2G2Z3jNubqK6anUyfYU1Phz/9d1D6ylvLUWutFT70BQO2f
# DATA aMVbedRDz+yLUxVTYS5UF6b6RTve26J8u67tliaLQi5O4+fE4n6qbEQBH2N+jGP6mocOg/plRKs12xZvypr5SWvlylV7NO3OMUYz
# DATA NpSHQE2KlI2XrXUvTDdh6fAgfg+Im+zwZNx7HzcZidHd1ulBu1VXN3qUi8GKOyhXkoPUt6dzj2oco1yi9pxxyfuT7CH/pe9qOBK1
# DATA iQOBI9V47ory3u+PQq9euTXrcrISZnkDllvJZotOzTgSvA+mM3qAV9ZYAX7iCTYwN4k7b63DzO3cfWfHcF20Mg6cW+45IkTYgsYt
# DATA l01nqJtzGUCIaMwlOd2eEKE/5j3KBAUbQR/WfBWLw120x4HREOxD7JBP+XKaJOll7uFlcvj3eqnW5D6hETR5acy8V/gU6eFld8rR
# DATA cbOXiRzElSCl9Yth/wGJgkHfbS+GMptNyBHalroLr0pgHVrVI/J9LSdJyVudMrrv9R8UX5SoawAS47HbUYmmcOUUk/rakmHouBCz
# DATA 8fOf4AnyMXCtLy12S0kZGzSDi7F7CLoFjpGieiFkDU8DZoEEru45omP5F7+XIqFxL9HQP40Ki8wr1uhoGknAVmNTXEFAr+C8N97i
# DATA NY7DrqHbhXgJjzL/oXL1zvUTkW2cglpa0SRLZiemWlvq4H5QF1NlACOXD3XJ2nUaIecDNGn5O/pu7/0eRutr2FepkXrBRTLubzd8
# DATA ErPIi0ztajHcFcBHagX4LPeNJjRp6qTj/RXOYzk+PTQyidHHKqQbWkMpHv5tgjvBV9IBnofUXW51PqQqOXwVc0cMSx1mmB3i3ojW
# DATA QPE01NCeWl5CmEv3y+V4k9ZwPQopG30tWpOOAmUowB7s2SEjMm1IZ0cd6NmQXHil6X2O/sSvEttX7homeE66JGOQbjkroesUUeWU
# DATA uhZL7HWOWCSwJmKemv5soI1jT7KIpHwRR2lpSAnhj+xx0hEePZenMWTtdN/hrqoC0xESB5mCtvucP9CXIdxhUxwvkUB1KBU82p1v
# DATA Q/3fcqAKS/5H4Fy/BaEYVOXn/2S4GJsqgZmTrgzSGaijKJoGfJx4oOaQLDq7KtbAOQXdKxDh9nRQukFkNktvHeT9LuZTsyZIaup2
# DATA F/HBwlyHBEjk/e59yhSUN4dZtzXq3M+ao74dJ4WCgFOWrlTDUCtHpK9qaWWKPP9zEYiNAyAL8Y/xhpVmlgwZeHtPyviz3+K5w1rL
# DATA I5rvx9Y1ohqs2jTErMLjcHaH6ej6JbQN2jrp+B8hOy3usCumu3O1IBTQy8ajYQuBJJgSlEUC5FqNJYMoQjj/5m4G0QSPexjiy3mU
# DATA uq2zbJgnmMk1aR2NEMe836MEsuQnel3AWjgIndFW9If0TU3MwcbwN3Viqnq1s9Zp1z5KzQt+zmEh1cJ6he/h9X5IxAZZZzHRdnV/
# DATA IxQuccT3NGpfla+5+9JaCKMGWpRFtkRaoRmtBx6CsvoUCgId9cK3gT9dc+O3aVxGH8UNd54q9KS0npxPjCVE3Tnc2Zl25eD2grxT
# DATA /ZmV14WS7SOSaJ/S7kSpVru5K5sfSRu4TX4ijiJfopnhsb7kkQuKxwX8lm/aWH3/jGxubLYkXvzEMUS4njBmsWL3ogJapHZeoEeK
# DATA VBZXUazDk8tNOzkXHM1BzrfYEU6dTL6VCKot4zIJ0FCnVyVnVz29gu0F+vx9BlHqd9satYnIacE/U2c5YUeVFBTqyezwj2hQfv5j
# DATA 1YFqoFty9L2SJ9RXxYXa7F+ZUSqkJi8ibu6les7xPs1wThkVf80phbImyobmY65XhEEd0PII+Uesrs4/G86xUzwXytRg8VIlE3k9
# DATA MJ/WXvSF7IclJ3xsi03GSOgY10JJqz5HdKIiYy1uk78JwVg4Yl6xsXSGo0bhlGkvZYVErfeW+2V/EKp8VJqxX8bVXlWCNBX+Er/x
# DATA 5+siSnA4yDk0X3ctdc/JukH5l+BsIBzvrKSCNKxAzq7BGpArJG0+VmuHpn9Uh+zbpnM6wY5EmKskTQRTUOadCU0KFiuwSf0aRvwp
# DATA XX3wpdEj5aaahOLT49AapRKCusSrN/ccSgBFffItrSIXDOAv1ATs3WHqRknHfR0nHlOGZkpt7bDLUWPKlhm+pQarDnOwpIr1oSoZ
# DATA A20zjPb41LYJ2TNJrNXqmnsZrwrOYp3z91h8fhDgsAUzdwKipmnH7uSwc9oiH+piAcvqnhT3NETViNwkTqffF5h1xDZs9ZKxGGfU
# DATA cUtM1/USUAzd7jPn7vGX242P4s3Iz+zBFUdMIdm5kUvyj9G9XnJk5Ljt+Z4VPWTtEA0AsEr+d+6H2DZtvq+s4Lfv3Nxo7uyu727o
# DATA eJjNjR3ascJECR4IT1jpjBkXGdmLmOuM5eG8TW4q4NRYiQPOp65DiR6c+2l9R+VfX1pxYhIuc9rJEazajQpjU18ev2CU+loh8fiG
# DATA xCrhRHr3MdIrBQqjo/Hse5Bw6tisHx18g2bgr5Ol/quvvmo0Yj3LdoD4dsYoEoIcnN3v9Md5svnO+nc3Ksk458QI6A/4ILPSRfdG
# DATA YvuDzTJANEyrRUa6S3407o9ayQ+BJPBgp4V8QHHhwwymdpxR9HmHUIswe1dbtFgKyxgPTLi5BCMyC6h4O4/cCffdPar0M7ekbR10
# DATA J5M06fk1QHWQUi1YTOlZ0QJRuUqgs2kf2m6r12RgSbQrN0WaL/HQKjzLGPN/eNKhNPCWK6dgjghDaDeQpJXhQH5YJsomN0kvbLMC
# DATA aw8m14TyoNIhr7ANkQosVvOggzhttKYPWsO2sSfg3W+xSZjN6hRsIsOZVi4QPP6ZXDBsg88f+HaUI8UeqUvehKS0J6B8fsyeMZ6V
# DATA iPxEjHn8FwU+hd6Nr0y2QsJyIORiSHHAhznZMzLh/AOExfrg3isRaDjbe95xLmHTIvbr6bPP+RYbjVAgUdNF0seRqRCFBRVviiCJ
# DATA De0+ByZTvne9VPKwcPTy3h1/zEv9cumN+r0a/1k+X65wsB/XnmfQyv2TnZE+ouuL+FD5mikcn6KtphmoS27BWIMa4m/oHhHhpPj1
# DATA XnB2/GbK814o8jWPPVOu029E+hbsEnJa4wt88ZhJgOeCtFtCjwbQ4wclAgVz3NJrcCRhHNTe0n5yKVkr79XXPDENGw5mBfcEv5k6
# DATA vt+IVwSq2Y+IhGW5Jd5IjwztRp+xNUkGjr4f024gr7PdHjnF7zTHAJL6CW8mxwv5MzHsP+WAdLb4KsoyWNC5u33sN1IYjsCmV8El
# DATA w0gdlWXHLyrP1+0aleAL5jbJp1OrkOWzQrkH7B4KJ3PaFGwieOe6dvbO/K+Is+SUHWCCgt07d4TfM/4Q2lXT6Yb3fbr4g6lxCmnN
# DATA 1a/qb1x/5sykXGCQdl+DpfCb8tExeUGtxZj/W1JXux3hNKhnegasQuGQLD/kgEpjX7qAX4rj3cCx2v9ENsSPODbT40/BBc4THU/o
# DATA cy7OrYD9pQQdzvbDJzssXiFUsbt5nJd89y2SGDutgUzEBbWARt7dxpLa6anZ8neL/U43Cs91LwtmOZjPf4P54SnQ3q9/oMDCT4NI
# DATA jq+JJX1M//3xs8ci41x0LgcD8qrY42Qn4pveaJiek+NecOctFOFEsiP9cYOG/OS3JmyL4gqpTeoEc/M/YEifUnDlo+e/eP7fhXmr
# DATA +VEhDVGr2x85rgUaEKkBXad/TBT7MbT0JBSjvtAxLwLw0iiIGhMX+60tCRi0wGVFUFhdUfZnborMzmtLr11Vs3J4wnRD32H/Or53
# DATA u0fIavfIa4XgVPfDWflnZ8QFRBG1Zj+lk4+cEemBNYYiu724WEwxzmvbd6ESJd6RTlxd1HVjPwpLwMZIstyv2JxPXNJm2Cz/1YrS
# DATA 9UVsNS9fCZ19GNgxA9alTJnatqUyA8jY+bkzfOpYJdCO8mwDnXy3CE2yXNa3/ySfoSiGTtM1BD16PzvLS3uXpB35xL5dpZY9HKEp
# DATA eL77ZeXLZ5vfvdsLrUhj6/XA3Wzuy/U5Do7QdBwPtNM9VXbvc74aITdUvv1DjzA25tcjvm5B57WHsmL5mOqdJsK5f05rwAdSMzcq
# DATA VROH3fhKNlIo/1WOnS3a1cj1rzX7gktzVYVSyhjU7qwqf2WW06k4Gy2neODziI3b/Vzgzxe5+aEF1WC7hXe8hNUSXeQpLjC6s7RK
# DATA 9q2v7eBiPGN4sM5KGmuO7akVp3x39/FHy9/sTjA7AGQoDGoxPuBF8+V4nH1T+wL4h7hiIvZcrZ1lA/xDDFWWp6ARqPBkTyuKy0u0
# DATA OFqHX2oED4tccQr8A36pnOS/oms1PNwJmSLBWCmYs9+iMw6Fi5oQ8ecfq6PdxkiwhMGIE0xcalObv6FmZc9s8H0auwGtiG8tKR4E
# DATA xbgBKLao8qW+lig67R1xu4hWsqOjjAyE0PmSshzOYlfzjEg3PG1MxfYe/PF7NR6S87QPa+HqG93iUdFwCbQa11Z3jwfIz5046zAE
# DATA iQsFMUhOuzjWUiR632XoUtxDBHCmk4tw7zp9c2tTk7XAS82MQ2lTm4CrmIowjQebNhqkohQy7wuoHWQi+ZIjUpDYTLSTRKpJyE0M
# DATA 1MOCEQ73nWJYLn1FfamGGdB/BwVQJF5vRSV7hooolcX4G1qMvaX92lCjFdGT6rLGL6qrMvZyWN8iNCT4NToeMpC4+vtHAofe7tBj
# DATA WFNMBoCY4CCjPCRHuVa7TU9AIMuOOu+n0dvJZ/9euHNxs/8MqB8F059SrBaszxccBaosVAnvoKe4UWiLUAAaliMwrQ/Jg/IXts70
# DATA sbUwsg57MoEYyUV/+QVqg/6glB6MO11MpEGXCNadz+5JJxcWgjgheIXQJ7g6dHGi5ADaxQNfDwf9Ll9x44mpZAWrvSHmQ816SB8M
# DATA TCx3UJhXoAc9QgjOLgbvQIM9Snyg48cQrhgOxFo4QhviH8d5fulSLODRl75MAgo8Qy11qS7KmwYlTNG+n77yiopN1iRqnzIxrmuf
# DATA H9ragZ2yrqXsLoYNkya/H+uzpAKBsgxzZbcjTqZczY2bJcM4nxSWOZzFAtW7WL0FN6DekpPDToeh8opzFR69UcZQPFFT1jI8I5zC
# DATA /8lOCL12hXOurxyHxB1Vyc3bO7vrt29sNHe/v7WBy4rcDHYIMTLG6e0z2P7hSdYed7NhOvGthvy/0kG/351BesKFWRJ25lPx50Yj
# DATA KWpC86ByQQesmYf5ENsofgl+WZuQdyF/SxF+2TlsZZ7QjvBnPHa1kGNiax/xBd7nhFP3BMTSpxIe7HhPTT98GdaWtsXlJL0e3o2E
# DATA VlcneJSvybQz7ePia1Ttv65vg10XrZAf1K3MNyRTRriLR8NdfWQ7RGzsZ5Z8iTUcaxk+mNtUNlvw/DomeD6JY9LQNfMXEqM/Q7ie
# DATA wrpnsf8ZjJxVscNui3Ux54tTWQPMqK5nM3TKEysvYnvoJQLCiYst0+fosaOxKDBDK4oivJs3V7u/xbWJAFdcVwT+pWjFdDn4lZJ6
# DATA 8OaPgfkuSPEe1Z+701hPiN/EDv+JG0jhKsek5dpYpjp+ChldQzlwhNd7DbaGVxLbNtrYI2WeTX/lff3SmBAbdgEr81RE7rZ8kAne
# DATA DtHVg4tHu+YuFrsLpUQ2KCy4xYyekU6MvbOgLX/LF9TY0tK9p3ea3s+8fqeo32uTqv57bVJd0z9W4cW111oH+84T9fcy+8npj8XZ
# DATA DKN6TIX5DAMjHiUXOx+eEPt/xI4RP0U8FOUKYPDUPwkiJPYKFgAFYTMsO3TiXHtK1JNljN7R5v+67zdKsgR7borFSWjQzfSiAzrR
# DATA CUr/DZXZskaGKWPK4gxR6OBVV3YWFe0LT3hU2C3ZtVhK/qy4Z/WO8byKboWJ8sWaacUnS7iC0tWQKPQzCOoovAmxgHhJ0Yz54ttu
# DATA m4z+eG2yy39cnfydOOjfU7HN1C1Ucj0AcJ2MJ7RnR8JZVViWHzDtR33Fg70KnmJdjn8NPm9iWgNYZdNxDxLJPdIdsKOv8UTR9gxy
# DATA BItd5NThPADd+VM6HtTxQftK7K8Gk7patQN8QiihwhU23UdfGTu3Uh4xSLsTHwQQ5gbn476kGYk5DKIjoSFJ/OV5OxEwCUVw6ne5
# DATA D7k2pydeYaTMH9F5B2/ZCo/cuBU7vHLETs4KBypZJXko+0VVAl9p97JBz8hhAFApRmzvK64xu/BlBIB1ngn6mgNoyKlLhKUvbMv2
# DATA lGtr20l97xJ3zHBdkBkumcEK16V7pTD80vJbD6KPdPbV4osEEz8RYgDhjpAmZgTguNhAyp/BuxlhTwdxkZRrfr77x0lVZ/BvJW/A
# DATA Yz6HpyyA+Is9xuKGSThBiARRrwO6Tzujoi0p1x9NF2Ro+i5+0S0xT6wFteFFWagL50jgWkBA9bnjZuOkwzfVQbRmGOTBnbJu+umB
# DATA uennn/OzplnX+48192KouULqcFB1jFs6TZTrkD77Dr3Qf9zOwBO6jpsShrg8FqWjzVXMKxObI/+Q2CdUamN6k1s4R572le31tNUD
# DATA CbydoNnDyhsnTvv8EXRdxGTm+K9yI7ddw2OS+5wegxdCJldUI79AgMDk7RdxYrMEbX50EQzzv+DOFYu7AiwTodu9izUHlKLOgrtW
# DATA i4my6/lj8rJlDDX2NJ7CMqfPGu8qrZ9gA6EzniWYxKT3IAe37XLnu5l5R7LjbLvvCL6qlQt4pyNQMjnYCy4EKnG+BW82ncQ6Ebtj
# DATA 5mVzbERYbf8buuCIAOYD36G9NIlxPuUAoDDhM2w+a2IgV5PZkwrkKkmwCzKrC4Xeu0hj/I8DM9Yz8OH4Db0h1Pdc/BTZDH7UHsvc
# DATA 3BsOwJdmTIxpEURSuOW5zCwJVpUycve+AU9Ssvr8QZtBNJ0OoaNZicRs+gBUPkKQGfoslCALdOCb7HAQZDoH6wwQiUCjciUTl48G
# DATA g44Md+r2VMtqux7vFwlXISHOFzr6v2rYaDHNcNioGLdbRA/dDG+K+w96mLKx1xrkJ/1RePltYz6n9/vd8ak6bow71ehsgCam9KDT
# DATA a9N1GXe6bucbxIt+Xqd64g5NhLYXCl1nfmuqokT4Qra4xPW0rbvsRzvgUjmiybpHorZFjv+YuGwjGgbvqYl+kDoPbx5GY3Zy2eLS
# DATA Gk30T7WU+x2J4Qryr7J1ZClMUv6ljsHmmLOAqiAo5Us5zLpZK88kZ3V9YabjpQcu+3qythRYGrVu3QPCHXYOtUMo7OH+/YzzSAJh
# DATA s+FeuuC7gU7PPPPaxESu0U8dvSbfLBf3SsWbcYSZji2Tik50mWv7wmqXk9JSpZxcSkprSVUUP3heDiaa7lJKdnDlzBhOP2wzGEIq
# DATA ni4VMxjtmKL8ZAJPowXXVcnBdh61jgmRVNqoDS1w53rqCbcKQxk9mjiZFVSvh0DK0ljQVUMNs9dxoRAxNS3R7bO0dRnaKkMT1dL9
# DATA 4HH5DXrxRr112r669kFreHp1DR7SOXHsgTKZ2VHIoxok39iLKhbWavDSX//xgIGIS6ZxNxuueW6n/iulxyeHw1qnb/JILbJXl/4V
# DATA 0pocG00BUDfenFqc0p82AyWUioZPsDEfCQOJS4uhux26sC14PjPnxuNM+6DRH9XBsP/wzPtZZaV+aDuoWe5toaub8XBjp7dJQI0G
# DATA TWxurxp0sKBo1PkcMeIOOJZnu4MpQ21HXTfo4ttFbJ3m3xGMj6FC8KbYSEpiLld2c0VGWorCV/Svey1mF4v0IdaxSrS30ZLep/Cc
# DATA AonG6aXTt4m9aWyVmkeMGTrwD9ZBObOLTKJsk1aODnr+CZj7kAYsKZnYafktx5MFdJA3SmUn6XTTgqMNT1q3XTtTR9Pk8y6up7+v
# DATA jmqD/qElbqsDgiRixF7rIwHKyEVCuac7wGsjgu6JnmdjyNU9ibyzpzAO2SBHwvB9Accwfv0Pq4ZeZZb8jFXWFuUmAq9wB1UY9yKX
# DATA C++hbArz/QD9sStx3W5LX4BZqlMwMbGKulSqBRPDzQedXg/vo6MkJazdTKvD2OWAn+PkKhikxHntxfAbVM/25xmtfjNfXKy9xn4s
# DATA PBQsjIfHagrs2H5TCK1cKo7ttd1D1NOyOgJlGKCuMGZ40LDT687sEz03oQ88dvuIn4RWPPpyPeKwPhfBFH61HKGii1PS9C3D/fOj
# DATA rOaknCP2ZWN+7WRMtCyabfQE70Yy4klWQN/V1njQckUufCvulyvSki1FwFhr7I5QU3ac3IkDj3sdqdvbsu8eGmnPlI2ENCWKMlSE
# DATA uEcd8QRm3pL6hHkuVFB3Z2WTSQPOcpGw6tL1SSiUzhFfMRe5xjrgTOyF6NLrC/W+S9vYXoP+8JgSlRj6qrEW5oK6TCd13XYnoqir
# DATA l+XQ7d3fIhfaHhzyWTFoZSdAQL2KuMkrpRyZnzMxpXAYlUAKCYWp1EFH4Yw4AoLyhFwqH4Hcx0YIV0AshYOqBJJNKKy533O9Eyhm
# DATA /wv6IslSRVGvPEMeXWhPg1kWFfk3wOlSLfg+r+r56zKWMEhq2OrAitzlz77LXyUsZXF9dfFkbB9tlc0es7b9d3Y0rsddXR9RPZ4C
# DATA qFgR5yS6XFJvmVI8dwMFYWxfAGsvI/+ORSMw6emqmIuamElq6m1M7HJk8c9+NYKLZepqWzAyVbtJ1UVTEoTOEwfv+mLwvoWY8i0V
# DATA Nhm3mkZRC8QDnmELvgFUgtRz4LgQ+gJ3LsDyiPpZaLygbrfkufcEXg4zYfXRPSeIYX3+C4xkU8nkDcYsv7FQmMyFjxBbEZqC51hS
# DATA vxAmqX2VTsldvkk/TUJhRJgGBvVWkXKc1I6vC8Y5nFcHZ0nWGnY7JGMJL875jM5abau5PqE9DkCHb40EwbEDjXdOM6h1itJxftJq
# DATA 9x+4eLO1EGbB9Rtd/I/0Gl2c4TOq+/yf0mV0DprTAxCnUbMIns/oYsxj1IUltaFJxIXU3Q01FSDstlWPwO668AYxN616AN1g1Ap7
# DATA I4lPcr8HOljXz/AQIw3HWqAquv0x7RX3iJc/bD9hBkwo3nhQe5BK7LRi5TpQcSmaKWM8igTk/k77CVpB1V87udp+yc8uRhV6fC+M
# DATA 9CIMPXLR7QoMkcRQlu/iFIAHdSC6TrHBUzxDQiQhu6j92BQ2DcRa/UsCR8jxjoegYoDFAGKuZYCH4rohRVGdmHS+tjBxiuFTpgBB
# DATA uBGAT9wB+LJfPQoP4Yh3UU8I4tBTS3h4IpbCbjS48FOxRG/+x6JlvM+VzE4rMkpbsBXcUkxWNn31Ez/HMJq0Z9Ql2nkKo+mF8odM
# DATA yR3ieZQrJ74pLO06gX9x3jg4/z6Hp79X8XNfswzmAWnSI4OU6yT98D2Ge+3sYUVLghldDbY0QvVM2JxYNpzXk2uXMAcO/WeKY7iB
# DATA jSKX76fPf6ZywH7KY4UHbvpacsHBy5sISo7KnVF3e1lJVDqKehKmzJAMdTgJWPKUb1SW+leXliaFA/dQO6BPyiRKKN7elNig3pWE
# DATA vSkagQN+OeJHHM2pUVHpqYpTTdgRL7Tk2r4BLdlOE4pMZ7umHInriTQ4meZKYUuiTXUuGUA6PpesTKCEnw7ibsNJlTGT5ykHrti1
# DATA BnlRWjcBdcMUrEuKesyRD+9Ldfyc/MWk4ESLFXhTGll+Q7Nk0M5Qms8T5DUJpvc6U1opo5G3hmhspJypjOZOjVpt4ezXkg1KIIbC
# DATA AlTLCfSdPMG6bYG0HiBgB31EJAry6B7V4jDrobw1y7vd3gtxOVQQtP8sGpevbfmyqkL8LwclQqj/+f3ztSz1Z/NPinv9WyHGkv5r
# DATA g/4BanPSpjuJr+wdFm/W3XcWI0CjmNLDeyMPRMgSW2yYArJoMIyBOyw2abU7OWm/JQvb3rJtaoYimPZK2kVittHs9X1B/HrBiumK
# DATA 3CGIPDn7CkGb/D030AvdPGiexB8V44qUCY74fwkzhBPEqeeFLqFiMv/kke9AanthUHAq/tgkti+Sl3+hrS7U1SbupZL8kBOgP3yf
# DATA QatdY+H81yc1aQItfAbBKWoRlJKOOVB3QHqQLqYFvvxW1vuEZo5hlZ4WJvkqlJiqVXPMFSCg4oN9fc0tD0QunXNe+DBo8pnpQ1tV
# DATA /A/j1iqpyVhMBtYU+pnGifs6Jkt+bAFRc+BK2Tf0TU9W7kwxQfM6YLNPEssEOHuKI6YUxtWIQ/LOl8tZxlsAl6G2on5to+PGbUrK
# DATA EBQO1m4aU06Ytq4H8rkNbYxK54e0n39uBc5IAgjPGkq2SafH/IXm2xvfj2yD/xn/8BM2NWNuW/4kqJF2O45l4Jyggk5bAgtgi0EW
# DATA 1w7kQKFM9k9mHlpXbMWDCfDclAXz1nEFqCfa6c4og+yWzH/vpZttEMLchh39uw5bhtvYJ6l/NGxZSAF7+5Mp2a/r7hmPmn1nqz/k
# DATA sJsB/GEAmMj9fevONkFEr8D/UtfPlRqQkxC60Mthn51qZ6n4kSiOrI6LVMUFN2CEkTTVnohRgBJb3PyTzk8BZb/QKWj5mwg6SrG/
# DATA iYfEHsZLzQVpWAieLswo9ZQOFoe1D2MM6irmDSNqMXof4s/z0uF8M1mePXF1l/mV4yBf5I/h+mFMioHZpsKxlWLslOG9AnLDx4G4
# DATA XJriAFp+UeAtjxdHQAzD3sVqTEM1DNyVXhSpMoqD9g3hVP5H+f++KOyoztTiCrhhzm22x36BHgb6mvBXz35dSQRjLWr2dOCdvgHo
# DATA QPFdpo3uOm0V4e8ZlauvPSsL9leJWp8Tr89yAdeu61WnvHls1bR0Vaiv+V1hnwgC0GWP07H+3LILBaSixHjG5DNdqb/AZpwJaHqB
# DATA 7R8//BnmeyqlG7+VKbKqY4gY9kcgCLHfImyyumpiD35wwDL8wVeulmRGCoa8kAqT4rb3LGGEeCQq4yisSNVigaUcs9+EeNaRzRIF
# DATA x5wZubxHd981KzymkSLrQyeZBtoRzJgKSu5HP2gjNkVaR3OWXghS1fgO/oh29IiZbLzT+xcYoLq/w4VTA2K3DFnnivHS0P1Rp7Na
# DATA cZGEoOGY4Yqub6XmBef+/NIleFRJLl3SLUzClOoVZzs6CFpQuwR9HXTJz/8EjhAWOfCvJtKbK6rmRkpVZfFuuI87q6SeqNvPPH/A
# DATA CccZfS+vMXbZSfawtLpSXtBJEUjuiuH1eTWAxLfu7Ox+d3tjp7m1vrPz3p3tm2T55w950RNW4bs7G9sURGGdlvrlzTfdV34rHrjg
# DATA kXXO1hcX1Y/6uerG5G8M924f1K+sra4sFrf+ne07t3ebG7dvNm/eeWd9E8P305PRaJBD20hqZkXSrfXbG7dMMf3Gb3Ln7pvNrbtv
# DATA 3tq8YQo7EtZ42M1LzqqalcettXetjlrWW+9t3oSerb95awN6t/Gd9bu3cGlA/Bhn4UDe2djd3rxh5rrVPu2Qk4l6gSsWXdmVtXLQ
# DATA 2nsbb751587bQhDNtzbWb1KzUboQSz1sVIxcFGLWIrS7RZngQul50BqNsmGPAvB+gBM/zGoET53hzi9T1FyjdumV1BXoVN5IqV6h
# DATA XuBtZO0dj41K97DK+MCUl8R+zXoSMBjV2FG3dZw3qMkpiW2p/csNAliFFkJ2dZle2cwBqwgzIAQI5AU8wRTxeZApzzz+obRleeUG
# DATA QFJiJAX/6udKwt8vp/eG93qI+/ryhfz9CLBUGzyuo3uPpIkSo6g5YSW7lA3JjkDt+AffMYpI59zpDFpneKMNg8NriBr+jbdaeXZ1
# DATA rXZwdU1u2dS0KDwojjRyPKgjWeGkbTpp3y+78Dnybu99ERjEQ6t1IxuOtrJT3Dk/fDDaGh8A335boOqhJ9Zr/Alv8JePpMvusO/i
# DATA urMXrHPpUDIvKsnu2YD/DFbFntjP0OQnDpAEXqxyLz6izAJsEjTIco8QSgYhYz8iT+MfP3tKxmq22xKE09N4wlOhzKOXtWDTOGd6
# DATA m9zrmQ410nNBdAWafhloeGfj1nd2djfWbzXf2t3d2qGasKSvra2tLlBT6zfegfbWd9+Cp+ni/dZwsds5WNSa7GLr8DSrPsgOhv3+
# DATA KF24/d3N299r3l6HOm+t71AdupAckk09p8vP5sEY1H65/b6yvHIdqBv2l7WfSH3DexzQ3dolN8IVQdRwEavZIfwzTNN0AWhoL6nu
# DATA JJHeDce9RWqtlvcP30/2r+OdIcOf4APgiI1XXinB+Z4soh6x2MtGi+Ne56HepC/xFdBRkv63HBnEy6+8IhVfTj5I4GgaJNWNH8HM
# DATA 0Ff2avv49pVXUutD1PnTpFqd3UGxdS/A/88eZofJorhzkVhGPpK1/CSh8kn1GGFBs9M+KBZHR9fTBZiKfXsWcWWalFa85APRaKvc
# DATA sOQ5P6OPmrOkyMFBK4f/euSAj4f91EDiIEIGI+JI3eCz8jx0uQ6+qqZffgfoHyX1IshKZNWgy5M4z/yUHEDQ4+MR6ukxH2ncD9Wl
# DATA Zc1BFSSatH/6PjZPLgxL/VevXKkk1BU3lfppNmoh9B2MWNVjVwc1PtgPcKANS300/QK3yxh6mDRjVRndIhC3+CVQNEkBx0I8DXYR
# DATA 7TmxtLIy76DFoIC3a4+88cODGTNweAKfLNHg1SXng1ZnxCRAolhJRcF2TrP+eNRYWZKO4XFox3A6GbUJXQPkjHcI74htY3AstFtd
# DATA UFEtozQ1ol0w8YAVM7VqgG3VFkS0942se4Q+xV0qRx+KccOCD8aKuveeWDoKvBQqAFbHb9ITjdkDp1bnCBWQbEqeQkIUgZL5IvoS
# DATA HJ5AA7UBnG7atm9aCXYSdnUp+bZTxvNQ+nYjWV5dXnp1Ze6tZLsqhecYU9ZO1aCH6ThfyqqCthmrN8b3RUz4WetIBEKVe7yK/3tz
# DATA Aw6f5MbG9u7mdzZvrO9u0NPapTfoX9AUgndpRX2SJM8dZ/3wM8GAfxMOJxiMWOqsS0J1jfVwoKwfeA7CQVATp6Y879a2Nt5p4rCb
# DATA oz4oDdv0dwk7AYpFuVxrd46zXE0B9ZrEYqwJ5zn6NAi4T1NewqlGzgPI5K3pLDst1AR1jETl5ANu792N7c3vfL/5vStLrwGrhykD
# DATA Ir/xFuhDTk3QUjqn41MrAznW3b21I1FE+Of95eaKBMi02kBzSMTIDGpwavVH6PJbwvNF+ANzlxO8QWYGgWwwKP5t3ZgbYiWyNloT
# DATA sPJe3UNZHcUcdBAeQyQBNY0wvh76IvV7pVK6vPJqbQn+33KqJXvDzmAGSiuI3/GwVFuu6G5V/S5jRvFWDrLlgwI/G+yEmtYHw9ag
# DATA yT0qQQ2+wwD5STGNhlY4sU0Q5sbDIuOHOWMcWuMqyAcHWTYkMjvo9FpDoIL+8FQEdE1veOwowi3+jJsZhIFpP0SnYgciEJ0yMITu
# DATA pyqnk432C+RSZXZBOT8+SsuFX1NDyDM8Fbqlo/S7G7vABHEnLi7XllFhegumqZ6cq9ma4LMbemnryWEX/axQs4L/w8SXpK6Uy9Nm
# DATA cmVpCZlhhwzn3AVgwvdLIMSqS47y3vI+0uja0tL02eLDhMGLHM1Qa6qic9zZEYXDVj420QfT1z6MZpbnjjumexLRZkASzbtZNijV
# DATA VkwQkVuQF9Rlb3YeeVnNDwni/w+JBT78FeckRgUHA/x2b2yRXxTK7bUfghhLAEnAmCr8yXJZkr78URICIJP9RKV9CTkuXov8jrN+
# DATA obhC4m6V74KUJKJUCLyLLBlbUN5B5y/4prhZXcL9JWJAc3Q4IOonfzORN5rdfn+AnmQcOlhJULBp4s0QHr9OPOEsu96omzdb7fYw
# DATA y3P2ZUlR06jP1lqAryZ0l9VEW2X/sN81kXh6QPGENa4BQhd29O/IYFmalrqzxCJNKkcUMoqrlZzHqkyU33bgDGNdgKmYuJ+SKPGl
# DATA f7p+7dx2OVOqDM7QjyVi2kt1pQLjFALxHaV7dTgWnKeOeBjMA6oazhTr0FqHbKxN6HZJhMUjc5DUC6aG+qLppEuwf6g+y4Y5Sjn/
# DATA ED0+lw9MrqNKioefPCCnWLsDKjyVJYMLtKzr8PEz54fY+K0tgor+TcqdGrIA0JJTq/zxuEXG7iNQYNV9/Cv4Bo8ew8DLyfm5UlzX
# DATA VpavJxPtNAHFcVdynX+4lPzg3O7IBL73RqnOTrPlN16JNYRmBJbSeWPT/Gglzd7yjt9ASBpGEIF9c21pSgIV0q4kHvapNt89Sigz
# DATA yhNMYOhkEZKo2U9EwuZtoc5Za0u0xqOT/rAzOrPmn0Ra3au1tVW+9jlKzezqTZFaGoueiyGuDVMCTN6CRTBqp11b8inGLkXbrqCI
# DATA yDdkmM7JlGGbKNbW1q4vwAItzPh67HNO+zQPZryF3z43NDmhJvt8+5P8Q/KDxXu1B1m3WyVsKLZ8gbLV7Wa942zRxel+RfWUb9CB
# DATA MZ+79hPpgbM9zwYZ2ZYXYbd0elaBTt46wBAIVtygp9bLEQpu5Nj4ynjYSRprS2v8UvaHHsCiRferS9cSdVtyrklm8sow+9E4Q3vD
# DATA sEP7Amfe7A2GPPRMfJcNoVxOXDo5DxkPzSnwOn2U5QnpCbUV+XdVVgaKDDPyxj0Bdguy6/uZHvYMkoE97ZHMud+BAprwFx97Yavg
# DATA kbMaWna1btN/q2YTrxUKag+Gnfvw2q07Y3pw7VZmzgeS3eI4Hy7C9A0zFikWT0anXX4P696nYB5TJUORskn490BHySL8p2ZVaLeb
# DATA J6DlwKR+r3qDNecq2sGrd/g6DCSQvNc5Okpa3QetszyotY04jsNsWN3qdzuHZ2iA7ByOJMCo+uAk61UPh/08lydOM5qOf/APyeJD
# DATA nAB04l+099lht4MYIqCQNQ/67TO2XiyZrXI8HBw22ZzAKhzsg6Xce49KxbT3KF3TX7B1pglw1EUS4OLbEUZx716t9MZLFkuho6md
# DATA 9c4w/PJ6fAd7+x3/s8i7XjYs7teFBb703Nx692rz9sbue3e238YzTXex2Rncv9rM8G41T+3CN+7c/s7md/Fimb6dtoE6yek0PRh2
# DATA 2ozKl/WIHUETa/BCBGPrKWZfJ0HabqLZH1D2q3Pb9a+XjdAlpsZt145hq8CKky1TNZT2WqN0Ik1p4J9z158Oy1ZlNFBlGSu4Ga9o
# DATA vKIPKL9T+3IfU1Zh/9sV5a9rh13M4VkqQ7EcPW3AZfWW/SILoFtVoQBHjgWHza37V+ucXI3DHNRd0lPOkkypqyWJi+Qf0N7W7Hjm
# DATA uYBCDyJkgg6o0hErZhaN2xwBoV7uhXX3PcCq/kB5i6r6bH61KSKSfLYUK42EJyTIeZvkBzmiOeVt8tQIRwbU0v7flLpXTV2k5UjR
# DATA hyhdtro8Avcd5X+md7FPeuOb7S5qkzcPfjmNNSzzHXjYztxmFd5m3Db+9Se0rqcQGHEO4gTGIrP35VgtHf0ZnRkVLUQps51ZUjmq
# DATA pMDlJG2iTSEkQs5WNbtYNNRB9thTSgbCM16V/fN0tvpq27MKItqf6BDdIsy+WHoMnd6wKD0G7ppvwgd5NpKb81UhBaIs33+ZXNKI
# DATA xRY5zfLk22142pCnCfE8W0YjRDIqCDsRP/knZJXCm/jnPxEAKoKomuVCC6pkCz1KfaxfzdfLBdmzVcWoi6DVKvtDkg5p+UGqAg57
# DATA 1LUspdO0BE1Nir+SyomU8rcmfshQtOfeaXSRE0kuGcMkuiaIz526KInkZ/nhKARalsfBERJx3eSShX6a5gOUyZyi1MNE5iqnhZQO
# DATA 3GjRk8UL6AX6uEfs+x4Fut2r1S7fqyl9Tlgv+UmRTWk0VBj4yCWX0pgFOXTNku4o36zytO3FO0hWQjIg6dGH3uWUJ85PPKx90RUi
# DATA kJ3xKNhKur9KGLDIOnQns2YTtwCGOwacO25YD7ZsKIScTwhySPUjt2APadnlTcxxuaNsKs4hqJ7DIi6FtdQxW1T7+EFzegPhnlTl
# DATA EQ9rRGSvG/92shTJHOz3wVQMegcNxGf2Anv996Y/hTF46jiNyUY8PXtmYtFXFy/Yliu65SnV7Bm1avpDDVtQBMmO6HqdppClYaTR
# DATA OVPngqMEqCpGBwi+H5OpCcJDDaueLKGriDVQeDJZcJyiI0K9OFKr78w41kMvSb1jMZggIkwtROg2/rEoRbEkhcmegawe0QUA3R6R
# DATA cRSkqI/4rokgAwnBRZ3kMZYV5r7ZM+c0Tqfq2ELRmRNbvXDQFU8bDLToshW+Ol3R0u5LeIQ40xWvVyoQQkTaI6ZrBb+F4mON/Xmd
# DATA 00KPetoay9o6HTcdUHTGinHdS8/NkSieyOQ43IcqOyZ26XaOT0ZKNajIcdVE81ZDguHJeQ+ekwMf1lvEHmBgBrvIEeCDKpyNDsWx
# DATA bpHfCrCSTAV2oD8eDcajUmt4PMaQATsQPPAjkAAkDseTH7XhuGdqI8DZAEaZNblduWVEU6/6U1wKlq9Yrsr+BbDV/C6X33g4wIzh
# DATA M2Qzs6vwVvYTV2LmjYYqku4uOpy4EHkyJlopvCf/Br+nEuPIN/NRG8ZZQ0PhoFRe0AvENFAiPfuohRHSKEUFiVstUkkWE10a/obi
# DATA vuzrYn5OGWM8wpa/RUMzHwL9syZu5eEYNTQReze5oxR5Mhxo6oiPSlQUfCr1XeQRaavLwJNy7JSjFqWIREjpH3/Cd/jPnlxXI2Op
# DATA z8mfaVTZB61hm+1D0mP1dfNObXhYULoAt/zGZb/tpZ0BOff+kP5LdgkqTrGAJ/0H9nCUZ59ub4/+oongv5Dz8UtKkzJW3n/t7L44
# DATA WVoPKfcZND9GIMJcHAL1LwdHghstNM/Zk1dELDIIbsoyCHgdt24b9dI2+N0eDWPfJ+Li7LK1+t9UMR/S8hVMaaXbe3HF7vcJnc0/
# DATA Jg+Nf0TZ7vlH0YEpS8GcpFzUoQJKDTsB0z6lG9aaa3+KMm+YYQtm5jUmDYum2eDGKlo4htYh8ukm1OUBrKTFM7q9XqU8qh8+/xmh
# DATA /v7YN3D0Mrb2kbZYC3mJ/lhjxShgnyU36Tiz+jzfpk3Ex76SiDcfTQNsQz4eUwveC/djFR3EWii/pufntR26daqJu99kgmhgpZVr
# DATA FRRQl8pBaJIfMW9/REKTg+/Blh+OuN1KsrqKirjNxKxcXoref3D/jdK99uXyvZr9D7QmHEYGHOaX4LYww42bwY2e146BaAYoLaFv
# DATA l8xV0SpXKZ802w795ZV12sCruCxZuXYZfZkUmNRKbXW1tnzZGOct2SV2Lon3v8NI7SrW0eIMV4QetggOro5wB+Zs7SYreTH5Svd1
# DATA pWBHXk9ur+8Kzf0W6RxNAuS9xRIA/FIiGQldU8gz0tkjEHYewLFSVfmdmEf3jmQI8X1bPBxVMZH2Amvj52oI8PCJawh5ouHLL7Tp
# DATA xEEsijQ1xVit6+I5pw9Ls4FEpsY/u3lkr97G++0JYtCTVQvdVHMLdEqs0PSB6J1P7KiOfr3Ty9FXNOWcD3BE21AOGnzFtewXZDsp
# DATA ujySu+Y5Lo5u8sXRjOuiDdL+kCLcG5/Zl0W6pn/PFBbdnHohdJEMLPLjBZpRy0TNFNDY/5cvlKZIMoVXAs4VD/urPqE4vce4dan4
# DATA UzyxNRzHCwArX0+c5i3GoO8eVNoLBqpHfEKlAPsZ5XCKTe7PeFYzmhIBtMAoIbxIEcUcxPLxqI+zx2ds/+goLbhoJlaIEt+X5CkC
# DATA R2hPzQLUotBG4oYfoxyC4Y0/tjHnPyMnt0ikogcjFAMXlhAXJ7N0Jbk0PfnW3n7ZivWhMePhgAOsh5rXfC4B4trgY3RHo2EjFot4
# DATA vRfoh/ZKjjSnzAQ37CwHEZdxbUbQgauV5O3sjJ3IMZaAfH8c90Yzib00FicbfhKduksZN+newGT8xbCKwFgb3fpnQGSf0jWDnsnr
# DATA STHSeXxHMbKrTpPJc97KOU7lG+ljagPe90Yl+RwK7ck67J/6dDg8vmD27iWf/xwdZjmM54yMIdDFgIriPinMUo6AvZ2UYkCj+ipd
# DATA I63pEJNUR7s00tWlpSW+dn941tDISxTjx17uVNqHuijAafMekyM+fGGZvkB7AVh/kxAQlL89BwTrp7wT6CE531IAZqqdsVP7HTe/
# DATA traqnnZ6B/1xry0vrvGbS3YV39tfxzLGXf47R15XDJu1u2THL8ZDM5F+HwtlSAid4b5uaJkdiul833HeL7lZXxnSh66HnO6+1JjR
# DATA uV+TNxHFqHPuB8sHmazumBbCc0ue82jwr/Ix68TsoTqL8eccatQf+5saSiHgkttnL/ZV3xJY2y+yYoVdikQqmuxMn1H6tCdsVfmz
# DATA dNd0TaPV7FEcSixRk8RA+fs3snPDrDiY0Yk/wSmdVqNu9xKb8vznyfrWZsVZn6eIjsGopo+S7w1bZwa44StJ5CRBKQTbYEGTTt+F
# DATA UXSFgixwc4bQiE5q8hdYqrWmR2dj2ouf6KDnSP/DrXVtaWpvTWeh4DwdK4h5mJPQmOALCU+PjFMtWIgrs2OY/sKTX0ue/bOfbMnx
# DATA HZO4DqRUvR1rVrYv96yMpPn2EYFV7hX6KmZaA6WvuX7znc3bLu7LfPzO5G+JCPgGHDvAefDwrovxtouBc7r942O2SZxbvslon2AI
# DATA ZdRpBgr79hx0iIdVdAPHQqtLBP+Cj6goPLqSio812gX7KtU58LAhekil414XtcN81B8MsjZZV/jzmHqU/woQmApdlFV+BUGkbNtQ
# DATA wpOgmXG3c9oRh+leX/p7nub9I+zZ8tLatSuvXoUOnbSGbfNgMpnMhxAN+oVyduKhixTYEFkw691n7HlC3DZLuphgrOz9tLwfte9S
# DATA OGdjz4l3k8CiOkmS8Wr3+93xKWYMEPTNKgdAs2s9OtMbUE5G9c/ri7DKizCKRXlQ0HI7wwC8vNnvNWzQyPaBeKL32gSOR2nlJQvt
# DATA CWzQ0clZOnHwJBkMdHalSbQb/PrwJAPR8jwdAYUh+nJ6452b1Z23Nm7dIiP4eNhNqkf5DkV31BcX0e+/i0I5Tt3yIrdBOTfoTgDm
# DATA hHzdl8jgJzfIRNQ5Q2GOhh1Ceb7KEuhw1Bxkw06/zXsht4ExQ54SoFIixtIAA/4YuzDVDMS6g0IsEoSAipOWBoCrL79WQ5H/BYmM
# DATA PTtOTim+o5FeWV45PeDWFMQfzPHu3+Ew7+7ewHU09KV6aKI2LPTXKZ+bZwEHx81Ojkb3s6R6N3nllXMHR2+SVNvOw5tvToLFXJ21
# DATA litLk7IToZcXzDXvGNk49ddqK7WVaqs76PSyv2EggHorW1prXVlaWc2utQ/bh0dXW1n26tqVtZXD1uq1bDm7AvzktYNW+9q1a9mr
# DATA BytHB6+9driyunJwtXV19WBlGa/K5t23RRMrtzFWfbpTkssf2Hb4F//iSFq8WmEIL34KvPw0OwWaqQ4ooojfZbAlR/oSCYN0uF/4
# DATA 2+ua/ENxOn5x2C10YLz66qv8Crkb/rVUOKBiMjHQwtXDLgHdVvM5+jPAw+ZPoxILgdxigVAKptRhccQU1QaJMj/617G4h2q+57lr
# DATA v2cBrhhCsbgmxdiqKHb/ReB8FqnaUCIFOkYFrxFS+NpSBUNjJ4WIzko2tBUHvhxn59cvRHzSeG8xtYEeavmOId0c+espy4ppFO83
# DATA 37MRjgNn/f04LwjXKKRelloa55cucd09JccQ7RWGDdRjMQORI3AKp7frK66PkuER5xBy3sf2XUzkCFYYpY/l6LaNCwgvdtBP3/2k
# DATA zRByXRrnHulRhpfYL8vxb8aDfV9UIUUiB7xcriHCXGnYeF35SmUPO6PSsNZ//42l+nK5XDukO/FS2SsBr4r4l8NlrsziMssrEcFi
# DATA xRUs5IRA3oNbHHNHebl1FcOxGKTh1lq4m3gOaQ/ZCZftkfWCvcJvC3YFv62v1JaXa6/J0RhIEd+9c3PjzbvfxYGdjrujDt6rI0zI
# DATA EkoVQnnpNQxAx94C+6izUVH9uThuD6aJFXEpONgjN7CrnCGGcPfIhZH6v6hfIRhfRWakipNaX8T/mmfik7nI/9q3EdbHVSKvc6sh
# DATA yvjlNeNnAdMBkuccqGWyniR25jD1J641fxDzxvFflhMzpilhiBS1hJFVZ5v83r7lDkLpOaxdHEka7BSiLTm3TmQHJjVSPLVeXIYV
# DATA WbrhyNHaEmM0exljZQpxgPCgyCIaiZxWkqAOKK+5U6l/vJiPB7g6hKQf63LIufE+ahHnQUlfsW4I2yuofdgfZjpFQ6w6rqNbaj8u
# DATA 2pAxFNcwRkf7gbHLt57SWcCwPdb7cqgFKbrdV+AuwcgIiq94SUbdHPdq0QFvgRkVcS56W1+urS4D8zKsK0afC9PE7hjY6jRKY0wi
# DATA 9qw2fIhhBchfrb0ofndUiDjSdNb3gnN30VZnb5ELNvjgwQPVYAxfAfu4H4mJ8I2skUC0KB1EqK4Y4tWHEdO81G7xRRn35M+RJcv0
# DATA dXaerCBRVkiWkZzqKEN6qbTwl9+0nyqLMh9F8mTxJIoMJwiddZuP+A2TMUUXtHF4ollH+HZZsp88POO5eHgWdpfzb9UTdVmS9h/0
# DATA srbVU3KnUItVntMYKI4FttR8d9jNwxRDUwHwL6QW2klDz50vb1HYsbg8uG947IFwP23zOg3sIkDKXYTYZTocw581/M9aqVz2IrKi
# DATA yczV5puqhZUjUoczXhvgtuHeZPB1lwKvbbD127kQK3ORTb4Q80o512QzLnjqseFisbeg1LYUIhJwnOHc85MvYKffxjhXsep6rFz4
# DATA eReWF78fu4uJ5eqwk8zprB52uiNE4SmZOBGpTuYW1GJyBOIscTpE3It/+95u08l4gT+2N25u8l+U5sFO1IB/q/wLaZmckiSM+9xN
# DATA hgHlbm5ub9zYVb+CZBaVWDYKfGiy4sAvJ4mNm4NJgZ+QMtqEIw71uKaXp8dNvperPLv1mJ8W3rFG94TtTC4tuUnZ6qH/54sk37O8
# DATA Zy+UgE/dE1/AxdJ3tNKpp1QUZRStIRpJeQgbhBIfFCTgUnm5fWCHqRm55k68hHBeGCDm54mpeNlZJtqX0MnuHRxR5zYBThaKQ9JV
# DATA rqVofHdn1vZkrqIyPukZNPtJjYtL8ldh3XRRThzhBIS5xjydv9n4aP+SXb7/KC7fX5LH5ofRAFOK8SKCQAkw0fFdyovzlKDw7bXh
# DATA 1OmVpHU0wmO71e32H/i+TtLZfreNovwDb3W5hbJjoChRc2U7YwvODrRQX5h7soO1geocBv0SYv08mDmXz/4v7XwH8yQ4nnPMojVx
# DATA pJijGEseoZzZ5RDOaDgBsnZpr3TK2wE9FzGmU37u9MfDQ/vBzQw9rmlfWk+330slNzCFt0iaynfoc7ATyG9UzTwL0zktQFP3iP8w
# DATA SyC/rdnHvTfsdzERYnrQ6bVF4aXr735ek3mX/my8c3v9xt2d3eb2nTu0F+kuUysk0FtzT046ETeOQ0rpqsAkh1evxFXV8qPg/gjD
# DATA MiMTVwF+SwHIapx2HLB6pvCJpQI3/63kDga4jE4y+L9hhvtd3WwPuq0eyKOiH8gXT1tnyUGGMHBZu5Zs3M8obTZnzJMGqSRFybYO
# DATA Ol2CKZAUWpwMh1w+WLuFvU+XCCgGEsLPqC87roMxCl62bl6jPzUxaTSFt05RIR8jxKJww07NV0zO2TB0XAmS3M3Uh/tSl7RWUzWA
# DATA ed0oyAFpzzxd3bcDGiIZ/GKYGepTeyv7in5I0ADxYnejyYLLne3NjZ0528tpmypnEG562dOOh1kXtu19SkNLxc0OqKl3zVGfN5RK
# DATA smyn/sbzy6/YyZtz1aWjzXEV1mmqpFe4tuhoph5QVr2c/IpWOI7Ujbq8Z+5LqqR104ao7rWqR4hCe766giGYbmsYBS1tOY+X6RiO
# DATA r8CeWqj9cC3CXUy/NN1aVMSMPuADMfZO+b8/Ya8gCosoxl9wzfy3efu+I5cgKNy/CcQKa0G3Cjdag/V2W/66OexTGPDWsHMftH70
# DATA ldl3TjTv/DS5Ksn1NmzL20zAZ+yDRslN9eSckiW0BmVQ1QbZkIgPpw6dvDsPoeV10Awk83CL0sSXPFEWYecDRqMTpsJZ46IU4SJg
# DATA b/jAkX7hP+awoV/WURPJLqpGLHxSNdTQzScfgOhmDM2T+TmB/QmayuJvVC/8DWifhzlz7oBCLU5eXDDqpBjKJ6aBupblUHyL7zID
# DATA hllgPayThRE1LDEkphETOOYntEzl0YKhsbuOx7/124K1hLOWc+0Qc4klU/fzL83vmSdBsfq9TqeEVGw147dTa/UOTyIp0dDJ3UmJ
# DATA ksyTgun5x5Kyjv0N6YLd9U2W25zSBRXK8py6o5eQnafYS+BOH5k5XgQFcLK0yziUS2WASPdUPcQZ+Bq0E5u1asnUG7ct1ApUxmG3
# DATA xQpgRNO0Er0r+7Jd1dIcSm0jWpeDcCpKmGyXICaB6BXWQySWUWt4zOkO+S/b7mIVrQ0ZCSNdZCP7Iq3bfJeo3HXTlPUF+bo0eKR7
# DATA USzhWLYNUbmhqH9MSiONxEkw7OgiAdKInleuXJ5hRVByNZ7TD0clPsld8VGvtBvSJJI1IfjRqtADQbygb3MQtfTDRabSkpt8Xyhf
# DATA 1C5HxbQLEJIGh2YzWQl0AtWrx2XDkr23DDGqrcrl3N0rgKDyyrv00JmW3KzPXMV5prTIaTlCi9rbiUxFKTYXL3kVWZMlZySeASvL
# DATA TozUnTYprl884VjtU8BvzjdA7+XIwTjSaaEJpCBM7fci9EW4kuZmfJoKLS0EKo6i0XoBVmZArGafRMi2XAyaZRnJIruRMpqT4Kza
# DATA 2o/v8anzhh5fzz+EY+uxymaEojEHkXxFQMz+RPGRIGyfjjTKcCKyNPwfT5/XtbLBcm8k9r1XKY1rGdiGfbNRO8kknyVSEZkC9bFB
# DATA F3Xy91662SZ3r6nXdZSekZ/jn2W69huwQ9CeuOkY1lrRYnmcwYYGwsM+piQj5X0vwuamHHhITIoXN2w+5y5+9PApKI3ep+oEclwI
# DATA VC9n8G3N3gSACifDGmnBgWxDBjrnsrp+Ome2Uk+UrUnxZF4X4YjovMU0VJcRW6wdSWFPrdy+aVg3pNbPtGE1PXGg27AtEEphb+cI
# DATA qdnOdpAOd1vDzd5RH0849I+pyW8LZK1Jl1UZqKGSxrKEt0aVBJP6gf5rY671Ry00rkFHKF2mlIDeNQ2ivWqleXA2ohlbwqXDJmvo
# DATA KO5iFsvD5PVkeWll7dKlFaIL+gw8uppcUs9jLADHKDYu6YnJ9Inh2Fk7J/NY3jrKEorjsBO0cI1aYc8xRx52xICdYTYITDzwsHCC
# DATA aEDhfKqCvsBGrj7AGUzDuqT30ePeuNvvHX8zH1aNF308H7SGeVb4bcm2TIUSTokApwvn1Qb9nYzHZOM0y3XaOR4qmYzVKLraPxxZ
# DATA mlRTvoSOPVnrtKK3Aq5Ok5azsaIJZBUt8piTgV8sL8H/pI8vv/zymzgxCWe/YNtrt3/cOQQqI2Jh7Td5MOwQzkqnN+oT4VDUNsaR
# DATA 38dOQzeyGjS24EibpHjZR63aJIfEKxvJ0oJOLqj2YB92eQn/6h/8sKGGx+5Cww9SGmkH9mjD38SEDyDT4pkvM5V1MXjNPA77crmR
# DATA LLuQiS3O/8oWQWqiRjo427x8IwS38ro90bhdw9qgpbYOQI8djzJWVdNaLaWUkK0gBZ6hoLs92qi9cFcTiiBiueCHuRtpFOpUetHJ
# DATA WUlWgol+zNBNiZ4weCTEXZ7SK03EvRjDwXbC3kj7nLiVIYHtR69bVJxUmWaKemCxuYCr6Y2UUHSd2w1H61OnLSYbw/ksXWLjaWwa
# DATA bcXNs95GFaWpLDnLD1sD5ABAau2oNuZOmSxeFIvamsJpGMl3e1qIN5KaJKz3OJH0MoIHZE+Cm2V6aQlhElBGzQUIIZJzeqZVj/kE
# DATA 7ElrUEXLV+PP/Sn9wOP2ZDzqdBH2/P3mOG8dZ2o1a0d4f/Rth0IvJ1fXio5fC6IGdsfRUecQE/5gfqz3icmCmHXK2Lfehrb5flT/
# DATA VKeyHAe0X7lX4Wi4jsCHX4AgVXpjqHkK+98gYqr/fSvZeHjYHedUGLPR4gYaDLP7ONNJe8xeB2rv54xxgpKoOkDYzWghkuEWu1xx
# DATA VpbOgvThQUrMnVG96lOJUSf8Xlqy9oTOO768vMxXKUv9q0sRNHO+uGPRvoj0TAZgXTq+3w66mBnTui1qgY7YwRsaqVZJrl65snq1
# DATA IKGr8BtqpThPa+FKPoAZGw3HPVyNdkGiWp7RGi5NVqIPxcuZaak26JKpoKy0dwT0cVKKvM5rR/lZ77CkysEk9voK+U8jxcAJpt0U
# DATA BmcxqceyHyuycXgv/M3upBZ84yC17M7kFIFKqGwUVJ8o72NV3E6jgMlbRI/YOF6dI+hvw367ubVBz7Ph0H8u0k/nlALG8Uq6hddK
# DATA hJE8LC1jXJcq/n6n27WK1zSConZx4+ekGcokEygQFNEXhA7uU4AGPUWedDGNK46dxEJy2qB/cOsDlSEJjoe+OUq6JC9jaNQ0VItM
# DATA PDxlyn5svW53Wse9Pmz1w5zRCVVh+BRvruWrq9fWyrV2RnmS0/HoqHoNwx+wKzmIj5zhM41+ERvxv6j9jlW5B63OqKRwsFcs/iG8
# DATA EoM2bvTHXZasjjqYG/yE5f6EZDx7DMbe6L1xUo3QNFp5c43cxp+cE/MqvdHqkdIBh073jDaWdfZc184O1hYBpk6hrm2FVEV9CbUl
# DATA TehodepmwG22+IHsFOX6iL7D1ijF9oYf7drESsR9iLY2mzYsiO9BH6kmfrYVUJb9KlhDZjV5rzXIT/r2piArKfR/3Gu4qOkMqs+F
# DATA GgU8ykZfGnmmDP9yQjxM1hMBcVBkcdp6H/RFPjARPYISQbPoRtnQOxlT0Y/GIC5BW4dZZ4DuM9LeYf8kI2OhGlst2Ya5I+SX97Ns
# DATA wKJyZOW7rTP4L7Dh/pjyKfBIGDWTDMyIHG8zV4OoqQaqbHf7+xX27xQhbF6QebW5TKccgE/dGWEWGsJT/Ios89tmWzAp/Z4ltjuo
# DATA 2Mpxqu0rue1xr0cyUHB59u8a11hDHFNG8ULz89fOPaEAqljmWMoZIbbXj4tgSngQxvi571+Kig3WKkzG0H19V4g/UW+RPK2s8NFD
# DATA EaONW9dLti1XrPcv5kSCzXt33xaw2BcUaKyQdqK3rN4cP5pm4E/NTER0Aq0FWM5odt6kop3qyhkwxVhhT9kigcppyvmhaxZ3RfKp
# DATA 3krG8IuTLwbZArcabm8/6k1QOKt/JJD3T+aYPmPHCSbRcvLFaWpLykmLaTr7LJDRXCM1tlCYtuFbAuec5kZl7rUHoKaTRoUKxbiT
# DATA nxAfTFoHOXK7bnbcoryt6GnvNmbImQ40Fq0WEUMBD1P4k7Q0EVnyWnI7w+S8+QPy5SFu2aV83TVf35py6ut7eRooSxrWpVrsdaEX
# DATA 67+GiSucS/mn0cW17nSuszMUovZ9RfdlgllJmTcJV/bDGXDXcQue2kVkjEJfKmWPvCQ0NDzu9g9K6aW07FEs2vJQwkIw8C6uWSlQ
# DATA ZhW2uMOycN5K6o12+3BhyMvTJnJq0gCC1P1j8vwfyTviD+gM8Tic16exTTPFpKitGjhoWGtO/muNUExwrKEWWRjJfGtfBViG3sIB
# DATA /2bKNR9TxOPnP3/+M3VNGHN8IRojoiBnaZchexNAA/J08WCx1CxM1c7Rs0j7FMR47BTuTVe3DpumC/9Z/kzlCkmWlqPyMFMojsNM
# DATA xwVLRp4anSjO/aAKPURZJVrH2TMs06EuhRtHIJQtGGE0rnT64xz7ZT0GToZmlbNgR5FoiBJDybRs+yTw+7iNmN/N6XrHhZuSxoZ/
# DATA SZfhEV9Muka7znGWj7yyjPQTKV2QLESJFlfXJqRQYJPTN7p3EhKmtuJ7hI3HKHicfRPY65fsNYo3358KY9WAmb9EDLyA3NFJ0JoM
# DATA iqaioFuCx1qEd4sPhy1C/ok8rqpsMRPWCdWq8fxwmlIi3INxr91FULa5XSPtXr00m/QX0STCU1o4o//sTcsTNSlfc/IBFmefqnSz
# DATA jznbknVKoQsH+RLghLpy3rNHhEOOzfyUnqllsEAIEfWPGnqMTmkmo7Rgnz92sx84HYwTmNqhQkoWH4Zdg381mUS9ciweT52qf50r
# DATA z5QzN7/SKRtg0IThDi+E/8phZBOhTsPUz0nAZnRZO+EfqpVkjwM5jSSSDma3tAzT6KqcDPoPUO/r5zkGKKFoddga8rVEL3tgNcZK
# DATA guV0mWyND7oggpHI8+CkD19Q6qa6Omz1zhKxvWDUQc2y6HArHcZdtWCfUfRFNHUiXFuwIKneCBPBuWK5QNjVJErH+iAl42qIezVF
# DATA Z9XJskl/iu882i4w10vGVwZ1/waCYmrJygXTT7ZB/F4Ff91pbt+8c/vW95MP+JeS3PWD23e+c+fWrTvvuSQ5ijFfbTY1n/TSl/pG
# DATA FKsm27TsmmzvIJtvEzR90J5LcugILHc90CT/pPAguTAfdPtnpxwRSG1KKN8UXfa0NXyfFP90WzWc/D8f/poEEZXd2vj0415T4hps
# DATA sHs9QVYR7BMVH2o0Piv3YLHTrM5B6F4p6yy7dopD9Sl2hHFXg+P/WGu0zkgf3R1fK+cykoTwgc+0mFpD/zs+h2lyGb24EOIqr7Xa
# DATA DArCG8RsIutqmnPOmnVbpEImfUHJeSdIMrEcQOFXYzUFOhWzvpBfFS0+UNazfyHXM1xtxpv/MbughaGgWPh/AAUgeOxPlXZjnS6q
# DATA nv19PwUUARxICiHxoqsjAPtemlDtgCHZ3VAAEPv7sVbhOHBzFMNp9TX5531sBRxO/xizMT2h5X0n55t+boUz03xexruQxA79Qn2G
# DATA JHc2R31FZisZcFXvoyfXPZBuOohwvZSWGM8yX5NbFOvrOANUkXaw+CUi0rV1stUShQxOpySU+pJS033IBh8FYfco/C5C3T0BBp4n
# DATA 1W4rQEoRV/c/QsFPUUqAj0sVGkslMf6SlOcAO0fZDjA4lPDuJIToMZHTV5wwXKUKf1oLP5gyLRoQZl0Hdaqn0ignpnpkKJr9FXFP
# DATA KFCxcjiW/5NyS3xF6M0/9+IPyAsWmgwbZDSlsDXs5BMmSz+WAYgzbGeYHYO6g/pDfNC8W7EJ8rU9bEc3HTxM2HysIs6TAcVY0V2j
# DATA 8HrcWmNY0apBBolv/P1ILJeBI6tE8Ps0bFt10MrzB/1huzZ6SGhuFn5QRUH9VBidpyKzWBFlDv9AkB037stlbuzzE6qIendorBwn
# DATA VDtgktSOFfTAQpfIG3JpX3YjqpGjqw+z+lpoSPFSsWVoiev0jhtyhVZ23FCJMfu2Fc4nQnYG0A7sVMi4wb+zeWtjB2c4EHbNcK3D
# DATA JXI7QpfudE3tDpkva2U23GNFfxTXCcQB8u4p0aSTv+w9pYh3eu3s4Ywz5/nPK8h1fpIYl3TNtgh9P8bI03TfzmIoNEzkyYgFCnHR
# DATA uRECNaNt3HHNhkN3atMK5mzxjAkUDYq1LRVG3RaaF3rxvZtD+kzGcThkuOAqnspEU4UM3ekJr6JpwhHriqBvYK/DPD8ijNFHjuxm
# DATA iIKEmYJ2y+4iFyZzpONUneXUMgtjTmoH8w0rU5U6zzkAf9+Xw2b3rlgmCicUp+PfXCrCI23umRAkP88Md0ye3d7gbHb4ToHXEXGQ
# DATA 42xWj3/DxzPR/D9F0GbrIsgcZ3PRxHS6sGBtvYkJPjAvcfgEEnwiQiv8MU/iMztddrAR14KzczEAZIKjuSZKrUr0vVdfXXFPlpl7
# DATA OIzJ4vWPbmdZYKaIcU8BJLTTWY1aBBCM4wLLPQ+9x5eVKT3W5lxb3Yy6cJNbQ7QQXhdJdrVluD+yBcs/Kz6WbC0fknWKhpZQpScq
# DATA Kdizp6HMqL7y7bDF1xf5UkuATauXFkWMRjqlAB9XtowmInv2tILWKG2741pPn33Oln3Wmp5ErXJhZ1EQkvn43RzyKIPyCvUrJX6a
# DATA 4MkZdwnRQ0/7I/4ITuWnUvIPOg7VSfIRirm/sRSOJ6LBPIa+fUbJc3DgnDNFVAjSRMwsiUKo7vBB7FfWzaj1DsQEBT7w/Cc1k5eb
# DATA +ACaDbWcYiXnExlG8Yq49EKEaaQXNuUQIKjsWnLYHpKz6DH9XVuXFPZb9EZbgmDHNppNkMGbzbJVE1X0psp6X0r7g2yowowOT/po
# DATA F2kISCMCtZEsjMbCviDij4atXo5ZXQknEGWcqojbVMf+m1EEMfk6BhKoDMutIYnV5DJSlYD1qg0xxQjMhKCEfx8zBjMzt5RyjeQn
# DATA Vd5Kkqq5c3RmPXBYFmIFBg8FAT54Lp3nro0HxyrFJ8KSdkZVKz80ZmdBq7r1SCFIV608tHhZZXlN0AfFdOo9Vq5Yto/FUFx5dEs8
# DATA 3fihqnTAnqyC19L5+Es1Dn7rTMYIYQr1WhpQHLPuKsUqmxiVM0SUyqpVFa97vaiACqgsLKBckKZ+xuiMNjl7snjxN8xBNPUrGqet
# DATA uLOnBMJY+J4Xvvi9EBanCJraF0TAz6e0NBQHJwyCHB7nDTSqTx0bUNq0jnF4qlmNwpLWnq460doF5c2+kduyRjqjp0SFUK1K+CtQ
# DATA sUW3ao2UiLrJ6XinfpKwaPt/ehuIKlk9ZVQZQ3ZF2Rf3rSHmXiq0mV+R9B+6AYR6L14EqieAnEFVyj0552cVZOaLzhAeJlWF+vkC
# DATA jTDPdomjcNT+QCnp03T2FDk05iRDpyrv+/l66crWQZeXl2YyITpeDb2pvKipyvrtUBq/nb1SF5ppzKtT/Bav1oziKT77Upb+wdJW
# DATA Cnj8VdMSiQF+5KOmwP2CKjFmqBfVrPFGvGTWVjUVpCz3Y/QQAQwxao9yVJc945RVTV+n+RDG9KlN7DICx4Y5zhVkkx94Hcs4Lcgo
# DATA whwNdky0W5ZnSdlLBExZgyXRuCNKsxZVSgnahuzd5A9mYXHaw2GMaLqyV9bxJ+g9puCG44toiZNmEdFNu6kRgfOSv5jTmxSho+7O
# DATA g7ru9NuqJMGaz9FjS+iph6QVtOgnBIjD3fhd89fbulTDhPNorENkifkwwQh5zMBfAStYv3XLxQpzLjRVMjVSjRkJxH49MNBn5I7v
# DATA YzDr7YJTxv016WGl/9G0KA66gNMJDW5tRhHNUcCJ4NoIBkaZ4HB000bZZjQ3QWiYbzbR1SKWYG5ObuAuojN3sifPgCIoBkRK8e7q
# DATA 9dPpxGlrQGZ6+UETX2YcmVEzmBlT2/PVlAsRu8B5FAGBiZzYBLmH68uDsjBbr4tzTq1VRPmhYgemDzOmellnSiQ85IJMY6oSZxkC
# DATA pJgdU6KKucO+yCK6WquVYzOHj42a8qIpR3IeOwRDrkk/pIo5HWdnEjItqeXW7EIeMK2XyvMMKmYlsGi0EFx86hANHV7s4PGMAfZe
# DATA wRdNeeGcyFMWtWiOp3fCtz/Yt0ssUTvduAgfiBgKfB6jfFCKNrDNEljsIlwRaW4+yqMn8jntWys4jWw/r3j3VobPmGom+setKqQY
# DATA ZqEzHSG9uhxhYKIBN2MEZENbOywjcJ+fNrRKMmsEnkMwO0V3eoPxyMHRIQ+kurl8RTWUnXHrjt8jvYzLlBwhZ5jrFO5LMSFWUq8i
# DATA MptmsHKytVOpuShori079XOye+cjV1/lmLVNC81r4b7lDjjZRaio1Q1ajIq1BaVfM+73EctwxkS5tlRrLeh5k59fiKVo03F9GvWo
# DATA UqVZ0oKVzyfKRlVyAyTuGWMN7LXTeyilm1J6Wk9DHkI/pOaMbhn7ui+FVTDjA+EyqSIx0rzoDEpWOb/P+rimn+qwVpQf5NWZyhui
# DATA WnJEe78eT3eDChAM/HrcEQ9lf32baH3Wxtben09ZLjwW9S3HVBLhnQvFStN2ppZ7OWMT/2CY+XBu0RA1g15Cw1Xd1zL03VKYRSn+
# DATA SaeL5Yt0QN2szNkHlYr3z92NmWvlfGvmkmnmOYfNYOanSejHTxa7XHM8qE6SouUVK6HS1D5I+i6zBrMEts4pJSDOzwwyAfxdY2+y
# DATA HuoPpSUrl0ST+Guzae0xiS0uB23qpEsuOukiZ8Ob4upghffMA9KMYdlfkEsnZTMOo/Z0R2riCEE/SoOKSrjoEJuuZrrKQbIuxtB1
# DATA 670OhrtyJWKIVAkO8Wcp5ABuei3NfWM5rcw9gskZMEsjM5V07quG9wH1vJI4CbqsYs7zcmAHmpXcC9ReykhD5R5kB3gPXhr4JwdM
# DATA p+OgaR8eRUTP98vheakOGnpfmkuA0GkH7cNxKsPmHHnWFDgFi5haJBt25IX9GTpddLKBCkPO6o/2+va7CO1E6cx+aGdtq0RypRXT
# DATA S7jws4nmz3CWu01sIDjeFoaNc8LAGc3MIa9cfzFpQfk4OKpFkIopENPmFuCUuVXfWVYpp00aGPyf/cb4uZNzq6R7R2fWp9NzZwRA
# DATA 8JqTztLp0nrAFyTHbYzNxnlIrEI0G66qhSRbp1w9JXNOhqV4a+sMn030uC7Zr8ox23Y96QxghvHepNYZaPlf28KQ1DpA8hbaRNEk
# DATA EYLtgh8wFFwIqKb3CwCqqWKFUvWE+XmKQod8MQz2x32+F7iP9ggOJ5qGPs4tWGFHxUoveepc4LbOy8Opbg3rnmks5cvVusWbJ+GS
# DATA ib+DjagUzfIo5dYDXcNqZLbesLAA320SKTWbNPxmE4m02ZQJcOL92I9rwYLZCoGcEG+LcJjq08Qztcf/7fnPYPN+yjEzBU6BMyNI
# DATA 6HPAXyiDOAp+DFJhwWQR6NTOWT7KTjcedkalZWcQpXeRKqj3leTt7Ez+Qnh5+fPOjvxBCD9/u3Pn9k2C8KKnZTuWdZOMWJSuq9M7
# DATA 7I7bCkGRcnDl9aRHiB00/mSY/ZABiziGj8J5x91ugh+ofcPTV0ue/buJ9H3+CcP9CPyKDjiquAhAP+dIaYsvc+yRm6ju+c8Rqe5C
# DATA q/FX///6H+yugy6emLB9aoOzb+QbCLJxdW2N/oX/+f8uXV1d1X/T8+XlpeW1v0qW/hITMMZ4HPj8X/2v+b+XX34ZNxBwRb5/V5HC
# DATA FJmrEv2xWbKDGKTDrJu1ckRN44D05dpK7bWV2sLC7gm6/NsFKWdnMjqB84HQKSWejDCFO8eY3+Qk6w4obO0E2QbinsLb/vj4ZIEK
# DATA aVUq2b2xVWVQ5qOshaBndPeNIfWmj5LSPjlp3c+gdxkGouBVc7sGfcuGFK3fhqP0AI9QBO7r9bX/wKF9OBAC9MPscMxAIgjEh5Ik
# DATA g6IuIDD3rKMo4Bvp7qzxnMBhZHc6/QtxGiec7/CH+X/A/n/16pVlf/+vLK3+1/7/S/wvHeeZCNbp9YUF2Aj5KDlPtoad/LR1o9sh
# DATA BZ5/JROKf6JtXUr/ZkAPFw+pTFq+LnV/+GBkF0Mx5EF2wJcwZf2FnRt3tijT2h3K6knA0H+flfY4S1pOO6eu0gv47uN5HTEkQSiV
# DATA GA6VXC0IoZH3eV1c24sLoIgPzexjD4/GPUb6GWbjHE/H0rD/oCw54VQO8v6D5K//Gv+pSco8B1rB/hAFyaRQ2li6sFr2cAATtD6i
# DATA qj2UpT74IHFevE5pgW+iqF4uB/XzQ1AG8hrw1WPEKoBGeE7Vkw8+cGTxuepcTpbVqKSoSIa5G+hW54Q8TqekJZQZz0pUO2m8Hm2K
# DATA fpdhpicLCy0E40j0jIN6eL+DOkiJqatCmW1UXli1BmjXfGnxB3tL1dda1aP982uTqv57bVJd0z9W4cW111oH+84T9ffyyuSVxdoo
# DATA y0cl/ArOP6Z/sSYO0670j1RW2pfYKIh5YFIszI/V3H07WV0pIxwxUAaum2DFbvZIYVfnFB8wUK8Nm6bTwhR11xU4J9CNJDyfSkl2
# DATA eeV+itoUevklPG211qCzizsuryGE3t1e50dj0PeSB3gO1mF703gnyUQ+vriYbGf5GL5NWReTFh3YVdLFFIRfRXnT4OeIRs9U2jdM
# DATA ZIHD6SP06TC73z+Uc/QoGXaOT0Z5TS+b7jCQ2Ut6f6mnZbXCNPn+VIrnXkK8JDk8afWOs/Z1dZ9L0oBOIOXgM7BrPw+VMxZ1YTmx
# DATA 9YaZQVjQgikkaHacPuRFdauHTJu4ZpVE7dq62bT4n1qv/6CEQUbLS8mlZPXqFfjvtatrdM6hMyxtjXqyV6vVeANJfJ+zNrsoQvW7
# DATA 7eR42ILhsF4Gqj+MfNDHRCyYFBlBG8cgNsE6EEy5BneswdqiSKFa63M25xZST+tQYzwSkLWzyCiDdYhOR7zUNEYRg2ILqv6ei3lY
# DATA 88grUTD7yljBtHuOcz6p0Eqcy+xZkzeZOMsszBqOpBpKnKVzWTI484a4bHVivAiR1MUYx/WtTSvcrdOCxXwHL2aOuv3+kBgok0J7
# DATA nXJHIeA4ZexepsXUFaE7BRz+jeQcATJbaBavI6J8NkmAoKBg8CVVOfzQpJxMKpYHLDKhCuzpVve4Dxv25BRG8tYOup4QDU1hst/p
# DATA DzeZLUXZLSIM99pkbLQ5b/BQbajDbqtzml+3sdKhW/wUIYdhFdi9wTRhPnWuu4/bQQawDwOArXCIeHXQ1OKlZD1pd46OGIqZDPUE
# DATA uQss532geMNWMXNUDmwM96Ii4VpyaTGZOJdj0jcgXf6L7uD5LEdawBdyBMh74psN+xywTkDaX3/OU8n6qLNfDP+funNs1q84P7ZV
# DATA t0ejd4w9L47gU9Z5v4LD2WpHn9GmtUm4E2ec70St3AESH2uc75XSu7XHsDTApBV2eGt4fJ+TZTcw1YCaH54Xbh1xG2HfgBhy7hJl
# DATA ZCb7LFki8P8Yc1WUWOZ9o8ZNvcum0TdqLO6+UcsHXdTrainCZSdvvIHZx15vJK/iHg9swiDFDkaYcBrpsaRlYwL6ag0Gi2Rz5yHm
# DATA i0qwlkrVwXFarnFvto7LpfPoBSQMosdIhztEmHU9T3AQ1m6u766/ub6z0by7fasCGv7DerJSmdHOLqOHv9PpgmxcB9bTXELM5067
# DATA m3mvVvlV0N4EuVJ+eJKdtnjk8PVSUbfKtTxDWOKt1rAFJMXYClQXlhamN6Wg3kPkae6XkINiNjKgdpAGIpgn9GlbnynJWtukqniM
# DATA iyDnSyA3xTcJBJ4OspnO37OggyISiiLM3hJ7XGm4IcoleTaNEdvzZPwVdu6+uXNje3Nrd/PO7ebunbc3bjfv3t286RZf39oSn4ZK
# DATA kJ1hSnPbG3ehy9SosYDWUKIoscQF+8hLK8HGen4rcdRWVZpStQFpmwF3rWU8lUX4y88+x0cE5ojuBhoQ46cWBA7dqH1BaaUNxEQA
# DATA lxE3G//q2a/pUi4OFOmDG9Uo5ErN3cPO6AY5ByTLcCxZIxXQQBmrMOJXyNeOtlOJtR3e4Xi09zkf2rkhgUqMGipKT55cX/gL2H+a
# DATA Zvf/WU3B0+0/y1eurvn239WVV//L/vOXsv9ukRxl1l45BFNKGjSzwr4ljSIwnzhaVtYGDYzyFso1EHLKq2vqFxqC1N/9fIFA49Ht
# DATA qds5UPdG6Eagigwz9Rfe/+m/de4Q9WSUnQ5Qv+MGx0M4kg444lG1ir4geFgv6KY5gEEQH9j7jBx/yTmbLbhH7XmQSBXwqPl9+81b
# DATA d268XTapGBFwtM15GNsIAyD5tzgZo3XxyNDtBE+KwO383svqZMETYqHaTnNzZ3vjuyUb/NtBA1cpTzGXTyy5jblNLKWbt99dv7V5
# DATA U04VhMxw4bA8VFxGQVMfQrFY0PfPl2iq4ADP4GmpPInCky+9+mp5Vo9MT5rv4Gn15kZza3vz3fXdDQdDn44mmVCTu+iKn7tI+xYu
# DATA OD7vvPL0Xyd1Fj0REokWdnLSWD4D9JZ8FWgpurpCuBAzFkEl32ByrQWelNJpRcbscMNov0r3104uhd01JVWPOaJQEkPICNRvHMTK
# DATA 0to1itq9d4/yMNllMX6yP2yXDstoD1vFR/ITpPTllVc5cNCuVZ5nOjiwl6QpKi2uIXaWLortk46gRkAhxaFnhJpMhnHysaRIo/Sh
# DATA 4Oy0OTKbpfNLl8Q7QQWcUvBHGFQ8CXauaU4lcb943pz4bAHnWb+l5ur2+rvrm7fW33S2sYpt5nhZ+6u3+c1ONkIDTm5//7YXEO23
# DATA pjMKEHuwkSP153Do+ExYRCk96edkkD8YdtoUxZ/20M2y7KQLoG+wQdTvLTxlf13Mc4G7GjN2+zOt+hdLt5PurVf/rlX9e4S/N382
# DATA a9V94F9AqJOUDXsXmnQJOi+YfEOeSYq+evVFgojXYJUaHVRIlLys1A/bo01PhiwQyvtbd7bJg5nxF7Trsu1aZH1f/4npVqgf9j7m
# DATA 2FgKFZc+qlfUFpyn0IQ6VQ1rUNsQ3tRIc7PXGxojRCGKTNdsBosiKdAcwDP8rWxz6rcCFVW/fzTOOIUS/jgato5J+NCF4cjVXyUw
# DATA bf4avcTDH3jD0ouwHHdgLzXUWHQQtlDbtLbf2t3d2pGWtzf+t7ub2xs3U+fU0TbboSHrimoaOP3W9p03N5CNgZjFdguVaxqUifXx
# DATA 6KQ/FJ20nqRvgkINbIZQ5Hz17731dzea61ubfNKAekG+4tFSeiYEufQ9RC7VFMyGKenFXvq9KmgvD1rDdtbGv8jPK4X9VFuC/7ec
# DATA Xo+X3Br2gVvvJ3pWUVvyrJZI6iSg4fd47K0DWlHS0Nfx7xuMctbFQPOKThGZswUV0QpYQaN6NfovlruGVlXQyJVpSExrZFzPM21f
# DATA O8qQccyYI0GaBvYpA0Xce/HRTkn1BaJEW3SrW+du8A+2wtHFlvpwrf++uk8S+uHwmNYhdoDtCmh2RSGvsYToJOPe+3ljbx9fIBvm
# DATA bpd4OPSWbmRU8wf99hlMJla/3KDXcpV1vXNUwqevr12iVDj4n/K5M2nXI/1SDUPPJtyX2gBzl745RoNtDeXzEj0HZXiip5n8yRrk
# DATA RsYJsqU4vD0EOZgbKtdGfbZrkTQHwpyZLnbu/OADZaml3y81Gmmfbpbppo4L1fSSeqX1C6tadOqtIS7oPes2AS8mKolAcn7YhT2o
# DATA iI/oEcc+WSgRcZfKjdc1MavL7gYvG3H2xdags8iX4Yv6Mrx8HQZekv6rp8p3E0cgpulyZAAaJua6+qxcgIdfLboqt+pC83ljfThs
# DATA ndU6Of0rYAR5+Q11sS7/1uRfqAudf8mthO2UY921PwnVsNze0v4bbBGfu8eL6WWK0szubm/eUFEJqjGxrgPDKZfK2mQF6+Lbqyxb
# DATA EjsxWsguGtb8EaIYausUlvqKfRUZp/4zfhq1TNHhUEmgDCEjYmoWTgjFtjDzAQJwt6FiKe+UZ/uCKfPNVo3l68hlyH+JVAYocJCV
# DATA JCTC6AGiwMihA3yFo7ArysFKRKJiDSpUMuQbtoZBj6Ydllvr391obr6D/w3lKVKtlepf281QsW8Nz26qGJMS44tgnlqVUpEogoZc
# DATA ZRX8qN8FBu2kVlDRW/yqLFHhyiSGAWemwyKYsQmUkO/TyHnQsMUntpFGzl8q5ZhRYyJ7SVbCyUD1IoJ7kBmF7sIijRfrIqz++1K2
# DATA /GmJ/lxQ2jZJRGNZl4i4TCrUfULXyg4pkzQG+1UFgZ78qHv3y5oy97DJfYU5iMXxvyQqeRAxgas9o1r0czIhOCMBhQYWdljSAzHa
# DATA Snm+zgvMfbXKCJ7V6gC0D1J1MkH4tJH4uBfF0WVFc0DPYUGJwFIzCbLlonOhnMm1r7jtVW6l593Rf/re40VbFql+/caNjZ2d5ndg
# DATA x6J4y+khSU9ntoN2QgNaQ0laipiPfBFY1jaftVAf+HHWRhv7fdTo1Zyw9fF6kp+0huz9kXCmGuBAZ1b6XeR+lqc65+pCDWLBJOmM
# DATA o0lJ8jsXPUq84UH4jm3+tG6NLI3seyhAA54sqKQz2JbpFLIcSjiWl1TIFHfDhnGmujJuRrBS0BfRhvqjE8TlL2jHTb0lunwloUom
# DATA u489MTVsCdMiKCX/JZ3PVc2Vg8dBvRBsPEYvOU9pqWAyzicTdYLwgOpe/tS91EamQYXh/NIlxYoVJIGtK0vKTJVTSFdFS8OlS7x8
# DATA k4iybE2dAbazG2a0jvOUHKag64qgUxw7/MZ/JpUkIJuK0Iw5Kn29EZ7ZvZb3Tc5dN3sLwnmp7BDvYHTz3ds7d7fQPKB1zdAShAmb
# DATA bJwwjYFXcQDwKCAuZuypGERwVdUmizCiirMy4dHA0jOPFK06ZClU259wc80BjtCyjpUHO2TbmfShZH1RvdzDOC/1ZXNY8XOnAy81
# DATA PP4z53TfuHP7O7c2b+xGptmeXQplO4ezbYSGji7QCqfr5s/XVR1r3lujUQu5FyJShJRBcOupynvoJkq25kE1IlPgjky9DPs5mRap
# DATA ZnUMHWhL2DIpelD3/23v3Zvbuq480f6bn+JYjucAEgA+RMkOHLRDkbDMjkRySCqJG0RQIAGSiEEAwQEkMTKnYmd6Ol1JJTVd949b
# DATA U9Xd1ffeun8rjp04dux8BeobzV6P/d7n4ICi3emM1R0TONhnP9dee+31+K2k0Lip24RJLha93ayGgPFgXNpyGEG0G+IPTSvdGjL8
# DATA Av5Skj6AHBpYXbC5lyJOypzFlGnwFrEWkEkT7VWVw7urbDnA9xoxRTpATjXHokCJBMj7EJVm/ALxhGaKrEh9gjZL8gXc202vOk7d
# DATA +rX5/3PY57WHAWXbf1dWVl9fdey/K6vf+P9/bfbfvfPBkbh7D8BYCMEp5Gljex4Px72THmbVbZvpbcgFT2Pwo3yFAh8mFXo6May7
# DATA /ITTo0pj7PHRYNKXXwBRUbwhv6pw4Gu1IcOF/yrW4u/V3wUF5d6je62dR/cEo29tbD9c29yKF9b29jbvbz2sb+1j5AMKIpCjZhz/
# DATA qPBWldw9GtHBpHmr+Jb3Ov5ws1a5+a0Y+FjlIVj0jvrtJIk2cDvSUaNPHZWdQMwLMcTBcHwGzkjMsVJtfXz4mtdwYo1s5aO3o7+N
# DATA 7iyvkF8lO2VBruCD5ODgtbdePXi6tFQ+eLp8fPD09eNmzCzMs+KZXY9poC1WrfPx6JgRmEcb9gh64hsjjMDoVKV8TlsC46aQuQDR
# DATA PaLV1dtB88T8A4Q3aYSqkgrpoQpxrzNox+o8KVb6kDOWTdPW7dyKiOePBajOCgvWxGFA0QB9+Md23t6DSgBoAtsCq+8dtObGlVhO
# DATA GI5PPIK/YmAdSmkGLpGQnhDTMutPaPBzUpKBirrfLzhJqcWOWXoqvWFvvQ+fxL6JAfVpPCnyVWKsemA4Ynq1I3CH30KD7X6iJf6I
# DATA Vr+7yxfyl+Jbudq7AtVzYlFpq2pUy8tNScaUZU5OJFqukPrlb3Jd+tJVBZZldYmWpRLLyxV8pyugTlhmjX+RB75W/nsx2Errv5Wb
# DATA t8SjRfdZ8SZNO+SSm3+kLMAhlZBRxHC4kS41IwoaseQ2M/cqNm5ys0BuVb5basgRYATwJE+fxe1o7W24su+/Ewe233W4AfEeBeSV
# DATA reHkbYB+cbYqeNfwTFRDDqzKyUGN5Sv1LyrM72C0tLIa3aQ/xq8DQJuC1Vj2synrUvP7Dq2sBC9m+dYX0z62J23XZ8gYwq1ouWhu
# DATA NihetId5Ndri9YT6xGb4riMRwebog/6QPFPs7SB9VSoq4BkY63vxDG+1H+xKolzfra/tz6LYkrxzpNFX+1YKfQXc0lKJTZHSy62i
# DATA p8ZGWRJiaI7e4zZL/AzG1qr/UAzX+L51z1OJ3oN3e4OTzW1ni6b079HOxtp+vXXv0d67lqZTvnLe6/Y7zPd4tc21lV5JiNUBLklJ
# DATA AYkx0zFJkSaBuejsa5iMh7DUSVeCKPO6UEpiuvRp39rebz1c21q7r1RHSl+YkXncZNc6t73Hs/VPFuPWLVhlwuh181AMyF+YuDyE
# DATA fEmrgcBQRhkbM2vBZI+mggkqZpAgKXUsR9+pIevAH4vwbflumnji1MUCOhzeAcGFDmh0VFouLa+8oRyVbM8rbDbUoNEYjzet6/wz
# DATA dv6NK9KLzBb/TC+rTDpYJUHA/8EQCxD572JBI81hXRc67Tx2kdJDYmdN8RfZplk9lXEPASWOZDAWhS1obFQ8FDyTimlJeTTohZB3
# DATA sudwffvhzvaeo7YNcBb/dsd6XIqcker5YlDdN2fzWhyC5WzAZIG+Do8xe4r0j/R9wTUlKOIMJqsIWl5wREjirs0STxwqFzIoOrk2
# DATA 2cbbkjRpJa6QP5CttNEMNWV5zXI9QXAwt6WG+mLXC5NCKCDofuclnDfrCtBzAd9tEPZ401H34m9S3Y3XCHziW3loTWUTTbkj5ANL
# DATA EMKyIAndXrkaP5ACkMaCZO7Jk8lUJC2Fog9426fNptQauHN7iYM45grLyDVx/lE3rZU0GBiJxl30nHGUukXrAONK0luR2HJcsCHu
# DATA c+BVwrfEmuBmy8XGctNyPpfgcY0qXP7AU/GGKHcjvmHQ0U+mQxQNqOCSmaymIx/jQApYsiRFVtKu9/rqVSgvBNqq6gK7SkO04hKr
# DATA V2KTrcBv34nwWlnAmuQ1Er6Y2cvjV+NibsZiXw7NmaNuLldFu82AwkIWA2UUTqo4B1GX9qpUPmFEI/5WWy7i5BtzbTppMVnJ/COF
# DATA WWSoPV2wB5ocac/4R1fTXl+fRqUhtMQ0nGqSMBLPy8uR9KjydrDfP7qwyES9Vut8lOn6KmSP9ECBsxk23SkhAbzhVB8ywGbwc8Ov
# DATA xDbN+i0dR6B9RQU0tFkNuknIeaAyDfFGU3sqmXmBrPNdvuUqURfmPNaZFGVjpE1EvQZLzidd1AeyjrvCCSGKC2G64HzXFnkYrVF1
# DATA EhxBpZ2QCkZAnDiMQVeLKcecNpE8KlQF8QPJUSWOI/GFw/islyTo72NtpmcxDlaIcDxocVGh0EXxiHt22n0qG5CZU6l8r3Mh96G2
# DATA O3DYCmF61DAEgJG04CbEdw28OOnbgr6j+pdm666Ssrs5rEBdyXTqFUI2q83BKEz+SYPw974xgdSCp3MxhTmsxDBXJ90JP8RrklwC
# DATA dJIaIeTJrlyDi5C2hd5t+KWbUB11qKHXsZlfYnxnbet+PcTY9Y6SjVOfKTGY88ynPkvcPRt2AFeuo+X/K7PTLFbqZDNkcXYhzTEm
# DATA gzleUao1OivfDhLSTEl3LibtisJZvDjEj+XdMUWkTu96+kmZPpbKaDgqiObdUCFPag56+/n14UEh5ZDU8ioZnuuARJV477FPAV4Y
# DATA O9OzUaJc3rqDBJyJ2slRr0eKb4jSA5CS2opMR57DbZEbQGYO838Yx56DQuggxT3win2TIOlFCXqGqMz2P2gsZRlTqY87aFY2PcSg
# DATA HKzNW3va9U5xIDMxJTVl+OO3F7IoSfGRKw2I+w1/VBgOuOTy0og/XqdCqwZuXFCFOpFfoRuz36jkberubL3n3vhl6TwHi0oiJhWK
# DATA 9CBZZP2guEOGsoqUYWBgJkfn+NVCEU5zqyNUj625o2cvp9LleikBBKiIa0vD1wF2hJJeJKQRSnGs0am8ztqD3jFIIZzkS3sYNqzu
# DATA BfN2yZxM+BA25lNces4KhlkkTT1I8Nxy/Hh1LjBHEjMqKpoiU65GLjyBHXtbUsdcdzA9Q7DTgiQaPXVNJwnZBF2gDcWHr13XDRT0
# DATA oVsMNxQQWQ3yCZkAcWWBjoxxhzfoPLKI0WjKfKa0EaasQpgmGNGba/c0CgvZtevJnP0mL5VMPGfrLaURo5106/gR4gC9NZTUMQY3
# DATA 9ETIzVznvEtFqEwG56qmyQrOzGcf9GjLnQ5I1b8w/8Eemtvci6ONqwZTVdeAm9Z94a8DCtzy/zvrnTC+37W6AGb7/91evv36HRf/
# DATA ZXnlzjf+f1/Hv1dfWZwm48XD3mARgiZG55PT4eA2RIltjyZlwSY4nS2EjrYHGi7TwyW1oCMBi9PxCmR3uvb4BP3tFpRX4OicvPFA
# DATA kwE7V3riye8UyPtTuA2+tBugBx8DqQokkgx4+c32CzS9CBeunLsrCEXT6dKUihNNx/gTp+u3DwXb85EQ1hkAWavSHmBJK+bLtNpS
# DATA RcpqXKGAJXkrlPlZKuCVLRayJV4loAUJWAa/5q7GeFXfhWe8KkMl9KueLdnUQXN8vzHEGgT9W2Akp+0x4pGsKDwSfGJCkogHcCbq
# DATA jG3ySiuHbN9w0+0BCr3BTH1jZb3h4bi23dl4FNx2Mb1xaXDKuch0IyWrE8NpsN2iZE+9sgmzAUh8o8mUJmx6njEr0u5zZCjTaoZa
# DATA jbtUU1nBeLA1/lsKxdwp43yN1XEYTPVI7Mwa7ELzBlOUODkynKbd7wkxKdEbzQ06SziiEgMvrwyWQo9VLK0Mp3ip7Sy1sJhZCHXV
# DATA 0n+UsgzJaAd917lZkKNhxBAavDR2QiyUU2Jjaw9AVowiPh5OFhZLafbI3mGnWE68qKFk5+AP9FZT3f6laplyuJHTuuUUbd1qrsMF
# DATA ORX05JkDenLx9YKe5HAkpGcF3fWS7azMRFXSrtJgElxdve0MuKb9rnGq3lgqpltPVKqiFG5B60cJ8iZDStJcwP8aJAUKs8diBoBR
# DATA 27u1xGHc2bg5peDv2Ar1nMMdajYh2VskFPCJRKlYpwyaSLFUa+MQR1zUomdWe6JzGJ1G+5qD3WSYLQcfiBbf3t3e2m/VtzbkMzbx
# DATA PsZ+Qob7C7dHA27S65OykYFI1zKiBNH+cHU2uOAEHSZdnu8rcFRAmxeSGQblF6x+UjOvRhvIMiQmWsK+X+2j8TBJIsxQoIK9VQjb
# DATA ZIiA50foW4lJH7myHwMMP/wkX+FYW8IgEM8pCOawC4Iv+XJ2CB+9fXbYO5kOpwnH5XIUbcKezPCW1FCakwEB8vgDljee1ZgeKeA9
# DATA fDlmSP6CEYtfMOqZe83S/mH/kJoa5MTgHqwcZywPVbKZ6E4F1i1kZVGBx3rDS1pWs5uxsY7DqAS267UaBfNQdyTMfcIxoZ76W+8y
# DATA sVwK+Uo1AqwLQLMep2N3BVm32pjWGNmzVMKpJx6nTAxWWSObNOH9tyANgOV3L3bLtD/RSsCkS8CKopvaSK3R68iMxq2YGfQAFzSH
# DATA YLOJKQYtqfO7CKatqho+GaDBD6usjLlQlVxqlpqU6PH0aFzpDRf7wwn4US/qcGEPDsZycjEmgUgZ2pqxsuOuEEB6fI+yO7VInSov
# DATA K8+fqj0W1KSp15WI4HfSCnn2f76YTX1Qef7zE93G9BdXz6yXeCbdT7pn4KAWusM6EeQFD3xA4hHIe6N6oALnKZAc2vCNw/IXWEho
# DATA gacXCNh1MwTVaaeDh6Kzy4D4pVoVarM8Htgbg0phNHOtL/hPp40NV+WIMrpfVF7gBBUCwcZC7IZElyiN1AzcDfHV3ZPiUaFx03ip
# DATA SYawGsWOH7VHkEWsNZxORlP5cEK4U7XlN5YU0+Rx0rBAEaonyMgtyjH+JP5adwpo2rC1AQ3LHExRPMJbJGNkwscpyr8MhJJMhvQV
# DATA 4VAkGApCvFyA3YWhUwxvU0o8g75f2GtKz4jxTgYQT7edEHB/wU54FEN+t+nRaWTcGCAj5IufXX4EOEnR5ZcvPnzxAaaRhKyTH734
# DATA OSSFjC4/kiklYwdqHlzo3xsIVhEd99s4YkZw+gBT+bLUwS9L6CcEZvoYm/395acA30StOJko/bYgUwi43wwB9mTQ63awQQMeKrr8
# DATA g3j/z5jf8p8AxNyvY709YIhRADGSMg53tNPunqF5LOYHCGdl4k99EqqTeUSbXZ0MVQ++/xnmPv4ZZt78ENCuxMyEE36KHwITXXRW
# DATA VlEj2mWBGClDIdE/GTKIAgRZ0k/qOtwbSCKSj4DQGI7LBN+SE/BpWld/HZmkc/k8dpOEyguFn2a2cBxf/i9KAS2m4+PL57K1wjO1
# DATA 5S6KTC5/QIQv6NgvMFX0cwDGL1GvPo6eedv3ogoPYfwXlcjMQ82A9oKqfykqhJcBGQwynr740HbG1ZtLMAvNpdBJBBhOgTB6UMVi
# DATA umZ5sSA+pIzjrBUKCgFDr6/Bw/p0ufbg6NS+MfJsw+oWYHqfY9pYSK39u9noaCmEbqnQGq6/zMjqkox7trkj6cEwaA3nwg4gKTbN
# DATA WVBFpQ5NhjbCD4WiZarz1Gv28P9vK+/tHxUHeqmJYOpQkFalSA6H0axo35dZhRPUezqnosNKjEo00ZACXethxXEHabpxOhDoSU4H
# DATA QVyO0ZW1EZeP+U34rdhsSqwQtl5QnFKLrIEMjYXKQn5EBt4WeSGqNNic6zR0PovG+t3uqEbI3PBRo1iZm0QbHkJZFiCSTn9bSAWq
# DATA 1r3njUSyFocpmZU/lBY8Ha/kh2jBDvM2K0pPXFatmC6pHlUtic+l8czgKUydUvOZS3EhLcjGlpaIYBgCLb5JJCmFj3J5MCyjamCE
# DATA 6QrUM4AIQz6E+Vzp8TG4JuKZxR4isMIgdrnGCkeMW3B88yzXbCf0Bu86qXv2n8VO/S1vTjok7d0aSGiSR2BZMDHxkYtqMi9WKNcB
# DATA nKY2Gv4siHnLKxYsdpWOoHj4wF5tRVdlHgBQ449Nq2iDU8035ZXK+hVd/eLDaa8Pwo9299NvzwkHZmvwXECw2RBtumHSUss2nYr7
# DATA ltIeau4NK+paJ1XYZcg2JuoP3AIvFiz3LVxIg0cVfc8thLcE3bQ0m2LmQWk5rUwnR7jkx/CkEL/27mtnr3X2X3vntYev7f09+bYF
# DATA vb4a1TdY0TSHaxYiPkTSIwwcsigKFfcazSO7VNDskYBhBLEG56QUWdD6VbkJISrZDOasRorULhZ8jxDsXEn1oLiQ5UhG/SbSl85k
# DATA +d6U5gr7XfrG/E5qbayZUk+N2bLbMJLnmZvvSTtpjQmeU1SoVWAS19PIlaAu5i0MVXCYLN3iyuU2XdDK5Z9Me5g+V823ZJZuUJNZ
# DATA r2Z8ugMBxm4hZuqbo1mTwZxNjYo9XgthNBW2lAMy2DoxeEwgYtqn3Egiofuv3Ng7JSPlgYELK4Vcb5eyud/Et2StQavqOC+bnTEh
# DATA Z32sTLM7Dlpmil9kCsHYblS62jTrSQAfNmQCcRxWZa2uIibIwBvBGptmLEFHTPeo3z4STAwAk+Jvfcvx9ss19pSumfmvTHDkwJyT
# DATA LlVhI/O6GgqaarqqRwsaZKehla/OdGs15srhK6qSAIaJt9VmSPKeKitFTg8o8bQYrpOENmfKbZK/yKnx5gFG0Ju0uNOSgxtLS1Pk
# DATA S+7F0Mqa8IHOvKFhQ5R6HBRTS7ZQjt0oepc8VdGr0d5kOBohStqJRKJN6FElWosk88JEWr1E9Jmzy6JlSdzFIwStle5UYgafogl4
# DATA 417FW1vqtNK4odzb6UpOLr5IGSoAQ3xTUEa5QwHEJlNFPWuDXkePG7jA+YeAud2N132/0xbqaiDop3B3qRgO2A6cSmpoVzyXrCau
# DATA 9ShyjzyasWd++NVpt93H6O3sU+odLGY+gSLTJOzOnO/EI0MidwDUtcS3Ynpy7toT0upPM9+gwzaZfAAvLv3Y8A4MLWBjHchVZzv1
# DATA 8uXpX5RmFa5BrFtFcH1QcnwByj3Sfn3Jd6w/oGovVz7JGSqTOGyrPBRb973QMsm1r4m9OZCzjgF5mesnV55U7B1xbyNlueBDnbRF
# DATA cybp32deJ3Vughe/AF1jZGpGLz978fPo8ndw58RHnIsgOAOoACms5EFbD6iuPkSt8eeXX4K2EhTHfwKV8ZeoLv+YB/CbuVYmRTOR
# DATA g32Hz+BWv30OGTxIOXP9OhXmHDdvyruFPqLf5sCV0JAubKHGFx1MrRd+tvxyUuIEZBUMRauOXTpk8x+pGpXXDtpxrhv/gScWefuT
# DATA ohCulgUFuTVOMHOQdFaurI1PpsDOdvCXgjRyirHXWi1xbLRaReNNMDG22vxKIVZafoL5B3VIDcgkORpyIoBEiCvSYob6SilHkNaz
# DATA 2++QlpPCtkh8YrMsfCOrH9nYWPNFWDdojpN2dmSxsQpwKsMVBb7KnDBoeUaxCe1zmIBlOu6bGr/g8MqoOMBeZkxCuYxhMxD9dz7q
# DATA 1lTCMDQo1uQ7+AfeSvStEr5VDOOk4KRq7tJkZnoHp6VkukdYHAALkdOXOM0d6Q5/NKzftt8EUrS8RoX7yGtqyOG09C4fwldpuSxZ
# DATA Cp/jnKkASTYWLIH/rfHzd9A1l6t3vUe8g9M10NFB+QUaqATbn4vPBpXVNCDNbVTBVE01SEbU+4YeVjNraTn5osnTrNNGqv3NwlQ1
# DATA XejwM9/k8LNlAMAn6i6B35QpQCn5NfW0xC4B875YtBbaPVotpIBWC5hKqxUHXE+J3aR6SarMHN/rns/OywFmhK6D/joGN6P48t/w
# DATA KP+ETu+cBiHLCgl25TejgMmUVc4lMoxyjiJMqw0n+pcvfgONQGVkUIVD/o9QO7RfiQQlPufeQGIkbPojfPcDtOShDCdkAhTpSpF4
# DATA 7QNKtAS68n80coZjzz4F2kVbFrYJCLRw26xBeAY5DRikeE4pkQrLfx0BXNcZ/4UX1WuHf8+O/1peurN8x83/vbKy8vo38V//sfFf
# DATA uxrmHRN1dMeEwEHafS/+K3lTHE6CWR72JpCKSzo5sLSX5IsB81HjZfbEFvsnhJHirx4RhtkX/+Ljw+YyI2Mfw3GdGotf67ZUYreS
# DATA 4bxnSk0lywue5eUeAFb0JudkwK1akM92jHshPliKKz8eggM9RE/DReY96dNOHu2mWjE2HIqk3bVY1MhGVpx8o7qy2lS40kfDMSCo
# DATA ahggDELXHq2U1s2AQ1D4qp61KYml+EkvZQKQmhlhGNdgt35/c29/993YxncykZ2o3pP+8LAQ35TYrpZnsvQICTQ8T+OGx4AlqNnB
# DATA 47I9SDaJWp3AAudJm3sf2l/f3t3wEzJDTZlQtGrNfEdMcpcPLJ0BjbugxgGPtCuNdLJXzwMTGhRljYgQH3PXpJkdUobJhmaD7noj
# DATA DWYUJ1fgJ+3H3XLQHkpwHVAQgPZ5iwU7+EiwJ8gT1EQ7N2z/9oDwuuAqc5FnjFpgf6mBZl8FODfEoPcThJAysF6RgiEQACozJH0s
# DATA auYtsgmX7BQWiiW9EoaxNGl6f3sb4CvfRaLes92iqA4Zt8vXURuDDI/QdqeMPubaxXp4HJEPKen9z9A2wNxbhqGIC1/3aftIUqxM
# DATA Wkds2AEEz9oIiuhbjnMZsiPzeYi3cZjhhdF2+i6xwUKN0gHq0M3PhLBO6451mZK8gZX2sJeM6q0d5TVruhSUjA0XFy88/oUvB6Mz
# DATA DKV/r5MY1gvLqJBiwZDxD0U7QGEgKDmh1Bt3ZThzII99u3wMQcPPlldKd1cv4rBjItSUl4Wvb2/tr21u1XcBs7O+tb9tHySKkOcx
# DATA otyEDpALv5ge0tPpC76Yj+ETwnbTC7CYwvEwGLQ3XMwsGNKPq1iRGU3ME1Jy4UfForyBzMriWka8RYqVQ5+OcwTLBMJiwEufJtRQ
# DATA ocg4AoNQtT7KWIpcMT5BeCCjygrkthPE4MclNVR1TTOG0zEcBBQiUg9SzAH0bM4798g/j8i1TAWMxyE0ueAY2YkxxeN5IQRngx4m
# DATA 7AUAf1jMTy6CwIJ60wZU/mHLj5kyxYlNDuBY+zlUstF4ODWeOGxUFprgKCUaaYMMDjexHR5qSrRi0MmaZiplHF4q0VQDpne0KUgH
# DATA zLMDQCZJ1tBTxWuUcR3gMqftYVKRuVDjgakE9iEIMS8LS97tSaGYhZWYN2VKIZQzxYw1pZkh33t47JVfXlpaKhaz4ROzJ2j7B+II
# DATA CedKDnn/5shNXMwJ8k7MrmHLgU3L1ZDDdIVAgA5hF66UQVUszEyWnEs9G5JhFhYe1O+vrZNsSWnO977i8y/vESgxFNjegYG6KKZa
# DATA QAo8lJTscjqza47Typ8JCRA8HY3wsjyjE2k9pa2Q2kMbsHZmT+cNNy0qLIqTrqGsaY27QuyDu4J0jahKd0TpNJHtgVf0pXuNF6D8
# DATA w2ZAFKQH/ju+Y8rGi9FeYE7GMzOrLe3aYcAhZGSqyxHhrBRYLdOYR5jRUqLg8GYNL2OGYRieOmlp0XIg8LioTDkFaQ2mo4OcVKpi
# DATA O9Sp6CfKCRRQR1oeVZR7XL3sBeUrvpxc5WJy3ZcSNxT+WPvrWMK8sVHIZ8306dnsGBhWacBPgSkSVeXAGLDJWX97xelFGJ5HywK+
# DATA g86s7qk9QC33OiYel/61mC9SPcjj8/meXSEi3eSgjmISDwt7f6bI+DDHzqbM05VZNw7vtjHHTSP/LcPy8274+WjmvH34Nw+YU+Or
# DATA w88orwDdJsKA21e5Shje4UrLOC7MvFw4984cV4uXvFZc6UqR9zqR8ypxfdeIzMvBNdwx5r9fpPj9afJYyHkTyX8LCaCEmEgS+sqB
# DATA +S9c3bR25BI/ClaaJriD71u3k6wrcQxVmTPkyovrhbAoqemVXdaoFiSfdV2RTMXa+iG1JLjq7pvSmtZM5ZL7HJwRlk+kPxTmH80S
# DATA L5CaHm7e313b39zeau1tP9pdr8dWoK30TuLwoxFB3GimLtZWl6dH7nqZ3H4EaTYIFsoyWuLpBpVrPTqXtM2C/NCj9FdqObh2ygTg
# DATA dlLp3x5u7j1c219/x7cggm6d2xd8GYmbDhjpckWrQ4iw+VfffVAylh7aqHmQLNCCvCeiqx1bX2TbqANtadOMhXXkZ3Sjl8zU6CmC
# DATA 0ApKQbhKeYRWutVu2PQ0Y9VJeZnoHAbuWKqejONYoLLrnLkbIHEbGZHru/WNOB23NM+lyUXCyTNre/Xd72+qXfgqChRJJM5/NHuV
# DATA CRlKWr7oNE8gDk5MQXQ4Hj5JUHk9mk6SyoIn2TQCkUs3Qxun6aWTDGlYZ2emvoIJ3xUIUs4qqYURD2TOPAZobgmZHIiAtoSPtJoG
# DATA 4mFcNPVIciLb6ox7Dd5P2FMWrOR3gmwxNwDnCljwJZU0XBFjkmtOzljXtR5A8+hL0zweuK+Y1jmLItce3tu8/2j70R4tyf7a7v36
# DATA fjxfjkBj7DpR4JIMhPd4l5NrCwUHqiLGEL1qIERPeQJoKxI/wrvfhfKRmYIgLEQBbm8wPTtU6gy0WCMfiRgYjTHYoPU3FayIRAQf
# DATA dceAo5AgphAijuGmxCg20BgpszV4HGG2bSWSYw+47dxaif8kygjLEngd2ghjW3l2RaMxZvK5AsJghkxQtoqQVSWg9uRoZJSCVTuE
# DATA fJmDEw3buyOWT9y/cW/B4kKPuBB0ij8mDB1sGeZEYyVdALy/dKczwCmhRRMClLOLNCXgZ+/4uIvqmc0dXfsZBFwCWGfUxn5Woi08
# DATA IYQ4B3TcHhjuipAjtAtwhUEm4ciQzv7W2hdve89ExTM0EOkNzFIfSIHUul0wF+Ez0hE6jB/Rw7OmSvqigy5m9tB4NZWHcQXPlM8j
# DATA 6wSUw6Oz+XStXqgTJr3zA8/SrvkzAamUDmC21uPiegToV6N9wSfVgsAGIycfyVfl8sF59biLrHecnPZGgFg7ILgjedHqMP6kZ1kK
# DATA nRbmrAbPDF0gdHLkxPryjQeBDO8QR9GGeN7WZIjUYpBCTjOB3hRXQBpdSMHxVLYfNvZUXOuPSv4eTkmfltC+Rn5axpPh2LFVqr68
# DATA Mqd9ya3KkbM1Ing6yGiKZ2GxmMXrgoIoM0xJ3UXILnwF7zqivADk/ixgfH5ow+z4mc3MrBJEwfTYjA6lRwX6Q9lRqVdmrmQ7JimP
# DATA PzFA9iCfhrxR5O1r+ia+hLinRyHFPOkIZ7jummeUlET8tcwKs3fvcS76CwNNUisZ2zanFeSlTG3c6BWi/Alkhi3gdJUynTpdy5D0
# DATA MPcPV//S413SvTSlUpqF594W8sPMya/WcH01Ll0pfaBXQg1rMUw6R5TQJBvw5Z115EsvUcPZzDNuaCgGi1htlBiuJ4g9Y0i43kuo
# DATA WjOcPNORFTC1ri7Ij8FDRGY+tkfPZ06wR7NPnpn+JLm8SPQoS6pD8XTQftzu9duHBLISp+mjr+U6ma6mpn5h8kTqYMzB2eLR4XDY
# DATA N/3T1ZUkoz6KXq7SOBtVccFrOv7rWKvupv4pq1rt/5NK9hcBkFR1i253zhkSRoEsr0hMEwBr4Jy7eEScDQW/Gw56R5iVm8sTZNcp
# DATA AFp6hb6jqgiBaIW3y9xbxfbzt2+Hjmf/bhcNvPp3f8MUtbQx1qWBkGzkCu/9jJ0JtTloJUFo/JQhWfX4/bD3fUY3bOSOLHassUAl
# DATA FEamenVt413lI8SnqqXAVuHkWmetI8y1cIc4Bya8dtd4JLlZfyiu0/n11ds7dbKG2GrrfHp2jfZg9Vj2NqVHFLCcJZkA6oMtnDgS
# DATA SdNuEIPwqT2JDIGNYgXisEfxZnlpSSFOHA37w3GgWtNObJBcVl9VLxisQqFbBPooF0zqfIq+qOXP5is1XnFT0JJcSVKVCrowT2lD
# DATA 1TcRNxbS9IEGT66uAjdFo+0EQlEAXbE3EeVYHQhQVGBC7I5A44OZS6Wyb5Z88BeLAWtDv2oM0xCqq2lUCVy5ZOGZdhY2c4C2YG9z
# DATA 676Eb0XNvdL3maTI6q5tjGMEy1Wn3QcjEYufYBpERElcJw5rSSqR1OpOTtsTQ68AS881YswoUAGpJE5AFYZ6hsmTYVkShM7oKG0t
# DATA bZkMB0miwriWnc45QjWn6grgrrQui5GoInrVIoizGoBgit9iKa/SClhDolA2dSm3gwsNEYCOm67KcJ8gP3/mWba5RdtVBt2bZC8D
# DATA 4YTWb1oVQNvGEZvMK7XYT7TRau4lVFwNo2cHA9rNmJ2X58S7T1ZvLy0vHQwuzKzjZ0NxKaXkSjTYBg+rSV15LMj/zJo73JCguOcE
# DATA RaavbAmz9bErL1UAyC18IoKONU5NQMTlGYQG3yBQQJ4wu1Ykd653sTs5WsRyi5pASEUH5EBDLJopYhTV6M/gukLDspdQwx9jMLHg
# DATA XTWZBhgal+ui2a2qUS75tRCZpgTe6VI45wIa+QbsGG2dUk4yBtke+S0TmXWhhqRF6c4vik6WLH7TusxgbqT2mfSGMhlXIHt3Cgd7
# DATA Z22vtVHfqW9t1Lf2JT+T2pwckNFpGeopN70RNVgOox2Hs9TPgVWs7qpzwBC7cMNNHaWKy6WXqmpof+t8jEKOsGm7z+hYdJwDNqTg
# DATA 3kNx5xQXuDfZY0mekpGYIdNf/VU7g0fEEkR0BpnKSLmSwDVAMPL2IDImEc9hrTRWfAJ63cQb4LFymmoYeYjMdYBZh2qaqdVIgQZq
# DATA iQfDeH6EZQ3rk/1a/vKz4ZhT37QBmW3INTp3U0Ny86kBrxDbSw7/7X6LOuBG5BrdKpIFR31XHopOHiVVowq0Twnx1eG9WdXp++oz
# DATA oIqqGZvL+0wH5UKJi2Jo/1ywPxighnYsWOv/eIjbVBLJDXmr2THmEnSgTgoGelEY1MvBxU3ZHRmkLHFzMWlorDJ4d1vsqOUi96l1
# DATA ULEa5PnVaU+6HhEGuxPyJzP5rgY85Fo9Y5y36EEttj/9fD++6R2Fc9ZD6avw+oAh436FfHLnoHgz3VqA+ou5DI+79Yfb4u6OWoX1
# DATA 7a23N3cf1h3wDXtzVx3Xcdrv9hltv+EoQY/DclDIOxyzVXpIGU1rKyv5Vdo2Oc1lJgSF2yP1Morf0hAun3LuzJNuSh/JuJ6zKaNz
# DATA mjUU0wFAjfKS5RQzE6s40+f5M6dsjWCsrMoaawktABrp3KdiIReP2+pBMTWulmsMkJLfd8heC7IEErZJ4cbPYBDyhdxmcNZB75FF
# DATA zP5Bro8q9jpNw0o1zsiSwZVM4AoCS1EImqjllueA1Bezej+AqwpBO8RAw9x8Ft5qcC+bLGSeqZixv135Yo5WrHl06nEBglNEk0AT
# DATA RqnpgC7aXuwGXWZs9AIOJPIMXsFIqsxR8kg53wRaHRwbdbrPVTgSY6Zia35o3MyQDBM2NxsyF2bShck1Qwk01SuLCOgSOzmdTuXR
# DATA b3DKqpf2SzHGqnzbhkZKA+PQEnFOadz2mnLlckWiL4kAZvr8+6J60W6HFU0mnrz0epfVGHEAIYQdBXlllTGVFlpeN11DKVuUGXWc
# DATA tpYl5tRaobzTThJ2HJUEwWCBeOE5Et9hpsV31OcgnuCRNA4kYhl0Nm2lTs7wT/Ziaj2PnFx+GcV5F9Z1zZbZttjmagV35NsVMv47
# DATA Ml2ZRbch+jt2Q0HIcWzwWNOJdcTwL9Y8wDOKCIP4q6T30270t9HdO3du353HG72+9X1DFtJOqeDJ0QNFdL8wjn8UCAOvFYzQgHLz
# DATA 1kEl+3vxW5TRJEtfB7EklYceYpJy2KxZDpvmMjkOmvbhRRnTiK5lPrD1R3v7rb1H9/bWdzd3MERot/5or85jA3UIVS0Yx8FAWfRe
# DATA LhyG7J5OCIwZz85xSZbMbhcvaqlYPvLTO/+nNdPkUC3SMoZz0QXtKlk2doaY0ECa5gUmc6Kt3YmWCsNE7waMF2UMF11IdKgde/u6
# DATA Pn8U/PpyUdT5bpkpAXIpc+MjcnBnGrIjzQZ3oOlAUNo7wQqDyomkMWMk4o68VV/njfxfH23uurfltD54zgewNJ08YB22vn/urIX0
# DATA WjBnYabApyW/m8/EVauq+owXr0AiLfvGmIIeEszhcnGRkVMtdVEhmXOOjeM5j8nJEgJHdzxpMa9tMWNN/MhkYhell0g26Fpz0ife
# DATA Mw+4zObCf9k/EhpMQE0jF4/yEHCdyeR8PKKJ+D7VhkQfwIb3k1YH3uPNsrH9gy2x8TfqrXsPtte/V98QsyVOOhDWsVbwnwfTMX5Z
# DATA cOk8lNtT/56W3TOFYny60Gn15OHuvhcompnCj45BXZgPgmJ6hri5PAFRGjN3M01QseQORXXTSDHHB+xVcgam1R7KHEk3Wx4U2k/z
# DATA JZrKY8/7C7LhZe/uHJv4q7BqXd1KNbc9LMuq9RVlJXwVzmLKeJp0xSqKD/3zN/HSZ4QTyWiYpAvx2fTrsN+H9iJyKKgs/Ke3+YQs
# DATA WtdnS7x+6+AVrZPXY0u0jv9rt335R+/Nm4VnsWsKk0jZs04nZJm+UKOvXOCcMcuilj9b5dVtb1ewK2Rayr7yPF5Bp8hZiSdNp8j5
# DATA 7Ffz28VexlyT22jhZ9XLUL/7IRW+AcGyl9m/ZRnguHJlWMN68r+eZiyca8JTTIwGnPxLGM+uZkaSmQK5FSfjcmbeveuwD101J983
# DATA tqUM29LXnbAwldGZ+QqJrqZjW8PoCPo69i8FxZNKpeL3cPiF9A5xtZQFt7mijj803M5DtgP/RoJgEEpHSi6xNXJKGT49r8US2CSe
# DATA jVySE66EcSlCmBQL13VnzDX1HBJpGTJsGJkcUcfAiO15qLQHR6fD8Wwnzo3N3fo6IFigD0n94c7+uzqOsifhAeawZVhWGSXVSUgJ
# DATA YzBC5EeAuKIByortvESf0VYCTrsqRkaRjvLBzRcKs7v9Q6NSIkkjvF3GKocDh+2+1LRXuxypW1/aQLcfrm16qkq0W+dHcCVNeq8/
# DATA oXtSH2Kna6KCCuNJy4snryJaNeSKyjhftKgZS8TAo/4tjPzMsTv95Lp7kblyEn1BrNzfCepo1X+4ube/F3tbkVQ3zGrSVS/E/iy9
# DATA S+/YGr5P5abH75qOqRl3mSdG7fHRae9xl2+2XBe63UbDwVH3TZmA3lCnvRpNBwic0NUt9iBrTHvAcRhdMKZQ4pjDMWx77eTL7aWp
# DATA ZFTH5nSxNqrOpaPx2EI2SILzBNieCR0RqOaqyFouUgWeE3LSFuUVfmo5g+ny2UMvERxXa/ieMRP65aNT8WIB3ytmYIBbqdxEET46
# DATA tP4+oKivnU4mo+qiBnqv3l6iULdQYVhmuQ0qYw0THNIh+RbqktlvC5DmmR2/a0QnVsGzStB8Uga/zFGXgjOFmIrqk2rUsNxBVFNF
# DATA R/EejxAXSJQ/jpdXXq8sif9brj6DpxcYIuNq6onpwBvPHLAIErfK42E/zb3ErWl4ckKBzc/izriH6YjJSFmWOqDhSOoPn8Vn7adl
# DATA ML1DoeWlM9JBPi3zeOPb8YXbAMWcHp12j97DGiZi7mCo8frDDZQuBdUhT8X/HncBSeEGr7ueDJiFRTS2Cll5keq8UawI7jMojGt/
# DATA K8PNMSXquDJ8762l6nKxWDlCYIZC0SkhfmLkBFGhkGig63eQyXNgs34geBtwKfFgeYWCUceT1qg77g3Bky5eWUrii4u0wxVmvCEX
# DATA S1zjZgJ7wNWOPtoW6mcyyN1zIqJl8deZouN11/g4cPvGj2WwBEMwqNTZltqE7M/WG8/UG6IXF+ot6BJkz4HF0v6GPASuQHfNlS3S
# DATA lLXWRtJxVVLMvlrcWdEboGFgl5FnFhOgh9WVyvJy5dtCRBn1Bt04B1NQBk+YnfvbG/V7j+5D4TMxfT24t02ORrWlGGdR8oP4jaXq
# DATA G8jwVldvV8X/jI+L084IqVhGxIX4jZ4m9AmrhiLTquOhkinLEAZbXYT/6mc0M9VF1gNb3us0Z7ILNFO6JkkWZj347GIWTyZhqiyF
# DATA KXFZcNX7X437ncO9bP/iKoKpFHxKcUzYbhSAvy6B4RUtyAr6cPESMD2pHoGmRi1TGZqq98+hQe3M1ijIy5mt2wwqonLbxC7cyCZC
# DATA FrUh5RjtGZOXV/mkHycIKiST+lbWxidT2K07+EtBQt+BwqDVEqvXahWNNyuCvlttfqUQqwh3oFlCXa41YqVPL2sYaAJpQff+mKB8
# DATA JnzpYU2Gtr9Mx13Fl8vTcZ9/4dtAGYDJ8QQDsUqd3cqfEq8qgl4YPgJvkmUOWkXmNU26ZeA7+hvVRLKRi3kgj8IQZkMzY2bKZSBf
# DATA URqicGs7qAKTDjCGdGk62dsORDFK9IgcmJpw15oiez70iOVYe2d2GlKq6inWyVYVGhwZUEywh/AAQQzVrsfilwRN+lgW/0DpRCNO
# DATA wbeKDaYQpBQXZQK91jrTs1FSCAKMY72k4cCPBp45fjf5ZHeQCPJqtZOjXo8hplmW72f1sBtbil80umNhUrKJFUBXMP2cHHMxePoa
# DATA vJzkvdQ0YtUipwclW9sFvpiouXL7U1RroV51LHh66iVQ/Kwp5vsCflYWOnop1WkyMKgZa4HbOoM6JACY6u1VFtzlGRntueDN7iwZ
# DATA +jaab1aOXKFXBtvK6JCBF+z2BR5evWHNIU0Ak7AHes5Z4G8GYWb2Q3J3d/RSdz1fq8amQSWs2xXDl1mpsoyJBI1HjPfVAP2zkA5F
# DATA Yt044RwYavHs4cpD0ciczAp/b2HRabOTdyNmN6sP4Koj+oLpIrvp+RnRrK5YJ74Hoq+coVO6VUzfJ+ReSantIabN8qMMHrbFiyvs
# DATA HX08+8BJnl3CH4WaTmmiaCw1sxs0RIC0u6VB7tJv/jpWS4tf7lA1qlHaOsmaTUu5RNjKJjmNuSVEXdGxFpqNWi3sUqsF+7DV4h7B
# DATA Gie9k8EUgRUL8LHdr+xt3t+v7z4sRfr7O492zETz9Jz+FKiCUsSpWG62xE3sXOtafP8Xkr0Xruz8SeLC3nkiaLUOrWhXTtCwDB93
# DATA R+Puce9phv+nDdVrpelVoIa5EmMGuieuwglmRHfRntOlGtGjy3+OLv/84meXn1z+/vIL8d8/Ri8+ePGhePBcfP30xf+4/CSC5y8+
# DATA FMUuv7z8+PKzy89f/PrFP4qi8PtvosvP4Jfn+PLnl59Wosv/V5R5Lqr79MWH8Pbzy4+h/hcfWOUi+H9o+NPLjy6fi5JfvPglNP7f
# DATA RZE/Xn4ere1slsXTL0Vd0NLzN6FfP3/xT1CReP6R+Pxr8e256IHT4efYYVH/5R8u/4QvYwUV95ZNOty19fX63l7r7bXNBzwh/ybq
# DATA +lJ06hPx9zOoLde4udE/48t/FOWp0cis7sWvcEbe2d/f2SvreSlFoviXOIqfiyq/4M+/Es/ptQ9Eg78Oz95zmL3InChnOl78Ug7g
# DATA z+LrB6IULNG/iImjYtDZz1T3rTl78UtvztBlvfW2mKvWQ4jtuQcGo83vr+3Xcer+v5TFwwGKfv8evspl/wJmQDwEynsO4yUrCw4O
# DATA OoGPjEEu3V1aEl3/f2S1csbx+3PRcTFir8PSIKk7jh11SPTLy9+++KVYW6LBecgywu7hpOFk/ol79Vsc7yfi4/Ld6Hu9e6kd0/EB
# DATA gX6lbZ3fig9/gH7+XJT7tIS/YvOfA2F+Kr8/52lEAqxGoN9Oqovsc9h92j4b9dEb0OscUih3zWIW/xe1IHolSPV3QDx2z7CxT8Rs
# DATA /hwb/kAUxrrEuvGrn/Nyff7iV0DpbgVIo3/Gkfzq8g+imj/iTLSnk6HZy4t0pizZILpQaQ4t5IfLfxU1wzI9F1ziU49xBHYKL+Yf
# DATA kAJhJ/4iY1uLj/8zuvy9WJOfIW1/jivxmSj1hSCfTy9/h79Q278Gdibq+gyXV1KZ4Gq/FFWKLsCv4jdBlB9W4ND4m2/+/eX9m/SF
# DATA DHT+1baxJP7dXV3Fv+Kf83dlZXX5rnzGz19fXrn7N9HS1zEBU1C9iSb/D13/GzdurHfHEwrF7kbspARSOOeV1cZv0i12n0S70hIn
# DATA Hb0oTAKDtntneJ+V2mD5nSoiXZ58Bvcn+XmYLGAcEVhz+r3DiB/D5UIWGavKtEipnpyrj4KFjuB+sUAVsnQsK6S7dMkybLXoYVKK
# DATA 8EbDSm5xFRgkSb9wEy4GJQQ55bDc43avD/c2ZtK1WEginwCPFLzuZ8gPJS/cqYuLAHBewXM/ffHfmdsCq2ZeyfIYCAt4cHwJBcXJ
# DATA SCKbJcN9isxWNPEhVCVKfYZH+/PYRaY3BG4x+EIj5pGAHyKMBRI5Qmq0GgxJXNbaowmMZjidwEOyOCpU6zuG2wviiJNd4GjYycoi
# DATA 58xQAEm7QhhX0plRU2Br1O6NC6fDZMJwHvqnEiUPMpcuqcXKH5C8r+SbbG8Rb4NvWu8xRQjhZdWossjqGlGxgZiP9znrVTvGHpzY
# DATA jhAvUZzMI4qaxO/xweBgfLAUz1TR0oUFBR8gEj6ipXwpRIoIhTkQHkGcZvFRyB54X/j0xT8AMYCA+RG+IqjEzzM9MpAkYFQ+BMDy
# DATA 0spqdBP/zOzwv/u0x6IBU7DqPIggsvNibGUpdqIk96kpWgqZ4xcgXEYPe/dUqr/dbruDnlBRMnTZESx99ydTcI8B53BwoZ0mjFkr
# DATA UYzB9gE0VFEE0CJCF2uMn8CLUzwl1cThOSj8i2qhracUzMJ8IH56Z+nbaIwbDMHPAT6hb0Z3gCaVN+6uooMNMgrVrBzVtqhlb++B
# DATA jDZJog5mrEJM016CmATgKzRh3Pw3xTYBNZFYyMFPu+OhzGpAwSVcnnasSlh1GHeG3YTwDcxtE0tHyJkjgb0jvunNZ48lZ7Cxicrj
# DATA ccogGYHE+DGwRaAiRzb/HewFoC260T3Pdt28jvoVH4B5wF0eOCsKFhfSc4a2EOs3GbRr23uuc61efp3mWCv7Dgz3IJDw6Z4JV92P
# DATA 4JQyZlRwA/HkOV6Bnnt3kxyc8mvpBSeUIlki6RMJgPgABkFLfuDvdET+VBq4Xo1gnSQMQxIdDien0e7eGm7Y+vrG3tqb4oDiFDln
# DATA 4CKIv54NO9N+DzFzDHY1mh72e0eAaOwRgfhJsDGLHkL8hplZoKaRfF38JOlp1IZUJ2T+TZKqrFPyS+1wbHTulZrTSOau/DdPF6HP
# DATA DTgOxDJ8KWSfD1HY+VDqxlBhFxJ6Xvxc+mGCuTY4UXq3oGW9Q14CzlxVOl0QZApeKiNRVwWLwSK3JsNWIgoOOkkBG5TJwWqUHGy5
# DATA CaknJWFUBsMnBUkblenkqFiBb6IXZ6PCDN6F8t5nEerd/kizwFf8kOAHd/V/gtv6F6TefP7iH1El8cGL39hZkAJnoAoiGZ3PFrgM
# DATA y1ea7KWP1auJcbycXTBlSQwRJ6hjMYY6EoWHZBTOjeB0+b9o6lBk+h12KnFkL+QoSvYyhCyl6hET/IGg4c9RK/LH2Ot6wCc45AVs
# DATA vOD5AcOcAV0XYsiRdXQqTpzKqHtG9qPeY0jYCV9ZQOl3dD4q0/0DazGsJ5SHUra6CD9bsCdz5Sm+/P9R2fUJHq6fWIIeCIC2PGuK
# DATA hO6citf/hJcbNasoJxryrBigREgfWfIZ9dqPGg6YTWx8QBAgxQT9VOx5nCTiDM6Y25PhWe+I23InTtVj2ULY/JG/WTE0N+w0a5UM
# DATA xEKsK0mJmhvJQDbOYmWTXnooqTfskTNONwrNLow+SbK8TIYkE58SqiAkReILutgnoO8cwR6vYfQduc4jDPFx72ktrkz6STkOrCbC
# DATA JQ+TynEHOH/BbCR+chijYUmw9G77zM2aBc/YcOkNzChx3J8mp04YILSXnA+OCrKMGMNgWDCiuYeJ8smnRccgd9qXEKnYN4aA3A0l
# DATA xtS1Yh6tYPOSwll3cjrslBgHwUHgM1OUUwErukxmIjduhPDEvxTevf3GauBn4GfRf4mWhkuvv57FYze29sw+VwUvEEf575Wxw7j6
# DATA ATfd3NpUjCNCG4G0lSBbuCvuVA7mmKlKqhDSCrsaakgxiaFmvkqsA076wUkhbnQGSfNgEN/CYRreGXK9un3MSA1JMJTbqnhH+eh1
# DATA x2e9CYXeF57BL62j/nDaOe63waQ/6pHVO0bAAFo38kJQhTjhD717cjSk1/gttXQpr8oUENRPSjjhdqJ7xkmOAp0DMdBIRGGOxqhW
# DATA yUNGSyD5qdJGsu3H6I4iZhRYHH8Z8xeVv4MqqWDCiVn5JS7/GYhDGW6JisRx8eIfSID/HA29eP78lg0gX/CFTtBgWanPnpMlE4rE
# DATA DjKcCfcnx8rwPLlFin9Bkv7k8g+iMbBYfaANcD/HA8/YDFb7zO6uEkJksV2qDUJ0Kz8e9gaF4/jZexdgP38MXvrkilKypl9m96gg
# DATA rCLm3mVeA87mhtSGFFSKJNvJIQiGlHA2FYMVzHZ+xFaMAFAjMeg4NqAhK7cOys1b39VPKiZ4ZPPZSgkSh2Jts8WXNJUtbRrN008F
# DATA Z0D/5pgDJKi38S38eyvGWAikejkQM00srnY/0eig9pmrK/eKy4+Lj9vjxX7vUKcCXhSPFy25MK2QISvKPEGKi1LTt+RK3cIAkPiW
# DATA eO1W7MeB2GFkRt4hV9thjE3UnJA6Or/2xPERi27VkKXcAi5G1I3VFvN2tzwzcZLhxGTeNcwgGekWT3sEbnNjmepHbASsXafoC5Cw
# DATA zqPSPjrrlhtEvM2GQjwFqCCucDavcYhWcB10efgT3BM/RGb3J4vZcZ9ILKDO+vHlWqONJTI12nNsJsUD0fr8MV5RP43W1h/Wlbo3
# DATA QaO3OMxG3SNxQRSLSDqTp92jPUxq85PpEPwbI9CZdNDX8WhCupnktNvvy99JfyIEwfaITjEciI6RPDgAGjoQ/2IjcvIGPbxhPnsN
# DATA nr32GvfQoA9KTsUd5r9xcVHSwq1YBhHaCVLjxqNBbyJkjQ0jEmK3axvS9h/smXfkg8HasZBlahzxVR6CiNhlD7uIw6W5tYPBD9pw
# DATA WgTLIm+yOsMhOaI/+xBIIISk5HQoyj162E7eqy0J6e5goGa/dkMwOprTW/GNA1AS8UF1d3X1ChOEmyfX9MiJMSZF7Csxae0+jKmx
# DATA DzWJt7YH620hh3fa49rNsvi/aOl2aflOdWmpCnzKGvquICxxbv6029no9tvne92j2u27UGoHlPIJXAZqE3HGYv2bZNls0ux2O/fO
# DATA a9j5RE2sMxeB0JgrRcXkCoiRWBIUyTJClZ4pZyigA4y/AHwTUu9NTlWs5lhKsoavasMI5TC10uIr6w0tX1Y61TGQhTK9WWEiCUMF
# DATA qqgx+IiDNnNdjPwokFvKGuf/KGVaDp6syczKfkmL80/HOCnuW6C0GoVDSxx3VDXhhhuzq+1qV6R1uV2x9F3tCmq82nYkN/TJ9IH1
# DATA 3JVH55bTtFTVzW7GdFWfr02DhIymjRtouyKFQVEz30LbFVOEDlfshKeSoGmOhEVNs/4rD4PIu2ol5oV5U4e2+EgnYchRmMEkDWhr
# DATA cnGuEKyif1dMIRned7Yk+mr0vW53hJZKiV8UyaMYb9yQ03tw1J8C2nkEnhmHw0mcRH1AI+ALSVLxs6Q34klfBpHytqwak2ntZgr2
# DATA 5EGZxvCKFgqKvOWtsrAvzTJ2ukw6CHiaLBDKsLKJBF0jCfOknwTyubP8An5KBNhmjARlF+tX6HMI4ykos5B54csX/0DXxxf/kxwz
# DATA 8IKJxnm4YIqT2UkBRG7oosmG1Zlm8U3zJ+hJM4cb+Qzv7rB7NRzdnqe1pRi5kvc1WN9/TIAlmMCVVWQkkomXH/fgumLwA51yUCKQ
# DATA dKP+8KTiuOzHl/9qOLaIGa2KC5Th14iQfDr3aJf6rkfOut3YdIlhh0V0sdnc2ixphwrx/2xuh4hdGEjNSKWW7nS5/H+ii+L0+Enr
# DATA ZNoed75CL8Bs/7/llTt3V2z/v+Wl28tL3/j/fU3+f/tdsG23x70+AD4kYGiBvKGMQ/To7R8IKRaz6fJxVCL9e29ASWfBEjGmBNPn
# DATA WS6Ax0eDSX8Of7/kdDrpqRcoXmY+D0D+DthFUsGFDjsU4TXDb47c/sLeceLwdxzlVu9ke110B49rz27eHCYySYA4Xx+st9YeoMv8
# DATA uqHwnelnt0sejcY5Bj5iH5NV88UHcNvWERCfSpsbhmOI//4GHopXxLK+GQX46bEQup4ATtXlR+Ajg/EEP3/x63imD5+Ys5ZxHMp8
# DATA IBKC8LSHZkpjknfQdmOha9lIv2y9hjcrT9qCQcvJvrO6lAdQk96cgLJ6AD0qpicUCDSyvOTB7Bud36dS9acjG61OV/Zer993gSR1
# DATA K1nmNNuQRrdMrWCSdpxU7bRPH9n6aTDFovX1Q9ShAzl8rgKEBJloC/dLWPLEMRO05IFRjczfZv044nzWvr8uY9+4ezgcTlqSnRbE
# DATA tJVYRXY0EdcjscmERDPsC0mmxioXT/VbhrmWNYAENB30JrVUBY33IuLDalWWpjxq91po7zPLDyMnBXL7udwrztrj91CzTi8R6guB
# DATA ZcSsedxHtDwx3WV08Prx8FBscDFowOYbDZ+Il/rDJIHp6/fe60pFpbiLTcbtQdKDYw8vlq7mUcziy6sdmRPA0pXSVGS4ULgJndNb
# DATA dEPMmtQhQn+UqtBUiEWQp6LTo6ysk9M6+lHUZHoPmsEipbU6GKTqDe0aTc0hgMrxrIhKbkScM1eche3DftfQMu4Mk0ltcZqMFw97
# DATA g8XxWVQ+jrxuWM2kqegQEao8hQuQoaYztJXoEW9sqJhSqAuyh6u+VIl5pajLMe2lCuY5t9aJeglpI1Bokq1Kfx4+yijIt8rEOYMV
# DATA oFDe7cgDshRR0LLoGochdMX0iXs4f3ty2js6rZHMVMEvJSmVmYnDxOuELIjZp0ga4qMUaxM/yk8Awmif6YQTfPxEFMIWCrH4YpsZ
# DATA xAPvBOcK7aOeHZprNNfI5yRSTtP3x8MfKujKl8BxQIlIpgnkFacptywUGe1yPzNqDNQX4m3/HhKp2PHpS45G/ph9pARPe1NKz0Y4
# DATA 3p8pFvjyC55DaQtR08sPymKOrCKCKN1C4pG9ErIy1pCoUjOGxRGODteWjtIf4bBItFQPwXHTDSymuVCOH/5AOr2kPT5rAf8FDwom
# DATA VSQ6+wwshg5BhqwWmzFCTVvg6AtilzLrXxM8RtYvU8mBbAE6N1BhSCG4Eq1FIMcJDiZRUseAuop+vKCq6Ec9dsA3WEbHhbw9Gvb7
# DATA DLBULuNpjH0j3l4uC/ZDNFdDXEjN6MRveMJAWpGRoJ7z2trR0XTcPkLbxTJoy2jj6GzkklM1i8HUGXKnGS/AQhhvzNo/nmxjaDSx
# DATA s+Ledybm68lpd8Bg8xw81u71Dc1luDN2702TagaXyLmL00heb1t0C2cv5J+JzfsphL9+ZNP25SdvRuSfhD7Nf5QW2FQRBvkB/yAf
# DATA fglVgJkUnKLRA9ICo1U7o1C058s8khg7DPcAINQpm85XjtGWE4ks+C7TUgx3CHHBrqke7dYB5nqjvpsL/IuroSElFf7aWK42FRaV
# DATA fFZdboLaFVD24ybpEc3fTZYpa2WWScFiXM1S0zGbzxJ9tdPb88vfooM7UJFvGf9MafmLnhtfvCiW3RHQwYeg0h8evefdy8ARHiFM
# DATA BnyDFN+2W+u79bX96H36srvxg135eWv77e0HD7Z/YEkqhN4vxMbxdARQOBKf5HgMtxfHsRWx8h3wk82tfRP7JBsLxcdDkWkA9But
# DATA zftbrtL2e93zw6EQjzZlTwvFbEiWuXoVRmgxZoUN37OvpbBMxpyBAkzcNsXDAvynxE8AWKVV/2GGZtqTBTUg2ctbGLzJzACLiZUQ
# DATA gwKO+B+Gs76Zzv++RDSEF/+AETfEK8PaqNg2e5jbyTB8zGfPyAC7CZsczFaV0cG0XWAw7z+hWu2XqTq0wAClRBH/pdkYKFFNuX0C
# DATA rohfkQkgU/+/vHTn7uptV///+tI38f9fy79XX1EXb8hAPjqfnA4Htxdu3LjxgFO3QyYgohLppFaBfcKp3imNO2Y4QDg4yGswHk5P
# DATA TlEiVFJzbsPAaTsBg4D6etY+IksBAL+gHgOOHPoR9L6AzLILMcHJ5B3BGvvXAS8gREj1GVytJtRsuvEBeIZlbcDGpuO+aKsypt7J
# DATA NrmzJfgZDo4F1QHiPUYr2uEBsYmDvzDm+QJlJ0eDOtvrW+jqLyQ5I0fCwvqDTbgx4Zr3YYFJ5SIljHhhfXtrXwhi9V3A2trf3X6A
# DATA xW0xBJSp42E/Xtir735/c71u38EYpA4pRqkRFx5tbe63dre397VsE3IWW9h5tAspPCARaUqd5cfLouX9tfv1PQyRQi0GZ3fpDJ8M
# DATA UJGDkVKUZJJhaCnrRcypPc/5BXDm6A3EUjJobe9Y/nIkyHkgXiguPFz7YevB9v3WvXf3sUkjbF6pbSmF1Hh4IuY64ew4Y7nSgqAA
# DATA QxHR7EtR97EOjxG7YgfCJ5PT6BBMbGIfiXkYUZmkxNk9pFwqxegEr8ntJxGToYwEhz1G9zeiuBooNVs9yPiID1gZRVduO8GGlUcV
# DATA PVxg+yjEbF7xRVabGOkEWTvDLhyiPZnFXHZC6h90oTSFjVHfSVcGQvNCi1pwTnRSH86hRatOOPJwxex2fM3NI6QbP7vP/d363p4t
# DATA djsDphwpcl1RpSDH5eTcHAxBLYYRoPCfQuD+LauxZlhbDVjyAeTzreHkbSAHJ5rMqOBZjLOE/jmUWQP/ojq121kDjG/RI7hRIyUB
# DATA kjqCpDOUS2JAyYt98rg3RF2cbKDBtTcVegG8JJiF2FJdTEMDPEgQaiK1IQAcSF5NgmDBfKh9oWDjPRHyZaKQCmhNK2BAflrAliCC
# DATA 1noqO1X0R98wRtFsyILg+nTWflpYKuFSlN2x6JlpFr0qK8RZqC81nlH7tZqolV7EbYxrCE5pEKJw8HRpqXzwdPn44Onrx+LDt4+b
# DATA nDINyxbFHXRlqblgD4IXBvpdCDy9FTWexW29jlgTwOgTE6GC4jv+vWgWG+WV1arbBmchXKMs86KihVDmPsxpyO+EfFqpFpe7kX9X
# DATA 1WE4Pi+wHeOxnKepDad6De6X2RvU4XnGRrVvGOpOYXpYSW+qYnofwzsdyVY8d6jY2U9KezHqdznaSk/Y6BRh0tn7k4vEPMFwylOC
# DATA btURm/X6XNWzckO2AfANz2TxfMiKoYnmEjdzLOoI5PaDQ5qrtDal678HWK3E1AXn1m/jbV0+pnlr4LxVm8E0jXoK0B2lwNs9mZ4V
# DATA VKUNrLCZWbdgDoWZPKLopxpF5wzViVq0VA26fLhrxZnA+mhSBMuL8pnr9JJRv30etTGirg25GaIbSxGDDdyouP4H2SRreAV6qWyF
# DATA qGqQsj48PAKVB8kmzBXkbUKyvhUtyx/WxdQD3+l3BwWa11AGDyTdvQlm1LDKcuI6Jn+8YGMTblqn7viI+Nvy0lLgHSIA6txNLLNo
# DATA tuJ2KTGORWPL6MeUfkMyy2qYhTqVdvvtUQIpTnC1xEsWVRaMdo4FOSSn1BDJQ0+ACIM9weOr6I0AIsLPoCO7krqMduUj87j3j5QL
# DATA wc6P+oIULHnIcLKUymJBLMT4JcJHf3jCTJ89HfjMhZypkKookJFTchVMeeHnhMwbXbk5QMd7heAlqtO15EjGNl/6NZYBzXQzKvz+
# DATA uBNWr/5gd3vrwbtSp2opW+s/XH+QqWz1EAqUKAZ80s+SWXUZqyoPQbnQebglWNFn7lLpxasQXJEMu1SPrQSj5Perf6Hg8QDggCxj
# DATA JdBNQ0UQM3LUhxTGxx3XD8rgUlq1etzhuH6fLltI3QW6APHdCuI8JjoIlC9HJO0U4gbICJRXbzI+xhM8fu3d8mtn5dc6+6+9U33t
# DATA YfW1vb+PybWvcnJGZzyKEU30SqB7CKTMgm/UFHlJxCqiNp5OjstvQDQqjDypxezmIWUQ7pP0PPKHxWhMTGldY3/aRJOLKtd2dupb
# DATA Gy4ppjpYqekGjSr1tOo6wKfMf8wQ1GQbkrjiSjkNebSUZwf9WMxbs7iBQ5gkIO7BlSmbwgwmRnnnJLqVx8rktkidYpycVE7IDPDr
# DATA nSneIPCTxWeZX2VPjSnO0gxJpYkxOnR30xafa+Ls1j0cNCqPtta+L6Zh7d6DepzKgmVf/KWZZfra3TB3gaR7/X0LMe3zORqOJawI
# DATA Bj3Zq3wmeABDIKHfIGBmULmA36DjhFLZa23u7dbvF2QlEmsjNYolxyzqG8B0cNSmi4ZZP0N9WIot2yhHvU+63fekQOO9X7bfd4YI
# DATA 6qmarAduGwW7dIBGUw042SOmYGB8UWE4yHGbNUF/xH/BmDxBp7fCIfLsxgpdWFSJRhWKjYXU1uEiIABTIXD95noYPCyd1Wf0pjvo
# DATA 8E0GJhmyzRbGcRn+AaMGRIOoeZNB6aPv1d/Fn2LyPNfzfNg96Q0GKRXdq9/f3MpdFaAXUJ/gyEdAD107KN/wR/K0EHLBd/Sv8plD
# DATA rzxRcWO3vrG2vl/fiIw+NPEMFiUaXC9gOxVZfSGuP4JHJRrTytrz/KsEhPLvsZZBi26vDcpjIq/f8yoA1PXJzL1ci57JFilzZ0lx
# DATA Rs7LKr8GUu2xmENZCA2eKh/JSz9olaEpzJ0of6yc9IeHhfimVGo0qndXQV+EhVSpYMuJkFC8t2+vaOgwahLET248Q5uAIC62KgHf
# DATA 8VidYWbFd+jKY4jxeKwH+J0x3+BGQmYNrKJhvN4sFq/9ogxzoc8gQxrvdbOmJHgghRImX+l4epkjKu3UST2vMo4hxueY9AbT7kIg
# DATA 0MVIYZ3O/3OyT/N2RGipSJsVYM5wLxLc7kcHyc3CW9XuUzCOHSS3im8VGBKm1TTQY5o3i6JgDQpXbha/ZWetBmNN5WGxGtb5aM5K
# DATA 3Od9oJMngtTfR77yPkt57+vAyPcBY+mt97rn78ORCUoyiFl+P2n3J+93EoQOgME0lpvY8mbKLMstRoVXmobHG6boPrhxEMfF4Kui
# DATA 46AQwRqK0d/WotVqaoCSw1PpHXdPeYKkt2GoGkQRGYI2o/CM+o/oT/gJfmLuHuALxAbwAHK6foGYkTXxtCSRXuhGb+xFOm/gj/Kp
# DATA p7ZKxiHUlDEofIxLFX7hrd5ZsdCeTk7FFv8pqhIFoTSqtSYR16EggO74fbGQvaMi0NjBHmDSjOODZaNu81B1W4i5DVFZ44bgWW8d
# DATA HFrEKZ7v1dd36/vv76zt7f1ge3fjfUz38j4fm623xLn5viiwUd/a31x78P7aziY9W3u0/8727ubfr0FapKJbKTemBlNs/OhgfDBo
# DATA 3orj+QYwW6hoHCQHe82bb4lWZ4ky73+rGJdShYOsbhwcds//zhikCQGV9v0wtmkgq/4CwPKI15v8V9Rxq1Ju3qwuLsLUJYvfrTZv
# DATA VelT89Z3vTn8bnbvny4fHjQaS+W3mjcbUXlR/Pe75f8mrUXeexLS6+i0PW4fQYA1AvOob2I/YUlQkJoPIT5iEoPcJpiUfhs30+2V
# DATA iHwcrR9eqUXLK69niaxKoNvg62LEOTsTivpuJxNCcq9E+6ddpbC1VHekqQTPEcJqR7eKCsDwsTxoa6nlzU9cheVHytw7Id0wvAGQ
# DATA I7Kz8Eh+vuDLbR8Qeyct5YjSYj+VgrbA75IRPDqbTsD7OHqAryAGfQn6ORDsaIIdBu8JchIQX9sTAp6PJu0Tw/Q+GiY9virraE8S
# DATA eXbrD7fW1iHl1G59Z3tvc397913KCzyZnLUHiwr1pqy669rPUrHRBJ0vOt+BNlV38hnFd+sP6mt7dRXtKc167LRS0IqnWCZiEidd
# DATA 5URIJdNDcKldxBYXn+mGLxalZ9AircVbyq2jha4btWeul/6F4QRPOGVJ7Vm8dgTnEKhFwIEDAlIAH/XxoMPN30KJtgSZ20W95XU2
# DATA EFZBIC8fwbM4EKMbPxJUWF474bzYegnMe0R8QW8ajp/svVNQTh5GygwQwsbdZDQcJF3vBsrPSSZauXOXPUngiqnWGo4/URys4rrE
# DATA lRYQZ95GM4GKTaIyjmGVWxdQL69CMWIr4BixGkb1aJ+gUktTcsFpVZTgo599RRwyf3zQETxd/gf4ZPvEidYc2212xu1jsLX0EqwP
# DATA U2t6hUbiRJepqa2SVxk453WAsYAXuhX2xc+YIcmSJN5UU1bCFIjCs2JNijhy8W/xLTE9Zs0zBvH9+u6ekBqU8m2M9+7JVLDuwll7
# DATA BIiqXJ8EPYdMXholaXBegJeATpdXX1994/bd1dfJkgFPxUmEVV6lLzx31KVbUWGpVBT7oLAalXF3UL06bNZyp6lmWmzC166gTzdq
# DATA wscpgMKs8eMAYdzOgJ17x9rFiCstUXVzTcPePiQiZKpi+d/YvRYif5ho8m9esy2ecKyDp5U9KeaiVFBKIz9/9Ghzg19F8QI/5txZ
# DATA //VRfW8/vV+JeDQy3VBaMmL+TJw68hsnuVVQwNUZ3m/sABFwAlswcLfFd9tEJsacpXvKrxB/tLW39na9tbO2/05s9SifXVMW9qya
# DATA vlefnjNFSXqyDGhWeobaYxcNS5dPB8QyiERVVUI1lWvJNBpSnxtLTUfpR8GiaJYz04OrN4rE19d2dlp0lUKxOoTxBZ7OtYhGwvBZ
# DATA pj5JKWqssRkhFKCHsFWuP9Kt1uAKcQwIn8/url5ITQNrGPwhSUUAwuRSHiADQJbZCJUGvevtlUwieri5t7e5dV9OAJ/KoKUAzNez
# DATA 9lFl0H3C1Sn431LEXrcl6X5dSU7bQvJAaazTOwHRrxjwHUun+5IQ30npWqXmLxwUb1kR0FTB3LhFL48Br5Ah9SUmgiC7GCtk8IYE
# DATA HAT3QAzV1isHziuIOsaO7IKTMCZgIX487E/PuuAI3LBcBJV3ZANfJ1UUfoLkTVRj7zioXCkYWwBLMnOmPE7wQMpICJqIrl+eAzaw
# DATA mLy1KwWK78YtOysP8mpcFFLJSrPYNDQ9ahuK1TsfwcUrPuwNTIhHAoRjZlPUgI9Vv0l2r25BnID4HVjVxULIe8H0MoCjoiE70gxF
# DATA b1r0zk21Hm4/2tqHht9+sLm+H0iGxtU7hjtcPan3kq2GKN0+WiQisNGAnBLUu5te0io/RVoC9ZQXYQexT1+V5FLwaUcXQbEqvQ7C
# DATA EbCTZRXNufPmfeKl44ThspIoRk0sf73wAV8BcLfbafFBigdDZ3o2SgrSHl1MRbXggO3CDMxXUBKIKz4QNuQqjgrEX1BvIN06JbqF
# DATA i4XrAFL4gLdJDxQTJsatCoDh4JeofA9N78bQKLoiNC50BKGIWHzJnB34CXUcXqcAvAOaHg7K7JlwMOBnCEtrw/Hmx7oIka6OvFiM
# DATA OGCjxMHn7tJ6qSM1toAPlVEi/AhDBMl+XWFoxOXyYPhEfODezF3TmGYqtQZ5KUCAFCHBgk5+cs4CoyG5GBogAMAFzLM+cKxzlfdU
# DATA 8EI81N6UdAcxne1ONAHsGDpWu21xZON0Kx1QqoipEg+kH5wZaQgsUVPKpi8lYEpsTWorwKh0XIaWHk2w10zBTD7jGRfnQNeUG7PE
# DATA Ne7Y7ZXoOzVbAKpFq0vfvqswy0+1TYF1o4RjfDBGiB3UB4F7ftws/gXJTTJlgy8jKR9N1EhVVUx2q9UTO7bVEl3oH5Nt2YxYFg8r
# DATA 6WSniugrjn7DvOeo5lDkwrZ8R3jjHmHW6Z57RmXtx13ut6easKYlqz5+14lP0CHrpC/t+H1Gg3bN7bVrced88o63e0+GdjH0LAgB
# DATA 4KVNEU5s+I+U3ZxKCdYqexOGn7AIb2t7v7W5JS7iD8AbTDct1URUcyPm7wGYDq+EnhZw6GKCkWpKcAMw78Oz48UU7hw404cyTskL
# DATA Jk4sUY7nA5AZI3YNnk7SPhDJZZH6WzdkS0xJnAFK7Os3RhwMlKKIi9Vlb2UV0o9A8XyuW2F1hzupqbutEENTOD5cGjfMJTz5PBVf
# DATA 9QI4HcteBaZjyw1RbVLDF1HTNfqy+FtdA3k6kbOVPiaOMKotWn7XkBCHHAugCseRyXXygH8AFpdvbaDqhhDXMaQrvEK8SqJOOw4I
# DATA wxzFnE27eAGTAY90wTPij6KyftcMJFgCxePrK0spcSrwDse9YYs1GT/Jvhg1QaH79d3dRzv7FmdSXcaRiVoIdlxIUFXVD0AKNxML
# DATA mIQnhmImNeDhqnsH2sNOQDUTOwDjswMkw11TAVOWcXHEwSm05hfGceWHVzMTPTptD3zuiTpjJABE9iATAiiM20eEiRPkMPJH1Jka
# DATA jDMtmCtLrtvZAAeBe4/23vX8P89DgVTkPewPswKIl6dCfOv9tGvuQBp3MbQYoVo28E+aS2f6QAxXZ/LpJB9lc9O3yNmQloM4s6Il
# DATA dcjNe7LpUFUVXCzvFxJlybhyCJn9ZNzudHOc7ekcHhlOkFOJoaESwpx/GqiQKIZPWp1egrhlFtSSNxAIIZT9RHYBDRJpnbUHoroO
# DATA 2byQWGeOY2ftfr31cPP+LrqY4HA2dy2ekLoH4GvKDqCfvlL6Z2/y3Cfn7M1jqANDMdwp8Tn+2VvLOHuDL2uWiQe3+pru1TW3yOEw
# DATA CNn+7IFd4cCyK3BOre9knFpzrX/+E0M5srnyFx0UEFBHYfZ6Haom6zEWt6qFba2v07NixiIac+Lq3ew9GYjYdvJrpFJsiiqFsBgz
# DATA kQpZp1ZGmDcAAzQADE1ojhNLyg5rIcV7CsRQq7aoQvUDoy89bD8FJRjQABRw1XP40j1Q/qBSLrU9BqmDU0WLfSWWTiFTVnfM7cOD
# DATA XieWjFY8AtFBnSeWdsly9AgRW+GKWFUW4c0QzMR1cXe/pSKIWF6q+aFOC2F3T3Wy5BTVAwXHcZlvPuXms9t3Lw64YCiqaw4STtni
# DATA 1oCdQBMZDAUAtbawAItsyQpXFBCu/UY4F2u+8iHmHMrF6owLpn+M5bk7ktHfAzEA/QgzvTQR1HoM7oGOWkrGtBVyUmnRrbB1NO5y
# DATA 9BNKJLOZJUXnIRKKDvgz9gvktmE3xHwbwqduu1/AUsIsoKGuQU1GdRLfiwGBJDXCEDeN3Ls1c/r0yaXgvo0lNESNYvjad82iq5p9
# DATA Lb/KOdB9aYbkkGuReF9K8r32e8RLiW+hw0OJYS/Dk8kxKhDhqtLGE2BrY/3Bph6bn36VTlypqkRcG/AJjZsZq4n+EFwxrWVavbgn
# DATA TeWC+twMn4SObHSTkr6EZYJzcCiACer0BjXjzY3697cePXiAv4BcIPcf5ZtSX0MixOvLS0thGTxjW69vP9x5UN/Hk9/e2vnoQUPL
# DATA SHlCZ0qfM47qahJO79hkgmFy4gB5ggmYPUUyXF58liLIlQQr3O/bO3Xe70GBgzmTAerRDOAB5dhjlrVl6ukzM9XqYeyfwEUrBWQE
# DATA dYN3l9zENZgPoEXaTR4nqevt/eMDr3s6dxan7ErsqWljUsPaDGNvL2F0dPuyAl1o6p10p2hkTEJwnqDSDVr0CQ7weTpCDIroVqAB
# DATA evrdtughwJkdjodPEkhOzFoLgJ4BCph0++eVMLdMU4ekXvjTf8xlZUkX3CzyCFhixHQZS1/NdCOxdhHD1rN3Sg4tMmjz5bapGYRa
# DATA zG4Th4xWRPt08vM4TcdjjjyEd7RZcM4Q0WJatUFd8s2bnPMybj8Wg0c3h6p6iV3L2blGdUm73XBB/yKrcM1EIReEzZCxaFIuTLPf
# DATA kbz3QLIpN1SODMwPPGojOzMmcmy1Cr3BoBsKysXnGCfKcAfkKi0drV0bLuOAImB5yQchtwBzXJAcmNBbAbklKLq7CNu6nw7Otmit
# DATA gJhSMDckXBi/b90rZmrFggK7zEMGDQtRa3M7Rctkz1/m6WZNs0V1gU75txtey6foM4B1laKbrXCAq25q7h5z+w/wfmkdaEpLL30d
# DATA /Ls3/dJCV/6ScRPXsRToaFJKvZpfXeuconaZxV7DhuxZulxLQ/FS+swrWtqzOpjauVnoglcagHJsolUHdx652i7DztcUuE9s1X9Q
# DATA 33UaejXaHnQVpi4KGj8eioG2+8CPk+nxce+oh45dENcnYxQhRAu0DjArbXGBO+0lCGrjhaKbQF0mx2N0BYVHKWEWqvl5GBO7BdPV
# DATA ABcoA+WyWC3jE669mRoC/vLIXtkIXznvDCn1ZijdlecrXZhCinTp+qq17a4/K7Oe8JiupIhPlUS+HvV7mqrbU8mHHWBKqWr4mTr7
# DATA r0c1b2rl/1JU8Llk3OtUyM9wXoKAc6vQXGr4TAK+LuW7oXe/isbd1Vunnegv7XeWC5s8Q2fdGxwPQ5p5DivNggvXkUiEAJS7juR0
# DATA Tj03/G6aEELa9RkkV7wWxTn2grXns0n4mhXnrbCN3lBrEpWdVHOq41DTpFXsPGXdDjFfVqtjb+xTCd3AgPRrxkyHz2+KUnOzRhsg
# DATA Atvb+xyPY3FRXYIFsb/bvmedkyYOAQYxtza33t5uvS02ONcHlF1MjScJVFDf2t9916wBCdtx4HKWic50WCSdw2Fhrvu/vT/tHAwG
# DATA 8emRm7kiLv9NJ+6h3D4fvfgl5uX6AL5aHgwp9yKZErCWATORS/FMym0hAED/yjIs3dGVq8qbGFFYg6jCPCE/MzXWSMusrsbPobP2
# DATA 22mqag0yoE2JSD8ppdEzvaNhAhrEC9QGCSMhKXdoej1cOZjnSNF6fOP7MjGNXqZn6uNFlRPbPJMVXqgQD/EK/xbewBcHgxsqBCC9
# DATA H6Gs0sbB5A0o+o6+CgXbLc7l6iM3JlyQdutrG+/G83RlrmvZFa5nloM9U4FaHM0qX6np1buio5MJ0hBoHdmUF2UDQoH6ZdbN6MrN
# DATA vxrdI60ytEcpdhEX/6x9DtctzLjUjgZdwI0fUZYYnWepsjBTO6vomSe0FqYrqaKRpSQZKGEXq0tng18Rd/5nzYytHGuQVa4KuToh
# DATA z9wnl5+/+FVEJ6nsNaWDycd39Q3msC0kq5JxdBlWTAnwGObGpnHw62LLqfTsblfYQuFln4ugGZuj9XBz7+Ha/vo78cusMidWgkX+
# DATA 18vf+tlS/4CZUiGd3i8ohWA8Y1FnXtfymDxniXqO2TVbyAtXnarzoXYD2U58p5/sVETFmdW72XOc/A9GGh3XYXN2Op1s/4KwZcBO
# DATA NAIhcWaOomCvL1LE5SsYdjK1UV+pEfxVREnjqwdhyEAQYYQa9k50eE4xpqNhbzCpRDtiEiCQONpBRcvioDuBS3agVlY2QHTqsIT3
# DATA G9FGdDQcQV4zpejs9Nong2Ey6R2BCnMypPPlSKZFv5LJPsUe3zIh7POrQY3tMNP0dWVe5JE/+TZzy4TDoQ+lXOH1KTzti1TGJpOW
# DATA LVwnPXu0jIprWhQMwN97d2+//rC1s7b+PciYIj2bxEVw59F+nDXSYN5UYw+s48mzY2+DQYcIwDHSv34nqyWc/1kZW41jSiZs5Vtv
# DATA UGF1JfUeT5wb8OYkQr+af0guCQquU1LxftZLxCSc2OA/nkoptbTKATPoPd1D/MWCmeOysn9KKRFPHvaebg5KVgLMCr6EvIpelekB
# DATA EBigNcFXE1M5A9pAsPbwjnNdXMRpMKBo8FLU7nR4vyfTkegVRoKoF4uBdwC9hW+nhTueTTJQt4KPEn0vYMw994WmhPOHFsJpRYtm
# DATA 3gFih2eiTlENqzo986q1CQmRYNQ/l7FkYguUEEPMeetw2Dm3cTWwkLpxBuwR3UGnJXEFC1AqrRCBKRbidYLQLAMghsyIKQEVA0rK
# DATA QAUWxGIJIRYRbSHO2/SD7uBkIiVuMGbBuF1/U3xdv52ERv8EDdMkYmAd1pSf4uKl0Z8ZGJ9NVCYcgBbPCLchD/J8yBSNsAIgmrbH
# DATA 3RajBWBveLSMj2CCEhNEgvjPPQQkxpsPtlBMt+ziuYeUt7p0GwQsad6K397evbe5sVHfii9yqHjl7UJmIwUfzfv1ffK2xV9IzQz5
# DATA YkmOiLPt4bpjK4BpRvPGvnDhENkc7VM6ggQEn0K8CEpuCu1fTPWzzeqN0mJD1WSFdepsXm9PT7qpHZXojCn9oTebEt5pMRsXnPAT
# DATA 4Xa48tVFkKXPKTaP6Of0aenq00gEx9G88/eGQslfsnXLHZmiYK9E+4HI45w929nee9mu9ZEjKwozmFALEjj6nLvRzCQxro+wpVWY
# DATA p8Xb9sftQXLcHZfrcLhRrCCr3/htQRmVXiKYY2+iVXNL0Xfg1lLQZVBlaYPkXhsxM86ngYBIq4fnDsJ+On0pZrpjGCIs1CwR4XB+
# DATA JowX+gq4QCDeCcbFMy7ZbvdxD9ULF1/3lg0RJvb0JYkTN99i+4jiKf86qXLlzt2/IqKEFQtgOOjQsK+CNjWn5vh/6FBD9qVJYrQV
# DATA KyQf6X4185P9ypXOhlQiJ7HwG/L+z0Dethr3ayJsk6Y928x10HG6TG1dDlatywGY7t7efrS14V4OvlK1qNWhb5MHj1IAwXYyfUtJ
# DATA 37MqzqksNZIe0xV0Se46GnPRGbaEPAjwcNYd0/wdeEK4AKlVpGMOLZPvNQ+lFCKg8YqC6kMSNp6HsQCdl0PWTvd3/FqYHbbMmIJ7
# DATA 2+vfq5tUbtZneYyix42pfJpIBRS56JSkGoYw17FQNVitBLq+azomsKIK/7SOh5gsCBOs9sAfnpNrAh21WiDFtFqxzHo8TtCRQ+w/
# DATA /FxZG59MAcZwB39RmbbAQtoSMtBRq1U03oT8ZK02v1LQLo7ovLmDGnAGGsZv4n42HE0WlcumtNwEKzNP2qPTISAb1wjkGMVD7TTp
# DATA IBsgTLoMOhVTUZZImFhWhpY0M4ch4yAzC5HyvPhm2u/99mG3n/E7mtmymwBv0PQKUG2a8Tuj92aUYFxK7gQHs3JZ/AOlpf4JQlXx
# DATA MO1Oe2xjXXLRJffQzbf+FO7iu1PKd0NuJbS3FWw15AoBWtFJFURDFTsUVscBLaSZN/AtMm/gRzFh/AlXhz/jSvBnnHWJjh5ulyjI
# DATA xJkE4H23KQ5+ws880/yNZzW7EY86LUg3G8LVbTpXA7wjdLWIranrKlbQYVVOW3Zl5h7LqFHjT+BD/Nrr6LUJodKTXtqtqrjwN9/8
# DATA ++bfN/+++ffNv2/+Xfe//w22JdCcAHgPAA==
# END_REMNACUST_HELPERS_V1
REMNACUST_INSTALLER_PAYLOAD_V1
if [[ $EUID == 0 ]]; then
    bash "$directory/installer.sh" "$@"
else
    sudo bash "$directory/installer.sh" "$@"
fi
