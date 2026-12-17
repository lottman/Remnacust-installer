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
HELPER_BUNDLE_SHA256='d51d5d7557605fbc65fea08677d5a0f38be9df2d9d7c283cc6c4dcc5a0802f43'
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
# DATA H4sIAAAAAAAC/+y9a3MjyXUgqs/1K2oohQGMQDTeINmixhw2e4ZWN9km2TMac2hsoapAlhpAwSiAbKrNCNvavfdGeOP6F+x9xP0D
# DATA tte61not+S90/6M9r3xVFUjOyBrHrtW2hgAqK/PkyZPnnSdfHO4fHJ0efO93+a8J//rdLv2Ff+7fVrPdavfVb/J7f9Drfs9vfu87
# DATA +LfKlsEChvzev89/nx299veePz84OfY/Ozg6ONl74b96/emLw33/BVOG90W8yJJ05nfq/rb/R8FsFSxu/Xaz3fO8/XR+u0gur5Z+
# DATA db9Gv/kn8XQW3ATXsf+jq+Vynu08eXKZLK9Wo0aYTp8s1NMfewfX8eI2ncV+kvnzeDFNlss48pepH0KnfjCL/CjJlotktFrGPrQd
# DATA Bctkig+TOPPSsb+8ghcnSRjPstiP0nA1jWfLug/N/fAqmF0ms0s/WWLvs3TpB5NJehNHDc/z5d+rRRxMR5PY886uYp/QMB7Hi9T/
# DATA LJ7Fi2Div1qNoHv/hQwBHQX+eBHHdYJwEo+XevhxuvCydLy8CRYxgZ4ur+KF/yaZRZkPsN6kizdZ3c/mcZiMkxCAufWjOEsuZzxl
# DATA 6GS1iL0wTQETME/A9g0gDeYYw2DT6WqWLG/9ZMY/BDAidDqLl9ivn8ULQI+vxm/whAS0DGHzp2m29EsAnC+CcInwMIQ+PlVweQDX
# DATA MngDzW+CW/82XS1o9lE6RYizK9UTITsmyKiThu9/egtQz5aLIFvWPXyxHKU8XjJbxrOI8XAJtBXA9zg/nlcYD3CIVIGUSSgOYDLp
# DATA 5SKYbm5CR1MEHHGKJABEFyTQCrszy4R4wU6SZeavAIcZIO7LqxgwH+NCBW+wV3xFI66Oj/DVRQyEskACg6EEyDqSmTdfwNQAA8cP
# DATA TNpefAPr8ipY4sy9K9w/iFEL49Zu4E1QgM+vCn4Wl0yS0MPUT8bYJdBTdlWr6yFgDmGcXOPLq0WIXUZAVAsgrpl/GS9p59CL3g0s
# DATA CHy1XsU21qrr4eF1QKQPsIUMHXYyAzq98QhOWSDYCAin7u7NLL3R/UYp9plhz4BfXJNn8XU8wX2R8Ss4xH00BaMs43DJFETMKfN4
# DATA M90A2S5jYEl+tVXzgwwWfUl7mVlYOnOmw1BW2zWYCSy3hxASz1EM4eYqCa/8S0BiRuBP4ksAh1hZRgxTeFndWjoP+nxCGzJKxrfO
# DATA eDDVPdjLsHEiZLAjmN4YEAhojIDcZhGSG9Ir0WpFU0bCaPGSKUz8OkYmmAFJRbixoP0yXswCZqB6q+CoshZ1XGX4fusperhJgDbn
# DATA wBsjHAn4KUA0BbK/DpJJAOyS9g1zj8hamdRLZmG6mKfAvnADvAxmt3aDAq3i/67iYAGbH7YBoMWLoYPVIriEryNGzSLOVpMlTtzi
# DATA jND558DKYUL1HEc0exsgj3A9XRaZ1XkBuVtA0q0/hlnxOuEcR+lq2dDiYI0cYFmFOH5DS8JrmcCAgmOazCReEuCEa+4gCGFbZLgp
# DATA sI1i20iaMKyPEwLIJnGQseTKPHtrLlOrq8Y3kFma0zjCB9aLZQ4RDyEyWwE1IyYJTbGZlg0GU0NmyMETwLSUguU5RJb7Z6sE8EzP
# DATA eOmQbJBN58QWQIKEm0SKmVjsaOwCovC7WM1mgtuFwoxH24JfASbBnQMsZ9gGSBYoWZZhxdKzuG51WBcvkGaAI16vBGmeu6vLZi+u
# DATA qSCBgffuAx53+cxPJxFMXUQ06BOwJigLoP3964mURSNnV7xLuDkIpiBzZArAlU7n2M7Pkiks1cK/TINJRhgBqkgymClABm8DwzCQ
# DATA kKqkES1zUDC9esHqlXy/CjKPCRY3MLL59S8Ks1R7B16jEXEVVyD8UVQZbU7IG5hQmKAkgJcyFv3AG5MlsTHkQshcoQeLv6rdx1gP
# DATA WZMap6j7YacHJy9P/b2jZ/7+8dGzw7PD46NTz2s2/GfAaWfcMTTbOLO4/AYLe1piNbuOmt+DGxB70zryBrDjDMR9HAD8WuxsThIQ
# DATA /5PgRsRbMJ/T/sypkJ5SIXGXwmJn8TRBdKxC3FjTIHsjoMeg2BJrtyFHZqxHJC5OW1DwHfEaEHP0FOS+fxDAUNKE1d8ogi1Nq535
# DATA GyDyNqDVhrwQZxuE+g1cNVABQAxtEIsdoSSKEtjhK5g/Kgnp4jKYJT8PFMLPUn+DBSJ0wZAxkpQxMF6AoEN1LQrmpMrjlznIDrUQ
# DATA +I6H8g4YenZFPIIYEIsOJeCNaK4LdgHjLEGEmSNfmHnxW9CK6T1mIJYcIuAAFbJjAwHc2uAbApMHsm2SIIPHVxB4/rQxClg4bdDA
# DATA divSADZCkOILaIG/bAgi4kTABdE20yPKQludU9+eKDLyWBAMTHYeXIJwLuI4IgIhhYvNDhBRLBZEOHk25m7S1SRipRW1ngjYfLgE
# DATA kgUolPaSwNdJorQFWJgxrgTpJkJqSOWwP7GFWR/YBHU/fhvGsMjx2zhcLcWGw13tIUMDDQrJR9QnFr+gcl8HrBTjer2SeSIRgEoy
# DATA WQFb1JzCczhFlSabGhlssw3QlZWE16qPiBrm/awfouBE3QFUFzB4SCunpUK76hpYCsrKDOyGyUTWATB0HecJHfcn7nSknbk1AeII
# DATA 8QwHl449JHvsVRkO6UKr8mwWoPIVi11F5p0yJgNSHaHPRbq6vAL+rzEqIpnXG2SAD6bbLBvHIrFZiRVDmuEHvLAk06Ncx9w9/TAO
# DATA QIYDrueT4BZYxd4cJ7VIcJlekJZ8lILZCSxDqQ/x2yUSB82XrAZZuIDHmyE/IXxDR9NkBt+AxK4Tks7eOA6W2nxC1V6PDLs7sMY2
# DATA pDaj8bWK7y1hgViwC46CpagXNG2Qrws0TG9J7iiO41eFWIUu7EnIC4nYe6LiRMoCU2w1IxbJOKU+qF/DjpUgYUivwFBCOZSAqOVl
# DATA 8ZUjxLDtwzHafdY6gBzNyCoIYNiMeCZNElW2gKQLrPOcmLGRL4EHu3VVZ7OaMQ4Lg+YkMxfqaRrHy4zHDxfwdMEKTqvhn7Iatw+a
# DATA kEjzDUuz22Dj22FDLPDRrgbOBo+nDm8nJwZvR3uT0jZIliiGjkc/i4lrY/dmV83S2aaoZarTwGK2p8sAGVbkHyp0mZctFPI+ZCac
# DATA 0DOwCZMwCSZepnqIUIlgrSzALZlegoxD9VkaZP4ojWAfpUW7RQ+UKS2dcYDYx+0erlCBE5NtikiYgPW9AlMJddZYDMCMbDfYF2T9
# DATA BNMU2lkWGE6a+KmwFdWFWp/T2wzX90UyWgTIyDZYGgonNkqD7E0tMkSWelqWUiskIVD60kksFF8Naog6eTtSKJjBogA/kLUB7ha+
# DATA CS6Zsb8MfgYo2Acmlc60a4/1SOFFRgWAAai5ZzWnvT2qsfIOVD5jvYrZqTIDNMDibwNEFsbFLQ9kBvo0i7DAL5INLRcDBxqEbity
# DATA KCsIEWVAkPwwJg/iAah5z9vIQbEhRINbLYVB3wJcQqiwMbApambAcACZoXrJq74B8z+eIGOfRcA8MlpjRg2ooiDlFA6UdSjGGq4A
# DATA N/aqCZLBbQ2lME+QGbZLFWCTZXXWRHD4ZBIvmA7ZvgM91bgIuR3sIbNlea8BA1ia97BP3NxCn/spsIZsnrInhBmMw0gSt0ciKUHR
# DATA ZOLljctZHCunI6nuyxgxDJt1MhHSGTOUZqbEnGsEFpm11mDk0Epttw5PlMmdsAkccr4kTwn5RtMJNEvRptOaguPZWIJaFjOZqx2n
# DATA uq1kXn6zEkp5IpPN+Woxx56XacoKtzxAm9a4cdAZqjxyinKV68RSMgGrQBGITDa5XZBxT3rmZXdTMrQwq+dInm8D3BR1v2wdPS3w
# DATA LfVBG2X+OJmQHpWlIcrxiDerrCY/FHenoJ39i3F+a7HXOgLhJWjjMMPtLJiyX8SbJLM3yLNXI40apQto3X+tF1+cHnVPCdER+uyX
# DATA yRR1jyhYBspLIoYpmbBMCmOwUMFSWt7E8YyR7NkwWB57wG7moJe3RxlWicYdCtJqvvKkLjIPva6LWG0CP1gtUwBYpseWV3FkZziP
# DATA h7sPEneb5jmedmJmwVTPqt3wPw0y4EivtPGBxuIeWH/s1fUvKVYQlahLRIzqsVLZ0I+AMqbg8X2lfKGIZgpJwAyuUzZPlObG9LRE
# DATA 8vMsPwQ2n8ZL5VdR48dv0b5JUEsNQFNABwb5o1ezSTJNsA/XT6x4StG6ExMUzBPQ1Xk9lP8LbSJjK5JZKt/Jf2qBQ7KPPb3SE/uy
# DATA ZuRnJIGCgg4+ZMtkCTYBa96m8/z8QEzP0hswgS/Z+b3wZE3QzxskHAjQjmLcF9fBhKVyZlA6unWtP1jer8CkRJUYbZs6oUW0fjZe
# DATA HaAyE0MAExbDL6xIa7vVdhiBuJugRhTISqjQHUF4g34mCROhHwFIhsI4ChpR0HODi48m0xSWpUgwzH0xRHkVXIufcsrGmqu7gvUw
# DATA WWWwDBO2KwAu4uPKH0rRF+R0wA+TCfNbbGf8n8iMxTFk0akK06AH8JZw4Sn6z/IGA25HbdKRawW51SJhnUzkAmPYE/OPGJZeN6IM
# DATA kjZXK+0Ud4DMLZonU/WnqwyFHK6MjQnYELRAo/gqmIzrsrvpJ/Y1JOimZW8gglKnbUxzo6kDIq6SEbkwAO20YZQhz14wDp151KOe
# DATA RhyZiQPlZOKPTsgnz+t1lcxZ8MCbDYx9K6yJSwN6Z3IPk0W4mqLejxq9E95GCkENXXyesUOhxFxg3uit9P1TUhDFSepGsZ+ip4VE
# DATA SKvpIWFRVAEQjoG3LFjcAnidBnIQjITh+685aMTG9wlv1eeImj2QT5v7BPA1qo/Q5wvaiEeps2woOoE4RiiXQbONtJhHDWk8jtkD
# DATA AMNdzdJJeoniAyzIgEIMBj+W2we2uz9eTUB6T4hiYLKXsi+kPRo+oHS1WkrofHn46thiGMsF2P3QZwTGK4d72k3/GaBgOoLXW9vb
# DATA fdxNnvJ/k4tVEYci0hjdQYyi0EECDIlSXM1BB4d5YxE3cDlknaOsAaIBpyrRQFgush6A6EcJSI78IA7GfDWa77pFODRjv4rWHqOd
# DATA 2SgoqYswIVIRRlwiFIl4UTaj2gp6aH5rsgBkp14WToJkSjOhAP1SBBWJL9+kKQCCHWe7bVKRDcgaOPwcz5CrksEIrBxVbVuhJV2k
# DATA ztucuGmyYBqD3VoRZMrMNDYLS+aVYxPWrtvwzX79QiWT7LPDzEgdWdlctomalEjkSuYoMCxQdPw04WgaIg62SbKalrPmWTYHsz5d
# DATA ZRPKdfEsNxX8IjEepOkYvfCSEnOvM+up9yaO57ha6L3Gzcq/M2PRSp+rJqHCM7v10EuiFJJrHXGJxE7HYNJCKd3CeAYmUMFkFN0D
# DATA gOAvGIGFGnL0DdCjfGpPCYxL2jhgqJn4wRofF7RKlafa9XPrZeQUCByEEjKQomapfEbxY5BqLwmqDp7aAtgPBf5h983nKTK7hXED
# DATA SpIBh5dQtR3HqP/2bDJ7qTQ50YElj6qE3mzvfUEpFd0i7/bSVnUiWqHzknhXlMvLplfFGGJPKwRqUbtltCpBq1gCL2PJzzCCa8fz
# DATA ghopqezPQ7EeAqJuLddhKSkSmgVJXiIeG6ADdv9gaPEac08izCjwvNG3GoMywEyYssxU4D1gS2KmfG4ruPEGSgUWK488QQJ9JtkK
# DATA 5gEaOQqpuFgba7bGBkwsrLGeiXNSWikxf2BrC23RWv60YrROYnzoC4Q2PsfoYTSg+TTL4kwFZQMT1bJevgEZzN5uDJTzxq7buywn
# DATA ujUP8ABRhDJgtkRMdcUPCFJbGIhxJflWZEvWYVkug0U0wQg6asvo3b7C7YAOc3IExlHe8OAI/CzN2U823pSVaRSym+CWvYeWVwXU
# DATA fDBJEiQulq9Wh5IyRVlYWQzAMlcWFh+xUyqq+YeWsLsKsnuCIYAZ4jms83J4wlsbFnmKuBA/kCN68qPYnmMid7aD1Aj+2hFY0nK0
# DATA QXsJyEQhrZm0cvKQszNPy3ZX52HqYBwrPElULIrnmNU3W6rAtesk4gQf0K5nHLohRcdJUHIUE+LKbg8A2Ij87SpiqZwurB5MMdqB
# DATA UkD7zeto2KFJimHi63SymkoeSLZMMesInznhQSW+rXDvzNsILi+RbDGOmihIDYpo8svMyVxSYlog95R7k1UpEoycRQIAOIpOWui/
# DATA IqmK3iiGzY4oEd+UibCLccomB4aDZmRalS0fRczh/9WMjMcxDFacgmc2HnIYW+KbaKSR76ojoJy+LQmPQL0QIfgclqZUArqujBJX
# DATA rpZbzGo8I7cy4LGI+N5a8WUF2KawDYFuNjHDjbhZqb8qN1heBWFamsVGHAKLEUG4r8fKObhJlINxAjKD9CoKrl3dZqSrsjRfelXj
# DATA MbaeltBlrS5JPsEs0RlzXrnzLXnLekXgR6sFe7VUz9yZFwJfSqccuSf6JG+pSqcjLsMZnyyI/83mGHg3C7SkZ6yb1X3i4ayDgfQE
# DATA IY/7ARMNb+NgwY5Tq0nmWT4gpd7NWd4QIYPxTpiw1D527rBjgcAHoY8hFYwciLGn5K4IW5X2ZmFGYoeUd+oZpfY+bynLZHsROPmA
# DATA oRDtZq3Lr16+3h4j1n/0etdVHJJ0Z5C705Qj7eKlgW2UpTNJ5ODgshoL7Rg7cpBknvE0aaWUKAazbE0qnSjm66gZld1CGmGA+p8o
# DATA /qxTCY1anNG15uzlkfwIa2FcOkOo7CzFMsCUVqVybskYzJTLhl2waRgGGelLbPZheBpjAmi842+kJXnKW2ulaUflILPM05tB22qe
# DATA PB0pVa0/Yo1lzcYdia1DW5LXQdDM8Q3yeoNGAeivXqLlT1uFKYNxXmMFj7Fl/L1ugmT5goqtwr7/4FYlqJgfeWBaYW+8WrCPjVea
# DATA XbRagxEV3LdsyAfpKWdNWmihZAoO1hIEFLqbl7C9rECP9bVk4klOHG9PnYEpZFxlzwrvZ+JRiGLjDbmteZzfyswps1EtSU6Wt9iS
# DATA h2zSogGSzLwQGKXlTQWZD/qXFuzWzLKAerxRibbjhANr3poNcOIo9DcmExcU2oxSRcpfrQutI4TKFWifjLFtOTcTHVi5Yukmopsh
# DATA hXIcNnPsMtQ84rW7YEX+s3kcLzaX6Sb+5UQonfqmsElnAZIZW9ccHIspxYLxVBIbLouXub6yBSZXM2ccE0OX5ZDYrU44pl0gDg6x
# DATA UK1tHskpAtTFie8DkVhuOQss1MjRbW+7BhKJSeAUtU+hfNMgyTtBaOBdehuOdEA3cuMLBSamE3HQQY1WDsq2DQLEkpiUNZetpqzM
# DATA UxNlUOhMH2+JZ75ozrAUZJKi7RPDnrGTRjDbxJZ5qjHIuWAK0rDupUis8Bws2EgFczIjpVQEVQd+SXBOuDdzBoJ8tGiAwybH7D9M
# DATA mENlHN5DjTKZyb7iZEE1LWYl+cnWvShdjZbj1YTz840vHhYmnVwzlsfBNafYk0YQEHN8nssh0tqDFiuUrWQlGaF5Ufc3HEQ5mcTe
# DATA 8nZO+lrKGWRAXDqVBogznAS8+RXsvmvkqyjqSs7wxfnBfZ4EbYyAzryZpJNcUw+M4JWCkpcofovObZJORMxz9pAD4HSYRU6+IGCY
# DATA ZaNVulK05yBXi2X1QeY4br9lQJk3npHlKIyjFWq0jCr0sOoBGNzVjLomGY6/wHiSqkeeedICkMbI7cfOpliS96xTPDQXz9s45NwV
# DATA NkMPiTfRZ5UiY28wKz9uCpNKo6yOlBHGEbrL65gDcJUuJEPbfxPfMnKZ1SWmb8VaCcGSPEOmOufMFE8/ZCU+BJWP5gCI3McrOVpD
# DATA h8qy9fpX7ICH3hYvW2GqXpwXJhJ8Axt9haxgNSMOKqqpc3KDGZanOCSeaEs5dQ+WC4MPzATYFcPz4vQUCvWNYjKm3SgJ0s0IUz3w
# DATA oBas3uHYCSzNCkzSdlwqZi/WFg7GgS47L2Ush/HYBLNxa7JjLG08DFdoLWWeDuux6AvUUNYulNyJse1bxC4NXXrOWmJyh+QTW3JN
# DATA q2iSYTSPlys85Kr0So+tVkraqJY6Cl0IM1IJ4RtosT+XRNs1Gh/P2/UGK6SSg24U23anJ6fR1u0wPPC6WqqjZcYHrL0p5DfxEjyx
# DATA y0IN13qWckjU0u3g7SUdVOVgCSpxt/bOylGkHJJi7dnBOKWu6YQr20XpEdVJhyw3To5f1iR1x4besnjWTbyYoRZ4uS7UDrO7U4Y1
# DATA aoaUhK2iKkTOqzm6ZDlLQOIitF/NltFYWFgT0ScGharqQkheATmalpOHOkURoc2XwFMavijwUUxOiZureFYI0CCTiidjnVKggnwR
# DATA 8rGYk4JITpnjcZaWpgYCWK6TdILo4MmtJpyyhsx6mYaY3TcWMWyyyoJwkWaZ3RElK9yzD5gjrF1lpfWS08uOBZZuHD6FQy9rH4U6
# DATA UuepY/qANzqrLNEFP5cvuz5Z1sunjondSaMr6w/YM/FCVAFBG7lBgAFNIMeIIlYzDC5QIBqdgJIKINYT4GrQ8PdMXOMsZoflhvWb
# DATA CRXgoadFbKefIHVLnnDBfagjLqNblZPCJwj4SBvl2s1iPuCyiJWwM4GphlcOhJwck9iNRGlUCgFHkVQAgVRH4AKcPcFHuTBXiu1t
# DATA UJX56IidpG07lZy8BE8JUg7ZsJ+tcL4H87rIkA5KYffYq6yys+3sUR3NZPcbPpG9R+q7icx4ipGn6nwu981BnxIsqIoAl6iIcNK+
# DATA V0iVwAQyFjxq2uUzWJMawq6ksiQRnEQgB9T54AWwzWkqiSPlg6gYb7CU4zjI3shFg0FuRppHDv/qGhoR1Cm/lslXlUhMeiNgwHto
# DATA tIHlhNY4Wxw3aoK5DOdGzSTJkZPEWwM+cghhhnWJr4qHg2wkN9rjZp5RGE6VJiCPa2kWhBmNspeWuIR09kKlfqmSFymeG1Lc1iZu
# DATA PmQiSWCY0wFwloCn15Ay40VVNiLIQHRFx3wp2YwWTvVdu5dJuOk69IgDC88kKYcsR5WIgDEjjCPRoZBEKQ3ar6RSeMvC/Znf6hHz
# DATA bPXzYz9FfRId/Sf6GCWZJotrLajMQRXLBczhK532ARYaoQeoXbv2M63wm3y7hfIBFuKVnsQrVUST0cwhLtQtAjakkyVDHNZwi+sM
# DATA L6AHbVM5EhZW7DKZaaPVUCZ0Yk6O8rMyE4ZsNg3/CM+PLt4Qv/QsbNzQEbTM8vJppwoDEOgSJgx+VIMFkMWUs2jspCDxhwur/BFU
# DATA /yWY8gcOfqcLC+Pa1lZA8gBxDRPkJow0DGAgEeUyxhZgkuB0OENPzAhy10+BhvApj1w3Tdk8FH2OcJHxeGObgjAoPJ05qWIGcsoO
# DATA sEEPlp5B8K2b3YA8NnOm51fVqdDcUgFPrPFO4oo05DHAowSrqYhdAsPStnNqJGoMlM9n2ojU4ySY0j71oVhQbFLKv/ZYOJVOWLLa
# DATA mT/lUrHyGRYkadGRABoZcqQNcYh7OpWRlBKcsewptPVVxEVnjRrXthKJbhpbRHlsYqIomZxwijjbKIFs87J0G0usrs3cCti0Uyoi
# DATA 6IzFiRhWK/KRUR/TGSnUKAr1nzR8nu7QtzokfaCsCAEfxXDyeW2FzZLbZSLBkKE7cytUbZ/6tKpVufFqStkqgRrtLMq+zlawxa4l
# DATA YWUd/MafQMCyapqWuF3W6fI0W49UapLpOp1Mp2TZR2/qlEIBCCD8iwOgQLZubQPeDPI6GXpCTBitC4mevELQwVFuRSvfKyQgWXsn
# DATA ze+mulKCJNVaQqrmYKiV7KP0JF0aAzncUqnMRm1/6rG1juRpRxpksmLxgygAaLcaZE4kM/YbmCwIOjelzziY+kC5NZPjxjQ+irUM
# DATA VF9NQcXUNrRfUaGEeQBjsk46sDGuR/NkNK6Wdp0mYhFSXph7Hmgp4Md2eSW7hIfa6XaMn1jI0qozUjy6E7MfBN1PATybXznsqoUO
# DATA is+tlChStTGjj8uAkZFcqtItRW9deLpUG8c1LVdyXmHzyY9DXgA2VGueVho5SCueW3J6gWExKdX7nDNAYLOPk5mLQvcgijmvivQa
# DATA 8BH3uskxks496RwLF9G2xo0zllghtzXoACZExQksnYQ8v1imjA+19pt+RFrKeCnrQCcIhDxfghWaEs6dIzOPQqFnodCaUWFC6g2a
# DATA RxJn1ky8h2ciFZ0S1gbGyQLzP5JprA0HI9CEw0DXa+lFnflkDbNmbC4vD65JlQ9XEvIzvWrsdmzsepIvAeDMtYnLQKH7zfAFfFbY
# DATA Xa6zRTvezH5EfOnthc5ZqROBGhNZUBoRKg1CD0DTxLkU9zHLWRsa6ot8ZnrsSFIZlvZCW+tft45o+X8GuhJZkKmuW4GVg5xyhSry
# DATA bzRAJxcX9RfP226Qd25Ox2wwr1FUTQnsfc5nr5wUf5U7aIctgpBLOOTORIFg5LQPBSRaBngazU4Ssc7o7c1C4JYBJyTr+h3FlDvy
# DATA tJM6LPGBQIWeACaVHf9AINqzwBJ4sIgQsXZNGcq4DzSOrOPFqExQFNMpg2On2SJ/5r3oJtqWyQ3Ons4dFozlnDBbfFwAxtr1wsTl
# DATA VFnJIri1u9Bhpmu+8BE5RnLhGCQTm+gRIqYMDgo7nsvfULIrasV7StpJA1Gcn6U3QMtYMBSITKWWwCtUIknzmzXngtxohyNPFXfK
# DATA LFW2aCNqo6EuR0XrWj9gX7CsCBceoTGzFYcISNdykOruA3QJSxEVDBmoIzp8djAhjI1u3dM4lr5oqlztzfwN9LGheWSiMhus2dtx
# DATA Gh0J4lH4MCGXXbLLQrG6ZSKruFEmZGPFnG8KxqBqQ/ldrGgU+5jGi0umGbvmFHG1dRuVs6I5g1flQc384uwkpZtDN4RoEBT2XJH1
# DATA WgtsMw7O+cDUVN0As2VwcxournLpOQbC4e/bCh5iiyM66ceOEwo8grUArDliQ2A1iTzylBn1CkOVSbqi1HvWsEBVnqwQLjlNlz8r
# DATA sDZ8Zk9BE+samFCB8fLPKYl9mas2KofTtHiPx2NMcMopyWJPI8cpMZQyFQ2T43A6Hpk7MI5Cnk5lr1ObnYIFYvp59vhmt2I94EV6
# DATA G0wkfpVa6Wl81sjA4j14cN3oFXrGWAMBdzemdDG1ugm0FO7Z5ON6vPqUvUnfKRiDBx9X6AbBoNalMtU9Sy2XxoZRRyZCUWdpBCyF
# DATA s1jqJlOQqh4HE96IiJmF9lzZpclwHJOGRGcnWq2G/4rGzlTRsxl7CNPFhkqCySmIuJu0t5Xy4MsOwriC2SqN5lQvUY9hJDp0xcLG
# DATA k522ykxlPJP8rxIGBEzYhzbUuvybnJpw2pnSLDbCJXaEfM352QNhE0dWdYiJ7VzWHddN+tAE41hYsFLUGlgXFJ2s1Ktf60o+YPk2
# DATA CtRZa03KNahuM1Rt9XFlr5hUPM6TBTn++AyvBKvyKKl76HUR9U9Finmqa0GicBCVocqpRmrXlx06LRmb97Jnu01pQqa4SF2WMZ1s
# DATA mLJjJs1BOUk9WaJMncqmA1ZUfAeRxi65jJroVFLHHUBBAEdmHvAhRAOzpXQF5LnQx+Kx6t5iEmF9J81tNrmCi2NYWwzfJcE1FIgK
# DATA hcelFig/CldSNjhnhNPu5q1tipBwtYR71BAeXaa9jizQTaVOKWKONLMOqhOtRBT5ljbcKTJ7mN0qF4gHTWPxPXEoPFmyb03OUGGg
# DATA PhVDhQucUiYQlXggK5ZCmVVd+Gymei5ovlQr3bzD413Hs4APH1KZ8pV47LmFXfmwhkwm9TdolTckdTvnGOFEA9YodHlGqQ/Omd5r
# DATA ZluYlyIM+6g19VvMNsqpq1jYA2Cm824T1rdnBUD5RNba9FBbRVClC9y0XXLne7pCNtWGxtxFdXI3evAIjs4TDzxTslcPkjseoAUz
# DATA Rfzd4r7sSPCWOsSJjk8r/VQdhlozV5gDehRTk5hskkUxSHfJRkaMdSrZHqHUEEGRVeabTne45MDGcJLZvhZdQava0SPUbV7kPYIX
# DATA FcP6FNKPhE5oS0xsE0nbPya1Hqvu/SRPLKp8nva/SHREl4uRyqIoEpSpnyMtXypzWEnDXsF1LQU3WedSnhUGjA/JlZ0j9Nw3We5o
# DATA 49ROvUjw6CIIGE6iZk1FBS496cCcMRP/CuquTA6TJL6OTVIE7TksQL3IVgEnRrGaDJOcxU6JThSqEze1DQNQvMzM16zT6rYpTJYa
# DATA ZnGulG0FLcTmrReMZDpqTdG/Mh5E6oCdnxtnYqqWlXTRapkudqPybTVsSlR4OlCBc1U152zLqGA7z0pohBLwGXyUBo6LmglZnDtY
# DATA LMqcBXGHYHWPHN0UT9bH70lF3cujBQbawLoYi4SESbq4pROgZYXaOPrGJedgblYmD2dm13UdkixvrrAunZkSU6YiAGsExrDJpQpp
# DATA ncWkA7kpoeutDqvSkSnxmjeIxWNDKqsxelEkGeLUoT0rqVEifJ7EkEaoN0oipznyR/4wde8CA2gSQEgAzoPbKeUcpSZcICM4dROk
# DATA ZIryoUqpultOjBeWkqsUZ4+X75t1sroqoq3ZtHGuMhdR/rjC3lDO1Tod97HJJ8/sqUJmkSe4p9YcdqYTWSWVpsp5bEksN0CIdZ5m
# DATA qjZwjQUHBhkADjr+x4mWs6hsaL1BJc88E6VDHUfOFD+kmGvJ9pVACcIWk0cg4qoEQqCGqXn6kKWLE6xrL3RbN3719pb/MljAarWb
# DATA zQFn+1zp0qaWc0+fk6DCZouVjt2J8Wwlz5A5jGmICdUHFGPS3HQx1i4Zp5q1pI8AX9OK8Sh28xe1Y92OX6ppUqmlVrvhH6X+6Qq0
# DATA C2oIa31MlcUq/nO+5oO1tlzdOXZGRFIxy68qe5DKqq2oYgmHKiyd0QBaU9lkmMIQJaFOiVdDlAXTblWlNUAiClkcV/uA1r+rwwjo
# DATA 8bFZjCvYs1QO8KsDXFkyXU2WwSzmQjmcMVeoFOU4AFQ5D3UuC30SNHXzmoiVgufddvQIgMDdAyrYkXcKKW6IqCVHnYlyq/NrFEUn
# DATA DRcseCz7oSw3Unz0QUat51i7Fd4C1jK1RL2XS4iU8yFyNRP7/DTaRilpfalzeYKDJW1yUyhhvMDtyzmSKmPMPbRlauy0Og284yuF
# DATA +R2Jjn1oKo0/xVxro3Wuv0bl2+boCd5NGqKnkULUUTgxwmkMVtVwtm71TTqeLqdhVb9f0AQn5ixqsVg6Zf/RkDKSp89kkq1mlV+v
# DATA 0YkOesgXeVnxm3XFNLUAU/Ng5U55up1rR0qPmT58TNpYUKTu6ULW+hB8ADJKl++SU6WBLmqhT3HL9UVSqKUUGGbEdh3b9efeJfpq
# DATA H2zXF2941sUba65IUQlF1nVEkaN5c8aH8jhoX8O3JUht6OQL0szeiLTEMiWFGJnSlJx7OCSPufSekXU3/PAZQzYbPFMUxZTBtatf
# DATA 5G6ykCNT5TnqlP1hn99wyn9QTpg+V1ks2KISr81c9aELKlqgi7eQhk7nfu3cKbWnHoEC5Eld5EmwQvDyF85FV47DDeeK8hTITQod
# DATA PAdLLpKzYoEpu7aQvuSyLutmG/HjPebuJWbnGBtElMFfqukIKLC78wgB6D+QKoVYOGqeLBJ9HFvSV80lRYhZBJazSvGFCI8N4TVW
# DATA ntzQQkMAzYKmMRWdDeTbYqZDlorCAD1cBpZ0U6SLFcwfyUO1mK2wmqJOF/T0OQJJ/1XGhs4X5xfcI3vlCPNyCNuQ3Y8HXow/nbUm
# DATA Ub2WZr8RNJw9T+zJ8iGuuTJIXDoqGU8B6mlAF6oynQOB71y4tMzTkGdoqJhUqS1DRtetdbcSD68MigfJyWQghlepCoGpvsjNqcH0
# DATA ysC0SJ11SRvMwmIC7by95fv44Emk7robr7BYk5e/S+7hvYA9ybGNui6m8va2konrzk0gdMP1BmV2GpEVCVJqFuOFeldvKA+TUV9e
# DATA 0NIqBV/PBBF7Kf45O+eWakJJ9rZnn/mwSrWDQLXfsNTTnJKOp9QlIT4tyZkifVTuplPSnyalLpokEged2SFPZH+9hj4cwCT1pRwP
# DATA QKb3+cHJgX946h8d+1/unZzsHZ195T8/PvHhgf/q5Pizk72Xdf/smL4f/PTs4OjMf3Vw8vLw7Ozgmf/pV97eq1cvDvf3Pn1x4L/Y
# DATA +xLvhfrp/sGrM//Lzw+O/GPs/svD0wP/9GwPXzg88r88OTw7PPqMOtw/fvXVyeFnn595nx+/eHZwQtdvPYHR6UX/1d7J2eHBKcLx
# DATA xeGzAxsmf2PvFMDe8L88PPv8+PWZBt47fg6dfOX/5PDoWd0/OKSODn766uTg9BQAgL4PXwLEB/Dw8Gj/xetnAEvd/xR6ODo+818c
# DATA wsyg2dlxHVGj2qreERjo/+XByf7n8HXv08MXh4AvvDPs+eHZEQxBuNtjyPdfv9g78V69Pnl1fHqAwhRRCJ0Awk8OT3/iwwwEsX/8
# DATA ek93BNiFPl7uHe0f4FjWnD1YJpyu/9Xxa5QWMO8XzxykIKIO/GcHzw/2zw6/OKhjSxjm9PXLA8H36Rl06u29eOEfHewDvHsnX/mn
# DATA BydfHO4THk4OXu0dniCW9o9PTrCX4yMkoX6Djx7ogNoLle+O7OIIqefgC6SN10cvEAsnB3/8GuaJFOK7FIJ97312ckBItujB+/IQ
# DATA gMKV00ThM1HU6RV4YIjiKyCvY//l8bPD57gkQjT7x0dfHHx16tkYARwbct379BiR8ikAckjwAASIIVyzZ3sv9z47OLWoAsf05NLj
# DATA un/66mD/ED/Ac6BFWPwXjKajU5grLiv8IJ34e7C+2AMSJq+h9xo2ARLfkSIaGBt/s4GtmrGLBOm/OD5F6vOe7Z3t+QQx/P30AFuf
# DATA HBwBomh/7e3vvz6BvYYt8A2A5vQ17L7DI14NnC9t78OTZ57aYESzz/cOX7w+yRMdjnwMKMQuifisleAWp7W6h4vvHz6HofY/l2Xz
# DATA nW38lf85LMWnB9Bs79kXh7QVZRwA8lBwArOjHgSPSHmDBhuQePmHpr7TwhElI7Uih9Xpk1DYbOKQsDmyoQu3cJ62OCFGsWg/kxQL
# DATA WvDhJa6qLLnxwnn5gBwnmHuoHMY3bAWtyNwj44a1Y+kpuFGHh7BO6STlM794uOkt3QaReeg3HWXpBKskUNFoVj5Q5U6uk4kFe4lf
# DATA zjF7VTKycybMHEZxEWGOtWe5QmQ6JQKrOoCYdwvbAvnRcpbeoPg5X0u1RxjgzL8zdergK5RiR6COSv+ZDj/K1URyc+TcvoOBK2nT
# DATA jVMSXhMgL+nQagaiOJXg3SrLHRKuS1gtW3IxKczwvKJwjM4UlpBqsvTcK2lZyYnVveR8MYZ17bJ1+7QOTmbmLMKZpBLWMeM+EF+y
# DATA 0UvVqTit16vU0UMyibJgjBNDePXbU32x6FKO4FDGmXX6gi+dwXilqsE+ufVImRJnuFX80a23TD1RF9kVOYNIqVZF9MjG2QjN1ZUT
# DATA NmLxysN5Sr4NdlKpgkfjlS5qi7MZo7YJOPkRIpLeVeXyrLlXMjpJJt2OFkk8xsBboGtHSWyl8ePcRfM/wuJ+P/b9H9HrqTqF+WM0
# DATA 8ZJMdU9w2Au8o2+ZdpY1WfrOrcxesiwPPj9G0w2yxyvidWWSFAx+k2+z8KruUeFa0UJpFOdtpqdv2rrCQJQ6pKXMTtg+sHJsritF
# DATA C/m/Urae2vcTcz/KSW7YzdjL60uAy3Xqkm/UpdM4fpzxI3fY073paOqqrECbcnV6u5to+WDfnlP/zWCRjTmgaMyKif0fXS2X82zn
# DATA yZObm5vG5WzVSBeXT1Qm0JMf0xG+jAwBpwIN1nph7khBEr6WnAr2o0t4kc6wpBdecBLMMakJ5qbzM6x6jGFgLlpkSPm243vclJ6+
# DATA 0/HWIIpLebvXzSdLJR1ZhujSMXyrN2dnqor35V7whU150Ec8UqEOpnK8Y8bc68SualWhOPA31FVe5DLjc3JxEGUaBo4xAhO/jj0d
# DATA BYt0gjhfwcMF5W8zyxsu5T2lwBzd9KRNOZK8pGConTCKl0vJejLnddUFTE+JBvTxg44yLHWANV9k7qsc0hGNhKkYEJfeYmaJeLLN
# DATA TQnqfr94UaOsOrT9YGvy9WsUgcRqUFwNTXFDowttmHQK62p360aQ5zq3waVPJHrneknWZPAHsTj1PqIboAET3oO74Xu///c/yT+w
# DATA QQ73DxrT6Hc4RhP+9btd+gv/8n9b3U5LfZbfB+3u4Ht+87tAwAqVKxjy3+n6f9/fWzqXp+ujWJ53Ek9nAcaC5IQ2H3XmIqLsDp2k
# DATA yyXwXszmnsUTOQcWoZymbDfygVMvN6RdziKpcUW8ZLPTaG5iGPOpOeuitGS+NJdKTrAKI1d2yM2WDQpc/HTB4uqNrpyFomo1l1S1
# DATA lzBEu9HU3j45pYb98/swNqqmoAwu6TIg00d6MwPLfP/gCBWVT0FhwxzsdBKenO0r9ZtQosrch7emJJ8CmoNoALPJafny7PmrF08l
# DATA CEJZkSD5AXFPZuoOzMuFuJLPMAllk5NQ9ChottFNEupqKrrLBzGtFg1kz2s1fwZ0x1fM+hI0h9WoAUh8slBr8mQUhG+g8/r9rWAh
# DATA MaH3oWYzKixa0uSnZy9On+BybSI6JBaD53voVkxy7mIJfiYbOXRz70j2u5v0bnWr0Ww0awrVisAaYF9lhr5oUfcPrPILDskxDcRo
# DATA uvw72f94LyUmUDXCn2X/Nvy/3ewNBi7/bzXb7d7v+f938e/Jx/7JikoCquLmYFVyCgWxJrD3qJbsMV9Aqet/XAVg4mZY9Bd9VyEe
# DATA 76IDBsBaP37iVdAvw+eyKk8pIXnpjzN/V+nJ1Qqyip1xVqmpx+Hidg7aZ74J/2yavfNfLZJsGuxPuD4Lf/Pv7BefgKn8BNRY4kdD
# DATA sOqxcN6TP5xT0ychvWl6jEbwbrVa83d/7L/zfPiHyb38Cf9xK7khHZoeUeSuygN/0uBeJez8SYN7/6QB5k2yrFYaldp588L/5BO/
# DATA WfN/vOsP/E+srvFfEAVzsDx2yA1WfeQc5KXN+WWl1mBIXl3Wqm7PAry4Dk+XmLa2QynCYBM04tl1Az3Mn+6dHgxfn7zA4hhvd/x2
# DATA /Z4+zsDSSFfLl3hpX7bjt5pD2K5gaIB4zD3q8COnr7s6rB6YNfE04NnCqNV14NQaWYxW36sADbAGGFDVCr9bqSE6K+zuq/h3NTPK
# DATA nb9D7J9uYn+qfxaH5ozckIZ4qrKmNW55B3b2EpQMg0Q0q2/otYPFIl1UK8+EWcqpvIkqkYvVGPBaRto6t749j4rq3burVZHmqEDy
# DATA /lUcvqFOJV854yH8d3fekyesnCiRxQHwyD/94xemMh8Y91RgIuBcUjoKQjnOXClH1zaBzlSIldUWeCldgP50TAX3yIEJ5jzWMk7w
# DATA Ihwq7cx7mwSiqS//FPvC0zER3l/ry5Va/jQRlYUzrTgNGuxyudpGF0ppyG4zw7xUb+KmYqRX2s12v7ndarWbHSCfYbwIhsEE7fqh
# DATA zqkcUin5yo61TgILITVbTXf8Smu72YmC0VY7GHfG7Va/3Wk3u52t3qA56PSa7a3+eDBotbbCrX442hp1oq1W3Azb271gOwri5mBU
# DATA MTSlTs6q3oG4zx2yrnTDaNAeR+N4EMW9Jrwe9KLtuB+GQau91Q632v2tcRj0R8Fge9DdCpsjgKjXacbbg04Y9aJBxd0mlXAc9HqD
# DATA sD8abY/jbjQOt7fbUdCJBlutVmvcGgSt7ajfisYdnEx7vNXp9AZtmM3WuB20g6Bn9XfBH+/q3p1idxnf2r6LRxNWMTK9Pzo9Pmpk
# DATA xB6Aeqv0e92vDuv+NTHF5e08xrIZ/u7url8ZIVkuK8DHrhvLlLkKMM8daKyGQPqxB2Ae3gjJe/85PIStfBW0e31gXlzvtcpQ8di1
# DATA WiNKLuMMdvxV/BY3kCrPrO7di6MXMWiBmYJ1HixxwPOLugqgA0Xd1YREkrHPDf0/+AM9GYYNJ8TVdCv48KO9BeiojSSjvwINPZAO
# DATA qKTFLMQegBfIs09X6C+Ct/iDmoRDoAjUeQ7RCHXtAkC9IpQIHDXDt9CjU2WUYvFSTAumNg0sya2HKcXJOTQBbJw3Gg0cpu7zdwZE
# DATA M7x4ksWPAo7H4teEm/JrT707a3UmoBoorBncOyj/CFHOw1T8P/9z/yP6uUERjuxLUPWrlbew7Vs7FZiaDEVNeHDGxugWy+fs+oJ5
# DATA NBeq0g8aQtU+mAEVZNT9rsKnQeNujh6nQajpse6Ix71Xr4anB/snB2eaTgm4TegGJ7B53apoWnXGCZM5OvZzQz2L+ffkuloJ4mwT
# DATA Rty8DKcVWp06z6oBlk1A1AeCtdWuqW7pRZCJyz2wWs6Cy2qudatd99tbNXeNBD+Y/hUsq+fSiUwl1wG+XFfjULGiau2iZrZ4ZbUc
# DATA byE277wgu52Fuma6n82CeXaVLquKVarFZ1zQzsbVAssNIzqjxg/+bBUvbk+Cm9czDHtVN04PXhzsn3HLIQV1np8cv7Q9lUOW/Q3p
# DATA 7EvKauH2/GRXKQQbzkJwkcRdEuKnoEPw+41pMK8uibc1zKAKeda2m+Nd5kC75+eVIJomM1gqooAhf8MdVtFG6RBWB3PoMt2q5NHF
# DATA hc0YcHsQiA3YZlUcDbRF4iq5X1sXtZqljxj9oVoBSMcTucQYY9jhraDcqB4GH+gwMPIW/5GbHWRaJYkQbljIxXK4WvE3fIiQ4Ofl
# DATA Iv1ZMBuqksr40zWGnnVj+KgfXhgZRKjCAco6VS8Mkc3gD4t0Ettv4+ySyyFsSyoXB4rjCs8oFzErT3jGNglYEsH+OZmNMBIHW8mm
# DATA jyIJnIfBDOM0dEdIEk+i7MLixDGeawamS3h1eD6/LQuy6+teWOgw/YAQtckJhCh/rfg/NC88zXWp5LehEN0UNGNroB2rCcOBzwUi
# DATA RtdThxI/oq5hEvQtBzHRSWUdEVJiHNZO5FZPdebwUyE/A785HXMPS6gISwjxosbZ/TyB25QyhR+0KFvB7PHdH7T94xPMXvkUw5QR
# DATA 8rnhPM0ofY8IkrlInd+p5ZGvxtrVeuEnDUMhF59oYEC0MbXgJz1lYjwh6UQNa2o1YLh4bRg/+gi2CrHoaBgsESaWHvTtoqGKFFTD
# DATA Ws1dPhm6gen80pMZmH4M8MfAHpnWFnp6aF21kiEYQPvCodICppII19cdvzhzoS3kDEic/An3AfzJ95hR0DTGflGvUVv2HOsVwneZ
# DATA /kXtIv8iTOxe+fMfhNh+8E4NYdapslH5YfhD+G+t8bMUtJtKvVK7Y1Lc+ME7IpK7jf9QmL2YUMh0FNv49PYwsrhQjs0g8oGtIKi1
# DATA nIegZDPmuGIl/4re0a5CC703+NVPGsL/YDTUwswT/aABVt8lKIFrKEPGpmo+s1Sx08zWX0umKc1kqvkhy6ahpyKNQGBfIsgW/yYO
# DATA Zz1+kJoxyLviCHWsQYIXy4Cn8a2xgihyxiq+ceet/2ahQjYSahdlstWRpjVrg1OKVnpTw/+c80+op7Pybf2Wg4wp8ly0OWyXRBdG
# DATA wy9SPnV1Uct1Y2i5rCuRiqiQHyjJWOj4PCzxMbn0XaI4oVLEIFETlF7oS0OXT94CEsidQZyJ3OUtM8PBcYcKJ6lrJydPesea/J3L
# DATA ekuFQc1RI0jFZ1uhTIFQPVjvN3j4Whk/kNVEq45MKu64bP8IsVHeGvIfvR62yCnfduL5nETPWZIZoWdDyUiBmSMwiICLp+s3se5M
# DATA G3d4Lrf8BWmQQ5TpgWVK9ZwNXLL/LshhYSxNi1o1dPAffOOibOeW/EYbj7H3MEcUGYlBFY3yvKSEz5Ud/km6FcHiV/Kb7S5HsXfl
# DATA BnjOHsMQbdU2wJVNGywur8/bvH8A2hjMhsurZaWotU5t19yDOppuTRIdbEjxlOG+mVEm3BBLfnAlqyEGHOG7iNAhO7SHZsSNSlGY
# DATA GtckOnlK5WeCVxFieSrdUdm2wVYNF5CaUVW9IvGzjkK9N9x5Pi10/tGTPz0PNn++t/knzc3t4cUPf/CkgcmqZOCxlKVuLKSsoyQ8
# DATA vIgZVkvLv5qXTWbEMQx38a7fvVMD0jBqFWrrB+EbW4wHNzQOVKBOArsMJ+JtMyEKCUoY1D9R7yOtm98b2Z9NKmU9Kn/OOGvEb2Gx
# DATA s1MgaHZBAY+HX7Fsz3PQNqzf8waMZXONoSvq8pOC+wJ6oprm1SdfL76ePbmETfd1AbWKZYrDV/UGoJzThzoMgf+zOpOuFtjZBYs6
# DATA LoH1SP+ntM55PnGW5xcl665hM+ZAftHXSQKsxDMzohoEyfHNrFrmlq8zCcC0y56e48OL0mXQYPJYSPklANPDRs53z/uEHxU8799k
# DATA sm78xqb71YzBsm+M0CRqSN//YWmf5KF/6iM+0BhydowDFZL+Ux0mcRtWNTrOWxc44wqp0qKeFsRAUY0khU4vSmO+Apoq2a93JRoP
# DATA s3Pts8vZkFanStgp6ZEto3S1bGBhfOD9XyDvoMPVFncuspKMJ2x1a4QdYsjdfOVD6aibFll0r1ccmZfFlb1W2KnpOrKudDQJROSx
# DATA lAP2ofE4EFgiWXUd1l0Ou8yDRRZX8xyuiV4y4lcWcnIgaWfrQ+h7pdUScs7U5UJPcjlhmjgGEPmqaLIlKTVGad06GaAwdd5bOVGi
# DATA r7JjPzErIg0Kq1Zjim+irkmoSCdxg36SB1ZkxQqOfuKb1SeSklArUxW92ZhihutljE6DNW0lLKsjqsavX7dIlmn0Vh0b1j5VcRlj
# DATA iRYrzQGr0WBZmgY6u3TQ4G2y3MdUrl2/9RS0yYYU/ZfsAtShMGOX4+lVXNx/+/yfGBOSMXY8nAS3SDbz2+82/6fb7rV6ufyfdqvZ
# DATA +X3+z3eS//nRk1W2eDJKZk/i2bU/v11epbOOt7Gx8ZJvpPO5HK2hEz6Jn1kGDSmE6qAIGTW4b56l4RusnQR7sgHdeaqM6OKSmJ76
# DATA jsns6vN4NkVeob7+LMNbtPlzmnFJExxrkoxUUdJX8FU1Weg+s9tMfcTKC+ozOhc9Dx5STBS0CeCHS2S2wAWr2FN1OEQeOByinkhX
# DATA awP7AmhRM6vpYfDOj6lUWLHzEI0R4+u5TacBZk1S4moWD5E5eZ4XxVhHdz6PIxXBBqsWc6luajvKaksyxRJVG4BSHltWIIKO7wE7
# DATA 5MAviO0q/gg91mo7F9iVCnb76ne6WtSKu+La6ZdIZwfRRWyeWq0HaQI8swjTucwN9SFranxFOtppicR0L9b3jBWpij2/A9m149/T
# DATA PXlZnDEa+C2r1hzbmafFC6HWBmkiq7JHsrAgOoiE5NqI4niOH6R1TceM1B1oiTLPJXGJf8bA4DuQCjQ6gGSmJw3OK7AHiQQr6IiS
# DATA eZY8tKcN6DNPqICIAEELeH7hWMvX6NqKrVYMIP+M8J1fWGCVrA41lOUhUcm/cDcY6QfK4TSRWVTZKSit3Pq8wtlI9izzT6wpOjMg
# DATA 3Rzgr4oTnKKtWQyieZlVcrB/3z8VXNAN9ljlS84ccrJFxgWBMaOIGEv2VDKrozicBAurjMMonqQ3jYIrV2WFONhkL0gBkfeTOuGy
# DATA oteQHu2UWiC8zSt5KnF+ziNvTOWl09X8MZhzJmaRMXWwjoL/NWb3bWdmiNredIamyyF+iLArUYxLygBbRB5hjvpimM6X0rc7EUXH
# DATA drOLc9VZCcGvaZifqOP1E9YFejeIJlBa1bwS8tKK2KlCZySDsbPKnJZ7cxP0Uf7wZ6skBoNIMlVrihVTBl+UFZn6hQ0GiubGJA0i
# DATA 5JglowFe8WgCjPQxdAbCkwHW2zCqstdW8onJLuFcQQxq4d7cPUpnsUxrLMXwqaWciJfXDJyTADYpT18e8nrtE7ELGdAvL6hlhcTg
# DATA uzubIFwQ+DgMNeYXYaoNnmRDpEZDmjLXc1/fyTuVyMtorDVkOOjQfNwIDTwpCHrVMEoWuICVWjGK4n/8yL4kfsjBQ+pMJSzXy/s9
# DATA n2LRY+6XD2zya3I0d0XFzvOYf4m/i1C5uLDxHMwku05pJezTW6eW8FPRSxz2REjM7UAh0bOFIFu+PwerTcl8NKWHSipXUSur61tN
# DATA OZF5t7XVlH4jMM3poNAu1/GaprBHUPWtIkzSnlreXNGZ/HyjH+kuLO7j7FSGYN0ehU1EwLl7lYiKaoaiXvJNNySxP4AhryTAz6hB
# DATA SsdE1fidx+djM5NJNRRKwEoD9s46Wc1m5MFiK3pNq8/jYLK8sn/BJivckSiejuhyn8oVtbqVFQ+JvgSq0vWWh3ky+xZAUErCTI3/
# DATA 0PCjRRy8MTnjuPjZBBTEalsYd4BlYb9AihV3yf7e0fHR4f7ei+GLva+OX58Nj47PhicHe8++qihGKQeeh6sZFs2qLtJ0WTfH32y+
# DATA abFIssNQGQHbQ15qXE7SUVW/iHto8+NKzRWDfBdUA2s4kP1VhS9xFgbz2LyJpL6obH4dvWt17+DPDyucdttgH7GM3kiyYXY7xaPc
# DATA 1RpfwLnUD4Bx8Y/3SIHaA0xT8IKnPWB2/hNM8wzfrObZE6ACvOZkk70YFXikwcu/LSZdY/oGQZqmUbzbTAd4koEfZLvIO1AggXkz
# DATA TN/Q15pDWNIRRyvyepABUrVDTkZRo6r6RUVHNtGRhYZpA//TBXvzKn57vrNlha9pHgCX9XqeTEShEzqhAiA2Vm1ZCqb4nsDHfnBJ
# DATA CFN1punmFbo5xhRKppooYOxdW4o02fRE37gQvB7GapZEO0V2uwyTlkv8M+mf+YN8Fa2JmNf5VAEornQkCV/DUzFrXrc0l8LOOzz6
# DATA Yu/F4bPh/vHLV8dHB0dnMprl3dgln0KV4AUOSjc5g4ZVudBwmcal5O4+JqK/D6TXR6d7zw+Gzw5evTj+6uUakKw+cyjGWqVRwOEz
# DATA imuXcQIbJFhZggklQIl9UXUZQUU0h68bC3UYGHnA1t0Z/Ld/9yfICb5uoPBx+EGZ4aJYhKR9+ZX9IIpuUQVpjOiav026v3Pzej6r
# DATA lHWgL5ks8BmuoMG/Yn/V2oWtzRocFZRa3BeeJSyoF1x62Iew9bPk57H/Y3/L/9hvNdtd9cfGsOn83lV+cfDZ3v5XQHdHzw8/G54d
# DATA HwPrP/nsoKI2itqpGGs2Sj3vAv0syQhgltnmd1FyLvHOjwWnxxH1XmjBADSMNz0bgqgq7smvAXnXGgsSFZWPeTVzIoJ7cNCeE8Lr
# DATA CPvk4LPD07OTr6w1NbA20BQCVUV8aqTAVHmsGrcP+Hwz5q0oxcd2I5muXPsVnZZkKYiXiEJz7IuxOMZLE1xnWyA3KUfVpC4tDpbF
# DATA z0V9LjX1GXBKF2PfIr3vchRYAT4tYXY1T/H7/j4PYe6kSmaCCh2oWaZpw99jxh1xLSesFJMtpaRJMJO+lHeo7qNXhtX1umRW8wVe
# DATA 6APg6qfWFU/ZMkVDVfs2PJOPbamutmuTuWaNVFcBE5n0x5TEqswweDZLN6kgzByvzI31bwDnJiFipbJxNzc52xc/M1kSELraVV7x
# DATA Nd44y+EjbaLVdJ5V9asg3mdYBmcYZGGS7JJ1wK+yB2qo7LN3tHpyqgW2gvUV94Mq41YVj6nFt59Y7tOynEjjPcoJR4e07gpAqaQB
# DATA Zyhiq66DTDNYkpiXyewtGX6VWq1EZTTdOxvf5avrmXDBE/QoVlrcNkU+cnr8+mT/YB3rNDxFr/cPdylUC3qVaE5BNFzGb5dVeJyi
# DATA PrOLwdXNLelhjhekLyjV6XyZvomlbCx9Ig6DUbwIrZ5FpVI5/9Ovs43Ku7un9Ysfwte6NTC7Yj8mhxG/Dv1UPsl9PzffmUHTdqTR
# DATA 77Ox17g/Hm1/I2xW/2foqa2Lm9by2DogASLPbc9XlgfKcnfrfXWvx9sr2wWPcEn/Vl7oC9GnBAFidaxzePLcC+SMRL/GbVkwUsx+
# DATA xZPlRYZQyylx1jDqtV3emelClxthX4eYLlnJxsl5PQqej0eoi9ZjtYM1pEoJZyl0j352n3WnGzkrsaYzoy3K0Gar3TM8qnESR2zI
# DATA 3xBFkzkqiru9puaNXwS5xAXWJv2UkEpVQwhbovFEcxz+RTuuat9cHeVVFqvKYtYLsYPE6K1YPgGLnvXb8uEJvely9UWZ+VKV35VZ
# DATA a7H7hW3PPFb3+3Rv/yevXw1f7Z19XqnlwCuxvtfY29I+vIK2VWoqqqE2s/U8qxW2ZjdZFSg1rp2XC1CIaEz4yOL5uwqdVNuxF1Yl
# DATA 7+2oUHCDgsb8Ky953oVawQFUL0Yo4q/+H/gw8GBwt2YnittdRuKcHjVzUOBBB0uwcqiywd5ZCuYO0aDhP6iYsct3h2d4VxN2f81m
# DATA w4Uqf+HyRt7GMV16B7D9PJlXDXx17mqNApCnsLUY8z/a5RHOFXovHqMciFaA1Sc/O3g2fPb65PDos+Heyf7nh1/kVYQSP4rtJXIb
# DATA E06UeWK4FHv4/U+Boxyo0gZFZDGzwvKcwOKop1qpQKGxSzbbvboVWell8Ku5uTyVcMZMBTOWqpX3/++Hv3r/tx/+4sNfv/+l//6f
# DATA 3v/m/b+8/9X7X/HHX3/4j/Dlv374xYe/gDb/Gz/4l/e/hK+/fP9r+PuX+PfDX3MCFpKX8kg5USpVr1Ei7JM4mK3mQ2Os5R2aTrCn
# DATA kFeBfp3M11keaB0ynya9OTOU66q/rrPI4Y+UwFywgZGBKL9cwzI31hH0t7eAC4q12xXPq9Q4Zolizx61tHcff8x2ruVc2ynzjt3l
# DATA rGfCJa2GUdIu7vVJ8NBxPCvY5Fx3WJkzrhlhWTirGelxmIPPZrflnqbcQ/a8mYngCZdSOVeqfGn25++avJ4Sb17e5FbOPf06KaTx
# DATA 7HEO6Yc8sDUr1SOekVdAj6ScuTM0dSdgJ+V3h0kKetAl+q28n+s9uOI4WrNXnLCCvWGYEnb9MreOV6QIs9Q1Z6l9RVQlhHPfPPX8
# DATA KLByeHR6tvfixcEzAY7C6ku8Aes+Z29dTVlD8/CugFlB56i8c/c7355KvkH8p5gRBr1a8IjJgJilKaF3bBKVuq6/TRAI+yLxY2b7
# DATA ff/gLZ6uTJZU3WgxCyZPpBqiUUY4r4Yux0kmfKkLy9xvj7QyBOAAMl0df+LVKWAAmxndLIqvFcrcXx/hzDcBPkv1TZz0B6JCO/tB
# DATA aFDlE1wwaxRQHR3B6oUfO9i43w3N8cZnh3j1x/HJV7A5hq9PDwyEZePR3eIaZQ8GNMzkz9BPw5tQj6icLpJhAbIrtAKslq8bj909
# DATA LoGj9rjkjDyCWcyNblUeALr6fvshpTNgUL41MRn0zqZKhQK8hTSeVeUrcUD8bgCjMdGsLW7Ryvne5p8Emz/HE2Dm47CxefGuWW+1
# DATA B3eVuuS7LbTTRilI1gCPERqvTo7/CJYQKAbvgTErSfn2u36JG5gfU2inPEFBsh5+Z75iJ6cJdRUbpz9i9YXhK3NaPRC1Y60OL2XR
# DATA qOF7dtRu4iDqbi6/lMer21KIm0vJByvtkxnduobnrqv4gsM+C2EJKKuZMjcVZQKrq4hul+8Cz2rfvsJ7HaifNSOcN7UtikkeOKDj
# DATA dK4zrRskq9Rb0lweyhi5EM2BYw75vt2OaU1txxB3IjuafCPFDIEK+wcoPYAcA25WxHpXAb//QLZArcRMF0gstUkincpYt/bJujfV
# DATA 6rkv8rf738TigMYrgFaVOAQwyRvr+aTyXYgLi+/IYuwojKKzg1eE2tIncRqo0zRc5MIrj2nkSahogwnw9iZh2cieUs9Ej2W4c+VX
# DATA w6ODAfoih8uUs92Rdqs5n3+tfp/TRUXbnsXjgO5dA5t9gtcI6GKG+MtClUbFo4Tm2AM7ROg6lEYhoKImNotXy0UwGaoJqv4ynuU5
# DATA 6Z9zcUeuxZsdYPxdYmIdLZGLJ0eDGo6aFYBe3A41x7eoQmHlEXHnnd+RyS3phn7RmtZNZoCmoWpXcj7D5sJKsphXPtotCxDk0FK+
# DATA ZmR/06KZgKFyylnOeykDJFa7cXuIogzrrKwaiwvIMcFNY9wUnXw5gYwbnSWqJDfil04TcwctCWqjIac2uiiQh67nTQFr7XBQv6VN
# DATA /pHChRPcsEWDpsWdgsfPV9aYxEhL3ZTlgGun4WrG1GcUAmef3Cty66wI2FR2MyxTmkTq1gqrol54UFWSjG7X70I8O+/EKHS8mmvN
# DATA Cky0TH8ZrZJJxN/mK85KpYrPugFl6iJlyEjO6CJFHjt6pNW4MAbljun9G8P1sYzq+nNNpqyb+2ugKH2tGHrlfoqEIpUiqrr1ubIi
# DATA LkotiPP7rIcLr5g9JYdXdy09iM/gl50ykTyftcAczK4ZEgyuAueS9mqUe5vbKDmvHGJ9cPbRmbflx/IDLKVefLrA8GRINy8enn2l
# DATA PPolmWDAJ4YSHPY14FXJ7jnCaA1IOvn6LMZbjSXFR5LVbX6xJk5uxcg5jszjlQCD5PPbAvNQ1P7x0LDDRwP00a4N32MX49nx/k9g
# DATA Jb44fvH65cFjFkQp48bGxoPfp4qUy8e1bAyZPZkeNmFFFffsmpKYdft0kiNdlcFRKgVE9VC9eO4yfjPJr/053Jd9XkGrNsU7KrIn
# DATA lRIJ80C8I6ET58vbEtIDmGVuJKVMkrF6p2rmVSsLapSLM91x3cJL+bJrED5iGMrXOqe4qLiGfrs0XXSN5KUgHGhEOw9MYj38bjuG
# DATA qe4XpK/TTM7GKxntyPT7Q4KUdnOdl8CO9pUXjKVawTdXyziOTfUHdu6rt+bfq76ULbt++R69yRmkfBltJa7uV9FIqWNJlrjmqHTl
# DATA m/oBTYz7tLosvOxqpWg1lST4Ky31/kR/3WqN+vrbMK8ctbo8rGAlOykE7q7b+R0ovmrzWH6Mx+idRZ1TaZHfUNP7xjrnd6dvlp0w
# DATA KzQ0sXmjnuaDSuVREM2I1Jkk71FRI7uxREukJ8/DmwaHJD+GQ1IzhkOU48OhHOOmqg0LOtTCFRwae4vLFYZyXtGTahRrEbY7HAIv
# DATA GQ5r1psY9BwG8koVEIngYaFdUGx2XxG7lttPIsujtuZd+wxJeJUiknfPH3M85OL+bjlTYdPkVwVUU2+3QgWfhlisULl3F1Q4Wjqi
# DATA P9iVSnJ0ODwxlMusoRIhpPscjRazJOglXkV+XwfivPWyUJcqMPHkR/RjJ4j8P+//9v3fvf/Nh//9/a/e/zfMC/lbzBh5/9/f/+b9
# DATA f+XEDymbWTweI8KwahTKun98Kh9+Et/Sp4Jn/fQWJjw9eIsHUN//f+//Bcb+iw9/8/4fBIa/h8F/DX9/6X/4j/DxvxEkf+9jPor/
# DATA /h/hl7/HBJUP/welqPym4b//vz/8BbagX/8zwA7N/gV+op7g668//DXO6/+nLJdf48ye+u9/9eEvceD3//3Df37/jx9+AX39M2XI
# DATA qCE//LUMiKkz/4n6+hV8+sWH//PDX334yw9/0wC6+J+w/stVPJmTyJ8t8XpZ0hC/4/sf+512/v6v1qDb/n39n+/iHxYo2yBPtqTj
# DATA bez4G+2w2W12o2AcxkEYNYOtbqsbhr1et9fudsf9qNuPu1Gr2d8Oo1Y3iOKtUbs/GPVHcWdrHEf9aAPzHzfIabyhLurZkPsUN8zN
# DATA PRtUTRF+6HS2BlsqZ3LDwNEdbLcG4wioIRhFQTOMxv1ONIqb24OgP2634K1tgKqz3YvGzUF3MOrEg2bc6sejoNMfB1FvQ91+Q/3q
# DATA q07LQBhsd0oA6MdxK+gEQRyOoq3RYLQVRFuDOBr12+3tsNXvjVpR1A1arX6r1cJSVkHU7naC7jhshv2taCtyAbDv2iuDYas36JUA
# DATA EQ9Gg243aMMoW4PRdjzuBf1+uB204043hAlH3XavMxqPxlEQbm1vNaNgO9zqbG8H3VGn29oe5YAoKfhVBkxrMOi2ylASbfWarbjf
# DATA Ho1hUTqD7qgf9eN+p9ftdMd4yRLQy7jZBpx1tluAiPYYcBVHrVanM4jHYehCw+xnOKIrNtdB0uqVUsd2Byhju9npAsm1g15vNACa
# DATA 3Wp1AE3tftAK21ud8aDd3xr1+0HU6cWAmW673422B4MWUG7HhYTuuRuKEF4DSXe7V4aSZq/Vgdm3m+2tYHsrDDphK4Ad0m/1B7Ak
# DATA vXG8vd3tA37aozaAGnbjUTMK+/F2swvLBXRVAki2BoLtfimJRGHcDEft7d44HAdhZyvohc2tPtDCYGvUbA76o1YrHo3DXr8dNWE7
# DATA N7eAVMPmYDAaDQbbvTC3UUBVBhDouGg5FLDjet0SMIJOMxz0gm4X4Og126NB3B5F7a1oEAAv6QQjeNbZbm63W+GgNQDE9NpRFMX9
# DATA 1iAeAGoHBTAWPx8Fs3VUATypXQJDO+qNO6PRKOj3+mGzuQ3YH7e7g/Y4bDXHwL22emE8CAbNwfb2eDwebQfb7e3BVnerAyvWbPfb
# DATA Lgx0+94YtJwbsKPXQNLe3u73SyAJR4N+J2h3kB0M+sFgEHZgUbaiMWB9u9/utLaisAV/ep1+dzsMxu2w3+8DGbdGW7Cpwm4JJBlY
# DATA XevWpNvaKiPOGJa4N+5vjzpRBCD0tgfAJcfdQa8HzHvQAhi3x60AgBi1esha4/FWsxluxV1czChYB8UwBGY2SS/XQAOUtl1Kqa3+
# DATA aLw97vXiJsgNmCgw/q0R8M2oEzaD/qi7Hbd6PeAho6gJpLodb/UH3WY/6I1GrTCIW00XHFL4h5KUmSxv1+3bbq+MgUTbUQsYQ9iC
# DATA /8H+7ALOu3GvG4zjfm/Q7MWtCHjreLvViwdRGEXt1la83W22tjqDdivejnKwKNN4DbmiUtMsAWIw3u6OgEc0w/a4FfV68L/xuNeN
# DATA 283mCDZTE69+a4bAPZpbYTts9zvhqDPa7g5AbWrBbs7RK5cvHZJAX4eMVhmZwHbowuCdbZDznTjc7gNvbzXjrVYXtkaz2w1HvRBA
# DATA bfd74ybAtjXubMXA2DvhAK+iyzNT2+5aJ+26sLylXL2NUjaGgcMAZgsbKOxvgzICvHLQj+LtHmzcPgj4br8bbHdA2vWB9cXISbbi
# DATA sNVbD8jQXGS5BjXAFcpodrvZCppxsLXVCkbdbgsYWgi00WvBD9u9UdgCjACNjraAwQBbC8Jxsx/2QQdpA4NHMr4HpChFG3sds+91
# DATA yjhcq7vd7AE64lEIBNyPQA63W8BfQdqE7RZwjqC/3W/2AToQ1f0WcD6EOu62Bu0mbKR7lspUMFxHxZ1mr0xPAvYBuwMIuNmNg24A
# DATA VDNA4TaItrbgv01gs91oMA6AxceDVhB1t3rboy1YznAM+BoFo3tAmt8jDVHp6JUKZPi/Dmym3iDowtbeCmLQmUZbUdzr94CYO+Oo
# DATA PQKo2r1m1OlHo2YYRr3tOAia20DfYd8FZzlZK427W2WMP2ptD4AoQOCCcB212j0gmzAMOzGyfhA94XgLVEggkHE3asfBaHs7gpYd
# DATA EMmjfnPQydHLanwzvFwFi2gdqwVyKNPTQOC2OrBleyFsoqA17m2BzhME/VYITL85HvfH4Va0DVC1uy3Q6MJt0KXDrV4L9lWvmVdK
# DATA 2Eu0CWuxXinogQpethgg20D49GAsEHIgdALgceM2CP/tAJhHpx8AVtrA67rNLeCtQMEx6GqDqDUGEgHbYkNffUDAbPDVTkiM9PWa
# DATA b94lKmy0G+3W9oZ3533v9/++if1vFPB/g/u/+6Cd5e3/1u/t/3/r+r+fYq2IYOarQxcLSXiT8r9YOiiZTlekcNT9dDymGmlMT36Y
# DATA 4j2C99X95es51bd4sZil6svlz5O5+owX3UySkfqapL99ceCr1TKZ6PrAwQL9FPprPJ3b37lkMOYnnOztn+GtF2UOs4r3/Pj47OAE
# DATA kzMqX8++758cvDza2399ejb8/ODFq4OT0+EXra+h2cHRM2rzfR8+Dde12jva//z4hG40J1ctnhBbjDaqn0xrf8oth5++Pnr24mB4
# DATA +vkecNndin0LSOUHGzXv+eGLg1NMR6nkN3iF8zxFVcVvtlsi7zQv+83REuzLiyvGYsN3tCFLt0dO1KecKNEtLdtbufBty8sZKKfm
# DATA FiCcWyOvVwELT7U2RmgpcZTg7451TBOyBDTfaVkwSvSExIBzvlumFP4ufjL8qD1WlZr3cu+nw5O9L7G0fN8tokGPcMHhWTv3KHey
# DATA LKriYqu6hliZO4pDgKPqVMSQyBA9V1ecjPhykzoRuC5TJ7eVWJ3Ku7JtG3LElxpgRrW6LFfeF+E9fBOr25Z3vLVF6SpUa0r9p/rJ
# DATA zqZ1+gG/nzc2L+yfah/XPqmoGOm9Zxzk/gJhXgKVLs6E+fpDvCEhVtd5SKImhn2WdHVktbKpDtFQ7sU44SNiy9UcNi/WGMfQCkZ4
# DATA pfQi1iNKMkAH1nPkyjHVFtcpqnn3VR9QZzcNNKp0Z6Oiu3bWkWHAO2kSPjq2sF/BW38R16M0nVRNp/CrNRNdKhtIhTadoJMlwq5N
# DATA YPxYrSLv0BBTmqrMI2v+j/3WfYvxTN/MJ8sxTtNlvDBnlITXYtGRmRNmo691ae/LeXKZqgyeL3vIbRvxLOLsHWDLD+YYH5rbmcog
# DATA VAtF4jCZycPznU081YP9XzBI+LyshDKCVcWHdlYRioxne2d7fkUqKNobAx/u7+1/fuDbcoA2iPread/RXsB+a7XHnKx/PYvfzvne
# DATA EGeWvlxVZNYD58UiS1fKYSKgzMJ71/qlXMhodAwZK5iFoEC4/IiXc4GXh8+rzIb8HzI/EvpUEDs0Km/nILRIuXbelCWpjjYqG7Xz
# DATA 1oVmi1QcSrM7ndByzwAgUKCbcjG9QfA2K8Cd+138DMPV7V1l6iQHqnrKNHibTFfTXcXkDYd8sOBm/mh5Ef+fM7bptANWDMOclNUk
# DATA WFBNB3PG3zp0jtTIA6RzWPcKEF/NDzJsFgdTMxZdgbcrP9MphKrMBPpsObRDwgG4gjx/BLxU62yZpv4EM21cKsnLOn3dAtfJqC4C
# DATA 65IFHB5/gNE77UF/6zG4ko4K48uMrXNu2LM+7hyLmMQ98a7CRizdoS3Cpo5V/E0YrqJrddzRdaXw6rl66+LBffV6lq3mc8pGVTtK
# DATA wV2p/etLWIZOzeTi28vacqgc7VaN5iDrGw3JQosuHHervXDHjHWnZI9VeoqeqspTst9wbUnh1qcKuSSKOtop35DG7gczL1fYiqrU
# DATA PDdVTqkAfCqnkDZWjkRcPXNCdPMC1hh+mt/+OWj4tT8XpfPPWeP8GlTOmhwdfYQ4dLCLQFHNnIKstbDIxSo0EhFlpLbI5tA7gHxL
# DATA vAMepgvswVSP+aZwq5xZF25MTqpyxwwL5mRncu5wqeBq+j/ynUZIB4phf0M4sFCe2Q3ZauoO7+iATACqbgdSmFgJj+BjTFvruChu
# DATA BUsWcaV4SSgDtlaXsmRSNtGRg+9w9XdYhNHpeV2diU/r6CJndLZcDvC8Kzd75LIxSXssVumxzwA5HF5v4ztlach9dVVREmkSduUi
# DATA Yd9OL7riL1stJCmwTpGrZhB/5hZ5BYGal/Gr+/mA63BBPDkMwY9SLqKG+6DiiBhhNR/taoGjMXH/eeaitscXi69hPU7PRRakL7+0
# DATA xTG15iMrtUK9ebn/EiF36d1CbqFNeaWo9SSvrmac4n2lgDvrotM1xK+v2yuQDbAvc55Dpn4PkZni0fqlkuTbQge4iaxXYBMoX1Sd
# DATA NZZa3d6gVlMavZYvjiGlEA0Ma+qfmSPdspK4Rz/+WGauYNjBMe6Ky6/PIbqgO8fvJGWa0+tpsasWrai1ruXbqypwfQRVtP7pKI6i
# DATA nNZvKdU5u1HOjOdsx3wFvnuMyDror2Aj2BadGMM4aEQOvgrfc4nm1vlg56LEIHSMQNoG600+RzlSw4hyIV+R+ffXFVddL3QU7kqk
# DATA z88TOYnPntrGqN8Vq0iGrGtytfJ1yT5AB27jM/gPHl+mfZ+OfrabpI1PcZ0Pj6vcd63UcgCSyhkOyvWVNxxEc3+EzDtwp5kVxJ5S
# DATA AeXMMs1CXMNs6JRMAofn0wW7lcUOm0GSgW1gmSKGyRWkKg4CFcuP1QIblAekK3Ye4mpnMAcQV7f5RcxyjgjulEQkd1/qcuBnYDZK
# DATA pV/9YkNK92ovo3miRC9jD2uMPKmYcRq68sjXX+d/fpwHAq8ZL5Co4LGSP+mCwsUa4cJCefyWfPU0M25SY8pSN3TcDLVZtyta1Tyd
# DATA VxWfq63j7vo1h82rq5qKz7VKNYviRZlMCQMQUnY1vIdESrpazld0bsAQZu0BGuZ3FOnerKHcUhkgJxwfEgV5r9ZsnPJBIwLmLFgc
# DATA wi/Voj6HDYne6vwRIVQfMWLh7zraQt0HQdDtwp+yYzmY3U9Lju/XbQS50sXi25rT8W9VYmRolS3iLKsy3nADk8qNFRUIqt2mrqgt
# DATA QoMFha7ahov6kH32oOuOevmmVg295OfsMQHzhxyJYs8hFUTBxg2ZunJ9aRdb/k0RcUZM4Y28jMrzBOj77Q79F7l2s3mhumH7hR7g
# DATA Eahgdhmjd9yWZHV8wa0naUlz6EhBgUE0padx/XKOcomdQu3tvbTOW60d1cq0M7cs6IIV2kP5RH9qoAOBC2yw/lLT7IRid2L/OG9X
# DATA SjQ4RSY5A0a7U1Df1T19cXByenh8pAbmyh4N9ok+xtUnvUohMY5mqN9KzAotF3NGnWXNfSMTzsUE3x30GCPuMazQdhPbTxWJ4M3a
# DATA VGlDnWdyqoCuWWCHcIgMTVkVZ9W/a0yRw0kQI+v3WDKx7V3tisR8GuON3FGd5t2SO2tNXbfmsS40LPh4Vyl0oJm42Ho7Dm+/u1cA
# DATA Oa6v2t2dtfGq1m0POMk6vYMhRnWvE7Kf2XK3rS91VzxPyiEXXABq/R/p4rfcBbpn7e23bBI+tW0ZQNaz+1lHzXmN4FQ3QlJrtUXY
# DATA XyCyY8hskaWY8tkYXiW+hTX8SZG3ZWyqzjWaHmH+0o1sXOZoUTVQWXe8UZz567fNJke6TJs1dYAeKQLNSTV1cZLul03ge67+Ek0J
# DATA 7ONeT073KQPXdAOIs9bde6gwTuEEuGlcFtJZW3/x0Wi4jGexuuzGy926WvQ56IPU97obVPlJ19OgzgDqc3/2YcCSM4BcgusVqFjx
# DATA 4poLbUUBZoREFtANXyrF+ZQ4ksEuvZWrbqgeZq43SVLCHfbUlxwGuoIB4AVdF5ZqTEU0lyaHyZBIo6R8UX6tq7ZP8P76caLvrSeF
# DATA GHONAuIwVA5MJSEhZeJnDMuPk7e7lYYYeJsYBUkWu9YGqq2nrN/SmaNrjhs4RR45TEjx7ce8p5043a7bXjc11f7Vlru3dEKa6bP3
# DATA qofyoh1Cm0KaaPfE+KH0pmZ60qDMNOU0ekffGgcHPz08hS0h30CEH7x8dfbV3T0lVgpPvu/vzeiuJSv4jdc3zVejSZJd0TbIUNab
# DATA PaDuF71KspLu5os0BCsFD+NT+ZAlbJl4BUyBr/TzVXBJJXZg8QdJ0yub/W/DjO5nSEAp6rh7CW/ieiiE+7ILov91WVVpfQycvKbD
# DATA 9QUSnGZ5NJkncnuFuUflI5uTWL8r5Oo3kZ6dyjJm+z8a5+JDUd49IA1koZJpV1IJhpMjG4vpchFbm8n2Nbiqx1pPhhAJbXjndceD
# DATA a6cp0Qs6XA+mZe13UnggnStas0sHoHVA9dQwRlCpa73rgYIB+RoG9zYmLD26tQR/H90caeqbwcMLUmz+QGkDVc1AI5KqRRACDVmS
# DATA taXrDogaPSl/lXFuvesY84VO7IIHXLJAab3UVNKELANNVz1gfZW/WBoxg8Rqce3hQhhMm/+LHDHIp95+9/n/rVaveP6/1er/Pv//
# DATA u/i3sbFxEmOFKj9bzenCmjiyKiNzDrfUsg7QKYAJoRE0DlHZGK8m9t2096T7U7r+N0jSX41En9G/3OqP6HP1vJODV8enh2fHJ4eU
# DATA 6c7nkaQEDPobLq/CRSNJn0zS5RJM+ifmAltdJqbwU/7apvV9FCvLOP2VPM73PUlBAyuDKv+g5BYX7ozL3Nw/V1UJp/hLfhj6HXq+
# DATA 8/jGRUKqhc+r5XKe7Tx5cgm6yGqEXnE93EluEnfOZA2Yj+qC4bjzDl/ufYb1B3PnIMSPtHPe3NwONsec/FPznh3sPXtxeIQ58BTD
# DATA VYGWeZolVE1J35pgsv8qf1hxrpUrRIPNZdeSL/2HFQr+qkLo+VYLabajmykwYIcFkyGW5K7ylsJ08nRJGRfFm150CR/rXiN6DcHl
# DATA 961wgk7TxigQPuSCkYcR39SYjzsovFrRB9MFqaFWj3x3AcP5wE04zo2rVQuQE1iEs+AyMxVEf1h4/oysadPEK96jaL3xyOsZ0sUl
# DATA Bb7MtRIN7kQusrRqD9+g9/QcpiDF2sbufYNc7NGmJapRZ7Ogc72IhYKs6GuXyxucLhzlnrcjz8Dc+Shb0eq8dmEvKACeL7Z8eUlF
# DATA 32SkhJ3SeeCtWdJBLt4M5p7Fu5w/hWQEmg5olpLVhCPRlcHWrPxgkqVM7WSBZuISg9+TIIuzRq7XvesU7MEge4M9P6Pig+i54Q7w
# DATA 7Bm9Bx35P8MMZf49wo7jydjtrHwFS+fGCfQuPuRpCfYuSoprqQqW1sbB1Ho8CZOEywaKOXQ345XPtZrtGZvo2J+irJ01N4CWrn3Z
# DATA rZ9r4Tk3Xy7caBq/pI7wENqrH6MSXCcxPWRVOJfbh1ov3/rQaSKcmuE6t5LrXzdJSjemKUwX4wRV6xIc1dWPdv1m3pF7xqUtlcuA
# DATA mJ5op6BpBBEl0YByD9p7ZO6SIcfHrqU1NBarWfVcClpikT6c3kWdU8DEqRsG8yVeAC3T5R8xUqI+Mii7U1D3O826AbzmZKGoEbNl
# DATA BK0pD6f7+EQcoXpYElhjeIYOqjjK9JwnyTRZurmZVoZ5fmwAyVpBXhK3jaz6CPk+2EacO6pu3uP7tviSUSc0K804Mmumc5vEk4iP
# DATA QuFtBPDmDr/PMV8ZC2sRDllqKZM+ofL1QnoVVWcx4MKKupC5kyKllpplUeHyuctFuqL7E9TMYAj7yj/1or47W8YG0xHzHvMXyLx7
# DATA 1yDau8PE4o+pcxccZ0V07+6Fh1Wr9CLX+JSyum/ieC7A4eUHwEzVvqHfLF0mv4kQs+1mARcOihVxWkNatrUkNGbuUQXyO1svOHHD
# DATA +zK5dX/MAB/MT3gl9xFYVdVVF8hJEvYR2rfF5leOUz9V2XE7HVrDsv4SX/ceaTsNHYV0mWqEB/VYn5qKll+pWReoa06OAOC67jwI
# DATA eZQDW5OiGsDQpO7d5cyUbld23LBEBhV6n5TvNlXpdAmcM8ztPZfhWUPSYT602e9jcTpPTYxJnPsoXc3I0nQ8kdLA0XtLNrYZ3tKC
# DATA +bAx3jcHgvAelPJmXotPpWPsSk7R2NGH645OOPvGir3yG+d39Y939abfKSvJeaJlpqAIGA9unmhnvXBkT+wu2M3I+uPFwvX2jqDd
# DATA m3vDka4ZUMLFH7wE/fu+Fm9jeB9RtokRCbZlongSo037FHiKT0V464odzoEIKXVQate7ul5hdRdTqsOrl6aW09l4SX+467ceF6S0
# DATA 9IhT/bEsbCnLw2qKWROZdZiuJnx9HjrhJ7dKsU2W6xaH+xtX9nFRAeR3Avud7Z3RprIQw1NdPZhuTVcMNkcpldq3ca1/4yK8tkn0
# DATA TQr6suzBuCZfxbSrLNc17ZHVWuV5WQG2Xlc25AO+bCWp3bK44hJWd7XRF5LZ/+s5h3WRht/hGA/Uf2kPWh3X/9sc9Aat3/t/vyP/
# DATA 7xcSVdX5gMI55CIvdrqK7Y8KC1jozODu8/fm6rbc6/6t+6/ADnsFJvfbNd5gy/cr9Vrs+hN80JnUVjnLxV6H3XwZCisxmu9dI033
# DATA /oPMlJh0tZq9Id/bEnjiJJiOomDHOaJgWXs1rJGRj9AyREoRpP7cI0f8vKRChgp5c6hqGVwCP8rA9lHKj1zeTPMxUTIrnd3S8qnB
# DATA E1WYhS8DKSr6E1jc0vc0f9xkJ8X6LqxsVrlak5MMuSIAnSBwHgvl8XOY433q5Pv/8v6XXNtbFfL+e/jzLx9+8eEv3/+TUObm+9+8
# DATA /zu8wv79P2IhcF3JQ+DPrIN+uSuo5fJP+0ydeSbnUx9RZv7uwRlQrXGZAZUexwLkv3lgBpQ4Tdrpu+C8QmndFzt+QEQaIIEyafCc
# DATA +LO5SCiQpaArOPkmodUcFxiUA3NVnyUEJSd6ZiGumB40T9DxhjRzzvhw7ynHUfhnckYI7hwfJgdsCTZ9GpwulElmdhZ0urBb4o0O
# DATA ydJqKD88eBbw/f+l8Mr13Anrv/nwV0RSWMkdPmH59w9/RTXhP/wnePwPVH7+n+Clf+YjgyUF9IVYLBDpGAJaAsDc1J2yTEDBNOp3
# DATA kXCCxRQ+3D0I83/BwvO/QSJ//3dANQjLb7gsPpalB0qxCtNjvfv3/wRT+QV8/+u18BLJAIR1E1kg2M9zcF+UZ4TJdWdjK7D0To9y
# DATA t/kONvHdJtgjq7eb77DDuwZw7sblzyu5dKy5cmGM7wliWT3vvGModd2/CzUYD1MpWDEmbEAX59ESqJNJ1kM2JpzzvY/JsrS5ESwE
# DATA LMOv3v/zh78p2cV/W6mVnbtac+f6I9HxhxINq/DV7PkT8WZ6+sJNdmB806kxo/3b9/8AX3754S99/IMfgMxgdvfyrMcfe3EhNlUA
# DATA 8La08goAKha4thP6qCJh33jWsKX+xqe99muaKN8OwT/D3H/x/p//B3tv291Wdp0J5jN/xZXcKxdXBUCkpFKVoUJVsyRWFWOJ1JCU
# DATA q8oUggGJSxEuEEBwAVE0zbWcOJl0VjydpGc+9JpZPT1ZM19nrUrFThzbZf8F6S/ML5mzX845+7zcC5BSlXs6cadLxL3nnvez9z77
# DATA 5dnq/325xFojKcbkLki/sW/kkql5jb1RgqsnnoeItfScaPr+dWu/UAfgJrPP4mZ/fDoCin4Tj8TN4DDg5zQzB9PxqboSdfUn3fl0
# DATA yOSUuvCWOSXiK5JOqJyefSAwOM9lAdnLEWLkiD9nQvyTl/+k/v67l18naoZ/gelHfo5ZQGAn/ublL5OPB7NP5gd+AHe5nlKMgWJc
# DATA EZErkwgOWGSfXiOCgwZTu3Hj9pXOC28GGMBPKjYJi4BaINHhKmpND2eh2Ock9AGSl7V8ia9CZlwR+a2MU2sFP4qM8r8iQ/w5LxLl
# DATA VOEcKIlaKDoj6swkWKuihwnV6oZS6O7uS9Gr4xtRiTW1SzjTPvzmFLh8wCDhWy2Qh/a1LNTBsWvJCYQT3rjIGjrOepzfuIEvnagY
# DATA 7oiRSjADKwoe5p0WRLx4GNl3VZhYbwqHrqV3XvRIQhO4JVvuBtXAFmjR4uxQNfqHKSBvjCGaxim3onqpxadqC7oJXRTfOCMgFAaa
# DATA POdFh/ODms/GBZMLlAbSyr31t6EIo+irPDMOrSDZTBUHKQ72I6X8+anAJsNRLXAHcKROHpMjdy5VC+jdgmpCqTQy6v+Evf5TNZC/
# DATA AfFByXeh6KkefaXIyk+RD/3SmxIQX9VXr/5SHEV46FyNkN4Y2MXB0VmX42QZaEzumUHkai1GtQyKye4n6w1VKEb3hOD9lVpJIu2K
# DATA yKdlgcvUwXTaUvLjGw6zR+sF+lzMT2onFOtuMrOKcu+W8YLyXfzyq+jg1bhhrf4DyhW/SSDTFpBM9eC3L/9FyA1AowrHzrlkQD+L
# DATA 5o5OpSYi40NWCY7mg6LbOyjGw/mMndHTZhPdo/AtAF0WJbH8mofWDIQAhgUInAANKrC8AKYuNChEqt2h5ovFz9/h9v9ZEp3YX6TR
# DATA cekRFEs1DbztK2BikH9MHaW/ggxodJwu1Ti2CDprL8Yd7HPkRBGDJkiNTsLL08rijP56PA13efCxhm2I+iGUz7wiGk5FC4RbXdYx
# DATA J9e4o+G506VDPVABIIy+u5gqtM8kh65nnc4lDh8SGCOnADX8OTCHl/8IB01QUENzv4YbDR5LLcKUXmiIwSF1LMOZEAOz6bSDNZUV
# DATA Rde1pJ6rLy/fZ/5cjfoficG++p/U379csNIW0kl0WaJoaKdKcSvw1K86REyqOQVX0Xe1xWv8n2FZ4U6mlvXPSTNDh/YK3AbHJmUo
# DATA ofe0IcrEHF32yTblGv8L9l7JQ7+T3B8qiW1waI2goMEu0IWO2mIme886Q/SdUkamZ/UwibrD4fiUdID+xNX1VJrbfsf4pLLr6lrn
# DATA wrHl677bE2ke4YZDbwW+KHDLS7gzYVbGf8TT9s9wusqOnhbUwBOi7bS8EqzLuS9CkzvFuiN8KilhXJh32wVL6Hho9FN9hi7iy1r0
# DATA nuf9Gin33RW9fv36fegRro065/PeECl9n+8p7CU/0raN2XEPNBYc3UaOi5a6gvHE5QkGfIpzvVo8olAWwOOvnRTKoV70MBil6McV
# DATA WC9Wqghe/5tUYdynYNrfaktopEqpQ6N04Q/087ACJxHwd19TyWDzkcpT90+YCxU0kurILaGgKhNYLgMQVcqKSv1DwEwkVhxsBa4U
# DATA E9ZjT4sVNypgnvzE8W6LFvc7Zakp4Vhp2pr7rVuoJKilB8PxASVCoKtPiQcMMcglYae8mbgs42wvYpyurBKAY3GlK3EBEzatFuMM
# DATA a+AHlxbVfi9imi+w0P3dHwIzA2u3NDHy5NZcOYhyOeQyR3GBgHIJ4eTbzeBNvjdOFK3WPOJJQQUmaRUJsc3xw0uRz77J8NpZ71m1
# DATA z5AxiC5Xn9Wxp7+PXOSuuq2qpPaDW25YqOpctrD2Db1qGnQd8Evfk7Y5skmExpkWyfU/oCrItB31S9ZqXrFkhP8HocPmWZCPnXsF
# DATA R8V0qhUHR/FTqAdK9XgydnLoE4hErNavqM7P0c6/5XbQDrlue1pZ7k+cVk9G5i3m9unPjD69IXPx1Ij4IewuQ5EC3uvXTTSgtGYW
# DATA xclJcjBqHswBtaWk+iIvrUff1PyZMVdYPTFB1bF89hrCpi4BDck7tARQhNkrtoknKuwpbRRARcLvswXeu8SMds8KdaPZeKHud2tX
# DATA 9Dl0shn9Pvz/IPx71c//tnrn9p1/8//7lvz/9qa9UUGHUl1oKQeWYmQQ/1NwjANoE/KpusHaYG9Fp0ByHs9nVBZxRVQR8BnvDYvl
# DATA U78djidnr5/UbfBMdd78mvVmy0eS61Rv0yGI3IQ84z4DN2awzGJ/+BmOKLHlUM1Sh7/mI/zbTSEHB5nysowUo5xBYBUcdrxFd1GX
# DATA pmQtiwbDsDGKVOuhUso2MSov2xmQHvzDjG3IExjP3ZaY6T9RNEDHKijuDaujZMlDUF4ljwx5IJnX0kGrE1lP+oPes9FYCdaHpPNQ
# DATA sjPCzszGSXE8PjUbBYkcbhSUZufcEwogwx3Dtm/1MVme8FU9GU9odzoxiQzgiFNIOb7kXUYnwXHVD/RN27p/NinTkHlZiTLnz8Yy
# DATA WgXwFvlT9h75FzDkualO9MgoG8LC5D1hD/5vdVn4F9CwBQ2hCRDcVFy3tmhaH51OSMMd2Zhltz9mmuCIIaJkN9Bj3Hq9Xlfax6x9
# DATA FNwqSJ/9te92oa5jL3/nOldAnw1UrLqBzbo9BLCQXsN8IExePrnJbPK+LmzOmnUfric2toFxjsUEkWuG+hghzXuz5m5389H2g40a
# DATA IR3PuvDO+sxCwT9MVseKLZZD04NTG3+tSAvcvMd4t83Vr2V2zP+Gt9Qv1TyqKyndO3+FPja/BR3S78C+DMuirqG/VjMb3Ml/8+qn
# DATA ZH+H2/c/kx8iGux//eo/pi4QZJfnmq+qPNuOk0UKj9KW3Y8AB0qxIK2E4J9T1Kvyz+THMD1ra5ig8bm6a4Fal2dDPcArJsFN6Kfq
# DATA t58EJN6vltWlqgktDtURGHCnUK4bzSAe3APInoNORbjK5uoJantrXD4Ohc1ZBWCPHI1Bra6JTsEkLpAfsSFXgcj7affh1vfc/WR0
# DATA p6bIzsbHYRHz9sHmTsXb3e37Xv2lGtflCSRsO6RKX8Km+5XckmQjF5sy7khY0T+iXvIRnap33iEDR+nhucTA/l7td1Lu/AMO6RfJ
# DATA qz8nogYuudUDUscJvb//if139UTAR4rSob0ZFEi/Ag9e9Yhc3mqigburSoDwWvllAvk7jJNHbzIZnnVdakf/QFwWXuQddqovKVik
# DATA VZI3BOWIMeiQxgVZGqj8Pp3jTh2eb3d3HmxvPfxcnVX8pbbXxv297R3zYGv7o+2HD7c/ZTBVeQnl86GKHeHpsG06Vsaac+bFUUdN
# DATA pOkUk4hOPdFPiDp0nB0eEmRt8TIVMUkSFRFRiqeZuizN/SV5CaKrz6/Z3QB2BRBg9nUC0kvFhQzhuNXiisa1FwG9i80qTDlh89m3
# DATA drh6AgjBAdsij35/PlaiuIqq8sOhki6dljmGx1wp2F9RaD5AoO0O+hLEPYguCPVqYjeRYZHSAZPqJe9zM1y3M5M22hva6I3Qnctb
# DATA YcbQYHhmbWm9ifo+siLUtbRO5omqohmlVLLRFC4oufkkGGQBcNA1HgMA0EZ8RhyJLjoKcqxyestM2OuV6nCsW2IkK0HV6lVQt3om
# DATA K3cWU585T3W6hETznxSF/AeUANF1ULcNn2uBMdwlmZTv7I3DHyPOs+2knWm2w0I0DUxNMIcmhAhK0KaajzTWaz81FCj3IpDImGJ+
# DATA LiPPKaEMqcTXZI1IFGMCG8KvyYHamk2Qq6Dr/j+igyH6EqLojbEkochcpx7WwRmW/0oBpZnkLnyyn4K+YJcfGrdUxlzuHqtrob7F
# DATA mXhaIBUu1xGe2lxYzX0WyMD4Dh+qezbgXvC9mz5CK1rrJuWgoScUdKQ96eHi494UVQVN6CLaH9W0Uxcr2uVv5moWtJUafk/UZfl0
# DATA PO2b3+omsXjl/tbGU/ypVJ64pi5kHF/Diipx4M/IA54YxE+QI/wmwYVUggjHLYGo/uov0eT0L+UXUAMyZlUWtRr0HWP19DLVeXiw
# DATA F+CvP5nngPQKfx5Ne89ObBoVB1yobCkYr0jjpKkC7JWisWIwQLKbj57XQCXLybslQM0X+Rk/NVXHotJ6M9V5iEybpn9c+6CVv4AV
# DATA 2U+ezjpvZR/APrChNqpGjp6B1zfazRv/LpVkFNJl56DkrnGthBIEUlTzkUdX4QUB1kGSAFOeQkaTbgu6DzSkbbairuxo2HtWtLHK
# DATA CnsC1w//6EzIOhEyZld5K2yAXzlQu+pzkxpeXWxBBQ4o0Ur4gUTd+N9C53g0QNp6DeajvnRWOdKBeejAgZ86YBfiaDNMMAKuBBpy
# DATA ETlHDepoUPh7SYeCL0aEAybD8MDQxeGOB4NRP8XLgXivweCgBNxC6XdJEnbvW7QdwMylmBbUagLiq2dGKfLGt9Js/1bHf7LaufLY
# DATA OcICIojOaSwXrXOq6aI1Hae+5Ejfjae8siIFzjKi7VH68r8yBwEn9p8h/2WR9VegElCEiATbXyS6Fwld+eJeiFvPBqMXTrIi2m84
# DATA LLmJ8QXv4sl0/OKMjDh0mhxWU0++UAvfTg97/f5ZarWHhkLUPnjvmkiO22x0MpdEUHVEJWofBGXZTg8ac+gq3qr4xmQ4Iaso7ZyO
# DATA 1L4ZIwg7fbjiYrqBHDwfWWIyilETHh4TEkNCNqVro+6V/gvDM6Dm90XaLBcZjncHzBoF8OKatLweWjoHk3KS/XHtaXEDczhM0Qnh
# DATA afFWVtv/43uK4tbuZQEAqvDpofFwSk78R3EEXACaOnp0C5Ej6e/bHaKbMTuoulCgTLcq3K5HElZIUy2dkBGpqcA7AqgP8Awi1JIQ
# DATA 9pK8SihfIzGy7zi4oOKAcV9UZ5B0pOcpxVNTJfCI/9Y1neuawpxOboggoNQcUaig7Al9H3GbGqGUyhNKVSDXOEdtMFblIhZgz98y
# DATA fkJN3DTQQJY0/IcXnooG51GjEsKPLNw7Mkdm4ejEeaculp/+HkQj0JGAnPNzFIN/ARIvirpfo7Lk5/TkK5CJf4ceN18pqvQ36ulv
# DATA UHSa5hDpkxMFuSev4ki14CpOAUeoFjVvXv11Wg6paJLGAixUPRHKxeC2QYKVMW9YBgJsvG21ouZIqsd8T4LKTYYssfspr1OQpSpU
# DATA 8aNAZtg4dk9Wua/a6iAGsNHHBvnxMKN9k9OCYhPYfJBGDf4qP/8cIXdCelvPvGC0d++88055A5hO4EKuiOq9zg/bH+g4JrMeTD1a
# DATA cq4jq7YSnxWj7WBRTDc0eo7geeDlgdehus0pY9M5ztmTF0uQGAEfcnA6wt9W3YxCoD1T5z795YAT79u9hjYL2yG41+IHWnfnCWvM
# DATA VAgdDyeZOBiBx3oSuJbftWEPRfjBdDxCvQ7NqLr9ziinfBGR60uCdXie4JqiPjcTv6+vobAk6NEoNIia2PGVXBs2ZY/86dcvUuEc
# DATA g0uJkkewrNQXuHVAV2xuqY4bqLXcXUUcbYCYoe6zBh/bjeQewUL6hNrbqaf8iXz5nWTvOFcct5gletfBaerNZ8fj6UCdusHznMNn
# DATA R/kpdOoeX8ooJxZZbycAKzwbj8PMMUfayDoYlXUB9YHTwTNEEW67xwsXRNiCTHgqrXtd0DXflykyfmC82In9xlqHYH/1Va7sWkjX
# DATA J3MXVC3qrkbve44LUpTOiButrelcNdOidbtw4TXt8pdv0XIZnb/Zd8p3MLQCqtWHFCxb2Csg6IyCaR4axF+iHxZDN+WDRFCRimH+
# DATA UO36BoZSWz0fP0YBkAEv+ZE6HF5ItK3EnqA6B2mIMwXNHaV1Thmne6kpDngswnHkSafBoGaKBwJjTNqOewN2LBOhFq7XHLtE1KCo
# DATA Hit7TaY3UhtQoiEzB0oWmk7GQ/ZpxGdqARrozTFnJ1kHXlZqEHVsRwS7c5/T3GvlWj25ITSGYOAZHKILBaP8uO/R/XxXk0ks0PHa
# DATA RNIZkl8ZxkBjlfS2YxSfiOloglQqqLgGKNSqeO2QBzH2uGBCqwifClAM3c6+9ls/GI+HNYl4yH/ToHdntAqGcHDaOD3bsFVQqEHi
# DATA 3Up08/hZC52RlDyTT+CPGm0jaZHWAfbGJu1+QK/9fT7lLrTMYOyACx5xcSFkDegkEEMWoOGnRZzV1JX2Bm/rj3wx0JNmkPcHJwtk
# DATA ACvnLP0Jk4QGt908OxmmYf9qFRVg8tLm7AUcBnKlwHGju7dfIgsyJ1f46UTGEfgcwHQavUEOjlah4UnrhF0TVB2cqronueKV+gH4
# DATA hKCMKn8DU+HfgxFC3cpH5HKpOMU0P+0Nh4w2foO/HY7Hk4Pe4ReyPtBfd6c5zaJjtDW6ayvukANfTb+xqSjPJhiVKts2rAQOFTCd
# DATA GiUAdgrxNVVbQK61lzfM/B/qguZrgeRFzFyyTFtwjUN1tSoFGmwXUgR8UuhKBvAPf21dqey6OHcD9AOIdB1TtNlPjOUJJhrosxZ1
# DATA kNgPx/P+0bCH6KTps0MgBNmSrmE/J9Au1OEDLpQBe/stmoD/Idl7uFsyKLXU42nfGGDYkrmEsdQanvTWXHpK7BdmRiDTQjHLe2iP
# DATA g5tBvzdUX77eDPyE/IrAcvGncEuHa7w/fu00Zbrkmsugz7vq3SMdXWH6acZfc86TGZ9zmLLK+cB2EelIDHzxuP93tO5/SWBROOJP
# DATA 9vYe7wIUDvzRwPH/HC1vCHMibTRfeog6enOA8f/n6GT1MxNLVD55JRB8MNYll3e51QVtyVdso/q6am2/Cu1QX776C7/baKdDUino
# DATA GfysGbJqNjb98PUAkR3ymLLo3blzm0WAF9PeWbQRSatJFpe/FzS1SYW5tXdtcxqQ2e7EdulGJjOFWAdcMr+0XjNsCz/Rw9jdePjR
# DATA 7t7G+sMu7rju4+2dPS2tcZWyG3TGIi3Wwk7rebcPZN4P55U3bn3WtOzmDecTteg7XERLac4ZrexoeKTRRdVve7lj4bUgzIkYkg95
# DATA dJxNSfbv3mSAKwHyt93BdbvPLnwcDKwOrVu3l3Mf+q9k7H3118n64826c7IAGIiRgr5MPlNNBs5lFhuInctcL5HY1oAZqdpTeLuH
# DATA QSxrIqL+2/mLVXph3RP+mdGchHOCoYS/ltSVKSHR112PB/AA3d0BQ3t39VIDsP1XHy7TxyiVNzHXxXFvShaZBX5M7MYY80lCWc25
# DATA I0XcSKBW8qXxyYjIho5xxL6Q7pfXV3hR2t7qrcCBAwu8r+wlzw6ghbZSOhjjIUxGzfhyOO4advQk1zKSo3XaWMIfzPjWR6dyxYsi
# DATA s04lYgJkpU+mmEJjP1Vj31/tXK4vQWtylmGtHtAww7p4JcmjBQgXl8zceAI1ma68XjEnVQMUEgAtkDst++EXHWcyqjtlxKzFcsZ/
# DATA tkhocUNPpU9TM3n59yh6/CV6X34JtulfYHEKIyeHMe1vA0i6X+On9JwF1y/54a8MtBxNiXflUg/RBgIvaZlSPQv2ntY2s+HeWYxw
# DATA 7ojtsRD0cIr+H4w6/zM5NeSbjDhy1lmf/IMECwBiP58Izz56QM6FfOIaDoDwglz39D0krh9Ma3gtXh2/A77KFM9UyEQQ6naOmhi8
# DATA 9VMEAAKYa00jUrGWvOGkaurUE/VfcP+n7d+yd3VX60Ia5VZyfoHpL+E2ZX6SgqWV7INycXIM0OMt9QdpAxAtlgbC3aIf2YXANq+4
# DATA ILuCRS1+DYvfRmTyIJZgrLDri8TVoq7nerhAzCQjmvVNyF/MnJaFZK7jVBZUMTiKjeFa2687Jq1BMWdivKBqVBZBFR/xCqSeoTJs
# DATA Wajs3A5cBIaToDeqixW9KeuRBvuHTz/EjrWDqklgXIeOtd2dQH4NR0fqb7DI8JXB5QrX4pSdU0uFMgOu0LnpvMOW9WlLo4ltpYun
# DATA hlESWmlXFa2OlVdCYKF6WmlVlt1y0PxYpTO8D8XISurZsPcZ04p1u1GLgJnKjDNEcOU6gDBsUydZewFl8Pw0yA+mGuCeRrPoukH1
# DATA 8jW81LJpN5rBkKonXUEIjqZ5cVzTEBOm93VfRqtXWE/9tTIALuRA3SU623b1iXq641Xi6OBImm5HXgsMQUwhsHwP7ZfobYhowoNR
# DATA s8hnnP2nlnLeKLJ6uDBX6PsUcVWk7KngoIYXzrm2KBhnRNc8jiUc8zh9Y1IAg1crucGmpjlHLJAJwbhdtUduPu9Nbw4HBxbv/aYS
# DATA FNLlA5P+L6NVMUIAAbX/jOJO/oGCQQ0qTam73t7DXSU9/ReptiFh6Rd455Jy2Ffa5Vj99z9KeEicY23HOCdfzBY7YoLGiXwvicva
# DATA M6lO+2E+hXTAqgzPf6t0apC9az9MvlgIGFUwug0HP8r7XbNd9nkTVC9otb+KNxhii7gBRFLfm5rq8oZ0xhzsl9WOHG5kO11Udymy
# DATA vavGCLhrYm92RM5liBYSE+VUHE6oGbp7Xkp2s6Jdbv4P0IhwkxZqih8YnCb24jWKS72DeF5NyKP/nfHuhQuzfblPFXY8t2CoAdmB
# DATA LMlVqLuNE06+ZOTXf/F90TDy8S9Q1fs1BGjoa82vKkPE+EjfI080192WowBK5tpJpfnizJ6CRfR731DRTrSK/VsEI+ZYTM28Zd52
# DATA 6mrft8jMOuqo+BrxOnvOmCVmZTTvCyBzy2kwhaTZ2PvpLvfA3eKORfkRDtam0RFb/UEOViIUe6r3O6sYzYfcbBb4ixJKLvaSzsKl
# DATA Im1N4A/a0H7m7BW40QIL4IiR+Pby0Q6dleN+SS9X1WNxXDhzrBHO1JSGb8vttixEY+F1jCpEsd6NYJV1+ZJIv5/3H8MGxe+AD3gl
# DATA yMqvNpYrhELp/QWeE/VESC2Do0sLcCWrtiPdTxkIznNU1akV/meyoHk6CYSoRqSEUNPx9TKs+5eMne+C2AUGJ2tYiow8NmD/jRYC
# DATA 8HNHPwsl2aPFrqC3N6g27UghJEzvBdYT3E+8kPowMOMy/inYtJe1pbR7r++sglI8b2n8y95L9MGUglONnPWb4Imy4KYiLlTCFQp8
# DATA Nw3aRaCkFnqN+LK5ZmRX47HAATj6vzdl34FuLNpoplZWelRrWK6gYHGdrXWiVscf3Kyrk1VvJZIwS98Bcb01PiSqxpxx1GMGnnZg
# DATA 36svvTiuM0rJSni6FJTZdN/rZhRNSm9L0Qg1PaCtjze3PuturT/a6H6yvvtJFkZgRLapQ+0Ray5Szq1omD/rHZ5daia1gak7O5yU
# DATA AHWEltOohks8NEItdajOHbvS5CyKEw4irhRnwYgrP/LhS+9Sdw/YBGMUMCt59XcmChUMjU5xo1H/CkURqUTXmnU/HINzOaIy/5co
# DATA HP+Z9GaoWExHI2lsgI4RM26vXWQ6/2/TuqkYvR/w7kLm8qKArdhIdk0h2ukg1di2t45vy6p8l4ntMGbKgBBFntU9EhNRjOLFHrft
# DATA 4muMk5yAXXtTfeawEg/oHB7tm5IdOVOw9/R0kY9wFiqjiAEv1kahlOmxb+LeDYqiaxAqN7JysXgAU9VDzWVV8C7WrgSXm/ns8CbW
# DATA ehMqavZvrq5G6nfItm2j1NN8IFHasC2HYZFu2sYCFl2AtO4ezFF6R8iwtVvv3ns6uoRiKxJnit5llEiVs0aRzxVSoGiEqXrB9I4O
# DATA XGUfvesQa7OILtfMJAkY2kP0xKxaFmexoXzjND9gmGND47cfbHTX7ysS/3h975MFvgzYZmApDJVvzh6Gj7hjNiAoyrndxmAvlHch
# DATA vlPcWYOysaBNpkkikHehUFQnQ6ClWOny+nnugh+xYRqS0aVkx+mHug70Do8LnmSsF7chqmPfsfEDaXHM5U4013n60c721l53Y+tB
# DATA 98H2o/XNLVA2St8IMfLH61sbD20x/caqP8B6D9dcB5dDPfQmkYK7AFxDEccF/g+dzKGt0IJ3adODDl0F2J/AJynYy2vtZR0T3Dnb
# DATA T3effNh9/OTDh5v39VTohjCgNgSdCGXKsrC1/RHFN5h52XeNXqjqHyHZQ9XPae953ohAfpvItxUhqAZ7NbJxhMdHdN9wQW11lNeR
# DATA NuHoyTtMWzqqee6LbeO4Vk56ShY68OfrhKK5f/fWHZ+MJxGHwDpSlIUOa6DdLZMBI7JjVtF/171Ssv9S70qbW6LSizA6Wrc5f7im
# DATA Z6HGylFpleqtLq1o0Q2OT0d532kwFqAktWbuF/X4Mcnqji21k4mDsAB968okLEaAOitXoFLfJpk4j1CzVgUtu3CXmrdZQEIfafzf
# DATA 0oWPl4Yw1xLqg2tHDjY2j4tABmutvH4bixfqm+BsLrEy7Zd1koOY2NWos48eTfgrw61E38dirbjUSqCq1uScAkZ1DzDulwOMBWTa
# DATA A+MhKZiFl3mCWKiIN+Y6efuQZ1O/K3iS8TwsO6EkWJkvqB7ya2sn0k2JjLVG2UlloIMYdlMttvXms3HqB/u+vjeMrLc0jEimGeVh
# DATA 2YLGJ8wLJcKK9diWCSlCHlbqns4Nt3WPrxyfEUQffeUmc//FvbKbk4bC8BRFqXXn07sV5eg2/lfceNqOkV8xAg6ko39Q+gZvlbbv
# DATA uxLCH+XT2eAIaCpv8nbNoXfyMGQLtq0hD5XN7Ip9VbTTOkOXlFJZS0gy6y/onKpS12xZzWPEKdROI2EP1S68r6tsB41gtCKaGNrc
# DATA Uc9TG5uuHoPUjiN1K5sUpIb+xMRIdeZVqPtILnw3bvCnHtnCmZBO4zLYuJYezYfDw2NwAprkJ3CmJtPBc0Xg8GdWGhUb8ThRfzlR
# DATA k0v7lvvO7+Tw2i0D9IwhZ9InIZikqYhBXMzvKiwXU5L8zXrW6lQiDnA5NH8hEOHsjNsu5dcZASxg2KGnpCcIn64Zknt15uwGFZ9c
# DATA UUZYVNHVxIWy2YvdhMsEAbmMHQvHxb2sDmC2X/oX5iXGeq29RP8jLq3Uqo3hoAeuKZRb9RBAI+BTX6D+xPPMFE3oH9lKPHtdXOam
# DATA il2pW/fpamL3klawuHC+eDEqRffvJA8RD47SecwLgFqBTKPEJ4pkMj9QI0qe7DxMCDOeMskyrBth9KoZnuZF0VxOK0Xh+s9yEECH
# DATA lKF0xCSANy955Jdi1vBnCyCTSyELy8zuXK2X4WnUnyjeIumj3BG6LvT60eb0jUdb65+ufx8UqaAfU1NH8UMxvRMui24kc1BhFWVY
# DATA ckRlW51HhEC65u9LO17zl9W+12GhjuetsNSRilQDl9LYlLZctF89hz5F9XqBfIO22SURr2Nw14blmUpLkK+jBNZ8lJW49vu03H7Q
# DATA Cfm1VxsyEnBNN6BtjO9hO/YdyCuJuDYWhweN5uqED6YWLYmFYoLfezFjmEvFuc+YDlhAJlMPeKFQmA94h5jHDZMFxoEcGYz6+QtC
# DATA HMli86yHejpVNMHC8XgO5jJtONnJPMwhCaAlsYcWwu1QQkKGSHD6YgaZ4lWEkdjhbwf9I1bMYFZTekPOF5UXvD/09DvIG0usKvNO
# DATA OVYMD9OrSdGGRikHUzWYqTO3OUMhVn6X+YBocfQe3+lKB+AZ6CkS+eOeOyjJav2N0NFlLmomezmh4I0TwhlwwnTR8T6aAbBG0vfe
# DATA IosGTTXcwvltJ5ZnuYiRZd5wAd4TxH1NDBLTYd5Qh3SaS9Cmfj4pzI+D+WDYZ6wrdb1AtQp461UAmd6o7aeNPidJ4GmiCBWqEl3D
# DATA UQd6gxJCu7lkvAkKuG3ZbEWlN2Livf5ZFcgS41XmHA+lA9pqZBcoh53hrJ/7kNUsf5Efzme9gyFiZW2m0cRm4A5PmGC4s0xLzYna
# DATA ebAy0D5NNlomGhPShiOBAkuEcbwsMUNQZkkydXIljalBFQjzjNi0cE01oZgOsk6pdhmPByjLeD5r315dZRU1pYIUH+6aPzfcnI+X
# DATA cdGVTprkoishcJKXvyL3j4aO+X/106gPuAXQ+aUGK6W8TOxd/k+oyAE/9F+ro4554fC6yJRPyZNAGGUiJI7PLE9sQFSPoic7dA+H
# DATA QzfMaSWhzrzfgGrpRs7BlVk0twzXx3cUEUi3DuKN+1lkv0bi72TSFnUwYVU7ttterB42ayP1UhNZli3Nw5c0sEi+LKCvON4UQ91e
# DATA n0tfjfNOT+gEKi4o6WTqmmwk0Rr2MZ80jsNnZB/SiChe38ndw9/dNIiCmJO4aNJ68VhiOfAk09fMmqvgSjNHOSTAN12UyeA+YwK/
# DATA rNcBVRCB5uVhMHaqTYwT88GgepvzETq8nwwKuNV1x1+0F0HFu7INVVMXALyMuet1wmLx1nX/TijfEZHtSEooceqk531mk0TZri4U
# DATA kNzobksc2i45iEhv5HRB0hpzJbULu6hDXp4qBa3iiIFbLmhShI86J00HO5RwX26PHLSzpR2NozKKI+4hGhOeQrcJmduLByA0sowZ
# DATA 90V+JjMmXZKQ2zQ8IhzezOMyoG8MsaCtBjoK8Z/R2xNY1n9wLAff/Gm1eoYAwZoPqETKdgGtuUC1plU3cK3tk4Vlg8SC3J1OTjBE
# DATA tvjZoqxgzQRcUV9+hWgQ2jVUu+1C1kYT9uFYba58YByB6jK0xfU0wy6wMRDVlWTi8gipn6mc7R9N0Cd3J72BZpGBcQjZnH1YJ1Rm
# DATA KuygzC4ycHjqKBIHbULcktzf5ctuk32zQEaph/2ITg78HyX7vsFEyTWedqJJzkW1rBNRepA7wowV4Od6ylveCtQTOQccm4scXjzO
# DATA miIQUn2h5lSWhJQ6ssRFcNFZ/rBr111SLRgg7cgsO5tVNGLUElGmqHuFMlXdSHk2kafDELKSW5kGhL+m7/txAhCKTVHxj8UiLfxh
# DATA 1yJQ11RTgLaSLZgaK3+R3VHKXXXX/+CyVb1eHUYadesJlEpu2JUjbnY4a4IUB8ub9ilarCRV78mZwYgrBkGvQA6m/6/4Knodq1vs
# DATA MFeE12NWscFppZC2kToyvIsB3HIZfbS7mY8bfBHFcWflrDmiIZlplaGvswo2BjZWip1PARviQwd1zP3MeAeUw7FTTf5IjT7Om1i/
# DATA XLRaSp5O0VeinyUG1bK5MbWgYwf/uMJUuZ++3mTput7YdC0+Z1Xidhlu+5LK0oh8YYIo29oFvBW9LTPmOwRt4w1Y34kd7SDmokIb
# DATA B6qnsTr5h867SqWt+hpjMbDUTRt8iWV6/d5kxij7XlhmaSqxZbQNpXnNHV2tSW7O6SnxR02wJ4mLY2Qnlq5CG4wnppRBfZZzcL55
# DATA kL8ux0eUdSd7U8tI2g1X1wHFZqmTvChyAQ62W6jFSrNFEFZazxV4TC/PtZbVixlpaHm1GEJUBVoxV6AzgqrPLaIiXUxaExEVSyrd
# DATA gpq6w97ZeI6R244QErLJJWlJwCpLpZLoXQqWdGW5ZeQbxYfq+w38U3ERcdt2VLTuJdxkUjZsaKlUyq8JMc4GtfNStD57TFvRrB7e
# DATA gsQSGniYfgbzL4AFzZZy1noziJuo0vR6psjdI32fWsbllbw46wxT+Kg3kdenRUkTMp1l93k+HRydYXw8k6LWMqosvumaZet43qYx
# DATA VZejAm6FW7qnZGSk17YzkglkFUp/y52vGe6s8XyiXXESOXp16lzV8THSkooMwk5AlcvY1INaerM3GdyE7Eg3KXdHSl4G0Abti5sa
# DATA EXQCWGcUMTAcHDSn+Z8oEXnWRDNil97WvHfIsj9RMz5U7851JqB+3utzCiuc2pOxmojxaHBYA13/2i3CWDw9htRNQYH3zOdCXebr
# DATA TsAaxx1uwj/k/6YtXm9noMpQrE7NXBG5Z7NNObYyrtxpPEdK7gli1QI3DjXB8Y8Oxv0zN12P7ikq8Wprq7fuJDcS/EfNVnmCKC+5
# DATA GtQrkLEib3XKV2oNDm9V6X1bknftoHg4VsdnHVy3wKBVR3SQioRSpDayGiZUFIJ+Dy16X5rk0eSWTSg/X7/66ctfE3rLV5gM+uXv
# DATA MPL+F6BEjNxJvDVgHsT7FBVSTbA/Vmm4KKUYwYIpqX2ah8nW0WlNMUZVKoHU2WmRPHmy+aDpi441Su+CnmyQaRfbP+Sgqjurd7Iq
# DATA srD85osPura9i8Osiymvu1OhhoGPfWmuV9ggITySxTDPJ7VbzCjjWl9OCkGoCL/1gHkIv0freXk1f/Lyn9Tff/fyazYBQ6YFwuoL
# DATA s3zHoBd+bVJX6mx9ZK59DbPvNSHnLDYN/K8Wd+gXr/4KACT85Jowupi9PuR05XKXsUJ/a4LXoJgAOBa6EdjE9uiToOgrKQQoeAO0
# DATA 5KmnNcfPmmRKwz8ddTU+AYWqDbaKVKx7mUY6bqqvrsJMm2Ooog2yZBVgs2oQMxfmemvIE9XQzCFutkmOOi2Qg6pS+HdzffpsDtvn
# DATA Mb6pCfm23e32x4fdbia+bILPZY8/qaWmZyk4dozBo6a9r41axqal89pJrwXtsiBGo34NRkdjAwsba1DdMimOH2Dr2o9xkwGnV2Jc
# DATA X1pG499aScXpLsorfCn1Y7nYabmyWiWBNYzUaetdNiqpunK4LTZOqGe27rKcMkvUhV4/2b2yMpyQhYthbToCuEumvwJ9ic3HJ/PZ
# DATA XN1kz7rqiA/nxeB53n02Hc8ntfjH8U7pUmo4vUPcfClpAWZqTQF2V4ly7dTJgJIuWT/4hFU2cQROV5Vt8Gjh7s94I0UtTCS2eOpd
# DATA j6noUCsrUUPRaoeqr924HdjAjQFeiGx6B6APqWeFYhNT5sTXxLoBYrwN4GE/NS6L/0DpopY5NHo0drHcax5pAyanCQdIIESkKzOi
# DATA cZM5MT5netwcZwgJGslxxu0lgjIk1EgFe9GdlJhmA/Dt5jx3+And6t0x8G9aBP7Bl33+ZSMe+YFBeZO/yXEQf8vsSWHSOxDi/Ln3
# DATA M+DZai00UCQfni3mIgWVsyoK0NTkX5J8yQoE+Zc5CEmbenQ4mg0dEcRxR/D4JV3riHCPgcWNC7p4obYQnSMpBXstVRIXnO06FNnu
# DATA 3t/ZWN9Lfkw/dh58uqP/3tr+aPvhw+1P65T62jZDd7uiedTHBmyrakSnKV7toAVXgMXRNI/gRQ3+U+cnD7fvf6+78Zl7bXClnUig
# DATA NO05vKH15ydKXpOKqUVbUKuY6kk+KiBGoVccDgZt9jQGS+ho1r6VgQChFraLTqXdLu7+bhd2b7ebWg/tYvBsND/BBYc/e8Pm7ubH
# DATA exs7j+qJ/f3Jk8fSu5Ce0z81qqCeDHsnB/1ecqPbSsjpdTCr6culI6iSRCPlypq8Tpg7xvfyM7pKRG5VJD7vnikuerLxYjATrgIe
# DATA oHNOlRl0n/sc2oH7nFvyxPBMB5S+/Ht71TCXSXPvCLx1om6nC1xNEV5UQp4JaKbfARiTomZ/8G//+z3+76Q3/dGBokGTs2+ujVX1
# DATA v7t37uC/6n/ev7dv33nnrn7Gz9955+7dP0hWv40JmINTvmryX+n6f+fazXkxvXkwGN3MR8+TyZni8KPbK9evX9/Je31FO3B7pAWC
# DATA CSKaDoZMoBanSGbHSpp+dhwLU1Tlm6qWFeaX+k6nf4N5FCgWUL/+TD99ls9Ql8I/AY9tODjQP4Gj6L/HxQr6TMGlXBXRbBluXbrI
# DATA 1DSmKLb+E9rUf0vVjvfM6aurtTVP54M+9YGJr+4DKhkUxxj3+opJHQ7VgBLjFkCaEKNmMFdfNWjWySj5BaKvFe/hBMSqiQlEYwz6
# DATA 6kVbxNqQBxUKExzIZ0NCVqSXsq8op6cyQxfwtGLWH4yag6I3m53VQj9PdwTpI/JlTkQIoap2OoBAEJLyxyNMjN6jDDYn+vtW4sro
# DATA 3CVe+ib/W6NhI7+jkRPXGowm85l+aaZ3a6zNyr6KHZRs+h1r2nloFPFFb7pcvAZ3V7y1KwloAqYvEG9Pimdq+tVxUFu+nozyU9XG
# DATA wvmBhk396o8fIuLtPTg4eFyOKKAPdZ0QRGkHsz4Z2B52u4PRYNbtcs9IUT/+Qm2E1MFGsoYHUp2YiFboqxOj0CwOj5U0oP18z8kC
# DATA YqBKLoyK1YbAgh22CSfe/oI1OgXvIPylJm96Rn8eTXvPYDNEHV+9OXqinvXsHKDsOp7PxBlQ823q1jWn8fG02xpIBk1YtvdmoGu3
# DATA 3mmuqv+3BoMdQqw1lIEfrdZaerFMj3fyk/GMaV2htTsUoUNL20uw4mR395NkNh/ByOAwQIlUBvENj5q4lvgXLiitYHOqZL3BBFOH
# DATA 8Eq7X/E+RA/OzxofjaenvWk/7zceT8fgNJvY5ZRv1V/wzs7ABc2dTV24xARxAqkLt0NLGb7EAQXR3Z4/eewMEAyqzsCIwg7tagZP
# DATA 9A2AYyiccDSEpRbzAn7GEwyqFsHRN9kd78YNOY9Obla7GO5e4LL76fpc9XA6+BFjUYCy+cNcXaynSNPs5/bS15sBxKvvL45GrFLE
# DATA TP6o5h9odlmHj5EuwrTQmoi7Fr7Nmlw2i4/jPsQPj2aNPU6w4U7Ui8bp6SnE/pw0TKuU4ca2GM6s47aheEiuKDRsqynEJdduC4wk
# DATA OKkfb+yxZX0tW8LTW22UcIftiN0D8wMWXNw6MIFt+I8h221Dvh3QodAehtdnsa/pmo4MQdtH7ywykGp0AAZzccyTt29p46SwUZaZ
# DATA KCEbCFeUJe8n/reLLIc+8QIRTvdGkZaxutROn+UljorMloWdVfck5gZ/KYOh8YMkCSJq6auyGLvHSdbo7S+vZqBxd259t568vXoL
# DATA /nMb/nPngjBsecO+l9yKNy3NeoqG6A+y0tUPsCEWLQxu5uSoNxjm/RZyjEQ7gNtBZDJ4M7IQtai9sp7s0eaNWS8rJu/3Pivqk1GO
# DATA umSemHtgQgbnmRNV9DB5vL27B7sCPWb9qFbonLrdnUwoTM4a5oQCBd/UkxriVRypjT7LHL+SYj6EQ9yfNfWNBdEvvarrUACe/Ui1
# DATA 3pzPDmNqsdLKBsUYCGtvRpU1GU2jlv4AWO9bq6ut1VUvaIbqas5+BFapeOihaY7L6lrpm3a0w3y++IteoUvU/NJN2+fM9pe7qjr9
# DATA A2FjHj3Pp0oOLcAHvviTea8PMt141kPlcRsAeXqDEdmgjGs83PwcFk/ABHjtJG8KLY4KQBe+y0zVrM6HQ0xXVJum++uNH/QaP1pt
# DATA fLfb6Jzfrt++e6G+8eLmS+VTEnn745yY9dFghtJ732Z+SmgevI05zdWHGDC3ooNv5kX3pDdBAYXuRCCgrN/f2/z+BhpA1M1L3Z3A
# DATA gSx9sLm7/uHDjQcohw1O1H0SHz/cfLS5R0/zFxOwK8LTjc8eb+7Q0/Goe0w5cm0VJmutnTt2ZTLp1GzvFs7I6IvR+HSk9QKJronM
# DATA XdDTOrQDHvKgA7ZNAjfuYgFCOlzN6l4J+Kw7m/aOjgaHuoxc1tXkvTY1AX98d3X1nbXvfvfW23feubP63e+u6VsLlsIeRAotGt3m
# DATA CD23E+6F2rtzuMEWZhHBR/7ZGcpmkZF1YffOuroYDSIdjel5mjXnk4mShS0Kn67P3FC2trs7G7uK+qq1fLD+Ofzz6cbG9+DfR9tb
# DATA e5/AH59vrO/Iy0rZQhWqtfEU4gyw+cR2i/zHelM4dAjj0Al6BFwAG5JmfDN62897ph4DvgCfJQf54RgAQExBeQw4tQ7tuH2YyX29
# DATA JTsduVvtY+yQ2d3W2OE3vr3V/WT74QOo/6xI9Bm4h/bI53Rcga/1WUNubnCAdp+fWjpiCRR5VxgahZ/jakv0nh/k07FioL1RkUCo
# DATA Nx5Yhu+RpKKZbLw47s0LDP44PKSEESfqd0INJHzAm84FFzbz+22/UXPg1GyuBakZaJ5xT1kKo8nHRTw4EBfGFKqIPaBmG3TOXGRu
# DATA 3iLX5B7xfA/9JdvRc0uTDpXafXPPglUlR/PZHJdqBNbCIkEHbKtXktfr2Fa11kDodsUeelKAxxql8VQCTfIjtbj3lLw8U9d66uJJ
# DATA 7yxRrY6IF/SGiLOSFBMQ+DXt6D1Dt+QVhxWfW7bVYq95vcVbvAaGtq/DBdbKGXQe6FVKmQgtDeLH2rJzSxG7xtqtxu21vVu3W29/
# DATA V/3fDwLYmpR7+hBW80MIfVbtMQl33u1qwtEyEwveM8jCNoE+jnrDXeDrCD8G4irmhgcHvxry+ywLgPVSYRIEX3wzEkUKGQs3jXEu
# DATA 0j73u71ZGohp+/rtOsG2+3MnvhXZnQcIU2Rb4GepzB85F8S0DWEWNS6VJQ21ps+HENWMszb+IfkuFMe9/vgUop4LMQxbzWXI9wQ0
# DATA O4fjYUucBRa5UOvKIGCkfRZuFvo7JXVhusm6jpuHWOKa7TX5X+DPJ2rhQO9UE0PRmj47wMf6CZaUQ/WKF4Ut6iKl6L5p1sfzGWT6
# DATA cu8LWuHNpfd1LeT/SaN0xGSoPRItXK3RNn2zakgvPY7N1mxnzW1B99Q9DXQNydycAdDHd1G2Ubd9KgG/bt9aps+PdV+NPtYRVaWY
# DATA ykFp6k8UVac5J+d2SScfJRoinKLAVBAsVbxnW+Mk3MJSsyszSgqp34FoKtdqW1lWOMR11XtNPLImIuQKdapG3lR/7jfWOv4+qbw2
# DATA rN2t370D9wbVXLbMwkjsAFLjan1fLymOwUwEO4J0xpyILvSa5gkMlyfFKnDfYcDz/CC8vtUNZzO+lpi/lW9iYJsZ9fM+j+Y7yX2z
# DATA NIkSitRmmaGKUnswJvlzNYbT45zqP0HNDXLgHuDOgbMWSDB8Icf7I1GiQT7so5TpXNnswQnJiks5kJrq0Vp+WY8xsDLO1TFEkVHv
# DATA qVcOSeI3el7IiqC3GfjfglSj3yIEv3/fxsnHS6vBk4+y73XMPXdNcihTrywSmO1s3WpyBs9GyI7OCzWztBNc1UbhZKcvyB8GUQLN
# DATA 4YkycQQEvpAbCjie7WH0ow4SLd0tG5CmyU8XGq31JgPn6q3JpHqutbo11D5BsCxE3qCZ+ebBWUPvHYzTcWgCiGQmgLB3lINhzJoJ
# DATA JHiRNX3K4AxjJXWylVqYFxqKWha1B7vEY2gcJj4LcJnU0dKxVwXqmVFeBPsOWnb2O5TZpY5zaXn0+OioyIWafLWerJEXhFupxvRb
# DATA OFcfUI1trTmknwgS9oco3Jk3VL3L2FDGjQNZ4SsC6t1P8Zebt9t5gZsbvwiDY6CgVeEg0hRkllmOquL0s/OBRj5Wlzk0ROMK3SNt
# DATA oH7YSxAwNFH37sG4n3qxpeBuzojH+9ybThhmHaqcMoJp9M1E5f1+MCdjSc6iGDWN4a0FQidCH0wmcS+oNx+Bl2st1o/sHs2FvrvA
# DATA D2dFQabAEggLgEvi9vlACcVf+KzQmRDopqjm/VgtZeoU7U6ph01rZDm/qPda0L14pRtYBd9BQemdg3GKdRoY3uGg+rN/U4Na1pAc
# DATA 5zy4lj6tvHFb1IcLh2JgEQ2UyFiRVpeMAZvkXzqfTeazsgznZfZk8oYxXUZtAKzBAdiSVT0HY/Cmgdp4kLZsO9K4omvj4XNt+DNl
# DATA GSOGkMkLhrhE538NRldPfACZwZH4Xg4KXaBHZzXxVvECqD9bRqWqxqVu8AnYCc7gIuNMgI6mLJqHx6pDNUFkRdd4O7XBV4LGT0+6
# DATA xttBSr6imMORwP4u3G0I2/r+k9297vrjze7e9vc2toC47gBi/CGsC1gkyDycmBTdWkXcdqp6tL7zgw/Xt7pPdjd2IFkvavBYZ9rr
# DATA K+FJ1WBcekQiYSPGx6t7vL67++n2zgNZnf4E+iQmxzgV8E/DMkBCMzwD+3ITi5pjweoJ/ae807VMaxdslUf+CjIB4CF0qSLiC3j1
# DATA LzCg3CrAooxrwKJEgz4BeBrLnvfTgSdpyMsIbEMr/7Tb2vWcvuhihVbwofqzxWpg+pzK2xsVnheoR4wotdsAxuqKCfreLTYx9g9Z
# DATA L2YYtShsdbJUFiws7FuRVbMpbKMiqnfSOwNDbV2qdl3rS2Ry+KHVd2o3bH0nU3cLuJb5Vl8KG3JXl2Q88aCu+yRk/xAvxFQm5S8N
# DATA pagvLbqQqTJbmvcKSoBTSVB+ZOnvD46OcoTuoxvBPWx0rOYMeImSeD1ujP76zGzPU+4KHgue+1RPvnqo/5RxVq3ocC+yIBjVHYYb
# DATA k6p9x+sJOHCUupFjdbipbJe9A+4LFBAOkfcwa1uyyOnc7aHWPWobCpNomtb0opRBS7B2y5bpRKTUe5g0/EM9wY36CHNk+jv3Qiv1
# DATA wK50xIJCKzm3QsYFSIe9/pl6qG6wGGw837+uF+Q65VSba7gRKK51u5QR51CJJ/Tpgs9AUafY9qzg5qn72UUqu4jKG/QKZLJBGXhU
# DATA FS1j+Pez88JxwboW0bDH01z14NnxzNjNJUdU93USnpvJDlo+ErsMbnxRf3rWVUKPH9yRPlCrp56bCFEyzBMZDI+Oi/lgYn/OFGGF
# DATA MZNTZ3pfuhajMX92rA4JdO0D3OmJ+gDYHNoXzkBh7XfrPmzQYfl4IbhQdIalD1DMs3YYVNgdVIrygusHNI34y2agQsgUXnd5UUNi
# DATA ADZQSmXGZKJzT5uxI2SxnK5b9NJqWmtdaiPIpNFLXam7lSdBlQgPdFgtRQ6qYVrm7s14a99J1q1vEthXlPw7HCt2yzqmxID0kAc6
# DATA OhIDgM3ocADI8wjNnxwoAbU/PKM7YDPakBOr//pTHJ9mfe3V3ItfVzGv8qN8n8dL2myIgx/A/p7mcP4m5pzPxnY+okAPsNWNFSTt
# DATA aJ4QjolS2S7fdV21PTOVlcdc5hazbn3bV2xIsRUzbCQ7ml87kGmxvVfCJPUA+Ix3ouySZeEIexTcO8LgWBnKLI6aKuWGu5+s33r7
# DATA 7u6TR7vo10LZ9DgMolkc99TL2sRDKz7OX/QHz+B4oponQeYxoVSs6vfTUUrmIJSAUR8vbm7PhuODWnqDSX+WuTyUKHKfuRhP03Xe
# DATA Qtc7wOokZ5SFzHMqpt3anDL0EApYruOvxUJG15uizprMX/cSMd2oVyqw6bl6DNZ3Fr2YTynJj47puI+HKo3CElwJkSAMskZ5CBxq
# DATA Ux8W4F6kuCA70W9KWnGvUku1RJqDZRvAq0sDri4a6AA95zj0vL2mbuixRlBKC6ECpO+X1h3aysTrsu4o8aRBIH+xiPNYT87QTFAe
# DATA 3R58oG9CDb4JVX2t482joeaw09ZQS+7eAeHR26urQn7QYeN2slvJ2v/7k//lbfADpPumsSlG7nQmOxJH6C6MlF0UwHrJu4iIckX3
# DATA 4T/a3d56gJDqpVcVIjhXu3GYp4bIYB4XkipRvgS9DXnpNYWZSxAAbF5Jw4DWq6pocziUajYrD8pd++8hdtXPxvPtx3++c+vOmhf/
# DATA uba2duf2v8V//n7jP7dPR8l4pITpGaJ79fPk2bw37Sdor7iXfJHnE4xyggOmeAiCPaBfypn1gXquDiQUj0aC4g2PM9mJEE5+QoAR
# DATA Ji5THcXRWP8YTDjP5etHhh4P8xf2x3w2GJpfs56J9bRJn0wcaX4yAVKxsrIHLoaJziwKemLCQcTZSld2trf3tKaeAIBNuQZCKhrU
# DATA lGzlwcZH608e7nW3P93a2Onyl+nN8WRmP0pXnmxtejUWSJT6/G9ZA00NiZat3N/e2tvZfth9vLMNqJJubfOj05syqWSz79cISzQd
# DATA Q493N/c2rlpLQQL7/YebG1t7V+7KcEAhgY/WP+tCBd0PP9/b2AWnSBsoY17CcyVC4xR29zY+w/lN0/0no8Gss/JASHNW6Y9bn7VZ
# DATA uKYrCIbbHuWz0/H0C5APmuwR1IcsF1M9zyuUS6p9omSZARqwudzKPqf07KwAz2yrCyNko1zZeJEf7oLbYducST6PSdXGuYm9UrRb
# DATA wxOvkEsldhM4VVvJPCv7m4Tt3Fn5tAe87sOzSMfUXOgl3fho8zOYnX07E1swExjr2HkK+aGHkHBGP1LM9ABW9OlICsWEPdGnSTQl
# DATA 4AQV7VQv/frjx9CS19B9XNkitRuEu3SU7p/bLy/cvtB+SPbuP453hONxuRiZLWyHrJHvRpgRDqPKHPhcco6IZZJD2YND0ICacRWH
# DATA vQn4sHZJ5qaHFSmHqXX8r0xIp28pvAOd6BbjampoZHMw6TolMavewGT0W3FDSuBmPXgxzBFQaDXBNAD4YlB0ccMc9oqZ+3iOaXvx
# DATA BuXf1iR45XrCxQ455HfzMdSj5m+Uz6SrUeqYX0EopLYyk6dTLS0YM1UlJoCeUF/1QOkd6el6J4MhugIPJncxijFtpWT2tyiug0kq
# DATA 2zxSB4Hs8gPo2znS+Ivk/HwlwTTzLFvCb7wEgdQIaqrj8VjLnUqkHE/Bh6qxtqruIWDFPcP9NpndU18NDk8m9GmurkMNHf31w7l6
# DATA PFE3Hi7y/G51oYsL3SP4TR0aDI7w7n99OL7OLaqn5zQPF0kB+yI5x9Ff2Pf96Xgi6zui2OGSMeq31aNUtan/A6KiF47SBOPU1qbz
# DATA Ya6NccKgBIcoHR3NKPaFwo/xAwLhy+EBroc+ne421jU1aSkx8A8TS5RVW6RuReJDfzfvENCD1sv1RuS9ikmrE1U3VadBgXqjgi6K
# DATA EC9ylPZz9IQIt9VTwp6OdRyPIO3QFJQ7OGXmdqeH0zjE/x7hf1MmVKL9LPyioixnGDtUl8XTwag/Pq1BCCz/bbwF15Ee9c2oVS/J
# DATA G/lwOAYHfvQWVKO6n0+VaIgEA+RIiCdPmFwmh1N1nc45WTnNy2svPxaNLiHlZH2NPXC1fSCoipq2rXEyPgW/PZKlB2CWRrYMGl3F
# DATA J8jurDl7oYjfADDpAKqsaQm1kjB6U/RS/eOnxQ17/tWPp+egl8FJUBdYxS9Ar9N8pKTKzYebWxulyTdjU1PgZHuTnuLOYPzIhXPG
# DATA ag+xg2JOkyKS5slEXebxyCaUuYYnCm0sYEvXGBFES9COOivoYCQ6W1ZTAr+Wbfqai4AGSTQS8sUTFN8MVtFBooLwussS3r3kaNh7
# DATA VmjWfE8RvKciEJ7qVQucw51j7nMT4hOzw0nSxyvFv7eNEQWVdWXhISaCgsGAdPYWLFYKWyN9F+MzL9L48YkulGxUzdLVWuQ5gj/X
# DATA 3j6hPmhiI2F5WURhZySAtjOuVujQXeVdJaWNnfxoTuHlCZfXoRH9Ot7extMe+lDpm1zz5Au4PU1AOd7GpshbCqNSlUjUTpu4Fxsx
# DATA eGIPde+ob9H2oG4PbQ9aozGT6GbeGrcn00GaCaeECeS1ZSw0McLKDM+cEzguyBeecxia7zxTjirGeUptCZ2LE7EdKS17FxAmaogy
# DATA 0l2UJxrlahTZ312tn9tvLtIglbPOzTAVVTtyoLyXvMU1v6Vux+oAPTUp3LGjnH1QdpH73r7CBbWe3KgaIvAcRRdkr7Vnx2A0c8JS
# DATA bRH4dfftt2+/XbWDtScFXa+E46TqOfh1obaieXo8UJwgVc/cKGj1oDTRMk1G4NOnn9O+D15z8IdXBN3+Il8DIa5l6p/uXI3hGqJU
# DATA qStmrn4tKI9Rl3+YrI5Xb92qmp8nI3D3Tp589Gki1lHXK8NLqCGdwlOouvNZj8FWdCHqhs+/4Glzt7u5u7PxcU1/pfuKo5EPSwbs
# DATA fxeO8TXGyUFgdiBoI4SrJ6Ux9SeBfE2cQUO/jD1i7ZaX6bSsjpoOP3Mt3240jfqmUHffvCYOMcqzae2DliIN2Qf7q43vds7X6m9f
# DATA 8IGu85CySioPk8LdwvwC89EJX/TJXlzEiDWTHjqKXnQqcSKqsX4ZuuclmgCeqY4gwYwDt5tPdEawmEIlLf0askUs8RXa7O1SxIGF
# DATA bLUitbcVI5Zti0MncS8wx1gGSN/pYNi5ypP6DYygdBRxLwVvZ/DmfENrLpMJsHLV5NCFe3qd+N0V+ZhR18Jd4GT8PHcY2FW5CUPi
# DATA tiyJqFDCaEGA/Q8whBYeZaF1FBwE6B38uqWdzZHJTmK8Fb+aGJZqnR2olmVYLKoneZros5B9/PfDLc1A4xzErKe6gHX1mlbxgf/W
# DATA GKr/Dpna+8DTLsFq45O0iNUKK7pifAi+40SVPvXV6fepmaeeFpufOirsx7gUbImoAcPsNY7WGx81Wzc7b2VaiV2znFTx1rr9lX2Q
# DATA +azVXxXs5cI5CienkvX6O0lTB2xsf63j4RoBfSLBwn50rc20BS74REFOehPCbKJqbnV0dG8dvJjwC+/0Lz+ag3w4Bvf52Vh1ZDw7
# DATA Rvd71NJIl39Fc2NWC6a1FuJQ3ftNIECE/DqM40ZtP8LYOmJmdAJGyezA3JnaKP90NkZeODpLDStS/80E6iKaieTBXch8cRjMi3gU
# DATA btriBdzd47QcnqmDj74xxmvG7YzD7Ky4cEjjC6STRdJVWH3JVC2UPtxYbjTpyeu8ORdoeg9OSWvl0j3y5hgsbGrmLi5LlNioYOxp
# DATA cD+vsxMjHFh1u2dJJsvE3T1bueRC2s24VAInvd09cSsyyyyBDfPeaD7pTjDjLCFKaodJV72h3pk87jJHFgVRkraqd1CMh3M1vQRM
# DATA 0Gyy8YkUTLOigmkfaYbEPcKvWjDNs+MLgfRhUo4jtMeNKfhCFznl7WKJochIS9SpCCBCLLm2ra059Jg3zzPk5twazz4Cj4+IS3cA
# DATA 28GARMjvH259rwbtGF6/gEAHU8BClpoF088LCc+BMpYJkLQzg6cDlHRTu5iyh6ZXLGyA6TM4sU7XjbihY5VqYWsY3SC7ROEOTiVm
# DATA br6/91mWxZv1q3BkqAebO+6cxiuhOGyvologjTk1wXTpB0ilYGRr8ikLV677RZZdel2R88rFia0wH1eYWu+sIrgqnVUKc/c65BzY
# DATA 4IBH+EA8XQs2wMlYtrcefu6nY7G/tz6E5CkOfao4Nz6waVUWl+lBTLHMhxe+wVOLnAX+MxrXsmr5u3TFxVFIojt/2d0RwS5bbkd4
# DATA xE6gIxvJu0ah4A6OLoeWQ9Fs6ebvy51o4HG9HvBC4dWijz6t6rY8O2q8awEveXMdHg+G/SlvGt5/lZzFsmTJQUJxjLvAEaK6GYvj
# DATA p/dOgcdnSu2jz63i3w5yD/AOTIIOfCN4K0GIuZEMgOiMM1VZGIczq3tqItXF4MxZ1iKyrmYwmqNiz5pu1sVgEvELOYv0FV+1j8Yg
# DATA I+uLecHMO9LmNDdhnfjbWWxdwhcPlCDjI8uiloJBnEqsAIQ1chkDgOH+1gTg5HFwu4UW0Fpsw4FDYXzD8ZlyiCm6H94kvJ1ch6+s
# DATA 3b397h0LDwCfBeK+T8ugc5PeYFpgXusiBq8rMOUZpKeuMVlGGEQXbkuG66EqltiJAoODTMqUrh7jU33tK4EsAcSPA4AVQCwZTMvc
# DATA zUhMfl/jA8j50MWhd8Frpo1/OkdcwvVQFnaE7FlmV4hR+A5T6hFvCnQ2ING/Bn9Pu5B6y+5XNM6b51XNkqA/VMNQO5E9tYqk0cCv
# DATA KfMlQzecUjoAMOU52w8PtehE00rGwa60OBaZM8neJl8R4qVjghAp2LHFHewfKpHgZ7BZU8f9S6sosBadhLOTGVSjWe/wuMs4lGJE
# DATA qJ6FNb/K/O5QdVx75QyHe4fbRc++LG6CSfcJzayzb1HNVut3b12kfrertx0PW3/jLfobWHBSrhxinCxVe5O8ClL1B7dKewJFIojO
# DATA gsIYaae61iyO01CaMzo7h8RRDQ5VY1HtyWhg4lWCIGO9VNwBHSDUb0kdGIHll8ZAl+lKRClI4g46cypK+i18VgPfe8WqChmppTtB
# DATA OqnlO6g7VAM+j9XjMbmNsD/wc791C/Gc9lMvVuCgVxw/HbGjUNLI509HiBbk0FLYiFQNqOgQUxXkE4AszQ+T1GxWUwbGRSVAM5BF
# DATA MlnSWKITC0HCcKtpm/r2325prD9nQyBSCVokIAKAlYf8ua1avSJaRoXgv7oQKDKKwQt27J3MR4ezOYUNHx73pkU7vfeHP37v/VqW
# DATA erWBiWWWFxPwg8RWVfVQh1cKWskRfBpd1J2bKvhn1bAYwybhUNhO4p967kbnrZTTyUQvhyX/ww+cZfsO4yv+O9RiEMYM/P4fnd/L
# DATA 1g8dHk9B5upBnigY0HuQ5gKVGvqZqTjD5wymyM8K/6ZZuk28rcIH3ZK4y+00fYyU7CJhh2uGYqkLxLAAkoW+uOoBHJtD8ob0cMhs
# DATA Plz9nrPfqj8bbzfX1pqr3pNbTR0IeCGhtHhGQEgnrQQ92F/tQPW6y+LFWofhrRW9SKNE6HQKYvEU8Rv9qAR0p9tMkevUNBGeH512
# DATA dUAC4omYtNhmeuipBfLhzrRgCNxehiRHN84IZHp47yWypLr53boklaCJ1HGciT5C+7Lalt+G6S5/rqFr9bTC+Ts06YL9KV2mXyAj
# DATA UgIjjDptwG8ONNezC/82QCUAbI7mUZGhWWlR9MbFshrQUYNtqwU188C95RGO+vmLpB3MMW2H4wG6MUKR9+SitFwcQZxOLIZbj0ZG
# DATA ui/49C0w2jprKjalKYKbEz/dd2r0MfqofJu7GLcimIHra55TYxavcM0sebnUAKtNHLraW9zjyR54IUl9DoydbibOdg3LJT4KcDHI
# DATA o1DXbgabMQCAA57GUsw2+iFP3W5RP9RzDKEzGav1QYRV0vsdFybQeuAB13cZKRr3JgPyjmt9c7eEmWIYX6j7jq08dgswZMcpHTXr
# DATA BKXCC4QPz6oW7OM5hUYYqcs0DrCkyJkFGr2pOIz+iwPAApI/IQY/izYEyLp8IzK3CD+GUEP88KKYqxMeQ39eotf7K3elNwK4I3UV
# DATA HxCgHmo1dIdSNjI9Rh8MnZtE5pbWjiR0NXOKB5DO8oZE/jOINKr5CXuZvG+dTBzVziSj+AvPn0R/LXxYYPVshYtMziLLCMxz4ozB
# DATA 0WHK5XGQ0WrUFOVo0oU0lLrpJer2IwVBpRso6BdsYb1SFg2PPByigygbQyxJETZLQjSTJNpKvBSAl6bYqjxC0O4926ExwQKlK9E6
# DATA a7FK08rjj9yjRIJ1t7vpIyNW8FkWhwi7SSf+knTn9zZvpVtALrFJ3oZ8gjQUxaESTLRGaiXsZXzqXMqEEef3wKjNZAM8S0Zjb3t5
# DATA elgyWxea6whPbB0TeTJ+DngPRkVOIDPiATh6+toBGdtcB+8hrSGYEGhb29UEC2aDPYC+AuPNMkdD5SJM274aVdZgVuJjYJLVjtHA
# DATA Db2v8WIhNwwVYdhE7UDdRPze6Wyc6oZdd0iOGR1SDEDXxJlpR1xhddF6ko8wc1XGBgX8QcpZt8cBzaF10SKZN+O1Re6cWVYp8OES
# DATA m6wu7EXPLj5iW5sRa8EGvrup8zf2BwKHMg0VjuEycWixt5ncKHexnYyEOWD8sLhzicP3OFMJJtreO5zQqUDY9sCj1lB/3a124sZT
# DATA L+eiEQP98hbPH6FdPhusnWVLgYF5S0eR4LG101QWy1eumXZMAD8vf2lcMITI2vB3l1kch2CFS+M7w/maZhdFjzZo1/a/lpb4EZZ4
# DATA 7KQLFTJH6SW8ehbWFm4pdtvjnRX3/gn3rB5wO5iEZTakv661wGWOfaJiHnNljn1X3MKei2FkD9Ns31y8lY0JisarMeUKny0Oe6NS
# DATA lqh5Zl2wwiX46YoOX/PTxgmuE9wUuKGgScdAaazlcO9ho+R0PBkgmwO4jiboHxHDqoY/Nbxdsy9THoF/h2I8Qa1cl3RVjjvoTvNh
# DATA 76zheNc2wLu2CZCuKflQNV1UQ+k8m3AnjK/3Itco8CHVnrDlnlkM5eDDOvCftcHE5uCE+Na0maI0oH6gAXVCksBgErhyxdSfZT5c
# DATA tja8guh+gK8Za73uoOvHBP5ETRSVEAlCmxSBmy2aFlwFNVq2QR/xspwPJhdNCERdCdMsOyQdi9eTO6vfvSuHbAS3o9RAsDwdGdiV
# DATA x+OCoVcKULaohpLGUTX0itsvSWhD2Al/whRVu+vBT2jnRiDx04rQ4doHLYwe/jHjMGQBvIMNuVKrfpGEDEBVb0OP79y5zTHHCRse
# DATA kuvTw8ZhT1WhhuvV1lDFrzuUGwzbijY/700HPVyN2sK4Z7VNuKs8LxeJ258qnnWUHs6Y6mBSHvaToHSdlSNRKxV2H3Oadu1eglOk
# DATA r9O83fVL/ybukA+IZksZpgFoU3a+VkcDq06d7TdpJyyyOe6QwnSC0nflcXJ62G57y+EkOZLNuofQnwTHKDWIetrh+ZLcGTviVBRG
# DATA PhdNwDlQTHGfKsEjFEquFT2NMFhwHjvpTYGPgkc/0Q/k9sgXzB5rwc7ytVTFsZrkQ0JxOMgNxG56ievFkRIXoEnijVUGV+qP2oY6
# DATA mHc0CMgXMDjf14bKES9E6CrhxoWzyj2B95nIdQmflVwnXREFMLASXzgpM2gf58OJY/B3XIas/Uf3nsuXKTtq9N61NEaR6Z6OvgFo
# DATA OiAGUDjYZderwd1UZ9C6QYOLVnAJ+Dentix2cHipSqZ5yXswdXaJNY62KbzBHGm0VMhbWfn3HqKfFFKH40OD48DIekeHo9mQHCDU
# DATA yy677Or24VkauraZoib7S+i8a8qwB+/9nY31Pe2wu/Pg051FzrxgRbmrrShu0IjnfGvb/3173rpu0Jd1wYUpA8xmPXPSXxPXqXmE
# DATA Kyj9k+k5zFd34zNb/Awc7eIQFYB6AXZKZ9riOr4uha/oUJXC9bTST6OW7CvEuZaD/XA0lj44Igy9aGFLAwiIM0TGu6LUtVQU63Fl
# DATA hPMN+FDKXeqqYcKHaMoUxadgtVrM/NamLHT2TtdevYq3mvaVrnJTu7JZb6XC/CH1bEL5aqyLK8Er//p6GVfCS2jk2aq6NZaOmaEW
# DATA PhQz7tnQli8GitiG3qgORFK3Xn15h1u/v8ZZOGll58n3dbuXsCZnPxjaOLQ6mCHATqW+dbKorwN+XLcJOJa3H/ubte87WUiIfd/z
# DATA o1o3Yt3nY/xp0eap3kAVe6RqIiv3wmtOYvlElk9mpBdlrN/flSXz7YafFja8KaTUS2OxXY08c09QvVQWBTuqpYSyezgbImUeFBqc
# DATA rqEEOlQuLsbfFcKZAERM06scVKn3AufxJug2v8jPiprkkDGOURqEGxlmTzU/aqh7FSSycRu3AWXgw7ZIV1f3OhTNP2PzU0xPUI22
# DATA EkkrwyDzJTk9ZLakJqJH6xt9DX81N7a2N7b26on5tbfx6PHe5+bBxmebu3tViVrKSSUdAM8wSwuoyD1FlBvfGoKuM1D0OlGRS0EZ
# DATA lBFwAHUUtmThdYMaQjp6YgD25PODAMhKoNlWgHf8HiCuVJMg8QeoGngPcQCIKm0RVDwA10Cx2nslpesFmEMkI9Oq+okrsVZKtmnz
# DATA aXqpNo3H9vPBeF50IwEk0euWxJlA9W68lJkcVC1yZI2zPRC6QjZeZrISxi/+0rEsO69WBLKSBXUL2KD7up2gcTrWG89K7U6ZdvCK
# DATA fWg9vSCDjghPwJOw3EeJ9suib5xRgyoukGY9RzQ6020XqdgZwmsinQIZRxtMoAuoJ9HALaDDncBOgtW4KBDlGItLnAaBlDLGQL5z
# DATA iljHWn1EMhndaMHGwv5pz1XKtmKNoAH+kI/j4OxPXyvi1xaHXXKq8PESInOPG6PbRSeJrntiAxnynM29LWOGtH4jrUQCjblHs+X2
# DATA Sr22u7cltu1FHPAMBSznGLpTw6Zo5/x1Ivpg/zC25YkhdLnwnHk+C1m0aa9QJzizYZGSlXGOANLX/vxkwpbNzF9PUrsaBetV5KGw
# DATA JLnDvI5YSDjZMmghAnIRiFHeDhciVKB/cVUTxtKBCLxNjL6MQbHxAatMLri0xFltTRcQJbKL/q1ETpreMIyCLDdsKcC2b4JQw99H
# DATA ulk+wMoLwaIFj9D1ZXdcyacSR87JYYbpyq6UyAzfe0mxKM7ByeSFoikNGvcdj19JvAjjonVSKVOrfoNoH+q2wOW8wY7o9B1wzbQu
# DATA wh3MD1QUYszZYCYaMRh3nYpuN7jRyiJIKBsTct4LE5ytLvy4oclqPFGYrQqF76ra1G3d7wikNIsXHozQzBF8UNVAoLIrmzYn1lMn
# DATA OaOysUxnmJNMB9e0zYKGihqUjijfNIpIZdGSDvIbCPCt8rRc6Q6LbF46iUi/5E6U6VvpJiRjp/FLIfC5IlMAusTRPlbsC4fk98U7
# DATA BhKIxAk39npi0nVTBO8SjWGgmXMg+Zy6MTzhGmIh8gt1++BED9B3larSRUq0xYq0N6JMi6iy9PZuOheGkntCGK+RvaZXoDt3DGGH
# DATA 0XtHpbEMKGlhS8jGVk2F1g4Q3zK6Hf4ZU8tV71iP8loYpMpraRyU2jf9QYKJo8ELCFBSPW7QogrkoufjQb9A89RNNFlPFecvFLmd
# DATA jgubUmFaNEuVCd/CBV83e2n1w5X7BvMhDJ6OzXRZo6dj5PRgiKCiMmB7aQ5kFLm4ITCyk0h4iPvU7hMOCMinBhGkFtvAzAC1fupI
# DATA F7e2IwhOt7dFc+hQqWaZUHAeDPhucI5cZZr5zGJCu/DMCw5QnEheSivkk1CTaV3Qs0p0DKPc8Bme0HBgsJRDqVixWknoWsvQXu0e
# DATA e+V8dLKyaoOvmCUoKOHQy+GnPSWB67VdjwelVYBARstbz9rXu9NGtxxKzd5GEykTgp3v7nBU1kW2eTCjy7KAN7fZK1PZ0xH3V+uN
# DATA DHYx/GTZXJfGC0U7Uq4ZzZawUJSQH7qpvWm642kvSMj3AhwqtinKp2UXP2/vyCxVAVMxVSyRAZmTHv/ry/+K3mywLb+h3L8L8/+u
# DATA rd66u/q2l/939dY7d/4t/++38T8/Ka/+Xcwul5/3EBQORTRbLyRNV9+bn7OT4SXz9taTx/Np/hjwdkrS+OaHSpoooql7z8xjSJqu
# DATA SMH99b31h9sfdx+v732iJQ2rsrem69Scja6SPHrD8TPytQSXOl2HTjZ7izPNyoSzj9a3Nj/a2N2zGWnBoRdfgan54To9vUuPMPZR
# DATA 56i9eyfMZwspWUTtaJ7e3PrYfKPeuy/0h3fvRDpnSj3YeIzT8O7K7p7qUXdr/RE6vDZNCiQi+Ct/tP1kZ2v9YaRAQ+QP5MIo9Ueq
# DATA IvfNnY37G5uP90wBW9NB7/CL+YQr2X74oLu79+RDMBOm713rj3GT4QZ6/z34bzLsjZ61r+ej6++/B4D/iBlU5LP2dYTkVE8xGO59
# DATA jvV47yb9fG+in8DtwHoCv3dz8v57N7F6iOTYfLCxtbf50ebGDoUJHY5PJgPgaAilpnHUEEbtzjsXT3+gtsYnG59Fyh4hBv/dO1Rm
# DATA b/t7G1ulpW7folIbn+1tbO1ubm/toqWoCb3CyJ7DosB/f0j/FM+f4b+zFzN+jHJh2nzB5U/zA3VUB0eK2acXavcfDnvqiryrJptu
# DATA lPZyaXTFhQ4l64awjT5k40K4xmqoRtbemd6kD548frh5HzbiH+1ub3W/t/G5YxeJAzO6oIzcd5gJQoBtRa2DQqFCeI0HZ7PAXYaB
# DATA MaNwr16Y2xL4j10BAMlCY00izbE8DyN/kIunO/nhHMNCaJ0iHi/BPG5ufX/94eYDnEV1tUPKit/o6UES56GXepgZNltw5uRaAagL
# DATA xjhVv9beRX1G+vQphofhi4qOPdnaXf9oo7u+u7uxhyQ4zRwsdUnoZXo8uFXEIdXhzkoYt9c0uqoG+DAg64Dy8bYPTAbh7TGgxPXG
# DATA DzRWovmz28SD/t23ES+xN51FYdTgBUzCOYXmNJvpBUUETmcC2K6ZRj/2ulH7oKVY7Y8n09GPe/MXPx7Nhz9W9GJ/TXXrx8PJDP/I
# DATA VKGnzeaN7APuFWb73AyvBEfcCxd6PjPhisX86GjwQm3f0xwS1PCF3hKh7AorGsGo7fbHKGlfet85y8p77/3k1tu3lzgCD7YfrW9u
# DATA xRKBGWKGNTankBd7guujVosO+6A/6qmf+uz3isPBQP3miSqDjLzMCdXdk2dUYjJy7msargaqqcD3VFtCsqa7axf6De4SxeqkUaI8
# DATA xA4mG8pa0q1TrDTTLMsuO/FRGg26zAAH23FKewMJFvQmh3ufqampdtrxeLrEviZQCrut//+ecAGm45kSlmaKbMILsKXOSPyFZ4MD
# DATA NZUFKiJAH/3izurqApaNE7T7+aOHm1vfcz1p4/kQqnMXLGhMLsr61n0lXm/vuI3WxgU5nMI1HzE6yTRR3mTUjbAy00NVBodlZuvT
# DATA nU307CoZgp23tpg34WdboDfO688mdmZre6+rPty4r/rx+aU7gh4IV08lsXQPVX1PHq7v4HWnNBtElwwzRFEw9ALbjiVtkbTHamaD
# DATA w22ONker3pBHvJMFma7tWY5rO7snvS9ym4PDpgxBiL6333a6bf8sP1ZI0WyrAVnDRnGsoik74Ngcuj2kcUMnSqcUzURdmhSbboB+
# DATA e96F01J/IZxYYVhzhx06BqljblcbTzxnjaauqjfdo36bWgwU1HYgEefzsswf3Egk/Yc5PqE1raIflTprsLpRLmgZXOdOSqVHV2V0
# DATA nd0V8gTwBvBzqZQfHOF+RJnQ297saEYzBjdFOy3EXoLXH25urSsSBC9j5seuyMGCzWUiG4qS3fLeSQTx2wRlUoklc6Jo0G1BvOwj
# DATA N+LSPl+U7cSna6jfebj5aHMvzG/CvS3LcNI7muXThaOL5UFBN3rb58FoXPeGIH+fQHBNd0Sg4DVs1XxlftFH5qf5pkK4wvHf/2R9
# DATA 6+ONB2FqlZKoYYfEtLxNbNK1OxZ4LQxcM8JAyw1JdQ3CwiYZ39DVx32lmn4QcdabN7yPxG5pkO0Txdj9tZYHfKuzpdg24AKIlRu6
# DATA E4tErqQKUSqILcVE18qIZ61ouaIkVZbU4zLCFC2x7dylA5ADmsNMhpwk3iD7q8g3JdrNFsdOldDnyxkrF26P0MYoj7A73+JNhJ3S
# DATA OQv4ZpSL85qAlk3r5Gsx9d6kdwZlgFsRxJtQ+TuRx4Euvzph1zL3eqJsXOejzd3dza2Pw9u9010GWmvrfvuqRov48nRKGRdc9J1p
# DATA fjQAyO5UNwtaP/gdsDhsSMJs0LdGz8IF3CQMlHYVXyDEDj8F/reAy2lNgDMnD9S/MiuCKj7tDTE5NLSBKOzcLZO7gfGbAMOFENt7
# DATA xYxcT2v8PZ/LNH/eG6ZZBRKwraYJMJZ1rOr+GF8TNjAGu3nFmm5SJ8Vt38DQgb/xWHgUXei+37aXIXcyrcGHhDpMn72Bvkx74C0D
# DATA FRvdl1R0x9XVu2ejWe9FVEut+LCaxssrrCN9jGjGUDHWO80Y4cI5wsueTSl4sdBFRgOouEQ1SZp9zNGEpyKfsXB1Daw0xeFxftLT
# DATA 3ukFKX9xN0Ghff2+44dPum+9g7XUTGkRanxasLlin/vQKRkJFBV42I5yH96hbt+xVV6xSxGDkaof79aqGRcGKOyjN9nqCc/1oI/x
# DATA cmDQoygCE8CA+I4Q+ozzH3CtsI19qKzjKpyt8U8qWXVZLGZ+WQ1prD2trvXaBCOWl6+JnzZJDW2AxvVz2OwnvReDk/lJWYoVmU/F
# DATA S6XCE841GbOdrhD0mDUznWur4IZU82b19t3VrJNlVyA2MmKc0SNx9miZqnDbGVLAbAJ4fVvvUwpw1xvVWtAv00P8wIloH/YRIxC2
# DATA W5inxYmPIoSkaIQU2ddcoEg9QvWweajkL2gKYiFHulEenxg+N2Y3Svr0xeoqKrh1P3iX8E+feGcLMIAuP0EaDfL8nPT7FxdOd7Rg
# DATA j6MUNi80YGfLyvRUdVcRnvsbn2w/fLCx0wU4143P9rye0MxBxErNm1dXKZxiUg/qhTZv0VaESb2zeif+Kko9ztPewXg+MzZ5/HVT
# DATA NHDRHGDqphxdInibLqXp3Nn4H56oy+UDJal+vLFrxUcH8afg3ekBQYAfHQB2ozkU5WUTQuukGbJP9H1k5JldcdtqJSdZE2ydcJNu
# DATA pkuNBsRttW4PH26CETE05BsK2iGCUGoo8mR9nQH1XJGwlqFqmqiRB2EFf8guJBfybhMk6Knz3LHqMPRgJGaE9svAFwImrKWPgJXW
# DATA xRGpo9uKRtGkaurJn8zHM3YMzgxpCA6NjbbPBZpjBV1isGVJYjWVykzCKNgrxpq6mGy4HvhsENRzRfx5flJVYfX3V5Djdja2gC5I
# DATA MS62d2j50I/LzLuaC7VEM62/pscg/7F9mpdZylTeNjHAGFyTJhyuTBMxX31va/vTLaKsWrJyOy/2W7Gvq++YrWdMp2ejQ6kIE7qu
# DATA dkTXtZyO4ltTfweaC1QkwZBiCoeofrtKaSODhUlkD5Q2l9Bmf7ojB+tE0Gx8dv/hN67mZtUPRN6UKLtZ+UvDxguJ/+poOC+OXaCq
# DATA qu3iWiA83bKvijJrF+igeTmIFvQdtw/e7TURwcB+H/moUNyoi64WbU5wARStC6BGnG+xyNWO6qklL9q1tA4EvpVmOttVFtxguR/q
# DATA g5PBIU+t7EzJLoDTN572pmcJWT+lc6hwf8RpbwDwL3iYNuE/dxQjOc5fsKGF1sXUVvdnJKIKrtDiLX+UF6gcee00uxL9C5NuxwPz
# DATA Y18zmRAUo5gedh06oA5lMeuWkAZL2ZryVUADmPhSmyXGVoYdMOXMTuAXUUOCM+FvzrRpYBorTZqiYzx7cRWoOmlwjzS5nDlUlUZB
# DATA 0WlBPnl4XJ5P3thBpvmhukMKhP/ZeIb6OYotBThYTiDIDalboUgOyO9b7o1qCnHvEyS5XKA5GU9qmbfhdVk3VsphSY69Zgky5qwg
# DATA 1V96YEr5H333jXJASFw/yJnpFGisnwrehvnWxS8/kxCPLBw619uK+gTCSxSYS0tJhRttDMwvGnFBB0UWLvH7Sehh3ir1OIsLd3s7
# DATA G6Fp1D9TgOSPw05u0khwgeJDIHsVlUKLlfpyOD7VEcFFDIVDpiOYDZ7nmg3o393ZuMZophBDpvZeLSubwGr3I1zM1/HKKrMAxWFW
# DATA 7MBwRU3KlNRGFNfNqLPy7/VR1t+zxIW7AMzV8S/LQV6WsF+VGBcF3LEXANEg+tWqdHm84ia01PGtttOV0tL9wbO8AErNUTHN4rh3
# DATA 6+27tfL6vwnHiijAzms4W8T+dwkHjJK1fYNOGdfc5UEfCP1gMBrjEXR8IuQX6mfWWugxu4yLQ/k5tGl53Z5XfkYM13y8uI8HjBAg
# DATA nUtO1H0XgBrv1m1N2WIHYV4frLG1VL7v15kge3Sa8wn4sNWw4cUf2ZltkM54ie9I4WUmaO0bXvzlXHlKOvqte/K8ydEH7AfxAy3n
# DATA CYfDe0Bdreivmox/jqoJSsWmSzg9sITskWxzidPqNhaPskz2z+hrEOTGVdgYL3YJaOr4tsfwSjxx3TFdSt+9MAYxcxVNiL2qesV9
# DATA I70Bdzf2zvS7dkWr6BeDEWllWauFillUa1mbHbxWd5vQdnc1O6p9jI13ODm7Ax+BoAh+c5Eh7tuOL2Mt9D8Jgn6MthEL8kR0cNbc
# DATA RxHDEBVg5a6d+2AIxlbmfBCxmZW2gavhjfeTjc/CgWK5pQJDKGJgz6o+rRab5aPBKHE6HBrZYga2iL0eq6vsPJa4lFFT9nwJp0Vg
# DATA ODm48U6G4zOAVItpIO1bdZcx0bOOBIz5jaYYDBvZwI3nazr9mKtIkrpQqiLwcdpA8uNFloTRKp5rcA7pHbE+3LL092WtizDUNAh4
# DATA eZxPESqSfUlKIL7jbOfDJ7ufhz4jzq1eyrYSCKlKqI7o6GIzJLURo1kkbyrHop8Uzw+ns+AtPcYwaSWzuK7f9Oqh2hkfPoRkNGvL
# DATA aOgCZC3narFMChc1L+L31ofBYlXjsF9mka6eJ6ar+oLA6bVhfgRRkINnxzOX0RZnRRMosaI1J06iKcVg5y/SLJ7hnnC1BgesBSaY
# DATA g+b9Bw8fcpaNeZF3Ee5A4PsczUeMQ2K2FFdB6JZqg/Rmt9S2shCQqpPmq7JEmrZDumizN32GPQJtHPftsIuAleYXOH90J+LBgtdz
# DATA 9b7jtgJIMRB533YqCfWjMPd4P4Q/ulrXq9/SmsBr/KsbUaLqFmtOBSgYs0ofXlD+zbpTjVsK3+hitzBF3WppAnUGSO+L8alVo0W1
# DATA hj4sAKG9Jl/A7ue7JlkA0jTza/vx1vbe7pPHjy8q1pAOBh+e2iG6u4LmT/FR88SaUDD5AzlIgoKlmKnDATPlaK/1e7sTNXMx5T21
# DATA sHgT0wzHfTM2QL2yvre5vUW6ll2RF3vpQxY5IwsPV+npWXiCoqNZ39t+tHm/q43Jit92n2ytf3998yG4k0ufoG/luC175IJjR8tO
# DATA ihn8Mzh6csNAMfG7W2I4MkfRq1IeM3YK5nMWVuqWlnuNP1nz0VxtSGvVcQxXdeExMlBTpQwabVkoVMaO2UrIYq+2n8i8xTMnjQLe
# DATA aWR70jXtFt3016mrzeXeJ4ZkEJYKwvcJ8dI1fBoXFiIUAnQhiqBIpgZbme7lzSSl1ooU/jZCKVznHHqj22uLStCXkp6D2O9XXrBh
# DATA QZe23iP8fskQ7g/X73/vyWPEaa0KSafcSYGwHlcBjAEzEix1ityB5xk6X4lvA0t0VDUw7Z3qa3bJHcG5HVicHs9tpOrmH2ZcEJmq
# DATA bYoVk4bBOj8d5krScjZQb3p4DHaBVpn+gQuovkqknwqNxBvQKdgOGhVCnRHrvm1dAqMYBSoFvtTbjmIN4Y4rwymphshwr7V8iB2n
# DATA q315UQ/VEXpCcMo6QabjWlQ7wKUXqwe4YJYtryGgE5tKScbuLHsKnEsyhTH421AWLjkc0dJZJEGJ2bAeLYCoAXm6kdz1TkPyiWKL
# DATA VfLwxCySuph8uUrVsAnBHzwVno1tiGkuKLxyCm41uXPYBRepJ7PxF7kSIcfDfj0Z5aeMeFpnFiWRO/Q6xEjbis2vUNJ1CuwWTTti
# DATA nmARFkC5nz+HORXfuC+XupXSHKM+7PPdvY1HQgbU28NpQm2WmkAvAxcgnCLh1uBF03M1GO2/uupG9pStpFDjxLe0CViJlnRpsNFa
# DATA GyLaStY0HW1V0rN6IHxJYtaKUDJNiVu4ZcLPae+3ktc5SheZ7zuk+ZPeZ+Qs4/DQ9PT0lELYYBMqshXfqVBAvbhcHDMzRG9+cV+o
# DATA v/kIsbzESXtAbJC7HbJkDPs8bUqeyk/V33DgnCmEMrtvYAa9WvWi8NlO6XDDA/zjQsZgmd2EvFm78XrIhzeSW4tm0Hwhre3aX89Z
# DATA OQlDSM6dUWAnkomOBqNBcVxGzxw9KN8ghMdsfgCb35e+cOfIXE7PgiKOcyCWiFEGkQlsGYoSNB3VProUFfk27X4eTebkaqBXuiOo
# DATA JlE1REKKOfUklavrqfH1j8t1oA05Bk/FG5yhisaNao+rqNOsZ5HIZ7oRuYxGRi/yItft/gvSYxZFNJvOoq1E1fxQnZAR+sqV7lmp
# DATA kuTioflPv7iyBZArqJccx9cXu4mcuXSMqRYTrLqgT0YSt+TkzcnkS5jtsLOekIo4nKEVi4pmcdldDLaj4fLlLohJ7uElOiZNLynQ
# DATA x5H9fAkfVqFTT8wPWoSIyB+dLVi8JQR6LFZ6iaBFXvoWwcVNq9G4Kw/wzlJJiZ6a6nHrOi9z49jbWd/aXb+/Z6OVNBx6zCBuLzUo
# DATA lZbentyrA1dEqs9l+Ia7MVcuI4xGPhVsx4qIlrMs5Hr5i4kSZTFCUuyDIHu6s+gM/k4XTzg3upLXXJfuMuqRRReRw/kUdVjt15Kh
# DATA 2E70XHMnaNPhe3X+bZc/04ZJSFIF5Y0/CWZyiE9ncA3V3Tf3SXvebUaeIW4WO+/4BmemrTuwUO1P8+qKupTkUxCdlSpBpEqXJHeH
# DATA IwZcQkXAdfXN3BvJxihYS4mT0ANPB88wGMw9Wu6nK65RPBwX1ZJVb/pL3vbtGXuWO3KcXl6YdcrBxRMRtYOYGxGPVN6G4n28Qj+t
# DATA 2Oi2Uk/8A+CL0vFjAvcNb5T8gbery8dut2Xkeo1dtY1GZFyUbyPCqOipj7pXKo4Gpnpq39TpbtxLdFJQoHp4HipoUT16ZHDMOO9y
# DATA uy2YeLFEFRqeywwlMgBJArGDy3EVts3c3/7+xs7nEFL+0cPN+3tpVkW3zHAXH69wWOFKhotDts4SkmVOu+kTpl/ijxdSy8oBf5u8
# DATA kQtcMwzHTdVczsWWQp+N8KbFWQR1FJiVJSqPKGsjbGlWf2alwo801uH8+i3pHvB1TVoI/aXgS98530FYaaTZZ2zvWv1Okj7LR/kU
# DATA t6T6UJ8TT+9jPBVbRmAzvosLhJELfUtWl+TZoDekaGt9Wh03HH5YHodmXDLiUV+XiXM2OofLhDrrDr6hWC9HTaNjLC4f3kXmD8Mg
# DATA GDIAXK5igVtHgykGmYwgPROX8P0ltJ0fi5YnOPYWxf/SoitKgA24NoZNV3tfBw4yXugWNbds6FYsfOQ1YbBDAOP3ySboRJZcI3db
# DATA nbskW3KggTbPWXCQnsT8BoFRrN8yZLGiqlhI2HI9cgzNZR1zxo5KPf0rUMaZ3tZDoL3sdUcQCxdeJg6gyscQQNny6fOYL68L56d1
# DATA Bj5TdW2LKyWTwUrKLKxQhOgyM4A38wLsNqZzoGMjGRUMCBw/LwL7iHFErCFvjh34DIefGc4lWQYna2V8DnGD8rE62ulUEc3xCcaH
# DATA YMy5BgcQFzVpgqxE9YDocVA4clWGNkGyvYgrvO6EVYuZR+QFQF0zN+5oQIBBHVlaHwVwQBu7BqTOrpnjsOMY3OzZsKqciIs5X8Zs
# DATA 6WVV1zb8O9Beq1mJKa6dEHSabhvnwrXBb18yMIWqpApJmKLnE0vJq3y73DMqsA0R3iL0WIhyzk1kRdir/VZJFilz/9cBUM9zVv8s
# DATA Y6wyndLf+ZcVMclR6r0EySCEjYBimLtXNJxLkgvTOzdgxqUJopB43pFkQhThZ50LP9ZDbqgrb6DlNtGl1I4RPhC7ZkRGEVehlovN
# DATA y3eetHWR/UtSFk0RvAXl8LnTQFno237HdWmrL/eVifSrEB7q/ufmjRP+V9qByq0Su+fDM0ZxcibjKlNdARpFyN3jwSG5EQ/66sPB
# DATA 0SCfoilH/GQ0Kd392uJNYrE7QTKFJ6K6djvk45lVZBb5UOv1a0vye4/eEP/nVIxNGmKNR0rwZoZltgXLxK/0G+fmrnsUhda6NLyW
# DATA BJ90MLZ0OwJjy8b2f5GDBOHj+gT2/wiHrfQC8GVY302IlURhShD3s8uiUs56U3XnwQBw6PfNJMDLYFZGBQ2kfmkHJLwRfmJ64nu+
# DATA WgiuO3fcATCEh8WtO+fR35AoQAxYqAgvZRp/ljenz4bjg1p6I82yizog/7WHvZODfg+LtfwMcHWdy4WGENPV+hgqo5wVY6E7T4W7
# DATA lBPh2jLb2Ma6trRsGw+M5pjHloYV9MhgGdCno45bvDEuylpnhy3pm+GQUsftx8xQie/PMsq7qO+PY6gwepxrER+RZYPPpTb8so6O
# DATA XceCKR4FWSClfMV0sZ8KOTLKfZAEpnwTiopjEc+7MvGsbPM50ldkTFbu0jMlxS6NpYgpw8PLGhWsG9Vi17ZWej+LQrOHX5f7IUSK
# DATA L32z+nhja2NnXRiUv9HL1VXvH9bOL3pEpTIvsoKLirgR2aiGmF7Sg0JXhmE6l4qvSJe9+oDvUelNM3MulVXl4h5SVZA+xpOg+3hj
# DATA 64GLrmvtHSVS8mVUO6FpI7JhcXxLek1wTUuN0+7vCClkgzUJQuU2+ZirIs2L5znijNcU1iZD4Nv6GfjTUot6YK9lDWd61O966xL1
# DATA 5eeLMzW+2E/HRizJJvxFcl/L1dJj9q8PXo+d9hbKmzZea1kWxpvGWiLrXh+M975z6Kv5Gn3/mmoDV2XgTaNz9fAmrcRxGet0uJwd
# DATA slQqIPR0wNpQQ6hE2Odu/lElL07RVeoZ/t1cnz6bw2Q/xjc1ASvdTjeJgScH81FfsfFEkb/eMAEiq9lFgYRxPJ8lOG+g+YIMDNDn
# DATA omkSIUPNgGje7XFjtbTRkMhsoLlsPzaKhLIvSNqsLCOQWNQk9NTMGDVr5Xc0e40puX0u1x+WgIC9HNKEkTAxUxunujWYoyt8xttm
# DATA 6Q5q8twQm0jzYYRg4+/wH/iywA2TRdOLw+smdDw4/3SAQ6UAOlvgZ9zxwG0HXzrZN61DgHoTYy9+GS2G6t+sJK+0zPGwKZ7Wzqsa
# DATA y5/MVWeKROxOJIrRqaybvW+2AvTC26fBPDkipzsBdWe26qWTwG+iytTQzr94nu2cLTdf/uTw9z07hf1kPlJ3M5hJ2DJQ9bxQVLVk
# DATA ThybSXROtPEEf1jjhdwCVbMymQ7UkRDQzNT0MtjMWcA6VhcZuiLIIUEHzlMswUwF/4ZLf9gfJRfDPbcNSATFTF3np0GH1hTJN8fV
# DATA pLcBZZxN6SISBJiT2lmJ21mdKiBtAFxcEZ+o20VVV7cLq9Htsp8CdE3Jt7Ma8hw1YX/w+/sfcCfcR1pL2Zycvek2VtX/7t65g/+q
# DATA /zn/3lpbu33n9jv6GT1fW3vnnbf/IFn9NiZgDigVqvk/+Nf5Pz9j3Pl1UnNdb63Vr6PIcr21f3590L/euo4C4kzRGXXkrtevY24N
# DATA 9fjl3776yau/ePnLV3/28hcvf/Xqz1799NVPXn6ZvPxl8vJ36q/fvvpT9Uw9efk1/PXyq5e/VR8LwQmq+D/V639++Q+q8E9Kvqon
# DATA 6t+/UC385tVfqyIvfw2vVKOqqKryV9Ca+r9fqae/fvUz1Y2fqn//Rn1INariv331V+rlz1/+sqmaR1XY9db5dZ35RXXivWv9MQJO
# DATA YKqO958+Hb0HfyRDJam1nz69no/Uf95/7zjv9d9/7ySf9TCvUpHP4CVq4fA9voHDD4+fD/JTAGBSf2pNHDw+HfRnx+2+kk4P8wb+
# DATA qGubQ6NQQmPeXrN1Hc9mkwbwiefw6X2qpbEL2dYGs7PG4/FwcHjmNcDCXKOYHiZP0yIfHj1N7yU05f7D2dkw954NTp45T9Apr3Uv
# DATA GR/8UC0/vxop5geFD3pF3lB9EY8A/qVB4pp9Gs6O2ARe/9eT54NijtLzLD8Yj79IMMmOkpafHcPd5lgxpOPxsF8gS50dKwm7p9hr
# DATA UpyAAE6XEsiTnYBeXT1X7O0kyXsFGEJmY2CuzWR3Nu+f4bfjaX8wAoCn/4+9t11y5LiuRV+lHLLEbg2AAQrf3TPDM/ySeExSNIcS
# DATA wyHyRwEoNEoDoMAqoHug8URQkm3dE3JcnfCNuIrriHsc58f9T8niMQ8lURH2C3S/gp/k7rV3ZlZW4aPRPd09M5yUSDZQqMrKj525
# DATA V+7MXEtx1hIwBDSfgHqSc82mfu99xMwBk4bYp+L9rffXiyice8fxmCDkndty0x3eGZSEYxQj6kvJKLtDfL8dpGQv6W1cr6THR/iN
# DATA sSnunVDyt+nirUeTMb/VTolbKR2F4XxdemiCSj9NL/gYryjqx6QpQNa/cstPcAcmCGFy785tuZE+cE9AN4FIIZsIB5PwuD1UcOrU
# DATA WcaUJOfpYTSzc/MtuEHc9IB+QOsoO7hzO5Dehrdaz/cwQckVJ1tERDL5VqE0psExYZ0oKI+DnlTLu8BfdDk6CpTx4Q0b0vvBcZig
# DATA H3Na1l0p2U8Upua+B7MAHdhT14u3wwTNvR/AHk/i5CG3Dd96m/KjKhUFFog5wKO6fu4oQamsKmZYVcITMjLV7n04CqgJZ8DW5ugc
# DATA mTh9Jsw3rVDytXt3ZnRb6OFZ6h5LbxQc04f4GFFi6BWOuANAgJJ/RmswXIWlxhWPnqXpN2+8I0RPvW2OLraMF2g6PKwDXrrr0ltn
# DATA 9+4MouMs3zI0pEXL6C3m80KHyTfFawRW9Wt6Ic2fweyrKrqQChYi4+mAenUuvV0a7TblFXYutb2m2tUFqXT/3g8SbxZRxhYzqiQa
# DATA WoYLqpQ4HqO6fVT368G4v+CFz+E45llEGMhOco9He2+QBCcYcbCDEDVM7WWMwxvEoTTlIJyDF5FmIoSBF+hblHGsMDNFDlMm9WOC
# DATA +hGC6VLrF7E/U97bMLh7d4Y0JYAlzvI9iqzLrgpEj2W2gXQzxStKj268p9s+l5VMPg3P3OeR/TvBZHYI3H8c9JfIkPfv/+ZdKP/S
# DATA ajrXtzEooT8pX05OP3ut8/bO25/n7cUsL+Hkr9jHX87Fn+/hXyAHf8X+fSf3fjHvfiPOXSzSLr5x6M9PD+IB/3zfSSN9nIbag97X
# DATA blPCgvRG9u7af9pFBq4JsmLGQ3XUkspOZsXhGdVEqgr6UcLOlwOBhYrg6mFIo11wymG5cRgkLBowIadNljUusQOmQkSTcOD1FtF4
# DATA jhJgfEylyJTTH6Z4hNGWzp8uAd6QefS+xgNpERAIHIin42XFe3uuMVwf6uTw+Kg4clscsc6WxzUUCAbwMBym5CyiUcoMC9DX05QZ
# DATA k7wHYfjQ+5RsBdvC9CLFKBzPOOaFTHrBcIhWAiAJhuF8aUr4N/EiyXy0KhohndRLFlMDNXvYVhUmFe9NJWmEKkU5FjOgFeBMbYWw
# DATA 8ZQxDN0AsYYYIImGhxT3BOPlPOozuqGyhckcewWOqAgB9nHoTXRIqz8K+w85dMpLRBw+zWXmPz/7f1JVVkSLeX9R2o9nlA7jSavN
# DATA Kt7raH+P1/eZW4MKtkTJVVp4Alk9xivCCbXUUCfKkVvq60FEY9E4LDEOhF4KgLLU7TTLOfWJOTc2PUN3mBrx+AiCMqzZvTfik6nA
# DATA PFSk7GHrk8Vgb1wha2KncksKEE5ZpV6OEa4fiqGP4lSaFrsXE4b4D8NwlnXqoN8H9h/H6Az9Pl8/QkIRuBhB8cSVSd4D6aQV772Y
# DATA 71twq9HtYcJNhro0PQqJzpDhUagHCTKfdzHaRHMpAiVtdxeqsQUZN5u56q26V4aPCCyiiCeUmKmKIU9ecg35NuXYbIBKQSOCfX8D
# DATA GWA8HGShFkoifYJ1ECCLFe81DD6yhwFNksAvhjS2KHOl9+CkGP8mJqXQ/qWnObs5m51mODvC5BsD+5fB+lcA9fOgifD+dx/34kcE
# DATA X34KoZweW2mZrjzBQ48J8cTjcbkX0lw4ipODdEJJj54g3ceTICFrOKgeYqXkKEHo5+A4SPbK5VkwC5P9w348pkfkEuGy/UOMXwe1
# DATA 9uzR7Vql1fTkF6S1f4j97DTkn5RPkmB20CMLfFimsg2eBI8lmWhKHSSaH0JFoLzAJlXCemE5Hg6pQAcV3w8nT4KDEdJ5zPcMoDrC
# DATA naRMxt9/OKW+e+DPHj0RIylF09liXpJ9YCU8AV/zmLOo3qXvrMjfx4MoJTe8pJ/51cNx+OiQvMXRtMxbBw/6IcStD39CvTMaLsuq
# DATA f+nLND8l0AK/etBozB4dzgQcHFBN0Jjp1So1/D2UFjiozR55KU1pBp5VfysVjcFjOs/XNJVXX1atmQSDaJGqn+VLiXIg7VE+kTy1
# DATA mtVDmkqllM4sZpXuw0I1HmACo+qkYrqYrp3symMrmzRMTVPZebViDiqpHzNCxa7xNBzcxeL1J49XCsrFtxMQE1NJHFDLwKsMHsez
# DATA oE+zwYNKs6lLo+aAZBxDAghpmfBgBA+kHs1fZKMoXBMTKVzUBlO8dzGhbrHMX31MXRsWc1AvNCrfRbYvP2tbpqZ5Ivmg8XrvxzxF
# DATA YjdOvfKTfesimjL+ZH/FhnkmfVCrVr+dM7oWGd0G68Lr93fvx5npwnIrbctwtbHVdSEK+S9ZFyX/Krs+dc1DlVX+LEZcXh1EqNuV
# DATA 01FCXw6qT3LJEVb/5LHOXPWJqRCrFmqdKqVNxhb9NDxg5ERu6gnPj0z/PkqiweERDUOVOpcs102qVbm7wkUyz2waDDiZNlIp9n87
# DATA 1QalOoS+A7X/461tpEtXq/hNnapUIOUrPCIv/thOuF2tmkeqXqVBjzwZ1UojvzSql2ZqCC/P4xk9PqrJ6Cevw/wKMFkSKkEfGv5u
# DATA MtvzKw28utSqNI9PSs0KvuzTiF5tqJyqOtk/HBMSIpNA2BUZkF9pSGANj1K5Uq036dHDSfBIlaHW6o8OVaZ6MfXPCRW0zpn2d8tc
# DATA TYbTUp2y5nPFI2u1zjlZo7z4TVRn/t385rq8mV7iqVqnFOvFBPNPcs94ggrWRWu1+6Mn0eSolB4fGathzbVDq78qAwkW8/iJzIlL
# DATA vF9BPLrqKhCmq/lVMuQSJkx7eNIrey2M6SYj4qTslM611aLj4nA5+f75SRhO2ZJrlWbBlGvVphlWTLWts9wnFY5eSF22pS4bUpf+
# DATA al3qWvOrZBBr/RDNJfIF4nGB0QP+Ix3PV66V/z7hcMi5tVDsp5ve7gXiuVRU/y4g8CdF6HFgkMphoVs+qSAa9Bg0DXzjMHoUDg5/
# DATA WuYYDJX7EJ2yXEMrH0Lbg2oaFb1hiDbDAsrJKYsLeoxU8OSTCkGaWA+OZVEnbKHt8qMe/cfsfcPYu5hM04PaMPHo303jG3dQTt+r
# DATA EHKg13BZeYjVsCZr0kaTOoLcPYyOFklogGR2tR9wNNRKp9Lxk6x/olSVDr9WTSXOt4VO4fma9NGKAvyFqmlWM7Pmu9fbtHqYB6R8
# DATA FnbuTHal0vC9Mvw17VzyizwaDPN3UdWh5R7v0JZJOKNZ4V69RHZOjbJXLVHL0rCR5ehJpR8kg8eWZ7G8TotdfdEK00UyxGHxc/DF
# DATA djgq7/VmB5j9l/ujaDxYLSbfUkH4vFSZLGhS+tgGCHyFEsLvtvF0pQ5PsL3fRgPdtX1qPXxu0iDboH/r9G8L0KrQTmyfuQbgmF2+
# DATA u2wA6sbBIJHCaChlPpjOR1Ine/5039Nl2dQS/ipqe1IxcdOirdMwQMXCIGFu8RQakAo0jh+uFV4fH5AiYpWWk2t30Lf5qmc7v3YV
# DATA 16k80XwXG6XKVCOOHl5yvYTlc55UEFswaM+/TrvEm3gxZxUiat9SEfh2gR7or+2BnJZsKnycG6wE7tnjvKdsbosNqJKx/2ism1Fa
# DATA faEuw9HJiI9lYrQ6oEkZj6I6RwdUlPnSlJE9YUW2v+cwdqWpUbPqfr4MKzoWuQZpN+zSVQ9xV5kXcNRbsjjmOHq8A9wozFFo5KB5
# DATA U9QPH9tVUpyP6e6ou4f43Yo0Ck0vjywQZbJe3cFNyLNegOkGzQd3MJKcbXjmm49vwHSrHcL2Kfnx2qvuBtDyufRmlmNWP6Xk3KdH
# DATA jwtxA+ogwVExOiLQdottmgbyZRKZ5G2m01qdVG7omr2ggG11T1rxrQVcUBzCBRCoJD2ZFOKRg5o1z6o1eKSUrpBVdDF4MwjSUZiv
# DATA 4B+PosEgnH6S60B/IUKEwXT+hLrbYxMHe8TQ3Z4bYX6Qva9xTte3q7KzqWMXwm7BdHmCMPQTrI1IKw+DSTReHrxOECsmv1z6+JV3
# DATA op7eQ/9uPI0/fqU0oT+cbr7PU10OyA9H49SqJn93e1SxlMeFqFQxaFXA6/qdXm52y11YTaLO666Hee/IOfbVxCdLsW67+3WgcwcA
# DATA WDT5TpZLq/dZNtCEf1U35MIaPFPZLT5JI3YWrS7MRDeYQ2UWjcflJD45H2UrTD0PZ6bV9TDayH7CIG76f0MN0HOE8Di9Yi94wj/p
# DATA hqMhchzMUkIl6oM9gbYtkB3zfFSaD2RaxnVxgNzk/OhOxjjfhrWeVCgH4WMeyWUAP6jdLtfYN1oxIgs0CGaIF/PZYs4nG4qVJXMq
# DATA 3u1fxrLNGjSLY27BPE4ea7e7DsuKReuBzhj0k/8yCQdRsGdBtBYNa/uPNwYd7EhDvYWxV0UV8r1FYZJV78TGIqcxMN2VarJthuen
# DATA G+efhU5Zx8zVrsr8fNIEXZo8VvPc6EJgTIPVzfmxX75+ClnHYkN+hrhjtawAhs3Tcn+oY4xNC6XoB+/ZcynbPP0CfNYwdtUuGnW2
# DATA C67Dkka5G/PDYRkJvbBX72aNk5tQ+BKmU1PNvHvYvfQ7F5cHkTXzHx7IyZRMuWe8pJmWk3Cw6IeD8iTmZpGv1DvWrYlx4t8tffdA
# DATA Nn3Qh2CIfhNMo0kWMsr8/CEvikRrftHZkFM+ui9KNyzpxahiwEPwMbemgh9WyFdW6qxRgVGAmhv2aH760Mw2ijc9eZJbMdS7trBD
# DATA kP54jybjKa99Yl/ewe3bJycnlZN6JU6ObvvVavW22uCFDUSvxY9wY9Wreq0G/cPLvrB4TzYA0ne+6MlAln1P+Lmaj89DckG8Z6pe
# DATA rQ8aXWx8vHeHaU94t9C7tZZX647q/nHn+37juFYd0X8736+1fpp7eOgP68O6PIws5ldFU/KQ4dMXskMTeZrMcwnisdrfxjdmm7HI
# DATA cHtL/ML75rLddWrzk7lqLzofZDt6zB6AcMBr4UuzAc+qkm7VazSaXr3b8PxmdVyv+l6tUy/Xq22v1qjnK2bQGvTC6mqttutevVP/
# DATA Ua3dGvt+rdxten6NHq92junvO0i6WfXzSYXDYY3rmKcLD7n832o0m9VmmF0sm6avr7wUqXZqxw2/NqmW/VoDryx3u5wZlRGvJlZx
# DATA yTf4ftXzG7Xjml8f12o1r9n5kd/t/PTdRr3r1WtkPn5nXKu2y432j/xWJ1+8Tr8bBsFKku0m1Up3VPOrk3KrSv8c42ODLtcbnVGt
# DATA RpebTfrnmD4Wct5r9aqN4bqcNzZaqtq+SIZ6gBOKj1Uk+EBZ+CHP7w9UZznUU9uDb7WarV4dF0z0iR7h/x0aQLN6xT/4VlgLm2H7
# DATA UMXYDr7V7Lba7eahIIyDb/WG/U4fT3DYmX4etOr+4FCW9w8+fuVBeBSH3g/fpunCh8GIsGfpPm8fS2koLKdhEuFZPaTtdDuGpwp2
# DATA WxJkyob0A0GTnp8POncECJjbjTdS85vvhdSno6AkSReW5g6LgTCAs1K70jg+KbUlEMYJq51yu0zvt8a3aKaaT7EYKLdhnmqY1Qd0
# DATA DD3vJ3J3zXKoUiAn3wD/04+wk+jxBZYHsrUAiQAWYJEEraoXAzceQrTFjRj5qEB1I5jNlba0UrTzwJ2K7K3YGMOG60QqT1b7+k/Q
# DATA 1T9+Bbv3aJCI+nPeST7lDZDeX4K4zLt7z2yBrHy6CJPlA94XECd76b51r7n5fpIEy8owiSd765+7Px7To9azai/fX4VLkDzqZ9DD
# DATA K9gOSLnluaV3y/v4lQM7g5NwglPeInD2bjDb40SNKjkTJz8MlyVvGIzHMO597zGIA+i/koAQ8vOesgeSCWhfv01VvWdl6ha4zvYP
# DATA jX4x67jQSxfjsfeqtye5qIyCFC/bp0vqCiUlVw6sDBx4OPopnAZM63/oPcGR5/6IcqXecJEU8fgTu9R8OF+KrURpH+vHU3lc/3Co
# DATA 6iJX/nRD+UuSb1jJ9CgaLrVAlqkWbLFZU5YhDomvZjJY7mHyvG+aIgQV7l/uffzKtyTy+/ErlDRIi8IxxGAruFudzqAb8e2wkOQo
# DATA PtmYpoDRC6c5XUz2osF+Vpr3FpNemOxxmh+DXpB+rejazD06UJtI94QWDokLLwa96eNX8PU2dedoeqiPucgZl1ey3C8SZP+HH7xT
# DATA kR2XP+DjIfQdLHDea+Di+zHS+aTkPUbCT9AY8mhgdyR5+s1xyLwbH78ScDUEFez+A/dNMsY3nV/0JsoxLvXHUf8h9SlsPf0wmoTx
# DATA Yr63t48+jkwl4TGBiixTlA4U5gm/qqqQrGB9Q7cCZhN4uV1P8RQbmveGUxQcbYMHmFBvAsKQN48p0+8ozhZKI130JhE1ZMkLj7nZ
# DATA 7tFj/LEC9hn6+4ZszNpTTc0J0XScpkI/gk5INF/u7VP6U9zwRGX1L5G9H8uBi+A4/IQyWaEH3wz6oz21+ZNfNCbQnAZCasejC2UI
# DATA X5GfH3+i3vgXMgJGKf/d4xvojfq5H3+iW4nqH7vjwQC6L+nL9SVzZvL9FfIq48UgTFU2sgGRfqX3mU1y8/uaRB8tbG19Q9YecKfd
# DATA W4IX1DyTN36881UyzAdSHBpg5DPOGz051Fndyx5f0zZsL3ifLs5VVJX+vEN1UAHkLgLVNLXdO0YuoFJ811t7+4H340qFPw9K6+4w
# DATA DUUIOEUxOR88vFqFkUznqgijW/aMqVazD30xG+jN5LkN/KreX1Pb3tfvcT+UZyQt3tKequ3sOBNKgOI4rHAPfyL/5s3bLHjlbTx+
# DATA lBk435LqZqOfTKWYhzc3oTxMbWhSQSMikRUM8PEr63by2dni3yVj/FEywM0gyWf2IL/rkVi+rTNRPnlj26iCIBkbr4VftmX7QOXl
# DATA Y1CBTgh7iLWZLGyynA31qTOgrEd/JXw3PaLJIKCPxzDeM++liwUr071lg10dmgMV6y0LZpPZjbIdXT+Aq8ZD8zc1kssN5PVpbsVg
# DATA jG/R34vDvXTNt4UT1VQ/VzIzIXPKr0oten/7t5RrGASNX5M9+hO/E5+EyetUeXumiqkjpEzipl+Ze5pQEgrOdo0TE3Rf9dCzOgQq
# DATA NW90dME2DSZvBAkQXbcHzXxuMkvksux73/mOt6ezdveuzgkyxQkZEzD1dveuKgrsF7fIsh69+S84C9Ld+OO+lOXWLWkoBXawcqir
# DATA n79kcAff9uWOLFmpD4yO1cwjKcYjaUPcYBKR3/bVPQX3IWmxlXIOw5QdB7W8btE1nZH7EfqiZRQojmnHrR049xC9CHlUZkqVrBPZ
# DATA z1scblSIY2//7j3GjB+/8pY5FIZucmsPsO/jV6TrUfm/K995DsjdfR6/hW11e/7+LRT4339X+Zj+N31Dz5LjeM6hVi+YezWasdyS
# DATA BPiwGSVAD61/D4Gn2/lbs3fV+F3/8RvrQZ2hHZ7rT6RzywwwO5DpDma7g9nnHcx2B7K/0Qeyvdx2Y3UO+rk+qG0iZ/xz7gTg2Dq+
# DATA /WDGrHvwbNEAsib69HZ2O28r5nNyz9d57hflVON5xC12oJTzLxHne3dopC12Q71IhmyYlYqOrHdZK3hyIRjzt/xB9eLilXTpfozK
# DATA lTctp32dDRXHvveDlbUvhqmEBwoH/61n+AuXgytgdo+b9oDaHXww1F7AQ8l8iU3F5vmZ8Aako4BPxGqL8tSGC5oW8nHkRY/8moeo
# DATA roc5CKX5KeeDdylFcVLxfjALp3zOd8hn9+khdZifjdWjtEawOrJJT7YhsOAT7qY3Q6uBEpoq3oAdmXe8Qoxb8wjweWLONqEFAtlH
# DATA OJdmaHj+CsecYXA43c3KEN77CxPu9aa4zOxH8o6IflrMABvSigcsxT+mDKniIYI81GMGQGqq2xBcjpkCYLhICEUsVtkQvpmHbU0K
# DATA Dr059HYeestbmOPXcfw6F4VtGwHidfHuPMAWNosOAq9BbBPEeYaB59lxvG1zl9jd59l0dTkkx+sfjD+wKKK25Ohr3NgYhATHckxA
# DATA V7KKAu5N9u9ITFR3wCmvR6GRJDXznBmusiscFePtH5UmbyLSXNhUfN4QhYuTgPcbNdVmknDGu48qMrLf5jwWsipRCGMO+LZDRvVT
# DATA Jp/mgslmvdK6wmxKZIR+1lEavnBHAq0qU/oekynz0J2YB/wscz7efK924Ffv3I4VKize01T3NLfcU6uqm+hDdtdtyVZWFIXVdW2q
# DATA VTB6MOsGc5vyiGADP8FAIpnQe3lPsCqnWg2F99KmmV2SkSc65hfNyE/PpQZuSxKYP6naknVaO5Xskt6hZq7cswBngAmZNQDY1FQM
# DATA GqXbL6hUIH4xgPJdcoY0Pgto1FFrq//Dx4ZT7vkMFI2jjRLBkRXv/mDg8ZlYBQtS7T4zDOm9gzUUxeqJiYDxtAvQr0ugl0GpAHEa
# DATA cfBG7MKgt80W4zH/uMAyLDn1KNHg/4dpKMw7QmIjvD9RL6IqFqp6TSKlbR4LtilngWAJgAVDaYxEmNdEKaaFVKSpDH6a5Yrx+hgE
# DATA +tYoBx/YC5kvkyuNB3hpEm6Nbz5qth2gA84OOJ8HnAsAySFnh5y3w+HngLHyQ3obd45UOPOCgeoNGWwucDbCuRieN2ZEfBjOqUGn
# DATA R0Jtl6deFG2xeAi/FSsKyIwpUfgQiyC5EJ/FdkVpBbVl8c6ozvxzmshZd3bKcV1CZoakEggG+5TAtxhIdpkMOx4Osf0LNH08FqTe
# DATA KD6hnz1qIXGXXNcVT4ELUFpS7o7hdzHOxEMeGLjOLfpKiVlxcfJObx5wNPN+Anc1Np7OlMgu2jsclAv6hHFApHlCI1ZWMnjeMk8Z
# DATA ZEM0S6YG45S3iwHpoIhHhMVSPaoNqPFGNJpxK3Ex5ZQPpTBlUnGEEQk6HcncSUCMjpfFE0KNc8UuGAAVPPQ0U8iWcr4RLHkk3l5Q
# DATA tKGEKtHGuowPVPxxGIZUrEE0ZGo/mt0BqIHgEHsYsQ+BzGouWzBYR5l+QVfELwwBvQ9ZzsdjnUIkyMiKtWkRGCRT1AUxiK63WIpR
# DATA L+ewZ2wS3VLID8J0TQEFVuRMeJVQ1Zg6oVSOW56AFR5GNkYXZK+ThOtALJq0pHEklOKCQYSzd+LoBKcqMkmy3g/A/zKgSiRcyNgP
# DATA xQfOWxCY4CceSsRVh5RZ7AzWPZF3Cp7UU2lNdTqMkgkvjqyb23KhPqS6kfk4tH5nOEZKMMmwrVMPMug5W/xOJX4t91N9sDkSFFDT
# DATA 8yAVLMyjk/euJvek0ZXFHhhKK8lvE0OmzvOQ4TGmBgR8qaWDxTzCsBEkzNM1UcyTzH4qAwr0pSRsTAgB19WUYmNp/2oan4h9opdQ
# DATA F8EYCcJWXeA3Yk5/jn2VqG3pi1SgGUIJPDSybxNcYsUV0PmplbGlIRobka6EpwsJNTdVH2EkqjApITU5DkhjR0awwiCbG4Z5ijBd
# DATA FtlkzXzCppW1cL5g5m8g2n/ypGQ0dOZHEPlNlraCzv939ovT359+ffq/Tr9QGjlfnP6J/v/52a+903+Fpg398Bn9++tV6Zz/QT98
# DATA STd9iftZ/OZPZ786/cKjL781IjpfUaJymb9CaOfnZ78qeWd/R8/RM7gN6jlf05v+wDI+/0A/iKbOH06/PPulzsyf6Zbfi1APxHac
# DATA ls4LMJvBoIzjSzTg9OjPPEeafRTGlE4S9TUEq3hvPpqNxT+PeUQMZWxIR9GMRouxFY3QgyNWEWdhFjPI5kLxeKz8E71U0/xuFdXB
# DATA cqJKT/UUJ62Tn9/oEeSmhXXWtcz1yetkpmNuBaTLLhcfGAvftLn7HfnOHv2KFXbYrym3HqvNrXCmTmBnx2a7eokdrL2HjD7ROKUs
# DATA xMjgF7WHgEwahjlgOiJ/wvXIdPvpHDPVwm5lLc2JJMyhlGi+oq9zvvltDmiu6VnPSmbn/GI4nR2HBK4DCWjBnUsCgJckuHljzv9a
# DATA fP9Orv+inv9mHL+Y52o9ZBo8z1/vug4xHqsGWIon/+o15V0V8qDXTWZqJVE1HtVZgpcq4ZtQqiZVdVPyFAW2l4yW89GEU5EDJlxB
# DATA u0rwqCbLFiJpIB6zvMwCK7VgSZ+jtucqPivH5IbBcQyvoLRmdI7xAhE3YXdKD2rEoM7VHWZ4QRSLEPsBjDgJpnM7LNaPZ05jx2ns
# DATA OI2d69TY2dWr7DTN2RUl3zDkvwzivwrA79R2nNqOU9txajtObcep7Ti1Hae249R2nNqOU9txajtObcep7Ti1Hae249R2nNqOU9tx
# DATA ajtObcep7Ti1Hae249R2nNqOU9txajvPk9qO3wwuq7bTHjaH/RdIbWd17XknzR2uXVV72JXp8btarRxDWrNRqPVGq5PXzQnDzlAJ
# DATA G+FwI2Wvz4nWW0wD0udUfUmGqTJqjVZexKdOFb5GGqnd8Bp+1YO6Ta3ZHdc6Vc9vFVR7WrVms9NbVcpp1L1GrfujWrcxanSOfb85
# DATA qbVrXvVHtWp91Ggf12v5LPT9QaPXW1OIZqeaFaLmd00h6vkE/K4/aK4q9lDFeo22P1K1aKnnmAdW1HNal1DPYYu11HPI+HPqOc1G
# DATA J7iMek5zEA5rmXpOy2/V2gOjntPv9IaDbqae02o1a53rV89RNl5mMzZ+oS4KOtrd5m5aF6iqsx8pdY9PSh1GUrk1pmZ/dLiz0k7x
# DATA bSrAbYe2BGKou3C04GrkduwUV+V21ESzY8Aq2viQd3KMgkF8clD1EN2oerolcwI93K9XX6HD7gaat2X9JFfrhZtya2XizgtiOIcb
# DATA 9gOseiulkrQuUivrtltSVkONcm26o2SW0TD5Oz+UqsaMzSo+udY+ByPmKs9uTFUYPXkBCnEqO05lx6nsOJUdp7LjVHacyo5T2XEq
# DATA O05lx6nsOJWdl0tlJxoKfsO6Byz+sf1NbOeu8pjKcclvJbbF/cMnlkzPY6k3VMZdTganjkwyt+gJyO98/Mqt1Xcooz7UDkW9ZPXG
# DATA 7BZ1QIPuYpx7qESC3sMxLun5DOXHSz6do99azFLF+xt1Bt46lMYHz9DWZFAmC2V9A/3w6jaPf0VVYTCzKSovTlXmj+ZZmWl0/PiV
# DATA d6yTd6YYNFyqEshEt3DOxx1Bd0fQdz6Cnj8Q5s6iu7Poq6cGN/JtPg9n1As2nustNjkNR/6YgBbGnGZsKYr4NhqEQZqTbuET0WC2
# DATA hHIRe5qUhjM5J6yZVHgrXeG07K5n0LkIzM8IX87kfIoSlF6FEOpM+Ph6TLuI/K05DKp2Wa3y1yvsChPkT4oNXhGH6x8zPnNzhbfb
# DATA gv4z5HRM9qLUqurNLO8GEDM1unzOc7xbd5jh035qhaEdiBKHOzGgyX1M7rqJ0F0NqZzW99TnzXfL8XpmueNPm+/kMVfRzPbDzffJ
# DATA uM3l509bSOXloKmmcxccarO5w8Vs4XLPWQLi5zata/YLovU81Ol5gHzSdV6sswLZJof1zSggqJotL1lwbfznb/67KUcx41b9z5ii
# DATA FGPOOJhl/KtqKZH3pCULUCQAo8VMxTAFEzxzUYOtNCIrZFGmYDYjm2R+XRqY0ftoEjudy/F/8LHOwX+keWiZq5oXPzTJ7AkZtzos
# DATA rmJeds/MTj7rrpEdrDaBM1xWRTE1o49e0gWOBbOl0L2WEECRtfVCTZQZ6kUb6O//5+YG0kYvzfM2moEMOdUN9OFJTH00oYHN06f8
# DATA UgVBaExaTBGJJJc0q3hvk5cHyJnEx0JIQWVgwgEQGxyFPKyigWT/sGqnULNbqNZ6+lYxJbixdjHDwkWb5R//x+ZmUUOMtIrQgfbj
# DATA hCYjpudM1URYLvM0p8ecrsyrLJ+8WYCONRDoIAy+QxrD4xPVRHkcydTsDItzftC6HM0Bop++lewS3VhDZePyhUe4X29uKT3GS1N9
# DATA FCQTj3d3ZUPcCa6JOM7gGFzY1DJH1DC8foGxLhR3Px0IlUbI7LHgmQ6nEMGRFlCzgV7Iyh3RXDg5sDvW/plVJ56+fbJi3FjrPI0H
# DATA +r//dXcP9DqcbJiIS7B4wCeMqylfyUOFtLlLBWNmLw+8yYL8zzhIsE9uBvpkVLT3IwGPysEQRIKGgXQbtPjTt0Quuy9CV/mnXbvK
# DATA g3g493ow+wCtkw1r8PE9qqIJuGzAGdMnz4PJATNCB4OfBNifoyw+RWMljMejSTTGeQPUFFgqCKl/uoiErQYsiEysIg2oGaGvoKvk
# DATA inGpBsqDQIlo2iDQXJHqvvderGOPmlOIZx8qJhgnosoIBx3zIK4bVhH/PI120MtB7uLEuV0o7RKhNBc5e0kiZxfV634u2B1z+y+3
# DATA y3bLnJsc6RxbNQlRHnFQa6Ny93PKAvkCkaadxw1t73u8DhXv1V5y5Vrea2lENyl6r5Zc3WbYsSX4gklQxasZSmwOJpUkdiRskCex
# DATA CVxkQSal2qcCwhOIchuav6yhS94iFflS0AJSMtgZIUVIi1zYa6xG8XOzTWZ8mpfiAn8Pka7pEUQDRWBceHsMFbjFLKiFbxRn1oGh
# DATA EwWszkhFbSZRj2MmhFjn0lqY9wB9e9iIC77N45w9yGY2qSzergpO1GnW4YW7UNcWarjyMoFHOwkHHx183Bk+2rbm1mHdOuxTosaN
# DATA IPV61mHfFd1Pmyk6Uzx8NkoVN6ESznt/YF58bDC3zKl+yuS11a0r64XZQlK2PLZpbdFe3rBXazbdXwi0F5YSNj2VC//mYtqbniiG
# DATA KYth1k3PFaNnxajgxpXTXCvwJivkFOY0iAZsD7LQ9OodTV+pmkXdC/1y2XMqWuLqnKlWOi8uguOQudbfsxGVp3XvaVC3MZWEzPSr
# DATA d1AR500Fk2WuA724EuJYaJqzEuoMI32qkGo8tt8SzrQ/kRknQ/BQz6SMiCT1H7NatWCoQKnRM3juDT2QYGyx3bOnCEJ4AmAgu3rq
# DATA IyBxGXtk3XEgoWXeV045AXE3FmjUE7fj1YbL5o3rg8aZrWV7C6HjqccoaulCC5+vAf7NQcmWOCBTIcWTnDbgf1cifl+f/on+/ePp
# DATA l5Dh+9LDN5bl+xpaf386/QKifKvqgP/z9M+s+Pc7dfeXp195LBT429M/nP2fp78//fzs5/TsH1SiXykJwa/OfoFr9NvXZ5959AWK
# DATA hCIECGVC5EGeg2Ah6wb+2YkBvgioPzd2D8MTwg48iZ4FoK5VIgAY1SdD0Ef0QNmlZUBo4MOq7H0lqxv3WPNADc89PWjpMXsx49eg
# DATA C3F6BDL6Ej8J54vZVgnA+6C68AaLFJtdqD87AcAc3tejxE3r/602y/Wp/zHCYoWV7NacvRX1zG+Hy3AWhYQ29P1vqgseWIYgoR0n
# DATA VywDyOxhLAm9mLP/V2e0qIs5JcBdm/DqpQBprMEiOPX5aTTEoMNi8CzijO1ySfwIHDohn10WKA/ACiukwa0/xxaGBVP/y4+p2nyi
# DATA 955oQ5OQKiFx1rjBNC46mq7IAu5ulpuxzkrHe1bigLsXxokEOoRwdQhBSwNeChi8HEHAGwMF14AJdoIEF0YENwsIxESL1WFgwHPT
# DATA q65DEtAqtVr+2pBFLS7G4YuHS+8oCQaLQIn+pdnqA2gM82tsLDWYX5RYyqZPLM0fc+gJa21Mi5jOwj48v4FiO4kDGr/OzNxU4FT2
# DATA 0VEFDiFfxgZYjodlGCePs2RDFQ8stjg+GwhyQIyOFfBUHpS2Goo/S+hSymupqrUVfJNFQs4s32iqr+K9F0JATi7Ipr0HC8CQJF4c
# DATA jbzFlJppLmfY+cWpkxF0MoJORvAaZQR3dkM7TZIuCqhvdI5wmSnCVc4QnKqgUxV0qoJOVdCpCjpVQacq6FQFnaqgUxV0qoJOVdCp
# DATA CjpVQacq6FQFnaqgUxV0qoJOVdCpCjpVQacq6FQFnaqgUxV0qoJOVfC5URUM2+FgWLukqmCt44eN4AVSFSyuQO+kKZgXz+s2LPG8
# DATA dtWI57Xz9Troh43BcI36Xsu31fcamfpeq7uxbrOGmdSqHc+vtb1areF12l63Wa41fa/WqFF70VW/7XU6BVm+dqvb6XXWyfLlssz7
# DATA MFfzSy+0JA9rbZPfZl5gshq2+u01z/u+nz1fr2aSiZ3dnq/LK1V9Nf2svnZ7vtG08l+36nvH9zc7luRjo96+6PtrLbu9a1n+6zvm
# DATA 37YXaVt+vLHb4622XXxb7HHH6pdHVPFb3Yu+P1971R1efxGRSOkkWiRSxjJLJLLfDgbtWl4k0jxiRCL9ar3X7OZEIv1eo91qZiKR
# DATA /eqgOhgakchGv9XpNDKRyGFt0OoMr10kcorxvJw+XGbrHHKE8ji8gnUH3wp1aMzF+MG8ViPCHPSRl9FsBtP6NXtYVIXbyVTAXZTH
# DATA 91Yq9p0a5eymWJnLqF70ULqI0oL6HlUlj3ettUrLUjX07GpRt3l6V0u+bvSsFfvkc4HWgqDjlh0Kaj+ClKOc0g+T8ACkl5tVGk09
# DATA lArF3QL9io1c2tpeHEwxTSZ4cMVMBD75u9QUp+BUIJ0KpFOBdCqQTgXSqUA6FUinAulUIJ0KpFOBdCqQL5kK5KqI4yQ4uguoR6M6
# DATA zphRkW/LV32SBZWgJBfftRkF0Ktu0dNkC29hQ+Rebf/Wx6/8x28qrHh4fy3PAD+zJ+kHMzlsgDdSMvsmHR/p/Pvnks7r6PF8fGkS
# DATA TBfDgHn65VSXnEek7jyTo284VBWI5EL4iG7kw58EB1JybTmFxNwZHXf63p2+P+f0/ZojXO4svjuL/zRn8TfycV7rGX1hRIz5IHJ2
# DATA 3FvcyquGn/PZ08fcBFeneDvQqJosDPmArEKde5PJvlJJ1D10ygGQjNBPJ2GGNXPBMFq2m3kmyUk0lXWvqmKd5FUgxTeJ/Tb862Y9
# DATA ReOUbVO5aL6tREzW7Wsm935zXeZ9K+udXMarlebmrBt/b2ddX1R2tDcIj5KQpurnlMBKy5TAvmZK0Fpb/XW79mv+lsrfyNCpewks
# DATA WgaIF5Wd0/K4rIdIdybSm/UR9xzsw7xpvr7L0KsiHFnvLbNObt/AJPtCny/NHaZzGUrkSZFnNCaRpcE395Yi5ZgblzTvAPNX6NRo
# DATA HCEQqAAi5nszgQ2DCHM/fgwcwkypcRIsxfFIc7LvTzWxxtEiII8zD0OmBlfEFp/SAEfwC0frFSnImhztQOD5zTuwXvCKDlk7ZH0O
# DATA si6AJoeqHarOoerN2krPE/NVvhcEpr4M+dUPob9n2I6wip1xHTGfDELiJcPfJNLF4SRKZ0xB431o1FUYvDNvTojI3EnIyqwlT+/Z
# DATA gFcKZ1jGT+gR2E8RUecVHFfIrsx95PrfihT10ShOop/GhvJGMfgHXhoMoa8TJgSKmILJtEo6izOGdKYoYtIoNYsIg3TJnncUT0KQ
# DATA 8vBsgnBfSXQyhIoH95K3JscaAULwYJVSbWEVQbGBY6vChilDDtsMQp33d0DMkx8AsXVCsfZADzIbEA0mWkwDBjZkVxXvtWgaw4bo
# DATA GS2zq4HANHw0ZyDJSyqoIDWOxinCVmqEVRBITGDCL7OEQteBibVl+ytbGGEcH+kSfoATzdJuYla5OVuEBVmwf0QZWZHRXRAKr/FS
# DATA seXziJ8+FEvL/IbeFCn0rynzvw5B1c6F0IykLHrKcmEenwWD3Daqd55uK9T7QuclvSJcKsoseOrZhIcwKaOwggn9bC9rDw4AZuA0
# DATA mBvCsMwfUV2QwVIZZcKp+JSoyrDLdYz9JWzKOEKT2Aa9TBEb59w8ogTmBA6jAdRgK94bMXdJuD/DTAYSOAUYhxj8Eis3KwpIjKzO
# DATA 5X01eekFqrEXFoO+WU8xmqTmijiJpVzQJPtqcpZ/nn/MT7304lRuWlXlKZAaz7KxjBULxHIzUXtFs/9U76sZ5YlxsFTS4XmoktJI
# DATA eLXv9NmFslzPIJrI+HO1b8A2xXvvad+BMs3CaT8aX+1beA/3m7oH6SU0ewS92vc1RcBiGJo9Q9TxGEtOqbfl33V7Mb42Ddpv3vzK
# DATA KdG6qdXulMFuIvWNn0hdVHr2+aIQNnt6r0PDtFjZV65guobp+Hz90nFOQUE4gDkMmecV3iKv+3zxKL+IFKI7yi14uY3lGoRndKtS
# DATA L2ayUVmZHGfT3pJ3BIbmbE6DWZgXYAKMrVZmHtqnKbDNHyusrZg0pfPCrDSLJhQiCRp/C4FuzmoJvRyH5xNJwyYnwUwLOezUBmta
# DATA 9P0k5Ih6jg07DdNUaxW+RNAtU7jqBQ/DJCdv9S+nX0B16uyz0z8pDarfs8zV52f/B8tV/W/v7O8hM3X621Vxq3+GWhULUkHH6rOz
# DATA f/ROf3f2q9M/n35x9ktK9MuSd/pvdMsf6fvP8d07/dqkBtWszYJXP4euFf3XaVq9CEq2ZMN4HsEGMjCmwA5Y7llcBKGtiD3BAKEJ
# DATA 0JWrwQlzMglpTDlowePSUAnzDORSjDFO9teKRh6NHClHurZKWL2GDbToJyEGCydgZQNQGQRuWr2q2CLXp10FSuhB4b1rJavYxMyN
# DATA b7DBXY9YFXm9mdr0CyvFJuF4ECx5HyHZx8PQCVad125XrlP1GroBt8AsTHBWlBnrcRxvyALbcvrSI+wOLhO1CmJtwdPr/SDLP0rC
# DATA QRQiGg2NAhpTwwTRrmw5RY2L0ZTg0EJq2JssUhnPBIYtRdW7H83CFRWrXSx1M54pdL1npV61SyGcbpVDAZdGAVqm6hLO/6WIPN2Q
# DATA 479yv7+T29/V69+U0xdjzJfeOPln1VmuQ30qX0RvFI5nQCcEPCDBbDKXFTgZLeejCVZkpegH4mpB9I4TLnP+AGlpVIusjtKACTWj
# DATA twngB8fkJ1NdHYlQm/HWA6zJJgvmUqT8TyKjC7Rde0rtjkCEKcQSdchnusQRc+43OHMJcViAgOWJ2BekAiHK6P+DHLzgfYB6E4WS
# DATA AuKXMIECpKboH+ypAM7Ta+SLeQx6qD4rdTmBKScw5QSmrk9g6jw/stNcZneoe4Oo/TKg/Wowu1OSckpSTknKKUk5JSmnJOWUpJyS
# DATA lFOSckpSTknKKUk5JSmnJOWUpJySlFOSckpSTknKKUk5JSmnJOWUpJySlFOSckpSTknKKUk9N0pSrXqj5bcvqSQ1HA6bg/4LpCSV
# DATA X3neSUfKrhS/5dXbnU/LjXKt0/FqzUbZr/r0t+bV6J9G16Ov+Rrqh51evbmqB9Vtez5Un+perdqZlGs+/dNQXwtCUFTJ1X5vnRBU
# DATA rSsJU/kjctxa+qhuSS/Vmy2r6ZUOkogS5YWrwkYQNsOVjDbaNc/vULGbXq3uT+qdcq3RVN9W8hn2esO1+ayv2le16TWazVGrWnu3
# DATA 1vC9Rqc2amq+OEsDq9nww3VJrlpsq0E5rdd+1G1Mqp7fLNM/tc7Ep9dQs3Twuex36MvqD4WXdjqtut/f8tKLSB1JD9FSR9LZLKmj
# DATA XrVd8wd5qaMh/8+WOqKvwbCakzoa1gbDXi2TOmr3qKoCI3U0CPrNbjOTOuo0mtVa89qljniHSZmhh60lpDKbn33W4Ak9+S91c3sy
# DATA YGsaycxgm8gPe67szTuoD+WCcC0ThJOlt1WBIivt1YA8e1jZNkcPhQ93FSfSSMMvJuBdwF9veWy7894oQmS1oB0L9ARCby5PoXHb
# DATA aNW2atp8/WwujlMSckpCTknIKQk5JSGnJOSUhJySkFMSckpCTknIKQm99EpCQ6UjxEevqMClk7vD78ql0XIgq4cQ+yFwU0rNT2nA
# DATA iJKvLs3VZUgjsrqs1YfeQrqsIDS8RTV0xPpAH1EO5eJJXohI/f6Akuef07U/vz0FKRLAAr2P71uuve/DeB6M5Xwf3/VuMB9VOG6w
# DATA N7x1ciu9tVQ32zpD2UkWd1TaHZXOH5W2zjW5A9PuwPRmKr/n4CA1zqQOMzMPll6A33P05nNmPhF7RgsYinDYTQk/gzZvPI5Ptp/1
# DATA nUSP+PjxLInjoT5/DJ5x01HJ/2IryiIJ06fgNiePmCxRlDlVCcqnj1ve99LFDINqOFA9OkqN8hEhGyVslJDDg3WCTm8czbGIE9Pk
# DATA IWUmbBEy6SeLSe8Q3DDRlM9jp+ZQ9RDB3mM+v/sRQrg5BpOEOd2FQTvtxzE/0V/MQLMt55q3MWi/DgyRLGUfnccuKivaECTrYAFE
# DATA ktyq0zAcpHo4k/Km80TgMrXjKB4P+Kwrck6FpTkw04GjVYb47YiyPF4yUbipNtN2wqzDNOk4la5Z0bkMmMiN4zmKTpd68cnYC8Zp
# DATA zAeDt1KEv0XmzV1Hjm3TW8PEajwmbO4x2uTq0jdHqT5FfwJbxPDM5D5jnO/FOF7xmFE9G8n72JASgh49GvPJXJyNTyve68zWzLbr
# DATA aYEamANlHqmitMEAG4E4LXMMUbH6B/PzSN255jjPJ+RIDK8gtqPi/LuHozR4GXWdYMKvI0fHraMo4fuLuTQuttXM1Glg4Yk3571x
# DATA ZRwpFS6YxU9BU8/iOKlhNH8o6Ul8hVMkaDi2qyQy57mDZHI5XvPXhIgaVUed/8LE5uiEV81s/gEqH403RHBaRqdrIDTPtC2F8AhN
# DATA wUDUy/gIroHT3DAzMqiZqr6HYRY+7xoozu/zsG+wkmKTuDkm8G/OQe4sETejcDOK/IyiaFJuWuGmFTtPHzZOP65vWvEAVZHJ4Uh2
# DATA 9JTiuecGvAmJUgmk0WWOfHl7R+fJYuoHzIBlLmTqHNXLCJJWN8t6ZqE9uuX7+ou39+3zMms/aDKcu5ipeHbW5bnRtLLc3VVBleON
# DATA rFAynu+QS3V7JvGqvucg1UrW7Mqs5xVSt2RNgp70cy4quUMm9YMml+ZChmsr7fMy6m/L6EYhVJm/wltZPe3FVUOVrhalebIjw1n6
# DATA Fo0t1Du8IzMXL3mtzrc9Y7fehCB16tUb6p4TxKdplk8T6fAowUDJT2nJLEy/RTeLb+ThiL8qHjaZmRqR04jZaqO+GerwxvCRrJno
# DATA KQOWwTCpR1oFKjOm57LGMk1gm4pWmTwtqxCY9GfTEsmdOn0Qaha0HVROvznY26nvOOy9PZrvgPY3EmhfVGXnGROh8g7gbIPsKgC1
# DATA RWiYdDDQEWzDFypF2KxC80zpU18IWkH+7xVrGhWIXq9a0WiFKnetntEO5LXWPuqMwhbfQhBXxsGwZBR0GGUt0pECWAU7xU5xaVm1
# DATA W/zOqH7vrSTCug12KXIUkS5Boz56BAzD0X85z8Vqh1Ee7tAEErPAcN2yi2LVFCJT4SdVBxl4C5eCPHkAQ9NSK6JqUIvJrp3vB1iz
# DATA Qs4J3xVyLrS7ZlGFcsfrF6ZPCMeoXpZRGqQ4Tobt2dZqEdOn8tITziJuyTC6/Y655WNt05jVfzm/D7ASpBbo9PQ5zJOjBvmFPV4y
# DATA GZtVP8qjEp/ECgQWwTZnlF62rl5fGu5OSzmIgFsfOjyWdtA/nX5x+ofTr89+dvolRH9Of3/2Kxb1gXrQz1jD5zP6DepCv14VD1p5
# DATA +PRPZ7+C3NDPTv989tnp56e/ox9/yRpEX5U8+vTF6VdleuJLJO3xPV/TPfQOkRbaKCZEqeMtn9Mb6EYnKPT8I+ofgr+M14l5NFFq
# DATA YcuSLAjikgy0andqEh5Bf1nTOcvCv7JX49wTJm3OqUzTaLxVQ+j1USCsBhZluNMRstC1GhJuWkloXbtcn5oQbwgYxTNz40fqwnpN
# DATA oWGUDdNvRXMTCb5iNSERNWa8ILEiS9HnZdcR2qXFrlxN6L4nwusQAi/PF73QtLxE8CPsoZ14shO84r0bkwVMjRAiNeIx+N5B6YE1
# DATA AubwACwL1GaXAJ/HsukjQfhwwnqMEqxj8CVijSCJLYoHbTfJzSBmTT97VtJB24vgRIOcp7+Ip9c6QZd08C9H6OymnPu1+PadXPvF
# DATA PPv1O3Yxy9UayDa63lxvuQ6hoKxkINGiBNLVPM8RccNmTb35T+d3YcrOh5xYTkQ3IBRgIv6d9U2wBMZqK2pLKL9lEkypdKkpt5TW
# DATA JC8yQ5MZDWHT+U6yQcBXcxzkRz1QSsOERrvM6Uey3K8XtpAMk8mxiJFRAEpCqSojibwUQeWS5eljyPzEQ5EuxovIEL0HcxQ74ohH
# DATA NPSoVz0UNZQTGiiwZxB9kDcYJKg7HRB16kFOPcipB12jetBuPmVHUfPzMe8Ng/fLYPenhe5OO8hpBzntIKcd5LSDnHaQ0w5y2kFO
# DATA O8hpBzntIKcd5LSDnHaQ0w5y2kFOO8hpBzntIKcd5LSDnHaQ0w5y2kFOO8hpBzntIKcd9NxoB4XVYXXoX1I7qNap95vVF0g7aHXd
# DATA eSf9oCNTZN5FmNeaGTTDwbC6SWvm3p1+lAD/i7CPLwVRwj5tJmlgeoNaTSkM5W5vVRvn3G7p/FDaHt3j0W/lWpf+VunfbvP7dH1c
# DATA 61bpWsvzaw261iq3u2W/4Y8a3Xd9CBa1O6N2Y1KrN8uN5qi1LicNf1PGlYDR7aOcATX8GjJDb5iUa171WCR6tlRjOOx1W+slkqor
# DATA 5kl5bvrVUatRfRelbnSbx43qpFFtlBtV+lSUIOoG7V5rXdL+xdWAxOa1GpB0H0sNiIrRb9fzakC1dr3T6NpqQH610WkOcmpAfqdZ
# DATA bwWZGlBvOGgMBkYNqFlv9zphpgY0HPaHnf51qwEpULI+8KHLWsBayhNh41p5Owrx6Ga4nezeovCPmSitmxTpMBrmuqVGpcH6Pz7r
# DATA /6yuR7XymdLgxhqmBbtwQajGg6R8hKkx9Cyqg/CoZK292589vzt7VPpWvdpst3oc9tsvbU6pe8GkdJbTWdi/qCqRxryIHq5AKmtF
# DATA bvPiuFoKl5hwOaUfJuHBIEgebtYeymq4ZGd9M+YowF6xIcZOTknIKQk5JSGnJOSUhJySkFMSckpCTknIKQk5JSGnJPTSKgkppZ8P
# DATA rWNd2Xnu/DmuogyP6AbJKW+qI60uhB0B6EZQ5+lPKizm83o8YQL0lUPefLwNS0nCVhXgoEo8VcfXNCFt/qCY9FGZyOmTFu6Mszvj
# DATA nDtq4446u6POlzzqvJF88HqOQL8VMdcFn6XlEGTx9Kw+Cv280W3cBB+3ci4wHbJXRRmOUu71J+dRNJtnzYCVXTEkzZ213NxNm6S5
# DATA VqvmaZqbW6iu2fmB0kWNXnzhjmBZw6Is92QE1/qhOzEPpjaFdIuXez6gsU/JC7Gd3LkdK5LANU+0uLrIt3i3vXkSPmSuyHMfa/KL
# DATA bBgwAaBh+uT8s7elNDsQVb+p7RMm68FkX1yW6nfDIF2ANBoHa/tBkhFUP5gLJR+NJHE8lxvkWDNofYIjkD0jHnVCPqvi/ZCd2zg8
# DATA JqPBAIhBdaLS5m6sxGnixBAPJTHByYr3AS8ACDSSB5hvURH7kTtZoqGpIaJ5jr4aYlq5Y/tyjtRLFjjjjSPXAQ7Yg8PR+HPwBxJi
# DATA I5vlxk9pdrZIZ6HwHzJjdjBdDOGIE8ylJEHoIg2i4RBXFj3mU4/gpykxlt1Zh/UUCQEVYb4zwfU35Zyvo7d28NWCrw6vvhR49aLc
# DATA 1s+YsofXtbMF2O3c1vfJGzFoZADJODbNqChYRyHdwnF902Q/LwTfxXXQWq/a9ZVTW6/ldLosvXW26K/hmCAKhX1CKIuyzWWk1gx/
# DATA lgRpRFCTl4LodRXvNeENolmSkNWEwRQQ5SOQCAndSwrnxjKjouDI5gYYRagr0sTPhOFiwjwE6h7SG7RiyMUM5weaiMWwOplw+MvF
# DATA eJKrGQeGHBgqjKkumueiefmxcyOKesaEhqwHDOHieDwWnv2iYLfqJ0GaUfhVvLdEp5tR0jp6vhyX3yyJ++EAatxCRRcnny5CieU8
# DATA jT73/ciIOhs13jl5UK0JOInmIjUtntRjLhfOwYI7+VGwOCKv+QG5Ya0WWOIEBJbIco+Sd8CAEQyHCIpxqCQLeRo//fYU/n4u+rUL
# DATA pRYRTnrhACRog7CXkEcWVWR2oUwCiB1KW6Wsxftn9IwiBxyQKSAOypyCChqkGl2AOQ7xmkSCpYp8mjDAYBz2gqTivQP8hGySkVLl
# DATA BkoIbBBggIEkQm8sxGsjJsZbR2TIH1OLtVBCsilUrz+lho+G4HmbhFj7i/pbxchHzGrNxjOdI4LDUWRT5I8gyhEPh94RuSxdRNkn
# DATA 6Y0XVKn9AIyNbMeQVw9OgqUEpnQ+VRumOqzD1cd+gJJROad6SYWBG/ElZuE+VLSGoMJM+GSBMlxjzjlhjTnsh/VGvB5lINwYdVal
# DATA Zk8jvgU04awPnhFVg3DK9CyCMTEVPoIyCdM/RWP6uaTjUFyATGynHyTJkpkb71OdBRy3UwmJwryIx2kdn+OAKfmySnovjLhUEidW
# DATA 7JcIyR3F8cAKt8tbY+po5A2H0tfyTXg5sW/05SWzPtIY8+qFxb6Rt6sW+xZcHkkHV/yF0RTC8eHgGkS/X4PmvaILVVtHrkHj+6MC
# DATA C+m1vInFvd9B15AxhvyabMtJRTHnat/Gp4A+MiqJWCGaBVHiPUS0OFgt3XUqin8zpjqWuEwcJIMjxNZteZn/V8nIfM2iLlCH+cI7
# DATA /fL0X88+O/vVqp7Mv9B9vz/9rUi+8F2s/AJVmK9P/0gfP2ctmS9LntGX+fL0D6efQ67mS/xU1k996dHXz3VSdBu98Odnv1DiMpSP
# DATA s7/3WGPmt9CmgQqNE5V5AWQap1qzayUWNwtjSEArzz0XgunX9XxN4h5HvG0bTk6JhjF3L9MLZ8pdxvFR9rQrXEwHW1Vm7vMt2Zud
# DATA xkxuNmdGhptWmVltl+vTmOECmru+ByJxquvxsHjfANzPRtAL+33nSbC8SmkZ6gMpYexECMxppgE0xjMxNIQTl9neVFeuKmMGoUFE
# DATA MJ5P7AnUIfiKp0ByHz3y2C68D3h7gIRtj7A/ct2mctE+BEe7ZvpGm03DOXOaY+8H+fB0RUNmm+VtxikrfehZ6cdsy75Tj3Eu/alc
# DATA upaTuZQnfzlisjfnxa/Bie/kw3d04dftwcUWi8XOtk0+wx5zHZIyxYJmyjKGcyLLOdVmGCiJGYTfmG4Aka4pNWkqq7UohtHPELcK
# DATA 6YnjKGG5GDSWlpWhkgcpLuLIuFEUxmqoONYLiMgsgbY4tispHsk2M0wT6GNvLBG3oyTk8wBS7Xqrm4qtk/cHFQJ/P1eP5BD+n6sk
# DATA sTBDXmYkTJxYjBOLcWIx1ygWc47P2E0S/lxke6Pw/FI61U8Fzp0+jNOHcfowTh/G6cM4fRinD+P0YZw+jNOHcfowTh/G6cM4fRin
# DATA D+P0YZw+jNOHcfowTh/G6cM4fRinD+P0YZw+jNOHcfowTh/mudGHabUbvUb1kvoww+HQHwxfIH2Y4przTuowdrXUq16t2R7V2/Vj
# DATA v9v4Pn3P10iv3W43BqvV2fS9WqdKFdo+9hut79P3/HNkm52e0mXhtpS2koZbig6Ln+OVaHTzbdxoFDLSC7vtYoK+X79sgoNq12+3
# DATA VhLs+Febw3qjdrU5bIjpXF0O7UahtryCOrQa5YIJbmhlq1GuJId2o1xJDu1GuZIc2o1Sl8SvrqdcMMHze8qV5NBulCvJod0oV5LD
# DATA XKM0G1fbUy6Y4Pk95UpymGuUq8hhrlGuIodN3+rL3Xwr1+qFFNWFRNV+0fm3wnpBiqvVbQSNtWJp60THms26JTom6SdGEswCKTrV
# DATA Ff00v/l0CTQ7XSuBZvfiCeSK0G09ZRF2S+AiemaC0bSemcA9S88saLQa9TCvZzbk/9l6ZvS1Gw5zemZhZxD0BpmeWbvXajVbRs9s
# DATA 0OrXgk6mZ9bpNwL/2vXMVNRDbWgwMyEJxhOW5ACFFb3Qi9Rmftbhlco1i/75lIs6Zt8LCcRGQUlyUtiLsiY5OxDJizz51NW67/nZ
# DATA MNOX9bvk9O00OT4Kd1sqau6yOG2lWlx1tmMm2kbyYWdfJvIrq4e1urVIrO6t+fkojDZX3mM5CgbxCS/EYMWt6mmbs+q2ywELnhWb
# DATA 2dyG/XR6Eqtqu7pZA82u03MiGlZtFWySJ8u+E0JzQmhOCM0JoTkhNCeE5oTQnBCaE0JzQmhOCM0Job3cQmiPlXVH1HB3lZQZPlOh
# DATA S1wkdRFH91ARcruwbt6lgY1sZg+mFd2tHkZ3+InD6Nat/ce4yLcdRsO9k2hK6Ipw2HI2j18FiP8AohiTH3E6+491D5rdZaE1FgLZ
# DATA a/jdRrfV9rut25yl/e/yH5WF3l1gwB/S7L3uy8Bb2z8cxI/lHcVX7PX2D58wbeZe78fVT+7dpXftHwrlGy58m5O+VTt8EhJYV1xw
# DATA Vl5E/40T3FP52Ke7FfvobEFeTw17TyR7MI676uefxNF0j0crqkHow6Ez3FI/ygLt3l5Q6lFzBLd6JUKPGZJXpR1Hdzei2XGEhhlH
# DATA tkHele5B7UZvkrLRzBGvZYwvMwIcIEe/n2ErwXSwN472D6WO8r/zqjRN3NVQfK9W3c/fABes8vM67q3I6Wkytidass4c/XTMKo5Z
# DATA ZZVZxRwGduwqjl3lguwqG0mxr4F15QPQcWkGkHHMfB/M2WWIV54tkddNqNMxFKCrEgny4iEX5hxZOvVQNiKp7zk22RVFupolSNey
# DATA 5ehqW8ToGL7A9PEB8w80RUGMTt2TidHph1Y04lqS1COBSJu15NgnvYno+nl31oQNmBDoeTcyw+6HJ+GYBtFz7vWr6t4pQeDCvbtL
# DATA 17F5o5dzi76wqnV/pTUaxB+lhB7CgaHaM/Q6BLIMLY7A9yLVDivJ7UbbwyQ2XhovEmj5DkVOBfzbghrB4ZDp00nUgkDiVNH4UBGX
# DATA njp0b8hi6J0rbDGj+j2b/4fKVKeGGetGYURm16a1UVe1wHgntblvAmNI5ksc6HSgcxV0ZujCoU6HOtNz8eQz4/p7wFJDnEkOcUNy
# DATA FOZvQKcRJJtE/SS2KPAWjFAV/11AvWvah7rFKvedcYpZj1LOUIuUMJVcP55MwqQfaR/IyDUJsdKCjQs7c/9xyWb3Hki0qrdEzCzE
# DATA LhO4USOgJNq/5Eyxl2IN/5Y677YKUVV4FpbInxQ4VZhD/5gBIHOFDz5DOi3kdFT+ZLlBCAd15tdiTxPzhU6Q+pxHntYdZqC0n1oB
# DATA dgiaoi9Aa0rui7bhQA3O32AAt+mufgzFDeoux3zz69nXzc+wEeHu9/FhC7oUx6wRnoRQbUgCJ7EF3uVaGHs+pEOro52ZpAMNSka7
# DATA gyPWsrqj6tKui4IcEO+GMf1cgsFsTcmCb/f/87P/q2VKUcy2qlkFxRRVJRlIMl8KGCN8x54JmjwaSbITomlfGbhrwPNF7/5gAGo8
# DATA elq0gProbGT9PFFk/WRor+BBhn/iHVkRRSsmA5vSWyrea8E0UwWcDmRSKj+9BUUYvKReJSdrVIL0sZNL1WvBei5RvY3N1ZuzRall
# DATA 4GXB8FSQeTDW9Xyf9WTIScxKUmt6Ys21FmATwDyahLYo22y84NkzzS8XguhZAUlF9L370QR1NSS0lo4gVsXQG5dqPr7O4pQhesV7
# DATA E+KLeM0gSvuLFA3EKcmi5FXUsulvF63fzXWreq6uVYz4NPTO8UHX6RvY2xN49f/4TR1aSQOqEyweTKFnfgL5ILKtBdUdtYVM8VOv
# DATA Rg3aRdBC1l/6Ic1BKt77NGTT1Pu+GLaYLxSgWCeJzyt6CG8ceq/Zd+AMoYRLeCatNnlVvO/T15ANmdr/ygz50lW8fYTIVfNH5Ghp
# DATA kkFJJLqODZwdUscvC59TpgUG7kCyLxjTTOpQVnxSGQvkbhgp4jSBkh7HhFAefA/cpTgZmDJvaWASCaZalKokL6PfsIQieeNKP4qE
# DATA 8hR6ZMdRTD1EPRzIyPN8DB6tCw0ef72IeOVTO2/dCFLBZL/k42DYbICMgTQwkukQqt1Lx9GM6pM7B48tEDrj6U2P+U11RBAMqvDq
# DATA wsTKQ5N3FM6l6bgKsZCYxpMQF44WIQ8ceDqaykSFxqX5lQwf1+/8Xme/BE2kyJi2GRYlrDE/iWVAlqrFaJyKhKYQJYdRQt7tBKlo
# DATA O2Ya28gw/NJ0HV0/UT2fsCCzOuOdNDThtCKN1sdqckdp44lJjIVcnjtgpGDZCRlegFmLlZuHK7JsbMMVc0Uq6x51MLXAq4mExX8L
# DATA VLTgK3W3EXc8aZTKeVpP34SQSzbbciEXF3JZo6Dgoizf/CjLxgDKc6WokDsqsOopx7bWgjeO5jjizEwoLIkJFUvlTTgEkz3I50m4
# DATA Yp+1BMPzzFV+nn6SdfBDViX56Mu9OzSQFvubPvqeO17XkbN81rl8uRCMZTgsykmsHEmX/tuPYR3ytuW0r7OiWB6zuJtNZs/tsUaY
# DATA w3qOv3B51ErMyL/3gDG5MRGIIAfTpVm1+n58AjnkpbKdVz2+sEB0ilDVq97rdH9IgynAEEBIhoRfxSQsmrDBTdMTmT3MsdHO46Vj
# DATA 5t+PlKKr1qaCGG1A2Az6uOAuI+DVix+FK3pReWt5K2LBTA5AUnUs+nMqpDT7y7DkZOtcxqzHbatc/jPLUv4vSE6e/dqDIuXp706/
# DATA Ov18VeGycOefM8FL3F/yzn5G176k/359+pV39suzn59+gSdw75e4/Q8igUm3f336u7P/BvFKjz58Rrf9UW51OpYvAGTzUo77J+oA
# DATA ohnrUWienPNIUPFkt7yXLmTCKhvyWbdWHuQODJ/BzoQjAlOZRg0xYeUOhzgZlhZGvHl+i4rla0IDJlIZTsIyD+Gk09+0gGWhSa5P
# DATA vRI44Nga7pXhsQq6/FR8QpmgeeIDZZIwwSkiYlcqaMm7JUZByvEaSP+oQLlCME7UctcWvHJ5y/vApUeCVYx2dImHzQECbFogyIxZ
# DATA ArTfiIbDqI8N+di2LDtuQq0Brm+dhpQG/ZxIuH9F0XInG9wMS/K961npWu5UCCdw6Xz9U/h6LW95cRf/kkRobsi9X7V338m5X9i3
# DATA 35hrF7PMVUMmc/nM+s11iFzmyogpeZAvGLaVSgGQ7GQ2F1c4SzD0QKduFPQiXvibp7rV6ImjIyywPCQzSGUeT3aslrkx3RbPbDzw
# DATA OCKDxPKXKPylYPxLdpW4RDUaTUBMGyj/YxrqcYYNayBK2lHnnre9rshKKksq58CCLAhxLpkiBamgDlEBWPlMy7MwKTOqoxZYTHiU
# DATA PbRgAm5ElssE2DbCBqeB6TQwnQbmtWhg7uxgdprJXAAP3xy0vwyyvyJg78QxnTimE8d04phOHNOJYzpxTCeO6cQxnTimE8d04phO
# DATA HNOJYzpxTCeO6cQxnTimE8d04phOHNOJYzpxTCeO6cQxnTimE8d04pjPjTim36qHrLl1SXHMbth9gcQxcyvPOyljWlJvtWamsljP
# DATA q4q1CxVel9+lxvOSZY1Oq9peU+GQ3Wz5o0ZjUm40vFpnJFJnlvBYUY0sEx6rr4i+Va28FiTVVvJabW3Ka6/X6jSDlbz6PuW107qq
# DATA vHatvLY7W/OqxOzW5rXR6/Cv+bzWa1XPJ/u9mrzWO1diA+1+pxXUVvLaqF6lDTTaV2IDg3YwaK3aa6N7lTbQbF2JDbRbnV67t5LX
# DATA ZufpbcBKjlJrtNqjVr16XGt9v1OQx6UBtd+8nIgdjaVaxE6GZUvErtGiYaOzg4jdYNjMi9g1wsagmonYNdutZrtpROz6nX7Y62ci
# DATA dvVus9P2r13EDnuoyrK6ob1rw9Kvs9TqOow5s/svpktXDLrWs6XWlgRdOWU+p7JbLLW1LZaq54RZoqurMirWrKcZmCioKVe3uaIO
# DATA h5gaFpzkP3X+3ejCRVOyKa8jynBiDI28Op2ymnUqe5dTjJMVA7WIu7YJTGivGC/YKDZntcAWbLpqMU5fzunLOX05py/n9OWcvpzT
# DATA l3P6ck5fzunLOX05py/n9OWMvhyzNyopOY55UqG/K1/58B59va1/FaE5Bpsfv/KmOv43MCchcViPlcxYk60fRuM9Tp2V1YQ/M618
# DATA TP+b3p/jNklW/aAE2NQ3FofR6Q5owu3xCZ41id8upsLJWI+m7BGM3JnjQXQH7TcftHcH7L/BB+wvyn743By8zwJb29kQmeSNT7NO
# DATA yUMRsgDB8oi+b+NCfLbn9F+wE6vnse9kgcrr4EYssBBcMTFikcfhHFbE+0qgh8kQqFapD6WcmKEWen+BaAzvYPCOFhAF64WsDRZY
# DATA rN/gPaDJOvy09xZdjUFyr9kPhSaKJRoUuwLZbawJnOVEOZu6Im9A9fOZcpxD74lB4GnYXPhoJtMKxTJdZD3cyqRU6HKIXtviF8y6
# DATA /SAmTzdSp9Vl86sm334vAN2ioelPwpMgwYF6RSh6EozlaH6gDNQboyCsk8AB9ChIhJhCMp8/Dz0PmCT1B4s5imQOQRc5ylfzqGvZ
# DATA qDZMpSVYxYYHCGzC8PBlEAaGSj1ImaVBEWsFLE/Dp9Wj+ZbsvQ3VmwtkDqOIyZhFpKENCQSYKTV+kCgBg3icKj1Go6bDySQPvROM
# DATA QpxfnLbfksn35TVrKvElOrFup+IwssPIRYxcsCpHS+VoqS6Djjei8Wujq/pexH2AQUKgiJ40gw3V2EOLu+qGORFvQhxYgjssggP0
# DATA mISoObBUbpcH1o+Z0clcyBRuG9XzJILrVQGyO6gES9QJkr0mwMSXOCSEl5+TYf28ybC5kGW4uT7DkkeV5Voxy9XNeebQmG26MK09
# DATA fvFtiUztn1vNeRVm/T3Ls782z83LZlkHzOiGd9fH3M7JcZaAybR1yarrtdm2cq3MR2e6mcvzRkHk1xbReGB5NIwWL64u8rvihsW7
# DATA BzM+esML2HouZYSTefTiUyKKHUqKP6KHQuhx3feG4QmHtDlwPDcRVfBgrSGSP0qYqM74/2l4rDWvDAXYD9W4rodCCK4FkEXH/lkG
# DATA 5BXvbwgpDHjeQyOjNcwS7B9gZ5CwrmmNTAlly0DKnYVKJG9m6IEpHU0zRAcumm+asn2DQbjtXR0IdyB8JVC9grYcDnc4fBusfn5o
# DATA Y5Wz092AY2DoCzYLPOR2yFeZXnicuTpFUVrKWEzZ1RiCU/B1Ym8VvA4SnwllJ9yrCiKizw1FECVdRCIzI4dBNnGuXlo9OXspd2xQ
# DATA 4PdgFHoWQd554PSTd9FPnnIMFU9INHXznRJOlikEPm1RTtZhRSv4BxXb519BOauNC8pIfrhZQlLXq4hI3s9F7hHSJpOBKG0SopkK
# DATA gqlJeEQ1ZuKzHIcVSSz6zxBzZ8U+SxaZ8o1023Qe0YRZViB4rlzxXg+SZAlS1niaD48nAWs2MmqdJ0sVJWZSVuyBTCRjiJnHUx0n
# DATA V5MHu5Nmqz+6i2SrS2YPpHj5LcU39atZFOkCb/bljhlA49TMRJ5KKzQz5Qs285ubm1l3CtXMJuifLcnIXgseMXRDv4MhFiAnEE3W
# DATA hBC7XuVILcl64QIQpmheepHE03F8Ml4KJXTCzMYYXOGLzFIPtTlv4MMAOTKj4lM14fai3Vgj5kaZC7bjB1vEjLPxSvdYkR5RFMlJ
# DATA CC1WcjnTgSID55bUSmBZPx1EAc0CJwxQh+F8Sf50gTqOVPAq0D1ZyY2ZyTwvupB3zfTRUrOEQ873EWakHHPjCBgWCCMRXHvqvrmt
# DATA oDfWrpcegx/sPAaTwc7pFlHXDb0pa2+nD5cr46/WtpFmBaoRomkGGaNwEqUz5r723uERM+AowThIjkArDWbGaap16k/iRMZX6Ssy
# DATA uA4DSCQjLHAl/XJ9qZ7/YfX7Ow+ryncRvgK9PooaKEc1CLSCtemSsu6N4TLWYFFwKKItfDoO5DhoSqVvHR1NEeqRiahGmAisMDU4
# DATA QGcyS5ivnkZdaWbOx1X0vR0K9kIMrW9caGjVtO4AJoMkOEEH4d0J42hoLVSr4Jq+Q6GHMMC2UKoc0N4L3rHxDGY03Fga8vQX84rH
# DATA IT+zlq22B/STYIY65yOhej+FjpA9XbtuLeGlWvRmBbyfKkL7zY8pZhKY/ZC8fdRP8xKYX5x9dvr56R9Pvzz7JX3+GfQsIVv5R/rz
# DATA M+hYnn2mL66Txfz69A/0/y9Ovzr7B5a7PPs7FsX8o0hictK/oyu/ZP3Mr1g50zv7xdnfQ0Dz7Besjklpn/7h7B8piV/Q31/TOykF
# DATA 3PQz+uH39DPd86/0ki9P/3T2KyeT+UIESrEtDcOVGhaV5XHS6YHEotiF9Wh6UOLvR9jsjihqH5J1SqjlOODIVWCmCCbmGniIwvVH
# DATA Fe/NR7Mx4AsNpmgs5FoBmowdeKt+5utj8l/SE5E/p6Bpx1D1mHHTCporjXJ9GppslOYubC3kNXUVAVxR3CTTjmJz+wP+6oG0azEG
# DATA SdhVCmhGqWQF0UPZ2RjizG8A/aBlOHfqmbu03TUoZ/IqKa+WRxNMdZGaMQA1PM1DPqLWhx3zsX7v3TBIF2r5lmpsAVEoVldAy9FY
# DATA aWLPKesMefNoHKqQdcLxcgJIg8V4VU5zN5PcjHSKfe1ZKWruVg4nqelwwXXgAq21eRk48FIsp94YFLh6JLATELgQDrg5GCB2WagF
# DATA W27zeetT16HDWSg+FxphatYuNJkpim9qhuKsco4RxBgrPU77IA3XFi89G+a/TIBPvw2VIbEcLV+ZPgznfcS9d5XjzDy+hRgoc2nm
# DATA /ieCEwbYlwfWKDDUUH49SZFP1uTwAC98U97iQVnF8dHP05T3kXm8h0uwiA4qkldCcSUepdQ6eaMEh60Cs4zmpDed9KaT3rwW6c2d
# DATA fM1OU6CLgOabnAJcZgZwVRMAJ73ppDed9KaT3nTSm05600lvOulNJ73ppDed9KaT3nTSm05600lvOulNJ73ppDed9KaT3nTSm056
# DATA 00lvOulNJ73ppDed9KaT3nxupDfrzcag5V9WerM1bA87L5D0ZmHxeSfxTUo9Irfo9YVmrMt12V+KumE3q1i/ITxU/IvfyusXdgfD
# DATA sLNay9AE9Oujmt/8tNzxmjXPr3m1apf/1JvlTsMjfFzu1svNcrtbrvktz++W275Xa9OXer4xWp1OsxvKO/J59ht+lmd6X5bnlp9l
# DATA WZRFLcNo1lvhqpRlu+vVmu1RpzMu16qUvfanXcpsq1726YdWp1yrdcrtcrNZrjW6BWuphf2wVtA87LWCYeCv0zxsrCtKQ3LfVzlu
# DATA WyKMDasoeRsfdPr93hpFxlrHq/udTzutcoNKUu96VSpTx6v51U/L1Bb1BpWw5hWkFYOw3WitzVuz087yRglb1dy1LKOaV4usNfqN
# DATA 1iWUGrnraaVG6cWWUiPlpd/dRakxdwVKjX7YCQeWUmPQGrQHmVJje+APAkupsdbsd+rXrtSIve3lbZCGHK4V4xJsbB7SSMYWJUQp
# DATA h7XCjLjR+baHfwlqeAw3siS0v7WWGOVXhpM7Rv19K39r5xKcIgiF7Zh/FXfzHERD00MLgOdCoardLyasKOGvTBSyUCdNqhP6ty7/
# DATA 5larGk0jG9lufnutwqOARSqzzPmy5VJrAWu9hONGqcZzjUHjyfVWIJXi2823czqFpuFZbGEy5HQgnQ6k04F0OpBOB9LpQDodSKcD
# DATA 6XQgnQ6k04F0OpBOB3IYoHPfrZVFT1E2HUP8kdCMlnx8oM+7n4Qqnslyj3tKLhIX8IQkBVN9Cxv99mosydifiPZjLhE1V7VSkSvn
# DATA JyMksiBPVsfp5ai9N4vCfqhPI+KMHOKHPbRHXgcyO3njToe70+E7nw4vHtFyB8XdQfHtvNvPzQHyB9Ej6UIl8k/TJZb8IzlkaQvf
# DATA mCOPFmkqusxYDnXi2Yerp55xFJRHXnV2eohU5GRmGozDC9JnG1ZLCT1yF6eb4wlCo/Y5b8ecvQtzNu8oYVPEh833YbzEbT+iv1s4
# DATA s8kpzkX+8H35+CLwZZs6uCBJ5GubSSJVbQpB5Gs4xTnEsW44pYwPEptlPELuZCo4D47T+dBlpSnPEgSe42goJ5jjOatApOyaEIJC
# DATA Mt4wJDsaAxDRhCWWg8dcEq2I8jTcmZetktd3rJI3NSco+WRdIa8FY/AKMFcvZ5c6E18wZ65lCYdpRb0hosv0NGqKF0h4XgfNOXLN
# DATA +ENdkNBfJCfzkdj0KipG94ML1suPNteL9ChlKYsBI5PMRqZBQnNSb0pzWg/jDAuDgroVCxKgGcjEf4Bo2KTCqSiUgZAgZR0R+jzD
# DATA eH+81ODmGdrIf93RRt6PF8xh8ZPFUVYfmm16ptmn48kQm0Yg00CDwAzTK3QIVjNSMkYDghrkzPpUceNRvMCJt4r3ISYEzK3ATAmC
# DATA 647GwU8NUcdTss9mQ+EF6+f9LdyzelCVGqL5tTfTl6SG3k/iY9gAlZlmN0ehkY7lTXJkNMGiDxaO+1NvMUVx9QgDgmAWRIUs0xjM
# DATA +6CK5sXlZ9hvPtix37BRK+YWS7KWGRkm8QLs4wswVYwFPCR8RhbxfqhiDQZ6ZAHTciRDKcMym4g3EHOh8bpYHzdLZfuyMDRkMNtN
# DATA wt0kfOdJuJtxf8Nn3Bsn0881ZRvvYzE7WkSVlXe13LtDHbrYwnr/JYprttV1ZCultTlULgRj/lakP1vZFykG04+xc0hetpz2dU7U
# DATA SeN7P1jZVqkn+avsctZj/IVLk/Pv45yyF8QnWOuFGccGZJ40gdfxhewhPjrN7uY55a17keicdiS29cyWKjHfHHAwG6i2ALX//M0/
# DATA aRjBrxz5QmUnCNKbh+MxT12U0IQwen0P+DP1jgRlBXNWixiAhY1mLKPFpKebK/CS0XI+mig0y4CV5wZHkfwsyI/JyDBtBqmZxfnl
# DATA 8Z5HkHQpauQS1VYSZoRzhg1Qr0CLzFAmXXESJCucuvkGZVEjAxxZseolpNWyknGozaG2nVHbir25tRO3dnIJxLYRHF4n+S4LNA0V
# DATA jz6TuaOueSE+x8H77AnhtwEBnPPz7LWWlaUTwYqMLQe5a7k1DVnqp8tv0fjLZ7/5irfXn5wndK8fNcOZuWBWGOSASFEyvpYXurcl
# DATA 46uV2ub1F7WhwM6sXNolt+Zhk93sislv9yqzqzZe0O/vav7feTzPmcTet8/LtknEZDu7ck41V61817dmW8FXs2Amu1J5lUtMPuQt
# DATA HqYrpJZEFCzs3h05E6zyrLYn20G17JKMP5FIVc3IdysQe1uSeErxJ8FWLKWVDQE2K/UPU7O/BJ3PgNt3JZhqmJpZcvhkFI3DbJyI
# DATA wFY7x16dhClvzUoH9eYwI29memC1wgmIKxtXZOsbQd2CCeidVt5ASfWZ0UBzB2NItcYeKtViQvdje3CWDvNJ94MpuINnVIAI5xSD
# DATA ZMYLvRw5hhQ5wpUno1AAfDZwoWQgmuZxjRe2CHRUPCVmhxIaoul0MaOhR/EH58mlb3O9vyzo2RLh4jk6zyFsHa7fsAbXF2c/F70r
# DATA KGd9ffqvSpoL4lzQ4vp8VYHrX+i2LyHQJdJap/9mpUOfWGDrD3SPFtn609mvTv+3Uek6/Zxu/JLf9buz/8YKXTjp4J3+9vSL038j
# DATA ownGTnDrhcD/DO6trRuQCkxiyLtOME6wvRkcw0qtKejJaUhi9j4aGafC+n3CvOGydKFpt0tKN/QInX0U9DBOyWxd2LDZZkB23gsx
# DATA Q9gmtvUR3WUy5KS2ctA/GxluWm2r0CrXp7Ulat9G/4m3ZFtvte78SUrNrW/MG9hVSmwFImylxRXUAqEUxslrndNcVy6t9X5AoBM/
# DATA U66b1VK1WmWvQRVAQ1TFe58ciEE9rGDBk65RMMNasN75Pw96h8ikyFGnRoQCzRU+IkeAswVFDa1zzW0zTMl3nmclnnVuAZxulnPv
# DATA V+3etWbWxb36yxHMu0GPftUOfSd/vrM7vxFvLtaYK7odo3ue+tB1aGTlCs4SP6nSbLeLSZPuIFWLZgMsmvWAzAPsJC5RQSNI+lCn
# DATA iagI4whaUtOBfu0wiMaIV/YDaBWxtlC+WPC2ganoCTk4vcAcTdMZioQQKfWQXdWyspSZMyCV91H+WaWJt6KPyOYQXqGLfKacT5tz
# DATA fGOKFT6ewy5YIWoWSAA2HrBklsCC1JwVpxI9WBJ4e4RIWTQI1En2UIBhmGIfYpSOsI4ZIKrRF90VlCsaYgNifxROAo93vrMK14x9
# DATA kZPSclJaTkrrGqW0zvVBO011doTPNzcLuMwk4ArmAE46y0lnOeksJ53lpLOcdJaTznLSWU46y0lnOeksJ53lpLOcdJaTznLSWU46
# DATA y0lnOeksJ53lpLOcdJaTznLSWU46y0lnOeksJ5313Ehn+Y1GtXlp6azGsD1sv0DSWblV552Es7hiOS9drjiRZqrWcnQUrVonX+H1
# DATA bndzjVfr3caqkFPXZ0kqlZQlLtWudrrd3jpxqbok0o8SpqBSL2tZ2lJ1zicfmOvk1aQG3Xq7te75ZnOn57u9bqu37vlOY5fnO2Gv
# DATA HdSKlTDxG3XP91tlMuxml83bn9RrzXLNr3l8rSzXyrVavVxrtMvttlfr1OykecNoQZ6rM+gMuutqkOXCCpbf7nqNeo0MHq/2qqNu
# DATA tZCcqbuV5LqXkMDiLqQlsKQ3WhJY9Var1/YvI4FVDbthYElg+ZRQO5PA8gfVQSOTwPI7rVqre/0SWDQTKtPvO03afZ98ZT5ulfM0
# DATA 4vF0ih4fkDO6TxrDKfCpC6wTSHRoZV0i3mL8uBAysXzAyt1BAfYbKN5RUDx7QHvt4jxw3ZxPRwk7HCWU1UHECdcstrXyhcgvBMgc
# DATA 0bMnPgrIZU8YN7hmxa4ow7U24qMNNR9h2CTaZYLHKjuIG1vTL/5+Tj3lX9RCcTiumNt6svl546fPec2GKdxmWS9j4DvJcW0z3s3T
# DATA +oIxr7PJxfjcySVnwel8OZ0vp/PldL6czpfT+XI6X07ny+l8OZ0vp/PldL5eMp0v2II6IR8ODm3VrzmWTLkiULq7YuvxIumHMBC2
# DATA qsNoyCBTdcx7zSoAz3wEsYI3kyRGHt9QyAvdiyAPjdHJkYzJ5rV3C2DamhMwhC1hclES9S9sa+R22BfNMZMIfaeh4uNXGNcIPPfe
# DATA yo7+E45epmvGgv3DJ4zRH2e5wVbLYTSl6lCqZkwjqngfjq3kX8fgQ90VIdUSzjFOAjlDxa2Ot/awR5nml/wiK3+KUJeGGpyEei82
# DATA +NQ7wZlFhT7pN84gmTXXPk7tlPWP9Mur23AHtyG1T1auu1nJ9h/nMiNkVCYPmqRRvQmnAZEPQf2HTwyY//gVk3gFeaO3mgu3aKyC
# DATA Chtdo96eHYO8LTfq2uCzR8XyquIaY9vaX7ic6xpvt2RoMofXU0KMl6XO9gRD9+fJmKZ8f/u38hWbAenr/ne+I9/pUarTj195kyUe
# DATA Xtl/vAF5K9BNQ2E6f8CIfU8a1VHcOzaFS7EpOBaFbzaLwkXZ7Z8pu4IJwEqJhKzPYnKfBzC3e+9pGm4uKR9kXYDaMtpckDf02f2M
# DATA eUByiYe2PfiA+y1v88Ki0ManctUhYMHqe9lTt5FTzUPIR2M3EtwbJSZFhUC9eju5/XNHNvECHK7m/16xckKeFOOqdROKXCNrVRMu
# DATA ypL1URIp6BZNWauRsBvAjGHJMjwgzFyWAgGfgMhsshAOhyXHqUuGQF+MURkPGwq8ZCqM9hanBzgOAkb08XDO4kpJyGF0VuBSglsM
# DATA 9D1eGGS+8Wn4iGO8ilnjXB2jb8Y5eZOCA3cO3O0E7gpMOY4zy3FmXQDVbYSO18Wl9bYQNpFhq7m8CiKwmWfKPjfN2HgTJPcqsqAr
# DATA Vxf9jt6JoRnH9W1gTZdIGS5zsCxHsE4VOR5zRJsFELBWzN7tOwgxHWJMk08H6oJC1PKtJH84LK5u+3Gt5Jfqn5BT1DnaQCmvgmr0
# DATA rrf5E5tsXoLY3GLG1uyhFQVgnyUbTmKPt5JsER5uCPCG7mHhzhWh4I1k8iaGlZnOi8sjjymP0EspjLSO4mxhCM5m0mtKisLsvwbH
# DATA wQMZYhWbGRRWdBgU3UTVA/O9nUzzXGjCmhVApMUOySl+LHKYID0TiaTxUgVCTXcHw5UQcNHTJzjdxa6TOaes8F/FM80Fj0gYedGf
# DATA L5QK0zia4CJvNAJhFUjiWO0C3F2pzkrBELKpiA2Ts6mFtFY+dIq5pV7hN6FDNeczlnM+7fw3A6FmbsZBVAdRd4KoNhZxANUB1K3A
# DATA 81mTvb6X6yRTOLp5NMlEmR7IMikToJYsFUApnfempkEEwSKO73B10e/oKoOYfTV4OZktNDiifGHL2XRp+CB3ZHDl7JrciBIUWQEI
# DATA HQUQUGelfh8yvyUGjzXROnXieA1SlT0KMDD+pNSBFJLRP2bgylxh6glIzoecjsqd7Lkxw9JmrSKz8YFFf+RzHldad5gh0X5qBTJi
# DATA 5wC8IwZGuS/ahjDRI3UsefNdFo+tyDiar1tSDtPoiMv+Bn/agl3z2uCyk8AGLErNfBNszLUxdldLZ72EALuujQsKsD9+slmBXSpW
# DATA FNgxiQu1RroK2i+1EvuH2DJKJU8WqWz3YgucMneqItLFHAjKnHoFOsImjAAbKLzegoCuYkyN+hXvjYgJVhdMtOtNopRnj7LXBduV
# DATA WEWUN4HINe6tvDIsSgyQIKLXJUqf7aml7QsWdMEK/s9/+MPmGs5Zo1Q0U7omoRD/Iq4a9aO5kbznXzL1Jea+JVAtXKrxTJ+6n5O1
# DATA Jczji8Or80jw+f0hHwqnucGkFx0toPuoQr8lPdyJVJSoPwYE9pnCNxrwbzJhv4oavaStTtLdbPW9YCKmACrrrOrEWjDFAYOt7PMV
# DATA VlvwVI/DOSSxZHeTedpjGQ+MXiz0sYS0rKh1TcEMiA5B6I+yQ6MnNYXaoGA6yLM3v7++kPGJ1hnnnkrx6SJchLr+3sEMDpM2mkBn
# DATA TMwnQcTBHL6gjpuHEIB+Qzokr0mI4aSZoXLCqPohjhZwfVIFThFC4oTm8hRkekOoKJKrRKNdiemZof2CFfn2FttTTkLqsLhC6c2T
# DATA 4Jj85gmVQVfmB+oowUgRZAdilglhmHCQKlBAo9x0zsJxSAu4ROYn1JGnZmRQo+qERo2U55IRKB6tZdVMXG4eKTr3kOa/moUb2O+Z
# DATA 1uuHu9brh6zAZy1X4Xxj1rvVclgSHmE/uBwQoYKkymXA22Ts9YbyPOVYRYYMw+GQa9geB4JeyuTVNEPj8I7co8wZo6mgvgiD7U9k
# DATA N2uhQvMgQfYs2iDBXJHqIVyrdxfqiR0HW9SuPxqI+qMY/FkB4qXUkrohXoqFN1tGj1oitBX0/vn067O/O/3i9H+f/uns19C9O/sZ
# DATA JPHov1+f/vbsVyKN97vTz88+O/0Sf0//dPrl2a9XFfXsdFgr72esxodnvz77JZ46/Youst6eSO/R3z96dMsXZ/9Az/357OeQ00MO
# DATA ekl4UjbSe1+d/YL+/ho/s+LeH5203osQrRFLs/XmZcr5MEIvncq2YCg2/NDEZoT5HnCMEMMATD+MFGR9A78/1NtJkrAfzRTmShcY
# DATA j7i3T2Im69+qpPe65MvqQE5Mz47SoHZuWkdvtU2uT0pPTCdbSfxATEkoT4o3YySy1hzDk2tRy+Yd1TN16IKqQiaMeNsknC6cnt4O
# DATA bXblknoC63ks56EHUWaJm/UIQOjRTfA8D2MfZsMSmWt8okR9tMI586yJ9C8fOkCjRZMJzuhATIga24gRX8j+tsgAFzvVs5LYO78Q
# DATA TmPP+fmn9PNaUu9S7v0lWYC5Edd+DZ59J8d+Eb9+M25dTLJYA5a03rPsOtehpFcsql4UkZBqwHSTBY+Y2i4R+V/xiSURxZLFWVlj
# DATA FSaL43Aez/iZMOUD7THBpfkoHqS7yOR9gDqUZaxijqh6ESHgjbtU/EmEDSYxoTLs2RJHn5kLvTNIFwmEwQImGKVK5nh+SYftkxD9
# DATA h0u05JYRHhxRAkRghZXqtDGkwVjkvvoIVms9M6eG59TwnBreNarh7eI9dpqr7Ap2bxS3Xwa2XwVqd6p4ThXPqeI5VTyniudU8Zwq
# DATA nlPFc6p4ThXPqeI5VTyniudU8ZwqnlPFc6p4ThXPqeI5VTyniudU8ZwqnlPFc6p4ThXPqeI5VbznRhWv2fJ79fZlVfGGw244eIFU
# DATA 8YorzzsJ4+VU3+pdSzWuXq0b1bdau53XjRv2O11VN5TBiDyrSaKeJdFoVLO28UVtTw5P+d1ceu2G36/3VxrKb9Y83/dHfrt6XGs0
# DATA Pi23vG6tXKs3va5Pf6rlDr6Uu/6alluV5mv6lFqzOmq0Pm23vXat3CA7qDXOUZ0zia3IxPnttRXQsZT7KPOWcdabWQXUc+/9VqPv
# DATA t+rVlSzXW1Wv1qx9WqayNshayu3apNmgvH9a9rv6yqULUPMvIXTHvUIL3UkHs4Tu2o16vdHYQehuMGzlhe6CQbffyITu2q1mt9U0
# DATA QneDdr/as4Tu2rV6rdG+AaE7dKnydrzhsXuxbi3qw30vpFEgCkqScGExb0Uqrs4LZtlyWT5phVtWglS6hlYCkYV4v53Wugj8hZyq
# DATA x7G3KgMn9YxaAltbdBNWXc2kgeV5CTmVtkjXrd8qUFS0W5VZW1szxvHp1a/qNjW4HazguqCIk3Zz0m5O2s1JuzlpNyft5qTdnLSb
# DATA k3Zz0m5O2s1Ju71k0m62mJsUmw9s3RUhtQFOub2y/135xkuOLMulJM/ieTCW+9Gjbr0bzEcVnknu8cX9W1QDOI5K71FBtBk4ZhYz
# DATA vn0v947b8o1+THkUmcdvYTveXs1O5SM5TGYlUnxnIRl+duXImVYQkymgOdLhDlG7Q9TrDlEXjvm449TuOPVFj1NvIb69rmPW0gsY
# DATA B4OvXVZZzTHrZ0jkcROqCwN1PFtZBr56e0f7itJWd7spBzAyAnj1VDY2qe+ZZkFei2ESMQFdU8k2cOxfFp2wxYLXoiq1zcS34k9B
# DATA xfz/s/e2PY4cV76nX+tT5MzA6CqLZDNJJh/UqtZttfU0I8l9u9vW3rW0QpJMFlNNMikmWdVlWYBs3bkzgzHWwO4AC1zc3cFiF9g3
# DATA +0Jjj65l2dK82C9Q9RXmk+z5nxMRGcmnIuu5u0N2d5PJzMh4jhMnIv4/M6yhGHCoWvL/lOjq5018zQUTYb++LMJNK8KVzePLgyoo
# DATA bRwPjiZdOSWS6qFMt1d9z3EgFmLoWzFs2hHMR28l7+G+alGREQ16dnEP99nK42GMAV6YnOgDye/0oLKJPoSP4ac80KHtpWSWjAvs
# DATA 06RWOoDXf3DkQUkTlSwGL0+MIvHWC51Lah2fG6dmqELsUhAUIMycvg6wk8DoUSHp4+DMn+CaHKVTrLvzlIolmIZsEVsiADgNzgqM
# DATA vIzaxUkyT9Zu7thiADDZ0PulyTDSHdG7NHs5wAypzwAMbt8d7A5WCUK0s77mdEDD83Ow2EFinSW73pJ1dutzbrduC4W9dnkgXjC3
# DATA FoIXjb5BThKQqT8pi24r/kGbj5HCFFnLUL12VaFnRIHjMrCpCwpIF01OXaImtRyeupkS4lz9Q1bbNAUWkX59grSqYZ1V2zMFad7T
# DATA oydCs1TgVJqfyrZYhHlW9ygn6RJ62CgxGyr7DBWMPqSRMpQQmNSkvIGi0Mlv8g3GKJmX4OY4P2SxV4lyRFmsY/yOmajFPAekqIqe
# DATA 0TSeFFiZnWOjVdlzFppWvLfxAWyQIiiyAnAEY020H2Bhbn2sHwG6omLN25Siro74G1riqkuzW8SGksC5V+ApX8E7wmZZUXVCjzFN
# DATA 9iOoWJU8y6hOWFl06DGoQFFfVkVXv3Axxi+QgI3dJzlL01mayyzN3DjlPKbOY3qagXr9wpQSg1QpK06SZMgqddwgMnnKwUCaylKR
# DATA xJKq5wVxVhRkMILuHJoR1qeZCsaeFU9W71S74mXE7Shgb7KVoNQdpU2q5UYOEz3fmLGbcAGHA2xgEIFsBwXbBAomFpdtWq260/i5
# DATA me6iv6y+X6t0cq6qz6vv1jKeefPj5mPEsvzbkuPiv+LXV6NcdGEIyuUno4g6kzG7Fos4sqgtQ6xv+IG3b69kVGpluqDciB9EikBG
# DATA UxBslRscFchux97fNtWLHr5OMV4iZOwhSbHmIac6Uu4hYGwdhmlftFS1hU6XBoP0Ijg4V5J/jw8Tzr8ujVPjfO5Vy/ncqzWt3HvE
# DATA CzVINve1KpOgWAqg85TlKEUaU+4Sv/AgAr4Im3U9dQhXhEovILdybXD7DAtWZ5jVoCXP3qI+lWL35oSnsmOZwGT5VpmrddVGYOXb
# DATA FKYUL5Ox4RSPZlMMORAtHeQnVjxiMKyHah7NrhQFz0zCDrCjcXAD8q6+Rd7dRxWYiKxEtj6Yy765aletlOeyr8BTaTZR96UoUpqn
# DATA ilIqiH3SGrEfvTsJD7GVVy8NsN5stjRwnjyz+/Ats+y91fmVjQYK4Zc8CbV1rTPpTeZUCDcC6D6hFx6QzWHMdLJwn1DDGyi0U5dV
# DATA h4dJl0l+Xh/rwN5DEQpmphWumOUTsyqT0kBPuc6avGjRF5Ft9mC2dU2rrM64bGCUjDOOgbyBpvPwEa4qr8vI85tUw7o6r0KvWuc9
# DATA Q1RRsS2QXQg0XVKOGLHdGCPPdS3x9mex4nsxN1Z5b9hs5C3nNxXh9bw4JDKMVy+eQmLW5nj938ffnPz6+Lvjr8HY+sY7/tfj3x1/
# DATA c/zfj79m9NbXi8Cu/51++pfj78HYOvl73OIJkuv4347/RD99e/Krk38sIBwKk8L6jn77o3fyd/ipSHd8Q7//mt/0zfF39OavT75g
# DATA PBiQXYoA9mv6+kcKkH5yzK5nwaWSQf3QZQ5tHpD0IWkMHyg1SY0LnMw6U1a/lw6FMiyaCnzxANO/eCguSGm3cKH2cPocHAAolPBT
# DATA 4DDyRlTe7tlRGvlJOFiL8XoDK+Pd8MjE1HG8bF+L6iCuGuS1pFQuj+SlamG2ZPRIVctBTPGcHM3fL7VR3/xOrpJeJMwLLkMVE9HC
# DATA l535kY6XA3ptVnQXzvR6FGWgg4wFMQEkVXdZhsrBJeel6G2wF0hkhBmqYE4Rw/NzhK8l7+24q2fH1LvJ9FqcUyqlC2Sv0yvjantm
# DATA sZVdF9rr9FQ4tJczBy7eHNC0r7NZAS/EastVWQCXYQBsNP5vOfxfzegvFXMhFyzo1w1rVJfBAVtIPqCmWBtKmfO+PmUFroFQveIk
# DATA zKfznanaGsFbIFgkJA4n5k06KE65LDihOJXrYCMy2GP29cIfhA04KVxv0SQcFJQlRwNa3J2h+KIuFyOMtQnVEF5D7maYJ46wNgXM
# DATA jhGYBxSouDzgnKI2DtdMPCpSFjOI3SPrYhqPIu2o4uUzhI5laJgtBbFZ6MVihxgQlKOEOUqYo4RdHiVswyFnoznQpqbz1U4DzjIL
# DATA uIhJgCOFOVKYI4U5UpgjhTlSmCOFOVKYI4U5UpgjhTlSmCOFOVKYI4U5UpgjhTlSmCOFOVKYI4U5UpgjhTlSmCOFOVKYI4U5UtiN
# DATA IYXV2tUu/3wmUlijF/TazxApbGHpeSNUmJ0vfuBV/WY/qLfmaFN16h2b0TLaVLUpOcRlJGVQY0VKIWX5fk6pZ77sKr5dePVc/pt3
# DATA 5kIPWv4lht6qZ4HXWrnAJVVZ4H61bkPAcoG3es12uzcfeD1oXXjoOdBbTVhsAinz6xnoLWjmAoiCMGxWF5oFPe75fvOgFgwqTc9v
# DATA nEIgW10nGmcAkHFj0wAyabc5AFkQtuobAMhyVwAgC7qdXjkDkNU7QdQsGwBZp9epdCMLQBbUOq3WpQPIdANdC58q+YGmkOXuN6Oj
# DATA XiAINqGN5YPQvLGsH9c5teDItB5tY1FmyTObLguU6soCqdiOh0ppyZqwzwZR7s05j4JYBniO5y/Gm+QHZCfApFrikawYj6Rkyvwy
# DATA y5KFvmDhBZU7eq5Fvbef2SVz0W+yPbeMi9ZqtfI0NKwyr6aU5cqtMFcWa6yd/I1zvgfjPnQYMochcxgyhyFzGDKHIXMYMochcxgy
# DATA hyFzGDKHIXvBMGSoCxRKdxAVIl4m6u6VC+x0509jMrujdO/nHxXgUD2I9tiCLaCjfYCf9lAl75gKzafLYB1NdnY/i3s78tDuZzpo
# DATA aqEwQcJRJyqNyELdLapX3bGDv8Oqzvrgxo5Eb/cOuoIPbz3OjrF1BSf2uTXHwT5C/X4pRRz7WPNepJ+eoqSykgdNjCc7qreCPrGk
# DATA nxIw6r68N1a799MfwbC7Q+lD4K/Sb7uf8dN74zt8JoPiRD/+BV+jeCxNTS7BJuvvmAy/I7UOE3pu9FkNozx/U+k7U94rJJw++WOU
# DATA n73HOCSVP385oegzwYPyI04k+8SWv/P56tcx6a0TxYOdHUpqEWnevc2mLSBvKksoJpRkUy+oIXHqS+zG3f0sqzDWZYm7fR9lnM3F
# DATA y2qQiiVyVXJIjQW7n2UZhqJDccaUjfGripzHkm5IZ/zyy/rm0nhGpslnKuavyJ04ZUf3FTgiNLH+AKfu/v2Lf1JnGoHNi1/2d6mL
# DATA oUgsBF/0d9eEjeORdtgPcVySlz8WQ/88qwufqzrCk0ndJhersnrgTq7235F6tocZrK561g2FSlDOt6jJbCRSwkLo4+rArYwuvLbO
# DATA wM3avHpqgjOkpz3F5Wt3F1bNz3Jgrp9Z1yQeQmU1aw8qUYiKTpKZAy6JFp9BiQc0HzJ9qq6B5jEZK3ZzkaZgD+MRTReXBYqVNHoo
# DATA msskx4xxOhNn1Jlw+hLPv77EtiSZm6A7wSsrOX/9epzMezgEDyIHxFf1welwH6+aJsNkQjOztUyZmyha8ewc4b4M0syixsZFo2aW
# DATA iZickTXj5ZaIpErzCttdv6ylgQWzaeTE6GXqFgh4Sj3JRD5sofcnZJUVxPUkWvaIvLG8ZTUvGWMWCbiesB76s8mUpb5i9d4xjfwj
# DATA 0U9IlNSHEbFfI/RxmvLoc3REP9dwnAnlTKgNTai5/tWJdjnRLmv4XWl83QQxr9dnMZhaedkqI+X1luhC2U0JI884StDQDvtJboQS
# DATA hIAewErePYjYoOhYUyeUubCCj0VPqDmGg7gHxRuIbsP5IBJSoyjqaszYtvwUE1EFfFBy2pBWLyxR0nLwlE3gKcNEio717tXndUCU
# DATA CbvRRAJfPq++G7t9hJt9nz+tvlObO4ovxJ+fBXSKnXtbquQ3YTiu1snPyiLHsmCvnhbH51lRNrJh/Joks/1+1hg+Ydg7S3hoXNJs
# DATA RMYja1FlG6bRng+SmLWtOmweevoEPazGGYvNjVm+F8YmxWE/ml4EZeAc+Rdsl38/jtInHjvbLbQAtHEV3MmklyXjxBWeMs/QNh0O
# DATA w8ETyistH8jh4bbZAJhuRjV60YjLgMXbcArC684mWlyXBqmLYVpkzXBbOENlfb5lrVry7XUa42XfHzN1ZrGpfcq2ojoXRSuFDLF6
# DATA NALLQvKSpelkMSFV9K4onZa8v2EgRtTpj+JPZ5FRUKRKShM6sBKmfUw7+iHXROTrVFXcC8jNrJvaNi9PqYO615Oc/IDqDqsgaqlm
# DATA gyE1mURp5CrEFqpCjRokPFm4nSeQgpwzZVXuhSy7qJB/g0hNMjnblYacEfXu5Yfh62rB9e1a8OvhgO0INVWIbBYNjAPOkHQ2xgSM
# DATA EhhO2kdqbtARnUXZ6VzyeKUGucty5BPFdqNc60URRBQx1SKLIkrHUSdmIqyoX06OWM/QTMJH0eFF5KA99m1bAcvrszAbShVsBZVr
# DATA Yi5qCi5Nu4bctaGzV6QeMw3rhKDyUEYdkoENUx07KLw+WYSoX8gyVgFl4UOq1NCBPMBWMbXH5sZCVZ4j10YWhPNrOL/Ghn6NfE1z
# DATA bg3n1jjjmtBKF8ilaZSrKpujv8IUp2puvBvXzspY591gJuNKjj1v9OZlDuz+VicX9TUz6eVdDfbIaa7oWS/nUnY+EjtD6FvS64lp
# DATA EHbFLsg5JHhXC/3MNpLpdXbU9pRd5RfRLXzEG/rxComUetr0jPq7medX5fgmhoEJGfdkvPCZO1wchk/ljrKck4vGfDRvte+EN8lw
# DATA Sqwy3Tiq6mkTVf3dRLVyalT95sZRlW0/iCx/Oi1u+vYsduaKiV9tWfR8K3qVNbFTq4LGnyXnAnj6B97ebd6nOCQTW25k82MyvPuq
# DATA SCtkWYhjIXYdzC7l6tyYBvepHMe9LUFkFdn4Zqz2YS6tcOCISUSTwa5laucU/v8T2aYdPUGliXkPo6QB6ciU4TCk4R2wnTE9SgYa
# DATA ZmCKCpTNYjWQUtEJ1WRLKKlm76+FtMSQnAyKDLPkHVv0li54mInQROFFKXjd+Be/iDGksHtlNEshyJ8eke2bDNPMi2rHrB8Nxqcs
# DATA HM+VarZ4bPtVs2VgyX/Zs0WPP8CHrMTPFJhs5ZJGGU2t6iM2LJfYi2GVW6zD2YRsYjLpbNrhf2N44degDeYZhCe/wd+LtMP/evwV
# DATA 8wj/dPz98e+9k/988uXxd8ffnvwXevJ7+qS4hcw4BLFQAueQPQYifgWM4skXdMPvTv6BHvoWt31//K8Ujn7y98ffA5f4DWMQKUjH
# DATA PHwWZhimemUTC67wIJ4gR+mZgvJXcoejkRgsnGTozhJhsogeUCkKjQCGlSF4UE+qjZ5xHHVoNr4ObvhQb2OgAYDRag5taE0mdIFd
# DATA NdxwoVQuD22o6oi+DZwNTdzhXxbux/YVq8N9lPTUnpYLRxtyBHJgwzjlyu6whpsV24VjDd94Oh6glwm1M2SYdGeDEOT1ZMqaPSXv
# DATA A/T93Hdl+7x48Qsb4+lZs/+J4jAbck+ZyjYouFCSaajXssKRoGMWgIanV8HVVst8y7ounOHpaXA4QzfSn2Ok19zCswzwL4an8MoG
# DATA 94sf2zca2rcc2a9mYJdqOZcHFrPwulrOZcAJ51KJFQCQgBTnL+5YidXnHOcTFIpLU0HlQFvTm6hTFA9vvpZtxVqiG1bSiL2i8/m2
# DATA IZHQeFmz2KXTpMMrjjwea1Qc8+O4lnRprj1KTfSj2STxwiHj33jIj8hsiDsxlsZzNkHOAoie4mAxAu9G8EapHdVqrZCsByrO96Iw
# DATA RYTYtutM4YoRI5G9OkKpk7V1VdTt2ZHUL0crdLRCRyu8LFrhhkPNRlObTS3jq7Txz2LiX4SF71iFjlXoWIWOVehYhY5V6FiFjlXo
# DATA WIWOVehYhY5V6FiFjlXoWIWOVehYhY5V6FiFjlXoWIWOVehYhY5V6FiFjlXoWIWOVXhjWIWBX6sFnTOyCqNuz48azxCrcG7heWtS
# DATA YeB7Vb98UGy1PvUbxWrDawT0d78aVD6ttbyKV6941cZBq5XLpY7frnZ68xg7Cqu+FGNXWyAbykk/Afi18gC/oOrPEfxqzays5dha
# DATA RvCLmlHYWQQnWnzAZpALvlJt5YNvVVeGbpKZC71WDtaEHpwpdLtEmr5XqzUOaq0hda3FWuug1to4p/1FGGHD9wK/0a8HwVwonaDT
# DATA bneWoii3xw5Ku9HYQWmCFnaw3g2aje6p2MGw1+7Vc9jBLv3drVjYwW49aAQGO9judGrtmoUdrAS1ZvXSsYNmmxqE//c3mq+v4faJ
# DATA fest2EXaHJ97mxko1dTrrYi6mzgsSPyWAgwDtRJXWaD1YWFx4QVzbnfbaNQFkp93k7nn+bADvLr8scNk63TjHAq06YRMESM3H9Td
# DATA cN5QsbCB+cjamwv0iK6WvcrLvL2ymJJPWgW+T/5L/bFn3OuJg3PZWpjPkzVmy9oksz3hgIMOOOiAgw446ICDDjjogIMOOOiAgw44
# DATA 6ICDDjj4ggEHbb6bJFu8GEJK46PiiP7uj5rllyvlAs0s1U+HXIS7MmXTmK835JAMH3RDI3uZfwWXrjNEwJH3//1vXquMb90oGpc+
# DATA pP9GoK1RuHf3yq99eOsD1lLnc3S8UINA6EcJosRTHoqwhGUO3yAuXvsI9zIdL2ynCHHXPIVP/K537KNskjovSqfwI0eveP/+6/8X
# DATA kVlI+061Un5ZrrK4J7oGBKlRZg4h5s52n3a2253pft7PdG9LCrsJZ73nXGzrMWHvommYJ0ree6j2trbLUjjYtZ4Of3aORl4GBWz+
# DATA MPtFM8AWJQHOSgDL+2v1Wf13mdolFUFe04uMrs2P4XoMvW5CP6SHfEb7AZyQqFosBdQP40nJexRP2f2kBd+lAopw+Wwsx5NV4eaO
# DATA 74eZlNEYoo1Jj88iZ6I5cwo3C+X8JIKpHBq5HdhEV690c02nYK0W5IwhZwzNG0MLPaoTvXGiN6eZUTdDDOeB1FcmWnQTg7/4JGkb
# DATA RZyHRruBmmG8P1LkL6WhpvCRExoWOhC36OFmUZJIQ+BX4R7VeBzekM/yHaJDAzfkwNZuWaKZsjH46zFUZ+Afy5RsbB4M+y5EtcPh
# DATA vjbDfVFSoE+ikj7lVrMa9sVuR5GF5o+r7+XtudyzPOZPzwK8y8qLLbkrj9bwk3SuCnHlPloFla7YVgJceXyYiFhTMoNgTAg5FoGs
# DATA DNFStEQianjIXiiRZRLzkMa1A3iRfwF5lskwr14kKkVk+yXZeBdCEIZqRyga9T02lPWZU2k0anawXNh5UQDaLLyJTZIl0OSYlnLA
# DATA 2IAFZc4YesAShD4f/+rMJfdw45J7KAfMxUrXRfcubBF0hCGzAag49pX6d8qkr2jM6jiKJZRHh6H4WNJH1L6pCGSSek/zGeExVPui
# DATA uDcdRFMFFpiouKTjZHr+Isul7OrKLOtNtiyzn6yjlal+ScrsJxAgQj62E4qQDYhiaSK9jqIFzfaFkUW5S504LiY9skYMT6sXHYrm
# DATA lB7cpiIJjztlcYdL+pDpb8xcMY2OS789S4/OX1r5ND0DxfX+xsX1fghwOy9mUF+f8ajSvmjpm8ZAvd4+/OFPoiOx9tshFLS8fjKU
# DATA hoXJwYhDY426kUcFNQEtDKgc8KrYAd+Lnwo+jqEJWWHOC7+dv9DyKbuyQstG4S3L7PHqMtPjueoVRTkQ17LyEn8E9uFjGKAmlAor
# DATA cCCOGJZH7qhxgr1x3j0u3x7ju6gTgggZxj2xPHFsyhvP+PAciyeMgHa5gH4vi/vNL5HKpiXyfqSU6zB8TNVPinAp54MiPcBIcxJr
# DATA Q4T6Eo+Pd6EFHIkgoYABVavh/o1n1ggAZjcPZXGqjRSUrujfXUCbWUzImYrpaglz58KYvAh+NisI52hzjrZ5R5tdpZyPzfnYzrjY
# DATA uNInd0mC0zIll5keRkBUbtiYxsV2jVCDSyLP5TxZeu8J7H3eZI3lpybvm+GZsPr9FNBZForprqxLGTXuNNRZfUMO26H2lhlwF88L
# DATA 1K69nc7wVMCdBJAB7tR3C3C3FBvny2UNjitvDLmT3TxwF+KDMMaEggyVYs6rOQeieiDzHuoQFnx2jTJjv7Ct3TvEQibvL2qUV3v5
# DATA fJ8feRw9RU/UtZ6iX9Y8VuPH3qa7j+xnauU1bsKViDptmmI3LVlq02cXUme77g77FIr3CVmeo+ioZEs+K11n6QTgEDpMPJ9bWjhR
# DATA sDi9YW1M0yRlumPVmToLihOmVzxwU9DGHS8ODe5bxGOv3P1aXZtfrLadeQy4pAKrVspc76wWTn3UTMMv1Z7cTr6mQm9aybBTKFqF
# DATA vUAW/lPp+kYUx4FMFVk1ezybAPQuC9tJyvqplkD2BhC558R4zhBy1ItEnUnYm1oIuff0teLJ3x5/f/Krk18DInf8+0V03D8vxb/R
# DATA l6/pqS9Pvjj5FS579M/XdPF3/PdXAMfRlW+Pvzr5O4OE++b4a6WQDoWvMbRTach2mLgbb+qzZR56ps54fx0ehN4b3VjOYonovdpX
# DATA wrPf3iSORl3qQPjbYTIZdI31D8/3bCy+U7gSxHU2OGK6bgKXtlBE2WmQLVCongdPRU+poXXXIuReh4AGa014/LfwJBxHLpsRmE7h
# DATA qjlyy4vm8mByfYoOkwsyODXXV339NJjc/VAkwS8DKMebr8h2pH9pTBDXFUZzNBgHlNus6C4cKCd5FrKZM0LnJvMqM53Sho2aTA2l
# DATA gyLLRVcUXuCj4Q39Llvb+7OQGsU0or7tx3H6pADrh56+/+CnXjqOFCkDx98pbUoVZsY2EFyL0w1oc8vr6GoTZ2kbvCnYueWJceg5
# DATA Zz1ckvWgsXRnNhpeCBfi1RkMl2QvbGQubGktXJ2xIJV0WWYYQ+FmNrTLoNhZ2QDQHBaJu9EYHCoyZcxAbXKIZ/MrsqWTDIczdNdY
# DATA wHsHM4gOOyxYUiSlfOlE9og/idhBId4/ZFiqNtvTSE9Fxtd78YRP0abpxoQ7gLRS5ZvVMDHKkAOyCCfi51C/9miuHPMBB94R9F7y
# DATA CY1oHievQxmY9KYl76GOtxxQULCweSfwgt0iZwU0gsxoWjDJDPkBXRxIB/cpk+OOeI857SNx1/BezmjEHB2ckEfrAohMVQnKVce8
# DATA c8w7x7y7RObdhqPXmQ52rTPLr3ymcREe1bPOMxwAzwHwHADPAfAcAM8B8BwAzwHwHADPAfAcAM8B8BwAzwHwHADPAfAcAM8B8BwA
# DATA zwHwHADPAfAcAM8B8BwAzwHwHADPAfBuDACv4le71crZAXjVZwqAt2wFeiMKnsWLq2Q4OjmNluV7Y06hNGjmsqsWtBpBNEdWq1So
# DATA AGpryGrWq1tnfnWz0q7Uq2d/daV+5ldXm412rXv2V1erZ351vdKq1hpnf3WtfG1lXWtcW1kHtWsr67p/bWWda9et5lVmeK5db/fq
# DATA 82Z4rl1v9+rzZniuXW/36nM3rvK1lXWuXV9tWefa9dWWda5dX21Z2+26EtSvMsPtdr3lq8+b4Xa73vLV581wu11v+epzN67ytZW1
# DATA 3a6vuKztdn3FZW236ysua7tdV/3alZoKrTO/+rwZbrfrLV993gy32/WWrz534ypfW1nb7fqKy9pu11dc1na7vpKytl0PlbJXbVT6
# DATA Qb180Ajepq95p0OjXQ9qnaWP1WoNfqxaX3ysBkdHYxtzTE1ALLi8X88F6Ter1cpiTIJy4FWCoF8pD6uBV+5XynO50Q6ioN1YimRv
# DATA nommXs1o6uLPsWjqzXIYBfU8Td1vVf1KkKOpz/HVQVNvR61OL6OpB5V6vdY2NPWw1e6F5YymXvODTqV86TR1dgYX27xJ33g6ZbFd
# DATA Y9Ezb2tTHNb2M/NAdLMUt2zZTW/UaPAGTWzPZCb64m7HOvys8ho+CLbZtoy6tS1jJdDdCnU9a12KSzktA7PsomsEH0voh93k8JUW
# DATA /Yg/ZU+V4ucletUQLrAVS7CVheDW52EWoKe2mur9a7JsZX4dL9l9oNZ6dQ0zywBqL2jm6S7MnSjIL2+XV8PW7ZJa4w5fVtfYyc1+
# DATA dQdVd1B1B1V3UHUHVXdQdQdVd1B1B1V3UHUHVXdQ9RcMqp5ZjEq7YWfX2HeUau+haH9kwh93hFjFXTbbyoMjxpWLqEhxmHSjPUFX
# DATA 0EXZZotGnV0TkYkibJC9ShDUA76KWZ7IpqV7mo3OU2OFOFe/oVFqQDoiBhfEFMJse00JPB4q2Ej2S11ekEy7CJkLE19QzbltlFIa
# DATA qqOdcqFe24VxhIMqO7d//qH675W9v/oL/DvhYD66vV+gcrU47Vy23iKcHqoCe58dhKN4MAhfqRTGgxlN+9NXqgVIxr0SfP5zjgpP
# DATA Y01cPtJ4+kez/f0olXGRBci8h/fee8Vg4ztRPNjBG16ez54flfwm0+Tfil8XaP3rLP+T6fDOhSIBiAAOTfIRhObHj2OByvulig4S
# DATA nbNiiWBUEMELaOqJ0CG/UNUZaOJNIc83JXNZ1yBREoJkiwLScyZkGrJ09bV15hRncNxbYcl+ZiYakEibk6elp7NKvnsHIwscV3Ma
# DATA ORD7UAmAkostecMxloHgLwt5gQ6nU+d06rbRqZsTc3GKdU6xbonmz2qWxU1RsvPGE7RT1tDKx8lI2d3LS7rtzyCNC2GmVdptCmwx
# DATA Am827sQqaMzvWI1Vi1UxjXZeki6P1lqQozP39St3H2Booq5FR1y84Vpu6mcybivFtIx8BRs4YUI9MIBA3WAZp8gq+lMWqJfgUmj5
# DATA ejLm66nuHYjFQmtKqc0BseVZTzLOE8pWFOcI2viUlBjGteYQ8pG/pMfRiZ4CoiayXuipzMM0Uq1S6uN0/1jZRSy3lyndqqFRp/+R
# DATA MaQ8bUhBsQ54H1EqpvmwUE9UDsWsY1HyfoaRc+GRTn8G3WKtP6bMlZLHk4bcQCt4YAGgiqe2kKMKZxYFGZdQ6JOeG30sY1ZiRJhB
# DATA xfQqc5YgXZcj91QXLzmienVuLCY3pslYsQ24riQTVpOD+lk6G2OExpZj6DlTXetEXav/n4ZPBK4Aq5DtGUy+xkeqUPXgEh6GR5lF
# DATA JQOQxB6+au9xxI5MHTcGu4aWKcYgYnvI4boVT9clm9+Pt32SUKa1MRiGXOdo3qAT/i48KJ5l22tVQKZB5fUChYbKol0UJSxsjbnk
# DATA WEou7FIXHhuyjRKU0wkQGToNf9ITjExQTrNuGNAZZq3MmGpMtdOmnMoG6nMGyRF7fecha6IM9vwLnGWjjjNQnYG6jYHqzNEXxxxd
# DATA aWbecGFle4F/EWE2yNmp0mLo72mfByTYKspCzR5hvR6Fwrqp8svPlproaUAHayuH4OZ4i8zdV6mDnm+p+jhabpNXszy3yUsdNQsH
# DATA /G1Ze1k8Jiatv5PALSVvPBp1dHSU+tLdnyycMmMPPtk8K4S8rWf5C6drDgKmN9JorezXlc3Y18rTnD/aGGODbbl4s7LKtDww8zpm
# DATA Y8uWNAxOGuxhj+rpgsF85Q3MvDlqOfjm8BXzdeH1WYyav6i3LZVigdh1KuFjpF5coIhMIjJdwjZZ3QrwMdfecfpVmoImAPerdx8N
# DATA BfhNuWloyNzcWMs3VETkg/yshWXAQX0fR8l4QC30A173QF5k8w9WM1PERZFJzumE5w3HaYiKq0FvxlqcR0pzlFXp6eiqyZ8x9jF7
# DATA 0OWpmGkyw8BOCJlxMpYEsxTVVanSXhOxBxMyIjvT9RG7z+sNXgqL/0hHT12UmTRb4F6IqsR5hJw8nLBqdnI4oikb/RQPIYeuK+vS
# DATA 2NyXyd5ibF5AkWLHTXZW/Fmt+Pkq5/zMzs98bgN+5XTh8vzMhic+z+MwWLUbifm6Cv6yXvmlH954OpZ9O7wKTqZMlMxS7Ws9hWec
# DATA BWP6PeuSAfg2TwMw+xsDjY3R/wF3g4hYHmCsb8gYy2aaMM8VVqvs+E057lcziNU6vEzz+OPqe1HqbLax334No3gxZbyWblKHb4yY
# DATA UIb5zlvx66cipq1g8nmgL5p41k4rlmALzjSv+ivoH0VVLmBPCLVXyoT1kTaPW9hpfSXjTZ8W3eqmseWNHFkHNqSOgfqOuThid46N
# DATA Gp9285xx+W5id89LyWLSyzR2VDdgUr+hUcncQUwiXrPQnulnF1Bt1gqkAx6EsxHNh7AgkE7zjGqT/i7gNGx28RqBRRlCzz4BmRkI
# DATA aellSt49XD6Iyd6xF8nYEoqedtRqhifrEeqoQ09RM7HBIxSAzVGKDWs86+AZmxhRvFahDKVJGCt6E1jS4Vh66rnyzBwoqnfMNpHk
# DATA MtZyjxgkzyIXOSt2yaM5HNMSDhOvsM2DmJhp1U0iwUepmZ8HTtQhKhllBiNDO1OF9zGj0Omc7Odt1mQBs2dp3IGXJ04sZPbxfzv5
# DATA 8vgPJ/8IqvXxn05+c/zd8Vcnv/XAzqYf/vX4m5PfLtKz/+n4++M/031/f/zdyW/p7uM/0MP/Rvf+6uQ3BY8+fU9P/v74+5Nfg6KN
# DATA oIWk/Sv6+5vjb5ij/QU98i90C0jaf/ToLvC6f0PBfkPBfoWnj39H0fojP0lB/I7+/g5Y7pMvHF375k8IqRNLhlERZDlBZGnuFPdV
# DATA HWqmAOENeBmYV8sfqBEi1DZtQZBg7JwiM248iBQvTNGuqPebaKg9s8Eyo3UtRfshHqI+KHLo7Nx8L+serhqebZXI5RGzVa1KrZke
# DATA X+CKmc7f3Y7CrLt+nb5wZWxHNNZfJCqbwmV2daxHMrW1YmFS94KysjcotAsnZd/vJ9CpDwExpzF1pO1XymB2OymiJPcmVG4Le8DF
# DATA 50sWC3VSB9HgDuLa521SZN+ltpcqTKU31JtTtql/qy2YrDVdF/v61Mg77LUb1s85rGu89Xaj+Yvhub3CkfwiB/KNxvGthvErGcWl
# DATA JpqkZ7t9r7WpXAag2qRRtoeuSh533srjw+VckJ2UlIZ9lsoIp31JQw8bIfuyZCurzzQ9D4VMO+kfTfvDrMCsvZChzg2FLMZQvAmR
# DATA +v3EM9EV8K5mLnNsRoknrWY5nLfk3eMfWaA7FTIxKzrLEpbqVRFQOk3GZG31FQV3GraRYXLATqyHLFUGkE351YlT0afQWdqBM8Lx
# DATA pR1f2vGlL5EvvdGQstF8ZUPD92ps97OY7hdguTuQtANJO5C0A0k7kLQDSTuQtANJO5C0A0k7kLQDSTuQtANJO5C0A0k7kLQDSTuQ
# DATA tANJO5C0A0k7kLQDSTuQtANJO5C0A0nfGJB0rVINg+CMIOletVfuBc8QSNqsOG9Ej7bzAy7WIOjXy5WDarX8Nn3/xXw+RkFrCd6q
# DATA 6fnNWj+o1Q+awFs18491/G6j688/NvRrgVehR6vlot/wKlX64FWbxVrNq9L/6bdGsenVqh7gWX6x2uRrFdweeNWWV/VxNy6XvZZX
# DATA axYrvv1W3gmZZ1tVu0FYLy9jWy2pGwHi0zjwK/OAtna97bc7y0KpLcD4bEpaNY8MlnAtgFc9q77VPMk8CoNGeyGGlUr9/DGs+NUs
# DATA hkH1gmPYal1ADJv1LIaN+sXGsNqonD+GVW4Sl1TKNWok545hrVq5vFIO/Ob5YxiUg8sr5aDlX0AMG80LLuVtQHoyCGmQnoxnFkiv
# DATA VQv8aisP0pvH5vGVcB6k1+u2oiAD6dXDIGo0DUiv02h3aY5uQHotso6rzUsH6fH2z+I6675UnePTfW49tMiiy7mE/GZ+1qMzgW0s
# DATA uGwp77HpcadY6Ub7u7mQ5wh9b0U0rsdhQeI+7/yusutblrwZzje/fq9C5snapmtqJW2+sz+3aiUdwXh641HOcjeOBRwx0L5wbAwr
# DATA brkEVFvmgGY/nBWe8oIt4vlUbcqXBgrD8ko0sLyyfDvUwitKiDXZrNYsn0xU3RjsEiarOOi0VkP3shIu2GWyZhaxWNtUcq1qpJzd
# DATA 6wuHpwKo9SunUVlBbTcfdRBABwF0EEAHAXQQQAcBdBBABwF0EEAHAXQQQAcBfMEggKgLaqK4x9ZpIcShzwIkfCcFlmEr35H84NNh
# DATA e1Jb4u7/tIcfi6gtdzgQEY/YU8Ob+kpx+3m5UCnUCnXqI+PefA+pbtvd1Y+bu+/w60xF3BkVYvDfRrrb21NPWL3e7p3R2lwCQE6P
# DATA WFn81HtklHy6d/epfoP0ZHRF2blPVXdG/4FeZ88xxjg6trP7WS4n7/AhYG0rcobuzqVqtHeXEsTHL2GM8rwdzY/PwSEJJTn5qTB/
# DATA FDT3SgqCt8vmXH4a+uEtdd4PHUVWK/do1GUJWTllTPVRGHgP5dAxkjCmDpYxdyZhU7Z4gdz7C/X2XbH8l5fNKSmZJvv7g1xKCjG1
# DATA c9QiSRIH+nN8/8gUgQIqJntcK7Xtn3ag84jk7hb2cz+9RZMIqtgJDVkRZcyocySFxq+ht5Vf85vlV6rV8p390j7dC2PxZ7jhHhv1
# DATA Ozi1UFAByjZ0XN7Vd0dPx8kIgm3h4GE4HD9O8s+W/cVnXy6V64gQJWRERbSzj8D0F7kbSnrxiFc2cSd7oHbkUzLeWRZig4pJCvCB
# DATA ZCYLJgLuuIMPL/vMbEx6XpOLlBOvf/lh8w7XxT1rIoOSLlTLWIETACTcKAnXtc/VnISV8TWCUVeHz7K6f0dVjc91G+Ap8BTbjbgI
# DATA 793fO4xHNLEq8alyrpdPp7/8pbp4GLWfxFP7J+kt7u9O+zROe29MJly75Ui6NU4jfZxFUg9++UvMB+/dpwiFh2FMsz/OPvTTQ4yT
# DATA Syrzlq0oGVuNSPpHaSh3PufZvp0nUkYS57x5sXh8XUSPRIEH0odyirsdeRFN03TbpH7HTGWXdHV8Pi4e0LQu1+mhyMxjMuTtWrGk
# DATA QFUpLAkSa/z0iAnKeo6z9jVp9RKM+NTMoVqnZeO0bJZp2eQPWjtRGydqs6mozUoB8ssSu3kD6y48ukJtYhTZsi1a+Ob6BNSuQmVc
# DATA TAG6/BgfvB0UR3p7GI9m0+g0HWv9rOmczAUjuaxUw+cloWVviNKErqyTsNbHfCnafFwXivFH6LI4vxMWzqDS4QW0vqw0cXFSAHJ/
# DATA PmPMepKVE+ZHNkt5yVryhqdAZb4znxHag5Nlhbk1Szo/6M+pW69/l7/5u/x8NuPBylbvqmz+rkruXfxgdat3VTd/VzX3Ln6wttW7
# DATA apu/q7YgtX432OpdwebvCnLv4gfrW72rvvm76rl38YONrd7V2PxdjQX997tN8y6tr2La8Ep1dXv6+hyIqeuhQpAuWonIGm2o73si
# DATA aCUcnaGpnHRgMkJi9gBsMk/Sh5BamuS6PAnBL3jVghfwcNQARSsasZCqhx0EHLQAhYeGBGZFjAaq5f5TD/0rwwws2S/jbc9UpWiY
# DATA wrxBK4JhEESYYjVurwe2gZT5sy8m5KCtbuq0furkZkrP50xpWxDrtcuC8uaubJ/XZSA8LfnNC+Z22uKlS2GdK3GyrCHIJw9NSxUu
# DATA CmTG12Blb4A46jMiFrihvLmX7RzUxpV4LfV8WU7sUO7QZBoqmlBJMobWPaXQGk5Y5AqOUTKG8DSZVWRfMf+U115ErHUs03je2gUd
# DATA RszTeVdTAQ+ogsqUG3lCT4UUD+gdB9iJKFSgfbDJWH6SXs6MHOjyaTH07XMRZh9rRs5px16lZPr1WEq5aumMJWcsLTOWcl2VczO/
# DATA 8G7mlUbW9Wuq65pP1TlkWekjeABGdB9vRso01scTNE3IAM81sv0ZzY/Z1TyJlAb2grw3NRejAG4pgydqis91aM6xnLMaFkXUzX00
# DATA rupmzCMSla7RV8awmfR6XniQxF1e/Rwlccou8YnW1JbuIAOPZwnTim4l7xEN0V6PQhMR9ZTXSeUoMQbfgcQl5f2LCOTIaIFTzzJr
# DATA p9ToZ1Mx3FhGDszvribCIcYl7z2ls+0N484kGffZAaPwcVHYYbc8nqccgG41uq/lnvjM3ROyrTFSavA6Ux5FUzEj0kz6eZBgI8sU
# DATA NF/ZgDcOGWpodXsaoFfy7iEzKeh4PFbgbQTBLrk7Hha2cZXR26HcZZe5hzMS6ItHyB2Nfpd0c6q8Q3obr4yvSd77Iewa4RbvJ0Z1
# DATA HlfZ3KKSgFksBayx81TqUsmnyTCZTJJDpe8t1Z9XyXXRcNX3JBNH2NeZzDrQgGEMuviuskO8WdqE4W6g6VRUGPgUZXldet5keX72
# DATA jGGBZwGQMyCLjqcgEaxFsUCVInyCQWrKQ1ifTAbbsKQ2iUkDm3qpmIZ0ew8n1NEUzDgo1QE4RMEE4EVPIobPo+ZRNg6lkJg8TZbl
# DATA PqryACR6isxshIEZa0rJOJ1PpNhTp5GCXpd6zitXiI/kqOTCbN4jjGjzYJPbSGv1ukXtOMYwt9KrvM6JnF8oMaWwJvMyvzK/8pyv
# DATA 9eW19Is0K9P4LvY1vFwijSZjYQmzgBvRxb6NF0wecsmayjpFp2N1wmgpF/tWXjrBvu/VDTP/wtuzwTl98c/v7CdDXNLbukkySW2+
# DATA 5T8ff3/ytwBSnvwjcyd/xYTLL05+e/zfQZQ8/ub460XA5T8zwRJ4yi+842/xD8Msvz3+5uRvPUZffnHy9/TnSyFcqoDpRYy1/I4C
# DATA //r4z5peyWBMuu1bUC6/PvkH+u2PDmF58+dtj2SmNUlgJLEpjEWjZLbfnzIjR2Sm1fA6iKdQ15BTxGYiNhtp24VMKYx6IcNbZcBn
# DATA CyaVmRswKDALQz6DupZf+Yh3XFBfGA+8T8hiZCPKkSyzOZzuBa4aY7m0YC4PaMn1MrXmj7qaCvIofzMqq7n1gaq5GN4ukmZJxioL
# DATA Kag1TNlrQk1i7EiWG5TWhYMs76mtVQNqHkfFw3DwJCM1kVkN3g7wPypZsHU7IY4b0Sg7gTybwuuEXYwQBho1iiIy8rEAT/XyiOcG
# DATA ioKE8/PjBZLlKTVvtVmyrDldF9HylEQ4nqUb488zxmuY5VmH9hfCNXtlw/rljOobDerbjOlXMKRLvVySA2ZAv8b2cxmEyyVJ9Wge
# DATA Sp+YPReqZVJJLmJZ4HXOENkedzDOIsWc3GVR5o3P6uFJIqBA6ZvaWDfn+IYct1EOtbcJ3DLn6EaUVDKM9ie7u7HVzzukOTbWgEX5
# DATA IBUqoPfTNDOhZOQnyw27vHsUsxiGgKAJ4xGvLRnaJaydWF6gPMMoNF7IumehIZVvtRvRGDmMyWw47Ecci9Bj04Q32PUiR7t0tEtH
# DATA u7xE2uUmQ8xGU5qNbOKrNu/PYt2f27h3yEuHvHTIS4e8dMhLh7x0yEuHvHTIS4e8dMhLh7x0yEuHvHTIS4e8dMhLh7x0yEuHvHTI
# DATA S4e8dMhLh7x0yEuHvHTIS4e8vDHIy0qtFgb1syIvm1Gr3XuGkJdLVp63hV/WKl6tXvco3zy/Wh745cDzG+V3a42m12gOKs2KV23O
# DATA cS3p3vYiDnPot6pehTI68ItN+rvlterFWlD0/WKFwg9+8V7Np7CbwaBeLfrlhtdseH6lUQzollqxSq9vFStBsdqYK5MgarS7i3zA
# DATA KkW78akflItB2as0fa88rVWbXvmg0Xy7Vs2HUe80u43KYhjNmhfUyp8WK+VGsUmRqtSKPuUFxShATIvNxilkTRO5BY6e35TXdeIJ
# DATA ZksdLv46R8LrcNH6UnMnAirMxbcbNGu12hloeVx/NS1PmoJFy2vXg6jqb0DLq3ejHC0vanSDVjuj5QW9OmxrQ8urtmvNSkbLazZq
# DATA vh9dOi2Pq31xvWHA3v053zQVFc5efm4FoG2DHDtNEr2Ic1P5uuj/wx9q4XdOW0NYbuysgr9ZsTydwmdD9uTB7SB7tUXIXhbMFpA9
# DATA 7YBcmUd2TqsMVRg7Vf9sj1GF7TQ2BswgtmIbgR671QJXeTX7LsvXgp1Va8yJU3LCEO0cfM7B5xx8zsHnHHzOweccfM7B5xx8zsHn
# DATA HHzOwedeIPgcpw2nEYra5qE0vrZuQGMEkeQQyw0t7U89Qx9DbzDYu7szWOA7qRTv6o7sNQrm6Ucyrfm5hw+7Lw/ylYxr/m7pkyQe
# DATA UQAf0n/gQ90x5uWHt/Sx8ywupelT5OuHt368cCJdBfAyPmtS1H2zQ0GHqsFPmq3kFMLdweo1B6vdgeoX5ED1tnrh13vQmv2SmStt
# DATA EUc0yGlh7idJF2eLPfYTmmO2TJJAIGt0tq/7fPazcEaR/75grfZlB8kvWrV9+bn8pfrtGxyTz/y0Rj88EoE6lLaWnVSVw2jMPI4o
# DATA CmkyjCAEw0drparxCXjlfmMii+gG5s+XZyfHC5BBJlsza+w8Z4SeKTzASa8Hx7Q+0Cy6hwhcqhq/Yv7w+TYi4gvVRA7khpl1cj1i
# DATA NddxmtU87wwqZ1AtUaPLKpQTrHGCNWe1o1baa5cjZMN9um4GZEmJdgVrYPSTabI/Ccd9S1T82nTTLgBgSePyj5UMjTV6balZLMYA
# DATA ArlAwWI19uvBfBiOOXOsMX+Z8u2FqBZ/wPLe0jdSbYRCCnq+SxAufhO2Or9o5EVPKR+9dHTh8sEsWvzOKJ0Nwqmolx+p5B0ioWPq
# DATA xHse9XeDwWXIFs9YU2mquTMz1gCfaw0X+95AlKch8d31RIRej3M0/F3su5j++CCapCzFhJUq5tuLLAyzjYphTAb8bEwNMrpgNepG
# DATA 1onOWdBUnCF4sMIAEYP7giWi51iT2bRMgsw7JukhrRXkDY+M+SG9jcFRZgBIW1HdLAdlivKYHNj1RzWho0x9SgY0OXGUrpCW6gCw
# DATA qHWlLF0qqAKxuJT3CALf0chj8MqoQwWl5ad6inpAeV8wClmJ6p21pCkWno60VhLPiCazdhsi+VwuzCRGNUkGjC+WcUA0jiYzCHl5
# DATA OtOMjpdyb0byArPYHSrd1M1Qj8/P9MMyKNwExE1AFiYgeQvTTUHcFCQ/BVk5sbhuLU3F62CmRT8cM2w4xAzDFsdOI6W7p6Ug58Qi
# DATA GbWj1SEV+iiSyYyl8zi1BSAxVg4OwU+aCS5kXuJRWuyMmjL1XVQKB9ESpcdN1TY5teO7b/LSZhbv9lE2O2LucnsWD7pGi09Fhh2N
# DATA i25jdXjUAtBr9Las9jOwCp+UhaUsIP1jBs82V1hFoM+sGO7ZZHFWdq/Q0G0lJQ8BV+81WwhglarPr8rGCPVy6w7Ts9pPvZpwD5sZ
# DATA fliDxxhLzUbdx7Zlohy587fTBFUdZniLP62+szOIh22OKD6svo865gSbsujON+Rjdu9tSdvdOUy5tjVlNd42NTGirDE0c6WLzcDS
# DATA 7NUZ6cxyDiddMz3lzQ8yUVX5mM+HOTAX76Q23YHsLJCJ7Yxvr3lPhiYZ8/E2mQrlyOrdhzGzmroRw4SotVbFSzBM0ungSMEv8ROs
# DATA RCPFzms1wuuKR1MZAiORw8QuybSfKD3RUKDnWjyWgeIjIzVLLZenxdq9raQwPVhmyjpUB7WuNgPrW2TgBzQnHrDvPp50aLqYZSHm
# DATA qNQxAMVld3RqlgNPCXULn6gtOtST3edVAraNeW8lzPZh0sYj1PtFUqepKJ6ksmimKGBcFheRXVYr2TK/WmvzyzQ5ybCfQPKT2sV+
# DATA ZLIK3gS+J59HBsElGVnyPqAxs+CxSl5MRtiR8j8piBh150KJk90q4g7TnHkaNhjjFnUvIqtMx7NlRjXWZpTqxSSb3oYfR8z5eGTV
# DATA Kn41VYhDimXKjphwMlCrp9o3AycCtsGF0KqVlS6eZuNneP/2jzJ/YYQlQOzJF3IugGPc53E7hKQuoyv4pmttk8EWbfJdgOjQp1G7
# DATA K1KiiwK5MrXNvkzNTah1KiOtlbcoTI+wuKeJcPQI2fwiPcz5KbZICoyXNSO/zgrmVzavYe8mVMQ0Rg6iI3YTZHVsQL9kFo7y7orD
# DATA j2a31ATZE5cZa8gQ6uHZYaUXUdWiqFhbUAfGiZxE1VGyVsQFBRrhJO4szbf8QCx76+yB2FyRbLj7fqJ3wWnlaTbB1O40OEVUSSpK
# DATA tM7v0mkMsefFAZGxxMbRFGheGyX2fwlIzDv+w/FXHmO9QP/688l/Of7q+M/H3yxixP6f46+Pvy0e/wkAsJNfA0D2b8CFnfyKrv/r
# DATA 8Xf09+/o7++Pf3/8vXfypYSOoL8BdOyr4z+d/Ob425Mv6d/f4k1gkdGbKYyvKISvNJjsz8dfOZrYM0CBHsnKD/bxdJRKfUaBHkfJ
# DATA mPmNDFjnoZ3anhiI3QTK5+xtxEBjuaSVGC7fhT46E1bnN1APEouEPDuP11LF3oK5xOz20ZHDidk+FNURXDVNLF8gl4sRi0fWGu4b
# DATA upbqXxZZYqMpDgGaPhZfZaSLJhfJEwungijohykNp7BgydJNej2HE9u01C6cKXY/HHSw6hjJAthRBqgOh7zTnpdABrxO4vUwlfCY
# DATA C8dyf2aVAyTd4TDiyS/GEl5HjH8RMX3D68bRdAlG7NRKt9o6ybWl62OInZoCxxFzo/tFjO6aJ7b1oP5CLIpc1YB+weP5xoshW43m
# DATA VzSYS4208yDbbnX9TecyUGJ2WsUxrHZw9BN6DosP+YQiBSaWurCwSLQm6e+AwT4Yp0JV4qRNw/SJ2quCCMQjnBzDMT6VJZuhxAAw
# DATA kqH6ALwuBWvqZmQnqTYyrHe0TQD4VIKNdrAJsLYVk4GwxC6YQXchni6zB5Q1wOAj2AFYvUqfUGAmHjGc41ybqH4NsEsbe8hm00ks
# DATA ZZaMOtFklDqOmOOIOY7YJXPENhppNjyBsaFxfGVG/tl8jxdg4juamKOJOZqYo4k5mpijiTmamKOJOZqYo4k5mpijiTmamKOJOZqY
# DATA o4k5mpijiTmamKOJOZqYo4k5mpijiTmamKOJOZqYo4ndHJpYJ6gskq42pYn1erWo+QzRxOxl520xYn5Q9aqtxqfFarnoU/40qkU/
# DATA qA+KNWC1/E99v1oMPL9W8fxyxWtUig0Pd+EOvwkMWD7rur1Wq9FbIIwB8FUrt7wKvaPW8GqtYosuVLxmHUEGXgCMl+cj7BZeV23l
# DATA gw3qzW6ztwTMVS1bYK5KKzBgLr+crw/tWqMWLQkgqFkBVC2yV3OxStSWkcEqjW2ft/KlWm14VcqHSuA1i/SX7w8rNZ/yyEPmljmL
# DATA VyfELkW6sxYE/aDRnCOdmQcWSGf1M3DKuGUYThk3MotTRvWo0Qg34JSFvWqOU9ardBudusUpa9V7jYxT1m12au1aximrNOvVeuPS
# DATA OWXjaHoqpQzji75vA8yX5Sirspus1OTlMQxpu4skMBOyxpzlZrq14IdeQH8qATsdc2guyVEJQUV4M6eaSpVxrFXMdHfu7ZUa+wLZ
# DATA jTdn24jnaQ3CS6erkIvfmiE8d5t2gTlkl0N2OWSXQ3Y5ZJdDdjlkl0N2OWSXQ3Y5ZJdDdr1gyC5lcVgcrm54lO69F077pd4goYkN
# DATA zL4Pb+EwFqX+RzBpbqtrfD4KF+UrTbNgqFKrYevzw1v3xjTBewoXZTQ4otx4GUG/TLnSm4lcGB8P61k6V+qsFa8igZQFpJY+zBWq
# DATA w1nQIEOQcuwm5EPaOKBizmCJ3p+jbLljx9seO3bHjZ/X48ZnwWvdgGPI7L7T/q71lC0RsDLxXnpUeQlf66YcXn6mzvBdBnArf9z6
# DATA gklbc5XhrIgty5GaHSJXOZ1hQSDPKALySnWFs6tfvfsmT/BZV07r0HH1gVDoSOnNyUFYU30OQ3qinRzitHO0PxtAvk/Lzg0hJ5r0
# DATA oIbfnU24goaToZa+V2fi+d06AvfIto7J+OVtszoKmhJG2dPDImmbtTin8BN5vDlFLBMstQ44bdCz47aAE5XtCC/ukk02m7SN8OQL
# DATA ctTTCsPZVc6uWiPWZlcup+vidF22NajW4LYuR+/lb0bJIbp/URxoh/uisQbJDTWw+VcvJ3YBdC1egVA7QPS1nDY8T/Tp6k9H0FuI
# DATA lAyLcYt5O0/2d+dIQCNeB8pAOyoI003p7zkcEiWaumToyQxjlrctl9BnU88iW3LEOMJezuzHFXL24ocA0McWbBljiysN9junxlc/
# DATA n/Wr+kIG4WqWl8XZjjG269hRXhNh9pQwpQnu6kzHBhl1SlzVoyaq+nsOF7Y2nv6aWM4RlNT6ElqrcrqIGjlXdYuShEp191XZa6ri
# DATA qdYYbS3f7JL0LvGBpIDGX8VsvS1BnI8CZTGbrPZtCx8pfXqFeAnR7I0+4BtwPdkNmBs0a6VET2NRceHhDj2OdkF9OqNeCFrl6Wx/
# DATA P2IPNIARvDKhOohkAowFoEqsKo1RmAMdAVAx0DQuYaCxb1y1OwiokCk/Y388FQ30YKAQHO4bRiwUqGCcpjKSd+MeS6dMRX+IlZ09
# DATA tZU3MvEROXpIE3E0lqgTZZJELKsMTyMi44VjqnMY4DZlOz0nxm5uBHPmrjN3V5q7C6aNs3idxbvahL0hCof3WX0PmsU9DDLxiGXM
# DATA lvOdNF82kwKcRMOYER2FVap7bwpTcGG4YWGz/VncBc4wGxgpNGqv3RkAhDy8zZvAeWjCgsChuY/GdcM01b4nHup/ypwAjGeThIaO
# DATA cKrHXLbDh9TAZzChlB0Q7k8ija9cHDKV/iGF1KWh2iQHrqqFgZOlASEuw56jiDXhvHCKCk0RvmNT2zUZMnrK26PwjhhQA8r1FTMC
# DATA kXhLDnh/k2Jwan7uWDO8sJFTQCFPo0knxn7HHARVMpwLhkX7LKFC5SUreW+Bs8XdKHvTGNrVh83FdzHABMRKuOvejabcz3IyYNqE
# DATA 0zl/Gw6umch6fLgB7JN1abyn5ShNf68T+QFmbZq9o/p+qEwWRHNPg4nwCNYfqaAHaYHpGKmhdmqjS8yk9xEYesojmGBqoyWPLBMe
# DATA ktqwtKNu3AmlBBU+E1m5UNMtzFn0lMa8wdG6VL7PR4qN+cX4Ep3Oe7zTUx0SmU0K8CSzwvhQFz9PHxUpJwb8RJmvIyjxKfFPi5HG
# DATA ScorVZa8R1H0hCkhcMsyzwN5ybeqaqEVK3N8GfafCjcEaotwEGtHcZjypDbcHyVpnC6QOdgQO03n+3FCHRPnZ9YFcavZmhTNPm09
# DATA Bl0IJ9pyc6vGAPc2O7EvgQz9Hqqv3gdDzTVE1RX9dz1NuQRK9P2csxxtlspb6LKXQIp+N57yrGxC3RaEIAUKqZg13HOKwOQlwKIf
# DATA DOSd6CA5tVnj4mlW9xJA0feoA9ItHr1U1+jrcpHCWzTpXjA7+Xmfv1lcHHpqmtpYnP8KCM7xd8dfnfz6+LuTfzz+2jv5Aoga+vo1
# DATA Xf7m5LeLZJx/ZtTNvzDUJn/38R+ZkuPRT786/t3x1yf/oEL5n8HFoWvfn/wtnqBX/ZZ++TO98I/eyd/lSDsWTMehcZ4BsjCD2Yx2
# DATA rTCy4PkF0qMg21CFC9zjbusQUO5DZVHtR6wY/AQOZ8EJTzUrkSGjPIiCIbg/WE/AeTcKe/wWh7/JzTG5vV81/cYqjMtD30jSsm6R
# DATA 606P52Hzt2LkMDfyVG/SP5r2hxeJu+FNtjTt6aPGd3lGAOQeb8XE7Q57c2qJXTjvBpPcpI05Jtcz7bHGThE1Heb+ZRBOhmppKpt8
# DATA xqm4ohf2UIt+Otu2Mpeg0qJeDNM6Ml3g4F7A36yvf6uNj6wdXRf2Zn3MHfHGDdpbDNoabLPdWP1i+IKvZpy+yGF6o1F680H68sdo
# DATA qX4m0WZAvrq2cBmkGpMeISSn8wnR+y+yTQxsT/SToYbBWGUiM10a0DDYhV1OKFPQDZEiVYzlTjKbCJsiG191wuUoO70EecXBb8at
# DATA UVP83BgcGue6Hr3NuJ3Sjd3ZINJbInkJC15FLx1HnThKCyb+GbtYOVoHsbheI+psw140Pcq5AlU6GKfLmGhGAXckUfkEOUCNA9Q4
# DATA QM3FA2pOHzg2mnNsYr9ejf19FvP7vNa3g9E4GI2D0TgYjYPROBiNg9E4GI2D0TgYjYPROBiNg9E4GI2D0TgYjYPROBiNg9E4GI2D
# DATA 0TgYjYPROBiNg9E4GI2D0TgYzc2B0VRrUbV7VhiN3wueKRiNWW7elkRTrTS9aq3cZ/xMpeb5terb1aCSz45Or1kOFvknNUpAtdb4
# DATA mV+pzvNPakGn1lzGP+FSygdTbbW8Sq3yH/1WxatUyvSn4bX8T/2g6TU9v1Hx/MCnd1W9Sqv6acWvF/0qlSGIObWiX6dbivSNbqrR
# DATA TT49UPuPlRY9WvGqFEK1+akPL3LNq9E91XouXbWo2aqXFwExEqEimfBF328O/RrlC15ULwPPM5fWTqvbCjvL0qrQM1SKMZkfil1T
# DATA KwcZu6bWKlsVuCZfjpbU5m4nqnd6Z2DHcEU27BhuExY7plZphEH1VHZMu9ft1XPsGIpPs9O22DHVeosDEnYMdRKtMLLYMUHQrtYu
# DATA nR0zoFZwKjwGTqPPs1sN5cXiuKjULTr22LlXoX+bP7TN7QabD1mQpyNpbN4Mb7aTvcXLYmFcV6Ul66dkYXlYqvTq8icXmqcsGgOU
# DATA 4VHU9P45co0U8VyKKUxYRl4gf4xrVJLdhHFl+3N8a41HBdGgDPPpj/pXW5hsvfKAuJJWs0FZ5rMuP8demhErA3JQGwe1cVAbB7Vx
# DATA UBsHtXFQGwe1cVAbB7VxUBsHtXnBoDbaINTSPrd2X1s3mjH8Rvf6fOpCPVZAH7i0a/VUyqxKtXc31r3XHpvEu3fQzj+8dT9T88Jh
# DATA FUvOZUQ5rDRdMH3NM2vMyQd3btidG7ZOvrjTw+708Gmnh1dqTV7KqeLXUXOhNJcFbk4WX6v+xAXopUNrDm8+jKInfMJR2uwZteay
# DATA seXi1OaiaKBUuduySkIZotUHlaP7EmTn9HljBW4bU6l2J9Ce82iOFA2OLkFz7p0RDjVPpYdNlVI27OVeJlB9CeJzj9n1pdJIJojq
# DATA zalO0NhRhPp19xJ05x7KUWL4AMmUU0k2cIFLKVfWnnsfZ61DI0CHlicjHEwWMi+xF2o2iS5YfU55YIx0fKbJmFMGyA636oSYU7OU
# DATA YegCprkexJKoz0ThRQIeEqpzh/W5Nypl6prdyZHO6AzVEA4OwS0cRiwhj1uwUEWGxmBQ8t6Ne6Y5FIB7GCy2RaWiOkJUJl6ffpxE
# DATA WLAaHMmT3L0chqlERxOFlFot10FReUdjgzdXtKtpUoEl9gMVALUOiqbUlz58gxN1Ih46mfRoj4aUVZIBOlf0cX/qJkc4+c7bDGg8
# DATA YSkAGqnnJX7mRqqHEY4DqlPcMmmVO2TcOV02/hk/eeyQk85+z+x3Z7E/dxb7tkjJa9QB4sV8sxC9niP5Zszy5wqOAtHzkcd7eddA
# DATA JK9YPujGy2lcBh8yEzm6aDikLQd1VjKktUlBT5se4liVqQ4y8WPhFCU8VZkrSOxqkFJUuxtBbHx9Ig+DBoAtdBraeM8bzIbxKJnR
# DATA FNHYRCOq5AlEbMbRYABpd4yhfaW4TvbXqOT9pC1y+2SYYNM1tJT6ZJIqzAHzbPTb7Wi8BQON7+LE6Fi8D7uIgqDYUeWlWmOZXWzy
# DATA 8fmRiLchHKXQUg9TllCXFqI1noeQsJ6sez+7ob3cu9+SFpSSeZnyUnTJey9Jp9r+E3EhZv/oWN9BBkn7AnsJyjfUX8M2gLA9dSNU
# DATA 1Vk2ZD4mz7tIjNUzOFvN2Wr2yOCcrS+us3U1c/I6JRzf48VKXZ+VABsfvbaglJDWYzjCAbTbpP1kzpsCuxEYMMlONO04LHkPMjFA
# DATA nMIRlTaD9uEyZKdBaOkHsk+TfQe9uOOlNN3vGM9Km7eSZZqBorm4oQYkp1gcH1njl7U+xGQUTiaaJ8SHS/AeeH2WGInqjOMi7VKt
# DATA c6OS8iflJ1OeLP1jBkQ0VzjHgR2JOBx5WrmfksHASsFSAqRZPOdqIp9flS0B6uXWHaajtJ96NeEOM3PfYfUZI+ZgoJdGY/hDE2XN
# DATA zd9OdgO3quRw9T37bPYwMos/rb6zzXYaa2RPxErRd96WVGX5IOOx9hbKCrTt58PQsMZVuNZmtDyf4aRrnPC84C/ueJWDVg7MgaR4
# DATA Z7Bp/bKUzlVoMuOcuGcSMB9jycsxG2z3IeIYTyBkinqfma2w14pKk7MgEqNFzMy0BikNY8OkG7Effwp7FoaftuAEpWQ7E+GANFKd
# DATA EQsNaSN76v2CBtyS7V/d0JfqmW1ybGnkk2KyRkuYAfCK5W5uRPSM5XSdt2W3Kp6s8m1ZQo9Wl5CuxlJIj8bsg82XEDVj7kjE4w7s
# DATA C7Qy+2T/iBs09KSuK6vfYgeaNRA8L6sgIrWaQH0UUw6ULnYwKivl/GVjp+DmF8yDTQvmQTgZsKhsOBjqgnmU9BjGOqJRjTVTDzHJ
# DATA oxF0Pz83K3n3DpIYM2PKe+PWL9iuby6VMfUvmJx11SwR08Nzl4cd8Ssrj6zv3bI8/np1eeheXMrjr8lgWejIZp3ObMBqslgEVCcJ
# DATA VePQk1XF0qNeilcScB6bhoyS9za1rqMCFSGZIUk8EJXjIfdiyXAo8s9kXAyFJUY/xchBs158/oLKUnTzi+nhpsX0cNZuz/dnr7OI
# DATA terNotEnyVHWg2kxrpL3QUzT3e6MOvp9WYoy8sl6VSiz8MDUprzqhDOh4527LOxo3/xO7M1NO7HX40mXdwyM4ACixjGyGk9fFK/7
# DATA s2HcLWKhkCXGVXnwqJOyYQ9poSks8w9CzaXO1vlt3h5K2PR2FBIZT2rbBLSQ4R46dzktJuhMpZW3/2Qbo23/mSuS93ffT/SGQ63B
# DATA LSa/WNy89M9Qy5BmLMgOXcpq4fRymGjPtMcrY6Gl/STKodD+j+N/Ofny+HcnvwGrDBgz+vyr46+P//X4O/r7d4xH+6PHsLNvjv90
# DATA 8ptFMNp/ZYzaV8d/omd/79FfHODxNwUK8fgP9I3RZ/S/74+/Ni+xSWp005+Pv8YnxVH7V1DR8H557/fH/3byj46K9gxAuc02B97y
# DATA mkwPNXbVkLkhXizk1QLPjHibVQQTT7MAAA2FO4FlZKgDEDgDOtAx6AaK6Er1eDLlPWN4ridLWMYpAE/HWnIalOXRFMTOd/g029fH
# DATA XcRV09PmC+TyEGo0WoSDZD9DfPEOQ375PIf7di/Ouuk346mF77g4hhpMaXVuAzU0kRGcs8Hh004vrQvnp70nGHCvTcYFdnTRvL9P
# DATA 446ZXha0kZUmOAyFjIQhi2Siu1N7WjG/UaTxp1BJibLOiXW+CmRTyXLkJGLPIhNm9TGBIRWR4DUwWE0X2Grr6+VqI2aulV0XYG19
# DATA 9B1gzY3/Fzz+awjbGYb9F2J572qG/Asf8Tca8LcY7y9/uJeKmE+6GeVvVvO5DG5bPuE8SHKGGOiYSXX7CCEV5AzjZCavkrhOBeiU
# DATA DkMsfJmlN0/6pXaUwqUVTbA0yYmmgTo7tqCi1417hu1GyT7yFMlkQ2bbRJlrvK0GR1bIoGC/RNR5grFJocm4jgn3ik8N804goc3F
# DATA Ke+hSqdC4+Kl2SidiqmAfMkshzuKYgZ61nRGIQzD0ayHzxPbSFCeV/gJ2KaZHBWTkUO2OWSbQ7ZdIrJtg9Flo4nOJibxFdr1ZzHr
# DATA z2vVO3CbA7c5cJsDtzlwmwO3OXCbA7c5cJsDtzlwmwO3OXCbA7c5cJsDtzlwmwO3OXCbA7c5cJsDtzlwmwO3OXCbA7c5cJsDt90Y
# DATA cJsfVDvV8lnBbUGvHvWeIXBbfs15W3ob2apetdb8tB4Uq3WvWS361cqA/qlUvGbg+WX6per5FfpUL1aqg3rLC+peq+xVGp9Wa3TV
# DATA qwZerfK277c+LTaL1YZX8YvBXJZGrV6l256DnvmNWr1aWwY9ay2WXKXs1cpBP2hUDqr1t+lr/gUmrDyFrUIpqNQDr+EX/eawWGt4
# DATA tabXKBf9Bn2pebW6V2/Sl40j5lcXYhb4gMQ1Pi1WqVCLyIv6exQAYjuo0oUcLY53cuZfFvUa9RWYO1WBO/GET9g9lUpfydBvfoNB
# DATA cqxqUM+3ABMsBQDDxpOny8haTx5uNvPVvtfj77r/ZTlUFn+tNqneUBhbYuO4GWlsnLRICxsXBc1aEOSxcXRTrVLPYePmQHKCjWt1
# DATA Wxk2rtapB0Ejw8Z1O512L8PGtbrVVjm6dGwc2t/p2LiqNgrEJNDPrODHIZlz/sXgh16N/lTpTz34oR3EHC/unSFNJaYFbAVGfL33
# DATA WbGDvtoxt6dJQbl8Z96ZJ+6eQvPgsMCrZCtWxFQ0AK8af7bpUkGpZuWFV53kg/H0foqcQWLmS9hVrV182suZZ9qpTKrQHz/QJj/7
# DATA iuIpWVidHMhO+7CpX64s4OfKq/lyJvcLdg6sMUVOSSBbCY4j5zhyjiPnOHKOI+c4co4j5zhyjiPnOHKOI+c4ci8YR05ZHPkOIB5R
# DATA +Huw9z68JW2OEv6yfIciDGcDm5gf3nocTqBCy494cjOa18t8garFm9hMt+Pvvky50RmWPqT/RvesU+Jv/DR/DI8ffi+c9ks8Q9/h
# DATA cH7klwKEkB3vW3JoPFO+hRSX6fY1ai47tuIOUbtD1JscoraPNrmz1O4s9Rq95Os9Yy1Hgwv6rO+Sk9YPzblAqSOFvLKaOdQrB1aV
# DATA IAufJYYdfah0mOUkb8Qq+9nhyXF4hMm0HJ6E1srIOjm5sQbym6J63BZGVBcEKrw6NB06OgKne7yJ7nEnTGehkk3Dp9V3okulrMWt
# DATA H8jH1fdSB9tNEs7on8jHZ0EBOcuLLUUQ768WQdS5KiKIZJRNjrrQIQpHB2GaKSDi5CQ1LyiIdxJ2m8zGY5x7xkYDHEbzJiILmQLP
# DATA IYfZ2QtGTS0qedSqYxwdntPR4fGwOzkqeFGYHnFDOb/u4Vwarkyi0qp/F6cYamqy0qmG7TCZwYzMyqYzS/tUcyMWycUZdDlCHYpc
# DATA NZs5mREBqxJ2iWAYUFB9cO/QRWTK1ErPgY+Hz1A/4C9ta+bJudSpswQ8AwXzwcYF85CqehFulSNogFvKoXywuUAlMo649XCz0Q2E
# DATA QTIoOOqP0HC0bijOEUKxCorh0ZhtQ2S4paYhggNY25LxLR70kxlLj55f3zWXlCsrpTN3bu9u2rm9F2PnDDQ8ZhNLGZkmKDTnw67A
# DATA aTLWTacXT4YQJ52NPVUwyYQl2PhXUS85pERNkrZ0d5MIX1k3bDbqk1EFdQNbxuM8RZKL+ZWViDVIblkkj1cXiRlupUweT8J4IHop
# DATA IZk1plDo+xTGCey3RHK4S9MeGHmomoaGOQlVc1Ca1YAJa6WZTEkiE3sTEZbBkai9nbtg8tG/+W3l0aZt5QOZk9IENR5TFTYFg9oN
# DATA y5mm7rJFCIY1D+M8HYWqxzjl8R7TfPBosTFXIbNS0QxXIuFTFrVG6cJzeu6imIvxi6t1/DzIiejHnXfLebc28W7ZVcx5t5x3a2Mv
# DATA 1kon2OV4t1h4ywDwQm8/SUQUT/u2bqx+7TrfF440eLYHbMGpJXRTbBhR+5D1tZy3SS3PMJpphP33PFFVC6U7neGucnvphimTUpSi
# DATA hGqeN11ZdsW4fiq8u3aCnhu92DBmA6nC26qHIW951Rt5ozFvvS75qx1kvIKEWp6och0b1bK8n0zdaGKmH1xwTfmK0Au7p/uK53ud
# DATA 4Wo/ll8K2IFAgcXRhO4uBbn7F3xZysIyjkLZdENBvKHlC+d6WctMQvlRFPhwkU6V7L6yTZfskjTxWMyzMY2HU9mQfluCOKcBJEYK
# DATA BiOrvdlqlo8n4n4VYiz6gQWV6AHrNY60l7YgMwa24dgrEu6Hsey6wpZ4wUjR7KHkGchdVk9LHhdagQc/C8jC4pVZkNCrTLV1jNfB
# DATA mhrHI8FYIUyyiI0EIRYUWUENh8Yg6dg+kuYpwnwhFCjtVcR0tg9+Le8UyNYw1bR1pCUoWa8yk52csYV65JntAnpP3JhtGI2XRVY/
# DATA 94ZnNtQ409OZnpuYns7WfH5tzZXW4Q1Uq+YTHeZ0waIZNrDM0LdgdnKsQCGfRLJMmGorNHuIZZe487156tY3X/KV/5ZzOndfpR50
# DATA vmHpY4EI1xzhasoJP+vMolwIB/xtXoR7/rieNNNOgsmCvOto1BHz2+hf3f3Jwmk/3sFHhbggbm49xV84LRsIi2fHVrQ9NgcHPwyP
# DATA ePoCPWdjmN3nJTuZHI3MoiD8ifsU0vhIlhdl7gQa4Tg84LlLyXvIy1lTbUGpe5R9hloJl7E449jgmV/rCrEeTlaapnVsVAnmK9Mb
# DATA T8cDhJrGT7F1XZYhpXpfOdzjyo2nDFNGFeogGuzPqLuwYWX/fPLlya8ZSwaC2Df8+U9AlzE27PcgiuGXky8XKWX/q/nxV8ffHn8D
# DATA FNm/8YXfn3x5/CdcKnjHfzj+ilFkv8Z33MCvO/l7+gMQ2e/odQCZfUM/f8Uos28pgO/w28kXFMy3gJWdfOFRGF/Rhb/HRaDRHLvs
# DATA mbAOkTaeesEfwnLluva+AiJpOHmCVb5wFBXg9qBZ6YTnjuNQpj8YZGiGiqPSvIYEvQxvNuLAWJt8Fg+YjUotOuTdnDSxDKcCSY2w
# DATA VZ86s7XUMoFJRzJQOmiZbStaHcZVo8vmSuXyyGXdWM5hpubOH6srXFEX6GUY98ydVOmkJk4uGF7G8/w45Q0IaA68M0xH1RHMNiu1
# DATA C6eY6c6mF/Nz4UCcSmmnH3Vnsk1kIOx4SH4wyJl7MY/VXj0/KA7jEWztcECVG/tI7mhPL6MzxAqbRBSwgBTiEbpgMQOVZSRtcmDw
# DATA zZtWzdUmTr6pXRe+bG3kHb3MWQAXZgFobtn2A/8L4SC6ykH/osf8jYb8LUf8Sx/wpT7mEm/Ty25E87kMblkuxV4kc/RUPFJM4faS
# DATA Xn7fHmfDtE+x3Od1EzS6GPs0jWXEiKNhOOaEy2vRR8m5AaqdoC5hqUUjk2S/Jo+4Uu89I86Wbogt45xTlcKj7JjhdTLgAwgi7rJD
# DATA bRhQEaSIpdfFgR+8/MkoOZTTEV21uRTYqHHERd1PZhOwv5hBFbfjAbIK1h2DVmg8YtwUjAXRQGA8lzlDoEBOo2Q5fMpxzBzHzHHM
# DATA LpFjtuFIs9GUZwP7+OpM/LNY+Oc08B3IzIHMHMjMgcwcyMyBzBzIzIHMHMjMgcwcyMyBzBzIzIHMHMjMgcwcyMyBzBzIzIHMHMjM
# DATA gcwcyMyBzBzIzIHMHMjMgcxuDMis0qwFjcpZQWa9XtgrP0Mgs9yK87YcszrlSbnWr9ebB9VW7e36PIKsEtU7vcWcLPuUlbV+0Gzw
# DATA 5yogY+pzjTKWPzebnk85XK2Vh36zXKR/1Wdff56DelHOd3uVZVCvSnMhCpWAolCufOo3yp7vA8HmVfzy1IfbuHkaPqwRhI3O0jcF
# DATA 9QUcmt8IwCXzqpViq+b59RogaH5AGedXmfxWa53yuk613l5OK7MgakVMB0II9EuN9lpLQGYUlwxkRpEyIDPBsWUtoFbtNSob5299
# DATA yasq5Ub2qqrvX+KrqkJkk1dV6o1LfFVQsVPVLF/iq+qMotOpql5wBm4FleMuTUPlpHe0oHK1Sr3a7OahcvMIuaVQuciPGt0gg8oF
# DATA 3XrUrBqoXKfeiToWVK5K723WLx0qJ7sLi7LMoIe5Ks8gPL06ZWyXpph/9jPzULi3IurM47CwSH+rLaO/wf/ZODgs1MX/qUIehptB
# DATA 3kqNdW5NPT3LAp1fILHNe10+C55NVTK5cFjcYoXr66/aTerAunmn13Z2mMfuWixVrQbDWVm1xp5biHN+WnSJ1qFjzDnGnGPMOcac
# DATA Y8w5xpxjzDnGnGPMOcacY8w5xtwLxphDXYinNMOfhNBipwp2x2Dn9u5+ZuYk43SP64n0Unx+GVc/slq+NPy9u6bZx72dv+BHVcPd
# DATA /Uxx6bRyEcRQ5cwXI47G3FWLcXnnc3l1dyZrz3t2QD8S3B0uZQg85tLJko59b9Hf/ZEfvOwHiI4O7a4E0J7RfBGFamLGcrOsQDuK
# DATA om4K3p1+BpA8kSFIjfZSLzqUDmQsp/JE7Isu8QnGXHKQ0TjFuKfN+gleLFkli087PKHbLcniw85OWDgoxFQI4cvK0D7Y/dFOTE2j
# DATA /Fq9/Iq/Wyhj0xe3eqw/7Q337u4M7+75tVr5tQ9vvU9Vko9YcqjIIGX4cD71BgnNWYe36+XdH1ZquzQD67Ke1U6l8OGtMu7mx/Qz
# DATA wx/SjYs33clqjmQ5asBOyrFWVQfOoz2O3w5Sz6jBf//in5Cx6R1ceXlvWWHuxK/mC/E1P3ilrHOTQ73z+W7pkyQe0bMMLpRIq48v
# DATA L3llLx7FaV+JovqBLkyclhWHiwAQfzqCyoTgAPA8Qw935ipMUdeKXbtaUOPhemSyZZcieYcLnEqiqGcV9Pxr60xGbnloPFk4n2Ec
# DATA JGNIHTrWyhla3EKHrNmKutKZeRcFrs9Dl6ZP0c9YcZSwH+kw9UM04CIsg2nUB9GcUoRTilivFGEdU3R6EU4vYmu9iJU6pZeiI/Fg
# DATA Ns0aAO/a0pqeMrIbUYmbKGN0FTr2YqyIjPtErJg55XpcynTr9f2m8zIXjNB7ufWKWjBXwvUr9OjVgMuK9FOcLGcekhH23lEj72lK
# DATA +iYYE6XsSqakXysvk9Kv2lL6jUrZ1tL3g9VS+pZBg+hzxGliQrMqrlZ5Of3czVa+2UEsqOVzzO5Wy9r+WK2rX+N41oLT76xzmPUl
# DATA YS5o7+sDjJRuPoh4VxnFwgxCy6Fb5ReVMxkTCpMGTlO+3LTjYz4TcuX0Xjae8VAoE5C71uW5ArmY1z7EuMkt3n5rdvVyXioHHz0a
# DATA aCfUTeTenP8pw3tm5bKSjiA9mcIEPLtIhHfh3xOpG2WsaEveVs4wGjNdmtBZdn+uk2czCMIfuVuUAC9VYdaegeQM62kw3IDFHDSD
# DATA YJUGTV50xqaCLfK/lnPCJANz8weMhHqFgn1begiyIWCn8g2efXGLvIXh5iVuXnLKvCRnf7qpiZuanD7juFaJO4zxqOA6EsicQaZy
# DATA 96aZiAjwgDWfTFuj0gtTFrmC4BRrjhkRqoIopw1DcVwaITQt1jA/uZhDL2CbjY39Fh6tbYAJX/MDEZ6LhDALVynaNyWGKnRqpjTM
# DATA 6KLsST+dIZr7/NssPaIxd8RML0qgdBYFBSGS6ZEeaBlIz91F+kQHOu4n02R/Eo55qB5HMKSVvG88YekxSWJ+2JuGjFV+L5mIsq4a
# DATA 6+bhpoJItiw/Sa2YIxYOjTsy9G2HCoOMbYKqYxPfPVanDoEihz7cPeGnCVaiH9p4UXjIQRhgqTX49tbFPu6yVbc28vPGo6TAIAUE
# DATA IpwagjBU/KcG9NxhQTiFv9CaxJmynrBs89p7qlja6LKFT2D12qHU3zVpuocd9qME5Nb5ZImZkOfGLqgqmopMZuEDuPfVm5GvZLb1
# DATA QfBVyAbJAv4BwF5EHmvJHZZtg1FTQCUaSVLAvIP3NpmlKj9UwDHlw72DJO6yJDWrtAGgIFlKA1TCxNghpNbGfNKNd6csn9JzrP9G
# DATA aCLKAS6TMh1nLKjnhKuTnszCoEM3HCZdadwoPL5sysrTh+eSXg8+dV12WsNayrDgjWdtslCs51h/jhth2IUF5E24DktlpbGL4cX8
# DATA Sg8kdhp0yNJOqU2uS+IjoMEV3GuKQcRKIghl8kLqGWJoe1F3R2kd0/O92WBwpHgrKqbsxkm5okq6hzlSISsLSp9w2E+UOiJ1kNgJ
# DATA SkU86aMdSoGhj59H1Iph+vzZ044W5mzpjdWgnen8XJvO27LCrlkd2t7zvx4W9hgjgYZdslEl9X09LezmqEk/E5KqpxEksn3/muV1
# DATA kVCxvEL2RTPF5hXHlyLFlPuN1bxRqLwLjYwgqRGpmDXJwHaHRmPdid19n7VLhCtGUxXWJ5ZJE72Pfsc9b8aZ5YzeA5LZI9jlQiOj
# DATA epPdKzMT2LSyOz2BhRdDiuxI3XQ7GaxqnmIvw85F9eWpRbjMwbgWEwJXrCE5L+iPwwJjGeLxBDU6jUwzEwXn0ExXZZsNGfZD3EV2
# DATA bs7bSjY3RIttLXS2tHkKKTk1Y1FybeAurLMt2HrPm5WXYc0Oo7YSv7apZv/L8dfH/1I8+dvj75ky9s3xd8e/Z7oYfTr5zydfHH9l
# DATA E8ZOvsSVRcDZ/4nLx7+jh79mRNnXHn35ii5+Q5e/A5ns+Hce3/MHZpz9g9x38lsFMvsKJDV6wZf0728VyIzj8xXidPJ3YKAx7+z3
# DATA x9/TD3T/Hx3b7FmxZaWRo+Fp8XVesjLkTawD0RxO1MV58pZQcFO0esSRWvlPobLIDHnxHiUH7OUJJ5lXySIhonmsRZm9PR8NhzOz
# DATA bdqso7hqmtmSgrk8opn4VNKFl6vr87fLDgJz98MopRGoIwM2F9IFo83EvSR6/nCtyMIfUwsc2Gyjwrtwrtk9z9I7z2YGpgbwojGE
# DATA dGYDpnC0j/A3TlMo9xyoJxJBsXPuP/gp3S+a5gXNqdD7XQzEhO2fA8CLPbo4WOCZbVgzV9s4i83uuuhmGybFcc6cNXBWa0Bjzc5m
# DATA BLwQTq0rNAAuY/zfaPjfbvS/wsFf6udCTlios2tpQZdBNltIJNPNKKvSxWiBcSbLyh5VT9TUVwT0VPDefvz4waOCOliqVoa5ZHjP
# DATA 6ITsB17Z4WRghIZTIqMpTVRZas+DzlM95m6KNzNVwaO8hjJY3gBAyuIOMGeZEZAHnI0nURe+kbxRYBsDBW6m6Cw8GBijjjIP2CoA
# DATA h0rMQ0FOcfxTek1GN2OnSnqU8lFKdU/b8c0c38zxzS6Vb7bZWLPRxGcrA/lqLf6zGPwXZu877JnDnjnsmcOeOeyZw5457JnDnjns
# DATA mcOeOeyZw5457JnDnjnsmcOeOeyZw5457JnDnjnsmcOeOeyZw5457JnDnjnsmcOe3RzsWavWqtfPij2r9hq99jOEPVtYf94IfcaZ
# DATA qzKPKWFC26pVcofF/Holn+tVYTlJtjdzGddtRkHUm8M3VZtBIKiueXxTTbLYioe8W+Ih7KssHtX5Q2uVLBq1eWzdMl5Y3eKF+a2m
# DATA YVDlCGl/Ves2/UZ1seY0a1R1mn2pc1bywnq71QmX8tPWJa8ipLRLSl7FonltnDx66MKSVxXG1yUlr6qe3ip59NC5kletVG5EI6lW
# DATA m5fXSKp1/xyNpNosn7uR2Mm78EaSS97WjQTJO28jsZN34Y0kl7ytGwmSd95GEvjNG9FIgmrt8hoJxeIcjSRo1M/dSOzkXXgjySVv
# DATA 60aC5J23kdjJu/BGkkve1o0EyTtbI7GBreWmVwuCg1q9X23VDoq1+rDot+perX5QPQ2guroRnIWGyZauoWGy0WzRMKvteqUZnIWG
# DATA WY7Cnm/RMKv1qFkzNMx2p9Ptdiwaph/Iz5dLw1SbeWV2Zzl71LKb4WPyhJ1MdNup1uI19iXbJnKhYv66eM/8VoXFJbMmL5mVmtgq
# DATA I4tmuVDVgvnakOu8epZ/TM8Cl282zO6m2eT+JBzm1uhOS656Zsny/OINeqV+Ic8X7868iKt2SMqLfCkicQUsBIKlhkXUp6p2+eWC
# DATA VqsFD8x28E72GC1JFbsNF3zPi9uFVnI/Ha3T0TodrdPROh2t09E6Ha3T0TodrdPROh2t09E6Ha3zAmidi2jO/bitAIpYnYPpqeCY
# DATA mkFFV2775VozaNTv5OYs6jE+PIzHNOKQDPPZGFde9vFkpXZHsTHfUMfYoR8wmvYHR4ZzxYhEignVqzexv3+nwljEt+LXBan4Ls6Z
# DATA yynl8WCWehBs9tSL+FkVpVXP3/MqwQ/N2zKhHZmXUh4cRIzq3KE4/Ahr/LvLQrJZhtY5UycI4wRhcoIwi4eOnTqMU4c5uzrMSiXl
# DATA y1SN0Z015CCkvaC4WMkBG214540lIXNzdMyuAmgoQyWDPmQgYxUOvnoKSFA/mevm0xyyDW6EpSBB3+II8k1lfafBCa6mCZrhHCxB
# DATA 9Rlhs2DJGIOiToK38zfx66cBEa3gTFLsayY1welpqWyRDLE20APAKyomwc57p8dXP2ciay5YMd0s0zeMqbaDuJ1CKBGSI5ndQl3X
# DATA OI5Oqy5ZIBl4Mrtkot44Leb1NbFeCfkzXYCeMvF4qAr5mYf+LSP9GQsxMr0feiaqY8Ly4ObRNfI6sA24SMMhzwF4eYYFYdRcs0OT
# DATA KlaLZqgJ9kbS9KbgHfap8pFxONmPrNBU7vZ61Ne2ZxP4NvAcTa4mERSa4qkW+FH+apl5pCzLzUpMVKWOxEBmHUy7npW8+8mQ3WLU
# DATA 9RWUWM+oa/SfMtElNZnryhPhROkiZbZMBpkdUrxmE/atKvGhDaiBz5tSjGOeuInAiomAs/lfCJt/W9LJTVGKtHdKrEeevBXziClq
# DATA ibweDZG4Eav2UNsaRmvZJ9cnL/lsqaudpi49t8fjMsAniwKaFw0/WaZDuhSAkis7vSVGKvIywN+bsOe1ibD0Dlb1XHvH62JaG0Nj
# DATA S7lvRf5jXGXMgoMAiYjGZziVMlfm5iY4zEfZtFvjFd9+/N67Be/+o0cFNQ5Le+FhQWm5A2Ip8yIRWhxDJTTUSqqs1EilYGQ/4zSb
# DATA N2iwHTfweIphew1R8ZF0BrLhbT0s8p4VCVWJdYruQQl0pORROXacIEpYNwLNLxp1oAg6iih+So+1QLWXqmtfL7OJPGtelXUtmjPf
# DATA gZwSdS04K9a0jraCKbLBrQ4YRuLPEBgpzH7RvmcDenKkJDFVLEveA82pQcx5dUx3ZKHXC+PBbLKOZvlQgsHC1Sqe5Qtkgdv9tbPB
# DATA nQ2+1AZXlcR54p0nPmfdrTTeb45+O9dpjNQZzjn0xFNoPPDiq4lTbNxLeJDMi49rF/o8/Ww2Bk6w5P0Me8SPDKKF7ujOOhCRGWIs
# DATA NtLGxt/ORGO2dzYWcs90C6R54uvdV7Xh9wjHvLlhQ78iVQBsmXGovuDV28ZKnErvPZ3gowhz41UdcdaTvTFJaAymht1fesNPZUzv
# DATA gdq84pYPYLIhlaLFzWLTuPU23nlbv18Go/loKENVGXDG4uE3de/+WG1O5Bpc8DCs9KjvT6jMGPtJVW3a5TvVGFHwZDAuaKltcO6A
# DATA KU77Em5XRWtFPN4LR1SnurYtaCJzL5PAn/tdomCbbsb+ohKdRBDv5sUDbXmdHpGfxZPpDIrqLCVuxUEVMJt5XFtZUp77lEkyMJH5
# DATA yZgVVcwNVMmjKaukj3nwpAwaDHRVT6343FYFdVtVuhVc+vXY70fazsvyXky+sDukQV/PcjK2j1YSV6T2tJ/MBl1ul2LOjmD5YeM5
# DATA plairi4FXPLYviQLeJAcDTkIss/Bsw4hDm/J0INF/0nS5oFTSczPRsxCVCGtA4KPkkOlV65N53Da19H/YMJy9lTvPRY3EWc3r7do
# DATA vzE7nckap2BC7W1GL0WdHd+DH5iRmtm4QEIBsqhv54kRSPUjONhpOI9G+t6uYj1ma4PrEvOeuKJVekIRz4df3bj3lWcdEdPrGRlX
# DATA oR8Nxqo/kwVPqy9iGXwaKJMcVGEchU9QwtJjou5hzbIbDfECe4alwAoUiswHGQuPVmBPzZQdY4PPzfon6mc83JAh/nzZ9p9//tHn
# DATA H45uvfSD5/0/yvpo8DE6jHg0A1R1fHTh78DaZb1W+4FaN5771y8HQeUH5ey/H5R9v1Gu/8ArX0UGzNDm6PU/eDH/+8u//MuHMyFE
# DATA dKgDibs8zqBS3Ep5L3KRsR9ZBfHuv/sO9Rq8zEntOxl0eQmfHihRWC+JVArZtvt82EZ//4TsQ/05SV/i0Qud/iBue+ryA/qqb5mY
# DATA B9NZW/ln9BUcycJwoL/PyHR56aUPHt578OCNh9hAfevWrZf4jM1LaoNlT/ZVs7NphyaT3eiVXnprl3cz4mTILTD4blOveBtU39ud
# DATA QUwzmFt3XpKt1r20hHyAm+/R0aizg4cK3i2arzdvWTtQb7FTqIjQi1lu3drd1f6lUvQ0nu74u3demt/3mY8anyP7WD1Eb6De8XDE
# DATA b84CijrIrYL3cxWZ5e/+qPCS53mfTeUUySs+b3coDMOnr8962Pvo16vNWuEJWZmP4v1ROHjl1qN33vqbd95991YhnXbj5JWf36Lr
# DATA NDzcKtwax2P8o75/9Pmuyh61MTWaTGjo+eUv9UbVlAO0L/BiuWx8XZ0lsod4L3daSz/fxVgwTdSxCpX/Ohr84GtcUEf8EhyMwuv/
# DATA Qg4PleL0UdiL3iG7aB+HFHB7Cfl1HyvZu7hz7pr3qldedvkun7ZZmgZ9RcX1EIbMjorv/Bvp/uzU1nxQ3ucvoRK/9BJNoeGm/Jjp
# DATA RjvxKB3TKPyxFDpP/ndfQREjC3gFHZdgA/CHElsTKaZQO7eKt3bxwyAa7ciDlJDAr+AanpxEJewn4G3EO5NbP79X/B/D4i/KxdbH
# DATA pduv/IfiRy/fyr8Q/01CTOV+hoS9geLfufXO6ACnfayehJ+5tcvPqIF4j1t6LjG7OhFyC1eWHar5049xUpdiWvN+5GFDr/pnfRw4
# DATA XC962iFbN5WJpIoB7M1JF70B+qMS737YUe9E1fkY+6t3dndzeZpSTKfhqIOqyI8XPJweMNmpru5StfP8jXJHTXUVxjSaqNjp63s6
# DATA nj8vfyQ/6Bux51tu4kOJt97pUrHcUo9Ho4N4koyGam+4fR9N53rxPt372ee7cuWN0YEcCbKTOl8JwmKPasBHn9Vrn9PNJha7utJY
# DATA WWO9fC57rF92VeM5TybhNLQccOGvmKxLpxGP7BzIXrFYjHx/AUdvOZK3yM7D0xIMX5jMX3haLs9d2rul9qzItex9y5P101E6G2O4
# DATA otmFFU2VKPzHpz0/ppRJT8E7BnfoNQXP351PzPLW+vFHVrP96Ef0JE6tnhYzneF29aHnrJhxlpdoeIxGXXUA1bTX2XAHhYxbSjTZ
# DATA oO6Nz/mh7LEOQdnDT6PkK0F9g+b7hhWNZU34r7C2BMeGN1Qcrx8nnSc4XYN/qPLRg5Mjnj4VZL7c4fqIkwwoOHTKAtMj07+kgsQO
# DATA LOp7FS0PtgzmtEzvU4tEd4R+BpeUnvnDB82SoZgupv0Q+6+kuZreb48iO4r4ojiylOlSehzBdgknRz9mYcFkcsTCdvHTvVv04lHY
# DATA meFAuRnJ0XnTVLWrb84ykErtY2XFcK9qbtn1bnu37JpmHtE+8wTdSZKWQAjb0eEUcOUnH3/w8Cfvv/ufvF/Kt/sP37j3WH9543+4
# DATA /27BKydAepgwOXX0c6/LoWWvoO7pUCJPzS0Kh/naKNfUQIl2WPqECm5HVZmXuWlmL5naCeeMVjy1PctKLFGB7fw8dxv+u9XlWoLu
# DATA Up7Cp6K4d/HR5Hopy/U9HPaCdVnCXzUakPrR08Ji0MWiqhIcuu6vXsHT5hu/zZjT8nKaZhe7k2S8dw8W17JwU71EQ/bp3iih9xwW
# DATA MfONAZJJJRQquSJK7hb3aKYgd5cGiFhSFcGT2ubVoehWg+8wU/SAj5/xRRnY+WA/KsBZMJ1Noo9lC+Xe48lMHbzWH8X63KuWC7Ju
# DATA ytd38wVptRhVqNqIgp9qvJO/fbPhSoc51wOubKGbdZNsiXkx+8Smdi8p9oWy6Ofro1X92CiTTA+n07DTt+P60WKpLftv0zz312a6
# DATA OpmXN7A3z+//n713X27rOvMF+28+xbbj0xuQcOFNsgwFdtMSE7MtSxySspOmGBRIbJKIQQDBBiSxaXb50unkTFLJpCs1NdVV3X1S
# DATA Zx5AVqxYcWznFaRXmCeZ77buawOgEqd75nTOaYvYe+11X9/6rr/vXudsqXKFOQPioZHv7I9L8kv45MYF5tYSMrlTwfQSHIBpRL89
# DATA RJePnkceoNt6YsNuTFmi0QmvD1xjB5m7PAlPU9P6+ub6u7fv3ro1c+XgS5CSYl+a9bqilus7COBQFgkAb6KSbGMSipByKwm7tjY6
# DATA Iq3+Jr2RpeNiGMvXast7kAGqwnTDmJTvhbUxir4hFj76BRRDXkw+pH/w01w64RBsitsoGWEGy9WkP5WEf5GAIdzsQ0zDmazTPwjE
# DATA qiv6ltz49ZtvJiR25pQaVEitrbCuJXfw0m4nlLonQe+lPmopDxK4n9pDYGo8RmSblPvrKIWltwfox2125IHWoe/T88Pu6CTrpLhG
# DATA sNFaLWQHWsC/NZO01cIVa7VS7jQv339SVeIIo9hPsm9C7Tef/m9l8crqVV//t7i4tPpf+r+/xP++9VJ9ko/q+91+HViHZHg6Ph70
# DATA VxZefvllAu7gfLVofGHDGNoY0OKL5orBMFNJb5UD15ZioxKStno9IAtTtIJopri6qn6hT5P6+7ido25Q/ewiPtjIUgK+uD6RLYj6
# DATA 5/Fk3O3pXyRD6F95r1gLCfOhFZLtka2P9PWT4+MRJ8PTD+C8OcpL6v1k1IPOMxFVQ4BnJAcCjSE7SsKC/ISnnW9Pc5HKDQHzvWbT
# DATA OuSuQfxJ9k9pifTCENOOFpVR9sNMTIE4NyyA5rRuqt27w6NRu5O9i8AHquGwL/qKgmnimwsdykogJuVGc8SUNjIQVUw+JRgfXFL1
# DATA HV/+luKGBB4qYSlvSAhFB9GUHKrSsqqPhYwhqU1FA4AOP02WZLiNMQbGjJUsRVUrSZdf1bp5Kz89QX+ZksVX0jDTZ//67Eny7PNn
# DATA j5798dnT5x89/9mzx/D3k2dfJs//Ef74/bM/JM9/8uzJ8w/h2efJ84+ePX32JRT5+tkfoDi++OjZF88/ef4LeEVf/wF/NhKUI5Cz
# DATA 5x7I9Sjd4bjH2gky9SX+kQsPSPJsa2BzfmQ6bSp9yWGRTiQD1oPnuTM5GebqXdZHO2ernR90u8yfoMsZ3rXNZSWssU6mUyHhmNCd
# DATA ROA9eR/Jx1BLuTUj5gJrAb1vOiOK8A+eiImNgGiJ3XIXHE3zD1CCbJL0WCR6Yk0Hx7ADSiKEYjf7g1KZt0W5WE7FWYy+PuxNEIkm
# DATA aAbdlP1WTKkBmhcoEZkCreJ1tnU+UIYm9CVgLkBCc0eiRf7WYceS6J35FLF+66Yt1t/c2Fq/sXNn6/tulwMx2xmH3Zr7XZQHl28p
# DATA TXzk2+AbHiyevBpt4JwmpRys3aRPZ5BeygFn27IoqLRaHLVTgsiGKqiVAoV36Y2GUZ7tOb+qe2eLlatL59b78hv3auXL8mDvbLly
# DATA dQXlILtpiyz8z2dfwPH/HRzyj5FAfAYn/ksgAV8lzz4lSvDsj0ASvoaXX0NBpAaPKvAMnnwIzx4lz55iiU/g76dajU2kkBWFPYRD
# DATA KalJgItKe0S28PpQpxdVZtZUikjn6S6l4t0UPUbzRr2OtEfmVVeAR73eHnbr0Fa6F5/nxSuLwTT8H88+Q9IHVO4REj8giDw8GCnM
# DATA CZFMGP9TfIcE8ac0GV/ifMHPZ189+wpI4hOt6wYxlfTAjra0kjr67KXk203RQVPxMv5enrU+2JunuDpPsWFs/zF289G83Tcknu+C
# DATA 5798/jGSdb14oiOwNNikfWENNnXU1u+NCaOH/g2Ecxgnv5BN4Fh89Bp6p8epcvdaY8+uTs3WKQvwtq42tpQvvJC/t0R7hfXjH8nd
# DATA H9T3LpdLcBjr5uzVWv9QhaeXyvU3UlH2BupxrhDd+PoI6nREymSY3bO0hoJ9rZaesweweUWf7C7vqZ0Es1aeMXR/vA3naPPmociP
# DATA qtk7CX2Hh/n5r559WTEUQJ12OvmPoPAjrAiKAWV49hhpgNAHqFzN9R+e/xx22Ne4PXHnwu9fWrPKQIaxk8xjXdrDk6zGbU8hftnt
# DATA y0adPgkzzgJNyB/gaMGSJzSoz4XZgR4//zlwOXaPRRElhgZENrSpHb+NkTke1sUo3YWOvl7W6cOVoSDVZRXgDEpMpfEX2bOgCB5G
# DATA 2piyAviVJrC4l2Fb4nMyf0Ax+rfZDCn0oXophfPwUvoND+P5J5FV++r5JzAntI3xWvqM9tbP+dzG7y+6na4772Abw4Q94YnEqoMt
# DATA +/znCZfAh3onyHJTt2OrDVJqaTx4P+u761tswAZyca82/TdQBbtKn6Xnnn+ClB1Gtra5UTWHcY4NISMqpWubm63NO1s7zZXFpcV7
# DATA /a31d26vvbf27nprc+32+q3W3a1bTUljQ9zxg/b9rLGCuA/91DmFqfkSOtPaufP2+m0yVtAgmBXfuL2zvnV77Vbrb9/baW2v39ha
# DATA 36EiIv/WqGjrOHtYWkHu3a3/Xn9n6+72Tmtz6873vt9cutd/Z23r795cu926tf7dtRvfb93auP12a/322pu31m82CWuWDDW8Wii5
# DATA +lxYbIVIVy8aZJRvBNpWMWh0eaPKULgK+HX1ypWVK8ES/TvTTkNseGs+/xnvMNjBUBe+5O/dRTENqN6zQzCp8+YZhXCEu3ozIbO4
# DATA PIUbhB2FFyJ0GZmEL2DjfAX9foI058vnvxRmUN48UrqWCOMn/bVMfCVjoW+4rMbZeWgs14WnuQjQauzuOfw5mr7jZm8yYR9oeLpp
# DATA hmzTvV34ao/A7Oi7QpKv3FpbYmwrWba1YZaNcpBx7mejURdk+jQ1uhBGkSTVh7LcDtCzuHvAgQWEX6F9ZhUNTfYzdCBmLQgxKagO
# DATA bvqzhk6v4czd5nbeQSuaZki5AryR4ZvUlXik36Rd0z9eCssGN9fnRGThXoKdAzTnCW/5Xz37NVFWfIS0FknxZ6iKgKMADAhWWlWl
# DATA n//CIdXOdUyLwH2gpzJ/eTgPMuLtbIwm9DwyGTnvJdmJcphUheG9nBDT+BXxNb/HziH34F0qX8mA8B/4LX4AyGbiOYIDD/wFXHD4
# DATA EVSHtxVO2BOzJPF5F7eO4r7NM/NyFXwBffkF3xvSiWBYfAP7CyCsuOpEGXfOUiCo9VHj1UXUXV0Q6FggxOtN3dQaxVKcbuymN9d2
# DATA 1t5c217H2yjdK9fUt7ZRpvR2dko6u0oSaB+99rR1VVZcvYpetLBWuE3/QCuHpJuI4RNmQJBHw4eGl+YFBc4SSOfnidNxw1tJP9Sf
# DATA WlzWggdJkRaBRFqC6080xTmm+ET7XdGKeKeAHksV/AQDcTL7NGyxOwmU6+Y0Iaid87wa2OZkjNLK2IyWtqy4rdswPOv44lhYoQTc
# DATA NFn2cVQlq/z8Z7Zc6zKSZ2BgpektPDGFQyLjYa9L8D8w+/SnWhoOwMIn1GHVe+7ZGn+kLqayp8akz1iNeR5rDI2bqIor+dNGPl1p
# DATA udZjERvlP9Uf99ISOwT3mx0urP5RmgBVlTUceE6DSTc217gCFES/2xvst3sbm/evqoder2Fweg/D52rGhLvXj1WXwomXHY5Q5RLQ
# DATA K0pGTEpQLtN0qO1lK5ZJgMEitUkfmO7SJVUR2wbQxwuvNDk/pDCm4jbtkppIkVCsDDKnOH5ZEZH8iBVjICd8QUrzp9HrgV7wLXBd
# DATA 8VGPicT+nMQ7m0IkrJ94YmnVrAvBOfZqRmKXhMzAi9/Q2EGYil8h/1p0OxRQN+seUN2yKa10+4UJrdtZKMcF9LQ9QVnQurhqybNf
# DATA 8837mLr+U3rxexnr57Kqv6eVIPnlBkoYely313feu7P1tscvxaZYpesYyHjld07OlSUpXkbfWWYcD5iFbtk3nsfYC1Oc03UVtGR4
# DATA ltBgghFZ5eALZtALPyL/2MZC4DV0du5Qb60VjLDaoVcrlWbSF9IBWft/TkgOZ/H0iTbk2q6fjspGS1HESX1IMu/T5O317zffXbt1
# DATA d13pSeCB56lDkoDOf20LBayvxBh6yq+LgkHU2QhqmDKMaM+/IiPbZ8Rsfc1aiY9IULeEK9HNsjYHBa/fp3MIJeTqqkbD5M5xG3Pl
# DATA FdPTqRPsianw5/8uYh9pS3lqrfWip94A4Osfa8FbedRDz2zDqYqpMAbVhal+0Y73tgjfrmu7Jckik4vT+DmRuJ8oHVFAx5ge45i+
# DATA 5qHDoH4ZkWrNsUVLWSs/bi9fuWqPptM9wmjGpvIQqEmRsvGytezCZAlLR/txOyAesoPjSf99PGTERvfaJ/uddkNZ9CgXgxV3UK4k
# DATA +6mvT+ce1ThGuUT1OeOS98fZQ/5L22o4ErWFA4Er1XjuivA+GIxDr16xmvU4WQmTvCHzraSzRadmHAnag+mOHqLJGj+An3iDDY0l
# DATA cfutNZi57bvvbBuqi1rGoWPlniNChDVoXHPZdIa6OZcChDaNMZKT9YQ2+mM+o7yh4CDoy5pNsTjcuj0OjIZgH2Jn+5Qvp0mSXuYe
# DATA XiaHf6+Xak3uExpBi5fGzHuFb5E+GrtTjo6bvUzkIK4YKS1fjAYPiBUM+m57MZRZbUKO0DbXXWgqgXVoVw/J97WcJCVvdcrovjd4
# DATA UGwoUWYAYuOx21GOpnDlFJH62uJh6LoQtfHzH+MN8glQrS8tcktJGZs0g/WYHYKswLGtqF7ItoanAbHADa7sHNGx/IvfS+HQuJeo
# DATA 6J+2C4vUK9boaBqJwVZjU1RBQK/gvjfe4jWOw66h24V4CY8z/6Fy9c71E+FtnIKaW9FbltROvGttroP7QV1MlQKMXD6UkbXnVELO
# DATA B6jS8k/03f77fYzW17Cv8kXqBRfJuL/d9LeYtb1I1a4Ww10BfKRWgO9yX2lCk6ZuOj5f4TyW49NDI5MYffyEZENrKMXDv01wJ/hK
# DATA OsDzkLrLre6HVCWHr2LuiFGpywSzS9Qb0RoonoYq2lXLSwhz6V65HK/SGq63Q8pGXot+SVeBUhRgD3btkBGZNtxnh13o2YhceKXq
# DATA PY7+xFaJ7Ct3DRM8J12SMUi3nJXQ3xTtyinfWiSx3z1klsCaiHm+9GcDdRy7kkUkZUMcpaUhIYQb2eWkIzx6Lk9jyDrpnkNd1Qe8
# DATA j3BzkCpoa8D5A30ewh02xfHSFqiO5ANv7853oP5vuVCFJP8jUK7fAlMMovLzfzJUjFWVQMxJVgbuDMRRZE0DOk40UFNIZp1dEWvo
# DATA 3IKuCUSoPV2UbhCZTdLb+/mgh/nUrAmSL3W9dXywMNclARz5oHefMgXlrVHWa4+797PWeGDHSSEj4JQlk2oYauWw9FXNrUzh538m
# DATA DLFxAGQm/jFaWGlmSZGB1nsSxp/9Fu8dlloe0Xw/tsyIarDq0BCxCq/D2R2mq+uXUDdI6yTjf4TktLjDLpvuztWC7IB+NhmP2ggk
# DATA wTtBaSSAr9VYMogihPNvbDOIJnjUxxBfzqPUa59mozzBTK5J+3CMOOaDPiWQJT/R6wLWwkHojLaiG9KWmpiDjaFv6sZU39VO2yc9
# DATA +yo1L/g5h4VUC78rfA+v98JNbJB16onWq/sHoXCJI76nUf2qtOaeS2shjBho7SzSJdIKzag98BCU1adQEOioF74N9OmaG79N4zLy
# DATA KB64s1ShJ6WN5OzcaEKUzeHO9jSTg9sL8k71Z1ZeF3K2j4ijfUqnE7la7eaudH7EbeAx+bE4inyJaobH2sgjBorHBfSWLW0svn9G
# DATA OjdWWxItfuIoIlxPGLNYMbuogBapkxfIkcKVxUUU6/LkctNuzgVHcpD7LXaFUyeTbyWCasu4TAI01O1XydlVT69ge4E8f59BlAa9
# DATA jkZtou204N+ps5ywo0IKMvWkdvhHVCg//1h1oBrIlhx9r/gJ1aq4UJvzKzNKhdTkRdjN3VTPOdrTDOWUUXFrTinkNZE3NI25XhEG
# DATA dUDzI+QfsbIy/2w4107xXChVg0VLFU/k9cA0rb3oC8kPc0742GabjJLQUa6FnFZjjuhEtY01u03+JgRj4bB5xcrSGY4ahVOmvZQV
# DATA ErU+W27L/iBU+Sg3Y7+Mi72qBEkq3BK/8efrIkJwOMg5JF93LXXPSbtB+ZfgbiAc76ykgjSsQM6ewRoQE5JWH6u1Q9U/ikO2temM
# DATA brBDYeYqSQvBFJR655wmBYsV6KR+DSP+lEwfbDR6pNxUk5B9ehxqo1RCUHfz6sM9hxBAUZ9spVXbBQP4CyUB+3SYb6Nbx30d3zym
# DATA DM2UOtphl6PKlE0zfEsMVh3mYEkV60OfZAy0zTDakxNbJ2TPJJFWq2uuMV4VnEU65++x+PwgwGEbZu4YWE1Tj93JUfekTT7UxQyW
# DATA 1T0p7kmIqhKxJE7fvy8w64ht2O4nE1HOqOuWiK7rJaAIut1nzt3jL7cbH8WHkZ/ZgyuOmMJt50YuyT9G9nrJ4ZHjuud7VvSQdUI0
# DATA AMAK+d+5DbFu2rSvtOC379xcb23vrO2s63iYjfVtOrFCRAkeCG9Y6YwZFynZi4jrjOXhvE1uKuDUaIkDyqfMobQfHPu0tlH55ksr
# DATA TkzCZU66OYJVu1FhrOrL4wZG+V4LJB7dkFglnEjPHiO9UqAwOhrPtoOEU8dq/ejgmzQDf50sDl599VUjEetZtgPEtzJGkRDk4Ox+
# DATA dzDJk4131r67XkkmOSdGQH/AB5mVLro/Ft0fHJYhomFaNTLSXfKjyWDcTn4IWwIvdlrIBxQXPspgaicZRZ93CbUIs3d1RIqlsIzJ
# DATA 0ISbSzAik4CKd/LInXDPPaNKPnNL2tpBdzJJkp5fAlQXKX0Fiyk9K1ogKlcJZDbtQ9tr91sMLIl65ZZw8yUeWoVnGWP+D467lAbe
# DATA cuUUzBEhCJ0mbmmlOJAfloqyxVXSC1utwNKDyTWhPKh0yCscQ9wFFql50EWcNlrTB+1Rx+gT0PZbrBJmtToFm8hwppULGI9/JhcM
# DATA W+HzB7aOcqTYI2XkTYhLewLC5yfsGeNpichPxKjHf1HgU+hZfGWyFRKWAyEXQ4oDOszJnpEI5x8gLNYH916JQMPZ3vOOcwmrFrFf
# DATA T599zlZsVEIBR02GpE8iUyECCwreFEESG9p9DkymfO96qeRh4ejlvTv+mJf65dIbjXs1/rN8tlThYD/+ep5BK/dPdkb6iMwX8aGy
# DATA mSkcn9pbLTNQd7sFYw2+EH9D94oIJ8X/7gVnx6+mPK9Bkc089ky5Tr8R7luwS8hpjQ344jGTAM0FbreEHg0gxw9LBArmuKXX4ErC
# DATA OKjdxb3kUrJa3m2semwaVhzMCp4JfjN1fL8RrwgUsx/RFpbllngjPTLUG33G2iQZOPp+TLNAXme9PVKK32mKAVvqx3yYHC/kz0Sx
# DATA /5QD0lnjq3aWwYLO3eNjv5HCcAW2vA/cbRj5RmXZ8YvK8zX7i0rQgrEm+fvUKmT5rFDuAbuHQsmcOgWbCN65rp39U78VcZaccgJM
# DATA ULBrc0f4PeMPoV01nW547ZPhD6bGKaQlV/9T/+D6M2cm5QKDtPsaLIVflY+OyQtqLcb8bcm32u0Ip0E90zNgFQqHZPkhB7s01tIF
# DATA /FIc7waO1f4n0iF+xLGZHn0KDDhPdDyhT7k4twL2lxJ0OMcPn2wze4VQxe7hcV6y7Vs4MXZaA56IC2oGjby7jSa121ez5Z8W+52u
# DATA FJ7rXhbMcjCf/wbzw1OgvV//QIGFnwaRHF8TSfqE/vvxs8fC41x0LodD8qrY5WQn4pvebJqek+NeYPOWHeFEsuP+4wrN9pPfemNb
# DATA O65wt8k3wdz8DxjSpxRc+ej5L57/dyHean5USENU6/ZHjmuBCoRrQNfpj2nHfgI1PQnZqC90zIsAvDQLosbExX5zUwIGLXBZYRRW
# DATA lpX+masitfPq4mtX1awcHPO+oXbYv47tbvcIWe0eea0QnOpeOCv/7Iy4YFNEtdlP6eYjZ0R6YI2hSG8vLhZTlPNa910oRIl3pBNX
# DATA F3Xd2IvCErAykjT3yzblE5e0GTrLf7WidH0WW83LV7LPPgz0mAHpUqpMrdtSmQFk7PzcGT51rBJIR3m2jk6+m4QmWS5r6z/xZ8iK
# DATA odN0DUGP3s9O89LuJalHmtizP6llD8eoCp7Pvqx8+Wz1u2e90II01t4I3M3mNq7PcXGEquN4oJ3uqdJ7n7FphNxQ2fqHHmGszG9E
# DATA fN2CzmsPZUXyMdU7TYRjf05rQAdSMzcqVROH3fhCNu5Q/qscu1u0q5HrX2vOBZfmTxVKKWNQu7Oq/JWZT6firLSc4oHPIzZu93OB
# DATA P1/E8kMLqsF2C228hNUSXeQpLjC6s7RKttXXdnAxnjE8WGcljTbH9tSK73z39HGj5W/2JJgTADwUBrUYH/Ci+XI8zr6pcwH0Q1wx
# DATA EXuu1smyIf4hiirLU9AwVHizpxVF5SVaHLXDLzWDh0WuOAX+Ab9UTvJfkVkNL3dCpkgwVgrm7LfojEPhoiZE/Pkn6mq3MRIsZjDi
# DATA BBPn2tThb6pZ2TUHfI/GbkAr4kdLigdBMW4Ais2qfKnNEkW3vcNuF+2V7PAwIwUhdL6kNIezyNU8I9IVTxtTsb4Hf/xejYf4PO3D
# DATA Wrj6RrZ4VDRcAq3GtdXd4wHycyfOOgxB4kJBDJJTL461FInedwm6FPcQAZzp5CLcu+7AWG1qshZo1Mw4lDa1N3AVUxGm8WDTZpNE
# DATA lELifQGxg1QkX3JECm42E+0kkWoSchMD9bBghMNzpwiWu7+ivlSjDPZ/FxlQ3Lzeikr2DBVRKovxN7QYu4t7tZFGK6In1SWNX9RQ
# DATA ZezlsNoiNCT4NT4aMZC4+vtHAofe6dJjWFNMBoCY4MCjPCRHuXanQ0+AIcsOu++nUevks38vPLl42H8Kux8Z059QrBaszxccBao0
# DATA VAmfoKd4UOiIUAAaliMwrQ/Jg/IXtsz0ibUwsg67MoEYyUV/+QVqw8GwlO5Puj1MpEFGBMvms3PczYWEIE4ImhAGBFeHLk6UHEC7
# DATA eODr0XDQYxM33piKV7DqG2E+1KyP+4OBicUGhXkF+tAjhODsYfAOVNinxAc6fgzhiuFCrIUjtCH+cZxnly7FAh597sskoMA71BKX
# DATA GiK8aVDCFPX76SuvqNhkvUXtWyZGde37Q2s7sFOWWcruYlgxSfJ7sT5LKhAoyzBXdj3iZMqfuXGzpBjnm8JShzNboHoX+27BDai3
# DATA +OSw02GovKJchVdvlDAUT9SUtQzvCKfwf7IbQq9d4Zxrk+OIqKMquXF7e2ft9o311s73N9dxWZGawQkhQsY4vQMG2z84zjqTXjZK
# DATA z32tIf+vtD8Y9GZsPaHCzAk786noc7OZFFWhaVC5oAPWzMN8iG4UW4Jf1iHkU8htqY1fdi5bmSfUI/wZr13N5JjY2kdswPuccOqe
# DATA AFv6VMKDHe+p6Zcvw9rSsbicpNdD20iodXWCR9lMpp1pHxebUbX/urYGuy5aIT1oWJlviKeMUBdvD/f0le1sYqM/s/hL/MLRluGD
# DATA uVVlsxnPr2OM55M4Jg2Zmb+QGP0ZzPUU0j2L/M8g5CyKHfTaLIs5LU4lDTCj+juboFOeWHkRO0MvERBOnG2ZPkePHYlFgRlaURSh
# DATA bd6Ydn+LaxMBrriuNviXIhWTcfArxfWg5Y+B+S64471df+ZOYyMhehO7/M/dQApXOCYp18Yy1fFTSOiayoEjNO81WRteSWzdaHOX
# DATA hHlW/ZX39EujQmzaBazMUxG+2/JBJng7RFcPDI/2lztY7C6UEt6gsOAmE3pGOjH6zoK6/CNf8MWm5u49udP0fqb5naJ+r51X9d+r
# DATA 59VV/WMFXlx7rb2/5zxRfy+xn5xuLE5mGNVjKsxnGBjxKLnY/fCEyP8jdoz4CeKhKFcAg6f+8yBCYrdgAZARNsOyQyfOtKdEI1nC
# DATA 6B2t/m/4fqPES7DnpmicZA+6mV50QCc6Qem/4WPWrJFiyqiyOEMUOng1lJ5FRfvCEx4VdktOLZaSPyvuXb1tPK+iR+Fc+WLN1OKT
# DATA JlxB6WpIFPoZBHUUWkIsIF4SNGO++LbbJqM/Xjvf4T+unv+dOOjfU7HN1C0Ucj0AcJ2MJ9RnR8JZVViWHzDtR33Fg70KnuK3HP8a
# DATA NG9iWgNYZdNxDxLJvdIdsKOv8UbR+gxyBIsZchpwH4Ds/CldD+r6oHMl+leDSV2t2gE+IZRQ4Qqb7qOvjJ1bKY8opN2JDwIIc4Pz
# DATA cV/SjMQcBtGR0GxJ/OV5OxEwCUVw6ne5D7k2pydeYaTMH9F5B61shVduXIsdmhyxk7PCgUpWSR7KXtEnga+0a2zQM3IQAFSKEttr
# DATA xVVmF76MALDOM0FfcwANOXUJs/SFrdmeYra2ndR3L3HHDNUFnuGSGaxQXbIrheGXlt96EH2ks68WGxJM/ESIAYQnQqqYEYDjYgMp
# DATA fwbPMsKeDuIiKWZ+tv3jpKo7+LeSN+Ax38NTFkD8xR5jcUMknCBEgqjXAd0n3XHRkRTzR8sFGZp+il/0SMwTa0F1eFEWyuAcCVwL
# DATA NlBj7rjZ+NZhS3UQrRkGeXCnLEs/PTCWfv45P2maZd5/rKkXQ80V7g4HVce4pdNEuQ7ps23ohf7jdgae0HXclDCbyyNROtpcxbzy
# DATA ZnP4H2L7ZJfamN7kFs6RpwOlez1p94ED7ySo9rDyxonTPjeCrouYzBz/VW7ktmt4jHOf02PwQsjkatfIL2AgMHn7RZzYLEabH10E
# DATA w/wveHJF464Ay4Tpdm2x5oJSu7PA1moRUXY9f0xetoyhxp7GU0jm9FnjU6XlE6wgdMazGJMY9x7k4LZd7nw3M+9Kdpxt9xzGV9Vy
# DATA Ae90BEomB3vBhUAhztfgzd4nsU7EbMy8bI6OCD/b+4YMHBHAfKA7dJbOY5RPOQAoTPgMq89aGMjVYvKkArlKEuyCxOpCofcu0hj/
# DATA 48CM9Q18OLahD4Rqz8VPkcPgR+0xz8294QB8qcbEmBZBJIVHnsvM4mBVKcN37xnwJMWrzx+0GUTT6RA6mpVIzKYPQOUjBJmhz0IJ
# DATA skAHvskOB0Gmc5DOAJEIJCqXM3HpaDDoyHCnHk+1rLbr8V4RcxVuxPlCR/9XDRst3jMcNirK7Tbth16GluLBgz6mbOy3h/nxYBwa
# DATA v23M5/T+oDc5UdeNcacanw5RxZTud/sdMpdxpxt2vkE09PM6NRJ3aMK0vVDoOtNb8ylyhC+ki0tcT9uGS360Ay6Voz3Z8LaorZHj
# DATA P85dshENg/fERD9InYc3D6ExJ7lsUWmNJvqnasr9jsRwBflX2bqyFCYp/1LXYGvCWUBVEJTypRxlvaydZ5KzurEw0/HSA5d9PVld
# DATA DDSNWrbuw8YddQ+0Qyic4cH9jPNIwsZmxb10wXcDnZ555rVzE7lGP3X0mrRZLu6VijfjCDMdWyYfOtFlru4LP7uclBYr5eRSUlpN
# DATA qiL4wfNyMNFkSynZwZUzYzj9sM1gCKl4ulTMYLRjivKTCTyNFlxXJQfbedw+IkRSqaM2ssCdG6nH3CoMZfRo4mRW8HkjBFKWyoKu
# DATA mt0wex0XChFT0xJZn6Wuy1BXGaqolu4Hj8tv0Is3Gu2TztXVD9qjk6ur8JDuiSMPlMnMjkIe1SD5Rl9UsbBWg5f++k+GDERcMpW7
# DATA 2XDNczv1Xyk9Oj4Y1boDk0eqzl5d+le41+TaaAmAuvHm1OyUbtoMlFAqmv6GjflIGEhcWgzd7dCFbcHzmTkzHmfaB43+qA5Hg4en
# DATA 3s8qC/Uj20HNcm8LXd2Mhxs7vZ0Hu9Ggic3tVYMOFhSNOp8jRtwBx/JsdzBlqO6o6wYZvl3E1mn+HcH4GCoELcWGUxJ1udKbq22k
# DATA uSh8Rf+6ZjG7WKQPsY5Vor2NlvSawnsKOBqnl07fzu1DY4vUPGLM0IF/sAzKmV1kEuWYtHN00PNvwNyHNGBOycROy2+5niygg7xZ
# DATA KjtJp1sWHG1407r12pk6Wiafd/F3un11VRv0D81xWx0QJBHD9lqNBCgjFwnlnu4Ar5UIuid6no0iV/ck8s6ewjhkg1wJo/cFHMP4
# DATA 9T+smv0qs+RnrLKOKFcReIU7qMJ4FrlcaIeyd5jvB+iPXbHrdl3aAGaJTsHExD7UpVLNmBhqPuz2+2iPjm4pIe1mWh3CLhf8HDdX
# DATA wSAlzms3ht+gerY3z2j1m/niYu019mPhoWBhPDx+psCO7TeF0Mql4the2z1EPS2rK1CGAeIKY4YHFTu97s6+0XMT+sBjt6/481CL
# DATA Ry03Ig7rc22YwlbLkV108Z00/chw//woqzl3ziH7sjG9djImWhrNDnqC9yIZ8SQroO9qazxo+UMufCvulyvcks1FwFhr7I5QU3qc
# DATA 3IkDj3sdKett2XcPjdRnykZCmhK1M1SEuLc74gnMvCX1N+aZ7IKGOysbvDXgLhcOqyFdPw+Z0jniK+barrEOOBN7oX3p9YV636Nj
# DATA bK/BYHREiUrM/qqxFOaCukzf6rrubkRQVy/Lodu7f0QudDw45LNi0MqOYQP1K+Imr4RyJH7OxJTCYVQCLiRkplIHHYUz4ggIyhNy
# DATA qXwEfB8rIVwGsRQOqhJwNiGz5rbneidQzP4X1CLxUkVRrzxD3r7QngazNCryb4DTpWrwfV7V89dlLGGQ1KjdhRW5y82+y60SlrK4
# DATA vrp4MraPtspmj1nb/js7Gjfirq6P6DueAviwIs5JZFxSb3mneO4GCsLYNgBrLyPfxqIRmPR0VYyhJqaSmmqNiRlH6n920wgulvlW
# DATA 64KRqNpVqi6aksB0Hjt41xeD9y3ElG+rsMm41jSKWiAe8Axb8A2gEqSeA8eF0Be4cwGWR9TPQuMF9Xolz70n8HKYCauP7jlBDOvz
# DATA X2Akm0ombzBm+Y2FwmQMPrLZitAUPMeSxoUwSW1TOiV3+Sb9NAmFEWEaGNRbRcpxUjs2F0xyuK/2T5OsPep1iccSWpzzHZ21O1Z1
# DATA A0J7HIIM3x4LgmMXKu+eZPDVCXLH+XG7M3jg4s3WQpgF12+0/h/pNVqf4TOq+/yf0mV0jj2nByBOo2YRPJ/Resxj1IUltaFJxIXU
# DATA PQ01FSDs1tWIwO668AYxN61GAN1gxAr7IIlP8qAPMljPz/AQ2xqOtkB96PbH1FfcI17+sP6ECTCheONF7UEqsdOKletAxaVooozx
# DATA KBKQ+zvtJ2gFVX/t5Gr7JT+72K7Q43thpBch6BFDt8swRBJDWb6LUwAe1IXoOsUGT/EOCZGE7KL2Y1PYVBCr9S8JHCHXO16CigAW
# DATA A4i5mgEeiuuGFEV14q3ztYWJUwyfMgUIwo0AfOIOwOf9GlF4CIe9i3pCEIWeWsLDE7EEdiPBhU3FEr35jUXLeM2VzEkrUkpbsBVc
# DATA U4xXNn31Ez/HMJq0Z9QlOnkKo+mF8odMyR3ieZQrJ74pJO06gX9x3ji4/z6Hp79X8XNfMw/mAWnSI4OU6yT98D2G+53sYUVzghmZ
# DATA BtsaoXombE4sG87rybVLmAOH/jPFMdzARpHL99PnP1U5YD/lscIDN30tueCg8SaCkqNyZzTcXlYSlY6ikYQpMyRDHU4Cljxhi8ri
# DATA 4Ori4nnhwD3UDuiTUokSirc3JTaodyVhb4pm4IBfjvgRR3NqVFR6quJUE3bECy251m9ATbbThNqms11TDsX1RCo8n+ZKYXOiLXUv
# DATA GUA6vpesTKCEnw7sbtNJlTGT5ikHrphZg7woLUtAwxAFy0jRiDnyob1Ux8/JX7wVnGixAm9Kw8uva5IM0hly83mCtCbB9F6nSipl
# DATA NPL2CJWNlDOV0dypUqsunP1ask4JxJBZgM9yAn0nT7BeRyCthwjYQY0IR0Ee3eNaHGY95LdmebfbZyHOhwqC9p9F4vKlLZ9XVYj/
# DATA 5aBECPU/v3++5qX+bP5Jca9/K8RY0n+t0z+w25y06U7iK/uExat1z51FCFAppuTw/tgDEbLYFhumgDQaDGPgDotVWp1uTtJvycK2
# DATA t3SbmqAIpr3idnEz22j22l4QNy9YMV0RG4Lwk7NNCFrl77mBXsjyoGkSNyrKFSkTXPH/EmYIJ4hTzwtdQsVk/skj34HU9sKg4Fb8
# DATA 2CS2L+KXf6G1LtTVFp6lkvyQG2Awep9Bq11l4fzmk5pUgRo+g+AU1QhKSUcdqDsgPUjraYEvv5X1PqGZY1ilp4VJvgo5pmrVXHMF
# DATA CKj4YE+bueWB8KVzzgtfBi2+M31oq4rfMB6tkpqMejK0ptDPNE7U11FZ8mMLiJoDV8q+om96snJnigma1wGbfZJYKsDZUxxRpTCu
# DATA RhySd75czjLeArgMdRT1axsdN65TUoqgcLB21ZhywtR1PeDPbWhjFDo/pPP8MytwRhJAeNpQ0k06PeYWWm+vfz9yDP5nvOEnrGrG
# DATA 3LbcJIiRdj2OZuCMoIJO2gILYLNBFtUO+EDZmeyfzDS0ociKBxPguSkL5q3jCtBItNOdEQbZLZn/3k03OsCEuRU78ncDjgzXsUdc
# DATA /3jUtpACdvfOp2S/brh3PEr23c3BiMNuhvCHAWAi9/fNO1sEEb0M/0tdP1eqQG5C6EI/h3N2op2l4leiOLI6LlIVF9yAEUbSVHsi
# DATA RgFKbHbzT7o/BZT9Qreg5W8i6CjF/iYeEnsYLzUXpGEheLoQo9QTOpgd1j6MMairmDeMiMXofYg/z0oH881kefbENVziV46DfJE/
# DATA huuHcV4MzDYVjq0UI6cM7xVsN3wcsMulKQ6g5RcF3vJocQTEMOxd7ItpqIaBu9KLIlVGcdC+IZzK/yj/3xeFHdWZWlwGN8y5zfrY
# DATA L9DDQJsJf/Xs15VEMNaiak8H3ukbgA4U32U66K7TVhH+nhG5BtqzsuB8laj2OfH6LBdw7bpedcqbx9aXlqwK32t6V9gnggB0yeN0
# DATA rD+37ELBVlFsPGPyma40XuAwzgQ0vcDxj1/+DPM9dacbv5UpvKqjiBgNxsAIsd8iHLKGqmIXfnDAMvzBJleLMyMBQ17IB+fFde9a
# DATA zAjRSBTGkVmRT4sZlnJMfxPiWUcOSxQcc2bk8i7ZvmtWeEwzRdKHTjJN1COYMRWU3Is2aCM2RWpHdZZeCBLV2AZ/SCd6zEQ23um9
# DATA CwxQ2e9w4dSA2C1D1rlivDR0f9TtrFZcOCGoOKa4IvOtfHnBuT+7dAkeVZJLl3QN52FK9YpzHB0ELfi6BH0d9sjP/xiuEGY58K8W
# DATA 7jeXVc0Nl6rKom14gCerpJ4o62eeP+CE44y+l9cYu+w4e1haWS4v6KQIxHfF8Pq8L2CLb97Z3vnu1vp2a3Nte/u9O1s3SfPPDXnR
# DATA E1bhu9vrWxREYd2W+uXNN91Xfi0euOChdc826nX1o3GmunH+N4Z6d/YbV1ZXluvFtX9n687tndb67Zutm3feWdvA8P30eDwe5lA3
# DATA bjWzIunm2u31W6aYfuNXuX33zdbm3TdvbdwwhR0OazLq5SVnVc3K49HavdZAKeut9zZuQs/W3ry1Dr1b/87a3Vu4NMB+TLJwIO+s
# DATA 72xt3DBz3e6cdMnJRL3AFYuu7PJqOajtvfU337pz523ZEK231tduUrXRfSGaejioGLkom1mz0O4R5Q0Xcs/D9nicjfoUgPcDnPhR
# DATA ViN46gxPfpmi5pq1S6+kLkOn8kbK5xXqBVoja+94ZFS6h59M9k15SezXaiQBgVGVHfbaR3mTqpyS2Jbqv9wkgFWoISRXl+mVTRzw
# DATA EyEGhACBtIAnmCI+9zPlmcc/lLQsr9wASEqMpOBf/VxJ+Pvl9N7oXh9xX1++kL8fAZZqhcd1dO+RNFGiFDU3rGSXsiHZEagd/2Ab
# DATA o7B0jk1n2D5FizYMDs0QNfwbrVp5dnW1tn91VaxsaloUHhRHGjke1JGscFI33bTvl134HHm3+74wDOKh1b6Rjcab2QmenB8+GG9O
# DATA 9oFuvy1Q9dAT6zX+hDf4y0fSZXfYd3Hd2QvWMTqUzItKsnM65D+DVbEn9jNU+YkDJIEXq9yLjyizAKsEDbLcI4SSQcjYj8jT+ONn
# DATA T0lZzXpbgnB6Gk94Kjvz8GXN2DTPeL+d3+ubDjXTM0F0hT39Muzh7fVb39neWV+71XprZ2dzm76EJX1tdXVlgapau/EO1Le28xY8
# DATA Tev326N6r7tf15JsvX1wklUfZPujwWCcLtz+7sbt77Vur8E3b61t0zdkkByRTj0n42drfwJiv1i/rywtX4fdDefLOk8kvqEdB2S3
# DATA TsmNcEUQNVzEanYA/4zSNF2APbSbVLeTSO9Gk36daqvlg4P3k73raDNk+BN8ABSx+corJbjfkzrKEfV+Nq5P+t2H+pC+xCagwyT9
# DATA bzkSiJdfeUU+fDn5IIGraZhU138EM0Ot7Nb28O0rr6RWQ9T5k6Rand1B0XUvwP/PHmYHSV3cuYgtIx/JWn6cUPmkeoSwoNnJAASL
# DATA w8Pr6QJMxZ49i7gyLUorXvKBaLRWblTynJ/RR81ZUqTgIJXDf73tgI9Hg9RA4iBCBiPiyLdBs/I8dLkOWlXTL78D9I+SehFkJbK+
# DATA IONJnGZ+Sg4g6PHxCOX0mI80nofq4pKmoAoSTeo/eR+rJxeGxcGrV65UEuqKm0r9JBu3EfoORqy+Y1cHNT44D3ChjUoDVP0CtcsY
# DATA epgkY/UxukUgbvFLIGiSAI6FeBrsItpzYnF5ed5Bi0IBrWuPvPHDgxkzcHAMTZZo8MrI+aDdHfMWIFaspKJguyfZYDJuLi9Kx/A6
# DATA tGM4nYzahK4BfMY7hHfEujG4FjrtHoiollKaKtEumHjBippaVcC6agsi2msj6x2iT3GPylFDMWpY0GCsqGv3xNJR4KVQALA6fpOe
# DATA aMweuLW6hyiAZFPyFBKiCJTM6+hLcHAMFdSGcLtp3b6pJThJ2NXF5NtOGc9D6dvNZGllafHV5bmPku2qFN5jvLO2qwY9TMf5UlYV
# DATA 1M1YvTG+L6LCz9qHwhCq3ONV/N+b63D5JDfWt3Y2vrNxY21nnZ7WLr1B/4KkELxLK6pJ4jy3nfXDZoIB/yYcTjAY0dRZRkJlxno4
# DATA VNoPvAfhIqiJU1Oe92qb6++0cNit8QCEhi36u4SdAMGiXK51ukdZrqaAek1sMX4J9zn6NAi4T0tewq1GzgNI5K3pLDs11AR1jFjl
# DATA 5AOu7931rY3vfL/1vSuLrwGphymDTX7jLZCHnC9BSumeTE6sDOT47c6tbYkiwj/vL7WWJUCm3YE9h5sYiUENbq3BGF1+S3i/CH1g
# DATA 6nKMFmQmEEgGg+Lf1pW5IVbCa6M2AT/ebXgoq+OYgw7CYwgnoKYRxtdHX6RBv1RKl5ZfrS3C/1tKNWdvyBnMQGkZ8TselmpLFd2t
# DATA qt9lzCjezoG3fFDgZ4OdUNP6YNQetrhHJfiCbRjAPymi0dQCJ9YJzNxkVKT8MHeMs9f4E6SDwywb0Tbb7/bbI9gFg9GJMOh6v+G1
# DATA ozZucTNuZhAGpv0QnYodiEB0ysAQup+onE422i9slyqTC8r58VFaLmxNDSHP8FbolQ7T767vABHEk1hfqi2hwPQWTFMjOVOzdY7P
# DATA builbSQHPfSzQskK/g8TX5K4Ui5Pm8nlxUUkhl1SnHMXgAjfLwETq4wc5d2lPdyjq4uL02eLLxMGL3IkQy2pisxxZ1sEDlv42EAf
# DATA TF/6MJJZnjvumO5NRIcBt2jey7JhqbZsgojcgrygLnmz88jLan5IEP9/SCzw4a84JzEKOBjgt3Njk/yikG+v/RDYWAJIAsJU4SbL
# DATA ZUn68kdJCIBE9ucq7UtIcdEs8jvO+oXsCrG7VbYFKU5EiRBoiywZXVDeRecvaFPcrC7h+RI2oDU+GNLuJ38z4TdavcFgiJ5kHDpY
# DATA SZCxaaFlCK9fJ55wll5v3Mtb7U5nlOU5+7KkKGk0ZkstQFcTsmW1UFc5OBj0TCSeHlA8YY2rgNCFHfk7MljmpuXbWWyR3iqHFDKK
# DATA q5WcxT45V37bgTOMZQBTMXE/IVbiS/92/dqxdjlTqhTO0I9FItqLDSUC4xTC5jtMdxtwLThPHfYwmAcUNZwp1qG1zraxDqHbJWEW
# DATA D81F0iiYGuqL3ic9gv1D8VkOzGHK+Yfo8Zk0cH4dRVK8/OQBOcXaHVDhqcwZXKBm/Q1fP3M2xMpvrRFU+9+k3KkhCQApObXKH03a
# DATA pOw+BAFW2eNfwTd49RgCXk7OzpTgurq8dD05104TUBxPJX/zD5eSH5zZHTmH9t4oNdhptvzGK7GKUI3AXDofbJofLaTZR97xGwi3
# DATA hmFE4NxcW5ySQIWkK4mHfarVd48SyozyBBMYOlmEJGr258Jh87FQ96x1JNqT8fFg1B2fWvNPLK3u1erqCpt9DlMzu/pQpJbEoudi
# DATA hGvDOwEmb8HaMOqkXVv0d4xdio5dQRHhb0gxnZMqw1ZRrK6uXl+ABVqY0XqsOad+mgcz3sK2z8yePKcqB2z9Sf4h+UH9Xu1B1utV
# DATA CRuKNV8gbPV6Wf8oq7s43a+onrIFHQjzmas/kR44x/N0mJFuuQ6npdu3CnTz9j6GQLDgBj21Xo6RcSPHxlcmo27SXF1c5ZdyPvQA
# DATA 6ta+X1m8lihryZneMuevjLIfTTLUN4y6dC5w5s3ZYMhDT8V32WyUy4m7T85CwkNzCrROX2V5QnJCbVn+XZGVgSKjjLxxj4HcAu/6
# DATA fqaHPWPLwJn2tsyZ34GCPeEvPvbCFsEjdzXU7Erdpv/Wly00KxR8PRx178Nr99sZ04NrtzxzPnDb1Sf5qA7TN8qYpagfj096/B7W
# DATA fUDBPOaTDFnKFuHfwz5K6vCfmvVBp9M6BikHJvV71RssOVdRD169w+Yw4EDyfvfwMGn3HrRP8+CrLcRxHGWj6uag1z04RQVk92As
# DATA AUbVB8dZv3owGuS5PHGq0fv4B/+Q1B/iBKATf90+Zwe9LmKIgEDW2h90Tll7sWiOytFoeNBidQKLcHAOFnPvPQoV094jd01/wdGZ
# DATA xsBRF4mBix9HGMW9e7XSGy9ZJIWupk7WP8Xwy+vxE+ydd/xPnU+9HFg8rwsLbPTc2Hz3auv2+s57d7bexjtNd7HVHd6/2srQtpqn
# DATA duEbd25/Z+O7aFimttMO7E5yOk33R90Oo/JlfSJHUMUqvBDG2HqK2deJkbaraA2GlP3qzHb962djdImpcd21IzgqsOKky1QVpf32
# DATA OD2XqjTwz5nrT4dlqzIa+GQJP3AzXtF4RR5Qfqe2cR9TVmH/OxXlr2uHXczhWSpDsRw9bcBl9Zb9IgugW1WhAEeOGYeNzftXG5xc
# DATA jcMclC3pKWdJptTVksRF8g9ob2t2PPNcQKEHkW2CDqjSEStmFpXbHAGhXu6G3+55gFWDofIWVd+z+tXeEZHks6VYadx4sgU5b5P8
# DATA IEc0p7y9PTXCkQG1tP835dur5lvcy5GiD5G7bPd4BO47yv9M72JNeuOb7S5qb28e/FIaq1jmO/CwnXnMKnzMuG7860+oXU8hEOIc
# DATA 2AmMRWbvy4laOvozOjMqWohSZjuzpHJUSYHLSdpCnUK4CTlb1exi0VAHOWNPKRkIz3hVzs/T2eKrrc8qiGh/okN0izD7YukxdHrD
# DATA ovQYeGq+CR/k2UhuTquyFWhn+f7L5JJGJLbIaZYn367Dk4Y8SYjn2VIaIZJRQdiJ+Mk/Ia0UWuKf/1gAqAiiapYLLYiSbfQo9bF+
# DATA NV0vF2TPVh9GXQStWtkfkmRIyw9SFXDIo/7KEjpNTVDVeXErqdxIKbd17ocMRXvu3UYXuZHEyBgm0TVBfO7URbdIfpofjEOgZXkc
# DATA XCER100uWeinaRqgTOYUpR4mMlc5LaR04EaLnixeQC/sj3tEvu9RoNu9Wu3yvZqS54T0kp8U6ZTGI4WBj1RyMY1pkEPXLOmO8s0q
# DATA TztefIJkJSQDkh596F1OeeL8xMPaF10hAtkZj4KjpPurmAFrW4fuZNZs4hHAcMeAcscV68GRDZmQs3OCHFL9yC3YQ1p2eRNzXO4q
# DATA nYpzCarnsIiL4Vfqmi36+uhBa3oF4ZlU5REPa0zbXlf+7WQxkjnY74P5MOgdVBCf2Quc9d+b/hTG4KnrNMYb8fTsmolFX100sC1V
# DATA dM1TPrNn1PrSH2pYg9qQ7Iiu12nKtjSENDpn6l5whAD1iZEBgvZjPDVBeKhhNZJFdBWxBgpPzhccp+gIUy+O1KqdGdd66CWpTywG
# DATA E0SYqYXIvo03Ft1RzElhsmfYVo/IAEDWI1KOAhf1EduaCDKQEFzUTR4jWWHum11zT+N0qo4tFN05sdULB13xpMFAii5b4avTBS3t
# DATA voRXiDNd8e9KBUyIcHtEdK3gt5B9rLE/r3Nb6FFPW2NZW6fjpgNqn7Fg3PDSc3MkiscyOQ73ociOiV163aPjsRINKnJdtVC91ZRg
# DATA eHLeg+fkwIff1bEHGJjBLnIE+KAKZ+MDcayr81sBVpKpwA4MJuPhZFxqj44mGDJgB4IHfgQSgMThePKjNpr0zdcIcDaEUWYtrles
# DATA jKjqVX+KS8HSFctV2TcAW9XvcPn1h0PMGD6DNzOnCq2yP3c5Zj5oKCLp7qLDiQuRJ2OilUI7+TfYnkqMI23m4w6Ms4aKwmGpvKAX
# DATA iPdAieTswzZGSCMXFSRutbZKUk90afgbivu8r4v5OWWM8QhbbouGZhoC+bMmbuXhGDU0EXs3uaMUfjIcaOqwj4pVFHwq1S7SiLTd
# DATA Y+BJuXbKUY1ShCOk9I8/Zhv+syfX1ciY63PyZxpR9kF71GH9kPRYtW7eqQMPC0oGcMtvXM7bbtodknPvD+m/pJeg4hQLeDx4YA9H
# DATA efbp+nbpL5oI/gspH7+kNCkT5f3Xye6Lk6X1kHKfQfUTBCLMxSFQ/3JwJLjSQvWcPXlFm0UGwVVZCgGv45a1US9tk9/t0jD2/E1c
# DATA nF221vibKuZDWrqCKa10fS8u2P0+obv5Y/LQ+Efk7Z5/FB2Y0hTMuZWLOlSwU8NOwLRP6Ya15tqfoswHZtSGmXmNt4a1p1nhxiJa
# DATA OIb2AdLpFnzLA1hOi2d0a61KeVQ/fP5TQv392Fdw9DPW9pG0WAtpiW6suWwEsM+Sm3SdWX2e79Am4mNfScSbj6YBjiFfj6kF74Xn
# DATA sYoOYm3kX9Ozs9o2WZ1q4u53fo5oYKXlaxVkUBfLQWiSHzFvNyKhyUF7cORHY663kqysoCBuEzErl5fa7z+4/0bpXudy+V7N/gdq
# DATA EwojAw7zS3BdmOHGzeBGz2tHsGmGyC2hb5fMVdEqVymfNOsO/eWVdVpHU1yWLF+7jL5MCkxqubayUlu6bJTzFu8Su5fE+98hpPYn
# DATA 1tXiDFeYHtYIDq+O8QTmrO0mLXnx9pXu64+CE3k9ub22I3vut7jPUSVA3lvMAcAvxZIR0zVle0Y6ewjMzgO4VqoqvxPT6P6hDCF+
# DATA bouHoz5MpL5A2/i5GgI8fOIqQp5o+PILHTpxEIsiTU1RVutv8Z7Tl6U5QMJT45+9PHJWb6N9+xwx6EmrhW6quQU6JVpoaiBq84ld
# DATA 1dHWu/0cfUVTzvkAV7QN5aDBV1zNfkG2kyLjkdia5zAc3WTD0Qxz0TpJf7gjXIvPbGOR/tK3M4VFN6YahC6SgUV+vEA1apmomoI9
# DATA 9v9lg9IUTqbQJOCYeNhf9QnF6T3Go0vFn+KNreE4XgBY+XriVG8RBm17UGkvGKge8QmVAOxnlMMpNrk/41nNaEoE0AKjhNCQIoI5
# DATA sOWT8QBnj+/YweFhWmBoJlKIHN+X5CkCV2hfzQJ8RaGNRA0/QT4Ewxs/tjHnPyMnt0ikogcjFAMXlhAXJ7N0Jbk0PfnW7l7ZivWh
# DATA MePlgANshJLXfC4B4trgY3RHo2EjGov4dy/QD+2VHKlOqQlu2FkOIi7jWo2gA1crydvZKTuRYywB+f447o1mEvtpLE42bBKduksZ
# DATA V+laYDJuMfxEYKyNbP1T2GSfkplBz+T1pBjpPH6iGNlVp8nkOW/nHKfyjfQxtQHv++OSNIdMe7IG56cxHQ6PDcyeXfL5z9BhlsN4
# DATA TkkZAl0MdlHcJ4VJyiGQt+NSDGhUm9I10poOMUl1tEszXVlcXGSz+8PTpkZeohg/9nKn0j7URQFOm/eYHPGhhSVqgc4CkP4WISAo
# DATA f3sOCNZP+STQQ3K+pQDMVDtjp/Y7rn51dUU97fb3B5N+R15c4zeX7E98b38dyxh3+e8eel0xZNbukh2/GA/NxP37WHaGhNAZ6uuG
# DATA ltmhmE77jvN+yc36ypA+ZB5yuvtSc0bnfk3eRBSjzrkfLB9k0rpjWgjPLXnOq8E35WPWidlDdRbjzznUqD/2NzWUQsAlt89e7Ku2
# DATA EljHL7JihV2KRCqa7EyfUfq0J6xV+bN013RNo9XsUhxKLFGTxED55zdycsOsOJjRiZvglE4rUbd7iU15/rNkbXOj4qzPU0THYFTT
# DATA R8n3Ru1TA9zwlSRykqAUgm2woEmnn8IoukJBFrg5Q2hEJjX5CyzRWu9H52Dai5/ooOdI/8OjdW1xam9NZ6HgPB0riHmYc6Pxhi/c
# DATA eHpknGrBQlyZHcP0F578WvLsn/1kS47vmMR14E7Vx7FmZfty78pImm8fEVjlXqFWMdMaCH2ttZvvbNx2cV/mo3cmf0uEwTfg2AHO
# DATA g4d3XYy3XQyc0xscHbFO4szyTUb9BEMoo0wzVNi3ZyBDPKyiGzgWWlkk+Bd8REXh0ZVUfKxRLzhQqc6Bho3QQyqd9HsoHebjwXCY
# DATA dUi7ws1j6lH+K0BgKnRRVvkVBJGyY0MJnwfVTHrdk644TPcH0t+zNB8cYs+WFlevXXn1KnTouD3qmAfn5+fzIUSDfKGcnXjowgU2
# DATA hRfM+vcZe54Qt82S1hOMlb2flvei+l0K52zuOvFuEljUIE4y/tn9QW9yghkDBH2zygHQ7FqPzvQGlJNR/fNGHVa5DqOoy4OCmjsZ
# DATA BuDlrUG/aYNGdvbFE73fIXA8SisvWWiP4YCOj0/TcwdPksFAZ390Hu0Gvz44zoC1PEvHsMMQfTm98c7N6vZb67dukRJ8Muol1cN8
# DATA m6I7GvU6+v33kCnHqVuqcx2Uc4NsAjAn5Ou+SAo/sSDTps4ZCnM86hLK81XmQEfj1jAbdQcdPgu5DYwZ0pQAlRIxloYY8MfYhakm
# DATA IJYNCrFIEAIqvrU0AFxj6bUasvwvuMnYs+P4hOI7mumVpeWTfa5NQfzBHO/8HQ7z7s4NXEezv1QPTdSGhf46pbl5FnB41OrmqHQ/
# DATA Tap3k1deOXNw9M6Tasd5ePPN82AxV2at5fLiedmJ0MsL5ppPjBycxmu15dpytd0bdvvZ3zAQQKOdLa62rywur2TXOgedg8Or7Sx7
# DATA dfXK6vJBe+VatpRdAXry2n67c+3atezV/eXD/ddeO1heWd6/2r66sr+8hKayec9t0cSKNcb6nmxKYvyBY4d/8S+OpEXTCkN48VOg
# DATA 5SfZCeyZ6pAiivhdBkdyrI1IGKTD/cLfXtfkH4rT8YvDaaEL49VXX+VXSN3wr8XCARVvEwMtXD3oEdBtNZ+jP0O8bP60XWIhkFsk
# DATA EErBlDokjoiiOiBR4kf/Ohr3UMz3PHft98zAFUMoFn9JMbYqit1/ETifRT5tKpYCHaOC1wgpfG2xgqGx54WIzoo3tAUHNo6z8+sX
# DATA wj5pvLeY2EAPNX/HkG4O//WUecU0iveb79oIx4Gz/l6cFoRrFO5e5lqaZ5cu8be7io+hvVcYNtCIxQxErsAplN7+XlF95AwPOYeQ
# DATA 8z527mIsR7DCyH0sRY9tnEF4sYt++uknaYaQ69I49UgPMzRivyzXvxkP9r2uQoqED3i5XEOEudKo+brylcoedselUW3w/huLjaVy
# DATA uXZANvFS2SsBr4rol0NlrsyiMkvLEcZi2WUs5IZA2oNHHHNHebl1FcGxCKSh1pq5O/cc0h6yEy7rIxsFZ4XfFpwKfttYri0t1V6T
# DATA qzHgIr575+b6m3e/iwM7mfTGXbSrI0zIInIVsvPSaxiAjr0F8tFgpaL6sz7pDKexFXEuODgjN7CrnCGGcPfIhZH6X9evEIyvIjNS
# DATA xUlt1PG/5pn4ZNb5X9saYTWuEnmdWRVRxi+vGj8LmA6QPONALZP1JLEzh6k/ca25Qcwbx39ZTsyYpoQhUtQSRladdfK7e5Y7CKXn
# DATA sE5xJGmwU4iO5NwykR2Y1Ezx1npxHlZ46abDR2tNjJHsZYyVKZsDmAe1LaKRyGklCb4B4TV3Phoc1fPJEFeHkPRjXQ4pN9qj6jgP
# DATA ivuKdUPIXsHXB4NRplM0xD7HdXRL7cVZG1KG4hrG9tFeoOzytad0FzBsj/W+HEpBat/uKXCXYGQExVe8JONejme16IK3wIyKKBe9
# DATA bSzVVpaAeBnSFdufC9PY7hjY6rSdxphE7Flt6BDDCpC/WqcufndUiCjSdNL3gnN30VpnH5ELVvjgwQNVYQxfAfu4F4mJ8JWskUC0
# DATA 6D6I7LpiiFcfRkzTUrvGFyXc53+OLFmmr7PzZAWJssJtGcmpjjykl0oLf/lV+6myKPNRJE8WT6LwcILQ2bDpiF8xKVN0QRuHJ5p1
# DATA hK3Lkv3k4SnPxcPTsLucf6uRKGNJOnjQzzpWT8mdQi1WeU5loDgW2Fzz3VEvD1MMTQXAv5BYaCcNPXNa3qSwY3F5cN/w2APmftrh
# DATA dSrYQYCUuwixy/twAn/W8D+rpXLZi8iKJjNXh2+qFFaOcB3OeG2A26ZryWBzlwKvbbL22zGIlbnIBhvEvFKOmWyGgacRGy4WewtK
# DATA bUkh2gKOM5x7f7IBdro1xjHFKvNYubB5F5YX24/ZYmK5Ouwkczqrh53uCFF4SiZORD4ndQtKMTkCcZY4HSKexb99b6flZLzAH1vr
# DATA Nzf4L0rzYCdqwL9V/oW0TE5JEsZ95ibDgHI3N7bWb+yoX0Eyi0osGwU+NFlx4JeTxMbNwaTAT1CJ1mlFtDDsnHRBTzJKWWAKWulB
# DATA Axcr7XpDjjiRDgAzQ7oXZKAlbUMfXVZ73b/PEI633VkI3azYXNw0H6GbTac0DRiZuHAVfdzu+QkIpLu6aWWchinhxog269FMQeUs
# DATA mANx7UOlQAtYDZSnW16+JDcJYq7yHTdi/nJo647SJkk3GJno5sxdYMUDSCfcvHqN0IX3RfInWg7QF8qhqEz9F/CS9X3ldPYwFQgb
# DATA BdyIBsMeAI2j3BUFOdRUanUfm2NqUrW5c2chIhvG+Pmpfipegp1zfYidBO0Bl3Fm05DzhWJUAZUuKxqi351FYfliUEm79AwakqjG
# DATA xSW5VVg3XZRzfzgxfbajt4rCDqmkSVz2UjOZelEXsg1B4kfrsgs7iP2IlC5fEKaAtcw6sbgJHvglxyL8UWIRviRX4g+jkc8UfEhj
# DATA R9Ek0YGHyr34hHI02DtuP4OVB3rbPhwjP9nu9QYPQic8BQAdIyE2TNag10Ex9IG3rbmRsqNcK1GL2qNhWgs2tC2vbvZA0gAHq+/g
# DATA VccqC1wi/i/tOgqTKSi0c0x1I4k0budOwk0O89FYmPvMBEdsxiafd84imftimxChMXqCgPBSU09y/Az+qZPnxMSSBEvO4JzU6QDY
# DATA c2ANsk5pt3TCK41OyxjOLT+3B5PRgf3gZobBFkTPradb76WSFpwi2yRD7TvUHFBQchlXG5fl6Jz2b0v3iP8wO1h+W5sX53I06GEO
# DATA 1HS/2++IrotYkkFek4WW/qy/c3vtxt3tndbWnTtEw8mNQesioLfGRYbUIVw5DiklK6EuWlWvxEvdcqHi/shFZ0YmXkL8lrAH1Dht
# DATA CAD1TEGTywdc/beSOxjbNj7O4P9GGd4Tyqll2Gv3QRQV1YC0eNI+TfYzRIDMOrVk/X4GArtKlikVUkkKkG/vd3uEUCLZ8zgPFp93
# DATA UmzBnUH2Q6S2BO41HghN62J40oLKOMruQbxGf2pOYpWlXurFnDLGDUs1RocxpHdTU5VTXAYMHVeChHYz9SEh0CWt1VQVYEpHim/C
# DATA vWeeruzZsUzzkwD+enlP7R+SMUCy2FlvscxyZ2tjfXvO+nI6psoPjKte8hRjo6wHx/Y+ZaCm4uYE1NS71njAB0rlVzdliFMPPuzm
# DATA rbm+dZl7J0Od9ArXFn1M1QNKqJnTpb/MIeRuwPU9YyqtksKNDkR1t109RADqs5VljL52a0MABKnLebxE7Ft8BXbVQu2FaxGeYvql
# DATA 9621i5jQB3QgRt7RyI3YaQTCTsbvQugV18J3m4/vO2L/RLn+TdissBZkULzRHq51OvLXzdGAEAA2R9373V6GbnJ7zhXqcSiG2yOv
# DATA +7Au7zABnbEvGsVvN5IzypPSHpZrk+EwG9Hmw6nD+I7uQ6h5bbOlko63h9SaJwJhxomA0OhcyXDXuABluAjYG75wpF/4j7ls6Jd1
# DATA 1UQSC6sRK75IKmrq6pMPgOU3Nqbz+SmB3QRNZXEb1Qu3AfXzMGfOHexQi5IXF4z6J4f8iamgobllZJDjp8zg4BYYDhpkXEChXmwI
# DATA acT6halJLStZtGBo52rg9W/9thBt4a7lNFtEXEIVghXmo0Bt5nbKlXh4/V5nUsNdbFXj11Nr9w+OI9kQMb7FyYaUzJN97fknkq2S
# DATA XY3Jt8YNSxDVRumCiojynDoHvAqxBQfQSGAHlaBPjcwcL+KBfAS7DyMtPrWiQZQ3dQBG+VQ9xBn4GuQ/m7RqztQbt83UCkrOQa/N
# DATA ioOIhoIsHfylMi3Zn1qiSqljWOtQxUW50u0SRCQQuMZ6iJtl3B4dcaZT/stWuVpFayMGwUnrbF+r07rN5z/BXTdVWS1I61Lhoe5F
# DATA MYdj6cREVQNF/WtSKmkmTm5xRxYJQIb0vPLH5RnaJ8VX4z39cFzim9xlH/VKu9GMwlkTeCetCj0QsBtqm/ETpB8uKJ3m3KR92fki
# DATA djkyrV2AQHQYlYG3laCm0HeNOG9Yss+W2YzqqHI59/QKFrC88uydOsmam/CdP3GeKSlyWnrgovq2I1NRis3FS96HLMmSHyLPgKWw
# DATA iG11p06C9BAnWBb7lFreaQPkXg4ajoMcFyqZCiJUfy9MX4QqaWrGt6nspYVAxFF7tFEAkxtsVnNOItu2XIyXZylXI6cRdyYzzqqu
# DATA vfgZnzpv6Oz5/EO4th6rRGbIGnP82FeEwe5PFF8JQvbpSqPkRsJLw//x9HldK5s0Ds3ENnmX0riUgXXYRs3acSapbHEXkQpZXxtk
# DATA o5e/d9ONDnl6TrXUU2ZWfo5/lsniP2RfwF3x0DOktaLZ8jiBDRXLBwPMRkjC+26EzE258HAzKVrctOmcu/jRy6egNDqeqxvI8R5S
# DATA vZxBtzV5E+w5nAxrpAUXso0W6tzLyvJ8xmSlkShdk6LJvC5CEdFvk/dQQ0ZskXbcCrtq5fZMxboitX6mDqvqcwe1EesCphTOdo5o
# DATA up1sG/fhTnu00T8c4A2HrnE1+W3hK7bITp2BGCoZbEtoMK4kmM8T5F8bbnEwbqNyDTpCmXKlBPSuZZJZqFpa+6djmrFFXDqssoYx
# DATA Ii5cuTxMXk+WFpdXL11apn1BzcCjq8kl9TxGAnCMouOSnpgkv2gbzDo5qcfy9mGWUAiXnZuJv6gV9hzTY2JHDM4hJoLBnCMPCyeI
# DATA BhTOpyroM2zk5QeUwVSsS3qNHvUnvUH/6JtpWFVe1Hg+bI/yrLBtSbROhRLOhgK3C9unQX4n5THpOM1ynXSPRoonYzGKvHoOxpYk
# DATA 1ZKW0Kcva59U9FHA1WnRcjaX9QZZQYMGpmPhF0uL8D/p48svv/wmTkzCiW9Y99obHHUPYJfRZmHpN3kw6hLEUrc/HtDGIcAGhJC4
# DATA j52GbmQ1qGzB4TZJ8LKvWnVIDohWNpPFBZ1XVJ3BAZzyEv412P9hUw2PPQVHH6Q00i6c0aZ/iAkaRKbFU19mKuFq8JppHPblcjNZ
# DATA ctFS25z6mTWCVEWNZHDWeflKCK7ldXui8biGX4OU2t4HOXYyzlhUTWu1lLLBtoPsl2YH3e3TQe2Hp5oARBHGCRvmbqRRlGPpRTdn
# DATA IVkxJvoxo7YlesLgkWzu8pRe6U3cjxEcrCfsjdTPOZsZDdx+9Lq1i5Mq75miHlhkLqBq+iAlFFjrdsOR+tRti3kGcT5Ll1h5GptG
# DATA W3DztLdRQWkqSc7yg/YQKQBstU5UGnOnTBYvamq2pnAaPPrdvmbiDac2bJ8iaJpHiaSXESgwexLcBPOLi4iQgjxqLhgokXTzM7V6
# DATA TCfgTFqDKlq+Gjf3p/QDr9vjybjbw4wH77cmefsoU6tZO0T70bedHXo5ubpadP1a6FRwOg4PuweY6wtT471PRBbYrBOGvfYOtE33
# DATA o/KnupXlOqDzyr0KR8PfSOaAC2xIldkcvjyB82/AcNX/vpWsPzzoTXIqjImo8QANR9l9nOmkM2FvFXX2c/aqQk5UXSDslrUQSW6N
# DATA Xa44K0t3QfpwPyXizoB+jamb8eAYNkCJ1t86E+Tt99fJ4mBpaYlNKYuDq4uRRAZsuGPWvmjrmeTfunT8vO33MCmuZS1qg4zYRQuN
# DATA fFZJrl65snK1IJez0BuqpThFc+FKPoAZG48mfVyNTkGOap7RGi5NVqKG4uXMtFSbZGQqKCv1HcL+OC5FXue1w/y0f1BS5WAS+wMF
# DATA +qlBouAG044gw9MY12Ppj9W2cWgv/M2e5BZyK1prjNcYup2gECoHBcUnSvlaFY/zKFb6Ju1HrBxN54j33bTfbmyu0/NsNPKfC/fT
# DATA PSGsCDRJt9GsRPDoo9IShnSq4u93ez2reE2Dp2rvVn5OkqFMMuGBQRFtIHR8EQMg+Cn8pAtnXnH0JJZb4Tr9g0cfdhluwcnIV0dJ
# DATA l+RlDIiehmptEw9KnRKfW6873fZRfwBH/SBnYFJVGJriw7V0deXaarnWyShFejoZH1avYeQTdiUH9pGT+6bRFrESv0UdcqDKPWh3
# DATA xyUFgb9s0Q+hlRivdWMw6TFndQiCL7PKSCyIx7PHYPSN3hsnyxBNY+BXhHwbNzkn3F16o90noQMund4pHSzr7rmunR2sIwJEnaLc
# DATA OwqkjvoSSkt6o6PWqZcBtdnkB3JSlNczhg1YoxTdGzbaszcrbe4D1LXZe8NC9x8OcNfE77aCnWW/CtZQ/I/77WF+PLAPBWlJof+T
# DATA ftNNmMD5NLhQs4BG2cBrY0+V4RsnxMNkLRH8FrUtTtrvg7zIFyYCx1AOeGbd9mHeMLqVtsOPJsAuQV0HWXeI7jNS38HgOCNloRpb
# DATA LdmCuSPQp/ezbMiscmTle+1T+C+Q4cGEUqnwSBgwlxTMmDTCJq4GTFcNVOnu9vYq7FIsTNi8+SXU4TKdcrB9dWeEWGj0XvErstRv
# DATA Gx2Bo/V7lthuxKIrx6m2TXJbk36feKDAePbvGtJco5t/harUQvXz146dULCULHUspYsR3esnRQhFPAjbc9wziooO1ipMytA9bSvE
# DATA nyi3SIpmFvjoobDRxq3rJVuXK9r7F3Miweo927eFKfgFYQwokK2oldWb40fTFPypmYmITKClAMsZzU6ZVnRSXT4Dphg/2FW6SNjl
# DATA NOX80FWLuyz5VG8lo/jFyReFbIFbDde3F/UmKJzVP1J+h5/PMX1GjxNMouUcjtPUkWyzFtF0zlnAo7lKaqyhMGPLtwTJPc2NyNzv
# DATA DEFMJ4kKBYpJNz8mOpi093Okdr3sqE0pmzHIxq3MbGe60Ji1qiN8Cl6m8CdJacKy5LXkdoZ5ufMH5MtD1BKEfXTx8OWtKbe+tsvT
# DATA QJnTsIxqsdeFXqz/GuascYzyT6OLa9l0rrMzFAJ2fkX2MoGrpaS7BCn94Qyk+7gGT50iUkahL5XSR16SPTQ66g32S+mltOztWNTl
# DATA IYeFeQB6uGalQJhVaQUckoXzVlJvtNuHm4GgPG0ip+YLITTtPybP/5G8I/6AzhCPw3l9Gjs0U1SKWquBg4a15rzf1ghFBccSapGG
# DATA kdS3tinAUvQWDvg3U8x8vCMeP//Z858qM2HM8YX2GG0KcpZ2CbI3ATQgTxYPFkvNwlTpHD2LtE9BjMZOod5kunXINBn8Z/kzlSvE
# DATA WVqOyqNMAbiOMg0JIMm4anSjOPZBFXWMvEr0G+fMME+HshQeHEFPt4LXULnSHUxy7Jf1GCgZqlVOgxNFrCFyDCVTs+2TwO/jOmJ+
# DATA N6frHRduSQYr/iVdhkdsmHSVdt2jLB97ZRnkK1K6IE+QYi2urp6TQIFVTj/o3k1IcPqK7hEsJgNgcuJdIK9fstcoWr4/FcKqsXJ/
# DATA ifCXwXZHJ0FrMiiQkuLtCRmvDu/qD0dtAv2KPK6qRFHnLBOqVeP54QzFtHH3J/1OD/EY53aNtHv10uytX0eVCE9p4Yz+szctT9Sk
# DATA fM15R5idfaoyTT/mRGvWLYUuHORLgBPq8nnPHlEKAqzmJ/RMLYOFP4qAn1TRY3RKM8nkJe3BYzfxidPB+AZTJ1S2kkWH4dTgXy3e
# DATA ol45Zo+nTtW/zpVizpmbX+lsLTBoSt8AL4T+ymVkb0KdgW2Q13QoWd/O9YliJenjgE8jjqSLiW0txTS6KifDwQOU+wZ5jnFjyFod
# DATA tEdsluhnD6zKWEiwnC6Tzcl+D1gwYnkeHA+gBSVuKtNhu3+aiO4Fow5qlkaHa+ky5LKF+I6sLyZSoI1rMxbE1RtmIrhXLBcI+zOJ
# DATA 0rEapDx8TXGvpqi+Bmk26U/xnUfdBaZ5ythk0PAtEBTKRFoumH7SDWJ7Ffx1p7V1887tW99PPuBfinPXD27f+c6dW7fuvOduyXGM
# DATA +Gq1qWnSy1zsK1GsL1mnZX/J+g7S+bZA0gfpuSSXjiDyNwJJ8k8KDxKD+bA3OD3hSNKiKGjvm5P26H0S/NMtVXHy/3z4a2JEVGJ7
# DATA 49OPZ02xa3DA7vUFVElgj1RIspH4rLSjxU6zOv2oa1LWCbbt7KaqKXaEcVdDxYNTwm5zR/qJHfC1ci4jTggf+ESLd2vof8f3ME0u
# DATA x4YXotvltXaH8YD4gJhDZJmmOd20Wbc6FTKZS0rOOwGRiqX/CluNfSmoyZjwifyqaPFhZz37F3I9w9XmVBMfswtaGEKMhf8H7ADE
# DATA jf6Jkm6s20V9Z7fvZ38jbBPJHiZedA3MvbCbJvR1QJDsbijsl729WK1wHbjpyeG2+pr88z6xAg6nN8ZkTE9oec9J96ifW2HwNJ+X
# DATA 0RaS2KFfKM8Q587qqK9IbSUDrupz9OS6h89PFxGul5IS1TmktMiUjAyv/ZpYUazWcQboQzrB4peIIPfWzVZLVFIAuiWh1JeUlfJD
# DATA Vvgo9MpHYbuIcvkECHieVHvtACRJXN3/CAU/RS4BGpdPaCyVxPhLUooT7BwlOsHgUIK6lBCix7SdcBaeJCqb3LOntbDBlPeiwV/X
# DATA 36BM9VQq5Zx0j8yOZn9FPBMKT7AcjuX/pLQyXxFw+8+8+APygoUqwwoZSC2sDTv5hLelH8sAmzOsZ5QdgbiD8kN80HxasQrytT3o
# DATA RA8dPExYfayQCpIhxViRrVFoPR6tCaxo1YACxQ/+XiSWyyARViLQnRqxsTps5/mDwahTGz8kIEcLOqyiUL4qDMxVkVmsiDCHfyC+
# DATA lhv35RI39vkJRUR9OjRMlhMMHxBJqscKemCmS/gNMdqX3RBupOiqYRZfCxUpXhbGDDVx3f5RU0xoZccNlQizr1vhVEKkZwDpwM6C
# DATA jgf8Oxu31rdxhgNm1wzXulwi1hEyupOZ2h0yG2tlNtxrRTeK6wTsAHn3lGjSyV/2nhLEu/1O9nDGnfP8ZxWkOj9OjEu6JluUeCNG
# DATA yNN0z05gKnuYticjXSiwVcciBGJGx7jjmgOH7tSmFkzX5CkTKBoUv7ZEGGUtNC/04nuWQ2om4zgcUlzwJ57IRFOFBN3pCa+iqcJh
# DATA 64pQr+Cswzw/InjhRw7vZjYFMTMF9ZbdRS7M40rXqbrLqWZmxpysLqYNC1pI3eccgL/n82Gze1fME4UTitPxb+4uwitt7pkQEE9P
# DATA DXdEnt3e4Gxy+E6B1xFRkKNsVo9/w9cz7fl/igBNN4SROcrm2hPT94WFaO1NTNDAvJvD3yBBE5G9wo15HJ856XKCDbsW3J31AOIF
# DATA ruaaCLVyqsu7jZVl92aZeYbDmCxe/+hxlgXmHTHpK4CETjqrUmsDBOO4wHLPs9/jy8o7PVbnXEfdjLrwkFtDtMCd68S72jzcH1mD
# DATA 5d8Vn0iipg9JO0VDS+ijJyof4LOnIc+oWvl2WOPrdTZqCaZx9VJd2GjcpxTg4/KW0RyEz55WUBuldXf81dNnn7Nmn6WmJ1GtXNhZ
# DATA ZIRkPn43Bz/KeNyy+5UQP43x5GTbhOihp/0RN4JT+amU/IOOQ3Xy+4Rs7m8sgeOJSDCPoW+fUd4sHDinSxIRgiQRM0siECobPrD9
# DATA SrsZ1d4Bm6DAB57/WMlCYnsntaHmU6y8nMLDKFoR515oYxruhVU5hI8mp5YctkfkLHpEf9fWRkcTbGqT3mhNEJzYZqsFPHirVba+
# DATA RBG91ZZPSulgmI1UmNHB8QD1Ik3BZ0WMRuKFUVk4kGQY41G7n2NCZ4IIRR6nKuw2fWP/zQCi8IsCCVRy9faI2GpyGalKwHrVhiZj
# DATA 8HUCtsK/jxh+nYlbSmmG8uMqHyXJ0t49PLUeOCQLYUKDh5L8IXguneeuTYZHKrsvIhJ3x1UrNTwmZkKtuvVIgcdXrRTUaKyyvCao
# DATA QVGdeo+VK5btYzESVx5dE083NlSVDtiTVfBaOh9/qcbBb53JGCNCqV5LA4pj1l1lV2YVo3KGiO6yalXF614vKqACKgsLKBekqc0Y
# DATA mdHezh4vXtyGBSM5rRWN71fc2RPCXy18zwtf/F42FmcHm9oXTH6RT6lpJA5OGAQ5OsqbqFSfOjbYadM6xuGpZjUKS1pnuupEaxeU
# DATA N+dGrGXNdEZPaRfCZ1XCX4EP22RVa6a0qVuciXtqkwRDPfjT60BA2eoJo8qYbVeUeHXPGmLuZUGc2Ypk/tEVYJaH4kWg7wSLN/iU
# DATA 0s7O2axCy33RGcLLpKoAf1+gEqbZ7uYoHLU/UMr3Np08RS6NObeh8ymf+/l66fLWQZeXFmcSIbpezX5TKZFTUgpJuiZdI7+dvVIX
# DATA mmlMqVX8Fk1rRvAUn30pS/9g6dygveCvmuZIDGAoXzUF7hf0kQUea6KaNd6Il8fe+kwFKYt9jB4i1iFG7VF6+rKnnLI+0+Y0H72c
# DATA mtrALiNm9Oba7fVbrY3Nd6+2bq/vvHdn620F2eQHXseSzQsyihBHgx0T7ZblWVL2coBTwvAkw/RyucNKsxRVSgnahvTd5A9mYbja
# DATA w2F4eDLZK+34E/QeU0jj8UW02EmziOim3dJg4HnJX8zpVQrT0XDnQZk7/boqSbDmc/TYYnoa4dYKavRzgcThbvyu+ettGdXa+z1S
# DATA 1iGyxHyYYIQ8ZuCvgBSs3brlYoU5Bk2VR5FEY0YCsV8PDfQZueP78Ov6uOCUcX9NZmjpfzQjkoMu4HRC49qbUUTTk3AOyA6CgVES
# DATA SBzdtFF2GM1NEBrmm010tYjllpyTGriL6MydnMlT2BEUAyKl+HT1B+n0zWlLQGZ6+UELX2YcmVEzmBlT6/PFlAttdoHzKAICEz6x
# DATA BXwPfy8PykJsvS7OObVWEeWHih2YPsyY6GXdKZHwkAsSjalCnKUIkGJ2TIkq5g77IovoSq1Wet0cGhu35EVLruQ8dgmGVJN+yCfm
# DATA dpydRMzUpJZbkwt5wHu9VJ5nUDEtgbVHC/Hspw7R7MOLXTyeMsA+K/iiJS+cG3nKohbN8fRO+PoH27rEHLXTjYvQgYiiwKcxygel
# DATA 6ADbJIHZLsIVkerm23n0RJrTvrWC08j684pntzJ0xnxmon/cT2UrhgkoTUdIri5HCJhIwK3YBrKxtB2SEbjPTxtaJZk1As8hmJ2i
# DATA u/3hZOzg6JAHUsMYX1EMZWfchuP3SC/jPCVHyBniOoX6UkyIlc+vaJtNU1g5+TWo1Fw7aK4jO7U5Ob3zbVdf5Jh1TAvVa+G55Q44
# DATA MOpU1OoGLUbFOoLSrxn2fcQynDFRri7VWgt63uLnFyIpWnXcmLZ7VKnSLG7BSuUVJaMqKQZu7hljDfS103sopVtSelpPQxpCP+TL
# DATA Gd0y+nWfC6tgphDCZVJFYlvzojMoCSX9Puvrmn6qy1rt/CCl1lTaEJWSI9L79XimKxSAYODX4454yPtra6LVrI2tvTefsFx4LWor
# DATA x9QtwicXipWmnUzN93KyNv7BMPPh3KIiasZ+CRVXDV/K0LalMIFavEmni+WLdEBZVubsg8rC/efuxsy1ctqauWSaeM6hM5jZNDH9
# DATA 2GSxyzXHg+rkOppfsXKpTe2DZO4zazCLYZP8V/mpQSaAv2vsTdZH+aG0aOWSaBF9bbWsMyaxxeWgTp1vzUUnrXMizCmuDlZ4zzwg
# DATA zRiW/QW5dFIi8zBqT3ekJo4Q9KM0rKhcq85m05+ZrnKQrIsxdN16r4PhrlyJKCJVblP8WQopgJtZT1PfWDo7Y0cwOQNmSWTmI532
# DATA ruk1oJ5XEic3n1XMeV4O9ECz8vqB2Es5f6jcg2wf7eCloX9zwHQ6Dpr25VG06dm+HN6X6qKh96W5GAidcdS+HKcSbE6PaU2BU7CI
# DATA qIVXaOyF3QzdLjrZQIUhZ3Wj/YH9LrJ3ovvMfmgnbKxE0iQW75dw4Wdvmj/DXe5WsY7geJsYNs65QmdUMwe/cv3FuAXl42BFR0xL
# DATA jtR0c36oOgXpCQHM43JlJGnlNIMIFcLUe/Om4LNxDei7qVmcOF/5VDl4tqUjBnkXy3IHjcUS2hXn4WrKmOMYWzOWh760xcQgcVnA
# DATA cs/NjCvVubY/Vyk/0Ywc0NM6HJh9nv3GRDuQi/MfKVb2Y3Rpfjo9g0qQDkDfp7Mk+7QRbGhJeRa7bOM3SeyDaDp09RUSrgZlbCoZ
# DATA biksxQRep3huod99yX5Vjlk4Gkl3CGuD1rNad6ilQK0RRYLTBcJnYY4UTRLhGAdpRAOzkKp6rwCmXBKVYsKmMEtTUQCZz4wDlbzP
# DATA 1qH7qJXioLJpGPRcgxV8Vqz6IH+tC9hsvUTMynbc8BSkKZvYG9YNfR4umXi9FFMtoUBSbi2QOK1KZkuPCwvQbou2UqtFw2+1cJO2
# DATA WjIBTtQne/PZOVxDOC9EXSM0rsY0Jl2d8X97/lM4vJ9y5FSBa+jMOCJqDigT8vZNZP8ZqsQCSyPose3TfJydrD/sjktLziBKJv9s
# DATA JXk7O5W/MMmA/Kkz1RLO099u37l9k4Dc/Jy130o2SJVJSdu6/YPepKNwNCkTW95I+oTbQuNPRtkPGbaKIzkpqHvS6yXYQO0bnr5a
# DATA 8uzfTbz3858z6JOA8Oiws4qLA/Uzjpe36DJHoLnpCp//DPEKL7Qaf/X/q//B4drv4VULp6c2PP1G2kCklaurq/Qv/M//d/Hqyor+
# DATA m54vLS0urf5VsviXmIAJBmVB83/1v+b/Xn75ZTw/QBTZCUOFi1N4tsr2yLrpLgLRjrJe1s4ROo9RCZZqy7XXlmsLCzvHGPdhF6SE
# DATA v8n4GK4HgiiVoEIClu4eYZKb46w3pNjFY8oMfj/Dt4PJ0fECFdLydLJzY7PKyNyHWRuR74hrR1wF00c0LuDTY+AloXcZRiOhv0Gn
# DATA Bn3LRgTZ0IGbdB9vUERv7A+0E8mBfTcQDPjD7GDCaDKIxogsKCPjLiA6+6ybKCAb6c6s8RzDXWR3Ov0LERonpvPgh/l/wPl/9eqV
# DATA Jf/8Ly+u/Nf5/0v8L53kmfDV6fWFBTgI+Tg5SzZH3fykfaPXJS0O/0rOKQiOjnUp/ZshPawfUJm0fF2+/eGDsV0MuZAH2T5b4sq6
# DATA he0bdzYp3d4dSu1K6OB/n5V2OVVeTienoXJM+DEEeQOBRIEnlUAelWEviKOS93lD4huKCyCHD9XsYQ8PJ32Gexplkxxvx9Jo8KAs
# DATA iQEFrxWeJH/91/hPTfImOvgadkMUKZVCaaPuxM9AwIQJWhvTp31kpT74IHFevE6ptW8ip14uB9/nByAL5DWgq0cIWAGV8JyqJx98
# DATA 4LDic31zOVlSo5KiwhjmbrRjg7MyOZ2SmpBlPC3R10nz9WhV9LsMM32+sNBGRJZEzzhIh/e7KIKUeHdVKL2RSg6s1gCV2y/Vf7C7
# DATA WH2tXT3cO7t2XtV/r55XV/WPFXhx7bX2/p7zRP29tHz+Sr02zvJxCVvB+cccQNbEYe6dwaFKTfwSa4YxGVCKhfmxmrtvJyvLZcSk
# DATA hp2B6yaAwRt9ktfVPcUXDHzXgUPTbWOewusKoRX2De+l6TvJLq98kFGYQlfPhKet1h52d/DE5TXEUbzb7/5oAuJe8gDvwQYcbxrv
# DATA eXIujdfryVaWT6BtSr2ZtOnCrpIopnAcK8qlCpujPXqqcv9hNhMczgDxb0fZ/cGB3KOHyah7dDzOa3rZdIdhm72kz5d6WlYrTJPv
# DATA T6UosRKiJcnBcbt/lHWuK6M+cQM6i5gD0sHxHTxUTlvVg+XE2ptmBmFBC6aQ8Plx+pAWNawe8t7ENask6tQ2zKHF/9T6gwcljDRb
# DATA WkwuJStXr8B/r11dpXsOPaLpaDSS3VqtxgdIgjydtdlBFmrQ6yRHozYMh8UykPxh5MMBZuPBzNiI3DkBtgnWgbDqNcJnDdYWWQpV
# DATA 24BTerdx97QPNNAnoZk7i4w8WJf26fhUJaDvjoQNii2o+nsu4mHNI69EwewrXQXv3TOc8/MKrcSZzJ41eefnzjILsYYrqYYcZ+lM
# DATA lgzuvBEuW4MIL+Jk9TDQdW1zw9IKdtuwmO+gde6wNxiMiIDyVuisUQIxRJ2ntO1LtJj6Q+hOAYV/IzlDlNQ22kYamFYgO09gQ0HB
# DATA oCX1cdjQeTk5r1hu0EiEKnCm272jARzY4xMYyVvb6H9Ee2gKkf3OYLTBZClKbhFmut8hXaNNeYOH6kAd9Nrdk/y6DZgP3eKniDsN
# DATA q8A+LqYK09SZ7j4eBxnAHgwAjsIBghZCVfVLyVrS6R4eMh43WWsIdxlIzvuw4w1ZxfRhOZAxPItqC9eSS/Xk3LGQSt9g6/Jf5IjB
# DATA dznuBXwhV4C8J7rZtO8B6wak8/XnvJWsRp3zYuj/1JNjk35F+bGuhj0afWLseXEYn7JO/hZczlY9+o42tZ2HJ3HG/U67lTtA7GON
# DATA zQOU468zgaUBIq0A5Nujo/ucMb2J+SbU/PC8cO0I3gnnBtiQM3dTRmZywJwlmoommLCkxDzvGzWu6l3WjL5RY3b3jVo+7KFcV0sR
# DATA Mz154w1MQfd6M3kVz3houem0h2PMOo77saR5Y0J7aw+HdVK58xDzumKs5aPq8Cgt17g3m0fl0lnUbAGD6DPc5TZtzIaeJ7gIazfX
# DATA dtbeXNteb93dulUBCf9hI1muzKhnhyHk3+n2gDduAOlpLSLwd7fTy7xXK/wqqO8cqVJ+cJydtHnk0HqpqFvlWp4hNvVme9SGLcUA
# DATA G/QtLC1Mb0qR3QdI09yWkIJiSjrY7cANRIBvqGlbninJWttbVdEYF0bQ50BuioMaMDxdJDPdv2dGB1kkZEWYvCX2uNLwQJRL8mwa
# DATA IbbnyTitbN99c/vG1sbmzsad262dO2+v327dvbtx0y2+trkpji2VIEXHlOq21u9Cl6lSowCtIUdRYo4LzpGXW4R19fxWgumtT2lK
# DATA 1QGkYwbUtZbxVBaBcD/7HB8Roif6nGhUlJ9YOEhkUPuCcosbnJEAMyWuNf7Vs1+TTS6OFuojXNUo7k7N3cPu+AZ5iCRLcC1ZIxXk
# DATA SBmrEOJXyOGSjlOJpR0+4Xi1Dzgp3pnZApXYbqgoOfn8+sJfQP/TMqf/z6oKnq7/WbpyddXX/64sv/pf+p+/lP53k/gos/bKK5zy
# DATA EqGaFc4tSRSB+sSRsrIOSGCUvFKsQEgpr66qX6gIUn8P8gXKHIC+b73uvjIboS+JKjLK1F9o/tN/6wQy6sk4OxmifMcVTkZwJe1z
# DATA 2KuqFR2C8LJe0FVzFIvAfrALInl/k4c+a3APO/PA0Sr0WfP79pu37tx4u2zycSLqbIeTcXYQC0KSsHFGTsvuyPj9hFGL6P383kvt
# DATA ZWFUYqHadmtje2v9uyUbAd6BhFd5bzGhUyzDkTEmltKN2++u3dq4KbcK4qa4mGgeNDJD4amGkC2WFAxnizRVcIFn8LRUPo9i1C++
# DATA +mp5Vo9MT1rv4G315nprc2vj3bWddSeRAl1NMqEmgdUVP4GVdjBdcAIfeOXpv07+NHoiWyRa2ElMZLkM0FtyVaCl6OkPwoWYsQgq
# DATA Awtv11rgTiudVtuYva4Y8lnJ/to7prC7pqTqMYeVSnYQGYH6jYNYXly9RqHb9+5RMi67LAbRDkad0kEZ9WEr+Eh+Ape+tPwqR4/a
# DATA X5XnmQ6O7iZuikqLZ4jt10UBntIRlAgorjx0jFCTyVhePqAYSZQ+HqCdO0lms3R26ZI4JyiHK4oACv2tzoOTa6qTuX6B5Enx2QLK
# DATA s3ZLzdXttXfXNm6tvekcYxXgzkHTdqu3+c12NkYFTm63f9uLivdr02kliDzY8KG6ORw6PhMSUUqPBzkp5PdH3Q5BOaR99LUtOzkj
# DATA qA1WiPq9hafstI3JTvBUY9p2f6ZV/2I5l9Ldterftat/jzkQzJ+tWnUP6Bds1POUFXsXmnRBHiiYfLM9kxQdNht1yhOgEUs1RKxs
# DATA UXKyUj9sVzg9GbJAyO9v3tkiN3YG4dD+67ZnkdW+/hNz7lA/7HPMAdKEFyB9VK+oLrhPoQp1qxrSoI4hvKmR5GavN1RGsFIET6DJ
# DATA DBbFrUBzAM/wt9LNqd8KWVb9/tEk4zxa+ONw1D4i5kMXhitXt0qI6twavcTLH2jD4ouQHHdgLzXVWHQkvuy2aXW/tbOzuS01b63/
# DATA b3c3ttZvps6to3W2I7OtK6pqoPSbW3feXEcyBmwW6y1UwnEQJtYm4+PBSGTSRpK+CQI1kBmCEvTFv/fW3l1vrW1u8E0D4gUFDERL
# DATA 6ZkQ+Nr3EL5W72BWTEkvdtPvVUF6edAedbIO/kVuXimcp9oi/L+l9Hq85OZoANR6L9GzitKSp7XErU4MGrbHY2/v04qShL6Gf99g
# DATA qLseog1UdJ7QnDWoCFnBAhp9V6P/YrlrqFUFiVyphkS1Rsr1PNP6tcMMCceMORK4cSCfMlBMfiCO+imJvrApURfd7jW4G/yDtXBk
# DATA 2FIN1wbvK3uS7B+OkWofYAdYr4BqV2TymosIUTPpv583d/fwBZJh7naJh0NvySKjqt8fdE5hMvHzy016Laas693DEj59ffUS5UPC
# DATA /5TPnEm7HumXqhh6ds59qQ0xge2bE1TY1pA/L9FzEIbP9TSTO1mTvMg4S7oUh7cHwAdzReXaeMB6LeLmgJkz08W+nR98oDS19Pul
# DATA ZjMdkGWZLHVcqKaX1CutX1ifRafeGuKCPrNuFfDiXGWSSM4OenAG1eaj/YhjP18o0eYulZuv682sjN1NXjai7PX2sFtnY3hdG8PL
# DATA 12HgJem/eqpcN3EEopouRwagsYKuq2bFAB62WmQqt76F6vPm2mjUPq11c/pXECny8hvKsC7/1uRf+BY6/5L7EdZTjnXXbhI+w3K7
# DATA i3tvsEZ87h7X08sUqpvd3dq4oUJTVGWiXQeCUy6VtcoK1sXXV1m6JPZhtOB9NLb9I4Sy1NopLPUVuypysoLP+GlUM0WXQyWBMgSP
# DATA ifl5OCsY68JMA4Tib+MFU/IxT/cFU+arrZpL15HKkP8SiQxQYD8rSVyMkQNEgJFLB+gKh+JXlIOVsETFElQoZEgbtoRBj6Zdlptr
# DATA 311vbbyD/w35KRKtlehf28lQsG+PTm+qQKMSg8xgsmKVV5N2BA25yiL44aAHBNrJr6FC+PhVWaABlEoMow5Nh4UxYxUopT9II/dB
# DATA 02afWEcauX+plKNGjbHsJVkJJw3ZizDuQXocsoVFKi+WRVj897ls+dNi/bmg1G0yycZSb9HmMvlw9whiLTugdOIY8VmVNATkRt2/
# DATA X9Y7cxer3FPAk1gc/0uskocTFHjaM7TJICcVgjMSEGhgYUclPRAjrZTn67zkOqhWGca1Wh2C9EGiTiYwrzYcI/eiOCalaA7oOSwo
# DATA bbDUTIIcuehcKF9y7SpuO5VbOZq39Z++83jRkcVdv3bjxvr2dus7cGKRveUcoSSnM9lBPeH/2967N7d1XXmi/Tc/xbEczwEoAHzo
# DATA YQcO2qEoWGZHIjkkFccNIiiQAEnEIIDggJIYmlOxMz2drqSSmq77x62p6u7qe2/dvxXHjh07dr4C9Y1mr8d+73NwQNHudIZILALn
# DATA sZ9rr732evyWRi7CTD1pzIdrFCxri/Za8b7gx90O6NifwIlejglpH9+MkqP2mLw/IkpXJDjQqZGDGbif4ahOCdvgBDGnM7WGIcU4
# DATA A6IdSMXO8EL4Di3+uGr0LA6se/EAdvh8TmYegrJ0o4DlYNa5pCDj5qgZJpY3vsv9JhgziX8SLGg4OYLkDCnl2PnX+CxfivAlneLJ
# DATA HJgKlAS5MeQh/xWV1FeOlQXKgq1ggESCsDmLcarEYJydn8sdhDpUdZLoNqxwNDgwnM3PS1YcCmPjvKmBSLZSND9P03ceOCwbQ6fR
# DATA Dc2CCbLlLEaHKdF0SdAx9F38hj/npcgjmxLTjN4q3XOjuGa2mu+3KIHh9CUo9kuph3gEIe6P17cfb4J6QJ01fU0QZO0yweIUEGLJ
# DATA QkHESLqQsqekYeHlqyZZ+AFVlJoLtgaSnqmnoNVBTaFc/gierDdwwBe2tDzQIFPPpDYlo0Z5swFhXrJmvVnRdasBr9Qc/pNzuFc3
# DATA 1t9+uLa6Exhmc3Qxku1M7G0TUHT0Ba1QznaqvirfMca9PZm0gXsBLIlPGYi5H8vkl3a2bGMcZCE8BHbP5E2/nedZgWpGw8CBtgAl
# DATA 40FPvJsUGvO6ThjkYtFbzaoLGA7GT1sOIwh5RPyhaeXcQ4ZfwDsl6QPIkYHVOZt7KeKk9GlMmQZvEXMB6VTRXlXZu3ubLQf4XiOm
# DATA SAdIrOdYFCibBHkfotKMXyCe0EyRFalNUGdJvoBru+kVx/l7vzX/f476vPIwoGz77/Ly7ddvO/bf5dvX/v/fmv13+3SwL87eAzAW
# DATA QnAKedrYnsfDce+wh6mV22aOI3LB04kYUL5CgQ8zSz2bGNZdvsI5cqUx9mB/MOnLHwCrKd6QP1U08JXakOHAfxlr8Q/q74GC0o99
# DATA n1vZ3l57sP6ovr6DkQ8oiECionH848JbVXL3aES7k+bN4lve63hjvlaZ/04MfKzyCCx6+/12kkT3cTnSVqN3HZWiQowLMcTBcHwM
# DATA zkjMsVJtfbz5msdwYo1s5aO3o7+N7iwtk18lO2VBwujdZHf3tbde3X22uFjefbZ0sPvs9YNmzCzMs+KZTY+poy1WrfP26JgRmEcb
# DATA 9gi64hsjjLjoVKV8TlsCg+eQuQAhXqLbt28FzROzdxDepB6qQiqkhyrEvc6gHav9pFjpQ+JgNk1bp3MrIJ6/FqA4KypYE4eBRwT0
# DATA 4W/beVsPKgGgCawLrL530JobV2I5YNg/cQn+io51KK8duERCjkrMza2/ocHPyUsHKup+v+BkJhcrZvGZ9Ia9+QF8E+smBuiv8aTI
# DATA R4mxaoHhiOmVjugtfg0NtvuJmvgrWv3uLp3LO8W3ctV3Carn7LLSVtWolpeakowp1aAcSLRcIfXLe3Je+tJVBabl9iJNSyWWhyv4
# DATA TUdAnbXO6v8Cd3yl/Peis5XWfys3b4pLC+614jwNOyQUnL2nLMAhlZBRxHC4kS41IwoaseQ2MwEvVm5ys0CCXT5batwZYARwJU+b
# DATA xelo5W04su+8EweW31W4AfEaBfid9eHkbcD/cZYqeNfwSFRDDqwWeA325Rv1LyrM7mC0uHw7mqc/xt0BQI7BbCz5KbX1U7P7Di0v
# DATA Bw9m+eYXc3+2J23XZ8jows1oqWguNni8aHfzcrTF8wnlicXwfUcigsXRB/0heabYy0H6qlRUwDMw1vfjKd5q725Jolzdqq/sTKPY
# DATA kjxzpNFX+2YKfQXc0lKJTZHSy82ip8ZGWRJiaPbf5zpLfA361qr/SHTX+L1+z1OJ3oN3e4PDtQ1niaa07/Hm/ZWdeuve4+33LE2n
# DATA fOW01+13mO/xbJtzK72SEKoDXJKSAhJjpmOSIk3CctEp+DAjEwHqk64EUw3oh1KyE6YP+/rGTuvRyvrKA6U6UvrCjPTzJrtW132e
# DATA rW9ZjFvXYD0ThjCchWJA/sLs9SH4U5oNRJQynrGB0+ZM9mgqmKBgxgiSUsdS9L0asg68WYRfS3fTxBOnLBbQYfMOCC60QaOj0lJp
# DATA afkN5ahke15htaEKjcq4v2lN59vY+DcuSS+kg69FZ3paZebJKgkC/g1DLED4x/M5DTeIZZ0r9Q41kXKEYmNN8RfZplk8PeNuAkoc
# DATA yWAsCmDSWKi4KXgmFdOS8njQCwHvZI/h6sajzY1tR20b4Cz+6Y71uBQ5I9XzxaC6b8bqtTgE09mAwQJ9HW5j9hDpm/R7zjUlKOIM
# DATA ZiwJWl6wR0jirs0Sdxx6LmRQdBKuso23JWnSyl4ib5CttNEMVWV5zXI5QWwwt6aG+mGXC4NCKCDofsfPhMsK0HMB320QAH3TUffi
# DATA PanuxmMEXvGtPDSnsoqmXBHygiUI4bMgCd1avhw/kAKQBgRl7smDyVQkLYWiDXjap8Wm1Bq4cnuJAzjmCsvINXH8UTetlTQYGInG
# DATA XfSccZS6RWsD40LSa5HQcvxgQ5znwKuET4k1wc2Wio2lpuV8LrHjGlU4/IGn4g3x3I34hkFHPz0ZomhADy6aGYs68jJ2pIBPlqTI
# DATA Str1Xl+9Cs8LgbaqmsCu0hCtuMjqldhkK3DvexEeKwtYkjxGwg8zhX38alzMzVjsw6E5ctTMpaqotxlQWMjHQBmFgyr2QdSlvSqV
# DATA TxjRiPdqS0UcfGOsTSctJiuZhKYwjQy1pwu2QJMjrRl/62ra8+vTqDSElpiGU00SKrW09meVHlXeCvbbRwcWma3Zqp23Ml1eheyR
# DATA HjJ0NsOmM6WQx0yn+pABNoOfG34ltmk2hFEK2ldUQEOdYYxROQ70TEO80dSeSmZyKGt/l2+5StS5Gbd1JkVZGWkTUa/BkvNhF/WB
# DATA rOOucFaQ4lyYLjjpuUUeRm1UnARHULlHpIIRECf2YtDVYt45p04kjwoVQfxAclQJ40h8YS8+7iUJ+vtYi+ksxs4KEY47LQ4qFLoo
# DATA LnHLjrrPZAUyfS493+ucy3Wo7Q4ctkKYHjUMAWAkLTgJ8VkDD076tKDPqP6h2TqrpKxuDitQRzKdf4eQzWozMAqTf1In/LVvDCDV
# DATA 4OlcTGEOCzHM1Ul3whfxmCSnAJ2kCKl2S87BeUjbQu82/KebUBw1qKHnsZlfYnxnZf1BPcTY9YqSlVObKTucc82nPkvcPR52AFeu
# DATA o+X/S7PTLFbqpLRkcXYuzTEmgzleUqo1EaH57SAhTZV0Z2LSriicxYtD/FieHVNE6vSmp++U6X2pjIajgqjeDRXypOagt59fHm4U
# DATA Ug5JfV5lRHQdkKgQ7z32KcADY+fkeJQol7fuIAFnonay3+uR4hui9ACkpLYsc9LncFvkCpCZw/jvxbHnoBDaSHENvGKfJEh6UYKe
# DATA ISqz/Q8qS5nGVOrjBpqFnexhUA6W5s09rXrncSAzMSQ1Zfjjt+eyKEnxkUt1iNsNf1QYDrjk8tSIP16jQrMGblxQhNqRX6ETs1+p
# DATA 5G3q7Gy955745dN5NhaVSU4qFOlCssD6QXGGDKWWKUPHwEyOzvG3C0XYza2GUDm25o6uvZxKl8ulLCCgIq4tDl8H2BHKfJKQRijF
# DATA sUbncztuD3oHIIVwpjftYdiwmhdM3iYTc+FFWJjPcOo5NRymEjX1IMF9y/Hj1QnhHEnMKKhoiky5Kjn3BHZsbUltc93ByTGCnRYk
# DATA 0eihazqZ6CboAm0oPnztuq6goDfdYriigMhqkE/IBIgzC3Rk9Du8QGeRRYxKU8YzpY4wZRXCNMGA3ly6p1GYyy5dD+b0N3mqZPZB
# DATA W28pjRjtpFvHrxAH6M2hpI4xuKEnQm7mMmedKkJlMjhXNU1WcEY+e6NHW+7JgFT9c7Nv7KGxzT052rhqMFV1DJi3zgt/HUjglv/f
# DATA ce+Q8f2u1AUw2//v1tKt1++4+C9Ly3eu/f++jc+rryycJOOFvd5gAYImRqeTo+HgFkSJbYwmZcEmOKcxhI62Bxou08MltaAjAYvT
# DATA 8Qpkd7r2+BD97eaUV+DolLzxQJMBK1d64snfFMj7MzgNvrQboAcfA5kKJJIMePlN9ws0vQjnLp3ALQhF0+nSkIodTcf4E6frt/cE
# DATA 2/OREFYZAFmr0h7ik1bMl2m1pYKU1bhCAUvyVCjTs1TAK1tMZEu8SkALErAM7uYuxnhVn4WnvCpDJfSrni3Z1EFzfL/RxRoE/Vtg
# DATA JEftMeKRLCs8ErxiQpKIC7An6rR98kgru2yfcNPtAQq9wcx8YyW94e64tt3peBRcdzG9cmlwyjnJdCIlqxPDabDdomQPvbIJswFI
# DATA /KLBlCZsup4xKtLus28o02qGWo2bVFOp4bizNf5bCsXcKeN8jdVxGEz1WKzMGqxC8wRTlDg5Mpym3e8JMSnRC80NOks4ohIDLy8N
# DATA lkKXVSytDKd4qeUstbCYWAh11dJ/lJIMyWgHfdaZL8jeMGIIdV4aOyEWynni/vo2gKwYj/h4OFlYLKXpPXuHnWI5+6aGkp2BP9Bb
# DATA TXX6l6plSuRHTuuWU7R1qrkKF+RU0JMzB/Tk/NsFPcnhSEjXCrrpJdtZmYmqpF2lwSR4+/Ytp8M17XeNQ/XGYjHdeqIyFaVwC5o/
# DATA ypI4GVKm7gL+a5AUKMyeiBEARm2v1hKHcWfj5pSC97EWajmHO9RsQrKXSCjgE4lSsU4ZNJFiqdbGIY64qEVnVn2icRidRuuag91k
# DATA mC0HH4ga397aWN9p1dfv62R8aMZ9gu0UrxXP3RYNuEqvTcpGBiJdy4gSRPvD5dngnBN0mHR5vC/BUQFtXkhmGJRfsNpJ1bwa3UeW
# DATA ITHREvb9au+Ph0kSYYYCFeytQtgmQwQ830ffSsz8yYX9BGD44ZZ8hWNtCYNAXKcgmL0uCL7ky9khfPT28V7v8GR4knBcLkfRJuzJ
# DATA DG9JDaU5GBAgjzfweeNajemRAt7Dh2OG5C8YsfgFo5yZ5yztg+1DamqQE4O7sXKcsdxUyWaiGxWYt5CVRQUe6wUvaVmNbsbCOgij
# DATA Etiu16oXzEPdnjD3CceEeupvvcrEdCnkK1UJsC4AzXqSjt0VZN1qYVp9ZM9SCaeeeJwyMVhljWzShPffgjQAlt+9WC0n/YlWAiZd
# DATA AlYUzdRGao1eR2Y0rsVMoAe4oDkEmzXMMGhJnd9HMG1V1PDpAA1+WGRlzA9VyaVmsUl5Ho/2x5XecKE/nIAf9YIOF/bgYCwnF2MQ
# DATA iJShrikzO+4KAaTH5yi7UQvUqPKS8vyp2n1BTZp6XYkIfiOtkGf/9vl06oPC8++f6Damf7h6Zj3FU+l+0j0GB7XQGdaJIC944AMS
# DATA j0CeG9UFFThPgeRQh28clndgIqEGHl4gYNfNEFSnnQ5uis4qA+KXalUozfJ4YG8MegqjmWt9wX86bay4KnuU0fyi8gInqBAINhZi
# DATA N+S5RGmkZuBuiJ/umhSXCo1546UmGcJqFDu+3x5BFrHW8GQyOpEXJ4Q7VVt6Y1ExTe4ndQsUoXqAjNSiHONP4q91poCqDVsb0LDM
# DATA wRTFIzxFMkYmfD1B+ZeBUJLJkH4iHIoEQ0GIl3OwuzB0iuFtSoln0PcLW03ZGTHeyQDi6bYTAu4v2AmPYsjvdrJ/FBknBkgI+eLn
# DATA Fx8DTlJ08fWLj158iFkkIenkxy9+ATkho4uPZUbJ2IGaBxf69weCVUQH/Tb2mBGcPsRMvix18MsS+gmBmT7Bav9w8TnAN1EtTiJK
# DATA vy7IFALuN0OAPRn0IGOxqNCAh4ouPhPv/xnTW/4TgJj7Zay2BwwxCiBGUsbhhnba3WM0j8V8AeGsTPypT0NlMo9os6uToerB97/A
# DATA 1Mc/x8SbHwHalRiZcL5PcSMw0EVnZhU1ol0WiJEyFBL9kyGDKECQJd1Sx+HeQBKRvASExnBcJviWHIDP05r6m8gknYvnsZsjVB4o
# DATA /CyzhYP44n9RBmgxHJ9cPJe1Fc7UkjsvMrl8hghf0LBfYqbo5wCMX6JWfRKdecv3vAoXof/nlchMQ82A9oKqfyUKhJcBGQwSnr74
# DATA yHbG1YtLMAvNpdBJBBhOgTB6UMViumZ5sSA+pIzjrBUKCgFDr6/Bw/L0c+3B/pF9YuTRhtktwPA+x6yxkFn799PR0VII3VKhNVx/
# DATA mZHVJBn3bHNH0oNh0BqOhR1AUmyao6AelTo0GdoINwpFy1Tnqdfs7v/fVtrbPyoO9FIDwdShIK1KkewOo1nRui+zCieo93R2RYeV
# DATA GIVooiEFutbDiu0OsnTjcCDQkxwOgrgcoytrIy4f8Jtwr9hsSqwQtl5QnFKLrIEMjYXKQr5EBt4WeSGqLNic6zS0P4vK+t3uqEbI
# DATA 3PBVo1iZi0QbHkJZFiCSTv+aSwWq1q3nhUSyFocpmYU/khY8Ha/kh2jBCvMWK0pP/KyaMf2kulS1JD6XxjODpzB1Ss1nLsW5tCAb
# DATA W1oigmEItHieSFIKH+XyYFhG1cAI0xWoawARhnwI87nS5QNwTcQ9iz1EYIZB7HKNFY4YN+f45lmu2U7oDZ51UtfsP4uV+jtenLRJ
# DATA 2qs1kNAkj8AyZ2LiIxfVZF6sUK4D2E1tNPxpEPOWVyxY7CodQfHwhb3aiq7KPACgxl+b1qMNzjTflEcq6y66+sV7J70+CD/a3U+/
# DATA PSMcmK3BcwHBpkO06YpJSy3rdAruW0p7KLk3rKhjnVRhlyHbmCg/cAo8n7Pct3AiDR5V9D23EN4SdNPSbIqZB6XltHIy2ccpP4Ar
# DATA hfi19147fq2z89o7rz16bfvvybct6PXVqL7BiqYZXLMQ8SGSHmHgkEVRqLjWaBzZpYJGjwQMI4g1OCalyILWr8pFCFHJZjBnNVKk
# DATA dj7ne4Rg40qqBcW5LEcyajeRvnQmy/emNFfY79Iv5ndSa2ONlLpqjJZdh5E8z1x8T9tJa0zwnKJArQKTuJ5GrgR1MG9hqILDZOkU
# DATA Vy636YBWLv/0pIfpc9V4S2bpBjWZ5WrGpxsQYOwWYqY+OZolGczZ1KjY/bUQRlNhSzkgg60TgycEIqZ9yo0kErr9yo29UzJSHhi4
# DATA sFLI9VYpm/tNfEvWGrSqjvOy2RgTctbHyjSb46BlpvhFphCM7Uali02zngTwYUMmEMdhVZbqKmKCDLwRLLFpxhJ0xHCP+u19wcQA
# DATA MCn+znccb79cfU9pmpn/ygRHDow56VIVNjLPq6GgqaarerSgQXYamvnqVLdWY6wcvqIKCWCYeEttiiTvqbJS5PSAEk+L4TpJaHOq
# DATA 3Cb5ixwabxygB71JixstObgxtTREvuReDM2sCR/ojBsaNsRTT4JiaskWyrEZRe+Qpwp6NdqeDEcjREk7lEi0CV2qRCuRZF6YSKuX
# DATA iDZzdlm0LImzeISgtdKdSozgMzQB379X8eaWGq00bij3drqSk4sfUoYKwBDPC8oodyiA2GSqqGdt0OvocQMHOH8TMJe78brvd9pC
# DATA XQ0E/RTuLhbDAduBXUl17ZL7klXFlW5F7pZHI3bmh18dddt9jN7O3qXewcfMK/DISRJ2Z86345EhkRsA6lriWzFdOXXtCWnlp5lv
# DATA 0GGbTD6AF5e+bXgbhhawsQzkqtOdevnw9C9KswrHINatIrg+KDm+AuUeab++5jPWZ6jay5VPcorKJA7bKvfE0n0/NE1y7mtibQ7k
# DATA qGNAXub8yZknFXtHnNtIWS74UCdt0pxB+vepx0mdm+DFL0HXGJma0YsvXvwiuvg9nDnxEuciCI4AKkAKy3nQ1gOqq49Qa/zlxdeg
# DATA rQTF8Z9AZfw1qss/4Q78dqaZSdFM5GDf4T241W+fQgYPUs5cvU6FOcf8vDxb6C36bQ5cCXXp3BZqfNHB1Hrhd8svJyVOQBbBULRq
# DATA 26VNNv+WqlF57aAd57jxH7hjkbc/KQrhaFlQkFvjBDMHSWflysr48ATY2SbeKUgjp+h7rdUS20arVTTeBBNjq82vFGKl5SeYf1CH
# DATA 1IBMkv0hJwJIhLgiLWaor5RyBGk9u/0OaTkpbIvEJzbLwi+y+pGNjTVfhHWD5jhpZ0cWG6sApzIcUeCnzAmDlmcUm9A+hwlYTsZ9
# DATA U+MX7F4ZFQfYyoxBKJcxbAai/05H3ZpKGIYGxZp8B//AW4k+VcKvimGcFJxUjV2azEzv4LCUTPcIiwPgQ+T0JXZzR7rDm4b12/ab
# DATA QIqWx6hwG3lODTmcpt7lQ/gqTZclS+F1HDMVIMnGgkXwvzVufw9dc7l413vE2zhdAx1tlF+hgUqw/Zn4bFBZTR3S3EY9mKqpBsmI
# DATA Wt/Q3WpmTS0nXzR5mrXbSLW/+TAVTQc6/M4nOfxuGQDwijpL4C9lClBKfk09LbFKwLwvJq2Fdo9WCymg1QKm0mrFAddTYjepXpIq
# DATA M8cPuqfT83KAGaHroL+Owc0ovvg33Mo/pd07p0HIskKCXfnNKGAyZZVziQyjnKMI02rDjv71i99CJVAYGVRhk/8jlA71VyJBic+5
# DATA NZAYCav+GN/9EC15KMMJmQBFulIkXvuQEi2BrvwfjZzh2LLPgXbRloV1AgItnDZrEJ5BTgMGKZ5SSqTC0l9HANdVxn/hQfXK4d+z
# DATA 47+WFu8s3XHzfy8vL79+Hf/1Hxv/taVh3jFRR3dMCByk3ffiv5I3xeYkmOVebwKpuKSTA0t7Sb4YMB81XmZPbLF/Qhgp/vIRYZh9
# DATA 8S8+PmwmMzK2MRzXqbH4tW5LJXYrGc57ptRUsrzgWV7uAWBFb3JKBtyqBflsx7gX4t3FuPKTITjQQ/Q0HGTelz7t5NFuqhVjw6FI
# DATA 2l2LRY1sZMXJN6rLt5sKV3p/OAYEVQ0DhEHo2qOV0roZcAgKX9WzNiWxFD/ppUwAUjMjDOMabNUfrG3vbL0X2/hOJrITlXvYH+4V
# DATA 4nmJ7Wp5JkuPkEDFs1RueAxYgpodPC7rg2STqNUJTHCetLkPoP7Vja37fkJmKCkTilbNme+ISe7ygakzoHHnVD/gknalkU726npg
# DATA QIOirBER4mPumjSzScowWdF00F2vp8GM4uQK/LT9pFsO2kMJrgMeBKB9XmLBBj4W7AnyBDXRzg3Lvz0gvC44ypzn6aMW2F+qo9lH
# DATA Ac4NMej9FCGkDKxXpGAIBIDCDEkfHzXzFtmES3YKC8WSXgnDWJo0vbOxAfCV7yFRb9tuUVSGjNvl46iNQYZbaLtTRh9z7WI9PIjI
# DATA h5T0/sdoG2DuLcNQxIGv+6y9LylWJq0jNuwAgmctBEX0Lce5DNmReT3E2zjM8NyoO32V2GChxtMB6tDVT4WwTmuOdZiSvIGV9rCW
# DATA jOKtFeVVa7oUlIwFFxfPPf6FLwejMwylf6+TGNYLy6iQYsGQ8Q9FO0BhICg5odQbd2U4cyCPfbt8AEHDZ0vLpbu3z+OwYyKUlJeF
# DATA r26s76ysrde3ALOzvr6zYW8kipBnMaLMQwPIhV8MD+np9AFfjMfwKWG76QlYSOF4GAzaGy5kPhjSj6tYkSlVzBJScu5HxaK8gczK
# DATA 4lpGvEWKlUPvjjMEywTCYsBLnwbUUKHIOAKDULU+ypiKXDE+QXggo8gK5LYTxODHJTVUcU0zhtMxHAQUIlIPUswB9GyOO7fI34/I
# DATA tUwFjMchNLlgH9mJMcXjeS4EZ4MeJuwFAH9YzE/Og8CCetEGVP5hy4+ZMsWJTQ7gWPs5VLLReDg1nthsVBaaYC8lGmmDDA7zWA93
# DATA NSVaMehkTSOV0g8vlWiqAdPb2hSkA+bZASCTJKvrqeI1yrgOcJlT9zCpyFyo8cBUAvsQhJiXhSXv9qRQzMJKzJsypRDKmWLGmtLI
# DATA kO89XPaeX1pcXCwWs+ETswdo412xhYRzJYe8f3PkJi7mBHknZtew5cCm5WrIYbpCIECHsHNXyqAi5qYmS86lng3JMHNzD+sPVlZJ
# DATA tqQ059vf8P6XdwuUGAps78BAXRRTLSAF7kpKdjmd2TXHbuWPhAQIPhmN8LA8pRFpLaWlkNpCG7B2aktnDTctKiyKw66hrGmNu0Ls
# DATA g7OCdI2oSndE6TSR7YFX9KV7jReg/MOmQBSkB/47vmPKxovRXmBOxj0zqy7t2mHAIWRkqssR4awUWC3TmEeY0VKi4PBmDS9jhmEY
# DATA njppadFyIPC4qEw5BWkNpqODnFSqYjvUqegnygk8oLa0PKood7t62QPKN3w4uczB5KoPJW4o/IH217GEeWOhkM+a6dOz1jEwrNKA
# DATA nwJDJIrKgTFgk7P+9YrTijA8j5YFfAedac1Ta4Bq7nVMPC59t5gvUj3I4/P5nl0iIt3koI5iEjcLe32myPgwxs6izNOUaScO77Qx
# DATA w0kj/ynD8vNu+PloZjx9+CcPGFPjp8PPKK8AnSbCgNuXOUoY3uFKyzguTD1cOOfOHEeLlzxWXOpIkfc4kfMocXXHiMzDwRWcMWY/
# DATA X6T4/WnymMt5Esl/CgmghJhIEvrIgfkvXN20duQSNwUrTRPcwfet20lWlTiGqswpcuX51UJYlNTwyiZrVAuSz7quSKZibf2QWhJc
# DATA dfNNaU1rpnLJfQ7OCMsn0h8K849miRdITY/WHmyt7KxtrLe2Nx5vrdZjK9BWeidx+NGIIG40Uxdzq5+nS+58mdx+BGk2CBbKMlri
# DATA 7gaFaz06P2mbBfmiR+mv1HJw7ZQBwOWk0r89Wtt+tLKz+o5vQQTdOtcv+DISN20w0uWKZocQYfPPvnuhZEw91FHzIFmgBnlORFc7
# DATA tr7IulEH2tKmGQvryM/oRi+ZqdFTBKFllIJwlvIIrXSqvW/T05RZJ+VlonMYuH2pejKOY4HKLnPqaoDEbWRErm/V78fpuKV5Dk0u
# DATA Ek6eUduub/1wTa3CV1GgSCKx/6PZq0zIUNLyRbt5AnFwYgiivfHwaYLK69HJJKnMeZJNIxC5NB9aOE0vnWRIwzo9M/UlTPiuQJCy
# DATA V0ktjLggc+YxQHNLyORABLQkfKTVNBAP46Cpe5IT2VZn3GvwesKWsmAlfxNki7kAOFfAnC+ppOGKGINcc3LGuq71AJpHP5rm9sBt
# DATA xbTOWRS58uje2oPHG4+3aUp2VrYe1Hfi2XIEGn3XiQIXZSC8x7ucXFsoOFARMYboVQMhesoTQFuR+BKe/c6Vj8wJCMJCFOD6BifH
# DATA e0qdgRZr5CMRA6MxBhvU/qaCFZGI4KPuGHAUEsQUQsQxXJQYxQYaI2W2Bo8jzLatRHJsAdedWyvxn0QZYVkCr0IbYSwrz65oVMZM
# DATA PldAGIyQCcpWEbKqBNSe7I+Mp2DW9iBf5uBQw/ZuiukT529cWzC50CJ+CBrFXxOGDrYMc6Kykn4AvL90ozPAKaFGEwKUs4s0JeBn
# DATA 7+Cgi+qZtU1d+jEEXAJYZ9TGdlaiddwhhDgHdNweGO6KkCO0C3CFQSbhyJDO+tbaF295T0XFMzQQ6RVMUx9IgdQ6XTAX4T3SETqM
# DATA m+jhWVNP+qKDfsxsofFqKg/jAs6UzyPrBJTDo7P4dKleqBMmvfMDz9KO+VMBqZQOYLrW4/xqBOhXox3BJ9WEwAIjJx/JV+X0wX71
# DATA pIusd5wc9UaAWDsguCN50Oow/qRnWQrtFuaoBvcM/UBo58iJ9eUbDwIZ3iGOog3xvK3JEKnFIIWcZgK9KC6BNDqXguOpbD9s7Km4
# DATA 1h+V/D2ckj4toX2N/LSMK8OxY6tUbXllRvuSW5QjZ2tE8HSQ0RTPwmIxi9cFBVFmmJK6i5Bd+BLedUR5Acj9acD4fNGG2fEzm5lZ
# DATA JYiC6bIZHUqXCvSHsqNSq8xcyXZMUh5/YoDsQT4NeaPI29f0TXwJcU/3Qop50hHOcN019ygpifhzmRVm757jXPQXBpqkWjKWbU4r
# DATA yEuZ2rjSS0T5E8gMW8DpKGU6dbqWIelh7m+u/qHHO6R7aUqlNAvXvSXkh5mTX63h+moculLaQK+EKtZimHSOKKFJNuDLO23Ll16i
# DATA hrOZZ9zQUAwWsdooMVxOEHvGkHC9l1C1Zjh5piMrYGpd/SBfBg8RmfnY7j3vOcEWTd95pvqT5PIi0b0sqQbFJ4P2k3av394jkJU4
# DATA TR99JcfJdDU1tQuTJ1IDYw7OFpf2hsO+6Z+ujiQZ5VH0cpX62aiKA17T8V/HUnUz9a2sYrX/TyrZnwdAUtUput05ZUgYBbK8LDFN
# DATA AKyBc+7iFnE8FPxuOOjtY1Zufp4gu44A0NJ76HuqiBCIVni5zLxUbD9/+3ToePZvddHAq+/7C6aopY2xfhoIyUau8N7PWJlQmoNW
# DATA EoTGT+mSVY7fDnvdZzTDRu7IYscaC1RCYWSqV1fuv6d8hHhXtRTYKpxc66x1hLkW7hDnwITX7hqXJDfrD8VxOr++emOzTtYQW22d
# DATA T8+u0R6sFsvWprSIApazJBNAfbCFE0ciadoVYhA+1SeRIbBSLEBs9ijeLC0uKsSJ/WF/OA4Ua9qJDZLLaqtqBYNVKHSLQBvlhEmd
# DATA T9EXtfzRfKXGM24KWpIrSapSQRfmLm2o+ibixEKaPtDgydlV4KZotJ1AKAqgK/Ym4jlWBwIUFZgQuyPQ+GDmUqnsmyYf/MViwNrQ
# DATA rxrDNITqahpVAkcu+fBUOwubOUBbsL22/kDCt6LmXun7TFJkddcGxjGC5arT7oORiMVPMA0ioiTOE4e1JJVIanUnR+2JoVeAqecS
# DATA MWYUqIBUEoegCkM9w+TpsCwJQmd0lLaWtkyGgyRRYVzLTucUoZpTdQVwVlqVj5GoIlrVIoizGoBginuxlFdpBqwuUSibOpTbwYWG
# DATA CEDbTVdluE+Qn595lm2u0XaVQfcm2cpAOKF1T6sCaNk4YpN5pBbriRZazT2EiqNhdLY7oNWM2Xl5TLzzZPXW4tLi7uDczDp+PBSH
# DATA UkquRJ1tcLea1JQngvyPrbHDBQmKe05QZPrKljBbH7vyUgGA3MI7IuhY49QERPw8g9DgGwQKyANml4rkzuUudCf7C/jcgiYQUtEB
# DATA OVAXi2aKGEU1+ju4rlC37CnU8McYTCx4V02mAYbK5bxodqtKlFN+JUSmKYFXuhTO+QGNfAN2jLZOKScZg6yP/JaJzLpQQtKidOfn
# DATA RSdLFr9pHWYwN1L7WHpDmYwrkL07hYO9s7Ldul/frK/fr6/vSH4mtTk5IKPTMtRTbnojarAcRjsOZ6mfAatYnVVngCF24YabOkoV
# DATA p0tPVdXQ/tZ5G4UcYSftPqNj0XYO2JCCew/FmVMc4N5kjyW5S0ZihEx/9VftDB4RSxDRMWQqI+VKAscAwcjbg8gYRNyHtdJY8Qlo
# DATA dRNPgAfKaaph5CEy5wFGHYppphYjBRooJR4M49kRljWsT/Zr+Z+fDsec+qYNyGxDrtG+mxqSm08NeInYXnL4b/db1AA3ItdoVpEs
# DATA OOq38lB08iipElWgfUqIrw7vzSpOn1fPgCqqZmwurzMdlAtPnBdD6+ec/cEANbRjwVr/x0PcppJIbshbzY4xl6ADdVIw0IvCoF4O
# DATA Lm7K6sggZYmbi0lDY5XBu9tiRy0XuU/Ng4rVIM+vTnvS9Ygw2JyQP5nJdzXgIZfqGeO8SQ9qsf3h5/PxvLcVzlgOpa/C4wOGjPsF
# DATA 8s6dg+LNdGsB6i/mMjxu1R9tiLM7ahVWN9bfXtt6VHfAN+zFXXVcx2m923u0/YajBD0Iy0Eh73DMVukhZTStpazkV2nb5DSXmRAU
# DATA bovUyyh+S0O4vMq5Mw+7KW0k43rOqozGadZQTAcANZ6XLKeYmVjFGT7PnzllaQRjZVXWWEtoAdBI5zwVC7l43FYXiqlxtVxigJT8
# DATA tkP2WpAlkLBNCjdug0HIF3KbwVEHvUcWMfsbud6q2Os0DSvV2CNLBlcygSsILEUhaKKWW+4DUl/M6v0ArioE7RADDXPzaXirwbVs
# DATA spBZhmLK+nblixlqscbRKccFCE4RTQJVGE+dDOig7cVu0GHGRi/gQCLP4BWMpMrsJfeU802g1cGxUaf7XIUjMaYqtmaHxs0MyTBh
# DATA c7Mhc2EkXZhcM5RAU72yiIAusZPT6VRu/QanrHppvxRjrMq3bWikNDAOLRHnlMZtrylXLlck+pIIYKbPvy+qF+16WNFk4slLr3dZ
# DATA jBEHEELYUZBX1jOm0kLL66ZrKGWLMqOO0+ayxJxaK5Q320nCjqOSIBgsEA88++I3jLT4jfocxBPcl8aBREyDzqat1MkZ/sleTK3n
# DATA kZPLL6M468S6rtky2xbbXK3gjnyrQsZ/R6Yrs2g2RH/HbigIOY4Nnmg6sbYYvmONA1yjiDCIv0p6P+tGfxvdvXPn1t1ZvNHr6z80
# DATA ZCHtlAqeHD1QRPcL4/jHgTDwWsEIDSg3b+5Wsn8Xv0MZTbL0dRBLUnnkISYph82a5bBpTpPjoGlvXpQxjeha5gNbfby909p+fG97
# DATA dWttE0OEtuqPt+vcN1CHUNGCcewOlEXv5cJhyO7phMCY8ewcl2TJ7PbjRS0Vy0t+euf/tGaaHKpFmsZwLrqgXSXLxs4QExpI0zzA
# DATA ZA60tTrRUmGY6N2A8aKM4aIDiQ61Y29f1+ePgl9fLoo63ykzJUAuZWx8RA5uTEM2pNngBjQdCEp7JVhhUDmRNKb0RJyR1+urvJD/
# DATA 6+O1Lfe0nNYGz/kApqaTB6zD1vfPnLWQXgvmLMwU+LTkN38mjlpV1WY8eAUSadknxhT0kGAOl/PzjJxqqZMKyZxzLBzPeUwOlhA4
# DATA uuNJi3ltixlr4kcmE7sovUSyQdeakz7wnnnAZTbn/sv+ltBgAmoauXiUh4DrTCbH4zENxA+pNCT6ADa8n7Q68B4vlvsb766LhX+/
# DATA 3rr3cGP1B/X7YrTETgfCOpYK/vNgOsYfcy6dh3J76vtp2T1TKManC51WT27u7nuBRzNT+NE2qB/mjaCYniFuJk9AlMbM1UwDVCy5
# DATA XVHNNFLM8QZ7mZyBaaWHMkfSyZY7hfbTfImm8tjz/oJseNmrO8ci/iasWpe3Us1sD8uyan1DWQlfhb2YMp4mXTGL4kv/9E089Bnh
# DATA RDIaJulCfDbdHfb7UF9EDgWVuf/0Np+QRevqbIlXbx28pHXyamyJ1vZ/5bYvf+udny+cxa4pTCJlT9udkGX6Qo0+coFzxjSLWv5s
# DATA lZe3vV3CrpBpKfvG83gFnSKnJZ40nSJns1/Nbhd7GXNNbqOFn1UvQ/3uh1T4BgTLXmbfyzLAceHKsIbl5H89zVg404CnmBgNOPmX
# DATA MJ5dzowkMwVyLU7G5cy8e1dhH7psTr5r21KGbenbTliYyujMfIVEVydjW8PoCPo69i8FxZOeSsXv4fAL6R3iaikLbnVFHX9ouJ2H
# DATA bAf+iQTBIJSOlFxia+SUMnx2WoslsEk8HbkkJ1wJ41KEMCnmrurMmGvoOSTSMmTYMDI5oo6BEdvjUGkP9o+G4+lOnPfXtuqrgGCB
# DATA PiT1R5s77+k4yp6EB5jBlmFZZZRUJyEljM4IkR8B4ooGKCvW8xJtRlsJOO2qGBlFOsoHN18ozNbGj4xCiSSN8HYZqxwOHLbbUtNe
# DATA 7bKnbnlpHd14tLLmqSrRbp0fwZU06b3+hM5JfYidrokCKownLQ+ePIto1ZAzKuN80aJmTBEDj/qnMPIzx+b0k6tuRebMSfQFMXN/
# DATA J6ijVf/R2vbOduwtRVLdMKtJV70Q+7P0Lr0Dq/s+lZsevys6pmbcZZ4Ytcf7R70nXT7ZclnodhsNB/vdN2UCekOd9mp0MkDghK6u
# DATA sQdZY9oDjsPogjGFEsfsjWHZaydfri9NJaMaNqOLtVF0Lh2NxxayQRKcK8D2TOiIQDGXRdZykSpwn5CDtiCP8CeWM5h+PrvrJYLj
# DATA ag3fN0ZCv7x/JF4s4HvFDAxwK5WbeIS3Dq2/Dyjqa0eTyai6oIHeq7cWKdQt9DBMs1wGlbGGCQ7pkHwLdclstwVIc2bH7xrRiVXw
# DATA rBI0n5TBL3PUpeBMIaai+qQaNSx3EFVV0VG8xyPEBRLPH8RLy69XFsX/lqpncPUcQ2RcTT0xHXjjzAGLIHGrPB7209xL3JKGh4cU
# DATA 2HwWd8Y9TEdMRsqy1AENR1J/eBYft5+VwfQODy0tHpMO8lmZ+xvfis/dCijmdP+ou/8+ljARYwddjVcf3UfpUlAd8lT896ALSAo3
# DATA eN71YMAoLKCxVcjKC1TmjWJFcJ9BYVz7WxlujilRx5Xh+28tVpeKxco+AjMUis4T4hYjJ4gChUQDTb+DTJ4Dm/UFwduAS4kLS8sU
# DATA jDqetEbdcW8InnTx8mISn5+nba4w4g05WeIYNxXYA4529NW2UJ/JIHfPiYimxZ9nio7XTePtwG0bX5bBEgzBoFJnW2oTsj9bb5yp
# DATA N0QrztVb0CTIngOTpf0NuQtcgG6aK1ukKWuthaTjqqSYfbm4s6LXQcPALiPPLCZAF6vLlaWlyneFiDLqDbpxDqagDJ4wOg827tfv
# DATA PX4ADx+L4evBuW2yP6otxjiKkh/EbyxW30CGd/v2rar4z/i6cNIZIRXLiLgQv9HDhD5h1VBkWnU8VDJlGcJgqwvwr75GI1NdYD2w
# DATA 5b1OYyabQCOlS5JkYZaD186n8WQSpspSmBKHBVe9/8243zncy/YvriKYSsGnFMeE7UYB+PMS6F7RgqygL+cvAdOT6hFoatQylaGp
# DATA ev8cGtTOdI2CPJzZus2gIiq3TezcjWwiZFEbUo7RnjF5eZV3+nGCoEIyqW9lZXx4Aqt1E+8UJPQdKAxaLTF7rVbReLMi6LvV5lcK
# DATA sYpwB5ol1OVaI1b69LKGgSaQFnTvjwnKZ8KHHtZkaPvLybir+HL5ZNznO3waKAMwOe5gIFapvVv5U+JRRdALw0fgSbLMQavIvE6S
# DATA bhn4jv5FJZFs5GIeyK0whNnQzBiZchnIVzwNUbi1TVSBSQcYQ7o0nextB6IYJXpEDkxNuGsNkT0euseyr71jOw0pFfUMy2SrCnWO
# DATA DCgm2EO4gyCGatdjcSdBkz4+i3/g6UQjTsGvig2mEKQUF2UCvdY6J8ejpBAEGMdyScOBXw08c/xt8snuIBHk1Won+70eQ0yzLN/P
# DATA amE3thS/aHTHh0nJJmYAXcH0dXLMxeDpK/BykudS04hVi5wWlGxtF/hioubKbU9RzYV61bHg6aGXQPHThpjPC/hdWejopVSnyUCn
# DATA pswFLusM6pAAYKq1l5lwl2dk1OeCN7ujZOjbaLxZOXKJVhlsK6NBBl6w2xa4ePmKNYc0AUzCHug5R4F/GYSZ2Q7J3d3eS931bLUa
# DATA iwaVsG5TDF9mpcoyBhI0HjGeVwP0z0I6PBLrygnnwFCLZ3dXbopG5mRW+HsTi06bnbwLMbtavQFXHdEXTBfZVc/OiKY1xdrxPRB9
# DATA 5Qyd0qxi+joh90pKbQ8xbZYfZXCzLZ5fYu3o7dkHTvLsEn4v1HBKE0VjsZldoSECpJ0tDXKXfvNXMVta/HK7qlGN0uZJlmxayiXC
# DATA VjbJacwtIeqKhrXQbNRqYZNaLViHrRa3COY46R0OThBYsQBf2/3K9tqDnfrWo1Kkf7/zeNNMNE/X6U+BCihFnIplviVOYqda1+L7
# DATA v5DsPXdp508SF7ZPE0GrdahFu3KChmX4pDsadw96zzL8P22oXitNrwI1zJUYM9A8cRROMCO6i/acLtWIFl38c3Tx5xc/v/j04g8X
# DATA X4l//xi9+PDFR+LCc/Hz8xf/4+LTCK6/+Eg8dvH1xScXX1x8+eI3L/5RPAr3fxtdfAF3nuPLX158Xoku/l/xzHNR3OcvPoK3n198
# DATA AuW/+NB6LoL/Q8WfX3x88Vw8+dWLX0Hl/1088seLL6OVzbWyuPq1KAtqev4mtOsXL/4JChLXPxbffyN+PRctcBr8HBssyr/47OJP
# DATA +DIWUHFP2aTDXVldrW9vt95eWXvIA/JvoqyvRaM+FX+/gNJy9Zsr/TO+/EfxPFUamcW9+DWOyDs7O5vbZT0upUg8/jX24heiyK/4
# DATA +6/FdXrtQ1Hhb8Kj9xxGLzIHyhmOF7+SHfiz+PmheAqm6F/EwNFj0NgvVPOtMXvxK2/M0GW99bYYq9YjiO25BwajtR+u7NRx6P6/
# DATA lMnDDop2/wF+ymn/CkZAXATKew79JSsLdg4agZeMTi7eXVwUTf9/ZLFyxPH3c9Fw0WOvwdIgqRuODXVI9OuL3734lZhbosFZyDLC
# DATA 5uGg4WD+iVv1O+zvp+Lr0t3oB717qQ3T8QGBdqUtnd+JL59BO38hnvu8hHex+i+BMD+Xv5/zMCIBViPQbyfVBfY57D5rH4/66A3o
# DATA NQ4plJtmMYv/i2oQrRKk+nsgHrtlWNmnYjR/gRV/KB7GssS88atf8nR9+eLXQOluAUijf8ae/PriM1HMH3Ek2ieTodnK83SmLNkg
# DATA ulBpDi3kh4t/FSXDND0XXOJzj3EEVgpP5mdIgbASf5mxrMXX/xld/EHMyc+Rtr/EmfhCPPWVIJ/PL36Pd6ju3wA7E2V9gdMrqUxw
# DATA tV+JIkUT4K64J4jyowpsGn9z/fnL+0z6QgY6/WbrWBSfu7dv41/xcf4uL99euiuv8fXXl5bv/k20+G0MwAmo3kSV/4fO/40bN1a7
# DATA 4wmFYncjdlICKZzzymrjN+kWu0+jLWmJk45eFCaBQdu9YzzPSm2w/E0FkS5PXoPzk/w+TOYwjgisOf3eXsSX4XAhHxmrwrRIqa6c
# DATA qq+ChY7gfDFHBbJ0LAuks3TJMmy16GJSivBEw0pucRQYJEm/MA8HgxKCnHJY7kG714dzGzPpWiwkkU+BRwpe93Pkh5IXbtbFQQA4
# DATA r+C5n7/478xtgVUzr2R5DIQF3Di+hgfFzkgimyXDfY7MVlTxERQlnvoCt/bnsYtMbwjcovOFRsw9AT9E6AskcoTUaDXokjistUcT
# DATA 6M3wZAIXyeKoUK3vGG4viCNOdoH9YScri5wzQgEk7QphXElnRk2BrVG7Ny4cDZMJw3noWyVKHmROXVKLlT8geV/JN9neIt4G37Te
# DATA E4oQwsOqUWSR1TWiYAMxH89z1qt2jD04se0jXqLYmUcUNYm/493B7nh3MZ6qoqUDCwo+QCS8RUv5UogUEQpzIDyCOM3io5A98Lzw
# DATA +Yt/AGIAAfNjfEVQiZ9nemQgSUCvfAiApcXl29E8/pna4H/3aY9FA6Zg1XgQQWTjRd/KUuxESe5zU7QUMscvQbiMHvXuqVR/W912
# DATA Bz2homTosiOY+u5PT8A9BpzDwYX2JGHMWoliDLYPoKGKIoAWEbqYY/wGXpziKqkm9k5B4V9UE21dpWAW5gPxszuL30Vj3GAIfg7w
# DATA DX0zugM0qbxx9zY62CCjUNXKXm2IUra3H8pokyTqYMYqxDTtJYhJAL5CE8bNf1MsE1ATiYkc/Kw7HsqsBhRcws/TilUJq/bizrCb
# DATA EL6BuWxi6Qg5tSewdsQvvfjsvuQMNjZReTxOGSQjkBg/AbYIVOTI5r+HtQC0RSe659mum1dRvuIDMA64ygN7RcHiQnrM0BZi3ZNB
# DATA u7a95yrn6uXnaYa5ss/AcA4CCZ/OmXDU/Rh2KWNEBTcQV57jEei5dzbJwSm/lVZwQimSJZI+kQCID2AQtOQH/k1b5M+kgevVCOZJ
# DATA wjAk0d5wchRtba/ggq2v3t9eeVNsUJwi5xhcBPHu8bBz0u8hZo7BrkYne/3ePiAae0Qgbgk2ZtFDiN8wMwuUNJKvi1uSnkZtSHVC
# DATA 5t8kqcoyJb/UDsdG416pOZVkrsp/83QRet+A7UBMw9dC9vkIhZ2PpG4MFXYhoefFL6QfJphrgwOlVwta1jvkJeCMVaXTBUGm4KUy
# DATA EmVV8DGY5NZk2ErEg4NOUsAKZXKwGiUHW2pC6klJGJXB8GlB0kblZLJfrMAv0YrjUWEK70J574sI9W5/pFHgI35I8IOz+j/Baf0r
# DATA Um8+f/GPqJL48MVv7SxIgT1QBZGMTqcLXIblK0320tvq5cQ4ns4umLIkhogT1LEQQxmJwkMyHs6N4HTxv2joUGT6PTYqcWQv5ChK
# DATA 9jKELKXqEQP8oaDhL1Er8sfYa3rAJzjkBWy84PkBw5gBXRdiyJG1fyR2nMqoe0z2o94TSNgJP1lA6Xd0PirT/QNLMawnlIdS1roA
# DATA ty3Yk5nyFF/8/6js+hQ3108tQQ8EQFueNUVCd0zF63/Cw40aVZQTDXlWdFAipI8s+Yxa7UcNB8wmNj4gCJBigH4m1jwOEnEGp8/t
# DATA yfC4t891uQOnyrFsIWz+yF+t6Jobdpo1SwZiIZaVpETNjWQgG2exskkvPZTU6/bI6acbhWY/jD5J8nmZDEkmPiVUQUiKxAd0sU5A
# DATA 3zmCNV7D6DtynUcY4oPes1pcmfSTchyYTYRLHiaVgw5w/oJZSfx0L0bDkmDp3faxmzULrrHh0uuY8cRB/yQ5csIAob7kdLBfkM+I
# DATA PgyGBSOae5gon3yadAxyp3UJkYp9owvI3VBiTJ0r5tEKNi8pHHcnR8NOiXEQHAQ+M0U5PWBFl8lM5MaJEK74h8K7t964HbgN/Cz6
# DATA L9HicPH117N47P31bbPNVcELxFb+B2XsMI5+wE3X1tcU44jQRiBtJcgW7oozlYM5ZqqSKoS0wq6GGlJMYqiZrxLrgJ1+cFiIG51B
# DATA 0twdxDexm4Z3hpyvbh8zUkMSDOW2Kt5RPnrd8XFvQqH3hTO409rvD086B/02mPRHPbJ6xwgYQPNGXgjqIU74Q+8e7g/pNX5LTV3K
# DATA qzIFBLWTEk64jegec5KjQONADDQSUZi9MYpV8pBRE0h+6mkj2fYTdEcRIwosjn+M+YfK30GFVDDhxLT8Ehf/DMShDLdERWK7ePEP
# DATA JMB/iYZe3H9+xwaQr/hAJ2iwrNRnz8mSCY/EDjKcCfcn+8rwPLlFin9Bkv704jNRGVisPtQGuF/ghmcsBqt+ZneXCSGy2C6VBiG6
# DATA lZ8Me4PCQXz2/jnYz5+Alz65opSs4ZfZPSoIq4i5d5nXgLO5IbUhBZUiyXZyCIIhJZxNxWAFs50fsRYjANRIDDqODWjIys3dcvPm
# DATA 9/WVigke2TxbLkHiUCxtuviSprKlRaN5+pHgDOjfHHOABLU2vol/b8YYC4FULztiponF2e4nGh3U3nN14d7j8uvCk/Z4od/b06mA
# DATA F8TlBUsuTHvIkBVlniDFRanqm3KmbmIASHxTvHYz9uNA7DAyI++Qq+0w+iZKTkgdnV974viIRTdryFJuAhcj6sZii3mbW56aOMlw
# DATA YjLPGmaQjHSLpzUCp7mxTPUjFgKWrlP0BUhY51Fp7x93yw0i3mZDIZ4CVBAXOJ3XOEQruA66PPwJzokfIbP7k8XsuE0kFlBj/fhy
# DATA rdHGJzI12jMsJsUD0fr8CR5RP49WVh/Vlbo3QaO32MxG3X1xQBSTSDqTZ939bUxq89OTIfg3RqAz6aCv4/6EdDPJUbffl/dJfyIE
# DATA wfaIdjHsiI6R3N0FGtoVn9iInLxBF2+Y116Da6+9xi006IOSU3GD+W9cXJC0cDOWQYR2gtS48XjQmwhZ474RCbHVtQ1pOw+3zTPy
# DATA 7mDlQMgyNY74Kg9BROyyh13E4dJc2+7g3TbsFsFnkTdZjeGQHNGeHQgkEEJScjQUzz1+1E7ery0K6W53oEa/dkMwOhrTm/GNXVAS
# DATA 8UZ19/btSwwQLp5cwyMHxhgUsa7EoLX70KfGDpQk3toYrLaFHN5pj2vzZfG/aPFWaelOdXGxCnzK6vqWICyxb/6s27nf7bdPt7v7
# DATA tVt34alNUMoncBioTcQei+WvkWWzSaPb7dw7rWHjEzWwzlgEQmMuFRWTKyBGYklQJMsIVXqmnKGADjD+AvBNSL03OVKxmmMpyRq+
# DATA qg0jlMPUSoufrDe0fFlpV8dAFsr0ZoWJJAwVqKLG4Ct22sx1MfKjQG4qa5x/U8q0HDxZk5mV/Sctzn8yxkFx3wKl1SgcWuK4o6oB
# DATA N9yYXW1XuyKty+2Kpe9qV1Dj1bYjuaFNpg+s5648OrWcpqWqbno1pqv6bHUaJGRUbZxA2xUpDIqS+RTarpgidLhgJzyVBE2zJyxq
# DATA muVfuhtE3lUrMS+Mm9q0xVfaCUOOwgwmaUBbk4tzhWAV/bNiCsnwurMl0VejH3S7I7RUSvyiSG7FeOKGnN6D/f4JoJ1H4JmxN5zE
# DATA SdQHNAI+kCQVP0t6I570ZRApL8uqMZjWaqZgT+6UaQyvaKGgyEveehbWpfmMnS6TNgIeJguEMqxsIkHXSMI86SeBfO4sv4CfEgG2
# DATA GT1B2cW6C20OYTwFZRYyL3z94h/o+Pjif5JjBh4w0TgPB0yxMzspgMgNXVTZsBrTLL5p3oKWNHO4kU/x7g67V8PW7XlaW4qRS3lf
# DATA g/X9JwRYgglcWUVGIpl4+UkPjisGP9ApByUCSTfqDw8rjst+fPGvhmOLGNGqOEAZfo0Iyadzj3ap7brnrNuNTZcYdlhEF5u19bWS
# DATA dqgQ/2dzO0TsQkdqRiq1dKfLpf8TXRRPDp62Dk/a48436AWY7f+3tHzn7rLt/7e0eGtp8dr/71vy/9vpgm27Pe71AfAhAUML5A1l
# DATA HKLHb78rpFjMpsvbUYn0770BJZ0FS8SYEkyfZrkAHuwPJv0Z/P2So5NJT71A8TKzeQDyb8AukgoudNihCK8pfnPk9hf2jhObv+Mo
# DATA d/tOttdFd/CkdjY/P0xkkgCxvz5cba08RJf5VUPhO9XPbos8Go19DHzEPiGr5osP4bStIyA+lzY3DMcQ//4WLopXxLS+GQX46YEQ
# DATA up4CTtXFx+Ajg/EEv3jxm3iqD58Ys5axHcp8IBKC8KiHZkpjkDfRdmOha9lIv2y9hjcrT9uCQcvBvnN7MQ+gJr05AWX1AFpUTE8o
# DATA EKhkadGD2Tcav0NP1Z+NbLQ6Xdj7vX7fBZLUtWSZ02xDGp0ytYJJ2nFStdM+fWTrp8EUi9bXj1CHDuTwpQoQEmSiLdwvYckT20zQ
# DATA kgdGNTJ/m+Vjj/NZ+/66jH3j7t5wOGlJdloQw1ZiFdn+RByPxCITEs2wLySZGqtcPNVvGcZalgAS0MmgN6mlKmi8FxEfVquyNOVR
# DATA vVdCe19Yfhg5KZDrz+Vecdwev4+adXqJUF8ILCNmzeMOouWJ4S6jg9dPhntigYtOAzbfaPhUvNQfJgkMX7/3flcqKsVZbDJuD5Ie
# DATA bHt4sHQ1j2IUX17tyJwApq6UpiLDicJF6Ozeohli1KQOEdqjVIWmQiyCPBWdHmVlnRzV0Y+iJtN70AgWKa3V7iBVb2iXaGoOAVSO
# DATA R0UUciPinLliL2zv9buGlnFzmExqCyfJeGGvN1gYH0flg8hrhlVNmooOEaHKJ3AAMtR0hrYSPeKNBRVTCnVB9nDUlyox7ylqckxr
# DATA qYJ5zq15olZC2ggUmmSt0p+HtzIK8q0ycU5hBSiUdztygyxFFLQsmsZhCF0xfOIczr+eHvX2j2okM1XwR0lKZWbiMPE6IQti9imS
# DATA hngrxdLETfkNQBjtPZ1wgg+eioewhkIsfthmBnHB28G5QHurZ4fmGo018jmJlNP0/fHwRgVd+RLYDigRyUkCecVpyC0LRUa93M6M
# DATA EgPlhXjbv4dEKnZ8+pqjkT9hHynB096U0rMRjvdnigW++IrHUNpC1PDyhbIYI+sRQZTuQ+KSPROyMNaQqKemdIsjHB2uLR2lP8Zu
# DATA kWipLoLjphtYTGOhHD/8jnR6SXt83AL+Cx4UTKpIdPYeWAxtggxZLRZjhJq2wNYXxC5l1r8ieIwsX6aSA9kCdG6gwpBCcCVaiUCO
# DATA ExxMoqSOAXUV/XhBVdGPeuyAb7CMjgt5uz/s9xlgqVzG3RjbRry9XBbsh2iuhriQmtGJe7jDQFqRkaCe09rK/v7JuL2Ptosl0JbR
# DATA wtHZyCWnahaDqTPkSjNegIkw3pi2fjzZxtBoYmPFue9YjNfTo+6AweY5eKzd6xuay3Bj7NabJtUMLpFzFaeRvF626BbOXsg/F4v3
# DATA cwh//dim7YtP34zIPwl9mv8oLbCpIgzyA74hL34NRYCZFJyi0QPSAqNVK6NQtMfL3JIYOwzXACDUKZvON47RlhOJLPgu01IMZwhx
# DATA wK6pFm3VAeb6fn0rF/gXF0NdSir8s7FUbSosKnmtutQEtSug7MdN0iOa902WKUtllknBYlzMYtMxm08TfbXT2/OL36GDO1CRbxn/
# DATA Qmn5i54bX7wgpt0R0MGHoNIf7r/vncvAER4hTAZ8ghS/NlqrW/WVnegD+rF1/90t+X194+2Nhw833rUkFULvF2Lj+GQEUDgSn+Rg
# DATA DKcXx7EVsfId8JO19R0T+yQbC8XHQ5FpAPQbrbUH667S9gfd072hEI/WZEsLxWxIlplaFUZoMUaFDd/Tj6UwTcaYgQJMnDbFxQL8
# DATA U+IrAKzSqv8oQzPtyYIakOzlLQzeYGaAxcRKiEEBR/yH4axvpvO/rxEN4cU/YMQN8cqwNiq2zR7mcjIMH7PZMzLAbsImB7NWZXQw
# DATA bRcYzPtPqFb7VaoOLdBBKVHEf2k2BkpUU24fgiviN2QCyNT/Ly3euXv7lqv/f33xOv7/W/m8+oo6eEMG8tHp5Gg4uDV348aNh5y6
# DATA HTIBEZVIJ7UKrBNO9U5p3DHDAcLBQV6D8fDk8AglQiU15zYMHLUTMAion8ftfbIUAPAL6jFgy6GboPcFZJYtiAlOJu8I1ti/CngB
# DATA IUKq7+BqNaFq040PwDMsawNWdjLui7oqY2qdrJMbW4LbsHHMqQYQ7zFq0Q4PiE0cvMOY53OUnRwN6myvb6Grv5DkjBwJc6sP1+DE
# DATA hHPehwkmlYuUMOK51Y31HSGI1bcAa2tna+MhPm6LIaBMHQ/78dx2feuHa6t1+wzGIHVIMUqNOPd4fW2ntbWxsaNlm5Cz2Nzm4y1I
# DATA 4QGJSFPKLD9ZEjXvrDyob2OIFGoxOLtLZ/h0gIocjJSiJJMMQ0tZL2JO7XnKL4AzR28gppJBa3sH8s6+IOeBeKE492jlR62HGw9a
# DATA 997bwSqNsHmltqUUUuPhoRjrhLPjjOVMC4ICDEVEsy9F3Sc6PEasik0In0yOoj0wsYl1JMZhRM8kJc7uIeVSKUYneExuP42YDGUk
# DATA OKwxOr8RxdVAqdnqQcZHvMDKKDpy2wk2rDyq6OECy0chZvOML7DaxEgnyNoZduEQ9cks5rIRUv+gH0pT2BjlHXZlIDRPtCgFx0Qn
# DATA 9eEcWjTrhCMPR8xux9fcPEa68bP7PNiqb2/bYrfTYcqRIucVVQqyX07OzcEQ1GIYAQr/FALnb1mMNcLaasCSDyCfrw8nbwM5ONFk
# DATA RgFnMY4S+udQZg38i+rUbmcFML5Fi+BEjZQESOoIks5QLokBJS/WyZPeEHVxsoIGl95U6AXwkmAWYkl1MQ0N8CBBqInUhgBwIHk1
# DATA CYIF86H2hYKF91TIl4lCKqA5rYAB+VkBa4IIWuuqbFTR733D6EWzIR8E16fj9rPCYgmnouz2RY9Ms+gVWSHOQm2p8Yjar9VEqfQi
# DATA LmOcQ3BKgxCF3WeLi+XdZ0sHu89ePxBfvnvQ5JRp+GxRnEGXF5tzdid4YqDdhcDVm1HjLG7recSSAEafmAg9KH7j3/NmsVFevl11
# DATA 6+AshCuUZV4UNBfK3Ic5DfmdkE8rleJyN/LvqjoMx+cFtmM8PudpasOpXoPrZfoCdXiesVDtE4Y6U5geVtKbqpjexvBKR7IV1x0q
# DATA dtaT0l6M+l2OttIDNjpCmHT2/uRHYh5g2OUpQbdqiM16fa7qWbkh2wD4hmeyeN5kRddEdYmbORZ1BHL5wSbNRVqL0vXfA6xWYuqC
# DATA c+u38bQuL9O4NXDcqs1gmkY9BOiOUuDlnpwcF1ShDSywmVm2YA6FqTyi6KcaRecM1YhatFgNuny4c8WZwPpoUgTLi/KZ6/SSUb99
# DATA GrUxoq4NuRmiG4sRgw3cqLj+B9kka3gFeqlshahqkLLePDwClRvJGowV5G1Csr4ZLckbq2Loge/0u4MCjWsogweS7vYEM2pYz3Li
# DATA OiZ/PGBjFW5ap+54n/jb0uJi4B0iAGrcPD6zYNbiNikxtkVjyejLlH5DMstqmIU6hXb77VECKU5wtsRLFlUWjHoOBDkkR1QRyUNP
# DATA gQiDLcHtq+j1ACLCj6EhW5K6jHrlJXO797eUc8HO9/uCFCx5yHCylMpiQSzE+CXCR394yEyfPR14z4WcqZCqKJCRU3IVTHnh54TM
# DATA G125NkDHe4XgJYrTpeRIxjZb+jWWAc10Myr8/qATVq++u7Wx/vA9qVO1lK31H60+zFS2eggFShQDPulnyay6jFU9D0G50Hg4JVjR
# DATA Z+5U6cmrEFyRDLtUl60Eo+T3q+9Q8HgAcEA+YyXQTUNFECOy34cUxgcd1w/K4FJatXrQ4bh+ny5bSN0FOgDx2QriPCY6CJQPRyTt
# DATA FOIGyAiUV28yPsAdPH7tvfJrx+XXOjuvvVN97VH1te2/j8m1r3J4THs8ihFN9EqgcwikzIJfVBV5ScQqojY+mRyU34BoVOh5UovZ
# DATA zUPKINwm6Xnkd4vRmJjSusb6tIkmF1WubG7W1++7pJjqYKWGGzSq1NKq6wCfMv4xQ1CTbUjiiivlNOTRUp4ddLOYt2RxAocwSUDc
# DATA gyNTNoUZTIzyzkl0K4+VyWWROsQ4OKmckBngtztSvEDglsVnmV9lD40pztIISaWJ0Tt0d9MWnyvi7NY5HDQqj9dXfiiGYeXew3qc
# DATA yoJlW/ypmWb62rpvrgJJ9/r3OmLa53M0HEtYEQx6smf5WPAAhkBCv0HAzKDnAn6DjhNKZbu1tr1Vf1CQhUisjdQolhyjqE8AJ4P9
# DATA Nh00zPIZ6sNSbNlGOWp90u2+LwUa7/2y/b7TRVBP1WQ5cNoo2E8HaDTVgJPdYwoGxhcVhoPst1kStEf8C8bkCTq9FfaQZzeW6cCi
# DATA nmhU4bGxkNo6/AgIwPQQuH5zOQwels7qM1rTHXT4JAODDNlmC+O4DB9g1IBoEDXnGZQ++kH9PbwVk+e5Hue97mFvMEgp6F79wdp6
# DATA 7qIAvYDaBFs+Anro0kH5hjfJ00LIBd/Td+U1h155oOLGVv3+yupO/X5ktKGJe7B4osHlArZTkdUX4vgjeFSiMa2sNc93JSCUf461
# DATA DFp0em1QHhN5/J5VAaCOT2bu5Vp0JmukzJ0lxRk5L6v8GUi1x2IOZSE0eKq8JA/9oFWGqjB3orxZOewP9wrxvFRqNKp3b4O+CB9S
# DATA TwVrToSE4r19a1lDh1GVIH5y5RnaBARxsVUJ+I7H6gwzK75DRx5DjMdtPcDvjPEGNxIya2ARDeP1ZrF45QdlGAu9BxnSeK+bNSTB
# DATA DSmUMPlS29PLbFFpu07qfpWxDTE+x6Q3OOnOBQJdjBTW6fw/J/s0T0eEloq0WQHmDOciwe1+vJvMF96qdp+BcWw3uVl8q8CQMK2m
# DATA gR7TnC+KB2vwcGW++B07azUYayqPitWwzkdzVuI+HwCdPBWk/gHylQ9YyvtAB0Z+ABhLb73fPf0AtkxQkkHM8gdJuz/5oJMgdAB0
# DATA prHUxJrXUkZZLjF6eLlpeLxhiu7dG7txXAy+KhoOChEsoRj9bS26XU0NUHJ4Kr3jrilPkPQWDBWDKCJD0GYUzqj9iP6E3+AWc/cA
# DATA XyA2gBuQ0/RzxIysiaslifRCJ3pjLdJ+A3+UTz3VVTI2oaaMQeFtXKrwC2/1jouF9snkSCzxn6EqURBKo1prEnHtCQLojj8QE9nb
# DATA LwKN7W4DJs043l0yyjY3VbeGmOsQhTVuCJ711u6eRZzi+nZ9dau+88Hmyvb2uxtb9z/AdC8f8LbZekvsmx+IB+7X13fWVh5+sLK5
# DATA RtdWHu+8s7G19vcrkBap6BbKlanOFBs/3h3vDpo343i2DkwXKhq7ye52c/4tUes0UeaD7xTjUqpwkNWM3b3u6d8ZnTQhoNJ+78U2
# DATA DWSVXwBYHvF6k/+KMm5Wys356sICDF2y8P1q82aVvjVvft8bw+9nt/7Z0t5uo7FYfqs534jKC+Lf75f/m7QWee9JSK/9o/a4vQ8B
# DATA 1gjMo36J9YRPgoLUvAjxEZMY5DbBpPTbuJhuLUfk42jdeKUWLS2/niWyKoHuPh8XI87ZmVDUdzuZEJJ7Jdo56iqFraW6I00leI4Q
# DATA Vju6VVQAho/lQVtLLU9+4igsv1Lm3gnphuENgByRjYVL8vs5H277gNg7aSlHlBb7qRS0BX6LjODR8ckEvI+jh/gKYtCXoJ0DwY4m
# DATA 2GDwniAnAfGzPSHg+WjSPjRM76Nh0uOjso72JJFnq/5ofWUVUk5t1Tc3ttd2Nrbeo7zAk8lxe7CgUG/Kqrmu/SwVG03Q+YLzG2hT
# DATA NSefUXyr/rC+sl1X0Z7SrMdOKwWteIplIiax01UOhVRysgcutQtY48KZrvh8QXoGLdBcvKXcOlroulE7c730zw0neMIpS2pn8co+
# DATA 7EOgFgEHDghIAXzUJ4MOV38TJdoSZG4X5ZZX2UBYBYG8vA/X4kCMbvxYUGF55ZDzYuspMM8R8Tm9aTh+svdOQTl5GCkzQAgbd5PR
# DATA cJB0vRMoXyeZaPnOXfYkgSOmmmvY/sTjYBXXT1xqAnHkbTQTKNgkKmMbVrl1AfXyMhQjlgL2EYthVI/2ISq1NCUXnFrFE7z1s6+I
# DATA Q+ZPdjuCp8t/gE+2D51ozbFdZ2fcPgBbSy/B8jC1pvfQSOzoMjW19eRlOs55HaAv4IVuhX3xNWZI8kkSb6opM2EKROFRsQZFbLn4
# DATA t/iWGB6z5Cmd+GF9a1tIDUr5NsZz9+REsO7CcXsEiKpcngQ9h0xeGiVpcFqAl4BOl26/fvuNW3dvv06WDLgqdiIs8jJt4bGjJt2M
# DATA CoulolgHhdtRGVcHlavDZi13mmqmxSZ87Ar6dKMmfJwCKMwaPw4QxuUM2Ll3rFWMuNISVTfXMGzvQCJCpiqW/43VayHyh4km/+I1
# DATA 6+IBxzJ4WNmTYiZKBaU08vPHj9fu86soXuDXnCvrvz6ub++ktysRl0amG0pLRswfi11H/uIktwoKuDrF+40dIAJOYHMG7rb4bZvI
# DATA RJ+zdE/5FeKP17dX3q63Nld23omtFuWza8qHPaum79Wnx0xRkh4sA5qVrqH22EXD0s+nA2IZRKKKKqGayrVkGhWp743FpqP0o2BR
# DATA NMuZ6cHVG0Xi6yubmy06SqFYHcL4Ak/nWkQ9YfgsU5+kFDVW34wQCtBD2CrXH+taa3CEOACEz7O7t8+lpoE1DH6XpCIAYXIpD5AB
# DATA IMtshJ4Gveut5UwierS2vb22/kAOAO/KoKUAzNfj9n5l0H3KxSn431LEXrcl6X5dSY7aQvJAaazTOwTRrxjwHUun+5IQ30npWqXq
# DATA zx0Ub1kQ0FTBXLhFL48Bz5Ah9SUmgiC7GCtk8IYEHAT3QAzV1jMHziuIOsaO7IKTMCZgIX4y7J8cd8ERuGG5CCrvyAa+Tqoo/AbJ
# DATA m6jE3kFQuVIwlgA+ycyZ8jjBBSkjIWgiun55DtjAYvKWrhQovhu3bKzcyKtxUUgly81i09D0qGUoZu90BAeveK83MCEeCRCOmU1R
# DATA Az5W/SrZvboFcQLiPrCq87mQ94LpZQBbRUM2pBmK3rTonatqPdp4vL4DFb/9cG11J5AMjYt3DHc4e1LvJWsNUbq9tUhEYKMCOSSo
# DATA dze9pFV+irQE6ikvwgpin74qyaXg044ugmJWeh2EI2Anyyqac2fN+8RTxwnDZSFRjJpY/nnuA74C4G630+KNFDeGzsnxKClIe3Qx
# DATA FdWCA7YLUzBfQUkgjvhA2JCrOCoQf0G9gXTrlOgWLhauA0jhA94mPVBMmBi3KgCGg1+i8j00vRtdo+iKUL/QEYQiYvElc3TgFuo4
# DATA vEYBeAdUPRyU2TNhd8DXEJbWhuPNj3URIl0debEQccBGiYPP3an1UkdqbAEfKqNE+BGGCJL9usLQiMvlwfCp+MKtmbmkMY1Uagny
# DATA UIAAKUKCBZ385JQFRkNyMTRAAIALmGd94FinKu+p4IW4qb0p6Q5iOtudaALYMbStdttiy8bhVjqgVBFTJR5I3zgz0hBYoqaUTV9K
# DATA wJTYmlRXgFHpuAwtPZpgr5mCmbzGIy72ga4pN2aJa9ywW8vR92q2AFSLbi9+967CLD/SNgXWjRKO8e4YIXZQHwTu+XGz+BckN8mU
# DATA Db6MpHw0USNVVTHZrVZPrNhWSzShf0C2ZTNiWVyspJOdekQfcfQb5jlHVYciF9blO8Ib5wizTHffMwprP+lyuz3VhDUsWeXxu058
# DATA gg5ZJ31px28zGrRrbqtdizvnk3e83XsytIuhZ0EIAC9tinBiw3+k7Ob0lGCtsjVh+AmL8NY3dlpr6+Ig/hC8wXTVUk1EJTdi/h2A
# DATA 6fCe0MMCDl1MMFJNCW4A5nl4eryYwp0DZ/pQxil5wMSBJcrxfAAyY8SuwNNJ2gciOS1Sf+uGbIkhiTNAiX39xoiDgVIUcbE67C3f
# DATA hvQj8Hg+162wusMd1NTVVoihKuwfTo0b5hIefB6Kb3oCnIZlzwLTseWGqBap4Yuo6Rp9WfylroE8ncjZSh8TRxjFFi2/a0iIQ44F
# DATA UITjyOQ6ecAHwOLyzQ0U3RDiOoZ0hWeIZ0mUaccBYZijGLOTLh7AZMAjHfCM+KOorN81AwkWQfH4+vJiSpwKvMNxb1hjTcZPsi9G
# DATA TVDoTn1r6/HmjsWZVJOxZ6IUgh0XElRVtQOQws3EAibhia6YSQ24u+rcgfawQ1DNxA7A+PQAyXDTVMCUZVwccXAKzfm5sV354dXM
# DATA RPeP2gOfe6LOGAkAkT3IhAAK4/Y+YeIEOYy8iTpTg3GmBXNlyXWb98FB4N7j7fc8/8/TUCAVeQ/73awA4uWREN96P+uaK5D6XQxN
# DATA RqiU+/gnzaUzvSOGqzP5dJKPsrnoW+RsSNNBnFnRktrkZt3ZdKiqCi6W5wuJsmQcOYTMfjhud7o59vZ0Do8MJ8ipRNdQCWGOP3VU
# DATA SBTDp61OL0HcMgtqyesIhBDKdiK7gAqJtI7bA1Fch2xeSKxT+7G58qDeerT2YAtdTLA7a1sWT0hdA/AzZQXQrW+U/tmbPPfOOX3x
# DATA GOrAUAx3SnyOv/fWMvbe4MuaZeLGrX6me3XNLHI4DELWP71jl9iw7AKcXet7GbvWTPOff8dQjmyu/EUbBQTUUZi9noeqyXqMya1q
# DATA YVvr6/SomLGIxpi4ejd7TQYitp38GqkUm6JKISzGTKRC1qmVEeYNwAANAEMTmuPQkrLDWkjxngIx1KotKlDdYPSlR+1noAQDGoAH
# DATA XPUcvnQPlD+olEutj0HqYFfRYl+JpVPIlNUdc/1wodeJJaMVl0B0UPuJpV2yHD1CxFa4JFaVRXhTBDNxXNzaaakIIpaXan6o01zY
# DATA 3VPtLDlF9cCD47jMJ59y8+zW3fNdfjAU1TUDCacscavDTqCJDIYCgFpbWIBJtmSFSwoIV34inIk1X3oTczblYnXKAdPfxvKcHcno
# DATA 74EYgH6EmV6aCGpdBvdARy0lY9oKOam06BbY2h93OfoJJZLpzJKi8xAJRQf8GesFctuwG2K+BeFTt90uYClhFtBQx6AmozqJ38WA
# DATA QJIaYYiLRq7dmjl8eudScN/GFBqiRjF87Lti0VWNvpZf5RjotjRDcsiVSLwvJfle+TnipcS30OahxLCX4cnkGBWIcFVp4wmwtbH6
# DATA cE33zU+/SjuuVFUirg34hMbNjNlEfwgumOYyrVxck6ZyQX1vhndCRzaap6QvYZngFBwKYIA6vUHNePN+/Yfrjx8+xDsgF8j1R/mm
# DATA 1M+QCPH60uJiWAbPWNarG482H9Z3cOe3l3Y+etDQMlKe0JnSZ4yjupyE0zswmWCYnDhAnmACpg+RDJcX36UIcinBCtf7xmad13tQ
# DATA 4GDOZIB6NAN4QDnWmGVtOfH0mZlq9TD2T+CglQIygrrBu4tu4hrMB9Ai7Sb3k9T19vrxgdc9nTuLU3Yh9tC0MalhbYqxt5cwOrp9
# DATA WIEmNPVKulM0MiYhOE9Q6QY1+gQH+DwdIQZFdCrQAD39blu0EODM9sbDpwkkJ2atBUDPAAVMuv3TSphbpqlDUg/86TdzWVnSBTeL
# DATA PAKWGDFcxtRXM91IrFXEsPXsnZJDiwzafLlsagahFrPrxC6jFdHenfw8TifjMUcewjvaLDhjiGgxrdigLnl+nnNexu0novPo5lBV
# DATA L7FrOTvXqCZptxt+0D/IKlwz8ZALwmbIWDQo56bZb1+eeyDZlBsqRwbmhx61kZ0ZEzm2WoXeYNANBeXidYwTZbgDcpWWjtauDZdx
# DATA QBGwvOSDkFuAOS5IDgzozYDcEhTdXYRt3U4HZ1vUVkBMKRgbEi6M++v3iplasaDALvOQQcVC1FrbSNEy2eOXubtZw2xRXaBR/umG
# DATA 5/IZ+gxgWaVovhUOcNVVzdxirv8hni+tDU1p6aWvg3/2pjstdOUvGSdxHUuBjial1KP55bXOKWqXaew1bMiepsu1NBQvpc+8pKU9
# DATA q4GpjZuGLnipDijHJpp1cOeRs+0y7HxVgfvEev3d+pZT0avRxqCrMHVR0PjJUHS03Qd+nJwcHPT2e+jYBXF9MkYRQrRA6wCj0hYH
# DATA uKNegqA2Xii6CdRlcjxGV1B4lBJmoZqfhzGxWzBdDXCBMlAui9UyXuHSm6kh4C+P7JWN8JXzzJBSbobSXXm+0oEppEiXrq9a2+76
# DATA szLrCffpUor4VEnk21G/p6m6PZV82AGmlKqGn6qz/3ZU86ZW/i9FBZ9Lxr1KhfwU5yUIOLcemkkNn0nAV6V8N/Tul9G4u3rrtB39
# DATA pf3OcmGTZ+ise4ODYUgzz2GlWXDhOhKJEIByl5EczajnhvumCSGkXZ9CcsUrUZxjK1h7Pp2Er1hx3grb6A21JlHZYTWnOg41TVrF
# DATA zkPW7RDzZbU6tsbeldANDEi/Zox0eP+mKDU3a7QBIrCxscPxOBYX1U+wIPZ3G/esfdLEIcAg5tba+tsbrbfFAufygLKLqfEkgQLq
# DATA 6ztb75klIGE7DlzONNGeDpOkczjMzXT+t9ennYPBID7dczNXxMW/6cQ9lNvn4xe/wrxcH8JPy4Mh5VwkUwLWMmAmcimeSbktBABo
# DATA X1mGpTu6clV4EyMKaxBVmCfkZ6rGGmmZ1dX4PbTXfjdNVa1BBrQpEekn5Wn0TO9omIAG8QK1QMJISModml4PFw7mOVK0Htz4oUxM
# DATA o6fpTH09r3JimzNZ4LkK8RCv8L3wAj7fHdxQIQDp7QhllTY2Jq9D0ff0UShYb3EmVx+5MOGAtFVfuf9ePEtTZjqWXeJ4ZjnYMxWo
# DATA ydGs8pWanr1LOjqZIA2B2pFNeVE2IBSoO9NORpeu/tXoHmmVoT5KsYu4+MftUzhuYcaldjToAm78iLLE6DxLlbmp2llFzzygtTBd
# DATA SRWNfEqSgRJ2sbh0NvgNced/1szYyrEGWeWqkKsT8sx9evHli19HtJPKVlM6mHx8V59g9tpCsioZW5dhxZQAj2FubBoHvy22nErP
# DATA 7nKFJRSe9pkImrE5Wo/Wth+t7Ky+E7/MLHNiJZjkf734nZ8t9TPMlArp9H5JKQTjKZM69biWx+Q5TdRzzK7ZQl646FSdD9UbyHbi
# DATA O/1kpyIqTi3ezZ7j5H8w0ui4DpvT0+lk+xeELQN2ohEIiTNzFAVbfZ4iLl/CsJOpjfpGjeCvIkoaHz0IQwaCCCPUsHeivVOKMR0N
# DATA e4NJJdoUgwCBxNEmKloWBt0JHLIDpbKyAaJThyU834g6ov3hCPKaKUVnp9c+HAyTSW8fVJiTIe0v+zIt+qVM9in2+JYJYZ9fDWos
# DATA h6mmr0vzIo/8ybeZayYcDr0p5QqvT+FpX6UyNpm0bO4q6dmjZVRc06RgAP72e9s79UetzZXVH0DGFOnZJA6Cm4934qyeBvOmGmtg
# DATA FXeeTXsZDDpEAI6R/vU7WTXh+E/L2GpsUzJhK596gwqrS6n3eODcgDcnEfrl/ENySVBwnJKK9+NeIgbh0Ab/8VRKqU+rHDCD3rNt
# DATA xF8smDkuKztHlBLx8FHv2dqgZCXArOBLyKvoVZkeAIEBWhN8NTGVM6ANBGsPrzjXxUXsBgOKBi9F7U6H13tyMhKtwkgQ9WIx8A6g
# DATA t/DptHDHs0kGylbwUaLtBYy557bQkHD+0EI4rWjRzDtA7PBYlCmKYVWnZ161FiEhEoz6pzKWTCyBEmKIOW/tDTunNq4GPqROnAF7
# DATA RHfQaUlcwQI8lfYQgSkW4lWC0CwDIIbMiCkBFQNKykABFsRiCSEWEW0hzlv1w+7gcCIlbjBmQb9df1N8Xb+dhHr/FA3TJGJgGdaQ
# DATA H+HkpdGfGRifTVQmHIAWzwi3IQ/yfMgUjbACIJq2x90WowVga7i3jI9gghITRIL45x4CEuPJB2soplt2cd9Dyru9eAsELGneit/e
# DATA 2Lq3dv9+fT0+z6HilacLmY0UfDQf1HfI2xbvkJoZ8sWSHBFn28N1w5YB04zGjX3hwiGyOeqndAQJCD6FeAGU3BTav5DqZ5vVGqXF
# DATA hqLJCuuU2bzalh52Uxsq0RlT2kNvNiW800I2LjjhJ8LpcPmbiyBLH1OsHtHP6dvi5YeRCI6jeWdvDYWSv2TtljsyRcFeivYDkcc5
# DATA W7a5sf2yTesjR1YUZjChFiRw9Dl3o5lJYlweYUurME+Lt+2M24PkoDsu12Fzo1hBVr/x24IyKr1EMMfeRKvmFqPvwamloJ9BlaUN
# DATA kntlxMw4nwYCIs0e7jsI++m0pZjpjmGIsFCyRITD8ZkwXugr4AKBeCcYF8+4ZFvdJz1UL5x/20s2RJjY0pckTlx8C+19iqf866TK
# DATA 5Tt3/4qIEmYsgOGgQ8O+CdrUnJrj/6FBDdmWJonRVqyQvKTb1cxP9suX2htSiZzEwmvy/s9A3rYa91sibJOmPdvMVdBxukxtHQ5u
# DATA W4cDMN29vfF4/b57OPhG1aJWg75LHjxKAQTLyfQtJX3PbbFPZamRdJ8uoUty59EYi86wJeRBgIezzpjmfeAJ4QdIrSIdc2iafK95
# DATA eEohAhqvKKg+JGHjehgL0Hk5ZO107+PPwvSwZcYU3N5Y/UHdpHKzPMtjFD1uTOXTRCqgyEWnJNUwhLmOD1WDxUqg67umYwIrqvBP
# DATA 62CIyYIwwWoP/OE5uSbQUasFUkyrFcusx+MEHTnE+sPvlZXx4QnAGG7iHZVpCyykLSED7bdaReNNyE/WavMrBe3iiM6bm6gBZ6Bh
# DATA /CXOZ8PRZEG5bErLTbAwc6fdPxoCsnGNQI5RPNROkw6yAcKky6BTMRRliYSJz8rQkmZmN2QcZOZDpDwvvpl2v9/e6/Yz7qOZLbsK
# DATA 8AZNLwDVphn3Gb034wnGpeRGcDArP4t/4Gmpf4JQVdxMuyc9trEuuuiS2+jmW38GZ/GtE8p3Q24ltLYVbDXkCgFa0UkVREUVOxRW
# DATA xwHNpZk38C0yb+BXMWD8DWeHv+NM8HccdYmOHq6XKMjEmQTgfbcqDn7C7zzS/ItHNbsSjzotSDcbwtWtOlcFvCJ0sYitqcsqVtBh
# DATA VQ5bdmHmGssoUeNP4EX82evouQmh0pNe2i2qOPc315/rz/Xn+nP9uf5cf64/15/rz/Xn+nP9uf5cf64/15/rz/Xn+nP9uf5cf64/
# DATA 15/rz/Xn+nP9uf5cf64/15/rz/Xn+nP9uf64n/8NhZD9WwCgDwA=
# END_REMNACUST_HELPERS_V1
REMNACUST_INSTALLER_PAYLOAD_V1
if [[ $EUID == 0 ]]; then
    bash "$directory/installer.sh" "$@"
else
    sudo bash "$directory/installer.sh" "$@"
fi
