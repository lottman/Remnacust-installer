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
HELPER_BUNDLE_SHA256='ab010cc9d3de7714f29d2350b5fb215b9aa14498632df7d2881b301acab90634'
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
# DATA r/nmXaLCRrsBWvKad+d97w//PsT+Nwr4v8H9333QzvL2f+sP9v+/df3fz7BWRDD11aGLuSS8SflfLB2UTCZLUjjqfjoaUY00pic/
# DATA TPEewfvq/vL1nOpbPJ9PU/Xl8mfJTH3Gi27GyVB9TdLfvTjw1XKRjHV94GCOfgr9NZ7M7O9cMhjzE453dk/x1osyh1nFe350dLp3
# DATA jMkZlW+m3/eP914c7uy+Ojm9+GLv4OXe8cnFl61voNne4TNq830fPl2sarVzuPvF0THdaE6uWjwhNh+uVT+d1P6cW1589urw2cHe
# DATA xckXO8Bltyv2LSCVH6zVvOf7B3snmI5SyW/wCud5iqqK32y3RN5pXvaboyXYlxdXjMWG72hDlm6PHKtPOVGiW1q2t3Lh25aXM1BO
# DATA zS1AOLNGXq0CFp5qbYzQUuIowd8d65gmZAlovtOyYJToCYkB53y3TCn8Xfxk+FF7rCo178XOTy6Od77C0vJ9t4gGPcIFh2ft3KPc
# DATA ybKoiout6hpiZe4oDgGOqlMRQyJD9FxdcTLky03qROC6TJ3cVmJ1Ku/Ktm3IEV9qgBnV6rJceV+E98XrWN22vOWtLEpXoVpT6j/V
# DATA T7fWrdMP+P2ssX5u/1T7uPZpRcVI7z3jIPcXCPMSqHRxJszXv8AbEmJ1nYckamLYZ0FXR1Yr6+oQDeVejBI+IrZYzmDzYo1xDK1g
# DATA hFdKL2I9oiQDdGA9R64cU21xnaKad1/1AXV200CjSnc2KrprZx0ZBryTJuGjY3P7Fbz1F3E9TNNx1XQKv1oz0aWygVRo0wk6WSJs
# DATA 2wTGj9Uq8g4NMaWpyjyy5v/Ib923GM/0zXyyHKM0XcRzc0ZJeC0WHZk6YTb6Wpf2vpwnl6nK4Pmyh9y2EU8jzt4BtvxgjvG+uZ2p
# DATA DEK1UCQOk6k8PNtax1M92P85g4TPy0ooI1hVfGhnFaHIeLZzuuNXpIKivTHw4e7O7hd7vi0HaIOo7532He0F7LdWe8zJ+lfT+M2M
# DATA 7w1xZunLVUVmPXBeLLJ0pRwmAsosvHetX8iFjEbHkLGCaQgKhMuPeDnneHn4rMpsyP+E+ZHQp4LYoVF5OwehRcq1s6YsSXW4Vlmr
# DATA nbXONVuk4lCa3emElnsGAIEC3ZSL6TWCt1kB7tzv4mcYrm7vKlMnOVDVUybBm2SynGwrJm845IMFN/NHy4v4/4KxTacdsGIY5qQs
# DATA x8GcajqYM/7WoXOkRh4gncG6V4D4an6QYbM4mJix6Aq8bfmZTiFUZSbQZ8uhHRIOwBXk+SPgpVpnizT1x5hp41JJXtbp6xa4TkZ1
# DATA HliXLODw+AOM3mkP+huPwZV0VBhfZmydc8Oe9XHnWMQk7om3FTZi6Q5tETZ1rOJvwnAVXavjjq4rhVfP1FvnD+6rV9NsOZtRNqra
# DATA UQruSu1fX8IydGom599e1pZD5Wi3ajQHWR80JAstunDcrfbCHTPWnZI9VukpeqoqT8l+w7UlhVufKuSSKOpop3xDGrsfzLxcYSuq
# DATA UvPcVDmlAvCpnELaWDkScfXMCdH1c1hj+Gl2+5eg4df+UpTOv2SN8xtQOWtydPQR4tDBLgJFNXMKstbCIher0EhElJHaIptD7wDy
# DATA LfEOeJgusAdTPeZD4VY5sy7cmJxU5Y4ZFszJzuTc4ULB1fR/6DuNkA4Uw/5AOLBQntkN2XLiDu/ogEwAqm4HUphYCY/gY0xbq7go
# DATA bgVLFnGleEkoA7ZWl7JkUjbRkYNvcfW3WITR6XldnYlP6+giZ3S2XA7wvC03e+SyMUl7LFbpsc8AORxeb+M7ZWnIfXVVURJpEnbl
# DATA ImHfTi+64i9bLSQpsE6Rq2YQf+YWeQWBmpfxq/v5gOtwQTw5DMGPUi6ihvug4ogYYTUfbWuBozFx/3nmorbHF4uvYD1Oz0UWpC+/
# DATA tMUxteYjK7VCvXm5/xIhd+ndQm6hTXmlqNUkr65mnOB9pYA766LTFcSvr9srkA2wL3OeQ6Z+D5GZ4tH6pZLk20IHuImsV2ATKF9U
# DATA nTWWWt3eoFZTGr2WL44hpRANDCvqn5kj3bKSuEc//lhmrmDYwjHuisuvzyG6oDvH7yRlmtPrabGrFq2ota7l26sqcH0EVbT+yTCO
# DATA opzWbynVObtRzoznbMd8Bb57jMg66K9gI9gWnRjDOGhEDr4K33OJ5tbZYOu8xCB0jEDaBqtNPkc5UsOIciFfkfn3VxVXXS10FO5K
# DATA pM/PEjmJz57axrDfFatIhqxrcrXydck+QAdu43P4Dx5fpn2fDn+6naSNz3Cd94+q3Het1HIAksoZDsr1lTccRHN/hMzbc6eZFcSe
# DATA UgHlzDLNQlzDbOiUTAKH59MF25X5FptBkoFtYJkghskVpCoOAhXLj9UCG5QHpCt2HuJqpzAHEFe3+UXMco4I7pREJHdf6nLgZ2A2
# DATA SqVf/WJDSvdqL6N5okQvYw9rjDypmHEauvLIN9/kf36cBwKvGS+QqOCxkj/pgsLFGuHcQnn8hnz1NDNuUmPKUjd03Fxos25btKpZ
# DATA OqsqPldbxd31aw6bV1c1FZ9rlWoaxfMymRIGIKTsangPiZR0uZgt6dyAIczaAzTM7yjSvVlBuaUyQE44PiQK8l6t6Sjlg0YEzGkw
# DATA 34dfqkV9DhsSvdX5I0KoPmLEwt92tIW6D4Kg24U/ZcdyMLuflhzfr9sIcqWLxbc1p+PfqsTI0Cqbx1lWZbzhBiaVGysqEFTbTV1R
# DATA W4QGCwpdtQ0X9SH77EHXHfXyoVYNveTn7DEB8xOORLHnkAqiYOOGTF25vrSLLf+miDgjpvBGXkblWQL0/WaL/otcu9k8V92w/UIP
# DATA 8AhUML2M0TtuS7I6vuDWk7SkOXSkoMAgmtLTuH45R7nETqH29l5a5a3Wjmpl2plbFnTBCu2hfKI/NdCBwAU2WH+paXZCsTuxf5y3
# DATA KyUanCKTnAGj3Smo7+qevtw7Ptk/OlQDc2WPBvtEH+Pqk16lkBhHM9RvJWaFlos5o86y5j7IhHMxwXcHPcaIewwrtN3E9lNFIniz
# DATA NlXaUOeZnCqgKxbYIRwiQ1NWxVn17xpT5HASxMj6PZZMbHtXuyIxn8Z4I7dUp3m35NZKU9eteawLDQs+3lYKHWgmLrbelsPb7+4V
# DATA QI7rq3Z3Z228qnXbA06yTu9giFHd64TsZ7rYbutL3RXPk3LIBReAWv9Huvgtd4HuWXv7LZuET21bBpD17H7WUXNeIzjVjZDUWm0R
# DATA 9heI7LhgtshSTPlsDK8S38IK/qTI2zI2VecaTY8wf+lGNi5zNK8aqKw73ijO/M2bZpMjXabNijpAjxSB5qSaujhJ98sm8D1Xf4mm
# DATA BPZxryen+5SBa7oBxFnr7j1UGKdwAtw0LgvprKy/+Gg0XMbTWF124+VuXS36HPRB6nvdDar8pOtpUGcA9bk/+zBgyRlALsH1ElSs
# DATA eH7NhbaiADNCIgvohi+V4nxKHMlgl97KVTdUDzPXmyQp4Q576ksOA13BAPCCrgtLNaIimguTw2RIpFFSvii/1lXbJ3h//TjR91aT
# DATA Qoy5RgFxGCoHppKQkDLxM4blR8mb7UpDDLx1jIIk821rA9VWU9bv6MzRNccNnCKPHCak+PZj3tNOnG7Xba+bmmr/asvdWzohzfTZ
# DATA e9VDedEOoU0hTbR7YvxQelMzPWlQZppyGr2lb429vZ/sn8CWkG8gwvdevDz9+u6eEiuFJ9/3d6Z015IV/Mbrm2bL4TjJrmgbZCjr
# DATA zR5Q94teJVlJd7N5GoKVgofxqXzIArZMvASmwFf6+Sq4pBI7sPiDpOmVzf53YUb3MySgFHXcvYQ3cT0Uwn3ZBdH/uqyqtD4GTl7T
# DATA 4eoCCU6zPJrME7m9wtyj8pHNSazfFXL1m0jPTmUZs/0fjXPxoSjvHpAGslDJtCupBMPJkY35ZDGPrc1k+xpc1WOlJ0OIhDa887rj
# DATA wbXTlOgFHa4H07L2eyk8kM4UrdmlA9A6oHpqGCOo1LXe9UDBgHwNg3sbE5Ye3VqCv49ujjT1YfDwghSbP1DaQFUz0IikahGEQEOW
# DATA ZG3pugOiRo/LX2WcW+86xnyhE7vgAZcsUFovNZU0IctA01UPWF/lL5ZGzCCxWlx7uBAG0+b/IkcM8qm3333+f6vVK57/b7X6f8j/
# DATA /y7+ra2tHcdYocrPljO6sCaOrMrInMMttawDdApgQmgEjUNUNkbLsX037T3p/pSu/wFJ+suh6DP6l1v9EX2unne89/LoZP/06Hif
# DATA Mt35PJKUgEF/w+VVOG8k6ZNxuliASf/EXGCry8QUfspf27S6j2JlGae/ksf5vscpaGBlUOUflNziwp1xmZv756oq4RR/yQ9Dv0PP
# DATA dx7fuEhItfB5tVjMsq0nTy5BF1kO0SuuhzvOTeLOmawB81FdMBx33v6Lnc+x/mDuHIT4kbbOmuubwfqIk39q3rO9nWcH+4eYA08x
# DATA XBVomaVZQtWU9K0JJvuv8scV51q5QjTYXHYt+dJ/XKHgryqEnm81l2ZbupkCA3ZYML7AktxV3lKYTp4uKOOieNOLLuFj3WtEryG4
# DATA /L4VTtBp2hgFwodcMHI/4psa83EHhVcr+mC6IDXU6pHvLmA4H7gJx7lxtWoBcgyLcBpcZqaC6CeF58/ImjZNvOI9itYbj7yeIZ1f
# DATA UuDLXCvR4E7kIkur9vANek/PYApSrG3k3jfIxR5tWqIadTYLOtOLWCjIir52ubzB6cJR7nk78gzMnY+yFa3Oa+f2ggLg+WLLl5dU
# DATA 9E1GStgpnQfemiUd5OLNYO5ZvMv5U0hGoOmAZilZTTgSXRlszcoPxlnK1E4WaCYuMfg9CbI4a+R63blOwR4MstfY8zMqPoieG+4A
# DATA z57Re9CR/1PMUObfI+w4Ho/czspXsHRunEDv4kOelmDvvKS4lqpgaW0cTK3HkzBJuGigmEN3M175XKvZnrGxjv0pytpacQNo6dqX
# DATA 3fq5Ep4z8+XcjabxS+oID6G9+jEqwXUS0xesCudy+1Dr5VsfOk2EUzNc51Zy/es6SenGJIXpYpygal2Co7r64bbfzDtyT7m0pXIZ
# DATA ENMT7RQ0jSCiJBpQ7kF7j8xdMuT42La0hsZ8Oa2eSUFLLNKH0zuvcwqYOHXDYLbAC6BluvwjRkrURwZlewLqfqdZN4DXnCwUNWK2
# DATA iKA15eF0H5+II1QPSwJrDM/QQRVHmZ7zOJkkCzc308owz48NIFkryEvitpFVHyLfB9uIc0fVzXt83xZfMuqEZqUZR2bNdG6TeBzx
# DATA USi8jQDe3OL3OeYrY2EtwguWWsqkT6h8vZBeRdVZDLiwoi5k7qRIqaVmWVS4fO5yni7p/gQ1MxjCvvJPvajvzpaxwXTEvMf8BTJv
# DATA 3zaI9u4wsfhj6twFx1kR3bt74WHVKr3INT6lrO7rOJ4JcHj5ATBTtW/oN0uXyW8ixGy7WcCFg2JFnNaQlm0tCY2Ze1SB/M7WC07c
# DATA 8L5Mbt0fM8AH8xNeyn0EVlV11QVykoR9hPZtsfmV49RPVXbcTofWsKy+xNe9R9pOQ0chXaYa4UE91qcmouVXatYF6pqTIwC4rlsP
# DATA Qh7lwNakqAYwNKl7dzkzpduVHTcskUGF3sflu01VOl0A5wxze89leNaQdJgPbfb7WJzOUxNjEuc+TJdTsjQdT6Q0cPTeko1thre0
# DATA YD5sjPfNgSC8B6W8mVfiU+kY25JTNHL04bqjE04/WLFXfuP8rv7Rtt70W2UlOY+1zBQUAePBzRNtrRaO7IndBrsZWX88n7ve3iG0
# DATA e31vONI1A0q4+IOXoH/f1+JtBO8jytYxIsG2TBSPY7RpnwJP8akIb12xwxkQIaUOSu16V9crrO58QnV49dLUcjobL+kn237rcUFK
# DATA S4840R/LwpayPKymmDWRWYfpcszX56ETfnyrFNtksWpxuL9RZRcXFUB+K7Df2d4ZbSoLMTzV1YPp1nTFYHOUUql9G9f6BxfhtU2i
# DATA Dynoy7IH45p8FdO2slxXtEdWa5XnZQXYel3ZkA/4spWkdsviiktY3dVGX0hm/6/nHNZFGn6PYzxQ/6U9aHVc/29z0Bu0/uD//Y78
# DATA v19KVFXnAwrnkIu82Okqtj8qLGChM4O7z9+bq9tyr/u37r8EO+wlmNxvVniDLd+v1Gux60/wQWdSW+UsF3sdtvNlKKzEaL53jTTd
# DATA +w8yU2LS1XL6mnxvC+CJ42AyjIIt54iCZe3VsEZGPkLLEClFkPpzjxzx85IKGSrkzaGqRXAJ/CgD20cpP3J5M83HRMmsdHZLy6cG
# DATA T1RhFr4MpKjoj2FxS9/T/HGdnRSru7CyWeVqTU4y5IoAdILAeSyUx89hjvepk+/+y7tfcm1vVcj7H+DPb9///P1fv/tnocz1d795
# DATA 9/d4hf27f8JC4LqSh8CfWQf9cldQy+Wf9pk680zOpz6izPzdgzOgWuMyAyo9jgXIf/PADChxmrTTt8FZhdK6z7f8gIg0QAJl0uA5
# DATA 8WdzkVAgS0FXcPJNQssZLjAoB+aqPksISk701EJcMT1olqDjDWnmjPHh3lOOo/DP5IwQ3Dk+TA7YEmz6NDhdKJNM7SzodG63xBsd
# DATA koXVUH548Czgu/9L4ZXruRPWf/P+b4iksJI7fMLy7+//hmrCv/9P8Pgfqfz8P8NL/8JHBksK6AuxWCDSMQS0BIC5qTtlmYCCSdTv
# DATA IuEE8wl8uHsQ5v+Ched/g0T+7u+BahCW33BZfCxLD5RiFabHevfv/hmm8nP4/rcr4SWSAQjrJrJAsJ/l4D4vzwiT685GVmDprR7l
# DATA bv0tbOK7dbBHlm/W32KHdw3g3I3Ln1Vy6Vgz5cIY3RPEsnreestQ6rp/52owHqZSsGJM2IAuzqMlUCeTrIdsTDjnex+TZWlzI1gI
# DATA WIZfvfuX939Xsot/UamVnbtacef6I9HxxxINq/DV7PkT8WZ6+sJNdmB86NSY0f7i3T/Cl1++/2sf/+AHIDOY3b086/HHXlyITRUA
# DATA vC2tvAKAigWu7IQ+qkjYB88attTf+bTXfk0T5dsh+GeY+8/f/Qv83y/+B3tv291Wdp0J5jN/xZXcKxdXBUCkpFKVoUJVsyRWFWOJ
# DATA 1JCUq8oUggGJSxEuEEBwAVE0zbWcOJl0VjydpGc+9JpZPT1ZM19nLafiShzbZf8F6S/ML5mzX845+7zcC5BSlXs6cadLxL3nnvez
# DATA 9z775dlLrDWSYkzugvQb+0YumZrX2BsluHrieYhYS8+Jpu9ft/YLdQBuMvssbvbHpyOg6DfxSNwMDgN+TjNzMB2fqitRV3/SnU+H
# DATA TE6pC2+ZUyK+IumEyunZBwKD81wWkL0cIUaO+AsmxD95+U/q7797+XWiZvgrTD/yC8wCAjvxNy9/mXw8mH0yP/ADuMv1lGIMFOOK
# DATA iFyZRHDAIvv0GhEcNJjajRu3r3ReeDPAAH5SsUlYBNQCiQ5XUWt6OAvFPiehD5C8rOVLfBUy44rIb2WcWiv4UWSU/xUZ4i94kSin
# DATA CudASdRC0RlRZybBWhU9TKhWN5RCd3dfil4d34hKrKldwpn24TenwOUDBgnfaoE8tK9loQ6OXUtOIJzwxkXW0HHW4/zGDXzpRMVw
# DATA R4xUghlYUfAw77Qg4sXDyL6rwsR6Uzh0Lb3zokcSmsAt2XI3qAa2QIsWZ4eq0T9MAXljDNE0TrkV1UstPlVb0E3oovjGGQGhMNDk
# DATA OS86nB/UfDYumFygNJBW7q2/DUUYRV/lmXFoBclmqjhIcbAfKeXPTwU2GY5qgTuAI3XymBy5c6laQO8WVBNKpZFR/yfs9Z+qgfwN
# DATA iA9KvgtFT/XoS0VWfop86JfelID4qr569ZfiKMJD52qE9MbALg6OzrocJ8tAY3LPDCJXazGqZVBMdj9Zb6hCMbonBO8v1UoSaVdE
# DATA Pi0LXKYOptOWkh/fcJg9Wi/Q52J+UjuhWHeTmVWUe7eMF5Tv4pdfRgevxg1r9R9QrvhNApm2gGSqB799+S9CbgAaVTh2ziUD+lk0
# DATA d3QqNREZH7JKcDQfFN3eQTEezmfsjJ42m+gehW8B6LIoieXXPLRmIAQwLEDgBGhQgeUFMHWhQSFS7Q41Xyx+/g63/8+S6MR+lUbH
# DATA pUdQLNU08LYvgYlB/jF1lP4KMqDRcbpU49gi6Ky9GHewz5ETRQyaIDU6CS9PK4sz+uvxNNzlwccatiHqh1A+84poOBUtEG51Wcec
# DATA XOOOhudOlw71QAWAMPruYqrQPpMcup51Opc4fEhgjJwC1PAXwBxe/iMcNEFBDc39Gm40eCy1CFN6oSEGh9SxDGdCDMym0w7WVFYU
# DATA XdeSeq6+vHyf+XM16n8kBvvqf1J//3LBSltIJ9FliaKhnSrFrcBTv+oQManmFFxF39UWr/F/hmWFO5la1j8nzQwd2itwGxyblKGE
# DATA 3tOGKBNzdNkn25Rr/C/YeyUP/U5yf6gktsGhNYKCBrtAFzpqi5nsPesM0XdKGZme1cMk6g6H41PSAfoTV9dTaW77HeOTyq6ra50L
# DATA x5av+25PpHmEGw69FfiiwC0v4c6EWRn/EU/bP8PpKjt6WlADT4i20/JKsC7nvghN7hTrjvCppIRxYd5tFyyh46HRT/UZuogva9F7
# DATA nvdrpNx3V/T69ev3oUe4Nuqcz3tDpPR9vqewl/xI2zZmxz3QWHB0GzkuWuoKxhOXJxjwKc71avGIQlkAj792UiiHetHDYJSiH1dg
# DATA vVipInj9b1KFcZ+CaX+rLaGRKqUOjdKFP9DPwwqcRMDffU0lg81HKk/dP2EuVNBIqiO3hIKqTGC5DEBUKSsq9Q8BM5FYcbAVuFJM
# DATA WI89LVbcqIB58hPHuy1a3O+UpaaEY6Vpa+63bqGSoJYeDMcHlAiBrj4lHjDEIJeEnfJm4rKMs72IcbqySgCOxZWuxAVM2LRajDOs
# DATA gR9cWlT7vYhpvsBC93d/CMwMrN3SxMiTW3PlIMrlkMscxQUCyiWEk283gzf53jhRtFrziCcFFZikVSTENscPL0U++ybDa2e9Z9U+
# DATA Q8Ygulx9Vsee/j5ykbvqtqqS2g9uuWGhqnPZwto39Kpp0HXAL31P2ubIJhEaZ1ok1/+AqiDTdtQvWat5xZIR/h+EDptnQT527hUc
# DATA FdOpVhwcxU+hHijV48nYyaFPIBKxWr+iOj9HO/+W20E75LrtaWW5P3FaPRmZt5jbpz8z+vSGzMVTI+KHsLsMRQp4r1830YDSmlkU
# DATA JyfJwah5MAfUlpLqi7y0Hn1T82fGXGH1xARVx/LZawibugQ0JO/QEkARZq/YJp6osKe0UQAVCb/PFnjvEjPaPSvUjWbjhbrfrV3R
# DATA 59DJZvT78P+D8O9VP//b6p3bd/7N/+9b8v/bm/ZGBR1KdaGlHFiKkUH8T8ExDqBNyKfqBmuDvRWdAsl5PJ9RWcQVUUXAZ7w3LJZP
# DATA /XY4npy9flK3wTPVefNr1pstH0muU71NhyByE/KM+wzcmMEyi/3hZziixJZDNUsd/pqP8G83hRwcZMrLMlKMcgaBVXDY8RbdRV2a
# DATA krUsGgzDxihSrYdKKdvEqLxsZ0B68A8ztiFPYDx3W2Km/0TRAB2roLg3rI6SJQ9BeZU8MuSBZF5LB61OZD3pD3rPRmMlWB+SzkPJ
# DATA zgg7MxsnxfH41GwUJHK4UVCanXNPKIAMdwzbvtXHZHnCV/VkPKHd6cQkMoAjTiHl+JJ3GZ0Ex1U/0Ddt6/7ZpExD5mUlypw/G8to
# DATA FcBb5E/Ze+RfwJDnpjrRI6NsCAuT94Q9+L/VZeFfQMMWNIQmQHBTcd3aoml9dDohDXdkY5bd/phpgiOGiJLdQI9x6/V6XWkfs/ZR
# DATA cKsgffbXvtuFuo69/J3rXAF9NlCx6gY26/YQwEJ6DfOBMHn55Cazyfu6sDlr1n24ntjYBsY5FhNErhnqY4Q0782au93NR9sPNmqE
# DATA dDzrwjvrMwsF/zBZHSu2WA5ND05t/LUiLXDzHuPdNle/ltkx/xveUn+u5lFdSene+Sv0sfkt6JB+B/ZlWBZ1Df21mtngTv6bVz8l
# DATA +zvcvv+Z/BDRYP/rV/8xdYEguzzXfFXl2XacLFJ4lLbsfgQ4UIoFaSUE/5yiXpV/Jj+G6VlbwwSNz9VdC9S6PBvqAV4xCW5CP1W/
# DATA /SQg8X61rC5VTWhxqI7AgDuFct1oBvHgHkD2HHQqwlU2V09Q21vj8nEobM4qAHvkaAxqdU10CiZxgfyIDbkKRN5Puw+3vufuJ6M7
# DATA NUV2Nj4Oi5i3DzZ3Kt7ubt/36i/VuC5PIGHbIVX6OWy6X8ktSTZysSnjjoQV/SPqJR/RqXrnHTJwlB6eSwzs79V+J+XOP+CQvkpe
# DATA /TkRNXDJrR6QOk7o/f1P7L+rJwI+UpQO7c2gQPoVePCqR+TyVhMN3F1VAoTXyi8TyN9hnDx6k8nwrOtSO/oH4rLwIu+wU31JwSKt
# DATA krwhKEeMQYc0LsjSQOX36Rx36vB8u7vzYHvr4efqrOIvtb027u9t75gHW9sfbT98uP0pg6nKSyifD1XsCE+HbdOxMtacMy+OOmoi
# DATA TaeYRHTqiX5C1KHj7PCQIGuLl6mISZKoiIhSPM3UZWnuL8lLEF19fs3uBrArgACzrxOQXiouZAjHrRZXNK69COhdbFZhygmbz761
# DATA w9UTQAgO2BZ59PvzsRLFVVSVHw6VdOm0zDE85krB/opC8wECbXfQlyDuQXRBqFcTu4kMi5QOmFQveZ+b4bqdmbTR3tBGb4TuXN4K
# DATA M4YGwzNrS+tN1PeRFaGupXUyT1QVzSilko2mcEHJzSfBIAuAg67xGACANuIz4kh00VGQY5XTW2bCXq9Uh2PdEiNZCapWr4K61TNZ
# DATA ubOY+sx5qtMlJJr/pCjkP6AEiK6Dum34XAuM4S7JpHxnbxz+GHGebSftTLMdFqJpYGqCOTQhRFCCNtV8pLFe+6mhQLkXgUTGFPNz
# DATA GXlOCWVIJb4ma0SiGBPYEH5NDtTWbIJcBV33/xEdDNGXEEVvjCUJReY69bAOzrD8VwoozSR34ZP9FPQFu/zQuKUy5nL3WF0L9S3O
# DATA xNMCqXC5jvDU5sJq7rNABsZ3+FDdswH3gu/d9BFa0Vo3KQcNPaGgI+1JDxcf96aoKmhCF9H+qKaduljRLn8zV7OgrdTwe6Iuy6fj
# DATA ad/8VjeJxSv3tzae4k+l8sQ1dSHj+BpWVIkDf0Ye8MQgfoIc4TcJLqQSRDhuCUT1V3+JJqd/Kb+AGpAxq7Ko1aDvGKunl6nOw4O9
# DATA AH/9yTwHpFf482jae3Zi06g44EJlS8F4RRonTRVgrxSNFYMBkt189LwGKllO3i0Bar7Iz/ipqToWldabqc5DZNo0/ePaB638BazI
# DATA fvJ01nkr+wD2gQ21UTVy9Ay8vtFu3vh3qSSjkC47ByV3jWsllCCQopqPPLoKLwiwDpIEmPIUMpp0W9B9oCFtsxV1ZUfD3rOijVVW
# DATA 2BO4fvhHZ0LWiZAxu8pbYQP8yoHaVZ+b1PDqYgsqcECJVsIPJOrG/xY6x6MB0tZrMB/1pbPKkQ7MQwcO/NQBuxBHm2GCEXAl0JCL
# DATA yDlqUEeDwt9LOhR8MSIcMBmGB4YuDnc8GIz6KV4OxHsNBgcl4BZKv0uSsHvfou0AZi7FtKBWExBfPTNKkTe+lWb7tzr+k9XOlcfO
# DATA ERYQQXROY7lonVNNF63pOPUlR/puPOWVFSlwlhFtj9KX/5U5CDix/wz5L4usvwKVgCJEJNh+leheJHTli3shbj0bjF44yYpov+Gw
# DATA 5CbGF7yLJ9PxizMy4tBpclhNPflCLXw7Pez1+2ep1R4aClH74L1rIjlus9HJXBJB1RGVqH0QlGU7PWjMoat4q+Ibk+GErKK0czpS
# DATA +2aMIOz04YqL6QZy8HxkickoRk14eExIDAnZlK6Nulf6LwzPgJrfF2mzXGQ43h0waxTAi2vS8npo6RxMykn2x7WnxQ3M4TBFJ4Sn
# DATA xVtZbf+P7ymKW7uXBQCowqeHxsMpOfEfxRFwAWjq6NEtRI6kv293iG7G7KDqQoEy3apwux5JWCFNtXRCRqSmAu8IoD7AM4hQS0LY
# DATA S/IqoXyNxMi+4+CCigPGfVGdQdKRnqcUT02VwCP+W9d0rmsKczq5IYKAUnNEoYKyJ/R9xG1qhFIqTyhVgVzjHLXBWJWLWIA9f8v4
# DATA CTVx00ADWdLwH154KhqcR41KCD+ycO/IHJmFoxPnnbpYfvp7EI1ARwJyzi9QDP4KJF4Udb9GZckv6MmXIBP/Dj1uvlRU6W/U09+g
# DATA 6DTNIdInJwpyT17FkWrBVZwCjlAtat68+uu0HFLRJI0FWKh6IpSLwW2DBCtj3rAMBNh422pFzZFUj/meBJWbDFli91NepyBLVaji
# DATA R4HMsHHsnqxyX7XVQQxgo48N8uNhRvsmpwXFJrD5II0a/FV+/jlC7oT0tp55wWjv3nnnnfIGMJ3AhVwR1XudH7Y/0HFMZj2YerTk
# DATA XEdWbSU+K0bbwaKYbmj0HMHzwMsDr0N1m1PGpnOcsycvliAxAj7k4HSEv626GYVAe6bOffrLASfet3sNbRa2Q3CvxQ+07s4T1pip
# DATA EDoeTjJxMAKP9SRwLb9rwx6K8IPpeIR6HZpRdfudUU75IiLXlwTr8DzBNUV9biZ+X19DYUnQo1FoEDWx4yu5NmzKHvnTr1+kwjkG
# DATA lxIlj2BZqS9w64Cu2NxSHTdQa7m7ijjaADFD3WcNPrYbyT2ChfQJtbdTT/kT+fI7yd5xrjhuMUv0roPT1JvPjsfTgTp1g+c5h8+O
# DATA 8lPo1D2+lFFOLLLeTgBWeDYeh5ljjrSRdTAq6wLqA6eDZ4gi3HaPFy6IsAWZ8FRa97qga74vU2T8wHixE/uNtQ7B/uqrXNm1kK5P
# DATA 5i6oWtRdjd73HBekKJ0RN1pb07lqpkXrduHCa9rlL9+i5TI6f7PvlO9gaAVUqw8pWLawV0DQGQXTPDSIv0Q/LIZuygeJoCIVw/yh
# DATA 2vUNDKW2ej5+jAIgA17yI3U4vJBoW4k9QXUO0hBnCpo7SuucMk73UlMc8FiE48iTToNBzRQPBMaYtB33BuxYJkItXK85domoQVE9
# DATA VvaaTG+kNqBEQ2YOlCw0nYyH7NOIz9QCNNCbY85Osg68rNQg6tiOCHbnPqe518q1enJDaAzBwDM4RBcKRvlx36P7+a4mk1ig47WJ
# DATA pDMkvzKMgcYq6W3HKD4R09EEqVRQcQ1QqFXx2iEPYuxxwYRWET4VoBi6nX3tt34wHg9rEvGQ/6ZB785oFQzh4LRxerZhq6BQg8S7
# DATA lejm8bMWOiMpeSafwB812kbSIq0D7I1N2v2AXvv7fMpdaJnB2AEXPOLiQsga0EkghixAw0+LOKupK+0N3tYf+WKgJ80g7w9OFsgA
# DATA Vs5Z+hMmCQ1uu3l2MkzD/tUqKsDkpc3ZCzgM5EqB40Z3b79EFmROrvDTiYwj8DmA6TR6gxwcrULDk9YJuyaoOjhVdU9yxSv1A/AJ
# DATA QRlV/gamwr8HI4S6lY/I5VJximl+2hsOGW38Bn87HI8nB73DL2R9oL/uTnOaRcdoa3TXVtwhB76afmNTUZ5NMCpVtm1YCRwqYDo1
# DATA SgDsFOJrqraAXGsvb5j5P9QFzdcCyYuYuWSZtuAah+pqVQo02C6kCPik0JUM4B/+2rpS2XVx7gboBxDpOqZos58YyxNMNNBnLeog
# DATA sR+O5/2jYQ/RSdNnh0AIsiVdw35BoF2owwdcKAP29ls0Af9Dsvdwt2RQaqnH074xwLAlcwljqTU86a259JTYL8yMQKaFYpb30B4H
# DATA N4N+b6i+fL0Z+An5FYHl4k/hlg7XeH/82mnKdMk1l0Gfd9W7Rzq6wvTTjL/mnCczPucwZZXzge0i0pEY+OJx/+9o3f85gUXhiD/Z
# DATA 23u8C1A48EcDx/8LtLwhzIm00fzcQ9TRmwOM/79AJ6ufmVii8skrgeCDsS65vMutLmhLvmQb1ddVa/tlaIf6+au/8LuNdjoklYKe
# DATA wc+aIatmY9MPXw8Q2SGPKYvenTu3WQR4Me2dRRuRtJpkcfl7QVObVJhbe9c2pwGZ7U5sl25kMlOIdcAl80vrNcO28BM9jN2Nhx/t
# DATA 7m2sP+zijus+3t7Z09IaVym7QWcs0mIt7LSed/tA5v1wXnnj1mdNy27ecD5Ri77DRbSU5pzRyo6GRxpdVP22lzsWXgvCnIgh+ZBH
# DATA x9mUZP/uTQa4EiB/2x1ct/vswsfBwOrQunV7Ofeh/0rG3ld/naw/3qw7JwuAgRgp6OfJZ6rJwLnMYgOxc5nrJRLbGjAjVXsKb/cw
# DATA iGVNRNR/O3+xSi+se8I/M5qTcE4wlPDXkroyJST6uuvxAB6guztgaO+uXmoAtv/qw2X6GKXyJua6OO5NySKzwI+J3RhjPkkoqzl3
# DATA pIgbCdRKvjQ+GRHZ0DGO2BfS/fL6Ci9K21u9FThwYIH3lb3k2QG00FZKB2M8hMmoGV8Ox13Djp7kWkZytE4bS/iDGd/66FSueFFk
# DATA 1qlETICs9MkUU2jsp2rs+6udy/UlaE3OMqzVAxpmWBevJHm0AOHikpkbT6Am05XXK+akaoBCAqAFcqdlP/yi40xGdaeMmLVYzvjP
# DATA Fgktbuip9GlqJi//HkWPv0Tvy5+DbforLE5h5OQwpv1tAEn3a/yUnrPg+nN++CsDLUdT4l251EO0gcBLWqZUz4K9p7XNbLh3FiOc
# DATA O2J7LAQ9nKL/B6PO/0xODfkmI46cddYn/yDBAoDYzyfCs48ekHMhn7iGAyC8INc9fQ+J6wfTGl6LV8fvgK8yxTMVMhGEup2jJgZv
# DATA /RQBgADmWtOIVKwlbzipmjr1RP0X3P9p+7fsXd3VupBGuZWcX2D6S7hNmZ+kYGkl+6BcnBwD9HhL/UHaAESLpYFwt+hHdiGwzSsu
# DATA yK5gUYtfw+K3EZk8iCUYK+z6InG1qOu5Hi4QM8mIZn0T8hczp2Uhmes4lQVVDI5iY7jW9uuOSWtQzJkYL6galUVQxUe8AqlnqAxb
# DATA Fio7twMXgeEk6I3qYkVvynqkwf7h0w+xY+2gahIY16FjbXcnkF/D0ZH6GywyfGVwucK1OGXn1FKhzIArdG4677BlfdrSaGJb6eKp
# DATA YZSEVtpVRatj5ZUQWKieVlqVZbccND9W6QzvQzGykno27H3GtGLdbtQiYKYy4wwRXLkOIAzb1EnWXkAZPD8N8oOpBrin0Sy6blC9
# DATA fA0vtWzajWYwpOpJVxCCo2leHNc0xITpfd2X0eoV1lN/rQyACzlQd4nOtl19op7ueJU4OjiSptuR1wJDEFMILN9D+yV6GyKa8GDU
# DATA LPIZZ/+ppZw3iqweLswV+j5FXBUpeyo4qOGFc64tCsYZ0TWPYwnHPE7fmBTA4NVKbrCpac4RC2RCMG5X7ZGbz3vTm8PBgcV7v6kE
# DATA hXT5wKT/y2hVjBBAQO0/o7iTf6BgUINKU+qut/dwV0lP/0WqbUhY+grvXFIO+1K7HKv//kcJD4lzrO0Y5+SL2WJHTNA4ke8lcVl7
# DATA JtVpP8ynkA5YleH5b5VODbJ37YfJFwsBowpGt+HgR3m/a7bLPm+C6gWt9lfxBkNsETeASOp7U1Nd3pDOmIP9stqRw41sp4vqLkW2
# DATA d9UYAXdN7M2OyLkM0UJiopyKwwk1Q3fPS8luVrTLzf8BGhFu0kJN8QOD08RevEZxqXcQz6sJefS/M969cGG2L/epwo7nFgw1IDuQ
# DATA JbkKdbdxwsmXjPz6L74vGkY+/gWqer+GAA19rflVZYgYH+l75InmuttyFEDJXDupNF+c2VOwiH7vGyraiVaxf4tgxByLqZm3zNtO
# DATA Xe37FplZRx0VXyNeZ88Zs8SsjOZ9AWRuOQ2mkDQbez/d5R64W9yxKD/Cwdo0OmKrP8jBSoRiT/V+ZxWj+ZCbzQJ/UULJxV7SWbhU
# DATA pK0J/EEb2s+cvQI3WmABHDES314+2qGzctwv6eWqeiyOC2eONcKZmtLwbbndloVoLLyOUYUo1rsRrLIuXxLp9/P+Y9ig+B3wAa8E
# DATA WfnVxnKFUCi9v8Bzop4IqWVwdGkBrmTVdqT7KQPBeY6qOrXC/0wWNE8ngRDViJQQajq+XoZ1/5Kx810Qu8DgZA1LkZHHBuy/0UIA
# DATA fu7oZ6Eke7TYFfT2BtWmHSmEhOm9wHqC+4kXUh8GZlzGPwWb9rK2lHbv9Z1VUIrnLY1/2XuJPphScKqRs34TPFEW3FTEhUq4QoHv
# DATA pkG7CJTUQq8RXzbXjOxqPBY4AEf/96bsO9CNRRvN1MpKj2oNyxUULK6ztU7U6viDm3V1suqtRBJm6TsgrrfGh0TVmDOOeszA0w7s
# DATA e/WlF8d1RilZCU+XgjKb7nvdjKJJ6W0pGqGmB7T18ebWZ92t9Ucb3U/Wdz/JwgiMyDZ1qD1izUXKuRUN82e9w7NLzaQ2MHVnh5MS
# DATA oI7QchrVcImHRqilDtW5Y1eanEVxwkHEleIsGHHlRz783LvU3QM2wRgFzEpe/Z2JQgVDo1PcaNS/RFFEKtG1Zt0Px+BcjqjM/yUK
# DATA x38mvRkqFtPRSBoboGPEjNtrF5nO/9u0bipG7we8u5C5vChgKzaSXVOIdjpINbbtrePbsirfZWI7jJkyIESRZ3WPxEQUo3ixx227
# DATA +BrjJCdg195UnzmsxAM6h0f7pmRHzhTsPT1d5COchcooYsCLtVEoZXrsm7h3g6LoGoTKjaxcLB7AVPVQc1kVvIu1K8HlZj47vIm1
# DATA 3oSKmv2bq6uR+h2ybdso9TQfSJQ2bMthWKSbtrGARRcgrbsHc5TeETJs7da7956OLqHYisSZoncZJVLlrFHkc4UUKBphql4wvaMD
# DATA V9lH7zrE2iyiyzUzSQKG9hA9MauWxVlsKN84zQ8Y5tjQ+O0HG931+4rEP17f+2SBLwO2GVgKQ+Wbs4fhI+6YDQiKcm63MdgL5V2I
# DATA 7xR31qBsLGiTaZII5F0oFNXJEGgpVrq8fp674EdsmIZkdCnZcfqhrgO9w+OCJxnrxW2I6th3bPxAWhxzuRPNdZ5+tLO9tdfd2HrQ
# DATA fbD9aH1zC5SN0jdCjPzx+tbGQ1tMv7HqD7DewzXXweVQD71JpOAuANdQxHGB/0Mnc2grtOBd2vSgQ1cB9ifwSQr28lp7WccEd872
# DATA 090nH3YfP/nw4eZ9PRW6IQyoDUEnQpmyLGxtf0TxDWZe9l2jF6r6R0j2UPVz2nueNyKQ3ybybUUIqsFejWwc4fER3TdcUFsd5XWk
# DATA TTh68g7Tlo5qnvti2ziulZOekoUO/Pk6oWju3711xyfjScQhsI4UZaHDGmh3y2TAiOyYVfTfda+U7L/Uu9Lmlqj0IoyO1m3OH67p
# DATA WaixclRapXqrSytadIPj01HedxqMBShJrZn7RT1+TLK6Y0vtZOIgLEDfujIJixGgzsoVqNS3SSbOI9SsVUHLLtyl5m0WkNBHGv+3
# DATA dOHjpSHMtYT64NqRg43N4yKQwVorr9/G4oX6JjibS6xM+2Wd5CAmdjXq7KNHE/7KcCvR97FYKy61EqiqNTmngFHdA4z75QBjAZn2
# DATA wHhICmbhZZ4gFirijblO3j7k2dTvCp5kPA/LTigJVuYLqof82tqJdFMiY61RdlIZ6CCG3VSLbb35bJz6wb6v7w0j6y0NI5JpRnlY
# DATA tqDxCfNCibBiPbZlQoqQh5W6p3PDbd3jK8dnBNFHX7rJ3L+6V3Zz0lAYnqIote58ereiHN3G/4obT9sx8itGwIF09A9K3+Ct0vZ9
# DATA V0L4o3w6GxwBTeVN3q459E4ehmzBtjXkobKZXbGvinZaZ+iSUiprCUlm/QWdU1Xqmi2reYw4hdppJOyh2oX3dZXtoBGMVkQTQ5s7
# DATA 6nlqY9PVY5DacaRuZZOC1NCfmBipzrwKdR/Jhe/GDf7UI1s4E9JpXAYb19Kj+XB4eAxOQJP8BM7UZDp4rggc/sxKo2IjHifqLydq
# DATA cmnfct/5nRxeu2WAnjHkTPokBJM0FTGIi/ldheViSpK/Wc9anUrEAS6H5i8EIpydcdul/DojgAUMO/SU9ATh0zVDcq/OnN2g4pMr
# DATA ygiLKrqauFA2e7GbcJkgIJexY+G4uJfVAcz2S//CvMRYr7WX6H/EpZVatTEc9MA1hXKrHgJoBHzqC9SfeJ6Zogn9I1uJZ6+Ly9xU
# DATA sSt16z5dTexe0goWF84XL0al6P6d5CHiwVE6j3kBUCuQaZT4RJFM5gdqRMmTnYcJYcZTJlmGdSOMXjXD07womstppShc/1kOAuiQ
# DATA MpSOmATw5iWP/FLMGv5sAWRyKWRhmdmdq/UyPI36E8VbJH2UO0LXhV4/2py+8Whr/dP174MiFfRjauoofiimd8Jl0Y1kDiqsogxL
# DATA jqhsq/OIEEjX/H1px2v+str3OizU8bwVljpSkWrgUhqb0paL9qvn0KeoXi+Qb9A2uyTidQzu2rA8U2kJ8nWUwJqPshLXfp+W2w86
# DATA Ib/2akNGAq7pBrSN8T1sx74DeSUR18bi8KDRXJ3wwdSiJbFQTPB7L2YMc6k49xnTAQvIZOoBLxQK8wHvEPO4YbLAOJAjg1E/f0GI
# DATA I1lsnvVQT6eKJlg4Hs/BXKYNJzuZhzkkAbQk9tBCuB1KSMgQCU5fzCBTvIowEjv87aB/xIoZzGpKb8j5ovKC94eefgd5Y4lVZd4p
# DATA x4rhYXo1KdrQKOVgqgYzdeY2ZyjEyu8yHxAtjt7jO13pADwDPUUif9xzByVZrb8ROrrMRc1kLycUvHFCOANOmC463kczANZI+t5b
# DATA ZNGgqYZbOL/txPIsFzGyzBsuwHuCuK+JQWI6zBvqkE5zCdrUzyeF+XEwHwz7jHWlrheoVgFvvQog0xu1/bTR5yQJPE0UoUJVoms4
# DATA 6kBvUEJoN5eMN0EBty2braj0Rky81z+rAllivMqc46F0QFuN7ALlsDOc9XMfsprlL/LD+ax3MESsrM00mtgM3OEJEwx3lmmpOVE7
# DATA D1YG2qfJRstEY0LacCRQYIkwjpclZgjKLEmmTq6kMTWoAmGeEZsWrqkmFNNB1inVLuPxAGUZz2ft26urrKKmVJDiw13z54ab8/Ey
# DATA LrrSSZNcdCUETvLyV+T+0dAx/69+GvUBtwA6v9RgpZSXib3L/wkVOeCH/mt11DEvHF4XmfIpeRIIo0yExPGZ5YkNiOpR9GSH7uFw
# DATA 6IY5rSTUmfcbUC3dyDm4MovmluH6+I4iAunWQbxxP4vs10j8nUzaog4mrGrHdtuL1cNmbaReaiLLsqV5+JIGFsmXBfQVx5tiqNvr
# DATA c+mrcd7pCZ1AxQUlnUxdk40kWsM+5pPGcfiM7EMaEcXrO7l7+LubBlEQcxIXTVovHkssB55k+ppZcxVcaeYohwT4posyGdxnTOCX
# DATA 9TqgCiLQvDwMxk61iXFiPhhUb3M+Qof3k0EBt7ru+Iv2Iqh4V7ahauoCgJcxd71OWCzeuu7fCeU7IrIdSQklTp30vM9skijb1YUC
# DATA khvdbYlD2yUHEemNnC5IWmOupHZhF3XIy1OloFUcMXDLBU2K8FHnpOlghxLuy+2Rg3a2tKNxVEZxxD1EY8JT6DYhc3vxAIRGljHj
# DATA vsjPZMakSxJym4ZHhMObeVwG9I0hFrTVQEch/jN6ewLL+g+O5eCbP61WzxAgWPMBlUjZLqA1F6jWtOoGrrV9srBskFiQu9PJCYbI
# DATA Fj9blBWsmYAr6ssvEQ1Cu4Zqt13I2mjCPhyrzZUPjCNQXYa2uJ5m2AU2BqK6kkxcHiH1M5Wz/aMJ+uTupDfQLDIwDiGbsw/rhMpM
# DATA hR2U2UUGDk8dReKgTYhbkvu7fNltsm8WyCj1sB/RyYH/o2TfN5goucbTTjTJuaiWdSJKD3JHmLEC/FxPectbgXoi54Bjc5HDi8dZ
# DATA UwRCqi/UnMqSkFJHlrgILjrLH3btukuqBQOkHZllZ7OKRoxaIsoUda9QpqobKc8m8nQYQlZyK9OA8Nf0fT9OAEKxKSr+sVikhT/s
# DATA WgTqmmoK0FayBVNj5S+yO0q5q+76H1y2qterw0ijbj2BUskNu3LEzQ5nTZDiYHnTPkWLlaTqPTkzGHHFIOgVyMH0/xVfRa9jdYsd
# DATA 5orweswqNjitFNI2UkeGdzGAWy6jj3Y383GDL6I47qycNUc0JDOtMvR1VsHGwMZKsfMpYEN86KCOuZ8Z74ByOHaqyR+p0cd5E+uX
# DATA i1ZLydMp+kr0s8SgWjY3phZ07OAfV5gq99PXmyxd1xubrsXnrErcLsNtX1JZGpEvTBBlW7uAt6K3ZcZ8h6BtvAHrO7GjHcRcVGjj
# DATA QPU0Vif/0HlXqbRVX2MsBpa6aYMvsUyv35vMGGXfC8ssTSW2jLahNK+5o6s1yc05PSX+qAn2JHFxjOzE0lVog/HElDKoz3IOzjcP
# DATA 8tfl+Iiy7mRvahlJu+HqOqDYLHWSF0UuwMF2C7VYabYIwkrruQKP6eW51rJ6MSMNLa8WQ4iqQCvmCnRGUPW5RVSki0lrIqJiSaVb
# DATA UFN32DsbzzFy2xFCQja5JC0JWGWpVBK9S8GSriy3jHyj+FB9v4F/Ki4ibtuOita9hJtMyoYNLZVK+TUhxtmgdl6K1mePaSua1cNb
# DATA kFhCAw/Tz2D+BbCg2VLOWm8GcRNVml7PFLl7pO9Ty7i8khdnnWEKH/Um8vq0KGlCprPsPs+ng6MzjI9nUtRaRpXFN12zbB3P2zSm
# DATA 6nJUwK1wS/eUjIz02nZGMoGsQulvufM1w501nk+0K04iR69Onas6PkZaUpFB2AmochmbelBLb/Ymg5uQHekm5e5IycsA2qB9cVMj
# DATA gk4A64wiBoaDg+Y0/xMlIs+aaEbs0tua9w5Z9idqxofq3bnOBNTPe31OYYVTezJWEzEeDQ5roOtfu0UYi6fHkLopKPCe+Vyoy3zd
# DATA CVjjuMNN+If837TF6+0MVBmK1amZKyL3bLYpx1bGlTuN50jJPUGsWuDGoSY4/tHBuH/mpuvRPUUlXm1t9dad5EaC/6jZKk8Q5SVX
# DATA g3oFMlbkrU75Sq3B4a0qvW9L8q4dFA/H6visg+sWGLTqiA5SkVCK1EZWw4SKQtDvoUXv5yZ5NLllE8rP169++vLXhN7yJSaDfvk7
# DATA jLz/CpSIkTuJtwbMg3ifokKqCfbHKg0XpRQjWDAltU/zMNk6Oq0pxqhKJZA6Oy2SJ082HzR90bFG6V3Qkw0y7WL7hxxUdWf1TlZF
# DATA FpbffPFB17Z3cZh1MeV1dyrUMPCxL831ChskhEeyGOb5pHaLGWVc68tJIQgV4bceMA/h92g9L6/mT17+k/r7715+zSZgyLRAWH1h
# DATA lu8Y9MKvTepKna2PzLWvYfa9JuScxaaB/9XiDn316q8AQMJPrgmji9nrQ05XLncZK/S3JngNigmAY6EbgU1sjz4Jir6SQoCCN0BL
# DATA nnpac/ysSaY0/NNRV+MTUKjaYKtIxbqXaaTjpvrqKsy0OYYq2iBLVgE2qwYxc2Gut4Y8UQ3NHOJmm+So0wI5qCqFfzfXp8/msH0e
# DATA 45uakG/b3W5/fNjtZuLLJvhc9viTWmp6loJjxxg8atr72qhlbFo6r530WtAuC2I06tdgdDQ2sLCxBtUtk+L4Abau/Rg3GXB6Jcb1
# DATA pWU0/q2VVJzuorzCl1I/loudliurVRJYw0idtt5lo5KqK4fbYuOEembrLssps0Rd6PWT3SsrwwlZuBjWpiOAu2T6K9CX2Hx8Mp/N
# DATA 1U32rKuO+HBeDJ7n3WfT8XxSi38c75QupYbTO8TNl5IWYKbWFGB3lSjXTp0MKOmS9YNPWGUTR+B0VdkGjxbu/ow3UtTCRGKLp971
# DATA mIoOtbISNRStdqj62o3bgQ3cGOCFyKZ3APqQelYoNjFlTnxNrBsgxtsAHvZT47L4D5QuaplDo0djF8u95pE2YHKacIAEQkS6MiMa
# DATA N5kT43Omx81xhpCgkRxn3F4iKENCjVSwF91JiWk2AN9uznOHn9Ct3h0D/6ZF4B982edfNuKRHxiUN/mbHAfxt8yeFCa9AyHOn3s/
# DATA A56t1kIDRfLh2WIuUlA5q6IATU3+JcmXrECQf5mDkLSpR4ej2dARQRx3BI9f0rWOCPcYWNy4oIsXagvROZJSsNdSJXHB2a5Dke3u
# DATA /Z2N9b3kx/Rj58GnO/rvre2Pth8+3P60TqmvbTN0tyuaR31swLaqRnSa4tUOWnAFWBxN8whe1OA/dX7ycPv+97obn7nXBlfaiQRK
# DATA 057DG1p/fqLkNamYWrQFtYqpnuSjAmIUesXhYNBmT2OwhI5m7VsZCBBqYbvoVNrt4u7vdmH3drup9dAuBs9G8xNccPizN2zubn68
# DATA t7HzqJ7Y3588eSy9C+k5/VOjCurJsHdy0O8lN7qthJxeB7Oavlw6gipJNFKurMnrhLljfC8/o6tE5FZF4vPumeKiJxsvBjPhKuAB
# DATA OudUmUH3uc+hHbjPuSVPDM90QOnLv7dXDXOZNPeOwFsn6na6wNUU4UUl5JmAZvodgDEpavYH//a/3+P/TnrTHx0oGjQ5++baWFX/
# DATA u3vnDv6r/uf9e/v2nXfu6mf8/J137t79g2T125iAOTjlqyb/la7/d67dnBfTmweD0c189DyZnCkOP7q9cv369Z2811e0A7dHWiCY
# DATA IKLpYMgEanGKZHaspOlnx7EwRVW+qWpZYX6p73T6N5hHgWIB9evP9NNn+Qx1KfwT8NiGgwP9EziK/ntcrKDPFFzKVRHNluHWpYtM
# DATA TWOKYus/oU39t1TteM+cvrpaW/N0PuhTH5j46j6gkkFxjHGvr5jU4VANKDFuAaQJMWoGc/VVg2adjJJfIPpa8R5OQKyamEA0xqCv
# DATA XrRFrA15UKEwwYF8NiRkRXop+4pyeiozdAFPK2b9wag5KHqz2Vkt9PN0R5A+Il/mRIQQqmqnAwgEISl/PMLE6D3KYHOiv28lrozO
# DATA XeKlb/K/NRo28jsaOXGtwWgyn+mXZnq3xtqs7KvYQcmm37GmnYdGEV/0psvFa3B3xVu7koAmYPoC8fakeKamXx0HteXrySg/VW0s
# DATA nB9o2NSv/vghIt7eg4ODx+WIAvpQ1wlBlHYw65OB7WG3OxgNZt0u94wU9eMv1EZIHWwka3gg1YmJaIW+OjEKzeLwWEkD2s/3nCwg
# DATA BqrkwqhYbQgs2GGbcOLtL1ijU/AOwl9q8qZn9OfRtPcMNkPU8dWboyfqWc/OAcqu4/lMnAE136ZuXXMaH0+7rYFk0IRle28Gunbr
# DATA neaq+n9rMNghxFpDGfjRaq2lF8v0eCc/Gc+Y1hVau0MROrS0vQQrTnZ3P0lm8xGMDA4DlEhlEN/wqIlriX/hgtIKNqdK1htMMHUI
# DATA r7T7Fe9D9OD8rPHReHram/bzfuPxdAxOs4ldTvlW/QXv7Axc0NzZ1IVLTBAnkLpwO7SU4UscUBDd7fmTx84AwaDqDIwo7NCuZvBE
# DATA 3wA4hsIJR0NYajEv4Gc8waBqERx9k93xbtyQ8+jkZrWL4e4FLrufrs9VD6eDHzEWBSibP8zVxXqKNM1+bi99vRlAvPr+4mjEKkXM
# DATA 5I9q/oFml3X4GOkiTAutibhr4dusyWWz+DjuQ/zwaNbY4wQb7kS9aJyenkLsz0nDtEoZbmyL4cw6bhuKh+SKQsO2mkJccu22wEiC
# DATA k/rxxh5b1teyJTy91UYJd9iO2D0wP2DBxa0DE9iG/xiy3Tbk2wEdCu1heH0W+5qu6cgQtH30ziIDqUYHYDAXxzx5+5Y2TgobZZmJ
# DATA ErKBcEVZ8n7if7vIcugTLxDhdG8UaRmrS+30WV7iqMhsWdhZdU9ibvCXMhgaP0iSIKKWviqLsXucZI3e/vJqBhp359Z368nbq7fg
# DATA P7fhP3cuCMOWN+x7ya1409Ksp2iI/iArXf0AG2LRwuBmTo56g2HebyHHSLQDuB1EJoM3IwtRi9or68kebd6Y9bJi8n7vs6I+GeWo
# DATA S+aJuQcmZHCeOVFFD5PH27t7sCvQY9aPaoXOqdvdyYTC5KxhTihQ8E09qSFexZHa6LPM8Ssp5kM4xP1ZU99YEP3Sq7oOBeDZj1Tr
# DATA zfnsMKYWK61sUIyBsPZmVFmT0TRq6Q+A9b61utpaXfWCZqiu5uxHYJWKhx6a5risrpW+aUc7zOeLv+gVukTNL920fc5sf7mrqtM/
# DATA EDbm0fN8quTQAnzgiz+Z9/og041nPVQetwGQpzcYkQ3KuMbDzc9h8QRMgNdO8qbQ4qgAdOG7zFTN6nw4xHRFtWm6v974Qa/xo9XG
# DATA d7uNzvnt+u27F+obL26+VD4lkbc/zolZHw1mKL33beanhObB25jTXH2IAXMrOvhmXnRPehMUUOhOBALK+v29ze9voAFE3bzU3Qkc
# DATA yNIHm7vrHz7ceIBy2OBE3Sfx8cPNR5t79DR/MQG7Ijzd+Ozx5g49HY+6x5Qj11ZhstbauWNXJpNOzfZu4YyMvhiNT0daL5Domsjc
# DATA BT2tQzvgIQ86YNskcOMuFiCkw9Ws7pWAz7qzae/oaHCoy8hlXU3ea1MT8Md3V1ffWfvud2+9feedO6vf/e6avrVgKexBpNCi0W2O
# DATA 0HM74V6ovTuHG2xhFhF85J+doWwWGVkXdu+sq4vRINLRmJ6nWXM+mShZ2KLw6frMDWVru7uzsauor1rLB+ufwz+fbmx8D/59tL21
# DATA 9wn88fnG+o68rJQtVKFaG08hzgCbT2y3yH+sN4VDhzAOnaBHwAWwIWnGN6O3/bxn6jHgC/BZcpAfjgEAxBSUx4BT69CO24eZ3Ndb
# DATA stORu9U+xg6Z3W2NHX7j21vdT7YfPoD6z4pEn4F7aI98TscV+FqfNeTmBgdo9/mppSOWQJF3haFR+DmutkTv+UE+HSsG2hsVCYR6
# DATA 44Fl+B5JKprJxovj3rzA4I/DQ0oYcaJ+J9RAwge86VxwYTO/3/YbNQdOzeZakJqB5hn3lKUwmnxcxIMDcWFMoYrYA2q2QefMRebm
# DATA LXJN7hHP99Bfsh09tzTpUKndN/csWFVyNJ/NcalGYC0sEnTAtnoleb2ObVVrDYRuV+yhJwV4rFEaTyXQJD9Si3tPycszda2nLp70
# DATA zhLV6oh4QW+IOCtJMQGBX9OO3jN0S15xWPG5ZVst9prXW7zFa2Bo+zpcYK2cQeeBXqWUidDSIH6sLTu3FLFrrN1q3F7bu3W79fZ3
# DATA 1f/9IICtSbmnD2E1P4TQZ9Uek3Dn3a4mHC0zseA9gyxsE+jjqDfcBb6O8GMgrmJueHDwqyG/z7IAWC8VJkHwxTcjUaSQsXDTGOci
# DATA 7XO/25ulgZi2r9+uE2y7P3fiW5HdeYAwRbYFfpbK/JFzQUzbEGZR41JZ0lBr+nwIUc04a+Mfku9Ccdzrj08h6rkQw7DVXIZ8T0Cz
# DATA czgetsRZYJELta4MAkbaZ+Fmob9TUhemm6zruHmIJa7ZXpP/Bf58ohYO9E41MRSt6bMDfKyfYEk5VK94UdiiLlKK7ptmfTyfQaYv
# DATA 976gFd5cel/XQv6fNEpHTIbaI9HC1Rpt0zerhvTS49hszXbW3BZ0T93TQNeQzM0ZAH18F2UbddunEvDr9q1l+vxY99XoYx1RVYqp
# DATA HJSm/kRRdZpzcm6XdPJRoiHCKQpMBcFSxXu2NU7CLSw1uzKjpJD6HYimcq22lWWFQ1xXvdfEI2siQq5Qp2rkTfXnfmOt4++TymvD
# DATA 2t363Ttwb1DNZcssjMQOIDWu1vf1kuIYzESwI0hnzInoQq9pnsBweVKsAvcdBjzPD8LrW91wNuNriflb+SYGtplRP+/zaL6T3DdL
# DATA kyihSG2WGaootQdjkj9XYzg9zqn+E9TcIAfuAe4cOGuBBMMXcrw/EiUa5MM+SpnOlc0enJCsuJQDqakereWX9RgDK+NcHUMUGfWe
# DATA euWQJH6j54WsCHqbgf8tSDX6LULw+/dtnHy8tBo8+Sj7Xsfcc9ckhzL1yiKB2c7WrSZn8GyE7Oi8UDNLO8FVbRROdvqC/GEQJdAc
# DATA nigTR0DgC7mhgOPZHkY/6iDR0t2yAWma/HSh0VpvMnCu3ppMqudaq1tD7RMEy0LkDZqZbx6cNfTewTgdhyaASGYCCHtHORjGrJlA
# DATA ghdZ06cMzjBWUidbqYV5oaGoZVF7sEs8hsZh4rMAl0kdLR17VaCeGeVFsO+gZWe/Q5ld6jiXlkePj46KXKjJV+vJGnlBuJVqTL+F
# DATA c/UB1djWmkP6iSBhf4jCnXlD1buMDWXcOJAVviKg3v0Uf7l5u50XuLnxizA4BgpaFQ4iTUFmmeWoKk4/Ox9o5GN1mUNDNK7QPdIG
# DATA 6oe9BAFDE3XvHoz7qRdbCu7mjHi8z73phGHWocopI5hG30xU3u8HczKW5CyKUdMY3logdCL0wWQS94J68xF4udZi/cju0Vzouwv8
# DATA cFYUZAosgbAAuCRunw+UUPyFzwqdCYFuimrej9VSpk7R7pR62LRGlvOLeq8F3YtXuoFV8B0UlN45GKdYp4HhHQ6qP/s3NahlDclx
# DATA zoNr6dPKG7dFfbhwKAYW0UCJjBVpdckYsEn+pfPZZD4ry3BeZk8mbxjTZdQGwBocgC1Z1XMwBm8aqI0Hacu2I40rujYePteGP1OW
# DATA MWIImbxgiEt0/tdgdPXEB5AZHInv5aDQBXp0VhNvFS+A+rNlVKpqXOoGn4Cd4AwuMs4E6GjKonl4rDpUE0RWdI23Uxt8JWj89KRr
# DATA vB2k5CuKORwJ7O/C3Yawre8/2d3rrj/e7O5tf29jC4jrDiDGH8K6gEWCzMOJSdGtVcRtp6pH6zs/+HB9q/tkd2MHkvWiBo91pr2+
# DATA Ep5UDcalRyQSNmJ8vLrH67u7n27vPJDV6U+gT2JyjFMB/zQsAyQ0wzOwLzexqDkWrJ7Qf8o7Xcu0dsFWeeSvIBMAHkKXKiK+gFf/
# DATA AgPKrQIsyrgGLEo06BOAp7HseT8deJKGvIzANrTyT7utXc/piy5WaAUfqj9brAamz6m8vVHheYF6xIhSuw1grK6YoO/dYhNj/5D1
# DATA YoZRi8JWJ0tlwcLCvhVZNZvCNiqieie9MzDU1qVq17W+RCaHH1p9p3bD1ncydbeAa5lv9aWwIXd1ScYTD+q6T0L2D/FCTGVS/tJQ
# DATA ivrSoguZKrOlea+gBDiVBOVHlv7+4OgoR+g+uhHcw0bHas6AlyiJ1+PG6K/PzPY85a7gseC5T/Xkq4f6Txln1YoO9yILglHdYbgx
# DATA qdp3vJ6AA0epGzlWh5vKdtk74L5AAeEQeQ+ztiWLnM7dHmrdo7ahMImmaU0vShm0BGu3bJlOREq9h0nDP9QT3KiPMEemv3MvtFIP
# DATA 7EpHLCi0knMrZFyAdNjrn6mH6gaLwcbz/et6Qa5TTrW5hhuB4lq3SxlxDpV4Qp8u+AwUdYptzwpunrqfXaSyi6i8Qa9AJhuUgUdV
# DATA 0TKGfz87LxwXrGsRDXs8zVUPnh3PjN1cckR1XyfhuZnsoOUjscvgxhf1p2ddJfT4wR3pA7V66rmJECXDPJHB8Oi4mA8m9udMEVYY
# DATA Mzl1pvelazEa82fH6pBA1z7AnZ6oD4DNoX3hDBTWfrfuwwYdlo8XggtFZ1j6AMU8a4dBhd1BpSgvuH5A04i/bAYqhEzhdZcXNSQG
# DATA YAOlVGZMJjr3tBk7QhbL6bpFL62mtdalNoJMGr3UlbpbeRJUifBAh9VS5KAapmXu3oy39p1k3fomgX1Fyb/DsWK3rGNKDEgPeaCj
# DATA IzEA2IwOB4A8j9D8yYESUPvDM7oDNqMNObH6rz/F8WnW117Nvfh1FfMqP8r3ebykzYY4+AHs72kO529izvlsbOcjCvQAW91YQdKO
# DATA 5gnhmCiV7fJd11XbM1NZecxlbjHr1rd9xYYUWzHDRrKj+bUDmRbbeyVMUg+Az3gnyi5ZFo6wR8G9IwyOlaHM4qipUm64+8n6rbfv
# DATA 7j55tIt+LZRNj8MgmsVxT72sTTy04uP8RX/wDI4nqnkSZB4TSsWqfj8dpWQOQgkY9fHi5vZsOD6opTeY9GeZy0OJIveZi/E0Xect
# DATA dL0DrE5yRlnIPKdi2q3NKUMPoYDlOv5aLGR0vSnqrMn8dS8R0416pQKbnqvHYH1n0Yv5lJL86JiO+3io0igswZUQCcIga5SHwKE2
# DATA 9WEB7kWKC7IT/aakFfcqtVRLpDlYtgG8ujTg6qKBDtBzjkPP22vqhh5rBKW0ECpA+n5p3aGtTLwu644STxoE8heLOI/15AzNBOXR
# DATA 7cEH+ibU4JtQ1dc63jwaag47bQ215O4dEB69vboq5AcdNm4nu5Ws/b8/+V/eBj9Aum8am2LkTmeyI3GE7sJI2UUBrJe8i4goV3Qf
# DATA /qPd7a0HCKleelUhgnO1G4d5aogM5nEhqRLlS9DbkJdeU5i5BAHA5pU0DGi9qoo2h0OpZrPyoNy1/x5iV/1sPN9+/Oc7t+6sefGf
# DATA a2trd27/W/zn7zf+c/t0lIxHSpieIbpXP0+ezXvTfoL2invJF3k+wSgnOGCKhyDYA/qlnFkfqOfqQELxaCQo3vA4k50I4eQnBBhh
# DATA 4jLVURyN9Y/BhPNcvn5k6PEwf2F/zGeDofk165lYT5v0ycSR5icTIBUrK3vgYpjozKKgJyYcRJytdGVne3tPa+oJANiUayCkokFN
# DATA yVYebHy0/uThXnf7062NnS5/md4cT2b2o3TlydamV2OBRKnP/5Y10NSQaNnK/e2tvZ3th93HO9uAKunWNj86vSmTSjb7fo2wRNMx
# DATA 9Hh3c2/jqrUUJLDff7i5sbV35a4MBxQS+Gj9sy5U0P3w872NXXCKtIEy5iU8VyI0TmF3b+MznN803X8yGsw6Kw+ENGeV/rj1WZuF
# DATA a7qCYLjtUT47HU+/APmgyR5BfchyMdXzvEK5pNonSpYZoAGby63sc0rPzgrwzLa6MEI2ypWNF/nhLrgdts2Z5POYVG2cm9grRbs1
# DATA PPEKuVRiN4FTtZXMs7K/SdjOnZVPe8DrPjyLdEzNhV7SjY82P4PZ2bczsQUzgbGOnaeQH3oICWf0I8VMD2BFn46kUEzYE32aRFMC
# DATA TlDRTvXSrz9+DC15Dd3HlS1Su0G4S0fp/rn98sLtC+2HZO/+43hHOB6Xi5HZwnbIGvluhBnhMKrMgc8l54hYJjmUPTgEDagZV3HY
# DATA m4APa5dkbnpYkXKYWsf/yoR0+pbCO9CJbjGupoZGNgeTrlMSs+oNTEa/FTekBG7WgxfDHAGFVhNMA4AvBkUXN8xhr5i5j+eYthdv
# DATA UP5tTYJXridc7JBDfjcfQz1q/kb5TLoapY75FYRCaiszeTrV0oIxU1ViAugJ9VUPlN6Rnq53MhiiK/BgchejGNNWSmZ/i+I6mKSy
# DATA zSN1EMguP4C+nSONv0jOz1cSTDPPsiX8xksQSI2gpjoej7XcqUTK8RR8qBprq+oeAlbcM9xvk9k99dXg8GRCn+bqOtTQ0V8/nKvH
# DATA E3Xj4SLP71YXurjQPYLf1KHB4Ajv/teH4+vconp6TvNwkRSwL5JzHP2Ffd+fjieyviOKHS4Zo35bPUpVm/o/ICp64ShNME5tbTof
# DATA 5toYJwxKcIjS0dGMYl8o/Bg/IBC+HB7geujT6W5jXVOTlhID/zCxRFm1RepWJD70d/MOAT1ovVxvRN6rmLQ6UXVTdRoUqDcq6KII
# DATA 8SJHaT9HT4hwWz0l7OlYx/EI0g5NQbmDU2Zud3o4jUP87xH+N2VCJdrPwi8qynKGsUN1WTwdjPrj0xqEwPLfxltwHelR34xa9ZK8
# DATA kQ+HY3DgR29BNar7+VSJhkgwQI6EePKEyWVyOFXX6ZyTldO8vPbyY9HoElJO1tfYA1fbB4KqqGnbGifjU/DbI1l6AGZpZMug0VV8
# DATA guzOmrMXivgNAJMOoMqallArCaM3RS/VP35a3LDnX/14eg56GZwEdYFV/AL0Os1HSqrcfLi5tVGafDM2NQVOtjfpKe4Mxo9cOGes
# DATA 9hA7KOY0KSJpnkzUZR6PbEKZa3ii0MYCtnSNEUG0BO2os4IORqKzZTUl8GvZpq+5CGiQRCMhXzxB8c1gFR0kKgivuyzh3UuOhr1n
# DATA hWbN9xTBeyoC4aletcA53DnmPjchPjE7nCR9vFL8e9sYUVBZVxYeYiIoGAxIZ2/BYqWwNdJ3MT7zIo0fn+hCyUbVLF2tRZ4j+HPt
# DATA 7RPqgyY2EpaXRRR2RgJoO+NqhQ7dVd5VUtrYyY/mFF6ecHkdGtGv4+1tPO2hD5W+yTVPvoDb0wSU421sirylMCpViUTttIl7sRGD
# DATA J/ZQ9476Fm0P6vbQ9qA1GjOJbuatcXsyHaSZcEqYQF5bxkITI6zM8Mw5geOCfOE5h6H5zjPlqGKcp9SW0Lk4EduR0rJ3AWGihigj
# DATA 3UV5olGuRpH93dX6uf3mIg1SOevcDFNRtSMHynvJW1zzW+p2rA7QU5PCHTvK2QdlF7nv7StcUOvJjaohAs9RdEH2Wnt2DEYzJyzV
# DATA FoFfd99++/bbVTtYe1LQ9Uo4Tqqeg18Xaiuap8cDxQlS9cyNglYPShMt02QEPn36Oe374DUHf3hF0O0v8jUQ4lqm/unO1RiuIUqV
# DATA umLm6teC8hh1+YfJ6nj11q2q+XkyAnfv5MlHnyZiHXW9MryEGtIpPIWqO5/1GGxFF6Ju+PwLnjZ3u5u7Oxsf1/RXuq84GvmwZMD+
# DATA d+EYX2OcHARmB4I2Qrh6UhpTfxLI18QZNPTL2CPWbnmZTsvqqOnwM9fy7UbTqG8KdffNa+IQozyb1j5oKdKQfbC/2vhu53yt/vYF
# DATA H+g6DymrpPIwKdwtzC8wH53wRZ/sxUWMWDPpoaPoRacSJ6Ia65ehe16iCeCZ6ggSzDhwu/lEZwSLKVTS0q8hW8QSX6HN3i5FHFjI
# DATA VitSe1sxYtm2OHQS9wJzjGWA9J0Ohp2rPKnfwAhKRxH3UvB2Bm/ON7TmMpkAK1dNDl24p9eJ312Rjxl1LdwFTsbPc4eBXZWbMCRu
# DATA y5KICiWMFgTY/wBDaOFRFlpHwUGA3sGvW9rZHJnsJMZb8auJYanW2YFqWYbFonqSp4k+C9nHfz/c0gw0zkHMeqoLWFevaRUf+G+N
# DATA ofrvkKm9DzztEqw2PkmLWK2woivGh+A7TlTpU1+dfp+aeeppsfmpo8J+jEvBlogaMMxe42i98VGzdbPzVqaV2DXLSRVvrdtf2QeZ
# DATA z1r9VcFeLpyjcHIqWa+/kzR1wMb21zoerhHQJxIs7EfX2kxb4IJPFOSkNyHMJqrmVkdH99bBiwm/8E7/8qM5yIdjcJ+fjVVHxrNj
# DATA dL9HLY10+Vc0N2a1YFprIQ7Vvd8EAkTIr8M4btT2I4ytI2ZGJ2CUzA7MnamN8k9nY+SFo7PUsCL130ygLqKZSB7chcwXh8G8iEfh
# DATA pi1ewN09TsvhmTr46BtjvGbczjjMzooLhzS+QDpZJF2F1ZdM1ULpw43lRpOevM6bc4Gm9+CUtFYu3SNvjsHCpmbu4rJEiY0Kxp4G
# DATA 9/M6OzHCgVW3e5Zkskzc3bOVSy6k3YxLJXDS290TtyKzzBLYMO+N5pPuBDPOEqKkdph01RvqncnjLnNkURAlaat6B8V4OFfTS8AE
# DATA zSYbn0jBNCsqmPaRZkjcI/yqBdM8O74QSB8m5ThCe9yYgi90kVPeLpYYioy0RJ2KACLEkmvb2ppDj3nzPENuzq3x7CPw+Ii4dAew
# DATA HQxIhPz+4db3atCO4fULCHQwBSxkqVkw/byQ8BwoY5kASTszeDpASTe1iyl7aHrFwgaYPoMT63TdiBs6VqkWtobRDbJLFO7gVGLm
# DATA 5vt7n2VZvFm/CkeGerC5485pvBKKw/YqqgXSmFMTTJd+gFQKRrYmn7Jw5bpfZNml1xU5r1yc2ArzcYWp9c4qgqvSWaUwd69DzoEN
# DATA DniED8TTtWADnIxle+vh5346Fvt760NInuLQp4pz4wObVmVxmR7EFMt8eOEbPLXIWeA/o3Etq5a/S1dcHIUkuvOX3R0R7LLldoRH
# DATA 7AQ6spG8axQK7uDocmg5FM2Wbv6+3IkGHtfrAS8UXi366NOqbsuzo8a7FvCSN9fh8WDYn/Km4f1XyVksS5YcJBTHuAscIaqbsTh+
# DATA eu8UeHym1D763Cr+7SD3AO/AJOjAN4K3EoSYG8kAiM44U5WFcTizuqcmUl0MzpxlLSLragajOSr2rOlmXQwmEb+Qs0hf8VX7aAwy
# DATA sr6YF8y8I21OcxPWib+dxdYlfPFACTI+sixqKRjEqcQKQFgjlzEAGO5vTQBOHge3W2gBrcU2HDgUxjccnymHmKL74U3C28l1+Mra
# DATA 3dvv3rHwAPBZIO77tAw6N+kNpgXmtS5i8LoCU55Beuoak2WEQXThtmS4HqpiiZ0oMDjIpEzp6jE+1de+EsgSQPw4AFgBxJLBtMzd
# DATA jMTk9zU+gJwPXRx6F7xm2vinc8QlXA9lYUfInmV2hRiF7zClHvGmQGcDEv1r8Pe0C6m37H5F47x5XtUsCfpDNQy1E9lTq0gaDfya
# DATA Ml8ydMMppQMAU56z/fBQi040rWQc7EqLY5E5k+xt8hUhXjomCJGCHVvcwf6hEgl+Bps1ddy/tIoCa9FJODuZQTWa9Q6Pu4xDKUaE
# DATA 6llY86vM7w5Vx7VXznC4d7hd9OzL4iaYdJ/QzDr7FtVstX731kXqd7t62/Gw9Tfeor+BBSflyiHGyVK1N8mrIFV/cKu0J1Akgugs
# DATA KIyRdqprzeI4DaU5o7NzSBzV4FA1FtWejAYmXiUIMtZLxR3QAUL9ltSBEVh+aQx0ma5ElIIk7qAzp6Kk38JnNfC9V6yqkJFauhOk
# DATA k1q+g7pDNeDzWD0ek9sI+wM/91u3EM9pP/ViBQ56xfHTETsKJY18/nSEaEEOLYWNSNWAig4xVUE+AcjS/DBJzWY1ZWBcVAI0A1kk
# DATA kyWNJTqxECQMt5q2qW//7ZbG+nM2BCKVoEUCIgBYecif26rVK6JlVAj+qwuBIqMYvGDH3sl8dDibU9jw4XFvWrTTe3/44/fer2Wp
# DATA VxuYWGZ5MQE/SGxVVQ91eKWglRzBp9FF3bmpgn9WDYsxbBIOhe0k/qnnbnTeSjmdTPRyWPI//MBZtu8wvuK/Qy0GYczA7//R+b1s
# DATA /dDh8RRkrh7kiYIBvQdpLlCpoZ+ZijN8zmCK/Kzwb5ql28TbKnzQLYm73E7Tx0jJLhJ2uGYolrpADAsgWeiLqx7AsTkkb0gPh8zm
# DATA w9XvOfut+rPxdnNtrbnqPbnV1IGAFxJKi2cEhHTSStCD/dUOVK+7LF6sdRjeWtGLNEqETqcgFk8Rv9GPSkB3us0UuU5NE+H50WlX
# DATA ByQgnohJi22mh55aIB/uTAuGwO1lSHJ044xApof3XiJLqpvfrUtSCZpIHceZ6CO0L6tt+W2Y7vLnGrpWTyucv0OTLtif0mX6BTIi
# DATA JTDCqNMG/OZAcz278G8DVALA5mgeFRmalRZFb1wsqwEdNdi2WlAzD9xbHuGon79I2sEc03Y4HqAbIxR5Ty5Ky8URxOnEYrj1aGSk
# DATA +4JP3wKjrbOmYlOaIrg58dN9p0Yfo4/Kt7mLcSuCGbi+5jk1ZvEK18ySl0sNsNrEoau9xT2e7IEXktTnwNjpZuJs17Bc4qMAF4M8
# DATA CnXtZrAZAwA44GksxWyjH/LU7Rb1Qz3HEDqTsVofRFglvd9xYQKtBx5wfZeRonFvMiDvuNY3d0uYKYbxhbrv2MpjtwBDdpzSUbNO
# DATA UCq8QPjwrGrBPp5TaISRukzjAEuKnFmg0ZuKw+i/OAAsIPkTYvCzaEOArMs3InOL8GMINcQPL4q5OuEx9Ocler2/cld6I4A7Ulfx
# DATA AQHqoVZDdyhlI9Nj9MHQuUlkbmntSEJXM6d4AOksb0jkP4NIo5qfsJfJ+9bJxFHtTDKKv/D8SfTXwocFVs9WuMjkLLKMwDwnzhgc
# DATA HaZcHgcZrUZNUY4mXUhDqZteom4/UhBUuoGCfsEW1itl0fDIwyE6iLIxxJIUYbMkRDNJoq3ESwF4aYqtyiME7d6zHRoTLFC6Eq2z
# DATA Fqs0rTz+yD1KJFh3u5s+MmIFn2VxiLCbdOIvSXd+b/NWugXkEpvkbcgnSENRHCrBRGukVsJexqfOpUwYcX4PjNpMNsCzZDT2tpen
# DATA hyWzdaG5jvDE1jGRJ+PngPdgVOQEMiMegKOnrx2Qsc118B7SGoIJgba1XU2wYDbYA+grMN4sczRULsK07atRZQ1mJT4GJlntGA3c
# DATA 0PsaLxZyw1ARhk3UDtRNxO+dzsapbth1h+SY0SHFAHRNnJl2xBVWF60n+QgzV2VsUMAfpJx1exzQHFoXLZJ5M15b5M6ZZZUCHy6x
# DATA yerCXvTs4iO2tRmxFmzgu5s6f2N/IHAo01DhGC4ThxZ7m8mNchfbyUiYA8YPizuXOHyPM5Vgou29wwmdCoRtDzxqDfXX3Wonbjz1
# DATA ci4aMdAvb/H8Edrls8HaWbYUGJi3dBQJHls7TWWxfOWaaccE8PPyl8YFQ4isDX93mcVxCFa4NL4znK9pdlH0aIN2bf9raYkfYYnH
# DATA TrpQIXOUXsKrZ2Ft4ZZitz3eWXHvn3DP6gG3g0lYZkP661oLXObYJyrmMVfm2HfFLey5GEb2MM32zcVb2ZigaLwaU67w2eKwNypl
# DATA iZpn1gUrXIKfrujwNT9tnOA6wU2BGwqadAyUxloO9x42Sk7HkwGyOYDraIL+ETGsavhTw9s1+zLlEfh3KMYT1Mp1SVfluIPuNB/2
# DATA zhqOd20DvGubAOmakg9V00U1lM6zCXfC+Hovco0CH1LtCVvumcVQDj6sA/9ZG0xsDk6Ib02bKUoD6gcaUCckCQwmgStXTP1Z5sNl
# DATA a8MriO4H+Jqx1usOun5M4E/URFEJkSC0SRG42aJpwVVQo2Ub9BEvy/lgctGEQNSVMM2yQ9KxeD25s/rdu3LIRnA7Sg0Ey9ORgV15
# DATA PC4YeqUAZYtqKGkcVUOvuP2ShDaEnfAnTFG1ux78hHZuBBI/rQgdrn3QwujhHzMOQxbAO9iQK7XqF0nIAFT1NvT4zp3bHHOcsOEh
# DATA uT49bBz2VBVquF5tDVX8ukO5wbCtaPPz3nTQw9WoLYx7VtuEu8rzcpG4/aniWUfp4YypDiblYT8JStdZORK1UmH3Madp1+4lOEX6
# DATA Os3bXb/0b+IO+YBotpRhGoA2ZedrdTSw6tTZfpN2wiKb4w4pTCcofVceJ6eH7ba3HE6SI9msewj9SXCMUoOopx2eL8mdsSNORWHk
# DATA c9EEnAPFFPepEjxCoeRa0dMIgwXnsZPeFPgoePQT/UBuj3zB7LEW7CxfS1Ucq0k+JBSHg9xA7KaXuF4cKXEBmiTeWGVwpf6obaiD
# DATA eUeDgHwBg/N9bagc8UKErhJuXDir3BN4n4lcl/BZyXXSFVEAAyvxhZMyg/ZxPpw4Bn/HZcjaf3TvuXyZsqNG711LYxSZ7unoG4Cm
# DATA A2IAhYNddr0a3E11Bq0bNLhoBZeAf3Nqy2IHh5eqZJqXvAdTZ5dY42ibwhvMkUZLhbyVlX/vIfpJIXU4PjQ4Doysd3Q4mg3JAUK9
# DATA 7LLLrm4fnqWha5sparK/hM67pgx78N7f2Vjf0w67Ow8+3VnkzAtWlLvaiuIGjXjOt7b937fnresGfVkXXJgywGzWMyf9NXGdmke4
# DATA gtI/mZ7DfHU3PrPFz8DRLg5RAagXYKd0pi2u4+tS+IoOVSlcTyv9NGrJvkKcaznYD0dj6YMjwtCLFrY0gIA4Q2S8K0pdS0WxHldG
# DATA ON+AD6Xcpa4aJnyIpkxRfApWq8XMb23KQmfvdO3Vq3iraV/pKje1K5v1VirMH1LPJpSvxrq4Erzyr6+XcSW8hEaerapbY+mYGWrh
# DATA QzHjng1t+WKgiG3ojepAJHXr1Zd3uPX7a5yFk1Z2nnxft3sJa3L2g6GNQ6uDGQLsVOpbJ4v6OuDHdZuAY3n7sb9Z+76ThYTY9z0/
# DATA qnUj1n0+xp8WbZ7qDVSxR6omsnIvvOYklk9k+WRGelHG+v1dWTLfbvhpYcObQkq9NBbb1cgz9wTVS2VRsKNaSii7h7MhUuZBocHp
# DATA GkqgQ+XiYvxdIZwJQMQ0vcpBlXovcB5vgm7zi/ysqEkOGeMYpUG4kWH2VPOjhrpXQSIbt3EbUAY+bIt0dXWvQ9H8MzY/xfQE1Wgr
# DATA kbQyDDJfktNDZktqInq0vtHX8FdzY2t7Y2uvnphfexuPHu99bh5sfLa5u1eVqKWcVNIB8AyztICK3FNEufGtIeg6A0WvExW5FJRB
# DATA GQEHUEdhSxZeN6ghpKMnBmBPPj8IgKwEmm0FeMfvAeJKNQkSf4CqgfcQB4Co0hZBxQNwDRSrvVdSul6AOUQyMq2qn7gSa6Vkmzaf
# DATA ppdq03hsPx+M50U3EkASvW5JnAlU78ZLmclB1SJH1jjbA6ErZONlJith/OIvHcuy82pFICtZULeADbqv2wkap2O98azU7pRpB6/Y
# DATA h9bTCzLoiPAEPAnLfZRovyz6xhk1qOICadZzRKMz3XaRip0hvCbSKZBxtMEEuoB6Eg3cAjrcCewkWI2LAlGOsbjEaRBIKWMM5Dun
# DATA iHWs1Uckk9GNFmws7J/2XKVsK9YIGuAP+TgOzv70tSJ+bXHYJacKHy8hMve4MbpddJLouic2kCHP2dzbMmZI6zfSSiTQmHs0W26v
# DATA 1Gu7e1ti217EAc9QwHKOoTs1bIp2zl8nog/2D2NbnhhClwvPmeezkEWb9gp1gjMbFilZGecIIH3tz08mbNnM/PUktatRsF5FHgpL
# DATA kjvM64iFhJMtgxYiIBeBGOXtcCFCBfoXVzVhLB2IwNvE6MsYFBsfsMrkgktLnNXWdAFRIrvo30rkpOkNwyjIcsOWAmz7Jgg1/H2k
# DATA m+UDrLwQLFrwCF1fdseVfCpx5JwcZpiu7EqJzPC9lxSL4hycTF4omtKgcd/x+JXEizAuWieVMrXqN4j2oW4LXM4b7IhO3wHXTOsi
# DATA 3MH8QEUhxpwNZqIRg3HXqeh2gxutLIKEsjEh570wwdnqwo8bmqzGE4XZqlD4rqpN3db9jkBKs3jhwQjNHMEHVQ0EKruyaXNiPXWS
# DATA Myoby3SGOcl0cE3bLGioqEHpiPJNo4hUFi3pIL+BAN8qT8uV7rDI5qWTiPRL7kSZvpVuQjJ2Gr8UAp8rMgWgSxztY8W+cEh+X7xj
# DATA IIFInHBjrycmXTdF8C7RGAaaOQeSz6kbwxOuIRYiv1C3D070AH1XqSpdpERbrEh7I8q0iCpLb++mc2EouSeE8RrZa3oFunPHEHYY
# DATA vXdUGsuAkha2hGxs1VRo7QDxLaPb4Z8xtVz1jvUor4VBqryWxkGpfdMfJJg4GryAACXV4wYtqkAuej4e9As0T91Ek/VUcf5Ckdvp
# DATA uLApFaZFs1SZ8C1c8HWzl1Y/XLlvMB/C4OnYTJc1ejpGTg+GCCoqA7aX5kBGkYsbAiM7iYSHuE/tPuGAgHxqEEFqsQ3MDFDrp450
# DATA cWs7guB0e1s0hw6VapYJBefBgO8G58hVppnPLCa0C8+84ADFieSltEI+CTWZ1gU9q0THMMoNn+EJDQcGSzmUihWrlYSutQzt1e6x
# DATA V85HJyurNviKWYKCEg69HH7aUxK4Xtv1eFBaBQhktLz1rH29O210y6HU7G00kTIh2PnuDkdlXWSbBzO6LAt4c5u9MpU9HXF/td7I
# DATA YBfDT5bNdWm8ULQj5ZrRbAkLRQn5oZvam6Y7nvaChHwvwKFim6J8Wnbx8/aOzFIVMBVTxRIZkDnp8b++/K/ozQbb8hvK/bsw/+/a
# DATA 6q27q297+X9Xb71z59/y/34b//OT8urfxexy+XkPQeFQRLP1QtJ09b35OTsZXjJvbz15PJ/mjwFvpySNb36opIkimrr3zDyGpOmK
# DATA FNxf31t/uP1x9/H63ida0rAqe2u6Ts3Z6CrJozccPyNfS3Cp03XoZLO3ONOsTDj7aH1r86ON3T2bkRYcevEVmJofrtPTu/QIYx91
# DATA jtq7d8J8tpCSRdSO5unNrY/NN+q9+0J/ePdOpHOm1IONxzgN767s7qkedbfWH6HDa9OkQCKCv/JH2092ttYfRgo0RP5ALoxSf6Qq
# DATA ct/c2bi/sfl4zxSwNR30Dr+YT7iS7YcPurt7Tz4EM2H63rX+GDcZbqD334P/JsPe6Fn7ej66/v57APiPmEFFPmtfR0hO9RSD4d7n
# DATA WI/3btLP9yb6CdwOrCfwezcn7793E6uHSI7NBxtbe5sfbW7sUJjQ4fhkMgCOhlBqGkcNYdTuvHPx9Adqa3yy8Vmk7BFi8N+9Q2X2
# DATA tr+3sVVa6vYtKrXx2d7G1u7m9tYuWoqa0CuM7DksCvz3h/RP8fwZ/jt7MePHKBemzRdc/jQ/UEd1cKSYfXqhdv/hsKeuyLtqsulG
# DATA aS+XRldc6FCybgjb6EM2LoRrrIZqZO2d6U364Mnjh5v3YSP+0e72Vvd7G587dpE4MKMLysh9h5kgBNhW1DooFCqE13hwNgvcZRgY
# DATA Mwr36oW5LYH/2BUAkCw01iTSHMvzMPIHuXi6kx/OMSyE1ini8RLM4+bW99cfbj7AWVRXO6Ss+I2eHiRxHnqph5lhswVnTq4VgLpg
# DATA jFP1a+1d1GekT59ieBi+qOjYk63d9Y82uuu7uxt7SILTzMFSl4RepseDW0UcUh3urIRxe02jq2qADwOyDigfb/vAZBDeHgNKXG/8
# DATA QGMlmj+7TTzo330b8RJ701kURg1ewCScU2hOs5leUETgdCaA7Zpp9GOvG7UPWorV/ngyHf24N3/x49F8+GNFL/bXVLd+PJzM8I9M
# DATA FXrabN7IPuBeYbbPzfBKcMS9cKHnMxOuWMyPjgYv1PY9zSFBDV/oLRHKrrCiEYzabn+Mkval952zrLz33k9uvX17iSPwYPvR+uZW
# DATA LBGYIWZYY3MKebEnuD5qteiwD/qjnvqpz36vOBwM1G+eqDLIyMucUN09eUYlJiPnvqbhaqCaCnxPtSUka7q7dqHf4C5RrE4aJcpD
# DATA 7GCyoawl3TrFSjPNsuyyEx+l0aDLDHCwHae0N5BgQW9yuPeZmppqpx2Pp0vsawKlsNv6/+8JF2A6nilhaabIJrwAW+qMxF94NjhQ
# DATA U1mgIgL00S/urK4uYNk4QbufP3q4ufU915M2ng+hOnfBgsbkoqxv3Vfi9faO22htXJDDKVzzEaOTTBPlTUbdCCszPVRlcFhmtj7d
# DATA 2UTPrpIh2Hlri3kTfrYFeuO8/mxiZ7a297rqw437qh+fX7oj6IFw9VQSS/dQ1ffk4foOXndKs0F0yTBDFAVDL7DtWNIWSXusZjY4
# DATA 3OZoc7TqDXnEO1mQ6dqe5bi2s3vS+yK3OThsyhCE6Hv7bafb9s/yY4UUzbYakDVsFMcqmrIDjs2h20MaN3SidErRTNSlSbHpBui3
# DATA 5104LfUXwokVhjV32KFjkDrmdrXxxHPWaOqqetM96repxUBBbQcScT4vy/zBjUTSf5jjE1rTKvpRqbMGqxvlgpbBde6kVHp0VUbX
# DATA 2V0hTwBvAD+XSvnBEe5HlAm97c2OZjRjcFO000LsJXj94ebWuiJB8DJmfuyKHCzYXCayoSjZLe+dRBC/TVAmlVgyJ4oG3RbEyz5y
# DATA Iy7t80XZTny6hvqdh5uPNvfC/Cbc27IMJ72jWT5dOLpYHhR0o7d9HozGdW8I8vcJBNd0RwQKXsNWzVfmF31kfppvKoQrHP/9T9a3
# DATA Pt54EKZWKYkadkhMy9vEJl27Y4HXwsA1Iwy03JBU1yAsbJLxDV193Feq6QcRZ715w/tI7JYG2T5RjN1fa3nAtzpbim0DLoBYuaE7
# DATA sUjkSqoQpYLYUkx0rYx41oqWK0pSZUk9LiNM0RLbzl06ADmgOcxkyEniDbK/inxTot1scexUCX2+nLFy4fYIbYzyCLvzLd5E2Cmd
# DATA s4BvRrk4rwlo2bROvhZT7016Z1AGuBVBvAmVvxN5HOjyqxN2LXOvJ8rGdT7a3N3d3Po4vN073WWgtbbut69qtIgvT6eUccFF35nm
# DATA RwOA7E51s6D1g98Bi8OGJMwGfWv0LFzATcJAaVfxBULs8FPgfwu4nNYEOHPyQP0rsyKo4tPeEJNDQxuIws7dMrkbGL8JMFwIsb1X
# DATA zMj1tMbf87lM8+e9YZpVIAHbapoAY1nHqu6P8TVhA2Owm1es6SZ1Utz2DQwd+BuPhUfRhe77bXsZcifTGnxIqMP02Rvoy7QH3jJQ
# DATA sdF9SUV3XF29ezaa9V5EtdSKD6tpvLzCOtLHiGYMFWO904wRLpwjvOzZlIIXC11kNICKS1STpNnHHE14KvIZC1fXwEpTHB7nJz3t
# DATA nV6Q8hd3ExTa1+87fvik+9Y7WEvNlBahxqcFmyv2uQ+dkpFAUYGH7Sj34R3q9h1b5RW7FDEYqfrxbq2acWGAwj56k62e8FwP+hgv
# DATA BwY9iiIwAQyI7wihzzj/AdcK29iHyjquwtka/6SSVZfFYuaX1ZDG2tPqWq9NMGJ5+Zr4aZPU0AZoXD+HzX7SezE4mZ+UpViR+VS8
# DATA VCo84VyTMdvpCkGPWTPTubYKbkg1b1Zv313NOll2BWIjI8YZPRJnj5apCredIQXMJoDXt/U+pQB3vVGtBf0yPcQPnIj2YR8xAmG7
# DATA hXlanPgoQkiKRkiRfc0FitQjVA+bh0r+gqYgFnKkG+XxieFzY3ajpE9frK6iglv3g3cJ//SJd7YAA+jyE6TRIM/PSb9/ceF0Rwv2
# DATA OEph80IDdrasTE9VdxXhub/xyfbDBxs7XYBz3fhsz+sJzRxErNS8eXWVwikm9aBeaPMWbUWY1Durd+KvotTjPO0djOczY5PHXzdF
# DATA AxfNAaZuytElgrfpUprOnY3/4Ym6XD5QkurHG7tWfHQQfwrenR4QBPjRAWA3mkNRXjYhtE6aIftE30dGntkVt61WcpI1wdYJN+lm
# DATA utRoQNxW6/bw4SYYEUNDvqGgHSIIpYYiT9bXGVDPFQlrGaqmiRp5EFbwh+xCciHvNkGCnjrPHasOQw9GYkZovwx8IWDCWvoIWGld
# DATA HJE6uq1oFE2qpp78yXw8Y8fgzJCG4NDYaPtcoDlW0CUGW5YkVlOpzCSMgr1irKmLyYbrgc8GQT1XxJ/nJ1UVVn9/BTluZ2ML6IIU
# DATA 42J7h5YP/bjMvKu5UEs00/pregzyH9uneZmlTOVtEwOMwTVpwuHKNBHz1fe2tj/dIsqqJSu382K/Ffu6+o7ZesZ0ejY6lIowoetq
# DATA R3Rdy+kovjX1d6C5QEUSDCmmcIjqt6uUNjJYmET2QGlzCW32pztysE4EzcZn9x9+42puVv1A5E2JspuVvzRsvJD4r46G8+LYBaqq
# DATA 2i6uBcLTLfuqKLN2gQ6al4NoQd9x++DdXhMRDOz3kY8KxY266GrR5gQXQNG6AGrE+RaLXO2onlryol1L60DgW2mms11lwQ2W+6E+
# DATA OBkc8tTKzpTsAjh942lvepaQ9VM6hwr3R5z2BgD/godpE/5zRzGS4/wFG1poXUxtdX9GIqrgCi3e8kd5gcqR106zK9G/MOl2PDA/
# DATA 9jWTCUExiulh16ED6lAWs24JabCUrSlfBTSAiS+1WWJsZdgBU87sBH4RNSQ4E/7mTJsGprHSpCk6xrMXV4Gqkwb3SJPLmUNVaRQU
# DATA nRbkk4fH5fnkjR1kmh+qO6RA+J+NZ6ifo9hSgIPlBILckLoViuSA/L7l3qimEPc+QZLLBZqT8aSWeRtel3VjpRyW5NhrliBjzgpS
# DATA /aUHppT/0XffKAeExPWDnJlOgcb6qeBtmG9d/PIzCfHIwqFzva2oTyC8RIG5tJRUuNHGwPyiERd0UGThEr+fhB7mrVKPs7hwt7ez
# DATA EZpG/TMFSP447OQmjQQXKD4EsldRKbRYqS+H41MdEVzEUDhkOoLZ4Hmu2YD+3Z2Na4xmCjFkau/VsrIJrHY/wsV8Ha+sMgtQHGbF
# DATA DgxX1KRMSW1Ecd2MOiv/Xh9l/T1LXLgLwFwd/7Ic5GUJ+1WJcVHAHXsBEA2iX61Kl8crbkJLHd9qO10pLd0fPMsLoNQcFdMsjnu3
# DATA 3r5bK6//m3CsiALsvIazRex/l3DAKFnbN+iUcc1dHvSB0A8GozEeQccnQn6hfmathR6zy7g4lJ9Dm5bX7XnlZ8RwzceL+3jACAHS
# DATA ueRE3XcBqPFu3daULXYQ5vXBGltL5ft+nQmyR6c5n4APWw0bXvyRndkG6YyX+I4UXmaC1r7hxV/Olaeko9+6J8+bHH3AfhA/0HKe
# DATA cDi8B9TViv6qyfjnqJqgVGy6hNMDS8geyTaXOK1uY/Eoy2T/jL4GQW5chY3xYpeApo5vewyvxBPXHdOl9N0LYxAzV9GE2KuqV9w3
# DATA 0htwd2PvTL9rV7SKfjEYkVaWtVqomEW1lrXZwWt1twltd1ezo9rH2HiHk7M78BEIiuA3Fxnivu34MtZC/5Mg6MdoG7EgT0QHZ819
# DATA FDEMUQFW7tq5D4ZgbGXOBxGbWWkbuBreeD/Z+CwcKJZbKjCEIgb2rOrTarFZPhqMEqfDoZEtZmCL2OuxusrOY4lLGTVlz5dwWgSG
# DATA k4Mb72Q4PgNItZgG0r5VdxkTPetIwJjfaIrBsJEN3Hi+ptOPuYokqQulKgIfpw0kP15kSRit4rkG55DeEevDLUt/X9a6CENNg4CX
# DATA x/kUoSLZl6QE4jvOdj58svt56DPi3OqlbCuBkKqE6oiOLjZDUhsxmkXypnIs+knx/HA6C97SYwyTVjKL6/pNrx6qnfHhQ0hGs7aM
# DATA hi5A1nKuFsukcFHzIn5vfRgsVjUO+2UW6ep5YrqqLwicXhvmRxAFOXh2PHMZbXFWNIESK1pz4iSaUgx2/iLN4hnuCVdrcMBaYII5
# DATA aN5/8PAhZ9mYF3kX4Q4Evs/RfMQ4JGZLcRWEbqk2SG92S20rCwGpOmm+KkukaTukizZ702fYI9DGcd8OuwhYaX6B80d3Ih4seD1X
# DATA 7ztuK4AUA5H3baeSUD8Kc4/3Q/ijq3W9+i2tCbzGv7oRJapuseZUgIIxq/ThBeXfrDvVuKXwjS52C1PUrZYmUGeA9L4Yn1o1WlRr
# DATA 6MMCENpr8gXsfr5rkgUgTTO/th9vbe/tPnn8+KJiDelg8OGpHaK7K2j+FB81T6wJBZM/kIMkKFiKmTocMFOO9lq/tztRMxdT3lML
# DATA izcxzXDcN2MD1Cvre5vbW6Rr2RV5sZc+ZJEzsvBwlZ6ehScoOpr1ve1Hm/e72pis+G33ydb699c3H4I7ufQJ+laO27JHLjh2tOyk
# DATA mME/g6MnNwwUE7+7JYYjcxS9KuUxY6dgPmdhpW5pudf4kzUfzdWGtFYdx3BVFx4jAzVVyqDRloVCZeyYrYQs9mr7icxbPHPSKOCd
# DATA RrYnXdNu0U1/nbraXO59YkgGYakgfJ8QL13Dp3FhIUIhQBeiCIpkarCV6V7eTFJqrUjhbyOUwnXOoTe6vbaoBH0p6TmI/X7lBRsW
# DATA dGnrPcLvlwzh/nD9/veePEac1qqQdMqdFAjrcRXAGDAjwVKnyB14nqHzlfg2sERHVQPT3qm+ZpfcEZzbgcXp8dxGqm7+YcYFkana
# DATA plgxaRis89NhriQtZwP1pofHYBdolekfuIDqq0T6qdBIvAGdgu2gUSHUGbHu29YlMIpRoFLgS73tKNYQ7rgynJJqiAz3WsuH2HG6
# DATA 2pcX9VAdoScEp6wTZDquRbUDXHqxeoALZtnyGgI6samUZOzOsqfAuSRTGIO/DWXhksMRLZ1FEpSYDevRAogakKcbyV3vNCSfKLZY
# DATA JQ9PzCKpi8mXq1QNmxD8wVPh2diGmOaCwiun4FaTO4ddcJF6Mht/kSsRcjzs15NRfsqIp3VmURK5Q69DjLSt2PwKJV2nwG7RtCPm
# DATA CRZhAZT7+XOYU/GN+3KpWynNMerDPt/d23gkZEC9PZwm1GapCfQycAHCKRJuDV40PVeD0f6rq25kT9lKCjVOfEubgJVoSZcGG621
# DATA IaKtZE3T0VYlPasHwpckZq0IJdOUuIVbJvyc9n4reZ2jdJH5vkOaP+l9Rs4yDg9NT09PKYQNNqEiW/GdCgXUi8vFMTND9OYX94X6
# DATA m48Qy0uctAfEBrnbIUvGsM/TpuSp/FT9DQfOmUIos/sGZtCrVS8Kn+2UDjc8wD8uZAyW2U3Im7Ubr4d8eCO5tWgGzRfS2q799ZyV
# DATA kzCE5NwZBXYimehoMBoUx2X0zNGD8g1CeMzmB7D5fekLd47M5fQsKOI4B2KJGGUQmcCWoShB01Hto0tRkW/T7ufRZE6uBnqlO4Jq
# DATA ElVDJKSYU09SubqeGl//uFwH2pBj8FS8wRmqaNyo9riKOs16Fol8phuRy2hk9CIvct3uvyA9ZlFEs+ks2kpUzQ/VCRmhr1zpnpUq
# DATA SS4emv/0iytbALmCeslxfH2xm8iZS8eYajHBqgv6ZCRxS07enEy+hNkOO+sJqYjDGVqxqGgWl93FYDsaLl/ugpjkHl6iY9L0kgJ9
# DATA HNnPl/BhFTr1xPygRYiI/NHZgsVbQqDHYqWXCFrkpW8RXNy0Go278gDvLJWU6KmpHreu8zI3jr2d9a3d9ft7NlpJw6HHDOL2UoNS
# DATA aentyb06cEWk+lyGb7gbc+UywmjkU8F2rIhoOctCrpe/mChRFiMkxT4Isqc7i87g73TxhHOjK3nNdekuox5ZdBE5nE9Rh9V+LRmK
# DATA 7UTPNXeCNh2+V+ffdvkzbZiEJFVQ3viTYCaH+HQG11DdfXOftOfdZuQZ4max845vcGbaugML1f40r66oS0k+BdFZqRJEqnRJcnc4
# DATA YsAlVARcV9/MvZFsjIK1lDgJPfB08AyDwdyj5X664hrFw3FRLVn1pr/kbd+esWe5I8fp5YVZpxxcPBFRO4i5EfFI5W0o3scr9NOK
# DATA jW4r9cQ/AL4oHT8mcN/wRskfeLu6fOx2W0au19hV22hExkX5NiKMip76qHul4mhgqqf2TZ3uxr1EJwUFqofnoYIW1aNHBseM8y63
# DATA 24KJF0tUoeG5zFAiA5AkEDu4HFdh28z97e9v7HwOIeUfPdy8v5dmVXTLDHfx8QqHFa5kuDhk6ywhWea0mz5h+iX+eCG1rBzwt8kb
# DATA ucA1w3DcVM3lXGwp9NkIb1qcRVBHgVlZovKIsjbClmb1Z1Yq/EhjHc6v35LuAV/XpIXQXwq+9J3zHYSVRpp9xvau1e8k6bN8lE9x
# DATA S6oP9Tnx9D7GU7FlBDbju7hAGLnQt2R1SZ4NekOKttan1XHD4YflcWjGJSMe9XWZOGejc7hMqLPu4BuK9XLUNDrG4vLhXWT+MAyC
# DATA IQPA5SoWuHU0mGKQyQjSM3EJ319C2/mxaHmCY29R/C8tuqIE2IBrY9h0tfd14CDjhW5Rc8uGbsXCR14TBjsEMH6fbIJOZMk1crfV
# DATA uUuyJQcaaPOcBQfpScxvEBjF+i1DFiuqioWELdcjx9Bc1jFn7KjU078CZZzpbT0E2stedwSxcOFl4gCqfAwBlC2fPo/58rpwflpn
# DATA 4DNV17a4UjIZrKTMwgpFiC4zA3gzL8BuYzoHOjaSUcGAwPHzIrCPGEfEGvLm2IHPcPiZ4VySZXCyVsbnEDcoH6ujnU4V0RyfYHwI
# DATA xpxrcABxUZMmyEpUD4geB4UjV2VoEyTbi7jC605YtZh5RF4A1DVz444GBBjUkaX1UQAHtLFrQOrsmjkOO47BzZ4Nq8qJuJjzZcyW
# DATA XlZ1bcO/A+21mpWY4toJQafptnEuXBv89iUDU6hKqpCEKXo+sZS8yrfLPaMC2xDhLUKPhSjn3ERWhL3ab5VkkTL3fx0A9Txn9c8y
# DATA xirTKf2df1kRkxyl3kuQDELYCCiGuXtFw7kkuTC9cwNmXJogConnHUkmRBF+1rnwYz3khrryBlpuE11K7RjhA7FrRmQUcRVqudi8
# DATA fOdJWxfZvyRl0RTBW1AOnzsNlIW+7Xdcl7b6cl+ZSL8K4aHuf27eOOF/pR2o3Cqxez48YxQnZzKuMtUVoFGE3D0eHJIb8aCvPhwc
# DATA DfIpmnLET0aT0t2vLd4kFrsTJFN4Iqprt0M+nllFZpEPtV6/tiS/9+gN8X9OxdikIdZ4pARvZlhmW7BM/Eq/cW7uukdRaK1Lw2tJ
# DATA 8EkHY0u3IzC2bGz/FzlIED6uT2D/j3DYSi8AX4b13YRYSRSmBHE/uywq5aw3VXceDACHft9MArwMZmVU0EDql3ZAwhvhJ6Ynvuer
# DATA heC6c8cdAEN4WNy6cx79DYkCxICFivBSpvFneXP6bDg+qKU30iy7qAPyX3vYOzno97BYy88AV9e5XGgIMV2tj6EyylkxFrrzVLhL
# DATA ORGuLbONbaxrS8u28cBojnlsaVhBjwyWAX066rjFG+OirHV22JK+GQ4pddx+zAyV+P4so7yL+v44hgqjx7kW8RFZNvhcasMv6+jY
# DATA dSyY4lGQBVLKV0wX+6mQI6PcB0lgyjehqDgW8bwrE8/KNp8jfUXGZOUuPVNS7NJYipgyPLysUcG6US12bWul97MoNHv4dbkfQqT4
# DATA 0jerjze2NnbWhUH5G71cXfX+Ye38okdUKvMiK7ioiBuRjWqI6SU9KHRlGKZzqfiKdNmrD/geld40M+dSWVUu7iFVBeljPAm6jze2
# DATA HrjoutbeUSIlX0a1E5o2IhsWx7ek1wTXtNQ47f6OkEI2WJMgVG6Tj7kq0rx4niPOeE1hbTIEvq2fgT8ttagH9lrWcKZH/a63LlFf
# DATA fr44U+OL/XRsxJJswl8k97VcLT1m//rg9dhpb6G8aeO1lmVhvGmsJbLu9cF47zuHvpqv0fevqTZwVQbeNDpXD2/SShyXsU6Hy9kh
# DATA S6UCQk8HrA01hEqEfe7mH1Xy4hRdpZ7h38316bM5TPZjfFMTsNLtdJMYeHIwH/UVG08U+esNEyCyml0USBjH81mC8waaL8jAAH0u
# DATA miYRMtQMiObdHjdWSxsNicwGmsv2Y6NIKPuCpM3KMgKJRU1CT82MUbNWfkez15iS2+dy/WEJCNjLIU0YCRMztXGqW4M5usJnvG2W
# DATA 7qAmzw2xiTQfRgg2/g7/gS8L3DBZNL04vG5Cx4PzTwc4VAqgswV+xh0P3HbwpZN90zoEqDcx9uKX0WKo/s1K8krLHA+b4mntvKqx
# DATA /MlcdaZIxO5EohidyrrZ+2YrQC+8fRrMkyNyuhNQd2arXjoJ/CaqTA3t/Ivn2c7ZcvPlTw5/37NT2E/mI3U3g5mELQNVzwtFVUvm
# DATA xLGZROdEG0/whzVeyC1QNSuT6UAdCQHNTE0vg82cBaxjdZGhK4IcEnTgPMUSzFTwb7j0h/1RcjHcc9uARFDM1HV+GnRoTZF8c1xN
# DATA ehtQxtmULiJBgDmpnZW4ndWpAtIGwMUV8Ym6XVR1dbuwGt0u+ylA15R8O6shz1ET9ge/v/8Bd8J9pLWUzcnZm25jVf3v7p07+K/6
# DATA n/PvrbW123duv6Of0fO1tXfeefsPktVvYwLmgFKhmv+Df53/8zPGnV8nNdf11lr9Ooos11v759cH/eut6yggzhSdUUfuev065tZQ
# DATA j1/+7aufvPqLl7989Wcvv3r5q1d/9uqnr37y8ufJy18mL3+n/vrtqz9Vz9STl1/DXy+/fPlb9bEQnKCK/1O9/ueX/6AK/6Tkq3qi
# DATA /v0L1cJvXv21KvLy1/BKNaqKqip/Ba2p//uVevrrVz9T3fip+vdv1IdUoyr+21d/pV7+4uUvm6p5VIVdb51f15lfVCfeu9YfI+AE
# DATA pup4/+nT0XvwRzJUklr76dPr+Uj95/33jvNe//33TvJZD/MqFfkMXqIWDt/jGzj88Pj5ID8FACb1p9bEwePTQX923O4r6fQwb+CP
# DATA urY5NAolNObtNVvX8Ww2aQCfeA6f3qdaGruQbW0wO2s8Hg8Hh2deAyzMNYrpYfI0LfLh0dP0XkJT7j+cnQ1z79ng5JnzBJ3yWveS
# DATA 8cEP1fLzq5FiflD4oFfkDdUX8QjgXxokrtmn4eyITeD1fz15PijmKD3P8oPx+IsEk+woafnZMdxtjhVDOh4P+wWy1NmxkrB7ir0m
# DATA xQkI4HQpgTzZCejV1XPF3k6SvFeAIWQ2BubaTHZn8/4Zfjue9gcjAHhizFolGP5/7L3tkiPHdS36KuWQJXZrAAxQ+O6eGZ7hl8Rj
# DATA kqI5lBgOkT8KQKFRGgAFVgHdA40ngpJs656Q4+qEb8RVXEfc4zg/7n9KFo95KImKsF+g+xX8JHevvTOzsgofje7p7pnhpESygUJV
# DATA Vn7szL1yZ+ZagOYTUE9yrtnU772PmDlg0hD7VLy/9f56EYVz7zgeE4S8c1tuusM7g5JwjGJEfSkZZXeI77eDlOwlvY3rlfT4CL8x
# DATA NsW9E0r+Nl289Wgy5rfaKXErpaMwnK9LD01Q6afpBR/jFUX9mDQFyPpXbvkJ7sAEIUzu3bktN9IH7gnoJhApZBPhYBIet4cKTp06
# DATA y5iS5Dw9jGZ2br4FN4ibHtAPaB1lB3duB9Lb8Fbr+R4mKLniZIuISCbfKpTGNDgmrBMF5XHQk2p5F/iLLkdHgTI+vGFDej84DhP0
# DATA Y07Luisl+4nC1Nz3YBagA3vqevF2mKC59wPY40mcPOS24VtvU35UpaLAAjEHeFTXzx0lKJVVxQyrSnhCRqbavQ9HATXhDNjaHJ0j
# DATA E6fPhPmmFUq+du/OjG4LPTxL3WPpjYJj+hAfI0oMvcIRdwAIUPLPaA2Gq7DUuOLRszT95o13hOipt83RxZbxAk2Hh3XAS3ddeuvs
# DATA 3p1BdJzlW4aGtGgZvcV8Xugw+aZ4jcCqfk0vpPkzmH1VRRdSwUJkPB1Qr86lt0uj3aa8ws6lttdUu7ogle7f+0HizSLK2GJGlURD
# DATA y3BBlRLHY1S3j+p+PRj3F7zwORzHPIsIA9lJ7vFo7w2S4AQjDnYQooapvYxxeIM4lKYchHPwItJMhDDwAn2LMo4VZqbIYcqkfkxQ
# DATA P0IwXWr9IvZnynsbBnfvzpCmBLDEWb5HkXXZVYHoscw2kG6meEXp0Y33dNvnspLJp+GZ+zyyfyeYzA6B+4+D/hIZ8v7937wL5V9a
# DATA Tef6NgYl9Cfly8npZ6913t55+/O8vZjlJZz8Ffv4y7n48z38C+Tgr9i/7+TeL+bdb8S5i0XaxTcO/fnpQTzgn+87aaSP01B70Pva
# DATA bUpYkN7I3l37T7vIwDVBVsx4qI5aUtnJrDg8o5pIVUE/Stj5ciCwUBFcPQxptAtOOSw3DoOERQMm5LTJssYldsBUiGgSDrzeIhrP
# DATA UQKMj6kUmXL6wxSPMNrS+dMlwBsyj97XeCAtAgKBA/F0vKx4b881hutDnRweHxVHbosj1tnyuIYCwQAehsOUnEU0SplhAfp6mjJj
# DATA kvcgDB96n5KtYFuYXqQYheMZx7yQSS8YDtFKACTBMJwvTQn/Jl4kmY9WRSOkk3rJYmqgZg/bqsKk4r2pJI1QpSjHYga0ApyprRA2
# DATA njKGoRsg1hADJNHwkOKeYLycR31GN1S2MJljr8ARFSHAPg69iQ5p9Udh/yGHTnmJiMOnucz852f/T6rKimgx7y9K+/GM0mE8abVZ
# DATA xXsd7e/x+j5za1DBlii5SgtPIKvHeEU4oZYa6kQ5ckt9PYhoLBqHJcaB0EsBUJa6nWY5pz4x58amZ+gOUyMeH0FQhjW790Z8MhWY
# DATA h4qUPWx9shjsjStkTexUbkkBwimr1MsxwvVDMfRRnErTYvdiwhD/YRjOsk4d9PvA/uMYnaHf5+tHSCgCFyMonrgyyXsgnbTivRfz
# DATA fQtuNbo9TLjJUJemRyHRGTI8CvUgQebzLkabaC5FoKTt7kI1tiDjZjNXvVX3yvARgUUU8YQSM1Ux5MlLriHfphybDVApaESw728g
# DATA A4yHgyzUQkmkT7AOAmSx4r2GwUf2MKBJEvjFkMYWZa70HpwU49/EpBTav/Q0Zzdns9MMZ0eYfGNg/zJY/wqgfh40Ed7/7uNe/Ijg
# DATA y08hlNNjKy3TlSd46DEhnng8LvdCmgtHcXKQTijp0ROk+3gSJGQNB9VDrJQcJQj9HBwHyV65PAtmYbJ/2I/H9IhcIly2f4jx66DW
# DATA nj26Xau0mp78grT2D7GfnYb8k/JJEswOemSBD8tUtsGT4LEkE02pg0TzQ6gIlBfYpEpYLyzHwyEV6KDi++HkSXAwQjqP+Z4BVEe4
# DATA k5TJ+PsPp9R3D/zZoydiJKVoOlvMS7IPrIQn4GsecxbVu/SdFfn7eBCl5IaX9DO/ejgOHx2Stzialnnr4EE/hLj14U+od0bDZVn1
# DATA L32Z5qcEWuBXDxqN2aPDmYCDA6oJGjO9WqWGv4fSAge12SMvpSnNwLPqb6WiMXhM5/mapvLqy6o1k2AQLVL1s3wpUQ6kPconkqdW
# DATA s3pIU6mU0pnFrNJ9WKjGA0xgVJ1UTBfTtZNdeWxlk4apaSo7r1bMQSX1Y0ao2DWehoO7WLz+5PFKQbn4dgJiYiqJA2oZeJXB43gW
# DATA 9Gk2eFBpNnVp1ByQjGNIACEtEx6M4IHUo/mLbBSFa2IihYvaYIr3LibULZb5q4+pa8NiDuqFRuW7yPblZ23L1DRPJB80Xu/9mKdI
# DATA 7MapV36yb11EU8af7K/YMM+kD2rV6rdzRtcio9tgXXj9/u79ODNdWG6lbRmuNra6LkQh/yXrouRfZdenrnmossqfxYjLq4MIdbty
# DATA Okroy0H1SS45wuqfPNaZqz4xFWLVQq1TpbTJ2KKfhgeMnMhNPeH5kenfR0k0ODyiYahS55Llukm1KndXuEjmmU2DASfTRirF/m+n
# DATA 2qBUh9B3oPZ/vLWNdOlqFb+pU5UKpHyFR+TFH9sJt6tV80jVqzTokSejWmnkl0b10kwN4eV5PKPHRzUZ/eR1mF8BJktCJehDw99N
# DATA Znt+pYFXl1qV5vFJqVnBl30a0asNlVNVJ/uHY0JCZBIIuyID8isNCazhUSpXqvUmPXo4CR6pMtRa/dGhylQvpv45oYLWOdP+bpmr
# DATA yXBaqlPWfK54ZK3WOSdrlBe/ierMv5vfXJc300s8VeuUYr2YYP5J7hlPUMG6aK12f/QkmhyV0uMjYzWsuXZo9VdlIMFiHj+ROXGJ
# DATA 9yuIR1ddBcJ0Nb9KhlzChGkPT3plr4Ux3WREnJSd0rm2WnRcHC4n3z8/CcMpW3Kt0iyYcq3aNMOKqbZ1lvukwtELqcu21GVD6tJf
# DATA rUtda36VDGKtH6K5RL5APC4wesB/pOP5yrXy3yccDjm3For9dNPbvUA8l4rq3wUE/qQIPQ4MUjksdMsnFUSDHoOmgW8cRo/CweFP
# DATA yxyDoXIfolOWa2jlQ2h7UE2jojcM0WZYQDk5ZXFBj5EKnnxSIUgT68GxLOqELbRdftSj/5i9bxh7F5NpelAbJh79u2l84w7K6XsV
# DATA Qg70Gi4rD7Ea1mRN2mhSR5C7h9HRIgkNkMyu9gOOhlrpVDp+kvVPlKrS4deqqcT5ttApPF+TPlpRgL9QNc1qZtZ893qbVg/zgJTP
# DATA ws6dya5UGr5Xhr+mnUt+kUeDYf4uqjq03OMd2jIJZzQr3KuXyM6pUfaqJWpZGjayHD2p9INk8NjyLJbXabGrL1phukiGOCx+Dr7Y
# DATA Dkflvd7sALP/cn8UjQerxeRbKgiflyqTBU1KH9sAga9QQvjdNp6u1OEJtvfbaKC7tk+th89NGmQb9G+d/m0BWhXaie0z1wAcs8t3
# DATA lw1A3TgYJFIYDaXMB9P5SOpkz5/ue7osm1rCX0VtTyomblq0dRoGqFgYJMwtnkIDUoHG8cO1wuvjA1JErNJycu0O+jZf9Wzn167i
# DATA OpUnmu9io1SZasTRw0uul7B8zpMKYgsG7fnXaZd4Ey/mrEJE7VsqAt8u0AP9tT2Q05JNhY9zg5XAPXuc95TNbbEBVTL2H411M0qr
# DATA L9RlODoZ8bFMjFYHNCnjUVTn6ICKMl+aMrInrMj29xzGrjQ1albdz5dhRcci1yDthl266iHuKvMCjnpLFsccR493gBuFOQqNHDRv
# DATA ivrhY7tKivMx3R119xC/W5FGoenlkQWiTNarO7gJedYLMN2g+eAORpKzDc988/ENmG61Q9g+JT9ee9XdAFo+l97Mcszqp5Sc+/To
# DATA cSFuQB0kOCpGRwTabrFN00C+TCKTvM10WquTyg1dsxcUsK3uSSu+tYALikO4AAKVpCeTQjxyULPmWbUGj5TSFbKKLgZvBkE6CvMV
# DATA /ONRNBiE009yHegvRIgwmM6fUHd7bOJgjxi623MjzA+y9zXO6fp2VXY2dexC2C2YLk8Qhn6CtRFp5WEwicbLg9cJYsXkl0sfv/JO
# DATA 1NN76N+Np/HHr5Qm9IfTzfd5qssB+eFonFrV5O9ujyqW8rgQlSoGrQp4Xb/Ty81uuQurSdR53fUw7x05x76a+GQp1m13vw507gAA
# DATA iybfyXJp9T7LBprwr+qGXFiDZyq7xSdpxM6i1YWZ6AZzqMyi8bicxCfno2yFqefhzLS6HkYb2U8YxE3/b6gBeo4QHqdX7AVP+Cfd
# DATA cDREjoNZSqhEfbAn0LYFsmOej0rzgUzLuC4OkJucH93JGOfbsNaTCuUgfMwjuQzgB7Xb5Rr7RitGZIEGwQzxYj5bzPlkQ7GyZE7F
# DATA u/3LWLZZg2ZxzC2Yx8lj7XbXYVmxaD3QGYN+8l8m4SAK9iyI1qJhbf/xxqCDHWmotzD2qqhCvrcoTLLqndhY5DQGprtSTbbN8Px0
# DATA 4/yz0CnrmLnaVZmfT5qgS5PHap4bXQiMabC6OT/2y9dPIetYbMjPEHeslhXAsHla7g91jLFpoRT94D17LmWbp1+AzxrGrtpFo852
# DATA wXVY0ih3Y344LCOhF/bq3axxchMKX8J0aqqZdw+7l37n4vIgsmb+wwM5mZIp94yXNNNyEg4W/XBQnsTcLPKVese6NTFO/Lul7x7I
# DATA pg/6EAzRb4JpNMlCRpmfP+RFkWjNLzobcspH90XphiW9GFUMeAg+5tZU8MMK+cpKnTUqMApQc8MezU8fmtlG8aYnT3IrhnrXFnYI
# DATA 0h/v0WQ85bVP7Ms7uH375OSkclKvxMnRbb9ard5WG7ywgei1+BFurHpVr9Wgf3jZFxbvyQZA+s4XPRnIsu8JP1fz8XlILoj3TNWr
# DATA 9UGji42P9+4w7QnvFnq31vJq3VHdP+58328c16oj+m/n+7XWT3MPD/1hfViXh5HF/KpoSh4yfPpCdmgiT5N5LkE8Vvvb+MZsMxYZ
# DATA bm+JX3jfXLa7Tm1+MlftReeDbEeP2QMQDngtfGk24FlV0q16jUbTq3cbnt+sjutV36t16uV6te3VGvV8xQxag15YXa3Vdt2rd+o/
# DATA qrVbY9+vlbtNz6/R49XOMf19B0k3q34+qXA4rHEd83ThIZf/W41ms9oMs4tl0/T1lZci1U7tuOHXJtWyX2vgleVulzOjMuLVxCou
# DATA +Qbfr3p+o3Zc8+vjWq3mNTs/8rudn77bqHe9eo3Mx++Ma9V2udH+kd/q5IvX6XfDIFhJst2kWumOan51Um5V6Z9jfGzQ5XqjM6rV
# DATA 6HKzSf8c08dCznutXrUxXJfzxkZLVdsXyVAPcELxsYoEHygLP+T5/YHqLId6anvwrVaz1avjgok+0SP8v0MDaFav+AffCmthM2wf
# DATA qhjbwbea3Va73TwUhHHwrd6w3+njCQ4708+DVt0fHMry/sHHrzwIj+LQ++HbNF34MBgR9izd5+1jKQ2F5TRMIjyrh7SdbsfwVMFu
# DATA S4JM2ZB+IGjS8/NB544AAXO78UZqfvO9kPp0FJQk6cLS3GExEAZwVmpXGscnpbYEwjhhtVNul+n91vgWzVTzKRYD5TbMUw2z+oCO
# DATA oef9RO6uWQ5VCuTkG+B/+hF2Ej2+wPJAthYgEcACLJKgVfVi4MZDiLa4ESMfFahuBLO50pZWinYeuFORvRUbY9hwnUjlyWpf/wm6
# DATA +sevYPceDRJRf847yae8AdL7SxCXeXfvmS2QlU8XYbJ8wPsC4mQv3bfuNTffT5JgWRkm8WRv/XP3x2N61HpW7eX7q3AJkkf9DHp4
# DATA BdsBKbc8t/RueR+/cmBncBJOcMpbBM7eDWZ7nKhRJWfi5IfhsuQNg/EYxr3vPQZxAP1XEhBCft5T9kAyAe3rt6mq96xM3QLX2f6h
# DATA 0S9mHRd66WI89l719iQXlVGQ4mX7dEldoaTkyoGVgQMPRz+F04Bp/Q+9Jzjy3B9RrtQbLpIiHn9il5oP50uxlSjtY/14Ko/rHw5V
# DATA XeTKn24of0nyDSuZHkXDpRbIMtWCLTZryjLEIfHVTAbLPUye901ThKDC/cu9j1/5lkR+P36FkgZpUTiGGGwFd6vTGXQjvh0WkhzF
# DATA JxvTFDB64TSni8leNNjPSvPeYtILkz1O82PQC9KvFV2buUcHahPpntDCIXHhxaA3ffwKvt6m7hxND/UxFznj8kqW+0WC7P/wg3cq
# DATA suPyB3w8hL6DBc57DVx8P0Y6n5S8x0j4CRpDHg3sjiRPvzkOmXfj41cCroaggt1/4L5Jxvim84veRDnGpf446j+kPoWtpx9GkzBe
# DATA zPf29tHHkakkPCZQkWWK0oHCPOFXVRWSFaxv6FbAbAIvt+spnmJD895wioKjbfAAE+pNQBjy5jFl+h3F2UJppIveJKKGLHnhMTfb
# DATA PXqMP1bAPkN/35CNWXuqqTkhmo7TVOhH0AmJ5su9fUp/ihueqKz+JbL3YzlwERyHn1AmK/Tgm0F/tKc2f/KLxgSa00BI7Xh0oQzh
# DATA K/Lz40/UG/9CRsAo5b97fAO9UT/34090K1H9Y3c8GED3JX25vmTOTL6/Ql5lvBiEqcpGNiDSr/Q+s0lufl+T6KOFra1vyNoD7rR7
# DATA S/CCmmfyxo93vkqG+UCKQwOMfMZ5oyeHOqt72eNr2obtBe/TxbmKqtKfd6gOKoDcRaCaprZ7x8gFVIrvemtvP/B+XKnw50Fp3R2m
# DATA oQgBpygm54OHV6swkulcFWF0y54x1Wr2oS9mA72ZPLeBX9X7a2rb+/o97ofyjKTFW9pTtZ0dZ0IJUByHFe7hT+TfvHmbBa+8jceP
# DATA MgPnW1LdbPSTqRTz8OYmlIepDU0qaEQksoIBPn5l3U4+O1v8u2SMP0oGuBkk+cwe5Hc9Esu3dSbKJ29sG1UQJGPjtfDLtmwfqLx8
# DATA DCrQCWEPsTaThU2Ws6E+dQaU9eivhO+mRzQZBPTxGMZ75r10sWBlurdssKtDc6BivWXBbDK7Ubaj6wdw1Xho/qZGcrmBvD7NrRiM
# DATA 8S36e3G4l675tnCimurnSmYmZE75ValF72//lnINg6Dxa7JHf+J34pMweZ0qb89UMXWElEnc9CtzTxNKQsHZrnFigu6rHnpWh0Cl
# DATA 5o2OLtimweSNIAGi6/agmc9NZolcln3vO9/x9nTW7t7VOUGmOCFjAqbe7t5VRYH94hZZ1qM3/wVnQbobf9yXsty6JQ2lwA5WDnX1
# DATA 85cM7uDbvtyRJSv1gdGxmnkkxXgkbYgbTCLy2766p+A+JC22Us5hmLLjoJbXLbqmM3I/Ql+0jALFMe24tQPnHqIXIY/KTKmSdSL7
# DATA eYvDjQpx7O3fvceY8eNX3jKHwtBNbu0B9n38inQ9Kv935TvPAbm7z+O3sK1uz9+/hQL/++8qH9P/pm/oWXIczznU6gVzr0YzlluS
# DATA AB82owToofXvIfB0O39r9q4av+s/fmM9qDO0w3P9iXRumQFmBzLdwWx3MPu8g9nuQPY3+kC2l9turM5BP9cHtU3kjH/OnQAcW8e3
# DATA H8yYdQ+eLRpA1kSf3s5u523FfE7u+TrP/aKcajyPuMUOlHL+JeJ87w6NtMVuqBfJkA2zUtGR9S5rBU8uBGP+lj+oXly8ki7dj1G5
# DATA 8qbltK+zoeLY936wsvbFMJXwQOHgv/UMf+FycAXM7nHTHlC7gw+G2gt4KJkvsanYPD8T3oB0FPCJWG1RntpwQdNCPo686JFf8xDV
# DATA 9TAHoTQ/5XzwLqUoTireD2bhlM/5DvnsPj2kDvOzsXqU1ghWRzbpyTYEFnzC3fRmaDVQQlPFG7Aj845XiHFrHgE+T8zZJrRAIPsI
# DATA 59IMDc9f4ZgzDA6nu1kZwnt/YcK93hSXmf1I3hHRT4sZYENa8YCl+MeUIVU8RJCHeswASE11G4LLMVMADBcJoYjFKhvCN/OwrUnB
# DATA oTeH3s5Db3kLc/w6jl/norBtI0C8Lt6dB9jCZtFB4DWIbYI4zzDwPDuOt23uErv7PJuuLofkeP2D8QcWRdSWHH2NGxuDkOBYjgno
# DATA SlZRwL3J/h2JieoOOOX1KDSSpGaeM8NVdoWjYrz9o9LkTUSaC5uKzxuicHES8H6jptpMEs5491FFRvbbnMdCViUKYcwB33bIqH7K
# DATA 5NNcMNmsV1pXmE2JjNDPOkrDF+5IoFVlSt9jMmUeuhPzgJ9lzseb79UO/Oqd27FChcV7muqe5pZ7alV1E33I7rot2cqKorC6rk21
# DATA CkYPZt1gblMeEWzgJxhIJBN6L+8JVuVUq6HwXto0s0sy8kTH/KIZ+em51MBtSQLzJ1Vbsk5rp5Jd0jvUzJV7FuAMMCGzBgCbmopB
# DATA o3T7BZUKxC8GUL5LzpDGZwGNOmpt9X/42HDKPZ+BonG0USI4suLdHww8PhOrYEGq3WeGIb13sIaiWD0xETCedgH6dQn0MigVIE4j
# DATA Dt6IXRj0ttliPOYfF1iGJaceJRr8/zANhXlHSGyE9yfqRVTFQlWvSaS0zWPBNuUsECwBsGAojZEI85ooxbSQijSVwU+zXDFeH4NA
# DATA 3xrl4AN7IfNlcqXxAC9Nwq3xzUfNtgN0wNkB5/OAcwEgOeTskPN2OPwcMFZ+SG/jzpEKZ14wUL0hg80FzkY4F8PzxoyID8M5Nej0
# DATA SKjt8tSLoi0WD+G3YkUBmTElCh9iESQX4rPYriitoLYs3hnVmX9OEznrzk45rkvIzJBUAsFgnxL4FgPJLpNhx8Mhtn+Bpo/HgtQb
# DATA xSf0s0ctJO6S67riKXABSkvK3TH8LsaZeMgDA9e5RV8pMSsuTt7pzQOOZt5P4K7GxtOZEtlFe4eDckGfMA6INE9oxMpKBs9b5imD
# DATA bIhmydRgnPJ2MSAdFPGIsFiqR7UBNd6IRjNuJS6mnPKhFKZMKo4wIkGnI5k7CYjR8bJ4QqhxrtgFA6CCh55mCtlSzjeCJY/E2wuK
# DATA NpRQJdpYl/GBij8Ow5CKNYiGTO1HszsANRAcYg8j9iGQWc1lCwbrKNMv6Ir4hSGg9yHL+XisU4gEGVmxNi0Cg2SKuiAG0fUWSzHq
# DATA 5Rz2jE2iWwr5QZiuKaDAipwJrxKqGlMnlMpxyxOwwsPIxuiC7HWScB2IRZOWNI6EUlwwiHD2Thyd4FRFJknW+wH4XwZUiYQLGfuh
# DATA +MB5CwIT/MRDibjqkDKLncG6J/JOwZN6Kq2pTodRMuHFkXVzWy7Uh1Q3Mh+H1u8Mx0gJJhm2depBBj1ni9+pxK/lfqoPNkeCAmp6
# DATA HqSChXl08t7V5J40urLYA0NpJfltYsjUeR4yPMbUgIAvtXSwmEcYNoKEebominmS2U9lQIG+lISNCSHguppSbCztX03jE7FP9BLq
# DATA IhgjQdiqC/xGzOnPsa8StS19kQo0QyiBh0b2bYJLrLgCOj+1MrY0RGMj0pXwdCGh5qbqI4xEFSYlpCbHAWnsyAhWGGRzwzBPEabL
# DATA IpusmU/YtLIWzhfM/A1E+0+elIyGzvwIIr/J0lbQ+f/OfnH6+9OvT//X6RdKI+eL0z/R/z8/+7V3+q/QtKEfPqN/f70qnfM/6Icv
# DATA 6aYvcT+L3/zp7FenX3j05bdGROcrSlQu81cI7fz87Fcl7+zv6Dl6BrdBPedretMfWMbnH+gH0dT5w+mXZ7/Umfkz3fJ7EeqB2I7T
# DATA 0nkBZjMYlHF8iQacHv2Z50izj8KY0kmivoZgFe/NR7Ox+Ocxj4ihjA3pKJrRaDG2ohF6cMQq4izMYgbZXCgej5V/opdqmt+tojpY
# DATA TlTpqZ7ipHXy8xs9gty0sM66lrk+eZ3MdMytgHTZ5eIDY+GbNne/I9/Zo1+xwg77NeXWY7W5Fc7UCezs2GxXL7GDtfeQ0Scap5SF
# DATA GBn8ovYQkEnDMAdMR+RPuB6Zbj+dY6Za2K2spTmRhDmUEs1X9HXON7/NAc01PetZyeycXwyns+OQwHUgAS24c0kA8JIEN2/M+V+L
# DATA 79/J9V/U89+M4xfzXK2HTIPn+etd1yHGY9UAS/HkX72mvKtCHvS6yUytJKrGozpL8FIlfBNK1aSqbkqeosD2ktFyPppwKnLAhCto
# DATA Vwke1WTZQiQNxGOWl1lgpRYs6XPU9lzFZ+WY3DA4juEVlNaMzjFeIOIm7E7pQY0Y1Lm6wwwviGIRYj+AESfBdG6HxfrxzGnsOI0d
# DATA p7FznRo7u3qVnaY5u6LkG4b8l0H8VwH4ndqOU9txajtObcep7Ti1Hae249R2nNqOU9txajtObcep7Ti1Hae249R2nNqOU9txajtO
# DATA bcep7Ti1Hae249R2nNqOU9txajtObed5Utvxm8Fl1Xbaw+aw/wKp7ayuPe+kucO1q2oPuzI9flerlWNIazYKtd5odfK6OWHYGSph
# DATA IxxupOz1OdF6i2lA+pyqL8kwVUat0cqL+NSpwtdII7UbXsOvelC3qTW741qn6vmtgmpPq9ZsdnqrSjmNuteodX9U6zZGjc6x7zcn
# DATA tXbNq/6oVq2PGu3jei2fhb4/aPR6awrR7FSzQtT8rilEPZ+A3/UHzVXFHqpYr9H2R6oWLfUc88CKek7rEuo5bLGWeg4Zf049p9no
# DATA BJdRz2kOwmEtU89p+a1ae2DUc/qd3nDQzdRzWq1mrXP96jnKxstsxsYv1EVBR7vb3E3rAlV19iOl7vFJqcNIKrfG1OyPDndW2im+
# DATA TQW47dCWQAx1F44WXI3cjp3iqtyOmmh2DFhFGx/yTo5RMIhPDqoeohtVT7dkTqCH+/XqK3TY3UDztqyf5Gq9cFNurUzceUEM53DD
# DATA foBVb6VUktZFamXddkvKaqhRrk13lMwyGiZ/54dS1ZixWcUn19rnYMRc5dmNqQqjJy9AIU5lx6nsOJUdp7LjVHacyo5T2XEqO05l
# DATA x6nsOJUdp7LzcqnsREPBb1j3gMU/tr+J7dxVHlM5LvmtxLa4f/jEkul5LPWGyrjLyeDUkUnmFj0B+Z2PX7m1+g5l1IfaoaiXrN6Y
# DATA 3aIOaNBdjHMPlUjQezjGJT2fofx4yadz9FuLWap4f6POwFuH0vjgGdqaDMpkoaxvoB9e3ebxr6gqDGY2ReXFqcr80TwrM42OH7/y
# DATA jnXyzhSDhktVApnoFs75uCPo7gj6zkfQ8wfC3Fl0dxZ99dTgRr7N5+GMesHGc73FJqfhyB8T0MKY04wtRRHfRoMwSHPSLXwiGsyW
# DATA UC5iT5PScCbnhDWTCm+lK5yW3fUMOheB+Rnhy5mcT1GC0qsQQp0JH1+PaReRvzWHQdUuq1X+eoVdYYL8SbHBK+Jw/WPGZ26u8HZb
# DATA 0H+GnI7JXpRaVb2Z5d0AYqZGl895jnfrDjN82k+tMLQDUeJwJwY0uY/JXTcRuqshldP6nvq8+W45Xs8sd/xp85085iqa2X64+T4Z
# DATA t7n8/GkLqbwcNNV07oJDbTZ3uJgtXO45S0D83KZ1zX5BtJ6HOj0PkE+6zot1ViDb5LC+GQUEVbPlJQuujf/8zX835Shm3Kr/GVOU
# DATA YswZB7OMf1UtJfKetGQBigRgtJipGKZggmcuarCVRmSFLMoUzGZkk8yvSwMzeh9NYqdzOf4PPtY5+I80Dy1zVfPihyaZPSHjVofF
# DATA VczL7pnZyWfdNbKD1SZwhsuqKKZm9NFLusCxYLYUutcSAiiytl6oiTJDvWgD/f3/3NxA2uiled5GM5Ahp7qBPjyJqY8mNLB5+pRf
# DATA qiAIjUmLKSKR5JJmFe9t8vIAOZP4WAgpqAxMOABig6OQh1U0kOwfVu0UanYL1VpP3yqmBDfWLmZYuGiz/OP/2NwsaoiRVhE60H6c
# DATA 0GTE9JypmgjLZZ7m9JjTlXmV5ZM3C9CxBgIdhMF3SGN4fKKaKI8jmZqdYXHOD1qXozlA9NO3kl2iG2uobFy+8Aj3680tpcd4aaqP
# DATA gmTi8e6ubIg7wTURxxkcgwubWuaIGobXLzDWheLupwOh0giZPRY80+EUIjjSAmo20AtZuSOaCycHdsfaP7PqxNO3T1aMG2udp/FA
# DATA //e/7u6BXoeTDRNxCRYP+IRxNeUreaiQNnepYMzs5YE3WZD/GQcJ9snNQJ+MivZ+JOBRORiCSNAwkG6DFn/6lshl90XoKv+0a1d5
# DATA EA/nXg9mH6B1smENPr5HVTQBlw04Y/rkeTA5YEboYPCTAPtzlMWnaKyE8Xg0icY4b4CaAksFIfVPF5Gw1YAFkYlVpAE1I/QVdJVc
# DATA MS7VQHkQKBFNGwSaK1Ld996LdexRcwrx7EPFBONEVBnhoGMexHXDKuKfp9EOejnIXZw4twulXSKU5iJnL0nk7KJ63c8Fu2Nu/+V2
# DATA 2W6Zc5MjnWOrJiHKIw5qbVTufk5ZIF8g0rTzuKHtfY/XoeK92kuuXMt7LY3oJkXv1ZKr2ww7tgRfMAmqeDVDic3BpJLEjoQN8iQ2
# DATA gYssyKRU+1RAeAJRbkPzlzV0yVukIl8KWkBKBjsjpAhpkQt7jdUofm62yYxP81Jc4O8h0jU9gmigCIwLb4+hAreYBbXwjeLMOjB0
# DATA ooDVGamozSTqccyEEOtcWgvzHqBvDxtxwbd5nLMH2cwmlcXbVcGJOs06vHAX6tpCDVdeJvBoJ+Hgo4OPO8NH29bcOqxbh31K1LgR
# DATA pF7POuy7ovtpM0VniofPRqniJlTCee8PzIuPDeaWOdVPmby2unVlvTBbSMqWxzatLdrLG/Zqzab7C4H2wlLCpqdy4d9cTHvTE8Uw
# DATA ZTHMuum5YvSsGBXcuHKaawXeZIWcwpwG0YDtQRaaXr2j6StVs6h7oV8ue05FS1ydM9VK58VFcBwy1/p7NqLytO49Deo2ppKQmX71
# DATA DirivKlgssx1oBdXQhwLTXNWQp1hpE8VUo3H9lvCmfYnMuNkCB7qmZQRkaT+Y1arFgwVKDV6Bs+9oQcSjC22e/YUQQhPAAxkV099
# DATA BCQuY4+sOw4ktMz7yiknIO7GAo164na82nDZvHF90DiztWxvIXQ89RhFLV1o4fM1wL85KNkSB2QqpHiS0wb870rE7+vTP9G/fzz9
# DATA EjJ8X3r4xrJ8X0Pr70+nX0CUb1Ud8H+e/pkV/36n7v7y9CuPhQJ/e/qHs//z9Penn5/9nJ79g0r0KyUh+NXZL3CNfvv67DOPvkCR
# DATA UIQAoUyIPMhzECxk3cA/OzHAFwH158buYXhC2IEn0bMA1LVKBACj+mQI+ogeKLu0DAgNfFiVva9kdeMeax6o4bmnBy09Zi9m/Bp0
# DATA IU6PQEZf4ifhfDHbKgF4H1QX3mCRYrML9WcnAJjD+3qUuGn9v9VmuT71P0ZYrLCS3Zqzt6Ke+e1wGc6ikNCGvv9NdcEDyxAktOPk
# DATA imUAmT2MJaEXc/b/6owWdTGnBLhrE169FCCNNVgEpz4/jYYYdFgMnkWcsV0uiR+BQyfks8sC5QFYYYU0uPXn2MKwYOp/+TFVm0/0
# DATA 3hNtaBJSJSTOGjeYxkVH0xVZwN3NcjPWWel4z0occPfCOJFAhxCuDiFoacBLAYOXIwh4Y6DgGjDBTpDgwojgZgGBmGixOgwMeG56
# DATA 1XVIAlqlVstfG7KoxcU4fPFw6R0lwWARKNG/NFt9AI1hfo2NpQbzixJL2fSJpfljDj1hrY1pEdNZ2IfnN1BsJ3FA49eZmZsKnMo+
# DATA OqrAIeTL2ADL8bAM4+Rxlmyo4oHFFsdnA0EOiNGxAp7Kg9JWQ/FnCV1KeS1VtbaCb7JIyJnlG031Vbz3QgjIyQXZtPdgARiSxIuj
# DATA kbeYUjPN5Qw7vzh1MoJORtDJCF6jjODObminSdJFAfWNzhEuM0W4yhmCUxV0qoJOVdCpCjpVQacq6FQFnaqgUxV0qoJOVdCpCjpV
# DATA Qacq6FQFnaqgUxV0qoJOVdCpCjpVQacq6FQFnaqgUxV0qoJOVdCpCj43qoJhOxwMa5dUFax1/LARvECqgsUV6J00BfPied2GJZ7X
# DATA rhrxvHa+Xgf9sDEYrlHfa/m2+l4jU99rdTfWbdYwk1q14/m1tlerNbxO2+s2y7Wm79UaNWovuuq3vU6nIMvXbnU7vc46Wb5clnkf
# DATA 5mp+6YWW5GGtbfLbzAtMVsNWv73med/3s+fr1UwysbPb83V5paqvpp/V127PN5pW/utWfe/4/mbHknxs1NsXfX+tZbd3Lct/fcf8
# DATA 2/YibcuPN3Z7vNW2i2+LPe5Y/fKIKn6re9H352uvusPrLyISKZ1Ei0TKWGaJRPbbwaBdy4tEmkeMSKRfrfea3ZxIpN9rtFvNTCSy
# DATA Xx1UB0MjEtnotzqdRiYSOawNWp3htYtETjGel9OHy2ydQ45QHodXsO7gW6EOjbkYP5jXakSYgz7yMprNYFq/Zg+LqnA7mQq4i/L4
# DATA 3krFvlOjnN0UK3MZ1YseShdRWlDfo6rk8a61VmlZqoaeXS3qNk/vasnXjZ61Yp98LtBaEHTcskNB7UeQcpRT+mESHoD0crNKo6mH
# DATA UqG4W6BfsZFLW9uLgymmyQQPrpiJwCd/l5riFJwKpFOBdCqQTgXSqUA6FUinAulUIJ0KpFOBdCqQTgXyJVOBXBVxnARHdwH1aFTH
# DATA GTMq8m35qk+yoBKU5OK7NqMAetUtepps4S1siNyr7d/6+JX/+E2FFQ/vr+UZ4Gf2JP1gJocN8EZKZt+k4yOdf/9c0nkdPZ6PL02C
# DATA 6WIYME+/nOqS84jUnWdy9A2HqgKRXAgf0Y18+JPgQEquLaeQmDuj407fu9P355y+X3OEy53Fd2fxn+Ys/kY+zms9oy+MiDEfRM6O
# DATA e4tbedXwcz57+pib4OoUbwcaVZOFIR+QVahzbzLZVyqJuodOOQCSEfrpJMywZi4YRst2M88kOYmmsu5VVayTvAqk+Cax34Z/3ayn
# DATA aJyybSoXzbeViMm6fc3k3m+uy7xvZb2Ty3i10tycdePv7azri8qO9gbhURLSVP2cElhpmRLY10wJWmurv27Xfs3fUvkbGTp1L4FF
# DATA ywDxorJzWh6X9RDpzkR6sz7inoN9mDfN13cZelWEI+u9ZdbJ7RuYZF/o86W5w3QuQ4k8KfKMxiSyNPjm3lKkHHPjkuYdYP4KnRqN
# DATA IwQCFUDEfG8msGEQYe7Hj4FDmCk1ToKlOB5pTvb9qSbWOFoE5HHmYcjU4IrY4lMa4Ah+4Wi9IgVZk6MdCDy/eQfWC17RIWuHrM9B
# DATA 1gXQ5FC1Q9U5VL1ZW+l5Yr7K94LA1Jchv/oh9PcM2xFWsTOuI+aTQUi8ZPibRLo4nETpjClovA+NugqDd+bNCRGZOwlZmbXk6T0b
# DATA 8ErhDMv4CT0C+yki6ryC4wrZlbmPXP9bkaI+GsVJ9NPYUN4oBv/AS4Mh9HXChEARUzCZVklnccaQzhRFTBqlZhFhkC7Z847iSQhS
# DATA Hp5NEO4riU6GUPHgXvLW5FgjQAgerFKqLawiKDZwbFXYMGXIYZtBqPP+Doh58gMgtk4o1h7oQWYDosFEi2nAwIbsquK9Fk1j2BA9
# DATA o2V2NRCYho/mDCR5SQUVpMbROEXYSo2wCgKJCUz4ZZZQ6DowsbZsf2ULI4zjI13CD3CiWdpNzCo3Z4uwIAv2jygjKzK6C0LhNV4q
# DATA tnwe8dOHYmmZ39CbIoX+NWX+1yGo2rkQmpGURU9ZLszjs2CQ20b1ztNthXpf6LykV4RLRZkFTz2b8BAmZRRWMKGf7WXtwQHADJwG
# DATA c0MYlvkjqgsyWCqjTDgVnxJVGXa5jrG/hE0ZR2gS26CXKWLjnJtHlMCcwGE0gBpsxXsj5i4J92eYyUACpwDjEINfYuVmRQGJkdW5
# DATA vK8mL71ANfbCYtA36ylGk9RcESexlAuaZF9NzvLP84/5qZdenMpNq6o8BVLjWTaWsWKBWG4maq9o9p/qfTWjPDEOlko6PA9VUhoJ
# DATA r/adPrtQlusZRBMZf672DdimeO897TtQplk47Ufjq30L7+F+U/cgvYRmj6BX+76mCFgMQ7NniDoeY8kp9bb8u24vxtemQfvNm185
# DATA JVo3tdqdMthNpL7xE6mLSs8+XxTCZk/vdWiYFiv7yhVM1zAdn69fOs4pKAgHMIch87zCW+R1ny8e5ReRQnRHuQUvt7Fcg/CMblXq
# DATA xUw2KiuT42zaW/KOwNCczWkwC/MCTICx1crMQ/s0Bbb5Y4W1FZOmdF6YlWbRhEIkQeNvIdDNWS2hl+PwfCJp2OQkmGkhh53aYE2L
# DATA vp+EHFHPsWGnYZpqrcKXCLplCle94GGY5OSt/uX0C6hOnX12+ielQfV7lrn6/Oz/YLmq/+2d/T1kpk5/uypu9c9Qq2JBKuhYfXb2
# DATA j97p785+dfrn0y/OfkmJflnyTv+Nbvkjff85vnunX5vUoJq1WfDq59C1ov86TasXQcmWbBjPI9hABsYU2AHLPYuLILQVsScYIDQB
# DATA unI1OGFOJiGNKQcteFwaKmGegVyKMcbJ/lrRyKORI+VI11YJq9ewgRb9JMRg4QSsbAAqg8BNq1cVW+T6tKtACT0ovHetZBWbmLnx
# DATA DTa46xGrIq83U5t+YaXYJBwPgiXvIyT7eBg6warz2u3KdapeQzfgFpiFCc6KMmM9juMNWWBbTl96hN3BZaJWQawteHq9H2T5R0k4
# DATA iEJEo6FRQGNqmCDalS2nqHExmhIcWkgNe5NFKuOZwLClqHr3o1m4omK1i6VuxjOFrves1Kt2KYTTrXIo4NIoQMtUXcL5vxSRpxty
# DATA /Ffu93dy+7t6/Zty+mKM+dIbJ/+sOst1qE/li+iNwvEM6ISABySYTeayAiej5Xw0wYqsFP1AXC2I3nHCZc4fIC2NapHVURowoWb0
# DATA NgH84Jj8ZKqrIxFqM956gDXZZMFcipT/SWR0gbZrT6ndEYgwhViiDvlMlzhizv0GZy4hDgsQsDwR+4JUIEQZ/X+Qgxe8D1BvolBS
# DATA QPwSJlCA1BT9gz0VwHl6jXwxj0EP1WelLicw5QSmnMDU9QlMnedHdprL7A51bxC1Xwa0Xw1md0pSTknKKUk5JSmnJOWUpJySlFOS
# DATA ckpSTknKKUk5JSmnJOWUpJySlFOSckpSTknKKUk5JSmnJOWUpJySlFOSckpSTknKKUk5JannRkmqVW+0/PYllaSGw2Fz0H+BlKTy
# DATA K8876UjZleK3vHq782m5Ua51Ol6t2Sj7VZ/+1rwa/dPoevQ1X0P9sNOrN1f1oLptz4fqU92rVTuTcs2nfxrqa0EIiiq52u+tE4Kq
# DATA dSVhKn9EjltLH9Ut6aV6s2U1vdJBElGivHBV2AjCZriS0Ua75vkdKnbTq9X9Sb1TrjWa6ttKPsNeb7g2n/VV+6o2vUazOWpVa+/W
# DATA Gr7X6NRGTc0XZ2lgNRt+uC7JVYttNSin9dqPuo1J1fObZfqn1pn49Bpqlg4+l/0OfVn9ofDSTqdV9/tbXnoRqSPpIVrqSDqbJXXU
# DATA q7Zr/iAvdTTk/9lSR/Q1GFZzUkfD2mDYq2VSR+0eVVVgpI4GQb/ZbWZSR51Gs1prXrvUEe8wKTP0sLWEVGbzs88aPKEn/6Vubk8G
# DATA bE0jmRlsE/lhz5W9eQf1oVwQrmWCcLL0tipQZKW9GpBnDyvb5uih8OGu4kQaafjFBLwL+Ostj2133htFiKwWtGOBnkDozeUpNG4b
# DATA rdpWTZuvn83FcUpCTknIKQk5JSGnJOSUhJySkFMSckpCTknIKQk5JaGXXkloqHSE+OgVFbh0cnf4Xbk0Wg5k9RBiPwRuSqn5KQ0Y
# DATA UfLVpbm6DGlEVpe1+tBbSJcVhIa3qIaOWB/oI8qhXDzJCxGp3x9Q8vxzuvbnt6cgRQJYoPfxfcu1930Yz4OxnO/ju94N5qMKxw32
# DATA hrdObqW3lupmW2coO8nijkq7o9L5o9LWuSZ3YNodmN5M5fccHKTGmdRhZubB0gvwe47efM7MJ2LPaAFDEQ67KeFn0OaNx/HJ9rO+
# DATA k+gRHz+eJXE81OePwTNuOir5X2xFWSRh+hTc5uQRkyWKMqcqQfn0ccv7XrqYYVANB6pHR6lRPiJko4SNEnJ4sE7Q6Y2jORZxYpo8
# DATA pMyELUIm/WQx6R2CGyaa8nns1ByqHiLYe8zndz9CCDfHYJIwp7swaKf9OOYn+osZaLblXPM2Bu3XgSGSpeyj89hFZUUbgmQdLIBI
# DATA klt1GoaDVA9nUt50nghcpnYcxeMBn3VFzqmwNAdmOnC0yhC/HVGWx0smCjfVZtpOmHWYJh2n0jUrOpcBE7lxPEfR6VIvPhl7wTiN
# DATA +WDwVorwt8i8uevIsW16a5hYjceEzT1Gm1xd+uYo1afoT2CLGJ6Z3GeM870YxyseM6pnI3kfG1JC0KNHYz6Zi7PxacV7ndma2XY9
# DATA LVADc6DMI1WUNhhgIxCnZY4hKlb/YH4eqTvXHOf5hByJ4RXEdlScf/dwlAYvo64TTPh15Oi4dRQlfH8xl8bFtpqZOg0sPPHmvDeu
# DATA jCOlwgWz+Clo6lkcJzWM5g8lPYmvcIoEDcd2lUTmPHeQTC7Ha/6aEFGj6qjzX5jYHJ3wqpnNP0Dlo/GGCE7L6HQNhOaZtqUQHqEp
# DATA GIh6GR/BNXCaG2ZGBjVT1fcwzMLnXQPF+X0e9g1WUmwSN8cE/s05yJ0l4mYUbkaRn1EUTcpNK9y0Yufpw8bpx/VNKx6gKjI5HMmO
# DATA nlI899yANyFRKoE0usyRL2/v6DxZTP2AGbDMhUydo3oZQdLqZlnPLLRHt3xff/H2vn1eZu0HTYZzFzMVz866PDeaVpa7uyqocryR
# DATA FUrG8x1yqW7PJF7V9xykWsmaXZn1vELqlqxJ0JN+zkUld8ikftDk0lzIcG2lfV5G/W0Z3SiEKvNXeCurp724aqjS1aI0T3ZkOEvf
# DATA orGFeod3ZObiJa/V+bZn7NabEKROvXpD3XOC+DTN8mkiHR4lGCj5KS2Zhem36GbxjTwc8VfFwyYzUyNyGjFbbdQ3Qx3eGD6SNRM9
# DATA ZcAyGCb1SKtAZcb0XNZYpglsU9Eqk6dlFQKT/mxaIrlTpw9CzYK2g8rpNwd7O/Udh723R/Md0P5GAu2Lquw8YyJU3gGcbZBdBaC2
# DATA CA2TDgY6gm34QqUIm1Vonil96gtBK8j/vWJNowLR61UrGq1Q5a7VM9qBvNbaR51R2OJbCOLKOBiWjIIOo6xFOlIAq2Cn2CkuLat2
# DATA i98Z1e+9lURYt8EuRY4i0iVo1EePgGE4+i/nuVjtMMrDHZpAYhYYrlt2UayaQmQq/KTqIANv4VKQJw9gaFpqRVQNajHZtfP9AGtW
# DATA yDnhu0LOhXbXLKpQ7nj9wvQJ4RjVyzJKgxTHybA921otYvpUXnrCWcQtGUa33zG3fKxtGrP6L+f3AVaC1AKdnj6HeXLUIL+wx0sm
# DATA Y7PqR3lU4pNYgcAi2OaM0svW1etLw91pKQcRcOtDh8fSDvqn0y9O/3D69dnPTr+E6M/p789+xaI+UA/6GWv4fEa/QV3o16viQSsP
# DATA n/7p7FeQG/rZ6Z/PPjv9/PR39OMvWYPoq5JHn744/apMT3yJpD2+52u6h94h0kIbxYQodbzlc3oD3egEhZ5/RP1D8JfxOjGPJkot
# DATA bFmSBUFckoFW7U5NwiPoL2s6Z1n4V/ZqnHvCpM05lWkajbdqCL0+CoTVwKIMdzpCFrpWQ8JNKwmta5frUxPiDQGjeGZu/EhdWK8p
# DATA NIyyYfqtaG4iwVesJiSixowXJFZkKfq87DpCu7TYlasJ3fdEeB1C4OX5ohealpcIfoQ9tBNPdoJXvHdjsoCpEUKkRjwG3zsoPbBG
# DATA wBwegGWB2uwS4PNYNn0kCB9OWI9RgnUMvkSsESSxRfGg7Sa5GcSs6WfPSjpoexGcaJDz9Bfx9Fon6JIO/uUInd2Uc78W376Ta7+Y
# DATA Z79+xy5muVoD2UbXm+st1yEUlJUMJFqUQLqa5zkibtisqTf/6fwuTNn5kBPLiegGhAJMxL+zvgmWwFhtRW0J5bdMgimVLjXlltKa
# DATA 5EVmaDKjIWw630k2CPhqjoP8qAdKaZjQaJc5/UiW+/XCFpJhMjkWMTIKQEkoVWUkkZciqFyyPH0MmZ94KNLFeBEZovdgjmJHHPGI
# DATA hh71qoeihnJCAwX2DKIP8gaDBHWnA6JOPcipBzn1oGtUD9rNp+woan4+5r1h8H4Z7P600N1pBzntIKcd5LSDnHaQ0w5y2kFOO8hp
# DATA BzntIKcd5LSDnHaQ0w5y2kFOO8hpBzntIKcd5LSDnHaQ0w5y2kFOO8hpBzntIKcd5LSDnhvtoLA6rA79S2oH1Tr1frP6AmkHra47
# DATA 76QfdGSKzLsI81ozg2Y4GFY3ac3cu9OPEuB/EfbxpSBK2KfNJA1Mb1CrKYWh3O2tauOc2y2dH0rbo3s8+q1c69LfKv3bbX6fro9r
# DATA 3Spda3l+rUHXWuV2t+w3/FGj+64PwaJ2Z9RuTGr1ZrnRHLXW5aThb8q4EjC6fZQzoIZfQ2boDZNyzasei0TPlmoMh71ua71EUnXF
# DATA PCnPTb86ajWq76LUjW7zuFGdNKqNcqNKn4oSRN2g3WutS9q/uBqQ2LxWA5LuY6kBUTH67XpeDajWrncaXVsNyK82Os1BTg3I7zTr
# DATA rSBTA+oNB43BwKgBNevtXifM1ICGw/6w079uNSAFStYHPnRZC1hLeSJsXCtvRyEe3Qy3k91bFP4xE6V1kyIdRsNct9SoNFj/x2f9
# DATA n9X1qFY+UxrcWMO0YBcuCNV4kJSPMDWGnkV1EB6VrLV3+7Pnd2ePSt+qV5vtVo/DfvulzSl1L5iUznI6C/sXVSXSmBfRwxVIZa3I
# DATA bV4cV0vhEhMup/TDJDwYBMnDzdpDWQ2X7KxvxhwF2Cs2xNjJKQk5JSGnJOSUhJySkFMSckpCTknIKQk5JSGnJOSUhF5aJSGl9POh
# DATA dawrO8+dP8dVlOER3SA55U11pNWFsCMA3QjqPP1JhcV8Xo8nTIC+csibj7dhKUnYqgIcVImn6viaJqTNHxSTPioTOX3Swp1xdmec
# DATA c0dt3FFnd9T5kkedN5IPXs8R6Lci5rrgs7QcgiyentVHoZ83uo2b4ONWzgWmQ/aqKMNRyr3+5DyKZvOsGbCyK4akubOWm7tpkzTX
# DATA atU8TXNzC9U1Oz9QuqjRiy/cESxrWJTlnozgWj90J+bB1KaQbvFyzwc09il5IbaTO7djRRK45okWVxf5Fu+2N0/Ch8wVee5jTX6R
# DATA DQMmADRMn5x/9raUZgei6je1fcJkPZjsi8tS/W4YpAuQRuNgbT9IMoLqB3Oh5KORJI7ncoMcawatT3AEsmfEo07IZ1W8H7JzG4fH
# DATA ZDQYADGoTlTa3I2VOE2cGOKhJCY4WfE+4AUAgUbyAPMtKmI/cidLNDQ1RDTP0VdDTCt3bF/OkXrJAme8ceQ6wAF7cDgafw7+QEJs
# DATA ZLPc+CnNzhbpLBT+Q2bMDqaLIRxxgrmUJAhdpEE0HOLKosd86hH8NCXGsjvrsJ4iIaAizHcmuP6mnPN19NYOvlrw1eHVlwKvXpTb
# DATA +hlT9vC6drYAu53b+j55IwaNDCAZx6YZFQXrKKRbOK5vmuznheC7uA5a61W7vnJq67WcTpelt84W/TUcE0ShsE8IZVG2uYzUmuHP
# DATA kiCNCGryUhC9ruK9JrxBNEsSspowmAKifAQSIaF7SeHcWGZUFBzZ3ACjCHVFmviZMFxMmIdA3UN6g1YMuZjh/EATsRhWJxMOf7kY
# DATA T3I148CQA0OFMdVF81w0Lz92bkRRz5jQkPWAIVwcj8fCs18U7Fb9JEgzCr+K95bodDNKWkfPl+PymyVxPxxAjVuo6OLk00UosZyn
# DATA 0ee+HxlRZ6PGOycPqjUBJ9FcpKbFk3rM5cI5WHAnPwoWR+Q1PyA3rNUCS5yAwBJZ7lHyDhgwguEQQTEOlWQhT+On357C389Fv3ah
# DATA 1CLCSS8cgARtEPYS8siiiswulEkAsUNpq5S1eP+MnlHkgAMyBcRBmVNQQYNUowswxyFek0iwVJFPEwYYjMNekFS8d4CfkE0yUqrc
# DATA QAmBDQIMMJBE6I2FeG3ExHjriAz5Y2qxFkpINoXq9afU8NEQPG+TEGt/UX+rGPmIWa3ZeKZzRHA4imyK/BFEOeLh0Dsil6WLKPsk
# DATA vfGCKrUfgLGR7Rjy6sFJsJTAlM6nasNUh3W4+tgPUDIq51QvqTBwI77ELNyHitYQVJgJnyxQhmvMOSesMYf9sN6I16MMhBujzqrU
# DATA 7GnEt4AmnPXBM6JqEE6ZnkUwJqbCR1AmYfqnaEw/l3QciguQie30gyRZMnPjfaqzgON2KiFRmBfxOK3jcxwwJV9WSe+FEZdK4sSK
# DATA /RIhuaM4HljhdnlrTB2NvOFQ+lq+CS8n9o2+vGTWRxpjXr2w2DfydtVi34LLI+ngir8wmkI4Phxcg+j3a9C8V3ShauvINWh8f1Rg
# DATA Ib2WN7G49zvoGjLGkF+TbTmpKOZc7dv4FNBHRiURK0SzIEq8h4gWB6ulu05F8W/GVMcSl4mDZHCE2LotL/P/KhmZr1nUBeowX3in
# DATA X57+69lnZ79a1ZP5F7rv96e/FckXvouVX6AK8/XpH+nj56wl82XJM/oyX57+4fRzyNV8iZ/K+qkvPfr6uU6KbqMX/vzsF0pchvJx
# DATA 9vcea8z8Fto0UKFxojIvgEzjVGt2rcTiZmEMCWjluedCMP26nq9J3OOIt23DySnRMObuZXrhTLnLOD7KnnaFi+lgq8rMfb4le7PT
# DATA mMnN5szIcNMqM6vtcn0aM1xAc9f3QCROdT0eFu8bgPvZCHphv+88CZZXKS1DfSAljJ0IgTnNNIDGeCaGhnDiMtub6spVZcwgNIgI
# DATA xvOJPYE6BF/xFEjuo0ce24X3AW8PkLDtEfZHrttULtqH4GjXTN9os2k4Z05z7P0gH56uaMhss7zNOGWlDz0r/Zht2XfqMc6lP5VL
# DATA 13Iyl/LkL0dM9ua8+DU48Z18+I4u/Lo9uNhisdjZtsln2GOuQ1KmWNBMWcZwTmQ5p9oMAyUxg/Ab0w0g0jWlJk1ltRbFMPoZ4lYh
# DATA PXEcJSwXg8bSsjJU8iDFRRwZN4rCWA0Vx3oBEZkl0BbHdiXFI9lmhmkCfeyNJeJ2lIR8HkCqXW91U7F18v6gQuDv5+qRHML/c5Uk
# DATA FmbIy4yEiROLcWIxTizmGsVizvEZu0nCn4tsbxSeX0qn+qnAudOHcfowTh/G6cM4fRinD+P0YZw+jNOHcfowTh/G6cM4fRinD+P0
# DATA YZw+jNOHcfowTh/G6cM4fRinD+P0YZw+jNOHcfowTh/G6cM8N/owrXaj16heUh9mOBz6g+ELpA9TXHPeSR3GrpZ61as126N6u37s
# DATA dxvfp+/5Gum12+3GYLU6m75X61SpQtvHfqP1ffqef45ss9NTuizcltJW0nBL0WHxc7wSjW6+jRuNQkZ6YbddTND365dNcFDt+u3W
# DATA SoId/2pzWG/UrjaHDTGdq8uh3SjUlldQh1ajXDDBDa1sNcqV5NBulCvJod0oV5JDu1HqkvjV9ZQLJnh+T7mSHNqNciU5tBvlSnKY
# DATA a5Rm42p7ygUTPL+nXEkOc41yFTnMNcpV5LDpW325m2/lWr2QorqQqNovOv9WWC9IcbW6jaCxVixtnehYs1m3RMck/cRIglkgRae6
# DATA op/mN58ugWanayXQ7F48gVwRuq2nLMJuCVxEz0wwmtYzE7hn6ZkFjVajHub1zIb8P1vPjL52w2FOzyzsDILeINMza/darWbL6JkN
# DATA Wv1a0Mn0zDr9RuBfu56ZinqoDQ1mJiTBeMKSHKCwohd6kdrMzzq8Urlm0T+fclHH7HshgdgoKElOCntR1iRnByJ5kSefulr3PT8b
# DATA Zvqyfpecvp0mx0fhbktFzV0Wp61Ui6vOdsxE20g+7OzLRH5l9bBWtxaJ1b01Px+F0ebKeyxHwSA+4YUYrLhVPW1zVt12OWDBs2Iz
# DATA m9uwn05PYlVtVzdroNl1ek5Ew6qtgk3yZNl3QmhOCM0JoTkhNCeE5oTQnBCaE0JzQmhOCM0JoTkhtJdbCO2xsu6IGu6ukjLDZyp0
# DATA iYukLuLoHipCbhfWzbs0sJHN7MG0orvVw+gOP3EY3bq1/xgX+bbDaLh3Ek0JXREOW87m8asA8R9AFGPyI05n/7HuQbO7LLTGQiB7
# DATA Db/b6Lbafrd1m7O0/13+o7LQuwsM+EOavdd9GXhr+4eD+LG8o/iKvd7+4ROmzdzr/bj6yb279K79Q6F8w4Vvc9K3aodPQgLrigvO
# DATA yovov3GCeyof+3S3Yh+dLcjrqWHviWQPxnFX/fyTOJru8WhFNQh9OHSGW+pHWaDd2wtKPWqO4FavROgxQ/KqtOPo7kY0O47QMOPI
# DATA Nsi70j2o3ehNUjaaOeK1jPFlRoAD5Oj3M2wlmA72xtH+odRR/ndelaaJuxqK79Wq+/kb4IJVfl7HvRU5PU3G9kRL1pmjn45ZxTGr
# DATA rDKrmMPAjl3FsatckF1lIyn2NbCufAA6Ls0AMo6Z74M5uwzxyrMl8roJdTqGAnRVIkFePOTCnCNLpx7KRiT1Pccmu6JIV7ME6Vq2
# DATA HF1tixgdwxeYPj5g/oGmKIjRqXsyMTr90IpGXEuSeiQQabOWHPukNxFdP+/OmrABEwI970Zm2P3wJBzTIHrOvX5V3TslCFy4d3fp
# DATA OjZv9HJu0RdWte6vtEaD+KOU0EM4MFR7hl6HQJahxRH4XqTaYSW53Wh7mMTGS+NFAi3focipgH9bUCM4HDJ9OolaEEicKhofKuLS
# DATA U4fuDVkMvXOFLWZUv2fz/1CZ6tQwY90ojMjs2rQ26qoWGO+kNvdNYAzJfIkDnQ50roLODF041OlQZ3ounnxmXH8PWGqIM8khbkiO
# DATA wvwN6DSCZJOon8QWBd6CEarivwuod037ULdY5b4zTjHrUcoZapESppLrx5NJmPQj7QMZuSYhVlqwcWFn7j8u2ezeA4lW9ZaImYXY
# DATA ZQI3agSURPuXnCn2Uqzh31Ln3VYhqgrPwhL5kwKnCnPoHzMAZK7wwWdIp4WcjsqfLDcI4aDO/FrsaWK+0AlSn/PI07rDDJT2UyvA
# DATA DkFT9AVoTcl90TYcqMH5GwzgNt3Vj6G4Qd3lmG9+Pfu6+Rk2Itz9Pj5sQZfimDXCkxCqDUngJLbAu1wLY8+HdGh1tDOTdKBByWh3
# DATA cMRaVndUXdp1UZAD4t0wpp9LMJitKVnw7f5/fvZ/tUwpitlWNaugmKKqJANJ5ksBY4Tv2DNBk0cjSXZCNO0rA3cNeL7o3R8MQI1H
# DATA T4sWUB+djayfJ4qsnwztFTzI8E+8IyuiaMVkYFN6S8V7LZhmqoDTgUxK5ae3oAiDl9Sr5GSNSpA+dnKpei1YzyWqt7G5enO2KLUM
# DATA vCwYngoyD8a6nu+zngw5iVlJak1PrLnWAmwCmEeT0BZlm40XPHum+eVCED0rIKmIvnc/mqCuhoTW0hHEqhh641LNx9dZnDJEr3hv
# DATA QnwRrxlEaX+RooE4JVmUvIpaNv3tovW7uW5Vz9W1ihGfht45Pug6fQN7ewKv/h+/qUMraUB1gsWDKfTMTyAfRLa1oLqjtpApfurV
# DATA qEG7CFrI+ks/pDlIxXufhmyaet8XwxbzhQIU6yTxeUUP4Y1D7zX7DpwhlHAJz6TVJq+K9336GrIhU/tfmSFfuoq3jxC5av6IHC1N
# DATA MiiJRNexgbND6vhl4XPKtMDAHUj2BWOaSR3Kik8qY4HcDSNFnCZQ0uOYEMqD74G7FCcDU+YtDUwiwVSLUpXkZfQbllAkb1zpR5FQ
# DATA nkKP7DiKqYeohwMZeZ6PwaN1ocHjrxcRr3xq560bQSqY7Jd8HAybDZAxkAZGMh1CtXvpOJpRfXLn4LEFQmc8vekxv6mOCIJBFV5d
# DATA mFh5aPKOwrk0HVchFhLTeBLiwtEi5IEDT0dTmajQuDS/kuHj+p3f6+yXoIkUGdM2w6KENeYnsQzIUrUYjVOR0BSi5DBKyLudIBVt
# DATA x0xjGxmGX5quo+snqucTFmRWZ7yThiacVqTR+lhN7ihtPDGJsZDLcweMFCw7IcMLMGuxcvNwRZaNbbhirkhl3aMOphZ4NZGw+G+B
# DATA ihZ8pe424o4njVI5T+vpmxByyWZbLuTiQi5rFBRclOWbH2XZGEB5rhQVckcFVj3l2NZa8MbRHEecmQmFJTGhYqm8CYdgsgf5PAlX
# DATA 7LOWYHieucrP00+yDn7IqiQffbl3hwbSYn/TR99zx+s6cpbPOpcvF4KxDIdFOYmVI+nSf/sxrEPetpz2dVYUy2MWd7PJ7Lk91ghz
# DATA WM/xFy6PWokZ+fceMCY3JgIR5GC6NKtW349PIIe8VLbzqscXFohOEap61Xud7g9pMAUYAgjJkPCrmIRFEza4aXois4c5Ntp5vHTM
# DATA /PuRUnTV2lQQow0Im0EfF9xlBLx68aNwRS8qby1vRSyYyQFIqo5Ff06FlGZ/GZacbJ3LmPW4bZXLf2ZZyv8FycmzX3tQpDz93elX
# DATA p5+vKlwW7vxzJniJ+0ve2c/o2pf0369Pv/LOfnn289Mv8ATu/RK3/0EkMOn2r09/d/bfIF7p0YfP6LY/yq1Ox/IFgGxeynH/RB1A
# DATA NGM9Cs2Tcx4JKp7slvfShUxYZUM+69bKg9yB4TPYmXBEYCrTqCEmrNzhECfD0sKIN89vUbF8TWjARCrDSVjmIZx0+psWsCw0yfWp
# DATA VwIHHFvDvTI8VkGXn4pPKBM0T3ygTBImOEVE7EoFLXm3xChIOV4D6R8VKFcIxola7tqCVy5veR+49EiwitGOLvGwOUCATQsEmTFL
# DATA gPYb0XAY9bEhH9uWZcdNqDXA9a3TkNKgnxMJ968oWu5kg5thSb53PStdy50K4QQuna9/Cl+v5S0v7uJfkgjNDbn3q/buOzn3C/v2
# DATA G3PtYpa5ashkLp9Zv7kOkctcGTElD/IFw7ZSKQCSnczm4gpnCYYe6NSNgl7EC3/zVLcaPXF0hAWWh2QGqczjyY7VMjem2+KZjQce
# DATA R2SQWP4Shb8UjH/JrhKXqEajCYhpA+V/TEM9zrBhDURJO+rc87bXFVlJZUnlHFiQBSHOJVOkIBXUISoAK59peRYmZUZ11AKLCY+y
# DATA hxZMwI3IcpkA20bY4DQwnQam08C8Fg3MnR3MTjOZC+Dhm4P2l0H2VwTsnTimE8d04phOHNOJYzpxTCeO6cQxnTimE8d04phOHNOJ
# DATA YzpxTCeO6cQxnTimE8d04phOHNOJYzpxTCeO6cQxnTimE8d04phOHPO5Ecf0W/WQNbcuKY7ZDbsvkDhmbuV5J2VMS+qt1sxUFut5
# DATA VbF2ocLr8rvUeF6yrNFpVdtrKhyymy1/1GhMyo2GV+uMROrMEh4rqpFlwmP1FdG3qpXXgqTaSl6rrU157fVanWawklffp7x2WleV
# DATA 166V13Zna16VmN3avDZ6Hf41n9d6rer5ZL9Xk9d650psoN3vtILaSl4b1au0gUb7Smxg0A4GrVV7bXSv0gaarSuxgXar02v3VvLa
# DATA 7Dy9DVjJUWqNVnvUqlePa63vdwryuDSg9puXE7GjsVSL2MmwbInYNVo0bHR2ELEbDJt5EbtG2BhUMxG7ZrvVbDeNiF2/0w97/UzE
# DATA rt5tdtr+tYvYYQ9VWVY3tHdtWPp1llpdhzFndv/FdOmKQdd6ttTakqArp8znVHaLpba2xVL1nDBLdHVVRsWa9TQDEwU15eo2V9Th
# DATA EFPDgpP8p86/G124aEo25XVEGU6MoZFXp1NWs05l73KKcbJioBZx1zaBCe0V4wUbxeasFtiCTVctxunLOX05py/n9OWcvpzTl3P6
# DATA ck5fzunLOX05py/n9OWcvpzRl2P2RiUlxzFPKvR35Ssf3qOvt/WvIjTHYPPjV95Ux/8G5iQkDuuxkhlrsvXDaLzHqbOymvBnppWP
# DATA 6X/T+3PcJsmqH5QAm/rG4jA63QFNuD0+wbMm8dvFVDgZ69GUPYKRO3M8iO6g/eaD9u6A/Tf4gP1F2Q+fm4P3WWBrOxsik7zxadYp
# DATA eShCFiBYHtH3bVyIz/ac/gt2YvU89p0sUHkd3IgFFoIrJkYs8jicw4p4Xwn0MBkC1Sr1oZQTM9RC7y8QjeEdDN7RAqJgvZC1wQKL
# DATA 9Ru8BzRZh5/23qKrMUjuNfuh0ESxRINiVyC7jTWBs5woZ1NX5A2ofj5TjnPoPTEIPA2bCx/NZFqhWKaLrIdbmZQKXQ7Ra1v8glm3
# DATA H8Tk6UbqtLpsftXk2+8FoFs0NP1JeBIkOFCvCEVPgrEczQ+UgXpjFIR1EjiAHgWJEFNI5vPnoecBk6T+YDFHkcwh6CJH+WoedS0b
# DATA 1YaptASr2PAAgU0YHr4MwsBQqQcpszQoYq2A5Wn4tHo035K9t6F6c4HMYRQxGbOINLQhgQAzpcYPEiVgEI9Tpcdo1HQ4meShd4JR
# DATA iPOL0/ZbMvm+vGZNJb5EJ9btVBxGdhi5iJELVuVoqRwt1WXQ8UY0fm10Vd+LuA8wSAgU0ZNmsKEae2hxV90wJ+JNiANLcIdFcIAe
# DATA kxA1B5bK7fLA+jEzOpkLmcJto3qeRHC9KkB2B5VgiTpBstcEmPgSh4Tw8nMyrJ83GTYXsgw312dY8qiyXCtmubo5zxwas00XprXH
# DATA L74tkan9c6s5r8Ksv2d59tfmuXnZLOuAGd3w7vqY2zk5zhIwmbYuWXW9NttWrpX56Ew3c3neKIj82iIaDyyPhtHixdVFflfcsHj3
# DATA YMZHb3gBW8+ljHAyj158SkSxQ0nxR/RQCD2u+94wPOGQNgeO5yaiCh6sNUTyRwkT1Rn/Pw2PteaVoQD7oRrX9VAIwbUAsujYP8uA
# DATA vOL9DSGFAc97aGS0hlmC/QPsDBLWNa2RKaFsGUi5s1CJ5M0MPTClo2mG6MBF801Ttm8wCLe9qwPhDoSvBKpX0JbD4Q6Hb4PVzw9t
# DATA rHJ2uhtwDAx9wWaBh9wO+SrTC48zV6coSksZiym7GkNwCr5O7K2C10HiM6HshHtVQUT0uaEIoqSLSGRm5DDIJs7VS6snZy/ljg0K
# DATA /B6MQs8iyDsPnH7yLvrJU46h4gmJpm6+U8LJMoXApy3KyTqsaAX/oGL7/CsoZ7VxQRnJDzdLSOp6FRHJ+7nIPULaZDIQpU1CNFNB
# DATA MDUJj6jGTHyW47AiiUX/GWLurNhnySJTvpFum84jmjDLCgTPlSve60GSLEHKGk/z4fEkYM1GRq3zZKmixEzKij2QiWQMMfN4quPk
# DATA avJgd9Js9Ud3kWx1yeyBFC+/pfimfjWLIl3gzb7cMQNonJqZyFNphWamfMFmfnNzM+tOoZrZBP2zJRnZa8Ejhm7odzDEAuQEosma
# DATA EGLXqxypJVkvXADCFM1LL5J4Oo5PxkuhhE6Y2RiDK3yRWeqhNucNfBggR2ZUfKom3F60G2vE3ChzwXb8YIuYcTZe6R4r0iOKIjkJ
# DATA ocVKLmc6UGTg3JJaCSzrp4MooFnghAHqMJwvyZ8uUMeRCl4FuicruTEzmedFF/KumT5aapZwyPk+woyUY24cAcMCYSSCa0/dN7cV
# DATA 9Mba9dJj8IOdx2Ay2DndIuq6oTdl7e304XJl/NXaNtKsQDVCNM0gYxROonTG3NfeOzxiBhwlGAfJEWilwcw4TbVO/UmcyPgqfUUG
# DATA 12EAiWSEBa6kX64v1fM/rH5/52FV+S7CV6DXR1ED5agGgVawNl1S1r0xXMYaLAoORbSFT8eBHAdNqfSto6MpQj0yEdUIE4EVpgYH
# DATA 6ExmCfPV06grzcz5uIq+t0PBXoih9Y0LDa2a1h3AZJAEJ+ggvDthHA2thWoVXNN3KPQQBtgWSpUD2nvBOzaewYyGG0tDnv5iXvE4
# DATA 5GfWstX2gH4SzFDnfCRU76fQEbKna9etJbxUi96sgPdTRWi/+THFTAKzH5K3j/ppXgLzi7PPTj8//ePpl2e/pM8/g54lZCv/SH9+
# DATA Bh3Ls8/0xXWymF+f/oH+/8XpV2f/wHKXZ3/Hoph/FElMTvp3dOWXrJ/5FStneme/OPt7CGie/YLVMSnt0z+c/SMl8Qv6+2t6J6WA
# DATA m35GP/yefqZ7/pVe8uXpn85+5WQyX4hAKbalYbhSw6KyPE46PZBYFLuwHk0PSvz9CJvdEUXtQ7JOCbUcBxy5CswUwcRcAw9RuP6o
# DATA 4r35aDYGfKHBFI2FXCtAk7EDb9XPfH1M/kt6IvLnFDTtGKoeM25aQXOlUa5PQ5ON0tyFrYW8pq4igCuKm2TaUWxuf8BfPZB2LcYg
# DATA CbtKAc0olawgeig7G0Oc+Q2gH7QM5049c5e2uwblTF4l5dXyaIKpLlIzBqCGp3nIR9T6sGM+1u+9GwbpQi3fUo0tIArF6gpoORor
# DATA Tew5ZZ0hbx6NQxWyTjheTgBpsBivymnuZpKbkU6xrz0rRc3dyuEkNR0uuA5coLU2LwMHXorl1BuDAlePBHYCAhfCATcHA8QuC7Vg
# DATA y20+b33qOnQ4C8XnQiNMzdqFJjNF8U3NUJxVzjGCGGOlx2kfpOHa4qVnw/yXCfDpt6EyJJaj5SvTh+G8j7j3rnKcmce3EANlLs3c
# DATA /0RwwgD78sAaBYYayq8nKfLJmhwe4IVvyls8KKs4Pvp5mvI+Mo/3cAkW0UFF8koorsSjlFonb5TgsFVgltGc9KaT3nTSm9civbmT
# DATA r9lpCnQR0HyTU4DLzACuagLgpDed9KaT3nTSm05600lvOulNJ73ppDed9KaT3nTSm05600lvOulNJ73ppDed9KaT3nTSm05600lv
# DATA OulNJ73ppDed9KaT3nTSm8+N9Ga92Ri0/MtKb7aG7WHnBZLeLCw+7yS+SalH5Ba9vtCMdbku+0tRN+xmFes3hIeKf/Fbef3C7mAY
# DATA dlZrGZqAfn1U85ufljtes+b5Na9W7fKferPcaXiEj8vderlZbnfLNb/l+d1y2/dqbfpSzzdGq9NpdkN5Rz7PfsPP8kzvy/Lc8rMs
# DATA i7KoZRjNeitclbJsd71asz3qdMblWpWy1/60S5lt1cs+/dDqlGu1TrldbjbLtUa3YC21sB/WCpqHvVYwDPx1moeNdUVpSO77Ksdt
# DATA S4SxYRUlb+ODTr/fW6PIWOt4db/zaadVblBJ6l2vSmXqeDW/+mmZ2qLeoBLWvIK0YhC2G621eWt22lneKGGrmruWZVTzapG1Rr/R
# DATA uoRSI3c9rdQovdhSaqS89Lu7KDXmrkCp0Q874cBSagxag/YgU2psD/xBYCk11pr9Tv3alRqxt728DdKQw7ViXIKNzUMaydiihCjl
# DATA sFaYETc63/bwL0ENj+FGloT2t9YSo/zKcHLHqL9v5W/tXIJTBKGwHfOv4m6eg2hoemgB8FwoVLX7xYQVJfyViUIW6qRJdUL/1uXf
# DATA 3GpVo2lkI9vNb69VeBSwSGWWOV+2XGotYK2XcNwo1XiuMWg8ud4KpFJ8u/l2TqfQNDyLLUyGnA6k04F0OpBOB9LpQDodSKcD6XQg
# DATA nQ6k04F0OpBOB9LpQA4DdO67tbLoKcqmY4g/EprRko8P9Hn3k1DFM1nucU/JReICnpCkYKpvYaPfXo0lGfsT0X7MJaLmqlYqcuX8
# DATA ZIREFuTJ6ji9HLX3ZlHYD/VpRJyRQ/ywh/bI60BmJ2/c6XB3Onzn0+HFI1ruoLg7KL6dd/u5OUD+IHokXahE/mm6xJJ/JIcsbeEb
# DATA c+TRIk1FlxnLoU48+3D11DOOgvLIq85OD5GKnMxMg3F4Qfpsw2opoUfu4nRzPEFo1D7n7Zizd2HO5h0lbIr4sPk+jJe47Uf0dwtn
# DATA NjnFucgfvi8fXwS+bFMHFySJfG0zSaSqTSGIfA2nOIc41g2nlPFBYrOMR8idTAXnwXE6H7qsNOVZgsBzHA3lBHM8ZxWIlF0TQlBI
# DATA xhuGZEdjACKasMRy8JhLohVRnoY787JV8vqOVfKm5gQln6wr5LVgDF4B5url7FJn4gvmzLUs4TCtqDdEdJmeRk3xAgnP66A5R64Z
# DATA f6gLEvqL5GQ+EpteRcXofnDBevnR5nqRHqUsZTFgZJLZyDRIaE7qTWlO62GcYWFQULdiQQI0A5n4DxANm1Q4FYUyEBKkrCNCn2cY
# DATA 74+XGtw8Qxv5rzvayPvxgjksfrI4yupDs03PNPt0PBli0whkGmgQmGF6hQ7BakZKxmhAUIOcWZ8qbjyKFzjxVvE+xISAuRWYKUFw
# DATA 3dE4+Kkh6nhK9tlsKLxg/by/hXtWD6pSQzS/9mb6ktTQ+0l8DBugMtPs5ig00rG8SY6MJlj0wcJxf+otpiiuHmFAEMyCqJBlGoN5
# DATA H1TRvLj8DPvNBzv2GzZqxdxiSdYyI8MkXoB9fAGmirGAh4TPyCLeD1WswUCPLGBajmQoZVhmE/EGYi40Xhfr42apbF8WhoYMZrtJ
# DATA uJuE7zwJdzPub/iMe+Nk+rmmbON9LGZHi6iy8q6We3eoQxdbWO+/RHHNtrqObKW0NofKhWDM34r0Zyv7IsVg+jF2DsnLltO+zok6
# DATA aXzvByvbKvUkf5VdznqMv3Bpcv59nFP2gvgEa70w49iAzJMm8Dq+kD3ER6fZ3TynvHUvEp3TjsS2ntlSJeabAw5mA9UWoPafv/kn
# DATA DSP4lSNfqOwEQXrzcDzmqYsSmhBGr+8Bf6bekaCsYM5qEQOwsNGMZbSY9HRzBV4yWs5HE4VmGbDy3OAokp8F+TEZGabNIDWzOL88
# DATA 3vMIki5FjVyi2krCjHDOsAHqFWiRGcqkK06CZIVTN9+gLGpkgCMrVr2EtFpWMg61OdS2M2pbsTe3duLWTi6B2DaCw+sk32WBpqHi
# DATA 0Wcyd9Q1L8TnOHifPSH8NiCAc36evdaysnQiWJGx5SB3LbemIUv9dPktGn/57Ddf8fb6k/OE7vWjZjgzF8wKgxwQKUrG1/JC97Zk
# DATA fLVS27z+ojYU2JmVS7vk1jxssptdMfntXmV21cYL+v1dzf87j+c5k9j79nnZNomYbGdXzqnmqpXv+tZsK/hqFsxkVyqvconJh7zF
# DATA w3SF1JKIgoXduyNnglWe1fZkO6iWXZLxJxKpqhn5bgVib0sSTyn+JNiKpbSyIcBmpf5havaXoPMZcPuuBFMNUzNLDp+MonGYjRMR
# DATA 2Grn2KuTMOWtWemg3hxm5M1MD6xWOAFxZeOKbH0jqFswAb3TyhsoqT4zGmjuYAyp1thDpVpM6H5sD87SYT7pfjAFd/CMChDhnGKQ
# DATA zHihlyPHkCJHuPJkFAqAzwYulAxE0zyu8cIWgY6Kp8TsUEJDNJ0uZjT0KP7gPLn0ba73lwU9WyJcPEfnOYStw/Ub1uD64uznoncF
# DATA 5ayvT/9VSXNBnAtaXJ+vKnD9C932JQS6RFrr9N+sdOgTC2z9ge7RIlt/OvvV6f82Kl2nn9ONX/K7fnf231ihCycdvNPfnn5x+m9k
# DATA NMHYCW69EPifwb21dQNSgUkMedcJxgm2N4NjWKk1BT05DUnM3kcj41RYv0+YN1yWLjTtdknphh6hs4+CHsYpma0LGzbbDMjOeyFm
# DATA CNvEtj6iu0yGnNRWDvpnI8NNq20VWuX6tLZE7dvoP/GWbOut1p0/Sam59Y15A7tKia1AhK20uIJaIJTCOHmtc5rryqW13g8IdOJn
# DATA ynWzWqpWq+w1qAJoiKp475MDMaiHFSx40jUKZlgL1jv/50HvEJkUOerUiFCgucJH5AhwtqCooXWuuW2GKfnO86zEs84tgNPNcu79
# DATA qt271sy6uFd/OYJ5N+jRr9qh7+TPd3bnN+LNxRpzRbdjdM9TH7oOjaxcwVniJ1Wa7XYxadIdpGrRbIBFsx6QeYCdxCUqaARJH+o0
# DATA ERVhHEFLajrQrx0G0Rjxyn4ArSLWFsoXC942MBU9IQenF5ijaTpDkRAipR6yq1pWljJzBqTyPso/qzTxVvQR2RzCK3SRz5TzaXOO
# DATA b0yxwsdz2AUrRM0CCcDGA5bMEliQmrPiVKIHSwJvjxApiwaBOskeCjAMU+xDjNIR1jEDRDX6oruCckVDbEDsj8JJ4PHOd1bhmrEv
# DATA clJaTkrLSWldo5TWuT5op6nOjvD55mYBl5kEXMEcwElnOeksJ53lpLOcdJaTznLSWU46y0lnOeksJ53lpLOcdJaTznLSWU46y0ln
# DATA OeksJ53lpLOcdJaTznLSWU46y0lnOeksJ53lpLOeG+ksv9GoNi8tndUYtoftF0g6K7fqvJNwFlcs56XLFSfSTNVajo6iVevkK7ze
# DATA 7W6u8Wq921gVcur6LEmlkrLEpdrVTrfbWycuVZdE+lHCFFTqZS1LW6rO+eQDc528mtSgW2+31j3fbO70fLfXbfXWPd9p7PJ8J+y1
# DATA g1qxEiZ+o+75fqtMht3ssnn7k3qtWa75NY+vleVauVarl2uNdrnd9mqdmp00bxgtyHN1Bp1Bd10NslxYwfLbXa9Rr5HB49VeddSt
# DATA FpIzdbeSXPcSEljchbQElvRGSwKr3mr12v5lJLCqYTcMLAksnxJqZxJY/qA6aGQSWH6nVWt1r18Ci2ZCZfp9p0m775OvzMetcp5G
# DATA PJ5O0eMDckb3SWM4BT51gXUCiQ6trEvEW4wfF0Imlg9YuTsowH4DxTsKimcPaK9dnAeum/PpKGGHo4SyOog44ZrFtla+EPmFAJkj
# DATA evbERwG57AnjBtes2BVluNZGfLSh5iMMm0S7TPBYZQdxY2v6xd/Pqaf8i1ooDscVc1tPNj9v/PQ5r9kwhdss62UMfCc5rm3Gu3la
# DATA XzDmdTa5GJ87ueQsOJ0vp/PldL6czpfT+XI6X07ny+l8OZ0vp/PldL6cztdLpvMFW1An5MPBoa36NceSKVcESndXbD1eJP0QBsJW
# DATA dRgNGWSqjnmvWQXgmY8gVvBmksTI4xsKeaF7EeShMTo5kjHZvPZuAUxbcwKGsCVMLkqi/oVtjdwO+6I5ZhKh7zRUfPwK4xqB595b
# DATA 2dF/wtHLdM1YsH/4hDH64yw32Go5jKZUHUrVjGlEFe/DsZX86xh8qLsipFrCOcZJIGeouNXx1h72KNP8kl9k5U8R6tJQg5NQ78UG
# DATA n3onOLOo0Cf9xhkks+bax6mdsv6Rfnl1G+7gNqT2ycp1NyvZ/uNcZoSMyuRBkzSqN+E0IPIhqP/wiQHzH79iEq8gb/RWc+EWjVVQ
# DATA YaNr1NuzY5C35UZdG3z2qFheVVxjbFv7C5dzXePtlgxN5vB6SojxstTZnmDo/jwZ05Tvb/9WvmIzIH3d/8535Ds9SnX68StvssTD
# DATA K/uPNyBvBbppKEznDxix70mjOop7x6ZwKTYFx6LwzWZRuCi7/TNlVzABWCmRkPVZTO7zAOZ27z1Nw80l5YOsC1BbRpsL8oY+u58x
# DATA D0gu8dC2Bx9wv+VtXlgU2vhUrjoELFh9L3vqNnKqeQj5aOxGgnujxKSoEKhXbye3f+7IJl6Aw9X83ytWTsiTYly1bkKRa2StasJF
# DATA WbI+SiIF3aIpazUSdgOYMSxZhgeEmctSIOATEJlNFsLhsOQ4dckQ6IsxKuNhQ4GXTIXR3uL0AMdBwIg+Hs5ZXCkJOYzOClxKcIuB
# DATA vscLg8w3Pg0fcYxXMWucq2P0zTgnb1Jw4M6Bu53AXYEpx3FmOc6sC6C6jdDxuri03hbCJjJsNZdXQQQ280zZ56YZG2+C5F5FFnTl
# DATA 6qLf0TsxNOO4vg2s6RIpw2UOluUI1qkix2OOaLMAAtaK2bt9ByGmQ4xp8ulAXVCIWr6V5A+HxdVtP66V/FL9E3KKOkcbKOVVUI3e
# DATA 9TZ/YpPNSxCbW8zYmj20ogDss2TDSezxVpItwsMNAd7QPSzcuSIUvJFM3sSwMtN5cXnkMeUReimFkdZRnC0MwdlMek1JUZj91+A4
# DATA eCBDrGIzg8KKDoOim6h6YL63k2meC01YswKItNghOcWPRQ4TpGcikTReqkCo6e5guBICLnr6BKe72HUy55QV/qt4prngEQkjL/rz
# DATA hVJhGkcTXOSNRiCsAkkcq12AuyvVWSkYQjYVsWFyNrWQ1sqHTjG31Cv8JnSo5nzGcs6nnf9mINTMzTiI6iDqThDVxiIOoDqAuhV4
# DATA Pmuy1/dynWQKRzePJpko0wNZJmUC1JKlAiil897UNIggWMTxHa4u+h1dZRCzrwYvJ7OFBkeUL2w5my4NH+SODK6cXZMbUYIiKwCh
# DATA owAC6qzU70Pmt8TgsSZap04cr0GqskcBBsaflDqQQjL6xwxcmStMPQHJ+ZDTUbmTPTdmWNqsVWQ2PrDoj3zO40rrDjMk2k+tQEbs
# DATA HIB3xMAo90XbECZ6pI4lb77L4rEVGUfzdUvKYRodcdnf4E9bsGteG1x2EtiARamZb4KNuTbG7mrprJcQYNe1cUEB9sdPNiuwS8WK
# DATA AjsmcaHWSFdB+6VWYv8QW0ap5Mkile1ebIFT5k5VRLqYA0GZU69AR9iEEWADhddbENBVjKlRv+K9ETHB6oKJdr1JlPLsUfa6YLsS
# DATA q4jyJhC5xr2VV4ZFiQESRPS6ROmzPbW0fcGCLljB//kPf9hcwzlrlIpmStckFOJfxFWjfjQ3kvf8S6a+xNy3BKqFSzWe6VP3c7K2
# DATA hHl8cXh1Hgk+vz/kQ+E0N5j0oqMFdB9V6LekhzuRihL1x4DAPlP4RgP+TSbsV1Gjl7TVSbqbrb4XTMQUQGWdVZ1YC6Y4YLCVfb7C
# DATA ague6nE4hySW7G4yT3ss44HRi4U+lpCWFbWuKZgB0SEI/VF2aPSkplAbFEwHefbm99cXMj7ROuPcUyk+XYSLUNffO5jBYdJGE+iM
# DATA ifkkiDiYwxfUcfMQAtBvSIfkNQkxnDQzVE4YVT/E0QKuT6rAKUJInNBcnoJMbwgVRXKVaLQrMT0ztF+wIt/eYnvKSUgdFlcovXkS
# DATA HJPfPKEy6Mr8QB0lGCmC7EDMMiEMEw5SBQpolJvOWTgOaQGXyPyEOvLUjAxqVJ3QqJHyXDICxaO1rJqJy80jRece0vxXs3AD+z3T
# DATA ev1w13r9kBX4rOUqnG/MerdaDkvCI+wHlwMiVJBUuQx4m4y93lCepxyryJBhOBxyDdvjQNBLmbyaZmgc3pF7lDljNBXUF2Gw/Yns
# DATA Zi1UaB4kyJ5FGySYK1I9hGv17kI9seNgi9r1RwNRfxSDPytAvJRaUjfES7HwZsvoUUuEtoLeP59+ffZ3p1+c/u/TP539Grp3Zz+D
# DATA JB799+vT3579SqTxfnf6+dlnp1/i7+mfTr88+/Wqop6dDmvl/YzV+PDs12e/xFOnX9FF1tsT6T36+0ePbvni7B/ouT+f/RxyeshB
# DATA LwlPykZ676uzX9DfX+NnVtz7o5PWexGiNWJptt68TDkfRuilU9kWDMWGH5rYjDDfA44RYhiA6YeRgqxv4PeHejtJEvajmcJc6QLj
# DATA Eff2Scxk/VuV9F6XfFkdyInp2VEa1M5N6+ittsn1SemJ6WQriR+IKQnlSfFmjETWmmN4ci1q2byjeqYOXVBVyIQRb5uE04XT09uh
# DATA za5cUk9gPY/lPPQgyixxsx4BCD26CZ7nYezDbFgic41PlKiPVjhnnjWR/uVDB2i0aDLBGR2ICVFjGzHiC9nfFhngYqd6VhJ75xfC
# DATA aew5P/+Ufl5L6l3Kvb8kCzA34tqvwbPv5Ngv4tdvxq2LSRZrwJLWe5Zd5zqU9IpF1YsiElINmG6y4BFT2yUi/ys+sSSiWLI4K2us
# DATA wmRxHM7jGT8TpnygPSa4NB/Fg3QXmbwPUIeyjFXMEVUvIgS8cZeKP4mwwSQmVIY9W+LoM3OhdwbpIoEwWMAEo1TJHM8v6bB9EqL/
# DATA cImW3DLCgyNKgAissFKdNoY0GIvcVx/Baq1n5tTwnBqeU8O7RjW8XbzHTnOVXcHujeL2y8D2q0DtThXPqeI5VTyniudU8ZwqnlPF
# DATA c6p4ThXPqeI5VTyniudU8ZwqnlPFc6p4ThXPqeI5VTyniudU8ZwqnlPFc6p4ThXPqeI5VTynivfcqOI1W36v3r6sKt5w2A0HL5Aq
# DATA XnHleSdhvJzqW71rqcbVq3Wj+lZrt/O6ccN+p6vqhjIYkWc1SdSzJBqNatY2vqjtyeEpv5tLr93w+/X+SkP5zZrn+/7Ib1ePa43G
# DATA p+WW162Va/Wm1/XpT7XcwZdy11/TcqvSfE2fUmtWR43Wp+22166VG2QHtcY5qnMmsRWZOL+9tgI6lnIfZd4yznozq4B67r3favT9
# DATA Vr26kuV6q+rVmrVPy1TWBllLuV2bNBuU90/LfldfuXQBav4lhO64V2ihO+lgltBdu1GvNxo7CN0Nhq280F0w6PYbmdBdu9XstppG
# DATA 6G7Q7ld7ltBdu1avNdo3IHSHLlXejjc8di/WrUV9uO+FNApEQUkSLizmrUjF1XnBLFsuyyetcMtKkErX0EogshDvt9NaF4G/kFP1
# DATA OPZWZeCknlFLYGuLbsKqq5k0sDwvIafSFum69VsFiop2qzJra2vGOD69+lXdpga3gxVcFxRx0m5O2s1JuzlpNyft5qTdnLSbk3Zz
# DATA 0m5O2s1Juzlpt5dM2s0Wc5Ni84GtuyKkNsApt1f2vyvfeMmRZbmU5Fk8D8ZyP3rUrXeD+ajCM8k9vrh/i2oAx1HpPSqINgPHzGLG
# DATA t+/l3nFbvtGPKY8i8/gtbMfbq9mpfCSHyaxEiu8sJMPPrhw50wpiMgU0RzrcIWp3iHrdIerCMR93nNodp77oceotxLfXdcxaegHj
# DATA YPC1yyqrOWb9DIk8bkJ1YaCOZyvLwFdv72hfUdrqbjflAEZGAK+eysYm9T3TLMhrMUwiJqBrKtkGjv3LohO2WPBaVKW2mfhW/Cmo
# DATA mI1bQzP8/+y9bY8jx5Xv6df6FDkzMLrKItlMkskHtap1W209zUhy3+62tXctrZAkk8VUk0yKSVZ1WRYgW3fuzGCMNbA7wAIXd3ew
# DATA 2AX2zb7Q2KNrWbY0L/YLVH2F+SR7/udEREbyqch67u6Q3d1kMjMynuPEiYj/D4eqJf9Pia5+3sTXXDAR9uvLIty0IlzZPL48qILS
# DATA xvHgaNKVUyKpHsp0e9X3HAdiIYa+FcOmHcF89FbyHu6rFhUZ0aBnF/dwn608HsYY4IXJiT6Q/E4PKpvoQ/gYfsoDHdpeSmbJuMA+
# DATA TWqlA3j9B0celDRRyWLw8sQoEm+90Lmk1vG5cWqGKsQuBUEBwszp6wA7CYweFZI+Ds78Ca7JUTrFujtPqViCacgWsSUCgNPgrMDI
# DATA y6hdnCTzZO3mji0GAJMNvV+aDCPdEb1Ls5cDzJD6DMDg9t3B7mCVIEQ762tOBzQ8PweLHSTWWbLrLVlntz7nduu2UNhrlwfiBXNr
# DATA IXjR6BvkJAGZ+pOy6LbiH7T5GClMkbUM1WtXFXpGFDguA5u6oIB00eTUJWpSy+GpmykhztU/ZLVNU2AR6dcnSKsa1lm1PVOQ5j09
# DATA eiI0SwVOpfmpbItFmGd1j3KSLqGHjRKzobLPUMHoQxopQwmBSU3KGygKnfwm32CMknkJbo7zQxZ7lShHlMU6xu+YiVrMc0CKqugZ
# DATA TeNJgZXZOTZalT1noWnFexsfwAYpgiIrAEcw1kT7ARbm1sf6EaArKta8TSnq6oi/oSWuujS7RWwoCZx7BZ7yFbwjbJYVVSf0GNNk
# DATA P4KKVcmzjOqElUWHHoMKFPVlVXT1Cxdj/AIJ2Nh9krM0naW5zNLMjVPOY+o8pqcZqNcvTCkxSJWy4iRJhqxSxw0ik6ccDKSpLBVJ
# DATA LKl6XhBnRUEGI+jOoRlhfZqpYOxZ8WT1TrUrXkbcjgL2JlsJSt1R2qRabuQw0fONGbsJF3A4wAYGEch2ULBNoGBicdmm1ao7jZ+b
# DATA 6S76y+r7tUon56r6vPpuLeOZNz9uPkYsy78tOS7+K359NcpFF4agXH4yiqgzGbNrsYgji9oyxPqGH3j79kpGpVamC8qN+EGkCGQ0
# DATA BcFWucFRgex27P1tU73o4esU4yVCxh6SFGsecqoj5R4CxtZhmPZFS1Vb6HRpMEgvgoNzJfn3+DDh/OvSODXO5161nM+9WtPKvUe8
# DATA UINkc1+rMgmKpQA6T1mOUqQx5S7xCw8i4IuwWddTh3BFqPQCcivXBrfPsGB1hlkNWvLsLepTKXZvTngqO5YJTJZvlblaV20EVr5N
# DATA YUrxMhkbTvFoNsWQA9HSQX5ixSMGw3qo5tHsSlHwzCTsADsaBzcg7+pb5N19VIGJyEpk64O57JurdtVKeS77CjyVZhN1X4oipXmq
# DATA KKWC2CetEfvRu5PwEFt59dIA681mSwPnyTO7D98yy95bnV/ZaKAQfsmTUFvXOpPeZE6FcCOA7hN64QHZHMZMJwv3CTW8gUI7dVl1
# DATA eJh0meTn9bEO7D0UoWBmWuGKWT4xqzIpDfSU66zJixZ9EdlmD2Zb17TK6ozLBkbJOOMYyBtoOg8f4aryuow8v0k1rKvzKvSqdd4z
# DATA RBUV2wLZhUDTJeWIEduNMfJc1xJvfxYrvhdzY5X3hs1G3nJ+UxFez4tDIsN49eIpJGZtjtf/ffzNya+Pvzv+Goytb7zjfz3+3fE3
# DATA x//9+GtGb329COz63+mnfzn+Hoytk7/HLZ4guY7/7fhP9NO3J786+ccCwqEwKazv6Lc/eid/h5+KdMc39Puv+U3fHH9Hb/765AvG
# DATA gwHZpQhgv6avf6QA6SfH7HoWXCoZ1A9d5tDmAUkfksbwgVKT1LjAyawzZfV76VAow6KpwBcPMP2Lh+KClHYLF2oPp8/BAYBCCT8F
# DATA DiNvROXtnh2lkZ+Eg7UYrzewMt4Nj0xMHcfL9rWoDuKqQV5LSuXySF6qFmZLRo9UtRzEFM/J0fz9Uhv1ze/kKulFwrzgMlQxES18
# DATA 2Zkf6Xg5oNdmRXfhTK9HUQY6yFgQE0BSdZdlqBxccl6K3gZ7gURGmKEK5hQxPD9H+Fry3o67enZMvZtMr8U5pVK6QPY6vTKutmcW
# DATA W9l1ob1OT4VDezlz4OLNAU37OpsV8EKstlyVBXAZBsBG4/+Ww//VjP5SMRdywYJ+3bBGdRkcsIXkA2qKtaGUOe/rU1bgGgjVK07C
# DATA fDrfmaqtEbwFgkVC4nBi3qSD4pTLghOKU7kONiKDPWZfL/xB2ICTwvUWTcJBQVlyNKDF3RmKL+pyMcJYm1AN4TXkboZ54ghrU8Ds
# DATA GIF5QIGKywPOKWrjcM3EoyJlMYPYPbIupvEo0o4qXj5D6FiGhtlSEJuFXix2iAFBOUqYo4Q5StjlUcI2HHI2mgNtajpf7TTgLLOA
# DATA i5gEOFKYI4U5UpgjhTlSmCOFOVKYI4U5UpgjhTlSmCOFOVKYI4U5UpgjhTlSmCOFOVKYI4U5UpgjhTlSmCOFOVKYI4U5Upgjhd0Y
# DATA UlitXe3yz2cihTV6Qa/9DJHCFpaeN0KF2fniB17Vb/aDemuONlWn3rEZLaNNVZuSQ1xGUgY1VqQUUpbv55R65suu4tuFV8/lv3ln
# DATA LvSg5V9i6K16FnitlQtcUpUF7lfrNgQsF3ir12y3e/OB14PWhYeeA73VhMUmkDK/noHegmYugCgIw2Z1oVnQ457vNw9qwaDS9PzG
# DATA KQSy1XWicQYAGTc2DSCTdpsDkAVhq74BgCx3BQCyoNvplTMAWb0TRM2yAZB1ep1KN7IAZEGt02pdOoBMN9C18KmSH2gKWe5+Mzrq
# DATA BYJgE9pYPgjNG8v6cZ1TC45M69E2FmWWPLPpskCpriyQiu14qJSWrAn7bBDl3pzzKIhlgOd4/mK8SX5AdgJMqiUeyYrxSEqmzC+z
# DATA LFnoCxZeULmj51rUe/uZXTIX/Sbbc8u4aK1WK09DwyrzakpZrtwKc2WxxtrJ3zjnezDuQ4chcxgyhyFzGDKHIXMYMochcxgyhyFz
# DATA GDKHIXMYshcMQ4a6QKF0B1Eh4mWi7l65wE53/jQmsztK937+UQEO1YNojy3YAjraB/hpD1XyjqnQfLoM1tFkZ/ezuLcjD+1+poOm
# DATA FgoTJBx1otKILNTdonrVHTv4O6zqrA9u7Ej0du+gK/jw1uPsGFtXcGKfW3Mc7CPU75dSxLGPNe9F+ukpSioredDEeLKjeivoE0v6
# DATA KQGj7st7Y7V7P/0RDLs7lD4E/ir9tvsZP703vsNnMihO9ONf8DWKx9LU5BJssv6OyfA7UuswoedGn9UwyvM3lb4z5b1CwumTP0b5
# DATA 2XuMQ1L585cTij4TPCg/4kSyT2z5O5+vfh2T3jpRPNjZoaQWkebd22zaAvKmsoRiQkk29YIaEqe+xG7c3c+yCmNdlrjb91HG2Vy8
# DATA rAapWCJXJYfUWLD7WZZhKDoUZ0zZGL+qyHks6YZ0xi+/rG8ujWdkmnymYv6K3IlTdnRfgSNCE+sPcOru37/4J3WmEdi8+GV/l7oY
# DATA isRC8EV/d03YOB5ph/0QxyV5+WMx9M+zuvC5qiM8mdRtcrEqqwfu5Gr/Halne5jB6qpn3VCoBOV8i5rMRiIlLIQ+rg7cyujCa+sM
# DATA 3KzNq6cmOEN62lNcvnZ3YdX8LAfm+pl1TeIhVFaz9qAShajoJJk54JJo8RmUeEDzIdOn6hpoHpOxYjcXaQr2MB7RdHFZoFhJo4ei
# DATA uUxyzBinM3FGnQmnL/H860tsS5K5CboTvLKS89evx8m8h0PwIHJAfFUfnA738appMkwmNDNby5S5iaIVz84R7ssgzSxqbFw0amaZ
# DATA iMkZWTNebolIqjSvsN31y1oaWDCbRk6MXqZugYCn1JNM5MMWen9CVllBXE+iZY/IG8tbVvOSMWaRgOsJ66E/m0xZ6itW7x3TyD8S
# DATA /YRESX0YEfs1Qh+nKY8+R0f0cw3HmVDOhNrQhJrrX51olxPtsobflcbXTRDzen0Wg6mVl60yUl5viS6U3ZQw8oyjBA3tsJ/kRihB
# DATA COgBrOTdg4gNio41dUKZCyv4WPSEmmM4iHtQvIHoNpwPIiE1iqKuxoxty08xEVXAByWnDWn1whIlLQdP2QSeMkyk6FjvXn1eB0SZ
# DATA sBtNJPDl8+q7sdtHuNn3+dPqO7W5o/hC/PlZQKfYubelSn4ThuNqnfysLHIsC/bqaXF8nhVlIxvGr0ky2+9njeEThr2zhIfGJc1G
# DATA ZDyyFlW2YRrt+SCJWduqw+ahp0/Qw2qcsdjcmOV7YWxSHPaj6UVQBs6Rf8F2+ffjKH3isbPdQgtAG1fBnUx6WTJOXOEp8wxt0+Ew
# DATA HDyhvNLygRwebpsNgOlmVKMXjbgMWLwNpyC87myixXVpkLoYpkXWDLeFM1TW51vWqiXfXqcxXvb9MVNnFpvap2wrqnNRtFLIEKtH
# DATA I7AsJC9Zmk4WE1JF74rSacn7GwZiRJ3+KP50FhkFRaqkNKEDK2Hax7SjH3JNRL5OVcW9gNzMuqlt8/KUOqh7PcnJD6jusAqilmo2
# DATA GFKTSZRGrkJsoSrUqEHCk4XbeQIpyDlTVuVeyLKLCvk3iNQkk7NdacgZUe9efhi+rhZc364Fvx4O2I5QU4XIZtHAOOAMSWdjTMAo
# DATA geGkfaTmBh3RWZSdziWPV2qQuyxHPlFsN8q1XhRBRBFTLbIoonQcdWImwor65eSI9QzNJHwUHV5EDtpj37YVsLw+C7OhVMFWULkm
# DATA 5qKm4NK0a8hdGzp7Reox07BOCCoPZdQhGdgw1bGDwuuTRYj6hSxjFVAWPqRKDR3IA2wVU3tsbixU5TlybWRBOL+G82ts6NfI1zTn
# DATA 1nBujTOuCa10gVyaRrmqsjn6K0xxqubGu3HtrIx13g1mMq7k2PNGb17mwO5vdXJRXzOTXt7VYI+c5oqe9XIuZecjsTOEviW9npgG
# DATA YVfsgpxDgne10M9sI5leZ0dtT9lVfhHdwke8oR+vkEipp03PqL+beX5Vjm9iGJiQcU/GC5+5w8Vh+FTuKMs5uWjMR/NW+054kwyn
# DATA xCrTjaOqnjZR1d9NVCunRtVvbhxV2faDyPKn0+Kmb89iZ66Y+NWWRc+3oldZEzu1Kmj8WXIugKd/4O3d5n2KQzKx5UY2PybDu6+K
# DATA tEKWhTgWYtfB7FKuzo1pcJ/KcdzbEkRWkY1vxmof5tIKB46YRDQZ7Fqmdk7h/z+RbdrRE1SamPcwShqQjkwZDkMa3gHbGdOjZKBh
# DATA BqaoQNksVgMpFZ1QTbaEkmr2/lpISwzJyaDIMEvesUVv6YKHmQhNFF6UgteNf/GLGEMKu1dGsxSC/OkR2b7JMM28qHbM+tFgfMrC
# DATA 8VypZovHtl81WwaW/Jc9W/T4A3zISvxMgclWLmmU0dSqPmLDcom9GFa5xTqcTcgmJpPOph3+N4YXfg3aYJ5BePIb/L1IO/yvx18x
# DATA j/BPx98f/947+c8nXx5/d/ztyX+hJ7+nT4pbyIxDEAslcA7ZYyDiV8AonnxBN/zu5B/ooW9x2/fH/0rh6Cd/f/w9cInfMAaRgnTM
# DATA w2dhhmGqVzax4AoP4glylJ4pKH8ldzgaicHCSYbuLBEmi+gBlaLQCGBYGYIH9aTa6BnHUYdm4+vghg/1NgYaABit5tCG1mRCF9hV
# DATA ww0XSuXy0IaqjujbwNnQxB3+ZeF+bF+xOtxHSU/tablwtCFHIAc2jFOu7A5ruFmxXTjW8I2n4wF6mVA7Q4ZJdzYIQV5PpqzZU/I+
# DATA QN/PfVe2z4sXv7Axnp41+58oDrMh95SpbIOCCyWZhnotKxwJOmYBaHh6FVxttcy3rOvCGZ6eBoczdCP9OUZ6zS08ywD/YngKr2xw
# DATA v/ixfaOhfcuR/WoGdqmWc3lgMQuvq+VcBpxwLpVYAQAJSHH+4o6VWH3OcT5Bobg0FVQOtDW9iTpF8fDma9lWrCW6YSWN2Cs6n28b
# DATA EgmNlzWLXTpNOrziyOOxRsUxP45rSZfm2qPURD+aTRIvHDL+jYf8iMyGuBNjaTxnE+QsgOgpDhYj8G4Eb5TaUa3WCsl6oOJ8LwpT
# DATA RIhtu84UrhgxEtmrI5Q6WVtXRd2eHUn9crRCRyt0tMLLohVuONRsNLXZ1DK+Shv/LCb+RVj4jlXoWIWOVehYhY5V6FiFjlXoWIWO
# DATA VehYhY5V6FiFjlXoWIWOVehYhY5V6FiFjlXoWIWOVehYhY5V6FiFjlXoWIWOVehYhTeGVRj4tVrQOSOrMOr2/KjxDLEK5xaetyYV
# DATA Br5X9csHxVbrU79RrDa8RkB/96tB5dNay6t49YpXbRy0Wrlc6vjtaqc3j7GjsOpLMXa1BbKhnPQTgF8rD/ALqv4cwa/WzMpajq1l
# DATA BL+oGYWdRXCixQdsBrngK9VWPvhWdWXoJpm50GvlYE3owZlCt0uk6Xu1WuOg1hpS11qstQ5qrY1z2l+EETZ8L/Ab/XoQzIXSCTrt
# DATA dmcpinJ77KC0G40dlCZoYQfr3aDZ6J6KHQx77V49hx3s0t/dioUd7NaDRmCwg+1Op9auWdjBSlBrVi8dO2i2qUH4f3+j+foabp/Y
# DATA t96CXaTN8bm3mYFSTb3eiqi7icOCxG8pwDBQK3GVBVofFhYXXjDndreNRl0g+Xk3mXueDzvAq8sfO0y2TjfOoUCbTsgUMXLzQd0N
# DATA 5w0VCxuYj6y9uUCP6GrZq7zM2yuLKfmkVeD75L/UH3vGvZ44OJethfk8WWO2rE0y2xMOOOiAgw446ICDDjjogIMOOOiAgw446ICD
# DATA DjjogIMvGHDQ5rtJssWLIaQ0PiqO6O/+qFl+uVIu0MxS/XTIRbgrUzaN+XpDDsnwQTc0spf5V3DpOkMEHHn/3//mtcr41o2icelD
# DATA +m8E2hqFe3ev/NqHtz5gLXU+R8cLNQiEfpQgSjzloQhLWObwDeLitY9wL9PxwnaKEHfNU/jE73rHPsomqfOidAo/cvSK9++//n8R
# DATA mYW071Qr5ZflKot7omtAkBpl5hBi7mz3aWe73Znu5/1M97aksJtw1nvOxbYeE/YumoZ5ouS9h2pva7sshYNd6+nwZ+do5GVQwOYP
# DATA s180A2xREuCsBLC8v1af1X+XqV1SEeQ1vcjo2vwYrsfQ6yb0Q3rIZ7QfwAmJqsVSQP0wnpS8R/GU3U9a8F0qoAiXz8ZyPFkVbu74
# DATA fphJGY0h2pj0+CxyJpozp3CzUM5PIpjKoZHbgU109Uo313QK1mpBzhhyxtC8MbTQozrRGyd6c5oZdTPEcB5IfWWiRTcx+ItPkrZR
# DATA xHlotBuoGcb7I0X+UhpqCh85oWGhA3GLHm4WJYk0BH4V7lGNx+EN+SzfITo0cEMObO2WJZopG4O/HkN1Bv6xTMnG5sGw70JUOxzu
# DATA azPcFyUF+iQq6VNuNathX+x2FFlo/rj6Xt6eyz3LY/70LMC7rLzYkrvyaA0/SeeqEFfuo1VQ6YptJcCVx4eJiDUlMwjGhJBjEcjK
# DATA EC1FSySihofshRJZJjEPaVw7gBf5F5BnmQzz6kWiUkS2X5KNdyEEYah2hKJR32NDWZ85lUajZgfLhZ0XBaDNwpvYJFkCTY5pKQeM
# DATA DVhQ5oyhByxB6PPxr85ccg83LrmHcsBcrHRddO/CFkFHGDIbgIpjX6l/p0z6isasjqNYQnl0GIqPJX1E7ZuKQCap9zSfER5DtS+K
# DATA e9NBNFVggYmKSzpOpucvslzKrq7Mst5kyzL7yTpameqXpMx+AgEi5GM7oQjZgCiWJtLrKFrQbF8YWZS71InjYtIja8TwtHrRoWhO
# DATA 6cFtKpLwuFMWd7ikD5n+xswV0+i49Nuz9Oj8pZVP0zNQXO9vXFzvhwC382IG9fUZjyrti5a+aQzU6+3DH/4kOhJrvx1CQcvrJ0Np
# DATA WJgcjDg01qgbeVRQE9DCgMoBr4od8L34qeDjGJqQFea88Nv5Cy2fsisrtGwU3rLMHq8uMz2eq15RlANxLSsv8UdgHz6GAWpCqbAC
# DATA B+KIYXnkjhon2Bvn3ePy7TG+izohiJBh3BPLE8emvPGMD8+xeMIIaJcL6PeyuN/8EqlsWiLvR0q5DsPHVP2kCJdyPijSA4w0J7E2
# DATA RKgv8fh4F1rAkQgSChhQtRru33hmjQBgdvNQFqfaSEHpiv7dBbSZxYScqZiuljB3LozJi+Bns4JwjjbnaJt3tNlVyvnYnI/tjIuN
# DATA K31ylyQ4LVNymelhBETlho1pXGzXCDW4JPJczpOl957A3udN1lh+avK+GZ4Jq99PAZ1loZjuyrqUUeNOQ53VN+SwHWpvmQF38bxA
# DATA 7drb6QxPBdxJABngTn23AHdLsXG+XNbguPLGkDvZzQN3IT4IY0woyFAp5ryacyCqBzLvoQ5hwWfXKDP2C9vavUMsZPL+okZ5tZfP
# DATA 9/mRx9FT9ERd6yn6Zc1jNX7sbbr7yH6mVl7jJlyJqNOmKXbTkqU2fXYhdbbr7rBPoXifkOU5io5KtuSz0nWWTgAOocPE87mlhRMF
# DATA i9Mb1sY0TVKmO1adqbOgOGF6xQM3BW3c8eLQ4L5FPPbK3a/VtfnFatuZx4BLKrBqpcz1zmrh1EfNNPxS7cnt5Gsq9KaVDDuFolXY
# DATA C2ThP5Wub0RxHMhUkVWzx7MJQO+ysJ2krJ9qCWRvAJF7ToznDCFHvUjUmYS9qYWQe09fK5787fH3J786+TUgcse/X0TH/fNS/Bt9
# DATA +Zqe+vLki5Nf4bJH/3xNF3/Hf38FcBxd+fb4q5O/M0i4b46/VgrpUPgaQzuVhmyHibvxpj5b5qFn6oz31+FB6L3RjeUslojeq30l
# DATA PPvtTeJo1KUOhL8dJpNB11j/8HzPxuI7hStBXGeDI6brJnBpC0WUnQbZAoXqefBU9JQaWnctQu51CGiw1oTHfwtPwnHkshmB6RSu
# DATA miO3vGguDybXp+gwuSCDU3N91ddPg8ndD0US/DKAcrz5imxH+pfGBHFdYTRHg3FAuc2K7sKBcpJnIZs5I3RuMq8y0ylt2KjJ1FA6
# DATA KLJcdEXhBT4a3tDvsrW9PwupUUwj6tt+HKdPCrB+6On7D37qpeNIkTJw/J3SplRhZmwDwbU43YA2t7yOrjZxlrbBm4KdW54Yh55z
# DATA 1sMlWQ8aS3dmo+GFcCFencFwSfbCRubCltbC1RkLUkmXZYYxFG5mQ7sMip2VDQDNYZG4G43BoSJTxgzUJod4Nr8iWzrJcDhDd40F
# DATA vHcwg+iww4IlRVLKl05kj/iTiB0U4v1DhqVqsz2N9FRkfL0XT/gUbZpuTLgDSCtVvlkNE6MMOSCLcCJ+DvVrj+bKMR9w4B1B7yWf
# DATA 0IjmcfI6lIFJb1ryHup4ywEFBQubdwIv2C1yVkAjyIymBZPMkB/QxYF0cJ8yOe6I95jTPhJ3De/ljEbM0cEJebQugMhUlaBcdcw7
# DATA x7xzzLtLZN5tOHqd6WDXOrP8ymcaF+FRPes8wwHwHADPAfAcAM8B8BwAzwHwHADPAfAcAM8B8BwAzwHwHADPAfAcAM8B8BwAzwHw
# DATA HADPAfAcAM8B8BwAzwHwHADPAfAcAO/GAPAqfrVbrZwdgFd9pgB4y1agN6LgWby4Soajk9NoWb435hRKg2Yuu2pBqxFEc2S1SoUK
# DATA oLaGrGa9unXmVzcr7Uq9evZXV+pnfnW12WjXumd/dbV65lfXK61qrXH2V9fK11bWtca1lXVQu7ayrvvXVta5dt1qXmWG59r1dq8+
# DATA b4bn2vV2rz5vhufa9XavPnfjKl9bWefa9dWWda5dX21Z59r11Za13a4rQf0qM9xu11u++rwZbrfrLV993gy32/WWrz534ypfW1nb
# DATA 7fqKy9pu11dc1na7vuKyttt11a9dqanQOvOrz5vhdrve8tXnzXC7XW/56nM3rvK1lbXdrq+4rO12fcVlbbfrKylr2/VQKXvVRqUf
# DATA 1MsHjeBt+pp3OjTa9aDWWfpYrdbgx6r1xcdqcHQ0tjHH1ATEgsv79VyQfrNarSzGJCgHXiUI+pXysBp45X6lPJcb7SAK2o2lSPbm
# DATA mWjq1YymLv4ci6beLIdRUM/T1P1W1a8EOZr6HF8dNPV21Or0Mpp6UKnXa21DUw9b7V5YzmjqNT/oVMqXTlNnZ3CxzZv0jadTFts1
# DATA Fj3ztjbFYW0/Mw9EN0txy5bd9EaNBm/QxPZMZqIv7nasw88qr+GDYJtty6hb2zJWAt2tUNez1qW4lNMyMMsuukbwsYR+2E0OX2nR
# DATA j/hT9lQpfl6iVw3hAluxBFtZCG59HmYBemqrqd6/JstW5tfxkt0Haq1X1zCzDKD2gmae7sLciYL88nZ5NWzdLqk17vBldY2d3OxX
# DATA d1B1B1V3UHUHVXdQdQdVd1B1B1V3UHUHVXdQdQdVf8Gg6pnFqLQbdnaNfUep9h6K9kcm/HFHiFXcZbOtPDhiXLmIihSHSTfaE3QF
# DATA XZRttmjU2TURmSjCBtmrBEE94KuY5YlsWrqn2eg8NVaIc/UbGqUGpCNicEFMIcy215TA46GCjWS/1OUFybSLkLkw8QXVnNtGKaWh
# DATA OtopF+q1XRhHOKiyc/vnH6r/Xtn7q7/AvxMO5qPb+wUqV4vTzmXrLcLpoSqw99lBOIoHg/CVSmE8mNG0P32lWoBk3CvB5z/nqPA0
# DATA 1sTlI42nfzTb349SGRdZgMx7eO+9Vww2vhPFgx284eX57PlRyW8yTf6t+HWB1r/O8j+ZDu9cKBKACODQJB9BaH78OBaovF+q6CDR
# DATA OSuWCEYFEbyApp4IHfILVZ2BJt4U8nxTMpd1DRIlIUi2KCA9Z0KmIUtXX1tnTnEGx70VluxnZqIBibQ5eVp6Oqvku3cwssBxNaeR
# DATA A7EPlQAoudiSNxxjGQj+spAX6HA6dU6nbhudujkxF6dY5xTrlmj+rGZZ3BQlO288QTtlDa18nIyU3b28pNv+DNK4EGZapd2mwBYj
# DATA 8GbjTqyCxvyO1Vi1WBXTaOcl6fJorQU5OnNfv3L3AYYm6lp0xMUbruWmfibjtlJMy8hXsIETJtQDAwjUDZZxiqyiP2WBegkuhZav
# DATA J2O+nuregVgstKaU2hwQW571JOM8oWxFcY6gjU9JiWFcaw4hH/lLehyd6CkgaiLrhZ7KPEwj1SqlPk73j5VdxHJ7mdKtGhp1+h8Z
# DATA Q8rThhQU64D3EaVimg8L9UTlUMw6FiXvZxg5Fx7p9GfQLdb6Y8pcKXk8acgNtIIHFgCqeGoLOapwZlGQcQmFPum50ccyZiVGhBlU
# DATA TK8yZwnSdTlyT3XxkiOqV+fGYnJjmowV24DrSjJhNTmon6WzMUZobDmGnjPVtU7Utfr/afhE4AqwCtmeweRrfKQKVQ8u4WF4lFlU
# DATA MgBJ7OGr9h5H7MjUcWOwa2iZYgwitoccrlvxdF2y+f142ycJZVobg2HIdY7mDTrh78KD4lm2vVYFZBpUXi9QaKgs2kVRwsLWmEuO
# DATA peTCLnXhsSHbKEE5nQCRodPwJz3ByATlNOuGAZ1h1sqMqcZUO23KqWygPmeQHLHXdx6yJspgz7/AWTbqOAPVGajbGKjOHH1xzNGV
# DATA ZuYNF1a2F/gXEWaDnJ0qLYb+nvZ5QIKtoizU7BHW61EorJsqv/xsqYmeBnSwtnIIbo63yNx9lTro+Zaqj6PlNnk1y3ObvNRRs3DA
# DATA 35a1l8VjYtL6OwncUvLGo1FHR0epL939ycIpM/bgk82zQsjbepa/cLrmIGB6I43Wyn5d2Yx9rTzN+aONMTbYlos3K6tMywMzr2M2
# DATA tmxJw+CkwR72qJ4uGMxX3sDMm6OWg28OXzFfF16fxaj5i3rbUikWiF2nEj5G6sUFisgkItMlbJPVrQAfc+0dp1+lKWgCcL9699FQ
# DATA gN+Um4aGzM2NtXxDRUQ+yM9aWAYc1PdxlIwH1EI/4HUP5EU2/2A1M0VcFJnknE543nCchqi4GvRmrMV5pDRHWZWejq6a/BljH7MH
# DATA XZ6KmSYzDOyEkBknY0kwS1FdlSrtNRF7MCEjsjNdH7H7vN7gpbD4j3T01EWZSbMF7oWoSpxHyMnDCatmJ4cjmrLRT/EQcui6si6N
# DATA zX2Z7C3G5gUUKXbcZGfFn9WKn69yzs/s/MznNuBXThcuz89seOLzPA6DVbuRmK+r4C/rlV/64Y2nY9m3w6vgZMpEySzVvtZTeMZZ
# DATA MKbfsy4ZgG/zNACzvzHQ2Bj9H3A3iIjlAcb6hoyxbKYJ81xhtcqO35TjfjWDWK3DyzSPP66+F6XOZhv77dcwihdTxmvpJnX4xogJ
# DATA ZZjvvBW/fipi2gomnwf6ooln7bRiCbbgTPOqv4L+UVTlAvaEUHulTFgfafO4hZ3WVzLe9GnRrW4aW97IkXVgQ+oYqO+YiyN259io
# DATA 8Wk3zxmX7yZ297yULCa9TGNHdQMm9RsalcwdxCTiNQvtmX52AdVmrUA64EE4G9F8CAsC6TTPqDbp7wJOw2YXrxFYlCH07BOQmYGQ
# DATA ll6m5N3D5YOY7B17kYwtoehpR61meLIeoY469BQ1Exs8QgHYHKXYsMazDp6xiRHFaxXKUJqEsaI3gSUdjqWnnivPzIGiesdsE0ku
# DATA Yy33iEHyLHKRs2KXPJrDMS3hMPEK2zyIiZlW3SQSfJSa+XngRB2iklFmMDK0M1V4HzMKnc7Jft5mTRYwe5bGHXh54sRCZh//t5Mv
# DATA j/9w8o+gWh//6eQ3x98df3XyWw/sbPrhX4+/OfntIj37n46/P/4z3ff3x9+d/JbuPv4DPfxvdO+vTn5T8OjT9/Tk74+/P/k1KNoI
# DATA Wkjav6K/vzn+hjnaX9Aj/0K3gKT9R4/uAq/7NxTsNxTsV3j6+HcUrT/ykxTE7+jv74DlPvnC0bVv/oSQOrFkGBVBlhNEluZOcV/V
# DATA oWYKEN6Al4F5tfyBGiFCbdMWBAnGziky48aDSPHCFO2Ker+JhtozGywzWtdStB/iIeqDIofOzs33su7hquHZVolcHjFb1arUmunx
# DATA Ba6Y6fzd7SjMuuvX6QtXxnZEY/1ForIpXGZXx3okU1srFiZ1Lygre4NCu3BS9v1+Ap36EBBzGlNH2n6lDGa3kyJKcm9C5bawB1x8
# DATA vmSxUCd1EA3uIK593iZF9l1qe6nCVHpDvTllm/q32oLJWtN1sa9PjbzDXrth/ZzDusZbbzeavxie2yscyS9yIN9oHN9qGL+SUVxq
# DATA okl6ttv3WpvKZQCqTRple+iq5HHnrTw+XM4F2UlJadhnqYxw2pc09LARsi9LtrL6TNPzUMi0k/7RtD/MCszaCxnq3FDIYgzFmxCp
# DATA 3088E10B72rmMsdmlHjSapbDeUvePf6RBbpTIROzorMsYaleFQGl02RM1lZfUXCnYRsZJgfsxHrIUmUA2ZRfnTgVfQqdpR04Ixxf
# DATA 2vGlHV/6EvnSGw0pG81XNjR8r8Z2P4vpfgGWuwNJO5C0A0k7kLQDSTuQtANJO5C0A0k7kLQDSTuQtANJO5C0A0k7kLQDSTuQtANJ
# DATA O5C0A0k7kLQDSTuQtANJO5C0A0k7kPSNAUnXKtUwCM4Iku5Ve+Ve8AyBpM2K80b0aDs/4GINgn69XDmoVstv0/dfzOdjFLSW4K2a
# DATA nt+s9YNa/aAJvFUz/1jH7za6/vxjQ78WeBV6tFou+g2vUqUPXrVZrNW8Kv2ffmsUm16t6gGe5RerTb5Wwe2BV215VR9343LZa3m1
# DATA ZrHi22/lnZB5tlW1G4T18jK21ZK6ESA+jQO/Mg9oa9fbfruzLJTaAozPpqRV88hgCdcCeNWz6lvNk8yjMGi0F2JYqdTPH8OKX81i
# DATA GFQvOIat1gXEsFnPYtioX2wMq43K+WNY5SZxSaVco0Zy7hjWqpXLK+XAb54/hkE5uLxSDlr+BcSw0bzgUt4GpCeDkAbpyXhmgfRa
# DATA tcCvtvIgvXlsHl8J50F6vW4rCjKQXj0MokbTgPQ6jXaX5ugGpNci67javHSQHm//LK6z7kvVOT7d59ZDiyy6nEvIb+ZnPToT2MaC
# DATA y5byHpsed4qVbrS/mwt5jtD3VkTjehwWJO7zzu8qu75lyZvhfPPr9ypknqxtuqZW0uY7+3OrVtIRjKc3HuUsd+NYwBED7QvHxrDi
# DATA lktAtWUOaPbDWeEpL9gink/VpnxpoDAsr0QDyyvLt0MtvKKEWJPNas3yyUTVjcEuYbKKg05rNXQvK+GCXSZrZhGLtU0l16pGytm9
# DATA vnB4KoBav3IalRXUdvNRBwF0EEAHAXQQQAcBdBBABwF0EEAHAXQQQAcBdBDAFwwCiLqgJop7bJ0WQhz6LEDCd1JgGbbyHckPPh22
# DATA J7Ul7v5Pe/ixiNpyhwMR8Yg9NbyprxS3n5cLlUKtUKc+Mu7N95Dqtt1d/bi5+w6/zlTEnVEhBv9tpLu9PfWE1evt3hmtzSUA5PSI
# DATA lcVPvUdGyad7d5/qN0hPRleUnftUdWf0H+h19hxjjKNjO7uf5XLyDh8C1rYiZ+juXKpGe3cpQXz8EsYoz9vR/PgcHJJQkpOfCvNH
# DATA QXOvpCB4u2zO5aehH95S5/3QUWS1co9GXZaQlVPGVB+FgfdQDh0jCWPqYBlzZxI2ZYsXyL2/UG/fFct/edmckpJpsr8/yKWkEFM7
# DATA Ry2SJHGgP8f3j0wRKKBisse1Utv+aQc6j0jubmE/99NbNImgip3QkBVRxow6R1Jo/Bp6W/k1v1l+pVot39kv7dO9MBZ/hhvusVG/
# DATA g1MLBRWgbEPH5V19d/R0nIwg2BYOHobD8eMk/2zZX3z25VK5jghRQkZURDv7CEx/kbuhpBePeGUTd7IHakc+JeOdZSE2qJikAB9I
# DATA ZrJgIuCOO/jwss/MxqTnNblIOfH6lx8273Bd3LMmMijpQrWMFTgBQMKNknBd+1zNSVgZXyMYdXX4LKv7d1TV+Fy3AZ4CT7HdiIvw
# DATA 3v29w3hEE6sSnyrnevl0+stfqouHUftJPLV/kt7i/u60T+O098ZkwrVbjqRb4zTSx1kk9eCXv8R88N59ilB4GMY0++PsQz89xDi5
# DATA pDJv2YqSsdWIpH+UhnLnc57t23kiZSRxzpsXi8fXRfRIFHggfSinuNuRF9E0TbdN6nfMVHZJV8fn4+IBTetynR6KzDwmQ96uFUsK
# DATA VJXCkiCxxk+PmKCs5zhrX5NWL8GIT80cqnVaNk7LZpmWTf6gtRO1caI2m4rarBQgvyyxmzew7sKjK9QmRpEt26KFb65PQO0qVMbF
# DATA FKDLj/HB20FxpLeH8Wg2jU7TsdbPms7JXDCSy0o1fF4SWvaGKE3oyjoJa33Ml6LNx3WhGH+ELovzO2HhDCodXkDry0oTFycFIPfn
# DATA M8asJ1k5YX5ks5SXrCVveApU5jvzGaE9OFlWmFuzpPOD/py69fp3+Zu/y89nMx6sbPWuyubvquTexQ9Wt3pXdfN3VXPv4gdrW72r
# DATA tvm7agtS63eDrd4VbP6uIPcufrC+1bvqm7+rnnsXP9jY6l2Nzd/VWNB/v9s079L6KqYNr1RXt6evz4GYuh4qBOmilYis0Yb6vieC
# DATA VsLRGZrKSQcmIyRmD8Am8yR9CKmlSa7LkxD8glcteAEPRw1QtKIRC6l62EHAQQtQeGhIYFbEaKBa7j/10L8yzMCS/TLe9kxVioYp
# DATA zBu0IhgGQYQpVuP2emAbSJk/+2JCDtrqpk7rp05upvR8zpS2BbFeuywob+7K9nldBsLTkt+8YG6nLV66FNa5EifLGoJ88tC0VOGi
# DATA QGZ8DVb2BoijPiNigRvKm3vZzkFtXInXUs+X5cQO5Q5NpqGiCZUkY2jdUwqt4YRFruAYJWMIT5NZRfYV80957UXEWscyjeetXdBh
# DATA xDyddzUV8IAqqEy5kSf0VEjxgN5xgJ2IQgXaB5uM5Sfp5czIgS6fFkPfPhdh9rFm5Jx27FVKpl+PpZSrls5YcsbSMmMp11U5N/ML
# DATA 72ZeaWRdv6a6rvlUnUOWlT6CB2BE9/FmpExjfTxB04QM8Fwj25/R/JhdzZNIaWAvyHtTczEK4JYyeKKm+FyH5hzLOathUUTd3Efj
# DATA qm7GPCJR6Rp9ZQybSa/nhQdJ3OXVz1ESp+wSn2hNbekOMvB4ljCt6FbyHtEQ7fUoNBFRT3mdVI4SY/AdSFxS3r+IQI6MFjj1LLN2
# DATA So1+NhXDjWXkwPzuaiIcYlzy3lM6294w7kyScZ8dMAofF4UddsvjecoB6Faj+1ruic/cPSHbGiOlBq8z5VE0FTMizaSfBwk2skxB
# DATA 85UNeOOQoYZWt6cBeiXvHjKTgo7HYwXeRhDskrvjYWEbVxm9Hcpddpl7OCOBvniE3NHod0k3p8o7pLfxyvia5L0fwq4RbvF+YlTn
# DATA cZXNLSoJmMVSwBo7T6UulXyaDJPJJDlU+t5S/XmVXBcNV31PMnGEfZ3JrAMNGMagi+8qO8SbpU0Y7gaaTkWFgU9Rltel502W52fP
# DATA GBZ4FgA5A7LoeAoSwVoUC1QpwicYpKY8hPXJZLANS2qTmDSwqZeKaUi393BCHU3BjINSHYBDFEwAXvQkYvg8ah5l41AKicnTZFnu
# DATA oyoPQKKnyMxGGJixppSM0/lEij11GinodannvHKF+EiOSi7M5j3CiDYPNrmNtFavW9SOYwxzK73K65zI+YUSUwprMi/zK/Mrz/la
# DATA X15Lv0izMo3vYl/DyyXSaDIWljALuBFd7Nt4weQhl6yprFN0OlYnjJZysW/lpRPs+17dMPMvvD0bnNMX//zOfjLEJb2tmyST1OZb
# DATA /vPx9yd/CyDlyT8yd/JXTLj84uS3x/8dRMnjb46/XgRc/jMTLIGn/MI7/hb/MMzy2+NvTv7WY/TlFyd/T3++FMKlCphexFjL7yjw
# DATA r4//rOmVDMak274F5fLrk3+g3/7oEJY3f972SGZakwRGEpvCWDRKZvv9KTNyRGZaDa+DeAp1DTlFbCZis5G2XciUwqgXMrxVBny2
# DATA YFKZuQGDArMw5DOoa/mVj3jHBfWF8cD7hCxGNqIcyTKbw+le4KoxlksL5vKAllwvU2v+qKupII/yN6OymlsfqJqL4e0iaZZkrLKQ
# DATA glrDlL0m1CTGjmS5QWldOMjyntpaNaDmcVQ8DAdPMlITmdXg7QD/o5IFW7cT4rgRjbITyLMpvE7YxQhhoFGjKCIjHwvwVC+PeG6g
# DATA KEg4Pz9eIFmeUvNWmyXLmtN1ES1PSYTjWbox/jxjvIZZnnVofyFcs1c2rF/OqL7RoL7NmH4FQ7rUyyU5YAb0a2w/l0G4XJJUj+ah
# DATA 9InZc6FaJpXkIpYFXucMke1xB+MsUszJXRZl3visHp4kAgqUvqmNdXOOb8hxG+VQe5vALXOObkRJJcNof7K7G1v9vEOaY2MNWJQP
# DATA UqECej9NMxNKRn6y3LDLu0cxi2EICJowHvHakqFdwtqJ5QXKM4xC44WsexYaUvlWuxGNkcOYzIbDfsSxCD02TXiDXS9ytEtHu3S0
# DATA y0ukXW4yxGw0pdnIJr5q8/4s1v25jXuHvHTIS4e8dMhLh7x0yEuHvHTIS4e8dMhLh7x0yEuHvHTIS4e8dMhLh7x0yEuHvHTIS4e8
# DATA dMhLh7x0yEuHvHTIS4e8dMjLG4O8rNRqYVA/K/KyGbXavWcIeblk5Xlb+GWt4tXqdY/yzfOr5YFfDjy/UX631mh6jeag0qx41eYc
# DATA 15LubS/iMId+q+pVKKMDv9ikv1teq16sBUXfL1Yo/OAX79V8CrsZDOrVol9ueM2G51caxYBuqRWr9PpWsRIUq425MgmiRru7yAes
# DATA UrQbn/pBuRiUvUrT98rTWrXplQ8azbdr1XwY9U6z26gshtGseUGt/GmxUm4UmxSpSq3oU15QjALEtNhsnELWNJFb4Oj5TXldJ55g
# DATA ttTh4q9zJLwOF60vNXcioMJcfLtBs1arnYGWx/VX0/KkKVi0vHY9iKr+BrS8ejfK0fKiRjdotTNaXtCrw7Y2tLxqu9asZLS8ZqPm
# DATA +9Gl0/K42hfXGwbs3Z/zTVNR4ezl51YA2jbIsdMk0Ys4N5Wvi/4//KEWfue0NYTlxs4q+JsVy9MpfDZkTx7cDrJXW4TsZcFsAdnT
# DATA DsiVeWTntMpQhbFT9c/2GFXYTmNjwAxiK7YR6LFbLXCVV7Pvsnwt2Fm1xpw4JScM0c7B5xx8zsHnHHzOweccfM7B5xx8zsHnHHzO
# DATA weccfO4Fgs9x2nAaoahtHkrja+sGNEYQSQ6x3NDS/tQz9DH0BoO9uzuDBb6TSvGu7sheo2CefiTTmp97+LD78iBfybjm75Y+SeIR
# DATA BfAh/Qc+1B1jXn54Sx87z+JSmj5Fvn5468cLJ9JVAC/jsyZF3Tc7FHSoGvyk2UpOIdwdrF5zsNodqH5BDlRvqxd+vQet2S+ZudIW
# DATA cUSDnBbmfpJ0cbbYYz+hOWbLJAkEskZn+7rPZz8LZxT57wvWal92kPyiVduXn8tfqt++wTH5zE9r9MMjEahDaWvZSVU5jMbM44ii
# DATA kCbDCEIwfLRWqhqfgFfuNyayiG5g/nx5dnK8ABlksjWzxs5zRuiZwgOc9HpwTOsDzaJ7iMClqvEr5g+fbyMivlBN5EBumFkn1yNW
# DATA cx2nWc3zzqByBtUSNbqsQjnBGidYc1Y7aqW9djlCNtyn62ZAlpRoV7AGRj+ZJvuTcNy3RMWvTTftAgCWNC7/WMnQWKPXlprFYgwg
# DATA kAsULFZjvx7Mh+GYM8ca85cp316IavEHLO8tfSPVRiikoOe7BOHiN2Gr84tGXvSU8tFLRxcuH8yixe+M0tkgnIp6+ZFK3iESOqZO
# DATA vOdRfzcYXIZs8Yw1laaaOzNjDfC51nCx7w1EeRoS311PROj1OEfD38W+i+mPD6JJylJMWKlivr3IwjDbqBjGZMDPxtQgowtWo25k
# DATA neicBU3FGYIHKwwQMbgvWCJ6jjWZTcskyLxjkh7SWkHe8MiYH9LbGBxlBoC0FdXNclCmKI/JgV1/VBM6ytSnZECTE0fpCmmpDgCL
# DATA WlfK0qWCKhCLS3mPIPAdjTwGr4w6VFBafqqnqAeU9wWjkJWo3llLmmLh6UhrJfGMaDJrtyGSz+XCTGJUk2TA+GIZB0TjaDKDkJen
# DATA M83oeCn3ZiQvMIvdodJN3Qz1+PxMPyyDwk1A3ARkYQKStzDdFMRNQfJTkJUTi+vW0lS8DmZa9MMxw4ZDzDBscew0Urp7WgpyTiyS
# DATA UTtaHVKhjyKZzFg6j1NbABJj5eAQ/KSZ4ELmJR6lxc6oKVPfRaVwEC1RetxUbZNTO777Ji9tZvFuH2WzI+Yut2fxoGu0+FRk2NG4
# DATA 6DZWh0ctAL1Gb8tqPwOr8ElZWMoC0j9m8GxzhVUE+syK4Z5NFmdl9woN3VZS8hBw9V6zhQBWqfr8qmyMUC+37jA9q/3Uqwn3sJnh
# DATA hzV4jLHUbNR9bFsmypE7fztNUNVhhrf40+o7O4N42OaI4sPq+6hjTrApi+58Qz5m996WtN2dw5RrW1NW421TEyPKGkMzV7rYDCzN
# DATA Xp2RzizncNI101Pe/CATVZWP+XyYA3PxTmrTHcjOApnYzvj2mvdkaJIxH2+TqVCOrN59GDOrqRsxTIhaa1W8BMMknQ6OFPwSP8FK
# DATA NFLsvFYjvK54NJUhMBI5TOySTPuJ0hMNBXquxWMZKD4yUrPUcnlarN3bSgrTg2WmrEN1UOtqM7C+RQZ+QHPiAfvu40mHpotZFmKO
# DATA Sh0DUFx2R6dmOfCUULfwidqiQz3ZfV4lYNuY91bCbB8mbTxCvV8kdZqK4kkqi2aKAsZlcRHZZbWSLfOrtTa/TJOTDPsJJD+pXexH
# DATA JqvgTeB78nlkEFySkSXvAxozCx6r5MVkhB0p/5OCiFF3LpQ42a0i7jDNmadhgzFuUfcissp0PFtmVGNtRqleTLLpbfhxxJyPR1at
# DATA 4ldThTikWKbsiAknA7V6qn0zcCJgG1wIrVpZ6eJpNn6G92//KPMXRlgCxJ58IecCOMZ9HrdDSOoyuoJvutY2GWzRJt8FiA59GrW7
# DATA IiW6KJArU9vsy9TchFqnMtJaeYvC9AiLe5oIR4+QzS/Sw5yfYoukwHhZM/LrrGB+ZfMa9m5CRUxj5CA6YjdBVscG9Etm4Sjvrjj8
# DATA aHZLTZA9cZmxhgyhHp4dVnoRVS2KirUFdWCcyElUHSVrRVxQoBFO4s7SfMsPxLK3zh6IzRXJhrvvJ3oXnFaeZhNM7U6DU0SVpKJE
# DATA 6/wuncYQe14cEBlLbBxNgea1UWL/l4DEvOM/HH/lMdYL9K8/n/yX46+O/3z8zSJG7P85/vr42+LxnwAAO/k1AGT/BlzYya/o+r8e
# DATA f0d//47+/v7498ffeydfSugI+htAx746/tPJb46/PfmS/v0t3gQWGb2ZwviKQvhKg8n+fPyVo4k9AxTokaz8YB9PR6nUZxTocZSM
# DATA md/IgHUe2qntiYHYTaB8zt5GDDSWS1qJ4fJd6KMzYXV+A/UgsUjIs/N4LVXsLZhLzG4fHTmcmO1DUR3BVdPE8gVyuRixeGSt4b6h
# DATA a6n+ZZElNpriEKDpY/FVRrpocpE8sXAqiIJ+mNJwCguWLN2k13M4sU1L7cKZYvfDQQerjpEsgB1lgOpwyDvteQlkwOskXg9TCY+5
# DATA cCz3Z1Y5QNIdDiOe/GIs4XXE+BcR0ze8bhxNl2DETq10q62TXFu6PobYqSlwHDE3ul/E6K55YlsP6i/EoshVDegXPJ5vvBiy1Wh+
# DATA RYO51Eg7D7LtVtffdC4DJWanVRzDagdHP6HnsPiQTyhSYGKpCwuLRGuS/g4Y7INxKlQlTto0TJ+ovSqIQDzCyTEc41NZshlKDAAj
# DATA GaoPwOtSsKZuRnaSaiPDekfbBIBPJdhoB5sAa1sxGQhL7IIZdBfi6TJ7QFkDDD6CHYDVq/QJBWbiEcM5zrWJ6tcAu7Sxh2w2ncRS
# DATA ZsmoE01GqeOIOY6Y44hdMkdso5FmwxMYGxrHV2bkn833eAEmvqOJOZqYo4k5mpijiTmamKOJOZqYo4k5mpijiTmamKOJOZqYo4k5
# DATA mpijiTmamKOJOZqYo4k5mpijiTmamKOJOZqYo4k5mtjNoYl1gsoi6WpTmlivV4uazxBNzF523hYj5gdVr9pqfFqslos+5U+jWvSD
# DATA +qBYA1bL/9T3q8XA82sVzy9XvEal2PBwF+7wm8CA5bOu22u1Gr0FwhgAX7Vyy6vQO2oNr9YqtuhCxWvWEWTgBcB4eT7CbuF11VY+
# DATA 2KDe7DZ7S8Bc1bIF5qq0AgPm8sv5+tCuNWrRkgCCmhVA1SJ7NRerRG0ZGazS2PZ5K1+q1YZXpXyoBF6zSH/5/rBS8ymPPGRumbN4
# DATA dULsUqQ7a0HQDxrNOdKZeWCBdFY/A6eMW4bhlHEjszhlVI8ajXADTlnYq+Y4Zb1Kt9GpW5yyVr3XyDhl3Wan1q5lnLJKs16tNy6d
# DATA UzaOpqdSyjC+6Ps2wHxZjrIqu8lKTV4ew5C2u0gCMyFrzFluplsLfugF9KcSsNMxh+aSHJUQVIQ3c6qpVBnHWsVMd+feXqmxL5Dd
# DATA eHO2jXie1iC8dLoKufitGcJzt2kXmEN2OWSXQ3Y5ZJdDdjlkl0N2OWSXQ3Y5ZJdDdjlk1wuG7FIWh8Xh6oZH6d574bRf6g0SmtjA
# DATA 7PvwFg5jUep/BJPmtrrG56NwUb7SNAuGKrUatj4/vHVvTBO8p3BRRoMjyo2XEfTLlCu9mciF8fGwnqVzpc5a8SoSSFlAaunDXKE6
# DATA nAUNMgQpx25CPqSNAyrmDJbo/TnKljt2vO2xY3fc+Hk9bnwWvNYNOIbM7jvt71pP2RIBKxPvpUeVl/C1bsrh5WfqDN9lALfyx60v
# DATA mLQ1VxnOitiyHKnZIXKV0xkWBPKMIiCvVFc4u/rVu2/yBJ915bQOHVcfCIWOlN6cHIQ11ecwpCfaySFOO0f7swHk+7Ts3BByokkP
# DATA avjd2YQraDgZaul7dSae360jcI9s65iMX942q6OgKWGUPT0skrZZi3MKP5HHm1PEMsFS64DTBj07bgs4UdmO8OIu2WSzSdsIT74g
# DATA Rz2tMJxd5eyqNWJtduVyui5O12Vbg2oNbuty9F7+ZpQcovsXxYF2uC8aa5DcUAObf/VyYhdA1+IVCLUDRF/LacPzRJ+u/nQEvYVI
# DATA ybAYt5i382R/d44ENOJ1oAy0o4Iw3ZT+nsMhUaKpS4aezDBmedtyCX029SyyJUeMI+zlzH5cIWcvfggAfWzBljG2uNJgv3NqfPXz
# DATA Wb+qL2QQrmZ5WZztGGO7jh3lNRFmTwlTmuCuznRskFGnxFU9aqKqv+dwYWvj6a+J5RxBSa0vobUqp4uokXNVtyhJqFR3X5W9piqe
# DATA ao3R1vLNLknvEh9ICmj8VczW2xLE+ShQFrPJat+28JHSp1eIlxDN3ugDvgHXk92AuUGzVkr0NBYVFx7u0ONoF9SnM+qFoFWezvb3
# DATA I/ZAAxjBKxOqg0gmwFgAqsSq0hiFOdARABUDTeMSBhr7xlW7g4AKmfIz9sdT0UAPBgrB4b5hxEKBCsZpKiN5N+6xdMpU9IdY2dlT
# DATA W3kjEx+Ro4c0EUdjiTpRJknEssrwNCIyXjimOocBblO203Ni7OZGMGfuOnN3pbm7YNo4i9dZvKtN2BuicHif1fegWdzDIBOPWMZs
# DATA Od9J82UzKcBJNIwZ0VFYpbr3pjAFF4YbFjbbn8Vd4AyzgZFCo/banQFAyMPbvAmchyYsCBya+2hcN0xT7Xviof6nzAnAeDZJaOgI
# DATA p3rMZTt8SA18BhNK2QHh/iTS+MrFIVPpH1JIXRqqTXLgqloYOFkaEOIy7DmKWBPOC6eo0BThOza1XZMho6e8PQrviAE1oFxfMSMQ
# DATA ibfkgPc3KQan5ueONcMLGzkFFPI0mnRi7HfMQVAlw7lgWLTPEipUXrKS9xY4W9yNsjeNoV192Fx8FwNMQKyEu+7daMr9LCcDpk04
# DATA nfO34eCaiazHhxvAPlmXxntajtL09zqRH2DWptk7qu+HymRBNPc0mAiPYP2RCnqQFpiOkRpqpza6xEx6H4GhpzyCCaY2WvLIMuEh
# DATA qQ1LO+rGnVBKUOEzkZULNd3CnEVPacwbHK1L5ft8pNiYX4wv0em8xzs91SGR2aQATzIrjA918fP0UZFyYsBPlPk6ghKfEv+0GGmc
# DATA pLxSZcl7FEVPmBICtyzzPJCXfKuqFlqxMseXYf+pcEOgtggHsXYUhylPasP9UZLG6QKZgw2x03S+HyfUMXF+Zl0Qt5qtSdHs09Zj
# DATA 0IVwoi03t2oMcG+zE/sSyNDvofrqfTDUXENUXdF/19OUS6BE3885y9FmqbyFLnsJpOh34ynPyibUbUEIUqCQilnDPacITF4CLPrB
# DATA QN6JDpJTmzUunmZ1LwEUfY86IN3i0Ut1jb4uFym8RZPuBbOTn/f5m8XFoaemqY3F+a+A4Bx/d/zVya+Pvzv5x+OvvZMvgKihr1/T
# DATA 5W9OfrtIxvlnRt38C0Nt8ncf/5EpOR799Kvj3x1/ffIPKpT/GVwcuvb9yd/iCXrVb+mXP9ML/+id/F2OtGPBdBwa5xkgCzOYzWjX
# DATA CiMLnl8gPQqyDVW4wD3utg4B5T5UFtV+xIrBT+BwFpzwVLMSGTLKgygYgvuD9QScd6Owx29x+JvcHJPb+1XTb6zCuDz0jSQt6xa5
# DATA 7vR4HjZ/K0YOcyNP9Sb9o2l/eJG4G95kS9OePmp8l2cEQO7xVkzc7rA3p5bYhfNuMMlN2phjcj3THmvsFFHTYe5fBuFkqJamssln
# DATA nIoremEPteins20rcwkqLerFMK0j0wUO7gX8zfr6t9r4yNrRdWFv1sfcEW/coL3FoK3BNtuN1S+GL/hqxumLHKY3GqU3H6Qvf4yW
# DATA 6mcSbQbkq2sLl0GqMekRQnI6nxC9/yLbxMD2RD8ZahiMVSYy06UBDYNd2OWEMgXdEClSxVjuJLOJsCmy8VUnXI6y00uQVxz8Ztwa
# DATA NcXPjcGhca7r0duM2ynd2J0NIr0lkpew4FX00nHUiaO0YOKfsYuVo3UQi+s1os427EXTo5wrUKWDcbqMiWYUcEcSlU+QA9Q4QI0D
# DATA 1Fw8oOb0gWOjOccm9uvV2N9nMb/Pa307GI2D0TgYjYPROBiNg9E4GI2D0TgYjYPROBiNg9E4GI2D0TgYjYPROBiNg9E4GI2D0TgY
# DATA jYPROBiNg9E4GI2D0TgYjYPR3BwYTbUWVbtnhdH4veCZgtGY5eZtSTTVStOr1sp9xs9Uap5fq75dDSr57Oj0muVgkX9SowRUa42f
# DATA +ZXqPP+kFnRqzWX8Ey6lfDDVVsur1Cr/0W9VvEqlTH8aXsv/1A+aXtPzGxXPD3x6V9WrtKqfVvx60a9SGYKYUyv6dbqlSN/ophrd
# DATA 5NMDtf9YadGjFa9KIVSbn/rwIte8Gt1TrefSVYuarXp5ERAjESqSCV/0/ebQr1G+4EX1MvA8c2nttLqtsLMsrQo9Q6UYk/mh2DW1
# DATA cpCxa2qtslWBa/LlaElt7naieqd3BnYMV2TDjuE2YbFjapVGGFRPZce0e91ePceOofg0O22LHVOttzggYcdQJ9EKI4sdEwTtau3S
# DATA 2TEDagWnwmPgNPo8u9VQXiyOi0rdomOPnXsV+rf5Q9vcbrD5kAV5OpLG5s3wZjvZW7wsFsZ1VVqyfkoWloelSq8uf3KhecqiMUAZ
# DATA HkVN758j10gRz6WYwoRl5AXyx7hGJdlNGFe2P8e31nhUEA3KMJ/+qH+1hcnWKw+IK2k1G5RlPuvyc+ylGbEyIAe1cVAbB7VxUBsH
# DATA tXFQGwe1cVAbB7VxUBsHtXFQmxcMaqMNQi3tc2v3tXWjGcNvdK/Ppy7UYwX0gUu7Vk+lzKpUe3dj3XvtsUm8ewft/MNb9zM1LxxW
# DATA seRcRpTDStMF09c8s8acfHDnht25Yevkizs97E4Pn3Z6eKXW5KWcKn4dNRdKc1ng5mTxtepPXIBeOrTm8ObDKHrCJxylzZ5Ray4b
# DATA Wy5ObS6KBkqVuy2rJJQhWn1QObovQXZOnzdW4LYxlWp3Au05j+ZI0eDoEjTn3hnhUPNUethUKWXDXu5lAtWXID73mF1fKo1kgqje
# DATA nOoEjR1FqF93L0F37qEcJYYPkEw5lWQDF7iUcmXtufdx1jo0AnRoeTLCwWQh8xJ7oWaT6ILV55QHxkjHZ5qMOWWA7HCrTog5NUsZ
# DATA hi5gmutBLIn6TBReJOAhoTp3WJ97o1KmrtmdHOmMzlAN4eAQ3MJhxBLyuAULVWRoDAYl7924Z5pDAbiHwWJbVCqqI0Rl4vXpx0mE
# DATA BavBkTzJ3cthmEp0NFFIqdVyHRSVdzQ2eHNFu5omFVhiP1ABUOugaEp96cM3OFEn4qGTSY/2aEhZJRmgc0Uf96ducoST77zNgMYT
# DATA lgKgkXpe4mdupHoY4TigOsUtk1a5Q8ad02Xjn/GTxw456ez3zH53FvtzZ7Fvi5S8Rh0gXsw3C9HrOZJvxix/ruAoED0febyXdw1E
# DATA 8orlg268nMZl8CEzkaOLhkPaclBnJUNamxT0tOkhjlWZ6iATPxZOUcJTlbmCxK4GKUW1uxHExtcn8jBoANhCp6GN97zBbBiPkhlN
# DATA EY1NNKJKnkDEZhwNBpB2xxjaV4rrZH+NSt5P2iK3T4YJNl1DS6lPJqnCHDDPRr/djsZbMND4Lk6MjsX7sIsoCIodVV6qNZbZxSYf
# DATA nx+JeBvCUQot9TBlCXVpIVrjeQgJ68m697Mb2su9+y1pQSmZlykvRZe895J0qu0/ERdi9o+O9R1kkLQvsJegfEP9NWwDCNtTN0JV
# DATA nWVD5mPyvIvEWD2Ds9WcrWaPDM7Z+uI6W1czJ69TwvE9XqzU9VkJsPHRawtKCWk9hiMcQLtN2k/mvCmwG4EBk+xE047DkvcgEwPE
# DATA KRxRaTNoHy5DdhqEln4g+zTZd9CLO15K0/2O8ay0eStZphkomosbakByisXxkTV+WetDTEbhZKJ5Qny4BO+B12eJkajOOC7SLtU6
# DATA Nyopf1J+MuXJ0j9mQERzhXMc2JGIw5GnlfspGQysFCwlQJrFc64m8vlV2RKgXm7dYTpK+6lXE+4wM/cdVp8xYg4Gemk0hj80Udbc
# DATA /O1kN3CrSg5X37PPZg8js/jT6jvbbKexRvZErBR9521JVZYPMh5rb6GsQNt+PgwNa1yFa21Gy/MZTrrGCc8L/uKOVzlo5cAcSIp3
# DATA BpvWL0vpXIUmM86JeyYB8zGWvByzwXYfIo7xBEKmqPeZ2Qp7rag0OQsiMVrEzExrkNIwNky6Efvxp7BnYfhpC05QSrYzEQ5II9UZ
# DATA sdCQNrKn3i9owC3Z/tUNfame2SbHlkY+KSZrtIQZAK9Y7uZGRM9YTtd5W3ar4skq35Yl9Gh1CelqLIX0aMw+2HwJUTPmjkQ87sC+
# DATA QCuzT/aPuEFDT+q6svotdqBZA8HzsgoiUqsJ1Ecx5UDpYgejslLOXzZ2Cm5+wTzYtGAehJMBi8qGg6EumEdJj2GsIxrVWDP1EJM8
# DATA GkH383OzknfvIIkxM6a8N279gu365lIZU/+CyVlXzRIxPTx3edgRv7LyyPreLcvjr1eXh+7FpTz+mgyWhY5s1unMBqwmi0VAdZJQ
# DATA NQ49WVUsPeqleCUB57FpyCh5b1PrOipQEZIZksQDUTkeci+WDIci/0zGxVBYYvRTjBw068XnL6gsRTe/mB5uWkwPZ+32fH/2OotY
# DATA q94sGn2SHGU9mBbjKnkfxDTd7c6oo9+XpSgjn6xXhTILD0xtyqtOOBM63rnLwo72ze/E3ty0E3s9nnR5x8AIDiBqHCOr8fRF8bo/
# DATA G8bdIhYKWWJclQePOikb9pAWmsIy/yDUXOpsnd/m7aGETW9HIZHxpLZNQAsZ7qFzl9Nigs5UWnn7T7Yx2vafuSJ5f/f9RG841Brc
# DATA YvKLxc1L/wy1DGnGguzQpawWTi+HifZMe7wyFlraT6IcCu3/OP6Xky+Pf3fyG7DKgDGjz786/vr4X4+/o79/x3i0P3oMO/vm+E8n
# DATA v1kEo/1Xxqh9dfwnevb3Hv3FAR5/U6AQj/9A3xh9Rv/7/vhr8xKbpEY3/fn4a3xSHLV/BRUN75f3fn/8byf/6KhozwCU22xz4C2v
# DATA yfRQY1cNmRvixUJeLfDMiLdZRTDxNAsA0FC4E1hGhjoAgTOgAx2DbqCIrlSPJ1PeM4bnerKEZZwC8HSsJadBWR5NQex8h0+zfX3c
# DATA RVw1PW2+QC4PoUajRThI9jPEF+8w5JfPc7hv9+Ksm34znlr4jotjqMGUVuc2UEMTGcE5Gxw+7fTSunB+2nuCAffaZFxgRxfN+/s0
# DATA 7pjpZUEbWWmCw1DISBiySCa6O7WnFfMbRRp/CpWUKOucWOerQDaVLEdOIvYsMmFWHxMYUhEJXgOD1XSBrba+Xq42YuZa2XUB1tZH
# DATA 3wHW3Ph/weO/hrCdYdh/IZb3rmbIv/ARf6MBf4vx/vKHe6mI+aSbUf5mNZ/L4LblE86DJGeIgY6ZVLePEFJBzjBOZvIqietUgE7p
# DATA MMTCl1l686RfakcpXFrRBEuTnGgaqLNjCyp63bhn2G6U7CNPkUw2ZLZNlLnG22pwZIUMCvZLRJ0nGJsUmozrmHCv+NQw7wQS2lyc
# DATA 8h6qdCo0Ll6ajdKpmArIl8xyuKMoZqBnTWcUwjAczXr4PLGNBOV5hZ+AbZrJUTEZOWSbQ7Y5ZNslIts2GF02muhsYhJfoV1/FrP+
# DATA vFa9A7c5cJsDtzlwmwO3OXCbA7c5cJsDtzlwmwO3OXCbA7c5cJsDtzlwmwO3OXCbA7c5cJsDtzlwmwO3OXCbA7c5cJsDtzlw240B
# DATA t/lBtVMtnxXcFvTqUe8ZArfl15y3pbeRrepVa81P60GxWvea1aJfrQzon0rFawaeX6Zfqp5foU/1YqU6qLe8oO61yl6l8Wm1Rle9
# DATA auDVKm/7fuvTYrNYbXgVvxjMZWnU6lW67Tnomd+o1au1ZdCz1mLJVcperRz0g0bloFp/m77mX2DCylPYKpSCSj3wGn7Rbw6LtYZX
# DATA a3qNctFv0JeaV6t79SZ92ThifnUhZoEPSFzj02KVCrWIvKi/RwEgtoMqXcjR4ngnZ/5lUa9RX4G5UxW4E0/4hN1TqfSVDP3mNxgk
# DATA x6oG9XwLMMFSADBsPHm6jKz15OFmM1/tez3+rvtflkNl8ddqk+oNhbElNo6bkcbGSYu0sHFR0KwFQR4bRzfVKvUcNm4OJCfYuFa3
# DATA lWHjap16EDQybFy302n3Mmxcq1ttlaNLx8ah/Z2Ojatqo0BMAv3MCn4ckjnnXwx+6NXoT5X+1IMf2kHM8eLeGdJUYlrAVmDE13uf
# DATA FTvoqx1ze5oUlMt35p154u4pNA8OC7xKtmJFTEUD8KrxZ5suFZRqVl541Uk+GE/vp8gZJGa+hF3V2sWnvZx5pp3KpAr98QNt8rOv
# DATA KJ6ShdXJgey0D5v65coCfq68mi9ncr9g58AaU+SUBLKV4DhyjiPnOHKOI+c4co4j5zhyjiPnOHKOI+c4co4j94Jx5JTFke8A4hGF
# DATA vwd778Nb0uYo4S/LdyjCcDawifnhrcfhBCq0/IgnN6N5vcwXqFq8ic10O/7uy5QbnWHpQ/pvdM86Jf7GT/PH8Pjh98Jpv8Qz9B0O
# DATA 50d+KUAI2fG+JYfGM+VbSHGZbl+j5rJjK+4QtTtEvckhavtokztL7c5Sr9FLvt4z1nI0uKDP+i45af3QnAuUOlLIK6uZQ71yYFUJ
# DATA svBZYtjRh0qHWU7yRqyynx2eHIdHmEzL4UlorYysk5MbayC/KarHbWFEdUGgwqtD06GjI3C6x5voHnfCdBYq2TR8Wn0nulTKWtz6
# DATA gXxcfS91sN0k4Yz+iXx8FhSQs7zYUgTx/moRRJ2rIoJIRtnkqAsdonB0EKaZAiJOTlLzgoJ4J2G3yWw8xrlnbDTAYTRvIrKQKfAc
# DATA cpidvWDU1KKSR606xtHhOR0dHg+7k6OCF4XpETeU8+sezqXhyiQqrfp3cYqhpiYrnWrYDpMZzMisbDqztE81N2KRXJxBlyPUochV
# DATA s5mTGRGwKmGXCIYBBdUH9w5dRKZMrfQc+Hj4DPUD/tK2Zp6cS506S8AzUDAfbFwwD6mqF+FWOYIGuKUcygebC1Qi44hbDzcb3UAY
# DATA JIOCo/4IDUfrhuIcIRSroBgejdk2RIZbahoiOIC1LRnf4kE/mbH06Pn1XXNJubJSOnPn9u6mndt7MXbOQMNjNrGUkWmCQnM+7Aqc
# DATA JmPddHrxZAhx0tnYUwWTTFiCjX8V9ZJDStQkaUt3N4nwlXXDZqM+GVVQN7BlPM5TJLmYX1mJWIPklkXyeHWRmOFWyuTxJIwHopcS
# DATA klljCoW+T2GcwH5LJIe7NO2BkYeqaWiYk1A1B6VZDZiwVprJlCQysTcRYRkcidrbuQsmH/2b31YebdpWPpA5KU1Q4zFVYVMwqN2w
# DATA nGnqLluEYFjzMM7TUah6jFMe7zHNB48WG3MVMisVzXAlEj5lUWuULjyn5y6KuRi/uFrHz4OciH7cebecd2sT75ZdxZx3y3m3NvZi
# DATA rXSCXY53i4W3DAAv9PaTRETxtG/rxurXrvN94UiDZ3vAFpxaQjfFhhG1D1lfy3mb1PIMo5lG2H/PE1W1ULrTGe4qt5dumDIpRSlK
# DATA qOZ505VlV4zrp8K7ayfoudGLDWM2kCq8rXoY8pZXvZE3GvPW65K/2kHGK0io5Ykq17FRLcv7ydSNJmb6wQXXlK8IvbB7uq94vtcZ
# DATA rvZj+aWAHQgUWBxN6O5SkLt/wZelLCzjKJRNNxTEG1q+cK6XtcwklB9FgQ8X6VTJ7ivbdMkuSROPxTwb03g4lQ3ptyWIcxpAYqRg
# DATA MLLam61m+Xgi7lchxqIfWFCJHrBe40h7aQsyY2Abjr0i4X4Yy64rbIkXjBTNHkqegdxl9bTkcaEVePCzgCwsXpkFCb3KVFvHeB2s
# DATA qXE8EowVwiSL2EgQYkGRFdRwaAySju0jaZ4izBdCgdJeRUxn++DX8k6BbA1TTVtHWoKS9Soz2ckZW6hHntkuoPfEjdmG0XhZZPVz
# DATA b3hmQ40zPZ3puYnp6WzN59fWXGkd3kC1aj7RYU4XLJphA8sMfQtmJ8cKFPJJJMuEqbZCs4dYdok735unbn3zJV/5bzmnc/dV6kHn
# DATA G5Y+FohwzRGuppzws84syoVwwN/mRbjnj+tJM+0kmCzIu45GHTG/jf7V3Z8snPbjHXxUiAvi5tZT/IXTsoGweHZsRdtjc3Dww/CI
# DATA py/QczaG2X1espPJ0cgsCsKfuE8hjY9keVHmTqARjsMDnruUvIe8nDXVFpS6R9lnqJVwGYszjg2e+bWuEOvhZKVpWsdGlWC+Mr3x
# DATA dDxAqGn8FFvXZRlSqveVwz2u3HjKMGVUoQ6iwf6MugsbVvbPJ1+e/JqxZCCIfcOf/wR0GWPDfg+iGH45+XKRUva/mh9/dfzt8TdA
# DATA kf0bX/j9yZfHf8Klgnf8h+OvGEX2a3zHDfy6k7+nPwCR/Y5eB5DZN/TzV4wy+5YC+A6/nXxBwXwLWNnJFx6F8RVd+HtcBBrNscue
# DATA CesQaeOpF/whLFeua+8rIJKGkydY5QtHUQFuD5qVTnjuOA5l+oNBhmaoOCrNa0jQy/BmIw6Mtcln8YDZqNSiQ97NSRPLcCqQ1Ahb
# DATA 9akzW0stE5h0JAOlg5bZtqLVYVw1umyuVC6PXNaN5Rxmau78sbrCFXWBXoZxz9xJlU5q4uSC4WU8z49T3oCA5sA7w3RUHcFss1K7
# DATA cIqZ7mx6MT8XDsSplHb6UXcm20QGwo6H5AeDnLkX81jt1fOD4jAewdYOB1S5sY/kjvb0MjpDrLBJRAELSCEeoQsWM1BZRtImBwbf
# DATA vGnVXG3i5JvadeHL1kbe0cucBXBhFoDmlm0/8L8QDqKrHPQveszfaMjfcsS/9AFf6mMu8Ta97EY0n8vgluVS7EUyR0/FI8UUbi/p
# DATA 5fftcTZM+xTLfV43QaOLsU/TWEaMOBqGY064vBZ9lJwboNoJ6hKWWjQySfZr8ogr9d4z4mzphtgyzjlVKTzKjhleJwM+gCDiLjvU
# DATA hgEVQYpYel0c+MHLn4ySQzkd0VWbS4GNGkdc1P1kNgH7ixlUcTseIKtg3TFohcYjxk3BWBANBMZzmTMECuQ0SpbDpxzHzHHMHMfs
# DATA EjlmG440G015NrCPr87EP4uFf04D34HMHMjMgcwcyMyBzBzIzIHMHMjMgcwcyMyBzBzIzIHMHMjMgcwcyMyBzBzIzIHMHMjMgcwc
# DATA yMyBzBzIzIHMHMjMgcwcyOzGgMwqzVrQqJwVZNbrhb3yMwQyy604b8sxq1OelGv9er15UG3V3q7PI8gqUb3TW8zJsk9ZWesHzQZ/
# DATA rgIypj7XKGP5c7Pp+ZTD1Vp56DfLRfpXffb15zmoF+V8t1dZBvWqNBeiUAkoCuXKp36j7Pk+EGxexS9PfbiNm6fhwxpB2OgsfVNQ
# DATA X8Ch+Y0AXDKvWim2ap5frwGC5geUcX6VyW+11imv61Tr7eW0MguiVsR0IIRAv9Ror7UEZEZxyUBmFCkDMhMcW9YCatVeo7Jx/taX
# DATA vKpSbmSvqvr+Jb6qKkQ2eVWl3rjEVwUVO1XN8iW+qs4oOp2q6gVn4FZQOe7SNFROekcLKler1KvNbh4qN4+QWwqVi/yo0Q0yqFzQ
# DATA rUfNqoHKdeqdqGNB5ar03mb90qFysruwKMsMepir8gzC06tTxnZpivlnPzMPhXsros48DguL9LfaMvob/J+Ng8NCXfyfKuRhuBnk
# DATA rdRY59bU07Ms0PkFEtu81+Wz4NlUJZMLh8UtVri+/qrdpA6sm3d6bWeHeeyuxVLVajCclVVr7LmFOOenRZdoHTrGnGPMOcacY8w5
# DATA xpxjzDnGnGPMOcacY8w5xpxjzL1gjDnUhXhKM/xJCC12qmB3DHZu7+5nZk4yTve4nkgvxeeXcfUjq+VLw9+7a5p93Nv5C35UNdzd
# DATA zxSXTisXQQxVznwx4mjMXbUYl3c+l1d3Z7L2vGcH9CPB3eFShsBjLp0s6dj3Fv3dH/nBy36A6OjQ7koA7RnNF1GoJmYsN8sKtKMo
# DATA 6qbg3elnAMkTGYLUaC/1okPpQMZyKk/EvugSn2DMJQcZjVOMe9qsn+DFklWy+LTDE7rdkiw+7OyEhYNCTIUQvqwM7YPdH+3E1DTK
# DATA r9XLr/i7hTI2fXGrx/rT3nDv7s7w7p5fq5Vf+/DW+1Ql+Yglh4oMUoYP51NvkNCcdXi7Xt79YaW2SzOwLutZ7VQKH94q425+TD8z
# DATA /CHduHjTnazmSJajBuykHGtVdeA82uP47SD1jBr89y/+CRmb3sGVl/eWFeZO/Gq+EF/zg1fKOjc51Duf75Y+SeIRPcvgQom0+vjy
# DATA klf24lGc9pUoqh/owsRpWXG4CADxpyOoTAgOAM8z9HBnrsIUda3YtasFNR6uRyZbdimSd7jAqSSKelZBz7+2zmTklofGk4XzGcZB
# DATA MobUoWOtnKHFLXTImq2oK52Zd1Hg+jx0afoU/YwVRwn7kQ5TP0QDLsIymEZ9EM0pRTiliPVKEdYxRacX4fQittaLWKlTeik6Eg9m
# DATA 06wB8K4trekpI7sRlbiJMkZXoWMvxorIuE/EiplTrselTLde3286L3PBCL2XW6+oBXMlXL9Cj14NuKxIP8XJcuYhGWHvHTXynqak
# DATA b4IxUcquZEr6tfIyKf2qLaXfqJRtLX0/WC2lbxk0iD5HnCYmNKviapWX08/dbOWbHcSCWj7H7G61rO2P1br6NY5nLTj9zjqHWV8S
# DATA 5oL2vj7ASOnmg4h3lVEszCC0HLpVflE5kzGhMGngNOXLTTs+5jMhV07vZeMZD4UyAblrXZ4rkIt57UOMm9zi7bdmVy/npXLw0aOB
# DATA dkLdRO7N+Z8yvGdWLivpCNKTKUzAs4tEeBf+PZG6UcaKtuRt5QyjMdOlCZ1l9+c6eTaDIPyRu0UJ8FIVZu0ZSM6wngbDDVjMQTMI
# DATA VmnQ5EVnbCrYIv9rOSdMMjA3f8BIqFco2LelhyAbAnYq3+DZF7fIWxhuXuLmJafMS3L2p5uauKnJ6TOOa5W4wxiPCq4jgcwZZCp3
# DATA b5qJiAAPWPPJtDUqvTBlkSsITrHmmBGhKohy2jAUx6URQtNiDfOTizn0ArbZ2Nhv4dHaBpjwNT8Q4blICLNwlaJ9U2KoQqdmSsOM
# DATA Lsqe9NMZornPv83SIxpzR8z0ogRKZ1FQECKZHumBloH03F2kT3Sg434yTfYn4ZiH6nEEQ1rJ+8YTlh6TJOaHvWnIWOX3koko66qx
# DATA bh5uKohky/KT1Io5YuHQuCND33aoMMjYJqg6NvHdY3XqEChy6MPdE36aYCX6oY0XhYcchAGWWoNvb13s4y5bdWsjP288SgoMUkAg
# DATA wqkhCEPFf2pAzx0WhFP4C61JnCnrCcs2r72niqWNLlv4BFavHUr9XZOme9hhP0pAbp1PlpgJeW7sgqqiqchkFj6Ae1+9GflKZlsf
# DATA BF+FbJAs4B8A7EXksZbcYdk2GDUFVKKRJAXMO3hvk1mq8kMFHFM+3DtI4i5LUrNKGwAKkqU0QCVMjB1Cam3MJ914d8ryKT3H+m+E
# DATA JqIc4DIp03HGgnpOuDrpySwMOnTDYdKVxo3C48umrDx9eC7p9eBT12WnNaylDAveeNYmC8V6jvXnuBGGXVhA3oTrsFRWGrsYXsyv
# DATA 9EBip0GHLO2U2uS6JD4CGlzBvaYYRKwkglAmL6SeIYa2F3V3lNYxPd+bDQZHireiYspunJQrqqR7mCMVsrKg9AmH/USpI1IHiZ2g
# DATA VMSTPtqhFBj6+HlErRimz5897WhhzpbeWA3amc7Ptem8LSvsmtWh7T3/62FhjzESaNglG1VS39fTwm6OmvQzIal6GkEi2/evWV4X
# DATA CRXLK2RfNFNsXnF8KVJMud9YzRuFyrvQyAiSGpGKWZMMbHdoNNad2N33WbtEuGI0VWF9Ypk00fvod9zzZpxZzug9IJk9gl0uNDKq
# DATA N9m9MjOBTSu70xNYeDGkyI7UTbeTwarmKfYy7FxUX55ahMscjGsxIXDFGpLzgv44LDCWIR5PUKPTyDQzUXAOzXRVttmQYT/EXWTn
# DATA 5rytZHNDtNjWQmdLm6eQklMzFiXXBu7COtuCrfe8WXkZ1uwwaivxa5tq9r8cf338L8WTvz3+nilj3xx/d/x7povRp5P/fPLF8Vc2
# DATA YezkS1xZBJz9n7h8/Dt6+GtGlH3t0Zev6OI3dPk7kMmOf+fxPX9gxtk/yH0nv1Ugs69AUqMXfEn//laBzDg+XyFOJ38HBhrzzn5/
# DATA /D39QPf/0bHNnhVbVho5Gp4WX+clK0PexDoQzeFEXZwnbwkFN0WrRxyplf8UKovMkBfvUXLAXp5wknmVLBIimsdalNnb89FwODPb
# DATA ps06iqummS0pmMsjmolPJV14ubo+f7vsIDB3P4xSGoE6MmBzIV0w2kzcS6LnD9eKLPwxtcCBzTYqvAvnmt3zLL3zbGZgagAvGkNI
# DATA ZzZgCkf7CH/jNIVyz4F6IhEUO+f+g5/S/aJpXtCcCr3fxUBM2P45ALzYo4uDBZ7ZhjVztY2z2Oyui262YVIc58xZA2e1BjTW7GxG
# DATA wAvh1LpCA+Ayxv+Nhv/tRv8rHPylfi7khIU6u5YWdBlks4VEMt2MsipdjBYYZ7Ks7FH1RE19RUBPBe/tx48fPCqog6VqZZhLhveM
# DATA Tsh+4JUdTgZGaDglMprSRJWl9jzoPNVj7qZ4M1MVPMprKIPlDQCkLO4Ac5YZAXnA2XgSdeEbyRsFtjFQ4GaKzsKDgTHqKPOArQJw
# DATA qMQ8FOQUxz+l12R0M3aqpEcpH6VU97Qd38zxzRzf7FL5ZpuNNRtNfLYykK/W4j+LwX9h9r7DnjnsmcOeOeyZw5457JnDnjnsmcOe
# DATA OeyZw5457JnDnjnsmcOeOeyZw5457JnDnjnsmcOeOeyZw5457JnDnjnsmcOeOezZzcGetWqtev2s2LNqr9FrP0PYs4X1543QZ5y5
# DATA KvOYEia0rVold1jMr1fyuV4VlpNkezOXcd1mFES9OXxTtRkEguqaxzfVJIuteMi7JR7CvsriUZ0/tFbJolGbx9Yt44XVLV6Y32oa
# DATA BlWOkPZXtW7Tb1QXa06zRlWn2Zc6ZyUvrLdbnXApP21d8ipCSruk5FUsmtfGyaOHLix5VWF8XVLyqurprZJHD50redVK5UY0kmq1
# DATA eXmNpFr3z9FIqs3yuRuJnbwLbyS55G3dSJC88zYSO3kX3khyydu6kSB5520kgd+8EY0kqNYur5FQLM7RSIJG/dyNxE7ehTeSXPK2
# DATA biRI3nkbiZ28C28kueRt3UiQvLM1EhvYWm56tSA4qNX71VbtoFirD4t+q+7V6gfV0wCqqxvBWWiYbOkaGiYbzRYNs9quV5rBWWiY
# DATA 5Sjs+RYNs1qPmjVDw2x3Ot1ux6Jh+oH8fLk0TLWZV2Z3lrNHLbsZPiZP2MlEt51qLV5jX7JtIhcq5q+L98xvVVhcMmvyklmpia0y
# DATA smiWC1UtmK8Nuc6rZ/nH9Cxw+WbD7G6aTe5PwmFuje605KpnlizPL96gV+oX8nzx7syLuGqHpLzIlyISV8BCIFhqWER9qmqXXy5o
# DATA tVrwwGwH72SP0ZJUsdtwwfe8uF1oJffT0TodrdPROh2t09E6Ha3T0TodrdPROh2t09E6Ha3T0TovgNa5iObcj9sKoIjVOZieCo6p
# DATA GVR05bZfrjWDRv1Obs6iHuPDw3hMIw7JMJ+NceVlH09WancUG/MNdYwd+gGjaX9wZDhXjEikmFC9ehP7+3cqjEV8K35dkIrv4py5
# DATA nFIeD2apB8FmT72In1VRWvX8Pa8S/NC8LRPakXkp5cFBxKjOHYrDj7DGv7ssJJtlaJ0zdYIwThAmJwizeOjYqcM4dZizq8OsVFK+
# DATA TNUY3VlDDkLaC4qLlRyw0YZ33lgSMjdHx+wqgIYyVDLoQwYyVuHgq6eABPWTuW4+zSHb4EZYChL0LY4g31TWdxqc4GqaoBnOwRJU
# DATA nxE2C5aMMSjqJHg7fxO/fhoQ0QrOJMW+ZlITnJ6WyhbJEGsDPQC8omIS7Lx3enz1cyay5oIV080yfcOYajuI2ymEEiE5ktkt1HWN
# DATA 4+i06pIFkoEns0sm6o3TYl5fE+uVkD/TBegpE4+HqpCfeejfMtKfsRAj0/uhZ6I6JiwPbh5dI68D24CLNBzyHICXZ1gQRs01OzSp
# DATA YrVohppgbyRNbwreYZ8qHxmHk/3ICk3lbq9HfW17NoFvA8/R5GoSQaEpnmqBH+WvlplHyrLcrMREVepIDGTWwbTrWcm7nwzZLUZd
# DATA X0GJ9Yy6Rv8pE11Sk7muPBFOlC5SZstkkNkhxWs2Yd+qEh/agBr4vCnFOOaJmwismAg4m/+FsPm3JZ3cFKVIe6fEeuTJWzGPmKKW
# DATA yOvREIkbsWoPta1htJZ9cn3yks+Wutpp6tJzezwuA3yyKKB50fCTZTqkSwEoubLTW2KkIi8D/L0Je16bCEvvYFXPtXe8Lqa1MTS2
# DATA lPtW5D/GVcYsOAiQiGh8hlMpc2VuboLDfJRNuzVe8e3H771b8O4/elRQ47C0Fx4WlJY7IJYyLxKhxTFUQkOtpMpKjVQKRvYzTrN5
# DATA gwbbcQOPpxi21xAVH0lnIBve1sMi71mRUJVYp+gelEBHSh6VY8cJooR1I9D8olEHiqCjiOKn9FgLVHupuvb1MpvIs+ZVWdeiOfMd
# DATA yClR14KzYk3raCuYIhvc6oBhJP4MgZHC7BftezagJ0dKElPFsuQ90JwaxJxXx3RHFnq9MB7MJutolg8lGCxcreJZvkAWuN1fOxvc
# DATA 2eBLbXBVSZwn3nnic9bdSuP95ui3c53GSJ3hnENPPIXGAy++mjjFxr2EB8m8+Lh2oc/Tz2Zj4ARL3s+wR/zIIFroju6sAxGZIcZi
# DATA I21s/O1MNGZ7Z2Mh90y3QJonvt59VRt+j3DMmxs29CtSBcCWGYfqC169bazEqfTe0wk+ijA3XtURZz3ZG5OExmBq2P2lN/xUxvQe
# DATA qM0rbvkAJhtSKVrcLDaNW2/jnbf1+2Uwmo+GMlSVAWcsHn5T9+6P1eZErsEFD8NKj/r+hMqMsZ9U1aZdvlONEQVPBuOCltoG5w6Y
# DATA 4rQv4XZVtFbE471wRHWqa9uCJjL3Mgn8ud8lCrbpZuwvKtFJBPFuXjzQltfpEflZPJnOoKjOUuJWHFQBs5nHtZUl5blPmSQDE5mf
# DATA jFlRxdxAlTyaskr6mAdPyqDBQFf11IrPbVVQt1WlW8GlX4/9fqTtvCzvxeQLu0Ma9PUsJ2P7aCVxRWpP+8ls0OV2KebsCJYfNp5j
# DATA aiXq6lLAJY/tS7KAB8nRkIMg+xw86xDi8JYMPVj0nyRtHjiVxPxsxCxEFdI6IPgoOVR65dp0Dqd9Hf0PJixnT/XeY3ETcXbzeov2
# DATA G7PTmaxxCibU3mb0UtTZ8T34gRmpmY0LJBQgi/p2nhiBVD+Cg52G82ik7+0q1mO2NrguMe+JK1qlJxTxfPjVjXtfedYRMb2ekXEV
# DATA +tFgrPozWfC0+iKWwaeBMslBFcZR+AQlLD0m6h7WLLvREC+wZ1gKrEChyHyQsfBoBfbUTNkxNvjcrH+ifsbDDRniz5dt//nnH33+
# DATA 4ejWSz943v+jrI8GH6PDiEczQFXHRxf+Dqxd1mu1H6h147l//XIQVH5Qzv77Qdn3G+X6D7zyVWTADG2OXv+DF/O/v/zLv3w4E0JE
# DATA hzqQuMvjDCrFrZT3IhcZ+5FVEO/+u+9Qr8HLnNS+k0GXl/DpgRKF9ZJIpZBtu8+HbfT3T8g+1J+T9CUevdDpD+K2py4/oK/6lol5
# DATA MJ21lX9GX8GRLAwH+vuMTJeXXvrg4b0HD954iA3Ut27deonP2LykNlj2ZF81O5t2aDLZjV7ppbd2eTcjTobcAoPvNvWKt0H1vd0Z
# DATA xDSDuXXnJdlq3UtLyAe4+R4djTo7eKjg3aL5evOWtQP1FjuFigi9mOXWrd1d7V8qRU/j6Y6/e+el+X2f+ajxObKP1UP0BuodD0f8
# DATA 5iygqIPcKng/V5FZ/u6PCi95nvfZVE6RvOLzdofCMHz6+qyHvY9+vdqsFZ6Qlfko3h+Fg1duPXrnrb955913bxXSaTdOXvn5LbpO
# DATA w8Otwq1xPMY/6vtHn++q7FEbU6PJhIaeX/5Sb1RNOUD7Ai+Wy8bX1Vkie4j3cqe19PNdjAXTRB2rUPmvo8EPvsYFdcQvwcEovP4v
# DATA 5PBQKU4fhb3oHbKL9nFIAbeXkF/3sZK9izvnrnmveuVll+/yaZuladBXVFwPYcjsqPjOv5Huz05tzQflff4SKvFLL9EUGm7Kj5lu
# DATA tBOP0jGNwh9LofPkf/cVFDGygFfQcQk2AH8osTWRYgq1c6t4axc/DKLRjjxICQn8Cq7hyUlUwn4C3ka8M7n183vF/zEs/qJcbH1c
# DATA uv3Kfyh+9PKt/Avx3yTEVO5nSNgbKP6dW++MDnDax+pJ+Jlbu/yMGoj3uKXnErOrEyG3cGXZoZo//RgndSmmNe9HHjb0qn/Wx4HD
# DATA 9aKnHbJ1U5lIqhjA3px00RugPyrx7ocd9U5UnY+xv3pndzeXpynFdBqOOqiK/HjBw+kBk53q6i5VO8/fKHfUVFdhTKOJip2+vqfj
# DATA +fPyR/KDvhF7vuUmPpR4650uFcst9Xg0OognyWio9obb99F0rhfv072ffb4rV94YHciRIDup85UgLPaoBnz0Wb32Od1sYrGrK42V
# DATA NdbL57LH+mVXNZ7zZBJOQ8sBF/6Kybp0GvHIzoHsFYvFyPcXcPSWI3mL7Dw8LcHwhcn8hafl8tylvVtqz4pcy963PFk/HaWzMYYr
# DATA ml1Y0VSJwn982vNjSpn0FLxjcIdeU/D83fnELG+tH39kNduPfkRP4tTqaTHTGW5XH3rOihlneYmGx2jUVQdQTXudDXdQyLilRJMN
# DATA 6t74nB/KHusQlD38NEq+EtQ3aL5vWNFY1oT/CmtLcGx4Q8Xx+nHSeYLTNfiHKh89ODni6VNB5ssdro84yYCCQ6csMD0y/UsqSOzA
# DATA or5X0fJgy2BOy/Q+tUh0R+hncEnpmT980CwZiuli2g+x/0qaq+n99iiyo4gviiNLmS6lxxFsl3By9GMWFkwmRyxsFz/du0UvHoWd
# DATA GQ6Um5EcnTdNVbv65iwDqdQ+VlYM96rmll3vtnfLrmnmEe0zT9CdJGkJhLAdHU4BV37y8QcPf/L+u//J+6V8u//wjXuP9Zc3/of7
# DATA 7xa8cgKkhwmTU0c/97ocWvYK6p4OJfLU3KJwmK+Nck0NlGiHpU+o4HZUlXmZm2b2kqmdcM5oxVPbs6zEEhXYzs9zt+G/W12uJegu
# DATA 5Sl8Kop7Fx9NrpeyXN/DYS9YlyX8VaMBqR89LSwGXSyqKsGh6/7qFTxtvvHbjDktL6dpdrE7ScZ792BxLQs31Us0ZJ/ujRJ6z2ER
# DATA M98YIJlUQqGSK6LkbnGPZgpyd2mAiCVVETypbV4dim41+A4zRQ/4+BlflIGdD/ajApwF09kk+li2UO49nszUwWv9UazPvWq5IOum
# DATA fH03X5BWi1GFqo0o+KnGO/nbNxuudJhzPeDKFrpZN8mWmBezT2xq95JiXyiLfr4+WtWPjTLJ9HA6DTt9O64fLZbasv82zXN/baar
# DATA k3l5A3vz/P6w+/+z9+7LbV1nvmD/zafYdnx6AxIuvEmWocBuWmJitmWJQ1J20hSDAolNEjEIINiAJDbNLl86nZxJKpl0paamuqq7
# DATA T+rMA8iKFSuO7byC9ArzJPPd1n1tAFTidM+czjltEXuvve7rW9/1950tVa4wZ0A8NPKd/XFJfgmf3LjA3FpCJncqmF6CAzCN6LeH
# DATA 6PLR88gDdFtPbNiNKUs0OuH1gWvsIHOXJ+Fpalpf31x/9/bdW7dmrhx8CVJS7EuzXlfUcn0HARzKIgHgTVSSbUxCEVJuJWHX1kZH
# DATA pNXfpDeydFwMY/labXkPMkBVmG4Yk/K9sDZG0TfEwke/gGLIi8mH9A9+mksnHIJNcRslI8xguZr0p5LwLxIwhJt9iGk4k3X6B4FY
# DATA dUXfkhu/fvPNhMTOnFKDCqm1Fda15A5e2u2EUvck6L3URy3lQQL3U3sITI3HiGyTcn8dpbD09gD9uM2OPNA69H16ftgdnWSdFNcI
# DATA NlqrhexAC/i3ZpK2WrhirVbKnebl+0+qShxhFPtJ9k2o/ebT/60sXlm96uv/FheXVv9L//eX+N+3XqpP8lF9v9uvA+uQDE/Hx4P+
# DATA ysLLL79MwB2crxaNL2wYQxsDWnzRXDEYZirprXLg2lJsVELSVq8HZGGKVhDNFFdX1S/0aVJ/H7dz1A2qn13EBxtZSsAX1yeyBVH/
# DATA PJ6Muz39i2QI/SvvFWshYT60QrI9svWRvn5yfDziZHj6AZw3R3lJvZ+MetB5JqJqCPCM5ECgMWRHSViQn/C08+1pLlK5IWC+12xa
# DATA h9w1iD/J/iktkV4YYtrRojLKfpiJKRDnhgXQnNZNtXt3eDRqd7J3EfhANRz2RV9RME18c6FDWQnEpNxojpjSRgaiismnBOODS6q+
# DATA 48vfUtyQwEMlLOUNCaHoIJqSQ1VaVvWxkDEktaloANDhp8mSDLcxxsCYsZKlqGol6fKrWjdv5acn6C9TsvhKGmb67F+fPUmeff7s
# DATA 0bM/Pnv6/KPnP3v2GP5+8uzL5Pk/wh+/f/aH5PlPnj15/iE8+zx5/tGzp8++hCJfP/sDFMcXHz374vknz38Br+jrP+DPRoJyBHL2
# DATA 3AO5HqU7HPdYO0GmvsQ/cuEBSZ5tDWzOj0ynTaUvOSzSiWTAevA8dyYnw1y9y/po52y184Nul/kTdDnDu7a5rIQ11sl0KiQcE7qT
# DATA CLwn7yP5GGopt2bEXGAtoPdNZ0QR/sETMbEREC2xW+6Co2n+AUqQTZIei0RPrOngGHZASYRQ7GZ/UCrztigXy6k4i9HXh70JItEE
# DATA zaCbst+KKTVA8wIlIlOgVbzOts4HytCEvgTMBUho7ki0yN867FgSvTOfItZv3bTF+psbW+s3du5sfd/tciBmO+OwW3O/i/Lg8i2l
# DATA iY98G3zDg8WTV6MNnNOklIO1m/TpDNJLOeBsWxYFlVaLo3ZKENlQBbVSoPAuvdEwyrM951d172yxcnXp3HpffuNerXxZHuydLVeu
# DATA rqAcZDdtkYX/+ewLOP6/g0P+MRKIz+DEfwkk4Kvk2adECZ79EUjC1/DyayiI1OBRBZ7Bkw/h2aPk2VMs8Qn8/VSrsYkUsqKwh3Ao
# DATA JTUJcFFpj8gWXh/q9KLKzJpKEek83aVUvJuix2jeqNeR9si86grwqNfbw24d2kr34vO8eGUxmIb/49lnSPqAyj1C4gcEkYcHI4U5
# DATA IZIJ43+K75Ag/pQm40ucL/j57KtnXwFJfKJ13SCmkh7Y0ZZWUkefvZR8uyk6aCpext/Ls9YHe/MUV+cpNoztP8ZuPpq3+4bE813w
# DATA /JfPP0ayrhdPdASWBpu0L6zBpo7a+r0xYfTQv4FwDuPkF7IJHIuPXkPv9DhV7l5r7NnVqdk6ZQHe1tXGlvKFF/L3lmivsH78I7n7
# DATA g/re5XIJDmPdnL1a6x+q8PRSuf5GKsreQD3OFaIbXx9BnY5ImQyze5bWULCv1dJz9gA2r+iT3eU9tZNg1sozhu6Pt+Ecbd48FPlR
# DATA NXsnoe/wMD//1bMvK4YCqNNOJ/8RFH6EFUExoAzPHiMNEPoAlau5/sPzn8MO+xq3J+5c+P1La1YZyDB2knmsS3t4ktW47SnEL7t9
# DATA 2ajTJ2HGWaAJ+QMcLVjyhAb1uTA70OPnPwcux+6xKKLE0IDIhja147cxMsfDuhilu9DR18s6fbgyFKS6rAKcQYmpNP4iexYUwcNI
# DATA G1NWAL/SBBb3MmxLfE7mDyhG/zabIYU+VC+lcB5eSr/hYTz/JLJqXz3/BOaEtjFeS5/R3vo5n9v4/UW303XnHWxjmLAnPJFYdbBl
# DATA n/884RL4UO8EWW7qdmy1QUotjQfvZ313fYsN2EAu7tWm/waqYFfps/Tc80+QssPI1jY3quYwzrEhZESldG1zs7V5Z2unubK4tHiv
# DATA v7X+zu2199beXW9trt1ev9W6u3WrKWlsiDt+0L6fNVYQ96GfOqcwNV9CZ1o7d95ev03GChoEs+Ibt3fWt26v3Wr97Xs7re31G1vr
# DATA O1RE5N8aFW0dZw9LK8i9u/Xf6+9s3d3eaW1u3fne95tL9/rvrG393Ztrt1u31r+7duP7rVsbt99urd9ee/PW+s0mYc2SoYZXCyVX
# DATA nwuLrRDp6kWDjPKNQNsqBo0ub1QZClcBv65eubJyJViif2faaYgNb83nP+MdBjsY6sKX/L27KKYB1Xt2CCZ13jyjEI5wV28mZBaX
# DATA p3CDsKPwQoQuI5PwBWycr6DfT5DmfPn8l8IMyptHStcSYfykv5aJr2Qs9A2X1Tg7D43luvA0FwFajd09hz9H03fc7E0m7AMNTzfN
# DATA kG26twtf7RGYHX1XSPKVW2tLjG0ly7Y2zLJRDjLO/Ww06oJMn6ZGF8IokqT6UJbbAXoWdw84sIDwK7TPrKKhyX6GDsSsBSEmBdXB
# DATA TX/W0Ok1nLnb3M47aEXTDClXgDcyfJO6Eo/0m7Rr+sdLYdng5vqciCzcS7BzgOY84S3/q2e/JsqKj5DWIin+DFURcBSAAcFKq6r0
# DATA 8184pNq5jmkRuA/0VOYvD+dBRrydjdGEnkcmI+e9JDtRDpOqMLyXE2IavyK+5vfYOeQevEvlKxkQ/gO/xQ8A2Uw8R3Dggb+ACw4/
# DATA gurwtsIJe2KWJD7v4tZR3Ld5Zl6ugi+gL7/ge0M6EQyLb2B/AYQVV50o485ZCgS1Pmq8uoi6qwsCHQuEeL2pm1qjWIrTjd305trO
# DATA 2ptr2+t4G6V75Zr61jbKlN7OTklnV0kC7aPXnrauyoqrV9GLFtYKt+kfaOWQdBMxfMIMCPJo+NDw0rygwFkC6fw8cTpueCvph/pT
# DATA i8ta8CAp0iKQSEtw/YmmOMcUn2i/K1oR7xTQY6mCn2AgTmafhi12J4Fy3ZwmBLVznlcD25yMUVoZm9HSlhW3dRuGZx1fHAsrlICb
# DATA Jss+jqpklZ//zJZrXUbyDAysNL2FJ6ZwSGQ87HUJ/gdmn/5US8MBWPiEOqx6zz1b44/UxVT21Jj0Gasxz2ONoXETVXElf9rIpyst
# DATA 13osYqP8p/rjXlpih+B+s8OF1T9KE6CqsoYDz2kw6cbmGleAguh3e4P9dm9j8/5V9dDrNQxO72H4XM2YcPf6sepSOPGywxGqXAJ6
# DATA RcmISQnKZZoOtb1sxTIJMFikNukD0126pCpi2wD6eOGVJueHFMZU3KZdUhMpEoqVQeYUxy8rIpIfsWIM5IQvSGn+NHo90Au+Ba4r
# DATA Puoxkdifk3hnU4iE9RNPLK2adSE4x17NSOySkBl48RsaOwhT8SvkX4tuhwLqZt0Dqls2pZVuvzChdTsL5biAnrYnKAtaF1ctefZr
# DATA vnkfU9d/Si9+L2P9XFb197QSJL/cQAlDj+v2+s57d7be9vil2BSrdB0DGa/8zsm5siTFy+g7y4zjAbPQLfvG8xh7YYpzuq6ClgzP
# DATA EhpMMCKrHHzBDHrhR+Qf21gIvIbOzh3qrbWCEVY79Gql0kz6Qjoga//PCcnhLJ4+0YZc2/XTUdloKYo4qQ9J5n2avL3+/ea7a7fu
# DATA ris9CTzwPHVIEtD5r22hgPWVGENP+XVRMIg6G0ENU4YR7flXZGT7jJitr1kr8REJ6pZwJbpZ1uag4PX7dA6hhFxd1WiY3DluY668
# DATA Yno6dYI9MRX+/N9F7CNtKU+ttV701BsAfP1jLXgrj3romW04VTEVxqC6MNUv2vHeFuHbdW23JFlkcnEaPycS9xOlIwroGNNjHNPX
# DATA PHQY1C8jUq05tmgpa+XH7eUrV+3RdLpHGM3YVB4CNSlSNl62ll2YLGHpaD9uB8RDdnA86b+Ph4zY6F77ZL/TbiiLHuVisOIOypVk
# DATA P/X16dyjGscol6g+Z1zy/jh7yH9pWw1HorZwIHClGs9dEd4Hg3Ho1StWsx4nK2GSN2S+lXS26NSMI0F7MN3RQzRZ4wfwE2+wobEk
# DATA br+1BjO3ffedbUN1Ucs4dKzcc0SIsAaNay6bzlA351KA0KYxRnKyntBGf8xnlDcUHAR9WbMpFodbt8eB0RDsQ+xsn/LlNEnSy9zD
# DATA y+Tw7/VSrcl9QiNo8dKYea/wLdJHY3fK0XGzl4kcxBUjpeWL0eABsYJB320vhjKrTcgR2ua6C00lsA7t6iH5vpaTpOStThnd9wYP
# DATA ig0lygxAbDx2O8rRFK6cIlJfWzwMXReiNn7+Y7xBPgGq9aVFbikpY5NmsB6zQ5AVOLYV1QvZ1vA0IBa4wZWdIzqWf/F7KRwa9xIV
# DATA /dN2YZF6xRodTSMx2GpsiioI6BXc98ZbvMZx2DV0uxAv4XHmP1Su3rl+IryNU1BzK3rLktqJd63NdXA/qIupUoCRy4cysvacSsj5
# DATA AFVa/om+23+/j9H6GvZVvki94CIZ97eb/hazthep2tViuCuAj9QK8F3uK01o0tRNx+crnMdyfHpoZBKjj5+QbGgNpXj4twnuBF9J
# DATA B3geUne51f2QquTwVcwdMSp1mWB2iXojWgPF01BFu2p5CWEu3SuX41Vaw/V2SNnIa9Ev6SpQigLswa4dMiLThvvssAs9G5ELr1S9
# DATA x9Gf2CqRfeWuYYLnpEsyBumWsxL6m6JdOeVbiyT2u4fMElgTMc+X/mygjmNXsoikbIijtDQkhHAju5x0hEfP5WkMWSfdc6ir+oD3
# DATA EW4OUgVtDTh/oM9DuMOmOF7aAtWRfODt3fkO1P8tF6qQ5H8EyvVbYIpBVH7+T4aKsaoSiDnJysCdgTiKrGlAx4kGagrJrLMrYg2d
# DATA W9A1gQi1p4vSDSKzSXp7Px/0MJ+aNUHypa63jg8W5rokgCMf9O5TpqC8Ncp67XH3ftYaD+w4KWQEnLJkUg1DrRyWvqq5lSn8/M+E
# DATA ITYOgMzEP0YLK80sKTLQek/C+LPf4r3DUssjmu/HlhlRDVYdGiJW4XU4u8N0df0S6gZpnWT8j5CcFnfYZdPduVqQHdDPJuNRG4Ek
# DATA eCcojQTwtRpLBlGEcP6NbQbRBI/6GOLLeZR67dNslCeYyTVpH44Rx3zQpwSy5Cd6XcBaOAid0VZ0Q9pSE3OwMfRN3Zjqu9pp+6Rn
# DATA X6XmBT/nsJBq4XeF7+H1XriJDbJOPdF6df8gFC5xxPc0ql+V1txzaS2EEQOtnUW6RFqhGbUHHoKy+hQKAh31wreBPl1z47dpXEYe
# DATA xQN3lir0pLSRnJ0bTYiyOdzZnmZycHtB3qn+zMrrQs72EXG0T+l0Iler3dyVzo+4DTwmPxZHkS9RzfBYG3nEQPG4gN6ypY3F989I
# DATA 58ZqS6LFTxxFhOsJYxYrZhcV0CJ18gI5UriyuIhiXZ5cbtrNueBIDnK/xa5w6mTyrURQbRmXSYCGuv0qObvq6RVsL5Dn7zOI0qDX
# DATA 0ahNtJ0W/Dt1lhN2VEhBpp7UDv+ICuXnH6sOVAPZkqPvFT+hWhUXanN+ZUapkJq8CLu5m+o5R3uaoZwyKm7NKYW8JvKGpjHXK8Kg
# DATA Dmh+hPwjVlbmnw3n2imeC6VqsGip4om8HpimtRd9Iflhzgkf22yTURI6yrWQ02rMEZ2otrFmt8nfhGAsHDavWFk6w1GjcMq0l7JC
# DATA otZny23ZH4QqH+Vm7JdxsVeVIEmFW+I3/nxdRAgOBzmH5Ouupe45aTco/xLcDYTjnZVUkIYVyNkzWANiQtLqY7V2qPpHcci2Np3R
# DATA DXYozFwlaSGYglLvnNOkYLECndSvYcSfkumDjUaPlJtqErJPj0NtlEoI6m5efbjnEAIo6pOttGq7YAB/oSRgnw7zbXTruK/jm8eU
# DATA oZlSRzvsclSZsmmGb4nBqsMcLKlifeiTjIG2GUZ7cmLrhOyZJNJqdc01xquCs0jn/D0Wnx8EOGzDzB0Dq2nqsTs56p60yYe6mMGy
# DATA uifFPQlRVSKWxOn79wVmHbEN2/1kIsoZdd0S0XW9BBRBt/vMuXv85Xbjo/gw8jN7cMURU7jt3Mgl+cfIXi85PHJc93zPih6yTogG
# DATA AFgh/zu3IdZNm/aVFvz2nZvrre2dtZ11HQ+zsb5NJ1aIKMED4Q0rnTHjIiV7EXGdsTyct8lNBZwaLXFA+ZQ5lPaDY5/WNirffGnF
# DATA iUm4zEk3R7BqNyqMVX153MAo32uBxKMbEquEE+nZY6RXChRGR+PZdpBw6litHx18k2bgr5PFwauvvmokYj3LdoD4VsYoEoIcnN3v
# DATA DiZ5svHO2nfXK8kk58QI6A/4ILPSRffHovuDwzJENEyrRka6S340GYzbyQ9hS+DFTgv5gOLCRxlM7SSj6PMuoRZh9q6OSLEUljEZ
# DATA mnBzCUZkElDxTh65E+65Z1TJZ25JWzvoTiZJ0vNLgOoipa9gMaVnRQtE5SqBzKZ9aHvtfouBJVGv3BJuvsRDq/AsY8z/wXGX0sBb
# DATA rpyCOSIEodPELa0UB/LDUlG2uEp6YasVWHowuSaUB5UOeYVjiLvAIjUPuojTRmv6oD3qGH0C2n6LVcKsVqdgExnOtHIB4/HP5IJh
# DATA K3z+wNZRjhR7pIy8CXFpT0D4/IQ9YzwtEfmJGPX4Lwp8Cj2Lr0y2QsJyIORiSHFAhznZMxLh/AOExfrg3isRaDjbe95xLmHVIvbr
# DATA 6bPP2YqNSijgqMmQ9ElkKkRgQcGbIkhiQ7vPgcmU710vlTwsHL28d8cf81K/XHqjca/Gf5bPlioc7MdfzzNo5f7JzkgfkfkiPlQ2
# DATA M4XjU3urZQbqbrdgrMEX4m/oXhHhpPjfveDs+NWU5zUospnHninX6TfCfQt2CTmtsQFfPGYSoLnA7ZbQowHk+GGJQMEct/QaXEkY
# DATA B7W7uJdcSlbLu41Vj03DioNZwTPBb6aO7zfiFYFi9iPawrLcEm+kR4Z6o89YmyQDR9+PaRbI66y3R0rxO00xYEv9mA+T44X8mSj2
# DATA n3JAOmt81c4yWNC5e3zsN1IYrsCW94G7DSPfqCw7flF5vmZ/UQlaMNYkf59ahSyfFco9YPdQKJlTp2ATwTvXtbN/6rcizpJTToAJ
# DATA CnZt7gi/Z/whtKum0w2vfTL8wdQ4hbTk6n/qH1x/5sykXGCQdl+DpfCr8tExeUGtxZi/LflWux3hNKhnegasQuGQLD/kYJfGWrqA
# DATA X4rj3cCx2v9EOsSPODbTo0+BAeeJjif0KRfnVsD+UoIO5/jhk21mrxCq2D08zku2fQsnxk5rwBNxQc2gkXe30aR2+2q2/NNiv9OV
# DATA wnPdy4JZDubz32B+eAq09+sfKLDw0yCS42siSZ/Qfz9+9lh4nIvO5XBIXhW7nOxEfNObTdNzctwLbN6yI5xIdtx/XKHZfvJbb2xr
# DATA xxXuNvkmmJv/AUP6lIIrHz3/xfP/LsRbzY8KaYhq3f7IcS1QgXAN6Dr9Me3YT6CmJyEb9YWOeRGAl2ZB1Ji42G9uSsCgBS4rjMLK
# DATA stI/c1Wkdl5dfO2qmpWDY9431A7717Hd7R4hq90jrxWCU90LZ+WfnREXbIqoNvsp3XzkjEgPrDEU6e3FxWKKcl7rvguFKPGOdOLq
# DATA oq4be1FYAlZGkuZ+2aZ84pI2Q2f5r1aUrs9iq3n5SvbZh4EeMyBdSpWpdVsqM4CMnZ87w6eOVQLpKM/W0cl3k9Aky2Vt/Sf+DFkx
# DATA dJquIejR+9lpXtq9JPVIE3v2J7Xs4RhVwfPZl5Uvn61+96wXWpDG2huBu9ncxvU5Lo5QdRwPtNM9VXrvMzaNkBsqW//QI4yV+Y2I
# DATA r1vQee2hrEg+pnqniXDsz2kN6EBq5kalauKwG1/Ixh3Kf5Vjd4t2NXL9a8254NL8qUIpZQxqd1aVvzLz6VSclZZTPPB5xMbtfi7w
# DATA 54tYfmhBNdhuoY2XsFqiizzFBUZ3llbJtvraDi7GM4YH66yk0ebYnlrxne+ePm60/M2eBHMCgIfCoBbjA140X47H2Td1LoB+iCsm
# DATA Ys/VOlk2xD9EUWV5ChqGCm/2tKKovESLo3b4pWbwsMgVp8A/4JfKSf4rMqvh5U7IFAnGSsGc/RadcShc1ISIP/9EXe02RoLFDEac
# DATA YOJcmzr8TTUru+aA79HYDWhF/GhJ8SAoxg1AsVmVL7VZoui2d9jtor2SHR5mpCCEzpeU5nAWuZpnRLriaWMq1vfgj9+r8RCfp31Y
# DATA C1ffyBaPioZLoNW4trp7PEB+7sRZhyFIXCiIQXLqxbGWItH7LkGX4h4igDOdXIR71x0Yq01N1gKNmhmH0qb2Bq5iKsI0HmzabJKI
# DATA Uki8LyB2kIrkS45Iwc1mop0kUk1CbmKgHhaMcHjuFMFy91fUl2qUwf7vIgOKm9dbUcmeoSJKZTH+hhZjd3GvNtJoRfSkuqTxixqq
# DATA jL0cVluEhgS/xkcjBhJXf/9I4NA7XXoMa4rJABATHHiUh+Qo1+506AkwZNlh9/00ap189u+FJxcP+09h9yNj+hOK1YL1+YKjQJWG
# DATA KuET9BQPCh0RCkDDcgSm9SF5UP7Clpk+sRZG1mFXJhAjuegvv0BtOBiW0v1Jt4eJNMiIYNl8do67uZAQxAlBE8KA4OrQxYmSA2gX
# DATA D3w9Gg56bOLGG1PxClZ9I8yHmvVxfzAwsdigMK9AH3qEEJw9DN6BCvuU+EDHjyFcMVyItXCENsQ/jvPs0qVYwKPPfZkEFHiHWuJS
# DATA Q4Q3DUqYon4/feUVFZust6h9y8Sorn1/aG0HdsoyS9ldDCsmSX4v1mdJBQJlGebKrkecTPkzN26WFON8U1jqcGYLVO9i3y24AfUW
# DATA nxx2OgyVV5Sr8OqNEobiiZqyluEd4RT+T3ZD6LUrnHNtchwRdVQlN25v76zdvrHe2vn+5jouK1IzOCFEyBind8Bg+wfHWWfSy0bp
# DATA ua815P+V9geD3oytJ1SYOWFnPhV9bjaToio0DSoXdMCaeZgP0Y1iS/DLOoR8CrkttfHLzmUr84R6hD/jtauZHBNb+4gNeJ8TTt0T
# DATA YEufSniw4z01/fJlWFs6FpeT9HpoGwm1rk7wKJvJtDPt42IzqvZf19Zg10UrpAcNK/MN8ZQR6uLt4Z6+sp1NbPRnFn+JXzjaMnww
# DATA t6psNuP5dYzxfBLHpCEz8xcSoz+DuZ5CumeR/xmEnEWxg16bZTGnxamkAWZUf2cTdMoTKy9iZ+glAsKJsy3T5+ixI7EoMEMriiK0
# DATA zRvT7m9xbSLAFdfVBv9SpGIyDn6luB60/DEw3wV3vLfrz9xpbCREb2KX/7kbSOEKxyTl2limOn4KCV1TOXCE5r0ma8Mria0bbe6S
# DATA MM+qv/KefmlUiE27gJV5KsJ3Wz7IBG+H6OqB4dH+cgeL3YVSwhsUFtxkQs9IJ0bfWVCXf+QLvtjU3L0nd5rezzS/U9TvtfOq/nv1
# DATA vLqqf6zAi2uvtff3nCfq7yX2k9ONxckMo3pMhfkMAyMeJRe7H54Q+X/EjhE/QTwU5Qpg8NR/HkRI7BYsADLCZlh26MSZ9pRoJEsY
# DATA vaPV/w3fb5R4CfbcFI2T7EE304sO6EQnKP03fMyaNVJMGVUWZ4hCB6+G0rOoaF94wqPCbsmpxVLyZ8W9q7eN51X0KJwrX6yZWnzS
# DATA hCsoXQ2JQj+DoI5CS4gFxEuCZswX33bbZPTHa+c7/MfV878TB/17KraZuoVCrgcArpPxhPrsSDirCsvyA6b9qK94sFfBU/yW41+D
# DATA 5k1MawCrbDruQSK5V7oDdvQ13ihan0GOYDFDTgPuA5CdP6XrQV0fdK5E/2owqatVO8AnhBIqXGHTffSVsXMr5RGFtDvxQQBhbnA+
# DATA 7kuakZjDIDoSmi2JvzxvJwImoQhO/S73Idfm9MQrjJT5IzrvoJWt8MqNa7FDkyN2clY4UMkqyUPZK/ok8JV2jQ16Rg4CgEpRYnut
# DATA uMrswpcRANZ5JuhrDqAhpy5hlr6wNdtTzNa2k/ruJe6YobrAM1wygxWqS3alMPzS8lsPoo909tViQ4KJnwgxgPBESBUzAnBcbCDl
# DATA z+BZRtjTQVwkxczPtn+cVHUH/1byBjzme3jKAoi/2GMsboiEE4RIEPU6oPukOy46kmL+aLkgQ9NP8YseiXliLagOL8pCGZwjgWvB
# DATA BmrMHTcb3zpsqQ6iNcMgD+6UZemnB8bSzz/nJ02zzPuPNfViqLnC3eGg6hi3dJoo1yF9tg290H/czsATuo6bEmZzeSRKR5urmFfe
# DATA bA7/Q2yf7FIb05vcwjnydKB0ryftPnDgnQTVHlbeOHHa50bQdRGTmeO/yo3cdg2Pce5zegxeCJlc7Rr5BQwEJm+/iBObxWjzo4tg
# DATA mP8FT65o3BVgmTDdri3WXFBqdxbYWi0iyq7nj8nLljHU2NN4CsmcPmt8qrR8ghWEzngWYxLj3oMc3LbLne9m5l3JjrPtnsP4qlou
# DATA 4J2OQMnkYC+4ECjE+Rq82fsk1omYjZmXzdER4Wd735CBIwKYD3SHztJ5jPIpBwCFCZ9h9VkLA7laTJ5UIFdJgl2QWF0o9N5FGuN/
# DATA HJixvoEPxzb0gVDtufgpchj8qD3mubk3HIAv1ZgY0yKIpPDIc5lZHKwqZfjuPQOepHj1+YM2g2g6HUJHsxKJ2fQBqHyEIDP0WShB
# DATA FujAN9nhIMh0DtIZIBKBROVyJi4dDQYdGe7U46mW1XY93itirsKNOF/o6P+qYaPFe4bDRkW53ab90MvQUjx40MeUjf32MD8ejEPj
# DATA t435nN4f9CYn6rox7lTj0yGqmNL9br9D5jLudMPON4iGfl6nRuIOTZi2FwpdZ3prPkWO8IV0cYnradtwyY92wKVytCcb3ha1NXL8
# DATA x7lLNqJh8J6Y6Aep8/DmITTmJJctKq3RRP9UTbnfkRiuIP8qW1eWwiTlX+oabE04C6gKglK+lKOsl7XzTHJWNxZmOl564LKvJ6uL
# DATA gaZRy9Z92Lij7oF2CIUzPLifcR5J2NisuJcu+G6g0zPPvHZuItfop45ekzbLxb1S8WYcYaZjy+RDJ7rM1X3hZ5eT0mKlnFxKSqtJ
# DATA VQQ/eF4OJppsKSU7uHJmDKcfthkMIRVPl4oZjHZMUX4ygafRguuq5GA7j9tHhEgqddRGFrhzI/WYW4WhjB5NnMwKPm+EQMpSWdBV
# DATA sxtmr+NCIWJqWiLrs9R1GeoqQxXV0v3gcfkNevFGo33Subr6QXt0cnUVHtI9ceSBMpnZUcijGiTf6IsqFtZq8NJf/8mQgYhLpnI3
# DATA G655bqf+K6VHxwejWndg8kjV2atL/wr3mlwbLQFQN96cmp3STZuBEkpF09+wMR8JA4lLi6G7HbqwLXg+M2fG40z7oNEf1eFo8PDU
# DATA +1lloX5kO6hZ7m2hq5vxcGOnt/NgNxo0sbm9atDBgqJR53PEiDvgWJ7tDqYM1R113SDDt4vYOs2/IxgfQ4WgpdhwSqIuV3pztY00
# DATA F4Wv6F/XLGYXi/Qh1rFKtLfRkl5TeE8BR+P00unbuX1obJGaR4wZOvAPlkE5s4tMohyTdo4Oev4NmPuQBswpmdhp+S3XkwV0kDdL
# DATA ZSfpdMuCow1vWrdeO1NHy+TzLv5Ot6+uaoP+oTluqwOCJGLYXquRAGXkIqHc0x3gtRJB90TPs1Hk6p5E3tlTGIdskCth9L6AYxi/
# DATA /odVs19llvyMVdYR5SoCr3AHVRjPIpcL7VD2DvP9AP2xK3bdrksbwCzRKZiY2Ie6VKoZE0PNh91+H+3R0S0lpN1Mq0PY5YKf4+Yq
# DATA GKTEee3G8BtUz/bmGa1+M19crL3Gfiw8FCyMh8fPFNix/aYQWrlUHNtru4eop2V1BcowQFxhzPCgYqfX3dk3em5CH3js9hV/Hmrx
# DATA qOVGxGF9rg1T2Go5sosuvpOmHxnunx9lNefOOWRfNqbXTsZES6PZQU/wXiQjnmQF9F1tjQctf8iFb8X9coVbsrkIGGuN3RFqSo+T
# DATA O3Hgca8jZb0t++6hkfpM2UhIU6J2hooQ93ZHPIGZt6T+xjyTXdBwZ2WDtwbc5cJhNaTr5yFTOkd8xVzbNdYBZ2IvtC+9vlDve3SM
# DATA 7TUYjI4oUYnZXzWWwlxQl+lbXdfdjQjq6mU5dHv3j8iFjgeHfFYMWtkxbKB+RdzklVCOxM+ZmFI4jErAhYTMVOqgo3BGHAFBeUIu
# DATA lY+A72MlhMsglsJBVQLOJmTW3PZc7wSK2f+CWiReqijqlWfI2xfa02CWRkX+DXC6VA2+z6t6/rqMJQySGrW7sCJ3udl3uVXCUhbX
# DATA VxdPxvbRVtnsMWvbf2dH40bc1fURfcdTAB9WxDmJjEvqLe8Uz91AQRjbBmDtZeTbWDQCk56uijHUxFRSU60xMeNI/c9uGsHFMt9q
# DATA XTASVbtK1UVTEpjOYwfv+mLwvoWY8m0VNhnXmkZRC8QDnmELvgFUgtRz4LgQ+gJ3LsDyiPpZaLygXq/kufcEXg4zYfXRPSeIYX3+
# DATA C4xkU8nkDcYsv7FQmIzBRzZbEZqC51jSuBAmqW1Kp+Qu36SfJqEwIkwDg3qrSDlOasfmgkkO99X+aZK1R70u8VhCi3O+o7N2x6pu
# DATA QGiPQ5Dh22NBcOxC5d2TDL46Qe44P253Bg9cvNlaCLPg+o3W/yO9RuszfEZ1n/9TuozOsef0AMRp1CyC5zNaj3mMurCkNjSJuJC6
# DATA p6GmAoTduhoR2F0X3iDmptUIoBuMWGEfJPFJHvRBBuv5GR5iW8PRFqgP3f6Y+op7xMsf1p8wASYUb7yoPUgldlqxch2ouBRNlDEe
# DATA RQJyf6f9BK2g6q+dXG2/5GcX2xV6fC+M9CIEPWLodhmGSGIoy3dxCsCDuhBdp9jgKd4hIZKQXdR+bAqbCmK1/iWBI+R6x0tQEcBi
# DATA ADFXM8BDcd2QoqhOvHW+tjBxiuFTpgBBuBGAT9wB+LxfIwoP4bB3UU8IotBTS3h4IpbAbiS4sKlYoje/sWgZr7mSOWlFSmkLtoJr
# DATA ivHKpq9+4ucYRpP2jLpEJ09hNL1Q/pApuUM8j3LlxDeFpF0n8C/OGwf33+fw9Pcqfu5r5sE8IE16ZJBynaQfvsdwv5M9rGhOMCPT
# DATA YFsjVM+EzYllw3k9uXYJc+DQf6Y4hhvYKHL5fvr8pyoH7Kc8Vnjgpq8lFxw03kRQclTujIbby0qi0lE0kjBlhmSow0nAkidsUVkc
# DATA XF1cPC8cuIfaAX1SKlFC8famxAb1riTsTdEMHPDLET/iaE6NikpPVZxqwo54oSXX+g2oyXaaUNt0tmvKobieSIXn01wpbE60pe4l
# DATA A0jH95KVCZTw04HdbTqpMmbSPOXAFTNrkBelZQloGKJgGSkaMUc+tJfq+Dn5i7eCEy1W4E1pePl1TZJBOkNuPk+Q1iSY3utUSaWM
# DATA Rt4eobKRcqYymjtVatWFs19L1imBGDIL8FlOoO/kCdbrCKT1EAE7qBHhKMije1yLw6yH/NYs73b7LMT5UEHQ/rNIXL605fOqCvG/
# DATA HJQIof7n98/XvNSfzT8p7vVvhRhL+q91+gd2m5M23Ul8ZZ+weLXuubMIASrFlBzeH3sgQhbbYsMUkEaDYQzcYbFKq9PNSfotWdj2
# DATA lm5TExTBtFfcLm5mG81e2wvi5gUrpitiQxB+crYJQav8PTfQC1keNE3iRkW5ImWCK/5fwgzhBHHqeaFLqJjMP3nkO5DaXhgU3Iof
# DATA m8T2RfzyL7TWhbrawrNUkh9yAwxG7zNotassnN98UpMqUMNnEJyiGkEp6agDdQekB2k9LfDlt7LeJzRzDKv0tDDJVyHHVK2aa64A
# DATA ARUf7GkztzwQvnTOeeHLoMV3pg9tVfEbxqNVUpNRT4bWFPqZxon6OipLfmwBUXPgStlX9E1PVu5MMUHzOmCzTxJLBTh7iiOqFMbV
# DATA iEPyzpfLWcZbAJehjqJ+baPjxnVKShEUDtauGlNOmLquB/y5DW2MQueHdJ5/ZgXOSAIITxtKukmnx9xC6+3170eOwf+MN/yEVc2Y
# DATA 25abBDHSrsfRDJwRVNBJW2ABbDbIotoBHyg7k/2TmYY2FFnxYAI8N2XBvHVcARqJdrozwiC7JfPfu+lGB5gwt2JH/m7AkeE69ojr
# DATA H4/aFlLA7t75lOzXDfeOR8m+uzkYcdjNEP4wAEzk/r55Z4sgopfhf6nr50oVyE0IXejncM5OtLNU/EoUR1bHRarighswwkiaak/E
# DATA KECJzW7+SfengLJf6Ba0/E0EHaXY38RDYg/jpeaCNCwETxdilHpCB7PD2ocxBnUV84YRsRi9D/HnWelgvpksz564hkv8ynGQL/LH
# DATA cP0wzouB2abCsZVi5JThvYLtho8Ddrk0xQG0/KLAWx4tjoAYhr2LfTEN1TBwV3pRpMooDto3hFP5H+X/+6KwozpTi8vghjm3WR/7
# DATA BXoYaDPhr579upIIxlpU7enAO30D0IHiu0wH3XXaKsLfMyLXQHtWFpyvEtU+J16f5QKuXderTnnz2PrSklXhe03vCvtEEIAueZyO
# DATA 9eeWXSjYKoqNZ0w+05XGCxzGmYCmFzj+8cufYb6n7nTjtzKFV3UUEaPBGBgh9luEQ9ZQVezCDw5Yhj/Y5GpxZiRgyAv54Ly47l2L
# DATA GSEaicI4MivyaTHDUo7pb0I868hhiYJjzoxc3iXbd80Kj2mmSPrQSaaJegQzpoKSe9EGbcSmSO2oztILQaIa2+AP6USPmcjGO713
# DATA gQEq+x0unBoQu2XIOleMl4buj7qd1YoLJwQVxxRXZL6VLy8492eXLsGjSnLpkq7hPEypXnGOo4OgBV+XoK/DHvn5H8MVwiwH/tXC
# DATA /eayqrnhUlVZtA0P8GSV1BNl/czzB5xwnNH38hpjlx1nD0sry+UFnRSB+K4YXp/3BWzxzTvbO9/dWt9uba5tb793Z+smaf65IS96
# DATA wip8d3t9i4IorNtSv7z5pvvKr8UDFzy07tlGva5+NM5UN87/xlDvzn7jyurKcr249u9s3bm901q/fbN18847axsYvp8ej8fDHOrG
# DATA rWZWJN1cu71+yxTTb/wqt+++2dq8++atjRumsMNhTUa9vOSsqll5PFq71xooZb313sZN6Nnam7fWoXfr31m7ewuXBtiPSRYO5J31
# DATA na2NG2au252TLjmZqBe4YtGVXV4tB7W9t/7mW3fuvC0bovXW+tpNqja6L0RTDwcVIxdlM2sW2j2ivOFC7nnYHo+zUZ8C8H6AEz/K
# DATA agRPneHJL1PUXLN26ZXUZehU3kj5vEK9QGtk7R2PjEr38JPJvikvif1ajSQgMKqyw177KG9SlVMS21L9l5sEsAo1hOTqMr2yiQN+
# DATA IsSAECCQFvAEU8TnfqY88/iHkpbllRsASYmRFPyrnysJf7+c3hvd6yPu68sX8vcjwFKt8LiO7j2SJkqUouaGlexSNiQ7ArXjH2xj
# DATA FJbOsekM26do0YbBoRmihn+jVSvPrq7W9q+uipVNTYvCg+JII8eDOpIVTuqmm/b9sgufI+923xeGQTy02jey0XgzO8GT88MH483J
# DATA PtDttwWqHnpivcaf8AZ/+Ui67A77Lq47e8E6RoeSeVFJdk6H/GewKvbEfoYqP3GAJPBilXvxEWUWYJWgQZZ7hFAyCBn7EXkaf/zs
# DATA KSmrWW9LEE5P4wlPZWcevqwZm+YZ77fze33ToWZ6JoiusKdfhj28vX7rO9s762u3Wm/t7Gxu05ewpK+trq4sUFVrN96B+tZ23oKn
# DATA af1+e1TvdffrWpKttw9OsuqDbH80GIzThdvf3bj9vdbtNfjmrbVt+oYMkiPSqedk/GztT0DsF+v3laXl67C74XxZ54nEN7TjgOzW
# DATA KbkRrgiihotYzQ7gn1Gapguwh3aT6nYS6d1o0q9TbbV8cPB+sncdbYYMf4IPgCI2X3mlBPd7Ukc5ot7PxvVJv/tQH9KX2AR0mKT/
# DATA LUcC8fIrr8iHLycfJHA1DZPq+o9gZqiV3doevn3lldRqiDp/klSrszsouu4F+P/Zw+wgqYs7F7Fl5CNZy48TKp9UjxAWNDsZgGBx
# DATA eHg9XYCp2LNnEVemRWnFSz4QjdbKjUqe8zP6qDlLihQcpHL4r7cd8PFokBpIHETIYEQc+TZoVp6HLtdBq2r65XeA/lFSL4KsRNYX
# DATA ZDyJ08xPyQEEPT4eoZwe85HG81BdXNIUVEGiSf0n72P15MKwOHj1ypVKQl1xU6mfZOM2Qt/BiNV37OqgxgfnAS60UWmAql+gdhlD
# DATA D5NkrD5GtwjELX4JBE0SwLEQT4NdRHtOLC4vzztoUSigde2RN354MGMGDo6hyRINXhk5H7S7Y94CxIqVVBRs9yQbTMbN5UXpGF6H
# DATA dgynk1Gb0DWAz3iH8I5YNwbXQqfdAxHVUkpTJdoFEy9YUVOrClhXbUFEe21kvUP0Ke5ROWooRg0LGowVde2eWDoKvBQKAFbHb9IT
# DATA jdkDt1b3EAWQbEqeQkIUgZJ5HX0JDo6hgtoQbjet2ze1BCcJu7qYfNsp43kofbuZLK0sLb66PPdRsl2VwnuMd9Z21aCH6ThfyqqC
# DATA uhmrN8b3RVT4WftQGEKVe7yK/3tzHS6f5Mb61s7GdzZurO2s09PapTfoX5AUgndpRTVJnOe2s37YTDDg34TDCQYjmjrLSKjMWA+H
# DATA SvuB9yBcBDVxasrzXm1z/Z0WDrs1HoDQsEV/l7ATIFiUy7VO9yjL1RRQr4ktxi/hPkefBgH3aclLuNXIeQCJvDWdZaeGmqCOEauc
# DATA fMD1vbu+tfGd77e+d2XxNSD1MGWwyW+8BfKQ8yVIKd2TyYmVgRy/3bm1LVFE+Of9pdayBMi0O7DncBMjMajBrTUYo8tvCe8XoQ9M
# DATA XY7RgswEAslgUPzbujI3xEp4bdQm4Me7DQ9ldRxz0EF4DOEE1DTC+ProizTol0rp0vKrtUX4f0up5uwNOYMZKC0jfsfDUm2portV
# DATA 9buMGcXbOfCWDwr8bLATalofjNrDFveoBF+wDQP4J0U0mlrgxDqBmZuMipQf5o5x9hp/gnRwmGUj2mb73X57BLtgMDoRBl3vN7x2
# DATA 1MYtbsbNDMLAtB+iU7EDEYhOGRhC9xOV08lG+4XtUmVyQTk/PkrLha2pIeQZ3gq90mH63fUdIIJ4EutLtSUUmN6CaWokZ2q2zvHZ
# DATA Db20jeSgh35WKFnB/2HiSxJXyuVpM7m8uIjEsEuKc+4CEOH7JWBilZGjvLu0h3t0dXFx+mzxZcLgRY5kqCVVkTnubIvAYQsfG+iD
# DATA 6UsfRjLLc8cd072J6DDgFs17WTYs1ZZNEJFbkBfUJW92HnlZzQ8J4v8PiQU+/BXnJEYBBwP8dm5skl8U8u21HwIbSwBJQJgq3GS5
# DATA LElf/igJAZDI/lylfQkpLppFfsdZv5BdIXa3yrYgxYkoEQJtkSWjC8q76PwFbYqb1SU8X8IGtMYHQ9r95G8m/EarNxgM0ZOMQwcr
# DATA CTI2LbQM4fXrxBPO0uuNe3mr3emMsjxnX5YUJY3GbKkF6GpCtqwW6ioHB4OeicTTA4onrHEVELqwI39HBsvctHw7iy3SW+WQQkZx
# DATA tZKz2Cfnym87cIaxDGAqJu4nxEp86d+uXzvWLmdKlcIZ+rFIRHuxoURgnELYfIfpbgOuBeepwx4G84CihjPFOrTW2TbWIXS7JMzi
# DATA oblIGgVTQ33R+6RHsH8oPsuBOUw5/xA9PpMGzq+jSIqXnzwgp1i7Ayo8lTmDC9Ssv+HrZ86GWPmtNYJq/5uUOzUkASAlp1b5o0mb
# DATA lN2HIMAqe/wr+AavHkPAy8nZmRJcV5eXrifn2mkCiuOp5G/+4VLygzO7I+fQ3hulBjvNlt94JVYRqhGYS+eDTfOjhTT7yDt+A+HW
# DATA MIwInJtri1MSqJB0JfGwT7X67lFCmVGeYAJDJ4uQRM3+XDhsPhbqnrWORHsyPh6MuuNTa/6JpdW9Wl1dYbPPYWpmVx+K1JJY9FyM
# DATA cG14J8DkLVgbRp20a4v+jrFL0bErKCL8DSmmc1Jl2CqK1dXV6wuwQAszWo8159RP82DGW9j2mdmT51TlgK0/yT8kP6jfqz3Ier0q
# DATA YUOx5guErV4v6x9ldRen+xXVU7agA2E+c/Un0gPneJ4OM9It1+G0dPtWgW7e3scQCBbcoKfWyzEybuTY+Mpk1E2aq4ur/FLOhx5A
# DATA 3dr3K4vXEmUtOdNb5vyVUfajSYb6hlGXzgXOvDkbDHnoqfgum41yOXH3yVlIeGhOgdbpqyxPSE6oLcu/K7IyUGSUkTfuMZBb4F3f
# DATA z/SwZ2wZONPeljnzO1CwJ/zFx17YInjkroaaXanb9N/6soVmhYKvh6PufXjtfjtjenDtlmfOB267+iQf1WH6RhmzFPXj8UmP38O6
# DATA DyiYx3ySIUvZIvx72EdJHf5Tsz7odFrHIOXApH6veoMl5yrqwat32BwGHEje7x4eJu3eg/ZpHny1hTiOo2xU3Rz0ugenqIDsHowl
# DATA wKj64DjrVw9GgzyXJ041eh//4B+S+kOcAHTir9vn7KDXRQwREMha+4POKWsvFs1RORoND1qsTmARDs7BYu69R6Fi2nvkrukvODrT
# DATA GDjqIjFw8eMIo7h3r1Z64yWLpNDV1Mn6pxh+eT1+gr3zjv+p86mXA4vndWGBjZ4bm+9ebd1e33nvztbbeKfpLra6w/tXWxnaVvPU
# DATA Lnzjzu3vbHwXDcvUdtqB3UlOp+n+qNthVL6sT+QIqliFF8IYW08x+zox0nYVrcGQsl+d2a5//WyMLjE1rrt2BEcFVpx0maqitN8e
# DATA p+dSlQb+OXP96bBsVUYDnyzhB27GKxqvyAPK79Q27mPKKux/p6L8de2wizk8S2UolqOnDbis3rJfZAF0qyoU4Mgx47Cxef9qg5Or
# DATA cZiDsiU95SzJlLpakrhI/gHtbc2OZ54LKPQgsk3QAVU6YsXMonKbIyDUy93w2z0PsGowVN6i6ntWv9o7IpJ8thQrjRtPtiDnbZIf
# DATA 5IjmlLe3p0Y4MqCW9v+mfHvVfIt7OVL0IXKX7R6PwH1H+Z/pXaxJb3yz3UXt7c2DX0pjFct8Bx62M49ZhY8Z141//Qm16ykEQpwD
# DATA O4GxyOx9OVFLR39GZ0ZFC1HKbGeWVI4qKXA5SVuoUwg3IWerml0sGuogZ+wpJQPhGa/K+Xk6W3y19VkFEe1PdIhuEWZfLD2GTm9Y
# DATA lB4DT8034YM8G8nNaVW2Au0s33+ZXNKIxBY5zfLk23V40pAnCfE8W0ojRDIqCDsRP/knpJVCS/zzHwsAFUFUzXKhBVGyjR6lPtav
# DATA puvlguzZ6sOoi6BVK/tDkgxp+UGqAg551F9ZQqepCao6L24llRsp5bbO/ZChaM+92+giN5IYGcMkuiaIz5266BbJT/ODcQi0LI+D
# DATA KyTiusklC/00TQOUyZyi1MNE5iqnhZQO3GjRk8UL6IX9cY/I9z0KdLtXq12+V1PynJBe8pMindJ4pDDwkUoupjENcuiaJd1Rvlnl
# DATA aceLT5CshGRA0qMPvcspT5yfeFj7oitEIDvjUXCUdH8VM2Bt69CdzJpNPAIY7hhQ7rhiPTiyIRNydk6QQ6ofuQV7SMsub2KOy12l
# DATA U3EuQfUcFnEx/Epds0VfHz1oTa8gPJOqPOJhjWnb68q/nSxGMgf7fTAfBr2DCuIze4Gz/nvTn8IYPHWdxngjnp5dM7Hoq4sGtqWK
# DATA rnnKZ/aMWl/6Qw1rUBuSHdH1Ok3ZloaQRudM3QuOEKA+MTJA0H6MpyYIDzWsRrKIriLWQOHJ+YLjFB1h6sWRWrUz41oPvST1icVg
# DATA gggztRDZt/HGojuKOSlM9gzb6hEZAMh6RMpR4KI+YlsTQQYSgou6yWMkK8x9s2vuaZxO1bGFojsntnrhoCueNBhI0WUrfHW6oKXd
# DATA l/AKcaYr/l2pgAkRbo+IrhX8FrKPNfbndW4LPeppayxr63TcdEDtMxaMG156bo5E8Vgmx+E+FNkxsUuve3Q8VqJBRa6rFqq3mhIM
# DATA T8578Jwc+PC7OvYAAzPYRY4AH1ThbHwgjnV1fivASjIV2IHBZDycjEvt0dEEQwbsQPDAj0ACkDgcT37URpO++RoBzoYwyqzF9YqV
# DATA EVW96k9xKVi6Yrkq+wZgq/odLr/+cIgZw2fwZuZUoVX25y7HzAcNRSTdXXQ4cSHyZEy0Umgn/wbbU4lxpM183IFx1lBROCyVF/QC
# DATA 8R4okZx92MYIaeSigsSt1lZJ6okuDX9DcZ/3dTE/p4wxHmHLbdHQTEMgf9bErTwco4YmYu8md5TCT4YDTR32UbGKgk+l2kUakbZ7
# DATA DDwp1045qlGKcISU/vHHbMN/9uS6GhlzfU7+TCPKPmiPOqwfkh6r1s07deBhQckAbvmNy3nbTbtDcu79If2X9BJUnGIBjwcP7OEo
# DATA zz5d3y79RRPBfyHl45eUJmWivP862X1xsrQeUu4zqH6CQIS5OATqXw6OBFdaqJ6zJ69os8gguCpLIeB13LI26qVt8rtdGsaev4mL
# DATA s8vWGn9TxXxIS1cwpZWu78UFu98ndDd/TB4a/4i83fOPogNTmoI5t3JRhwp2atgJmPYp3bDWXPtTlPnAjNowM6/x1rD2NCvcWEQL
# DATA x9A+QDrdgm95AMtp8YxurVUpj+qHz39KqL8f+wqOfsbaPpIWayEt0Y01l40A9llyk64zq8/zHdpEfOwriXjz0TTAMeTrMbXgvfA8
# DATA VtFBrI38a3p2Vtsmq1NN3P3OzxENrLR8rYIM6mI5CE3yI+btRiQ0OWgPjvxozPVWkpUVFMRtImbl8lL7/Qf33yjd61wu36vZ/0Bt
# DATA QmFkwGF+Ca4LM9y4Gdzoee0INs0QuSX07ZK5KlrlKuWTZt2hv7yyTutoisuS5WuX0ZdJgUkt11ZWakuXjXLe4l1i95J4/zuE1P7E
# DATA ulqc4QrTwxrB4dUxnsCctd2kJS/evtJ9/VFwIq8nt9d2ZM/9Fvc5qgTIe4s5APilWDJiuqZsz0hnD4HZeQDXSlXld2Ia3T+UIcTP
# DATA bfFw1IeJ1BdoGz9XQ4CHT1xFyBMNX36hQycOYlGkqSnKav0t3nP6sjQHSHhq/LOXR87qbbRvnyMGPWm10E01t0CnRAtNDURtPrGr
# DATA Otp6t5+jr2jKOR/girahHDT4iqvZL8h2UmQ8ElvzHIajm2w4mmEuWifpD3eEa/GZbSzSX/p2prDoxlSD0EUysMiPF6hGLRNVU7DH
# DATA /r9sUJrCyRSaBBwTD/urPqE4vcd4dKn4U7yxNRzHCwArX0+c6i3CoG0PKu0FA9UjPqESgP2McjjFJvdnPKsZTYkAWmCUEBpSRDAH
# DATA tnwyHuDs8R07ODxMCwzNRAqR4/uSPEXgCu2rWYCvKLSRqOEnyIdgeOPHNub8Z+TkFolU9GCEYuDCEuLiZJauJJemJ9/a3StbsT40
# DATA ZrwccICNUPKazyVAXBt8jO5oNGxEYxH/7gX6ob2SI9UpNcENO8tBxGVcqxF04GoleTs7ZSdyjCUg3x/HvdFMYj+NxcmGTaJTdynj
# DATA Kl0LTMYthp8IjLWRrX8Km+xTMjPombyeFCOdx08UI7vqNJk85+2c41S+kT6mNuB9f1yS5pBpT9bg/DSmw+GxgdmzSz7/GTrMchjP
# DATA KSlDoIvBLor7pDBJOQTydlyKAY1qU7pGWtMhJqmOdmmmK4uLi2x2f3ja1MhLFOPHXu5U2oe6KMBp8x6TIz60sEQt0FkA0t8iBATl
# DATA b88BwfopnwR6SM63FICZamfs1H7H1a+urqin3f7+YNLvyItr/OaS/Ynv7a9jGeMu/91DryuGzNpdsuMX46GZuH8fy86QEDpDfd3Q
# DATA MjsU02nfcd4vuVlfGdKHzENOd19qzujcr8mbiGLUOfeD5YNMWndMC+G5Jc95NfimfMw6MXuozmL8OYca9cf+poZSCLjk9tmLfdVW
# DATA Auv4RVassEuRSEWTnekzSp/2hLUqf5bumq5ptJpdikOJJWqSGCj//EZObpgVBzM6cROc0mkl6nYvsSnPf5asbW5UnPV5iugYjGr6
# DATA KPneqH1qgBu+kkROEpRCsA0WNOn0UxhFVyjIAjdnCI3IpCZ/gSVa6/3oHEx78RMd9Bzpf3i0ri1O7a3pLBScp2MFMQ9zbjTe8IUb
# DATA T4+MUy1YiCuzY5j+wpNfS579s59syfEdk7gO3Kn6ONasbF/uXRlJ8+0jAqvcK9QqZloDoa+1dvOdjdsu7st89M7kb4kw+AYcO8B5
# DATA 8PCui/G2i4FzeoOjI9ZJnFm+yaifYAhllGmGCvv2DGSIh1V0A8dCK4sE/4KPqCg8upKKjzXqBQcq1TnQsBF6SKWTfg+lw3w8GA6z
# DATA DmlXuHlMPcp/BQhMhS7KKr+CIFJ2bCjh86CaSa970hWH6f5A+nuW5oND7NnS4uq1K69ehQ4dt0cd8+D8/Hw+hGiQL5SzEw9duMCm
# DATA 8IJZ/z5jzxPitlnSeoKxsvfT8l5Uv0vhnM1dJ95NAosaxEnGP7s/6E1OMGOAoG9WOQCaXevRmd6AcjKqf96owyrXYRR1eVBQcyfD
# DATA ALy8Neg3bdDIzr54ovc7BI5HaeUlC+0xHNDx8Wl67uBJMhjo7I/Oo93g1wfHGbCWZ+kYdhiiL6c33rlZ3X5r/dYtUoJPRr2kephv
# DATA U3RHo15Hv/8eMuU4dUt1roNybpBNAOaEfN0XSeEnFmTa1DlDYY5HXUJ5vsoc6GjcGmaj7qDDZyG3gTFDmhKgUiLG0hAD/hi7MNUE
# DATA xLJBIRYJQkDFt5YGgGssvVZDlv8FNxl7dhyfUHxHM72ytHyyz7UpiD+Y452/w2He3bmB62j2l+qhidqw0F+nNDfPAg6PWt0cle6n
# DATA SfVu8sorZw6O3nlS7TgPb755Hizmyqy1XF48LzsRennBXPOJkYPTeK22XFuutnvDbj/7GwYCaLSzxdX2lcXllexa56BzcHi1nWWv
# DATA rl5ZXT5or1zLlrIrQE9e2293rl27lr26v3y4/9prB8sry/tX21dX9peX0FQ277ktmlixxljfk01JjD9w7PAv/sWRtGhaYQgvfgq0
# DATA /CQ7gT1THVJEEb/L4EiOtREJg3S4X/jb65r8Q3E6fnE4LXRhvPrqq/wKqRv+tVg4oOJtYqCFqwc9Arqt5nP0Z4iXzZ+2SywEcosE
# DATA QimYUofEEVFUByRK/OhfR+Meivme5679nhm4YgjF4i8pxlZFsfsvAuezyKdNxVKgY1TwGiGFry1WMDT2vBDRWfGGtuDAxnF2fv1C
# DATA 2CeN9xYTG+ih5u8Y0s3hv54yr5hG8X7zXRvhOHDW34vTgnCNwt3LXEvz7NIl/nZX8TG09wrDBhqxmIHIFTiF0tvfK6qPnOEh5xBy
# DATA 3sfOXYzlCFYYuY+l6LGNMwgvdtFPP/0kzRByXRqnHulhhkbsl+X6N+PBvtdVSJHwAS+Xa4gwVxo1X1e+UtnD7rg0qg3ef2OxsVQu
# DATA 1w7IJl4qeyXgVRH9cqjMlVlUZmk5wlgsu4yF3BBIe/CIY+4oL7euIjgWgTTUWjN3555D2kN2wmV9ZKPgrPDbglPBbxvLtaWl2mty
# DATA NQZcxHfv3Fx/8+53cWAnk964i3Z1hAlZRK5Cdl56DQPQsbdAPhqsVFR/1ied4TS2Is4FB2fkBnaVM8QQ7h65MFL/6/oVgvFVZEaq
# DATA OKmNOv7XPBOfzDr/a1sjrMZVIq8zqyLK+OVV42cB0wGSZxyoZbKeJHbmMPUnrjU3iHnj+C/LiRnTlDBEilrCyKqzTn53z3IHofQc
# DATA 1imOJA12CtGRnFsmsgOTmineWi/Owwov3XT4aK2JMZK9jLEyZXMA86C2RTQSOa0kwTcgvObOR4Ojej4Z4uoQkn6syyHlRntUHedB
# DATA cV+xbgjZK/j6YDDKdIqG2Oe4jm6pvThrQ8pQXMPYPtoLlF2+9pTuAobtsd6XQylI7ds9Be4SjIyg+IqXZNzL8awWXfAWmFER5aK3
# DATA jaXayhIQL0O6YvtzYRrbHQNbnbbTGJOIPasNHWJYAfJX69TF744KEUWaTvpecO4uWuvsI3LBCh88eKAqjOErYB/3IjERvpI1EogW
# DATA 3QeRXVcM8erDiGlaatf4ooT7/M+RJcv0dXaerCBRVrgtIznVkYf0UmnhL79qP1UWZT6K5MniSRQeThA6GzYd8SsmZYouaOPwRLOO
# DATA sHVZsp88POW5eHgadpfzbzUSZSxJBw/6WcfqKblTqMUqz6kMFMcCm2u+O+rlYYqhqQD4FxIL7aShZ07LmxR2LC4P7hsee8DcTzu8
# DATA TgU7CJByFyF2eR9O4M8a/me1VC57EVnRZObq8E2VwsoRrsMZrw1w23QtGWzuUuC1TdZ+OwaxMhfZYIOYV8oxk80w8DRiw8Vib0Gp
# DATA LSlEW8BxhnPvTzbATrfGOKZYZR4rFzbvwvJi+zFbTCxXh51kTmf1sNMdIQpPycSJyOekbkEpJkcgzhKnQ8Sz+Lfv7bScjBf4Y2v9
# DATA 5gb/RWke7EQN+LfKv5CWySlJwrjP3GQYUO7mxtb6jR31K0hmUYllo8CHJisO/HKS2Lg5mBT4CSrROq2IFoadky7oSUYpC0xBKz1o
# DATA 4GKlXW/IESfSAWBmSPeCDLSkbeijy2qv+/cZwvG2OwuhmxWbi5vmI3Sz6ZSmASMTF66ij9s9PwGBdFc3rYzTMCXcGNFmPZopqJwF
# DATA cyCufagUaAGrgfJ0y8uX5CZBzFW+40bMXw5t3VHaJOkGIxPdnLkLrHgA6YSbV68RuvC+SP5EywH6QjkUlan/Al6yvq+czh6mAmGj
# DATA gBvRYNgDoHGUu6Igh5pKre5jc0xNqjZ37ixEZMMYPz/VT8VLsHOuD7GToD3gMs5sGnK+UIwqoNJlRUP0u7MoLF8MKmmXnkFDEtW4
# DATA uCS3Cuumi3LuDyemz3b0VlHYIZU0icteaiZTL+pCtiFI/GhddmEHsR+R0uULwhSwllknFjfBA7/kWIQ/SizCl+RK/GE08pmCD2ns
# DATA KJokOvBQuRefUI4Ge8ftZ7DyQG/bh2PkJ9u93uBB6ISnAKBjJMSGyRr0OiiGPvC2NTdSdpRrJWpRezRMa8GGtuXVzR5IGuBg9R28
# DATA 6lhlgUvE/6VdR2EyBYV2jqluJJHG7dxJuMlhPhoLc5+Z4IjN2OTzzlkkc19sEyI0Rk8QEF5q6kmOn8E/dfKcmFiSYMkZnJM6HQB7
# DATA DqxB1intlk54pdFpGcO55ef2YDI6sB/czDDYgui59XTrvVTSglNkm2SofYeaAwpKLuNq47IcndP+beke8R9mB8tva/PiXI4GPcyB
# DATA mu53+x3RdRFLMshrstDSn/V3bq/duLu909q6c4doOLkxaF0E9Na4yJA6hCvHIaVkJdRFq+qVeKlbLlTcH7nozMjES4jfEvaAGqcN
# DATA AaCeKWhy+YCr/1ZyB2PbxscZ/N8ow3tCObUMe+0+iKKiGpAWT9qnyX6GCJBZp5as389AYFfJMqVCKkkB8u39bo8QSiR7HufB4vNO
# DATA ii24M8h+iNSWwL3GA6FpXQxPWlAZR9k9iNfoT81JrLLUS72YU8a4YanG6DCG9G5qqnKKy4Ch40qQ0G6mPiQEuqS1mqoCTOlI8U24
# DATA 98zTlT07lml+EsBfL++p/UMyBkgWO+stllnubG2sb89ZX07HVPmBcdVLnmJslPXg2N6nDNRU3JyAmnrXGg/4QKn86qYMcerBh928
# DATA Nde3LnPvZKiTXuHaoo+pekAJNXO69Jc5hNwNuL5nTKVVUrjRgajutquHCEB9trKM0ddubQiAIHU5j5eIfYuvwK5aqL1wLcJTTL/0
# DATA vrV2ERP6gA7EyDsauRE7jUDYyfhdCL3iWvhu8/F9R+yfKNe/CZsV1oIMijfaw7VOR/66ORoQAsDmqHu/28vQTW7PuUI9DsVwe+R1
# DATA H9blHSagM/ZFo/jtRnJGeVLaw3JtMhxmI9p8OHUY39F9CDWvbbZU0vH2kFrzRCDMOBEQGp0rGe4aF6AMFwF7wxeO9Av/MZcN/bKu
# DATA mkhiYTVixRdJRU1dffIBsPzGxnQ+PyWwm6CpLG6jeuE2oH4e5sy5gx1qUfLiglH/5JA/MRU0NLeMDHL8lBkc3ALDQYOMCyjUiw0h
# DATA jVi/MDWpZSWLFgztXA28/q3fFqIt3LWcZouIS6hCsMJ8FKjN3E65Eg+v3+tMariLrWr8emrt/sFxJBsixrc42ZCSebKvPf9EslWy
# DATA qzH51rhhCaLaKF1QEVGeU+eAVyG24AAaCeygEvSpkZnjRTyQj2D3YaTFp1Y0iPKmDsAon6qHOANfg/xnk1bNmXrjtplaQck56LVZ
# DATA cRDRUJClg79UpiX7U0tUKXUMax2quChXul2CiAQC11gPcbOM26MjznTKf9kqV6tobcQgOGmd7Wt1Wrf5/Ce466YqqwVpXSo81L0o
# DATA 5nAsnZioaqCof01KJc3EyS3uyCIByJCeV/64PEP7pPhqvKcfjkt8k7vso15pN5pROGsC76RVoQcCdkNtM36C9MMFpdOcm7QvO1/E
# DATA LkemtQsQiA6jMvC2EtQU+q4R5w1L9tkym1EdVS7nnl7BApZXnr1TJ1lzE77zJ84zJUVOSw9cVN92ZCpKsbl4yfuQJVnyQ+QZsBQW
# DATA sa3u1EmQHuIEy2KfUss7bYDcy0HDcZDjQiVTQYTq74Xpi1AlTc34NpW9tBCIOGqPNgpgcoPNas5JZNuWi/HyLOVq5DTizmTGWdW1
# DATA Fz/jU+cNnT2ffwjX1mOVyAxZY44f+4ow2P2J4itByD5daZTcSHhp+D+ePq9rZZPGoZnYJu9SGpcysA7bqFk7ziSVLe4iUiHra4Ns
# DATA 9PL3brrRIU/PqZZ6yszKz/HPMln8h+wLuCseeoa0VjRbHiewoWL5YIDZCEl4342QuSkXHm4mRYubNp1zFz96+RSURsdzdQM53kOq
# DATA lzPotiZvgj2Hk2GNtOBCttFCnXtZWZ7PmKw0EqVrUjSZ10UoIvpt8h5qyIgt0o5bYVet3J6pWFek1s/UYVV97qA2Yl3AlMLZzhFN
# DATA t5Nt4z7caY82+ocDvOHQNa4mvy18xRbZqTMQQyWDbQkNxpUE83mC/GvDLQ7GbVSuQUcoU66UgN61TDILVUtr/3RMM7aIS4dV1jBG
# DATA xIUrl4fJ68nS4vLqpUvLtC+oGXh0NbmknsdIAI5RdFzSE5PkF22DWScn9VjePswSCuGyczPxF7XCnmN6TOyIwTnERDCYc+Rh4QTR
# DATA gML5VAV9ho28/IAymIp1Sa/Ro/6kN+gffTMNq8qLGs+H7VGeFbYtidapUMLZUOB2Yfs0yO+kPCYdp1muk+7RSPFkLEaRV8/B2JKk
# DATA WtIS+vRl7ZOKPgq4Oi1azuay3iAraNDAdCz8YmkR/id9fPnll9/EiUk48Q3rXnuDo+4B7DLaLCz9Jg9GXYJY6vbHA9o4BNiAEBL3
# DATA sdPQjawGlS043CYJXvZVqw7JAdHKZrK4oPOKqjM4gFNewr8G+z9squGxp+Dog5RG2oUz2vQPMUGDyLR46stMJVwNXjONw75cbiZL
# DATA Llpqm1M/s0aQqqiRDM46L18JwbW8bk80Htfwa5BS2/sgx07GGYuqaa2WUjbYdpD90uygu306qP3wVBOAKMI4YcPcjTSKciy96OYs
# DATA JCvGRD9m1LZETxg8ks1dntIrvYn7MYKD9YS9kfo5ZzOjgduPXrd2cVLlPVPUA4vMBVRNH6SEAmvdbjhSn7ptMc8gzmfpEitPY9No
# DATA C26e9jYqKE0lyVl+0B4iBYCt1olKY+6UyeJFTc3WFE6DR7/b10y84dSG7VMETfMokfQyAgVmT4KbYH5xERFSkEfNBQMlkm5+plaP
# DATA 6QScSWtQRctX4+b+lH7gdXs8GXd7mPHg/dYkbx9lajVrh2g/+razQy8nV1eLrl8LnQpOx+Fh9wBzfWFqvPeJyAKbdcKw196Btul+
# DATA VP5Ut7JcB3ReuVfhaPgbyRxwgQ2pMpvDlydw/g0Yrvrft5L1hwe9SU6FMRE1HqDhKLuPM510Juytos5+zl5VyImqC4TdshYiya2x
# DATA yxVnZekuSB/up0TcGdCvMXUzHhzDBijR+ltngrz9/jpZHCwtLbEpZXFwdTGSyIANd8zaF209k/xbl46ft/0eJsW1rEVtkBG7aKGR
# DATA zyrJ1StXVq4W5HIWekO1FKdoLlzJBzBj49Gkj6vRKchRzTNaw6XJStRQvJyZlmqTjEwFZaW+Q9gfx6XI67x2mJ/2D0qqHExif6BA
# DATA PzVIFNxg2hFkeBrjeiz9sdo2Du2Fv9mT3EJuRWuN8RpDtxMUQuWgoPhEKV+r4nEexUrfpP2IlaPpHPG+m/bbjc11ep6NRv5z4X66
# DATA J4QVgSbpNpqVCB59VFrCkE5V/P1ur2cVr2nwVO3dys9JMpRJJjwwKKINhI4vYgAEP4WfdOHMK46exHIrXKd/8OjDLsMtOBn56ijp
# DATA kryMAdHTUK1t4kGpU+Jz63Wn2z7qD+CoH+QMTKoKQ1N8uJaurlxbLdc6GaVITyfjw+o1jHzCruTAPnJy3zTaIlbit6hDDlS5B+3u
# DATA uKQg8Jct+iG0EuO1bgwmPeasDkHwZVYZiQXxePYYjL7Re+NkGaJpDPyKkG/jJueEu0tvtPskdMCl0zulg2XdPde1s4N1RICoU5R7
# DATA R4HUUV9CaUlvdNQ69TKgNpv8QE6K8nrGsAFrlKJ7w0Z79malzX2AujZ7b1jo/sMB7pr43Vaws+xXwRqK/3G/PcyPB/ahIC0p9H/S
# DATA b7oJEzifBhdqFtAoG3ht7KkyfOOEeJisJYLforbFSft9kBf5wkTgGMoBz6zbPswbRrfSdvjRBNglqOsg6w7RfUbqOxgcZ6QsVGOr
# DATA JVswdwT69H6WDZlVjqx8r30K/wUyPJhQKhUeCQPmkoIZk0bYxNWA6aqBKt3d3l6FXYqFCZs3v4Q6XKZTDrav7owQC43eK35Flvpt
# DATA oyNwtH7PEtuNWHTlONW2SW5r0u8TDxQYz/5dQ5prdPOvUJVaqH7+2rETCpaSpY6ldDGie/2kCKGIB2F7jntGUdHBWoVJGbqnbYX4
# DATA E+UWSdHMAh89FDbauHW9ZOtyRXv/Yk4kWL1n+7YwBb8gjAEFshW1snpz/Giagj81MxGRCbQUYDmj2SnTik6qy2fAFOMHu0oXCbuc
# DATA ppwfumpxlyWf6q1kFL84+aKQLXCr4fr2ot4EhbP6R8rv8PM5ps/ocYJJtJzDcZo6km3WIprOOQt4NFdJjTUUZmz5liC5p7kRmfud
# DATA IYjpJFGhQDHp5sdEB5P2fo7UrpcdtSllMwbZuJWZ7UwXGrNWdYRPwcsU/iQpTViWvJbczjAvd/6AfHmIWoKwjy4evrw15dbXdnka
# DATA KHMallEt9rrQi/Vfw5w1jlH+aXRxLZvOdXaGQsDOr8heJnC1lHSXIKU/nIF0H9fgqVNEyij0pVL6yEuyh0ZHvcF+Kb2Ulr0di7o8
# DATA 5LAwD0AP16wUCLMqrYBDsnDeSuqNdvtwMxCUp03k1HwhhKb9x+T5P5J3xB/QGeJxOK9PY4dmikpRazVw0LDWnPfbGqGo4FhCLdIw
# DATA kvrWNgVYit7CAf9mipmPd8Tj5z97/lNlJow5vtAeo01BztIuQfYmgAbkyeLBYqlZmCqdo2eR9imI0dgp1JtMtw6ZJoP/LH+mcoU4
# DATA S8tReZQpANdRpiEBJBlXjW4Uxz6ooo6RV4l+45wZ5ulQlsKDI+jpVvAaKle6g0mO/bIeAyVDtcppcKKINUSOoWRqtn0S+H1cR8zv
# DATA 5nS948ItyWDFv6TL8IgNk67SrnuU5WOvLIN8RUoX5AlSrMXV1XMSKLDK6QfduwkJTl/RPYLFZABMTrwL5PVL9hpFy/enQlg1Vu4v
# DATA Ef4y2O7oJGhNBgVSUrw9IePV4V394ahNoF+Rx1WVKOqcZUK1ajw/nKGYNu7+pN/pIR7j3K6Rdq9emr3166gS4SktnNF/9qbliZqU
# DATA rznvCLOzT1Wm6cecaM26pdCFg3wJcEJdPu/ZI0pBgNX8hJ6pZbDwRxHwkyp6jE5pJpm8pD147CY+cToY32DqhMpWsugwnBr8q8Vb
# DATA 1CvH7PHUqfrXuVLMOXPzK52tBQZN6RvghdBfuYzsTagzsA3ymg4l69u5PlGsJH0c8GnEkXQxsa2lmEZX5WQ4eIBy3yDPMW4MWauD
# DATA 9ojNEv3sgVUZCwmW02WyOdnvAQtGLM+D4wG0oMRNZTps908T0b1g1EHN0uhwLV2GXLYQ35H1xUQKtHFtxoK4esNMBPeK5QJhfyZR
# DATA OlaDlIevKe7VFNXXIM0m/Sm+86i7wDRPGZsMGr4FgkKZSMsF00+6QWyvgr/utLZu3rl96/vJB/xLce76we0737lz69ad99wtOY4R
# DATA X602NU16mYt9JYr1Jeu07C9Z30E63xZI+iA9l+TSEUT+RiBJ/knhQWIwH/YGpyccSVoUBe19c9IevU+Cf7qlKk7+nw9/TYyISmxv
# DATA fPrxrCl2DQ7Yvb6AKgnskQpJNhKflXa02GlWpx91Tco6wbad3VQ1xY4w7mqoeHBK2G3uSD+xA75WzmXECeEDn2jxbg397/gepsnl
# DATA 2PBCdLu81u4wHhAfEHOILNM0p5s261anQiZzScl5JyBSsfRfYauxLwU1GRM+kV8VLT7srGf/Qq5nuNqcauJjdkELQ4ix8P+AHYC4
# DATA 0T9R0o11u6jv7Pb97G+EbSLZw8SLroG5F3bThL4OCJLdDYX9srcXqxWuAzc9OdxWX5N/3idWwOH0xpiM6Qkt7znpHvVzKwye5vMy
# DATA 2kISO/QL5Rni3Fkd9RWprWTAVX2Onlz38PnpIsL1UlKiOoeUFpmSkeG1XxMritU6zgB9SCdY/BIR5N662WqJSgpAtySU+pKyUn7I
# DATA Ch+FXvkobBdRLp8AAc+Taq8dgCSJq/sfoeCnyCVA4/IJjaWSGH9JSnGCnaNEJxgcSlCXEkL0mLYTzsKTRGWTe/a0FjaY8l40+Ov6
# DATA G5SpnkqlnJPukdnR7K+IZ0LhCZbDsfyflFbmKwJu/5kXf0BesFBlWCEDqYW1YSef8Lb0Yxlgc4b1jLIjEHdQfogPmk8rVkG+tged
# DATA 6KGDhwmrjxVSQTKkGCuyNQqtx6M1gRWtGlCg+MHfi8RyGSTCSgS6UyM2VoftPH8wGHVq44cE5GhBh1UUyleFgbkqMosVEebwD8TX
# DATA cuO+XOLGPj+hiKhPh4bJcoLhAyJJ9VhBD8x0Cb8hRvuyG8KNFF01zOJroSLFy8KYoSau2z9qigmt7LihEmH2dSucSoj0DCAd2FnQ
# DATA 8YB/Z+PW+jbOcMDsmuFal0vEOkJGdzJTu0NmY63Mhnut6EZxnYAdIO+eEk06+cveU4J4t9/JHs64c57/rIJU58eJcUnXZIsSb8QI
# DATA eZru2QlMZQ/T9mSkCwW26liEQMzoGHdcc+DQndrUgumaPGUCRYPi15YIo6yF5oVefM9ySM1kHIdDigv+xBOZaKqQoDs94VU0VThs
# DATA XRHqFZx1mOdHBC/8yOHdzKYgZqag3rK7yIV5XOk6VXc51czMmJPVxbRhQQup+5wD8Pd8Pmx274p5onBCcTr+zd1FeKXNPRMC4ump
# DATA 4Y7Is9sbnE0O3ynwOiIKcpTN6vFv+HqmPf9PEaDphjAyR9lce2L6vrAQrb2JCRqYd3P4GyRoIrJXuDGP4zMnXU6wYdeCu7MeQLzA
# DATA 1VwToVZOdXm3sbLs3iwzz3AYk8XrHz3OssC8IyZ9BZDQSWdVam2AYBwXWO559nt8WXmnx+qc66ibURcecmuIFrhznXhXm4f7I2uw
# DATA /LviE0nU9CFpp2hoCX30ROUDfPY05BlVK98Oa3y9zkYtwTSuXqoLG437lAJ8XN4ymoPw2dMKaqO07o6/evrsc9bss9T0JKqVCzuL
# DATA jJDMx+/m4EcZj1t2vxLipzGenGybED30tD/iRnAqP5WSf9BxqE5+n5DN/Y0lcDwRCeYx9O0zypuFA+d0SSJCkCRiZkkEQmXDB7Zf
# DATA aTej2jtgExT4wPMfK1lIbO+kNtR8ipWXU3gYRSvi3AttTMO9sCqH8NHk1JLD9oicRY/o79ra6GiCTW3SG60JghPbbLWAB2+1ytaX
# DATA KKK32vJJKR0Ms5EKMzo4HqBepCn4rIjRSLwwKgsHkgxjPGr3c0zoTBChyONUhd2mb+y/GUAUflEggUqu3h4RW00uI1UJWK/a0GQM
# DATA vk7AVvj3EcOvM3FLKc1QflzloyRZ2ruHp9YDh2QhTGjwUJI/BM+l89y1yfBIZfdFROLuuGqlhsfETKhVtx4p8PiqlYIajVWW1wQ1
# DATA KKpT77FyxbJ9LEbiyqNr4unGhqrSAXuyCl5L5+Mv1Tj4rTMZY0Qo1WtpQHHMuqvsyqxiVM4Q0V1Wrap43etFBVRAZWEB5YI0tRkj
# DATA M9rb2ePFi9uwYCSntaLx/Yo7e0L4q4XveeGL38vG4uxgU/uCyS/yKTWNxMEJgyBHR3kTlepTxwY7bVrHODzVrEZhSetMV51o7YLy
# DATA 5tyItayZzugp7UL4rEr4K/Bhm6xqzZQ2dYszcU9tkmCoB396HQgoWz1hVBmz7YoSr+5ZQ8y9LIgzW5HMP7oCzPJQvAj0nWDxBp9S
# DATA 2tk5m1VouS86Q3iZVBXg7wtUwjTb3RyFo/YHSvneppOnyKUx5zZ0PuVzP18vXd466PLS4kwiRNer2W8qJXJKSiFJ16Rr5LezV+pC
# DATA M40ptYrfomnNCJ7isy9l6R8snRu0F/xV0xyJAQzlq6bA/YI+ssBjTVSzxhvx8thbn6kgZbGP0UPEOsSoPUpPX/aUU9Zn2pzmo5dT
# DATA UxvYZcSM3ly7vX6rtbH57tXW7fWd9+5sva0gm/zA61iyeUFGEeJosGOi3bI8S8peDnBKGJ5kmF4ud1hplqJKKUHbkL6b/MEsDFd7
# DATA OAwPTyZ7pR1/gt5jCmk8vogWO2kWEd20WxoMPC/5izm9SmE6Gu48KHOnX1clCdZ8jh5bTE8j3FpBjX4ukDjcjd81f70to1p7v0fK
# DATA OkSWmA8TjJDHDPwVkIK1W7dcrDDHoKnyKJJozEgg9uuhgT4jd3wffl0fF5wy7q/JDC39j2ZEctAFnE5oXHszimh6Es4B2UEwMEoC
# DATA iaObNsoOo7kJQsN8s4muFrHcknNSA3cRnbmTM3kKO4JiQKQUn67+IJ2+OW0JyEwvP2jhy4wjM2oGM2Nqfb6YcqHNLnAeRUBgwie2
# DATA gO/h7+VBWYit18U5p9YqovxQsQPThxkTvaw7JRIeckGiMVWIsxQBUsyOKVHF3GFfZBFdqdVKr5tDY+OWvGjJlZzHLsGQatIP+cTc
# DATA jrOTiJma1HJrciEPeK+XyvMMKqYlsPZoIZ791CGafXixi8dTBthnBV+05IVzI09Z1KI5nt4JX/9gW5eYo3a6cRE6EFEU+DRG+aAU
# DATA HWCbJDDbRbgiUt18O4+eSHPat1ZwGll/XvHsVobOmM9M9I/7qWzFMAGl6QjJ1eUIARMJuBXbQDaWtkMyAvf5aUOrJLNG4DkEs1N0
# DATA tz+cjB0cHfJAahjjK4qh7IzbcPwe6WWcp+QIOUNcp1Bfigmx8vkVbbNpCisnvwaVmmsHzXVkpzYnp3e+7eqLHLOOaaF6LTy33AEH
# DATA Rp2KWt2gxahYR1D6NcO+j1iGMybK1aVaa0HPW/z8QiRFq44b03aPKlWaxS1YqbyiZFQlxcDNPWOsgb52eg+ldEtKT+tpSEPoh3w5
# DATA o1tGv+5zYRXMFEK4TKpIbGtedAYloaTfZ31d0091WaudH6TUmkobolJyRHq/Hs90hQIQDPx63BEPeX9tTbSatbG19+YTlguvRW3l
# DATA mLpF+ORCsdK0k6n5Xk7Wxj8YZj6cW1REzdgvoeKq4UsZ2rYUJlCLN+l0sXyRDijLypx9UFm4/9zdmLlWTlszl0wTzzl0BjObJqYf
# DATA myx2ueZ4UJ1cR/MrVi61qX2QzH1mDWYxbJL/Kj81yATwd429yfooP5QWrVwSLaKvrZZ1xiS2uBzUqfOtueikdU6EOcXVwQrvmQek
# DATA GcOyvyCXTkpkHkbt6Y7UxBGCfpSGFZVr1dls+jPTVQ6SdTGGrlvvdTDclSsRRaTKbYo/SyEFcDPraeobS2dn7AgmZ8Asicx8pNPe
# DATA Nb0G1PNK4uTms4o5z8uBHmhWXj8QeynnD5V7kO2jHbw09G8OmE7HQdO+PIo2PduXw/tSXTT0vjQXA6EzjtqX41SCzekxrSlwChYR
# DATA tfAKjb2wm6HbRScbqDDkrG60P7DfRfZOdJ/ZD+2EjZVImsTi/RIu/OxN82e4y90q1hEcbxPDxjlX6Ixq5uBXrr8Yt6B8HKzoiGnJ
# DATA kZpuzg9VpyA9IYB5XK6MJK2cZhChQph6b94UfDauAX03NYsT5yufKgfPtnTEIO9iWe6gsVhCu+I8XE0Zcxxja8by0Je2mBgkLgtY
# DATA 7rmZcaU61/bnKuUnmpEDelqHA7PPs9+YaAdycf4jxcp+jC7NT6dnUAnSAej7dJZknzaCDS0pz2KXbfwmiX0QTYeuvkLC1aCMTSXD
# DATA LYWlmMDrFM8t9Lsv2a/KMQtHI+kOYW3QelbrDrUUqDWiSHC6QPgszJGiSSIc4yCNaGAWUlXvFcCUS6JSTNgUZmkqCiDzmXGgkvfZ
# DATA OnQftVIcVDYNg55rsILPilUf5K91AZutl4hZ2Y4bnoI0ZRN7w7qhz8MlE6+XYqolFEjKrQUSp1XJbOlxYQHabdFWarVo+K0WbtJW
# DATA SybAifpkbz47h2sI54Woa4TG1ZjGpKsz/m/PfwqH91OOnCpwDZ0ZR0TNAWVC3r6J7D9DlVhgaQQ9tn2aj7OT9YfdcWnJGUTJ5J+t
# DATA JG9np/IXJhmQP3WmWsJ5+tvtO7dvEpCbn7P2W8kGqTIpaVu3f9CbdBSOJmViyxtJn3BbaPzJKPshw1ZxJCcFdU96vQQbqH3D01dL
# DATA nv27ifd+/nMGfRIQHh12VnFxoH7G8fIWXeYINDdd4fOfIV7hhVbjr/5/9T84XPs9vGrh9NSGp99IG4i0cnV1lf6F//n/Ll5dWdF/
# DATA 0/OlpcWl1b9KFv8SEzDBoCxo/q/+1/zfyy+/jOcHiCI7YahwcQrPVtkeWTfdRSDaUdbL2jlC5zEqwVJtufbacm1hYecY4z7sgpTw
# DATA Nxkfw/VAEKUSVEjA0t0jTHJznPWGFLt4TJnB72f4djA5Ol6gQlqeTnZubFYZmfswayPyHXHtiKtg+ojGBXx6DLwk9C7DaCT0N+jU
# DATA oG/ZiCAbOnCT7uMNiuiN/YF2Ijmw7waCAX+YHUwYTQbRGJEFZWTcBURnn3UTBWQj3Zk1nmO4i+xOp38hQuPEdB78MP8POP+vXr2y
# DATA 5J//5cWV/zr/f4n/pZM8E746vb6wAAchHydnyeaom5+0b/S6pMXhX8k5BcHRsS6lfzOkh/UDKpOWr8u3P3wwtoshF/Ig22dLXFm3
# DATA sH3jzial27tDqV0JHfzvs9Iup8rL6eQ0VI4JP4YgbyCQKPCkEsijMuwFcVTyPm9IfENxAeTwoZo97OHhpM9wT6NskuPtWBoNHpQl
# DATA MaDgtcKT5K//Gv+pSd5EB1/DbogipVIobdSd+BkImDBBa2P6tI+s1AcfJM6L1ym19k3k1Mvl4Pv8AGSBvAZ09QgBK6ASnlP15IMP
# DATA HFZ8rm8uJ0tqVFJUGMPcjXZscFYmp1NSE7KMpyX6Omm+Hq2Kfpdhps8XFtqIyJLoGQfp8H4XRZAS764KpTdSyYHVGqBy+6X6D3YX
# DATA q6+1q4d7Z9fOq/rv1fPqqv6xAi+uvdbe33OeqL+Xls9fqdfGWT4uYSs4/5gDyJo4zL0zOFSpiV9izTAmA0qxMD9Wc/ftZGW5jJjU
# DATA sDNw3QQweKNP8rq6p/iCge86cGi6bcxTeF0htMK+4b00fSfZ5ZUPMgpT6OqZ8LTV2sPuDp64vIY4inf73R9NQNxLHuA92IDjTeM9
# DATA T86l8Xo92cryCbRNqTeTNl3YVRLFFI5jRblUYXO0R09V7j/MZoLDGSD+7Si7PziQe/QwGXWPjsd5TS+b7jBss5f0+VJPy2qFafL9
# DATA qRQlVkK0JDk4bvePss51ZdQnbkBnEXNAOji+g4fKaat6sJxYe9PMICxowRQSPj9OH9KihtVD3pu4ZpVEndqGObT4n1p/8KCEkWZL
# DATA i8mlZOXqFfjvtaurdM+hRzQdjUayW6vV+ABJkKezNjvIQg16neRo1IbhsFgGkj+MfDjAbDyYGRuROyfANsE6EFa9RviswdoiS6Fq
# DATA G3BK7zbunvaBBvokNHNnkZEH69I+HZ+qBPTdkbBBsQVVf89FPKx55JUomH2lq+C9e4Zzfl6hlTiT2bMm7/zcWWYh1nAl1ZDjLJ3J
# DATA ksGdN8JlaxDhRZysHga6rm1uWFrBbhsW8x20zh32BoMREVDeCp01SiCGqPOUtn2JFlN/CN0poPBvJGeIktpG20gD0wpk5wlsKCgY
# DATA tKQ+Dhs6LyfnFcsNGolQBc50u3c0gAN7fAIjeWsb/Y9oD00hst8ZjDaYLEXJLcJM9zuka7Qpb/BQHaiDXrt7kl+3AfOhW/wUcadh
# DATA FdjHxVRhmjrT3cfjIAPYgwHAUThA0EKoqn4pWUs63cNDxuMmaw3hLgPJeR92vCGrmD4sBzKGZ1Ft4VpyqZ6cOxZS6RtsXf6LHDH4
# DATA Lse9gC/kCpD3RDeb9j1g3YB0vv6ct5LVqHNeDP2fenJs0q8oP9bVsEejT4w9Lw7jU9bJ34LL2apH39GmtvPwJM6432m3cgeIfayx
# DATA eYBy/HUmsDRApBWAfHt0dJ8zpjcx34SaH54Xrh3BO+HcABty5m7KyEwOmLNEU9EEE5aUmOd9o8ZVvcua0TdqzO6+UcuHPZTraili
# DATA pidvvIEp6F5vJq/iGQ8tN532cIxZx3E/ljRvTGhv7eGwTip3HmJeV4y1fFQdHqXlGvdm86hcOouaLWAQfYa73KaN2dDzBBdh7eba
# DATA ztqba9vrrbtbtyog4T9sJMuVGfXsMIT8O90e8MYNID2tRQT+7nZ6mfdqhV8F9Z0jVcoPjrOTNo8cWi8VdatcyzPEpt5sj9qwpRhg
# DATA g76FpYXpTSmy+wBpmtsSUlBMSQe7HbiBCPANNW3LMyVZa3urKhrjwgj6HMhNcVADhqeLZKb798zoIIuErAiTt8QeVxoeiHJJnk0j
# DATA xPY8GaeV7btvbt/Y2tjc2bhzu7Vz5+312627dzduusXXNjfFsaUSpOiYUt3W+l3oMlVqFKA15ChKzHHBOfJyi7Cunt9KML31KU2p
# DATA OoB0zIC61jKeyiIQ7mef4yNC9ESfE42K8hMLB4kMal9QbnGDMxJgpsS1xr969muyycXRQn2EqxrF3am5e9gd3yAPkWQJriVrpIIc
# DATA KWMVQvwKOVzScSqxtMMnHK/2ASfFOzNboBLbDRUlJ59fX/gL6H9a5vT/WVXB0/U/S1eurvr635XlV/9L//OX0v9uEh9l1l55hVNe
# DATA IlSzwrkliSJQnzhSVtYBCYySV4oVCCnl1VX1CxVB6u9BvkCZA9D3rdfdV2Yj9CVRRUaZ+gvNf/pvnUBGPRlnJ0OU77jCyQiupH0O
# DATA e1W1okMQXtYLumqOYhHYD3ZBJO9v8tBnDe5hZx44WoU+a37ffvPWnRtvl00+TkSd7XAyzg5iQUgSNs7IadkdGb+fMGoRvZ/fe6m9
# DATA LIxKLFTbbm1sb61/t2QjwDuQ8CrvLSZ0imU4MsbEUrpx+921Wxs35VZB3BQXE82DRmYoPNUQssWSguFskaYKLvAMnpbK51GM+sVX
# DATA Xy3P6pHpSesdvK3eXG9tbm28u7az7iRSoKtJJtQksLriJ7DSDqYLTuADrzz918mfRk9ki0QLO4mJLJcBekuuCrQUPf1BuBAzFkFl
# DATA YOHtWgvcaaXTahuz1xVDPivZX3vHFHbXlFQ95rBSyQ4iI1C/cRDLi6vXKHT73j1KxmWXxSDawahTOiijPmwFH8lP4NKXll/l6FH7
# DATA q/I808HR3cRNUWnxDLH9uijAUzqCEgHFlYeOEWoyGcvLBxQjidLHA7RzJ8lsls4uXRLnBOVwRRFAob/VeXByTXUy1y+QPCk+W0B5
# DATA 1m6pubq99u7axq21N51jrALcOWjabvU2v9nOxqjAye32b3tR8X5tOq0EkQcbPlQ3h0PHZ0IiSunxICeF/P6o2yEoh7SPvrZlJ2cE
# DATA tcEKUb+38JSdtjHZCZ5qTNvuz7TqXyznUrq7Vv27dvXvMQeC+bNVq+4B/YKNep6yYu9Cky7IAwWTb7ZnkqLDZqNOeQI0YqmGiJUt
# DATA Sk5W6oftCqcnQxYI+f3NO1vkxs4gHNp/3fYsstrXf2LOHeqHfY45QJrwAqSP6hXVBfcpVKFuVUMa1DGENzWS3Oz1hsoIVorgCTSZ
# DATA waK4FWgO4Bn+Vro59Vshy6rfP5pknEcLfxyO2kfEfOjCcOXqVglRnVujl3j5A21YfBGS4w7spaYai47El902re63dnY2t6XmrfX/
# DATA 7e7G1vrN1Ll1tM52ZLZ1RVUNlH5z686b60jGgM1ivYVKOA7CxNpkfDwYiUzaSNI3QaAGMkNQgr74997au+uttc0NvmlAvKCAgWgp
# DATA PRMCX/sewtfqHcyKKenFbvq9KkgvD9qjTtbBv8jNK4XzVFuE/7eUXo+X3BwNgFrvJXpWUVrytJa41YlBw/Z47O19WlGS0Nfw7xsM
# DATA dddDtIGKzhOaswYVIStYQKPvavRfLHcNtaogkSvVkKjWSLmeZ1q/dpgh4ZgxRwI3DuRTBorJD8RRPyXRFzYl6qLbvQZ3g3+wFo4M
# DATA W6rh2uB9ZU+S/cMxUu0D7ADrFVDtikxecxEhaib99/Pm7h6+QDLM3S7xcOgtWWRU9fuDzilMJn5+uUmvxZR1vXtYwqevr16ifEj4
# DATA n/KZM2nXI/1SFUPPzrkvtSEmsH1zggrbGvLnJXoOwvC5nmZyJ2uSFxlnSZfi8PYA+GCuqFwbD1ivRdwcMHNmuti384MPlKaWfr/U
# DATA bKYDsiyTpY4L1fSSeqX1C+uz6NRbQ1zQZ9atAl6cq0wSydlBD86g2ny0H3Hs5wsl2tylcvN1vZmVsbvJy0aUvd4edutsDK9rY3j5
# DATA Ogy8JP1XT5XrJo5AVNPlyAA0VtB11awYwMNWi0zl1rdQfd5cG43ap7VuTv8KIkVefkMZ1uXfmvwL30LnX3I/wnrKse7aTcJnWG53
# DATA ce8N1ojP3eN6eplCdbO7Wxs3VGiKqky060BwyqWyVlnBuvj6KkuXxD6MFryPxrZ/hFCWWjuFpb5iV0VOVvAZP41qpuhyqCRQhuAx
# DATA MT8PZwVjXZhpgFD8bbxgSj7m6b5gyny1VXPpOlIZ8l8ikQEK7GcliYsxcoAIMHLpAF3hUPyKcrASlqhYggqFDGnDljDo0bTLcnPt
# DATA u+utjXfwvyE/RaK1Ev1rOxkK9u3R6U0VaFRikBlMVqzyatKOoCFXWQQ/HPSAQDv5NVQIH78qCzSAUolh1KHpsDBmrAKl9Adp5D5o
# DATA 2uwT60gj9y+VctSoMZa9JCvhpCF7EcY9SI9DtrBI5cWyCIv/Ppctf1qsPxeUuk0m2VjqLdpcJh/uHkGsZQeUThwjPquShoDcqPv3
# DATA y3pn7mKVewp4Eovjf4lV8nCCAk97hjYZ5KRCcEYCAg0s7KikB2KklfJ8nZdcB9Uqw7hWq0OQPkjUyQTm1YZj5F4Ux6QUzQE9hwWl
# DATA DZaaSZAjF50L5UuuXcVtp3IrR/O2/tN3Hi86srjr127cWN/ebn0HTiyyt5wjlOR0JjuoJzTIRZSp5/9t792b27quPNH+m5/iWI7n
# DATA ABQAPvSwAwftUBQssyORHJKK4wYRFEiAJGIQQHBASQzNqdiZnk5XUklN1/3j1lR1d/W9t+7fimPHjh07X4H6RrPXY7/3OTigaHc6
# DATA QyQWgfPYz7XXXns9fiuN+XCNgmVt0V4r3hf8uNsBHfsTONHLMSHt45tRctQek/dHROmKBAc6NXIwA/czHNUpYRucIOZ0ptYwpBhn
# DATA QLQDqdgZXgjfocUfV42exYF1Lx7ADp/PycxDUJZuFLAczDqXFGTcHDXDxPLGd7nfBGMm8U+CBQ0nR5CcIaUcO/8an+VLEb6kUzyZ
# DATA A1OBkiA3hjzkv6KS+sqxskBZsBUMkEgQNmcxTpUYjLPzc7mDUIeqThLdhhWOBgeGs/l5yYpDYWycNzUQyVaK5udp+s4Dh2Vj6DS6
# DATA oVkwQbacxegwJZouCTqGvovf8Oe8FHlkU2Ka0Vule24U18xW8/0WJTCcvgTFfin1EI8gxP3x+vbjTVAPqLOmrwmCrF0mWJwCQixZ
# DATA KIgYSRdS9pQ0LLx81SQLP6CKUnPB1kDSM/UUtDqoKZTLH8GT9QYO+MKWlgcaZOqZ1KZk1ChvNiDMS9asNyu6bjXglZrDf3IO9+rG
# DATA +tsP11Z3AsNsji5Gsp2JvW0Cio6+oBXK2U7VV+U7xri3J5M2cC+AJfEpAzH3Y5n80s6WbYyDLISHwO6ZvOm38zwrUM1oGDjQFqBk
# DATA POiJd5NCY17XCYNcLHqrWXUBw8H4acthBCGPiD80rZx7yPALeKckfQA5MrA6Z3MvRZyUPo0p0+AtYi4gnSraqyp7d2+z5QDfa8QU
# DATA 6QCJ9RyLAmWTIO9DVJrxC8QTmimyIrUJ6izJF3BtN73iOH/vt+b/z1GfVx4GlG3/XV6+/fptx/67fPva//9bs/9unw72xdl7AMZC
# DATA CE4hTxvb83g47h32MLVy28xxRC54OhEDylco8GFmqWcTw7rLVzhHrjTGHuwPJn35A2A1xRvyp4oGvlIbMhz4L2Mt/kH9PVBQ+rHv
# DATA cyvb22sP1h/V13cw8gEFEUhUNI5/XHirSu4ejWh30rxZfMt7HW/M1yrz34mBj1UegUVvv99Okug+LkfaavSuo1JUiHEhhjgYjo/B
# DATA GYk5Vqqtjzdf8xhOrJGtfPR29LfRnaVl8qtkpyxIGL2b7O6+9taru88WF8u7z5YOdp+9ftCMmYV5Vjyz6TF1tMWqdd4eHTMC82jD
# DATA HkFXfGOEERedqpTPaUtg8BwyFyDES3T79q2geWL2DsKb1ENVSIX0UIW41xm0Y7WfFCt9SBzMpmnrdG4FxPPXAhRnRQVr4jDwiIA+
# DATA /G07b+tBJQA0gXWB1fcOWnPjSiwHDPsnLsFf0bEO5bUDl0jIUYm5ufU3NPg5eelARd3vF5zM5GLFLD6T3rA3P4BvYt3EAP01nhT5
# DATA KDFWLTAcMb3SEb3Fr6HBdj9RE39Fq9/dpXN5p/hWrvouQfWcXVbaqhrV8lJTkjGlGpQDiZYrpH55T85LX7qqwLTcXqRpqcTycAW/
# DATA 6Qios9ZZ/V/gjq+U/150ttL6b+XmTXFpwb1WnKdhh4SCs/eUBTikEjKKGA430qVmREEjltxmJuDFyk1uFkiwy2dLjTsDjACu5Gmz
# DATA OB2tvA1H9p134sDyuwo3IF6jAL+zPpy8Dfg/zlIF7xoeiWrIgdUCr8G+fKP+RYXZHYwWl29H8/THuDsAyDGYjSU/pbZ+anbfoeXl
# DATA 4MEs3/xi7s/2pO36DBlduBktFc3FBo8X7W5ejrZ4PqE8sRi+70hEsDj6oD8kzxR7OUhflYoKeAbG+n48xVvt3S1JlKtb9ZWdaRRb
# DATA kmeONPpq30yhr4BbWiqxKVJ6uVn01NgoS0IMzf77XGeJr0HfWvUfie4av9fveSrRe/Bub3C4tuEs0ZT2Pd68v7JTb917vP2epemU
# DATA r5z2uv0O8z2ebXNupVcSQnWAS1JSQGLMdExSpElYLjoFH2ZkIkB90pVgqgH9UEp2wvRhX9/YaT1aWV95oFRHSl+YkX7eZNfqus+z
# DATA 9S2LcesarGfCEIazUAzIX5i9PgR/SrOBiFLGMzZw2pzJHk0FExTMGEFS6liKvldD1oE3i/Br6W6aeOKUxQI6bN4BwYU2aHRUWiot
# DATA Lb+hHJVszyusNlShURn3N63pfBsb/8Yl6YV08LXoTE+rzDxZJUHAv2GIBQj/eD6n4QaxrHOl3qEmUo5QbKwp/iLbNIunZ9xNQIkj
# DATA GYxFAUwaCxU3Bc+kYlpSHg96IeCd7DFc3Xi0ubHtqG0DnMU/3bEelyJnpHq+GFT3zVi9FodgOhswWKCvw23MHiJ9k37PuaYERZzB
# DATA jCVBywv2CEnctVnijkPPhQyKTsJVtvG2JE1a2UvkDbKVNpqhqiyvWS4niA3m1tRQP+xyYVAIBQTd7/iZcFkBei7guw0CoG866l68
# DATA J9XdeIzAK76Vh+ZUVtGUK0JesAQhfBYkoVvLl+MHUgDSgKDMPXkwmYqkpVC0AU/7tNiUWgNXbi9xAMdcYRm5Jo4/6qa1kgYDI9G4
# DATA i54zjlK3aG1gXEh6LRJajh9siPMceJXwKbEmuNlSsbHUtJzPJXZcowqHP/BUvCGeuxHfMOjopydDFA3owUUzY1FHXsaOFPDJkhRZ
# DATA Sbve66tX4Xkh0FZVE9hVGqIVF1m9EptsBe59L8JjZQFLksdI+GGmsI9fjYu5GYt9ODRHjpq5VBX1NgMKC/kYKKNwUMU+iLq0V6Xy
# DATA CSMa8V5tqYiDb4y16aTFZCWT0BSmkaH2dMEWaHKkNeNvXU17fn0alYbQEtNwqklCpZbW/qzSo8pbwX776MAiszVbtfNWpsurkD3S
# DATA Q4bOZth0phTymOlUHzLAZvBzw6/ENs2GMEpB+4oKaKgzjDEqx4GeaYg3mtpTyUwOZe3v8i1XiTo347bOpCgrI20i6jVYcj7soj6Q
# DATA ddwVzgpSnAvTBSc9t8jDqI2Kk+AIKveIVDAC4sReDLpazDvn1InkUaEiiB9IjiphHIkv7MXHvSRBfx9rMZ3F2FkhwnGnxUGFQhfF
# DATA JW7ZUfeZrECmz6Xne51zuQ613YHDVgjTo4YhAIykBSchPmvgwUmfFvQZ1T80W2eVlNXNYQXqSKbz7xCyWW0GRmHyT+qEv/aNAaQa
# DATA PJ2LKcxhIYa5OulO+CIek+QUoJMUIdVuyTk4D2lb6N2G/3QTiqMGNfQ8NvNLjO+srD+ohxi7XlGycmozZYdzrvnUZ4m7x8MO4Mp1
# DATA tPx/aXaaxUqdlJYszs6lOcZkMMdLSrUmIjS/HSSkqZLuTEzaFYWzeHGIH8uzY4pInd709J0yvS+V0XBUENW7oUKe1Bz09vPLw41C
# DATA yiGpz6uMiK4DEhXivcc+BXhg7JwcjxLl8tYdJOBM1E72ez1SfEOUHoCU1JZlTvocbotcATJzGP+9OPYcFEIbKa6BV+yTBEkvStAz
# DATA RGW2/0FlKdOYSn3cQLOwkz0MysHSvLmnVe88DmQmhqSmDH/89lwWJSk+cqkOcbvhjwrDAZdcnhrxx2tUaNbAjQuKUDvyK3Ri9iuV
# DATA vE2dna333BO/fDrPxqIyyUmFIl1IFlg/KM6QodQyZegYmMnROf52oQi7udUQKsfW3NG1l1PpcrmUBQRUxLXF4esAO0KZTxLSCKU4
# DATA 1uh8bsftQe8ApBDO9KY9DBtW84LJ22RiLrwIC/MZTj2nhsNUoqYeJLhvOX68OiGcI4kZBRVNkSlXJeeewI6tLaltrjs4OUaw04Ik
# DATA Gj10TScT3QRdoA3Fh69d1xUU9KZbDFcUEFkN8gmZAHFmgY6MfocX6CyyiFFpynim1BGmrEKYJhjQm0v3NApz2aXrwZz+Jk+VzD5o
# DATA 6y2lEaOddOv4FeIAvTmU1DEGN/REyM1c5qxTRahMBueqpskKzshnb/Royz0ZkKp/bvaNPTS2uSdHG1cNpqqOAfPWeeGvAwnc8v87
# DATA 7h0yvt+VugBm+//dWrr1+h0X/2Vp+c61/9+38Xn1lYWTZLyw1xssQNDE6HRyNBzcgiixjdGkLNgE5zSG0NH2QMNlerikFnQkYHE6
# DATA XoHsTtceH6K/3ZzyChydkjceaDJg5UpPPPmbAnl/BqfBl3YD9OBjIFOBRJIBL7/pfoGmF+HcpRO4BaFoOl0aUrGj6Rh/4nT99p5g
# DATA ez4SwioDIGtV2kN80or5Mq22VJCyGlcoYEmeCmV6lgp4ZYuJbIlXCWhBApbB3dzFGK/qs/CUV2WohH7VsyWbOmiO7ze6WIOgfwuM
# DATA 5Kg9RjySZYVHgldMSBJxAfZEnbZPHmlll+0Tbro9QKE3mJlvrKQ33B3Xtjsdj4LrLqZXLg1OOSeZTqRkdWI4DbZblOyhVzZhNgCJ
# DATA XzSY0oRN1zNGRdp99g1lWs1Qq3GTaio1HHe2xn9LoZg7ZZyvsToOg6kei5VZg1VonmCKEidHhtO0+z0hJiV6oblBZwlHVGLg5aXB
# DATA UuiyiqWV4RQvtZylFhYTC6GuWvqPUpIhGe2gzzrzBdkbRgyhzktjJ8RCOU/cX98GkBXjER8PJwuLpTS9Z++wUyxn39RQsjPwB3qr
# DATA qU7/UrVMifzIad1yirZONVfhgpwKenLmgJ6cf7ugJzkcCelaQTe9ZDsrM1GVtKs0mARv377ldLim/a5xqN5YLKZbT1SmohRuQfNH
# DATA WRInQ8rUXcB/DZIChdkTMQLAqO3VWuIw7mzcnFLwPtZCLedwh5pNSPYSCQV8IlEq1imDJlIs1do4xBEXtejMqk80DqPTaF1zsJsM
# DATA s+XgA1Hj21sb6zut+vp9nYwPzbhPsJ3iteK526IBV+m1SdnIQKRrGVGCaH+4PBucc4IOky6P9yU4KqDNC8kMg/ILVjupmlej+8gy
# DATA JCZawr5f7f3xMEkizFCggr1VCNtkiIDn++hbiZk/ubCfAAw/3JKvcKwtYRCI6xQEs9cFwZd8OTuEj94+3usdngxPEo7L5SjahD2Z
# DATA 4S2poTQHAwLk8QY+b1yrMT1SwHv4cMyQ/AUjFr9glDPznKV9sH1ITQ1yYnA3Vo4zlpsq2Ux0owLzFrKyqMBjveAlLavRzVhYB2FU
# DATA Atv1WvWCeajbE+Y+4ZhQT/2tV5mYLoV8pSoB1gWgWU/SsbuCrFstTKuP7Fkq4dQTj1MmBquskU2a8P5bkAbA8rsXq+WkP9FKwKRL
# DATA wIqimdpIrdHryIzGtZgJ9AAXNIdgs4YZBi2p8/sIpq2KGj4doMEPi6yM+aEqudQsNinP49H+uNIbLvSHE/CjXtDhwh4cjOXkYgwC
# DATA kTLUNWVmx10hgPT4HGU3aoEaVV5Snj9Vuy+oSVOvKxHBb6QV8uzfPp9OfVB4/v0T3cb0D1fPrKd4Kt1PusfgoBY6wzoR5AUPfEDi
# DATA Echzo7qgAucpkBzq8I3D8g5MJNTAwwsE7LoZguq008FN0VllQPxSrQqlWR4P7I1BT2E0c60v+E+njRVXZY8yml9UXuAEFQLBxkLs
# DATA hjyXKI3UDNwN8dNdk+JSoTFvvNQkQ1iNYsf32yPIItYankxGJ/LihHCnaktvLCqmyf2kboEiVA+QkVqUY/xJ/LXOFFC1YWsDGpY5
# DATA mKJ4hKdIxsiEryco/zIQSjIZ0k+EQ5FgKAjxcg52F4ZOMbxNKfEM+n5hqyk7I8Y7GUA83XZCwP0FO+FRDPndTvaPIuPEAAkhX/z8
# DATA 4mPASYouvn7x0YsPMYskJJ38+MUvICdkdPGxzCgZO1Dz4EL//kCwiuig38YeM4LTh5jJl6UOfllCPyEw0ydY7R8uPgf4JqrFSUTp
# DATA 1wWZQsD9ZgiwJ4MeZCwWFRrwUNHFZ+L9P2N6y38CEHO/jNX2gCFGAcRIyjjc0E67e4zmsZgvIJyViT/1aahM5hFtdnUyVD34/heY
# DATA +vjnmHjzI0C7EiMTzvcpbgQGuujMrKJGtMsCMVKGQqJ/MmQQBQiypFvqONwbSCKSl4DQGI7LBN+SA/B5WlN/E5mkc/E8dnOEygOF
# DATA n2W2cBBf/C/KAC2G45OL57K2wplacudFJpfPEOELGvZLzBT9HIDxS9SqT6Izb/meV+Ei9P+8EplpqBnQXlD1r0SB8DIgg0HC0xcf
# DATA 2c64enEJZqG5FDqJAMMpEEYPqlhM1ywvFsSHlHGctUJBIWDo9TV4WJ5+rj3YP7JPjDzaMLsFGN7nmDUWMmv/fjo6WgqhWyq0husv
# DATA M7KaJOOebe5IejAMWsOxsANIik1zFNSjUocmQxvhRqFomeo89Zrd/f/bSnv7R8WBXmogmDoUpFUpkt1hNCta92VW4QT1ns6u6LAS
# DATA oxBNNKRA13pYsd1Blm4cDgR6ksNBEJdjdGVtxOUDfhPuFZtNiRXC1guKU2qRNZChsVBZyJfIwNsiL0SVBZtznYb2Z1FZv9sd1QiZ
# DATA G75qFCtzkWjDQyjLAkTS6V9zqUDVuvW8kEjW4jAls/BH0oKn45X8EC1YYd5iRemJn1Uzpp9Ul6qWxOfSeGbwFKZOqfnMpTiXFmRj
# DATA S0tEMAyBFs8TSUrho1weDMuoGhhhugJ1DSDCkA9hPle6fACuibhnsYcIzDCIXa6xwhHj5hzfPMs12wm9wbNO6pr9Z7FSf8eLkzZJ
# DATA e7UGEprkEVjmTEx85KKazIsVynUAu6mNhj8NYt7yigWLXaUjKB6+sFdb0VWZBwDU+GvTerTBmeab8khl3UVXv3jvpNcH4Ue7++m3
# DATA Z4QDszV4LiDYdIg2XTFpqWWdTsF9S2kPJfeGFXWskyrsMmQbE+UHToHnc5b7Fk6kwaOKvucWwluCblqaTTHzoLScVk4m+zjlB3Cl
# DATA EL/23mvHr3V2XnvntUevbf89+bYFvb4a1TdY0TSDaxYiPkTSIwwcsigKFdcajSO7VNDokYBhBLEGx6QUWdD6VbkIISrZDOasRorU
# DATA zud8jxBsXEm1oDiX5UhG7SbSl85k+d6U5gr7XfrF/E5qbayRUleN0bLrMJLnmYvvaTtpjQmeUxSoVWAS19PIlaAO5i0MVXCYLJ3i
# DATA yuU2HdDK5Z+e9DB9rhpvySzdoCazXM34dAMCjN1CzNQnR7MkgzmbGhW7vxbCaCpsKQdksHVi8IRAxLRPuZFEQrdfubF3SkbKAwMX
# DATA Vgq53iplc7+Jb8lag1bVcV42G2NCzvpYmWZzHLTMFL/IFIKx3ah0sWnWkwA+bMgE4jisylJdRUyQgTeCJTbNWIKOGO5Rv70vmBgA
# DATA JsXf+Y7j7Zer7ylNM/NfmeDIgTEnXarCRuZ5NRQ01XRVjxY0yE5DM1+d6tZqjJXDV1QhAQwTb6lNkeQ9VVaKnB5Q4mkxXCcJbU6V
# DATA 2yR/kUPjjQP0oDdpcaMlBzemlobIl9yLoZk14QOdcUPDhnjqSVBMLdlCOTaj6B3yVEGvRtuT4WiEKGmHEok2oUuVaCWSzAsTafUS
# DATA 0WbOLouWJXEWjxC0VrpTiRF8hibg+/cq3txSo5XGDeXeTldycvFDylABGOJ5QRnlDgUQm0wV9awNeh09buAA528C5nI3Xvf9Tluo
# DATA q4Ggn8LdxWI4YDuwK6muXXJfsqq40q3I3fJoxM788KujbruP0dvZu9Q7+Jh5BR45ScLuzPl2PDIkcgNAXUt8K6Yrp649Ia38NPMN
# DATA OmyTyQfw4tK3DW/D0AI2loFcdbpTLx+e/kVpVuEYxLpVBNcHJcdXoNwj7dfXfMb6DFV7ufJJTlGZxGFb5Z5Yuu+HpknOfU2szYEc
# DATA dQzIy5w/OfOkYu+IcxspywUf6qRNmjNI/z71OKlzE7z4JegaI1MzevHFi19EF7+HMyde4lwEwRFABUhhOQ/aekB19RFqjb+8+Bq0
# DATA laA4/hOojL9Gdfkn3IHfzjQzKZqJHOw7vAe3+u1TyOBBypmr16kw55ifl2cLvUW/zYEroS6d20KNLzqYWi/8bvnlpMQJyCIYilZt
# DATA u7TJ5t9SNSqvHbTjHDf+A3cs8vYnRSEcLQsKcmucYOYg6axcWRkfngA728Q7BWnkFH2vtVpi22i1isabYGJstfmVQqy0/ATzD+qQ
# DATA GpBJsj/kRACJEFekxQz1lVKOIK1nt98hLSeFbZH4xGZZ+EVWP7KxseaLsG7QHCft7MhiYxXgVIYjCvyUOWHQ8oxiE9rnMAHLybhv
# DATA avyC3Suj4gBbmTEI5TKGzUD03+moW1MJw9CgWJPv4B94K9GnSvhVMYyTgpOqsUuTmekdHJaS6R5hcQB8iJy+xG7uSHd407B+234T
# DATA SNHyGBVuI8+pIYfT1Lt8CF+l6bJkKbyOY6YCJNlYsAj+t8bt76FrLhfveo94G6droKON8is0UAm2PxOfDSqrqUOa26gHUzXVIBlR
# DATA 6xu6W82sqeXkiyZPs3YbqfY3H6ai6UCH3/kkh98tAwBeUWcJ/KVMAUrJr6mnJVYJmPfFpLXQ7tFqIQW0WsBUWq044HpK7CbVS1Jl
# DATA 5vhB93R6Xg4wI3Qd9NcxuBnFF/+GW/mntHvnNAhZVkiwK78ZBUymrHIukWGUcxRhWm3Y0b9+8VuoBAojgyps8n+E0qH+SiQo8Tm3
# DATA BhIjYdUf47sfoiUPZTghE6BIV4rEax9SoiXQlf+jkTMcW/Y50C7asrBOQKCF02YNwjPIacAgxVNKiVRY+usI4LrK+C88qF45/Ht2
# DATA /NfS4p2lO27+7+Xl5dev47/+Y+O/tjTMOybq6I4JgYO0+178V/Km2JwEs9zrTSAVl3RyYGkvyRcD5qPGy+yJLfZPCCPFXz4iDLMv
# DATA /sXHh81kRsY2huM6NRa/1m2pxG4lw3nPlJpKlhc8y8s9AKzoTU7JgFu1IJ/tGPdCvLsYV34yBAd6iJ6Gg8z70qedPNpNtWJsOBRJ
# DATA u2uxqJGNrDj5RnX5dlPhSu8Px4CgqmGAMAhde7RSWjcDDkHhq3rWpiSW4ie9lAlAamaEYVyDrfqDte2drfdiG9/JRHaicg/7w71C
# DATA PC+xXS3PZOkREqh4lsoNjwFLULODx2V9kGwStTqBCc6TNvcB1L+6sXXfT8gMJWVC0ao58x0xyV0+MHUGNO6c6gdc0q400sleXQ8M
# DATA aFCUNSJCfMxdk2Y2SRkmK5oOuuv1NJhRnFyBn7afdMtBeyjBdcCDALTPSyzYwMeCPUGeoCbauWH5tweE1wVHmfM8fdQC+0t1NPso
# DATA wLkhBr2fIoSUgfWKFAyBAFCYIenjo2beIptwyU5hoVjSK2EYS5OmdzY2AL7yPSTqbdstisqQcbt8HLUxyHALbXfK6GOuXayHBxH5
# DATA kJLe/xhtA8y9ZRiKOPB1n7X3JcXKpHXEhh1A8KyFoIi+5TiXITsyr4d4G4cZnht1p68SGyzUeDpAHbr6qRDWac2xDlOSN7DSHtaS
# DATA Uby1orxqTZeCkrHg4uK5x7/w5WB0hqH073USw3phGRVSLBgy/qFoBygMBCUnlHrjrgxnDuSxb5cPIGj4bGm5dPf2eRx2TISS8rLw
# DATA 1Y31nZW19foWYHbW13c27I1EEfIsRpR5aAC58IvhIT2dPuCL8Rg+JWw3PQELKRwPg0F7w4XMB0P6cRUrMqWKWUJKzv2oWJQ3kFlZ
# DATA XMuIt0ixcujdcYZgmUBYDHjp04AaKhQZR2AQqtZHGVORK8YnCA9kFFmB3HaCGPy4pIYqrmnGcDqGg4BCROpBijmAns1x5xb5+xG5
# DATA lqmA8TiEJhfsIzsxpng8z4XgbNDDhL0A4A+L+cl5EFhQL9qAyj9s+TFTpjixyQEcaz+HSjYaD6fGE5uNykIT7KVEI22QwWEe6+Gu
# DATA pkQrBp2saaRS+uGlEk01YHpbm4J0wDw7AGSSZHU9VbxGGdcBLnPqHiYVmQs1HphKYB+CEPOysOTdnhSKWViJeVOmFEI5U8xYUxoZ
# DATA 8r2Hy97zS4uLi8ViNnxi9gBtvCu2kHCu5JD3b47cxMWcIO/E7Bq2HNi0XA05TFcIBOgQdu5KGVTE3NRkybnUsyEZZm7uYf3ByirJ
# DATA lpTmfPsb3v/yboESQ4HtHRioi2KqBaTAXUnJLqczu+bYrfyRkADBJ6MRHpanNCKtpbQUUltoA9ZObems4aZFhUVx2DWUNa1xV4h9
# DATA cFaQrhFV6Y4onSayPfCKvnSv8QKUf9gUiIL0wH/Hd0zZeDHaC8zJuGdm1aVdOww4hIxMdTkinJUCq2Ua8wgzWkoUHN6s4WXMMAzD
# DATA UyctLVoOBB4XlSmnIK3BdHSQk0pVbIc6Ff1EOYEH1JaWRxXlblcve0D5hg8nlzmYXPWhxA2FP9D+OpYwbywU8lkzfXrWOgaGVRrw
# DATA U2CIRFE5MAZscta/XnFaEYbn0bKA76AzrXlqDVDNvY6Jx6XvFvNFqgd5fD7fs0tEpJsc1FFM4mZhr88UGR/G2FmUeZoy7cThnTZm
# DATA OGnkP2VYft4NPx/NjKcP/+QBY2r8dPgZ5RWg00QYcPsyRwnDO1xpGceFqYcL59yZ42jxkseKSx0p8h4nch4lru4YkXk4uIIzxuzn
# DATA ixS/P00eczlPIvlPIQGUEBNJQh85MP+Fq5vWjlzipmClaYI7+L51O8mqEsdQlTlFrjy/WgiLkhpe2WSNakHyWdcVyVSsrR9SS4Kr
# DATA br4prWnNVC65z8EZYflE+kNh/tEs8QKp6dHag62VnbWN9db2xuOt1XpsBdpK7yQOPxoRxI1m6mJu9fN0yZ0vk9uPIM0GwUJZRkvc
# DATA 3aBwrUfnJ22zIF/0KP2VWg6unTIAuJxU+rdHa9uPVnZW3/EtiKBb5/oFX0bipg1GulzR7BAibP7Zdy+UjKmHOmoeJAvUIM+J6GrH
# DATA 1hdZN+pAW9o0Y2Ed+Rnd6CUzNXqKILSMUhDOUh6hlU619216mjLrpLxMdA4Dty9VT8ZxLFDZZU5dDZC4jYzI9a36/TgdtzTPoclF
# DATA wskzatv1rR+uqVX4KgoUSST2fzR7lQkZSlq+aDdPIA5ODEG0Nx4+TVB5PTqZJJU5T7JpBCKX5kMLp+mlkwxpWKdnpr6ECd8VCFL2
# DATA KqmFERdkzjwGaG4JmRyIgJaEj7SaBuJhHDR1T3Ii2+qMew1eT9hSFqzkb4JsMRcA5wqY8yWVNFwRY5BrTs5Y17UeQPPoR9PcHrit
# DATA mNY5iyJXHt1be/B44/E2TcnOytaD+k48W45Ao+86UeCiDIT3eJeTawsFByoixhC9aiBET3kCaCsSX8Kz37nykTkBQViIAlzf4OR4
# DATA T6kz0GKNfCRiYDTGYIPa31SwIhIRfNQdA45CgphCiDiGixKj2EBjpMzW4HGE2baVSI4t4LpzayX+kygjLEvgVWgjjGXl2RWNypjJ
# DATA 5woIgxEyQdkqQlaVgNqT/ZHxFMzaHuTLHBxq2N5NMX3i/I1rCyYXWsQPQaP4a8LQwZZhTlRW0g+A95dudAY4JdRoQoBydpGmBPzs
# DATA HRx0UT2ztqlLP4aASwDrjNrYzkq0jjuEEOeAjtsDw10RcoR2Aa4wyCQcGdJZ31r74i3vqah4hgYivYJp6gMpkFqnC+YivEc6Qodx
# DATA Ez08a+pJX3TQj5ktNF5N5WFcwJnyeWSdgHJ4dBafLtULdcKkd37gWdoxfyogldIBTNd6nF+NAP1qtCP4pJoQWGDk5CP5qpw+2K+e
# DATA dJH1jpOj3ggQawcEdyQPWh3Gn/QsS6HdwhzV4J6hHwjtHDmxvnzjQSDDO8RRtCGetzUZIrUYpJDTTKAXxSWQRudScDyV7YeNPRXX
# DATA +qOSv4dT0qcltK+Rn5ZxZTh2bJWqLa/MaF9yi3LkbI0Ing4ymuJZWCxm8bqgIMoMU1J3EbILX8K7jigvALk/DRifL9owO35mMzOr
# DATA BFEwXTajQ+lSgf5QdlRqlZkr2Y5JyuNPDJA9yKchbxR5+5q+iS8h7uleSDFPOsIZrrvmHiUlEX8us8Ls3XOci/7CQJNUS8ayzWkF
# DATA eSlTG1d6iSh/AplhCzgdpUynTtcyJD3M/c3VP/R4h3QvTamUZuG6t4T8MHPyqzVcX41DV0ob6JVQxVoMk84RJTTJBnx5p2350kvU
# DATA cDbzjBsaisEiVhslhssJYs8YEq73EqrWDCfPdGQFTK2rH+TL4CEiMx/bvec9J9ii6TvPVH+SXF4kupcl1aD4ZNB+0u7123sEshKn
# DATA 6aOv5DiZrqamdmHyRGpgzMHZ4tLecNg3/dPVkSSjPIperlI/G1VxwGs6/utYqm6mvpVVrPb/SSX78wBIqjpFtzunDAmjQJaXJaYJ
# DATA gDVwzl3cIo6Hgt8NB719zMrNzxNk1xEAWnoPfU8VEQLRCi+XmZeK7edvnw4dz/6tLhp49X1/wRS1tDHWTwMh2cgV3vsZKxNKc9BK
# DATA gtD4KV2yyvHbYa/7jGbYyB1Z7FhjgUoojEz16sr995SPEO+qlgJbhZNrnbWOMNfCHeIcmPDaXeOS5Gb9oThO59dXb2zWyRpiq63z
# DATA 6dk12oPVYtnalBZRwHKWZAKoD7Zw4kgkTbtCDMKn+iQyBFaKBYjNHsWbpcVFhTixP+wPx4FiTTuxQXJZbVWtYLAKhW4RaKOcMKnz
# DATA Kfqilj+ar9R4xk1BS3IlSVUq6MLcpQ1V30ScWEjTBxo8ObsK3BSNthMIRQF0xd5EPMfqQICiAhNidwQaH8xcKpV90+SDv1gMWBv6
# DATA VWOYhlBdTaNK4MglH55qZ2EzB2gLttfWH0j4VtTcK32fSYqs7trAOEawXHXafTASsfgJpkFElMR54rCWpBJJre7kqD0x9Aow9Vwi
# DATA xowCFZBK4hBUYahnmDwdliVB6IyO0tbSlslwkCQqjGvZ6ZwiVHOqrgDOSqvyMRJVRKtaBHFWAxBMcS+W8irNgNUlCmVTh3I7uNAQ
# DATA AWi76aoM9wny8zPPss012q4y6N4kWxkIJ7TuaVUALRtHbDKP1GI90UKruYdQcTSMznYHtJoxOy+PiXeerN5aXFrcHZybWcePh+JQ
# DATA SsmVqLMN7laTmvJEkP+xNXa4IEFxzwmKTF/ZEmbrY1deKgCQW3hHBB1rnJqAiJ9nEBp8g0ABecDsUpHcudyF7mR/AZ9b0ARCKjog
# DATA B+pi0UwRo6hGfwfXFeqWPYUa/hiDiQXvqsk0wFC5nBfNblWJcsqvhMg0JfBKl8I5P6CRb8CO0dYp5SRjkPWR3zKRWRdKSFqU7vy8
# DATA 6GTJ4jetwwzmRmofS28ok3EFsnencLB3VrZb9+ub9fX79fUdyc+kNicHZHRahnrKTW9EDZbDaMfhLPUzYBWrs+oMMMQu3HBTR6ni
# DATA dOmpqhra3zpvo5Aj7KTdZ3Qs2s4BG1Jw76E4c4oD3JvssSR3yUiMkOmv/qqdwSNiCSI6hkxlpFxJ4BggGHl7EBmDiPuwVhorPgGt
# DATA buIJ8EA5TTWMPETmPMCoQzHN1GKkQAOlxINhPDvCsob1yX4t//PT4ZhT37QBmW3INdp3U0Ny86kBLxHbSw7/7X6LGuBG5BrNKpIF
# DATA R/1WHopOHiVVogq0Twnx1eG9WcXp8+oZUEXVjM3ldaaDcuGJ82Jo/ZyzPxighnYsWOv/eIjbVBLJDXmr2THmEnSgTgoGelEY1MvB
# DATA xU1ZHRmkLHFzMWlorDJ4d1vsqOUi96l5ULEa5PnVaU+6HhEGmxPyJzP5rgY85FI9Y5w36UEttj/8fD6e97bCGcuh9FV4fMCQcb9A
# DATA 3rlzULyZbi1A/cVchset+qMNcXZHrcLqxvrba1uP6g74hr24q47rOK13e4+233CUoAdhOSjkHY7ZKj2kjKa1lJX8Km2bnOYyE4LC
# DATA bZF6GcVvaQiXVzl35mE3pY1kXM9ZldE4zRqK6QCgxvOS5RQzE6s4w+f5M6csjWCsrMoaawktABrpnKdiIReP2+pCMTWulksMkJLf
# DATA dsheC7IEErZJ4cZtMAj5Qm4zOOqg98giZn8j11sVe52mYaUae2TJ4EomcAWBpSgETdRyy31A6otZvR/AVYWgHWKgYW4+DW81uJZN
# DATA FjLLUExZ3658MUMt1jg65bgAwSmiSaAK46mTAR20vdgNOszY6AUcSOQZvIKRVJm95J5yvgm0Ojg26nSfq3AkxlTF1uzQuJkhGSZs
# DATA bjZkLoykC5NrhhJoqlcWEdAldnI6ncqt3+CUVS/tl2KMVfm2DY2UBsahJeKc0rjtNeXK5YpEXxIBzPT590X1ol0PK5pMPHnp9S6L
# DATA MeIAQgg7CvLKesZUWmh53XQNpWxRZtRx2lyWmFNrhfJmO0nYcVQSBIMF4oFnX/yGkRa/UZ+DeIL70jiQiGnQ2bSVOjnDP9mLqfU8
# DATA cnL5ZRRnnVjXNVtm22KbqxXckW9VyPjvyHRlFs2G6O/YDQUhx7HBE00n1hbDd6xxgGsUEQbxV0nvZ93ob6O7d+7cujuLN3p9/YeG
# DATA LKSdUsGToweK6H5hHP84EAZeKxihAeXmzd1K9u/idyijSZa+DmJJKo88xCTlsFmzHDbNaXIcNO3NizKmEV3LfGCrj7d3WtuP722v
# DATA bq1tYojQVv3xdp37BuoQKlowjt2Bsui9XDgM2T2dEBgznp3jkiyZ3X68qKVieclP7/yf1kyTQ7VI0xjORRe0q2TZ2BliQgNpmgeY
# DATA zIG2VidaKgwTvRswXpQxXHQg0aF27O3r+vxR8OvLRVHnO2WmBMiljI2PyMGNaciGNBvcgKYDQWmvBCsMKieSxpSeiDPyen2VF/J/
# DATA fby25Z6W09rgOR/A1HTygHXY+v6ZsxbSa8GchZkCn5b85s/EUauq2owHr0AiLfvEmIIeEszhcn6ekVMtdVIhmXOOheM5j8nBEgJH
# DATA dzxpMa9tMWNN/MhkYhell0g26Fpz0gfeMw+4zObcf9nfEhpMQE0jF4/yEHCdyeR4PKaB+CGVhkQfwIb3k1YH3uPFcn/j3XWx8O/X
# DATA W/cebqz+oH5fjJbY6UBYx1LBfx5Mx/hjzqXzUG5PfT8tu2cKxfh0odPqyc3dfS/waGYKP9oG9cO8ERTTM8TN5AmI0pi5mmmAiiW3
# DATA K6qZRoo53mAvkzMwrfRQ5kg62XKn0H6aL9FUHnveX5ANL3t151jE34RV6/JWqpntYVlWrW8oK+GrsBdTxtOkK2ZRfOmfvomHPiOc
# DATA SEbDJF2Iz6a7w34f6ovIoaAy95/e5hOyaF2dLfHqrYOXtE5ejS3R2v6v3Pblb73z84Wz2DWFSaTsabsTskxfqNFHLnDOmGZRy5+t
# DATA 8vK2t0vYFTItZd94Hq+gU+S0xJOmU+Rs9qvZ7WIvY67JbbTws+plqN/9kArfgGDZy+x7WQY4LlwZ1rCc/K+nGQtnGvAUE6MBJ/8S
# DATA xrPLmZFkpkCuxcm4nJl37yrsQ5fNyXdtW8qwLX3bCQtTGZ2Zr5Do6mRsaxgdQV/H/qWgeNJTqfg9HH4hvUNcLWXBra6o4w8Nt/OQ
# DATA 7cA/kSAYhNKRkktsjZxShs9Oa7EENomnI5fkhCthXIoQJsXcVZ0Zcw09h0RahgwbRiZH1DEwYnscKu3B/tFwPN2J8/7aVn0VECzQ
# DATA h6T+aHPnPR1H2ZPwADPYMiyrjJLqJKSE0Rkh8iNAXNEAZcV6XqLNaCsBp10VI6NIR/ng5guF2dr4kVEokaQR3i5jlcOBw3Zbatqr
# DATA XfbULS+toxuPVtY8VSXarfMjuJImvdef0DmpD7HTNVFAhfGk5cGTZxGtGnJGZZwvWtSMKWLgUf8URn7m2Jx+ctWtyJw5ib4gZu7v
# DATA BHW06j9a297Zjr2lSKobZjXpqhdif5bepXdgdd+nctPjd0XH1Iy7zBOj9nj/qPekyydbLgvdbqPhYL/7pkxAb6jTXo1OBgic0NU1
# DATA 9iBrTHvAcRhdMKZQ4pi9MSx77eTL9aWpZFTDZnSxNorOpaPx2EI2SIJzBdieCR0RKOayyFouUgXuE3LQFuQR/sRyBtPPZ3e9RHBc
# DATA reH7xkjol/ePxIsFfK+YgQFupXITj/DWofX3AUV97WgyGVUXNNB79dYihbqFHoZplsugMtYwwSEdkm+hLpnttgBpzuz4XSM6sQqe
# DATA VYLmkzL4ZY66FJwpxFRUn1SjhuUOoqoqOor3eIS4QOL5g3hp+fXKovjfUvUMrp5jiIyrqSemA2+cOWARJG6Vx8N+mnuJW9Lw8JAC
# DATA m8/izriH6YjJSFmWOqDhSOoPz+Lj9rMymN7hoaXFY9JBPitzf+Nb8blbAcWc7h9199/HEiZi7KCr8eqj+yhdCqpDnor/HnQBSeEG
# DATA z7seDBiFBTS2Cll5gcq8UawI7jMojGt/K8PNMSXquDJ8/63F6lKxWNlHYIZC0XlC3GLkBFGgkGig6XeQyXNgs74geBtwKXFhaZmC
# DATA UceT1qg77g3Bky5eXkzi8/O0zRVGvCEnSxzjpgJ7wNGOvtoW6jMZ5O45EdG0+PNM0fG6abwduG3jyzJYgiEYVOpsS21C9mfrjTP1
# DATA hmjFuXoLmgTZc2CytL8hd4EL0E1zZYs0Za21kHRclRSzLxd3VvQ6aBjYZeSZxQToYnW5srRU+a4QUUa9QTfOwRSUwRNG58HG/fq9
# DATA xw/g4WMxfD04t032R7XFGEdR8oP4jcXqG8jwbt++VRX/GV8XTjojpGIZERfiN3qY0CesGopMq46HSqYsQxhsdQH+1ddoZKoLrAe2
# DATA vNdpzGQTaKR0SZIszHLw2vk0nkzCVFkKU+Kw4Kr3vxn3O4d72f7FVQRTKfiU4piw3SgAf14C3StakBX05fwlYHpSPQJNjVqmMjRV
# DATA 759Dg9qZrlGQhzNbtxlUROW2iZ27kU2ELGpDyjHaMyYvr/JOP04QVEgm9a2sjA9PYLVu4p2ChL4DhUGrJWav1Soab1YEfbfa/Eoh
# DATA VhHuQLOEulxrxEqfXtYw0ATSgu79MUH5TPjQw5oMbX85GXcVXy6fjPt8h08DZQAmxx0MxCq1dyt/SjyqCHph+Ag8SZY5aBWZ10nS
# DATA LQPf0b+oJJKNXMwDuRWGMBuaGSNTLgP5iqchCre2iSow6QBjSJemk73tQBSjRI/IgakJd60hssdD91j2tXdspyGlop5hmWxVoc6R
# DATA AcUEewh3EMRQ7Xos7iRo0sdn8Q88nWjEKfhVscEUgpTiokyg11rn5HiUFIIA41guaTjwq4Fnjr9NPtkdJIK8Wu1kv9djiGmW5ftZ
# DATA LezGluIXje74MCnZxAygK5i+To65GDx9BV5O8lxqGrFqkdOCkq3tAl9M1Fy57SmquVCvOhY8PfQSKH7aEPN5Ab8rCx29lOo0GejU
# DATA lLnAZZ1BHRIATLX2MhPu8oyM+lzwZneUDH0bjTcrRy7RKoNtZTTIwAt22wIXL1+x5pAmgEnYAz3nKPAvgzAz2yG5u9t7qbuerVZj
# DATA 0aAS1m2K4cusVFnGQILGI8bzaoD+WUiHR2JdOeEcGGrx7O7KTdHInMwKf29i0Wmzk3chZlerN+CqI/qC6SK76tkZ0bSmWDu+B6Kv
# DATA nKFTmlVMXyfkXkmp7SGmzfKjDG62xfNLrB29PfvASZ5dwu+FGk5pomgsNrMrNESAtLOlQe7Sb/4qZkuLX25XNapR2jzJkk1LuUTY
# DATA yiY5jbklRF3RsBaajVotbFKrBeuw1eIWwRwnvcPBCQIrFuBru1/ZXnuwU996VIr073ceb5qJ5uk6/SlQAaWIU7HMt8RJ7FTrWnz/
# DATA F5K95y7t/EniwvZpImi1DrVoV07QsAyfdEfj7kHvWYb/pw3Va6XpVaCGuRJjBponjsIJZkR30Z7TpRrRoot/ji7+/OLnF59e/OHi
# DATA K/HvH6MXH774SFx4Ln5+/uJ/XHwawfUXH4nHLr6++OTii4svX/zmxT+KR+H+b6OLL+DOc3z5y4vPK9HF/yueeS6K+/zFR/D284tP
# DATA oPwXH1rPRfB/qPjzi48vnosnv3rxK6j8v4tH/njxZbSyuVYWV78WZUFNz9+Edv3ixT9BQeL6x+L7b8Sv56IFToOfY4NF+RefXfwJ
# DATA X8YCKu4pm3S4K6ur9e3t1tsraw95QP5NlPW1aNSn4u8XUFqufnOlf8aX/yiep0ojs7gXv8YReWdnZ3O7rMelFInHv8Ze/EIU+RV/
# DATA /7W4Tq99KCr8TXj0nsPoReZAOcPx4leyA38WPz8UT8EU/YsYOHoMGvuFar41Zi9+5Y0Zuqy33hZj1XoEsT33wGC09sOVnToO3f+X
# DATA MnnYQdHuP8BPOe1fwQiIi0B5z6G/ZGXBzkEj8JLRycW7i4ui6f+PLFaOOP5+Lhoueuw1WBokdcOxoQ6Jfn3xuxe/EnNLNDgLWUbY
# DATA PBw0HMw/cat+h/39VHxduhv9oHcvtWE6PiDQrrSl8zvx5TNo5y/Ec5+X8C5W/yUQ5ufy93MeRiTAagT67aS6wD6H3Wft41EfvQG9
# DATA xiGFctMsZvF/UQ2iVYJUfw/EY7cMK/tUjOYvsOIPxcNYlpg3fvVLnq4vX/waKN0tAGn0z9iTX198Jor5I45E+2QyNFt5ns6UJRtE
# DATA FyrNoYX8cPGvomSYpueCS3zuMY7ASuHJ/AwpEFbiLzOWtfj6P6OLP4g5+TnS9pc4E1+Ip74S5PP5xe/xDtX9G2BnoqwvcHollQmu
# DATA 9itRpGgC3BX3BFF+VIFN42+uP395n0lfyECn32wdi+Jz9/Zt/Cs+zt/l5dtLd+U1vv760vLdv4kWv40BOAHVm6jy/9D5v3Hjxmp3
# DATA PKFQ7G7ETkoghXNeWW38Jt1i92m0JS1x0tGLwiQwaLt3jOdZqQ2Wv6kg0uXJa3B+kt+HyRzGEYE1p9/bi/gyHC7kI2NVmBYp1ZVT
# DATA 9VWw0BGcL+aoQJaOZYF0li5Zhq0WXUxKEZ5oWMktjgKDJOkX5uFgUEKQUw7LPWj3+nBuYyZdi4Uk8inwSMHrfo78UPLCzbo4CADn
# DATA FTz38xf/nbktsGrmlSyPgbCAG8fX8KDYGUlks2S4z5HZiio+gqLEU1/g1v48dpHpDYFbdL7QiLkn4IcIfYFEjpAarQZdEoe19mgC
# DATA vRmeTOAiWRwVqvUdw+0FccTJLrA/7GRlkXNGKICkXSGMK+nMqCmwNWr3xoWjYTJhOA99q0TJg8ypS2qx8gck7yv5JttbxNvgm9Z7
# DATA QhFCeFg1iiyyukYUbCDm43nOetWOsQcntn3ESxQ784iiJvF3vDvYHe8uxlNVtHRgQcEHiIS3aClfCpEiQmEOhEcQp1l8FLIHnhc+
# DATA f/EPQAwgYH6Mrwgq8fNMjwwkCeiVDwGwtLh8O5rHP1Mb/O8+7bFowBSsGg8iiGy86FtZip0oyX1uipZC5vglCJfRo949lepvq9vu
# DATA oCdUlAxddgRT3/3pCbjHgHM4uNCeJIxZK1GMwfYBNFRRBNAiQhdzjN/Ai1NcJdXE3iko/Itqoq2rFMzCfCB+dmfxu2iMGwzBzwG+
# DATA oW9Gd4AmlTfu3kYHG2QUqlrZqw1Ryvb2QxltkkQdzFiFmKa9BDEJwFdowrj5b4plAmoiMZGDn3XHQ5nVgIJL+HlasSph1V7cGXYT
# DATA wjcwl00sHSGn9gTWjvilF5/dl5zBxiYqj8cpg2QEEuMnwBaBihzZ/PewFoC26ET3PNt18yrKV3wAxgFXeWCvKFhcSI8Z2kKsezJo
# DATA 17b3XOVcvfw8zTBX9hkYzkEg4dM5E466H8MuZYyo4AbiynM8Aj33ziY5OOW30gpOKEWyRNInEgDxAQyClvzAv2mL/Jk0cL0awTxJ
# DATA GIYk2htOjqKt7RVcsPXV+9srb4oNilPkHIOLIN49HnZO+j3EzDHY1ehkr9/bB0RjjwjELcHGLHoI8RtmZoGSRvJ1cUvS06gNqU7I
# DATA /JskVVmm5Jfa4dho3Cs1p5LMVflvni5C7xuwHYhp+FrIPh+hsPOR1I2hwi4k9Lz4hfTDBHNtcKD0akHLeoe8BJyxqnS6IMgUvFRG
# DATA oqwKPgaT3JoMW4l4cNBJClihTA5Wo+RgS01IPSkJozIYPi1I2qicTPaLFfglWnE8KkzhXSjvfRGh3u2PNAp8xA8JfnBW/yc4rX9F
# DATA 6s3nL/4RVRIfvvitnQUpsAeqIJLR6XSBy7B8pcleelu9nBjH09kFU5bEEHGCOhZiKCNReEjGw7kRnC7+Fw0diky/x0YljuyFHEXJ
# DATA XoaQpVQ9YoA/FDT8JWpF/hh7TQ/4BIe8gI0XPD9gGDOg60IMObL2j8SOUxl1j8l+1HsCCTvhJwso/Y7OR2W6f2AphvWE8lDKWhfg
# DATA tgV7MlOe4ov/H5Vdn+Lm+qkl6IEAaMuzpkjojql4/U94uFGjinKiIc+KDkqE9JEln1Gr/ajhgNnExgcEAVIM0M/EmsdBIs7g9Lk9
# DATA GR739rkud+BUOZYthM0f+asVXXPDTrNmyUAsxLKSlKi5kQxk4yxWNumlh5J63R45/XSj0OyH0SdJPi+TIcnEp4QqCEmR+IAu1gno
# DATA O0ewxmsYfUeu8whDfNB7Vosrk35SjgOziXDJw6Ry0AHOXzAriZ/uxWhYEiy92z52s2bBNTZceh0znjjonyRHThgg1JecDvYL8hnR
# DATA h8GwYERzDxPlk0+TjkHutC4hUrFvdAG5G0qMqXPFPFrB5iWF4+7kaNgpMQ6Cg8BnpiinB6zoMpmJ3DgRwhX/UHj31hu3A7eBn0X/
# DATA JVocLr7+ehaPvb++bba5KniB2Mr/oIwdxtEPuOna+ppiHBHaCKStBNnCXXGmcjDHTFVShZBW2NVQQ4pJDDXzVWIdsNMPDgtxozNI
# DATA mruD+CZ20/DOkPPV7WNGakiCodxWxTvKR687Pu5NKPS+cAZ3Wvv94UnnoN8Gk/6oR1bvGAEDaN7IC0E9xAl/6N3D/SG9xm+pqUt5
# DATA VaaAoHZSwgm3Ed1jTnIUaByIgUYiCrM3RrFKHjJqAslPPW0k236C7ihiRIHF8Y8x/1D5O6iQCiacmJZf4uKfgTiU4ZaoSGwXL/6B
# DATA BPgv0dCL+8/v2ADyFR/oBA2WlfrsOVky4ZHYQYYz4f5kXxmeJ7dI8S9I0p9efCYqA4vVh9oA9wvc8IzFYNXP7O4yIUQW26XSIES3
# DATA 8pNhb1A4iM/ePwf7+RPw0idXlJI1/DK7RwVhFTH3LvMacDY3pDakoFIk2U4OQTCkhLOpGKxgtvMj1mIEgBqJQcexAQ1Zublbbt78
# DATA vr5SMcEjm2fLJUgciqVNF1/SVLa0aDRPPxKcAf2bYw6QoNbGN/HvzRhjIZDqZUfMNLE42/1Eo4Pae64u3Htcfl140h4v9Ht7OhXw
# DATA gri8YMmFaQ8ZsqLME6S4KFV9U87UTQwAiW+K127GfhyIHUZm5B1ytR1G30TJCamj82tPHB+x6GYNWcpN4GJE3VhsMW9zy1MTJxlO
# DATA TOZZwwySkW7xtEbgNDeWqX7EQsDSdYq+AAnrPCrt/eNuuUHE22woxFOACuICp/Mah2gF10GXhz/BOfEjZHZ/spgdt4nEAmqsH1+u
# DATA Ndr4RKZGe4bFpHggWp8/wSPq59HK6qO6UvcmaPQWm9mouy8OiGISSWfyrLu/jUltfnoyBP/GCHQmHfR13J+QbiY56vb78j7pT4Qg
# DATA 2B7RLoYd0TGSu7tAQ7viExuRkzfo4g3z2mtw7bXXuIUGfVByKm4w/42LC5IWbsYyiNBOkBo3Hg96EyFr3DciIba6tiFt5+G2eUbe
# DATA HawcCFmmxhFf5SGIiF32sIs4XJpr2x2824bdIvgs8iarMRySI9qzA4EEQkhKjobiuceP2sn7tUUh3e0O1OjXbghGR2N6M76xC0oi
# DATA 3qju3r59iQHCxZNreOTAGIMi1pUYtHYf+tTYgZLEWxuD1baQwzvtcW2+LP4XLd4qLd2pLi5WgU9ZXd8ShCX2zZ91O/e7/fbpdne/
# DATA dusuPLUJSvkEDgO1idhjsfw1smw2aXS7nXunNWx8ogbWGYtAaMylomJyBcRILAmKZBmhSs+UMxTQAcZfAL4JqfcmRypWcywlWcNX
# DATA tWGEcphaafGT9YaWLyvt6hjIQpnerDCRhKECVdQYfMVOm7kuRn4UyE1ljfNvSpmWgydrMrOy/6TF+U/GOCjuW6C0GoVDSxx3VDXg
# DATA hhuzq+1qV6R1uV2x9F3tCmq82nYkN7TJ9IH13JVHp5bTtFTVTa/GdFWfrU6DhIyqjRNouyKFQVEyn0LbFVOEDhfshKeSoGn2hEVN
# DATA s/xLd4PIu2ol5oVxU5u2+Eo7YchRmMEkDWhrcnGuEKyif1ZMIRled7Yk+mr0g253hJZKiV8Uya0YT9yQ03uw3z8BtPMIPDP2hpM4
# DATA ifqARsAHkqTiZ0lvxJO+DCLlZVk1BtNazRTsyZ0yjeEVLRQUeclbz8K6NJ+x02XSRsDDZIFQhpVNJOgaSZgn/SSQz53lF/BTIsA2
# DATA oycou1h3oc0hjKegzELmha9f/AMdH1/8T3LMwAMmGufhgCl2ZicFELmhiyobVmOaxTfNW9CSZg438ine3WH3ati6PU9rSzFyKe9r
# DATA sL7/hABLMIErq8hIJBMvP+nBccXgBzrloEQg6Ub94WHFcdmPL/7VcGwRI1oVByjDrxEh+XTu0S61Xfecdbux6RLDDovoYrO2vlbS
# DATA DhXi/2xuh4hd6EjNSKWW7nS59H+ii+LJwdPW4Ul73PkGvQCz/f+Wlu/cXbb9/5YWby0tXvv/fUv+fztdsG23x70+AD4kYGiBvKGM
# DATA Q/T47XeFFIvZdHk7KpH+vTegpLNgiRhTgunTLBfAg/3BpD+Dv19ydDLpqRcoXmY2D0D+DdhFUsGFDjsU4TXFb47c/sLecWLzdxzl
# DATA bt/J9rroDp7Uzubnh4lMEiD214errZWH6DK/aih8p/rZbZFHo7GPgY/YJ2TVfPEhnLZ1BMTn0uaG4Rji39/CRfGKmNY3owA/PRBC
# DATA 11PAqbr4GHxkMJ7gFy9+E0/14RNj1jK2Q5kPREIQHvXQTGkM8ibabix0LRvpl63X8GblaVswaDnYd24v5gHUpDcnoKweQIuK6QkF
# DATA ApUsLXow+0bjd+ip+rORjVanC3u/1++7QJK6lixzmm1Io1OmVjBJO06qdtqnj2z9NJhi0fr6EerQgRy+VAFCgky0hfslLHlimwla
# DATA 8sCoRuZvs3zscT5r31+XsW/c3RsOJy3JTgti2EqsItufiOORWGRCohn2hSRTY5WLp/otw1jLEkACOhn0JrVUBY33IuLDalWWpjyq
# DATA 90po7wvLDyMnBXL9udwrjtvj91GzTi8R6guBZcSsedxBtDwx3GV08PrJcE8scNFpwOYbDZ+Kl/rDJIHh6/fe70pFpTiLTcbtQdKD
# DATA bQ8Plq7mUYziy6sdmRPA1JXSVGQ4UbgInd1bNEOMmtQhQnuUqtBUiEWQp6LTo6ysk6M6+lHUZHoPGsEipbXaHaTqDe0STc0hgMrx
# DATA qIhCbkScM1fshe29ftfQMm4Ok0lt4SQZL+z1Bgvj46h8EHnNsKpJU9EhIlT5BA5AhprO0FaiR7yxoGJKoS7IHo76UiXmPUVNjmkt
# DATA VTDPuTVP1EpIG4FCk6xV+vPwVkZBvlUmzimsAIXybkdukKWIgpZF0zgMoSuGT5zD+dfTo97+UY1kpgr+KEmpzEwcJl4nZEHMPkXS
# DATA EG+lWJq4Kb8BCKO9pxNO8MFT8RDWUIjFD9vMIC54OzgXaG/17NBco7FGPieRcpq+Px7eqKArXwLbASUiOUkgrzgNuWWhyKiX25lR
# DATA YqC8EG/795BIxY5PX3M08ifsIyV42ptSejbC8f5MscAXX/EYSluIGl6+UBZjZD0iiNJ9SFyyZ0IWxhoS9dSUbnGEo8O1paP0x9gt
# DATA Ei3VRXDcdAOLaSyU44ffkU4vaY+PW8B/wYOCSRWJzt4Di6FNkCGrxWKMUNMW2PqC2KXM+lcEj5Hly1RyIFuAzg1UGFIIrkQrEchx
# DATA goNJlNQxoK6iHy+oKvpRjx3wDZbRcSFv94f9PgMslcu4G2PbiLeXy4L9EM3VEBdSMzpxD3cYSCsyEtRzWlvZ3z8Zt/fRdrEE2jJa
# DATA ODobueRUzWIwdYZcacYLMBHGG9PWjyfbGBpNbKw49x2L8Xp61B0w2DwHj7V7fUNzGW6M3XrTpJrBJXKu4jSS18sW3cLZC/nnYvF+
# DATA DuGvH9u0ffHpmxH5J6FP8x+lBTZVhEF+wDfkxa+hCDCTglM0ekBaYLRqZRSK9niZWxJjh+EaAIQ6ZdP5xjHaciKRBd9lWorhDCEO
# DATA 2DXVoq06wFzfr2/lAv/iYqhLSYV/NpaqTYVFJa9Vl5qgdgWU/bhJekTzvskyZanMMilYjItZbDpm82mir3Z6e37xO3RwByryLeNf
# DATA KC1/0XPjixfEtDsCOvgQVPrD/fe9cxk4wiOEyYBPkOLXRmt1q76yE31AP7buv7slv69vvL3x8OHGu5akQuj9Qmwcn4wACkfikxyM
# DATA 4fTiOLYiVr4DfrK2vmNin2Rjofh4KDINgH6jtfZg3VXa/qB7ujcU4tGabGmhmA3JMlOrwggtxqiw4Xv6sRSmyRgzUICJ06a4WIB/
# DATA SnwFgFVa9R9laKY9WVADkr28hcEbzAywmFgJMSjgiP8wnPXNdP73NaIhvPgHjLghXhnWRsW22cNcTobhYzZ7RgbYTdjkYNaqjA6m
# DATA 7QKDef8J1Wq/StWhBTooJYr4L83GQIlqyu1DcEX8hkwAmfr/pcU7d2/fcvX/ry9ex/9/K59XX1EHb8hAPjqdHA0Ht+Zu3LjxkFO3
# DATA QyYgohLppFaBdcKp3imNO2Y4QDg4yGswHp4cHqFEqKTm3IaBo3YCBgH187i9T5YCAH5BPQZsOXQT9L6AzLIFMcHJ5B3BGvtXAS8g
# DATA REj1HVytJlRtuvEBeIZlbcDKTsZ9UVdlTK2TdXJjS3AbNo451QDiPUYt2uEBsYmDdxjzfI6yk6NBne31LXT1F5KckSNhbvXhGpyY
# DATA cM77MMGkcpESRjy3urG+IwSx+hZgbe1sbTzEx20xBJSp42E/ntuub/1wbbVun8EYpA4pRqkR5x6vr+20tjY2drRsE3IWm9t8vAUp
# DATA PCARaUqZ5SdLouadlQf1bQyRQi0GZ3fpDJ8OUJGDkVKUZJJhaCnrRcypPU/5BXDm6A3EVDJobe9A3tkX5DwQLxTnHq38qPVw40Hr
# DATA 3ns7WKURNq/UtpRCajw8FGOdcHacsZxpQVCAoYho9qWo+0SHx4hVsQnhk8lRtAcmNrGOxDiM6JmkxNk9pFwqxegEj8ntpxGToYwE
# DATA hzVG5zeiuBooNVs9yPiIF1gZRUduO8GGlUcVPVxg+SjEbJ7xBVabGOkEWTvDLhyiPpnFXDZC6h/0Q2kKG6O8w64MhOaJFqXgmOik
# DATA PpxDi2adcOThiNnt+Jqbx0g3fnafB1v17W1b7HY6TDlS5LyiSkH2y8m5ORiCWgwjQOGfQuD8LYuxRlhbDVjyAeTz9eHkbSAHJ5rM
# DATA KOAsxlFC/xzKrIF/UZ3a7awAxrdoEZyokZIASR1B0hnKJTGg5MU6edIboi5OVtDg0psKvQBeEsxCLKkupqEBHiQINZHaEAAOJK8m
# DATA QbBgPtS+ULDwngr5MlFIBTSnFTAgPytgTRBBa12VjSr6vW8YvWg25IPg+nTcflZYLOFUlN2+6JFpFr0iK8RZqC01HlH7tZoolV7E
# DATA ZYxzCE5pEKKw+2xxsbz7bOlg99nrB+LLdw+anDINny2KM+jyYnPO7gRPDLS7ELh6M2qcxW09j1gSwOgTE6EHxW/8e94sNsrLt6tu
# DATA HZyFcIWyzIuC5kKZ+zCnIb8T8mmlUlzuRv5dVYfh+LzAdozH5zxNbTjVa3C9TF+gDs8zFqp9wlBnCtPDSnpTFdPbGF7pSLbiukPF
# DATA znpS2otRv8vRVnrARkcIk87en/xIzAMMuzwl6FYNsVmvz1U9KzdkGwDf8EwWz5us6JqoLnEzx6KOQC4/2KS5SGtRuv57gNVKTF1w
# DATA bv02ntblZRq3Bo5btRlM06iHAN1RCrzck5Pjgiq0gQU2M8sWzKEwlUcU/VSj6JyhGlGLFqtBlw93rjgTWB9NimB5UT5znV4y6rdP
# DATA ozZG1LUhN0N0YzFisIEbFdf/IJtkDa9AL5WtEFUNUtabh0egciNZg7GCvE1I1jejJXljVQw98J1+d1CgcQ1l8EDS3Z5gRg3rWU5c
# DATA x+SPB2yswk3r1B3vE39bWlwMvEMEQI2bx2cWzFrcJiXGtmgsGX2Z0m9IZlkNs1Cn0G6/PUogxQnOlnjJosqCUc+BIIfkiCoieegp
# DATA EGGwJbh9Fb0eQET4MTRkS1KXUa+8ZG73/pZyLtj5fl+QgiUPGU6WUlksiIUYv0T46A8PmemzpwPvuZAzFVIVBTJySq6CKS/8nJB5
# DATA oyvXBuh4rxC8RHG6lBzJ2GZLv8YyoJluRoXfH3TC6tV3tzbWH74ndaqWsrX+o9WHmcpWD6FAiWLAJ/0smVWXsarnISgXGg+nBCv6
# DATA zJ0qPXkVgiuSYZfqspVglPx+9R0KHg8ADshnrAS6aagIYkT2+5DC+KDj+kEZXEqrVg86HNfv02ULqbtAByA+W0Gcx0QHgfLhiKSd
# DATA QtwAGYHy6k3GB7iDx6+9V37tuPxaZ+e1d6qvPaq+tv33Mbn2VQ6PaY9HMaKJXgl0DoGUWfCLqiIviVhF1MYnk4PyGxCNCj1PajG7
# DATA eUgZhNskPY/8bjEaE1Na11ifNtHkosqVzc36+n2XFFMdrNRwg0aVWlp1HeBTxj9mCGqyDUlccaWchjxayrODbhbzlixO4BAmCYh7
# DATA cGTKpjCDiVHeOYlu5bEyuSxShxgHJ5UTMgP8dkeKFwjcsvgs86vsoTHFWRohqTQxeofubtric0Wc3TqHg0bl8frKD8UwrNx7WI9T
# DATA WbBsiz8100xfW/fNVSDpXv9eR0z7fI6GYwkrgkFP9iwfCx7AEEjoNwiYGfRcwG/QcUKpbLfWtrfqDwqyEIm1kRrFkmMU9QngZLDf
# DATA poOGWT5DfViKLdsoR61Put33pUDjvV+233e6COqpmiwHThsF++kAjaYacLJ7TMHA+KLCcJD9NkuC9oh/wZg8Qae3wh7y7MYyHVjU
# DATA E40qPDYWUluHHwEBmB4C128uh8HD0ll9Rmu6gw6fZGCQIdtsYRyX4QOMGhANouY8g9JHP6i/h7di8jzX47zXPewNBikF3as/WFvP
# DATA XRSgF1CbYMtHQA9dOijf8CZ5Wgi54Hv6rrzm0CsPVNzYqt9fWd2p34+MNjRxDxZPNLhcwHYqsvpCHH8Ej0o0ppW15vmuBITyz7GW
# DATA QYtOrw3KYyKP37MqANTxycy9XIvOZI2UubOkOCPnZZU/A6n2WMyhLIQGT5WX5KEftMpQFeZOlDcrh/3hXiGel0qNRvXubdAX4UPq
# DATA qWDNiZBQvLdvLWvoMKoSxE+uPEObgCAutioB3/FYnWFmxXfoyGOI8bitB/idMd7gRkJmDSyiYbzeLBav/KAMY6H3IEMa73WzhiS4
# DATA IYUSJl9qe3qZLSpt10ndrzK2IcbnmPQGJ925QKCLkcI6nf/nZJ/m6YjQUpE2K8Cc4VwkuN2Pd5P5wlvV7jMwju0mN4tvFRgSptU0
# DATA 0GOa80XxYA0erswXv2NnrQZjTeVRsRrW+WjOStznA6CTp4LUP0C+8gFLeR/owMgPAGPprfe7px/AlglKMohZ/iBp9ycfdBKEDoDO
# DATA NJaaWPNayijLJUYPLzcNjzdM0b17YzeOi8FXRcNBIYIlFKO/rUW3q6kBSg5PpXfcNeUJkt6CoWIQRWQI2ozCGbUf0Z/wG9xi7h7g
# DATA C8QGcANymn6OmJE1cbUkkV7oRG+sRdpv4I/yqae6SsYm1JQxKLyNSxV+4a3ecbHQPpkciSX+M1QlCkJpVGtNIq49QQDd8QdiInv7
# DATA RaCx3W3ApBnHu0tG2eam6tYQcx2isMYNwbPe2t2ziFNc366vbtV3Pthc2d5+d2Pr/geY7uUD3jZbb4l98wPxwP36+s7aysMPVjbX
# DATA 6NrK4513NrbW/n4F0iIV3UK5MtWZYuPHu+PdQfNmHM/WgelCRWM32d1uzr8lap0mynzwnWJcShUOspqxu9c9/TujkyYEVNrvvdim
# DATA gazyCwDLI15v8l9Rxs1KuTlfXViAoUsWvl9t3qzSt+bN73tj+P3s1j9b2tttNBbLbzXnG1F5Qfz7/fJ/k9Yi7z0J6bV/1B639yHA
# DATA GoF51C+xnvBJUJCaFyE+YhKD3CaYlH4bF9Ot5Yh8HK0br9SipeXXs0RWJdDd5+NixDk7E4r6bicTQnKvRDtHXaWwtVR3pKkEzxHC
# DATA ake3igrA8LE8aGup5clPHIXlV8rcOyHdMLwBkCOysXBJfj/nw20fEHsnLeWI0mI/lYK2wG+RETw6PpmA93H0EF9BDPoStHMg2NEE
# DATA GwzeE+QkIH62JwQ8H03ah4bpfTRMenxU1tGeJPJs1R+tr6xCyqmt+ubG9trOxtZ7lBd4MjluDxYU6k1ZNde1n6Viowk6X3B+A22q
# DATA 5uQzim/VH9ZXtusq2lOa9dhppaAVT7FMxCR2usqhkEpO9sCldgFrXDjTFZ8vSM+gBZqLt5RbRwtdN2pnrpf+ueEETzhlSe0sXtmH
# DATA fQjUIuDAAQEpgI/6ZNDh6m+iRFuCzO2i3PIqGwirIJCX9+FaHIjRjR8LKiyvHHJebD0F5jkiPqc3DcdP9t4pKCcPI2UGCGHjbjIa
# DATA DpKudwLl6yQTLd+5y54kcMRUcw3bn3gcrOL6iUtNII68jWYCBZtEZWzDKrcuoF5ehmLEUsA+YjGM6tE+RKWWpuSCU6t4grd+9hVx
# DATA yPzJbkfwdPkP8Mn2oROtObbr7IzbB2Br6SVYHqbW9B4aiR1dpqa2nrxMxzmvA/QFvNCtsC++xgxJPkniTTVlJkyBKDwq1qCILRf/
# DATA Ft8Sw2OWPKUTP6xvbQupQSnfxnjunpwI1l04bo8AUZXLk6DnkMlLoyQNTgvwEtDp0u3Xb79x6+7t18mSAVfFToRFXqYtPHbUpJtR
# DATA YbFUFOugcDsq4+qgcnXYrOVOU8202ISPXUGfbtSEj1MAhVnjxwHCuJwBO/eOtYoRV1qi6uYahu0dSETIVMXyv7F6LUT+MNHkX7xm
# DATA XTzgWAYPK3tSzESpoJRGfv748dp9fhXFC/yac2X918f17Z30diXi0sh0Q2nJiPljsevIX5zkVkEBV6d4v7EDRMAJbM7A3Ra/bROZ
# DATA 6HOW7im/Qvzx+vbK2/XW5srOO7HVonx2TfmwZ9X0vfr0mClK0oNlQLPSNdQeu2hY+vl0QCyDSFRRJVRTuZZMoyL1vbHYdJR+FCyK
# DATA ZjkzPbh6o0h8fWVzs0VHKRSrQxhf4Olci6gnDJ9l6pOUosbqmxFCAXoIW+X6Y11rDY4QB4DweXb39rnUNLCGwe+SVAQgTC7lATIA
# DATA ZJmN0NOgd721nElEj9a2t9fWH8gB4F0ZtBSA+Xrc3q8Muk+5OAX/W4rY67Yk3a8ryVFbSB4ojXV6hyD6FQO+Y+l0XxLiOyldq1T9
# DATA uYPiLQsCmiqYC7fo5THgGTKkvsREEGQXY4UM3pCAg+AeiKHaeubAeQVRx9iRXXASxgQsxE+G/ZPjLjgCNywXQeUd2cDXSRWF3yB5
# DATA E5XYOwgqVwrGEsAnmTlTHie4IGUkBE1E1y/PARtYTN7SlQLFd+OWjZUbeTUuCqlkuVlsGpoetQzF7J2O4OAV7/UGJsQjAcIxsylq
# DATA wMeqXyW7V7cgTkDcB1Z1PhfyXjC9DGCraMiGNEPRmxa9c1WtRxuP13eg4rcfrq3uBJKhcfGO4Q5nT+q9ZK0hSre3FokIbFQghwT1
# DATA 7qaXtMpPkZZAPeVFWEHs01cluRR82tFFUMxKr4NwBOxkWUVz7qx5n3jqOGG4LCSKURPLP899wFcA3O12WryR4sbQOTkeJQVpjy6m
# DATA olpwwHZhCuYrKAnEER8IG3IVRwXiL6g3kG6dEt3CxcJ1ACl8wNukB4oJE+NWBcBw8EtUvoemd6NrFF0R6hc6glBELL5kjg7cQh2H
# DATA 1ygA74Cqh4MyeybsDvgawtLacLz5sS5CpKsjLxYiDtgocfC5O7Ve6kiNLeBDZZQIP8IQQbJfVxgacbk8GD4VX7g1M5c0ppFKLUEe
# DATA ChAgRUiwoJOfnLLAaEguhgYIAHAB86wPHOtU5T0VvBA3tTcl3UFMZ7sTTQA7hrbVblts2TjcSgeUKmKqxAPpG2dGGgJL1JSy6UsJ
# DATA mBJbk+oKMCodl6GlRxPsNVMwk9d4xMU+0DXlxixxjRt2azn6Xs0WgGrR7cXv3lWY5UfapsC6UcIx3h0jxA7qg8A9P24W/4LkJpmy
# DATA wZeRlI8maqSqKia71eqJFdtqiSb0D8i2bEYsi4uVdLJTj+gjjn7DPOeo6lDkwrp8R3jjHGGW6e57RmHtJ11ut6easIYlqzx+14lP
# DATA 0CHrpC/t+G1Gg3bNbbVrced88o63e0+GdjH0LAgB4KVNEU5s+I+U3ZyeEqxVtiYMP2ER3vrGTmttXRzEH4I3mK5aqomo5EbMvwMw
# DATA Hd4TeljAoYsJRqopwQ3APA9PjxdTuHPgTB/KOCUPmDiwRDmeD0BmjNgVeDpJ+0Akp0Xqb92QLTEkcQYosa/fGHEwUIoiLlaHveXb
# DATA kH4EHs/nuhVWd7iDmrraCjFUhf3DqXHDXMKDz0PxTU+A07DsWWA6ttwQ1SI1fBE1XaMvi7/UNZCnEzlb6WPiCKPYouV3DQlxyLEA
# DATA inAcmVwnD/gAWFy+uYGiG0Jcx5Cu8AzxLIky7TggDHMUY3bSxQOYDHikA54RfxSV9btmIMEiKB5fX15MiVOBdzjuDWusyfhJ9sWo
# DATA CQrdqW9tPd7csTiTajL2TJRCsONCgqqqdgBSuJlYwCQ80RUzqQF3V5070B52CKqZ2AEYnx4gGW6aCpiyjIsjDk6hOT83tis/vJqZ
# DATA 6P5Re+BzT9QZIwEgsgeZEEBh3N4nTJwgh5E3UWdqMM60YK4suW7zPjgI3Hu8/Z7n/3kaCqQi72G/mxVAvDwS4lvvZ11zBVK/i6HJ
# DATA CJVyH/+kuXSmd8RwdSafTvJRNhd9i5wNaTqIMytaUpvcrDubDlVVwcXyfCFRlowjh5DZD8ftTjfH3p7O4ZHhBDmV6BoqIczxp44K
# DATA iWL4tNXpJYhbZkEteR2BEELZTmQXUCGR1nF7IIrrkM0LiXVqPzZXHtRbj9YebKGLCXZnbcviCalrAH6mrAC69Y3SP3uT5945py8e
# DATA Qx0YiuFOic/x995axt4bfFmzTNy41c90r66ZRQ6HQcj6p3fsEhuWXYCza30vY9eaaf7z7xjKkc2Vv2ijgIA6CrPX81A1WY8xuVUt
# DATA bGt9nR4VMxbRGBNX72avyUDEtpNfI5ViU1QphMWYiVTIOrUywrwBGKABYGhCcxxaUnZYCyneUyCGWrVFBaobjL70qP0MlGBAA/CA
# DATA q57Dl+6B8geVcqn1MUgd7Cpa7CuxdAqZsrpjrh8u9DqxZLTiEogOaj+xtEuWo0eI2AqXxKqyCG+KYCaOi1s7LRVBxPJSzQ91mgu7
# DATA e6qdJaeoHnhwHJf55FNunt26e77LD4aiumYg4ZQlbnXYCTSRwVAAUGsLCzDJlqxwSQHhyk+EM7HmS29izqZcrE45YPrbWJ6zIxn9
# DATA PRAD0I8w00sTQa3L4B7oqKVkTFshJ5UW3QJb++MuRz+hRDKdWVJ0HiKh6IA/Y71Abht2Q8y3IHzqttsFLCXMAhrqGNRkVCfxuxgQ
# DATA SFIjDHHRyLVbM4dP71wK7tuYQkPUKIaPfVcsuqrR1/KrHAPdlmZIDrkSifelJN8rP0e8lPgW2jyUGPYyPJkcowIRriptPAG2NlYf
# DATA rum++elXaceVqkrEtQGf0LiZMZvoD8EF01ymlYtr0lQuqO/N8E7oyEbzlPQlLBOcgkMBDFCnN6gZb96v/3D98cOHeAfkArn+KN+U
# DATA +hkSIV5fWlwMy+AZy3p149Hmw/oO7vz20s5HDxpaRsoTOlP6jHFUl5NwegcmEwyTEwfIE0zA9CGS4fLiuxRBLiVY4Xrf2Kzzeg8K
# DATA HMyZDFCPZgAPKMcas6wtJ54+M1OtHsb+CRy0UkBGUDd4d9FNXIP5AFqk3eR+krreXj8+8Lqnc2dxyi7EHpo2JjWsTTH29hJGR7cP
# DATA K9CEpl5Jd4pGxiQE5wkq3aBGn+AAn6cjxKCITgUaoKffbYsWApzZ3nj4NIHkxKy1AOgZoIBJt39aCXPLNHVI6oE//WYuK0u64GaR
# DATA R8ASI4bLmPpqphuJtYoYtp69U3JokUGbL5dNzSDUYnad2GW0Itq7k5/H6WQ85shDeEebBWcMES2mFRvUJc/Pc87LuP1EdB7dHKrq
# DATA JXYtZ+ca1STtdsMP+gdZhWsmHnJB2AwZiwbl3DT77ctzDySbckPlyMD80KM2sjNjIsdWq9AbDLqhoFy8jnGiDHdArtLS0dq14TIO
# DATA KAKWl3wQcgswxwXJgQG9GZBbgqK7i7Ct2+ngbIvaCogpBWNDwoVxf/1eMVMrFhTYZR4yqFiIWmsbKVome/wydzdrmC2qCzTKP93w
# DATA XD5DnwEsqxTNt8IBrrqqmVvM9T/E86W1oSktvfR18M/edKeFrvwl4ySuYynQ0aSUejS/vNY5Re0yjb2GDdnTdLmWhuKl9JmXtLRn
# DATA NTC1cdPQBS/VAeXYRLMO7jxytl2Gna8qcJ9Yr79b33IqejXaGHQVpi4KGj8Zio62+8CPk5ODg95+Dx27IK5PxihCiBZoHWBU2uIA
# DATA d9RLENTGC0U3gbpMjsfoCgqPUsIsVPPzMCZ2C6arAS5QBsplsVrGK1x6MzUE/OWRvbIRvnKeGVLKzVC6K89XOjCFFOnS9VVr211/
# DATA VmY94T5dShGfKol8O+r3NFW3p5IPO8CUUtXwU3X2345q3tTK/6Wo4HPJuFepkJ/ivAQB59ZDM6nhMwn4qpTvht79Mhp3V2+dtqO/
# DATA tN9ZLmzyDJ11b3AwDGnmOaw0Cy5cRyIRAlDuMpKjGfXccN80IYS061NIrnglinNsBWvPp5PwFSvOW2EbvaHWJCo7rOZUx6GmSavY
# DATA eci6HWK+rFbH1ti7ErqBAenXjJEO798UpeZmjTZABDY2djgex+Ki+gkWxP5u4561T5o4BBjE3Fpbf3uj9bZY4FweUHYxNZ4kUEB9
# DATA fWfrPbMEJGzHgcuZJtrTYZJ0Doe5mc7/9vq0czAYxKd7buaKuPg3nbiHcvt8/OJXmJfrQ/hpeTCknItkSsBaBsxELsUzKbeFAADt
# DATA K8uwdEdXrgpvYkRhDaIK84T8TNVYIy2zuhq/h/ba76apqjXIgDYlIv2kPI2e6R0NE9AgXqAWSBgJSblD0+vhwsE8R4rWgxs/lIlp
# DATA 9DSdqa/nVU5scyYLPFchHuIVvhdewOe7gxsqBCC9HaGs0sbG5HUo+p4+CgXrLc7k6iMXJhyQtuor99+LZ2nKTMeySxzPLAd7pgI1
# DATA OZpVvlLTs3dJRycTpCFQO7IpL8oGhAJ1Z9rJ6NLVvxrdI60y1EcpdhEX/7h9CsctzLjUjgZdwI0fUZYYnWepMjdVO6vomQe0FqYr
# DATA qaKRT0kyUMIuFpfOBr8h7vzPmhlbOdYgq1wVcnVCnrlPL7588euIdlLZakoHk4/v6hPMXltIViVj6zKsmBLgMcyNTePgt8WWU+nZ
# DATA Xa6whMLTPhNBMzZH69Ha9qOVndV34peZZU6sBJP8rxe/87OlfoaZUiGd3i8phWA8ZVKnHtfymDyniXqO2TVbyAsXnarzoXoD2U58
# DATA p5/sVETFqcW72XOc/A9GGh3XYXN6Op1s/4KwZcBONAIhcWaOomCrz1PE5UsYdjK1Ud+oEfxVREnjowdhyEAQYYQa9k60d0oxpqNh
# DATA bzCpRJtiECCQONpERcvCoDuBQ3agVFY2QHTqsITnG1FHtD8cQV4zpejs9NqHg2Ey6e2DCnMypP1lX6ZFv5TJPsUe3zIh7POrQY3l
# DATA MNX0dWle5JE/+TZzzYTDoTelXOH1KTztq1TGJpOWzV0lPXu0jIprmhQMwN9+b3un/qi1ubL6A8iYIj2bxEFw8/FOnNXTYN5UYw2s
# DATA 4s6zaS+DQYcIwDHSv34nqyYc/2kZW41tSiZs5VNvUGF1KfUeD5wb8OYkQr+cf0guCQqOU1LxftxLxCAc2uA/nkop9WmVA2bQe7aN
# DATA +IsFM8dlZeeIUiIePuo9WxuUrASYFXwJeRW9KtMDIDBAa4KvJqZyBrSBYO3hFee6uIjdYEDR4KWo3enwek9ORqJVGAmiXiwG3gH0
# DATA Fj6dFu54NslA2Qo+SrS9gDH33BYaEs4fWginFS2aeQeIHR6LMkUxrOr0zKvWIiREglH/VMaSiSVQQgwx5629YefUxtXAh9SJM2CP
# DATA 6A46LYkrWICn0h4iMMVCvEoQmmUAxJAZMSWgYkBJGSjAglgsIcQioi3Eeat+2B0cTqTEDcYs6Lfrb4qv67eTUO+fomGaRAwswxry
# DATA I5y8NPozA+OzicqEA9DiGeE25EGeD5miEVYARNP2uNtitABsDfeW8RFMUGKCSBD/3ENAYjz5YA3FdMsu7ntIebcXb4GAJc1b8dsb
# DATA W/fW7t+vr8fnOVS88nQhs5GCj+aD+g552+IdUjNDvliSI+Jse7hu2DJgmtG4sS9cOEQ2R/2UjiABwacQL4CSm0L7F1L9bLNao7TY
# DATA UDRZYZ0ym1fb0sNuakMlOmNKe+jNpoR3WsjGBSf8RDgdLn9zEWTpY4rVI/o5fVu8/DASwXE07+ytoVDyl6zdckemKNhL0X4g8jhn
# DATA yzY3tl+2aX3kyIrCDCbUggSOPuduNDNJjMsjbGkV5mnxtp1xe5AcdMflOmxuFCvI6jd+W1BGpZcI5tibaNXcYvQ9OLUU9DOosrRB
# DATA cq+MmBnn00BApNnDfQdhP522FDPdMQwRFkqWiHA4PhPGC30FXCAQ7wTj4hmXbKv7pIfqhfNve8mGCBNb+pLEiYtvob1P8ZR/nVS5
# DATA fOfuXxFRwowFMBx0aNg3QZuaU3P8PzSoIdvSJDHaihWSl3S7mvnJfvlSe0MqkZNYeE3e/xnI21bjfkuEbdK0Z5u5CjpOl6mtw8Ft
# DATA 63AApru3Nx6v33cPB9+oWtRq0HfJg0cpgGA5mb6lpO+5LfapLDWS7tMldEnuPBpj0Rm2hDwI8HDWGdO8Dzwh/ACpVaRjDk2T7zUP
# DATA TylEQOMVBdWHJGxcD2MBOi+HrJ3uffxZmB62zJiC2xurP6ibVG6WZ3mMoseNqXyaSAUUueiUpBqGMNfxoWqwWAl0fdd0TGBFFf5p
# DATA HQwxWRAmWO2BPzwn1wQ6arVAimm1Ypn1eJygI4dYf/i9sjI+PAEYw028ozJtgYW0JWSg/VaraLwJ+clabX6loF0c0XlzEzXgDDSM
# DATA v8T5bDiaLCiXTWm5CRZm7rT7R0NANq4RyDGKh9pp0kE2QJh0GXQqhqIskTDxWRla0szshoyDzHyIlOfFN9Pu99t73X7GfTSzZVcB
# DATA 3qDpBaDaNOM+o/dmPMG4lNwIDmblZ/EPPC31TxCqiptp96THNtZFF11yG91868/gLL51QvluyK2E1raCrYZcIUArOqmCqKhih8Lq
# DATA OKC5NPMGvkXmDfwqBoy/4ezwd5wJ/o6jLtHRw/USBZk4kwC871bFwU/4nUeaf/GoZlfiUacF6WZDuLpV56qAV4QuFrE1dVnFCjqs
# DATA ymHLLsxcYxklavwJvIg/ex09NyFUetJLu0UV5/7m+nP9uf5cf64/15/rz/Xn+nP9uf5cf64/15/rz/Xn+nP9uf5cf64/15/rz/Xn
# DATA +nP9uf5cf64/15/rz/Xn+nP9uf5cf64/1x/3878BVrCX3ACgDwA=
# END_REMNACUST_HELPERS_V1
REMNACUST_INSTALLER_PAYLOAD_V1
if [[ $EUID == 0 ]]; then
    bash "$directory/installer.sh" "$@"
else
    sudo bash "$directory/installer.sh" "$@"
fi
