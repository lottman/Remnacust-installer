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
HELPER_BUNDLE_SHA256='cd064cf2ea29e7fbd6fb34bd65a7a811ede0af4e009949b28637da1ad7e7a0ec'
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
# DATA JyRG+nrNN+8SFTbajXYHOOKd94Pf/fs29r9RwP8N7v/ug3aWt/9bv7P//63r/36GtSKCma8OXSwk4U3K/2LpoGQ6XZHCUffT8Zhq
# DATA pDE9+WGK9wjeV/eXr+dU3+LFYpaqL5e/SObqM150M0lG6muS/ubFga9Wy2Si6wMHC/RT6K/xdG5/55LBmJ9wsrd/hrdelDnMKt7z
# DATA 4+OzgxNMzqh8M/uhf3Lw8mhv//Xp2fCLgxevDk5Oh1+2voFmB0fPqM0Pffg0XNdq72j/i+MTutGcXLV4Qmwx2qh+Oq39Mbccfvb6
# DATA 6NmLg+HpF3vAZXcr9i0glR9t1Lznhy8OTjEdpZLf4BXO8xRVFb/Zbom807zsN0dLsC8vrhiLDd/RhizdHjlRn3KiRLe0bG/lwrct
# DATA L2egnJpbgHBujbxeBSw81doYoaXEUYK/O9YxTcgS0HynZcEo0RMSA875bplS+Lv4yfCj9lhVat7LvZ8NT/a+wtLyfbeIBj3CBYdn
# DATA 7dyj3MmyqIqLreoaYmXuKA4BjqpTEUMiQ/RcXXEy4stN6kTgukyd3FZidSrvyrZtyBFfaoAZ1eqyXHlfhPfwTaxuW97x1halq1Ct
# DATA KfWf6qc7m9bpB/x+3ti8sH+qfVz7tKJipPeecZD7C4R5CVS6OBPm6w/xhoRYXechiZoY9lnS1ZHVyqY6REO5F+OEj4gtV3PYvFhj
# DATA HEMrGOGV0otYjyjJAB1Yz5Erx1RbXKeo5t1XfUCd3TTQqNKdjYru2llHhgHvpEn46NjCfgVv/UVcj9J0UjWdwq/WTHSpbCAV2nSC
# DATA TpYIuzaB8WO1irxDQ0xpqjKPrPk/8Vv3LcYzfTOfLMc4TZfxwpxREl6LRUdmTpiNvtalvS/nyWWqMni+7CG3bcSziLN3gC0/mGN8
# DATA aG5nKoNQLRSJw2QmD893NvFUD/Z/wSDh87ISyghWFR/aWUUoMp7tne35FamgaG8MfLi/t//FgW/LAdog6nunfUd7Afut1R5zsv71
# DATA LH4753tDnFn6clWRWQ+cF4ssXSmHiYAyC+9d65dyIaPRMWSsYBaCAuHyI17OBV4ePq8yG/I/YX4k9KkgdmhU3s5BaJFy7bwpS1Id
# DATA bVQ2auetC80WqTiUZnc6oeWeAUCgQDflYnqD4G1WgDv3u/gZhqvbu8rUSQ5U9ZRp8DaZrqa7iskbDvlgwc380fIi/r9gbNNpB6wY
# DATA hjkpq0mwoJoO5oy/degcqZEHSOew7hUgvpofZNgsDqZmLLoCb1d+plMIVZkJ9NlyaIeEA3AFef4IeKnW2TJN/Qlm2rhUkpd1+roF
# DATA rpNRXQTWJQs4PP4Ao3fag/7WY3AlHRXGlxlb59ywZ33cORYxiXviXYWNWLpDW4RNHav4mzBcRdfquKPrSuHVc/XWxYP76vUsW83n
# DATA lI2qdpSCu1L715ewDJ2aycV3l7XlUDnarRrNQda3GpKFFl047lZ74Y4Z607JHqv0FD1Vladkv+HaksKtTxVySRR1tFO+IY3dD2Ze
# DATA rrAVVal5bqqcUgH4VE4hbawcibh65oTo5gWsMfw0v/1T0PBrfypK55+yxvkNqJw1OTr6CHHoYBeBopo5BVlrYZGLVWgkIspIbZHN
# DATA oXcA+ZZ4BzxMF9iDqR7zbeFWObMu3JicVOWOGRbMyc7k3OFSwdX0f+w7jZAOFMP+lnBgoTyzG7LV1B3e0QGZAFTdDqQwsRIewceY
# DATA ttZxUdwKliziSvGSUAZsrS5lyaRsoiMH3+Hq77AIo9PzujoTn9bRRc7obLkc4HlXbvbIZWOS9lis0mOfAXI4vN7Gd8rSkPvqqqIk
# DATA 0iTsykXCvp1edMVftlpIUmCdIlfNIP7MLfIKAjUv41f38wHX4YJ4chiCH6VcRA33QcURMcJqPtrVAkdj4v7zzEVtjy8WX8N6nJ6L
# DATA LEhffmmLY2rNR1ZqhXrzcv8lQu7Su4XcQpvySlHrSV5dzTjF+0oBd9ZFp2uIX1+3VyAbYF/mPIdM/R4iM8Wj9UslybeFDnATWa/A
# DATA JlC+qDprLLW6vUGtpjR6LV8cQ0ohGhjW1D8zR7plJXGPfvyxzFzBsINj3BWXX59DdEF3jt9JyjSn19NiVy1aUWtdy7dXVeD6CKpo
# DATA /dNRHEU5rd9SqnN2o5wZz9mO+Qp89xiRddBfwUawLToxhnHQiBx8Fb7nEs2t88HORYlB6BiBtA3Wm3yOcqSGEeVCviLz768rrrpe
# DATA 6CjclUifXyRyEp89tY1RvytWkQxZ1+Rq5euSfYAO3Mbn8B88vkz7Ph39fDdJG5/hOh8eV7nvWqnlACSVMxyU6ytvOIjm/giZd+BO
# DATA MyuIPaUCypllmoW4htnQKZkEDs+nC3Yrix02gyQD28AyRQyTK0hVHAQqlh+rBTYoD0hX7DzE1c5gDiCubvOLmOUcEdwpiUjuvtTl
# DATA wM/AbJRKv/rFhpTu1V5G80SJXsYe1hh5UjHjNHTlkW++yf/8OA8EXjNeIFHBYyV/0gWFizXChYXy+C356mlm3KTGlKVu6LgZarNu
# DATA V7SqeTqvKj5XW8fd9WsOm1dXNRWfa5VqFsWLMpkSBiCk7Gp4D4mUdLWcr+jcgCHM2gM0zO8o0r1ZQ7mlMkBOOD4kCvJerdk45YNG
# DATA BMxZsDiEX6pFfQ4bEr3V+SNCqD5ixMLfdbSFug+CoNuFP2XHcjC7n5Yc36/bCHKli8W3Nafj36rEyNAqW8RZVmW84QYmlRsrKhBU
# DATA u01dUVuEBgsKXbUNF/Uh++xB1x318m2tGnrJz9ljAuYnHIlizyEVRMHGDZm6cn1pF1v+TRFxRkzhjbyMyvME6PvtDv0XuXazeaG6
# DATA YfuFHuARqGB2GaN33JZkdXzBrSdpSXPoSEGBQTSlp3H9co5yiZ1C7e29tM5brR3VyrQztyzoghXaQ/lEf2qgA4ELbLD+UtPshGJ3
# DATA Yv84b1dKNDhFJjkDRrtTUN/VPX15cHJ6eHykBubKHg32iT7G1Se9SiExjmao30rMCi0Xc0adZc19KxPOxQTfHfQYI+4xrNB2E9tP
# DATA FYngzdpUaUOdZ3KqgK5ZYIdwiAxNWRVn1b9vTJHDSRAj6/dYMrHtXe2KxHwa443cUZ3m3ZI7a01dt+axLjQs+HhXKXSgmbjYejsO
# DATA b7+7VwA5rq/a3Z218arWbQ84yTq9gyFGda8Tsp/ZcretL3VXPE/KIRdcAGr9H+nit9wFumft7bdsEj61bRlA1rP7WUfNeY3gVDdC
# DATA Umu1RdhfILJjyGyRpZjy2RheJb6FNfxJkbdlbKrONZoeYf7SjWxc5mhRNVBZd7xRnPmbt80mR7pMmzV1gB4pAs1JNXVxku6XTeB7
# DATA rv4STQns415PTvcpA9d0A4iz1t17qDBO4QS4aVwW0llbf/HRaLiMZ7G67MbL3bpa9Dnog9T3uhtU+UnX06DOAOpzf/ZhwJIzgFyC
# DATA 6xWoWPHimgttRQFmhEQW0A1fKsX5lDiSwS69latuqB5mrjdJUsId9tSXHAa6ggHgBV0XlmpMRTSXJofJkEijpHxRfq2rtk/w/vpx
# DATA ou+tJ4UYc40C4jBUDkwlISFl4mcMy4+Tt7uVhhh4mxgFSRa71gaqraes39CZo2uOGzhFHjlMSPHtx7ynnTjdrtteNzXV/tWWu7d0
# DATA Qprps/eqh/KiHUKbQppo98T4ofSmZnrSoMw05TR6R98aBwc/OzyFLSHfQIQfvHx19vXdPSVWCk9+6O/N6K4lK/iN1zfNV6NJkl3R
# DATA NshQ1ps9oO4XvUqyku7mizQEKwUP41P5kCVsmXgFTIGv9PNVcEkldmDxB0nTK5v9b8KM7mdIQCnquHsJb+J6KIT7sgui/3VZVWl9
# DATA DJy8psP1BRKcZnk0mSdye4W5R+Ujm5NYvyvk6jeRnp3KMmb7Pxrn4kNR3j0gDWShkmlXUgmGkyMbi+lyEVubyfY1uKrHWk+GEAlt
# DATA eOd1x4NrpynRCzpcD6Zl7bdSeCCdK1qzSwegdUD11DBGUKlrveuBggH5Ggb3NiYsPbq1BH8f3Rxp6tvBwwtSbP5AaQNVzUAjkqpF
# DATA EAINWZK1pesOiBo9KX+VcW696xjzhU7sggdcskBpvdRU0oQsA01XPWB9lb9YGjGDxGpx7eFCGEyb/4scMcin3n7/+f+tVq94/r/V
# DATA 6v8u///7+LexsXESY4UqP1vN6cKaOLIqI3MOt9SyDtApgAmhETQOUdkYryb23bT3pPtTuv63SNJfjUSf0b/c6o/oc/W8k4NXx6eH
# DATA Z8cnh5TpzueRpAQM+hsur8JFI0mfTNLlEkz6J+YCW10mpvBT/tqm9X0UK8s4/ZU8zvc9SUEDK4Mq/6DkFhfujMvc3D9XVQmn+Et+
# DATA GPoder7z+MZFQqqFz6vlcp7tPHlyCbrIaoRecT3cSW4Sd85kDZiP6oLhuPMOX+59jvUHc+cgxI+0c97c3A42x5z8U/OeHew9e3F4
# DATA hDnwFMNVgZZ5miVUTUnfmmCy/yq/X3GulStEg81l15Iv/fsVCv6qQuj5VgtptqObKTBghwWTIZbkrvKWwnTydEkZF8WbXnQJH+te
# DATA I3oNweX3rXCCTtPGKBA+5IKRhxHf1JiPOyi8WtEH0wWpoVaPfHcBw/nATTjOjatVC5ATWISz4DIzFUQ/KTx/Rta0aeIV71G03njk
# DATA 9Qzp4pICX+ZaiQZ3IhdZWrWHb9B7eg5TkGJtY/e+QS72aNMS1aizWdC5XsRCQVb0tcvlDU4XjnLP25FnYO58lK1odV67sBcUAM8X
# DATA W768pKJvMlLCTuk88NYs6SAXbwZzz+Jdzp9CMgJNBzRLyWrCkejKYGtWfjDJUqZ2skAzcYnB70mQxVkj1+vedQr2YJC9wZ6fUfFB
# DATA 9NxwB3j2jN6DjvyfY4Yy/x5hx/Fk7HZWvoKlc+MEehcf8rQEexclxbVUBUtr42BqPZ6EScJlA8UcupvxyudazfaMTXTsT1HWzpob
# DATA QEvXvuzWz7XwnJsvF240jV9SR3gI7dWPUQmuk5gesiqcy+1DrZdvfeg0EU7NcJ1byfWvmySlG9MUpotxgqp1CY7q6se7fjPvyD3j
# DATA 0pbKZUBMT7RT0DSCiJJoQLkH7T0yd8mQ42PX0hoai9Wsei4FLbFIH07vos4pYOLUDYP5Ei+AlunyjxgpUR8ZlN0pqPudZt0AXnOy
# DATA UNSI2TKC1pSH0318Io5QPSwJrDE8QwdVHGV6zpNkmizd3Ewrwzw/NoBkrSAvidtGVn2EfB9sI84dVTfv8X1bfMmoE5qVZhyZNdO5
# DATA TeJJxEeh8DYCeHOH3+eYr4yFtQiHLLWUSZ9Q+XohvYqqsxhwYUVdyNxJkVJLzbKocPnc5SJd0f0JamYwhH3ln3pR350tY4PpiHmP
# DATA +Qtk3r1rEO3dYWLxx9S5C46zIrp398LDqlV6kWt8SlndN3E8F+Dw8gNgpmrf0G+WLpPfRIjZdrOACwfFijitIS3bWhIaM/eoAvmd
# DATA rRecuOF9mdy6P2aAD+YnvJL7CKyq6qoL5CQJ+wjt22LzK8epn6rsuJ0OrWFZf4mve4+0nYaOQrpMNcKDeqxPTUXLr9SsC9Q1J0cA
# DATA cF13HoQ8yoGtSVENYGhS9+5yZkq3KztuWCKDCr1PynebqnS6BM4Z5vaey/CsIekwH9rs97E4nacmxiTOfZSuZmRpOp5IaeDovSUb
# DATA 2wxvacF82BjvmwNBeA9KeTOvxafSMXYlp2js6MN1RyecfWvFXvmN87v6J7t60++UleQ80TJTUASMBzdPtLNeOLIndhfsZmT98WLh
# DATA entH0O7NveFI1wwo4eIPXoL+Q1+LtzG8jyjbxIgE2zJRPInRpn0KPMWnIrx1xQ7nQISUOii1611dr7C6iynV4dVLU8vpbLykn+z6
# DATA rccFKS094lR/LAtbyvKwmmLWRGYdpqsJX5+HTvjJrVJsk+W6xeH+xpV9XFQA+Z3Afmd7Z7SpLMTwVFcPplvTFYPNUUql9l1c69+6
# DATA CK9tEn2bgr4sezCuyVcx7SrLdU17ZLVWeV5WgK3XlQ35gC9bSWq3LK64hNVdbfSFZPb/es5hXaThtzjGA/Vf2oNWx/X/Nge9Qet3
# DATA /t/vyf/7pURVdT6gcA65yIudrmL7o8ICFjozuPv8vbm6Lfe6f+v+K7DDXoHJ/XaNN9jy/Uq9Frv+BB90JrVVznKx12E3X4bCSozm
# DATA e9dI073/IDMlJl2tZm/I97YEnjgJpqMo2HGOKFjWXg1rZOQjtAyRUgSpP/fIET8vqZChQt4cqloGl8CPMrB9lPIjlzfTfEyUzEpn
# DATA t7R8avBEFWbhy0CKiv4EFrf0Pc0fN9lJsb4LK5tVrtbkJEOuCEAnCJzHQnn8HOZ4nzr5/r+8/yXX9laFvP8O/vzLh7/88Ofv/1Eo
# DATA c/P9r9//LV5h//4fsBC4ruQh8GfWQb/cFdRy+ad9ps48k/Opjygzf/fgDKjWuMyASo9jAfJfPzADSpwm7fRdcF6htO6LHT8gIg2Q
# DATA QJk0eE782VwkFMhS0BWcfJPQao4LDMqBuarPEoKSEz2zEFdMD5on6HhDmjlnfLj3lOMo/DM5IwR3jg+TA7YEmz4NThfKJDM7Czpd
# DATA 2C3xRodkaTWUHx48C/j+/1J45XruhPVff/gLIims5A6fsPz7h7+gmvAf/hM8/nsqP/+P8NI/8ZHBkgL6QiwWiHQMAS0BYG7qTlkm
# DATA oGAa9btIOMFiCh/uHoT5v2Dh+V8jkb//W6AahOXXXBYfy9IDpViF6bHe/ft/hKn8JXz/q7XwEskAhHUTWSDYz3NwX5RnhMl1Z2Mr
# DATA sPROj3K3+Q428d0m2COrt5vvsMO7BnDuxuUvKrl0rLlyYYzvCWJZPe+8Yyh13b8LNRgPUylYMSZsQBfn0RKok0nWQzYmnPO9j8my
# DATA tLkRLAQsw6/e/9OHvy7ZxX9TqZWdu1pz5/oj0fH7Eg2r8NXs+RPxZnr6wk12YHzbqTGj/Zv3fw9ffvnhz338gx+AzGB29/Ksxx97
# DATA cSE2VQDwtrT/wd7bdreVXWeC+cxfcSX3ysVVgRApqVRlqFDVLIlVxVgiNSTlqjKFYEAAFOECAQQXEEXTXMuJk0lnxdNJeuZDr5nV
# DATA k8ma+TprVSp24tgu+y9If2F+yZz9cs7Z5+VeXFKqck933OkSce+55/3svc9+eXYcAUDbAgsrwT+1JezSo1ZH6m8SPGtf40ApOwQ9
# DATA VmP/6cvfqP/3ZYW1RlKMyV2QfmPfyCVT8xp7owRXTzwPEWvpOdH0g+vWfqEOwE1mn/nN/uR0DBT9Jh6Jm8FhwM9pZg5nk1N1Jero
# DATA TzqL2YjJKXXhLXNKxFcknVA5PftAYHCeiwKyqxFi5Ig/Z0L8k5f/rP7+u5dfJ2qGf4HpR36OWUBgJ/7m5S+Tj4fzTxaHfgB3sZ5S
# DATA jIFiXBGRK5MIDljkgF4jgoMGU7tx4/aVzgtvBhjAT0o2CYuAWiDR4SpqTXvzUOxzEvoAycuavsRXIjOuiPxWxqm1hB9FRvn3yBB/
# DATA zotEOVU4B0qiForOiDozCdaq6GFCtbqhFLq7B1L0avtGVGJNrQLOdAC/OQUuHzBI+FYL5KEDLQu1cexacgLhhDcusoa2sx7nN27g
# DATA SycqhjtipBLMwIqCh3mnBREvHkb2XRUm1pvCoWvqnRc9ktAEbsmmu0E1sAVatDg7VI3+YQrIG2OEpnHKraheavGp3IJuQhfFN84I
# DATA CIWBJs950eb8oOazSc7kAqWBtHRv/W0owij6Ks+MQytINlPFQYqD/Ugpf34qsMlwVEvcARypk8fkyJ2VagG9W1BNKJVGRv2fsNd/
# DATA qgbyNyA+KPkuFD3Vo68UWfkp8qFfelMC4qv66tVfiqMID52rEdIbA7s4PDrrcJwsA43JPTOMXK3FqKqgmOx9srGqCsXonhC8v1Ir
# DATA SaRdEfm0KHCZOpjOmkp+fMNh9mi9QJ+LxUnthGLdTWZWUe7dIl5QvItffhUdvBo3rNV/QLniNwlk2gKSqR789uW/CrkBaFTu2Dkr
# DATA BvSzaO7oVGoiMj5kleBoPsw73cN8MlrM2Rk9bTTQPQrfAtBlXhDLr3lozUAIYFiAwAnQoALVBTB1oUEhUu0ONV8sfv4Ot//PkujE
# DATA /iKNjkuPIK/UNPC2r4CJQf4xdZT+CjKg0XG6VOPYIuisvRh3sM+RE0UMmiA1OgkvTyuLM/rrySzc5cHHGrYh6odQPPOKaDgVLRFu
# DATA dVnHnFzjjobnTpcO9UA5gDD67mKq0AGTHLqetduXOHxIYIycAtTw58AcXv4THDRBQQ3N/RpuNHgstQhTeKEhBofUsQhnQgzMptMO
# DATA 1lRWFF3Xgnquvrx8n/lzNep/Igb76n9Sf/9yyUpbSCfRZYmioZ0qxa3AU7/qEDGp5hRcRd/Vlq/xf4ZlhTuZWtY/J80MHdorcBsc
# DATA m5ShhN7ThigTc3TZJ9uUa/wv2HslD/1Ocn+kJLZhzxpBQYOdowsdtcVM9p51hug7pYxMz+phEnVHo8kp6QD9iavrqTS3/bbxSWXX
# DATA 1fX2hWPL1323J9I8wg2H3gp8UeCWK7gzYVbGf8LT9i9wuoqOnhbUwBOi5bS8EqzLuS9CkzvFhiN8Kilhkpt3OzlL6Hho9FN9hi7i
# DATA y5p3nw/6NVLuuyt6/fr1+9AjXBt1zhfdEVL6Pt9T2Et+rG0b8+MuaCw4uo0cFy11BeOJyxMM+BTnerV4RKEsgMdfOykUQ73oYTBK
# DATA 0Y9LsF6sVBG8/jepwrhPwbS/1ZLQSKVSh0bpwh/o52EFTiLg776mksHmI5Wn7p8xFypoJNWRq6CgKhJYLgMQVciKCv1DwEwkVhxs
# DATA Ba4UE9ZjT4sVN0pgnvzE8W6LFvc7Zakp4Vhp2poHzVuoJKilh6PJISVCoKtPgQcMMciKsFPeTFyWcbaWMU5XVgnAsbjSlbiACZtW
# DATA i3GGNfCDS4tqvxcxzRdY6P7uD4GZgbVbmhh5cmsuHUSxHHKZo7hEQLmEcPLtZvAm3xsnilZrHvGkoAKTtIqE2Ob44aXIZ99keO28
# DATA +6zcZ8gYRKvVZ3Xs6e8jF7mrbisrqf3gqg0LVZ1VC2vf0KumQdcBv/Q9aZsjm0RonGmRXP8DqoJM21G/ZK3mFUtG+H8QOmyeBfnY
# DATA uVdwVEynmnFwFD+FeqBUjydjJ4c+gUjEav2S6vwc7fxbbgftkOu2p5Xl/sRp9WRk3mJun/7M6NMbMhdPjYgfwu4yFCngvX7dRAMK
# DATA a2ZRnJwkh+PG4QJQWwqqzweF9eibmj8z5gqrJyaoOpbPXkPY1CWgIXmHFgCKMHvFNvFEhT2ljQKoSPh9tsR7l5jR3lmubjSbL9T9
# DATA bv2KPodONqPfh/8fhH+v+fnf1u7cvvNv/n/fkv/f/qw7zulQqgst5cBSjAzif3KOcQBtwmCmbrA22FvRKZCcJ4s5lUVcEVUEfMa7
# DATA o7x66rfeZHr2+kndhs9U582veXdePZJcp3qbjUDkJuQZ9xm4MYNlFvvDz3BEiS2HapY6/LUY499uCjk4yJSXZawY5RwCq+Cw4y26
# DATA g7o0JWtZNBiGjVGkWg+VUraJUXnZzoD04B9mbCOewHjutsRM/4miATpWQXFvWB0lS/ZAeZU8MuSBZF5LB61OZCPpD7vPxhMlWPdI
# DATA 56FkZ4SdmU+S/HhyajYKEjncKCjNLrgnFECGO4Zt3+pjsjzhq3oymdLudGISGcARp5ByfMm7jE6C46of6JuWdf9sUKYh87IUZc6f
# DATA jSpaBfAW+VP2HvlXMOS5qU70yCgbwtLkPWEP/m91WfhX0LAFDaEJENxUXLe2aFofnU5Iwx3ZmGW3P2aa4IghomQn0GPcer1el9rH
# DATA rH0U3CpIn/2173ahrmMvf+c6V0CfDVSsuoHNO10EsJBew3wgTF4+ucls8r4ObM6adR+uJza2gXGOxQSRa4b6GCHNu/PGXmfr0c6D
# DATA zRohHc878M76zELBP0zWJootFkPTg1Mbf61IC9y8J3i3HahfVXbM/4a31C/VPKorKd07f4U+Nr8FHdLvwL4My6Kuob9WMxvcyX/z
# DATA 6qdkf4fb97+QHyIa7H/96j+mLhBkh+ear6o8246TRQqP0qbdjwAHSrEgzYTgn1PUq/LP5McwPevrmKDxubprgVqXZ0M9wCsmwU3o
# DATA p+q3nwQk3q+m1aWqCc176ggMuVMo143nEA/uAWQvQKciXGUH6glqe2tcPg6FzVkFYI8cTUCtrolOziQukB+xIVeByPtp7+H299z9
# DATA ZHSnpsju5sdhEfP2wdZuydu9nfte/YUa1+oEErYdUqUvYdP9Sm5JspGLTRl3JCzpH1Ev+YhO1TvvkIGj8PBcYmD/oPY7KXf+EYf0
# DATA i+TVnxNRA5fc8gGp44Te3//M/rt6IuAjRenQ3gwKpF+BB696RC5vNdHA3TUlQHit/DKB/B3GyaM7nY7OOi61o38gLgsv8g471ZcU
# DATA LNIsyBuCcsQEdEiTnCwNVP6AznG7Ds93OrsPdrYffq7OKv5S22vz/v7OrnmwvfPRzsOHO58ymKq8hPL5UMWO8HTYNh0rY8058+Ko
# DATA oybSdIpJRLue6CdEHdrODg8JsrZ4mYqYJImKiCjF00xdlub+krwE0dXn1+xuALsCCDD7OgHppeJChnDcanFF49qLgN7FZhWmnLD5
# DATA 7Fs7XD0BhOCAbZFHvz8fK1FcRVV5b6SkS6dljuExVwr2VxSaDxBoO8O+BHEPogtCvZrYTWRYpHTApHoZ9LkZrtuZSRvtDW10x+jO
# DATA 5a0wY2gwPLO2tN5EfR9ZEepaWifzRFnRjFIq2WgKF5TcfBIMMgc46BqPAQBoIz4jjkQXHQU5Vjm9ZSbs9Up1ONYtMZKVoGr1Kqhb
# DATA PZOVO4upz5ynOq0g0fwnRSH/ESVAdB3UbcPnWmAMd0km5Tt74/DHiPNsO2lnmu2wEE0DUxPMoQkhghK0qRZjjfXaTw0FGngRSGRM
# DATA MT+ryHNKKEMq8TVZIxLFmMCG8GtyoLZmE+Qq6Lr/T+hgiL6EKHpjLEkoMteph3VwhuW/UkBpJrkLnxykoC/Y44fGLZUxlzvH6lqo
# DATA b3EmnhZIhct1hKc2F1ZznwUyML7Dh+qeDbgXfO+mj9CK1rxJOWjoCQUdaU96uPi4N0VVQQO6iPZHNe3UxZJ2+ZuFmgVtpYbfU3VZ
# DATA Pp3M+ua3ukksX7m/tfEUfyqVJ66pCxnH17CiShz4M/KAJwbxE+QIv0lwIZUgwnFLIKq/+ks0Of1r8QXUgIxZlUWtBn3HWD29THUe
# DATA HuwF+OtPFgNAeoU/j2bdZyc2jYoDLlS0FIxXpHHSVAH2StFYMRgg2RmMn9dAJcvJuyVAzReDM35qqo5FpXXnqvMQmTZL/7j2QXPw
# DATA AlbkIHk6b7+VfQD7wIbaqBo5egZe32g1bvy7VJJRSJc9ACV3jWsllCCQohqPPLoKLwiwDpIEmPIUMpp0mtB9oCEtsxV1ZUej7rO8
# DATA hVWW2BO4fvhHZ0LWiZAxu8pbYQP8yoHaVZ+b1PDqYgsqcECJVsIPJOrG/+Y6x6MB0tZrsBj3pbPKkQ7MQwcO/NQBuxBHm2GCEXAl
# DATA 0JCLyDlqUEeDwt8VHQq+GBMOmAzDA0MXhzseDsf9FC8H4r0Gg4MScAul3wVJ2L1v0XYAM5diWlCrCYivnhmlyBvfTLODW23/yVr7
# DATA ymPnCAuIIDqnsVw0z6mmi+ZskvqSI303mfHKihQ4VUTbo/Tl3zMHASf2nyH/ZZH1V6ASUISIBNtfJLoXCV354l6I28+G4xdOsiLa
# DATA bzgsuYnxBe/i6Wzy4oyMOHSaHFZTT75QC99Ke91+/yy12kNDIWofvHdNJMdtrLYzl0RQdUQlah8EZdlODxpz6CreqvjGZDghqyjt
# DATA nI7VvpkgCDt9uOJiuoEcvBhbYjKOURMeHhMSQ0K2pGuj7pX+C8MzoOb3RdosFxmOdwfMGgXw4po0vR5aOgeTcpL9ce1pfgNzOMzQ
# DATA CeFp/lZWO/jje4ri1u5lAQCq8Omh8XBKTvxHcQRcAJo6enQLkSPp79ttopsxO6i6UKBMtybcrscSVkhTLZ2QEampwDsCqA/wDCLU
# DATA khD2krxKKF8jMbLvOLig4oBxX1RnkHSk5ynFU1Ml8Ij/1jWd65rCnE5uiCCg1BxRqKDsCX0fcZsao5TKE0pVINc4R20wVuUiFmDP
# DATA 3zJ+Qg3cNNBAlqz6Dy88FQ3Oo0YlhB9ZuHdkjszc0YnzTl0uP/0DiEagIwE55+coBv8CJF4Udb9GZcnP6clXIBP/Dj1uvlJU6W/U
# DATA 09+g6DQbQKTPgCjIPXkVR6oFV3EKOEK1qHnz6q/TYkhFkzQWYKHqiVAuBrcNEqyMecMyEGDjLasVNUdSPeZ7ElRuMmSJ3U95nYIs
# DATA VaGKHwUyw8axe7LKA9VWGzGAjT42yI+HGe0bnBYUm8DmgzRq8Ffx+ecIuRPS23rmBaO9e+edd4obwHQCF3JFVO91ftj+UMcxmfVg
# DATA 6tGUcx1ZtZX4rBhtB4tiuqHxcwTPAy8PvA7VbU4Zm85xwZ68WILECPiQg9MR/rbsZhQC7Zk6D+gvB5z4wO41tFnYDsG9Fj/QujtP
# DATA WGOmQuh4OMnEwQg81pPAtfyuDXsowg9nkzHqdWhG1e13Tjnl84hcXxCsw/ME1xT1uZn4A30NhSVBj0ahQdTEjq/k2rApe+RPv36R
# DATA CucYXEqUPIJlpb7ArQO6YnNLtd1ArWp3FXG0AWKGus8afGw3knsEC+kTam+nnvIn8uV3kv3jgeK4+TzRuw5OU3cxP57MhurUDZ8P
# DATA OHx2PDiFTt3jSxnlxCLr7RRgheeTSZg55kgbWYfjoi6gPnA2fIYowi33eOGCCFuQCU+lda8Luub7MkXGD4wXO3Gwut4m2F99lSu6
# DATA FtL1ydwFVYu6q9H7nuOCFKUz4kZrazpXzTRp3S5ceE27/MVbtFhG528OnPJtDK2AavUhBcsW9goIOqNgmocG8Zfoh8XQTfkgEVSk
# DATA Ypg/VLt+FUOprZ6PH6MAyICX/EgdDi8k2lZiT1CdgzTEmYLmjtI6p4zTvdQUBzwW4TjypNNgUDPFA4ExJi3HvQE7lolQC9drjl0i
# DATA alBUj5W9JtMbqQ0o0ZCZQyULzaaTEfs04jO1AKvozbFgJ1kHXlZqEHVsRwS784DT3GvlWj25ITSGYOAZ9tCFglF+3Pfofr6nySQW
# DATA aHttIukMya8MY6CxSnrbNopPxHQ0QSolVFwDFGpVvHbIgxh7XDChVYRPBSiGbudA+60fTiajmkQ85L9p0HtzWgVDODhtnJ5t2Coo
# DATA 1CDxbia6efysic5ISp4ZTOGPGm0jaZHWAfbGJu1+QK/9fT7jLjTNYOyAcx5xfiFkDegkEEMWoOGnRZzV1JX2Bm/rj3wx0JNmkPcH
# DATA JwtkACvnVP6EScIqt904OxmlYf9qJRVg8tLG/AUcBnKlwHGju7dfIgsyJ5f46UTGEfgcwHQavcEAHK1Cw5PWCbsmqDo4VXVOBopX
# DATA 6gfgE4IyqvwNTIV/D8cIdSsfkcul4hSzwWl3NGK08Rv87WgymR52e1/I+kB/3ZkNaBYdo63RXVtxhxz4avqNTUV5NsWoVNm2YSVw
# DATA qIDp1CgBsFOIr6naAnKtVd0w83+oC5qvBZIXMXPJMm3BNQ7V1aoUaLBdSBHwSaErGcA//LV1pbLr4twN0A8g0nVM0WY/MZYnmGig
# DATA z1rUQWI/miz6R6MuopOmz3pACLKKrmE/J9Au1OEDLpQBe/stmoD/Mdl/uFcwKLXUk1nfGGDYklnBWGoNT3prVp4S+4WZEci0kM8H
# DATA XbTHwc2g3x2pL19vBn5CfkVgufhTuKXDNd4fv3aaMl1yzWXQ5z317pGOrjD9NOOvOefJjM85TFnpfGC7iHQkBr583P87Wve/JLAo
# DATA HPEn+/uP9wAKB/5YxfH/HC1vCHMibTRfeog6enOA8f/n6GT1MxNLVDx5BRB8MNaKy1ttdUFb8hXbqL4uW9uvQjvUl6/+wu822umQ
# DATA VAp6Bj9rhqyajU0/fD1AZIc8pix6d+7cZhHgxax7Fm1E0mqSxeXvJU1tUWFu7V3bnAZktjuxVbiRyUwh1gGXzC+t1wzbwk/0MPY2
# DATA H360t7+58bCDO67zeGd3X0trXKXsBp2xSIu1sNN63u0DmffDeeWNW581Lbt5w/lELfouF9FSmnNGSzsaHml0UfXbrnYsvBaEORFD
# DATA 8iGPjrMpyf7dnQ5xJUD+tju4bvfZhY+DgdWhdet2Nfehvydj76u/TjYeb9WdkwXAQIwU9GXymWoycC6z2EDsXOZ6icS2BsxI2Z7C
# DATA 2z0MoqqJiPpv5y9W6YV1T/gXRnMSzgmGEv5aUlemhERf9zwewAN0dwcM7d21Sw3A9l99WKWPUSpvYq7z4+6MLDJL/JjYjTHmk4Sy
# DATA mnNHiriRQK3kS+OTEZENHeOIfSHdL6+v8KK0vdVbgQMHFnhf2UueHUATbaV0MCYjmIya8eVw3DXs6EmuZSRH67RRwR/M+NZHp3LF
# DATA iyKzTiViAmSlT2aYQuMgVWM/WGtfri9Ba3KWYa0e0DDDunglyaMFCBeXzNx4AjWZrrxeMidlAxQSAC2QOy0H4RdtZzLKO2XErOVy
# DATA xn+2SGhxQ0+pT1MjefkPKHr8JXpffgm26V9gcQojJ4cx7W8DSLpf46f0nAXXL/nhrwy0HE2Jd+VSD9EGAi9pmVI9C/ae1jKz4d5Z
# DATA jHDuiO2xEPRwiv4fjDr/Mzk15JuMOHLWWZ/8gwQLAGK/mArPPnpAzoV84lYdAOElue7pe0hcP5zV8Fq8NnkHfJUpnimXiSDU7Rw1
# DATA MXjrpwgABDDXmkakYk15w0nV1Kkn6r/g/k/bv2nv6q7WhTTKzeT8AtNfwm3K/CQFSzM5AOXi9Bigx5vqD9IGIFosDYS7RT+yC4Ft
# DATA XnJBdgWLWvwaFr+NyORBLMFYYdcXictFXc/1cImYSUY065sweDF3WhaSuY5TWVLF8Cg2hmstv+6YtAbFnInxgqpRWQRVfMQrkHqG
# DATA yrBlobJzO3ARGE6C3qgulvSmqEca7B8+/RA71gqqJoFxAzrWcncC+TUcHam/wSLDVwaXK1yLU3ZOLRXKDLhC56bzDlvWpy2NJraV
# DATA Lp4aRklopV1VtDpWXgmBhepppVVZdstB82OZzvA+FCMrqWfDPmBMK9btRi0CZiozzhDBlesAwrBNnWTtBZTB87NKfjDlAPc0mmXX
# DATA DaqXr+GFlk270QyGVD3pCEJwNBvkxzUNMWF6X/dltHqJ9dRfKwPgQg7UHaKzLVefqKc7XiWODo6k6XbktcAQxBQC1Xtov0RvQ0QT
# DATA Ho4b+WDO2X9qKeeNIquHC3OFvk8RV0XKngoOanjhXGiLgnFGdM3jWMIxj9M3JgUweLWSG2xqmnPEApkQjNtVe+Tm8+7s5mh4aPHe
# DATA bypBIa0emPR/Ga2KEQIIqP1nFHfyjxQMalBpCt319h/uKenpv0i1DQlLv8A7l5TDvtIux+q//1HCQ+IcazvGOfliNtkREzRO5HtJ
# DATA XNaeSXXae4MZpANWZXj+m4VTg+xd+2HyxULAqILRbTT80aDfMdvlgDdB+YKW+6t4gyG2iBtAJPW9qakub0hnzMF+WWvL4Ua200V5
# DATA lyLbu2yMgLsm9mZb5FyGaCExUU7F4YSaobvnpWA3K9rl5v8AjQg3aaGm+IHBaWIvXqO41DuI59WEPPrfGe9euDDblwdUYdtzC4Ya
# DATA kB3IklyFuts44eQVI7/+i++LhpGPf4Gq3q8hQENfa35VGiLGR/oeeaK57rYcBVAw104qzRdn9hQso98Hhoq2o1Uc3CIYMcdiauYt
# DATA 87ZTR/u+RWbWUUfF14jX2XPGLDAro3lfAJlbToMpJM3GPkj3uAfuFncsyo9wsDaNjtjqDwZgJUKxp3y/s4rRfMjNZoG/KKHkYi/p
# DATA LFwq0tYE/qAN7WfOXoEbLbAAjhiJby8f7dBZOe6X9HJVPRbHhTPHGuFMTWn4tthuy0I0Ft7AqEIU690IVlmXL4n0+4P+Y9ig+B3w
# DATA Aa8EWfnVxnKFUCh9sMRzop4IqWV4dGkBrmDVdqX7KQPBeY6qOrXC/0wWNE8ngRDViJQQajq+rsK6f8nY+S6IXWBwsoalyMhjA/bf
# DATA aCEAP3f0s1CSPVrsCnp7g2rTjhRCwvReYD3B/cQLqQ8DMy7jn4JNe1lbCrv3+s4qKMXzlsa/7L1EH0wpONXIWb8BnihLbiriQiVc
# DATA ocB306BdBEpqodeIL5trRnY1HkscgKP/e1P2HejGso1mamWlR7mG5QoKFtfZWidqdfzBzbo6WfVWIgmz9B0Q11vjQ6JqzBlHPWbg
# DATA aQX2vXrlxXGdUQpWwtOloMym+143o2hQeluKRqjpAW1/vLX9WWd749Fm55ONvU+yMAIjsk0dao9Yc5FybkWjwbNu7+xSM6kNTJ15
# DATA b1oA1BFaTqMaLvHQCLXUoTp37EqTsyxOOIi4UpwFI678yIcvvUvdPWATjFHArOTV35koVDA0OsWNRv0rFEWkEl1r1v1wDM7liMr8
# DATA X6Jw/GfSm6FkMR2NpLEBOkbMuL12men8v07rpmL0fsC7C5nLiwK2YiPZNYRop4NUY9veOr5VVflWie0wZsqAEEWe1T0SE1GM4sUe
# DATA t+3ya4yTnIBde1N95rASD+gcHh2Ykm05U7D39HSRj3AWKqOIAS/XRqGU6bFv4t6rFEW3SqjcyMrF4gFMVRc1l2XBu1i7ElxuDua9
# DATA m1jrTaio0b+5thap3yHbto1CT/OhRGnDthyGRbppGwuYdwDSunO4QOkdIcPWb7177+n4EoqtSJwpepdRIlXOGkU+V0iBohGm6gXT
# DATA OzpwpX30rkOszSK6XDOTJGBoe+iJWbYszmJD+dXTwSHDHBsav/Ngs7NxX5H4xxv7nyzxZcA2A0thqHxz9jB8xB2zAUFRzu02Bnuh
# DATA uAvxneLOGpSNBW0yTRKBvEuFojoZAi3FSqvr57kLfsSGaUhGl5Idpx/qOtA7PC54krFe3IaojgPHxg+kxTGXO9Fc5+lHuzvb+53N
# DATA 7QedBzuPNra2QdkofSPEyB9vbG8+tMX0G6v+AOs9XHMdXA710JtECu4CcA1FHJf4P7Qzh7ZCC96lTQ86dBVgfwKfpGAvr7WqOia4
# DATA c3aQ7j35sPP4yYcPt+7rqdANYUBtCDoRypRFYWsHY4pvMPNy4Bq9UNU/RrKHqp/T7vPBagTy20S+rQhBNdirkY0jPD6i+4YLaquj
# DATA vI60CEdP3mFa0lHNc19sGce1YtJTsNCBP187FM39u7fu+HQyjTgE1pGiLHVYA+1ukQwYkR2zkv677pWS/Rd6V9rcEqVehNHRus35
# DATA wzU9CzVWjkqrUG91aUWLbnByOh70nQZjAUpSa+Z+UY8fk6zu2FLbmTgIS9C3rkzCYgSovXIFKvVtkonzCDVrltCyC3epeZsFJPSR
# DATA xv8tXPh4aQhzLaA+uHbkYGPzuAhksObK67exfKG+Cc7mEivTflEnOYiJXY3aB+jRhL8y3Er0fSzWikutBKpqTc4pYFT3AON+OcBY
# DATA QKY9MB6Sgll4mSeIhYp4Y66Ttw95NvU7gicZz8OiE0qClfmC6iG/tlYi3ZTIWGuUnVQGOohhN+ViW3cxn6R+sO/re8PIegvDiGSa
# DATA UR6WLWh8wrxQIqxYj61KSBHysEL3dG64pXt85fiMIProKzeZ+y/uFd2cNBSGpyhKrTuf3q0oR7fwv+LG03KM/IoRcCAd/YPSN3ir
# DATA tHzflRD+aDCbD4+ApvImb9UceicPQ7Zk2xryUNrMnthXeSutM3RJIZW1hCSz/oLOqSp0zZbVPEacQu00EvZQ7cL7uspW0AhGK6KJ
# DATA ocUd9Ty1senyMUjtOFK3oklBauhPTIxUZ16Fuo/kwnfjBn/qkS2cCek0LoONa+nRYjTqHYMT0HRwAmdqOhs+VwQOf2aFUbERjxP1
# DATA lxM1Wdm33Hd+J4fXThGgZww5kz4JwSRNRQziYn6XYbmYkuRv1rVWpwJxgMuh+QuBCOdn3HYhv84IYAHDDj0lPUH4dMyQ3KszZzco
# DATA +eSKMsKyiq4mLhTNXuwmXCQIyGVsWzgu7mV5ALP90r8wVxjrtVaF/kdcWqlVG8NBD1xTKLfqIYBGwKe+QP2J55kpmtA/spV49rq4
# DATA zE0Vu1K37tPVxO6KVrC4cL58MUpF9+8kDxEPjtJ5LHKAWoFMo8Qn8mS6OFQjSp7sPkwIM54yyTKsG2H0qhmeDfK8UU0rReH6zwYg
# DATA gI4oQ+mYSQBvXvLIL8Ss4c+WQCYXQhYWmd25Wi/D07g/VbxF0ke5I3Rd6PWjzembj7Y3Pt34PihSQT+mpo7ih2J6J1wW3UjmoMIq
# DATA ylBxREVbnUeEQLrm70s7XvOX5b7XYaG2561Q6UhFqoFLaWxKmy7ar55Dn6J6vUC+QdvskojXMbhrw/JMpQXI11ECaz7KClz7fVpu
# DATA P2iH/NqrDRkJuKYb0DbG97Ad+w7klURcG4vDg0ZzdcKHM4uWxEIxwe+9mDPMpeLcZ0wHLCCTqQe8UCjMB7xDzONVkwXGgRwZjvuD
# DATA F4Q4ksXmWQ/1dKZogoXj8RzMZdpwspN5mEMSQEtiDy2F26GEhAyR4PTFDDLFqwgjscPfDvpHrJjBrKb0hpwvapDz/tDT7yBvVFhV
# DATA 5p1yrBgepleTog2NUg6majhXZ25rjkKs/C7zAdHi6D2+05UOwDPQUyTyxz13UJLV+huho8tc1Ez2ckLBGyeEM+CE6aLjfTQDYI2k
# DATA 771FFg2aariF89t2LM9yHiPLvOECvCeI+5oaJKbeYFUd0tlAgjb1B9Pc/DhcDEd9xrpS1wtUq4C3XgmQ6Y3aQbra5yQJPE0UoUJV
# DATA oms46kBvUEJoN5eMN0EBty2araj0Rky82z8rA1livMoBx0PpgLYa2QWKYWc46+cBZDUbvBj0FvPu4QixsrbSaGIzcIcnTDDcWaal
# DATA xlTtPFgZaJ8mGy0Tq1PShiOBAkuEcbwsMENQZkkydXIlqzODKhDmGbFp4RpqQjEdZJ1S7TIeD1CWyWLeur22xipqSgUpPtwzf266
# DATA OR8v46IrnTTJRVdC4CQvf0XuH6s65v/VT6M+4BZA55carJTyMrF3+T+jIgf80H+tjjrmhcPrIlM+JU8CYZSJkDg+szixAVE9ip5s
# DATA 0z0cDt1oQCsJdQ76q1At3cg5uDKL5pbh+viOIgLpNkC8cT+L7NdI/J1M2qIOJqxq23bbi9XDZm2kXmoiy7LKPLyigUXyZQF9xfGm
# DATA GOr2+lz6apx3dkInUHFBSSdT12Qjidaoj/mkcRw+I/uQRkTx+k7uHv7upkEUxJzEeYPWi8cSy4Enmb5m1lwFV5o5yiEBvumiTAb3
# DATA GRP4Zb0OqIIINC8Pg7FTbWKcmA8G1dtYjNHh/WSYw62uM/mitQwq3pVtqJq6AOBlzF2vExaLt677d0L5johsR1JCiVMnPe8zmyTK
# DATA dnWpgORGd1vi0HLJQUR6I6cLktaYK6ld2EEdcnWqFLSKIwZuuaRJET7qnDQd7FDAfbk9ctDOKjsaR2UUR9xDNCY8hW4TMrcXD0Bo
# DATA ZBkz7ovBmcyYdElCbtPwiHB4M49VQN8YYkFbDXQU4r+gtyewrP/gWA6++dNq9QwBgjUfUImU7QJac4FyTatu4FrLJwtVg8SC3J1O
# DATA TjBEtvjZsqxgjQRcUV9+hWgQ2jVUu+1C1kYT9uFYba58YByB6jK0xfU0wy6wMRDVlWTi8gipn6mc7R8N0Cd3pt2hZpGBcQjZnH1Y
# DATA J1RmKuygzC4zcHjqKBIHbULcgtzfxctuk32zQEaph/2ITg78HycHvsFEyTWedqJBzkW1rB1RepA7wpwV4Od6ypveCtQTOQccm4sc
# DATA XjzOGiIQUn2h5lSWhJQ6ssRFcNGpfti16y6pFgyQdmSWnc0qGjFqiShT1L1CmapupDybyNNhCFnBrUwDwl/T9/04AQjFpqj4x2KR
# DATA Fv6waxGoa6opQFvJlkyNlb/I7ijlrrrrf3DZql6vDiONuvUESiU37MoRN9ucNUGKg8VN+xQtVpKq9+TMYMQlg6BXIAfT/1d8Fb2O
# DATA 1S12NFCE12NWscFppZC2kToyvIsB3HQZfbS7mY8bfBHFcWflrDmiIZlpFqGvswo2BjZWiJ1PARviQwd1zP3MeAcUw7FTTf5IjT7O
# DATA m1i/XLRaSp5O0VeinwUG1aK5MbWgYwf/uMJUuZ++3mTput7YdC0/Z2XidhFue0VlaUS+MEGULe0C3ozelhnzHYK28Qas78SOdhBz
# DATA UaGNA9XTWJ38Q+ddpdJWfY2xGFjqpg2+xDLdfnc6Z5R9LyyzMJVYFW1DYV5zR1drkptzekr8URPsSeLiGNmJpavQBuOJKUVQn8Uc
# DATA nG8e5K/L8RFF3cne1DKSdsPVdUCxeeokL4pcgIPtFmqx0mwZhJXWcwUe09W5VlW9mJGGqqvFEKIq0Iq5Ap0RVH1uERXpYtKaiKio
# DATA qHQLauqMumeTBUZuO0JIyCYr0pKAVRZKJdG7FCzpSrVl5BvFh+r7TfxTcRFx23ZUtO4l3GRSNmyoUirl14QYZ4PaeSFanz2mzWhW
# DATA D29BYgkNPEw/g/kXwIJmlZy13gziJqo0vZ4pcvdI36equLySF2edYQofdafy+rQsaUKms+w+H8yGR2cYH8+kqFlFlcU3XbNsbc/b
# DATA NKbqclTAzXBLd5WMjPTadkYygaxE6W+58zXDnTWeT7QrTiJHr06dqzo+RlpSkUHYCahyGZt6UEtvdqfDm5Ad6Sbl7kjJywDaoH1x
# DATA UyOCTgHrjCIGRsPDxmzwJ0pEnjfQjNihtzXvHbLsT9SMj9S7c50JqD/o9jmFFU7tyURNxGQ87NVA179+izAWT48hdVNQ4D3zuVCX
# DATA +boTsMZxhxvwD/m/aYvX2xmoMhSrUzOXR+7ZbFOOrYwrdxrPkYJ7gli1wI1DTXD8o8NJ/8xN16N7ikq82vrarTvJjQT/UbNVnCDK
# DATA S64G9QpkrMhbnfKVWoPDW1b6wJbkXTvMH07U8dkA1y0waNURHaQkoRSpjayGCRWFoN9Di96XJnk0uWUTys/Xr3768teE3vIVJoN+
# DATA +TuMvP8FKBEjdxJvDZgH8T5FhVQD7I9lGi5KKUawYEpqnw3CZOvotKYYoyqVQOrsNE+ePNl60PBFxxqld0FPNsi0i+33OKjqztqd
# DATA rIwsVN988UHXdvZwmHUx5XV3KtQw8LEvzXVzGySERzIfDQbT2i1mlHGtLyeFIFSE33rAPITfo/W8vJo/efnP6u+/e/k1m4Ah0wJh
# DATA 9YVZvmPQC782qSt1tj4y176G2feakHOWmwb+V4s79ItXfwUAEn5yTRhdzF4fcrpiuctYob81wWuYTwEcC90IbGJ79ElQ9JUUAhS8
# DATA AVry1NOa42cNMqXhn466Gp+AQtUGW0Uq1r1MIx031ZdXYabNMVTRBqlYBdisVomZC3O9NeSJamjmEDfbJEed5chBVSn8u7Exe7aA
# DATA 7fMY39SEfNvqdPqTXqeTiS8b4HPZ5U9qqelZCo4dE/CoaR1oo5axaem8dtJrQbssiNGoX8Px0cTAwsYaVLdMiuMH2LrWY9xkwOmV
# DATA GNeXltH4t1ZScbqL8gpfSv1YLnZaLq1WSWCrRuq09VaNSiqvHG6LqyfUM1t3UU6ZCnWh1092r6gMJ2ThYlibjgDukOkvR19i8/HJ
# DATA Yr5QN9mzjjrio0U+fD7oPJtNFtNa/ON4p3QpNZxuDzdfSlqAuVpTgN1VolwrdTKgpBXrB5+w0iaOwOmqtA0eLdz9GW8kr4WJxJZP
# DATA vesxFR1qaSVqKFrtUPa1G7cDG3h1iBcim94B6EPqWaHYxJQ58TWxboAYbwN42E+Ny+I/UDqvZQ6NHk9cLPeaR9qAyWnCARIIEenS
# DATA jGjc5IAYnzM9bo4zhASN5Djj9hJBGRJqpIS96E5KTLMh+HZznjv8hG717hj4Ny0C/+DLPv+yEY/8wKC8yd/kOIi/ZfakMOkdCHH+
# DATA 3PsZ8Gy1Fhookg/PFnORgopZFQVoavIvSb5kBYL8yxyEpE096o3nI0cEcdwRPH5J1zoi3BNgcZOcLl6oLUTnSErBXkuVxAVnuw5F
# DATA djr3dzc39pMf04/dB5/u6r+3dz7aefhw59M6pb62zdDdLm8c9bEB26oa0WmKVztowRVgcTSNI3hRg//U+cnDnfvf62x+5l4bXGkn
# DATA EihNew5vaP3FiZLXpGJq2RbUKqZ6MhjnEKPQzXvDYYs9jcESOp63bmUgQKiF7aBTaaeDu7/Tgd3b6aTWQzsfPhsvTnDB4c/uqLG3
# DATA 9fH+5u6jemJ/f/LksfQupOf0T40qqCej7slhv5vc6DQTcnodzmv6cukIqiTRSLmyJq8T5o7xvcEZXSUityoSn/fOFBc92XwxnAtX
# DATA AQ/QeUCVGXSf+xzagfucW/LE8EwHlL78B3vVMJdJc+8IvHWibqdLXE0RXlRCnglopt8BGJOiZn/wb//7Pf7vpDv70aGiQdOzb66N
# DATA NfW/u3fu4L/qf96/t2/feeeufsbP33nn7t0/SNa+jQlYgFO+avK/0/X/zrWbi3x283A4vjkYP0+mZ4rDj2+vXL9+fXfQ7Svagdsj
# DATA zRFMENF0MGQCtTh5Mj9W0vSz41iYoirfULWsML/Udzr9G8yjQLGA+vXn+umzwRx1KfwT8NhGw0P9EziK/nuSr6DPFFzKVRHNluHW
# DATA pYvMTGOKYus/oU39t1TteM+cvrpaW/N0MexTH5j46j6gkkFxjEm3r5hUb6QGlBi3ANKEGDWDufqqQbNORskvEH2teA8nIFZNTCEa
# DATA Y9hXL1oi1oY8qFCY4EA+GxKyIr2UfUU5PZUZuoCn5fP+cNwY5t35/KwW+nm6I0gfkS9zIkIIVbWzIQSCkJQ/GWNi9C5lsDnR3zcT
# DATA V0bnLvHSN/jfGg0b+R2NnLjWcDxdzPVLM73bE21W9lXsoGTT71jTzkOjiC960+HiNbi74q1dSUBTMH2BeHuSP1PTr46D2vL1ZDw4
# DATA VW0snR9o2NSv/vghIt7eg4ODx+WIAvpQ1wlBlHYwG9Oh7WGnMxwP550O94wU9ZMv1EZIHWwka3gg1YmJaIW+OjEKjbx3rKQB7ed7
# DATA ThYQA1VyYVSsNgQW7LANOPH2F6zRKXgH4S81ebMz+vNo1n0GmyHq+OrN0RP1rGvnAGXXyWIuzoCab1O3rjmNj6fV0kAyaMKyvTcD
# DATA Xb/1TmNN/b91GOwIYq2hDPxoNtfTiyo93h2cTOZM63Kt3aEIHVraboIVJ3t7nyTzxRhGBocBSqQyiG901MC1xL9wQWkFGzMl6w2n
# DATA mDqEV9r9ivchenB+tvrRZHbanfUH/dXHswk4zSZ2OeVb9Re8szNwQXNnUxdWmCBOIHXhdqiS4UscUBDd7fmTx84AwaDqDIwo7NCu
# DATA ZvBE3wA4hsIJR0NYajEv4Gc8xaBqERx9k93xbtyQ8+jkZrWL4e4FLnuQbixUD2fDHzEWBSibPxyoi/UMaZr93F76unOAePX9xdGI
# DATA VYiYyR/V/APNLuvwMdJFmBZaE3HXwrdZg8tm8XHch/jh8Xx1nxNsuBP1YvX09BRif05WTauU4ca2GM6s47aheMhAUWjYVjOIS67d
# DATA FhhJcFI/3txny/p6VsHTW22UcIftit0D8wMWXNw6MIEt+I8h2y1Dvh3QodAehtdnsa/pmo4MQdtH7ywzkGp0AAZzccyTt29p46Sw
# DATA URaZKCEbCFeUJe8n/rfLLIc+8QIRTvdGkZaJutTOng0KHBWZLQs7q+5JzA3+UgZD4wdJEkTU0ldmMXaPk6zR219ezUDj7tz6bj15
# DATA e+0W/Oc2/OfOBWHY8oZ9L7kVb1qa9RQN0R9khasfYEMsWxjczMlRdzga9JvIMRLtAG4HkcngzchC1KL2ynqyT5s3Zr0smbzf+6yo
# DATA T8YD1CXzxNwDEzI4z5yoor3k8c7ePuwK9Jj1o1qhc+p2dzKlMDlrmBMKFHxTT2qIV3GkNvo8c/xK8sUIDnF/3tA3FkS/9KquQwF4
# DATA 9iPVemMx78XUYoWVDfMJENbunCprMJpGLf0BsN631taaa2te0AzV1Zj/CKxS8dBD0xyX1bXSN61oh/l88RfdXJeo+aUbts+Z7S93
# DATA VXX6B8LGPH4+mCk5NAcf+PxPFt0+yHSTeReVxy0A5OkOx2SDMq7xcPNzWDwBE+C1k7wptDgqAF34LjNTs7oYjTBdUW2WHmys/qC7
# DATA +qO11e92Vtvnt+u3716ob7y4+UL5lETe/mRAzPpoOEfpvW8zPyU0D97GnA3Uhxgwt6KDbxZ556Q7RQGF7kQgoGzc39/6/iYaQNTN
# DATA S92dwIEsfbC1t/Hhw80HKIcNT9R9Eh8/3Hq0tU9PBy+mYFeEp5ufPd7apaeTceeYcuTaKkzWWjt37Mpk0qnZ3i2dkfEX48npWOsF
# DATA El0Tmbugp3VoBzzkQQdsmwRu3MEChHS4ltW9EvBZZz7rHh0Ne7qMXNa15L0WNQF/fHdt7Z3173731tt33rmz9t3vrutbC5bCHkQK
# DATA LRvd1hg9txPuhdq7C7jB5mYRwUf+2RnKZpGRdWD3zju6GA0iHU/oeZo1FtOpkoUtCp+uz9xQtnc6u5t7ivqqtXyw8Tn88+nm5vfg
# DATA 30c72/ufwB+fb27systK0ULlqrXJDOIMsPnEdov8x7ozOHQI49AOegRcABuSZnwzetvPe6YeA74AnyWHg94EAEBMQXkMOLUO7bgD
# DATA mMkDvSXbbblb7WPskNnd1tjhN76z3flk5+EDqP8sT/QZuIf2yOd0XIGv9VlDbm5wgHY/OLV0xBIo8q4wNAo/x9WW6D0/GMwmioF2
# DATA x3kCod54YBm+R5KKRrL54ri7yDH4o9ejhBEn6ndCDSR8wBvOBRc28/stv1Fz4NRsrgepGWiecU9ZCqPJx0U8OBAXxhQqiT2gZlfp
# DATA nLnI3LxFrsk94vke+ku2q+eWJh0qtfvmngWrSo4W8wUu1RishXmCDthWrySv17Gtaq2B0O2SPfQkB481SuOpBJrkR2px7yl5ea6u
# DATA 9dTFk+5ZolodEy/ojhBnJcmnIPBr2tF9hm7JKw4rPrdsq8le83qLN3kNDG3fgAuslTPoPNCrlDIRWhrEj7Vl55Yidqvrt1Zvr+/f
# DATA ut18+7vq/34QwNak3NOHsJofQuizao9JuPNuTxOOpplY8J5BFrYF9HHcHe0BX0f4MRBXMTc8OPjVkN9nWQCslwqTIPjim5EoUshY
# DATA uGmMc5H2ud/pztNATDvQbzcItt2fO/GtyO48RJgi2wI/S2X+yIUgpi0Is6hxqSxZVWv6fARRzThrkx+S70J+3O1PTiHqORfDsNVc
# DATA hnxPQbPTm4ya4iywyIVaVwYBI+2zcLPQ3ympC9NN1nXcPMQS12yvyf8Cfz5RCwd6p5oYitb02QE+1k+wpByqVzzPbVEXKUX3TbM+
# DATA ns8g05d7X9AKby59oGsh/08apSMmQ+2RaOFyjbbpm1VDeulxbLZmO2tuC7qn7mmga0jm5gyAPr6Lso267VMJ+HX7VpU+P9Z9NfpY
# DATA R1SVYioHpak/UVSdDTg5t0s6+SjREOEUBaaCYKniPdueJOEWlppdmVFSSP0ORFOxVtvKssIhrqPea+KRNRAhV6hTNfKm+vNgdb3t
# DATA 75PSa8P63frdO3BvUM1lVRZGYgeQGlfr+7pJfgxmItgRpDPmRHSh1zRPYLg8KVaB+w4DnheH4fWtbjib8bXE/K18EwPbzLg/6PNo
# DATA vpPcN0uTKKFIbZY5qii1B2MyeK7GcHo8oPpPUHODHLgLuHPgrAUSDF/I8f5IlGg4GPVRynSubPbghGTFpRxITfVoLb+sxxhYEedq
# DATA G6LIqPfUK4ck8Rs9L2RF0NsM/G9BqtFvEYLfv2/j5OOl1eDJR9n3BuaeuyY5lKlXFgnMdrZuNTnDZ2NkR+e5mlnaCa5qI3ey0+fk
# DATA D4MogebwRJk4AgJfyA0FHM/2MPpRG4mW7pYNSNPkpwON1rrToXP11mRSPdda3RpqnyBYFiJv0Mx88/BsVe8djNNxaAKIZCaAsHs0
# DATA AMOYNRNI8CJr+pTBGcZK6mQrtTAvNBS1LGoPdojH0DhMfBbgMqmjpWOvctQzo7wI9h207By0KbNLHefS8ujJ0VE+EGrytXqyTl4Q
# DATA bqUa02/pXH1ANba05pB+IkjYH6JwZ95Q9S5jQxk3DmSFrwio9yDFX27ebucFbm78IgyOgYJWhYNIU5BZphpVxeln5wONfKwuc2iI
# DATA xhW6R9pA/bCbIGBoou7dw0k/9WJLwd2cEY8PuDftMMw6VDllBNPom4mK+/1gQcaSAYti1DSGt+YInQh9MJnEvaDewRi8XGuxfmT3
# DATA aC703QV+OCsKMgWWQFgAXBK3z4dKKP7CZ4XOhEA3RTXvx2opUqdod0o9bFojy/lFvdeC7sUr3cQq+A4KSu8BGKdYp4HhHQ6qP/s3
# DATA rVLLGpLjnAfX1KeVN26T+nDhUAwsooESGSvS6pIxYJP8Sxfz6WJelOG8yJ5M3jCmy6gNgDU4BFuyqudwAt40UBsP0pZtRRpXdG0y
# DATA eq4Nf6YsY8QQMnnOEJfo/K/B6OqJDyAzPBLfy0GhC/T4rCbeKl4A9WdVVKpqXOoGn4Cd4AwuMs4E6GjKvNE7Vh2qCSIrusbbqQW+
# DATA EjR+etIx3g5S8hXFHI4E9nfhbkPY1vef7O13Nh5vdfZ3vre5DcR1FxDje7AuYJEg83BiUnRrFXHLqerRxu4PPtzY7jzZ29yFZL2o
# DATA wWOdabevhCdVg3HpEYmEjRgfr+7xxt7epzu7D2R1+hPok5gc41TAPw3LAAnN8Azsy00sao4Fqyf0n/JO1zStXbBVHvkryASAh9Ch
# DATA iogv4NU/x4ByqwCLMq4hixKr9AnA01j2fJAOPUlDXkZgG1r5p9XSruf0RQcrtIIP1Z8tVwPT51Te3qjwvEA9YkSp3QYwVldM0Pdu
# DATA sYmxf8h6McOoRWGrk6UyZ2HhwIqsmk1hGyVRvdPuGRhq61K161pfIpPDD62+U7th6zuZulvAtcy3+lLYkLu6JOOJB3XdJyH7h3gh
# DATA pjIpf2koRX1p0YVMlVll3isoAU4lQfmRpb8/PDoaIHQf3QjuYaMTNWfAS5TE63Fj9NdnZnueclfwWPDcp3ry1UP9p4yzakaHe5EF
# DATA wajuMNyYVO07Xk/AgaPQjRyrw01lu+wdcF+ggHCIQReztiXLnM7dHmrdo7ahMImmaU0vChm0BGu3bJlOREq9h0nDP9QT3KiPMEem
# DATA v3MvtFIP7EpHLCg0k3MrZFyAdNjtn6mH6gaLwcaLg+t6Qa5TTrWFhhuB4lq3Sxlxeko8oU+XfAaKOsW25zk3T93PLlLZRVTeoFcg
# DATA kw3KwKOqaBrDv5+dF44L1rWMhj2eDVQPnh3Pjd1cckR1XyfhuZHsouUjscvgxhf1Z2cdJfT4wR3pA7V66rmJECXDPJHB8Oi4mA8m
# DATA 9udMEVYYMzl1pvelazEa8+fH6pBA1z7AnZ6oD4DNoX3hDBTWfrfuwwYdFY8XggtFZ1j6AMU8a4dBhd1GpSgvuH5A04i/bAYqhEzh
# DATA dZcXNSQGYAOlVGZMJtr3tBk7QhaL6bpFLy2ntdalNoJMGr3UFbpbeRJUgfBAh9VS5KAapmXu3oy39p1kw/omgX1Fyb+jiWK3rGNK
# DATA DEgPeaCjIzEA2Ix7Q0CeR2j+5FAJqP3RGd0BG9GGnFj915/i+DTra6/mXvy6jHkVH+X7PF7SZkMc/BD292wA529qzvl8YucjCvQA
# DATA W91YQdK25gnhmCiVbfWu66rtmSmtPOYyt5x169u+YkOKrZhhI9nR/NqBTIvtvQImqQfAZ7wdZZcsC0fYo+DeEQbHylBmcdRUITfc
# DATA +2Tj1tt395482kO/Fsqmx2EQjfy4q17Wph5a8fHgRX/4DI4nqnkSZB5TSsWqfj8dp2QOQgkY9fHi5vZsNDmspTeY9GeZy0OJIveZ
# DATA i/E0XectdL0NrE5yRlnIPKdi2q3NKUMPoYDlOv5aLGV03RnqrMn8dS8R0416pRybXqjHYH1n0Yv5lJL86JhO+nio0igswZUQCcIg
# DATA a5SHwKE29WEB7kWKC7IT/aagFfcqVakl0hxUbQCvLqtwddFAB+g5x6HnrXV1Q481glJaCBUgfb+07tBWJl4XdUeJJ6sE8heLOI/1
# DATA 5AzNBMXR7cEH+ia0yjehsq91vHk01Bx22jpqyd07IDx6e21NyA86bNxOdjNZ/39/8r+8DX6AdN80NsXInc5kR+II3aWRsssCWC95
# DATA FxFRrug+/Ed7O9sPEFK98KpCBOdqNw7z1BAZzONCUiXKl6C3IS+9hjBzCQKAzStpGNB6VRUtDodSzWbFQbnr/y3ErvrZeL79+M93
# DATA bt+9tebGf66vr99Z/7f4z99v/OfO6TiZjJUwPUd0r/4gebbozvoJ2ivuJV8MBlOMcoIDpngIgj2gX8qZ9YF6rg4kFI9GguINjzPZ
# DATA iRBOfkKAESYuUx3F8UT/GE45z+XrR4YejwYv7I/FfDgyv+ZdE+tpkz6ZONLByRRIxcrKPrgYJjqzKOiJCQcRZytd2d3Z2deaegIA
# DATA NuVWEVLRoKZkKw82P9p48nC/s/Pp9uZuh79Mb06mc/tRuvJke8urMUei1Od/ixpoaEi0bOX+zvb+7s7DzuPdHUCVdGtbHJ3elEkl
# DATA G32/Rlii2QR6vLe1v3nVWnIS2O8/3Nrc3r9yV0ZDCgl8tPFZByrofPj5/uYeOEXaQBnzEp4rERqnsLO/+RnOb5oePBkP5+2VB0Ka
# DATA s0p/3PqszcI1XUEw3NZ4MD+dzL4A+aDBHkF9yHIx0/O8QrmkWidKlhmiAZvLrRxwSs/2CvDMlrowQjbKlc0Xg94euB22zJnk85iU
# DATA bZyb2CtFuzU88Qq5VGI3gVO1lMyzcrBF2M7tlU+7wOs+PIt0TM2FXtLNj7Y+g9k5sDOxDTOBsY7tp5AfegQJZ/QjxUwPYUWfjqVQ
# DATA TNgTfZpEUwJOUN5K9dJvPH4MLXkN3ceVzVO7QbhLR+nBuf3ywu0L7Ydk//7jeEc4HpeLkdnCdsga+W6EGeEwqsyBzyXniFgmOZQ9
# DATA OAQNqBlX0etOwYe1QzI3PSxJOUyt439lQjp9S+Ed6ES3GFdTQyMbw2nHKYlZ9YYmo9+KG1ICN+vhi9EAAYXWEkwDgC+GeQc3TK+b
# DATA z93HC0zbizco/7YmwSs3Ei7W45DfrcdQj5q/8WAuXY1Sx/wKQiG1lZk8nWppwZipKqmDPwRiDDkpjxgEVo8bf7PXRfdkOELP4OH0
# DATA LgY1ps2UvAAsqOtwmhotKFcfWCdqcPup6deZfj+kHMRW2Nffq7/vvv327bezsjnS2nM8LyC2Cns51DRbjNBfNU39vlmvlZp1ckiV
# DATA bN+bJn0sdK6LXyTD4RGqB66PJtfxEEznT2UEZ9F35zR7F0kOmys5xzm7uEwN/dlkqgs6y3ykaA+5QgxhO5wjW1Utnq+A6gcds0Cc
# DATA h9947wRBHTSDx5OJFvWVFD+Zgdva6vqauvqB4fyM+3Zv5dxM34Va197JlGoZqMvoqo69++FCPZ6q++YKFXl+t7zQxYXuHPymvkWm
# DATA Vj0tnTj1HqZF1ndEkdsFw9VvSwcMtan/A5Kujw0lacZZruFU8F4U5jwgYen4aE6RRxT8jR8QBOIAHuDSaNroEhFdU4NWFcMuMa1H
# DATA UbV56lYkPvTPyS7BbGitaHdMxw1ThieqbqpOQzJ1xzld0yFa5yjtD9APJdxhTwn5O9ZxJIBEEFJQreGUmbu1Hs5qD/97hP9NmU2I
# DATA 9rPwi5KynN+tp67qp8Nxf3JagwBk/tv4am4gN+ibUateki94bzSB8An01VSjuj+YKcEcCRJI8RDNnzCzSnqzbn484FTxNC+vvfxY
# DATA NLqElBH3NfbA1faBIDBq2rYnyeQUvCbpJjMEpwAUikCfrrg0Wf21XJUr1jMEREAAimtYNqnku+4MfYT/+Gl+w55/9ePpOWjFcBLy
# DATA eV9xa9CqNR4pmX7r4db2ZmHq09jU5DjZ3qSnuDMYvXPpnLHSSeygmMuqiGN6Mn026+KRTShvEE8UWrjAk0EjdBAtQSv2PKeDkehc
# DATA ZQ0Ju1u06Wsu/hykMEnIE1IQfzNYRQeJCsLrDsvX95KjUfdZrgWje4rgSRZE9aoFHsCNb+EzFmIZlkf9e9tYyM6y8BATQcFQTDp7
# DATA SxYrha2RvovRsRdp/PhEF0o2qmbpai3yHMGf62+fUB80sZGgyCwgsisYAAsaRzd0py/zbZNyzO7gaEHB/QmX14Ep/TrenSezLnqw
# DATA 6Xt04+QLuLtOwTTRwqbIVw1jgpVA2kobuBdXY+DQHubhUd9iHULdHtYhtEZjJsHZvDVOZ6aDNBNOCRNGbctYYGgE9RmdOSdwklMk
# DATA AmeQNN95hjRVjLPE2hI6Eyoia84mmEwb8D1qiPHSWZalG281eGF6d61+br+5SINE2jozxkxU7Yhn8lb4Ftf8VpLeVAcIDoroKOd+
# DATA lF3kvreuoB6oJzfKhgg8B8Rw0euIII5BwbaIEcWrSOJ0uRViuOo5eNWhrqhxejxUnCBVz9wYdPWgMM01TUbgUamf074PXnPojVcE
# DATA nS4jXwMhrmXqn85CjeEaYoSpC/5A/VpSHmNe/zBZm6zdulU2P0/G4GyfPPno00Sso65XBvdQQzqBqjA0DOZdhrrRhagbPv+Cp429
# DATA ztbe7ubHNf2V7iuORj4sGLD/XTjG1xgnh+DZgaCFFi7+lETWnwTy9HEGDf0y1qD1W16e2aI6ajr4z/U7cGOZ1Dd5r6tOiTjEKM+m
# DATA tQ+aijRkHxysrX63fb5ef/uCD3Sdh5SVUnmYFO4WZndYjE9YzULW+jxGrJn00FH0YoOJE1GN9cvQPS/NB/BMdQQJ5B243WKq87HF
# DATA 1Flp4deQq6PCV+gxYZciDutkqxWJ1a0YUbUtDlzFvcAco0oaA6eDYedKT+o3MILCUcR9RLydwZvzDa25TOXAqm2TwZh0TMjvrsjH
# DATA jLIc7gInk+cDh4FdlZswIHHTkogSnZcWBNj7AwOY4VEW2qbBPYPewa9b2tUfmey0UMk1NSzVuppQLZWVXTxN9FnIPv7b4ZZmoHEO
# DATA YtZTXcA6ek3L+MB/bQzVf4dM7X3gaZdgtfFJWsZqhQ+DYnwIfeTE9D71jRn3qZmnng2BnzoGhMe4FGwHqgHD7K4ebax+1GjebL+V
# DATA aRNCzXJSxVvr9lf2QeazVn9VsJdL5yicnFLW6+8kTR2wsYP1tocqBfSJBAv70bUW0xa44BMFOelOCTGLqrnV1rHVdfAhwy+80199
# DATA NIeD0QSCF+YT1ZHJ/BiDH1BLIwMuFM2N2YyY1lqASXXvN2EYEfLrMI4btYMIY2uLmdHpLyWzA2NzajEW0vkEeeH4LDWsSP03E5iX
# DATA aKSTB3cp88VhMC/iUbhJo5dwd4/TcnCsDv36xhivGbczDrOz4sIhjS+QTpZJV2H1BVO1VPpwI+nRoCqv8+ZcoONDcEqaK5fukTfH
# DATA YN9UM3dxWaLERgVjzYT7eZ1dSOHAqts9SzJZJu7u2colF9Juxkrps/R298StyCyzBDYadMeLaWeK+X4Jz1O7q7rqDfVOuws4Gcoo
# DATA hJW0Vd3DfDJaqOklWIhGg219pGCa5yVM+0gzJO4RftWEaZ4fXwicFZPwHYFVbszAEz0fUNY0lhjyjLRE7ZLwLUTya9naGiOPefM8
# DATA Q2bU7cn8I/C3iTjUB6ApDAeF/P7h9vdq0I7h9UsIdDAFLGSpWTD9vJDgKChjmfBUOzN4OkBJN7OLKXtoesXCBhiegxPrdN2IGzpS
# DATA rBa2hrElsksUbOJUYubm+/ufZVm8Wb8KR4Z6sLXrzmm8EoqC9yqqBdKYUxNMl36AVApGti6fsnDlOr9k2aXXFTmvXJzYCvNxhan1
# DATA zipC29JZJZABr0POgQ0OeIQPxJPlYAOcCmdn++HnfjIc+3v7Q0hd49CnknPjw8qW5dCZHcYUy3x44Rs8tchZ4D/jSS0rl78LV1wc
# DATA hSS686vujghyXLUd4RE7gU1tJO8aBeI7KMYc2A9Fs8rN35c70YATez3ghcKrRR89itVteX60+q6FG+XN1Tsejvoz3jS8/0o5i2XJ
# DATA koOE4hh3geNzdTMWRVHvnRyPz4zaR49nxb8d3CTgHZiCHvhG8FZCQHMjGcAAGle2oiAaZ1b31USqi8GZs6x5ZF3NYDRHxZ413JyX
# DATA wSTiF3IW6Su+ah9NQEbWF/OcmXekzdnABNXib2exdQlfPFCCjI/ri1oKhtAqsAIQ0stlDACG+1sTgJNFw+0WWkBrsQ0H7pzxDcdn
# DATA yiGm6Px5k9COBjp4aP3u7XfvWHAG+CwQ931aBp2bdoezHLOK5zFwY4HozxBJdY2IM8YQxnBbMlgSVVFhJwoEFDIp47goOtjXvhLE
# DATA FQAsOfBjAcCVQRQduPmgyetucggZNzo49A54zbTwT+eIS7CkOSZbRcCkKrtCjMJ3V1OPeFOgswGJ/jX4e9aBxGd2v6Jx3jwva5YE
# DATA /ZEahtqJ7CeXJ6ur+DXlHWXgjFNKxgCmPGf74aEWnWhYyTjYlRZFJHMm2dvkK0K8dEwQtGkxtBxb3MX+oRIJfgabNU3lDGoVBdai
# DATA U6C2M4MpNe/2jjuMAipGhOpZWPOrzO8uVce1l85wuHe4XfSrzOImmPSAsOTaBxZTbq1+99ZF6ne7fNvxsPU33qK/gQUn5UoPo5Sp
# DATA 2pvkVZCqP7hV2hMoEkFsHBTGOEfVtUZ+nIbSnNHZOSSOanCoGotqT8ZDEy0UhHjrpeIO6PCsflPqwChVQWEEepGuRJRSLAs9Lako
# DATA 6bfwWQ0iHxSrymWcnO4E6aSqd1B3qAZ8HqvHY3IbQZfg50HzFqJpHaRepMZhNz9+OmZHoWR1sHg6Rqwmh5bCRqRqQEWHiLYgnwBg
# DATA 7KCXpGazmjIwLioBmoEskkeUxhKdWAjRhltNy9R38HZTIy06GwJxYtAiAfEXrDzkz23V6hXRMioE/9WFQJGRD1+wW/V0Me7NFxS0
# DATA 3TvuzvJWeu8Pf/ze+7Us9WoDE8t8kE/BDxJbVdVDHV4paGWA0N/oa+vcVME/q4bFGLQKh8J2Ev/Uczfab6WczCd6OSz4H37gLNt3
# DATA GN3y36EWgxB+4Pf/6PyuWj90eDIDmasLWbpgQO9BkhFUauhnpuIMnzOUJT/L/Ztm4TbxtgofdEviLrfT9DFSsosEfa4ZiqUuEKMc
# DATA SBb64qoHcGx65A3pocDZbMT6PeceVn+uvt1YX2+seU9uNXQY5oUEMuMZASGdtBL04GCtDdXrLosX620GF1f0Io0SodMZiMUzRM/0
# DATA Y0LQnW4rRa5T00R4cXTa0eEgiOZikpKb6aGnFkaJO9OEIXB7GZIc3Tjjv+nhvZfIkurmd+uSVIImUkfRJvoIHchqm34bprv8uQYO
# DATA 1tMK569nkjX7U1qlXyAjUvoojPldhd8c5q9nF/5dBZUAsDmaR0WG5oVF0RsXy2o4TQ11rhbUzAP3lkc47g9eJK1gjmk7HA/RjRGK
# DATA vCcXpemiOOJ0YjHcejQy0n3Bp2+B0dZZU7EpTRHcnPjpgVOjj5BI5VvcxbgVwQxcX/OcGrN4hetmyYulBlht4tDl3uIeT/agI0nq
# DATA c0AEdTNxtmtYLvFRAOtBHoW6djPYjOEXHOg6lmJ20A955naL+qGeYwCjyReuDyKskt7vuDCB1gMPuL7LSNHYhKk0v7lbwlwxjC/U
# DATA fcdWHrsFGLLjlI6adYJS4QXCB8dVC/bxgkIjjNRlGgdQWOTMIheAqTiMvYzD70IeBcJrfhZtCHCN+UZkbhF+BGcktMiEFQXzEr3e
# DATA X7kr3TGATamr+HBu44t0h1I2Mj1GHwydGUZm9taOJHQ1c4oHgNryhkT+M4jzqvkJe5m8b51MHNXONKP4C8+fRH8tfFhg9WyFy0zO
# DATA IscLzHPijMHRYRZHflFTlCFLF9JA9qaXqNuPFASVbqCgX7KF9UpZLELycIgOomgMsRRR2CwJ0UySaCvxUgBanWKr8ghBu/dshyYE
# DATA ypSuROusxSpNS48/co8CCdbd7qaPjBfCZ1kcIuwmnfhL0p3f27wVbgG5xCZ1HvIJ0lDkPSWYaI3UStjL+NS5lAnj/e+BUZvJBniW
# DATA jCfe9vL0sGS2zjXXEZ7YOiL1ZPIc0DaMipwgfsQDcPT0tQMysrwO3kNaQzAlyLyWqwkWzAZ7AH0FxptljobKxfe2fTWqrOG8wMfA
# DATA pAqeoIEbel/jxUJuGCrCKBjzUN1E/N7pXKjqhl13SI4ZHVIMwDbFmWlFXGF10XoyGGPesIwNCviDlLNujwOaQ+uiRTJvxmvL3Dmz
# DATA rFTgwyU2OXXYi55dfMS2NiPWgg18d1Nnz+wPBQpoGiocw2XiwG5vM7kYA2I7GQlzyOhtcecSh+9xnhhMc77fm9KpQND8wKPWUH/d
# DATA rVbiRrNXc9GIQa55i+eP0C6fDZXPskpQbN7SURx+bO00lcXypWumHRPAz8tfGheKIrI2/N1lFschWOHS+M5wvqbZxTCkDdqx/a+l
# DATA BX6EBR476VKFzFF6Ca+epbWFW4rd9nhnxb1/wj2rB9wKJqHKhvTXtRa4zLFPVMxjrsix74pb2HMxjOxhmu2by7eyMUHReDWiX+6z
# DATA xVF3XMgSNc+sC1ZYgZ+u6PA1P2mf4DrBTYEbCpp0DJTGWg73HjZKzibTIbI5AEtpgP4REcRq+FODCzb6MuEU+HcoxhPUynVJV+W4
# DATA g+5sMOqerTretavgXdsAQN2UfKgaLqakdJ5NuBPG13uZaxT4kGpP2GLPLAbS8EE1+M/acGozoEJ8a9pIURpQP9CAOiVJYDgNXLli
# DATA 6s8iHy5bG15BdD/A14y1XnfQ9WMKf6ImikqI9KwNisDNlk0LroIaLdugj3hZzofTiwYEoq6ESa4dko7F68mdte/elUM2gttRagBw
# DATA no4N6M3jSc7ANzkoW1RDyepROfCN2y8HfyJA+fAnTFG1ux7ah3ZuBBI/Kwkdrn3QxOjhHzMOQxbAO9iQK7XqF0nIAFT1NvT4zp3b
# DATA HHOcsOEhuT7rrfa6qgo1XK+2VVX8ukO5wbCtaPPz7mzYxdWoLY17VtuEu8rzcpG4/SnjWUdpb85UB1MisZ8EJUstHYlaqbD7mFG2
# DATA Y/cSnCJ9nebtrl/6N3GHfEA0W8owDUCbsvP1OhpYdeJyv0k7YZHNcYcUplOUvkuPk9PDVstbDifFlGzWPYT+JDhGqWHU0w7Pl+TO
# DATA 2BGnojDyOW8AzoFiigdUCR6hUHIt6WmEwYLz2El3BnwUPPqJfiC3R75g9lgTdpavpcqP1ST3CMXhcGAAjtNLXC+OlLgATRJvLDO4
# DATA Un/UNtTBvONhQL6Awfm+NlSOeCEChwk3LpxV7gm8z0SmUfis4DrpiiiAQJb4wkmRQft4MJo6Bn/HZcjaf3TvuXyRsqNG711LYxQX
# DATA 8On4GwAGBGIAhYNddr0cWk91Bq0bNLhoBZcA33Nqy2IHh5eqYJor3oOpsxXWONqm8AZzwZOKhLyVlX/v4SlKIXU06RkcB8Y1POqN
# DATA 5yNygFAvO+yyq9uHZ2no2maKmtw7ofOuKcMevPd3Nzf2tcPu7oNPd5c584IV5a62orhBI57zrW3/9+1567pBX9YFF6YMELP1zEl/
# DATA TVynxhGuoPRPpucwX53Nz2zxM3C0i0NUAOoF2CmdaYvr+DoUvqJDVXLX00o/jVqyrxDnWgz2w9FY+uCIMPS8iS0NISDOEBnvilLX
# DATA UlGsx6URzjfgQyl3qauGCR+iKVMUn4LVajHzW4tyANo7XWvtKt5q2le6zE3tyma9MuA7qWcTyldjXVwJXvnX18u4El5CI89W1e2J
# DATA dMwMtfChmHHPhrZ8MVTENvRGdSCSOvXyyzvc+v01zsJJKzpPvq/bvYQ1OQfB0Cah1cEMAXYq9a2dRX0d8OO6TX9S3X7sb9a+72Qh
# DATA Exz4nh/luhHrPh/jT8s2T/kGKtkjZRNZuhdecxKLJ7J4MiO9KGL9/q4smG83/DS34U0hpa6MxXY18sw9QfVSURTsuJYSxnFvPkLK
# DATA PMw1ON2qEuhQubgc/VgIZwIQMU2vclCl3gucxxug2/xicJbXJIeMcYzCINzIMLuq+fGquldBGiG3cRtQBj5sy3R1da9D0ew/NjvI
# DATA 7ATVaCuRpD4M8V+QUUXmqmogdre+0dfwV2Nze2dze7+emF/7m48e739uHmx+trW3X5Ymp5hU0gHwDLO0gIrcU0S58a0h6DqTCECn
# DATA iXIpKIMyAg6gjsKWLLxuUENIR08MwJ58fhAAWdHjS+LX/h4Qr1STcAEIQDbwWuLgEZWaJqh4gLWBUrb3SgrbSyCISGSmRfaziGKt
# DATA lPnUJjf18p4aB+7nw8ki70TiSaK3Lwk7gdreeCkzOahp5EAbZ7cgkoVsvMiCJWxh/KVjaHZerQigJYvxFnBF93UrQVt1rDee0dqd
# DATA Mu3vFfvQOn5BOiMRrYAHo9pHiXbTom+cUYNmLhBuPb80IznGW1Ov0VkgK0ZU1k9XtIY4R9NFDIXanZvXRFQFdoG2nkDnUE+iAWJA
# DATA 79uBPQarcdEmirEcKxwzgcgywYDBc4qMx1p95DMZRWlBzcL+aQ9Zyqljja0BzpGPF+FsfF/74tcWh3dyqvBxGSJzjzuu00FnjI5L
# DATA CgJZ9ZzNyk1j7rT+Kc1EApq5Z77p9kq9tsei6YiVZgc3zS68iKOtoXTnHHp3vtgO7pz2dkQZ7R/9ljyfBG0XnjPPYSKLNu0Vagdn
# DATA NixSsFzOuUBq3l+cTNmsmvmLTDpfo929ijAWliRfnNeRSQmkW0ZMRBA2AhnO2/ZCfguUP65exJhZEP63gaGfMRw4PnWleSUri7vl
# DATA pnyBjyK76F+J5KTpDcMQzHLDFqJ7+/YPNfwDJKbFAyy9jSxb8Aixr7rjCj6VIHZO+jrMVHelHHb43suHRkEWThI3lItp0LjvePxK
# DATA 3EYMGa0QS5mE9VeJIKJiDfzdV9kLnr4DpprWRayF+YFaSgx4G85FIwZgr13S7VVutLQIEsrVKXkOhrnt1pZ+vKrJajxHnK0KRf2y
# DATA 2hQh9zsC2ezihYdjtLEEH5Q1EOgLi6bNCTTV+e2obCzJHaaj05E9LbOgoZYIhSdKNY6Xm6JQTQd2Dq4LzeKMbOkuC4heJpFIv+RO
# DATA lJl76d4lA7fxSyFeunJUgPjEoUb2whYOye+LdwwkCooT6+z1xGRqp/DhCo1hlJtzIPmcugFE4RpiIXJKdfvghC7Qd6V62mUavOVa
# DATA vDeiyYvo0fT2bjjXk4JbSRgskr2mS6I7d4yfh6GDR4WBFChpYUvIxtZMhdYIEd8yuh3+GdMJlu9Yj/JaDKbSS3AcEdu3O0J2i6Ph
# DATA C4iOUj1epUUVsEnPJ8N+jraxm2gvnynOnytyO5vkNp/DLG8Uqi6+BXWCbvbSyo4r9w3mQ1hbHYNtVYurY2H1MJCgoiJUfWmLZAi7
# DATA uBUyspNIeIg79B4QCAnIpwaOpBbbwMwAtTbsSBe3hiuIjLdXSHPoUKNnmVBwHgzyb3COXE2e+cw8Eno9p8ceZvSSgxUnnpfSTfmk
# DATA FWbEp3OlkB1GxeIzQqFnwQguh4KxtreUADar0GTts3vlFIWysnIrtJglKCgx2osxsT2NgutKXo9HypUgU0bLW3dfp1hjOpla/VU9
# DATA sVJlwW2ShC7P2z2L4H1e9hId3csopns7WCSICI6ae6RQFxmeq3BDV+U5b+4UFRpOLE3xt8EbGexysM2iuS6Mjop2pFjxm1WwxxTQ
# DATA NboavmmCVmGD15OYsrds86KYXHT/9HaUzNQV8DZTRYUc3Jx2+/eS/xm2yjeU+3lp/uf1tVt319728j+v3Xrnzr/lf/42/ucnZda/
# DATA 8/nl8jP3QOuQR7M1H3dzSMRsfs5PRpfM21xPHi9mg8eA+FOQxnnQU6JDHk3dfGYeL5QQrg7i/Y39jYc7H3ceb+x/osUKq8y3xvPU
# DATA nI2OEjO6o8kz8vYEpz5dh042fIszDcuEw482trc+2tzbtxmJwaUYX4Gx++EGPb1LjzD6UucovnsnzGcMSWFE7Wgg39r+2Hyj3rsv
# DATA 9Id370Q6Z0o92HyM0/Duyt6+6lFne+MRutw2TBImIsIrf7TzZHd742GkwKrIYMiFUfSPVEUOpLub9ze3Hu+bAramw27vi8WUK9l5
# DATA +KCzt//kQ7BMpu9d609wk+EGev89+G8y6o6fta4Pxtfffw9SDiBqUT6Yt64jKKh6iuF473O0yXs36ed7U/0ErgjWF/m9m9P337uJ
# DATA 1UMsydaDze39rY+2NncpUKk3OZkOgcsgmJtGckMgtzvvXDz9gdoan2x+Fil7hFkA7t6hMvs739vcLix1+xaV2vxsf3N7b2tnew9t
# DATA SA3oFcYW9fIc//0h/ZM/f4b/zl/M+THKamnjBZc/HRyqozo8Ugw4vVC7vzfqqnvynppsulbaG6ZRGOc6mK0TAkf6oJFLASPLwSJZ
# DATA hWd6kz548vjh1n3YiH+0t7Pd+d7m545xJA4N6cJCct9hJgiDthm1GwqtCiFGHp7NA4cdhuaMAs56gXYVECg7AoKSBbmaxLpjGRtG
# DATA /mAgnu4OegsMTKF1ivjcBPO4tf39jYdbD3AW1T0OKSt+o6cHSZyHn+qhdths0ZmT7QXANhhlVf1afxeVGunTpxighi9KOvZke2/j
# DATA o83Oxt7e5j6S4DRz0NwloZcJ+kDSj4O6wwWVUHavaXxXDTFiYN4BZ+RtHxoNAuxjUI0bqz/QaI3mz04DD/p330bExu5sHgVygxcw
# DATA CecUHNRopBcUkzibC2i9Rhr92OtG7YOmYrU/ns7GP+4uXvx4vBj9WNGLg3XVrR+PpnP8I1OFnjYaN7IPuFeYb3QrFNOPuBcu+H1m
# DATA AibzxdHR8IXavqcDSJHDt3dLhLIrrGgEJbfTn6Cce+l95ywr7733k1tv365wBB7sPNrY2o6lIjPEDGtszCAv+hTXR60WHfZhf9xV
# DATA P/XZ7+a94VD95okqAq28zAnV3ZNnVKJCcu5zGq6GyilBGFVbQrKmu+sX+g3uEsXqpGWiOMgPJhvKWtKtk7w00izLLjvxURoNCs0A
# DATA idvxg3sDKR70Jodbl6mpoXba8WRWYV8TLIbd1v9/T/kA06Huwt25IpvwAgyqcxJ/4dnwUE1ljsoBUEq/uLO2toRl4wTtff7o4db2
# DATA 91xf3nhGhvLsCUsak4uysX1fidc7u26jtUlOLq9wyUaUULJPFDcZ9VwszTVRlkOiymx9uruFPl8FQ7Dz1hLzJjx9c3TJef3ZxM5s
# DATA 7+x31Ieb91U/Pr90R9AN4erJLCr3UNX35OHGLl53CvNRdMg6QxQFgz+w7VjaGEl7rBo2ONzmaHO87A15xNtZkGvbnuW4BrJz0v1i
# DATA YLOA2KQlCBL49ttOt+2fxccKKZptNSBr2CiOVTRlBxybQ7eHNG7oROGUoq2oQ5NiEx7Qb8/vcFboNIQTK6xr7rBD7yB1zO1q44nn
# DATA vNXUVfWmc9RvUYuB0tgOJOL+XpR7hBuJJCAxxyc0qZX0o1SPDKY3ykYtw/vcSSl16yqN77O7Qp4A3gB+NpfigyN8kCgXe8ubHc1o
# DATA JuDAaKeF2Evw+sOt7Q1FguBlzAbZEVlgsLlM5GNRstugexLBHDdhoVSiYlYWDfstiJd95MZ82ufL8q34dA31Ow+3Hm3thxlWuLdF
# DATA OVa6R/PBbOnoYplY0HPf9nk4ntS9IcjfJxDe0xkTLHkNWzVfmV/0kflpvikRrnD89z/Z2P5480GY3KUgbtkhMU1vE5uE8Y4ZXgsD
# DATA 14ww0HSDYl2rsDBAxjd0+XFfKacfRJz15g3vI7FbGuQbRTH2YL3pQe/qfC22DbgAYuWG7sRioUupQpQKYksx0bU05lorWq4oSRWl
# DATA FbmMMEVLbDt36RDogOYwkyFPiTfI/koyXol2s+XRWwX0+XIGxKXbI7T7ySPszrd4E2GndM4Cvhnl4rwmoGXTOvlaTL037Z5BGeBW
# DATA BDInVP5O7HOgyy9PGVblXk+Ujet8tLW3t7X9cXi7d7rLUG8t3W9f1WgxZ57OKOeDi/8zGxwNATQ81c2C1g9+BywOG5JAH/St0bNw
# DATA ATcNBCV+xRcI8sNPgf8t4XJaE+DMyQP1r8zLoIrPuiNMTw1tIA48d8tkj2AEKUCRIcz4bj4n/9Maf8/nMh08747SrASL2FbTACDN
# DATA OlZ1f4KvCZ0Y4+u8Yg03rZTitm9g6MDfeCw8ig5032/by9E7ndXgQ8I9ps/eQF9mXXCNgYqN7ksquuPq6r2z8bz7IqqlVnxYTePl
# DATA FdaRPkY0Y6gY655mjLHhHOGqZ1MKXix0kdEAKi5QTZJmH7NE4akYzFm4ugZWmrx3PDjpahf1nJS/uJug0IF+3/YjNt233sGqNFNa
# DATA hJqc5myuOOA+tAtGAkUFIrej3Id3qNt3bJVX7FLEYKTqx7u1asYFIgr76E22esJzPexjJB0Y9CiUwEQxIMIkBF/j/AdcK2zjACpr
# DATA uwpna/yTSlZdFouZX1ZDGmtPq2u9NsGI5WWM4qcNUkMbqHP9HDb7SffF8GRxUpTkRWZ08ZK58IRzTcZspysEPWbNTOf6GrgG1bxZ
# DATA vX13LWtn2RWIjYxZZ/xKnD1apjLkeAY1MJsAXt/W+5RC7PVGtRb0y/QQP3Bi6kd9RCmE7RZminGCpAijKRomRfY1F6pSj1A9bPSU
# DATA /AVNQZTkWDfK4xPD58bsRkmfvlhbQwW37gfvEv7pE+9sCQrR5SdI41Gen5N+/+LC6Y4W7HGUwuaFBuysqkxPVXcU4bm/+cnOwweb
# DATA ux0AlN38bN/rCc0chK3UvHl1lcIpphWhXmjzFm1FmNQ7a3fir6LU4zztHk4Wc2OTx183RQMXjSEmjxqgSwRv00qazt3N/+GJulw+
# DATA UJLqx5t7Vnx0MIdy3p0eFAV4sQFkOJpDUV42wbVOoiP7RN9Hxp7ZFbetVnKSNcHWCTfpRlppNCBuq3V7+HALjIihId9Q0DYRhEJD
# DATA kSfr6xys54qENQ1V00SN/PdK+EN2IbmQd5sgQU+d57ZVh6FXITEjtF8GvhAwYU19BKy0Lo5IHd1WNI4nVVNP/mQxmbMXcGZIQ3Bo
# DATA bID/QOBJltAlhnuWJFZTqcykrIK9Yqypy8mG64bPBkE9V8SfFydlFZZ/fwU5bndzG+iCFONie4eWD/24zLyruVBLNNf6a3oM8h/b
# DATA p3mZpUzlbRODxcE1acLhyjQR89X3tnc+3SbKqiUrt/Niv+UHuvq22XrGdHo27klFmNB1tSK6rmo6im9N/R1oLlCRBEOKKRyi+u0y
# DATA pY2MGCaRPVDaXEKb/emuHKwTRrP52f2H37iam1U/EH5ToOxm5S8NGy8k/quj0SI/dqGyyraLa4HwdMu+KsqsXaCD5uUgWtB33D54
# DATA t9dEVAH7fQzGueJGHXS1aHGKDaBoHYBV4oyP+UDtqK5a8rxVS+tA4JtppvNtZcENlvuhPjgZ9nhqZWcKdgGcvsmsOztLyPopnUOF
# DATA +yNO+ypAD4OHaQP+c0cxkuPBCza00LqY2ur+jERUwSVavOpHeYnKkddOsyvRvzDtdzw6P/Y1kwlBMfJZr+PQAXUo83mngDRYytaQ
# DATA rwIawMSX2iwwtjL2gClndgK/iBoSnAl/c6ZNAxRZatIUHePZi6tA1UmDe6TJJs3xqjQKClELMtrD4+KM9sYOMhv01B1S5BiYT+ao
# DATA n6MAUwCk5RSG3JC6FYr0hPy+6d6oZhD8PkWSywUweinzNrwu6wZGOSzJsddUIGPOClL9hQemkP/Rd98oB1RvZ8MBM50cjfUzwdsw
# DATA 47v45ecy4pGFQ+d6m1GfQHiJAnNhKalwo42BGU4jLuigyMIlfj8JPcybhR5nceFuf3czNI36ZwpyCeCwk5s0Elyg+BDIXkWl0GKl
# DATA vhxNTnVYcB6D4pAJEebD5wPNBvTvznxSYzxViOtSe6+WFU1gufsRLubreGUVWYDiWCt2YLiiJmlLasOK62bUWfH3+ijr71niwl0A
# DATA 5ur4l8VILxXsVwXGRQG47AVArBL9apa6PF5xE1rq+FbL6Uph6f7w2SAHSs1RMY38uHvr7bu14vq/CceKKMrOazhbxP53CQeMgrV9
# DATA g04Z19zlQR8I/WA4nuARdHwi5BfqZ9Zc6jFbxcWh+BzaxMBuz0s/I4ZrPl7ex0OGCZDOJSfqvgvYkHfrtqZsuYMwrw/W2KyUcfx1
# DATA JsgencZiCj5sNWx4+Ud2ZldJZ1zhO1J4mQla/4YXv5orT0FHv3VPnjc5+oD9ILKg5TzhcHgPqKsV/VWTgbxRNUGh2HQJpweWkD2S
# DATA bS5xWt3G4lGWyf4ZfQ0i3bgKG+PFLjFUHd/2GGiJJ647pkvpuxfGIGauognhXlWvuG+kN+Duxt6ZfteuaBX9YjgmrSxrtVAxi2ot
# DATA a7OD1+puE9rurmZHtY+x8Tanh3ewIhCowG8uMsQD2/Eq1kL/kyDox2gbsSBPRBtnzX0UMQxRAVbu2rkPhmBsZc4HEZtZYRu4Gt54
# DATA P9n8LBwolqsUGEIRA/tW9Wm12CwfDceJ0+HQyBYzsEXs9VhdaeexxKWMmrLnFZwWgeEMwI13OpqcAa5aTANp36q7jImedSRgzLA0
# DATA w2DYyAZefb6uE6C5iiSpC6UqAh+nTSQ/XmRJGK3iuQYPIMEk1odblv6+rHURhpoGAS+PBzPEi2RfkgKQ8Tjb+fDJ3uehz4hzq5ey
# DATA rURDKhOqIzq62AxJbcR4HsncyrHoJ/nz3mwevKXHGCatZBbX9ZtePVQ748OHkA5nvYqGLoDXcq4WVZLIqHkRv7c/DBarHAn+Mot0
# DATA 9Uw1HdUXhG6vjQZHEAU5fHY8dxltfpY3gBIrWnPipLpSDHbxIg05LB49AtcaHrIWmGAOGvcfPHzIeT4W+aCDcAcCzOdoMWYUELOl
# DATA uAqCuFQbpDu/5SD2qE6ar4pSedoO6aKN7uwZ9gi0cdy3XgdRK80vcP7oTMWDJa8X6n3bbQXQWyDyvuVUEupHYe7xfgh/dLSuV7+l
# DATA NYHX+FcnokTVLdacClAwZpU+vKAMoHWnGrcUvtHFbmGSvLXCFO6Myd4X41OrRotqDX1YAEJ7TcaCvc/3TLoCpGnm187j7Z39vSeP
# DATA H1+UrCEdDD48tR66u4LmT/FR88SaUDD9BDlIgoIln6vDATPlaK/1e7sTNXMx5T21sHgT0wzHfTM2Qb2ysb+1s026lj2RmbvyIYuc
# DATA kaWHq/D0LD1B0dFs7O882rrf0cZkxW87T7Y3vr+x9RDcyaVP0Ldy3KoeueDY0bKTYgb/DI6e3DBQTPzuFBiOzFH0qpTHjJ2C+ZyF
# DATA lbql5V7jT9Z9SFcb0lp2HMNVXXqMDNBTIYNGWxYKlbFjthKy2KvtJzJv8cxJo4B3GtmedE27RTf8depoc7n3iSEZhKWCWH1CvHQN
# DATA n8aFhQiFAF2IwiiSqcFWpnt5M0mptTyFv41QCtc5h97o9lqiEvSlpOcg9vuV52xY0KWt9wi/rxjC/eHG/e89eYxgrWUh6ZS9KRDW
# DATA 4yqACQBHgqVOkTvwPEPnK/FtYImOqgZm3VN9zS64Izi3A4vT47mNlN38w1wMIle2zepiEjRY56feQElazgbqznrHYBdoFukfuIDq
# DATA q0T6KdFIvAGdgu2gUSHUGUXu29YlMIpRoFLgS73tKNYQ7rginJJyiAz3WsuH2HG6OpAX9VAdoScEp6wd5FquRbUDXHq5eoALZll1
# DATA DQGd2FRKMnZn2VPgXJIpjMHfhrJwweGIls4iqUvMhvVoAUQNyNON5K57GpJPFFuskocnZpnUxeTLVaqGTQj+4KnwbGxDTHNB4ZUz
# DATA cKsZOIddcJF6Mp98MVAi5GTUryfjwSlDK9aZRUnkDr0OMdK2YpMsFHSdArtF046YJ1iERVHuD57DnIpv3JeVbqU0x6gP+3xvf/OR
# DATA kAH19nCaUJulJtDLwAUIp0i4NXjR9FwNRvuvrbmRPUUrKdQ48S1tAlaiJV0abLTWhog2k3VNR5ul9KweCF+SmDUjlExT4iZumfBz
# DATA 2vvN5HWO0kXm+w5p/qT3GTnLODw0PT09pRA22ISKbMV3KhRQLy4Xx8wM0Ztf3Bfqbz5CLC9xOh8QG+Ruh1QZoz5Pm5KnBqfqbzhw
# DATA zhRCmb03MINerXpR+GyndLjhAf5xIWOwzG5C3qzdeD3kwxvJrWUzaL6Q1nbtr+esnIQhJOfOKLATyURHw/EwPy6iZ44elG8QwmN2
# DATA cAib35e+cOfILE/PgiKOcyCWiFEGkSOsCkUJmo5qH12Kinybdj+PJnMSNtAr3RFUk6gaIiHFnPySytX11Pj6x2odaEFaw1PxBmeo
# DATA pHGj2uMq6jTrWSTymW5ELqOR0Yu8yHW7/4IEnXkeTamzbCtRNT9UJ2SMvnKFe1aqJLl4aP7TL65sAeQK6gXH8fXFbiJnLh1jqsUE
# DATA qy7ok5HELTl5czJ5BbMddtYTUhGHM7RiUdEsLruLwbY1Nr7cBTHJPbxEx6TpigJ9HNnPl/BhFdr1xPygRYiI/NHZgsWrINBjscJL
# DATA BC1y5VsEFzetRuOuPMA7SyUlemqqx63rvMyNY393Y3tv4/6+jVbSEOUxg7i91KBUWnh7cq8OXBGpPqvwDXdjrlxGGI18KtiOFREt
# DATA Z1nK9QYvpkqUxQhJsQ+C/O3OojMgO1084dzoSl5zXTpV1CPLLiK9xQx1WK3XkqHYTvRccydo0+F7df5tlz/ThknIVAXljT8JZleI
# DATA T2dwDdXdN/dJe95tWp4RbhY77/gGZ6alO7BU7U/z6oq6lP5TEJ2VMkGkTJckd4cjBlxCRcB19c3cG8nGKFgLiZPQA8+GzzAYzD1a
# DATA 7qcrrlE8HBfVkpVv+kve9u0ZezZw5Di9vDDrlIiLJyJqBzE3Ih6pvA3F+3iFflqx0W2lnvgHwBel48cE7hveKPkDb1cXj91uy8j1
# DATA GrtqG43IuCjfRoRR0VMfda9QHA1M9dS+qdPduJfopKBA9fA8lNCievTI4Jhx3uV2WzLxYolKNDyXGUpkAJIEYgercRW2zdzf+f7m
# DATA 7ucQUv7Rw637+2lWRrfMcJcfr3BY4UqGi0O2zgKSZU676RPmWuKPl1LL0gF/m7yRC1wzDMdN4lzMxSqhz0Z40/JUgjoKzMoSpUeU
# DATA tRG2NKs/s0LhRxrrcH79lnQP+LomLYT+UvCl75zvIKw00uwztnetfidJnw3GgxluSfWhPiee3sd4KjaNwGZ8F5cIIxf6lqwuyfNh
# DATA d0TR1vq0Om44/LA4Ds24ZMSjvi4T52x0DpcJddYdfEOxXo6aRsdYXD68i8wfhkEwZAC4XMUCt46GMwwyGUPKJC4Ryw8Gdn4sWpzl
# DATA 2FsU/0uLrigBNuDaGDZd7n0dOMh4oVvUXNXQrVj4yGvCYIcAxu+TTdCJLLlG7rY6d0lWcaCBNs9ZcJCexPwGgVGs3zJksaSqWEhY
# DATA tR45huaijjljR6We/hUo40xv6yHQXva6I4iFC1eJAyjzMQRQtsHsecyX14Xz0zoDn6m6tsWVgslgJWUWVihCdJkZwJtFDnYb0znQ
# DATA sZGMCgYEjp8XgX3EOCLWkDfHDnyGw88M55IsgzO2Mj6HuEH5WB2tdKaI5uQE40Mw5lyDA4iLmjRBlqJ6QPQ4KBy5KkObIAFexBVe
# DATA d8Kqxcwj8gKgrpkbdzQgwKCOVNZHARzQ5p4BqbNr5jjsOAY3ezasKifiYs6XMVu6qurahn8H2ms1KzHFtROCTtNt41y4NvjtSwam
# DATA UJlUIQlT9HxiKXmVbxV7RgW2IcJbhB4LUc65iawIe7XfKskiRe7/OgDq+YDVP1WMVaZT+jv/siImOUq9K5AMQtgIKIa5e0XDuSS5
# DATA ML1zA2ZcmiAKiedtSSZEEX7WvvBjPeSGuvIGqraJLqV2jPCB2DUjMoq4CrVYbK7eedLWRfYvSVk0RfAWlMPnTgNFoW8HbdelrV7t
# DATA KxPpVyI81P3PzRsn/K+wA6VbJXbPh2eM4uRMxlWmugQ0ipC7J8MeuREP++rD4dFwMENTjvjJaFK6+7Xlm8Rid4JkCk9Eda1WyMcz
# DATA q8jMByOt169V5PcevSH+z6kYGzTEGo+U4M0My2wJlolf6TfOzV33KAqtdWl4LQk+6WBs6XYExpaN7f9iABKEj+sT2P8jHLbUC8CX
# DATA YX03IVYShSlB3M8ui0o5787UnQcDwKHfN5MAL4NZGRU0kPqFHZDwRviJ6Ynv+WohuO7ccQfAEB4Wt+6cR39DogAxYKEivJRW/Nmg
# DATA MXs2mhzW0htpll3UAfmvNeqeHPa7WKzpZ4Cr61wuNISYrtbHUBkPWDEWuvOUuEs5Ea5Ns41trGtTy7bxwGiOeWxqWEGPDBYBfTrq
# DATA uOUb46KodXbYkr4ZDil13H7MDBX4/lRR3kV9fxxDhdHjXIv4iFQNPpfa8Ms6OnYcC6Z4FGSBlPIV08V+KuTIKPdBEpjyTSgqjkU8
# DATA 74rEs6LN50hfkTFZuUvPlBS7NJYipvEOL2tUsG5Uix3bWuH9LArNHn5d7IcQKV75ZvXx5vbm7oYwKH+jl6ur3j+snV/0iEplXmQF
# DATA FxVxI7JRDTFd0YNCV4ZhOpeKr0irXn3A96jwppk5l8qycnEPqTJIH+NJ0Hm8uf3ARde19o4CKfkyqp3QtBHZsDi+il4TXFOlcdr9
# DATA HSGFbLAmQajYJh9zVaR58TxHnPGawtpkCHxbPwN/WmpRD+y1rOFMj/odb12ivvx8cabGl/vp2Igl2YS/SO5ruVp6zP71weux095S
# DATA edPGa1VlYbxprCWy7vXBeO87h76cr9H3r6k2cFUG3jQ6Vw9v0gocl7FOh8vZIUulAkJPB6wNNYRKhH3u5h9V8uIMXaWe4d+Njdmz
# DATA BUz2Y3xTE7DSrXSLGHhyuBj3FRtPFPnrjhIgsppd5EgYJ4t5gvMGmi/IwAB9zhsmETLUDIjmnS43VktXVyUyG2guW4+NIqHoC5I2
# DATA S8sIJBY1CV01M0bNWvodzd7qjNw+q/WHJSBgLz2aMBIm5mrjlLcGc3SFz3jbVO6gJs+rYhNpPowQbPwd/gNf5rhhsmh6cXjdgI4H
# DATA 558OcKgUQGcL/Iw7Hrjt4Esn+6Z1CFBvYuzFL6PFUP2bleSlljkeNsXT2nlVY/mThepMnojdiUQxOpV1s/fNVoBeePs0mCdH5HQn
# DATA oO7MVr1wEvhNVJka2vmXz7Ods2rz5U8Of9+1U9hPFmN1N4OZhC0DVS9yRVUL5sSxmUTnRBtP8Ic1XsgtUDYr09lQHQkBzUxNV8Fm
# DATA zgLWsbbM0BVBDgk6cJ5iCWYq+Ddc+sP+KLkY7rktQCLI5+o6Pws6tK5IvjmuJr0NKONsSheRIMCc1PZK3M7qVAFpA+DiivhEnQ6q
# DATA ujodWI1Oh/0UoGtKvp3XkOeoCfuD39//gDvhPtJaysb07E23sab+d/fOHfxX/c/599b6+u07t9/Rz+j5+vo777z9B8natzEBC0Cp
# DATA UM3/wX+f//Mzxp1fJzXX9eZ6/TqKLNebB+fXh/3rzesoIM4VnVFH7nr9OubWUI9f/u2rn7z6i5e/fPVnL3/x8lev/uzVT1/95OWX
# DATA yctfJi9/p/767as/Vc/Uk5dfw18vv3r5W/WxEJygiv9Tvf6Xl/+oCv+k4Kt6ov79C9XCb179tSry8tfwSjWqiqoqfwWtqf/7lXr6
# DATA 61c/U934qfr3b9SHVKMq/ttXf6Ve/vzlLxuqeVSFXW+eX9eZX1Qn3rvWnyDgBKbqeP/p0/F78EcyUpJa6+nT64Ox+s/77x0Puv33
# DATA 3zsZzLuYVykfzOElauHwPb6Bww+Pnw8HpwDApP7Umjh4fDrsz49bfSWd9gar+KOubQ6ruRIaB611W9fxfD5dBT7xHD69T7Ws7kG2
# DATA teH8bPXxZDTsnXkNsDC3ms96ydM0H4yOnqb3Eppy/+H8bDTwng1PnjlP0CmveS+Z/H/sveuSI8d1Lvoq5ZAldosABijcu2eGe3iT
# DATA uE1SNIcSwyHyRwEoNEoDoMAqoHug8URQkm2dHXIc7fCJOIrjiLMd+8f5T8niNjclURH2C3S/gp/krG+tzKyswqXRPd09t5RINlCo
# DATA ysrLylxfrsz8vt5PqPnVT1Nyfri5F6RhmfJiXQL9S1ngWnZ1tXYsIyjk/553HKULRs/zsBfHDzwW2SG0fDTC3GZEDmkUjwcpu9T5
# DATA iBB2QO7VSycA4DIpgU62h7g6XSf3NvHCIMVCyDyGc6149+eLwZKfjZNBNAXBk+KsJWAIaD4B9STnmk397geImQMmDbFPxftb768X
# DATA UTj3juMxQcjbt+Sm27wzKAnHKEbUl5JRdof4fitIyV7SW7heSY+P8BtjU9w7oeRv0cVXH07G/FY7JW6ldBSG83XpoQkq/TS94GO8
# DATA oqgfk6YAWf/KLT/BHZgghMnd27fkRvrAPQHdBCKFbCIcTMLj9lDBqVNnGVOSnKcH0czOzbfgBnHTffoBraPs4PatQHob3mo938ME
# DATA JVecbBERyeRbhdKYBseEdaKgPA56Ui3vAX/R5egoUMaHN2xI7wfHYYJ+zGlZd6VkP1GYmvvuzwJ0YE9dL94OEzT3fgh7PImTB9w2
# DATA fOstyo+qVBRYIOYAj+r6ua0EpbKqmGFVCU/IyFS7+9EooCacAVubo3Nk4vSZMN+0QsnX7t6e0W2hh2epeyy9UXBMH+JjRImhVzji
# DATA DgABSv4ZrcFwFZYaVzx6lqbfvPGOED31tjm62DJeoOnwsA546a5Lb53dvT2IjrN8y9CQFi2jt5jPCx0m3xSvE1jVr+mFNH8Gs6+q
# DATA 6EIqWIiMpwPq1bn0dmm0W5RX2LnU9ppqVxek0v27P0i8WUQZW8yokmhoGS6oUuJ4jOr2Ud1vBOP+ghc+h+OYZxFhIDvJPR7tvUES
# DATA nGDEwQ5C1DC1lzEObxCH0pSDcA5eRJqJEAZeoG9RxrHCzBQ5TJnUjwnqRwimS61fxP5MeW/B4O7eHtKUAJY4y/cosi67KhA9ltkG
# DATA 0s0Uryg9uvGubvtcVjL5NDxzj0f27wST2SFw/3HQXyJD3r//m3eh/Eur6VzfwqCE/qR8OTn97LXO2ztvf563F7O8hJO/Yh9/ORd/
# DATA vod/jhz8Ffv3ndz7xbz7jTh3sUi7+MahPzs9iAf8830njfRxGmoPek+7TQkL0hvZu2v/aRcZuCbIihkP1VFLKjuZFYdnVBOpKuhH
# DATA CTtfDgQWKoKrhyGNdsEph+XGYZCwaMCEnDZZ1rjEDpgKEU3CgddbROM5SoDxMZUiU05/mOIRRls6f7oEeEPm0fsaD6RFQCBwIJ6O
# DATA lxXvnbnGcH2ok8Pjo+LIbXHEOlse11AgGMDDcJiSs4hGKTMsQF9PU2ZM8u6H4QPvM7IVbAvTixSjcDzjmBcy6QXDIVoJgCQYhvOl
# DATA KeHfxIsk89GqaIR0Ui9ZTA3U7GFbVZhUvLeUpBGqFOVYzIBWgDO1FcLGU8YwdAPEGmKAJBoeUtwTjJfzqM/ohsoWJnPsFTiiIgTY
# DATA x6E30SGt/ijsP+DQKS8Rcfg0l5n//Pz/SVVZES3m/UVpP55ROownrTareG+g/T1e32duDSrYEiVXaeEJZPUYrwgn1FJDnShHbqmv
# DATA BxGNReOwxDgQeikAylK30yzn1Cfm3Nj0DN1hasTjIwjKsGZ334xPpgLzUJGyh61PFoO9cYWsiZ3KLSlAOGWVejlGuH4ohj6KU2la
# DATA 7F5MGOI/CMNZ1qmDfh/YfxyjM/T7fP0ICUXgYgTFE1cmeQ+kk1a892O+b8GtRreHCTcZ6tL0KCQ6Q4ZHoR4kyHzew2gTzaUIlLTd
# DATA XajGFmTcbOaqt+peGT4ksIginlBipiqGPHnJNeQ7lGOzASoFjQj2/Q1kgPFwkIVaKIn0CdZBgCxWvNcx+MgeBjRJAr8Y0tiizJXe
# DATA g5Ni/JuYlEL7l57m7OZsdprh7AiTbwzsXwbrXwHUz4MmwvvffdSLHxJ8+SmEcnpspWW68hgPPSLEE4/H5V5Ic+EoTg7SCSU9eox0
# DATA H02ChKzhoHqIlZKjBKGfg+Mg2SuXZ8EsTPYP+/GYHpFLhMv2DzF+HdTas4e3apVW05NfkNb+Ifaz05B/Uj5JgtlBjyzwQZnKNngc
# DATA PJJkoil1kGh+CBWB8gKbVAnrheV4OKQCHVR8P5w8Dg5GSOcR3zOA6gh3kjIZf//BlPrugT97+FiMpBRNZ4t5SfaBlfAEfM0jzqJ6
# DATA l76zIn8fDaKU3PCSfuZXD8fhw0PyFkfTMm8dPOiHELc+/An1zmi4LKv+pS/T/JRAC/zqQaMxe3g4E3BwQDVBY6ZXq9Tw91Ba4KA2
# DATA e+ilNKUZeFb9rVQ0Bo/pPF/TVF59WbVmEgyiRap+li8lyoG0R/lE8tRqVg9pKpVSOrOYVboPC9V4gAmMqpOK6WK6drIrj6xs0jA1
# DATA TWXn1Yo5qKR+zAgVu8bTcHAHi9efPlopKBffTkBMTCVxQC0DrzJ4FM+CPs0GDyrNpi6NmgOScQwJIKRlwoMRPJB6NH+RjaJwTUyk
# DATA cFEbTPHexYS6xTJ/9RF1bVjMQb3QqHwX2b78rG2Zmuax5IPG670f8xSJ3Tj1yk/3rYtoyvjT/RUb5pn0Qa1a/XbO6FpkdBusC6/f
# DATA 370fZ6YLy620LcPVxlbXhSjkv2RdlPyr7PrUNQ9VVvmzGHF5dRChbldORwl9Oag+ziVHWP3TRzpz1cemQqxaqHWqlDYZW/TT8ICR
# DATA E7mpxzw/Mv37KIkGh0c0DFXqXLJcN6lW5e4KF8k8s2kw4GTaSKXY/+1UG5TqEPoO1P6PtraRLl2t4jd1qlKBlK/wiLz4IzvhdrVq
# DATA Hql6lQY98nhUK4380qhemqkhvDyPZ/T4qCajn7wO8yvAZEmoBH1o+LvJbM+vNPDqUqvSPD4pNSv4sk8jerWhcqrqZP9wTEiITAJh
# DATA V2RAfqUhgTU8SuVKtd6kRw8nwUNVhlqrPzpUmerF1D8nVNA6Z9rfLXM1GU5LdcqazxWPrNU652SN8uI3UZ35d/Ob6/Jmeomnap1S
# DATA rBcTzD/JPeMxKlgXrdXujx5Hk6NSenxkrIY11w6t/qoMJFjM48cyJy7xfgXx6KqrQJiu5lfJkEuYMO3hSa/stTCmm4yIk7JTOtdW
# DATA i46Lw+Xk++cnYThlS65VmgVTrlWbZlgx1bbOch9XOHohddmWumxIXfqrdalrza+SQaz1QzSXyBeIxwVGD/iPdDxfuVb++5jDIefW
# DATA QrGfbnq7F4jnUlH9O4DAnxahx4FBKoeFbvm4gmjQI9A08I3D6GE4OPxpmWMwVO5DdMpyDa18CG0PqmlU9IYh2gwLKCenLC7oEVLB
# DATA k48rBGliPTiWRZ2whbbLj3r0H7P3DWPvYjJND2rDxKN/N41v3EE5fa9CyIFew2XlIVbDmqxJG03qCHL3MDpaJKEBktnVfsDRUCud
# DATA SsdPsv6JUlU6/Fo1lTjfFjqF52vSRysK8BeqplnNzJrvXm/T6mEekPJZ2Lkz2ZVKw/fK8Ne0c8kv8mgwzN9FVYeWe7RDWybhjGaF
# DATA e/US2Tk1yl61RC1Lw0aWo8eVfpAMHlmexfI6LXb1RStMF8kQh8XPwRfb4ai815sdYPZf7o+i8WC1mHxLBeHzUmWyoEnpIxsg8BVK
# DATA CL/bxtOVOjzB9n4bDXTX9qn18LlJg2yD/q3Tvy1Aq0I7sX3mGoBjdvnusgGoGweDRAqjoZT5YDofSZ3s+dN9T5dlU0v4q6jtccXE
# DATA TYu2TsMAFQuDhLnFU2hAKtA4frhWeH18QIqIVVpOrt1B3+arnu382lVcp/JE811slCpTjTh6eMn1EpbPeVxBbMGgPf867RJv4sWc
# DATA VYiofUtF4NsFeqC/tgdyWrKp8FFusBK4Z4/znrK5LTagSsb+o7FuRmn1hboMRycjPpaJ0eqAJmU8iuocHVBR5ktTRvaEFdn+nsPY
# DATA laZGzar7+TKs6FjkGqTdsEtXPcRdZV7AUW/J4pjj6NEOcKMwR6GRg+ZNUT98ZFdJcT6mu6PuHuJ3K9IoNL08skCUyXp1Bzchz3oB
# DATA phs0H9zBSHK24ZlvPr4B0612CNun5Mdrr7obQMvn0ptZjln9lJJznx49KsQNqIMER8XoiEDbLbZpGsiXSWSSt5lOa3VSuaFr9oIC
# DATA ttU9acW3FnBBcQgXQKCS9GRSiEcOatY8q9bgkVK6QlbRxeDNIEhHYb6CfzyKBoNw+mmuA/2FCBEG0/lj6m6PTBzsIUN3e26E+UH2
# DATA vsY5Xd+uys6mjl0IuwXT5QnC0I+xNiKtPAwm0Xh58AZBrJj8cumTV96NenoP/XvxNP7kldKE/nC6+T5PdTkgPxyNU6ua/N3tUcVS
# DATA HhWiUsWgVQGv63d6udktd2E1iTqvux7mvSPn2FcTnyzFuu3u14HOHQBg0eQ7WS6t3mfZQBP+Vd2QC2vwTGW3+CSN2Fm0ujAT3WAO
# DATA lVk0HpeT+OR8lK0w9TycmVbXw2gj+wmDuOn/DTVAzxHC4/SKveAx/6QbjobIcTBLCZWoD/YE2rZAdszzUWk+kGkZ18UBcpPzozsZ
# DATA 43wb1npcoRyEj3gklwH8oHarXGPfaMWILNAgmCFezGeLOZ9sKFaWzKl4t38ZyzZr0CyOuQXzOHmk3e46LCsWrQc6Y9CP/8skHETB
# DATA ngXRWjSs7T/aGHSwIw31FsZeFVXI9xaFSVa9ExuLnMbAdFeqybYZnp9unH8WOmUdM1e7KvPzSRN0afJYzXOjC4ExDVY358d++fop
# DATA ZB2LDfkZ4o7VsgIYNk/L/aGOMTYtlKIfvGvPpWzz9AvwWcPYVbto1NkuuA5LGuVuzA+HZST0wl69mzVObkLhS5hOTTXz7mH30u9c
# DATA XB5E1sx/eCAnUzLlnvGSZlpOwsGiHw7Kk5ibRb5S71i3JsaJf7f03QPZ9EEfgiH6TTCNJlnIKPPzh7woEq35RWdDTvnovijdsKQX
# DATA o4oBD8HH3JoKflghX1mps0YFRgFqbtij+ekDM9so3vT4cW7FUO/awg5B+uM9nIynvPaJfXkHt26dnJxUTuqVODm65Ver1Vtqgxc2
# DATA EL0eP8SNVa/qtRr0Dy/7wuI92QBI3/miJwNZ9j3h52o+Pg/JBfGeqXq1Pmh0sfHx7m2mPeHdQu/VWl6tO6r7x53v+43jWnVE/+18
# DATA v9b6ae7hoT+sD+vyMLKYXxVNyUOGT17IDk3kaTLPJYjHan8b35htxiLD7S3xC++by3bXqc1P5qq96HyQ7egxewDCAa+FL80GPKtK
# DATA ulWv0Wh69W7D85vVcb3qe7VOvVyvtr1ao56vmEFr0Aurq7Xarnv1Tv1HtXZr7Pu1crfp+TV6vNo5pr/vIulm1c8nFQ6HNa5jni48
# DATA 4PJ/q9FsVpthdrFsmr6+8lKk2qkdN/zapFr2aw28stztcmZURryaWMUl3+D7Vc9v1I5rfn1cq9W8ZudHfrfz0/ca9a5Xr5H5+J1x
# DATA rdouN9o/8ludfPE6/W4YBCtJtptUK91Rza9Oyq0q/XOMjw26XG90RrUaXW426Z9j+ljIea/VqzaG63Le2GipavsiGeoBTig+UpHg
# DATA A2Xhhzy/P1Cd5VBPbQ++1Wq2enVcMNEneoT/d2gAzeoV/+BbYS1shu1DFWM7+Faz22q3m4eCMA6+1Rv2O308wWFn+nnQqvuDQ1ne
# DATA P/jklfvhURx6P3yHpgsfBSPCnqV7vH0spaGwnIZJhGf1kLbT7RieKthtSZApG9IPBE16fj7o3BEgYG433kjNb74XUp+OgpIkXVia
# DATA OywGwgDOSu1K4/ik1JZAGCesdsrtMr3fGt+imWo+xWKg3IZ5qmFWH9Ax9LyfyN01y6FKgZx8A/xPP8JOokcXWB7I1gIkAliARRK0
# DATA ql4M3HgI0RY3YuSjAtWNYDZX2tJK0c4Ddyqyt2JjDBuuE6k8Xu3rP0FX/+QV7N6jQSLqz3kn+ZQ3QHp/CeIy785dswWy8tkiTJb3
# DATA eV9AnOyl+9a95uZ7SRIsK8Mknuytf+7eeEyPWs+qvXx/FS5B8qifQQ+vYDsg5Zbnlt6r3ievHNgZnIQTnPIWgbP3gtkeJ2pUyZk4
# DATA +UG4LHnDYDyGce97j0AcQP+VBISQn/eU3ZdMQPv6HarqPStTr4LrbP/Q6Bezjgu9dDEee695e5KLyihI8bJ9uqSuUFJy5cDKwIGH
# DATA o5/CacC0/ofeYxx57o8oV+oNF0kRjz+2S82H86XYSpT2kX48lcf1D4eqLnLlTzeUvyT5hpVMj6LhUgtkmWrBFps1ZRnikPhqJoPl
# DATA HibP+6YpQlDh/uXeJ698SyK/n7xCSYO0KBxDDLaCu9XpDLoR3w4LSY7ik41pChi9cJrTxWQvGuxnpXl/MemFyR6n+QnoBenXiq7N
# DATA 3KMDtYl0T2jhkLjwYtCbPnkFX29Rd46mh/qYi5xxeSXL/SJB9n/44bsV2XH5Az4eQt/BAue9Di6+HyOdT0veIyT8GI0hjwZ2R5Kn
# DATA 3xqHzLvxySsBV0NQwe4/cN8kY3zT+UVvohzjUn8c9R9Qn8LW04+iSRgv5nt7++jjyFQSHhOoyDJF6UBhnvCrqgrJCtY3dCtgNoGX
# DATA 2/UUT7GheW84RcHRNniACfUmIAx565gy/a7ibKE00kVvElFDlrzwmJvtLj3GHytgn6G/b8rGrD3V1JwQTcdpKvQj6IRE8+XePqU/
# DATA xQ2PVVb/Etn7sRy4CI7DTymTFXrwraA/2lObP/lFYwLNaSCkdjy6UIbwFfn58afqjX8hI2CU8t89voHeqJ/78ae6laj+sTseDKD7
# DATA kr5cXzJnJt9fIa8yXgzCVGUjGxDpV3qf2SQ3v6dJ9NHC1tY3ZO0+d9q9JXhBzTN548c7XyPDvC/FoQFGPuO80eNDndW97PE1bcP2
# DATA gvfp4lxFVenPO1QHFUDuIlBNU9u9Y+QCKsV3vLW3H3g/rlT486C07g7TUISAUxST88HDq1UYyXSuijC6Zc+YajX70Bezgd5MntvA
# DATA r+r9dbXtff0e90N5RtLiLe2p2s6OM6EEKI7DCvfwx/Jv3rzNglfexuOHmYHzLaluNvrJVIp5eHMTysPUhiYVNCISWcEAn7yybief
# DATA nS3+XTLGHyUD3AySfGYP8rseieXbOhPlkze2jSoIkrHxWvhlW7YPVF4+ARXohLCHWJvJwibL2VCfOgPKevRXwnfTI5oMAvp4DOM9
# DATA 8166WLAy3Vs22NWhOVCx3rJgNpndKNvR9QO4ajw0f1MjudxAXp/mVgzG+Bb9vTjcS9d8RzhRTfVzJTMTMqf8mtSi97d/S7mGQdD4
# DATA NdmjP/G78UmYvEGVt2eqmDpCyiRu+pW5pwkloeBs1zgxQfdVDz2rQ6BS80ZHF2zTYPJGkADRdXvQzOcms0Quy773ne94ezprd+7o
# DATA nCBTnJAxAVNvd+6oosB+cYss69Gb/4KzIN2NP+5LWV59VRpKgR2sHOrq5y8Z3MG3fbkjS1bqA6NjNfNIivFI2hA3mETkt311T8F9
# DATA SFpspZzDMGXHQS2vW3RNZ+R+hL5oGQWKY9pxawfOPUQvQh6VmVIl60T28xaHGxXi2Nu/c5cx4yevvG0OhaGbvLoH2PfJK9L1qPzf
# DATA le88B+TuPo/fxra6PX//VRT4339X+YT+N31Tz5LjeM6hVi+YezWasbwqCfBhM0qAHlr/HgJPt/K3Zu+q8bv+4zfWgzpDOzzXn0jn
# DATA lhlgdiDTHcx2B7PPO5jtDmS/0Aeyvdx2Y3UO+pk+qG0iZ/xz7gTg2Dq+fX/GrHvwbNEAsib69HZ2O28r5nNyz9Z57uflVON5xC12
# DATA oJTzLxHnu7dppC12Q71IhmyYlYqOrHdZK3hyIRjzt/xB9eLilXTpfozKlTctp32dDRXHvvuDlbUvhqmEBwoH/61n+AuXgytgdpeb
# DATA 9oDaHXww1F7AQ8l8iU3F5vmZ8Aako4BPxGqL8tSGC5oW8nHkRY/8moeoroc5CKX5GeeDdylFcVLxfjALp3zOd8hn9+khdZifjdWj
# DATA tEawOrJJT7YhsOAT7qY3Q6uBEpoq3oAdmXe8Qoxb8wjweWLONqEFAtlHOJdmaHj+CsecYXA43c3KEN4HCxPu9aa4zOxH8o6IflrM
# DATA ABvSigcsxT+mDKniIYI81GMGQGqq2xBcjpkCYLhICEUsVtkQXszDtiYFh94cejsPveUtzPHrOH6di8K2jQDxunh37mMLm0UHgdcg
# DATA tgniPMPA8/Q43ra5S+zu82y6uhyS4/UPxh9YFFFbcvQ1bmwMQoJjOSagK1lFAfcm+7clJqo74JTXo9BIkpp5zgxX2RWOivH2j0qT
# DATA NxFpLmwqPm+IwsVJwPuNmmozSTjj3UcVGdlvcR4LWZUohDEHfNsho/opk09zwWSzXmldYTYlMkI/6ygNX7gtgVaVKX2PyZR56HbM
# DATA A36WOR9vvls78Ku3b8UKFRbvaap7mlvuqVXVTfQhu+uWZCsrisLqujbVKhg9mHWDuU15RLCBn2AgkUzovbwnWJVTrYbCe2nTzC7J
# DATA yBMd84tm5KfnUgO3JAnMn1RtyTqtnUp2Se9QM1fuWoAzwITMGgBsaioGjdLtF1QqEL8YQPkeOUManwU06qi11f/hY8Mp93wGisbR
# DATA RongyIp3bzDw+EysggWpdp8ZhvTexRqKYvXERMB42gXo1yXQy6BUgDiNOHgjdmHQ22aL8Zh/XGAZlpx6lGjw/8M0FOYdIbER3p+o
# DATA F1EVC1W9JpHSNo8F25SzQLAEwIKhNEYizGuiFNNCKtJUBj/NcsV4fQwCfWuUgw/shcyXyZXGA7w0CbfGi4+abQfogLMDzucB5wJA
# DATA csjZIeftcPgZYKz8iN7GnSMVzrxgoHpDBpsLnI1wLobnjRkRH4RzatDpkVDb5akXRVssHsJvxYoCMmNKFD7EIkguxGexXVFaQW1Z
# DATA vD2qM/+cJnLWnZ1yXJeQmSGpBILBPiXwLQaSXSbDjodDbP8CTR+PBak3ik/oZ49aSNwl13XFU+AClJaUu2P4XYwz8ZAHBq5zi75S
# DATA YlZcnLzTmwcczbyXwF2NjaczJbKL9i4H5YI+YRwQaZ7QiJWVDJ63zFMG2RDNkqnBOOXtYkA6KOIRYbFUj2oDarwRjWbcSlxMOeVD
# DATA KUyZVBxhRIJORzJ3EhCj42XxhFDjXLELBkAFDzzNFLKlnG8GSx6JtxcUbSihSrSxLuN9FX8chiEVaxANmdqPZncAaiA4xB5G7EMg
# DATA s5rLFgzWUaZf0BXxC0NA7yOW8/FYpxAJMrJibVoEBskUdUEMoustlmLUyznsGZtEtxTywzBdU0CBFTkTXiVUNaZOKJXjlidghYeR
# DATA jdEF2esk4ToQiyYtaRwJpbhgEOHsnTg6wamKTJKs90PwvwyoEgkXMvZD8YHzFgQm+IkHEnHVIWUWO4N1T+Sdgif1VFpTnQ6jZMKL
# DATA I+vmtlyoj6huZD4Ord8ZjpESTDJs69SDDHrOFr9TiV/L/VQfbI4EBdT0PEgFC/Po5L2nyT1pdGWxB4bSSvLbxJCp8zxgeIypAQFf
# DATA aulgMY8wbAQJ83RNFPMks5/KgAJ9KQkbE0LAdTWl2Fjav5rGJ2Kf6CXURTBGgrBVF/jNmNOfY18lalv6IhVohlACD43s2wSXWHEF
# DATA dH5qZWxpiMZGpCvh6UJCzU3VRxiJKkxKSE2OA9LYkRGsMMjmhmGeIkyXRTZZM5+waWUtnC+Y+QVE+48fl4yGzvwIIr/J0lbQ+f/O
# DATA fnH6+9NvTv/X6ZdKI+fL0z/R/784+7V3+q/QtKEfPqd/f70qnfM/6Iev6KavcD+L3/zp7FenX3r05bdGROdrSlQu81cI7fz87Fcl
# DATA 7+zv6Dl6BrdBPecbetMfWMbnH+gH0dT5w+lXZ7/Umfkz3fJ7EeqB2I7T0nkOZjMYlHF8iQacHv2Z50izj8KY0kmivoZgFe+th7Ox
# DATA +Ocxj4ihjA3pKJrRaDG2ohF6cMQq4izMYgbZXCgej5V/opdqmt+tojpYTlTpqZ7ipHXy8xs9gty0sM66lrk+eZ3MdMytgHTZ5eID
# DATA Y+GbNne/K9/Zo1+xwg77NeXWY7W5Fc7UCezs2GxXL7GDtfeQ0Scap5SFGBn8ovYQkEnDMAdMR+RPuB6Zbj+dY6Za2K2spTmRhDmU
# DATA Es1X9HXON7/NAc01PetpyeycXwyns+OQwHUgAS24c0kA8JIEN2/M+V+L79/J9V/U89+M4xfzXK2HTIPn2etd1yHGY9UAS/HkX72m
# DATA vKtCHvS6yUytJKrGozpL8FIlfBNK1aSqbkqeosD2ktFyPppwKnLAhCtoVwke1WTZQiQNxGOWl1lgpRYs6XPU9lzFZ+WY3DA4juEV
# DATA lNaMzjFeIOIm7E7pQY0Y1Lm6wwwviGIRYj+AESfBdG6HxfrxzGnsOI0dp7FznRo7u3qVnaY5u6LkG4b8l0H8VwH4ndqOU9txajtO
# DATA bcep7Ti1Hae249R2nNqOU9txajtObcep7Ti1Hae249R2nNqOU9txajtObcep7Ti1Hae249R2nNqOU9txajtObedZUtvxm8Fl1Xba
# DATA w+aw/xyp7ayuPe+kucO1q2oPuzI9flerlWNIazYKtd5odfK6OWHYGSphIxxupOz1OdF6i2lA+pyqL8kwVUat0cqL+NSpwtdII7Ub
# DATA XsOvelC3qTW741qn6vmtgmpPq9ZsdnqrSjmNuteodX9U6zZGjc6x7zcntXbNq/6oVq2PGu3jei2fhb4/aPR6awrR7FSzQtT8rilE
# DATA PZ+A3/UHzVXFHqpYr9H2R6oWLfUc88CKek7rEuo5bLGWeg4Zf049p9noBJdRz2kOwmEtU89p+a1ae2DUc/qd3nDQzdRzWq1mrXP9
# DATA 6jnKxstsxsYv1EVBR7vb3E3rAlV19iOl7vFJqcNIKrfG1OyPDndW2im+TQW47dCWQAx1F44WXI3cjp3iqtyOmmh2DFhFGx/yTo5R
# DATA MIhPDqoeohtVT7dkTqCH+/XqK3TY3UDztqyf5Gq9cFNurUzceUEM53DDfoBVb6VUktZFamXddkvKaqhRrk13lMwyGiZ/54dS1Zix
# DATA WcUn19rnYMRc5dmNqQqjJy9AIU5lx6nsOJUdp7LjVHacyo5T2XEqO05lx6nsOJUdp7LzcqnsREPBb1j3gMU/sr+J7dxRHlM5Lvmt
# DATA xLa4f/jYkul5JPWGyrjDyeDUkUnmVXoC8jufvPLq6juUUR9qh6Jesnpjdos6oEF3Mc49VCJB7+MYl/R8hvLjJZ/O0W8tZqni/Y06
# DATA A28dSuODZ2hrMiiThbK+gX54bZvHv6KqMJjZFJUXpyrzh/OszDQ6fvLKu9bJO1MMGi5VCWSiWzjn446guyPoOx9Bzx8Ic2fR3Vn0
# DATA 1VODG/k2n4Uz6gUbz/UWm5yGI39MQAtjTjO2FEV8Gw3CIM1Jt/CJaDBbQrmIPU1Kw5mcE9ZMKryVrnBadtcz6FwE5meEL2dyPkUJ
# DATA Sq9CCHUmfHw9pl1E/tYcBlW7rFb56xV2hQnyJ8UGr4jD9Y8Zn7m5wtttQf8Zcjome1FqVfVmlncDiJkaXT7nOd6tO8zwaT+1wtAO
# DATA RInDnRjQ5D4md91E6K6GVE7re+rz5rvleD2z3PGnzXfymKtoZvvh5vtk3Oby86ctpPJy0FTTuQsOtdnc4WK2cLnnLAHxc5vWNfsF
# DATA 0Xoe6vQ8QD7pOi/WWYFsk8P6ZhQQVM2Wlyy4Nv7zN//dlKOYcav+Z0xRijFnHMwy/lW1lMh70pIFKBKA0WKmYpiCCZ65qMFWGpEV
# DATA sihTMJuRTTK/Lg3M6H00iZ3O5fg/+Fjn4D/SPLTMVc2LH5pk9oSMWx0WVzEvu2dmJ59118gOVpvAGS6ropia0Ucv6QLHgtlS6F5L
# DATA CKDI2nqhJsoM9aIN9Pf/c3MDaaOX5nkHzUCGnOoG+ugkpj6a0MDm6VN+qYIgNCYtpohEkkuaVbx3yMsD5EziYyGkoDIw4QCIDY5C
# DATA HlbRQLJ/WLVTqNktVGs9eauYEtxYu5hh4aLN8o//Y3OzqCFGWkXoQPtxQpMR03OmaiIsl3ma02NOV+ZVlk/eLEDHGgh0EAbfIY3h
# DATA 8YlqojyOZGp2hsU5P2hdjuYA0U/eSnaJbqyhsnH5wiPcrze3lB7jpak+DpKJx7u7siHuBNdEHGdwDC5sapkjahhev8BYF4q7nw6E
# DATA SiNk9ljwTIdTiOBIC6jZQC9k5Y5oLpwc2B1r/8yqE0/ePlkxbqx1nsQD/d//ursHegNONkzEJVg84BPG1ZSv5IFC2tylgjGzlwfe
# DATA ZEH+Zxwk2Cc3A30yKtr7kYBH5WAIIkHDQLoNWvzJWyKX3eehq/zTrl3lfjycez2YfYDWyYY1+PgeVdEEXDbgjOmT58HkgBmhg8FP
# DATA AuzPURaforESxuPRJBrjvAFqCiwVhNQ/W0TCVgMWRCZWkQbUjNBX0FVyxbhUA+VBoEQ0bRBorkh1330/1rFHzSnEsw8VE4wTUWWE
# DATA g455ENcNq4h/nkQ76OUgd3Hi3C6UdolQmoucvSSRs4vqdT8T7I65/ZfbZbtlzk2OdI6tmoQojziotVG5+xllgXyOSNPO44a29z1e
# DATA h4r3ai+5ci3vtTSimxS9V0uubjPs2BJ8wSSo4tUMJTYHk0oSOxI2yJPYBC6yIJNS7VMB4QlEuQ3NX9bQJW+RinwpaAEpGeyMkCKk
# DATA RS7sNVaj+LnZJjM+zUtxgb+PSNf0CKKBIjAuvD2GCtxiFtTCN4oz68DQiQJWZ6SiNpOoxzETQqxzaS3Me4C+PWzEBd/mcc4eZDOb
# DATA VBZvVwUn6jTr8MJdqGsLNVx5mcCjnYSDjw4+7gwfbVtz67BuHfYJUeNGkHo967Dvie6nzRSdKR4+HaWKm1AJ570/MC8+Nphb5lQ/
# DATA ZfLa6taV9cJsISlbHtu0tmgvb9irNZvuLwTaC0sJm57KhX9zMe1NTxTDlMUw66bnitGzYlRw48pprhV4kxVyCnMaRAO2B1loeu22
# DATA pq9UzaLuhX657DkVLXF1zlQrnRcXwXHIXOvv2YjK07r3NKjbmEpCZvrVO6iI86aCyTLXgZ5fCXEsNM1ZCXWGkT5VSDUe228JZ9qf
# DATA yIyTIXioZ1JGRJL6j1mtWjBUoNToGTz3ph5IMLbY7tlTBCE8ATCQXT31MZC4jD2y7jiQ0DLvK6ecgLgbCzTqiVvxasNl88b1QePM
# DATA 1rK9hdDx1GMUtXShhc/XAH9xULIlDshUSPEkpw3435WI3zenf6J//3j6FWT4vvLwjWX5voHW359Ov4Qo36o64P88/TMr/v1O3f3V
# DATA 6dceCwX+9vQPZ//n6e9Pvzj7OT37B5Xo10pC8OuzX+Aa/fbN2ecefYEioQgBQpkQeZDnIFjIuoF/dmKAzwPqz43dw/CEsANPomcB
# DATA qGuVCABG9ckQ9BE9UHZpGRAa+LAqe0/J6sY91jxQw3NPD1p6zF7M+DXoQpwegYy+xE/C+WK2VQLwHqguvMEixWYX6s9OADCH9/Uo
# DATA cdP6f6vNcn3qf4ywWGEluzVnb0U981vhMpxFIaENff9b6oIHliFIaMfJFcsAMnsYS0Iv5uz/1Rkt6mJOCXDXJrx6KUAaa7AITn1+
# DATA Gg0x6LAYPIs4Y7tcEj8Eh07IZ5cFygOwwgppcOvPsYVhwdT/8mOqNp/ovSfa0CSkSkicNW4wjYuOpiuygLub5Wass9LxnpY44O6F
# DATA cSKBDiFcHULQ0oCXAgYvRxDwxkDBNWCCnSDBhRHBzQICMdFidRgY8Mz0quuQBLRKrZa/NmRRi4tx+OLB0jtKgsEiUKJ/abb6ABrD
# DATA /BobSw3mFyWWsukTS/PHHHrCWhvTIqazsA/Pb6DYTuKAxq8zMzcVOJV9dFSBQ8iXsQGW42EZxsnjLNlQxQOLLY7PBoIcEKNjBTyV
# DATA B6WthuLPErqU8lqqam0F32SRkDPLN5rqq3jvhxCQkwuyae/+AjAkiRdHI28xpWaayxl2fnHqZASdjKCTEbxGGcGd3dBOk6SLAuob
# DATA nSNcZopwlTMEpyroVAWdqqBTFXSqgk5V0KkKOlVBpyroVAWdqqBTFXSqgk5V0KkKOlVBpyroVAWdqqBTFXSqgk5V0KkKOlVBpyro
# DATA VAWdqqBTFXxmVAXDdjgY1i6pKljr+GEjeI5UBYsr0DtpCubF87oNSzyvXTXiee18vQ76YWMwXKO+1/Jt9b1Gpr7X6m6s26xhJrVq
# DATA x/Nrba9Wa3idttdtlmtN36s1atRedNVve51OQZav3ep2ep11sny5LPM+zNX80gstycNa2+S3mReYrIatfnvN877vZ8/Xq5lkYme3
# DATA 5+vySlVfTT+rr92ebzSt/Net+t7x/c2OJfnYqLcv+v5ay27vWpb/+o75t+1F2pYfb+z2eKttF98We9yx+uURVfxW96Lvz9dedYfX
# DATA X0QkUjqJFomUscwSiey3g0G7lheJNI8YkUi/Wu81uzmRSL/XaLeamUhkvzqoDoZGJLLRb3U6jUwkclgbtDrDaxeJnGI8L6cPltk6
# DATA hxyhPA6vYN3Bt0IdGnMxfjCv1YgwB33kZTSbwbR+zR4WVeF2MhVwF+XxvZWKfadGObspVuYyqhc9lC6itKC+R1XJo11rrdKyVA09
# DATA u1rUbZ7e1ZKvGz1rxT75XKC1IOi4ZYeC2o8g5Sin9MMkPADp5WaVRlMPpUJxt0C/YiOXtrYXB1NMkwkeXDETgU/+LjXFKTgVSKcC
# DATA 6VQgnQqkU4F0KpBOBdKpQDoVSKcC6VQgnQrkS6YCuSriOAmO7gDq0aiOM2ZU5FvyVZ9kQSUoycX3bEYB9KpX6WmyhbexIXKvtv/q
# DATA J6/8x28qrHh4by3PAD+zJ+kHMzlsgDdSMvsmHR/p/PsXks4b6PF8fGkSTBfDgHn65VSXnEek7jyTo284VBWI5EL4kG7kw58EB1Jy
# DATA bTmFxNwZHXf63p2+P+f0/ZojXO4svjuL/yRn8TfycV7rGX1hRIz5IHJ23FvcymuGn/Pp08fcBFeneDvQqJosDPmArEKde5PJvlJJ
# DATA 1D10ygGQjNBPJ2GGNXPBMFq2m3kmyUk0lXWvqmKd5FUgxTeJ/Tb862Y9ReOUbVO5aL6tREzW7Wsm935zXeZ9K+udXMarlebmrBt/
# DATA b2ddX1R2tDcIj5KQpurnlMBKy5TAvmZK0Fpb/XW79mv+lsrfyNCpewksWgaI55Wd0/K4rIdIdybSm/UR9xzsw7xpvr7L0KsiHFnv
# DATA LbNObt/AJPtCny/NHaZzGUrkSZFnNCaRpcE395Yi5ZgblzTvAPNX6NRoHCEQqAAi5nszgQ2DCHM/fgwcwkypcRIsxfFIc7LvTzWx
# DATA xtEiII8zD0OmBlfEFp/RAEfwC0frFSnImhztQOD54h1YL3hFh6wdsj4HWRdAk0PVDlXnUPVmbaVnifkq3wsCU1+G/OqH0N8zbEdY
# DATA xc64jphPBiHxkuFvEunicBKlM6ag8T4y6ioM3pk3J0Rk7iRkZdaSp/dswCuFMyzjJ/QI7KeIqPMKjitkV+Y+cv1vR4r6aBQn0U9j
# DATA Q3mjGPwDLw2G0NcJEwJFTMFkWiWdxRlDOlMUMWmUmkWEQbpkzzuKJyFIeXg2QbivJDoZQsWDe8lbk2ONACF4sEqptrCKoNjAsVVh
# DATA w5Qhh20Goc77uyDmyQ+A2DqhWHugB5kNiAYTLaYBAxuyq4r3ejSNYUP0jJbZ1UBgGj6cM5DkJRVUkBpH4xRhKzXCKggkJjDhl1lC
# DATA oevAxNqy/ZUtjDCOj3QJP8SJZmk3MavcnC3CgizYP6KMrMjoLgiF13ip2PJ5xE8fiKVlfkNvihT615T5X4egaudCaEZSFj1luTCP
# DATA z4JBbhvVO0+3FeoDofOSXhEuFWUWPPVswkOYlFFYwYR+tpe1BwcAM3AazA1hWOaPqC7IYKmMMuFUfEpUZdjlOsb+EjZlHKFJbINe
# DATA poiNc24eUgJzAofRAGqwFe/NmLsk3J9hJgMJnAKMQwx+iZWbFQUkRlbn8r6avPQC1dgLi0HfrKcYTVJzRZzEUi5okn01Ocs/zz/m
# DATA p156cSo3raryFEiNZ9lYxooFYrmZqL2i2X+i99WM8sQ4WCrp8DxUSWkkvNp3+uxCWa5nEE1k/LnaN2Cb4t33te9AmWbhtB+Nr/Yt
# DATA vIf7Ld2D9BKaPYJe7fuaImAxDM2eIep4jCWn1Nvy77q1GF+bBu2LN79ySrRuarU7ZbCbSL3wE6mLSs8+WxTCZk/vdWiYFiv7yhVM
# DATA 1zAdn69fOs4pKAgHMIch87zCW+R1ny0e5eeRQnRHuQUvt7Fcg/CMblXqxUw2KiuT42zaW/KOwNCczWkwC/MCTICx1crMQ/s0Bbb5
# DATA Y4W1FZOmdF6YlWbRhEIkQeNvIdDNWS2hl+PwfCJp2OQkmGkhh53aYE2LfpCEHFHPsWGnYZpqrcKXCLplCle94EGY5OSt/uX0S6hO
# DATA nX1++ielQfV7lrn64uz/YLmq/+2d/T1kpk5/uypu9c9Qq2JBKuhYfX72j97p785+dfrn0y/PfkmJflXyTv+Nbvkjff85vnun35jU
# DATA oJq1WfDq59C1ov86TavnQcmWbBjPI9hABsYU2AHLPYuLILQVsScYIDQBunI1OGFOJiGNKQcteFwaKmGegVyKMcbJ/lrRyKORI+VI
# DATA 11YJq9exgRb9JMRg4QSsbAAqg8BNq1cVW+T6tKtACT0ovHetZBWbmLnxTTa46xGrIq83U5t+YaXYJBwPgiXvIyT7eBA6warz2u3K
# DATA dapeRzfgFpiFCc6KMmM9juMNWWBbTl96hN3BZaJWQawteHq9H2T5R0k4iEJEo6FRQGNqmCDalS2nqHExmhIcWkgNe5NFKuOZwLCl
# DATA qHr3o1m4omK1i6VuxjOFrve01Kt2KYTTrXIo4NIoQMtUXcL5vxSRpxty/Ffu93dy+7t6/Zty+mKM+dIbJ/+0Ost1qE/li+iNwvEM
# DATA 6ISABySYTeayAiej5Xw0wYqsFP1AXC2I3nHCZc4fIC2NapHVURowoWb0DgH84Jj8ZKqrIxFqM956gDXZZMFcipT/SWR0gbZrT6nd
# DATA EYgwhViiDvlMlzhizv0GZy4hDgsQsDwR+4JUIEQZ/X+Qgxe8D1BvolBSQPwSJlCA1BT9gz0VwHl6jXwxj0EP1WelLicw5QSmnMDU
# DATA 9QlMnedHdprL7A51bxC1Xwa0Xw1md0pSTknKKUk5JSmnJOWUpJySlFOSckpSTknKKUk5JSmnJOWUpJySlFOSckpSTknKKUk5JSmn
# DATA JOWUpJySlFOSckpSTknKKUk5JalnRkmqVW+0/PYllaSGw2Fz0H+OlKTyK8876UjZleK3vHq781m5Ua51Ol6t2Sj7VZ/+1rwa/dPo
# DATA evQ1X0P9sNOrN1f1oLptz4fqU92rVTuTcs2nfxrqa0EIiiq52u+tE4KqdSVhKn9EjltLH9Ut6aV6s2U1vdJBElGivHBV2AjCZriS
# DATA 0Ua75vkdKnbTq9X9Sb1TrjWa6ttKPsNeb7g2n/VV+6o2vUazOWpVa+/VGr7X6NRGTc0XZ2lgNRt+uC7JVYttNSin9dqPuo1J1fOb
# DATA Zfqn1pn49Bpqlg4+l/0OfVn9ofDSTqdV9/tbXnoRqSPpIVrqSDqbJXXUq7Zr/iAvdTTk/9lSR/Q1GFZzUkfD2mDYq2VSR+0eVVVg
# DATA pI4GQb/ZbWZSR51Gs1prXrvUEe8wKTP0sLWEVGbzs88aPKEn/6Vubk8GbE0jmRlsE/lhz5W9eQf1oVwQrmWCcLL0tipQZKW9GpBn
# DATA Dyvb5uih8MGu4kQaafjFBLwL+Ostj2133htFiKwWtGOBnkDozeUpNG4brdpWTZuvn83FcUpCTknIKQk5JSGnJOSUhJySkFMSckpC
# DATA TknIKQk5JaGXXkloqHSE+OgVFbh0cmf4Xbk0Wg5k9RBiPwRuSqn5KQ0YUfLVpbm6DGlEVpe1+tDbSJcVhIavUg0dsT7Qx5RDuXiS
# DATA FyJSv9+n5PnndO3P70xBigSwQO/j+5Zr7/songdjOd/Hd70XzEcVjhvsDV89eTV9dalutnWGspMs7qi0OyqdPyptnWtyB6bdgenN
# DATA VH7PwEFqnEkdZmYeLL0Av+fozefMfCL2jBYwFOGwmxJ+Bm3eeByfbD/rO4ke8vHjWRLHQ33+GDzjpqOS/8VWlEUSpk/AbU4eMVmi
# DATA KHOqEpRPH7e856WLGQbVcKB6dJQa5SNCNkrYKCGHB+sEnd44mmMRJ6bJQ8pM2CJk0k8Wk94huGGiKZ/HTs2h6iGCvcd8fvdjhHBz
# DATA DCYJc7oLg3baj2N+or+YgWZbzjVvY9B+AxgiWco+Oo9dVFa0IUjWwQKIJLlVp2E4SPVwJuVN54nAZWrHUTwe8FlX5JwKS3NgpgNH
# DATA qwzx2xFlebxkonBTbabthFmHadJxKl2zonMZMJEbx3MUnS714pOxF4zTmA8Gb6UIf5vMm7uOHNumt4aJ1XhM2NxjtMnVpW+OUn2K
# DATA /gS2iOGZyX3GON+LcbziMaN6NpL3sSElBD16NOaTuTgbn1a8N5itmW3X0wI1MAfKPFJFaYMBNgJxWuYYomL1D+bnkbpzzXGeT8iR
# DATA GF5BbEfF+XcPR2nwMuo6wYRfR46OW0dRwvcXc2lcbKuZqdPAwhNvznvjyjhSKlwwi5+Cpp7FcVLDaP5A0pP4CqdI0HBsV0lkznMH
# DATA yeRyvOavCxE1qo46/4WJzdEJr5rZ/ENUPhpviOC0jE7XQGieaVsK4RGagoGol/ERXAOnuWFmZFAzVX0Pwyx83jVQnN/jYd9gJcUm
# DATA cXNM4C/OQe4sETejcDOK/IyiaFJuWuGmFTtPHzZOP65vWnEfVZHJ4Uh29JTimecGvAmJUgmk0WWOfHl7R+fJYuoHzIBlLmTqHNXL
# DATA CJJWN8t6ZqE9uuX7+ou39+3zMms/aDKcu5ipeHbW5bnRtLLc3VVBleONrFAynu+QS3V7JvGqvucg1UrW7Mqs5xVSt2RNgp70cy4q
# DATA uUMm9YMml+ZChmsr7fMy6m/L6EYhVJm/wltZPe35VUOVrhalebIjw1n6No0t1Du8IzMXL3mtzrc9Y7fehCB16tUb6p4TxKdplk8T
# DATA 6fAowUDJT2nJLEy/RTeLb+ThiL8qHjaZmRqR04jZaqO+GerwxvChrJnoKQOWwTCpR1oFKjOm57LGMk1gm4pWmTwtqxCY9GfTEsmd
# DATA On0Qaha0HVROXxzs7dR3HPbeHs13QPuFBNoXVdl5ykSovAM42yC7CkBtERomHQx0BNvwhUoRNqvQPFX61OeCVpD/e8WaRgWi16tW
# DATA NFqhyl2rZ7QDea21jzqjsMW3EMSVcTAsGQUdRlmLdKQAVsFOsVNcWlbtFr89qt99O4mwboNdihxFpEvQqI8eAsNw9F/Oc7HaYZSH
# DATA OzSBxCwwXLfsolg1hchU+EnVQQbewqUgTx7A0LTUiqga1GKya+f7PtaskHPCd4WcC+2uWVSh3PH6hekTwjGql2WUBimOk2F7trVa
# DATA xPSpvPSEs4hbMoxuv2Nu+VjbNGb1X87vfawEqQU6PX0O8+SoQX5hj5dMxmbVj/KoxCexAoFFsM0ZpZetq9eXhrvTUg4i4NaHDo+l
# DATA HfRPp1+e/uH0m7OfnX4F0Z/T35/9ikV9oB70M9bw+Zx+g7rQr1fFg1YePv3T2a8gN/Sz0z+ffX76xenv6MdfsgbR1yWPPn15+nWZ
# DATA nvgKSXt8zzd0D71DpIU2iglR6njLF/QGutEJCj37iPqH4C/jdWIeTZRa2LIkC4K4JAOt2p2ahEfQX9Z0zrLwr+zVOPeESZtzKtM0
# DATA Gm/VEHpjFAirgUUZ7nSELHSthoSbVhJa1y7XpybEGwJG8czc+LG6sF5TaBhlw/Tb0dxEgq9YTUhEjRkvSKzIUvR52XWEdmmxK1cT
# DATA uueJ8DqEwMvzRS80LS8R/Ah7aCee7ASveO/FZAFTI4RIjXgMvndQemCNgDk8AMsCtdklwOexbPpIED6csB6jBOsYfIlYI0hii+JB
# DATA 201yM4hZ08+elnTQ9iI40SDn6S/i6bVO0CUd/MsROrsp534tvn0n134xz379jl3McrUGso2uN9dbrkMoKCsZSLQogXQ1z3NE3LBZ
# DATA U2/+0/ldmLLzISeWE9ENCAWYiH9nfRMsgbHaitoSym+ZBFMqXWrKLaU1yYvM0GRGQ9h0vpNsEPDVHAf5UQ+U0jCh0S5z+pEs9+uF
# DATA LSTDZHIsYmQUgJJQqspIIi9FULlkefoYMj/xUKSL8SIyRO/+HMWOOOIRDT3qVQ9EDeWEBgrsGUQf5A0GCepOB0SdepBTD3LqQdeo
# DATA HrSbT9lR1Px8zHvD4P0y2P1JobvTDnLaQU47yGkHOe0gpx3ktIOcdpDTDnLaQU47yGkHOe0gpx3ktIOcdpDTDnLaQU47yGkHOe0g
# DATA px3ktIOcdpDTDnLaQU47yGkHPTPaQWF1WB36l9QOqnXq/Wb1OdIOWl133kk/6MgUmXcR5rVmBs1wMKxu0pq5e7sfJcD/IuzjS0GU
# DATA sE+bSRqY3qBWUwpDudtb1cY5t1s6P5S2R/d49Fu51qW/Vfq32/w+XR/XulW61vL8WoOutcrtbtlv+KNG9z0fgkXtzqjdmNTqzXKj
# DATA OWqty0nD35RxJWB06yhnQA2/hszQGyblmlc9FomeLdUYDnvd1nqJpOqKeVKem3511GpU30OpG93mcaM6aVQb5UaVPhUliLpBu9da
# DATA l7R/cTUgsXmtBiTdx1IDomL02/W8GlCtXe80urYakF9tdJqDnBqQ32nWW0GmBtQbDhqDgVEDatbbvU6YqQENh/1hp3/dakAKlKwP
# DATA fOiyFrCW8kTYuFbejkI8uhluJ7u3KPxjJkrrJkU6jIa5bqlRabD+j8/6P6vrUa18pjS4sYZpwS5cEKrxICkfYWoMPYvqIDwqWWvv
# DATA 9mfP784elr5VrzbbrR6H/fZLm1PqXjApneV0FvYvqkqkMS+ihyuQylqR27w4rpbCJSZcTumHSXgwCJIHm7WHshou2VnfjDkKsFds
# DATA iLGTUxJySkJOScgpCTklIack5JSEnJKQUxJySkJOScgpCb20SkJK6ecj61hXdp47f46rKMMjukFyypvqSKsLYUcAuhHUefqTCov5
# DATA vBFPmAB95ZA3H2/DUpKwVQU4qBJP1fE1TUibPygmfVQmcvqkhTvj7M44547auKPO7qjzJY86byQfvJ4j0G9HzHXBZ2k5BFk8PauP
# DATA Qj9rdBs3wcetnAtMh+xVUYajlHv9yXkUzeZZM2BlVwxJc2ctN3fTJmmu1ap5mubmFqprdn6gdFGjF1+4LVjWsCjLPRnBtX7odsyD
# DATA qU0h3eLlng9p7FPyQmwnt2/FiiRwzRMtri7yLd4tb56ED5gr8tzHmvwiGwZMAGiYPjn/7C0pzQ5E1W9p+4TJejDZ55el+r0wSBcg
# DATA jcbB2n6QZATV9+dCyUcjSRzP5QY51gxan+AIZM+IR52Qz6p4P2TnNg6PyWgwAGJQnai0uRsrcZo4McRDSUxwsuJ9yAsAAo3kAeZb
# DATA VMR+5E6WaGhqiGieo6+GmFbu2L6cI/WSBc5448h1gAP24HA0/hz8gYTYyGa58VOanS3SWSj8h8yYHUwXQzjiBHMpSRC6SINoOMSV
# DATA RY/51CP4aUqMZXfWYT1FQkBFmO9McP2inPN19NYOvlrw1eHVlwKvXpTb+ilT9vC6drYAu53b+h55IwaNDCAZx6YZFQXrKKRbOK5v
# DATA muznueC7uA5a61W7vnJq67WcTpelt84W/TUcE0ShsE8IZVG2uYzUmuHPkiCNCGryUhC9ruK9LrxBNEsSspowmAKifAwSIaF7SeHc
# DATA WGZUFBzZ3ACjCHVFmviZMFxMmIdA3QN6g1YMuZjh/EATsRhWJxMOf7kYT3I148CQA0OFMdVF81w0Lz92bkRRT5nQkPWAIVwcj8fC
# DATA s18U7Fb9JEgzCr+K97bodDNKWkfPl+PymyVxPxxAjVuo6OLks0UosZwn0ee+FxlRZ6PGOycPqjUBJ9FcpKbFk3rM5cI5WHAnPwoW
# DATA R+Q1PyQ3rNUCS5yAwBJZ7lHyDhgwguEQQTEOlWQhT+On35nC389Fv3ah1CLCSS8cgARtEPYS8siiiswulEkAsUNpq5S1eP+MnlHk
# DATA gAMyBcRBmVNQQYNUowswxyFek0iwVJFPEwYYjMNekFS8d4GfkE0yUqrcQAmBDQIMMJBE6I2FeG3ExHjriAz5Y2qxFkpINoXq9WfU
# DATA 8NEQPG+TEGt/UX+rGPmIWa3ZeKZzRHA4imyK/DFEOeLh0Dsil6WLKPskvfGCKrUfgLGR7Rjy6sFJsJTAlM6nasNUh3W4+tgPUDIq
# DATA 51QvqTBwI77ELNyHitYQVJgJnyxQhmvMOSesMYf9sN6I16MMhBujzqrU7GnEt4AmnPXBM6JqEE6ZnkUwJqbCR1AmYfqnaEw/l3Qc
# DATA iguQie30gyRZMnPjPaqzgON2KiFRmBfxOK3jcxwwJV9WSe+HEZdK4sSK/RIhuaM4HljhdnlrTB2NvOFQ+lq+CS8n9o2+vGTWRxpj
# DATA Xruw2DfydtVi34LLI+ngir8wmkI4Phxcg+j369C8V3ShauvINWh8f1xgIb2WN7G497voGjLGkF+TbTmpKOZc7dv4FNDHRiURK0Sz
# DATA IEq8B4gWB6ulu05F8RdjqmOJy8RBMjhCbN2Wl/l/lYzMNyzqAnWYL73Tr07/9ezzs1+t6sn8C933+9PfiuQL38XKL1CF+eb0j/Tx
# DATA C9aS+arkGX2Zr07/cPoF5Gq+wk9l/dRXHn39QidFt9ELf372CyUuQ/k4+3uPNWZ+C20aqNA4UZnnQKZxqjW7VmJxszCGBLTy3HMh
# DATA mH5Dz9ck7nHE27bh5JRoGHP3Mr1wptxlHB9lT7vCxXSwVWXmHt+SvdlpzORmc2ZkuGmVmdV2uT6NGS6guet7IBKnuh4Pi/cNwP1s
# DATA BL2w33eeBMurlJahPpASxk6EwJxmGkBjPBNDQzhxme1NdeWqMmYQGkQE4/nEnkAdgq94CiT30UOP7cL7kLcHSNj2CPsj120qF+1D
# DATA cLRrpm+02TScM6c59n6QD09XNGS2Wd5mnLLSh56Wfsy27Dv1GOfSn8ilazmZS3nylyMme3Ne/Bqc+E4+fEcXft0eXGyxWOxs2+RT
# DATA 7DHXISlTLGimLGM4J7KcU22GgZKYQfiN6QYQ6ZpSk6ayWotiGP0McauQnjiOEpaLQWNpWRkqeZDiIo6MG0VhrIaKY72AiMwSaItj
# DATA u5LikWwzwzSBPvbGEnE7SkI+DyDVrre6qdg6eX9QIfD3c/VIDuH/uUoSCzPkZUbCxInFOLEYJxZzjWIx5/iM3SThz0W2NwrPL6VT
# DATA /UTg3OnDOH0Ypw/j9GGcPozTh3H6ME4fxunDOH0Ypw/j9GGcPozTh3H6ME4fxunDOH0Ypw/j9GGcPozTh3H6ME4fxunDOH0Ypw/j
# DATA 9GGeGX2YVrvRa1QvqQ8zHA79wfA50ocprjnvpA5jV0u96tWa7VG9XT/2u43v0/d8jfTa7XZjsFqdTd+rdapUoe1jv9H6Pn3PP0e2
# DATA 2ekpXRZuS2krabil6LD4OV6JRjffxo1GISO9sNsuJuj79csmOKh2/XZrJcGOf7U5rDdqV5vDhpjO1eXQbhRqyyuoQ6tRLpjghla2
# DATA GuVKcmg3ypXk0G6UK8mh3Sh1SfzqesoFEzy/p1xJDu1GuZIc2o1yJTnMNUqzcbU95YIJnt9TriSHuUa5ihzmGuUqctj0rb7czbdy
# DATA rV5IUV1IVO0XnX8rrBekuFrdRtBYK5a2TnSs2axbomOSfmIkwSyQolNd0U/zm0+WQLPTtRJodi+eQK4I3dYTFmG3BC6iZyYYTeuZ
# DATA Cdyz9MyCRqtRD/N6ZkP+n61nRl+74TCnZxZ2BkFvkOmZtXutVrNl9MwGrX4t6GR6Zp1+I/CvXc9MRT3UhgYzE5JgPGFJDlBY0Qu9
# DATA SG3mZx1eqVyz6J9Puahj9r2QQGwUlCQnhb0oa5KzA5G8yJNPXa37np8NM31Zv0tO306T46Nwt6Wi5i6L01aqxVVnO2aibSQfdvZl
# DATA Ir+yelirW4vE6t6an4/CaHPlPZajYBCf8EIMVtyqnrY5q267HLDgWbGZzW3YT6cnsaq2q5s10Ow6PSeiYdVWwSZ5suw7ITQnhOaE
# DATA 0JwQmhNCc0JoTgjNCaE5ITQnhOaE0JwQ2ssthPZIWXdEDXdHSZnhMxW6xEVSF3F0DxUhtwvr5h0a2Mhm9mBa0Z3qYXSbnziMXn11
# DATA /xEu8m2H0XDvJJoSuiIctpzN49cA4j+EKMbkR5zO/iPdg2Z3WGiNhUD2Gn630W21/W7rFmdp/7v8R2WhdwcY8Ic0e6/7MvDW9g8H
# DATA 8SN5R/EVe739w8dMm7nX+3H107t36F37h0L5hgvf5qRfrR0+DgmsKy44Ky+i/8YJ7ql87NPdin10tiCvp4a9x5I9GMcd9fNP4mi6
# DATA x6MV1SD04dAZXlU/ygLt3l5Q6lFzBK/2SoQeMySvSjuO7mxEs+MIDTOObIO8I92D2o3eJGWjmSNeyxhfZgQ4QI5+P8NWgulgbxzt
# DATA H0od5X/nVWmauKuh+G6tup+/AS5Y5ecN3FuR09NkbI+1ZJ05+umYVRyzyiqzijkM7NhVHLvKBdlVNpJiXwPryoeg49IMIOOY+T6Y
# DATA s8sQrzxdIq+bUKdjKEBXJRLkxUMuzDmydOqhbERS33NssiuKdDVLkK5ly9HVtojRMXyB6eMD5h9oioIYnbonE6PTD61oxLUkqYcC
# DATA kTZrybFPegvR9fPurAkbMCHQ825kht2PTsIxDaLn3OtX1b1TgsCFe3eXrmPzRi/nFn1uVev+Sms0iD9KCT2EA0O1Z+h1CGQZWhyB
# DATA 70WqHVaS2422h0lsvDReJNDyHYqcCvi3BTWCwyHTp5OoBYHEqaLxoSIuPXXo3pDF0DtX2GJG9bs2/w+VqU4NM9aNwojMrk1ro65q
# DATA gfFOanMvAmNI5ksc6HSgcxV0ZujCoU6HOtNz8eRT4/q7z1JDnEkOcUNyFOZvQKcRJJtE/SS2KPAWjFAV/11AvWvah7rFKvedcYpZ
# DATA j1LOUIuUMJVcP55MwqQfaR/IyDUJsdKCjQs7c/9xyWZ370u0qrdEzCzELhO4USOgJNq/5Eyxl2IN/5Y677YKUVV4FpbInxQ4VZhD
# DATA /5gBIHOFDz5DOi3kdFT+ZLlBCAd15tdiTxPzhU6Q+pxHntYdZqC0n1oBdgiaoi9Aa0rui7bhQA3O32QAt+mufgzFDeoux3zzG9nX
# DATA zc+wEeHuD/BhC7oUx6wRnoRQbUgCJ7EF3uVaGHs+pEOro52ZpAMNSka7gyPWsrqj6tKui4IcEO+GMf1cgsFsTcmCb/f/8/P/q2VK
# DATA Ucy2qlkFxRRVJRlIMl8KGCN8x54JmjwaSbITomlfGbhrwPNF795gAGo8elq0gProbGT9PFFk/WRor+BBhn/iHVkRRSsmA5vSWyre
# DATA 68E0UwWcDmRSKj+9DUUYvKReJSdrVIL0sZNL1WvBei5RvY3N1ZuzRall4GXB8FSQeTDW9XyP9WTIScxKUmt6Ys21FmATwDyahLYo
# DATA 22y84NkzzS8XguhZAUlF9L170QR1NSS0lo4gVsXQG5dqPr7O4pQhesV7C+KLeM0gSvuLFA3EKcmi5FXUsulvF63fzXWreq6uVYz4
# DATA NPTO8UHX6ZvY2xN49f/4TR1aSQOqEyweTKFnfgL5ILKtBdUdtYVM8VOvRg3aRdBC1l/6Ic1BKt4HNGTT1PueGLaYLxSgWCeJzyt6
# DATA CG8ceq/bd+AMoYRLeCatNnlVvO/T15ANmdr/ygz50lW8fYTIVfPH5GhpkkFJJLqODZwdUscvC59TpgUG7kCyLxjTTOpQVnxSGQvk
# DATA bhgp4jSBkh7HhFAefB/cpTgZmDJvaWASCaZalKokL6PfsIQieeNKP4qE8hR6ZMdRTD1EPRzIyPNsDB6tCw0ef72IeOVTO2/dCFLB
# DATA ZL/k42DYbICMgTQwkukQqt1Lx9GM6pM7B48tEDrj6U2P+U11RBAMqvDqwsTKQ5N3FM6l6bgKsZCYxpMQF44WIQ8ceDqaykSFxqX5
# DATA lQwf1+/83mC/BE2kyJi2GRYlrDE/iWVAlqrFaJyKhKYQJYdRQt7tBKloO2Ya28gw/NJ0HV0/UT2fsCCzOuOdNDThtCKN1sdqckdp
# DATA 44lJjIVcnjtgpGDZCRlegFmLlZuHK7JsbMMVc0Uq6y51MLXAq4mExX8LVLTgK3W3EXc8aZTKeVpPL0LIJZttuZCLC7msUVBwUZYX
# DATA P8qyMYDyTCkq5I4KrHrKsa214I2jOY44MxMKS2JCxVJ5Ew7BZA/yeRKu2KctwfAsc5Wfp59kHfyQVUk++nL3Ng2kxf6mj77njtd1
# DATA 5CyfdS5fLgRjGQ6LchIrR9Kl//ZjWIe8bTnt66wolscs7maT2XN7rBHmsJ7jL1wetRIz8u/eZ0xuTAQiyMF0aVatvh+fQA55qWzn
# DATA NY8vLBCdIlT1mvcG3R/SYAowBBCSIeHXMAmLJmxw0/REZg9zbLTzeOmY+fcjpeiqtakgRhsQNoM+LrjLCHj14ofhil5U3lrejlgw
# DATA kwOQVB2L/pwKKc3+Miw52TqXMetx2yqX/8yylP8LkpNnv/agSHn6u9OvT79YVbgs3PnnTPAS95e8s5/Rta/ov9+cfu2d/fLs56df
# DATA 4gnc+xVu/4NIYNLt35z+7uy/QbzSow+f021/lFudjuVzANm8lOP+iTqAaMZ6FJon5zwSVDzZLe+lC5mwyoZ81q2VB7kDw2ewM+GI
# DATA wFSmUUNMWLnDIU6GpYURb57fomL5utCAiVSGk7DMQzjp9DctYFlokutTrwQOOLaGe2V4rIIuPxWfUCZonvhQmSRMcIqI2JUKWvJu
# DATA iVGQcrwG0j8qUK4QjBO13LUFr1ze8h5w6ZFgFaMdXeJhc4AAmxYIMmOWAO03o+Ew6mNDPrYty46bUGuA61unIaVBPycS7l9RtNzJ
# DATA BjfDknzvelq6ljsVwglcOl//BL5ey1te3MW/JBGaG3LvV+3dd3LuF/btN+baxSxz1ZDJXD61fnMdIpe5MmJKHuQLhm2lUgAkO5nN
# DATA xRXOEgw90KkbBb2IF/7mqW41euLoCAssD8gMUpnHkx2rZW5Mt8UzGw88jsggsfwlCn8pGP+SXSUuUY1GExDTBsr/mIZ6nGHDGoiS
# DATA dtS5522vK7KSypLKObAgC0KcS6ZIQSqoQ1QAVj7T8ixMyozqqAUWEx5lDy2YgBuR5TIBto2wwWlgOg1Mp4F5LRqYOzuYnWYyF8DD
# DATA NwftL4PsrwjYO3FMJ47pxDGdOKYTx3TimE4c04ljOnFMJ47pxDGdOKYTx3TimE4c04ljOnFMJ47pxDGdOKYTx3TimE4c04ljOnFM
# DATA J47pxDGdOOYzI47pt+oha25dUhyzG3afI3HM3MrzTsqYltRbrZmpLNbzqmLtQoXX5Xep8bxkWaPTqrbXVDhkN1v+qNGYlBsNr9YZ
# DATA idSZJTxWVCPLhMfqK6JvVSuvBUm1lbxWW5vy2uu1Os1gJa++T3nttK4qr10rr+3O1rwqMbu1eW30OvxrPq/1WtXzyX6vJq/1zpXY
# DATA QLvfaQW1lbw2qldpA432ldjAoB0MWqv22uhepQ00W1diA+1Wp9fureS12XlyG7CSo9QarfaoVa8e11rf7xTkcWlA7TcvJ2JHY6kW
# DATA sZNh2RKxa7Ro2OjsIGI3GDbzInaNsDGoZiJ2zXar2W4aEbt+px/2+pmIXb3b7LT9axexwx6qsqxuaO/asPTrLLW6DmPO7P6L6dIV
# DATA g671bKm1JUFXTpnPqewWS21ti6XqOWGW6OqqjIo162kGJgpqytVtrqjDIaaGBSf5T51/N7pw0ZRsyuuIMpwYQyOvTqesZp3K3uUU
# DATA 42TFQC3irm0CE9orxgs2is1ZLbAFm65ajNOXc/pyTl/O6cs5fTmnL+f05Zy+nNOXc/pyTl/O6cs5fTmjL8fsjUpKjmOeVOjvylc+
# DATA vEdfb+lfRWiOweYnr7yljv8NzElIHNZjJTPWZOuH0XiPU2dlNeHPTCuf0P+m9+a4TZJVPygBNvWNxWF0ugOacHt8gmdN4reKqXAy
# DATA 1qMpewQjd+Z4EN1B+80H7d0B+xf4gP1F2Q+fmYP3WWBrOxsik7zxadYpeShCFiBYHtH3bVyIT/ec/nN2YvU89p0sUHkd3IgFFoIr
# DATA JkYs8jicw4p4Twn0MBkC1Sr1oZQTM9RCHywQjeEdDN7RAqJgvZC1wQKL9Ru8BzRZh5/23qarMUjuNfuh0ESxRINiVyC7jTWBs5wo
# DATA Z1NX5A2ofj5TjnPoPTEIPA2bCx/OZFqhWKaLrIdbmZQKXQ7Ra1v8glm378fk6UbqtLpsftXk2+8HoFs0NP1JeBIkOFCvCEVPgrEc
# DATA zQ+UgXpjFIR1EjiAHgWJEFNI5vPnoecBk6T+YDFHkcwh6CJH+WoedS0b1YaptASr2PAAgU0YHr4MwsBQqQcpszQoYq2A5Wn4tHo0
# DATA 35K9d6B6c4HMYRQxGbOINLQhgQAzpcYPEiVgEI9Tpcdo1HQ4meSBd4JRiPOL0/ZbMvmBvGZNJb5EJ9btVBxGdhi5iJELVuVoqRwt
# DATA 1WXQ8UY0fm10Vd+LuA8wSAgU0ZNmsKEae2BxV90wJ+JNiANLcIdFcIAekxA1B5bK7fLA+jEzOpkLmcJto3qeRHC9KkB2B5VgiTpB
# DATA stcEmPgSh4Tw8nMyrJ83GTYXsgw312dY8qiyXCtmubo5zxwas00XprXHL74lkan9c6s5r8Ksv2d59tfmuXnZLOuAGd3w3vqY2zk5
# DATA zhIwmbYuWXW9NttWrpX56Ew3c3neKIj8+iIaDyyPhtHi+dVFfk/csHj3YMZHb3gBW8+ljHAyj158SkSxQ0nxR/RQCD2ue94wPOGQ
# DATA NgeO5yaiCh6sNUTyRwkT1Rn/Pw2PteaVoQD7oRrX9VAIwbUAsujYP8uAvOL9DSGFAc97aGS0hlmC/QPsDBLWNa2RKaFsGUi5s1CJ
# DATA 5M0MPTClo2mG6MBF801TthcYhNve1YFwB8JXAtUraMvhcIfDt8HqZ4c2Vjk73Q04Boa+YLPAQ26HfJXphceZq1MUpaWMxZRdjSE4
# DATA BV8n9lbB6yDxmVB2wr2qICL63FAEUdJFJDIzchhkE+fqpdWTs5dyxwYFfg9GoWcR5J0HTj95F/3kKcdQ8YREUzffKeFkmULg0xbl
# DATA ZB1WtIJ/ULF99hWUs9q4oIzkR5slJHW9iojkvVzkHiFtMhmI0iYhmqkgmJqER1RjJj7LcViRxKL/DDF3VuyzZJEp30i3TecRTZhl
# DATA BYLnyhXvjSBJliBljaf58HgSsGYjo9Z5slRRYiZlxR7IRDKGmHk81XFyNXmwO2m2+qO7SLa6ZPZAipffUnxTv5pFkS7wZl/umAE0
# DATA Ts1M5Im0QjNTvmAzv7W5mXWnUM1sgv7ZkozsteARQzf0uxhiAXIC0WRNCLHrVY7UkqwXLgBhiualF0k8Hccn46VQQifMbIzBFb7I
# DATA LPVQm/MGPgyQIzMqPlETbi/ajTVibpS5YDt+uEXMOBuvdI8V6RFFkZyE0GIllzMdKDJwbkmtBJb100EU0CxwwgB1GM6X5E8XqONI
# DATA Ba8C3ZOV3JiZzPOiC3nXTB8tNUs45HwfYkbKMTeOgGGBMBLBtSfum9sKemPteukx+P7OYzAZ7JxuEXXd0Juy9nb6YLky/mptG2lW
# DATA oBohmmaQMQonUTpj7mvvXR4xA44SjIPkCLTSYGacplqn/iROZHyVviKD6zCARDLCAlfSL9eX6tkfVr+/87CqfBfhK9Dro6iBclSD
# DATA QCtYmy4p694YLmMNFgWHItrCp+NAjoOmVPrW0dEUoR6ZiGqEicAKU4MDdCazhPnqadSVZuZ8XEXf26Fgz8XQ+uaFhlZN6w5gMkiC
# DATA E3QQ3p0wjobWQrUKruk7FHoIA2wLpcoB7b3gHRvPYEbDjaUhT38xr3gc8jNr2Wp7QD8JZqhzPhKq91PoCNmTtevWEl6qRW9WwPuJ
# DATA IrQvfkwxk8Dsh+Tto36al8D88uzz0y9O/3j61dkv6fPPoGcJ2co/0p+fQcfy7HN9cZ0s5jenf6D/f3n69dk/sNzl2d+xKOYfRRKT
# DATA k/4dXfkl62d+zcqZ3tkvzv4eAppnv2B1TEr79A9n/0hJ/IL+/preSSngpp/RD7+nn+mef6WXfHX6p7NfOZnM5yJQim1pGK7UsKgs
# DATA j5NODyQWxS6sR9ODEn8/wmZ3RFH7kKxTQi3HAUeuAjNFMDHXwEMUrj+qeG89nI0BX2gwRWMh1wrQZOzAW/Uz3xiT/5KeiPw5BU07
# DATA hqrHjJtW0FxplOvT0GSjNHdhayGvqasI4IriJpl2FJvb7/NXD6RdizFIwq5SQDNKJSuIHsrOxhBnfgPoBy3DuVPP3KXtrkE5k1dJ
# DATA ebU8mmCqi9SMAajhaR7yEbU+7JiP9XvvhUG6UMu3VGMLiEKxugJajsZKE3tOWWfIm0fjUIWsE46XE0AaLMarcpq7meRmpFPsa09L
# DATA UXO3cjhJTYcLrgMXaK3Ny8CBl2I59cagwNUjgZ2AwIVwwM3BALHLQi3YcpvPWp+6Dh3OQvG50AhTs3ahyUxRfFMzFGeVc4wgxljp
# DATA cdoHabi2eOnZMP9lAnz6bagMieVo+cr0QTjvI+69qxxn5vEtxECZSzP3PxGcMMC+PLBGgaGG8utJinyyJocHeOGb8hYPyiqOj36e
# DATA pryPzOM9XIJFdFCRvBKKK/EopdbJGyU4bBWYZTQnvemkN5305rVIb+7ka3aaAl0ENN/kFOAyM4CrmgA46U0nvemkN530ppPedNKb
# DATA TnrTSW866U0nvemkN530ppPedNKbTnrTSW866U0nvemkN530ppPedNKbTnrTSW866U0nvemkN5305jMjvVlvNgYt/7LSm61he9h5
# DATA jqQ3C4vPO4lvUuoRuUWvLzRjXa7L/lLUDbtZxfoN4aHiX/xWXr+wOxiGndVahiagXx/V/OZn5Y7XrHl+zatVu/yn3ix3Gh7h43K3
# DATA Xm6W291yzW95frfc9r1am77U843R6nSa3VDekc+z3/CzPNP7sjy3/CzLoixqGUaz3gpXpSzbXa/WbI86nXG5VqXstT/rUmZb9bJP
# DATA P7Q65VqtU26Xm81yrdEtWEst7Ie1guZhrxUMA3+d5mFjXVEakvu+ynHbEmFsWEXJ2/ig0+/31igy1jpe3e981mmVG1SSeterUpk6
# DATA Xs2vflamtqg3qIQ1ryCtGITtRmtt3pqddpY3Stiq5q5lGdW8WmSt0W+0LqHUyF1PKzVKL7aUGikv/e4uSo25K1Bq9MNOOLCUGoPW
# DATA oD3IlBrbA38QWEqNtWa/U792pUbsbS9vgzTkcK0Yl2Bj85BGMrYoIUo5rBVmxI3Otz38S1DDY7iRJaH9rbXEKL8ynNwx6u9b+Vs7
# DATA l+AUQShsx/yruJvnIBqaHloAPBcKVe1+MWFFCX9lopCFOmlSndC/dfk3t1rVaBrZyHbz22sVHgUsUpllzpctl1oLWOslHDdKNZ5r
# DATA DBpPrrcCqRTfbr6d0yk0Dc9iC5MhpwPpdCCdDqTTgXQ6kE4H0ulAOh1IpwPpdCCdDqTTgXQ6kMMAnftOrSx6irLpGOKPhGa05ON9
# DATA fd79JFTxTJZ73FNykbiAJyQpmOrb2Oi3V2NJxv5EtB9ziai5qpWKXDk/GSGRBXmyOk4vR+29WRT2Q30aEWfkED/soT3yOpDZyRt3
# DATA OtydDt/5dHjxiJY7KO4Oim/n3X5mDpDfjx5KFyqRf5ouseQfySFLW/jGHHm0SFPRZcZyqBPPPlg99YyjoDzyqrPTQ6QiJzPTYBxe
# DATA kD7bsFpK6JG7ON0cTxAatc95O+bsXZizeUcJmyI+bL4P4yVu+xH93cKZTU5xLvKHH8jH54Ev29TBBUkiX99MEqlqUwgiX8cpziGO
# DATA dcMpZXyQ2CzjEXInU8F5cJzOhy4rTXmWIPAcR0M5wRzPWQUiZdeEEBSS8YYh2dEYgIgmLLEcPOaSaEWUJ+HOvGyVvLFjlbylOUHJ
# DATA J+sKeT0Yg1eAuXo5u9SZ+II5cy1LOEwr6g0RXaanUVO8QMLzOmjOkWvGH+qChP4iOZmPxKZXUTG6H1ywXn60uV6kRylLWQwYmWQ2
# DATA Mg0SmpN6U5rTehhnWBgU1K1YkADNQCb+A0TDJhVORaEMhAQp64jQ5xnG++OlBjdP0Ub+64428kG8YA6LnyyOsvrQbNMzzT4dT4bY
# DATA NAKZBhoEZpheoUOwmpGSMRoQ1CBn1qeKG4/iBU68VbyPMCFgbgVmShBcdzQOfmqIOp6QfTYbCi9YPx9s4Z7Vg6rUEM2vvZm+JDX0
# DATA QRIfwwaozDS7OQqNdCxvkiOjCRZ9sHDcm3qLKYqrRxgQBLMgKmSZxmDeB1U0Ly4/xX7z4Y79ho1aMbdYkrXMyDCJF2AfX4CpYizg
# DATA IeEzsoj3QxVrMNAjC5iWIxlKGZbZRLyBmAuN18X6uFkq25eFoSGD2W4S7ibhO0/C3Yz7BZ9xb5xMP9OUbbyPxexoEVVW3tVy9zZ1
# DATA 6GIL6/2XKK7ZVteRrZTW5lC5EIz5W5H+bGVfpBhMP8bOIXnZctrXOVEnje/+YGVbpZ7kr7LLWY/xFy5Nzr+Pc8peEJ9grRdmHBuQ
# DATA edIEXscXsof46DS7m2eUt+55onPakdjWM1uqxHxzwMFsoNoC1P7zN/+kYQS/cuQLlZ0gSG8ejsc8dVFCE8Lo9T3gz9Q7EpQVzFkt
# DATA YgAWNpqxjBaTnm6uwEtGy/lootAsA1aeGxxF8rMgPyYjw7QZpGYW55fHex5B0qWokUtUW0mYEc4ZNkC9Ai0yQ5l0xUmQrHDq5huU
# DATA RY0McGTFqpeQVstKxqE2h9p2Rm0r9ubWTtzaySUQ20ZweJ3kuyzQNFQ8+kzmjrrmhfgcB+/TJ4TfBgRwzs+z11pWlk4EKzK2HOSu
# DATA 5dY0ZKmfLr9N4y+f/eYr3l5/cp7QvX7UDGfmgllhkAMiRcn4Wl7o3paMr1Zqm9df1IYCO7NyaZfcmodNdrMrJr/dq8yu2nhBv7+n
# DATA +X/n8TxnEnvfPi/bJhGT7ezKOdVctfJd35ptBV/NgpnsSuVVLjH5kLd4mK6QWhJRsLC7t+VMsMqz2p5sB9WySzL+RCJVNSPfrUDs
# DATA LUniCcWfBFuxlFY2BNis1D9Mzf4SdD4Dbt+TYKphambJ4ZNRNA6zcSICW+0ce3USprw1Kx3Um8OMvJnpgdUKJyCubFyRrW8EdQsm
# DATA oHdaeQMl1WdGA80djCHVGnuoVIsJ3Y/twVk6zCfdD6bgDp5RASKcUwySGS/0cuQYUuQIV56MQgHw2cCFkoFomsc1Xtgi0FHxlJgd
# DATA SmiIptPFjIYexR+cJ5e+xfX+sqBnS4SL5+g8h7B1uH7DGlxfnv1c9K6gnPXN6b8qaS6Ic0GL64tVBa5/odu+gkCXSGud/puVDn1i
# DATA ga0/0D1aZOtPZ786/d9Gpev0C7rxK37X787+Gyt04aSDd/rb0y9P/42MJhg7wa3nAv8zuLe2bkAqMIkh7zrBOMH2ZnAMK7WmoCen
# DATA IYnZ+2hknArr9wnzhsvShabdLind0CN09lHQwzgls3Vhw2abAdl5L8QMYZvY1sd0l8mQk9rKQf9sZLhpta1Cq1yf1paofRv9J96S
# DATA bb3VuvMnKTW3vjFvYFcpsRWIsJUWV1ALhFIYJ691TnNdubTWBwGBTvxMuW5WS9Vqlb0GVQANURXvA3IgBvWwggVPukbBDGvBeuf/
# DATA POgdIpMiR50aEQo0V/iQHAHOFhQ1tM41t80wJd95npZ41rkFcLpZzr1ftXvXmlkX9+ovRzDvBj36VTv0nfz5zu78Rry5WGOu6HaM
# DATA 7lnqQ9ehkZUrOEv8pEqz3S4mTbqDVC2aDbBo1gMyD7CTuEQFjSDpQ50moiKMI2hJTQf6tcMgGiNe2Q+gVcTaQvliwdsGpqIn5OD0
# DATA AnM0TWcoEkKk1EN2VcvKUmbOgFTeR/lnlSbeij4im0N4hS7ymXI+bc7xjSlW+HgOu2CFqFkgAdh4wJJZAgtSc1acSnR/SeDtISJl
# DATA 0SBQJ9lDAYZhin2IUTrCOmaAqEZfdFdQrmiIDYj9UTgJPN75zipcM/ZFTkrLSWk5Ka1rlNI61wftNNXZET7f3CzgMpOAK5gDOOks
# DATA J53lpLOcdJaTznLSWU46y0lnOeksJ53lpLOcdJaTznLSWU46y0lnOeksJ53lpLOcdJaTznLSWU46y0lnOeksJ53lpLOcdNYzI53l
# DATA NxrV5qWlsxrD9rD9HEln5VaddxLO4orlvHS54kSaqVrL0VG0ap18hde73c01Xq13G6tCTl2fJalUUpa4VLva6XZ768Sl6pJIP0qY
# DATA gkq9rGVpS9U5n3xgrpNXkxp06+3WuuebzZ2e7/a6rd665zuNXZ7vhL12UCtWwsRv1D3fb5XJsJtdNm9/Uq81yzW/5vG1slwr12r1
# DATA cq3RLrfbXq1Ts5PmDaMFea7OoDPorqtBlgsrWH676zXqNTJ4vNqrjrrVQnKm7laS615CAou7kJbAkt5oSWDVW61e27+MBFY17IaB
# DATA JYHlU0LtTALLH1QHjUwCy++0aq3u9Utg0UyoTL/vNGn3ffKV+bhVztOIx9MpenxAzug+aQynwKcusE4g0aGVdYl4i/GjQsjE8gEr
# DATA dwcF2G+geEdB8ewB7bWL88B1cz4dJexwlFBWBxEnXLPY1soXIr8QIHNEz574KCCXPWHc4JoVu6IM19qIjzbUfIRhk2iXCR6r7CBu
# DATA bE2/+Ps59ZR/UQvF4bhibuvJ5ueNnz7nNRumcJtlvYyB7yTHtc14N0/rC8a8ziYX43Mnl5wFp/PldL6czpfT+XI6X07ny+l8OZ0v
# DATA p/PldL6czpfT+XrJdL5gC+qEfDg4tFW/5lgy5YpA6e6IrceLpB/CQNiqDqMhg0zVMe82qwA88xHECt5Kkhh5fFMhL3Qvgjw0RidH
# DATA Miab194pgGlrTsAQtoTJRUnUv7CtkdthXzTHTCL0nYaKT15hXCPw3Hs7O/pPOHqZrhkL9g8fM0Z/lOUGWy2H0ZSqQ6maMY2o4n04
# DATA tpJ/A4MPdVeEVEs4xzgJ5AwVtzre2sMeZZpf8ous/ClCXRpqcBLq/djgU+8EZxYV+qTfOINk1lz7OLVT1j/SL69twx3chtQ+Wbnu
# DATA ZCXbf5TLjJBRmTxokkb1JpwGRD4E9R8+NmD+k1dM4hXkjd5qLrxKYxVU2Oga9fbsGOQtuVHXBp89KpZXFdcY29b+wuVc13i7JUOT
# DATA ObyeEmK8LHW2Jxi6P0/GNOX727+Vr9gMSF/3v/Md+U6PUp1+8spbLPHwyv6jDchbgW4aCtP5fUbse9KojuLesSlcik3BsSi82CwK
# DATA F2W3f6rsCiYAKyUSsj6LyX0ewNzuvq9puLmkfJB1AWrLaHNB3tRn9zPmAcklHtr24H3ut7zNC4tCG5/KVYeABavvZU/dQk41DyEf
# DATA jd1IcG+UmBQVAvXq7eT2zxzZxHNwuJr/e8XKCXlSjKvWTShyjaxVTbgoS9bHSaSgWzRlrUbCbgAzhiXL8IAwc1kKBHwCIrPJQjgc
# DATA lhynLhkCfTFGZTxsKPCSqTDaW5we4DgIGNHHwzmLKyUhh9FZgUsJbjHQ93hhkPnGp+FDjvEqZo1zdYxejHPyJgUH7hy42wncFZhy
# DATA HGeW48y6AKrbCB2vi0vrHSFsIsNWc3kVRGAzz5R9bpqx8SZI7lVkQVeuLvptvRNDM47r28CaLpEyXOZgWY5gnSpyPOaINgsgYK2Y
# DATA vdt3EGI6xJgmnw7UBYWo5VtJ/nBYXN3241rJL9U/Jaeoc7SBUl4F1ehd7/AnNtm8BLG5xYyt2UMrCsA+SzacxB5vJdkiPNwQ4A3d
# DATA w8KdK0LBG8nkTQwrM53nl0ceUx6hl1IYaR3F2cIQnM2k15QUhdl/DY6D+zLEKjYzKKzoMCi6iaoH5ns7mea50IQ1K4BIix2SU/xY
# DATA 5DBBeiYSSeOlCoSa7g6GKyHgoqdPcLqLXSdzTlnhv4pnmgsekTDyoj9fKBWmcTTBRd5oBMIqkMSx2gW4u1KdlYIhZFMRGyZnUwtp
# DATA rXzoFHNLvcJvQodqzmcs53za+RcDoWZuxkFUB1F3gqg2FnEA1QHUrcDzaZO9vp/rJFM4unk0yUSZ7ssyKROgliwVQCmd95amQQTB
# DATA Io7vcHXR7+gqg5h9NXg5mS00OKJ8YcvZdGn4IHdkcOXsmtyIEhRZAQgdBRBQZ6V+HzK/JQaPNdE6deJ4DVKVPQowMP6k1IEUktE/
# DATA ZuDKXGHqCUjOh5yOyp3suTHD0matIrPxgUV/5HMeV1p3mCHRfmoFMmLnALwjBka5L9qGMNEjdSx5810Wj63IOJqvW1IO0+iIy/4m
# DATA f9qCXfPa4LKTwAYsSs18E2zMtTF2V0tnvYQAu66NCwqwP3q8WYFdKlYU2DGJC7VGugraL7US+0fYMkolTxapbPdiC5wyd6oi0sUc
# DATA CMqcegU6wiaMABsovN6CgK5iTI36Fe/NiAlWF0y0602ilGePstcF25VYRZQ3gcg17q28MixKDJAgotclSp/tiaXtCxZ0wQr+z3/4
# DATA w+YazlmjVDRTuiahEP8irhr1o7mRvOdfMvUl5r4lUC1cqvFMn7qfk7UlzOOLw6vzSPD5vSEfCqe5waQXHS2g+6hCvyU93IlUlKg/
# DATA BgT2mcI3GvBvMmG/ihq9pK1O0t1s9f1gIqYAKuus6sRaMMUBg63s8xVWW/BUj8M5JLFkd5N52mMZD4xeLPSxhLSsqHVNwQyIDkHo
# DATA j7JDoyc1hdqgYDrI0ze/v76Q8YnWGeeeSvHZIlyEuv7exQwOkzaaQGdMzCdBxMEcvqCOm4cQgH5TOiSvSYjhpJmhcsKo+iGOFnB9
# DATA UgVOEULihObyFGR6Q6gokqtEo12J6Zmh/YIV+c4W21NOQuqwuELpzZPgmPzmCZVBV+aH6ijBSBFkB2KWCWGYcJAqUECj3HTOwnFI
# DATA C7hE5ifUkadmZFCj6oRGjZTnkhEoHq1l1Uxcbh4pOveQ5r+ahRvY76nW60e71utHrMBnLVfhfGPWu9VyWBIeYT+4HBChgqTKZcDb
# DATA ZOz1hvI85VhFhgzD4ZBr2B4Hgl7K5NU0Q+PwjtyjzBmjqaC+CIPtT2Q3a6FC8yBB9izaIMFckeohXKt3F+qJHQdb1K4/Goj6oxj8
# DATA WQHipdSSuiFeioU3W0aPWiK0FfT++fSbs787/fL0f5/+6ezX0L07+xkk8ei/35z+9uxXIo33u9Mvzj4//Qp/T/90+tXZr1cV9ex0
# DATA WCvvZ6zGh2e/Ofslnjr9mi6y3p5I79HfP3p0y5dn/0DP/fns55DTQw56SXhSNtJ7X5/9gv7+Gj+z4t4fnbTe8xCtEUuz9eZlyvkg
# DATA Qi+dyrZgKDb80MRmhPkecIwQwwBMP4wUZH0Dvz/Q20mSsB/NFOZKFxiPuLdPYibr36qk94bky+pATkzPjtKgdm5aR2+1Ta5PSk9M
# DATA J1tJ/FBMSShPijdjJLLWHMOTa1HL5h3VM3XogqpCJox42yScLpye3g5tduWSegLreSznoQdRZomb9QhA6NFN8DwPYx9lwxKZa3yi
# DATA RH20wjnzrIn0Lx86QKNFkwnO6EBMiBrbiBFfyP62yAAXO9XTktg7vxBOY8/5+Sf081pS71Lu/SVZgLkR134Nnn0nx34Rv34zbl1M
# DATA slgDlrTe0+w616GkVyyqXhSRkGrAdJMFj5jaLhH5X/GJJRHFksVZWWMVJovjcB7P+Jkw5QPtMcGl+SgepLvI5H2IOpRlrGKOqHoR
# DATA IeCNu1T8SYQNJjGhMuzZEkefmQu9M0gXCYTBAiYYpUrmeH5Jh+2TEP2HS7TklhEeHFECRGCFleq0MaTBWOS++ghWaz0zp4bn1PCc
# DATA Gt41quHt4j12mqvsCnZvFLdfBrZfBWp3qnhOFc+p4jlVPKeK51TxnCqeU8VzqnhOFc+p4jlVPKeK51TxnCqeU8VzqnhOFc+p4jlV
# DATA PKeK51TxnCqeU8VzqnhOFc+p4jlVvGdGFa/Z8nv19mVV8YbDbjh4jlTxiivPOwnj5VTf6l1LNa5erRvVt1q7ndeNG/Y7XVU3lMGI
# DATA PKtJop4l0WhUs7bxRW1PDk/53Vx67Ybfr/dXGspv1jzf90d+u3pcazQ+K7e8bq1cqze9rk9/quUOvpS7/pqWW5Xma/qUWrM6arQ+
# DATA a7e9dq3cIDuoNc5RnTOJrcjE+e21FdCxlPso85Zx1ptZBdRz7/1Wo++36tWVLNdbVa/WrH1WprI2yFrK7dqk2aC8f1b2u/rKpQtQ
# DATA 8y8hdMe9QgvdSQezhO7ajXq90dhB6G4wbOWF7oJBt9/IhO7arWa31TRCd4N2v9qzhO7atXqt0b4BoTt0qfJ2vOGxe7FuLerDfS+k
# DATA USAKSpJwYTFvRSquzgtm2XJZPmmFW1aCVLqGVgKRhXi/nda6CPyFnKrHsbcqAyf1jFoCW1t0E1ZdzaSB5XkJOZW2SNet3ypQVLRb
# DATA lVlbWzPG8enVr+o2NbgdrOC6oIiTdnPSbk7azUm7OWk3J+3mpN2ctJuTdnPSbk7azUm7vWTSbraYmxSbD2zdESG1AU65vbL/XfnG
# DATA S44sy6Ukz+J5MJb70aNefS+Yjyr/P3tv2+TGceV7+rU+Rc1MONhtAiAKQOFBVFOXovU0I8m8JG3tXUvrKACFRokACkIB3WzLipDt
# DATA O3dmYhzriN2J2Igbd3diYzdi3+wLjT26lmVL82K/QPdXmE+y539OZlYWnhroZ5IpmyRQqMrK5zx5MvP/45nkDl/cvU05gOOo9B7l
# DATA RBtDY2Y25tt3cu+4I9/ox5R7kWnyFrbj7fh2KB/KYTIrkPl3zgXDzy4cOdMEMZkCmiMd7hC1O0S97BD13DEfd5zaHafe9jj1GuHb
# DATA yzpmLa2A7WDotcsqqzlmfY1CHldBXeiq49mqZuCrt7O/qyRtdbMbsQMjE4BXT2V9k/qeMQvyLIZhzAJ0gcI2sO9fFp2wxYLXokr+
# DATA auFbGU8hxWyGNRQDDlVL/p8SXf28ia+5YCLs15dFuGlFuLJ5fHlQBaWN48HRpCunRFI9lOn2qu85DsRCDH0rhk07gvnoreQ9PFAt
# DATA KjKiQc8v7uEBW3k8jDHAC5MTfSD53R5UNtGH8DH8lAc6tL2UzJJxgX2a1EoH8PoPjjwoaaKSxeDliVEk3nqhc0mt43Pj1AxViF0K
# DATA ggKEmdPXAXYSGD0qJH0cnPkTXJOjdIp1d55SsQTTkC1iSwQAp8FZgZGXUbs4SebJ2s1dWwwAJht6vzQZRrojeo9mLweYIfUZgMHt
# DATA u4PdwSpBiHbW15wOaHhxDhY7SKyzZNdbss5ufcHt1m2hsNcuD8QL5tZC8KLRN8hJAjL1J2XRbcU/aPMxUpgiaxmq164q9JwocFwG
# DATA NnVBAemiyalL1KSWw1M3U0Kcq3/IapumwCLSb0yQVjWss2p7piDNe3r0RGiWCpxK81PZFoswz+oe5SRdQg8bJWZDZZ+hgtGHNFKG
# DATA EgKTmpQ3UBQ6+S2+wRgl8xLcHOdHLPYqUY4oi3WM3zUTtZjngBRV0TOaxpMCK7NzbLQqe85C04r3Nj6ADVIERVYAjmCsifZDLMyt
# DATA j/VjQFdUrHmbUtTVEX9TS1x1aXaL2FASOPcKPOUreEfYLCuqTugxpsl+BBWrkmcZ1Qkriw49BhUo6suq6OoXLsb4JRKwsfskZ2k6
# DATA S3OZpZkbp5zH1HlMTzNQr1+YUmKQKmXFSZIMWaWOG0QmTzkYSFNZKpJYUvW8IM6KggxG0J1DM8L6NFPB2LPiyeqdale8jLgdBewt
# DATA thKUuqO0SbXcyGGi5xszdhMu4HCADQwikO2gYJtAwcTisk2rVXcaPzfTXfSX1fdrlU7OVfV59d1axjNvftx8jFiWf1tyXPxX/fpq
# DATA lIsuDEG5/GgUUWcyZtdiEUcWtWWI9Q0/8PbtlYxKrUwXlBvxw0gRyGgKgq1yg6MC2e3Y+9umetHD1ynGS4SMPSQp1jzkVEfKPQSM
# DATA rcMw7YuWqrbQ6dJgkF4EB+dK8u/JYcL516VxapzPvWo5n3u1ppV7j3mhBsnmvlZlEhRLAXSeshylSGPKXeIXHkTAF2GzrqcO4YpQ
# DATA 6QXkVq4Nbp9hweoMsxq05Nnb1KdS7N6a8FR2LBOYLN8qc7Wu2gisfJvClOJlMjac4tFsiiEHoqWD/MSKRwyG9VDNo9mVouCZSdgB
# DATA djQObkDe1bfIuweoAhORlcjWB3PZN1ftqpXyXPYVeCrNJuq+FEVK81RRSgWxT1oj9qN3J+EhtvLqpQHWm82WBs6TZ3YfvmWWvb86
# DATA v7LRQCH8kqehtq51Jr3FnArhRgDdJ/TCA7I5jJlOFu5TangDhXbqsurwMOkyyc/rYx3YeyRCwcy0whWzfGJWZVIa6CnXWZMXLfoi
# DATA ss0ezLauaZXVGZcNjJJxxjGQN9B0Hj7GVeV1GXl+k2pYV+dV6FXrvGeIKiq2BbILgaZLyhEjthtj5LmuJd7+LFZ8L+bGKu8Nm428
# DATA 5fymIrxeFIdEhvHqxVNIzNocr//7+OuTXx1/e/wVGFtfe8f/evy746+P//vxV4ze+moR2PW/00//cvwdGFsnf49bPEFyHf/b8Z/o
# DATA p29OfnnyjwWEQ2FSWN/Sb3/0Tv4OPxXpjq/p91/xm74+/pbe/NXJF4wHA7JLEcB+RV//SAHST47Z9Ty4VDKoH7rMoc0Dkj4kjeED
# DATA pSapcYGTWWfK6vfSoVCGRVOBLx5g+hcPxQUp7RYu1B5On4MDAIUSfgocRt6Iyts9O0ojPwkHazFeb2JlvBsemZg6jpfta1EdxFWD
# DATA vJaUyuWRvFQtzJaMHqtqOYgpnpOj+fulNuqb381V0ouEecFlqGIiWviyMz/S8XJAr82K7sKZXo+jDHSQsSAmgKTqLstQObjkvBS9
# DATA DfYCiYwwQxXMKWJ4fo7wteS9E3f17Jh6N5lei3NKpXSB7HV6ZVxtzyy2sutCe52eCof2cubAxZsDmvZ1NivgpVhtuSoL4DIMgI3G
# DATA /y2H/6sZ/aViLuSCBf26YY3qMjhgC8kH1BRrQylz3tenrMA1EKpXnIT5dL47VVsjeAsEi4TE4cS8SQfFKZcFJxSnch1sRAZ7wr5e
# DATA +IOwASeF6y2ahIOCsuRoQIu7MxRf1OVihLE2oRrCa8jdDPPEEdamgNkxAvOAAhWXB5xT1MbhmolHRcpiBrF7ZF1M41GkHVW8fIbQ
# DATA sQwNs6UgNgu9WOwQA4JylDBHCXOUsMujhG045Gw0B9rUdL7aacBZZgEXMQlwpDBHCnOkMEcKc6QwRwpzpDBHCnOkMEcKc6QwRwpz
# DATA pDBHCnOkMEcKc6QwRwpzpDBHCnOkMEcKc6QwRwpzpDBHCnOkMEcKuzGksFq72uWfz0QKa/SCXvs5IoUtLD1vhAqz88UPvKrf7Af1
# DATA 1hxtqk69YzNaRpuqNiWHuIykDGqsSCmkLN/PKfXMl13Ftwuvnst/885c6EHLv8TQW/Us8ForF7ikKgvcr9ZtCFgu8Fav2W735gOv
# DATA B60LDz0HeqsJi00gZX49A70FzVwAURCGzepCs6DHPd9vHtSCQaXp+Y1TCGSr60TjDAAybmwaQCbtNgcgC8JWfQMAWe4KAGRBt9Mr
# DATA ZwCyeieImmUDIOv0OpVuZAHIglqn1bp0AJluoGvhUyU/0BSy3P1mdNQLBMEmtLF8EJo3lvXjOqcWHJnWo20syix5ZtNlgVJdWSAV
# DATA 2/FQKS1ZE/bZIMq9OedREMsAz/H8xXiT/IDsBJhUSzySFeORlEyZX2ZZstAXLLygclfPtaj39jO7ZC76TbbnlnHRWq1WnoaGVebV
# DATA lLJcuRXmymKNtZO/cc73YNyHDkPmMGQOQ+YwZA5D5jBkDkPmMGQOQ+YwZA5D5jBkLxmGDHWBQukOokLEy0TdvXKBne78aUxmd5Tu
# DATA /fTjAhyqB9EeW7AFdLQP8dMequRdU6H5dBmso8nO7mdxb0ce2v1MB00tFCZIOOpEpRFZqLtF9aq7dvB3WdVZH9zYkejt3kVX8NGt
# DATA J9kxtq7gxD635jjYR6jfL6WIYx9r3ov001OUVFbyoInxZEf1VtAnlvRTAkbd23tjtXs//QEMu7uUPgT+Gv22+xk/vTe+y2cyKE70
# DATA 41/wNYrH0tTkEmyy/q7J8LtS6zCh50af1TDK87eUvjPlvULC6ZM/RvnZe4JDUvnzlxOKPhM8KD/iRLJPbPm7n69+HZPeOlE82Nmh
# DATA pBaR5t07bNoC8qayhGJCSTb1ghoSp77Ebtzdz7IKY12WuNv3UcbZXLysBqlYIlclh9RYsPtZlmEoOhRnTNkYv6bIeSzphnTGt2/r
# DATA m0vjGZkmn6mYvyp34pQd3VfgiNDE+kOcuvv3L/5JnWkENi++7e9SF0ORWAi+6O+uCRvHI+2wH+G4JC9/LIb+eVYXPld1hCeTuk0u
# DATA VmX1wN1c7b8r9WwPM1hd9awbCpWgnG9Rk9lIpISF0MfVgVsZXXh9nYGbtXn11ARnSE97isvX7i6smp/lwFw/s65JPILKatYeVKIQ
# DATA FZ0kMwdcEi0+gxIPaD5k+lRdA81jMlbs5iJNwR7GI5ouLgsUK2n0UDSXSY4Z43Qmzqgz4fQlXnx9iW1JMjdBd4JXVnL++vU4mfdx
# DATA CB5EDoiv6oPT4T5eNU2GyYRmZmuZMjdRtOL5OcJ9GaSZRY2Ni0bNLBMxOSNrxsstEUmV5hW2e35ZSwMLZtPIidHL1C0Q8JR6kol8
# DATA 2ELvT8kqK4jrSbTsEXljectqXjLGLBJwPWE99GeTKUt9xeq9Yxr5R6KfkCipDyNiv0bo4zTl0RfoiH6u4TgTyplQG5pQc/2rE+1y
# DATA ol3W8LvS+LoJYl5vzGIwtfKyVUbK623RhbKbEkaecZSgoR32k9wIJQgBPYCVvPsQsUHRsaZOKHNhBR+LnlJzDAdxD4o3EN2G80Ek
# DATA pEZR1NWYsW35KSaiCvig5LQhrV5YoqTl4CmbwFOGiRQd692rz+uAKBN2o4kEvnxefTd2+wg3+wF/Wn2nNncUX4g/Pw/oFDv3tlTJ
# DATA b8JwXK2Tn5VFjmXBXj0tjs+zomxkw/g1SWb7/awxfMKwd5bw0Lik2YiMR9aiyjZMoz0fJDFrW3XYPPT0CXpYjTMWmxuzfC+MTYrD
# DATA fjS9CMrAOfIv2C7/fhilTz12tltoAWjjKriTSS9LxokrPGWeoW06HIaDp5RXWj6Qw8NtswEw3Yxq9KIRlwGLt+EUhNedTbS4Lg1S
# DATA F8O0yJrhtnCGyvp8y1q15NsbNMbLvj9m6sxiU/uUbUV1LopWChli9WgEloXkJUvTyWJCquhdUToteX/DQIyo0x/Fn84io6BIlZQm
# DATA dGAlTPuYdvRDronI16mquBeQm1k3tW1enlIHda8nOfkh1R1WQdRSzQZDajKJ0shViC1UhRo1SHiycDtPIQU5Z8qq3AtZdlEh/waR
# DATA mmRytisNOSPq3csPw9fVguvbteA3wgHbEWqqENksGhgHnCHpbIwJGCUwnLSP1NygIzqLstO55PFKDXKX5cgniu1GudaLIogoYqpF
# DATA FkWUjqNOzERYUb+cHLGeoZmEj6LDi8hBe+zbtgKW12dhNpQq2Aoq18Rc1BRcmnYNuWtDZ69IPWYa1glB5aGMOiQDG6Y6dlB4fbII
# DATA Ub+QZawCysKHVKmhA3mArWJqj82Nhaq8QK6NLAjn13B+jQ39Gvma5twazq1xxjWhlS6QS9MoV1U2R3+FKU7V3Hg3rp2Vsc67wUzG
# DATA lRx73ujNyxzY/a1OLuprZtLLuxrskdNc0bNezqXsfCR2htC3pNcT0yDsil2Qc0jwrhb6mW0k0+vsqO0pu8ovolv4iDf04xUSKfW0
# DATA 6Rn1dzPPr8rxTQwDEzLuyXjhM3e4OAyfyR1lOScXjflo3mrfCW+S4ZRYZbpxVNXTJqr6u4lq5dSo+s2NoyrbfhBZ/nRa3PTtWezM
# DATA FRO/2rLo+Vb0Kmtip1YFjT9LzgXw9A+8vTu8T3FIJrbcyObHZHjvNZFWyLIQx0LsOphdytW5MQ3uUzmOe0eCyCqy8c1Y7cNcWuHA
# DATA EZOIJoNdy9TOKfz/J7JNO3qCShPzHkZJA9KRKcNhSMM7YDtjepQMNMzAFBUom8VqIKWiE6rJllBSzd5fC2mJITkZFBlmyTu26C1d
# DATA 8DAToYnCi1LwuvHPfx5jSGH3ymiWQpA/PSLbNxmmmRfVjlk/GoxPWTieK9Vs8dj2q2bLwJL/smeLHn+ID1mJnykw2coljTKaWtVH
# DATA bFgusZfDKrdYh7MJ2cRk0tm0w//G8MKvQBvMMwhPfoO/F2mH//X4S+YR/un4u+Pfeyf/+eTXx98ef3PyX+jJ7+iT4hYy4xDEQgmc
# DATA Q/YYiPglMIonX9ANvzv5B3roG9z23fG/Ujj6yd8ffwdc4teMQaQgHfPweZhhmOqVTSy4woN4ghylZwrKX8kdjkZisHCSoTtLhMki
# DATA ekilKDQCGFaG4EE9qTZ6xnHUodn4OrjhI72NgQYARqs5tKE1mdAFdtVww4VSuTy0oaoj+jZwNjRxh39ZuB/bV6wO93HSU3taLhxt
# DATA yBHIgQ3jlCu7wxpuVmwXjjV889l4gF4m1M6QYdKdDUKQ15Mpa/aUvA/R93Pfle3z4sUvbIynZ83+J4rDbMg9ZSrboOBCSaahXssK
# DATA R4KOWQAanl4FV1st8y3runCGp6fB4QzdSH+OkV5zC88ywL8cnsIrG9wvfmzfaGjfcmS/moFdquVcHljMwutqOZcBJ5xLJVYAQAJS
# DATA nL+4YyVWn3OcT1AoLk0FlQNtTW+iTlE8vPlathVriW5YSSP2is7n24ZEQuNlzWKXTpMOrzjyeKxRccyP41rSpbn2KDXRj2aTxAuH
# DATA jH/jIT8isyHuxFgaz9kEOQsgeoaDxQi8G8EbpXZUq7VCsh6oON+PwhQRYtuuM4UrRoxE9uoIpU7W1lVRt2dHUr8crdDRCh2t8LJo
# DATA hRsONRtNbTa1jK/Sxj+LiX8RFr5jFTpWoWMVOlahYxU6VqFjFTpWoWMVOlahYxU6VqFjFTpWoWMVOlahYxU6VqFjFTpWoWMVOlah
# DATA YxU6VqFjFTpWoWMVOlbhjWEVBn6tFnTOyCqMuj0/ajxHrMK5heetSYWB71X98kGx1frUbxSrDa8R0N/9alD5tNbyKl694lUbB61W
# DATA Lpc6frva6c1j7Cis+lKMXW2BbCgn/QTg18oD/IKqP0fwqzWzspZjaxnBL2pGYWcRnGjxAZtBLvhKtZUPvlVdGbpJZi70WjlYE3pw
# DATA ptDtEmn6Xq3WOKi1htS1Fmutg1pr45z2F2GEDd8L/Ea/HgRzoXSCTrvdWYqi3B47KO1GYwelCVrYwXo3aDa6p2IHw167V89hB7v0
# DATA d7diYQe79aARGOxgu9OptWsWdrAS1JrVS8cOmm1qEP7f32i+vobbJ/att2AXaXN87m1moFRTr7cj6m7isCDxWwowDNRKXGWB1oeF
# DATA xYUXzLndbaNRF0h+3k3mnufDDvDq8scOk63TjXMo0KYTMkWM3HxQ98J5Q8XCBuYja28u0CO6WvYqL/P2ymJKPmkV+D75L/XHnnGv
# DATA Jw7OZWthPk/WmC1rk8z2hAMOOuCgAw464KADDjrgoAMOOuCgAw464KADDjrg4EsGHLT5bpJs8WIIKY2PiiP6uz9olm9XygWaWaqf
# DATA DrkId2XKpjFfb8ohGT7ohkZ2m38Fl64zRMCR9//9b16rjG/dKBqXPqL/RqCtUbj39sqvf3TrQ9ZS53N0vFCDQOhHCaLEUx6KsIRl
# DATA Dt8gLl77CPcyHS9spwhx1zyFT/yud+2jbJI6L0qn8CNHr3r//qv/F5FZSPtOtVK+LVdZ3BNdA4LUKDOHEHNnu0872+3OdL/oZ7q3
# DATA JYXdhLPecy629Ziw99A0zBMl731Ue1vbZSkc7FpPhz8/RyMvgwI2f5j9ohlgi5IAZyWA5f21+qz+e0ztkoogr+lFRtfmh3A9hl43
# DATA oR/SQz6j/RBOSFQtlgLqh/Gk5D2Op+x+0oLvUgFFuHw2luPJqnBzx/fDTMpoDNHGpMdnkTPRnDmFm4VyfhrBVA6N3A5soqtXurmm
# DATA U7BWC3LGkDOG5o2hhR7Vid440ZvTzKibIYbzUOorEy26icFffJK0jSLOI6PdQM0w3h8p8pfSUFP4yAkNCx2IW/RwsyhJpCHwq3CP
# DATA ajwOb8hn+Q7RoYEbcmBrtyzRTNkY/PUEqjPwj2VKNjYPhn0XotrhcF+b4b4oKdAnUUmfcqtZDftit6PIQvPH1ffy9lzuWZ7wp+cB
# DATA 3mXlxZbclcdr+Ek6V4W48gCtgkpXbCsBrjw5TESsKZlBMCaEHItAVoZoKVoiETU8ZC+UyDKJeUjj2gG8yD+HPMtkmFcvEpUisv2S
# DATA bLwLIQhDtSMUjfoeG8r6zKk0GjU7WC7svCgAbRbexCbJEmhyTEs5YGzAgjJnDD1gCUKfj3915pJ7tHHJPZID5mKl66J7D7YIOsKQ
# DATA 2QBUHPtK/Ttl0lc0ZnUcxRLKo8NQfCzpI2rfVAQySb2v+YzwGKp9UdybDqKpAgtMVFzScTI9f5HlUnZ1ZZb1JluW2Y/W0cpUvyRl
# DATA 9iMIECEf2wlFyAZEsTSRXkfRgmb7wsii3KVOHBeTHlkjhqfViw5Fc0oPblORhMedsrjDJX3I9DdmrphGx6XfnqVH5y+tfJqeg+L6
# DATA YOPi+iAEuJ0XM6ivz3hUaV+09E1joF5vH/7wp9GRWPvtEApaXj8ZSsPC5GDEobFG3cijgpqAFgZUDnhV7IDvxc8EH8fQhKww54Xf
# DATA zl9o+ZRdWaFlo/CWZfZkdZnp8Vz1iqIciGtZeYk/AvvwMQxQE0qFFTgQRwzLI3fUOMHeOO8+l2+P8V3UCUGEDOOeWJ44NuWNZ3x4
# DATA jsUTRkC7XEC/l8X95pdIZdMS+SBSynUYPqbqJ0W4lPNBkR5gpDmJtSFCfYnHx7vQAo5EkFDAgKrVcP/GM2sEALObh7I41UYKSlf0
# DATA 7y6gzSwm5EzFdLWEuXNhTF4GP5sVhHO0OUfbvKPNrlLOx+Z8bGdcbFzpk7skwWmZkstMDyMgKjdsTONiu0aowSWR53KeLL33BPY+
# DATA b7LG8lOT983wTFj9fgroLAvFdFfWpYwadxrqrL4hh+1Qe8sMuIvnBWrX3k5neCrgTgLIAHfquwW4W4qN8+WyBseVN4bcyW4euAvx
# DATA QRhjQkGGSjHn1ZwDUT2QeQ91CAs+u0aZsV/Y1u4dYiGT9xc1yqu9fL7PjzyJnqEn6lpP0S9rHqvxY+/Q3Uf2M7XyGjfhSkSdNk2x
# DATA m5YstenzC6mzXXeHfQrF+4Qsz1F0VLIln5Wus3QCcAgdJp7PLS2cKFic3rA2pmmSMt2x6kydBcUJ0yseuClo444Xhwb3LeKxV+5+
# DATA ra7NL1bbzjwGXFKBVStlrndWC6c+aqbhl2pPbidfU6E3rWTYKRStwl4gC/+ZdH0jiuNApoqsmj2eTQB6l4XtJGX9VEsgewOI3Ati
# DATA PGcIOepFos4k7E0thNz7+lrx5G+Pvzv55cmvAJE7/v0iOu6fl+Lf6MtX9NSvT744+SUue/TPV3Txd/z3lwDH0ZVvjr88+TuDhPv6
# DATA +CulkA6FrzG0U2nIdpi4G2/qs2UeeqbOeH8dHoTem91YzmKJ6L3aV8Kz394kjkZd6kD422EyGXSN9Q/P92wsvlO4EsR1Njhium4C
# DATA l7ZQRNlpkC1QqJ4HT0XPqKF11yLk3oCABmtNePy38CQcRy6bEZhO4ao5csuL5vJgcn2KDpMLMjg111d9/TSY3INQJMEvAyjHm6/I
# DATA dqR/aUwQ1xVGczQYB5TbrOguHCgneRaymTNC5ybzKjOd0oaNmkwNpYMiy0VXFF7go+EN/S5b2/uzkBrFNKK+7Ydx+rQA64eefvDw
# DATA x146jhQpA8ffKW1KFWbGNhBci9MNaHPL6+hqE2dpG7wp2LnliXHoOWc9XJL1oLF0ZzYaXgoX4tUZDJdkL2xkLmxpLVydsSCVdFlm
# DATA GEPhZja0y6DYWdkA0BwWibvRGBwqMmXMQG1yiGfzK7KlkwyHM3TXWMB7FzOIDjssWFIkpXzpRPaIP4nYQSHeP2RYqjbb00hPRcbX
# DATA e/GET9Gm6caEO4C0UuWb1TAxypADsggn4udQv/ZorhzzAQfeEfR+8gmNaB4nr0MZmPSmJe+RjrccUFCwsHkn8ILdImcFNILMaFow
# DATA yQz5AV0cSAf3KZPjjniPOe0jcdfwXs5oxBwdnJBH6wKITFUJylXHvHPMO8e8u0Tm3Yaj15kOdq0zy698pnERHtWzzjMcAM8B8BwA
# DATA zwHwHADPAfAcAM8B8BwAzwHwHADPAfAcAM8B8BwAzwHwHADPAfAcAM8B8BwAzwHwHADPAfAcAM8B8BwAzwHwbgwAr+JXu9XK2QF4
# DATA 1ecKgLdsBXojCp7Fi6tkODo5jZble2NOoTRo5rKrFrQaQTRHVqtUqABqa8hq1qtbZ351s9Ku1Ktnf3WlfuZXV5uNdq179ldXq2d+
# DATA db3SqtYaZ391rXxtZV1rXFtZB7VrK+u6f21lnWvXreZVZniuXW/36vNmeK5db/fq82Z4rl1v9+pzN67ytZV1rl1fbVnn2vXVlnWu
# DATA XV9tWdvtuhLUrzLD7Xa95avPm+F2u97y1efNcLtdb/nqczeu8rWVtd2ur7is7XZ9xWVtt+srLmu7XVf92pWaCq0zv/q8GW636y1f
# DATA fd4Mt9v1lq8+d+MqX1tZ2+36isvabtdXXNZ2u76SsrZdD5WyV21U+kG9fNAI3qGveadDo10Pap2lj9VqDX6sWl98rAZHR2Mbc0xN
# DATA QCy4vF/PBek3q9XKYkyCcuBVgqBfKQ+rgVfuV8pzudEOoqDdWIpkb56Jpl7NaOriz7Fo6s1yGAX1PE3db1X9SpCjqc/x1UFTb0et
# DATA Ti+jqQeVer3WNjT1sNXuheWMpl7zg06lfOk0dXYGF9u8Sd94OmWxXWPRM29rUxzW9jPzQHSzFLds2U1v1GjwBk1sz2Qm+uJuxzr8
# DATA rPIaPgi22baMurUtYyXQ3Qp1PWtdiks5LQOz7KJrBB9L6Ifd5PDVFv2IP2VPleLnJXrVEC6wFUuwlYXg1udhFqCntprq/WuybGV+
# DATA HS/ZfaDWenUNM8sAai9o5ukuzJ0oyC9vl1fD1u2SWuMOX1bX2MnNfnUHVXdQdQdVd1B1B1V3UHUHVXdQdQdVd1B1B1V3UPWXDKqe
# DATA WYxKu2Fn19h3lGrvkWh/ZMIfd4VYxV0228qDI8aVi6hIcZh0oz1BV9BF2WaLRp1dE5GJImyQvUoQ1AO+ilmeyKale5qNzlNjhThX
# DATA v6FRakA6IgYXxBTCbHtNCTweKthI9ktdXpBMuwiZCxNfUM25bZRSGqqjnXKhXtuFcYSDKjt3fvqR+u/Vvb/6C/w74WA+vrNfoHK1
# DATA OO1ctt4inB6qAnufHYSjeDAIX60UxoMZTfvTV6sFSMa9Gnz+U44KT2NNXD7WePrHs/39KJVxkQXIvEf333/VYOM7UTzYwRtuz2fP
# DATA D0p+k2nyb8dvCLT+DZb/yXR450KRAEQAhyb5CELz48exQOX9UkUHic5ZsUQwKojgBTT1ROiQX6jqDDTxppDnm5K5rGuQKAlBskUB
# DATA 6TkTMg1Zuvr6OnOKMzjurbBkPzMTDUikzcnT0tNZJd+9i5EFjqs5jRyIfagEQMnFlrzhGMtA8JeFvECH06lzOnXb6NTNibk4xTqn
# DATA WLdE82c1y+KmKNl54wnaKWto5eNkpOzu5yXd9meQxoUw0yrtNgW2GIE3G3diFTTmd6zGqsWqmEY7L0mXR2styNGZ+/qVew8xNFHX
# DATA oiMu3nAtN/UTGbeVYlpGvoINnDChHhhAoG6wjFNkFf0pC9RLcCm0fD0Z8/VU9y7EYqE1pdTmgNjyrCcZ5wllK4pzBG18SkoM41pz
# DATA CPnIX9Lj6ETPAFETWS/0VOZhGqlWKfVxun+o7CKW28uUbtXQqNP/2BhSnjakoFgHvI8oFdN8WKgnKodi1rEoeT/ByLnwSKc/g26x
# DATA 1h9T5krJ40lDbqAVPLAAUMVTW8hRhTOLgoxLKPRJz40+ljErMSLMoGJ6lTlLkK7Lkfuqi5ccUb06NxaTG9NkrNgGXFeSCavJQf0s
# DATA nY0xQmPLMfScqa51oq7V/0/DpwJXgFXI9gwmX+MjVah6cAkPw6PMopIBSGIPX7X3JGJHpo4bg11DyxRjELE95HDdiqfrks3vx9s+
# DATA SSjT2hgMQ65zNG/QCX8PHhTPsu21KiDToPJ6gUJDZdEuihIWtsZcciwlF3apC48N2UYJyukEiAydhj/pCUYmKKdZNwzoDLNWZkw1
# DATA ptppU05lA/U5g+SIvb7zkDVRBnvxBc6yUccZqM5A3cZAdeboy2OOrjQzb7iwsr3Av4gwG+TsVGkx9Pe0zwMSbBVloWaPsF6PQmHd
# DATA VPnl50tN9DSgg7WVQ3BzvEXm3mvUQc+3VH0cLbfJq1me2+SljpqFA/62rL0sHhOT1t9J4JaSNx6NOjo6Sn3p3o8WTpmxB59snhVC
# DATA 3taz/IXTNQcB0xtptFb2G8pm7Gvlac4fbYyxwbZcvFlZZVoemHkds7FlSxoGJw32sEf1dMFgvvIGZt4ctRx8c/iK+brwxixGzV/U
# DATA 25ZKsUDsOpXwMVIvLlBEJhGZLmGbrG4F+Jhr7zj9Kk1BE4D71XuPhwL8ptw0NGRubqzlGyoi8kF+1sIy4KC+j6NkPKAW+iGveyAv
# DATA svkHq5kp4qLIJOd0wvOG4zRExdWgN2MtziOlOcqq9HR01eTPGPuYPejyVMw0mWFgJ4TMOBlLglmK6qpUaa+J2MMJGZGd6fqIPeD1
# DATA Bi+FxX+ko6cuykyaLXAvRFXiPEJOHk5YNTs5HNGUjX6Kh5BD15V1aWweyGRvMTYvoUix4yY7K/6sVvx8lXN+ZudnPrcBv3K6cHl+
# DATA ZsMTn+dxGKzajcR8XQV/Wa/80g9vPhvLvh1eBSdTJkpmqfa1nsIzzoIx/Z51yQB8m6cBmP2NgcbG6P+Qu0FELA8w1jdkjGUzTZjn
# DATA CqtVdvymHPerGcRqHV6mefxx9b0odTbb2G+/hlG8mDJeSzepwzdGTCjDfOft+I1TEdNWMPk80BdNPGunFUuwBWeaV/0V9I+iKhew
# DATA J4TaK2XC+kibxy3stL6S8aZPi25109jyRo6sAxtSx0B9x1wcsTvHRo1Pu3nOuHw3sbvvpWQx6WUaO6obMKnf1Khk7iAmEa9ZaM/0
# DATA 8wuoNmsF0gEPwtmI5kNYEEineUa1SX8XcBo2u3iNwKIMoWefgMwMhLT0MiXvPi4fxGTv2ItkbAlFzzpqNcOT9Qh11KGnqJnY4BEK
# DATA wOYoxYY1nnXwjE2MKF6rUIbSJIwVvQks6XAsPfVceWYOFNU7ZptIchlruUcMkmeRi5wVu+TRHI5pCYeJV9jmQUzMtOomkeCj1MzP
# DATA AyfqEJWMMoORoZ2pwvuYUeh0TvaLNmuygNmzNO7AyxMnFjL7+L+d/Pr4Dyf/CKr18Z9OfnP87fGXJ7/1wM6mH/71+OuT3y7Ss//p
# DATA +LvjP9N9f3/87clv6e7jP9DD/0b3/vLkNwWPPn1HT/7++LuTX4GijaCFpP1L+vvr46+Zo/0FPfIvdAtI2n/06C7wun9DwX5NwX6J
# DATA p49/R9H6Iz9JQfyO/v4WWO6TLxxd++ZPCKkTS4ZREWQ5QWRp7hT3VR1qpgDhDXgZmFfLH6oRItQ2bUGQYOycIjNuPIgUL0zRrqj3
# DATA m2ioPbPBMqN1LUX7ER6iPihy6OzcfC/rHq4anm2VyOURs1WtSq2ZHl/gipnO392Owqy7foO+cGVsRzTWXyQqm8JldnWsRzK1tWJh
# DATA UveSsrI3KLQLJ2U/6CfQqQ8BMacxdaTtV8pgdjspoiT3JlRuC3vAxedLFgt1UgfR4C7i2udtUmTfpbaXKkylN9SbU7apf6stmKw1
# DATA XRf7+tTIO+y1G9bPOaxrvPV2o/nL4bm9wpH8IgfyjcbxrYbxKxnFpSaapGe7fa+1qVwGoNqkUbaHrkoed97K48PlXJCdlJSGfZbK
# DATA CKd9SUMPGyH7smQrq880PQ+FTDvpH037w6zArL2Qoc4NhSzGULwJkfqDxDPRFfCuZi5zbEaJJ61mOZy35N3nH1mgOxUyMSs6yxKW
# DATA 6lURUDpNxmRt9RUFdxq2kWFywE6shyxVBpBN+dWJU9Gn0FnagTPC8aUdX9rxpS+RL73RkLLRfGVDw/dqbPezmO4XYLk7kLQDSTuQ
# DATA tANJO5C0A0k7kLQDSTuQtANJO5C0A0k7kLQDSTuQtANJO5C0A0k7kLQDSTuQtANJO5C0A0k7kLQDSTuQtANJ3xiQdK1SDYPgjCDp
# DATA XrVX7gXPEUjarDhvRI+28wMu1iDo18uVg2q1/A59//l8PkZBawnequn5zVo/qNUPmsBbNfOPdfxuo+vPPzb0a4FXoUer5aLf8CpV
# DATA +uBVm8VazavS/+m3RrHp1aoe4Fl+sdrkaxXcHnjVllf1cTcul72WV2sWK779Vt4JmWdbVbtBWC8vY1stqRsB4tM48CvzgLZ2ve23
# DATA O8tCqS3A+GxKWjWPDJZwLYBXPau+1TzJPAqDRnshhpVK/fwxrPjVLIZB9YJj2GpdQAyb9SyGjfrFxrDaqJw/hlVuEpdUyjVqJOeO
# DATA Ya1aubxSDvzm+WMYlIPLK+Wg5V9ADBvNCy7lbUB6MghpkJ6MZxZIr1UL/GorD9Kbx+bxlXAepNfrtqIgA+nVwyBqNA1Ir9Nod2mO
# DATA bkB6LbKOq81LB+nx9s/iOuu+VJ3j031uPbTIosu5hPxmftajM4FtLLhsKe+x6XGnWOlG+7u5kOcIfW9HNK7HYUHiPu/8rrLrW5a8
# DATA Gc43v36vQubJ2qZraiVtvrM/t2olHcF4euNRznI3jgUcMdC+cGwMK265BFRb5oBmP5wVnvKCLeL5VG3KlwYKw/JKNLC8snw71MIr
# DATA Sog12azWLJ9MVN0Y7BImqzjotFZD97ISLthlsmYWsVjbVHKtaqSc3esLh6cCqPUrp1FZQW03H3UQQAcBdBBABwF0EEAHAXQQQAcB
# DATA dBBABwF0EEAHAXzJIICoC2qiuMfWaSHEoc8CJHwnBZZhK9+V/ODTYXtSW+Lu/7SHH4uoLXc5EBGP2FPDm/pKcftpuVAp1Ap16iPj
# DATA 3nwPqW7b3dWPm7vv8utMRdwZFWLw30a629tTT1i93u7d0dpcAkBOj1hZ/NR7ZJR8tnfvmX6D9GR0Rdm5z1R3Rv+BXmfPMcY4Oraz
# DATA +1kuJ+/yIWBtK3KG7s6larR3jxLExy9hjPK8Hc2Pz8EhCSU5+akwfxQ090oKgrfL5lx+GvrRLXXeDx1FViv3aNRlCVk5ZUz1URh4
# DATA j+TQMZIwpg6WMXcmYVO2eIHc+wv19l2x/JeXzSkpmSb7+4NcSgoxtXPUIkkSB/pTfP/YFIECKiZ7XCu17Z92oPOI5O4W9nM/vU2T
# DATA CKrYCQ1ZEWXMqHMkhcavobeVX/eb5Ver1fLd/dI+3Qtj8Se44T4b9Ts4tVBQAco2dFze1XdHz8bJCIJt4eBROBw/SfLPlv3FZ2+X
# DATA ynVEiBIyoiLa2Udg+ovcDSW9eMQrm7iTPVA78ikZ7ywLsUHFJAX4UDKTBRMBd9zBh9s+MxuTntfkIuXE61++37zLdXHPmsigpAvV
# DATA MlbgBAAJN0rCde1zNSdhZXyNYNTV4bOs7t9VVeNz3QZ4CjzFdiMuwvsP9g7jEU2sSnyqnOvls+kvfqEuHkbtp/HU/kl6iwe70z6N
# DATA 096bkwnXbjmSbo3TSB9nkdSDX/wC88H7DyhC4WEY0+yPsw/99BDj5JLKvGUrSsZWI5L+URrK3c95tm/niZSRxDlvXiweXxfRI1Hg
# DATA gfShnOJuR15E0zTdNqnfMVPZJV0dn4+LBzSty3V6KDLzmAx5u1YsKVBVCkuCxBo/PWKCsp7jrH1dWr0EIz41c6jWadk4LZtlWjb5
# DATA g9ZO1MaJ2mwqarNSgPyyxG7exLoLj65QmxhFtmyLFr65PgG1q1AZF1OALj/BB28HxZHeGcaj2TQ6TcdaP2s6J3PBSC4r1fB5SWjZ
# DATA G6I0oSvrJKz1MV+KNh/XhWL8Eboszu+EhTOodHgBrS8rTVycFIDcn88Ys55k5YT5kc1SXrKWvOEpUJnvzGeE9uBkWWFuzZLOD/pz
# DATA 6tbr3+Vv/i4/n814sLLVuyqbv6uSexc/WN3qXdXN31XNvYsfrG31rtrm76otSK3fC7Z6V7D5u4Lcu/jB+lbvqm/+rnruXfxgY6t3
# DATA NTZ/V2NB//1e07xL66uYNrxSXd2evr4AYup6qBCki1YiskYb6vueCloJR2doKicdmIyQmD0Am8yT9CGklia5Lk9C8AteteAFPBw1
# DATA QNGKRiyk6mEHAQctQOGhIYFZEaOBarn/1EP/yjADS/bLeNszVSkapjBv0IpgGAQRpliN2+uBbSBl/vyLCTloq5s6rZ86uZnSizlT
# DATA 2hbEeu2yoLy5K9vndRkIT0t+84K5nbZ46VJY50qcLGsI8slD01KFiwKZ8TVY2RsgjvqciAVuKG/uZTsHtXElXks9X5YTO5Q7NJmG
# DATA iiZUkoyhdV8ptIYTFrmCY5SMITxNZhXZV8w/5bUXEWsdyzSet3ZBhxHzdN7VVMADqqAy5Uae0FMhxQN6xwF2IgoVaB9sMpafpJcz
# DATA Iwe6fFoMfftchNnHmpFz2rFXKZl+PZZSrlo6Y8kZS8uMpVxX5dzML72beaWRdf2a6rrmU3UOWVb6CB6AEd3Hm5EyjfXxBE0TMsBz
# DATA jWx/RvNjdjVPIqWBvSDvTc3FKIBbyuCJmuJzHZpzLOeshkURdXMfjau6GfOIRKVr9JUxbCa9nhceJHGXVz9HSZyyS3yiNbWlO8jA
# DATA 41nCtKJbyXtMQ7TXo9BERD3ldVI5SozBdyBxSXn/IgI5Mlrg1LPM2ik1+tlUDDeWkQPzu6uJcIhxyXtf6Wx7w7gzScZ9dsAofFwU
# DATA dtgtj+cpB6Bbje5ruSc+c/eEbGuMlBq8zpTH0VTMiDSTfh4k2MgyBc1XNuCNQ4YaWt2eBuiVvPvITAo6Ho8VeBtBsEvuroeFbVxl
# DATA 9HYod9ll7uGMBPriEXJHo98l3Zwq75Dexivja5L3QQi7RrjF+4lRncdVNreoJGAWSwFr7DyVulTyaTJMJpPkUOl7S/XnVXJdNFz1
# DATA PcnEEfZ1JrMONGAYgy6+q+wQb5Y2YbgbaDoVFQY+RVlel563WJ6fPWNY4FkA5AzIouMpSARrUSxQpQifYJCa8hDWJ5PBNiypTWLS
# DATA wKZeKqYh3d7DCXU0BTMOSnUADlEwAXjR04jh86h5lI1DKSQmT5NluY+qPACJniIzG2FgxppSMk7nEyn21GmkoDeknvPKFeIjOSq5
# DATA MJv3CCPaPNjkNtJavW5RO44xzK30Kq9zIucXSkwprMm8zK/Mrzzna315Lf0izco0vot9DS+XSKPJWFjCLOBGdLFv4wWTR1yyprJO
# DATA 0elYnTBaysW+lZdOsO97dcPMv/DObHBOX/yLO/vJEJf0tm6STFKbb/nPx9+d/C2AlCf/yNzJXzLh8ouT3x7/dxAlj78+/moRcPnP
# DATA TLAEnvIL7/gb/MMwy2+Ovz75W4/Rl1+c/D39+bUQLlXA9CLGWn5LgX91/GdNr2QwJt32DSiXX538A/32R4ewvPnztscy05okMJLY
# DATA FMaiUTLb70+ZkSMy02p4HcRTqGvIKWIzEZuNtO1CphRGvZDhrTLgswWTyswNGBSYhSGfQV3Lr3zMOy6oL4wH3idkMbIR5UiW2RxO
# DATA 9wJXjbFcWjCXB7Tkepla80ddTQV5lL8ZldXc+lDVXAxvF0mzJGOVhRTUGqbsNaEmMXYkyw1K68JBlvfV1qoBNY+j4mE4eJqRmsis
# DATA Bm8H+B+VLNi6nRDHjWiUnUCeTeF1wi5GCAONGkURGflYgKd6ecRzA0VBwvn58QLJ8pSat9osWdacrotoeUoiHM/SjfHnGeM1zPKs
# DATA Q/tL4Zq9smH9ckb1jQb1bcb0KxjSpV4uyQEzoF9j+7kMwuWSpHo0D6VPzJ4L1TKpJBexLPA6Z4hsjzsYZ5FiTu6yKPPGZ/XwJBFQ
# DATA oPRNbaybc3xDjtsoh9rbBG6Zc3QjSioZRvuT3d3Y6ucd0hwba8CifJAKFdD7cZqZUDLyk+WGXd49ilkMQ0DQhPGI15YM7RLWTiwv
# DATA UJ5hFBovZN230JDKt9qNaIwcxmQ2HPYjjkXosWnCG+x6kaNdOtqlo11eIu1ykyFmoynNRjbxVZv3Z7Huz23cO+SlQ1465KVDXjrk
# DATA pUNeOuSlQ1465KVDXjrkpUNeOuSlQ1465KVDXjrkpUNeOuSlQ1465KVDXjrkpUNeOuSlQ1465KVDXt4Y5GWlVguD+lmRl82o1e49
# DATA R8jLJSvP28IvaxWvVq97lG+eXy0P/HLg+Y3ye7VG02s0B5Vmxas257iWdG97EYc59FtVr0IZHfjFJv3d8lr1Yi0o+n6xQuEHP3+/
# DATA 5lPYzWBQrxb9csNrNjy/0igGdEutWKXXt4qVoFhtzJVJEDXa3UU+YJWi3fjUD8rFoOxVmr5XntaqTa980Gi+U6vmw6h3mt1GZTGM
# DATA Zs0LauVPi5Vyo9ikSFVqRZ/ygmIUIKbFZuMUsqaJ3AJHz2/K6zrxBLOlDhd/nSPhdbhofam5EwEV5uLbDZq1Wu0MtDyuv5qWJ03B
# DATA ouW160FU9Teg5dW7UY6WFzW6Qaud0fKCXh22taHlVdu1ZiWj5TUbNd+PLp2Wx9W+uN4wYO/+nG+aigpnLz+3AtC2QY6dJolexLmp
# DATA fF30/+EPtfC7p60hLDd2VsHfrFieTuGzIXvy4HaQvdoiZC8LZgvInnZArswjO6dVhiqMnap/tseownYaGwNmEFuxjUCP3WqBq7ya
# DATA fZfla8HOqjXmxCk5YYh2Dj7n4HMOPufgcw4+5+BzDj7n4HMOPufgcw4+5+BzLxF8jtOG0whFbfNQGl9fN6AxgkhyiOWGlvannqGP
# DATA oTcY7N3bGSzwnVSKd3VH9joF8+xjmdb81MOH3duDfCXjmr9b+iSJRxTAR/Qf+FB3jXn50S197DyLS2n6DPn60a0fLpxIVwHcxmdN
# DATA inpgdijoUDX4SbOVnEK4O1i95mC1O1D9khyo3lYv/HoPWrNfMnOlLeKIBjktzP0k6eJsscd+QnPMlkkSCGSNzvZ1n89+Hs4o8t8X
# DATA rNW+7CD5Rau2Lz+Xv1S/fYNj8pmf1uiHRyJQh9LWspOqchiNmScRRSFNhhGEYPhorVQ1PgGv3G9MZBHdwPz58uzkeAEyyGRrZo2d
# DATA 54zQM4UHOOn14JjWB5pF9xCBS1XjV8wfPt9GRHyhmsiB3DCzTq5HrOY6TrOa551B5QyqJWp0WYVygjVOsOasdtRKe+1yhGy4T9fN
# DATA gCwp0a5gDYx+Mk32J+G4b4mKX5tu2gUALGlc/qGSobFGry01i8UYQCAXKFisxn49mA/DMWeONeYvU769ENXiD1neW/pGqo1QSEHP
# DATA dwnCxW/BVucXjbzoGeWjl44uXD6YRYvfHaWzQTgV9fIjlbxDJHRMnXjPo/5uMLgM2eIZaypNNXdmxhrgc63hYt8biPI0JL67nojQ
# DATA 63GOhr+LfRfTHx9Gk5SlmLBSxXx7kYVhtlExjMmAn42pQUYXrEbdyDrROQuaijMED1YYIGJwX7BE9BxrMpuWSZB5xyQ9pLWCvOGR
# DATA MT+ktzE4ygwAaSuqm+WgTFEekwO7/qgmdJSpT8mAJieO0hXSUh0AFrWulKVLBVUgFpfyHkPgOxp5DF4ZdaigtPxUT1EPKO8LRiEr
# DATA Ub2zljTFwtOR1kriGdFk1m5DJJ/LhZnEqCbJgPHFMg6IxtFkBiEvT2ea0fFS7s1IXmAWu0Olm7oZ6vHFmX5YBoWbgLgJyMIEJG9h
# DATA uimIm4LkpyArJxbXraWpeB3MtOiHY4YNh5hh2OLYaaR097QU5JxYJKN2tDqkQh9FMpmxdB6ntgAkxsrBIfhJM8GFzEs8SoudUVOm
# DATA votK4SBaovS4qdomp3Z87y1e2szi3T7KZkfMXW7P4kHXaPGpyLCjcdFtrA6PWgB6jd6W1X4GVuGTsrCUBaR/zODZ5gqrCPSZFcM9
# DATA myzOyu4VGrqtpOQh4Oq9ZgsBrFL1+TXZGKFebt1helb7qdcS7mEzww9r8Bhjqdmo+9i2TJQjd/52mqCqwwxv86fVd3YG8bDNEcWH
# DATA 1fdRx5xgUxbd+aZ8zO69I2m7N4cp17amrMbbpiZGlDWGZq50sRlYmr06I51ZzuGka6anvPlBJqoqH/P5MAfm4p3UpjuQnQUysZ3x
# DATA 7TXv6dAkYz7eJlOhHFm99yhmVlM3YpgQtdaqeAmGSTodHCn4JX6ClWik2HmtRnhd8WgqQ2AkcpjYJZn2E6UnGgr0XIvHMlB8ZKRm
# DATA qeXytFi7t5UUpgfLTFmH6qDW1WZgfYsM/JDmxAP23ceTDk0XsyzEHJU6BqC47I5OzXLgKaFu4RO1RYd6sge8SsC2Me+thNk+TNp4
# DATA hHq/SOo0FcXTVBbNFAWMy+IisstqJVvmV2ttfpkmJxn2I0h+UrvYj0xWwZvA9+TzyCC4JCNL3oc0ZhY8VsmLyQg7Uv4nBRGj7lwo
# DATA cbJbRdxhmjNPwwZj3KLuRWSV6Xi2zKjG2oxSvZhk0zvw44g5H4+sWsWvpgpxSLFM2RETTgZq9VT7ZuBEwDa4EFq1stLF02z8DO/f
# DATA /lHmL4ywBIg9+ULOBXCM+zxuh5DUZXQF33StbTLYok2+BxAd+jRqd0VKdFEgV6a22ZepuQm1TmWktfIWhekRFvc0EY4eIZtfpIc5
# DATA P8UWSYHxsmbk11nB/MrmNey9hIqYxshBdMRugqyODeiXzMJR3l1x+NHslpoge+IyYw0ZQj08O6z0IqpaFBVrC+rAOJGTqDpK1oq4
# DATA oEAjnMSdpfmWH4hlb509EJsrkg33Pkj0LjitPM0mmNqdBqeIKklFidb5XTqNIfaiOCAyltg4mgLNa6PE/i8BiXnHfzj+0mOsF+hf
# DATA fz75L8dfHv/5+OtFjNj/c/zV8TfF4z8BAHbyKwDI/g24sJNf0vV/Pf6W/v4d/f3d8e+Pv/NOfi2hI+ivAR378vhPJ785/ubk1/Tv
# DATA b/EmsMjozRTGlxTClxpM9ufjLx1N7DmgQI9k5Qf7eDpKpT6jQI+jZMz8Rgas89BObU8MxG4C5XP2NmKgsVzSSgyX70IfnQmr8xuo
# DATA B4lFQp6dx2upYm/DXGJ2++jI4cRsH4rqCK6aJpYvkMvFiMUjaw33TV1L9S+LLLHRFIcATR+LrzLSRZOL5ImFU0EU9MOUhlNYsGTp
# DATA Jr2ew4ltWmoXzhR7EA46WHWMZAHsKANUh0Peac9LIANeJ/F6mEp4zIVjuT+zygGS7nAY8eQXYwmvI8Y/j5i+4XXjaLoEI3ZqpVtt
# DATA neTa0vUxxE5NgeOIudH9IkZ3zRPbelB/KRZFrmpAv+DxfOPFkK1G8ysazKVG2nmQbbe6/qZzGSgxO63iGFY7OPoJPYfFh3xCkQIT
# DATA S11YWCRak/R3wWAfjFOhKnHSpmH6VO1VQQTiEU6O4RifypLNUGIAGMlQfQBel4I1dTOyk1QbGdY72iYAfCrBRjvYBFjbislAWGIX
# DATA zKC7EE+X2QPKGmDwEewArF6lTykwE48YznGuTVS/BtiljT1ks+kkljJLRp1oMkodR8xxxBxH7JI5YhuNNBuewNjQOL4yI/9svscL
# DATA MPEdTczRxBxNzNHEHE3M0cQcTczRxBxNzNHEHE3M0cQcTczRxBxNzNHEHE3M0cQcTczRxBxNzNHEHE3M0cQcTczRxBxNzNHEbg5N
# DATA rBNUFklXm9LEer1a1HyOaGL2svO2GDE/qHrVVuPTYrVc9Cl/GtWiH9QHxRqwWv6nvl8tBp5fq3h+ueI1KsWGh7twh98EBiyfdd1e
# DATA q9XoLRDGAPiqlVtehd5Ra3i1VrFFFypes44gAy8AxsvzEXYLr6u28sEG9Wa32VsC5qqWLTBXpRUYMJdfzteHdq1Ri5YEENSsAKoW
# DATA 2au5WCVqy8hglca2z1v5Uq02vCrlQyXwmkX6y/eHlZpPeeQhc8ucxasTYpci3VkLgn7QaM6RzswDC6Sz+hk4ZdwyDKeMG5nFKaN6
# DATA 1GiEG3DKwl41xynrVbqNTt3ilLXqvUbGKes2O7V2LeOUVZr1ar1x6ZyycTQ9lVKG8UXftwHmy3KUVdlNVmry8hiGtN1FEpgJWWPO
# DATA cjPdWvB9L6A/lYCdjjk0l+SohKAivJlTTaXKONYqZro79/ZKjX2B7Mabs23E87QG4aXTVcjFb80QnrtNu8AcssshuxyyyyG7HLLL
# DATA IbscssshuxyyyyG7HLLLIbteMmSXsjgsDlc3PEr33g+n/VJvkNDEBmbfR7dwGItS/wOYNHfUNT4fhYvylaZZMFSp1bD1+dGt+2Oa
# DATA 4D2DizIaHFFu3EbQtylXejORC+PjYT1L50qdteJVJJCygNTSh7lCdTgLGmQIUo7dhHxIGwdUzBks0ftzlC137HjbY8fuuPGLetz4
# DATA LHitG3AMmd132t+1nrIlAlYm3kuPKi/ha92Uw8vP1Rm+ywBu5Y9bXzBpa64ynBWxZTlSs0PkKqczLAjkGUVAXqmucHb1q/fe4gk+
# DATA 68ppHTquPhAKHSm9OTkIa6rPYUhPtJNDnHaO9mcDyPdp2bkh5ESTHtTwu7MJV9BwMtTS9+pMPL9bR+A+2dYxGb+8bVZHQVPCKHt6
# DATA WCRtsxbnFH4ijzeniGWCpdYBpw16dtwWcKKyHeHFXbLJZpO2EZ58SY56WmE4u8rZVWvE2uzK5XRdnK7LtgbVGtzW5ei9/M0oOUT3
# DATA L4oD7XBfNNYguaEGNv/q5cQugK7FKxBqB4i+ltOG54k+Xf3xCHoLkZJhMW4xb+fp/u4cCWjE60AZaEcFYbop/T2HQ6JEU5cMPZlh
# DATA zPK25RL6bOpZZEuOGEfYy5n9uELOXvwQAPrYgi1jbHGlwX7n1Pjq57N+VV/IIFzN8rI42zHGdh07ymsizJ4SpjTBXZ3p2CCjTomr
# DATA etREVX/P4cLWxtNfE8s5gpJaX0JrVU4XUSPnqm5RklCp7r0me01VPNUao63lm12S3iU+kBTQ+KuYrXckiPNRoCxmk9W+beEjpU+v
# DATA EC8hmr3RB3wTrie7AXODZq2U6FksKi483KHH0S6oT2fUC0GrPJ3t70fsgQYwglcmVAeRTICxAFSJVaUxCnOgIwAqBprGJQw09o2r
# DATA dgcBFTLlZ+yPp6KBHgwUgsN9w4iFAhWM01RG8m7cY+mUqegPsbKzp7byRiY+IkcPaSKOxhJ1okySiGWV4WlEZLxwTHUOA9ymbKcX
# DATA xNjNjWDO3HXm7kpzd8G0cRavs3hXm7A3ROHwAavvQbO4h0EmHrGM2XK+k+bLZlKAk2gYM6KjsEp17y1hCi4MNyxstj+Lu8AZZgMj
# DATA hUbttTsDgJCHt3kTOA9NWBA4NPfRuG6Yptr3xEP9j5kTgPFsktDQEU71mMt2+JAa+AwmlLIDwv1JpPGVi0Om0j+kkLo0VJvkwFW1
# DATA MHCyNCDEZdhzFLEmnBdOUaEpwndtarsmQ0bPeHsU3hEDakC5vmJGIBJvyQHvb1IMTs3PHWuGFzZyCijkWTTpxNjvmIOgSoZzwbBo
# DATA nyVUqLxkJe9tcLa4G2VvGkO7+rC5+C4GmIBYCXfde9GU+1lOBkybcDrnb8PBNRNZjw83gH2yLo33tRyl6e91Ij/ErE2zd1TfD5XJ
# DATA gmjuaTARHsH6IxX0IC0wHSM11E5tdImZ9AECQ095BBNMbbTkkWXCQ1IblnbUjTuhlKDCZyIrF2q6hTmLntGYNzhal8oP+EixMb8Y
# DATA X6LTeZ93eqpDIrNJAZ5kVhgf6uLn6aMi5cSAnyjzdQQlPiX+aTHSOEl5pcqS9ziKnjIlBG5Z5nkgL/lWVS20YmWOL8P+U+GGQG0R
# DATA DmLtKA5TntSG+6MkjdMFMgcbYqfpfD9JqGPi/My6IG41W5Oi2aetx6AL4URbbm7VGODeZif2JZCh30f11ftgqLmGqLqi/66nKZdA
# DATA iX6Qc5ajzVJ5C132EkjR78VTnpVNqNuCEKRAIRWzhntOEZi8BFj0w4G8Ex0kpzZrXDzN6l4CKPo+dUC6xaOX6hp9XS5SeIsm3Qtm
# DATA J7/o8zeLi0NPTVMbi/NfAcE5/vb4y5NfHX978o/HX3knXwBRQ1+/ostfn/x2kYzzz4y6+ReG2uTvPv4jU3I8+umXx787/urkH1Qo
# DATA /zO4OHTtu5O/xRP0qt/SL3+mF/7RO/m7HGnHguk4NM5zQBZmMJvRrhVGFjy/QHoUZBuqcIF73G0dAsp9qCyq/YgVg5/C4Sw44alm
# DATA JTJklAdRMAT3B+sJOO9FYY/f4vA3uTkmt/erpt9YhXF56BtJWtYtct3p8Txs/laMHOZGnupN+kfT/vAicTe8yZamPX3U+C7PCIDc
# DATA 462YuN1hb04tsQvn3WCSm7Qxx+R6pj3W2CmipsPcvwzCyVAtTWWTzzgVV/TCHmrRT2fbVuYSVFrUi2FaR6YLHNwL+Jv19W+18ZG1
# DATA o+vC3qyPuSPeuEF7i0Fbg222G6tfDl/w1YzTFzlMbzRKbz5IX/4YLdXPJNoMyFfXFi6DVGPSI4TkdD4hev9FtomB7Yl+MtQwGKtM
# DATA ZKZLAxoGu7DLCWUKuiFSpIqx3ElmE2FTZOOrTrgcZaeXIK84+M24NWqKnxuDQ+Nc16O3GbdTurE7G0R6SyQvYcGr6KXjqBNHacHE
# DATA P2MXK0frIBbXa0SdbdiLpkc5V6BKB+N0GRPNKOCOJCqfIAeocYAaB6i5eEDN6QPHRnOOTezXq7G/z2J+n9f6djAaB6NxMBoHo3Ew
# DATA GgejcTAaB6NxMBoHo3EwGgejcTAaB6NxMBoHo3EwGgejcTAaB6NxMBoHo3EwGgejcTAaB6NxMBoHo7k5MJpqLap2zwqj8XvBcwWj
# DATA McvN25JoqpWmV62V+4yfqdQ8v1Z9pxpU8tnR6TXLwSL/pEYJqNYaP/Er1Xn+SS3o1JrL+CdcSvlgqq2WV6lV/qPfqniVSpn+NLyW
# DATA /6kfNL2m5zcqnh/49K6qV2lVP6349aJfpTIEMadW9Ot0S5G+0U01usmnB2r/sdKiRytelUKoNj/14UWueTW6p1rPpasWNVv18iIg
# DATA RiJUJBO+6PvNoV+jfMGL6mXgeebS2ml1W2FnWVoVeoZKMSbzQ7FrauUgY9fUWmWrAtfky9GS2tztRPVO7wzsGK7Ihh3DbcJix9Qq
# DATA jTConsqOafe6vXqOHUPxaXbaFjumWm9xQMKOoU6iFUYWOyYI2tXapbNjBtQKToXHwGn0eXarobxYHBeVukXHHjv3KvRv8/u2ud1g
# DATA 8yEL8nQkjc2b4c12srd4WSyM66q0ZP2ULCwPS5VeXf7kQvOURWOAMjyKmt4/R66RIp5LMYUJy8gL5I9xjUqymzCubH+Ob63xqCAa
# DATA lGE+/VH/aguTrVceEFfSajYoy3zW5efYSzNiZUAOauOgNg5q46A2DmrjoDYOauOgNg5q46A2DmrjoDYvGdRGG4Ra2ufW7uvrRjOG
# DATA 3+hen09dqMcK6AOXdq2eSplVqfbuxbr32mOTePcu2vlHtx5kal44rGLJuYwoh5WmC6aveWaNOfngzg27c8PWyRd3etidHj7t9PBK
# DATA rclLOVX8BmoulOaywM3J4mvVn7gAvXRozeHNh1H0lE84Sps9o9ZcNrZcnNpcFA2UKndbVkkoQ7T6oHJ0X4LsnD5vrMBtYyrV7gTa
# DATA cx7NkaLB0SVozr07wqHmqfSwqVLKhr3cywSqL0F87gm7vlQayQRRvTnVCRo7ilC/7l6C7twjOUoMHyCZcirJBi5wKeXK2nMf4Kx1
# DATA aATo0PJkhIPJQuYl9kLNJtEFq88pD4yRjs80GXPKANnhVp0Qc2qWMgxdwDTXg1gS9ZkovEjAQ0J17rA+90alTF2zOznSGZ2hGsLB
# DATA IbiFw4gl5HELFqrI0BgMSt57cc80hwJwD4PFtqhUVEeIysTr04+TCAtWgyN5kruXwzCV6GiikFKr5TooKu9obPDminY1TSqwxH6g
# DATA AqDWQdGU+tKHb3CiTsRDJ5Me7dGQskoyQOeKPu5P3eQIJ995mwGNJywFQCP1vMTP3Ej1KMJxQHWKWyatcoeMO6fLxj/nJ48dctLZ
# DATA 75n97iz2F85i3xYpeY06QLyYbxai13Mk34pZ/lzBUSB6PvJ4L+8aiOQVywfdeDmNy+BDZiJHFw2HtOWgzkqGtDYp6GnTIxyrMtVB
# DATA Jn4snKKEpypzBYldDVKKancjiI1vTORh0ACwhU5DG+97g9kwHiUzmiIam2hElTyBiM04Ggwg7Y4xtK8U18n+GpW8H7VFbp8ME2y6
# DATA hpZSn0xShTlgno1+ux2Nt2Gg8V2cGB2LD2AXURAUO6q8VGsss4tNPj4/EvE2hKMUWuphyhLq0kK0xvMQEtaTde9nN7SXe/fb0oJS
# DATA Mi9TXoouee8n6VTbfyIuxOwfHeu7yCBpX2AvQfmG+mvYBhC2p26EqjrLhszH5EUXibF6BmerOVvNHhmcs/XldbauZk5ep4Tj+7xY
# DATA qeuzEmDjo9cWlBLSegxHOIB2m7SfzHlTYDcCAybZiaYdhyXvYSYGiFM4otJm0D5chuw0CC39QPZpsu+gF3e8lKb7HeNZafNWskwz
# DATA UDQXN9SA5BSL4yNr/LLWh5iMwslE84T4cAneA6/PEiNRnXFcpF2qdW5UUv6k/GTKk6V/zICI5grnOLAjEYcjTyv3UzIYWClYSoA0
# DATA i+dcTeTza7IlQL3cusN0lPZTryXcYWbuO6w+Y8QcDPTSaAx/aKKsufnbyW7gVpUcrr5nn80eRmbxp9V3ttlOY43siVgp+s47kqos
# DATA H2Q81t5CWYG2/XwYGta4CtfajJbnM5x0jROeF/zFHa9y0MqBOZAU7ww2rV+W0rkKTWacE/dNAuZjLHk5ZoPtAUQc4wmETFHvM7MV
# DATA 9lpRaXIWRGK0iJmZ1iClYWyYdCP2409hz8Lw0xacoJRsZyIckEaqM2KhIW1kT72f04Bbsv2rG/pSPbNNji2NfFJM1mgJMwBesdzN
# DATA jYiesZyu87bsVsWTVb4tS+jx6hLS1VgK6fGYfbD5EqJmzB2JeNyBfYFWZp/sH3GDhp7UdWX1W+xAswaC52UVRKRWE6iPYsqB0sUO
# DATA RmWlnL9s7BTc/IJ5uGnBPAwnAxaVDQdDXTCPkx7DWEc0qrFm6iEmeTSC7ufnZiXv/kESY2ZMeW/c+gXb9c2lMqb+BZOzrpolYnp4
# DATA 7vKwI35l5ZH1vVuWx1+vLg/di0t5/DUZLAsd2azTmQ1YTRaLgOokoWocerKqWHrUS/FKAs5j05BR8t6h1nVUoCIkMySJB6JyPORe
# DATA LBkORf6ZjIuhsMTopxg5aNaLz19QWYpufjE92rSYHs3a7fn+7A0WsVa9WTT6JDnKejAtxlXyPoxputudUUe/L0tRRj5ZrwplFh6Y
# DATA 2pRXnXAmdLxzl4Ud7Zvfib21aSf2Rjzp8o6BERxA1DhGVuPpi+J1fzaMu0UsFLLEuCoPHnVSNuwhLTSFZf5hqLnU2Tq/zdtDCZve
# DATA jkIi40ltm4AWMtxD5y6nxQSdqbTy9p9sY7TtP3NF8v7eB4necKg1uMXkF4ubl/4ZahnSjAXZoUtZLZxeDhPtufZ4ZSy0tJ9EORTa
# DATA /3H8Lye/Pv7dyW/AKgPGjD7/8vir4389/pb+/h3j0f7oMezs6+M/nfxmEYz2Xxmj9uXxn+jZ33v0Fwd4/HWBQjz+A31j9Bn977vj
# DATA r8xLbJIa3fTn46/wSXHU/hVUNLxf3vvd8b+d/KOjoj0HUG6zzYG3vCbTQ41dNWRuiBcLebXAMyPeZhXBxNMsAEBD4U5gGRnqAATO
# DATA gA50DLqBIrpSPZ5Mec8YnuvJEpZxCsDTsZacBmV5NAWx8x0+zfb1cRdx1fS0+QK5PIQajRbhINnPEF+8w5BfPs/hvtOLs276rXhq
# DATA 4TsujqEGU1qd20ANTWQE52xw+LTTS+vC+WnvCwbca5NxgR1dNO/v07hjppcFbWSlCQ5DISNhyCKZ6O7UnlbMbxRp/BlUUqKsc2Kd
# DATA rwLZVLIcOYnYs8iEWX1MYEhFJHgNDFbTBbba+nq52oiZa2XXBVhbH30HWHPj/wWP/xrCdoZh/6VY3ruaIf/CR/yNBvwtxvvLH+6l
# DATA IuaTbkb5m9V8LoPblk84D5KcIQY6ZlLdPkJIBTnDOJnJqySuUwE6pcMQC19m6c2TfqkdpXBpRRMsTXKiaaDOji2o6HXjnmG7UbKP
# DATA PEUy2ZDZNlHmGm+rwZEVMijYLxF1nmJsUmgyrmPCveJTw7wTSGhzccp7qNKp0Lh4aTZKp2IqIF8yy+GuopiBnjWdUQjDcDTr4fPE
# DATA NhKU5xV+ArZpJkfFZOSQbQ7Z5pBtl4hs22B02Wiis4lJfIV2/VnM+vNa9Q7c5sBtDtzmwG0O3ObAbQ7c5sBtDtzmwG0O3ObAbQ7c
# DATA 5sBtDtzmwG0O3ObAbQ7c5sBtDtzmwG0O3ObAbQ7c5sBtDtzmwG03BtzmB9VOtXxWcFvQq0e95wjcll9z3pbeRraqV601P60HxWrd
# DATA a1aLfrUyoH8qFa8ZeH6Zfql6foU+1YuV6qDe8oK61yp7lcan1Rpd9aqBV6u84/utT4vNYrXhVfxiMJelUatX6bbnoGd+o1av1pZB
# DATA z1qLJVcpe7Vy0A8alYNq/R36mn+BCStPYatQCir1wGv4Rb85LNYaXq3pNcpFv0Ffal6t7tWb9GXjiPnVhZgFPiBxjU+LVSrUIvKi
# DATA /j4FgNgOqnQhR4vjnZz5l0W9Rn0F5k5V4E484RN2z6TSVzL0m99gkByrGtTzLcAESwHAsPHk6TKy1pOHm818te/1+Lvuf1kOlcVf
# DATA q02qNxTGltg4bkYaGyct0sLGRUGzFgR5bBzdVKvUc9i4OZCcYONa3VaGjat16kHQyLBx3U6n3cuwca1utVWOLh0bh/Z3Ojauqo0C
# DATA MQn0Myv4cUjmnH8x+L5Xoz9V+lMPvm8HMceLe3dIU4lpAVuBEV/vA1bsoK92zO1pUlAu35135om7p9A8OCzwKtmKFTEVDcCrxp9t
# DATA ulRQqll54VUn+WA8vZ8iZ5CY+RJ2VWsXn/Zy5pl2KpMq9McPtMnPvqJ4ShZWJwey0z5s6pcrC/i58mq+nMn9gp0Da0yRUxLIVoLj
# DATA yDmOnOPIOY6c48g5jpzjyDmOnOPIOY6c48g5jtxLxpFTFke+A4hHFP4e7L2Pbkmbo4Tflu9QhOFsYBPzo1tPwglUaPkRT25G87rN
# DATA F6havIXNdDv+7m3Kjc6w9BH9N7pvnRJ/88f5Y3j88PvhtF/iGfoOh/MDvxQghOx435JD45nyLaS4TLevUXPZsRV3iNodot7kELV9
# DATA tMmdpXZnqdfoJV/vGWs5GlzQZ32XnLR+ZM4FSh0p5JXVzKFeObCqBFn4LDHs6EOlwywneSNW2c8OT47DI0ym5fAktFZG1snJjTWQ
# DATA 3xLV47YworogUOHVoenQ0RE43eNNdI87YToLlWwaPq2+E10qZS1u/VA+rr6XOthuknBG/0g+Pg8KyFlebCmC+GC1CKLOVRFBJKNs
# DATA ctSFDlE4OgjTTAERJyepeUFBvJOw22Q2HuPcMzYa4DCaNxFZyBR4DjnMzl4wampRyaNWHePo8JyODo+H3clRwYvC9Igbyvl1D+fS
# DATA cGUSlVb9uzjFUFOTlU41bIfJDGZkVjadWdqnmhuxSC7OoMsR6lDkqtnMyYwIWJWwSwTDgILqg3uHLiJTplZ6Dnw8fIb6AX9pWzNP
# DATA zqVOnSXgOSiYDzcumEdU1YtwqxxBA9xSDuWDzQUqkXHErYebjW4gDJJBwVF/hIajdUNxjhCKVVAMj8ZsGyLDLTUNERzA2paMb/Gg
# DATA n8xYevT8+q65pFxZKZ25c3tv087t/Rg7Z6DhMZtYysg0QaE5H3YFTpOxbjq9eDKEOOls7KmCSSYswca/inrJISVqkrSlu5tE+Mq6
# DATA YbNRn4wqqBvYMh7nKZJczK+sRKxBcssiebK6SMxwK2XyZBLGA9FLCcmsMYVC36cwTmC/JZLDXZr2wMhD1TQ0zEmomoPSrAZMWCvN
# DATA ZEoSmdibiLAMjkTt7dwFk4/+zW8rjzdtKx/KnJQmqPGYqrApGNRuWM40dZctQjCseRjn6ShUPcYpj/eY5oNHi425CpmVima4Egmf
# DATA sqg1Shee03MXxVyMX16t4xdBTkQ/7rxbzru1iXfLrmLOu+W8Wxt7sVY6wS7Hu8XCWwaAF3r7SSKieNq3dWP1a9f5vnCkwbM9YAtO
# DATA LaGbYsOI2oesr+W8TWp5htFMI+y/54mqWijd6Qx3ldtLN0yZlKIUJVTzvOnKsivG9VPh3bUT9NzoxYYxG0gV3lY9DHnLq97IG415
# DATA 63XJX+0g4xUk1PJElevYqJbl/WTqRhMz/eCCa8pXhF7YPd1XPd/rDFf7sfxSwA4ECiyOJnR3Kcjdv+DLUhaWcRTKphsK4k0tXzjX
# DATA y1pmEsqPosCHi3SqZPeVbbpkl6SJx2KejWk8nMqG9DsSxDkNIDFSMBhZ7c1Ws3wyEferEGPRDyyoRA9Yr3GkvbQFmTGwDcdekXA/
# DATA jGXXFbbEC0aKZg8lz0Dusnpa8rjQCjz4WUAWFq/MgoReZaqtY7wO1tQ4HgnGCmGSRWwkCLGgyApqODQGScf2kTRPEeYLoUBpryKm
# DATA s33wa3mnQLaGqaatIy1ByXqVmezkjC3UI89sF9B74sZsw2i8LLL6hTc8s6HGmZ7O9NzE9HS25otra660Dm+gWjWf6DCnCxbNsIFl
# DATA hr4Ns5NjBQr5JJJlwlRbodlDLLvEne/NU7e++ZKv/Lec07n3GvWg8w1LHwtEuOYIV1NO+FlnFuVCOOBv8yLc88f1pJl2EkwW5F1H
# DATA o46Y30b/6t6PFk778Q4+KsQFcXPrKf7CadlAWDw7tqLtsTk4+GF4xNMX6Dkbw+wBL9nJ5GhkFgXhT9ynkMZHsrwocyfQCMfhAc9d
# DATA St4jXs6aagtK3aPsM9RKuIzFGccGz/xaV4j1cLLSNK1jo0owX5nefDYeINQ0foat67IMKdX7yuEeV248ZZgyqlAH0WB/Rt2FDSv7
# DATA 55Nfn/yKsWQgiH3Nn/8EdBljw34Pohh+Ofn1IqXsfzU//vL4m+OvgSL7N77w+5NfH/8Jlwre8R+Ov2QU2a/wHTfw607+nv4ARPY7
# DATA eh1AZl/Tz18yyuwbCuBb/HbyBQXzDWBlJ194FMaXdOHvcRFoNMcuey6sQ6SNp17wh7Bcua69r4JIGk6eYpUvHEUFuD1oVjrhueM4
# DATA lOkPBhmaoeKoNK8hQS/Dm404MNYmn8UDZqNSiw55NydNLMOpQFIjbNWnzmwttUxg0pEMlA5aZtuKVodx1eiyuVK5PHJZN5ZzmKm5
# DATA 84fqClfUBXoZxj1zJ1U6qYmTC4aX8Tw/TnkDApoD7wzTUXUEs81K7cIpZrqz6cX8XDgQp1La6UfdmWwTGQg7HpIfDHLmXsxjtVfP
# DATA D4rDeARbOxxQ5cY+krva08voDLHCJhEFLCCFeIQuWMxAZRlJmxwYfPOmVXO1iZNvateFL1sbeUcvcxbAhVkAmlu2/cD/UjiIrnLQ
# DATA v+gxf6Mhf8sR/9IHfKmPucTb9LIb0Xwug1uWS7EXyRw9FY8UU7i9pJfft8fZMO1TLPd53QSNLsY+TWMZMeJoGI454fJa9FFyboBq
# DATA J6hLWGrRyCTZr8kjrtR7z4izpRtiyzjnVKXwKDtmeJ0M+ACCiLvsUBsGVAQpYul1ceAHL386Sg7ldERXbS4FNmoccVH3k9kE7C9m
# DATA UMXteICsgnXHoBUajxg3BWNBNBAYz2XOECiQ0yhZDp9yHDPHMXMcs0vkmG040mw05dnAPr46E/8sFv45DXwHMnMgMwcycyAzBzJz
# DATA IDMHMnMgMwcycyAzBzJzIDMHMnMgMwcycyAzBzJzIDMHMnMgMwcycyAzBzJzIDMHMnMgMwcycyCzGwMyqzRrQaNyVpBZrxf2ys8R
# DATA yCy34rwtx6xOeVKu9ev15kG1VXunPo8gq0T1Tm8xJ8s+ZWWtHzQb/LkKyJj6XKOM5c/NpudTDldr5aHfLBfpX/XZ15/noF6U891e
# DATA ZRnUq9JciEIloCiUK5/6jbLn+0CweRW/PPXhNm6ehg9rBGGjs/RNQX0Bh+Y3AnDJvGql2Kp5fr0GCJofUMb5VSa/1VqnvK5TrbeX
# DATA 08osiFoR04EQAv1So73WEpAZxSUDmVGkDMhMcGxZC6hVe43KxvlbX/KqSrmRvarq+5f4qqoQ2eRVlXrjEl8VVOxUNcuX+Ko6o+h0
# DATA qqoXnIFbQeW4S9NQOekdLahcrVKvNrt5qNw8Qm4pVC7yo0Y3yKByQbceNasGKtepd6KOBZWr0nub9UuHysnuwqIsM+hhrsozCE+v
# DATA ThnbpSnmn/3MPBTu7Yg68zgsLNLfasvob/B/Ng4OC3Xxf6qQh+FmkLdSY51bU0/PskDnF0hs816Xz4JnU5VMLhwWt1jh+vqrdpM6
# DATA sG7e6bWdHeaxuxZLVavBcFZWrbHnFuKcnxZdonXoGHOOMecYc44x5xhzjjHnGHOOMecYc44x5xhzjjH3kjHmUBfiKc3wJyG02KmC
# DATA 3TXYub17n5k5yTjd43oivRSfX8bVj62WLw1/755p9nFv5y/4UdVwdz9TXDqtXAQxVDnzxYijMXfVYlze/Vxe3Z3J2vOeHdAPBHeH
# DATA SxkCj7l0sqRj31v0d3/gB7f9ANHRod2TANozmi+iUE3MWG6WFWhHUdRNwbvTzwCSJzIEqdFe6kWH0oGM5VSeiH3RJT7BmEsOMhqn
# DATA GPe0WT/BiyWrZPFphyd0uyVZfNjZCQsHhZgKIbytDO2D3R/sxNQ0yq/Xy6/6u4UyNn1xq8f6095w797O8N6eX6uVX//o1gdUJfmI
# DATA JYeKDFKGD+dTb5DQnHV4p17e/X6ltkszsC7rWe1UCh/dKuNufkw/M/w+3bh4092s5kiWowbspBxrVXXgPNrj+O0g9Ywa/Pcv/gkZ
# DATA m97Fldt7ywpzJ34tX4iv+8GrZZ2bHOrdz3dLnyTxiJ5lcKFEWn28veSVvXgUp30liuoHujBxWlYcLgJA/PEIKhOCA8DzDD3cmasw
# DATA RV0rdu1qQY2H65HJll2K5F0ucCqJop5V0POvrzMZueWh8WThfIZxkIwhdehYK2docQsdsmYr6kpn5l0UuD4PXZo+Qz9jxVHCfqzD
# DATA 1A/RgIuwDKZRH0RzShFOKWK9UoR1TNHpRTi9iK31IlbqlF6KjsTD2TRrALxrS2t6yshuRCVuoozRVejYi7EiMu4TsWLmlOtxKdOt
# DATA 1/ebzstcMELv5darasFcCdev0KNXAy4r0k9xspx5SEbYe0eNvKcp6ZtgTJSyK5mSfq28TEq/akvpNyplW0vfD1ZL6VsGDaLPEaeJ
# DATA Cc2quFrl5fRzN1v5ZgexoJbPMbtXLWv7Y7Wufo3jWQtOv7POYdaXhLmgva8PMFK6+SDiPWUUCzMILYdulV9UzmRMKEwaOE35ctOO
# DATA j/lMyJXT+9l4xkOhTEDuWZfnCuRiXvsI4ya3ePut2dXLeakcfPRooJ1QN5F7c/6nDO+ZlctKOoL0ZAoT8PwiEd6Df0+kbpSxoi15
# DATA WznDaMx0aUJn2f25Tp7NIAh/5G5RArxUhVl7BpIzrKfBcAMWc9AMglUaNHnRGZsKtsj/Ws4JkwzMzR8wEuoVCvZt6SHIhoCdyjd4
# DATA /sUt8haGm5e4eckp85Kc/emmJm5qcvqM41ol7jDGo4LrSCBzBpnK3VtmIiLAA9Z8Mm2NSi9MWeQKglOsOWZEqAqinDYMxXFphNC0
# DATA WMP85GIOvYBtNjb2W3i0tgEmfM0PRXguEsIsXKVo35QYqtCpmdIwo4uyJ/10hmju82+z9IjG3BEzvSiB0lkUFIRIpkd6oGUgPXcX
# DATA 6VMd6LifTJP9STjmoXocwZBW8r7xhKXHJIn5YW8aMlb5/WQiyrpqrJuHmwoi2bL8JLVijlg4NO7I0LcdKgwytgmqjk1891idOgSK
# DATA HPpw94WfJliJfmjjReEhB2GApdbg21sX+7jLVt3ayM8bj5ICgxQQiHBqCMJQ8Z8a0HOHBeEU/kJrEmfKesKyzWvvqWJpo8sWPoHV
# DATA a4dSf9ek6T522I8SkFvnkyVmQp4bu6CqaCoymYUP4d5Xb0a+ktnWB8FXIRskC/gHAHsReawld1i2DUZNAZVoJEkB8w7e22SWqvxQ
# DATA AceUD/cPkrjLktSs0gaAgmQpDVAJE2OHkFob80k33p2yfErPsf4boYkoB7hMynScsaCeE65OejILgw7dcJh0pXGj8PiyKStPH55L
# DATA ej341HXZaQ1rKcOCN561yUKxnmP9OW6EYRcWkDfhOiyVlcYuhhfzKz2Q2GnQIUs7pTa5LomPgQZXcK8pBhEriSCUyQupZ4ih7UXd
# DATA HaV1TM/3ZoPBkeKtqJiyGyfliirpHuZIhawsKH3CYT9R6ojUQWInKBXxpI92KAWGPn4eUSuG6YtnTztamLOlN1aDdqbzC206b8sK
# DATA u2Z1aHvP/3pY2BOMBBp2yUaV1Pf1tLCboyb9XEiqnkaQyPb9a5bXRULF8grZF80Um1ccX4oUU+43VvNGofIuNDKCpEakYtYkA9sd
# DATA Go11J3bvA9YuEa4YTVVYn1gmTfQ++h33vBVnljN6D0hmj2CXC42M6k12r8xMYNPK7vQEFl4MKbIjddOdZLCqeYq9DDsX1ZenFuEy
# DATA B+NaTAhcsYbkvKA/DguMZYjHE9ToNDLNTBScQzNdlW02ZNgPcRfZuTlvK9ncEC22tdDZ0uYppOTUjEXJtYG7sM62YOu9aFZehjU7
# DATA jNpK/Nqmmv0vx18d/0vx5G+Pv2PK2NfH3x7/nuli9OnkP598cfylTRg7+TWuLALO/k9cPv4dPfwVI8q+8ujLl3Txa7r8Lchkx7/z
# DATA +J4/MOPsH+S+k98qkNmXIKnRC35N//5Wgcw4Pl8iTid/BwYa885+f/wd/UD3/9GxzZ4XW1YaORqeFl/nJStD3sQ6EM3hRF2cJ28J
# DATA BTdFq0ccqZX/GCqLzJAX71FywF6ecJJ5lSwSIprHWpTZO/PRcDgz26bNOoqrppktKZjLI5qJTyVdeLm6Pn+77CAwdz+KUhqBOjJg
# DATA cyFdMNpM3Eui5w/Xiiz8MbXAgc02KrwL55rd9yy982xmYGoALxpDSGc2YApH+wh/4zSFcs+BeiIRFDvnwcMf0/2iaV7QnAq938VA
# DATA TNj+OQC82KOLgwWe2YY1c7WNs9jsrotutmFSHOfMWQNntQY01uxsRsBL4dS6QgPgMsb/jYb/7Ub/Kxz8pX4u5ISFOruWFnQZZLOF
# DATA RDLdjLIqXYwWGGeyrOxR9URNfVVATwXvnSdPHj4uqIOlamWYS4b3jE7IfuCVHU4GRmg4JTKa0kSVpfY86DzVY+6meDNTFTzKayiD
# DATA 5Q0ApCzuAHOWGQF5wNl4EnXhG8kbBbYxUOBmis7Cg4Ex6ijzgK0CcKjEPBTkFMc/pddkdDN2qqRHKR+lVPe0Hd/M8c0c3+xS+Wab
# DATA jTUbTXy2MpCv1uI/i8F/Yfa+w5457JnDnjnsmcOeOeyZw5457JnDnjnsmcOeOeyZw5457JnDnjnsmcOeOeyZw5457JnDnjnsmcOe
# DATA OeyZw5457JnDnjns2c3BnrVqrXr9rNizaq/Raz9H2LOF9eeN0GecuSrzmBImtK1aJXdYzK9X8rleFZaTZHszl3HdZhREvTl8U7UZ
# DATA BILqmsc31SSLrXjIuyUewr7K4lGdP7RWyaJRm8fWLeOF1S1emN9qGgZVjpD2V7Vu029UF2tOs0ZVp9mXOmclL6y3W51wKT9tXfIq
# DATA Qkq7pORVLJrXxsmjhy4seVVhfF1S8qrq6a2SRw+dK3nVSuVGNJJqtXl5jaRa98/RSKrN8rkbiZ28C28kueRt3UiQvPM2Ejt5F95I
# DATA csnbupEgeedtJIHfvBGNJKjWLq+RUCzO0UiCRv3cjcRO3oU3klzytm4kSN55G4mdvAtvJLnkbd1IkLyzNRIb2FpuerUgOKjV+9VW
# DATA 7aBYqw+Lfqvu1eoH1dMAqqsbwVlomGzpGhomG80WDbParleawVlomOUo7PkWDbNaj5o1Q8NsdzrdbseiYfqB/Hy5NEy1mVdmd5az
# DATA Ry27GT4mT9jJRLedai1eY1+ybSIXKuavi/fMb1VYXDJr8pJZqYmtMrJolgtVLZivDbnOq2f5x/QscPlmw+xumk3uT8Jhbo3utOSq
# DATA Z5Yszy/eoFfqF/J88e7Mi7hqh6S8yJciElfAQiBYalhEfapql18uaLVa8MBsB+9kj9GSVLHbcMH3vLhdaCX309E6Ha3T0TodrdPR
# DATA Oh2t09E6Ha3T0TodrdPROh2t09E6L4DWuYjm3I/bCqCI1TmYngqOqRlUdOWOX641g0b9bm7Ooh7jw8N4TCMOyTCfjXHlto8nK7W7
# DATA io35pjrGDv2A0bQ/ODKcK0YkUkyoXr2F/f07FcYivh2/IUjF93DOXE4pjwez1INgs6dexM+qKK16/r5XCb5v3pYJ7ci8lPLgIGJU
# DATA 5w7F4QdY499dFpLNMrTOmTpBGCcIkxOEWTx07NRhnDrM2dVhViopX6ZqjO6sIQch7QXFxUoO2GjDO28sCZmbo2N2FUBDGSoZ9CED
# DATA Gatw8NVTQIL6yVw3n+aQbXAjLAUJ+hZHkG8q6zsNTnA1TdAM52AJqs8ImwVLxhgUdRK8nb+J3zgNiGgFZ5JiXzOpCU5PS2WLZIi1
# DATA gR4AXlExCXbePz2++jkTWXPBiulmmb5hTLUdxO0UQomQHMnsFuq6xnF0WnXJAsnAk9klE/XGaTGvr4n1Ssif6QL0lInHQ1XIzz30
# DATA bxnpz1iIken90DNRHROWBzePrpHXgW3ARRoOeQ7AyzMsCKPmmh2aVLFaNENNsDeSpjcF77BPlY+Mw8l+ZIWmcrfXo762PZvAt4Hn
# DATA aHI1iaDQFE+1wI/yV8vMI2VZblZioip1JAYy62Da9azkPUiG7Bajrq+gxHpGXaP/lIkuqclcV54IJ0oXKbNlMsjskOI1m7BvVYkP
# DATA bUANfNGUYhzzxE0EVkwEnM3/Utj825JObopSpL1TYj3y5O2YR0xRS+T1aIjEjVi1h9rWMFrLPrk+ecnnS13tNHXpuT0elwE+WRTQ
# DATA vGj4yTId0qUAlFzZ6S0xUpGXAf7egj2vTYSld7Cq59o73hDT2hgaW8p9K/If4ypjFhwESEQ0PsOplLkyNzfBYT7Opt0ar/jOk/ff
# DATA K3gPHj8uqHFY2gsPC0rLHRBLmReJ0OIYKqGhVlJlpUYqBSP7GafZvEGD7biBx1MM22uIio+lM5ANb+thkfetSKhKrFN0H0qgIyWP
# DATA yrHjBFHCuhFoftGoA0XQUUTxU3qsBaq9VF37eplN5Fnzqqxr0Zz5DuSUqGvBWbGmdbQVTJENbnXAMBJ/hsBIYfaL9j0b0JMjJYmp
# DATA YlnyHmpODWLOq2O6Iwu9XhgPZpN1NMtHEgwWrlbxLF8iC9zur50N7mzwpTa4qiTOE+888TnrbqXxfnP027lOY6TOcM6hJ55C44EX
# DATA X02cYuNewoNkXnxcu9Dn6WezMXCCJe8n2CN+ZBAtdEd31oGIzBBjsZE2Nv52JhqzvbOxkHumWyDNE1/vvaYNv8c45s0NG/oVqQJg
# DATA y4xD9QWv3TFW4lR67+kEH0WYG6/qiLOe7I1JQmMwNez+0ht+LGN6D9TmFbd8CJMNqRQtbhabxq138M47+v0yGM1HQxmqyoAzFg+/
# DATA qXvvh2pzItfggodhpUd9f0JlxthPqmrTLt+pxoiCJ4NxQUttg3MHTHHal3C7Klor4vF+OKI61bVtQROZ+5kE/tzvEgXbdDP2F5Xo
# DATA JIJ4Ny8eaMvr9Ij8JJ5MZ1BUZylxKw6qgNnM49rKkvLcp0ySgYnMj8asqGJuoEoeTVklfcyDJ2XQYKCremrF544qqDuq0q3g0q/H
# DATA fj/Wdl6W92Lyhd0hDfp6lpOxfbSSuCK1p/1kNuhyuxRzdgTLDxvPMbUSdXUp4JLH9iVZwIPkaMhBkH0OnnUIcXhLhh4s+k+SNg+c
# DATA SmJ+NmIWogppHRB8lBwqvXJtOofTvo7+hxOWs6d677G4iTi7eb1F+43Z6UzWOAUTam8zeinq7Pge/MCM1MzGBRIKkEV9O0+MQKof
# DATA wcFOw3k00vd2FesxWxtcl5j3xRWt0hOKeD786sa9rzzriJhez8i4Cv1oMFb9mSx4Wn0Ry+DTQJnkoArjKHyKEpYeE3UPa5bdaIgX
# DATA 2DMsBVagUGQ+yFh4tAJ7aqbsGBt8btY/UT/j4YYM8RfLtv/8848//2h065Xvvej/UdZHg5+hw4hHM0BVx0cX/g6sXdZrte+pdeO5
# DATA f/1yEFS+V87++17Z9xvl+ve88lVkwAxtjl7/vZfzv7/8y798NBNCRIc6kLjL4wwqxa2U9yIXGfuRVRDvwXvvUq/By5zUvpNBl5fw
# DATA 6YEShfWKSKWQbbvPh23090/IPtSfk/QVHr3Q6Q/itqcuP6Sv+paJeTCdtZV/Rl/BkSwMB/r7jEyXV1758NH9hw/ffIQN1Ldu3XqF
# DATA z9i8ojZY9mRfNTubdmgy2Y1e7aW3dnk3I06G3AKD7w71indA9b3TGcQ0g7l19xXZat1LS8gHuPkeH406O3io4N2i+XrzlrUD9RY7
# DATA hYoIvZjl1q3dXe1fKkXP4umOv3v3lfl9n/mo8Tmyn6mH6A3UOx6O+M1ZQFEHuVXwfqois/zdHxde8Tzvs6mcInnV5+0OhWH47I1Z
# DATA D3sf/Xq1WSs8JSvzcbw/Cgev3nr87tt/8+57790qpNNunLz601t0nYaHW4Vb43iMf9T3jz/fVdmjNqZGkwkNPb/4hd6omnKA9gVe
# DATA LJeNr6uzRPYQ7+VOa+nnuxgLpok6VqHyX0eDH3ydC+qIX4KDUXj9X8jhoVKcPg570btkF+3jkAJuLyG/HmAlexd3zl3zXvPKyy7f
# DATA 49M2S9Ogr6i4HsKQ2VHxnX8j3Z+d2poPyvv8FVTiV16hKTTclD9jutFOPErHNAr/TAqdJ/+7r6KIkQW8go5LsAH4Q4mtiRRTqJ1b
# DATA xVu7+GEQjXbkQUpI4FdwDU9OohL2E/A24p3JrZ/eL/6PYfHn5WLrZ6U7r/6H4se3b+VfiP8mIaZyP0HC3kTx79x6d3SA0z5WT8LP
# DATA 3NrlZ9RAvMctPZeYXZ0IuYUryw7V/OnPcFKXYlrzfuBhQ6/6Z30cOFwvetYhWzeViaSKAezNSRe9AfqjEu9+2FHvRNX5GfZX7+zu
# DATA 5vI0pZhOw1EHVZEfL3g4PWCyU13dpWrn+RvljprqKoxpNFGx09f3dDx/Wv5YftA3Ys+33MSHEm+926ViuaUej0YH8SQZDdXecPs+
# DATA ms714n2697PPd+XKm6MDORJkJ3W+EoTFHtWAjz+r1z6nm00sdnWlsbLGevlc9li/7KrGc55MwmloOeDCXzFZl04jHtk5kL1isRj5
# DATA /gKO3nIkb5Gdh6clGL4wmb/wrFyeu7R3S+1ZkWvZ+5Yn68ejdDbGcEWzCyuaKlH4j097/oxSJj0F7xjcodcUPH93PjHLW+vPPraa
# DATA 7cc/oCdxavW0mOkMt6sPPWfFjLO8RMNjNOqqA6imvc6GOyhk3FKiyQZ1b3zOD2WPdQjKHn4aJV8J6hs03zetaCxrwn+FtSU4Nryh
# DATA 4nj9MOk8xeka/EOVjx6cHPH0qSDz5Q7XR5xkQMGhUxaYHpn+JRUkdmBR36toebBlMKdlep9aJLor9DO4pPTMHz5olgzFdDHth9h/
# DATA Jc3V9H57FNlRxBfFkaVMl9KTCLZLODn6IQsLJpMjFraLn+3dohePws4MB8rNSI7Om6aqXX1zloFUaj9TVgz3quaWXe+Od8uuaeYR
# DATA 7TNP0J0kaQmEsB0dTgFXfvSzDx/96IP3/pP3C/n24NGb95/oL2/+Dw/eK3jlBEgPEyanjn7udTm07BXUPR1K5Km5ReEwXxvlmhoo
# DATA 0Q5Ln1DB7agqc5ubZvaSqZ1wzmjFU9uzrMQSFdjOT3O34b9bXa4l6C7lKXwqinsXH02ul7Jc38NhL1iXJfxVowGpHz0rLAZdLKoq
# DATA waHr/upVPG2+8duMOS0vp2l2sTtJxnv3YXEtCzfVSzRkn+6NEnrPYREz3xggmfT/Z+/dl9u6znzB/ptPse349AYkXHiTLEOB3bTE
# DATA xGzLEoek7KQpBgUSmyRiEECwAUlsml2+dDo5k1Qy6UpNTXVVd5/UmQeQFStWHNt5BekV5knmu6372gCoxOmeOZ1z2iL2Xnvd17e+
# DATA 6+/jWmDlqrhyKVE0vZDlaIXYS9gi+KXieVUt6tTgb2RT1IWPr/GHMNhutXsVVBaMJ6OsxS6UzZ3RRAKv1Z/MfTZXFitsN6XnZXch
# DATA rRMji6qYKNRTDUtu8fmuK1WnRwELT+h8ZJI4saRLOrGxTSWZvxCO3t+P1vYjpownvT0etw+O7b7uhasW+9+8c740ddIlMs9lsOef
# DATA 73uds6XKFeYMiIdGvrM/Lskv4ZMbF5hbS8jkTgXTS3AAphH99hBdPnoeeYBu64kNuzFliUYnvD5wjR1k7vIkPE1N6+ub6+/evnvr
# DATA 1syVgy9BSop9adbrilqu7yCAQ1kkALyJSrKNSShCyq0k7Nra6Ii0+pv0RpaOi2EsX6st70EGqArTDWNSvhfWxij6hlj46BdQDHkx
# DATA +ZD+wU9z6YRDsCluo2SEGSxXk/5UEv5FAoZwsw8xDWeyTv8gEKuu6Fty49dvvpmQ2JlTalAhtbbCupbcwUu7nVDqngS9l/qopTxI
# DATA 4H5qD4Gp8RiRbVLur6MUlt4eoB+32ZEHWoe+T88Pu6OTrJPiGsFGa7WQHWgB/9ZM0lYLV6zVSrnTvHz/SVWJI4xiP8m+CbXffPq/
# DATA lcUrq1d9/d/i4tLqf+n//hL/+9ZL9Uk+qu93+3VgHZLh6fh40F9ZePnllwm4g/PVovGFDWNoY0CLL5orBsNMJb1VDlxbio1KSNrq
# DATA 9YAsTNEKopni6qr6hT5N6u/jdo66QfWzi/hgI0sJ+OL6RLYg6p/Hk3G3p3+RDKF/5b1iLSTMh1ZItke2PtLXT46PR5wMTz+A8+Yo
# DATA L6n3k1EPOs9EVA0BnpEcCDSG7CgJC/ITnna+Pc1FKjcEzPeaTeuQuwbxJ9k/pSXSC0NMO1pURtkPMzEF4tywAJrTuql27w6PRu1O
# DATA 9i4CH6iGw77oKwqmiW8udCgrgZiUG80RU9rIQFQx+ZRgfHBJ1Xd8+VuKGxJ4qISlvCEhFB1EU3KoSsuqPhYyhqQ2FQ0AOvw0WZLh
# DATA NsYYGDNWshRVrSRdflXr5q389AT9ZUoWX0nDTJ/967MnybPPnz169sdnT59/9Pxnzx7D30+efZk8/0f44/fP/pA8/8mzJ88/hGef
# DATA J88/evb02ZdQ5Otnf4Di+OKjZ188/+T5L+AVff0H/NlIUI5Azp57INejdIfjHmsnyNSX+EcuPCDJs62BzfmR6bSp9CWHRTqRDFgP
# DATA nufO5GSYq3dZH+2crXZ+0O0yf4IuZ3jXNpeVsMY6mU6FhGNCdxKB9+R9JB9DLeXWjJgLrAX0vumMKMI/eCImNgKiJXbLXXA0zT9A
# DATA CbJJ0mOR6Ik1HRzDDiiJEIrd7A9KZd4W5WI5FWcx+vqwN0EkmqAZdFP2WzGlBmheoERkCrSK19nW+UAZmtCXgLkACc0diRb5W4cd
# DATA S6J35lPE+q2btlh/c2Nr/cbOna3vu10OxGxnHHZr7ndRHly+pTTxkW+Db3iwePJqtIFzmpRysHaTPp1BeikHnG3LoqDSanHUTgki
# DATA G6qgVgoU3qU3GkZ5tuf8qu6dLVauLp1b78tv3KuVL8uDvbPlytUVlIPspi2y8D+ffQHH/3dwyD9GAvEZnPgvgQR8lTz7lCjBsz8C
# DATA SfgaXn4NBZEaPKrAM3jyITx7lDx7iiU+gb+fajU2kUJWFPYQDqWkJgEuKu0R2cLrQ51eVJlZUykinae7lIp3U/QYzRv1OtIemVdd
# DATA AR71envYrUNb6V58nhevLAbT8H88+wxJH1C5R0j8gCDy8GCkMCdEMmH8T/EdEsSf0mR8ifMFP5999ewrIIlPtK4bxFTSAzva0krq
# DATA 6LOXkm83RQdNxcv4e3nW+mBvnuLqPMWGsf3H2M1H83bfkHi+C57/8vnHSNb14omOwNJgk/aFNdjUUVu/NyaMHvo3EM5hnPxCNoFj
# DATA 8dFr6J0ep8rda409uzo1W6cswNu62thSvvBC/t4S7RXWj38kd39Q37tcLsFhrJuzV2v9QxWeXirX30hF2Ruox7lCdOPrI6jTESmT
# DATA YXbP0hoK9rVaes4ewOYVfbK7vKd2EsxaecbQ/fE2nKPNm4ciP6pm7yT0HR7m57969mXFUAB12unkP4LCj7AiKAaU4dljpAFCH6By
# DATA Ndd/eP5z2GFf4/bEnQu/f2nNKgMZxk4yj3VpD0+yGrc9hfhlty8bdfokzDgLNCF/gKMFS57QoD4XZgd6/PznwOXYPRZFlBgaENnQ
# DATA pnb8NkbmeFgXo3QXOvp6WacPV4aCVJdVgDMoMZXGX2TPgiJ4GGljygrgV5rA4l6GbYnPyfwBxejfZjOk0IfqpRTOw0vpNzyM559E
# DATA Vu2r55/AnNA2xmvpM9pbP+dzG7+/6Ha67ryDbQwT9oQnEqsOtuzznydcAh/qnSDLTd2OrTZIqaXx4P2s765vsQEbyMW92vTfQBXs
# DATA Kn2Wnnv+CVJ2GNna5kbVHMY5NoSMqJSubW62Nu9s7TRXFpcW7/W31t+5vfbe2rvrrc212+u3Wne3bjUljQ1xxw/a97PGCuI+9FPn
# DATA FKbmS+hMa+fO2+u3yVhBg2BWfOP2zvrW7bVbrb99b6e1vX5ja32Hioj8W6OirePsYWkFuXe3/nv9na272zutza073/t+c+le/521
# DATA rb97c+1269b6d9dufL91a+P2263122tv3lq/2SSsWTLU8Gqh5OpzYbEVIl29aJBRvhFoW8Wg0eWNKkPhKuDX1StXVq4ES/TvTDsN
# DATA seGt+fxnvMNgB0Nd+JK/dxfFNKB6zw7BpM6bZxTCEe7qzYTM4vIUbhB2FF6I0GVkEr6AjfMV9PsJ0pwvn/9SmEF580jpWiKMn/TX
# DATA MvGVjIW+4bIaZ+ehsVwXnuYiQKuxu+fw52j6jpu9yYR9oOHpphmyTfd24as9ArOj7wpJvnJrbYmxrWTZ1oZZNspBxrmfjUZdkOnT
# DATA 1OhCGEWSVB/KcjtAz+LuAQcWEH6F9plVNDTZz9CBmLUgxKSgOrjpzxo6vYYzd5vbeQetaJoh5QrwRoZvUlfikX6Tdk3/eCksG9xc
# DATA nxORhXsJdg7QnCe85X/17NdEWfER0lokxZ+hKgKOAjAgWGlVlX7+C4dUO9cxLQL3gZ7K/OXhPMiIt7MxmtDzyGTkvJdkJ8phUhWG
# DATA 93JCTONXxNf8HjuH3IN3qXwlA8J/4Lf4ASCbiecIDjzwF3DB4UdQHd5WOGFPzJLE513cOor7Ns/My1XwBfTlF3xvSCeCYfEN7C+A
# DATA sOKqE2XcOUuBoNZHjVcXUXd1QaBjgRCvN3VTaxRLcbqxm95c21l7c217HW+jdK9cU9/aRpnS29kp6ewqSaB99NrT1lVZcfUqetHC
# DATA WuE2/QOtHJJuIoZPmAFBHg0fGl6aFxQ4SyCdnydOxw1vJf1Qf2pxWQseJEVaBBJpCa4/0RTnmOIT7XdFK+KdAnosVfATDMTJ7NOw
# DATA xe4kUK6b04Sgds7zamCbkzFKK2MzWtqy4rZuw/Cs44tjYYUScNNk2cdRlazy85/Zcq3LSJ6BgZWmt/DEFA6JjIe9LsH/wOzTn2pp
# DATA OAALn1CHVe+5Z2v8kbqYyp4akz5jNeZ5rDE0bqIqruRPG/l0peVaj0VslP9Uf9xLS+wQ3G92uLD6R2kCVFXWcOA5DSbd2FzjClAQ
# DATA /W5vsN/ubWzev6oeer2Gwek9DJ+rGRPuXj9WXQonXnY4QpVLQK8oGTEpQblM06G2l61YJgEGi9QmfWC6S5dURWwbQB8vvNLk/JDC
# DATA mIrbtEtqIkVCsTLInOL4ZUVE8iNWjIGc8AUpzZ9Grwd6wbfAdcVHPSYS+3MS72wKkbB+4omlVbMuBOfYqxmJXRIyAy9+Q2MHYSp+
# DATA hfxr0e1QQN2se0B1y6a00u0XJrRuZ6EcF9DT9gRlQeviqiXPfs0372Pq+k/pxe9lrJ/Lqv6eVoLklxsoYehx3V7fee/O1tsevxSb
# DATA YpWuYyDjld85OVeWpHgZfWeZcTxgFrpl33geYy9McU7XVdCS4VlCgwlGZJWDL5hBL/yI/GMbC4HX0Nm5Q721VjDCaoderVSaSV9I
# DATA B2Tt/zkhOZzF0yfakGu7fjoqGy1FESf1Icm8T5O317/ffHft1t11pSeBB56nDkkCOv+1LRSwvhJj6Cm/LgoGUWcjqGHKMKI9/4qM
# DATA bJ8Rs/U1ayU+IkHdEq5EN8vaHBS8fp/OIZSQq6saDZM7x23MlVdMT6dOsCemwp//u4h9pC3lqbXWi556A4Cvf6wFb+VRDz2zDacq
# DATA psIYVBem+kU73tsifLuu7ZYki0wuTuPnROJ+onREAR1jeoxj+pqHDoP6ZUSqNccWLWWt/Li9fOWqPZpO9wijGZvKQ6AmRcrGy9ay
# DATA C5MlLB3tx+2AeMgOjif99/GQERvda5/sd9oNZdGjXAxW3EG5kuynvj6de1TjGOUS1eeMS94fZw/5L22r4UjUFg4ErlTjuSvC+2Aw
# DATA Dr16xWrW42QlTPKGzLeSzhadmnEkaA+mO3qIJmv8AH7iDTY0lsTtt9Zg5rbvvrNtqC5qGYeOlXuOCBHWoHHNZdMZ6uZcChDaNMZI
# DATA TtYT2uiP+YzyhoKDoC9rNsXicOv2ODAagn2Ine1TvpwmSXqZe3iZHP69Xqo1uU9oBC1eGjPvFb5F+mjsTjk6bvYykYO4YqS0fDEa
# DATA PCBWMOi77cVQZrUJOULbXHehqQTWoV09JN/XcpKUvNUpo/ve4EGxoUSZAYiNx25HOZrClVNE6muLh6HrQtTGz3+MN8gnQLW+tMgt
# DATA JWVs0gzWY3YIsgLHtqJ6IdsangbEAje4snNEx/Ivfi+FQ+NeoqJ/2i4sUq9Yo6NpJAZbjU1RBQG9gvveeIvXOA67hm4X4iU8zvyH
# DATA ytU710+Et3EKam5Fb1lSO/GutbkO7gd1MVUKMHL5UEbWnlMJOR+gSss/0Xf77/cxWl/DvsoXqRdcJOP+dtPfYtb2IlW7Wgx3BfCR
# DATA WgG+y32lCU2auun4fIXzWI5PD41MYvTxE5INraEUD/82wZ3gK+kAz0PqLre6H1KVHL6KuSNGpS4TzC5Rb0RroHgaqmhXLS8hzKV7
# DATA 5XK8Smu43g4pG3kt+iVdBUpRgD3YtUNGZNpwnx12oWcjcuGVqvc4+hNbJbKv3DVM8Jx0ScYg3XJWQn9TtCunfGuRxH73kFkCayLm
# DATA +dKfDdRx7EoWkZQNcZSWhoQQbmSXk47w6Lk8jSHrpHsOdVUf8D7CzUGqoK0B5w/0eQh32BTHS1ugOpIPvL0734H6v+VCFZL8j0C5
# DATA fgtMMYjKz//JUDFWVQIxJ1kZuDMQR5E1Deg40UBNIZl1dkWsoXMLuiYQofZ0UbpBZDZJb+/ngx7mU7MmSL7U9dbxwcJclwRw5IPe
# DATA fcoUlLdGWa897t7PWuOBHSeFjIBTlkyqYaiVw9JXNbcyhZ//mTDExgGQmfjHaGGlmSVFBlrvSRh/9lu8d1hqeUTz/dgyI6rBqkND
# DATA xCq8Dmd3mK6uX0LdIK2TjP8RktPiDrtsujtXC7ID+tlkPGojkATvBKWRAL5WY8kgihDOv7HNIJrgUR9DfDmPUq99mo3yBDO5Ju3D
# DATA MeKYD/qUQJb8RK8LWAsHoTPaim5IW2piDjaGvqkbU31XO22f9Oyr1Lzg5xwWUi38rvA9vN4LN7FB1qknWq/uH4TCJY74nkb1q9Ka
# DATA ey6thTBioLWzSJdIKzSj9sBDUFafQkGgo174NtCna278No3LyKN44M5ShZ6UNpKzc6MJUTaHO9vTTA5uL8g71Z9ZeV3I2T4ijvYp
# DATA nU7karWbu9L5EbeBx+TH4ijyJaoZHmsjjxgoHhfQW7a0sfj+GencWG1JtPiJo4hwPWHMYsXsogJapE5eIEcKVxYXUazLk8tNuzkX
# DATA HMlB7rfYFU6dTL6VCKot4zIJ0FC3XyVnVz29gu0F8vx9BlEa9DoatYm204J/p85ywo4KKcjUk9rhH1Gh/Pxj1YFqIFty9L3iJ1Sr
# DATA 4kJtzq/MKBVSkxdhN3dTPedoTzOUU0bFrTmlkNdE3tA05npFGNQBzY+Qf8TKyvyz4Vw7xXOhVA0WLVU8kdcD07T2oi8kP8w54WOb
# DATA bTJKQke5FnJajTmiE9U21uw2+ZsQjIXD5hUrS2c4ahROmfZSVkjU+my5LfuDUOWj3Iz9Mi72qhIkqXBL/Mafr4sIweEg55B83bXU
# DATA PSftBuVfgruBcLyzkgrSsAI5ewZrQExIWn2s1g5V/ygO2damM7rBDoWZqyQtBFNQ6p1zmhQsVqCT+jWM+FMyfbDR6JFyU01C9ulx
# DATA qI1SCUHdzasP9xxCAEV9spVWbRcM4C+UBOzTYb6Nbh33dXzzmDI0U+poh12OKlM2zfAtMVh1mIMlVawPfZIx0DbDaE9ObJ2QPZNE
# DATA Wq2uucZ4VXAW6Zy/x+LzgwCHbZi5Y2A1TT12J0fdkzb5UBczWFb3pLgnIapKxJI4ff++wKwjtmG7n0xEOaOuWyK6rpeAIuh2nzl3
# DATA j7/cbnwUH0Z+Zg+uOGIKt50buST/GNnrJYdHjuue71nRQ9YJ0QAAK+R/5zbEumnTvtKC375zc721vbO2s67jYTbWt+nEChEleCC8
# DATA YaUzZlykZC8irjOWh/M2uamAU6MlDiifMofSfnDs09pG5ZsvrTgxCZc56eYIVu1GhbGqL48bGOV7LZB4dENilXAiPXuM9EqBwuho
# DATA PNsOEk4dq/Wjg2/SDPx1sjh49dVXjUSsZ9kOEN/KGEVCkIOz+93BJE823ln77nolmeScGAH9AR9kVrro/lh0f3BYhoiGadXISHfJ
# DATA jyaDcTv5IWwJvNhpIR9QXPgog6mdZBR93iXUIsze1REplsIyJkMTbi7BiEwCKt7JI3fCPfeMKvnMLWlrB93JJEl6fglQXaT0FSym
# DATA 9KxogahcJZDZtA9tr91vMbAk6pVbws2XeGgVnmWM+T847lIaeMuVUzBHhCB0mrilleJAflgqyhZXSS9stQJLDybXhPKg0iGvcAxx
# DATA F1ik5kEXcdpoTR+0Rx2jT0Dbb7FKmNXqFGwiw5lWLmA8/plcMGyFzx/YOsqRYo+UkTchLu0JCJ+fsGeMpyUiPxGjHv9FgU+hZ/GV
# DATA yVZIWA6EXAwpDugwJ3tGIpx/gLBYH9x7JQINZ3vPO84lrFrEfj199jlbsVEJBRw1GZI+iUyFCCwoeFMESWxo9zkwmfK966WSh4Wj
# DATA l/fu+GNe6pdLbzTu1fjP8tlShYP9+Ot5Bq3cP9kZ6SMyX8SHymamcHxqb7XMQN3tFow1+EL8Dd0rIpwU/7sXnB2/mvK8BkU289gz
# DATA 5Tr9RrhvwS4hpzU24IvHTAI0F7jdEno0gBw/LBEomOOWXoMrCeOgdhf3kkvJanm3seqxaVhxMCt4JvjN1PH9RrwiUMx+RFtYllvi
# DATA jfTIUG/0GWuTZODo+zHNAnmd9fZIKX6nKQZsqR/zYXK8kD8Txf5TDkhnja/aWQYLOnePj/1GCsMV2PI+cLdh5BuVZccvKs/X7C8q
# DATA QQvGmuTvU6uQ5bNCuQfsHgolc+oUbCJ457p29k/9VsRZcsoJMEHBrs0d4feMP4R21XS64bVPhj+YGqeQllz9T/2D68+cmZQLDNLu
# DATA a7AUflU+OiYvqLUY87cl32q3I5wG9UzPgFUoHJLlhxzs0lhLF/BLcbwbOFb7n0iH+BHHZnr0KTDgPNHxhD7l4twK2F9K0OEcP3yy
# DATA zewVQhW7h8d5ybZv4cTYaQ14Ii6oGTTy7jaa1G5fzZZ/Wux3ulJ4rntZMMvBfP4bzA9PgfZ+/QMFFn4aRHJ8TSTpE/rvx88eC49z
# DATA 0bkcDsmrYpeTnYhverNpek6Oe4HNW3aEE8mO+48rNNtPfuuNbe24wt0m3wRz8z9gSJ9ScOWj5794/t+FeKv5USENUa3bHzmuBSoQ
# DATA rgFdpz+mHfsJ1PQkZKO+0DEvAvDSLIgaExf7zU0JGLTAZYVRWFlW+meuitTOq4uvXVWzcnDM+4baYf86trvdI2S1e+S1QnCqe+Gs
# DATA /LMz4oJNEdVmP6Wbj5wR6YE1hiK9vbhYTFHOa913oRAl3pFOXF3UdWMvCkvAykjS3C/blE9c0mboLP/VitL1WWw1L1/JPvsw0GMG
# DATA pEupMrVuS2UGkLHzc2f41LFKIB3l2To6+W4SmmS5rK3/xJ8hK4ZO0zUEPXo/O81Lu5ekHmliz/6klj0coyp4Pvuy8uWz1e+e9UIL
# DATA 0lh7I3A3m9u4PsfFEaqO44F2uqdK733GphFyQ2XrH3qEsTK/EfF1CzqvPZQVycdU7zQRjv05rQEdSM3cqFRNHHbjC9m4Q/mvcuxu
# DATA 0a5Grn+tORdcmj9VKKWMQe3OqvJXZj6dirPScooHPo/YuN3PBf58EcsPLagG2y208RJWS3SRp7jA6M7SKtlWX9vBxXjG8GCdlTTa
# DATA HNtTK77z3dPHjZa/2ZNgTgDwUBjUYnzAi+bL8Tj7ps4F0A9xxUTsuVony4b4hyiqLE9Bw1DhzZ5WFJWXaHHUDr/UDB4WueIU+Af8
# DATA UjnJf0VmNbzcCZkiwVgpmLPfojMOhYuaEPHnn6ir3cZIsJjBiBNMnGtTh7+pZmXXHPA9GrsBrYgfLSkeBMW4ASg2q/KlNksU3fYO
# DATA u120V7LDw4wUhND5ktIcziJX84xIVzxtTMX6HvzxezUe4vO0D2vh6hvZ4lHRcAm0GtdWd48HyM+dOOswBIkLBTFITr041lIket8l
# DATA 6FLcQwRwppOLcO+6A2O1qclaoFEz41Da1N7AVUxFmMaDTZtNElEKifcFxA5SkXzJESm42Uy0k0SqSchNDNTDghEOz50iWO7+ivpS
# DATA jTLY/11kQHHzeisq2TNURKksxt/QYuwu7tVGGq2InlSXNH5RQ5Wxl8Nqi9CQ4Nf4aMRA4urvHwkceqdLj2FNMRkAYoIDj/KQHOXa
# DATA nQ49AYYsO+y+n0atk8/+vfDk4mH/Kex+ZEx/QrFasD5fcBSo0lAlfIKe4kGhI0IBaFiOwLQ+JA/KX9gy0yfWwsg67MoEYiQX/eUX
# DATA qA0Hw1K6P+n2MJEGGREsm8/OcTcXEoI4IWhCGBBcHbo4UXIA7eKBr0fDQY9N3HhjKl7Bqm+E+VCzPu4PBiYWGxTmFehDjxCCs4fB
# DATA O1BhnxIf6PgxhCuGC7EWjtCG+Mdxnl26FAt49Lkvk4AC71BLXGqI8KZBCVPU76evvKJik/UWtW+ZGNW17w+t7cBOWWYpu4thxSTJ
# DATA 78X6LKlAoCzDXNn1iJMpf+bGzZJinG8KSx3ObIHqXey7BTeg3uKTw06HofKKchVevVHCUDxRU9YyvCOcwv/Jbgi9doVzrk2OI6KO
# DATA quTG7e2dtds31ls7399cx2VFagYnhAgZ4/QOGGz/4DjrTHrZKD33tYb8v9L+YNCbsfWECjMn7Mynos/NZlJUhaZB5YIOWDMP8yG6
# DATA UWwJflmHkE8ht6U2ftm5bGWeUI/wZ7x2NZNjYmsfsQHvc8KpewJs6VMJD3a8p6ZfvgxrS8ficpJeD20jodbVCR5lM5l2pn1cbEbV
# DATA /uvaGuy6aIX0oGFlviGeMkJdvD3c01e2s4mN/sziL/ELR1uGD+ZWlc1mPL+OMZ5P4pg0ZGb+QmL0ZzDXU0j3LPI/g5CzKHbQa7Ms
# DATA 5rQ4lTTAjOrvbIJOeWLlRewMvURAOHG2ZfocPXYkFgVmaEVRhLZ5Y9r9La5NBLjiutrgX4pUTMbBrxTXg5Y/Bua74I73dv2ZO42N
# DATA hOhN7PI/dwMpXOGYpFwby1THTyGhayoHjtC812RteCWxdaPNXRLmWfVX3tMvjQqxaRewMk9F+G7LB5ng7RBdPTA82l/uYLG7UEp4
# DATA g8KCm0zoGenE6DsL6vKPfMEXm5q79+RO0/uZ5neK+r12XtV/r55XV/WPFXhx7bX2/p7zRP29xH5yurE4mWFUj6kwn2FgxKPkYvfD
# DATA EyL/j9gx4ieIh6JcAQye+s+DCIndggVARtgMyw6dONOeEo1kCaN3tPq/4fuNEi/BnpuicZI96GZ60QGd6ASl/4aPWbNGiimjyuIM
# DATA Uejg1VB6FhXtC094VNgtObVYSv6suHf1tvG8ih6Fc+WLNVOLT5pwBaWrIVHoZxDUUWgJsYB4SdCM+eLbbpuM/njtfIf/uHr+d+Kg
# DATA f0/FNlO3UMj1AMB1Mp5Qnx0JZ1VhWX7AtB/1FQ/2KniK33L8a9C8iWkNYJVNxz1IJPdKd8COvsYbReszyBEsZshpwH0AsvOndD2o
# DATA 64POlehfDSZ1tWoH+IRQQoUrbLqPvjJ2bqU8opB2Jz4IIMwNzsd9STMScxhER0KzJfGX5+1EwCQUwanf5T7k2pyeeIWRMn9E5x20
# DATA shVeuXEtdmhyxE7OCgcqWSV5KHtFnwS+0q6xQc/IQQBQKUpsrxVXmV34MgLAOs8Efc0BNOTUJczSF7Zme4rZ2nZS373EHTNUF3iG
# DATA S2awQnXJrhSGX1p+60H0kc6+WmxIMPETIQYQngipYkYAjosNpPwZPMsIezqIi6SY+dn2j5Oq7uDfSt6Ax3wPT1kA8Rd7jMUNkXCC
# DATA EAmiXgd0n3THRUdSzB8tF2Ro+il+0SMxT6wF1eFFWSiDcyRwLdhAjbnjZuNbhy3VQbRmGOTBnbIs/fTAWPr55/ykaZZ5/7GmXgw1
# DATA V7g7HFQd45ZOE+U6pM+2oRf6j9sZeELXcVPCbC6PROlocxXzypvN4X+I7ZNdamN6k1s4R54OlO71pN0HDryToNrDyhsnTvvcCLou
# DATA YjJz/Fe5kduu4THOfU6PwQshk6tdI7+AgcDk7RdxYrMYbX50EQzzv+DJFY27AiwTptu1xZoLSu3OAlurRUTZ9fwxedkyhhp7Gk8h
# DATA mdNnjU+Vlk+wgtAZz2JMYtx7kIPbdrnz3cy8K9lxtt1zGF9VywW80xEomRzsBRcChThfgzd7n8Q6EbMx87I5OiL8bO8bMnBEAPOB
# DATA 7tBZOo9RPuUAoDDhM6w+a2EgV4vJkwrkKkmwCxKrC4Xeu0hj/I8DM9Y38OHYhj4Qqj0XP0UOgx+1xzw394YD8KUaE2NaBJEUHnku
# DATA M4uDVaUM371nwJMUrz5/0GYQTadD6GhWIjGbPgCVjxBkhj4LJcgCHfgmOxwEmc5BOgNEIpCoXM7EpaPBoCPDnXo81bLarsd7RcxV
# DATA uBHnCx39XzVstHjPcNioKLfbtB96GVqKBw/6mLKx3x7mx4NxaPy2MZ/T+4Pe5ERdN8adanw6RBVTut/td8hcxp1u2PkG0dDP69RI
# DATA 3KEJ0/ZCoetMb82nyBG+kC4ucT1tGy750Q64VI72ZMPborZGjv84d8lGNAzeExP9IHUe3jyExpzkskWlNZron6op9zsSwxXkX2Xr
# DATA ylKYpPxLXYOtCWcBVUFQypdylPWydp5JzurGwkzHSw9c9vVkdTHQNGrZug8bd9Q90A6hcIYH9zPOIwkbmxX30gXfDXR65pnXzk3k
# DATA Gv3U0WvSZrm4VyrejCPMdGyZfOhEl7m6L/zsclJarJSTS0lpNamK4AfPy8FEky2lZAdXzozh9MM2gyGk4ulSMYPRjinKTybwNFpw
# DATA XZUcbOdx+4gQSaWO2sgCd26kHnOrMJTRo4mTWcHnjRBIWSoLump2w+x1XChETE1LZH2Wui5DXWWoolq6Hzwuv0Ev3mi0TzpXVz9o
# DATA j06ursJDuieOPFAmMzsKeVSD5Bt9UcXCWg1e+us/GTIQcclU7mbDNc/t1H+l9Oj4YFTrDkweqTp7delf4V6Ta6MlAOrGm1OzU7pp
# DATA M1BCqWj6GzbmI2EgcWkxdLdDF7YFz2fmzHicaR80+qM6HA0enno/qyzUj2wHNcu9LXR1Mx5u7PR2HuxGgyY2t1cNOlhQNOp8jhhx
# DATA BxzLs93BlKG6o64bZPh2EVun+XcE42OoELQUG05J1OVKb662keai8BX965rF7GKRPsQ6Von2NlrSawrvKeBonF46fTu3D40tUvOI
# DATA MUMH/sEyKGd2kUmUY9LO0UHPvwFzH9KAOSUTOy2/5XqygA7yZqnsJJ1uWXC04U3r1mtn6miZfN7F3+n21VVt0D80x211QJBEDNtr
# DATA NRKgjFwklHu6A7xWIuie6Hk2ilzdk8g7ewrjkA1yJYzeF3AM49f/sGr2q8ySn7HKOqJcReAV7qAK41nkcqEdyt5hvh+gP3bFrtt1
# DATA aQOYJToFExP7UJdKNWNiqPmw2++jPTq6pYS0m2l1CLtc8HPcXAWDlDiv3Rh+g+rZ3jyj1W/mi4u119iPhYeChfHw+JkCO7bfFEIr
# DATA l4pje233EPW0rK5AGQaIK4wZHlTs9Lo7+0bPTegDj92+4s9DLR613Ig4rM+1YQpbLUd20cV30vQjw/3zo6zm3DmH7MvG9NrJmGhp
# DATA NDvoCd6LZMSTrIC+q63xoOUPufCtuF+ucEs2FwFjrbE7Qk3pcXInDjzudaSst2XfPTRSnykbCWlK1M5QEeLe7ognMPOW1N+YZ7IL
# DATA Gu6sbPDWgLtcOKyGdP08ZErniK+Ya7vGOuBM7IX2pdcX6n2PjrG9BoPRESUqMfurxlKYC+oyfavrursRQV29LIdu7/4RudDx4JDP
# DATA ikErO4YN1K+Im7wSypH4ORNTCodRCbiQkJlKHXQUzogjIChPyKXyEfB9rIRwGcRSOKhKwNmEzJrbnuudQDH7X1CLxEsVRb3yDHn7
# DATA QnsazNKoyL8BTpeqwfd5Vc9fl7GEQVKjdhdW5C43+y63SljK4vrq4snYPtoqmz1mbfvv7GjciLu6PqLveArgw4o4J5FxSb3lneK5
# DATA GygIY9sArL2MfBuLRmDS01UxhpqYSmqqNSZmHKn/2U0juFjmW60LRqJqV6m6aEoC03ns4F1fDN63EFO+rcIm41rTKGqBeMAzbME3
# DATA gEqQeg4cF0Jf4M4FWB5RPwuNF9TrlTz3nsDLYSasPrrnBDGsz3+BkWwqmbzBmOU3FgqTMfjIZitCU/AcSxoXwiS1TemU3OWb9NMk
# DATA FEaEaWBQbxUpx0nt2FwwyeG+2j9Nsvao1yUeS2hxznd01u5Y1Q0I7XEIMnx7LAiOXai8e5LBVyfIHefH7c7ggYs3WwthFly/0fp/
# DATA pNdofYbPqO7zf0qX0Tn2nB6AOI2aRfB8Rusxj1EXltSGJhEXUvc01FSAsFtXIwK768IbxNy0GgF0gxEr7IMkPsmDPshgPT/DQ2xr
# DATA ONoC9aHbH1NfcY94+cP6EybAhOKNF7UHqcROK1auAxWXookyxqNIQO7vtJ+gFVT9tZOr7Zf87GK7Qo/vhZFehKBHDN0uwxBJDGX5
# DATA Lk4BeFAXousUGzzFOyREErKL2o9NYVNBrNa/JHCEXO94CSoCWAwg5moGeCiuG1IU1Ym3ztcWJk4xfMoUIAg3AvCJOwCf92tE4SEc
# DATA 9i7qCUEUemoJD0/EEtiNBBc2FUv05jcWLeM1VzInrUgpbcFWcE0xXtn01U/8HMNo0p5Rl+jkKYymF8ofMiV3iOdRrpz4ppC06wT+
# DATA xXnj4P77HJ7+XsXPfc08mAekSY8MUq6T9MP3GO53socVzQlmZBpsa4TqmbA5sWw4ryfXLmEOHPrPFMdwAxtFLt9Pn/9U5YD9lMcK
# DATA D9z0teSCg8abCEqOyp3RcHtZSVQ6ikYSpsyQDHU4CVjyhC0qi4Ori4vnhQP3UDugT0olSije3pTYoN6VhL0pmoEDfjniRxzNqVFR
# DATA 6amKU03YES+05Fq/ATXZThNqm852TTkU1xOp8HyaK4XNibbUvWQA6fhesjKBEn46sLtNJ1XGTJqnHLhiZg3yorQsAQ1DFCwjRSPm
# DATA yIf2Uh0/J3/xVnCixQq8KQ0vv65JMkhnyM3nCdKaBNN7nSqplNHI2yNUNlLOVEZzp0qtunD2a8k6JRBDZgE+ywn0nTzBeh2BtB4i
# DATA YAc1IhwFeXSPa3GY9ZDfmuXdbp+FOB8qCNp/FonLl7Z8XlUh/peDEiHU//z++ZqX+rP5J8W9/q0QY0n/tU7/wG5z0qY7ia/sExav
# DATA 1j13FiFApZiSw/tjD0TIYltsmALSaDCMgTssVml1ujlJvyUL297SbWqCIpj2itvFzWyj2Wt7Qdy8YMV0RWwIwk/ONiFolb/nBnoh
# DATA y4OmSdyoKFekTHDF/0uYIZwgTj0vdAkVk/knj3wHUtsLg4Jb8WOT2L6IX/6F1rpQV1t4lkryQ26Aweh9Bq12lYXzm09qUgVq+AyC
# DATA U1QjKCUddaDugPQgracFvvxW1vuEZo5hlZ4WJvkq5JiqVXPNFSCg4oM9beaWB8KXzjkvfBm0+M70oa0qfsN4tEpqMurJ0JpCP9M4
# DATA UV9HZcmPLSBqDlwp+4q+6cnKnSkmaF4HbPZJYqkAZ09xRJXCuBpxSN75cjnLeAvgMtRR1K9tdNy4TkkpgsLB2lVjyglT1/WAP7eh
# DATA jVHo/JDO88+swBlJAOFpQ0k36fSYW2i9vf79yDH4n/GGn7CqGXPbcpMgRtr1OJqBM4IKOmkLLIDNBllUO+ADZWeyfzLT0IYiKx5M
# DATA gOemLJi3jitAI9FOd0YYZLdk/ns33egAE+ZW7MjfDTgyXMcecf3jUdtCCtjdO5+S/brh3vEo2Xc3ByMOuxnCHwaAidzfN+9sEUT0
# DATA Mvwvdf1cqQK5CaEL/RzO2Yl2lopfieLI6rhIVVxwA0YYSVPtiRgFKLHZzT/p/hRQ9gvdgpa/iaCjFPubeEjsYbzUXJCGheDpQoxS
# DATA T+hgdlj7MMagrmLeMCIWo/ch/jwrHcw3k+XZE9dwiV85DvJF/hiuH8Z5MTDbVDi2UoycMrxXsN3wccAul6Y4gJZfFHjLo8UREMOw
# DATA d7EvpqEaBu5KL4pUGcVB+4ZwKv+j/H9fFHZUZ2pxGdww5zbrY79ADwNtJvzVs19XEsFYi6o9HXinbwA6UHyX6aC7TltF+HtG5Bpo
# DATA z8qC81Wi2ufE67NcwLXretUpbx5bX1qyKnyv6V1hnwgC0CWP07H+3LILBVtFsfGMyWe60niBwzgT0PQCxz9++TPM99SdbvxWpvCq
# DATA jiJiNBgDI8R+i3DIGqqKXfjBAcvwB5tcLc6MBAx5IR+cF9e9azEjRCNRGEdmRT4tZljKMf1NiGcdOSxRcMyZkcu7ZPuuWeExzRRJ
# DATA HzrJNFGPYMZUUHIv2qCN2BSpHdVZeiFIVGMb/CGd6DET2Xin9y4wQGW/w4VTA2K3DFnnivHS0P1Rt7NaceGEoOKY4orMt/LlBef+
# DATA 7NIleFRJLl3SNZyHKdUrznF0ELTg6xL0ddgjP/9juEKY5cC/WrjfXFY1N1yqKou24QGerJJ6oqyfef6AE44z+l5eY+yy4+xhaWW5
# DATA vKCTIhDfFcPr876ALb55Z3vnu1vr263Nte3t9+5s3STNPzfkRU9Yhe9ur29REIV1W+qXN990X/m1eOCCh9Y926jX1Y/GmerG+d8Y
# DATA 6t3Zb1xZXVmuF9f+na07t3da67dvtm7eeWdtA8P30+PxeJhD3bjVzIqkm2u312+ZYvqNX+X23Tdbm3ffvLVxwxR2OKzJqJeXnFU1
# DATA K49Ha/daA6Wst97buAk9W3vz1jr0bv07a3dv4dIA+zHJwoG8s76ztXHDzHW7c9IlJxP1AlcsurLLq+WgtvfW33zrzp23ZUO03lpf
# DATA u0nVRveFaOrhoGLkomxmzUK7R5Q3XMg9D9vjcTbqUwDeD3DiR1mN4KkzPPllippr1i69kroMncobKZ9XqBdojay945FR6R5+Mtk3
# DATA 5SWxX6uRBARGVXbYax/lTapySmJbqv9ykwBWoYaQXF2mVzZxwE+EGBACBNICnmCK+NzPlGce/1DSsrxyAyApMZKCf/VzJeHvl9N7
# DATA o3t9xH19+UL+fgRYqhUe19G9R9JEiVLU3LCSXcqGZEegdvyDbYzC0jk2nWH7FC3aMDg0Q9Twb7Rq5dnV1dr+1VWxsqlpUXhQHGnk
# DATA eFBHssJJ3XTTvl924XPk3e77wjCIh1b7RjYab2YneHJ++GC8OdkHuv22QNVDT6zX+BPe4C8fSZfdYd/FdWcvWMfoUDIvKsnO6ZD/
# DATA DFbFntjPUOUnDpAEXqxyLz6izAKsEjTIco8QSgYhYz8iT+OPnz0lZTXrbQnC6Wk84anszMOXNWPTPOP9dn6vbzrUTM8E0RX29Muw
# DATA h7fXb31ne2d97VbrrZ2dzW36Epb0tdXVlQWqau3GO1Df2s5b8DSt32+P6r3ufl1LsvX2wUlWfZDtjwaDcbpw+7sbt7/Xur0G37y1
# DATA tk3fkEFyRDr1nIyfrf0JiP1i/b6ytHwddjecL+s8kfiGdhyQ3TolN8IVQdRwEavZAfwzStN0AfbQblLdTiK9G036daqtlg8O3k/2
# DATA rqPNkOFP8AFQxOYrr5Tgfk/qKEfU+9m4Pul3H+pD+hKbgA6T9L/lSCBefuUV+fDl5IMErqZhUl3/EcwMtbJb28O3r7ySWg1R50+S
# DATA anV2B0XXvQD/P3uYHSR1cecitox8JGv5cULlk+oRwoJmJwMQLA4Pr6cLMBV79iziyrQorXjJB6LRWrlRyXN+Rh81Z0mRgoNUDv/1
# DATA tgM+Hg1SA4mDCBmMiCPfBs3K89DlOmhVTb/8DtA/SupFkJXI+oKMJ3Ga+Sk5gKDHxyOU02M+0ngeqotLmoIqSDSp/+R9rJ5cGBYH
# DATA r165UkmoK24q9ZNs3EboOxix+o5dHdT44DzAhTYqDVD1C9QuY+hhkozVx+gWgbjFL4GgSQI4FuJpsItoz4nF5eV5By0KBbSuPfLG
# DATA Dw9mzMDBMTRZosErI+eDdnfMW4BYsZKKgu2eZIPJuLm8KB3D69CO4XQyahO6BvAZ7xDeEevG4FrotHsgolpKaapEu2DiBStqalUB
# DATA 66otiGivjax3iD7FPSpHDcWoYUGDsaKu3RNLR4GXQgHA6vhNeqIxe+DW6h6iAJJNyVNIiCJQMq+jL8HBMVRQG8LtpnX7ppbgJGFX
# DATA F5NvO2U8D6VvN5OllaXFV5fnPkq2q1J4j/HO2q4a9DAd50tZVVA3Y/XG+L6ICj9rHwpDqHKPV/F/b67D5ZPcWN/a2fjOxo21nXV6
# DATA Wrv0Bv0LkkLwLq2oJonz3HbWD5sJBvybcDjBYERTZxkJlRnr4VBpP/AehIugJk5Ned6rba6/08Jht8YDEBq26O8SdgIEi3K51uke
# DATA ZbmaAuo1scX4Jdzn6NMg4D4teQm3GjkPIJG3prPs1FAT1DFilZMPuL5317c2vvP91veuLL4GpB6mDDb5jbdAHnK+BCmlezI5sTKQ
# DATA 47c7t7Yligj/vL/UWpYAmXYH9hxuYiQGNbi1BmN0+S3h/SL0ganLMVqQmUAgGQyKf1tX5oZYCa+N2gT8eLfhoayOYw46CI8hnICa
# DATA RhhfH32RBv1SKV1afrW2CP9vKdWcvSFnMAOlZcTveFiqLVV0t6p+lzGjeDsH3vJBgZ8NdkJN64NRe9jiHpXgC7ZhAP+kiEZTC5xY
# DATA JzBzk1GR8sPcMc5e40+QDg6zbETbbL/bb49gFwxGJ8Kg6/2G147auMXNuJlBGJj2Q3QqdiAC0SkDQ+h+onI62Wi/sF2qTC4o58dH
# DATA abmwNTWEPMNboVc6TL+7vgNEEE9ifam2hALTWzBNjeRMzdY5Pruhl7aRHPTQzwolK/g/THxJ4kq5PG0mlxcXkRh2SXHOXQAifL8E
# DATA TKwycpR3l/Zwj64uLk6fLb5MGLzIkQy1pCoyx51tEThs4WMDfTB96cNIZnnuuGO6NxEdBtyieS/LhqXasgkicgvygrrkzc4jL6v5
# DATA IUH8/yGxwIe/4pzEKOBggN/OjU3yi0K+vfZDYGMJIAkIU4WbLJcl6csfJSEAEtmfq7QvIcVFs8jvOOsXsivE7lbZFqQ4ESVCoC2y
# DATA ZHRBeRedv6BNcbO6hOdL2IDW+GBIu5/8zYTfaPUGgyF6knHoYCVBxqaFliG8fp14wll6vXEvb7U7nVGW5+zLkqKk0ZgttQBdTciW
# DATA 1UJd5eBg0DOReHpA8YQ1rgJCF3bk78hgmZuWb2exRXqrHFLIKK5Wchb75Fz5bQfOMJYBTMXE/YRYiS/92/Vrx9rlTKlSOEM/Folo
# DATA LzaUCIxTCJvvMN1twLXgPHXYw2AeUNRwpliH1jrbxjqEbpeEWTw0F0mjYGqoL3qf9Aj2D8VnOTCHKecfosdn0sD5dRRJ8fKTB+QU
# DATA a3dAhacyZ3CBmvU3fP3M2RArv7VGUO1/k3KnhiQApOTUKn80aZOy+xAEWGWPfwXf4NVjCHg5OTtTguvq8tL15Fw7TUBxPJX8zT9c
# DATA Sn5wZnfkHNp7o9Rgp9nyG6/EKkI1AnPpfLBpfrSQZh95x28g3BqGEYFzc21xSgIVkq4kHvapVt89SigzyhNMYOhkEZKo2Z8Lh83H
# DATA Qt2z1pFoT8bHg1F3fGrNP7G0ulerqyts9jlMzezqQ5FaEoueixGuDe8EmLwFa8Ook3Zt0d8xdik6dgVFhL8hxXROqgxbRbG6unp9
# DATA ARZoYUbrseac+mkezHgL2z4ze/Kcqhyw9Sf5h+QH9Xu1B1mvVyVsKNZ8gbDV62X9o6zu4nS/onrKFnQgzGeu/kR64BzP02FGuuU6
# DATA nJZu3yrQzdv7GALBghv01Ho5RsaNHBtfmYy6SXN1cZVfyvnQA6hb+35l8VqirCVnesucvzLKfjTJUN8w6tK5wJk3Z4MhDz0V32Wz
# DATA US4n7j45CwkPzSnQOn2V5QnJCbVl+XdFVgaKjDLyxj0Gcgu86/uZHvaMLQNn2tsyZ34HCvaEv/jYC1sEj9zVULMrdZv+W1+20KxQ
# DATA 8PVw1L0Pr91vZ0wPrt3yzPnAbVef5KM6TN8oY5aifjw+6fF7WPcBBfOYTzJkKVuEfw/7KKnDf2rWB51O6xikHJjU71VvsORcRT14
# DATA 9Q6bw4ADyfvdw8Ok3XvQPs2Dr7YQx3GUjaqbg1734BQVkN2DsQQYVR8cZ/3qwWiQ5/LEqUbv4x/8Q1J/iBOATvx1+5wd9LqIIQIC
# DATA WWt/0Dll7cWiOSpHo+FBi9UJLMLBOVjMvfcoVEx7j9w1/QVHZxoDR10kBi5+HGEU9+7VSm+8ZJEUupo6Wf8Uwy+vx0+wd97xP3U+
# DATA 9XJg8bwuLLDRc2Pz3aut2+s7793ZehvvNN3FVnd4/2orQ9tqntqFb9y5/Z2N76JhmdpOO7A7yek03R91O4zKl/WJHEEVq/BCGGPr
# DATA KWZfJ0barqI1GFL2qzPb9a+fjdElpsZ1147gqMCKky5TVZT22+P0XKrSwD9nrj8dlq3KaOCTJfzAzXhF4xV5QPmd2sZ9TFmF/e9U
# DATA lL+uHXYxh2epDMVy9LQBl9Vb9ossgG5VhQIcOWYcNjbvX21wcjUOc1C2pKecJZlSV0sSF8k/oL2t2fHMcwGFHkS2CTqgSkesmFlU
# DATA bnMEhHq5G3675wFWDYbKW1R9z+pXe0dEks+WYqVx48kW5LxN8oMc0Zzy9vbUCEcG1NL+35Rvr5pvcS9Hij5E7rLd4xG47yj/M72L
# DATA NemNb7a7qL29efBLaaxime/Aw3bmMavwMeO68a8/oXY9hUCIc2AnMBaZvS8naunoz+jMqGghSpntzJLKUSUFLidpC3UK4SbkbFWz
# DATA i0VDHeSMPaVkIDzjVTk/T2eLr7Y+qyCi/YkO0S3C7Iulx9DpDYvSY+Cp+SZ8kGcjuTmtylagneX7L5NLGpHYIqdZnny7Dk8a8iQh
# DATA nmdLaYRIRgVhJ+In/4S0UmiJf/5jAaAiiKpZLrQgSrbRo9TH+tV0vVyQPVt9GHURtGplf0iSIS0/SFXAIY/6K0voNDVBVefFraRy
# DATA I6Xc1rkfMhTtuXcbXeRGEiNjmETXBPG5UxfdIvlpfjAOgZblcXCFRFw3uWShn6ZpgDKZU5R6mMhc5bSQ0oEbLXqyeAG9sD/uEfm+
# DATA R4Fu92q1y/dqSp4T0kt+UqRTGo8UBj5SycU0pkEOXbOkO8o3qzztePEJkpWQDEh69KF3OeWJ8xMPa190hQhkZzwKjpLur2IGrG0d
# DATA upNZs4lHAMMdA8odV6wHRzZkQs7OCXJI9SO3YA9p2eVNzHG5q3QqziWonsMiLoZfqWu26OujB63pFYRnUpVHPKwxbXtd+beTxUjm
# DATA YL8P5sOgd1BBfGYvcNZ/b/pTGIOnrtMYb8TTs2smFn110cC2VNE1T/nMnlHrS3+oYQ1qQ7Ijul6nKdvSENLonKl7wREC1CdGBgja
# DATA j/HUBOGhhtVIFtFVxBooPDlfcJyiI0y9OFKrdmZc66GXpD6xGEwQYaYWIvs23lh0RzEnhcmeYVs9IgMAWY9IOQpc1EdsayLIQEJw
# DATA UTd5jGSFuW92zT2N06k6tlB058RWLxx0xZMGAym6bIWvThe0tPsSXiHOdMW/KxUwIcLtEdG1gt9C9rHG/rzObaFHPW2NZW2djpsO
# DATA qH3GgnHDS8/NkSgey+Q43IciOyZ26XWPjsdKNKjIddVC9VZTguHJeQ+ekwMfflfHHmBgBrvIEeCDKpyND8Sxrs5vBVhJpgI7MJiM
# DATA h5NxqT06mmDIgB0IHvgRSAASh+PJj9po0jdfI8DZEEaZtbhesTKiqlf9KS4FS1csV2XfAGxVv8Pl1x8OMWP4DN7MnCq0yv7c5Zj5
# DATA oKGIpLuLDicuRJ6MiVYK7eTfYHsqMY60mY87MM4aKgqHpfKCXiDeAyWSsw/bGCGNXFSQuNXaKkk90aXhbyju874u5ueUMcYjbLkt
# DATA GpppCOTPmriVh2PU0ETs3eSOUvjJcKCpwz4qVlHwqVS7SCPSdo+BJ+XaKUc1ShGOkNI//pht+M+eXFcjY67PyZ9pRNkH7VGH9UPS
# DATA Y9W6eacOPCwoGcAtv3E5b7tpd0jOvT+k/5JegopTLODx4IE9HOXZp+vbpb9oIvgvpHz8ktKkTJT3Xye7L06W1kPKfQbVTxCIMBeH
# DATA QP3LwZHgSgvVc/bkFW0WGQRXZSkEvI5b1ka9tE1+t0vD2PM3cXF22Vrjb6qYD2npCqa00vW9uGD3+4Tu5o/JQ+Mfkbd7/lF0YEpT
# DATA MOdWLupQwU4NOwHTPqUb1pprf4oyH5hRG2bmNd4a1p5mhRuLaOEY2gdIp1vwLQ9gOS2e0a21KuVR/fD5Twn192NfwdHPWNtH0mIt
# DATA pCW6seayEcA+S27SdWb1eb5Dm4iPfSURbz6aBjiGfD2mFrwXnscqOoi1kX9Nz85q22R1qom73/k5ooGVlq9VkEFdLAehSX7EvN2I
# DATA hCYH7cGRH4253kqysoKCuE3ErFxear//4P4bpXudy+V7NfsfqE0ojAw4zC/BdWGGGzeDGz2vHcGmGSK3hL5dMldFq1ylfNKsO/SX
# DATA V9ZpHU1xWbJ87TL6MikwqeXaykpt6bJRzlu8S+xeEu9/h5Dan1hXizNcYXpYIzi8OsYTmLO2m7TkxdtXuq8/Ck7k9eT22o7sud/i
# DATA PkeVAHlvMQcAvxRLRkzXlO0Z6ewhMDsP4FqpqvxOTKP7hzKE+LktHo76MJH6Am3j52oI8PCJqwh5ouHLL3ToxEEsijQ1RVmtv8V7
# DATA Tl+W5gAJT41/9vLIWb2N9u1zxKAnrRa6qeYW6JRooamBqM0ndlVHW+/2c/QVTTnnA1zRNpSDBl9xNfsF2U6KjEdia57DcHSTDUcz
# DATA zEXrJP3hjnAtPrONRfpL384UFt2YahC6SAYW+fEC1ahlomoK9tj/lw1KUziZQpOAY+Jhf9UnFKf3GI8uFX+KN7aG43gBYOXriVO9
# DATA RRi07UGlvWCgesQnVAKwn1EOp9jk/oxnNaMpEUALjBJCQ4oI5sCWT8YDnD2+YweHh2mBoZlIIXJ8X5KnCFyhfTUL8BWFNhI1/AT5
# DATA EAxv/NjGnP+MnNwikYoejFAMXFhCXJzM0pXk0vTkW7t7ZSvWh8aMlwMOsBFKXvO5BIhrg4/RHY2GjWgs4t+9QD+0V3KkOqUmuGFn
# DATA OYi4jGs1gg5crSRvZ6fsRI6xBOT747g3mknsp7E42bBJdOouZVyla4HJuMXwE4GxNrL1T2GTfUpmBj2T15NipPP4iWJkV50mk+e8
# DATA nXOcyjfSx9QGvO+PS9IcMu3JGpyfxnQ4PDYwe3bJ5z9Dh1kO4zklZQh0MdhFcZ8UJimHQN6OSzGgUW1K10hrOsQk1dEuzXRlcXGR
# DATA ze4PT5saeYli/NjLnUr7UBcFOG3eY3LEhxaWqAU6C0D6W4SAoPztOSBYP+WTQA/J+ZYCMFPtjJ3a77j61dUV9bTb3x9M+h15cY3f
# DATA XLI/8b39dSxj3OW/e+h1xZBZu0t2/GI8NBP372PZGRJCZ6ivG1pmh2I67TvO+yU36ytD+pB5yOnuS80Znfs1eRNRjDrnfrB8kEnr
# DATA jmkhPLfkOa8G35SPWSdmD9VZjD/nUKP+2N/UUAoBl9w+e7Gv2kpgHb/IihV2KRKpaLIzfUbp056wVuXP0l3TNY1Ws0txKLFETRID
# DATA 5Z/fyMkNs+JgRiduglM6rUTd7iU25fnPkrXNjYqzPk8RHYNRTR8l3xu1Tw1ww1eSyEmCUgi2wYImnX4Ko+gKBVng5gyhEZnU5C+w
# DATA RGu9H52DaS9+ooOeI/0Pj9a1xam9NZ2FgvN0rCDmYc6Nxhu+cOPpkXGqBQtxZXYM01948mvJs3/2ky05vmMS14E7VR/HmpXty70r
# DATA I2m+fURglXuFWsVMayD0tdZuvrNx28V9mY/emfwtEQbfgGMHOA8e3nUx3nYxcE5vcHTEOokzyzcZ9RMMoYwyzVBh356BDPGwim7g
# DATA WGhlkeBf8BEVhUdXUvGxRr3gQKU6Bxo2Qg+pdNLvoXSYjwfDYdYh7Qo3j6lH+a8AganQRVnlVxBEyo4NJXweVDPpdU+64jDdH0h/
# DATA z9J8cIg9W1pcvXbl1avQoeP2qGMenJ+fz4cQDfKFcnbioQsX2BReMOvfZ+x5Qtw2S1pPMFb2flrei+p3KZyzuevEu0lgUYM4yfhn
# DATA 9we9yQlmDBD0zSoHQLNrPTrTG1BORvXPG3VY5TqMoi4PCmruZBiAl7cG/aYNGtnZF0/0fofA8SitvGShPYYDOj4+Tc8dPEkGA539
# DATA 0Xm0G/z64DgD1vIsHcMOQ/Tl9MY7N6vbb63fukVK8Mmol1QP822K7mjU6+j330OmHKduqc51UM4NsgnAnJCv+yIp/MSCTJs6ZyjM
# DATA 8ahLKM9XmQMdjVvDbNQddPgs5DYwZkhTAlRKxFgaYsAfYxemmoBYNijEIkEIqPjW0gBwjaXXasjyv+AmY8+O4xOK72imV5aWT/a5
# DATA NgXxB3O883c4zLs7N3Adzf5SPTRRGxb665Tm5lnA4VGrm6PS/TSp3k1eeeXMwdE7T6od5+HNN8+DxVyZtZbLi+dlJ0IvL5hrPjFy
# DATA cBqv1ZZry9V2b9jtZ3/DQACNdra42r6yuLySXescdA4Or7az7NXVK6vLB+2Va9lSdgXoyWv77c61a9eyV/eXD/dfe+1geWV5/2r7
# DATA 6sr+8hKayuY9t0UTK9YY63uyKYnxB44d/sW/OJIWTSsM4cVPgZafZCewZ6pDiijidxkcybE2ImGQDvcLf3tdk38oTscvDqeFLoxX
# DATA X32VXyF1w78WCwdUvE0MtHD1oEdAt9V8jv4M8bL503aJhUBukUAoBVPqkDgiiuqARIkf/eto3EMx3/Pctd8zA1cMoVj8JcXYqih2
# DATA /0XgfBb5tKlYCnSMCl4jpPC1xQqGxp4XIjor3tAWHNg4zs6vXwj7pPHeYmIDPdT8HUO6OfzXU+YV0yjeb75rIxwHzvp7cVoQrlG4
# DATA e5lraZ5dusTf7io+hvZeYdhAIxYzELkCp1B6+3tF9ZEzPOQcQs772LmLsRzBCiP3sRQ9tnEG4cUu+umnn6QZQq5L49QjPczQiP2y
# DATA XP9mPNj3ugopEj7g5XINEeZKo+brylcqe9gdl0a1wftvLDaWyuXaAdnES2WvBLwqol8Olbkyi8osLUcYi2WXsZAbAmkPHnHMHeXl
# DATA 1lUExyKQhlpr5u7cc0h7yE64rI9sFJwVfltwKvhtY7m2tFR7Ta7GgIv47p2b62/e/S4O7GTSG3fRro4wIYvIVcjOS69hADr2FshH
# DATA g5WK6s/6pDOcxlbEueDgjNzArnKGGMLdIxdG6n9dv0IwvorMSBUntVHH/5pn4pNZ539ta4TVuErkdWZVRBm/vGr8LGA6QPKMA7VM
# DATA 1pPEzhym/sS15gYxbxz/ZTkxY5oShkhRSxhZddbJ7+5Z7iCUnsM6xZGkwU4hOpJzy0R2YFIzxVvrxXlY4aWbDh+tNTFGspcxVqZs
# DATA DmAe1LaIRiKnlST4BoTX3PlocFTPJ0NcHULSj3U5pNxoj6rjPCjuK9YNIXsFXx8MRplO0RD7HNfRLbUXZ21IGYprGNtHe4Gyy9ee
# DATA 0l3AsD3W+3IoBal9u6fAXYKRERRf8ZKMezme1aIL3gIzKqJc9LaxVFtZAuJlSFdsfy5MY7tjYKvTdhpjErFntaFDDCtA/mqduvjd
# DATA USGiSNNJ3wvO3UVrnX1ELljhgwcPVIUxfAXs414kJsJXskYC0aL7ILLriiFefRgxTUvtGl+UcJ//ObJkmb7OzpMVJMoKt2Ukpzry
# DATA kF4qLfzlV+2nyqLMR5E8WTyJwsMJQmfDpiN+xaRM0QVtHJ5o1hG2Lkv2k4enPBcPT8Pucv6tRqKMJengQT/rWD0ldwq1WOU5lYHi
# DATA WGBzzXdHvTxMMTQVAP9CYqGdNPTMaXmTwo7F5cF9w2MPmPtph9epYAcBUu4ixC7vwwn8WcP/rJbKZS8iK5rMXB2+qVJYOcJ1OOO1
# DATA AW6briWDzV0KvLbJ2m/HIFbmIhtsEPNKOWayGQaeRmy4WOwtKLUlhWgLOM5w7v3JBtjp1hjHFKvMY+XC5l1YXmw/ZouJ5eqwk8zp
# DATA rB52uiNE4SmZOBH5nNQtKMXkCMRZ4nSIeBb/9r2dlpPxAn9srd/c4L8ozYOdqAH/VvkX0jI5JUkY95mbDAPK3dzYWr+xo34FySwq
# DATA sWwU+NBkxYFfThIbNweTAj9BJVqnFdHCsHPSBT3JKGWBKWilBw1crLTrDTniRDoAzAzpXpCBlrQNfXRZ7XX/PkM43nZnIXSzYnNx
# DATA 03yEbjad0jRgZOLCVfRxu+cnIJDu6qaVcRqmhBsj2qxHMwWVs2AOxLUPlQItYDVQnm55+ZLcJIi5ynfciPnLoa07Spsk3WBkopsz
# DATA d4EVDyCdcPPqNUIX3hfJn2g5QF8oh6Iy9V/AS9b3ldPZw1QgbBRwIxoMewA0jnJXFORQU6nVfWyOqUnV5s6dhYhsGOPnp/qpeAl2
# DATA zvUhdhK0B1zGmU1DzheKUQVUuqxoiH53FoXli0El7dIzaEiiGheX5FZh3XRRzv3hxPTZjt4qCjukkiZx2UvNZOpFXcg2BIkfrcsu
# DATA 7CD2I1K6fEGYAtYy68TiJnjglxyL8EeJRfiSXIk/jEY+U/AhjR1Fk0QHHir34hPK0WDvuP0MVh7obftwjPxku9cbPAid8BQAdIyE
# DATA 2DBZg14HxdAH3rbmRsqOcq1ELWqPhmkt2NC2vLrZA0kDHKy+g1cdqyxwifi/tOsoTKag0M4x1Y0k0ridOwk3OcxHY2HuMxMcsRmb
# DATA fN45i2Tui21ChMboCQLCS009yfEz+KdOnhMTSxIsOYNzUqcDYM+BNcg6pd3SCa80Oi1jOLf83B5MRgf2g5sZBlsQPbeebr2XSlpw
# DATA imyTDLXvUHNAQcllXG1clqNz2r8t3SP+w+xg+W1tXpzL0aCHOVDT/W6/I7ouYkkGeU0WWvqz/s7ttRt3t3daW3fuEA0nNwati4De
# DATA GhcZUodw5TiklKyEumhVvRIvdcuFivsjF50ZmXgJ8VvCHlDjtCEA1DMFTS4fcPXfSu5gbNv4OIP/G2V4TyinlmGv3QdRVFQD0uJJ
# DATA +zTZzxABMuvUkvX7GQjsKlmmVEglKUC+vd/tEUKJZM/jPFh83kmxBXcG2Q+R2hK413ggNK2L4UkLKuMouwfxGv2pOYlVlnqpF3PK
# DATA GDcs1RgdxpDeTU1VTnEZMHRcCRLazdSHhECXtFZTVYApHSm+CfeeebqyZ8cyzU8C+OvlPbV/SMYAyWJnvcUyy52tjfXtOevL6Zgq
# DATA PzCueslTjI2yHhzb+5SBmoqbE1BT71rjAR8olV/dlCFOPfiwm7fm+tZl7p0MddIrXFv0MVUPKKFmTpf+MoeQuwHX94yptEoKNzoQ
# DATA 1d129RABqM9WljH62q0NARCkLufxErFv8RXYVQu1F65FeIrpl9631i5iQh/QgRh5RyM3YqcRCDsZvwuhV1wL320+vu+I/RPl+jdh
# DATA s8JakEHxRnu41unIXzdHA0IA2Bx173d7GbrJ7TlXqMehGG6PvO7DurzDBHTGvmgUv91IzihPSntYrk2Gw2xEmw+nDuM7ug+h5rXN
# DATA lko63h5Sa54IhBknAkKjcyXDXeMClOEiYG/4wpF+4T/msqFf1lUTSSysRqz4IqmoqatPPgCW39iYzuenBHYTNJXFbVQv3AbUz8Oc
# DATA OXewQy1KXlww6p8c8iemgobmlpFBjp8yg4NbYDhokHEBhXqxIaQR6xemJrWsZNGCoZ2rgde/9dtCtIW7ltNsEXEJVQhWmI8CtZnb
# DATA KVfi4fV7nUkNd7FVjV9Prd0/OI5kQ8T4FicbUjJP9rXnn0i2SnY1Jt8aNyxBVBulCyoiynPqHPAqxBYcQCOBHVSCPjUyc7yIB/IR
# DATA 7D6MtPjUigZR3tQBGOVT9RBn4GuQ/2zSqjlTb9w2UysoOQe9NisOIhoKsnTwl8q0ZH9qiSqljmGtQxUX5Uq3SxCRQOAa6yFulnF7
# DATA dMSZTvkvW+VqFa2NGAQnrbN9rU7rNp//BHfdVGW1IK1LhYe6F8UcjqUTE1UNFPWvSamkmTi5xR1ZJAAZ0vPKH5dnaJ8UX4339MNx
# DATA iW9yl33UK+1GMwpnTeCdtCr0QMBuqG3GT5B+uKB0mnOT9mXni9jlyLR2AQLRYVQG3laCmkLfNeK8Yck+W2YzqqPK5dzTK1jA8sqz
# DATA d+oka27Cd/7EeaakyGnpgYvq245MRSk2Fy95H7IkS36IPAOWwiK21Z06CdJDnGBZ7FNqeacNkHs5aDgOclyoZCqIUP29MH0RqqSp
# DATA Gd+mspcWAhFH7dFGAUxusFnNOYls23IxXp6lXI2cRtyZzDiruvbiZ3zqvKGz5/MP4dp6rBKZIWvM8WNfEQa7P1F8JQjZpyuNkhsJ
# DATA Lw3/x9Pnda1s0jg0E9vkXUrjUgbWYRs1a8eZpLLFXUQqZH1tkI1e/t5NNzrk6TnVUk+ZWfk5/lkmi/+QfQF3xUPPkNaKZsvjBDZU
# DATA LB8MMBshCe+7ETI35cLDzaRocdOmc+7iRy+fgtLoeK5uIMd7SPVyBt3W5E2w53AyrJEWXMg2WqhzLyvL8xmTlUaidE2KJvO6CEVE
# DATA v03eQw0ZsUXacSvsqpXbMxXritT6mTqsqs8d1EasC5hSONs5oul2sm3chzvt0Ub/cIA3HLrG1eS3ha/YIjt1BmKoZLAtocG4kmA+
# DATA T5B/bbjFwbiNyjXoCGXKlRLQu5ZJZqFqae2fjmnGFnHpsMoaxoi4cOXyMHk9WVpcXr10aZn2BTUDj64ml9TzGAnAMYqOS3pikvyi
# DATA bTDr5KQey9uHWUIhXHZuJv6iVthzTI+JHTE4h5gIBnOOPCycIBpQOJ+qoM+wkZcfUAZTsS7pNXrUn/QG/aNvpmFVeVHj+bA9yrPC
# DATA tiXROhVKOBsK3C5snwb5nZTHpOM0y3XSPRopnozFKPLqORhbklRLWkKfvqx9UtFHAVenRcvZXNYbZAUNGpiOhV8sLcL/pI8vv/zy
# DATA mzgxCSe+Yd1rb3DUPYBdRpuFpd/kwahLEEvd/nhAG4cAGxBC4j52GrqR1aCyBYfbJMHLvmrVITkgWtlMFhd0XlF1Bgdwykv412D/
# DATA h001PPYUHH2Q0ki7cEab/iEmaBCZFk99mamEq8FrpnHYl8vNZMlFS21z6mfWCFIVNZLBWeflKyG4ltfticbjGn4NUmp7H+TYyThj
# DATA UTWt1VLKBtsOsl+aHXS3Twe1H55qAhBFGCdsmLuRRlGOpRfdnIVkxZjox4zalugJg0eyuctTeqU3cT9GcLCesDdSP+dsZjRw+9Hr
# DATA 1i5OqrxninpgkbmAqumDlFBgrdsNR+pTty3mGcT5LF1i5WlsGm3BzdPeRgWlqSQ5yw/aQ6QAsNU6UWnMnTJZvKip2ZrCafDod/ua
# DATA iTec2rB9iqBpHiWSXkagwOxJcBPMLy4iQgryqLlgoETSzc/U6jGdgDNpDapo+Wrc3J/SD7xujyfjbg8zHrzfmuTto0ytZu0Q7Uff
# DATA dnbo5eTqatH1a6FTwek4POweYK4vTI33PhFZYLNOGPbaO9A23Y/Kn+pWluuAziv3KhwNfyOZAy6wIVVmc/jyBM6/AcNV//tWsv7w
# DATA oDfJqTAmosYDNBxl93Gmk86EvVXU2c/Zqwo5UXWBsFvWQiS5NXa54qws3QXpw/2UiDsD+jWmbsaDY9gAJVp/60yQt99fJ4uDpaUl
# DATA NqUsDq4uRhIZsOGOWfuirWeSf+vS8fO238OkuJa1qA0yYhctNPJZJbl65crK1YJczkJvqJbiFM2FK/kAZmw8mvRxNToFOap5Rmu4
# DATA NFmJGoqXM9NSbZKRqaCs1HcI++O4FHmd1w7z0/5BSZWDSewPFOinBomCG0w7ggxPY1yPpT9W28ahvfA3e5JbyK1orTFeY+h2gkKo
# DATA HBQUnyjla1U8zqNY6Zu0H7FyNJ0j3nfTfruxuU7Ps9HIfy7cT/eEsCLQJN1GsxLBo49KSxjSqYq/3+31rOI1DZ6qvVv5OUmGMsmE
# DATA BwZFtIHQ8UUMgOCn8JMunHnF0ZNYboXr9A8efdhluAUnI18dJV2SlzEgehqqtU08KHVKfG697nTbR/0BHPWDnIFJVWFoig/X0tWV
# DATA a6vlWiejFOnpZHxYvYaRT9iVHNhHTu6bRlvESvwWdciBKveg3R2XFAT+skU/hFZivNaNwaTHnNUhCL7MKiOxIB7PHoPRN3pvnCxD
# DATA NI2BXxHybdzknHB36Y12n4QOuHR6p3SwrLvnunZ2sI4IEHWKcu8okDrqSygt6Y2OWqdeBtRmkx/ISVFezxg2YI1SdG/YaM/erLS5
# DATA D1DXZu8NC91/OMBdE7/bCnaW/SpYQ/E/7reH+fHAPhSkJYX+T/pNN2EC59PgQs0CGmUDr409VYZvnBAPk7VE8FvUtjhpvw/yIl+Y
# DATA CBxDOeCZdduHecPoVtoOP5oAuwR1HWTdIbrPSH0Hg+OMlIVqbLVkC+aOQJ/ez7Ihs8qRle+1T+G/QIYHE0qlwiNhwFxSMGPSCJu4
# DATA GjBdNVClu9vbq7BLsTBh8+aXUIfLdMrB9tWdEWKh0XvFr8hSv210BI7W71liuxGLrhyn2jbJbU36feKBAuPZv2tIc41u/hWqUgvV
# DATA z187dkLBUrLUsZQuRnSvnxQhFPEgbM9xzygqOlirMClD97StEH+i3CIpmlngo4fCRhu3rpdsXa5o71/MiQSr92zfFqbgF4QxoEC2
# DATA olZWb44fTVPwp2YmIjKBlgIsZzQ7ZVrRSXX5DJhi/GBX6SJhl9OU80NXLe6y5FO9lYziFydfFLIFbjVc317Um6BwVv9I+R1+Psf0
# DATA GT1OMImWczhOU0eyzVpE0zlnAY/mKqmxhsKMLd8SJPc0NyJzvzMEMZ0kKhQoJt38mOhg0t7Pkdr1sqM2pWzGIBu3MrOd6UJj1qqO
# DATA 8Cl4mcKfJKUJy5LXktsZ5uXOH5AvD1FLEPbRxcOXt6bc+touTwNlTsMyqsVeF3qx/muYs8Yxyj+NLq5l07nOzlAI2PkV2csErpaS
# DATA 7hKk9IczkO7jGjx1ikgZhb5USh95SfbQ6Kg32C+ll9Kyt2NRl4ccFuYB6OGalQJhVqUVcEgWzltJvdFuH24GgvK0iZyaL4TQtP+Y
# DATA PP9H8o74AzpDPA7n9Wns0ExRKWqtBg4a1przflsjFBUcS6hFGkZS39qmAEvRWzjg30wx8/GOePz8Z89/qsyEMccX2mO0KchZ2iXI
# DATA 3gTQgDxZPFgsNQtTpXP0LNI+BTEaO4V6k+nWIdNk8J/lz1SuEGdpOSqPMgXgOso0JIAk46rRjeLYB1XUMfIq0W+cM8M8HcpSeHAE
# DATA Pd0KXkPlSncwybFf1mOgZKhWOQ1OFLGGyDGUTM22TwK/j+uI+d2crndcuCUZrPiXdBkesWHSVdp1j7J87JVlkK9I6YI8QYq1uLp6
# DATA TgIFVjn9oHs3IcHpK7pHsJgMgMmJd4G8fsleo2j5/lQIq8bK/SXCXwbbHZ0ErcmgQEqKtydkvDq8qz8ctQn0K/K4qhJFnbNMqFaN
# DATA 54czFNPG3Z/0Oz3EY5zbNdLu1Uuzt34dVSI8pYUz+s/etDxRk/I15x1hdvapyjT9mBOtWbcUunCQLwFOqMvnPXtEKQiwmp/QM7UM
# DATA Fv4oAn5SRY/RKc0kk5e0B4/dxCdOB+MbTJ1Q2UoWHYZTg3+1eIt65Zg9njpV/zpXijlnbn6ls7XAoCl9A7wQ+iuXkb0JdQa2QV7T
# DATA oWR9O9cnipWkjwM+jTiSLia2tRTT6KqcDAcPUO4b5DnGjSFrddAesVminz2wKmMhwXK6TDYn+z1gwYjleXA8gBaUuKlMh+3+aSK6
# DATA F4w6qFkaHa6ly5DLFuI7sr6YSIE2rs1YEFdvmIngXrFcIOzPJErHapDy8DXFvZqi+hqk2aQ/xXcedReY5iljk0HDt0BQKBNpuWD6
# DATA STeI7VXw153W1s07t299P/mAfynOXT+4fec7d27duvOeuyXHMeKr1aamSS9zsa9Esb5knZb9Jes7SOfbAkkfpOeSXDqCyN8IJMk/
# DATA KTxIDObD3uD0hCNJi6KgvW9O2qP3SfBPt1TFyf/z4a+JEVGJ7Y1PP541xa7BAbvXF1AlgT1SIclG4rPSjhY7zer0o65JWSfYtrOb
# DATA qqbYEcZdDRUPTgm7zR3pJ3bA18q5jDghfOATLd6tof8d38M0uRwbXohul9faHcYD4gNiDpFlmuZ002bd6lTIZC4pOe8ERCqW/its
# DATA NfaloCZjwifyq6LFh5317F/I9QxXm1NNfMwuaGEIMRb+H7ADEDf6J0q6sW4X9Z3dvp/9jbBNJHuYeNE1MPfCbprQ1wFBsruhsF/2
# DATA 9mK1wnXgpieH2+pr8s/7xAo4nN4YkzE9oeU9J92jfm6FwdN8XkZbSGKHfqE8Q5w7q6O+IrWVDLiqz9GT6x4+P11EuF5KSlTnkNIi
# DATA UzIyvPZrYkWxWscZoA/pBItfIoLcWzdbLVFJAeiWhFJfUlbKD1nho9ArH4XtIsrlEyDgeVLttQOQJHF1/yMU/BS5BGhcPqGxVBLj
# DATA L0kpTrBzlOgEg0MJ6lJCiB7TdsJZeJKobHLPntbCBlPeiwZ/XX+DMtVTqZRz0j0yO5r9FfFMKDzBcjiW/5PSynxFwO0/8+IPyAsW
# DATA qgwrZCC1sDbs5BPeln4sA2zOsJ5RdgTiDsoP8UHzacUqyNf2oBM9dPAwYfWxQipIhhRjRbZGofV4tCawolUDChQ/+HuRWC6DRFiJ
# DATA QHdqxMbqsJ3nDwajTm38kIAcLeiwikL5qjAwV0VmsSLCHP6B+Fpu3JdL3NjnJxQR9enQMFlOMHxAJKkeK+iBmS7hN8RoX3ZDuJGi
# DATA q4ZZfC1UpHhZGDPUxHX7R00xoZUdN1QizL5uhVMJkZ4BpAM7Czoe8O9s3FrfxhkOmF0zXOtyiVhHyOhOZmp3yGysldlwrxXdKK4T
# DATA sAPk3VOiSSd/2XtKEO/2O9nDGXfO859VkOr8ODEu6ZpsUeKNGCFP0z07gansYdqejHShwFYdixCIGR3jjmsOHLpTm1owXZOnTKBo
# DATA UPzaEmGUtdC80IvvWQ6pmYzjcEhxwZ94IhNNFRJ0pye8iqYKh60rQr2Csw7z/IjghR85vJvZFMTMFNRbdhe5MI8rXafqLqeamRlz
# DATA srqYNixoIXWfcwD+ns+Hze5dMU8UTihOx7+5uwivtLlnQkA8PTXcEXl2e4OzyeE7BV5HREGOslk9/g1fz7Tn/ykCNN0QRuYom2tP
# DATA TN8XFqK1NzFBA/NuDn+DBE1E9go35nF85qTLCTbsWnB31gOIF7iaayLUyqku7zZWlt2bZeYZDmOyeP2jx1kWmHfEpK8AEjrprEqt
# DATA DRCM4wLLPc9+jy8r7/RYnXMddTPqwkNuDdECd64T72rzcH9kDZZ/V3wiiZo+JO0UDS2hj56ofIDPnoY8o2rl22GNr9fZqCWYxtVL
# DATA dWGjcZ9SgI/LW0ZzED57WkFtlNbd8VdPn33Omn2Wmp5EtXJhZ5ERkvn43Rz8KONxy+5XQvw0xpOTbROih572R9wITuWnUvIPOg7V
# DATA ye8Tsrm/sQSOJyLBPIa+fUZ5s3DgnC5JRAiSRMwsiUCobPjA9ivtZlR7B2yCAh94/mMlC4ntndSGmk+x8nIKD6NoRZx7oY1puBdW
# DATA 5RA+mpxactgekbPoEf1dWxsdTbCpTXqjNUFwYputFvDgrVbZ+hJF9FZbPimlg2E2UmFGB8cD1Is0BZ8VMRqJF0Zl4UCSYYxH7X6O
# DATA CZ0JIhR5nKqw2/SN/TcDiMIvCiRQydXbI2KryWWkKgHrVRuajMHXCdgK/z5i+HUmbimlGcqPq3yUJEt79/DUeuCQLIQJDR5K8ofg
# DATA uXSeuzYZHqnsvohI3B1XrdTwmJgJterWIwUeX7VSUKOxyvKaoAZFdeo9Vq5Yto/FSFx5dE083dhQVTpgT1bBa+l8/KUaB791JmOM
# DATA CKV6LQ0ojll3lV2ZVYzKGSK6y6pVFa97vaiACqgsLKBckKY2Y2RGezt7vHhxGxaM5LRWNL5fcWdPCH+18D0vfPF72VicHWxqXzD5
# DATA RT6lppE4OGEQ5Ogob6JSferYYKdN6xiHp5rVKCxpnemqE61dUN6cG7GWNdMZPaVdCJ9VCX8FPmyTVa2Z0qZucSbuqU0SDPXgT68D
# DATA AWWrJ4wqY7ZdUeLVPWuIuZcFcWYrkvlHV4BZHooXgb4TLN7gU0o7O2ezCi33RWcIL5OqAvx9gUqYZrubo3DU/kAp39t08hS5NObc
# DATA hs6nfO7n66XLWwddXlqcSYToejX7TaVETkkpJOmadI38dvZKXWimMaVW8Vs0rRnBU3z2pSz9g6Vzg/aCv2qaIzGAoXzVFLhf0EcW
# DATA eKyJatZ4I14ee+szFaQs9jF6iFiHGLVH6enLnnLK+kyb03z0cmpqA7uMmNGba7fXb7U2Nt+92rq9vvPena23FWSTH3gdSzYvyChC
# DATA HA12TLRblmdJ2csBTgnDkwzTy+UOK81SVCklaBvSd5M/mIXhag+H4eHJZK+040/Qe0whjccX0WInzSKim3ZLg4HnJX8xp1cpTEfD
# DATA nQdl7vTrqiTBms/RY4vpaYRbK6jRzwUSh7vxu+avt2VUa+/3SFmHyBLzYYIR8piBvwJSsHbrlosV5hg0VR5FEo0ZCcR+PTTQZ+SO
# DATA 78Ov6+OCU8b9NZmhpf/RjEgOuoDTCY1rb0YRTU/COSA7CAZGSSBxdNNG2WE0N0FomG820dUilltyTmrgLqIzd3ImT2FHUAyIlOLT
# DATA 1R+k0zenLQGZ6eUHLXyZcWRGzWBmTK3PF1MutNkFzqMICEz4xBbwPfy9PCgLsfW6OOfUWkWUHyp2YPowY6KXdadEwkMuSDSmCnGW
# DATA IkCK2TElqpg77Issoiu1Wul1c2hs3JIXLbmS89glGFJN+iGfmNtxdhIxU5Nabk0u5AHv9VJ5nkHFtATWHi3Es586RLMPL3bxeMoA
# DATA +6zgi5a8cG7kKYtaNMfTO+HrH2zrEnPUTjcuQgciigKfxigflKIDbJMEZrsIV0Sqm2/n0RNpTvvWCk4j688rnt3K0BnzmYn+cT+V
# DATA rRgmoDQdIbm6HCFgIgG3YhvIxtJ2SEbgPj9taJVk1gg8h2B2iu72h5Oxg6NDHkgNY3xFMZSdcRuO3yO9jPOUHCFniOsU6ksxIVY+
# DATA v6JtNk1h5eTXoFJz7aC5juzU5uT0zrddfZFj1jEtVK+F55Y74MCoU1GrG7QYFesISr9m2PcRy3DGRLm6VGst6HmLn1+IpGjVcWPa
# DATA 7lGlSrO4BSuVV5SMqqQYuLlnjDXQ107voZRuSelpPQ1pCP2QL2d0y+jXfS6sgplCCJdJFYltzYvOoCSU9Pusr2v6qS5rtfODlFpT
# DATA aUNUSo5I79fjma5QAIKBX4874iHvr62JVrM2tvbefMJy4bWorRxTtwifXChWmnYyNd/Lydr4B8PMh3OLiqgZ+yVUXDV8KUPblsIE
# DATA avEmnS6WL9IBZVmZsw8qC/efuxsz18ppa+aSaeI5h85gZtPE9GOTxS7XHA+qk+tofsXKpTa1D5K5z6zBLIZN8l/lpwaZAP6usTdZ
# DATA H+WH0qKVS6JF9LXVss6YxBaXgzp1vjUXnbTOiTCnuDpY4T3zgDRjWPYX5NJJiczDqD3dkZo4QtCP0rCicq06m01/ZrrKQbIuxtB1
# DATA 670OhrtyJaKIVLlN8WcppABuZj1NfWPp7IwdweQMmCWRmY902rum14B6Xkmc3HxWMed5OdADzcrrB2Iv5fyhcg+yfbSDl4b+zQHT
# DATA 6Tho2pdH0aZn+3J4X6qLht6X5mIgdMZR+3KcSrA5PaY1BU7BIqIWXqGxF3YzdLvoZAMVhpzVjfYH9rvI3onuM/uhnbCxEkmTWLxf
# DATA woWfvWn+DHe5W8U6guNtYtg45wqdUc0c/Mr1F+MWlI+DFR0xLTlS0835oeoUpCcEMI/LlZGkldMMIlQIU+/Nm4LPxjWg76ZmceJ8
# DATA 5VPl4NmWjhjkXSzLHTQWS2hXnIerKWOOY2zNWB760hYTg8RlAcs9NzOuVOfa/lyl/EQzckBP63Bg9nn2GxPtQC7Of6RY2Y/Rpfnp
# DATA 9AwqQToAfZ/OkuzTRrChJeVZ7LKN3ySxD6Lp0NVXSLgalLGpZLilsBQTeJ3iuYV+9yX7VTlm4Wgk3SGsDVrPat2hlgK1RhQJThcI
# DATA n4U5UjRJhGMcpBENzEKq6r0CmHJJVIoJm8IsTUUBZD4zDlTyPluH7qNWioPKpmHQcw1W8Fmx6oP8tS5gs/USMSvbccNTkKZsYm9Y
# DATA N/R5uGTi9VJMtYQCSbm1QOK0KpktPS4sQLst2kqtFg2/1cJN2mrJBDhRn+zNZ+dwDeG8EHWN0Lga05h0dcb/7flP4fB+ypFTBa6h
# DATA M+OIqDmgTMjbN5H9Z6gSCyyNoMe2T/NxdrL+sDsuLTmDKJn8s5Xk7exU/sIkA/KnzlRLOE9/u33n9k0CcvNz1n4r2SBVJiVt6/YP
# DATA epOOwtGkTGx5I+kTbguNPxllP2TYKo7kpKDuSa+XYAO1b3j6asmzfzfx3s9/zqBPAsKjw84qLg7Uzzhe3qLLHIHmpit8/jPEK7zQ
# DATA avzV/6/+B4drv4dXLZye2vD0G2kDkVaurq7Sv/A//9/Fqysr+m96vrS0uLT6V8niX2ICJhiUBc3/1f+a/3v55Zfx/ABRZCcMFS5O
# DATA 4dkq2yPrprsIRDvKelk7R+g8RiVYqi3XXluuLSzsHGPch12QEv4m42O4HgiiVIIKCVi6e4RJbo6z3pBiF48pM/j9DN8OJkfHC1RI
# DATA y9PJzo3NKiNzH2ZtRL4jrh1xFUwf0biAT4+Bl4TeZRiNhP4GnRr0LRsRZEMHbtJ9vEERvbE/0E4kB/bdQDDgD7ODCaPJIBojsqCM
# DATA jLuA6OyzbqKAbKQ7s8ZzDHeR3en0L0RonJjOgx/m/wHn/9WrV5b887+8uPJf5/8v8b90kmfCV6fXFxbgIOTj5CzZHHXzk/aNXpe0
# DATA OPwrOacgODrWpfRvhvSwfkBl0vJ1+faHD8Z2MeRCHmT7bIkr6xa2b9zZpHR7dyi1K6GD/31W2uVUeTmdnIbKMeHHEOQNBBIFnlQC
# DATA eVSGvSCOSt7nDYlvKC6AHD5Us4c9PJz0Ge5plE1yvB1Lo8GDsiQGFLxWeJL89V/jPzXJm+jga9gNUaRUCqWNuhM/AwETJmhtTJ/2
# DATA kZX64IPEefE6pda+iZx6uRx8nx+ALJDXgK4eIWAFVMJzqp588IHDis/1zeVkSY1KigpjmLvRjg3OyuR0SmpClvG0RF8nzdejVdHv
# DATA Msz0+cJCGxFZEj3jIB3e76IIUuLdVaH0Rio5sFoDVG6/VP/B7mL1tXb1cO/s2nlV/716Xl3VP1bgxbXX2vt7zhP199Ly+Sv12jjL
# DATA xyVsBecfcwBZE4e5dwaHKjXxS6wZxmRAKRbmx2ruvp2sLJcRkxp2Bq6bAAZv9EleV/cUXzDwXQcOTbeNeQqvK4RW2De8l6bvJLu8
# DATA 8kFGYQpdPROetlp72N3BE5fXEEfxbr/7owmIe8kDvAcbcLxpvOfJuTRerydbWT6Btin1ZtKmC7tKopjCcawolypsjvboqcr9h9lM
# DATA cDgDxL8dZfcHB3KPHiaj7tHxOK/pZdMdhm32kj5f6mlZrTBNvj+VosRKiJYkB8ft/lHWua6M+sQN6CxiDkgHx3fwUDltVQ+WE2tv
# DATA mhmEBS2YQsLnx+lDWtSwesh7E9eskqhT2zCHFv9T6w8elDDSbGkxuZSsXL0C/712dZXuOfSIpqPRSHZrtRofIAnydNZmB1moQa+T
# DATA HI3aMBwWy0Dyh5EPB5iNBzNjI3LnBNgmWAfCqtcInzVYW2QpVG0DTundxt3TPtBAn4Rm7iwy8mBd2qfjU5WAvjsSNii2oOrvuYiH
# DATA NY+8EgWzr3QVvHfPcM7PK7QSZzJ71uSdnzvLLMQarqQacpylM1kyuPNGuGwNIryIk9XDQNe1zQ1LK9htw2K+g9a5w95gMCICyluh
# DATA s0YJxBB1ntK2L9Fi6g+hOwUU/o3kDFFS22gbaWBagew8gQ0FBYOW1MdhQ+fl5LxiuUEjEarAmW73jgZwYI9PYCRvbaP/Ee2hKUT2
# DATA O4PRBpOlKLlFmOl+h3SNNuUNHqoDddBrd0/y6zZgPnSLnyLuNKwC+7iYKkxTZ7r7eBxkAHswADgKBwhaCFXVLyVrSad7eMh43GSt
# DATA IdxlIDnvw443ZBXTh+VAxvAsqi1cSy7Vk3PHQip9g63Lf5EjBt/luBfwhVwB8p7oZtO+B6wbkM7Xn/NWshp1zouh/1NPjk36FeXH
# DATA uhr2aPSJsefFYXzKOvlbcDlb9eg72tR2Hp7EGfc77VbuALGPNTYPUI6/zgSWBoi0ApBvj47uc8b0JuabUPPD88K1I3gnnBtgQ87c
# DATA TRmZyQFzlmgqmmDCkhLzvG/UuKp3WTP6Ro3Z3Tdq+bCHcl0tRcz05I03MAXd683kVTzjoeWm0x6OMes47seS5o0J7a09HNZJ5c5D
# DATA zOuKsZaPqsOjtFzj3mwelUtnUbMFDKLPcJfbtDEbep7gIqzdXNtZe3Nte711d+tWBST8h41kuTKjnh2GkH+n2wPeuAGkp7WIwN/d
# DATA Ti/zXq3wq6C+c6RK+cFxdtLmkUPrpaJulWt5htjUm+1RG7YUA2zQt7C0ML0pRXYfIE1zW0IKiinpYLcDNxABvqGmbXmmJGttb1VF
# DATA Y1wYQZ8DuSkOasDwdJHMdP+eGR1kkZAVYfKW2ONKwwNRLsmzaYTYnifjtLJ9983tG1sbmzsbd263du68vX67dffuxk23+Nrmpji2
# DATA VIIUHVOq21q/C12mSo0CtIYcRYk5LjhHXm4R1tXzWwmmtz6lKVUHkI4ZUNdaxlNZBML97HN8RIie6HOiUVF+YuEgkUHtC8otbnBG
# DATA AsyUuNb4V89+TTa5OFqoj3BVo7g7NXcPu+Mb5CGSLMG1ZI1UkCNlrEKIXyGHSzpOJZZ2+ITj1T7gpHhnZgtUYruhouTk8+sLfwH9
# DATA T8uc/j+rKni6/mfpytVVX/+7svzqf+l//lL6303io8zaK69wykuEalY4tyRRBOoTR8rKOiCBUfJKsQIhpby6qn6hIkj9PcgXKHMA
# DATA +r71uvvKbIS+JKrIKFN/oflP/60TyKgn4+xkiPIdVzgZwZW0z2GvqlZ0CMLLekFXzVEsAvvBLojk/U0e+qzBPezMA0er0GfN79tv
# DATA 3rpz4+2yyceJqLMdTsbZQSwIScLGGTktuyPj9xNGLaL383svtZeFUYmFatutje2t9e+WbAR4BxJe5b3FhE6xDEfGmFhKN26/u3Zr
# DATA 46bcKoib4mKiedDIDIWnGkK2WFIwnC3SVMEFnsHTUvk8ilG/+Oqr5Vk9Mj1pvYO31Zvrrc2tjXfXdtadRAp0NcmEmgRWV/wEVtrB
# DATA dMEJfOCVp/86+dPoiWyRaGEnMZHlMkBvyVWBlqKnPwgXYsYiqAwsvF1rgTutdFptY/a6YshnJftr75jC7pqSqsccVirZQWQE6jcO
# DATA Ynlx9RqFbt+7R8m47LIYRDsYdUoHZdSHreAj+Qlc+tLyqxw9an9Vnmc6OLqbuCkqLZ4htl8XBXhKR1AioLjy0DFCTSZjefmAYiRR
# DATA +niAdu4kmc3S2aVL4pygHK4oAij0tzoPTq6pTub6BZInxWcLKM/aLTVXt9feXdu4tfamc4xVgDsHTdut3uY329kYFTi53f5tLyre
# DATA r02nlSDyYMOH6uZw6PhMSEQpPR7kpJDfH3U7BOWQ9tHXtuzkjKA2WCHq9xaestM2JjvBU41p2/2ZVv2L5VxKd9eqf9eu/j3mQDB/
# DATA tmrVPaBfsFHPU1bsXWjSBXmgYPLN9kxSdNhs1ClPgEYs1RCxskXJyUr9sF3h9GTIAiG/v3lni9zYGYRD+6/bnkVW+/pPzLlD/bDP
# DATA MQdIE16A9FG9orrgPoUq1K1qSIM6hvCmRpKbvd5QGcFKETyBJjNYFLcCzQE8w99KN6d+K2RZ9ftHk4zzaOGPw1H7iJgPXRiuXN0q
# DATA Iapza/QSL3+gDYsvQnLcgb3UVGPRkfiy26bV/dbOzua21Ly1/r/d3dhav5k6t47W2Y7Mtq6oqoHSb27deXMdyRiwWay3UAnHQZhY
# DATA m4yPByORSRtJ+iYI1EBmCErQF//eW3t3vbW2ucE3DYgXFDAQLaVnQuBr30P4Wr2DWTElvdhNv1cF6eVBe9TJOvgXuXmlcJ5qi/D/
# DATA ltLr8ZKbowFQ671EzypKS57WErc6MWjYHo+9vU8rShL6Gv59g6Hueog2UNF5QnPWoCJkBQto9F2N/ovlrqFWFSRypRoS1Rop1/NM
# DATA 69cOMyQcM+ZI4MaBfMpAMfmBOOqnJPrCpkRddLvX4G7wD9bCkWFLNVwbvK/sSbJ/OEaqfYAdYL0Cql2RyWsuIkTNpP9+3tzdwxdI
# DATA hrnbJR4OvSWLjKp+f9A5hcnEzy836bWYsq53D0v49PXVS5QPCf9TPnMm7XqkX6pi6Nk596U2xAS2b05QYVtD/rxEz0EYPtfTTO5k
# DATA TfIi4yzpUhzeHgAfzBWVa+MB67WImwNmzkwX+3Z+8IHS1NLvl5rNdECWZbLUcaGaXlKvtH5hfRademuIC/rMulXAi3OVSSI5O+jB
# DATA GVSbj/Yjjv18oUSbu1Ruvq43szJ2N3nZiLLX28NunY3hdW0ML1+HgZek/+qpct3EEYhquhwZgMYKuq6aFQN42GqRqdz6FqrPm2uj
# DATA Ufu01s3pX0GkyMtvKMO6/FuTf+Fb6PxL7kdYTznWXbtJ+AzL7S7uvcEa8bl7XE8vU6hudndr44YKTVGViXYdCE65VNYqK1gXX19l
# DATA 6ZLYh9GC99HY9o8QylJrp7DUV+yqyMkKPuOnUc0UXQ6VBMoQPCbm5+GsYKwLMw0Qir+NF0zJxzzdF0yZr7ZqLl1HKkP+SyQyQIH9
# DATA rCRxMUYOEAFGLh2gKxyKX1EOVsISFUtQoZAhbdgSBj2adllurn13vbXxDv435KdItFaif20nQ8G+PTq9qQKNSgwyg8mKVV5N2hE0
# DATA 5CqL4IeDHhBoJ7+GCuHjV2WBBlAqMYw6NB0WxoxVoJT+II3cB02bfWIdaeT+pVKOGjXGspdkJZw0ZC/CuAfpccgWFqm8WBZh8d/n
# DATA suVPi/X/f9t79+a2ritPtP/mpziW4zkABYAPPezAQTsUBcvsSCSHpOK4QQQFEiCJGAQQHFASQ3Mqdqan05VUUtN1/7g1Vd1dfe+t
# DATA +7fi2LFjx85XoL7R7PXY730ODijanc4QiUXgPPZz7bXXXo/foge5bJ1JNpR6C4lL58NtIsRadx/TiUPEZ5nTEKAb9eBJUVFmA4ps
# DATA SuBJeBz+RVHJwQnyPO0J2mSYoArB6ok40IiJHRdUR/RppZiv8ZzroFwmGNdyeSROH3jU6TLMqwnHSK1Ij0lJGwO8LiYUCSzWg8BL
# DATA LjgW0pdcuYqbTuVGjuZt9dV1Hk9bskD1K6ur9e3t1ttixYJ4SzlC8ZxObAf0hBq5CDP1pDEfrlGwrC3aa8X7gh93O6BjfwInejkm
# DATA pH18M0qO2mPy/ogoXZHgQKdGDmbgfoajOiVsgxPEnM7UGoYU4wyIdiAVO8ML4Tu0+OOq0bM4sO7FA9jh8zmZeQjK0o0CloNZ55KC
# DATA jJujZphY3vgu95tgzCT+SbCg4eQIkjOklGPnX+OzfCnCl3SKJ3NgKlAS5MaQh/xXVFJfOVYWKAu2ggESCcLmLMapEoNxdn4udxDq
# DATA UNVJotuwwtHgwHA2Py9ZcSiMjfOmBiLZStH8PE3feeCwbAydRjc0CybIlrMYHaZE0yVBx9B38Rv+nJcij2xKTDN6q3TPjeKa2Wq+
# DATA 36IEhtOXoNgvpR7iEYS4P17ffrwJ6gF11vQ1QZC1ywSLU0CIJQsFESPpQsqekoaFl6+aZOEHVFFqLtgaSHqmnoJWBzWFcvkjeLLe
# DATA wAFf2NLyQINMPZPalIwa5c0GhHnJmvVmRdetBrxSc/hPzuFe3Vh/++Ha6k5gmM3RxUi2M7G3TUDR0Re0QjnbqfqqfMcY9/Zk0gbu
# DATA BbAkPmUg5n4sk1/a2bKNcZCF8BDYPZM3/XaeZwWqGQ0DB9oClIwHPfFuUmjM6zphkItFbzWrLmA4GD9tOYwg5BHxh6aVcw8ZfgHv
# DATA lKQPIEcGVuds7qWIk9KnMWUavEXMBaRTRXtVZe/ubbYc4HuNmCIdILGeY1GgbBLkfYhKM36BeEIzRVakNkGdJfkCru2mVxzn7/3W
# DATA /P856vPKw4Cy7b/Ly7dfv+3Yf5dvX/v/f2v23+3Twb44ew/AWAjBKeRpY3seD8e9wx6mVm6bOY7IBU8nYkD5CgU+zCz1bGJYd/kK
# DATA 58iVxtiD/cGkL38ArKZ4Q/5U0cBXakOGA/9lrMU/qL8HCko/9n1uZXt77cH6o/r6DkY+oCACiYrG8Y8Lb1XJ3aMR7U6aN4tvea/j
# DATA jflaZf47MfCxyiOw6O3320kS3cflSFuN3nVUigoxLsQQB8PxMTgjMcdKtfXx5msew4k1spWP3o7+NrqztEx+leyUBQmjd5Pd3dfe
# DATA enX32eJieffZ0sHus9cPmjGzMM+KZzY9po62WLXO26NjRmAebdgj6IpvjDDiolOV8jltCQyeQ+YChHiJbt++FTRPzN5BeJN6qAqp
# DATA kB6qEPc6g3as9pNipQ+Jg9k0bZ3OrYB4/lqA4qyoYE0cBh4R0Ie/bedtPagEgCawLrD63kFrblyJ5YBh/8Ql+Cs61qG8duASCTkq
# DATA MTe3/oYGPycvHaio+/2Ck5lcrJjFZ9Ib9uYH8E2smxigv8aTIh8lxqoFhiOmVzqit/g1NNjuJ2rir2j1u7t0Lu8U38pV3yWonrPL
# DATA SltVo1peakoyplSDciDRcoXUL+/JeelLVxWYltuLNC2VWB6u4DcdAXXWOqv/C9zxlfLfi85WWv+t3LwpLi2414rzNOyQUHD2nrIA
# DATA h1RCRhHD4Ua61IwoaMSS28wEvFi5yc0CCXb5bKlxZ4ARwJU8bRano5W34ci+804cWH5X4QbEaxTgd9aHk7cB/8dZquBdwyNRDTmw
# DATA WuA12Jdv1L+oMLuD0eLy7Wie/hh3BwA5BrOx5KfU1k/N7ju0vBw8mOWbX8z92Z60XZ8hows3o6Wiudjg8aLdzcvRFs8nlCcWw/cd
# DATA iQgWRx/0h+SZYi8H6atSUQHPwFjfj6d4q727JYlydau+sjONYkvyzJFGX+2bKfQVcEtLJTZFSi83i54aG2VJiKHZf5/rLPE16Fur
# DATA /iPRXeP3+j1PJXoP3u0NDtc2nCWa0r7Hm/dXduqte4+337M0nfKV016332G+x7Ntzq30SkKoDnBJSgpIjJmOSYo0CctFp+DDjEwE
# DATA qE+6Ekw1oB9KyU6YPuzrGzutRyvrKw+U6kjpCzPSz5vsWl33eba+ZTFuXYP1TBjCcBaKAfkLs9eH4E9pNhBRynjGBk6bM9mjqWCC
# DATA ghkjSEodS9H3asg68GYRfi3dTRNPnLJYQIfNOyC40AaNjkpLpaXlN5Sjku15hdWGKjQq4/6mNZ1vY+PfuCS9kA6+Fp3paZWZJ6sk
# DATA CPg3DLEA4R/P5zTcIJZ1rtQ71ETKEYqNNcVfZJtm8fSMuwkocSSDsSiASWOh4qbgmVRMS8rjQS8EvJM9hqsbjzY3th21bYCz+Kc7
# DATA 1uNS5IxUzxeD6r4Zq9fiEExnAwYL9HW4jdlDpG/S7znXlKCIM5ixJGh5wR4hibs2S9xx6LmQQdFJuMo23pakSSt7ibxBttJGM1SV
# DATA 5TXL5QSxwdyaGuqHXS4MCqGAoPsdPxMuK0DPBXy3QQD0TUfdi/ekuhuPEXjFt/LQnMoqmnJFyAuWIITPgiR0a/ly/EAKQBoQlLkn
# DATA DyZTkbQUijbgaZ8Wm1Jr4MrtJQ7gmCssI9fE8UfdtFbSYGAkGnfRc8ZR6hatDYwLSa9FQsvxgw1xngOvEj4l1gQ3Wyo2lpqW87nE
# DATA jmtU4fAHnoo3xHM34hsGHf30ZIiiAT24aGYs6sjL2JECPlmSIitp13t99So8LwTaqmoCu0pDtOIiq1dik63Ave9FeKwsYEnyGAk/
# DATA zBT28atxMTdjsQ+H5shRM5eqot5mQGEhHwNlFA6q2AdRl/aqVD5hRCPeqy0VcfCNsTadtJisZBKawjQy1J4u2AJNjrRm/K2rac+v
# DATA T6PSEFpiGk41SajU0tqfVXpUeSvYbx8dWGS2Zqt23sp0eRWyR3rI0NkMm86UQh4znepDBtgMfm74ldim2RBGKWhfUQENdYYxRuU4
# DATA 0DMN8UZTeyqZyaGs/V2+5SpR52bc1pkUZWWkTUS9BkvOh13UB7KOu8JZQYpzYbrgpOcWeRi1UXESHEHlHpEKRkCc2ItBV4t555w6
# DATA kTwqVATxA8lRJYwj8YW9+LiXJOjvYy2msxg7K0Q47rQ4qFDoorjELTvqPpMVyPS59Hyvcy7XobY7cNgKYXrUMASAkbTgJMRnDTw4
# DATA 6dOCPqP6h2brrJKyujmsQB3JdP4dQjarzcAoTP5JnfDXvjGAVIOnczGFOSzEMFcn3QlfxGOSnAJ0kiKk2i05B+chbQu92/CfbkJx
# DATA 1KCGnsdmfonxnZX1B/UQY9crSlZObabscM41n/oscfd42AFcuY6W/y/NTrNYqZPSksXZuTTHmAzmeEmp1kSE5reDhDRV0p2JSbui
# DATA cBYvDvFjeXZMEanTm56+U6b3pTIajgqiejdUyJOag95+fnm4UUg5JPV5lRHRdUCiQrz32KcAD4ydk+NRolzeuoMEnInayX6vR4pv
# DATA iNIDkJLassxJn8NtkStAZg7jvxfHnoNCaCPFNfCKfZIg6UUJeoaozPY/qCxlGlOpjxtoFnayh0E5WJo397TqnceBzMSQ1JThj9+e
# DATA y6IkxUcu1SFuN/xRYTjgkstTI/54jQrNGrhxQRFqR36FTsx+pZK3qbOz9Z574pdP59lYVCY5qVCkC8kC6wfFGTKUWqYMHQMzOTrH
# DATA 3y4UYTe3GkLl2Jo7uvZyKl0ul7KAgIq4tjh8HWBHKPNJQhqhFMcanc/tuD3oHYAUwpnetIdhw2peMHmbTMyFF2FhPsOp59RwmErU
# DATA 1IME9y3Hj1cnhHMkMaOgoiky5ark3BPYsbUltc11ByfHCHZakESjh67pZKKboAu0ofjwteu6goLedIvhigIiq0E+IRMgzizQkdHv
# DATA 8AKdRRYxKk0Zz5Q6wpRVCNMEA3pz6Z5GYS67dD2Y09/kqZLZB229pTRitJNuHb9CHKA3h5I6xuCGngi5mcucdaoIlcngXNU0WcEZ
# DATA +eyNHm25JwNS9c/NvrGHxjb35GjjqsFU1TFg3jov/HUggVv+f8e9Q8b3u1IXwGz/v1tLt16/4+K/LC3fufb/+zY+r76ycJKMF/Z6
# DATA gwUImhidTo6Gg1sQJbYxmpQFm+CcxhA62h5ouEwPl9SCjgQsTscrkN3p2uND9LebU16Bo1PyxgNNBqxc6Yknf1Mg78/gNPjSboAe
# DATA fAxkKpBIMuDlN90v0PQinLt0ArcgFE2nS0MqdjQd40+crt/eE2zPR0JYZQBkrUp7iE9aMV+m1ZYKUlbjCgUsyVOhTM9SAa9sMZEt
# DATA 8SoBLUjAMribuxjjVX0WnvKqDJXQr3q2ZFMHzfH9RhdrEPRvgZEctceIR7Ks8EjwiglJIi7AnqjT9skjreyyfcJNtwco9AYz842V
# DATA 9Ia749p2p+NRcN3F9MqlwSnnJNOJlKxODKfBdouSPfTKJswGIPGLBlOasOl6xqhIu8++oUyrGWo1blJNpYbjztb4bykUc6eM8zVW
# DATA x2Ew1WOxMmuwCs0TTFHi5Mhwmna/J8SkRC80N+gs4YhKDLy8NFgKXVaxtDKc4qWWs9TCYmIh1FVL/1FKMiSjHfRZZ74ge8OIIdR5
# DATA aeyEWCjnifvr2wCyYjzi4+FkYbGUpvfsHXaK5eybGkp2Bv5AbzXV6V+qlimRHzmtW07R1qnmKlyQU0FPzhzQk/NvF/QkhyMhXSvo
# DATA ppdsZ2UmqpJ2lQaT4O3bt5wO17TfNQ7VG4vFdOuJylSUwi1o/ihL4mRImboL+K9BUqAweyJGABi1vVpLHMadjZtTCt7HWqjlHO5Q
# DATA swnJXiKhgE8kSsU6ZdBEiqVaG4c44qIWnVn1icZhdBqtaw52k2G2HHwganx7a2N9p1Vfv6+T8aEZ9wm2U7xWPHdbNOAqvTYpGxmI
# DATA dC0jShDtD5dng3NO0GHS5fG+BEcFtHkhmWFQfsFqJ1XzanQfWYbEREvY96u9Px4mSYQZClSwtwphmwwR8HwffSsx8ycX9hOA4Ydb
# DATA 8hWOtSUMAnGdgmD2uiD4ki9nh/DR28d7vcOT4UnCcbkcRZuwJzO8JTWU5mBAgDzewOeNazWmRwp4Dx+OGZK/YMTiF4xyZp6ztA+2
# DATA D6mpQU4M7sbKccZyUyWbiW5UYN5CVhYVeKwXvKRlNboZC+sgjEpgu16rXjAPdXvC3CccE+qpv/UqE9OlkK9UJcC6ADTrSTp2V5B1
# DATA q4Vp9ZE9SyWceuJxysRglTWySRPefwvSAFh+92K1nPQnWgmYdAlYUTRTG6k1eh2Z0bgWM4Ee4ILmEGzWMMOgJXV+H8G0VVHDpwM0
# DATA +GGRlTE/VCWXmsUm5Xk82h9XesOF/nACftQLOlzYg4OxnFyMQSBShrqmzOy4KwSQHp+j7EYtUKPKS8rzp2r3BTVp6nUlIviNtEKe
# DATA /dvn06kPCs+/f6LbmP7h6pn1FE+l+0n3GBzUQmdYJ4K84IEPSDwCeW5UF1TgPAWSQx2+cVjegYmEGnh4gYBdN0NQnXY6uCk6qwyI
# DATA X6pVoTTL44G9MegpjGau9QX/6bSx4qrsUUbzi8oLnKBCINhYiN2Q5xKlkZqBuyF+umtSXCo05o2XmmQIq1Hs+H57BFnEWsOTyehE
# DATA XpwQ7lRt6Y1FxTS5n9QtUITqATJSi3KMP4m/1pkCqjZsbUDDMgdTFI/wFMkYmfD1BOVfBkJJJkP6iXAoEgwFIV7Owe7C0CmGtykl
# DATA nkHfL2w1ZWfEeCcDiKfbTgi4v2AnPIohv9vJ/lFknBggIeSLn198DDhJ0cXXLz568SFmkYSkkx+/+AXkhIwuPpYZJWMHah5c6N8f
# DATA CFYRHfTb2GNGcPoQM/my1MEvS+gnBGb6BKv9w8XnAN9EtTiJKP26IFMIuN8MAfZk0IOMxaJCAx4quvhMvP9nTG/5TwBi7pex2h4w
# DATA xCiAGEkZhxvaaXeP0TwW8wWEszLxpz4Nlck8os2uToaqB9//AlMf/xwTb34EaFdiZML5PsWNwEAXnZlV1Ih2WSBGylBI9E+GDKIA
# DATA QZZ0Sx2HewNJRPISEBrDcZngW3IAPk9r6m8ik3QunsdujlB5oPCzzBYO4ov/RRmgxXB8cvFc1lY4U0vuvMjk8hkifEHDfomZop8D
# DATA MH6JWvVJdOYt3/MqXIT+n1ciMw01A9oLqv6VKBBeBmQwSHj64iPbGVcvLsEsNJdCJxFgOAXC6EEVi+ma5cWC+JAyjrNWKCgEDL2+
# DATA Bg/L08+1B/tH9omRRxtmtwDD+xyzxkJm7d9PR0dLIXRLhdZw/WVGVpNk3LPNHUkPhkFrOBZ2AEmxaY6CelTq0GRoI9woFC1Tnade
# DATA s7v/f1tpb/+oONBLDQRTh4K0KkWyO4xmReu+zCqcoN7T2RUdVmIUoomGFOhaDyu2O8jSjcOBQE9yOAjicoyurI24fMBvwr1isymx
# DATA Qth6QXFKLbIGMjQWKgv5Ehl4W+SFqLJgc67T0P4sKut3u6MaIXPDV41iZS4SbXgIZVmASDr9ay4VqFq3nhcSyVocpmQW/kha8HS8
# DATA kh+iBSvMW6woPfGzasb0k+pS1ZL4XBrPDJ7C1Ck1n7kU59KCbGxpiQiGIdDieSJJKXyUy4NhGVUDI0xXoK4BRBjyIcznSpcPwDUR
# DATA 9yz2EIEZBrHLNVY4Ytyc45tnuWY7oTd41klds/8sVurveHHSJmmv1kBCkzwCy5yJiY9cVJN5sUK5DmA3tdHwp0HMW16xYLGrdATF
# DATA wxf2aiu6KvMAgBp/bVqPNjjTfFMeqay76OoX7530+iD8aHc//faMcGC2Bs8FBJsO0aYrJi21rNMpuG8p7aHk3rCijnVShV2GbGOi
# DATA /MAp8HzOct/CiTR4VNH33EJ4S9BNS7MpZh6UltPKyWQfp/wArhTi19577fi1zs5r77z26LXtvyfftqDXV6P6BiuaZnDNQsSHSHqE
# DATA gUMWRaHiWqNxZJcKGj0SMIwg1uCYlCILWr8qFyFEJZvBnNVIkdr5nO8Rgo0rqRYU57IcyajdRPrSmSzfm9JcYb9Lv5jfSa2NNVLq
# DATA qjFadh1G8jxz8T1tJ60xwXOKArUKTOJ6GrkS1MG8haEKDpOlU1y53KYDWrn805Meps9V4y2ZpRvUZJarGZ9uQICxW4iZ+uRolmQw
# DATA Z1OjYvfXQhhNhS3lgAy2TgyeEIiY9ik3kkjo9is39k7JSHlg4MJKIddbpWzuN/EtWWvQqjrOy2ZjTMhZHyvTbI6DlpniF5lCMLYb
# DATA lS42zXoSwIcNmUAch1VZqquICTLwRrDEphlL0BHDPeq39wUTA8Ck+Dvfcbz9cvU9pWlm/isTHDkw5qRLVdjIPK+GgqaarurRggbZ
# DATA aWjmq1PdWo2xcviKKiSAYeIttSmSvKfKSpHTA0o8LYbrJKHNqXKb5C9yaLxxgB70Ji1utOTgxtTSEPmSezE0syZ8oDNuaNgQTz0J
# DATA iqklWyjHZhS9Q54q6NVoezIcjRAl7VAi0SZ0qRKtRJJ5YSKtXiLazNll0bIkzuIRgtZKdyoxgs/QBHz/XsWbW2q00rih3NvpSk4u
# DATA fkgZKgBDPC8oo9yhAGKTqaKetUGvo8cNHOD8TcBc7sbrvt9pC3U1EPRTuLtYDAdsB3Yl1bVL7ktWFVe6FblbHo3YmR9+ddRt9zF6
# DATA O3uXegcfM6/AIydJ2J05345HhkRuAKhriW/FdOXUtSeklZ9mvkGHbTL5AF5c+rbhbRhawMYykKtOd+rlw9O/KM0qHINYt4rg+qDk
# DATA +AqUe6T9+prPWJ+hai9XPskpKpM4bKvcE0v3/dA0ybmvibU5kKOOAXmZ8ydnnlTsHXFuI2W54EOdtElzBunfpx4ndW6CF78EXWNk
# DATA akYvvnjxi+ji93DmxEuciyA4AqgAKSznQVsPqK4+Qq3xlxdfg7YSFMd/ApXx16gu/4Q78NuZZiZFM5GDfYf34Fa/fQoZPEg5c/U6
# DATA FeYc8/PybKG36Lc5cCXUpXNbqPFFB1Prhd8tv5yUOAFZBEPRqm2XNtn8W6pG5bWDdpzjxn/gjkXe/qQohKNlQUFujRPMHCSdlSsr
# DATA 48MTYGebeKcgjZyi77VWS2wbrVbReBNMjK02v1KIlZafYP5BHVIDMkn2h5wIIBHiirSYob5SyhGk9ez2O6TlpLAtEp/YLAu/yOpH
# DATA NjbWfBHWDZrjpJ0dWWysApzKcESBnzInDFqeUWxC+xwmYDkZ902NX7B7ZVQcYCszBqFcxrAZiP47HXVrKmEYGhRr8h38A28l+lQJ
# DATA vyqGcVJwUjV2aTIzvYPDUjLdIywOgA+R05fYzR3pDm8a1m/bbwIpWh6jwm3kOTXkcJp6lw/hqzRdliyF13HMVIAkGwsWwf/WuP09
# DATA dM3l4l3vEW/jdA10tFF+hQYqwfZn4rNBZTV1SHMb9WCqphokI2p9Q3ermTW1nHzR5GnWbiPV/ubDVDQd6PA7n+Twu2UAwCvqLIG/
# DATA lClAKfk19bTEKgHzvpi0Fto9Wi2kgFYLmEqrFQdcT4ndpHpJqswcP+ieTs/LAWaEroP+OgY3o/ji33Ar/5R275wGIcsKCXblN6OA
# DATA yZRVziUyjHKOIkyrDTv61y9+C5VAYWRQhU3+j1A61F+JBCU+59ZAYiSs+mN890O05KEMJ2QCFOlKkXjtQ0q0BLryfzRyhmPLPgfa
# DATA RVsW1gkItHDarEF4BjkNGKR4SimRCkt/HQFcVxn/hQfVK4d/z47/Wlq8s3THzf+9vLz8+nX8139s/NeWhnnHRB3dMSFwkHbfi/9K
# DATA 3hSbk2CWe70JpOKSTg4s7SX5YsB81HiZPbHF/glhpPjLR4Rh9sW/+PiwmczI2MZwXKfG4te6LZXYrWQ475lSU8nygmd5uQeAFb3J
# DATA KRlwqxbksx3jXoh3F+PKT4bgQA/R03CQeV/6tJNHu6lWjA2HIml3LRY1spEVJ9+oLt9uKlzp/eEYEFQ1DBAGoWuPVkrrZsAhKHxV
# DATA z9qUxFL8pJcyAUjNjDCMa7BVf7C2vbP1XmzjO5nITlTuYX+4V4jnJbar5ZksPUICFc9SueExYAlqdvC4rA+STaJWJzDBedLmPoD6
# DATA Vze27vsJmaGkTChaNWe+Iya5ywemzoDGnVP9gEvalUY62avrgQENirJGRIiPuWvSzCYpw2RF00F3vZ4GM4qTK/DT9pNuOWgPJbgO
# DATA eBCA9nmJBRv4WLAnyBPURDs3LP/2gPC64ChznqePWmB/qY5mHwU4N8Sg91OEkDKwXpGCIRAACjMkfXzUzFtkEy7ZKSwUS3olDGNp
# DATA 0vTOxgbAV76HRL1tu0VRGTJul4+jNgYZbqHtThl9zLWL9fAgIh9S0vsfo22AubcMQxEHvu6z9r6kWJm0jtiwAwietRAU0bcc5zJk
# DATA R+b1EG/jMMNzo+70VWKDhRpPB6hDVz8VwjqtOdZhSvIGVtrDWjKKt1aUV63pUlAyFlxcPPf4F74cjM4wlP69TmJYLyyjQooFQ8Y/
# DATA FO0AhYGg5IRSb9yV4cyBPPbt8gEEDZ8tLZfu3j6Pw46JUFJeFr66sb6zsrZe3wLMzvr6zoa9kShCnsWIMg8NIBd+MTykp9MHfDEe
# DATA w6eE7aYnYCGF42EwaG+4kPlgSD+uYkWmVDFLSMm5HxWL8gYyK4trGfEWKVYOvTvOECwTCIsBL30aUEOFIuMIDELV+ihjKnLF+ATh
# DATA gYwiK5DbThCDH5fUUMU1zRhOx3AQUIhIPUgxB9CzOe7cIn8/ItcyFTAeh9Dkgn1kJ8YUj+e5EJwNepiwFwD8YTE/OQ8CC+pFG1D5
# DATA hy0/ZsoUJzY5gGPt51DJRuPh1Hhis1FZaIK9lGikDTI4zGM93NWUaMWgkzWNVEo/vFSiqQZMb2tTkA6YZweATJKsrqeK1yjjOsBl
# DATA Tt3DpCJzocYDUwnsQxBiXhaWvNuTQjELKzFvypRCKGeKGWtKI0O+93DZe35pcXGxWMyGT8weoI13xRYSzpUc8v7NkZu4mBPknZhd
# DATA w5YDm5arIYfpCoEAHcLOXSmDipibmiw5l3o2JMPMzT2sP1hZJdmS0pxvf8P7X94tUGIosL0DA3VRTLWAFLgrKdnldGbXHLuVPxIS
# DATA IPhkNMLD8pRGpLWUlkJqC23A2qktnTXctKiwKA67hrKmNe4KsQ/OCtI1oirdEaXTRLYHXtGX7jVegPIPmwJRkB747/iOKRsvRnuB
# DATA ORn3zKy6tGuHAYeQkakuR4SzUmC1TGMeYUZLiYLDmzW8jBmGYXjqpKVFy4HA46Iy5RSkNZiODnJSqYrtUKeinygn8IDa0vKootzt
# DATA 6mUPKN/w4eQyB5OrPpS4ofAH2l/HEuaNhUI+a6ZPz1rHwLBKA34KDJEoKgfGgE3O+tcrTivC8DxaFvAddKY1T60BqrnXMfG49N1i
# DATA vkj1II/P53t2iYh0k4M6ikncLOz1mSLjwxg7izJPU6adOLzTxgwnjfynDMvPu+Hno5nx9OGfPGBMjZ8OP6O8AnSaCANuX+YoYXiH
# DATA Ky3juDD1cOGcO3McLV7yWHGpI0Xe40TOo8TVHSMyDwdXcMaY/XyR4venyWMu50kk/ykkgBJiIknoIwfmv3B109qRS9wUrDRNcAff
# DATA t24nWVXiGKoyp8iV51cLYVFSwyubrFEtSD7ruiKZirX1Q2pJcNXNN6U1rZnKJfc5OCMsn0h/KMw/miVeIDU9WnuwtbKztrHe2t54
# DATA vLVaj61AW+mdxOFHI4K40UxdzK1+ni6582Vy+xGk2SBYKMtoibsbFK716PykbRbkix6lv1LLwbVTBgCXk0r/9mht+9HKzuo7vgUR
# DATA dOtcv+DLSNy0wUiXK5odQoTNP/vuhZIx9VBHzYNkgRrkORFd7dj6IutGHWhLm2YsrCM/oxu9ZKZGTxGEllEKwlnKI7TSqfa+TU9T
# DATA Zp2Ul4nOYeD2perJOI4FKrvMqasBEreREbm+Vb8fp+OW5jk0uUg4eUZtu771wzW1Cl9FgSKJxP6PZq8yIUNJyxft5gnEwYkhiPbG
# DATA w6cJKq9HJ5OkMudJNo1A5NJ8aOE0vXSSIQ3r9MzUlzDhuwJByl4ltTDigsyZxwDNLSGTAxHQkvCRVtNAPIyDpu5JTmRbnXGvwesJ
# DATA W8qClfxNkC3mAuBcAXO+pJKGK2IMcs3JGeu61gNoHv1omtsDtxXTOmdR5Mqje2sPHm883qYp2VnZelDfiWfLEWj0XScKXJSB8B7v
# DATA cnJtoeBARcQYolcNhOgpTwBtReJLePY7Vz4yJyAIC1GA6xucHO8pdQZarJGPRAyMxhhsUPubClZEIoKPumPAUUgQUwgRx3BRYhQb
# DATA aIyU2Ro8jjDbthLJsQVcd26txH8SZYRlCbwKbYSxrDy7olEZM/lcAWEwQiYoW0XIqhJQe7I/Mp6CWduDfJmDQw3buymmT5y/cW3B
# DATA 5EKL+CFoFH9NGDrYMsyJykr6AfD+0o3OAKeEGk0IUM4u0pSAn72Dgy6qZ9Y2denHEHAJYJ1RG9tZidZxhxDiHNBxe2C4K0KO0C7A
# DATA FQaZhCNDOutba1+85T0VFc/QQKRXME19IAVS63TBXIT3SEfoMG6ih2dNPemLDvoxs4XGq6k8jAs4Uz6PrBNQDo/O4tOleqFOmPTO
# DATA DzxLO+ZPBaRSOoDpWo/zqxGgX412BJ9UEwILjJx8JF+V0wf71ZMust5xctQbAWLtgOCO5EGrw/iTnmUptFuYoxrcM/QDoZ0jJ9aX
# DATA bzwIZHiHOIo2xPO2JkOkFoMUcpoJ9KK4BNLoXAqOp7L9sLGn4lp/VPL3cEr6tIT2NfLTMq4Mx46tUrXllRntS25RjpytEcHTQUZT
# DATA PAuLxSxeFxREmWFK6i5CduFLeNcR5QUg96cB4/NFG2bHz2xmZpUgCqbLZnQoXSrQH8qOSq0ycyXbMUl5/IkBsgf5NOSNIm9f0zfx
# DATA JcQ93Qsp5klHOMN119yjpCTiz2VWmL17jnPRXxhokmrJWLY5rSAvZWrjSi8R5U8gM2wBp6OU6dTpWoakh7m/ufqHHu+Q7qUpldIs
# DATA XPeWkB9mTn61huurcehKaQO9EqpYi2HSOaKEJtmAL++0LV96iRrOZp5xQ0MxWMRqo8RwOUHsGUPC9V5C1Zrh5JmOrICpdfWDfBk8
# DATA RGTmY7v3vOcEWzR955nqT5LLi0T3sqQaFJ8M2k/avX57j0BW4jR99JUcJ9PV1NQuTJ5IDYw5OFtc2hsO+6Z/ujqSZJRH0ctV6mej
# DATA Kg54Tcd/HUvVzdS3sorV/j+pZH8eAElVp+h255QhYRTI8rLENAGwBs65i1vE8VDwu+Ggt49Zufl5guw6AkBL76HvqSJCIFrh5TLz
# DATA UrH9/O3ToePZv9VFA6++7y+YopY2xvppICQbucJ7P2NlQmkOWkkQGj+lS1Y5fjvsdZ/RDBu5I4sdayxQCYWRqV5duf+e8hHiXdVS
# DATA YKtwcq2z1hHmWrhDnAMTXrtrXJLcrD8Ux+n8+uqNzTpZQ2y1dT49u0Z7sFosW5vSIgpYzpJMAPXBFk4ciaRpV4hB+FSfRIbASrEA
# DATA sdmjeLO0uKgQJ/aH/eE4UKxpJzZILqutqhUMVqHQLQJtlBMmdT5FX9TyR/OVGs+4KWhJriSpSgVdmLu0oeqbiBMLafpAgydnV4Gb
# DATA otF2AqEogK7Ym4jnWB0IUFRgQuyOQOODmUulsm+afPAXiwFrQ79qDNMQqqtpVAkcueTDU+0sbOYAbcH22voDCd+Kmnul7zNJkdVd
# DATA GxjHCJarTrsPRiIWP8E0iIiSOE8c1pJUIqnVnRy1J4ZeAaaeS8SYUaACUkkcgioM9QyTp8OyJAid0VHaWtoyGQ6SRIVxLTudU4Rq
# DATA TtUVwFlpVT5GoopoVYsgzmoAginuxVJepRmwukShbOpQbgcXGiIAbTddleE+QX5+5lm2uUbbVQbdm2QrA+GE1j2tCqBl44hN5pFa
# DATA rCdaaDX3ECqOhtHZ7oBWM2bn5THxzpPVW4tLi7uDczPr+PFQHEopuRJ1tsHdalJTngjyP7bGDhckKO45QZHpK1vCbH3syksFAHIL
# DATA 74igY41TExDx8wxCg28QKCAPmF0qkjuXu9Cd7C/gcwuaQEhFB+RAXSyaKWIU1ejv4LpC3bKnUMMfYzCx4F01mQYYKpfzotmtKlFO
# DATA +ZUQmaYEXulSOOcHNPIN2DHaOqWcZAyyPvJbJjLrQglJi9KdnxedLFn8pnWYwdxI7WPpDWUyrkD27hQO9s7Kdut+fbO+fr++viP5
# DATA mdTm5ICMTstQT7npjajBchjtOJylfgasYnVWnQGG2IUbbuooVZwuPVVVQ/tb520UcoSdtPuMjkXbOWBDCu49FGdOcYB7kz2W5C4Z
# DATA iREy/dVftTN4RCxBRMeQqYyUKwkcAwQjbw8iYxBxH9ZKY8UnoNVNPAEeKKephpGHyJwHGHUopplajBRooJR4MIxnR1jWsD7Zr+V/
# DATA fjocc+qbNiCzDblG+25qSG4+NeAlYnvJ4b/db1ED3Ihco1lFsuCo38pD0cmjpEpUgfYpIb46vDerOH1ePQOqqJqxubzOdFAuPHFe
# DATA DK2fc/YHA9TQjgVr/R8PcZtKIrkhbzU7xlyCDtRJwUAvCoN6Obi4Kasjg5Qlbi4mDY1VBu9uix21XOQ+NQ8qVoM8vzrtSdcjwmBz
# DATA Qv5kJt/VgIdcqmeM8yY9qMX2h5/Px/PeVjhjOZS+Co8PGDLuF8g7dw6KN9OtBai/mMvwuFV/tCHO7qhVWN1Yf3tt61HdAd+wF3fV
# DATA cR2n9W7v0fYbjhL0ICwHhbzDMVulh5TRtJaykl+lbZPTXGZCULgtUi+j+C0N4fIq58487Ka0kYzrOasyGqdZQzEdANR4XrKcYmZi
# DATA FWf4PH/mlKURjJVVWWMtoQVAI53zVCzk4nFbXSimxtVyiQFS8tsO2WtBlkDCNincuA0GIV/IbQZHHfQeWcTsb+R6q2Kv0zSsVGOP
# DATA LBlcyQSuILAUhaCJWm65D0h9Mav3A7iqELRDDDTMzafhrQbXsslCZhmKKevblS9mqMUaR6ccFyA4RTQJVGE8dTKgg7YXu0GHGRu9
# DATA gAOJPINXMJIqs5fcU843gVYHx0ad7nMVjsSYqtiaHRo3MyTDhM3NhsyFkXRhcs1QAk31yiICusROTqdTufUbnLLqpf1SjLEq37ah
# DATA kdLAOLREnFMat72mXLlckehLIoCZPv++qF6062FFk4knL73eZTFGHEAIYUdBXlnPmEoLLa+brqGULcqMOk6byxJzaq1Q3mwnCTuO
# DATA SoJgsEA88OyL3zDS4jfqcxBPcF8aBxIxDTqbtlInZ/gnezG1nkdOLr+M4qwT67pmy2xbbHO1gjvyrQoZ/x2Zrsyi2RD9HbuhIOQ4
# DATA Nnii6cTaYviONQ5wjSLCIP4q6f2sG/1tdPfOnVt3Z/FGr6//0JCFtFMqeHL0QBHdL4zjHwfCwGsFIzSg3Ly5W8n+XfwOZTTJ0tdB
# DATA LEnlkYeYpBw2a5bDpjlNjoOmvXlRxjSia5kPbPXx9k5r+/G97dWttU0MEdqqP96uc99AHUJFC8axO1AWvZcLhyG7pxMCY8azc1yS
# DATA JbPbjxe1VCwv+emd/9OaaXKoFmkaw7nognaVLBs7Q0xoIE3zAJM50NbqREuFYaJ3A8aLMoaLDiQ61I69fV2fPwp+fbko6nynzJQA
# DATA uZSx8RE5uDEN2ZBmgxvQdCAo7ZVghUHlRNKY0hNxRl6vr/JC/q+P17bc03JaGzznA5iaTh6wDlvfP3PWQnotmLMwU+DTkt/8mThq
# DATA VVWb8eAVSKRlnxhT0EOCOVzOzzNyqqVOKiRzzrFwPOcxOVhC4OiOJy3mtS1mrIkfmUzsovQSyQZda076wHvmAZfZnPsv+1tCgwmo
# DATA aeTiUR4CrjOZHI/HNBA/pNKQ6APY8H7S6sB7vFjub7y7Lhb+/Xrr3sON1R/U74vREjsdCOtYKvjPg+kYf8y5dB7K7anvp2X3TKEY
# DATA ny50Wj25ubvvBR7NTOFH26B+mDeCYnqGuJk8AVEaM1czDVCx5HZFNdNIMccb7GVyBqaVHsocSSdb7hTaT/Mlmspjz/sLsuFlr+4c
# DATA i/ibsGpd3ko1sz0sy6r1DWUlfBX2Ysp4mnTFLIov/dM38dBnhBPJaJikC/HZdHfY70N9ETkUVOb+09t8Qhatq7MlXr118JLWyaux
# DATA JVrb/5Xbvvytd36+cBa7pjCJlD1td0KW6Qs1+sgFzhnTLGr5s1Ve3vZ2CbtCpqXsG8/jFXSKnJZ40nSKnM1+Nbtd7GXMNbmNFn5W
# DATA vQz1ux9S4RsQLHuZfS/LAMeFK8MalpP/9TRj4UwDnmJiNODkX8J4djkzkswUyLU4GZcz8+5dhX3osjn5rm1LGbalbzthYSqjM/MV
# DATA El2djG0NoyPo69i/FBRPeioVv4fDL6R3iKulLLjVFXX8oeF2HrId+CcSBINQOlJyia2RU8rw2WktlsAm8XTkkpxwJYxLEcKkmLuq
# DATA M2OuoeeQSMuQYcPI5Ig6BkZsj0OlPdg/Go6nO3HeX9uqrwKCBfqQ1B9t7ryn4yh7Eh5gBluGZZVRUp2ElDA6I0R+BIgrGqCsWM9L
# DATA tBltJeC0q2JkFOkoH9x8oTBbGz8yCiWSNMLbZaxyOHDYbktNe7XLnrrlpXV049HKmqeqRLt1fgRX0qT3+hM6J/UhdromCqgwnrQ8
# DATA ePIsolVDzqiM80WLmjFFDDzqn8LIzxyb00+uuhWZMyfRF8TM/Z2gjlb9R2vbO9uxtxRJdcOsJl31QuzP0rv0Dqzu+1Ruevyu6Jia
# DATA cZd5YtQe7x/1nnT5ZMtlodttNBzsd9+UCegNddqr0ckAgRO6usYeZI1pDzgOowvGFEocszeGZa+dfLm+NJWMatiMLtZG0bl0NB5b
# DATA yAZJcK4A2zOhIwLFXBZZy0WqwH1CDtqCPMKfWM5g+vnsrpcIjqs1fN8YCf3y/pF4sYDvFTMwwK1UbuIR3jq0/j6gqK8dTSaj6oIG
# DATA eq/eWqRQt9DDMM1yGVTGGiY4pEPyLdQls90WIM2ZHb9rRCdWwbNK0HxSBr/MUZeCM4WYiuqTatSw3EFUVUVH8R6PEBdIPH8QLy2/
# DATA XlkU/1uqnsHVcwyRcTX1xHTgjTMHLILErfJ42E9zL3FLGh4eUmDzWdwZ9zAdMRkpy1IHNBxJ/eFZfNx+VgbTOzy0tHhMOshnZe5v
# DATA fCs+dyugmNP9o+7++1jCRIwddDVefXQfpUtBdchT8d+DLiAp3OB514MBo7CAxlYhKy9QmTeKFcF9BoVx7W9luDmmRB1Xhu+/tVhd
# DATA KhYr+wjMUCg6T4hbjJwgChQSDTT9DjJ5DmzWFwRvAy4lLiwtUzDqeNIadce9IXjSxcuLSXx+nra5wog35GSJY9xUYA842tFX20J9
# DATA JoPcPScimhZ/nik6XjeNtwO3bXxZBkswBINKnW2pTcj+bL1xpt4QrThXb0GTIHsOTJb2N+QucAG6aa5skaastRaSjquSYvbl4s6K
# DATA XgcNA7uMPLOYAF2sLleWlirfFSLKqDfoxjmYgjJ4wug82Lhfv/f4ATx8LIavB+e2yf6othjjKEp+EL+xWH0DGd7t27eq4j/j68JJ
# DATA Z4RULCPiQvxGDxP6hFVDkWnV8VDJlGUIg60uwL/6Go1MdYH1wJb3Oo2ZbAKNlC5JkoVZDl47n8aTSZgqS2FKHBZc9f43437ncC/b
# DATA v7iKYCoFn1IcE7YbBeDPS6B7RQuygr6cvwRMT6pHoKlRy1SGpur9c2hQO9M1CvJwZus2g4qo3DaxczeyiZBFbUg5RnvG5OVV3unH
# DATA CYIKyaS+lZXx4Qms1k28U5DQd6AwaLXE7LVaRePNiqDvVptfKcQqwh1ollCXa41Y6dPLGgaaQFrQvT8mKJ8JH3pYk6HtLyfjruLL
# DATA 5ZNxn+/waaAMwOS4g4FYpfZu5U+JRxVBLwwfgSfJMgetIvM6Sbpl4Dv6F5VEspGLeSC3whBmQzNjZMplIF/xNETh1jZRBSYdYAzp
# DATA 0nSytx2IYpToETkwNeGuNUT2eOgey772ju00pFTUMyyTrSrUOTKgmGAP4Q6CGKpdj8WdBE36+Cz+gacTjTgFvyo2mEKQUlyUCfRa
# DATA 65wcj5JCEGAcyyUNB3418Mzxt8knu4NEkFernez3egwxzbJ8P6uF3dhS/KLRHR8mJZuYAXQF09fJMReDp6/Ay0meS00jVi1yWlCy
# DATA tV3gi4maK7c9RTUX6lXHgqeHXgLFTxtiPi/gd2Who5dSnSYDnZoyF7isM6hDAoCp1l5mwl2ekVGfC97sjpKhb6PxZuXIJVplsK2M
# DATA Bhl4wW5b4OLlK9Yc0gQwCXug5xwF/mUQZmY7JHd3ey9117PVaiwaVMK6TTF8mZUqyxhI0HjEeF4N0D8L6fBIrCsnnANDLZ7dXbkp
# DATA GpmTWeHvTSw6bXbyLsTsavUGXHVEXzBdZFc9OyOa1hRrx/dA9JUzdEqziunrhNwrKbU9xLRZfpTBzbZ4fom1o7dnHzjJs0v4vVDD
# DATA KU0UjcVmdoWGCJB2tjTIXfrNX8VsafHL7apGNUqbJ1myaSmXCFvZJKcxt4SoKxrWQrNRq4VNarVgHbZa3CKY46R3ODhBYMUCfG33
# DATA K9trD3bqW49Kkf79zuNNM9E8Xac/BSqgFHEqlvmWOImdal2L7/9CsvfcpZ0/SVzYPk0ErdahFu3KCRqW4ZPuaNw96D3L8P+0oXqt
# DATA NL0K1DBXYsxA88RROMGM6C7ac7pUI1p08c/RxZ9f/Pzi04s/XHwl/v1j9OLDFx+JC8/Fz89f/I+LTyO4/uIj8djF1xefXHxx8eWL
# DATA 37z4R/Eo3P9tdPEF3HmOL3958Xkluvh/xTPPRXGfv/gI3n5+8QmU/+JD67kI/g8Vf37x8cVz8eRXL34Flf938cgfL76MVjbXyuLq
# DATA 16IsqOn5m9CuX7z4JyhIXP9YfP+N+PVctMBp8HNssCj/4rOLP+HLWEDFPWWTDndldbW+vd16e2XtIQ/Iv4myvhaN+lT8/QJKy9Vv
# DATA rvTP+PIfxfNUaWQW9+LXOCLv7Oxsbpf1uJQi8fjX2ItfiCK/4u+/FtfptQ9Fhb8Jj95zGL3IHChnOF78Snbgz+Lnh+IpmKJ/EQNH
# DATA j0Fjv1DNt8bsxa+8MUOX9dbbYqxajyC25x4YjNZ+uLJTx6H7/1ImDzso2v0H+Cmn/SsYAXERKO859JesLNg5aAReMjq5eHdxUTT9
# DATA /5HFyhHH389Fw0WPvQZLg6RuODbUIdGvL3734ldibokGZyHLCJuHg4aD+Sdu1e+wv5+Kr0t3ox/07qU2TMcHBNqVtnR+J758Bu38
# DATA hXju8xLexeq/BML8XP5+zsOIBFiNQL+dVBfY57D7rH086qM3oNc4pFBumsUs/i+qQbRKkOrvgXjslmFln4rR/AVW/KF4GMsS88av
# DATA fsnT9eWLXwOluwUgjf4Ze/Lri89EMX/EkWifTIZmK8/TmbJkg+hCpTm0kB8u/lWUDNP0XHCJzz3GEVgpPJmfIQXCSvxlxrIWX/9n
# DATA dPEHMSc/R9r+EmfiC/HUV4J8Pr/4Pd6hun8D7EyU9QVOr6QywdV+JYoUTYC74p4gyo8qsGn8zfXnL+8z6QsZ6PSbrWNRfO7evo1/
# DATA xcf5u7x8e+muvMbXX19avvs30eK3MQAnoHoTVf4fOv83btxY7Y4nFIrdjdhJCaRwziurjd+kW+w+jbakJU46elGYBAZt947xPCu1
# DATA wfI3FUS6PHkNzk/y+zCZwzgisOb0e3sRX4bDhXxkrArTIqW6cqq+ChY6gvPFHBXI0rEskM7SJcuw1aKLSSnCEw0rucVRYJAk/cI8
# DATA HAxKCHLKYbkH7V4fzm3MpGuxkEQ+BR4peN3PkR9KXrhZFwcB4LyC537+4r8ztwVWzbyS5TEQFnDj+BoeFDsjiWyWDPc5MltRxUdQ
# DATA lHjqC9zan8cuMr0hcIvOFxox9wT8EKEvkMgRUqPVoEvisNYeTaA3w5MJXCSLo0K1vmO4vSCOONkF9oedrCxyzggFkLQrhHElnRk1
# DATA BbZG7d64cDRMJgznoW+VKHmQOXVJLVb+gOR9Jd9ke4t4G3zTek8oQggPq0aRRVbXiIINxHw8z1mv2jH24MS2j3iJYmceUdQk/o53
# DATA B7vj3cV4qoqWDiwo+ACR8BYt5UshUkQozIHwCOI0i49C9sDzwucv/gGIAQTMj/EVQSV+numRgSQBvfIhAJYWl29H8/hnaoP/3ac9
# DATA Fg2YglXjQQSRjRd9K0uxEyW5z03RUsgcvwThMnrUu6dS/W112x30hIqSocuOYOq7Pz0B9xhwDgcX2pOEMWslijHYPoCGKooAWkTo
# DATA Yo7xG3hxiqukmtg7BYV/UU20dZWCWZgPxM/uLH4XjXGDIfg5wDf0zegO0KTyxt3b6GCDjEJVK3u1IUrZ3n4oo02SqIMZqxDTtJcg
# DATA JgH4Ck0YN/9NsUxATSQmcvCz7ngosxpQcAk/TytWJazaizvDbkL4BuayiaUj5NSewNoRv/Tis/uSM9jYROXxOGWQjEBi/ATYIlCR
# DATA I5v/HtYC0Bad6J5nu25eRfmKD8A44CoP7BUFiwvpMUNbiHVPBu3a9p6rnKuXn6cZ5so+A8M5CCR8OmfCUfdj2KWMERXcQFx5jkeg
# DATA 597ZJAen/FZawQmlSJZI+kQCID6AQdCSH/g3bZE/kwauVyOYJwnDkER7w8lRtLW9ggu2vnp/e+VNsUFxipxjcBHEu8fDzkm/h5g5
# DATA Brsanez1e/uAaOwRgbgl2JhFDyF+w8wsUNJIvi5uSXoatSHVCZl/k6Qqy5T8UjscG417peZUkrkq/83TReh9A7YDMQ1fC9nnIxR2
# DATA PpK6MVTYhYSeF7+Qfphgrg0OlF4taFnvkJeAM1aVThcEmYKXykiUVcHHYJJbk2ErEQ8OOkkBK5TJwWqUHGypCaknJWFUBsOnBUkb
# DATA lZPJfrECv0QrjkeFKbwL5b0vItS7/ZFGgY/4IcEPzur/BKf1r0i9+fzFP6JK4sMXv7WzIAX2QBVEMjqdLnAZlq802Utvq5cT43g6
# DATA u2DKkhgiTlDHQgxlJAoPyXg4N4LTxf+ioUOR6ffYqMSRvZCjKNnLELKUqkcM8IeChr9ErcgfY6/pAZ/gkBew8YLnBwxjBnRdiCFH
# DATA 1v6R2HEqo+4x2Y96TyBhJ/xkAaXf0fmoTPcPLMWwnlAeSlnrAty2YE9mylN88f+jsutT3Fw/tQQ9EABtedYUCd0xFa//CQ83alRR
# DATA TjTkWdFBiZA+suQzarUfNRwwm9j4gCBAigH6mVjzOEjEGZw+tyfD494+1+UOnCrHsoWw+SN/taJrbthp1iwZiIVYVpISNTeSgWyc
# DATA xcomvfRQUq/bI6efbhSa/TD6JMnnZTIkmfiUUAUhKRIf0MU6AX3nCNZ4DaPvyHUeYYgPes9qcWXST8pxYDYRLnmYVA46wPkLZiXx
# DATA 070YDUuCpXfbx27WLLjGhkuvY8YTB/2T5MgJA4T6ktPBfkE+I/owGBaMaO5honzyadIxyJ3WJUQq9o0uIHdDiTF1rphHK9i8pHDc
# DATA nRwNOyXGQXAQ+MwU5fSAFV0mM5EbJ0K44h8K795643bgNvCz6L9Ei8PF11/P4rH317fNNlcFLxBb+R+UscM4+gE3XVtfU4wjQhuB
# DATA tJUgW7grzlQO5pipSqoQ0gq7GmpIMYmhZr5KrAN2+sFhIW50BklzdxDfxG4a3hlyvrp9zEgNSTCU26p4R/nodcfHvQmF3hfO4E5r
# DATA vz886Rz022DSH/XI6h0jYADNG3khqIc44Q+9e7g/pNf4LTV1Ka/KFBDUTko44Taie8xJjgKNAzHQSERh9sYoVslDRk0g+amnjWTb
# DATA T9AdRYwosDj+MeYfKn8HFVLBhBPT8ktc/DMQhzLcEhWJ7eLFP5AA/yUaenH/+R0bQL7iA52gwbJSnz0nSyY8EjvIcCbcn+wrw/Pk
# DATA Fin+BUn604vPRGVgsfpQG+B+gRuesRis+pndXSaEyGK7VBqE6FZ+MuwNCgfx2fvnYD9/Al765IpSsoZfZveoIKwi5t5lXgPO5obU
# DATA hhRUiiTbySEIhpRwNhWDFcx2fsRajABQIzHoODagISs3d8vNm9/XVyomeGTzbLkEiUOxtOniS5rKlhaN5ulHgjOgf3PMARLU2vgm
# DATA /r0ZYywEUr3siJkmFme7n2h0UHvP1YV7j8uvC0/a44V+b0+nAl4QlxcsuTDtIUNWlHmCFBelqm/KmbqJASDxTfHazdiPA7HDyIy8
# DATA Q662w+ibKDkhdXR+7YnjIxbdrCFLuQlcjKgbiy3mbW55auIkw4nJPGuYQTLSLZ7WCJzmxjLVj1gIWLpO0RcgYZ1Hpb1/3C03iHib
# DATA DYV4ClBBXOB0XuMQreA66PLwJzgnfoTM7k8Ws+M2kVhAjfXjy7VGG5/I1GjPsJgUD0Tr8yd4RP08Wll9VFfq3gSN3mIzG3X3xQFR
# DATA TCLpTJ5197cxqc1PT4bg3xiBzqSDvo77E9LNJEfdfl/eJ/2JEATbI9rFsCM6RnJ3F2hoV3xiI3LyBl28YV57Da699hq30KAPSk7F
# DATA Dea/cXFB0sLNWAYR2glS48bjQW8iZI37RiTEVtc2pO083DbPyLuDlQMhy9Q44qs8BBGxyx52EYdLc227g3fbsFsEn0XeZDWGQ3JE
# DATA e3YgkEAIScnRUDz3+FE7eb+2KKS73YEa/doNwehoTG/GN3ZBScQb1d3bty8xQLh4cg2PHBhjUMS6EoPW7kOfGjtQknhrY7DaFnJ4
# DATA pz2uzZfF/6LFW6WlO9XFxSrwKavrW4KwxL75s27nfrffPt3u7tdu3YWnNkEpn8BhoDYReyyWv0aWzSaNbrdz77SGjU/UwDpjEQiN
# DATA uVRUTK6AGIklQZEsI1TpmXKGAjrA+AvANyH13uRIxWqOpSRr+Ko2jFAOUystfrLe0PJlpV0dA1ko05sVJpIwVKCKGoOv2Gkz18XI
# DATA jwK5qaxx/k0p03LwZE1mVvaftDj/yRgHxX0LlFajcGiJ446qBtxwY3a1Xe2KtC63K5a+q11BjVfbjuSGNpk+sJ678ujUcpqWqrrp
# DATA 1Ziu6rPVaZCQUbVxAm1XpDAoSuZTaLtiitDhgp3wVBI0zZ6wqGmWf+luEHlXrcS8MG5q0xZfaScMOQozmKQBbU0uzhWCVfTPiikk
# DATA w+vOlkRfjX7Q7Y7QUinxiyK5FeOJG3J6D/b7J4B2HoFnxt5wEidRH9AI+ECSVPws6Y140pdBpLwsq8ZgWquZgj25U6YxvKKFgiIv
# DATA eetZWJfmM3a6TNoIeJgsEMqwsokEXSMJ86SfBPK5s/wCfkoE2Gb0BGUX6y60OYTxFJRZyLzw9Yt/oOPji/9Jjhl4wETjPBwwxc7s
# DATA pAAiN3RRZcNqTLP4pnkLWtLM4UY+xbs77F4NW7fnaW0pRi7lfQ3W958QYAkmcGUVGYlk4uUnPTiuGPxApxyUCCTdqD88rDgu+/HF
# DATA vxqOLWJEq+IAZfg1IiSfzj3apbbrnrNuNzZdYthhEV1s1tbXStqhQvyfze0QsQsdqRmp1NKdLpf+T3RRPDl42jo8aY8736AXYLb/
# DATA 39LynbvLtv/f0uKtpcVr/79vyf9vpwu27fa41wfAhwQMLZA3lHGIHr/9rpBiMZsub0cl0r/3BpR0FiwRY0owfZrlAniwP5j0Z/D3
# DATA S45OJj31AsXLzOYByL8Bu0gquNBhhyK8pvjNkdtf2DtObP6Oo9ztO9leF93Bk9rZ/PwwkUkCxP76cLW18hBd5lcNhe9UP7st8mg0
# DATA 9jHwEfuErJovPoTTto6A+Fza3DAcQ/z7W7goXhHT+mYU4KcHQuh6CjhVFx+DjwzGE/zixW/iqT58YsxaxnYo84FICMKjHpopjUHe
# DATA RNuNha5lI/2y9RrerDxtCwYtB/vO7cU8gJr05gSU1QNoUTE9oUCgkqVFD2bfaPwOPVV/NrLR6nRh7/f6fRdIUteSZU6zDWl0ytQK
# DATA JmnHSdVO+/SRrZ8GUyxaXz9CHTqQw5cqQEiQibZwv4QlT2wzQUseGNXI/G2Wjz3OZ+376zL2jbt7w+GkJdlpQQxbiVVk+xNxPBKL
# DATA TEg0w76QZGqscvFUv2UYa1kCSEAng96klqqg8V5EfFitytKUR/VeCe19Yflh5KRArj+Xe8Vxe/w+atbpJUJ9IbCMmDWPO4iWJ4a7
# DATA jA5ePxnuiQUuOg3YfKPhU/FSf5gkMHz93vtdqagUZ7HJuD1IerDt4cHS1TyKUXx5tSNzApi6UpqKDCcKF6Gze4tmiFGTOkRoj1IV
# DATA mgqxCPJUdHqUlXVyVEc/ippM70EjWKS0VruDVL2hXaKpOQRQOR4VUciNiHPmir2wvdfvGlrGzWEyqS2cJOOFvd5gYXwclQ8irxlW
# DATA NWkqOkSEKp/AAchQ0xnaSvSINxZUTCnUBdnDUV+qxLynqMkxraUK5jm35olaCWkjUGiStUp/Ht7KKMi3ysQ5hRWgUN7tyA2yFFHQ
# DATA smgahyF0xfCJczj/enrU2z+qkcxUwR8lKZWZicPE64QsiNmnSBrirRRLEzflNwBhtPd0wgk+eCoewhoKsfhhmxnEBW8H5wLtrZ4d
# DATA mms01sjnJFJO0/fHwxsVdOVLYDugRCQnCeQVpyG3LBQZ9XI7M0oMlBfibf8eEqnY8elrjkb+hH2kBE97U0rPRjjenykW+OIrHkNp
# DATA C1HDyxfKYoysRwRRug+JS/ZMyMJYQ6KemtItjnB0uLZ0lP4Yu0WipboIjptuYDGNhXL88DvS6SXt8XEL+C94UDCpItHZe2AxtAky
# DATA ZLVYjBFq2gJbXxC7lFn/iuAxsnyZSg5kC9C5gQpDCsGVaCUCOU5wMImSOgbUVfTjBVVFP+qxA77BMjou5O3+sN9ngKVyGXdjbBvx
# DATA 9nJZsB+iuRriQmpGJ+7hDgNpRUaCek5rK/v7J+P2PtoulkBbRgtHZyOXnKpZDKbOkCvNeAEmwnhj2vrxZBtDo4mNFee+YzFeT4+6
# DATA Awab5+Cxdq9vaC7DjbFbb5pUM7hEzlWcRvJ62aJbOHsh/1ws3s8h/PVjm7YvPn0zIv8k9Gn+o7TApoowyA/4hrz4NRQBZlJwikYP
# DATA SAuMVq2MQtEeL3NLYuwwXAOAUKdsOt84RltOJLLgu0xLMZwhxAG7plq0VQeY6/v1rVzgX1wMdSmp8M/GUrWpsKjktepSE9SugLIf
# DATA N0mPaN43WaYslVkmBYtxMYtNx2w+TfTVTm/PL36HDu5ARb5l/Aul5S96bnzxgph2R0AHH4JKf7j/vncuA0d4hDAZ8AlS/NporW7V
# DATA V3aiD+jH1v13t+T39Y23Nx4+3HjXklQIvV+IjeOTEUDhSHySgzGcXhzHVsTKd8BP1tZ3TOyTbCwUHw9FpgHQb7TWHqy7StsfdE/3
# DATA hkI8WpMtLRSzIVlmalUYocUYFTZ8Tz+WwjQZYwYKMHHaFBcL8E+JrwCwSqv+owzNtCcLakCyl7cweIOZARYTKyEGBRzxH4azvpnO
# DATA /75GNIQX/4ARN8Qrw9qo2DZ7mMvJMHzMZs/IALsJmxzMWpXRwbRdYDDvP6Fa7VepOrRAB6VEEf+l2RgoUU25fQiuiN+QCSBT/7+0
# DATA eOfu7Vuu/v/1xev4/2/l8+or6uANGchHp5Oj4eDW3I0bNx5y6nbIBERUIp3UKrBOONU7pXHHDAcIBwd5DcbDk8MjlAiV1JzbMHDU
# DATA TsAgoH4et/fJUgDAL6jHgC2HboLeF5BZtiAmOJm8I1hj/yrgBYQIqb6Dq9WEqk03PgDPsKwNWNnJuC/qqoypdbJObmwJbsPGMaca
# DATA QLzHqEU7PCA2cfAOY57PUXZyNKizvb6Frv5CkjNyJMytPlyDExPOeR8mmFQuUsKI51Y31neEIFbfAqytna2Nh/i4LYaAMnU87Mdz
# DATA 2/WtH66t1u0zGIPUIcUoNeLc4/W1ndbWxsaOlm1CzmJzm4+3IIUHJCJNKbP8ZEnUvLPyoL6NIVKoxeDsLp3h0wEqcjBSipJMMgwt
# DATA Zb2IObXnKb8Azhy9gZhKBq3tHcg7+4KcB+KF4tyjlR+1Hm48aN17bwerNMLmldqWUkiNh4dirBPOjjOWMy0ICjAUEc2+FHWf6PAY
# DATA sSo2IXwyOYr2wMQm1pEYhxE9k5Q4u4eUS6UYneAxuf00YjKUkeCwxuj8RhRXA6VmqwcZH/ECK6PoyG0n2LDyqKKHCywfhZjNM77A
# DATA ahMjnSBrZ9iFQ9Qns5jLRkj9g34oTWFjlHfYlYHQPNGiFBwTndSHc2jRrBOOPBwxux1fc/MY6cbP7vNgq769bYvdTocpR4qcV1Qp
# DATA yH45OTcHQ1CLYQQo/FMInL9lMdYIa6sBSz6AfL4+nLwN5OBEkxkFnMU4SuifQ5k18C+qU7udFcD4Fi2CEzVSEiCpI0g6Q7kkBpS8
# DATA WCdPekPUxckKGlx6U6EXwEuCWYgl1cU0NMCDBKEmUhsCwIHk1SQIFsyH2hcKFt5TIV8mCqmA5rQCBuRnBawJImitq7JRRb/3DaMX
# DATA zYZ8EFyfjtvPCoslnIqy2xc9Ms2iV2SFOAu1pcYjar9WE6XSi7iMcQ7BKQ1CFHafLS6Wd58tHew+e/1AfPnuQZNTpuGzRXEGXV5s
# DATA ztmd4ImBdhcCV29GjbO4recRSwIYfWIi9KD4jX/Pm8VGefl21a2DsxCuUJZ5UdBcKHMf5jTkd0I+rVSKy93Iv6vqMByfF9iO8fic
# DATA p6kNp3oNrpfpC9ThecZCtU8Y6kxhelhJb6piehvDKx3JVlx3qNhZT0p7Mep3OdpKD9joCGHS2fuTH4l5gGGXpwTdqiE26/W5qmfl
# DATA hmwD4BueyeJ5kxVdE9UlbuZY1BHI5QebNBdpLUrXfw+wWompC86t38bTurxM49bAcas2g2ka9RCgO0qBl3tyclxQhTawwGZm2YI5
# DATA FKbyiKKfahSdM1QjatFiNejy4c4VZwLro0kRLC/KZ67TS0b99mnUxoi6NuRmiG4sRgw2cKPi+h9kk6zhFeilshWiqkHKevPwCFRu
# DATA JGswVpC3Ccn6ZrQkb6yKoQe+0+8OCjSuoQweSLrbE8yoYT3LieuY/PGAjVW4aZ26433ib0uLi4F3iACocfP4zIJZi9ukxNgWjSWj
# DATA L1P6Dcksq2EW6hTa7bdHCaQ4wdkSL1lUWTDqORDkkBxRRSQPPQUiDLYEt6+i1wOICD+GhmxJ6jLqlZfM7d7fUs4FO9/vC1Kw5CHD
# DATA yVIqiwWxEOOXCB/94SEzffZ04D0XcqZCqqJARk7JVTDlhZ8TMm905doAHe8VgpcoTpeSIxnbbOnXWAY0082o8PuDTli9+u7WxvrD
# DATA 96RO1VK21n+0+jBT2eohFChRDPiknyWz6jJW9TwE5ULj4ZRgRZ+5U6Unr0JwRTLsUl22EoyS36++Q8HjAcAB+YyVQDcNFUGMyH4f
# DATA UhgfdFw/KINLadXqQYfj+n26bCF1F+gAxGcriPOY6CBQPhyRtFOIGyAjUF69yfgAd/D4tffKrx2XX+vsvPZO9bVH1de2/z4m177K
# DATA 4THt8ShGNNErgc4hkDILflFV5CURq4ja+GRyUH4DolGh50ktZjcPKYNwm6Tnkd8tRmNiSusa69MmmlxUubK5WV+/75JiqoOVGm7Q
# DATA qFJLq64DfMr4xwxBTbYhiSuulNOQR0t5dtDNYt6SxQkcwiQBcQ+OTNkUZjAxyjsn0a08ViaXReoQ4+CkckJmgN/uSPECgVsWn2V+
# DATA lT00pjhLIySVJkbv0N1NW3yuiLNb53DQqDxeX/mhGIaVew/rcSoLlm3xp2aa6WvrvrkKJN3r3+uIaZ/P0XAsYUUw6Mme5WPBAxgC
# DATA Cf0GATODngv4DTpOKJXt1tr2Vv1BQRYisTZSo1hyjKI+AZwM9tt00DDLZ6gPS7FlG+Wo9Um3+74UaLz3y/b7ThdBPVWT5cBpo2A/
# DATA HaDRVANOdo8pGBhfVBgOst9mSdAe8S8Ykyfo9FbYQ57dWKYDi3qiUYXHxkJq6/AjIADTQ+D6zeUweFg6q89oTXfQ4ZMMDDJkmy2M
# DATA 4zJ8gFEDokHUnGdQ+ugH9ffwVkye53qc97qHvcEgpaB79Qdr67mLAvQCahNs+QjooUsH5RveJE8LIRd8T9+V1xx65YGKG1v1+yur
# DATA O/X7kdGGJu7B4okGlwvYTkVWX4jjj+BRica0stY835WAUP451jJo0em1QXlM5PF7VgWAOj6ZuZdr0ZmskTJ3lhRn5Lys8mcg1R6L
# DATA OZSF0OCp8pI89INWGarC3InyZuWwP9wrxPNSqdGo3r0N+iJ8SD0VrDkREor39q1lDR1GVYL4yZVnaBMQxMVWJeA7HqszzKz4Dh15
# DATA DDEet/UAvzPGG9xIyKyBRTSM15vF4pUflGEs9B5kSOO9btaQBDekUMLkS21PL7NFpe06qftVxjbE+ByT3uCkOxcIdDFSWKfz/5zs
# DATA 0zwdEVoq0mYFmDOciwS3+/FuMl94q9p9Bsax3eRm8a0CQ8K0mgZ6THO+KB6swcOV+eJ37KzVYKypPCpWwzofzVmJ+3wAdPJUkPoH
# DATA yFc+YCnvAx0Y+QFgLL31fvf0A9gyQUkGMcsfJO3+5INOgtAB0JnGUhNrXksZZbnE6OHlpuHxhim6d2/sxnEx+KpoOChEsIRi9Le1
# DATA 6HY1NUDJ4an0jrumPEHSWzBUDKKIDEGbUTij9iP6E36DW8zdA3yB2ABuQE7TzxEzsiauliTSC53ojbVI+w38UT71VFfJ2ISaMgaF
# DATA t3Gpwi+81TsuFtonkyOxxH+GqkRBKI1qrUnEtScIoDv+QExkb78INLa7DZg043h3ySjb3FTdGmKuQxTWuCF41lu7exZxiuvb9dWt
# DATA +s4Hmyvb2+9ubN3/ANO9fMDbZustsW9+IB64X1/fWVt5+MHK5hpdW3m8887G1trfr0BapKJbKFemOlNs/Hh3vDto3ozj2TowXaho
# DATA 7Ca72835t0St00SZD75TjEupwkFWM3b3uqd/Z3TShIBK+70X2zSQVX4BYHnE603+K8q4WSk356sLCzB0ycL3q82bVfrWvPl9bwy/
# DATA n936Z0t7u43GYvmt5nwjKi+If79f/m/SWuS9JyG99o/a4/Y+BFgjMI/6JdYTPgkKUvMixEdMYpDbBJPSb+NiurUckY+jdeOVWrS0
# DATA /HqWyKoEuvt8XIw4Z2dCUd/tZEJI7pVo56irFLaW6o40leA5Qljt6FZRARg+lgdtLbU8+YmjsPxKmXsnpBuGNwByRDYWLsnv53y4
# DATA 7QNi76SlHFFa7KdS0Bb4LTKCR8cnE/A+jh7iK4hBX4J2DgQ7mmCDwXuCnATEz/aEgOejSfvQML2PhkmPj8o62pNEnq36o/WVVUg5
# DATA tVXf3Nhe29nYeo/yAk8mx+3BgkK9KavmuvazVGw0QecLzm+gTdWcfEbxrfrD+sp2XUV7SrMeO60UtOIplomYxE5XORRSyckeuNQu
# DATA YI0LZ7ri8wXpGbRAc/GWcutooetG7cz10j83nOAJpyypncUr+7APgVoEHDggIAXwUZ8MOlz9TZRoS5C5XZRbXmUDYRUE8vI+XIsD
# DATA MbrxY0GF5ZVDzoutp8A8R8Tn9Kbh+MneOwXl5GGkzAAhbNxNRsNB0vVOoHydZKLlO3fZkwSOmGquYfsTj4NVXD9xqQnEkbfRTKBg
# DATA k6iMbVjl1gXUy8tQjFgK2EcshlE92oeo1NKUXHBqFU/w1s++Ig6ZP9ntCJ4u/wE+2T50ojXHdp2dcfsAbC29BMvD1JreQyOxo8vU
# DATA 1NaTl+k453WAvoAXuhX2xdeYIcknSbyppsyEKRCFR8UaFLHl4t/iW2J4zJKndOKH9a1tITUo5dsYz92TE8G6C8ftESCqcnkS9Bwy
# DATA eWmUpMFpAV4COl26/frtN27dvf06WTLgqtiJsMjLtIXHjpp0MyoslopiHRRuR2VcHVSuDpu13GmqmRab8LEr6NONmvBxCqAwa/w4
# DATA QBiXM2Dn3rFWMeJKS1TdXMOwvQOJCJmqWP43Vq+FyB8mmvyL16yLBxzL4GFlT4qZKBWU0sjPHz9eu8+voniBX3OurP/6uL69k96u
# DATA RFwamW4oLRkxfyx2HfmLk9wqKODqFO83doAIOIHNGbjb4rdtIhN9ztI95VeIP17fXnm73tpc2XkntlqUz64pH/asmr5Xnx4zRUl6
# DATA sAxoVrqG2mMXDUs/nw6IZRCJKqqEairXkmlUpL43FpuO0o+CRdEsZ6YHV28Uia+vbG626CiFYnUI4ws8nWsR9YThs0x9klLUWH0z
# DATA QihAD2GrXH+sa63BEeIAED7P7t4+l5oG1jD4XZKKAITJpTxABoAssxF6GvSut5YziejR2vb22voDOQC8K4OWAjBfj9v7lUH3KRen
# DATA 4H9LEXvdlqT7dSU5agvJA6WxTu8QRL9iwHcsne5LQnwnpWuVqj93ULxlQUBTBXPhFr08BjxDhtSXmAiC7GKskMEbEnAQ3AMxVFvP
# DATA HDivIOoYO7ILTsKYgIX4ybB/ctwFR+CG5SKovCMb+DqpovAbJG+iEnsHQeVKwVgC+CQzZ8rjBBekjISgiej65TlgA4vJW7pSoPhu
# DATA 3LKxciOvxkUhlSw3i01D06OWoZi90xEcvOK93sCEeCRAOGY2RQ34WPWrZPfqFsQJiPvAqs7nQt4LppcBbBUN2ZBmKHrToneuqvVo
# DATA 4/H6DlT89sO11Z1AMjQu3jHc4exJvZesNUTp9tYiEYGNCuSQoN7d9JJW+SnSEqinvAgriH36qiSXgk87ugiKWel1EI6AnSyraM6d
# DATA Ne8TTx0nDJeFRDFqYvnnuQ/4CoC73U6LN1LcGDonx6OkIO3RxVRUCw7YLkzBfAUlgTjiA2FDruKoQPwF9QbSrVOiW7hYuA4ghQ94
# DATA m/RAMWFi3KoAGA5+icr30PRudI2iK0L9QkcQiojFl8zRgVuo4/AaBeAdUPVwUGbPhN0BX0NYWhuONz/WRYh0deTFQsQBGyUOPnen
# DATA 1ksdqbEFfKiMEuFHGCJI9usKQyMulwfDp+ILt2bmksY0UqklyEMBAqQICRZ08pNTFhgNycXQAAEALmCe9YFjnaq8p4IX4qb2pqQ7
# DATA iOlsd6IJYMfQttptiy0bh1vpgFJFTJV4IH3jzEhDYImaUjZ9KQFTYmtSXQFGpeMytPRogr1mCmbyGo+42Ae6ptyYJa5xw24tR9+r
# DATA 2QJQLbq9+N27CrP8SNsUWDdKOMa7Y4TYQX0QuOfHzeJfkNwkUzb4MpLy0USNVFXFZLdaPbFiWy3RhP4B2ZbNiGVxsZJOduoRfcTR
# DATA b5jnHFUdilxYl+8Ib5wjzDLdfc8orP2ky+32VBPWsGSVx+868Qk6ZJ30pR2/zWjQrrmtdi3unE/e8XbvydAuhp4FIQC8tCnCiQ3/
# DATA kbKb01OCtcrWhOEnLMJb39hpra2Lg/hD8AbTVUs1EZXciPl3AKbDe0IPCzh0McFINSW4AZjn4enxYgp3DpzpQxmn5AETB5Yox/MB
# DATA yIwRuwJPJ2kfiOS0SP2tG7IlhiTOACX29RsjDgZKUcTF6rC3fBvSj8Dj+Vy3wuoOd1BTV1shhqqwfzg1bphLePB5KL7pCXAalj0L
# DATA TMeWG6JapIYvoqZr9GXxl7oG8nQiZyt9TBxhFFu0/K4hIQ45FkARjiOT6+QBHwCLyzc3UHRDiOsY0hWeIZ4lUaYdB4RhjmLMTrp4
# DATA AJMBj3TAM+KPorJ+1wwkWATF4+vLiylxKvAOx71hjTUZP8m+GDVBoTv1ra3HmzsWZ1JNxp6JUgh2XEhQVdUOQAo3EwuYhCe6YiY1
# DATA 4O6qcwfaww5BNRM7AOPTAyTDTVMBU5ZxccTBKTTn58Z25YdXMxPdP2oPfO6JOmMkAET2IBMCKIzb+4SJE+Qw8ibqTA3GmRbMlSXX
# DATA bd4HB4F7j7ff8/w/T0OBVOQ97HezAoiXR0J86/2sa65A6ncxNBmhUu7jnzSXzvSOGK7O5NNJPsrmom+RsyFNB3FmRUtqk5t1Z9Oh
# DATA qiq4WJ4vJMqSceQQMvvhuN3p5tjb0zk8MpwgpxJdQyWEOf7UUSFRDJ+2Or0EccssqCWvIxBCKNuJ7AIqJNI6bg9EcR2yeSGxTu3H
# DATA 5sqDeuvR2oMtdDHB7qxtWTwhdQ3Az5QVQLe+Ufpnb/LcO+f0xWOoA0Mx3CnxOf7eW8vYe4Mva5aJG7f6me7VNbPI4TAIWf/0jl1i
# DATA w7ILcHat72XsWjPNf/4dQzmyufIXbRQQUEdh9noeqibrMSa3qoVtra/To2LGIhpj4urd7DUZiNh28mukUmyKKoWwGDORClmnVkaY
# DATA NwADNAAMTWiOQ0vKDmshxXsKxFCrtqhAdYPRlx61n4ESDGgAHnDVc/jSPVD+oFIutT4GqYNdRYt9JZZOIVNWd8z1w4VeJ5aMVlwC
# DATA 0UHtJ5Z2yXL0CBFb4ZJYVRbhTRHMxHFxa6elIohYXqr5oU5zYXdPtbPkFNUDD47jMp98ys2zW3fPd/nBUFTXDCScssStDjuBJjIY
# DATA CgBqbWEBJtmSFS4pIFz5iXAm1nzpTczZlIvVKQdMfxvLc3Yko78HYgD6EWZ6aSKodRncAx21lIxpK+Sk0qJbYGt/3OXoJ5RIpjNL
# DATA is5DJBQd8GesF8htw26I+RaET912u4ClhFlAQx2DmozqJH4XAwJJaoQhLhq5dmvm8OmdS8F9G1NoiBrF8LHvikVXNfpafpVjoNvS
# DATA DMkhVyLxvpTke+XniJcS30KbhxLDXoYnk2NUIMJVpY0nwNbG6sM13Tc//SrtuFJVibg24BMaNzNmE/0huGCay7RycU2aygX1vRne
# DATA CR3ZaJ6SvoRlglNwKIAB6vQGNePN+/Ufrj9++BDvgFwg1x/lm1I/QyLE60uLi2EZPGNZr2482nxY38Gd317a+ehBQ8tIeUJnSp8x
# DATA jupyEk7vwGSCYXLiAHmCCZg+RDJcXnyXIsilBCtc7xubdV7vQYGDOZMB6tEM4AHlWGOWteXE02dmqtXD2D+Bg1YKyAjqBu8uuolr
# DATA MB9Ai7Sb3E9S19vrxwde93TuLE7ZhdhD08akhrUpxt5ewujo9mEFmtDUK+lO0ciYhOA8QaUb1OgTHODzdIQYFNGpQAP09Ltt0UKA
# DATA M9sbD58mkJyYtRYAPQMUMOn2TythbpmmDkk98KffzGVlSRfcLPIIWGLEcBlTX810I7FWEcPWs3dKDi0yaPPlsqkZhFrMrhO7jFZE
# DATA e3fy8zidjMcceQjvaLPgjCGixbRig7rk+XnOeRm3n4jOo5tDVb3EruXsXKOapN1u+EH/IKtwzcRDLgibIWPRoJybZr99ee6BZFNu
# DATA qBwZmB961EZ2Zkzk2GoVeoNBNxSUi9cxTpThDshVWjpauzZcxgFFwPKSD0JuAea4IDkwoDcDcktQdHcRtnU7HZxtUVsBMaVgbEi4
# DATA MO6v3ytmasWCArvMQwYVC1FrbSNFy2SPX+buZg2zRXWBRvmnG57LZ+gzgGWVovlWOMBVVzVzi7n+h3i+tDY0paWXvg7+2ZvutNCV
# DATA v2ScxHUsBTqalFKP5pfXOqeoXaax17Ahe5ou19JQvJQ+85KW9qwGpjZuGrrgpTqgHJto1sGdR862y7DzVQXuE+v1d+tbTkWvRhuD
# DATA rsLURUHjJ0PR0XYf+HFycnDQ2++hYxfE9ckYRQjRAq0DjEpbHOCOegmC2nih6CZQl8nxGF1B4VFKmIVqfh7GxG7BdDXABcpAuSxW
# DATA y3iFS2+mhoC/PLJXNsJXzjNDSrkZSnfl+UoHppAiXbq+am2768/KrCfcp0sp4lMlkW9H/Z6m6vZU8mEHmFKqGn6qzv7bUc2bWvm/
# DATA FBV8Lhn3KhXyU5yXIODcemgmNXwmAV+V8t3Qu19G4+7qrdN29Jf2O8uFTZ6hs+4NDoYhzTyHlWbBhetIJEIAyl1GcjSjnhvumyaE
# DATA kHZ9CskVr0Rxjq1g7fl0Er5ixXkrbKM31JpEZYfVnOo41DRpFTsPWbdDzJfV6tgae1dCNzAg/Zox0uH9m6LU3KzRBojAxsYOx+NY
# DATA XFQ/wYLY323cs/ZJE4cAg5hba+tvb7TeFgucywPKLqbGkwQKqK/vbL1nloCE7ThwOdNEezpMks7hMDfT+d9en3YOBoP4dM/NXBEX
# DATA /6YT91Bun49f/Arzcn0IPy0PhpRzkUwJWMuAmcileCblthAAoH1lGZbu6MpV4U2MKKxBVGGekJ+pGmukZVZX4/fQXvvdNFW1BhnQ
# DATA pkSkn5Sn0TO9o2ECGsQL1AIJIyEpd2h6PVw4mOdI0Xpw44cyMY2epjP19bzKiW3OZIHnKsRDvML3wgv4fHdwQ4UApLcjlFXa2Ji8
# DATA DkXf00ehYL3FmVx95MKEA9JWfeX+e/EsTZnpWHaJ45nlYM9UoCZHs8pXanr2LunoZII0BGpHNuVF2YBQoO5MOxlduvpXo3ukVYb6
# DATA KMUu4uIft0/huIUZl9rRoAu48SPKEqPzLFXmpmpnFT3zgNbCdCVVNPIpSQZK2MXi0tngN8Sd/1kzYyvHGmSVq0KuTsgz9+nFly9+
# DATA HdFOKltN6WDy8V19gtlrC8mqZGxdhhVTAjyGubFpHPy22HIqPbvLFZZQeNpnImjG5mg9Wtt+tLKz+k78MrPMiZVgkv/14nd+ttTP
# DATA MFMqpNP7JaUQjKdM6tTjWh6T5zRRzzG7Zgt54aJTdT5UbyDbie/0k52KqDi1eDd7jpP/wUij4zpsTk+nk+1fELYM2IlGICTOzFEU
# DATA bPV5irh8CcNOpjbqGzWCv4ooaXz0IAwZCCKMUMPeifZOKcZ0NOwNJpVoUwwCBBJHm6hoWRh0J3DIDpTKygaITh2W8Hwj6oj2hyPI
# DATA a6YUnZ1e+3AwTCa9fVBhToa0v+zLtOiXMtmn2ONbJoR9fjWosRymmr4uzYs88iffZq6ZcDj0ppQrvD6Fp32Vythk0rK5q6Rnj5ZR
# DATA cU2TggH42+9t79QftTZXVn8AGVOkZ5M4CG4+3omzehrMm2qsgVXceTbtZTDoEAE4RvrX72TVhOM/LWOrsU3JhK186g0qrC6l3uOB
# DATA cwPenETol/MPySVBwXFKKt6Pe4kYhEMb/MdTKaU+rXLADHrPthF/sWDmuKzsHFFKxMNHvWdrg5KVALOCLyGvoldlegAEBmhN8NXE
# DATA VM6ANhCsPbziXBcXsRsMKBq8FLU7HV7vyclItAojQdSLxcA7gN7Cp9PCHc8mGShbwUeJthcw5p7bQkPC+UML4bSiRTPvALHDY1Gm
# DATA KIZVnZ551VqEhEgw6p/KWDKxBEqIIea8tTfsnNq4GviQOnEG7BHdQaclcQUL8FTaQwSmWIhXCUKzDIAYMiOmBFQMKCkDBVgQiyWE
# DATA WES0hThv1Q+7g8OJlLjBmAX9dv1N8XX9dhLq/VM0TJOIgWVYQ36Ek5dGf2ZgfDZRmXAAWjwj3IY8yPMhUzTCCoBo2h53W4wWgK3h
# DATA 3jI+gglKTBAJ4p97CEiMJx+soZhu2cV9Dynv9uItELCkeSt+e2Pr3tr9+/X1+DyHileeLmQ2UvDRfFDfIW9bvENqZsgXS3JEnG0P
# DATA 1w1bBkwzGjf2hQuHyOaon9IRJCD4FOIFUHJTaP9Cqp9tVmuUFhuKJiusU2bzalt62E1tqERnTGkPvdmU8E4L2bjghJ8Ip8Plby6C
# DATA LH1MsXpEP6dvi5cfRiI4juadvTUUSv6StVvuyBQFeynaD0Qe52zZ5sb2yzatjxxZUZjBhFqQwNHn3I1mJolxeYQtrcI8Ld62M24P
# DATA koPuuFyHzY1iBVn9xm8Lyqj0EsEcexOtmluMvgenloJ+BlWWNkjulREz43waCIg0e7jvIOyn05ZipjuGIcJCyRIRDsdnwnihr4AL
# DATA BOKdYFw845JtdZ/0UL1w/m0v2RBhYktfkjhx8S209yme8q+TKpfv3P0rIkqYsQCGgw4N+yZoU3Nqjv+HBjVkW5okRluxQvKSblcz
# DATA P9kvX2pvSCVyEguvyfs/A3nbatxvibBNmvZsM1dBx+kytXU4uG0dDsB09/bG4/X77uHgG1WLWg36LnnwKAUQLCfTt5T0PbfFPpWl
# DATA RtJ9uoQuyZ1HYyw6w5aQBwEezjpjmveBJ4QfILWKdMyhafK95uEphQhovKKg+pCEjethLEDn5ZC1072PPwvTw5YZU3B7Y/UHdZPK
# DATA zfIsj1H0uDGVTxOpgCIXnZJUwxDmOj5UDRYrga7vmo4JrKjCP62DISYLwgSrPfCH5+SaQEetFkgxrVYssx6PE3TkEOsPv1dWxocn
# DATA AGO4iXdUpi2wkLaEDLTfahWNNyE/WavNrxS0iyM6b26iBpyBhvGXOJ8NR5MF5bIpLTfBwsyddv9oCMjGNQI5RvFQO006yAYIky6D
# DATA TsVQlCUSJj4rQ0uamd2QcZCZD5HyvPhm2v1+e6/bz7iPZrbsKsAbNL0AVJtm3Gf03ownGJeSG8HBrPws/oGnpf4JQlVxM+2e9NjG
# DATA uuiiS26jm2/9GZzFt04o3w25ldDaVrDVkCsEaEUnVRAVVexQWB0HNJdm3sC3yLyBX8WA8TecHf6OM8HfcdQlOnq4XqIgE2cSgPfd
# DATA qjj4Cb/zSPMvHtXsSjzqtCDdbAhXt+pcFfCK0MUitqYuq1hBh1U5bNmFmWsso0SNP4EX8Wevo+cmhEpPemm3qOLc31x/rj/Xn+vP
# DATA 9ef6c/25/lx/rj/Xn+vP9ef6c/25/lx/rj/Xn+vP9ef6c/25/lx/rj/Xn+vP9ef6c/25/lx/rj/Xn+tP6PO/AV1VqM4AoA8A
# END_REMNACUST_HELPERS_V1
REMNACUST_INSTALLER_PAYLOAD_V1
if [[ $EUID == 0 ]]; then
    bash "$directory/installer.sh" "$@"
else
    sudo bash "$directory/installer.sh" "$@"
fi
