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
HELPER_BUNDLE_SHA256='db66bab6a8b1f9f2e8a9a5bb096390c7348c6d67c4e6fb5547ffd081b14aff30'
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
# DATA H4sIAAAAAAAC/+y9a3MjyXUgqs/1K2oohQHMgGi8QbJFjTls9gwtNtkm2TMac2huoapAlhpAwSiAbKrNCNvavfdGeOP6F+x9xP0D
# DATA ste61not6S90/6M9r3xVFUj2yBrHrtW2hgAqK/PkyZPnnScP9nf3Dk/2vvf7/NeEf/1ul/7CP/dvq9lutfvqN/m9P+h1v+c3v/cd
# DATA /Ftmi2AOQ37v3+e/zw9f+TvPn+8dH/mf7x3uHe8c+C9ffXawv+sfMGV4X8bzLEmnfqfub/p/EkyXwfzWbzfbPc/bTWe38+TyauFX
# DATA d2v0m38cT6bBTXAd+z+8Wixm2daTJ5fJ4mo5bITp5MlcPf2Rt3cdz2/TaewnmT+L55NksYgjf5H6IXTqB9PIj5JsMU+Gy0XsQ9th
# DATA sEgm+DCJMy8d+YsreHGchPE0i/0oDZeTeLqo+9DcD6+C6WUyvfSTBfY+TRd+MB6nN3HU8Dxf/r2cx8FkOI497/Qq9gkNo1E8T/3P
# DATA 42k8D8b+y+UQuvcPZAjoKPBH8ziuE4TjeLTQw4/SuZelo8VNMI8J9HRxFc/918k0ynyA9Sadv87qfjaLw2SUhADMrR/FWXI55SlD
# DATA J8t57IVpCpiAeQK2bwBpMMcYBptMltNkcesnU/4hgBGh02m8wH79LJ4Denw1foMnJKBlCJs/SbOFXwLgbB6EC4SHIfTxqYLLA7gW
# DATA wWtofhPc+rfpck6zj9IJQpxdqZ4I2TFBRp00fP+zW4B6upgH2aLu4YvlKOXxkukinkaMh0ugrQC+x/nxvMJ4gEOkCqRMQnEAk0kv
# DATA 58FkfR06miDgiFMkASC6IIFW2J1ZJsQLdpIsMn8JOMwAcV9dxYD5GBcqeI294isacXV8hK/OYyCUORIYDCVA1pHMvNkcpgYYOHpg
# DATA 0vbiG1gXV8ECZ+5d4f5BjFoYt3YDb4ICfH5V8DO/ZJKEHiZ+MsIugZ6yq1pdDwFzCOPkGl9ezkPsMgKimgNxTf3LeEE7h170bmBB
# DATA 4Kv1KraxVl0PD68DIn2ALWTosJMp0OmNR3DKAsFGQDh1d6+n6Y3uN0qxzwx7BvzimjyLr+Mx7ouMX8Eh7qMpGGURhwumIGJOmceb
# DATA 6QbIdhEDS/KrrZofZLDoC9rLzMLSqTMdhrLarsFMYLk9hJB4jmIIN1dJeOVfAhIzAn8cXwI4xMoyYpjCy+rW0nnQ5xPakFEyunXG
# DATA g6nuwF6GjRMhgx3C9EaAQEBjBOQ2jZDckF6JViuaMhJGi5dMYOLXMTLBDEgqwo0F7RfxfBowA9VbBUeVtajjKsP3W0/Rw00CtDkD
# DATA 3hjhSMBPAaIJkP11kIwDYJe0b5h7RNbKpF4yDdP5LAX2hRvgRTC9tRsUaBX/dxUHc9j8sA0ALV4MHSznwSV8HTJq5nG2HC9w4hZn
# DATA hM6/AFYOE6rnOKLZ2wB5hOvpssiszgvI3QKSbv0RzIrXCec4TJeLhhYHK+QAyyrE8WtaEl7LBAYUHNNkxvGCACdccwdBCNsiw02B
# DATA bRTbRtKEYX2cEEA2joOMJVfm2VtzkVpdNT5AZmlO4wgfWC+WOUQ8hMhsCdSMmCQ0xWZaNhhMDZkhB08A01IKlmcfWe5fLBPAMz3j
# DATA pUOyQTadE1sACRJuEilmYrGjkQuIwu98OZ0KbucKMx5tC34FmAR3DrCcYhsgWaBkWYYlS8/iutVhXbxAmgGOeL0SpHnuri6bvbim
# DATA ggQG3rsPeNzlUz8dRzB1EdGgT8CaoCyA9vevJ1IWjZxd8S7h5iCYgsyRKQBXOplhOz9LJrBUc/8yDcYZYQSoIslgpgAZvA0Mw0BC
# DATA qpJGtMxBwfTygNUr+X4VZB4TLG5gZPOrXxRmqfYOvEYj4iouQfijqDLanJA3MKEwQUkAL2Us+oE3JgtiY8iFkLlCDxZ/VbuPsR6y
# DATA JjVKUffDTveOX5z4O4fP/N2jw2f7p/tHhyee12z4z4DTTrljaLZ2anH5NRb2tMRqdh01vwc3IPamdeQ1YMcZiPs4APi12FkfJyD+
# DATA x8GNiLdgNqP9mVMhPaVC4i6Fxc7iSYLoWIa4sSZB9lpAj0GxJdZuQ47MWI9IXJy2oOA74jUg5ugpyH1/L4ChpAmrv1EEW5pWO/PX
# DATA QOStQas1eSHO1gj1a7hqoAKAGFojFjtESRQlsMOXMH9UEtL5ZTBNfhYohJ+m/hoLROiCIWMkKWNgNAdBh+paFMxIlccvM5AdaiHw
# DATA HQ/lHTD07Ip4BDEgFh1KwBvRXBfsAsZZgggzR74w9eI3oBXTe8xALDlEwAEqZMcGAri1wdcEJg9k2zhBBo+vIPD8aW0YsHBao4Ht
# DATA VqQBrIUgxefQAn9ZE0TEiYALom2qR5SFtjqnvj1RZOSxIBiY7Cy4BOFcxHFEBEIKF5sdIKJYLIhw8mzM3aTLccRKK2o9EbD5cAEk
# DATA C1Ao7SWBr+NEaQuwMCNcCdJNhNSQymF/YguzPrAJ6n78JoxhkeM3cbhciA2Hu9pDhgYaFJKPqE8sfkHlvg5YKcb1einzRCIAlWS8
# DATA BLaoOYXncIoqTTY1MthmG6ArKwmvVR8RNcz7WT9EwYm6A6guYPCQVk5LhXbVNbAUlJUZ2A3jsawDYOg6zhM67k/c6Ug7M2sCxBHi
# DATA KQ4uHXtI9tirMhzSuVbl2SxA5SsWu4rMO2VMBqQ6Qp/zdHl5BfxfY1REMq83yAAfTLdpNopFYrMSK4Y0ww94YUmmR7mOuXv6YRSA
# DATA DAdcz8bBLbCKnRlOap7gMh2QlnyYgtkJLEOpD/GbBRIHzZesBlm4gMebIj8hfENHk2QK34DErhOSzt4oDhbafELVXo8Muzuwxjak
# DATA NqXxtYrvLWCBWLALjoKFqBc0bZCvczRMb0nuKI7jV4VYhS7sScgLidh7ouJEygJTbDUjFsk4pT6oX8OOlSBhSK/AUEI5lICo5WXx
# DATA lSPEsO39Edp91jqAHM3IKghg2Ix4Jk0SVbaApAus84yYsZEvgQe7dVlns5oxDguD5iQzF+ppEseLjMcP5/B0zgpOq+GfsBq3C5qQ
# DATA SPM1S7NbY+PbYUMs8NGuBs4GjycObycnBm9He5PSNkgWKIaOhj+NiWtj92ZXTdPpuqhlqtPAYrYniwAZVuTvK3SZly0U8j5kJpzQ
# DATA M7AJkzAJxl6meohQiWCtLMAtmV6CjEP1WRpk/jCNYB+lRbtFD5QpLZ1xgNjH7R4uUYETk22CSBiD9b0EUwl11lgMwIxsN9gXZP0E
# DATA kxTaWRYYTpr4qbAV1YVan5PbDNf3IBnOA2RkaywNhRMbpUH2phYZIks9LUupFZIQKH3pOBaKrwY1RJ28HSkUTGFRgB/I2gB3C18H
# DATA l8zYXwQ/BRTsApNKp9q1x3qk8CKjAsAA1NyzmtPeHtZYeQcqn7JexexUmQEaYPG3ASIL4+KWBzIDfZpFWOAXyYaWi4EDDUK3FTmU
# DATA FYSIMiBIfhiTB/EA1LzjreWgWBOiwa2WwqBvAC4hVNgY2BQ1M2A4gMxQveRVX4P5H4+RsU8jYB4ZrTGjBlRRkHIKB8o6FGMNV4Ab
# DATA e9UEyeC2hlKYJ8gM26UKsMmyOmsiOHwyjudMh2zfgZ5qXITcDvaQ2bK814ABLMx72CdubqHP3RRYQzZL2RPCDMZhJInbI5GUoGg8
# DATA 9vLG5TSOldORVPdFjBiGzToeC+mMGEozU2LONQKLzFprMHJopbZbhyfK5E7YBA45W5CnhHyj6RiapWjTaU3B8WwsQC2LmczVjlPd
# DATA VjIvv1kJpTyR8fpsOZ9hz4s0ZYVbHqBNa9w46AxVHjlFucp1YimZgFWgCEQmm9wuyLgnPfOyuykZWpjVcyTPNwFuirpfto6eFviW
# DATA +qCNMn+UjEmPytIQ5XjEm1VWkx+Ku1PQzv7FOL+12GsdgfAStHGY4XYaTNgv4o2T6Wvk2cuhRo3SBbTuv9KLL06PuqeE6BB99otk
# DATA grpHFCwC5SURw5RMWCaFEVioYCktbuJ4ykj2bBgsjz1gN3PQy9ujDKtE4w4FaTVfeVLnmYde13msNoEfLBcpACzTY8urOLIznMfD
# DATA 3QeJu03zHE87MbNgomfVbvifBRlwpJfa+EBjcQesP/bq+pcUK4hK1CUiRvVYqWzoR0AZU/D4vlS+UEQzhSRgBtcpmydKc2N6WiD5
# DATA eZYfAptP4oXyq6jx4zdo3ySopQagKaADg/zRy+k4mSTYh+snVjylaN2JCQrmCejqvB7K/4U2kbEVySyV7+Q/tcAh2ceeXumJfVlT
# DATA 8jOSQEFBBx+yRbIAm4A1b9N5fn4gpqfpDZjAl+z8nnuyJujnDRIOBGhHMe6L62DMUjkzKB3eutYfLO/XYFKiSoy2TZ3QIlo/G68O
# DATA UJmJIYAJi+EXVqS13Wo7jEDcjVEjCmQlVOiOILxBP5OEidCPACRDYRwFjSjoucHFR5NpCstSJBjmvhiivAquxU85YWPN1V3Behgv
# DATA M1iGMdsVABfxceUPpegLcjrgh8mY+S22M/5PZMbiGLLoVIVp0AN4S7jwFP1neYMBt6M26ci1gtxqnrBOJnKBMeyJ+UcMS68bUQZJ
# DATA m6uldoo7QOYWzZOp+pNlhkIOV8bGBGwIWqBhfBWMR3XZ3fQT+xoSdNOyNxBBqdM2prnR1AERV8mQXBiAdtowypBnLxiHzjzqUU8j
# DATA jszEgXIy8Ucn5JPn9bpKZix44M0Gxr4V1sSlAb0zuYfJPFxOUO9Hjd4JbyOFoIYuPs/YoVBiLjBv9Fb6/gkpiOIkdaPYT9HTQiKk
# DATA 1fSQsCiqAAjHwFsWzG8BvE4DOQhGwvD9Vxw0YuP7mLfqc0TNDsin9V0C+BrVR+jzgDbiYeosG4pOII4hymXQbCMt5lFDGo1i9gDA
# DATA cFfTdJxeovgACzKgEIPBj+X2ge3uj5ZjkN5johiY7KXsC2mPhg8oXa2WEjpf7b88shjGYg52P/QZgfHK4Z52038GKJgM4fXW5mYf
# DATA d5On/N/kYlXEoYg0RncQoyh0kABDohRXc9DBYd5YxA1cDlnnKGuAaMCpSjQQlousByD6YQKSIz+IgzFfjea7bhEOzdivorXHaGc2
# DATA CkrqPEyIVIQRlwhFIl6Uzai2gh6a35osANmpl4XjIJnQTChAvxBBReLLN2kKgGDH2W6bVGQDsgYOP8dT5KpkMAIrR1XbVmhJF6nz
# DATA NidumsyZxmC3VgSZMjONzcKSeeXYhLXrNnyzX79UySS77DAzUkdWNpdtoiYlErmSOQoMCxQdP004moaIg22SLCflrHmazcCsT5fZ
# DATA mHJdPMtNBb9IjAdpOkYvvKTE3OvMeuq9juMZrhZ6r3Gz8u/MWLTS56pJqPBMbz30kiiF5FpHXCKx0zGYNFdKtzCegQlUMBlF9wAg
# DATA +AuGYKGGHH0D9Cif2lMC45I2DhhqJn6wwscFrVLlqXb93HoZOQUCB6GEDKSoaSqfUfwYpNpLgqqDp7YA9kOBf9h9s1mKzG5u3ICS
# DATA ZMDhJVRtRzHqvz2bzF4oTU50YMmjKqE323tfUEpFt8i7vbRVnYhW6Lwk3hXl8rLpVTGG2NMKgVrUbhmtStAqlsDLSPIzjODa8ryg
# DATA Rkoq+/NQrIeAqFvLdVhKioRmQZKXiMcG6IDdPxhavMbckwgzCjxv+K3GoAwwE6YsMxV4D9iSmCmf2wpuvIFSgcXKI0+QQJ9JtoJ5
# DATA gEaOQiou1tqKrbEGEwtrrGfinJRWSswf2NpcW7SWP60YrZMYH/oCoY3PMXoYDWg+zbI4U0HZwES1rJdvQAaztxsD5byx6/Yuy4lu
# DATA zQM8QBShDJgtEVNd8QOC1BYGYlxJvhXZknVYlstgHo0xgo7aMnq3r3A7oMOcHIFxlDc8OAI/TXP2k403ZWUahewmuGXvoeVVATUf
# DATA TJIEiYvlq9WhpExRFlYWA7DMlYXFR+yUimr+viXsroLsnmAIYIZ4Duu8HJ7wVoZFniIuxA/kiJ78KLbnmMid7SA1gr9yBJa0HG3Q
# DATA XgIyUUhrJq2cPOTszNOy3dV5mDoYxwpPEhWL4hlm9U0XKnDtOok4wQe06ymHbkjRcRKUHMWEuLLbAwA2JH+7ilgqpwurBxOMdqAU
# DATA 0H7zOhp2aJJimPg6HS8nkgeSLVLMOsJnTnhQiW8r3Dv11oLLSyRbjKMmClKDIpr8InMyl5SYFsg95d5kVYoEI2eRAACOopMW+q9I
# DATA qqI3jGGzI0rEN2Ui7GKcssmB4aApmVZly0cRc/h/NSPjcQyDJafgmY2HHMaW+CYaaeS76ggop29LwkNQL0QIPoelKZWAriujxJWr
# DATA 5RazGs/IrQx4LCK+t1J8WQG2CWxDoJt1zHAjblbqr8oNlldBmJamsRGHwGJEEO7qsXIObhLlYJyAzCC9ioJrV7cZ6aoszRde1XiM
# DATA racldFmrS5JPME10xpxX7nxL3rBeEfjRcs5eLdUzd+aFwJfSCUfuiT7JW6rS6YjLcMYnC+J/szkG3s0cLekp62Z1n3g462AgPUHI
# DATA 437ARMPbOJiz49RqknmWD0ipdzOWN0TIYLwTJiy1j5077Fgg8EHoY0gFIwdi7Cm5K8JWpb1ZmJHYIeWdekapvc9byjLZXgROPmAo
# DATA RLtZ6fKrl6+3x4j1H73edRWHJN0Z5O4k5Ui7eGlgG2XpVBI5OLisxkI7xo4cJJlnPE1aKSWKwSxbk0onivkqakZlt5BGGKD+J4o/
# DATA 61RCoxZndK05e3kkP8JaGJfOECo7S7EMMKVVqZxbMgYz5bJhF2wahkFG+hKbfRiexpgAGu/4G2lJnvLWWmnaUTnILPP0ZtC2midP
# DATA h0pV6w9ZY1mxcYdi69CW5HUQNHN8g7zeoFEA+quXaPnTVmHKYJzXWMFjbBl/r5sgWb6gYquw7z+4VQkq5kcemFbYGy3n7GPjlWYX
# DATA rdZgRAX3LRvyQXrKWZMWWiiZgoO1BAGF7mYlbC8r0GN9JZl4khPH21NnYAoZV9mzwvuZeBSi2HhDbmse57cyc8psVEuSk+UttuQh
# DATA m7RogCRTLwRGaXlTQeaD/qUFuzWzLKAeb1Si7SjhwJq3YgMcOwr9jcnEBYU2o1SR8lfrQusIoXIF2idjbFvOzUQHVq5YuonoZkih
# DATA HIfNHLsMNY945S5Ykv9sFsfz9UW6jn85EUqnvils0lmAZMrWNQfHYkqxYDyVxIbL4mWur2yOydXMGUfE0GU5JHarE45pF4iDQyxU
# DATA a5tHcooAdXHi+0AkllvOAgs1cnTb266BRGISOEXtUyjfNEjyThAaeJfehkMd0I3c+EKBielEHHRQo5WDsm2NALEkJmXNZcsJK/PU
# DATA RBkUOtPHW+CZL5ozLAWZpGj7xLBn7KQRzDaxZZ5qDHIumIA0rHspEis8Bws2UsGczEgpFUHVgV8SnGPuzZyBIB8tGuCwyTH7DxPm
# DATA UBmH91CjTKayrzhZUE2LWUl+snUvSpfDxWg55vx844uHhUnH14zlUXDNKfakEQTEHJ/ncoi09qDFCmUrWUlGaF7U/TUHUU4msbe4
# DATA nZG+lnIGGRCXTqUB4gzHAW9+BbvvGvkqirqUM3xxfnCfJ0EbI6AzbybpJNfUAyN4qaDkJYrfoHObpBMR84w95AA4HWaRky8IGGbZ
# DATA aJWuFO05yNViWX2QOY7bbxFQ5o1nZDkK42iJGi2jCj2segAGdzmlrkmG4y8wnqTqkWeetACkMXL7sbMpluQ96xQPzcXz1vY5d4XN
# DATA 0H3iTfRZpcjYG8zKj5vApNIoqyNlhHGE7vI65gBcpXPJ0PZfx7eMXGZ1ielbsVZCsCTPkKnOOTPF0w9ZiQ9B5aM5ACL38UqO1tCh
# DATA smy1/hU74KG3xcuWmKoX54WJBN/ARl8iK1hOiYOKauqc3GCG5SkOiSfaUk7dg+XC4AMzAXbF8Lw4PYVCfcOYjGk3SoJ0M8RUDzyo
# DATA Bau3P3ICS9MCk7Qdl4rZi7WFg3Ggy85LGclhPDbBbNya7BhLGw/DJVpLmafDeiz6AjWUtQsld2Jk+xaxS0OXnrOWmNwh+cSWXNMq
# DATA mmQYzeLFEg+5Kr3SY6uVkjaqpY5CF8KMVEL4BlrszyTRdoXGx/N2vcEKqeSgG8a23enJabRVOwwPvC4X6miZ8QFrbwr5TbwET+yy
# DATA UMO1nqYcErV0O3h7QQdVOViCStytvbNyFCmHpFh7djBOqWs64cp2UXpEddIhy43joxc1Sd2xobcsnlUTL2aoBV6uC7XD7O6UYY2a
# DATA ISVhq6gKkfNyhi5ZzhKQuAjtV7NlNBbm1kT0iUGhqroQkldAjqbl5KFOUURo8yXwlIYvCnwUk1Pi5iqeFgI0yKTi8UinFKggX4R8
# DATA LOakIJJT5nicpaWpgQCW6yQdIzp4cssxp6whs16kIWb3jUQMm6yyIJynWWZ3RMkK9+wD5ggrV1lpveT0smOBpRuHT+HQy9pHoY7U
# DATA eeqYPuCNzipLdMHP5cuuTpb18qljYnfS6Mr6A/ZMvBBVQNBGbhBgQBPIMaKI5RSDCxSIRiegpAKI9QS4GjT8HRPXOI3ZYblm/WZC
# DATA BXjoaR7b6SdI3ZInXHAf6ojL8FblpPAJAj7SRrl205gPuMxjJexMYKrhlQMhJ8ckdiNRGpVCwFEkFUAg1RG4AGdP8FEuzJViextU
# DATA ZT46Yidp204lJy/BU4KUQzbsZyuc78G8LjKkg1LYPfYqq+xsO3tURzPZ/YZPZO+R+m4iM55i5Kk6n8t9c9CnBAuqIsAlKiKctO8V
# DATA UiUwgYwFj5p2+QxWpIawK6ksSQQnEcgBdT54AWxzkkriSPkgKsYbLOQ4DrI3ctFgkJuR5pHDv7qCRgR1yq9l8lUlEpPeCBjwHhpt
# DATA YDmhNc4Wx42aYC7DuVEzSXLkJPFWgI8cQphhXeKr4uEgG8mN9riZZxSGU6UJyONamgVhRqPspQUuIZ29UKlfquRFiueGFLe1iZsP
# DATA mUgSGOZ0AJwl4Ok1pMx4UZWNCDIQXdExX0o2o4VTfdfuZRJuug494sDCM0nKIctRJSJgzAjjSHQoJFFKg/YrqRTesnB/5rd6xDxb
# DATA /fzYT1GfREf/sT5GSabJ/FoLKnNQxXIBc/hKp32AhUboAWrXrv1MK/wm326ufICFeKUn8UoV0WQ0c4gLdYuADelkwRCHNdziOsML
# DATA 6EHbVI6EhRW7TKbaaDWUCZ2Yk6P8rMyEIZtNwz/E86Pz18QvPQsbN3QELbO8fNqpwgAEuoQJgx/VYAFkMeUsGjspSPzhwip/BNV/
# DATA CSb8gYPf6dzCuLa1FZA8QFzDBLkxIw0DGEhEuYyxOZgkOB3O0BMzgtz1E6AhfMoj101TNg9FnyNcZDzeyKYgDApPpk6qmIGcsgNs
# DATA 0IOFZxB862Y3II/NnOn5VXUqNLdUwBNrvJO4Ig15DPAowXIiYpfAsLTtnBqJGgPl85k2IvU4Caa0T30oFhSblPKvPRZOpROWrHbm
# DATA T7lUrHyGBUladCSARoYcaU0c4p5OZSSlBGcsewptfRVx0VmjxrWtRKKbxhZRHpuYKEomJ5wizjZKINu8LN3GEqsrM7cCNu2Uigg6
# DATA Y3EihtWKfGTUx3RGCjWKQv0nDZ+nO/StDkkfKCtCwEcxnHxeW2Gz5HaZSDBk6M7cClXbpz6talVuvJpStkqgRjuLsq+zJWyxa0lY
# DATA WQW/8ScQsKyapiVul1W6PM3WI5WaZLpOJ9MpWfbRmzqlUAACCP/iACiQrVvbgDeDvE6GnhATRutCoievEHRwlFvRyncKCUjW3knz
# DATA u6mulCBJtZaQqjkYaiX7KD1Jl8ZADrdQKrNR2596bK0jedqRBpmsWPwgCgDajQaZE8mU/QYmC4LOTekzDqY+UG7N5LgxjY9iLQPV
# DATA V1NQMbUN7VdUKGEewJiskw5sjOvRPBmNq6Vdp4lYhJQX5p4HWgj4sV1eyS7hoXa6HeMnFrKw6owUj+7E7AdB91MAz2ZXDrtqoYPi
# DATA CyslilRtzOjjMmBkJJeqdAvRW+eeLtXGcU3LlZxX2Hzy45AXgA3VmqeVRg7SiueWnF5gWIxL9T7nDBDY7KNk6qLQPYhizqsivQZ8
# DATA xL1ucoykc086x8JFtK1x44wkVshtDTqACVFxAksnIc8vlinjQ639ph+RljJayDrQCQIhzxdghaaEc+fIzKNQ6FkotGZUmJB6g+aR
# DATA xJk1E+/hmUhFp4S1gVEyx/yPZBJrw8EINOEw0PVKelFnPlnDrBmby8uDa1Llw6WE/EyvGrsdG7ue5EsAODNt4jJQ6H4zfAGfFXaX
# DATA 62zRjjezHxFfenuhc1bqRKDGRBaURoRKg9AD0DRxLsV9zHLWhob6Ip+ZHjuSVIaFvdDW+tetI1r+X4CuRBZkqutWYOUgp1yhivwb
# DATA DdDJxUX9xfM2G+Sdm9ExG8xrFFVTAntf8NkrJ8Vf5Q7aYYsg5BIOuTNRIBg57UMBiZYBnkazk0SsM3o70xC4ZcAJybp+RzHljjzt
# DATA pA5LfCBQoSeASWXHPxCI9iywBB4sIkSsXVOGMu4DjSPreDEqExTFdMrg2Gm2yJ95L7qJtmVyg7Onc4cFYzknzBYfF4Cxdr0wcTlV
# DATA VrIIbu0udJjpmi98RI6RXDgGycQmeoSIKYODwo7n8jeU7Ipa8Y6SdtJAFOdn6Q3QMhYMBSJTqSXwCpVI0vxmxbkgN9rhyFPFnTJL
# DATA lS3aiNpoqMtR0brWD9gXLCvChUdozGzJIQLStRykuvsAXcJSRAVDBuqIDp8dTAhjw1v3NI6lL5oqVztTfw19bGgemajMGmv2dpxG
# DATA R4J4FD5MyGWX7LJQrG6ZyCpulDHZWDHnm4IxqNpQfhcrGsU+JvH8kmnGrjlFXG3VRuWsaM7gVXlQU784O0np5tANIRoEhT1XZL3W
# DATA AtuMg3M+MDVVN8BsGdychourXHqOgXD4+7aCh9jiiE76seOEAo9gLQBrjtgQWI4jjzxlRr3CUGWSLin1njUsUJXHS4RLTtPlzwqs
# DATA DJ/ZU9DEugImVGC8/HNKYl/kqo3K4TQt3uPRCBOcckqy2NPIcUoMpUxFw+Q4nI5H5g6Mo5CnU9mr1GanYIGYfp49vtmtWA94nt4G
# DATA Y4lfpVZ6Gp81MrB4Dx5cN3qFnjHWQMDdjSldTK1uAi2Fe9b5uB6vPmVv0ncKxuDBxyW6QTCodalMdc9Sy6WxYdSRiVDUWRoBS+Es
# DATA lrrJFKSqx8GYNyJiZq49V3ZpMhzHpCHR2YlWq+G/pLEzVfRsyh7CdL6mkmByCiLuJu1tpTz4soMwrmC2SqM51UvUYxiJDl2xsPFk
# DATA py0zUxnPJP+rhAEBE/ahDbUu/yanJpx2pjSLjXCJHSFfc372QNjEkVUdYmw7l3XHdZM+NMY4FhasFLUG1gVFJyv16te6kg9Yvo0C
# DATA ddZak3INqtsUVVt9XNkrJhWP8mRBjj8+wyvBqjxK6h56XUT9U5FinupKkCgcRGWocqqR2vVlh05Lxua97NluU5qQKS5Sl2VMx2um
# DATA 7JhJc1BOUk+WKFOnsumAFRXfQaSxSy6jJjqV1HEHUBDAkZl7fAjRwGwpXQF5LvSxeKy6Nx9HWN9Jc5t1ruDiGNYWw3dJcAUFokLh
# DATA cakFyo/ClZQNzhnhtLt5a5siJFwt4R41hEeXaa8iC3RTqVOKmCPNrIPqRCsRRb6lNXeKzB6mt8oF4kHTWHxPHApPFuxbkzNUGKhP
# DATA xVDhAqeUCUQlHsiKpVBmVRc+m6qeC5ov1Uo37/B41/E04MOHVKZ8KR57bmFXPqwhk0n9NVrlNUndzjlGONGANQpdnlHqg3Om94rZ
# DATA FualCMM+ak39FrONcuoqFvYAmOm825j17WkBUD6RtTI91FYRVOkCN22X3PmerpBNtaExd1Gd3I0ePIKj88QDz5Ts1YPkjgdowUwR
# DATA f7e4LzsSvIUOcaLj00o/VYehVswV5oAexdQkJptkUQzSXbKREWOdSrZHKDVEUGSV+abTHS45sDGcZLavRVfQqnb0CHWbF3mP4EXF
# DATA sD6F9COhE9oSY9tE0vaPSa3Hqns/zhOLKp+n/S8SHdHlYqSyKIoEZernSMuXyhxW0rBXcF1LwU3WuZRnhQHjQ3Jl5wg9902WO9o4
# DATA tVMvEjy6CAKGk6hZU1GBS086MGfMxL+CuiuTwziJr2OTFEF7DgtQz7NlwIlRrCbDJKexU6ITherYTW3DABQvM/M167S6bQqTpYZZ
# DATA nEtlW0ELsXnrBSOZjlpT9K+MB5E6YOfnxpmYqmUlXbRapovdqHxbDZsSFZ4OVOBcVc052zIq2M7TEhqhBHwGH6WB46JmQhbnDhaL
# DATA MmdB3CFY3SNHN8WT9fF7UlF38miBgdawLsY8IWGSzm/pBGhZoTaOvnHJOZiblcnDmdl1XYcky5srrEtnpsSUqQjAGoExbHKpQlpn
# DATA MelAbkroaqvDqnRkSrzmDWLx2JDKaoxeFEmGOHVoz0pqlAifJzGkIeqNkshpjvyRP0zdu8AAmgQQEoCz4HZCOUepCRfICE7dBCmZ
# DATA onyoUqrulhPjhaXkKsXZ4+X7Zp2sropoazZtnKvMRZQ/rrA3lHO1Tsd9bPLJM3uqkFnkCe6pNYed6URWSaWpch5bEssNEGKdp5mq
# DATA DVxjwYFBBoCDjv9xouU0Khtab1DJM89E6VDHkTPFDynmWrJ9JVCCsMXkEYi4KoEQqGFqnj5k6eIE69oL3daNX7294b8I5rBa7WZz
# DATA wNk+V7q0qeXc0+ckqLDZfKljd2I8W8kzZA5jGmJC9QHFmDQ3XYy0S8apZi3pI8DXtGI8jN38Re1Yt+OXappUaqnVbviHqX+yBO2C
# DATA GsJaH1FlsYr/nK/5YK0tV3eOnRGRVMzyq8oepLJqS6pYwqEKS2c0gNZUNhmmMERJqFPi1RBlwbRbVWkNkIhCFsfVPqDV7+owAnp8
# DATA bBbjCvYslQP86gBXlkyW40UwjblQDmfMFSpFOQ4AVc5DnctCnwRN3bwmYqXgebcdPQIgcPeACnbknUKKGyJqyVFnotzq/BpF0UnD
# DATA BQsey34oy40UH32QUes51m6Ft4C1TCxR7+USIuV8iFzNxD4/jbZhSlpf6lye4GBJm9wUShjNcftyjqTKGHMPbZkaO61OA+/4SmF+
# DATA h6Jj75tK408x19ponauvUfm2OXqCd5OG6GmkEHUUToxwGoNVNZytW32TjqfLaVjV7+c0wbE5i1oslk7ZfzSkjOTpM5lkq1nl12t0
# DATA ooMe8kVeVvxmVTFNLcDUPFi5U55u59qR0mOmDx+TNhYUqXu6kLU+BB+AjNLlu+RUaaCLWuhT3HJ9kRRqKQWGGbFdx3b1uXeJvtoH
# DATA 2/XFG5518caKK1JUQpF1HVHkaN6c8aE8DtrX8G0JUhs6+YI009ciLbFMSSFGpjQl5x4OyWMuvWdk1Q0/fMaQzQbPFEUxZXDt6he5
# DATA myzkyFR5jjplf9jnN5zyH5QTps9VFgu2qMRrM1d96IKKFujiLaSh07lfO3dK7alHoAB5Uhd5EqwQvPylc9GV43DDuaI8BXKTQgfP
# DATA wZKL5KxYYMquzaUvuazLutlG/HiPuXuJ2TnGBhFl8JdqOgIK7O48QgD6D6RKIRaOmiXzRB/HlvRVc0kRYhaB5axSfCHCY0N4jZUn
# DATA N7TQEECzoGlMRGcD+Taf6pClojBAD5eBJd0U6WIJ80fyUC2mS6ymqNMFPX2OQNJ/lbGh88X5BffIXjnCvBzC1mT344EX409nrUlU
# DATA r4XZbwQNZ88Te7J8iCuuDBKXjkrGU4B6GtC5qkznQOA7Fy4t8jTkGRoqJlVqy5DRdWvdrcTDK4PiQXIyGYjhVapCYKovcnNqML0y
# DATA MC1SZ13SBrOwmEA7b275Pj54Eqm77kZLLNbk5e+Se3gvYE9ybKOui6m8ua1k4rpzEwjdcL1BmZ1GZEWClJrFeKHe1RvKw2TUlwNa
# DATA WqXg65kgYi/FP2fn3FJNKMne9uwzH1apdhCo9huWeppT0vGUuiTEpyU5U6SPyt10SvrTpNRFk0TioDM75Insr9fQhwOYpL6S4wHI
# DATA 9L7YO97z90/8wyP/q53j453D06/950fHPjzwXx4ffX6886Lunx7R972fnO4dnvov945f7J+e7j3zP/va23n58mB/d+ezgz3/YOcr
# DATA vBfqJ7t7L0/9r77YO/SPsPuv9k/2/JPTHXxh/9D/6nj/dP/wc+pw9+jl18f7n39x6n1xdPBs75iu33oCo9OL/sud49P9vROE48v9
# DATA Z3s2TP7azgmAveZ/tX/6xdGrUw28d/QcOvna//H+4bO6v7dPHe395OXx3skJAAB9778AiPfg4f7h7sGrZwBL3f8Mejg8OvUP9mFm
# DATA 0Oz0qI6oUW1V7wgM9P9i73j3C/i689n+wT7gC+8Me75/eghDEO52GPLdVwc7x97LV8cvj072UJgiCqETQPjx/smPfZiBIPZPX+3o
# DATA jgC70MeLncPdPRzLmrMHy4TT9b8+eoXSAuZ98MxBCiJqz3+293xv93T/y706toRhTl692BN8n5xCp97OwYF/uLcL8O4cf+2f7B1/
# DATA ub9LeDjee7mzf4xY2j06PsZejg6RhPoNPnqgA2oHKt8d2cUhUs/el0gbrw4PEAvHe3/6CuaJFOK7FIJ973x+vEdItujB+2ofgMKV
# DATA 00ThM1HU6RV4YIjiayCvI//F0bP957gkQjS7R4df7n194tkYARwbct357AiR8hkAsk/wAASIIVyzZzsvdj7fO7GoAsf05NLjun/y
# DATA cm93Hz/Ac6BFWPwDRtPhCcwVlxV+kE78HVhf7AEJk9fQewWbAInvUBENjI2/2cBWzdhFgvQPjk6Q+rxnO6c7PkEMfz/bw9bHe4eA
# DATA KNpfO7u7r45hr2ELfAOgOXkFu2//kFcD50vbe//4mac2GNHs8539g1fHeaLDkY8AhdglEZ+1EtzipFb3cPH9/ecw1O4Xsmy+s42/
# DATA 9r+ApfhsD5rtPPtyn7aijANA7gtOYHbUg+ARKW/QYAMSL//Q1HdSOKJkpFbksDp9EgqbjR0SNkc2dOEWztMWJ8QwFu1nnGJBCz68
# DATA xFWVJTdeOC8fkOMEcw+Vw/iGraAlmXtk3LB2LD0FN+rwENYpHad85hcPN72h2yAyD/2mwywdY5UEKhrNygeq3Ml1MrZgL/HLOWav
# DATA SkZ2zoSZwyguIsyx9ixXiEynRGBVBxDzbmFbID9aztIbFL/ga6l2CAOc+XeqTh18jVLsENRR6T/T4Ue5mkhujpzZdzBwJW26cUrC
# DATA awLkJR1azUAUpxK8W2a5Q8J1CatlCy4mhRmeVxSO0ZnCElJNFp57JS0rObG6l5wvxrCuXbZun9bBycycRTiVVMI6ZtwH4ks2eqk6
# DATA Faf1epU6uk8mURaMcGIIr357oi8WXcgRHMo4s05f8KUzGK9UNdjHtx4pU+IMt4o/uvWWqSfqIrsiZxAp1aqIHtk4a6G5unLMRixe
# DATA eThLybfBTipV8Gi01EVtcTYj1DYBJz9ERNK7qlyeNfdKRifJpNvhPIlHGHgLdO0oia00fpS7aP6HWNzvR77/Q3o9Vacwf4QmXpKp
# DATA 7gkOe4G39C3TzrImC9+5ldlLFuXB58doukH2eEW8rkySgsFv8m3mXtU9KlwrWiiN4rzN9PRNW1cYiFKHtJTZCdsHVo7NdaVoIf9X
# DATA ytZT+35i7kc5yQ27GXl5fQlwuUpd8o26dBLHjzN+5A57ujcdTV2VFWhTrk5vdxMtH+zbc+q/GSyyMQcUjVkxsf/Dq8Vilm09eXJz
# DATA c9O4nC4b6fzyicoEevIjOsKXkSHgVKDBWi/MHSlIwteSU8F+dAnP0ymW9MILToIZJjXB3HR+hlWPMQzMRYsMKd92fI+b0tN3Ot4a
# DATA RHEpb/e6+WShpCPLEF06hm/15uxMVfG+3As+tykP+oiHKtTBVI53zJh7ndhVrSoUB/6ausqLXGZ8Ti4OokzDwDFGYOLXsaejYJFO
# DATA EOcreLig/G1mecOlvKcUmKObnrQpR5KXFAy1E4bxYiFZT+a8rrqA6SnRgD5+0FGGpQ6w5ovMfZ1DOqKRMBUD4tJbzCwRT7a5KUHd
# DATA 7xfPa5RVh7YfbE2+fo0ikFgNiquhKW5odKE1k05hXe1u3QjyXOc2uPSJRO9cL8maDP4gFqfeR3QDNGDCe3A3fO8P//4n+Qc2yP7u
# DATA XmMS/R7HaMK/frdLf+Ff/m+r22mpz/L7oN0dfM9vfhcIWKJyBUP+O13/7/s7C+fydH0Uy/OO48k0wFiQnNDmo85cRJTdoeN0sQDe
# DATA i9nc03gs58AilNOU7UY+cOrlhrTLaSQ1roiXrHcazXUMYz41Z12UlsyX5lLJCVZh5MoOudmyQYGLn8xZXL3WlbNQVC1nkqr2AoZo
# DATA N5ra2yen1LB/fh/GRtUUlMEFXQZk+khvpmCZ7+4doqLyGShsmIOdjsPj012lfhNKVJn78NaU5FNAcxANYDY5LV+dPn958FSCIJQV
# DATA CZIfEPdkqu7AvJyLK/kUk1DWOQlFj4JmG90koa6mort8ENNq0UD2vFLzZ0C3fMWsL0FzWA4bgMQnc7UmT4ZB+Bo6r9/fChYSE3of
# DATA ajalwqIlTX5yenDyBJdrHdEhsRg830O3YpJzF0vwM9nIoZt7R7LfXad3qxuNZqNZU6hWBNYA+yoz9EWLurtnlV9wSI5pIEbT5d/J
# DATA /sd7KTGBqhH+NPu34f/tZm8wcPl/q9lu9/7A/7+Lf08+9o+XVBJQFTcHq5JTKIg1gb1HtWSP+AJKXf/jKgATN8Oiv+i7CvF4Fx0w
# DATA ANb68ROvgn4ZPpdVeUoJyQt/lPnbSk+uVpBVbI2ySk09Due3M9A+8034Z9Psrf9ynmSTYHfM9Vn4m39nv/gETOUnoMYSP7oAqx4L
# DATA 5z354xk1fRLSm6bHaAjvVqs1f/tH/lvPh3+Y3Muf8B+3khvSoekhRe6qPPCnDe5Vws6fNrj3Txtg3iSLaqVRqZ01z/1PP/WbNf9H
# DATA 2/7A/9TqGv8FUTADy2OL3GDVR85BXlqfXVZqDYbk5WWt6vYswIvr8GSBaWtblCIMNkEjnl430MP82c7J3sWr4wMsjvFmy2/X7+nj
# DATA FCyNdLl4gZf2ZVt+q3kB2xUMDRCPuUcdfuT0dVeH1QOzJp4EPFsYtboKnFoji9HqexmgAdYAA6pa4XcrNURnhd19Ff+uZka587eI
# DATA /dNN7E/1z+LQnJIb0hBPVda0xi3vwM5egJJhkIhm9Q29tjefp/Nq5ZkwSzmVN1YlcrEaA17LSFvn1rfnUVG9e3e1KtIcFUjevYrD
# DATA 19Sp5CtnPIT/9s578oSVEyWyOAAe+Sd/emAq84FxTwUmAs4lpaMglOPMlXJ0bRPoTIVYWW2Bl9I56E9HVHCPHJhgzmMt4wQvwqHS
# DATA zry3SSCa+vJPsS88HRPh/bW+XKnlTxJRWTjTitOgwS6Xq210oZSG7DYzzAv1Jm4qRnql3Wz3m5utVrvZAfK5iOfBRTBGu/5C51Re
# DATA UCn5ypa1TgILITVbTrb8Smuz2YmC4UY7GHVG7Va/3Wk3u52N3qA56PSa7Y3+aDBotTbCjX443Bh2oo1W3Azbm71gMwri5mBYMTSl
# DATA Ts6q3oG4zxyyrnTDaNAeRaN4EMW9Jrwe9KLNuB+GQau90Q432v2NURj0h8Fgc9DdCJtDgKjXacabg04Y9aJBxd0mlXAU9HqDsD8c
# DATA bo7ibjQKNzfbUdCJBhutVmvUGgStzajfikYdnEx7tNHp9AZtmM3GqB20g6Bn9XfOH+/q3p1idxnf2r6NRxOWMTK9Pzk5OmxkxB6A
# DATA eqv0e92vXtT9a2KKi9tZjGUz/O3tbb8yRLJcVICPXTcWKXMVYJ5b0FgNgfRjD8A8vBGS9/4LeAhb+Spo9/rAvLjea5Wh4rFrtUaU
# DATA XMYZ7Pir+A1uIFWeWd27F0cHMWiBmYJ1FixwwLPzugqgA0Xd1YREkpHPDf0/+iM9GYYNJ8TVdCv48KOdOeiojSSjvwINPZAOqKTF
# DATA NMQegBfIs8+W6C+Ct/iDmoRDoAjUWQ7RCHXtHEC9IpQIHDXDt9CjU2WUYvFSTAumNg0sya2HKcXJGTQBbJw1Gg0cpu7zdwZEM7x4
# DATA nMWPAo7H4teEm/JrT707a3XGoBoorBncOyj/CFHOw1T8v/xL/yP6uUERjuwrUPWrlTew7VtbFZiaDEVNeHDGxvAWy+ds+4J5NBeq
# DATA 0g8aQtU+mAEVZNT9rsKnQeN2jh4nQajpse6Ix52XLy9O9naP9041nRJw69ANTmD9ulXRtOqMEyYzdOznhnoW8+/JdbUSxNk6jLh+
# DATA GU4qtDp1nlUDLJuAqA8Ea6tdU93SiyATFztgtZwGl9Vc61a77rc3au4aCX4w/StYVM+kE5lKrgN8ua7GoWJF1dp5zWzxynIx2kBs
# DATA 3nlBdjsNdc10P5sGs+wqXVQVq1SLz7ignY2rBZYbRnSGjR/8xTKe3x4HN6+mGPaqrp3sHeztnnLLCwrqPD8+emF7Ki9Y9jeks68o
# DATA q4Xb85NtpRCsOQvBRRK3SYifgA7B7zcmway6IN7WMIMq5FnbboZ3mQPtnp1VgmiSTGGpiAIu+BvusIo2Si9gdTCHLtOtSh6dn9uM
# DATA AbcHgdiAbVbF0UBbJK6S+7V1XqtZ+ojRH6oVgHQ0lkuMMYYd3grKjeph8IEOAyNv8R+52UGmVZII4YaFnC8ulkv+hg8REvy8mKc/
# DATA DaYXqqQy/nSNoWfdGD7qh+dGBhGqcICyTtULF8hm8Id5Oo7tt3F2yeUFbEsqFweK4xLPKBcxK094xjYJWBLB/jmZDjESB1vJpo8i
# DATA CZyFwRTjNHRHSBKPo+zc4sQxnmsGpkt4dXg+vy0Lsu3rXljoMP2AELXJCYQof634n5gXnua6VPLbUIhuCpqxNdCW1YThwOcCEaPr
# DATA qUOJH1HXMAn6loOY6KSyiggpMQ5rJ3Krpzpz+KmQn4HfnI65hyVUhCWEeFHj9H6ewG1KmcIPWpStYPb49g/a/tExZq98hmHKCPnc
# DATA xSzNKH2PCJK5SJ3fqeWRr8ba1nrhpw1DIeefamBAtDG14Cc9ZWI8IelEDWtqNWC4eG0YP/oItgqx6OgiWCBMLD3o23lDFSmohrWa
# DATA u3wydAPT+aUnMzD9GOCPgT0yrS309NC6aiVDMID2hUOlBUwlEa6vO35x5kJbyBmQOPkT7gP4k+8xo6BpjP2iXqO27BnWK4TvMv3z
# DATA 2nn+RZjYvfLnPwix/eCtGsKsU2Wt8kn4Cfy31vhpCtpNpV6p3TEprv3gLRHJ3dp/KMxeTChkOoptfHa7H1lcKMdmEPnAVhDUWs5D
# DATA ULIZc1yxkn9F72hXoYXeG/zqpw3hfzAaamHmiX7QAKvvEpTAFZQhY1M1n2mq2Glm668l05RmMtX8kGXT0FORRiCwLxFki38Th7Me
# DATA P0jNGORdcoQ61iDBi2XA0/jWWEEUOWMV37jzVn+zUCEbCbWLMtnqSNOatcEpRSu9qeF/zvgn1NNZ+bZ+y0HGFHkm2hy2S6Jzo+EX
# DATA KZ+6Oq/lujG0XNaVSEVUyPeUZCx0fBaW+Jhc+i5RnFApYpCoCUov9KWhyydvAQnkziDORO7ylpnh4LhDhZPUtZOTJ71lTf7OZb2l
# DATA wqDmqBGk4rOtUKZAqB6s9xs8fK2MH8hqolVHJhV3XLZ/hNgobw35j14PW+SUbzvxfI6j5yzJjNCzoWSkwMwRGETA+dPVm1h3po07
# DATA PJdb/oI0yCHK9MAypXrGBi7Zf+fksDCWpkWtGjr4D75xXrZzS36jjcfYe5gjiozEoIpGeV5SwufKFv8k3Ypg8Sv5zXaXo9i7cgM8
# DATA Z49hiLZqG+DKpg3ml9dnbd4/AG0MZsPl1aJS1FontmvuQR1NtyaJDjakeMpw30wpE+4CS35wJasLDDjCdxGhF+zQvjAjrlWKwtS4
# DATA JtHJUyo/E7yKEMtT6Y7Ktg22ariA1Iyq6hWJn3UU6r3hzvNpofOPnvz5WbD+s531P2uub16cf/KDJw1MViUDj6UsdWMhZRUl4eFF
# DATA zLBaWP7VvGwyI45guPO3/e6dGpCGUatQWz0I39hiPLihcaACdRLYZTgRb5sJUUhQwqD+iXofad383sj+Ylwp61H5c0ZZI34Di52d
# DATA AEGzCwp4PPyKZXueg7Zh/Z43YCybawRdUZefFtwX0BPVNK8++Wb+zfTJJWy6bwqoVSxTHL6qNwDljD7UYQj8n9WZdDXHzs5Z1HEJ
# DATA rEf6P6V1zvOJszw7L1l3DZsxB/KLvkoSYCWeqRHVIEiObqbVMrd8nUkApl329AwfnpcugwaTx0LKLwGYHjZyvnveJ/yo4Hn/kMm6
# DATA 8Rub7pdTBsu+MUKTqCF9/5PSPslD/9RHfKAx5OwYByok/ac6TOI2rGp0nLXOccYVUqVFPS2IgaIaSQqdXpTGbAk0VbJf70o0Hmbn
# DATA 2meXsyGtTpWwU9IjW0TpctHAwvjA+79E3kGHqy3uXGQlGU/Y6tYIO8SQu/nKh9JRNy2y6F6vODIviyt7pbBT03VkXeloEojIYykH
# DATA 7EPjcSCwRLLqOqzbHHaZBfMsruY5XBO9ZMSvLOTkQNLO1ofQ91KrJeScqcuFnuRywjRxDCDyVdFkS1JqjNK6dTJAYeq8t3KiRF9l
# DATA x35iVkQaFFatxhTfRF2TUJGO4wb9JA+syIoVHP3UN6tPJCWhVqYqerMxwQzXyxidBivaSlhWR1SNX79ukSzT6K06Nqx9quIyxhIt
# DATA VpoDVqPBsjQNdHbpoMGbZLGLqVzbfuspaJMNKfov2QWoQ2HGLsfTq7i4//b5PzEmJGPs+GIc3CLZzG6/2/yfbrvX6uXyf9qtZucP
# DATA +T/fSf7nR0+W2fzJMJk+iafX/ux2cZVOO97a2toLvpHO53K0hk74JH5mGTSkEKqDImTU4L55loavsXYS7MkGdOepMqLzS2J66jsm
# DATA s6vPo+kEeYX6+tMMb9Hmz2nGJU1wrHEyVEVJX8JX1WSu+8xuM/URKy+oz+hc9Dx4SDFR0CaAHy6Q2QIXrGJP1YsL5IEXF6gn0tXa
# DATA wL4AWtTManoYvPNjIhVW7DxEY8T4em6TSYBZk5S4msUXyJw8z4tirKM7m8WRimCDVYu5VDe1LWW1JZliiaoNQCmPLSsQQcf3gB1y
# DATA 4BfEdhV/hB5rta1z7EoFu331O10tasVdce30S6Szg+giNk+tVoM0Bp5ZhOlM5ob6kDU1viId7bREYrrnq3vGilTFnt+C7Nry7+me
# DATA vCzOGA38llVrju3M0+KFUGuDNJFV2SNZWBAdREJybURxPMMP0rqmY0bqDrREmeeSuMQ/Y2DwLUgFGh1AMtOTBmcV2INEghV0RMk8
# DATA Sx7a0wb0mSdUQESAoAU8O3es5Wt0bcVWKwaQf0b4zs4tsEpWhxrK8pCo5F+4G4z0A+Vwmsg0qmwVlFZufVbhbCR7lvkn1hSdGZBu
# DATA DvBXxQlO0dYsBtG8yCo52L/vnwgu6AZ7rPIlZw452SLjgsCYUUSMJXsqmdVRHI6DuVXGYRiP05tGwZWrskIcbLIXpIDI+0mdcFnR
# DATA a0iPtkotEN7mlTyVOD/nkTei8tLpcvYYzDkTs8iYOlhFwf8as/u2MzNEbW86Q9PlED9E2JUoxiVlgC0ijzBHfX6RzhbStzsRRcd2
# DATA s/Mz1VkJwa9omJ+o4/UT1gV6N4gmUFrVvBLy0orYqUJnJIOxs8qMlnt9HfRR/vAXyyQGg0gyVWuKFVMGX5QVmfq5DQaK5sY4DSLk
# DATA mCWjAV7xaAKM9DF0BsKTAdbbMKqy11byicku4VxBDGrh3tw+TKexTGskxfCppZyIl9cMnOMANilPXx7yeu0SsQsZ0C8H1LJCYvDt
# DATA nU0QLgh8HIYa84sw1QZPsiFSoyFNmeu5r2/lnUrkZTTWGjIcdGg+boQGnhQEveoiSua4gJVaMYrif/zIviR+yMFD6kwlLNfL+z2b
# DATA YNFj7pcPbPJrcjR3ScXO85h/gb+LUDk/t/EcTCW7Tmkl7NNbpZbwU9FLHPZESMztQCHR07kgW74/B6tNyXw0pS+UVK6iVlbXt5py
# DATA IvN2a6Mp/UZgmtNBoW2u4zVJYY+g6ltFmKQ9tby5ojP5+UY/1F1Y3MfZqQzBqj0Km4iAc/cqERXVDEW95EM3JLE/gCGvJMDPqEFK
# DATA x0TV+J3H52Mz43E1FErASgP2zjpeTqfkwWIrekWrL+JgvLiyf8EmS9yRKJ4O6XKfyhW1upUVD4m+BKrS9ZaHeTL7FkBQSsJUjf/Q
# DATA 8MN5HLw2OeO4+NkYFMRqWxh3gGVhv0SKFXfJ7s7h0eH+7s7BxcHO10evTi8Oj04vjvd2nn1dUYxSDjxfLKdYNKs6T9NF3Rx/s/mm
# DATA xSLJDkNlBGwPealxOU6HVf0i7qH1jys1VwzyXVANrOFA9lcVvsRZGMxi8yaS+ryy/k30ttW9gz+fVDjttsE+Yhm9kWQX2e0Ej3JX
# DATA a3wB50I/AMbFP94jBWoPME3BC572gNn5TzDNM3y9nGVPgArwmpN19mJU4JEGL/+2mHSNyWsEaZJG8XYzHeBJBn6QbSPvQIEE5s1F
# DATA +pq+1hzCko44WpHXgwyQqh1yMooaVdUvKjqyjo4sNEwb+J8u2JtX8ZuzrQ0rfE3zALis1/NkIgqd0AkVALGxastSMMV3BD72g0tC
# DATA mKozTTev0M0xplAy1UQBY+/aUqTJpif6xoXg9TBWsyTaKbLbZpi0XOKfSf/MH+SraE3EvM6nCkBxpSNJ+BqeilnxuqW5FHbe/uGX
# DATA Owf7zy52j168PDrcOzyV0Szvxjb5FKoEL3BQuskZNKzKuYbLNC4ld/cxEf19IL06PNl5vnfxbO/lwdHXL1aAZPWZQzHWKo0CDp9R
# DATA XLuME9ggwcoSTCgBSuyLqssIKqI5fNOYq8PAyAM27k7hv/27P0NO8E0DhY/DD8oMF8UiJO3Lr+wGUXSLKkhjSNf8rdP9nevXs2ml
# DATA rAN9yWSBz3AFDf4V+6vWzm1t1uCooNTivvAsYUG94NLDPoStnyU/i/0f+Rv+x36r2e6qPzaGTef3rvLB3uc7u18D3R0+3//84vTo
# DATA CFj/8ed7FbVR1E7FWLNR6nkX6GdJRgCzzDa/i5JziXd+zDk9jqj3XAsGoGG86dkQRFVxT34NyLvWmJOoqHzMq5kTEdyDg/acEF5F
# DATA 2Md7n++fnB5/ba2pgbWBphCoKuJTIwWmymPVuH3A55sxb0UpPrYbyXTl2q/otCRLQbxEFJpjX4zFMV6Y4DrbArlJOaomdWlxsCx+
# DATA LupzqanPgFO6GPsW6X2Xo8AK8GkJs6t5it/3d3kIcydVMhVU6EDNIk0b/g4z7ohrOWGlmGwhJU2CqfSlvEN1H70yrK7XJbOaL/BC
# DATA HwBXP7WueMoWKRqq2rfhmXxsS3W1XZvMNWukugqYyKQ/piRWZYbBs2m6TgVhZnhlbqx/AzjXCRFLlY27vs7ZvviZyZKA0NWu8oqv
# DATA 8cZZDh9pEy0ns6yqXwXxPsUyOBdBFibJNlkH/Cp7oC6UffaWVk9OtcBWsL7iflBl3KriMbX49hPLfVqWE2m8Rznh6JDWXQEolTTg
# DATA DEVs1XWQaQZLEvMymb4hw69Sq5WojKZ7Z+O7fHU1Ey54gh7FSovbpshHTo5eHe/urWKdhqfo9f5km0K1oFeJ5hREF4v4zaIKj1PU
# DATA Z7YxuLq+IT3M8IL0OaU6nS3S17GUjaVPxGEwiheh1TOvVCpnf/5NtlZ5e/e0fv4JfK1bA7Mr9mNyGPHr0E/l09z3M/OdGTRtRxr9
# DATA Pht7hfvj0fY3wmb1f4qe2rq4aS2PrQMSIPLM9nxleaAsd7feV/d6vL2yXfAIl/Tv5IU+F31KECBWxyqHJ8+9QM5I9CvclgUjxexX
# DATA PFleZAi1nBJnDaNe2+admc51uRH2dYjpkpVsnJzXo+D5eIS6aD1WO1hDqpRwlkL36Gf3WXe6kbMSKzoz2qIMbbbaPcOjGidxxIb8
# DATA DVE0maOiuNtrat74RZBLXGBl0k8JqVQ1hLAlGk80x+FftOOq9uHqKK+yWFUWs56LHSRGb8XyCVj0rN+WD0/oTZerz8vMl6r8rsxa
# DATA i93PbXvmsbrfZzu7P3718uLlzukXlVoOvBLre4W9Le3DK2hbpaaiGmozW8+zWmFrdp1VgVLj2nm5AIWIxoSPLJ69rdBJtS17YVXy
# DATA 3pYKBTcoaMy/8pLnXagVHED1YoQi/ur/kQ8DDwZ3K3aiuN1lJM7pUTMHBR50sAQrhyob7K2lYG4RDRr+g4oZu3y3eIZ3NWH312w2
# DATA nKvyFy5v5G0c06V3ANvPklnVwFfnrlYoAHkKW4kx/6NtHuFMoff8McqBaAVYffLzvWcXz14d7x9+frFzvPvF/pd5FaHEj2J7idzG
# DATA hBNlnhguxR5+/zPgKHuqtEERWcyssDwnsDjqqVYqUGjsks12r25FVnoZ/GpuLk8lnDFTwYylauXd//v+b9794v1fvf/bd7/03/3z
# DATA u9+8++27X737FX/89fv/CF/+6/ufv/8raPO/8YPfvvslfP3lu1/D37/Gv+//lhOwkLyUR8qJUql6jRJhH8fBdDm7MMZa3qHpBHsK
# DATA eRXo18l8neWB1iHzadKbM0O5rvrrOosc/kgJzAUbGBmI8ss1LHNjFUF/ewu4oFi7XfG8So1jlij27FFLe/vxx2znWs61rTLv2F3O
# DATA eiZc0moYJe38Xp8EDx3H04JNznWHlTnjmhGWhbOckh6HOfhsdlvuaco9ZM+bmQiecCmVc6XKl2Z//rbJ6ynx5uVNbuXc06+TQhpP
# DATA H+eQfsgDW7NSPeIpeQX0SMqZO0VTdwx2Un53mKSgB12i38r7udqDK46jFXvFCSvYG4YpYdsvc+t4RYowS11zltpXRFVCOPfNU8+P
# DATA Aiv7hyenOwcHe88EOAqrL/AGrPucvXU1ZQ3Nw7sCZgWdo/LO3W99eyr5gPhPMSMMerXgEZMBMUtTQu/YOCp1XX+bIBD2ReLHzPb7
# DATA /t4bPF2ZLKi60XwajJ9INUSjjHBeDV2Ok4z5UheWud8eaWUIwAFkujr+xKtTwAA2M7pZFF8rlLm/PsKZbwJ8luqbOOkPRIV29oPQ
# DATA oMonOGfWKKA6OoLVCz92sHG/G5rjjc/28eqPo+OvYXNcvDrZMxCWjUd3i2uUPRjQMJM/RT8Nb0I9onK6SIYFyK7QCrBavm48dve4
# DATA BI7a45Iz8ghmMTe8VXkA6Or73YeUzoBB+dbEZNA7myoVCvAW0nhala/EAfG7AYzGRLO2uEUrZzvrfxas/wxPgJmPF43187fNeqs9
# DATA uKvUJd9trp02SkGyBniM0Hh5fPQnsIRAMXgPjFlJyrff9kvcwPyYQjvlCQqS9fB78xU7OU2oq9g4/SGrLwxfmdPqgagda3V4KYtG
# DATA Dd+zo3YTB1G3c/mlPF7dlkLcXEo+WGmfzOhWNTxzXcXnHPaZC0tAWc2Uua4oE1hdRXS7fBd4Vvv2Jd7rQP2sGOGsqW1RTPLAAR2n
# DATA c51p3SBZpd6S5vJQxsi5aA4cc8j37XZMa2o7hrgT2dHkGylmCFTYP0DpAeQYcLMiVrsK+P0HsgVqJWa6QGKpTRLpVMa6tU9WvalW
# DATA z32Rv93/JhYHNF4BtKrEIYBJ3ljPJ5XvQlxYfEcWY0thFJ0dvCLUlj6J00CdpuEiF155TCNPQkUbTIC3NwnLRvaUeiZ6LMOdKb8a
# DATA Hh0M0Bd5sUg52x1pt5rz+dfq9zldVLTtWTwK6N41sNnHeI2ALmaIv8xVaVQ8SmiOPbBDhK5DaRQCKmpi03i5mAfjCzVB1V/Gszwj
# DATA /XMm7siVeLMDjL9PTKyiJXLx5GhQw1GzAtDz2wvN8S2qUFh5RNx56/dkcku6oV+0pnWTKaDpQrUrOZ9hc2ElWcwrH22XBQhyaClf
# DATA M7K/adFMwFA55SznvZQBEqvduD1EUYZ1VlaNxQXkmOC6MW6KTr6cQMaNzhJVkhvxS6eJuYOWBLXRkFMbXRTIQ9fzpoC1djio39Im
# DATA /0jhwglu2KJB0+JWwePnK2tMYqSlbspywLXTcDll6jMKgbNP7hW5dVYEbCq7uShTmkTq1gqrol54UFWSjG7X70I8O+/EKHS8nGnN
# DATA Cky0TH8ZLpNxxN9mS85KpYrPugFl6iJlyEjO6CJFHjt6pNW4MAbljun9g+H6WEZ1/bkmU9bN/TVQlL5WDL1yP0VCkUoRVd36TFkR
# DATA 56UWxNl91sO5V8yeksOr25YexGfwy06ZSJ7PSmD2ptcMCQZXgXNJezXKvc1tlJxV9rE+OPvozNvyY/kBllIvPl1geHxBNy/un36t
# DATA PPolmWDAJy4kOOxrwKuS3XOI0RqQdPL1WYy3GkuKjySr2/xiRZzcipFzHJnHKwEGyed3BeahqP3joWGHjwboo20bvscuxrOj3R/D
# DATA Snx5dPDqxd5jFkQp48bGxoPfJ4qUy8e1bAyZPZkeNmFFFffsmpKYdft0kiNdlcFRKgVE9VC9eO4yfpjk1/4c7ss+r6BVm+IdFdmT
# DATA SomEeSDekdCJ88VtCekBzDI3klImyVi9UzXzqpUFNcrFme64buGlfNk1CB8xDOVrnVNcVFxDv12aLrpC8lIQDjSirQcmsRp+tx3D
# DATA VPcL0tdpJmfjlYx2ZPr9IUFKu7nOS2BH+8oLxlKt4MPVMo5jU/2Brfvqrfn3qi9ly65fvkdvcgYpX0Zbiav7VTRS6liSJa45Kl35
# DATA pn5AE+M+rS4LL7taKVpNJQn+Sku9P9Fft1qhvv4uzCtHrS4PK1jJTgqBu+u2fg+Kr9o8lh/jMXpnUedUWuQHanofrHN+d/pm2Qmz
# DATA QkMTmzfqaT6oVB4F0YxInUnyHhU1shtLtER68jy8afCC5MfFBakZFxcoxy8u5Bg3VW2Y06EWruDQ2JlfLjGU85KeVKNYi7Dtiwvg
# DATA JRcXNetNDHpeBPJKFRCJ4GGhXVBstl8Su5bbTyLLo7biXfsMSXiVIpK3zx5zPOT8/m45U2Hd5FcFVFNvu0IFny6wWKFy786pcLR0
# DATA RH+wK5Xk6HB4YiiXWUMlQkj3ORotZknQS7yK/L4OxHmrZaEuVWDiyY/ox04Q+X/e/eLd37/7zfv//d2v3v03zAv5BWaMvPvv737z
# DATA 7r9y4oeUzSwejxFhWDUKZd0/OpEPP45v6VPBs35yCxOe7L3BA6jv/r93v4Wx/+r93737R4HhH2DwX8PfX/rv/yN8/G8EyT/4mI/i
# DATA v/sn+OUfMEHl/f9BKSq/afjv/u/3f4Ut6Nf/DLBDs9/CT9QTfP31+7/Fef3/lOXya5zZU//dr97/NQ787r+//8/v/un9z6Gvf6EM
# DATA GTXk+7+VATF15j9RX7+CTz9//3++/5v3f/3+7xpAF/8T1n+5isczEvnTBV4vSxrid3z/Y7/Tzt//1Rp023+o//Nd/MMCZWvkyZZ0
# DATA vLUtf60dNrvNbhSMwjgIo2aw0W11w7DX6/ba3e6oH3X7cTdqNfubYdTqBlG8MWz3B8P+MO5sjOKoH61h/uMaOY3X1EU9a3Kf4pq5
# DATA uWeNqinCD53OxmBD5UyuGTi6g83WYBQBNQTDKGiG0ajfiYZxc3MQ9EftFry1CVB1NnvRqDnoDoadeNCMW/14GHT6oyDqranbb6hf
# DATA fdVpGQiDzU4JAP04bgWdIIjDYbQxHAw3gmhjEEfDfru9Gbb6vWErirpBq9VvtVpYyiqI2t1O0B2FzbC/EW1ELgD2XXtlMGz0Br0S
# DATA IOLBcNDtBm0YZWMw3IxHvaDfDzeDdtzphjDhqNvudYaj4SgKwo3NjWYUbIYbnc3NoDvsdFubwxwQJQW/yoBpDQbdVhlKoo1esxX3
# DATA 28MRLEpn0B32o37c7/S6ne4IL1kCehk124CzzmYLENEeAa7iqNXqdAbxKAxdaJj9XAzpis1VkLR6pdSx2QHK2Gx2ukBy7aDXGw6A
# DATA ZjdaHUBTux+0wvZGZzRo9zeG/X4QdXoxYKbb7nejzcGgBZTbcSGhe+4uRAivgKS72StDSbPX6sDs2832RrC5EQadsBXADum3+gNY
# DATA kt4o3tzs9gE/7WEbQA278bAZhf14s9mF5QK6KgEkWwHBZr+URKIwbobD9mZvFI6CsLMR9MLmRh9oYbAxbDYH/WGrFQ9HYa/fjpqw
# DATA nZsbQKphczAYDgeDzV6Y2yigKgMIdFy0HArYcb1uCRhBpxkOekG3C3D0mu3hIG4Po/ZGNAiAl3SCITzrbDY3261w0BoAYnrtKIri
# DATA fmsQDwC1gwIY858Ng+kqqgCe1C6BoR31Rp3hcBj0e/2w2dwE7I/a3UF7FLaaI+BeG70wHgSD5mBzczQaDTeDzfbmYKO70YEVa7b7
# DATA bRcGun1vBFrODdjRKyBpb272+yWQhMNBvxO0O8gOBv1gMAg7sCgb0Qiwvtlvd1obUdiCP71Ov7sZBqN22O/3gYxbww3YVGG3BJIM
# DATA rK5Va9JtbZQRZwxL3Bv1N4edKAIQepsD4JKj7qDXA+Y9aAGMm6NWAEAMWz1krfFoo9kMN+IuLmYUrILiIgRmNk4vV0ADlLZZSqmt
# DATA /nC0Oer14ibIDZgoMP6NIfDNqBM2g/6wuxm3ej3gIcOoCaS6GW/0B91mP+gNh60wiFtNFxxS+C8kKTNZ3K7at91eGQOJNqMWMIaw
# DATA Bf+D/dkFnHfjXjcYxf3eoNmLWxHw1tFmqxcPojCK2q2NeLPbbG10Bu1WvBnlYFGm8QpyRaWmWQLEYLTZHQKPaIbtUSvq9eB/o1Gv
# DATA G7ebzSFspiZe/dYMgXs0N8J22O53wmFnuNkdgNrUgt2co1cuX3pBAn0VMlplZALboQuDdzZBznficLMPvL3VjDdaXdgazW43HPZC
# DATA ALXd742aANvGqLMRA2PvhAO8ii7PTG27a5W068LylnL1NkrZGAYOA5gtbKCwvwnKCPDKQT+KN3uwcfsg4Lv9brDZAWnXB9YXIyfZ
# DATA iMNWbzUgF+YiyxWoAa5QRrObzVbQjIONjVYw7HZbwNBCoI1eC37Y7A3DFmAEaHS4AQwG2FoQjpr9sA86SBsYPJLxPSBFKdrYq5h9
# DATA r1PG4VrdzWYP0BEPQyDgfgRyuN0C/grSJmy3gHME/c1+sw/Qgajut4DzIdRxtzVoN2Ej3bNUpoLhKiruNHtlehKwD9gdQMDNbhx0
# DATA A6CaAQq3QbSxAf9tApvtRoNRACw+HrSCqLvR2xxuwHKGI8DXMBjeA9LsHmmISkevVCDD/3VgM/UGQRe29kYQg8403IjiXr8HxNwZ
# DATA Re0hQNXuNaNOPxo2wzDqbcZB0NwE+g77LjiL8Upp3N0oY/xRa3MARAECF4TrsNXuAdmEYdiJkfWD6AlHG6BCAoGMulE7DoabmxG0
# DATA 7IBIHvabg06OXpajm4vLZTCPVrFaIIcyPQ0EbqsDW7YXwiYKWqPeBug8QdBvhcD0m6NRfxRuRJsAVbvbAo0u3ARdOtzotWBf9Zp5
# DATA pYS9ROuwFquVgh6o4GWLAbINhE8PxgIhB0InAB43aoPw3wyAeXT6AWClDbyu29wA3goUHIOuNohaIyARsC3W9NUHBMwaX+2ExEhf
# DATA r/nmXaLCRrvRboPEuvO+94d/H2L/GwX83+D+7z5oZ3n7v/UH+//fuv7vZ1grIpj66tDFXBLepPwvlg5KJpMlKRx1Px2NqEYa05Mf
# DATA pniP4H11f/l6TvUtns+nqfpy+bNkpj7jRTfjZKi+JunvXhz4arlIxro+cDBHP4X+Gk9m9ncuGYz5Ccc7u6d460WZw6ziPT86Ot07
# DATA xuSMyjfT7/vHey8Od3ZfnZxefLF38HLv+OTiy9Y30Gzv8Bm1+b4Pny5Wtdo53P3i6JhuNCdXLZ4Qmw/Xqp9Oan/OLS8+e3X47GDv
# DATA 4uSLHeCy2xX7FpDKD9Zq3vP9g70TTEep5Dd4hfM8RVXFb7ZbIu80L/vN0RLsy4srxmLDd7QhS7dHjtWnnCjRLS3bW7nwbcvLGSin
# DATA 5hYgnFkjr1YBC0+1NkZoKXGU4O+OdUwTsgQ032lZMEr0hMSAc75bphT+Ln4y/Kg9VpWa92LnJxfHO19hafm+W0SDHuGCw7N27lHu
# DATA ZFlUxcVWdQ2xMncUhwBH1amIIZEheq6uOBny5SZ1InBdpk5uK7E6lXdl2zbkiC81wIxqdVmuvC/C++J1rG5b3vJWFqWrUK0p9Z/q
# DATA p1vr1ukH/H7WWD+3f6p9XPu0omKk955xkPsLhHkJVLo4E+brX+ANCbG6zkMSNTHss6CrI6uVdXWIhnIvRgkfEVssZ7B5scY4hlYw
# DATA wiulF7EeUZIBOrCeI1eOqba4TlHNu6/6gDq7aaBRpTsbFd21s44MA95Jk/DRsbn9Ct76i7gepum4ajqFX62Z6FLZQCq06QSdLBG2
# DATA bQLjx2oVeYeGmNJUZR5Z83/kt+5bjGf6Zj5ZjlGaLuK5OaMkvBaLjkydMBt9rUt7X86Ty1Rl8HzZQ27biKcRZ+8AW34wx3jf3M5U
# DATA BqFaKBKHyVQenm2t46ke7P+cQcLnZSWUEawqPrSzilBkPNs53fErUkHR3hj4cHdn94s935YDtEHU9077jvYC9lurPeZk/atp/GbG
# DATA 94Y4s/TlqiKzHjgvFlm6Ug4TAWUW3rvWL+RCRqNjyFjBNAQFwuVHvJxzvDx8VmU25H/C/EjoU0Hs0Ki8nYPQIuXaWVOWpDpcq6zV
# DATA zlrnmi1ScSjN7nRCyz0DgECBbsrF9BrB26wAd+538TMMV7d3lamTHKjqKZPgTTJZTrYVkzcc8sGCm/mj5UX8f8HYptMOWDEMc1KW
# DATA 42BONR3MGX/r0DlSIw+QzmDdK0B8NT/IsFkcTMxYdAXetvxMpxCqMhPos+XQDgkH4Ary/BHwUq2zRZr6Y8y0cakkL+v0dQtcJ6M6
# DATA D6xLFnB4/AFG77QH/Y3H4Eo6KowvM7bOuWHP+rhzLGIS98TbChuxdIe2CJs6VvE3YbiKrtVxR9eVwqtn6q3zB/fVq2m2nM0oG1Xt
# DATA KAV3pfavL2EZOjWT828va8uhcrRbNZqDrA8akoUWXTjuVnvhjhnrTskeq/QUPVWVp2S/4dqSwq1PFXJJFHW0U74hjd0PZl6usBVV
# DATA qXluqpxSAfhUTiFtrByJuHrmhOj6Oawx/DS7/UvQ8Gt/KUrnX7LG+Q2onDU5OvoIcehgF4GimjkFWWthkYtVaCQiykhtkc2hdwD5
# DATA lngHPEwX2IOpHvOhcKucWRduTE6qcscMC+ZkZ3LucKHgavo/9J1GSAeKYX8gHFgoz+yGbDlxh3d0QCYAVbcDKUyshEfwMaatVVwU
# DATA t4Ili7hSvCSUAVurS1kyKZvoyMG3uPpbLMLo9LyuzsSndXSRMzpbLgd43pabPXLZmKQ9Fqv02GeAHA6vt/GdsjTkvrqqKIk0Cbty
# DATA kbBvpxdd8ZetFpIUWKfIVTOIP3OLvIJAzcv41f18wHW4IJ4chuBHKRdRw31QcUSMsJqPtrXA0Zi4/zxzUdvji8VXsB6n5yIL0pdf
# DATA 2uKYWvORlVqh3rzcf4mQu/RuIbfQprxS1GqSV1czTvC+UsCdddHpCuLX1+0VyAbYlznPIVO/h8hM8Wj9UknybaED3ETWK7AJlC+q
# DATA zhpLrW5vUKspjV7LF8eQUogGhhX1z8yRbllJ3KMffywzVzBs4Rh3xeXX5xBd0J3jd5Iyzen1tNhVi1bUWtfy7VUVuD6CKlr/ZBhH
# DATA UU7rt5TqnN0oZ8ZztmO+At89RmQd9FewEWyLToxhHDQiB1+F77lEc+tssHVeYhA6RiBtg9Umn6McqWFEuZCvyPz7q4qrrhY6Cncl
# DATA 0udniZzEZ09tY9jvilUkQ9Y1uVr5umQfoAO38Tn8B48v075Phz/dTtLGZ7jO+0dV7rtWajkASeUMB+X6yhsOork/QubtudPMCmJP
# DATA qYByZplmIa5hNnRKJoHD8+mC7cp8i80gycA2sEwQw+QKUhUHgYrlx2qBDcoD0hU7D3G1U5gDiKvb/CJmOUcEd0oikrsvdTnwMzAb
# DATA pdKvfrEhpXu1l9E8UaKXsYc1Rp5UzDgNXXnkm2/yPz/OA4HXjBdIVPBYyZ90QeFijXBuoTx+Q756mhk3qTFlqRs6bi60WbctWtUs
# DATA nVUVn6ut4u76NYfNq6uais+1SjWN4nmZTAkDEFJ2NbyHREq6XMyWdG7AEGbtARrmdxTp3qyg3FIZICccHxIFea/WdJTyQSMC5jSY
# DATA 78Mv1aI+hw2J3ur8ESFUHzFi4W872kLdB0HQ7cKfsmM5mN1PS47v120EudLF4tua0/FvVWJkaJXN4yyrMt5wA5PKjRUVCKrtpq6o
# DATA LUKDBYWu2oaL+pB99qDrjnr5UKuGXvJz9piA+QlHothzSAVRsHFDpq5cX9rFln9TRJwRU3gjL6PyLAH6frNF/0Wu3Wyeq27YfqEH
# DATA eAQqmF7G6B23JVkdX3DrSVrSHDpSUGAQTelpXL+co1xip1B7ey+t8lZrR7Uy7cwtC7pghfZQPtGfGuhA4AIbrL/UNDuh2J3YP87b
# DATA lRINTpFJzoDR7hTUd3VPX+4dn+wfHaqBubJHg32ij3H1Sa9SSIyjGeq3ErNCy8WcUWdZcx9kwrmY4LuDHmPEPYYV2m5i+6kiEbxZ
# DATA myptqPNMThXQFQvsEA6RoSmr4qz6d40pcjgJYmT9Hksmtr2rXZGYT2O8kVuq07xbcmulqevWPNaFhgUfbyuFDjQTF1tvy+Htd/cK
# DATA IMf1Vbu7szZe1brtASdZp3cwxKjudUL2M11st/Wl7ornSTnkggtArf8jXfyWu0D3rL39lk3Cp7YtA8h6dj/rqDmvEZzqRkhqrbYI
# DATA +wtEdlwwW2Qppnw2hleJb2EFf1LkbRmbqnONpkeYv3QjG5c5mlcNVNYdbxRn/uZNs8mRLtNmRR2gR4pAc1JNXZyk+2UT+J6rv0RT
# DATA Avu415PTfcrANd0A4qx19x4qjFM4AW4al4V0VtZffDQaLuNprC678XK3rhZ9Dvog9b3uBlV+0vU0qDOA+tyffRiw5Awgl+B6CSpW
# DATA PL/mQltRgBkhkQV0w5dKcT4ljmSwS2/lqhuqh5nrTZKUcIc99SWHga5gAHhB14WlGlERzYXJYTIk0igpX5Rf66rtE7y/fpzoe6tJ
# DATA IcZco4A4DJUDU0lISJn4GcPyo+TNdqUhBt46RkGS+ba1gWqrKet3dObomuMGTpFHDhNSfPsx72knTrfrttdNTbV/teXuLZ2QZvrs
# DATA veqhvGiH0KaQJto9MX4ovamZnjQoM005jd7St8be3k/2T2BLyDcQ4XsvXp5+fXdPiZXCk+/7O1O6a8kKfuP1TbPlcJxkV7QNMpT1
# DATA Zg+o+0Wvkqyku9k8DcFKwcP4VD5kAVsmXgJT4Cv9fBVcUokdWPxB0vTKZv+7MKP7GRJQijruXsKbuB4K4b7sguh/XVZVWh8DJ6/p
# DATA cHWBBKdZHk3midxeYe5R+cjmJNbvCrn6TaRnp7KM2f6Pxrn4UJR3D0gDWahk2pVUguHkyMZ8spjH1mayfQ2u6rHSkyFEQhveed3x
# DATA 4NppSvSCDteDaVn7vRQeSGeK1uzSAWgdUD01jBFU6lrveqBgQL6Gwb2NCUuPbi3B30c3R5r6MHh4QYrNHyhtoKoZaERStQhCoCFL
# DATA srZ03QFRo8flrzLOrXcdY77QiV3wgEsWKK2XmkqakGWg6aoHrK/yF0sjZpBYLa49XAiDafN/kSMG+dTb7z7/v9XqFc//t1r9P+T/
# DATA fxf/1tbWjmOsUOVnyxldWBNHVmVkzuGWWtYBOgUwITSCxiEqG6Pl2L6b9p50f0rX/4Ak/eVQ9Bn9y63+iD5Xzzvee3l0sn96dLxP
# DATA me58HklKwKC/4fIqnDeS9Mk4XSzApH9iLrDVZWIKP+WvbVrdR7GyjNNfyeN83+MUNLAyqPIPSm5x4c64zM39c1WVcIq/5Ieh36Hn
# DATA O49vXCSkWvi8Wixm2daTJ5egiyyH6BXXwx3nJnHnTNaA+aguGI47b//FzudYfzB3DkL8SFtnzfXNYH3EyT8179nezrOD/UPMgacY
# DATA rgq0zNIsoWpK+tYEk/1X+eOKc61cIRpsLruWfOk/rlDwVxVCz7eaS7Mt3UyBATssGF9gSe4qbylMJ08XlHFRvOlFl/Cx7jWi1xBc
# DATA ft8KJ+g0bYwC4UMuGLkf8U2N+biDwqsVfTBdkBpq9ch3FzCcD9yE49y4WrUAOYZFOA0uM1NB9JPC82dkTZsmXvEeReuNR17PkM4v
# DATA KfBlrpVocCdykaVVe/gGvadnMAUp1jZy7xvkYo82LVGNOpsFnelFLBRkRV+7XN7gdOEo97wdeQbmzkfZilbntXN7QQHwfLHly0sq
# DATA +iYjJeyUzgNvzZIOcvFmMPcs3uX8KSQj0HRAs5SsJhyJrgy2ZuUH4yxlaicLNBOXGPyeBFmcNXK97lynYA8G2Wvs+RkVH0TPDXeA
# DATA Z8/oPejI/ylmKPPvEXYcj0duZ+UrWDo3TqB38SFPS7B3XlJcS1WwtDYOptbjSZgkXDRQzKG7Ga98rtVsz9hYx/4UZW2tuAG0dO3L
# DATA bv1cCc+Z+XLuRtP4JXWEh9Be/RiV4DqJ6QtWhXO5faj18q0PnSbCqRmucyu5/nWdpHRjksJ0MU5QtS7BUV39cNtv5h25p1zaUrkM
# DATA iOmJdgqaRhBREg0o96C9R+YuGXJ8bFtaQ2O+nFbPpKAlFunD6Z3XOQVMnLphMFvgBdAyXf4RIyXqI4OyPQF1v9OsG8BrThaKGjFb
# DATA RNCa8nC6j0/EEaqHJYE1hmfooIqjTM95nEyShZubaWWY58cGkKwV5CVx28iqD5Hvg23EuaPq5j2+b4svGXVCs9KMI7NmOrdJPI74
# DATA KBTeRgBvbvH7HPOVsbAW4QVLLWXSJ1S+XkivouosBlxYURcyd1Kk1FKzLCpcPnc5T5d0f4KaGQxhX/mnXtR3Z8vYYDpi3mP+Apm3
# DATA bxtEe3eYWPwxde6C46yI7t298LBqlV7kGp9SVvd1HM8EOLz8AJip2jf0m6XL5DcRYrbdLODCQbEiTmtIy7aWhMbMPapAfmfrBSdu
# DATA eF8mt+6PGeCD+Qkv5T4Cq6q66gI5ScI+Qvu22PzKceqnKjtup0NrWFZf4uveI22noaOQLlON8KAe61MT0fIrNesCdc3JEQBc160H
# DATA IY9yYGtSVAMYmtS9u5yZ0u3KjhuWyKBC7+Py3aYqnS6Ac4a5vecyPGtIOsyHNvt9LE7nqYkxiXMfpsspWZqOJ1IaOHpvycY2w1ta
# DATA MB82xvvmQBDeg1LezCvxqXSMbckpGjn6cN3RCacfrNgrv3F+V/9oW2/6rbKSnMdaZgqKgPHg5om2VgtH9sRug92MrD+ez11v7xDa
# DATA vb43HOmaASVc/MFL0L/va/E2gvcRZesYkWBbJorHMdq0T4Gn+FSEt67Y4QyIkFIHpXa9q+sVVnc+oTq8emlqOZ2Nl/STbb/1uCCl
# DATA pUec6I9lYUtZHlZTzJrIrMN0Oebr89AJP75Vim2yWLU43N+osouLCiC/FdjvbO+MNpWFGJ7q6sF0a7pisDlKqdS+jWv9g4vw2ibR
# DATA hxT0ZdmDcU2+imlbWa4r2iOrtcrzsgJsva5syAd82UpSu2VxxSWs7mqjLySz/9dzDusiDb/HMR6o/9IetDqu/7c56A1af/D/fkf+
# DATA 3y8lqqrzAYVzyEVe7HQV2x8VFrDQmcHd5+/N1W251/1b91+CHfYSTO43K7zBlu9X6rXY9Sf4oDOprXKWi70O2/kyFFZiNN+7Rpru
# DATA /QeZKTHpajl9Tb63BfDEcTAZRsGWc0TBsvZqWCMjH6FliJQiSP25R474eUmFDBXy5lDVIrgEfpSB7aOUH7m8meZjomRWOrul5VOD
# DATA J6owC18GUlT0x7C4pe9p/rjOTorVXVjZrHK1JicZckUAOkHgPBbK4+cwx/vUyXf/5d0vuba3KuT9D/Dnt+9//v6v3/2zUOb6u9+8
# DATA +3u8wv7dP2EhcF3JQ+DPrIN+uSuo5fJP+0ydeSbnUx9RZv7uwRlQrXGZAZUexwLkv3lgBpQ4Tdrp2+CsQmnd51t+QEQaIIEyafCc
# DATA +LO5SCiQpaArOPkmoeUMFxiUA3NVnyUEJSd6aiGumB40S9DxhjRzxvhw7ynHUfhnckYI7hwfJgdsCTZ9GpwulEmmdhZ0Ordb4o0O
# DATA ycJqKD88eBbw3f+l8Mr13Anrv3n/N0RSWMkdPmH59/d/QzXh3/8nePyPVH7+n+Glf+EjgyUF9IVYLBDpGAJaAsDc1J2yTEDBJOp3
# DATA kXCC+QQ+3D0I83/BwvO/QSJ/9/dANQjLb7gsPpalB0qxCtNjvft3/wxT+Tl8/9uV8BLJAIR1E1kg2M9ycJ+XZ4TJdWcjK7D0Vo9y
# DATA t/4WNvHdOtgjyzfrb7HDuwZw7sblzyq5dKyZcmGM7gliWT1vvWUodd2/czUYD1MpWDEmbEAX59ESqJNJ1kM2JpzzvY/JsrS5ESwE
# DATA LMOv3v3L+78r2cW/qNTKzl2tuHP9kej4Y4mGVfhq9vyJeDM9feEmOzA+dGrMaH/x7h/hyy/f/7WPf/ADkBnM7l6e9fhjLy7EpgoA
# DATA 3pZWXgFAxQJXdkIfVSTsg2cNW+rvfNprv6aJ8u0Q/DPM/efv/gX+7xf/g7237W4ru84E85m/4krulYurAiBSUqnKUKGqWRKrirFE
# DATA akjKVWUKwYDEpQgXCCC4gCia5lpOnEw6K55O0jMfes2snp6sma+zllNxJY7tsv+C9Bfml8zZL+ecfV7uBUipyj2duNMl4t5zz/vZ
# DATA e5/98uwl1hpJMSZ3QfqNfSOXTM1r7I0SXD3xPESspedE0/evW/uFOgA3mX0WN/vj0xFQ9Jt4JG4GhwE/p5k5mI5P1ZWoqz/pzqdD
# DATA JqfUhbfMKRFfkXRC5fTsA4HBeS4LyF6OECNH/AUT4p+8/Cf199+9/DpRM/wVph/5BWYBgZ34m5e/TD4ezD6ZH/gB3OV6SjEGinFF
# DATA RK5MIjhgkX16jQgOGkztxo3bVzovvBlgAD+p2CQsAmqBRIerqDU9nIVin5PQB0he1vIlvgqZcUXktzJOrRX8KDLK/4oM8Re8SJRT
# DATA hXOgJGqh6IyoM5NgrYoeJlSrG0qhu7svRa+Ob0Ql1tQu4Uz78JtT4PIBg4RvtUAe2teyUAfHriUnEE544yJr6DjrcX7jBr50omK4
# DATA I0YqwQysKHiYd1oQ8eJhZN9VYWK9KRy6lt550SMJTeCWbLkbVANboEWLs0PV6B+mgLwxhmgap9yK6qUWn6ot6CZ0UXzjjIBQGGjy
# DATA nBcdzg9qPhsXTC5QGkgr99bfhiKMoq/yzDi0gmQzVRykONiPlPLnpwKbDEe1wB3AkTp5TI7cuVQtoHcLqgml0sio/xP2+k/VQP4G
# DATA xAcl34Wip3r0pSIrP0U+9EtvSkB8VV+9+ktxFOGhczVCemNgFwdHZ12Ok2WgMblnBpGrtRjVMigmu5+sN1ShGN0TgveXaiWJtCsi
# DATA n5YFLlMH02lLyY9vOMwerRfoczE/qZ1QrLvJzCrKvVvGC8p38csvo4NX44a1+g8oV/wmgUxbQDLVg9++/BchNwCNKhw755IB/Sya
# DATA OzqVmoiMD1klOJoPim7voBgP5zN2Rk+bTXSPwrcAdFmUxPJrHlozEAIYFiBwAjSowPICmLrQoBCpdoeaLxY/f4fb/2dJdGK/SqPj
# DATA 0iMolmoaeNuXwMQg/5g6Sn8FGdDoOF2qcWwRdNZejDvY58iJIgZNkBqdhJenlcUZ/fV4Gu7y4GMN2xD1QyifeUU0nIoWCLe6rGNO
# DATA rnFHw3OnS4d6oAJAGH13MVVon0kOXc86nUscPiQwRk4BavgLYA4v/xEOmqCghuZ+DTcaPJZahCm90BCDQ+pYhjMhBmbTaQdrKiuK
# DATA rmtJPVdfXr7P/Lka9T8Sg331P6m/f7lgpS2kk+iyRNHQTpXiVuCpX3WImFRzCq6i72qL1/g/w7LCnUwt65+TZoYO7RW4DY5NylBC
# DATA 72lDlIk5uuyTbco1/hfsvZKHfie5P1QS2+DQGkFBg12gCx21xUz2nnWG6DuljEzP6mESdYfD8SnpAP2Jq+upNLf9jvFJZdfVtc6F
# DATA Y8vXfbcn0jzCDYfeCnxR4JaXcGfCrIz/iKftn+F0lR09LaiBJ0TbaXklWJdzX4Qmd4p1R/hUUsK4MO+2C5bQ8dDop/oMXcSXteg9
# DATA z/s1Uu67K3r9+vX70CNcG3XO570hUvo+31PYS36kbRuz4x5oLDi6jRwXLXUF44nLEwz4FOd6tXhEoSyAx187KZRDvehhMErRjyuw
# DATA XqxUEbz+N6nCuE/BtL/VltBIlVKHRunCH+jnYQVOIuDvvqaSweYjlafunzAXKmgk1ZFbQkFVJrBcBiCqlBWV+oeAmUisONgKXCkm
# DATA rMeeFituVMA8+Ynj3RYt7nfKUlPCsdK0Nfdbt1BJUEsPhuMDSoRAV58SDxhikEvCTnkzcVnG2V7EOF1ZJQDH4kpX4gImbFotxhnW
# DATA wA8uLar9XsQ0X2Ch+7s/BGYG1m5pYuTJrblyEOVyyGWO4gIB5RLCybebwZt8b5woWq15xJOCCkzSKhJim+OHlyKffZPhtbPes2qf
# DATA IWMQXa4+q2NPfx+5yF11W1VJ7Qe33LBQ1blsYe0betU06Drgl74nbXNkkwiNMy2S639AVZBpO+qXrNW8YskI/w9Ch82zIB879wqO
# DATA iulUKw6O4qdQD5Tq8WTs5NAnEIlYrV9RnZ+jnX/L7aAdct32tLLcnzitnozMW8zt058ZfXpD5uKpEfFD2F2GIgW816+baEBpzSyK
# DATA k5PkYNQ8mANqS0n1RV5aj76p+TNjrrB6YoKqY/nsNYRNXQIakndoCaAIs1dsE09U2FPaKICKhN9nC7x3iRntnhXqRrPxQt3v1q7o
# DATA c+hkM/p9+P9B+Peqn/9t9c7tO//m//ct+f/tTXujgg6lutBSDizFyCD+p+AYB9Am5FN1g7XB3opOgeQ8ns+oLOKKqCLgM94bFsun
# DATA fjscT85eP6nb4JnqvPk1682WjyTXqd6mQxC5CXnGfQZuzGCZxf7wMxxRYsuhmqUOf81H+LebQg4OMuVlGSlGOYPAKjjseIvuoi5N
# DATA yVoWDYZhYxSp1kOllG1iVF62MyA9+IcZ25AnMJ67LTHTf6JogI5VUNwbVkfJkoegvEoeGfJAMq+lg1Ynsp70B71no7ESrA9J56Fk
# DATA Z4SdmY2T4nh8ajYKEjncKCjNzrknFECGO4Zt3+pjsjzhq3oyntDudGISGcARp5ByfMm7jE6C46of6Ju2df9sUqYh87ISZc6fjWW0
# DATA CuAt8qfsPfIvYMhzU53okVE2hIXJe8Ie/N/qsvAvoGELGkITILipuG5t0bQ+Op2QhjuyMctuf8w0wRFDRMluoMe49Xq9rrSPWfso
# DATA uFWQPvtr3+1CXcde/s51roA+G6hYdQObdXsIYCG9hvlAmLx8cpPZ5H1d2Jw16z5cT2xsA+Mciwki1wz1MUKa92bN3e7mo+0HGzVC
# DATA Op514Z31mYWCf5isjhVbLIemB6c2/lqRFrh5j/Fum6tfy+yY/w1vqT9X86iupHTv/BX62PwWdEi/A/syLIu6hv5azWxwJ//Nq5+S
# DATA /R1u3/9MfohosP/1q/+YukCQXZ5rvqrybDtOFik8Slt2PwIcKMWCtBKCf05Rr8o/kx/D9KytYYLG5+quBWpdng31AK+YBDehn6rf
# DATA fhKQeL9aVpeqJrQ4VEdgwJ1CuW40g3hwDyB7DjoV4Sqbqyeo7a1x+TgUNmcVgD1yNAa1uiY6BZO4QH7EhlwFIu+n3Ydb33P3k9Gd
# DATA miI7Gx+HRczbB5s7FW93t+979ZdqXJcnkLDtkCr9HDbdr+SWJBu52JRxR8KK/hH1ko/oVL3zDhk4Sg/PJQb292q/k3LnH3BIXyWv
# DATA /pyIGrjkVg9IHSf0/v4n9t/VEwEfKUqH9mZQIP0KPHjVI3J5q4kG7q4qAcJr5ZcJ5O8wTh69yWR41nWpHf0DcVl4kXfYqb6kYJFW
# DATA Sd4QlCPGoEMaF2RpoPL7dI47dXi+3d15sL318HN1VvGX2l4b9/e2d8yDre2Pth8+3P6UwVTlJZTPhyp2hKfDtulYGWvOmRdHHTWR
# DATA plNMIjr1RD8h6tBxdnhIkLXFy1TEJElUREQpnmbqsjT3l+QliK4+v2Z3A9gVQIDZ1wlILxUXMoTjVosrGtdeBPQuNqsw5YTNZ9/a
# DATA 4eoJIAQHbIs8+v35WIniKqrKD4dKunRa5hgec6Vgf0Wh+QCBtjvoSxD3ILog1KuJ3USGRUoHTKqXvM/NcN3OTNpob2ijN0J3Lm+F
# DATA GUOD4Zm1pfUm6vvIilDX0jqZJ6qKZpRSyUZTuKDk5pNgkAXAQdd4DABAG/EZcSS66CjIscrpLTNhr1eqw7FuiZGsBFWrV0Hd6pms
# DATA 3FlMfeY81ekSEs1/UhTyH1ACRNdB3TZ8rgXGcJdkUr6zNw5/jDjPtpN2ptkOC9E0MDXBHJoQIihBm2o+0liv/dRQoNyLQCJjivm5
# DATA jDynhDKkEl+TNSJRjAlsCL8mB2prNkGugq77/4gOhuhLiKI3xpKEInOdelgHZ1j+KwWUZpK78Ml+CvqCXX5o3FIZc7l7rK6F+hZn
# DATA 4mmBVLhcR3hqc2E191kgA+M7fKju2YB7wfdu+gitaK2blIOGnlDQkfakh4uPe1NUFTShi2h/VNNOXaxol7+Zq1nQVmr4PVGX5dPx
# DATA tG9+q5vE4pX7WxtP8adSeeKaupBxfA0rqsSBPyMPeGIQP0GO8JsEF1IJIhy3BKL6q79Ek9O/lF9ADciYVVnUatB3jNXTy1Tn4cFe
# DATA gL/+ZJ4D0iv8eTTtPTuxaVQccKGypWC8Io2TpgqwV4rGisEAyW4+el4DlSwn75YANV/kZ/zUVB2LSuvNVOchMm2a/nHtg1b+AlZk
# DATA P3k667yVfQD7wIbaqBo5egZe32g3b/y7VJJRSJedg5K7xrUSShBIUc1HHl2FFwRYB0kCTHkKGU26Leg+0JC22Yq6sqNh71nRxior
# DATA 7AlcP/yjMyHrRMiYXeWtsAF+5UDtqs9Nanh1sQUVOKBEK+EHEnXjfwud49EAaes1mI/60lnlSAfmoQMHfuqAXYijzTDBCLgSaMhF
# DATA 5Bw1qKNB4e8lHQq+GBEOmAzDA0MXhzseDEb9FC8H4r0Gg4MScAul3yVJ2L1v0XYAM5diWlCrCYivnhmlyBvfSrP9Wx3/yWrnymPn
# DATA CAuIIDqnsVy0zqmmi9Z0nPqSI303nvLKihQ4y4i2R+nL/8ocBJzYf4b8l0XWX4FKQBEiEmy/SnQvErryxb0Qt54NRi+cZEW033BY
# DATA chPjC97Fk+n4xRkZceg0OaymnnyhFr6dHvb6/bPUag8Nhah98N41kRy32ehkLomg6ohK1D4IyrKdHjTm0FW8VfGNyXBCVlHaOR2p
# DATA fTNGEHb6cMXFdAM5eD6yxGQUoyY8PCYkhoRsStdG3Sv9F4ZnQM3vi7RZLjIc7w6YNQrgxTVpeT20dA4m5ST749rT4gbmcJiiE8LT
# DATA 4q2stv/H9xTFrd3LAgBU4dND4+GUnPiP4gi4ADR19OgWIkfS37c7RDdjdlB1oUCZblW4XY8krJCmWjohI1JTgXcEUB/gGUSoJSHs
# DATA JXmVUL5GYmTfcXBBxQHjvqjOIOlIz1OKp6ZK4BH/rWs61zWFOZ3cEEFAqTmiUEHZE/o+4jY1QimVJ5SqQK5xjtpgrMpFLMCev2X8
# DATA hJq4aaCBLGn4Dy88FQ3Oo0YlhB9ZuHdkjszC0YnzTl0sP/09iEagIwE55xcoBn8FEi+Kul+jsuQX9ORLkIl/hx43Xyqq9Dfq6W9Q
# DATA dJrmEOmTEwW5J6/iSLXgKk4BR6gWNW9e/XVaDqloksYCLFQ9EcrF4LZBgpUxb1gGAmy8bbWi5kiqx3xPgspNhiyx+ymvU5ClKlTx
# DATA o0Bm2Dh2T1a5r9rqIAaw0ccG+fEwo32T04JiE9h8kEYN/io//xwhd0J6W8+8YLR377zzTnkDmE7gQq6I6r3OD9sf6Dgmsx5MPVpy
# DATA riOrthKfFaPtYFFMNzR6juB54OWB16G6zSlj0znO2ZMXS5AYAR9ycDrC31bdjEKgPVPnPv3lgBPv272GNgvbIbjX4gdad+cJa8xU
# DATA CB0PJ5k4GIHHehK4lt+1YQ9F+MF0PEK9Ds2ouv3OKKd8EZHrS4J1eJ7gmqI+NxO/r6+hsCTo0Sg0iJrY8ZVcGzZlj/zp1y9S4RyD
# DATA S4mSR7Cs1Be4dUBXbG6pjhuotdxdRRxtgJih7rMGH9uN5B7BQvqE2tupp/yJfPmdZO84Vxy3mCV618Fp6s1nx+PpQJ26wfOcw2dH
# DATA +Sl06h5fyignFllvJwArPBuPw8wxR9rIOhiVdQH1gdPBM0QRbrvHCxdE2IJMeCqte13QNd+XKTJ+YLzYif3GWodgf/VVruxaSNcn
# DATA cxdULequRu97jgtSlM6IG62t6Vw106J1u3DhNe3yl2/Rchmdv9l3yncwtAKq1YcULFvYKyDojIJpHhrEX6IfFkM35YNEUJGKYf5Q
# DATA 7foGhlJbPR8/RgGQAS/5kTocXki0rcSeoDoHaYgzBc0dpXVOGad7qSkOeCzCceRJp8GgZooHAmNM2o57A3YsE6EWrtccu0TUoKge
# DATA K3tNpjdSG1CiITMHShaaTsZD9mnEZ2oBGujNMWcnWQdeVmoQdWxHBLtzn9Pca+VaPbkhNIZg4BkcogsFo/y479H9fFeTSSzQ8dpE
# DATA 0hmSXxnGQGOV9LZjFJ+I6WiCVCqouAYo1Kp47ZAHMfa4YEKrCJ8KUAzdzr72Wz8Yj4c1iXjIf9Ogd2e0CoZwcNo4PduwVVCoQeLd
# DATA SnTz+FkLnZGUPJNP4I8abSNpkdYB9sYm7X5Ar/19PuUutMxg7IALHnFxIWQN6CQQQxag4adFnNXUlfYGb+uPfDHQk2aQ9wcnC2QA
# DATA K+cs/QmThAa33Tw7GaZh/2oVFWDy0ubsBRwGcqXAcaO7t18iCzInV/jpRMYR+BzAdBq9QQ6OVqHhSeuEXRNUHZyquie54pX6AfiE
# DATA oIwqfwNT4d+DEULdykfkcqk4xTQ/7Q2HjDZ+g78djseTg97hF7I+0F93pznNomO0NbprK+6QA19Nv7GpKM8mGJUq2zasBA4VMJ0a
# DATA JQB2CvE1VVtArrWXN8z8H+qC5muB5EXMXLJMW3CNQ3W1KgUabBdSBHxS6EoG8A9/bV2p7Lo4dwP0A4h0HVO02U+M5QkmGuizFnWQ
# DATA 2A/H8/7RsIfopOmzQyAE2ZKuYb8g0C7U4QMulAF7+y2agP8h2Xu4WzIotdTjad8YYNiSuYSx1Bqe9NZcekrsF2ZGINNCMct7aI+D
# DATA m0G/N1Rfvt4M/IT8isBy8adwS4drvD9+7TRluuSay6DPu+rdIx1dYfppxl9zzpMZn3OYssr5wHYR6UgMfPG4/3e07v+cwKJwxJ/s
# DATA 7T3eBSgc+KOB4/8FWt4Q5kTaaH7uIerozQHG/1+gk9XPTCxR+eSVQPDBWJdc3uVWF7QlX7KN6uuqtf0ytEP9/NVf+N1GOx2SSkHP
# DATA 4GfNkFWzsemHrweI7JDHlEXvzp3bLAK8mPbOoo1IWk2yuPy9oKlNKsytvWub04DMdie2SzcymSnEOuCS+aX1mmFb+Ikexu7Gw492
# DATA 9zbWH3Zxx3Ufb+/saWmNq5TdoDMWabEWdlrPu30g8344r7xx67OmZTdvOJ+oRd/hIlpKc85oZUfDI40uqn7byx0LrwVhTsSQfMij
# DATA 42xKsn/3JgNcCZC/7Q6u23124eNgYHVo3bq9nPvQfyVj76u/TtYfb9adkwXAQIwU9PPkM9Vk4FxmsYHYucz1EoltDZiRqj2Ft3sY
# DATA xLImIuq/nb9YpRfWPeGfGc1JOCcYSvhrSV2ZEhJ93fV4AA/Q3R0wtHdXLzUA23/14TJ9jFJ5E3NdHPemZJFZ4MfEbowxnySU1Zw7
# DATA UsSNBGolXxqfjIhs6BhH7Avpfnl9hRel7a3eChw4sMD7yl7y7ABaaCulgzEewmTUjC+H465hR09yLSM5WqeNJfzBjG99dCpXvCgy
# DATA 61QiJkBW+mSKKTT2UzX2/dXO5foStCZnGdbqAQ0zrItXkjxagHBxycyNJ1CT6crrFXNSNUAhAdACudOyH37RcSajulNGzFosZ/xn
# DATA i4QWN/RU+jQ1k5d/j6LHX6L35c/BNv0VFqcwcnIY0/42gKT7NX5Kz1lw/Tk//JWBlqMp8a5c6iHaQOAlLVOqZ8He09pmNtw7ixHO
# DATA HbE9FoIeTtH/g1HnfyanhnyTEUfOOuuTf5BgAUDs5xPh2UcPyLmQT1zDARBekOuevofE9YNpDa/Fq+N3wFeZ4pkKmQhC3c5RE4O3
# DATA fooAQABzrWlEKtaSN5xUTZ16ov4L7v+0/Vv2ru5qXUij3ErOLzD9JdymzE9SsLSSfVAuTo4Beryl/iBtAKLF0kC4W/QjuxDY5hUX
# DATA ZFewqMWvYfHbiEwexBKMFXZ9kbha1PVcDxeImWREs74J+YuZ07KQzHWcyoIqBkexMVxr+3XHpDUo5kyMF1SNyiKo4iNegdQzVIYt
# DATA C5Wd24GLwHAS9EZ1saI3ZT3SYP/w6YfYsXZQNQmM69CxtrsTyK/h6Ej9DRYZvjK4XOFanLJzaqlQZsAVOjedd9iyPm1pNLGtdPHU
# DATA MEpCK+2qotWx8koILFRPK63KslsOmh+rdIb3oRhZST0b9j5jWrFuN2oRMFOZcYYIrlwHEIZt6iRrL6AMnp8G+cFUA9zTaBZdN6he
# DATA voaXWjbtRjMYUvWkKwjB0TQvjmsaYsL0vu7LaPUK66m/VgbAhRyou0Rn264+UU93vEocHRxJ0+3Ia4EhiCkElu+h/RK9DRFNeDBq
# DATA FvmMs//UUs4bRVYPF+YKfZ8iroqUPRUc1PDCOdcWBeOM6JrHsYRjHqdvTApg8GolN9jUNOeIBTIhGLer9sjN573pzeHgwOK931SC
# DATA Qrp8YNL/ZbQqRgggoPafUdzJP1AwqEGlKXXX23u4q6Sn/yLVNiQsfYV3LimHfaldjtV//6OEh8Q51naMc/LFbLEjJmicyPeSuKw9
# DATA k+q0H+ZTSAesyvD8t0qnBtm79sPki4WAUQWj23Dwo7zfNdtlnzdB9YJW+6t4gyG2iBtAJPW9qakub0hnzMF+We3I4Ua200V1lyLb
# DATA u2qMgLsm9mZH5FyGaCExUU7F4YSaobvnpWQ3K9rl5v8AjQg3aaGm+IHBaWIvXqO41DuI59WEPPrfGe9euDDbl/tUYcdzC4YakB3I
# DATA klyFuts44eRLRn79F98XDSMf/wJVvV9DgIa+1vyqMkSMj/Q98kRz3W05CqBkrp1Umi/O7ClYRL/3DRXtRKvYv0UwYo7F1Mxb5m2n
# DATA rvZ9i8yso46KrxGvs+eMWWJWRvO+ADK3nAZTSJqNvZ/ucg/cLe5YlB/hYG0aHbHVH+RgJUKxp3q/s4rRfMjNZoG/KKHkYi/pLFwq
# DATA 0tYE/qAN7WfOXoEbLbAAjhiJby8f7dBZOe6X9HJVPRbHhTPHGuFMTWn4ttxuy0I0Fl7HqEIU690IVlmXL4n0+3n/MWxQ/A74gFeC
# DATA rPxqY7lCKJTeX+A5UU+E1DI4urQAV7JqO9L9lIHgPEdVnVrhfyYLmqeTQIhqREoINR1fL8O6f8nY+S6IXWBwsoalyMhjA/bfaCEA
# DATA P3f0s1CSPVrsCnp7g2rTjhRCwvReYD3B/cQLqQ8DMy7jn4JNe1lbSrv3+s4qKMXzlsa/7L1EH0wpONXIWb8JnigLbiriQiVcocB3
# DATA 06BdBEpqodeIL5trRnY1HgscgKP/e1P2HejGoo1mamWlR7WG5QoKFtfZWidqdfzBzbo6WfVWIgmz9B0Q11vjQ6JqzBlHPWbgaQf2
# DATA vfrSi+M6o5SshKdLQZlN971uRtGk9LYUjVDTA9r6eHPrs+7W+qON7ifru59kYQRGZJs61B6x5iLl3IqG+bPe4dmlZlIbmLqzw0kJ
# DATA UEdoOY1quMRDI9RSh+rcsStNzqI44SDiSnEWjLjyIx9+7l3q7gGbYIwCZiWv/s5EoYKh0SluNOpfoigilehas+6HY3AuR1Tm/xKF
# DATA 4z+T3gwVi+loJI0N0DFixu21i0zn/21aNxWj9wPeXchcXhSwFRvJrilEOx2kGtv21vFtWZXvMrEdxkwZEKLIs7pHYiKKUbzY47Zd
# DATA fI1xkhOwa2+qzxxW4gGdw6N9U7IjZwr2np4u8hHOQmUUMeDF2iiUMj32Tdy7QVF0DULlRlYuFg9gqnqouawK3sXaleByM58d3sRa
# DATA b0JFzf7N1dVI/Q7Ztm2UepoPJEobtuUwLNJN21jAoguQ1t2DOUrvCBm2duvde09Hl1BsReJM0buMEqly1ijyuUIKFI0wVS+Y3tGB
# DATA q+yjdx1ibRbR5ZqZJAFDe4iemFXL4iw2lG+c5gcMc2xo/PaDje76fUXiH6/vfbLAlwHbDCyFofLN2cPwEXfMBgRFObfbGOyF8i7E
# DATA d4o7a1A2FrTJNEkE8i4UiupkCLQUK11eP89d8CM2TEMyupTsOP1Q14He4XHBk4z14jZEdew7Nn4gLY653InmOk8/2tne2utubD3o
# DATA Pth+tL65BcpG6RshRv54fWvjoS2m31j1B1jv4Zrr4HKoh94kUnAXgGso4rjA/6GTObQVWvAubXrQoasA+xP4JAV7ea29rGOCO2f7
# DATA 6e6TD7uPn3z4cPO+ngrdEAbUhqAToUxZFra2P6L4BjMv+67RC1X9IyR7qPo57T3PGxHIbxP5tiIE1WCvRjaO8PiI7hsuqK2O8jrS
# DATA Jhw9eYdpS0c1z32xbRzXyklPyUIH/nydUDT3796645PxJOIQWEeKstBhDbS7ZTJgRHbMKvrvuldK9l/qXWlzS1R6EUZH6zbnD9f0
# DATA LNRYOSqtUr3VpRUtusHx6SjvOw3GApSk1sz9oh4/JlndsaV2MnEQFqBvXZmExQhQZ+UKVOrbJBPnEWrWqqBlF+5S8zYLSOgjjf9b
# DATA uvDx0hDmWkJ9cO3IwcbmcRHIYK2V129j8UJ9E5zNJVam/bJOchATuxp19tGjCX9luJXo+1isFZdaCVTVmpxTwKjuAcb9coCxgEx7
# DATA YDwkBbPwMk8QCxXxxlwnbx/ybOp3BU8ynodlJ5QEK/MF1UN+be1EuimRsdYoO6kMdBDDbqrFtt58Nk79YN/X94aR9ZaGEck0ozws
# DATA W9D4hHmhRFixHtsyIUXIw0rd07nhtu7xleMzguijL91k7l/dK7s5aSgMT1GUWnc+vVtRjm7jf8WNp+0Y+RUj4EA6+gelb/BWafu+
# DATA KyH8UT6dDY6ApvImb9cceicPQ7Zg2xryUNnMrthXRTutM3RJKZW1hCSz/oLOqSp1zZbVPEacQu00EvZQ7cL7usp20AhGK6KJoc0d
# DATA 9Ty1senqMUjtOFK3sklBauhPTIxUZ16Fuo/kwnfjBn/qkS2cCek0LoONa+nRfDg8PAYnoEl+AmdqMh08VwQOf2alUbERjxP1lxM1
# DATA ubRvue/8Tg6v3TJAzxhyJn0SgkmaihjExfyuwnIxJcnfrGetTiXiAJdD8xcCEc7OuO1Sfp0RwAKGHXpKeoLw6ZohuVdnzm5Q8ckV
# DATA ZYRFFV1NXCibvdhNuEwQkMvYsXBc3MvqAGb7pX9hXmKs19pL9D/i0kqt2hgOeuCaQrlVDwE0Aj71BepPPM9M0YT+ka3Es9fFZW6q
# DATA 2JW6dZ+uJnYvaQWLC+eLF6NSdP9O8hDx4Cidx7wAqBXINEp8okgm8wM1ouTJzsOEMOMpkyzDuhFGr5rhaV4UzeW0UhSu/ywHAXRI
# DATA GUpHTAJ485JHfilmDX+2ADK5FLKwzOzO1XoZnkb9ieItkj7KHaHrQq8fbU7feLS1/un690GRCvoxNXUUPxTTO+Gy6EYyBxVWUYYl
# DATA R1S21XlECKRr/r604zV/We17HRbqeN4KSx2pSDVwKY1NactF+9Vz6FNUrxfIN2ibXRLxOgZ3bVieqbQE+TpKYM1HWYlrv0/L7Qed
# DATA kF97tSEjAdd0A9rG+B62Y9+BvJKIa2NxeNBork74YGrRklgoJvi9FzOGuVSc+4zpgAVkMvWAFwqF+YB3iHncMFlgHMiRwaifvyDE
# DATA kSw2z3qop1NFEywcj+dgLtOGk53MwxySAFoSe2gh3A4lJGSIBKcvZpApXkUYiR3+dtA/YsUMZjWlN+R8UXnB+0NPv4O8scSqMu+U
# DATA Y8XwML2aFG1olHIwVYOZOnObMxRi5XeZD4gWR+/xna50AJ6BniKRP+65g5Ks1t8IHV3momaylxMK3jghnAEnTBcd76MZAGskfe8t
# DATA smjQVMMtnN92YnmWixhZ5g0X4D1B3NfEIDEd5g11SKe5BG3q55PC/DiYD4Z9xrpS1wtUq4C3XgWQ6Y3aftroc5IEniaKUKEq0TUc
# DATA daA3KCG0m0vGm6CA25bNVlR6Iybe659VgSwxXmXO8VA6oK1GdoFy2BnO+rkPWc3yF/nhfNY7GCJW1mYaTWwG7vCECYY7y7TUnKid
# DATA BysD7dNko2WiMSFtOBIosEQYx8sSMwRlliRTJ1fSmBpUgTDPiE0L11QTiukg65Rql/F4gLKM57P27dVVVlFTKkjx4a75c8PN+XgZ
# DATA F13ppEkuuhICJ3n5K3L/aOiY/1c/jfqAWwCdX2qwUsrLxN7l/4SKHPBD/7U66pgXDq+LTPmUPAmEUSZC4vjM8sQGRPUoerJD93A4
# DATA dMOcVhLqzPsNqJZu5BxcmUVzy3B9fEcRgXTrIN64n0X2ayT+TiZtUQcTVrVju+3F6mGzNlIvNZFl2dI8fEkDi+TLAvqK400x1O31
# DATA ufTVOO/0hE6g4oKSTqauyUYSrWEf80njOHxG9iGNiOL1ndw9/N1NgyiIOYmLJq0XjyWWA08yfc2suQquNHOUQwJ800WZDO4zJvDL
# DATA eh1QBRFoXh4GY6faxDgxHwyqtzkfocP7yaCAW113/EV7EVS8K9tQNXUBwMuYu14nLBZvXffvhPIdEdmOpIQSp0563mc2SZTt6kIB
# DATA yY3utsSh7ZKDiPRGThckrTFXUruwizrk5alS0CqOGLjlgiZF+Khz0nSwQwn35fbIQTtb2tE4KqM44h6iMeEpdJuQub14AEIjy5hx
# DATA X+RnMmPSJQm5TcMjwuHNPC4D+sYQC9pqoKMQ/xm9PYFl/QfHcvDNn1arZwgQrPmASqRsF9CaC1RrWnUD19o+WVg2SCzI3enkBENk
# DATA i58tygrWTMAV9eWXiAahXUO12y5kbTRhH47V5soHxhGoLkNbXE8z7AIbA1FdSSYuj5D6mcrZ/tEEfXJ30htoFhkYh5DN2Yd1QmWm
# DATA wg7K7CIDh6eOInHQJsQtyf1dvuw22TcLZJR62I/o5MD/UbLvG0yUXONpJ5rkXFTLOhGlB7kjzFgBfq6nvOWtQD2Rc8CxucjhxeOs
# DATA KQIh1RdqTmVJSKkjS1wEF53lD7t23SXVggHSjsyys1lFI0YtEWWKulcoU9WNlGcTeToMISu5lWlA+Gv6vh8nAKHYFBX/WCzSwh92
# DATA LQJ1TTUFaCvZgqmx8hfZHaXcVXf9Dy5b1evVYaRRt55AqeSGXTniZoezJkhxsLxpn6LFSlL1npwZjLhiEPQK5GD6/4qvotexusUO
# DATA c0V4PWYVG5xWCmkbqSPDuxjALZfRR7ub+bjBF1Ecd1bOmiMakplWGfo6q2BjYGOl2PkUsCE+dFDH3M+Md0A5HDvV5I/U6OO8ifXL
# DATA Raul5OkUfSX6WWJQLZsbUws6dvCPK0yV++nrTZau641N1+JzViVul+G2L6ksjcgXJoiyrV3AW9HbMmO+Q9A23oD1ndjRDmIuKrRx
# DATA oHoaq5N/6LyrVNqqrzEWA0vdtMGXWKbX701mjLLvhWWWphJbRttQmtfc0dWa5OacnhJ/1AR7krg4RnZi6Sq0wXhiShnUZzkH55sH
# DATA +etyfERZd7I3tYyk3XB1HVBsljrJiyIX4GC7hVqsNFsEYaX1XIHH9PJca1m9mJGGlleLIURVoBVzBTojqPrcIirSxaQ1EVGxpNIt
# DATA qKk77J2N5xi57QghIZtckpYErLJUKonepWBJV5ZbRr5RfKi+38A/FRcRt21HRetewk0mZcOGlkql/JoQ42xQOy9F67PHtBXN6uEt
# DATA SCyhgYfpZzD/AljQbClnrTeDuIkqTa9nitw90vepZVxeyYuzzjCFj3oTeX1alDQh01l2n+fTwdEZxsczKWoto8rim65Zto7nbRpT
# DATA dTkq4Fa4pXtKRkZ6bTsjmUBWofS33Pma4c4azyfaFSeRo1enzlUdHyMtqcgg7ARUuYxNPailN3uTwU3IjnSTcnek5GUAbdC+uKkR
# DATA QSeAdUYRA8PBQXOa/4kSkWdNNCN26W3Ne4cs+xM140P17lxnAurnvT6nsMKpPRmriRiPBoc10PWv3SKMxdNjSN0UFHjPfC7UZb7u
# DATA BKxx3OEm/EP+b9ri9XYGqgzF6tTMFZF7NtuUYyvjyp3Gc6TkniBWLXDjUBMc/+hg3D9z0/XonqISr7a2eutOciPBf9RslSeI8pKr
# DATA Qb0CGSvyVqd8pdbg8FaV3rcledcOiodjdXzWwXULDFp1RAepSChFaiOrYUJFIej30KL3c5M8mtyyCeXn61c/fflrQm/5EpNBv/wd
# DATA Rt5/BUrEyJ3EWwPmQbxPUSHVBPtjlYaLUooRLJiS2qd5mGwdndYUY1SlEkidnRbJkyebD5q+6Fij9C7oyQaZdrH9Qw6qurN6J6si
# DATA C8tvvviga9u7OMy6mPK6OxVqGPjYl+Z6hQ0SwiNZDPN8UrvFjDKu9eWkEISK8FsPmIfwe7Sel1fzJy//Sf39dy+/ZhMwZFogrL4w
# DATA y3cMeuHXJnWlztZH5trXMPteE3LOYtPA/2pxh7569VcAIOEn14TRxez1Iacrl7uMFfpbE7wGxQTAsdCNwCa2R58ERV9JIUDBG6Al
# DATA Tz2tOX7WJFMa/umoq/EJKFRtsFWkYt3LNNJxU311FWbaHEMVbZAlqwCbVYOYuTDXW0OeqIZmDnGzTXLUaYEcVJXCv5vr02dz2D6P
# DATA 8U1NyLftbrc/Pux2M/FlE3wue/xJLTU9S8GxYwweNe19bdQyNi2d1056LWiXBTEa9WswOhobWNhYg+qWSXH8AFvXfoybDDi9EuP6
# DATA 0jIa/9ZKKk53UV7hS6kfy8VOy5XVKgmsYaROW++yUUnVlcNtsXFCPbN1l+WUWaIu9PrJ7pWV4YQsXAxr0xHAXTL9FehLbD4+mc/m
# DATA 6iZ71lVHfDgvBs/z7rPpeD6pxT+Od0qXUsPpHeLmS0kLMFNrCrC7SpRrp04GlHTJ+sEnrLKJI3C6qmyDRwt3f8YbKWphIrHFU+96
# DATA TEWHWlmJGopWO1R97cbtwAZuDPBCZNM7AH1IPSsUm5gyJ74m1g0Q420AD/upcVn8B0oXtcyh0aOxi+Ve80gbMDlNOEACISJdmRGN
# DATA m8yJ8TnT4+Y4Q0jQSI4zbi8RlCGhRirYi+6kxDQbgG8357nDT+hW746Bf9Mi8A++7PMvG/HIDwzKm/xNjoP4W2ZPCpPegRDnz72f
# DATA Ac9Wa6GBIvnwbDEXKaicVVGApib/kuRLViDIv8xBSNrUo8PRbOiIII47gscv6VpHhHsMLG5c0MULtYXoHEkp2GupkrjgbNehyHb3
# DATA /s7G+l7yY/qx8+DTHf331vZH2w8fbn9ap9TXthm62xXNoz42YFtVIzpN8WoHLbgCLI6meQQvavCfOj95uH3/e92Nz9xrgyvtRAKl
# DATA ac/hDa0/P1HymlRMLdqCWsVUT/JRATEKveJwMGizpzFYQkez9q0MBAi1sF10Ku12cfd3u7B7u93UemgXg2ej+QkuOPzZGzZ3Nz/e
# DATA 29h5VE/s70+ePJbehfSc/qlRBfVk2Ds56PeSG91WQk6vg1lNXy4dQZUkGilX1uR1wtwxvpef0VUicqsi8Xn3THHRk40Xg5lwFfAA
# DATA nXOqzKD73OfQDtzn3JInhmc6oPTl39urhrlMmntH4K0TdTtd4GqK8KIS8kxAM/0OwJgUNfuDf/vf7/F/J73pjw4UDZqcfXNtrKr/
# DATA 3b1zB/9V//P+vX37zjt39TN+/s47d+/+QbL6bUzAHJzyVZP/Stf/O9duzovpzYPB6GY+ep5MzhSHH91euX79+k7e6yvagdsjLRBM
# DATA ENF0MGQCtThFMjtW0vSz41iYoirfVLWsML/Udzr9G8yjQLGA+vVn+umzfIa6FP4JeGzDwYH+CRxF/z0uVtBnCi7lqohmy3Dr0kWm
# DATA pjFFsfWf0Kb+W6p2vGdOX12trXk6H/SpD0x8dR9QyaA4xrjXV0zqcKgGlBi3ANKEGDWDufqqQbNORskvEH2teA8nIFZNTCAaY9BX
# DATA L9oi1oY8qFCY4EA+GxKyIr2UfUU5PZUZuoCnFbP+YNQcFL3Z7KwW+nm6I0gfkS9zIkIIVbXTAQSCkJQ/HmFi9B5lsDnR37cSV0bn
# DATA LvHSN/nfGg0b+R2NnLjWYDSZz/RLM71bY21W9lXsoGTT71jTzkOjiC960+XiNbi74q1dSUATMH2BeHtSPFPTr46D2vL1ZJSfqjYW
# DATA zg80bOpXf/wQEW/vwcHB43JEAX2o64QgSjuY9cnA9rDbHYwGs26Xe0aK+vEXaiOkDjaSNTyQ6sREtEJfnRiFZnF4rKQB7ed7ThYQ
# DATA A1VyYVSsNgQW7LBNOPH2F6zRKXgH4S81edMz+vNo2nsGmyHq+OrN0RP1rGfnAGXX8XwmzoCab1O3rjmNj6fd1kAyaMKyvTcDXbv1
# DATA TnNV/b81GOwQYq2hDPxotdbSi2V6vJOfjGdM6wqt3aEIHVraXoIVJ7u7nySz+QhGBocBSqQyiG941MS1xL9wQWkFm1Ml6w0mmDqE
# DATA V9r9ivchenB+1vhoPD3tTft5v/F4Ogan2cQup3yr/oJ3dgYuaO5s6sIlJogTSF24HVrK8CUOKIju9vzJY2eAYFB1BkYUdmhXM3ii
# DATA bwAcQ+GEoyEstZgX8DOeYFC1CI6+ye54N27IeXRys9rFcPcCl91P1+eqh9PBjxiLApTNH+bqYj1FmmY/t5e+3gwgXn1/cTRilSJm
# DATA 8kc1/0Czyzp8jHQRpoXWRNy18G3W5LJZfBz3IX54NGvscYINd6JeNE5PTyH256RhWqUMN7bFcGYdtw3FQ3JFoWFbTSEuuXZbYCTB
# DATA Sf14Y48t62vZEp7eaqOEO2xH7B6YH7Dg4taBCWzDfwzZbhvy7YAOhfYwvD6LfU3XdGQI2j56Z5GBVKMDMJiLY568fUsbJ4WNssxE
# DATA CdlAuKIseT/xv11kOfSJF4hwujeKtIzVpXb6LC9xVGS2LOysuicxN/hLGQyNHyRJEFFLX5XF2D1OskZvf3k1A427c+u79eTt1Vvw
# DATA n9vwnzsXhGHLG/a95Fa8aWnWUzREf5CVrn6ADbFoYXAzJ0e9wTDvt5BjJNoB3A4ik8GbkYWoRe2V9WSPNm/Melkxeb/3WVGfjHLU
# DATA JfPE3AMTMjjPnKiih8nj7d092BXoMetHtULn1O3uZEJhctYwJxQo+Kae1BCv4kht9Fnm+JUU8yEc4v6sqW8siH7pVV2HAvDsR6r1
# DATA 5nx2GFOLlVY2KMZAWHszqqzJaBq19AfAet9aXW2trnpBM1RXc/YjsErFQw9Nc1xW10rftKMd5vPFX/QKXaLml27aPme2v9xV1ekf
# DATA CBvz6Hk+VXJoAT7wxZ/Me32Q6cazHiqP2wDI0xuMyAZlXOPh5ueweAImwGsneVNocVQAuvBdZqpmdT4cYrqi2jTdX2/8oNf40Wrj
# DATA u91G5/x2/fbdC/WNFzdfKp+SyNsf58SsjwYzlN77NvNTQvPgbcxprj7EgLkVHXwzL7onvQkKKHQnAgFl/f7e5vc30ACibl7q7gQO
# DATA ZOmDzd31Dx9uPEA5bHCi7pP4+OHmo809epq/mIBdEZ5ufPZ4c4eejkfdY8qRa6swWWvt3LErk0mnZnu3cEZGX4zGpyOtF0h0TWTu
# DATA gp7WoR3wkAcdsG0SuHEXCxDS4WpW90rAZ93ZtHd0NDjUZeSyribvtakJ+OO7q6vvrH33u7fevvPOndXvfndN31qwFPYgUmjR6DZH
# DATA 6LmdcC/U3p3DDbYwiwg+8s/OUDaLjKwLu3fW1cVoEOloTM/TrDmfTJQsbFH4dH3mhrK13d3Z2FXUV63lg/XP4Z9PNza+B/8+2t7a
# DATA +wT++HxjfUdeVsoWqlCtjacQZ4DNJ7Zb5D/Wm8KhQxiHTtAj4ALYkDTjm9Hbft4z9RjwBfgsOcgPxwAAYgrKY8CpdWjH7cNM7ust
# DATA 2enI3WofY4fM7rbGDr/x7a3uJ9sPH0D9Z0Wiz8A9tEc+p+MKfK3PGnJzgwO0+/zU0hFLoMi7wtAo/BxXW6L3/CCfjhUD7Y2KBEK9
# DATA 8cAyfI8kFc1k48Vxb15g8MfhISWMOFG/E2og4QPedC64sJnfb/uNmgOnZnMtSM1A84x7ylIYTT4u4sGBuDCmUEXsATXboHPmInPz
# DATA Frkm94jne+gv2Y6eW5p0qNTum3sWrCo5ms/muFQjsBYWCTpgW72SvF7Htqq1BkK3K/bQkwI81iiNpxJokh+pxb2n5OWZutZTF096
# DATA Z4lqdUS8oDdEnJWkmIDAr2lH7xm6Ja84rPjcsq0We83rLd7iNTC0fR0usFbOoPNAr1LKRGhpED/Wlp1bitg11m41bq/t3brdevu7
# DATA 6v9+EMDWpNzTh7CaH0Los2qPSbjzblcTjpaZWPCeQRa2CfRx1BvuAl9H+DEQVzE3PDj41ZDfZ1kArJcKkyD44puRKFLIWLhpjHOR
# DATA 9rnf7c3SQEzb12/XCbbdnzvxrcjuPECYItsCP0tl/si5IKZtCLOocaksaag1fT6EqGactfEPyXehOO71x6cQ9VyIYdhqLkO+J6DZ
# DATA ORwPW+IssMiFWlcGASPts3Cz0N8pqQvTTdZ13DzEEtdsr8n/An8+UQsHeqeaGIrW9NkBPtZPsKQcqle8KGxRFylF902zPp7PINOX
# DATA e1/QCm8uva9rIf9PGqUjJkPtkWjhao226ZtVQ3rpcWy2Zjtrbgu6p+5poGtI5uYMgD6+i7KNuu1TCfh1+9YyfX6s+2r0sY6oKsVU
# DATA DkpTf6KoOs05ObdLOvko0RDhFAWmgmCp4j3bGifhFpaaXZlRUkj9DkRTuVbbyrLCIa6r3mvikTURIVeoUzXypvpzv7HW8fdJ5bVh
# DATA 7W797h24N6jmsmUWRmIHkBpX6/t6SXEMZiLYEaQz5kR0odc0T2C4PClWgfsOA57nB+H1rW44m/G1xPytfBMD28yon/d5NN9J7pul
# DATA SZRQpDbLDFWU2oMxyZ+rMZwe51T/CWpukAP3AHcOnLVAguELOd4fiRIN8mEfpUznymYPTkhWXMqB1FSP1vLLeoyBlXGujiGKjHpP
# DATA vXJIEr/R80JWBL3NwP8WpBr9FiH4/fs2Tj5eWg2efJR9r2PuuWuSQ5l6ZZHAbGfrVpMzeDZCdnReqJmlneCqNgonO31B/jCIEmgO
# DATA T5SJIyDwhdxQwPFsD6MfdZBo6W7ZgDRNfrrQaK03GThXb00m1XOt1a2h9gmCZSHyBs3MNw/OGnrvYJyOQxNAJDMBhL2jHAxj1kwg
# DATA wYus6VMGZxgrqZOt1MK80FDUsqg92CUeQ+Mw8VmAy6SOlo69KlDPjPIi2HfQsrPfocwudZxLy6PHR0dFLtTkq/Vkjbwg3Eo1pt/C
# DATA ufqAamxrzSH9RJCwP0Thzryh6l3GhjJuHMgKXxFQ736Kv9y83c4L3Nz4RRgcAwWtCgeRpiCzzHJUFaefnQ808rG6zKEhGlfoHmkD
# DATA 9cNegoChibp3D8b91IstBXdzRjze5950wjDrUOWUEUyjbyYq7/eDORlLchbFqGkMby0QOhH6YDKJe0G9+Qi8XGuxfmT3aC703QV+
# DATA OCsKMgWWQFgAXBK3zwdKKP7CZ4XOhEA3RTXvx2opU6dod0o9bFojy/lFvdeC7sUr3cAq+A4KSu8cjFOs08DwDgfVn/2bGtSyhuQ4
# DATA 58G19GnljduiPlw4FAOLaKBExoq0umQM2CT/0vlsMp+VZTgvsyeTN4zpMmoDYA0OwJas6jkYgzcN1MaDtGXbkcYVXRsPn2vDnynL
# DATA GDGETF4wxCU6/2swunriA8gMjsT3clDoAj06q4m3ihdA/dkyKlU1LnWDT8BOcAYXGWcCdDRl0Tw8Vh2qCSIrusbbqQ2+EjR+etI1
# DATA 3g5S8hXFHI4E9nfhbkPY1vef7O511x9vdve2v7exBcR1BxDjD2FdwCJB5uHEpOjWKuK2U9Wj9Z0ffLi+1X2yu7EDyXpRg8c6015f
# DATA CU+qBuPSIxIJGzE+Xt3j9d3dT7d3Hsjq9CfQJzE5xqmAfxqWARKa4RnYl5tY1BwLVk/oP+WdrmVau2CrPPJXkAkAD6FLFRFfwKt/
# DATA gQHlVgEWZVwDFiUa9AnA01j2vJ8OPElDXkZgG1r5p93Wruf0RRcrtIIP1Z8tVgPT51Te3qjwvEA9YkSp3QYwVldM0PdusYmxf8h6
# DATA McOoRWGrk6WyYGFh34qsmk1hGxVRvZPeGRhq61K161pfIpPDD62+U7th6zuZulvAtcy3+lLYkLu6JOOJB3XdJyH7h3ghpjIpf2ko
# DATA RX1p0YVMldnSvFdQApxKgvIjS39/cHSUI3Qf3QjuYaNjNWfAS5TE63Fj9NdnZnueclfwWPDcp3ry1UP9p4yzakWHe5EFwajuMNyY
# DATA VO07Xk/AgaPUjRyrw01lu+wdcF+ggHCIvIdZ25JFTuduD7XuUdtQmETTtKYXpQxagrVbtkwnIqXew6ThH+oJbtRHmCPT37kXWqkH
# DATA dqUjFhRaybkVMi5AOuz1z9RDdYPFYOP5/nW9INcpp9pcw41Aca3bpYw4h0o8oU8XfAaKOsW2ZwU3T93PLlLZRVTeoFcgkw3KwKOq
# DATA aBnDv5+dF44L1rWIhj2e5qoHz45nxm4uOaK6r5Pw3Ex20PKR2GVw44v607OuEnr84I70gVo99dxEiJJhnshgeHRczAcT+3OmCCuM
# DATA mZw60/vStRiN+bNjdUigax/gTk/UB8Dm0L5wBgprv1v3YYMOy8cLwYWiMyx9gGKetcOgwu6gUpQXXD+gacRfNgMVQqbwusuLGhID
# DATA sIFSKjMmE5172owdIYvldN2il1bTWutSG0EmjV7qSt2tPAmqRHigw2opclAN0zJ3b8Zb+06ybn2TwL6i5N/hWLFb1jElBqSHPNDR
# DATA kRgAbEaHA0CeR2j+5EAJqP3hGd0Bm9GGnFj915/i+DTra6/mXvy6inmVH+X7PF7SZkMc/AD29zSH8zcx53w2tvMRBXqArW6sIGlH
# DATA 84RwTJTKdvmu66rtmamsPOYyt5h169u+YkOKrZhhI9nR/NqBTIvtvRImqQfAZ7wTZZcsC0fYo+DeEQbHylBmcdRUKTfc/WT91tt3
# DATA d5882kW/Fsqmx2EQzeK4p17WJh5a8XH+oj94BscT1TwJMo8JpWJVv5+OUjIHoQSM+nhxc3s2HB/U0htM+rPM5aFEkfvMxXiarvMW
# DATA ut4BVic5oyxknlMx7dbmlKGHUMByHX8tFjK63hR11mT+upeI6Ua9UoFNz9VjsL6z6MV8Skl+dEzHfTxUaRSW4EqIBGGQNcpD4FCb
# DATA +rAA9yLFBdmJflPSinuVWqol0hws2wBeXRpwddFAB+g5x6Hn7TV1Q481glJaCBUgfb+07tBWJl6XdUeJJw0C+YtFnMd6coZmgvLo
# DATA 9uADfRNq8E2o6msdbx4NNYedtoZacvcOCI/eXl0V8oMOG7eT3UrW/t+f/C9vgx8g3TeNTTFypzPZkThCd2Gk7KIA1kveRUSUK7oP
# DATA /9Hu9tYDhFQvvaoQwbnajcM8NUQG87iQVInyJehtyEuvKcxcggBg80oaBrReVUWbw6FUs1l5UO7afw+xq342nm8//vOdW3fWvPjP
# DATA tbW1O7f/Lf7z9xv/uX06SsYjJUzPEN2rnyfP5r1pP0F7xb3kizyfYJQTHDDFQxDsAf1SzqwP1HN1IKF4NBIUb3icyU6EcPITAoww
# DATA cZnqKI7G+sdgwnkuXz8y9HiYv7A/5rPB0Pya9Uysp036ZOJI85MJkIqVlT1wMUx0ZlHQExMOIs5WurKzvb2nNfUEAGzKNRBS0aCm
# DATA ZCsPNj5af/Jwr7v96dbGTpe/TG+OJzP7UbryZGvTq7FAotTnf8saaGpItGzl/vbW3s72w+7jnW1AlXRrmx+d3pRJJZt9v0ZYoukY
# DATA ery7ubdx1VoKEtjvP9zc2Nq7cleGAwoJfLT+WRcq6H74+d7GLjhF2kAZ8xKeKxEap7C7t/EZzm+a7j8ZDWadlQdCmrNKf9z6rM3C
# DATA NV1BMNz2KJ+djqdfgHzQZI+gPmS5mOp5XqFcUu0TJcsM0IDN5Vb2OaVnZwV4ZltdGCEb5crGi/xwF9wO2+ZM8nlMqjbOTeyVot0a
# DATA nniFXCqxm8Cp2krmWdnfJGznzsqnPeB1H55FOqbmQi/pxkebn8Hs7NuZ2IKZwFjHzlPIDz2EhDP6kWKmB7CiT0dSKCbsiT5NoikB
# DATA J6hop3rp1x8/hpa8hu7jyhap3SDcpaN0/9x+eeH2hfZDsnf/cbwjHI/LxchsYTtkjXw3woxwGFXmwOeSc0QskxzKHhyCBtSMqzjs
# DATA TcCHtUsyNz2sSDlMreN/ZUI6fUvhHehEtxhXU0Mjm4NJ1ymJWfUGJqPfihtSAjfrwYthjoBCqwmmAcAXg6KLG+awV8zcx3NM24s3
# DATA KP+2JsEr1xMudsghv5uPoR41f6N8Jl2NUsf8CkIhtZWZPJ1qacGYqSoxAfSE+qoHSu9IT9c7GQzRFXgwuYtRjGkrJbO/RXEdTFLZ
# DATA 5pE6CGSXH0DfzpHGXyTn5ysJppln2RJ+4yUIpEZQUx2Px1ruVCLleAo+VI21VXUPASvuGe63yeye+mpweDKhT3N1HWro6K8fztXj
# DATA ibrxcJHnd6sLXVzoHsFv6tBgcIR3/+vD8XVuUT09p3m4SArYF8k5jv7Cvu9PxxNZ3xHFDpeMUb+tHqWqTf0fEBW9cJQmGKe2Np0P
# DATA c22MEwYlOETp6GhGsS8UfowfEAhfDg9wPfTpdLexrqlJS4mBf5hYoqzaInUrEh/6u3mHgB60Xq43Iu9VTFqdqLqpOg0K1BsVdFGE
# DATA eJGjtJ+jJ0S4rZ4S9nSs43gEaYemoNzBKTO3Oz2cxiH+9wj/mzKhEu1n4RcVZTnD2KG6LJ4ORv3xaQ1CYPlv4y24jvSob0atekne
# DATA yIfDMTjwo7egGtX9fKpEQyQYIEdCPHnC5DI5nKrrdM7JymleXnv5sWh0CSkn62vsgavtA0FV1LRtjZPxKfjtkSw9ALM0smXQ6Co+
# DATA QXZnzdkLRfwGgEkHUGVNS6iVhNGbopfqHz8tbtjzr348PQe9DE6CusAqfgF6neYjJVVuPtzc2ihNvhmbmgIn25v0FHcG40cunDNW
# DATA e4gdFHOaFJE0TybqMo9HNqHMNTxRaGMBW7rGiCBagnbUWUEHI9HZspoS+LVs09dcBDRIopGQL56g+Gawig4SFYTXXZbw7iVHw96z
# DATA QrPme4rgPRWB8FSvWuAc7hxzn5sQn5gdTpI+Xin+vW2MKKisKwsPMREUDAaks7dgsVLYGum7GJ95kcaPT3ShZKNqlq7WIs8R/Ln2
# DATA 9gn1QRMbCcvLIgo7IwG0nXG1QofuKu8qKW3s5EdzCi9PuLwOjejX8fY2nvbQh0rf5JonX8DtaQLK8TY2Rd5SGJWqRKJ22sS92IjB
# DATA E3uoe0d9i7YHdXtoe9AajZlEN/PWuD2ZDtJMOCVMIK8tY6GJEVZmeOacwHFBvvCcw9B855lyVDHOU2pL6FyciO1Iadm7gDBRQ5SR
# DATA 7qI80ShXo8j+7mr93H5zkQapnHVuhqmo2pED5b3kLa75LXU7VgfoqUnhjh3l7IOyi9z39hUuqPXkRtUQgecouiB7rT07BqOZE5Zq
# DATA i8Cvu2+/ffvtqh2sPSnoeiUcJ1XPwa8LtRXN0+OB4gSpeuZGQasHpYmWaTICnz79nPZ98JqDP7wi6PYX+RoIcS1T/3TnagzXEKVK
# DATA XTFz9WtBeYy6/MNkdbx661bV/DwZgbt38uSjTxOxjrpeGV5CDekUnkLVnc96DLaiC1E3fP4FT5u73c3dnY2Pa/or3VccjXxYMmD/
# DATA u3CMrzFODgKzA0EbIVw9KY2pPwnka+IMGvpl7BFrt7xMp2V11HT4mWv5dqNp1DeFuvvmNXGIUZ5Nax+0FGnIPthfbXy3c75Wf/uC
# DATA D3Sdh5RVUnmYFO4W5heYj074ok/24iJGrJn00FH0olOJE1GN9cvQPS/RBPBMdQQJZhy43XyiM4LFFCpp6deQLWKJr9Bmb5ciDixk
# DATA qxWpva0YsWxbHDqJe4E5xjJA+k4Hw85VntRvYASlo4h7KXg7gzfnG1pzmUyAlasmhy7c0+vE767Ix4y6Fu4CJ+PnucPArspNGBK3
# DATA ZUlEhRJGCwLsf4AhtPAoC62j4CBA7+DXLe1sjkx2EuOt+NXEsFTr7EC1LMNiUT3J00Sfhezjvx9uaQYa5yBmPdUFrKvXtIoP/LfG
# DATA UP13yNTeB552CVYbn6RFrFZY0RXjQ/AdJ6r0qa9Ov0/NPPW02PzUUWE/xqVgS0QNGGavcbTe+KjZutl5K9NK7JrlpIq31u2v7IPM
# DATA Z63+qmAvF85RODmVrNffSZo6YGP7ax0P1wjoEwkW9qNrbaYtcMEnCnLSmxBmE1Vzq6Oje+vgxYRfeKd/+dEc5MMxuM/Pxqoj49kx
# DATA ut+jlka6/CuaG7NaMK21EIfq3m8CASLk12EcN2r7EcbWETOjEzBKZgfmztRG+aezMfLC0VlqWJH6byZQF9FMJA/uQuaLw2BexKNw
# DATA 0xYv4O4ep+XwTB189I0xXjNuZxxmZ8WFQxpfIJ0skq7C6kumaqH04cZyo0lPXufNuUDTe3BKWiuX7pE3x2BhUzN3cVmixEYFY0+D
# DATA +3mdnRjhwKrbPUsyWSbu7tnKJRfSbsalEjjp7e6JW5FZZglsmPdG80l3ghlnCVFSO0y66g31zuRxlzmyKIiStFW9g2I8nKvpJWCC
# DATA ZpONT6RgmhUVTPtIMyTuEX7VgmmeHV8IpA+TchyhPW5MwRe6yClvF0sMRUZaok5FABFiybVtbc2hx7x5niE359Z49hF4fERcugPY
# DATA DgYkQn7/cOt7NWjH8PoFBDqYAhay1CyYfl5IeA6UsUyApJ0ZPB2gpJvaxZQ9NL1iYQNMn8GJdbpuxA0dq1QLW8PoBtklCndwKjFz
# DATA 8/29z7Is3qxfhSNDPdjccec0XgnFYXsV1QJpzKkJpks/QCoFI1uTT1m4ct0vsuzS64qcVy5ObIX5uMLUemcVwVXprFKYu9ch58AG
# DATA BzzCB+LpWrABTsayvfXwcz8di/299SEkT3HoU8W58YFNq7K4TA9iimU+vPANnlrkLPCf0biWVcvfpSsujkIS3fnL7o4IdtlyO8Ij
# DATA dgId2UjeNQoFd3B0ObQcimZLN39f7kQDj+v1gBcKrxZ99GlVt+XZUeNdC3jJm+vweDDsT3nT8P6r5CyWJUsOEopj3AWOENXNWBw/
# DATA vXcKPD5Tah99bhX/dpB7gHdgEnTgG8FbCULMjWQARGecqcrCOJxZ3VMTqS4GZ86yFpF1NYPRHBV71nSzLgaTiF/IWaSv+Kp9NAYZ
# DATA WV/MC2bekTanuQnrxN/OYusSvnigBBkfWRa1FAziVGIFIKyRyxgADPe3JgAnj4PbLbSA1mIbDhwK4xuOz5RDTNH98Cbh7eQ6fGXt
# DATA 7u1371h4APgsEPd9Wgadm/QG0wLzWhcxeF2BKc8gPXWNyTLCILpwWzJcD1WxxE4UGBxkUqZ09Rif6mtfCWQJIH4cAKwAYslgWuZu
# DATA RmLy+xofQM6HLg69C14zbfzTOeISroeysCNkzzK7QozCd5hSj3hToLMBif41+HvahdRbdr+icd48r2qWBP2hGobaieypVSSNBn5N
# DATA mS8ZuuGU0gGAKc/ZfnioRSeaVjIOdqXFscicSfY2+YoQLx0ThEjBji3uYP9QiQQ/g82aOu5fWkWBtegknJ3MoBrNeofHXcahFCNC
# DATA 9Sys+VXmd4eq49orZzjcO9wuevZlcRNMuk9oZp19i2q2Wr976yL1u1297XjY+htv0d/AgpNy5RDjZKnam+RVkKo/uFXaEygSQXQW
# DATA FMZIO9W1ZnGchtKc0dk5JI5qcKgai2pPRgMTrxIEGeul4g7oAKF+S+rACCy/NAa6TFciSkESd9CZU1HSb+GzGvjeK1ZVyEgt3QnS
# DATA SS3fQd2hGvB5rB6PyW2E/YGf+61biOe0n3qxAge94vjpiB2FkkY+fzpCtCCHlsJGpGpARYeYqiCfAGRpfpikZrOaMjAuKgGagSyS
# DATA yZLGEp1YCBKGW03b1Lf/dktj/TkbApFK0CIBEQCsPOTPbdXqFdEyKgT/1YVAkVEMXrBj72Q+OpzNKWz48Lg3LdrpvT/88Xvv17LU
# DATA qw1MLLO8mIAfJLaqqoc6vFLQSo7g0+ii7txUwT+rhsUYNgmHwnYS/9RzNzpvpZxOJno5LPkffuAs23cYX/HfoRaDMGbg9//o/F62
# DATA fujweAoyVw/yRMGA3oM0F6jU0M9MxRk+ZzBFflb4N83SbeJtFT7olsRdbqfpY6RkFwk7XDMUS10ghgWQLPTFVQ/g2BySN6SHQ2bz
# DATA 4er3nP1W/dl4u7m21lz1ntxq6kDACwmlxTMCQjppJejB/moHqtddFi/WOgxvrehFGiVCp1MQi6eI3+hHJaA73WaKXKemifD86LSr
# DATA AxIQT8SkxTbTQ08tkA93pgVD4PYyJDm6cUYg08N7L5El1c3v1iWpBE2kjuNM9BHal9W2/DZMd/lzDV2rpxXO36FJF+xP6TL9AhmR
# DATA Ehhh1GkDfnOguZ5d+LcBKgFgczSPigzNSouiNy6W1YCOGmxbLaiZB+4tj3DUz18k7WCOaTscD9CNEYq8Jxel5eII4nRiMdx6NDLS
# DATA fcGnb4HR1llTsSlNEdyc+Om+U6OP0Ufl29zFuBXBDFxf85was3iFa2bJy6UGWG3i0NXe4h5P9sALSepzYOx0M3G2a1gu8VGAi0Ee
# DATA hbp2M9iMAQAc8DSWYrbRD3nqdov6oZ5jCJ3JWK0PIqyS3u+4MIHWAw+4vstI0bg3GZB3XOubuyXMFMP4Qt13bOWxW4AhO07pqFkn
# DATA KBVeIHx4VrVgH88pNMJIXaZxgCVFzizQ6E3FYfRfHAAWkPwJMfhZtCFA1uUbkblF+DGEGuKHF8VcnfAY+vMSvd5fuSu9EcAdqav4
# DATA gAD1UKuhO5Sykekx+mDo3CQyt7R2JKGrmVM8gHSWNyTyn0GkUc1P2Mvkfetk4qh2JhnFX3j+JPpr4cMCq2crXGRyFllGYJ4TZwyO
# DATA DlMuj4OMVqOmKEeTLqSh1E0vUbcfKQgq3UBBv2AL65WyaHjk4RAdRNkYYkmKsFkSopkk0VbipQC8NMVW5RGCdu/ZDo0JFihdidZZ
# DATA i1WaVh5/5B4lEqy73U0fGbGCz7I4RNhNOvGXpDu/t3kr3QJyiU3yNuQTpKEoDpVgojVSK2Ev41PnUiaMOL8HRm0mG+BZMhp728vT
# DATA w5LZutBcR3hi65jIk/FzwHswKnICmREPwNHT1w7I2OY6eA9pDcGEQNvariZYMBvsAfQVGG+WORoqF2Ha9tWosgazEh8Dk6x2jAZu
# DATA 6H2NFwu5YagIwyZqB+om4vdOZ+NUN+y6Q3LM6JBiALomzkw74gqri9aTfISZqzI2KOAPUs66PQ5oDq2LFsm8Ga8tcufMskqBD5fY
# DATA ZHVhL3p28RHb2oxYCzbw3U2dv7E/EDiUaahwDJeJQ4u9zeRGuYvtZCTMAeOHxZ1LHL7HmUow0fbe4YROBcK2Bx61hvrrbrUTN556
# DATA OReNGOiXt3j+CO3y2WDtLFsKDMxbOooEj62dprJYvnLNtGMC+Hn5S+OCIUTWhr+7zOI4BCtcGt8Zztc0uyh6tEG7tv+1tMSPsMRj
# DATA J12okDlKL+HVs7C2cEux2x7vrLj3T7hn9YDbwSQssyH9da0FLnPsExXzmCtz7LviFvZcDCN7mGb75uKtbExQNF6NKVf4bHHYG5Wy
# DATA RM0z64IVLsFPV3T4mp82TnCd4KbADQVNOgZKYy2Hew8bJafjyQDZHMB1NEH/iBhWNfyp4e2afZnyCPw7FOMJauW6pKty3EF3mg97
# DATA Zw3Hu7YB3rVNgHRNyYeq6aIaSufZhDthfL0XuUaBD6n2hC33zGIoBx/Wgf+sDSY2ByfEt6bNFKUB9QMNqBOSBAaTwJUrpv4s8+Gy
# DATA teEVRPcDfM1Y63UHXT8m8CdqoqiESBDapAjcbNG04Cqo0bIN+oiX5XwwuWhCIOpKmGbZIelYvJ7cWf3uXTlkI7gdpQaC5enIwK48
# DATA HhcMvVKAskU1lDSOqqFX3H5JQhvCTvgTpqjaXQ9+Qjs3AomfVoQO1z5oYfTwjxmHIQvgHWzIlVr1iyRkAKp6G3p8585tjjlO2PCQ
# DATA XJ8eNg57qgo1XK+2hip+3aHcYNhWtPl5bzro4WrUFsY9q23CXeV5uUjc/lTxrKP0cMZUB5PysJ8EpeusHIlaqbD7mNO0a/cSnCJ9
# DATA nebtrl/6N3GHfEA0W8owDUCbsvO1OhpYdepsv0k7YZHNcYcUphOUviuPk9PDdttbDifJkWzWPYT+JDhGqUHU0w7Pl+TO2BGnojDy
# DATA uWgCzoFiivtUCR6hUHKt6GmEwYLz2ElvCnwUPPqJfiC3R75g9lgLdpavpSqO1SQfEorDQW4gdtNLXC+OlLgATRJvrDK4Un/UNtTB
# DATA vKNBQL6Awfm+NlSOeCFCVwk3LpxV7gm8z0SuS/is5DrpiiiAgZX4wkmZQfs4H04cg7/jMmTtP7r3XL5M2VGj966lMYpM93T0DUDT
# DATA ATGAwsEuu14N7qY6g9YNGly0gkvAvzm1ZbGDw0tVMs1L3oOps0uscbRN4Q3mSKOlQt7Kyr/3EP2kkDocHxocB0bWOzoczYbkAKFe
# DATA dtllV7cPz9LQtc0UNdlfQuddU4Y9eO/vbKzvaYfdnQef7ixy5gUryl1tRXGDRjznW9v+79vz1nWDvqwLLkwZYDbrmZP+mrhOzSNc
# DATA QemfTM9hvrobn9niZ+BoF4eoANQLsFM60xbX8XUpfEWHqhSup5V+GrVkXyHOtRzsh6Ox9MERYehFC1saQECcITLeFaWupaJYjysj
# DATA nG/Ah1LuUlcNEz5EU6YoPgWr1WLmtzZlobN3uvbqVbzVtK90lZvalc16KxXmD6lnE8pXY11cCV7519fLuBJeQiPPVtWtsXTMDLXw
# DATA oZhxz4a2fDFQxDb0RnUgkrr16ss73Pr9Nc7CSSs7T76v272ENTn7wdDGodXBDAF2KvWtk0V9HfDjuk3Asbz92N+sfd/JQkLs+54f
# DATA 1boR6z4f40+LNk/1BqrYI1UTWbkXXnMSyyeyfDIjvShj/f6uLJlvN/y0sOFNIaVeGovtauSZe4LqpbIo2FEtJZTdw9kQKfOg0OB0
# DATA DSXQoXJxMf6uEM4EIGKaXuWgSr0XOI83Qbf5RX5W1CSHjHGM0iDcyDB7qvlRQ92rIJGN27gNKAMftkW6urrXoWj+GZufYnqCarSV
# DATA SFoZBpkvyekhsyU1ET1a3+hr+Ku5sbW9sbVXT8yvvY1Hj/c+Nw82Ptvc3atK1FJOKukAeIZZWkBF7imi3PjWEHSdgaLXiYpcCsqg
# DATA jIADqKOwJQuvG9QQ0tETA7Annx8EQFYCzbYCvOP3AHGlmgSJP0DVwHuIA0BUaYug4gG4BorV3ispXS/AHCIZmVbVT1yJtVKyTZtP
# DATA 00u1aTy2nw/G86IbCSCJXrckzgSqd+OlzOSgapEja5ztgdAVsvEyk5UwfvGXjmXZebUikJUsqFvABt3X7QSN07HeeFZqd8q0g1fs
# DATA Q+vpBRl0RHgCnoTlPkq0XxZ944waVHGBNOs5otGZbrtIxc4QXhPpFMg42mACXUA9iQZuAR3uBHYSrMZFgSjHWFziNAiklDEG8p1T
# DATA xDrW6iOSyehGCzYW9k97rlK2FWsEDfCHfBwHZ3/6WhG/tjjsklOFj5cQmXvcGN0uOkl03RMbyJDnbO5tGTOk9RtpJRJozD2aLbdX
# DATA 6rXdvS2xbS/igGcoYDnH0J0aNkU7568T0Qf7h7EtTwyhy4XnzPNZyKJNe4U6wZkNi5SsjHMEkL725ycTtmxm/nqS2tUoWK8iD4Ul
# DATA yR3mdcRCwsmWQQsRkItAjPJ2uBChAv2Lq5owlg5E4G1i9GUMio0PWGVywaUlzmpruoAokV30byVy0vSGYRRkuWFLAbZ9E4Qa/j7S
# DATA zfIBVl4IFi14hK4vu+NKPpU4ck4OM0xXdqVEZvjeS4pFcQ5OJi8UTWnQuO94/EriRRgXrZNKmVr1G0T7ULcFLucNdkSn74BrpnUR
# DATA 7mB+oKIQY84GM9GIwbjrVHS7wY1WFkFC2ZiQ816Y4Gx14ccNTVbjicJsVSh8V9Wmbut+RyClWbzwYIRmjuCDqgYClV3ZtDmxnjrJ
# DATA GZWNZTrDnGQ6uKZtFjRU1KB0RPmmUUQqi5Z0kN9AgG+Vp+VKd1hk89JJRPold6JM30o3IRk7jV8Kgc8VmQLQJY72sWJfOCS/L94x
# DATA kEAkTrix1xOTrpsieJdoDAPNnAPJ59SN4QnXEAuRX6jbByd6gL6rVJUuUqItVqS9EWVaRJWlt3fTuTCU3BPCeI3sNb0C3bljCDuM
# DATA 3jsqjWVASQtbQja2aiq0doD4ltHt8M+YWq56x3qU18IgVV5L46DUvukPEkwcDV5AgJLqcYMWVSAXPR8P+gWap26iyXqqOH+hyO10
# DATA XNiUCtOiWapM+BYu+LrZS6sfrtw3mA9h8HRspssaPR0jpwdDBBWVAdtLcyCjyMUNgZGdRMJD3Kd2n3BAQD41iCC12AZmBqj1U0e6
# DATA uLUdQXC6vS2aQ4dKNcuEgvNgwHeDc+Qq08xnFhPahWdecIDiRPJSWiGfhJpM64KeVaJjGOWGz/CEhgODpRxKxYrVSkLXWob2avfY
# DATA K+ejk5VVG3zFLEFBCYdeDj/tKQlcr+16PCitAgQyWt561r7enTa65VBq9jaaSJkQ7Hx3h6OyLrLNgxldlgW8uc1emcqejri/Wm9k
# DATA sIvhJ8vmujReKNqRcs1otoSFooT80E3tTdMdT3tBQr4X4FCxTVE+Lbv4eXtHZqkKmIqpYokMyJz0+F9f/lf0ZoNt+Q3l/l2Y/3dt
# DATA 9dbd1be9/L+rt96582/5f7+N//lJefXvYna5/LyHoHAootl6IWm6+t78nJ0ML5m3t548nk/zx4C3U5LGNz9U0kQRTd17Zh5D0nRF
# DATA Cu6v760/3P64+3h97xMtaViVvTVdp+ZsdJXk0RuOn5GvJbjU6Tp0stlbnGlWJpx9tL61+dHG7p7NSAsOvfgKTM0P1+npXXqEsY86
# DATA R+3dO2E+W0jJImpH8/Tm1sfmG/XefaE/vHsn0jlT6sHGY5yGd1d291SPulvrj9DhtWlSIBHBX/mj7Sc7W+sPIwUaIn8gF0apP1IV
# DATA uW/ubNzf2Hy8ZwrYmg56h1/MJ1zJ9sMH3d29Jx+CmTB971p/jJsMN9D778F/k2Fv9Kx9PR9df/89APxHzKAin7WvIySneorBcO9z
# DATA rMd7N+nnexP9BG4H1hP4vZuT99+7idVDJMfmg42tvc2PNjd2KEzocHwyGQBHQyg1jaOGMGp33rl4+gO1NT7Z+CxS9ggx+O/eoTJ7
# DATA 29/b2CotdfsWldr4bG9ja3dze2sXLUVN6BVG9hwWBf77Q/qneP4M/529mPFjlAvT5gsuf5ofqKM6OFLMPr1Qu/9w2FNX5F012XSj
# DATA tJdLoysudChZN4Rt9CEbF8I1VkM1svbO9CZ98OTxw837sBH/aHd7q/u9jc8du0gcmNEFZeS+w0wQAmwrah0UChXCazw4mwXuMgyM
# DATA GYV79cLclsB/7AoASBYaaxJpjuV5GPmDXDzdyQ/nGBZC6xTxeAnmcXPr++sPNx/gLKqrHVJW/EZPD5I4D73Uw8yw2YIzJ9cKQF0w
# DATA xqn6tfYu6jPSp08xPAxfVHTsydbu+kcb3fXd3Y09JMFp5mCpS0Iv0+PBrSIOqQ53VsK4vabRVTXAhwFZB5SPt31gMghvjwElrjd+
# DATA oLESzZ/dJh70776NeIm96SwKowYvYBLOKTSn2UwvKCJwOhPAds00+rHXjdoHLcVqfzyZjn7cm7/48Wg+/LGiF/trqls/Hk5m+Eem
# DATA Cj1tNm9kH3CvMNvnZnglOOJeuNDzmQlXLOZHR4MXavue5pCghi/0lghlV1jRCEZttz9GSfvS+85ZVt577ye33r69xBF4sP1ofXMr
# DATA lgjMEDOssTmFvNgTXB+1WnTYB/1RT/3UZ79XHA4G6jdPVBlk5GVOqO6ePKMSk5FzX9NwNVBNBb6n2hKSNd1du9BvcJcoVieNEuUh
# DATA djDZUNaSbp1ipZlmWXbZiY/SaNBlBjjYjlPaG0iwoDc53PtMTU21047H0yX2NYFS2G39//eECzAdz5SwNFNkE16ALXVG4i88Gxyo
# DATA qSxQEQH66Bd3VlcXsGycoN3PHz3c3Pqe60kbz4dQnbtgQWNyUda37ivxenvHbbQ2LsjhFK75iNFJponyJqNuhJWZHqoyOCwzW5/u
# DATA bKJnV8kQ7Ly1xbwJP9sCvXFefzaxM1vbe1314cZ91Y/PL90R9EC4eiqJpXuo6nvycH0Hrzul2SC6ZJghioKhF9h2LGmLpD1WMxsc
# DATA bnO0OVr1hjzinSzIdG3Pclzb2T3pfZHbHBw2ZQhC9L39ttNt+2f5sUKKZlsNyBo2imMVTdkBx+bQ7SGNGzpROqVoJurSpNh0A/Tb
# DATA 8y6clvoL4cQKw5o77NAxSB1zu9p44jlrNHVVveke9dvUYqCgtgOJOJ+XZf7gRiLpP8zxCa1pFf2o1FmD1Y1yQcvgOndSKj26KqPr
# DATA 7K6QJ4A3gJ9LpfzgCPcjyoTe9mZHM5oxuCnaaSH2Erz+cHNrXZEgeBkzP3ZFDhZsLhPZUJTslvdOIojfJiiTSiyZE0WDbgviZR+5
# DATA EZf2+aJsJz5dQ/3Ow81Hm3thfhPubVmGk97RLJ8uHF0sDwq60ds+D0bjujcE+fsEgmu6IwIFr2Gr5ivziz4yP803FcIVjv/+J+tb
# DATA H288CFOrlEQNOySm5W1ik67dscBrYeCaEQZabkiqaxAWNsn4hq4+7ivV9IOIs9684X0kdkuDbJ8oxu6vtTzgW50txbYBF0Cs3NCd
# DATA WCRyJVWIUkFsKSa6VkY8a0XLFSWpsqQelxGmaIlt5y4dgBzQHGYy5CTxBtlfRb4p0W62OHaqhD5fzli5cHuENkZ5hN35Fm8i7JTO
# DATA WcA3o1yc1wS0bFonX4up9ya9MygD3Iog3oTK34k8DnT51Qm7lrnXE2XjOh9t7u5ubn0c3u6d7jLQWlv321c1WsSXp1PKuOCi70zz
# DATA owFAdqe6WdD6we+AxWFDEmaDvjV6Fi7gJmGgtKv4AiF2+CnwvwVcTmsCnDl5oP6VWRFU8WlviMmhoQ1EYedumdwNjN8EGC6E2N4r
# DATA ZuR6WuPv+Vym+fPeMM0qkIBtNU2AsaxjVffH+JqwgTHYzSvWdJM6KW77BoYO/I3HwqPoQvf9tr0MuZNpDT4k1GH67A30ZdoDbxmo
# DATA 2Oi+pKI7rq7ePRvNei+iWmrFh9U0Xl5hHeljRDOGirHeacYIF84RXvZsSsGLhS4yGkDFJapJ0uxjjiY8FfmMhatrYKUpDo/zk572
# DATA Ti9I+Yu7CQrt6/cdP3zSfesdrKVmSotQ49OCzRX73IdOyUigqMDDdpT78A51+46t8opdihiMVP14t1bNuDBAYR+9yVZPeK4HfYyX
# DATA A4MeRRGYAAbEd4TQZ5z/gGuFbexDZR1X4WyNf1LJqstiMfPLakhj7Wl1rdcmGLG8fE38tElqaAM0rp/DZj/pvRiczE/KUqzIfCpe
# DATA KhWecK7JmO10haDHrJnpXFsFN6SaN6u3765mnSy7ArGREeOMHomzR8tUhdvOkAJmE8Dr23qfUoC73qjWgn6ZHuIHTkT7sI8YgbDd
# DATA wjwtTnwUISRFI6TIvuYCReoRqofNQyV/QVMQCznSjfL4xPC5MbtR0qcvVldRwa37wbuEf/rEO1uAAXT5CdJokOfnpN+/uHC6owV7
# DATA HKWweaEBO1tWpqequ4rw3N/4ZPvhg42dLsC5bny25/WEZg4iVmrevLpK4RSTelAvtHmLtiJM6p3VO/FXUepxnvYOxvOZscnjr5ui
# DATA gYvmAFM35egSwdt0KU3nzsb/8ERdLh8oSfXjjV0rPjqIPwXvTg8IAvzoALAbzaEoL5sQWifNkH2i7yMjz+yK21YrOcmaYOuEm3Qz
# DATA XWo0IG6rdXv4cBOMiKEh31DQDhGEUkORJ+vrDKjnioS1DFXTRI08CCv4Q3YhuZB3myBBT53njlWHoQcjMSO0Xwa+EDBhLX0ErLQu
# DATA jkgd3VY0iiZVU0/+ZD6esWNwZkhDcGhstH0u0Bwr6BKDLUsSq6lUZhJGwV4x1tTFZMP1wGeDoJ4r4s/zk6oKq7+/ghy3s7EFdEGK
# DATA cbG9Q8uHflxm3tVcqCWaaf01PQb5j+3TvMxSpvK2iQHG4Jo04XBlmoj56ntb259uEWXVkpXbebHfin1dfcdsPWM6PRsdSkWY0HW1
# DATA I7qu5XQU35r6O9BcoCIJhhRTOET121VKGxksTCJ7oLS5hDb70x05WCeCZuOz+w+/cTU3q34g8qZE2c3KXxo2Xkj8V0fDeXHsAlVV
# DATA bRfXAuHpln1VlFm7QAfNy0G0oO+4ffBur4kIBvb7yEeF4kZddLVoc4ILoGhdADXifItFrnZUTy150a6ldSDwrTTT2a6y4AbL/VAf
# DATA nAwOeWplZ0p2AZy+8bQ3PUvI+imdQ4X7I057A4B/wcO0Cf+5oxjJcf6CDS20Lqa2uj8jEVVwhRZv+aO8QOXIa6fZlehfmHQ7Hpgf
# DATA +5rJhKAYxfSw69ABdSiLWbeENFjK1pSvAhrAxJfaLDG2MuyAKWd2Ar+IGhKcCX9zpk0D01hp0hQd49mLq0DVSYN7pMnlzKGqNAqK
# DATA TgvyycPj8nzyxg4yzQ/VHVIg/M/GM9TPUWwpwMFyAkFuSN0KRXJAft9yb1RTiHufIMnlAs3JeFLLvA2vy7qxUg5Lcuw1S5AxZwWp
# DATA /tIDU8r/6LtvlANC4vpBzkynQGP9VPA2zLcufvmZhHhk4dC53lbUJxBeosBcWkoq3GhjYH7RiAs6KLJwid9PQg/zVqnHWVy429vZ
# DATA CE2j/pkCJH8cdnKTRoILFB8C2auoFFqs1JfD8amOCC5iKBwyHcFs8DzXbED/7s7GNUYzhRgytfdqWdkEVrsf4WK+jldWmQUoDrNi
# DATA B4YralKmpDaiuG5GnZV/r4+y/p4lLtwFYK6Of1kO8rKE/arEuCjgjr0AiAbRr1aly+MVN6Gljm+1na6Ulu4PnuUFUGqOimkWx71b
# DATA b9+tldf/TThWRAF2XsPZIva/SzhglKztG3TKuOYuD/pA6AeD0RiPoOMTIb9QP7PWQo/ZZVwcys+hTcvr9rzyM2K45uPFfTxghADp
# DATA XHKi7rsA1Hi3bmvKFjsI8/pgja2l8n2/zgTZo9OcT8CHrYYNL/7IzmyDdMZLfEcKLzNBa9/w4i/nylPS0W/dk+dNjj5gP4gfaDlP
# DATA OBzeA+pqRX/VZPxzVE1QKjZdwumBJWSPZJtLnFa3sXiUZbJ/Rl+DIDeuwsZ4sUtAU8e3PYZX4onrjulS+u6FMYiZq2hC7FXVK+4b
# DATA 6Q24u7F3pt+1K1pFvxiMSCvLWi1UzKJay9rs4LW624S2u6vZUe1jbLzDydkd+AgERfCbiwxx33Z8GWuh/0kQ9GO0jViQJ6KDs+Y+
# DATA ihiGqAArd+3cB0MwtjLng4jNrLQNXA1vvJ9sfBYOFMstFRhCEQN7VvVptdgsHw1GidPh0MgWM7BF7PVYXWXnscSljJqy50s4LQLD
# DATA ycGNdzIcnwGkWkwDad+qu4yJnnUkYMxvNMVg2MgGbjxf0+nHXEWS1IVSFYGP0waSHy+yJIxW8VyDc0jviPXhlqW/L2tdhKGmQcDL
# DATA 43yKUJHsS1IC8R1nOx8+2f089BlxbvVStpVASFVCdURHF5shqY0YzSJ5UzkW/aR4fjidBW/pMYZJK5nFdf2mVw/VzvjwISSjWVtG
# DATA QxcgazlXi2VSuKh5Eb+3PgwWqxqH/TKLdPU8MV3VFwROrw3zI4iCHDw7nrmMtjgrmkCJFa05cRJNKQY7f5Fm8Qz3hKs1OGAtMMEc
# DATA NO8/ePiQs2zMi7yLcAcC3+doPmIcErOluApCt1QbpDe7pbaVhYBUnTRflSXStB3SRZu96TPsEWjjuG+HXQSsNL/A+aM7EQ8WvJ6r
# DATA 9x23FUCKgcj7tlNJqB+Fucf7IfzR1bpe/ZbWBF7jX92IElW3WHMqQMGYVfrwgvJv1p1q3FL4Rhe7hSnqVksTqDNAel+MT60aLao1
# DATA 9GEBCO01+QJ2P981yQKQpplf24+3tvd2nzx+fFGxhnQw+PDUDtHdFTR/io+aJ9aEgskfyEESFCzFTB0OmClHe63f252omYsp76mF
# DATA xZuYZjjum7EB6pX1vc3tLdK17Iq82EsfssgZWXi4Sk/PwhMUHc363vajzftdbUxW/Lb7ZGv9++ubD8GdXPoEfSvHbdkjFxw7WnZS
# DATA zOCfwdGTGwaKid/dEsOROYpelfKYsVMwn7OwUre03Gv8yZqP5mpDWquOY7iqC4+RgZoqZdBoy0KhMnbMVkIWe7X9ROYtnjlpFPBO
# DATA I9uTrmm36Ka/Tl1tLvc+MSSDsFQQvk+Il67h07iwEKEQoAtRBEUyNdjKdC9vJim1VqTwtxFK4Trn0BvdXltUgr6U9BzEfr/ygg0L
# DATA urT1HuH3S4Zwf7h+/3tPHiNOa1VIOuVOCoT1uApgDJiRYKlT5A48z9D5SnwbWKKjqoFp71Rfs0vuCM7twOL0eG4jVTf/MOOCyFRt
# DATA U6yYNAzW+ekwV5KWs4F608NjsAu0yvQPXED1VSL9VGgk3oBOwXbQqBDqjFj3besSGMUoUCnwpd52FGsId1wZTkk1RIZ7reVD7Dhd
# DATA 7cuLeqiO0BOCU9YJMh3XotoBLr1YPcAFs2x5DQGd2FRKMnZn2VPgXJIpjMHfhrJwyeGIls4iCUrMhvVoAUQNyNON5K53GpJPFFus
# DATA kocnZpHUxeTLVaqGTQj+4KnwbGxDTHNB4ZVTcKvJncMuuEg9mY2/yJUIOR7268koP2XE0zqzKIncodchRtpWbH6Fkq5TYLdo2hHz
# DATA BIuwAMr9/DnMqfjGfbnUrZTmGPVhn+/ubTwSMqDeHk4TarPUBHoZuADhFAm3Bi+anqvBaP/VVTeyp2wlhRonvqVNwEq0pEuDjdba
# DATA ENFWsqbpaKuSntUD4UsSs1aEkmlK3MItE35Oe7+VvM5Rush83yHNn/Q+I2cZh4emp6enFMIGm1CRrfhOhQLqxeXimJkhevOL+0L9
# DATA zUeI5SVO2gNig9ztkCVj2OdpU/JUfqr+hgPnTCGU2X0DM+jVqheFz3ZKhxse4B8XMgbL7CbkzdqN10M+vJHcWjSD5gtpbdf+es7K
# DATA SRhCcu6MAjuRTHQ0GA2K4zJ65uhB+QYhPGbzA9j8vvSFO0fmcnoWFHGcA7FEjDKITGDLUJSg6aj20aWoyLdp9/NoMidXA73SHUE1
# DATA iaohElLMqSepXF1Pja9/XK4DbcgxeCre4AxVNG5Ue1xFnWY9i0Q+043IZTQyepEXuW73X5Aesyii2XQWbSWq5ofqhIzQV650z0qV
# DATA JBcPzX/6xZUtgFxBveQ4vr7YTeTMpWNMtZhg1QV9MpK4JSdvTiZfwmyHnfWEVMThDK1YVDSLy+5isB0Nly93QUxyDy/RMWl6SYE+
# DATA juznS/iwCp16Yn7QIkRE/uhsweItIdBjsdJLBC3y0rcILm5ajcZdeYB3lkpK9NRUj1vXeZkbx97O+tbu+v09G62k4dBjBnF7qUGp
# DATA tPT25F4duCJSfS7DN9yNuXIZYTTyqWA7VkS0nGUh18tfTJQoixGSYh8E2dOdRWfwd7p4wrnRlbzmunSXUY8suogczqeow2q/lgzF
# DATA dqLnmjtBmw7fq/Nvu/yZNkxCkioob/xJMJNDfDqDa6juvrlP2vNuM/IMcbPYecc3ODNt3YGFan+aV1fUpSSfguisVAkiVbokuTsc
# DATA MeASKgKuq2/m3kg2RsFaSpyEHng6eIbBYO7Rcj9dcY3i4biolqx601/ytm/P2LPckeP08sKsUw4unoioHcTciHik8jYU7+MV+mnF
# DATA RreVeuIfAF+Ujh8TuG94o+QPvF1dPna7LSPXa+yqbTQi46J8GxFGRU991L1ScTQw1VP7pk53416ik4IC1cPzUEGL6tEjg2PGeZfb
# DATA bcHEiyWq0PBcZiiRAUgSiB1cjquwbeb+9vc3dj6HkPKPHm7e30uzKrplhrv4eIXDClcyXByydZaQLHPaTZ8w/RJ/vJBaVg742+SN
# DATA XOCaYThuquZyLrYU+myENy3OIqijwKwsUXlEWRthS7P6MysVfqSxDufXb0n3gK9r0kLoLwVf+s75DsJKI80+Y3vX6neS9Fk+yqe4
# DATA JdWH+px4eh/jqdgyApvxXVwgjFzoW7K6JM8GvSFFW+vT6rjh8MPyODTjkhGP+rpMnLPROVwm1Fl38A3FejlqGh1jcfnwLjJ/GAbB
# DATA kAHgchUL3DoaTDHIZATpmbiE7y+h7fxYtDzBsbco/pcWXVECbMC1MWy62vs6cJDxQreouWVDt2LhI68Jgx0CGL9PNkEnsuQaudvq
# DATA 3CXZkgMNtHnOgoP0JOY3CIxi/ZYhixVVxULCluuRY2gu65gzdlTq6V+BMs70th4C7WWvO4JYuPAycQBVPoYAypZPn8d8eV04P60z
# DATA 8Jmqa1tcKZkMVlJmYYUiRJeZAbyZF2C3MZ0DHRvJqGBA4Ph5EdhHjCNiDXlz7MBnOPzMcC7JMjhZK+NziBuUj9XRTqeKaI5PMD4E
# DATA Y841OIC4qEkTZCWqB0SPg8KRqzK0CZLtRVzhdSesWsw8Ii8A6pq5cUcDAgzqyNL6KIAD2tg1IHV2zRyHHcfgZs+GVeVEXMz5MmZL
# DATA L6u6tuHfgfZazUpMce2EoNN02zgXrg1++5KBKVQlVUjCFD2fWEpe5dvlnlGBbYjwFqHHQpRzbiIrwl7tt0qySJn7vw6Aep6z+mcZ
# DATA Y5XplP7Ov6yISY5S7yVIBiFsBBTD3L2i4VySXJjeuQEzLk0QhcTzjiQTogg/61z4sR5yQ115Ay23iS6ldozwgdg1IzKKuAq1XGxe
# DATA vvOkrYvsX5KyaIrgLSiHz50GykLf9juuS1t9ua9MpF+F8FD3PzdvnPC/0g5UbpXYPR+eMYqTMxlXmeoK0ChC7h4PDsmNeNBXHw6O
# DATA BvkUTTniJ6NJ6e7XFm8Si90Jkik8EdW12yEfz6wis8iHWq9fW5Lfe/SG+D+nYmzSEGs8UoI3MyyzLVgmfqXfODd33aMotNal4bUk
# DATA +KSDsaXbERhbNrb/ixwkCB/XJ7D/RzhspReAL8P6bkKsJApTgrifXRaVctabqjsPBoBDv28mAV4GszIqaCD1Szsg4Y3wE9MT3/PV
# DATA QnDdueMOgCE8LG7dOY/+hkQBYsBCRXgp0/izvDl9Nhwf1NIbaZZd1AH5rz3snRz0e1is5WeAq+tcLjSEmK7Wx1AZ5awYC915Ktyl
# DATA nAjXltnGNta1pWXbeGA0xzy2NKygRwbLgD4dddzijXFR1jo7bEnfDIeUOm4/ZoZKfH+WUd5FfX8cQ4XR41yL+IgsG3wuteGXdXTs
# DATA OhZM8SjIAinlK6aL/VTIkVHugyQw5ZtQVByLeN6ViWdlm8+RviJjsnKXnikpdmksRUwZHl7WqGDdqBa7trXS+1kUmj38utwPIVJ8
# DATA 6ZvVxxtbGzvrwqD8jV6urnr/sHZ+0SMqlXmRFVxUxI3IRjXE9JIeFLoyDNO5VHxFuuzVB3yPSm+amXOprCoX95CqgvQxngTdxxtb
# DATA D1x0XWvvKJGSL6PaCU0bkQ2L41vSa4JrWmqcdn9HSCEbrEkQKrfJx1wVaV48zxFnvKawNhkC39bPwJ+WWtQDey1rONOjftdbl6gv
# DATA P1+cqfHFfjo2Ykk24S+S+1qulh6zf33weuy0t1DetPFay7Iw3jTWEln3+mC8951DX83X6PvXVBu4KgNvGp2rhzdpJY7LWKfD5eyQ
# DATA pVIBoacD1oYaQiXCPnfzjyp5cYquUs/w7+b69NkcJvsxvqkJWOl2ukkMPDmYj/qKjSeK/PWGCRBZzS4KJIzj+SzBeQPNF2RggD4X
# DATA TZMIGWoGRPNujxurpY2GRGYDzWX7sVEklH1B0mZlGYHEoiahp2bGqFkrv6PZa0zJ7XO5/rAEBOzlkCaMhImZ2jjVrcEcXeEz3jZL
# DATA d1CT54bYRJoPIwQbf4f/wJcFbpgsml4cXjeh48H5pwMcKgXQ2QI/444Hbjv40sm+aR0C1JsYe/HLaDFU/2YleaVljodN8bR2XtVY
# DATA /mSuOlMkYnciUYxOZd3sfbMVoBfePg3myRE53QmoO7NVL50EfhNVpoZ2/sXzbOdsufnyJ4e/79kp7CfzkbqbwUzCloGq54WiqiVz
# DATA 4thMonOijSf4wxov5BaompXJdKCOhIBmpqaXwWbOAtaxusjQFUEOCTpwnmIJZir4N1z6w/4ouRjuuW1AIihm6jo/DTq0pki+Oa4m
# DATA vQ0o42xKF5EgwJzUzkrczupUAWkD4OKK+ETdLqq6ul1YjW6X/RSga0q+ndWQ56gJ+4Pf3/+AO+E+0lrK5uTsTbexqv53984d/Ff9
# DATA z/n31tra7Tu339HP6Pna2jvvvP0Hyeq3MQFzQKlQzf/Bv87/+Rnjzq+Tmut6a61+HUWW66398+uD/vXWdRQQZ4rOqCN3vX4dc2uo
# DATA xy//9tVPXv3Fy1+++rOXX7381as/e/XTVz95+fPk5S+Tl79Tf/321Z+qZ+rJy6/hr5dfvvyt+lgITlDF/6le//PLf1CFf1LyVT1R
# DATA //6FauE3r/5aFXn5a3ilGlVFVZW/gtbU//1KPf31q5+pbvxU/fs36kOqURX/7au/Ui9/8fKXTdU8qsKut86v68wvqhPvXeuPEXAC
# DATA U3W8//Tp6D34IxkqSa399On1fKT+8/57x3mv//57J/msh3mVinwGL1ELh+/xDRx+ePx8kJ8CAJP6U2vi4PHpoD87bveVdHqYN/BH
# DATA XdscGoUSGvP2mq3reDabNIBPPIdP71MtjV3ItjaYnTUej4eDwzOvARbmGsX0MHmaFvnw6Gl6L6Ep9x/Ozoa592xw8sx5gk55rXvJ
# DATA +OCHavn51UgxPyh80CvyhuqLeATwLw0S1+zTcHbEJvD6v548HxRzlJ5n+cF4/EWCSXaUtPzsGO42x4ohHY+H/QJZ6uxYSdg9xV6T
# DATA 4gQEcLqUQJ7sBPTq6rlibydJ3ivAEDIbA3NtJruzef8Mvx1P+4MRADwxZq0SDP8/9t52yZHjuhZ9lXLIErs1AAYofHfPDM/wS+Ix
# DATA SdEcSgyHyB8FoNAoDYACq4DugcYTQUm2dU/IcXXCN+IqriPucZwf9z8li8c8lERF2C/Q/Qp+krvX3plZWYWPRvd098xwUiLZQKEq
# DATA Kz925l65M3MtQPMJqCc512zq995HzBwwaYh9Kt7fen+9iMK5dxyPCULeuS033eGdQUk4RjGivpSMsjvE99tBSvaS3sb1Snp8hN8Y
# DATA m+LeCSV/my7eejQZ81vtlLiV0lEYztelhyao9NP0go/xiqJ+TJoCZP0rt/wEd2CCECb37tyWG+kD9wR0E4gUsolwMAmP20MFp06d
# DATA ZUxJcp4eRjM7N9+CG8RND+gHtI6ygzu3A+lteKv1fA8TlFxxskVEJJNvFUpjGhwT1omC8jjoSbW8C/xFl6OjQBkf3rAhvR8chwn6
# DATA Madl3ZWS/URhau57MAvQgT11vXg7TNDc+wHs8SROHnLb8K23KT+qUlFggZgDPKrr544SlMqqYoZVJTwhI1Pt3oejgJpwBmxtjs6R
# DATA idNnwnzTCiVfu3dnRreFHp6l7rH0RsExfYiPESWGXuGIOwAEKPlntAbDVVhqXPHoWZp+88Y7QvTU2+boYst4gabDwzrgpbsuvXV2
# DATA 784gOs7yLUNDWrSM3mI+L3SYfFO8RmBVv6YX0vwZzL6qogupYCEyng6oV+fS26XRblNeYedS22uqXV2QSvfv/SDxZhFlbDGjSqKh
# DATA ZbigSonjMarbR3W/Hoz7C174HI5jnkWEgewk93i09wZJcIIRBzsIUcPUXsY4vEEcSlMOwjl4EWkmQhh4gb5FGccKM1PkMGVSPyao
# DATA HyGYLrV+Efsz5b0Ng7t3Z0hTAljiLN+jyLrsqkD0WGYbSDdTvKL06MZ7uu1zWcnk0/DMfR7ZvxNMZofA/cdBf4kMef/+b96F8i+t
# DATA pnN9G4MS+pPy5eT0s9c6b++8/XneXszyEk7+in385Vz8+R7+BXLwV+zfd3LvF/PuN+LcxSLt4huH/vz0IB7wz/edNNLHaag96H3t
# DATA NiUsSG9k7679p11k4JogK2Y8VEctqexkVhyeUU2kqqAfJex8ORBYqAiuHoY02gWnHJYbh0HCogETctpkWeMSO2AqRDQJB15vEY3n
# DATA KAHGx1SKTDn9YYpHGG3p/OkS4A2ZR+9rPJAWAYHAgXg6Xla8t+caw/WhTg6Pj4ojt8UR62x5XEOBYAAPw2FKziIapcywAH09TZkx
# DATA yXsQhg+9T8lWsC1ML1KMwvGMY17IpBcMh2glAJJgGM6XpoR/Ey+SzEerohHSSb1kMTVQs4dtVWFS8d5UkkaoUpRjMQNaAc7UVggb
# DATA TxnD0A0Qa4gBkmh4SHFPMF7Ooz6jGypbmMyxV+CIihBgH4feRIe0+qOw/5BDp7xExOHTXGb+87P/J1VlRbSY9xel/XhG6TCetNqs
# DATA 4r2O9vd4fZ+5NahgS5RcpYUnkNVjvCKcUEsNdaIcuaW+HkQ0Fo3DEuNA6KUAKEvdTrOcU5+Yc2PTM3SHqRGPjyAow5rdeyM+mQrM
# DATA Q0XKHrY+WQz2xhWyJnYqt6QA4ZRV6uUY4fqhGPooTqVpsXsxYYj/MAxnWacO+n1g/3GMztDv8/UjJBSBixEUT1yZ5D2QTlrx3ov5
# DATA vgW3Gt0eJtxkqEvTo5DoDBkehXqQIPN5F6NNNJciUNJ2d6EaW5Bxs5mr3qp7ZfiIwCKKeEKJmaoY8uQl15BvU47NBqgUNCLY9zeQ
# DATA AcbDQRZqoSTSJ1gHAbJY8V7D4CN7GNAkCfxiSGOLMld6D06K8W9iUgrtX3qas5uz2WmGsyNMvjGwfxmsfwVQPw+aCO9/93EvfkTw
# DATA 5acQyumxlZbpyhM89JgQTzwel3shzYWjODlIJ5T06AnSfTwJErKGg+ohVkqOEoR+Do6DZK9cngWzMNk/7MdjekQuES7bP8T4dVBr
# DATA zx7drlVaTU9+QVr7h9jPTkP+SfkkCWYHPbLAh2Uq2+BJ8FiSiabUQaL5IVQEygtsUiWsF5bj4ZAKdFDx/XDyJDgYIZ3HfM8AqiPc
# DATA Scpk/P2HU+q7B/7s0RMxklI0nS3mJdkHVsIT8DWPOYvqXfrOivx9PIhScsNL+plfPRyHjw7JWxxNy7x18KAfQtz68CfUO6Phsqz6
# DATA l75M81MCLfCrB43G7NHhTMDBAdUEjZlerVLD30NpgYPa7JGX0pRm4Fn1t1LRGDym83xNU3n1ZdWaSTCIFqn6Wb6UKAfSHuUTyVOr
# DATA WT2kqVRK6cxiVuk+LFTjASYwqk4qpovp2smuPLayScPUNJWdVyvmoJL6MSNU7BpPw8FdLF5/8niloFx8OwExMZXEAbUMvMrgcTwL
# DATA +jQbPKg0m7o0ag5IxjEkgJCWCQ9G8EDq0fxFNorCNTGRwkVtMMV7FxPqFsv81cfUtWExB/VCo/JdZPvys7Zlaponkg8ar/d+zFMk
# DATA duPUKz/Zty6iKeNP9ldsmGfSB7Vq9ds5o2uR0W2wLrx+f/d+nJkuLLfStgxXG1tdF6KQ/5J1UfKvsutT1zxUWeXPYsTl1UGEul05
# DATA HSX05aD6JJccYfVPHuvMVZ+YCrFqodapUtpkbNFPwwNGTuSmnvD8yPTvoyQaHB7RMFSpc8ly3aRalbsrXCTzzKbBgJNpI5Vi/7dT
# DATA bVCqQ+g7UPs/3tpGunS1it/UqUoFUr7CI/Lij+2E29WqeaTqVRr0yJNRrTTyS6N6aaaG8PI8ntHjo5qMfvI6zK8AkyWhEvSh4e8m
# DATA sz2/0sCrS61K8/ik1Kzgyz6N6NWGyqmqk/3DMSEhMgmEXZEB+ZWGBNbwKJUr1XqTHj2cBI9UGWqt/uhQZaoXU/+cUEHrnGl/t8zV
# DATA ZDgt1SlrPlc8slbrnJM1yovfRHXm381vrsub6SWeqnVKsV5MMP8k94wnqGBdtFa7P3oSTY5K6fGRsRrWXDu0+qsykGAxj5/InLjE
# DATA +xXEo6uuAmG6ml8lQy5hwrSHJ72y18KYbjIiTspO6VxbLTouDpeT75+fhOGULblWaRZMuVZtmmHFVNs6y31S4eiF1GVb6rIhdemv
# DATA 1qWuNb9KBrHWD9FcIl8gHhcYPeA/0vF85Vr57xMOh5xbC8V+uuntXiCeS0X17wICf1KEHgcGqRwWuuWTCqJBj0HTwDcOo0fh4PCn
# DATA ZY7BULkP0SnLNbTyIbQ9qKZR0RuGaDMsoJycsrigx0gFTz6pEKSJ9eBYFnXCFtouP+rRf8zeN4y9i8k0PagNE4/+3TS+cQfl9L0K
# DATA IQd6DZeVh1gNa7ImbTSpI8jdw+hokYQGSGZX+wFHQ610Kh0/yfonSlXp8GvVVOJ8W+gUnq9JH60owF+ommY1M2u+e71Nq4d5QMpn
# DATA YefOZFcqDd8rw1/TziW/yKPBMH8XVR1a7vEObZmEM5oV7tVLZOfUKHvVErUsDRtZjp5U+kEyeGx5FsvrtNjVF60wXSRDHBY/B19s
# DATA h6PyXm92gNl/uT+KxoPVYvItFYTPS5XJgialj22AwFcoIfxuG09X6vAE2/ttNNBd26fWw+cmDbIN+rdO/7YArQrtxPaZawCO2eW7
# DATA ywagbhwMEimMhlLmg+l8JHWy50/3PV2WTS3hr6K2JxUTNy3aOg0DVCwMEuYWT6EBqUDj+OFa4fXxASkiVmk5uXYHfZuverbza1dx
# DATA ncoTzXexUapMNeLo4SXXS1g+50kFsQWD9vzrtEu8iRdzViGi9i0VgW8X6IH+2h7Iacmmwse5wUrgnj3Oe8rmttiAKhn7j8a6GaXV
# DATA F+oyHJ2M+FgmRqsDmpTxKKpzdEBFmS9NGdkTVmT7ew5jV5oaNavu58uwomORa5B2wy5d9RB3lXkBR70li2OOo8c7wI3CHIVGDpo3
# DATA Rf3wsV0lxfmY7o66e4jfrUij0PTyyAJRJuvVHdyEPOsFmG7QfHAHI8nZhme++fgGTLfaIWyfkh+vvepuAC2fS29mOWb1U0rOfXr0
# DATA uBA3oA4SHBWjIwJtt9imaSBfJpFJ3mY6rdVJ5Yau2QsK2Fb3pBXfWsAFxSFcAIFK0pNJIR45qFnzrFqDR0rpCllFF4M3gyAdhfkK
# DATA /vEoGgzC6Se5DvQXIkQYTOdPqLs9NnGwRwzd7bkR5gfZ+xrndH27KjubOnYh7BZMlycIQz/B2oi08jCYROPlwesEsWLyy6WPX3kn
# DATA 6uk99O/G0/jjV0oT+sPp5vs81eWA/HA0Tq1q8ne3RxVLeVyIShWDVgW8rt/p5Wa33IXVJOq87nqY946cY19NfLIU67a7Xwc6dwCA
# DATA RZPvZLm0ep9lA034V3VDLqzBM5Xd4pM0YmfR6sJMdIM5VGbReFxO4pPzUbbC1PNwZlpdD6ON7CcM4qb/N9QAPUcIj9Mr9oIn/JNu
# DATA OBoix8EsJVSiPtgTaNsC2THPR6X5QKZlXBcHyE3Oj+5kjPNtWOtJhXIQPuaRXAbwg9rtco19oxUjskCDYIZ4MZ8t5nyyoVhZMqfi
# DATA 3f5lLNusQbM45hbM4+SxdrvrsKxYtB7ojEE/+S+TcBAFexZEa9Gwtv94Y9DBjjTUWxh7VVQh31sUJln1TmwschoD012pJttmeH66
# DATA cf5Z6JR1zFztqszPJ03QpcljNc+NLgTGNFjdnB/75eunkHUsNuRniDtWywpg2Dwt94c6xti0UIp+8J49l7LN0y/AZw1jV+2iUWe7
# DATA 4DosaZS7MT8clpHQC3v1btY4uQmFL2E6NdXMu4fdS79zcXkQWTP/4YGcTMmUe8ZLmmk5CQeLfjgoT2JuFvlKvWPdmhgn/t3Sdw9k
# DATA 0wd9CIboN8E0mmQho8zPH/KiSLTmF50NOeWj+6J0w5JejCoGPAQfc2sq+GGFfGWlzhoVGAWouWGP5qcPzWyjeNOTJ7kVQ71rCzsE
# DATA 6Y/3aDKe8ton9uUd3L59cnJSOalX4uTotl+tVm+rDV7YQPRa/Ag3Vr2q12rQP7zsC4v3ZAMgfeeLngxk2feEn6v5+DwkF8R7purV
# DATA +qDRxcbHe3eY9oR3C71ba3m17qjuH3e+7zeOa9UR/bfz/Vrrp7mHh/6wPqzLw8hiflU0JQ8ZPn0hOzSRp8k8lyAeq/1tfGO2GYsM
# DATA t7fEL7xvLttdpzY/mav2ovNBtqPH7AEIB7wWvjQb8Kwq6Va9RqPp1bsNz29Wx/Wq79U69XK92vZqjXq+YgatQS+srtZqu+7VO/Uf
# DATA 1dqtse/Xyt2m59fo8WrnmP6+g6SbVT+fVDgc1riOebrwkMv/rUazWW2G2cWyafr6ykuRaqd23PBrk2rZrzXwynK3y5lRGfFqYhWX
# DATA fIPvVz2/UTuu+fVxrVbzmp0f+d3OT99t1LtevUbm43fGtWq73Gj/yG918sXr9LthEKwk2W5SrXRHNb86Kbeq9M8xPjbocr3RGdVq
# DATA dLnZpH+O6WMh571Wr9oYrst5Y6Olqu2LZKgHOKH4WEWCD5SFH/L8/kB1lkM9tT34VqvZ6tVxwUSf6BH+36EBNKtX/INvhbWwGbYP
# DATA VYzt4FvNbqvdbh4Kwjj4Vm/Y7/TxBIed6edBq+4PDmV5/+DjVx6ER3Ho/fBtmi58GIwIe5bu8/axlIbCchomEZ7VQ9pOt2N4qmC3
# DATA JUGmbEg/EDTp+fmgc0eAgLndeCM1v/leSH06CkqSdGFp7rAYCAM4K7UrjeOTUlsCYZyw2im3y/R+a3yLZqr5FIuBchvmqYZZfUDH
# DATA 0PN+InfXLIcqBXLyDfA//Qg7iR5fYHkgWwuQCGABFknQqnoxcOMhRFvciJGPClQ3gtlcaUsrRTsP3KnI3oqNMWy4TqTyZLWv/wRd
# DATA /eNXsHuPBomoP+ed5FPeAOn9JYjLvLv3zBbIyqeLMFk+4H0BcbKX7lv3mpvvJ0mwrAyTeLK3/rn74zE9aj2r9vL9VbgEyaN+Bj28
# DATA gu2AlFueW3q3vI9fObAzOAknOOUtAmfvBrM9TtSokjNx8sNwWfKGwXgM4973HoM4gP4rCQghP+8peyCZgPb121TVe1amboHrbP/Q
# DATA 6Bezjgu9dDEee696e5KLyihI8bJ9uqSuUFJy5cDKwIGHo5/CacC0/ofeExx57o8oV+oNF0kRjz+xS82H86XYSpT2sX48lcf1D4eq
# DATA LnLlTzeUvyT5hpVMj6LhUgtkmWrBFps1ZRnikPhqJoPlHibP+6YpQlDh/uXex698SyK/H79CSYO0KBxDDLaCu9XpDLoR3w4LSY7i
# DATA k41pChi9cJrTxWQvGuxnpXlvMemFyR6n+THoBenXiq7N3KMDtYl0T2jhkLjwYtCbPn4FX29Td46mh/qYi5xxeSXL/SJB9n/4wTsV
# DATA 2XH5Az4eQt/BAue9Bi6+HyOdT0reYyT8BI0hjwZ2R5Kn3xyHzLvx8SsBV0NQwe4/cN8kY3zT+UVvohzjUn8c9R9Sn8LW0w+jSRgv
# DATA 5nt7++jjyFQSHhOoyDJF6UBhnvCrqgrJCtY3dCtgNoGX2/UUT7GheW84RcHRNniACfUmIAx585gy/Y7ibKE00kVvElFDlrzwmJvt
# DATA Hj3GHytgn6G/b8jGrD3V1JwQTcdpKvQj6IRE8+XePqU/xQ1PVFb/Etn7sRy4CI7DTyiTFXrwzaA/2lObP/lFYwLNaSCkdjy6UIbw
# DATA Ffn58SfqjX8hI2CU8t89voHeqJ/78Se6laj+sTseDKD7kr5cXzJnJt9fIa8yXgzCVGUjGxDpV3qf2SQ3v69J9NHC1tY3ZO0Bd9q9
# DATA JXhBzTN548c7XyXDfCDFoQFGPuO80ZNDndW97PE1bcP2gvfp4lxFVenPO1QHFUDuIlBNU9u9Y+QCKsV3vbW3H3g/rlT486C07g7T
# DATA UISAUxST88HDq1UYyXSuijC6Zc+YajX70Bezgd5MntvAr+r9NbXtff0e90N5RtLiLe2p2s6OM6EEKI7DCvfwJ/Jv3rzNglfexuNH
# DATA mYHzLaluNvrJVIp5eHMTysPUhiYVNCISWcEAH7+ybiefnS3+XTLGHyUD3AySfGYP8rseieXbOhPlkze2jSoIkrHxWvhlW7YPVF4+
# DATA BhXohLCHWJvJwibL2VCfOgPKevRXwnfTI5oMAvp4DOM98166WLAy3Vs22NWhOVCx3rJgNpndKNvR9QO4ajw0f1MjudxAXp/mVgzG
# DATA +Bb9vTjcS9d8WzhRTfVzJTMTMqf8qtSi97d/S7mGQdD4NdmjP/E78UmYvE6Vt2eqmDpCyiRu+pW5pwkloeBs1zgxQfdVDz2rQ6BS
# DATA 80ZHF2zTYPJGkADRdXvQzOcms0Quy773ne94ezprd+/qnCBTnJAxAVNvd++qosB+cYss69Gb/4KzIN2NP+5LWW7dkoZSYAcrh7r6
# DATA +UsGd/BtX+7IkpX6wOhYzTySYjySNsQNJhH5bV/dU3AfkhZbKecwTNlxUMvrFl3TGbkfoS9aRoHimHbc2oFzD9GLkEdlplTJOpH9
# DATA vMXhRoU49vbv3mPM+PErb5lDYegmt/YA+z5+Rboelf+78p3ngNzd5/Fb2Fa35+/fQoH//XeVj+l/0zf0LDmO5xxq9YK5V6MZyy1J
# DATA gA+bUQL00Pr3EHi6nb81e1eN3/Ufv7Ee1Bna4bn+RDq3zACzA5nuYLY7mH3ewWx3IPsbfSDby203Vuegn+uD2iZyxj/nTgCOrePb
# DATA D2bMugfPFg0ga6JPb2e387ZiPif3fJ3nflFONZ5H3GIHSjn/EnG+d4dG2mI31ItkyIZZqejIepe1gicXgjF/yx9ULy5eSZfux6hc
# DATA edNy2tfZUHHsez9YWftimEp4oHDw33qGv3A5uAJm97hpD6jdwQdD7QU8lMyX2FRsnp8Jb0A6CvhErLYoT224oGkhH0de9MiveYjq
# DATA epiDUJqfcj54l1IUJxXvB7Nwyud8h3x2nx5Sh/nZWD1KawSrI5v0ZBsCCz7hbnoztBoooaniDdiReccrxLg1jwCfJ+ZsE1ogkH2E
# DATA c2mGhuevcMwZBofT3awM4b2/MOFeb4rLzH4k74jop8UMsCGteMBS/GPKkCoeIshDPWYApKa6DcHlmCkAhouEUMRilQ3hm3nY1qTg
# DATA 0JtDb+eht7yFOX4dx69zUdi2ESBeF+/OA2xhs+gg8BrENkGcZxh4nh3H2zZ3id19nk1Xl0NyvP7B+AOLImpLjr7GjY1BSHAsxwR0
# DATA Jaso4N5k/47ERHUHnPJ6FBpJUjPPmeEqu8JRMd7+UWnyJiLNhU3F5w1RuDgJeL9RU20mCWe8+6giI/ttzmMhqxKFMOaAbztkVD9l
# DATA 8mkumGzWK60rzKZERuhnHaXhC3ck0Koype8xmTIP3Yl5wM8y5+PN92oHfvXO7VihwuI9TXVPc8s9taq6iT5kd92WbGVFUVhd16Za
# DATA BaMHs24wtymPCDbwEwwkkgm9l/cEq3Kq1VB4L22a2SUZeaJjftGM/PRcauC2JIH5k6otWae1U8ku6R1q5so9C3AGmJBZA4BNTcWg
# DATA Ubr9gkoF4hcDKN8lZ0jjs4BGHbW2+j98bDjlns9A0TjaKBEcWfHuDwYen4lVsCDV7jPDkN47WENRrJ6YCBhPuwD9ugR6GZQKEKcR
# DATA B2/ELgx622wxHvOPCyzDklOPEg3+f5iGwrwjJDbC+xP1IqpioarXJFLa5rFgm3IWCJYAWDCUxkiEeU2UYlpIRZrK4KdZrhivj0Gg
# DATA b41y8IG9kPkyudJ4gJcm4db45qNm2wE64OyA83nAuQCQHHJ2yHk7HH4OGCs/pLdx50iFMy8YqN6QweYCZyOci+F5Y0bEh+GcGnR6
# DATA JNR2eepF0RaLh/BbsaKAzJgShQ+xCJIL8VlsV5RWUFsW74zqzD+niZx1Z6cc1yVkZkgqgWCwTwl8i4Fkl8mw4+EQ279A08djQeqN
# DATA 4hP62aMWEnfJdV3xFLgApSXl7hh+F+NMPOSBgevcoq+UmBUXJ+/05gFHM+8ncFdj4+lMieyivcNBuaBPGAdEmic0YmUlg+ct85RB
# DATA NkSzZGowTnm7GJAOinhEWCzVo9qAGm9Eoxm3EhdTTvlQClMmFUcYkaDTkcydBMToeFk8IdQ4V+yCAVDBQ08zhWwp5xvBkkfi7QVF
# DATA G0qoEm2sy/hAxR+HYUjFGkRDpvaj2R2AGggOsYcR+xDIrOayBYN1lOkXdEX8whDQ+5DlfDzWKUSCjKxYmxaBQTJFXRCD6HqLpRj1
# DATA cg57xibRLYX8IEzXFFBgRc6EVwlVjakTSuW45QlY4WFkY3RB9jpJuA7EoklLGkdCKS4YRDh7J45OcKoikyTr/QD8LwOqRMKFjP1Q
# DATA fOC8BYEJfuKhRFx1SJnFzmDdE3mn4Ek9ldZUp8MomfDiyLq5LRfqQ6obmY9D63eGY6QEkwzbOvUgg56zxe9U4tdyP9UHmyNBATU9
# DATA D1LBwjw6ee9qck8aXVnsgaG0kvw2MWTqPA8ZHmNqQMCXWjpYzCMMG0HCPF0TxTzJ7KcyoEBfSsLGhBBwXU0pNpb2r6bxidgnegl1
# DATA EYyRIGzVBX4j5vTn2FeJ2pa+SAWaIZTAQyP7NsElVlwBnZ9aGVsaorER6Up4upBQc1P1EUaiCpMSUpPjgDR2ZAQrDLK5YZinCNNl
# DATA kU3WzCdsWlkL5wtm/gai/SdPSkZDZ34Ekd9kaSvo/H9nvzj9/enXp//r9AulkfPF6Z/o/5+f/do7/Vdo2tAPn9G/v16Vzvkf9MOX
# DATA dNOXuJ/Fb/509qvTLzz68lsjovMVJSqX+SuEdn5+9quSd/Z39Bw9g9ugnvM1vekPLOPzD/SDaOr84fTLs1/qzPyZbvm9CPVAbMdp
# DATA 6bwAsxkMyji+RANOj/7Mc6TZR2FM6SRRX0Owivfmo9lY/POYR8RQxoZ0FM1otBhb0Qg9OGIVcRZmMYNsLhSPx8o/0Us1ze9WUR0s
# DATA J6r0VE9x0jr5+Y0eQW5aWGddy1yfvE5mOuZWQLrscvGBsfBNm7vfke/s0a9YYYf9mnLrsdrcCmfqBHZ2bLarl9jB2nvI6BONU8pC
# DATA jAx+UXsIyKRhmAOmI/InXI9Mt5/OMVMt7FbW0pxIwhxKieYr+jrnm9/mgOaanvWsZHbOL4bT2XFI4DqQgBbcuSQAeEmCmzfm/K/F
# DATA 9+/k+i/q+W/G8Yt5rtZDpsHz/PWu6xDjsWqApXjyr15T3lUhD3rdZKZWElXjUZ0leKkSvgmlalJVNyVPUWB7yWg5H004FTlgwhW0
# DATA qwSParJsIZIG4jHLyyywUguW9Dlqe67is3JMbhgcx/AKSmtG5xgvEHETdqf0oEYM6lzdYYYXRLEIsR/AiJNgOrfDYv145jR2nMaO
# DATA 09i5To2dXb3KTtOcXVHyDUP+yyD+qwD8Tm3Hqe04tR2ntuPUdpzajlPbcWo7Tm3Hqe04tR2ntuPUdpzajlPbcWo7Tm3Hqe04tR2n
# DATA tuPUdpzajlPbcWo7Tm3Hqe04tR2ntvM8qe34zeCyajvtYXPYf4HUdlbXnnfS3OHaVbWHXZkev6vVyjGkNRuFWm+0OnndnDDsDJWw
# DATA EQ43Uvb6nGi9xTQgfU7Vl2SYKqPWaOVFfOpU4WukkdoNr+FXPajb1Jrdca1T9fxWQbWnVWs2O71VpZxG3WvUuj+qdRujRufY95uT
# DATA WrvmVX9Uq9ZHjfZxvZbPQt8fNHq9NYVodqpZIWp+1xSink/A7/qD5qpiD1Ws12j7I1WLlnqOeWBFPad1CfUctlhLPYeMP6ee02x0
# DATA gsuo5zQH4bCWqee0/FatPTDqOf1ObzjoZuo5rVaz1rl+9Rxl42U2Y+MX6qKgo91t7qZ1gao6+5FS9/ik1GEklVtjavZHhzsr7RTf
# DATA pgLcdmhLIIa6C0cLrkZux05xVW5HTTQ7BqyijQ95J8coGMQnB1UP0Y2qp1syJ9DD/Xr1FTrsbqB5W9ZPcrVeuCm3VibuvCCGc7hh
# DATA P8Cqt1IqSesitbJuuyVlNdQo16Y7SmYZDZO/80OpaszYrOKTa+1zMGKu8uzGVIXRkxegEKey41R2nMqOU9lxKjtOZcep7DiVHaey
# DATA 41R2nMqOU9l5uVR2oqHgN6x7wOIf29/Edu4qj6kcl/xWYlvcP3xiyfQ8lnpDZdzlZHDqyCRzi56A/M7Hr9xafYcy6kPtUNRLVm/M
# DATA blEHNOguxrmHSiToPRzjkp7PUH685NM5+q3FLFW8v1Fn4K1DaXzwDG1NBmWyUNY30A+vbvP4V1QVBjObovLiVGX+aJ6VmUbHj195
# DATA xzp5Z4pBw6UqgUx0C+d83BF0dwR95yPo+QNh7iy6O4u+empwI9/m83BGvWDjud5ik9Nw5I8JaGHMacaWoohvo0EYpDnpFj4RDWZL
# DATA KBexp0lpOJNzwppJhbfSFU7L7noGnYvA/Izw5UzOpyhB6VUIoc6Ej6/HtIvI35rDoGqX1Sp/vcKuMEH+pNjgFXG4/jHjMzdXeLst
# DATA 6D9DTsdkL0qtqt7M8m4AMVOjy+c8x7t1hxk+7adWGNqBKHG4EwOa3MfkrpsI3dWQyml9T33efLccr2eWO/60+U4ecxXNbD/cfJ+M
# DATA 21x+/rSFVF4Ommo6d8GhNps7XMwWLvecJSB+btO6Zr8gWs9DnZ4HyCdd58U6K5BtcljfjAKCqtnykgXXxn/+5r+bchQzbtX/jClK
# DATA MeaMg1nGv6qWEnlPWrIARQIwWsxUDFMwwTMXNdhKI7JCFmUKZjOySebXpYEZvY8msdO5HP8HH+sc/Eeah5a5qnnxQ5PMnpBxq8Pi
# DATA KuZl98zs5LPuGtnBahM4w2VVFFMz+uglXeBYMFsK3WsJARRZWy/URJmhXrSB/v5/bm4gbfTSPG+jGciQU91AH57E1EcTGtg8fcov
# DATA VRCExqTFFJFIckmzivc2eXmAnEl8LIQUVAYmHACxwVHIwyoaSPYPq3YKNbuFaq2nbxVTghtrFzMsXLRZ/vF/bG4WNcRIqwgdaD9O
# DATA aDJies5UTYTlMk9zeszpyrzK8smbBehYA4EOwuA7pDE8PlFNlMeRTM3OsDjnB63L0Rwg+ulbyS7RjTVUNi5feIT79eaW0mO8NNVH
# DATA QTLxeHdXNsSd4JqI4wyOwYVNLXNEDcPrFxjrQnH304FQaYTMHgue6XAKERxpATUb6IWs3BHNhZMDu2Ptn1l14unbJyvGjbXO03ig
# DATA //tfd/dAr8PJhom4BIsHfMK4mvKVPFRIm7tUMGb28sCbLMj/jIME++RmoE9GRXs/EvCoHAxBJGgYSLdBiz99S+Sy+yJ0lX/atas8
# DATA iIdzrwezD9A62bAGH9+jKpqAywacMX3yPJgcMCN0MPhJgP05yuJTNFbCeDyaRGOcN0BNgaWCkPqni0jYasCCyMQq0oCaEfoKukqu
# DATA GJdqoDwIlIimDQLNFanue+/FOvaoOYV49qFignEiqoxw0DEP4rphFfHP02gHvRzkLk6c24XSLhFKc5GzlyRydlG97ueC3TG3/3K7
# DATA bLfMucmRzrFVkxDlEQe1Nip3P6cskC8Qadp53ND2vsfrUPFe7SVXruW9lkZ0k6L3asnVbYYdW4IvmARVvJqhxOZgUkliR8IGeRKb
# DATA wEUWZFKqfSogPIEot6H5yxq65C1SkS8FLSAlg50RUoS0yIW9xmoUPzfbZManeSku8PcQ6ZoeQTRQBMaFt8dQgVvMglr4RnFmHRg6
# DATA UcDqjFTUZhL1OGZCiHUurYV5D9C3h4244Ns8ztmDbGaTyuLtquBEnWYdXrgLdW2hhisvE3i0k3Dw0cHHneGjbWtuHdatwz4latwI
# DATA Uq9nHfZd0f20maIzxcNno1RxEyrhvPcH5sXHBnPLnOqnTF5b3bqyXpgtJGXLY5vWFu3lDXu1ZtP9hUB7YSlh01O58G8upr3piWKY
# DATA shhm3fRcMXpWjApuXDnNtQJvskJOYU6DaMD2IAtNr97R9JWqWdS90C+XPaeiJa7OmWql8+IiOA6Za/09G1F5WveeBnUbU0nITL96
# DATA BxVx3lQwWeY60IsrIY6Fpjkroc4w0qcKqcZj+y3hTPsTmXEyBA/1TMqISFL/MatVC4YKlBo9g+fe0AMJxhbbPXuKIIQnAAayq6c+
# DATA AhKXsUfWHQcSWuZ95ZQTEHdjgUY9cTtebbhs3rg+aJzZWra3EDqeeoyili608Pka4N8clGyJAzIVUjzJaQP+dyXi9/Xpn+jfP55+
# DATA CRm+Lz18Y1m+r6H196fTLyDKt6oO+D9P/8yKf79Td395+pXHQoG/Pf3D2f95+vvTz89+Ts/+QSX6lZIQ/OrsF7hGv3199plHX6BI
# DATA KEKAUCZEHuQ5CBaybuCfnRjgi4D6c2P3MDwh7MCT6FkA6lolAoBRfTIEfUQPlF1aBoQGPqzK3leyunGPNQ/U8NzTg5Yesxczfg26
# DATA EKdHIKMv8ZNwvphtlQC8D6oLb7BIsdmF+rMTAMzhfT1K3LT+32qzXJ/6HyMsVljJbs3ZW1HP/Ha4DGdRSGhD3/+muuCBZQgS2nFy
# DATA xTKAzB7GktCLOft/dUaLuphTAty1Ca9eCpDGGiyCU5+fRkMMOiwGzyLO2C6XxI/AoRPy2WWB8gCssEIa3PpzbGFYMPW//JiqzSd6
# DATA 74k2NAmpEhJnjRtM46Kj6Yos4O5muRnrrHS8ZyUOuHthnEigQwhXhxC0NOClgMHLEQS8MVBwDZhgJ0hwYURws4BATLRYHQYGPDe9
# DATA 6jokAa1Sq+WvDVnU4mIcvni49I6SYLAIlOhfmq0+gMYwv8bGUoP5RYmlbPrE0vwxh56w1sa0iOks7MPzGyi2kzig8evMzE0FTmUf
# DATA HVXgEPJlbIDleFiGcfI4SzZU8cBii+OzgSAHxOhYAU/lQWmrofizhC6lvJaqWlvBN1kk5Mzyjab6Kt57IQTk5IJs2nuwAAxJ4sXR
# DATA yFtMqZnmcoadX5w6GUEnI+hkBK9RRnBnN7TTJOmigPpG5wiXmSJc5QzBqQo6VUGnKuhUBZ2qoFMVdKqCTlXQqQo6VUGnKuhUBZ2q
# DATA oFMVdKqCTlXQqQo6VUGnKuhUBZ2qoFMVdKqCTlXQqQo6VUGnKuhUBZ8bVcGwHQ6GtUuqCtY6ftgIXiBVweIK9E6agnnxvG7DEs9r
# DATA V414Xjtfr4N+2BgM16jvtXxbfa+Rqe+1uhvrNmuYSa3a8fxa26vVGl6n7XWb5VrT92qNGrUXXfXbXqdTkOVrt7qdXmedLF8uy7wP
# DATA czW/9EJL8rDWNvlt5gUmq2Gr317zvO/72fP1aiaZ2Nnt+bq8UtVX08/qa7fnG00r/3Wrvnd8f7NjST426u2Lvr/Wstu7luW/vmP+
# DATA bXuRtuXHG7s93mrbxbfFHnesfnlEFb/Vvej787VX3eH1FxGJlE6iRSJlLLNEIvvtYNCu5UUizSNGJNKv1nvNbk4k0u812q1mJhLZ
# DATA rw6qg6ERiWz0W51OIxOJHNYGrc7w2kUipxjPy+nDZbbOIUcoj8MrWHfwrVCHxlyMH8xrNSLMQR95Gc1mMK1fs4dFVbidTAXcRXl8
# DATA b6Vi36lRzm6KlbmM6kUPpYsoLajvUVXyeNdaq7QsVUPPrhZ1m6d3teTrRs9asU8+F2gtCDpu2aGg9iNIOcop/TAJD0B6uVml0dRD
# DATA qVDcLdCv2Milre3FwRTTZIIHV8xE4JO/S01xCk4F0qlAOhVIpwLpVCCdCqRTgXQqkE4F0qlAOhVIpwL5kqlAroo4ToKju4B6NKrj
# DATA jBkV+bZ81SdZUAlKcvFdm1EAveoWPU228BY2RO7V9m99/Mp//KbCiof31/IM8DN7kn4wk8MGeCMls2/S8ZHOv38u6byOHs/HlybB
# DATA dDEMmKdfTnXJeUTqzjM5+oZDVYFILoSP6EY+/ElwICXXllNIzJ3Rcafv3en7c07frznC5c7iu7P4T3MWfyMf57We0RdGxJgPImfH
# DATA vcWtvGr4OZ89fcxNcHWKtwONqsnCkA/IKtS5N5nsK5VE3UOnHADJCP10EmZYMxcMo2W7mWeSnERTWfeqKtZJXgVSfJPYb8O/btZT
# DATA NE7ZNpWL5ttKxGTdvmZy7zfXZd63st7JZbxaaW7OuvH3dtb1RWVHe4PwKAlpqn5OCay0TAnsa6YErbXVX7drv+ZvqfyNDJ26l8Ci
# DATA ZYB4Udk5LY/Leoh0ZyK9WR9xz8E+zJvm67sMvSrCkfXeMuvk9g1Msi/0+dLcYTqXoUSeFHlGYxJZGnxzbylSjrlxSfMOMH+FTo3G
# DATA EQKBCiBivjcT2DCIMPfjx8AhzJQaJ8FSHI80J/v+VBNrHC0C8jjzMGRqcEVs8SkNcAS/cLRekYKsydEOBJ7fvAPrBa/okLVD1ucg
# DATA 6wJocqjaoeocqt6srfQ8MV/le0Fg6suQX/0Q+nuG7Qir2BnXEfPJICReMvxNIl0cTqJ0xhQ03odGXYXBO/PmhIjMnYSszFry9J4N
# DATA eKVwhmX8hB6B/RQRdV7BcYXsytxHrv+tSFEfjeIk+mlsKG8Ug3/gpcEQ+jphQqCIKZhMq6SzOGNIZ4oiJo1Ss4gwSJfseUfxJAQp
# DATA D88mCPeVRCdDqHhwL3lrcqwRIAQPVinVFlYRFBs4tipsmDLksM0g1Hl/B8Q8+QEQWycUaw/0ILMB0WCixTRgYEN2VfFei6YxbIie
# DATA 0TK7GghMw0dzBpK8pIIKUuNonCJspUZYBYHEBCb8MksodB2YWFu2v7KFEcbxkS7hBzjRLO0mZpWbs0VYkAX7R5SRFRndBaHwGi8V
# DATA Wz6P+OlDsbTMb+hNkUL/mjL/6xBU7VwIzUjKoqcsF+bxWTDIbaN65+m2Qr0vdF7SK8KlosyCp55NeAiTMgormNDP9rL24ABgBk6D
# DATA uSEMy/wR1QUZLJVRJpyKT4mqDLtcx9hfwqaMIzSJbdDLFLFxzs0jSmBO4DAaQA224r0Rc5eE+zPMZCCBU4BxiMEvsXKzooDEyOpc
# DATA 3leTl16gGnthMeib9RSjSWquiJNYygVNsq8mZ/nn+cf81EsvTuWmVVWeAqnxLBvLWLFALDcTtVc0+0/1vppRnhgHSyUdnocqKY2E
# DATA V/tOn10oy/UMoomMP1f7BmxTvPee9h0o0yyc9qPx1b6F93C/qXuQXkKzR9CrfV9TBCyGodkzRB2PseSUelv+XbcX42vToP3mza+c
# DATA Eq2bWu1OGewmUt/4idRFpWefLwphs6f3OjRMi5V95Qqma5iOz9cvHecUFIQDmMOQeV7hLfK6zxeP8otIIbqj3IKX21iuQXhGtyr1
# DATA YiYblZXJcTbtLXlHYGjO5jSYhXkBJsDYamXmoX2aAtv8scLaiklTOi/MSrNoQiGSoPG3EOjmrJbQy3F4PpE0bHISzLSQw05tsKZF
# DATA 309Cjqjn2LDTME21VuFLBN0yhate8DBMcvJW/3L6BVSnzj47/ZPSoPo9y1x9fvZ/sFzV//bO/h4yU6e/XRW3+meoVbEgFXSsPjv7
# DATA R+/0d2e/Ov3z6Rdnv6REvyx5p/9Gt/yRvv8c373Tr01qUM3aLHj1c+ha0X+dptWLoGRLNoznEWwgA2MK7IDlnsVFENqK2BMMEJoA
# DATA XbkanDAnk5DGlIMWPC4NlTDPQC7FGONkf61o5NHIkXKka6uE1WvYQIt+EmKwcAJWNgCVQeCm1auKLXJ92lWghB4U3rtWsopNzNz4
# DATA Bhvc9YhVkdebqU2/sFJsEo4HwZL3EZJ9PAydYNV57XblOlWvoRtwC8zCBGdFmbEex/GGLLAtpy89wu7gMlGrINYWPL3eD7L8oyQc
# DATA RCGi0dAooDE1TBDtypZT1LgYTQkOLaSGvckilfFMYNhSVL370SxcUbHaxVI345lC13tW6lW7FMLpVjkUcGkUoGWqLuH8X4rI0w05
# DATA /iv3+zu5/V29/k05fTHGfOmNk39WneU61KfyRfRG4XgGdELAAxLMJnNZgZPRcj6aYEVWin4grhZE7zjhMucPkJZGtcjqKA2YUDN6
# DATA mwB+cEx+MtXVkQi1GW89wJpssmAuRcr/JDK6QNu1p9TuCESYQixRh3ymSxwx536DM5cQhwUIWJ6IfUEqEKKM/j/IwQveB6g3USgp
# DATA IH4JEyhAaor+wZ4K4Dy9Rr6Yx6CH6rNSlxOYcgJTTmDq+gSmzvMjO81ldoe6N4jaLwParwazOyUppyTllKSckpRTknJKUk5JyilJ
# DATA OSUppyTllKSckpRTknJKUk5JyilJOSUppyTllKSckpRTknJKUk5JyilJOSUppyTllKScktRzoyTVqjdafvuSSlLD4bA56L9ASlL5
# DATA leeddKTsSvFbXr3d+bTcKNc6Ha/WbJT9qk9/a16N/ml0Pfqar6F+2OnVm6t6UN2250P1qe7Vqp1JuebTPw31tSAERZVc7ffWCUHV
# DATA upIwlT8ix62lj+qW9FK92bKaXukgiShRXrgqbARhM1zJaKNd8/wOFbvp1er+pN4p1xpN9W0ln2GvN1ybz/qqfVWbXqPZHLWqtXdr
# DATA Dd9rdGqjpuaLszSwmg0/XJfkqsW2GpTTeu1H3cak6vnNMv1T60x8eg01Swefy36Hvqz+UHhpp9Oq+/0tL72I1JH0EC11JJ3Nkjrq
# DATA Vds1f5CXOhry/2ypI/oaDKs5qaNhbTDs1TKpo3aPqiowUkeDoN/sNjOpo06jWa01r13qiHeYlBl62FpCKrP52WcNntCT/1I3tycD
# DATA tqaRzAy2ifyw58revIP6UC4I1zJBOFl6WxUostJeDcizh5Vtc/RQ+HBXcSKNNPxiAt4F/PWWx7Y7740iRFYL2rFATyD05vIUGreN
# DATA Vm2rps3Xz+biOCUhpyTklISckpBTEnJKQk5JyCkJOSUhpyTklIScktBLryQ0VDpCfPSKClw6uTv8rlwaLQeyegixHwI3pdT8lAaM
# DATA KPnq0lxdhjQiq8tafegtpMsKQsNbVENHrA/0EeVQLp7khYjU7w8oef45Xfvz21OQIgEs0Pv4vuXa+z6M58FYzvfxXe8G81GF4wZ7
# DATA w1snt9JbS3WzrTOUnWRxR6XdUen8UWnrXJM7MO0OTG+m8nsODlLjTOowM/Ng6QX4PUdvPmfmE7FntIChCIfdlPAzaPPG4/hk+1nf
# DATA SfSIjx/Pkjge6vPH4Bk3HZX8L7aiLJIwfQpuc/KIyRJFmVOVoHz6uOV9L13MMKiGA9Wjo9QoHxGyUcJGCTk8WCfo9MbRHIs4MU0e
# DATA UmbCFiGTfrKY9A7BDRNN+Tx2ag5VDxHsPebzux8hhJtjMEmY010YtNN+HPMT/cUMNNtyrnkbg/brwBDJUvbReeyisqINQbIOFkAk
# DATA ya06DcNBqoczKW86TwQuUzuO4vGAz7oi51RYmgMzHThaZYjfjijL4yUThZtqM20nzDpMk45T6ZoVncuAidw4nqPodKkXn4y9YJzG
# DATA fDB4K0X4W2Te3HXk2Da9NUysxmPC5h6jTa4ufXOU6lP0J7BFDM9M7jPG+V6M4xWPGdWzkbyPDSkh6NGjMZ/Mxdn4tOK9zmzNbLue
# DATA FqiBOVDmkSpKGwywEYjTMscQFat/MD+P1J1rjvN8Qo7E8ApiOyrOv3s4SoOXUdcJJvw6cnTcOooSvr+YS+NiW81MnQYWnnhz3htX
# DATA xpFS4YJZ/BQ09SyOkxpG84eSnsRXOEWChmO7SiJznjtIJpfjNX9NiKhRddT5L0xsjk541czmH6Dy0XhDBKdldLoGQvNM21IIj9AU
# DATA DES9jI/gGjjNDTMjg5qp6nsYZuHzroHi/D4P+wYrKTaJm2MC/+Yc5M4ScTMKN6PIzyiKJuWmFW5asfP0YeP04/qmFQ9QFZkcjmRH
# DATA Tymee27Am5AolUAaXebIl7d3dJ4spn7ADFjmQqbOUb2MIGl1s6xnFtqjW76vv3h73z4vs/aDJsO5i5mKZ2ddnhtNK8vdXRVUOd7I
# DATA CiXj+Q65VLdnEq/qew5SrWTNrsx6XiF1S9Yk6Ek/56KSO2RSP2hyaS5kuLbSPi+j/raMbhRClfkrvJXV015cNVTpalGaJzsynKVv
# DATA 0dhCvcM7MnPxktfqfNszdutNCFKnXr2h7jlBfJpm+TSRDo8SDJT8lJbMwvRbdLP4Rh6O+KviYZOZqRE5jZitNuqboQ5vDB/Jmome
# DATA MmAZDJN6pFWgMmN6Lmss0wS2qWiVydOyCoFJfzYtkdyp0wehZkHbQeX0m4O9nfqOw97bo/kOaH8jgfZFVXaeMREq7wDONsiuAlBb
# DATA hIZJBwMdwTZ8oVKEzSo0z5Q+9YWgFeT/XrGmUYHo9aoVjVaoctfqGe1AXmvto84obPEtBHFlHAxLRkGHUdYiHSmAVbBT7BSXllW7
# DATA xe+M6vfeSiKs22CXIkcR6RI06qNHwDAc/ZfzXKx2GOXhDk0gMQsM1y27KFZNITIVflJ1kIG3cCnIkwcwNC21IqoGtZjs2vl+gDUr
# DATA 5JzwXSHnQrtrFlUod7x+YfqEcIzqZRmlQYrjZNieba0WMX0qLz3hLOKWDKPb75hbPtY2jVn9l/P7ACtBaoFOT5/DPDlqkF/Y4yWT
# DATA sVn1ozwq8UmsQGARbHNG6WXr6vWl4e60lIMIuPWhw2NpB/3T6Renfzj9+uxnp19C9Of092e/YlEfqAf9jDV8PqPfoC7061XxoJWH
# DATA T/909ivIDf3s9M9nn51+fvo7+vGXrEH0VcmjT1+cflWmJ75E0h7f8zXdQ+8QaaGNYkKUOt7yOb2BbnSCQs8/ov4h+Mt4nZhHE6UW
# DATA tizJgiAuyUCrdqcm4RH0lzWdsyz8K3s1zj1h0uacyjSNxls1hF4fBcJqYFGGOx0hC12rIeGmlYTWtcv1qQnxhoBRPDM3fqQurNcU
# DATA GkbZMP1WNDeR4CtWExJRY8YLEiuyFH1edh2hXVrsytWE7nsivA4h8PJ80QtNy0sEP8Ie2oknO8Er3rsxWcDUCCFSIx6D7x2UHlgj
# DATA YA4PwLJAbXYJ8Hksmz4ShA8nrMcowToGXyLWCJLYonjQdpPcDGLW9LNnJR20vQhONMh5+ot4eq0TdEkH/3KEzm7KuV+Lb9/JtV/M
# DATA s1+/YxezXK2BbKPrzfWW6xAKykoGEi1KIF3N8xwRN2zW1Jv/dH4Xpux8yInlRHQDQgEm4t9Z3wRLYKy2oraE8lsmwZRKl5pyS2lN
# DATA 8iIzNJnREDad7yQbBHw1x0F+1AOlNExotMucfiTL/XphC8kwmRyLGBkFoCSUqjKSyEsRVC5Znj6GzE88FOlivIgM0XswR7EjjnhE
# DATA Q4961UNRQzmhgQJ7BtEHeYNBgrrTAVGnHuTUg5x60DWqB+3mU3YUNT8f894weL8Mdn9a6O60g5x2kNMOctpBTjvIaQc57SCnHeS0
# DATA g5x2kNMOctpBTjvIaQc57SCnHeS0g5x2kNMOctpBTjvIaQc57SCnHeS0g5x2kNMOctpBz412UFgdVof+JbWDap16v1l9gbSDVted
# DATA d9IPOjJF5l2Eea2ZQTMcDKubtGbu3elHCfC/CPv4UhAl7NNmkgamN6jVlMJQ7vZWtXHO7ZbOD6Xt0T0e/Vaudelvlf7tNr9P18e1
# DATA bpWutTy/1qBrrXK7W/Yb/qjRfdeHYFG7M2o3JrV6s9xojlrrctLwN2VcCRjdPsoZUMOvITP0hkm55lWPRaJnSzWGw163tV4iqbpi
# DATA npTnpl8dtRrVd1HqRrd53KhOGtVGuVGlT0UJom7Q7rXWJe1fXA1IbF6rAUn3sdSAqBj9dj2vBlRr1zuNrq0G5FcbneYgpwbkd5r1
# DATA VpCpAfWGg8ZgYNSAmvV2rxNmakDDYX/Y6V+3GpACJesDH7qsBaylPBE2rpW3oxCPbobbye4tCv+YidK6SZEOo2GuW2pUGqz/47P+
# DATA z+p6VCufKQ1urGFasAsXhGo8SMpHmBpDz6I6CI9K1tq7/dnzu7NHpW/Vq812q8dhv/3S5pS6F0xKZzmdhf2LqhJpzIvo4Qqkslbk
# DATA Ni+Oq6VwiQmXU/phEh4MguThZu2hrIZLdtY3Y44C7BUbYuzklISckpBTEnJKQk5JyCkJOSUhpyTklISckpBTEnJKQi+tkpBS+vnQ
# DATA OtaVnefOn+MqyvCIbpCc8qY60upC2BGAbgR1nv6kwmI+r8cTJkBfOeTNx9uwlCRsVQEOqsRTdXxNE9LmD4pJH5WJnD5p4c44uzPO
# DATA uaM27qizO+p8yaPOG8kHr+cI9FsRc13wWVoOQRZPz+qj0M8b3cZN8HEr5wLTIXtVlOEo5V5/ch5Fs3nWDFjZFUPS3FnLzd20SZpr
# DATA tWqeprm5heqanR8oXdToxRfuCJY1LMpyT0ZwrR+6E/NgalNIt3i55wMa+5S8ENvJnduxIglc80SLq4t8i3fbmyfhQ+aKPPexJr/I
# DATA hgETABqmT84/e1tKswNR9ZvaPmGyHkz2xWWpfjcM0gVIo3Gwth8kGUH1g7lQ8tFIEsdzuUGONYPWJzgC2TPiUSfksyreD9m5jcNj
# DATA MhoMgBhUJypt7sZKnCZODPFQEhOcrHgf8AKAQCN5gPkWFbEfuZMlGpoaIprn6KshppU7ti/nSL1kgTPeOHId4IA9OByNPwd/ICE2
# DATA sllu/JRmZ4t0Fgr/ITNmB9PFEI44wVxKEoQu0iAaDnFl0WM+9Qh+mhJj2Z11WE+REFAR5jsTXH9Tzvk6emsHXy346vDqS4FXL8pt
# DATA /Ywpe3hdO1uA3c5tfZ+8EYNGBpCMY9OMioJ1FNItHNc3TfbzQvBdXAet9apdXzm19VpOp8vSW2eL/hqOCaJQ2CeEsijbXEZqzfBn
# DATA SZBGBDV5KYheV/FeE94gmiUJWU0YTAFRPgKJkNC9pHBuLDMqCo5sboBRhLoiTfxMGC4mzEOg7iG9QSuGXMxwfqCJWAyrkwmHv1yM
# DATA J7macWDIgaHCmOqieS6alx87N6KoZ0xoyHrAEC6Ox2Ph2S8Kdqt+EqQZhV/Fe0t0uhklraPny3H5zZK4Hw6gxi1UdHHy6SKUWM7T
# DATA 6HPfj4yos1HjnZMH1ZqAk2guUtPiST3mcuEcLLiTHwWLI/KaH5Ab1mqBJU5AYIks9yh5BwwYwXCIoBiHSrKQp/HTb0/h7+eiX7tQ
# DATA ahHhpBcOQII2CHsJeWRRRWYXyiSA2KG0VcpavH9GzyhywAGZAuKgzCmooEGq0QWY4xCvSSRYqsinCQMMxmEvSCreO8BPyCYZKVVu
# DATA oITABgEGGEgi9MZCvDZiYrx1RIb8MbVYCyUkm0L1+lNq+GgInrdJiLW/qL9VjHzErNZsPNM5IjgcRTZF/giiHPFw6B2Ry9JFlH2S
# DATA 3nhBldoPwNjIdgx59eAkWEpgSudTtWGqwzpcfewHKBmVc6qXVBi4EV9iFu5DRWsIKsyETxYowzXmnBPWmMN+WG/E61EGwo1RZ1Vq
# DATA 9jTiW0ATzvrgGVE1CKdMzyIYE1PhIyiTMP1TNKafSzoOxQXIxHb6QZIsmbnxPtVZwHE7lZAozIt4nNbxOQ6Yki+rpPfCiEslcWLF
# DATA fomQ3FEcD6xwu7w1po5G3nAofS3fhJcT+0ZfXjLrI40xr15Y7Bt5u2qxb8HlkXRwxV8YTSEcHw6uQfT7NWjeK7pQtXXkGjS+Pyqw
# DATA kF7Lm1jc+x10DRljyK/JtpxUFHOu9m18Cugjo5KIFaJZECXeQ0SLg9XSXaei+DdjqmOJy8RBMjhCbN2Wl/l/lYzM1yzqAnWYL7zT
# DATA L0//9eyzs1+t6sn8C933+9PfiuQL38XKL1CF+fr0j/Txc9aS+bLkGX2ZL0//cPo55Gq+xE9l/dSXHn39XCdFt9ELf372CyUuQ/k4
# DATA +3uPNWZ+C20aqNA4UZkXQKZxqjW7VmJxszCGBLTy3HMhmH5dz9ck7nHE27bh5JRoGHP3Mr1wptxlHB9lT7vCxXSwVWXmPt+Svdlp
# DATA zORmc2ZkuGmVmdV2uT6NGS6guet7IBKnuh4Pi/cNwP1sBL2w33eeBMurlJahPpASxk6EwJxmGkBjPBNDQzhxme1NdeWqMmYQGkQE
# DATA 4/nEnkAdgq94CiT30SOP7cL7gLcHSNj2CPsj120qF+1DcLRrpm+02TScM6c59n6QD09XNGS2Wd5mnLLSh56Vfsy27Dv1GOfSn8ql
# DATA azmZS3nylyMme3Ne/Bqc+E4+fEcXft0eXGyxWOxs2+Qz7DHXISlTLGimLGM4J7KcU22GgZKYQfiN6QYQ6ZpSk6ayWotiGP0McauQ
# DATA njiOEpaLQWNpWRkqeZDiIo6MG0VhrIaKY72AiMwSaItju5LikWwzwzSBPvbGEnE7SkI+DyDVrre6qdg6eX9QIfD3c/VIDuH/uUoS
# DATA CzPkZUbCxInFOLEYJxZzjWIx5/iM3SThz0W2NwrPL6VT/VTg3OnDOH0Ypw/j9GGcPozTh3H6ME4fxunDOH0Ypw/j9GGcPozTh3H6
# DATA ME4fxunDOH0Ypw/j9GGcPozTh3H6ME4fxunDOH0Ypw/j9GGeG32YVrvRa1QvqQ8zHA79wfAF0ocprjnvpA5jV0u96tWa7VG9XT/2
# DATA u43v0/d8jfTa7XZjsFqdTd+rdapUoe1jv9H6Pn3PP0e22ekpXRZuS2krabil6LD4OV6JRjffxo1GISO9sNsuJuj79csmOKh2/XZr
# DATA JcGOf7U5rDdqV5vDhpjO1eXQbhRqyyuoQ6tRLpjghla2GuVKcmg3ypXk0G6UK8mh3Sh1SfzqesoFEzy/p1xJDu1GuZIc2o1yJTnM
# DATA NUqzcbU95YIJnt9TriSHuUa5ihzmGuUqctj0rb7czbdyrV5IUV1IVO0XnX8rrBekuFrdRtBYK5a2TnSs2axbomOSfmIkwSyQolNd
# DATA 0U/zm0+XQLPTtRJodi+eQK4I3dZTFmG3BC6iZyYYTeuZCdyz9MyCRqtRD/N6ZkP+n61nRl+74TCnZxZ2BkFvkOmZtXutVrNl9MwG
# DATA rX4t6GR6Zp1+I/CvXc9MRT3UhgYzE5JgPGFJDlBY0Qu9SG3mZx1eqVyz6J9Puahj9r2QQGwUlCQnhb0oa5KzA5G8yJNPXa37np8N
# DATA M31Zv0tO306T46Nwt6Wi5i6L01aqxVVnO2aibSQfdvZlIr+yelirW4vE6t6an4/CaHPlPZajYBCf8EIMVtyqnrY5q267HLDgWbGZ
# DATA zW3YT6cnsaq2q5s10Ow6PSeiYdVWwSZ5suw7ITQnhOaE0JwQmhNCc0JoTgjNCaE5ITQnhOaE0JwQ2ssthPZYWXdEDXdXSZnhMxW6
# DATA xEVSF3F0DxUhtwvr5l0a2Mhm9mBa0d3qYXSHnziMbt3af4yLfNthNNw7iaaErgiHLWfz+FWA+A8gijH5Eaez/1j3oNldFlpjIZC9
# DATA ht9tdFttv9u6zVna/y7/UVno3QUG/CHN3uu+DLy1/cNB/FjeUXzFXm//8AnTZu71flz95N5detf+oVC+4cK3OelbtcMnIYF1xQVn
# DATA 5UX03zjBPZWPfbpbsY/OFuT11LD3RLIH47irfv5JHE33eLSiGoQ+HDrDLfWjLNDu7QWlHjVHcKtXIvSYIXlV2nF0dyOaHUdomHFk
# DATA G+Rd6R7UbvQmKRvNHPFaxvgyI8ABcvT7GbYSTAd742j/UOoo/zuvStPEXQ3F92rV/fwNcMEqP6/j3oqcniZje6Il68zRT8es4phV
# DATA VplVzGFgx67i2FUuyK6ykRT7GlhXPgAdl2YAGcfM98GcXYZ45dkSed2EOh1DAboqkSAvHnJhzpGlUw9lI5L6nmOTXVGkq1mCdC1b
# DATA jq62RYyO4QtMHx8w/0BTFMTo1D2ZGJ1+aEUjriVJPRKItFlLjn3Sm4iun3dnTdiACYGedyMz7H54Eo5pED3nXr+q7p0SBC7cu7t0
# DATA HZs3ejm36AurWvdXWqNB/FFK6CEcGKo9Q69DIMvQ4gh8L1LtsJLcbrQ9TGLjpfEigZbvUORUwL8tqBEcDpk+nUQtCCROFY0PFXHp
# DATA qUP3hiyG3rnCFjOq37P5f6hMdWqYsW4URmR2bVobdVULjHdSm/smMIZkvsSBTgc6V0Fnhi4c6nSoMz0XTz4zrr8HLDXEmeQQNyRH
# DATA Yf4GdBpBsknUT2KLAm/BCFXx3wXUu6Z9qFusct8Zp5j1KOUMtUgJU8n148kkTPqR9oGMXJMQKy3YuLAz9x+XbHbvgUSrekvEzELs
# DATA MoEbNQJKov1LzhR7Kdbwb6nzbqsQVYVnYYn8SYFThTn0jxkAMlf44DOk00JOR+VPlhuEcFBnfi32NDFf6ASpz3nkad1hBkr7qRVg
# DATA h6Ap+gK0puS+aBsO1OD8DQZwm+7qx1DcoO5yzDe/nn3d/AwbEe5+Hx+2oEtxzBrhSQjVhiRwElvgXa6FsedDOrQ62plJOtCgZLQ7
# DATA OGItqzuqLu26KMgB8W4Y088lGMzWlCz4dv8/P/u/WqYUxWyrmlVQTFFVkoEk86WAMcJ37JmgyaORJDshmvaVgbsGPF/07g8GoMaj
# DATA p0ULqI/ORtbPE0XWT4b2Ch5k+CfekRVRtGIysCm9peK9FkwzVcDpQCal8tNbUITBS+pVcrJGJUgfO7lUvRas5xLV29hcvTlblFoG
# DATA XhYMTwWZB2Ndz/dZT4acxKwktaYn1lxrATYBzKNJaIuyzcYLnj3T/HIhiJ4VkFRE37sfTVBXQ0Jr6QhiVQy9canm4+ssThmiV7w3
# DATA Ib6I1wyitL9I0UCckixKXkUtm/520frdXLeq5+paxYhPQ+8cH3SdvoG9PYFX/4/f1KGVNKA6weLBFHrmJ5APIttaUN1RW8gUP/Vq
# DATA 1KBdBC1k/aUf0hyk4r1PQzZNve+LYYv5QgGKdZL4vKKH8Mah95p9B84QSriEZ9Jqk1fF+z59DdmQqf2vzJAvXcXbR4hcNX9EjpYm
# DATA GZREouvYwNkhdfyy8DllWmDgDiT7gjHNpA5lxSeVsUDuhpEiThMo6XFMCOXB98BdipOBKfOWBiaRYKpFqUryMvoNSyiSN670o0go
# DATA T6FHdhzF1EPUw4GMPM/H4NG60ODx14uIVz6189aNIBVM9ks+DobNBsgYSAMjmQ6h2r10HM2oPrlz8NgCoTOe3vSY31RHBMGgCq8u
# DATA TKw8NHlH4VyajqsQC4lpPAlx4WgR8sCBp6OpTFRoXJpfyfBx/c7vdfZL0ESKjGmbYVHCGvOTWAZkqVqMxqlIaApRchgl5N1OkIq2
# DATA Y6axjQzDL03X0fUT1fMJCzKrM95JQxNOK9Jofawmd5Q2npjEWMjluQNGCpadkOEFmLVYuXm4IsvGNlwxV6Sy7lEHUwu8mkhY/LdA
# DATA RQu+UncbcceTRqmcp/X0TQi5ZLMtF3JxIZc1CgouyvLNj7JsDKA8V4oKuaMCq55ybGsteONojiPOzITCkphQsVTehEMw2YN8noQr
# DATA 9llLMDzPXOXn6SdZBz9kVZKPvty7QwNpsb/po++543UdOctnncuXC8FYhsOinMTKkXTpv/0Y1iFvW077OiuK5TGLu9lk9twea4Q5
# DATA rOf4C5dHrcSM/HsPGJMbE4EIcjBdmlWr78cnkENeKtt51eMLC0SnCFW96r1O94c0mAIMAYRkSPhVTMKiCRvcND2R2cMcG+08Xjpm
# DATA /v1IKbpqbSqI0QaEzaCPC+4yAl69+FG4oheVt5a3IhbM5AAkVceiP6dCSrO/DEtOts5lzHrctsrlP7Ms5f+C5OTZrz0oUp7+7vSr
# DATA 089XFS4Ld/45E7zE/SXv7Gd07Uv679enX3lnvzz7+ekXeAL3fonb/yASmHT716e/O/tvEK/06MNndNsf5VanY/kCQDYv5bh/og4g
# DATA mrEehebJOY8EFU92y3vpQiassiGfdWvlQe7A8BnsTDgiMJVp1BATVu5wiJNhaWHEm+e3qFi+JjRgIpXhJCzzEE46/U0LWBaa5PrU
# DATA K4EDjq3hXhkeq6DLT8UnlAmaJz5QJgkTnCIidqWClrxbYhSkHK+B9I8KlCsE40Qtd23BK5e3vA9ceiRYxWhHl3jYHCDApgWCzJgl
# DATA QPuNaDiM+tiQj23LsuMm1Brg+tZpSGnQz4mE+1cULXeywc2wJN+7npWu5U6FcAKXztc/ha/X8pYXd/EvSYTmhtz7VXv3nZz7hX37
# DATA jbl2MctcNWQyl8+s31yHyGWujJiSB/mCYVupFADJTmZzcYWzBEMPdOpGQS/ihb95qluNnjg6wgLLQzKDVObxZMdqmRvTbfHMxgOP
# DATA IzJILH+Jwl8Kxr9kV4lLVKPRBMS0gfI/pqEeZ9iwBqKkHXXuedvriqyksqRyDizIghDnkilSkArqEBWAlc+0PAuTMqM6aoHFhEfZ
# DATA Qwsm4EZkuUyAbSNscBqYTgPTaWBeiwbmzg5mp5nMBfDwzUH7yyD7KwL2ThzTiWM6cUwnjunEMZ04phPHdOKYThzTiWM6cUwnjunE
# DATA MZ04phPHdOKYThzTiWM6cUwnjunEMZ04phPHdOKYThzTiWM6cUwnjvnciGP6rXrImluXFMfsht0XSBwzt/K8kzKmJfVWa2Yqi/W8
# DATA qli7UOF1+V1qPC9Z1ui0qu01FQ7ZzZY/ajQm5UbDq3VGInVmCY8V1cgy4bH6iuhb1cprQVJtJa/V1qa89nqtTjNYyavvU147ravK
# DATA a9fKa7uzNa9KzG5tXhu9Dv+az2u9VvV8st+ryWu9cyU20O53WkFtJa+N6lXaQKN9JTYwaAeD1qq9NrpXaQPN1pXYQLvV6bV7K3lt
# DATA dp7eBqzkKLVGqz1q1avHtdb3OwV5XBpQ+83LidjRWKpF7GRYtkTsGi0aNjo7iNgNhs28iF0jbAyqmYhds91qtptGxK7f6Ye9fiZi
# DATA V+82O23/2kXssIeqLKsb2rs2LP06S62uw5gzu/9iunTFoGs9W2ptSdCVU+ZzKrvFUlvbYql6Tpgluroqo2LNepqBiYKacnWbK+pw
# DATA iKlhwUn+U+ffjS5cNCWb8jqiDCfG0Mir0ymrWaeydznFOFkxUIu4a5vAhPaK8YKNYnNWC2zBpqsW4/TlnL6c05dz+nJOX87pyzl9
# DATA Oacv5/TlnL6c05dz+nJOX87oyzF7o5KS45gnFfq78pUP79HX2/pXEZpjsPnxK2+q438DcxISh/VYyYw12fphNN7j1FlZTfgz08rH
# DATA 9L/p/Tluk2TVD0qATX1jcRid7oAm3B6f4FmT+O1iKpyM9WjKHsHInTkeRHfQfvNBe3fA/ht8wP6i7IfPzcH7LLC1nQ2RSd74NOuU
# DATA PBQhCxAsj+j7Ni7EZ3tO/wU7sXoe+04WqLwObsQCC8EVEyMWeRzOYUW8rwR6mAyBapX6UMqJGWqh9xeIxvAOBu9oAVGwXsjaYIHF
# DATA +g3eA5qsw097b9HVGCT3mv1QaKJYokGxK5DdxprAWU6Us6kr8gZUP58pxzn0nhgEnobNhY9mMq1QLNNF1sOtTEqFLofotS1+wazb
# DATA D2LydCN1Wl02v2ry7fcC0C0amv4kPAkSHKhXhKInwViO5gfKQL0xCsI6CRxAj4JEiCkk8/nz0POASVJ/sJijSOYQdJGjfDWPupaN
# DATA asNUWoJVbHiAwCYMD18GYWCo1IOUWRoUsVbA8jR8Wj2ab8ne21C9uUDmMIqYjFlEGtqQQICZUuMHiRIwiMep0mM0ajqcTPLQO8Eo
# DATA xPnFafstmXxfXrOmEl+iE+t2Kg4jO4xcxMgFq3K0VI6W6jLoeCMavza6qu9F3AcYJASK6Ekz2FCNPbS4q26YE/EmxIEluMMiOECP
# DATA SYiaA0vldnlg/ZgZncyFTOG2UT1PIrheFSC7g0qwRJ0g2WsCTHyJQ0J4+TkZ1s+bDJsLWYab6zMseVRZrhWzXN2cZw6N2aYL09rj
# DATA F9+WyNT+udWcV2HW37M8+2vz3LxslnXAjG54d33M7ZwcZwmYTFuXrLpem20r18p8dKabuTxvFER+bRGNB5ZHw2jx4uoivytuWLx7
# DATA MOOjN7yAredSRjiZRy8+JaLYoaT4I3oohB7XfW8YnnBImwPHcxNRBQ/WGiL5o4SJ6oz/n4bHWvPKUID9UI3reiiE4FoAWXTsn2VA
# DATA XvH+hpDCgOc9NDJawyzB/gF2BgnrmtbIlFC2DKTcWahE8maGHpjS0TRDdOCi+aYp2zcYhNve1YFwB8JXAtUraMvhcIfDt8Hq54c2
# DATA Vjk73Q04Boa+YLPAQ26HfJXphceZq1MUpaWMxZRdjSE4BV8n9lbB6yDxmVB2wr2qICL63FAEUdJFJDIzchhkE+fqpdWTs5dyxwYF
# DATA fg9GoWcR5J0HTj95F/3kKcdQ8YREUzffKeFkmULg0xblZB1WtIJ/ULF9/hWUs9q4oIzkh5slJHW9iojk/VzkHiFtMhmI0iYhmqkg
# DATA mJqER1RjJj7LcViRxKL/DDF3VuyzZJEp30i3TecRTZhlBYLnyhXv9SBJliBljaf58HgSsGYjo9Z5slRRYiZlxR7IRDKGmHk81XFy
# DATA NXmwO2m2+qO7SLa6ZPZAipffUnxTv5pFkS7wZl/umAE0Ts1M5Km0QjNTvmAzv7m5mXWnUM1sgv7ZkozsteARQzf0OxhiAXIC0WRN
# DATA CLHrVY7UkqwXLgBhiualF0k8Hccn46VQQifMbIzBFb7ILPVQm/MGPgyQIzMqPlUTbi/ajTVibpS5YDt+sEXMOBuvdI8V6RFFkZyE
# DATA 0GIllzMdKDJwbkmtBJb100EU0CxwwgB1GM6X5E8XqONIBa8C3ZOV3JiZzPOiC3nXTB8tNUs45HwfYUbKMTeOgGGBMBLBtafum9sK
# DATA emPteukx+MHOYzAZ7JxuEXXd0Juy9nb6cLky/mptG2lWoBohmmaQMQonUTpj7mvvHR4xA44SjIPkCLTSYGacplqn/iROZHyVviKD
# DATA 6zCARDLCAlfSL9eX6vkfVr+/87CqfBfhK9Dro6iBclSDQCtYmy4p694YLmMNFgWHItrCp+NAjoOmVPrW0dEUoR6ZiGqEicAKU4MD
# DATA dCazhPnqadSVZuZ8XEXf26FgL8TQ+saFhlZN6w5gMkiCE3QQ3p0wjobWQrUKruk7FHoIA2wLpcoB7b3gHRvPYEbDjaUhT38xr3gc
# DATA 8jNr2Wp7QD8JZqhzPhKq91PoCNnTtevWEl6qRW9WwPupIrTf/JhiJoHZD8nbR/00L4H5xdlnp5+f/vH0y7Nf0uefQc8SspV/pD8/
# DATA g47l2Wf64jpZzK9P/0D//+L0q7N/YLnLs79jUcw/iiQmJ/07uvJL1s/8ipUzvbNfnP09BDTPfsHqmJT26R/O/pGS+AX9/TW9k1LA
# DATA TT+jH35PP9M9/0ov+fL0T2e/cjKZL0SgFNvSMFypYVFZHiedHkgsil1Yj6YHJf5+hM3uiKL2IVmnhFqOA45cBWaKYGKugYcoXH9U
# DATA 8d58NBsDvtBgisZCrhWgydiBt+pnvj4m/yU9EflzCpp2DFWPGTetoLnSKNenoclGae7C1kJeU1cRwBXFTTLtKDa3P+CvHki7FmOQ
# DATA hF2lgGaUSlYQPZSdjSHO/AbQD1qGc6eeuUvbXYNyJq+S8mp5NMFUF6kZA1DD0zzkI2p92DEf6/feDYN0oZZvqcYWEIVidQW0HI2V
# DATA Jvacss6QN4/GoQpZJxwvJ4A0WIxX5TR3M8nNSKfY156VouZu5XCSmg4XXAcu0Fqbl4EDL8Vy6o1BgatHAjsBgQvhgJuDAWKXhVqw
# DATA 5Taftz51HTqcheJzoRGmZu1Ck5mi+KZmKM4q5xhBjLHS47QP0nBt8dKzYf7LBPj021AZEsvR8pXpw3DeR9x7VznOzONbiIEyl2bu
# DATA fyI4YYB9eWCNAkMN5deTFPlkTQ4P8MI35S0elFUcH/08TXkfmcd7uASL6KAieSUUV+JRSq2TN0pw2Cowy2hOetNJbzrpzWuR3tzJ
# DATA 1+w0BboIaL7JKcBlZgBXNQFw0ptOetNJbzrpTSe96aQ3nfSmk9500ptOetNJbzrpTSe96aQ3nfSmk9500ptOetNJbzrpTSe96aQ3
# DATA nfSmk9500ptOetNJbzrpzedGerPebAxa/mWlN1vD9rDzAklvFhafdxLfpNQjcoteX2jGulyX/aWoG3azivUbwkPFv/itvH5hdzAM
# DATA O6u1DE1Avz6q+c1Pyx2vWfP8mlerdvlPvVnuNDzCx+Vuvdwst7vlmt/y/G657Xu1Nn2p5xuj1ek0u6G8I59nv+Fneab3ZXlu+VmW
# DATA RVnUMoxmvRWuSlm2u16t2R51OuNyrUrZa3/apcy26mWffmh1yrVap9wuN5vlWqNbsJZa2A9rBc3DXisYBv46zcPGuqI0JPd9leO2
# DATA JcLYsIqSt/FBp9/vrVFkrHW8ut/5tNMqN6gk9a5XpTJ1vJpf/bRMbVFvUAlrXkFaMQjbjdbavDU77SxvlLBVzV3LMqp5tchao99o
# DATA XUKpkbueVmqUXmwpNVJe+t1dlBpzV6DU6IedcGApNQatQXuQKTW2B/4gsJQaa81+p37tSo3Y217eBmnI4VoxLsHG5iGNZGxRQpRy
# DATA WCvMiBudb3v4l6CGx3AjS0L7W2uJUX5lOLlj1N+38rd2LsEpglDYjvlXcTfPQTQ0PbQAeC4Uqtr9YsKKEv7KRCELddKkOqF/6/Jv
# DATA brWq0TSyke3mt9cqPApYpDLLnC9bLrUWsNZLOG6UajzXGDSeXG8FUim+3Xw7p1NoGp7FFiZDTgfS6UA6HUinA+l0IJ0OpNOBdDqQ
# DATA TgfS6UA6HUinA+l0IIcBOvfdWln0FGXTMcQfCc1oyccH+rz7SajimSz3uKfkInEBT0hSMNW3sNFvr8aSjP2JaD/mElFzVSsVuXJ+
# DATA MkIiC/JkdZxejtp7syjsh/o0Is7IIX7YQ3vkdSCzkzfudLg7Hb7z6fDiES13UNwdFN/Ou/3cHCB/ED2SLlQi/zRdYsk/kkOWtvCN
# DATA OfJokaaiy4zlUCeefbh66hlHQXnkVWenh0hFTmamwTi8IH22YbWU0CN3cbo5niA0ap/zdszZuzBn844SNkV82Hwfxkvc9iP6u4Uz
# DATA m5ziXOQP35ePLwJftqmDC5JEvraZJFLVphBEvoZTnEMc64ZTyvggsVnGI+ROpoLz4DidD11WmvIsQeA5joZygjmeswpEyq4JISgk
# DATA 4w1DsqMxABFNWGI5eMwl0YooT8OdedkqeX3HKnlTc4KST9YV8lowBq8Ac/Vydqkz8QVz5lqWcJhW1BsiukxPo6Z4gYTnddCcI9eM
# DATA P9QFCf1FcjIfiU2vomJ0P7hgvfxoc71Ij1KWshgwMslsZBokNCf1pjSn9TDOsDAoqFuxIAGagUz8B4iGTSqcikIZCAlS1hGhzzOM
# DATA 98dLDW6eoY381x1t5P14wRwWP1kcZfWh2aZnmn06ngyxaQQyDTQIzDC9QodgNSMlYzQgqEHOrE8VNx7FC5x4q3gfYkLA3ArMlCC4
# DATA 7mgc/NQQdTwl+2w2FF6wft7fwj2rB1WpIZpfezN9SWro/SQ+hg1QmWl2cxQa6VjeJEdGEyz6YOG4P/UWUxRXjzAgCGZBVMgyjcG8
# DATA D6poXlx+hv3mgx37DRu1Ym6xJGuZkWESL8A+vgBTxVjAQ8JnZBHvhyrWYKBHFjAtRzKUMiyziXgDMRcar4v1cbNUti8LQ0MGs90k
# DATA 3E3Cd56Euxn3N3zGvXEy/VxTtvE+FrOjRVRZeVfLvTvUoYstrPdforhmW11HtlJam0PlQjDmb0X6s5V9kWIw/Rg7h+Rly2lf50Sd
# DATA NL73g5VtlXqSv8ouZz3GX7g0Of8+zil7QXyCtV6YcWxA5kkTeB1fyB7io9Psbp5T3roXic5pR2Jbz2ypEvPNAQezgWoLUPvP3/yT
# DATA hhH8ypEvVHaCIL15OB7z1EUJTQij1/eAP1PvSFBWMGe1iAFY2GjGMlpMerq5Ai8ZLeejiUKzDFh5bnAUyc+C/JiMDNNmkJpZnF8e
# DATA 73kESZeiRi5RbSVhRjhn2AD1CrTIDGXSFSdBssKpm29QFjUywJEVq15CWi0rGYfaHGrbGbWt2JtbO3FrJ5dAbBvB4XWS77JA01Dx
# DATA 6DOZO+qaF+JzHLzPnhB+GxDAOT/PXmtZWToRrMjYcpC7llvTkKV+uvwWjb989puveHv9yXlC9/pRM5yZC2aFQQ6IFCXja3mhe1sy
# DATA vlqpbV5/URsK7MzKpV1yax422c2umPx2rzK7auMF/f6u5v+dx/OcSex9+7xsm0RMtrMr51Rz1cp3fWu2FXw1C2ayK5VXucTkQ97i
# DATA YbpCaklEwcLu3ZEzwSrPanuyHVTLLsn4E4lU1Yx8twKxtyWJpxR/EmzFUlrZEGCzUv8wNftL0PkMuH1XgqmGqZklh09G0TjMxokI
# DATA bLVz7NVJmPLWrHRQbw4z8mamB1YrnIC4snFFtr4R1C2YgN5p5Q2UVJ8ZDTR3MIZUa+yhUi0mdD+2B2fpMJ90P5iCO3hGBYhwTjFI
# DATA ZrzQy5FjSJEjXHkyCgXAZwMXSgaiaR7XeGGLQEfFU2J2KKEhmk4XMxp6FH9wnlz6Ntf7y4KeLREunqPzHMLW4foNa3B9cfZz0buC
# DATA ctbXp/+qpLkgzgUtrs9XFbj+hW77EgJdIq11+m9WOvSJBbb+QPdoka0/nf3q9H8bla7Tz+nGL/ldvzv7b6zQhZMO3ulvT784/Tcy
# DATA mmDsBLdeCPzP4N7augGpwCSGvOsE4wTbm8ExrNSagp6chiRm76ORcSqs3yfMGy5LF5p2u6R0Q4/Q2UdBD+OUzNaFDZttBmTnvRAz
# DATA hG1iWx/RXSZDTmorB/2zkeGm1bYKrXJ9Wlui9m30n3hLtvVW686fpNTc+sa8gV2lxFYgwlZaXEEtEEphnLzWOc115dJa7wcEOvEz
# DATA 5bpZLVWrVfYaVAE0RFW898mBGNTDChY86RoFM6wF653/86B3iEyKHHVqRCjQXOEjcgQ4W1DU0DrX3DbDlHzneVbiWecWwOlmOfd+
# DATA 1e5da2Zd3Ku/HMG8G/ToV+3Qd/LnO7vzG/HmYo25otsxuuepD12HRlau4CzxkyrNdruYNOkOUrVoNsCiWQ/IPMBO4hIVNIKkD3Wa
# DATA iIowjqAlNR3o1w6DaIx4ZT+AVhFrC+WLBW8bmIqekIPTC8zRNJ2hSAiRUg/ZVS0rS5k5A1J5H+WfVZp4K/qIbA7hFbrIZ8r5tDnH
# DATA N6ZY4eM57IIVomaBBGDjAUtmCSxIzVlxKtGDJYG3R4iURYNAnWQPBRiGKfYhRukI65gBohp90V1BuaIhNiD2R+Ek8HjnO6twzdgX
# DATA OSktJ6XlpLSuUUrrXB+001RnR/h8c7OAy0wCrmAO4KSznHSWk85y0llOOstJZznpLCed5aSznHSWk85y0llOOstJZznpLCed5aSz
# DATA nHSWk85y0llOOstJZznpLCed5aSznHSWk85y0lnPjXSW32hUm5eWzmoM28P2CySdlVt13kk4iyuW89LlihNppmotR0fRqnXyFV7v
# DATA djfXeLXebawKOXV9lqRSSVniUu1qp9vtrROXqksi/ShhCir1spalLVXnfPKBuU5eTWrQrbdb655vNnd6vtvrtnrrnu80dnm+E/ba
# DATA Qa1YCRO/Ufd8v1Umw2522bz9Sb3WLNf8msfXynKtXKvVy7VGu9xue7VOzU6aN4wW5Lk6g86gu64GWS6sYPntrteo18jg8WqvOupW
# DATA C8mZultJrnsJCSzuQloCS3qjJYFVb7V6bf8yEljVsBsGlgSWTwm1Mwksf1AdNDIJLL/TqrW61y+BRTOhMv2+06Td98lX5uNWOU8j
# DATA Hk+n6PEBOaP7pDGcAp+6wDqBRIdW1iXiLcaPCyETywes3B0UYL+B4h0FxbMHtNcuzgPXzfl0lLDDUUJZHUSccM1iWytfiPxCgMwR
# DATA PXvio4Bc9oRxg2tW7IoyXGsjPtpQ8xGGTaJdJnissoO4sTX94u/n1FP+RS0Uh+OKua0nm583fvqc12yYwm2W9TIGvpMc1zbj3Tyt
# DATA LxjzOptcjM+dXHIWnM6X0/lyOl9O58vpfDmdL6fz5XS+nM6X0/lyOl9O5+sl0/mCLagT8uHg0Fb9mmPJlCsCpbsrth4vkn4IA2Gr
# DATA OoyGDDJVx7zXrALwzEcQK3gzSWLk8Q2FvNC9CPLQGJ0cyZhsXnu3AKatOQFD2BImFyVR/8K2Rm6HfdEcM4nQdxoqPn6FcY3Ac++t
# DATA 7Og/4ehlumYs2D98whj9cZYbbLUcRlOqDqVqxjSiivfh2Er+dQw+1F0RUi3hHOMkkDNU3Op4aw97lGl+yS+y8qcIdWmowUmo92KD
# DATA T70TnFlU6JN+4wySWXPt49ROWf9Iv7y6DXdwG1L7ZOW6m5Vs/3EuM0JGZfKgSRrVm3AaEPkQ1H/4xID5j18xiVeQN3qruXCLxiqo
# DATA sNE16u3ZMcjbcqOuDT57VCyvKq4xtq39hcu5rvF2S4Ymc3g9JcR4WepsTzB0f56Macr3t38rX7EZkL7uf+c78p0epTr9+JU3WeLh
# DATA lf3HG5C3At00FKbzB4zY96RRHcW9Y1O4FJuCY1H4ZrMoXJTd/pmyK5gArJRIyPosJvd5AHO7956m4eaS8kHWBagto80FeUOf3c+Y
# DATA BySXeGjbgw+43/I2LywKbXwqVx0CFqy+lz11GznVPIR8NHYjwb1RYlJUCNSrt5PbP3dkEy/A4Wr+7xUrJ+RJMa5aN6HINbJWNeGi
# DATA LFkfJZGCbtGUtRoJuwHMGJYswwPCzGUpEPAJiMwmC+FwWHKcumQI9MUYlfGwocBLpsJob3F6gOMgYEQfD+csrpSEHEZnBS4luMVA
# DATA 3+OFQeYbn4aPOMarmDXO1TH6ZpyTNyk4cOfA3U7grsCU4zizHGfWBVDdRuh4XVxabwthExm2msurIAKbeabsc9OMjTdBcq8iC7py
# DATA ddHv6J0YmnFc3wbWdImU4TIHy3IE61SR4zFHtFkAAWvF7N2+gxDTIcY0+XSgLihELd9K8ofD4uq2H9dKfqn+CTlFnaMNlPIqqEbv
# DATA eps/scnmJYjNLWZszR5aUQD2WbLhJPZ4K8kW4eGGAG/oHhbuXBEK3kgmb2JYmem8uDzymPIIvZTCSOsozhaG4GwmvaakKMz+a3Ac
# DATA PJAhVrGZQWFFh0HRTVQ9MN/byTTPhSasWQFEWuyQnOLHIocJ0jORSBovVSDUdHcwXAkBFz19gtNd7DqZc8oK/1U801zwiISRF/35
# DATA QqkwjaMJLvJGIxBWgSSO1S7A3ZXqrBQMIZuK2DA5m1pIa+VDp5hb6hV+EzpUcz5jOefTzn8zEGrmZhxEdRB1J4hqYxEHUB1A3Qo8
# DATA nzXZ63u5TjKFo5tHk0yU6YEskzIBaslSAZTSeW9qGkQQLOL4DlcX/Y6uMojZV4OXk9lCgyPKF7acTZeGD3JHBlfOrsmNKEGRFYDQ
# DATA UQABdVbq9yHzW2LwWBOtUyeO1yBV2aMAA+NPSh1IIRn9YwauzBWmnoDkfMjpqNzJnhszLG3WKjIbH1j0Rz7ncaV1hxkS7adWICN2
# DATA DsA7YmCU+6JtCBM9UseSN99l8diKjKP5uiXlMI2OuOxv8Kct2DWvDS47CWzAotTMN8HGXBtjd7V01ksIsOvauKAA++MnmxXYpWJF
# DATA gR2TuFBrpKug/VIrsX+ILaNU8mSRynYvtsApc6cqIl3MgaDMqVegI2zCCLCBwustCOgqxtSoX/HeiJhgdcFEu94kSnn2KHtdsF2J
# DATA VUR5E4hc497KK8OixAAJInpdovTZnlravmBBF6zg//yHP2yu4Zw1SkUzpWsSCvEv4qpRP5obyXv+JVNfYu5bAtXCpRrP9Kn7OVlb
# DATA wjy+OLw6jwSf3x/yoXCaG0x60dECuo8q9FvSw51IRYn6Y0Bgnyl8owH/JhP2q6jRS9rqJN3NVt8LJmIKoLLOqk6sBVMcMNjKPl9h
# DATA tQVP9TicQxJLdjeZpz2W8cDoxUIfS0jLilrXFMyA6BCE/ig7NHpSU6gNCqaDPHvz++sLGZ9onXHuqRSfLsJFqOvvHczgMGmjCXTG
# DATA xHwSRBzM4QvquHkIAeg3pEPymoQYTpoZKieMqh/iaAHXJ1XgFCEkTmguT0GmN4SKIrlKNNqVmJ4Z2i9YkW9vsT3lJKQOiyuU3jwJ
# DATA jslvnlAZdGV+oI4SjBRBdiBmmRCGCQepAgU0yk3nLByHtIBLZH5CHXlqRgY1qk5o1Eh5LhmB4tFaVs3E5eaRonMPaf6rWbiB/Z5p
# DATA vX64a71+yAp81nIVzjdmvVsthyXhEfaDywERKkiqXAa8TcZebyjPU45VZMgwHA65hu1xIOilTF5NMzQO78g9ypwxmgrqizDY/kR2
# DATA sxYqNA8SZM+iDRLMFakewrV6d6Ge2HGwRe36o4GoP4rBnxUgXkotqRvipVh4s2X0qCVCW0Hvn0+/Pvu70y9O//fpn85+Dd27s59B
# DATA Eo/++/Xpb89+JdJ4vzv9/Oyz0y/x9/RPp1+e/XpVUc9Oh7XyfsZqfHj267Nf4qnTr+gi6+2J9B79/aNHt3xx9g/03J/Pfg45PeSg
# DATA l4QnZSO999XZL+jvr/EzK+790UnrvQjRGrE0W29eppwPI/TSqWwLhmLDD01sRpjvAccIMQzA9MNIQdY38PtDvZ0kCfvRTGGudIHx
# DATA iHv7JGay/q1Keq9LvqwO5MT07CgNauemdfRW2+T6pPTEdLKVxA/ElITypHgzRiJrzTE8uRa1bN5RPVOHLqgqZMKIt03C6cLp6e3Q
# DATA ZlcuqSewnsdyHnoQZZa4WY8AhB7dBM/zMPZhNiyRucYnStRHK5wzz5pI//KhAzRaNJngjA7EhKixjRjxhexviwxwsVM9K4m98wvh
# DATA NPacn39KP68l9S7l3l+SBZgbce3X4Nl3cuwX8es349bFJIs1YEnrPcuucx1KesWi6kURCakGTDdZ8Iip7RKR/xWfWBJRLFmclTVW
# DATA YbI4DufxjJ8JUz7QHhNcmo/iQbqLTN4HqENZxirmiKoXEQLeuEvFn0TYYBITKsOeLXH0mbnQO4N0kUAYLGCCUapkjueXdNg+CdF/
# DATA uERLbhnhwRElQARWWKlOG0MajEXuq49gtdYzc2p4Tg3PqeFdoxreLt5jp7nKrmD3RnH7ZWD7VaB2p4rnVPGcKp5TxXOqeE4Vz6ni
# DATA OVU8p4rnVPGcKp5TxXOqeE4Vz6niOVU8p4rnVPGcKp5TxXOqeE4Vz6niOVU8p4rnVPGcKp5TxXtuVPGaLb9Xb19WFW847IaDF0gV
# DATA r7jyvJMwXk71rd61VOPq1bpRfau123nduGG/01V1QxmMyLOaJOpZEo1GNWsbX9T25PCU382l1274/Xp/paH8Zs3zfX/kt6vHtUbj
# DATA 03LL69bKtXrT6/r0p1ru4Eu5669puVVpvqZPqTWro0br03bba9fKDbKDWuMc1TmT2IpMnN9eWwEdS7mPMm8ZZ72ZVUA9995vNfp+
# DATA q15dyXK9VfVqzdqnZSprg6yl3K5Nmg3K+6dlv6uvXLoANf8SQnfcK7TQnXQwS+iu3ajXG40dhO4Gw1Ze6C4YdPuNTOiu3Wp2W00j
# DATA dDdo96s9S+iuXavXGu0bELpDlypvxxseuxfr1qI+3PdCGgWioCQJFxbzVqTi6rxgli2X5ZNWuGUlSKVraCUQWYj322mti8BfyKl6
# DATA HHurMnBSz6glsLVFN2HV1UwaWJ6XkFNpi3Td+q0CRUW7VZm1tTVjHJ9e/apuU4PbwQquC4o4aTcn7eak3Zy0m5N2c9JuTtrNSbs5
# DATA aTcn7eak3Zy020sm7WaLuUmx+cDWXRFSG+CU2yv735VvvOTIslxK8iyeB2O5Hz3q1rvBfFThmeQeX9y/RTWA46j0HhVEm4FjZjHj
# DATA 2/dy77gt3+jHlEeRefwWtuPt1exUPpLDZFYixXcWkuFnV46caQUxmQKaIx3uELU7RL3uEHXhmI87Tu2OU1/0OPUW4tvrOmYtvYBx
# DATA MPjaZZXVHLN+hkQeN6G6MFDHs5Vl4Ku3d7SvKG11t5tyACMjgFdPZWOT+p5pFuS1GCYRE9A1lWwDx/5l0QlbLHgtqlLbTHwr/hRU
# DATA zMatoRn+f/betseR48r39Gt9ipwZGF1lkWwmyeSDWtW6rbaeZiS5b3fb2ruWVkiSyWKqSSbFJKu6LAuQrTt3ZjDGGtgdYIGLuztY
# DATA 7AL7Zl9o7NG1LFuaF/sFqr7CfJI9/3MiIiP5VGQ9d3fI7m4ymRkZz3HiRMT/h0PVkv+nRFc/b+JrLpgI+/VlEW5aEa5sHl8eVEFp
# DATA 43hwNOnKKZFUD2W6vep7jgOxEEPfimHTjmA+eit5D/dVi4qMaNCzi3u4z1YeD2MM8MLkRB9IfqcHlU30IXwMP+WBDm0vJbNkXGCf
# DATA JrXSAbz+gyMPSpqoZDF4eWIUibde6FxS6/jcODVDFWKXgqAAYeb0dYCdBEaPCkkfB2f+BNfkKJ1i3Z2nVCzBNGSL2BIBwGlwVmDk
# DATA ZdQuTpJ5snZzxxYDgMmG3i9NhpHuiN6l2csBZkh9BmBw++5gd7BKEKKd9TWnAxqen4PFDhLrLNn1lqyzW59zu3VbKOy1ywPxgrm1
# DATA ELxo9A1ykoBM/UlZdFvxD9p8jBSmyFqG6rWrCj0jChyXgU1dUEC6aHLqEjWp5fDUzZQQ5+ofstqmKbCI9OsTpFUN66zanilI854e
# DATA PRGapQKn0vxUtsUizLO6RzlJl9DDRonZUNlnqGD0IY2UoYTApCblDRSFTn6TbzBGybwEN8f5IYu9SpQjymId43fMRC3mOSBFVfSM
# DATA pvGkwMrsHButyp6z0LTivY0PYIMUQZEVgCMYa6L9AAtz62P9CNAVFWvephR1dcTf0BJXXZrdIjaUBM69Ak/5Ct4RNsuKqhN6jGmy
# DATA H0HFquRZRnXCyqJDj0EFivqyKrr6hYsxfoEEbOw+yVmaztJcZmnmxinnMXUe09MM1OsXppQYpEpZcZIkQ1ap4waRyVMOBtJUlook
# DATA llQ9L4izoiCDEXTn0IywPs1UMPaseLJ6p9oVLyNuRwF7k60Epe4obVItN3KY6PnGjN2ECzgcYAODCGQ7KNgmUDCxuGzTatWdxs/N
# DATA dBf9ZfX9WqWTc1V9Xn23lvHMmx83HyOW5d+WHBf/Fb++GuWiC0NQLj8ZRdSZjNm1WMSRRW0ZYn3DD7x9eyWjUivTBeVG/CBSBDKa
# DATA gmCr3OCoQHY79v62qV708HWK8RIhYw9JijUPOdWRcg8BY+swTPuipaotdLo0GKQXwcG5kvx7fJhw/nVpnBrnc69azuderWnl3iNe
# DATA qEGyua9VmQTFUgCdpyxHKdKYcpf4hQcR8EXYrOupQ7giVHoBuZVrg9tnWLA6w6wGLXn2FvWpFLs3JzyVHcsEJsu3ylytqzYCK9+m
# DATA MKV4mYwNp3g0m2LIgWjpID+x4hGDYT1U82h2pSh4ZhJ2gB2NgxuQd/Ut8u4+qsBEZCWy9cFc9s1Vu2qlPJd9BZ5Ks4m6L0WR0jxV
# DATA lFJB7JPWiP3o3Ul4iK28emmA9WazpYHz5Jndh2+ZZe+tzq9sNFAIv+RJqK1rnUlvMqdCuBFA9wm98IBsDmOmk4X7hBreQKGduqw6
# DATA PEy6TPLz+lgH9h6KUDAzrXDFLJ+YVZmUBnrKddbkRYu+iGyzB7Ota1pldcZlA6NknHEM5A00nYePcFV5XUae36Qa1tV5FXrVOu8Z
# DATA ooqKbYHsQqDpknLEiO3GGHmua4m3P4sV34u5scp7w2Yjbzm/qQiv58UhkWG8evEUErM2x+v/Pv7m5NfH3x1/DcbWN97xvx7/7vib
# DATA 4/9+/DWjt75eBHb97/TTvxx/D8bWyd/jFk+QXMf/dvwn+unbk1+d/GMB4VCYFNZ39NsfvZO/w09FuuMb+v3X/KZvjr+jN3998gXj
# DATA wYDsUgSwX9PXP1KA9JNjdj0LLpUM6ocuc2jzgKQPSWP4QKlJalzgZNaZsvq9dCiUYdFU4IsHmP7FQ3FBSruFC7WH0+fgAEChhJ8C
# DATA h5E3ovJ2z47SyE/CwVqM1xtYGe+GRyamjuNl+1pUB3HVIK8lpXJ5JC9VC7Mlo0eqWg5iiufkaP5+qY365ndylfQiYV5wGaqYiBa+
# DATA 7MyPdLwc0GuzortwptejKAMdZCyICSCpussyVA4uOS9Fb4O9QCIjzFAFc4oYnp8jfC15b8ddPTum3k2m1+KcUildIHudXhlX2zOL
# DATA rey60F6np8KhvZw5cPHmgKZ9nc0KeCFWW67KArgMA2Cj8X/L4f9qRn+pmAu5YEG/blijugwO2ELyATXF2lDKnPf1KStwDYTqFSdh
# DATA Pp3vTNXWCN4CwSIhcTgxb9JBccplwQnFqVwHG5HBHrOvF/4gbMBJ4XqLJuGgoCw5GtDi7gzFF3W5GGGsTaiG8BpyN8M8cYS1KWB2
# DATA jMA8oEDF5QHnFLVxuGbiUZGymEHsHlkX03gUaUcVL58hdCxDw2wpiM1CLxY7xICgHCXMUcIcJezyKGEbDjkbzYE2NZ2vdhpwllnA
# DATA RUwCHCnMkcIcKcyRwhwpzJHCHCnMkcIcKcyRwhwpzJHCHCnMkcIcKcyRwhwpzJHCHCnMkcIcKcyRwhwpzJHCHCnMkcIcKcyRwm4M
# DATA KazWrnb55zORwhq9oNd+hkhhC0vPG6HC7HzxA6/qN/tBvTVHm6pT79iMltGmqk3JIS4jKYMaK1IKKcv3c0o982VX8e3Cq+fy37wz
# DATA F3rQ8i8x9FY9C7zWygUuqcoC96t1GwKWC7zVa7bbvfnA60HrwkPPgd5qwmITSJlfz0BvQTMXQBSEYbO60Czocc/3mwe1YFBpen7j
# DATA FALZ6jrROAOAjBubBpBJu80ByIKwVd8AQJa7AgBZ0O30yhmArN4JombZAMg6vU6lG1kAsqDWabUuHUCmG+ha+FTJDzSFLHe/GR31
# DATA AkGwCW0sH4TmjWX9uM6pBUem9WgbizJLntl0WaBUVxZIxXY8VEpL1oR9Nohyb855FMQywHM8fzHeJD8gOwEm1RKPZMV4JCVT5pdZ
# DATA liz0BQsvqNzRcy3qvf3MLpmLfpPtuWVctFarlaehYZV5NaUsV26FubJYY+3kb5zzPRj3ocOQOQyZw5A5DJnDkDkMmcOQOQyZw5A5
# DATA DJnDkDkM2QuGIUNdoFC6g6gQ8TJRd69cYKc7fxqT2R2lez//qACH6kG0xxZsAR3tA/y0hyp5x1RoPl0G62iys/tZ3NuRh3Y/00FT
# DATA C4UJEo46UWlEFupuUb3qjh38HVZ11gc3diR6u3fQFXx463F2jK0rOLHPrTkO9hHq90sp4tjHmvci/fQUJZWVPGhiPNlRvRX0iSX9
# DATA lIBR9+W9sdq9n/4Iht0dSh8Cf5V+2/2Mn94b3+EzGRQn+vEv+BrFY2lqcgk2WX/HZPgdqXWY0HOjz2oY5fmbSt+Z8l4h4fTJH6P8
# DATA 7D3GIan8+csJRZ8JHpQfcSLZJ7b8nc9Xv45Jb50oHuzsUFKLSPPubTZtAXlTWUIxoSSbekENiVNfYjfu7mdZhbEuS9zt+yjjbC5e
# DATA VoNULJGrkkNqLNj9LMswFB2KM6ZsjF9V5DyWdEM645df1jeXxjMyTT5TMX9F7sQpO7qvwBGhifUHOHX371/8kzrTCGxe/LK/S10M
# DATA RWIh+KK/uyZsHI+0w36I45K8/LEY+udZXfhc1RGeTOo2uViV1QN3crX/jtSzPcxgddWzbihUgnK+RU1mI5ESFkIfVwduZXThtXUG
# DATA btbm1VMTnCE97SkuX7u7sGp+lgNz/cy6JvEQKqtZe1CJQlR0kswccEm0+AxKPKD5kOlTdQ00j8lYsZuLNAV7GI9ourgsUKyk0UPR
# DATA XCY5ZozTmTijzoTTl3j+9SW2JcncBN0JXlnJ+evX42TewyF4EDkgvqoPTof7eNU0GSYTmpmtZcrcRNGKZ+cI92WQZhY1Ni4aNbNM
# DATA xOSMrBkvt0QkVZpX2O76ZS0NLJhNIydGL1O3QMBT6kkm8mELvT8hq6wgrifRskfkjeUtq3nJGLNIwPWE9dCfTaYs9RWr945p5B+J
# DATA fkKipD6MiP0aoY/TlEefoyP6uYbjTChnQm1oQs31r060y4l2WcPvSuPrJoh5vT6LwdTKy1YZKa+3RBfKbkoYecZRgoZ22E9yI5Qg
# DATA BPQAVvLuQcQGRceaOqHMhRV8LHpCzTEcxD0o3kB0G84HkZAaRVFXY8a25aeYiCrgg5LThrR6YYmSloOnbAJPGSZSdKx3rz6vA6JM
# DATA 2I0mEvjyefXd2O0j3Oz7/Gn1ndrcUXwh/vwsoFPs3NtSJb8Jw3G1Tn5WFjmWBXv1tDg+z4qykQ3j1ySZ7fezxvAJw95ZwkPjkmYj
# DATA Mh5ZiyrbMI32fJDErG3VYfPQ0yfoYTXOWGxuzPK9MDYpDvvR9CIoA+fIv2C7/PtxlD7x2NluoQWgjavgTia9LBknrvCUeYa26XAY
# DATA Dp5QXmn5QA4Pt80GwHQzqtGLRlwGLN6GUxBedzbR4ro0SF0M0yJrhtvCGSrr8y1r1ZJvr9MYL/v+mKkzi03tU7YV1bkoWilkiNWj
# DATA EVgWkpcsTSeLCamid0XptOT9DQMxok5/FH86i4yCIlVSmtCBlTDtY9rRD7kmIl+nquJeQG5m3dS2eXlKHdS9nuTkB1R3WAVRSzUb
# DATA DKnJJEojVyG2UBVq1CDhycLtPIEU5Jwpq3IvZNlFhfwbRGqSydmuNOSMqHcvPwxfVwuub9eCXw8HbEeoqUJks2hgHHCGpLMxJmCU
# DATA wHDSPlJzg47oLMpO55LHKzXIXZYjnyi2G+VaL4ogooipFlkUUTqOOjETYUX9cnLEeoZmEj6KDi8iB+2xb9sKWF6fhdlQqmArqFwT
# DATA c1FTcGnaNeSuDZ29IvWYaVgnBJWHMuqQDGyY6thB4fXJIkT9QpaxCigLH1Klhg7kAbaKqT02Nxaq8hy5NrIgnF/D+TU29Gvka5pz
# DATA azi3xhnXhFa6QC5No1xV2Rz9FaY4VXPj3bh2VsY67wYzGVdy7HmjNy9zYPe3Ormor5lJL+9qsEdOc0XPejmXsvOR2BlC35JeT0yD
# DATA sCt2Qc4hwbta6Ge2kUyvs6O2p+wqv4hu4SPe0I9XSKTU06Zn1N/NPL8qxzcxDEzIuCfjhc/c4eIwfCp3lOWcXDTmo3mrfSe8SYZT
# DATA YpXpxlFVT5uo6u8mqpVTo+o3N46qbPtBZPnTaXHTt2exM1dM/GrLoudb0ausiZ1aFTT+LDkXwNM/8PZu8z7FIZnYciObH5Ph3VdF
# DATA WiHLQhwLsetgdilX58Y0uE/lOO5tCSKryMY3Y7UPc2mFA0dMIpoMdi1TO6fw/5/INu3oCSpNzHsYJQ1IR6YMhyEN74DtjOlRMtAw
# DATA A1NUoGwWq4GUik6oJltCSTV7fy2kJYbkZFBkmCXv2KK3dMHDTIQmCi9KwevGv/hFjCGF3SujWQpB/vSIbN9kmGZeVDtm/WgwPmXh
# DATA eK5Us8Vj26+aLQNL/sueLXr8AT5kJX6mwGQrlzTKaGpVH7FhucReDKvcYh3OJmQTk0ln0w7/G8MLvwZtMM8gPPkN/l6kHf7X46+Y
# DATA R/in4++Pf++d/OeTL4+/O/725L/Qk9/TJ8UtZMYhiIUSOIfsMRDxK2AUT76gG3538g/00Le47fvjf6Vw9JO/P/4euMRvGINIQTrm
# DATA 4bMwwzDVK5tYcIUH8QQ5Ss8UlL+SOxyNxGDhJEN3lgiTRfSASlFoBDCsDMGDelJt9IzjqEOz8XVww4d6GwMNAIxWc2hDazKhC+yq
# DATA 4YYLpXJ5aENVR/Rt4Gxo4g7/snA/tq9YHe6jpKf2tFw42pAjkAMbxilXdoc13KzYLhxr+MbT8QC9TKidIcOkOxuEIK8nU9bsKXkf
# DATA oO/nvivb58WLX9gYT8+a/U8Uh9mQe8pUtkHBhZJMQ72WFY4EHbMANDy9Cq62WuZb1nXhDE9Pg8MZupH+HCO95haeZYB/MTyFVza4
# DATA X/zYvtHQvuXIfjUDu1TLuTywmIXX1XIuA044l0qsAIAEpDh/ccdKrD7nOJ+gUFyaCioH2preRJ2ieHjztWwr1hLdsJJG7BWdz7cN
# DATA iYTGy5rFLp0mHV5x5PFYo+KYH8e1pEtz7VFqoh/NJokXDhn/xkN+RGZD3ImxNJ6zCXIWQPQUB4sReDeCN0rtqFZrhWQ9UHG+F4Up
# DATA IsS2XWcKV4wYiezVEUqdrK2rom7PjqR+OVqhoxU6WuFl0Qo3HGo2mtpsahlfpY1/FhP/Iix8xyp0rELHKnSsQscqdKxCxyp0rELH
# DATA KnSsQscqdKxCxyp0rELHKnSsQscqdKxCxyp0rELHKnSsQscqdKxCxyp0rELHKnSswhvDKgz8Wi3onJFVGHV7ftR4hliFcwvPW5MK
# DATA A9+r+uWDYqv1qd8oVhteI6C/+9Wg8mmt5VW8esWrNg5arVwudfx2tdObx9hRWPWlGLvaAtlQTvoJwK+VB/gFVX+O4FdrZmUtx9Yy
# DATA gl/UjMLOIjjR4gM2g1zwlWorH3yrujJ0k8xc6LVysCb04Eyh2yXS9L1arXFQaw2pay3WWge11sY57S/CCBu+F/iNfj0I5kLpBJ12
# DATA u7MURbk9dlDajcYOShO0sIP1btBsdE/FDoa9dq+eww526e9uxcIOdutBIzDYwXanU2vXLOxgJag1q5eOHTTb1CD8v7/RfH0Nt0/s
# DATA W2/BLtLm+NzbzECppl5vRdTdxGFB4rcUYBiolbjKAq0PC4sLL5hzu9tGoy6Q/LybzD3Phx3g1eWPHSZbpxvnUKBNJ2SKGLn5oO6G
# DATA 84aKhQ3MR9beXKBHdLXsVV7m7ZXFlHzSKvB98l/qjz3jXk8cnMvWwnyerDFb1iaZ7QkHHHTAQQccdMBBBxx0wEEHHHTAQQccdMBB
# DATA Bxx0wMEXDDho890k2eLFEFIaHxVH9Hd/1Cy/XCkXaGapfjrkItyVKZvGfL0hh2T4oBsa2cv8K7h0nSECjrz/73/zWmV860bRuPQh
# DATA /TcCbY3CvbtXfu3DWx+wljqfo+OFGgRCP0oQJZ7yUIQlLHP4BnHx2ke4l+l4YTtFiLvmKXzid71jH2WT1HlROoUfOXrF+/df/7+I
# DATA zELad6qV8stylcU90TUgSI0ycwgxd7b7tLPd7kz3836me1tS2E046z3nYluPCXsXTcM8UfLeQ7W3tV2WwsGu9XT4s3M08jIoYPOH
# DATA 2S+aAbYoCXBWAljeX6vP6r/L1C6pCPKaXmR0bX4M12PodRP6IT3kM9oP4IRE1WIpoH4YT0reo3jK7ict+C4VUITLZ2M5nqwKN3d8
# DATA P8ykjMYQbUx6fBY5E82ZU7hZKOcnEUzl0MjtwCa6eqWbazoFa7UgZww5Y2jeGFroUZ3ojRO9Oc2MuhliOA+kvjLRopsY/MUnSdso
# DATA 4jw02g3UDOP9kSJ/KQ01hY+c0LDQgbhFDzeLkkQaAr8K96jG4/CGfJbvEB0auCEHtnbLEs2UjcFfj6E6A/9YpmRj82DYdyGqHQ73
# DATA tRnui5ICfRKV9Cm3mtWwL3Y7iiw0f1x9L2/P5Z7lMX96FuBdVl5syV15tIafpHNViCv30SqodMW2EuDK48NExJqSGQRjQsixCGRl
# DATA iJaiJRJRw0P2Qoksk5iHNK4dwIv8C8izTIZ59SJRKSLbL8nGuxCCMFQ7QtGo77GhrM+cSqNRs4Plws6LAtBm4U1skiyBJse0lAPG
# DATA Biwoc8bQA5Yg9Pn4V2cuuYcbl9xDOWAuVrouundhi6AjDJkNQMWxr9S/UyZ9RWNWx1EsoTw6DMXHkj6i9k1FIJPUe5rPCI+h2hfF
# DATA vekgmiqwwETFJR0n0/MXWS5lV1dmWW+yZZn9ZB2tTPVLUmY/gQAR8rGdUIRsQBRLE+l1FC1oti+MLMpd6sRxMemRNWJ4Wr3oUDSn
# DATA 9OA2FUl43CmLO1zSh0x/Y+aKaXRc+u1ZenT+0sqn6Rkorvc3Lq73Q4DbeTGD+vqMR5X2RUvfNAbq9fbhD38SHYm13w6hoOX1k6E0
# DATA LEwORhwaa9SNPCqoCWhhQOWAV8UO+F78VPBxDE3ICnNe+O38hZZP2ZUVWjYKb1lmj1eXmR7PVa8oyoG4lpWX+COwDx/DADWhVFiB
# DATA A3HEsDxyR40T7I3z7nH59hjfRZ0QRMgw7onliWNT3njGh+dYPGEEtMsF9HtZ3G9+iVQ2LZH3I6Vch+Fjqn5ShEs5HxTpAUaak1gb
# DATA ItSXeHy8Cy3gSAQJBQyoWg33bzyzRgAwu3koi1NtpKB0Rf/uAtrMYkLOVExXS5g7F8bkRfCzWUE4R5tztM072uwq5Xxszsd2xsXG
# DATA lT65SxKclim5zPQwAqJyw8Y0LrZrhBpcEnku58nSe09g7/Mmayw/NXnfDM+E1e+ngM6yUEx3ZV3KqHGnoc7qG3LYDrW3zIC7eF6g
# DATA du3tdIanAu4kgAxwp75bgLul2DhfLmtwXHljyJ3s5oG7EB+EMSYUZKgUc17NORDVA5n3UIew4LNrlBn7hW3t3iEWMnl/UaO82svn
# DATA +/zI4+gpeqKu9RT9suaxGj/2Nt19ZD9TK69xE65E1GnTFLtpyVKbPruQOtt1d9inULxPyPIcRUclW/JZ6TpLJwCH0GHi+dzSwomC
# DATA xekNa2OaJinTHavO1FlQnDC94oGbgjbueHFocN8iHnvl7tfq2vxite3MY8AlFVi1UuZ6Z7Vw6qNmGn6p9uR28jUVetNKhp1C0Srs
# DATA BbLwn0rXN6I4DmSqyKrZ49kEoHdZ2E5S1k+1BLI3gMg9J8ZzhpCjXiTqTMLe1ELIvaevFU/+9vj7k1+d/BoQuePfL6Lj/nkp/o2+
# DATA fE1PfXnyxcmvcNmjf76mi7/jv78COI6ufHv81cnfGSTcN8dfK4V0KHyNoZ1KQ7bDxN14U58t89Azdcb76/Ag9N7oxnIWS0Tv1b4S
# DATA nv32JnE06lIHwt8Ok8mga6x/eL5nY/GdwpUgrrPBEdN1E7i0hSLKToNsgUL1PHgqekoNrbsWIfc6BDRYa8Ljv4Un4Thy2YzAdApX
# DATA zZFbXjSXB5PrU3SYXJDBqbm+6uunweTuhyIJfhlAOd58RbYj/UtjgriuMJqjwTig3GZFd+FAOcmzkM2cETo3mVeZ6ZQ2bNRkaigd
# DATA FFkuuqLwAh8Nb+h32dren4XUKKYR9W0/jtMnBVg/9PT9Bz/10nGkSBk4/k5pU6owM7aB4FqcbkCbW15HV5s4S9vgTcHOLU+MQ885
# DATA 6+GSrAeNpTuz0fBCuBCvzmC4JHthI3NhS2vh6owFqaTLMsMYCjezoV0Gxc7KBoDmsEjcjcbgUJEpYwZqk0M8m1+RLZ1kOJyhu8YC
# DATA 3juYQXTYYcGSIinlSyeyR/xJxA4K8f4hw1K12Z5Geioyvt6LJ3yKNk03JtwBpJUq36yGiVGGHJBFOBE/h/q1R3PlmA848I6g95JP
# DATA aETzOHkdysCkNy15D3W85YCCgoXNO4EX7BY5K6ARZEbTgklmyA/o4kA6uE+ZHHfEe8xpH4m7hvdyRiPm6OCEPFoXQGSqSlCuOuad
# DATA Y9455t0lMu82HL3OdLBrnVl+5TONi/ConnWe4QB4DoDnAHgOgOcAeA6A5wB4DoDnAHgOgOcAeA6A5wB4DoDnAHgOgOcAeA6A5wB4
# DATA DoDnAHgOgOcAeA6A5wB4DoDnAHgOgHdjAHgVv9qtVs4OwKs+UwC8ZSvQG1HwLF5cJcPRyWm0LN8bcwqlQTOXXbWg1QiiObJapUIF
# DATA UFtDVrNe3Trzq5uVdqVePfurK/Uzv7rabLRr3bO/ulo986vrlVa11jj7q2vlayvrWuPayjqoXVtZ1/1rK+tcu241rzLDc+16u1ef
# DATA N8Nz7Xq7V583w3PtertXn7txla+trHPt+mrLOteur7asc+36asvabteVoH6VGW636y1ffd4Mt9v1lq8+b4bb7XrLV5+7cZWvrazt
# DATA dn3FZW236ysua7tdX3FZ2+266teu1FRonfnV581wu11v+erzZrjdrrd89bkbV/naytpu11dc1na7vuKyttv1lZS17XqolL1qo9IP
# DATA 6uWDRvA2fc07HRrtelDrLH2sVmvwY9X64mM1ODoa25hjagJiweX9ei5Iv1mtVhZjEpQDrxIE/Up5WA28cr9SnsuNdhAF7cZSJHvz
# DATA TDT1akZTF3+ORVNvlsMoqOdp6n6r6leCHE19jq8Omno7anV6GU09qNTrtbahqYetdi8sZzT1mh90KuVLp6mzM7jY5k36xtMpi+0a
# DATA i555W5visLafmQeim6W4ZctueqNGgzdoYnsmM9EXdzvW4WeV1/BBsM22ZdStbRkrge5WqOtZ61JcymkZmGUXXSP4WEI/7CaHr7To
# DATA R/wpe6oUPy/Rq4Zwga1Ygq0sBLc+D7MAPbXVVO9fk2Ur8+t4ye4Dtdara5hZBlB7QTNPd2HuREF+ebu8GrZul9Qad/iyusZObvar
# DATA O6i6g6o7qLqDqjuouoOqO6i6g6o7qLqDqjuouoOqv2BQ9cxiVNoNO7vGvqNUew9F+yMT/rgjxCrustlWHhwxrlxERYrDpBvtCbqC
# DATA Lso2WzTq7JqITBRhg+xVgqAe8FXM8kQ2Ld3TbHSeGivEufoNjVID0hExuCCmEGbba0rg8VDBRrJf6vKCZNpFyFyY+IJqzm2jlNJQ
# DATA He2UC/XaLowjHFTZuf3zD9V/r+z91V/g3wkH89Ht/QKVq8Vp57L1FuH0UBXY++wgHMWDQfhKpTAezGjan75SLUAy7pXg859zVHga
# DATA a+LykcbTP5rt70epjIssQOY9vPfeKwYb34niwQ7e8PJ89vyo5DeZJv9W/LpA619n+Z9Mh3cuFAlABHBoko8gND9+HAtU3i9VdJDo
# DATA nBVLBKOCCF5AU0+EDvmFqs5AE28Keb4pmcu6BomSECRbFJCeMyHTkKWrr60zpziD494KS/YzM9GARNqcPC09nVXy3TsYWeC4mtPI
# DATA gdiHSgCUXGzJG46xDAR/WcgLdDidOqdTt41O3ZyYi1Osc4p1SzR/VrMsboqSnTeeoJ2yhlY+TkbK7l5e0m1/BmlcCDOt0m5TYIsR
# DATA eLNxJ1ZBY37HaqxarIpptPOSdHm01oIcnbmvX7n7AEMTdS064uIN13JTP5NxWymmZeQr2MAJE+qBAQTqBss4RVbRn7JAvQSXQsvX
# DATA kzFfT3XvQCwWWlNKbQ6ILc96knGeULaiOEfQxqekxDCuNYeQj/wlPY5O9BQQNZH1Qk9lHqaRapVSH6f7x8ouYrm9TOlWDY06/Y+M
# DATA IeVpQwqKdcD7iFIxzYeFeqJyKGYdi5L3M4ycC490+jPoFmv9MWWulDyeNOQGWsEDCwBVPLWFHFU4syjIuIRCn/Tc6GMZsxIjwgwq
# DATA pleZswTpuhy5p7p4yRHVq3NjMbkxTcaKbcB1JZmwmhzUz9LZGCM0thxDz5nqWifqWv3/NHwicAVYhWzPYPI1PlKFqgeX8DA8yiwq
# DATA GYAk9vBVe48jdmTquDHYNbRMMQYR20MO1614ui7Z/H687ZOEMq2NwTDkOkfzBp3wd+FB8SzbXqsCMg0qrxcoNFQW7aIoYWFrzCXH
# DATA UnJhl7rw2JBtlKCcToDI0Gn4k55gZIJymnXDgM4wa2XGVGOqnTblVDZQnzNIjtjrOw9ZE2Ww51/gLBt1nIHqDNRtDFRnjr445uhK
# DATA M/OGCyvbC/yLCLNBzk6VFkN/T/s8IMFWURZq9gjr9SgU1k2VX3621ERPAzpYWzkEN8dbZO6+Sh30fEvVx9Fym7ya5blNXuqoWTjg
# DATA b8vay+IxMWn9nQRuKXnj0aijo6PUl+7+ZOGUGXvwyeZZIeRtPctfOF1zEDC9kUZrZb+ubMa+Vp7m/NHGGBtsy8WblVWm5YGZ1zEb
# DATA W7akYXDSYA97VE8XDOYrb2DmzVHLwTeHr5ivC6/PYtT8Rb1tqRQLxK5TCR8j9eICRWQSkekStsnqVoCPufaO06/SFDQBuF+9+2go
# DATA wG/KTUND5ubGWr6hIiIf5GctLAMO6vs4SsYDaqEf8LoH8iKbf7CamSIuikxyTic8bzhOQ1RcDXoz1uI8UpqjrEpPR1dN/oyxj9mD
# DATA Lk/FTJMZBnZCyIyTsSSYpaiuSpX2mog9mJAR2Zmuj9h9Xm/wUlj8Rzp66qLMpNkC90JUJc4j5OThhFWzk8MRTdnop3gIOXRdWZfG
# DATA 5r5M9hZj8wKKFDtusrPiz2rFz1c552d2fuZzG/ArpwuX52c2PPF5HofBqt1IzNdV8Jf1yi/98MbTsezb4VVwMmWiZJZqX+spPOMs
# DATA GNPvWZcMwLd5GoDZ3xhobIz+D7gbRMTyAGN9Q8ZYNtOEea6wWmXHb8pxv5pBrNbhZZrHH1ffi1Jns4399msYxYsp47V0kzp8Y8SE
# DATA Msx33opfPxUxbQWTzwN90cSzdlqxBFtwpnnVX0H/KKpyAXtCqL1SJqyPtHncwk7rKxlv+rToVjeNLW/kyDqwIXUM1HfMxRG7c2zU
# DATA +LSb54zLdxO7e15KFpNeprGjugGT+g2NSuYOYhLxmoX2TD+7gGqzViAd8CCcjWg+hAWBdJpnVJv0dwGnYbOL1wgsyhB69gnIzEBI
# DATA Sy9T8u7h8kFM9o69SMaWUPS0o1YzPFmPUEcdeoqaiQ0eoQBsjlJsWONZB8/YxIjitQplKE3CWNGbwJIOx9JTz5Vn5kBRvWO2iSSX
# DATA sZZ7xCB5FrnIWbFLHs3hmJZwmHiFbR7ExEyrbhIJPkrN/Dxwog5RySgzGBnamSq8jxmFTudkP2+zJguYPUvjDrw8cWIhs4//28mX
# DATA x384+UdQrY//dPKb4++Ovzr5rQd2Nv3wr8ffnPx2kZ79T8ffH/+Z7vv74+9Ofkt3H/+BHv43uvdXJ78pePTpe3ry98ffn/waFG0E
# DATA LSTtX9Hf3xx/wxztL+iRf6FbQNL+o0d3gdf9Gwr2Gwr2Kzx9/DuK1h/5SQrid/T3d8Byn3zh6No3f0JInVgyjIogywkiS3OnuK/q
# DATA UDMFCG/Ay8C8Wv5AjRChtmkLggRj5xSZceNBpHhhinZFvd9EQ+2ZDZYZrWsp2g/xEPVBkUNn5+Z7Wfdw1fBsq0Quj5italVqzfT4
# DATA AlfMdP7udhRm3fXr9IUrYzuisf4iUdkULrOrYz2Sqa0VC5O6F5SVvUGhXTgp+34/gU59CIg5jakjbb9SBrPbSREluTehclvYAy4+
# DATA X7JYqJM6iAZ3ENc+b5Mi+y61vVRhKr2h3pyyTf1bbcFkrem62NenRt5hr92wfs5hXeOttxvNXwzP7RWO5Bc5kG80jm81jF/JKC41
# DATA 0SQ92+17rU3lMgDVJo2yPXRV8rjzVh4fLueC7KSkNOyzVEY47UsaetgI2ZclW1l9pul5KGTaSf9o2h9mBWbthQx1bihkMYbiTYjU
# DATA 7yeeia6AdzVzmWMzSjxpNcvhvCXvHv/IAt2pkIlZ0VmWsFSvioDSaTIma6uvKLjTsI0MkwN2Yj1kqTKAbMqvTpyKPoXO0g6cEY4v
# DATA 7fjSji99iXzpjYaUjeYrGxq+V2O7n8V0vwDL3YGkHUjagaQdSNqBpB1I2oGkHUjagaQdSNqBpB1I2oGkHUjagaQdSNqBpB1I2oGk
# DATA HUjagaQdSNqBpB1I2oGkHUjagaQdSPrGgKRrlWoYBGcESfeqvXIveIZA0mbFeSN6tJ0fcLEGQb9erhxUq+W36fsv5vMxClpL8FZN
# DATA z2/W+kGtftAE3qqZf6zjdxtdf/6xoV8LvAo9Wi0X/YZXqdIHr9os1mpelf5PvzWKTa9W9QDP8ovVJl+r4PbAq7a8qo+7cbnstbxa
# DATA s1jx7bfyTsg826raDcJ6eRnbakndCBCfxoFfmQe0tettv91ZFkptAcZnU9KqeWSwhGsBvOpZ9a3mSeZRGDTaCzGsVOrnj2HFr2Yx
# DATA DKoXHMNW6wJi2KxnMWzULzaG1Ubl/DGscpO4pFKuUSM5dwxr1crllXLgN88fw6AcXF4pBy3/AmLYaF5wKW8D0pNBSIP0ZDyzQHqt
# DATA WuBXW3mQ3jw2j6+E8yC9XrcVBRlIrx4GUaNpQHqdRrtLc3QD0muRdVxtXjpIj7d/FtdZ96XqHJ/uc+uhRRZdziXkN/OzHp0JbGPB
# DATA ZUt5j02PO8VKN9rfzYU8R+h7K6JxPQ4LEvd553eVXd+y5M1wvvn1exUyT9Y2XVMrafOd/blVK+kIxtMbj3KWu3Es4IiB9oVjY1hx
# DATA yyWg2jIHNPvhrPCUF2wRz6dqU740UBiWV6KB5ZXl26EWXlFCrMlmtWb5ZKLqxmCXMFnFQae1GrqXlXDBLpM1s4jF2qaSa1Uj5exe
# DATA Xzg8FUCtXzmNygpqu/mogwA6CKCDADoIoIMAOgiggwA6CKCDADoIoIMAOgjgCwYBRF1QE8U9tk4LIQ59FiDhOymwDFv5juQHnw7b
# DATA k9oSd/+nPfxYRG25w4GIeMSeGt7UV4rbz8uFSqFWqFMfGffme0h12+6uftzcfYdfZyrizqgQg/820t3ennrC6vV274zW5hIAcnrE
# DATA yuKn3iOj5NO9u0/1G6QnoyvKzn2qujP6D/Q6e44xxtGxnd3Pcjl5hw8Ba1uRM3R3LlWjvbuUID5+CWOU5+1ofnwODkkoyclPhfmj
# DATA oLlXUhC8XTbn8tPQD2+p837oKLJauUejLkvIyiljqo/CwHsoh46RhDF1sIy5MwmbssUL5N5fqLfviuW/vGxOSck02d8f5FJSiKmd
# DATA oxZJkjjQn+P7R6YIFFAx2eNaqW3/tAOdRyR3t7Cf++ktmkRQxU5oyIooY0adIyk0fg29rfya3yy/Uq2W7+yX9uleGIs/ww332Kjf
# DATA wamFggpQtqHj8q6+O3o6TkYQbAsHD8Ph+HGSf7bsLz77cqlcR4QoISMqop19BKa/yN1Q0otHvLKJO9kDtSOfkvHOshAbVExSgA8k
# DATA M1kwEXDHHXx42WdmY9LzmlyknHj9yw+bd7gu7lkTGZR0oVrGCpwAIOFGSbiufa7mJKyMrxGMujp8ltX9O6pqfK7bAE+Bp9huxEV4
# DATA 7/7eYTyiiVWJT5VzvXw6/eUv1cXDqP0knto/SW9xf3fap3Hae2My4dotR9KtcRrp4yySevDLX2I+eO8+RSg8DGOa/XH2oZ8eYpxc
# DATA Upm3bEXJ2GpE0j9KQ7nzOc/27TyRMpI4582LxePrInokCjyQPpRT3O3Ii2iaptsm9TtmKrukq+PzcfGApnW5Tg9FZh6TIW/XiiUF
# DATA qkphSZBY46dHTFDWc5y1r0mrl2DEp2YO1TotG6dls0zLJn/Q2onaOFGbTUVtVgqQX5bYzRtYd+HRFWoTo8iWbdHCN9cnoHYVKuNi
# DATA CtDlx/jg7aA40tvDeDSbRqfpWOtnTedkLhjJZaUaPi8JLXtDlCZ0ZZ2EtT7mS9Hm47pQjD9Cl8X5nbBwBpUOL6D1ZaWJi5MCkPvz
# DATA GWPWk6ycMD+yWcpL1pI3PAUq8535jNAenCwrzK1Z0vlBf07dev27/M3f5eezGQ9WtnpXZfN3VXLv4gerW72ruvm7qrl38YO1rd5V
# DATA 2/xdtQWp9bvBVu8KNn9XkHsXP1jf6l31zd9Vz72LH2xs9a7G5u9qLOi/322ad2l9FdOGV6qr29PX50BMXQ8VgnTRSkTWaEN93xNB
# DATA K+HoDE3lpAOTERKzB2CTeZI+hNTSJNflSQh+wasWvICHowYoWtGIhVQ97CDgoAUoPDQkMCtiNFAt95966F8ZZmDJfhlve6YqRcMU
# DATA 5g1aEQyDIMIUq3F7PbANpMyffTEhB211U6f1Uyc3U3o+Z0rbglivXRaUN3dl+7wuA+FpyW9eMLfTFi9dCutciZNlDUE+eWhaqnBR
# DATA IDO+Bit7A8RRnxGxwA3lzb1s56A2rsRrqefLcmKHcocm01DRhEqSMbTuKYXWcMIiV3CMkjGEp8msIvuK+ae89iJirWOZxvPWLugw
# DATA Yp7Ou5oKeEAVVKbcyBN6KqR4QO84wE5EoQLtg03G8pP0cmbkQJdPi6Fvn4sw+1gzck479iol06/HUspVS2csOWNpmbGU66qcm/mF
# DATA dzOvNLKuX1Nd13yqziHLSh/BAzCi+3gzUqaxPp6gaUIGeK6R7c9ofsyu5kmkNLAX5L2puRgFcEsZPFFTfK5Dc47lnNWwKKJu7qNx
# DATA VTdjHpGodI2+MobNpNfzwoMk7vLq5yiJU3aJT7SmtnQHGXg8S5hWdCt5j2iI9noUmoiop7xOKkeJMfgOJC4p719EIEdGC5x6llk7
# DATA pUY/m4rhxjJyYH53NREOMS557ymdbW8YdybJuM8OGIWPi8IOu+XxPOUAdKvRfS33xGfunpBtjZFSg9eZ8iiaihmRZtLPgwQbWaag
# DATA +coGvHHIUEOr29MAvZJ3D5lJQcfjsQJvIwh2yd3xsLCNq4zeDuUuu8w9nJFAXzxC7mj0u6SbU+Ud0tt4ZXxN8t4PYdcIt3g/Marz
# DATA uMrmFpUEzGIpYI2dp1KXSj5NhslkkhwqfW+p/rxKrouGq74nmTjCvs5k1oEGDGPQxXeVHeLN0iYMdwNNp6LCwKcoy+vS8ybL87Nn
# DATA DAs8C4CcAVl0PAWJYC2KBaoU4RMMUlMewvpkMtiGJbVJTBrY1EvFNKTbezihjqZgxkGpDsAhCiYAL3oSMXweNY+ycSiFxORpsiz3
# DATA UZUHINFTZGYjDMxYU0rG6XwixZ46jRT0utRzXrlCfCRHJRdm8x5hRJsHm9xGWqvXLWrHMYa5lV7ldU7k/EKJKYU1mZf5lfmV53yt
# DATA L6+lX6RZmcZ3sa/h5RJpNBkLS5gF3Igu9m28YPKQS9ZU1ik6HasTRku52Lfy0gn2fa9umPkX3p4NzumLf35nPxnikt7WTZJJavMt
# DATA //n4+5O/BZDy5B+ZO/krJlx+cfLb4/8OouTxN8dfLwIu/5kJlsBTfuEdf4t/GGb57fE3J3/rMfryi5O/pz9fCuFSBUwvYqzldxT4
# DATA 18d/1vRKBmPSbd+Ccvn1yT/Qb390CMubP297JDOtSQIjiU1hLBols/3+lBk5IjOthtdBPIW6hpwiNhOx2UjbLmRKYdQLGd4qAz5b
# DATA MKnM3IBBgVkY8hnUtfzKR7zjgvrCeOB9QhYjG1GOZJnN4XQvcNUYy6UFc3lAS66XqTV/1NVUkEf5m1FZza0PVM3F8HaRNEsyVllI
# DATA Qa1hyl4TahJjR7LcoLQuHGR5T22tGlDzOCoehoMnGamJzGrwdoD/UcmCrdsJcdyIRtkJ5NkUXifsYoQw0KhRFJGRjwV4qpdHPDdQ
# DATA FCScnx8vkCxPqXmrzZJlzem6iJanJMLxLN0Yf54xXsMszzq0vxCu2Ssb1i9nVN9oUN9mTL+CIV3q5ZIcMAP6NbafyyBcLkmqR/NQ
# DATA +sTsuVAtk0pyEcsCr3OGyPa4g3EWKebkLosyb3xWD08SAQVK39TGujnHN+S4jXKovU3gljlHN6KkkmG0P9ndja1+3iHNsbEGLMoH
# DATA qVABvZ+mmQklIz9Zbtjl3aOYxTAEBE0Yj3htydAuYe3E8gLlGUah8ULWPQsNqXyr3YjGyGFMZsNhP+JYhB6bJrzBrhc52qWjXTra
# DATA 5SXSLjcZYjaa0mxkE1+1eX8W6/7cxr1DXjrkpUNeOuSlQ1465KVDXjrkpUNeOuSlQ1465KVDXjrkpUNeOuSlQ1465KVDXjrkpUNe
# DATA OuSlQ1465KVDXjrkpUNeOuTljUFeVmq1MKifFXnZjFrt3jOEvFyy8rwt/LJW8Wr1ukf55vnV8sAvB57fKL9bazS9RnNQaVa8anOO
# DATA a0n3thdxmEO/VfUqlNGBX2zS3y2vVS/WgqLvFysUfvCL92o+hd0MBvVq0S83vGbD8yuNYkC31IpVen2rWAmK1cZcmQRRo91d5ANW
# DATA KdqNT/2gXAzKXqXpe+Vprdr0ygeN5tu1aj6MeqfZbVQWw2jWvKBW/rRYKTeKTYpUpVb0KS8oRgFiWmw2TiFrmsgtcPT8pryuE08w
# DATA W+pw8dc5El6Hi9aXmjsRUGEuvt2gWavVzkDL4/qraXnSFCxaXrseRFV/A1pevRvlaHlRoxu02hktL+jVYVsbWl61XWtWMlpes1Hz
# DATA /ejSaXlc7YvrDQP27s/5pqmocPbycysAbRvk2GmS6EWcm8rXRf8f/lALv3PaGsJyY2cV/M2K5ekUPhuyJw9uB9mrLUL2smC2gOxp
# DATA B+TKPLJzWmWowtip+md7jCpsp7ExYAaxFdsI9NitFrjKq9l3Wb4W7KxaY06ckhOGaOfgcw4+5+BzDj7n4HMOPufgcw4+5+BzDj7n
# DATA 4HMOPvcCwec4bTiNUNQ2D6XxtXUDGiOIJIdYbmhpf+oZ+hh6g8He3Z3BAt9JpXhXd2SvUTBPP5Jpzc89fNh9eZCvZFzzd0ufJPGI
# DATA AviQ/gMf6o4xLz+8pY+dZ3EpTZ8iXz+89eOFE+kqgJfxWZOi7psdCjpUDX7SbCWnEO4OVq85WO0OVL8gB6q31Qu/3oPW7JfMXGmL
# DATA OKJBTgtzP0m6OFvssZ/QHLNlkgQCWaOzfd3ns5+FM4r89wVrtS87SH7Rqu3Lz+Uv1W/f4Jh85qc1+uGRCNShtLXspKocRmPmcURR
# DATA SJNhBCEYPlorVY1PwCv3GxNZRDcwf748OzlegAwy2ZpZY+c5I/RM4QFOej04pvWBZtE9ROBS1fgV84fPtxERX6gmciA3zKyT6xGr
# DATA uY7TrOZ5Z1A5g2qJGl1WoZxgjROsOasdtdJeuxwhG+7TdTMgS0q0K1gDo59Mk/1JOO5bouLXppt2AQBLGpd/rGRorNFrS81iMQYQ
# DATA yAUKFquxXw/mw3DMmWON+cuUby9EtfgDlveWvpFqIxRS0PNdgnDxm7DV+UUjL3pK+eilowuXD2bR4ndG6WwQTkW9/Egl7xAJHVMn
# DATA 3vOovxsMLkO2eMaaSlPNnZmxBvhca7jY9waiPA2J764nIvR6nKPh72LfxfTHB9EkZSkmrFQx315kYZhtVAxjMuBnY2qQ0QWrUTey
# DATA TnTOgqbiDMGDFQaIGNwXLBE9x5rMpmUSZN4xSQ9prSBveGTMD+ltDI4yA0DaiupmOShTlMfkwK4/qgkdZepTMqDJiaN0hbRUB4BF
# DATA rStl6VJBFYjFpbxHEPiORh6DV0YdKigtP9VT1APK+4JRyEpU76wlTbHwdKS1knhGNJm12xDJ53JhJjGqSTJgfLGMA6JxNJlByMvT
# DATA mWZ0vJR7M5IXmMXuUOmmboZ6fH6mH5ZB4SYgbgKyMAHJW5huCuKmIPkpyMqJxXVraSpeBzMt+uGYYcMhZhi2OHYaKd09LQU5JxbJ
# DATA qB2tDqnQR5FMZiydx6ktAImxcnAIftJMcCHzEo/SYmfUlKnvolI4iJYoPW6qtsmpHd99k5c2s3i3j7LZEXOX27N40DVafCoy7Ghc
# DATA dBurw6MWgF6jt2W1n4FV+KQsLGUB6R8zeLa5wioCfWbFcM8mi7Oye4WGbispeQi4eq/ZQgCrVH1+VTZGqJdbd5ie1X7q1YR72Mzw
# DATA wxo8xlhqNuo+ti0T5cidv50mqOoww1v8afWdnUE8bHNE8WH1fdQxJ9iURXe+IR+ze29L2u7OYcq1rSmr8bapiRFljaGZK11sBpZm
# DATA r85IZ5ZzOOma6SlvfpCJqsrHfD7Mgbl4J7XpDmRngUxsZ3x7zXsyNMmYj7fJVChHVu8+jJnV1I0YJkSttSpegmGSTgdHCn6Jn2Al
# DATA Gil2XqsRXlc8msoQGIkcJnZJpv1E6YmGAj3X4rEMFB8ZqVlquTwt1u5tJYXpwTJT1qE6qHW1GVjfIgM/oDnxgH338aRD08UsCzFH
# DATA pY4BKC67o1OzHHhKqFv4RG3RoZ7sPq8SsG3Meythtg+TNh6h3i+SOk1F8SSVRTNFAeOyuIjsslrJlvnVWptfpslJhv0Ekp/ULvYj
# DATA k1XwJvA9+TwyCC7JyJL3AY2ZBY9V8mIywo6U/0lBxKg7F0qc7FYRd5jmzNOwwRi3qHsRWWU6ni0zqrE2o1QvJtn0Nvw4Ys7HI6tW
# DATA 8aupQhxSLFN2xISTgVo91b4ZOBGwDS6EVq2sdPE0Gz/D+7d/lPkLIywBYk++kHMBHOM+j9shJHUZXcE3XWubDLZok+8CRIc+jdpd
# DATA kRJdFMiVqW32ZWpuQq1TGWmtvEVheoTFPU2Eo0fI5hfpYc5PsUVSYLysGfl1VjC/snkNezehIqYxchAdsZsgq2MD+iWzcJR3Vxx+
# DATA NLulJsieuMxYQ4ZQD88OK72IqhZFxdqCOjBO5CSqjpK1Ii4o0AgncWdpvuUHYtlbZw/E5opkw933E70LTitPswmmdqfBKaJKUlGi
# DATA dX6XTmOIPS8OiIwlNo6mQPPaKLH/S0Bi3vEfjr/yGOsF+tefT/7L8VfHfz7+ZhEj9v8cf338bfH4TwCAnfwaALJ/Ay7s5Fd0/V+P
# DATA v6O/f0d/f3/8++PvvZMvJXQE/Q2gY18d/+nkN8ffnnxJ//4WbwKLjN5MYXxFIXylwWR/Pv7K0cSeAQr0SFZ+sI+no1TqMwr0OErG
# DATA zG9kwDoP7dT2xEDsJlA+Z28jBhrLJa3EcPku9NGZsDq/gXqQWCTk2Xm8lir2FswlZrePjhxOzPahqI7gqmli+QK5XIxYPLLWcN/Q
# DATA tVT/ssgSG01xCND0sfgqI100uUieWDgVREE/TGk4hQVLlm7S6zmc2KalduFMsfvhoINVx0gWwI4yQHU45J32vAQy4HUSr4ephMdc
# DATA OJb7M6scIOkOhxFPfjGW8Dpi/IuI6RteN46mSzBip1a61dZJri1dH0Ps1BQ4jpgb3S9idNc8sa0H9RdiUeSqBvQLHs83XgzZajS/
# DATA osFcaqSdB9l2q+tvOpeBErPTKo5htYOjn9BzWHzIJxQpMLHUhYVFojVJfwcM9sE4FaoSJ20apk/UXhVEIB7h5BiO8aks2QwlBoCR
# DATA DNUH4HUpWFM3IztJtZFhvaNtAsCnEmy0g02Ata2YDIQldsEMugvxdJk9oKwBBh/BDsDqVfqEAjPxiOEc59pE9WuAXdrYQzabTmIp
# DATA s2TUiSaj1HHEHEfMccQumSO20Uiz4QmMDY3jKzPyz+Z7vAAT39HEHE3M0cQcTczRxBxNzNHEHE3M0cQcTczRxBxNzNHEHE3M0cQc
# DATA TczRxBxNzNHEHE3M0cQcTczRxBxNzNHEHE3M0cQcTezm0MQ6QWWRdLUpTazXq0XNZ4gmZi87b4sR84OqV201Pi1Wy0Wf8qdRLfpB
# DATA fVCsAavlf+r71WLg+bWK55crXqNSbHi4C3f4TWDA8lnX7bVajd4CYQyAr1q55VXoHbWGV2sVW3Sh4jXrCDLwAmC8PB9ht/C6aisf
# DATA bFBvdpu9JWCuatkCc1VagQFz+eV8fWjXGrVoSQBBzQqgapG9motVoraMDFZpbPu8lS/VasOrUj5UAq9ZpL98f1ip+ZRHHjK3zFm8
# DATA OiF2KdKdtSDoB43mHOnMPLBAOqufgVPGLcNwyriRWZwyqkeNRrgBpyzsVXOcsl6l2+jULU5Zq95rZJyybrNTa9cyTlmlWa/WG5fO
# DATA KRtH01MpZRhf9H0bYL4sR1mV3WSlJi+PYUjbXSSBmZA15iw3060FP/QC+lMJ2OmYQ3NJjkoIKsKbOdVUqoxjrWKmu3Nvr9TYF8hu
# DATA vDnbRjxPaxBeOl2FXPzWDOG527QLzCG7HLLLIbscssshuxyyyyG7HLLLIbscssshuxyy6wVDdimLw+JwdcOjdO+9cNov9QYJTWxg
# DATA 9n14C4exKPU/gklzW13j81G4KF9pmgVDlVoNW58f3ro3pgneU7goo8ER5cbLCPplypXeTOTC+HhYz9K5UmeteBUJpCwgtfRhrlAd
# DATA zoIGGYKUYzchH9LGARVzBkv0/hxlyx073vbYsTtu/LweNz4LXusGHENm9532d62nbImAlYn30qPKS/haN+Xw8jN1hu8ygFv549YX
# DATA TNqaqwxnRWxZjtTsELnK6QwLAnlGEZBXqiucXf3q3Td5gs+6clqHjqsPhEJHSm9ODsKa6nMY0hPt5BCnnaP92QDyfVp2bgg50aQH
# DATA NfzubMIVNJwMtfS9OhPP79YRuEe2dUzGL2+b1VHQlDDKnh4WSdusxTmFn8jjzSlimWCpdcBpg54dtwWcqGxHeHGXbLLZpG2EJ1+Q
# DATA o55WGM6ucnbVGrE2u3I5XRen67KtQbUGt3U5ei9/M0oO0f2L4kA73BeNNUhuqIHNv3o5sQuga/EKhNoBoq/ltOF5ok9XfzqC3kKk
# DATA ZFiMW8zbebK/O0cCGvE6UAbaUUGYbkp/z+GQKNHUJUNPZhizvG25hD6behbZkiPGEfZyZj+ukLMXPwSAPrZgyxhbXGmw3zk1vvr5
# DATA rF/VFzIIV7O8LM52jLFdx47ymgizp4QpTXBXZzo2yKhT4qoeNVHV33O4sLXx9NfEco6gpNaX0FqV00XUyLmqW5QkVKq7r8peUxVP
# DATA tcZoa/lml6R3iQ8kBTT+KmbrbQnifBQoi9lktW9b+Ejp0yvES4hmb/QB34DryW7A3KBZKyV6GouKCw936HG0C+rTGfVC0CpPZ/v7
# DATA EXugAYzglQnVQSQTYCwAVWJVaYzCHOgIgIqBpnEJA41946rdQUCFTPkZ++OpaKAHA4XgcN8wYqFABeM0lZG8G/dYOmUq+kOs7Oyp
# DATA rbyRiY/I0UOaiKOxRJ0okyRiWWV4GhEZLxxTncMAtynb6TkxdnMjmDN3nbm70txdMG2cxess3tUm7A1ROLzP6nvQLO5hkIlHLGO2
# DATA nO+k+bKZFOAkGsaM6CisUt17U5iCC8MNC5vtz+IucIbZwEihUXvtzgAg5OFt3gTOQxMWBA7NfTSuG6ap9j3xUP9T5gRgPJskNHSE
# DATA Uz3msh0+pAY+gwml7IBwfxJpfOXikKn0DymkLg3VJjlwVS0MnCwNCHEZ9hxFrAnnhVNUaIrwHZvarsmQ0VPeHoV3xIAaUK6vmBGI
# DATA xFtywPubFINT83PHmuGFjZwCCnkaTTox9jvmIKiS4VwwLNpnCRUqL1nJewucLe5G2ZvG0K4+bC6+iwEmIFbCXfduNOV+lpMB0yac
# DATA zvnbcHDNRNbjww1gn6xL4z0tR2n6e53IDzBr0+wd1fdDZbIgmnsaTIRHsP5IBT1IC0zHSA21UxtdYia9j8DQUx7BBFMbLXlkmfCQ
# DATA 1IalHXXjTiglqPCZyMqFmm5hzqKnNOYNjtal8n0+UmzML8aX6HTe452e6pDIbFKAJ5kVxoe6+Hn6qEg5MeAnynwdQYlPiX9ajDRO
# DATA Ul6psuQ9iqInTAmBW5Z5HshLvlVVC61YmePLsP9UuCFQW4SDWDuKw5QnteH+KEnjdIHMwYbYaTrfjxPqmDg/sy6IW83WpGj2aesx
# DATA 6EI40ZabWzUGuLfZiX0JZOj3UH31PhhqriGqrui/62nKJVCi7+ec5WizVN5Cl70EUvS78ZRnZRPqtiAEKVBIxazhnlMEJi8BFv1g
# DATA IO9EB8mpzRoXT7O6lwCKvkcdkG7x6KW6Rl+XixTeokn3gtnJz/v8zeLi0FPT1Mbi/FdAcI6/O/7q5NfH35384/HX3skXQNTQ16/p
# DATA 8jcnv10k4/wzo27+haE2+buP/8iUHI9++tXx746/PvkHFcr/DC4OXfv+5G/xBL3qt/TLn+mFf/RO/i5H2rFgOg6N8wyQhRnMZrRr
# DATA hZEFzy+QHgXZhipc4B53W4eAch8qi2o/YsXgJ3A4C054qlmJDBnlQRQMwf3BegLOu1HY47c4/E1ujsnt/arpN1ZhXB76RpKWdYtc
# DATA d3o8D5u/FSOHuZGnepP+0bQ/vEjcDW+ypWlPHzW+yzMCIPd4KyZud9ibU0vswnk3mOQmbcwxuZ5pjzV2iqjpMPcvg3AyVEtT2eQz
# DATA TsUVvbCHWvTT2baVuQSVFvVimNaR6QIH9wL+Zn39W218ZO3ourA362PuiDdu0N5i0NZgm+3G6hfDF3w14/RFDtMbjdKbD9KXP0ZL
# DATA 9TOJNgPy1bWFyyDVmPQIITmdT4jef5FtYmB7op8MNQzGKhOZ6dKAhsEu7HJCmYJuiBSpYix3ktlE2BTZ+KoTLkfZ6SXIKw5+M26N
# DATA muLnxuDQONf16G3G7ZRu7M4Gkd4SyUtY8Cp66TjqxFFaMPHP2MXK0TqIxfUaUWcb9qLpUc4VqNLBOF3GRDMKuCOJyifIAWocoMYB
# DATA ai4eUHP6wLHRnGMT+/Vq7O+zmN/ntb4djMbBaByMxsFoHIzGwWgcjMbBaByMxsFoHIzGwWgcjMbBaByMxsFoHIzGwWgcjMbBaByM
# DATA xsFoHIzGwWgcjMbBaByMxsFobg6MplqLqt2zwmj8XvBMwWjMcvO2JJpqpelVa+U+42cqNc+vVd+uBpV8dnR6zXKwyD+pUQKqtcbP
# DATA /Ep1nn9SCzq15jL+CZdSPphqq+VVapX/6LcqXqVSpj8Nr+V/6gdNr+n5jYrnBz69q+pVWtVPK3696FepDEHMqRX9Ot1SpG90U41u
# DATA 8umB2n+stOjRilelEKrNT314kWteje6p1nPpqkXNVr28CIiRCBXJhC/6fnPo1yhf8KJ6GXieubR2Wt1W2FmWVoWeoVKMyfxQ7Jpa
# DATA OcjYNbVW2arANflytKQ2dztRvdM7AzuGK7Jhx3CbsNgxtUojDKqnsmPavW6vnmPHUHyanbbFjqnWWxyQsGOok2iFkcWOCYJ2tXbp
# DATA 7JgBtYJT4TFwGn2e3WooLxbHRaVu0bHHzr0K/dv8oW1uN9h8yII8HUlj82Z4s53sLV4WC+O6Ki1ZPyULy8NSpVeXP7nQPGXRGKAM
# DATA j6Km98+Ra6SI51JMYcIy8gL5Y1yjkuwmjCvbn+NbazwqiAZlmE9/1L/awmTrlQfElbSaDcoyn3X5OfbSjFgZkIPaOKiNg9o4qI2D
# DATA 2jiojYPaOKiNg9o4qI2D2jiozQsGtdEGoZb2ubX72rrRjOE3utfnUxfqsQL6wKVdq6dSZlWqvbux7r322CTevYN2/uGt+5maFw6r
# DATA WHIuI8phpemC6WueWWNOPrhzw+7csHXyxZ0edqeHTzs9vFJr8lJOFb+OmguluSxwc7L4WvUnLkAvHVpzePNhFD3hE47SZs+oNZeN
# DATA LRenNhdFA6XK3ZZVEsoQrT6oHN2XIDunzxsrcNuYSrU7gfacR3OkaHB0CZpz74xwqHkqPWyqlLJhL/cygepLEJ97zK4vlUYyQVRv
# DATA TnWCxo4i1K+7l6A791COEsMHSKacSrKBC1xKubL23Ps4ax0aATq0PBnhYLKQeYm9ULNJdMHqc8oDY6TjM03GnDJAdrhVJ8ScmqUM
# DATA QxcwzfUglkR9JgovEvCQUJ07rM+9USlT1+xOjnRGZ6iGcHAIbuEwYgl53IKFKjI0BoOS927cM82hANzDYLEtKhXVEaIy8fr04yTC
# DATA gtXgSJ7k7uUwTCU6miik1Gq5DorKOxobvLmiXU2TCiyxH6gAqHVQNKW+9OEbnKgT8dDJpEd7NKSskgzQuaKP+1M3OcLJd95mQOMJ
# DATA SwHQSD0v8TM3Uj2McBxQneKWSavcIePO6bLxz/jJY4ecdPZ7Zr87i/25s9i3RUpeow4QL+abhej1HMk3Y5Y/V3AUiJ6PPN7LuwYi
# DATA ecXyQTdeTuMy+JCZyNFFwyFtOaizkiGtTQp62vQQx6pMdZCJHwunKOGpylxBYleDlKLa3Qhi4+sTeRg0AGyh09DGe95gNoxHyYym
# DATA iMYmGlElTyBiM44GA0i7YwztK8V1sr9GJe8nbZHbJ8MEm66hpdQnk1RhDphno99uR+MtGGh8FydGx+J92EUUBMWOKi/VGsvsYpOP
# DATA z49EvA3hKIWWepiyhLq0EK3xPISE9WTd+9kN7eXe/Za0oJTMy5SXokvee0k61fafiAsx+0fH+g4ySNoX2EtQvqH+GrYBhO2pG6Gq
# DATA zrIh8zF53kVirJ7B2WrOVrNHBudsfXGdrauZk9cp4fgeL1bq+qwE2PjotQWlhLQewxEOoN0m7Sdz3hTYjcCASXaiacdhyXuQiQHi
# DATA FI6otBm0D5chOw1CSz+QfZrsO+jFHS+l6X7HeFbavJUs0wwUzcUNNSA5xeL4yBq/rPUhJqNwMtE8IT5cgvfA67PESFRnHBdpl2qd
# DATA G5WUPyk/mfJk6R8zIKK5wjkO7EjE4cjTyv2UDAZWCpYSIM3iOVcT+fyqbAlQL7fuMB2l/dSrCXeYmfsOq88YMQcDvTQawx+aKGtu
# DATA /nayG7hVJYer79lns4eRWfxp9Z1tttNYI3siVoq+87akKssHGY+1t1BWoG0/H4aGNa7CtTaj5fkMJ13jhOcFf3HHqxy0cmAOJMU7
# DATA g03rl6V0rkKTGefEPZOA+RhLXo7ZYLsPEcd4AiFT1PvMbIW9VlSanAWRGC1iZqY1SGkYGybdiP34U9izMPy0BScoJduZCAekkeqM
# DATA WGhIG9lT7xc04JZs/+qGvlTPbJNjSyOfFJM1WsIMgFcsd3Mjomcsp+u8LbtV8WSVb8sSerS6hHQ1lkJ6NGYfbL6EqBlzRyIed2Bf
# DATA oJXZJ/tH3KChJ3VdWf0WO9CsgeB5WQURqdUE6qOYcqB0sYNRWSnnLxs7BTe/YB5sWjAPwsmARWXDwVAXzKOkxzDWEY1qrJl6iEke
# DATA jaD7+blZybt3kMSYGVPeG7d+wXZ9c6mMqX/B5KyrZomYHp67POyIX1l5ZH3vluXx16vLQ/fiUh5/TQbLQkc263RmA1aTxSKgOkmo
# DATA GoeerCqWHvVSvJKA89g0ZJS8t6l1HRWoCMkMSeKBqBwPuRdLhkORfybjYigsMfopRg6a9eLzF1SWoptfTA83LaaHs3Z7vj97nUWs
# DATA VW8WjT5JjrIeTItxlbwPYprudmfU0e/LUpSRT9arQpmFB6Y25VUnnAkd79xlYUf75ndib27aib0eT7q8Y2AEBxA1jpHVePqieN2f
# DATA DeNuEQuFLDGuyoNHnZQNe0gLTWGZfxBqLnW2zm/z9lDCprejkMh4UtsmoIUM99C5y2kxQWcqrbz9J9sYbfvPXJG8v/t+ojccag1u
# DATA MfnF4ualf4ZahjRjQXboUlYLp5fDRHumPV4ZCy3tJ1EOhfZ/HP/LyZfHvzv5DVhlwJjR518df338r8ff0d+/YzzaHz2GnX1z/KeT
# DATA 3yyC0f4rY9S+Ov4TPft7j/7iAI+/KVCIx3+gb4w+o/99f/y1eYlNUqOb/nz8NT4pjtq/goqG98t7vz/+t5N/dFS0ZwDKbbY58JbX
# DATA ZHqosauGzA3xYiGvFnhmxNusIph4mgUAaCjcCSwjQx2AwBnQgY5BN1BEV6rHkynvGcNzPVnCMk4BeDrWktOgLI+mIHa+w6fZvj7u
# DATA Iq6anjZfIJeHUKPRIhwk+xnii3cY8svnOdy3e3HWTb8ZTy18x8Ux1GBKq3MbqKGJjOCcDQ6fdnppXTg/7T3BgHttMi6wo4vm/X0a
# DATA d8z0sqCNrDTBYShkJAxZJBPdndrTivmNIo0/hUpKlHVOrPNVIJtKliMnEXsWmTCrjwkMqYgEr4HBarrAVltfL1cbMXOt7LoAa+uj
# DATA 7wBrbvy/4PFfQ9jOMOy/EMt7VzPkX/iIv9GAv8V4f/nDvVTEfNLNKH+zms9lcNvyCedBkjPEQMdMqttHCKkgZxgnM3mVxHUqQKd0
# DATA GGLhyyy9edIvtaMULq1ogqVJTjQN1NmxBRW9btwzbDdK9pGnSCYbMtsmylzjbTU4skIGBfslos4TjE0KTcZ1TLhXfGqYdwIJbS5O
# DATA eQ9VOhUaFy/NRulUTAXkS2Y53FEUM9CzpjMKYRiOZj18nthGgvK8wk/ANs3kqJiMHLLNIdscsu0SkW0bjC4bTXQ2MYmv0K4/i1l/
# DATA XqvegdscuM2B2xy4zYHbHLjNgdscuM2B2xy4zYHbHLjNgdscuM2B2xy4zYHbHLjNgdscuM2B2xy4zYHbHLjNgdscuM2B2xy47caA
# DATA 2/yg2qmWzwpuC3r1qPcMgdvya87b0tvIVvWqtean9aBYrXvNatGvVgb0T6XiNQPPL9MvVc+v0Kd6sVId1FteUPdaZa/S+LRao6te
# DATA NfBqlbd9v/VpsVmsNryKXwzmsjRq9Srd9hz0zG/U6tXaMuhZa7HkKmWvVg76QaNyUK2/TV/zLzBh5SlsFUpBpR54Db/oN4fFWsOr
# DATA Nb1Gueg36EvNq9W9epO+bBwxv7oQs8AHJK7xabFKhVpEXtTfowAQ20GVLuRocbyTM/+yqNeor8DcqQrciSd8wu6pVPpKhn7zGwyS
# DATA Y1WDer4FmGApABg2njxdRtZ68nCzma/2vR5/1/0vy6Gy+Gu1SfWGwtgSG8fNSGPjpEVa2LgoaNaCII+No5tqlXoOGzcHkhNsXKvb
# DATA yrBxtU49CBoZNq7b6bR7GTau1a22ytGlY+PQ/k7HxlW1USAmgX5mBT8OyZzzLwY/9Gr0p0p/6sEP7SDmeHHvDGkqMS1gKzDi673P
# DATA ih301Y65PU0KyuU78848cfcUmgeHBV4lW7EipqIBeNX4s02XCko1Ky+86iQfjKf3U+QMEjNfwq5q7eLTXs48005lUoX++IE2+dlX
# DATA FE/JwurkQHbah039cmUBP1dezZczuV+wc2CNKXJKAtlKcBw5x5FzHDnHkXMcOceRcxw5x5FzHDnHkXMcOceRe8E4csriyHcA8YjC
# DATA 34O99+EtaXOU8JflOxRhOBvYxPzw1uNwAhVafsSTm9G8XuYLVC3exGa6HX/3ZcqNzrD0If03umedEn/jp/ljePzwe+G0X+IZ+g6H
# DATA 8yO/FCCE7HjfkkPjmfItpLhMt69Rc9mxFXeI2h2i3uQQtX20yZ2ldmep1+glX+8ZazkaXNBnfZectH5ozgVKHSnkldXMoV45sKoE
# DATA WfgsMezoQ6XDLCd5I1bZzw5PjsMjTKbl8CS0VkbWycmNNZDfFNXjtjCiuiBQ4dWh6dDRETjd4010jzthOguVbBo+rb4TXSplLW79
# DATA QD6uvpc62G6ScEb/RD4+CwrIWV5sKYJ4f7UIos5VEUEko2xy1IUOUTg6CNNMAREnJ6l5QUG8k7DbZDYe49wzNhrgMJo3EVnIFHgO
# DATA OczOXjBqalHJo1Yd4+jwnI4Oj4fdyVHBi8L0iBvK+XUP59JwZRKVVv27OMVQU5OVTjVsh8kMZmRWNp1Z2qeaG7FILs6gyxHqUOSq
# DATA 2czJjAhYlbBLBMOAguqDe4cuIlOmVnoOfDx8hvoBf2lbM0/OpU6dJeAZKJgPNi6Yh1TVi3CrHEED3FIO5YPNBSqRccSth5uNbiAM
# DATA kkHBUX+EhqN1Q3GOEIpVUAyPxmwbIsMtNQ0RHMDaloxv8aCfzFh69Pz6rrmkXFkpnblze3fTzu29GDtnoOExm1jKyDRBoTkfdgVO
# DATA k7FuOr14MoQ46WzsqYJJJizBxr+KeskhJWqStKW7m0T4yrphs1GfjCqoG9gyHucpklzMr6xErEFyyyJ5vLpIzHArZfJ4EsYD0UsJ
# DATA yawxhULfpzBOYL8lksNdmvbAyEPVNDTMSaiag9KsBkxYK81kShKZ2JuIsAyORO3t3AWTj/7NbyuPNm0rH8iclCao8ZiqsCkY1G5Y
# DATA zjR1ly1CMKx5GOfpKFQ9ximP95jmg0eLjbkKmZWKZrgSCZ+yqDVKF57TcxfFXIxfXK3j50FORD/uvFvOu7WJd8uuYs675bxbG3ux
# DATA VjrBLse7xcJbBoAXevtJIqJ42rd1Y/Vr1/m+cKTBsz1gC04toZtiw4jah6yv5bxNanmG0Uwj7L/niapaKN3pDHeV20s3TJmUohQl
# DATA VPO86cqyK8b1U+HdtRP03OjFhjEbSBXeVj0Mecur3sgbjXnrdclf7SDjFSTU8kSV69ioluX9ZOpGEzP94IJryleEXtg93Vc83+sM
# DATA V/ux/FLADgQKLI4mdHcpyN2/4MtSFpZxFMqmGwriDS1fONfLWmYSyo+iwIeLdKpk95VtumSXpInHYp6NaTycyob02xLEOQ0gMVIw
# DATA GFntzVazfDwR96sQY9EPLKhED1ivcaS9tAWZMbANx16RcD+MZdcVtsQLRopmDyXPQO6yelryuNAKPPhZQBYWr8yChF5lqq1jvA7W
# DATA 1DgeCcYKYZJFbCQIsaDICmo4NAZJx/aRNE8R5guhQGmvIqazffBreadAtoappq0jLUHJepWZ7OSMLdQjz2wX0HvixmzDaLwssvq5
# DATA NzyzocaZns703MT0dLbm82trrrQOb6BaNZ/oMKcLFs2wgWWGvgWzk2MFCvkkkmXCVFuh2UMsu8Sd781Tt775kq/8t5zTufsq9aDz
# DATA DUsfC0S45ghXU074WWcW5UI44G/zItzzx/WkmXYSTBbkXUejjpjfRv/q7k8WTvvxDj4qxAVxc+sp/sJp2UBYPDu2ou2xOTj4YXjE
# DATA 0xfoORvD7D4v2cnkaGQWBeFP3KeQxkeyvChzJ9AIx+EBz11K3kNezppqC0rdo+wz1Eq4jMUZxwbP/FpXiPVwstI0rWOjSjBfmd54
# DATA Oh4g1DR+iq3rsgwp1fvK4R5XbjxlmDKqUAfRYH9G3YUNK/vnky9Pfs1YMhDEvuHPfwK6jLFhvwdRDL+cfLlIKftfzY+/Ov72+Bug
# DATA yP6NL/z+5MvjP+FSwTv+w/FXjCL7Nb7jBn7dyd/TH4DIfkevA8jsG/r5K0aZfUsBfIffTr6gYL4FrOzkC4/C+Iou/D0uAo3m2GXP
# DATA hHWItPHUC/4QlivXtfcVEEnDyROs8oWjqAC3B81KJzx3HIcy/cEgQzNUHJXmNSToZXizEQfG2uSzeMBsVGrRIe/mpIllOBVIaoSt
# DATA +tSZraWWCUw6koHSQctsW9HqMK4aXTZXKpdHLuvGcg4zNXf+WF3hirpAL8O4Z+6kSic1cXLB8DKe58cpb0BAc+CdYTqqjmC2Wald
# DATA OMVMdza9mJ8LB+JUSjv9qDuTbSIDYcdD8oNBztyLeaz26vlBcRiPYGuHA6rc2EdyR3t6GZ0hVtgkooAFpBCP0AWLGagsI2mTA4Nv
# DATA 3rRqrjZx8k3tuvBlayPv6GXOArgwC0Bzy7Yf+F8IB9FVDvoXPeZvNORvOeJf+oAv9TGXeJtediOaz2Vwy3Ip9iKZo6fikWIKt5f0
# DATA 8vv2OBumfYrlPq+boNHF2KdpLCNGHA3DMSdcXos+Ss4NUO0EdQlLLRqZJPs1ecSVeu8ZcbZ0Q2wZ55yqFB5lxwyvkwEfQBBxlx1q
# DATA w4CKIEUsvS4O/ODlT0bJoZyO6KrNpcBGjSMu6n4ym4D9xQyquB0PkFWw7hi0QuMR46ZgLIgGAuO5zBkCBXIaJcvhU45j5jhmjmN2
# DATA iRyzDUeajaY8G9jHV2fin8XCP6eB70BmDmTmQGYOZOZAZg5k5kBmDmTmQGYOZOZAZg5k5kBmDmTmQGYOZOZAZg5k5kBmDmTmQGYO
# DATA ZOZAZg5k5kBmDmTmQGYOZHZjQGaVZi1oVM4KMuv1wl75GQKZ5Vact+WY1SlPyrV+vd48qLZqb9fnEWSVqN7pLeZk2aesrPWDZoM/
# DATA VwEZU59rlLH8udn0fMrhaq089JvlIv2rPvv68xzUi3K+26ssg3pVmgtRqAQUhXLlU79R9nwfCDav4penPtzGzdPwYY0gbHSWvimo
# DATA L+DQ/EYALplXrRRbNc+v1wBB8wPKOL/K5Lda65TXdar19nJamQVRK2I6EEKgX2q011oCMqO4ZCAzipQBmQmOLWsBtWqvUdk4f+tL
# DATA XlUpN7JXVX3/El9VFSKbvKpSb1ziq4KKnapm+RJfVWcUnU5V9YIzcCuoHHdpGionvaMFlatV6tVmNw+Vm0fILYXKRX7U6AYZVC7o
# DATA 1qNm1UDlOvVO1LGgclV6b7N+6VA52V1YlGUGPcxVeQbh6dUpY7s0xfyzn5mHwr0VUWceh4VF+lttGf0N/s/GwWGhLv5PFfIw3Azy
# DATA Vmqsc2vq6VkW6PwCiW3e6/JZ8GyqksmFw+IWK1xff9VuUgfWzTu9trPDPHbXYqlqNRjOyqo19txCnPPToku0Dh1jzjHmHGPOMeYc
# DATA Y84x5hxjzjHmHGPOMeYcY84x5l4wxhzqQjylGf4khBY7VbA7Bju3d/czMycZp3tcT6SX4vPLuPqR1fKl4e/dNc0+7u38BT+qGu7u
# DATA Z4pLp5WLIIYqZ74YcTTmrlqMyzufy6u7M1l73rMD+pHg7nApQ+Axl06WdOx7i/7uj/zgZT9AdHRodyWA9ozmiyhUEzOWm2UF2lEU
# DATA dVPw7vQzgOSJDEFqtJd60aF0IGM5lSdiX3SJTzDmkoOMxinGPW3WT/BiySpZfNrhCd1uSRYfdnbCwkEhpkIIX1aG9sHuj3Ziahrl
# DATA 1+rlV/zdQhmbvrjVY/1pb7h3d2d4d8+v1cqvfXjrfaqSfMSSQ0UGKcOH86k3SGjOOrxdL+/+sFLbpRlYl/WsdiqFD2+VcTc/pp8Z
# DATA /pBuXLzpTlZzJMtRA3ZSjrWqOnAe7XH8dpB6Rg3++xf/hIxN7+DKy3vLCnMnfjVfiK/5wStlnZsc6p3Pd0ufJPGInmVwoURafXx5
# DATA ySt78ShO+0oU1Q90YeK0rDhcBID40xFUJgQHgOcZergzV2GKulbs2tWCGg/XI5MtuxTJO1zgVBJFPaug519bZzJyy0PjycL5DOMg
# DATA GUPq0LFWztDiFjpkzVbUlc7MuyhwfR66NH2KfsaKo4T9SIepH6IBF2EZTKM+iOaUIpxSxHqlCOuYotOLcHoRW+tFrNQpvRQdiQez
# DATA adYAeNeW1vSUkd2IStxEGaOr0LEXY0Vk3Cdixcwp1+NSpluv7zedl7lghN7LrVfUgrkSrl+hR68GXFakn+JkOfOQjLD3jhp5T1PS
# DATA N8GYKGVXMiX9WnmZlH7VltJvVMq2lr4frJbStwwaRJ8jThMTmlVxtcrL6edutvLNDmJBLZ9jdrda1vbHal39GsezFpx+Z53DrC8J
# DATA c0F7Xx9gpHTzQcS7yigWZhBaDt0qv6icyZhQmDRwmvLlph0f85mQK6f3svGMh0KZgNy1Ls8VyMW89iHGTW7x9luzq5fzUjn46NFA
# DATA O6FuIvfm/E8Z3jMrl5V0BOnJFCbg2UUivAv/nkjdKGNFW/K2cobRmOnShM6y+3OdPJtBEP7I3aIEeKkKs/YMJGdYT4PhBizmoBkE
# DATA qzRo8qIzNhVskf+1nBMmGZibP2Ak1CsU7NvSQ5ANATuVb/Dsi1vkLQw3L3HzklPmJTn7001N3NTk9BnHtUrcYYxHBdeRQOYMMpW7
# DATA N81ERIAHrPlk2hqVXpiyyBUEp1hzzIhQFUQ5bRiK49IIoWmxhvnJxRx6AdtsbOy38GhtA0z4mh+I8FwkhFm4StG+KTFUoVMzpWFG
# DATA F2VP+ukM0dzn32bpEY25I2Z6UQKlsygoCJFMj/RAy0B67i7SJzrQcT+ZJvuTcMxD9TiCIa3kfeMJS49JEvPD3jRkrPJ7yUSUddVY
# DATA Nw83FUSyZflJasUcsXBo3JGhbztUGGRsE1Qdm/jusTp1CBQ59OHuCT9NsBL90MaLwkMOwgBLrcG3ty72cZeturWRnzceJQUGKSAQ
# DATA 4dQQhKHiPzWg5w4Lwin8hdYkzpT1hGWb195TxdJGly18AqvXDqX+rknTPeywHyUgt84nS8yEPDd2QVXRVGQyCx/Ava/ejHwls60P
# DATA gq9CNkgW8A8A9iLyWEvusGwbjJoCKtFIkgLmHby3ySxV+aECjikf7h0kcZclqVmlDQAFyVIaoBImxg4htTbmk268O2X5lJ5j/TdC
# DATA E1EOcJmU6ThjQT0nXJ30ZBYGHbrhMOlK40bh8WVTVp4+PJf0evCp67LTGtZShgVvPGuThWI9x/pz3AjDLiwgb8J1WCorjV0ML+ZX
# DATA eiCx06BDlnZKbXJdEh8BDa7gXlMMIlYSQSiTF1LPEEPbi7o7SuuYnu/NBoMjxVtRMWU3TsoVVdI9zJEKWVlQ+oTDfqLUEamDxE5Q
# DATA KuJJH+1QCgx9/DyiVgzT58+edrQwZ0tvrAbtTOfn2nTelhV2zerQ9p7/9bCwxxgJNOySjSqp7+tpYTdHTfqZkFQ9jSCR7fvXLK+L
# DATA hIrlFbIvmik2rzi+FCmm3G+s5o1C5V1oZARJjUjFrEkGtjs0GutO7O77rF0iXDGaqrA+sUya6H30O+55M84sZ/QekMwewS4XGhnV
# DATA m+xemZnAppXd6QksvBhSZEfqptvJYFXzFHsZdi6qL08twmUOxrWYELhiDcl5QX8cFhjLEI8nqNFpZJqZKDiHZroq22zIsB/iLrJz
# DATA c95WsrkhWmxrobOlzVNIyakZi5JrA3dhnW3B1nverLwMa3YYtZX4tU01+1+Ovz7+l+LJ3x5/z5Sxb46/O/4908Xo08l/Pvni+Cub
# DATA MHbyJa4sAs7+T1w+/h09/DUjyr726MtXdPEbuvwdyGTHv/P4nj8w4+wf5L6T3yqQ2VcgqdELvqR/f6tAZhyfrxCnk78DA415Z78/
# DATA /p5+oPv/6Nhmz4otK40cDU+Lr/OSlSFvYh2I5nCiLs6Tt4SCm6LVI47Uyn8KlUVmyIv3KDlgL084ybxKFgkRzWMtyuzt+Wg4nJlt
# DATA 02YdxVXTzJYUzOURzcSnki68XF2fv112EJi7H0YpjUAdGbC5kC4YbSbuJdHzh2tFFv6YWuDAZhsV3oVzze55lt55NjMwNYAXjSGk
# DATA MxswhaN9hL9xmkK550A9kQiKnXP/wU/pftE0L2hOhd7vYiAmbP8cAF7s0cXBAs9sw5q52sZZbHbXRTfbMCmOc+asgbNaAxprdjYj
# DATA 4IVwal2hAXAZ4/9Gw/92o/8VDv5SPxdywkKdXUsLugyy2UIimW5GWZUuRguMM1lW9qh6oqa+IqCngvf248cPHhXUwVK1Mswlw3tG
# DATA J2Q/8MoOJwMjNJwSGU1pospSex50nuoxd1O8makKHuU1lMHyBgBSFneAOcuMgDzgbDyJuvCN5I0C2xgocDNFZ+HBwBh1lHnAVgE4
# DATA VGIeCnKK45/SazK6GTtV0qOUj1Kqe9qOb+b4Zo5vdql8s83Gmo0mPlsZyFdr8Z/F4L8we99hzxz2zGHPHPbMYc8c9sxhzxz2zGHP
# DATA HPbMYc8c9sxhzxz2zGHPHPbMYc8c9sxhzxz2zGHPHPbMYc8c9sxhzxz2zGHPHPbs5mDPWrVWvX5W7Fm11+i1nyHs2cL680boM85c
# DATA lXlMCRPaVq2SOyzm1yv5XK8Ky0myvZnLuG4zCqLeHL6p2gwCQXXN45tqksVWPOTdEg9hX2XxqM4fWqtk0ajNY+uW8cLqFi/MbzUN
# DATA gypHSPurWrfpN6qLNadZo6rT7Euds5IX1tutTriUn7YueRUhpV1S8ioWzWvj5NFDF5a8qjC+Lil5VfX0Vsmjh86VvGqlciMaSbXa
# DATA vLxGUq3752gk1Wb53I3ETt6FN5Jc8rZuJEjeeRuJnbwLbyS55G3dSJC88zaSwG/eiEYSVGuX10goFudoJEGjfu5GYifvwhtJLnlb
# DATA NxIk77yNxE7ehTeSXPK2biRI3tkaiQ1sLTe9WhAc1Or9aqt2UKzVh0W/Vfdq9YPqaQDV1Y3gLDRMtnQNDZONZouGWW3XK83gLDTM
# DATA chT2fIuGWa1HzZqhYbY7nW63Y9Ew/UB+vlwaptrMK7M7y9mjlt0MH5Mn7GSi2061Fq+xL9k2kQsV89fFe+a3KiwumTV5yazUxFYZ
# DATA WTTLhaoWzNeGXOfVs/xjeha4fLNhdjfNJvcn4TC3RndactUzS5bnF2/QK/ULeb54d+ZFXLVDUl7kSxGJK2AhECw1LKI+VbXLLxe0
# DATA Wi14YLaDd7LHaEmq2G244Hte3C60kvvpaJ2O1ulonY7W6WidjtbpaJ2O1ulonY7W6WidjtbpaJ0XQOtcRHPux20FUMTqHExPBcfU
# DATA DCq6ctsv15pBo34nN2dRj/HhYTymEYdkmM/GuPKyjycrtTuKjfmGOsYO/YDRtD84MpwrRiRSTKhevYn9/TsVxiK+Fb8uSMV3cc5c
# DATA TimPB7PUg2Czp17Ez6oorXr+nlcJfmjelgntyLyU8uAgYlTnDsXhR1jj310Wks0ytM6ZOkEYJwiTE4RZPHTs1GGcOszZ1WFWKilf
# DATA pmqM7qwhByHtBcXFSg7YaMM7bywJmZujY3YVQEMZKhn0IQMZq3Dw1VNAgvrJXDef5pBtcCMsBQn6FkeQbyrrOw1OcDVN0AznYAmq
# DATA zwibBUvGGBR1Erydv4lfPw2IaAVnkmJfM6kJTk9LZYtkiLWBHgBeUTEJdt47Pb76ORNZc8GK6WaZvmFMtR3E7RRCiZAcyewW6rrG
# DATA cXRadckCycCT2SUT9cZpMa+vifVKyJ/pAvSUicdDVcjPPPRvGenPWIiR6f3QM1EdE5YHN4+ukdeBbcBFGg55DsDLMywIo+aaHZpU
# DATA sVo0Q02wN5KmNwXvsE+Vj4zDyX5khaZyt9ejvrY9m8C3gedocjWJoNAUT7XAj/JXy8wjZVluVmKiKnUkBjLrYNr1rOTdT4bsFqOu
# DATA r6DEekZdo/+UiS6pyVxXnggnShcps2UyyOyQ4jWbsG9ViQ9tQA183pRiHPPETQRWTASczf9C2Pzbkk5uilKkvVNiPfLkrZhHTFFL
# DATA 5PVoiMSNWLWH2tYwWss+uT55yWdLXe00dem5PR6XAT5ZFNC8aPjJMh3SpQCUXNnpLTFSkZcB/t6EPa9NhKV3sKrn2jteF9PaGBpb
# DATA yn0r8h/jKmMWHARIRDQ+w6mUuTI3N8FhPsqm3Rqv+Pbj994tePcfPSqocVjaCw8LSssdEEuZF4nQ4hgqoaFWUmWlRioFI/sZp9m8
# DATA QYPtuIHHUwzba4iKj6QzkA1v62GR96xIqEqsU3QPSqAjJY/KseMEUcK6EWh+0agDRdBRRPFTeqwFqr1UXft6mU3kWfOqrGvRnPkO
# DATA 5JSoa8FZsaZ1tBVMkQ1udcAwEn+GwEhh9ov2PRvQkyMlialiWfIeaE4NYs6rY7ojC71eGA9mk3U0y4cSDBauVvEsXyAL3O6vnQ3u
# DATA bPClNriqJM4T7zzxOetupfF+c/TbuU5jpM5wzqEnnkLjgRdfTZxi417Cg2RefFy70OfpZ7MxcIIl72fYI35kEC10R3fWgYjMEGOx
# DATA kTY2/nYmGrO9s7GQe6ZbIM0TX+++qg2/RzjmzQ0b+hWpAmDLjEP1Ba/eNlbiVHrv6QQfRZgbr+qIs57sjUlCYzA17P7SG34qY3oP
# DATA 1OYVt3wAkw2pFC1uFpvGrbfxztv6/TIYzUdDGarKgDMWD7+pe/fHanMi1+CCh2GlR31/QmXG2E+qatMu36nGiIIng3FBS22DcwdM
# DATA cdqXcLsqWivi8V44ojrVtW1BE5l7mQT+3O8SBdt0M/YXlegkgng3Lx5oy+v0iPwsnkxnUFRnKXErDqqA2czj2sqS8tynTJKBicxP
# DATA xqyoYm6gSh5NWSV9zIMnZdBgoKt6asXntiqo26rSreDSr8d+P9J2Xpb3YvKF3SEN+nqWk7F9tJK4IrWn/WQ26HK7FHN2BMsPG88x
# DATA tRJ1dSngksf2JVnAg+RoyEGQfQ6edQhxeEuGHiz6T5I2D5xKYn42YhaiCmkdEHyUHCq9cm06h9O+jv4HE5azp3rvsbiJOLt5vUX7
# DATA jdnpTNY4BRNqbzN6Kers+B78wIzUzMYFEgqQRX07T4xAqh/BwU7DeTTS93YV6zFbG1yXmPfEFa3SE4p4Pvzqxr2vPOuImF7PyLgK
# DATA /WgwVv2ZLHhafRHL4NNAmeSgCuMofIISlh4TdQ9rlt1oiBfYMywFVqBQZD7IWHi0AntqpuwYG3xu1j9RP+Phhgzx58u2//zzjz7/
# DATA cHTrpR887/9R1keDj9FhxKMZoKrjowt/B9Yu67XaD9S68dy/fjkIKj8oZ//9oOz7jXL9B175KjJghjZHr//Bi/nfX/7lXz6cCSGi
# DATA Qx1I3OVxBpXiVsp7kYuM/cgqiHf/3Xeo1+BlTmrfyaDLS/j0QInCekmkUsi23efDNvr7J2Qf6s9J+hKPXuj0B3HbU5cf0Fd9y8Q8
# DATA mM7ayj+jr+BIFoYD/X1GpstLL33w8N6DB288xAbqW7duvcRnbF5SGyx7sq+anU07NJnsRq/00lu7vJsRJ0NugcF3m3rF26D63u4M
# DATA YprB3Lrzkmy17qUl5APcfI+ORp0dPFTwbtF8vXnL2oF6i51CRYRezHLr1u6u9i+VoqfxdMffvfPS/L7PfNT4HNnH6iF6A/WOhyN+
# DATA cxZQ1EFuFbyfq8gsf/dHhZc8z/tsKqdIXvF5u0NhGD59fdbD3ke/Xm3WCk/IynwU74/CwSu3Hr3z1t+88+67twrptBsnr/z8Fl2n
# DATA 4eFW4dY4HuMf9f2jz3dV9qiNqdFkQkPPL3+pN6qmHKB9gRfLZePr6iyRPcR7udNa+vkuxoJpoo5VqPzX0eAHX+OCOuKX4GAUXv8X
# DATA cnioFKePwl70DtlF+zikgNtLyK/7WMnexZ1z17xXvfKyy3f5tM3SNOgrKq6HMGR2VHzn30j3Z6e25oPyPn8Jlfill2gKDTflx0w3
# DATA 2olH6ZhG4Y+l0Hnyv/sKihhZwCvouAQbgD+U2JpIMYXauVW8tYsfBtFoRx6khAR+Bdfw5CQqYT8BbyPemdz6+b3i/xgWf1Eutj4u
# DATA 3X7lPxQ/evlW/oX4bxJiKvczJOwNFP/OrXdGBzjtY/Uk/MytXX5GDcR73NJzidnViZBbuLLsUM2ffoyTuhTTmvcjDxt61T/r48Dh
# DATA etHTDtm6qUwkVQxgb0666A3QH5V498OOeieqzsfYX72zu5vL05RiOg1HHVRFfrzg4fSAyU51dZeqnedvlDtqqqswptFExU5f39Px
# DATA /Hn5I/lB34g933ITH0q89U6XiuWWejwaHcSTZDRUe8Pt+2g614v36d7PPt+VK2+MDuRIkJ3U+UoQFntUAz76rF77nG42sdjVlcbK
# DATA Guvlc9lj/bKrGs95MgmnoeWAC3/FZF06jXhk50D2isVi5PsLOHrLkbxFdh6elmD4wmT+wtNyee7S3i21Z0WuZe9bnqyfjtLZGMMV
# DATA zS6saKpE4T8+7fkxpUx6Ct4xuEOvKXj+7nxilrfWjz+ymu1HP6IncWr1tJjpDLerDz1nxYyzvETDYzTqqgOopr3OhjsoZNxSoskG
# DATA dW98zg9lj3UIyh5+GiVfCeobNN83rGgsa8J/hbUlODa8oeJ4/TjpPMHpGvxDlY8enBzx9Kkg8+UO10ecZEDBoVMWmB6Z/iUVJHZg
# DATA Ud+raHmwZTCnZXqfWiS6I/QzuKT0zB8+aJYMxXQx7YfYfyXN1fR+exTZUcQXxZGlTJfS4wi2Szg5+jELCyaTIxa2i5/u3aIXj8LO
# DATA DAfKzUiOzpumql19c5aBVGofKyuGe1Vzy65327tl1zTziPaZJ+hOkrQEQtiODqeAKz/5+IOHP3n/3f/k/VK+3X/4xr3H+ssb/8P9
# DATA dwteOQHSw4TJqaOfe10OLXsFdU+HEnlqblE4zNdGuaYGSrTD0idUcDuqyrzMTTN7ydROOGe04qntWVZiiQps5+e52/DfrS7XEnSX
# DATA 8hQ+FcW9i48m10tZru/hsBesyxL+qtGA1I+eFhaDLhZVleDQdX/1Cp423/htxpyWl9M0u9idJOO9e7C4loWb6iUask/3Rgm957CI
# DATA mW8MkEwqoVDJFVFyt7hHMwW5uzRAxJKqCJ7UNq8ORbcafIeZogd8/IwvysDOB/tRAc6C6WwSfSxbKPceT2bq4LX+KNbnXrVckHVT
# DATA vr6bL0irxahC1UYU/FTjnfztmw1XOsy5HnBlC92sm2RLzIvZJza1e0mxL5RFP18frerHRplkejidhp2+HdePFktt2X+b5rm/NtPV
# DATA yby8gb15fn/Y/f/Ze/fltq4zX7D/5lNsOz69AQkX3iTLUGA3LTEx27LEISk7aYpBgcQmiRgEEGxAEptmly+dTs4klUy6UlNTXdXd
# DATA J3XmAWTFihXHdl5BeoV5kvlu6742ACpxumdO55y2iL3XXvf1re/6+86WKleYMyAeGvnO/rgkv4RPblxgbi0hkzsVTC/BAZhG9NtD
# DATA dPnoeeQBuq0nNuzGlCUanfD6wDV2kLnLk/A0Na2vb66/e/vurVszVw6+BCkp9qVZrytqub6DAA5lkQDwJirJNiahCCm3krBra6Mj
# DATA 0upv0htZOi6GsXyttrwHGaAqTDeMSfleWBuj6Bti4aNfQDHkxeRD+gc/zaUTDsGmuI2SEWawXE36U0n4FwkYws0+xDScyTr9g0Cs
# DATA uqJvyY1fv/lmQmJnTqlBhdTaCutacgcv7XZCqXsS9F7qo5byIIH7qT0EpsZjRLZJub+OUlh6e4B+3GZHHmgd+j49P+yOTrJOimsE
# DATA G63VQnagBfxbM0lbLVyxVivlTvPy/SdVJY4wiv0k+ybUfvPp/1YWr6xe9fV/i4tLq/+l//tL/O9bL9Un+ai+3+3XgXVIhqfj40F/
# DATA ZeHll18m4A7OV4vGFzaMoY0BLb5orhgMM5X0VjlwbSk2KiFpq9cDsjBFK4hmiqur6hf6NKm/j9s56gbVzy7ig40sJeCL6xPZgqh/
# DATA Hk/G3Z7+RTKE/pX3irWQMB9aIdke2fpIXz85Ph5xMjz9AM6bo7yk3k9GPeg8E1E1BHhGciDQGLKjJCzIT3ja+fY0F6ncEDDfazat
# DATA Q+4axJ9k/5SWSC8MMe1oURllP8zEFIhzwwJoTuum2r07PBq1O9m7CHygGg77oq8omCa+udChrARiUm40R0xpIwNRxeRTgvHBJVXf
# DATA 8eVvKW5I4KESlvKGhFB0EE3JoSotq/pYyBiS2lQ0AOjw02RJhtsYY2DMWMlSVLWSdPlVrZu38tMT9JcpWXwlDTN99q/PniTPPn/2
# DATA 6Nkfnz19/tHznz17DH8/efZl8vwf4Y/fP/tD8vwnz548/xCefZ48/+jZ02dfQpGvn/0BiuOLj5598fyT57+AV/T1H/BnI0E5Ajl7
# DATA 7oFcj9IdjnusnSBTX+IfufCAJM+2BjbnR6bTptKXHBbpRDJgPXieO5OTYa7eZX20c7ba+UG3y/wJupzhXdtcVsIa62Q6FRKOCd1J
# DATA BN6T95F8DLWUWzNiLrAW0PumM6II/+CJmNgIiJbYLXfB0TT/ACXIJkmPRaIn1nRwDDugJEIodrM/KJV5W5SL5VScxejrw94EkWiC
# DATA ZtBN2W/FlBqgeYESkSnQKl5nW+cDZWhCXwLmAiQ0dyRa5G8ddiyJ3plPEeu3btpi/c2NrfUbO3e2vu92ORCznXHYrbnfRXlw+ZbS
# DATA xEe+Db7hweLJq9EGzmlSysHaTfp0BumlHHC2LYuCSqvFUTsliGyoglopUHiX3mgY5dme86u6d7ZYubp0br0vv3GvVr4sD/bOlitX
# DATA V1AOspu2yML/fPYFHP/fwSH/GAnEZ3DivwQS8FXy7FOiBM/+CCTha3j5NRREavCoAs/gyYfw7FHy7CmW+AT+fqrV2EQKWVHYQziU
# DATA kpoEuKi0R2QLrw91elFlZk2liHSe7lIq3k3RYzRv1OtIe2RedQV41OvtYbcObaV78XlevLIYTMP/8ewzJH1A5R4h8QOCyMODkcKc
# DATA EMmE8T/Fd0gQf0qT8SXOF/x89tWzr4AkPtG6bhBTSQ/saEsrqaPPXkq+3RQdNBUv4+/lWeuDvXmKq/MUG8b2H2M3H83bfUPi+S54
# DATA /svnHyNZ14snOgJLg03aF9ZgU0dt/d6YMHro30A4h3HyC9kEjsVHr6F3epwqd6819uzq1GydsgBv62pjS/nCC/l7S7RXWD/+kdz9
# DATA QX3vcrkEh7Fuzl6t9Q9VeHqpXH8jFWVvoB7nCtGNr4+gTkekTIbZPUtrKNjXauk5ewCbV/TJ7vKe2kkwa+UZQ/fH23CONm8eivyo
# DATA mr2T0Hd4mJ//6tmXFUMB1Gmnk/8ICj/CiqAYUIZnj5EGCH2AytVc/+H5z2GHfY3bE3cu/P6lNasMZBg7yTzWpT08yWrc9hTil92+
# DATA bNTpkzDjLNCE/AGOFix5QoP6XJgd6PHznwOXY/dYFFFiaEBkQ5va8dsYmeNhXYzSXejo62WdPlwZClJdVgHOoMRUGn+RPQuK4GGk
# DATA jSkrgF9pAot7GbYlPifzBxSjf5vNkEIfqpdSOA8vpd/wMJ5/Elm1r55/AnNC2xivpc9ob/2cz238/qLb6brzDrYxTNgTnkisOtiy
# DATA z3+ecAl8qHeCLDd1O7baIKWWxoP3s767vsUGbCAX92rTfwNVsKv0WXru+SdI2WFka5sbVXMY59gQMqJSura52dq8s7XTXFlcWrzX
# DATA 31p/5/bae2vvrrc2126v32rd3brVlDQ2xB0/aN/PGiuI+9BPnVOYmi+hM62dO2+v3yZjBQ2CWfGN2zvrW7fXbrX+9r2d1vb6ja31
# DATA HSoi8m+NiraOs4elFeTe3frv9Xe27m7vtDa37nzv+82le/131rb+7s21261b699du/H91q2N22+31m+vvXlr/WaTsGbJUMOrhZKr
# DATA z4XFVoh09aJBRvlGoG0Vg0aXN6oMhauAX1evXFm5EizRvzPtNMSGt+bzn/EOgx0MdeFL/t5dFNOA6j07BJM6b55RCEe4qzcTMovL
# DATA U7hB2FF4IUKXkUn4AjbOV9DvJ0hzvnz+S2EG5c0jpWuJMH7SX8vEVzIW+obLapydh8ZyXXiaiwCtxu6ew5+j6Ttu9iYT9oGGp5tm
# DATA yDbd24Wv9gjMjr4rJPnKrbUlxraSZVsbZtkoBxnnfjYadUGmT1OjC2EUSVJ9KMvtAD2LuwccWED4FdpnVtHQZD9DB2LWghCTgurg
# DATA pj9r6PQaztxtbucdtKJphpQrwBsZvkldiUf6Tdo1/eOlsGxwc31ORBbuJdg5QHOe8Jb/1bNfE2XFR0hrkRR/hqoIOArAgGClVVX6
# DATA +S8cUu1cx7QI3Ad6KvOXh/MgI97OxmhCzyOTkfNekp0oh0lVGN7LCTGNXxFf83vsHHIP3qXylQwI/4Hf4geAbCaeIzjwwF/ABYcf
# DATA QXV4W+GEPTFLEp93ceso7ts8My9XwRfQl1/wvSGdCIbFN7C/AMKKq06UcecsBYJaHzVeXUTd1QWBjgVCvN7UTa1RLMXpxm56c21n
# DATA 7c217XW8jdK9ck19axtlSm9np6SzqySB9tFrT1tXZcXVq+hFC2uF2/QPtHJIuokYPmEGBHk0fGh4aV5Q4CyBdH6eOB03vJX0Q/2p
# DATA xWUteJAUaRFIpCW4/kRTnGOKT7TfFa2IdwrosVTBTzAQJ7NPwxa7k0C5bk4Tgto5z6uBbU7GKK2MzWhpy4rbug3Ds44vjoUVSsBN
# DATA k2UfR1Wyys9/Zsu1LiN5BgZWmt7CE1M4JDIe9roE/wOzT3+qpeEALHxCHVa9556t8UfqYip7akz6jNWY57HG0LiJqriSP23k05WW
# DATA az0WsVH+U/1xLy2xQ3C/2eHC6h+lCVBVWcOB5zSYdGNzjStAQfS7vcF+u7exef+qeuj1Ggan9zB8rmZMuHv9WHUpnHjZ4QhVLgG9
# DATA omTEpATlMk2H2l62YpkEGCxSm/SB6S5dUhWxbQB9vPBKk/NDCmMqbtMuqYkUCcXKIHOK45cVEcmPWDEGcsIXpDR/Gr0e6AXfAtcV
# DATA H/WYSOzPSbyzKUTC+oknllbNuhCcY69mJHZJyAy8+A2NHYSp+BXyr0W3QwF1s+4B1S2b0kq3X5jQup2FclxAT9sTlAWti6uWPPs1
# DATA 37yPqes/pRe/l7F+Lqv6e1oJkl9uoIShx3V7fee9O1tve/xSbIpVuo6BjFd+5+RcWZLiZfSdZcbxgFnoln3jeYy9MMU5XVdBS4Zn
# DATA CQ0mGJFVDr5gBr3wI/KPbSwEXkNn5w711lrBCKsderVSaSZ9IR2Qtf/nhORwFk+faEOu7frpqGy0FEWc1Ick8z5N3l7/fvPdtVt3
# DATA 15WeBB54njokCej817ZQwPpKjKGn/LooGESdjaCGKcOI9vwrMrJ9RszW16yV+IgEdUu4Et0sa3NQ8Pp9OodQQq6uajRM7hy3MVde
# DATA MT2dOsGemAp//u8i9pG2lKfWWi966g0Avv6xFryVRz30zDacqpgKY1BdmOoX7Xhvi/DturZbkiwyuTiNnxOJ+4nSEQV0jOkxjulr
# DATA HjoM6pcRqdYcW7SUtfLj9vKVq/ZoOt0jjGZsKg+BmhQpGy9byy5MlrB0tB+3A+IhOzie9N/HQ0ZsdK99st9pN5RFj3IxWHEH5Uqy
# DATA n/r6dO5RjWOUS1SfMy55f5w95L+0rYYjUVs4ELhSjeeuCO+DwTj06hWrWY+TlTDJGzLfSjpbdGrGkaA9mO7oIZqs8QP4iTfY0FgS
# DATA t99ag5nbvvvOtqG6qGUcOlbuOSJEWIPGNZdNZ6ibcylAaNMYIzlZT2ijP+YzyhsKDoK+rNkUi8Ot2+PAaAj2IXa2T/lymiTpZe7h
# DATA ZXL493qp1uQ+oRG0eGnMvFf4FumjsTvl6LjZy0QO4oqR0vLFaPCAWMGg77YXQ5nVJuQIbXPdhaYSWId29ZB8X8tJUvJWp4zue4MH
# DATA xYYSZQYgNh67HeVoCldOEamvLR6GrgtRGz//Md4gnwDV+tIit5SUsUkzWI/ZIcgKHNuK6oVsa3gaEAvc4MrOER3Lv/i9FA6Ne4mK
# DATA /mm7sEi9Yo2OppEYbDU2RRUE9Arue+MtXuM47Bq6XYiX8DjzHypX71w/Ed7GKai5Fb1lSe3Eu9bmOrgf1MVUKcDI5UMZWXtOJeR8
# DATA gCot/0Tf7b/fx2h9DfsqX6RecJGM+9tNf4tZ24tU7Wox3BXAR2oF+C73lSY0aeqm4/MVzmM5Pj00MonRx09INrSGUjz82wR3gq+k
# DATA AzwPqbvc6n5IVXL4KuaOGJW6TDC7RL0RrYHiaaiiXbW8hDCX7pXL8Sqt4Xo7pGzkteiXdBUoRQH2YNcOGZFpw3122IWejciFV6re
# DATA 4+hPbJXIvnLXMMFz0iUZg3TLWQn9TdGunPKtRRL73UNmCayJmOdLfzZQx7ErWURSNsRRWhoSQriRXU46wqPn8jSGrJPuOdRVfcD7
# DATA CDcHqYK2Bpw/0Och3GFTHC9tgepIPvD27nwH6v+WC1VI8j8C5fotMMUgKj//J0PFWFUJxJxkZeDOQBxF1jSg40QDNYVk1tkVsYbO
# DATA LeiaQITa00XpBpHZJL29nw96mE/NmiD5UtdbxwcLc10SwJEPevcpU1DeGmW99rh7P2uNB3acFDICTlkyqYahVg5LX9XcyhR+/mfC
# DATA EBsHQGbiH6OFlWaWFBlovSdh/Nlv8d5hqeURzfdjy4yoBqsODRGr8Dqc3WG6un4JdYO0TjL+R0hOizvssunuXC3IDuhnk/GojUAS
# DATA vBOURgL4Wo0lgyhCOP/GNoNogkd9DPHlPEq99mk2yhPM5Jq0D8eIYz7oUwJZ8hO9LmAtHITOaCu6IW2piTnYGPqmbkz1Xe20fdKz
# DATA r1Lzgp9zWEi18LvC9/B6L9zEBlmnnmi9un8QCpc44nsa1a9Ka+65tBbCiIHWziJdIq3QjNoDD0FZfQoFgY564dtAn6658ds0LiOP
# DATA 4oE7SxV6UtpIzs6NJkTZHO5sTzM5uL0g71R/ZuV1IWf7iDjap3Q6kavVbu5K50fcBh6TH4ujyJeoZnisjTxioHhcQG/Z0sbi+2ek
# DATA c2O1JdHiJ44iwvWEMYsVs4sKaJE6eYEcKVxZXESxLk8uN+3mXHAkB7nfYlc4dTL5ViKotozLJEBD3X6VnF319Aq2F8jz9xlEadDr
# DATA aNQm2k4L/p06ywk7KqQgU09qh39EhfLzj1UHqoFsydH3ip9QrYoLtTm/MqNUSE1ehN3cTfWcoz3NUE4ZFbfmlEJeE3lD05jrFWFQ
# DATA BzQ/Qv4RKyvzz4Zz7RTPhVI1WLRU8UReD0zT2ou+kPww54SPbbbJKAkd5VrIaTXmiE5U21iz2+RvQjAWDptXrCyd4ahROGXaS1kh
# DATA Ueuz5bbsD0KVj3Iz9su42KtKkKTCLfEbf74uIgSHg5xD8nXXUvectBuUfwnuBsLxzkoqSMMK5OwZrAExIWn1sVo7VP2jOGRbm87o
# DATA BjsUZq6StBBMQal3zmlSsFiBTurXMOJPyfTBRqNHyk01Cdmnx6E2SiUEdTevPtxzCAEU9clWWrVdMIC/UBKwT4f5Nrp13NfxzWPK
# DATA 0Eypox12OapM2TTDt8Rg1WEOllSxPvRJxkDbDKM9ObF1QvZMEmm1uuYa41XBWaRz/h6Lzw8CHLZh5o6B1TT12J0cdU/a5ENdzGBZ
# DATA 3ZPinoSoKhFL4vT9+wKzjtiG7X4yEeWMum6J6LpeAoqg233m3D3+crvxUXwY+Zk9uOKIKdx2buSS/GNkr5ccHjmue75nRQ9ZJ0QD
# DATA AKyQ/53bEOumTftKC377zs311vbO2s66jofZWN+mEytElOCB8IaVzphxkZK9iLjOWB7O2+SmAk6NljigfMocSvvBsU9rG5VvvrTi
# DATA xCRc5qSbI1i1GxXGqr48bmCU77VA4tENiVXCifTsMdIrBQqjo/FsO0g4dazWjw6+STPw18ni4NVXXzUSsZ5lO0B8K2MUCUEOzu53
# DATA B5M82Xhn7bvrlWSSc2IE9Ad8kFnpovtj0f3BYRkiGqZVIyPdJT+aDMbt5IewJfBip4V8QHHhowymdpJR9HmXUIswe1dHpFgKy5gM
# DATA Tbi5BCMyCah4J4/cCffcM6rkM7ekrR10J5Mk6fklQHWR0lewmNKzogWicpVAZtM+tL12v8XAkqhXbgk3X+KhVXiWMeb/4LhLaeAt
# DATA V07BHBGC0GnillaKA/lhqShbXCW9sNUKLD2YXBPKg0qHvMIxxF1gkZoHXcRpozV90B51jD4Bbb/FKmFWq1OwiQxnWrmA8fhncsGw
# DATA FT5/YOsoR4o9UkbehLi0JyB8fsKeMZ6WiPxEjHr8FwU+hZ7FVyZbIWE5EHIxpDigw5zsGYlw/gHCYn1w75UINJztPe84l7BqEfv1
# DATA 9NnnbMVGJRRw1GRI+iQyFSKwoOBNESSxod3nwGTK966XSh4Wjl7eu+OPealfLr3RuFfjP8tnSxUO9uOv5xm0cv9kZ6SPyHwRHyqb
# DATA mcLxqb3VMgN1t1sw1uAL8Td0r4hwUvzvXnB2/GrK8xoU2cxjz5Tr9BvhvgW7hJzW2IAvHjMJ0Fzgdkvo0QBy/LBEoGCOW3oNriSM
# DATA g9pd3EsuJavl3caqx6ZhxcGs4JngN1PH9xvxikAx+xFtYVluiTfSI0O90WesTZKBo+/HNAvkddbbI6X4naYYsKV+zIfJ8UL+TBT7
# DATA TzkgnTW+amcZLOjcPT72GykMV2DL+8DdhpFvVJYdv6g8X7O/qAQtGGuSv0+tQpbPCuUesHsolMypU7CJ4J3r2tk/9VsRZ8kpJ8AE
# DATA Bbs2d4TfM/4Q2lXT6YbXPhn+YGqcQlpy9T/1D64/c2ZSLjBIu6/BUvhV+eiYvKDWYszflnyr3Y5wGtQzPQNWoXBIlh9ysEtjLV3A
# DATA L8XxbuBY7X8iHeJHHJvp0afAgPNExxP6lItzK2B/KUGHc/zwyTazVwhV7B4e5yXbvoUTY6c14Im4oGbQyLvbaFK7fTVb/mmx3+lK
# DATA 4bnuZcEsB/P5bzA/PAXa+/UPFFj4aRDJ8TWRpE/ovx8/eyw8zkXncjgkr4pdTnYivunNpuk5Oe4FNm/ZEU4kO+4/rtBsP/mtN7a1
# DATA 4wp3m3wTzM3/gCF9SsGVj57/4vl/F+Kt5keFNES1bn/kuBaoQLgGdJ3+mHbsJ1DTk5CN+kLHvAjAS7Mgakxc7Dc3JWDQApcVRmFl
# DATA WemfuSpSO68uvnZVzcrBMe8baof969judo+Q1e6R1wrBqe6Fs/LPzogLNkVUm/2Ubj5yRqQH1hiK9PbiYjFFOa9134VClHhHOnF1
# DATA UdeNvSgsASsjSXO/bFM+cUmbobP8VytK12ex1bx8Jfvsw0CPGZAupcrUui2VGUDGzs+d4VPHKoF0lGfr6OS7SWiS5bK2/hN/hqwY
# DATA Ok3XEPTo/ew0L+1eknqkiT37k1r2cIyq4Pnsy8qXz1a/e9YLLUhj7Y3A3Wxu4/ocF0eoOo4H2umeKr33GZtGyA2VrX/oEcbK/EbE
# DATA 1y3ovPZQViQfU73TRDj257QGdCA1c6NSNXHYjS9k4w7lv8qxu0W7Grn+teZccGn+VKGUMga1O6vKX5n5dCrOSsspHvg8YuN2Pxf4
# DATA 80UsP7SgGmy30MZLWC3RRZ7iAqM7S6tkW31tBxfjGcODdVbSaHNsT634zndPHzda/mZPgjkBwENhUIvxAS+aL8fj7Js6F0A/xBUT
# DATA sedqnSwb4h+iqLI8BQ1DhTd7WlFUXqLFUTv8UjN4WOSKU+Af8EvlJP8VmdXwcidkigRjpWDOfovOOBQuakLEn3+irnYbI8FiBiNO
# DATA MHGuTR3+ppqVXXPA92jsBrQifrSkeBAU4wag2KzKl9osUXTbO+x20V7JDg8zUhBC50tKcziLXM0zIl3xtDEV63vwx+/VeIjP0z6s
# DATA hatvZItHRcMl0GpcW909HiA/d+KswxAkLhTEIDn14lhLkeh9l6BLcQ8RwJlOLsK96w6M1aYma4FGzYxDaVN7A1cxFWEaDzZtNklE
# DATA KSTeFxA7SEXyJUek4GYz0U4SqSYhNzFQDwtGODx3imC5+yvqSzXKYP93kQHFzeutqGTPUBGlshh/Q4uxu7hXG2m0InpSXdL4RQ1V
# DATA xl4Oqy1CQ4Jf46MRA4mrv38kcOidLj2GNcVkAIgJDjzKQ3KUa3c69AQYsuyw+34atU4++/fCk4uH/aew+5Ex/QnFasH6fMFRoEpD
# DATA lfAJeooHhY4IBaBhOQLT+pA8KH9hy0yfWAsj67ArE4iRXPSXX6A2HAxL6f6k28NEGmREsGw+O8fdXEgI4oSgCWFAcHXo4kTJAbSL
# DATA B74eDQc9NnHjjal4Bau+EeZDzfq4PxiYWGxQmFegDz1CCM4eBu9AhX1KfKDjxxCuGC7EWjhCG+Ifx3l26VIs4NHnvkwCCrxDLXGp
# DATA IcKbBiVMUb+fvvKKik3WW9S+ZWJU174/tLYDO2WZpewuhhWTJL8X67OkAoGyDHNl1yNOpvyZGzdLinG+KSx1OLMFqnex7xbcgHqL
# DATA Tw47HYbKK8pVePVGCUPxRE1Zy/COcAr/J7sh9NoVzrk2OY6IOqqSG7e3d9Zu31hv7Xx/cx2XFakZnBAiZIzTO2Cw/YPjrDPpZaP0
# DATA 3Nca8v9K+4NBb8bWEyrMnLAzn4o+N5tJURWaBpULOmDNPMyH6EaxJfhlHUI+hdyW2vhl57KVeUI9wp/x2tVMjomtfcQGvM8Jp+4J
# DATA sKVPJTzY8Z6afvkyrC0di8tJej20jYRaVyd4lM1k2pn2cbEZVfuva2uw66IV0oOGlfmGeMoIdfH2cE9f2c4mNvozi7/ELxxtGT6Y
# DATA W1U2m/H8OsZ4Polj0pCZ+QuJ0Z/BXE8h3bPI/wxCzqLYQa/NspjT4lTSADOqv7MJOuWJlRexM/QSAeHE2Zbpc/TYkVgUmKEVRRHa
# DATA 5o1p97e4NhHgiutqg38pUjEZB79SXA9a/hiY74I73tv1Z+40NhKiN7HL/9wNpHCFY5JybSxTHT+FhK6pHDhC816TteGVxNaNNndJ
# DATA mGfVX3lPvzQqxKZdwMo8FeG7LR9kgrdDdPXA8Gh/uYPF7kIp4Q0KC24yoWekE6PvLKjLP/IFX2xq7t6TO03vZ5rfKer32nlV/716
# DATA Xl3VP1bgxbXX2vt7zhP19xL7yenG4mSGUT2mwnyGgRGPkovdD0+I/D9ix4ifIB6KcgUweOo/DyIkdgsWABlhMyw7dOJMe0o0kiWM
# DATA 3tHq/4bvN0q8BHtuisZJ9qCb6UUHdKITlP4bPmbNGimmjCqLM0Shg1dD6VlUtC884VFht+TUYin5s+Le1dvG8yp6FM6VL9ZMLT5p
# DATA whWUroZEoZ9BUEehJcQC4iVBM+aLb7ttMvrjtfMd/uPq+d+Jg/49FdtM3UIh1wMA18l4Qn12JJxVhWX5AdN+1Fc82KvgKX7L8a9B
# DATA 8yamNYBVNh33IJHcK90BO/oabxStzyBHsJghpwH3AcjOn9L1oK4POleifzWY1NWqHeATQgkVrrDpPvrK2LmV8ohC2p34IIAwNzgf
# DATA 9yXNSMxhEB0JzZbEX563EwGTUASnfpf7kGtzeuIVRsr8EZ130MpWeOXGtdihyRE7OSscqGSV5KHsFX0S+Eq7xgY9IwcBQKUosb1W
# DATA XGV24csIAOs8E/Q1B9CQU5cwS1/Ymu0pZmvbSX33EnfMUF3gGS6ZwQrVJbtSGH5p+a0H0Uc6+2qxIcHET4QYQHgipIoZATguNpDy
# DATA Z/AsI+zpIC6SYuZn2z9OqrqDfyt5Ax7zPTxlAcRf7DEWN0TCCUIkiHod0H3SHRcdSTF/tFyQoemn+EWPxDyxFlSHF2WhDM6RwLVg
# DATA AzXmjpuNbx22VAfRmmGQB3fKsvTTA2Pp55/zk6ZZ5v3Hmnox1Fzh7nBQdYxbOk2U65A+24Ze6D9uZ+AJXcdNCbO5PBKlo81VzCtv
# DATA Nof/IbZPdqmN6U1u4Rx5OlC615N2HzjwToJqDytvnDjtcyPouojJzPFf5UZuu4bHOPc5PQYvhEyudo38AgYCk7dfxInNYrT50UUw
# DATA zP+CJ1c07gqwTJhu1xZrLii1OwtsrRYRZdfzx+Rlyxhq7Gk8hWROnzU+VVo+wQpCZzyLMYlx70EObtvlzncz865kx9l2z2F8VS0X
# DATA 8E5HoGRysBdcCBTifA3e7H0S60TMxszL5uiI8LO9b8jAEQHMB7pDZ+k8RvmUA4DChM+w+qyFgVwtJk8qkKskwS5IrC4Ueu8ijfE/
# DATA DsxY38CHYxv6QKj2XPwUOQx+1B7z3NwbDsCXakyMaRFEUnjkucwsDlaVMnz3ngFPUrz6/EGbQTSdDqGjWYnEbPoAVD5CkBn6LJQg
# DATA C3Tgm+xwEGQ6B+kMEIlAonI5E5eOBoOODHfq8VTLarse7xUxV+FGnC909H/VsNHiPcNho6LcbtN+6GVoKR486GPKxn57mB8PxqHx
# DATA 28Z8Tu8PepMTdd0Yd6rx6RBVTOl+t98hcxl3umHnG0RDP69TI3GHJkzbC4WuM701nyJH+EK6uMT1tG245Ec74FI52pMNb4vaGjn+
# DATA 49wlG9EweE9M9IPUeXjzEBpzkssWldZoon+qptzvSAxXkH+VrStLYZLyL3UNtiacBVQFQSlfylHWy9p5JjmrGwszHS89cNnXk9XF
# DATA QNOoZes+bNxR90A7hMIZHtzPOI8kbGxW3EsXfDfQ6ZlnXjs3kWv0U0evSZvl4l6peDOOMNOxZfKhE13m6r7ws8tJabFSTi4lpdWk
# DATA KoIfPC8HE022lJIdXDkzhtMP2wyGkIqnS8UMRjumKD+ZwNNowXVVcrCdx+0jQiSVOmojC9y5kXrMrcJQRo8mTmYFnzdCIGWpLOiq
# DATA 2Q2z13GhEDE1LZH1Weq6DHWVoYpq6X7wuPwGvXij0T7pXF39oD06uboKD+meOPJAmczsKORRDZJv9EUVC2s1eOmv/2TIQMQlU7mb
# DATA Ddc8t1P/ldKj44NRrTsweaTq7NWlf4V7Ta6NlgCoG29OzU7pps1ACaWi6W/YmI+EgcSlxdDdDl3YFjyfmTPjcaZ90OiP6nA0eHjq
# DATA /ayyUD+yHdQs97bQ1c14uLHT23mwGw2a2NxeNehgQdGo8zlixB1wLM92B1OG6o66bpDh20VsnebfEYyPoULQUmw4JVGXK7252kaa
# DATA i8JX9K9rFrOLRfoQ61gl2ttoSa8pvKeAo3F66fTt3D40tkjNI8YMHfgHy6Cc2UUmUY5JO0cHPf8GzH1IA+aUTOy0/JbryQI6yJul
# DATA spN0umXB0YY3rVuvnamjZfJ5F3+n21dXtUH/0By31QFBEjFsr9VIgDJykVDu6Q7wWomge6Ln2ShydU8i7+wpjEM2yJUwel/AMYxf
# DATA /8Oq2a8yS37GKuuIchWBV7iDKoxnkcuFdih7h/l+gP7YFbtu16UNYJboFExM7ENdKtWMiaHmw26/j/bo6JYS0m6m1SHscsHPcXMV
# DATA DFLivHZj+A2qZ3vzjFa/mS8u1l5jPxYeChbGw+NnCuzYflMIrVwqju213UPU07K6AmUYIK4wZnhQsdPr7uwbPTehDzx2+4o/D7V4
# DATA 1HIj4rA+14YpbLUc2UUX30nTjwz3z4+ymnPnHLIvG9NrJ2OipdHsoCd4L5IRT7IC+q62xoOWP+TCt+J+ucIt2VwEjLXG7gg1pcfJ
# DATA nTjwuNeRst6WfffQSH2mbCSkKVE7Q0WIe7sjnsDMW1J/Y57JLmi4s7LBWwPucuGwGtL185ApnSO+Yq7tGuuAM7EX2pdeX6j3PTrG
# DATA 9hoMRkeUqMTsrxpLYS6oy/StruvuRgR19bIcur37R+RCx4NDPisGrewYNlC/Im7ySihH4udMTCkcRiXgQkJmKnXQUTgjjoCgPCGX
# DATA ykfA97ESwmUQS+GgKgFnEzJrbnuudwLF7H9BLRIvVRT1yjPk7QvtaTBLoyL/Bjhdqgbf51U9f13GEgZJjdpdWJG73Oy73CphKYvr
# DATA q4snY/toq2z2mLXtv7OjcSPu6vqIvuMpgA8r4pxExiX1lneK526gIIxtA7D2MvJtLBqBSU9XxRhqYiqpqdaYmHGk/mc3jeBimW+1
# DATA LhiJql2l6qIpCUznsYN3fTF430JM+bYKm4xrTaOoBeIBz7AF3wAqQeo5cFwIfYE7F2B5RP0sNF5Qr1fy3HsCL4eZsPronhPEsD7/
# DATA BUayqWTyBmOW31goTMbgI5utCE3BcyxpXAiT1DalU3KXb9JPk1AYEaaBQb1VpBwntWNzwSSH+2r/NMnao16XeCyhxTnf0Vm7Y1U3
# DATA ILTHIcjw7bEgOHah8u5JBl+dIHecH7c7gwcu3mwthFlw/Ubr/5Feo/UZPqO6z/8pXUbn2HN6AOI0ahbB8xmtxzxGXVhSG5pEXEjd
# DATA 01BTAcJuXY0I7K4LbxBz02oE0A1GrLAPkvgkD/ogg/X8DA+xreFoC9SHbn9MfcU94uUP60+YABOKN17UHqQSO61YuQ5UXIomyhiP
# DATA IgG5v9N+glZQ9ddOrrZf8rOL7Qo9vhdGehGCHjF0uwxDJDGU5bs4BeBBXYiuU2zwFO+QEEnILmo/NoVNBbFa/5LAEXK94yWoCGAx
# DATA gJirGeChuG5IUVQn3jpfW5g4xfApU4Ag3AjAJ+4AfN6vEYWHcNi7qCcEUeipJTw8EUtgNxJc2FQs0ZvfWLSM11zJnLQipbQFW8E1
# DATA xXhl01c/8XMMo0l7Rl2ik6cwml4of8iU3CGeR7ly4ptC0q4T+BfnjYP773N4+nsVP/c182AekCY9Mki5TtIP32O438keVjQnmJFp
# DATA sK0RqmfC5sSy4byeXLuEOXDoP1Mcww1sFLl8P33+U5UD9lMeKzxw09eSCw4abyIoOSp3RsPtZSVR6SgaSZgyQzLU4SRgyRO2qCwO
# DATA ri4unhcO3EPtgD4plSiheHtTYoN6VxL2pmgGDvjliB9xNKdGRaWnKk41YUe80JJr/QbUZDtNqG062zXlUFxPpMLzaa4UNifaUveS
# DATA AaTje8nKBEr46cDuNp1UGTNpnnLgipk1yIvSsgQ0DFGwjBSNmCMf2kt1/Jz8xVvBiRYr8KY0vPy6JskgnSE3nydIaxJM73WqpFJG
# DATA I2+PUNlIOVMZzZ0qterC2a8l65RADJkF+Cwn0HfyBOt1BNJ6iIAd1IhwFOTRPa7FYdZDfmuWd7t9FuJ8qCBo/1kkLl/a8nlVhfhf
# DATA DkqEUP/z++drXurP5p8U9/q3Qowl/dc6/QO7zUmb7iS+sk9YvFr33FmEAJViSg7vjz0QIYttsWEKSKPBMAbusFil1enmJP2WLGx7
# DATA S7epCYpg2ituFzezjWav7QVx84IV0xWxIQg/OduEoFX+nhvohSwPmiZxo6JckTLBFf8vYYZwgjj1vNAlVEzmnzzyHUhtLwwKbsWP
# DATA TWL7In75F1rrQl1t4VkqyQ+5AQaj9xm02lUWzm8+qUkVqOEzCE5RjaCUdNSBugPSg7SeFvjyW1nvE5o5hlV6Wpjkq5BjqlbNNVeA
# DATA gIoP9rSZWx4IXzrnvPBl0OI704e2qvgN49EqqcmoJ0NrCv1M40R9HZUlP7aAqDlwpewr+qYnK3emmKB5HbDZJ4mlApw9xRFVCuNq
# DATA xCF558vlLOMtgMtQR1G/ttFx4zolpQgKB2tXjSknTF3XA/7chjZGofNDOs8/swJnJAGEpw0l3aTTY26h9fb69yPH4H/GG37CqmbM
# DATA bctNghhp1+NoBs4IKuikLbAANhtkUe2AD5Sdyf7JTEMbiqx4MAGem7Jg3jquAI1EO90ZYZDdkvnv3XSjA0yYW7EjfzfgyHAde8T1
# DATA j0dtCylgd+98SvbrhnvHo2Tf3RyMOOxmCH8YACZyf9+8s0UQ0cvwv9T1c6UK5CaELvRzOGcn2lkqfiWKI6vjIlVxwQ0YYSRNtSdi
# DATA FKDEZjf/pPtTQNkvdAta/iaCjlLsb+IhsYfxUnNBGhaCpwsxSj2hg9lh7cMYg7qKecOIWIzeh/jzrHQw30yWZ09cwyV+5TjIF/lj
# DATA uH4Y58XAbFPh2EoxcsrwXsF2w8cBu1ya4gBaflHgLY8WR0AMw97FvpiGahi4K70oUmUUB+0bwqn8j/L/fVHYUZ2pxWVww5zbrI/9
# DATA Aj0MtJnwV89+XUkEYy2q9nTgnb4B6EDxXaaD7jptFeHvGZFroD0rC85XiWqfE6/PcgHXrutVp7x5bH1pyarwvaZ3hX0iCECXPE7H
# DATA +nPLLhRsFcXGMyaf6UrjBQ7jTEDTCxz/+OXPMN9Td7rxW5nCqzqKiNFgDIwQ+y3CIWuoKnbhBwcswx9scrU4MxIw5IV8cF5c967F
# DATA jBCNRGEcmRX5tJhhKcf0NyGedeSwRMExZ0Yu75Ltu2aFxzRTJH3oJNNEPYIZU0HJvWiDNmJTpHZUZ+mFIFGNbfCHdKLHTGTjnd67
# DATA wACV/Q4XTg2I3TJknSvGS0P3R93OasWFE4KKY4orMt/Klxec+7NLl+BRJbl0SddwHqZUrzjH0UHQgq9L0Ndhj/z8j+EKYZYD/2rh
# DATA fnNZ1dxwqaos2oYHeLJK6omyfub5A044zuh7eY2xy46zh6WV5fKCTopAfFcMr8/7Arb45p3tne9urW+3Nte2t9+7s3WTNP/ckBc9
# DATA YRW+u72+RUEU1m2pX958033l1+KBCx5a92yjXlc/GmeqG+d/Y6h3Z79xZXVluV5c+3e27tzeaa3fvtm6eeedtQ0M30+Px+NhDnXj
# DATA VjMrkm6u3V6/ZYrpN36V23ffbG3effPWxg1T2OGwJqNeXnJW1aw8Hq3daw2Ust56b+Mm9GztzVvr0Lv176zdvYVLA+zHJAsH8s76
# DATA ztbGDTPX7c5Jl5xM1AtcsejKLq+Wg9reW3/zrTt33pYN0Xprfe0mVRvdF6Kph4OKkYuymTUL7R5R3nAh9zxsj8fZqE8BeD/AiR9l
# DATA NYKnzvDklylqrlm79ErqMnQqb6R8XqFeoDWy9o5HRqV7+Mlk35SXxH6tRhIQGFXZYa99lDepyimJban+y00CWIUaQnJ1mV7ZxAE/
# DATA EWJACBBIC3iCKeJzP1OeefxDScvyyg2ApMRICv7Vz5WEv19O743u9RH39eUL+fsRYKlWeFxH9x5JEyVKUXPDSnYpG5IdgdrxD7Yx
# DATA Ckvn2HSG7VO0aMPg0AxRw7/RqpVnV1dr+1dXxcqmpkXhQXGkkeNBHckKJ3XTTft+2YXPkXe77wvDIB5a7RvZaLyZneDJ+eGD8eZk
# DATA H+j22wJVDz2xXuNPeIO/fCRddod9F9edvWAdo0PJvKgkO6dD/jNYFXtiP0OVnzhAEnixyr34iDILsErQIMs9QigZhIz9iDyNP372
# DATA lJTVrLclCKen8YSnsjMPX9aMTfOM99v5vb7pUDM9E0RX2NMvwx7eXr/1ne2d9bVbrbd2dja36UtY0tdWV1cWqKq1G+9AfWs7b8HT
# DATA tH6/Par3uvt1LcnW2wcnWfVBtj8aDMbpwu3vbtz+Xuv2Gnzz1to2fUMGyRHp1HMyfrb2JyD2i/X7ytLyddjdcL6s80TiG9pxQHbr
# DATA lNwIVwRRw0WsZgfwzyhN0wXYQ7tJdTuJ9G406deptlo+OHg/2buONkOGP8EHQBGbr7xSgvs9qaMcUe9n4/qk332oD+lLbAI6TNL/
# DATA liOBePmVV+TDl5MPEriahkl1/UcwM9TKbm0P377ySmo1RJ0/SarV2R0UXfcC/P/sYXaQ1MWdi9gy8pGs5ccJlU+qRwgLmp0MQLA4
# DATA PLyeLsBU7NmziCvTorTiJR+IRmvlRiXP+Rl91JwlRQoOUjn819sO+Hg0SA0kDiJkMCKOfBs0K89Dl+ugVTX98jtA/yipF0FWIusL
# DATA Mp7Eaean5ACCHh+PUE6P+UjjeaguLmkKqiDRpP6T97F6cmFYHLx65Uoloa64qdRPsnEboe9gxOo7dnVQ44PzABfaqDRA1S9Qu4yh
# DATA h0kyVh+jWwTiFr8EgiYJ4FiIp8Euoj0nFpeX5x20KBTQuvbIGz88mDEDB8fQZIkGr4ycD9rdMW8BYsVKKgq2e5INJuPm8qJ0DK9D
# DATA O4bTyahN6BrAZ7xDeEesG4NrodPugYhqKaWpEu2CiResqKlVBayrtiCivTay3iH6FPeoHDUUo4YFDcaKunZPLB0FXgoFAKvjN+mJ
# DATA xuyBW6t7iAJINiVPISGKQMm8jr4EB8dQQW0It5vW7ZtagpOEXV1Mvu2U8TyUvt1MllaWFl9dnvso2a5K4T3GO2u7atDDdJwvZVVB
# DATA 3YzVG+P7Iir8rH0oDKHKPV7F/725DpdPcmN9a2fjOxs31nbW6Wnt0hv0L0gKwbu0opokznPbWT9sJhjwb8LhBIMRTZ1lJFRmrIdD
# DATA pf3AexAugpo4NeV5r7a5/k4Lh90aD0Bo2KK/S9gJECzK5Vqne5Tlagqo18QW45dwn6NPg4D7tOQl3GrkPIBE3prOslNDTVDHiFVO
# DATA PuD63l3f2vjO91vfu7L4GpB6mDLY5DfeAnnI+RKklO7J5MTKQI7f7tzaligi/PP+UmtZAmTaHdhzuImRGNTg1hqM0eW3hPeL0Aem
# DATA LsdoQWYCgWQwKP5tXZkbYiW8NmoT8OPdhoeyOo456CA8hnACahphfH30RRr0S6V0afnV2iL8v6VUc/aGnMEMlJYRv+NhqbZU0d2q
# DATA +l3GjOLtHHjLBwV+NtgJNa0PRu1hi3tUgi/YhgH8kyIaTS1wYp3AzE1GRcoPc8c4e40/QTo4zLIRbbP9br89gl0wGJ0Ig673G147
# DATA auMWN+NmBmFg2g/RqdiBCESnDAyh+4nK6WSj/cJ2qTK5oJwfH6XlwtbUEPIMb4Ve6TD97voOEEE8ifWl2hIKTG/BNDWSMzVb5/js
# DATA hl7aRnLQQz8rlKzg/zDxJYkr5fK0mVxeXERi2CXFOXcBiPD9EjCxyshR3l3awz26urg4fbb4MmHwIkcy1JKqyBx3tkXgsIWPDfTB
# DATA 9KUPI5nlueOO6d5EdBhwi+a9LBuWassmiMgtyAvqkjc7j7ys5ocE8f+HxAIf/opzEqOAgwF+Ozc2yS8K+fbaD4GNJYAkIEwVbrJc
# DATA lqQvf5SEAEhkf67SvoQUF80iv+OsX8iuELtbZVuQ4kSUCIG2yJLRBeVddP6CNsXN6hKeL2EDWuODIe1+8jcTfqPVGwyG6EnGoYOV
# DATA BBmbFlqG8Pp14gln6fXGvbzV7nRGWZ6zL0uKkkZjttQCdDUhW1YLdZWDg0HPROLpAcUT1rgKCF3Ykb8jg2VuWr6dxRbprXJIIaO4
# DATA WslZ7JNz5bcdOMNYBjAVE/cTYiW+9G/Xrx1rlzOlSuEM/Vgkor3YUCIwTiFsvsN0twHXgvPUYQ+DeUBRw5liHVrrbBvrELpdEmbx
# DATA 0FwkjYKpob7ofdIj2D8Un+XAHKacf4gen0kD59dRJMXLTx6QU6zdARWeypzBBWrW3/D1M2dDrPzWGkG1/03KnRqSAJCSU6v80aRN
# DATA yu5DEGCVPf4VfINXjyHg5eTsTAmuq8tL15Nz7TQBxfFU8jf/cCn5wZndkXNo741Sg51my2+8EqsI1QjMpfPBpvnRQpp95B2/gXBr
# DATA GEYEzs21xSkJVEi6knjYp1p99yihzChPMIGhk0VIomZ/Lhw2Hwt1z1pHoj0ZHw9G3fGpNf/E0upera6usNnnMDWzqw9Fakksei5G
# DATA uDa8E2DyFqwNo07atUV/x9il6NgVFBH+hhTTOakybBXF6urq9QVYoIUZrceac+qneTDjLWz7zOzJc6pywNaf5B+SH9Tv1R5kvV6V
# DATA sKFY8wXCVq+X9Y+yuovT/YrqKVvQgTCfufoT6YFzPE+HGemW63Baun2rQDdv72MIBAtu0FPr5RgZN3JsfGUy6ibN1cVVfinnQw+g
# DATA bu37lcVribKWnOktc/7KKPvRJEN9w6hL5wJn3pwNhjz0VHyXzUa5nLj75CwkPDSnQOv0VZYnJCfUluXfFVkZKDLKyBv3GMgt8K7v
# DATA Z3rYM7YMnGlvy5z5HSjYE/7iYy9sETxyV0PNrtRt+m992UKzQsHXw1H3Prx2v50xPbh2yzPnA7ddfZKP6jB9o4xZivrx+KTH72Hd
# DATA BxTMYz7JkKVsEf497KOkDv+pWR90Oq1jkHJgUr9XvcGScxX14NU7bA4DDiTvdw8Pk3bvQfs0D77aQhzHUTaqbg563YNTVEB2D8YS
# DATA YFR9cJz1qwejQZ7LE6cavY9/8A9J/SFOADrx1+1zdtDrIoYICGSt/UHnlLUXi+aoHI2GBy1WJ7AIB+dgMffeo1Ax7T1y1/QXHJ1p
# DATA DBx1kRi4+HGEUdy7Vyu98ZJFUuhq6mT9Uwy/vB4/wd55x//U+dTLgcXzurDARs+NzXevtm6v77x3Z+ttvNN0F1vd4f2rrQxtq3lq
# DATA F75x5/Z3Nr6LhmVqO+3A7iSn03R/1O0wKl/WJ3IEVazCC2GMraeYfZ0YabuK1mBI2a/ObNe/fjZGl5ga1107gqMCK066TFVR2m+P
# DATA 03OpSgP/nLn+dFi2KqOBT5bwAzfjFY1X5AHld2ob9zFlFfa/U1H+unbYxRyepTIUy9HTBlxWb9kvsgC6VRUKcOSYcdjYvH+1wcnV
# DATA OMxB2ZKecpZkSl0tSVwk/4D2tmbHM88FFHoQ2SbogCodsWJmUbnNERDq5W747Z4HWDUYKm9R9T2rX+0dEUk+W4qVxo0nW5DzNskP
# DATA ckRzytvbUyMcGVBL+39Tvr1qvsW9HCn6ELnLdo9H4L6j/M/0LtakN77Z7qL29ubBL6WximW+Aw/bmceswseM68a//oTa9RQCIc6B
# DATA ncBYZPa+nKiloz+jM6OihShltjNLKkeVFLicpC3UKYSbkLNVzS4WDXWQM/aUkoHwjFfl/DydLb7a+qyCiPYnOkS3CLMvlh5Dpzcs
# DATA So+Bp+ab8EGejeTmtCpbgXaW779MLmlEYoucZnny7To8aciThHieLaURIhkVhJ2In/wT0kqhJf75jwWAiiCqZrnQgijZRo9SH+tX
# DATA 0/VyQfZs9WHURdCqlf0hSYa0/CBVAYc86q8sodPUBFWdF7eSyo2UclvnfshQtOfebXSRG0mMjGESXRPE505ddIvkp/nBOARalsfB
# DATA FRJx3eSShX6apgHKZE5R6mEic5XTQkoHbrToyeIF9ML+uEfk+x4Fut2r1S7fqyl5Tkgv+UmRTmk8Uhj4SCUX05gGOXTNku4o36zy
# DATA tOPFJ0hWQjIg6dGH3uWUJ85PPKx90RUikJ3xKDhKur+KGbC2dehOZs0mHgEMdwwod1yxHhzZkAk5OyfIIdWP3II9pGWXNzHH5a7S
# DATA qTiXoHoOi7gYfqWu2aKvjx60plcQnklVHvGwxrTtdeXfThYjmYP9PpgPg95BBfGZvcBZ/73pT2EMnrpOY7wRT8+umVj01UUD21JF
# DATA 1zzlM3tGrS/9oYY1qA3Jjuh6naZsS0NIo3Om7gVHCFCfGBkgaD/GUxOEhxpWI1lEVxFroPDkfMFxio4w9eJIrdqZca2HXpL6xGIw
# DATA QYSZWojs23hj0R3FnBQme4Zt9YgMAGQ9IuUocFEfsa2JIAMJwUXd5DGSFea+2TX3NE6n6thC0Z0TW71w0BVPGgyk6LIVvjpd0NLu
# DATA S3iFONMV/65UwIQIt0dE1wp+C9nHGvvzOreFHvW0NZa1dTpuOqD2GQvGDS89N0eieCyT43AfiuyY2KXXPToeK9GgItdVC9VbTQmG
# DATA J+c9eE4OfPhdHXuAgRnsIkeAD6pwNj4Qx7o6vxVgJZkK7MBgMh5OxqX26GiCIQN2IHjgRyABSByOJz9qo0nffI0AZ0MYZdbiesXK
# DATA iKpe9ae4FCxdsVyVfQOwVf0Ol19/OMSM4TN4M3Oq0Cr7c5dj5oOGIpLuLjqcuBB5MiZaKbSTf4PtqcQ40mY+7sA4a6goHJbKC3qB
# DATA eA+USM4+bGOENHJRQeJWa6sk9USXhr+huM/7upifU8YYj7DltmhopiGQP2viVh6OUUMTsXeTO0rhJ8OBpg77qFhFwadS7SKNSNs9
# DATA Bp6Ua6cc1ShFOEJK//hjtuE/e3JdjYy5Pid/phFlH7RHHdYPSY9V6+adOvCwoGQAt/zG5bztpt0hOff+kP5LegkqTrGAx4MH9nCU
# DATA Z5+ub5f+oongv5Dy8UtKkzJR3n+d7L44WVoPKfcZVD9BIMJcHAL1LwdHgistVM/Zk1e0WWQQXJWlEPA6blkb9dI2+d0uDWPP38TF
# DATA 2WVrjb+pYj6kpSuY0krX9+KC3e8Tups/Jg+Nf0Te7vlH0YEpTcGcW7moQwU7NewETPuUblhrrv0pynxgRm2Ymdd4a1h7mhVuLKKF
# DATA Y2gfIJ1uwbc8gOW0eEa31qqUR/XD5z8l1N+PfQVHP2NtH0mLtZCW6Maay0YA+yy5SdeZ1ef5Dm0iPvaVRLz5aBrgGPL1mFrwXnge
# DATA q+gg1kb+NT07q22T1akm7n7n54gGVlq+VkEGdbEchCb5EfN2IxKaHLQHR3405norycoKCuI2EbNyean9/oP7b5TudS6X79Xsf6A2
# DATA oTAy4DC/BNeFGW7cDG70vHYEm2aI3BL6dslcFa1ylfJJs+7QX15Zp3U0xWXJ8rXL6MukwKSWaysrtaXLRjlv8S6xe0m8/x1Can9i
# DATA XS3OcIXpYY3g8OoYT2DO2m7SkhdvX+m+/ig4kdeT22s7sud+i/scVQLkvcUcAPxSLBkxXVO2Z6Szh8DsPIBrparyOzGN7h/KEOLn
# DATA tng46sNE6gu0jZ+rIcDDJ64i5ImGL7/QoRMHsSjS1BRltf4W7zl9WZoDJDw1/tnLI2f1Ntq3zxGDnrRa6KaaW6BTooWmBqI2n9hV
# DATA HW2928/RVzTlnA9wRdtQDhp8xdXsF2Q7KTIeia15DsPRTTYczTAXrZP0hzvCtfjMNhbpL307U1h0Y6pB6CIZWOTHC1SjlomqKdhj
# DATA /182KE3hZApNAo6Jh/1Vn1Cc3mM8ulT8Kd7YGo7jBYCVrydO9RZh0LYHlfaCgeoRn1AJwH5GOZxik/szntWMpkQALTBKCA0pIpgD
# DATA Wz4ZD3D2+I4dHB6mBYZmIoXI8X1JniJwhfbVLMBXFNpI1PAT5EMwvPFjG3P+M3Jyi0QqejBCMXBhCXFxMktXkkvTk2/t7pWtWB8a
# DATA M14OOMBGKHnN5xIgrg0+Rnc0GjaisYh/9wL90F7JkeqUmuCGneUg4jKu1Qg6cLWSvJ2dshM5xhKQ74/j3mgmsZ/G4mTDJtGpu5Rx
# DATA la4FJuMWw08ExtrI1j+FTfYpmRn0TF5PipHO4yeKkV11mkye83bOcSrfSB9TG/C+Py5Jc8i0J2twfhrT4fDYwOzZJZ//DB1mOYzn
# DATA lJQh0MVgF8V9UpikHAJ5Oy7FgEa1KV0jrekQk1RHuzTTlcXFRTa7PzxtauQlivFjL3cq7UNdFOC0eY/JER9aWKIW6CwA6W8RAoLy
# DATA t+eAYP2UTwI9JOdbCsBMtTN2ar/j6ldXV9TTbn9/MOl35MU1fnPJ/sT39texjHGX/+6h1xVDZu0u2fGL8dBM3L+PZWdICJ2hvm5o
# DATA mR2K6bTvOO+X3KyvDOlD5iGnuy81Z3Tu1+RNRDHqnPvB8kEmrTumhfDckue8GnxTPmadmD1UZzH+nEON+mN/U0MpBFxy++zFvmor
# DATA gXX8IitW2KVIpKLJzvQZpU97wlqVP0t3Tdc0Ws0uxaHEEjVJDJR/fiMnN8yKgxmduAlO6bQSdbuX2JTnP0vWNjcqzvo8RXQMRjV9
# DATA lHxv1D41wA1fSSInCUoh2AYLmnT6KYyiKxRkgZszhEZkUpO/wBKt9X50Dqa9+IkOeo70Pzxa1xan9tZ0FgrO07GCmIc5Nxpv+MKN
# DATA p0fGqRYsxJXZMUx/4cmvJc/+2U+25PiOSVwH7lR9HGtWti/3royk+fYRgVXuFWoVM62B0Ndau/nOxm0X92U+emfyt0QYfAOOHeA8
# DATA eHjXxXjbxcA5vcHREeskzizfZNRPMIQyyjRDhX17BjLEwyq6gWOhlUWCf8FHVBQeXUnFxxr1ggOV6hxo2Ag9pNJJv4fSYT4eDIdZ
# DATA h7Qr3DymHuW/AgSmQhdllV9BECk7NpTweVDNpNc96YrDdH8g/T1L88Eh9mxpcfXalVevQoeO26OOeXB+fj4fQjTIF8rZiYcuXGBT
# DATA eMGsf5+x5wlx2yxpPcFY2ftpeS+q36VwzuauE+8mgUUN4iTjn90f9CYnmDFA0DerHADNrvXoTG9AORnVP2/UYZXrMIq6PCiouZNh
# DATA AF7eGvSbNmhkZ1880fsdAsejtPKShfYYDuj4+DQ9d/AkGQx09kfn0W7w64PjDFjLs3QMOwzRl9Mb79ysbr+1fusWKcEno15SPcy3
# DATA KbqjUa+j338PmXKcuqU610E5N8gmAHNCvu6LpPATCzJt6pyhMMejLqE8X2UOdDRuDbNRd9Dhs5DbwJghTQlQKRFjaYgBf4xdmGoC
# DATA YtmgEIsEIaDiW0sDwDWWXqshy/+Cm4w9O45PKL6jmV5ZWj7Z59oUxB/M8c7f4TDv7tzAdTT7S/XQRG1Y6K9TmptnAYdHrW6OSvfT
# DATA pHo3eeWVMwdH7zypdpyHN988DxZzZdZaLi+el50IvbxgrvnEyMFpvFZbri1X271ht5/9DQMBNNrZ4mr7yuLySnatc9A5OLzazrJX
# DATA V6+sLh+0V65lS9kVoCev7bc7165dy17dXz7cf+21g+WV5f2r7asr+8tLaCqb99wWTaxYY6zvyaYkxh84dvgX/+JIWjStMIQXPwVa
# DATA fpKdwJ6pDimiiN9lcCTH2oiEQTrcL/ztdU3+oTgdvzicFrowXn31VX6F1A3/WiwcUPE2MdDC1YMeAd1W8zn6M8TL5k/bJRYCuUUC
# DATA oRRMqUPiiCiqAxIlfvSvo3EPxXzPc9d+zwxcMYRi8ZcUY6ui2P0XgfNZ5NOmYinQMSp4jZDC1xYrGBp7XojorHhDW3Bg4zg7v34h
# DATA 7JPGe4uJDfRQ83cM6ebwX0+ZV0yjeL/5ro1wHDjr78VpQbhG4e5lrqV5dukSf7ur+Bjae4VhA41YzEDkCpxC6e3vFdVHzvCQcwg5
# DATA 72PnLsZyBCuM3MdS9NjGGYQXu+inn36SZgi5Lo1Tj/QwQyP2y3L9m/Fg3+sqpEj4gJfLNUSYK42arytfqexhd1wa1Qbvv7HYWCqX
# DATA awdkEy+VvRLwqoh+OVTmyiwqs7QcYSyWXcZCbgikPXjEMXeUl1tXERyLQBpqrZm7c88h7SE74bI+slFwVvhtwangt43l2tJS7TW5
# DATA GgMu4rt3bq6/efe7OLCTSW/cRbs6woQsIlchOy+9hgHo2FsgHw1WKqo/65POcBpbEeeCgzNyA7vKGWIId49cGKn/df0KwfgqMiNV
# DATA nNRGHf9rnolPZp3/ta0RVuMqkdeZVRFl/PKq8bOA6QDJMw7UMllPEjtzmPoT15obxLxx/JflxIxpShgiRS1hZNVZJ7+7Z7mDUHoO
# DATA 6xRHkgY7hehIzi0T2YFJzRRvrRfnYYWXbjp8tNbEGMlexliZsjmAeVDbIhqJnFaS4BsQXnPno8FRPZ8McXUIST/W5ZByoz2qjvOg
# DATA uK9YN4TsFXx9MBhlOkVD7HNcR7fUXpy1IWUormFsH+0Fyi5fe0p3AcP2WO/LoRSk9u2eAncJRkZQfMVLMu7leFaLLngLzKiIctHb
# DATA xlJtZQmIlyFdsf25MI3tjoGtTttpjEnEntWGDjGsAPmrderid0eFiCJNJ30vOHcXrXX2EblghQ8ePFAVxvAVsI97kZgIX8kaCUSL
# DATA 7oPIriuGePVhxDQttWt8UcJ9/ufIkmX6OjtPVpAoK9yWkZzqyEN6qbTwl1+1nyqLMh9F8mTxJAoPJwidDZuO+BWTMkUXtHF4ollH
# DATA 2Los2U8envJcPDwNu8v5txqJMpakgwf9rGP1lNwp1GKV51QGimOBzTXfHfXyMMXQVAD8C4mFdtLQM6flTQo7FpcH9w2PPWDupx1e
# DATA p4IdBEi5ixC7vA8n8GcN/7NaKpe9iKxoMnN1+KZKYeUI1+GM1wa4bbqWDDZ3KfDaJmu/HYNYmYtssEHMK+WYyWYYeBqx4WKxt6DU
# DATA lhSiLeA4w7n3Jxtgp1tjHFOsMo+VC5t3YXmx/ZgtJparw04yp7N62OmOEIWnZOJE5HNSt6AUkyMQZ4nTIeJZ/Nv3dlpOxgv8sbV+
# DATA c4P/ojQPdqIG/FvlX0jL5JQkYdxnbjIMKHdzY2v9xo76FSSzqMSyUeBDkxUHfjlJbNwcTAr8BJVonVZEC8POSRf0JKOUBaaglR40
# DATA cLHSrjfkiBPpADAzpHtBBlrSNvTRZbXX/fsM4XjbnYXQzYrNxU3zEbrZdErTgJGJC1fRx+2en4BAuqubVsZpmBJujGizHs0UVM6C
# DATA ORDXPlQKtIDVQHm65eVLcpMg5irfcSPmL4e27ihtknSDkYluztwFVjyAdMLNq9cIXXhfJH+i5QB9oRyKytR/AS9Z31dOZw9TgbBR
# DATA wI1oMOwB0DjKXVGQQ02lVvexOaYmVZs7dxYismGMn5/qp+Il2DnXh9hJ0B5wGWc2DTlfKEYVUOmyoiH63VkUli8GlbRLz6AhiWpc
# DATA XJJbhXXTRTn3hxPTZzt6qyjskEqaxGUvNZOpF3Uh2xAkfrQuu7CD2I9I6fIFYQpYy6wTi5vggV9yLMIfJRbhS3Il/jAa+UzBhzR2
# DATA FE0SHXio3ItPKEeDveP2M1h5oLftwzHyk+1eb/AgdMJTANAxEmLDZA16HRRDH3jbmhspO8q1ErWoPRqmtWBD2/LqZg8kDXCw+g5e
# DATA dayywCXi/9KuozCZgkI7x1Q3kkjjdu4k3OQwH42Fuc9McMRmbPJ55yySuS+2CREaoycICC819STHz+CfOnlOTCxJsOQMzkmdDoA9
# DATA B9Yg65R2Sye80ui0jOHc8nN7MBkd2A9uZhhsQfTcerr1XippwSmyTTLUvkPNAQUll3G1cVmOzmn/tnSP+A+zg+W3tXlxLkeDHuZA
# DATA Tfe7/Y7ouoglGeQ1WWjpz/o7t9du3N3eaW3duUM0nNwYtC4CemtcZEgdwpXjkFKyEuqiVfVKvNQtFyruj1x0ZmTiJcRvCXtAjdOG
# DATA AFDPFDS5fMDVfyu5g7Ft4+MM/m+U4T2hnFqGvXYfRFFRDUiLJ+3TZD9DBMisU0vW72cgsKtkmVIhlaQA+fZ+t0cIJZI9j/Ng8Xkn
# DATA xRbcGWQ/RGpL4F7jgdC0LoYnLaiMo+wexGv0p+YkVlnqpV7MKWPcsFRjdBhDejc1VTnFZcDQcSVIaDdTHxICXdJaTVUBpnSk+Cbc
# DATA e+bpyp4dyzQ/CeCvl/fU/iEZAySLnfUWyyx3tjbWt+esL6djqvzAuOolTzE2ynpwbO9TBmoqbk5ATb1rjQd8oFR+dVOGOPXgw27e
# DATA mutbl7l3MtRJr3Bt0cdUPaCEmjld+sscQu4GXN8zptIqKdzoQFR329VDBKA+W1nG6Gu3NgRAkLqcx0vEvsVXYFct1F64FuEppl96
# DATA 31q7iAl9QAdi5B2N3IidRiDsZPwuhF5xLXy3+fi+I/ZPlOvfhM0Ka0EGxRvt4VqnI3/dHA0IAWBz1L3f7WXoJrfnXKEeh2K4PfK6
# DATA D+vyDhPQGfuiUfx2IzmjPCntYbk2GQ6zEW0+nDqM7+g+hJrXNlsq6Xh7SK15IhBmnAgIjc6VDHeNC1CGi4C94QtH+oX/mMuGfllX
# DATA TSSxsBqx4oukoqauPvkAWH5jYzqfnxLYTdBUFrdRvXAbUD8Pc+bcwQ61KHlxwah/csifmAoamltGBjl+ygwOboHhoEHGBRTqxYaQ
# DATA RqxfmJrUspJFC4Z2rgZe/9ZvC9EW7lpOs0XEJVQhWGE+CtRmbqdciYfX73UmNdzFVjV+PbV2/+A4kg0R41ucbEjJPNnXnn8i2SrZ
# DATA 1Zh8a9ywBFFtlC6oiCjPqXPAqxBbcACNBHZQCfrUyMzxIh7IR7D7MNLiUysaRHlTB2CUT9VDnIGvQf6zSavmTL1x20ytoOQc9Nqs
# DATA OIhoKMjSwV8q05L9qSWqlDqGtQ5VXJQr3S5BRAKBa6yHuFnG7dERZzrlv2yVq1W0NmIQnLTO9rU6rdt8/hPcdVOV1YK0LhUe6l4U
# DATA cziWTkxUNVDUvyalkmbi5BZ3ZJEAZEjPK39cnqF9Unw13tMPxyW+yV32Ua+0G80onDWBd9Kq0AMBu6G2GT9B+uGC0mnOTdqXnS9i
# DATA lyPT2gUIRIdRGXhbCWoKfdeI84Yl+2yZzaiOKpdzT69gAcsrz96pk6y5Cd/5E+eZkiKnpQcuqm87MhWl2Fy85H3Ikiz5IfIMWAqL
# DATA 2FZ36iRID3GCZbFPqeWdNkDu5aDhOMhxoZKpIEL198L0RaiSpmZ8m8peWghEHLVHGwUwucFmNecksm3LxXh5lnI1chpxZzLjrOra
# DATA i5/xqfOGzp7PP4Rr67FKZIasMcePfUUY7P5E8ZUgZJ+uNEpuJLw0/B9Pn9e1sknj0Exsk3cpjUsZWIdt1KwdZ5LKFncRqZD1tUE2
# DATA evl7N93okKfnVEs9ZWbl5/hnmSz+Q/YF3BUPPUNaK5otjxPYULF8MMBshCS870bI3JQLDzeTosVNm865ix+9fApKo+O5uoEc7yHV
# DATA yxl0W5M3wZ7DybBGWnAh22ihzr2sLM9nTFYaidI1KZrM6yIUEf02eQ81ZMQWacetsKtWbs9UrCtS62fqsKo+d1AbsS5gSuFs54im
# DATA 28m2cR/utEcb/cMB3nDoGleT3xa+Yovs1BmIoZLBtoQG40qC+TxB/rXhFgfjNirXoCOUKVdKQO9aJpmFqqW1fzqmGVvEpcMqaxgj
# DATA 4sKVy8Pk9WRpcXn10qVl2hfUDDy6mlxSz2MkAMcoOi7piUnyi7bBrJOTeixvH2YJhXDZuZn4i1phzzE9JnbE4BxiIhjMOfKwcIJo
# DATA QOF8qoI+w0ZefkAZTMW6pNfoUX/SG/SPvpmGVeVFjefD9ijPCtuWROtUKOFsKHC7sH0a5HdSHpOO0yzXSfdopHgyFqPIq+dgbElS
# DATA LWkJffqy9klFHwVcnRYtZ3NZb5AVNGhgOhZ+sbQI/5M+vvzyy2/ixCSc+IZ1r73BUfcAdhltFpZ+kwejLkEsdfvjAW0cAmxACIn7
# DATA 2GnoRlaDyhYcbpMEL/uqVYfkgGhlM1lc0HlF1RkcwCkv4V+D/R821fDYU3D0QUoj7cIZbfqHmKBBZFo89WWmEq4Gr5nGYV8uN5Ml
# DATA Fy21zamfWSNIVdRIBmedl6+E4Fpetycaj2v4NUip7X2QYyfjjEXVtFZLKRtsO8h+aXbQ3T4d1H54qglAFGGcsGHuRhpFOZZedHMW
# DATA khVjoh8zaluiJwweyeYuT+mV3sT9GMHBesLeSP2cs5nRwO1Hr1u7OKnyninqgUXmAqqmD1JCgbVuNxypT922mGcQ57N0iZWnsWm0
# DATA BTdPexsVlKaS5Cw/aA+RAsBW60SlMXfKZPGipmZrCqfBo9/taybecGrD9imCpnmUSHoZgQKzJ8FNML+4iAgpyKPmgoESSTc/U6vH
# DATA dALOpDWoouWrcXN/Sj/wuj2ejLs9zHjwfmuSt48ytZq1Q7QffdvZoZeTq6tF16+FTgWn4/Cwe4C5vjA13vtEZIHNOmHYa+9A23Q/
# DATA Kn+qW1muAzqv3KtwNPyNZA64wIZUmc3hyxM4/wYMV/3vW8n6w4PeJKfCmIgaD9BwlN3HmU46E/ZWUWc/Z68q5ETVBcJuWQuR5NbY
# DATA 5YqzsnQXpA/3UyLuDOjXmLoZD45hA5Ro/a0zQd5+f50sDpaWltiUsji4uhhJZMCGO2bti7aeSf6tS8fP234Pk+Ja1qI2yIhdtNDI
# DATA Z5Xk6pUrK1cLcjkLvaFailM0F67kA5ix8WjSx9XoFOSo5hmt4dJkJWooXs5MS7VJRqaCslLfIeyP41LkdV47zE/7ByVVDiaxP1Cg
# DATA nxokCm4w7QgyPI1xPZb+WG0bh/bC3+xJbiG3orXGeI2h2wkKoXJQUHyilK9V8TiPYqVv0n7EytF0jnjfTfvtxuY6Pc9GI/+5cD/d
# DATA E8KKQJN0G81KBI8+Ki1hSKcq/n6317OK1zR4qvZu5eckGcokEx4YFNEGQscXMQCCn8JPunDmFUdPYrkVrtM/ePRhl+EWnIx8dZR0
# DATA SV7GgOhpqNY28aDUKfG59brTbR/1B3DUD3IGJlWFoSk+XEtXV66tlmudjFKkp5PxYfUaRj5hV3JgHzm5bxptESvxW9QhB6rcg3Z3
# DATA XFIQ+MsW/RBaifFaNwaTHnNWhyD4MquMxIJ4PHsMRt/ovXGyDNE0Bn5FyLdxk3PC3aU32n0SOuDS6Z3SwbLunuva2cE6IkDUKcq9
# DATA o0DqqC+htKQ3OmqdehlQm01+ICdFeT1j2IA1StG9YaM9e7PS5j5AXZu9Nyx0/+EAd038bivYWfarYA3F/7jfHubHA/tQkJYU+j/p
# DATA N92ECZxPgws1C2iUDbw29lQZvnFCPEzWEsFvUdvipP0+yIt8YSJwDOWAZ9ZtH+YNo1tpO/xoAuwS1HWQdYfoPiP1HQyOM1IWqrHV
# DATA ki2YOwJ9ej/LhswqR1a+1z6F/wIZHkwolQqPhAFzScGMSSNs4mrAdNVAle5ub6/CLsXChM2bX0IdLtMpB9tXd0aIhUbvFb8iS/22
# DATA 0RE4Wr9nie1GLLpynGrbJLc16feJBwqMZ/+uIc01uvlXqEotVD9/7dgJBUvJUsdSuhjRvX5ShFDEg7A9xz2jqOhgrcKkDN3TtkL8
# DATA iXKLpGhmgY8eChtt3LpesnW5or1/MScSrN6zfVuYgl8QxoAC2YpaWb05fjRNwZ+amYjIBFoKsJzR7JRpRSfV5TNgivGDXaWLhF1O
# DATA U84PXbW4y5JP9VYyil+cfFHIFrjVcH17UW+Cwln9I+V3+Pkc02f0OMEkWs7hOE0dyTZrEU3nnAU8mqukxhoKM7Z8S5Dc09yIzP3O
# DATA EMR0kqhQoJh082Oig0l7P0dq18uO2pSyGYNs3MrMdqYLjVmrOsKn4GUKf5KUJixLXktuZ5iXO39AvjxELUHYRxcPX96acutruzwN
# DATA lDkNy6gWe13oxfqvYc4axyj/NLq4lk3nOjtDIWDnV2QvE7haSrpLkNIfzkC6j2vw1CkiZRT6Uil95CXZQ6Oj3mC/lF5Ky96ORV0e
# DATA cliYB6CHa1YKhFmVVsAhWThvJfVGu324GQjK0yZyar4QQtP+Y/L8H8k74g/oDPE4nNensUMzRaWotRo4aFhrzvttjVBUcCyhFmkY
# DATA SX1rmwIsRW/hgH8zxczHO+Lx8589/6kyE8YcX2iP0aYgZ2mXIHsTQAPyZPFgsdQsTJXO0bNI+xTEaOwU6k2mW4dMk8F/lj9TuUKc
# DATA peWoPMoUgOso05AAkoyrRjeKYx9UUcfIq0S/cc4M83QoS+HBEfR0K3gNlSvdwSTHflmPgZKhWuU0OFHEGiLHUDI12z4J/D6uI+Z3
# DATA c7receGWZLDiX9JleMSGSVdp1z3K8rFXlkG+IqUL8gQp1uLq6jkJFFjl9IPu3YQEp6/oHsFiMgAmJ94F8vole42i5ftTIawaK/eX
# DATA CH8ZbHd0ErQmgwIpKd6ekPHq8K7+cNQm0K/I46pKFHXOMqFaNZ4fzlBMG3d/0u/0EI9xbtdIu1cvzd76dVSJ8JQWzug/e9PyRE3K
# DATA 15x3hNnZpyrT9GNOtGbdUujCQb4EOKEun/fsEaUgwGp+Qs/UMlj4owj4SRU9Rqc0k0xe0h48dhOfOB2MbzB1QmUrWXQYTg3+1eIt
# DATA 6pVj9njqVP3rXCnmnLn5lc7WAoOm9A3wQuivXEb2JtQZ2AZ5TYeS9e1cnyhWkj4O+DTiSLqY2NZSTKOrcjIcPEC5b5DnGDeGrNVB
# DATA e8RmiX72wKqMhQTL6TLZnOz3gAUjlufB8QBaUOKmMh22+6eJ6F4w6qBmaXS4li5DLluI78j6YiIF2rg2Y0FcvWEmgnvFcoGwP5Mo
# DATA HatBysPXFPdqiuprkGaT/hTfedRdYJqnjE0GDd8CQaFMpOWC6SfdILZXwV93Wls379y+9f3kA/6lOHf94Pad79y5devOe+6WHMeI
# DATA r1abmia9zMW+EsX6knVa9pes7yCdbwskfZCeS3LpCCJ/I5Ak/6TwIDGYD3uD0xOOJC2Kgva+OWmP3ifBP91SFSf/z4e/JkZEJbY3
# DATA Pv141hS7BgfsXl9AlQT2SIUkG4nPSjta7DSr04+6JmWdYNvObqqaYkcYdzVUPDgl7DZ3pJ/YAV8r5zLihPCBT7R4t4b+d3wP0+Ry
# DATA bHghul1ea3cYD4gPiDlElmma002bdatTIZO5pOS8ExCpWPqvsNXYl4KajAmfyK+KFh921rN/IdczXG1ONfExu6CFIcRY+H/ADkDc
# DATA 6J8o6ca6XdR3dvt+9jfCNpHsYeJF18DcC7tpQl8HBMnuhsJ+2duL1QrXgZueHG6rr8k/7xMr4HB6Y0zG9ISW95x0j/q5FQZP83kZ
# DATA bSGJHfqF8gxx7qyO+orUVjLgqj5HT657+Px0EeF6KSlRnUNKi0zJyPDar4kVxWodZ4A+pBMsfokIcm/dbLVEJQWgWxJKfUlZKT9k
# DATA hY9Cr3wUtosol0+AgOdJtdcOQJLE1f2PUPBT5BKgcfmExlJJjL8kpTjBzlGiEwwOJahLCSF6TNsJZ+FJorLJPXtaCxtMeS8a/HX9
# DATA DcpUT6VSzkn3yOxo9lfEM6HwBMvhWP5PSivzFQG3/8yLPyAvWKgyrJCB1MLasJNPeFv6sQywOcN6RtkRiDsoP8QHzacVqyBf24NO
# DATA 9NDBw4TVxwqpIBlSjBXZGoXW49GawIpWDShQ/ODvRWK5DBJhJQLdqREbq8N2nj8YjDq18UMCcrSgwyoK5avCwFwVmcWKCHP4B+Jr
# DATA uXFfLnFjn59QRNSnQ8NkOcHwAZGkeqygB2a6hN8Qo33ZDeFGiq4aZvG1UJHiZWHMUBPX7R81xYRWdtxQiTD7uhVOJUR6BpAO7Czo
# DATA eMC/s3FrfRtnOGB2zXCtyyViHSGjO5mp3SGzsVZmw71WdKO4TsAOkHdPiSad/GXvKUG82+9kD2fcOc9/VkGq8+PEuKRrskWJN2KE
# DATA PE337ASmsodpezLShQJbdSxCIGZ0jDuuOXDoTm1qwXRNnjKBokHxa0uEUdZC80Ivvmc5pGYyjsMhxQV/4olMNFVI0J2e8CqaKhy2
# DATA rgj1Cs46zPMjghd+5PBuZlMQM1NQb9ld5MI8rnSdqrucamZmzMnqYtqwoIXUfc4B+Hs+Hza7d8U8UTihOB3/5u4ivNLmngkB8fTU
# DATA cEfk2e0NziaH7xR4HREFOcpm9fg3fD3Tnv+nCNB0QxiZo2yuPTF9X1iI1t7EBA3Muzn8DRI0Edkr3JjH8ZmTLifYsGvB3VkPIF7g
# DATA aq6JUCunurzbWFl2b5aZZziMyeL1jx5nWWDeEZO+AkjopLMqtTZAMI4LLPc8+z2+rLzTY3XOddTNqAsPuTVEC9y5TryrzcP9kTVY
# DATA /l3xiSRq+pC0UzS0hD56ovIBPnsa8oyqlW+HNb5eZ6OWYBpXL9WFjcZ9SgE+Lm8ZzUH47GkFtVFad8dfPX32OWv2WWp6EtXKhZ1F
# DATA Rkjm43dz8KOMxy27Xwnx0xhPTrZNiB562h9xIziVn0rJP+g4VCe/T8jm/sYSOJ6IBPMY+vYZ5c3CgXO6JBEhSBIxsyQCobLhA9uv
# DATA tJtR7R2wCQp84PmPlSwktndSG2o+xcrLKTyMohVx7oU2puFeWJVD+Ghyaslhe0TOokf0d21tdDTBpjbpjdYEwYlttlrAg7daZetL
# DATA FNFbbfmklA6G2UiFGR0cD1Av0hR8VsRoJF4YlYUDSYYxHrX7OSZ0JohQ5HGqwm7TN/bfDCAKvyiQQCVXb4+IrSaXkaoErFdtaDIG
# DATA XydgK/z7iOHXmbillGYoP67yUZIs7d3DU+uBQ7IQJjR4KMkfgufSee7aZHiksvsiInF3XLVSw2NiJtSqW48UeHzVSkGNxirLa4Ia
# DATA FNWp91i5Ytk+FiNx5dE18XRjQ1XpgD1ZBa+l8/GXahz81pmMMSKU6rU0oDhm3VV2ZVYxKmeI6C6rVlW87vWiAiqgsrCAckGa2oyR
# DATA Ge3t7PHixW1YMJLTWtH4fsWdPSH81cL3vPDF72VjcXawqX3B5Bf5lJpG4uCEQZCjo7yJSvWpY4OdNq1jHJ5qVqOwpHWmq060dkF5
# DATA c27EWtZMZ/SUdiF8ViX8FfiwTVa1ZkqbusWZuKc2STDUgz+9DgSUrZ4wqozZdkWJV/esIeZeFsSZrUjmH10BZnkoXgT6TrB4g08p
# DATA 7eyczSq03BedIbxMqgrw9wUqYZrtbo7CUfsDpXxv08lT5NKYcxs6n/K5n6+XLm8ddHlpcSYRouvV7DeVEjklpZCka9I18tvZK3Wh
# DATA mcaUWsVv0bRmBE/x2Zey9A+Wzg3aC/6qaY7EAIbyVVPgfkEfWeCxJqpZ4414eeytz1SQstjH6CFiHWLUHqWnL3vKKeszbU7z0cup
# DATA qQ3sMmJGb67dXr/V2th892rr9vrOe3e23laQTX7gdSzZvCCjCHE02DHRblmeJWUvBzglDE8yTC+XO6w0S1GllKBtSN9N/mAWhqs9
# DATA HIaHJ5O90o4/Qe8xhTQeX0SLnTSLiG7aLQ0Gnpf8xZxepTAdDXcelLnTr6uSBGs+R48tpqcRbq2gRj8XSBzuxu+av96WUa293yNl
# DATA HSJLzIcJRshjBv4KSMHarVsuVphj0FR5FEk0ZiQQ+/XQQJ+RO74Pv66PC04Z99dkhpb+RzMiOegCTic0rr0ZRTQ9CeeA7CAYGCWB
# DATA xNFNG2WH0dwEoWG+2URXi1huyTmpgbuIztzJmTyFHUExIFKKT1d/kE7fnLYEZKaXH7TwZcaRGTWDmTG1Pl9MudBmFziPIiAw4RNb
# DATA wPfw9/KgLMTW6+KcU2sVUX6o2IHpw4yJXtadEgkPuSDRmCrEWYoAKWbHlKhi7rAvsoiu1Gql182hsXFLXrTkSs5jl2BINemHfGJu
# DATA x9lJxExNark1uZAHvNdL5XkGFdMSWHu0EM9+6hDNPrzYxeMpA+yzgi9a8sK5kacsatEcT++Er3+wrUvMUTvduAgdiCgKfBqjfFCK
# DATA DrBNEpjtIlwRqW6+nUdPpDntWys4jaw/r3h2K0NnzGcm+sf9VLZimIDSdITk6nKEgIkE3IptIBtL2yEZgfv8tKFVklkj8ByC2Sm6
# DATA 2x9Oxg6ODnkgNYzxFcVQdsZtOH6P9DLOU3KEnCGuU6gvxYRY+fyKttk0hZWTX4NKzbWD5jqyU5uT0zvfdvVFjlnHtFC9Fp5b7oAD
# DATA o05FrW7QYlSsIyj9mmHfRyzDGRPl6lKttaDnLX5+IZKiVceNabtHlSrN4hasVF5RMqqSYuDmnjHWQF87vYdSuiWlp/U0pCH0Q76c
# DATA 0S2jX/e5sApmCiFcJlUktjUvOoOSUNLvs76u6ae6rNXOD1JqTaUNUSk5Ir1fj2e6QgEIBn497oiHvL+2JlrN2tjae/MJy4XXorZy
# DATA TN0ifHKhWGnaydR8Lydr4x8MMx/OLSqiZuyXUHHV8KUMbVsKE6jFm3S6WL5IB5RlZc4+qCzcf+5uzFwrp62ZS6aJ5xw6g5lNE9OP
# DATA TRa7XHM8qE6uo/kVK5fa1D5I5j6zBrMYNsl/lZ8aZAL4u8beZH2UH0qLVi6JFtHXVss6YxJbXA7q1PnWXHTSOifCnOLqYIX3zAPS
# DATA jGHZX5BLJyUyD6P2dEdq4ghBP0rDisq16mw2/ZnpKgfJuhhD1633OhjuypWIIlLlNsWfpZACuJn1NPWNpbMzdgSTM2CWRGY+0mnv
# DATA ml4D6nklcXLzWcWc5+VADzQrrx+IvZTzh8o9yPbRDl4a+jcHTKfjoGlfHkWbnu3L4X2pLhp6X5qLgdAZR+3LcSrB5vSY1hQ4BYuI
# DATA WniFxl7YzdDtopMNVBhyVjfaH9jvInsnus/sh3bCxkokTWLxfgkXfvam+TPc5W4V6wiOt4lh45wrdEY1c/Ar11+MW1A+DlZ0xLTk
# DATA SE0354eqU5CeEMA8LldGklZOM4hQIUy9N28KPhvXgL6bmsWJ85VPlYNnWzpikHexLHfQWCyhXXEerqaMOY6xNWN56EtbTAwSlwUs
# DATA 99zMuFKda/tzlfITzcgBPa3Dgdnn2W9MtAO5OP+RYmU/Rpfmp9MzqATpAPR9OkuyTxvBhpaUZ7HLNn6TxD6IpkNXXyHhalDGppLh
# DATA lsJSTOB1iucW+t2X7FflmIWjkXSHsDZoPat1h1oK1BpRJDhdIHwW5kjRJBGOcZBGNDALqar3CmDKJVEpJmwKszQVBZD5zDhQyfts
# DATA HbqPWikOKpuGQc81WMFnxaoP8te6gM3WS8SsbMcNT0Gasom9Yd3Q5+GSiddLMdUSCiTl1gKJ06pktvS4sADttmgrtVo0/FYLN2mr
# DATA JRPgRH2yN5+dwzWE80LUNULjakxj0tUZ/7fnP4XD+ylHThW4hs6MI6LmgDIhb99E9p+hSiywNIIe2z7Nx9nJ+sPuuLTkDKJk8s9W
# DATA krezU/kLkwzInzpTLeE8/e32nds3CcjNz1n7rWSDVJmUtK3bP+hNOgpHkzKx5Y2kT7gtNP5klP2QYas4kpOCuie9XoIN1L7h6asl
# DATA z/7dxHs//zmDPgkIjw47q7g4UD/jeHmLLnMEmpuu8PnPEK/wQqvxV/+/+h8crv0eXrVwemrD02+kDURaubq6Sv/C//x/F6+urOi/
# DATA 6fnS0uLS6l8li3+JCZhgUBY0/1f/a/7v5ZdfxvMDRJGdMFS4OIVnq2yPrJvuIhDtKOtl7Ryh8xiVYKm2XHttubawsHOMcR92QUr4
# DATA m4yP4XogiFIJKiRg6e4RJrk5znpDil08pszg9zN8O5gcHS9QIS1PJzs3NquMzH2YtRH5jrh2xFUwfUTjAj49Bl4SepdhNBL6G3Rq
# DATA 0LdsRJANHbhJ9/EGRfTG/kA7kRzYdwPBgD/MDiaMJoNojMiCMjLuAqKzz7qJArKR7swazzHcRXan078QoXFiOg9+mP8HnP9Xr15Z
# DATA 8s//8uLKf53/v8T/0kmeCV+dXl9YgIOQj5OzZHPUzU/aN3pd0uLwr+ScguDoWJfSvxnSw/oBlUnL1+XbHz4Y28WQC3mQ7bMlrqxb
# DATA 2L5xZ5PS7d2h1K6EDv73WWmXU+XldHIaKseEH0OQNxBIFHhSCeRRGfaCOCp5nzckvqG4AHL4UM0e9vBw0me4p1E2yfF2LI0GD8qS
# DATA GFDwWuFJ8td/jf/UJG+ig69hN0SRUimUNupO/AwETJigtTF92kdW6oMPEufF65Ra+yZy6uVy8H1+ALJAXgO6eoSAFVAJz6l68sEH
# DATA Dis+1zeXkyU1KikqjGHuRjs2OCuT0ympCVnG0xJ9nTRfj1ZFv8sw0+cLC21EZEn0jIN0eL+LIkiJd1eF0hup5MBqDVC5/VL9B7uL
# DATA 1dfa1cO9s2vnVf336nl1Vf9YgRfXXmvv7zlP1N9Ly+ev1GvjLB+XsBWcf8wBZE0c5t4ZHKrUxC+xZhiTAaVYmB+ruft2srJcRkxq
# DATA 2Bm4bgIYvNEneV3dU3zBwHcdODTdNuYpvK4QWmHf8F6avpPs8soHGYUpdPVMeNpq7WF3B09cXkMcxbv97o8mIO4lD/AebMDxpvGe
# DATA J+fSeL2ebGX5BNqm1JtJmy7sKoliCsexolyqsDnao6cq9x9mM8HhDBD/dpTdHxzIPXqYjLpHx+O8ppdNdxi22Uv6fKmnZbXCNPn+
# DATA VIoSKyFakhwct/tHWee6MuoTN6CziDkgHRzfwUPltFU9WE6svWlmEBa0YAoJnx+nD2lRw+oh701cs0qiTm3DHFr8T60/eFDCSLOl
# DATA xeRSsnL1Cvz32tVVuufQI5qORiPZrdVqfIAkyNNZmx1koQa9TnI0asNwWCwDyR9GPhxgNh7MjI3InRNgm2AdCKteI3zWYG2RpVC1
# DATA DTildxt3T/tAA30SmrmzyMiDdWmfjk9VAvruSNig2IKqv+ciHtY88koUzL7SVfDePcM5P6/QSpzJ7FmTd37uLLMQa7iSashxls5k
# DATA yeDOG+GyNYjwIk5WDwNd1zY3LK1gtw2L+Q5a5w57g8GICChvhc4aJRBD1HlK275Ei6k/hO4UUPg3kjNESW2jbaSBaQWy8wQ2FBQM
# DATA WlIfhw2dl5PziuUGjUSoAme63TsawIE9PoGRvLWN/ke0h6YQ2e8MRhtMlqLkFmGm+x3SNdqUN3ioDtRBr909ya/bgPnQLX6KuNOw
# DATA CuzjYqowTZ3p7uNxkAHswQDgKBwgaCFUVb+UrCWd7uEh43GTtYZwl4HkvA873pBVTB+WAxnDs6i2cC25VE/OHQup9A22Lv9Fjhh8
# DATA l+NewBdyBch7optN+x6wbkA6X3/OW8lq1Dkvhv5PPTk26VeUH+tq2KPRJ8aeF4fxKevkb8HlbNWj72hT23l4Emfc77RbuQPEPtbY
# DATA PEA5/joTWBog0gpAvj06us8Z05uYb0LND88L147gnXBugA05czdlZCYHzFmiqWiCCUtKzPO+UeOq3mXN6Bs1ZnffqOXDHsp1tRQx
# DATA 05M33sAUdK83k1fxjIeWm057OMas47gfS5o3JrS39nBYJ5U7DzGvK8ZaPqoOj9JyjXuzeVQunUXNFjCIPsNdbtPGbOh5gouwdnNt
# DATA Z+3Nte311t2tWxWQ8B82kuXKjHp2GEL+nW4PeOMGkJ7WIgJ/dzu9zHu1wq+C+s6RKuUHx9lJm0cOrZeKulWu5RliU2+2R23YUgyw
# DATA Qd/C0sL0phTZfYA0zW0JKSimpIPdDtxABPiGmrblmZKstb1VFY1xYQR9DuSmOKgBw9NFMtP9e2Z0kEVCVoTJW2KPKw0PRLkkz6YR
# DATA YnuejNPK9t03t29sbWzubNy53dq58/b67dbduxs33eJrm5vi2FIJUnRMqW5r/S50mSo1CtAachQl5rjgHHm5RVhXz28lmN76lKZU
# DATA HUA6ZkBdaxlPZREI97PP8REheqLPiUZF+YmFg0QGtS8ot7jBGQkwU+Ja4189+zXZ5OJooT7CVY3i7tTcPeyOb5CHSLIE15I1UkGO
# DATA lLEKIX6FHC7pOJVY2uETjlf7gJPinZktUInthoqSk8+vL/wF9D8tc/r/rKrg6fqfpStXV33978ryq/+l//lL6X83iY8ya6+8wikv
# DATA EapZ4dySRBGoTxwpK+uABEbJK8UKhJTy6qr6hYog9fcgX6DMAej71uvuK7MR+pKoIqNM/YXmP/23TiCjnoyzkyHKd1zhZARX0j6H
# DATA vapa0SEIL+sFXTVHsQjsB7sgkvc3eeizBvewMw8crUKfNb9vv3nrzo23yyYfJ6LOdjgZZwexICQJG2fktOyOjN9PGLWI3s/vvdRe
# DATA FkYlFqpttza2t9a/W7IR4B1IeJX3FhM6xTIcGWNiKd24/e7arY2bcqsgboqLieZBIzMUnmoI2WJJwXC2SFMFF3gGT0vl8yhG/eKr
# DATA r5Zn9cj0pPUO3lZvrrc2tzbeXdtZdxIp0NUkE2oSWF3xE1hpB9MFJ/CBV57+6+RPoyeyRaKFncRElssAvSVXBVqKnv4gXIgZi6Ay
# DATA sPB2rQXutNJptY3Z64ohn5Xsr71jCrtrSqoec1ipZAeREajfOIjlxdVrFLp97x4l47LLYhDtYNQpHZRRH7aCj+QncOlLy69y9Kj9
# DATA VXme6eDobuKmqLR4hth+XRTgKR1BiYDiykPHCDWZjOXlA4qRROnjAdq5k2Q2S2eXLolzgnK4ogig0N/qPDi5pjqZ6xdInhSfLaA8
# DATA a7fUXN1ee3dt49bam84xVgHuHDRtt3qb32xnY1Tg5Hb7t72oeL82nVaCyIMNH6qbw6HjMyERpfR4kJNCfn/U7RCUQ9pHX9uykzOC
# DATA 2mCFqN9beMpO25jsBE81pm33Z1r1L5ZzKd1dq/5du/r3mAPB/NmqVfeAfsFGPU9ZsXehSRfkgYLJN9szSdFhs1GnPAEasVRDxMoW
# DATA JScr9cN2hdOTIQuE/P7mnS1yY2cQDu2/bnsWWe3rPzHnDvXDPsccIE14AdJH9YrqgvsUqlC3qiEN6hjCmxpJbvZ6Q2UEK0XwBJrM
# DATA YFHcCjQH8Ax/K92c+q2QZdXvH00yzqOFPw5H7SNiPnRhuHJ1q4Sozq3RS7z8gTYsvgjJcQf2UlONRUfiy26bVvdbOzub21Lz1vr/
# DATA dndja/1m6tw6Wmc7Mtu6oqoGSr+5defNdSRjwGax3kIlHAdhYm0yPh6MRCZtJOmbIFADmSEoQV/8e2/t3fXW2uYG3zQgXlDAQLSU
# DATA ngmBr30P4Wv1DmbFlPRiN/1eFaSXB+1RJ+vgX+TmlcJ5qi3C/1tKr8dLbo4GQK33Ej2rKC15Wkvc6sSgYXs89vY+rShJ6Gv49w2G
# DATA uush2kBF5wnNWYOKkBUsoNF3NfovlruGWlWQyJVqSFRrpFzPM61fO8yQcMyYI4EbB/IpA8XkB+Kon5LoC5sSddHtXoO7wT9YC0eG
# DATA LdVwbfC+sifJ/uEYqfYBdoD1Cqh2RSavuYgQNZP++3lzdw9fIBnmbpd4OPSWLDKq+v1B5xQmEz+/3KTXYsq63j0s4dPXVy9RPiT8
# DATA T/nMmbTrkX6piqFn59yX2hAT2L45QYVtDfnzEj0HYfhcTzO5kzXJi4yzpEtxeHsAfDBXVK6NB6zXIm4OmDkzXezb+cEHSlNLv19q
# DATA NtMBWZbJUseFanpJvdL6hfVZdOqtIS7oM+tWAS/OVSaJ5OygB2dQbT7ajzj284USbe5Sufm63szK2N3kZSPKXm8Pu3U2hte1Mbx8
# DATA HQZekv6rp8p1E0cgqulyZAAaK+i6alYM4GGrRaZy61uoPm+ujUbt01o3p38FkSIvv6EM6/JvTf6Fb6HzL7kfYT3lWHftJuEzLLe7
# DATA uPcGa8Tn7nE9vUyhutndrY0bKjRFVSbadSA45VJZq6xgXXx9laVLYh9GC95HY9s/QihLrZ3CUl+xqyInK/iMn0Y1U3Q5VBIoQ/CY
# DATA mJ+Hs4KxLsw0QCj+Nl4wJR/zdF8wZb7aqrl0HakM+S+RyAAF9rOSxMUYOUAEGLl0gK5wKH5FOVgJS1QsQYVChrRhSxj0aNplubn2
# DATA 3fXWxjv435CfItFaif61nQwF+/bo9KYKNCoxyAwmK1Z5NWlH0JCrLIIfDnpAoJ38GiqEj1+VBRpAqcQw6tB0WBgzVoFS+oM0ch80
# DATA bfaJdaSR+5dKOWrUGMtekpVw0pC9COMepMchW1ik8mJZhMV/n8uWPy3WnwtK3SaTbCz1Fm0ukw93jyDWsgNKJ44Rn1VJQ0Bu1P37
# DATA Zb0zd7HKPQU8icXxv8QqeThBgac9Q5sMclIhOCMBgQYWdlTSAzHSSnm+zkuug2qVYVyr1SFIHyTqZALzasMxci+KY1KK5oCew4LS
# DATA BkvNJMiRi86F8iXXruK2U7mVo3lb/+k7jxcdWdz1azdurG9vt74DJxbZW84RSnI6kx3UExrkIsrU8/+29+7NbV1Xnmj/zU9xLMdz
# DATA AAoAH3rYgYN2KAqW2ZFIDknFcYMICiRAEjEIIDigJIbmVOxMT6crqaSm6/5xa6q6u/reW/dvxbFjx46dr0B9o9nrsd/7HBxQtDud
# DATA IRKLwHns59prr70ev5XGfLhGwbK2aK8V7wt+3O2Ajv0JnOjlmJD28c0oOWqPyfsjonRFggOdGjmYgfsZjuqUsA1OEHM6U2sYUowz
# DATA INqBVOwML4Tv0OKPq0bP4sC6Fw9gh8/nZOYhKEs3ClgOZp1LCjJujpphYnnju9xvgjGT+CfBgoaTI0jOkFKOnX+Nz/KlCF/SKZ7M
# DATA galASZAbQx7yX1FJfeVYWaAs2AoGSCQIm7MYp0oMxtn5udxBqENVJ4luwwpHgwPD2fy8ZMWhMDbOmxqIZCtF8/M0feeBw7IxdBrd
# DATA 0CyYIFvOYnSYEk2XBB1D38Vv+HNeijyyKTHN6K3SPTeKa2ar+X6LEhhOX4Jiv5R6iEcQ4v54ffvxJqgH1FnT1wRB1i4TLE4BIZYs
# DATA FESMpAspe0oaFl6+apKFH1BFqblgayDpmXoKWh3UFMrlj+DJegMHfGFLywMNMvVMalMyapQ3GxDmJWvWmxVdtxrwSs3hPzmHe3Vj
# DATA /e2Ha6s7gWE2Rxcj2c7E3jYBRUdf0ArlbKfqq/IdY9zbk0kbuBfAkviUgZj7sUx+aWfLNsZBFsJDYPdM3vTbeZ4VqGY0DBxoC1Ay
# DATA HvTEu0mhMa/rhEEuFr3VrLqA4WD8tOUwgpBHxB+aVs49ZPgFvFOSPoAcGVids7mXIk5Kn8aUafAWMReQThXtVZW9u7fZcoDvNWKK
# DATA dIDEeo5FgbJJkPchKs34BeIJzRRZkdoEdZbkC7i2m15xnL/3W/P/56jPKw8Dyrb/Li/ffv22Y/9dvn3t//+t2X+3Twf74uw9AGMh
# DATA BKeQp43teTwc9w57mFq5beY4Ihc8nYgB5SsU+DCz1LOJYd3lK5wjVxpjD/YHk778AbCa4g35U0UDX6kNGQ78l7EW/6D+Higo/dj3
# DATA uZXt7bUH64/q6zsY+YCCCCQqGsc/LrxVJXePRrQ7ad4svuW9jjfma5X578TAxyqPwKK3328nSXQflyNtNXrXUSkqxLgQQxwMx8fg
# DATA jMQcK9XWx5uveQwn1shWPno7+tvoztIy+VWyUxYkjN5Ndndfe+vV3WeLi+XdZ0sHu89eP2jGzMI8K57Z9Jg62mLVOm+PjhmBebRh
# DATA j6ArvjHCiItOVcrntCUweA6ZCxDiJbp9+1bQPDF7B+FN6qEqpEJ6qELc6wzasdpPipU+JA5m07R1OrcC4vlrAYqzooI1cRh4REAf
# DATA /radt/WgEgCawLrA6nsHrblxJZYDhv0Tl+Cv6FiH8tqBSyTkqMTc3PobGvycvHSgou73C05mcrFiFp9Jb9ibH8A3sW5igP4aT4p8
# DATA lBirFhiOmF7piN7i19Bgu5+oib+i1e/u0rm8U3wrV32XoHrOLittVY1qeakpyZhSDcqBRMsVUr+8J+elL11VYFpuL9K0VGJ5uILf
# DATA dATUWeus/i9wx1fKfy86W2n9t3Lzpri04F4rztOwQ0LB2XvKAhxSCRlFDIcb6VIzoqARS24zE/Bi5SY3CyTY5bOlxp0BRgBX8rRZ
# DATA nI5W3oYj+847cWD5XYUbEK9RgN9ZH07eBvwfZ6mCdw2PRDXkwGqB12BfvlH/osLsDkaLy7ejefpj3B0A5BjMxpKfUls/Nbvv0PJy
# DATA 8GCWb34x92d70nZ9howu3IyWiuZig8eLdjcvR1s8n1CeWAzfdyQiWBx90B+SZ4q9HKSvSkUFPANjfT+e4q327pYkytWt+srONIot
# DATA yTNHGn21b6bQV8AtLZXYFCm93Cx6amyUJSGGZv99rrPE16BvrfqPRHeN3+v3PJXoPXi3Nzhc23CWaEr7Hm/eX9mpt+493n7P0nTK
# DATA V0573X6H+R7Ptjm30isJoTrAJSkpIDFmOiYp0iQsF52CDzMyEaA+6Uow1YB+KCU7Yfqwr2/stB6trK88UKojpS/MSD9vsmt13efZ
# DATA +pbFuHUN1jNhCMNZKAbkL8xeH4I/pdlARCnjGRs4bc5kj6aCCQpmjCApdSxF36sh68CbRfi1dDdNPHHKYgEdNu+A4EIbNDoqLZWW
# DATA lt9Qjkq25xVWG6rQqIz7m9Z0vo2Nf+OS9EI6+Fp0pqdVZp6skiDg3zDEAoR/PJ/TcINY1rlS71ATKUcoNtYUf5FtmsXTM+4moMSR
# DATA DMaiACaNhYqbgmdSMS0pjwe9EPBO9hiubjza3Nh21LYBzuKf7liPS5EzUj1fDKr7Zqxei0MwnQ0YLNDX4TZmD5G+Sb/nXFOCIs5g
# DATA xpKg5QV7hCTu2ixxx6HnQgZFJ+Eq23hbkiat7CXyBtlKG81QVZbXLJcTxAZza2qoH3a5MCiEAoLud/xMuKwAPRfw3QYB0DcddS/e
# DATA k+puPEbgFd/KQ3Mqq2jKFSEvWIIQPguS0K3ly/EDKQBpQFDmnjyYTEXSUijagKd9WmxKrYErt5c4gGOusIxcE8cfddNaSYOBkWjc
# DATA Rc8ZR6lbtDYwLiS9Fgktxw82xHkOvEr4lFgT3Gyp2FhqWs7nEjuuUYXDH3gq3hDP3YhvGHT005Mhigb04KKZsagjL2NHCvhkSYqs
# DATA pF3v9dWr8LwQaKuqCewqDdGKi6xeiU22Ave+F+GxsoAlyWMk/DBT2MevxsXcjMU+HJojR81cqop6mwGFhXwMlFE4qGIfRF3aq1L5
# DATA hBGNeK+2VMTBN8badNJispJJaArTyFB7umALNDnSmvG3rqY9vz6NSkNoiWk41SShUktrf1bpUeWtYL99dGCR2Zqt2nkr0+VVyB7p
# DATA IUNnM2w6Uwp5zHSqDxlgM/i54Vdim2ZDGKWgfUUFNNQZxhiV40DPNMQbTe2pZCaHsvZ3+ZarRJ2bcVtnUpSVkTYR9RosOR92UR/I
# DATA Ou4KZwUpzoXpgpOeW+Rh1EbFSXAElXtEKhgBcWIvBl0t5p1z6kTyqFARxA8kR5UwjsQX9uLjXpKgv4+1mM5i7KwQ4bjT4qBCoYvi
# DATA ErfsqPtMViDT59Lzvc65XIfa7sBhK4TpUcMQAEbSgpMQnzXw4KRPC/qM6h+arbNKyurmsAJ1JNP5dwjZrDYDozD5J3XCX/vGAFIN
# DATA ns7FFOawEMNcnXQnfBGPSXIK0EmKkGq35Bych7Qt9G7Df7oJxVGDGnoem/klxndW1h/UQ4xdryhZObWZssM513zqs8Td42EHcOU6
# DATA Wv6/NDvNYqVOSksWZ+fSHGMymOMlpVoTEZrfDhLSVEl3JibtisJZvDjEj+XZMUWkTm96+k6Z3pfKaDgqiOrdUCFPag56+/nl4UYh
# DATA 5ZDU51VGRNcBiQrx3mOfAjwwdk6OR4lyeesOEnAmaif7vR4pviFKD0BKassyJ30Ot0WuAJk5jP9eHHsOCqGNFNfAK/ZJgqQXJegZ
# DATA ojLb/6CylGlMpT5uoFnYyR4G5WBp3tzTqnceBzITQ1JThj9+ey6LkhQfuVSHuN3wR4XhgEsuT4344zUqNGvgxgVFqB35FTox+5VK
# DATA 3qbOztZ77olfPp1nY1GZ5KRCkS4kC6wfFGfIUGqZMnQMzOToHH+7UITd3GoIlWNr7ujay6l0uVzKAgIq4tri8HWAHaHMJwlphFIc
# DATA a3Q+t+P2oHcAUghnetMehg2recHkbTIxF16EhfkMp55Tw2EqUVMPEty3HD9enRDOkcSMgoqmyJSrknNPYMfWltQ21x2cHCPYaUES
# DATA jR66ppOJboIu0Ibiw9eu6woKetMthisKiKwG+YRMgDizQEdGv8MLdBZZxKg0ZTxT6ghTViFMEwzozaV7GoW57NL1YE5/k6dKZh+0
# DATA 9ZbSiNFOunX8CnGA3hxK6hiDG3oi5GYuc9apIlQmg3NV02QFZ+SzN3q05Z4MSNU/N/vGHhrb3JOjjasGU1XHgHnrvPDXgQRu+f8d
# DATA 9w4Z3+9KXQCz/f9uLd16/Y6L/7K0fOfa/+/b+Lz6ysJJMl7Y6w0WIGhidDo5Gg5uQZTYxmhSFmyCcxpD6Gh7oOEyPVxSCzoSsDgd
# DATA r0B2p2uPD9Hfbk55BY5OyRsPNBmwcqUnnvxNgbw/g9PgS7sBevAxkKlAIsmAl990v0DTi3Du0gncglA0nS4NqdjRdIw/cbp+e0+w
# DATA PR8JYZUBkLUq7SE+acV8mVZbKkhZjSsUsCRPhTI9SwW8ssVEtsSrBLQgAcvgbu5ijFf1WXjKqzJUQr/q2ZJNHTTH9xtdrEHQvwVG
# DATA ctQeIx7JssIjwSsmJIm4AHuiTtsnj7Syy/YJN90eoNAbzMw3VtIb7o5r252OR8F1F9MrlwannJNMJ1KyOjGcBtstSvbQK5swG4DE
# DATA LxpMacKm6xmjIu0++4YyrWao1bhJNZUajjtb47+lUMydMs7XWB2HwVSPxcqswSo0TzBFiZMjw2na/Z4QkxK90Nygs4QjKjHw8tJg
# DATA KXRZxdLKcIqXWs5SC4uJhVBXLf1HKcmQjHbQZ535guwNI4ZQ56WxE2KhnCfur28DyIrxiI+Hk4XFUpres3fYKZazb2oo2Rn4A73V
# DATA VKd/qVqmRH7ktG45RVunmqtwQU4FPTlzQE/Ov13QkxyOhHStoJtesp2VmahK2lUaTIK3b99yOlzTftc4VG8sFtOtJypTUQq3oPmj
# DATA LImTIWXqLuC/BkmBwuyJGAFg1PZqLXEYdzZuTil4H2uhlnO4Q80mJHuJhAI+kSgV65RBEymWam0c4oiLWnRm1Scah9FptK452E2G
# DATA 2XLwgajx7a2N9Z1Wff2+TsaHZtwn2E7xWvHcbdGAq/TapGxkINK1jChBtD9cng3OOUGHSZfH+xIcFdDmhWSGQfkFq51UzavRfWQZ
# DATA EhMtYd+v9v54mCQRZihQwd4qhG0yRMDzffStxMyfXNhPAIYfbslXONaWMAjEdQqC2euC4Eu+nB3CR28f7/UOT4YnCcflchRtwp7M
# DATA 8JbUUJqDAQHyeAOfN67VmB4p4D18OGZI/oIRi18wypl5ztI+2D6kpgY5MbgbK8cZy02VbCa6UYF5C1lZVOCxXvCSltXoZiysgzAq
# DATA ge16rXrBPNTtCXOfcEyop/7Wq0xMl0K+UpUA6wLQrCfp2F1B1q0WptVH9iyVcOqJxykTg1XWyCZNeP8tSANg+d2L1XLSn2glYNIl
# DATA YEXRTG2k1uh1ZEbjWswEeoALmkOwWcMMg5bU+X0E01ZFDZ8O0OCHRVbG/FCVXGoWm5Tn8Wh/XOkNF/rDCfhRL+hwYQ8OxnJyMQaB
# DATA SBnqmjKz464QQHp8jrIbtUCNKi8pz5+q3RfUpKnXlYjgN9IKefZvn0+nPig8//6JbmP6h6tn1lM8le4n3WNwUAudYZ0I8oIHPiDx
# DATA COS5UV1QgfMUSA51+MZheQcmEmrg4QUCdt0MQXXa6eCm6KwyIH6pVoXSLI8H9sagpzCaudYX/KfTxoqrskcZzS8qL3CCCoFgYyF2
# DATA Q55LlEZqBu6G+OmuSXGp0Jg3XmqSIaxGseP77RFkEWsNTyajE3lxQrhTtaU3FhXT5H5St0ARqgfISC3KMf4k/lpnCqjasLUBDcsc
# DATA TFE8wlMkY2TC1xOUfxkIJZkM6SfCoUgwFIR4OQe7C0OnGN6mlHgGfb+w1ZSdEeOdDCCebjsh4P6CnfAohvxuJ/tHkXFigISQL35+
# DATA 8THgJEUXX7/46MWHmEUSkk5+/OIXkBMyuvhYZpSMHah5cKF/fyBYRXTQb2OPGcHpQ8zky1IHvyyhnxCY6ROs9g8XnwN8E9XiJKL0
# DATA 64JMIeB+MwTYk0EPMhaLCg14qOjiM/H+nzG95T8BiLlfxmp7wBCjAGIkZRxuaKfdPUbzWMwXEM7KxJ/6NFQm84g2uzoZqh58/wtM
# DATA ffxzTLz5EaBdiZEJ5/sUNwIDXXRmVlEj2mWBGClDIdE/GTKIAgRZ0i11HO4NJBHJS0BoDMdlgm/JAfg8ram/iUzSuXgeuzlC5YHC
# DATA zzJbOIgv/hdlgBbD8cnFc1lb4UwtufMik8tniPAFDfslZop+DsD4JWrVJ9GZt3zPq3AR+n9eicw01AxoL6j6V6JAeBmQwSDh6YuP
# DATA bGdcvbgEs9BcCp1EgOEUCKMHVSyma5YXC+JDyjjOWqGgEDD0+ho8LE8/1x7sH9knRh5tmN0CDO9zzBoLmbV/Px0dLYXQLRVaw/WX
# DATA GVlNknHPNnckPRgGreFY2AEkxaY5CupRqUOToY1wo1C0THWees3u/v9tpb39o+JALzUQTB0K0qoUye4wmhWt+zKrcIJ6T2dXdFiJ
# DATA UYgmGlKgaz2s2O4gSzcOBwI9yeEgiMsxurI24vIBvwn3is2mxAph6wXFKbXIGsjQWKgs5Etk4G2RF6LKgs25TkP7s6is3+2OaoTM
# DATA DV81ipW5SLThIZRlASLp9K+5VKBq3XpeSCRrcZiSWfgjacHT8Up+iBasMG+xovTEz6oZ00+qS1VL4nNpPDN4ClOn1HzmUpxLC7Kx
# DATA pSUiGIZAi+eJJKXwUS4PhmVUDYwwXYG6BhBhyIcwnytdPgDXRNyz2EMEZhjELtdY4Yhxc45vnuWa7YTe4Fkndc3+s1ipv+PFSZuk
# DATA vVoDCU3yCCxzJiY+clFN5sUK5TqA3dRGw58GMW95xYLFrtIRFA9f2Kut6KrMAwBq/LVpPdrgTPNNeaSy7qKrX7x30uuD8KPd/fTb
# DATA M8KB2Ro8FxBsOkSbrpi01LJOp+C+pbSHknvDijrWSRV2GbKNifIDp8DzOct9CyfS4FFF33ML4S1BNy3Npph5UFpOKyeTfZzyA7hS
# DATA iF9777Xj1zo7r73z2qPXtv+efNuCXl+N6husaJrBNQsRHyLpEQYOWRSFimuNxpFdKmj0SMAwgliDY1KKLGj9qlyEEJVsBnNWI0Vq
# DATA 53O+Rwg2rqRaUJzLciSjdhPpS2eyfG9Kc4X9Lv1ifie1NtZIqavGaNl1GMnzzMX3tJ20xgTPKQrUKjCJ62nkSlAH8xaGKjhMlk5x
# DATA 5XKbDmjl8k9Pepg+V423ZJZuUJNZrmZ8ugEBxm4hZuqTo1mSwZxNjYrdXwthNBW2lAMy2DoxeEIgYtqn3Egioduv3Ng7JSPlgYEL
# DATA K4Vcb5Wyud/Et2StQavqOC+bjTEhZ32sTLM5Dlpmil9kCsHYblS62DTrSQAfNmQCcRxWZamuIibIwBvBEptmLEFHDPeo394XTAwA
# DATA k+LvfMfx9svV95SmmfmvTHDkwJiTLlVhI/O8GgqaarqqRwsaZKehma9OdWs1xsrhK6qQAIaJt9SmSPKeKitFTg8o8bQYrpOENqfK
# DATA bZK/yKHxxgF60Ju0uNGSgxtTS0PkS+7F0Mya8IHOuKFhQzz1JCimlmyhHJtR9A55qqBXo+3JcDRClLRDiUSb0KVKtBJJ5oWJtHqJ
# DATA aDNnl0XLkjiLRwhaK92pxAg+QxPw/XsVb26p0UrjhnJvpys5ufghZagADPG8oIxyhwKITaaKetYGvY4eN3CA8zcBc7kbr/t+py3U
# DATA 1UDQT+HuYjEcsB3YlVTXLrkvWVVc6Vbkbnk0Ymd++NVRt93H6O3sXeodfMy8Ao+cJGF35nw7HhkSuQGgriW+FdOVU9eekFZ+mvkG
# DATA HbbJ5AN4cenbhrdhaAEby0CuOt2plw9P/6I0q3AMYt0qguuDkuMrUO6R9utrPmN9hqq9XPkkp6hM4rCtck8s3fdD0yTnvibW5kCO
# DATA OgbkZc6fnHlSsXfEuY2U5YIPddImzRmkf596nNS5CV78EnSNkakZvfjixS+ii9/DmRMvcS6C4AigAqSwnAdtPaC6+gi1xl9efA3a
# DATA SlAc/wlUxl+juvwT7sBvZ5qZFM1EDvYd3oNb/fYpZPAg5czV61SYc8zPy7OF3qLf5sCVUJfObaHGFx1MrRd+t/xyUuIEZBEMRau2
# DATA Xdpk82+pGpXXDtpxjhv/gTsWefuTohCOlgUFuTVOMHOQdFaurIwPT4CdbeKdgjRyir7XWi2xbbRaReNNMDG22vxKIVZafoL5B3VI
# DATA Dcgk2R9yIoBEiCvSYob6SilHkNaz2++QlpPCtkh8YrMs/CKrH9nYWPNFWDdojpN2dmSxsQpwKsMRBX7KnDBoeUaxCe1zmIDlZNw3
# DATA NX7B7pVRcYCtzBiEchnDZiD673TUramEYWhQrMl38A+8lehTJfyqGMZJwUnV2KXJzPQODkvJdI+wOAA+RE5fYjd3pDu8aVi/bb8J
# DATA pGh5jAq3kefUkMNp6l0+hK/SdFmyFF7HMVMBkmwsWAT/W+P299A1l4t3vUe8jdM10NFG+RUaqATbn4nPBpXV1CHNbdSDqZpqkIyo
# DATA 9Q3drWbW1HLyRZOnWbuNVPubD1PRdKDD73ySw++WAQCvqLME/lKmAKXk19TTEqsEzPti0lpo92i1kAJaLWAqrVYccD0ldpPqJaky
# DATA c/ygezo9LweYEboO+usY3Izii3/DrfxT2r1zGoQsKyTYld+MAiZTVjmXyDDKOYowrTbs6F+/+C1UAoWRQRU2+T9C6VB/JRKU+Jxb
# DATA A4mRsOqP8d0P0ZKHMpyQCVCkK0XitQ8p0RLoyv/RyBmOLfscaBdtWVgnINDCabMG4RnkNGCQ4imlRCos/XUEcF1l/BceVK8c/j07
# DATA /mtp8c7SHTf/9/Ly8uvX8V//sfFfWxrmHRN1dMeEwEHafS/+K3lTbE6CWe71JpCKSzo5sLSX5IsB81HjZfbEFvsnhJHiLx8RhtkX
# DATA /+Ljw2YyI2Mbw3GdGotf67ZUYreS4bxnSk0lywue5eUeAFb0JqdkwK1akM92jHsh3l2MKz8ZggM9RE/DQeZ96dNOHu2mWjE2HIqk
# DATA 3bVY1MhGVpx8o7p8u6lwpfeHY0BQ1TBAGISuPVoprZsBh6DwVT1rUxJL8ZNeygQgNTPCMK7BVv3B2vbO1nuxje9kIjtRuYf94V4h
# DATA npfYrpZnsvQICVQ8S+WGx4AlqNnB47I+SDaJWp3ABOdJm/sA6l/d2LrvJ2SGkjKhaNWc+Y6Y5C4fmDoDGndO9QMuaVca6WSvrgcG
# DATA NCjKGhEhPuauSTObpAyTFU0H3fV6GswoTq7AT9tPuuWgPZTgOuBBANrnJRZs4GPBniBPUBPt3LD82wPC64KjzHmePmqB/aU6mn0U
# DATA 4NwQg95PEULKwHpFCoZAACjMkPTxUTNvkU24ZKewUCzplTCMpUnTOxsbAF/5HhL1tu0WRWXIuF0+jtoYZLiFtjtl9DHXLtbDg4h8
# DATA SEnvf4y2AebeMgxFHPi6z9r7kmJl0jpiww4geNZCUETfcpzLkB2Z10O8jcMMz42601eJDRZqPB2gDl39VAjrtOZYhynJG1hpD2vJ
# DATA KN5aUV61pktByVhwcfHc41/4cjA6w1D69zqJYb2wjAopFgwZ/1C0AxQGgpITSr1xV4YzB/LYt8sHEDR8trRcunv7PA47JkJJeVn4
# DATA 6sb6zsraen0LMDvr6zsb9kaiCHkWI8o8NIBc+MXwkJ5OH/DFeAyfErabnoCFFI6HwaC94ULmgyH9uIoVmVLFLCEl535ULMobyKws
# DATA rmXEW6RYOfTuOEOwTCAsBrz0aUANFYqMIzAIVeujjKnIFeMThAcyiqxAbjtBDH5cUkMV1zRjOB3DQUAhIvUgxRxAz+a4c4v8/Yhc
# DATA y1TAeBxCkwv2kZ0YUzye50JwNuhhwl4A8IfF/OQ8CCyoF21A5R+2/JgpU5zY5ACOtZ9DJRuNh1Pjic1GZaEJ9lKikTbI4DCP9XBX
# DATA U6IVg07WNFIp/fBSiaYaML2tTUE6YJ4dADJJsrqeKl6jjOsAlzl1D5OKzIUaD0wlsA9BiHlZWPJuTwrFLKzEvClTCqGcKWasKY0M
# DATA +d7DZe/5pcXFxWIxGz4xe4A23hVbSDhXcsj7N0du4mJOkHdidg1bDmxaroYcpisEAnQIO3elDCpibmqy5Fzq2ZAMMzf3sP5gZZVk
# DATA S0pzvv0N7395t0CJocD2DgzURTHVAlLgrqRkl9OZXXPsVv5ISIDgk9EID8tTGpHWUloKqS20AWuntnTWcNOiwqI47BrKmta4K8Q+
# DATA OCtI14iqdEeUThPZHnhFX7rXeAHKP2wKREF64L/jO6ZsvBjtBeZk3DOz6tKuHQYcQkamuhwRzkqB1TKNeYQZLSUKDm/W8DJmGIbh
# DATA qZOWFi0HAo+LypRTkNZgOjrISaUqtkOdin6inMADakvLo4pyt6uXPaB8w4eTyxxMrvpQ4obCH2h/HUuYNxYK+ayZPj1rHQPDKg34
# DATA KTBEoqgcGAM2OetfrzitCMPzaFnAd9CZ1jy1BqjmXsfE49J3i/ki1YM8Pp/v2SUi0k0O6igmcbOw12eKjA9j7CzKPE2ZduLwThsz
# DATA nDTynzIsP++Gn49mxtOHf/KAMTV+OvyM8grQaSIMuH2Zo4ThHa60jOPC1MOFc+7McbR4yWPFpY4UeY8TOY8SV3eMyDwcXMEZY/bz
# DATA RYrfnyaPuZwnkfynkABKiIkkoY8cmP/C1U1rRy5xU7DSNMEdfN+6nWRViWOoypwiV55fLYRFSQ2vbLJGtSD5rOuKZCrW1g+pJcFV
# DATA N9+U1rRmKpfc5+CMsHwi/aEw/2iWeIHU9GjtwdbKztrGemt74/HWaj22Am2ldxKHH40I4kYzdTG3+nm65M6Xye1HkGaDYKEsoyXu
# DATA blC41qPzk7ZZkC96lP5KLQfXThkAXE4q/dujte1HKzur7/gWRNCtc/2CLyNx0wYjXa5odggRNv/suxdKxtRDHTUPkgVqkOdEdLVj
# DATA 64usG3WgLW2asbCO/Ixu9JKZGj1FEFpGKQhnKY/QSqfa+zY9TZl1Ul4mOoeB25eqJ+M4FqjsMqeuBkjcRkbk+lb9fpyOW5rn0OQi
# DATA 4eQZte361g/X1Cp8FQWKJBL7P5q9yoQMJS1ftJsnEAcnhiDaGw+fJqi8Hp1MksqcJ9k0ApFL86GF0/TSSYY0rNMzU1/ChO8KBCl7
# DATA ldTCiAsyZx4DNLeETA5EQEvCR1pNA/EwDpq6JzmRbXXGvQavJ2wpC1byN0G2mAuAcwXM+ZJKGq6IMcg1J2es61oPoHn0o2luD9xW
# DATA TOucRZErj+6tPXi88XibpmRnZetBfSeeLUeg0XedKHBRBsJ7vMvJtYWCAxURY4heNRCipzwBtBWJL+HZ71z5yJyAICxEAa5vcHK8
# DATA p9QZaLFGPhIxMBpjsEHtbypYEYkIPuqOAUchQUwhRBzDRYlRbKAxUmZr8DjCbNtKJMcWcN25tRL/SZQRliXwKrQRxrLy7IpGZczk
# DATA cwWEwQiZoGwVIatKQO3J/sh4CmZtD/JlDg41bO+mmD5x/sa1BZMLLeKHoFH8NWHoYMswJyor6QfA+0s3OgOcEmo0IUA5u0hTAn72
# DATA Dg66qJ5Z29SlH0PAJYB1Rm1sZyVaxx1CiHNAx+2B4a4IOUK7AFcYZBKODOmsb6198Zb3VFQ8QwORXsE09YEUSK3TBXMR3iMdocO4
# DATA iR6eNfWkLzrox8wWGq+m8jAu4Ez5PLJOQDk8OotPl+qFOmHSOz/wLO2YPxWQSukApms9zq9GgH412hF8Uk0ILDBy8pF8VU4f7FdP
# DATA ush6x8lRbwSItQOCO5IHrQ7jT3qWpdBuYY5qcM/QD4R2jpxYX77xIJDhHeIo2hDP25oMkVoMUshpJtCL4hJIo3MpOJ7K9sPGnopr
# DATA /VHJ38Mp6dMS2tfIT8u4Mhw7tkrVlldmtC+5RTlytkYETwcZTfEsLBazeF1QEGWGKam7CNmFL+FdR5QXgNyfBozPF22YHT+zmZlV
# DATA giiYLpvRoXSpQH8oOyq1ysyVbMck5fEnBsge5NOQN4q8fU3fxJcQ93QvpJgnHeEM111zj5KSiD+XWWH27jnORX9hoEmqJWPZ5rSC
# DATA vJSpjSu9RJQ/gcywBZyOUqZTp2sZkh7m/ubqH3q8Q7qXplRKs3DdW0J+mDn51Rqur8ahK6UN9EqoYi2GSeeIEppkA76807Z86SVq
# DATA OJt5xg0NxWARq40Sw+UEsWcMCdd7CVVrhpNnOrICptbVD/Jl8BCRmY/t3vOeE2zR9J1nqj9JLi8S3cuSalB8Mmg/aff67T0CWYnT
# DATA 9NFXcpxMV1NTuzB5IjUw5uBscWlvOOyb/unqSJJRHkUvV6mfjao44DUd/3UsVTdT38oqVvv/pJL9eQAkVZ2i251ThoRRIMvLEtME
# DATA wBo45y5uEcdDwe+Gg94+ZuXm5wmy6wgALb2HvqeKCIFohZfLzEvF9vO3T4eOZ/9WFw28+r6/YIpa2hjrp4GQbOQK7/2MlQmlOWgl
# DATA QWj8lC5Z5fjtsNd9RjNs5I4sdqyxQCUURqZ6deX+e8pHiHdVS4Gtwsm1zlpHmGvhDnEOTHjtrnFJcrP+UByn8+urNzbrZA2x1db5
# DATA 9Owa7cFqsWxtSosoYDlLMgHUB1s4cSSSpl0hBuFTfRIZAivFAsRmj+LN0uKiQpzYH/aH40Cxpp3YILmstqpWMFiFQrcItFFOmNT5
# DATA FH1Ryx/NV2o846agJbmSpCoVdGHu0oaqbyJOLKTpAw2enF0FbopG2wmEogC6Ym8inmN1IEBRgQmxOwKND2Yulcq+afLBXywGrA39
# DATA qjFMQ6iuplElcOSSD0+1s7CZA7QF22vrDyR8K2rulb7PJEVWd21gHCNYrjrtPhiJWPwE0yAiSuI8cVhLUomkVndy1J4YegWYei4R
# DATA Y0aBCkglcQiqMNQzTJ4Oy5IgdEZHaWtpy2Q4SBIVxrXsdE4RqjlVVwBnpVX5GIkqolUtgjirAQimuBdLeZVmwOoShbKpQ7kdXGiI
# DATA ALTddFWG+wT5+Zln2eYabVcZdG+SrQyEE1r3tCqAlo0jNplHarGeaKHV3EOoOBpGZ7sDWs2YnZfHxDtPVm8tLi3uDs7NrOPHQ3Eo
# DATA peRK1NkGd6tJTXkiyP/YGjtckKC45wRFpq9sCbP1sSsvFQDILbwjgo41Tk1AxM8zCA2+QaCAPGB2qUjuXO5Cd7K/gM8taAIhFR2Q
# DATA A3WxaKaIUVSjv4PrCnXLnkINf4zBxIJ31WQaYKhczotmt6pEOeVXQmSaEnilS+GcH9DIN2DHaOuUcpIxyPrIb5nIrAslJC1Kd35e
# DATA dLJk8ZvWYQZzI7WPpTeUybgC2btTONg7K9ut+/XN+vr9+vqO5GdSm5MDMjotQz3lpjeiBsthtONwlvoZsIrVWXUGGGIXbripo1Rx
# DATA uvRUVQ3tb523UcgRdtLuMzoWbeeADSm491CcOcUB7k32WJK7ZCRGyPRXf9XO4BGxBBEdQ6YyUq4kcAwQjLw9iIxBxH1YK40Vn4BW
# DATA N/EEeKCcphpGHiJzHmDUoZhmajFSoIFS4sEwnh1hWcP6ZL+W//npcMypb9qAzDbkGu27qSG5+dSAl4jtJYf/dr9FDXAjco1mFcmC
# DATA o34rD0Unj5IqUQXap4T46vDerOL0efUMqKJqxubyOtNBufDEeTG0fs7ZHwxQQzsWrPV/PMRtKonkhrzV7BhzCTpQJwUDvSgM6uXg
# DATA 4qasjgxSlri5mDQ0Vhm8uy121HKR+9Q8qFgN8vzqtCddjwiDzQn5k5l8VwMecqmeMc6b9KAW2x9+Ph/Pe1vhjOVQ+io8PmDIuF8g
# DATA 79w5KN5Mtxag/mIuw+NW/dGGOLujVmF1Y/3tta1HdQd8w17cVcd1nNa7vUfbbzhK0IOwHBTyDsdslR5SRtNaykp+lbZNTnOZCUHh
# DATA tki9jOK3NITLq5w787Cb0kYyruesymicZg3FdABQ43nJcoqZiVWc4fP8mVOWRjBWVmWNtYQWAI10zlOxkIvHbXWhmBpXyyUGSMlv
# DATA O2SvBVkCCdukcOM2GIR8IbcZHHXQe2QRs7+R662KvU7TsFKNPbJkcCUTuILAUhSCJmq55T4g9cWs3g/gqkLQDjHQMDefhrcaXMsm
# DATA C5llKKasb1e+mKEWaxydclyA4BTRJFCF8dTJgA7aXuwGHWZs9AIOJPIMXsFIqsxeck853wRaHRwbdbrPVTgSY6pia3Zo3MyQDBM2
# DATA NxsyF0bShck1Qwk01SuLCOgSOzmdTuXWb3DKqpf2SzHGqnzbhkZKA+PQEnFOadz2mnLlckWiL4kAZvr8+6J60a6HFU0mnrz0epfF
# DATA GHEAIYQdBXllPWMqLbS8brqGUrYoM+o4bS5LzKm1QnmznSTsOCoJgsEC8cCzL37DSIvfqM9BPMF9aRxIxDTobNpKnZzhn+zF1Hoe
# DATA Obn8MoqzTqzrmi2zbbHN1QruyLcqZPx3ZLoyi2ZD9HfshoKQ49jgiaYTa4vhO9Y4wDWKCIP4q6T3s270t9HdO3du3Z3FG72+/kND
# DATA FtJOqeDJ0QNFdL8wjn8cCAOvFYzQgHLz5m4l+3fxO5TRJEtfB7EklUceYpJy2KxZDpvmNDkOmvbmRRnTiK5lPrDVx9s7re3H97ZX
# DATA t9Y2MURoq/54u859A3UIFS0Yx+5AWfReLhyG7J5OCIwZz85xSZbMbj9e1FKxvOSnd/5Pa6bJoVqkaQznogvaVbJs7AwxoYE0zQNM
# DATA 5kBbqxMtFYaJ3g0YL8oYLjqQ6FA79vZ1ff4o+PXloqjznTJTAuRSxsZH5ODGNGRDmg1uQNOBoLRXghUGlRNJY0pPxBl5vb7KC/m/
# DATA Pl7bck/LaW3wnA9gajp5wDpsff/MWQvptWDOwkyBT0t+82fiqFVVbcaDVyCRln1iTEEPCeZwOT/PyKmWOqmQzDnHwvGcx+RgCYGj
# DATA O560mNe2mLEmfmQysYvSSyQbdK056QPvmQdcZnPuv+xvCQ0moKaRi0d5CLjOZHI8HtNA/JBKQ6IPYMP7SasD7/Fiub/x7rpY+Pfr
# DATA rXsPN1Z/UL8vRkvsdCCsY6ngPw+mY/wx59J5KLenvp+W3TOFYny60Gn15Obuvhd4NDOFH22D+mHeCIrpGeJm8gREacxczTRAxZLb
# DATA FdVMI8Ucb7CXyRmYVnoocySdbLlTaD/Nl2gqjz3vL8iGl726cyzib8KqdXkr1cz2sCyr1jeUlfBV2Isp42nSFbMovvRP38RDnxFO
# DATA JKNhki7EZ9PdYb8P9UXkUFCZ+09v8wlZtK7Olnj11sFLWievxpZobf9Xbvvyt975+cJZ7JrCJFL2tN0JWaYv1OgjFzhnTLOo5c9W
# DATA eXnb2yXsCpmWsm88j1fQKXJa4knTKXI2+9XsdrGXMdfkNlr4WfUy1O9+SIVvQLDsZfa9LAMcF64Ma1hO/tfTjIUzDXiKidGAk38J
# DATA 49nlzEgyUyDX4mRczsy7dxX2ocvm5Lu2LWXYlr7thIWpjM7MV0h0dTK2NYyOoK9j/1JQPOmpVPweDr+Q3iGulrLgVlfU8YeG23nI
# DATA duCfSBAMQulIySW2Rk4pw2entVgCm8TTkUtywpUwLkUIk2Luqs6MuYaeQyItQ4YNI5Mj6hgYsT0OlfZg/2g4nu7EeX9tq74KCBbo
# DATA Q1J/tLnzno6j7El4gBlsGZZVRkl1ElLC6IwQ+REgrmiAsmI9L9FmtJWA066KkVGko3xw84XCbG38yCiUSNIIb5exyuHAYbstNe3V
# DATA LnvqlpfW0Y1HK2ueqhLt1vkRXEmT3utP6JzUh9jpmiigwnjS8uDJs4hWDTmjMs4XLWrGFDHwqH8KIz9zbE4/uepWZM6cRF8QM/d3
# DATA gjpa9R+tbe9sx95SJNUNs5p01QuxP0vv0juwuu9Tuenxu6JjasZd5olRe7x/1HvS5ZMtl4Vut9FwsN99UyagN9Rpr0YnAwRO6Ooa
# DATA e5A1pj3gOIwuGFMocczeGJa9dvLl+tJUMqphM7pYG0Xn0tF4bCEbJMG5AmzPhI4IFHNZZC0XqQL3CTloC/IIf2I5g+nns7teIjiu
# DATA 1vB9YyT0y/tH4sUCvlfMwAC3UrmJR3jr0Pr7gKK+djSZjKoLGui9emuRQt1CD8M0y2VQGWuY4JAOybdQl8x2W4A0Z3b8rhGdWAXP
# DATA KkHzSRn8MkddCs4UYiqqT6pRw3IHUVUVHcV7PEJcIPH8Qby0/HplUfxvqXoGV88xRMbV1BPTgTfOHLAIErfK42E/zb3ELWl4eEiB
# DATA zWdxZ9zDdMRkpCxLHdBwJPWHZ/Fx+1kZTO/w0NLiMekgn5W5v/Gt+NytgGJO94+6++9jCRMxdtDVePXRfZQuBdUhT8V/D7qApHCD
# DATA 510PBozCAhpbhay8QGXeKFYE9xkUxrW/leHmmBJ1XBm+/9ZidalYrOwjMEOh6DwhbjFygihQSDTQ9DvI5DmwWV8QvA24lLiwtEzB
# DATA qONJa9Qd94bgSRcvLybx+Xna5goj3pCTJY5xU4E94GhHX20L9ZkMcveciGha/Hmm6HjdNN4O3LbxZRkswRAMKnW2pTYh+7P1xpl6
# DATA Q7TiXL0FTYLsOTBZ2t+Qu8AF6Ka5skWastZaSDquSorZl4s7K3odNAzsMvLMYgJ0sbpcWVqqfFeIKKPeoBvnYArK4Amj82Djfv3e
# DATA 4wfw8LEYvh6c2yb7o9pijKMo+UH8xmL1DWR4t2/fqor/jK8LJ50RUrGMiAvxGz1M6BNWDUWmVcdDJVOWIQy2ugD/6ms0MtUF1gNb
# DATA 3us0ZrIJNFK6JEkWZjl47XwaTyZhqiyFKXFYcNX734z7ncO9bP/iKoKpFHxKcUzYbhSAPy+B7hUtyAr6cv4SMD2pHoGmRi1TGZqq
# DATA 98+hQe1M1yjIw5mt2wwqonLbxM7dyCZCFrUh5RjtGZOXV3mnHycIKiST+lZWxocnsFo38U5BQt+BwqDVErPXahWNNyuCvlttfqUQ
# DATA qwh3oFlCXa41YqVPL2sYaAJpQff+mKB8JnzoYU2Gtr+cjLuKL5dPxn2+w6eBMgCT4w4GYpXau5U/JR5VBL0wfASeJMsctIrM6yTp
# DATA loHv6F9UEslGLuaB3ApDmA3NjJEpl4F8xdMQhVvbRBWYdIAxpEvTyd52IIpRokfkwNSEu9YQ2eOheyz72ju205BSUc+wTLaqUOfI
# DATA gGKCPYQ7CGKodj0WdxI06eOz+AeeTjTiFPyq2GAKQUpxUSbQa61zcjxKCkGAcSyXNBz41cAzx98mn+wOEkFerXay3+sxxDTL8v2s
# DATA FnZjS/GLRnd8mJRsYgbQFUxfJ8dcDJ6+Ai8neS41jVi1yGlBydZ2gS8maq7c9hTVXKhXHQueHnoJFD9tiPm8gN+VhY5eSnWaDHRq
# DATA ylzgss6gDgkAplp7mQl3eUZGfS54sztKhr6NxpuVI5dolcG2Mhpk4AW7bYGLl69Yc0gTwCTsgZ5zFPiXQZiZ7ZDc3e291F3PVqux
# DATA aFAJ6zbF8GVWqixjIEHjEeN5NUD/LKTDI7GunHAODLV4dnflpmhkTmaFvzex6LTZybsQs6vVG3DVEX3BdJFd9eyMaFpTrB3fA9FX
# DATA ztApzSqmrxNyr6TU9hDTZvlRBjfb4vkl1o7enn3gJM8u4fdCDac0UTQWm9kVGiJA2tnSIHfpN38Vs6XFL7erGtUobZ5kyaalXCJs
# DATA ZZOcxtwSoq5oWAvNRq0WNqnVgnXYanGLYI6T3uHgBIEVC/C13a9srz3YqW89KkX69zuPN81E83Sd/hSogFLEqVjmW+Ikdqp1Lb7/
# DATA C8nec5d2/iRxYfs0EbRah1q0KydoWIZPuqNx96D3LMP/04bqtdL0KlDDXIkxA80TR+EEM6K7aM/pUo1o0cU/Rxd/fvHzi08v/nDx
# DATA lfj3j9GLD198JC48Fz8/f/E/Lj6N4PqLj8RjF19ffHLxxcWXL37z4h/Fo3D/t9HFF3DnOb785cXnleji/xXPPBfFff7iI3j7+cUn
# DATA UP6LD63nIvg/VPz5xccXz8WTX734FVT+38Ujf7z4MlrZXCuLq1+LsqCm529Cu37x4p+gIHH9Y/H9N+LXc9ECp8HPscGi/IvPLv6E
# DATA L2MBFfeUTTrcldXV+vZ26+2VtYc8IP8myvpaNOpT8fcLKC1Xv7nSP+PLfxTPU6WRWdyLX+OIvLOzs7ld1uNSisTjX2MvfiGK/Iq/
# DATA /1pcp9c+FBX+Jjx6z2H0InOgnOF48SvZgT+Lnx+Kp2CK/kUMHD0Gjf1CNd8asxe/8sYMXdZbb4uxaj2C2J57YDBa++HKTh2H7v9L
# DATA mTzsoGj3H+CnnPavYATERaC859BfsrJg56AReMno5OLdxUXR9P9HFitHHH8/Fw0XPfYaLA2SuuHYUIdEv7743YtfibklGpyFLCNs
# DATA Hg4aDuafuFW/w/5+Kr4u3Y1+0LuX2jAdHxBoV9rS+Z348hm08xfiuc9LeBer/xII83P5+zkPIxJgNQL9dlJdYJ/D7rP28aiP3oBe
# DATA 45BCuWkWs/i/qAbRKkGqvwfisVuGlX0qRvMXWPGH4mEsS8wbv/olT9eXL34NlO4WgDT6Z+zJry8+E8X8EUeifTIZmq08T2fKkg2i
# DATA C5Xm0EJ+uPhXUTJM03PBJT73GEdgpfBkfoYUCCvxlxnLWnz9n9HFH8Sc/Bxp+0uciS/EU18J8vn84vd4h+r+DbAzUdYXOL2SygRX
# DATA +5UoUjQB7op7gig/qsCm8TfXn7+8z6QvZKDTb7aORfG5e/s2/hUf5+/y8u2lu/IaX399afnu30SL38YAnIDqTVT5f+j837hxY7U7
# DATA nlAodjdiJyWQwjmvrDZ+k26x+zTakpY46ehFYRIYtN07xvOs1AbL31QQ6fLkNTg/ye/DZA7jiMCa0+/tRXwZDhfykbEqTIuU6sqp
# DATA +ipY6AjOF3NUIEvHskA6S5csw1aLLialCE80rOQWR4FBkvQL83AwKCHIKYflHrR7fTi3MZOuxUIS+RR4pOB1P0d+KHnhZl0cBIDz
# DATA Cp77+Yv/ztwWWDXzSpbHQFjAjeNreFDsjCSyWTLc58hsRRUfQVHiqS9wa38eu8j0hsAtOl9oxNwT8EOEvkAiR0iNVoMuicNaezSB
# DATA 3gxPJnCRLI4K1fqO4faCOOJkF9gfdrKyyDkjFEDSrhDGlXRm1BTYGrV748LRMJkwnIe+VaLkQebUJbVY+QOS95V8k+0t4m3wTes9
# DATA oQghPKwaRRZZXSMKNhDz8TxnvWrH2IMT2z7iJYqdeURRk/g73h3sjncX46kqWjqwoOADRMJbtJQvhUgRoTAHwiOI0yw+CtkDzwuf
# DATA v/gHIAYQMD/GVwSV+HmmRwaSBPTKhwBYWly+Hc3jn6kN/nef9lg0YApWjQcRRDZe9K0sxU6U5D43RUshc/wShMvoUe+eSvW31W13
# DATA 0BMqSoYuO4Kp7/70BNxjwDkcXGhPEsaslSjGYPsAGqooAmgRoYs5xm/gxSmukmpi7xQU/kU10dZVCmZhPhA/u7P4XTTGDYbg5wDf
# DATA 0DejO0CTyht3b6ODDTIKVa3s1YYoZXv7oYw2SaIOZqxCTNNegpgE4Cs0Ydz8N8UyATWRmMjBz7rjocxqQMEl/DytWJWwai/uDLsJ
# DATA 4RuYyyaWjpBTewJrR/zSi8/uS85gYxOVx+OUQTICifETYItARY5s/ntYC0BbdKJ7nu26eRXlKz4A44CrPLBXFCwupMcMbSHWPRm0
# DATA a9t7rnKuXn6eZpgr+wwM5yCQ8OmcCUfdj2GXMkZUcANx5TkegZ57Z5McnPJbaQUnlCJZIukTCYD4AAZBS37g37RF/kwauF6NYJ4k
# DATA DEMS7Q0nR9HW9gou2Prq/e2VN8UGxSlyjsFFEO8eDzsn/R5i5hjsanSy1+/tA6KxRwTilmBjFj2E+A0zs0BJI/m6uCXpadSGVCdk
# DATA /k2SqixT8kvtcGw07pWaU0nmqvw3Txeh9w3YDsQ0fC1kn49Q2PlI6sZQYRcSel78Qvphgrk2OFB6taBlvUNeAs5YVTpdEGQKXioj
# DATA UVYFH4NJbk2GrUQ8OOgkBaxQJgerUXKwpSaknpSEURkMnxYkbVROJvvFCvwSrTgeFabwLpT3vohQ7/ZHGgU+4ocEPzir/xOc1r8i
# DATA 9ebzF/+IKokPX/zWzoIU2ANVEMnodLrAZVi+0mQvva1eTozj6eyCKUtiiDhBHQsxlJEoPCTj4dwIThf/i4YORabfY6MSR/ZCjqJk
# DATA L0PIUqoeMcAfChr+ErUif4y9pgd8gkNewMYLnh8wjBnQdSGGHFn7R2LHqYy6x2Q/6j2BhJ3wkwWUfkfnozLdP7AUw3pCeShlrQtw
# DATA 24I9mSlP8cX/j8quT3Fz/dQS9EAAtOVZUyR0x1S8/ic83KhRRTnRkGdFByVC+siSz6jVftRwwGxi4wOCACkG6GdizeMgEWdw+tye
# DATA DI97+1yXO3CqHMsWwuaP/NWKrrlhp1mzZCAWYllJStTcSAaycRYrm/TSQ0m9bo+cfrpRaPbD6JMkn5fJkGTiU0IVhKRIfEAX6wT0
# DATA nSNY4zWMviPXeYQhPug9q8WVST8px4HZRLjkYVI56ADnL5iVxE/3YjQsCZbebR+7WbPgGhsuvY4ZTxz0T5IjJwwQ6ktOB/sF+Yzo
# DATA w2BYMKK5h4nyyadJxyB3WpcQqdg3uoDcDSXG1LliHq1g85LCcXdyNOyUGAfBQeAzU5TTA1Z0mcxEbpwI4Yp/KLx7643bgdvAz6L/
# DATA Ei0OF19/PYvH3l/fNttcFbxAbOV/UMYO4+gH3HRtfU0xjghtBNJWgmzhrjhTOZhjpiqpQkgr7GqoIcUkhpr5KrEO2OkHh4W40Rkk
# DATA zd1BfBO7aXhnyPnq9jEjNSTBUG6r4h3lo9cdH/cmFHpfOIM7rf3+8KRz0G+DSX/UI6t3jIABNG/khaAe4oQ/9O7h/pBe47fU1KW8
# DATA KlNAUDsp4YTbiO4xJzkKNA7EQCMRhdkbo1glDxk1geSnnjaSbT9BdxQxosDi+MeYf6j8HVRIBRNOTMsvcfHPQBzKcEtUJLaLF/9A
# DATA AvyXaOjF/ed3bAD5ig90ggbLSn32nCyZ8EjsIMOZcH+yrwzPk1uk+Bck6U8vPhOVgcXqQ22A+wVueMZisOpndneZECKL7VJpEKJb
# DATA +cmwNygcxGfvn4P9/Al46ZMrSskafpndo4Kwiph7l3kNOJsbUhtSUCmSbCeHIBhSwtlUDFYw2/kRazECQI3EoOPYgIas3NwtN29+
# DATA X1+pmOCRzbPlEiQOxdKmiy9pKltaNJqnHwnOgP7NMQdIUGvjm/j3ZoyxEEj1siNmmlic7X6i0UHtPVcX7j0uvy48aY8X+r09nQp4
# DATA QVxesOTCtIcMWVHmCVJclKq+KWfqJgaAxDfFazdjPw7EDiMz8g652g6jb6LkhNTR+bUnjo9YdLOGLOUmcDGibiy2mLe55amJkwwn
# DATA JvOsYQbJSLd4WiNwmhvLVD9iIWDpOkVfgIR1HpX2/nG33CDibTYU4ilABXGB03mNQ7SC66DLw5/gnPgRMrs/WcyO20RiATXWjy/X
# DATA Gm18IlOjPcNiUjwQrc+f4BH182hl9VFdqXsTNHqLzWzU3RcHRDGJpDN51t3fxqQ2Pz0Zgn9jBDqTDvo67k9IN5Mcdft9eZ/0J0IQ
# DATA bI9oF8OO6BjJ3V2goV3xiY3IyRt08YZ57TW49tpr3EKDPig5FTeY/8bFBUkLN2MZRGgnSI0bjwe9iZA17huREFtd25C283DbPCPv
# DATA DlYOhCxT44iv8hBExC572EUcLs217Q7ebcNuEXwWeZPVGA7JEe3ZgUACISQlR0Px3ONH7eT92qKQ7nYHavRrNwSjozG9Gd/YBSUR
# DATA b1R3b9++xADh4sk1PHJgjEER60oMWrsPfWrsQEnirY3BalvI4Z32uDZfFv+LFm+Vlu5UFxerwKesrm8JwhL75s+6nfvdfvt0u7tf
# DATA u3UXntoEpXwCh4HaROyxWP4aWTabNLrdzr3TGjY+UQPrjEUgNOZSUTG5AmIklgRFsoxQpWfKGQroAOMvAN+E1HuTIxWrOZaSrOGr
# DATA 2jBCOUyttPjJekPLl5V2dQxkoUxvVphIwlCBKmoMvmKnzVwXIz8K5Kayxvk3pUzLwZM1mVnZf9Li/CdjHBT3LVBajcKhJY47qhpw
# DATA w43Z1Xa1K9K63K5Y+q52BTVebTuSG9pk+sB67sqjU8tpWqrqpldjuqrPVqdBQkbVxgm0XZHCoCiZT6HtiilChwt2wlNJ0DR7wqKm
# DATA Wf6lu0HkXbUS88K4qU1bfKWdMOQozGCSBrQ1uThXCFbRPyumkAyvO1sSfTX6Qbc7QkulxC+K5FaMJ27I6T3Y758A2nkEnhl7w0mc
# DATA RH1AI+ADSVLxs6Q34klfBpHysqwag2mtZgr25E6ZxvCKFgqKvOStZ2Fdms/Y6TJpI+BhskAow8omEnSNJMyTfhLI587yC/gpEWCb
# DATA 0ROUXay70OYQxlNQZiHzwtcv/oGOjy/+Jzlm4AETjfNwwBQ7s5MCiNzQRZUNqzHN4pvmLWhJM4cb+RTv7rB7NWzdnqe1pRi5lPc1
# DATA WN9/QoAlmMCVVWQkkomXn/TguGLwA51yUCKQdKP+8LDiuOzHF/9qOLaIEa2KA5Th14iQfDr3aJfarnvOut3YdIlhh0V0sVlbXytp
# DATA hwrxfza3Q8QudKRmpFJLd7pc+j/RRfHk4Gnr8KQ97nyDXoDZ/n9Ly3fuLtv+f0uLt5YWr/3/viX/v50u2Lbb414fAB8SMLRA3lDG
# DATA IXr89rtCisVsurwdlUj/3htQ0lmwRIwpwfRplgvgwf5g0p/B3y85Opn01AsULzObByD/BuwiqeBChx2K8JriN0duf2HvOLH5O45y
# DATA t+9ke110B09qZ/Pzw0QmCRD768PV1spDdJlfNRS+U/3stsij0djHwEfsE7JqvvgQTts6AuJzaXPDcAzx72/honhFTOubUYCfHgih
# DATA 6yngVF18DD4yGE/wixe/iaf68IkxaxnbocwHIiEIj3popjQGeRNtNxa6lo30y9ZreLPytC0YtBzsO7cX8wBq0psTUFYPoEXF9IQC
# DATA gUqWFj2YfaPxO/RU/dnIRqvThb3f6/ddIEldS5Y5zTak0SlTK5ikHSdVO+3TR7Z+GkyxaH39CHXoQA5fqgAhQSbawv0SljyxzQQt
# DATA eWBUI/O3WT72OJ+176/L2Dfu7g2Hk5ZkpwUxbCVWke1PxPFILDIh0Qz7QpKpscrFU/2WYaxlCSABnQx6k1qqgsZ7EfFhtSpLUx7V
# DATA eyW094Xlh5GTArn+XO4Vx+3x+6hZp5cI9YXAMmLWPO4gWp4Y7jI6eP1kuCcWuOg0YPONhk/FS/1hksDw9Xvvd6WiUpzFJuP2IOnB
# DATA tocHS1fzKEbx5dWOzAlg6kppKjKcKFyEzu4tmiFGTeoQoT1KVWgqxCLIU9HpUVbWyVEd/ShqMr0HjWCR0lrtDlL1hnaJpuYQQOV4
# DATA VEQhNyLOmSv2wvZev2toGTeHyaS2cJKMF/Z6g4XxcVQ+iLxmWNWkqegQEap8AgcgQ01naCvRI95YUDGlUBdkD0d9qRLznqImx7SW
# DATA Kpjn3JonaiWkjUChSdYq/Xl4K6Mg3yoT5xRWgEJ5tyM3yFJEQcuiaRyG0BXDJ87h/OvpUW//qEYyUwV/lKRUZiYOE68TsiBmnyJp
# DATA iLdSLE3clN8AhNHe0wkn+OCpeAhrKMTih21mEBe8HZwLtLd6dmiu0Vgjn5NIOU3fHw9vVNCVL4HtgBKRnCSQV5yG3LJQZNTL7cwo
# DATA MVBeiLf9e0ikYsenrzka+RP2kRI87U0pPRvheH+mWOCLr3gMpS1EDS9fKIsxsh4RROk+JC7ZMyELYw2JempKtzjC0eHa0lH6Y+wW
# DATA iZbqIjhuuoHFNBbK8cPvSKeXtMfHLeC/4EHBpIpEZ++BxdAmyJDVYjFGqGkLbH1B7FJm/SuCx8jyZSo5kC1A5wYqDCkEV6KVCOQ4
# DATA wcEkSuoYUFfRjxdUFf2oxw74BsvouJC3+8N+nwGWymXcjbFtxNvLZcF+iOZqiAupGZ24hzsMpBUZCeo5ra3s75+M2/tou1gCbRkt
# DATA HJ2NXHKqZjGYOkOuNOMFmAjjjWnrx5NtDI0mNlac+47FeD096g4YbJ6Dx9q9vqG5DDfGbr1pUs3gEjlXcRrJ62WLbuHshfxzsXg/
# DATA h/DXj23avvj0zYj8k9Cn+Y/SApsqwiA/4Bvy4tdQBJhJwSkaPSAtMFq1MgpFe7zMLYmxw3ANAEKdsul84xhtOZHIgu8yLcVwhhAH
# DATA 7Jpq0VYdYK7v17dygX9xMdSlpMI/G0vVpsKikteqS01QuwLKftwkPaJ532SZslRmmRQsxsUsNh2z+TTRVzu9Pb/4HTq4AxX5lvEv
# DATA lJa/6LnxxQti2h0BHXwIKv3h/vveuQwc4RHCZMAnSPFro7W6VV/ZiT6gH1v3392S39c33t54+HDjXUtSIfR+ITaOT0YAhSPxSQ7G
# DATA cHpxHFsRK98BP1lb3zGxT7KxUHw8FJkGQL/RWnuw7iptf9A93RsK8WhNtrRQzIZkmalVYYQWY1TY8D39WArTZIwZKMDEaVNcLMA/
# DATA Jb4CwCqt+o8yNNOeLKgByV7ewuANZgZYTKyEGBRwxH8YzvpmOv/7GtEQXvwDRtwQrwxro2Lb7GEuJ8PwMZs9IwPsJmxyMGtVRgfT
# DATA doHBvP+EarVfperQAh2UEkX8l2ZjoEQ15fYhuCJ+QyaATP3/0uKdu7dvufr/1xev4/+/lc+rr6iDN2QgH51OjoaDW3M3btx4yKnb
# DATA IRMQUYl0UqvAOuFU75TGHTMcIBwc5DUYD08Oj1AiVFJzbsPAUTsBg4D6edzeJ0sBAL+gHgO2HLoJel9AZtmCmOBk8o5gjf2rgBcQ
# DATA IqT6Dq5WE6o23fgAPMOyNmBlJ+O+qKsyptbJOrmxJbgNG8ecagDxHqMW7fCA2MTBO4x5PkfZydGgzvb6Frr6C0nOyJEwt/pwDU5M
# DATA OOd9mGBSuUgJI55b3VjfEYJYfQuwtna2Nh7i47YYAsrU8bAfz23Xt364tlq3z2AMUocUo9SIc4/X13ZaWxsbO1q2CTmLzW0+3oIU
# DATA HpCINKXM8pMlUfPOyoP6NoZIoRaDs7t0hk8HqMjBSClKMskwtJT1IubUnqf8Ajhz9AZiKhm0tncg7+wLch6IF4pzj1Z+1Hq48aB1
# DATA 770drNIIm1dqW0ohNR4eirFOODvOWM60ICjAUEQ0+1LUfaLDY8Sq2ITwyeQo2gMTm1hHYhxG9ExS4uweUi6VYnSCx+T204jJUEaC
# DATA wxqj8xtRXA2Umq0eZHzEC6yMoiO3nWDDyqOKHi6wfBRiNs/4AqtNjHSCrJ1hFw5Rn8xiLhsh9Q/6oTSFjVHeYVcGQvNEi1JwTHRS
# DATA H86hRbNOOPJwxOx2fM3NY6QbP7vPg6369rYtdjsdphwpcl5RpSD75eTcHAxBLYYRoPBPIXD+lsVYI6ytBiz5APL5+nDyNpCDE01m
# DATA FHAW4yihfw5l1sC/qE7tdlYA41u0CE7USEmApI4g6QzlkhhQ8mKdPOkNURcnK2hw6U2FXgAvCWYhllQX09AADxKEmkhtCAAHkleT
# DATA IFgwH2pfKFh4T4V8mSikAprTChiQnxWwJoigta7KRhX93jeMXjQb8kFwfTpuPysslnAqym5f9Mg0i16RFeIs1JYaj6j9Wk2USi/i
# DATA MsY5BKc0CFHYfba4WN59tnSw++z1A/HluwdNTpmGzxbFGXR5sTlnd4InBtpdCFy9GTXO4raeRywJYPSJidCD4jf+PW8WG+Xl21W3
# DATA Ds5CuEJZ5kVBc6HMfZjTkN8J+bRSKS53I/+uqsNwfF5gO8bjc56mNpzqNbhepi9Qh+cZC9U+YagzhelhJb2piultDK90JFtx3aFi
# DATA Zz0p7cWo3+VoKz1goyOESWfvT34k5gGGXZ4SdKuG2KzX56qelRuyDYBveCaL501WdE1Ul7iZY1FHIJcfbNJcpLUoXf89wGolpi44
# DATA t34bT+vyMo1bA8et2gymadRDgO4oBV7uyclxQRXawAKbmWUL5lCYyiOKfqpRdM5QjahFi9Wgy4c7V5wJrI8mRbC8KJ+5Ti8Z9dun
# DATA URsj6tqQmyG6sRgx2MCNiut/kE2yhlegl8pWiKoGKevNwyNQuZGswVhB3iYk65vRkryxKoYe+E6/OyjQuIYyeCDpbk8wo4b1LCeu
# DATA Y/LHAzZW4aZ16o73ib8tLS4G3iECoMbN4zMLZi1ukxJjWzSWjL5M6Tcks6yGWahTaLffHiWQ4gRnS7xkUWXBqOdAkENyRBWRPPQU
# DATA iDDYEty+il4PICL8GBqyJanLqFdeMrd7f0s5F+x8vy9IwZKHDCdLqSwWxEKMXyJ89IeHzPTZ04H3XMiZCqmKAhk5JVfBlBd+Tsi8
# DATA 0ZVrA3S8VwheojhdSo5kbLOlX2MZ0Ew3o8LvDzph9eq7WxvrD9+TOlVL2Vr/0erDTGWrh1CgRDHgk36WzKrLWNXzEJQLjYdTghV9
# DATA 5k6VnrwKwRXJsEt12UowSn6/+g4FjwcAB+QzVgLdNFQEMSL7fUhhfNBx/aAMLqVVqwcdjuv36bKF1F2gAxCfrSDOY6KDQPlwRNJO
# DATA IW6AjEB59SbjA9zB49feK792XH6ts/PaO9XXHlVf2/77mFz7KofHtMejGNFErwQ6h0DKLPhFVZGXRKwiauOTyUH5DYhGhZ4ntZjd
# DATA PKQMwm2Snkd+txiNiSmta6xPm2hyUeXK5mZ9/b5LiqkOVmq4QaNKLa26DvAp4x8zBDXZhiSuuFJOQx4t5dlBN4t5SxYncAiTBMQ9
# DATA ODJlU5jBxCjvnES38liZXBapQ4yDk8oJmQF+uyPFCwRuWXyW+VX20JjiLI2QVJoYvUN3N23xuSLObp3DQaPyeH3lh2IYVu49rMep
# DATA LFi2xZ+aaaavrfvmKpB0r3+vI6Z9PkfDsYQVwaAne5aPBQ9gCCT0GwTMDHou4DfoOKFUtltr21v1BwVZiMTaSI1iyTGK+gRwMthv
# DATA 00HDLJ+hPizFlm2Uo9Yn3e77UqDx3i/b7ztdBPVUTZYDp42C/XSARlMNONk9pmBgfFFhOMh+myVBe8S/YEyeoNNbYQ95dmOZDizq
# DATA iUYVHhsLqa3Dj4AATA+B6zeXw+Bh6aw+ozXdQYdPMjDIkG22MI7L8AFGDYgGUXOeQemjH9Tfw1sxeZ7rcd7rHvYGg5SC7tUfrK3n
# DATA LgrQC6hNsOUjoIcuHZRveJM8LYRc8D19V15z6JUHKm5s1e+vrO7U70dGG5q4B4snGlwuYDsVWX0hjj+CRyUa08pa83xXAkL551jL
# DATA oEWn1wblMZHH71kVAOr4ZOZerkVnskbK3FlSnJHzssqfgVR7LOZQFkKDp8pL8tAPWmWoCnMnypuVw/5wrxDPS6VGo3r3NuiL8CH1
# DATA VLDmREgo3tu3ljV0GFUJ4idXnqFNQBAXW5WA73iszjCz4jt05DHEeNzWA/zOGG9wIyGzBhbRMF5vFotXflCGsdB7kCGN97pZQxLc
# DATA kEIJky+1Pb3MFpW266TuVxnbEONzTHqDk+5cINDFSGGdzv9zsk/zdERoqUibFWDOcC4S3O7Hu8l84a1q9xkYx3aTm8W3CgwJ02oa
# DATA 6DHN+aJ4sAYPV+aL37GzVoOxpvKoWA3rfDRnJe7zAdDJU0HqHyBf+YClvA90YOQHgLH01vvd0w9gywQlGcQsf5C0+5MPOglCB0Bn
# DATA GktNrHktZZTlEqOHl5uGxxum6N69sRvHxeCrouGgEMESitHf1qLb1dQAJYen0jvumvIESW/BUDGIIjIEbUbhjNqP6E/4DW4xdw/w
# DATA BWIDuAE5TT9HzMiauFqSSC90ojfWIu038Ef51FNdJWMTasoYFN7GpQq/8FbvuFhon0yOxBL/GaoSBaE0qrUmEdeeIIDu+AMxkb39
# DATA ItDY7jZg0ozj3SWjbHNTdWuIuQ5RWOOG4Flv7e5ZxCmub9dXt+o7H2yubG+/u7F1/wNM9/IBb5utt8S++YF44H59fWdt5eEHK5tr
# DATA dG3l8c47G1trf78CaZGKbqFcmepMsfHj3fHuoHkzjmfrwHShorGb7G43598StU4TZT74TjEupQoHWc3Y3eue/p3RSRMCKu33XmzT
# DATA QFb5BYDlEa83+a8o42al3JyvLizA0CUL3682b1bpW/Pm970x/H52658t7e02Govlt5rzjai8IP79fvm/SWuR956E9No/ao/b+xBg
# DATA jcA86pdYT/gkKEjNixAfMYlBbhNMSr+Ni+nWckQ+jtaNV2rR0vLrWSKrEuju83Ex4pydCUV9t5MJIblXop2jrlLYWqo70lSC5whh
# DATA taNbRQVg+FgetLXU8uQnjsLyK2XunZBuGN4AyBHZWLgkv5/z4bYPiL2TlnJEabGfSkFb4LfICB4dn0zA+zh6iK8gBn0J2jkQ7GiC
# DATA DQbvCXISED/bEwKejybtQ8P0PhomPT4q62hPEnm26o/WV1Yh5dRWfXNje21nY+s9ygs8mRy3BwsK9aasmuvaz1Kx0QSdLzi/gTZV
# DATA c/IZxbfqD+sr23UV7SnNeuy0UtCKp1gmYhI7XeVQSCUne+BSu4A1Lpzpis8XpGfQAs3FW8qto4WuG7Uz10v/3HCCJ5yypHYWr+zD
# DATA PgRqEXDggIAUwEd9Muhw9TdRoi1B5nZRbnmVDYRVEMjL+3AtDsToxo8FFZZXDjkvtp4C8xwRn9ObhuMne+8UlJOHkTIDhLBxNxkN
# DATA B0nXO4HydZKJlu/cZU8SOGKquYbtTzwOVnH9xKUmEEfeRjOBgk2iMrZhlVsXUC8vQzFiKWAfsRhG9WgfolJLU3LBqVU8wVs/+4o4
# DATA ZP5ktyN4uvwH+GT70InWHNt1dsbtA7C19BIsD1Nreg+NxI4uU1NbT16m45zXAfoCXuhW2BdfY4YknyTxppoyE6ZAFB4Va1DElot/
# DATA i2+J4TFLntKJH9a3toXUoJRvYzx3T04E6y4ct0eAqMrlSdBzyOSlUZIGpwV4Ceh06fbrt9+4dff262TJgKtiJ8IiL9MWHjtq0s2o
# DATA sFgqinVQuB2VcXVQuTps1nKnqWZabMLHrqBPN2rCxymAwqzx4wBhXM6AnXvHWsWIKy1RdXMNw/YOJCJkqmL531i9FiJ/mGjyL16z
# DATA Lh5wLIOHlT0pZqJUUEojP3/8eO0+v4riBX7NubL+6+P69k56uxJxaWS6obRkxPyx2HXkL05yq6CAq1O839gBIuAENmfgbovftolM
# DATA 9DlL95RfIf54fXvl7Xprc2XnndhqUT67pnzYs2r6Xn16zBQl6cEyoFnpGmqPXTQs/Xw6IJZBJKqoEqqpXEumUZH63lhsOko/ChZF
# DATA s5yZHly9USS+vrK52aKjFIrVIYwv8HSuRdQThs8y9UlKUWP1zQihAD2ErXL9sa61BkeIA0D4PLt7+1xqGljD4HdJKgIQJpfyABkA
# DATA ssxG6GnQu95aziSiR2vb22vrD+QA8K4MWgrAfD1u71cG3adcnIL/LUXsdVuS7teV5KgtJA+Uxjq9QxD9igHfsXS6LwnxnZSuVar+
# DATA 3EHxlgUBTRXMhVv08hjwDBlSX2IiCLKLsUIGb0jAQXAPxFBtPXPgvIKoY+zILjgJYwIW4ifD/slxFxyBG5aLoPKObODrpIrCb5C8
# DATA iUrsHQSVKwVjCeCTzJwpjxNckDISgiai65fngA0sJm/pSoHiu3HLxsqNvBoXhVSy3Cw2DU2PWoZi9k5HcPCK93oDE+KRAOGY2RQ1
# DATA 4GPVr5Ldq1sQJyDuA6s6nwt5L5heBrBVNGRDmqHoTYveuarWo43H6ztQ8dsP11Z3AsnQuHjHcIezJ/VestYQpdtbi0QENiqQQ4J6
# DATA d9NLWuWnSEugnvIirCD26auSXAo+7egiKGal10E4AnayrKI5d9a8Tzx1nDBcFhLFqInln+c+4CsA7nY7Ld5IcWPonByPkoK0RxdT
# DATA US04YLswBfMVlATiiA+EDbmKowLxF9QbSLdOiW7hYuE6gBQ+4G3SA8WEiXGrAmA4+CUq30PTu9E1iq4I9QsdQSgiFl8yRwduoY7D
# DATA axSAd0DVw0GZPRN2B3wNYWltON78WBch0tWRFwsRB2yUOPjcnVovdaTGFvChMkqEH2GIINmvKwyNuFweDJ+KL9yamUsa00illiAP
# DATA BQiQIiRY0MlPTllgNCQXQwMEALiAedYHjnWq8p4KXoib2puS7iCms92JJoAdQ9tqty22bBxupQNKFTFV4oH0jTMjDYElakrZ9KUE
# DATA TImtSXUFGJWOy9DSown2mimYyWs84mIf6JpyY5a4xg27tRx9r2YLQLXo9uJ37yrM8iNtU2DdKOEY744RYgf1QeCeHzeLf0Fyk0zZ
# DATA 4MtIykcTNVJVFZPdavXEim21RBP6B2RbNiOWxcVKOtmpR/QRR79hnnNUdShyYV2+I7xxjjDLdPc9o7D2ky6321NNWMOSVR6/68Qn
# DATA 6JB10pd2/DajQbvmttq1uHM+ecfbvSdDuxh6FoQA8NKmCCc2/EfKbk5PCdYqWxOGn7AIb31jp7W2Lg7iD8EbTFct1URUciPm3wGY
# DATA Du8JPSzg0MUEI9WU4AZgnoenx4sp3Dlwpg9lnJIHTBxYohzPByAzRuwKPJ2kfSCS0yL1t27IlhiSOAOU2NdvjDgYKEURF6vD3vJt
# DATA SD8Cj+dz3QqrO9xBTV1thRiqwv7h1LhhLuHB56H4pifAaVj2LDAdW26IapEavoiartGXxV/qGsjTiZyt9DFxhFFs0fK7hoQ45FgA
# DATA RTiOTK6TB3wALC7f3EDRDSGuY0hXeIZ4lkSZdhwQhjmKMTvp4gFMBjzSAc+IP4rK+l0zkGARFI+vLy+mxKnAOxz3hjXWZPwk+2LU
# DATA BIXu1Le2Hm/uWJxJNRl7Jkoh2HEhQVVVOwAp3EwsYBKe6IqZ1IC7q84daA87BNVM7ACMTw+QDDdNBUxZxsURB6fQnJ8b25UfXs1M
# DATA dP+oPfC5J+qMkQAQ2YNMCKAwbu8TJk6Qw8ibqDM1GGdaMFeWXLd5HxwE7j3efs/z/zwNBVKR97DfzQogXh4J8a33s665AqnfxdBk
# DATA hEq5j3/SXDrTO2K4OpNPJ/kom4u+Rc6GNB3EmRUtqU1u1p1Nh6qq4GJ5vpAoS8aRQ8jsh+N2p5tjb0/n8MhwgpxKdA2VEOb4U0eF
# DATA RDF82ur0EsQts6CWvI5ACKFsJ7ILqJBI67g9EMV1yOaFxDq1H5srD+qtR2sPttDFBLuztmXxhNQ1AD9TVgDd+kbpn73Jc++c0xeP
# DATA oQ4MxXCnxOf4e28tY+8NvqxZJm7c6me6V9fMIofDIGT90zt2iQ3LLsDZtb6XsWvNNP/5dwzlyObKX7RRQEAdhdnreaiarMeY3KoW
# DATA trW+To+KGYtojImrd7PXZCBi28mvkUqxKaoUwmLMRCpknVoZYd4ADNAAMDShOQ4tKTushRTvKRBDrdqiAtUNRl961H4GSjCgAXjA
# DATA Vc/hS/dA+YNKudT6GKQOdhUt9pVYOoVMWd0x1w8Xep1YMlpxCUQHtZ9Y2iXL0SNEbIVLYlVZhDdFMBPHxa2dloogYnmp5oc6zYXd
# DATA PdXOklNUDzw4jst88ik3z27dPd/lB0NRXTOQcMoStzrsBJrIYCgAqLWFBZhkS1a4pIBw5SfCmVjzpTcxZ1MuVqccMP1tLM/ZkYz+
# DATA HogB6EeY6aWJoNZlcA901FIypq2Qk0qLboGt/XGXo59QIpnOLCk6D5FQdMCfsV4gtw27IeZbED512+0ClhJmAQ11DGoyqpP4XQwI
# DATA JKkRhrho5NqtmcOndy4F921MoSFqFMPHvisWXdXoa/lVjoFuSzMkh1yJxPtSku+VnyNeSnwLbR5KDHsZnkyOUYEIV5U2ngBbG6sP
# DATA 13Tf/PSrtONKVSXi2oBPaNzMmE30h+CCaS7TysU1aSoX1PdmeCd0ZKN5SvoSlglOwaEABqjTG9SMN+/Xf7j++OFDvANygVx/lG9K
# DATA /QyJEK8vLS6GZfCMZb268WjzYX0Hd357aeejBw0tI+UJnSl9xjiqy0k4vQOTCYbJiQPkCSZg+hDJcHnxXYoglxKscL1vbNZ5vQcF
# DATA DuZMBqhHM4AHlGONWdaWE0+fmalWD2P/BA5aKSAjqBu8u+gmrsF8AC3SbnI/SV1vrx8feN3TubM4ZRdiD00bkxrWphh7ewmjo9uH
# DATA FWhCU6+kO0UjYxKC8wSVblCjT3CAz9MRYlBEpwIN0NPvtkULAc5sbzx8mkByYtZaAPQMUMCk2z+thLllmjok9cCffjOXlSVdcLPI
# DATA I2CJEcNlTH01043EWkUMW8/eKTm0yKDNl8umZhBqMbtO7DJaEe3dyc/jdDIec+QhvKPNgjOGiBbTig3qkufnOedl3H4iOo9uDlX1
# DATA EruWs3ONapJ2u+EH/YOswjUTD7kgbIaMRYNybpr99uW5B5JNuaFyZGB+6FEb2ZkxkWOrVegNBt1QUC5exzhRhjsgV2npaO3acBkH
# DATA FAHLSz4IuQWY44LkwIDeDMgtQdHdRdjW7XRwtkVtBcSUgrEh4cK4v36vmKkVCwrsMg8ZVCxErbWNFC2TPX6Zu5s1zBbVBRrln254
# DATA Lp+hzwCWVYrmW+EAV13VzC3m+h/i+dLa0JSWXvo6+GdvutNCV/6ScRLXsRToaFJKPZpfXuuconaZxl7DhuxpulxLQ/FS+sxLWtqz
# DATA GpjauGnogpfqgHJsolkHdx452y7DzlcVuE+s19+tbzkVvRptDLoKUxcFjZ8MRUfbfeDHycnBQW+/h45dENcnYxQhRAu0DjAqbXGA
# DATA O+olCGrjhaKbQF0mx2N0BYVHKWEWqvl5GBO7BdPVABcoA+WyWC3jFS69mRoC/vLIXtkIXznPDCnlZijdlecrHZhCinTp+qq17a4/
# DATA K7OecJ8upYhPlUS+HfV7mqrbU8mHHWBKqWr4qTr7b0c1b2rl/1JU8Llk3KtUyE9xXoKAc+uhmdTwmQR8Vcp3Q+9+GY27q7dO29Ff
# DATA 2u8sFzZ5hs66NzgYhjTzHFaaBReuI5EIASh3GcnRjHpuuG+aEELa9SkkV7wSxTm2grXn00n4ihXnrbCN3lBrEpUdVnOq41DTpFXs
# DATA PGTdDjFfVqtja+xdCd3AgPRrxkiH92+KUnOzRhsgAhsbOxyPY3FR/QQLYn+3cc/aJ00cAgxibq2tv73RelsscC4PKLuYGk8SKKC+
# DATA vrP1nlkCErbjwOVME+3pMEk6h8PcTOd/e33aORgM4tM9N3NFXPybTtxDuX0+fvErzMv1Ify0PBhSzkUyJWAtA2Yil+KZlNtCAID2
# DATA lWVYuqMrV4U3MaKwBlGFeUJ+pmqskZZZXY3fQ3vtd9NU1RpkQJsSkX5SnkbP9I6GCWgQL1ALJIyEpNyh6fVw4WCeI0XrwY0fysQ0
# DATA eprO1NfzKie2OZMFnqsQD/EK3wsv4PPdwQ0VApDejlBWaWNj8joUfU8fhYL1Fmdy9ZELEw5IW/WV++/FszRlpmPZJY5nloM9U4Ga
# DATA HM0qX6np2buko5MJ0hCoHdmUF2UDQoG6M+1kdOnqX43ukVYZ6qMUu4iLf9w+heMWZlxqR4Mu4MaPKEuMzrNUmZuqnVX0zANaC9OV
# DATA VNHIpyQZKGEXi0tng98Qd/5nzYytHGuQVa4KuTohz9ynF1+++HVEO6lsNaWDycd39Qlmry0kq5KxdRlWTAnwGObGpnHw22LLqfTs
# DATA LldYQuFpn4mgGZuj9Wht+9HKzuo78cvMMidWgkn+14vf+dlSP8NMqZBO75eUQjCeMqlTj2t5TJ7TRD3H7Jot5IWLTtX5UL2BbCe+
# DATA 0092KqLi1OLd7DlO/gcjjY7rsDk9nU62f0HYMmAnGoGQODNHUbDV5yni8iUMO5naqG/UCP4qoqTx0YMwZCCIMEINeyfaO6UY09Gw
# DATA N5hUok0xCBBIHG2iomVh0J3AITtQKisbIDp1WMLzjagj2h+OIK+ZUnR2eu3DwTCZ9PZBhTkZ0v6yL9OiX8pkn2KPb5kQ9vnVoMZy
# DATA mGr6ujQv8siffJu5ZsLh0JtSrvD6FJ72VSpjk0nL5q6Snj1aRsU1TQoG4G+/t71Tf9TaXFn9AWRMkZ5N4iC4+XgnzuppMG+qsQZW
# DATA cefZtJfBoEME4BjpX7+TVROO/7SMrcY2JRO28qk3qLC6lHqPB84NeHMSoV/OPySXBAXHKal4P+4lYhAObfAfT6WU+rTKATPoPdtG
# DATA /MWCmeOysnNEKREPH/WerQ1KVgLMCr6EvIpelekBEBigNcFXE1M5A9pAsPbwinNdXMRuMKBo8FLU7nR4vScnI9EqjARRLxYD7wB6
# DATA C59OC3c8m2SgbAUfJdpewJh7bgsNCecPLYTTihbNvAPEDo9FmaIYVnV65lVrERIiwah/KmPJxBIoIYaY89besHNq42rgQ+rEGbBH
# DATA dAedlsQVLMBTaQ8RmGIhXiUIzTIAYsiMmBJQMaCkDBRgQSyWEGIR0RbivFU/7A4OJ1LiBmMW9Nv1N8XX9dtJqPdP0TBNIgaWYQ35
# DATA EU5eGv2ZgfHZRGXCAWjxjHAb8iDPh0zRCCsAoml73G0xWgC2hnvL+AgmKDFBJIh/7iEgMZ58sIZiumUX9z2kvNuLt0DAkuat+O2N
# DATA rXtr9+/X1+PzHCpeebqQ2UjBR/NBfYe8bfEOqZkhXyzJEXG2PVw3bBkwzWjc2BcuHCKbo35KR5CA4FOIF0DJTaH9C6l+tlmtUVps
# DATA KJqssE6Zzatt6WE3taESnTGlPfRmU8I7LWTjghN+IpwOl7+5CLL0McXqEf2cvi1efhiJ4Diad/bWUCj5S9ZuuSNTFOylaD8QeZyz
# DATA ZZsb2y/btD5yZEVhBhNqQQJHn3M3mpkkxuURtrQK87R42864PUgOuuNyHTY3ihVk9Ru/LSij0ksEc+xNtGpuMfoenFoK+hlUWdog
# DATA uVdGzIzzaSAg0uzhvoOwn05bipnuGIYICyVLRDgcnwnjhb4CLhCId4Jx8YxLttV90kP1wvm3vWRDhIktfUnixMW30N6neMq/Tqpc
# DATA vnP3r4goYcYCGA46NOyboE3NqTn+HxrUkG1pkhhtxQrJS7pdzfxkv3ypvSGVyEksvCbv/wzkbatxvyXCNmnas81cBR2ny9TW4eC2
# DATA dTgA093bG4/X77uHg29ULWo16LvkwaMUQLCcTN9S0vfcFvtUlhpJ9+kSuiR3Ho2x6AxbQh4EeDjrjGneB54QfoDUKtIxh6bJ95qH
# DATA pxQioPGKgupDEjauh7EAnZdD1k73Pv4sTA9bZkzB7Y3VH9RNKjfLszxG0ePGVD5NpAKKXHRKUg1DmOv4UDVYrAS6vms6JrCiCv+0
# DATA DoaYLAgTrPbAH56TawIdtVogxbRascx6PE7QkUOsP/xeWRkfngCM4SbeUZm2wELaEjLQfqtVNN6E/GStNr9S0C6O6Ly5iRpwBhrG
# DATA X+J8NhxNFpTLprTcBAszd9r9oyEgG9cI5BjFQ+006SAbIEy6DDoVQ1GWSJj4rAwtaWZ2Q8ZBZj5EyvPim2n3++29bj/jPprZsqsA
# DATA b9D0AlBtmnGf0XsznmBcSm4EB7Pys/gHnpb6JwhVxc20e9JjG+uiiy65jW6+9WdwFt86oXw35FZCa1vBVkOuEKAVnVRBVFSxQ2F1
# DATA HNBcmnkD3yLzBn4VA8bfcHb4O84Ef8dRl+jo4XqJgkycSQDed6vi4Cf8ziPNv3hUsyvxqNOCdLMhXN2qc1XAK0IXi9iauqxiBR1W
# DATA 5bBlF2ausYwSNf4EXsSfvY6emxAqPeml3aKKc39z/bn+XH+uP9ef68/15/pz/bn+XH+uP9ef68/15/pz/bn+XH+uP9ef68/15/pz
# DATA /bn+XH+uP9ef68/15/pz/bn+XH+uP9ef64/7+d8gd6czAKAPAA==
# END_REMNACUST_HELPERS_V1
REMNACUST_INSTALLER_PAYLOAD_V1
if [[ $EUID == 0 ]]; then
    bash "$directory/installer.sh" "$@"
else
    sudo bash "$directory/installer.sh" "$@"
fi
