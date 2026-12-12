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
HELPER_BUNDLE_SHA256='562048d819f6530d67211296ba3588922919e8556a449bbae4e6e87039559694'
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
# DATA H4sIAAAAAAAC/+y9a3MjyXUgqs/1K2oohQHMgGgAxINkixpz2OwZWmyyTbJnNObQ2EJVgSw1gIJRANlUmxG2tXvvjfDG9S/Y+4j7
# DATA B2Svda31WtJf6P5He175qiqQ7JE1jl2rbQ0BVFbmyZMnzztPHh7s7R+d7n/v9/mvCf96nQ79hX/u31az3Wr31G/ye6/f7XzPb37v
# DATA O/i3zBbBHIb83r/Pf58fvfJ3nz/fPzn2P98/2j/ZPfRfvvrs8GDPP2TK8L6M51mSTv2Nur/l/0kwXQbzW7/dbHc9by+d3c6Ty6uF
# DATA X92r0W/+STyZBjfBdez/8GqxmGXbT55cJour5bARppMnc/X0R97+dTy/Taexn2T+LJ5PksUijvxF6ofQqR9MIz9KssU8GS4XsQ9t
# DATA h8EimeDDJM68dOQvruDFcRLG0yz2ozRcTuLpou5Dcz+8CqaXyfTSTxbY+zRd+MF4nN7EUcPzfPn3ch4Hk+E49ryzq9gnNIxG8Tz1
# DATA P4+n8TwY+y+XQ+jeP5QhoKPAH83juE4QjuPRQg8/Sudelo4WN8E8JtDTxVU8918n0yjzAdabdP46q/vZLA6TURICMLd+FGfJ5ZSn
# DATA DJ0s57EXpilgAuYJ2L4BpMEcYxhsMllOk8Wtn0z5hwBGhE6n8QL79bN4Dujx1fgNnpCAliFs/iTNFn4JgLN5EC4QHobQx6cKLg/g
# DATA WgSvoflNcOvfpss5zT5KJwhxdqV6ImTHBBl10vD9z24B6uliHmSLuocvlqOUx0umi3gaMR4ugbYC+B7nx/MK4wEOkSqQMgnFAUwm
# DATA vZwHk/V16GiCgCNOkQSA6IIEWmF3ZpkQL9hJssj8JeAwA8R9dRUD5mNcqOA19oqvaMTV8RG+Oo+BUOZIYDCUAFlHMvNmc5gaYOD4
# DATA gUnbi29gXVwFC5y5d4X7BzFqYdzaDbwJCvD5VcHP/JJJEnqY+MkIuwR6yq5qdT0EzCGMk2t8eTkPscsIiGoOxDX1L+MF7Rx60buB
# DATA BYGv1qvYxlp1PTy8Doj0AbaQocNOpkCnNx7BKQsEGwHh1N29nqY3ut8oxT4z7Bnwi2vyLL6Ox7gvMn4Fh7iPpmCURRwumIKIOWUe
# DATA b6YbINtFDCzJr7ZqfpDBoi9oLzMLS6fOdBjKarsGM4Hl9hBC4jmKIdxcJeGVfwlIzAj8cXwJ4BAry4hhCi+rW0vnQZ9PaENGyejW
# DATA GQ+mugt7GTZOhAx2CNMbAQIBjRGQ2zRCckN6JVqtaMpIGC1eMoGJX8fIBDMgqQg3FrRfxPNpwAxUbxUcVdaijqsM3289RQ83CdDm
# DATA DHhjhCMBPwWIJkD210EyDoBd0r5h7hFZK5N6yTRM57MU2BdugBfB9NZuUKBV/N9VHMxh88M2ALR4MXSwnAeX8HXIqJnH2XK8wIlb
# DATA nBE6/wJYOUyonuOIZm8D5BGup8siszovIHcLSLr1RzArXiec4zBdLhpaHKyQAyyrEMevaUl4LRMYUHBMkxnHCwKccM0dBCFsiww3
# DATA BbZRbBtJE4b1cUIA2TgOMpZcmWdvzUVqddX4AJmlOY0jfGC9WOYQ8RAisyVQM2KS0BSbadlgMDVkhhw8AUxLKVieA2S5f7FMAM/0
# DATA jJcOyQbZdE5sASRIuEmkmInFjkYuIAq/8+V0KridK8x4tC34FWAS3DnAcoZtgGSBkmUZliw9i+tWh3XxAmkGOOL1SpDmubu6bPbi
# DATA mgoSGHjvPuBxl0/9dBzB1EVEgz4Ba4KyANrfv55IWTRydsW7hJuDYAoyR6YAXOlkhu38LJnAUs39yzQYZ4QRoIokg5kCZPA2MAwD
# DATA CalKGtEyBwXTy0NWr+T7VZB5TLC4gZHNr35RmKXaO/AajYiruAThj6LKaHNC3sCEwgQlAbyUsegH3pgsiI0hF0LmCj1Y/FXtPsZ6
# DATA yJrUKEXdDzvdP3lx6u8ePfP3jo+eHZwdHB+del6z4T8DTjvljqHZ2pnF5ddY2NMSq9ltqPk9uAGxN60jrwE7zkDcxwHAr8XO+jgB
# DATA 8T8ObkS8BbMZ7c+cCukpFRJ3KSx2Fk8SRMcyxI01CbLXAnoMii2xdhtyZMZ6ROLitAUF3xGvATFHT0Hu+/sBDCVNWP2NItjStNqZ
# DATA vwYibw1arckLcbZGqF/DVQMVAMTQGrHYIUqiKIEdvoT5o5KQzi+DafKzQCH8LPXXWCBCFwwZI0kZA6M5CDpU16JgRqo8fpmB7FAL
# DATA ge94KO+AoWdXxCOIAbHoUALeiOa6YBcwzhJEmDnyhakXvwGtmN5jBmLJIQIOUCE7NhDArQ2+JjB5INvGCTJ4fAWB509rw4CF0xoN
# DATA bLciDWAtBCk+hxb4y5ogIk4EXBBtUz2iLLTVOfXtiSIjjwXBwGRnwSUI5yKOIyIQUrjY7AARxWJBhJNnY+4mXY4jVlpR64mAzYcL
# DATA IFmAQmkvCXwdJ0pbgIUZ4UqQbiKkhlQO+xNbmPWBTVD34zdhDIscv4nD5UJsONzVHjI00KCQfER9YvELKvd1wEoxrtdLmScSAagk
# DATA 4yWwRc0pPIdTVGmyqZHBNtsAXVlJeK36iKhh3s/6IQpO1B1AdQGDh7RyWiq0q66BpaCszMBuGI9lHQBD13Ge0HF/4k5H2plZEyCO
# DATA EE9xcOnYQ7LHXpXhkM61Ks9mASpfsdhVZN4pYzIg1RH6nKfLyyvg/xqjIpJ5vUEG+GC6TbNRLBKblVgxpBl+wAtLMj3Kdczd0w+j
# DATA AGQ44Ho2Dm6BVezOcFLzBJfpkLTkoxTMTmAZSn2I3yyQOGi+ZDXIwgU83hT5CeEbOpokU/gGJHadkHT2RnGw0OYTqvZ6ZNjdgTW2
# DATA IbUpja9VfG8BC8SCXXAULES9oGmDfJ2jYXpLckdxHL8qxCp0YU9CXkjE3hMVJ1IWmGKrGbFIxin1Qf0adqwECUN6BYYSyqEERC0v
# DATA i68cIYZtH4zQ7rPWAeRoRlZBAMNmxDNpkqiyBSRdYJ1nxIyNfAk82K3LOpvVjHFYGDQnmblQT5M4XmQ8fjiHp3NWcFoN/5TVuD3Q
# DATA hESar1ma3Rob3w4bYoGPdjVwNng8cXg7OTF4O9qblLZBskAxdDz8aUxcG7s3u2qaTtdFLVOdBhazPV0EyLAi/0Chy7xsoZD3ITPh
# DATA hJ6BTZiESTD2MtVDhEoEa2UBbsn0EmQcqs/SIPOHaQT7KC3aLXqgTGnpjAPEPm73cIkKnJhsE0TCGKzvJZhKqLPGYgBmZLvBviDr
# DATA J5ik0M6ywHDSxE+Fragu1Pqc3ma4vofJcB4gI1tjaSic2CgNsje1yBBZ6mlZSq2QhEDpS8exUHw1qCHq5O1IoWAKiwL8QNYGuFv4
# DATA Orhkxv4i+CmgYA+YVDrVrj3WI4UXGRUABqDmntWc9vawxso7UPmU9Spmp8oM0ACLvw0QWRgXtzyQGejTLMICv0g2tFwMHGgQuq3I
# DATA oawgRJQBQfLDmDyIB6DmXW8tB8WaEA1utRQGfQNwCaHCxsCmqJkBwwFkhuolr/oazP94jIx9GgHzyGiNGTWgioKUUzhQ1qEYa7gC
# DATA 3NirJkgGtzWUwjxBZtguVYBNltVZE8Hhk3E8Zzpk+w70VOMi5Hawh8yW5b0GDGBh3sM+cXMLfe6lwBqyWcqeEGYwDiNJ3B6JpARF
# DATA 47GXNy6ncaycjqS6L2LEMGzW8VhIZ8RQmpkSc64RWGTWWoORQyu13To8USZ3wiZwyNmCPCXkG03H0CxFm05rCo5nYwFqWcxkrnac
# DATA 6raSefnNSijliYzXZ8v5DHtepCkr3PIAbVrjxkFnqPLIKcpVrhNLyQSsAkUgMtnkdkHGPemZl91NydDCrJ4jeb4JcFPU/bJ19LTA
# DATA t9QHbZT5o2RMelSWhijHI96sspr8UNydgnb2L8b5rcVe6wiEl6CNwwy302DCfhFvnExfI89eDjVqlC6gdf+VXnxxetQ9JUSH6LNf
# DATA JBPUPaJgESgviRimZMIyKYzAQgVLaXETx1NGsmfDYHnsAbuZg17eHmVYJRp3KEir+cqTOs889LrOY7UJ/GC5SAFgmR5bXsWRneE8
# DATA Hu4+SNxtmud42omZBRM9q3bD/yzIgCO91MYHGou7YP2xV9e/pFhBVKIuETGqx0plQz8CypiCx/el8oUimikkATO4Ttk8UZob09MC
# DATA yc+z/BDYfBIvlF9FjR+/QfsmQS01AE0BHRjkj15Ox8kkwT5cP7HiKUXrTkxQME9AV+f1UP4vtImMrUhmqXwn/6kFDsk+9vRKT+zL
# DATA mpKfkQQKCjr4kC2SBdgErHmbzvPzAzE9TW/ABL5k5/fckzVBP2+QcCBAO4pxX1wHY5bKmUHp8Na1/mB5vwaTElVitG3qhBbR+tl4
# DATA dYDKTAwBTFgMv7Aire1W22EE4m6MGlEgK6FCdwThDfqZJEyEfgQgGQrjKGhEQc8NLj6aTFNYliLBMPfFEOVVcC1+ygkba67uCtbD
# DATA eJnBMozZrgC4iI8rfyhFX5DTAT9MxsxvsZ3xfyIzFseQRacqTIMewFvChafoP8sbDLgdtUlHrhXkVvOEdTKRC4xhT8w/Ylh63Ygy
# DATA SNpcLbVT3AEyt2ieTNWfLDMUcrgyNiZgQ9ACDeOrYDyqy+6mn9jXkKCblr2BCEqdtjHNjaYOiLhKhuTCALTThlGGPHvBOHTmUY96
# DATA GnFkJg6Uk4k/OiGfPK/XVTJjwQNvNjD2rbAmLg3onck9TObhcoJ6P2r0TngbKQQ1dPF5xg6FEnOBeaO30vdPSUEUJ6kbxX6KnhYS
# DATA Ia2mh4RFUQVAOAbesmB+C+BtNJCDYCQM33/FQSM2vk94qz5H1OyCfFrfI4CvUX2EPg9pIx6lzrKh6ATiGKJcBs020mIeNaTRKGYP
# DATA AAx3NU3H6SWKD7AgAwoxGPxYbh/Y7v5oOQbpPSaKgcleyr6Q9mj4gNLVaimh89XBy2OLYSzmYPdDnxEYrxzuaTf9Z4CCyRBeb21t
# DATA 9XA3ecr/TS5WRRyKSGN0BzGKQgcJMCRKcTUHHRzmjUXcwOWQdY6yBogGnKpEA2G5yHoAoh8mIDnygzgY89VovusW4dCM/Spae4x2
# DATA ZqOgpM7DhEhFGHGJUCTiRdmMaivoofmtyQKQnXpZOA6SCc2EAvQLEVQkvnyTpgAIdpzttklFNiBr4PBzPEWuSgYjsHJUtW2FlnSR
# DATA Om9z4qbJnGkMdmtFkCkz09gsLJlXjk1Yu07DN/v1S5VMsscOMyN1ZGVz2SZqUiKRK5mjwLBA0fHThKNpiDjYJslyUs6ap9kMzPp0
# DATA mY0p18Wz3FTwi8R4kKZj9MJLSsy9zqyn3us4nuFqofcaNyv/zoxFK32umoQKz/TWQy+JUkiudcQlEjsdg0lzpXQL4+mbQAWTUXQP
# DATA AIK/YAgWasjRN0CP8qk9JTAuaeOAoWbiByt8XNAqVZ5q18+tl5FTIHAQSshAipqm8hnFj0GqvSSoOnhqC2A/FPiH3Tebpcjs5sYN
# DATA KEkGHF5C1XYUo/7btcnshdLkRAeWPKoSerO99wWlVHSLvNtLW9WJaIXOS+JdUS4vm14VY4g9rRCoRe2U0aoErWIJvIwkP8MIrm3P
# DATA C2qkpLI/D8V6CIi6tVyHpaRIaBYkeYl4bIAO2P2DocVrzD2JMKPA84bfagzKADNhyjJTgfeALYmZ8rmt4MbrKxVYrDzyBAn0mWQr
# DATA mAdo5Cik4mKtrdgaazCxsMZ6Js5JaaXE/IGtzbVFa/nTitE6ifGhLxDa+Byjh9GA5tMsizMVlA1MVMt6+QZkMHu7MVDOG7tu77Kc
# DATA 6NY8wANEEcqA2RIx1RU/IEhtYSDGleRbkS1Zh2W5DObRGCPoqC2jd/sKtwM6zMkRGEd5w4Mj8NM0Zz/ZeFNWplHIboJb9h5aXhVQ
# DATA 88EkSZC4WL5aHUrKFGVhZTEAy1xZWHzETqmo5h9Ywu4qyO4JhgBmiOewzsvhCW9lWOQp4kL8QI7oyY9ie46J3NkOUiP4K0dgScvR
# DATA Bu0lIBOFtGbSyslDzs48LdtdnYepg3Gs8CRRsSieYVbfdKEC166TiBN8QLuecuiGFB0nQclRTIgruz0AYEPyt6uIpXK6sHowwWgH
# DATA SgHtN6+jYYcmKYaJr9PxciJ5INkixawjfOaEB5X4tsK9U28tuLxEssU4aqIgNSiiyS8yJ3NJiWmB3FPuTValSDByFgkA4Cg6aaH/
# DATA iqQqesMYNjuiRHxTJsIuximbHBgOmpJpVbZ8FDGH/1czMh7HMFhyCp7ZeMhhbIlvopFGvquOgHJ6tiQ8AvVChOBzWJpSCei6Mkpc
# DATA uVpuMavxjNzKgMci4rsrxZcVYJvANgS6WccMN+Jmpf6q3GB5FYRpaRobcQgsRgThnh4r5+AmUQ7GCcgM0qsouHZ1m5GuytJ84VWN
# DATA x9h6WkKXtbok+QTTRGfMeeXOt+QN6xWBHy3n7NVSPXNnXgh8KZ1w5J7ok7ylKp2OuAxnfLIg/jebY+DdzNGSnrJuVveJh7MOBtIT
# DATA hDzuB0w0vI2DOTtOrSaZZ/mAlHo3Y3lDhAzGO2HCUvvYucOOBQIfhD6GVDByIMaekrsibFXam4UZiR1S3qlnlNr7vKUsk+1F4OQD
# DATA hkK0m5Uuv3r5enuMWP/R611XcUjSnUHuTlKOtIuXBrZRlk4lkYODy2ostGPsyEGSecbTpJVSohjMsjWpdKKYr6JmVHYLaYQB6n+i
# DATA +LNOJTRqcUbXmrOXR/IjrIVx6QyhsrMUywBTWpXKuSVjMFMuG3bBpmEYZKQvsdmH4WmMCaDxjr+RluQpb62Vph2Vg8wyT28Gbat5
# DATA 8nSoVLXekDWWFRt3KLYObUleB0EzxzfI6w0aBaC/eomWP20VpgzGeY0VPMaW8fe6CZLlCyq2Cvv+g1uVoGJ+5IFphb3Rcs4+Nl5p
# DATA dtFqDUZUcN+yIR+kp5w1aaGFkik4WEsQUOhuVsL2sgI91leSiSc5cbw9dQamkHGVPSu8n4lHIYqNN+S25nF+KzOnzEa1JDlZ3mJL
# DATA HrJJiwZIMvVCYJSWNxVkPuhfWrBbM8sC6vFGJdqOEg6seSs2wImj0N+YTFxQaDNKFSl/tS60jhAqV6B9Msa25dxMdGDliqWbiG6G
# DATA FMpx2Myxy1DziFfugiX5z2ZxPF9fpOv4lxOhdOqbwiadBUimbF1zcCymFAvGU0lsuCxe5vrK5phczZxxRAxdlkNitzrhmHaBODjE
# DATA QrW2eSSnCFAXJ74PRGK55SywUCNHt73tGkgkJoFT1D6F8k2DJO8EoYF36W041AHdyI0vFJiYTsRBBzVaOSjb1ggQS2JS1ly2nLAy
# DATA T02UQaEzfbwFnvmiOcNSkEmKtk8Me8ZOGsFsE1vmqcYg54IJSMO6lyKxwnOwYCMVzMmMlFIRVB34JcE55t7MGQjy0aIBDpscs/8w
# DATA YQ6VcXgPNcpkKvuKkwXVtJiV5Cdb96J0OVyMlmPOzze+eFiYdHzNWB4F15xiTxpBQMzxeS6HSGsPWqxQtpKVZITmRd1fcxDlZBJ7
# DATA i9sZ6WspZ5ABcelUGiDOcBzw5lew+66Rr6KoSznDF+cH93kStDECOvNmkk5yTT0wgpcKSl6i+A06t0k6ETHP2EMOgNNhFjn5goBh
# DATA lo1W6UrRnoNcLZbVB5njuP0WAWXeeEaWozCOlqjRMqrQw6oHYHCXU+qaZDj+AuNJqh555kkLQBojtx87m2JJ3rNO8dBcPG/tgHNX
# DATA 2Aw9IN5En1WKjL3BrPy4CUwqjbI6UkYYR+gur2MOwFU6lwxt/3V8y8hlVpeYvhVrJQRL8gyZ6pwzUzz9kJX4EFQ+mgMgch+v5GgN
# DATA HSrLVutfsQMeelu8bImpenFemEjwDWz0JbKC5ZQ4qKimzskNZlie4pB4oi3l1D1YLgw+MBNgVwzPi9NTKNQ3jMmYdqMkSDdDTPXA
# DATA g1qwegcjJ7A0LTBJ23GpmL1YWzgYB7rsvJSRHMZjE8zGrcmOsbTxMFyitZR5OqzHoi9QQ1m7UHInRrZvEbs0dOk5a4nJHZJPbMk1
# DATA raJJhtEsXizxkKvSKz22Wilpo1rqKHQhzEglhG+gxf5MEm1XaHw8b9cbrJBKDrphbNudnpxGW7XD8MDrcqGOlhkfsPamkN/ES/DE
# DATA Lgs1XOtpyiFRS7eDtxd0UJWDJajE3do7K0eRckiKtWcH45S6phOubBelR1QnHbLcODl+UZPUHRt6y+JZNfFihlrg5bpQO8zuThnW
# DATA qBlSEraKqhA5L2fokuUsAYmL0H41W0ZjYW5NRJ8YFKqqCyF5BeRoWk4e6hRFhDZfAk9p+KLARzE5JW6u4mkhQINMKh6PdEqBCvJF
# DATA yMdiTgoiOWWOx1lamhoIYLlO0jGigye3HHPKGjLrRRpidt9IxLDJKgvCeZpldkeUrHDPPmCOsHKVldZLTi87Fli6cfgUDr2sfRTq
# DATA SJ2njukD3uisskQX/Fy+7OpkWS+fOiZ2J42urD9gz8QLUQUEbeQGAQY0gRwjilhOMbhAgWh0AkoqgFhPgKt+w981cY2zmB2Wa9Zv
# DATA JlSAh57msZ1+gtQtecIF96GOuAxvVU4KnyDgI22UazeN+YDLPFbCzgSmGl45EHJyTGI3EqVRKQQcRVIBBFIdgQtw9gQf5cJcKba3
# DATA QVXmoyN2krbtVHLyEjwlSDlkw362wvkezOsiQzoohd1jr7LKzrazR3U0k91v+ET2HqnvJjLjKUaeqvO53DcHfUqwoCoCXKIiwkn7
# DATA XiFVAhPIWPCoaZfPYEVqCLuSypJEcBKBHFDngxfANiepJI6UD6JivMFCjuMgeyMXDQa5GWkeOfyrK2hEUKf8WiZfVSIx6Y2AAe+h
# DATA 0QaWE1rjbHHcqAnmMpwbNZMkR04SbwX4yCGEGdYlvioeDrKR3GiPm3lGYThVmoA8rqVZEGY0yl5a4BLS2QuV+qVKXqR4bkhxW5u4
# DATA +ZCJJIFhTgfAWQKeXkPKjBdV2YggA9EVHfOlZDNaONV37V4m4abr0CMOLDyTpByyHFUiAsaMMI5Eh0ISpTRov5JK4S0L92d+q0vM
# DATA s9XLj/0U9Ul09J/oY5RkmsyvtaAyB1UsFzCHr3TaB1hohB6gdu3az7TCb/Lt5soHWIhXehKvVBFNRjOHuFC3CNiQThYMcVjDLa4z
# DATA vIAetE3lSFhYsctkqo1WQ5nQiTk5ys/KTBiy2TT8Qzw/On9N/NKzsHFDR9Ayy8unnSoMQKBLmDD4UQ0WQBZTzqKxk4LEHy6s8kdQ
# DATA /Zdgwh84+J3OLYxrW1sByQPENUyQGzPSMICBRJTLGJuDSYLT4Qw9MSPIXT8BGsKnPHLdNGXzUPQ5wkXG441sCsKg8GTqpIoZyCk7
# DATA wAY9WHgGwbdudgPy2MyZnl9Vp0JzSwU8scY7iSvSkMcAjxIsJyJ2CQxL286pkagxUD6faSNSj5NgSvvUh2JBsUkp/9pj4VQ6Yclq
# DATA Z/6US8XKZ1iQpEVHAmhkyJHWxCHu6VRGUkpwxrKn0NZXERedNWpc20okumlsEeWxiYmiZHLCKeJsowSyzcvSbSyxujJzK2DTTqmI
# DATA oDMWJ2JYrchHRn1MZ6RQoyjUf9LwebpD3+qQ9IGyIgR8FMPJ57UVNktul4kEQ4buzK1QtX3q06pW5carKWWrBGq0syj7OlvCFruW
# DATA hJVV8Bt/AgHLqmla4nZZpcvTbD1SqUmm63QynZJlH72pUwoFIIDwLw6AAtm6tQ14M8jrZOgJMWG0LiR68gpBB0e5Fa18t5CAZO2d
# DATA NL+b6koJklRrCamag6FWso/Sk3RpDORwC6UyG7X9qcfWOpKnHWmQyYrFD6IAoN1skDmRTNlvYLIg6NyUPuNg6gPl1kyOG9P4KNYy
# DATA UH01BRVT29B+RYUS5gGMyTrpwMa4Hs2T0bha2nWaiEVIeWHueaCFgB/b5ZXsEh5qp9sxfmIhC6vOSPHoTsx+EHQ/BfBsduWwqxY6
# DATA KL6wUqJI1caMPi4DRkZyqUq3EL117ulSbRzXtFzJeYXNJz8OeQHYUK15WmnkIK14bsnpBYbFuFTvc84Agc0+SqYuCt2DKOa8KtJr
# DATA wEfc6ybHSDr3pHMsXETbGjfOSGKF3NagA5gQFSewdBLy/GKZMj7U2mv6EWkpo4WsA50gEPJ8AVZoSjh3jsw8CoWehUJrRoUJqTdo
# DATA HkmcWTPxHp6JVHRKWBsYJXPM/0gmsTYcjEATDgNdr6QXdeaTNcyasbm8PLgmVT5cSsjP9Kqxu2Fj15N8CQBnpk1cBgrdb4Yv4LPC
# DATA 7nKdLdrxZvYj4ktvL3TOSp0I1JjIgtKIUGkQegCaJs6luI9ZztrQUF/kM9NjR5LKsLAX2lr/unVEy/8L0JXIgkx13QqsHOSUK1SR
# DATA f6MBOrm4qL943laDvHMzOmaDeY2iakpg7ws+e+Wk+KvcQTtsEYRcwiF3JgoEI6d9KCDRMsDTaHaSiHVGb3caArcMOCFZ1+8optyR
# DATA p53UYYkPBCr0BDCp7PgHAtGeBZbAg0WEiLVrylDGfaBxZB0vRmWCophOGRw7zRb5M+9FN9G2TG5w9nTusGAs54TZ4uMCMNauFyYu
# DATA p8pKFsGt3YUOM13zhY/IMZILxyCZ2ESPEDFlcFDY8Vz+hpJdUSveVdJOGoji/Cy9AVrGgqFAZCq1BF6hEkma36w4F+RGOxx5qrhT
# DATA ZqmyRRtRGw11OSpa1/oB+4JlRbjwCI2ZLTlEQLqWg1R3H6BLWIqoYMhAHdHhs4MJYWx4657GsfRFU+Vqd+qvoY8NzSMTlVljzd6O
# DATA 0+hIEI/Chwm57JJdForVLRNZxY0yJhsr5nxTMAZVG8rvYkWj2Mcknl8yzdg1p4irrdqonBXNGbwqD2rqF2cnKd0cuiFEg6Cw54qs
# DATA 11pgm3FwzgempuoGmC2Dm9NwcZVLzzEQDn/fVvAQWxzRST92nFDgEawFYM0RGwLLceSRp8yoVxiqTNIlpd6zhgWq8niJcMlpuvxZ
# DATA gZXhM3sKmlhXwIQKjJd/Tknsi1y1UTmcpsV7PBphglNOSRZ7GjlOiaGUqWiYHIfT8cjcgXEU8nQqe5Xa7BQsENPPs8c3uxXrAc/T
# DATA 22As8avUSk/js0YGFu/Bg+tGr9AzxhoIuLsxpYup1U2gpXDPOh/X49Wn7E36TsEYPPi4RDcIBrUulanuWWq5NDaMOjIRijpLI2Ap
# DATA nMVSN5mCVPU4GPNGRMzMtefKLk2G45g0JDo70Wo1/Jc0dqaKnk3ZQ5jO11QSTE5BxN2kva2UB192EMYVzFZpNKd6iXoMI9GhKxY2
# DATA nuy0ZWYq45nkf5UwIGDCPrSh1uXf5NSE086UZrERLrEj5GvOzx4ImziyqkOMbeey7rhu0ofGGMfCgpWi1sC6oOhkpV79WlfyAcu3
# DATA UaDOWmtSrkF1m6Jqq48re8Wk4lGeLMjxx2d4JViVR0ndQ6+LqH8qUsxTXQkShYOoDFVONVK7vuzQacnYvJc9221KEzLFReqyjOl4
# DATA zZQdM2kOyknqyRJl6lQ2HbCi4juINHbJZdREp5I67gAKAjgyc58PIRqYLaUrIM+FPhaPVffm4wjrO2lus84VXBzD2mL4LgmuoEBU
# DATA KDwutUD5UbiSssE5I5x2N29tU4SEqyXco4bw6DLtVWSBbip1ShFzpJl1UJ1oJaLIt7TmTpHZw/RWuUA8aBqL74lD4cmCfWtyhgoD
# DATA 9akYKlzglDKBqMQDWbEUyqzqwmdT1XNB86Va6eYdHu86ngZ8+JDKlC/FY88t7MqHNWQyqb9Gq7wmqds5xwgnGrBGocszSn1wzvRe
# DATA MdvCvBRh2Eetqd9itlFOXcXCHgAznXcbs749LQDKJ7JWpofaKoIqXeCm7ZI739MVsqk2NOYuqpO70YNHcHSeeOCZkr16kNzxAC2Y
# DATA KeLvFvdlR4K30CFOdHxa6afqMNSKucIc0KOYmsRkkyyKQbpLNjJirFPJ9gilhgiKrDLfdLrDJQc2hpPM9rXoClrVDT1C3eZF3iN4
# DATA UTGsTyH9SOiEtsTYNpG0/WNS67Hq3o/zxKLK52n/i0RHdLkYqSyKIkGZ+jnS8qUyh5U07BVc11Jwk3Uu5VlhwPiQXNk5Qs99k+WO
# DATA Nk7t1IsEjy6CgOEkatZUVODSkw7MGTPxr6DuyuQwTuLr2CRF0J7DAtTzbBlwYhSryTDJaeyU6EShOnZT2zAAxcvMfM06rW6bwmSp
# DATA YRbnUtlW0EJs3nrBSKaj1hT9K+NBpA7Y+blxJqZqWUkXrZbpYjcq31bDpkSFpwMVOFdVc862jAq287SERigBn8FHaeC4qJmQxbmD
# DATA xaLMWRB3CFb3yNFN8WR9/J5U1N08WmCgNayLMU9ImKTzWzoBWlaojaNvXHIO5mZl8nBmdl3XIcny5grr0pkpMWUqArBGYAybXKqQ
# DATA 1llMOpCbErra6rAqHZkSr3mDWDw2pLIaoxdFkiFOHdqzkholwudJDGmIeqMkcpojf+QPU/cuMIAmAYQE4Cy4nVDOUWrCBTKCUzdB
# DATA SqYoH6qUqrvlxHhhKblKcfZ4+b5ZJ6urItqaTRvnKnMR5Y8r7A3lXK3TcR+bfPLMnipkFnmCe2rNYWc6kVVSaaqcx5bEcgOEWOdp
# DATA pmoD11hwYJAB4KDjf5xoOY3KhtYbVPLMM1E61HHkTPFDirmWbF8JlCBsMXkEIq5KIARqmJqnD1m6OMG69kK3deNXb2/6L4I5rFa7
# DATA 2exzts+VLm1qOff0OQkqbDZf6tidGM9W8gyZw5iGmFB9QDEmzU0XI+2ScapZS/oI8DWtGA9jN39RO9bt+KWaJpVaarUb/lHqny5B
# DATA u6CGsNbHVFms4j/naz5Ya8vVnWNnRCQVs/yqsgeprNqSKpZwqMLSGQ2gNZVNhikMURLqlHg1RFkw7VZVWgMkopDFcbUPaPW7OoyA
# DATA Hh+bxbiCPUvlAL86wJUlk+V4EUxjLpTDGXOFSlGOA0CV81DnstAnQVM3r4lYKXjebUePAAjcPaCCHXmnkOKGiFpy1Jkotzq/RlF0
# DATA 0nDBgseyH8pyI8VHH2TUeo61W+EtYC0TS9R7uYRIOR8iVzOxz0+jbZiS1pc6lyc4WNImN4USRnPcvpwjqTLG3ENbpsZOa6OBd3yl
# DATA ML8j0bEPTKXxp5hrbbTO1deofNscPcG7SUP0NFKIOgonRjiNwaoaztatvknH0+U0rOr3c5rg2JxFLRZLp+w/GlJG8vSZTLLVrPLr
# DATA NTrRQQ/5Ii8rfrOqmKYWYGoerNwpT7dz7UjpMdOHj0kbC4rUPV3IWh+CD0BG6fJdcqo00EUt9Cluub5ICrWUAsOM2K5ju/rcu0Rf
# DATA 7YPt+uINz7p4Y8UVKSqhyLqOKHI0b874UB4H7Wv4tgSpDZ18QZrpa5GWWKakECNTmpJzD4fkMZfeM7Lqhh8+Y8hmg2eKopgyuHb1
# DATA i9xNFnJkqjxHnbI/7PMbTvkPygnT5yqLBVtU4rWZqz50QUULdPEW0tDp3K+dO6X21CNQgDypgzwJVghe/tK56MpxuOFcUZ4CuUmh
# DATA g+dgyUVyViwwZdfm0pdc1mXdbCN+vMfcvcTsHGODiDL4SzUdAQV2dx4hAP0HUqUQC0fNknmij2NL+qq5pAgxi8ByVim+EOGxIbzG
# DATA ypMbWmgIoFnQNCais4F8m091yFJRGKCHy8CSbop0sYT5I3moFtMlVlPU6YKePkcg6b/K2ND54vyCe2SvHGFeDmFrsvvxwIvxp7PW
# DATA JKrXwuw3goaz54k9WT7EFVcGiUtHJeMpQD0N6FxVpnMg8J0LlxZ5GvIMDRWTKrVlyOi6te5W4uGVQfEgOZkMxPAqVSEw1Re5OTWY
# DATA XhmYFqmzLmmDWVhMoJ03t3wfHzyJ1F13oyUWa/Lyd8k9vBewJzm2UdfFVN7cVjJx3bkJhG643qDMTiOyIkFKzWK8UO/qDeVhMurL
# DATA IS2tUvD1TBCxl+Kfs3NuqSaUZG979pkPq1Q7CFT7DUs9zSnpeEpdEuLTkpwp0kflbjol/WlS6qJJInHQmR3yRPbXbejDAUxSX8nx
# DATA AGR6X+yf7PsHp/7Rsf/V7snJ7tHZ1/7z4xMfHvgvT44/P9l9UffPjun7/k/O9o/O/Jf7Jy8Ozs72n/mffe3tvnx5eLC3+9nhvn+4
# DATA +xXeC/WTvf2XZ/5XX+wf+cfY/VcHp/v+6dkuvnBw5H91cnB2cPQ5dbh3/PLrk4PPvzjzvjg+fLZ/QtdvPYHR6UX/5e7J2cH+KcLx
# DATA 5cGzfRsmf233FMBe8786OPvi+NWZBt47fg6dfO3/+ODoWd3fP6CO9n/y8mT/9BQAgL4PXgDE+/Dw4Gjv8NUzgKXufwY9HB2f+YcH
# DATA MDNodnZcR9Sotqp3BAb6f7F/svcFfN397ODwAPCFd4Y9Pzg7giEId7sM+d6rw90T7+Wrk5fHp/soTBGF0Akg/OTg9Mc+zEAQ+6ev
# DATA dnVHgF3o48Xu0d4+jmXN2YNlwun6Xx+/QmkB8z585iAFEbXvP9t/vr93dvDlfh1bwjCnr17sC75Pz6BTb/fw0D/a3wN4d0++9k/3
# DATA T7482CM8nOy/3D04QSztHZ+cYC/HR0hCvQYfPdABtUOV747s4gipZ/9LpI1XR4eIhZP9P30F80QK8V0Kwb53Pz/ZJyRb9OB9dQBA
# DATA 4cppovCZKOr0CjwwRPE1kNex/+L42cFzXBIhmr3joy/3vz71bIwAjg257n52jEj5DAA5IHgAAsQQrtmz3Re7n++fWlSBY3py6XHd
# DATA P325v3eAH+A50CIs/iGj6egU5orLCj9IJ/4urC/2gITJa+i9gk2AxHekiAbGxt9sYKtm7CJB+ofHp0h93rPds12fIIa/n+1j65P9
# DATA I0AU7a/dvb1XJ7DXsAW+AdCcvoLdd3DEq4Hzpe19cPLMUxuMaPb57sHhq5M80eHIx4BC7JKIz1oJbnFaq3u4+P7Bcxhq7wtZNt/Z
# DATA xl/7X8BSfLYPzXaffXlAW1HGASAPBCcwO+pB8IiU12+wAYmXf2jqOy0cUTJSK3JYnT4Jhc3GDgmbIxu6cAvnaYsTYhiL9jNOsaAF
# DATA H17iqsqSGy+clw/IcYK5h8phfMNW0JLMPTJuWDuWnoIbdXgI65SOUz7zi4eb3tBtEJmHftNhlo6xSgIVjWblA1Xu5DoZW7CX+OUc
# DATA s1clIztnwsxhFBcR5lh7litEplMisKoDiHm3sC2QHy1n6Q2KX/C1VLuEAc78O1OnDr5GKXYE6qj0n+nwo1xNJDdHzuw7GLiSNt04
# DATA JeE1AfKSDq1mIIpTCd4ts9wh4bqE1bIFF5PCDM8rCsfoTGEJqSYLz72SlpWcWN1LzhdjWNcuW7dP6+BkZs4inEkqYR0z7gPxJRu9
# DATA VJ2K03q9Sh09IJMoC0Y4MYRXvz3RF4su5AgOZZxZpy/40hmMV6oa7ONbj5QpcYZbxR/desvUE3WRXZEziJRqVUSPbJy10FxdOWYj
# DATA Fq88nKXk22AnlSp4NFrqorY4mxFqm4CTHyIi6V1VLs+aeyWjk2TS7XCexCMMvAW6dpTEVho/yl00/0Ms7vcj3/8hvZ6qU5g/QhMv
# DATA yVT3BIe9wNv6lmlnWZOF79zK7CWL8uDzYzTdIHu8Il5XJknB4Df5NnOv6h4VrhUtlEZx3mZ6+qatKwxEqUNayuyE7QMrx+a6UrSQ
# DATA /ytl66l9PzH3o5zkht2MvLy+BLhcpS75Rl06jePHGT9yhz3dm46mrsoKtClXp7e7iZYP9u059d8MFtmYA4rGrJjY/+HVYjHLtp88
# DATA ubm5aVxOl410fvlEZQI9+REd4cvIEHAq0GCtF+aOFCTha8mpYD+6hOfpFEt64QUnwQyTmmBuOj/DqscYBuaiRYaUbzu+x03p6Tsd
# DATA bw2iuJS3e918slDSkWWILh3Dt3pzdqaqeF/uBZ/blAd9xEMV6mAqxztmzL1O7KpWFYoDf01d5UUuMz4nFwdRpmHgGCMw8evY01Gw
# DATA SCeI8xU8XFD+NrO84VLeUwrM0U1P2pQjyUsKhtoJw3ixkKwnc15XXcD0lGhAHz/YUIalDrDmi8x9nUM6opEwFQPi0lvMLBFPtrkp
# DATA Qd3vF89rlFWHth9sTb5+jSKQWA2Kq6Epbmh0oTWTTmFd7W7dCPJc5za49IlE71wvyZoM/iAWp95HdAM0YMJ7cDd87w///if5BzbI
# DATA wd5+YxL9Hsdowr9ep0N/4V/+b6uz0VKf5fd+u9P/nt/8LhCwROUKhvx3uv7f93cXzuXp+iiW553Ek2mAsSA5oc1HnbmIKLtDx+li
# DATA AbwXs7mn8VjOgUUopynbjXzg1MsNaZfTSGpcES9Z32g01zGM+dScdVFaMl+aSyUnWIWRKzvkZssGBS5+Mmdx9VpXzkJRtZxJqtoL
# DATA GKLdaGpvn5xSw/75fRgbVVNQBhd0GZDpI72ZgmW+t3+EispnoLBhDnY6Dk/O9pT6TShRZe7DW1OSTwHNQTSA2eS0fHX2/OXhUwmC
# DATA UFYkSH5A3JOpugPzci6u5DNMQlnnJBQ9CpptdJOEupqK7vJBTKtFA9nzSs2fAd32FbO+BM1hOWwAEp/M1Zo8GQbha+i8fn8rWEhM
# DATA 6H2o2ZQKi5Y0+cnZ4ekTXK51RIfEYvB8D92KSc5dLMHPZCOHbu4dyX53nd6tbjaajWZNoVoRWAPsq8zQFy3q3r5VfsEhOaaBGE2X
# DATA fyf7H++lxASqRvjT7N+G/7eb3X7f5f+tZrvd/QP//y7+PfnYP1lSSUBV3BysSk6hINYE9h7Vkj3mCyh1/Y+rAEzcDIv+ou8qxONd
# DATA dMAAWOvHT7wK+mX4XFblKSUkL/xR5u8oPblaQVaxPcoqNfU4nN/OQPvMN+GfTbO3/st5kk2CvTHXZ+Fv/p394hMwlZ+AGkv8aABW
# DATA PRbOe/LHM2r6JKQ3TY/REN6tVmv+zo/8t54P/zC5lz/hP24lN6RD0yOK3FV54E8b3KuEnT9tcO+fNsC8SRbVSqNSO29e+J9+6jdr
# DATA /o92/L7/qdU1/guiYAaWxza5waqPnIO8tD67rNQaDMnLy1rV7VmAF9fh6QLT1rYpRRhsgkY8vW6gh/mz3dP9wauTQyyO8Wbbb9fv
# DATA 6eMMLI10uXiBl/Zl236rOYDtCoYGiMfcow1+5PR1V4fVA7MmngQ8Wxi1ugqcWiOL0ep7GaAB1gADqlrhdys1RGeF3X0V/65mRrnz
# DATA t4n9003sT/XP4tCckhvSEE9V1rTGLe/Azl6AkmGQiGb1Db22P5+n82rlmTBLOZU3ViVysRoDXstIW+fWt+dRUb17d7Uq0hwVSN67
# DATA isPX1KnkK2c8hP/2znvyhJUTJbI4AB75p396aCrzgXFPBSYCziWloyCU48yVcnRtE+hMhVhZbYGX0jnoT8dUcI8cmGDOYy3jBC/C
# DATA odLOvLdJIJr68k+xLzwdE+H9tb5cqeVPElFZONOK06DBLperbXShlIbsNjPMC/UmbipGeqXdbPeaW61Wu7kB5DOI58EgGKNdP9A5
# DATA lQMqJV/ZttZJYCGkZsvJtl9pbTU3omC42Q5GG6N2q9feaDc7G5vdfrO/0W22N3ujfr/V2gw3e+Fwc7gRbbbiZtje6gZbURA3+8OK
# DATA oSl1clb1DsR97pB1pRNG/fYoGsX9KO424fWgG23FvTAMWu3NdrjZ7m2OwqA3DPpb/c5m2BwCRN2NZrzV3wijbtSvuNukEo6Cbrcf
# DATA 9obDrVHciUbh1lY7Cjai/mar1Rq1+kFrK+q1otEGTqY92tzY6PbbMJvNUTtoB0HX6u+CP97VvTvF7jK+tX0HjyYsY2R6f3J6fNTI
# DATA iD0A9Vbp97pfHdT9a2KKi9tZjGUz/J2dHb8yRLJcVICPXTcWKXMVYJ7b0FgNgfRjD8A8vBGS9/4LeAhb+Spod3vAvLjea5Wh4rFr
# DATA tUaUXMYZ7Pir+A1uIFWeWd27F0eHMWiBmYJ1FixwwPOLugqgA0Xd1YREkpHPDf0/+iM9GYYNJ8TVdCv48KPdOeiojSSjvwINPZAO
# DATA qKTFNMQegBfIs8+W6C+Ct/iDmoRDoAjUeQ7RCHXtAkC9IpQIHDXDt9CjU2WUYvFSTAumNg0sya2HKcXJOTQBbJw3Gg0cpu7zdwZE
# DATA M7x4nMWPAo7H4teEm/JrT707a3XGoBoorBncOyj/CFHOw1T8v/xL/yP6uUERjuwrUPWrlTew7VvbFZiaDEVNeHDGxvAWy+fs+IJ5
# DATA NBeq0g8aQtUemAEVZNS9jsKnQeNOjh4nQajpse6Ix92XLwen+3sn+2eaTgm4degGJ7B+3apoWnXGCZMZOvZzQz2L+ffkuloJ4mwd
# DATA Rly/DCcVWp06z6oBlk1A1AeCtdWuqW7pRZCJi12wWs6Cy2qudatd99ubNXeNBD+Y/hUsqufSiUwl1wG+XFfjULGiau2iZrZ4ZbkY
# DATA bSI277wgu52Guma6n02DWXaVLqqKVarFZ1zQzsbVAssNIzrDxg/+YhnPb0+Cm1dTDHtV1073D/f3zrjlgII6z0+OX9ieygHL/oZ0
# DATA 9hVltXB7frKjFII1ZyG4SOIOCfFT0CH4/cYkmFUXxNsaZlCFPGvbzfAuc6Dd8/NKEE2SKSwVUcCAv+EOq2ijdACrgzl0mW5V8uji
# DATA wmYMuD0IxAZssyqOBtoicZXcr62LWs3SR4z+UK0ApKOxXGKMMezwVlBuVA+DD3QYGHmL/8jNDjKtkkQINyzkfDFYLvkbPkRI8PNi
# DATA nv40mA5USWX86RpDz7oxfNQPL4wMIlThAGWdqhcGyGbwh3k6ju23cXbJ5QC2JZWLA8VxiWeUi5iVJzxjmwQsiWD/nEyHGImDrWTT
# DATA R5EEzsNginEauiMkicdRdmFx4hjPNQPTJbw6PJ/flgXZ8XUvLHSYfkCI2uQEQpS/VvxPzAtPc10q+W0oRDcFzdgaaNtqwnDgc4GI
# DATA 0fXUocSPqGuYBH3LQUx0UllFhJQYh7UTudVTnTn8VMjPwG9Ox9zDEirCEkK8qHF6P0/gNqVM4QctylYwe3znB23/+ASzVz7DMGWE
# DATA fG4wSzNK3yOCZC5S53dqeeSrsXa0Xvhpw1DIxacaGBBtTC34SU+ZGE9IOlHDmloNGC5eG8aPPoKtQiw6GgQLhImlB327aKgiBdWw
# DATA VnOXT4ZuYDq/9GQGph8D/DGwR6a1hZ4eWletZAgG0L5wqLSAqSTC9XXHL85caAs5AxInf8J9AH/yPWYUNI2xX9Rr1JY9x3qF8F2m
# DATA f1G7yL8IE7tX/vwHIbYfvFVDmHWqrFU+CT+B/9YaP01Bu6nUK7U7JsW1H7wlIrlb+w+F2YsJhUxHsY3Pbg8iiwvl2AwiH9gKglrL
# DATA eQhKNmOOK1byr+gd7Sq00HuDX/20IfwPRkMtzDzRDxpg9V2CEriCMmRsquYzTRU7zWz9tWSa0kymmh+ybBp6KtIIBPYlgmzxb+Jw
# DATA 1uMHqRmDvEuOUMcaJHixDHga3xoriCJnrOIbd97qbxYqZCOhdlEmWx1pWrM2OKVopTc1/M85/4R6Oivf1m85yJgiz0Wbw3ZJdGE0
# DATA /CLlU1cXtVw3hpbLuhKpiAr5vpKMhY7PwxIfk0vfJYoTKkUMEjVB6YW+NHT55C0ggdwZxJnIXd4yMxwcd6hwkrp2cvKkt63J37ms
# DATA t1QY1Bw1glR8thXKFAjVg/V+g4evlfEDWU206sik4o7L9o8QG+WtIf/R62GLnPJtJ57PcfScJZkRejaUjBSYOQKDCLh4unoT6860
# DATA cYfncstfkAY5RJkeWKZUz9nAJfvvghwWxtK0qFVDB//BNy7Kdm7Jb7TxGHsPc0SRkRhU0SjPS0r4XNnmn6RbESx+Jb/Z7nIUe1du
# DATA gOfsMQzRVm0DXNm0wfzy+rzN+wegjcFsuLxaVIpa68R2zT2oo+nWJNHBhhRPGe6bKWXCDbDkB1eyGmDAEb6LCB2wQ3tgRlyrFIWp
# DATA cU2ik6dUfiZ4FSGWp9IdlW0bbNVwAakZVdUrEj/rKNR7w53n00LnHz358/Ng/We763/WXN8aXHzygycNTFYlA4+lLHVjIWUVJeHh
# DATA RcywWlj+1bxsMiOOYLiLt73OnRqQhlGrUFs9CN/YYjy4oXGgAnUS2GU4EW+bCVFIUMKg/ol6H2nd/N7I/mJcKetR+XNGWSN+A4ud
# DATA nQJBswsKeDz8imV7noO2Yf2eN2Asm2sEXVGXnxbcF9AT1TSvPvlm/s30ySVsum8KqFUsUxy+qjcA5Zw+1GEI/J/VmXQ1x84uWNRx
# DATA CaxH+j+ldc7zibM8vyhZdw2bMQfyi75KEmAlnqkR1SBIjm+m1TK3fJ1JAKZd9vQcH16ULoMGk8dCyi8BmB42cr573if8qOB5/5DJ
# DATA uvEbm+6XUwbLvjFCk6ghff+T0j7JQ//UR3ygMeTsGAcqJP2nOkziNqxqdJy3LnDGFVKlRT0tiIGiGkkKnV6UxmwJNFWyX+9KNB5m
# DATA 59pnl7MhrU6VsFPSI1tE6XLRwML4wPu/RN5Bh6st7lxkJRlP2OrWCDvEkLv5yofSUTctsuherzgyL4sre6WwU9N1ZF3paBKIyGMp
# DATA B+xD43EgsESy6jqsOxx2mQXzLK7mOVwTvWTEryzk5EDSztaH0PdSqyXknKnLhZ7kcsI0cQwg8lXRZEtSaozSunUyQGHqvLdyokRf
# DATA Zcd+YlZEGhRWrcYU30Rdk1CRjuMG/SQPrMiKFRz91DerTyQloVamKnqzMcEM18sYnQYr2kpYVkdUjV+/bpEs0+itOjasfariMsYS
# DATA LVaaA1ajwbI0DXR26aDBm2Sxh6lcO37rKWiTDSn6L9kFqENhxi7H06u4uP/2+T8xJiRj7HgwDm6RbGa3323+T6fdbXVz+T/tVnPj
# DATA D/k/30n+50dPltn8yTCZPomn1/7sdnGVTje8tbW1F3wjnc/laA2d8En8zDJoSCFUB0XIqMF98ywNX2PtJNiTDejOU2VE55fE9NR3
# DATA TGZXn0fTCfIK9fWnGd6izZ/TjEua4FjjZKiKkr6Er6rJXPeZ3WbqI1ZeUJ/Rueh58JBioqBNAD9cILMFLljFnqqDAfLAwQD1RLpa
# DATA G9gXQIuaWU0Pg3d+TKTCip2HaIwYX89tMgkwa5ISV7N4gMzJ87woxjq6s1kcqQg2WLWYS3VT21ZWW5IplqjaAJTy2LICEXR8D9gh
# DATA B35BbFfxR+ixVtu+wK5UsNtXv9PVolbcFddOv0Q6O4guYvPUajVIY+CZRZjOZW6oD1lT4yvS0U5LJKZ7sbpnrEhV7PktyK5t/57u
# DATA ycvijNHAb1m15tjOPC1eCLU2SBNZlT2ShQXRQSQk10YUxzP8IK1rOmak7kBLlHkuiUv8MwYG34JUoNEBJDM9aXBegT1IJFhBR5TM
# DATA s+ShPW1An3lCBUQECFrA8wvHWr5G11ZstWIA+WeE7/zCAqtkdaihLA+JSv6Fu8FIP1AOp4lMo8p2QWnl1ucVzkayZ5l/Yk3RmQHp
# DATA 5gB/VZzgFG3NYhDNi6ySg/37/qnggm6wxypfcuaQky0yLgiMGUXEWLKnklkdxeE4mFtlHIbxOL1pFFy5KivEwSZ7QQqIvJ/UCZcV
# DATA vYb0aLvUAuFtXslTifNzHnkjKi+dLmePwZwzMYuMqYNVFPyvMbtvOzND1PamMzRdDvFDhF2JYlxSBtgi8ghz1OeDdLaQvt2JKDq2
# DATA m12cq85KCH5Fw/xEHa+fsC7Qu0E0gdKq5pWQl1bEThU6IxmMnVVmtNzr66CP8oe/WCYxGESSqVpTrJgy+KKsyNQvbDBQNDfGaRAh
# DATA xywZDfCKRxNgpI+hMxCeDLDehlGVvbaST0x2CecKYlAL9+bOUTqNZVojKYZPLeVEvLxm4BwHsEl5+vKQ12uPiF3IgH45pJYVEoNv
# DATA 72yCcEHg4zDUmF+EqTZ4kg2RGg1pylzPfX0771QiL6Ox1pDhoEPzcSM08KQg6FWDKJnjAlZqxSiK//Ej+5L4IQcPqTOVsFwv7/d8
# DATA gkWPuV8+sMmvydHcJRU7z2P+Bf4uQuXiwsZzMJXsOqWVsE9vlVrCT0UvcdgTITG3A4VEz+aCbPn+HKw2JfPRlB4oqVxFrayubzXl
# DATA ROad1mZT+o3ANKeDQjtcx2uSwh5B1beKMEl7anlzRWfy841+qLuwuI+zUxmCVXsUNhEB5+5VIiqqGYp6yYduSGJ/AENeSYCfUYOU
# DATA jomq8TuPz8dmxuNqKJSAlQbsnXWynE7Jg8VW9IpWX8TBeHFl/4JNlrgjUTwd0eU+lStqdSsrHhJ9CVSl6y0P82T2LYCglISpGv+h
# DATA 4YfzOHhtcsZx8bMxKIjVtjDuAMvCfokUK+6Svd2j46ODvd3DweHu18evzgZHx2eDk/3dZ19XFKOUA8+D5RSLZlXnabqom+NvNt+0
# DATA WCTZYaiMgO0hLzUux+mwql/EPbT+caXmikG+C6qBNRzI/qrClzgLg1ls3kRSn1fWv4netjp38OeTCqfdNthHLKM3kmyQ3U7wKHe1
# DATA xhdwLvQDYFz84z1SoPYA0xS84GkPmJ3/BNM8w9fLWfYEqACvOVlnL0YFHmnw8m+LSdeYvEaQJmkU7zTTPp5k4AfZDvIOFEhg3gzS
# DATA 1/S15hCWdMTRirweZIBU7ZCTUdSoqn5R0ZF1dGShYdrA/3TA3ryK35xvb1rha5oHwGW9nicTUeiETqgAiI1VW5aCKb4r8LEfXBLC
# DATA VJ1punmFbo4xhZKpJgoYe9eWIk02PdE3LgSvh7GaJdFOkd0Ow6TlEv9M+mf+IF9FayLmdT5VAIorHUnC1/BUzIrXLc2lsPMOjr7c
# DATA PTx4Ntg7fvHy+Gj/6ExGs7wbO+RTqBK8wEHpJmfQsCoXGi7TuJTc3cdE9PeB9OrodPf5/uDZ/svD469frADJ6jOHYqxVGgUcPqO4
# DATA dhknsEGClSWYUAKU2BdVlxFURHP4pjFXh4GRB2zencF/e3d/hpzgmwYKH4cflBkuikVI2pdf2Qui6BZVkMaQrvlbp/s7169n00pZ
# DATA B/qSyQKf4Qoa/Cv2V61d2NqswVFBqcV94VnCgnrBpYd9CFs/S34W+z/yN/2P/Vaz3VF/bAybzu9d5cP9z3f3vga6O3p+8Png7PgY
# DATA WP/J5/sVtVHUTsVYs1HqeRfoZ0lGALPMNr+LknOJd37MOT2OqPdCCwagYbzp2RBEVXFPfg3Iu9aYk6iofMyrmRMR3IOD9pwQXkXY
# DATA J/ufH5yenXxtramBtYGmEKgq4lMjBabKY9W4fcDnmzFvRSk+thvJdOXar+i0JEtBvEQUmmNfjMUxXpjgOtsCuUk5qiZ1aXGwLH4u
# DATA 6nOpqc+AU7oY+xbpfZejwArwaQmzq3mK3/f3eAhzJ1UyFVToQM0iTRv+LjPuiGs5YaWYbCElTYKp9KW8Q3UfvTKsrtcls5ov8EIf
# DATA AFc/ta54yhYpGqrat+GZfGxLdbVdm8w1a6S6CpjIpD+mJFZlhsGzabpOBWFmeGVurH8DONcJEUuVjbu+ztm++JnJkoDQ1a7yiq/x
# DATA xlkOH2kTLSezrKpfBfE+xTI4gyALk2SHrAN+lT1QA2WfvaXVk1MtsBWsr7gfVBm3qnhMLb79xHKfluVEGu9RTjg6pHVXAEolDThD
# DATA EVt1HWSawZLEvEymb8jwq9RqJSqj6d7Z+C5fXc2EC56gR7HS4rYp8pHT41cne/urWKfhKXq9P9mhUC3oVaI5BdFgEb9ZVOFxivrM
# DATA DgZX1zelhxlekD6nVKfzRfo6lrKx9Ik4DEbxIrR65pVK5fzPv8nWKm/vntYvPoGvdWtgdsV+TA4jfh36qXya+35uvjODpu1Io99n
# DATA Y69wfzza/kbYrP7P0FNbFzet5bF1QAJEntuerywPlOXu1vvqXo+3V7YLHuGS/p280BeiTwkCxOpY5fDkuRfIGYl+hduyYKSY/Yon
# DATA y4sMoZZT4qxh1Gs7vDPTuS43wr4OMV2yko2T83oUPB+PUBetx2oHa0iVEs5S6B797D7rTjdyVmJFZ0ZblKHNVrtneFTjJI7YkL8h
# DATA iiZzVBR3e03NG78IcokLrEz6KSGVqoYQtkTjieY4/It2XNU+XB3lVRarymLWc7GDxOitWD4Bi5712/LhCb3pcvV5mflSld+VWWux
# DATA +7ltzzxW9/tsd+/Hr14OXu6efVGp5cArsb5X2NvSPryCtlVqKqqhNrP1PKsVtmbXWRUoNa6dlwtQiGhM+Mji+dsKnVTbthdWJe9t
# DATA q1Bwg4LG/Csved6FWsEBVC9GKOKv/h/5MHC/f7diJ4rbXUbinB41c1DgQQdLsHKossHeWgrmNtGg4T+omLHLd5tneFcTdn/NZsOF
# DATA Kn/h8kbexjFdegew/SyZVQ18de5qhQKQp7CVGPM/2uERzhV6Lx6jHIhWgNUnP99/Nnj26uTg6PPB7sneFwdf5lWEEj+K7SVyGxNO
# DATA lHliuBR7+P3PgKPsq9IGRWQxs8LynMDiqKdaqUChsUs22726FVnpZfCrubk8lXDGTAUzlqqVd//v+79594v3f/X+b9/90n/3z+9+
# DATA 8+6373717lf88dfv/yN8+a/vf/7+r6DN/8YPfvvul/D1l+9+DX//Gv++/1tOwELyUh4pJ0ql6jVKhH0cB9PlbGCMtbxD0wn2FPIq
# DATA 0K+T+TrLA61D5tOkN2eGcl3113UWOfyREpgLNjAyEOWXa1jmxiqC/vYWcEGxdrvieZUaxyxR7Nmjlvb244/ZzrWca9tl3rG7nPVM
# DATA uKTVMEraxb0+CR46jqcFm5zrDitzxjUjLAtnOSU9DnPw2ey23NOUe8ieNzMRPOFSKudKlS/N/vwdk9dT4s3Lm9zKuadfJ4U0nj7O
# DATA If2QB7ZmpXrEU/IK6JGUM3eKpu4Y7KT87jBJQQ+6RL+V93O1B1ccRyv2ihNWsDcMU8KOX+bW8YoUYZa65iy1r4iqhHDum6eeHwVW
# DATA Do5Oz3YPD/efCXAUVl/gDVj3OXvrasoamod3BcwKOkflnbvf/vZU8gHxn2JGGPRqwSMmA2KWpoTesXFU6rr+NkEg7IvEj5nt9/39
# DATA N3i6MllQdaP5NBg/kWqIRhnhvBq6HCcZ86UuLHO/PdLKEIADyHR1/IlXp4ABbGZ0syi+Vihzf32EM98E+CzVN3HSH4gK7ewHoUGV
# DATA T3DBrFFAdXQEqxd+7GDjfjc0xxufHeDVH8cnX8PmGLw63TcQlo1Hd4trlD0Y0DCTP0M/DW9CPaJyukiGBciu0AqwWr5uPHb3uASO
# DATA 2uOSM/IIZjE3vFV5AOjq+92HlM6AQfnWxGTQO5sqFQrwFtJ4WpWvxAHxuwGMxkSztrhFK+e7638WrP8MT4CZj4PG+sXbZr3V7t9V
# DATA 6pLvNtdOG6UgWQM8Rmi8PDn+E1hCoBi8B8asJOXb7/glbmB+TKGd8gQFyXr4vfmKnZwm1FVsnP6Q1ReGr8xp9UDUjrU6vJRFo4bv
# DATA 2VG7iYOoO7n8Uh6vbkshbi4lH6y0T2Z0qxqeu67iCw77zIUloKxmylxXlAmsriK6Xb4LPKt9+xLvdaB+Voxw3tS2KCZ54ICO07nO
# DATA tG6QrFJvSXN5KGPkQjQHjjnk+3Y7pjW1HUPciexo8o0UMwQq7B+g9AByDLhZEatdBfz+A9kCtRIzXSCx1CaJdCpj3donq95Uq+e+
# DATA yN/ufxOLAxqvAFpV4hDAJG+s55PKdyEuLL4ji7GtMIrODl4RakufxGmgTtNwkQuvPKaRJ6GiDSbA25uEZSN7Sj0TPZbhzpVfDY8O
# DATA BuiLHCxSznZH2q3mfP61+n1OFxVtexaPArp3DWz2MV4joIsZ4i9zVRoVjxKaYw/sEKHrUBqFgIqa2DReLubBeKAmqPrLeJbnpH/O
# DATA xB25Em92gPH3iYlVtEQunhwNajhqVgB6fjvQHN+iCoWVR8Sdt39PJrekG/pFa1o3mQKaBqpdyfkMmwsryWJe+WinLECQQ0v5mpH9
# DATA TYtmAobKKWc576UMkFjtxu0hijKss7JqLC4gxwTXjXFTdPLlBDJudJaoktyIXzaamDtoSVAbDTm10UWBPHQ9bwpYa4eD+i1t8o8U
# DATA Lpzghi0aNC1uFzx+vrLGJEZa6qYsB1w7DZdTpj6jEDj75F6RW2dFwKaym0GZ0iRSt1ZYFfXCg6qSZHS7fhfi2XknRqHj5UxrVmCi
# DATA ZfrLcJmMI/42W3JWKlV81g0oUxcpQ0ZyRhcp8tjRI63GhTEod0zvHwzXxzKq6881mbJu7q+BovS1YuiV+ykSilSKqOrW58qKuCi1
# DATA IM7vsx4uvGL2lBxe3bH0ID6DX3bKRPJ8VgKzP71mSDC4CpxL2qtR7m1uo+S8coD1wdlHZ96WH8sPsJR68ekCw5MB3bx4cPa18uiX
# DATA ZIIBnxhIcNjXgFclu+cIozUg6eTrsxhvNZYUH0lWt/nFiji5FSPnODKPVwIMks/vCsxDUfvHQ8MOHw3QRzs2fI9djGfHez+Glfjy
# DATA +PDVi/3HLIhSxo2NjQe/TxUpl49r2RgyezI9bMKKKu7ZNSUx6/bpJEe6KoOjVAqI6qF68dxl/DDJr/053Jd9XkGrNsU7KrInlRIJ
# DATA 80C8I6ET54vbEtIDmGVuJKVMkrF6p2rmVSsLapSLM91x3cJL+bJrED5iGMrXOqe4qLiGfrs0XXSF5KUgHGhE2w9MYjX8bjuGqe4X
# DATA pK/TTM7GKxntyPT7Q4KUdnOdl8CO9pUXjKVawYerZRzHpvoD2/fVW/PvVV/Kll2/fI/e5AxSvoy2Elf3q2ik1LEkS1xzVLryTf2A
# DATA JsZ9Wl0WXna1UrSaShL8lZZ6f6K/brVCff1dmFeOWl0eVrCSnRQCd9dt/x4UX7V5LD/GY/TOos6ptMgP1PQ+WOf87vTNshNmhYYm
# DATA Nm/U03xQqTwKohmROpPkPSpqZDeWaIn05Hl40+CA5MdgQGrGYIByfDCQY9xUtWFOh1q4gkNjd365xFDOS3pSjWItwnYGA+Alg0HN
# DATA ehODnoNAXqkCIhE8LLQLis3OS2LXcvtJZHnUVrxrnyEJr1JE8s75Y46HXNzfLWcqrJv8qoBq6u1UqODTAIsVKvfunApHS0f0B7tS
# DATA SY4OhyeGcpk1VCKEdJ+j0WKWBL3Eq8jv60Cct1oW6lIFJp78iH7sBJH/590v3v39u9+8/9/f/erdf8O8kF9gxsi7//7uN+/+Kyd+
# DATA SNnM4vEYEYZVo1DW/eNT+fDj+JY+FTzrp7cw4cn+GzyA+u7/e/dbGPuv3v/du38UGP4BBv81/P2l//4/wsf/RpD8g4/5KP67f4Jf
# DATA /gETVN7/H5Si8puG/+7/fv9X2IJ+/c8AOzT7LfxEPcHXX7//W5zX/09ZLr/GmT313/3q/V/jwO/++/v//O6f3v8c+voXypBRQ77/
# DATA WxkQU2f+E/X1K/j08/f/5/u/ef/X7/+uAXTxP2H9l6t4PCORP13g9bKkIX7H9z/2Ntq9XP2fVr/T+kP9n+/iHxYoWyNPtqTjrW37
# DATA a8NRL2z2R1Er7g9Ho62tTjcMNqKtdqvbj7r95tbG1mbY2oqjuN2LesNoMw5amxubzVFnCOvWjUZrmP+4Rk7jNXVRz5rcp7hmbu5Z
# DATA o2qK8MPGxmZ/U+VMrhk4Ov2tFoLR7wTDKGiG0ai3EQ3j5lY/6I3aLXhrK+x2N7ZgyGa/0x9uxP1m3OrFw2CjNwqi7pq6/Yb61Ved
# DATA loHQ39ooAaAXx61gIwjiEGY57A83g2izH0fDXru9FbZ63WErijpBq9VrtVpYyiqI2p2NoDMKm2FvM9qMXADsu/bKYNjs9rslQMAi
# DATA 9DudoA2jbPaHW/GoG/R64VbQjjc6IUw46rS7G8PRcBQF4ebWZjMKtsLNja2toDPc6LS2hjkgSgp+lQHT6sNalqEk2uw2W3GvPRzB
# DATA omz0O0Oggbi30e1sdEZ4yVLUDEbNNuBsY6sFiGiPAFdx1GptbPTjURi60DD7GQzpis1VkADZlVHH1gZQxlZzoxNHvXbQ7Q77zU60
# DATA 2doANLV7QStsb26M+u3e5rDXC6KNbgyY6bR7nWir329thdGGCwndczcQIbwCks5WtwwlzW5rA2bfbrY3A9gZwUbYCnpxp9fq9WFJ
# DATA uqMYdlAP8NMetgHUsBMPm1HYi7eaHVguoKsSQLIVEGz1SkkkCuNmOGxvdUfhKAg3NoNu2NzsAS30N4fNZr83bLXi4Sjs9tpRsxls
# DATA NjeBVGGH94fDfn+rG+Y2CqjKAAIdFy2HAu/QapeAAQvSDkbxJjwftuL2FtZxGwa9dhN2zGijuQVcYqPVGUWwjWDFwihowXYGBIS9
# DATA Zi9qNzfzYMx/Ngymq6ii0+qUwdCOuqON4RCG7QITa24B9kftTr89ClvAoDqjzW4Y94N+s7+1NRqNhlvBVnurv9nZ3IAVa7Z7bRcG
# DATA un1vBFrODdjRKyBpwyqW0Wd3o90HAt3s9XvtfrMLvLMdbW61R1F/2Bq2N9ut1qgz6rZbW8Bho+Fm2G12O0PYyrChgYZboxJIMrC6
# DATA Vq1Jp7VZRpwxLHF31NsabkRRvx92t/rAJUedfrcbwvZpDfu9rVEraAEHaXWRtcajzWYz3Iw7wQYw3KCzAopBCMxsnF6ugAYobauU
# DATA Ulu94Whr1O3GzSCKh4D3/ubmEPhmtBE2g96wsxW3ul3gIcOoCaS6FQP2Os1e0B0OW2EQt5ouOKTwDyQpM1ncrtq3nW7ZAkVbUQsY
# DATA Q9iC/8H+7MDW7MTdDlBwD6RcN25FsBSjrVY37kdhFLVbm/FWpwlE3G+34q0oB4syjVds3G67lJ2OmnEHRBpMd6PXDYdNEC8xMDTA
# DATA PuzobguESwhDtYI4jrZgUdr9MO5sbcXDFnC2eKPZcmHg6qUDkuercNEqA6OPQh7Y2FYYAgGGWyDVN1rNeLPVgZ3R7HTCYTfsj7ba
# DATA vS4ADDt1tLEZA1/fCPt4E12el9pm1yph14HVLWXqbRSyMQwcBr2NMGhvhL2tThTAJuv3onirC/u2B/K90+sEWxsg7HrA+eJ2FMFL
# DATA Yau7GpCBucdyBWqAKZSR7FazFTTjYHOzFQw7nVZ7E7htK+q24Iet7jBs4RI2e8NN4C+tfhiEo2Yv7IEK0gb+jlR8D0hRiib2SpLZ
# DATA KGNwrc5WswvoiIchEEYvAjHcbgWjDRA2Ybs17AHatoCfAnQgqXstYHwIddwBimnCPrpnqUwBw1U8d6PZLVOTgHvA5miPWs1OHHQC
# DATA oJo+yrZ+tLkJ/20Cl+1E/VEA6k3cbwVRZ7O7NdyE5QxHgK9hMLwHpNk9whB1jm6pPIb/24i6wHKDDuzszSAGlWm4GcXdXheIeWMU
# DATA tYcAVbvbjDZ60bAZhlF3Kw6C5hbQd9hzwVmMVwrjzmavjK20tvpAFCBvQbYOW+0ukE0YhsDXRyCW+s1wtAnyEAhk1InacTAE7g8t
# DATA N0AiD3vN/kaOXpajm8HlMphHqzgtkEOZmjbaAOkKW7YbwiYKWqPuJqg8QdBrhcDzm6NRbxRuRlsAFfAlUOjCLVClw03gOL1Ot5nX
# DATA SdhJtA5rcY9OABp42WJswRLDYsBYYTACmRN0gWO0QfBtBcA8NnoBYKU9DIHNbwJrBQqOQVXrR60RkEgUK53AE2DW+GYnJEb6es0X
# DATA 7xIVNtqNNnLEO+97f/j3Qfa/UcD/De7/7oF2lrf/Qbf7g/3/b1v/9zOsFRFMfXXoYi4Jb1L+F0sHJZPJkjSOup+ORlQjjenJD1O8
# DATA R/C+ur98Paf6Fs/n01R9ufxZMlOf8aKbcTJUX5P0dy8OfLVcJGNdHziYo59Cf40nM/s7lwzG/IST3b0zvPWizGFW8Z4fH5/tn2By
# DATA RuWb6ff9k/0XR7t7r07PBl/sH77cPzkdfNn6BprtHz2jNt/34dNgVavdo70vjk/oRnNy1eIJsflwrfrppPbn3HLw2aujZ4f7g9Mv
# DATA doHN7lTsW0AqP1irec8PDvdPMR2lkt/gFc7zFFUVv9luibzTvOw3R02wLy+uGIsN39GGLN0eOVafcrJEt7Rsb+XCty0vZ6CcnluA
# DATA cGaNvFoHLDzV6hihpcRRgr871jFNyJLQfKdlwSjRExIDzvlumVL4u/jJ8KP2WFVq3ovdnwxOdr/C0vI9t4gGPcIFh2ft3KPcybKo
# DATA iout6hpiZe4oDgGOqlMRQyJD9FxdcTLky03qROC6TJ3cVmJ1Ku/Ktm3IEV9qgBnV6rJceV+k9+B1rG5b3vZWFqWrUK0p9Z/qp9vr
# DATA 1ukH/H7eWL+wf6p9XPu0omKk955xkPsLhHkJVLo4E+brD/CGhFhd5yGJmhj2WdDVkdXKujpEQ7kXo4SPiC2WM9i8WGMcQysY4ZXS
# DATA i1iPKMkAHVjPkSvHVFtcp6jm3Vd9QJ3dNNCo0p2Niu7aWUeGAe+kSfjo2Nx+BW/9RVwP03RcNZ3Cr9ZMdKlsIBXadIJOlgg7NoHx
# DATA Y7WKvENDTGmqMo+s+T/yW/ctxjN9M58sxyhNF/HcnFESXotFR6ZOmI2+1qW9L+fJZaoyeL7sIbdtxNOIs3eALT+YY3xgbmcqg1At
# DATA FInDZCoPz7fX8VQP9n/BIOHzshLKCFYVH9pZRSgynu2e7foVqaBobwx8uLe798W+b8sB2iDq+0b7jvYC9lurPeZk/atp/GbG94Y4
# DATA s/TlqiKzHjgvFlm6Ug4TAWUW3rvWL+RCRqNjyFjBNAQFwuVHvJxzvDx8VmU25H/C/EjoU0Hs0Ki8nYPQIuXaeVOWpDpcq6zVzlsX
# DATA mi1ScSjN7nRCyz0DgECBbsrF9BrB26wAd+518DMMV7d3lamTHKjqKZPgTTJZTnYUkzcc8sGCm/mj5UX8f8HYptMOWDEMc1KW42BO
# DATA NR3MGX/r0DlSIw+QzmDdK0B8NT/IsFkcTMxYdAXejvxMpxCqMhPos+XQDgkH4Ary/BHwUq2zRZr6Y8y0cakkL+v0dQtcJ6M6D6xL
# DATA FnB4/AFG32j3e5uPwZV0VBhfZmydc8Oe9XHnWMQk7om3FbZi6Q5tETZ1rOJvwnAVXavjjq4rhVfP1VsXD+6rV9NsOZtRNqraUQru
# DATA Su1fX8IydGomF99e1pZD5Wi3ajQHWR80JAstunDcrfbCHTPWnZI9VukpeqoqT8l+w7UlhVufKuSSKOpop3xDGrsfzLxcYSuqUvPc
# DATA VDmlAvCpnELaWDkScfXMCdH1C1hj+Gl2+5eg4df+UpTOv2SN8xtQOWtydPQR4tDBLgJFNXMKstbCIher0EhElJHaIptD7wByLvEO
# DATA eJgusAdTPeZD4VY5sy7cmJxU5Y4ZFszJzuTc4ULB1fR/6DuNkA4Uw/5AOLBQntkN2XLiDu/ogEwAqm4HUphYCY/gY0xbq7gobgVL
# DATA FnGleEkoA7ZWl7JkUjbRkYNvcfW3WYTR6XldnYlP6+giZ3S2XA7wvC03e+SyMUl7LFbpsc8AORxeb+M7ZWnIfXVVURJpEnblImHf
# DATA Ti+64i9bLSQpsE6Rq2YQf+YWeQWBmpfxq/v5gOtwQTw5DMGPUi6ihvug4ogYYTUf7WiBozFx/3nmorbHF4uvYD1Oz0UWpC+/tMUx
# DATA teYjK7VCvXm5/xIhd+ndQm6hTXmlqNUkr65mnOB9pYA766LTFcSvr9srkA2wL3OeQ6Z+D5GZ4tH6pZLk20IHuImsV2ATKF9UnTWW
# DATA Wt3eoFZTGr2WL44hpRANDCvqn5kj3bKSuEc//lhmrmDYxjHuisuvzyG6oDvH7yRlmtPrabGrFq2ota7l26sqcD0EVbT+yTCOopzW
# DATA bynVObtRzoznbMd8Bb57jMg66K9gI9gWnRjDOGhEDr4K33OJ5tZ5f/uixCB0jEDaBqtNPkc5UsOIciFfkfn3VhVXXS10FO5KpM/P
# DATA EjmJz57axrDXEatIhqxrcrXydck+QAdu43P4Dx5fpn2fDn+6k6SNz3CdD46r3Het1HIAksoZDsr1lTccRHN/hMzbd6eZFcSeUgHl
# DATA zDLNQlzDbOiUTAKH59MFO5X5NptBkoFtYJkghskVpCoOAhXLj9UCG5QHpCtuPMTVzmAOIK5u84uY5RwR3CmJSO6+1OXAz8BslEq/
# DATA +sWGlO7VXkbzRIlexh7WGHlSMeM0dOWRb77J//w4DwReM14gUcFjJX/SBYWLNcKFhfL4DfnqaWbcpMaUpW7ouBlos25HtKpZOqsq
# DATA Pldbxd31aw6bV1c1FZ9rlWoaxfMymRIGIKTsangPiZR0uZgt6dyAIczaAzTM7yjSvVlBuaUyQE44PiQK8l6t6Sjlg0YEzFkwP4Bf
# DATA qkV9DhsSvdX5I0KoPmLEwt9xtIW6D4Kg04E/ZcdyMLuflhzfr9sIcqWLxbc1p+PfqsTI0Cqbx1lWZbzhBiaVGysqEFQ7TV1RW4QG
# DATA CwpdtQ0X9SH77EHXHfXyoVYNveTn7DEB8xOORLHnkAqiYOOGTF25vrSLLf+miDgjpvBGXkbleQL0/Wab/otcu9m8UN2w/UIP8AhU
# DATA ML2M0TtuS7I6vuDWk7SkOXSkoMAgmtLTuH45R7nETqH29l5a5a3Wjmpl2plbFnTBCu2hfKI/NdCBwAU2WH+paXZCsTuxf5y3KyUa
# DATA nCKTnAGj3Smo7+qevtw/OT04PlIDc2WPBvtEH+Pqk16lkBhHM9RvJWaFlos5o86y5j7IhHMxwXcHPcaIewwrtN3E9lNFInizNlXa
# DATA UOeZnCqgKxbYIRwiQ1NWxVn17xpT5HASxMj6PZZMbHtXuyIxocZ4I7dVp3m35PZKU9eteawLDQs+3lYKHWgmLrbetsPb7+4VQI7r
# DATA q3Z3Z228qnXbA06yTu9giFHd64TsZ7rYaetL3RXPk3LIBReAWv9Huvgtd4HuWXv7LZuET21bBpD17H7WUXNeIzjVjZDUWm0R9heI
# DATA 7BgwW2Qppnw2hleJb2EFf1LkbRmbqnONpkeYv3QjG5c5mlcNVNYdbxRn/uZNs8mRLtNmRR2gR4pAc1JNXZyk+2UT+J6rv0RTAvu4
# DATA 25XTfcrANd0A4qx19x4qjFM4AW4al4V0VtZffDQaLuNprC678XK3rhZ9Dvog9b3uBlV+0vU0qDOA+tyffRiw5Awgl+B6CSpWPL/m
# DATA QltRgBkhkQV0w5dKcT4ljmSwS2/lqhuqh5nrTZKUcIc99SWHga5gAHhB14WlGlERzYXJYTIk0igpX5Rf66rtE7y/fpzoe6tJIcZc
# DATA o4A4DJUDU0lISJn4GcPyo+TNTqUhBt46RkGS+Y61gWqrKet3dObomuMGTpFHDhNSfPsx72knTqfjttdNTbV/teXuLZ2QZvrsveqh
# DATA vGiH0KaQJto9MX4ovamZnjQoM005jd7St8b+/k8OTmFLyDcQ4fsvXp59fXdPiZXCk+/7u1O6a8kKfuP1TbPlcJxkV7QNMpT1Zg+o
# DATA +0Wvkqyku9k8DcFKwcP4VD5kAVsmXgJT4Cv9fBVcUokdWPxB0vTKZv+7MKP7GRJQijruXsKbuB4K4b7sguh/XVZVWh8DJ6/pcHWB
# DATA BKdZHk3midxeYe5R+cjmJNbvCrn6TaRnp7KM2f6Pxrn4UJR3D0gDWahk2pVUguHkyMZ8spjH1mayfQ2u6rHSkyFEQhveed3x4Npp
# DATA SvSCDteDaVn7vRQeSGeK1uzSAWgdUD01jBFU6lrveqBgQL6Gwb2NCUuPbi3B30c3R5r6MHh4QYrNHyhtoKoZaERStQhCoCFLsrZ0
# DATA 3QFRo8flrzLOrXcdY77QiV3wgEsWKK2XmkqakGWg6aoHrK/yF0sjZpBYLa49XAiDafN/kTMG+dTb7z7/v9XqtvuF/P9W7w/5/9/F
# DATA v7W1tZMYK1T52XJGF9bEkVUZmXO4pZZ1gE4BTAiNoHGIysZoObbvpr0n3Z/S9T8gSX85FH1G/3KrP6LP1fNO9l8enx6cHZ8cUKY7
# DATA H0iSEjDob7i8CueNJH0yThcLMOmfmAtsdZmYwk/5a5tW91GsLOP0V/I43/c4BQ2sDKr8g5JbXLgzLnNz/1xVJZziL/lh6Hfo+c7j
# DATA GxcJqRY+rxaLWbb95Mkl6CLLIXrF9XAnuUncOZM1YD6qC4bjzjt4sfs51h/MnYMQP9L2eXN9K1gfcfJPzXu2v/vs8OAIc+AphqsC
# DATA LbM0S6iakr41wWT/Vf644lwrV4gGm8uuJV/6jysU/FWF0POt5tJsWzdTYMAOC8YDLMld5S2F6eTpgjIuije96BI+1r1G9BqCy+9b
# DATA 4QSdpo1RIHzIBSMPIr6pMR93UHi1og+mC1JDrR757gKG84GbcJwbV6sWICewCGfBZWYqiH5SeP6MrGnTxCveo2i98cjrGdL5JQW+
# DATA zLUSDe5ELrK0ag/foPf0HKYgxdpG7n2DXOzRpiWqUWezoHO9iIWCrOhrl8sbnC4c5Z63I8/A3PkoW9HqvHZhLygAni+2fHlJRd9k
# DATA pISd0nngrVnSQS7eDOaexbucP4VkBJoOaJaS1YQj0ZXB1qz8YJylTO1kgWbiEoPfkyCLs0au193rFOzBIHuNPT+j4oPoueEO8OwZ
# DATA vQcd+T/FDGX+PcKO4/HI7ax8BUvnxgn0Lj7kaQn2LkqKa6kKltbGwdR6PAmThIsGijl0N+OVz7Wa7Rkb69ifoqztFTeAlq592a2f
# DATA K+E5N18u3Ggav6SO8BDaqx+jElwnMT1gVTiX24daL9/6sNFEODXDdW4l17+uk5RuTFKYLsYJqtYlOKqrH+74zbwj94xLWyqXATE9
# DATA 0U5B0wgiSqIB5R6098jcJUOOjx1La2jMl9PquRS0xCJ9OL2LOqeAiVM3DGYLvABapss/YqREfWRQdiag7m806wbwmpOFokbMFhG0
# DATA pjyczuMTcYTqYUlgjeEZOqjiKNNzHieTZOHmZloZ5vmxASRrBXlJ3Day6kPk+2Abce6ounmP79viS0ad0Kw048ismc5tEo8jPgqF
# DATA txHAm9v8Psd8ZSysRThgqaVM+oTK1wvpVVSdxYALK+pC5k6KlFpqlkWFy+cu5+mS7k9QM4Mh7Cv/1Iv67mwZG0xHzHvMXyDz9m2D
# DATA aO8OE4s/ps5dcJwV0b27Fx5WrdKLXONTyuq+juOZAIeXHwAzVfuGfrN0mfwmQsy2mwVcOChWxGkNadnWktCYuUcVyO9sveDEDe/L
# DATA 5Nb9MQN8MD/hpdxHYFVVV10gJ0nYR2jfFptfOU79VGXH7XRoDcvqS3zde6TtNHQU0mWqER7UY31qIlp+pWZdoK45OQKA67r9IORR
# DATA DmxNimoAQ5O6d5czU7pd2XHDEhlU6H1cvttUpdMFcM4wt/dchmcNSYf50Ga/j8XpPDUxJnHuw3Q5JUvT8URKA0fvLdnYZnhLC+bD
# DATA xnjfHAjCe1DKm3klPpWOsSM5RSNHH647OuH0gxV75TfO7+of7ehNv11WkvNEy0xBETAe3DzR9mrhyJ7YHbCbkfXH87nr7R1Cu9f3
# DATA hiNdM6CEiz94Cfr3fS3eRvA+omwdIxJsy0TxOEab9inwFJ+K8NYVO5wBEVLqoNSud3W9wurOJ1SHVy9NLaez8ZJ+suO3HhektPSI
# DATA U/2xLGwpy8NqilkTmXWYLsd8fR464ce3SrFNFqsWh/sbVfZwUQHktwL7ne2d0aayEMNTXT2Ybk1XDDZHKZXat3Gtf3ARXtsk+pCC
# DATA vix7MK7JVzHtKMt1RXtktVZ5XlaArdeVDfmAL1tJarcsrriE1V1t9IVk9v96zmFdpOH3OMYD9V/a/daG6/9t9rv9P9R//a78v19K
# DATA VFXnAwrnkIu82Okqtj8qLGChM4O7z9+bq9tyr/u37r8EO+wlmNxvVniDLd+v1Gux60/wQWdSW+UsF3sddvJlKKzEaL53jTTd+w8y
# DATA U2LS1XL6mnxvC+CJ42AyjIJt54iCZe3VsEZGPkLLEClFkPpzjxzx85IKGSrkzaGqRXAJ/CgD20cpP3J5M83HRMmsdHZLy6cGT1Rh
# DATA Fr4MpKjoj2FxS9/T/HGdnRSru7CyWeVqTU4y5IoAdILAeSyUx89hjvepk+/+y7tfcm1vVcj7H+DPb9///P1fv/tnocz1d7959/d4
# DATA hf27f8JC4LqSh8CfWQf9cldQy+Wf9pk680zOpz6izPzdgzOgWuMyAyo9jgXIf/PADChxmrTTt8F5hdK6L7b9gIg0QAJl0uA58Wdz
# DATA kVAgS0FXcPJNQssZLjAoB+aqPksISk701EJcMT1olqDjDWnmnPHh3lOOo/DP5IwQ3Dk+TA7YEmz6NDhdKJNM7SzodG63xBsdkoXV
# DATA UH548Czgu/9L4ZXruRPWf/P+b4iksJI7fMLy7+//hmrCv/9P8Pgfqfz8P8NL/8JHBksK6AuxWCDSMQS0BIC5qTtlmYCCSdTrIOEE
# DATA 8wl8uHsQ5v+Ched/g0T+7u+BahCW33BZfCxLD5RiFabHevfv/hmm8nP4/rcr4SWSAQjrJrJAsJ/n4L4ozwiT685GVmDprR7lbv0t
# DATA bOK7dbBHlm/W32KHdw3g3I3Ln1Vy6Vgz5cIY3RPEsnrefstQ6sJ/F2owHqZSsGJM2IAuzqMlUCeTrIdsTDjnex+TZWlzI1gIWIZf
# DATA vfuX939Xsot/UamVnbtacef6I9HxxxINq/DV7PkT8WZ6+sJNdmB86NSY0f7i3T/Cl1++/2sf/+AHIDOY3b086/HHXlyITRUAvC2t
# DATA vAKAigWu7IQ+qkjYB88attTf+bTXfk0T5dsh+GeY+8/f/Qv83y8esdbEiulyF+LfBBunZCpZYyxKTPWk/VASLX3LPP1/sPeuzXFk
# DATA 14GgP+NXJKkJZyW7UABINltdZFGDJtHdmCYBDgCquwXCNYWqBFFioapcWUUQohAhW/Z6HNaO7dn9MDsRs7OO3a8bIbUlqy2ppYj9
# DATA BeRfmF+y53XfN7MKILs145HG00Rl3ryPc88959zz3L9q7BdwAFaEfRYrvdHpECn6Ch2JleAw0OcMmcPJ6BSuRG31SXs2GQg55Sm8
# DATA o0+J9RVLJ9xOQR8JDMG5LCB7MUJMHPHnQoh/9Oqf4O+/f/VVAhD+BZUf+TlVAUFM/M2rL5OP+tOPZ4d+AHe5ntJaA8e4UkauzM7g
# DATA QE32+TVlcFDJ1K5du3Gp8yLIgAv4UQWSiAioBBIVrgJ72p2GYp9T0AdJXtb0Jb4KmXHJqm+lnVor+FFklf+VGOLPZZO4porUQElg
# DATA o/iMwJlJqFeghwn36oZSqOnu26LXgW9EZdbUKuFM+/hbSuDKAcOCb7VAHtpXstABrV1JTiicCOISazhw9uPltWv00omKkYloqYQq
# DATA sJLgod8pQcSLh7HnDo2Z9aZ46JoK86JHEocglGy6CKoSW5BFS6pD1fgfoYCCGAMyjXNtRXipxKdqC7oOXbS+cVbAWRgYeM6LA6kP
# DATA qj8bFUIuSBpIK3Hr70IRBuirfWYcWsGyGTRHKQ7xkUv+/NjKTUarmuMO4EidsiZH7lyoF9S7Bd2EUmlk1f+RZv1nsJC/RfEB5LtQ
# DATA 9IRHXwBZ+THxoS89kKD4Cl+9/ivrKOJD52pE9EanXewfnbUlTlYSjdk4049cra1VLZLFZPfj9WVoFKN7luD9Bewkk3Yg8mlZ4DJP
# DATA MJ00QX58y2H2ZL0gn4vZSe2EY911ZVar3bfLeEE5Fr/6Irp4WDfu1b8nueI3CVbaQpIJD3776p8tuQFpVOHYORcM6BfR3NGp1KzI
# DATA +JBVoqN5v2h3DovRYDYVZ/S00SD3KHqLiS6Lklh+xUNrOoUAhQVYeQJUUoHFBTC40JAQCdgB8BLx83eE/j9JooD9RRpdl1pBsdDQ
# DATA yNu+QCaG9cfgKP01VkDj43ShwWlE1Fl7Me5on2MnilhqglTrJLw6rSLOqK9HkxDLg49V2oaoH0I55IFoOB3NEW5VW8ecXJOJhudO
# DATA tQ71QAUmYfTdxaDRvpAcvp4dHFzg8BGB0XIKUsOfI3N49Y940CwKqmnuV3ijoWOpRJjSCw0zOKKOZXkmrIWZctrBntodRfe1pJ/L
# DATA b6/cZ/4CVv2PzGBf/y/w95dzdtqkdLKmbGfRUE6V1q3AU7+qEDFbzWlxFXVXm7/H/wm3Fe9ksK1/wZoZPrSX4Da0NluGsvSeJkSZ
# DATA maPLPsWmXJN/0d5r89BvJfcGILH1u8YIihrsglzoeCxhsreNM0TPaaVlelEPs6g7GIxOWQfoA66uQKlv+wfaJ1VcV9cOzh1bvpq7
# DATA OZH6ESEceSvIRUFGXsCdiaoy/iOdtl/i6So7ekpQQ0+IljPyUrAvL30Rmt0p1h3hE6SEUaHfbRciodOhUU/VGTqPb2vReZ73aqzc
# DATA d3f06tWr93BGtDdwzmedAVH6ntxTxEt+qGwb0+MOaiwkuo0dFw11ReOJyxN08imp9WryEYWyAB1/5aRQnupFLUOyFP2wIteLkSqC
# DATA 13+QKrT7FIL9nZadGqlS6lBZuugH+XkYgZMJ+LffUMlg6pHap+6fqBYqaiThyC2goCoTWC6SIKqUFZX6h6CZyNpxtBW4UkzYjzkt
# DATA RtyoSPPkF453RzR5v1ORmhKJlWbU3G9eJyVBLT0cjA65EAJffUo8YJhBLph2yoPERRlnax7jdGWVIDmWdLoUFzARaZUYp1mDPLiw
# DATA qPZ7EdN8gYXv7/4ShBkYu6WOkWe35spFlMshFzmKcwSUCwgn32wFb/a9caJoleaRTgopMFmryBnbHD+8lPjs2wyvnXaeVvsMaYPo
# DATA Yv0ZHXv6+6hF7qrbqloqP7jFlkWqzkUbK9/Qy5ZBVwG//D1rmyNIYmmceZNc/wPugk3bUb9kpea1tozz/2HosH4W1GOXWeFR0ZNq
# DATA xpOj+CXUA6V6vBg7O/RZGYlErV/RnV+jXX7b6KAcct3xlLLcB5xST0bgFnP79CGjTm/IXDw1In2I2KUpUsB7/b6ZBpT2LKI4O0n2
# DATA h43DGWZtKem+yEv7UTc1HzL6CqsAE3Qdq2evUtjU7YSG7B1aklBE2CuNSScqnCkjCmZFou+zOd67zIx2zwq40Wy8gPvd2iV9Dp1q
# DATA Rr8P/7+11Zs31vz676s3b67+wf/vG/L/25t0hgUfSrjQcg0sYGQY/1NIjANqE/IJ3GBNsDfQKZScR7Mpt6W8ItAEfcY7g2Lx0m/d
# DATA 0fjszYu69Z/C5PWvaWe6eCS5KvU2GaDIzZln3GfoxoyWWZqPPKMVJaYdqVnq+NdsSH+7JeTwIHNdliEwyikGVuFhp1t0m3RpIGuZ
# DATA bDCSNgZItVoql2yzVuVVO0PSQ3/otQ0EgPHabYkG/wnQABWrANwbdwdkyS4qr5KHmjywzGvooNGJrCe9fufpcASCdZd1HiA7U9qZ
# DATA 6SgpjkenGlGIyBGikDQ7k5lwABlhjNi+4WO2PNGrejIaM3Y6MYmSwJFAyDW+7LuMKoLjqh/4m5Zx/2xwpSH9sjLLnA+NRbQK6C3y
# DATA Z+I98s9oyHNLnaiVcTWEucV7whn8P3BZ+GfUsAUDkQkQ3VRct7ZoWR9VTkilOzIxy+58NJjwiFFGyXagx7j+ZrOutI8Z+yi6VbA+
# DATA +yvf7QKuY69+5zpX4Jx1qli4gU3bHUpgYXsNy4HQdflsJDPF+9qInDXjPlxPTGyD5Dm2AMSuGfAxpTTvTBu77c2H2/c3apzpeNrG
# DATA d8ZnFhv+cbI6ArZYnpoendrkayAtePMe0d02h1+LYMx/plvqTwGOcCXle+evyMfmt6hD+h3al3Fb4Br6a4BscCf/zesfs/0db9+/
# DATA ZD9EMtj/+vV/SN1EkG2BtVxVBdqOk0WKj9KmwUdMB8qxIM2E0z+npFeVn8kPETxra1Sg8TnctVCtK9CAB3TF5HQT6in89ouAxOfV
# DATA NLpUAGjRhSPQl0mRXDecYjy4lyB7hjoVy1U2hyek7a1J+3gqbKkqgDhyNEK1uiI6hZC4QH6kgVwFouDT7oOtT1x80rpT3WRn46Ow
# DATA iX57f3On4u3u9j2v/1KN6+IEEtGOqNJPEel+ZaMk28gtpIw7ElbMj6mX/YhP1XvvsYGj9PBcYGH/APjOyp2f0ZJ+kbz+CyZq6JJb
# DATA vSA4TuT9/U/iv6sAgR8BpSN7MyqQfoUevPCIXd5q1gC3VkGA8Eb5MsH6HdrJozMeD87aLrXjfzAuiy7yDjtVlxRq0iypG0JyxAh1
# DATA SKOCLQ3cfp/P8UEdn2+3d+5vbz34HM4q/QL02ri3t72jH2xtf7j94MH2p5JM1b6EyvmAZkd0OsyYjpWx5px566iTJlJPSkjEQT1R
# DATA T5g6HDgYHhJkZfHSHQlJsjpiohQvM3VRmvslewmSq8+vxd0AsQIJsPg6Ienl5pYM4bjV0o7GtRcBvYtBFUHOufnMW7NcBQDO4EBj
# DATA sUe/D4+laF5F6Lw7AOnSGVliePSVQvwVLc0HCrTtfs9O4h5EF4R6NQub2LDI5YBZ9ZL3ZBjp24GkifbGMTpDcufydlhyaEh6ZmVp
# DATA XSF9H1sR6kpaZ/NEVdOMSyqZaAo3Kbn+JFhkgemga7IGTEAb8RlxJLroKtixypmtMGFvVjDh2LSslSwFXcOroG94ZnfubKY6c57q
# DATA dAGJ5j8ChfwZSYDkOqjGxs+VwBhiSWbLd+bG4a+R4GwmaSAtdliMpkHQBDDUIUTYgpFqNlS5XnuppkC5F4HExhT9cxF5DoQyohJf
# DATA sTUiAcaENoRfswO1MZsQVyHX/X8kB0PyJSTRm2JJQpG5zjOsozOs/JVilmaWu+jJfor6gl15qN1SJedy+xiuheoWp+NpkVS4XMfy
# DATA 1JbGAPsskIHpHT2EezbmvZB7N39EVrTmCteg4SccdKQ86fHi494UoYMGTpHsjwB2nmLFuPLNDKCgrNT4ewyX5dPRpKd/w01i/s79
# DATA nYmn+DNbeeKauohxfIU7CuLAn7MHPDOIHxFH+E1CGwmCiMQtoaj++q/I5PTP5RdQnWTMqCxqNZw7xeqpbarL8hAX8K8/neWY6RX/
# DATA PJp0np6YMipOcqGyrZB8RSpPGjQQrxSVK4YCJNv58HkNVbJSvNtOUPMsP5OnuutYVFpnCpPHyLRJ+ie17zTzF7gj+8mT6cE72XcQ
# DATA D0yoDfQo0TP4+lqrce1fpTYZxXLZOSq5a9IrZwlCKarx0KOr+IIT1mGRAN2eQ0aTdhOnjzSkpVFRdXY06DwtWtRlhT1B+sd/VCVk
# DATA VQiZqqu8Ew4gr5xUu/C5AHw8Gb04Y/U3z8M5pPXkWX/Ya6XdTq93lhq9i4Zt7Tt3rlhlRRvLB5kLXO6O4Vv7TtBWLJyoa0SPJpJH
# DATA RdbUNKTmF3AfjoaULU19uORmw0IJYjY02zCM7YMsT7ZAA3/TdgpTs1J/kWM79nzXKjjk5tQSlEGocejj0/7Q8XlXh04wBIFykv1J
# DATA 7UlxjbLfT8h8+6R4J6vt/8ltwNXa7SxIHWl5Q/B6pJgh/QNniTaAQcePrlPOPf77xgFjXMyCBKIYccNVy2F1aCdk8WubEx5amWIw
# DATA SQL6VHC+hzBhINvjudIdk4BvORkVrVMnc4HJ0G0ufZlyJCp3go/kb9XTS9VTWA3HDa7C/B5HHGRlz4S/jzicDIm/C0C5CzpvL0mP
# DATA Rl25sd4083e0h0WDkAYHyJJl/+G5d7klOKp8blStPcQdu7pg4WgTBVPnc55/QKaCt0vkED8nAeIXKCuQkPAVXTN/zk++QGnid+Sr
# DATA 8AVIFH8LT39DTGeSY4xEzhTktn2JoYsMXmI4VIMUSvrN679Jy5PR6XKbmFCnnlhqmUBOY5akFcNGCYcEsGX0SfpIwmORMLFzXVso
# DATA KFke1PcJlaPEyrQ+jqZnd7kPYx1Q9lStyQoqi1EtcFVmnoag4YMCVPhX+fmX2KIT1nh5ilmt93jvvffKB6BE7Of2jsDsVWXNXl9F
# DATA gOj9EOrRtGEd2bWlOFT0PVGYmBpo+JzSjqF9nATJuqnGYQrhzcQHklqw1IwfSlgvJQ6tkinDFGW6z33+y0nrum9wjbS9ZkJ4I6AP
# DATA lNbDSysmTIXzihGQmYNx2k1PdlGSjzKJkPDTn4yGdCNmiMK9YcrVuIuIRFQS5iBwQgEPPteA31cCPG4J+YJZuhdF7OQyo0xC9ox8
# DATA 8KsXqeVWQFtJWs5gW3kuKK/hVExVngM3xGUxKc862picg6cvuk8aN1K1gRqpE2rkeu/aHPnyW8necQ4ct5gmCuvwNHVm0+PRpA+n
# DATA rv88l8DDYX6Kk7ot4ixXE2K71xgTsk5Ho7DmxpEyT/WHZVMgTcqk/5Tyr7bc40UbYmnRdWAf73vdomu+F0hk/ch4aRL7y2sHnDBV
# DATA CcFlAjULnlqKhhHVVKOSsuO8EaUz1l3A9PQShmnyvp27iQnN9pejqE3+3OnIN/tO+wNySsdu1SFFmwDNCgm65A/UD9066Fb20VQO
# DATA EifZA4b5fcD6ZQpCNRoSeUwCoKQKlEdwOLxgUtOJOUF1cW+3zhQOd5TWpdiWmqWiOOjrhcdRgM6LoTu9LATXmLQcwzBNLLOc1F1/
# DATA IzEm17CpWqv4m6XXUuOKr5IN9kEWmoxHA/EGo2ewActkB5+Je6GTmNPWvSiv+EjWw30pEK7UEvXkmqVrQdV4v0vGZ8mP4r4nx91d
# DATA RSapwYE3JpHOkPzaDuC8VpveHmiVEWXD0+79FVRcpXZTSkzlyoTRybRhlj4GP7XSCahx9pXH7+FoNKjZueLkb1707pR3QRMOKbil
# DATA oI2oQkINEe9mooanz5rkxgHyTD7GP2qMRrYtT4Uma2ue+wG/9vF8IlNo6sWYBRey4uLckjVwkkgMRYDGnyZXp6KujBuC1h/6YqAn
# DATA zRDvD04WygBGzln4EyEJyzJ24+xkkIbzq1V0QGUfG9MXeBjYCE3rJkdZv0UW1Jyt8HCIrCOw1iI4td4gRxeVUGWvtGmu8r6O7ijt
# DATA kxx4pXqA1nSSUe3fyFTkd39ISULtR+ysBpxikp92BgP7lqmVeEZ6YU+mmnpjavKdjSk8z+5KcwY8I8hDalwJ1Wkkt06lCr7SWlxD
# DATA /X/CfetXaCF//Vdi5/mFc6/SdyY9Ft7KSG8HrVCV5+ZWQOM837AwDv5vjE+JAbMj6pNBNDJ1qlVlPtEqeNSYIrlVkgvR7sFo1jsa
# DATA dChNY/q0i+c6W9BH5uecvYiUmZggR2e9+i3Zwn6W7D3YLVkU4P9o0tOaaDHpLGA1Mhp4hWkLg8R8oSGCKeeLad4hwwQK+r3OAL58
# DATA Mwj8iB0sUIX7Z3jpxlu5v37lPaKn5NoNcM678O6hcjPX88zi9jJeJK5+wQUutj68/n8h6uqvqlb3RaiS/unrv/RXTSp7OvvWicaf
# DATA NU0n9NbyD/9iG4HRIy6odfPmDeFpLyads+ggNvFh4dL+PWeoTW4so33bDDdvL8icaSBPLzAQ56ULADa7dMZ9GgGFFwOtulnTORmS
# DATA bszfvv/KpoTXf5OsP9qsO5uFaSckD8VPk8+g58B1wWSeENcF2cDiuDNh7ekca604a8Qsr0SIHXkmYizDXtliSD1ZrayarxQt5TNU
# DATA v70St63WRgI31IQWFtiYjUBmFtAk3zCWT0YDBEZNW6wco5RZPTMtyVdlTFMLWL21B2EUlEuer7wxnVkAsDt9PKFE4fsprH1/9eBi
# DATA cwlGs6GMe3Wflxn2JTvJdjs8HtIyc70mAZguM66ASdUCLeLGG+SCZT/84sABRvWkNE+Zfwb/k8n3ElfKVlpuG8mrfyCq+lfkY/JT
# DATA NA/+gppzsBybxZVVEfMFfkWf8nPhSj+Vh7/SCXQYJJ48BQ9JX4kveZtSBQUjhLU0NFyBRHNehyfHAu1CEP2/FFv35zZo2AOLsuUY
# DATA l0S2glqk6LDTfTYbW/4L/IBdKOTELTtpEudU9OXvpXC0qg2NHll2EWmjAqVbE0no7OdIaVqVVoCoWNMWX1IAHTyB/6KTI6N/08jV
# DATA JWXWz6nIF4pK+idfhppwfYUf42NMsNqEP1hyp5x4vBCZFv/Izq0MrhXSr8u+oiKWXQqBk5K3Db/2uXo1t/YcKRyhJwv4Jiu2jb0Q
# DATA 7vPOyJZwobxu53TRP4qt4UrL69sL/qKrGb78UGCYemaBsE/rgux2zduSHx0BO0JNY0tcTxwKeiVOBaXYRMhfaZUv9aQdFqYwM42W
# DATA urOdPlRiBUvb4qpYAAW9FlZ2NE/bAm3F3Exq9aq78D1sxtp/zzazL1kuRGcR1XRpUGaSM1o6VyEF4Ziq7MoLbEM4uMz23eqUt7ya
# DATA eQIg9yvSeKnG3iCYzipRT9rWYTqa5MVxTQWd6tnXfXmmXmEV8PdKh3SzS1WbaVLLvVgrcMe7pNUh8utpR15bWYUoqfDiMzRfolWV
# DATA 0zv3h40in0o9gFoqlSRYm+cmviCbPmafoI+b8erv9JJPED9LM8/sQy0csw9/o4sCop8LO8akejiHhQbltwlHVp53JiuD/qHJALsC
# DATA TDVd3FX5/9aXK80wOXXrT9gT9WccHqLj1LXPqa+xgEs6SBr/xb69sWDxC4ptt2WWL5QTEvz3P9gJowjGSj/3MkVlDBKZwz6Vb0il
# DATA NB9zJHMm4bR38wkWCIQ2Av9mKWiIFXZ6bax8roRwK7EaKpMH/R/kvbZGl31BguoNrbbDeoth1kIIYJX5W1FUVxDSWXOAL6sH9nIj
# DATA 6HRePaUIeletETOxWLh5YFVhRP9hC1BOxyFA9dLd81KCzUC73IzgeOeVIU3yCXmgMzcQsI2ntsYggasOgvC/U8Uf6XJpXu5zh5Tv
# DATA QzZQXaiIHdgtpQu4BzgBZgv6gv8X38eCYiH+klSBX6HLproC/KrSaVyO9G32sPit5L78CUv07BdYAmunuNaLM3MK5tHvfU1FD6Jd
# DATA 7F/nxCKOJUDDLfPQqa18OiKQddKqx/dI9tlzMioxl5DZykptajgNFZXSiL2f7soMXBR3LCUPabEmsb6F6vdzVJdyeflKfBelj/5Q
# DATA hs0CPyjOm0ez5LNwodgb7QpMyuSfOLiCtz9kAeJDGkcvP/+Rs3MyL9t7C2ZsHRepJaeFMwBp+LbcHiECNDVepzgDEqDdmBa7L18S
# DATA 6fXy3iNEUPoO+YDXgq1XgFiuEIqt9+dYBOuJJbX0jy4swJXs2o7tViWpYTwHLJVs+X9lVbJ3f6eklRQ7GWoFvlqEdX8p2XTdtDas
# DATA 6/s5xflhDvTfGv1yZOWxBftvlBBAnzumfGwpllqzgx5ucG/KQGhJmN4L6ie4n3hBdqGj7UXsrjS0l8e9dHpvboQlKV5Qmv4y9xJ1
# DATA MG3BqcZOqA20sM65qVgXKsvEjz5JOv41UOiaG0wtvm2uPcVSD2RukmlnmMByuQhK6Nu0XPOrdQqXUCk4Ln/2iK5not4JpzJO4Gak
# DATA vlUSjLrC0XaphE+kBXIWls1zB0ySBXuqJ9rm0552xxINeIEYyP8cyyQKlGkLx/U9Qn/qXQpuI5mRqDchRa//Xsc1oHHBaa61l18Q
# DATA K7MVlkqL6bupSnUgUpx+ScLVn7sBUkbzo21fhMnV5hb8QrXY3Xjw4e7exvqD9sd7e49224+2d/YWkQKPtNUleVnV17lR/P5SMpxb
# DATA al9tMf018e6fKtJMJJ06SXbVyoAZ+GFSbqI1ATzagDT3b1jwUqENMdwyRv9FVWuGALi0V0axwhLmHqw6q0rNHNLFtTIyBd//TA9k
# DATA +8qzP1ovlHDJ1yWu32FzhsUDuY99xwqChNwxKDi+qS/TD3e2t/baG1v32/e3H65vbuEV07YeWSt/tL618cA0U2+M0Iv2DS6UbsVn
# DATA wUMPiOyqikFWWFe32kLklaTHETxWrRYdGlPE4uLTRprlldaiphsXZiDDP/6g/ejxBw827ylQqIEoPCAMPnJTJVY54e4P2VtLw2Xf
# DATA VXWSgmdIilgS+E87z/PlSOo37ce7pJNjRXA1gjiWTSyKN9JQlZqz2VqL8ynYvLBlW44923VLW5IXIpqVXDxYgqZLTFSTapK65Gbw
# DATA jFCV6FBAwMe1yHB1i/w4MwtvAc41ofQucGHhVQ04Oh3mPWfAmDOjfRNxv6jHkTCrO/rpg8xCszkxzpcmELHjfbB0CRrwTR7ClxFa
# DATA 0aygFOfuVguaBQTqocqyVLrx8dboEl9ytmnv2MBnsuVa8dfNpTcfY/5GfR18wxUA9PhlkxSHRzF1HuyTRZV+ZYRK/H3ML1NaLQXX
# DATA f0Us2blczYBiBCQYwQpMv689NCxS7OX3ZAZlxSZIn+e6OifgX69tUXzt+VB2Qlls0V9wP2xXbyW2+ZQV4PoCyW1wguTTVy0UdWbT
# DATA UeoHBry5hdHut9RH0S7mIssyDbVN2vNTpI7V2hbxVyStb6kTlgzcUjO+tOtb4Nr4hVsy7xe3S+ow6LA57/KUGncCha0kpbbov5al
# DATA r+UYToARiNMt/0OyLVoAW749MMxnnU+w+jvQVEHyVs2hd/ZhyOagrSYPlcPsWnhVtNK6hDmWUllDSDLjr+CcqlLXMLubR1z4UQxx
# DATA 4QwBC++pLlvBIOTZTGqblkzU8xSjoavXYAeuE3UrAwpRQx8wMVKdeR2qObIDwrVr8qlHtggSttOaHZhQS7HyYvcYDavj/ATP1HjS
# DATA fw4Ejn5mpR70ESse/OW4ZC/s2+Y737HDTbssbUosPwl/Eqbs0B1JwKf+XRX3qVuyDb9jNHkl4oC0I5UipXuYnsnYpfw642As8mn2
# DATA lJQc7tvWS3IvppJDsuKTS8oI8zq6nLhQBr3YPbNMELC38cCE7sssq4MdzJf+dXSBtV5pLTD/SEQ6j2p8SPmBq16WUb08K5FA9Wek
# DATA nfC8Xawh1I9sKV4jIC5zc8eu1K3mdDmxe64CUxnUY8L5/M2oFN2/lTyg3BGcNHVWSGF7zhmUFsl4dggrSh7vPEg4Mx/X65EUEJwJ
# DATA CSA8yYuisZjOh0N7sJDkJB9wHZihkABBXvYILI1vlc/mJKYqrbJRZsqQbr082sPeGHiLTR9tjFB9kSVVmSg2Hm6tf7r+3Y02a58A
# DATA dOy/HNPq0LaoQTIn9w5QhgVXVIbqsiJKV6T/vrAzm3xZ7c8WNjrwLEALHalIN3gpjYG06eZUUjD0KapfTxj5BqPZBfOKxZKKaZan
# DATA Oy3JLxYlsPqjkP7Eabn54CDk115vxEjQ3U8neJBYQDOxb2H1DoqBNTG7BaUxOc77ExNZLUIxp+p4MZWUOMC5z4QOmOBt3Q9a9tjN
# DATA GC1u+vGyzrXrhCdSHWiOTsxicFZLPZ0ATTChu57Tnl2cjeNuvfhkO9jejlOeG5rLZR8k/sqZi15kSlcRyXeHfzuRgrFmOjMYF5GQ
# DATA rNx5IfihwO8kpVxgV4V32msl93S1mxztoJVyXJEVztzmlIRY+7vMT54Qj/T1DdnKRqnD1Fnkj1tDSZJV+htLR5e5GXbEckyCNwFE
# DATA 8gyHRbnic9QLEI2kbxFnewGDGm/h8vYgVs2qiJFlQbggNhz9zsc6arubL8MhneR2gHcvHxf6x+GsP+hJXDxcL0itgh4QFUmPrtX2
# DATA 0+WepKIUMLHXL3dJ7nakA73GZbfcjL0egAJuWwatqPTGTLzTO6sKyFYFvcWbWznU10i13gxzoJqU9Q2YRm0fc8fnL/LubNo5HFBc
# DATA /WYaTR+PLoacP4AwS4/UGAPmZVRIWu0D6f2Xx6wNJwKFk0EqgeWGKIChTunxR7Np68bqqiiQuRyGNcFd/eeGW/fiIk5JtlsKOyXZ
# DATA 0a/Jq1+xMXNZRaa9/nHU683Ezn6p0g5xbmrxp/snUrOg592v4SBSbny6zAldAmkPyZadDFqiN8qTOzJN4tiKA74l45EY5Axn7DPv
# DATA LWO3fF+W0Issml9X+lNV6k3YwDoKH+5nEWyKRBuYvK0LM8kFLRg247Pi0CWghPzz35wNXo61TU4YxYHN2IQodW0iNlUY9KgsFq3D
# DATA 5xQf8Io4IM9JQSzfrej0HlRaqWgwyFUZ3kgqf5urKm4oXUinmaN9sTLhuClfgguD9lY3RnPuIJInS5YhiYxMft8ikh2F+23MhuSl
# DATA d9Iv8NrUHj3zugvdqFzhgbupW9mwJAGWNwmTGKuu5nfCaZu55lQks7V1cGx3wczkujZTnSuBuOFb5ny33BMdEY/YZ4DFISH7gIVt
# DATA UtIuTliCUWnFyI7mDGnFvDgnTXlolrA3GY+9yjKtbJtHB6JCgCNPUSQ5nUJ3CDtFuSzAUnlKtodn+Zmd+PmCtNhkE7bi3TQcF0nZ
# DATA IDGUSi2vQid+SS5GyHX+vaOa//pPq7nIB+nk5IDaaevc7HLSoFqVqQa40vLJwqKe7UEJEie1OYWu/mRecvNGYtdhV95d4iuGxSe0
# DATA r6pjFrn0gXFkr4vQFjfZNk1BrG2kD2QbkkdI/YJrYmBooMK2Pe70FYsMrC/E5szDOqdI48ZOyqd5FgRP38MSnanrU1LCrHzbTc0y
# DATA kam4gpIfhiLRisNk37dIgJzuXf8b7BtTyyIVTcXePxUN80sF8qa3A/XEhoEEFBGHtx5nDSt6A74AmNotMTOw3eI8uEksfthVlVe+
# DATA u+usdhEoO8hqDaLv/VGmqGZFMlVdS3mmHonDELKSa4/KznhFXajjBCAUm6Lin4hFSvijqUXyznFPQTh1Ngc0Rv5iw54td9VdA/9F
# DATA u3qzPrQ06vYTaG1cX3FH3DyQFKa2OFg+tE/RYi25e0/ODFZcsQh+hXIw/3/gq5SyuD3JBzkQXo9ZxRantC7KCOnI8G5CrqbL6KPT
# DATA zfwkXufRpIqi/dRHNCQzzbJUiKLjjGUTKU1kyR7E1odOWhH3M21+L8+NyD35K9UKLw+wfrtot1wDjhTo9jxLLJZlsNG9kOeE/LgE
# DATA qNxP3wxYqq+3Bq7556xK3C5LorigNjIiX+jIj5byYG5Gb8uSgBEjzegGrO7EjvqNilCREYH0v9Sd/YddqBfLHCv98Eo+7a5QqxUT
# DATA MUJtOr3OeCopL71Ykvj9cEFtQ2l5NkcZqmu0SZUN+lGz2JMdzK9lJ5GusrcFR1YvuMoGbDZNnVTekRtosN+hJijN5qWYULqiIOBt
# DATA cbaxqG4pYGhGKtLSnk9yo3JRTOSxvOoX1FwFPbUHnbPRjGK2HE4e8poFD2TAb0pZe/RCgtuytNhWiFj+AXy/QX8CKbaurI6q0r3J
# DATA 6qpKmpYvVFbpDbPs6XJ+ZTltzNFrRvPUehsSS9HpZb7RmXGC5FnZQi5FbycvFekFvZnB3eShupQs4pjJvoZ1SebzsDO27yDz0oBm
# DATA urgh17omxT6Tk+Yi+iC5LuptO/B8ImP6IkeP2gxRugOCJlFjMxn7wpdVKL8Ni7uiWZyK5I9OxSlN4vWp6lbF18hbalUTcoJqXO4A
# DATA D2rpSmfcX8F83yucjTZlWziOwXixovJmjTHLCfu1W/WDG2TsavPbmveO+N7HAPEBvHupclv38k5PkrITaE9GAIjRsN+tocJ87Tpn
# DATA KDo9xmTkQYM7+vNmecV3rndJU+KCfuSlpSw/71LpS2BXALlYgXUrOtPfGVd40/4NJcK2tWuBswEAOP7R4ah35iagVjMlTVgN69FK
# DATA WVqEVnnKc69cAPZr5cSIvGXcU6Ph4a1qvW9aCtb2iwcjOD7r6GCEhp06xQVXpEhn3YtR05C2DZVkZNn6qS4kxc7Dqhzuj7HE7m85
# DATA uQuGcP+OYiZ/gZq4iGDv7YHwILsudgPtcFVqIk6SzwlBQPSd5GHhNXKtAsYIrRIso5UWyePHm/cbvlwo1YfJ3wroEI/fldCfm6s3
# DATA syqysDjyxRdd296lZdYtkNddUMAy7ELYxiZcmFAWOpLFIM/HtevCKOOqUw7WlHjW33oh+Ry5r5Slsps/evVP8Pffv/pKTKGYapWz
# DATA 9MQqQYdBs7/WxVhU/Qk2W76B+fOKJefM16//7ybjwC9e/zWG/vrlYnB1aURHG3K6crlLW2O/McGrX4wxLUatM3lamCJ3+Avpq5Q8
# DATA bykddeqpnumzBtuj6E9H50tPUCtpQoIiHatZppGJ6+6ru9Bgc6w9jCALdoGGn2Vm5pbZ2ljDrG4YcpRdUpf7mRTEQaEV/d1Ynzyd
# DATA Ifo8ojc1S75ttdu9UbfdzqwvG+gZ2JFPaqmeWYoODiP0+2jtK8uQNgypSg229V6Z7q3VUI3po5FOCBcbEG6KmO+xTsnGW4+4zCZw
# DATA ehDjerZ5Mf6tkVSc6TplMesxobZ6SiCBLWup0/S7aOxMded4OVw+4ZmZvsuSSi/QF/mmZLfL2khGZmlW1Rvc1dVFNsWCtoQzKV/A
# DATA p7AVnv1OhXo9zZf7JJ6blLyIralnWBCrgVN7MDoNFCpN0ANiP3nkUlv6B1sXtcyhGMORm3+z5h00JLkKjZEfMsmoTFEvQ+ZMhh3w
# DATA uEnnKTVVJOm8jJdYeJrwIBXETk3SzgnaR39YqSNAn/Ad012D/OZNkB9y9ZRfJkpMHuhsI/ZvDnGm33Yy77CoABXB9mCflZM6DkNT
# DATA 5MMmGTYpsciHXZWBVVpH3eF04LAwxybs0dvSStykMSIXMC5KV0uBY8NUMinKfW9nY31PleDeuf/pjl+Ou87FwMwwfDcoGkc9GsCu
# DATA C52epnQ1wBFcAYhW0zjCFzX8T12ePNi+90l74zNX7HS5ZSQclLGEJPze7GRc2IR/LtIoFUU9yYcFemJ3im6/3xJ/SjRHDaet6xky
# DATA INjYNrnOtduEr+024lu7nRo/1KL/dDg7oQ3HPzuDxu7mR3sbOw/rifn98eNHtpcWP+d/atyBrkJ5rQ3XfHLt609r6nLiCDrMEW25
# DATA pGaLo1pG/SQ/Y1E0IpWz+LV7BlT4ZONFf2rZa71UgDl3pvPQ3BMHdsJzGckT4zIVNvfqH4yoqi8jWm4NXCai7ntzXPYoMZWdCEXS
# DATA wmAY5e9efUlZJv/oD/+74P9OOpMfHALdGJ99fWOswv9u3bxJ/8L/vH9v3Lj53i31TJ6/996tW3+UrH4TAJihuzAM+T/p/n/rysqs
# DATA mKwc9ocr+fB5Mj4DPjq8sXT16tWdvNOD807oAXd0TAtEaT7ImZtu7kUyPZ6MZk+PYwFU0L4BvSwJj1NyvPqNdiWkMkixelP1FK7u
# DATA dH+Wn3CNO4YLt/qJXED9PSqWyNkEL2LQRLFSlLRVk4keDKis+hPHVH/b13nvmTNXV1Onn876PZ6DEEw1B7pYApWH2zIwlu4AFpRo
# DATA eyrffvXVUl93YNFyD9dlwMUQAlLDyRgLK/V78MKuecSuJyQASIiRcVZfst07q+uZU1wt8KFi2usPG/2iM52e1UIHOXcF6UN2Ak2s
# DATA 4CbodtJHF3WWpUdDKu/W4XzlJ+r7ZuJKwjIl2fqG/FvjZROP4pUzp+kPx7OpeqnBuzXayVlF7qtVUbGi3ol2VZbGsSj8pi3Na3hf
# DATA oZsaSC1jNHegEHlSPAXww3EAlK9jcUcYYy58cGDdP/yBpuu8dxsPDh2XIw41Iv0WhneZxayP+2aG7XZ/2J+22zIzVs6OngEipE7W
# DATA FqNs5uuyjrXDuTrO3VLfXTlIvmStt06icK7VaiY4D21vbsl7t+A9V4XnP1VV+KjHoAejx/CsY2BA8uZoNrXOAMBb9616TuPrabVU
# DATA igsyW5jZ64WuXX+vsQr/bw0XSxXEsQ3+aDbX0vNFZryTn4ymQusKdaPn6ATe2k7Cpcl3dz9OprMhrgwPA7ZI7fCiwVGD9pL+og3l
# DATA HdRV3VdQbqcX7leCh+T69tnyh6PJaWfSy3vLjyYj9DZMzHbab+EvfGcgcM6wM0VdFgCQlAs4dye0kLHDOqAobpvzZx87naKC1CWo
# DATA OBdPYCz/qKR2cT53osSoYJQFF3TQHFO4pxW2uSJ+TNeu2XA8dzIN681wcUHa7qfrXOz1BxIljwrGD3K4vk6IppnP/ZrSvqMtGS5K
# DATA a5HKRzX/QIuvL35MdBHBwnti3Y/obdaQtll8Hfe4CPnynqRTdgH1Yvn09JRqbi7rUTmfuRkxhKxjqgcekgOFRrSaYMRk7YaVvQVP
# DATA 6kcbe2JNXcsWcJEFRAkxbMfCHoQPWu0IdRCALfyPJtstTb6ddCihDYSuvBZe89WaGIKyid2cZxRzq927Jqkb15VByrJLlZmlMPez
# DATA dJQldxP/23nWIp94oQinZoM1iOEiOnmal3h4CVt2irvyTGL+wxcyEmkHMpYgotadKithmIfVzQ6k8cvrGWnczevv15N3V6/jf27g
# DATA f26eUzOFsHeS6/GhbVMO0BD1QVa6+0HU+ryNIWROjjr9Qd5rEsdIlOesWURmB65FNqIWtVHVkz1G3pjFqgJ4v3eowCfDnDS2Apjb
# DATA aDZEh4kTaNpNHm3v7iFWkKuhH9GHk4Pb3cmY44uMMSas1V6jSPojQPSpU9AxL2YDPMS9aUPdWCgvn9d1HRvgsx/A6I3ZtBtTZZV2
# DATA 1i9GXOCYO2tInH8t/R6y3ndWV5urq160AffVmP4ALRHxmC09nLRVvfI3reiE5XzJF51Ctaj5rRtmzpmZr0wVJv09y644fJ5PQA4t
# DATA 0Hm4+NNZp4cy3Wja4eKvmCqk0x+y3UH7FOPNz2HxUtsVe2ELuhJHrVQTcpeZAFRngwElp69N0v315e91ln+wuvx+e/ng5Y36jVvn
# DATA 8I0X0Vsqn7LI2xvlzKyP+lOS3nsmz3/CcPAQc5LDhxRpZNV8bp90xiSg8J0IBZT1e3ub390gMwPcvODuhE5D6f3N3fUPHmzcJzms
# DATA fwL3SXr8YPPh5h4/zV+M0ZaETzc+e7S5w09Hw/YxVw8zXeh6XgZ24r6ii2eY2c2FyPDZcHQ6VHqBRPW0xGk5TjA7I4zTo8LpvOni
# DATA mgXcuE0NOAfbalb3WuBn7emkc3TU76o29rauJndaPAT+8f7q6ntr779//d2b791cff/9NXVroVY0g0ijeavbHJLLayKzANyd4Q22
# DATA 0JuIzsVPz0g2i6ysjdg7batmvIh0OOLnadaYjccgC5v8YKo/fUPZ2m7vbOwC9YW9vL/+Of7z6cbGJ/jvw+2tvY/xj8831nfsy0rZ
# DATA RhUw2miCDto0fGKmxT5DnQkeOsoecBDMCLkADWSbbvXqzTxv635UNn/6LDnMuyNMTaAb2sdAUrMzxu0jJPcVSh4c2NhqHtOENHYb
# DATA A4U/+PZW++PtB/ex/7MiUWfgNln9nvNxRb7WE622vsFhWvT81NARQ6DYoq5pFNdkxd2284p8L5+MgIF2hkWCMbJ0YCWxiE0qGsnG
# DATA i+POrCCv+W6Xy66cwO+EB0jkgDecCy4i892WP6g+cADNNd93RuBMOGUojCIf5/GoKtoY3ajCaZuHXeZz5tyfFIpcsXHE8zfzt2xH
# DATA wZaBjp0avLlt0ugkR7PpjLZqiDa5IiGnW6NXsq/XMVQ1FjycdgUOPS7QS4mLNoFAk/wANvc2yMtTuNbzFE86ZwmMOmRe0BlQBoik
# DATA GKPAr2hH5ym5oi45rPilYVtN8ZRWKK5K3Gvavo4XWCNn8HngVynXnTE0SB4ra8x1IHbLa9eXb6ztXb/RfPd9+L/vBQk1UpnpA9zN
# DATA DzBmFMYTEu6821WEo6kBix4TxMI2kT4OO4Nd5OuUGAnFVaqaiU5dNeL3WRak/EotMx76X+uVACmULJ1pjHOx9rnX7kzTQEzbV2/X
# DATA OaG0DzvrW6uWX58SqJgR5FlqVwuaWcS0he7xNWmVJcuwp88HGA5KUBt9nz0EiuNOb3SK4aKFtQzTzUXI9xg1O93RoGmdBRG5SOsq
# DATA 6YlY+2w5M6jvQOqi4kJ1FXCMQZg1M2v2cqCfj2HjUO9Us5aiNH1mgY/UE2ppL9VrXhSmqZtiQs1NsT6Bpx/M4t0XlMJbWu+rXtjn
# DATA j1eZ+ZVDImGW1RptPTejhnRVjlZtPgM1dwQ1U/c08DUkc7OZ4xy/TbIN3Pa5Bf66cX2ROT9Sc9X6WEdUtcVUieaBP0lUneRSitEl
# DATA nXKUeIl4igJTQbBV8ZltjZIQhW3Nrl0/yJL6nTQ45VptI8taTlBteK+IR9ag3J2WOlXlBIQ/95fXDnw8qbw2rN2q37qJ9wYYLltk
# DATA Y+yga1bjKn1fJymO0UyEGME640H+tNM9i3jKCgDD7UmpC8I7ihSdHYbXt7rmbNq/jqp1yU0MbTPDXt6T1Xwruae3JgGhCJBlSipK
# DATA 5bWW5M9hDafHOfd/Qpob4sAdzIiFLlEowciFnO6PTIn6+aBHUqZzZTMHJyQrLuUgaqpWa/hlPcbAyjjXgSaKko+bZ+WQJHmj4MJW
# DATA BIVm6HOJUo16S8nB/fs2AZ8urTrTdZR9r1MVmSs2h9L92k0Cs53pG4DTfzokdvSyAMgyJriqjcKpRVqwDwvlL9OHJ8rEKVXpuY1Q
# DATA yPHMDKMfHRDRUtMyQUiK/LRx0Fpn3Heu3opMwnOl1a2R9gmjDDHagszMK4dnywp3KDbDoQkokumgsc5RjoYxYyaws74Y06ftkK+t
# DATA pLZC3sqPwUuBbQEcbDOP4XVYxXUP8WipeJuC9MwkL6J9hyw7WIKbbRkIS8OjR0dHRW6pyVfryRp7Qbidqmxjc2H1He6xpTSH/JOy
# DATA K/0xCXf6DXfvMjaSceMZgOgVpxDdT+mXW6XReUHITV+EARHY0KhwKEUP1rxYjKoS+MX5QOVkhcscGaJph26zNlA97CSUyjCBe3d/
# DATA 1Eu9eEJ0MZZcrPsym4MwPjVUOWWcQM43E5XP+/6MjSW5iGI8NIU0FpTUDeeg60Z6wZj5EH1Ja7F5ZLcZFurugj8yv5IqtaB4atoS
# DATA d86HIBQ/81mhAxCcptXN3VgvZeoU5QKpls17ZDi/1e+VYHrxTjeoC7mDotI7R+OU6DTIpd/JNy7+Tcs8sspl8FIW11SnVRC3yXM4
# DATA dygGNVFJ4mZDz7GfgvTYJ3Q2Hc+mZfUsy+zJ7A2jp0zaANyDQ7QlQz+HI/Smwd7SkkLlzuBA10aD58rwp9tKcg3OmVxIej9y+FZZ
# DATA vOqJn3mjf2R9by+KHI2HZzXrLfAC7D9bRKUK64IbfIJ2gjO8yDgAUBF0RaN7DBOqWUTWmpqgUwt9JXj9/KStvR1syddq5nAktL9b
# DATA 7jacdffe49299vqjzfbe9icbW0hcd1ThVvKBYvNwogsyKhVxy+nq4frO9z5Y32o/3t3Y2Vp/SOoXpTPt9EB4gh60S49VjFKL8fHu
# DATA Hq3v7n66vXPf7k59gnOygKOdCuSnZhkooWmeQXNZoab6WIh6Qv1p3+maerRzscoTf0WZAOPY29wR8wW6+hcURGwUYFHG1RdRYpk/
# DATA wbwehj3vp31P0rAvI4iGRv5ptZSDN3/Rpg6N4MP9Z/PVwPw5tzc3Kjov2E/PrvJrmD6s1RUT1L3bQmKaH7HedtH/gZVlrs6WykKE
# DATA hX0jsio2RWNURHKOO2doqK3bql3X+hIBjjw0+k7lOq3uZHC3wGuZb/XlUBF3d1nGsx7U1Zws2f8gyCatO7PlL5WDTl1aVCPdZbYw
# DATA 77UoAYGSc6Cxpb/XPzrKKecZ3whu06AjgBnyEpB4PW5MPva6eL1MhY6FwD5VwIeH6k87tqYZXa6VtFvZcd1luHGIyt+7nqADR6nr
# DATA N3VHSGWm7B1wX6DAEIa8Q/WkknmO4u4Mle5R2VCERDNY0/NSBm2nkTZsmU9EyrNHoNEf8IQQlWq0Nn3MPVdKPbQrHYmg0ExeGiHj
# DATA HKXDTu8MHsINlgJMZ/tX1YZc5WpPM5ViApsr3S7X6uiCeMKfzvkMFXXAtqeFDM/Tz85Te4qkvCGvQCEbXBsEumhqw78p5KN5Mvc1
# DATA j4Y9muQwg6fHU203tzki3NdZeG4kO2T5SMw2uFE8vclZG4QePyAjvQ+7B891VCAb5pkMhkfHjfPXETZnQFhxzezUmd6zXYvJmD89
# DATA hkOCU/sOYXoCHyCbI/vCGSqs/WndQwQdlK8XA8qsyYj0gYp50Q6jCvuAlKKy4eoBg5F+mdo4lCZD9t2+qBExQBsoF1kSMnFwW5mx
# DATA I2SxnK6btI/VtNa41EZSOkYvdaXuVp4EVSI88GE1FDnoRmiZi5vx0b6VrBvfJLSvgPw7GAG7FR1TohOzsAc6ORJj0pJht485sSlp
# DATA eHIIAmpvcMZ3wEZ0ICc++81BHAezuvYq7iWvq5hX+VG+J+tlbTbGPvcRvyc5nr+xPufTkYFHNLgfUV1bQUz59XBNXGRz8amrrs2Z
# DATA qew85jI3n3Wr2z6wIWAretlEdhS/dnJNxXCvhEmqBcgZP4iyS5GFI+zR4t4RBifKUGFxPFQpN9z9eP36u7d2Hz/cJb8WrvMlYRCN
# DATA 4rgDL2tjL83rcf6i13+Kx5PUPAkxjzEXiYTfT4Ypm4NIAiZ9vHVzezoYHdbSa0L6s8zloUyRe8LFBExXBYWuHiCrszmj3Ug/52bK
# DATA rc1pww+xgeE6/l7MZXSdCems2fx1O7HATXqlgoaewWO0vovoJXwKJD8+pqMeHao0Gop+qSj0MKaZ5CF0qE39UPDbkeYW2Yl+UzKK
# DATA e5VaaCTWHCw6AF1dlvHqooLbyXMOgNYBsLfW4IYeG4SktDA83Pb9UrpD05n1umw6IJ4sc3K2WFx3bCZnZCYojQIPP1A3oWW5CVV9
# DATA raK6owHdiGlrpCV374D46N3VVUt+UMHZBtjNZO2//eh/exf9APm+qW2KkTudrtsiUbVzo1vnBZ1e8C5iRaaS+/C/2d3euk+5qEuv
# DATA KkxwLnfj0E81kaEaFixVknyJehv20mtYZi6LANDwIA1jmlPooiXhUDBsVh5Iu/YvId7UrxPyzcd/vrd6872bbvzn2trazXf/EP/5
# DATA +43/3D4dJqMhCNNTyujUy5Ons86kl5C94nbyLM/HFOWEBwx4CKVUIL+UM+MD9RwOJDaPRoLSDU9qbFkhnPKE0zLouEw4isOR+tEf
# DATA SwW+N48MPR7kL8yP2bQ/0L+mHR3raQre6DjS/GSMpGJpaQ9dDBNV8xD1xJz7jqCVLu1sb+8pTT1nTtXtlimNns5Nki3d3/hw/fGD
# DATA vfb2p1sbO235Ml0Zjafmo3Tp8dam12NBRKkn/5YN0FBpsLKle9tbezvbD9qPdrYxk6Db2+zodMUud9fo+T3iFk1GOOPdzb2Ny/ZS
# DATA sMB+78Hmxtbepacy6HNI4MP1z9rYQfuDz/c2dtEp0gTK6Jf4HERoAmF7b+Mzgm+a7j8e9qcHS/ctac4o/Qn1RZtFe7q0jlfS1jCf
# DATA no4mz1A+aIhHUA/LA0wUnJc+IMes1gnIMn0yYEu7pX0pNniwhDyzBRdGrJO3tPEi7+6i22FLn0k5j0kV4qzQrIB2q7SyS+xSSdNE
# DATA TtUCmWdpf5OT4h4sfdpBXvfBWWRiAAu1pRsfbn6G0Nk3kNhCSFCs48ETrFw7wEod6hEw00Pc0SdDWyjmfBE9BqJugSeoaKVq69cf
# DATA PcKRvIHu0c4WqUEQmdJRuv/SfHnuzoXxIdm79yg+EYnHlWZstjATMka+ayg6udWwKKrMSZnKzhFutS7+jmQPCUFDaiZddDtj9GFt
# DATA s8zNDyuKofLo9F+7GJe6pQgGOtEt2tVU08hGf9x2WlK9r353atudTEgJ3qz7LwY5pe1ZTSh/Or3oF21CmG6nmLqPZ1RQlG5Q/m3N
# DATA Tli4nkizroT8bj7CfgB+w3xquxqljvkVhUIeK9MVBGFr0ZgJnegAes70qRbK71hP1znpD8gVuD++RVGMaTNls7/J3Nkfp/aYR3AQ
# DATA 2C7fx7m9JBp/nrx8uZRQAWyRLfE3XYJQakQ11fFopOROEClHE/ShWl5bhXsIWnHPCN/G09vwVb97MuZPc7gOLavor+/P4PEYbjzS
# DATA 5Pmt6kbn52pG+Jsn1O8f0d3/6mB0VUaEpy8ZDudJgXiRvKTVn5v3vclobPd3xLHDJWtUb6tXCb3B/yFRURvHBUwJtLXJbJArY5xl
# DATA UMJDlA6Pphz7wuHH9AEnXsvxAe2HOp0uGqueGryVFPhHGfnLui1StyPrQx+bdzjRg9LLdYbsvUrldBPom7tTiXw6w4IvihgvcpT2
# DATA cvKECNHqCecbjk2cjqAUpkflDoFM3+7Ucpa79N8j+m8qhMoaPwu/qGgrpZm6cFk87Q97o9MahsDK39pbcJ3oUU+vGmbJ3sjdwQgd
# DATA +MlbEFZ1L5+AaEgEA+VIjCdPhFwm3Qlcp3Mpo8xweePtp6bRLeRqkW+AA5fDA4uqANi2RsnoFP32WJbuo1ma2DJqdIFPsN1ZcfYC
# DATA iF8fM79herGGIdQgYXQm5KX6J0+Ka+b8w48nL1EvQ0CACyzwC9TrNB6CVLn5YHNro7TwYAw0BQHbA3pKmCE5A+fCTNQeFgbFnCat
# DATA SJrHY7jM05FNuOSHAIpsLGhLVzkimJaQHXVa8MFIVJmhhp3sswzpa27WMqw+kLAvnkXx9WKBDjIVxNdtkfBuJ0eDztNCsebbQPCe
# DATA WIHw3C9scI53jpnPTZhPTLvjpEdXin9tBmMKaveVhYeYCQoFA/LZm7NZKaJG+m2KzzxP48cnulH2oACly40oMMI/19494TkoYmOn
# DATA YhURRZyRMB2ddrUih+4q7ypb2tjJj7i4O3lRWf5TR7063d5Gkw75UKmbXOPkGd6exqgcb9FQ7C1FUakgErXSBuHiciwlrZcp76hn
# DATA MuRh316GPByN18yim36r3Z70BBkSTgsdyGvamHS0lFZmcOacwFHBvvBS/E1/55lyoJkUeDQtVBFDzKAo1dAov4jkTpQa0q1L3PvM
# DATA tuKxsnrNlGNEn+vM66hO0wR/3Xr33RvvViGAckTg24nldwgzRLcouuw3To/7QEhTeOYGEcOD0hqtvOjAJU49Z7QJXkvshNeEvOYi
# DATA XyMdq2XwT3sGa7hCSZ7ghpbDrzntKWjxj5PV0er161XweTxEb+nk8YefJtZ+qX7t6AweKCz0fpJPO5KrRDXiafjkH582dtubuzsb
# DATA H9XUV2qutBr7YcmC/e/CNb7BOvmIf933XXK45WgtAzIy5uEdkQs1+uBmpxAHvAgBbThYu+7Vcizro6bixFwTtRv2At8UcEnNawwQ
# DATA kjnT/dXl9w9ertXfPV8BbvUErS3cV1ZJgRHiMhPK9z4bngh02JZbxAgppvvS59yLHGUuwT0qqix+Mjb5eCdJZZ6ZXxumBseasz2n
# DATA VKdcVTeK7Xn515i0f4GvyIxugB7P9WO6tcoUG86+6FgSzUi7LkR8kXzmzgTDyVWe/q9hBaWriDsOeAghOPmW9tzO6S76Tl0PFK/O
# DATA dWIpxSV5oNagonh+MnqeO8kuLsuhJLNs0xCDCr0ITZ/8g8klgKJa8VEWGizRZs/v8Nd15f9NjHsc49f01VizaeN/wL0swraJggqY
# DATA +LOQJf3L4cB6oQ5X0rxC7yfcidpqT6so/n9vTNp/R+zrLnKvC7DvOJDmMVXLsA0sjvLhOIGeT3yOf4+HeeIpluWpw+4f0VaIcaCG
# DATA fLKzfLS+/GGjuXLwTqYYf80w0Np3mnXzK/tO5nNUf1dolnNhFAKnkuP6mKSoAw22v3bgpRpC+sQihPnoSktoC965mYKcdMacRom7
# DATA uX6gAm7r6FhEX3inf/HVHOaDEXq0T0cwkdH0mDziSXFie+EDzY0ZEoTWmqyDcBXXvvkR8uswjmu1/QhjO7AgQ+LXPhU718wOLZCp
# DATA CbxPpyPihcOzVLMi+G9mJUIky419cOcyX1qG8CJZhVuCdQ539zitREyqeKCvjfHqdTvr0JgVlwl5fYF0Mk+6CrsvAdVc6cMNryYr
# DATA m33D1ueCrOHBKWkuXXhGHozR6AWQO78oURI9v76DoHRcF79CPLAgPIskk8Ul5wU30iDjQnV0FLp74lYEyiKBDfLOcDZuj6mYJyd5
# DATA VD6MztnFd7omtV2qiOMaWYFkSnpTroBGQ+xBrPOZFhVM+0gxJJkRfdVEME+Pz63kG7p8MmXbuDZB9+Qi5/JJIjEUGStuDipieii9
# DATA W8v01hh4zFvgjCUSt0bTD9EJI+JlHWTSkBxBxO8fbH1Sw3E0r59DoAMQiJAFUNDzPLczZpCMpWMWDWTodKDebGI2056hnpUIG2iN
# DATA DE6sM3UtbqjwoVo4GgUc2FPiCASnEw2b7+59lmXxYf0uHBnq/uaOC9N4Jxwa7XVUC6Qxp6eEirzzA6JSuLI1+6kIV65HRJZdeF+J
# DATA 89qbE9thOa4IWu+sUr5TPqscee5NyDmwwQGP8IF41RMaQGqabG89+NyvamJ+b32ANUgc+lRxbvxco1XFUCaHMV2vHF78hk4tcRb8
# DATA z3BUy6rl79Idt45CEsX8RbEjkk5sMYzwiJ2VsFhL3jWOznZS20q0NzbNFh7+no2JOmOtNwPZKLpa9MjNFG7L06Plb5sclIJc3eP+
# DATA oDcRpBH8q+QshiXbHCQUx2QKErSphjGp9RTuFHR8Jjw+ucEC/3aS6SDvoHrSyDeCt3ZeYBkkw9xw2r+pLLLCgeoeABIuBmfOthaR
# DATA fdWLURyVZtZwi98FQKQvbCjyV3LVPhqhjKwu5oUw78iYk1xHWtJvZ7NVC188AEHGT/ZKWgrJq1RiWeD0HxcxKmjub8wKTmkFd1pk
# DATA lKzFEA59/OIIJ2fKIabkEbjCKXByFVGyduvGt2+aiH38LBD3fVqGkxt3+pOCygsXsYy3Vpp3yZtTV2lShhTXFqKlZNDhLhbARCst
# DATA Blt5uWo4hYz62lfOe4RZd5ycVEHWI51mMncLw7Ir1ugQyzC0aeltdGRp0Z/OEbcz6HAxbMqiswhWWKvwfZjgkSAF2f9Z9K/h35M2
# DATA VrAy+Er2cv28algW9AewDMBEcZ4qkuVl+poLEEo2hVPO0I+acgf96FBbk2gYyTjASpNaInOA7CH5kiVeOsYGqxI2jbhD8yMlEv4M
# DATA kDV1PLKUioJ6UbUQDzKdaGja6R63JTWktSJSz+KeXwa+O9yd9F4J4RB3ZFxytsvixpZ0nxOMHeybRGOr9VvXz1N/2tVoJ8tW33ib
# DATA /hY2nJUrXQpd5W5X2NCfwh8yKuMEiUQYMIWNKfgNptYojtNQmtM6O4fEcQ8OVRNR7fGwr0NIgrhftVUyARWz02vaOjDOX18allym
# DATA K7FaYS1t1JlzU9Zv0bMausMDqyrs4Ck1CdZJLT5BNaEa8nnqno7JDcrEgz/3m9cpxdJ+6rnvH3aK4ydD8d1JlvPZkyEl8HFoKSIi
# DATA d4MqOkpzivIJZhHNu0mqkVW3wXVxC9QMZJESjryWKGAxbhdvNS3d3/67TZV+z0EISh5CFgl0yhfloXxuuoZXTMu4Ef5XNUJFRtF/
# DATA Ib6249mwO51xJG/3uDMpWuntP/7hnbu1LPV6QxPLNC/G6JpIo0L32IfXCkfJKR80eY07N1V0mapRM8lkREsRO4l/6mUaB++kUuEl
# DATA ejks+R994GzbtyTl4b8iLQanfcHf/875vWj/OOHRBGWuDpZuwgXdwcoTpNRQz3THGT2X/IbyrPBvmqVo4qGKHHRD4i6IaeJqyHxO
# DATA 0ym4NgyKFXlJJ0X+NqSbp02nqgWnSt7XhXw5MahmOO0ysJ/67vrkZ7aZEu2vKVI4OzptK099SrShawTr6fJTdM3yZ+DPlCxybKIn
# DATA SsB/XwxeKP9wvRwKclzG3xLXrOaM/y7jdRdJOM8Ojti0tCk5f1JblT9Q5XaOgZUXNezlCEVrRXxlOu6Twxy+vUNvBbmabsY6ggc1
# DATA O0AM5EWxSgc/fQdtkfbn9M7+DJvQvtOn+06PfjY4bt9Krlcox/Wa1e3F6TGLd7imNriCGeI+M+Op9kv2WI2XJo+FGSdhmhomzk00
# DATA J2H2gA4XRHpJhawXm0mouZOmS5jzNnm8Ttxp8TzgOQVr6QrEpxOE2oR2SfFF2pjgMk8nRonotsTXGffZE6T59Qm/U6CDz0CMN53H
# DATA hFt9ap3WUWtF0CqUi/1EoLBhH83YCV8LE3pwTIBJDMfKe647DuPM4qlGMWc856Z9Gh0Ic7iKoK+FYz9aTSWTkU3RNwI6hj5corfW
# DATA S0+lM8TEOnDD7HPqNrqsqwmlYjt5RK4FqgqGXXlY+UfwjcNpHiQPtgV/dguhnJYqd6I4T9w1vhOOxmKcsae/5yahvrZcM3D3TIfz
# DATA LKlWPQuEc+KswVHN2dvj5OCq8VBcDUg1Ukm79SxJZR1piJrKQO88B4XVTpm8a2y4jy6ibA2xcjg0LMuGQpIYlWQrMDMXCDf2EcJx
# DATA b5sJjTgBTboU7bMW6zStPP7EPUoEMxfd9RwlN4KcZesQ0TT5xF+Q7vze4FaKAvYW6zJhxCf44l10QSZRipalcJZx0LmUiWKbb6Ot
# DATA VsgGOkwMRx56eepFtsYWiutYXocq+u5k9BwzC2jNL6czsR6gR6h/6bWjaOvoFKMuvmNOD9ZyFZwWs6EZ4FyR8WaZo3hxcxmbuWoN
# DATA TX+alyKFHhtRjOfcSuzQUClMJs1s23EgDhFIlDTkLbY2z0EwyyplLYKuLt0hvt7iNGJhlF6OkinwuxVVpK/Xt5INpqEKK4SQxI96
# DATA ++iGMls7qYW7viSJirsrOCxHylFQNeW97pgRknJzBz6amvCqabUSN2h2MaN/LLOTt3n+Cs32mYjcLFso45O3dRzuG9s7ReCofeWe
# DATA KVM3eg75W+NGvEf2Rr67yOY4tCLcGt+9ytdduqnSGEHbZv61tMQzrcQHJJ17xT9KL+AnMre3EKXEEUwwq9wT28VZteBWAIRFENLf
# DATA 11rghCVeNjEfrDJXsUuisOe0FsFhhvbKfFTWRg1er0ocVvgcadAZlnIjxa7qFhdagJUtqRglvzaYpdAPhHQZKBjSMXlp+yteOcTM
# DATA NRmN+6T1w5wMDdRoUaKiGv1UOcwaPbuuDXoMgPgZ9Cp92c6vcZfPST7onC07/prL6K/ZwLydKXvlNNzUdbY7ZiKT0N7D85xt0CtR
# DATA +VaW+/pIvL4fuy9/1vpjU2gRdURpIyV+Dz/IJDeWAunjwDkoplAr8woyvZH0r+aB3ksYNQMC/U1yJhjjn6T/4RZWFcgGh1lm88BC
# DATA uwCrFavmkWzLy/74vIHRhkthLV2HpFPzenJz9f1b9pK1zHSU6jwbT4Y6t8ajUSH5NQrUc8BAyfJRdX4Nd142oQ1zC/gAA6p2y8sx
# DATA oNzlkMRPKuJDa99pUojoDyXYPgti+E24Duz6eRIyAOjexJfevHlDAksTUWUnVyfd5W4HuoDler0tQ/OrDuVGUynQ5uedSb9Du1Gb
# DATA G9wKaCJTFbicJ+58qnjWUdqdCtWhyitieeeajJUrgZ0Kp0+FK9sGl/AUqZusoLt66V+CHfKRwr6kEouPtCl7uVYnk52qj+wPaQAW
# DATA QY6brKsc49/Vx8mZYavlbYdTycYe1j2EPhAcM0c/6rtF58vmzjQRp6MwvLVoYDA7MMV97oSOUCi5Vsw0wmDRHemkM0E+ij7iTD+I
# DATA 2xNf0DjWRMzyFUTFMQC5y6H6h7nOo5pe4HpxBOICDsm8scqEx/MBNFQhp8N+QL6QwfneG9yOeSHlJ7IcgwiqMhN8n1kFDfGzqODq
# DATA iyiY6CjxhZMyE+lxPhg7JmTHCcXYMtTspX3ZlbLG713bVTT92JPh15B/DIkBNg6w7Gp1Bi+YDBkWeHHRDi6Q48vpLYsdHNmqEjAv
# DATA eA/myS6wx9ExLf8iRxotFfKWlv61l7bNFlIHo64O1pf0aUfd4XTAJnV42RYnUDU+PktDZyndVJf4CN1BdRvxCb23s7G+p1xAd+5/
# DATA ujPPPRQNGLeUAcMNQ/DcOc34v29fTtex9qJOnQgyTMyrIGd7ANI+NY5oB22PV36O8GpvfGaan6HrVjwPAaY2QOugA7a4eq3NAREq
# DATA +KFwfXfU06hR9hKRk+UZXSS+Rx0cK565aNJIfQyx0kTGu6LUlVQUm3FlzOw1/NCWu+CqoQNSGGRA8Tn8qRazfLW41Ji507VWL+P/
# DATA pLxvqxyfLm1RW6qwPNh6NkvvqQ17S8Er//p6Eee0CyjDxaC5NbJd/UIFeChm3DbBEs/6QGxD/0YnD067Xn15x1u/v8dZCLSy8+R7
# DATA T91ORJOzHyxtFCr89RIQU3luB1nUw4A+rpsqC4ubbn1k7fmuDXYedd8PpFo3YhyyY/xpHvJUI1AFjlQBshIX3hCI5YAsB2ZkFmWs
# DATA 38fKEni7AY2FCZgJKfXCCbcuR55lJqReKourHNZSTqXanQ6IMvcLlYFsGQQ6Ui7OT7JqCWdW1rs0vcxBtfVe6I7cQN3ms/ysqNkc
# DATA MsYxSsM6I8vswPDDZbhXYbUSd3ATogQzqM3T1dW9CUWLjJgiBJMTUqMtRWqHSCbxksINdkmcBqUIVjf6Gv1qbGxtb2zt1RP9a2/j
# DATA 4aO9z/WDjc82d/eqqnGUk0o+AJ5NlDcQyD3HKGu3Fs5PpvONq2o0LgWVzHuY7E3F9dosvK7zULCOnhmAOfl2btKKvA+/h4xLMCSK
# DATA 9kFCBrpwOFlqKo0O3DzIy0Dys/fKFqPnZKlhYZi3zy9DSL1y6URTHdErnKidfZ/3R7OiHYk9iN6r7BQFpMeNt9LAIR2iBGU4eEBZ
# DATA D+zBy2xTlpVLvlS+ONS388pdk/Jyio1j3J2wYInlek44udhHiXJO4m+caaFSLJArPW8sPl0tNzGss4Q3TCyJBJWsIcGtvJ5Eg3KQ
# DATA Ih4EFgvqxo3wL09ptwC6WlkwRhSk9ZKjkbnyuZdXyo5cMymjwvkpz00ubmHMkUFuGT9G30EgXz/h9xZPqeN04cfCR2BPiNFuIxza
# DATA bfdIBdLcSzG8NrVB0DhPNBM7q517dprurOC1wd6mhbbnrqDjHp2Wjd+c0Ss8FZ6t38MFZT12Gx0EJyxsUgJHB2GJXPVmJ2OxCGY+
# DATA 9FldqRWTl5Ejwpb5UB3Ay4pTnETYdh+PpBsIxA8PHy3RI9BbuFd6bSGg9KQNioOLJcWS41BZeW1hSa3aCm0li7Cn6EvzNtAUwkiK
# DATA WBthS7MP+6p7WP4+UbnyBVYK0vM2PEKFF8W4kk/tjF5OgSeq5XSpKk/03qsYxHmUnTJHJNLxognvZP0gKVJCDaXLSYW29JaZUpFO
# DATA CL2kl8V3mr9DHpfWLed8/YMUbBT9059ag+hsYwcV016WQSubEJVcHrO/WVj9abXyY7iX+p9ihaZ44/6QFPrBB1UDBMqpsoU6cXKq
# DATA ZhO3jRVuohJLKpV3S29BqJIg6YPL55IIUhZp5mTNQgm2WV5lKN0RkcjLjh+Zl407djVKvgrYcadcMtwIVK5IEiSskWgSI1aFS/Ln
# DATA 4iGuncTBCdX0ZqKrD3P04wKD4V3PPUJystxAkXAPqRG7K7tzcFzU+btKpeA8ddF8ldFbURtFlDYKvRuOQF4ih4dBAdkb+r+5sJP0
# DATA X/urB15xL8dhnmQjGokYz6ru0Gi84yijxpGfMQVUNcZ6tNKkkKm8l8WTBPtGLsyXf9R/gVEwMONl3lQr68vzUb9XkCFmhYyzE+DV
# DATA RdLpTkaFyRA/KRqlt+lv4Iarhr3w/fvSc0N4WKY9xzq4qHnPMed5KVywo7I83bbhSzJwxU1eEUxidh/3Ht3nHAooUepsCrUYAgsD
# DATA VAqaI9XcWEkwsNfcxvShI/WRYULBedCJS0uZAPkUzDkecRJ4IaWHTyB1WWiLWlXmDdCqAX8lln6A4m0cOiQKwkoy1lyEsio3z0sX
# DATA z7I7qzZcWlDChnZK6PLEvN4V2/U+rsfjmirS40XbGw/RN7tjRlGOpFgP0axE9KV0XvmbLEi43x4SV9bT5oPp70LlIuYn0iuDTXmI
# DATA yAKq7pLzz1eXt33wves8y9Cep3wFnpD4V3YT8jbZrmkT0GzdxQL1UqVE6r+E+o/k6ISY8zXV/pxb/3Nt9fqt1Xe9+p+r19+7+Yf6
# DATA n9/E//yinOp3Mb1Yfc4u3tCLaLVOKV+uf05PBhes21lPHs0m+SNM7lFSxjPvAoMuoqU7z/RjLJoMh/ve+t76g+2P2o/W9z5WzNvo
# DATA kI1VM9Vnow3MvDMYPWU3PPS2Un2oYpPXpdKkXXDy4frW5ocbu3umIiX6etIrtEI+WOent/gRhcWpGpW3bob1LLHSg9U7WS43tz7S
# DATA 38B794X68NbNyOR0q/sbjwgM317a3YMZtbfWH5IvZEPXamESvvRvth/vbK0/iDRYtuqHSWMSkyNdsWffzsa9jc1He7qB6emw0302
# DATA G0sn2w/ut3f3Hn+ACXfSO1d6I0IyQqC7d/C/yaAzfNq6mg+v3r2D2cUpQUmRT1tXKf8fPKU4qbsSBnBnhX/eGasnKE4bJ9E7K+O7
# DATA d1aoe3Ty37y/sbW3+eHmxg5HkHRHJ+M+8ijK26SSNlHOppvvnT/5HqDGxxufRdoeUcLvWze5zd72Jxtbpa1uXOdWG5/tbWztbm5v
# DATA 7ZLpooGzoqCPblHQv9/nf4rnVDu9MX0xlcckaqWNF9L+ND+Eo9o/AvadngP2dwcduFPuArD5CmZuY1odWqgoo3aYI87PDzc3N1x1
# DATA XjhRd+nZpPcfP3qweQ8REauGtz/Z+NxR/cezwLkZ4GTuCAlON9mMmqssDQQnhzs8mwaeFJKFL5pb0ouAWiDZXNvKNqdqq9tpreL1
# DATA 0uvJTt6dUcRAaf30AI6bW99df7B5n6AItyWirPSNAg+ROC9VopfJwFQLzZzCDpiAQBIqwq+1b5MCIH3yhCKH6EXFxB5v7a5/uNFe
# DATA 393d2CMSnGZO4mab0NvlsVCgj+dvxmsgJ9S8olI5qrQLOqMz5l5418+ChHkYYlnZ1pe/pxKz6T/bDTro779Lydk6k2k0ZxO+QCC8
# DATA 5KiNRiM952CxydTKotVIox9706h9pwms9ofjyfCHndmLHw5ngx8Cvdhfg2n9cDCe0h8ZNHrSaFzLviOzomp/m6GQfySzcPNcZzqS
# DATA rZgdHfVfAPqe5lgNQ+7Ihghll9jRSELMdm9EsvOF8c7ZVsG9u8n1d28scATubz9c39yKFRvSxIx6bEywLu6Y9gd2iw97vzfswE91
# DATA 9jtFt9+H3wKosvx0Fzmhanr2GbUTwEntW16uSh9SkUwQUMJmTbfWztUbwhJgdbYWvzz6CoGNbQ3pVvUcGmmWZRcFfJRGo/IvSLrr
# DATA uDG9hWzuCsnxJqd7agCmHY8mC+A15yswaP0/enZ3BMdTEJamQDbxBZoLpyz+4rP+IYCyIF0BKnBf3FxdncOyCUC7nz98sLn1ietk
# DATA GU++Xp0ofc5g9qasb90D8Xp7xx20NirYFxEv7pQQkHX55UNGHc8q08pXpYtfBFqf7mySq1HJEgzcWhbcLBfMggL33hyaNJmt7b02
# DATA fLhxD+bx+YUnQkb2y+etX3iG0N/jB+s7dN0pTT3fZksGUxTyyqexYxUibNpjlJ3B4dZHWwIZr9lH/CALKt2asxxXNLZPOs9yk/Df
# DATA 1CegxGnvvutM2/xZfqyIoplRA7JGg9JaraHMgmMwdGfI68ZJlIKU7CptBorJbc6/PXe3SalLDAHWskS5yw59X+CYm92mEy9VY3mq
# DATA 8KZ91GvxiIFu2Cwk4pdcVmZABonUGtDHJzQ/VcyjUl2MZiquBWvHXblAqXRaqgy8MlhhnwBBAL9wQ/nBsTxsuBJyy4OOYjQj9Jsz
# DATA YGH2Erz+YHNrHUgQvozZ69pWwQcaLrNKL4DslndOIumFdbwet1iwAIPK8GsRL/PIDcYzz+eVVvDpGul3Hmw+3NwLiynIbMvKKXSO
# DATA pvlk7upiRRfI8drMuT8c1b0l2L9PMO6iPeQMxDUaVX+lf/FH+qf+pkK4ovXf+3h966ON+2Edh5KAUofEND0k1uWaHZO1EgauaGGg
# DATA 6UYruhZUy8wXR+jq475UTT+YOCvkDe8jsVsalhYkMXZ/remlI1WlGcwYeAGkzjXdiQWpVlKFKBWkkWKia2UwrFK0XFKSKqsgcBFh
# DATA irfYTO7CsakBzYmUJn8r7K+iuI01bjY/rKaEPl/MnjgXPUKroX2EXXhbbyLslM9ZwDejXFz2BLVsSidfi6n3xp0zbIPcirN/WSp/
# DATA Jyg10OVXVwda5F7PlE36fLi5u7u59VF4u3emKzm4WmrevqrRJAN5MuH07m5iFl28Wg2LWj/8HbA4GsjOwKDqPIueRRq4Gd+5xiO9
# DATA oOwr8hT53xwupzQBDkzuw792CnZoPukMqBItjrFvZYLWieIltQ+m9yCLLRqo2FezJt/LuUzz551BmlXkZzXdNA5HvbM6dXVvRK85
# DATA YyuFR3nNGm4FGeC2b2HpyN9kLbKKNk7fH9srxzme1PBDzgXLn72FuUw66ICCHWvdl63ojqurd8+G086LqJYa+DCA8eIK68gcI5ox
# DATA Uox1TjNJfuAc4UXPpi14idDFRgPsuEQ1yZp9KghDpyKfinB1Ba00Rfc4P+koB+yClb+ETdhoX70/8APu3LfewVoIUkqEGp0WYq7Y
# DATA lzkclKwEm1pZih3lPr4j3b5jq7zklCIGI+if7tYwjJshJpyjB2x4IrDu9yiACw167CivffQp9R9GxRL8A64VjrGPnR24Cmdj/LOV
# DATA rKotNdO/jIY0Np5S13pjohHLKw4jTxushtbpn9VzRPaTzov+yeykrJ6DXbzBq9sgAJeetNlOdYh6zJoG5xrINphK0YXqjVur2UGW
# DATA XYLY2MHEkliQoMfbVJVNW6LNNRLg6xsKTzn2WSGqsaBfZIb0gRPsPOhR+jhENzcGmuUVKwSIk+dEg4DYvubmEFQrhIeNLshfOBQG
# DATA 5w3VoLI+a/kymEGU9MmL1VVScKt5CJbIT594Z3PSw1wcQCpR4MuXrN8/P3emowR7WqVl8yIDdraoTM9dt4Hw3Nv4ePvB/Y2dNmb6
# DATA 3Phsz5sJQw5DPGoeXF2lcEqlFngWyrzFqIhAvbl6M/4qSj1epp3D0WyqbfL0a8Ua4LzRpzoxOblECJoupOnc2fi3j+FyeR8k1Y82
# DATA do346CSDKQQ7vRwB6Bk3RA9DVImRvKxjOjX6uk/UfWTomV0JbZWSk60Jpk+8STfShVaD4jbs24MHm2hEDA35moIeMEEoNRR5sr4q
# DATA t/gSSFhTUzVF1NgnsII/ZOc2F/JuEyzowXk+MOow8klkZkT2y8AXAgHWVEfASOvWEamT24pKsMjd1JM/nY2m4mubadIQHBoTn51b
# DATA if4q6JLk4bVJrKJSUphFcEVbU+eTDddlXQyCClbMn2cnVR1Wf38JOW5nYwvpgi3GxXCHt4/8uDTcARawRVOlv+bHKP+JfVq22Zap
# DATA PDTRqRSkJ0U4XJkmYr76ZGv70y2mrEqycidv4Vuxr7o/0KinTadnw66tCLN0Xa2IrmsxHcU3pv4ONBekSMIlxRQOUf12ldLGjodl
# DATA kT1Q2lxAm/3pjr1YJ+Rk47N7D752NbeofjBUpUTZLcpfXjZdSPxXR4NZcezmMKpCF9cC4emWfVWU3rtABy3bwbSg57h9CLbXrKAA
# DATA 8fvIhwVwoza5WrSkRgRStDbmu5HibkUOGNWBLS9atbSOBL6ZZqoGURbcYGUe8MFJvyugtSdTggV4+kaTDpUtpxNgOYda7o8E9mXM
# DATA CYsepg38z01gJMe5lLISdNS91X2IRFTBFVq8xY/yHJWj7J1iV9b8wgq/8djz2NdCJiyKUUy6bYcOwKEspu0S0mAoW8N+FdAAIb48
# DATA ZomxVSLrdTuNCfIiakhwAP72TJs6g1+lSdOamEAvrgKFk4b3SF04VmI7eRUcFhkUr8bH5cWrtR1kknfhDmklf5+OpqSf42BMzBQq
# DATA Fd1kILgVWiXb5H3TvVFNMEp8TCRXGjTGo3Et8xBetXXDjxyW5NhrFiBjzg5y/6UHppT/8XdfKweUYt88qCoUbk0Giztbv/z6LrKy
# DATA cOnRIuKLlRr3So4LYuiK454LOiqyaIvvJqGHebPU4ywu3O3tbISmUf9MYZJ3WnaywiuhDYovge1V3IosVvFC5PHwqBxksP7zXLEB
# DATA 9bs9HdUk0SWGbwHu1bIyAFa7H9FmvolXVpkFKJ5JxCyMdlRX00hNCG5drzor/14dZfW9SFyEBWiujn9ZnsdkAftViXHRyoTrBUAs
# DATA M/1qVro8XhIJDXV8p+VMpbR1r/80L5BSS1RMozjuXH/3Vq28/6/DsSKaQ+YNnC1i/7uAA0bJ3r5Fp4wr7vaQD4R60B+O6Ag6PhH2
# DATA F/Aza871mF3ExaH8HJo6qe7MKz9jhqs/nj/HQwmpt51LTuC+i6n9btVNT9l8B2HZH+qxuVBx4TcBkDk6jdkYfdhqNPD8jwxkl1ln
# DATA vMB3rPDSAFr7mjd/MVeekol+4548b3P1AfuhhHaG84TLERyAqxX/VbMrNUXVBKVi0wWcHkRC9ki2vsQpdZuIR1lmz0/raygrjKuw
# DATA 0V7sdgpMx7c9luDDE9cd06XtuxfGIGauoomydcKsZG6sN5Dpxt7pedcuaRV91h+yVla0WqSYJbWWsdnha7jbhLa7y9lRzWManB76
# DATA uccoz4A/XGSJ+2bii1gL/U+CoB+tbaSGAogDgpr7KGIY4gai3DWwD5agbWXOBxGbWekYtBveej/e+CxcKLVbKDCEIwb2jOrTaLFF
# DATA PuoPE2fCoZEtZmCL2Oupu8rJU4sLGTXtmS/gtIgMJ0c33vFgdIY5yGIaSPMW7jI6etaRgKn0zYSCYSMIvPx8TVWmchVJti6Uuwh8
# DATA nDaI/HiRJWG0iucanGPlP+qPUJb/vqh1EZeaBgEvj/IJZUMUX5KS7M9xtvPB493PQ58R51Zvy7Z25qAqoTqio4tByNZGDKeRkpoS
# DATA i35SPO9OpsFbfkxh0iCzuK7f/OoBYMYHD7BOydoiGrogFZVztVikugfAxfq99UGwWdUpui+ySZcvIdKGuVBO7dogP8IoyP7T46nL
# DATA aIuzooGUGGjNiVODCBjs7EWaxeuOcyKq/qFogTnNQePe/QcPpADDrMjblO7ASplzNBtKZhGNUtIFJ3AEBOlMrwNaUaibmqT+qrIQ
# DATA ujNAozN5SjNCbZzMrdumnIz6Fzp/tMfWgzmvZ/D+wB0Fc79g5H3L6STUjyLs6X6If7SVrle95T3B1/RXO6JEVSPWnA5IMBaVPr7g
# DATA 0ox1pxu3Fb1Rza5zdfXSstaSUrtnrQ92jTfVGPqoAYb26lTyu5/v6jzyRNP0r+1HW9t7u48fPTqv2EM+GHJ4al1yd0XNH/BR/cSY
# DATA UKguADtIooKlmMLhQEg52mv13mCiYi66vacWtt7ENMNx34wNVK+s721ub7GuZdcqmbzwIYuckbmHq/T0zD1B0dWs720/3LzXVsZk
# DATA 4Lftx1vr313ffIDu5LZP0Ddy3BY9csGx421nxQz9GRw9G2GwmfW7XWI40kfR69I+ZuIULOcs7NRtbeOafLLmpz81Ia1VxzHc1bnH
# DATA SCePKmXQZMsioTJ2zJZCFns5fGLzlkDONgp4p1HsSVeUW3TD36e2Mpd7n2iSwblUKCOeJV66hk/twsKEwkq6EE05yKYG05ma5UqS
# DATA 8mhFin9roRSvcw69UeO1rE7Il5Kfo9jvd16IYUG1Nt4j8n7BEO4P1u998vgRJTatCknnsjqBsB5XAYwwySJa6oDcoecZOV9Z3waW
# DATA 6KhqYNI5VdfskjuCczsweXo8t5Gqm39YAsAqYmyKcui6AMb5qZuDpOUgUGfSPUa7QLNM/yANYK52pp8KjcRb0CmYCWoVQl1y0H3T
# DATA ugTJYhSoFORSbyZKPYQYV5anpDpFhnutlUPsOF3t2xf1UB2hAEIgOwiK4Nai2gFpPV89IA2zbHENAZ/Y1JZkDGaZU+BckjmMwUdD
# DATA u3HJ4Yi2ziIVMzTCerQAowbs003krnMakk8SW4ySRwAzT+oS8uUqVcMhLP7gqfBMbENMc8HhlRN0q8mdw25xkXoyHT3LQYQcDXr1
# DATA ZJifShLRurAoO3OH2ocYaVsyJQRKps6B3dbQjphnsQiTcbiXP0eYWt+4Lxe6lTKMSR/2+e7exkNLBlTo4QwByFKzspehCxCByHJr
# DATA 8KLppRuK9l9ddSN7ynbSUuPEUVoHrERbujRYa601EW0ma4qONivpWT0Qvmxi1oxQMkWJm4Qy4eeM+83kTY7Seeb7Din+pPCMnWUc
# DATA Hpqenp5yCBsiIZCtOKZiA3hxsThmYYgefAkv4G85QiIvSRUZFBtsbMdCEIOegA3kqfwU/sYD54AQ2+y+BQh6vapNkbOd8uHGB/TH
# DATA uR2DpbGJeLNy4/UyH15Lrs+DoP7CtrYrfz1n5+w0hOzcGU3sxDLRUX/YL47L6JmjB5UbhOUxmx8i8vvSF2GOXVzoadDEcQ6kFjHK
# DATA YJWmWoSiBENHtY8uRSW+zdgvq8mc4gb8Sk2E1CTQQySkWKoScru6Ao2vf1xsAi2sSndqvSEIVQyuVXvSRZ2hnkUin/lG5DIaO3pR
# DATA Nrlu8C+onFgU0YIx81CJu/k+nJAh+cqV4qytkpTmoflPvbi0BVA6qJccxzcXu5mcuXRMqJYQrLpFn7QkbsjJ25PJFzDb0WQ9IZXy
# DATA cIZWLG6axWV3a7EHKgO9jQUxyT28RMek6QUF+nhmP1/Cx104qCf6B29CROSPQgs3bwGBnpqVXiJ4kxe+RUhzPWo07spLeGeopJ09
# DATA NVXrVn1e5Maxt7O+tbt+b89EK6kE5zGDuLnUkFRaentyrw7SEas+F+EbLmIuXUQYjXxqsR0jIhrOMpfr5S/GIMpShKSFB0FhbWfT
# DATA JZ07Xzzx3KhO3nBf2ouoR+ZdRLqzCemwWm8kQ4md6LniTjimw/fq8ttsf6YMk1jVCdtrfxIqjhAHZ3ANVdPX90lz3k0JmwEhi4E7
# DATA vSHItNQE5qr9Ga6uqMtVJy2is1QliFTpkmzscMSAC6gIpK+ehr2WbLSCtZQ4WXrgSf8pBYO5R8v9dMk1iofr4l6yaqS/4G3fnLGn
# DATA uSPHqe1FqHPRKgFE1A6ib0SyUvs2FJ/jJeZpxEZ3lHriHwBflI4fE7xveKuUDzysLl+7QcvI9ZqmagaNyLgk30aEUWumfta9UnE0
# DATA MNXz+LpPF3EvMEmLAtXD81BBi+rRI0NrJrjb6DYH8NYWVWh4LrKUyAJsEkgTXIyriG3m3vZ3N3Y+x5DyDx9s3ttLsyq6pZc7/3iF
# DATA ywp3MtwctnWWkCx92vWcqKKRfDyXWlYu+JvkjdLgimY4bu3gci62UPbZCG+aX3ZPRYEZWaLyiIo2wrQW9WdWKvzYxjqCrz+SmoFc
# DATA 12wLob8Vcul7KXcQURop9hnDXaPfSdKn+TCfEErCh+qceHof7anY1AKb9l2cI4ycq1syXJKn/c6Ao63VaXXccORheRyadsmIR31d
# DATA JM5Z6xwuEuqsJviWYr0cNY2Ksbh4eBebPzSDkJQB6HIVC9w66k8oyGSIBZekhe8voez81LS8hq+3Kf6XJruinWADr43h0NXe14GD
# DATA jBe6xcMtGroVCx95wzTYYQLju2wTdCJLrrC7rapdki240ECb52w4Sk8WfIPAKNFvabJY0VUsJGyxGTmG5rKJOWsnpZ76FSjj9Gzr
# DATA YaK97E1XEAsXXiQOoMrHEJOy5ZPnMV9eN52f0hn4TNW1LS6VAEOUlFnYoRWiK8wA38ywRn2qJ4c6NpZR0YAg8fNWYB8zjog15O2x
# DATA A5/hyDPNuWyWIdVNJT+HdYPyc3W00gkQzdEJxYdQzLlKDmBd1GwTZGVWD4weR4WjdKVp0+FoNIi4wqtJGLWYfsReADw1feOOBgTo
# DATA rCML66MwHdDGrk5SZ/bMcdhxDG7mbBhVTsTFXC5jpvWiqmsT/h1orwEqMcW1E4LO4DZxLtIb/vYlA92oSqqwCVP0fFIr+yrfKveM
# DATA CmxDnG8RZ2yJcs5NZMmyV/ujsixS5v6vAqCe56L+WcRYpSelvvMvKxaQo9R7AZLBGTYCiqHvXtFwLptc6Nm5ATMuTbAaWc8PbDJh
# DATA NZFnB+d+rIeNUJdGoMWQ6EJqxwgfiF0zIquIq1DLxebFJ8/augj+spTFIMK3qBx+6QxQFvq2f+C6tNUX+0pH+lUID3X/c/3GCf8r
# DATA nUAlqsTu+fhMsjg5wLgMqCuSRnHm7lG/y27E/R582D/q5xMy5Vg/JZuUmn5tPpKY3J0omeITq7tWK+TjmVFkFvlA6fVrC/J7j94w
# DATA /5dSjA1eYk1WyunNNMtsWSyTvlJvnJu7mlE0tdaF02vZySedHFtqHCvHlontf5ajBOHn9Qns/xEOW+kF4MuwvpuQKInCkiDuZxfN
# DATA SjntTODOQwHgOO+VJMiXIayMG+qU+qUTsNMb0Sd6Jr7nq0nBdfOmuwBJ4WHy1r2U1V+zswBJwkIgvFy8+2nemDwdjA5r6bU0y87r
# DATA mPmvNeicHPY61KzpV4Crq1ouvISYrtbPoTLMRTEWuvNUuEs5Ea5NjcYm1rWpZNt4YLTEPDZVWkGPDJYl+nTUcfMR47xsdHHYsn0z
# DATA HFLquP1oCJX4/iyivIv6/jiGCq3HuRLxEVk0+NzWhl/U0bHtWDCtR0EVSFu+ErrYSy05Msp9iASmchOKimMRz7sy8awM+RzpK7Im
# DATA I3cpSNlil8qlSEXAw8saN6xr1WLbjFZ6P4umZg+/LvdDiDRf+Gb10cbWxs66ZVD+Wi9Xl71/GDu/NSNulXmRFdLUihuxB1Upphf0
# DATA oFCdUZjOheIr0kWvPuh7VHrTzJxLZVW7uIdUVUof7UnQfrSxdd/NrmvsHSVS8kVUO6FpI4KwtL4FvSakp4XWafA7QgrFYM2CULlN
# DATA PuaqyHDxPEec9erGymSIfFs9Q39aHlEt7I2s4UKPem1vX6K+/HJx5sHn++mYiCV7CH+T3Nf2bqk1+9cHb8bOeHPlTROvtSgLE6Qx
# DATA lsi6Nwftve8c+mq+xt+/odrAVRl4YHSuHh7QShyXqU+Hy5kl20oFSj0dsDbSEIII+9ytPwry4oRcpZ7S3431ydMZAvsRvalZaaVb
# DATA 6SYz8ORwNuwBG0+A/HUGCRJZxS4KIoyj2TQhuKHmCysw4JyLhi6EjD1jRvN2RwarpcvLdmY21Fy2HmlFQtkXLG1WtrEysQAQOgAZ
# DATA rWat/I6htzxht8/F5iMSELKXLgOMhYkpIE71aAijS3wmaLPwBBV5XraQSPFhSsEm39E/+GVBCJNFy4vj6wZOPDj/fIBDpQA5W9Bn
# DATA MvHAbYdeOtU3jUMAvImxF7+NEkPVb1GSV1rmZNkcT2vgCmv50xlMpkgs7CSiGAVlXeO+RgWchYenAZwckdMFQN2BVr0UCPImqkwN
# DATA 7fzz4Wxgthi8fODI9x0Dwl4yG8LdDCGJKINdzwqgqiUwcWwmUZgo4wn9MMYLGwWqoDKe9OFIWKmZeehFcjNnAetYnWfoimQOCSbw
# DATA MqUWwlTob7z0h/MBuRjvuS3MRFBM4To/CSa0BiRfH1dd3gaVcaaki1UgQJ/Ug6W4ndXpAssG4MWV8hO126TqardxN9pt8VPAqYF8
# DATA O60RzwGA/dHv73/InQiPlJayMT5722Oswv9u3bxJ/8L/nH+vr63duHnjPfWMn6+tvffeu3+UrH4TAJhhlgoY/o/+5/yfXzHu5VVW
# DATA c11trtWvkshytbn/8mq/d7V5lQTEKdAZOHJX61eptgY8fvV3r3/0+i9fffn6z1/94tWvXv/56x+//tGrnyavvkxe/Q7++u3rP4Nn
# DATA 8OTVV/jXqy9e/RY+tgQn7OL/gte/fPUzaPyjkq/qCfz7lzDCb17/DTR59Wt8BYNCU+jyVzga/N+v4OmvX/8EpvFj+Pdv4UPuEZr/
# DATA 9vVfw8ufv/qyAcOTKuxq8+VVVfkFJnHnSm9ECSeoVMfdJ0+Gd/CPZACSWuvJk6v5EP5z985x3undvXOSTztUV6nIp/iStHD0nt7g
# DATA 4cfHz/v5KSZggj+VJg4fn/Z70+NWD6TTbr5MP+rK5rBcgNCYt9ZMX8fT6XgZ+cRz/PQe97K8i9XW+tOz5UejQb975g0gwtxyMekm
# DATA T9IiHxw9SW8nDHL/4fRskHvP+idPnSfklNe8nYwOvw/bL6+GwPyw8WGnyJdhLtYjTP+yzOKaeRpCx0ICb/7ryfN+MSPpeZofjkbP
# DATA EiqyA9Ly02O82xwDQzoeDXoFsdTpMUjYHWCvSXGCAjhfSrBOdoJ6dXgO7O0kyTsFGkKmI2SujWR3Ouud0bejSa8/xARPkrMWBEMU
# DATA zU8w9STNmlD97iPUmaOYdIR+KskPk3876+fT5PloACLknRVudIc8gyb5AJfR7/LKYLpH+HulUwC+FCv4vFE8f4rvSDbFtifQ/Qo8
# DATA fOfFyYBGtXuiXSqO83wa6w+3oNEtigt+RhZF9RlvBSbrD5p8H1vgBSGf3L2zwg3hDzoJeEywSCGhCCmT8HObVFDvcFgG0CXN6Vl/
# DATA bM/mW8gGsdEuvMDdETy4s9Lh04ajWt8f4gXFWY4xImI37q5AH8POc5B1+p3lQeeQwfIQ5S943H/aEeTDEUr6236eT/AcU19WqwLw
# DATA p58Xut3uuIMHOJHnfnNEQd12B/HxdDR5RntDTVdgPgJUXDCLmD38VMHnjhSUMqAYo1UJv2DKtHZ377gDWzhG2VqHzgGKw98g8w0b
# DATA 0P3a3TtjaJYn+C0cj7PkuPMc/hg9Ry0x1is8pgOABSjpNe4GiauIqaNGAt/C9Zsc70Cih9M2xSN2Nprh1uHHSuGlji6MOr57p9d/
# DATA bubNpKHwMeNwNp16B8bdig9AWFXDHOZwf8bMvgJorxc0RI6GPTjVTn+LbNoKzBXxnKEdAbs8YKBfv7s9ScZ9mNhsDEAC0nI0A6CM
# DATA RgME93UE973OoDsjw+fRYES3iLzDnuQJUfukN+mcIsVBD0KEMOyXRo6kN8p5K3v5FPMiwk0EZOAZni2YOFqYKUUOpUzqjkDU76My
# DATA naF+EfzT611BhLt75wiuBIiJY/dEAXbZoEDtMd82sF9T8Qr6g4Z31d47UzHl0/CbdaLsf9w5Gd9Guf95p3uGE0r+v18mF5o/75qa
# DATA 9QoSJTxPwsuB6Zth/8Dt/8Dt53F7RstLMPm3zOMvx+Lnc/j/gRj8W+bvC7H3i3H3b4S5M0bay9cM/b+fE0QEfz7vBEo/KnLFQdcV
# DATA 22S1IIxI3F3xT3vJKNd0zDJHRxJqCWsHtCL1jGyRgKDbnxDzJUWgBwgCD4k0igUXpJYb5J0JFQ04AaYNmDWoEwOGRfRP8l5yOOsP
# DATA prgCpI8FLxlm+rjAT0jaUvNTK8ARDEfvKnmg8AUCFgdGw8FZI9mcKhmui9XJkeMj4IBtkcbamMeVKNDpIYchNSVNETdlmcQCPOtF
# DATA QRmTkt08f5b8KeAKuoUpI8VxPhiTzgsnmXSOjnCXUCDpHOXTM73Cz0ezieHRsjSQdIpkMhtqUfMQ3arySSPZkJJGCFJcx2yM0grK
# DATA mQoLEccLkmGgARZrGKGQBOShwDadwdm03yXpBtaWT6boK/AUltBBPw7lRId9dY/z7jNSnZKJiNSnzmT+24/+j0LWitpi8i8quqMx
# DATA 9EPypLVnjeQe7n9C9n3KrQELO8OVS1/4BU71OQ6Rn8BOHalOSXMLZ73TB1o0yOskB2K9FBSUGbZDM3M4E1PabPgGWmiIJBSCIIg1
# DATA vnt/dDpkMQ8ByT5sXcAY9I3zpsZ4yk0KFMJhqnDKkcJ1c0b041HBW4veixMS8Z/l+dgc6k63i7L/YISHodul50+xoz7mYsQUTwRM
# DATA 4B7YT9FItkbUbka7Bs3zCW0ZwlKfKOx0jBM+zhWRAPR5iNSmP+UlQNf2cQGIzQC5/3/23rXJkeO88/0q5ZBldosABlW4d3OGO7xJ
# DATA XJMUl0OJsSHyRQEoNEqDG6uA7oHGE0FJtrUbchxt+EQcRzhi17ER57ynZNEeUyIVsf4C3V/Bn+Q8/+fJzMoqXBrd091zS4lkA4Wq
# DATA rLznk09m/n9czVVr1a0yekDGIpJ4QoGZrBjw5CVXkO9SjM0GqBQyItj315cOxsNBFiqhJNYnWPsholjx3kDnI3sYUCQJxsWI+hZV
# DATA Xek9OCnGv0mVUtb+pac5uw02O81wdjSTb8zYv4ytfwWmft5oInv/ew+70wdkvvwMoJwu19IyXXmEhx6SxTMdjcrdiObC8TQ5SMcU
# DATA 9PARwn04DhOqDQfVQ6yUHCVw/Rwch8leuTwLZ1Gyf9ibjugRuUR22f4h+q8DvzV7cMuvNBue/IKw9g+xn526/JPySRLODrpUA++X
# DATA KW39R+FDCSaeUAOJ54egCJQX2KRKtl5Ung4GlKCDShBE40fhwRDhPOR7+qCOcCMpU+Xv3Z9Q2z0IZg8eSSUpxZPZYl6SfWAlPIGx
# DATA 5iFHUb1L31mRvw/7cUrD8JJ+5lcPRtGDQxotjiZl3jp40IsAtz78KbXOeLAsq/alL9P8lIwWjKsH9frsweFMjIMDygnqMz2/4uPv
# DATA oZTAgT974KU0pel7Vv6tZDQ6j8k8n9OUXn1ZlWYS9uNFqn6WLyWKgZRH+UTi1GxUD2kqlVI4sylTug8L2XiACYzKk4ppYjp3sisP
# DATA rWhSNzVJZefVSnVQQf2ELVTsGk+j/m0sXn/2cCWhnHw7AKliKogDKhmMKv2H01nYo9ngQaXR0KlRc0CqHAMyENIy2YMxRiD1aP4i
# DATA V4rCNakihYu6whTvXYypWSzzVx9S00aNOagVCpXvorovP+u6TEXzSOJB/fXeT3iKxMM4tcrP9q2LKMrpZ/srdZhn0gd+tfrdXKVr
# DATA UqXbULvw+v3d23FWdVFzKy2r4urKVtOJKMS/ZF2U+KvoBtQ0D1VU+bNU4vJqJ0LNrpwOE/pyUH2UC45s9c8e6shVH5kMsXLBb1cp
# DATA bKps8c+iA7acaJh6xPMj076Pkrh/eETdUKXGKcs1k2pV7q5wkswzmzoDDqaFUIrt3w61TqEOwHeg8n+4tYx06vxK0NChSgZSvKIj
# DATA GsUf2gG3qlXzSNWr1OmRR0O/NAxKw1ppprrw8nw6o8eHvvR+8jrMr2AmS0Al8KEx3o1ne0GljleXmpXG8UmpUcGXferRq3UVU5Un
# DATA +4cjsoSoSsDtigjIr9QlMMOjVK5Uaw169HAcPlBp8Ju94aGKVHdK7XNMCa1xpIPdIudLd1qqUdQCznhEzW+fEzWKS9BAdubfzW+u
# DATA yZvpJZ7KdQqxVgww/yS3jEfIYJ20Zqs3fBSPj0rp8ZGpNcxcO7Taq6og4WI+fSRz4hLvV5ARXTUVgOn8oEoVuYQJ0x6e9MpeE326
# DATA iYgMUnZI59bV4sDF7nIa++cnUTThmuxXGoWq7Fcbplsx2bau5j6qsPdC8rIleVmXvAxW81LnWlClCrF2HKK5RD5B3C+w9YD/SMML
# DATA 1NDKfx+xO+TcXCi2001v90IZuZRX/zZM4M+KpseBsVQOC83yUQXeoIeQaeAbB/GDqH/4szL7YCjdh2iUZR+lfAi2B+U0MnpDF226
# DATA BaSTQ5Yh6CFCwZOPKmTSTHXnWBY6YRNll+/16D9m7xv63sV4kh74g8Sjfzf1b9xAOXyvQpYDvYbTyl2sNmuyIq03qCHI3YP4aJFE
# DATA xpDMrvZC9oZa4VTaQZK1T6Sq0ubXqqnE+XWhXXjelzZaUQZ/IWsa1axa893r67R6mDukfBR2bkx2plL3vdL9NexY8os86gzzd1HW
# DATA oeQe7lCWSTSjWeFerUT1nAplr1qikqVuI4vRo0ovTPoPrZHFGnWaPNQXa2G6SAY4LH6OfbHdHJX3erMDzP7LvWE86q8mk2+pwH1e
# DATA qowXNCl9aBsIfIUCwu925elIHp5ge79tDXTWtqn15nODOtk6/Vujf5swrQrlxPUzVwDss8s3lw2GuhlgEEihN5Q0H0zmQ8mTvWCy
# DATA 7+m0bCqJYNVqe1QxftNiXadugJKFTsLc4ilrQDLQDPwYWjHq4wNChK/SGuRabbRtvurZg1+riuuUnni+Sx2lzFQ9ju5ecq2E8TmP
# DATA KvAtGGsvuM56iTfxYs6qiajHloqYbxdogcHaFshhyabCh7nOSsw9u5/3VJ3bUgdUynj8qK+bUVptoSbd0cmQj2WitzqgSRn3ojpG
# DATA B5SU+dKkkUfCimx/z9nYlYa2mlXzC6Rb0b7INZZ23U5d9RB3lXkBR70l82OO4oc7mBuFOQr1HDRvinvRQztLivMx3Rx185BxtyKF
# DATA QtPLI8uIMlGv7jBMyLNeiOkGzQd3qCS5uuGZbwG+waZbbRD2mJLvr73qbgZaPpbezBqY1U8pDe6To4cFvwE1kPCo6B0R03ZL3TQF
# DATA FMgkMsnXmXZzdVK5oWl2w4Jtq1vSythasAuKXbgYBCpITyaFeOTAt+ZZfp17SmkKWUYXnTf9MB1G+Qz+yTDu96PJZ7kG9GcCIgwn
# DATA 80fU3B4aP9gDNt3tuRHmB9n76uc0fTsr25sadsHtFk6WJ3BDP8LaiJTyIBzHo+XBm2RiTWlcLn36yntxV++hf386mX76SmlMfzjc
# DATA fJunvOzTOByPUiubgt3ro/KlPCx4pYpOq4K9rt/p5Wa33ITVJOq85nqYHx05xoGa+GQh1uzhfp3RuYMBWKzy7SyWVuuz6kAD46u6
# DATA IefW4JnKbv5J6rEzb3VhJrqhOlRm8WhUTqYn51vZyqaeRzNT6robrWc/oRM37b+uOug5XHgcXrEVPOKfdMFRFzkKZylZJeqDPYG2
# DATA ayAPzPNhad6XaRnnxQFikxtHd6qM82221qMKxSB6yD25dOAH/q2yz2Oj5SOyjAaxGaaL+Wwx55MNxcySORXv9i9j2WaNNYtjbuF8
# DATA mjzUw+46W1ZqtO7oTIV+9J/GUT8O9ywTrUnd2v7DjU4H29NQa6LvVV6FfGtRNsnq6MSVRU5jYLor2WTXGZ6fbpx/FhplDTNXOyvz
# DATA 80njdGlwX81zowsZY9pY3Rwf++Xrp5A1LDbkZ4g7ZsuKwbB5Wh4MtI+xYVkp+sE79lzKrp5BwXzWZuxqvajXuF5wHpa0lbsxPuyW
# DATA EdcLj+qdrHByE4pA3HRqqpkfHnZP/c7J5U5kzfyHO3KqSibdM17STMtJ1F/0on55POVika/UOtatiXHg3yt970A2fdCHcIB2E07i
# DATA ceYyysb5Q14Uidf8oqMhp3x0W5RmWNKLUUWHh9jHXJrK/LBcvrJSZ/UKbAWouWGX5qf3zWyjeNOjR7kVQ71rCzsE6Y/3YDya8Non
# DATA 9uUd3Lp1cnJSOalVpsnRraBard5SG7ywgeiN6QPcWPWqXrNO//CyL2q8JxsA6Ttf9KQjy74n/Jwf4POAhiDeM1Wr1vr1DjY+3nmN
# DATA ZU94t9D7ftPzO8NacNz+QVA/9qtD+m/7B37zZ7mHB8GgNqjJw4hiflU0pREyevJEtmkiT5N5TsF0pPa38Y3ZZiyquN0lfuF9c9nu
# DATA OrX5yVy1F50Psh09Zg9A1Oe18KXZgGdlSafq1esNr9ape0GjOqpVA89v18q1asvz67V8xvSb/W5UXc3VVs2rtWs/9lvNURD45U7D
# DATA C3x6vNo+pr/vIehGNcgHFQ0GPucxTxfuc/q/U280qo0ou1g2RV9beSlCbfvH9cAfV8uBX8cry50OR0ZFxPOlVlzyDUFQ9YK6f+wH
# DATA tZHv+16j/eOg0/7Z+/Vax6v5VH2C9sivtsr11o+DZjufvHavE4XhSpCtBuVKZ+gH1XG5WaV/jvGxTpdr9fbQ9+lyo0H/HNPHQsy7
# DATA zW61PlgX8/rGmqq2L1JFPcAJxYfKE3ygavghz+8PVGM51FPbg+80G81uDReM94ke4f8dGoNm9Upw8J3IjxpR61D52A6+0+g0W63G
# DATA oVgYB9/pDnrtHp5gtzP93G/Wgv6hLO8ffPrKvehoGnk/epemCx+HQ7I9S3d5+1hKXWE5jZIYz+oubafb0T1VsNuSTKasSz8Qa9IL
# DATA 8k7nthgC5nYzGqn5zfcjatNxWJKgC0tzh0VHGIyzUqtSPz4ptcQRxgGrnXK7TO+3+rdoppoPsegot808VTCrD2gfen6cyN01y1mV
# DATA YnLyDRh/ejF2Ej28wPJAthYgHsCCWSROq+rFjBsPLtriRoy8V6C60ZjNpba0krTzjDvl2VupY2w2XKel8mi1rf8UTf3TV7B7jzqJ
# DATA uDfnneQT3gDp/TmEy7zbd8wWyMrniyhZ3uN9AdNkL9237jU3302ScFkZJNPx3vrn7o5G9Kj1rNrL95fREiKP+hm08Aq2A1JseW7p
# DATA vep9+sqBHcFxNMYpbwGcvR/O9jhQQyVn4eT70bLkDcLRCJV733sI4QD6rwQggvy8p+yeRALs63cpq/esSL0KrbP9Q8MvZo4LvXQx
# DATA Gnmve3sSi8owTPGyfbqkrlBQcuXAisCBh6OfomnAsv6H3iMcee4NKVbqDRcJEY8/slPNh/Ml2QpK+1A/nsrj+odDlRe59Kcb0l+S
# DATA eKOWTI7iwVIDsky2YIvNmrQMcEh8NZLhcg+T531TFBGkcP9879NXviOe309foaAhWhSNAIOt4G51OoNuxLfDQpDD6cnGMMUYvXCY
# DATA k8V4L+7vZ6n5YDHuRskeh/kp5AXp14rOzdyjfbWJdE9k4RC46GLQmz59BV9vUXOOJ4f6mIuccXkli/0iQfR/9NF7Fdlx+UM+HkLf
# DATA oQLnvQEtvp8gnM9K3kME/AiFIY+GdkOSp98eRay78ekrIWdDWMHuP2jfJCN80/FFa6IY41JvFPfuU5vC1tOP43E0Xcz39vbRxhGp
# DATA JDomoyKLFIUDwjzZryorJCpY39ClgNkEXm7n03SCDc17gwkSjrLBAyyoN4ZgyNvHFOn3lGYLhZEuuuOYCrLkRcdcbHfoMf5YgfoM
# DATA /X1LNmbtqaLmgGg6TlOhH4MTEs+Xe/sU/gQ3PFJR/XNE7ydy4CI8jj6jSFbowbfD3nBPbf7kF43IaE5DEbXj3oUihK+Iz08+U2/8
# DATA M+kB45T/7vEN9Eb93E8+06VE+Y/d8VAA3Zfw5fqSNTP5/gqNKqNFP0pVNLIOkX6l95lNcvO7WkQfJWxtfUPU7nGj3VtCF9Q8k6/8
# DATA eOfrVDHvSXKog5HPOG/06FBHdS97fE3ZcH3B+3RyriKr9OcdsoMSIHeRUU1T271jxAKU4tve2tsPvJ9UKvy5X1p3hykosoBTJJPj
# DATA wd2rlRiJdC6L0Ltlz5hsNfvQF7O+3kye28Cv8v0Nte19/R73Q3lGwuIt7anazo4zoWRQHEcVbuGP5N989TYLXvk6Pn2QVXC+JdXF
# DATA Rj+ZTDEPby5CeZjK0ISCQkQgKzbAp6+s28lnR4t/l4jxR4kAF4MEn9UH+V33xPJtXRXlkzd2HVUmSKbGa9kv26J9oOLyKaRAx2R7
# DATA SG0zUdhUczbkp46Aqj36K9l3kyOaDML08diM98x76WKhlunWsqFeHZoDFetrFqpNVm9U3dH5A3PVjND8TfXkcgON+jS3YmOMb9Hf
# DATA i929NM13RRPVZD9nMishc8ivSy56f/VXFGtUCOq/xnv0Z/re9CRK3qTM2zNZTA0hZRE3/crc02QlIeFcr3Figu6rHnpWg0Cm5isd
# DATA XbCrBos3QgSIrtudZj42WU3ktOx7f/EX3p6O2u3bOiaIFAdkqoDJt9u3VVJQf3GLLOvRm/+MoyDNjT/uS1pefVUKShk7WDnU2c9f
# DATA MnMH3/bljixYyQ/0jtVsRFKKR1KGuMEEIr/tq3sKw4eExbWUYxilPHBQyesSXdMYuR2hLVqVAskx5bi1AeceohchjqqaUibrQPbz
# DATA NQ43Kotjb//2HbYZP33lHXMoDM3k1T2YfZ++Ik2P0v89+c5zQG7u8+k72Fa3F+y/igT/n99VPqX/Td7Ss+TpdM6uVi+cez7NWF6V
# DATA APiwGQVAD61/DxlPt/K3Zu/y+V3//g/WgzpCOzzXG0vjlhlgdiDTHcx2B7PPO5jtDmS/0Aeyvdx2Y3UO+pk+qG08Z/xz7gTgyDq+
# DATA fW/GqnsY2eI+sCb69HZ2O28r5nNyz9Z57uflVON5wi22o5TjLx7nO69RT1tshnqRDNEwKxVtWe+yVvDkQjjib/mD6sXFK2nSvSky
# DATA V960nPR0NJQf+84PV9a+2Ewle6Bw8N96hr9wOjgDZne4aA+o3KEHQ+UFeyiZL7Gp2Dw/E92AdBjyiVhdozy14YKmhXwcedGlcc2D
# DATA V9fDHITC/JzjwbuU4mlS8X44iyZ8znfAZ/fpIXWYnyurR2ENUeuoTnqyDYGBT7ib3gxWAwU0UboBOyrveAUft9YR4PPEHG2yFsjI
# DATA PsK5NCPD85c45owKh9PdTIbwPlwYd683wWVWP5J3xPTTYgazIa14sKX4x5RNqukATh5qMX1YaqrZkLk8ZQmAwSIhK2KxqobwYh62
# DATA NSE4681Zb+dZb/ka5vR1nL7ORc22jQbidenu3MMWNksOAq+BbxPCeUaB5+lpvG0bLrG7z7Pl6nKWHK9/sP2BRRG1JUdf48JGJyR2
# DATA LPsEdCYrL+DeeP818YnqBjjh9SgUkoRmnjPdVXaFvWK8/aPS4E1EWgubks8bonBxHPJ+o4baTBLNePdRRXr2WxzHQlTFC2GqA77t
# DATA EFH9lImnuWCiWas0rzCa4hmhn7WXhi+8Jo5WFSl9j4mUeei1KXf4WeQCvPmOfxBUX7s1VVZh8Z6Guqex5R6/qm6iD9ldtyRaWVKU
# DATA ra5zU62C0YNZM5jbkkdkNvATbEgkY3ov7wlW6VSroRi9dNXMLknPEx/zi2Y0Ts8lB25JEJg/qdySdVo7lOyS3qFmrtyxDM4QEzKr
# DATA A7ClqdholGa/oFRB+MUYlO/TYEj9sxiN2mtttX+MsdGEWz4bimagjROxIyve3X7f4zOxyixI9fCZ2ZDee1hDUaqemAiYkXYB+XVx
# DATA 9LJRKoY49Th4I3Zh0Ntmi9GIf1xgGZYG9TjRxv+P0kiUd0TERnR/4m5MWSxS9VpEStd5LNimHAUyS2BYsCmNngjzmjjFtJCSNJHO
# DATA T6tcsb0+goC+1cthDOxGrJfJmcYdvBQJl8aLbzXbA6AznJ3hfJ7hXDCQnOXsLOft5vAzoFj5Mb2NG0cqmnlhX7WGzGwuaDZicDE6
# DATA b6yIeD+aU4FOjkTaLi+9KGyx6QDj1lRJQGZKiaKHWDSSC/5ZbFeUUlBbFl8b1lh/Tgs568ZOMa6Jy8yIVMKCwT4l6C2GEl0Ww54O
# DATA Btj+BZk+7gtSbzg9oZ89KiEZLjmvK54yLiBpSbE7xriLfmY64I6B89ySrxSfFScnP+jNQ/Zm3k0wXI3MSGdSZCftPXbKhT2ycSCk
# DATA eUI9VpYyjLxlnjLIhmhGpoajlLeLwdJBEo/IFkt1r9anwhtSb8alxMmUUz4UwoRFxeFGJNPpSOZOYsRof9l0TFbjXKkLhrAK7nta
# DATA KWRLOt8Kl9wTb08oylBclShjncZ7yv84iCJKVj8esLQfze5gqEHgEHsYsQ+BqtVctmAwR5l+QVPEL2wCeh8zzsdjTiECZMuK2bRw
# DATA DFJV1AkxFl13sZRKvZyjPmOT6JZEfhSlaxIoZkWuCq8KqpqqTlYq+y1PoAqPSjZCE+RRJ4nWGbEo0pK2I0GKC/sxzt7JQCd2qhKT
# DATA pNr7EfRf+pSJZBey7Yfkw85bkDHBT9wXj6t2KTPsDLV7LO8Ue1JPpbXU6SBOxrw4sm5uy4n6mPJG5uNg/c5wjJTMJKO2Ti3IWM/Z
# DATA 4ncq/mu5n/KDqyOZAmp6HqZiC3Pv5L2vxT2pd2XYA5vSCvltfMjUeO6zeYypARm+VNLhYh6j2wgT1ukaK+VJVj+VDgV8KXEbk4WA
# DATA 62pKsTG1fzmZnkj9RCuhJoI+EoKtOsFvTTn8OfZVIrelLVKCZnAlcNfIY5vYJZZfAY2fShlbGuKRgXQlPF1IqLgp+8hGogyTFFKR
# DATA 44A0dmSEKwqyuW6YpwiTZVFN1swnbFlZy84Xm/kFtPYfPSoZhs78CJDfZGkTdP6/s1+e/v7029N/Of1KMXK+Ov2G/v/l2W+8038G
# DATA 04Z++IL+/c0qOud/0Q+P6abHuJ/hN9+c/fr0K4++/NZAdL6mQOUyfwVo5xdnvy55Z39Nz9EzuA30nG/pTX9gjM/f0g/C1PnD6eOz
# DATA X+nI/Ilu+b2AegDbcSyd52A2g04Zx5eow+nSn3lONPsomlI4SdzTJljFe/vBbCTj84h7xEj6hnQYz6i3GFneCN05YhVxFmU+g2wu
# DATA NB2N1PhEL9Uyv1uhOlhOVOGpluLQOvn5je5Bbhqss65krg+vk1UdcytMuuxy8YGR6E2bu9+T7zyiXzFhh8c1NaxP1eZWDKYOsLNj
# DATA sV09Ygdr7xFbnyicUuZiZOMXuQeHTBpFOcN0SOMJ5yPL7adzzFQLu5U1mhNBmEMp8XyFr3N+9dvs0FzTsp4WZuf8ZDjOjrMErsMS
# DATA 0MCdSxoAL4lz88YG/2sZ+3ca+i868t/MwC/VczUfMgbPs9e6rgPGY+UAo3jyr16T3lWQB71uPFMriarwKM8SvFSBbyLJmlTlTclT
# DATA EtheMlzOh2MORQ6YcAbtiuBRRZYtRFJHPGK8zAIrtVBJnyO358o/K8fkBuHxFKOCYs3oGOMFAjfh4ZQe1BaDOld3mNkLQiyC7wdm
# DATA xEk4mdtusd505hg7jrHjGDvXydjZdVTZaZqzq5V8wyb/ZSz+qzD4HW3H0XYcbcfRdhxtx9F2HG3H0XYcbcfRdhxtx9F2HG3H0XYc
# DATA bcfRdhxtx9F2HG3H0XYcbcfRdhxtx9F2HG3H0XYcbcfRdp4l2k7QCC9L22kNGoPec0TbWV173om5w7mrcg+7Mj1+V7OZU0hr1Au5
# DATA Xm+289ycKGoPFNgIhxspej0OtNZkGZAehxpIMCyV4debeYhPjTJ8DRqpVffqQdUD3cZvdEZ+u+oFzQK1p+k3Gu3uKimnXvPqfufH
# DATA fqc+rLePg6Ax9lu+V/2xX60N663jmp+PQi/o17vdNYlotKtZIvygYxJRywcQdIJ+Y5XYQxnr1VvBUOWiRc8xD6zQc5qXoOdwjbXo
# DATA OVT5c/ScRr0dXoae0+hHAz+j5zSDpt/qG3pOr90d9DsZPafZbPjt66fnqDpe5mpsxoWaEHT0cJu7aZ2jqsbjSKlzfFJqsyWVW2Nq
# DATA 9IaHO5N2im9TDm7btSUmhroLRwuuBrdjh7iK21ETzbYxVlHGh7yTYxj2pycHVQ/ejaqnSzIH6OF2vfoK7XY3pnlL1k9yuV64KbdW
# DATA JsN5AYZzuGE/wOpopShJ6zy1sm67JWTV1aihTTeUrGbUTfzOd6WqPmMzxSdX2ufYiLnMswtTJUZPXmCFOMqOo+w4yo6j7DjKjqPs
# DATA OMqOo+w4yo6j7DjKjqPsvFyUnXgg9hvWPVDjH9rfpO7cViOmGrjktxLXxf3DRxam56HkGzLjNgeDU0cmmFfpCeB3Pn3l1dV3qEp9
# DATA qAcU9ZLVG7Nb1AENuovt3EMFCfoAx7ik5bMpP1ry6Rz91mKUKt5/VWfgrUNpfPAMZU0VykShrG+gH17fNuJfUVYYm9kklRenKvMH
# DATA 8yzN1Dt++sp71sk7kwzqLlUKZKJbOOfjjqC7I+g7H0HPHwhzZ9HdWfTVU4Mb9TafhTPqhTqeay22OA17/liAFpU5zdRSlPBt3I/C
# DATA NIdu4RPRULYEuYhHmpS6MzknrJVUeCtd4bTsrmfQOQmsz4ixnMX5lCQovQou1Jno8XVZdhHxW3MYVO2yWtWvV7YrqiB/UmrwSjhc
# DATA /5jpmZsrvN0W8p8Rh2OiF6dWVm9WeTcGMUujy+e8xrt1h+k+7adWFNphUeJwJzo0uY/FXTcJuqsulcP6vvq8+W45Xs8qd/xp853c
# DATA 5yqZ2V60+T7ptzn9/GmLqLwcNNVy7mKH2mruGGK2aLnnagL857asa/YLvPXc1el5gHzSeV7Ms4LYJrv1TS8gVjXXvGTBufEf//A/
# DATA TDqKEbfyf8YSpehzRuEs019VS4m8Jy1ZQCIBNtqUpRgmUIJnLWqolcZUCxnKFM5mVCdZX5c6ZrQ+msRO5nL8H3qsc+gfaR1a1qrm
# DATA xQ8tMntClVsdFlc+L7tlZiefddPIDlYbxxkuq6SYnNFHL+kC+4K5ptC9FgigqNp6oSLKKupFC+hv/vfmAtKVXornXRQDVeRUF9DH
# DATA J1Nqowl1bJ4+5ZcqE4T6pMUEnkgakmYV710a5WHkjKfHIkhBaWDBAQgbHEXcraKAZP+wKqdIq1uo0nryUjEpuLFyMd3CRYvl7/7X
# DATA 5mJRXYyUisiB9qYJTUZMy5moibBc5mlOlzVdWVdZPnmzEA2rL6aDKPgOqA+fnqgiytuRLM3OZnFuHLQux3MY0U9eSnaKbqygsn75
# DATA wj3cbzaXlO7jpag+CZOxx7u7si7uBNcEjtM/hhY2lcwRFQyvX6Cvi2S4n/RFSiNi9VjoTEcTQHCkBNRsoBsxuSOeiyYHdsfaPzN1
# DATA 4snLJ0vGjZXOk4xA/88/7z4CvYlBNkpkSLB0wMdsV1O8kvvK0uYmFY5YvTz0xgsaf0Zhgn1yM8gnI6O9H4vxqAYYMpHAMJBmgxJ/
# DATA 8pLIRfd5aCp/v2tTuTcdzL0uqn2I0sm6NYzxXcqiMbRsoBnTo5EHkwNWhA77Pw2xP0fV+BSFlbA9Ho/jEc4bIKegUkGW+ueLWNRq
# DATA oILIwipSgFoR+gqaSi4ZlyqgvBEoHk3bCDRXJLvvfDDVvketKcSzD+UTnCZCZcQAPeVOXBesEv55EnbQyyHu4uDczpV2CVea85y9
# DATA JJ6zi/K6nwl1x9z+y+3Ybplz00A6x1ZNsiiP2Km1kdz9jKpAPkeiaedpQ9v7Hq+D4r3aSq6c5b1WRnQT0Xs15eo2o44tzhdMgiqe
# DATA bySx2ZlUEt+RqEGeTI3jInMyKWqfcgiPAeU2Mn9ZQZe8RSr4UsgCUjDYGSFJSIta2GtqjdLn5jqZ6WleSgv8A3i6JkeABgpgXHR7
# DATA jBS4pSyowTdKM+vAyInCrM5ERW0lUY99JmSxzqW0MO+B9e1hIy70No9z9UE2s0lm8XZVaKJOsgYv2oU6t5DDlZfJeLSDcOajMx93
# DATA Nh/tuubWYd067BNajRuN1OtZh31fuJ+2UnRGPHw6pIqboITz3h9ULz42mFvmVD9leG1168p6YbaQlC2PbVpbtJc37NWaTfcXHO2F
# DATA pYRNT+Xcvzmf9qYnim7Kopt103NF71nRK7hx5TRXCrzJCjFFderHfa4PstD0+mtavlIVi7oX/HLZcyoscXXOVJPOi4vgOGSu+Xu2
# DATA ReVp7j116rZNJS4z/eodKOK8qWC8zDWg5xchjoWmOZNQZ+jpU2WpTkf2W6KZHk9kxskmeKRnUgYiSe3HrFYt2FSg0OgZPPeW7kjQ
# DATA t9jDs6cEQngCYEx29dQnsMSl75F1x764lnlfOcUEwt1YoFFP3JquFlw2b1zvNM7qWra3EBxP3UdRSRdK+HwG+ItjJVtwQJZCmo5z
# DATA bMD/oSB+355+Q//+8fQxMHyPPXxjLN+3YP19c/oVoHyrdMD/ffonJv79Tt39+PRrj0GBvz39w9n/dfr70y/PfkHP/kEF+rVCCH59
# DATA 9ktco9++PfvCoy8gEgoIEGRCxEGeA7CQuYF/cjDA58Hqz/Xdg+iEbAeeRM9CSNcqCAB69fEA8hFdSHZpDAh1fFiVvauwutMuMw9U
# DATA 99zVnZbusxczfg2aEIdHRkZP/CfRfDHbigC8C6kLr79IsdmF2rMDAObsfd1L3DT/b7VYro/+xxYWE1ayW3P1rcgzvxUto1kckbWh
# DATA 739bXfCgMgSE9jS5Ygwgq4cxEnox5/FfndGiJuZIgLsW4dWjAKmvwSI4tflJPECnwzB4hjhju1wyfQANnYjPLospD4MVtZA6t94c
# DATA WxgWLP0vP6Zq84nee6IrmrhUyRJnxg2mcfHRZAULuHu13GzrrDS8pwUH3D0xDhLoLISrsxA0GvBShsHL4QS8MaPgGmyCnUyCC1sE
# DATA N2sQSBUtZocxA56ZVnUdSEAr1Wr5a0MUNVyM3Rf3l95REvYXoYL+pdnqA2QM82tsjBrML0osZdMnluaP2fWEtTaWRUxnUQ8jvzHF
# DATA doIDmnGdlbkpwanso6MMHABfxhWwPB2UUTm5n6U6VPGgYovjs6FYDvDRMQFPxUGx1ZD8WUKXUl5LVaWtzDdZJOTI8o0m+yreBxEA
# DATA cnJBNu3dW8AMSaaLo6G3mFAxzeUMO784dRhBhxF0GMFrxAjuPAztNEm6qEF9o3OEy0wRrnKG4KiCjiroqIKOKuiogo4q6KiCjiro
# DATA qIKOKuiogo4q6KiCjiroqIKOKuiogo4q6KiCjiroqIKOKuiogo4q6KiCjiroqIKOKvjMUAWjVtQf+JekCvrtIKqHzxFVsLgCvRNT
# DATA MA/P69QteF6rauB5rXy+9ntRvT9YQ99rBjZ9r57R95qdjXmbFczYr7a9wG95vl/32i2v0yj7jcDz6z6VF10NWl67XcDytZqddre9
# DATA DsuXizLvw1yNL73QQh76LRPfRh4wWY2avdaa54MgyJ6vVTNkYnu352vySpVfjSDLr92erzes+Nes/N7x/Y22hXys11oXfb/ftMvb
# DATA z+Jf2zH+dn2RsuXH67s93mzZybdhjztmvzyikt/sXPT9+dyr7vD6i0AipZFoSKT0ZRYkstcK+y0/D4k0jxhIZFCtdRudHCQy6NZb
# DATA zUYGiexV+9X+wEAi671mu13PIJEDv99sD64dEjlBf15O7y+zdQ45QnkcXcG6Q2C5OrTNxfaDea22CHOmj7yMZjOY1q/Zw6Iy3A6m
# DATA Au2ivH1vhWLfqa2c3YiVuYjqRQ/FRZQS1PeoLHm4a65VmhbV0LOzRd3m6V0t+bzRs1bsk885WgtAxy07FNR+BElHOaUfxtEBRC83
# DATA UxpNPpQKyd1i+hULubS1vNiZYopM7MGVaiLmU7BLTnEIjgLpKJCOAukokI4C6SiQjgLpKJCOAukokI4C6SiQLxkFchXiOA6PbsPU
# DATA o14dZ8woybfkqz7JgkxQyMX3bUUBtKpX6WmqC+9gQ+Sev//qp6/8+z9UmHh4d63OAD+zJ+GHMzlsgDdSMPsmnADh/J8vJZw30eL5
# DATA +NI4nCwGIev0y6kuOY9IzXkmR99wqCoU5EL0gG7kw59kDqQ0tOUIibkzOu70vTt9f87p+zVHuNxZfHcW/0nO4m/U47zWM/qiiDjl
# DATA g8jZcW8ZVl43+pxPXz7mJrQ6ZbSDjKqJwoAPyCqrc2883leURN1CJ+wAyQT9dBCmWzMXjKJlq5FXkhzHE1n3qirVSV4FUnqT2G/D
# DATA v27mKZpB2a4qF423FYiJun3NxD5orIt8YEW9nYt4tdLYHHUz3ttR1xdVPdrrR0dJRFP1c1JghWVSYF8zKWiuzf6anft+sCXzNyp0
# DATA 6laCGi0dxPOqzmmNuMxDpDsTac36iHvO7MO8ab6+ydCrYhxZ7y6zRm7fwCL7Ip8vxR2lc+lK5EnBM5oqkYXBN3eXgnLM9Utad4D1
# DATA K3Ro1I+QEagMRMz3ZmI29GPM/fgxaAizpMZJuJSBR4qTx/5UC2scLUIaceZRxNLgStjic+rgyPzC0XolCrImRjsIeL54B9YLo6Kz
# DATA rJ1lfY5lXTCanFXtrOqcVb2ZrfQsKV/lW0Fo8suIX/0I/D2jdoRV7EzriPVk4BIvGf0mQRdH4zidsQSN97Ghq7Dxzro5ETxzJxGT
# DATA WUue3rOBUSmaYRk/oUdQf4oWdZ7guCJ2Ze6jof+dWEkfDadJ/LOpkbxRCv6hl4YD8HWihIwilmAypZLOpplCOksUsWiUmkVEYbrk
# DATA kXc4HUcQ5eHZBNl9JeFkiBQP7qXRmgbWGCYEd1Yp5RZWEZQaOLYqbJgy5GybfqTj/h6EefIdILZOKNUe8CCzDtHYRItJyIYN1auK
# DATA 90Y8maIO0TMas6sNgUn0YM6GJC+pIINUPzpN4bZSPawygaQKjPllFih0nTGxNm1/aYMRRtMjncKPcKJZyk2qVW7OFmNBFuofcSZW
# DATA ZLgLIuE1Wiq1fO7x0/tS07JxQ2+KFPnXlPVfB5Bq50RoRVKGnjIuzOOzYMBtI3vn6bZEfShyXtIqoqWSzMJIPRtzFyZpFFUwkZ/t
# DATA ZuXBDsDMOA3nRjAsG48oL6jCUhplwqn0lCjLsMt1hP0lXJVxhCaxK/QyhW+cY/OAApiTcRj3QYOteG9NuUli+DPKZBCBUwbjAJ1f
# DATA YsVmhYDEltW5uq8mLt1QFfbCUtA36ymGSWquyCCxlAtaZF9NzvLP84/5qZdenMpNq6o8BVL9WdaXMbFAam4GtVcy+0/0Pt+QJ0bh
# DATA UqHD86ZKSj3h1b4z4CGUcT39eCz9z9W+AdsU73ygxw6kaRZNevHoat/Ce7jf1i1IL6HZPejVvq8hAItBZPYMUcNjW3JCrS3/rluL
# DATA 0bUxaF+8+ZUj0bqp1e6SwW4i9cJPpC6Knn22JITNnt7rYJgWM/vKCaZrlI7P55eOcgQF0QBmN2ReV3gLXvfZ0lF+HiVEd8QteLmN
# DATA 5doIz+RWJV/MZKOyMjnOpr0l7wgKzdmcBrMwL8QEGFutzDy0R1NgWz9WVFsxaUrnhVlp5k0oeBK0/S0CurlaS9bLcXS+kDTq5Dic
# DATA aZDDTmWwpkQ/TCL2qOfUsNMoTTWr8CUy3TLCVTe8HyU5vNU/nX4F6tTZF6ffKAbV7xlz9eXZf2Nc1b95Z38DzNTpb1fhVv8IWhUD
# DATA qcCx+uLs77zT3539+vRPp1+d/YoCfVzyTv+Vbvkjff8Fvnun35rQQM3aDLz6BbhW9F/HtHoeSLZUh/E8nA1UwVgCO2TcswwRZG3F
# DATA PBL04ZqAXLnqnDAnE5fGhJ0W3C8NFJinL5em6ONkf60w8qjnSNnTtRVh9QY20KKdROgsHMDKNkClE7hpelWxRK6PXQVJ6H7hvWuR
# DATA VVzFzI1vcYW7HlgVjXoztekXtRSbhKf9cMn7CKl+3I8csOq8crtyTtUbaAZcArMowVlRVqzHcbwBA7bl9KVHtju0TNQqiLUFT6/3
# DATA Qyz/KIn6cQRvNBgF1KdGCbxd2XKK6hfjCZlDC8lhb7xIpT8TM2wpVO9ePItWKFa71NTN9kyh6T0tetUuiXDcKmcFXNoK0JiqSwz+
# DATA L4Xn6YYG/isf93ca9ncd9W9q0JfKmE+9GeSfVmO5DvpUPoneMBrNYJ2Q4QEEs4lcluBkuJwPx1iRlaQfyFALoXeccJnzB6ClkS2y
# DATA OkodJmhG75KBHx7TOJnq7EhE2oy3HmBNNlmwliLFfxwbLtB29pTaHQEPU4Ql6ojPdMlAzLHfMJiLi8MyCBhPxGNBKiZEGe2/nzMv
# DATA eB+g3kShUED8EhZQAGqK/sGeCth5eo18MZ9CHqrHpC4HmHKAKQeYuj7A1HnjyE5zmd1N3Ru02i9jtF+Nze5IUo4k5UhSjiTlSFKO
# DATA JOVIUo4k5UhSjiTlSFKOJOVIUo4k5UhSjiTlSFKOJOVIUo4k5UhSjiTlSFKOJOVIUo4k5UhSjiT1zJCkmrV6M2hdkiQ1GAwa/d5z
# DATA RJLKrzzvxJGyMyVoerVW+/Nyvey3257fqJeDakB/fc+nf+odj77mc6gXtbu1xioPqtPyAlCfap5fbY/LfkD/1NXXAgiKMrna664D
# DATA QfkdCZjSH9PArdFHNQu9VGs0raJXHCSBEuXBVVE9jBrRSkTrLd8L2pTshufXgnGtXfbrDfVtJZ5RtztYG8/aav2qNrx6ozFsVv33
# DATA /Xrg1dv+sKH14iwGVqMeROuCXK2xzTrFtOb/uFMfV72gUaZ//PY4oNdQsbTxuRy06cvqD4WXttvNWtDb8tKLoI6khWjUkTQ2C3XU
# DATA rbb8oJ9HHQ34fzbqiL6Gg2oOdTTw+4Oun6GOWl3KqtCgjvphr9FpZKijdr1R9RvXjjriHSZlNj1slpCKbH726WMk9OS/1MztyYDN
# DATA NJKZwTbID49c2Zt3oA/lnHBN44STpbdVQJEV9qpDnkdY2TZHD0X3d4UTaUsjKAbgXWC83vLY9sF7I4TIKkHbF+iJCb05PYXCbaFU
# DATA W6po8/mzOTmOJORIQo4k5EhCjiTkSEKOJORIQo4k5EhCjiTkSEIvPUlooDhCfPSKElw6uT34nlwaLvuyegjYDxk3pdT8lIZsUfLV
# DATA pbm6jKhHVpc1fegdhMsEocGrlENHzAf6hGIoF0/yICL1+z0Knn9O1/787gSiSDAW6H1833LtfR9P5+FIzvfxXe+H82GF/QZ7g1dP
# DATA Xk1fXaqbbc5QdpLFHZV2R6XzR6Wtc03uwLQ7ML1Zyu8ZOEiNM6mDrJqHSy/E7zl58zkrn0h9RgkYiXDUmxJ+hmzeaDQ92X7Wdxw/
# DATA 4OPHs2Q6Hejzx9AZNw2Vxl9sRVkkUfoE2uY0IiZLJGVOWYL06eOWd710MUOnGvVVi45TQz4iy0aBjRIa8FA7Iac3iudYxJnS5CFl
# DATA JWwBmfSSxbh7CG2YeMLnsVNzqHoAZ+8xn9/9BC7cnIJJwpruoqCd9qZTfqK3mEFmW841b1PQfhM2RLKUfXQeD1FZ0gYQWYcKIILk
# DATA Up1EUT/V3ZmkN50nYi5TOQ6noz6fdUXMKbE0B2Y5cJTKAL8dUZRHSxYKN9lmyk6UdVgmHafStSo6pwETudF0jqTTpe70ZOSFo3TK
# DATA B4O3SoS/Q9Wbm44c26a3RolVeCzY3GVrk7NL3xyn+hT9CeoiumcW9xnhfC/68YrHiupZT97DhpQI8ujxiE/m4mx8WvHeZLVmrrue
# DATA BtSgOlDkESpSG/axEYjDMscQlap/OD9P1J1zjuN8QgOJ0RXEdlScf/dwlAYvo6YTjvl1NNBx6ShJ+N5iLoWLbTUzdRpYdOLNeW9c
# DATA GcWKwoVq8TPI1DMcJzWK5vclPPGvcIhkGo7sLInNee4wGV9O1/wNEaJG1lHjv7CwORrhVSubf4TMR+EN4JyW3ukaBM0ztqUIHqEo
# DATA 2BD1Mj2Ca9A0N8qMbNRMVNtDN4sx7xokzu9yt29sJaUmcXNK4C/OQe4sEDejcDOK/IyiWKXctMJNK3aePmycflzftOIesiLD4Uh0
# DATA 9JTimdcGvAlEqTjS6DJ7vry9o/OwmPoB02GZCxmdo3oZIGl1M9Yzc+3RLT/QX7y9754XWftBE+HcxYzi2V4X53rDinJnV4Iq+xuZ
# DATA UDKa7xBLdXuGeFXfcybVStTszKzlCalboiZOT/o555XcIZL6QRNLcyGzayut8yIabIvoRhCqzF8xWlkt7fmloUpTi9O82JHRLH2H
# DATA +hZqHd6RmYuXvGb7u56pt96YTOrUq9XVPSfwT9MsnybS0VGCjpKf0sgsTL+Fm8U3cnfEX5UOm8xMDeQ0ZrXauGe6OrwxeiBrJnrK
# DATA gGUwTOoRVkHKjOW5rL5MC9imwiqTp2UVApP+bFoisVOnDyKtgrYD5fTFsb0dfcfZ3tu9+c7QfiEN7YtSdp6yECrvAM42yK4aoDaE
# DATA hkUHQ+3BNnqhkoTNFJqnKp/6XMgK8n+vmGlUEHq9aqLRilTuWp7RDuK11j7qTMIW3yIIV07DQckQdNjKWqRDZWAV6il2ikvJqt3i
# DATA rw1rd95JYqzbYJciexHpEhj18QPYMOz9l/NcTDuM8+YOTSAxC4zWLbsoVU0RMhV9UnWQgbdwKZMnb8DQtNTyqBqrxUTXjvc9rFkh
# DATA 5mTfFWIusrtmUYVix+sXpk2IxqhellEMUhwnw/Zsa7WI5VN56QlnEbdEGM1+x9jysbbJlOm/HN97WAlSC3R6+hzlxVHD/MIeL5mM
# DATA zKofxVHBJ7ECgUWwzRGll63L15dGu9MiB5Hh1gOHx2IH/f3pV6d/OP327OenjwH9Of392a8Z6gN60M+Z4fMF/Qa60G9W4UErD59+
# DATA c/Zr4IZ+fvqnsy9Ovzz9Hf34K2YQfV3y6NNXp1+X6YnHCNrje76le+gdghbaCBOi0PGWL+kNdKMDCj37FvWPoF/G68Tcmyha2LIk
# DATA C4K4JB2t2p2aREfgL2s5Z1n4V/XVDO4JizbnKNPUG29lCL05DEXVwJIMdxwhy7pWXcJNk4TWlcv10YR4Q8BwOjM3fqIurGcKDeKs
# DATA m34nnhtP8BXThARqzPaC+Iosos/LzhHapcSunCZ01xPwOkDg5fmiG5mSFw9+jD20Y092gle896dUAyYGhEiFeAy9d0h6YI2ANTxg
# DATA loVqs0uIzyPZ9JHAfThmHqM469j4ElgjRGKL8KDtVXKzEbOmnT0tdND2JDhokBvpLzLSa07QJQf4l8N1dlOD+7WM7TsN7Rcb2a9/
# DATA YJdquZoD2UbXm2st1wEKylIGES0KIF2N8xweN2zW1Jv/dHwXJu18yIlxIroAQYCJ+Xfmm2AJjGkraksov2UcTih1qUm3pNYEL5ih
# DATA 8Yy6sMl8J2wQ7Ks5DvIjHyikQUK9XTbox7Lcrxe2EAyLyTHEyBCAkkiyyiCRlwJULlkj/RSYn+lA0MV4EVVE794cyY7Z4xEPPGpV
# DATA 94WGckIdBfYMog3yBoMEeacdoo4e5OhBjh50jfSg3caUHaHm59u8N2y8X8Z2f1LT3bGDHDvIsYMcO8ixgxw7yLGDHDvIsYMcO8ix
# DATA gxw7yLGDHDvIsYMcO8ixgxw7yLGDHDvIsYMcO8ixgxw7yLGDHDvIsYMcO+iZYQdF1UF1EFySHeS3a71G9TliB62uO+/EDzoySeZd
# DATA hHnWTL8R9QfVTayZO6/14gT2v4B9AkmIAvu0WKSB5Q18XxGGcrc3q/Vzbrc4PxS2R/d49FvZ79DfKv3bafyAro/8TpWuNb3Ar9O1
# DATA ZrnVKQf1YFjvvB8AWNRqD1v1sV9rlOuNYXNdTOrBpogrgNGto1wFqgc+IkNvGJd9r3osiJ4t2RgNup3mekRSdaV6UpwbQXXYrFff
# DATA R6rrncZxvTquV+vlepU+FRFEnbDVba4LOrg4DUjqvKYBSfOxaECUjF6rlqcB+a1au96xaUBBtd5u9HM0oKDdqDXDjAbUHfTr/b6h
# DATA ATVqrW47ymhAg0Fv0O5dNw1IGSXrHR86rQVbS41E2LhW3m6FeHQzhp3s3iL4x0yU1k2KtBsNc91SvVJn/k/A/J/V9ahmPlLauLG6
# DATA abFdOCGU42FSPsLUGDyLaj86Kllr7/ZnL+jMHpS+U6s2Ws0uu/32S5tD6lwwKB3ldBb1Lkol0jYvvIcrJpW1Ird5cVwthYtPuJzS
# DATA D+PooB8m9zezh7IcLtlR32xzFMxeqUNsOzmSkCMJOZKQIwk5kpAjCTmSkCMJOZKQIwk5kpAjCb20JCFF+vnYOtaVnefOn+MqYniE
# DATA GySnvCmPNF0IOwLQjEDn6Y0rDPN5czpmAfSVQ958vA1LSaJWFeKgynSijq9pQdr8QTFpozKR0yct3Blnd8Y5d9TGHXV2R50vedR5
# DATA o/jg9RyBfidmrQs+S8suyOLpWX0U+lmT27gJPW41uKDqUH1VkuFI5V5vfJ5Es3nWdFjZFSPS3F6rzd2wRZp9v5qXaW5skbrmwQ+S
# DATA Lqr34guviS1rVJTlnkzgWj/02pQ7U1tCusnLPR9R36fwQlxPXrs1VSKBa55ocnbR2OLd8uZJdJ+1Is99rMEvss2AMQwalk/OP3tL
# DATA UrODUPXbun6iynqoss+vSvX7UZguIBqNg7W9MMkEqu/NRZKPepLpdC43yLFmyPqERxB7hj/qhMasivcjHtxG0TFVGnSA6FTHKmxu
# DATA xgpOM02M8FAyJXOy4n3ECwBiGskDrLeohP1oOFmioKkg4nlOvhowrdyxfTlH6iULnPHGkesQB+yh4WjGc+gHksVGdZYLP6XZ2SKd
# DATA RaJ/yIrZ4WQxwECcYC4lAYKL1I8HA1xZdFlPPcY4TYExdmedradECCgJ850Frl+Uc75O3tqZr5b56uzVl8Jevai29VOW7OF17WwB
# DATA dru29V0ajdhoZAOS7dg0k6JgjkK6ReP6psV+ngu9i+uQtV6t11cubb1W0+my8tbZor82x8SiULZPBLIo17lM1JrNnyWZNALU5KUg
# DATA el3Fe0N0g2iWJGI1UTiBifIJRIRE7iXF4MaYUSE4cnWDGUVWV6yFn8mGm5LNQ0bdfXqDJoZcrOL8UAuxGFUn4w5/uRRPcjnjjCFn
# DATA DBX6VOfNc968fN+50Yp6yoKGzAMGuHg6GonOfhHYrdpJmGYSfhXvHeF0s5W0Tp4vp+U3S6a9qA8at0jRTZPPF5H4cp6Ez303NlBn
# DATA Q+Od0wiqmYDjeC6oaRlJPdZy4RgsuJEfhYsjGjU/omFY0wJLHICYJbLco/AO6DDCwQBOMXaVZC5PM06/O8F4Pxd+7ULRIqJxN+pD
# DATA BK0fdRMakYWKzEMoiwBih9JWlLWM/pk8o+CAQ6oK8IOypqAyDVJtXUA5Dv6aRJylSnyabID+KOqGScV7D/YTokmVlDI3VCCwfogO
# DATA BkiE7kiE14YsjLdOyJA/ppZqobhkU1CvP6eCjwfQeRtHWPuLe1th5ENWtebKM5nDg8NeZJPkTwDlmA4G3hENWTqJsk/SGy0oU3sh
# DATA FBu5HgOvHp6ES3FM6XiqMky1W4ezj8cBCkbFnPIlFQVu+JdYhftQyRpCCjPhkwWq4prqnANrzFF/mDfidSkC0Uavs0o1jzQytkAm
# DATA nPngmVA1BKdMyyIzZkqJj0EmYfmneEQ/l7QfihOQwXZ6YZIsWbnxLuVZyH47FZAQ5gUepzk+xyFL8mWZ9EEUc6rET6zUL+GSO5pO
# DATA +5a7Xd46pYZGo+FA2lq+CC8H+0ZbXrLqI/Uxr18Y9o24XTXsW+zyWBq40i+MJwDHR/1rgH6/Aea9kgtVW0eugfH9SUGF9FrexHDv
# DATA 99A0pI+hcU225aRCzLnat/EpoE8MJRErRLMwTrz78BaHq6m7TqL4izHVseAy0zDpH8G3buNl/qfCyHzLUBfQYb7yTh+f/vPZF2e/
# DATA XuXJ/BPd9/vT3wryhe9i8guoMN+e/pE+fsksmcclz/BlHp/+4fRL4Goe46eyfuqxR1+/1EHRbfTCX5z9UsFlKB5nf+MxY+a3YNOA
# DATA QuOgMs8BpnGimV0rvrhZNAUCWo3ccxGYflPP18TvccTbtjHIKWgYa/eyvHBG7jIDH0VPD4WLSX8rZeYu35K92TFmcrM50zPcNGVm
# DATA tVyujzHDCTR3fR9C4pTXo0Hxvj60nw3QC/t950m4vEq0DLWBlGzsRATMaaYBa4xnYigIB5fZXlRXTpUxnVA/JjOeT+yJqUPmK56C
# DATA yH38wON64X3E2wPEbXuE/ZHrNpUL+xAa7VrpG2U2ieasaY69HzSGpysMmW01b7OdstKGnhY/Zlv0HT3GDelPNKRrnMylRvKXwyd7
# DATA c6P4NQziO43hOw7h1z2CS10sJjvbNvkUW8x1IGWKCc3IMkZzIos55WYUKsQM3G8sNwBP14SKNJXVWiTD8DNkWAV64jhOGBeDwtJY
# DATA GUp5mOIijowbojBWQ2VgvQBEZglri327EuKRbDPDNIE+dkficTtKIj4PINmut7op3zqN/pBC4O/n8kgOMf5zliSWzZDHjESJg8U4
# DATA WIyDxVwjLOacMWM3JPy5lu2NmueX4lQ/kXHu+DCOD+P4MI4P4/gwjg/j+DCOD+P4MI4P4/gwjg/j+DCOD+P4MI4P4/gwjg/j+DCO
# DATA D+P4MI4P4/gwjg/j+DCOD+P4MI4P88zwYZqterdevSQfZjAYBP3Bc8SHKa4570SHsbOlVvX8RmtYa9WOg079B/Q9nyPdVqtV769m
# DATA ZyPw/HaVMrR1HNSbP6Dv+eeobra7isvCZSllJQW3FA5LkNOVqHfyZVyvFyLSjTqtYoBBULtsgP1qJ2g1VwJsB1cbw1rdv9oY1qXq
# DATA XF0M7UKhsryCPLQK5YIBbihlq1CuJIZ2oVxJDO1CuZIY2oVSk8CvrqVcMMDzW8qVxNAulCuJoV0oVxLDXKE06lfbUi4Y4Pkt5Upi
# DATA mCuUq4hhrlCuIoaNwGrLnXwp+7VCiOpConK/OPg3o1oBxdXs1MP6WljaOuhYo1GzoGMSfmKQYJaRokNd4acFjScLoNHuWAE0OhcP
# DATA IJeETvMJk7BbABfhmYmNpnlmYu5ZPLOw3qzXojzPbMD/s3lm9LUTDXI8s6jdD7v9jGfW6jabjabhmfWbPT9sZzyzdq8eBtfOM1Ne
# DATA D7WhwcyExBlPtiQ7KCzvhV6kNvOzNq9Urln0z4dc5Jh9PyIjNg5LEpPCXpQ1wdmOSF7kyYeu1n3Pj4aZvqzfJadvp8nxUbTbUlFj
# DATA l8VpK9TiqrPtM9F1JO92DmQiv7J66NesRWJ1rx/kvTC6uvIey2HYn57wQgxW3KqernNW3nbYYcGzYjOb27CfTk9iVW5XNzPQ7Dw9
# DATA x6Nh5VahTvJkOXAgNAdCcyA0B0JzIDQHQnMgNAdCcyA0B0JzIDQHQnu5QWgPVe2OqeBuK5QZPlOiS5wkdRFH95ARcruobt6mjo3q
# DATA zB6qVny7ehi/xk8cxq++uv8QF/m2w3iwdxJPyLoiO2w5m09fhxH/EaAY4x9zOPsPdQua3WbQGoNA9upBp95ptoJO8xZHaf97/EdF
# DATA oXsbNuCPaPZeC6Tj9fcP+9OH8o7iK/a6+4ePWDZzr/uT6md3btO79g9F8g0XvstBv+ofPorIWFdacFZchP/GAe6peOzT3Up9dLag
# DATA UU91e48keqgct9XPP53Gkz3urSgHwYdDY3hV/SgLtHt7YalLxRG+2i2R9ZhZ8iq1o/j2Rmt2FKNgRrFdIW9L86ByozdJ2mjmiNey
# DATA jS8zAhwgR7ufYSvBpL83ivcPJY/yv/OqNE3cVVd8x6/u52/AEKzi8yburcjpaapsjzSyzhz9dMoqTlllVVnFHAZ26ipOXeWC6iob
# DATA RbGvQXXlI8hxaQWQ0ZT1PlizywivPF0hr5ug07EpQFfFE+RNB5yYc7B06qGsR1Lfc2qyK0Q63wLSNW0cnb8FRsfmC6o+PmD+gaIo
# DATA wOjUPRmMTj+0wohrSlAPxETazJLjMelteNfPu9MXNWCyQM+7kRV2Pz6JRtSJnnNvUFX3TsgELty7O7qOqzdaOZfoc0ut+0vNaJDx
# DATA KCXrIeobqT0jr0NGlpHFEfO9KLXDJLndZHtYxMZLp4sELN+B4FSgvy1WIzQcMj6deC3ISJwoGR9K4tJTh+6NWAy9c0UtZli7Y+v/
# DATA UJpqVDAjXShskdm5aW3UVSUw2ok29yIohmRjiTM6ndG5anRm1oWzOp3VmZ5rTz41rb97jBriSLKLG8hRVH9jdBog2TjuJVNLAm/B
# DATA FqrSvwupdU16oFusat+ZQTFrUWow1JASlpLrTcfjKOnFegxkyzWJsNKCjQs7a/9xymZ37om3qruEzyzCLhMMowagJOxfGkyxl2KN
# DATA /pY677Zqoir3LGoif1LGqbI59I+ZAWSu8MFnoNMiDkfFT5YbRHBQR36t7Wl8vuAEqc95y9O6w3SU9lMrhh2cpmgLYE3JffE2O1Ab
# DATA 52+xAbfprt4UxA1qLsd885vZ183PcCXC3R/iwxbrUgZmbeGJC9U2STBIbDHvciWMPR/SoNXRzgzpQJ2SYXewx1pWd1Re2nlRwAHx
# DATA bhjTzsUZzLUpWfDtwX988X83TSqK0VY5q0wxJVVJFSSZL8UYI/uORyYwebQlyYMQTfvKsLv6PF/07vb7kMajp4UF1ENjo9rPE0Xm
# DATA J4O9ggfZ/JPRkYkompgM25TeUvHeCCcZFXDSl0mp/PQOiDB4Sa1Kg6yhBOljJ5fK10LtuUT21jdnb64uSi7DXhYbnhIyD0c6n+8y
# DATA T4YGiVlJck1PrDnXQmwCmMfjyIayzUYLnj3T/HIhFj0TkJRH37sbj5FXA7LW0iFgVWx645If4OtsmrKJXvHeBnwRr+nHaW+RooA4
# DATA JFmUvIpcNu3tovm7OW9Vy9W5ih6fut45Pug8fQt7e0Kv9u//UAMrqU95gsWDCXjmJ8AHUd1aUN5RWcgUP/V8KtAOnBay/tKLaA5S
# DATA 8T6kLpum3nelYkv1BQGKOUl8XtGDe+PQe8O+A2cIxV3CM2m1yavi/YC+RlyRqfyvrCJfOou39xC5bP6EBlqaZFAQic5jY84OqOGX
# DATA Rc8pY4FBO5DqFyrTTPJQVnxS6QvkblRS+GlChR7HhFAe/ADapTgZmLJuaWgCCScaSlWSl9FvWEKRuHGmH8UieQoe2XE8pRaiHg6l
# DATA 53k2Oo/mhTqP/7KIeeVTD966ECSDqf7SGIeKzRWQbSBtGMl0CNnupaN4RvnJjYP7FoDOeHrTZX1T7RGEgipGdVFi5a7JO4rmUnSc
# DATA hVhITKfjCBeOFhF3HHg6nshEhfql+ZV0H9c/+L3J4xKYSLGp2qZbFLfG/GQqHbJkLXrjVBCaIpQcxQmNbicIRddjlrGNjcIvTdfR
# DATA 9BPV8skWZFVnvJO6JpxWpN76WE3uKGw8MZ5iIZfnDugpGDsh3Qts1mLm5s0VWTa2zRVzRTLrDjUwtcCrhYRl/BZT0TJfqbkNueFJ
# DATA oVTOYz29CC6XbLblXC7O5bKGoOC8LC++l2WjA+WZIirkjgqsjpQjm7XgjeI5jjizEgojMUGxVKMJu2CyB/k8CWfs00YwPMta5efx
# DATA k6yDH7IqyUdf7rxGHWmxvemj77njdW05y2edy5cL4Ui6wyJOYuVIurTf3hS1Q962nPR0VJTKY+Z3s8XsuTzWgDms5/gLp0etxAyD
# DATA O/fYJjdVBBDkcLI0q1Y/mJ4Ah7xUded1jy8s4J0iq+p17026P6LOFMYQjJDMEn4dk7B4zBVukp7I7GGOjXYeLx2z/n6siK6aTQUY
# DATA bUi2Gfi40C4jw6s7fRCt8KLyteWdmIGZ7ICk7Fj05pRIKfaXYcnJ5lxOmcdtUy7/kbGU/wLk5NlvPBApT393+vXpl6uEy8Kdf8qA
# DATA l7i/5J39nK49pv9+e/q1d/ars1+cfoUncO9j3P4HQWDS7d+e/u7svwNe6dGHL+i2P8qtjmP5HJhsXsp+/0QdQDR9PRLNk3PuCSqe
# DATA 7Jb30oVMWGVDPnNr5UFuwBgzeDBhj8BEplEDTFi5wcFPhqWFIW+e30KxfENkwASV4RCWeRNOGv1NAywLRXJ99ErYAcdWd68qHlPQ
# DATA 5afiE6oKmic+UlUSVXACj9iVAi15t8QwTNlfA/SPcpQrC8ZBLXctwSvHW96FXXoktophR5e42+zDwaYBQabPEkP7rXgwiHvYkI9t
# DATA y7LjJtIMcH3rJKIw6OdE3P0rRMud6uBmsyTfup4W13KnRDjApRvrn2Cs13jLiw/xL4mH5oaG96se3Xca3C88tt/Y0C7VMpcNGeby
# DATA qbWb64Bc5tKIKXmYTxi2lUoCEOx4NpehcJag6wGnbhh2Y174m6e61OiJoyMssNynapDKPJ7qsVrmxnRbRmYzAo9iqpBY/hLCXwrF
# DATA v2RXxCWy0TABMW2g+I+oq8cZNqyBKLSjjj1ve13BSqqaVM4ZC7IgxLFkiRSEgjxEBmDlMy3PoqTMVh2VwGLMveyhZSbgRkS5TAbb
# DATA RrPBMTAdA9MxMK+FgbnzALPTTOYC9vDNmfaXseyvyLB3cEwHx3RwTAfHdHBMB8d0cEwHx3RwTAfHdHBMB8d0cEwHx3RwTAfHdHBM
# DATA B8d0cEwHx3RwTAfHdHBMB8d0cEwHx3RwTAfHfGbgmEGzFjFz65JwzE7UeY7gmLmV553ImBbqzW9klMVanirWKmR4TX6XHM8jy+rt
# DATA ZrW1JsOB3WwGw3p9XK7XPb89FNSZBR4r0sgy8FhtBfpWteJaQKqtxLXa3BTXbrfZboQrcQ0Cimu7eVVx7VhxbbW3xlXB7NbGtd5t
# DATA 86/5uNb8qhdQ/b2auNbaV1IHWr12M/RX4lqvXmUdqLeupA70W2G/uVpf652rrAON5pXUgVaz3W11V+LaaD95HbCCo9DqzdawWase
# DATA +80ftAt4XOpQe43LQeyoL9UQO+mWLYhdvUndRnsHiF1/0MhD7OpRvV/NIHaNVrPRahiIXa/di7q9DGJX6zTareDaIXbYQ1WW1Q09
# DATA utYtfp1Fq2uzzZndfzEuXdHpWsuWWpvidOWQ+ZzKbr7U5jZfqp4TZoGursooX7OeZmCioKZcncYKHQ4+NSw4yX9q/LvhwsUTqlNe
# DATA W8hwUhnqeTqdqjXrKHuXI8bJioFaxF1bBMa1V/QXbITNWSWwxTZdrTGOL+f4co4v5/hyji/n+HKOL+f4co4v5/hyji/n+HKOL2f4
# DATA cqzeqFBy7POkRH9PvvLhPfp6S/8qoDk2Nj995W11/K9vTkLisB6TzJjJ1ovi0R6HzmQ10c9MK5/S/yZ357hNglU/KACb+sZwGB1u
# DATA nybcHp/gWRP4rWIoHIz1aMojgsGdOR1Ed9B+80F7d8D+BT5gf1H1w2fm4H3m2Nquhsgib3yadUIjFFkWEFge0vdtWohP95z+c3Zi
# DATA 9Tz1ncxReR3aiAUVgisWRizqOJyjinhXAXpYDIFyldpQyoEZaaEPF/DG8A4G72gBKFg3YjZYaKl+Q/eAJusYp7136OoUIvda/VBk
# DATA ohjRoNQVqN5OtYCznCjnqq7EG5D9fKYc59C7UiHwNOpc9GAm0wqlMl1UPdyqpFRocvBe2/ALVt2+N6WRbqhOq8vmVy2+/UEIuUUj
# DATA 059EJ2GCA/VKUPQkHMnR/FBVUG+EhDAngR3ocZiIMIVEPn8eeh6ySOoPF3MkyRyCLmqUr8ZR57KhNkykJJhiwx0ENmF4+NKPQiOl
# DATA Hqas0qCEtULG0/Bp9Xi+JXrvgnpzgcihFzERs4Q0dEWCAGZKhR8mCmAwHaWKx2hoOhxMct87QS/E8cVp+y2R/FBesyYTX6IT63Yo
# DATA zkZ2NnLRRi7UKidL5WSpLmMdb7TGr02u6vsxtwE2EkIl9KQVbCjH7lvaVTesiXgTcGBx7jAEB9ZjEiHnoFK5HQ+sHzO9k7mQEW7r
# DATA 1fMQwbWqGLI7UILF6wRkr3Ew8SV2CeHl50RYP28ibC5kEW6sj7DEUUXZL0a5ujnO7Bqzqy6q1h6/+JZ4pvbPzeY8hVl/z+IcrI1z
# DATA 47JR1g4zuuH99T63c2KcBWAibV2y8npttK1Yq+qjI93IxXkjEPmNRTzqWyMaeovnl4v8vgzDMrqHMz56wwvYei5lwMnce/EpEaUO
# DATA Jckf0kMReFx3vUF0wi5tdhzPjUcVOlhrhOSPEhaqM+P/JDrWzCsjAfYj1a/rrhDAtRBYdOyfZYO84v1XshT6PO+hntHqZsns72Nn
# DATA kKiuaUamuLKlI+XGQimSN7PpgSkdTTOEAxfPN03ZXmAj3B5dnRHujPAVR/WKteXscGeHbzOrnx3ZWDXY6WbAPjC0BVsFHrgdGqtM
# DATA KzzOhjolUVrKVEx5qDECp9DrxN4qjDoIfCaSnRhelRMRbW4gQJR0EQtmRg6DbNJcvTQ9OXspN2xI4HdRKfQsgkbnvuMn78JPnrAP
# DATA FU+IN3XzneJOlikEPm0hJ2u3ouX8A8X22ScoZ7lxQYzkx5sRkjpfBSJ5N+e5h0ubqgygtEmEYioAU5PoiHLM+GfZDytILPrPAHNn
# DATA pT5LNTLlG+m2yTymCbOsQPBcueK9GSbJEqKs00nePZ6EzGxkq3WeLJWXmEVZsQcykYjBZz6daD+5mjzYjTRb/dFNJFtdMnsgZZTf
# DATA knyTv1pFkS7wZl9umCEYp2Ym8kSs0KwqX7CY395czLpRqGI2Tv9sSUb2WnCPoQv6PXSxMHJCYbImZLHrVY7UQtaLFoAoRfPSiwSe
# DATA jqYno6VIQiesbIzOFWORWeqhMucNfOggh6ZXfKIi3J60GyvEXC9zwXL8aAvMOOuvdIsV9IiSSE4isFhpyJn0lRg4l6QmgWXttB+H
# DATA NAscs4E6iOZLGk8XyONYOa9C3ZIVbsxM5nnRhUbXjI+WmiUcGnwfYEbKPjf2gGGBMBbg2hO3zW0JvbFyvXQffG/nPpgq7JxuEbpu
# DATA 5E2YvZ3eX670v5ptI8UKq0aEptnIGEbjOJ2x9rX3HveYIXsJRmFyBFlpKDNOUs2pP5km0r9KW5HOdRACkQy3wJW0y/Wpeva71R/s
# DATA 3K2qsYvsK8jrI6mhGqj6oSZYmyYp697oLqfaWBQ7FN4WPh0HcRwUpeJbx0cTuHpkIqotTDhWWBocRmcyS1ivnnpdKWaOx1W0vR0S
# DATA 9lx0rW9dqGvVsu4wTPpJeIIGwrsTRvHAWqhWzjV9h7IeohDbQilzIHsv9o5tz2BGw4WlTZ7eYl7x2OVn1rLV9oBeEs6Q53wkVO+n
# DATA 0B6yJyvXrSm8VIneLMD7iTy0L75PMUNg9iIa7eNemkdgfnX2xemXp388fXz2K/r8c/Asga38I/35OTiWZ1/oi+uwmN+e/oH+/9Xp
# DATA 12d/y7jLs79mKOYfBYnJQf+OrvyK+ZlfMznTO/vl2d8AoHn2S6ZjUtinfzj7Owril/T3N/ROCgE3/Zx++D39TPf8M73k8ek3Z792
# DATA mMznwlGKbWnorlS3qGoeB50eiC+Kh7AuTQ9K/P0Im93hRe0BWadALcche65CM0UwPtfQgxeuN6x4bz+YjWC+UGeKwkKslUGTqQNv
# DATA 5We+OaLxS1oi4ucImrYPVfcZN03QXCmU62NocqU0d2FrIa+pKw/gCnGTqnY8Nbff468eRLsWI4iEXSVAM04lKvAeys7GCGd+Q/CD
# DATA ltHc0TN3KbtrIGfyKimvlsdjTHURmqkAqnuaR3xErYd6zMf6vfejMF2o5VvKsQWgUExXQMlRX2l8zylzhrx5PIqUyzphfzkZSP3F
# DATA aBWnuVuV3GzpFNva0yJq7pYOh9R0dsF12AWatXkZc+ClWE69MVPg6i2BnQyBC9kBN2cGSL0s5IKN23zW2tR1cDgLyedEw03N7EIT
# DATA mSJ8UysUZ5lzDCfGSPE47YM0nFu89GyU/zIAn34bMkN8ORpfmd6P5j34vXfFcWYjvmUxUOTSbPgfi53Qx748qEZBoYbi60mIfLIm
# DATA Zw/wwjfFbdovKz8+2nma8j4yj/dwiS2inYo0KiG54o9StE7eKMFuq9Asozn0pkNvOvTmtaA3dxprdpoCXcRovskpwGVmAFc1AXDo
# DATA TYfedOhNh9506E2H3nToTYfedOhNh9506E2H3nToTYfedOhNh9506E2H3nToTYfedOhNh9506E2H3nToTYfedOhNh958ZtCbtUa9
# DATA 3wwui95sDlqD9nOE3iwsPu8E36TQYxoWvZ7IjHU4L3tLoRt2sowN6qJDxb8EzTy/sNMfRO3VXAYTMKgN/aDxebntNXwv8D2/2uE/
# DATA tUa5XffIPi53auVGudUp+0HTCzrlVuD5LfpSyxdGs91udCJ5Rz7OQT3I4kzvy+LcDLIoC1nUqhiNWjNaRVm2Op7faA3b7VHZr1L0
# DATA Wp93KLLNWjmgH5rtsu+3y61yo1H2651CbfGjXuQXmIfdZjgIg3XMw/q6pNQl9j0V45YFYaxbScnX8X671+uuITL6ba8WtD9vN8t1
# DATA Skmt41UpTW3PD6qfl6ksanVKoe8V0Iph1Ko318at0W5lcaOArWzuWDWjmqdF+vVevXkJUiM3PU1qlFZskRopLr3OLqTG3BWQGoOo
# DATA HfUtUmPY7Lf6Gamx1Q/6oUVq9Bu9du3aSY3Y217eZtLQgGv5uMQ2Ng9pS8aGEiKVA78wI663v+vhXzI1PDY3siD0eGstMcqvbE7u
# DATA 6PUPrPitnUtwiBAUtn3+VdzNcxBtmh5aBnjOFarK/WJgRXF/ZVDIQp40KE/o35r8m1utqjcMNrLV+O5awqMYi5RmmfNly6XWAtZ6
# DATA hONGVOO5lUHbk+trgWRKYBffzuEUioZnsYXJkONAOg6k40A6DqTjQDoOpONAOg6k40A6DqTjQDoOpONADkI07tt+WXiKsukY8Eey
# DATA ZjTy8Z4+734SKX8m4x73FC4SF/CEBIWq+g42+u35jGTsjYX9mAtEzVWtUOTK+cGIiCzEk9Vxejlq783iqBfp04g4Iwf/YRflkedA
# DATA Zidv3Olwdzp859PhxSNa7qC4Oyi+XXf7mTlAfi9+IE2oROPTZIkl/1gOWdrgG3Pk0RJNRZMZyaFOPHt/9dQzjoJyz6vOTg8QipzM
# DATA TMNRdEH5bKNqKa5HbuJ083QM16h9ztspZ++inM07Srgq4sPm+9Bf4rYf098tmtk0KM4Ff/ihfHwe9LJNHlxQJPKNzSKRKjdFIPIN
# DATA nOIc4Fg3BqVMDxKbZTyy3Kmq4Dw4TueDy0pTniUEPEfxQE4wT+dMgUh5aIILCsF4g4jq0QgGEU1YpnLwmFOiiShPop152Sx5c8cs
# DATA eVtrgtKYrDPkjXAEXQHW6uXoUmPiC+bMtSzhsKyoN4B3mZ5GTvECCc/rwJyjoRl/qAmS9RfLyXwENrmKjNHt4IL58uPN+SItStWU
# DATA RZ8tk6yOTMKE5qTehOa0HvoZBoNCuhULEpAZyOA/sGi4SkUTIZRBkCBljgh9nqG/P15q4+Yp1pH/vGMd+XC6YA2Lny6OsvzQatMz
# DATA rT49HQ+waQSYBuoEZpheoUEwzUhhjPpkatBg1qOMGw2nC5x4q3gfY0LA2gqslCB23dEo/JkR6nhC9dmsK7xg/ny4RXtWd6qSQzS/
# DATA 9mb6kuTQh8n0GHWA0kyzm6PIoGN5kxxVmnDRgwrH3Ym3mCC5uoeBQDADUYFlGkF5H1LRvLj8FNvNRzu2G67USrnFQtayIsN4uoD6
# DATA +AJKFSMxHhI+Iwt/P6hY/b7uWaC0HEtXymaZLcQbSnWh/rqYHzcrZfuyKDRkZrabhLtJ+M6TcDfjfsFn3Bsn08+0ZBvvYzE7WoTK
# DATA yrta7rxGDbpYwnr/JZJrttW1ZSultTlULoQj/laUP1vZFykVpjfFziF52XLS0zFRJ43v/HBlW6We5K+qy1mP8RdOTW58H+XIXoBP
# DATA MOuFFcf6VD1pAq/9C9lDfHSah5tnVLfueZJz2lHY1jNbqqT65gwHs4Fqi6H2H//w99qM4FcOA5GyEwvSm0ejEU9dFGhCFL2+D/sz
# DATA 9Y7EygrnTIvoQ4WNZizDxbiriyv0kuFyPhwra5YNVp4bHMXys1h+LEaGaTNEzSzNL4/3PEKkS0kjlyi3kigTnDNqgHoFWjBDGbri
# DATA JExWNHXzBcpQI2M4MrHqJZTVsoJxVpuz2na22lbqm1s7cWsnl7DYNhqH1ym+y4CmgdLRZzF35DUvxOc0eJ++IPw2QwDn/Dx7rWVl
# DATA 6URsRbYt+7lruTUNWeqny+9Q/8tnv/mKt9cbnwe614+a7sxcMCsMckCkiIz386B7Gxlfrfib11/UhgI7snJpl9iah010sysmvp2r
# DATA jK7aeEG/v6/1f+fTea5K7H33vGibQEy0syvnZHPVindta7SV+WoWzGRXKq9ySZWPeIuHaQqphYhCDbvzmpwJVnFW25Ntp1p2Sfqf
# DATA WFBVMxq7lRF7S4J4QviT2FaM0sq6AFuV+kep2V+CxmeM2/fFmWqUmhk5fDKMR1HWT8RQq51jr07CkrdmpYNac5SJN7M8sFrhhIkr
# DATA G1dk6xuZuoUqoHdaeX2F6jO9gdYORpdq9T2UqsWY7sf24Cwc1pPuhRNoB88oATHOKYbJjBd62XMMFDnclSfDSAz4rONCyiA0zf0a
# DATA L2yR0VHxFMwOKTRC0+liRl2P0g/Oi0vf4nx/WaxnC8LFc3SeQ9gcrn9gBtdXZ78Q3hXIWd+e/rNCcwHOBRbXl6sErn+i2x4D0CVo
# DATA rdN/tcKhTwzY+gPdoyFb35z9+vTfDKXr9Eu68TG/63dn/50JXTjp4J3+9vSr03+lShOOHHDrubD/2bi3tm4AFZhMgXcdo5/g+mbs
# DATA GCa1ppAnpy6J1fuoZ5yI6vcJ64bL0oWW3S4pbugRGvsw7KKfktm6qGFznYHYeTfCDGEbbOsTustEyKG2cqZ/1jPcNG2rUCrXx9oS
# DATA 2rfhP/GWbOut1p0/Tam49Y35CnaViK1QwFYarqAWCCUxDq91TnFdOVrrw5CMTvxMsW5US9VqlUcNygDqoirehzSAGKuHCRY86RqG
# DATA M6wF653/87B7iEgKjjo1EAoUV/SABgKcLSgytM6tbpvNlHzjeVrwrHMT4LhZbni/6uFdM7MuPqq/HM68GxzRr3pA32k833k4v5HR
# DATA XGpjLum2j+5ZakPXwcjKJZwRP6littvJpEl3mKpFsz4WzbqwzEPsJC5RQmMgfajRxJSEUQyW1KSvXzsI4xH8lb0QrCJmC+WThdE2
# DATA NBk9pgFOLzDHk3SGJMFFSi1kV1pWFjJrBqTyPoo/U5p4K/qQ6hzcK3SRz5TzaXP2b0ywwsdz2AUTomahOGCnfUZmiVmQmrPilKJ7
# DATA SzLeHsBTFvdDdZI9EsMwSrEPMU6HWMcM4dXoCXcF6YoH2IDYG0bj0OOd70zhmvFY5FBaDqXlUFrXiNI6dwzaaaqzo/l8c7OAy0wC
# DATA rmAO4NBZDp3l0FkOneXQWQ6d5dBZDp3l0FkOneXQWQ6d5dBZDp3l0FkOneXQWQ6d5dBZDp3l0FkOneXQWQ6d5dBZDp3l0FkOnfXM
# DATA oLOCer3auDQ6qz5oDVrPETort+q8EziLM5bj0uGMEzRT1c/JUTT9dj7Da53O5hyv1jr1VZBTJ2AklQrKgku1qu1Op7sOLlWTQHpx
# DATA whJU6mVNiy1V43jygbl2nibV79RazXXPNxo7Pd/pdprddc+367s83466rdAvZsI4qNe8IGiWqWI3Oly9g3HNb5T9wPf4WlmulX2/
# DATA VvbrrXKr5flt3w6aN4wW8FztfrvfWZeDjAsr1PxWx6vXfKrweLVXHXaqheBM3q0E17kEAoubkEZgSWu0EFi1ZrPbCi6DwKpGnSi0
# DATA EFgBBdTKEFhBv9qvZwisoN30m53rR2DRTKhMv+80aQ8CGivzfqvcSCMjng7R4wNyhvukbThlfOoE6wAS7VpZF4i3GD0suEysMWDl
# DATA 7rBg9htTvK1M8ewBPWoX54Hr5nzaS9hmL6GsDsJPuGaxrZlPRH4hQOaInj3xUYZc9oQZBtes2BUxXGs9Prqi5j0Mm6BdxnmsogO/
# DATA sTX94u/n5FP+RU0kh/2Kua0nm5834/Q5r9kwhduM9TIVfCcc17bKu3laX6jM6+rkYnTu5JKj4DhfjvPlOF+O8+U4X47z5ThfjvPl
# DATA OF+O8+U4X47z9ZJxvlAX1An5qH9oU7/mWDLljEDqbktdny6SXoQKwrXqMB6wkaka5p1GFQbPfAhYwdtJMkUc31KWF5oXmTzURydH
# DATA 0ieb194uGNPWnIBN2BImFyWhf2FbI5fDvjDHTCD0nbqKT19hu0bMc++d7Og/2dHLdE1fsH/4iG30h1lssNVyEE8oOxTVjGVEle7D
# DATA sRX8m+h8qLnCpVrCOcZxKGeouNTx1i72KNP8kl9kxU8J6lJXg5NQH0yNfeqd4Myisj7pN44gVWvOfZzaKesf6ZfXt9kdXIZUPlm6
# DATA bmcp23+Yi4yIUZk4aJFG9SacBkQ8xOo/fGSM+U9fMYFXEDd6q7nwKvVVoLDRNWrt2THIW3Kjzg0+e1RMr0quqWxb2wunc13h7RYM
# DATA TebwegqI7WXJsz2xoXvzZERTvr/6K/mKzYD0df8v/kK+06OUp5++8jYjHl7Zf7jB8lZGN3WF6fweW+x7UqhO4t6pKVxKTcGpKLzY
# DATA KgoXVbd/quoKxgErKRKxPkvJfR6iut35QMtwc0r5IOsC0pbx5oS8pc/uZ8oDEks8tO3Be9xueZsXFoU2PpXLDjEWrLaXPXULMdU6
# DATA hHw0dqPAvSExKSkEatXbxe2fObGJ5+BwNf/3iskJeVGMq+YmFLVG1lITLqqS9UkSK9MtnjCrkWw3GDNGJcvogLByWQoL+ARCZuOF
# DATA aDgs2U9dMgL6UhlV5eGKglEyFUV7S9MDGgchW/TTwZzhSknEbnQmcCngFhv6Hi8Mst74JHrAPl6lrHEux+jFOCdvQnDGnTPudjLu
# DATA Cko5TjPLaWZdwKrbaDpel5bWuyLYRBVbzeWVE4GreUb2uWnFxpsQuVeeBZ25Oumv6Z0YWnFc3wbVdPGU4TI7y3IC65SRoxF7tBmA
# DATA gLViHt3+Ai6mQ/Rp8ulAXVAWtXwryR92i6vbfuKXglLtMxoUdYw2SMorpxq9613+xFU2jyA2t5i+NXtohQAcMLLhZOrxVpIt4OG6
# DATA GN7gHhbuXAEFbxSTNz6srOo8vzrymPKIvJSykdZJnC2MwNlMWk1JSZj95/A4vCddrFIzA2FFu0HRTFQ+sN7bySSvhSaqWSEgLbZL
# DATA Tulj0YAJ0TNBJI2WyhFqmjsUrkSAi54+wekuHjpZc8py/1U8U1wYEclGXvTmC0VhGsVjXOSNRhCsgkgc0y6g3ZXqqBQqQjYVsc3k
# DATA bGohpZV3nWJuqVf4jetQzflMzTlfdv7FsFCzYcaZqM5E3clEtW0RZ6A6A3Wr4fm0xV4/yDWSCQa6eTzOoEz3ZJmUBVBLFgVQUue9
# DATA rWUQIbCI4zucXfQ7mkp/ymM1dDlZLTQ8onhhy9lkafQgd1Rw5eia2AgJimoBBB3FIKDGSu0+Yn1LdB5rvHXqxPEaS1X2KKCC8SdF
# DATA B1KWjP4xM67MFZaeAHI+4nBU7GTPjemWNrOKzMYHhv7I57xdad1hukT7qRWTETsHMDqiY5T74m0WJlqk9iVvvsvSsRWMo/m6JeQo
# DATA jY847W/xpy22a54NLjsJbINF0cw3mY25MsbuammslwCw69y4IID94aPNBHbJWCGwYxIXaUa6ctovNYn9Y2wZpZQni1S2e3ENnLB2
# DATA qhLSxRwIZE69Ah1jE0aIDRRed0GGrlJMjXsV762YBVYXLLTrjeOUZ4+y1wXblZgiyptA5Bq3Vl4ZFhIDEET0ukTx2Z4YbV+oQRfM
# DATA 4P/42z9szuFcbZSMZknXJBLhX/hV4148N8h7/iWjL7H2LRnVoqU6nelT93OqbQnr+OLw6jwW+/zugA+F09xg3I2PFuA+KtdvSXd3
# DATA gooS+mNIxj5L+MZ9/k0m7FeRo5esq+N0t7r6QTiWqgAp6yzrpLZgigMFW9nnK6q20KkeRXMgsWR3k3naY4wHei8GfSyBlhVa1wTK
# DATA gGgQZP1RdKj3pKJQGxRMA3n61e+/XKjyCeuMY0+p+HwRLSKdf+9hBodJG02gMyXmkzBmZw5fUMfNIwCg35IGyWsSUnHSrKJywMj6
# DATA AY4WcH5SBk7gQuKA5vIUML0RKIo0VKLQrqTqma79ghn57pa6pwYJycPiCqU3T8JjGjdPKA06Mz9SRwmGSiA7lGqZkA0T9VNlFFAv
# DATA N5kzOA5hwS6R+Qk15InpGVSvOqZeI+W5ZAyJR2tZNYPLzWMl5x7R/FercMP2e6r5+vGu+foxE/is5Sqcb8xat1oOS6Ij7AeXAyKU
# DATA kFQNGRhtMvV6I3mesq8iswyjwYBz2O4Hwm7K4tU0Q2P3jtyjqjN6U7H6YnS2P5XdrIUMzRsJsmfRNhLMFckesmv17kI9sWNni9r1
# DATA Rx1RbziFflYIfymVpC6Il2LhzcboUUlENkHvH0+/Pfvr069O/+30m7PfgHt39nMg8ei/357+9uzXgsb73emXZ1+cPsbf029OH5/9
# DATA ZpWoZ4fDrLyfM40Pz3579is8dfo1XWTenqD36O8fPbrlq7O/pef+dPYL4PQQg24SnZQNeu/rs1/S39/gZybu/dGh9Z4Hb43UNJs3
# DATA L1PO+zFa6US2BYPY8CPjmxHle5hjZDH0ofTDloKsb+D3+3o7SRL14pmyudIF+iNu7eMpi/VvJem9KfGyGpCD6dleGuTOTXP0Vsvk
# DATA +lB6UnWylcSPpCqJ5EnxZvRE1ppjdHIttGzeUT1Thy4oK2TCiLeNo8nC8fR2KLMrR+qJWc99OXc98DKL36xLBoTu3cSe527s46xb
# DATA ouo6PVFQH004Z501Qf/yoQMUWjwe44wOYEJU2AZGfKH6twUDXGxUTwuxd34iHGPPjfNPOM5rpN6lhveXZAHmRob2axjZdxrYLzKu
# DATA 38ywLlWymAMWWu9pNp3rIOkVk6oXRcSlGrLcZGFETO0hEfFfGRNLAsWSxVlZYxUli+NoPp3xM1HKB9qnZC7Nh9N+ugsm7yPkoSxj
# DATA FWNE2QsPAW/cpeSPY2wwmZJVhj1bMtBn1YXeGaaLBGCwkAVGKZPZn1/SbvskQvvhFC25ZEQHR0iAcKwwqU5XhjQcCe6rB2e15pk5
# DATA Gp6j4Tka3jXS8HYZPXaaq+xq7N6o3X4Zs/0qrHZHxXNUPEfFc1Q8R8VzVDxHxXNUPEfFc1Q8R8VzVDxHxXNUPEfFc1Q8R8VzVDxH
# DATA xXNUPEfFc1Q8R8VzVDxHxXNUPEfFc1S8Z4aK12gG3VrrslS8waAT9Z8jKl5x5XknMF6O+lbrWNS4WrVmqG9+q5Xnxg167Y7KG4pg
# DATA TCOrCaKWBVGvV7OyCYS2J4engk4uvFY96NV6KwUVNHwvCIJh0Koe+/X65+Wm1/HLfq3hdQL6Uy238aXcCdaU3CqarxFQaI3qsN78
# DATA vNXyWn65TvXAr59DnTOBrWDigtbaDGhb5D6KvFU5a40sA2q5936n3guatepKlGvNquc3/M/LlNY61ZZyyx836hT3z8tBR1+5dAL8
# DATA 4BKgO24VGnQnDcwC3bXqtVq9vgPorj9o5kF3Yb/Tq2egu1az0Wk2DOiu3+pVuxboruXX/HrrBkB3aFLl7faGx8OLdWuRD/f9iHqB
# DATA OCxJwIXFvBVUXI0XzLLlsnzQym5ZcVLpHFpxRBb8/XZY6zzwFxpUPfa9VdlwUs+oJbC1STdu1dVIGrM8j5BTYQu6bv1WgSLRbhWz
# DATA tjZnzMCnV7+q22hwO9SC6zJFHNrNod0c2s2h3RzazaHdHNrNod0c2s2h3RzazaHdXjK0mw1zk2Tzga3bAlLr45TbK/vfk2+85MhY
# DATA LoU8m87DkdyPFvXq++F8WOGZ5B5f3H+VcgDHUek9yok2g8bMYsa37+XecUu+0Y8p9yLz6TvYjrfn26F8IofJrECK7ywEw8+uHDnT
# DATA BDGZApojHe4QtTtEve4QdeGYjztO7Y5TX/Q49Rbh2+s6Zi2tgO1g6LXLKqs5Zv0UhTxugrrQV8ezVc3AV2/vaF9J2upmN2EHRiYA
# DATA r57K+ib1PWMW5FkM45gF6BoK28C+f1l0whYLXouq+JuFb2U8hRSzGdZQDDhULfl/TnT18ya+5oKJsN9cF+G2FeFg9/jyoApKG8eD
# DATA o0lXzomkeijT7VXfcxyIlRj6VgzbdgTz0dvIe3hTtajIiAY9v7iHN9nK42GMAV6YnOgDye8OoLKJPoSP4ac80KHtpWSWzErs06RW
# DATA OoLXf7T0oKSJShaDlydGkXjrhc4ltY7PjVMzVCH2KQgKEGbOUAfYm8LoUSHp4+DMn+CaHKVzrLvzlIolmMZsEVsiADgNzgqMvIza
# DATA x0kyT9ZuDm0xAJhs6P3S6TjSHdF7NHs5xgxpyAAMbt897A5WCUK0s77mfEDDi3Ow2EFinSW73ZJ1dusLbrdeFAr71OWBeMHcWghe
# DATA NfpGOUlApv6kLLqt+AddPkYKU2QrQ/Wpqwo9Jwoc14FNXVFAumpy6ho1qfXw1N2UEAv1D1lt0xRYRPqNBGlVwzqrtmcK0rynR0+E
# DATA FqnAqTQ/lW2xCPOs/jIn6RJ62CixGCv7DBWMPqSRMpQQmNSkvIGi0Mnv8A3GKClKcHOcP2KxV4lyRFmsY/yumajFPAekqIqe0TxO
# DATA SqzMzrHRquw5C00r3tv4ADZIERRZATiCsSXaH2Jhbnus7wG6omLN25Sivo7421riqk+zW8SGksC5V+IpX8lbYrOsqDqhx5hPjyKo
# DATA WFU8y6iesrLo2GNQgaK+bIqufuFqjF8iARu7T3KWprM011mauXHKeUydx/Q8A/XpC1NKDFKlrJhMp2NWqeMGkclTjkbSVNaKJFZU
# DATA PS+Js6IkgxF059CMsD7NVDD2rHiyeqfaFS8jXowC9g5bCUrdUdqkWm7kMNHzzRi7CRdwOMIGBhHIdlCwXaBgYnHZptWmO42fm+ku
# DATA +svm+7VKJ+eq+rz5bi3jmTc/nn2MWJZ/F+S4+Ad+czPKRReGoFx+OImoM5mxa7GMI4vaMsT6ht/wjuyVjKBepQvKjfhJpAhkNAXB
# DATA VrnRskR2O/b+dqleDPB1jvESIWMPSYo1DznVkXIPAWPrJEyHoqWqLXS6NBqlV8HBuZH8+/hkyvnXp3Fqls+9WjWfe/W2lXv3eKEG
# DATA yea+VmUSFEsBdJ6zHKVIY8pd4hceRcAXYbOupw7hilDpFeRWrg1ePMMamzPMatCSZ9+nPpVi907CU9mZTGCyfAsKta7Walj5Nocp
# DATA xctkbDjFk8UcQw5ES0f5iRWPGAzroZpHsytFwTOTsGPsaBw9A3nXvEDevYkqkIisRLY+mMu+QrWrBdVC9pV4Ks0m6pEURUrzVFFK
# DATA BbFPWiP2o/eT8ARbefXSAOvNZksDT5Jndh9+wSx7f3N+ZaOBQvhN74fautaZ9A5zKoQbAXSf0AuPyeYwZjpZuPep4Y0U2qnPqsPj
# DATA aZ9Jft4Q68DeRyIUzEwrXDHLJ2ZVJqWBnnKdNXnRoq8i2+zB7MI1LdiccdnAKBlnHAN5A03n4T1cVV6Xiee3qYb1dV6FXq3Je4ao
# DATA omJbILsQaLqkHDFiuzFGnuva1DtaxIrvxdxY5b1hs5G3nD+rCK8XxSGRYbwG8RwSszbH6/89fXz2i9NvTr8CY+uxd/r709+dPj79
# DATA l9OvGL311Sqw63/ST789/RaMrbP/hls8QXKd/un0D/TT12c/P/t1CeFQmBTWN/Tbv3lnv8JPZbrjMf3+C37T49Nv6M1fnX3BeDAg
# DATA uxQB7Bf09d8oQPrJMbueB5dKBvVDlzm2eUDSh6QxfKDUJDUuMFn05qx+Lx0KZVg0F/jiMaZ/8VhckNJu4UId4PQ5OABQKOGnwGHk
# DATA jai83bOnNPKn4WgrxuttrIz3w6WJqeN42b4W1UHcNMhrTalcH8lL1cJsyeieqpajmOKZLIv3S23UN7+bq6RXCfOCy1DFRLTwZWd+
# DATA pOPlgF67Fd2VM73uRRnoIGNB/P/svWuTG8eZ7zmv9SnKdji62wRAFO4g1dShqOuMLjwkZe2spGUUgEKjRAAFoYButmVFSNbMmZkY
# DATA x/HG7kRsxMTZndg4L/bNvuDY1rEsW/KL/QLorzCfZJ//82RmZeHW6CubZMomCRSqsvKeTz6Z+f+NAUnVXZahcnDJeQl6G+wFEhlh
# DATA hiqYU8Tw/Bzia8F7K+ro2TH1bjK9FueUSukC2ev4yrjanllsZU8L7XV8Khzay5kD528OaNrX6ayAF2K15bIsgIswADYa/084/F/O
# DATA 6C8VcyEXLOjXFWtUF8EBW0g+oKZYG0qY874+ZTmugVC94iTMp/PtidoawVsgWCQkCsbmTTooTrksOKE4letgIzLYA/b1wh+EDTgJ
# DATA XG/hOOjnlCVHA1rUmaL4wg4XI4y1MdUQXkPupJgnjrA2BcyOEZgHFKi4POCcojYO10w0zFMWM4jdI+tiEg1D7aji5TOEjmVomC05
# DATA sVnoxWKHGBCUo4Q5SpijhF0cJWzDIWejOdCmpvPlTgNOMws4j0mAI4U5UpgjhTlSmCOFOVKYI4U5UpgjhTlSmCOFOVKYI4U5Upgj
# DATA hTlSmCOFOVKYI4U5UpgjhTlSmCOFOVKYI4U5UpgjhTlS2JUhhVVa5Q7/fCpSWL1b7baeIVLYwtLzRqgwO1/8qlf2G71qrTlHm6pR
# DATA 79gIl9Gmyg3JIS4jKYMKK1IKKcv3M0o982VX8u3Cq2Xy37wzE3q16V9g6M1aGnilmQlcUpUG7pdrNgQsE3iz22i1uvOB16rNcw89
# DATA A3qrCItNIGV+LQW9VRuZAMJqEDTKC82CHvd8v7FfqfZLDc+vH0MgW10n6qcAkHFj0wAyabcZAFk1aNY2AJBlrgBAVu20u8UUQFZr
# DATA V8NG0QDI2t12qRNaALJqpd1sXjiATDfQtfCpgl/VFLLM/WZ01AsE1U1oY9kgNG8s7cd1Ti04Mq1HW1iUWfLMpssChZqyQEq246FU
# DATA WLIm7LNBlHlzxqMglgGe4/mL8Sb5VbITYFIt8UiWjEdSMmV+mWXJQl914QWlm3quRb23n9olc9FvsD23jIvWbDazNDSsMq+mlGXK
# DATA LTdXFmusneyNc74H4z50GDKHIXMYMochcxgyhyFzGDKHIXMYMochcxgyhyF7wTBkqAsUSqcf5kJeJursFnPsdOdPIzK7w2T3o09y
# DATA cKjuh7tswebQ0d7FT7uokjdNhebTZbCOxts7n0fdbXlo53MdNLVQmCDBsB0WhmSh7uTVq27awd9kVWd9cGNbordzE13Bx1sP0mNs
# DATA HcGJfWHNcbCPUL9fShHHPta8F+mnpyiprORBE+PxtuqtoE8s6acEDDvXdkdq937yMxh2Nyl9CPxl+m3nc356d3STz2RQnOjHH/E1
# DATA isfS1GQSbLL+psnwm1LrMKHnRp/WMMrzN5S+M+W9QsLpkz9G+dl7gENS2fOXY4o+EzwoP6JYsk9s+ZtfrH4dk97aYdTf3qak5pHm
# DATA nets2gLyprKEYkJJNvWCGhKnvsBu3J3P0wpjXZa42/dRxtlcvLQGqVgiVyWH1Fiw83maYSg6FGdE2Ri9rMh5LOmGdEbXrumbC6Mp
# DATA mSafq5jfkDtxyo7uy3FEaGL9IU7d/ceX/6LONAKbF13zd6iLoUgsBJ/3d9aEjeORdtj3cFySlz8WQ/8irQtfqDrCk0ndJhersnrg
# DATA Zqb235R6tosZrK561g25UrWYbVHj6VCkhIXQx9WBWxldeGWdgZu2efXUGGdIj3uKy9fuLqyan+bAXD+zrkncg8pq2h5UohAVnSQz
# DATA B1wSLT6DEvVpPmT6VF0DzWMyVuxkIk3BHkRDmi4uCxQrafRQOJdJjhnjdCZOqTPh9CWef32Jk5JkroLuBK+sZPz163Ey7+IQPIgc
# DATA EF/VB6eDPbxqEg/iMc3M1jJlrqJoxbNzhPsiSDOLGhvnjZpZJmJyStaMl1kikirNK2y3/KKWBhbMppETo5epWyDgKfUkFfmwhd4f
# DATA kVWWE9eTaNkj8sbyltW8eIRZJOB6wnroTccTlvqK1HtHNPIPRT8hVlIfRsR+jdDHccqjz9ER/UzDcSaUM6E2NKHm+lcn2uVEu6zh
# DATA d6XxdRXEvF6dRmBqZWWrjJTXm6ILZTcljDyjMEZDO+jFmRFKEAJ6ACt4tyFig6JjTZ1A5sIKPhY+ouYY9KMuFG8gug3ng0hIDcOw
# DATA ozFjJ+WnmIgq4IOS04a0em6JkpaDp2wCTxnEUnSsd68+rwOijNmNJhL48nn13djtI9zsO/xp9Z3a3FF8If78LKBT7Nw7oUp+A4bj
# DATA ap38tCwyLAv26mlxfJ4VpSMbxq9xPN3rpY3hU4a9s4SHxiVNh2Q8shZVumEa7Xk/jljbqs3moadP0MNqnLLY3Ijle2FsUhz2wsl5
# DATA UAbOkH/Vk+Xfa2HyyGNnu4UWgDaugjuZ9LJknLjCE+YZ2qbDQdB/RHml5QM5PNw27QPTzahGLxxyGbB4G05BeJ3pWIvr0iB1PkyL
# DATA tBmeFM5QWp9vaauWfHuVxnjZ98dMnWlkap+yrajOheFKIUOsHg3BspC8ZGk6WUxIFL0rTCYF728YiBG2e8Pos2loFBSpktKEDqyE
# DATA SQ/Tjl7ANRH5OlEV9xxyM+2mTpqXx9RB3etJTn5IdYdVELVUs8GQmkyiNHIVYgtVoUYNEp4s3PYjSEHOmbIq9wKWXVTIv36oJpmc
# DATA 7UpDzoh6d7PD8NNqwbWTteBXgz7bEWqqENosGhgHnCHJdIQJGCUwGLcO1dygLTqLstO54PFKDXKX5cjHiu1GudYNQ4goYqpFFkWY
# DATA jMJ2xERYUb8cH7KeoZmED8OD88hBe+w7aQUsrs/CdChVsBVUrrG5qCm4NO0acNeGzl6Resw0rB2AykMZdUAGNkx17KDwemQRon4h
# DATA y1gFlIUPqVJDB3IfW8XUHpsrC1V5jlwbaRDOr+H8Ghv6NbI1zbk1nFvjlGtCK10gF6ZRrqpshv4KU5yqufFuPHVWxjrvBjMZV3Ls
# DATA eaM3L3Ng97c6uaivmUkv72qwR05zRc96OZfS85HYGULf4m5XTIOgI3ZBxiHBu1roZ7aRTK+zrban7Ci/iG7hQ97Qj1dIpNTTpmfU
# DATA 3808vyzHNzEMjMm4J+OFz9zh4iB4LHcU5ZxcOOKjeat9J7xJhlNilenGUVVPm6jq7yaqpWOj6jc2jqps+0Fk+dNxcdO3p7EzV0z8
# DATA Ksui51vRK62JnVoVNP4sORfA0z/w9q7zPsUBmdhyI5sf48Gtl0VaIc1CHAux62B6KVPnRjS4T+Q47nUJIq3IxjdjtQ9zaYUDR0wi
# DATA mgx2LFM7o/D/t2SbtvUElSbmXYySBqQjU4aDgIZ3wHZG9CgZaJiBKSpQOovVQEpFJ1STLaGkmr2/FtISQ3LczzPMknds0Vs64GHG
# DATA QhOFFyXndaJf/CLCkMLuleE0gSB/cki2bzxIUi+qHbNe2B8ds3A8V6rp4rHtV02XgSX/Zc8WPX4XH9ISP1VgspVLGmU4saqP2LBc
# DATA Yi+GVW6xDqdjsonJpLNph/+N4YXfgDaYZRAe/Rp/L9IO/3X2hHmEf5r9MPudd/R3R1/Pvp99d/Rf6Mkf6JPiFjLjEMRCCZxD9hiI
# DATA +AQYxaMv6YbfHv0TPfQdbvth9nsKRz/5u9kPwCV+yxhECtIxD5+FGYapXunEgis8iCfIUXomp/yV3OFoJAYLJxm6s0SYLKK7VIpC
# DATA I4BhZQge1JNqo2cUhW2aja+DG97T2xhoAGC0mkMbWpMJXWCXDTdcKJWLQxuqOqJvA2dDE3f4l4X7sX3F6nDvx121p+Xc0YYcgQzY
# DATA MEq4sjus4WbFdu5Yw9cfj/roZQLtDBnEnWk/AHk9nrBmT8H7EH0/913pPi9e/MLGeHrW7H+iOEwH3FMmsg0KLpR4Eui1rGAo6JgF
# DATA oOHxVXC11TLfsp4WzvD4NDicoRvpzzDSa27haQb4F8NTeGmD+/mP7RsN7Scc2S9nYJdqOZcHFrPwabWci4ATzqUSKwAgASnOX9S2
# DATA EqvPOc4nKBCXpoLKgbamN1EnKB7efC3birVEN6ykIXtF5/NtQyKh8bKmsUsmcZtXHHk81qg45sdxLenQXHuYmOiH03HsBQPGv/GQ
# DATA H5LZELUjLI1nbIKMBRA+xsFiBN4J4Y1SO6rVWiFZD1Sc74ZBggixbdeewBUjRiJ7dYRSJ2vrqqhb00OpX45W6GiFjlZ4UbTCDYea
# DATA jaY2m1rGl2njn8bEPw8L37EKHavQsQodq9CxCh2r0LEKHavQsQodq9CxCh2r0LEKHavQsQodq9CxCh2r0LEKHavQsQodq9CxCh2r
# DATA 0LEKHavQsQodq/DKsAqrfqVSbZ+SVRh2un5Yf4ZYhXMLzycmFVZ9r+wX9/PN5md+PV+ue/Uq/d0rV0ufVZpeyauVvHJ9v9nM5FLb
# DATA b5Xb3XmMHYVVW4qxqyyQDeWknwD8mlmAX7XszxH8Ko20rOXYWkrwCxth0F4EJ1p8wEY1E3yp3MwG3yyvDN0kMxN6pVhdE3r1VKHb
# DATA JdLwvUqlvl9pDqhrzVea+5XmxjntL8II675X9eu9WrU6F0q72m612ktRlCfHDkq70dhBaYIWdrDWqTbqnWOxg0G31a1lsIMd+rtT
# DATA srCDnVq1XjXYwVa7XWlVLOxgqVpplC8cO2i2qUH4f2+j+foabp/Yt96CXaTN8bm3mYFSTb3eDKm7iYKcxG8pwLCqVuJKC7Q+LCwu
# DATA vGDO7W4bjbpAsvNuMvc8H3aAV5M/dphsnW6cQ1VtOiFTxMjNBnUrmDdULGxgNrL25gI9oqtlr+Iyb68spmSTVoLvk/9Sf+wZ93ri
# DATA 4Fy25ubzZI3ZsjbJbE844KADDjrgoAMOOuCgAw464KADDjrgoAMOOuCgAw6+YMBBm+8myRYvhpDS+Kg4or/zs0bxWqmYo5ml+umA
# DATA i3BHpmwa8/W6HJLhg25oZNf4V3Dp2gMEHHr/3//hNYv41gnDUeFj+m8I2hqFe2u3+MrHWx+yljqfo+OFGgRCP0oQBZ7yUIQlLHP4
# DATA BnHxWoe4l+l4QStBiDvmKXzid71tH2WT1HlhMoEfObzh/cev/l9EZiHt2+VS8ZpcZXFPdA0IUqPMHELMne0+7my3O9P9vJ/pPikp
# DATA 7Cqc9Z5zsa3HhL2DpmGeKHjvotrb2i5L4WBP9XT4s3M08iIoYPOH2c+bAbYoCXBaAljWX6vP6r/D1C6pCPKabmh0bV6D6zHwOjH9
# DATA kBzwGe27cEKiarEUUC+IxgXvfjRh95MWfJcKKMLl05EcT1aFmzm+H6RSRiOINsZdPouciubMKdwslPOjEKZyYOR2YBNdvtLNUzoF
# DATA a7UgZww5Y2jeGFroUZ3ojRO9Oc6MuhpiOHelvjLRohMb/MWnccso4twz2g3UDKO9oSJ/KQ01hY8c07DQhrhFFzeLkkQSAL8K96jG
# DATA 4/CGfJbvEB0auCH7tnbLEs2UjcFfD6A6A/9YqmRj82DYdyGqHQ73tRnui5ICfRKV9Am3mtWwL3Y7iiw0f1x9L2/P5Z7lAX96FuBd
# DATA Vl6ckLtyfw0/SeeqEFfuoFVQ6YptJcCVBwexiDXFUwjGBJBjEcjKAC1FSySihgfshRJZJjEPaVzbhxf5F5BnGQ+y6kWiUkS2X5yO
# DATA dwEEYah2BKJR32VDWZ85lUajZgfLhZ0XBaDNwpvYJGkCTY5pKQeMDVhQ5oyhByxB6LPxr05dcvc2Lrl7csBcrHRddO/AFkFHGDAb
# DATA gIpjT6l/J0z6CkesjqNYQll0GIqPJX1E7ZuKQCaptzWfER5DtS+Ke9N+OFFggbGKSzKKJ2cvskzKLq/M0t7khGX2/jpameqXpMze
# DATA hwAR8rEVU4RsQBRLE+l1FC1otieMLMpd6sRxMe6SNWJ4Wt3wQDSn9OA2EUl43CmLO1zSB0x/Y+aKaXRc+q1pcnj20sqm6Rkorvc2
# DATA Lq73AoDbeTGD+vqUR5X0REvfNAbq9fbgD38UHoq13wqgoOX14oE0LEwOhhwaa9QNPSqoMWhhQOWAV8UO+G70WPBxDE1IC3Ne+O3s
# DATA hZZN2aUVWjoKn7DMHqwuMz2eq15RlANxLS0v8UdgHz6GAWpCibAC++KIYXnkthon2Bvn3eby7TK+izohiJBh3BPLE8emvNGUD8+x
# DATA eMIQaJdz6PfSuF/9EiltWiLvhUq5DsPHRP2kCJdyPijUA4w0J7E2RKgv9vh4F1rAoQgSChhQtRru33hmjQBgdvNQFiXaSEHpiv7d
# DATA ObSZxYScqpgulzB3JozJi+Bns4JwjjbnaJt3tNlVyvnYnI/tlIuNK31yFyQ4LVNymelhBETlho1pXGxPEWpwQeS5jCdL7z2Bvc+b
# DATA rLH81OB9MzwTVr8fAzpLQzHdlXUppcYdhzqrbchhO9DeMgPu4nmB2rW33R4cC7iTAFLAnfpuAe6WYuN8uazBccWNIXeymwfuQnwQ
# DATA xphQkKFSzHk150BUD6TeQx3Cgs+uXmTsF7a1ewdYyOT9RfXiai+f7/MjD8LH6Ik61lP0y5rHKvzYW3T3of1MpbjGTbgSUadNU+ym
# DATA JUtt8uxC6mzX3UGPQvE+JctzGB4WbMlnpessnQAcQgex53NLC8YKFqc3rI1omqRMd6w6U2dBccL0igduCtq448WhwX2LeOyVu1+r
# DATA a/OL1bYzjwGXVGDlUpHrndXCqY+aavil2pPbztZU6E0rGXYKRauw58jCfyxd35Di2JepIqtmj6ZjgN5lYTtOWD/VEsjeACL3nBjP
# DATA KUKOepGwPQ66Ewsh966+lj/6+9kPR18d/QoQudnvFtFx/7YU/0ZfvqGnvj768ugrXPbon2/o4m/57ycAx9GV72ZPjv7BIOG+nX2j
# DATA FNKh8DWCdioN2Q4Td+VNfbbMA8/UGe+vg/3Ae70TyVksEb1X+0p49tsdR+GwQx0IfzuIx/2Osf7h+Z6OxHcKV4K4zvqHTNeN4dIW
# DATA iig7DdIFCtXz4KnwMTW0zlqE3KsQ0GCtCY//Fp6E48ilMwLTKVw2R2550VwcTK5H0WFyQQqn5vqqrx8Hk7sTiCT4RQDlePMV2Y70
# DATA L40J4rrCaI4G44BymxXduQPlJM8CNnOG6NxkXmWmU9qwUZOpgXRQZLnoisILfDS8od9la3tvGlCjmITUt70WJY9ysH7o6Tt3P/CS
# DATA UahIGTj+TmlTqjBTtoHgWpxsQJtbXkdXmzhL2+BVwc4tT4xDzznr4YKsB42lO7XR8EK4EC/PYLgge2Ejc+GE1sLlGQtSSZdlhjEU
# DATA rmZDuwiKnZUNAM1hkbgTjsChIlPGDNQmh3g2vyJb2vFgMEV3jQW8tzGDaLPDgiVFEsqXdmiP+OOQHRTi/UOGJWqzPY30VGR8vRuN
# DATA +RRtkmxMuANIK1G+WQ0TowzZJ4twLH4O9WuX5soRH3DgHUHvxp/SiOZx8tqUgXF3UvDu6XjLAQUFC5t3Ai/YLXJWQCPIjKYFk8yQ
# DATA H9DFgXRwjzI5aov3mNM+FHcN7+UMh8zRwQl5tC6AyFSVoFx1zDvHvHPMuwtk3m04ep3qYNc6s/zSZxrn4VE97TzDAfAcAM8B8BwA
# DATA zwHwHADPAfAcAM8B8BwAzwHwHADPAfAcAM8B8BwAzwHwHADPAfAcAM8B8BwAzwHwHADPAfAcAM8B8BwA78oA8Ep+uVMunR6AV36m
# DATA AHjLVqA3ouBZvLhSiqOT02hpvtfnFEqrjUx2VarNejWcI6uVSlQAlTVkNevVzVO/ulFqlWrl07+6VDv1q8uNeqvSOf2ry+VTv7pW
# DATA apYr9dO/ulJ8amVdqT+1sq5WnlpZ1/ynVtaZdt1sXGaGZ9r1yV591gzPtOuTvfqsGZ5p1yd79ZkbV/GplXWmXV9uWWfa9eWWdaZd
# DATA X25Z2+26VK1dZobb7fqErz5rhtvt+oSvPmuG2+36hK8+c+MqPrWyttv1JZe13a4vuaztdn3JZW2367JfuVRToXnqV581w+12fcJX
# DATA nzXD7XZ9wlefuXEVn1pZ2+36ksvabteXXNZ2u76UsrZdD6WiV66XetVacb9efYu+Zp0O9VatWmkvfaxSqfNj5driYxU4OuonMcfU
# DATA BMSCy/u1TJB+o1wuLcakWqx6pWq1VyoOylWv2CsV53KjVQ2rrfpSJHvjVDT1ckpTF3+ORVNvFIOwWsvS1P1m2S9VMzT1Ob46aOqt
# DATA sNnupjT1aqlWq7QMTT1otrpBMaWpV/xqu1S8cJo6O4PzLd6kbzydstiuseipt7UhDmv7mXkgulmKW7bspjdq1HmDJrZnMhN9cbdj
# DATA DX5WeQ0fBNtsW0bN2paxEuhuhbqetS7FpZyWVbPsomsEH0voBZ344EaTfsSfoqdK8YsCvWoAF9iKJdjSQnDr8zAN0FNbTfX+NVm2
# DATA Mr+Oluw+UGu9uoaZZQC1FzT1dOfmThRkl7eLq2HrdkmtcYcvq2vs5Ga/uoOqO6i6g6o7qLqDqjuouoOqO6i6g6o7qLqDqjuo+gsG
# DATA VU8tRqXdsL1j7DtKtXdPtD9S4Y+bQqziLptt5f4h48pFVCQ/iDvhrqAr6KJss0WjTq+JyEQeNshuqVqtVfkqZnkim5bsajY6T40V
# DATA 4lz9hkapAemIGFwQEwiz7TYk8GigYCPpLzV5QTzpIGQuTHxBNee2UUhoqA63i7laZQfGEQ6qbF//6GP1343dn/wI/445mE+u7+Wo
# DATA XC1OO5ettwinh6rA7uf7wTDq94MbpdyoP6Vpf3KjnINk3I3qFx9xVHgaa+LyicbT35/u7YWJjIssQObdu/3uDYONb4dRfxtvuDaf
# DATA PT8r+A2myb8ZvSrQ+ldZ/ifV4Z0LRQIQARya5CMIzY8fRQKV9wslHSQ6Z8USwaggghfQ1BOhQ36hqjPQxJtAnm9C5rKuQaIkBMkW
# DATA BaTnTEg1ZOnqK+vMKc7gqLvCkv3cTDQgkTYnT0tPp5V85yZGFjiu5jRyIPahEgAlF1vyhmMsA8GPc1mBDqdT53TqTqJTNyfm4hTr
# DATA nGLdEs2f1SyLq6Jk543GaKesoZWNk5Gyu52VdNubQhoXwkyrtNsU2GII3mzUjlTQmN+xGqsWq2Ia7bwkXRattSBHZ+7rlW7dxdBE
# DATA XYuOuHjDtdzUz2XcVoppKfkKNnDMhHpgAIG6wTJOnlX0JyxQL8El0PL1ZMzXU92bEIuF1pRSmwNiy7OeZJwnlK0oziG08SkpEYxr
# DATA zSHkI39xl6MTPgZETWS90FOZh2mkWqXUx+l+TdlFLLeXKt2qoVGn/74xpDxtSEGxDngfUSqm+bBQT1QORaxjUfB+jpFz4ZF2bwrd
# DATA Yq0/psyVgseThsxAK3hgAaCKpzaXoQqnFgUZl1Dok54bfSxjViJEmEHF9CpzliBZlyO3VRcvOaJ6dW4sJjcm8UixDbiuxGNWk4P6
# DATA WTIdYYTGlmPoOVNda4cdq/+fBI8ErgCrkO0ZTL5Gh6pQ9eASHASHqUUlA5DEHr5q70HIjkwdNwa7BpYpxiBie8jhuhVN1iWb34+3
# DATA fRpTprUwGAZc52jeoBP+DjwonmXba1VApkFl9QKFhsqiXRQlLGyNuORYSi7oUBceGbKNEpTTCRAZOg1/0hOMVFBOs24Y0BmkrcyY
# DATA aky106acygbqc/rxIXt95yFrogz2/AucpaOOM1CdgXoSA9WZoy+OObrSzLziwsr2Av8iwqyfsVOlxdDfkx4PSLBVlIWaPsJ6PQqF
# DATA dVXll58tNdHjgA7WVg7BzfEWmVsvUwc931L1cbTMJq9GcW6TlzpqFvT527L2snhMTFp/O4ZbSt54OGzr6Cj1pVvvL5wyYw8+2Twr
# DATA hLytZ/kLp2sOAqY30mit7FeVzdjTytOcP9oYY4NtuXizssq0PDDzOqYjy5Y0DE4a7GGP6umCwXxlDcysOWo5+ObwFfN14dVphJq/
# DATA qLctlWKB2HUs4WOoXpyjiIxDMl2CFlndCvAx195x+lWagiYA98q37g8E+E25aWjI3NxYyzdQROT97KyFZcBBfR+F8ahPLfRDXvdA
# DATA XqTzD1YzU8RFkUnO6IRnDcdJgIqrQW/GWpxHSnOUVenp6KrJnzH2MXvQ5amYaTLDwE4ImXEylgSzFNVVqdJeE7G7YzIi25P1EbvD
# DATA 6w1eAov/UEdPXZSZNFvgXoCqxHmEnDwYs2p2fDCkKRv9FA0gh64r69LY3JHJ3mJsXkCRYsdNdlb8aa34+Srn/MzOz3xmA37ldOHi
# DATA /MyGJz7P4zBYtSuJ+boM/rJe+aUfXn88kn07vApOpkwYTxPtaz2GZ5wGY/o965IB+DaOAzD7GwONjdH/IXeDiFgWYKxvSBnLZpow
# DATA zxVWq+z4TTnuVzOI1Tq8TPP44+p7UepstrHffg2jeDFlvJZuUodvjJhQhvn2m9GrxyKmrWCyeaAvmnhWjiuW6gk407zqr6B/FFW5
# DATA gD0h1F4pE9ZH2jxuYaf1lZQ3fVx0y5vGljdypB3YgDoG6jvm4ojdOTZqfNLJcsblu4ndbS8hi0kv09hR3YBJ/bpGJXMHMQ55zUJ7
# DATA pp9dQLVZK5AOuB9MhzQfwoJAMskyqk36O4DTsNnFawQWZQg9+xhkZiCkpZcpeLdxeT8ie8deJGNLKHzcVqsZnqxHqKMOXUXNxAaP
# DATA QAA2hwk2rPGsg2dsYkTxWoUylMZBpOhNYEkHI+mp58ozdaCo3jHdRJLJWMs9YpA8i1zktNglj+ZwTEs4TLzCNg9iYqZVJw4FH6Vm
# DATA fh44UQeoZJQZjAxtTxTex4xCx3Oyn7dZkwXMniZRG16eKLaQ2bP/dvT17A9H/wyq9exPR7+efT97cvQbD+xs+uH3s2+PfrNIz/6X
# DATA 2Q+zP9N9/zj7/ug3dPfsD/TwX+jer45+nfPo0w/05O9mPxz9ChRtBC0k7a/o729n3zJH+0t65N/pFpC0/+jRXeB1/5qC/ZaCfYKn
# DATA Z7+laP2Rn6Qgfkt/fw8s99GXjq599SeE1InFgzAPspwgsjR3ivuqNjVTgPD6vAzMq+V31QgRaJs2J0gwdk6RGTfqh4oXpmhX1PuN
# DATA NdSe2WCp0bqWon0PD1EfFDp0dma+l3YPlw3Ptkrk4ojZqlYl1kyPL3DFTObvboVB2l2/Sl+4MrZCGuvPE5VN4TK7OtIjmdpasTCp
# DATA e0FZ2RsU2rmTsu/0YujUB4CY05g61PYrZTC7nRRRknsTKreFPeDi8yWLhTqp/bB/E3Ht8TYpsu8S20sVJNIb6s0pJ6l/qy2YtDU9
# DATA Lfb1sZF32Gs3rJ9xWNd465ON5i+G5/YSR/LzHMg3GsdPNIxfyiguNdEkPd3t+1SbykUAqk0aZXvoquRx5608PlzOOdlJSWnYY6mM
# DATA YNKTNHSxEbInS7ay+kzT80DItOPe4aQ3SAvM2gsZ6NxQyGIMxZsQqd+LPRNdAe9q5jLHZhh70mqWw3kL3m3+kQW6EyETs6KzLGGp
# DATA XhUBJZN4RNZWT1FwJ0ELGSYH7MR6SFNlANmUX+0oEX0KnaVtOCMcX9rxpR1f+gL50hsNKRvNVzY0fC/Hdj+N6X4OlrsDSTuQtANJ
# DATA O5C0A0k7kLQDSTuQtANJO5C0A0k7kLQDSTuQtANJO5C0A0k7kLQDSTuQtANJO5C0A0k7kLQDSTuQtANJO5D0lQFJV0rloFo9JUi6
# DATA W+4Wu9VnCCRtVpw3okfb+QEXa7XaqxVL++Vy8S36/ov5fAyrzSV4q4bnNyq9aqW23wDeqpF9rO136h1//rGBX6l6JXq0XMz7da9U
# DATA pg9euZGvVLwy/Z9+q+cbXqXsAZ7l58sNvlbC7VWv3PTKPu7G5aLX9CqNfMm338o7IbNsq3KnGtSKy9hWS+pGFfGp7/uleUBbq9by
# DATA W+1loVQWYHw2Ja2cRQZLuBbAq5ZW33KWZB4G1XprIYalUu3sMSz55TSG1fI5x7DZPIcYNmppDOu1841huV46ewzL3CQuqJQr1EjO
# DATA HMNKuXRxpVz1G2ePYbVYvbhSrjb9c4hhvXHOpXwSkJ4MQhqkJ+OZBdJrVqp+uZkF6c1j8/hKMA/S63aaYTUF6dWCalhvGJBeu97q
# DATA 0BzdgPSaZB2XGxcO0uPtn/l11n2hPMen+8J6aJFFl3EJ+Y3srEdnAttYcNlS3mPT43a+1An3djIhzxH63gxpXI+CnMR93vldZte3
# DATA LHkznG9+/V6FzJO1TdfUCtp8Z39u2Uo6gvH0xqOM5W4cCzhioH3h2BiWP+ESUGWZA5r9cFZ4ygu2iOdTtSlbGigMyytRx/LK8u1Q
# DATA C68oINZks1qzfDJRdWOwS5is4mq7uRq6l5Zwzi6TNbOIxdqmkmtVI+XsXl84PBVArV85jUoL6mTzUQcBdBBABwF0EEAHAXQQQAcB
# DATA dBBABwF0EEAHAXQQwBcMAoi6oCaKu2yd5gIc+sxBwnecYxm24k3JDz4dtiu1Jer8L7v4MY/acpMDEfGIXTW8qa8Ut4+KuVKukqtR
# DATA Hxl153tIddvOjn7c3H2TX2cq4vYwF4H/NtTd3q56wur1dm4O1+YSAHJ6xErjp94jo+Tj3VuP9RukJ6Mrys59rLoz+g/0OnuOMcLR
# DATA se2dzzM5eZMPAWtbkTN0Zy5Vw91blCA+fgljlOftaH58Dg5JKMjJT4X5o6C5V1IQvB0257LT0I+31Hk/dBRprdylUZclZOWUMdVH
# DATA YeDdk0PHSMKIOljG3JmETdjiBXLvR+rtO2L5Ly+bY1Iyiff2+pmU5CJq56hFkiQO9CN8/8QUgQIqxrtcK7Xtn7Sh84jk7uT2Mj+9
# DATA SZMIqtgxDVkhZcywfSiFxq+htxVf8RvFG+Vy8eZeYY/uhbH4c9xwm436bZxayKkAZRs6Lu/ou8PHo3gIwbagfy8YjB7E2WeL/uKz
# DATA 1wrFGiJECRlSEW3vITD9Re6Gkl405JVN3MkeqG35FI+2l4VYp2KSArwrmcmCiYA7buPDNZ+ZjXHXa3CRcuL1Lz9t3OS6uGtNZFDS
# DATA uXIRK3ACgIQbJea69oWak7AyvkYw6urweVr3b6qq8YVuAzwFnmC7ERfh7Tu7B9GQJlYFPlXO9fLx5Je/VBcPwtajaGL/JL3FnZ1J
# DATA j8Zp7/XxmGu3HEm3xmmkj7NI6sEvf4n54O07FKHgIIho9sfZh356gHFySWU+YSuKR1Yjkv5RGsrNL3i2b+eJlJHEOWteLB5fF9Ej
# DATA UeCB9KGc4m6FXkjTNN02qd8xU9klXR2fj4v6NK3LdHooMvOYDHk7ViwpUFUKS4LEGj89YoKynuOsfUVavQQjPjVzqNZp2Tgtm2Va
# DATA NtmD1k7UxonabCpqs1KA/KLEbl7HuguPrlCbGIa2bIsWvnl6AmqXoTIupgBdfoAP3jaKI7k+iIbTSXicjrV+1nRO5oKRXFaq4fOS
# DATA 0LI3RGlCl9ZJWOtjvhRtPq4LxfhDdFmc3zELZ1Dp8AJaT1aauDgpALk/mzFmPcnKCfMjm6W8ZC15w1OgIt+ZzQjtwUmzwtyaJp0f
# DATA 9OfUrde/y9/8XX42m/Fg6UTvKm3+rlLmXfxg+UTvKm/+rnLmXfxg5UTvqmz+rsqC1Pqt6oneVd38XdXMu/jB2oneVdv8XbXMu/jB
# DATA +oneVd/8XfUF/fdbDfMura9i2vBKdXV7+vociKnroUKQLlqJyBptqO97JGglHJ2hqZx0YDJCYvYAbDJP0geQWhpnujwJwc955ZxX
# DATA 5eGoDopWOGQhVQ87CDhoAQoPDAnMihgNVMv9px76V4YZWLJfxtueqkrRMIV5g1YEwyCIMMVqPLke2AZS5s++mJCDtrqp0/qpk5sp
# DATA PZ8zpZOCWJ+6LChv7kr3eV0EwtOS3zxnbqctXroU1rkSJ8sagnzy0LRU4aJAZnwNVvYKiKM+I2KBG8qbe+nOQW1ciddSz5flxA7l
# DATA Dk2moaIJlSRjaN1WCq3BmEWu4BglYwhPk1lF9hXzT3ntRcRaRzKN561d0GHEPJ13NeXwgCqoVLmRJ/RUSFGf3rGPnYhCBdoDm4zl
# DATA J+nlzMiBLp8WQz95LsLsY83IOe3Yy5RMfzqWUqZaOmPJGUvLjKVMV+XczC+8m3mlkfX0NdV1zafqHLCs9CE8AEO6jzcjpRrrozGa
# DATA JmSA5xrZ3pTmx+xqHodKA3tB3puai1EAt5TBYzXF5zo051jOWA2LIurmPhpXdTPmEYlK1+grY9iMu10v2I+jDq9+DuMoYZf4WGtq
# DATA S3eQgsfThGlFt4J3n4Zor0uhiYh6wuukcpQYg29f4pLw/kUEcmi0wKlnmbYSavTTiRhuLCMH5ndHE+EQ44L3rtLZ9gZRexyPeuyA
# DATA Ufi4MGizWx7PUw5Atxrd13JPfOruCdjWGCo1eJ0p98OJmBFJKv3cj7GRZQKar2zAGwUMNbS6PQ3QK3i3kZkUdDQaKfA2gmCX3E0P
# DATA C9u4yujtQO6yy9zDGQn0xUPkjka/S7o5Vd4BvY1Xxtck770Ado1wi/diozqPq2xuUUnALJYC1th5KnWp5JN4EI/H8YHS95bqz6vk
# DATA umi46nuSiUPs64ynbWjAMAZdfFfpId40bcJwN9B0KioMfIqyvC49b7A8P3vGsMCzAMjpk0XHU5AQ1qJYoEoRPsYgNeEhrEcmg21Y
# DATA UpvEpIFNvURMQ7q9ixPqaApmHJTqAByiYALwokchw+dR8ygbB1JITJ4my3IPVbkPEj1FZjrEwIw1pXiUzCdS7KnjSEGvSj3nlSvE
# DATA R3JUcmE67xFGtHmwyWyktXrdvHYcY5hb6VVe50TOLpSYUliTealfmV95xtf68lr6RZqVaXzn+xpeLpFGk7KwhFnAjeh838YLJve4
# DATA ZE1lnaDTsTphtJTzfSsvnWDf9+qGmX3h9Wn/jL7453f2kyIu6W2dOB4nNt/y32Y/HP09gJRH/8zcya+YcPnl0W9m/wNEydm3s28W
# DATA AZf/xgRL4Cm/9Gbf4R+GWX43+/bo7z1GX3559I/052shXKqA6UWMtfyeAv9m9mdNr2QwJt32HSiX3xz9E/32R4ewvPrztvsy0xrH
# DATA MJLYFMaiUTzd602YkSMy02p47UcTqGvIKWIzEZsOte1CphRGvYDhrTLgswWTyMwNGBSYhQGfQV3Lr7zPOy6oL4z63qdkMbIR5UiW
# DATA 6RxO9wKXjbFcWjAXB7TkeplY80ddTQV5lL0ZldXcelfVXAxv50mzJGOVhRTUGqbsNaEmMXIkyw1K69xBlrfV1qo+NY/D/EHQf5SS
# DATA msisBm8H+B+VLNi67QDHjWiUHUOeTeF1gg5GCAONGoYhGflYgKd6echzA0VBwvn50QLJ8piat9osWdacnhbR8phEOJ6lG+PPMsZr
# DATA mOVph/YXwjV7acP6xYzqGw3qJxnTL2FIl3q5JAfMgP4U289FEC6XJNWjeSh9YvZcoJZJJbmIZY7XOQNke9TGOIsUc3KXRZk3PquH
# DATA x7GAAqVvamHdnOMbcNyGGdTeJnDLjKMbUVLJMNqf7O7GVj/vgObYWAMW5YNEqIDeB0lqQsnIT5Ybdnl3KWYRDAFBE0ZDXlsytEtY
# DATA O5G8QHmGUWi8kHXbQkMq32onpDFyEJHZcNALORaBx6YJb7Drho526WiXjnZ5gbTLTYaYjaY0G9nEl23en8a6P7Nx75CXDnnpkJcO
# DATA eemQlw556ZCXDnnpkJcOeemQlw556ZCXDnnpkJcOeemQlw556ZCXDnnpkJcOeemQlw556ZCXDnnpkJcOeXllkJelSiWo1k6LvGyE
# DATA zVb3GUJeLll5Pin8slLyKrWaR/nm+eVi3y9WPb9efKdSb3j1Rr/UKHnlxhzXku5tLeIwB36z7JUoo6t+vkF/N71mLV+p5n0/X6Lw
# DATA q794t+JT2I1qv1bO+8W616h7fqmer9ItlXyZXt/Ml6r5cn2uTKphvdVZ5AOWKdr1z/xqMV8teqWG7xUnlXLDK+7XG29Vytkwau1G
# DATA p15aDKNR8aqV4mf5UrGeb1CkSpW8T3lBMaoipvlG/RiyponcAkfPb8jr2tEYs6U2F3+NI+G1uWh9qbljARVm4tupNiqVyiloeVx/
# DATA NS1PmoJFy2vVqmHZ34CWV+uEGVpeWO9Um62Ullft1mBbG1peuVVplFJaXqNe8f3wwml5XO3z6w0D9u7P+aapqHD28gsrAG0bZNhp
# DATA kuhFnJvK10X/H/5QC7953BrCcmNnFfzNiuXxFD4bsicPngyyV1mE7KXBnACypx2QK/PIzmmVoQpjp+qf7TEqsZ3GxoAZxFZsI9Bj
# DATA t1rgKq5m36X5mrOzao05cUxOGKKdg885+JyDzzn4nIPPOficg885+JyDzzn4nIPPOfjcCwSf47ThNEJe2zyUxlfWDWiMIJIcYrmh
# DATA pf2pZ+hj6A36u7e2+wt8J5XiHd2RvULBPP5EpjUfefiwc62frWRc83cKn8bRkAL4mP4DH+qmMS8/3tLHztO4FCaPka8fb722cCJd
# DATA BXANnzUp6o7ZoaBD1eAnzVZyCuHuYPWag9XuQPULcqD6pHrhT/egNfslU1faIo6on9HC3IvjDs4We+wnNMdsmSSBQNbobD/t89nP
# DATA whlF/vuctdqXHSQ/b9X25efyl+q3b3BMPvXTGv3wUATqUNpadlJVDqMx8yCkKCTxIIQQDB+tlarGJ+CV+42JLKIbmD1fnp4cz0EG
# DATA mWzNtLHznBF6pvAAx90uHNP6QLPoHiJwqWr8ivnD5ycREV+oJnIgN0itk6cjVvM0TrOa551B5QyqJWp0aYVygjVOsOa0dtRKe+1i
# DATA hGy4T9fNgCwp0a5gDYxePIn3xsGoZ4mKPzXdtHMAWNK4/JqSobFGrxNqFosxgEDOUbBYjf16MB8EI84ca8xfpnx7LqrFH7K8t/SN
# DATA VBuhkIKe7wKEi9+Arc4vGnrhY8pHLxmeu3wwixa/PUym/WAi6uWHKnkHSOiIOvGuR/1dv38RssVT1lSaaO7MlDXA51rD+b63KsrT
# DATA kPjueCJCr8c5Gv7O911Mf7wbjhOWYsJKFfPtRRaG2Ub5ICIDfjqiBhmesxp1Pe1E5yxoKs4APFhhgIjBfc4S0XOsyXRaJkFmHZP0
# DATA kNYK8gaHxvyQ3sbgKFMApK2obpaDUkV5TA7s+qOa0GGqPiUDmpw4SlZIS7UBWNS6UpYuFVSBWFzKuw+B73DoMXhl2KaC0vJTXUU9
# DATA oLzPGYWsWPXOWtIUC0+HWiuJZ0TjaasFkXwuF2YSo5rEfcYXyzggGkfjKYS8PJ1pRsdLuTdDeYFZ7A6UbupmqMfnZ/phGRRuAuIm
# DATA IAsTkKyF6aYgbgqSnYKsnFg8bS1NxetgpkUvGDFsOMAMwxbHTkKlu6elIOfEIhm1o9UhFfoolMmMpfM4sQUgMVb2D8BPmgouZF7i
# DATA UVrslJoy9V1UCvvhEqXHTdU2ObWjW2/w0mYa79ZhOjti7nJrGvU7RotPRYYdjYtuY3V41ALQa/S2rPYzsAqflIWlLCD9YwrPNldY
# DATA RaDHrBju2WRxVnav0NBtJSULAVfvNVsIYJWqzy/Lxgj1cusO07PaT70ccw+bGn5Yg8cYS81G3ce2ZawcufO30wRVHWZ4kz+tvrPd
# DATA jwYtjig+rL6POuYYm7LoztflY3rvdUnbrTlMubY1ZTXeNjUxoqwxNDOli83A0uzVGenUcg7GHTM95c0PMlFV+ZjNhzkwF++kNt2B
# DATA 7CyQie2Ub694jwYmGfPxNpkK5cjyrXsRs5o6IcOEqLWWxUswiJNJ/1DBL/ETrEQjxc5rNcLrioYTGQJDkcPELsmkFys90UCg51o8
# DATA loHiQyM1Sy2Xp8Xava2kMD1YZso6VAe1LjcDayfIwA9pTtxn3300btN0Mc1CzFGpYwCKy+7o1CwHnhLqFj5VW3SoJ7vDqwRsG/Pe
# DATA Spjtg7iFR6j3C6VOU1E8SmTRTFHAuCzOI7usVnLC/GquzS/T5CTD3ofkJ7WLvdBkFbwJfE82jwyCSzKy4H1IY2bOY5W8iIywQ+V/
# DATA UhAx6s6FEie7VcQdpjnzNGwwxi3snEdWmY7nhBlVX5tRqheTbHoLfhwx56OhVav41VQhDiiWCTtignFfrZ5q3wycCNgGF0CrVla6
# DATA eJqNn+H92ztM/YUhlgCxJ1/IuQCOcZ/H7RCSuoyu4JueapusnqBNvgMQHfo0and5SnReIFemttmXqbkJtU5lpLXyFgbJIRb3NBGO
# DATA HiGbX6SHOT/FFkmA8bJm5E+zgvmlzWvYOzEVMY2R/fCQ3QRpHevTL6mFo7y74vCj2S01QfbEpcYaMoR6eHZY6UVUtSgq1hbUgXEi
# DATA J1Z1lKwVcUGBRjiO2kvzLTsQy946eyA2VyQbbr0X611wWnmaTTC1Ow1OEVWSihKt87twHEPseXFApCyxUTgBmtdGif13AYl5sz/M
# DATA nniM9QL9689H/2X2ZPbn2beLGLH/Z/bN7Lv87E8AgB39CgCyvwAXdvQVXf/97Hv6+7f09w+z381+8I6+ltAR9LeAjj2Z/eno17Pv
# DATA jr6mf3+DN4FFRm+mMJ5QCE80mOzPsyeOJvYMUKCHsvKDfTxtpVKfUqBHYTxifiMD1nlop7YnBmInhvI5exsx0FguaSWGy3ehj06F
# DATA 1fkN1INEIiHPzuO1VLE3YS4xu3146HBitg9FdQSXTRPLFsjFYsSiobWG+7qupfqXRZbYcIJDgKaPxVcZ6cLxefLEgokgCnpBQsMp
# DATA LFiydONu1+HENi21c2eK3Qn6baw6hrIAdpgCqoMB77TnJZA+r5N4XUwlPObCsdyfWeUASXcwCHnyi7GE1xGjX4RM3/A6UThZghE7
# DATA ttKttk4ybenpMcSOTYHjiLnR/TxGd80TO/Gg/kIsilzWgH7O4/nGiyEnGs0vaTCXGmnnQbrd6uk3nYtAidlpFcew2sHRi+k5LD5k
# DATA E4oUmFjqwsIi0Zqkvw0Ge3+UCFWJkzYJkkdqrwoiEA1xcgzH+FSWbIYSA8BIhup98LoUrKmTkp2k2siw3tY2AeBTMTbawSbA2lZE
# DATA BsISu2AK3YVossweUNYAg49gB2D1KnlEgZl4RHCOc22i+tXHLm3sIZtOxpGUWTxsh+Nh4jhijiPmOGIXzBHbaKTZ8ATGhsbxpRn5
# DATA p/M9noOJ72hijibmaGKOJuZoYo4m5mhijibmaGKOJuZoYo4m5mhijibmaGKOJuZoYo4m5mhijibmaGKOJuZoYo4m5mhijibmaGKO
# DATA JnZ1aGLtammRdLUpTazbrYSNZ4gmZi87nxQj5lfLXrlZ/yxfLuZ9yp96Oe9Xa/18BVgt/zPfL+ernl8peX6x5NVL+bqHu3CH3wAG
# DATA LJt1nW6zWe8uEMYA+KoUm16J3lGpe5VmvkkXSl6jhiCrXhUYL89H2E28rtzMBlutNTqN7hIwV7logblKzaoBc/nFbH1oVeqVcEkA
# DATA 1YoVQNkiezUWq0RlGRmsVD/p81a+lMt1r0z5UKp6jTz95fuDUsWnPPKQuUXO4tUJsUuR7qxUq71qvTFHOjMPLJDOaqfglHHLMJwy
# DATA bmQWp4zqUb0ebMApC7rlDKesW+rU2zWLU9asdespp6zTaFdalZRTVmrUyrX6hXPKRuHkWEoZxhd93waYL8tRVmY3WaHBy2MY0nYW
# DATA SWAmZI05y8x0K9WfelX6U6qy0zGD5pIclRBUhDdzqqlUGcdayUx3595eqrAvkN14c7aNeJ7WILx0unKZ+K0ZwjO3aReYQ3Y5ZJdD
# DATA djlkl0N2OWSXQ3Y5ZJdDdjlkl0N2OWTXC4bsUhaHxeHqBIfJ7rvBpFfo9mOa2MDs+3gLh7Eo9T+DSXNdXePzUbgoX2maBUOVWg1b
# DATA nx9v3R7RBO8xXJRh/5By4xqCvka50p2KXBgfD+taOlfqrBWvIoGUBaSWPswVqMNZ0CBDkHLsJuBD2jigYs5gid6fo2y5Y8cnPXbs
# DATA jhs/r8eNT4PXugLHkNl9p/1d6ylbImBl4r30qPISvtZVObz8TJ3huwjgVva49TmTtuYqw2kRW5YjNT1ErnI6xYJAnlEE5JXqCmdX
# DATA r3zrDZ7gs66c1qHj6gOh0KHSm5ODsKb6HAT0RCs+wGnncG/ah3yflp0bQE407kINvzMdcwUNxgMtfa/OxPO7dQRuk20dkfHL22Z1
# DATA FDQljLKni0XSFmtxTuAn8nhzilgmWGrtc9qgZ8dtAScqWyFe3CGbbDpuGeHJF+SopxWGs6ucXbVGrM2uXE7Xxem6nNSgWoPbuhi9
# DATA l78Zxgfo/kVxoBXsicYaJDfUwOZfvpzYOdC1eAVC7QDR1zLa8DzRp6sfDKG3ECoZFuMW87Yf7e3MkYCGvA6UgnZUEKab0t8zOCRK
# DATA NHXJ0JMZRCxvWyygz6aeRbbkiHGEvZzpjyvk7MUPAaCPLdgywhZXGuy3j42vfj7tV/WFFMLVKC6Lsx1jbNexo7wmwuwpYUoT3NWp
# DATA jg0y6pi4qkdNVPX3DC5sbTz9NbGcIyip9SW0VuV0ETVyruoWJQmV6tbLstdUxVOtMdpavukl6V2ifUkBjb+K2XpdgjgbBcpiNlnt
# DATA 2xY+Uvr0CvESoNkbfcDX4XqyGzA3aNZKCR9HouLCwx16HO2C+mxKvRC0ypPp3l7IHmgAI3hlQnUQ8RgYC0CVWFUaozAHOgSgoq9p
# DATA XMJAY9+4ancQUCFTfsr+eCoa6MFAITjYM4xYKFDBOE1kJO9EXZZOmYj+ECs7e2orb2jiI3L0kCbiaCxRJ0oliVhWGZ5GRMYLRlTn
# DATA MMBtynZ6TozdzAjmzF1n7q40dxdMG2fxOot3tQl7RRQO77D6HjSLuxhkoiHLmC3nO2m+bCoFOA4HESM6cqtU994QpuDCcMPCZnvT
# DATA qAOcYTowUmjUXjtTAAh5eJs3gbPQhAWBQ3MfjeuGaap9TzzUf8CcAIxn45iGjmCix1y2wwfUwKcwoZQdEOyNQ42vXBwylf4hhdSh
# DATA odokB66qhYGTpQEhLsOeo5A14bxgggpNEb5pU9s1GTJ8zNuj8I4IUAPK9RUzApF4i/d5f5NicGp+7kgzvLCRU0Ahj8NxO8J+xwwE
# DATA VTKcC4ZF+yyhQuUlK3hvgrPF3Sh70xja1YPNxXcxwATESrjr3gkn3M9yMmDaBJM5fxsOrpnIeny4AeyTdWm8reUoTX+vE/khZm2a
# DATA vaP6fqhM5kRzT4OJ8AjWH6mg+0mO6RiJoXZqo0vMpPcQGHrKQ5hgaqMljyxjHpJasLTDTtQOpAQVPhNZuVDTLcxZ+JjGvP7hulS+
# DATA x0eKjfnF+BKdztu801MdEpmOc/Aks8L4QBc/Tx8VKScC/ESZr0Mo8SnxT4uRxknKKlUWvPth+IgpIXDLMs8Decm3qmqhFSszfBn2
# DATA nwo3BGqLcBBrR3GQ8KQ22BvGSZQskDnYEDtO5/tBTB0T52faBXGrOTEpmn3aegw6F0605eZWjQHubXZiXwAZ+l1UX70PhpprgKor
# DATA +u96mnIBlOg7GWc52iyVt9BlL4AU/U404VnZmLotCEEKFFIxa7jnFIHJC4BF3+3LO9FBcmrTxsXTrM4FgKJvUwekWzx6qY7R1+Ui
# DATA hbdo3DlndvLzPn+zuDj01CSxsTj/CgjO7PvZk6Nfzb4/+ufZN97Rl0DU0Ndv6PK3R79ZJOP8G6Nu/p2hNtm7Z39kSo5HP301++3s
# DATA m6N/UqH8V3Bx6NoPR3+PJ+hVv6Ff/kwv/KN39A8Z0o4F03FonGeALMxgNqNdK4wseH6B9MjJNlThAne52zoAlPtAWVR7ISsGP4LD
# DATA WXDCE81KZMgoD6JgCO711xNw3gmDLr/F4W8yc0xu75dNv7EK4+LQN5K0tFvkutPledj8rRg5zI081Rv3Die9wXnibniTLU17eqjx
# DATA HZ4RALnHWzFxu8PeHFti5867wSQ3bmGOyfVMe6yxU0RNh7l/6QfjgVqaSiefUSKu6IU91KKfzratzCWotKgXw7SOTBc4uBfwN+vr
# DATA 32rjI21HTwt7sz7mjnjjBu0TDNoabHOysfrF8AVfzjh9nsP0RqP05oP0xY/RUv1Mos2AfHlt4SJINSY9QkhO5hOi91+kmxjYnujF
# DATA Aw2DscpEZro0oGGwCzqcUKagGyJFohjL7Xg6FjZFOr7qhMtRdnoJ8oqD34xbo6b4mTE4MM51PXqbcTuhGzvTfqi3RPISFryKXjIK
# DATA 21GY5Ez8U3axcrT2I3G9htTZBt1wcphxBap0ME6XMdGMAm5LorIJcoAaB6hxgJrzB9QcP3BsNOfYxH69HPv7NOb3Wa1vB6NxMBoH
# DATA o3EwGgejcTAaB6NxMBoHo3EwGgejcTAaB6NxMBoHo3EwGgejcTAaB6NxMBoHo3EwGgejcTAaB6NxMBoHo3EwmqsDoylXwnLntDAa
# DATA v1t9pmA0Zrn5pCSacqnhlSvFHuNnShXPr5TfKldL2exodxvF6iL/pEIJKFfqP/dL5Xn+SaXarjSW8U+4lLLBlJtNr1Qp/We/WfJK
# DATA pSL9qXtN/zO/2vAanl8veX7Vp3eVvVKz/FnJr+X9MpUhiDmVvF+jW/L0jW6q0E0+PVD5z6UmPVryyhRCufGZDy9yxavQPeVaJl2V
# DATA sNGsFRcBMRKhPJnwed9vDPwK5QteVCsCzzOX1naz0wzay9Kq0DNUihGZH4pdUylWU3ZNpVm0KnBFvhwuqc2ddlhrd0/BjuGKbNgx
# DATA 3CYsdkylVA+q5WPZMa1up1vLsGMoPo12y2LHlGtNDkjYMdRJNIPQYsdUq61y5cLZMX1qBcfCY+A0+iK91VBeLI6LSt2iY4+deyX6
# DATA t/FT29yus/mQBnk8ksbmzfBmO9lbvCwWxnVVWLJ+ShaWh6VKryZ/MqF5yqIxQBkeRU3vnyHXSBHPpZjChGXkVeWPcY1Kshswrmx/
# DATA jm+t8agg6pRhPv1R/2oLk61XHhBX0mo2KMts1mXn2EszYmVADmrjoDYOauOgNg5q46A2DmrjoDYOauOgNg5q46A2LxjURhuEWtpn
# DATA a+eVdaMZw290r8+nLtRjOfSBS7tWT6XMqlS7tyLde+2ySbxzE+384607qZoXDqtYci5DymGl6YLpa5ZZY04+uHPD7tywdfLFnR52
# DATA p4ePOz28UmvyQk4Vv4qaC6W5NHBzsvip6k+cg146tObw5oMwfMQnHKXNnlJrLh1bzk9tLgz7SpW7JasklCFafVA5ui9Adk6fN1bg
# DATA thGVamcM7TmP5khh//ACNOfeHuJQ80R62EQpZcNe7qYC1RcgPveAXV8qjWSCqN6c6gSNHXmoX3cuQHfunhwlhg+QTDmVZAMXuJBy
# DATA Ze2593DWOjACdGh5MsLBZCHzEnuhpuPwnNXnlAfGSMenmowZZYD0cKtOiDk1SxmGLmCS6UEsifpUFF4k4CGhOndYn3ujQqqu2Rkf
# DATA 6oxOUQ1B/wDcwkHIEvK4BQtVZGj0+wXvnahrmkMOuIf+YltUKqpDRGXs9ejHcYgFq/6hPMndy0GQSHQ0UUip1XIdFJV3NDZ4c0W7
# DATA miYVWGLfVwFQ66BoSn3pwTc4VifioZNJj3ZpSFklGaBzRR/3p25yiJPvvM2AxhOWAqCRel7iZ26kuhfiOKA6xS2TVrlDxp3jZeOf
# DATA 8ZPHDjnp7PfUfncW+3NnsZ8UKfkUdYB4Md8sRK/nSL4Rsfy5gqNA9Hzo8V7eNRDJS5YPuvJyGhfBh0xFjs4bDmnLQZ2WDGltUtDT
# DATA pns4VmWqg0z8WDhFCU+V5goSuxqkFNXuRhAbXx3Lw6ABYAudhjbe9vrTQTSMpzRFNDbRkCp5DBGbUdjvQ9odY2hPKa6T/TUseO+3
# DATA RG6fDBNsuoaWUo9MUoU5YJ6NfrsdjTdhoPFdnBgdi/dgF1EQFDuqvFRrLLOLTT4+PxLyNoTDBFrqQcIS6tJCtMbzABLW43XvZze0
# DATA l3n3m9KCEjIvE16KLnjvxslE238iLsTsHx3rm8ggaV9gL0H5hvpr2AYQtqduhKo6y4bMx+R5F4mxegZnqzlbzR4ZnLP1xXW2rmZO
# DATA Pk0Jx3d5sVLXZyXAxkevLSglpPUYjrAP7TZpP6nzJsduBAZMshNNOw4L3t1UDBCncESlzaB9uAzZaRBY+oHs02TfQTdqewlN99vG
# DATA s9LirWSpZqBoLm6oAckpFsdH2vhlrQ8xGQbjseYJ8eESvAdenyVGojrjuEi7VOvcqKT8SfnJlCdL/5gCEc0VznFgR0IOR55W7qe4
# DATA 37dSsJQAaRbPuZrI55dlS4B6uXWH6Sjtp16OucNM3XdYfcaI2e/rpdEI/tBYWXPzt5PdwK0qPlh9zx6bPYzM4k+r72yxncYa2WOx
# DATA UvSd1yVVaT7IeKy9hbICbfv5MDSscRWutRktz2cw7hgnPC/4izte5aCVA3MgKd4ZbFq/LKVzFRpPOSdumwTMx1jycsQG2x2IOEZj
# DATA CJmi3qdmK+y1vNLkzInEaB4zM61BSsPYIO6E7MefwJ6F4actOEEp2c5EOCCNVGfIQkPayJ54v6ABt2D7Vzf0pXpmmxxbGtmkmKzR
# DATA EmYAvGK5mxsRPWM5Xedt2RMVT1r5TlhC91eXkK7GUkj3R+yDzZYQNWPuSMTjDuwLtDJ7ZP+IGzTwpK4rq99iB5o1EDwvqyAitRpD
# DATA fRRTDpQudjAqK+XsZWOn4OoXzN1NC+ZuMO6zqGzQH+iCuR93GcY6pFGNNVMPMMmjEXQvOzcreLf34wgzY8p749bP2a5vLpUR9S+Y
# DATA nHXULBHTwzOXhx3xSyuPtO89YXn89ery0L24lMdfk8Gy0JFN2+1pn9VksQioThKqxqEnq4qlR70UryTgPDYNGQXvLWpdhzkqQjJD
# DATA 4qgvKscD7sXiwUDkn8m4GAhLjH6KkINmvfjsBZWm6OoX071Ni+netNWa789eZRFr1ZuFw0/jw7QH02JcBe/DiKa7nSl19HuyFGXk
# DATA k/WqUGrhgalNedUOpkLHO3NZ2NG++p3YG5t2Yq9G4w7vGBjCAUSNY2g1np4oXvemg6iTx0IhS4yr8uBRJ2HDHtJCE1jmHwaaS52u
# DATA 89u8PZSw6e0oJDKe1LYJaCHDPXTmclpM0KlKK2v/yTZG2/4zVyTvb70X6w2HWoNbTH6xuHnpn6GWAc1YkB26lNXC6cUw0Z5pj1fK
# DATA Qkt6cZhBof1fs38/+nr226Nfg1UGjBl9/mr2zez3s+/p798yHu2PHsPOvp396ejXi2C0f2WM2pPZn+jZ33n0Fwc4+zZHIc7+QN8Y
# DATA fUb/+2H2jXmJTVKjm/48+wafFEft96Ci4f3y3h9mfzn6Z0dFewag3GabA295jScHGrtqyNwQLxbyao5nRrzNKoSJp1kAgIbCncAy
# DATA MtQBCJwBHegIdANFdKV6PJ7wnjE815UlLOMUgKdjLTkNyvJoCmLnO3ya7evjLuKy6WnzBXJxCDUaLYJ+vJcivniHIb98nsN9vRul
# DATA 3fQb0cTCd5wfQw2mtDq3gRoaywjO2eDwaceX1rnz094VDLjXIuMCO7po3t+jccdML3PayEpiHIZCRsKQRTLR3ak9rZjfKNL4Y6ik
# DATA hGnnxDpfObKpZDlyHLJnkQmz+pjAgIpI8BoYrCYLbLX19XK1ETPXyp4WYG199B1gzY3/5zz+awjbKYb9F2J573KG/HMf8Tca8E8w
# DATA 3l/8cC8VMZt0M8pfreZzEdy2bMJ5kOQMMdAxk+rWIULKyRnG8VReJXGdCNApGQRY+DJLb570S60wgUsrHGNpkhNNA3V6bEFFrxN1
# DATA DduNkn3oKZLJhsy2sTLXeFsNjqyQQcF+ibD9CGOTQpNxHRPuFZ8a5p1AQpuLEt5DlUyExsVLs2EyEVMB+ZJaDjcVxQz0rMmUQhgE
# DATA w2kXn8e2kaA8r/ATsE0zPszHQ4dsc8g2h2y7QGTbBqPLRhOdTUziS7TrT2PWn9Wqd+A2B25z4DYHbnPgNgduc+A2B25z4DYHbnPg
# DATA Ngduc+A2B25z4DYHbnPgNgduc+A2B25z4DYHbnPgNgduc+A2B25z4DYHbrsy4Da/Wm6Xi6cFt1W7tbD7DIHbsmvOJ6W3ka3qlSuN
# DATA z2rVfLnmNcp5v1zq0z+lkteoen6Rfil7fok+1fKlcr/W9Ko1r1n0SvXPyhW66pWrXqX0lu83P8s38uW6V/Lz1bksDZvdUqc1Bz3z
# DATA 65VaubIMetZcLLlS0asUq71qvbRfrr1FX7MvMGFlKWwlSkGpVvXqft5vDPKVuldpePVi3q/Tl4pXqXm1Bn3ZOGJ+eSFmVR+QuPpn
# DATA +TIVah55UXuXAkBs+2W6kKHF8U7O7MvCbr22AnOnKnA7GvMJu8dS6Usp+s2vM0iOVQ1q2RZggqUAYNh48nQRWevJw41Gttp3u/xd
# DATA 978sh8rir+UG1RsK44TYOG5GGhsnLdLCxoXVRqVazWLj6KZKqZbBxs2B5AQb1+w0U2xcpV2rVuspNq7Tbre6KTau2Sk3i+GFY+PQ
# DATA /o7HxpW1USAmgX5mBT8OyZzzL1Z/6lXoT5n+1Ko/tYOY48W9PaCpxCSHrcCIr/ceK3bQVzvm9jSpWizenHfmibsn19g/yPEq2YoV
# DATA MRUNwKtGn2+6VFCoWHnhlcfZYDy9nyJjkJj5EnZVaxef9nJmmXYqk0r0x69qk599RdGELKx2BmSnfdjUL5cW8HPF1Xw5k/s5OwfW
# DATA mCLHJJCtBMeRcxw5x5FzHDnHkXMcOceRcxw5x5FzHDnHkXMcuReMI6csjmwHEA0p/F3Yex9vSZujhF+T71CE4WxgE/PjrQfBGCq0
# DATA /IgnN6N5XeMLVC3ewGa6bX/nGuVGe1D4mP4b3rZOib/+QfYYHj/8bjDpFXiGvs3h/MwvVBFCerxvyaHxVPkWUlym29eoufTYijtE
# DATA 7Q5Rb3KI2j7a5M5Su7PUa/SSn+4ZazkanNNnfZectL5nzgVKHcllldXMoV45sKoEWfgsMezoA6XDLCd5Q1bZTw9PjoJDTKbl8CS0
# DATA VobWycmNNZDfENXjljCiOiBQ4dWB6dDRETjd4010j9tBMg2UbBo+rb4TXSplLW79UD6uvpc62E4cc0a/Lx+fBQXkNC9OKIJ4Z7UI
# DATA os5VEUEko2x82IEOUTDcD5JUAREnJ6l5QUG8HbPbZDoa4dwzNhrgMJo3FlnIBHgOOczOXjBqamHBo1Yd4ejwnI4Oj4ed8WHOC4Pk
# DATA kBvK2XUP59JwaRKVVv07P8VQU5OVTjVsh/EUZmRaNu1p0qOaG7JILs6gyxHqQOSq2cxJjQhYlbBLBMOAguqBe4cuIlWmVnoOfDx8
# DATA ivoBf2lLM0/OpE6dJuAZKJgPNy6Ye1TV83CrHEID3FIO5YPNOSqRUcith5uNbiAMkkHBUX+EhqN1Q3GOEIpVUAwPR2wbIsMtNQ0R
# DATA HMDaloxvUb8XT1l69Oz6rpmkXFopnbpze2fTzu3dCDtnoOExHVvKyDRBoTkfdgVO4pFuOt1oPIA46XTkqYKJxyzBxr+KeskBJWoc
# DATA t6S7G4f4yrph02GPjCqoG9gyHmcpkkzML61ErEHyhEXyYHWRmOFWyuTBOIj6opcSkFljCoW+T2CcwH6LJYc7NO2BkYeqaWiY40A1
# DATA B6VZDZiwVppJlSRSsTcRYekfitrbmQsmG/2r31bub9pWPpQ5KU1QoxFVYVMwqN2wnGnqLluEYFjzMM7TUah6jBIe7zHNB48WG3MV
# DATA MisRzXAlEj5hUWuULjynZy6KuRi/uFrHz4OciH7cebecd2sT75ZdxZx3y3m3NvZirXSCXYx3i4W3DAAv8PbiWETxtG/ryurXrvN9
# DATA 4UiDZ3vAFpxaQjfFhhG1D1lfy3ib1PIMo5mG2H/PE1W1ULrdHuwot5dumDIpRSlKqOZ505WlV4zrp8S7a8foudGLDSI2kEq8rXoQ
# DATA 8JZXvZE3HPHW64K/2kHGK0io5bEq15FRLcv6ydSNJmb6wQXXlK8IvbB7Ojc832sPVvux/EKVHQgUWBSO6e5CNXP/gi9LWVjGUSib
# DATA biiI17V84Vwva5lJKD+KAh8u0qmS3Ve26ZJekiYeiXk2ovFwIhvSr0sQZzSAxEjBYGS1N1vN8sFY3K9CjEU/sKAS3We9xqH20uZk
# DATA xsA2HHtFgr0gkl1X2BIvGCmaPRQ8A7lL62nB40LL8eBnAVlYvDINEnqVibaO8TpYU6NoKBgrhEkWsZEgxIIiK6jh0BgkHVuH0jxF
# DATA mC+AAqW9iphM98Cv5Z0C6RqmmrYOtQQl61WmspNTtlAPPbNdQO+JG7ENo/GyyOrn3vBMhxpnejrTcxPT09maz6+tudI6vIJq1Xyi
# DATA w5wuWDTD+pYZ+ibMTo4VKOTjUJYJE22Fpg+x7BJ3vldP3frqS77y33JO59bL1IPONyx9LBDhmiNcDTnhZ51ZlAtBn7/Ni3DPH9eT
# DATA ZtqOMVmQdx0O22J+G/2rW+8vnPbjHXxUiAvi5tZT/IXTsoGweHpsRdtjc3Dwg+CQpy/QczaG2R1espPJ0dAsCsKfuEchjQ5leVHm
# DATA TqARjoJ9nrsUvHu8nDXRFpS6R9lnqJVwGYszjg2e+bWuAOvhZKVpWsdGlWC+Mr3+eNRHqEn0GFvXZRlSqvelwz0u3XhKMWVUofbD
# DATA /t6UugsbVvZvR18f/YqxZCCIfcuf/wR0GWPDfgeiGH45+nqRUva/mx+/mn03+xYosr/whd8dfT37Ey7lvNkfZk8YRfYrfMcN/Lqj
# DATA f6Q/AJH9ll4HkNm39PMTRpl9RwF8j9+OvqRgvgOs7OhLj8J4Qhf+EReBRnPssmfCOkTaeOoFfwjLlevaewNE0mD8CKt8wTDMwe1B
# DATA s9Ixzx1HgUx/MMjQDBVHpXkNCXoZ3nTIgbE2+TTqMxuVWnTAuzlpYhlMBJIaYqs+dWZrqWUCkw5loHTQMttWtDqMy0aXzZXKxZHL
# DATA OpGcw0zMna+pK1xRF+hlGPfMnVTppCaOzxlexvP8KOENCGgOvDNMR9URzDYrtXOnmOnOphvxc0FfnEpJuxd2prJNpC/seEh+MMiZ
# DATA ezGP1V49v5ofREPY2kGfKjf2kdzUnl5GZ4gVNg4pYAEpREN0wWIGKstI2mTf4Js3rZqrTZxsU3ta+LK1kXf0MmcBnJsFoLllJx/4
# DATA XwgH0WUO+uc95m805J9wxL/wAV/qYybxNr3sSjSfi+CWZVLshTJHT8QjxRRuL+5m9+1xNkx6FMs9XjdBo4uwT9NYRow4GgQjTri8
# DATA Fn2UnBug2gnqEpZaNDJJ9mvyiCv13jPibMmG2DLOOVUpPMqOKV4nAz6AIOIuO9CGARVBglh6HRz4wcsfDeMDOR3RUZtLgY0ahVzU
# DATA vXg6BvuLGVRRK+ojq2DdMWiFxiPGTcFYEA0ExnOZMwQK5DSMl8OnHMfMccwcx+wCOWYbjjQbTXk2sI8vz8Q/jYV/RgPfgcwcyMyB
# DATA zBzIzIHMHMjMgcwcyMyBzBzIzIHMHMjMgcwcyMyBzBzIzIHMHMjMgcwcyMyBzBzIzIHMHMjMgcwcyMyBzBzI7MqAzEqNSrVeOi3I
# DATA rNsNusVnCGSWWXE+KcesRnlSrPRqtcZ+uVl5qzaPICuFtXZ3MSeLPmVlpVdt1PlzGZAx9blCGcufGw3PpxwuV4oDv1HM07/qs68/
# DATA z0G9KOc73dIyqFepsRCFUpWiUCx95teLnu8DweaV/OLEh9u4cRw+rF4N6u2lb6rWFnBofr0KLplXLuWbFc+vVQBB86uUcX6ZyW+V
# DATA 5jGva5drreW0Mguilsd0IIBAv9Ror7kEZEZxSUFmFCkDMhMcW9oCKuVuvbRx/taWvKpUrKevKvv+Bb6qLEQ2eVWpVr/AV1VLdqoa
# DATA xQt8VY1RdDpV5XPOwBNB5bhL01A56R0tqFylVCs3Olmo3DxCbilULvTDeqeaQuWqnVrYKBuoXLvWDtsWVK5M723ULhwqJ7sL87LM
# DATA oIe5Ms8gPL06ZWyXhph/9jPzULg3Q+rMoyC3SH+rLKO/wf9Z3z/I1cT/qUIeBJtB3gr1dW5NPT1LA51fILHNe10+C55NVTKZcFjc
# DATA YoXr6yetBnVgnazT62R2mMfuWixVrQbDWVm1xp5biHN2WnSB1qFjzDnGnGPMOcacY8w5xpxjzDnGnGPMOcacY8w5xtwLxphDXYgm
# DATA NMMfB9Bipwp202Dndm99buYko2SX64n0Unx+GVc/sVq+NPzdW6bZR93tH/GjquHufK64dFq5CGKocuaLEUcj7qrFuLz5hby6M5W1
# DATA 5107oJ8J7g6XUgQec+lkSce+N+/v/MyvXvOriI4O7ZYE0JrSfBGFamLGcrOsQDsMw04C3p1+BpA8kSFIjPZSNzyQDmQkp/JE7Isu
# DATA 8QnGTHKQ0TjFuKvN+jFeLFkli0/bPKHbKcjiw/Z2kNvPRVQIwTVlaO/v/Gw7oqZRfKVWvOHv5IrY9MWtHutPu4PdW9uDW7t+pVJ8
# DATA 5eOt96hK8hFLDhUZpAwfzqduP6Y56+B6rbjz01Jlh2ZgHdaz2i7lPt4q4m5+TD8z+CnduHjTzbTmSJajBmwnHGtVdeA82uX4bSP1
# DATA jBr8jy//BRmb3MSVa7vLCnM7ejlbiK/41RtFnZsc6s0vdgqfxtGQnmVwoURafby25JXdaBglPSWK6ld1YeK0rDhcBID4wRAqE4ID
# DATA wPMMPdyeqzB5XSt27GpBjYfrkcmWHYrkTS5wKom8nlXQ86+sMxm55aHxpOF8jnGQjCF16FgrZ2hxCx2yZivqSmfmXRS4Pg9dmDxG
# DATA P2PFUcK+r8PUD9GAi7AMplEfRHNKEU4pYr1ShHVM0elFOL2IE+tFrNQpvRAdibvTSdoAeNeW1vSUkd2ISlxFGaPL0LEXY0Vk3Mdi
# DATA xcwp1+NSqluv7zedl7lghN6LzRtqwVwJ16/Qo1cDLivST3CynHlIRth7W428xynpm2BMlNIrqZJ+pbhMSr9sS+nXS0VbS9+vrpbS
# DATA twwaRJ8jThMTmlVxtcrK6WdutvLNDmJBLZ9jdqtc1PbHal39CsezUj3+zhqHWVsS5oL2vj7ASOnmg4i3lFEszCC0HLpVflE5kzKh
# DATA MGngNGXLTTs+5jMhU07vpuMZD4UyAbllXZ4rkPN57T2Mm9zi7bemVy/mpXLw0aOBdkzdRObN2Z9SvGdaLivpCNKTKUzAs4tEeAf+
# DATA PZG6UcaKtuRt5QyjMdOhCZ1l92c6eTaDIPyRuUUJ8FIVZu0ZSM6wngbDDVjMQTMIVmnQZEVnbCrYIv9rOSdMMjAzf8BIqFco2Lel
# DATA hyAbAnYs3+DZF7fIWhhuXuLmJcfMSzL2p5uauKnJ8TOOpypxhzEeFVxHApnTT1Xu3jATEQEesOaTaWtUekHCIlcQnGLNMSNClRPl
# DATA tEEgjksjhKbFGuYnF3PoBWyzsbHfwqO1DTDha34ownOhEGbhKkX7psRQhU7MlIYZXZQ9yWdTRHOPf5smhzTmDpnpRQmUziKnIEQy
# DATA PdIDLQPpubtIHulAR714Eu+NgxEP1aMQhrSS943GLD0mScwOe5OAscrvxmNR1lVj3TzcVBDJluUnqRVzxMKhcUeGvu1AYZCxTVB1
# DATA bOK7x+rUAVDk0Ie7Lfw0wUr0AhsvCg85CAMstQbf3rrYRx226tZGft54lBQYpIBAhBNDEIaK/8SAntssCKfwF1qTOFXWE5ZtVntP
# DATA FUsLXbbwCaxeO5D6uyZNt7HDfhiD3DqfLDETstzYBVVFU5HJLLwL9756M/KVzLYeCL4K2SBZwD8A2IvIYy25zbJtMGpyqERDSQqY
# DATA d/DextNE5YcKOKJ8uL0fRx2WpGaVNgAUJEtpgIqZGDuA1NqIT7rx7pTlU3qO9d8ITUQ5wGVSpuOMBfWMcHXclVkYdOgGg7gjjRuF
# DATA x5dNWXn68Fzc7cKnrstOa1hLGea80bRFFor1HOvPcSMMOrCAvDHXYamsNHYxvJhf6YHEToMOWdoJtcl1SbwPNLiCe00wiFhJBKFM
# DATA Xkg9QwRtL+ruKK0jer477fcPFW9FxZTdOAlXVEn3IEMqZGVB6RMOerFSR6QOEjtBqYjHPbRDKTD08fOIWjFMnz972tHCnC29sRq0
# DATA M52fa9P5pKywp6wObe/5Xw8Le4CRQMMu2aiS+r6eFnZ11KSfCUnV4wgS6b5/zfI6T6hYViH7vJli84rjS5Fiyv3Gat4oVN6FRkaQ
# DATA 1IhEzJq4b7tDw5HuxG69x9olwhWjqQrrE8ukid5Hv+OeN6LUckbvAcnsIexyoZFRvUnvlZkJbFrZnR7DwosgRXaobroe91c1T7GX
# DATA Yeei+vLUIljmYFyLCYEr1pCcF/THYYGxDPFojBqdhKaZiYJzYKarss2GDPsB7iI7N+NtJZsbosW2Fjpb2jyFlJyasii5NnAX1tkW
# DATA bL3nzcpLsWYHYUuJX9tUs/9t9s3s3/NHfz/7gSlj386+n/2O6WL06ejvjr6cPbEJY0df48oi4Oz/xuXZb+nhbxhR9o1HX57QxW/p
# DATA 8vcgk81+6/E9f2DG2T/JfUe/USCzJyCp0Qu+pn9/o0BmHJ8niNPRP4CBxryz381+oB/o/j86ttmzYstKI0fD0+LrvGRlyJtYB6I5
# DATA nKiL8+QtpuAmaPWII7XyD6CyyAx58R7F++zlCcapV8kiIaJ5rEWZvTUfDYczs23atKO4bJrZkoK5OKKZ+FSShZer6/O3yw4Cc/e9
# DATA MKERqC0DNhfSOaPNxL0kev5wrcjCH1MLHNhso8I7d67Zbc/SO09nBqYG8KIxhHSmfaZwtA7xN05TKPccqCcSQbFz7tz9gO4XTfOc
# DATA 5lTo/S4GYsL2zz7gxR5d7C/wzDasmattnMVm97ToZhsmxXHOnDVwWmtAY81OZwS8EE6tSzQALmL832j4P9nof4mDv9TPhZywUGdP
# DATA pQVdBNlsIZFMN6OsShajBcaZLCt7VD1RU28I6CnnvfXgwd37OXWwVK0Mc8nwntEx2Q+8ssPJwAgNp0RKUxqrstSeB52neszdFG9m
# DATA qoJHeQ1lsKwBgJRFbWDOUiMgCzgbjcMOfCNZo8A2BnLcTNFZeDAwhm1lHrBVAA6VmIeCnOL4J/SalG7GTpXkMOGjlOqeluObOb6Z
# DATA 45tdKN9ss7Fmo4nPiQzky7X4T2Pwn5u977BnDnvmsGcOe+awZw575rBnDnvmsGcOe+awZw575rBnDnvmsGcOe+awZw575rBnDnvm
# DATA sGcOe+awZw575rBnDnvmsGcOe3Z1sGfNSrNWOy32rNytd1vPEPZsYf15I/QZZ67KPKaECW2rUsocFvNrpWyul4XlJNneyGRcpxFW
# DATA w+4cvqncqFYF1TWPb6pIFlvxkHdLPIR9lcajPH9orZRGozKPrVvGC6tZvDC/2TAMqgwh7SeVTsOvlxdrTqNCVafRkzpnJS+otZrt
# DATA YCk/bV3ySkJKu6DklSya18bJo4fOLXllYXxdUPLK6ukTJY8eOlPyyqXSlWgk5XLj4hpJueafoZGUG8UzNxI7eefeSDLJO3EjQfLO
# DATA 2kjs5J17I8kk78SNBMk7ayOp+o0r0Uiq5crFNRKKxRkaSbVeO3MjsZN37o0kk7wTNxIk76yNxE7euTeSTPJO3EiQvNM1EhvYWmx4
# DATA lWp1v1LrlZuV/XylNsj7zZpXqe2XjwOorm4Ep6FhsqVraJhsNFs0zHKrVmpUT0PDLIZB17domOVa2KgYGmar3e502hYN06/KzxdL
# DATA w1SbeWV2Zzl71LKb4WPyhJ1MdNup1uQ19iXbJjKhYv66eM/8VoXFJbMGL5kVGtgqI4tmmVDVgvnakGu8epZ9TM8Cl282TO+m2eTe
# DATA OBhk1uiOS656Zsny/OINeqV+Ic8X7069iKt2SMqLfCkicQUsBIKlhkXUp6p22eWCZrMJD8zJ4J3sMVqSKnYbLvieF7cLreR+Olqn
# DATA o3U6WqejdTpap6N1Olqno3U6WqejdTpap6N1OlrnOdA6F9Gce1FLARSxOgfTU8ExNYOKrlz3i5VGtV67mZmzqMf48DAe04hDMsyn
# DATA I1y55uPJUuWmYmO+ro6xQz9gOOn1Dw3nihGJFBOqV29gf/92ibGIb0avClLxHZwzl1PKo/408SDY7KkX8bMqSquev+2Vqj81b0uF
# DATA dmReSnmwHzKqc5vi8DOs8e8sC8lmGVrnTJ0gjBOEyQjCLB46duowTh3m9OowK5WUL1I1RnfWkIOQ9oLiYiUHbLThnTeWhMzV0TG7
# DATA DKChDJUM+pCBjFU4+OoxIEH9ZKabTzLINrgRloIEfYsjyDcV9Z0GJ7iaJmiGc7AE1WeEzYIlIwyKOgne9t9Erx4HRLSCM0mxr5nU
# DATA VI9PS+kEyRBrAz0AvKJiEmy/e3x89XMmsuaCFdPNMn3DmGo7iNsphBIhOZLaLdR1jaLwuOqSBpKCJ9NLJur142JeWxPrlZA/0wXo
# DATA KROPh6qQn3no3zLSn7EQQ9P7oWeiOiYsD24eHSOvA9uAizQY8ByAl2dYEEbNNds0qWK1aIaaYG8kTW9y3kGPKh8Zh+O90ApN5W63
# DATA S31tazqGbwPP0eRqHEKhKZpogR/lr5aZR8Ky3KzERFXqUAxk1sG061nBuxMP2C1GXV9OifUMO0b/KRVdUpO5jjwRjJUuUmrLpJDZ
# DATA AcVrOmbfqhIf2oAa+LwpxTjmiZsIrJgIOJv/hbD5T0o6uSpKkfZOifXIkzcjHjFFLZHXoyESN2TVHmpbg3At++TpyUs+W+pqx6lL
# DATA z+3xuAjwyaKA5nnDT5bpkC4FoGTKTm+JkYq8DPD3Bux5bSIsvYNVPdfe8aqY1sbQOKHctyL/Ma4yYsFBgERE4zOYSJkrc3MTHOb9
# DATA dNqt8YpvPXj3nZx35/79nBqHpb3wsKC03AGxlHmRCC2OoBIaaCVVVmqkUjCyn1GSzhs02I4beDTBsL2GqHhfOgPZ8LYeFnnbioSq
# DATA xDpFt6EEOlTyqBw7ThAlrBOC5hcO21AEHYYUP6XHmqPaS9W1p5fZRJ41q8q6Fs2Z7UCOiboWnBVrWkdbwRTZ4FYHDEPxZwiMFGa/
# DATA aN+zAT0+VJKYKpYF767m1CDmvDqmO7LA6wZRfzpeR7O8J8Fg4WoVz/IFssDt/trZ4M4GX2qDq0riPPHOE5+x7lYa71dHv53rNEbq
# DATA FOcceOIpNB548dVECTbuxTxIZsXHtQt9nn42HQEnWPB+jj3ihwbRQnd0pm2IyAwwFhtpY+NvZ6Ix2zsbC7mnugXSPPH11sva8LuP
# DATA Y97csKFfkSgAtsw4VF/w8nVjJU6k956M8VGEufGqtjjryd4YxzQGU8PuLb3hAxnTu6A2r7jlQ5hsSKVocbPYNG69jnde1++XwWg+
# DATA GspQVQacsXj4TZ1br6nNiVyDcx6GlS71/TGVGWM/qapNOnynGiNyngzGOS21Dc4dMMVJT8LtqGitiMe7wZDqVMe2BU1kbqcS+HO/
# DATA SxRs083YX1Si4xDi3bx4oC2v4yPy82g8mUJRnaXErTioAmYzj2srS8pznzKO+yYy749YUcXcQJU8nLBK+ogHT8qgfl9X9cSKz3VV
# DATA UNdVpVvBpV+P/b6v7bw078XkCzoDGvT1LCdl+2glcUVqT3rxtN/hdinm7BCWHzaeY2ol6upSwAWP7UuygPvx4YCDIPscPOsA4vCW
# DATA DD1Y9J/GLR44lcT8dMgsRBXSOiD4MD5QeuXadA4mPR39D8csZ0/13mNxE3F283qL9huz05mscQom0N5m9FLU2fE9+IEZqamNCyQU
# DATA IIv6dp4YgVQ/hIOdhvNwqO/tKNZjuja4LjHviitapScQ8Xz41Y17X3nWETG9npFyFXphf6T6M1nwtPoilsGngTLOQBVGYfAIJSw9
# DATA Juoe1iw74QAvsGdYCqxAoch8kLHwaAX21EzZMTb43Kx/on5Ggw0Z4s+Xbf/FF5988fFw66W/et7/o6wP+w/RYUTDKaCqo8NzfwfW
# DATA LmuVyl+pdeO5f/1itVr6q2L6318Vfb9erP2VV7yMDJiizdHr/+rF/O/HP/7xvakQItrUgUQdHmdQKbYS3oucZ+xHWkG8O++8Tb0G
# DATA L3NS+477HV7CpwcKFNZLIpVCtu0eH7bR3z8l+1B/jpOXePRCp9+PWp66fJe+6lvG5sFk2lL+GX0FR7IwHOjvUzJdXnrpw3u37959
# DATA /R42UG9tbb3EZ2xeUhssu7Kvmp1N2zSZ7IQ3usnWDu9mxMmQLTD4rlOveB1U3+vtfkQzmK2bL8lW625SQD7AzXf/cNjexkM5b4vm
# DATA 640tawfqFjuF8gg9n+bW1s6O9i8VwsfRZNvfufnS/L7PbNT4HNlD9RC9gXrHgyG/OQ0obCO3ct5HKjLL3/1J7iXP8z6fyCmSGz5v
# DATA d8gNgsevTrvY++jXyo1K7hFZmfejvWHQv7F1/+03/+btd97ZyiWTThTf+GiLrtPwsJXbGkUj/KO+f/LFjsoetTE1HI9p6PnlL/VG
# DATA 1YQDtC/wYrlsfF2dJbKHeDdzWks/38FYMInVsQqV/zoa/OArXFCH/BIcjMLrfySHhwpRcj/ohm+TXbSHQwq4vYD8uoOV7B3cOXfN
# DATA e9krLrt8i0/bLE2DvqLiegBDZlvFd/6NdH96ams+KO+Ll1CJX3qJptBwUz5kutF2NExGNAo/lELnyf/ODRQxsoBX0HEJNgB/KLA1
# DATA kWAKtb2V39rBD/1wuC0PUkKqfgnX8OQ4LGA/AW8j3h5vfXQ7/z8H+V8U882Hhes3/lP+k2tb2Rfiv3GAqdzPkbDXUfzbW28P93Ha
# DATA x+pJ+JmtHX5GDcS73NIzidnRiZBbuLJsU82fPMRJXYppxfuZhw296p/1ceBwvfBxm2zdRCaSKgawN8cd9Abojwq8+2FbvRNV5yH2
# DATA V2/v7GTyNKGYToJhG1WRH895OD1gslNd3aFq5/kb5Y6a6iqMaThWsdPXd3U8Pyp+Ij/oG7HnW27iQ4lbb3eoWLbU4+FwPxrHw4Ha
# DATA G27fR9O5brRH937+xY5ceX24L0eC7KTOV4Ig36Ua8MnntcoXdLOJxY6uNFbWWC+fyx7rlx3VeM6SSTgNLQdc+Csm69JpREM7B9JX
# DATA LBYj35/D0VuO5BbZeXhaguEL4/kLj4vFuUu7W2rPilxL37c8WR8Mk+kIwxXNLqxoqkThPz7t+ZBSJj0F7xjcptfkPH9nPjHLW+vD
# DATA T6xm+8nP6EmcWj0uZjrD7epDz1kx4ywv0PAYDjvqAKppr9PBNgoZtxRoskHdG5/zQ9ljHYKyh59GyZeqtQ2a7+tWNJY14Z9gbQmO
# DATA DW+gOF6vxe1HOF2Df6jy0YPjQ54+5WS+3Ob6iJMMKDh0ygLTI9O/oILEDizqexUtD7YM5rRM71OLRDeFfgaXlJ75wwfNkqGYLia9
# DATA APuvpLma3m+XIjsM+aI4spTpUngQwnYJxoevsbBgPD5kYbvo8e4WvXgYtKc4UG5GcnTeNFXt6JvTDKRSe6isGO5VzS073nVvy65p
# DATA 5hHtM4/RncRJAYSwbR1ODlfef/jhvfffe+dvvV/Ktzv3Xr/9QH95/X+6807OK8ZAepgwOXX0c7fDoaWvoO7pQCJPzS0MBtnaKNfU
# DATA QIl2WPiUCm5bVZlr3DTTl0zshHNGK57armUlFqjAtj/K3Ib/tjpcS9BdylP4lBf3Lj6aXC+kub6Lw16wLgv4q0IDUi98nFsMOp9X
# DATA VYJD1/3VDTxtvvHbjDktL6dpdr4zjke7t2FxLQs30Us0ZJ/uDmN6z0EeM98IIJlEQqGSy6PktrhHMwW5szRAxJKqCJ7UNq8ORbca
# DATA fIeZogd8/IwvysDOBvtJDs6CyXQcPpQtlLsPxlN18Fp/FOtzt1zMybopX9/JFqTVYlShaiMKfqrRdvb2zYYrHeZcD7iyhW7WTbIl
# DATA 5kXsE5vYvaTYF8qin6+PVvVjo0wyPZhMgnbPjusni6W27L9N89xfm+nqZF7WwN48vz/ufO7nqmIZsA0Nu3M42VbflJ184wR5a00y
# DATA JVIL2ctyAOlLzK9dbPnoz3UPFG2TsYvRWFNE44GUDw1j7TBbPJ5k06719Guv//y9D95559iSoydplrTsybS8qrq43oCAw46aAWAk
# DATA 2lbVmCdF6Ln1DLtwe7zHXv27/IsqOrkNZ/keBup3mgPkldFNadJ7L6yKseoZNuGXPkG3wRZTD/I/eDRRkch02HxuYzudzOC+gopP
# DATA zpNvPMFQ1uxjYDi91/kfCLGagH6iRvzrr73q8bQzYTSo6mpth3XBex+DduAxusfD7qUhvJRtj8anYERGzZwhcp+d+69jFrb1Xox9
# DATA 3GmNbBsfeouvd6PxIOxsoYyooj18CHPgIdlvu97Ww4cosYcPtyTSUnxX1JU4xin2QXgRbr/N/H+leqno+3P+P/q76vx/l/HfT350
# DATA fZqMr7ei4XUyHbzR4aQXD8sv/fjHP2bhDuHVYvFFFsawxoAVXyxXxKNQQ2/1Bq572ozyeLbV71O3sMYriGWKWkV/w54m/bkXJPAN
# DATA 6q8R9MHGlhPw9P5EWUE0X3vTSdQ333gOYb4l/dVeSMoP45AMxrY/ct4/OemNBYZnLlB7yzgvOfbTcZ8iL52oTgJd43kg9TG8juLJ
# DATA RH4q2S6jZzqQqhGC8vu23dfBuqbpj9c65CIyBcNGO1ZUxuGnoVoKRN7IBDThctPv/WC0Nw464c8hfKBfvBgXM0RRNsnIhQ1l2zRN
# DATA SlLPkfS0SxKib1OPsowPilQ/J4O/5bjhCQ/fYTlveBKKDaJbvKFqa0eHJ5OMEbtNlQcAG352ZSYj75jgYMxEz6U4aD3TlZ8KUfIw
# DATA ORxgv8y2ZVdyMrdm/+fsG2/2h9mT2V9m3x59dfTPs9/S529mf/aO/o4+/HH2J+/oH2bfHH1J1/7gHX01+3b2Z7rlh9mf6Hb88NXs
# DATA u6Ovj/4r/cRP/wlfb3iYR8Cylxio4VFFR849FgYw6rflS6JsQJ7PPoxty4+XTne1v6S7yicSkukh+dyZDkaJ/i0cYp3zYZC0o0js
# DATA E2w5w1i7W9KTNfHJdHI8OWZ1JzXhHTxC9zEys9xCOs0l04Jiv5tJ0RL7YW6KiZfQ1BLRyhY4luYPMIPc5dnjqqknQmr3qAZsq0ko
# DATA ojmMt3ekWuysnqciF5f+3O1PoUSz8BpsU55/S3pXjOUFBpFp0SopZ9vnQ/dwhv6IjAuaoWVTYqb8D7sda0afyU81rb/3mj2tf+3t
# DATA e6/fefD+vb/NRnlhmp1Jh/227HNLbXD1LGPilzy78IwkFi2vwBU44UzZWSi76ZDbIP+oGrisLSsHlXGLwzulFNnggiqvcHhvv3Ij
# DATA dZ59kvmW/+TzYq7mf2H9vvPKx4Wda+rCJ5+XcrUy5kH2q61u4b/PvqPm/z+okf8KHcTvqcX/mbqA773Zv3NPMPsLdQk/0I8/0I3o
# DATA DZ7k6Bpd+ZKuPfFm3+KOr+nzt8aNzV2hOAr7kEPZ1plAA5XZEfkQw4duvXCZWVmppnRzvksV8Edb2DGa3Lh+HX2PylcTAJr69WAU
# DATA Xad3bX2yPJ+L1eJCNvyvs9+j66Ne7gk6P+oQJXmUUsoT7jIp/d/iN3SI/8iZ8WfkF32dfT/7nrrEb4yvm6ap7AfOeEtzWxl/tu+9
# DATA vKt80Hz7zv/P3rs3t3Vc+aLnb36KbSd3NiAB4FOyDAV2KIm2OdaDl6TsyVAMCiQ2ScQggGADkjg0ppx4Msm5cSWVqdStW1M1Myd1
# DATA 7wdQFGuiOLbzFayvcD7J7fXo7tWPDYCKnTn3zuScsYi9e/dz9erV6/Fb8Htl1vpAb57D6jyHhqH9p9DNJ/N237J4Ogte/PLFj4Gt
# DATA m8VjHYHQYKP2hTTY2FGp3xshRg/+G1zO1TjpBROBY/Exa+jtHqfKvWv1fVmdnq0zusBLXW1sKV96If8grvYa68ffknvfX9y/XC6p
# DATA zbho916t+fdV9fRSefHNlJW9gXqcKgQ3vh6AOh2jMlnN7nlag4t9rZZOyAPYvsJP9lb2NSWpWSvPGLo/3rqztYl4MPKjamknwe9g
# DATA M7/41VefVywH0Lsdd/4TVfgJVKSKKc7w1VPgAcwfVOV6rv/44hNFYV8CeQLlqt+/FLNKQIaxnUxjXd6HnazHLacQvuz0mFCnT8KM
# DATA vYAT8ke1tdSSJzio37Owo3r84hMl5cgesyKKDQ2AbCi5Hb2NsTka1sU43YW2vlnW6cPloQDXJRXgDE6MpeEX2rNUEdiMSJi8AvCV
# DATA YbBAy4os4TmaP1Qx/LfRCDn0kX7JhfPwUPoNDePFx5FV++LFx2pOkIzhWPoUaesT2rfx8wtPp+vOO0XGasKe0URC1QHJvvgkoRLw
# DATA 0FACLzd2O7ba6pZaGvU/yHru+hYbsBW7eFCb/ltxBVmlL9JTzz8Gzq5Gtr61WbWbcQ6C4BGV0vWtrebWve3dxurS8tKD3vbGnbvr
# DATA 76+/t9HcWr+7cbt5f/t2g9PYoHT8qPUwq68C7kMvdXZhar9UnWnu3nt34y4aK3AQJIpv3t3d2L67frv51+/vNnc2bm5v7GIRvv/W
# DATA sGjzJHtcWgXp3a3/QW93+/7ObnNr+97ffK+x/KB3Z337b2+s323e3nh7/eb3mrc3777b3Li7fuP2xq0GYs2ioYZWC26uvhQWWyHU
# DATA 1bMGGe43DG2rBTQ8vEFlyFKF+nX1ypXVK8ES/RvxTstsiDRf/JwoTFGwqgte0vfuotgGdO/JIRjVefOMgiXCPUNMICyuTJEGFUXB
# DATA gai6DELCZ4pwvlD9fgY85/MXv2RhkN880bqWiODH/RUmvpK10NddUeN8EhrLTeFpLgK4Gnv7jnwOpu+42RtN2IcGnm6aIdt2b099
# DATA tY9gdvhdIcvXbq1NNraVhG1tkGXDXN1xHmbDYUfd6dPU6kIIRRJVH9py2wfP4s4hBRYgfoXxmdU8NDnIwIGYtCAopIA6uOHPGji9
# DATA hjN3l9q5A1Y0I5BSBXAiq29S98bD/UbtmvnxSlg2OLl+j0xWnUuKchTPeUYk/6uvfo2cFR4BrwVW/CmoItRWUAIIVFrVpV/8wmHV
# DATA znGMi0B9wKc8f3k4DzzinWwEJvQ8Mhk50RJTIm8mXWF4LicoNH6Bcs0foHMgPXiHyhc8IPhH/WY/ABAzYR+pDa/kC3XAwUeqOjit
# DATA YMKe2SWJzzu7dRT3bZ6Z56PgM9WXX9C5wZ0IhkUnsL8ALIrrTpSBcpaDi1oPNF4dQN01BRUfCy7xhqgbRqNYivONvfTW+u76jfWd
# DATA DTiN0v1yTX8rjTKld7Mz1NlVkkD76LVnrKu84vpV9KBVawVk+kdcOWDdyAyfkQACMho8tLI0LaiSLBXr/H3idNzKVtwP/ae5LpuL
# DATA B94iBYMEXgLrjzzF2abwxPhd4Yp4uwAfcxX0BAJxMrkbtsmdRJXr5DghoJ3zvBrI5mSN0trYDJa2rLitu2p4YvvCWEihpKRptOzD
# DATA qEqi/Px7tlzrEJJnYGDF6S3cMYVDQuNht4PwP2r28U+9NBSABU+ww7r31LN1+kgfTGVPjYmfkRpzEmsMjJugiiv504Y+XWm51qUr
# DATA Ntz/dH/cQ4vtENRvcrgQ/cM0AboqMRz1HAeTbm6tUwVwEX272z9odTe3Hl7VD71eq8EZGlaf6xlj6d481l0KJ54pHKDKOaCXlYyQ
# DATA lKBcxunQ5CUVy3iBgSK1cU8J3aVLuiKyDYCPFxxpvH9QYYzFJe/imlCRUKwMsrs4flghk/wRKcbUPeEzVJo/jx4P+IJOgetajnqK
# DATA LPYTvN5JDpGQfuKZ0KqJA8HZ9npGYocEz8DLn9DQQTUVvwL5teh0KOBu4hzQ3ZKclrv90ozW7awqRwXMtD2Du6A4uGrJV7+mk/cp
# DATA dv1n+OIPPNbf86r+AVcC7y834YZhxnV3Y/f9e9vvevJSbIp1uo4+j5d/5+hcWeLiZfCdJcHxkETopjzxPMGeheIcj6ugJSuzhAYT
# DATA iMgqB1+QgF74EfrH1hcCr6HzicO9jVYwImqHXq1YmlhfyAd47f8pwXs4XU+fGUOudP10VDbmFoWS1Ed4532evLvxvcZ767fvb2g9
# DATA iXrgeergTcDkv5aXAtJXQgw95teFi0HU2UjVMGUY0Z5/gUa2T1HY+pK0Ej/Ci7q4XLFulrQ5cPH6QzrHpQRdXfVoiN05bmPufcX2
# DATA dOoEe9dU9ef/wdc+1JbS1Ir1wqfeANTXPzEXb+1Rr3omDac6psIaVBem+kU73tt8+XZd28VNFoRcmMbfI4v7qdYRBXyM+DGM6Usa
# DATA uhrULyO3WrttwVLWzE9aK1euytG0O8cQzdjQHgI1LlK2XrbCLoyWsHR4ELcDwiY7PBn3PoBNhmJ0t3V60G7VtUUPczGIuINyJTlI
# DATA fX069ahGMcolrM8ZF78/yR7TX8ZWQ5GoTRiIOlKt5y5f3vv9UejVy1azLiUrIZY3ILkVdbbg1AwjAXswntEDMFnDB+onnGADa0nc
# DATA eWddzdzO/Ts7luuClnHgWLnniBAhDRrVXLadwW7OpQBBorFGcrSeIKE/pT1KBKU2gjmsyRQLw12U44BoCPIhdsinfDlNkvQy9fAy
# DATA Ovx7vdRr8hDRCJq0NHbeK3SK9MDYnVJ03OxlQgdxLUiZ+8Ww/whFwaDv0ouhTGoTdISWUnehqUStQ6t6hL6v5SQpeatTBve9/qNi
# DATA Q4k2A6AYD92OSjSFK6eZ1JdChsHjgtXGL34CJ8jHimt9LtgtJmVs4AwuxuwQaAWOkaJ+wWStngbMAghc2zmiY/lnv5csoVEvQdE/
# DATA jQqL1CtidDiNKGDrsWmuwKBX6ry33uI1isOugdsFewmPMv+hdvXOzROWbZyCRloxJItqJ6JaKXVQP7CLqVaAocuHNrJ2nUrQ+QBU
# DATA Wv6Ovt/7oAfR+gb2lb9IveAiHvd3Gj6JCfJCVbteDHcF4JFeATrLfaUJTpo+6Wh/hfNYjk8Pjoxj9OETvBuKoRQP/y7CncAr7gDN
# DATA Q+outz4fUp0cvgq5I4alDjHMDnJvQGvAeBqsaE8vLyLMpfvlcrxKMVyPQsr2vhb9Eo8CrSiAHuzJkBGeNqCzo47q2RBdeLnqfYr+
# DATA hFaR7Wt3DRs8x13iMXC3nJUw3xRR5ZRvBUvsdY5IJBATMc+X/myAjmOPs4ikZIjDtDR4CaFG9ijpCI2eyuMYsna673BX/QHRERAH
# DATA qoK2+5Q/0Jch3GFjHC+SQHXIH3i0O9+G+n/4QGWW/A+Kc/1OCcXqqvziHy0XI1WlYuZ4V1bSmbqOgmga8HHkgYZDkujsXrEGzino
# DATA mkCY2+NB6QaRSZbeOsj7XcinJiaIvzT1LsKDhbkOCSWR97sPMVNQ3hxm3dao8zBrjvoyTgoEAacsmlTDUCtHpK8aaWWKPP9zFoit
# DATA AyAJ8U/Bwoozi4oMsN7jZfyr38G5Q7eWJzjfT4UZUQ9WbxpkVuFxOLvDeHT9UtWtbut4x/8RsNPiDrtiujtXC0wBvWw8GrYASIIo
# DATA QWsklFxrsGQARQjm39pmAE3wuAchvpRHqds6y4Z5Aplck9bRCHDM+z1MIIt+otcZrIWC0AltxTRkLDUxBxvL3/SJqb+rnbVOu/Io
# DATA tS/oOYWFVAu/K3yvXu+HRGyRdRYTo1f3N0LhEkd8T6P6VW7N3ZdiIew1UFAW6hJxhWbUHngI8upjKIjqqBe+rfjTNTd+G8dl76Ow
# DATA 4c5TjZ6U1pPzidWEaJvDvZ1pJge3F+id6s8svy6UbJ+gRPscdydItcbNXev8UNqAbfITdhT5HNQMT42Rhw0UTwv4LVna6Pr+Kerc
# DATA SG2JvPiZo4hwPWHsYsXsogxapHdecI9kqSx+RRGHJ5WbdnIuODcHPt9iRzh2MvlWwqi2hMvEQEOdXhWdXc30MraXus8/JBClfrdt
# DATA UJuQnBb8M3WWE3b0kgJCPaod/gEUyi9+rDtQDe6WFH2v5QndKrtQ2/3LM4qF9ORFxM291Mw52NMs5+RRUWtOKZA1QTa0jbleERZ1
# DATA wMgj6B+xujr/bDjHTvFcaFWD4KVaJvJ6YJs2XvSF7IckJ3gsxSarJHSUa6GkVZ8jOlGTsRG30d8EYSwcMa9YWTrDUaNwyoyXskai
# DATA NnvLbdkfhC4flWbky/i1V5fAmwq1RG/8+brIJTgc5Bw3X3ctTc9Ru4H5l9TZgDjeWUkHaYhAzq7FGmATklEf67UD1T9ch6S16RxP
# DATA sCMW5ipJE8AUtHpngpMCxQp0Ur9WI/4tmj7IaPREu6kmofj0NNRG6YSgLvGazT3HJQCjPslKq8kFAvgLbwJyd9hvo6Tjvo4Tjy2D
# DATA M6W3dtjlqDJlyw5fXIN1hylYUsf64CcZAW0TjPb4VOqE5EwiaxVdc43xuuAs1jl/j9nnBwAOW2rmTpSoaeuRnRx2TlvoQ10sYInu
# DATA cXHvhqgrYUvidPp9iVkHbMNWLxmzckYft8h0XS8BzdBlnyl3j7/cbnwUbUZ6JgdXHDEFZOdGLvE/9u71iiMjx3XPD0T0kNghBgBg
# DATA Ff3v3IZIN23b11rwu/dubTR3dtd3N0w8zObGDu5YZqIIDwQnLHfGjguV7EXMdcbyUN4mNxVwarXEAefT5lCkB8c+bWxUvvlSxIlx
# DATA uMxpJwewajcqjFR9edzAyN+bC4nHNzhWCSbSs8dwrzQojInGk3aQcOpIrR8dfANn4K+Spf5rr71mb8RmlmWA+HZGKBKMHJw97PTH
# DATA ebJ5Z/3tjUoyzikxAvgDPspEuujeiHV/arMMAA1T1EhId8kPx/1RK/mBIgk42HEhH2Fc+DBTUzvOMPq8g6hFkL2rzbdYDMsYD2y4
# DATA OQcjEguoeDsP3Qn33T2q72duSakddCcTb9Lz3wD1QYpfqcXknhUtEJarBHc240PbbfWaBCwJeuUmS/MlGlqFZhli/g9POpgGXrhy
# DATA MuYIM4R2A0haKw74h1BRNqlKfCHVCnR7sLkmtAeVCXlV2xCoQLCaRx3AacM1fdQatq0+AWy/xSphUqtjsAkPZ1q5QPD4J3TBkAqf
# DATA P5J1lCLFnmgjb4JS2jN1+fyYPGM8LRH6iVj1+C8KfAo9iy9PtkbCciDkYkhxig9TsmdgwvmHAIv14YNvR6DhpPe841xCqkXo1/Ov
# DATA fk9WbFBCKYkaDUkfR6aCLyxw8cYIktjQHlJgMuZ7N0vFDwtHz+/d8ce81C+X3qw/qNGf5fPlCgX70dfzDFq7f5Iz0o/QfBEfKpmZ
# DATA wvFp2mragbrkFow1+IL9Dd0jIpwU/7uXnB2/mvK8BkUy88iZcp1+I9I3Y5eg0xoZ8NljJlE8V0m7JfBoUPf4QQlBwRy39Jo6kiAO
# DATA am9pP7mUrJX36muemAYVB7MCe4LeTB3fb9grAq7ZT5CEebk53siMDPRGn5I2iQcOvh/TLJDXSW8PnOLfDcdQJPUT2kyOF/KnrNh/
# DATA TgHppPHVlGWxoHN3+8g3XFgdgU3vA5cMI9/oLDt+UX6+Lr+oBC1Ya5JPp6KQ8FnB3AOyh8zJnDoZm0i9c107e2d+K+wsOWUH2KBg
# DATA 1+YO8HvWH8K4ajrd8NpHw5+aGqeQubn6n/ob1585OykXGKTsa7AUflU+OiYtqFiM+dvib43bEUyDfmZmQBQKhyT8kAMqjbV0Ab8U
# DATA x7uBYrX/EXWIP6LYTI8/BQacZyae0OdclFsB+osJOpztB092SLwCqGJ38zgvyfbNkhg5rSmZiAoaAQ29u60mtdPTs+XvFvnOVKqe
# DATA m14WzHIwn/+q5oemwHi//hEDC38bRHJ8iSzpY/zvj796yjLORedyMECvij1KdsK+6Y2G7Tk67gU2b6YIJ5Id6I8qtOTHvw1hC4or
# DATA pDb+Jpib/6GG9FsMrnzy4hcv/jszbz0/OqQhqnX7E8W1qApYagDX6R8jxX6sanoWilGfmZgXBnhpFESNsYv91hYHDApwWRYUVle0
# DATA /pmqQrXz2tLrV/WsHJ4Q3WA75F9HdrcHiKz2AL1WEE51P5yVf3JGXEAUUW32czz50BkRH4gxFOnt2cViinLe6L4LL1HsHenE1UVd
# DATA N/ajsASkjETN/YrkfOySNkNn+S8iStcXsfW8fMF09lGgxwxYl1ZlGt2WzgzAY6fnzvCxY5XgdpRnG+Dku4VokuWysf6jfAaiGDhN
# DATA 1wD06IPsLC/tXeJ6uIl9+UktezwCVfB89mXtyyfV7571wlykofZ64G42t3F9joMjVB3HA+1MT7Xe+5xMI+iGStY/8AgjZX494usW
# DATA dN54KGuWD6necSIc+3NaU3wgtXOjUzVR2I1/yQYKpb/KsbPFuBq5/rV2X1Bp+lSjlBIGtTur2l+Z5HQsTkrLKR74NGLrdj8X+PNF
# DATA LD+4oAZst9DGi1gt0UWe4gJjOourJK2+0sHFesbQYJ2VtNoc6akVp3x391Gj5W92J9gdoGQoCGqxPuBF8+V4nH1T+0LxD3bFBOy5
# DATA WjvLBvAHK6qEp6AVqOBkTyuay3O0OGiHX2kED4tccQr8A36pneS/QLMaHO6ITJFArJSas9+BMw6Gi9oQ8Rcf66NdYiQIYTDiBBOX
# DATA 2vTmb+hZ2bMbfB/HbkEr4luLiwdBMW4AihRVPjdmiaLT3hG3i2glOzrKUEGoOl/SmsNZ7GqeEZmKp42pWN8DP/6gx4NynvFhLVx9
# DATA e7d4UjRcBK2GtTXdowHScyfOOgxBokJBDJJTL4y1FInedxk6F/cQAZzppCLUu07fWm1qvBZg1MwolDaVBFyFVIRpPNi00cArSiHz
# DATA vsC1A1Ukn1NEChCbjXbiSDUOuYmBeggY4XDfaYbl0lfUl2qYKfrvgAAKxOutKGfP0BGlvBjfxcXYW9qvDQ1aET6pLhv8orouI5dD
# DATA tIVoSOrX6HhIQOL67x8yHHq7g4/VmkIyAMAEVzLKY3SUa7Xb+EQJZNlR54M0ap386t8Kdy5s9p8p6gfB9KcYq6XW5zOKAtUaqoR2
# DATA 0HPYKLhFMAANyiGY1kfoQfkLeWf6WCwMr8MeTyBEcuFffoHaoD8opQfjThcSaaARQdh8dk86ObMQwAkBE0If4erAxQmTAxgXD3g9
# DATA HPS7ZOKGE1PLCqK+IeRDzXpAHwRMzDYoyCvQUz0CCM4uBO+oCnuY+MDEjwFcsToQa+EIJcQ/jPP80qVYwKMvfdkEFHCGiutSnS9v
# DATA BpQwBf1++u1v69hkQ6LylIlxXXl+GG0HdEqYpWQXw4rxJr8f6zOnAlFlCeZK1sNOpvSZGzeLinE6KYQ6nMQC3bvYdwtuQL2Qk8NO
# DATA h6HymnMVHr1RxlA8UVPWMjwjnML/i50QZu0K59yYHIfIHXXJzbs7u+t3b240d7+3tQHLCtxM7RBkZITT2yew/cOTrD3uZsN04msN
# DATA 6X+lg36/O4P0mAuTJOzMp+bPjUZSVIXhQeWCDoiZV/PBulFoSf0Sm5B2IbWlCb/sHLY8T6BH+BqPXSPk2NjaJ2TA+z3i1D1TYulz
# DATA Dg92vKemH74Ea4vb4nKSXg9tI6HW1QkeJTOZcaZ9WmxGNf7rxhrsumiF/KAuMt+gTBnhLh4Nd82R7RCx1Z8J+RK+cLRl8GBuVdls
# DATA wfPLmOD5LI5Jg2bmzzhGf4ZwPYV1z2L/Mxg5XcUOuy26izktTmUNakbNd5KhY55YfhHbQ68gEE5cbJk+R0+dG4sGMxRRFKFt3pp2
# DATA fwdrEwGuuK4J/HO+FaNx8Ast9YDlj4D5LkjxHtWfu9NYT5DfxA7/iRtI4V6O8ZYrsUxN/BQwuoZ24AjNew3ShlcSqRtt7OFlnlR/
# DATA 5X3z0qoQG7KAyDwVkbuFDzLC2wG6emB4lF/uQrH7qhTLBoUFt4jRE9KJ1XcW1OVv+YIvtox07907be9nmt8x6vfapGr+XptU18yP
# DATA VfXi2uutg33nif57mfzkTGNxNkOoHlNhPsPAiCfJxc6HZ8j+n5BjxE8BD0W7Alg89U+CCIm9ggUAQdgOS4ZOnBtPiXqyDNE7Rv1f
# DATA 9/1GUZYgz03WODENupleTEAnOEGZv9XHpFlDxZRVZVGGKHDwqms9i472VU9oVNAt3rVQiv+suGf1jvW8im6FifbFmqnFR024htI1
# DATA kCj4MwjqKLSECCBevGjGfPGl2yahP16b7NIfVyd/yw76D3RsM3YLLrkeALhJxhPqsyPhrDosyw+Y9qO+4sFeBU/hW4p/DZq3Ma0B
# DATA rLLtuAeJ5B7pDtjRl3CiGH0GOoLFDDl1dR6ou/Nv8XjQxwfuK9a/WkzqalUG+IRQQoUrbLsPvjIyt1IeUUi7Ex8EEOYW5+MhpxmJ
# DATA OQyCI6ElSfjleTshMAlGcJp3uQ+5NqcnXmGkzJ/AeQesbIVHblyLHZocoZOzwoFKoiQNZb/ok8BX2jU2mBk5DAAqWYntteIqswtf
# DATA RgBY55mgLymABp26WFj6TGq2p5itpZP63iXqmOW6Sma4ZAfLXBftSmH4pfBbD6KPTPbVYkOCjZ8IMYBgR3AVMwJwXGwg7c/gWUbI
# DATA 04FdJNnMT7Z/mFR9Bv+O8wY8pXN4ygKwv9hTKG6ZhBOEiBD1JqD7tDMq2pJs/mi6IEPTd/HLbol5Yi2wDi/KQhucI4FrAQHV546b
# DATA jZMOWaqDaM0wyIM6JSz9+MBa+unn/Kxplnn/qeFeBDVXSB0Oqo51S8eJch3SZ9vQC/3HZQae0HXclrDE5bEoE22uY16J2Bz5B8U+
# DATA plKJ6Y1u4RR52te619NWT0ng7QTUHiJvHDvtUyPgugjJzOFf7UYuXcNjkvucHoMXQibXVMO/lAABydsv4sQmBG16dBEM87/gzmWN
# DATA uwYsY6HbtcXaA0pTZ4GtVTBRcj1/il62hKFGnsZTWOb0WaNdZe4nUEHojCcEk5j0HuTgli53vpuZdyQ7zrb7juCra7mAdzoAJaOD
# DATA PeNCwCXO1+DNppNYJ2I2Zlo2R0cEn+1/QwaOCGC+4ju4lyYxzqcdADQmfAbVZ00I5GoSe9KBXCUOdgFmdaHQexdpjP5xYMZ6Fj4c
# DATA 2jAbQrfn4qfwZvCj9kjmpt5QAD5XY2NMiyCSwi1PZWZJsLqUlbv3LXiSltXnD9oMoulMCB3OSiRm0weg8hGC7NBnoQQJ0IFvssNB
# DATA kOkcrDNAJFI3KlcycfloMOjIcKduT72s0vV4v0i4CglxvtDR/6xho8U0Q2GjrNxuIT10M7AU9x/1IGVjrzXIT/qj0PgtMZ/Th/3u
# DATA +FQfN9adanQ2ABVTetDptdFcRp2uy3yDYOindaon7tBYaHup0HXit/ZTkAhfSheXuJ62dZf9GAdcLIc0WfdIVGrk6I+JyzaiYfDe
# DATA NdEPUqfhzcNo7E4uCy5t0ET/XE2535EYriD9KosjS2OS0i99DDbHlAVUB0FpX8ph1s1aecY5q+sLMx0vPXDZN5K1pUDTaO7WPUW4
# DATA w86hcQhVe7j/MKM8koqwSXHPXfDdQKdnnnl9YiPX8KeJXuM2y8W90vFmFGFmYsv4Qye6zNV9wWeXk9JSpZxcSkprSZUvfup5OZho
# DATA tKWUZHDlzBhOP2wzGELKni4VOxjjmKL9ZAJPowXXVcnBdh61jhGRlOuoDQW4cz31hFuNoQweTZTMSn1eD4GUubKgq5YaZq/jQiFi
# DATA alpC6zPXdVnVVVZVVEsPg8flN/HFm/XWafvq2oet4enVNfUQz4ljD5TJzo5GHjUg+VZfVBFYq8FLf/3HAwIiLtnK3Wy49rlM/VdK
# DATA j08Oh7VO3+aRWiSvLvMrpDU+NpoMoG69OY04ZZq2A0WUioZPsDEfCQuJi4thuh26sC14PjPn1uPM+KDhH9XBsP/4zPtZpUv9UDqo
# DATA Cfe20NXNeriR09skoEaLJja3Vw04WGA06nyOGHEHHOHZ7mDKYN1R1w00fLuIrdP8O4LxEVQIWIqtpMTqcq0312RkpCh4hf+6ZjFZ
# DATA LNKHWMcq0d5GS3pNwTmlJBqnl07fJnLTyCs1jRgydMAfdAelzC48ibxNWjk46PknYO5DGpCkZGOn+TcfTwLoIG+Uyk7S6aaAow1P
# DATA WrdemamjafN5F39n2tdHtUX/MBK36AAjiVixVzQSoIxcJJR7ugO8USKYnph5topc05PIOzmFccgGPhKGHzA4hvXrf1y19Mqz5Ges
# DATA EluUqgi8wh1UYdiLVC60Q0kK8/0A/bFrcV3WZQxg4uoUTEzsQ1MqNYKJ5eaDTq8H9ugoSTFrt9PqMHY+4Oc4uQoGyXFeezH8Bt2z
# DATA /XlGa97MFxcr19iPhVcFC+Ph4TMNdizfFEIrl4pje6V7iH5a1kcgD0NdVwgzPKjY6XVn9ome29AHGrs84iehFg9brkcc1ucimMJW
# DATA yxEqujglTd8y1D8/ympOyjkiXzbi107GRKHRbIMneDeSEY+zAvquttaDlj6kwrfjfrksLUkpQo21Ru4INa3HyZ048LjXkbbeln33
# DATA 0Eh9tmwkpCnRlKEjxD3qiCcw85bUJ8xzpoK6OyubRBrqLGcJq85dn4RC6RzxFXORa6wDzsReiC69vmDvu7iN5Rr0h8eYqMTSV41u
# DATA YS6oy3RSN3V3Ihd1/bIcur37W+RC24NCPisWrexEEVCvwm7y+lIOzM+ZmFI4jEoghYTCVOqgo1BGHAZBeYYulU+U3EdKCFdALIWD
# DATA qgSSTSisue253gkYs/8ZtoiyVFHUK82QRxfG02CWRoX/DXC6dA2+z6t+/gaPJQySGrY6akXuU7PvUauIpcyury6ejPTR1tnsIWvb
# DATA fydH43rc1fUJfkdToD6ssHMSGpf0W6IUz91AQxhLA7DxMvJtLAaByUxXxRpqYiqpqdaYmHFk8Ws3jcBi2W+NLhiYqqxSd9GWVELn
# DATA iYN3fTF430JM+ZYOm4xrTaOoBewBT7AF3wAqQeo5cFwIfYE6F2B5RP0sDF5Qt1vy3HsCL4eZsPrgnhPEsL74BUSy6WTyFmOW3ggU
# DATA JmvwYWIrQlPwHEvqF8IklaZ0TO7yTfppIgojwDQQqLeOlKOkdmQuGOfqvDo4S7LWsNtBGYt5cU5ndNZqi+r6iPY4UHf41ogRHDuq
# DATA 8s5ppr46Bek4P2m1+49cvNlaCLPg+o0u/kd6jS7O8Bk1ff5f0mV0DpozA2CnUbsIns/oYsxj1IUlldAk7ELq7oaaDhB266pHYHdd
# DATA eIOYm1Y9gG6w1wq5kdgnud9Td7Cun+EhRhqOtkB/6PbH1lfcI1r+sP6EGDCieMNB7UEqkdOKyHWg41IMU4Z4FA7I/XfjJyiCqr90
# DATA crX9kp5djCrM+F4a6YUZesTQ7QoMkcRQwndxCsCDPhBdp9jgKZwhIZKQLCof28K2glitf0ngCD7e4RDUDLAYQMzVDNBQXDekKKoT
# DATA kc6XAhOnGD5lChCEGwH4zB2AL/vVo/AQjngX9YRADj21hIcnIi7s9gYXNhVL9OY3Fi3jNVeyO61IKS1gK6immKxs++onfo5hNBnP
# DATA qEu48zRG00vlD5mSO8TzKNdOfFNY2nUE/6K8cer8+716+gcdP/clyWAekCY+ski5TtIP32O4184eV4wkmKFpsGUQqmfC5sSy4byR
# DATA XLsEOXDwP1Mcwy1sFLp8P3/xM50D9rc0VvXATV+LLjhgvImg5OjcGXW3l5VEp6OoJ2HKDM5QB5MAJU/JorLUv7q0NCkcuIfaofqk
# DATA VaKI4u1NiQT1riTkTdEIHPDLET/iaE6Nik5PVZxqQka84JIb/YaqSTpNaDKd7ZpyxK4nXOFkmiuFlESb+lyygHR0LolMoIifrsTd
# DATA hpMqYybP0w5cMbMGelEKS0DdMgVhpKjHHPnAXmri5/gvIgUnWqzAm9LK8huGJavbGUjzeQK8JoH0Xmf6Vkpo5K0hKBsxZyqhuWOl
# DATA oi6Y/VqygQnEQFhQn+UI+o6eYN02Q1oPALADG2GJAj26R7U4zHoob83ybpd7IS6HMoL213Lj8m9bvqyqEf/LQYkQ6n9+/3wjS31t
# DATA /klxr38RYszpvzbwH0VtTtp0J/GV3GHxat19JxgBKMX0Pbw38kCEhNgiYQpQo0EwBu6wSKXV7uR4+y0JbHuh2zQMhTHttbQLxCzR
# DATA 7I29IG5eEDFdERsCy5OzTQhG5e+5gV7I8mB4EjXKyhUuExzx/xxmCEeIU88LnUPFeP7RI9+B1PbCoNSp+GOb2L5IXv6F0bpgV5uw
# DATA l0r8g0+A/vADAq12lYXzm09qXAVo+CyCU1QjyCUddaDpAPcgXUwLfPlF1vsEZ45glZ4XJvkqlJiqVXvMFSCgwoN9Y+bmByyXzjkv
# DATA dBg06cz0oa0qfsOwtUp6MhaTgZhCP9M4cl9HZUmPBRA1Ba6UfUXf9GTlzhQjNK8DNvssESrA2VMcUaUQrkYckne+XM483gK4DL0V
# DATA zWuJjhvXKWlFUDhYWTWknLB1XQ/kcwltDJfOj3A//1wEznACCE8birpJp8fUQvPdje9FtsH/HW/4GamaIbctNamukbIeRzNwjlBB
# DATA py2GBZBikODagRzIlEn+ycRD65qteDABnpsyY946rgD1xDjd2csguSXT33vpZlsJYW7Fzv27rrYM1bGPUv9o2BJIAXv7kynZr+vu
# DATA GQ83+85Wf0hhNwP1hwVgQvf3rXvbCBG9ov6Xun6uWAGfhKoLvVzts1PjLBU/EtmR1XGRqrjgBoQwkqbGEzEKUCLFzT/r/GRQ9gud
# DATA gsLfhNFRiv1NPCT2MF5qLkjDQvB0Zkapd+kgcdj4MMagrmLeMHwtBu9D+HleOpxvJsuzJ67uMr9yHOQL/TFcP4xJMTDbVDi2Uoyd
# DATA ErxXQG7wOBCXS1McQMsvC7zl8eIIiGHYu9gX01ANA3ell0WqjOKgfUM4lf9R/r8vCztqMrW4Am6Yc5v0sZ+Bh4ExE/7qq19XEsZY
# DATA i6o9HXinbwA6kH2XcaO7TltF+Hv2ytU3npUF+6uEtc+J1ydcwI3retUpbx+LL8VdVX1v+F1hnxAC0GWP07H+3LILBaSixXjC5LNd
# DATA qb/EZpwJaHqB7R8//AnmeyqlW7+VKbKqo4gY9kdKECK/RbXJ6rqKPfWDApbVH2RyFZIZXjD4BX8wKa57TwgjyCPhMg7CCn9aLLCU
# DATA Y/qbEM86slmi4JgzI5f30PZdE+ExjRRYHzjJNECPYMdUUHI/2qBEbIrUDuossxB4VSMb/BHu6BEx2Xin9y8wQG2/g4XTAyK3DF7n
# DATA ivXSMP3Rp7NecZaEVMUxxRWab/nLC879+aVL6lEluXTJ1DAJU6pXnO3oIGipr0uqr4Mu+vmfqCOERA74qwn05oqquZVSdVmwDfdh
# DATA Z5X0E239zPNHlHCc0PfyGmGXnWSPS6sr5QWTFAHlrhhen/eFIvGtezu7b29v7DS31nd23r+3fQs1/9SQFz0hCt/f2djGIApxWpqX
# DATA t264r/xaPHDBI3HO1hcX9Y/6ue7G5LuWe7cP6lfWVlcWi2t/a/ve3d3mxt1bzVv37qxvQvh+ejIaDXJVN5CaXZF0a/3uxm1bzLzx
# DATA q9y5f6O5df/G7c2btrAjYY2H3bzkrKpdedhae9fqcMt65/3NW6pn6zdub6jebby1fv82LI0SP8ZZOJA7G7vbmzftXLfapx10MtEv
# DATA YMWiK7uyVg5qe3/jxjv37r3LBNF8Z2P9FlYbpQvW1KuNCpGLTMxGhHa3KBFcKD0PWqNRNuxhAN73YeKHWQ3hqTPY+WWMmmvULn07
# DATA dQU6nTeSP69gL8AaWbvjsVHuHnwyPrDlObFfs54EDEZXdtRtHecNrHJKYlus/3IDAVZVDSG7uoyvJHOAT5gZIAIE8AKaYIz4PMi0
# DATA Zx790LdlfuUGQGJiJA3/6udKgt+vpg+GD3qA+/rqhfz9ELDUKDyug3sPp4lipag9YTm7lIRkB6B2+INsjCzSOTadQesMLNpqcGCG
# DATA qMHfYNXKs6trtYOra2xl09Oi8aAo0sjxoI5kheO68aT9oOzC5/C7vQ9YYGAPrdbNbDjayk5h5/zg0WhrfKD49rsMVa96Il7DT/UG
# DATA fvlIuuQO+x6sO3nBOkaHkn1RSXbPBvRnsCpyYj8FlR87QCJ4sc69+AQzC5BK0CLLPQEoGYCM/RF6Gv/4q+eorCa9LUI4PY8nPGXK
# DATA PHrVCDaNc6K3yYOe7VAjPWdEV0XTryoa3tm4/dbO7sb67eY7u7tbO/ilWtLX19ZWmcIftTojAjpB9lrSkW2d06w/HjVWlmwksggw
# DATA wBB5xSzuIGgJXXDV2rZbXSVnCs2Su0NYz6Q/JmWT0AHOaCDrHoGToL66e4X1W6wVv4gNPtK1WLGIO5qAVgmPeDGyW/jEoHIouuwc
# DATA gYiRTclEhpgBqmS+CNbCwxNVQW2g6Ndo72wtAVIGbJql5DtOGc8H4TuNZHl1eem1lSiD+S16S4B7xBO41LoZfKKU+iTBmapafCAT
# DATA yUe5yRtOb6x1m5V0WeuIWb7OLlyF/93YeHvzbnJzY3t3863Nm+u7G/i0dulN/FfJAsG7VCQNV9XtOMwXmgkG/JtwOMFg+C4uzABa
# DATA Uf14oO83XvrzPO/WtjbuNGHYzVFfiQXb+HcJOqFEh3K5prOg24nCgw++pOzlTYbvaPLL0mELzYNwwxHTWXZqqDGuEB6GyYdU33sb
# DATA 25tvfa/5N1eWXlfihZoyRds331ESj/OlkkM6p+NTkWMYvt29vcNxAvDnw+XmCrvAt9qK5oCIgTXUTvtqisGprwQyAHMLsqWdgI0o
# DATA KPQdU4UAiQkg4zqjkyQHteFIT4rqbQ98B9QNp5Qur7xWW1L/bzk1J7FlVWo8pRWIt39cqi1XTHNVvyuQAbiVq7PgUSTfOXRAT9Cj
# DATA YWvQpN6UVGnSN2bDpt7+DSMcQn2K8Y6HRRcVRZI+xVBxYGCDLBsisRx0eq2hWsv+8JQPUkM14Iegya9eeC206P0EHvkROP45MF5g
# DATA OIUwl5/qvCsSkVMteJU2POLy/ygtF9y6qOt5Bgy/WzpK397YVSwM9tHicm0ZBJp31NTUk3M9QxN4dtMsZT057IIfBEg+6v8gMR2K
# DATA E+Vy0eytLC0BG+ugUouaV+zzYenK8opWQJb3lveBztaWlopnSHBxefLf2+FjX4oAm+AJ5csA+gpniRjIK+9m2aBU49sbLYPLVmSG
# DATA Zl6DjxA8+4+JgPX8grJ9vvjkutYWUkzSJzqBNK5pJcqWMSP8v1O2HDACo/BaJR2qdlPAX5zgr2TvUHkHnCbUwcnuCZeA1vk8bY4O
# DATA B0SN891v4RzX1cXTLKgKAU8npZQLAICULOG2XlK3RZQT9PflCfCk6w96ouhevb5fWC6NHNyR5gwfqZ/HTn9TGw5GTgQpVFLnunCU
# DATA pilxhuT8fEG0Mu51HtcXH7aGi2rfLxrrwOJw3FvEhagBc4G2EtRlN0FX0T/sd68vnKu2JlrDoVgOTrjdTdfJ9pR3m1K+iDQ16noi
# DATA RfTLJtyKCr4eDDsP1Wv3W93RPMEzorbC/65SEZAkV5J+7/qCGAJeTfOkf3R0nS1LijAWx/lwUXHEYUYzsngyOu3S+9Z41EdfRPtJ
# DATA BnuxifCda0tryaL6T0180G6rm2+rrdbhb6o3SSyoghhfvUe3eUWKea9zpK4k3Uetszz4ahtgaIbZsLrVV5eLM7iWdA5H7B9ZfXSS
# DATA 9aqHw36e8xOnmm6ftEjJ9/8+WXwMEwA+SIuaIvDc7XYgBFKdT82DfvuMRLOl6+b98XBw2CRZiU60ZHVpKffeA8+d9h5YE/5VX1yc
# DATA Rn/YRaQ/qmAycYehRvHgQa305iuPsm63imgZi2U1GnWs9s7Ae/x68AkMFo508vVIvj0edvA/i0lDLRSWV/9fbRbFi0hns7n13tXm
# DATA 3Y3d9+9tv6u2qIUQaXYGD682M1AN5aksfPPe3bc23wa9GLadthV1os08PRh22gQqkvVaB90MqlhTLzAk0HkKySOBn1VkFc3+AMH7
# DATA z6XlspeNQKNfo7prx2qrqBVHJ1ZdUdprjdIJV2Xils9dcyCUrfJo1CfL8IEL2I/jZbaszeZudnfqf7ui3Q2k19gchnEeirBTS7w4
# DATA /dZNG+7ncudCAQwGHXebWw+v1ik3BHlp6avwc0ryhpn3GIOa4VONswjZzTwLtupBhEzAfs4dES7/4IxMDlz65V747b4Xb98faGO3
# DATA /p6uk5IiIrmzSrHSQHhMggQ7zz/QjuaUl+RpArQtJo/835Rvr9pvgZYjRR+DIk1dlsvhO0xfh+9iTXrjm23tluRNg19OYxXzfAcO
# DATA AjO3WYW2GdUNf/0ZtZspVIw4/+E4g1AKMh6P9dLhn9GZ0c6OmPHPmSUNsc8FLidpE1SMIRES2P7sYlFPLd5jzxHLmGa8yvvnuY6a
# DATA CFzRjPlZivoFATnPTITBRTLImuwsRei+sGu+CReK2UAUTqtMCkhZvvsFWtSQxRbZ/GnyZR0Jprl5Btko6TIFYjyFP3+i/QKEFA+B
# DATA 2AVec+zm80znI/3yxU84fh4j7Gd5ALRGoxYYxH2oMsPXywXJ//SHUQunqJXMuQg8IMy4uoDDHs1XAlbK1qSqmhS3kvKJlFJbkym5
# DATA em3PC1P1zj6R0MUxlifN+iC7UxclkfwsPxyFOHH8ODhCIpZnKlloZrYNYCJGDLIJ8zBqSF4uHXgBgCLei0dQ9PEA2fcD9NN9UKtd
# DATA flBrd3J7ylQSNPOQwnWoITyBSy6lsUt2aFni7mjTUnna9qIdxCvBAO5m9KFzDKa58POmGVcaHdAsAduDrWT6q4UBQdahNUzMJmwB
# DATA 8NYOOHdc9xBs2VAIOZ9gxLTuRy5QW3DZ+U3M76KjbiQj8NNyDkH9XC3iUviVPmaLvj5+1JxeQbgndXkI5x8h2ZvKv5MsRRKf+X2w
# DATA Hwa9UxXEZ/YCe/0Ptj+FLsT6OI3JRjQ9e3ZiwdUA9I3LFVPzlM/kjIov/aGGNWiCJD8as05TyNIy0uic6XPBuQToT+wdIGg/JlNj
# DATA BKIeVj1ZUrKUHKh6MllwfDoiQj37geh2ZqXKDYy8ZseCL1REmFqI0G28sShFkSQFueoUWT3B6Ey07j1DBd4XREOU9lGnqX7G9r+Q
# DATA ZcXyVptzGqZTd2yh6MyJrV446Ip3Gwxu0WVheZt+0SJnMZgzdYQ40xX/rlQghLC0h0xX+O6G4mON3BGc08KMetoa89o6Hbcd0HRG
# DATA F+O6l12QHOk8kcnxFwqv7IBL3e0cn4z01aDCx1UT1FsNjuUBH8ZF9XxRVb4I3y1CD8CvrN3KTvuU30EXzkaHi3R1WaS3HBfOUwEd
# DATA 6I9Hg/Go1Boej8HjScaxBCYV9p8kb2L+URuOe/ZrwGcYqFFmTaoXlb3kZKH/ZAvL8pVyseZcVL9L5TceDyDh4QzZzO4qUH1/4krM
# DATA tNHgimS6C9Y0F+GDx4QrBWaEb7A9jevNbeajthpnDRSFg1J5wSwQ0UAJ79lHLQjwACkqyDslSCVZTExp9bcq7su+LmTRlDHGAwSo
# DATA LRyabUjdP2vsFROO0URWk+nWHSXLk+FAU0d81KIih9frdoFHpK0u4ebwsVOOapQiEiFmr/kJGUq+enZdj4ykPif9j73KPmoN26Qf
# DATA 4h7r1u07veHVgqLnnXB74f22l3YG8E31B/hf1EtgcXRlPuk/ksPRkAmmvj38CyeC/gLORy8R5XmsvRnaGaDcA+cSDzF1g6p+DDgq
# DATA OTs4mF9OGBxVWqiek5NXRCw8CKpKKAS8josgC7O0DXq3h8PY94m4ODlWrf7dKsC5L18BRH5T38tf7P6Q4Nn8YzSU/QNlyI4OTGsK
# DATA 5iTlog4VUGrYCTXtU7oh1lxbWSjjfSkdttTMvE6kIWiaFG50RQvH0DoEPt1U39IAVtLiGd1er2IaqI9e/AxBy37sKzh6GWn78LZY
# DATA C3mJaayxIrNX38LjTPR5vk2LOIFqWJWEXRVwGtQ2pOMxFegEsB+rYDdvgfyanp/XdtDqVGNfhskEwAxKK9cqIKAulQPPSj/gRzbC
# DATA kRVBe2rLD0dUbyVZXYWLuGRiIhWBpvfvP3yz9KB9ufygJv9RtTGH4QGH8LhUFwB0uwko8HntWBHNAKQlMH/zXBWtchXT4ZHu0F9e
# DATA XqcNMMVlycq1y2BS1rHwK7XV1dryZaucF7JL7Fyi1y4jlZ+Io8XN8E5CD2kEB1dHsANz0najlryYfLn75qNgR15P7q7vMs39DtNV
# DATA P8HNKRJVa5EMha4p5Bnp7JESdh6pY6Wq4emJR/eOeAjxfVs8HP1hwvUF2sbf6yGoh14C+WcGffFCm47t+tFA+SnKavMtnHPmsLQb
# DATA iGVq+LObR/bqXbBpTwBCE7Va4LWTi5h51kJjA1GbT+yojrbe6eXgQpMSZK06omUkmokddTX7BWDNRcYjtjXPYTi6RYajGeaiDbz9
# DATA AUW4Fp/ZxiLzpW9nCotuTjUIXQRAmn+8RDV6mbCaAhr7/7JBaYokU2gScEw8cFf5AtEfgVd9zsWfw4ltoglfAhfueuJU76UhRoWp
# DATA Ru0lnE2dhxVm0k+IAVMcdRiOZ+WGaUZDCl/MlVg+HvVh9uiM7R8dpQWGZmSFIPF9jp4i6gjt6VlQX6FnNnLDj0EOAe/sH0vIzE8h
# DATA MDPmaO1FQcew0dh/10mMV0kuTc8dAOmpbe4EHDMcDjDAenjzms8lgF0bfIjBqDN/RGMR/+4l+kFKgnh1Wk1wU4K0RnztjBrB+N1X
# DATA knezM/K+A/dK9P1xorrtJPbSmJt/2GQJTBgZVelaYDJqMfyEUfjs3fpnish+i2YGM5PXk2KgxviOImAqJ5+4EodycsL9RvqYSrzO
# DATA 3qjEzYHQnqyr/VOfjuZBBmbPLvni5zW1SclH+QyVIaqLARXFfVKIpRwp9nZSiuEkGVO6AYowXrepcf5tpKtLS0tkdn981jCB4xjO
# DATA QM6JWNqP1CuAmfAeoz+kamEZW8C9oFh/EwO4Grz3sCX7lHYCpY0F30SEwBOBC/IdVb+2tqqfdnoH/XGvzS+uwRuZBU7WafmlrFuG
# DATA YMRjiYAQn/ISs6O/ZaOuAzyGFaXlhVkhxG6/vEAQozgWKxJ07NfEi33bOaDURjzzLd74p5gQgDMzfy3dtV0z8Zd76Ggagx7neC9/
# DATA SSOLGeI8A0Y5NUEg5atRWJ5/Yw/unyfrW5sVZ32eQ7wX4fQ8Sf5m2DqzoUhfMDQ5mil+SoFIAmxn1uTQIhVOlhuDI+PeZkfc4LCO
# DATA zLiSAt9bvtdYCE9xPTMn9x8xLfeTkFoSEwhUS776Jx/y2nGBYW9qmF1DQjWBue5u+UiyNR+XSSPgYquAd69k1+b6rTubd93ou/mE
# DATA E4uiG5FTLERZkOAgyMtehHpWHL7Y7R8f09XqXLhYwjWLgKxANBtoBKJzJQo9roI3KxRaXcIgPHiERdWjKym7ioJ6o68TzmECQ3g9
# DATA 7nVByM1H/cEgw7y03DwkgKG/gjjYQk9LjXLJuCBtCeg0CaoZdzunHfb77PW5v+dp3j+Cni0vrV278tpV1aETdYO2DyaTyXw4XUpM
# DATA 0j4bNHQ+zBp8pGW9h4QAiLhndkkXE4iIeJiW96NqKliuvLF3lAo3dg4GrOOBGP+MkwI39hgDpUqhLeQhDD7BFhqFsBXz+qJa5UU1
# DATA ikV+UFBzOwMci7zZ7zUkdEf7gB1qe22EKMDkfpwL6ERt0NHJWTpxUD0IkmX2R5NoN+g15uZV/RgpCgMMrPTmnVvVnXc2bt9GXd54
# DATA 2E2qR/kOOqnXFxfBfbkLsgVM3fIi1YHIp6jaVHOCLrtLqLdgQxgSdU6AJKMhZRm+SufvcNQcZMNOv017IZfwJCFPCbBBINJ1oN61
# DATA CUEiNQxEqNLbrVELAnHjpGXC8OvLr9dAcnlJIiMD9ckpuqk30ivLK6cHVJsGWlBzvPu3MMz7uzdhHS196R5a53OBwTOluXkWcHDc
# DATA 7OSgOzxLqveTb3/73EEzmCTVtvPw1o1JsJirs9ZyZWkixVhFkwVzTTuGN0799dpKbaXa6g46vey7FOZVb2VLa60rSyur2bX2Yfvw
# DATA 6Gory15bu7K2cthavZYtZ1cUP3n9oNW+du1a9trBytHB668frqyuHFxtXV09WFkGjf+8+7ZoYlmpLL5H1TjrsNW2g7/oFwHSgIaY
# DATA AqnpqeLlp9mpopnqAAMj6F2mtuTI6MIh1oD6Bb+9rvE/GG7gF1e7BQ+M1157jV4Bd4O/lgoHVEwmFuCpethFuKFqPkd/BnDY/HlU
# DATA InDgBAtUpdSUOiwOmaLeIFHmh/86isPwtuI5IMr3JMAVA1kUf4kRWzpU238R+NBEPm1okQL8O4LXAOx0bamSqIvNpBBXS8uGUtgl
# DATA Gx/58H3G4pOJuo+JuvjQyHcUWO/IX89JVkyjqEv5nsSZCnyO9+O8IFyjkHpJammcX7pE3+5pOQZpr9D7OZoTN3IETuH08nvN9UEy
# DATA PCIkZ+d9bN/FRI5ghUH6WI5u27iA8HIH/fTdT6mJ1b4PoVhY5jvKwBb3Kh//djzQ90UdGcFywKvl2uhE3deGjTe0y0f2uDMqDWv9
# DATA D95cqi+Xy7VDNO2Vyl4J9aqIfzlc5sosLrO8EhEsVlzBgk8InS4UELy9DEea4QgGabm1Ee4mnl/NY/IlJLVKvWCv0NuCXUFv6yu1
# DATA 5eXa63w0BlLE2/dubdy4/zYM7HTcHXXAPAhBp0sgVTDlpdeW6tdAnAGNSZ20JvrPxXF7ME2siEvBwR65CV0lnF7Qi9XREwv7v2he
# DATA 1Yd4JuLTKkxqfRH+a5+xa9ki/SuVqqJxDad+LipC3HWvGh+L3cR5nVO8icWeTSR+u/4T1poaBPR++kv4YgJYLKo4zBJGVp1Ui3v7
# DATA wqqNIKliF0dCbp1CuCXnvhPJ+IpGCqfWy8uwLEs3HDnaaNPszZ7HWJlCHEp40GQRDahMK0nwjbq85s5H/ePFfDyA1UE8w1iXQ84N
# DATA avVFmActfcW6wWyv4OvD/jAzQJmxz2Ed3VL7cdEGFXiwhjE68rx9Iho/PAsoaFy8L4e3IE23+xojMRgZwqUUL8mom8NeLTrgRWh8
# DATA EefCt/Xl2uqyYl6WdcXoc+FijIZiv8kF1HIain9Gx5r2IjsIYSHkOdOZ20vOzkVrnb0JLljho0ePdIWxQHDoo8dBBdeSa/iyLHLy
# DATA daCCW9XbbFzwABg8JI9IDjmQ1jzocPjlV+1DgyPScwQXnCaRpSXGK6rLHetXjGoLU9AgQBQowDRIAs3G4zOai8dnYXcJb7yeaFV6
# DATA 2n/Uy9qip2h/1YtVnlPtxpZIKZ/eH3bzEFJ5KuDfhS5gMknKudPyFmW6JsuQ+4bGHojR0zaRU8EuICrcH3faTIdj9WcN/rNWKpe9
# DATA EI5o8jbNXKfed2KpGZ3xSqiuhmszIGOIxvpqkJ7ZMZeUqcgmmUu8Uo4RpVxwusw2VdRjMxFihu1PwwLzcEMl4L1BGJXQywCpUbJO
# DATA 3/w5Kh1Als8BaKhEqRlgn/z1+7tNB30Tfmxv3NqkvxByUoJGwt8aCzIto4cBx2Seu8Ccqtytze2Nm7v6VwCsWYkhY8JDi9CrfjmA
# DATA ui4etEYywCtZUx0DcJtpepjBbiKAXOf8qcecLsA6Fk82KDxDuSYXIL4eOnO9TCIA4Qp3oWQA2sJ3AX+pID+kvrbpkKho6HU0LMpk
# DATA wiwAA9c5wvwo7ano4HODQA+zH44h2sPHrK14SLET4xjkZBoLjo9zSYCTheL4Uo37HA3W7MzanoRSrtGnzQza/aTHRSWpVbVupiiB
# DATA WDrRHdH8ftLh8pec45L9Nz9H96uPotFiTk52Sj+FwRomkfpAiUzOMusUkK2jERyprW63/8h3XODO9rttEGgfeatLNZSda3oJqytL
# DATA 9FiYHVWDl253Ni8UxdXnFNP4CgB3PJo5l1/9X8aTRs0Tg+rPMYti4vB6qk4VSn1JKLOH6vxUJ0DWLu2VTmk7gBsSBGjxz53+eHgo
# DATA H9zKwH0S96V4uv1+ynmK0FedU2bcwebUTkAnMD3zTeoFLkDT9Ij+sEvAv8Xsw94b9iH1cCk96PTafO1DI3A/r/G8c3827txdv3l/
# DATA Z7e5fe8e7kW06BmhXfXWWovx3kCVw5BSVJjbRHX6FfudyWS62B9mWHZkbDCntxhNqMcpg/r0M1B+9h9mJf6Aqv9Wcg+81SER4Ohk
# DATA mGU2ZXh10G31ehnDgOoVPW2dJQcZYDpl7VqygdkFNXo/V4glMeStddDpYswxw3kTMC9KE3THU3sfVekgoiFcx6jPO66T60zjNnMY
# DATA rdGfmyQlmk5MT7VuDOFHwg07NXcSelqqocNKoFRtpz7cl6akWE1dAWDMo8cy0J59urovvZMj2QRiAfC6qb2VfU0/KGgo8WJ3o0mC
# DATA y73tzY2dOevLcZtqlwiqetm7QQ6zbouzA1NxuwNq+l1z1KcNpRM+yTRkcH75H3by5lzf4tHm+P0ZyGzuFawtuAjpB4jwn6N3zQoF
# DATA hbkhVDKXJN6IcUNU91rVI0wouboC8VRubRDSyHU5j5fxGI6vwJ5eqP1wLcJdjL8M3QoqIkYf8IEYe8dcZJ+Qbwz6OBcHU7vK7ru0
# DATA fe+wKQCE+xuKWCHtKPy+2Rqst9v8161hH2P6toadh+pGDh4j+86J5p2fNm8Gut+FdXmbSfEZedBouamenCOsa2tQVteoQTZE4oOp
# DATA A4/NzmNV87q6GXAWpBamrCt5oixAbAaMxiRvUWeNCzkCiwC9oQOH+wX/2MMGf4mjJpLpRI+Y+aSuqGGqTz5UoptVt07m5wSyCZzK
# DATA 4jaqF25D1c+5qWfNnaJQwcmLC0Zd9kL5xFZQN7IciG/xXWaR7Qo0bHXUwsENi5VtaUQRDLkShMI4WjBU+WJKaPFbYNSps5YwwpG5
# DATA xBK7WR1Y/YL+aRzhZt47eTFFNX49tVbv8CQCzx6myYwiXHvJMl98zPD55HWHZmbXq5RtGqULXijL86dTlcnhaIq9ZHLYyMzxQoSv
# DATA kzHOJEUkx8IAXuq5fggz8KW6nUjWaiRTb9xSqOW498Nuiy6AkZumSDqndfvyU3FzKLWtaF0OYiMweZMsgUwCQtHFQyAWStmOIZP4
# DATA l9S7iKK1IYW1Q8JVuGIt4rrNZ0qkrtuqRAvcOld4ZHpRLOEI3QZfuVVR/5jkShqJk+zIuYsEsAFmXunj8gwtgpar4Zx+PCrRSe6K
# DATA j2al3fgElqwRjgtXBR9w+Dq2TRGR3A8XZsZIbtw+Uz5fu5wrpiyAYfEUZ0lkxXHQ+F09LhuW5N6yxKi3KpVzdy+j+/ErzyBhMOHd
# DATA DFT0ifNM3yKn5Sspqm8nMhWl2Fy84n1IN1l0yaEZEEjiMVJ36sQgXfYHo2ufRnFy2lD3XgoDisMWFqpACmJO/sBCX4QrGW5GpynT
# DATA 0kJwxdE0Wi8AvguI1e6TCNmWixFwhJIsshsxuxoKzrqu/fgenzpv4Pf04iN1bD3VqO0iTS+iqvoTRUeCyYULqbJ/DvNJsrT6P5o+
# DATA r2tlC8zcSKRNqpTGbxlQh7Q61E6yx+x1rqgIVYHTEtvOMKVBR/g5/FlGk9yg46S2tay1YsTyOIMNFYSYsJ0u73sRNjflwANi0ry4
# DATA Ifmcu/jRw6egNPhg6hPIMaTrXs7g24a9MZoMTIYYacGBLPG/nHNZm4bOia3UE61r0jyZ1oU5IrgwEQ3VecSCtQMp7OmV27cVm4r0
# DATA +tk6RNUTB4cJ6lJCqdrbOeDjtbMdoMPd1nCzd9SHEw68RGr8WyAmNdGQlKlraDZqgbtNCcxDlQTSj6j7rwRQ6o9aoFxTHWmNVDe4
# DATA hOpd08JT61qaB2cjnLElWDqosgbu0i4AKT9M3kiWl1bWLl1aQbrAZtSjq8kl/TzGAmCMrOPiniS6cYytzNo5qsfy1lGWYDSDOCL4
# DATA i1phzyGbB3TEIhcBtDugiD8unCAcUDifuqAvsKHDi+IMtmJT0mv0uDfu9nvH30zDuvKixvNBa5hnhW1z5icsxHnm1elCOb7U/R2V
# DATA x6jjtMt12jkeapmMrlFodj8ciZtUk1sC95asdVoxWwFWp4nL2VgxBLJaoQSO/GJ5Sf2P+/jqq6/egIlJCMqedK/d/nHnUFEZEgvd
# DATA fpNHww6CJnR6oz4SDoZgQlDoQ+i06kZWU5UtONImXrzkUas3ySHyykaytGCSp+g92Fe7vAR/9Q9+0NDDI6eZ4YcpjrSj9mjD38QY
# DATA 7MvT4qkvM/QtBh2M/5p4HPTlciNZ9nJ1DPH6QhpBrKKGd3DSeYWpUqGWN+REw3YNv1a31NaBuseORxldVdNaLcVkl1BtkQHjfg83
# DATA ai/c1QgJZlJ0YjfSKG4h96KT0yVZCybmMeGwJGbC1CMm7vKUXhki7sUYDtQT9obrpxRThO8pH70hqDipEs0U9UCwuYCrmY2UYIyZ
# DATA 2w3n1qdP2x/0Oz2Yz9IlUp7GplFe3DztbfSiNJUlU0ZExQEUqbWjtzF3ynjxosCyYgqnAZ7e7xkh3kpqOmmfy4m4lxFwDzkJpx9A
# DATA n3CHLvVfW1qCmGeQUXOOakbEkGb/A8oFM59Wj/iE2pNiUEXLV6Pm/px+wHF7Mh51uoBh/EFznLeOM72atSOwH33HodDLydW1ouNX
# DATA 4E2o3XF01DmE7B0JVIxMVolZpwRk6W1oyfej9099KvNxgPuVehWOhr5hLOALEKROxKa+PFX738Lb6f99K9l4fNgd51gYMm3BBhoM
# DATA s4cw00l7TF4Heu/nBFgAkqg+QMgFKJa9C7pccVYWz4L08UGKzJ0geupTifHwRBFACddf7An07fmrZKm/vLxMppSl/tWlCDQxGe5I
# DATA tC8iPZurzJSO77eDLmTpEdailrojdsBCw59VkqtXrqxeLU5eBfwGa5mVuSuyko/UjI2G4x6sRrsgIRfNaA2WJithQ/FydlqqDTQy
# DATA FZTl+o4UfZyUIq/z2lF+1jss6XJqEnt9DeNlYB/UCWbcFAZnMalH6I812Ti8V/1Nrp4Ci22QCr0zOkXAJZQ3Clyfahj+wS6hUfTT
# DATA LaRHqBxM54Dg2ZBvN7c28Hk2HPrPWfrpnGLYNJikW2BWQsDTYWkZopt08Q863a4oXjNwaAa8iZ7jzVDnIQU0D1XEGAgdEJcA2nWK
# DATA POkClFYcPYmAZdnAf2DrKyoDEhwPfXUUd4lfxqBlcaiCTDxwVMz0Jl63O63jXl9t9cOcoMZ0YdUUba7lq6vX1so1TjGbjkdH1WsQ
# DATA BABdyZX4mKlboKMK8yrxWzQ+wboc5DwtiQynNm6BeCWELtzsj7skWR2piy+JysAsUMaTY7D6Ru+NkzcAp1FkQ7NyGzU5J4BNerPV
# DATA w0uHOnS6Z7ixxNlz3Tg7iC2imDoGfLY17Az2JbwtGUIHrVM3U9xmix7wTtGuj+DXK0bJujdotCuJFYn7EHRtkjYEXu+gD1QTP9sK
# DATA KEu+CtaQWE3eaw3yk77cFKglVf0f9xouBDIhZFOhRgGPkggsI0+VEc0N+61kPWEoA00Wp60P1H2RDkzAUMDkeiS6YcbHTkZU9MOx
# DATA EpdUXYdZZwDuM1zfYf8kQ2WhHlst2VZzB1FbyQdZNiBRObLy3daZ+q9iw/0xgqPTSAgCDxXMAAMtmauFx9MD1bq7/f0K+XeyEDYv
# DATA YrTeXLZTDlqf6QwzC4PHx35FQv222WaAOb9niXQHZV05TLU0yW2Pez2UgQLj2b8ZkFKDV4o5GAvVz186dkKGFRHqWASAZ93rx0Vg
# DATA HTQImQHYM4qyDlYURmXovrEVws8gFTA+ZDHaunW9InW5rL1/OScSqN6zfc9OVC6trN4cP5mm4E/tTETuBOYWIJzRZBKUop3qyhlq
# DATA iuGDPa2LVFSOU04PXbW4K5JP9Vayil+YfFbIFrjVUH37UW+Cwln9EyI2fzLH9Fk9TjCJwskXpqnN+eME03T2WSCjuUpqqKEQg/1b
# DATA jM2a5vbK3GsP1DUdb1RwoRh38hPkg0nrIAdu182OW5iEETzt3cosOeOBRqLVIiAJwGGq/sRbGosseS25m0FyzvwR+vIgt1SXfXDx
# DATA 8O9bU059Y5fHgZKkIYxqsdeFXqz/EqLQO0b559HFFTYdzg4LyF1foL2MAegwjR6CRH40A7s2rsHTuwiVUeBLpfWRl5iGhsfd/kEp
# DATA vZSWPYoFXR5IWIDs26X044EjNgMFB9nLS/qNcftwMYXL0yZyKgI44mP+yWQzB2eIp+G8Po9tmikqRaPVgEGbJOtihKyCoxtqkYYR
# DATA 1bfSFCAUvYUD/s0UMx9RxNMXP3/xM20mjKZ2BxpDokBnaZchexOAA/Lu4sFi6VmYejsHzyLjUxDjsVO4N5puHTaNBv9Z/kzlCkqW
# DATA wlF5SGJ3Cf/S0bGcXqOGJ4pjH9RhgSCrRL9x9gzJdHCXgo3DeKgCExSUK53+OId+iceKk4Fa5SzYUZQMHPwVbM3SJ4Hex3XE9G5O
# DATA 1zvOOs45KegXd1k9IsOkq7TDnOReWcK7iZQuQP7XosXVtQleKKDK6RvdOwkRIFfzPUSIIyw4SqWn2Ovn5DUKlu/fMmPVSHFq93wK
# DATA j8KuysnAaCoMTEWQqEX1bvHxsIX4N5HHVZ36YUJ3Qr1qND+UcxAJ92Dca3cBmmxu10jZq1dmk/4iqERoSgtn9J+8aXmmJ+VLQhIn
# DATA cfa5zh35lFKniFMKXDjQlwAm1JXzvnqCoMJQzU/xmV4GAcUH2HdY0VNwSrPpYRnI+KkLZe50ME5geocyKQk+rHYN/NUkEvXKkXg8
# DATA dar+Za6kMc7c/Mrgr6tBIyAzZGUn/suHkSRCk1Oln6OATbjUMnsXXCtRH6fkNJRIOpCqTiimwVU5GfQfwb2vn+cQoASi1WFrSGaJ
# DATA XvZIVEaXBOF0mWyND7pKBEOR59FJX7Wgr5vadNjqnSWse4Gog5rQ6FAtHULMFBiuIPoCNDISrhQsUKq3wkRwrggXCPkZR+mIBjGz
# DATA ToPdqzE6q46aTfyTfedBdwGJGzKZxl5onTHeFbVcavpRNwjtVeDXveb2rXt3b38v+ZB+acndPLh77617t2/fe98lyVGM+Rq1qW3S
# DATA y0XoK1HEl6TTkl+SvgN1vk1101e35xIfOoyxWw9ukn9WeBAbzAfd/tkpRQRinRzKN+Uue9oafoAX/3RbV5z8z49+jYKITlVrffph
# DATA r2lxTW2wBz3GF2EEEB0fam98IpFYsdOsSSjmmpRNykyZr0w3RY4w7mpQ/B/dGsUZ6UM1w2vtXIaSEDzwmRZRa+h/R+cwTi7hzhYC
# DATA PeW1VpugMWiD2E0kTNOUQNKu2yIWsljkJecd46nEEnqErca+ZABRSOGAflW4+IqyvvpndD2D1Sbw6B+TC1oYCgqF/4eiAIBQ/am+
# DATA 3YjTRX8n2/fzuSD4AOcDYS+6unp0aS9N8OuAIcluaHCG/f1Yreo4cBOOPoec5p8hsKwNOJzeGLExM6HlfSeBk3kuwplxPi+DLSSR
# DATA oV9wn0HJndRRX6DaigdcNfvo2XUPXhkPIlgvfUuMp4yusRVFtA4zgB/iDma/RMAoFidbLdGYznhKqlKfY56pj0jho4HcnoTtAuDb
# DATA M8XA86TabQVoIuzq/idV8LcgJajG+RMcSyWx/pIIWg6dQ+hyCA5F1DcOIXqK5PQFZf/VeX+f18IGU6JFC0VsvsEs9lwpZZl5Yima
# DATA /BVhT2horXI4lv8TgeK/QAzjn3vxB+gFq6oMKyRMobA26OQzIks/lkERZ1jPMDtW1x24P8QHTbsVqkBf28N2dNOphwmpj3XEeTLA
# DATA GCu0NTKvh601Vitatagd8Y2/H4nlsqBclQiKnQEvqw5aef6oP2zXRo8R00xg7FQ0HE6FEGwqPIsVvszBHwBE48Z9ucyNfH7CK6LZ
# DATA Hdqt0Q3VDpgk1iOCHkjoYnmDjfZlN6IaOLpumK6vhYoUL69SBpq4Tu+4wSa0suOGiozZ161QcgDUM6jbgcxrChv8rc3bGzsww4Gw
# DATA a4crDpeIdQSN7mimdodMxlqeDfdYMY3COilxAL17Sjjp6C/7QF/EO7129njGmfPi5xXgOj9JrEu6YVuImx5j5Gm6L1OSMQ0jeRJi
# DATA gcYddCxC6prRtu64dsOBO7WtBRIweMoEjAaFr8UVRlsL7Quz+J7lEJvJKA4HFRf0iXdlwqkChu70hFbRVuGIdUWwNGqvq3l+gkib
# DATA TxzZzRIFCjMF9ZbdRS7MzIbHqT7LsWYSxhxQftuGSDujz3MKwN/35bDZvSuWicIJhen4V5eK4EibeyYYz85Twx2jZ7c3OMkO7xR4
# DATA HSEHOc5m9fg3dDwjzf9jBHO1zoLMcTYXTUynCwHu6k1M0MC8xOETSNBEhFaoMU/iszudd7AV14KzczEAS1JHc40vtTpr7159dcU9
# DATA WWbu4TAmi9Y/up15gYkixj0NkNBOZ1UqCCAYxwWWex56jy8rUXqszrm2uh114SYXQxQ4p4sou0oZ7k+kwfLPio85z8ZHqJ3CoSX4
# DATA 0TOd4eer56HMqFv5TljjG4tk1GJ4z+qlRRajgU4xwMeVLaNZhb56XgFtlNHd0VfPv/o9afbp1vQsqpULOwuCEM/Hv88hjxI0LVO/
# DATA vsRPEzwpfSYiephpf0KNwFT+lkv+0cShOqkuQjH3N+LC8YxvME9V3z7FtCcwcMocwlcIvInYWeILobbhK7Ffazej2jslJmjwgRc/
# DATA qdkku8gHQG1o5BSRaYtlGM0r4tILEqaVXkiVg7CYvGvRYXuIzqLH+HdtnfNRb+EbowlSO7bRbCoZvNksiy/hit7UKaxLaX+QDXWY
# DATA 0eFJH/QiDQZQBBxklIVBWdhnXPjRsNXLIUUjYviBjFNlcRu/kX8Twh9kUoZAAp0utTVEsRpdRqocsF6VEFOEQ4wISvD3MSERE3NL
# DATA MeNGflKlrcR5VztHZ+KBw7IAxy94yDjowXPuPHVtPDjW+foA/rMzqopkr5CjBLTq4pHGUa6KpJJgrBJeE9ggq069x9oVS/pYDNmV
# DATA x9RE0w0NVbkDcrIKXnPn4y/1OOitMxkjgBA0a2lBcey663yJpGLUzhBRKqtWdbzu9aICOqCysIB2QZrajL0zSnL2ZPHiNuxBNLUV
# DATA g9NW3NlTBEgsfE8LX/yeCYsS5UztC+DA51NqGrKDEwRBDo/zBijVp45NUdq0jlF4ql2NwpJiT1edaO2C8nbfsLWskc7oKVKh+qyK
# DATA +CvqwxZa1RopEnWTcmtObRJxYvt/fh2AL1k9JVQZS3ZFGdj2xRBtmTlb4SQYpgJMBnd96ncMlhl8SonkpjVLnNJdksK2/Oox4dB0
# DATA phBh1XMuvvMp7bb5eulKtEGXl5dmbn081Owq69SCqU6c66wvvZ29theaacjpUvxWZyIvS095Lov/QGmRRRl+1YwcYOEWicEXOD3g
# DATA R4TU6cUSG5QPLx+s+EyHBrNVCh8CbCDEymGa17KnEhKfGSOWD+qLTW1ClwGuNUwTrIGS/HDnWNJWxiNhlmQRW6LdEv4cZS+XJibe
# DATA 1CnVpQBLd5dSioAyJgt5KhAw5XAINRkN5Von/Qx8tjQAb3wRhRBnFxGco8mZGd+U/MWcXiUf9XV3HrSR0a+rkgRrPkePhahRD0kr
# DATA qNEHo4+DzPhd89dbmLIgZzOoyADPYT4kLsT7sqBTihWs377tInQ5ZkSdyAsvpIS/IV8PLOAYOsE7Ob31xMF2gSmj/tp0mtz/aEoO
# DATA J6bf6YSBe7ajiOLjUxKyNkBwYRYyGN20UbYJQ41xEeabTXBwiCU3m5MbuIvozB3vyTNFERh5waVod/X66XTilPcOO730oAkvM4qH
# DATA qFmkiqn1+ZeDCxE7g2gUwW+xdNZU0gZ9zw/KzGy9Ls45taKI9v6EDkwfZuzCI86USFDGBZnG1KuTuH5zMRnJoYu5w77IIrp3RZHf
# DATA MVeNjZr8oslHch47BEOuiT/4E3s6zs5iY2vSy23YBT8gWi+V5xlU7G4uaLQQ0nvqEC0dXuzg8a7gcq/Aiya/cE7kKYtaNMfTO+Hf
# DATA +qVNh64LTjcuwgci13Ofx2jPj6INLFkCiV2I5sHVzUd5+ISbMx6tjI5IWuuKZy2yfMZ+ZmNu3E+ZFMMMaLYjeJstRxgY3zubMQKS
# DATA gNIOywic1qcNrZLMGoHnhkuuyJ3eYDxy0GvQ76duTZ5w+SMX2LrjbYgv4zIlxaVZ5jqF+2IkhkgoVURm09RETnZrLDUXBc21Zac2
# DATA x7t3PnL1rxyztmmhUivct9QBJ98GFhXdwMWoiC3I/ZphVQcEwRkT5WowxVrg8yY9vxBLMQrb+jTq0aVKs6QFkeEmykZ1SgEg7hlj
# DATA DbSk03vIpZtcelpPQx6CP/jLGd2yWm1fCqtAngVEQ9JFYqR50RnkjGZ+n81xjT/1Ya0pP8g0M5U3RG/Jkdv79XgCGLgAqYFfj7u/
# DATA gexvbHiiWYlovT/fZbnwWDS2hakkQjtXFStN25lG7qUcRvSDwN3DuQVF1Ax6CRVXdf+WYSw6YV6heJNOF8sX6YC2Z8zZB50G9uvu
# DATA xsy1ctqauWSGec6hM5jZNAr90GSxozNFYZrUJEZeESmGpvaBE1rZNZglsHVOMfltfmbxANTfNfLh6sH9obQkMjg0kb82m2KPcURv
# DATA OajTJD1yMUEXKU/bFAcDEVQzDzQyBEN/ho6UmEk3jJUzHamx+wH+KA0qOtmfQ2zmM9tVCk11kX2ui/cmBO3KFZ8dqjKOrx/+aBJf
# DATA LIXswM0+ZVhxLH+UVeVb2P4ZJEI20PB00WwZ35fmOm5N2jp5lExlb5RjTYzHKVjEAiJ5iyMvZDNuCvsKwaKaRnt9+S4yudGFkA+d
# DATA rF++/vfPOaHcKjYAaG0LQpApMdyMauY4ha+/3Bmo7eWOwByk9QmEj7nFEq1ENPavKuZHSQM19le/sT7T6CjJCbTBMfL59DwMAai4
# DATA 4Q+zbippPdB6ctbQGPMIyso0o84H0fyi+isgrTolOrfcPyxFW9BkcmyC925JvirHNLb1pDNQMwzWgFpnYKRao+EBUuscjiRyQdEk
# DATA IRrqgh98Eqi5ddX7BWDH+GEF076EuV6KwlB84ULtj4ek7X4It2wKTZmGZE01iBCW4qscen1cwAbl5VvUtrC6p/BJyWRYFzx0Ei4Z
# DATA 284lOk80YyCXWw8kaFHJbGl4YUG120RSajZx+M0mEGmzyRPgxI6RT9CCgGwKQYEAuwkxferThA69x//1xc/U5v0txV8UOJjNjEbA
# DATA 5hR/wZzMIM4Q4IGAXEIAo52zfJSdblA+dDmI0ntAFdj7SvJudsZ/AVQ5/3lvh/9AtJi/3rl39xbCQeHTsoyL3ETVDKZ+6vQOu+O2
# DATA RuPDfE55Pekh+gOOPxlmPyDwG4oHw9DQcbebQAO1b3j6aslX/2ajRl98QtAxDOVhglcqLprMzynqVvBlimNxk569+Dmgnl1oNf7b
# DATA f/3vP+P/FBc66IJkodhMbXD2jbQBwBZX19bwX/U//9+lq6ur5m98vry8tLz235Klv8QEjCEGRjX/n3T9X331VWA06vQg67uOzsVo
# DATA WJ1cj5SSHcD9HGbdrJUDUhkFgS/XVmqvr9QWFnZPwM1eFsQ8mcnoRJ2jiAjJMVyI49s5hpwiJ1l3gKFiJ8BeAWtUve2Pj08WsJC5
# DATA cCW7N7eqBIR8lLUAaAwt3xDGbvsIWmV4etJ6mKneZRD8AYbmdk31LRtihHxbiRwHIGoAWF6vb7wHDuUhiqjLj7PDMYF3APgdSNwE
# DATA RLoAYNizjuyAv6a7s8Zzog5t2en0L8SRnRC6wx/k/wH7/7WrV5b9/b+ytPpf+/8v8b90nGd8AUmvLyyojZCPkvNka9jJT1s3ux1U
# DATA SNCvZIIxR7itS+l3B/hw8RDLpOXr/O0PHo1kMRDXHmUHZIIpmxZ2bt7bwuxm9zCTJoIx/11W2qPMZDnunLqG9PddtvM64DYq4Z3j
# DATA JnRCsyBshd/ndXYnLy4AVyFVzT708GjcI3SdYTbO4XQsDfuPypyHTef97j9K/uqv4J8ap6lz4AxkQxiYkqrSVs8Fn2WPB2qC1kf4
# DATA aQ9kzg8/TJwXb2Aq3ltwpSmXg+/zQ3VpymuKrx4DPoCqhOZUP/nwQ+fOMtc3l5NlPSouyhJ07gaX1SkJjtMprglk67MSfp003ohW
# DATA hb/LaqYnCwstAMBIzIyra/TDDtzVSkRdFcwmo3Ox6jUAreYri9/fW6q+3qoe7Z9fm1TN32uT6pr5sapeXHu9dbDvPNF/L69Mvr1Y
# DATA G2X5qAStwPxDyhUxcZDqpH+kM8G+QlpAyL2SQmF6rOfuO8nqShkggBVlwLoxPutmDxUb+pyiA0Z911abptOCtHDXNSCmohtOMj6V
# DATA kmR57XwKt07w8Uto2mqtQWcXdlxeA9i6+73OD8fqXpw8gnOwrrY3jneSTLjxxcVkO8vHqm3MdJi08MCu4p1Vw+ZVtC8NNIc0eqZT
# DATA rUHyCBhOH+BGh9nD/iGfo0fJsHN8MsprZtlMhxWZvWL2l35a1iuMk+9PJfvtJchLksOTVu84a1/X1lyUBkzSJgcTgdzpaaiUJair
# DATA lhNqb9gZVAtaMIUIhw7TB7yoLnpItAlrVkn0rq3bTQv/qfX6j0oQ2LO8lFxKVq9eUf+9dnUNzzlwhcWtUU/2arUabSCOqXPWZhdE
# DATA qH63nRwPW2o4dH897A/VyAd9SH4CiYgBKHGsxCa1DggNbgAVa2ptQaTQtfUpg3ILqKd1aHAVETzaWWSQwTpIpyNaahwji0GxBdV/
# DATA z8U8xDzSShTMvlbqEO2ew5xPKrgS5zx7YvImE2eZmVmrI6kGEmfpnJdMnXlDWLY6Ml6AJepCXOH61qYIMeu01GLeAbPMUbffHyID
# DATA JVJor2O+JgD5xizZy7iY5kPVnQIO/2ZyDqCULVDz1wHFPZskiqBUwaAl/XHY0KScTCrC/xWYUEXt6Vb3uK827MmpGsk7O+B4gjQ0
# DATA hcm+1R9uEluKstuKTWovOW/wUG+ow26rc5pfl/jkqlv0FGB+1SqQc4OtwjZ1broP24EHsK8GoLbCIWDEqaoWLyXrSbtzdETwx2h4
# DATA QJhbxXI+UBRv2Spka8oVG4O9qEm4llxaTCaOaYz7pkiX/kILPJ3lQAvwgo8Afo98syHPAXEC4v76Ok8l0aizXyz/n7pzJOvXnB/q
# DATA qsvRmB0j58URfMom11ZwOIt6zBlta5uEO3HG+Y7USh1A8bFGOVYxpVp7rJZGMWmN190aHj+kBNUNgPfX80PzQrUDVqLaN0oMOXeJ
# DATA MjKTfZIsAWx/DPkhSiTzvlmjqt4jFfKbNRJ336zlgy7c62opQFQnb74JGb/eaCSvwR4PdOdKih2MIMkz0GPJyMYIrtUaDBbRNkFD
# DATA zBe1YM0fVQfHablGvdk6LpfOow6hahA9QhfcQcKsm3lSB2Ht1vru+o31nY3m/e3bFXXDf1xPVioz6tklxO47na6SjeuK9TSXAGe5
# DATA 0+5m3qtVehXUNwGulB+eZKctGrlqvVTUrXItzwAKeKs1bCmSIjwD/FYtrZreFANpD4GnuS0BB4UMYIralTQQwRnBpuV9psRrLUlV
# DATA 8xgXtc2XQG6xZ5ISeDrAZjp/R4IOiEggihB7S+S40nBDlEv8bBojlvNkvRV27t/Yubm9ubW7ee9uc/feuxt3m/fvb95yi69vbbFH
# DATA QyXIiDCluu2N+6rLWKnVFNdAoiiRxKX2kZfKgYwa9JZjl8WnOKV6A+I2U9y1ltFUFmEef/V7eIQAiuBsYEAofipgZ9Dy+Bmmcraw
# DATA DgFERVy9/quvfo3Gyzg4ow8oVMOAKz13jzujm+gNkCyrY0mMlIH6eKzMiL+Nnna4nUp026EdDkd7n3KQnVsSqMSooaLvyZPrC38B
# DATA /U/T7v6vVRU8Xf+zfOXqmq//XV157b/0P38p/e8WylF27bU7MKaBATWr2rd4owjUJ84tK2urGxjmCmRzGXDKq2v6FyiC9N/9fAGB
# DATA 2sHpqds50PY1cLfQRYaZ/gvspOZvk69DPxllpwO431GF46E6kg4o3lHXCr4tcFgvmKopfIFRFsj3DN1+0TWbNLhH7XnQPzXYp/19
# DATA 98btezffLdv0hwDy2abch20IveecV5QAURhoCS4dIUEBLJ3ee5mUBCQgFKrtNDd3tjfeLknAbQeBW6cZhfw5sYQy1upaSjfvvrd+
# DATA e/MWnyoAU+FCUHlItIQ8phsCsZgR78+XcKrUAZ6pp6XyJAoJvvTaa+VZPbI9ad6B0+rGRnNre/O99d0NB7cejyaeUJsv6IqfL8h4
# DATA Fi44Hu+08vhfJ10VPmESiRZ28sAI3wp8iz4duBRd80G4EDMWQSe8IHKtBX6U3GlNxuSYRAi7+u5vnIEKu2tL6h5TPCEnY+AR6N8w
# DATA iJWltWsYs/vgAeY+kmUherI/bJcOy6APW4VH/FNJ6csrr1HYoPyqPM90UFgvSlNYml1oZGYsjOzjjsCNAAOKQw8SPZkEneTjN+GN
# DATA 0odfk6lqeDZL55cusReHDjfF0I8wpHgS7FxbnU6cfvFcNfHZUpxn/baeq7vr761v3l6/4WxjHdlM0bKy1bv0ZicbgQInl+3f9cKh
# DATA /doMij+yB4nWaJqDocMzZhGl9KSfo0L+YNhpYwx/2gO/yrID0Y9tkELU7616St66kFsCdjVkyfZnWvcvluIm3Vuv/m2r+ncAOW//
# DATA bNaq+4p/KUKdpKTYu9Ckc8h5weRb8kxSiMKuLyIsuwGINIicTKLojaZ/SM8/Mxm8QCDvb93bRv9lQl8wXqnSBUu0b/6EFCfYD7mP
# DATA KTIWA8W5j/oV1qXOU1WFPlUta9DbUL2p4c1NrreqDFF8MC7dsBkoCqSAc6CewW+tm9O/NZCn/v3DcUZpi+DH0bB1jMKHKayOXNMq
# DATA AlhTa/gSDn/FG5ZehuW4A3ulocdiQrCZ2qbV/c7u7tYO17y98b/f39zeuJU6p47R2Q4tWVd01YrTb23fu7EBbEyJWaS30Pmd1WVi
# DATA fTw66Q/5TlpP0hvqQq3YDCK3+de/99ff22iub23SSaOuF+gpHi1lZoLRQt8HtFBDwaSY4l7spX9TVbeXR61hO2vDX+gPl6r9VFtS
# DATA /285vR4vuTXsK269n5hZhduSp7UEUkcBDdqjsbcOcEXxhr4Of98kZLEuhJlXTFrGnDSogFVAFzT8rob/hXLXQKuqbuRaNcSqNVSu
# DATA 55nRrx1lwDhmzBGjOyv2yQMFrHly5a6nePVVRAm66Fa3Tt2gH6SFQ8OWbrjW/0Dbk5h+KDimdQgdIL0CqF1ByGssATbJuPdB3tjb
# DATA hxfAhqnbJRoOvkWLjK7+oN8+U5MJn19u4Gs2ZV3vHJXg6RtrlzD9DPynfO5M2vVIv3TFqmcT6kttAPlCb4xBYVsD+byEz9VleGKm
# DATA Gf3uGuhuR0mpubh6e6jkYKqoXBv1Sa+F0pwS5ux0kRPshx9qTS3+fqXRSPtoWUZLHRWqmSX1SpsX4rPo1IshLpg961ahXkw0cH9y
# DATA fthVe1ATH9IjjH2yUELiLpUbbxhi1sbuBi0bcvbF1qCzSMbwRWMML19XAy9x//VT7eMKI2DVdDkyAAMSc103ywbwsNUiU7n4VlWf
# DATA N9aHw9ZZrZPjvwxFkJff1IZ1/rfG/6pvVedfcT+Cesqx7som1WdQbm9p/03SiM/d48X0MsZoZve3N2/qKAtdGWvXFcMpl8pGZaXW
# DATA xddXCV0SOXsKXBcDJf4EkAONdgpKfUE+nYQN/yk9jWqm8HCoJKoMohFCOhRKwkS6MNsAgqZLeFbM9eTpvtSU+WqrxvJ14DLov4RX
# DATA BlXgICtxiIe9B/AFhg8dxVcoBruiHaxYJCq+QYWXDG5D3jDw0bTDcmv97Y3m5h34byhP4dVaX/1ruxlc7FvDs1s6ZqZE6CKQG1an
# DATA MUSKwCFX6Qp+1O8qBu2kM9CxW/SqzDHhWiUG4Wa2wyyYkQoU0ebTyHnQkOIT6Ugj5y+WctSoMZG9xCvhZH16GcE9yEaCtrBI5cV3
# DATA Ebr++1I2/ylEfyrIddvEnbFMR0hcNv3oPmJrZYeYvRlC/aqM+o7+5r2HZUOZe1Dlvsb5g+LwXxSVPICYICSBMC36OaoQnJGoC41a
# DATA 2GHJDMTeVsrzdZ6h5atVQs2sVgfq9oFXnYxRNSX6HfWiGO2jaA7wuVpQJLDUTgJvuehcaKd741Mvve9FStwd86fvZV+0ZYHq12/e
# DATA 3NjZab6ldiyIt5SSEe/pxHZAT2ghazAxShHz4RYVy9qms1Z9r/hx1gYd+0O40es5Ie3j9SQ/aQ3J+yOh7DCKA52JlLfA/YRHP+XH
# DATA ghvEgk2MGceS4oRzLnYURw0o4Tu2+dO6GFka2feqAA54sqATvUBdtlPAcjDJV17SoWXUDQmdjN/yuAm/SgNfRCvqj04AC7+gHjfd
# DATA Fd/lKwl+ZDPqyImpQU2QikBf8l8xOVT1XDloHNgLRsYj7JLzFJdKTcb5ZKJPEBpQ3ctZupdKXBq4MJxfuqRZsQYkkHdlTlOp8/iY
# DATA T0HTcOkSLd8kclkWU2dh7WTFhNVxnqLDlOq6JugUxq5+wz+TShKQTYVpxh6V/r1RPZO95vdNyhc3ewuq81LrIe5AbPP9uzv3t0A9
# DATA YO6aoSYIkiRJlDCDgFdx4O8wcDCm7KlYFG79qSSLMPKMMiHB0UDSM40UtDqoKdTbH7Fq7QEOcK6Olgc6JPVM5lASLeqXexAPp1u2
# DATA hxU9dzrwSsPjP3NO9817d9+6vXlzNzLNcnYx5O9cnW0jUHR0Fa1Qimxqvq6/EfPeGo1awL0AjyKkDIQ4T3WuQTc5sZgHXQlPgTsy
# DATA /TLs52RaRJ/oGDjQlqBmvOipb/PS3iXbJkxyuRzsZjMEjJvj0o7DCGLdEH/Yd1KcIcMv4ZuK9gHkEMr6gsu9DHFStiqmTMFb1FpA
# DATA 9kq0V9UOrq6x5QC/20sp0gHymHkWBQLvJ+9DVJrxB8QT9gtkReoTtFnRH+De3g+q43SpfzH/fw6P/drDgKbbf1dW1l5b8+y/K2v/
# DATA 5f//F7P/7pz1DtXduwfGQghOIU8b1/O4P+wcdzCTbUumlCEXPIt7j/IVCnyYyOfxSFh3+QmnJNXG2KPD3qirfwCeovpC/zRh01+r
# DATA DRku/C9jLX5343ugoNy5f6O5df+GYvTNW/furG/eTRfWd3Y23757Z+PuLkY+oCACeWGG6fdLb9bJ3WMveTDav1x+M/gcX1xq1C59
# DATA OwU+VrsDFr3DbivPk1u4HemosaeOyQig5oUYYq8/PAVnJOZYhbY+PnzlNZxYI1v56OvkjeTK8gr5VbJTFuTnfZA/ePC/vfmtB4+X
# DATA lqoPHi8fPXj82tF+yiwssOLJrqc00Car1vl49MwIzKOFPYKehMYIEUBeqJSf05bAqClkLoArSiVZW1uNmicuPkD4kkZoKqmRHqqU
# DATA dtq9VmrOk3KtC3la2TTt3M4d5AD+swTVOeHTljgEEA3QR3hsz9t7UAkATWBbYPW9gtbctGYy3+P41CP4Vw2sTWnEwCUSUgJiKmT7
# DATA Fxr8vDRgoKLudkteImi1Y5Yea2/Yyx/CX2rfpID5NByV+SoxND0QjphB7QhEErawx3Y/1RL/iVa/q8sT/ab85lztvQTVczJPbava
# DATA q1eX9zUZU2Y3PZFouULq1+/0unS1qwosy9oSLUst1Zcr+E1XQJskzBn/Ig98vfq3arC15t9X9y+rR4v+s/IlmnbI33bxkbIAh1RC
# DATA RhHhcKNdagYUNOLIbTLfKTYuuVkknynfLS00CzACeDJPn9XtaP0tuLLvvpNGtt/X4QbEexQQau72R28BlI23VcG7hmeiHnNgNU4O
# DATA ZizfqH9R6eIORksra8kl+ke87QHWFKzGcpjB2Ja6uO/Qykr0Yjbf+mKqxdao5fsMiSFcTpbLcrNB8bI7zJejLV5PqE9thu96EhFs
# DATA ji7oD8kzxd0O2lelZgKegbF+kM7wVnt/WxPlze2N9d1ZFFvRd44i+mpdLqCviFtaIbEZUvrzVjFQY6MsCTE0hx9wmxV+BmNrbvyN
# DATA Gq74ffdGoBK9Ad92eseb97wtWtC/+1u31nc3mjfu73zP0XTqT846WbfNfI9XW66t9kpCTBNwScpLSIxTHZMMaRLojc14hglwCEmd
# DATA dCWIMW8LFSSDK572u/d2m3fW766/bVRHRl84Jdu3ZNc2n3zAs+0rh3HbFpwycey6i1AMyF+YLDyGe0mrgQBaooyLLbYg2aNUMEHF
# DATA DKakpY7l5DsNZB34sgy/lq8WiSdeXSygw+EdEVzogEZHpeXK8so146jkel5hs7EGRWM83qKu82vs/LWXpBedof3cLqtO9FcnQSB8
# DATA IcQCxP2bLFjkPKxrYlO9YxcpJSN2Voq/yDZl9VTGPwSMODKFsRhofrFR8VAITCrSknK/14khFE2fw5v37mzd2/HUthHOEt7uosnu
# DATA y1F13wWbt+IQLOceTBbo6/AYc6fIvqTfC74pwRBnNFVF1PKCI0IS922WeOJQuZhB0ctv6aSsR7cgkbZCvyBb6d5+rCnHa5briYKo
# DATA +S3tmR9uvTAphAKC7ndBkndZV4SeS/jtHiGP73vqXnyn1d14jcAnoZWH1lQ3sa93hH7gCEKUnF5JQqsrL8cPtABksS2Ze/JkMhVp
# DATA S6HqA972abMZtQbu3E7uIbP5wjJyTZx/1E1bJQ0GRqJxFz1nPKVu2TnAuJLiVjQGHxfcU/c58CrhW2JDcbPl8t7yvuN8rkH29upw
# DATA +QNPxVdVuVfTVwUd/XDcR9GACi7JVDVt/RgHUsKSFS2ykna90zWfQnkl0NZNF9hVGqIVl1i9kkq2Au++k+C1soQ16Wsk/JAZw9Nv
# DATA peW5GYt7OZQzR91crqt29yMKC10MlFE4qeocRF3at7TyCSMa8V1juYyTL+ZaOmkxWensI6VZZGg9XbAHlhxpz4RH1767viGNakNo
# DATA hWm40CQhkr3ry5H2qAp2cNg/urDo5LhO63yU2fpqZI8MIIGnM2y6U0LSdeFUHzPATuHnwq/ENc2GLR0loH1FBTS0WY+6Seh5oDJ7
# DATA 6ot966kkswI557v+yleiLlzwWGdS1I2RNhH1Giw5H2eoD2Qdd43TQZQX4nTBOaYd8hCtUXUaHMEkndAKRkCcOEhBV4sJx7w2kTxq
# DATA VAXxA81RNd4l8YWD9LST5+jv42ym8xQHq0Q4HrS6qFDoonrEPTvJHusGdLZSKt9pT/Q+tHYHDlshTI8GhgAwkhbchPiugRcne1uw
# DATA d9Tw0uzcVQp2N4cVmCuZTbxCyGaNCzAKyT9pEOHeFxNILQQ6FynMYSXCXJ1nI36I1yS9BOgkNUDIk229BpOYtoW+3QtL70N11KE9
# DATA u47780uM76zffXsjxtjtjtKNU58pLZj3LKQ+R9w97bcBV65t5f+XZqfTWKmXy5DF2YUix5gpzPElpVrRWf11lJBmSroXYtK+KDyN
# DATA F8f4sb47FojUxV0vPimLx1Ib9Acl1bwfKhRIzVFvv7A+PCi0HFJY3qTC8x2QqJLgO/YpwAtje3w6yI3LW9bLwZmolR92OqT4rmBi
# DATA +t6osaJTgM/htsgNIDOH+T9I08BBIXaQ4h54xb1JkPRiBD0hKrP9DxorWMZC6uMOysrGBxiUg7UFa0+73isOZKampGEMf/z1wjRK
# DATA MnzkpQbE/YZ/TBgOuOTy0qh/gk7FVg3cuKAKcyK/QjfmsFHN28zd2fnOv/Hr0vMcLCaFmFYo0oN8kfWD6g4ZyylShYGBmRyd49dK
# DATA ZTjNnY5QPa7mjp79eSpdrpfSP4CKuLHUfw1gRyjlRU4aoQLHGpvI67TV6xyBFMIpvqyH4Z7TvWjWLp2RCR/CxnyMS885wTCHpNSD
# DATA RM8tz4/XZgLzJDFRUVmKTHM1MgkEduxtxRxzWW98imCnJU00dur2vRRkI3SBFoqPULtuGyjZQ7ccbygisgryiZkAcWWBjsS44xv0
# DATA IrKIaLRgPgvaiFNWKU4TjHzOtQcahYXptdvJnP0lL5VOO+fqLbURo5VnG/gnxAEGa6ipYwhu6LmSm7nOiy4VoTIJzlUvkhW8mZ9+
# DATA 0KMtd9wjVf/CxQ/22NzOvTjWuCqYqrkGXHLuC///gEx3/P9OO8eM7/e1ugBO9/9bXV597YqP/7K8cuW//P/+Ev/71iuL43y4eNDp
# DATA LULQxOBsdNLvrUKU2L3BqKrYBCezhdDRVs/CZQa4pA50JGBxel6B7E7XGh7/v+29e3Mj13Uvmr/5KVoj6zQwA4CPeUiGjMgcEhox
# DATA niEZkiNZAREUCDRJWCCAoIGZoSnesqTkxim77Dqp+8etU5Wkcu+p8/dYlqyRZMlfgfxGZ6/HfvbuRpNDKU4OYWsI9GM/11577fX4
# DATA LfS3m1NegaNj8sYDTQasXOmJJ39TIO/P4TT40m6ACfgYSOkgkWTAy2+2X6DpRTh36cxdXiiabkRDKnY0HeNPnK7f3hNsL4mEsMIA
# DATA yFqV9hCftGK+TKstFaSsxhUKWJKnQpnHpgJe2WIiW+JVAlqQgGVwN3cxxqv6LDzjVRkqoV9N2JJNHTTH9xtdrEHQvwVGctgeIx7J
# DATA ksIjwSsmJIm4AHuiztcmj7Syy/YJN90eoNAbzBRBVnYg7o5r252NR8F1F9MrlwannJNMJ1KyOjGcBtstSvbQK5swG4DELxpMacKm
# DATA 6xmjIu0+HUOZVjPUatykmspyxp2t8d+SL+ZOGedrrI7DYKrHYmXWYBWaJ5iixMmR4TTtfk+ISbFeaG7QWcwRlRh4eWmwFLqsYmll
# DATA OMVLLWephcUMTKirlv6jlI1JRjvos87NguwNI4ZQ56WxE2KhnCdW17cBZMV4JImHk4XFUprds3fYKZbTLmoo2QvwB3qrqU7/UrVM
# DATA OenIad1yirZONVfhgpwKenLigJ6cfr+gJzkcCelaQTe9ZDsrM1GVtKs0mATv3LntdLim/a5xqN5YKKZbT1RKpxRuQfNHCf8mQ0rR
# DATA XMB/DZIChdkTMQLAqO3VWuIw7mzcnJL3PtZCLedwh5pNSPYS8QV8IlEq1imDJlIs1do4xBEXteDEqk80DqPTaF1zsJsMs+XgA1Hj
# DATA 21sb6zut+vqqvMYm3ifYTshvf+q2aMBVJtqkbGQg0rWMKEG0P1yeDc45QYdxxON9CY4KaPNCMsOg/ILVTqrm1WAVWYbERIvZ96vd
# DATA GQ/jOMAMBSrYW4WwTYYIeN5B30pMYsmF/Qxg+OGWfIVjbQmDQFynIJi9CARf8uXsEj56+2ivdzAdTmOOy+Uo2pg9meEtqaE0BwMC
# DATA 5PEGPm9cqzE9UsC7/3DMkPwFIxa/YJRz4TlL+2D7kJoa5MTgbqwcZyw3VbKZ6EZ55s1nZVGBx3rBS1pWo5uxsPb9qAS267XqBfNQ
# DATA tyfMffwxoQn1t15lYroU8pWqBFgXgGY9Scfu8rJutTCtPrJnqYRTjxOcMjZYZY1s0oT334I0AJbfvVgt0/5EKwHjiIAVRTO1kVqj
# DATA 15EZjWsxMw0CLmgOwWYNUzFaUuePEUxbFTV8OkCDHxZZGfNDVXKpWWhSQszDzrjSG873hxPwo57X4cIJOBjLycUYBCJlqGvGzI4j
# DATA IYD0+BxlN2qeGlVeVJ4/VbsvqElTrysRIdlIK+Q5eft0NvVB4fn3T3Qb0z9cPbOe4pl0P4mOwEHNd4Z1IsgLCfABiUcgz43qggqc
# DATA p0ByqCNpHJZ3YCKhBh5eIGDXzRBUp90uborOKgPil2pVKM3yeGBvDHoKo5lrfcF/um2suCp7lNH8ovICJ6gQCDYWYjckBEVppGbg
# DATA boif7poUlwqNm8ZLTTKE1Sh2vNMeQRax1nA6GU3lxQnhTtUW31hQTJP7Sd0CRageICMHK8f4k/hrnSmgasPWBjQsczAF4QhPkYyR
# DATA CV+nKP8yEEo8GdJPhEORYCgI8XIKdheGTjG8TSnxDPp+YaspjSXGOxlAPFE7JuD+gp3wKIT8btPOYWCcGCBz5vkvzj4FnKTg7Nvz
# DATA j88/wnSbkJ3z0/NPIHlmcPapTL0ZOlDz4EL/wUCwimC/38YeM4LTR5jymKUOfllCPyEw02dY7R/OXgB8E9XiZOxM1gWZQsD9Zgiw
# DATA J4Ne1MUKDXio4OwL8f6fMA/oPwGIebKMlfaAIUYBxEjKONzQbjs6QvNYyBcQzsrEn/rcVybziDa7OhmqHnz/K8wR/QvMUPoxoF2J
# DATA kfEnRhU3PANddGZWUSPaZYEYKUMh0T8ZMogCBFnSLXUc7g0kEclLQGgMx2WCb8kBeJHW1N8EJumcPQ/dZKryQJFMx1vYD8/+B6XK
# DATA FsPx2dlzWVvhRC250yKTyxeI8AUN+yWm1H4OwPglatVnwUli+Z5W4SL0/7QSmPm6GdBeUPWvRIHwMiCDQWbY849tZ1y9uASz0FwK
# DATA nUSA4RQIowdVLKZrViIWJAkp4zhr+YJCwNCb1OBhefq59qBzaJ8YebRhdgswvM8xvS6kIP/9bHS0FEK3VGgN119mZDVJxj3b3JH0
# DATA YBi0hmNhB5AUm+YoqEelDk2GNsKNQtEy1SXUa3b3/18rP/CXigO91EAwdShIq1Igu8NoVrTuy6zC8eo9nV3RYSVGIZpoSIGu9bBi
# DATA u4N05jgcCPQkh4MgLsfoytoIy/v8JtwrNpsSK4StFxSn1CJrIENjobKQL5GBt0VeiCpdOOc69e3PorJ+FI1qhMwNXzWKlblItOHB
# DATA l2UBIun0r7lUoGrdel5IJGtxmJJZ+CNpwdPxSskQLVhhicWK0hM/q2ZMP6kuVS2Jz6XxzOApTJ1SSzKX4lxakI0tLRHBMARaeJNI
# DATA Ugof5fJgWEbVwAjTFahrABGGfAjzudLlfXBNxD2LPURghkHsco0Vjhg35/jmWa7ZTugNnnVS1+w/i5X6O16ctEnaq9WT0CSPwDJn
# DATA YuIjF9VkXqxQrgPYTW00/FkQ85ZXLFjsKl1B8fCFvdqKrsrcA6DGX5vWo40QVyN50sE36y66+oV7014fhB/t7qffviAcmK3BcwHB
# DATA ZkO06YpJSy3rdAruW0p7KLk3rKhjnVRhlyHbmCjfcwo8nbPct3AiDR5VTHpuIbwl6Kal2RQzD0rLaWU66eCU78OVQvja+68dvdbd
# DATA ee2d1x69tv035Nvm9fpqVN9gRdMFXLMQ8SGQHmHgkEVRqLjWaBzZpYJGjwQMI4jVOyalwILWr8pFCFHJZjBnNVCkdjqX9AjBxpVU
# DATA C4pzWY5k1G4ifelMlu9Naa6w36VfzO+k1sYaKXXVGC27DiN5nrn4nrbj1pjgOUWBWgUmcT2NXAnqYN7CUAWHydIprlxu0wGtXP67
# DATA aQ/T56rxlszSDWoyy9WMTzfAw9gtxEx9cjRLMpizqVGx+2shjKbClnJABlsnBk8IREz7lBtJJHT7lRt7t2SkPDBwYaWQm1ilbO43
# DATA 8S1Za9CqOs7LZmNMyNkkVqbZHActM8UvMoVgbDcqXWya9cSDD+szgTgOq7JUVxHjZeANb4lNM5agK4Z71G93BBMDwKTwBz9wvP1y
# DATA 9T2laWb+KxMc2TPmpEtV2Mg8r4aCppqu6tGCBtlpaOarM91ajbFy+IoqxINhklhqMyT5hCorRU73KPG0GK6ThDZnym2Sv8ihSYwD
# DATA 9KA3aXGjJQc3ppaGKCm5F30za8IHOuOGhg3x1BOvmFqyhXJsRjFxyFMFvRpsT4ajEaKkHUgk2pguVYLlQDIvTKTVi0WbObssWpbE
# DATA WTxA0FrpTiVG8BmagFfvVxJzS41WGjeUe7uR5OTih5ShPDDENwVllLsUQGwyVdSzNuh19LiBA1xyEzCXu/F60u+0hboaCPop3Fso
# DATA +gO2PbuS6tol9yWriivditwtj0bsJBl+dRi1+xi9nb1LvYOPmVfgkWnsd2fOt+ORIZEbAOpa4lshXTl27Qlp5aeZb9Bhm0w+gBeX
# DATA vm0kNgwtYGMZyFVnO/Xy4elflGYVjkGsW0VwfVByfAPKPdJ+fctnrC9QtZcrn+QMlUnot1XuiaX7gW+a5NzXxNocyFHHgLzM+ZMz
# DATA Tyr2rji3kbJc8KFu2qQ5g/TvM4+TOjfB+S9B1xiYmtGzr84/Cc5+D2dOvMS5CLwjgAqQwlIetHWP6upj1Bp/ffYtaCtBcfxHUBl/
# DATA i+ryz7gDv73QzKRoJnKwb/8e3Oq3jyGDBylnrl6nwpzj5k15ttBb9NscuOLr0qkt1CRFB1Prhd8tv5yUOAFZBEPRqm2XNtn8W6pG
# DATA 5bWDdpzjxn/gjkXe/qQohKNlQUFujWPMHCSdlSvL44MpsLNNvFOQRk7R91qrJbaNVqtovAkmxlabXymESstPMP+gDqkBmcSdIScC
# DATA iIW4Ii1mqK+UcgRpPaN+l7ScFLZF4hObZeEXWf3IxsaaL8K6QXOctLMjiw1VgFMZjijwU+aEQcszik1on8MELNNx39T4ebtXRsUB
# DATA tjJjEMplDJuB6L/jUVRTCcPQoFiT7+AfeCvWp0r4VTGMk4KTqrFLk5npHRyWkukeYXEAfIicvsRu7kh3eNOwftt+E0jR8hjlbyPP
# DATA qSGH09S7fAhfpemyZCm8jmOmAiTZWLAA/rfG7R+hay4X73qPJDZO10BHG+U3aKASbP9CfNarrKYOaW6jHkzVVINkRK1v6G41s6aW
# DATA ky+aPM3abaTa33yYiqYDHX7nkxx+twwAeEWdJfCXMgUoJb+mnpZYJWDeF5PWQrtHq4UU0GoBU2m1Qo/rKbGbVC9JlZnjJ9Hx7Lwc
# DATA YEaIHPTXMbgZhWf/hlv557R75zQIWVZIsCu/GXhMpqxyLpFhlHMUYVpt2NG/Pf8tVAKFkUEVNvkvoXSovxIISnzOrYHESFj1p/ju
# DATA R2jJQxlOyAQo0pUC8dpHlGgJdOX/aOQMx5a9ANpFWxbWCQi0cNqsQXgGOQ0YpHhMKZEKi/81AriuMv4LD6pXDv+eHf+1uHB38a6b
# DATA /3tpaen16/iv/9j4ry0N846JOqIxIXCQdj8R/xW/KTYnwSz3ehNIxSWdHFjai/PFgCVR42X2xBb7J/iR4i8fEYbZF//s48MuZEbG
# DATA NvrjOjUWv9ZtqcRuJcN5z5SaSpYXPMvLPQCs6E2OyYBbtSCf7Rj3Qri7EFZ+NgQHeoiehoPMB9KnnTzaTbViaDgUSbtrsaiRjaw4
# DATA +UZ16U5T4Up3hmNAUNUwQBiErj1aKa2bAYeg8FUT1qY4lOInvZQJQGpmhGFcg636g7Xtna33QxvfyUR2onIP+sO9QnhTYrtansnS
# DATA I8RT8UUqNzwGLEHNDh6X9UGySdTqeCY4T9rcB1D/ysbWajIhM5SUCUWr5izpiEnu8p6pM6Bx51Q/4JJ2pZFO9uq6Z0C9oqwREZLE
# DATA 3DVpZpOUYbKi2aC7iZ56M4qTK/DT9pOo7LWHElwHPAhA+7zEvA18LNgT5Alqop0bln97QHhdcJQ5zdNHLbC/VEezjwKcG2LQ+zuE
# DATA kDKwXpGCIRAACjMkfXzUzFtkEy7ZKSwUS3rFD2Np0vTOxgbAV76PRL1tu0VRGTJul4+jNgYZbqHtbhl9zLWL9XA/IB9S0vsfoW2A
# DATA ubcMQxEHvuhZuyMpViatIzbsAIJnLQRF9C3HuQzZkXndx9s4zPDUqDt9ldhgocbTHurQ1c+EsE5rjnWYkryBlfawlozirRWVqNZ0
# DATA KSgZCy4snib4F77sjc4wlP69bmxYLyyjQooFQ8Y/FO0AhYGg5JhSb9yT4cyePPbt8j4EDZ8sLpXu3TkN/Y6JUFJeFr6ysb6zvLZe
# DATA 3wLMzvr6zoa9kShCvogR5SY0gFz4xfCQnk4f8MV4DJ8StpuegPkUjofBoL3hfOaDPv24ihWZUcVFQkpOk1GxKG8gs7K4lhFvkWLl
# DATA 0LvjBYJlPGEx4KVPA2qoUGQcgUGoWh9lTEWuGB8vPJBRZAVy2wliSMYlNVRxTTOG0zEceBQiUg9SzAH0bI47tyi5H5FrmQoYD31o
# DATA ct4+shNjisfznA/OBj1M2AsA/rCYH596gQX1ovWo/P2WHzNlihOb7MGxTuZQyUbj4dR4YrNRWWi8vZRopA0yONzEerirKdGKXidr
# DATA GqmUfiRSiaYaMBNbm4J0wDw7AGQSZ3U9VbxGGdcBLnPqHsYVmQs1HJhK4CQEIeZlYcm7PSkUs7AS86ZMKfhyppixpjQy5HsPlxPP
# DATA Ly4sLBSL2fCJ2QO08Z7YQvy5kn3evzlyExdzgrwTs2vYcmDTcjXkMF0hEKBD2KkrZVARczOTJedSz/pkmLm5h/UHyyskW1Ka8+3v
# DATA eP/LuwVKDAW2d2CgLoqpFpACdyUlu5zO7Jpjt0qOhAQIno5GeFie0Yi0ltJSSG2hDVg7s6UXDTctKiyKg8hQ1rTGkRD74KwgXSOq
# DATA 0h1ROk1ke+AVk9K9xgtQ/mEzIArSA/8d3zFl48VoLzAn456ZVZd27TDgEDIy1eWIcFYKrJZpzCPMaClRcHizhpcxwzAMT520tGg5
# DATA EHhcVKacgrQG09FBTipVsR3qVEwmyvE8oLa0PKood7t62QPKd3w4uczB5KoPJW4o/L7217GEeWOhkM+a6dOz1jUwrNKAnzxDJIrK
# DATA gTFgk7P+9YrTCj88j5YFkg46s5qn1gDV3OuaeFz6bjFfpLqXx+fzPbtERLrJQR3FJG4W9vpMkfFhjJ1Fmacps04cidPGBU4a+U8Z
# DATA lp93I5mP5oKnj+TJA8bU+OnwM8orQKcJP+D2ZY4Shne40jKOCzMPF865M8fR4iWPFZc6UuQ9TuQ8SlzdMSLzcHAFZ4yLny9S/P40
# DATA eczlPInkP4V4UEJMJAl95MD8F65uWjtyiZuClaYJ7uD7FnXjFSWOoSpzhlx5erUQFiU1vLLJGtWC5LPIFclUrG0ypJYEV918U1rT
# DATA mqlccp+DM8LyifSHwvyjWeIFUtOjtQdbyztrG+ut7Y3HWyv10Aq0ld5JHH40IogbzdTF3Orn6ZI7Xya3H0GaDYKFsoyWuLtB4VqP
# DATA zk/aZkG+mKD0V2o5uHbKAOByUunfHq1tP1reWXknaUEE3TrXL/gyEjdtMNLlimaHEGHzz757oWRMPdRRS0CyQA3ynIiudmx9kXWj
# DATA DrSlTTMW1lEyoxu9ZKZGTxGEllAKwlnKI7TSqXbVpqcZs07Ky1jnMHD7Uk3IOI4FKrvMmasBEreREbm+VV8N03FL8xyaXCScPKO2
# DATA Xd96d02twldRoIgDsf+j2atMyFDS8kW7eQxxcGIIgr3x8GmMyuvRdBJX5hKSTcMTuXTTt3CaiXSSPg3r7MzUlzDhuwJByl4ltTDi
# DATA gsyZxwDNLSGTAxHQkkgiraaBeBgHTd2TnMi2OuNeg9cTtpQFK/mbIFvMBcC5AuaSkkoarogxyDUnZ6zrWg+gefSjaW4P3FZM65xF
# DATA kcuP7q89eLzxeJumZGd560F9J7xYjkCj7zpR4IIMhE/wLifXFgoOVESIIXpVT4ie8gTQViS+hGe/U+UjMwVBWIgCXN9gerSn1Blo
# DATA sUY+EjAwGmOwQe1vKlgRiQg+isaAoxAjphAijuGixCg20BgpszV4HGG2bSWSYwu47txaif8kygjLEngV2ghjWSXsikZlzORzBYTB
# DATA CJmgbBUhq0pA7UlnZDwFs7YH+TIHBxq2d1NMnzh/49qCyYUW8UPQKP4aM3SwZZgTlZX0A+D9pRudAU4JNZoQoJxdpCkBP3v7+xGq
# DATA Z9Y2delHEHAJYJ1BG9tZCdZxhxDiHNBxe2C4K0KO0AjgCr1MwpEhnfWttS+J5T0TFc/QQKRXMEt9IAVS63TBXIT3SEfoMG6ih2dN
# DATA PZkUHfRjZguNV1N5GBdwonweWSegHB6dxadLTYQ6YdK7ZOBZ2jF/JiCV0gHM1nqcXo0A/WqwI/ikmhBYYOTkI/mqnD7Yr55EyHrH
# DATA 8WFvBIi1A4I7kgetLuNPJixLvt3CHFXvnqEf8O0cObG+ksYDT4Z3iKNoQzxvazJEajFIIaeZQC+KSyCNzqXgeCrbDxt7Kq71RyV/
# DATA 96ekT0toXyM/LePKcOzYKlVbXrmgfcktypGzNSJ4OshoimdhsZjF67yCKDNMSd1FyC58Ce86ojwP5P4sYHy+aMPsJDObmVkliILp
# DATA shkdSpcK9Ieyo1KrzFzJdkxSHn9igOxBPg15o8jb1/RNfAlxT/dCinnSEc5w3TX3KCmJJOcyK8zePce56C8MNEm1ZCzbnFaQlzK1
# DATA caWXiPInkBm2gNNRynTqdC1D0sM8ubkmDz2JQ3oiTamUZuF6Ygklw8zJr9ZwfTUOXSltoFd8FWsxTDpHlNAk6/HlnbXlSy9Rw9ks
# DATA YdzQUAwWsdooMVyOF3vGkHATL6FqzXDyTEdWwNS6+kG+DB4iMvOx3Xvec7wtmr3zzPQnyeVFontZUg0Kp4P2k3av394jkJUwTR99
# DATA JcfJdDU1tQuTJ1IDQw7OFpf2hsO+6Z+ujiQZ5VH0cpX62aiKA17T8V/HUnUz9a2sYrX/TyrZn3pAUtUput09ZkgYBbK8JDFNAKyB
# DATA c+7iFnE0FPxuOOh1MCs3P0+QXYcAaJl46EeqCB+Iln+5XHip2H7+9unQ8ezfitDAq+8nF0xRSxtj/TQQko1ckXg/Y2VCaQ5aiRca
# DATA P6VLVjnJdtjrPqMZNnJHFjvWWKASCiNTvbq8+r7yEeJd1VJgq3ByrbPWEeZauEOcAxNeOzIuSW7WH4rjdH599cZmnawhtto6n55d
# DATA oz1YLZatTWkRBSxnSSaA+mALJ45E0rQrxCB8qk8iQ2ClWIDY7FG8WVxYUIgTnWF/OPYUa9qJDZLLaqtqBYNVKHQLTxvlhEmdTzEp
# DATA aiVH85Uaz7gpaEmuJKlKBV2Yu7Sh6puIEwtp+kCDJ2dXgZui0XYCoSiArtibiOdYHQhQVGBCjEag8cHMpVLZN0s++LPFgLWhXzWG
# DATA qQ/V1TSqeI5c8uGZdhY2c4C2YHtt/YGEb0XNvdL3maTI6q4NjGMEy1W33QcjEYufYBpEREmcJw5riSuB1OpODtsTQ68AU88lYswo
# DATA UAGpJA5AFYZ6hsnTYVkShM7oKG0tbZkMB0miwriW3e4xQjWn6grgrLQiHyNRRbSqRRBnNQDBFPdCKa/SDFhdolA2dSi3gwsNEYC2
# DATA m0hluI+Rn58kLNtco+0qg+5NspWecELrnlYF0LJxxCbzSC3WEy20mnsIFUfD4GR3QKsZs/PymCTOk9XbC4sLu4NTM+v40VAcSim5
# DATA EnW2wd1qUlOeCPI/ssYOFyQo7jlBkekrW8JsfezKSwUAcgvviKBjDVMTEPHzDEKDbxAoIA+YXSqSO5c7H0068/jcvCYQUtEBOVAX
# DATA i2aKGEU1+ju4rlC37CnU8McYTCx4V02mAYbK5bxodqtKlFN+JUSmKYFXuhTO+QGNfAN2jLZOKScZg6yP/JaJzCIoIW5RuvPTopMl
# DATA i9+0DjOYG6l9JL2hTMblyd6dwsHeWd5urdY36+ur9fUdyc+kNicHZHRahnrKTW9EDZb9aMf+LPUXwCpWZ9ULwBC7cMNNHaWK06Wn
# DATA qmpof+u8jUKOsGm7z+hYtJ0DNqTg3kNx5hQHuDfZY0nukoEYIdNf/VU7g0fAEkRwBJnKSLkSwzFAMPL2IDAGEfdhrTRWfAJa3cQT
# DATA 4L5ymmoYeYjMeYBRh2KaqcVIgQZKCQfD8OIIyxrWJ/u1/M/PhmNOfdMGZLYh12jfTQ3JzacGvERsLzn8t/staoAbkWs0q0gWHPVb
# DATA eSg6eZRUiSrQPiXEV4f3ZhWnz6snQBVVMzaX15kOyoUnTou+9XPK/mCAGtq1YK3/4yFuU0kkN+StZseYS9CBOikY6EV+UC8HFzdl
# DATA dWSQssTNxaShocrgHbXYUctF7lPzoGI1yPOr255ECSL0NsfnT2byXQ14yKUmjHGJSfdqsZPDz+fjm4mt8ILlUPoqPD5gyHiyQN65
# DATA c1C8mW7NQ/3FXIbHrfqjDXF2R63Cysb622tbj+oO+Ia9uKuO6zitd3uPtt9wlKD7fjnI5x2O2SoTSBlNaykr+VXaNjnNZSYEhdsi
# DATA 9TKK39IQLq9y7syDKKWNZFzPWZXROM0aiukAoMbzkuUUMxOrOMOX8GdOWRreWFmVNdYSWgA00jlPhUIuHrfVhWJqXC2X6CGlZNsh
# DATA ey3IEkjYJoUbt8EglBRym95RB71HFjEnN3K9VbHXaRpWqrFHlgyuZAJXEFiKQtBELbfcB6S+mNX7HlxVCNohBurn5rPwVr1r2WQh
# DATA FxmKGevblS8uUIs1jk45LkBwimjiqcJ4ajqgg3YidoMOMzZ6AQcSJQxe3kiqzF5yTznfBFodHBt1us+VPxJjpmLr4tC4mSEZJmxu
# DATA NmQujKQLk2uGEmiqVxYR0CV2czqdyq3f4JTVRNovxRir8m0bGikNjENLxDmlcdtrypXLFYm+JAKY6fOfFNWLdj2saDLx5KXXuyzG
# DATA iAPwIewoyCvrGVNpoeV10zWUskWZUcdpc1liTq0VypvtOGbHUUkQDBaIB56O+A0jLX6jPgfxBDvSOBCLadDZtJU6OcM/ORFTm/DI
# DATA yeWXUbzoxLqu2TLbFttcreCOfKtCxn8HpiuzaDZEf4duKAg5jg2eaDqxthi+Y40DXKOIMIi/ins/j4K/DO7dvXv73kW80evr7xqy
# DATA kHZKBU+OHiii+4Vx+LeeMPBawQgNKDdv7Vayfxd/QBlNsvR1EEtSeZRATFIOmzXLYdOcJsdB0968KGMa0bXMB7byeHuntf34/vbK
# DATA 1tomhght1R9v17lvoA6hogXj2B0oi97LhcOQ3dMJgTHj2TkuyZLZ7ceLWiqWl5Lpnf/TmmlyqBZpGv256Lx2lSwbO0NMaCBN8wCT
# DATA OdDW6kRLhWGidwPGizKGiw4kOtSOvX1dnz8Kfn25KOp8p8yUALmUsUkicnBjGrIhzQY3oOlAUNorwQqDyomkMaMn4oy8Xl/hhfzX
# DATA j9e23NNyWhsSzgcwNd08YB22vv/CWQvpNW/OwkyBT0t+N0/EUauq2owHL08iLfvEmIIe4s3hcnqakVMtdVIhmXOOhZNwHpODJQSO
# DATA aDxpMa9tMWONk5HJxC5KL5Fs0LXmpA98wjzgMpvT5MvJLaHBBNQ0cvEoDwHXmUyOx2MaiHepNCR6DzZ8Mmm15z1eLKsb762Lhb9a
# DATA b91/uLHyk/qqGC2x04GwjqWC/zyYjvHHnEvnvtye+n5ads8UiknShU6rJzd39z3Po5kp/Ggb1A/zRlBMzxB3IU9AlMbM1UwDVCy5
# DATA XVHNNFLM8QZ7mZyBaaX7MkfSyZY7hfbTfImm8tjz/oxseNmrO8ci/i6sWpe3Ul3YHpZl1fqOshK+CnsxZTyNIzGL4kv/+E089Bnh
# DATA RDIaJo4gPpvuDvt9qC8gh4LK3H96m4/PonV1tsSrtw5e0jp5NbZEa/u/cttXcuu9ebNwErqmMImUPWt3QpaZFGr0kQucM2ZZ1PJn
# DATA q7y87e0SdoVMS9l3nsfL6xQ5K/Gk6RR5MfvVxe1iL2OuyW20SGbVy1C/J0MqkgYEy15m38sywHHhyrCG5eR/Pc1YeKEBTzExGnDy
# DATA L2E8u5wZSWYK5FqcjMuZefeuwj502Zx817alDNvS952wMJXRmfkKia6mY1vD6Aj6OvYvBcWTnkrF7+HwC+kd4mopC251RR1/aLid
# DATA +2wHyRMJgkEoHSm5xNbIKWX47LgWSmCTcDZySU64Esal8GFSzF3VmTHX0HNIpGXIsGFkckQdAyO2x6HSHnQOh+PZTpyra1v1FUCw
# DATA QB+S+qPNnfd1HGVPwgNcwJZhWWWUVCchJYzOCJEfAeKKBigr1vMSbUZbCTjtqhgZRTrKBzdfKMzWxk+NQokkjfB2GavsDxy221LT
# DATA Xu2yp255aR3deLS8llBVot06P4IradJ7/Qmdk/oQO10TBVQYT1oePHkW0aohZ1TG+aJFzZgiBh5NnsLIzxyb04+vuhWZMyfRF8TM
# DATA /ZWgjlb9p2vbO9thYimS6oZZTbrqhdifpXfp7VvdT1K56fG7rGNqxhHzxKA97hz2nkR8suWy0O02GA460ZsyAb2hTns1mA4QOCHS
# DATA NfYga0x7wHEYERhTKHHM3hiWvXby5frSVDKqYRd0sTaKzqWjSbCFbJAE5wqwPRM6wlPMZZG1XKQK3CfkoM3LI/zUcgbTz2d3vURw
# DATA XK3hB8ZI6Jc7h+LFAr5XzMAAt1K5iUd469D6e4+ivnY4mYyq8xrovXp7gULdfA/DNMtlUBlrmGCfDilpoS6Z7bYAaU7s+F0jOrEK
# DATA nlWC5uMy+GWOIgrOFGIqqk+qQcNyB1FVFR3FezhCXCDx/H64uPR6ZUH8b7F6AldPMUTG1dQT04E3ThywCBK3yuNhP829xC1peHBA
# DATA gc0nYXfcw3TEZKQsSx3QcCT1hyfhUftZGUzv8NDiwhHpIJ+Vub/h7fDUrYBiTjuHUecDLGEixg66Gq48WkXpUlAd8lT8dz8CJIUb
# DATA PO96MGAU5tHYKmTleSrzRrEiuM+gMK79pQw3x5So48rwg7cWqovFYqWDwAyFovOEuMXICaJAIdFA0+8ik+fAZn1B8DbgUuLC4hIF
# DATA o44nrVE07g3Bky5cWojD09O0zRVGvCEnSxzjZgJ7wNGOvtoW6hMZ5J5wIqJpSc4zRcfrpvF24LaNL8tgCYZgUKmzLbUJ2Z+tN07U
# DATA G6IVp+otaBJkz4HJ0v6G3AUuQDfNlS3SlLXWQtJxVVLMvlzcWTHRQcPALiPPLCZAF6tLlcXFyg+FiDLqDaIwB1NQBk8YnQcbq/X7
# DATA jx/Aw0di+Hpwbpt0RrWFEEdR8oPwjYXqG8jw7ty5XRX/GV/np90RUrGMiPPxGz1M6BNW9UWmVcdDJVOWIQy2Og//6ms0MtV51gNb
# DATA 3us0ZrIJNFK6JEkWZjl47XQWTyZhqiyFKXFYcNX73437ncO9bP/iKoKpFJKU4piw3SiA5Lx4ule0ICvoy+lLwPSkegSaGrVMZWiq
# DATA 3j+HBrU7W6MgD2e2btOriMptEzt1I5sIWdSGlGO0Z0xeXuWdfhwjqJBM6ltZHh9MYbVu4p2ChL4DhUGrJWav1Soab1YEfbfa/Eoh
# DATA VBHuQLOEulxrhEqfXtYw0ATSgu79IUH5TPjQw5oMbX+ZjiPFl8vTcZ/v8GmgDMDkuIOBWKX2buVPiUcVQS8MH4EnyTIHrSLzmsZR
# DATA GfiO/kUlkWzkYh7IrdCH2dDMGJlyGchXPA1RuLVNVIFJBxhDujSd7G0HohAlekQOTE24aw2RPR66x7KvvSM7DSkV9QzLZKsKdY4M
# DATA KCbYg7+DIIZq12NxJ0aTPj6Lf+DpWCNOwa+KDabgpRQXZQK91rrTo1Fc8AKMY7mk4cCvBp45/jb5ZDSIBXm12nGn12OIaZbl+1kt
# DATA jEJL8YtGd3yYlGxiBtAVTF8nx1wMnr4CLyd5LjWNWLXAaUHJ1naBLyZqrtz2FNVcqFcdC54eegkUP2uI+byA35WFjl5KdZr0dGrG
# DATA XOCyzqAOCQCmWnuZCXd5RkZ9LnizO0qGvo3Gm5Ujl2iVwbYyGmTgBbttgYuXr1hzSBPAxO+BnnMU+JdBmJntkNzd7b3UXV+sVmPR
# DATA oBLWbYrhy6xUWcZAgsYjxPOqh/5ZSIdHQl054RwYavHs7spN0ciczAr/xMSi02Y370LMrlZvwFVH9AXTRXbVF2dEs5pi7fgJEH3l
# DATA DJ3SrGL6OiH3SkptDzFtlh+ld7Mtnl5i7ejtOQmclLBLJHuhhlOaKBoLzewKDREg7WxpkLv0m7+K2dLil9tVjWqUNk+yZNNSLhG2
# DATA sklOY24JUVc0rIVmo1YLm9RqwTpstbhFMMdx72AwRWDFAnxt9yvbaw926luPSoH+/c7jTTPRPF2nPwUqoBRwKpabLXESO9a6lqT/
# DATA C8nec5d2/iRxYfs4FrRah1q0KydoWIZPotE42u89y/D/tKF6rTS9CtQwV2JMT/PEUTjGjOgu2nO6VCNadPbPwdmfzn9x9vnZH86+
# DATA Ef9+GZx/dP6xuPBc/Hxx/n+ffR7A9fOPxWNn3559dvbV2dfnvzn/R/Eo3P9tcPYV3HmOL3999qISnP3/4pnnorgX5x/D28/PPoPy
# DATA zz+yngvg/1Dxi7NPz56LJ785/xVU/vfikS/Pvg6WN9fK4uq3oiyo6fmb0K5Pzv8JChLXPxXffyN+PRctcBr8HBssyj/74uyP+DIW
# DATA UHFP2aTDXV5ZqW9vt95eXnvIA/JvoqxvRaM+F3+/gtJy9Zsr/RO+/KV4nioNzOLOf40j8s7OzuZ2WY9LKRCPf4u9+EQU+Q1//7W4
# DATA Tq99JCr8jX/0nsPoBeZAOcNx/ivZgT+Jnx+Jp2CK/kUMHD0Gjf1KNd8as/NfJcYMXdZbb4uxaj2C2J77YDBae3d5p45D9z9TJg87
# DATA KNr9B/gpp/0bGAFxESjvOfSXrCzYOWgEXjI6uXBvYUE0/f+TxcoRx9/PRcNFjxMNlgZJ3XBsqEOi35797vxXYm6JBi9ClgE2DwcN
# DATA B/OP3KrfYX8/F18X7wU/6d1PbZiOD/C0K23p/E58+QLa+Yl47kUJ72L1XwNhvpC/n/MwIgFWA9Bvx9V59jmMnrWPRn30Bkw0DimU
# DATA m2Yxi/+HahCtEqT6eyAeu2VY2ediND/Bij8SD2NZYt741a95ur4+/zVQulsA0uifsCe/PvtCFPMljkR7OhmarTxNZ8qSDaILlebQ
# DATA Qn44+1dRMkzTc8ElXiQYh2el8GR+gRQIK/GXGctafP3vwdkfxJz8Amn7a5yJr8RT3wjyeXH2e7xDdf8G2Jko6yucXkllgqv9ShQp
# DATA mgB3xT1BlB9XYNP4i+vPn99n0hcy0PF3W8eC+Ny7cwf/io/zd2npzuI9eY2vv764dO8vgoXvYwCmoHoTVf4fOv83btxYicYTCsWO
# DATA AnZSAimc88pq4zfpFqOnwZa0xElHLwqTwKDt3hGeZ6U2WP6mgkiXJ6/B+Ul+H8ZzGEcE1px+by/gy3C4kI+MVWFapFRXjtVXwUJH
# DATA cL6YowJZOpYF0lm6ZBm2WnQxLgV4omEltzgKDOK4X7gJB4MSgpxyWO5+u9eHcxsz6VooJJHPgUcKXvcL5IeSF27WxUEAOK/guS/O
# DATA /565LbBq5pUsj4GwgBvHt/Cg2BlJZLNkuBfIbEUVH0NR4qmvcGt/HrrI9IbALTpfaITcE/BDhL5AIkdIjVaDLonDWns0gd4MpxO4
# DATA SBZHhWp913B7QRxxsgt0ht2sLHLOCHmQtCuEcSWdGTUFtkbt3rhwOIwnDOehb5UoeZA5dXEtVP6A5H0l32R7i3gbfNN6TyhCCA+r
# DATA RpFFVteIgg3EfDzPWa/aMfbgxNZBvESxM48oahJ/h7uD3fHuQjhTRUsHFhR8gEh4i5bypRApAhTmQHgEcZrFRyF74Hnhxfk/ADGA
# DATA gPkpviKoJJlnemQgSUCvkhAAiwtLd4Kb+Gdmg/89SXssGjAFq8aDCCIbL/pWlmInSnIvTNFSyBy/BOEyeNS7r1L9bUXtLnpCBfHQ
# DATA ZUcw9dHfTcE9BpzDwYV2GjNmrUQxBtsH0FBFEUCLCF3MMX4DL05xlVQTe8eg8C+qibauUjAL84Hw2d2FH6IxbjAEPwf4hr4Z0QBN
# DATA Km/cu4MONsgoVLWyVxuilO3thzLaJA66mLEKMU17MWISgK/QhHHz3xTLBNREYiIHP4/GQ5nVgIJL+HlasSph1V7YHUYx4RuYyyaU
# DATA jpAzewJrR/zSi8/uS85gYxOVJ8EpvWQEEuNnwBaBihzZ/PewFoC26ET3PNt18yrKV3wAxgFXuWevKFhcSI8Z2kKsezJo17b3XOVc
# DATA vfw8XWCu7DMwnINAwqdzJhx1P4VdyhhRwQ3Eled4BHqeOJvk4JTfSys4oRTJEnGfSADEBzAIWvID/6Yt8ufSwPVqAPMkYRjiYG84
# DATA OQy2tpdxwdZXVreX3xQbFKfIOQIXQbx7NOxO+z3EzDHY1Wi61+91ANE4QQTilmBjFj34+A0zM09JI/m6uCXpadSGVCdk/o3jqixT
# DATA 8kvtcGw07pWaU0nmqvy3hC5C7xuwHYhp+FbIPh+jsPOx1I2hws4n9Jx/Iv0wwVzrHSi9WtCy3iUvAWesKt0IBJlCIpWRKKuCj8Ek
# DATA tybDViweHHTjAlYok4PVKDnYYhNST0rCqAyGTwuSNirTSadYgV+iFUejwgzehfLeVwHq3b6kUeAjvk/wg7P6P8Fp/RtSbz4//0dU
# DATA SXx0/ls7C5JnD1RBJKPj2QKXYflKk730tno5MY6nMwJTlsQQcYI65kMoI1Z4SMbDuRGczv4HDR2KTL/HRsWO7IUcRclehpClVD1i
# DATA gD8SNPw1akW+DBNN9/gE+7yAjRcSfsAwZkDXhRByZHUOxY5TGUVHZD/qPYGEnfCTBZR+V+ejMt0/sBTDekJ5KGWt83Dbgj25UJ7i
# DATA s/+Fyq7PcXP93BL0QAC05VlTJHTHVLz+RzzcqFFFOdGQZ0UHJUL6yJLPqNXJqGGP2cTGBwQBUgzQz8Wax0EizuD0uT0ZHvU6XJc7
# DATA cKocyxbC5o/81YquuWGnWbNkIBZiWXFK1NxIBrJxFiub9NJDSRPdHjn9dKPQ7IfRJ0k+L5MhycSnhCoISZH4gC7WCeg7R7DGaxh9
# DATA R67zCEO833tWCyuTflwOPbOJcMnDuLLfBc5fMCsJn+6FaFgSLD1qH7lZs+AaGy4THTOe2O9P40MnDBDqi48HnYJ8RvRhMCwY0dzD
# DATA WPnk06RjkDutS4hU7BtdQO6GEmPqXDGPVrB5ceEomhwOuyXGQXAQ+MwU5fSAFV0mM5EbJ0K4kjwU3rv9xh3PbeBnwX8LFoYLr7+e
# DATA xWNX17fNNlcFLxBb+R+UscM4+gE3XVtfU4wjQBuBtJUgW7gnzlQO5pipSqoQ0gq7GmpIMYmhZr5KrAN2+sFBIWx0B3FzdxDewm4a
# DATA 3hlyvqI+ZqSGJBjKbVW8o3z0ovFRb0Kh94UTuNPq9IfT7n6/DSb9UY+s3iECBtC8kReCeogT/tC7B50hvcZvqalLeVWmgKB2UsIJ
# DATA txHRESc58jQOxEAjEYXZG6NYJQ8ZNYHkp542km0/QXcUMaLA4vjHmH+o/B1USAUTTszKL3H2z0AcynBLVCS2i/N/IAH+azT04v7z
# DATA OzaAfMMHOkGDZaU+e06WTHgkdJDhTLg/2VeG58ktUvwLkvTnZ1+IysBi9ZE2wH2CG56xGKz6md1dJoTIYrtUGoToVn427A0K++HJ
# DATA B6dgP38CXvrkilKyhl9m96ggrCLm3mVeA87mhtSGFFQKJNvJIQj6lHA2FYMVzHZ+xFqMAFAjMeg4NKAhK7d2y81bP9ZXKiZ4ZPNk
# DATA qQSJQ7G02eJLmsqWFo3m6YeCM6B/c8gBEtTa8Bb+vRViLARSveyImSYWZ7sfa3RQe8/VhScel1/nn7TH8/3enk4FPC8uz1tyYdpD
# DATA hqwo8wQpLkpV35IzdQsDQMJb4rVbYTIOxA4jM/IOudoOo2+i5JjU0fm1J46PWHCrhizlFnAxom4stpi3ueWZiZMMJybzrGEGyUi3
# DATA eFojcJoby1Q/YiFg6TpFn4eEdR6VducoKjeIeJsNhXgKUEFc4Gxe4xCt4Dro8vBHOCd+jMzujxaz4zaRWECNTcaXa402PpGp0b7A
# DATA YlI8EK3Pn+ER9UWwvPKortS9MRq9xWY2ijrigCgmkXQmz6LONia1+bvpEPwbA9CZdNHXsTMh3Ux8GPX78j7pT4Qg2B7RLoYd0TGS
# DATA u7tAQ7viExqRkzfo4g3z2mtw7bXXuIUGfVByKm4w/w2L85IWboUyiNBOkBo2Hg96EyFrrBqREFuRbUjbebhtnpF3B8v7QpapccRX
# DATA eQgiYsQedgGHS3Ntu4P32rBbeJ9F3mQ1hkNyRHt2IJBACEnx4VA89/hRO/6gtiCku92BGv3aDcHoaExvhTd2QUnEG9W9O3cuMUC4
# DATA eHINjxwYY1DEuhKD1u5Dnxo7UJJ4a2Ow0hZyeLc9rt0si/8FC7dLi3erCwtV4FNW17cEYYl98+dRdzXqt4+3o07t9j14ahOU8jEc
# DATA BmoTscdi+Wtk2WzS6Ebd+8c1bHysBtYZC09ozKWiYnIFxEgsCYpkGaFKz5QzFNABxl8Avgmp9yaHKlZzLCVZw1e1YYRymFpp8ZP1
# DATA hpYvK+3qGMhCmd6sMJGYoQJV1Bh8xU6buS5GySiQW8oal7wpZVoOnqzJzMrJJy3OPx3joLhvgdJq5A8tcdxR1YAbbsyutqtdkdbl
# DATA dsXSd7UrqPFq25Hc0CbTBzbhrjw6tpympapudjWmq/rF6jRIyKjaOIG2K1IYFCXzKbRdMUVof8FOeCoJmmZPWNQ0y790N4i8q1Zi
# DATA Xhg3tWmLr7QT+hyFGUzSgLYmF+cKwSomz4opJMPrzpZEXw1+EkUjtFRK/KJAbsV44oac3oNOfwpo5wF4ZuwNJ2Ec9AGNgA8kcSWZ
# DATA Jb0RTvoyiJSXZdUYTGs1U7And8o0hle0UFDkJW89C+vSfMZOl0kbAQ+TBULpVzaRoGskYZ70Y08+d5ZfwE+JANuMnqDsYt2FNvsw
# DATA nrwyC5kXvj3/Bzo+nv93cszAAyYa5+GAKXZmJwUQuaGLKhtWY5rFN81b0JJmDjfyGd7dfvdq2LoTntaWYuRS3tdgff8ZAZZgAldW
# DATA kZFIJl5+0oPjisEPdMpBiUASBf3hQcVx2Q/P/tVwbBEjWhUHKMOvESH5dO7RiNque8663dB0iWGHRXSxWVtfK2mHCvF/NrdDxC50
# DATA pGakUkt3ulz8P9FFcbr/tHUwbY+736EXYLb/3+LS3XtLtv/f4sLtxYVr/7/vyf9vJwLbdnvc6wPgQwyGFsgbyjhEj99+T0ixmE2X
# DATA t6MS6d97A0o6C5aIMSWYPs5yAdzvDCb9C/j7xYfTSU+9QPEyF/MA5N+AXSQVXOiwQxFeM/zmyO3P7x0nNn/HUe7O3Wyvi2jwpHZy
# DATA 8+YwlkkCxP76cKW1/BBd5lcMhe9MP7st8mg09jHwEfuMrJrnH8FpW0dAvJA2NwzHEP/+Fi6KV8S0vhl4+Om+ELqeAk7V2afgI4Px
# DATA BJ+c/yac6cMnxqxlbIcyH4iEIDzsoZnSGORNtN1Y6Fo20i9br+HNytO2YNBysO/eWcgDqElvTkBZPYAWFdMTCngqWVxIwOwbjd+h
# DATA p+rPRjZanS7sg16/7wJJ6lqyzGm2IY1OmVrBJO04qdrpJH1k66fBFIvW149Rhw7k8LUKEBJkoi3cL2HJE9uM15IHRjUyf5vlY4/z
# DATA Wfv+axn7xtHecDhpSXZaEMNWYhVZZyKOR2KRCYlm2BeSTI1VLgnVbxnGWpYAEtB00JvUUhU0iRcRH1arsjTlUb1XQntfWX4YOSmQ
# DATA 68/lXnHUHn+AmnV6iVBfCCwjZM3jDqLlieEuo4PXz4Z7YoGLTgM232j4VLzUH8YxDF+/90EkFZXiLDYZtwdxD7Y9PFi6mkcxii+v
# DATA dmROAFNXSlOR4UThInR2b9EMMWpShwjtUapCUyEWQJ6Kbo+ysk4O6+hHUZPpPWgEi5TWaneQqje0SzQ1hwAqx6MiCrkRcM5csRe2
# DATA 9/qRoWXcHMaT2vw0Hs/v9Qbz46OgvB8kmmFVk6aiQ0So8hQOQIaaztBWoke8saBCSqEuyB6O+lIllniKmhzSWqpgnnNrnqiVkDYC
# DATA hSZZq/Tn4a2MgnyrTJwzWAEK5VFXbpClgIKWRdM4DCESwyfO4fzr6WGvc1gjmamCP0pSKjMTh4nXCVkQs0+RNMRbKZYmbspvAMJo
# DATA 7+mEE7z/VDyENRRC8cM2M4gLiR2cC7S3enZortFYI5+TSDnNpD8e3qigK18M2wElIpnGkFechtyyUGTUy+3MKNFTno+3/btPpGLH
# DATA p285Gvkz9pESPO1NKT0b4Xh/oljgs294DKUtRA0vXyiLMbIeEUTpPiQu2TMhC2MNiXpqRrc4wtHh2tJR+lPsFomW6iI4brqBxTQW
# DATA yvEj2ZFuL26Pj1rAf8GDgkkVic7eA4u+TZAhq8ViDFDT5tn6vNilzPqXBY+R5ctUciBbgM4NVBhSCK4EywHIcYKDSZTUMaCuoh8v
# DATA qCr6QY8d8A2W0XUhbzvDfp8Blspl3I2xbcTby2XBfojmaogLqRmduIc7DKQVGQnqOa4tdzrTcbuDtotF0JbRwtHZyCWnaha9qTPk
# DATA SjNegIkw3pi1fhKyjaHRxMaKc9+RGK+nh9GAweY5eKzd6xuaS39j7NabJtUMLpFzFaeRvF626BbOXsi/EIv3BYS/fmrT9tnnbwbk
# DATA n4Q+zV9KC2yqCIP8gG/Ii99CEWAmBado9IC0wGjVyigU7fEytyTGDsM1AAh1yqbznWO05UQi877LtBTCGUIcsGuqRVt1gLlerW/l
# DATA Av/iYqhLcYV/NharTYVFJa9VF5ugdgWU/bBJekTzvskyZanMMilYjItZaDpm81mir3Z6e372O3RwBypKWsa/Ulr+YsKNL5wX0+4I
# DATA 6OBDUOkPOx8kzmXgCI8QJgM+QYpfG62VrfryTvAh/dhafW9Lfl/feHvj4cON9yxJhdD7hdg4no4ACkfik+yP4fTiOLYiVr4DfrK2
# DATA vmNin2RjoSTxUGQaAP1Ga+3Buqu0/Ul0vDcU4tGabGmhmA3JcqFW+RFajFFhw/fsYylMkzFmoAATp01xsQD/lPgKAKu06j/N0Ewn
# DATA ZEENSPbyFobEYGaAxYRKiEEBR/yH4axvpvO/bxEN4fwfMOKGeKVfGxXaZg9zORmGj4vZMzLAbvwmB7NWZXQwbRcYzPtPqFb7VaoO
# DATA zdNBKVGEf242BkpUU24fgCvid2QCyNT/Ly7cvXfntqv/f33hOv7/e/m8+oo6eEMG8tHx5HA4uD1348aNh5y6HTIBEZVIJ7UKrBNO
# DATA 9U5p3DHDAcLBQV6D8XB6cIgSoZKacxsGDtsxGATUz6N2hywFAPyCegzYcugm6H0BmWULYoLjyTuCNfavAl5AiJDqO7haTajadOMD
# DATA 8AzL2oCVTcd9UVdlTK2TdXJjS3AbNo451QDiPUYt2uEBsYm9dxjzfI6yk6NBne31LXT1F5KckSNhbuXhGpyYcM77MMGkcpESRji3
# DATA srG+IwSx+hZgbe1sbTzEx20xBJSp42E/nNuub727tlK3z2AMUocUo9SIc4/X13ZaWxsbO1q28TmLzW0+3oIUHpCINKXM8pNFUfPO
# DATA 8oP6NoZIoRaDs7t0h08HqMjBSClKMskwtJT1IuTUnsf8Ajhz9AZiKhm0trcv73QEOQ/EC8W5R8s/bT3ceNC6//4OVmmEzSu1LaWQ
# DATA Gg8PxFjHnB1nLGdaEBRgKCKafSmInujwGLEqNiF8Mj4M9sDEJtaRGIcRPROXOLuHlEulGB3jMbn9NGAylJHgsMbo/EYUVwOlZqsH
# DATA GR/xAiuj6MhtJ9iw8qiihwssH4WYzTM+z2oTI50ga2fYhUPUJ7OYy0ZI/YN+KE1hY5R3EMlAaJ5oUQqOiU7qwzm0aNYJRx6OmFE3
# DATA qbl5jHSTzO7zYKu+vW2L3U6HKUeKnFdUKch+OTk3B0NQi2EEKPxT8Jy/ZTHWCGurAUs+gHy+Ppy8DeTgRJMZBZyEOEron0OZNfAv
# DATA qlOj7jJgfIsWwYkaKQmQ1BEknaFcYgNKXqyTJ70h6uJkBQ0uvanQC+AlwSzEkoowDQ3wIEGosdSGAHAgeTUJggXzofaFgoX3VMiX
# DATA sUIqoDmtgAH5WQFrggha66psVDHZ+4bRi2ZDPgiuT0ftZ4WFEk5F2e2LHplmMVFkhTgLtaXGI2q/VhOl0ou4jHEOwSkNQhR2ny0s
# DATA lHefLe7vPnt9X3z54X6TU6bhs0VxBl1aaM7ZneCJgXYXPFdvBY2TsK3nEUsCGH1iIvSg+I1/T5vFRnnpTtWtg7MQLlOWeVHQnC9z
# DATA H+Y05Hd8Pq1UisvdyL+r6jCcJC+wHePxuYSm1p/q1bteZi9Qh+cZC9U+YagzhelhJb2piult9K90JFtx3aFiZz0p7cWoH3G0lR6w
# DATA 0SHCpLP3Jz8S8gDDLk8JulVDbNab5KoJKzdkGwDf8EwWz5us6JqoLnYzx6KOQC4/2KS5SGtRuv57gNVKTF1wbv02ntblZRq3Bo5b
# DATA telN06iHAN1RCrzc4+lRQRXawAKbmWUL5lCYySOKyVSj6JyhGlELFqpelw93rjgTWB9NimB5UT5z3V486rePgzZG1LUhN0NwYyFg
# DATA sIEbFdf/IJtkDa/ARCpbIaoapKw3jwSByo1kDcYK8jYhWd8KFuWNFTH0wHf60aBA4+rL4IGkuz3BjBrWs5y4jskfD9hYhZvWKRp3
# DATA iL8tLix43iECoMbdxGfmzVrcJsXGtmgsGX2Z0m9IZln1s1Cn0KjfHsWQ4gRnS7xkUWXBqGdfkEN8SBWRPPQUiNDbEty+iokeQET4
# DATA ETRkS1KXUa+8ZG73yS3lVLDzTl+QgiUPGU6WUlksiIUYv0T46A8PmOmzpwPvuZAzFVIVeTJySq6CKS+SOSHzRleuDdDxXiF4ieJ0
# DATA KTmSsV0s/RrLgGa6GRV+v9/1q1ff29pYf/i+1Klaytb6T1ceZipbEwgFShQDPpnMkll1Gat6HoJyofFwSrCiz9yp0pNXIbgiGXap
# DATA LlsJRsnvV9+h4HEP4IB8xkqgm4aKIEak04cUxvtd1w/K4FJatbrf5bj+JF22kLoLdADisxXEeUx0ECgfjkjaKYQNkBEor95kvI87
# DATA ePja++XXjsqvdXdee6f62qPqa9t/E5JrX+XgiPZ4FCOa6JVA5xBImQW/qCrykghVRG04neyX34BoVOh5XAvZzUPKINwm6XmU7Baj
# DATA MTGlRcb6tIkmF1Uub27W11ddUkx1sFLDDRpVamnVdYBPGf+QIajJNiRxxZVyGvJoKc8OulnMW7I4gUOYJCDuwZEpm8IMJkZ55yS6
# DATA VYKVyWWROsQ4OKmckBng9ztSvEDglsVnmV9lD40pztIISaWJ0Tt0d9MWnyvi7NY5HDQqj9eX3xXDsHz/YT1MZcGyLcmpmWX62lo1
# DATA V4Gke/17HTHt8zkajiWsCAY92bN8JHgAQyCh3yBgZtBzHr9Bxwmlst1a296qPyjIQiTWRmoUS45R1CeA6aDTpoOGWT5DfViKLdso
# DATA R62Po+gDKdAk3i/b7ztdBPVUTZYDp42C/bSHRlMNONk9pmBgfFFhOMh+myVBe8S/YEyeoNNbYQ95dmOJDizqiUYVHhsLqa3Lj4AA
# DATA TA+B6zeXw+Bh6aw+ozXRoMsnGRhkyDZbGIdl+ACjBkSDoHmTQemDn9Tfx1sheZ7rcd6LDnqDQUpB9+sP1tZzFwXoBdQm2PIR0EOX
# DATA Dso3vEmeFkIu+JG+K6859MoDFTa26qvLKzv11cBoQxP3YPFEg8sFbKciqy/E8UfwqFhjWllrnu9KQKjkOdYyaNHptUF5TOTx+6IK
# DATA AHV8MnMv14ITWSNl7iwpzsh5WeVPT6o9FnMoC6HBU+UleegHrTJUhbkT5c3KQX+4VwhvSqVGo3rvDuiL8CH1lLfmWEgoibdvL2no
# DATA MKoSxE+uPEObgCAutioB30mwOsPMiu/QkccQ43Fb9/A7Y7zBjYTMGlhEw3i9WSxe+UEZxkLvQYY03ouyhsS7IfkSJl9qe3qZLSpt
# DATA 10ndrzK2IcbnmPQG02jOE+hipLBO5/852ad5OiK0VKTNCjBnOBcJbve3u/HNwlvV6BkYx3bjW8W3CgwJ02oa6DHNm0XxYA0ertws
# DATA /sDOWg3GmsqjYtWv89GclbjPh0AnTwWpf4h85UOW8j7UgZEfAsbSWx9Exx/ClglKMohZ/jBu9ycfdmOEDoDONBabWPNayijLJUYP
# DATA LzUNjzdM0b17YzcMi95XRcNBIYIlFIO/rAV3qqkBSg5PpXfcNZUQJBMLhopBFJEhaDMKJ9R+RH/Cb3CLubuHLxAbwA3IafopYkbW
# DATA xNWSRHqhE72xFmm/gT/Kp57qKhmbUFPGoPA2LlX4hbd6R8VCezo5FEv856hKFITSqNaaRFx7ggCi8YdiInudItDY7jZg0ozD3UWj
# DATA bHNTdWsIuQ5RWOOG4Flv7e5ZxCmub9dXtuo7H24ub2+/t7G1+iGme/mQt83WW2Lf/FA8sFpf31lbfvjh8uYaXVt+vPPOxtba3yxD
# DATA WqSiWyhXpjpTbPzt7nh30LwVhhfrwGyhorEb7243b74lap0lynz4g2JYShUOspqxuxcd/5XRSRMCKu33XmjTQFb5BYDlEa83+a8o
# DATA 41al3LxZnZ+HoYvnf1xt3qrSt+atHyfG8MfZrX+2uLfbaCyU32rebATlefHvj8v/l7QWJd6TkF6dw/a43YEAawTmUb/EesInQUFq
# DATA XoT4iEkIcptgUvptXEy3lwLycbRuvFILFpdezxJZlUC3ysfFgHN2xhT13Y4nhOReCXYOI6WwtVR3pKkEzxHCake3igrA8LE8aGup
# DATA 5clPHIXlV8rcOyHdMLwBkCOysXBJfj/lw20fEHsnLeWI0mI/lYK2wG+RETw4mk7A+zh4iK8gBn0J2jkQ7GiCDQbvCXISED/bEwKe
# DATA DybtA8P0PhrGPT4q62hPEnm26o/Wl1cg5dRWfXNje21nY+t9ygs8mRy1B/MK9aasmuvaz1Kx0QSdzzu/gTZVc/IZxbfqD+vL23UV
# DATA 7SnNeuy0UtCKp1AmYhI7XeVASCXTPXCpncca5090xafz0jNonubiLeXW0ULXjdqJ66V/ajjBE05ZXDsJlzuwD4FaBBw4ICAF8FGf
# DATA DLpc/S2UaEuQuV2UW15hA2EVBPJyB66Fnhjd8LGgwvLyAefF1lNgniPCU3rTcPxk752CcvIwUmaAEDaO4tFwEEeJEyhfJ5lo6e49
# DATA 9iSBI6aaa9j+xONgFddPXGoCceRtNBMo2CQqYxtWuXUB9fIyFCOWAvYRi2FUj/YBKrU0JRecWsUTvPWzr4hD5k92u4Kny3+AT7YP
# DATA nGjNsV1nd9zeB1tLL8byMLVm4qGR2NFlamrryct0nPM6QF/AC90K++JrzJDkkyTeVFNmwhSI/KNiDYrYcvFv8S0xPGbJMzrxbn1r
# DATA W0gNSvk2xnP3ZCpYd+GoPQJEVS5Pgp5DJi+NkjQ4LsBLQKeLd16/88bte3deJ0sGXBU7ERZ5mbbw2FGTbgWFhVJRrIPCnaCMq4PK
# DATA 1WGzljtNNdNi4z92eX26URM+TgEUZo0fBwjjcgbs3LvWKkZcaYmqm2sYtncgESFTFcv/xuq1EPn9RJN/8Zp18YBjGTys7ElxIUoF
# DATA pTTy88eP11b5VRQv8GvOlfXXj+vbO+ntisWlkemG0pIR80di15G/OMmtggKuzvB+YwcIjxPYnIG7LX7bJjLR5yzdU36F+OP17eW3
# DATA 663N5Z13QqtF+eya8uGEVTPp1afHTFGSHiwDmpWuofbYRcPSz6cDYhlEoooqoZrKtWQaFanvjYWmo/SjYFE0y5npwdUbReLry5ub
# DATA LTpKoVjtw/gCT+daQD1h+CxTn6QUNVbfjBAK0EPYKte/1bXW4AixDwifJ/funEpNA2sYkl2SigCEyaU8QAaALLMRehr0rreXMono
# DATA 0dr29tr6AzkAvCuDlgIwX4/ancogesrFKfjfUsBetyXpfl2JD9tC8kBprNs7ANGv6PEdS6f7khDfSelapepPHRRvWRDQVMFcuMVE
# DATA HgOeIUPqi00EQXYxVsjgDQk4CO6BGKqtZw6cVxB1jB3ZBSdhTMBC+GTYnx5F4AjcsFwElXdkA18nVRR+g+RNVGJv36tcKRhLAJ9k
# DATA 5kx5nOCClJEQNBFdvxIO2MBi8pauFChJN27ZWLmRV8OikEqWmsWmoelRy1DM3vEIDl7hXm9gQjwSIBwzm6IGfKwmq2T36hbECYj7
# DATA wKpO53zeC6aXAWwVDdmQpi9606J3rqr1aOPx+g5U/PbDtZUdTzI0Lt4x3OHsSb2XrNVH6fbWIhGBjQrkkKDe3fSSVvkp0hKop7wI
# DATA K4h9+qokl4JPO7oIilnpdRGOgJ0sq2jOvWjeJ546ThguCwlC1MTyz9Mk4CsA7kbdFm+kuDF0p0ejuCDt0cVUVAsO2C7MwHwFJYE4
# DATA 4gNhQ67ioED8BfUG0q1Tolu4WLgOIEUS8DbugWLCxLhVATAc/BKU76Pp3egaRVf4+oWOIBQRiy+ZowO3UMeRaBSAd0DVw0GZPRN2
# DATA B3wNYWltON78WBc+0tWRF/MBB2yUOPjcndpE6kiNLZCEyigRfoQhgmS/rjA0wnJ5MHwqvnBrLlzSmEYqtQR5KECAFCHBgk5+cswC
# DATA oyG5GBogAMAFzLM+cKxjlfdU8ELc1N6UdAcxne1uMAHsGNpWo7bYsnG4lQ4oVcRUiQfSN86MNASWqCll05cSMCW2JtXlYVQ6LkNL
# DATA jybYa6ZgJq/xiIt9IDLlxixxjRt2eyn4Uc0WgGrBnYUf3lOY5YfapsC6UcIx3h0jxA7qg8A9P2wW/4zkJpmyISkjKR9N1EhVVUx2
# DATA q9UTK7bVEk3o75Nt2YxYFhcr6WSnHtFHHP2Gec5R1aHIhXUlHeGNc4RZprvvGYW1n0Tc7oRqwhqWrPL4XSc+QYesk760m2wzGrRr
# DATA bqtdizvnk3e83XsytIuhZ0EIAC9tinBiw3+g7Ob0lGCtsjV++AmL8NY3dlpr6+Ig/hC8wXTVUk1EJTdC/u2B6Ug8oYcFHLqYYKSa
# DATA EtwAzPPw7HgxhTsHzvS+jFPygIkDS5ST8AHIjBG7Ak8naR8I5LRI/a0bsiWGJMwAJU7qN0YcDJSiiAvVYW/pDqQfgcfzuW751R3u
# DATA oKautkIIVWH/cGrcMBf/4PNQfNcT4DQsexaYji03RLVIDV9ETdfoy5Jc6hrI04mcrfQxcYRRbNHyu4aEOORYAEU4jkyukwd8ACwu
# DATA 39xA0Q0hrmNIl3+GeJZEmXYcEIY5ijGbRngAkwGPdMAz4o+Csn7XDCRYAMXj60sLKXEq8A7HvWGNNRk/yb4YNUGhO/WtrcebOxZn
# DATA Uk3GnolSCHZcSFBV1Q5ACjcTC5iEJ7piJjXg7qpzB9rDDkA1EzoA47MDJP1NUwFTlnFxxMEpNOenxnaVDK9mJto5bA+S3BN1xkgA
# DATA iOxBJgRQGLc7hInj5TDyJupMDcaZFsyVJddtroKDwP3H2+8n/D+PfYFU5D2c7GYFEC8PhfjW+3lkrkDqd9E3Gb5SVvFPmktnekcM
# DATA V2fy6SQfZXPRt8jZkKaDOLOiJbXJXXRn06GqKrhYni8kypJx5BAy+8G43Y1y7O3pHB4ZjpdTia6hEsIcf+qokCiGT1vdXoy4ZRbU
# DATA UqIjEEIo24nsAiok0jpqD0RxXbJ5IbHO7Mfm8oN669Hagy10McHurG1ZPCF1DcDPlBVAt75T+mdv8tw75+zFY6gDfTHcKfE5yb23
# DATA lrH3el/WLBM3bvUz3avrwiKHwyBk/bM7dokNyy7A2bV+lLFrXWj+8+8YypHNlb9oo4CAOgqz1/NQNVmPMblVLWxrfZ0eFTMW0RgT
# DATA V+9mr0lPxLaTXyOVYlNUKYTFmIlUyDq1MsK8ARigAWBoQnMcWFK2Xwsp3lMghlq1RQWqG4y+9Kj9DJRgQAPwgKuew5fug/IHlXKp
# DATA 9TFIHewqWuwrsXQKmbKiMdcPF3rdUDJacQlEB7WfWNoly9HDR2yFS2JVWYQ3QzATx8WtnZaKIGJ5qZYMdZrzu3uqnSWnqO55cByW
# DATA +eRTbp7cvne6yw/6orouQMIpS9zqsBNoIoOhAKDWFhZgki1Z4ZICwpWfCC/Emi+9iTmbcrE644CZ3MbynB3J6J8AMQD9CDO9NBHU
# DATA ugzugY5aSsa0FXJSadEtsNUZRxz9hBLJbGZJ0XmIhKID/oz1Arlt2A0x34JIUrfdLmApfhbQUMegJqM6id9Fj0CSGmGIi0au3Zo5
# DATA fHrnUnDfxhQaokbRf+y7YtFVjb6WX+UY6LY0fXLIlUi8LyX5Xvk54qXEN9/mocSwl+HJ5BjliXBVaeMJsLWx8nBN9y2ZfpV2XKmq
# DATA RFwb8AkNmxmzif4QXDDNZVq5uCZN5YL63vTvhI5sdJOSvvhlgmNwKIAB6vYGNePN1fq7648fPsQ7IBfI9Uf5ptRPnwjx+uLCgl8G
# DATA z1jWKxuPNh/Wd3Dnt5d2PnrQ0DJSntCZ0i8YR3U5Cae3bzJBPzlxgDzBBMweIhkuL75LEeRSghWu943NOq93r8DBnMkA9Wh68IBy
# DATA rDHL2jJN6DMz1ep+7B/PQSsFZAR1g/cW3MQ1mA+gRdpN7iep6+31kwReT+jcWZyyC7GHpo1JDWszjL29mNHR7cMKNKGpV9LdopEx
# DATA CcF5vEo3qDFJcIDP0xViUECnAg3Q04/aooUAZ7Y3Hj6NITkxay0AegYoYBL1jyt+bpmmDkk98KffzGVlSRfcLPLwWGLEcBlTX810
# DATA I7FWEcPWs3dKDi0yaPPlsqkZhFrMrhO7jFZEe3dK5nGajscceQjvaLPgBUNEi2nFenXJN29yzsuw/UR0Ht0cquoldi1n5xrVJO12
# DATA ww8mD7IK10w85IKwGTIWDcqpafbryHMPJJtyQ+XIwPwwQW1kZ8ZEjq1WoTcYRL6gXLyOcaIMd0Cu0tLR2rXhMg4oApaXkiDkFmCO
# DATA C5IDA3rLI7d4RXcXYVu308HZFrUVEFMKxoaEC+P++v1iplbMK7DLPGRQsRC11jZStEz2+GXubtYwW1TnaVTydMNz+Qx9BrCsUnCz
# DATA 5Q9w1VVduMVc/0M8X1obmtLSS1+H5Nmb7rTQlb9knMR1LAU6mpRSj+aX1zqnqF1msVe/IXuWLtfSULyUPvOSlvasBqY2bha64KU6
# DATA oBybaNbBnUfOtsuw81UF7hPr9ffqW05FrwYbg0hh6qKg8bOh6Gi7D/w4nu7v9zo9dOyCuD4ZowghWqB1gFFpiwPcYS9GUJtEKLoJ
# DATA 1GVyPEZXUHiUEmahmp+HMbFbMF0NcIEyUC6L1TJe4dKbqSHgL4/slY3wlfPMkFJuhtJdeb7SgcmnSJeur1rb7vqzMuvx9+lSivhU
# DATA SeT7Ub+nqboTKnm/A0wpVQ0/U2f//ajmTa38n4sKPpeMe5UK+RnOSxBwbj10ITV8JgFflfLd0LtfRuPu6q3TdvSX9jvLhU2eobPu
# DATA DfaHPs08h5VmwYXrSCRCAMpdRnx4QT033DdNCD7t+gySK16J4hxbwdrz2SR8xYrzlt9Gb6g1icoOqjnVcahp0ip2HrKoS8yX1erY
# DATA GntXQjcwIP2aMdL+/Zui1Nys0QaIwMbGDsfjWFxUP8GC2F9t3Lf2SROHAIOYW2vrb2+03hYLnMsDyi6mxpN4Cqiv72y9b5aAhO04
# DATA cDnTRHs6TJLO4TB3ofO/vT7tHAwG8emem7kizv5NJ+6h3D6fnv8K83J9BD8tD4aUc5FMCVjLgJnIpXgm5bYQAKB9ZRmW7ujKVeFN
# DATA jCisQVRhnpCfmRprpGVWV+N33177wzRVtQYZ0KZEpJ+Up9EzvathAhrEC9QC8SMhKXdoet1fOJjnSNG6f+NdmZhGT9OJ+npa5cQ2
# DATA J7LAUxXiIV7he/4FfLo7uKFCANLb4csqbWxMiQ4FP9JHIW+9xQu5+siFCQekrfry6vvhRZpyoWPZJY5nloM9U4GaHM0qX6np2buk
# DATA o5MJ0uCpHdlUIsoGhAJ1Z9bJ6NLVvxrcJ60y1EcpdhEX/6h9DMctzLjUDgYR4MaPKEuMzrNUmZupnVX0zANa89OVVNHIpyQZKGEX
# DATA i0tng98Rd/5nzYytHGuQVa4KuTohz9znZ1+f/zqgnVS2mtLB5OO7+gSz1xaSVcnYugwrpgR49HNj0zj4fbHlVHp2lyssIf+0X4ig
# DATA GZuj9Wht+9Hyzso74cvMMidWgkn+17PfJbOlfoGZUiGd3i8phWA4Y1JnHtfymDxniXqO2TVbyPMXnarzoXo92U6STj/ZqYiKM4t3
# DATA s+c4+R+MNDquw+bsdDrZ/gV+y4CdaARC4swcRd5Wn6aIy5cw7GRqo75TI/iriJLGRw/CkIEgwgA17N1g75hiTEfD3mBSCTbFIEAg
# DATA cbCJipb5QTSBQ7anVFY2QHTqsITnG1FH0BmOIK+ZUnR2e+2DwTCe9DqgwpwMaX/pyLTolzLZp9jjWyaEfX41qLEcZpq+Ls2LEuRP
# DATA vs1cM+Fw6E0pV3h9Ck/7JpWxyaRlc1dJzwlaRsU1TQoG4G+/v71Tf9TaXF75CWRMkZ5N4iC4+XgnzOqpN2+qsQZWcOfZtJfBoEsE
# DATA 4BjpX7+bVROO/6yMrcY2JRO28qnXq7C6lHqPB84NeHMSoV/OPySXBAXHKal4P+rFYhAObPCfhEop9WmVA2bQe7aN+IsFM8dlZeeQ
# DATA UiIePOo9WxuUrASYFXwJeRW9KtMDIDBAa4KvxqZyBrSBYO3hFee6uIjdYEDR4KWg3e3yeo+nI9EqjARRLxY97wB6C59OC3cTNklP
# DATA 2Qo+SrS9gDH33BYaEs4fWvCnFS2aeQeIHR6JMkUxrOpMmFetRUiIBKP+sYwlE0ughBhizlt7w+6xjauBD6kTp8ceEQ26LYkrWICn
# DATA 0h4iMMVCuEIQmmUAxJAZMSWgokdJ6SnAglgsIcQioi2Eeat+GA0OJlLiBmMW9Nv1N8XX9duxr/dP0TBNIgaWYQ35IU5eGv2ZgfHZ
# DATA RGXCAWjxjHAb8iDP+0zRCCsAoml7HLUYLQBbw71lfAQTlJggEsQ/9xGQGE8+WEMx3bKL+x5S3p2F2yBgSfNW+PbG1v211dX6enia
# DATA Q8UrTxcyGyn4aD6o75C3Ld4hNTPkiyU5Isy2h+uGLQGmGY0b+8L5Q2Rz1E/pCGIQfArhPCi5KbR/PtXPNqs1SosNRZMV1imzebUt
# DATA PYhSGyrRGVPaQ282JbzTfDYuOOEnwulw6buLIEsfU6we0c/p28Llh5EIjqN5L94aCiV/ydotd2SKgr0U7Xsij3O2bHNj+2Wb1keO
# DATA rCjMYEItSOCY5NyNZiaJcXmELa3CPC3etjNuD+L9aFyuw+ZGsYKsfuO3BWVUerFgjr2JVs0tBD+CU0tBP4MqSxsk98qImXE+DQRE
# DATA mj3cdxD202lLMdMdwxBhoWSJCIfjM2G80FfABQLxTjAunnHJtqInPVQvnH7fS9ZHmNjSlyROXHzz7Q7FU/7XpMqlu/f+CxElzJgH
# DATA w0GHhn0XtKk5Ncf/Q4Masi1NEqOtWCF5SbermZ/sly61N6QSOYmF1+T9n4G8bTXu90TYJk0nbDNXQcfpMrV1OLhjHQ7AdPf2xuP1
# DATA Vfdw8J2qRa0G/ZA8eJQCCJaT6VtK+p47Yp/KUiPpPl1Cl+TOozEW3WFLyIMAD2edMc37wBP8D5BaRTrm0DQlvebhKYUIaLyioPqQ
# DATA hI3rfixA52WftdO9jz8Ls8OWGVNwe2PlJ3WTys3yLI9R9LgxlU8TqYAiF52SVMMQ5jo+VPUWK4Gu75mOCayowj+t/SEmC8IEqz3w
# DATA h+fkmkBHrRZIMa1WKLMej2N05BDrD79XlscHU4Ax3MQ7KtMWWEhbQgbqtFpF403IT9Zq8ysF7eKIzpubqAFnoGH8Jc5nw9FkXrls
# DATA SsuNtzBzp+0cDgHZuEYgxygeaqdJB9kAYdJl0KkYirJEwsRnZWhJM7MbMg4y8yFSnhffTLvfb+9F/Yz7aGbLrgK8QdMLQLVpxn1G
# DATA 7814gnEpuREczMrP4h94WuqfIFQVN9No2mMb64KLLrmNbr71Z3AW35pSvhtyK6G1rWCrIVcI0IpOqiAqqtihsDoOaC7NvIFvkXkD
# DATA v4oB4284O/wdZ4K/46hLdHR/vURBJs4kAO+7VXHwE37nkeZfPKrZlSSo04J0syFc3apzVcArQheL2Jq6rGIFHVblsGUXZq6xjBI1
# DATA /gRexJ+9rp4bHyo96aXdoopzf3H9uf5cf64/15/rz/Xn+nP9uf5cf64/15/rz/Xn+nP9uf5cf64/15/rz/Xn+nP9uf5cf64/15/r
# DATA z/Xn+nP9uf5cf64/15/rz/Xn+nP9uf7Iz/8GZpe3nwB4DwA=
# END_REMNACUST_HELPERS_V1
REMNACUST_INSTALLER_PAYLOAD_V1
if [[ $EUID == 0 ]]; then
    bash "$directory/installer.sh" "$@"
else
    sudo bash "$directory/installer.sh" "$@"
fi
